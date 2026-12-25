/*
 * Copyright (c) 2026 Tim Soret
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

#include "checkasm.h"
#include "libavcodec/mjpegdsp.h"
#include "libavutil/common.h"
#include "libavutil/mem_internal.h"

#define BENCH_W 3840
#define GUARD   32

static const int test_widths[] = {
    1, 2, 3, 4, 5, 7, 8, 9, 15, 16, 17, 23, 31, 32, 33,
    47, 63, 64, 65, 127, 128, 129, 255, 256, 257, 509, 513
};

static void check_escape_ff(void)
{
    static const int sizes[] = {
        0, 1, 2, 3, 15, 16, 17, 31, 32, 33, 63, 64, 65,
        127, 128, 129, 255, 256, 257, 513, 4096
    };
    LOCAL_ALIGNED_64(uint8_t, src,     [8192 + GUARD]);
    LOCAL_ALIGNED_64(uint8_t, buf_ref, [16384 + GUARD * 2]);
    LOCAL_ALIGNED_64(uint8_t, buf_new, [16384 + GUARD * 2]);

    declare_func(int, uint8_t *buf, int size);

    /* Mode 0: no 0xFF, Mode 1: realistic ~1/256, Mode 2: dense ~1/4,
     * Mode 3: single 0xFF at index 0, Mode 4: all 0xFF */
    for (int mode = 0; mode < 5; mode++) {
        for (int k = 0; k < FF_ARRAY_ELEMS(sizes); k++) {
            int sz = sizes[k];
            for (int i = 0; i < sz; i++) {
                uint8_t v = (uint8_t)rnd();
                if (mode == 0) {
                    if (v == 0xFF) v = 0xFE;
                } else if (mode == 2) {
                    if ((rnd() & 3) == 0) v = 0xFF;
                } else if (mode == 3) {
                    v = (i == 0) ? 0xFF : (v == 0xFF ? 0x7F : v);
                } else if (mode == 4) {
                    v = 0xFF;
                }
                src[i] = v;
            }
            memset(buf_ref, 0x55, (size_t)sz * 2 + GUARD * 2);
            memset(buf_new, 0x55, (size_t)sz * 2 + GUARD * 2);
            memcpy(buf_ref + GUARD, src, sz);
            memcpy(buf_new + GUARD, src, sz);

            int r_ref = call_ref(buf_ref + GUARD, sz);
            int r_new = call_new(buf_new + GUARD, sz);
            if (r_ref != r_new ||
                memcmp(buf_ref, buf_new, (size_t)sz * 2 + GUARD * 2))
                fail();
        }
    }

    /* Benchmark realistic 8 KB compressed JPEG chunk (~1/256 0xFF density) */
    for (int i = 0; i < 8192; i++)
        src[i] = (uint8_t)rnd();
    memcpy(buf_new + GUARD, src, 8192);
    /* Note: escape_ff mutates in-place; copy fresh non-expanded data isn't needed
     * per bench iter because after first iter 0xFF count stays constant (just 0x00 inserted
     * after 0xFF), so ensure buffer stays within capacity by resetting src length.
     * To avoid growing buf across bench iterations, benchmark with 0xFF density in
     * fixed 4096-byte slice (each iter writes <= 8192 bytes). */
    for (int i = 0; i < 4096; i++)
        buf_new[GUARD + i] = (uint8_t)rnd();
    buf_new[GUARD] = 0xFF;
    bench_new(buf_new + GUARD, 4096);
}

static void check_add_pred2_u16(void)
{
    static const uint16_t masks[] = { 0x00ff, 0x01ff, 0x0fff, 0x3fff, 0xffff };
    LOCAL_ALIGNED_64(uint16_t, top,     [BENCH_W + GUARD * 2]);
    LOCAL_ALIGNED_64(int16_t,  diff,    [BENCH_W + GUARD * 2]);
    LOCAL_ALIGNED_64(uint16_t, dst_ref, [BENCH_W + GUARD * 2]);
    LOCAL_ALIGNED_64(uint16_t, dst_new, [BENCH_W + GUARD * 2]);

    declare_func(void, uint16_t *dst, const uint16_t *top,
                 const int16_t *diff, int width, uint16_t mask);

    for (int m = 0; m < FF_ARRAY_ELEMS(masks); m++) {
        for (int k = 0; k < FF_ARRAY_ELEMS(test_widths); k++) {
            int w = test_widths[k];
            for (int i = 0; i < w; i++) {
                top[i]  = (uint16_t)(rnd() & masks[m]);
                diff[i] = (int16_t)(rnd() & 0xffff);
            }
            memset(dst_ref, 0xa5, sizeof(uint16_t) * (BENCH_W + GUARD * 2));
            memset(dst_new, 0xa5, sizeof(uint16_t) * (BENCH_W + GUARD * 2));

            call_ref(dst_ref + GUARD, top, diff, w, masks[m]);
            call_new(dst_new + GUARD, top, diff, w, masks[m]);
            if (memcmp(dst_ref, dst_new, sizeof(uint16_t) * (w + GUARD * 2)))
                fail();
        }
    }

    /* Also test in-place (dst == top) */
    for (int i = 0; i < 257; i++) {
        dst_ref[GUARD + i] = dst_new[GUARD + i] = (uint16_t)(rnd() & 0x3fff);
        diff[i] = (int16_t)(rnd() & 0xffff);
    }
    call_ref(dst_ref + GUARD, dst_ref + GUARD, diff, 257, 0x3fff);
    call_new(dst_new + GUARD, dst_new + GUARD, diff, 257, 0x3fff);
    if (memcmp(dst_ref, dst_new, sizeof(uint16_t) * (257 + GUARD * 2)))
        fail();

    bench_new(dst_new + GUARD, top, diff, BENCH_W, 0x0fff);
}

static void check_rct_to_out(int stride)
{
    LOCAL_ALIGNED_64(uint16_t, src_flat, [(BENCH_W + GUARD) * 4]);
    LOCAL_ALIGNED_64(uint8_t,  dst_ref,  [BENCH_W * 4 + GUARD * 2]);
    LOCAL_ALIGNED_64(uint8_t,  dst_new,  [BENCH_W * 4 + GUARD * 2]);
    const uint16_t (*src)[4] = (const uint16_t (*)[4])src_flat;

    declare_func(void, uint8_t *dst, const uint16_t (*src)[4], int width);

    for (int k = 0; k < FF_ARRAY_ELEMS(test_widths); k++) {
        int w = test_widths[k];
        for (int i = 0; i < w * 4; i++)
            src_flat[i] = (uint16_t)(rnd() & 0x01ff);
        memset(dst_ref, 0x5a, BENCH_W * 4 + GUARD * 2);
        memset(dst_new, 0x5a, BENCH_W * 4 + GUARD * 2);

        call_ref(dst_ref + GUARD, src, w);
        call_new(dst_new + GUARD, src, w);
        if (memcmp(dst_ref, dst_new, (size_t)w * stride + GUARD * 2))
            fail();
    }

    for (int i = 0; i < BENCH_W * 4; i++)
        src_flat[i] = (uint16_t)(rnd() & 0x01ff);
    bench_new(dst_new + GUARD, src, BENCH_W);
}

static void check_ljpeg_pred_bgr(int stride, int ncomp, int pred)
{
    LOCAL_ALIGNED_64(uint8_t,  src,      [BENCH_W * 4 + GUARD]);
    LOCAL_ALIGNED_64(uint16_t, prev_raw, [(BENCH_W + GUARD) * 4]);
    LOCAL_ALIGNED_64(uint16_t, cur_ref,  [(BENCH_W + GUARD * 2) * 4]);
    LOCAL_ALIGNED_64(uint16_t, cur_new,  [(BENCH_W + GUARD * 2) * 4]);
    LOCAL_ALIGNED_64(uint16_t, diff_ref, [BENCH_W * 4 + GUARD * 2]);
    LOCAL_ALIGNED_64(uint16_t, diff_new, [BENCH_W * 4 + GUARD * 2]);
    const uint16_t (*prev)[4] = (const uint16_t (*)[4])prev_raw;

    declare_func(void, uint16_t *diff_idx, uint16_t (*cur)[4],
                 const uint16_t (*prev)[4], const uint8_t *src,
                 int width, int pred);

    for (int k = 0; k < FF_ARRAY_ELEMS(test_widths); k++) {
        int w = test_widths[k];
        for (int i = 0; i < w * stride; i++)
            src[i] = (uint8_t)rnd();
        for (int i = 0; i < w * 4; i++)
            prev_raw[i] = (uint16_t)(rnd() & 0x01ff);
        memset(cur_ref,  0x33, sizeof(uint16_t) * (BENCH_W + GUARD * 2) * 4);
        memset(cur_new,  0x33, sizeof(uint16_t) * (BENCH_W + GUARD * 2) * 4);
        memset(diff_ref, 0x66, sizeof(uint16_t) * (BENCH_W * 4 + GUARD * 2));
        memset(diff_new, 0x66, sizeof(uint16_t) * (BENCH_W * 4 + GUARD * 2));

        call_ref(diff_ref + GUARD, (uint16_t (*)[4])(cur_ref + GUARD * 4), prev, src, w, pred);
        call_new(diff_new + GUARD, (uint16_t (*)[4])(cur_new + GUARD * 4), prev, src, w, pred);
        if (memcmp(cur_ref,  cur_new,  sizeof(uint16_t) * (w + GUARD * 2) * 4) ||
            memcmp(diff_ref, diff_new, sizeof(uint16_t) * (w * ncomp + GUARD * 2)))
            fail();
    }

    for (int i = 0; i < BENCH_W * stride; i++)
        src[i] = (uint8_t)rnd();
    bench_new(diff_new + GUARD, (uint16_t (*)[4])(cur_new + GUARD * 4), prev, src, BENCH_W, pred);
}

static void check_ljpeg_pred_yuv(int pred)
{
    LOCAL_ALIGNED_64(uint8_t,  cur,      [BENCH_W + GUARD]);
    LOCAL_ALIGNED_64(uint8_t,  prev,     [BENCH_W + GUARD]);
    LOCAL_ALIGNED_64(uint16_t, diff_ref, [BENCH_W + GUARD * 2]);
    LOCAL_ALIGNED_64(uint16_t, diff_new, [BENCH_W + GUARD * 2]);

    declare_func(void, uint16_t *diff_idx, const uint8_t *cur,
                 const uint8_t *prev, int width, int pred);

    for (int null_prev = 0; null_prev <= 1; null_prev++) {
        for (int k = 0; k < FF_ARRAY_ELEMS(test_widths); k++) {
            int w = test_widths[k];
            for (int i = 0; i < w; i++) {
                cur[i]  = (uint8_t)rnd();
                prev[i] = (uint8_t)rnd();
            }
            memset(diff_ref, 0x77, sizeof(uint16_t) * (BENCH_W + GUARD * 2));
            memset(diff_new, 0x77, sizeof(uint16_t) * (BENCH_W + GUARD * 2));

            call_ref(diff_ref + GUARD, cur, null_prev ? NULL : prev, w, pred);
            call_new(diff_new + GUARD, cur, null_prev ? NULL : prev, w, pred);
            if (memcmp(diff_ref, diff_new, sizeof(uint16_t) * (w + GUARD * 2)))
                fail();
        }
    }

    bench_new(diff_new + GUARD, cur, prev, BENCH_W, pred);
}

static void check_zigzag_nz_mask(void)
{
    static const int last_indices[] = { 0, 1, 2, 7, 8, 15, 16, 17, 31, 32, 33, 47, 48, 62, 63 };
    LOCAL_ALIGNED_64(int16_t, blk,    [64]);
    LOCAL_ALIGNED_64(int16_t, zz_ref, [64]);
    LOCAL_ALIGNED_64(int16_t, zz_new, [64]);
    LOCAL_ALIGNED_64(uint8_t, perm,   [64]);

    declare_func(uint64_t, int16_t zz[64], const int16_t block[64],
                 const uint8_t perm[64], int last_index);

    /* Generate a shuffled permutation of 0..63 (tests arbitrary IDCT perm) */
    for (int i = 0; i < 64; i++)
        perm[i] = (uint8_t)i;
    for (int i = 63; i > 0; i--) {
        int j = rnd() % (i + 1);
        uint8_t t = perm[i]; perm[i] = perm[j]; perm[j] = t;
    }

    for (int density = 0; density < 3; density++) {
        for (int k = 0; k < FF_ARRAY_ELEMS(last_indices); k++) {
            int last = last_indices[k];
            for (int i = 0; i < 64; i++) {
                if (density == 0)
                    blk[i] = 0;
                else if (density == 1)
                    blk[i] = (rnd() & 3) ? 0 : (int16_t)((rnd() & 0x7ff) - 1024);
                else
                    blk[i] = (int16_t)((rnd() & 0x7ff) - 1024);
            }
            memset(zz_ref, 0x55, sizeof(int16_t) * 64);
            memset(zz_new, 0x55, sizeof(int16_t) * 64);

            uint64_t m_ref = call_ref(zz_ref, blk, perm, last);
            uint64_t m_new = call_new(zz_new, blk, perm, last);
            if (m_ref != m_new)
                fail();
            for (int i = 1; i <= last; i++) {
                if ((m_ref & (UINT64_C(1) << i)) && zz_ref[i] != zz_new[i])
                    fail();
            }
        }
    }

    for (int i = 0; i < 64; i++)
        blk[i] = (i < 24 && (rnd() & 1)) ? (int16_t)((rnd() & 0xff) - 128) : 0;
    bench_new(zz_new, blk, perm, 31);
}

void checkasm_check_mjpegdsp(void)
{
    MJpegDSPContext h;
    ff_mjpegdsp_init(&h);

    if (check_func(h.escape_ff, "escape_ff"))
        check_escape_ff();
    report("escape_ff");

    if (check_func(h.add_pred2_u16, "add_pred2_u16"))
        check_add_pred2_u16();
    report("add_pred2_u16");

    if (check_func(h.rct_to_bgr24, "rct_to_bgr24"))
        check_rct_to_out(3);
    if (check_func(h.rct_to_abgr, "rct_to_abgr"))
        check_rct_to_out(4);
    report("rct_to_bgr");

    if (check_func(h.ljpeg_pred_bgr24, "ljpeg_pred_bgr24_p1"))
        check_ljpeg_pred_bgr(3, 3, 1);
    if (check_func(h.ljpeg_pred_bgr24, "ljpeg_pred_bgr24_p2"))
        check_ljpeg_pred_bgr(3, 3, 2);
    if (check_func(h.ljpeg_pred_bgr24, "ljpeg_pred_bgr24_p3"))
        check_ljpeg_pred_bgr(3, 3, 3);
    if (check_func(h.ljpeg_pred_bgra, "ljpeg_pred_bgra_p1"))
        check_ljpeg_pred_bgr(4, 4, 1);
    if (check_func(h.ljpeg_pred_bgra, "ljpeg_pred_bgra_p2"))
        check_ljpeg_pred_bgr(4, 4, 2);
    if (check_func(h.ljpeg_pred_bgr0, "ljpeg_pred_bgr0_p1"))
        check_ljpeg_pred_bgr(4, 3, 1);
    report("ljpeg_pred_bgr");

    if (check_func(h.ljpeg_pred_yuv, "ljpeg_pred_yuv_p1"))
        check_ljpeg_pred_yuv(1);
    if (check_func(h.ljpeg_pred_yuv, "ljpeg_pred_yuv_p2"))
        check_ljpeg_pred_yuv(2);
    if (check_func(h.ljpeg_pred_yuv, "ljpeg_pred_yuv_p3"))
        check_ljpeg_pred_yuv(3);
    report("ljpeg_pred_yuv");

    if (check_func(h.zigzag_nz_mask, "zigzag_nz_mask"))
        check_zigzag_nz_mask();
    report("zigzag_nz_mask");
}
