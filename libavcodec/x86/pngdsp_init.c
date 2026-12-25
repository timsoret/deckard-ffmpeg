/*
 * x86 PNG optimizations.
 * Copyright (c) 2008 Loren Merrit <lorenm@u.washington.edu>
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

#include <stdint.h>
#include "libavutil/attributes.h"
#include "libavutil/x86/cpu.h"
#include "libavcodec/pngdsp.h"

void ff_png_add_paeth_prediction_ssse3(uint8_t *dst, const uint8_t *src,
                                       const uint8_t *top, int w, int bpp);
void ff_add_bytes_l2_sse2(uint8_t *dst, const uint8_t *src1,
                          const uint8_t *src2, int w);

#if ARCH_X86_64 && HAVE_AVX2_EXTERNAL
void ff_add_bytes_l2_avx2(uint8_t *dst, const uint8_t *src1,
                          const uint8_t *src2, int w);
void ff_png_add_paeth_prediction_avx2(uint8_t *dst, const uint8_t *src,
                                      const uint8_t *top, int w, int bpp);
void ff_png_add_sub_prediction_avx2(uint8_t *dst, const uint8_t *src,
                                    int w, int bpp);
void ff_png_add_avg_prediction_avx2(uint8_t *dst, const uint8_t *src,
                                    const uint8_t *top, int w, int bpp);
void ff_png_sub_avg_prediction_avx2(uint8_t *dst, const uint8_t *src,
                                    const uint8_t *top, int w, int bpp);
void ff_png_sub_paeth_prediction_avx2(uint8_t *dst, const uint8_t *src,
                                      const uint8_t *top, int w, int bpp);
int  ff_png_filter_cost_avx2(const uint8_t *buf, int len);
void ff_png_eval_mixed_costs_avx2(const uint8_t *src, const uint8_t *top,
                                  int w, int bpp, int costs[5]);
#endif
#if ARCH_X86_64 && HAVE_AVX512_EXTERNAL
void ff_png_sub_avg_prediction_avx512(uint8_t *dst, const uint8_t *src,
                                      const uint8_t *top, int w, int bpp);
void ff_png_sub_paeth_prediction_avx512(uint8_t *dst, const uint8_t *src,
                                        const uint8_t *top, int w, int bpp);
int  ff_png_filter_cost_avx512(const uint8_t *buf, int len);
void ff_png_eval_mixed_costs_avx512(const uint8_t *src, const uint8_t *top,
                                    int w, int bpp, int costs[5]);
#endif

av_cold void ff_pngdsp_init_x86(PNGDSPContext *dsp)
{
    int cpu_flags = av_get_cpu_flags();

    if (EXTERNAL_SSE2(cpu_flags))
        dsp->add_bytes_l2         = ff_add_bytes_l2_sse2;
    if (EXTERNAL_SSSE3(cpu_flags))
        dsp->add_paeth_prediction = ff_png_add_paeth_prediction_ssse3;
#if ARCH_X86_64 && HAVE_AVX2_EXTERNAL
    if (EXTERNAL_AVX2_FAST(cpu_flags)) {
        dsp->add_bytes_l2         = ff_add_bytes_l2_avx2;
        dsp->add_paeth_prediction = ff_png_add_paeth_prediction_avx2;
        dsp->add_sub_prediction   = ff_png_add_sub_prediction_avx2;
        dsp->add_avg_prediction   = ff_png_add_avg_prediction_avx2;
        dsp->sub_avg_prediction   = ff_png_sub_avg_prediction_avx2;
        dsp->sub_paeth_prediction = ff_png_sub_paeth_prediction_avx2;
        dsp->filter_cost          = ff_png_filter_cost_avx2;
        dsp->eval_mixed_costs     = ff_png_eval_mixed_costs_avx2;
    }
#endif
#if ARCH_X86_64 && HAVE_AVX512_EXTERNAL
    if (EXTERNAL_AVX512(cpu_flags)) {
        dsp->sub_avg_prediction   = ff_png_sub_avg_prediction_avx512;
        dsp->sub_paeth_prediction = ff_png_sub_paeth_prediction_avx512;
        dsp->filter_cost          = ff_png_filter_cost_avx512;
        dsp->eval_mixed_costs     = ff_png_eval_mixed_costs_avx512;
    }
#endif
}
