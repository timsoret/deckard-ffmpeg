/*
 * Apple ProRes compatible decoder
 *
 * Copyright (c) 2010-2011 Maxim Poliakovski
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
#include "libavcodec/idctdsp.h"
#include "libavcodec/proresdsp.h"

void ff_prores_idct_put_10_sse2(uint16_t *dst, ptrdiff_t linesize,
                                int16_t *block, const int16_t *qmat);
void ff_prores_idct_put_10_avx (uint16_t *dst, ptrdiff_t linesize,
                                int16_t *block, const int16_t *qmat);
void ff_prores_idct_put2_10_avx2(uint16_t *dst0, uint16_t *dst1, ptrdiff_t linesize,
                                 int16_t *block, const int16_t *qmat);
void ff_prores_idct_put2h_10_avx2(uint16_t *dst, ptrdiff_t linesize,
                                  int16_t *blk0, int16_t *blk1, const int16_t *qmat);
void ff_prores_dc_splat2h_10_avx2(uint16_t *dst, ptrdiff_t linesize,
                                  int16_t *blk0, int16_t *blk1, const int16_t *qmat);
void ff_prores_idct_put_12_avx2(uint16_t *dst, ptrdiff_t linesize,
                                int16_t *block, const int16_t *qmat);
void ff_prores_idct_put2_12_avx2(uint16_t *dst0, uint16_t *dst1, ptrdiff_t linesize,
                                 int16_t *block, const int16_t *qmat);
void ff_prores_idct_put2h_12_avx2(uint16_t *dst, ptrdiff_t linesize,
                                  int16_t *blk0, int16_t *blk1, const int16_t *qmat);
void ff_prores_dc_splat2h_12_avx2(uint16_t *dst, ptrdiff_t linesize,
                                  int16_t *blk0, int16_t *blk1, const int16_t *qmat);
int  ff_prores_decode_dc_dual_avx2_bmi2(ProresDcDualState *st);
int  ff_prores_decode_ac_dual5_avx2_bmi2(ProresAcDualState *st);
int  ff_prores_decode_ac_dual4_avx2_bmi2(ProresAcDualState *st);
int  ff_prores_decode_ac_single5_avx2_bmi2(ProresAcSingleState *st);
int  ff_prores_decode_ac_single4_avx2_bmi2(ProresAcSingleState *st);

#if ARCH_X86_64 && HAVE_AVX2_EXTERNAL
void ff_prores_idct_put_bayer_avx2(uint16_t *dst, ptrdiff_t linesize,
                                   int32_t *block, const int16_t *qmat,
                                   const uint16_t *lin_curve);
void ff_prores_idct_put_bayer_pair_avx2(uint16_t *dst, ptrdiff_t linesize,
                                        int32_t *blk0, int32_t *blk1,
                                        const int16_t *qmat,
                                        const uint16_t *lin_curve);
void ff_prores_dc_splat_bayer_pair_avx2(uint16_t *dst, ptrdiff_t linesize,
                                        int32_t *blk0, int32_t *blk1,
                                        const int16_t *qmat,
                                        const uint16_t *lin_curve);
void ff_prores_raw_decode_ac_avx2_bmi2(ProresRawAcState *st);
#endif

av_cold void ff_proresdsp_init_x86(ProresDSPContext *dsp, int bits_per_raw_sample)
{
#if ARCH_X86_64
    int cpu_flags = av_get_cpu_flags();

    if (bits_per_raw_sample == 10) {
        if (EXTERNAL_SSE2(cpu_flags)) {
            dsp->idct_permutation_type = FF_IDCT_PERM_TRANSPOSE;
            dsp->idct_put = ff_prores_idct_put_10_sse2;
        }

        if (EXTERNAL_AVX(cpu_flags)) {
            dsp->idct_permutation_type = FF_IDCT_PERM_TRANSPOSE;
            dsp->idct_put = ff_prores_idct_put_10_avx;
        }
        if (EXTERNAL_AVX2(cpu_flags)) {
            dsp->idct_permutation_type = FF_IDCT_PERM_TRANSPOSE;
            dsp->idct_put2 = ff_prores_idct_put2_10_avx2;
            dsp->idct_put2h = ff_prores_idct_put2h_10_avx2;
            dsp->dc_splat2h = ff_prores_dc_splat2h_10_avx2;
        }
    } else if (bits_per_raw_sample == 12) {
        if (EXTERNAL_AVX2(cpu_flags)) {
            dsp->idct_permutation_type = FF_IDCT_PERM_TRANSPOSE;
            dsp->idct_put = ff_prores_idct_put_12_avx2;
            dsp->idct_put2 = ff_prores_idct_put2_12_avx2;
            dsp->idct_put2h = ff_prores_idct_put2h_12_avx2;
            dsp->dc_splat2h = ff_prores_dc_splat2h_12_avx2;
#if HAVE_AVX2_EXTERNAL
            dsp->idct_put_bayer = ff_prores_idct_put_bayer_avx2;
            dsp->idct_put_bayer_pair = ff_prores_idct_put_bayer_pair_avx2;
            dsp->dc_splat_bayer_pair = ff_prores_dc_splat_bayer_pair_avx2;
#endif
        }
    }

    if (EXTERNAL_AVX2_FAST(cpu_flags) && (cpu_flags & AV_CPU_FLAG_BMI2)) {
        dsp->decode_dc_dual    = ff_prores_decode_dc_dual_avx2_bmi2;
        dsp->decode_ac_dual5   = ff_prores_decode_ac_dual5_avx2_bmi2;
        dsp->decode_ac_dual4   = ff_prores_decode_ac_dual4_avx2_bmi2;
        dsp->decode_ac_single5 = ff_prores_decode_ac_single5_avx2_bmi2;
        dsp->decode_ac_single4 = ff_prores_decode_ac_single4_avx2_bmi2;
#if HAVE_AVX2_EXTERNAL
        dsp->decode_raw_ac      = ff_prores_raw_decode_ac_avx2_bmi2;
#endif
    }
#endif /* ARCH_X86_64 */
}
