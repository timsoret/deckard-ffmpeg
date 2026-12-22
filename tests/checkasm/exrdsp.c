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
}
