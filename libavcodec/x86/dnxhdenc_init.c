/*
 * VC3/DNxHD SIMD functions
 * Copyright (c) 2007 Baptiste Coudurier <baptiste dot coudurier at smartjog dot com>
 * Copyright (c) 2026 Deckard FFmpeg contributors
 *
 * VC-3 encoder funded by the British Broadcasting Corporation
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
#include "libavutil/x86/cpu.h"
#include "libavcodec/dnxhdenc.h"

void ff_get_pixels_8x4_sym_sse2(int16_t *restrict block, const uint8_t *pixels,
                                ptrdiff_t line_size);

#if ARCH_X86_64
uint64_t ff_dnxhd_quantize_10bit_444_zz_avx2(int16_t *dst_zz,
                                             const int16_t *src_dct,
                                             const uint16_t *qmat16,
                                             int bias, int max_qcoeff,
                                             int *overflow);
uint64_t ff_dnxhd_quantize_10bit_zz_avx2(int16_t *dst_zz,
                                         const int16_t *src_dct,
                                         const uint16_t *qmat16);
uint64_t ff_dnxhd_quantize_8bit_zz_avx2(int16_t *dst_zz,
                                        const int16_t *src_dct,
                                        const int *qmat, int bias);
int ff_dnxhd_quantize_10bit_444_perm_avx2(int16_t *block,
                                          const uint16_t *qmat16,
                                          int bias, int max_qcoeff,
                                          int *overflow, int perm_type);
int ff_dnxhd_quantize_10bit_perm_avx2(int16_t *block,
                                      const uint16_t *qmat16,
                                      int perm_type);
int ff_dnxhd_mb_var_10_avx2(const uint16_t *pix, ptrdiff_t linesize);
int ff_dnxhd_ssd_block_avx2(const int16_t *qblock, const int16_t *block);

#if HAVE_AVX512_EXTERNAL
uint64_t ff_dnxhd_quantize_10bit_444_zz_avx512(int16_t *dst_zz,
                                               const int16_t *src_dct,
                                               const uint16_t *qmat16,
                                               int bias, int max_qcoeff,
                                               int *overflow);
uint64_t ff_dnxhd_quantize_10bit_zz_avx512(int16_t *dst_zz,
                                           const int16_t *src_dct,
                                           const uint16_t *qmat16);
uint64_t ff_dnxhd_quantize_8bit_zz_avx512(int16_t *dst_zz,
                                          const int16_t *src_dct,
                                          const int *qmat, int bias);
#endif
#endif

av_cold void ff_dnxhdenc_init_x86(DNXHDEncContext *ctx)
{
    int cpu_flags = av_get_cpu_flags();

    if (EXTERNAL_SSE2(cpu_flags)) {
        if (ctx->bit_depth == 8)
            ctx->get_pixels_8x4_sym = ff_get_pixels_8x4_sym_sse2;
    }

#if ARCH_X86_64
    if (EXTERNAL_AVX2_FAST(cpu_flags)) {
        ctx->quantize_10bit_444_zz   = ff_dnxhd_quantize_10bit_444_zz_avx2;
        ctx->quantize_10bit_zz       = ff_dnxhd_quantize_10bit_zz_avx2;
        ctx->quantize_8bit_zz        = ff_dnxhd_quantize_8bit_zz_avx2;
        ctx->quantize_10bit_444_perm = ff_dnxhd_quantize_10bit_444_perm_avx2;
        ctx->quantize_10bit_perm     = ff_dnxhd_quantize_10bit_perm_avx2;
        ctx->mb_var_10               = ff_dnxhd_mb_var_10_avx2;
        ctx->ssd_block               = ff_dnxhd_ssd_block_avx2;
    }
#if HAVE_AVX512_EXTERNAL
    if (EXTERNAL_AVX512(cpu_flags)) {
        ctx->quantize_10bit_444_zz = ff_dnxhd_quantize_10bit_444_zz_avx512;
        ctx->quantize_10bit_zz     = ff_dnxhd_quantize_10bit_zz_avx512;
        ctx->quantize_8bit_zz      = ff_dnxhd_quantize_8bit_zz_avx512;
    }
#endif
#endif
}
