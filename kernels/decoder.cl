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

// GGUF IQ3_XXS grid and IQ4_XS levels, kept in sync with std/llm_iq.ml.
#ifdef __CUDACC__
#define CONSTANT __device__ __constant__
#define POPCOUNT __popc
#else
#define CONSTANT __constant
#define POPCOUNT popcount
#endif
CONSTANT uint iq3_grid[256] = {
    0x04040404, 0x04040414, 0x04040424, 0x04040c0c, 0x04040c1c, 0x04040c3e, 0x04041404, 0x04041414,
    0x04041c0c, 0x04042414, 0x04043e1c, 0x04043e2c, 0x040c040c, 0x040c041c, 0x040c0c04, 0x040c0c14,
    0x040c140c, 0x040c142c, 0x040c1c04, 0x040c1c14, 0x040c240c, 0x040c2c24, 0x040c3e04, 0x04140404,
    0x04140414, 0x04140424, 0x04140c0c, 0x04141404, 0x04141414, 0x04141c0c, 0x04141c1c, 0x04141c3e,
    0x04142c0c, 0x04142c3e, 0x04143e2c, 0x041c040c, 0x041c043e, 0x041c0c04, 0x041c0c14, 0x041c142c,
    0x041c3e04, 0x04240c1c, 0x04241c3e, 0x04242424, 0x04242c3e, 0x04243e1c, 0x04243e2c, 0x042c040c,
    0x042c043e, 0x042c1c14, 0x042c2c14, 0x04341c2c, 0x04343424, 0x043e0c04, 0x043e0c24, 0x043e0c34,
    0x043e241c, 0x043e340c, 0x0c04040c, 0x0c04041c, 0x0c040c04, 0x0c040c14, 0x0c04140c, 0x0c04141c,
    0x0c041c04, 0x0c041c14, 0x0c041c24, 0x0c04243e, 0x0c042c04, 0x0c0c0404, 0x0c0c0414, 0x0c0c0c0c,
    0x0c0c1404, 0x0c0c1414, 0x0c14040c, 0x0c14041c, 0x0c140c04, 0x0c140c14, 0x0c14140c, 0x0c141c04,
    0x0c143e14, 0x0c1c0404, 0x0c1c0414, 0x0c1c1404, 0x0c1c1c0c, 0x0c1c2434, 0x0c1c3434, 0x0c24040c,
    0x0c24042c, 0x0c242c04, 0x0c2c1404, 0x0c2c1424, 0x0c2c2434, 0x0c2c3e0c, 0x0c34042c, 0x0c3e1414,
    0x0c3e2404, 0x14040404, 0x14040414, 0x14040c0c, 0x14040c1c, 0x14041404, 0x14041414, 0x14041434,
    0x14041c0c, 0x14042414, 0x140c040c, 0x140c041c, 0x140c042c, 0x140c0c04, 0x140c0c14, 0x140c140c,
    0x140c1c04, 0x140c341c, 0x140c343e, 0x140c3e04, 0x14140404, 0x14140414, 0x14140c0c, 0x14140c3e,
    0x14141404, 0x14141414, 0x14141c3e, 0x14142404, 0x14142c2c, 0x141c040c, 0x141c0c04, 0x141c0c24,
    0x141c3e04, 0x141c3e24, 0x14241c2c, 0x14242c1c, 0x142c041c, 0x142c143e, 0x142c240c, 0x142c3e24,
    0x143e040c, 0x143e041c, 0x143e0c34, 0x143e242c, 0x1c04040c, 0x1c040c04, 0x1c040c14, 0x1c04140c,
    0x1c04141c, 0x1c042c04, 0x1c04342c, 0x1c043e14, 0x1c0c0404, 0x1c0c0414, 0x1c0c1404, 0x1c0c1c0c,
    0x1c0c2424, 0x1c0c2434, 0x1c14040c, 0x1c14041c, 0x1c140c04, 0x1c14142c, 0x1c142c14, 0x1c143e14,
    0x1c1c0c0c, 0x1c1c1c1c, 0x1c241c04, 0x1c24243e, 0x1c243e14, 0x1c2c0404, 0x1c2c0434, 0x1c2c1414,
    0x1c2c2c2c, 0x1c340c24, 0x1c341c34, 0x1c34341c, 0x1c3e1c1c, 0x1c3e3404, 0x24040424, 0x24040c3e,
    0x24041c2c, 0x24041c3e, 0x24042c1c, 0x24042c3e, 0x240c3e24, 0x24141404, 0x24141c3e, 0x24142404,
    0x24143404, 0x24143434, 0x241c043e, 0x241c242c, 0x24240424, 0x24242c0c, 0x24243424, 0x242c142c,
    0x242c241c, 0x242c3e04, 0x243e042c, 0x243e0c04, 0x243e0c14, 0x243e1c04, 0x2c040c14, 0x2c04240c,
    0x2c043e04, 0x2c0c0404, 0x2c0c0434, 0x2c0c1434, 0x2c0c2c2c, 0x2c140c24, 0x2c141c14, 0x2c143e14,
    0x2c1c0414, 0x2c1c2c1c, 0x2c240c04, 0x2c24141c, 0x2c24143e, 0x2c243e14, 0x2c2c0414, 0x2c2c1c0c,
    0x2c342c04, 0x2c3e1424, 0x2c3e2414, 0x34041424, 0x34042424, 0x34042434, 0x34043424, 0x340c140c,
    0x340c340c, 0x34140c3e, 0x34143424, 0x341c1c04, 0x341c1c34, 0x34242424, 0x342c042c, 0x342c2c14,
    0x34341c1c, 0x343e041c, 0x343e140c, 0x3e04041c, 0x3e04042c, 0x3e04043e, 0x3e040c04, 0x3e041c14,
    0x3e042c14, 0x3e0c1434, 0x3e0c2404, 0x3e140c14, 0x3e14242c, 0x3e142c14, 0x3e1c0404, 0x3e1c0c2c,
    0x3e1c1c1c, 0x3e1c3404, 0x3e24140c, 0x3e24240c, 0x3e2c0404, 0x3e2c0414, 0x3e2c1424, 0x3e341c04
};
CONSTANT int iq4_levels[16] = {-127, -104, -83, -65, -49, -35, -22, -10, 1, 13, 25, 38, 53, 69, 89, 113};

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

DEVICE float mxfp4_scale(uint exponent) {
    return F32(exponent < 2 ? 0x00200000u << exponent : (exponent - 1) << 23);
}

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
    if (kind == 39) {
        uint lane = index & 31, base = (index >> 5) * 17;
        uint code = (W[base + 1 + (lane & 15)] >> ((lane >> 4) * 4)) & 15;
        float value = (float)((0xc8643210u >> ((code & 7) * 4)) & 15);
        float scale = exp2((float)((int)W[base] - 128));
        return (code & 8 ? -value : value) * scale;
    }
    if (kind == 11) {
        uint j = index & 255, base = (index >> 8) * 110;
        uint group = j >> 4, region = j >> 5, lane = j & 31;
        uint low = (W[base + 96 + (group & 7)] >> ((group >> 3) * 4)) & 15;
        uint high = (W[base + 104 + (group & 3)] >> ((group >> 2) * 2)) & 3;
        uint q = (W[base + 32 + (region >> 2) * 32 + lane] >> ((region & 3) * 2)) & 3;
        uint sign = (W[base + lane] >> region) & 1;
        return (half_bits(read16(W, base + 108)) * ((int)(low | (high << 4)) - 32)) * ((int)(q + 4 * sign) - 4);
    }
    if (kind == 18) {
        uint j = index & 255, base = (index >> 8) * 98;
        uint group = j >> 5, lane = j & 31, from = base + 66 + group * 4;
        uint meta = read16(W, from) | (read16(W, from + 2) << 16);
        uint signs = (meta >> ((lane >> 3) * 7)) & 127;
        signs |= (POPCOUNT(signs) & 1) << 7;
        uint code = iq3_grid[W[base + 2 + (j >> 2)]];
        float value = (float)((code >> ((lane & 3) * 8)) & 255);
        if ((signs >> (lane & 7)) & 1) value = -value;
        return (half_bits(read16(W, base)) * (0.25f + 0.5f * (meta >> 28))) * value;
    }
    if (kind == 23) {
        uint j = index & 255, base = (index >> 8) * 136;
        uint group = j >> 5, lane = j & 31;
        uint low = (W[base + 4 + (group >> 1)] >> ((group & 1) * 4)) & 15;
        uint high = (read16(W, base + 2) >> (group * 2)) & 3;
        uint code = (W[base + 8 + group * 16 + (lane & 15)] >> ((lane >> 4) * 4)) & 15;
        return (half_bits(read16(W, base)) * ((int)(low | (high << 4)) - 32)) * iq4_levels[code];
    }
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
TENSOR(11)
TENSOR(12)
TENSOR(13)
TENSOR(14)
TENSOR(18)
TENSOR(23)
TENSOR(30)
TENSOR(39)

KERNEL expert_project(ARGS) {
    LOCAL float scratch[128];
    uint slot = GROUP_X, row = GROUP_Y * 4 + LOCAL_ROW, width = P(2), rows = P(10);
    uint routes = P(9) + TOKEN * 2 * P(8);
    uint weightRow = arena[routes + slot] * rows + row - P(11);
    uint live = row < rows && weightRow < P(3);
    float sum = 0.0f;
    if (live) {
        uint src = P(0) + TOKEN * P(5) + slot * P(12);
        for (uint col = LANE; col < width; col += 32)
            sum = FMA(decoded(backing, 39, weightRow * width + col), A[src + col], sum);
    }
    float result = sum32(sum, LANE, LOCAL_ROW, scratch);
    if (LANE == 0 && live) A[P(1) + TOKEN * P(4) + slot * rows + row] = result;
}

#if defined(__CUDA_ARCH__) && __CUDA_ARCH__ >= 610
DEVICE uint unaligned_u32(const uint *words, uint offset) {
    uint shift = (offset & 3) * 8, index = offset >> 2;
    return __funnelshift_r(words[index], words[index + (shift != 0)], shift);
}

DEVICE int mxfp4_bytes(uint codes) {
    // Compact the four E2M1 nibbles into byte-permute selectors.
    uint nibbles = (codes & 0x000f) | ((codes >> 4) & 0x00f0) |
                   ((codes >> 8) & 0x0f00) | ((codes >> 12) & 0xf000);
    uint magnitudes = __byte_perm(0x03020100, 0x0c080604, nibbles & 0x7777);
    uint negative = ((codes & 0x08080808) >> 3) &
                    (((magnitudes + 0x7f7f7f7f) & 0x80808080) >> 7);
    return (int)((magnitudes ^ (negative * 255)) + negative);
}

KERNEL quant_input(ARGS) {
    uint group = GROUP_Y * blockDim.y + LOCAL_ROW, lane = LANE;
    if (group >= P(1) / 32) return;
    uint src = P(0) + TOKEN * P(1) + group * 32;
    float value = A[src + lane], peak = fabsf(value);
    for (uint distance = 16; distance > 0; distance >>= 1)
        peak = MAX(peak, __shfl_xor_sync(0xffffffff, peak, distance));
    float scale = peak * (1.0f / 127.0f);
    int quant = scale == 0.0f ? 0 : __float2int_rn(__fdividef(value, scale));
    uint packed = (uint)(quant & 255) << ((lane & 3) * 8);
    packed |= __shfl_xor_sync(0xffffffff, packed, 1);
    packed |= __shfl_xor_sync(0xffffffff, packed, 2);
    uint dst = P(2) + TOKEN * P(3) + group * 10;
    if ((lane & 3) == 0) arena[dst + (lane >> 2)] = packed;
    if (lane == 0) A[dst + 8] = scale;
}

KERNEL dot8(ARGS) {
    uint lane = LANE, row = GROUP_Y * blockDim.y + LOCAL_ROW;
    if (row >= P(3)) return;
    uint blocks = P(2) >> 5, word = lane & 7;
    uint src = P(6) + TOKEN * P(7);
    float sum = 0.0f;
    for (uint block = lane >> 3; block < blocks; block += 4) {
        uint offset = (row * blocks + block) * 34;
        uint input = src + block * 10;
        int weights = (int)unaligned_u32(backing, offset + 2 + word * 4);
        int dot = __dp4a(weights, (int)arena[input + word], 0);
        float scale = half_bits(read16(W, offset)) * A[input + 8];
        sum = FMA((float)dot, scale, sum);
    }
    float result = sum32(sum, lane, LOCAL_ROW, 0);
    if (lane == 0) {
        if (P(9)) result += A[P(9) + row];
        A[P(1) + TOKEN * P(4) + row] = result;
    }
}

KERNEL expert_dot(ARGS) {
    uint lane = LANE, slot = GROUP_X, row = GROUP_Y * blockDim.y + LOCAL_ROW;
    uint routes = P(9) + TOKEN * 2 * P(8), rows = P(10);
    uint weightRow = arena[routes + slot] * rows + row - P(11);
    if (row >= rows || weightRow >= P(3)) return;
    uint blocks = P(2) >> 5, word = lane & 3;
    uint src = P(6) + TOKEN * P(7) + slot * P(13);
    float sum = 0.0f;
    for (uint block = lane >> 2; block < blocks; block += 8) {
        uint offset = (weightRow * blocks + block) * 17;
        uint codes = unaligned_u32(backing, offset + 1 + word * 4);
        uint input = src + block * 10;
        int dot = __dp4a(mxfp4_bytes(codes), (int)arena[input + word], 0);
        dot = __dp4a(mxfp4_bytes(codes >> 4), (int)arena[input + 4 + word], dot);
        float scale = mxfp4_scale(W[offset]) * A[input + 8];
        sum = FMA((float)dot, scale, sum);
    }
    float result = sum32(sum, lane, LOCAL_ROW, 0);
    if (lane == 0) A[P(1) + TOKEN * P(4) + slot * rows + row] = result;
}

KERNEL expert_gate_dot(ARGS) {
    uint lane = LANE, slot = GROUP_X, row = GROUP_Y * blockDim.y + LOCAL_ROW;
    uint expert = arena[P(9) + TOKEN * 2 * P(8) + slot];
    uint rows = P(10), index = expert * rows + row;
    uint weightRow = index - P(11);
    if (row >= rows || weightRow >= P(3)) return;
    // The CUDA graph borrows the second matrix for the lifetime of the model.
    const uint *up = (const uint *)(((unsigned long long)P(13) << 32) | P(12));
    const uchar *upBytes = (const uchar *)up;
    uint blocks = P(2) >> 5, word = lane & 3;
    uint source = P(6) + TOKEN * P(7);
    float gateSum = 0.0f, upSum = 0.0f;
    for (uint block = lane >> 2; block < blocks; block += 8) {
        uint offset = (weightRow * blocks + block) * 17;
        uint payload = offset + 1 + word * 4;
        uint gateCodes = unaligned_u32(backing, payload), upCodes = unaligned_u32(up, payload);
        uint input = source + block * 10;
        int low = (int)arena[input + word], high = (int)arena[input + 4 + word];
        float scale = A[input + 8];
        int gateDot = __dp4a(mxfp4_bytes(gateCodes), low, 0);
        gateDot = __dp4a(mxfp4_bytes(gateCodes >> 4), high, gateDot);
        int upDot = __dp4a(mxfp4_bytes(upCodes), low, 0);
        upDot = __dp4a(mxfp4_bytes(upCodes >> 4), high, upDot);
        gateSum = FMA((float)gateDot, mxfp4_scale(W[offset]) * scale, gateSum);
        upSum = FMA((float)upDot, mxfp4_scale(upBytes[offset]) * scale, upSum);
    }
    float gate = sum32(gateSum, lane, LOCAL_ROW, 0);
    float value = sum32(upSum, lane, LOCAL_ROW, 0);
    if (lane == 0) {
        float cap = F32(P(14));
        gate = -MAX(-cap, -(gate + A[P(0) + index]));
        value = MAX(-cap, -MAX(-cap, -(value + A[P(5) + index])));
        A[P(1) + TOKEN * P(4) + slot * rows + row] = gate * sigmoid(gate * F32(P(15))) * (1.0f + value);
    }
}
#endif

KERNEL bias(ARGS) {
    if (X < P(2)) A[P(0) + TOKEN * P(2) + X] += A[P(1) + X];
}

KERNEL expert_route(ARGS) {
    if (LANE != 0) return;
    uint scores = P(0) + TOKEN * P(2), picks = P(3), routes = P(1) + TOKEN * 2 * picks;
    float peak = NEG, total = 0.0f;
    for (uint slot = 0; slot < picks; ++slot) {
        float best = NEG;
        uint id = 0;
        for (uint i = 0; i < P(2); ++i) {
            if (A[scores + i] > best) { best = A[scores + i]; id = i; }
        }
        if (slot == 0) peak = best;
        float probability = EXP(best - peak);
        arena[routes + slot] = id;
        A[routes + picks + slot] = probability;
        A[scores + id] = NEG;
        total += probability;
    }
    for (uint slot = 0; slot < picks; ++slot) A[routes + picks + slot] /= total;
}

KERNEL expert_gate(ARGS) {
    if (X >= P(2)) return;
    uint picks = P(5), slot = GROUP_Y, routes = P(6) + TOKEN * 2 * picks;
    uint index = (TOKEN * picks + slot) * P(2) + X, offset = arena[routes + slot] * P(2) + X;
    float cap = F32(P(7));
    float gate = -MAX(-cap, -(A[P(0) + index] + A[P(3) + offset]));
    float up = A[P(1) + index] + A[P(4) + offset];
    up = MAX(-cap, -MAX(-cap, -up));
    A[P(0) + index] = gate * sigmoid(gate * F32(P(8))) * (1.0f + up);
}

KERNEL expert_mix(ARGS) {
    if (X >= P(2)) return;
    uint picks = P(5), routes = P(6) + TOKEN * 2 * picks;
    float sum = 0.0f;
    for (uint slot = 0; slot < picks; ++slot) {
        uint index = (TOKEN * picks + slot) * P(2) + X, offset = arena[routes + slot] * P(2) + X;
        sum = FMA(A[P(0) + index] + A[P(3) + offset], A[routes + picks + slot], sum);
    }
    A[P(1) + TOKEN * P(2) + X] += sum;
}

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
    uint count = arena[0] + TOKEN + 1;
    uint first = P(11) && P(11) < count ? count - P(11) : 0;
    if (X >= count || X < first) return;
    uint head = GROUP_Y, width = P(6), heads = P(7), kvHeads = P(8);
    uint kvHead = head / (heads / kvHeads);
    uint query = P(0) + (TOKEN * heads + head) * width;
    uint key = (X * kvHeads * 2 + kvHead) * width;
    float sum = 0.0f;
    for (uint col = 0; col < width; ++col) sum = FMA(A[query + col], S[key + col], sum);
    float temperature = P(13) ? 1.0f + F32(P(14)) * LOG(1.0f + (float)((count - 1) / P(13))) : 1.0f;
    A[P(3) + (TOKEN * heads + head) * (P(9) + 1) + X] = sum * (F32(P(10)) * temperature);
}

KERNEL attention_softmax(ARGS) {
    LOCAL float reduction[64];
    uint count = arena[0] + TOKEN + 1;
    uint first = P(11) && P(11) < count ? count - P(11) : 0;
    uint base = P(3) + (TOKEN * P(7) + GROUP_X) * (P(9) + 1);
    float sink = P(12) ? A[P(12) + GROUP_X] : NEG;
    float peak = sink;
    for (uint i = first + LANE; i < count; i += 64) peak = MAX(peak, A[base + i]);
    reduction[LANE] = peak;
    BARRIER();
    for (uint shift = 32; shift; shift >>= 1) {
        if (LANE < shift) reduction[LANE] = MAX(reduction[LANE], reduction[LANE + shift]);
        BARRIER();
    }
    peak = reduction[0];
    BARRIER();
    float weightSum = LANE == 0 && P(12) ? EXP(sink - peak) : 0.0f;
    for (uint i = first + LANE; i < count; i += 64) {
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
    uint count = arena[0] + TOKEN + 1;
    uint first = P(11) && P(11) < count ? count - P(11) : 0;
    for (uint past = first; past < count; ++past)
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
