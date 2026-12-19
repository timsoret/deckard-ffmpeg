/*
 * AArch64 NEON ALAC DSP initialization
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
#include "libavutil/aarch64/cpu.h"
#include "libavcodec/alacdsp.h"

void ff_alac_decorrelate_stereo_neon(int32_t *buffer[2], int nb_samples,
                                     int decorr_shift, int decorr_left_weight);
void ff_alac_append_extra_bits_mono_neon(int32_t *buffer[2],
                                         int32_t *extra_bits_buffer[2],
                                         int extra_bits, int channels, int nb_samples);
void ff_alac_append_extra_bits_stereo_neon(int32_t *buffer[2],
                                           int32_t *extra_bits_buffer[2],
                                           int extra_bits, int channels, int nb_samples);
void ff_alac_lpc_prediction_4_neon(int32_t *error_buffer, uint32_t *buffer_out,
                                   int nb_samples, int bps, int16_t *lpc_coefs,
                                   int lpc_quant);
void ff_alac_lpc_prediction_5_neon(int32_t *error_buffer, uint32_t *buffer_out,
                                   int nb_samples, int bps, int16_t *lpc_coefs,
                                   int lpc_quant);
void ff_alac_lpc_prediction_6_neon(int32_t *error_buffer, uint32_t *buffer_out,
                                   int nb_samples, int bps, int16_t *lpc_coefs,
                                   int lpc_quant);
void ff_alac_lpc_prediction_7_neon(int32_t *error_buffer, uint32_t *buffer_out,
                                   int nb_samples, int bps, int16_t *lpc_coefs,
                                   int lpc_quant);
void ff_alac_lpc_prediction_8_neon(int32_t *error_buffer, uint32_t *buffer_out,
                                   int nb_samples, int bps, int16_t *lpc_coefs,
                                   int lpc_quant);

av_cold void ff_alacdsp_init_aarch64(ALACDSPContext *c)
{
    int cpu_flags = av_get_cpu_flags();

    if (have_neon(cpu_flags)) {
        c->decorrelate_stereo   = ff_alac_decorrelate_stereo_neon;
        c->append_extra_bits[0] = ff_alac_append_extra_bits_mono_neon;
        c->append_extra_bits[1] = ff_alac_append_extra_bits_stereo_neon;
        c->lpc_prediction[0]    = ff_alac_lpc_prediction_4_neon;
        c->lpc_prediction[1]    = ff_alac_lpc_prediction_5_neon;
        c->lpc_prediction[2]    = ff_alac_lpc_prediction_6_neon;
        c->lpc_prediction[3]    = ff_alac_lpc_prediction_7_neon;
        c->lpc_prediction[4]    = ff_alac_lpc_prediction_8_neon;
    }
}
