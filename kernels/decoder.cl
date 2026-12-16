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

// Strided Conv2D over mel frames. Each output warp reads the same nine
// source-pixel offsets. Padding addresses a permanent zero vector.
#define AUDIO_CONV(NAME, KIND) \
KERNEL NAME(ARGS) { \
    uint cell = GROUP_X, row = GROUP_Y * 4 + LOCAL_ROW, lane = LANE; \
    float sum = 0.0f; \
    LOCAL float scratch[128]; \
    if (row < P(3)) { \
        uint taps = P(0) + cell * 9, weights = row * P(2); \
        for (uint col = lane; col < P(2); col += 32) { \
            uint pixel = arena[taps + col % 9]; \
            sum = FMA(decoded(backing, KIND, weights + col), A[pixel + col / 9], sum); \
        } \
    } \
    sum = sum32(sum, lane, LOCAL_ROW, scratch); \
    if (lane == 0 && row < P(3)) { \
        float value = sum + A[P(4) + row]; \
        uint index = cell * P(3) + row; \
        if (P(6)) index = (cell % P(5) * P(3) + row) * P(6) + cell / P(5); \
        A[P(1) + index] = audio_gelu_value(value, params); \
    } \
}

DEVICE float audio_gelu_value(float value, Params params) {
    float x = value * F32(P(7)), magnitude = fabs(x);
    float t = 1.0f / (1.0f + F32(P(9)) * magnitude);
    float polynomial = F32(P(10)) * t + F32(P(11));
    polynomial = polynomial * t + F32(P(12));
    polynomial = polynomial * t + F32(P(13));
    polynomial = polynomial * t + F32(P(14));
    float errorFunction = copysign(1.0f - polynomial * t * EXP(-magnitude * magnitude), x);
    return F32(P(8)) * value * (1.0f + errorFunction);
}
AUDIO_CONV(audio_conv_f32, 0)
AUDIO_CONV(audio_conv_f16, 1)

KERNEL audio_gelu(ARGS) {
    if (X >= P(2)) return;
    uint address = P(0) + TOKEN * P(2) + X;
    A[address] = audio_gelu_value(A[address], params);
}

KERNEL audio_layer_norm(ARGS) {
    LOCAL float scratch[64];
    uint lane = LANE, width = P(2);
    uint input = P(0) + TOKEN * width, output = P(1) + TOKEN * width;
    float sum = 0.0f;
    for (uint col = lane; col < width; col += 64) sum += A[input + col];
    scratch[lane] = sum;
    BARRIER();
    for (uint shift = 32; shift; shift >>= 1) {
        if (lane < shift) scratch[lane] += scratch[lane + shift];
        BARRIER();
    }
    float mean = scratch[0] / (float)width;
    BARRIER();
    float square = 0.0f;
    for (uint col = lane; col < width; col += 64) {
        float centered = A[input + col] - mean;
        square = FMA(centered, centered, square);
    }
    scratch[lane] = square;
    BARRIER();
    for (uint shift = 32; shift; shift >>= 1) {
        if (lane < shift) scratch[lane] += scratch[lane + shift];
        BARRIER();
    }
    float inverse = RSQRT(scratch[0] / (float)width + F32(P(5)));
    for (uint col = lane; col < width; col += 64)
        A[output + col] = (A[input + col] - mean) * inverse * A[P(3) + col] + A[P(4) + col];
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

DEVICE void pack_activation(uint *arena, uint dst, float value) {
    uint lane = LANE;
    float peak = fabsf(value);
    for (uint distance = 16; distance > 0; distance >>= 1)
        peak = MAX(peak, __shfl_xor_sync(0xffffffff, peak, distance));
    float scale = peak * (1.0f / 127.0f);
    int quant = scale == 0.0f ? 0 : __float2int_rn(__fdividef(value, scale));
    uint packed = (uint)(quant & 255) << ((lane & 3) * 8);
    packed |= __shfl_xor_sync(0xffffffff, packed, 1);
    packed |= __shfl_xor_sync(0xffffffff, packed, 2);
    if ((lane & 3) == 0) arena[dst + (lane >> 2)] = packed;
    if (lane == 0) A[dst + 8] = scale;
}

KERNEL quant_input(ARGS) {
    uint group = GROUP_Y * blockDim.y + LOCAL_ROW;
    if (group >= P(1) / 32) return;
    uint src = P(0) + TOKEN * P(1) + group * 32;
    uint dst = P(2) + TOKEN * P(3) + group * 10;
    pack_activation(arena, dst, A[src + LANE]);
}

// Normalize one token and produce the packed activation consumed by its
// projections. The feed-forward norm also applies the attention residual.
KERNEL norm_packed(ARGS) {
    LOCAL float sums[8];
    uint width = P(2), row = LOCAL_ROW, lane = LANE;
    uint offset = TOKEN * width, source = P(0) + offset;
    float square = 0.0f;
    for (uint col = row * 32 + lane; col < width; col += 256) {
        float value = A[source + col];
        if (P(5)) {
            value += A[P(5) + offset + col];
            A[source + col] = value;
        }
        square = FMA(value, value, square);
    }
    square = sum32(square, lane, row, 0);
    if (lane == 0) sums[row] = square;
    BARRIER();
    if (row == 0) {
        square = sum32(lane < 8 ? sums[lane] : 0.0f, lane, row, 0);
        if (lane == 0) sums[0] = RSQRT(square / width + F32(P(4)));
    }
    BARRIER();
    float factor = sums[0];
    uint groups = width / 32, dst = P(6) + TOKEN * groups * 10;
    for (uint group = row; group < groups; group += 8) {
        uint col = group * 32 + lane;
        float value = A[source + col] * factor * A[P(3) + col];
        A[P(1) + offset + col] = value;
        pack_activation(arena, dst + group * 10, value);
    }
}

DEVICE float q8_dot_row(const uint *weights, uint *arena, uint src, uint row, uint width) {
    uint lane = LANE, blocks = width >> 5, word = lane & 7;
    float sum = 0.0f;
    for (uint block = lane >> 3; block < blocks; block += 4) {
        uint offset = (row * blocks + block) * 34;
        uint input = src + block * 10;
        int quants = (int)unaligned_u32(weights, offset + 2 + word * 4);
        int dot = __dp4a(quants, (int)arena[input + word], 0);
        float scale = half_bits(read16((const uchar *)weights, offset)) * A[input + 8];
        sum = FMA((float)dot, scale, sum);
    }
    return sum32(sum, lane, LOCAL_ROW, 0);
}

KERNEL dot8(ARGS) {
    uint row = GROUP_Y * blockDim.y + LOCAL_ROW;
    if (row >= P(3)) return;
    float result = q8_dot_row(backing, arena, P(6) + TOKEN * P(7), row, P(2));
    if (LANE == 0) {
        if (P(9)) result += A[P(9) + row];
        A[P(1) + TOKEN * P(4) + row] = result;
    }
}

// Query, key and value consume the same packed activation. Each warp
// selects its matrix independently so all three can occupy the same grid.
KERNEL qkv_dot(ARGS) {
    uint row = GROUP_Y * blockDim.y + LOCAL_ROW, qRows = P(4), kvRows = P(5);
    if (row >= qRows + 2 * kvRows) return;
    const uint *weights = backing;
    uint output = P(0), rows = qRows, bias = P(8);
    if (row >= qRows) {
        row -= qRows;
        rows = kvRows;
        if (row < kvRows) {
            weights = (const uint *)(((unsigned long long)P(12) << 32) | P(11));
            output = P(1);
            bias = P(9);
        } else {
            row -= kvRows;
            weights = (const uint *)(((unsigned long long)P(14) << 32) | P(13));
            output = P(2);
            bias = P(10);
        }
    }
    float result = q8_dot_row(weights, arena, P(6) + TOKEN * P(7), row, P(3));
    if (LANE == 0) A[output + TOKEN * rows + row] = result + A[bias + row];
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

#define NORM(NAME, RMS, RESIDUAL) \
KERNEL NAME(ARGS) { \
    LOCAL float sums[64]; \
    uint width = P(2), lane = LANE; \
    uint src = P(0) + TOKEN * P(4) + GROUP_Y * P(3); \
    uint dst = P(1) + TOKEN * P(5) + GROUP_Y * width; \
    float square = 0.0f; \
    for (uint i = lane; i < width; i += 64) { \
        float value = A[src + i]; \
        if (RESIDUAL) { \
            value += A[P(8) + TOKEN * P(4) + GROUP_Y * P(3) + i]; \
            A[src + i] = value; \
        } \
        square = FMA(value, value, square); \
    } \
    sums[lane] = square; \
    BARRIER(); \
    for (uint shift = 32; shift; shift >>= 1) { \
        if (lane < shift) sums[lane] += sums[lane + shift]; \
        BARRIER(); \
    } \
    float norm = RSQRT((RMS ? sums[0] / width : sums[0]) + F32(P(7))); \
    for (uint i = lane; i < width; i += 64) A[dst + i] = A[src + i] * norm * (RMS ? A[P(6) + i] : 1.0f); \
}
NORM(rms_norm, 1, 0)
NORM(l2_norm, 0, 0)
NORM(residual_norm, 1, 1)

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
    uint count = P(15) ? arena[1] : arena[0] + TOKEN + 1;
    uint first = P(11) && P(11) < count ? count - P(11) : 0;
    if (X >= count || X < first) return;
    uint head = GROUP_Y, width = P(6), heads = P(7), kvHeads = P(8);
    uint kvHead = head / (heads / kvHeads);
    uint query = P(0) + (TOKEN * heads + head) * width;
    uint key = (X * kvHeads * 2 + kvHead) * width;
    float sum = 0.0f;
    for (uint col = 0; col < width; ++col) sum = FMA(A[query + col], S[key + col], sum);
    float temperature = P(13) ? 1.0f + F32(P(14)) * LOG(1.0f + (float)((arena[0] + TOKEN) / P(13))) : 1.0f;
    A[P(3) + (TOKEN * heads + head) * (P(9) + 1) + X] = sum * (F32(P(10)) * temperature);
}

KERNEL attention_softmax(ARGS) {
    LOCAL float reduction[64];
    uint count = P(15) ? arena[1] : arena[0] + TOKEN + 1;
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
    uint count = P(15) ? arena[1] : arena[0] + TOKEN + 1;
    uint first = P(11) && P(11) < count ? count - P(11) : 0;
    for (uint past = first; past < count; ++past)
        sum = FMA(S[past * kvWidth * 2 + value], A[src + past], sum);
    float result = sum / A[src + P(9)];
    if (P(5)) result *= sigmoid(A[P(5) + (TOKEN * heads + head) * width * 2 + width + channel]);
    A[P(4) + TOKEN * queryWidth + X] = result;
}

#ifdef __CUDACC__
#define ATTENTION_TILE_SIZE 64
#define ATTENTION_TILE_WORDS (ATTENTION_TILE_SIZE + 2)

DEVICE unsigned short half_from_float(float value) {
    unsigned short bits;
    asm("cvt.rn.f16.f32 %0, %1;" : "=h"(bits) : "f"(value));
    return bits;
}

DEVICE uint attention_cache_cell(uint position, uint cells) {
    return cells && position >= cells ? position % cells : position;
}

KERNEL rotary_kv_half(ARGS) {
    uint head = X >> 5, pair = X & 31, heads = P(5), kvHeads = P(6);
    if (head >= heads + kvHeads) return;
    uint metadata = P(4) + TOKEN * 5;
    uint position = arena[metadata + 4] ? 0 : arena[metadata + 1];
    float sine, cosine;
    sincosf((float)position * A[P(3) + pair], &sine, &cosine);
    if (head < heads) {
        uint index = P(0) + (TOKEN * heads + head) * 64 + pair;
        float left = A[index], right = A[index + 32];
        A[index] = left * cosine - right * sine;
        A[index + 32] = left * sine + right * cosine;
    } else {
        uint col = (head - heads) * 64 + pair, width = kvHeads * 64;
        uint source = TOKEN * width + col;
        uint destination = attention_cache_cell(arena[0] + TOKEN, P(7)) * width * 2 + col;
        unsigned short *cache = (unsigned short *)backing;
        float left = A[P(1) + source], right = A[P(1) + source + 32];
        cache[destination] = half_from_float(left * cosine - right * sine);
        cache[destination + 32] = half_from_float(left * sine + right * cosine);
        cache[destination + width] = half_from_float(A[P(2) + source]);
        cache[destination + width + 32] = half_from_float(A[P(2) + source + 32]);
    }
}

DEVICE uint attention_length(uint count, uint window) {
    return window != 0 && window < count ? window : count;
}

DEVICE uint attention_tile_offset(uint base, uint context, uint heads, uint head, uint token) {
    uint tiles = (context + ATTENTION_TILE_SIZE - 1) / ATTENTION_TILE_SIZE;
    return base + (token * heads + head) * tiles * ATTENTION_TILE_WORDS;
}

// Each block attends to one head and up to 64 cached tokens. Scores and
// probabilities stay in shared memory. Only the weighted value and the
// softmax statistics leave the block when there is more than one tile.
KERNEL attention_tile(ARGS) {
    uint count = arena[0] + TOKEN + 1;
    uint length = attention_length(count, P(11));
    uint start = GROUP_X * ATTENTION_TILE_SIZE;
    if (start >= length) return;
    uint first = count - length + start, size = min(length - start, (uint)ATTENTION_TILE_SIZE);
    uint head = GROUP_Y, heads = P(7), kvHeads = P(8);
    uint kvHead = head / (heads / kvHeads), kvStride = kvHeads * 64;
    uint query = P(0) + (TOKEN * heads + head) * 64;
    uint part = LANE & 7, item = LOCAL_ROW * 4 + (LANE >> 3);
    bool single = length <= ATTENTION_TILE_SIZE;
    LOCAL float stats[ATTENTION_TILE_WORDS], partial[4 * 64];
    float qLow[4], qHigh[4];
    #pragma unroll
    for (uint j = 0; j < 4; ++j) {
        uint col = (part + j * 8) * 2;
        qLow[j] = A[query + col];
        qHigh[j] = A[query + col + 1];
    }
    for (uint i = item; i < ATTENTION_TILE_SIZE; i += 16) {
        float dot = 0.0f;
        if (i < size) {
            uint key = attention_cache_cell(first + i, P(13)) * kvStride + kvHead * 32 + part;
            #pragma unroll
            for (uint j = 0; j < 4; ++j) {
                uint pair = backing[key + j * 8];
                dot = FMA(qLow[j], half_bits(pair), dot);
                dot = FMA(qHigh[j], half_bits(pair >> 16), dot);
            }
        }
        for (uint step = 4; step > 0; step >>= 1)
            dot += __shfl_xor_sync(0xffffffff, dot, step, 8);
        if (part == 0) stats[i] = i < size ? dot * F32(P(10)) : NEG;
    }
    BARRIER();
    if (LOCAL_ROW == 0) {
        float sink = single && P(12) ? A[P(12) + head] : NEG;
        float peak = MAX(sink, MAX(stats[LANE], stats[LANE + 32]));
        for (uint step = 16; step > 0; step >>= 1)
            peak = MAX(peak, __shfl_xor_sync(0xffffffff, peak, step));
        float low = __expf(stats[LANE] - peak), high = __expf(stats[LANE + 32] - peak);
        stats[LANE] = low;
        stats[LANE + 32] = high;
        float sum = low + high;
        if (LANE == 0 && single && P(12)) sum += __expf(sink - peak);
        sum = sum32(sum, LANE, 0, 0);
        if (LANE == 0) {
            stats[64] = peak;
            stats[65] = sum;
        }
    }
    BARRIER();
    float low = 0.0f, high = 0.0f;
    for (uint i = LOCAL_ROW; i < size; i += 4) {
        uint value = attention_cache_cell(first + i, P(13)) * kvStride + kvHeads * 32 + kvHead * 32 + LANE;
        uint v = backing[value];
        low = FMA(stats[i], half_bits(v), low);
        high = FMA(stats[i], half_bits(v >> 16), high);
    }
    partial[LOCAL_ROW * 64 + LANE * 2] = low;
    partial[LOCAL_ROW * 64 + LANE * 2 + 1] = high;
    BARRIER();
    if (LOCAL_ROW == 0) {
        uint col = LANE * 2;
        for (uint row = 1; row < 4; ++row) {
            low += partial[row * 64 + col];
            high += partial[row * 64 + col + 1];
        }
        if (single) {
            uint target = P(4) + (TOKEN * heads + head) * 64 + col;
            A[target] = low / stats[65];
            A[target + 1] = high / stats[65];
        } else {
            uint target = attention_tile_offset(P(3), P(9), heads, head, TOKEN) + GROUP_X * ATTENTION_TILE_WORDS;
            A[target + col] = low;
            A[target + col + 1] = high;
            if (LANE == 0) {
                A[target + 64] = stats[64];
                A[target + 65] = stats[65];
            }
        }
    }
}

KERNEL attention_merge(ARGS) {
    uint length = attention_length(arena[0] + TOKEN + 1, P(11));
    if (length <= ATTENTION_TILE_SIZE) return;
    uint tiles = (length + ATTENTION_TILE_SIZE - 1) / ATTENTION_TILE_SIZE;
    uint head = GROUP_X, heads = P(7);
    uint start = attention_tile_offset(P(3), P(9), heads, head, TOKEN);
    float sink = P(12) ? A[P(12) + head] : NEG;
    float peak = sink;
    for (uint tile = 0; tile < tiles; ++tile)
        peak = MAX(peak, A[start + tile * ATTENTION_TILE_WORDS + 64]);
    float sum = P(12) ? __expf(sink - peak) : 0.0f, result = 0.0f;
    for (uint tile = 0; tile < tiles; ++tile) {
        uint index = start + tile * ATTENTION_TILE_WORDS;
        float scale = __expf(A[index + 64] - peak);
        sum = FMA(scale, A[index + 65], sum);
        result = FMA(scale, A[index + LANE], result);
    }
    A[P(4) + (TOKEN * heads + head) * 64 + LANE] = result / sum;
}
#endif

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

DEVICE int candidate_better(float score, uint id, float other, uint otherId) {
    return score > other || (score == other && id < otherId);
}

// The Kth strongest tile winner gives a lower bound for the global Kth
// score. Keep the token ID in the comparison to handle ties exactly.
KERNEL candidate_cutoff(ARGS) {
    LOCAL float scores[256];
    LOCAL uint ids[256];
    for (uint tile = LANE; tile < 256; tile += 64) {
        uint id = tile < P(4) ? arena[P(2) + tile] : 0xffffffffu;
        bool valid = id < P(1) && id / P(3) == tile;
        float score = valid ? A[P(0) + id] : F32(0xff800000u);
        if (isnan(score)) valid = false;
        scores[tile] = valid ? score : F32(0xff800000u);
        ids[tile] = valid ? id : 0xffffffffu;
    }
    BARRIER();
    for (uint size = 2; size <= 256; size <<= 1) {
        for (uint stride = size >> 1; stride; stride >>= 1) {
            for (uint i = LANE; i < 256; i += 64) {
                uint other = i ^ stride;
                if (other <= i) continue;
                float a = scores[i], b = scores[other];
                uint left = ids[i], right = ids[other];
                if (candidate_better(a, left, b, right) != ((i & size) == 0)) {
                    scores[i] = b;
                    scores[other] = a;
                    ids[i] = right;
                    ids[other] = left;
                }
            }
            BARRIER();
        }
    }
    if (LANE == 0) {
        uint k = arena[2], cutoff = k && k <= P(4) ? ids[k - 1] : 0xffffffffu;
        arena[P(5)] = cutoff == 0xffffffffu ? P(6) + 1 : 0;
        arena[P(5) + 1] = cutoff;
    }
}

KERNEL candidate_gather(ARGS) {
    uint id = X, cutoff = arena[P(5) + 1];
    if (id >= P(1) || cutoff == 0xffffffffu) return;
    float score = A[P(0) + id];
    if (isnan(score)) {
#ifdef __CUDACC__
        atomicMax(arena + P(5), P(6) + 1);
#else
        atomic_max((volatile GLOBAL uint *)arena + P(5), P(6) + 1);
#endif
        return;
    }
    if (!candidate_better(score, id, A[P(0) + cutoff], cutoff) && id != cutoff) return;
#ifdef __CUDACC__
    uint slot = atomicAdd(arena + P(5), 1);
#else
    uint slot = atomic_inc((volatile GLOBAL uint *)arena + P(5));
#endif
    if (slot < P(6)) {
        uint output = P(5) + 2 + slot * 2;
        arena[output] = id;
        A[output + 1] = score;
    }
}
