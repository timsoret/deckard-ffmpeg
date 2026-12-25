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

#include "libavcodec/cfhdencdsp.h"
#include "libavutil/common.h"
#include "libavutil/mem.h"

#define MAX_W      2048
#define MAX_H      80
#define MAX_STRIDE 2048

static void fill_enc_buf(int16_t *buf, int count, int mode)
{
    for (int i = 0; i < count; i++) {
        if (mode == 0)
            buf[i] = (int16_t)(rnd() & 0x0FFF);         /* 12-bit unsigned pixels */
        else if (mode == 1)
            buf[i] = (int16_t)((int)(rnd() & 0x7FFF) - 16384);
        else if (mode == 2)
            buf[i] = (int16_t)rnd();                    /* full int16_t incl saturation */
        else
            buf[i] = (i & 1) ? 32767 : -32768;          /* saturation extremes */
    }
}

static void check_horiz(CFHDEncDSPContext *dsp)
{
    static const int widths[]  = { 6, 8, 10, 16, 18, 20, 32, 34, 36, 38, 64, 66, 96, 128, 240, 960, 1920 };
    static const int heights[] = { 6, 7, 8, 15, 16 };
    const size_t in_elems  = (size_t)MAX_H * MAX_STRIDE;
    const size_t out_elems = (size_t)MAX_H * (MAX_STRIDE / 2 + 64);
    int16_t *in       = av_malloc_array(in_elems,  sizeof(int16_t));
    int16_t *low_ref  = av_malloc_array(out_elems, sizeof(int16_t));
    int16_t *high_ref = av_malloc_array(out_elems, sizeof(int16_t));
    int16_t *low_new  = av_malloc_array(out_elems, sizeof(int16_t));
    int16_t *high_new = av_malloc_array(out_elems, sizeof(int16_t));

    if (!in || !low_ref || !high_ref || !low_new || !high_new)
        fail();

    if (check_func(dsp->horiz_filter, "cfhdenc_horiz_filter")) {
        declare_func(void, const int16_t *input, int16_t *low, int16_t *high,
                     ptrdiff_t in_stride, ptrdiff_t low_stride,
                     ptrdiff_t high_stride, int width, int height);

        for (int wi = 0; wi < FF_ARRAY_ELEMS(widths); wi++) {
            int w = widths[wi];
            int h = heights[wi % FF_ARRAY_ELEMS(heights)];
            ptrdiff_t istride = FFALIGN(w, 16) + 16;
            ptrdiff_t lstride = FFALIGN(w / 2, 8) + 8;
            ptrdiff_t hstride = FFALIGN(w / 2, 8) + 16;

            for (int mode = 0; mode < 4; mode++) {
                fill_enc_buf(in, h * (int)istride, mode);
                memset(low_ref,  0x5A, (size_t)h * (size_t)lstride * sizeof(int16_t));
                memset(low_new,  0x5A, (size_t)h * (size_t)lstride * sizeof(int16_t));
                memset(high_ref, 0x5A, (size_t)h * (size_t)hstride * sizeof(int16_t));
                memset(high_new, 0x5A, (size_t)h * (size_t)hstride * sizeof(int16_t));

                call_ref(in, low_ref, high_ref, istride, lstride, hstride, w, h);
                call_new(in, low_new, high_new, istride, lstride, hstride, w, h);

                if (memcmp(low_ref,  low_new,  (size_t)h * (size_t)lstride * sizeof(int16_t)) ||
                    memcmp(high_ref, high_new, (size_t)h * (size_t)hstride * sizeof(int16_t)))
                    fail();
            }
        }
        bench_new(in, low_new, high_new, 1984, 1024, 1024, 1920, 64);
    }

    av_free(in);
    av_free(low_ref);
    av_free(high_ref);
    av_free(low_new);
    av_free(high_new);
    report("cfhdenc_horiz_filter");
}

static void check_vert(CFHDEncDSPContext *dsp, int div4)
{
    static const int widths[]  = { 6, 7, 8, 9, 15, 16, 17, 31, 32, 33, 63, 64, 65, 127, 240, 960 };
    static const int heights[] = { 6, 8, 10, 16, 32, 34, 36, 38, 64, 70 };
    const size_t in_elems  = (size_t)MAX_H * MAX_STRIDE;
    const size_t out_elems = (size_t)(MAX_H / 2 + 4) * MAX_STRIDE;
    int16_t *in       = av_malloc_array(in_elems,  sizeof(int16_t));
    int16_t *low_ref  = av_malloc_array(out_elems, sizeof(int16_t));
    int16_t *high_ref = av_malloc_array(out_elems, sizeof(int16_t));
    int16_t *low_new  = av_malloc_array(out_elems, sizeof(int16_t));
    int16_t *high_new = av_malloc_array(out_elems, sizeof(int16_t));

    void (*func)(const int16_t *, int16_t *, int16_t *, ptrdiff_t, ptrdiff_t, ptrdiff_t, int, int) =
        div4 ? dsp->vert_filter_div4 : dsp->vert_filter;

    if (!in || !low_ref || !high_ref || !low_new || !high_new)
        fail();

    if (check_func(func, "%s", div4 ? "cfhdenc_vert_filter_div4" : "cfhdenc_vert_filter")) {
        declare_func(void, const int16_t *input, int16_t *low, int16_t *high,
                     ptrdiff_t in_stride, ptrdiff_t low_stride,
                     ptrdiff_t high_stride, int width, int height);

        for (int wi = 0; wi < FF_ARRAY_ELEMS(widths); wi++) {
            int w = widths[wi];
            int h = heights[wi % FF_ARRAY_ELEMS(heights)];
            ptrdiff_t istride = FFALIGN(w, 8) + 8;
            ptrdiff_t lstride = FFALIGN(w, 8) + 16;
            ptrdiff_t hstride = FFALIGN(w, 8) + 24;

            for (int mode = 0; mode < 4; mode++) {
                fill_enc_buf(in, h * (int)istride, mode);
                memset(low_ref,  0x5A, (size_t)(h / 2) * (size_t)lstride * sizeof(int16_t));
                memset(low_new,  0x5A, (size_t)(h / 2) * (size_t)lstride * sizeof(int16_t));
                memset(high_ref, 0x5A, (size_t)(h / 2) * (size_t)hstride * sizeof(int16_t));
                memset(high_new, 0x5A, (size_t)(h / 2) * (size_t)hstride * sizeof(int16_t));

                call_ref(in, low_ref, high_ref, istride, lstride, hstride, w, h);
                call_new(in, low_new, high_new, istride, lstride, hstride, w, h);

                if (memcmp(low_ref,  low_new,  (size_t)(h / 2) * (size_t)lstride * sizeof(int16_t)) ||
                    memcmp(high_ref, high_new, (size_t)(h / 2) * (size_t)hstride * sizeof(int16_t)))
                    fail();
            }
        }
        bench_new(in, low_new, high_new, 1024, 1024, 1024, 960, 64);
    }

    av_free(in);
    av_free(low_ref);
    av_free(high_ref);
    av_free(low_new);
    av_free(high_new);
    report("%s", div4 ? "cfhdenc_vert_filter_div4" : "cfhdenc_vert_filter");
}

static void check_quantize_band(CFHDEncDSPContext *dsp)
{
    static const int widths[] = { 1, 3, 6, 7, 8, 9, 15, 16, 17, 31, 32, 33, 63, 64, 65, 240, 960 };
    static const unsigned quants[] = { 2, 3, 4, 6, 7, 8, 9, 16, 24, 32, 48, 64, 128, 256, 512, 1024, 1536 };
    const size_t elems = (size_t)MAX_H * MAX_STRIDE;
    int16_t *src     = av_malloc_array(elems, sizeof(int16_t));
    int16_t *buf_ref = av_malloc_array(elems, sizeof(int16_t));
    int16_t *buf_new = av_malloc_array(elems, sizeof(int16_t));

    if (!src || !buf_ref || !buf_new)
        fail();

    if (check_func(dsp->quantize_band, "cfhdenc_quantize_band")) {
        declare_func(void, int16_t *input, int width, ptrdiff_t a_width,
                     int height, unsigned quantization);

        for (int wi = 0; wi < FF_ARRAY_ELEMS(widths); wi++) {
            int w = widths[wi];
            int h = (wi & 1) ? 7 : 6;
            ptrdiff_t stride = FFALIGN(w, 8) + 16;
            unsigned q = quants[wi % FF_ARRAY_ELEMS(quants)];

            for (int mode = 0; mode < 4; mode++) {
                memset(src, 0x5A, (size_t)h * (size_t)stride * sizeof(int16_t));
                for (int y = 0; y < h; y++) {
                    for (int x = 0; x < w; x++) {
                        int16_t v;
                        if (mode == 0)
                            v = (int16_t)rnd();
                        else if (mode == 1)
                            v = (int16_t)((int)(rnd() % 4097) - 2048);
                        else if (mode == 2) {
                            static const int16_t edge_vals[] = {
                                -32768, -32767, -32766, -2049, -2048, -2047, -1025, -1024, -1023,
                                -16, -4, -3, -2, -1, 0, 1, 2, 3, 4, 16,
                                1023, 1024, 1025, 2047, 2048, 2049, 32766, 32767
                            };
                            v = edge_vals[(y * w + x) % FF_ARRAY_ELEMS(edge_vals)];
                        } else {
                            v = (rnd() & 3) ? 0 : (int16_t)((int)(rnd() % 2049) - 1024);
                        }
                        src[y * stride + x] = v;
                    }
                }
                memcpy(buf_ref, src, (size_t)h * (size_t)stride * sizeof(int16_t));
                memcpy(buf_new, src, (size_t)h * (size_t)stride * sizeof(int16_t));

                call_ref(buf_ref, w, stride, h, q);
                call_new(buf_new, w, stride, h, q);

                if (memcmp(buf_ref, buf_new, (size_t)h * (size_t)stride * sizeof(int16_t)))
                    fail();
            }
        }
        bench_new(buf_new, 960, 1024, 64, 16);
    }

    av_free(src);
    av_free(buf_ref);
    av_free(buf_new);
    report("cfhdenc_quantize_band");
}

static void check_nonzero_mask(CFHDEncDSPContext *dsp)
{
    static const int widths[] = {
        1, 6, 7, 8, 15, 16, 31, 32, 33, 63, 64, 65, 95, 96, 97, 127, 128, 129, 240, 480, 960, 1920
    };
    int16_t  *src      = av_malloc_array(MAX_STRIDE, sizeof(int16_t));
    uint64_t *mask_ref = av_malloc_array(MAX_STRIDE / 64 + 8, sizeof(uint64_t));
    uint64_t *mask_new = av_malloc_array(MAX_STRIDE / 64 + 8, sizeof(uint64_t));

    if (!src || !mask_ref || !mask_new)
        fail();

    if (check_func(dsp->nonzero_mask, "cfhdenc_nonzero_mask")) {
        declare_func(void, const int16_t *src, uint64_t *mask, int width);

        for (int wi = 0; wi < FF_ARRAY_ELEMS(widths); wi++) {
            int w = widths[wi];
            int n_words = (w + 63) >> 6;

            for (int mode = 0; mode < 5; mode++) {
                memset(src, 0x7F, (size_t)MAX_STRIDE * sizeof(int16_t)); /* non-zero poison past w! */
                for (int x = 0; x < w; x++) {
                    if (mode == 0)
                        src[x] = 0;
                    else if (mode == 1)
                        src[x] = (x & 1) ? -1 : 1;
                    else if (mode == 2)
                        src[x] = (x == 0 || x == w - 1 || x == 31 || x == 32 || x == 63) ? 42 : 0;
                    else if (mode == 3)
                        src[x] = ((rnd() & 7) == 0) ? (int16_t)((rnd() & 0xFF) | 1) : 0;
                    else
                        src[x] = (rnd() & 1) ? (int16_t)rnd() : 0;
                }
                memset(mask_ref, 0x5A, (size_t)(n_words + 4) * sizeof(uint64_t));
                memset(mask_new, 0x5A, (size_t)(n_words + 4) * sizeof(uint64_t));

                call_ref(src, mask_ref, w);
                call_new(src, mask_new, w);

                if (memcmp(mask_ref, mask_new, (size_t)(n_words + 4) * sizeof(uint64_t)))
                    fail();
            }
        }
        bench_new(src, mask_new, 1920);
    }

    av_free(src);
    av_free(mask_ref);
    av_free(mask_new);
    report("cfhdenc_nonzero_mask");
}

void checkasm_check_cfhdencdsp(void)
{
    CFHDEncDSPContext dsp;
    ff_cfhdencdsp_init(&dsp);

    check_horiz(&dsp);
    check_vert(&dsp, 0);
    check_vert(&dsp, 1);
    check_quantize_band(&dsp);
    check_nonzero_mask(&dsp);
}
