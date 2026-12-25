/*
 * Apple ProRes encoder AArch64 DSP init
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

#include "config.h"
#include "libavutil/attributes.h"
#include "libavutil/cpu.h"
#include "libavutil/aarch64/cpu.h"
#include "libavcodec/proresencdsp.h"

void ff_prores_fdct_get2_neon(const uint16_t *src0, const uint16_t *src1,
                              ptrdiff_t linesize, int16_t *blk0, int16_t *blk1);
void ff_prores_transpose_scan_blocks_neon(int16_t *dst, const int16_t *src,
                                          const uint8_t *inv_scan,
                                          int blocks_per_slice);
int ff_prores_quant_est_acs_neon(const int16_t *scan_blocks,
                                 uint16_t *abs_levels,
                                 uint32_t *nz_masks,
                                 uint64_t *nz_rows_mask,
                                 const ProresQuantParam *qp,
                                 int blocks_per_slice);
uint64_t ff_prores_quant_enc_acs_neon(const int16_t *scan_blocks,
                                      int16_t *q_levels,
                                      uint32_t *nz_masks,
                                      const ProresQuantParam *qp,
                                      int blocks_per_slice);
void ff_prores_get_alpha_data_8_neon(uint16_t *dst, const uint16_t *src, int w);
void ff_prores_get_alpha_data_16_neon(uint16_t *dst, const uint16_t *src, int w);
void ff_prores_get_alpha_data_aw_neon(uint16_t *dst, const uint16_t *src, int w);
int ff_prores_alpha_scan_run_neon(const uint16_t *blocks, int idx,
                                  int num_coeffs, uint16_t prev);

av_cold void ff_proresencdsp_init_aarch64(ProresEncDSPContext *dsp)
{
    int cpu_flags = av_get_cpu_flags();

    if (have_neon(cpu_flags)) {
        dsp->fdct_get2             = ff_prores_fdct_get2_neon;
        dsp->transpose_scan_blocks = ff_prores_transpose_scan_blocks_neon;
        dsp->quant_est_acs         = ff_prores_quant_est_acs_neon;
        dsp->quant_enc_acs         = ff_prores_quant_enc_acs_neon;
        dsp->get_alpha_data_8      = ff_prores_get_alpha_data_8_neon;
        dsp->get_alpha_data_16     = ff_prores_get_alpha_data_16_neon;
        dsp->get_alpha_data_aw     = ff_prores_get_alpha_data_aw_neon;
        dsp->alpha_scan_run        = ff_prores_alpha_scan_run_neon;
    }
}
