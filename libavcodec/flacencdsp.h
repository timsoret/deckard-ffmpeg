/*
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

#ifndef AVCODEC_FLACENCDSP_H
#define AVCODEC_FLACENCDSP_H

#include <stdint.h>

typedef struct FLACEncDSPContext {
    void (*lpc16_encode)(int32_t *res, const int32_t *smp, int len, int order,
                         const int32_t coefs[32], int shift);
    void (*lpc32_encode)(int32_t *res, const int32_t *smp, int len, int order,
                         const int32_t coefs[32], int shift);
    void (*rice_sum_top)(uint64_t *sums, const int32_t *res, int n,
                         int pred_order, int pmax);
    uint64_t (*rice_count_exact)(const int32_t *res, int n, int k);
    void (*estimate_stereo_sums)(const int32_t *left_ch, const int32_t *right_ch,
                                 int n, uint64_t sum[4]);
    void (*decorrelate_stereo)(int32_t *left, int32_t *right, int n, int ch_mode);
    void (*encode_residual_fixed)(int32_t *res, const int32_t *smp, int n, int order);
    void (*pack_s32_to_s24le)(uint8_t *dst, const int32_t *src, int n);
} FLACEncDSPContext;

void ff_flacencdsp_init(FLACEncDSPContext *c);
void ff_flacencdsp_init_x86(FLACEncDSPContext *c);
void ff_flacencdsp_init_aarch64(FLACEncDSPContext *c);

#endif /* AVCODEC_FLACENCDSP_H */
