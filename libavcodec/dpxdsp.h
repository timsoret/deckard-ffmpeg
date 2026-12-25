/*
 * DPX (.dpx) image DSP functions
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

#ifndef AVCODEC_DPXDSP_H
#define AVCODEC_DPXDSP_H

#include <stdint.h>

typedef struct DPXDSPContext {
    void (*unpack_10bit_rgb_be)(uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
                                const uint8_t *src, int width, int packing);
    void (*unpack_10bit_rgb_le)(uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
                                const uint8_t *src, int width, int packing);

    void (*unpack_10bit_gray_be)(uint16_t *dst, const uint8_t *src, int width, int packing);
    void (*unpack_10bit_gray_le)(uint16_t *dst, const uint8_t *src, int width, int packing);

    void (*unpack_10bit_rgba_be)(uint16_t *const dst[4], const uint8_t *src,
                                 int width, int packing);
    void (*unpack_10bit_rgba_le)(uint16_t *const dst[4], const uint8_t *src,
                                 int width, int packing);

    void (*unpack_12bit_rgb_padded_be)(uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
                                       const uint8_t *src, int width, int packing);
    void (*unpack_12bit_rgb_padded_le)(uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
                                       const uint8_t *src, int width, int packing);

    void (*unpack_12bit_rgb_packed_be)(uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
                                       const uint8_t *src, int width);
    void (*unpack_12bit_rgb_packed_le)(uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
                                       const uint8_t *src, int width);

    void (*pack_gbrp10_be)(uint8_t *dst, const uint16_t *src_g,
                           const uint16_t *src_b, const uint16_t *src_r, int width);
    void (*pack_gbrp10_le)(uint8_t *dst, const uint16_t *src_g,
                           const uint16_t *src_b, const uint16_t *src_r, int width);

    void (*pack_rgb48_10bit_be)(uint8_t *dst, const uint8_t *src, int width);
    void (*pack_rgb48_10bit_le)(uint8_t *dst, const uint8_t *src, int width);

    void (*pack_gbrp12_be)(uint8_t *dst, const uint16_t *src_g,
                           const uint16_t *src_b, const uint16_t *src_r, int width);
    void (*pack_gbrp12_le)(uint8_t *dst, const uint16_t *src_g,
                           const uint16_t *src_b, const uint16_t *src_r, int width);
} DPXDSPContext;

void ff_dpxdsp_init(DPXDSPContext *c);
void ff_dpxdsp_init_aarch64(DPXDSPContext *c);
void ff_dpxdsp_init_x86(DPXDSPContext *c);

#endif /* AVCODEC_DPXDSP_H */
