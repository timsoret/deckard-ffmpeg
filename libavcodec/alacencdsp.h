/*
 * ALAC encoder DSP functions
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

#ifndef AVCODEC_ALACENCDSP_H
#define AVCODEC_ALACENCDSP_H

#include <stdint.h>

#define ALAC_ENC_CHMODE_LEFT_RIGHT 0
#define ALAC_ENC_CHMODE_LEFT_SIDE  1
#define ALAC_ENC_CHMODE_RIGHT_SIDE 2
#define ALAC_ENC_CHMODE_MID_SIDE   3

typedef struct ALACEncDSPContext {
    /* Adaptive LPC encoder prediction for orders 4..8 (index = order - 4).
     * Requires 1 <= lpc_quant <= 15, 1 <= bps <= 31. */
    void (*lpc_prediction[5])(const int32_t *samples, int32_t *residual,
                              int nb_samples, int bps,
                              const int32_t *lpc_coefs, int lpc_quant);
    void (*estimate_stereo_sums)(const int32_t *left_ch, const int32_t *right_ch,
                                 int n, uint64_t sum[4]);
    void (*stereo_decorrelate)(int32_t *left, int32_t *right, int n, int mode);
    void (*extract_s32_extra_bits)(int32_t *smp, int32_t *extra,
                                   const int32_t *src, int n);
} ALACEncDSPContext;

void ff_alacencdsp_init(ALACEncDSPContext *c);
void ff_alacencdsp_init_x86(ALACEncDSPContext *c);
void ff_alacencdsp_init_aarch64(ALACEncDSPContext *c);

#endif /* AVCODEC_ALACENCDSP_H */
