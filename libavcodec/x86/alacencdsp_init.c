/*
 * x86 SIMD ALAC encoder DSP initialization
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
#include "libavcodec/alacencdsp.h"

void ff_alac_enc_lpc_prediction_4_avx2(const int32_t *samples, int32_t *residual,
                                       int nb_samples, int bps,
                                       const int32_t *lpc_coefs, int lpc_quant);
void ff_alac_enc_lpc_prediction_5_avx2(const int32_t *samples, int32_t *residual,
                                       int nb_samples, int bps,
                                       const int32_t *lpc_coefs, int lpc_quant);
void ff_alac_enc_lpc_prediction_6_avx2(const int32_t *samples, int32_t *residual,
                                       int nb_samples, int bps,
                                       const int32_t *lpc_coefs, int lpc_quant);
void ff_alac_enc_lpc_prediction_7_avx2(const int32_t *samples, int32_t *residual,
                                       int nb_samples, int bps,
                                       const int32_t *lpc_coefs, int lpc_quant);
void ff_alac_enc_lpc_prediction_8_avx2(const int32_t *samples, int32_t *residual,
                                       int nb_samples, int bps,
                                       const int32_t *lpc_coefs, int lpc_quant);
void ff_alac_enc_estimate_stereo_sums_avx2(const int32_t *left_ch,
                                           const int32_t *right_ch,
                                           int n, uint64_t sum[4]);
void ff_alac_enc_stereo_decorrelate_avx2(int32_t *left, int32_t *right,
                                         int n, int mode);
void ff_alac_enc_extract_s32_extra_bits_avx2(int32_t *smp, int32_t *extra,
                                             const int32_t *src, int n);

av_cold void ff_alacencdsp_init_x86(ALACEncDSPContext *c)
{
    int cpu_flags = av_get_cpu_flags();

#if ARCH_X86_64
    if (EXTERNAL_AVX2_FAST(cpu_flags)) {
        c->lpc_prediction[0]      = ff_alac_enc_lpc_prediction_4_avx2;
        c->lpc_prediction[1]      = ff_alac_enc_lpc_prediction_5_avx2;
        c->lpc_prediction[2]      = ff_alac_enc_lpc_prediction_6_avx2;
        c->lpc_prediction[3]      = ff_alac_enc_lpc_prediction_7_avx2;
        c->lpc_prediction[4]      = ff_alac_enc_lpc_prediction_8_avx2;
        c->estimate_stereo_sums   = ff_alac_enc_estimate_stereo_sums_avx2;
        c->stereo_decorrelate     = ff_alac_enc_stereo_decorrelate_avx2;
        c->extract_s32_extra_bits = ff_alac_enc_extract_s32_extra_bits_avx2;
    }
#endif
}
