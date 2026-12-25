/*
 * MLP codec common header file
 * Copyright (c) 2007-2008 Ian Caulfield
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

#ifndef AVCODEC_MLPDSP_H
#define AVCODEC_MLPDSP_H

#include <stdint.h>
#include "mlp.h"

void ff_mlp_rematrix_channel(int32_t *samples,
                             const int32_t *coeffs,
                             const uint8_t *bypassed_lsbs,
                             const int8_t *noise_buffer,
                             int index,
                             unsigned int dest_ch,
                             uint16_t blockpos,
                             unsigned int maxchan,
                             int matrix_noise_shift,
                             int access_unit_size_pow2,
                             int32_t mask);

int32_t ff_mlp_pack_output(int32_t lossless_check_data,
                           uint16_t blockpos,
                           int32_t (*sample_buffer)[MAX_CHANNELS],
                           void *data,
                           uint8_t *ch_assign,
                           int8_t *output_shift,
                           uint8_t max_matrix_channel,
                           int is32);

typedef struct MLPFilterChannelsParams {
    int32_t  fir_ce[MAX_FIR_ORDER][MAX_CHANNELS];
    int32_t  fir_co[MAX_FIR_ORDER][MAX_CHANNELS];
    int32_t  iir_ce[MAX_IIR_ORDER][MAX_CHANNELS];
    int32_t  iir_co[MAX_IIR_ORDER][MAX_CHANNELS];
    uint64_t shift_e[MAX_CHANNELS / 2];
    uint64_t shift_o[MAX_CHANNELS / 2];
    int32_t  mask[MAX_CHANNELS];
} MLPFilterChannelsParams;

typedef struct MLPHuffChParam {
    const uint8_t *vlc_tab;
    int32_t        sign_huff_offset;
    uint8_t        lsb_bits;
    uint8_t        rshift;
    uint8_t        qstep;
    uint8_t        pad;
} MLPHuffChParam;

typedef struct MLPDSPContext {
    void (*mlp_filter_channel)(int32_t *state, const int32_t *coeff,
                               int firorder, int iirorder,
                               unsigned int filter_shift, int32_t mask,
                               int blocksize, int32_t *sample_buffer);
    void (*mlp_filter_channels)(int32_t (*fir_buf)[MAX_CHANNELS],
                                int32_t (*iir_buf)[MAX_CHANNELS],
                                const MLPFilterChannelsParams *params,
                                int max_fir, int max_iir,
                                int blocksize,
                                int32_t (*sample_buffer)[MAX_CHANNELS]);
    int (*mlp_read_huff_channels)(const uint8_t *buf,
                                  int *bitpos_ptr,
                                  int safe_bit_limit,
                                  const MLPHuffChParam *ch_params,
                                  int nch,
                                  int blocksize,
                                  int32_t *dst_row);
    void (*mlp_rematrix_channel)(int32_t *samples,
                                 const int32_t *coeffs,
                                 const uint8_t *bypassed_lsbs,
                                 const int8_t *noise_buffer,
                                 int index,
                                 unsigned int dest_ch,
                                 uint16_t blockpos,
                                 unsigned int maxchan,
                                 int matrix_noise_shift,
                                 int access_unit_size_pow2,
                                 int32_t mask);
    int32_t (*(*mlp_select_pack_output)(uint8_t *ch_assign,
                                        int8_t *output_shift,
                                        uint8_t max_matrix_channel,
                                        int is32))(int32_t, uint16_t, int32_t (*)[], void *, uint8_t*, int8_t *, uint8_t, int);
} MLPDSPContext;

void ff_mlpdsp_init(MLPDSPContext *c);
void ff_mlpdsp_init_aarch64(MLPDSPContext *c);
void ff_mlpdsp_init_arm(MLPDSPContext *c);
void ff_mlpdsp_init_x86(MLPDSPContext *c);

#endif /* AVCODEC_MLPDSP_H */
