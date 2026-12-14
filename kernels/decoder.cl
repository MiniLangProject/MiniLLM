// SPDX-License-Identifier: Apache-2.0
// Device kernels shared by the OpenCL C and CUDA backends.
#ifdef __CUDACC__
typedef unsigned int uint;
typedef unsigned char uchar;
#define KERNEL extern "C" __global__ void
#define DEVICE __device__ __forceinline__
#define GLOBAL
#define LOCAL __shared__
#define F32 __uint_as_float
#define U32 __float_as_uint
#define FMA fmaf
#define RSQRT rsqrtf
#define EXP expf
#define LOG logf
#define SIN sinf
#define COS cosf
#define MAX fmaxf
#define BARRIER() __syncthreads()
#define LANE threadIdx.x
#define LOCAL_ROW threadIdx.y
#define GROUP_X blockIdx.x
#define GROUP_Y blockIdx.y
#define GROUP_Z blockIdx.z
#else
#define KERNEL __kernel void
#define DEVICE static inline
#define GLOBAL __global
#define LOCAL __local
#define F32 as_float
#define U32 as_uint
#define FMA fma
#define RSQRT rsqrt
#define EXP native_exp
#define LOG log
#define SIN sin
#define COS cos
#define MAX fmax
#define BARRIER() barrier(CLK_LOCAL_MEM_FENCE)
#define LANE ((uint)get_local_id(0))
#define LOCAL_ROW ((uint)get_local_id(1))
#define GROUP_X ((uint)get_group_id(0))
#define GROUP_Y ((uint)get_group_id(1))
#define GROUP_Z ((uint)get_group_id(2))
#endif

typedef struct { uint v[16]; } Params;
#define P(i) (params.v[i])
#define X (GROUP_X * 64 + LANE)
#define TOKEN GROUP_Z
#define ARGS GLOBAL uint *backing, GLOBAL uint *arena, Params params
#define A ((GLOBAL float *)arena)
#define S ((GLOBAL float *)backing)
#define W ((GLOBAL const uchar *)backing)
#define NEG (-3.402823466e+38f)

DEVICE float sigmoid(float value) { return 1.0f / (1.0f + EXP(-value)); }
DEVICE float silu(float value) { return value * sigmoid(value); }
DEVICE int signed_byte(uint value) { return (int)(value ^ 128) - 128; }

DEVICE uint read16(GLOBAL const uchar *data, uint offset) {
    return (uint)data[offset] | ((uint)data[offset + 1] << 8);
}

DEVICE float half_bits(uint bits) {
#ifdef __CUDACC__
    float value;
    asm("cvt.f32.f16 %0, %1;" : "=f"(value) : "h"((unsigned short)bits));
    return value;
#else
    uint sign = (bits & 32768) << 16;
    uint expBits = (bits >> 10) & 31;
    uint mantissa = bits & 1023;
    if (expBits == 0) return F32(sign | U32((float)mantissa * 0x1.0p-24f));
    if (expBits == 31) return F32(sign | 0x7f800000 | (mantissa << 13));
    return F32(sign | ((expBits + 112) << 23) | (mantissa << 13));
#endif
}

DEVICE float decoded(GLOBAL uint *backing, uint kind, uint index) {
    if (kind == 0) return F32(backing[index]);
    if (kind == 1) return half_bits(read16(W, index * 2));
    if (kind == 30) return F32(read16(W, index * 2) << 16);
    if (kind == 14) {
        uint j = index & 255;
        uint base = (index >> 8) * 210;
        uint low = base + (j >> 7) * 64 + (((j >> 5) & 1) * 32) + (j & 31);
        uint high = base + 128 + (j >> 7) * 32 + (j & 31);
        uint quant = ((W[low] >> (((j >> 6) & 1) * 4)) & 15)
                   | (((W[high] >> (((j >> 5) & 3) * 2)) & 3) << 4);
        return (half_bits(read16(W, base + 208)) * signed_byte(W[base + 192 + (j >> 4)]))
               * ((int)quant - 32);
    }
    if (kind == 12 || kind == 13) {
        uint j = index & 255;
        uint group = j >> 5, lane = j & 31;
        uint base = (index >> 8) * (kind == 13 ? 176 : 144);
        uint scales = base + 4;
        uint scale, minimum;
        if (group < 4) {
            scale = W[scales + group] & 63;
            minimum = W[scales + group + 4] & 63;
        } else {
            uint packed = W[scales + group + 4];
            scale = (packed & 15) | ((W[scales + group - 4] >> 6) << 4);
            minimum = (packed >> 4) | ((W[scales + group] >> 6) << 4);
        }
        uint low = base + (kind == 13 ? 48 : 16) + (group >> 1) * 32;
        uint quant = (W[low + lane] >> ((group & 1) * 4)) & 15;
        if (kind == 13) quant |= ((W[base + 16 + lane] >> group) & 1) << 4;
        return (half_bits(read16(W, base)) * scale) * quant
               - half_bits(read16(W, base + 2)) * minimum;
    }
    uint lane = index & 31;
    uint block = index >> 5;
    if (kind == 8) {
        uint base = block * 34;
        return half_bits(read16(W, base)) * signed_byte(W[base + 2 + lane]);
    }
    uint five = kind == 6 || kind == 7;
    uint affine = kind == 3 || kind == 7;
    uint base = block * (18 + 4 * five + 2 * affine);
    uint data = base + 2 + 2 * affine;
    uint quant = (W[data + 4 * five + (lane & 15)] >> ((lane >> 4) * 4)) & 15;
    if (five) quant |= ((W[data + (lane >> 3)] >> (lane & 7)) & 1) << 4;
    float minimum = affine ? half_bits(read16(W, base + 2)) : 0.0f;
    return half_bits(read16(W, base)) * ((int)quant - (affine ? 0 : (five ? 16 : 8))) + minimum;
}

DEVICE float sum32(float value, uint lane, uint row,
#ifdef __CUDACC__
                   float *scratch
#else
                   __local float *scratch
#endif
) {
#ifdef __CUDACC__
    for (uint shift = 16; shift != 0; shift >>= 1)
        value += __shfl_down_sync(0xffffffffu, value, shift);
    return value;
#else
    uint slot = row * 32 + lane;
    scratch[slot] = value;
    BARRIER();
    for (uint shift = 16; shift != 0; shift >>= 1) {
        if (lane < shift) scratch[slot] += scratch[slot + shift];
        BARRIER();
    }
    return scratch[row * 32];
#endif
}

// Four output rows per group. Prompt tiles reuse each weight for four tokens.
#define ACCUMULATE(TILE, COLUMN, WEIGHT) \
    for (uint t = 0; t < TILE; ++t) { \
        if (first + t < count) sum[t] = FMA(WEIGHT, A[P(0) + (first + t) * P(5) + COLUMN], sum[t]); \
    }

#define PROJECT(NAME, KIND, TILE) \
KERNEL NAME(ARGS) { \
    LOCAL float scratch[128]; \
    uint lane = LANE, row = GROUP_Y * 4 + LOCAL_ROW; \
    uint first = TOKEN * TILE, count = arena[1]; \
    float sum[TILE] = {0}; \
    if (row < P(3)) { \
        if (KIND == 12 || KIND == 13) { \
            uint blockSize = KIND == 13 ? 176 : 144; \
            uint offset = row * (P(2) >> 8) * blockSize; \
            for (uint column = 0; column < P(2); column += 256, offset += blockSize) { \
                float d = half_bits(read16(W, offset)), m = half_bits(read16(W, offset + 2)); \
                uint scales = offset + 4; \
                uint highBits = KIND == 13 ? W[offset + 16 + lane] : 0; \
                uint low = offset + (KIND == 13 ? 48 : 16) + lane; \
                for (uint pair = 0; pair < 4; ++pair) { \
                    uint packed = W[low + pair * 32]; \
                    for (uint nibble = 0; nibble < 2; ++nibble) { \
                        uint group = pair * 2 + nibble; \
                        uint scale, minimum; \
                        if (pair < 2) { \
                            scale = W[scales + group] & 63; \
                            minimum = W[scales + group + 4] & 63; \
                        } else { \
                            uint value = W[scales + group + 4]; \
                            scale = (value & 15) | ((W[scales + group - 4] >> 6) << 4); \
                            minimum = (value >> 4) | ((W[scales + group] >> 6) << 4); \
                        } \
                        uint quant = ((packed >> (nibble * 4)) & 15) | (((highBits >> group) & 1) << 4); \
                        float weight = (d * scale) * quant - m * minimum; \
                        uint col = column + group * 32 + lane; \
                        ACCUMULATE(TILE, col, weight) \
                    } \
                } \
            } \
        } else { \
            for (uint col = lane; col < P(2); col += 32) { \
                float weight = decoded(backing, KIND, row * P(2) + col); \
                ACCUMULATE(TILE, col, weight) \
            } \
        } \
    } \
    for (uint t = 0; t < TILE; ++t) { \
        float value = sum32(sum[t], lane, LOCAL_ROW, scratch); \
        if (lane == 0 && row < P(3) && first + t < count) A[P(1) + (first + t) * P(4) + row] = value; \
    } \
}
#define TENSOR(K) PROJECT(project##K, K, 1) PROJECT(batch##K, K, 4)
TENSOR(0)
TENSOR(1)
TENSOR(2)
TENSOR(3)
TENSOR(6)
TENSOR(7)
TENSOR(8)
TENSOR(12)
TENSOR(13)
TENSOR(14)
TENSOR(30)

KERNEL embedding(ARGS) {
    uint row = arena[P(0) + TOKEN * 5] - P(3);
    if (X < P(2) && row < P(4)) A[P(1) + TOKEN * P(2) + X] = decoded(backing, P(15), row * P(2) + X);
}

#define NORM(NAME, RMS) \
KERNEL NAME(ARGS) { \
    LOCAL float sums[64]; \
    uint width = P(2), lane = LANE; \
    uint src = P(0) + TOKEN * P(4) + GROUP_Y * P(3); \
    uint dst = P(1) + TOKEN * P(5) + GROUP_Y * width; \
    float square = 0.0f; \
    for (uint i = lane; i < width; i += 64) square = FMA(A[src + i], A[src + i], square); \
    sums[lane] = square; \
    BARRIER(); \
    for (uint shift = 32; shift; shift >>= 1) { \
        if (lane < shift) sums[lane] += sums[lane + shift]; \
        BARRIER(); \
    } \
    float norm = RSQRT((RMS ? sums[0] / width : sums[0]) + F32(P(7))); \
    for (uint i = lane; i < width; i += 64) A[dst + i] = A[src + i] * norm * (RMS ? A[P(6) + i] : 1.0f); \
}
NORM(rms_norm, 1)
NORM(l2_norm, 0)

KERNEL rotary(ARGS) {
    if (X >= P(3)) return;
    uint pair = X % P(2), head = X / P(2), step = P(6);
    uint dst = P(0) + TOKEN * P(5) + head * P(4) + pair * step;
    uint right = dst + (step == 1 ? P(2) : 1);
    uint metadata = P(7) + TOKEN * 5;
    uint axis = pair % 3;
    uint position = arena[metadata + 1];
    if (arena[metadata + 4]) position = pair < P(8 + axis) * 3 ? arena[metadata + 1 + axis] : 0;
    float angle = (float)position * A[P(1) + pair];
    float sine = SIN(angle), cosine = COS(angle);
    float left = A[dst], other = A[right];
    A[dst] = left * cosine - other * sine;
    A[right] = left * sine + other * cosine;
}

#define ELEMENT(NAME, EXPR) \
KERNEL NAME(ARGS) { \
    if (X >= P(2)) return; \
    uint i = TOKEN * P(2) + X; \
    float left = A[P(0) + i], right = A[P(1) + i]; \
    A[P(3) + i] = EXPR; \
}
ELEMENT(residual, left + right)
ELEMENT(feed_gate, silu(left) * right)
ELEMENT(delta_gate, left * silu(right))

KERNEL convolution(ARGS) {
    uint channel = X, width = P(2), lag = P(3) - 1;
    if (channel >= width) return;
    uint weights = P(4) + channel * P(3);
    for (uint token = 0; token < arena[1]; ++token) {
        uint position = arena[0] + token, index = token * width + channel;
        float current = A[P(0) + index];
        float sum = current * A[weights + lag];
        for (uint tap = 0; tap < lag; ++tap) {
            uint time = position + tap;
            if (time >= lag) sum = FMA(S[((time - lag) % lag) * width + channel], A[weights + tap], sum);
        }
        A[P(1) + index] = silu(sum);
        if (lag) S[(position % lag) * width + channel] = current;
    }
}

KERNEL recurrent_delta(ARGS) {
    uint row = X, rows = P(7), width = P(5);
    if (row >= rows) return;
    uint head = row / width, heads = rows / width;
    uint keyWidth = P(6) * width, queryWidth = 2 * keyWidth;
    uint channel = (head % P(6)) * width, stateBase = P(8) + row;
    float dt = A[P(10) + head], baseDecay = A[P(9) + head], cap = F32(P(13));
    for (uint token = 0; token < arena[1]; ++token) {
        uint headIndex = token * heads + head;
        float rate = sigmoid(A[P(3) + headIndex]), alpha = A[P(2) + headIndex] + dt;
        float decay = arena[0] + token ? EXP(baseDecay * (alpha > cap ? alpha : LOG(1.0f + EXP(alpha)))) : 0.0f;
        uint query = P(0) + token * queryWidth + channel, key = query + keyWidth;
        float value = A[P(1) + token * P(11) + queryWidth + row], prediction = 0.0f;
        for (uint col = 0; col < width; ++col)
            prediction = FMA(decay * S[stateBase + col * rows], A[key + col], prediction);
        float residual = rate * (value - prediction), result = 0.0f;
        for (uint col = 0; col < width; ++col) {
            uint address = stateBase + col * rows;
            float updated = FMA(residual, A[key + col], decay * S[address]);
            S[address] = updated;
            result = FMA(A[query + col], updated, result);
        }
        A[P(4) + token * rows + row] = F32(P(12)) * result;
    }
}

KERNEL kv_append(ARGS) {
    uint kvWidth = P(6) * P(8);
    if (X >= kvWidth) return;
    uint src = TOKEN * kvWidth + X, dst = (arena[0] + TOKEN) * kvWidth * 2 + X;
    S[dst] = A[P(1) + src];
    S[dst + kvWidth] = A[P(2) + src];
}

KERNEL attention_scores(ARGS) {
    if (X > arena[0] + TOKEN) return;
    uint head = GROUP_Y, width = P(6), heads = P(7), kvHeads = P(8);
    uint kvHead = head / (heads / kvHeads);
    uint query = P(0) + (TOKEN * heads + head) * width;
    uint key = (X * kvHeads * 2 + kvHead) * width;
    float sum = 0.0f;
    for (uint col = 0; col < width; ++col) sum = FMA(A[query + col], S[key + col], sum);
    A[P(3) + (TOKEN * heads + head) * (P(9) + 1) + X] = sum * F32(P(10));
}

KERNEL attention_softmax(ARGS) {
    LOCAL float reduction[64];
    uint count = arena[0] + TOKEN + 1;
    uint base = P(3) + (TOKEN * P(7) + GROUP_X) * (P(9) + 1);
    float peak = NEG;
    for (uint i = LANE; i < count; i += 64) peak = MAX(peak, A[base + i]);
    reduction[LANE] = peak;
    BARRIER();
    for (uint shift = 32; shift; shift >>= 1) {
        if (LANE < shift) reduction[LANE] = MAX(reduction[LANE], reduction[LANE + shift]);
        BARRIER();
    }
    peak = reduction[0];
    BARRIER();
    float weightSum = 0.0f;
    for (uint i = LANE; i < count; i += 64) {
        float weight = EXP(A[base + i] - peak);
        A[base + i] = weight;
        weightSum += weight;
    }
    reduction[LANE] = weightSum;
    BARRIER();
    for (uint shift = 32; shift; shift >>= 1) {
        if (LANE < shift) reduction[LANE] += reduction[LANE + shift];
        BARRIER();
    }
    if (LANE == 0) A[base + P(9)] = reduction[0];
}

KERNEL attention_values(ARGS) {
    uint width = P(6), heads = P(7), queryWidth = heads * width, kvWidth = P(8) * width;
    if (X >= queryWidth) return;
    uint head = X / width, channel = X % width, kvHead = head / (heads / P(8));
    uint value = kvWidth + kvHead * width + channel;
    uint src = P(3) + (TOKEN * heads + head) * (P(9) + 1);
    float sum = 0.0f;
    for (uint past = 0; past <= arena[0] + TOKEN; ++past)
        sum = FMA(S[past * kvWidth * 2 + value], A[src + past], sum);
    float result = sum / A[src + P(9)];
    if (P(5)) result *= sigmoid(A[P(5) + (TOKEN * heads + head) * width * 2 + width + channel]);
    A[P(4) + TOKEN * queryWidth + X] = result;
}

#define BEST(NAME, PARTIAL) \
KERNEL NAME(ARGS) { \
    LOCAL float scores[64]; \
    LOCAL uint ids[64]; \
    uint first = PARTIAL ? GROUP_X * 1024 : 0; \
    uint limit = P(1); \
    if (PARTIAL && limit > first + 1024) limit = first + 1024; \
    float best = NEG; \
    uint winner = 0; \
    for (uint i = first + LANE; i < limit; i += 64) { \
        uint token = PARTIAL ? i : arena[P(3) + i]; \
        float score = A[P(0) + token]; \
        if (score > best || (score == best && token < winner)) { best = score; winner = token; } \
    } \
    scores[LANE] = best; \
    ids[LANE] = winner; \
    BARRIER(); \
    for (uint shift = 32; shift; shift >>= 1) { \
        if (LANE < shift) { \
            float other = scores[LANE + shift]; \
            uint id = ids[LANE + shift]; \
            if (other > scores[LANE] || (other == scores[LANE] && id < ids[LANE])) { scores[LANE] = other; ids[LANE] = id; } \
        } \
        BARRIER(); \
    } \
    if (LANE == 0) arena[P(2) + GROUP_X] = ids[0]; \
}
BEST(best_part, 1)
BEST(best_token, 0)
