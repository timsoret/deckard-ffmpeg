/*
 * Copyright (c) 2021 Paul B Mahol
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

#include <stddef.h>
#include <stdint.h>

#include "config.h"
#include "libavutil/attributes.h"
#include "libavutil/cpu.h"
#include "libavutil/x86/cpu.h"
#include "libavcodec/cfhdencdsp.h"

#if ARCH_X86_64
void ff_cfhdenc_horiz_filter_sse2(const int16_t *input, int16_t *low, int16_t *high,
                                  ptrdiff_t in_stride, ptrdiff_t low_stride,
                                  ptrdiff_t high_stride,
                                  int width, int height);
void ff_cfhdenc_vert_filter_sse2(const int16_t *input, int16_t *low, int16_t *high,
                                 ptrdiff_t in_stride, ptrdiff_t low_stride,
                                 ptrdiff_t high_stride,
                                 int width, int height);
void ff_cfhdenc_vert_filter_div4_sse2(const int16_t *input, int16_t *low, int16_t *high,
                                      ptrdiff_t in_stride, ptrdiff_t low_stride,
                                      ptrdiff_t high_stride,
                                      int width, int height);
void ff_cfhdenc_quantize_band_ssse3(int16_t *input, int width, ptrdiff_t a_width,
                                    int height, unsigned quantization);
void ff_cfhdenc_nonzero_mask_sse2(const int16_t *src, uint64_t *mask, int width);

#if HAVE_AVX2_EXTERNAL
void ff_cfhdenc_horiz_filter_avx2(const int16_t *input, int16_t *low, int16_t *high,
                                  ptrdiff_t in_stride, ptrdiff_t low_stride,
                                  ptrdiff_t high_stride,
                                  int width, int height);
void ff_cfhdenc_vert_filter_avx2(const int16_t *input, int16_t *low, int16_t *high,
                                 ptrdiff_t in_stride, ptrdiff_t low_stride,
                                 ptrdiff_t high_stride,
                                 int width, int height);
void ff_cfhdenc_vert_filter_div4_avx2(const int16_t *input, int16_t *low, int16_t *high,
                                      ptrdiff_t in_stride, ptrdiff_t low_stride,
                                      ptrdiff_t high_stride,
                                      int width, int height);
void ff_cfhdenc_quantize_band_avx2(int16_t *input, int width, ptrdiff_t a_width,
                                   int height, unsigned quantization);
void ff_cfhdenc_nonzero_mask_avx2(const int16_t *src, uint64_t *mask, int width);
#endif /* HAVE_AVX2_EXTERNAL */

#if HAVE_AVX512_EXTERNAL
void ff_cfhdenc_horiz_filter_avx512(const int16_t *input, int16_t *low, int16_t *high,
                                    ptrdiff_t in_stride, ptrdiff_t low_stride,
                                    ptrdiff_t high_stride,
                                    int width, int height);
void ff_cfhdenc_vert_filter_avx512(const int16_t *input, int16_t *low, int16_t *high,
                                   ptrdiff_t in_stride, ptrdiff_t low_stride,
                                   ptrdiff_t high_stride,
                                   int width, int height);
void ff_cfhdenc_vert_filter_div4_avx512(const int16_t *input, int16_t *low, int16_t *high,
                                        ptrdiff_t in_stride, ptrdiff_t low_stride,
                                        ptrdiff_t high_stride,
                                        int width, int height);
void ff_cfhdenc_quantize_band_avx512(int16_t *input, int width, ptrdiff_t a_width,
                                     int height, unsigned quantization);
void ff_cfhdenc_nonzero_mask_avx512(const int16_t *src, uint64_t *mask, int width);
#endif /* HAVE_AVX512_EXTERNAL */
#endif /* ARCH_X86_64 */

av_cold void ff_cfhdencdsp_init_x86(CFHDEncDSPContext *c)
{
    int cpu_flags = av_get_cpu_flags();

#if ARCH_X86_64
    if (EXTERNAL_SSE2(cpu_flags)) {
        c->horiz_filter     = ff_cfhdenc_horiz_filter_sse2;
        c->vert_filter      = ff_cfhdenc_vert_filter_sse2;
        c->vert_filter_div4 = ff_cfhdenc_vert_filter_div4_sse2;
        c->nonzero_mask     = ff_cfhdenc_nonzero_mask_sse2;
    }
    if (EXTERNAL_SSSE3(cpu_flags)) {
        c->quantize_band    = ff_cfhdenc_quantize_band_ssse3;
    }
#if HAVE_AVX2_EXTERNAL
    if (EXTERNAL_AVX2_FAST(cpu_flags)) {
        c->horiz_filter     = ff_cfhdenc_horiz_filter_avx2;
        c->vert_filter      = ff_cfhdenc_vert_filter_avx2;
        c->vert_filter_div4 = ff_cfhdenc_vert_filter_div4_avx2;
        c->quantize_band    = ff_cfhdenc_quantize_band_avx2;
        c->nonzero_mask     = ff_cfhdenc_nonzero_mask_avx2;
    }
#endif
#if HAVE_AVX512_EXTERNAL
    if (EXTERNAL_AVX512(cpu_flags)) {
        c->horiz_filter     = ff_cfhdenc_horiz_filter_avx512;
        c->vert_filter      = ff_cfhdenc_vert_filter_avx512;
        c->vert_filter_div4 = ff_cfhdenc_vert_filter_div4_avx512;
        c->quantize_band    = ff_cfhdenc_quantize_band_avx512;
        c->nonzero_mask     = ff_cfhdenc_nonzero_mask_avx512;
    }
#endif
#endif /* ARCH_X86_64 */
}
