/*
 * WebP decoder DSP functions (portable C reference + CPUID dispatch)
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

#include "config.h"
#include "libavutil/attributes.h"
#include "libavutil/common.h"
#include "libavutil/intreadwrite.h"
#include "webpdsp.h"

static void webp_add_green_c(uint8_t *dst, int width)
{
    for (int x = 0; x < width; x++, dst += 4) {
        uint8_t g = dst[2];
        dst[1] += g;
        dst[3] += g;
    }
}

static av_always_inline uint8_t color_delta(int pred_s8, uint8_t color)
{
    return (uint8_t)((pred_s8 * (int)(int8_t)color) >> 5);
}

static void webp_color_transform_span_c(uint8_t *dst, int width,
                                        int g2r, int g2b, int r2b)
{
    const int s_g2r = (int)(int8_t)g2r;
    const int s_g2b = (int)(int8_t)g2b;
    const int s_r2b = (int)(int8_t)r2b;

    for (int x = 0; x < width; x++, dst += 4) {
        uint8_t g = dst[2];
        dst[1] += color_delta(s_g2r, g);
        dst[3] += (uint8_t)(color_delta(s_g2b, g) + color_delta(s_r2b, dst[1]));
    }
}

static void webp_pred0_c(uint8_t *dst, const uint8_t *top, int width)
{
    (void)top;
    for (int x = 0; x < width; x++, dst += 4)
        dst[0] += 0xFF;
}

static void webp_pred1_c(uint8_t *dst, const uint8_t *top, int width)
{
    (void)top;
    for (int x = 0; x < width; x++, dst += 4) {
        dst[0] += dst[-4];
        dst[1] += dst[-3];
        dst[2] += dst[-2];
        dst[3] += dst[-1];
    }
}

static void webp_pred2_c(uint8_t *dst, const uint8_t *top, int width)
{
    for (int x = 0; x < width; x++, dst += 4, top += 4) {
        dst[0] += top[0];
        dst[1] += top[1];
        dst[2] += top[2];
        dst[3] += top[3];
    }
}

static void webp_pred3_c(uint8_t *dst, const uint8_t *top, int width)
{
    webp_pred2_c(dst, top + 4, width);
}

static void webp_pred4_c(uint8_t *dst, const uint8_t *top, int width)
{
    webp_pred2_c(dst, top - 4, width);
}

static void webp_pred5_c(uint8_t *dst, const uint8_t *top, int width)
{
    for (int x = 0; x < width; x++, dst += 4, top += 4) {
        dst[0] += (top[0] + ((dst[-4] + top[4]) >> 1)) >> 1;
        dst[1] += (top[1] + ((dst[-3] + top[5]) >> 1)) >> 1;
        dst[2] += (top[2] + ((dst[-2] + top[6]) >> 1)) >> 1;
        dst[3] += (top[3] + ((dst[-1] + top[7]) >> 1)) >> 1;
    }
}

static void webp_pred6_c(uint8_t *dst, const uint8_t *top, int width)
{
    for (int x = 0; x < width; x++, dst += 4, top += 4) {
        dst[0] += (dst[-4] + top[-4]) >> 1;
        dst[1] += (dst[-3] + top[-3]) >> 1;
        dst[2] += (dst[-2] + top[-2]) >> 1;
        dst[3] += (dst[-1] + top[-1]) >> 1;
    }
}

static void webp_pred7_c(uint8_t *dst, const uint8_t *top, int width)
{
    for (int x = 0; x < width; x++, dst += 4, top += 4) {
        dst[0] += (dst[-4] + top[0]) >> 1;
        dst[1] += (dst[-3] + top[1]) >> 1;
        dst[2] += (dst[-2] + top[2]) >> 1;
        dst[3] += (dst[-1] + top[3]) >> 1;
    }
}

static void webp_pred8_c(uint8_t *dst, const uint8_t *top, int width)
{
    for (int x = 0; x < width; x++, dst += 4, top += 4) {
        dst[0] += (top[-4] + top[0]) >> 1;
        dst[1] += (top[-3] + top[1]) >> 1;
        dst[2] += (top[-2] + top[2]) >> 1;
        dst[3] += (top[-1] + top[3]) >> 1;
    }
}

static void webp_pred9_c(uint8_t *dst, const uint8_t *top, int width)
{
    webp_pred8_c(dst, top + 4, width);
}

static void webp_pred10_c(uint8_t *dst, const uint8_t *top, int width)
{
    for (int x = 0; x < width; x++, dst += 4, top += 4) {
        dst[0] += (((dst[-4] + top[-4]) >> 1) + ((top[0] + top[4]) >> 1)) >> 1;
        dst[1] += (((dst[-3] + top[-3]) >> 1) + ((top[1] + top[5]) >> 1)) >> 1;
        dst[2] += (((dst[-2] + top[-2]) >> 1) + ((top[2] + top[6]) >> 1)) >> 1;
        dst[3] += (((dst[-1] + top[-1]) >> 1) + ((top[3] + top[7]) >> 1)) >> 1;
    }
}

static void webp_pred11_c(uint8_t *dst, const uint8_t *top, int width)
{
    for (int x = 0; x < width; x++, dst += 4, top += 4) {
        const uint8_t *p_l  = dst - 4;
        const uint8_t *p_tl = top - 4;
        int diff = (FFABS(p_l[0] - p_tl[0]) - FFABS(top[0] - p_tl[0])) +
                   (FFABS(p_l[1] - p_tl[1]) - FFABS(top[1] - p_tl[1])) +
                   (FFABS(p_l[2] - p_tl[2]) - FFABS(top[2] - p_tl[2])) +
                   (FFABS(p_l[3] - p_tl[3]) - FFABS(top[3] - p_tl[3]));
        const uint8_t *pred = (diff <= 0) ? top : p_l;
        dst[0] += pred[0];
        dst[1] += pred[1];
        dst[2] += pred[2];
        dst[3] += pred[3];
    }
}

static void webp_pred12_c(uint8_t *dst, const uint8_t *top, int width)
{
    for (int x = 0; x < width; x++, dst += 4, top += 4) {
        dst[0] += av_clip_uint8(dst[-4] + top[0] - top[-4]);
        dst[1] += av_clip_uint8(dst[-3] + top[1] - top[-3]);
        dst[2] += av_clip_uint8(dst[-2] + top[2] - top[-2]);
        dst[3] += av_clip_uint8(dst[-1] + top[3] - top[-1]);
    }
}

static av_always_inline uint8_t clamp_add_sub_half(int a, int b, int c)
{
    int d = (a + b) >> 1;
    return av_clip_uint8(d + (d - c) / 2);
}

static void webp_pred13_c(uint8_t *dst, const uint8_t *top, int width)
{
    for (int x = 0; x < width; x++, dst += 4, top += 4) {
        dst[0] += clamp_add_sub_half(dst[-4], top[0], top[-4]);
        dst[1] += clamp_add_sub_half(dst[-3], top[1], top[-3]);
        dst[2] += clamp_add_sub_half(dst[-2], top[2], top[-2]);
        dst[3] += clamp_add_sub_half(dst[-1], top[3], top[-1]);
    }
}

static void webp_expand_pal8_c(uint8_t *dst, const uint32_t *palette, int width)
{
    uint32_t *d = (uint32_t *)dst;
    int x = 0;

    for (; x + 3 < width; x += 4) {
        uint32_t p0 = palette[dst[x * 4 +  2]];
        uint32_t p1 = palette[dst[x * 4 +  6]];
        uint32_t p2 = palette[dst[x * 4 + 10]];
        uint32_t p3 = palette[dst[x * 4 + 14]];
        AV_WN32(&d[x + 0], p0);
        AV_WN32(&d[x + 1], p1);
        AV_WN32(&d[x + 2], p2);
        AV_WN32(&d[x + 3], p3);
    }
    for (; x < width; x++)
        AV_WN32(&d[x], palette[dst[x * 4 + 2]]);
}

static void webp_unpack_pal4_rev_c(uint8_t *row, const uint32_t *palette,
                                   const uint8_t *pal_planar, int width)
{
    int full = width >> 1;
    (void)pal_planar;

    if (width & 1) {
        uint8_t g = row[4 * full + 2];
        AV_WN32(row + 4 * (width - 1), palette[g & 15]);
    }
    for (int rx = full - 1; rx >= 0; rx--) {
        uint8_t g = row[4 * rx + 2];
        uint32_t p0 = palette[g & 15];
        uint32_t p1 = palette[g >> 4];
        AV_WN32(row + 8 * rx + 0, p0);
        AV_WN32(row + 8 * rx + 4, p1);
    }
}

static void webp_extract_green_c(uint8_t *dst, const uint8_t *src_argb, int width)
{
    for (int x = 0; x < width; x++)
        dst[x] = src_argb[4 * x + 2];
}

static void webp_alpha_filter_vert_c(uint8_t *dst, const uint8_t *top, int width)
{
    for (int x = 0; x < width; x++)
        dst[x] += top[x];
}

static void webp_alpha_filter_horiz_c(uint8_t *dst, int width)
{
    for (int x = 0; x < width; x++)
        dst[x] += dst[x - 1];
}

av_cold void ff_webpdsp_init(WebPDSPContext *dsp)
{
    dsp->add_green            = webp_add_green_c;
    dsp->color_transform_span = webp_color_transform_span_c;
    dsp->predictor_span[ 0]   = webp_pred0_c;
    dsp->predictor_span[ 1]   = webp_pred1_c;
    dsp->predictor_span[ 2]   = webp_pred2_c;
    dsp->predictor_span[ 3]   = webp_pred3_c;
    dsp->predictor_span[ 4]   = webp_pred4_c;
    dsp->predictor_span[ 5]   = webp_pred5_c;
    dsp->predictor_span[ 6]   = webp_pred6_c;
    dsp->predictor_span[ 7]   = webp_pred7_c;
    dsp->predictor_span[ 8]   = webp_pred8_c;
    dsp->predictor_span[ 9]   = webp_pred9_c;
    dsp->predictor_span[10]   = webp_pred10_c;
    dsp->predictor_span[11]   = webp_pred11_c;
    dsp->predictor_span[12]   = webp_pred12_c;
    dsp->predictor_span[13]   = webp_pred13_c;
    dsp->expand_pal8          = webp_expand_pal8_c;
    dsp->unpack_pal4_rev      = webp_unpack_pal4_rev_c;
    dsp->extract_green        = webp_extract_green_c;
    dsp->alpha_filter_vert    = webp_alpha_filter_vert_c;
    dsp->alpha_filter_horiz   = webp_alpha_filter_horiz_c;

#if ARCH_X86 && HAVE_X86ASM
    ff_webpdsp_init_x86(dsp);
#elif ARCH_AARCH64
    ff_webpdsp_init_aarch64(dsp);
#endif
}
