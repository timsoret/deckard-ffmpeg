/*
 * AArch64 NEON initialization for DPX DSP functions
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

#include "libavutil/attributes.h"
#include "libavutil/cpu.h"
#include "libavutil/aarch64/cpu.h"
#include "libavcodec/dpxdsp.h"

void ff_dpx_unpack_10bit_rgb_be_neon(uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
                                     const uint8_t *src, int width, int packing);
void ff_dpx_unpack_10bit_rgb_le_neon(uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
                                     const uint8_t *src, int width, int packing);
void ff_dpx_unpack_10bit_gray_be_neon(uint16_t *dst, const uint8_t *src, int width, int packing);
void ff_dpx_unpack_10bit_gray_le_neon(uint16_t *dst, const uint8_t *src, int width, int packing);
void ff_dpx_unpack_10bit_rgba_be_neon(uint16_t *const dst[4], const uint8_t *src,
                                      int width, int packing);
void ff_dpx_unpack_10bit_rgba_le_neon(uint16_t *const dst[4], const uint8_t *src,
                                      int width, int packing);
void ff_dpx_unpack_12bit_rgb_padded_be_neon(uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
                                            const uint8_t *src, int width, int packing);
void ff_dpx_unpack_12bit_rgb_padded_le_neon(uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
                                            const uint8_t *src, int width, int packing);
void ff_dpx_unpack_12bit_rgb_packed_be_neon(uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
                                            const uint8_t *src, int width);
void ff_dpx_unpack_12bit_rgb_packed_le_neon(uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
                                            const uint8_t *src, int width);
void ff_dpx_pack_gbrp10_be_neon(uint8_t *dst, const uint16_t *src_g,
                                const uint16_t *src_b, const uint16_t *src_r, int width);
void ff_dpx_pack_gbrp10_le_neon(uint8_t *dst, const uint16_t *src_g,
                                const uint16_t *src_b, const uint16_t *src_r, int width);
void ff_dpx_pack_rgb48_10bit_be_neon(uint8_t *dst, const uint8_t *src, int width);
void ff_dpx_pack_rgb48_10bit_le_neon(uint8_t *dst, const uint8_t *src, int width);
void ff_dpx_pack_gbrp12_be_neon(uint8_t *dst, const uint16_t *src_g,
                                const uint16_t *src_b, const uint16_t *src_r, int width);
void ff_dpx_pack_gbrp12_le_neon(uint8_t *dst, const uint16_t *src_g,
                                const uint16_t *src_b, const uint16_t *src_r, int width);

av_cold void ff_dpxdsp_init_aarch64(DPXDSPContext *c)
{
    int cpu_flags = av_get_cpu_flags();

    if (have_neon(cpu_flags)) {
        c->unpack_10bit_rgb_be        = ff_dpx_unpack_10bit_rgb_be_neon;
        c->unpack_10bit_rgb_le        = ff_dpx_unpack_10bit_rgb_le_neon;
        c->unpack_10bit_gray_be       = ff_dpx_unpack_10bit_gray_be_neon;
        c->unpack_10bit_gray_le       = ff_dpx_unpack_10bit_gray_le_neon;
        c->unpack_10bit_rgba_be       = ff_dpx_unpack_10bit_rgba_be_neon;
        c->unpack_10bit_rgba_le       = ff_dpx_unpack_10bit_rgba_le_neon;
        c->unpack_12bit_rgb_padded_be = ff_dpx_unpack_12bit_rgb_padded_be_neon;
        c->unpack_12bit_rgb_padded_le = ff_dpx_unpack_12bit_rgb_padded_le_neon;
        c->unpack_12bit_rgb_packed_be = ff_dpx_unpack_12bit_rgb_packed_be_neon;
        c->unpack_12bit_rgb_packed_le = ff_dpx_unpack_12bit_rgb_packed_le_neon;
        c->pack_gbrp10_be             = ff_dpx_pack_gbrp10_be_neon;
        c->pack_gbrp10_le             = ff_dpx_pack_gbrp10_le_neon;
        c->pack_rgb48_10bit_be        = ff_dpx_pack_rgb48_10bit_be_neon;
        c->pack_rgb48_10bit_le        = ff_dpx_pack_rgb48_10bit_le_neon;
        c->pack_gbrp12_be             = ff_dpx_pack_gbrp12_be_neon;
        c->pack_gbrp12_le             = ff_dpx_pack_gbrp12_le_neon;
    }
}
