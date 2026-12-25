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
#include "libavcodec/dpxdsp.h"
#include "libavutil/common.h"
#include "libavutil/intreadwrite.h"
#include "libavutil/mem_internal.h"

#define BENCH_W 3840
#define GUARD   32

static const int test_widths[] = {
    1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 15, 16, 17,
    23, 24, 25, 31, 32, 33, 47, 48, 49, 63, 64, 65,
    127, 128, 129, 251, 255, 256, 257, 509, 512, 513
};

static void fill_rand_u8(uint8_t *buf, size_t len)
{
    for (size_t i = 0; i < len; i++)
        buf[i] = (uint8_t)rnd();
}

static void fill_rand_u16_masked(uint16_t *buf, size_t len, uint16_t mask, int be)
{
    for (size_t i = 0; i < len; i++) {
        uint16_t v = (uint16_t)(rnd() & mask);
        if (be)
            AV_WB16(buf + i, v);
        else
            AV_WL16(buf + i, v);
    }
}

static void check_unpack_10bit_rgb(int packing)
{
    LOCAL_ALIGNED_64(uint8_t,  src,      [BENCH_W * 4 + GUARD]);
    LOCAL_ALIGNED_64(uint16_t, g_ref,    [BENCH_W + GUARD * 2]);
    LOCAL_ALIGNED_64(uint16_t, b_ref,    [BENCH_W + GUARD * 2]);
    LOCAL_ALIGNED_64(uint16_t, r_ref,    [BENCH_W + GUARD * 2]);
    LOCAL_ALIGNED_64(uint16_t, g_new,    [BENCH_W + GUARD * 2]);
    LOCAL_ALIGNED_64(uint16_t, b_new,    [BENCH_W + GUARD * 2]);
    LOCAL_ALIGNED_64(uint16_t, r_new,    [BENCH_W + GUARD * 2]);

    declare_func(void, uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
                 const uint8_t *src, int width, int packing);

    for (int k = 0; k < FF_ARRAY_ELEMS(test_widths); k++) {
        int w = test_widths[k];
        fill_rand_u8(src, (size_t)w * 4);
        memset(g_ref, 0xa5, sizeof(uint16_t) * (BENCH_W + GUARD * 2));
        memset(b_ref, 0xa5, sizeof(uint16_t) * (BENCH_W + GUARD * 2));
        memset(r_ref, 0xa5, sizeof(uint16_t) * (BENCH_W + GUARD * 2));
        memset(g_new, 0xa5, sizeof(uint16_t) * (BENCH_W + GUARD * 2));
        memset(b_new, 0xa5, sizeof(uint16_t) * (BENCH_W + GUARD * 2));
        memset(r_new, 0xa5, sizeof(uint16_t) * (BENCH_W + GUARD * 2));

        call_ref(g_ref + GUARD, b_ref + GUARD, r_ref + GUARD, src, w, packing);
        call_new(g_new + GUARD, b_new + GUARD, r_new + GUARD, src, w, packing);
        if (memcmp(g_ref, g_new, sizeof(uint16_t) * (w + GUARD * 2)) ||
            memcmp(b_ref, b_new, sizeof(uint16_t) * (w + GUARD * 2)) ||
            memcmp(r_ref, r_new, sizeof(uint16_t) * (w + GUARD * 2)))
            fail();
    }

    fill_rand_u8(src, BENCH_W * 4);
    bench_new(g_new + GUARD, b_new + GUARD, r_new + GUARD, src, BENCH_W, packing);
}

static void check_unpack_10bit_gray(int packing)
{
    LOCAL_ALIGNED_64(uint8_t,  src,     [(BENCH_W + 2) / 3 * 4 + GUARD]);
    LOCAL_ALIGNED_64(uint16_t, dst_ref, [BENCH_W + GUARD * 2]);
    LOCAL_ALIGNED_64(uint16_t, dst_new, [BENCH_W + GUARD * 2]);

    declare_func(void, uint16_t *dst, const uint8_t *src, int width, int packing);

    for (int k = 0; k < FF_ARRAY_ELEMS(test_widths); k++) {
        int w = test_widths[k];
        size_t src_bytes = (size_t)((w + 2) / 3) * 4;
        fill_rand_u8(src, src_bytes);
        memset(dst_ref, 0x5a, sizeof(uint16_t) * (BENCH_W + GUARD * 2));
        memset(dst_new, 0x5a, sizeof(uint16_t) * (BENCH_W + GUARD * 2));

        call_ref(dst_ref + GUARD, src, w, packing);
        call_new(dst_new + GUARD, src, w, packing);
        if (memcmp(dst_ref, dst_new, sizeof(uint16_t) * (w + GUARD * 2)))
            fail();
    }

    fill_rand_u8(src, (BENCH_W + 2) / 3 * 4);
    bench_new(dst_new + GUARD, src, BENCH_W, packing);
}

static void check_unpack_10bit_rgba(int packing)
{
    LOCAL_ALIGNED_64(uint8_t,  src,   [(BENCH_W * 4 + 2) / 3 * 4 + GUARD]);
    LOCAL_ALIGNED_64(uint16_t, g_ref, [BENCH_W + GUARD * 2]);
    LOCAL_ALIGNED_64(uint16_t, b_ref, [BENCH_W + GUARD * 2]);
    LOCAL_ALIGNED_64(uint16_t, r_ref, [BENCH_W + GUARD * 2]);
    LOCAL_ALIGNED_64(uint16_t, a_ref, [BENCH_W + GUARD * 2]);
    LOCAL_ALIGNED_64(uint16_t, g_new, [BENCH_W + GUARD * 2]);
    LOCAL_ALIGNED_64(uint16_t, b_new, [BENCH_W + GUARD * 2]);
    LOCAL_ALIGNED_64(uint16_t, r_new, [BENCH_W + GUARD * 2]);
    LOCAL_ALIGNED_64(uint16_t, a_new, [BENCH_W + GUARD * 2]);
    uint16_t *const dst_ref[4] = { g_ref + GUARD, b_ref + GUARD, r_ref + GUARD, a_ref + GUARD };
    uint16_t *const dst_new[4] = { g_new + GUARD, b_new + GUARD, r_new + GUARD, a_new + GUARD };

    declare_func(void, uint16_t *const dst[4], const uint8_t *src, int width, int packing);

    for (int k = 0; k < FF_ARRAY_ELEMS(test_widths); k++) {
        int w = test_widths[k];
        size_t src_bytes = (size_t)((w * 4 + 2) / 3) * 4;
        fill_rand_u8(src, src_bytes);
        memset(g_ref, 0x3c, sizeof(uint16_t) * (BENCH_W + GUARD * 2));
        memset(b_ref, 0x3c, sizeof(uint16_t) * (BENCH_W + GUARD * 2));
        memset(r_ref, 0x3c, sizeof(uint16_t) * (BENCH_W + GUARD * 2));
        memset(a_ref, 0x3c, sizeof(uint16_t) * (BENCH_W + GUARD * 2));
        memset(g_new, 0x3c, sizeof(uint16_t) * (BENCH_W + GUARD * 2));
        memset(b_new, 0x3c, sizeof(uint16_t) * (BENCH_W + GUARD * 2));
        memset(r_new, 0x3c, sizeof(uint16_t) * (BENCH_W + GUARD * 2));
        memset(a_new, 0x3c, sizeof(uint16_t) * (BENCH_W + GUARD * 2));

        call_ref(dst_ref, src, w, packing);
        call_new(dst_new, src, w, packing);
        if (memcmp(g_ref, g_new, sizeof(uint16_t) * (w + GUARD * 2)) ||
            memcmp(b_ref, b_new, sizeof(uint16_t) * (w + GUARD * 2)) ||
            memcmp(r_ref, r_new, sizeof(uint16_t) * (w + GUARD * 2)) ||
            memcmp(a_ref, a_new, sizeof(uint16_t) * (w + GUARD * 2)))
            fail();
    }

    fill_rand_u8(src, (BENCH_W * 4 + 2) / 3 * 4);
    bench_new(dst_new, src, BENCH_W, packing);
}

static void check_unpack_12bit_rgb_padded(int packing)
{
    LOCAL_ALIGNED_64(uint8_t,  src,   [BENCH_W * 6 + GUARD]);
    LOCAL_ALIGNED_64(uint16_t, g_ref, [BENCH_W + GUARD * 2]);
    LOCAL_ALIGNED_64(uint16_t, b_ref, [BENCH_W + GUARD * 2]);
    LOCAL_ALIGNED_64(uint16_t, r_ref, [BENCH_W + GUARD * 2]);
    LOCAL_ALIGNED_64(uint16_t, g_new, [BENCH_W + GUARD * 2]);
    LOCAL_ALIGNED_64(uint16_t, b_new, [BENCH_W + GUARD * 2]);
    LOCAL_ALIGNED_64(uint16_t, r_new, [BENCH_W + GUARD * 2]);

    declare_func(void, uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
                 const uint8_t *src, int width, int packing);

    for (int k = 0; k < FF_ARRAY_ELEMS(test_widths); k++) {
        int w = test_widths[k];
        fill_rand_u8(src, (size_t)w * 6);
        memset(g_ref, 0x69, sizeof(uint16_t) * (BENCH_W + GUARD * 2));
        memset(b_ref, 0x69, sizeof(uint16_t) * (BENCH_W + GUARD * 2));
        memset(r_ref, 0x69, sizeof(uint16_t) * (BENCH_W + GUARD * 2));
        memset(g_new, 0x69, sizeof(uint16_t) * (BENCH_W + GUARD * 2));
        memset(b_new, 0x69, sizeof(uint16_t) * (BENCH_W + GUARD * 2));
        memset(r_new, 0x69, sizeof(uint16_t) * (BENCH_W + GUARD * 2));

        call_ref(g_ref + GUARD, b_ref + GUARD, r_ref + GUARD, src, w, packing);
        call_new(g_new + GUARD, b_new + GUARD, r_new + GUARD, src, w, packing);
        if (memcmp(g_ref, g_new, sizeof(uint16_t) * (w + GUARD * 2)) ||
            memcmp(b_ref, b_new, sizeof(uint16_t) * (w + GUARD * 2)) ||
            memcmp(r_ref, r_new, sizeof(uint16_t) * (w + GUARD * 2)))
            fail();
    }

    fill_rand_u8(src, BENCH_W * 6);
    bench_new(g_new + GUARD, b_new + GUARD, r_new + GUARD, src, BENCH_W, packing);
}

static void check_unpack_12bit_rgb_packed(void)
{
    LOCAL_ALIGNED_64(uint8_t,  src,   [(BENCH_W * 9 + 7) / 8 * 4 + GUARD]);
    LOCAL_ALIGNED_64(uint16_t, g_ref, [BENCH_W + GUARD * 2]);
    LOCAL_ALIGNED_64(uint16_t, b_ref, [BENCH_W + GUARD * 2]);
    LOCAL_ALIGNED_64(uint16_t, r_ref, [BENCH_W + GUARD * 2]);
    LOCAL_ALIGNED_64(uint16_t, g_new, [BENCH_W + GUARD * 2]);
    LOCAL_ALIGNED_64(uint16_t, b_new, [BENCH_W + GUARD * 2]);
    LOCAL_ALIGNED_64(uint16_t, r_new, [BENCH_W + GUARD * 2]);

    declare_func(void, uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
                 const uint8_t *src, int width);

    for (int k = 0; k < FF_ARRAY_ELEMS(test_widths); k++) {
        int w = test_widths[k];
        size_t src_bytes = (size_t)((w * 9 + 7) / 8) * 4;
        fill_rand_u8(src, src_bytes);
        memset(g_ref, 0x77, sizeof(uint16_t) * (BENCH_W + GUARD * 2));
        memset(b_ref, 0x77, sizeof(uint16_t) * (BENCH_W + GUARD * 2));
        memset(r_ref, 0x77, sizeof(uint16_t) * (BENCH_W + GUARD * 2));
        memset(g_new, 0x77, sizeof(uint16_t) * (BENCH_W + GUARD * 2));
        memset(b_new, 0x77, sizeof(uint16_t) * (BENCH_W + GUARD * 2));
        memset(r_new, 0x77, sizeof(uint16_t) * (BENCH_W + GUARD * 2));

        call_ref(g_ref + GUARD, b_ref + GUARD, r_ref + GUARD, src, w);
        call_new(g_new + GUARD, b_new + GUARD, r_new + GUARD, src, w);
        if (memcmp(g_ref, g_new, sizeof(uint16_t) * (w + GUARD * 2)) ||
            memcmp(b_ref, b_new, sizeof(uint16_t) * (w + GUARD * 2)) ||
            memcmp(r_ref, r_new, sizeof(uint16_t) * (w + GUARD * 2)))
            fail();
    }

    fill_rand_u8(src, (BENCH_W * 9 + 7) / 8 * 4);
    bench_new(g_new + GUARD, b_new + GUARD, r_new + GUARD, src, BENCH_W);
}

static void check_pack_gbrp10(int be)
{
    LOCAL_ALIGNED_64(uint16_t, src_g,   [BENCH_W + GUARD]);
    LOCAL_ALIGNED_64(uint16_t, src_b,   [BENCH_W + GUARD]);
    LOCAL_ALIGNED_64(uint16_t, src_r,   [BENCH_W + GUARD]);
    LOCAL_ALIGNED_64(uint8_t,  dst_ref, [BENCH_W * 4 + GUARD * 2]);
    LOCAL_ALIGNED_64(uint8_t,  dst_new, [BENCH_W * 4 + GUARD * 2]);

    declare_func(void, uint8_t *dst, const uint16_t *src_g,
                 const uint16_t *src_b, const uint16_t *src_r, int width);

    for (int k = 0; k < FF_ARRAY_ELEMS(test_widths); k++) {
        int w = test_widths[k];
        fill_rand_u16_masked(src_g, w, 0x03ff, be);
        fill_rand_u16_masked(src_b, w, 0x03ff, be);
        fill_rand_u16_masked(src_r, w, 0x03ff, be);
        memset(dst_ref, 0xaa, BENCH_W * 4 + GUARD * 2);
        memset(dst_new, 0xaa, BENCH_W * 4 + GUARD * 2);

        call_ref(dst_ref + GUARD, src_g, src_b, src_r, w);
        call_new(dst_new + GUARD, src_g, src_b, src_r, w);
        if (memcmp(dst_ref, dst_new, (size_t)w * 4 + GUARD * 2))
            fail();
    }

    fill_rand_u16_masked(src_g, BENCH_W, 0x03ff, be);
    fill_rand_u16_masked(src_b, BENCH_W, 0x03ff, be);
    fill_rand_u16_masked(src_r, BENCH_W, 0x03ff, be);
    bench_new(dst_new + GUARD, src_g, src_b, src_r, BENCH_W);
}

static void check_pack_rgb48_10bit(void)
{
    LOCAL_ALIGNED_64(uint8_t, src,     [BENCH_W * 6 + GUARD]);
    LOCAL_ALIGNED_64(uint8_t, dst_ref, [BENCH_W * 4 + GUARD * 2]);
    LOCAL_ALIGNED_64(uint8_t, dst_new, [BENCH_W * 4 + GUARD * 2]);

    declare_func(void, uint8_t *dst, const uint8_t *src, int width);

    for (int k = 0; k < FF_ARRAY_ELEMS(test_widths); k++) {
        int w = test_widths[k];
        fill_rand_u8(src, (size_t)w * 6);
        memset(dst_ref, 0xbb, BENCH_W * 4 + GUARD * 2);
        memset(dst_new, 0xbb, BENCH_W * 4 + GUARD * 2);

        call_ref(dst_ref + GUARD, src, w);
        call_new(dst_new + GUARD, src, w);
        if (memcmp(dst_ref, dst_new, (size_t)w * 4 + GUARD * 2))
            fail();
    }

    fill_rand_u8(src, BENCH_W * 6);
    bench_new(dst_new + GUARD, src, BENCH_W);
}

static void check_pack_gbrp12(int be)
{
    LOCAL_ALIGNED_64(uint16_t, src_g,   [BENCH_W + GUARD]);
    LOCAL_ALIGNED_64(uint16_t, src_b,   [BENCH_W + GUARD]);
    LOCAL_ALIGNED_64(uint16_t, src_r,   [BENCH_W + GUARD]);
    LOCAL_ALIGNED_64(uint8_t,  dst_ref, [BENCH_W * 6 + GUARD * 2]);
    LOCAL_ALIGNED_64(uint8_t,  dst_new, [BENCH_W * 6 + GUARD * 2]);

    declare_func(void, uint8_t *dst, const uint16_t *src_g,
                 const uint16_t *src_b, const uint16_t *src_r, int width);

    for (int k = 0; k < FF_ARRAY_ELEMS(test_widths); k++) {
        int w = test_widths[k];
        fill_rand_u16_masked(src_g, w, 0x0fff, be);
        fill_rand_u16_masked(src_b, w, 0x0fff, be);
        fill_rand_u16_masked(src_r, w, 0x0fff, be);
        memset(dst_ref, 0xcc, BENCH_W * 6 + GUARD * 2);
        memset(dst_new, 0xcc, BENCH_W * 6 + GUARD * 2);

        call_ref(dst_ref + GUARD, src_g, src_b, src_r, w);
        call_new(dst_new + GUARD, src_g, src_b, src_r, w);
        if (memcmp(dst_ref, dst_new, (size_t)w * 6 + GUARD * 2))
            fail();
    }

    fill_rand_u16_masked(src_g, BENCH_W, 0x0fff, be);
    fill_rand_u16_masked(src_b, BENCH_W, 0x0fff, be);
    fill_rand_u16_masked(src_r, BENCH_W, 0x0fff, be);
    bench_new(dst_new + GUARD, src_g, src_b, src_r, BENCH_W);
}

void checkasm_check_dpxdsp(void)
{
    DPXDSPContext h;
    ff_dpxdsp_init(&h);

    if (check_func(h.unpack_10bit_rgb_be, "unpack_10bit_rgb_be_mA"))
        check_unpack_10bit_rgb(1);
    if (check_func(h.unpack_10bit_rgb_be, "unpack_10bit_rgb_be_mB"))
        check_unpack_10bit_rgb(2);
    if (check_func(h.unpack_10bit_rgb_le, "unpack_10bit_rgb_le_mA"))
        check_unpack_10bit_rgb(1);
    if (check_func(h.unpack_10bit_rgb_le, "unpack_10bit_rgb_le_mB"))
        check_unpack_10bit_rgb(2);
    report("unpack_10bit_rgb");

    if (check_func(h.unpack_10bit_gray_be, "unpack_10bit_gray_be_mA"))
        check_unpack_10bit_gray(1);
    if (check_func(h.unpack_10bit_gray_be, "unpack_10bit_gray_be_mB"))
        check_unpack_10bit_gray(2);
    if (check_func(h.unpack_10bit_gray_le, "unpack_10bit_gray_le_mA"))
        check_unpack_10bit_gray(1);
    if (check_func(h.unpack_10bit_gray_le, "unpack_10bit_gray_le_mB"))
        check_unpack_10bit_gray(2);
    report("unpack_10bit_gray");

    if (check_func(h.unpack_10bit_rgba_be, "unpack_10bit_rgba_be_mA"))
        check_unpack_10bit_rgba(1);
    if (check_func(h.unpack_10bit_rgba_be, "unpack_10bit_rgba_be_mB"))
        check_unpack_10bit_rgba(2);
    if (check_func(h.unpack_10bit_rgba_le, "unpack_10bit_rgba_le_mA"))
        check_unpack_10bit_rgba(1);
    if (check_func(h.unpack_10bit_rgba_le, "unpack_10bit_rgba_le_mB"))
        check_unpack_10bit_rgba(2);
    report("unpack_10bit_rgba");

    if (check_func(h.unpack_12bit_rgb_padded_be, "unpack_12bit_rgb_padded_be_mA"))
        check_unpack_12bit_rgb_padded(1);
    if (check_func(h.unpack_12bit_rgb_padded_be, "unpack_12bit_rgb_padded_be_mB"))
        check_unpack_12bit_rgb_padded(2);
    if (check_func(h.unpack_12bit_rgb_padded_le, "unpack_12bit_rgb_padded_le_mA"))
        check_unpack_12bit_rgb_padded(1);
    if (check_func(h.unpack_12bit_rgb_padded_le, "unpack_12bit_rgb_padded_le_mB"))
        check_unpack_12bit_rgb_padded(2);
    report("unpack_12bit_rgb_padded");

    if (check_func(h.unpack_12bit_rgb_packed_be, "unpack_12bit_rgb_packed_be"))
        check_unpack_12bit_rgb_packed();
    if (check_func(h.unpack_12bit_rgb_packed_le, "unpack_12bit_rgb_packed_le"))
        check_unpack_12bit_rgb_packed();
    report("unpack_12bit_rgb_packed");

    if (check_func(h.pack_gbrp10_be, "pack_gbrp10_be"))
        check_pack_gbrp10(1);
    if (check_func(h.pack_gbrp10_le, "pack_gbrp10_le"))
        check_pack_gbrp10(0);
    report("pack_gbrp10");

    if (check_func(h.pack_rgb48_10bit_be, "pack_rgb48_10bit_be"))
        check_pack_rgb48_10bit();
    if (check_func(h.pack_rgb48_10bit_le, "pack_rgb48_10bit_le"))
        check_pack_rgb48_10bit();
    report("pack_rgb48_10bit");

    if (check_func(h.pack_gbrp12_be, "pack_gbrp12_be"))
        check_pack_gbrp12(1);
    if (check_func(h.pack_gbrp12_le, "pack_gbrp12_le"))
        check_pack_gbrp12(0);
    report("pack_gbrp12");
}
