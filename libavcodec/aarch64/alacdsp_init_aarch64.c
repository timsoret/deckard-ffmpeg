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
        /* Apple Silicon Clang auto-vectorizes decorrelate/append_extra_bits
         * and beats branchless SIMD on low-order LPC (4-6); enable the
         * verified winning high-order NEON adaptive LPC kernels (7-8). */
        c->lpc_prediction[3] = ff_alac_lpc_prediction_7_neon;
        c->lpc_prediction[4] = ff_alac_lpc_prediction_8_neon;
    }
}
