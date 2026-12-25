/*
 * AArch64 NEON MLP / TrueHD DSP initialization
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

#include <stdint.h>

#include "config.h"
#include "libavutil/attributes.h"
#include "libavutil/aarch64/cpu.h"
#include "libavcodec/mlpdsp.h"
#include "libavcodec/mlp.h"

void ff_mlp_filter_channels_neon(int32_t (*fir_buf)[MAX_CHANNELS],
                                 int32_t (*iir_buf)[MAX_CHANNELS],
                                 const MLPFilterChannelsParams *params,
                                 int max_fir, int max_iir,
                                 int blocksize,
                                 int32_t (*sample_buffer)[MAX_CHANNELS]);

void ff_mlp_filter_channel_aarch64(int32_t *state, const int32_t *coeff,
                                   int firorder, int iirorder,
                                   unsigned int filter_shift, int32_t mask,
                                   int blocksize, int32_t *sample_buffer);

int ff_mlp_read_huff_channels_aarch64(const uint8_t *buf,
                                      int *bitpos_ptr,
                                      int safe_bit_limit,
                                      const MLPHuffChParam *ch_params,
                                      int nch,
                                      int blocksize,
                                      int32_t *dst_row);

void ff_mlp_rematrix_channel_neon(int32_t *samples,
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

#define PACK_OUTPUT_FUNC(ch, fmt) \
int32_t ff_mlp_pack_output_##ch##ch_##fmt##_neon(int32_t lossless_check_data, \
                                                 uint16_t blockpos, \
                                                 int32_t (*sample_buffer)[MAX_CHANNELS], \
                                                 void *data, \
                                                 uint8_t *ch_assign, \
                                                 int8_t *output_shift, \
                                                 uint8_t max_matrix_channel, \
                                                 int is32);

PACK_OUTPUT_FUNC(8, s32)
PACK_OUTPUT_FUNC(6, s32)
PACK_OUTPUT_FUNC(2, s32)
PACK_OUTPUT_FUNC(8, s16)
PACK_OUTPUT_FUNC(6, s16)
PACK_OUTPUT_FUNC(2, s16)

typedef int32_t (*mlp_pack_output_fn)(int32_t, uint16_t, int32_t (*)[], void *,
                                      uint8_t *, int8_t *, uint8_t, int);

static mlp_pack_output_fn mlp_select_pack_output_neon(uint8_t *ch_assign,
                                                      int8_t *output_shift,
                                                      uint8_t max_matrix_channel,
                                                      int is32)
{
    for (unsigned int i = 0; i <= max_matrix_channel; i++) {
        if (ch_assign[i] >= MAX_CHANNELS || output_shift[ch_assign[i]] < 0 ||
            output_shift[ch_assign[i]] > 15)
            return (mlp_pack_output_fn)ff_mlp_pack_output;
    }

    switch (max_matrix_channel) {
    case 7:
        return (mlp_pack_output_fn)(is32 ? ff_mlp_pack_output_8ch_s32_neon
                                         : ff_mlp_pack_output_8ch_s16_neon);
    case 5:
        return (mlp_pack_output_fn)(is32 ? ff_mlp_pack_output_6ch_s32_neon
                                         : ff_mlp_pack_output_6ch_s16_neon);
    case 1:
        return (mlp_pack_output_fn)(is32 ? ff_mlp_pack_output_2ch_s32_neon
                                         : ff_mlp_pack_output_2ch_s16_neon);
    default:
        return (mlp_pack_output_fn)ff_mlp_pack_output;
    }
}

av_cold void ff_mlpdsp_init_aarch64(MLPDSPContext *c)
{
    int cpu_flags = av_get_cpu_flags();

    if (have_neon(cpu_flags)) {
        c->mlp_filter_channel     = ff_mlp_filter_channel_aarch64;
        c->mlp_filter_channels    = ff_mlp_filter_channels_neon;
        c->mlp_read_huff_channels = ff_mlp_read_huff_channels_aarch64;
        c->mlp_rematrix_channel   = ff_mlp_rematrix_channel_neon;
        c->mlp_select_pack_output = mlp_select_pack_output_neon;
    }
}
