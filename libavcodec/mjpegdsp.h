/*
 * MJPEG / Lossless JPEG DSP functions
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

#ifndef AVCODEC_MJPEGDSP_H
#define AVCODEC_MJPEGDSP_H

#include <stdint.h>

typedef struct MJpegDSPContext {
    int (*escape_ff)(uint8_t *buf, int size);

    void (*add_pred2_u16)(uint16_t *dst, const uint16_t *top,
                          const int16_t *diff, int width, uint16_t mask);

    void (*rct_to_bgr24)(uint8_t *dst, const uint16_t (*src)[4], int width);
    void (*rct_to_abgr)(uint8_t *dst, const uint16_t (*src)[4], int width);

    void (*ljpeg_pred_bgr24)(uint16_t *diff_idx, uint16_t (*cur)[4],
                             const uint16_t (*prev)[4], const uint8_t *src,
                             int width, int pred);
    void (*ljpeg_pred_bgra)(uint16_t *diff_idx, uint16_t (*cur)[4],
                            const uint16_t (*prev)[4], const uint8_t *src,
                            int width, int pred);
    void (*ljpeg_pred_bgr0)(uint16_t *diff_idx, uint16_t (*cur)[4],
                            const uint16_t (*prev)[4], const uint8_t *src,
                            int width, int pred);
    void (*ljpeg_pred_yuv)(uint16_t *diff_idx, const uint8_t *cur,
                           const uint8_t *prev, int width, int pred);

    uint64_t (*zigzag_nz_mask)(int16_t zz[64], const int16_t block[64],
                               const uint8_t perm[64], int last_index);
} MJpegDSPContext;

void ff_mjpegdsp_init(MJpegDSPContext *c);
void ff_mjpegdsp_init_aarch64(MJpegDSPContext *c);
void ff_mjpegdsp_init_x86(MJpegDSPContext *c);

#endif /* AVCODEC_MJPEGDSP_H */
