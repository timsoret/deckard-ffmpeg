/*
 * AArch64 NEON VC3/DNxHD encoder DSP init
 *
 * Copyright (c) 2026 Deckard FFmpeg contributors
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

#include "libavutil/attributes.h"
#include "libavutil/aarch64/cpu.h"
#include "libavcodec/dnxhdenc.h"

void ff_get_pixels_8x4_sym_neon(int16_t *restrict block, const uint8_t *pixels,
                                ptrdiff_t line_size);
uint64_t ff_dnxhd_quantize_10bit_444_zz_neon(int16_t *dst_zz,
                                             const int16_t *src_dct,
                                             const uint16_t *qmat16,
                                             int bias, int max_qcoeff,
                                             int *overflow);
uint64_t ff_dnxhd_quantize_10bit_zz_neon(int16_t *dst_zz,
                                         const int16_t *src_dct,
                                         const uint16_t *qmat16);
uint64_t ff_dnxhd_quantize_8bit_zz_neon(int16_t *dst_zz,
                                        const int16_t *src_dct,
                                        const int *qmat, int bias);
int ff_dnxhd_quantize_10bit_444_perm_neon(int16_t *block,
                                          const uint16_t *qmat16,
                                          int bias, int max_qcoeff,
                                          int *overflow, int perm_type);
int ff_dnxhd_quantize_10bit_perm_neon(int16_t *block,
                                      const uint16_t *qmat16,
                                      int perm_type);
int ff_dnxhd_mb_var_10_neon(const uint16_t *pix, ptrdiff_t linesize);
int ff_dnxhd_ssd_block_neon(const int16_t *qblock, const int16_t *block);

av_cold void ff_dnxhdenc_init_aarch64(DNXHDEncContext *ctx)
{
    int cpu_flags = av_get_cpu_flags();

    if (have_neon(cpu_flags)) {
        if (ctx->bit_depth == 8)
            ctx->get_pixels_8x4_sym = ff_get_pixels_8x4_sym_neon;
        ctx->quantize_10bit_444_zz   = ff_dnxhd_quantize_10bit_444_zz_neon;
        ctx->quantize_10bit_zz       = ff_dnxhd_quantize_10bit_zz_neon;
        ctx->quantize_8bit_zz        = ff_dnxhd_quantize_8bit_zz_neon;
        ctx->quantize_10bit_444_perm = ff_dnxhd_quantize_10bit_444_perm_neon;
        ctx->quantize_10bit_perm     = ff_dnxhd_quantize_10bit_perm_neon;
        ctx->mb_var_10               = ff_dnxhd_mb_var_10_neon;
        ctx->ssd_block               = ff_dnxhd_ssd_block_neon;
    }
}
