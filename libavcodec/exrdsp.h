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

#ifndef AVCODEC_EXRDSP_H
#define AVCODEC_EXRDSP_H

#include <stddef.h>
#include <stdint.h>

typedef struct ExrDSPContext {
    void (*reorder_pixels)(uint8_t *dst, const uint8_t *src, ptrdiff_t size);
    void (*predictor)(uint8_t *src, ptrdiff_t size);
    void (*b44_unpack_block)(uint8_t *dst, ptrdiff_t stride, const uint8_t src[14]);
    void (*wav_decode_14_p1)(uint16_t *r0, uint16_t *r1, int nx);
    void (*wav_decode_16_p1)(uint16_t *r0, uint16_t *r1, int nx);
    void (*pxr24_half)(uint8_t *dst, const uint8_t *hi, const uint8_t *lo, ptrdiff_t width);
    void (*dwa_idct_8x8)(float *block, const float coef[7]);
    void (*reorder_and_predict)(uint8_t *dst, const uint8_t *src, ptrdiff_t size);
    void (*float_to_half)(uint16_t *dst, const float *src, ptrdiff_t n);
    int64_t (*rle_compress)(uint8_t *out, int64_t out_size, const uint8_t *in, int64_t in_size);
    float dwa_idct_coefs[7];
} ExrDSPContext;

void ff_exrdsp_init(ExrDSPContext *c);
void ff_exrdsp_init_aarch64(ExrDSPContext *c);
void ff_exrdsp_init_riscv(ExrDSPContext *c);
void ff_exrdsp_init_x86(ExrDSPContext *c);

#endif /* AVCODEC_EXRDSP_H */
