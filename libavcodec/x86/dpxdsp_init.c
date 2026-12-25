/*
 * x86 SIMD initialization for DPX DSP functions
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
#include "libavutil/cpu.h"
#include "libavutil/x86/cpu.h"
#include "libavcodec/dpxdsp.h"

#if ARCH_X86_64 && HAVE_AVX2_EXTERNAL
void ff_dpx_unpack_10bit_rgb_be_avx2(uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
                                     const uint8_t *src, int width, int packing);
void ff_dpx_unpack_10bit_rgb_le_avx2(uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
                                     const uint8_t *src, int width, int packing);
void ff_dpx_unpack_10bit_gray_be_avx2(uint16_t *dst, const uint8_t *src, int width, int packing);
void ff_dpx_unpack_10bit_gray_le_avx2(uint16_t *dst, const uint8_t *src, int width, int packing);
void ff_dpx_unpack_10bit_rgba_be_avx2(uint16_t *const dst[4], const uint8_t *src,
                                      int width, int packing);
void ff_dpx_unpack_10bit_rgba_le_avx2(uint16_t *const dst[4], const uint8_t *src,
                                      int width, int packing);
void ff_dpx_unpack_12bit_rgb_padded_be_avx2(uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
                                            const uint8_t *src, int width, int packing);
void ff_dpx_unpack_12bit_rgb_padded_le_avx2(uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
                                            const uint8_t *src, int width, int packing);
void ff_dpx_unpack_12bit_rgb_packed_be_avx2(uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
                                            const uint8_t *src, int width);
void ff_dpx_unpack_12bit_rgb_packed_le_avx2(uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
                                            const uint8_t *src, int width);
void ff_dpx_pack_gbrp10_be_avx2(uint8_t *dst, const uint16_t *src_g,
                                const uint16_t *src_b, const uint16_t *src_r, int width);
void ff_dpx_pack_gbrp10_le_avx2(uint8_t *dst, const uint16_t *src_g,
                                const uint16_t *src_b, const uint16_t *src_r, int width);
void ff_dpx_pack_rgb48_10bit_be_avx2(uint8_t *dst, const uint8_t *src, int width);
void ff_dpx_pack_rgb48_10bit_le_avx2(uint8_t *dst, const uint8_t *src, int width);
void ff_dpx_pack_gbrp12_be_avx2(uint8_t *dst, const uint16_t *src_g,
                                const uint16_t *src_b, const uint16_t *src_r, int width);
void ff_dpx_pack_gbrp12_le_avx2(uint8_t *dst, const uint16_t *src_g,
                                const uint16_t *src_b, const uint16_t *src_r, int width);
#endif

#if ARCH_X86_64 && HAVE_AVX512_EXTERNAL
void ff_dpx_unpack_10bit_rgb_be_avx512(uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
                                       const uint8_t *src, int width, int packing);
void ff_dpx_unpack_10bit_rgb_le_avx512(uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
                                       const uint8_t *src, int width, int packing);
void ff_dpx_unpack_10bit_gray_be_avx512(uint16_t *dst, const uint8_t *src, int width, int packing);
void ff_dpx_unpack_10bit_gray_le_avx512(uint16_t *dst, const uint8_t *src, int width, int packing);
void ff_dpx_unpack_10bit_rgba_be_avx512(uint16_t *const dst[4], const uint8_t *src,
                                        int width, int packing);
void ff_dpx_unpack_10bit_rgba_le_avx512(uint16_t *const dst[4], const uint8_t *src,
                                        int width, int packing);
void ff_dpx_unpack_12bit_rgb_padded_be_avx512(uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
                                              const uint8_t *src, int width, int packing);
void ff_dpx_unpack_12bit_rgb_padded_le_avx512(uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
                                              const uint8_t *src, int width, int packing);
void ff_dpx_unpack_12bit_rgb_packed_be_avx512(uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
                                              const uint8_t *src, int width);
void ff_dpx_unpack_12bit_rgb_packed_le_avx512(uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
                                              const uint8_t *src, int width);
void ff_dpx_pack_gbrp10_be_avx512(uint8_t *dst, const uint16_t *src_g,
                                  const uint16_t *src_b, const uint16_t *src_r, int width);
void ff_dpx_pack_gbrp10_le_avx512(uint8_t *dst, const uint16_t *src_g,
                                  const uint16_t *src_b, const uint16_t *src_r, int width);
void ff_dpx_pack_rgb48_10bit_be_avx512(uint8_t *dst, const uint8_t *src, int width);
void ff_dpx_pack_rgb48_10bit_le_avx512(uint8_t *dst, const uint8_t *src, int width);
void ff_dpx_pack_gbrp12_be_avx512(uint8_t *dst, const uint16_t *src_g,
                                  const uint16_t *src_b, const uint16_t *src_r, int width);
void ff_dpx_pack_gbrp12_le_avx512(uint8_t *dst, const uint16_t *src_g,
                                  const uint16_t *src_b, const uint16_t *src_r, int width);
#endif

av_cold void ff_dpxdsp_init_x86(DPXDSPContext *c)
{
    int cpu_flags = av_get_cpu_flags();

#if ARCH_X86_64 && HAVE_AVX2_EXTERNAL
    if (EXTERNAL_AVX2_FAST(cpu_flags)) {
        c->unpack_10bit_rgb_be        = ff_dpx_unpack_10bit_rgb_be_avx2;
        c->unpack_10bit_rgb_le        = ff_dpx_unpack_10bit_rgb_le_avx2;
        c->unpack_10bit_gray_be       = ff_dpx_unpack_10bit_gray_be_avx2;
        c->unpack_10bit_gray_le       = ff_dpx_unpack_10bit_gray_le_avx2;
        c->unpack_10bit_rgba_be       = ff_dpx_unpack_10bit_rgba_be_avx2;
        c->unpack_10bit_rgba_le       = ff_dpx_unpack_10bit_rgba_le_avx2;
        c->unpack_12bit_rgb_padded_be = ff_dpx_unpack_12bit_rgb_padded_be_avx2;
        c->unpack_12bit_rgb_padded_le = ff_dpx_unpack_12bit_rgb_padded_le_avx2;
        c->unpack_12bit_rgb_packed_be = ff_dpx_unpack_12bit_rgb_packed_be_avx2;
        c->unpack_12bit_rgb_packed_le = ff_dpx_unpack_12bit_rgb_packed_le_avx2;
        c->pack_gbrp10_be             = ff_dpx_pack_gbrp10_be_avx2;
        c->pack_gbrp10_le             = ff_dpx_pack_gbrp10_le_avx2;
        c->pack_rgb48_10bit_be        = ff_dpx_pack_rgb48_10bit_be_avx2;
        c->pack_rgb48_10bit_le        = ff_dpx_pack_rgb48_10bit_le_avx2;
        c->pack_gbrp12_be             = ff_dpx_pack_gbrp12_be_avx2;
        c->pack_gbrp12_le             = ff_dpx_pack_gbrp12_le_avx2;
    }
#endif

#if ARCH_X86_64 && HAVE_AVX512_EXTERNAL
    if (EXTERNAL_AVX512(cpu_flags)) {
        c->unpack_10bit_rgb_be        = ff_dpx_unpack_10bit_rgb_be_avx512;
        c->unpack_10bit_rgb_le        = ff_dpx_unpack_10bit_rgb_le_avx512;
        c->unpack_10bit_gray_be       = ff_dpx_unpack_10bit_gray_be_avx512;
        c->unpack_10bit_gray_le       = ff_dpx_unpack_10bit_gray_le_avx512;
        c->unpack_10bit_rgba_be       = ff_dpx_unpack_10bit_rgba_be_avx512;
        c->unpack_10bit_rgba_le       = ff_dpx_unpack_10bit_rgba_le_avx512;
        c->unpack_12bit_rgb_padded_be = ff_dpx_unpack_12bit_rgb_padded_be_avx512;
        c->unpack_12bit_rgb_padded_le = ff_dpx_unpack_12bit_rgb_padded_le_avx512;
        c->unpack_12bit_rgb_packed_be = ff_dpx_unpack_12bit_rgb_packed_be_avx512;
        c->unpack_12bit_rgb_packed_le = ff_dpx_unpack_12bit_rgb_packed_le_avx512;
        c->pack_gbrp10_be             = ff_dpx_pack_gbrp10_be_avx512;
        c->pack_gbrp10_le             = ff_dpx_pack_gbrp10_le_avx512;
        c->pack_rgb48_10bit_be        = ff_dpx_pack_rgb48_10bit_be_avx512;
        c->pack_rgb48_10bit_le        = ff_dpx_pack_rgb48_10bit_le_avx512;
        c->pack_gbrp12_be             = ff_dpx_pack_gbrp12_be_avx512;
        c->pack_gbrp12_le             = ff_dpx_pack_gbrp12_le_avx512;
    }
#endif
}
