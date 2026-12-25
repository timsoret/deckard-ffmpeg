/*
 * x86 SIMD initialization for MJPEG / Lossless JPEG DSP functions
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
#include "libavcodec/mjpegdsp.h"

#if ARCH_X86_64 && HAVE_AVX2_EXTERNAL
int ff_mjpeg_escape_ff_avx2(uint8_t *buf, int size);
void ff_mjpeg_add_pred2_u16_avx2(uint16_t *dst, const uint16_t *top,
                                 const int16_t *diff, int width, uint16_t mask);
void ff_mjpeg_rct_to_bgr24_avx2(uint8_t *dst, const uint16_t (*src)[4], int width);
void ff_mjpeg_rct_to_abgr_avx2(uint8_t *dst, const uint16_t (*src)[4], int width);
void ff_mjpeg_ljpeg_pred_bgr24_avx2(uint16_t *diff_idx, uint16_t (*cur)[4],
                                    const uint16_t (*prev)[4], const uint8_t *src,
                                    int width, int pred);
void ff_mjpeg_ljpeg_pred_bgra_avx2(uint16_t *diff_idx, uint16_t (*cur)[4],
                                   const uint16_t (*prev)[4], const uint8_t *src,
                                   int width, int pred);
void ff_mjpeg_ljpeg_pred_bgr0_avx2(uint16_t *diff_idx, uint16_t (*cur)[4],
                                   const uint16_t (*prev)[4], const uint8_t *src,
                                   int width, int pred);
void ff_mjpeg_ljpeg_pred_yuv_avx2(uint16_t *diff_idx, const uint8_t *cur,
                                  const uint8_t *prev, int width, int pred);
uint64_t ff_mjpeg_zigzag_nz_mask_avx2(int16_t zz[64], const int16_t block[64],
                                      const uint8_t perm[64], int last_index);
#endif

#if ARCH_X86_64 && HAVE_AVX512_EXTERNAL
int ff_mjpeg_escape_ff_avx512(uint8_t *buf, int size);
void ff_mjpeg_add_pred2_u16_avx512(uint16_t *dst, const uint16_t *top,
                                   const int16_t *diff, int width, uint16_t mask);
void ff_mjpeg_rct_to_bgr24_avx512(uint8_t *dst, const uint16_t (*src)[4], int width);
void ff_mjpeg_rct_to_abgr_avx512(uint8_t *dst, const uint16_t (*src)[4], int width);
void ff_mjpeg_ljpeg_pred_bgr24_avx512(uint16_t *diff_idx, uint16_t (*cur)[4],
                                      const uint16_t (*prev)[4], const uint8_t *src,
                                      int width, int pred);
void ff_mjpeg_ljpeg_pred_bgra_avx512(uint16_t *diff_idx, uint16_t (*cur)[4],
                                     const uint16_t (*prev)[4], const uint8_t *src,
                                     int width, int pred);
void ff_mjpeg_ljpeg_pred_bgr0_avx512(uint16_t *diff_idx, uint16_t (*cur)[4],
                                     const uint16_t (*prev)[4], const uint8_t *src,
                                     int width, int pred);
void ff_mjpeg_ljpeg_pred_yuv_avx512(uint16_t *diff_idx, const uint8_t *cur,
                                    const uint8_t *prev, int width, int pred);
uint64_t ff_mjpeg_zigzag_nz_mask_avx512(int16_t zz[64], const int16_t block[64],
                                        const uint8_t perm[64], int last_index);
#endif

av_cold void ff_mjpegdsp_init_x86(MJpegDSPContext *c)
{
    int cpu_flags = av_get_cpu_flags();

#if ARCH_X86_64 && HAVE_AVX2_EXTERNAL
    if (EXTERNAL_AVX2_FAST(cpu_flags)) {
        c->escape_ff        = ff_mjpeg_escape_ff_avx2;
        c->add_pred2_u16    = ff_mjpeg_add_pred2_u16_avx2;
        c->rct_to_bgr24     = ff_mjpeg_rct_to_bgr24_avx2;
        c->rct_to_abgr      = ff_mjpeg_rct_to_abgr_avx2;
        c->ljpeg_pred_bgr24 = ff_mjpeg_ljpeg_pred_bgr24_avx2;
        c->ljpeg_pred_bgra  = ff_mjpeg_ljpeg_pred_bgra_avx2;
        c->ljpeg_pred_bgr0  = ff_mjpeg_ljpeg_pred_bgr0_avx2;
        c->ljpeg_pred_yuv   = ff_mjpeg_ljpeg_pred_yuv_avx2;
        c->zigzag_nz_mask   = ff_mjpeg_zigzag_nz_mask_avx2;
    }
#endif

#if ARCH_X86_64 && HAVE_AVX512_EXTERNAL
    if (EXTERNAL_AVX512(cpu_flags)) {
        c->escape_ff        = ff_mjpeg_escape_ff_avx512;
        c->add_pred2_u16    = ff_mjpeg_add_pred2_u16_avx512;
        c->rct_to_bgr24     = ff_mjpeg_rct_to_bgr24_avx512;
        c->rct_to_abgr      = ff_mjpeg_rct_to_abgr_avx512;
        c->ljpeg_pred_bgr24 = ff_mjpeg_ljpeg_pred_bgr24_avx512;
        c->ljpeg_pred_bgra  = ff_mjpeg_ljpeg_pred_bgra_avx512;
        c->ljpeg_pred_bgr0  = ff_mjpeg_ljpeg_pred_bgr0_avx512;
        c->ljpeg_pred_yuv   = ff_mjpeg_ljpeg_pred_yuv_avx512;
        c->zigzag_nz_mask   = ff_mjpeg_zigzag_nz_mask_avx512;
    }
#endif
}
