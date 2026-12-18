/*
 * Copyright (c) 2022 Ben Avison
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

#include "libavcodec/avcodec.h"
#include "libavcodec/idctdsp.h"
#include "libavcodec/simple_idct.h"

#include "libavutil/common.h"
#include "libavutil/internal.h"
#include "libavutil/intreadwrite.h"
#include "libavutil/mem_internal.h"

#define IDCTDSP_TEST(func) { #func, offsetof(IDCTDSPContext, func) },

typedef struct {
    const char *name;
    size_t offset;
} test;

#define RANDOMIZE_BUFFER16(name, size)          \
    do {                                        \
        int i;                                  \
        for (i = 0; i < size; ++i) {            \
            uint16_t r = rnd() % 0x201 - 0x100; \
            AV_WN16A(name##0 + i, r);           \
            AV_WN16A(name##1 + i, r);           \
        }                                       \
    } while (0)

#define RANDOMIZE_BUFFER8(name, size)         \
    do {                                      \
        int i;                                \
        for (i = 0; i < size; ++i) {          \
            uint8_t r = rnd();                \
            name##0[i] = r;                   \
            name##1[i] = r;                   \
        }                                     \
    } while (0)

static void check_add_put_clamped(void)
{
    /* Source buffers are only as big as needed, since any over-read won't affect results */
    LOCAL_ALIGNED_16(int16_t, src0, [64]);
    LOCAL_ALIGNED_16(int16_t, src1, [64]);
    /* Destination buffers have borders of one row above/below and 8 columns left/right to catch overflows */
    LOCAL_ALIGNED_8(uint8_t, dst0, [10 * 24]);
    LOCAL_ALIGNED_8(uint8_t, dst1, [10 * 24]);

    AVCodecContext avctx = { 0 };
    IDCTDSPContext h;

    const test tests[] = {
        IDCTDSP_TEST(add_pixels_clamped)
        IDCTDSP_TEST(put_pixels_clamped)
        IDCTDSP_TEST(put_signed_pixels_clamped)
    };

    ff_idctdsp_init(&h, &avctx);

    for (size_t t = 0; t < FF_ARRAY_ELEMS(tests); ++t) {
        void (*func)(const int16_t *, uint8_t * ptrdiff_t) = *(void **)((intptr_t) &h + tests[t].offset);
        if (check_func(func, "idctdsp.%s", tests[t].name)) {
            declare_func(void, const int16_t *, uint8_t *, ptrdiff_t);
            RANDOMIZE_BUFFER16(src, 64);
            RANDOMIZE_BUFFER8(dst, 10 * 24);
            call_ref(src0, dst0 + 24 + 8, 24);
            call_new(src1, dst1 + 24 + 8, 24);
            if (memcmp(dst0, dst1, 10 * 24))
                fail();
            bench_new(src1, dst1 + 24 + 8, 24);
        }
    }
}

static void check_simple_idct_highbd(void)
{
    LOCAL_ALIGNED_16(int16_t, blk0, [64]);
    LOCAL_ALIGNED_16(int16_t, blk1, [64]);
    LOCAL_ALIGNED_16(uint16_t, dst0, [8 * 16]);
    LOCAL_ALIGNED_16(uint16_t, dst1, [8 * 16]);
    static const int bitdepths[] = {
        10,
#if ARCH_AARCH64
        12,
#endif
    };

    for (size_t bi = 0; bi < FF_ARRAY_ELEMS(bitdepths); bi++) {
        AVCodecContext avctx = { 0 };
        IDCTDSPContext h = { 0 };
        avctx.bits_per_raw_sample = bitdepths[bi];
        avctx.idct_algo = FF_IDCT_AUTO;
        ff_idctdsp_init(&h, &avctx);

        if (check_func(h.idct_put, "idctdsp.simple_idct%d_put", bitdepths[bi])) {
            declare_func(void, uint8_t *, ptrdiff_t, int16_t *);
            for (int mode = 0; mode < 2; mode++) {
                memset(blk0, 0, 64 * sizeof(int16_t));
                memset(blk1, 0, 64 * sizeof(int16_t));
                for (int i = 0; i < 64; i++) {
                    int16_t v = (mode == 0)
                        ? (int16_t)((rnd() % 1025) - 512)
                        : ((i & 7) == 0 ? (int16_t)((rnd() % 8193) - 4096) : 0);
                    blk0[i] = v;
                    blk1[h.idct_permutation[i]] = v;
                }
                memset(dst0, 0x55, 8 * 16 * sizeof(uint16_t));
                memset(dst1, 0x55, 8 * 16 * sizeof(uint16_t));
                if (bitdepths[bi] == 10)
                    ff_simple_idct_put_int16_10bit((uint8_t *)dst0, 16 * sizeof(uint16_t), blk0);
                else
                    ff_simple_idct_put_int16_12bit((uint8_t *)dst0, 16 * sizeof(uint16_t), blk0);
                call_new((uint8_t *)dst1, 16 * sizeof(uint16_t), blk1);
                if (memcmp(dst0, dst1, 8 * 16 * sizeof(uint16_t))) {
                    fail();
                    break;
                }
            }
            for (int i = 0; i < 64; i++)
                blk1[h.idct_permutation[i]] = (int16_t)((rnd() % 4097) - 2048);
            bench_new((uint8_t *)dst1, 16 * sizeof(uint16_t), blk1);
        }
    }
}

void checkasm_check_idctdsp(void)
{
    check_add_put_clamped();
    check_simple_idct_highbd();
    report("idctdsp");
}
