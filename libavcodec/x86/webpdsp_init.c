/*
 * x86-optimized WebP decoder DSP init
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
#include "libavutil/cpu.h"
#include "libavutil/x86/cpu.h"
#include "libavcodec/webpdsp.h"

#if ARCH_X86_64 && HAVE_AVX2_EXTERNAL
void ff_webp_add_green_avx2(uint8_t *dst, int width);
void ff_webp_color_transform_span_avx2(uint8_t *dst, int width,
                                       int g2r, int g2b, int r2b);
void ff_webp_pred0_avx2 (uint8_t *dst, const uint8_t *top, int width);
void ff_webp_pred1_avx2 (uint8_t *dst, const uint8_t *top, int width);
void ff_webp_pred2_avx2 (uint8_t *dst, const uint8_t *top, int width);
void ff_webp_pred3_avx2 (uint8_t *dst, const uint8_t *top, int width);
void ff_webp_pred4_avx2 (uint8_t *dst, const uint8_t *top, int width);
void ff_webp_pred5_avx2 (uint8_t *dst, const uint8_t *top, int width);
void ff_webp_pred6_avx2 (uint8_t *dst, const uint8_t *top, int width);
void ff_webp_pred7_avx2 (uint8_t *dst, const uint8_t *top, int width);
void ff_webp_pred8_avx2 (uint8_t *dst, const uint8_t *top, int width);
void ff_webp_pred9_avx2 (uint8_t *dst, const uint8_t *top, int width);
void ff_webp_pred10_avx2(uint8_t *dst, const uint8_t *top, int width);
void ff_webp_pred11_avx2(uint8_t *dst, const uint8_t *top, int width);
void ff_webp_pred12_avx2(uint8_t *dst, const uint8_t *top, int width);
void ff_webp_pred13_avx2(uint8_t *dst, const uint8_t *top, int width);
void ff_webp_expand_pal8_avx2(uint8_t *dst, const uint32_t *palette, int width);
void ff_webp_unpack_pal4_rev_avx2(uint8_t *row, const uint32_t *palette,
                                  const uint8_t *pal_planar, int width);
void ff_webp_extract_green_avx2(uint8_t *dst, const uint8_t *src_argb, int width);
void ff_webp_alpha_filter_vert_avx2(uint8_t *dst, const uint8_t *top, int width);
void ff_webp_alpha_filter_horiz_avx2(uint8_t *dst, int width);
#endif

av_cold void ff_webpdsp_init_x86(WebPDSPContext *dsp)
{
#if ARCH_X86_64 && HAVE_AVX2_EXTERNAL
    int cpu_flags = av_get_cpu_flags();

    if (EXTERNAL_AVX2_FAST(cpu_flags)) {
        dsp->add_green            = ff_webp_add_green_avx2;
        dsp->color_transform_span = ff_webp_color_transform_span_avx2;
        dsp->predictor_span[ 0]   = ff_webp_pred0_avx2;
        dsp->predictor_span[ 1]   = ff_webp_pred1_avx2;
        dsp->predictor_span[ 2]   = ff_webp_pred2_avx2;
        dsp->predictor_span[ 3]   = ff_webp_pred3_avx2;
        dsp->predictor_span[ 4]   = ff_webp_pred4_avx2;
        dsp->predictor_span[ 5]   = ff_webp_pred5_avx2;
        dsp->predictor_span[ 6]   = ff_webp_pred6_avx2;
        dsp->predictor_span[ 7]   = ff_webp_pred7_avx2;
        dsp->predictor_span[ 8]   = ff_webp_pred8_avx2;
        dsp->predictor_span[ 9]   = ff_webp_pred9_avx2;
        dsp->predictor_span[10]   = ff_webp_pred10_avx2;
        dsp->predictor_span[11]   = ff_webp_pred11_avx2;
        dsp->predictor_span[12]   = ff_webp_pred12_avx2;
        dsp->predictor_span[13]   = ff_webp_pred13_avx2;
        dsp->expand_pal8          = ff_webp_expand_pal8_avx2;
        dsp->unpack_pal4_rev      = ff_webp_unpack_pal4_rev_avx2;
        dsp->extract_green        = ff_webp_extract_green_avx2;
        dsp->alpha_filter_vert    = ff_webp_alpha_filter_vert_avx2;
        dsp->alpha_filter_horiz   = ff_webp_alpha_filter_horiz_avx2;
    }
#endif
}
