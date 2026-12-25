/*
 * Copyright (c) 2015 James Almer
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
#include "libavcodec/jpeg2000dsp.h"
#include "libavutil/common.h"
#include "libavutil/internal.h"
#include "libavutil/intreadwrite.h"
#include "libavutil/mem_internal.h"

#define BUF_SIZE 512
#define DWT_HOR_MAX 1024
#define DWT_VER_MAX_ITERS 64
#define DWT_VER_SRC_STRIDE 71 /* intentionally odd (unaligned) stride */

#define randomize_buffers()                 \
    do {                                    \
        int i;                              \
        for (i = 0; i < BUF_SIZE*3; i++)    \
            src[i] = rnd();                 \
    } while (0)

#define randomize_buffers_float()                    \
    do {                                             \
        int i;                                       \
        for (i = 0; i < BUF_SIZE*3; i++)             \
            src[i] = (float)rnd() / (UINT_MAX >> 5); \
    } while (0)

static void check_rct_int(void)
{
    LOCAL_ALIGNED_32(int32_t, src, [BUF_SIZE*3]);
    LOCAL_ALIGNED_32(int32_t, ref, [BUF_SIZE*3]);
    LOCAL_ALIGNED_32(int32_t, new, [BUF_SIZE*3]);
    int32_t *ref0 = &ref[BUF_SIZE*0], *new0 = &new[BUF_SIZE*0];
    int32_t *ref1 = &ref[BUF_SIZE*1], *new1 = &new[BUF_SIZE*1];
    int32_t *ref2 = &ref[BUF_SIZE*2], *new2 = &new[BUF_SIZE*2];

    declare_func(void, void *src0, void *src1, void *src2, int csize);

    randomize_buffers();
    memcpy(ref, src, BUF_SIZE * 3 * sizeof(*src));
    memcpy(new, src, BUF_SIZE * 3 * sizeof(*src));
    call_ref(ref0, ref1, ref2, BUF_SIZE);
    call_new(new0, new1, new2, BUF_SIZE);
    if (memcmp(ref0, new0, BUF_SIZE * sizeof(*src)) ||
        memcmp(ref1, new1, BUF_SIZE * sizeof(*src)) ||
        memcmp(ref2, new2, BUF_SIZE * sizeof(*src)))
        fail();
    memcpy(new, src, BUF_SIZE * 3 * sizeof(*src));
    bench_new(new0, new1, new2, BUF_SIZE);
}

static void check_ict_float(void)
{
    LOCAL_ALIGNED_32(float, src, [BUF_SIZE*3]);
    LOCAL_ALIGNED_32(float, ref, [BUF_SIZE*3]);
    LOCAL_ALIGNED_32(float, new, [BUF_SIZE*3]);
    float *ref0 = &ref[BUF_SIZE*0], *new0 = &new[BUF_SIZE*0];
    float *ref1 = &ref[BUF_SIZE*1], *new1 = &new[BUF_SIZE*1];
    float *ref2 = &ref[BUF_SIZE*2], *new2 = &new[BUF_SIZE*2];

    declare_func(void, void *src0, void *src1, void *src2, int csize);

    randomize_buffers_float();
    memcpy(ref, src, BUF_SIZE * 3 * sizeof(*src));
    memcpy(new, src, BUF_SIZE * 3 * sizeof(*src));
    call_ref(ref0, ref1, ref2, BUF_SIZE);
    call_new(new0, new1, new2, BUF_SIZE);
    if (!float_near_abs_eps_array(ref0, new0, 1.0e-5, BUF_SIZE) ||
        !float_near_abs_eps_array(ref1, new1, 1.0e-5, BUF_SIZE) ||
        !float_near_abs_eps_array(ref2, new2, 1.0e-5, BUF_SIZE))
        fail();
    memcpy(new, src, BUF_SIZE * 3 * sizeof(*src));
    bench_new(new0, new1, new2, BUF_SIZE);
}

static void check_ict_int(void)
{
    LOCAL_ALIGNED_32(int32_t, src, [BUF_SIZE*3]);
    LOCAL_ALIGNED_32(int32_t, ref, [BUF_SIZE*3]);
    LOCAL_ALIGNED_32(int32_t, new, [BUF_SIZE*3]);
    int32_t *ref0 = &ref[BUF_SIZE*0], *new0 = &new[BUF_SIZE*0];
    int32_t *ref1 = &ref[BUF_SIZE*1], *new1 = &new[BUF_SIZE*1];
    int32_t *ref2 = &ref[BUF_SIZE*2], *new2 = &new[BUF_SIZE*2];
    static const int sizes[] = { 1, 3, 4, 7, 8, 9, 15, 16, 17, 63, BUF_SIZE };

    declare_func(void, void *src0, void *src1, void *src2, int csize);

    for (int si = 0; si < FF_ARRAY_ELEMS(sizes); si++) {
        int csize = sizes[si];
        randomize_buffers();
        memcpy(ref, src, BUF_SIZE * 3 * sizeof(*src));
        memcpy(new, src, BUF_SIZE * 3 * sizeof(*src));
        call_ref(ref0, ref1, ref2, csize);
        call_new(new0, new1, new2, csize);
        if (memcmp(ref0, new0, BUF_SIZE * sizeof(*src)) ||
            memcmp(ref1, new1, BUF_SIZE * sizeof(*src)) ||
            memcmp(ref2, new2, BUF_SIZE * sizeof(*src)))
            fail();
    }
    memcpy(new, src, BUF_SIZE * 3 * sizeof(*src));
    bench_new(new0, new1, new2, BUF_SIZE);
}

static const int hor_test_lens[] = {
    0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 15, 16, 17, 31, 32, 33, 63, 64, 65, 255, 256, 257, DWT_HOR_MAX
};

static void check_dwt_hor_int(void)
{
    LOCAL_ALIGNED_32(int32_t, src, [DWT_HOR_MAX + 16]);
    LOCAL_ALIGNED_32(int32_t, ref, [DWT_HOR_MAX + 16]);
    LOCAL_ALIGNED_32(int32_t, new, [DWT_HOR_MAX + 16]);
    LOCAL_ALIGNED_32(int32_t, tmp_ref, [DWT_HOR_MAX + 64]);
    LOCAL_ALIGNED_32(int32_t, tmp_new, [DWT_HOR_MAX + 64]);

    declare_func(void, int32_t *data, int32_t *tmp, int len, int cas);

    for (int li = 0; li < FF_ARRAY_ELEMS(hor_test_lens); li++) {
        int len = hor_test_lens[li];
        for (int cas = 0; cas <= 1; cas++) {
            for (int i = 0; i < DWT_HOR_MAX + 16; i++)
                src[i] = (int32_t)rnd();
            memcpy(ref, src, sizeof(int32_t) * (DWT_HOR_MAX + 16));
            memcpy(new, src, sizeof(int32_t) * (DWT_HOR_MAX + 16));
            memset(tmp_ref, 0x55, sizeof(int32_t) * (DWT_HOR_MAX + 64));
            memset(tmp_new, 0xAA, sizeof(int32_t) * (DWT_HOR_MAX + 64));

            /* Use unaligned start offset (+3) to verify unaligned data pointer safety */
            call_ref(ref + 3, tmp_ref, len, cas);
            call_new(new + 3, tmp_new, len, cas);
            if (memcmp(ref, new, sizeof(int32_t) * (DWT_HOR_MAX + 16)))
                fail();
        }
    }

    memcpy(new, src, sizeof(int32_t) * (DWT_HOR_MAX + 16));
    bench_new(new, tmp_new, DWT_HOR_MAX, 0);
}

static void check_dwt_hor_97_float(void)
{
    LOCAL_ALIGNED_32(float, src, [DWT_HOR_MAX + 16]);
    LOCAL_ALIGNED_32(float, ref, [DWT_HOR_MAX + 16]);
    LOCAL_ALIGNED_32(float, new, [DWT_HOR_MAX + 16]);
    LOCAL_ALIGNED_32(float, tmp_ref, [DWT_HOR_MAX + 64]);
    LOCAL_ALIGNED_32(float, tmp_new, [DWT_HOR_MAX + 64]);

    declare_func(void, float *data, float *tmp, int len, int cas);

    for (int li = 0; li < FF_ARRAY_ELEMS(hor_test_lens); li++) {
        int len = hor_test_lens[li];
        for (int cas = 0; cas <= 1; cas++) {
            for (int i = 0; i < DWT_HOR_MAX + 16; i++)
                src[i] = ((float)rnd() / (float)(UINT_MAX >> 4)) - 8.0f;
            memcpy(ref, src, sizeof(float) * (DWT_HOR_MAX + 16));
            memcpy(new, src, sizeof(float) * (DWT_HOR_MAX + 16));
            memset(tmp_ref, 0x55, sizeof(float) * (DWT_HOR_MAX + 64));
            memset(tmp_new, 0xAA, sizeof(float) * (DWT_HOR_MAX + 64));

            call_ref(ref + 3, tmp_ref, len, cas);
            call_new(new + 3, tmp_new, len, cas);
            /* Guard elements before and after [3 .. 3 + len - 1] must be bit-identical */
            if (memcmp(ref, new, sizeof(float) * 3) ||
                memcmp(ref + 3 + len, new + 3 + len, sizeof(float) * (DWT_HOR_MAX + 13 - len)) ||
                !float_near_abs_eps_array(ref + 3, new + 3, 1.0e-4, len))
                fail();
        }
    }

    memset(new, 0, sizeof(float) * DWT_HOR_MAX);
    bench_new(new, tmp_new, DWT_HOR_MAX, 0);
}

static const int ver_test_widths[] = {
    1, 2, 3, 4, 5, 7, 8, 9, 15, 16, 17, 31, 32, 63, FF_DWT_VER_STRIP_MAX
};

static void check_dwt_ver_int(int state_rows)
{
    LOCAL_ALIGNED_32(int32_t, src_e, [DWT_VER_MAX_ITERS * DWT_VER_SRC_STRIDE + 16]);
    LOCAL_ALIGNED_32(int32_t, src_o, [DWT_VER_MAX_ITERS * DWT_VER_SRC_STRIDE + 16]);
    LOCAL_ALIGNED_32(int32_t, dst_ref, [2 * DWT_VER_MAX_ITERS * FF_DWT_VER_STRIP_MAX + 16]);
    LOCAL_ALIGNED_32(int32_t, dst_new, [2 * DWT_VER_MAX_ITERS * FF_DWT_VER_STRIP_MAX + 16]);
    LOCAL_ALIGNED_32(int32_t, st_src, [4 * FF_DWT_VER_STRIP_MAX]);
    LOCAL_ALIGNED_32(int32_t, st_ref, [4 * FF_DWT_VER_STRIP_MAX]);
    LOCAL_ALIGNED_32(int32_t, st_new, [4 * FF_DWT_VER_STRIP_MAX]);
    static const int iters_list[] = { 0, 1, 2, 7, 16 };
    ptrdiff_t src_stride_b = DWT_VER_SRC_STRIDE * sizeof(int32_t);
    ptrdiff_t dst_stride_b = FF_DWT_VER_STRIP_MAX * sizeof(int32_t);

    declare_func(void, const int32_t *src_e, const int32_t *src_o,
                 ptrdiff_t src_stride, int32_t *dst, ptrdiff_t dst_stride,
                 int32_t *state, int width, int n_iters);

    for (int i = 0; i < DWT_VER_MAX_ITERS * DWT_VER_SRC_STRIDE + 16; i++) {
        src_e[i] = (int32_t)rnd();
        src_o[i] = (int32_t)rnd();
    }
    for (int i = 0; i < 4 * FF_DWT_VER_STRIP_MAX; i++)
        st_src[i] = (int32_t)rnd();

    for (int wi = 0; wi < FF_ARRAY_ELEMS(ver_test_widths); wi++) {
        int w = ver_test_widths[wi];
        for (int ii = 0; ii < FF_ARRAY_ELEMS(iters_list); ii++) {
            int n_iters = iters_list[ii];
            memset(dst_ref, 0x3C, sizeof(int32_t) * (2 * DWT_VER_MAX_ITERS * FF_DWT_VER_STRIP_MAX + 16));
            memset(dst_new, 0x3C, sizeof(int32_t) * (2 * DWT_VER_MAX_ITERS * FF_DWT_VER_STRIP_MAX + 16));
            memcpy(st_ref, st_src, sizeof(int32_t) * state_rows * FF_DWT_VER_STRIP_MAX);
            memcpy(st_new, st_src, sizeof(int32_t) * state_rows * FF_DWT_VER_STRIP_MAX);

            call_ref(src_e + 1, src_o + 3, src_stride_b, dst_ref, dst_stride_b, st_ref, w, n_iters);
            call_new(src_e + 1, src_o + 3, src_stride_b, dst_new, dst_stride_b, st_new, w, n_iters);

            if (memcmp(dst_ref, dst_new, sizeof(int32_t) * (2 * DWT_VER_MAX_ITERS * FF_DWT_VER_STRIP_MAX + 16)) ||
                memcmp(st_ref, st_new, sizeof(int32_t) * state_rows * FF_DWT_VER_STRIP_MAX))
                fail();
        }
    }

    memcpy(st_new, st_src, sizeof(int32_t) * state_rows * FF_DWT_VER_STRIP_MAX);
    bench_new(src_e, src_o, src_stride_b, dst_new, dst_stride_b, st_new,
              FF_DWT_VER_STRIP_MAX, DWT_VER_MAX_ITERS);
}

static void check_dwt_ver_97_float(void)
{
    LOCAL_ALIGNED_32(float, src_e, [DWT_VER_MAX_ITERS * DWT_VER_SRC_STRIDE + 16]);
    LOCAL_ALIGNED_32(float, src_o, [DWT_VER_MAX_ITERS * DWT_VER_SRC_STRIDE + 16]);
    LOCAL_ALIGNED_32(float, dst_ref, [2 * DWT_VER_MAX_ITERS * FF_DWT_VER_STRIP_MAX + 16]);
    LOCAL_ALIGNED_32(float, dst_new, [2 * DWT_VER_MAX_ITERS * FF_DWT_VER_STRIP_MAX + 16]);
    LOCAL_ALIGNED_32(float, st_src, [4 * FF_DWT_VER_STRIP_MAX]);
    LOCAL_ALIGNED_32(float, st_ref, [4 * FF_DWT_VER_STRIP_MAX]);
    LOCAL_ALIGNED_32(float, st_new, [4 * FF_DWT_VER_STRIP_MAX]);
    static const int iters_list[] = { 0, 1, 2, 7, 16 };
    ptrdiff_t src_stride_b = DWT_VER_SRC_STRIDE * sizeof(float);
    ptrdiff_t dst_stride_b = FF_DWT_VER_STRIP_MAX * sizeof(float);

    declare_func(void, const float *src_e, const float *src_o,
                 ptrdiff_t src_stride, float *dst, ptrdiff_t dst_stride,
                 float *state, int width, int n_iters);

    for (int i = 0; i < DWT_VER_MAX_ITERS * DWT_VER_SRC_STRIDE + 16; i++) {
        src_e[i] = ((float)rnd() / (float)(UINT_MAX >> 4)) - 8.0f;
        src_o[i] = ((float)rnd() / (float)(UINT_MAX >> 4)) - 8.0f;
    }
    for (int i = 0; i < 4 * FF_DWT_VER_STRIP_MAX; i++)
        st_src[i] = ((float)rnd() / (float)(UINT_MAX >> 4)) - 8.0f;

    for (int wi = 0; wi < FF_ARRAY_ELEMS(ver_test_widths); wi++) {
        int w = ver_test_widths[wi];
        for (int ii = 0; ii < FF_ARRAY_ELEMS(iters_list); ii++) {
            int n_iters = iters_list[ii];
            memset(dst_ref, 0x3C, sizeof(float) * (2 * DWT_VER_MAX_ITERS * FF_DWT_VER_STRIP_MAX + 16));
            memset(dst_new, 0x3C, sizeof(float) * (2 * DWT_VER_MAX_ITERS * FF_DWT_VER_STRIP_MAX + 16));
            memcpy(st_ref, st_src, sizeof(float) * 4 * FF_DWT_VER_STRIP_MAX);
            memcpy(st_new, st_src, sizeof(float) * 4 * FF_DWT_VER_STRIP_MAX);

            call_ref(src_e + 1, src_o + 3, src_stride_b, dst_ref, dst_stride_b, st_ref, w, n_iters);
            call_new(src_e + 1, src_o + 3, src_stride_b, dst_new, dst_stride_b, st_new, w, n_iters);

            for (int r = 0; r < 2 * n_iters; r++) {
                float *dr = dst_ref + r * FF_DWT_VER_STRIP_MAX;
                float *dn = dst_new + r * FF_DWT_VER_STRIP_MAX;
                if (!float_near_abs_eps_array(dr, dn, 1.0e-4, w) ||
                    memcmp(dr + w, dn + w, sizeof(float) * (FF_DWT_VER_STRIP_MAX - w)))
                    fail();
            }
            for (int sr = 0; sr < 4; sr++) {
                float *r_row = st_ref + sr * FF_DWT_VER_STRIP_MAX;
                float *n_row = st_new + sr * FF_DWT_VER_STRIP_MAX;
                if (!float_near_abs_eps_array(r_row, n_row, 1.0e-4, w) ||
                    memcmp(r_row + w, n_row + w, sizeof(float) * (FF_DWT_VER_STRIP_MAX - w)))
                    fail();
            }
        }
    }

    memcpy(st_new, st_src, sizeof(float) * 4 * FF_DWT_VER_STRIP_MAX);
    bench_new(src_e, src_o, src_stride_b, dst_new, dst_stride_b, st_new,
              FF_DWT_VER_STRIP_MAX, DWT_VER_MAX_ITERS);
}

static void check_dwt_ver_fwd_int(int state_rows)
{
    LOCAL_ALIGNED_32(int32_t, src, [(2 * DWT_VER_MAX_ITERS + 2) * DWT_VER_SRC_STRIDE + 16]);
    LOCAL_ALIGNED_32(int32_t, dste_ref, [DWT_VER_MAX_ITERS * FF_DWT_VER_STRIP_MAX + 16]);
    LOCAL_ALIGNED_32(int32_t, dste_new, [DWT_VER_MAX_ITERS * FF_DWT_VER_STRIP_MAX + 16]);
    LOCAL_ALIGNED_32(int32_t, dsto_ref, [DWT_VER_MAX_ITERS * FF_DWT_VER_STRIP_MAX + 16]);
    LOCAL_ALIGNED_32(int32_t, dsto_new, [DWT_VER_MAX_ITERS * FF_DWT_VER_STRIP_MAX + 16]);
    LOCAL_ALIGNED_32(int32_t, st_src, [4 * FF_DWT_VER_STRIP_MAX]);
    LOCAL_ALIGNED_32(int32_t, st_ref, [4 * FF_DWT_VER_STRIP_MAX]);
    LOCAL_ALIGNED_32(int32_t, st_new, [4 * FF_DWT_VER_STRIP_MAX]);
    static const int iters_list[] = { 0, 1, 2, 3, 4, 5, 7, 16 };
    ptrdiff_t src_stride_b = DWT_VER_SRC_STRIDE * sizeof(int32_t);
    ptrdiff_t dst_stride_b = FF_DWT_VER_STRIP_MAX * sizeof(int32_t);

    declare_func(void, const int32_t *src, ptrdiff_t src_stride,
                 int32_t *dst_e, int32_t *dst_o, ptrdiff_t dst_stride,
                 int32_t *state, int width, int n_iters);

    for (int i = 0; i < (2 * DWT_VER_MAX_ITERS + 2) * DWT_VER_SRC_STRIDE + 16; i++)
        src[i] = (int32_t)rnd();
    for (int i = 0; i < 4 * FF_DWT_VER_STRIP_MAX; i++)
        st_src[i] = (int32_t)rnd();

    for (int wi = 0; wi < FF_ARRAY_ELEMS(ver_test_widths); wi++) {
        int w = ver_test_widths[wi];
        for (int ii = 0; ii < FF_ARRAY_ELEMS(iters_list); ii++) {
            int n_iters = iters_list[ii];
            memset(dste_ref, 0x3C, sizeof(int32_t) * (DWT_VER_MAX_ITERS * FF_DWT_VER_STRIP_MAX + 16));
            memset(dste_new, 0x3C, sizeof(int32_t) * (DWT_VER_MAX_ITERS * FF_DWT_VER_STRIP_MAX + 16));
            memset(dsto_ref, 0x5A, sizeof(int32_t) * (DWT_VER_MAX_ITERS * FF_DWT_VER_STRIP_MAX + 16));
            memset(dsto_new, 0x5A, sizeof(int32_t) * (DWT_VER_MAX_ITERS * FF_DWT_VER_STRIP_MAX + 16));
            memcpy(st_ref, st_src, sizeof(int32_t) * state_rows * FF_DWT_VER_STRIP_MAX);
            memcpy(st_new, st_src, sizeof(int32_t) * state_rows * FF_DWT_VER_STRIP_MAX);

            call_ref(src + 1, src_stride_b, dste_ref, dsto_ref, dst_stride_b, st_ref, w, n_iters);
            call_new(src + 1, src_stride_b, dste_new, dsto_new, dst_stride_b, st_new, w, n_iters);

            if (memcmp(dste_ref, dste_new, sizeof(int32_t) * (DWT_VER_MAX_ITERS * FF_DWT_VER_STRIP_MAX + 16)) ||
                memcmp(dsto_ref, dsto_new, sizeof(int32_t) * (DWT_VER_MAX_ITERS * FF_DWT_VER_STRIP_MAX + 16)) ||
                memcmp(st_ref, st_new, sizeof(int32_t) * state_rows * FF_DWT_VER_STRIP_MAX))
                fail();
        }
    }

    memcpy(st_new, st_src, sizeof(int32_t) * state_rows * FF_DWT_VER_STRIP_MAX);
    bench_new(src, src_stride_b, dste_new, dsto_new, dst_stride_b, st_new,
              FF_DWT_VER_STRIP_MAX, DWT_VER_MAX_ITERS);
}

static void check_dwt_preshift_97(void)
{
    LOCAL_ALIGNED_32(int32_t, src, [DWT_VER_MAX_ITERS * DWT_VER_SRC_STRIDE + 16]);
    LOCAL_ALIGNED_32(int32_t, ref, [DWT_VER_MAX_ITERS * DWT_VER_SRC_STRIDE + 16]);
    LOCAL_ALIGNED_32(int32_t, new, [DWT_VER_MAX_ITERS * DWT_VER_SRC_STRIDE + 16]);
    static const int heights[] = { 0, 1, 2, 7, 16 };
    ptrdiff_t stride_b = DWT_VER_SRC_STRIDE * sizeof(int32_t);

    declare_func(void, int32_t *data, ptrdiff_t stride, int width, int height);

    for (int i = 0; i < DWT_VER_MAX_ITERS * DWT_VER_SRC_STRIDE + 16; i++)
        src[i] = (int32_t)rnd();

    for (int wi = 0; wi < FF_ARRAY_ELEMS(ver_test_widths); wi++) {
        int w = ver_test_widths[wi];
        for (int hi = 0; hi < FF_ARRAY_ELEMS(heights); hi++) {
            int h = heights[hi];
            memcpy(ref, src, sizeof(int32_t) * (DWT_VER_MAX_ITERS * DWT_VER_SRC_STRIDE + 16));
            memcpy(new, src, sizeof(int32_t) * (DWT_VER_MAX_ITERS * DWT_VER_SRC_STRIDE + 16));
            call_ref(ref + 3, stride_b, w, h);
            call_new(new + 3, stride_b, w, h);
            if (memcmp(ref, new, sizeof(int32_t) * (DWT_VER_MAX_ITERS * DWT_VER_SRC_STRIDE + 16)))
                fail();
        }
    }

    memcpy(new, src, sizeof(int32_t) * (DWT_VER_MAX_ITERS * DWT_VER_SRC_STRIDE + 16));
    bench_new(new, stride_b, FF_DWT_VER_STRIP_MAX, DWT_VER_MAX_ITERS);
}

static void check_dwt_unshift_97(void)
{
    LOCAL_ALIGNED_32(int32_t, src, [DWT_HOR_MAX + 16]);
    LOCAL_ALIGNED_32(int32_t, ref, [DWT_HOR_MAX + 16]);
    LOCAL_ALIGNED_32(int32_t, new, [DWT_HOR_MAX + 16]);

    declare_func(void, int32_t *data, int len);

    for (int i = 0; i < DWT_HOR_MAX + 16; i++)
        src[i] = (int32_t)rnd();

    for (int li = 0; li < FF_ARRAY_ELEMS(hor_test_lens); li++) {
        int len = hor_test_lens[li];
        memcpy(ref, src, sizeof(int32_t) * (DWT_HOR_MAX + 16));
        memcpy(new, src, sizeof(int32_t) * (DWT_HOR_MAX + 16));
        call_ref(ref + 3, len);
        call_new(new + 3, len);
        if (memcmp(ref, new, sizeof(int32_t) * (DWT_HOR_MAX + 16)))
            fail();
    }

    memcpy(new, src, sizeof(int32_t) * (DWT_HOR_MAX + 16));
    bench_new(new, DWT_HOR_MAX);
}

static void check_cblk_quant_prep_53(void)
{
    LOCAL_ALIGNED_32(int32_t, src, [64 * DWT_VER_SRC_STRIDE + 16]);
    LOCAL_ALIGNED_32(int32_t, data_ref, [66 * 66 + 16]);
    LOCAL_ALIGNED_32(int32_t, data_new, [66 * 66 + 16]);
    LOCAL_ALIGNED_32(uint16_t, flags_ref, [66 * 66 + 16]);
    LOCAL_ALIGNED_32(uint16_t, flags_new, [66 * 66 + 16]);
    LOCAL_ALIGNED_64(int32_t, color_ref, [16 * FF_J2K_COL_OR_STRIDE + 16]);
    LOCAL_ALIGNED_64(int32_t, color_new, [16 * FF_J2K_COL_OR_STRIDE + 16]);
    static const int dims[][2] = {
        { 1, 1 }, { 2, 2 }, { 3, 5 }, { 7, 4 }, { 8, 8 }, { 9, 11 },
        { 15, 13 }, { 16, 1 }, { 16, 2 }, { 16, 3 }, { 16, 4 }, { 16, 5 },
        { 16, 15 }, { 16, 16 }, { 17, 7 }, { 31, 16 }, { 32, 32 }, { 64, 64 }
    };

    declare_func(int, int32_t *dst_data, uint16_t *dst_flags,
                 int32_t *col_or, ptrdiff_t t1_stride,
                 const int32_t *src, ptrdiff_t src_stride,
                 int width, int height);

    for (int di = 0; di < FF_ARRAY_ELEMS(dims); di++) {
        int w = dims[di][0];
        int h = dims[di][1];
        ptrdiff_t t1_stride = (w <= 16) ? 18 : ((w <= 32) ? 34 : 66);

        for (int mode = 0; mode < 3; mode++) {
            for (int i = 0; i < 64 * DWT_VER_SRC_STRIDE + 16; i++) {
                if (mode == 0)
                    src[i] = 0;
                else if (mode == 1)
                    src[i] = ((int32_t)rnd() >> 12);
                else
                    src[i] = ((int32_t)rnd() >> 7);
            }
            memset(data_ref,  0x55, sizeof(int32_t) * (66 * 66 + 16));
            memset(data_new,  0x55, sizeof(int32_t) * (66 * 66 + 16));
            memset(flags_ref, 0xA5, sizeof(uint16_t) * (66 * 66 + 16));
            memset(flags_new, 0xA5, sizeof(uint16_t) * (66 * 66 + 16));
            memset(color_ref, 0x3C, sizeof(int32_t) * (16 * FF_J2K_COL_OR_STRIDE + 16));
            memset(color_new, 0x3C, sizeof(int32_t) * (16 * FF_J2K_COL_OR_STRIDE + 16));

            int r_ref = call_ref(data_ref, flags_ref, color_ref, t1_stride, src + 3, DWT_VER_SRC_STRIDE, w, h);
            int r_new = call_new(data_new, flags_new, color_new, t1_stride, src + 3, DWT_VER_SRC_STRIDE, w, h);

            if (r_ref != r_new ||
                memcmp(data_ref,  data_new,  sizeof(int32_t)  * (66 * 66 + 16)) ||
                memcmp(flags_ref, flags_new, sizeof(uint16_t) * (66 * 66 + 16)) ||
                memcmp(color_ref, color_new, sizeof(int32_t)  * (16 * FF_J2K_COL_OR_STRIDE + 16)))
                fail();
        }
    }

    bench_new(data_new, flags_new, color_new, 18, src, DWT_VER_SRC_STRIDE, 16, 16);
}

static void check_cblk_quant_prep_97(void)
{
    LOCAL_ALIGNED_32(int32_t, src, [64 * DWT_VER_SRC_STRIDE + 16]);
    LOCAL_ALIGNED_32(int32_t, data_ref, [66 * 66 + 16]);
    LOCAL_ALIGNED_32(int32_t, data_new, [66 * 66 + 16]);
    LOCAL_ALIGNED_32(uint16_t, flags_ref, [66 * 66 + 16]);
    LOCAL_ALIGNED_32(uint16_t, flags_new, [66 * 66 + 16]);
    LOCAL_ALIGNED_64(int32_t, color_ref, [16 * FF_J2K_COL_OR_STRIDE + 16]);
    LOCAL_ALIGNED_64(int32_t, color_new, [16 * FF_J2K_COL_OR_STRIDE + 16]);
    static const int dims[][2] = {
        { 1, 1 }, { 2, 2 }, { 3, 5 }, { 7, 4 }, { 8, 8 }, { 9, 11 },
        { 15, 13 }, { 16, 1 }, { 16, 2 }, { 16, 3 }, { 16, 4 }, { 16, 5 },
        { 16, 15 }, { 16, 16 }, { 17, 7 }, { 31, 16 }, { 32, 32 }, { 64, 64 }
    };
    static const int32_t mults[] = { 32768, 16384, 53274, 8192, 131072 };

    declare_func(int, int32_t *dst_data, uint16_t *dst_flags,
                 int32_t *col_or, ptrdiff_t t1_stride,
                 const int32_t *src, ptrdiff_t src_stride,
                 int width, int height, int32_t multiplier);

    for (int di = 0; di < FF_ARRAY_ELEMS(dims); di++) {
        int w = dims[di][0];
        int h = dims[di][1];
        ptrdiff_t t1_stride = (w <= 16) ? 18 : ((w <= 32) ? 34 : 66);

        for (int mode = 0; mode < 3; mode++) {
            int32_t mult = mults[(di + mode) % FF_ARRAY_ELEMS(mults)];
            for (int i = 0; i < 64 * DWT_VER_SRC_STRIDE + 16; i++) {
                if (mode == 0)
                    src[i] = 0;
                else if (mode == 1)
                    src[i] = ((int32_t)rnd() >> 12);
                else
                    src[i] = ((int32_t)rnd() >> 7);
            }
            memset(data_ref,  0x55, sizeof(int32_t) * (66 * 66 + 16));
            memset(data_new,  0x55, sizeof(int32_t) * (66 * 66 + 16));
            memset(flags_ref, 0xA5, sizeof(uint16_t) * (66 * 66 + 16));
            memset(flags_new, 0xA5, sizeof(uint16_t) * (66 * 66 + 16));
            memset(color_ref, 0x3C, sizeof(int32_t) * (16 * FF_J2K_COL_OR_STRIDE + 16));
            memset(color_new, 0x3C, sizeof(int32_t) * (16 * FF_J2K_COL_OR_STRIDE + 16));

            int r_ref = call_ref(data_ref, flags_ref, color_ref, t1_stride, src + 3, DWT_VER_SRC_STRIDE, w, h, mult);
            int r_new = call_new(data_new, flags_new, color_new, t1_stride, src + 3, DWT_VER_SRC_STRIDE, w, h, mult);

            if (r_ref != r_new ||
                memcmp(data_ref,  data_new,  sizeof(int32_t)  * (66 * 66 + 16)) ||
                memcmp(flags_ref, flags_new, sizeof(uint16_t) * (66 * 66 + 16)) ||
                memcmp(color_ref, color_new, sizeof(int32_t)  * (16 * FF_J2K_COL_OR_STRIDE + 16)))
                fail();
        }
    }

    bench_new(data_new, flags_new, color_new, 18, src, DWT_VER_SRC_STRIDE, 16, 16, 32768);
}

static void check_copy_plane_8(void)
{
    LOCAL_ALIGNED_32(uint8_t, src, [16 * 300 + 32]);
    LOCAL_ALIGNED_32(int32_t, ref, [16 * 260 + 32]);
    LOCAL_ALIGNED_32(int32_t, new, [16 * 260 + 32]);
    static const int widths[]  = { 1, 3, 7, 8, 9, 15, 16, 17, 31, 32, 33, 63, 64, 255, 256 };
    static const int heights[] = { 1, 2, 7, 16 };

    declare_func(void, int32_t *dst, const uint8_t *src,
                 ptrdiff_t src_linesize, int width, int height, int bias);

    for (int i = 0; i < 16 * 300 + 32; i++)
        src[i] = rnd();

    for (int wi = 0; wi < FF_ARRAY_ELEMS(widths); wi++) {
        int w = widths[wi];
        for (int hi = 0; hi < FF_ARRAY_ELEMS(heights); hi++) {
            int h = heights[hi];
            memset(ref, 0x3C, sizeof(int32_t) * (16 * 260 + 32));
            memset(new, 0x3C, sizeof(int32_t) * (16 * 260 + 32));
            call_ref(ref + 3, src + 5, 283, w, h, 128);
            call_new(new + 3, src + 5, 283, w, h, 128);
            if (memcmp(ref, new, sizeof(int32_t) * (16 * 260 + 32)))
                fail();
        }
    }

    bench_new(new, src, 288, 256, 16, 128);
}

static void check_copy_plane_16(void)
{
    LOCAL_ALIGNED_32(uint16_t, src, [16 * 300 + 32]);
    LOCAL_ALIGNED_32(int32_t,  ref, [16 * 260 + 32]);
    LOCAL_ALIGNED_32(int32_t,  new, [16 * 260 + 32]);
    static const int widths[]  = { 1, 3, 7, 8, 9, 15, 16, 17, 31, 32, 33, 63, 64, 255, 256 };
    static const int heights[] = { 1, 2, 7, 16 };

    declare_func(void, int32_t *dst, const uint16_t *src,
                 ptrdiff_t src_linesize, int width, int height, int bias);

    for (int i = 0; i < 16 * 300 + 32; i++)
        src[i] = rnd();

    for (int wi = 0; wi < FF_ARRAY_ELEMS(widths); wi++) {
        int w = widths[wi];
        for (int hi = 0; hi < FF_ARRAY_ELEMS(heights); hi++) {
            int h = heights[hi];
            memset(ref, 0x3C, sizeof(int32_t) * (16 * 260 + 32));
            memset(new, 0x3C, sizeof(int32_t) * (16 * 260 + 32));
            call_ref(ref + 3, src + 5, 283 * 2, w, h, 2048);
            call_new(new + 3, src + 5, 283 * 2, w, h, 2048);
            if (memcmp(ref, new, sizeof(int32_t) * (16 * 260 + 32)))
                fail();
        }
    }

    bench_new(new, src, 288 * 2, 256, 16, 2048);
}

void checkasm_check_jpeg2000dsp(void)
{
    Jpeg2000DSPContext h;

    ff_jpeg2000dsp_init(&h);

    if (check_func(h.mct_decode[FF_DWT53], "jpeg2000_rct_int"))
        check_rct_int();
    if (check_func(h.mct_decode[FF_DWT97], "jpeg2000_ict_float"))
        check_ict_float();
    if (check_func(h.mct_decode[FF_DWT97_INT], "jpeg2000_ict_int"))
        check_ict_int();

    report("mct_decode");

    if (check_func(h.dwt_hor_53, "jpeg2000_dwt_hor_53"))
        check_dwt_hor_int();
    if (check_func(h.dwt_hor_97_float, "jpeg2000_dwt_hor_97_float"))
        check_dwt_hor_97_float();
    if (check_func(h.dwt_hor_97_int, "jpeg2000_dwt_hor_97_int"))
        check_dwt_hor_int();
    if (check_func(h.dwt_hor_fwd_53, "jpeg2000_dwt_hor_fwd_53"))
        check_dwt_hor_int();
    if (check_func(h.dwt_hor_fwd_97_int, "jpeg2000_dwt_hor_fwd_97_int"))
        check_dwt_hor_int();

    report("dwt_hor");

    if (check_func(h.dwt_ver_53_loop, "jpeg2000_dwt_ver_53_loop"))
        check_dwt_ver_int(2);
    if (check_func(h.dwt_ver_97_float_loop, "jpeg2000_dwt_ver_97_float_loop"))
        check_dwt_ver_97_float();
    if (check_func(h.dwt_ver_97_int_loop, "jpeg2000_dwt_ver_97_int_loop"))
        check_dwt_ver_int(4);
    if (check_func(h.dwt_ver_fwd_53_loop, "jpeg2000_dwt_ver_fwd_53_loop"))
        check_dwt_ver_fwd_int(2);
    if (check_func(h.dwt_ver_fwd_97_int_loop, "jpeg2000_dwt_ver_fwd_97_int_loop"))
        check_dwt_ver_fwd_int(4);

    report("dwt_ver");

    if (check_func(h.dwt_preshift_97, "jpeg2000_dwt_preshift_97"))
        check_dwt_preshift_97();
    if (check_func(h.dwt_unshift_97, "jpeg2000_dwt_unshift_97"))
        check_dwt_unshift_97();

    report("dwt_shift");

    if (check_func(h.cblk_quant_prep_53, "jpeg2000_cblk_quant_prep_53"))
        check_cblk_quant_prep_53();
    if (check_func(h.cblk_quant_prep_97, "jpeg2000_cblk_quant_prep_97"))
        check_cblk_quant_prep_97();

    report("cblk_quant_prep");

    if (check_func(h.copy_plane_8, "jpeg2000_copy_plane_8"))
        check_copy_plane_8();
    if (check_func(h.copy_plane_16, "jpeg2000_copy_plane_16"))
        check_copy_plane_16();

    report("copy_plane");
}
