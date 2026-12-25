/*
 * Copyright (c) 2017 James Almer
 *
 * This file is part of FFmpeg.
 *
 * FFmpeg is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * (at your option) any later version.
 *
 * FFmpeg is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License along
 * with FFmpeg; if not, write to the Free Software Foundation, Inc.,
 * 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.
 */

#include <string.h>

#include "checkasm.h"
#include "libavcodec/defs.h"
#include "libavcodec/exrdsp.h"
#include "libavutil/intfloat.h"
#include "libavutil/intreadwrite.h"
#include "libavutil/mem_internal.h"

#define BUF_SIZE 5120
#define PADDED_BUF_SIZE BUF_SIZE+AV_INPUT_BUFFER_PADDING_SIZE*2

#define randomize_buffers()                 \
    do {                                    \
        int i;                              \
        for (i = 0; i < BUF_SIZE; i += 4) { \
            uint32_t r = rnd();             \
            AV_WN32A(src + i, r);           \
        }                                   \
    } while (0)

static void check_reorder_pixels(void) {
    LOCAL_ALIGNED_32(uint8_t, src,     [PADDED_BUF_SIZE]);
    LOCAL_ALIGNED_32(uint8_t, dst_ref, [PADDED_BUF_SIZE]);
    LOCAL_ALIGNED_32(uint8_t, dst_new, [PADDED_BUF_SIZE]);

    declare_func(void, uint8_t *dst, const uint8_t *src, ptrdiff_t size);

    memset(src,     0, PADDED_BUF_SIZE);
    memset(dst_ref, 0, PADDED_BUF_SIZE);
    memset(dst_new, 0, PADDED_BUF_SIZE);
    randomize_buffers();
    call_ref(dst_ref, src, BUF_SIZE);
    call_new(dst_new, src, BUF_SIZE);
    if (memcmp(dst_ref, dst_new, BUF_SIZE))
        fail();
    bench_new(dst_new, src, BUF_SIZE);
}

static void check_predictor(void) {
    LOCAL_ALIGNED_32(uint8_t, src,     [PADDED_BUF_SIZE]);
    LOCAL_ALIGNED_32(uint8_t, dst_ref, [PADDED_BUF_SIZE]);
    LOCAL_ALIGNED_32(uint8_t, dst_new, [PADDED_BUF_SIZE]);

    declare_func(void, uint8_t *src, ptrdiff_t size);

    memset(src,     0, PADDED_BUF_SIZE);
    randomize_buffers();
    memcpy(dst_ref, src, PADDED_BUF_SIZE);
    memcpy(dst_new, src, PADDED_BUF_SIZE);
    call_ref(dst_ref, BUF_SIZE);
    call_new(dst_new, BUF_SIZE);
    if (memcmp(dst_ref, dst_new, BUF_SIZE))
        fail();
    bench_new(dst_new, BUF_SIZE);
}

static void check_b44_unpack_block(void)
{
    LOCAL_ALIGNED_32(uint8_t, src,     [64]);
    LOCAL_ALIGNED_32(uint8_t, dst_ref, [4 * 64]);
    LOCAL_ALIGNED_32(uint8_t, dst_new, [4 * 64]);

    declare_func(void, uint8_t *dst, ptrdiff_t stride, const uint8_t src[14]);

    for (int shift = 0; shift < 16; shift++) {
        memset(dst_ref, 0xaa, sizeof(dst_ref));
        memset(dst_new, 0xaa, sizeof(dst_new));
        for (int i = 0; i < 14; i++)
            src[i] = (uint8_t)rnd();
        src[2] = (src[2] & 0xc3) | (shift << 2);
        call_ref(dst_ref, 48, src);
        call_new(dst_new, 48, src);
        if (memcmp(dst_ref, dst_new, sizeof(dst_ref)))
            fail();
    }
    bench_new(dst_new, 48, src);
}

static void check_wav_decode_p1(void)
{
    const int widths[] = { 1, 2, 3, 13, 31, 32, 33, 63, 64, 65, 255, 3840 };
    LOCAL_ALIGNED_32(uint16_t, r0_ref, [3840 + 16]);
    LOCAL_ALIGNED_32(uint16_t, r1_ref, [3840 + 16]);
    LOCAL_ALIGNED_32(uint16_t, r0_new, [3840 + 16]);
    LOCAL_ALIGNED_32(uint16_t, r1_new, [3840 + 16]);

    declare_func(void, uint16_t *r0, uint16_t *r1, int nx);

    for (int k = 0; k < FF_ARRAY_ELEMS(widths); k++) {
        int nx = widths[k];
        for (int i = 0; i < nx + 8; i++) {
            r0_ref[i] = r0_new[i] = (uint16_t)rnd();
            r1_ref[i] = r1_new[i] = (uint16_t)rnd();
        }
        call_ref(r0_ref, r1_ref, nx);
        call_new(r0_new, r1_new, nx);
        if (memcmp(r0_ref, r0_new, (nx + 8) * sizeof(uint16_t)) ||
            memcmp(r1_ref, r1_new, (nx + 8) * sizeof(uint16_t)))
            fail();
    }
    bench_new(r0_new, r1_new, 3840);
}

static void check_pxr24_half(void)
{
    const int widths[] = { 1, 7, 13, 15, 16, 17, 31, 32, 65, 1920 };
    LOCAL_ALIGNED_32(uint8_t, hi,      [1920 + 32]);
    LOCAL_ALIGNED_32(uint8_t, lo,      [1920 + 32]);
    LOCAL_ALIGNED_32(uint8_t, dst_ref, [1920 * 2 + 32]);
    LOCAL_ALIGNED_32(uint8_t, dst_new, [1920 * 2 + 32]);

    declare_func(void, uint8_t *dst, const uint8_t *hi, const uint8_t *lo, ptrdiff_t width);

    for (int k = 0; k < FF_ARRAY_ELEMS(widths); k++) {
        int w = widths[k];
        memset(dst_ref, 0x55, sizeof(dst_ref));
        memset(dst_new, 0x55, sizeof(dst_new));
        for (int i = 0; i < w + 16; i++) {
            hi[i] = (uint8_t)rnd();
            lo[i] = (uint8_t)rnd();
        }
        call_ref(dst_ref, hi, lo, w);
        call_new(dst_new, hi, lo, w);
        if (memcmp(dst_ref, dst_new, sizeof(dst_ref)))
            fail();
    }
    bench_new(dst_new, hi, lo, 1920);
}

static void check_dwa_idct_8x8(const float coef[7])
{
    LOCAL_ALIGNED_32(float, blk_ref, [64]);
    LOCAL_ALIGNED_32(float, blk_new, [64]);

    declare_func(void, float *block, const float coef[7]);

    for (int t = 0; t < 16; t++) {
        for (int i = 0; i < 64; i++) {
            float v = ((int32_t)(rnd() & 0xffff) - 32768) / 1024.0f;
            blk_ref[i] = blk_new[i] = v;
        }
        call_ref(blk_ref, coef);
        call_new(blk_new, coef);
        if (memcmp(blk_ref, blk_new, 64 * sizeof(float)))
            fail();
    }
    bench_new(blk_new, coef);
}

static void check_reorder_and_predict(const ExrDSPContext *h)
{
    const ptrdiff_t sizes[] = {
        1, 2, 3, 4, 15, 16, 17, 31, 32, 33, 63, 64, 65,
        127, 128, 129, 255, 256, 257, 511, 512, BUF_SIZE - 1, BUF_SIZE
    };
    LOCAL_ALIGNED_32(uint8_t, src,     [PADDED_BUF_SIZE]);
    LOCAL_ALIGNED_32(uint8_t, dst_ref, [PADDED_BUF_SIZE]);
    LOCAL_ALIGNED_32(uint8_t, dst_new, [PADDED_BUF_SIZE]);
    LOCAL_ALIGNED_32(uint8_t, rt_tmp,  [PADDED_BUF_SIZE]);
    LOCAL_ALIGNED_32(uint8_t, rt_out,  [PADDED_BUF_SIZE]);

    declare_func(void, uint8_t *dst, const uint8_t *src, ptrdiff_t size);

    for (int k = 0; k < FF_ARRAY_ELEMS(sizes); k++) {
        ptrdiff_t sz = sizes[k];
        memset(src,     0x33, PADDED_BUF_SIZE);
        memset(dst_ref, 0xaa, PADDED_BUF_SIZE);
        memset(dst_new, 0xaa, PADDED_BUF_SIZE);
        for (ptrdiff_t i = 0; i < sz; i++)
            src[i] = (uint8_t)rnd();

        call_ref(dst_ref, src, sz);
        call_new(dst_new, src, sz);
        if (memcmp(dst_ref, dst_new, PADDED_BUF_SIZE))
            fail();

        /* Verify exact inverse round-trip via decoder predictor + reorder_pixels */
        if ((sz & 1) == 0) {
            memcpy(rt_tmp, dst_new, sz);
            h->predictor(rt_tmp, sz);
            h->reorder_pixels(rt_out, rt_tmp, sz);
            if (memcmp(rt_out, src, sz))
                fail();
        }
    }

    bench_new(dst_new, src, BUF_SIZE);
}

static void check_float_to_half(void)
{
    static const uint32_t edge_bits[] = {
        0x00000000u, 0x80000000u, /* +0.0, -0.0 */
        0x00000001u, 0x80000001u, /* min f32 subnormal */
        0x32FFFFFFu, 0xB2FFFFFFu, /* below 2^-25 -> +-0 */
        0x33000000u, 0xB3000000u, /* exact 2^-25 tie-to-even -> +-0 */
        0x33000001u, 0xB3000001u, /* 2^-25 + ulp -> +-0x0001 */
        0x33800000u, 0xB3800000u, /* 2^-24 -> +-0x0001 */
        0x33C00000u, 0xB3C00000u, /* subnormal tie 1.5*2^-24 -> +-0x0002 */
        0x34000000u, 0x34200000u, /* 2*2^-24, 2.5*2^-24 tie -> 2 */
        0x387FDFFFu, 0x387FE000u, /* largest subnormal & carry to min normal 0x0400 */
        0xB87FDFFFu, 0xB87FE000u, /* negative subnormal->normal boundary */
        0x38800000u, 0xB8800000u, /* smallest normal +-2^-14 */
        0x3F800000u, 0xBF800000u, /* +1.0, -1.0 */
        0x3F800FFFu, 0x3F801000u, /* tie-to-even even LSB (0x3C00) */
        0x3F801001u, 0x3F802FFFu, /* above tie -> 0x3C01 */
        0x3F803000u, 0xBF803000u, /* tie-to-even odd LSB -> 0x3C02 / 0xBC02 */
        0x477FE000u, 0x477FEFFFu, /* max finite half 65504.0 -> 0x7BFF */
        0x477FF000u, 0xC77FF000u, /* 65520.0 overflow tie -> +-Inf */
        0x47800000u, 0xC7800000u, /* 65536.0 overflow -> +-Inf */
        0x7F7FFFFFu, 0xFF7FFFFFu, /* +-FLT_MAX -> +-Inf */
        0x7F800000u, 0xFF800000u, /* +Inf, -Inf */
        0x7FC00000u, 0xFFC00000u, /* +qNaN, -qNaN */
        0x7FD54000u, 0xFFD54000u, /* payload qNaN */
        0x7F800001u, 0xFF800001u, /* sNaN quietized */
        0x7F802000u, 0xFF802000u, /* sNaN with high payload bits */
    };
    const ptrdiff_t counts[] = {
        0, 1, 2, 3, 4, 5, 7, 8, 9, 15, 16, 17, 31, 32, 33,
        63, 64, 65, 127, 128, 129, 3840
    };
    LOCAL_ALIGNED_32(float,    src,     [3840 + 32]);
    LOCAL_ALIGNED_32(uint16_t, dst_ref, [3840 + 32]);
    LOCAL_ALIGNED_32(uint16_t, dst_new, [3840 + 32]);

    declare_func(void, uint16_t *dst, const float *src, ptrdiff_t n);

    /* 1. Exhaustive edge-case table across aligned & unaligned offsets */
    for (int off = 0; off < 4; off++) {
        ptrdiff_t n = FF_ARRAY_ELEMS(edge_bits);
        memset(dst_ref, 0x55, (3840 + 32) * sizeof(uint16_t));
        memset(dst_new, 0x55, (3840 + 32) * sizeof(uint16_t));
        for (ptrdiff_t i = 0; i < n; i++)
            src[off + i] = av_int2float(edge_bits[i]);

        call_ref(dst_ref + off, src + off, n);
        call_new(dst_new + off, src + off, n);
        if (memcmp(dst_ref, dst_new, (3840 + 32) * sizeof(uint16_t)))
            fail();
    }

    /* 2. Sweep widths with mixed normal, subnormal, extreme, and random bit patterns */
    for (int k = 0; k < FF_ARRAY_ELEMS(counts); k++) {
        ptrdiff_t n = counts[k];
        memset(dst_ref, 0x55, (3840 + 32) * sizeof(uint16_t));
        memset(dst_new, 0x55, (3840 + 32) * sizeof(uint16_t));
        for (ptrdiff_t i = 0; i < n; i++) {
            uint32_t r = rnd();
            if ((i & 7) == 0)
                src[i] = av_int2float(edge_bits[r % FF_ARRAY_ELEMS(edge_bits)]);
            else if ((i & 3) == 1)
                src[i] = av_int2float(r); /* arbitrary IEEE-754 bit pattern */
            else
                src[i] = ((int32_t)(r & 0xffff) - 32768) / 1024.0f;
        }
        call_ref(dst_ref, src, n);
        call_new(dst_new, src, n);
        if (memcmp(dst_ref, dst_new, (3840 + 32) * sizeof(uint16_t)))
            fail();
    }

    /* Benchmark realistic finite HDR float32 scanline (3840 pixels) */
    for (int i = 0; i < 3840; i++)
        src[i] = (float)(rnd() & 0xffff) / 4096.0f;
    bench_new(dst_new, src, 3840);
}

static int rle_decompress_ref(uint8_t *dst, int64_t dst_size,
                              const uint8_t *src, int64_t src_size)
{
    int64_t si = 0, di = 0;
    while (si < src_size) {
        int8_t c = (int8_t)src[si++];
        if (c < 0) {
            int count = -c;
            if (di + count > dst_size || si + count > src_size)
                return -1;
            memcpy(dst + di, src + si, count);
            di += count;
            si += count;
        } else {
            int count = c + 1;
            if (di + count > dst_size || si + 1 > src_size)
                return -1;
            memset(dst + di, src[si++], count);
            di += count;
        }
    }
    return di == dst_size ? 0 : -1;
}

static void check_rle_compress(void)
{
    const int64_t sizes[] = {
        0, 1, 2, 3, 4, 5, 6, 15, 16, 17, 31, 32, 33, 34, 35, 36,
        63, 64, 65, 126, 127, 128, 129, 130, 255, 256, 257, 512, 4096
    };
    LOCAL_ALIGNED_32(uint8_t, src,     [4096 + 64]);
    LOCAL_ALIGNED_32(uint8_t, dst_ref, [4096 * 2 + 64]);
    LOCAL_ALIGNED_32(uint8_t, dst_new, [4096 * 2 + 64]);
    LOCAL_ALIGNED_32(uint8_t, rt_dec,  [4096 + 64]);

    declare_func(int64_t, uint8_t *out, int64_t out_size, const uint8_t *in, int64_t in_size);

    /* 1. Targeted 2-byte-tail regression & corner patterns */
    {
        static const uint8_t tail_cases[][10] = {
            { 6, 6 },
            { 1, 6, 6 },
            { 1, 2, 3, 4, 6, 6 },
            { 5, 5, 6, 6 },
            { 5, 5, 6, 6, 6 },
            { 1, 2, 6, 6, 6, 7, 7 },
            { 9, 9, 9, 9, 8, 8 },
        };
        static const int64_t tail_lens[] = { 2, 3, 6, 4, 5, 7, 6 };

        for (int c = 0; c < FF_ARRAY_ELEMS(tail_lens); c++) {
            int64_t sz = tail_lens[c];
            int64_t out_cap = sz * 2 + 4;
            int64_t r_ref, r_new;

            memcpy(src, tail_cases[c], sz);
            memset(dst_ref, 0xaa, out_cap + 32);
            memset(dst_new, 0xaa, out_cap + 32);
            r_ref = call_ref(dst_ref, out_cap, src, sz);
            r_new = call_new(dst_new, out_cap, src, sz);
            if (r_ref <= 0 || r_new != r_ref ||
                memcmp(dst_ref, dst_new, out_cap + 32) ||
                rle_decompress_ref(rt_dec, sz, dst_new, r_new) < 0 ||
                memcmp(rt_dec, src, sz))
                fail();
        }
    }

    /* 2. Pattern & length sweep (constant, random, mixed runs+literals) */
    for (int mode = 0; mode < 3; mode++) {
        for (int k = 0; k < FF_ARRAY_ELEMS(sizes); k++) {
            int64_t sz = sizes[k];
            int64_t out_cap = sz * 2 + 16;
            int64_t r_ref, r_new;

            if (mode == 0) {
                memset(src, 0x80, sz);
            } else if (mode == 1) {
                for (int64_t i = 0; i < sz; i++)
                    src[i] = (uint8_t)rnd();
            } else {
                int64_t i = 0;
                while (i < sz) {
                    int64_t chunk = 1 + (rnd() % 45);
                    if (i + chunk > sz)
                        chunk = sz - i;
                    if (rnd() & 1) {
                        memset(src + i, (uint8_t)(rnd() & 3 ? 0x80 : rnd()), chunk);
                    } else {
                        for (int64_t j = 0; j < chunk; j++)
                            src[i + j] = (uint8_t)rnd();
                    }
                    i += chunk;
                }
            }

            memset(dst_ref, 0xaa, out_cap + 32);
            memset(dst_new, 0xaa, out_cap + 32);
            r_ref = call_ref(dst_ref, out_cap, src, sz);
            r_new = call_new(dst_new, out_cap, src, sz);
            if (r_new != r_ref || memcmp(dst_ref, dst_new, out_cap + 32))
                fail();
            if (sz > 0) {
                if (r_new <= 0 ||
                    rle_decompress_ref(rt_dec, sz, dst_new, r_new) < 0 ||
                    memcmp(rt_dec, src, sz))
                    fail();
            }

            /* Tight out_size overflow check */
            if (r_ref > 0) {
                int64_t tight = r_ref - 1;
                memset(dst_ref, 0x55, out_cap + 32);
                memset(dst_new, 0x55, out_cap + 32);
                int64_t o_ref = call_ref(dst_ref, tight, src, sz);
                int64_t o_new = call_new(dst_new, tight, src, sz);
                if (o_ref != -1 || o_new != -1)
                    fail();
                /* Verify zero overwrite past tight */
                if (memcmp(dst_ref + tight, dst_new + tight, 32))
                    fail();
            }
        }
    }

    /* Realistic mixed EXR predicted data for benchmark */
    {
        int64_t i = 0;
        while (i < 4096) {
            int64_t chunk = 8 + (rnd() % 56);
            if (i + chunk > 4096)
                chunk = 4096 - i;
            if (rnd() & 1) {
                memset(src + i, 0x80, chunk);
            } else {
                for (int64_t j = 0; j < chunk; j++)
                    src[i + j] = (uint8_t)rnd();
            }
            i += chunk;
        }
        bench_new(dst_new, 4096 * 2, src, 4096);
    }
}

void checkasm_check_exrdsp(void)
{
    ExrDSPContext h;

    ff_exrdsp_init(&h);

    if (check_func(h.reorder_pixels, "reorder_pixels"))
        check_reorder_pixels();

    report("reorder_pixels");

    if (check_func(h.predictor, "predictor"))
        check_predictor();

    report("predictor");

    if (check_func(h.b44_unpack_block, "b44_unpack_block"))
        check_b44_unpack_block();

    report("b44_unpack_block");

    if (check_func(h.wav_decode_14_p1, "wav_decode_14_p1"))
        check_wav_decode_p1();

    report("wav_decode_14_p1");

    if (check_func(h.wav_decode_16_p1, "wav_decode_16_p1"))
        check_wav_decode_p1();

    report("wav_decode_16_p1");

    if (check_func(h.pxr24_half, "pxr24_half"))
        check_pxr24_half();

    report("pxr24_half");

    if (check_func(h.dwa_idct_8x8, "dwa_idct_8x8"))
        check_dwa_idct_8x8(h.dwa_idct_coefs);

    report("dwa_idct_8x8");

    if (check_func(h.reorder_and_predict, "reorder_and_predict"))
        check_reorder_and_predict(&h);

    report("reorder_and_predict");

    if (check_func(h.float_to_half, "float_to_half"))
        check_float_to_half();

    report("float_to_half");

    if (check_func(h.rle_compress, "rle_compress"))
        check_rle_compress();

    report("rle_compress");
}
