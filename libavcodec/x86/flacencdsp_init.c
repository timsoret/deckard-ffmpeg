/*
 * Copyright (c) 2014 James Almer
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
#include "libavutil/x86/cpu.h"
#include "libavcodec/flacencdsp.h"

void ff_flac_enc_lpc_16_sse4(int32_t *res, const int32_t *smp, int len,
                             int order, const int32_t coefs[32], int shift);
void ff_flac_enc_lpc_16_avx2(int32_t *res, const int32_t *smp, int len,
                             int order, const int32_t coefs[32], int shift);
void ff_flac_enc_lpc_16_avx512(int32_t *res, const int32_t *smp, int len,
                               int order, const int32_t coefs[32], int shift);
void ff_flac_enc_lpc_32_avx2(int32_t *res, const int32_t *smp, int len,
                             int order, const int32_t coefs[32], int shift);
void ff_flac_enc_lpc_32_avx512(int32_t *res, const int32_t *smp, int len,
                               int order, const int32_t coefs[32], int shift);
void ff_flac_rice_sum_top_avx2(uint64_t *sums, const int32_t *res, int n,
                               int pred_order, int pmax);
uint64_t ff_flac_rice_count_exact_avx2(const int32_t *res, int n, int k);
void ff_flac_estimate_stereo_sums_avx2(const int32_t *left_ch,
                                       const int32_t *right_ch,
                                       int n, uint64_t sum[4]);
void ff_flac_decorrelate_stereo_avx2(int32_t *left, int32_t *right,
                                     int n, int ch_mode);
void ff_flac_encode_residual_fixed_avx2(int32_t *res, const int32_t *smp,
                                        int n, int order);
void ff_flac_pack_s32_to_s24le_avx2(uint8_t *dst, const int32_t *src, int n);

av_cold void ff_flacencdsp_init_x86(FLACEncDSPContext *c)
{
    int cpu_flags = av_get_cpu_flags();

#if ARCH_X86_64
    if (EXTERNAL_SSE4(cpu_flags)) {
        c->lpc16_encode = ff_flac_enc_lpc_16_sse4;
    }

    if (EXTERNAL_AVX2_FAST(cpu_flags)) {
        c->lpc16_encode          = ff_flac_enc_lpc_16_avx2;
        c->lpc32_encode          = ff_flac_enc_lpc_32_avx2;
        c->rice_sum_top          = ff_flac_rice_sum_top_avx2;
        c->rice_count_exact      = ff_flac_rice_count_exact_avx2;
        c->estimate_stereo_sums  = ff_flac_estimate_stereo_sums_avx2;
        c->decorrelate_stereo    = ff_flac_decorrelate_stereo_avx2;
        c->encode_residual_fixed = ff_flac_encode_residual_fixed_avx2;
        c->pack_s32_to_s24le     = ff_flac_pack_s32_to_s24le_avx2;
    }

    if (EXTERNAL_AVX512(cpu_flags)) {
        c->lpc16_encode = ff_flac_enc_lpc_16_avx512;
        c->lpc32_encode = ff_flac_enc_lpc_32_avx512;
    }
#endif
}
