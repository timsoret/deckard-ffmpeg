/*
 * Copyright (c) 2026 Deckard Player / Tim Soret
 *
 * This file is part of FFmpeg.
 *
 * FFmpeg is free software; you can redistribute it and/or
 * modify it under the terms of the GNU Lesser General Public
 * License as published by the Free Software Foundation; either
 * version 2.1 of the License, or (at your option) any later version.
 *
 * FFmpeg is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
 * Lesser General Public License for more details.
 *
 * You should have received a copy of the GNU Lesser General Public
 * License along with FFmpeg; if not, write to the Free Software
 * Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA
 */

#include <string.h>

#include "libavutil/mem_internal.h"
#include "libavcodec/gifdsp.h"
#include "checkasm.h"

#define TEST_WIDTH 1920

static void randomize_bytes(uint8_t *buf, int len, uint8_t mask)
{
    for (int i = 0; i < len; i++)
        buf[i] = (uint8_t)(rnd() & mask);
}

static void check_unpack(GifDSPContext *dsp)
{
    LOCAL_ALIGNED_32(uint8_t,  src,  [256]);
    LOCAL_ALIGNED_32(uint16_t, dst0, [80]);
    LOCAL_ALIGNED_32(uint16_t, dst1, [80]);

    declare_func(int, const uint8_t *src, int bitpos, int code_bits,
                 uint16_t *dst, int count, int clear_code);

    if (check_func(dsp->unpack_lzw_codes, "gif_unpack_lzw_codes")) {
        static const int counts[] = { 1, 7, 15, 16, 17, 31, 32, 33, 48, 63, 64 };
        for (int bits = 9; bits <= 12; bits++) {
            int clear_code = 1 << (bits - 1);
            if (bits == 12) clear_code = 256;
            for (int bit_off = 0; bit_off < 8; bit_off++) {
                for (int ci = 0; ci < FF_ARRAY_ELEMS(counts); ci++) {
                    int cnt = counts[ci];
                    randomize_bytes(src, 256, 0xff);
                    memset(dst0, 0xaa, 80 * sizeof(uint16_t));
                    memset(dst1, 0xaa, 80 * sizeof(uint16_t));

                    int r0 = call_ref(src, bit_off, bits, dst0, cnt, clear_code);
                    int r1 = call_new(src, bit_off, bits, dst1, cnt, clear_code);
                    if (r0 != r1 || (r0 > 0 && memcmp(dst0, dst1, (size_t)r0 * sizeof(uint16_t)))) {
                        fail();
                        return;
                    }

                    /* Also test bitpos >= 8 (byte + bit offset) */
                    int bp = 24 + bit_off;
                    r0 = call_ref(src, bp, bits, dst0, cnt, clear_code);
                    r1 = call_new(src, bp, bits, dst1, cnt, clear_code);
                    if (r0 != r1 || (r0 > 0 && memcmp(dst0, dst1, (size_t)r0 * sizeof(uint16_t)))) {
                        fail();
                        return;
                    }
                }
            }
        }
        /* Benchmark 12-bit byte-aligned (dominant photo GIF case) */
        randomize_bytes(src, 256, 0xff);
        bench_new(src, 0, 12, dst1, 64, 256);
    }
}

static void check_palette_and_composite(GifDSPContext *dsp)
{
    LOCAL_ALIGNED_64(uint32_t, pal0,   [256]);
    LOCAL_ALIGNED_64(uint32_t, pal1,   [256]);
    LOCAL_ALIGNED_64(uint8_t,  pl0,    [3 * 256]);
    LOCAL_ALIGNED_64(uint8_t,  pl1,    [3 * 256]);
    LOCAL_ALIGNED_32(uint8_t,  rgb24,  [256 * 3 + 32]);
    LOCAL_ALIGNED_64(uint8_t,  idx,    [TEST_WIDTH + 64]);
    LOCAL_ALIGNED_64(uint32_t, dst0,   [TEST_WIDTH + 64]);
    LOCAL_ALIGNED_64(uint32_t, dst1,   [TEST_WIDTH + 64]);
    LOCAL_ALIGNED_64(uint32_t, prev,   [TEST_WIDTH + 64]);

    static const int widths[] = { 1, 7, 15, 16, 17, 31, 32, 33, 63, 64, 65, 127, 128, 312, TEST_WIDTH };

    /* 1. read_palette */
    if (check_func(dsp->read_palette, "gif_read_palette")) {
        declare_func(void, uint32_t *pal, uint8_t *pal_planar, const uint8_t *src, int count);
        static const int pcounts[] = { 2, 4, 8, 16, 32, 64, 128, 256 };
        randomize_bytes(rgb24, 256 * 3 + 32, 0xff);
        for (int i = 0; i < FF_ARRAY_ELEMS(pcounts); i++) {
            int n = pcounts[i];
            memset(pal0, 0, 256 * sizeof(uint32_t)); memset(pal1, 0, 256 * sizeof(uint32_t));
            memset(pl0,  0, 3 * 256);                memset(pl1,  0, 3 * 256);
            call_ref(pal0, pl0, rgb24, n);
            call_new(pal1, pl1, rgb24, n);
            if (memcmp(pal0, pal1, 256 * sizeof(uint32_t)) || memcmp(pl0, pl1, 3 * 256)) {
                fail();
                return;
            }
        }
        bench_new(pal1, pl1, rgb24, 256);
    }

    /* Populate valid 256-entry palette for expansion/composite tests */
    randomize_bytes(rgb24, 256 * 3, 0xff);
    dsp->read_palette(pal0, pl0, rgb24, 256);

    /* 2. expand_pal16 */
    if (check_func(dsp->expand_pal16, "gif_expand_pal16")) {
        declare_func(void, uint32_t *dst, const uint8_t *idx, const uint8_t *pal_planar, int width);
        for (int i = 0; i < FF_ARRAY_ELEMS(widths); i++) {
            int w = widths[i];
            randomize_bytes(idx, w, 0x0f);
            memset(dst0, 0x55, (TEST_WIDTH + 64) * sizeof(uint32_t));
            memset(dst1, 0x55, (TEST_WIDTH + 64) * sizeof(uint32_t));
            call_ref(dst0, idx, pl0, w);
            call_new(dst1, idx, pl0, w);
            if (memcmp(dst0, dst1, (size_t)w * 4)) { fail(); return; }
        }
        randomize_bytes(idx, TEST_WIDTH, 0x0f);
        bench_new(dst1, idx, pl0, TEST_WIDTH);
    }

    /* 3. expand_pal32 */
    if (check_func(dsp->expand_pal32, "gif_expand_pal32")) {
        declare_func(void, uint32_t *dst, const uint8_t *idx, const uint8_t *pal_planar, int width);
        for (int i = 0; i < FF_ARRAY_ELEMS(widths); i++) {
            int w = widths[i];
            randomize_bytes(idx, w, 0x1f);
            memset(dst0, 0x55, (TEST_WIDTH + 64) * sizeof(uint32_t));
            memset(dst1, 0x55, (TEST_WIDTH + 64) * sizeof(uint32_t));
            call_ref(dst0, idx, pl0, w);
            call_new(dst1, idx, pl0, w);
            if (memcmp(dst0, dst1, (size_t)w * 4)) { fail(); return; }
        }
        randomize_bytes(idx, TEST_WIDTH, 0x1f);
        bench_new(dst1, idx, pl0, TEST_WIDTH);
    }

    /* 4. expand_pal64 */
    if (check_func(dsp->expand_pal64, "gif_expand_pal64")) {
        declare_func(void, uint32_t *dst, const uint8_t *idx, const uint8_t *pal_planar, int width);
        for (int i = 0; i < FF_ARRAY_ELEMS(widths); i++) {
            int w = widths[i];
            randomize_bytes(idx, w, 0x3f);
            memset(dst0, 0x55, (TEST_WIDTH + 64) * sizeof(uint32_t));
            memset(dst1, 0x55, (TEST_WIDTH + 64) * sizeof(uint32_t));
            call_ref(dst0, idx, pl0, w);
            call_new(dst1, idx, pl0, w);
            if (memcmp(dst0, dst1, (size_t)w * 4)) { fail(); return; }
        }
        randomize_bytes(idx, TEST_WIDTH, 0x3f);
        bench_new(dst1, idx, pl0, TEST_WIDTH);
    }

    /* 5. expand_pal256 */
    if (check_func(dsp->expand_pal256, "gif_expand_pal256")) {
        declare_func(void, uint32_t *dst, const uint8_t *idx, const uint32_t *pal,
                     const uint8_t *pal_planar, int width, int all_opaque_alpha);
        for (int all_op = 0; all_op <= 1; all_op++) {
            for (int i = 0; i < FF_ARRAY_ELEMS(widths); i++) {
                int w = widths[i];
                randomize_bytes(idx, w, 0xff);
                memset(dst0, 0x55, (TEST_WIDTH + 64) * sizeof(uint32_t));
                memset(dst1, 0x55, (TEST_WIDTH + 64) * sizeof(uint32_t));
                call_ref(dst0, idx, pal0, pl0, w, all_op);
                call_new(dst1, idx, pal0, pl0, w, all_op);
                if (memcmp(dst0, dst1, (size_t)w * 4)) { fail(); return; }
            }
        }
        randomize_bytes(idx, TEST_WIDTH, 0xff);
        bench_new(dst1, idx, pal0, pl0, TEST_WIDTH, 1);
    }

    /* 6. composite_trans_inplace (all-trans, all-opaque, mixed; planar & NULL) */
    if (check_func(dsp->composite_trans_inplace, "gif_composite_trans_inplace")) {
        declare_func(void, uint32_t *dst, const uint8_t *idx, const uint32_t *pal,
                     const uint8_t *pal_planar, int width, int trans_idx);
        const int trans = 42;
        for (int pmode = 0; pmode < 2; pmode++) {
            const uint8_t *pl = pmode ? pl0 : NULL;
            for (int mode = 0; mode < 3; mode++) {
                for (int i = 0; i < FF_ARRAY_ELEMS(widths); i++) {
                    int w = widths[i];
                    for (int x = 0; x < w; x++) {
                        if (mode == 0) idx[x] = trans;
                        else if (mode == 1) { uint8_t v = rnd(); idx[x] = (v == trans) ? (trans ^ 1) : v; }
                        else idx[x] = (rnd() & 3) ? trans : (uint8_t)rnd();
                        dst0[x] = dst1[x] = rnd();
                    }
                    call_ref(dst0, idx, pal0, pl, w, trans);
                    call_new(dst1, idx, pal0, pl, w, trans);
                    if (memcmp(dst0, dst1, (size_t)w * 4)) { fail(); return; }
                }
            }
        }
        /* Benchmark 75% transparent animated delta row */
        for (int x = 0; x < TEST_WIDTH; x++)
            idx[x] = (x < TEST_WIDTH * 3 / 4) ? trans : (uint8_t)(x & 0xff);
        bench_new(dst1, idx, pal0, pl0, TEST_WIDTH, trans);
    }

    /* 6b. composite_trans_pal16_inplace */
    if (check_func(dsp->composite_trans_pal16_inplace, "gif_composite_trans_pal16_inplace")) {
        declare_func(void, uint32_t *dst, const uint8_t *idx, const uint8_t *pal_planar,
                     int width, int trans_idx);
        const int trans = 15;
        for (int mode = 0; mode < 3; mode++) {
            for (int i = 0; i < FF_ARRAY_ELEMS(widths); i++) {
                int w = widths[i];
                for (int x = 0; x < w; x++) {
                    if (mode == 0) idx[x] = trans;
                    else if (mode == 1) { uint8_t v = rnd() & 0x0f; idx[x] = (v == trans) ? 0 : v; }
                    else idx[x] = (rnd() & 3) ? trans : (uint8_t)(rnd() & 0x0f);
                    dst0[x] = dst1[x] = rnd();
                }
                call_ref(dst0, idx, pl0, w, trans);
                call_new(dst1, idx, pl0, w, trans);
                if (memcmp(dst0, dst1, (size_t)w * 4)) { fail(); return; }
            }
        }
        for (int x = 0; x < TEST_WIDTH; x++)
            idx[x] = (x & 3) ? (uint8_t)(x & 0x0e) : trans;
        bench_new(dst1, idx, pl0, TEST_WIDTH, trans);
    }

    /* 7. composite_trans_oop */
    if (check_func(dsp->composite_trans_oop, "gif_composite_trans_oop")) {
        declare_func(void, uint32_t *dst, const uint32_t *src_prev, const uint8_t *idx,
                     const uint32_t *pal, const uint8_t *pal_planar, int width, int trans_idx);
        const int trans = 42;
        for (int pmode = 0; pmode < 2; pmode++) {
            const uint8_t *pl = pmode ? pl0 : NULL;
            for (int mode = 0; mode < 3; mode++) {
                for (int i = 0; i < FF_ARRAY_ELEMS(widths); i++) {
                    int w = widths[i];
                    for (int x = 0; x < w; x++) {
                        if (mode == 0) idx[x] = trans;
                        else if (mode == 1) { uint8_t v = rnd(); idx[x] = (v == trans) ? (trans ^ 1) : v; }
                        else idx[x] = (rnd() & 3) ? trans : (uint8_t)rnd();
                        prev[x] = rnd();
                    }
                    memset(dst0, 0x33, (TEST_WIDTH + 64) * sizeof(uint32_t));
                    memset(dst1, 0x33, (TEST_WIDTH + 64) * sizeof(uint32_t));
                    call_ref(dst0, prev, idx, pal0, pl, w, trans);
                    call_new(dst1, prev, idx, pal0, pl, w, trans);
                    if (memcmp(dst0, dst1, (size_t)w * 4)) { fail(); return; }
                }
            }
        }
        for (int x = 0; x < TEST_WIDTH; x++)
            idx[x] = (x < TEST_WIDTH * 3 / 4) ? trans : (uint8_t)(x & 0xff);
        bench_new(dst1, prev, idx, pal0, pl0, TEST_WIDTH, trans);
    }

    /* 8. fill_u32 */
    if (check_func(dsp->fill_u32, "gif_fill_u32")) {
        declare_func(void, uint32_t *dst, uint32_t color, int count);
        for (int i = 0; i < FF_ARRAY_ELEMS(widths); i++) {
            int w = widths[i];
            uint32_t col = rnd();
            memset(dst0, 0x11, (TEST_WIDTH + 64) * sizeof(uint32_t));
            memset(dst1, 0x11, (TEST_WIDTH + 64) * sizeof(uint32_t));
            call_ref(dst0, col, w);
            call_new(dst1, col, w);
            if (memcmp(dst0, dst1, (size_t)w * 4)) { fail(); return; }
        }
        bench_new(dst1, 0xff112233u, TEST_WIDTH);
    }
}

void checkasm_check_gifdsp(void)
{
    GifDSPContext dsp;
    ff_gifdsp_init(&dsp);
    check_unpack(&dsp);
    check_palette_and_composite(&dsp);
    report("gifdsp");
}
