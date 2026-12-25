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

#include "libavcodec/cfhddsp.h"
#include "libavutil/common.h"
#include "libavutil/mem.h"

#define MAX_W      1920
#define MAX_H      64
#define MAX_STRIDE 2048

static void fill_cfhd_buf(int16_t *buf, int count, int mode)
{
    for (int i = 0; i < count; i++) {
        if (mode == 0)
            buf[i] = (int16_t)((int)(rnd() & 0x7FFF) - 16384);
        else if (mode == 1)
            buf[i] = (int16_t)((int)(rnd() & 0x1FFF) - 4096);
        else if (mode == 2)
            buf[i] = (i & 1) ? 16383 : -16384;
        else
            buf[i] = (rnd() & 3) ? 0 : (int16_t)((int)(rnd() % 8192) - 4096);
    }
}

static void check_horiz(CFHDDSPContext *dsp, int shl2)
{
    static const int widths[]  = { 6, 7, 8, 9, 10, 15, 16, 17, 18, 19, 31, 32, 33, 34, 35, 63, 64, 65, 240, 960 };
    static const int heights[] = { 6, 7, 8, 15, 16 };
    const size_t in_elems  = (size_t)MAX_H * MAX_STRIDE;
    const size_t out_elems = (size_t)MAX_H * 2 * MAX_STRIDE;
    int16_t *low     = av_malloc_array(in_elems,  sizeof(int16_t));
    int16_t *high    = av_malloc_array(in_elems,  sizeof(int16_t));
    int16_t *out_ref = av_malloc_array(out_elems, sizeof(int16_t));
    int16_t *out_new = av_malloc_array(out_elems, sizeof(int16_t));

    void (*func)(int16_t *, ptrdiff_t, const int16_t *, ptrdiff_t,
                 const int16_t *, ptrdiff_t, int, int) =
        shl2 ? dsp->horiz_filter_shl2 : dsp->horiz_filter;

    if (!low || !high || !out_ref || !out_new)
        fail();

    if (check_func(func, "%s", shl2 ? "cfhd_horiz_filter_shl2" : "cfhd_horiz_filter")) {
        declare_func(void, int16_t *output, ptrdiff_t out_stride,
                     const int16_t *low, ptrdiff_t low_stride,
                     const int16_t *high, ptrdiff_t high_stride,
                     int width, int height);

        for (int wi = 0; wi < FF_ARRAY_ELEMS(widths); wi++) {
            int w = widths[wi];
            int h = heights[wi % FF_ARRAY_ELEMS(heights)];
            ptrdiff_t lstride = FFALIGN(w, 8) + 8;
            ptrdiff_t hstride = FFALIGN(w, 8) + 16;
            ptrdiff_t ostride = FFALIGN(w, 8) + 24;

            for (int mode = 0; mode < 4; mode++) {
                fill_cfhd_buf(low,  h * (int)lstride, shl2 ? (mode & 1 ? 1 : 3) : mode);
                fill_cfhd_buf(high, h * (int)hstride, shl2 ? (mode & 1 ? 1 : 3) : mode);
                memset(out_ref, 0x5A, (size_t)h * (size_t)ostride * 2 * sizeof(int16_t));
                memset(out_new, 0x5A, (size_t)h * (size_t)ostride * 2 * sizeof(int16_t));

                call_ref(out_ref, ostride, low, lstride, high, hstride, w, h);
                call_new(out_new, ostride, low, lstride, high, hstride, w, h);

                if (memcmp(out_ref, out_new, (size_t)h * (size_t)ostride * 2 * sizeof(int16_t)))
                    fail();
            }
        }
        bench_new(out_new, 1024, low, 1024, high, 1024, 960, 64);
    }

    av_free(low);
    av_free(high);
    av_free(out_ref);
    av_free(out_new);
    report("%s", shl2 ? "cfhd_horiz_filter_shl2" : "cfhd_horiz_filter");
}

static void check_horiz_clip(int bpc)
{
    static const int widths[] = { 6, 7, 8, 9, 10, 15, 16, 17, 18, 19, 31, 32, 33, 34, 35, 63, 64, 65, 960, 1920 };
    int16_t *low     = av_malloc_array(MAX_STRIDE, sizeof(int16_t));
    int16_t *high    = av_malloc_array(MAX_STRIDE, sizeof(int16_t));
    int16_t *out_ref = av_malloc_array(MAX_STRIDE * 2, sizeof(int16_t));
    int16_t *out_new = av_malloc_array(MAX_STRIDE * 2, sizeof(int16_t));
    CFHDDSPContext dsp;

    if (!low || !high || !out_ref || !out_new)
        fail();

    ff_cfhddsp_init(&dsp, bpc, 0);

    if (check_func(dsp.horiz_filter_clip, "cfhd_horiz_filter_clip%d", bpc)) {
        declare_func(void, int16_t *output, const int16_t *low, const int16_t *high,
                     int width, int bpc);

        for (int wi = 0; wi < FF_ARRAY_ELEMS(widths); wi++) {
            int w = widths[wi];
            for (int mode = 0; mode < 4; mode++) {
                fill_cfhd_buf(low,  w, mode);
                fill_cfhd_buf(high, w, mode);
                memset(out_ref, 0x5A, (size_t)(w * 2 + 64) * sizeof(int16_t));
                memset(out_new, 0x5A, (size_t)(w * 2 + 64) * sizeof(int16_t));

                call_ref(out_ref, low, high, w, bpc);
                call_new(out_new, low, high, w, bpc);

                if (memcmp(out_ref, out_new, (size_t)(w * 2 + 64) * sizeof(int16_t)))
                    fail();
            }
        }
        bench_new(out_new, low, high, 1920, bpc);
    }

    av_free(low);
    av_free(high);
    av_free(out_ref);
    av_free(out_new);
    report("cfhd_horiz_filter_clip%d", bpc);
}

static void check_vert(CFHDDSPContext *dsp, int mid_only)
{
    static const int widths[]  = { 6, 7, 8, 9, 15, 16, 17, 31, 32, 33, 63, 64, 65, 127, 240, 960 };
    static const int heights[] = { 6, 7, 8, 9, 15, 16, 17, 32, 33 };
    const size_t in_elems  = (size_t)(MAX_H + 4) * MAX_STRIDE;
    const size_t out_elems = (size_t)(MAX_H * 2 + 4) * MAX_STRIDE;
    int16_t *low     = av_malloc_array(in_elems,  sizeof(int16_t));
    int16_t *high    = av_malloc_array(in_elems,  sizeof(int16_t));
    int16_t *out_ref = av_malloc_array(out_elems, sizeof(int16_t));
    int16_t *out_new = av_malloc_array(out_elems, sizeof(int16_t));

    void (*func)(int16_t *, ptrdiff_t, const int16_t *, ptrdiff_t,
                 const int16_t *, ptrdiff_t, int, int) =
        mid_only ? dsp->vert_filter_mid : dsp->vert_filter;

    if (!low || !high || !out_ref || !out_new)
        fail();

    if (check_func(func, "%s", mid_only ? "cfhd_vert_filter_mid" : "cfhd_vert_filter")) {
        declare_func(void, int16_t *output, ptrdiff_t out_stride,
                     const int16_t *low, ptrdiff_t low_stride,
                     const int16_t *high, ptrdiff_t high_stride,
                     int width, int height);

        for (int wi = 0; wi < FF_ARRAY_ELEMS(widths); wi++) {
            int w = widths[wi];
            int h = heights[wi % FF_ARRAY_ELEMS(heights)];
            ptrdiff_t lstride = FFALIGN(w, 8) + 8;
            ptrdiff_t hstride = FFALIGN(w, 8) + 16;
            ptrdiff_t ostride = FFALIGN(w, 8) + 24;

            for (int mode = 0; mode < 4; mode++) {
                fill_cfhd_buf(low,  (h + 2) * (int)lstride, mode);
                fill_cfhd_buf(high, (h + 2) * (int)hstride, mode);
                memset(out_ref, 0x5A, (size_t)(h * 2) * (size_t)ostride * sizeof(int16_t));
                memset(out_new, 0x5A, (size_t)(h * 2) * (size_t)ostride * sizeof(int16_t));

                const int16_t *lp = mid_only ? (low  + lstride) : low;
                const int16_t *hp = mid_only ? (high + hstride) : high;

                call_ref(out_ref, ostride, lp, lstride, hp, hstride, w, h);
                call_new(out_new, ostride, lp, lstride, hp, hstride, w, h);

                if (memcmp(out_ref, out_new, (size_t)(h * 2) * (size_t)ostride * sizeof(int16_t)))
                    fail();
            }
        }
        bench_new(out_new, 1024, low + 1024, 1024, high + 1024, 1024, 960, 60);
    }

    av_free(low);
    av_free(high);
    av_free(out_ref);
    av_free(out_new);
    report("%s", mid_only ? "cfhd_vert_filter_mid" : "cfhd_vert_filter");
}

void checkasm_check_cfhddsp(void)
{
    CFHDDSPContext dsp;
    ff_cfhddsp_init(&dsp, 10, 0);

    check_horiz(&dsp, 0);
    check_horiz(&dsp, 1);
    check_horiz_clip(10);
    check_horiz_clip(12);
    check_vert(&dsp, 0);
    check_vert(&dsp, 1);
}
