/*
 * AArch64 NEON optimized functions for the CFHD encoder
 *
 * Copyright (c) 2026 Deckard Player contributors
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
#include "libavutil/aarch64/cpu.h"
#include "libavcodec/cfhdencdsp.h"

void ff_cfhdenc_horiz_filter_neon(const int16_t *input, int16_t *low, int16_t *high,
                                  ptrdiff_t in_stride, ptrdiff_t low_stride,
                                  ptrdiff_t high_stride,
                                  int width, int height);
void ff_cfhdenc_vert_filter_neon(const int16_t *input, int16_t *low, int16_t *high,
                                 ptrdiff_t in_stride, ptrdiff_t low_stride,
                                 ptrdiff_t high_stride,
                                 int width, int height);
void ff_cfhdenc_vert_filter_div4_neon(const int16_t *input, int16_t *low, int16_t *high,
                                      ptrdiff_t in_stride, ptrdiff_t low_stride,
                                      ptrdiff_t high_stride,
                                      int width, int height);
void ff_cfhdenc_quantize_band_neon(int16_t *input, int width, ptrdiff_t a_width,
                                   int height, unsigned quantization);
void ff_cfhdenc_nonzero_mask_neon(const int16_t *src, uint64_t *mask, int width);

av_cold void ff_cfhdencdsp_init_aarch64(CFHDEncDSPContext *c)
{
    int cpu_flags = av_get_cpu_flags();

    if (have_neon(cpu_flags)) {
        c->horiz_filter     = ff_cfhdenc_horiz_filter_neon;
        c->vert_filter      = ff_cfhdenc_vert_filter_neon;
        c->vert_filter_div4 = ff_cfhdenc_vert_filter_div4_neon;
        c->quantize_band    = ff_cfhdenc_quantize_band_neon;
        c->nonzero_mask     = ff_cfhdenc_nonzero_mask_neon;
    }
}
