/*
 * SIMD optimized JPEG 2000 DSP functions
 * Copyright (c) 2015 James Almer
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

#include "libavutil/attributes.h"
#include "libavutil/cpu.h"
#include "libavutil/x86/cpu.h"
#include "libavcodec/jpeg2000dsp.h"

void ff_ict_float_sse(void *src0, void *src1, void *src2, int csize);
void ff_ict_float_avx(void *src0, void *src1, void *src2, int csize);
void ff_ict_float_fma3(void *src0, void *src1, void *src2, int csize);
void ff_ict_float_fma4(void *src0, void *src1, void *src2, int csize);
void ff_rct_int_sse2 (void *src0, void *src1, void *src2, int csize);
void ff_rct_int_avx2 (void *src0, void *src1, void *src2, int csize);
#if ARCH_X86_64
void ff_ict_int_avx2(void *src0, void *src1, void *src2, int csize);
void ff_dwt_hor_53_avx2(int32_t *data, int32_t *tmp, int len, int cas);
void ff_dwt_hor_97_float_avx2(float *data, float *tmp, int len, int cas);
void ff_dwt_hor_97_int_avx2(int32_t *data, int32_t *tmp, int len, int cas);
void ff_dwt_ver_53_loop_avx2(const int32_t *src_e, const int32_t *src_o,
                             ptrdiff_t src_stride, int32_t *dst,
                             ptrdiff_t dst_stride, int32_t *state,
                             int width, int n_iters);
void ff_dwt_ver_97_float_loop_avx2(const float *src_e, const float *src_o,
                                   ptrdiff_t src_stride, float *dst,
                                   ptrdiff_t dst_stride, float *state,
                                   int width, int n_iters);
void ff_dwt_ver_97_int_loop_avx2(const int32_t *src_e, const int32_t *src_o,
                                 ptrdiff_t src_stride, int32_t *dst,
                                 ptrdiff_t dst_stride, int32_t *state,
                                 int width, int n_iters);

void ff_dwt_hor_fwd_53_avx2(int32_t *data, int32_t *tmp, int len, int cas);
void ff_dwt_hor_fwd_97_int_avx2(int32_t *data, int32_t *tmp, int len, int cas);
void ff_dwt_ver_fwd_53_loop_avx2(const int32_t *src, ptrdiff_t src_stride,
                                 int32_t *dst_e, int32_t *dst_o,
                                 ptrdiff_t dst_stride, int32_t *state,
                                 int width, int n_iters);
void ff_dwt_ver_fwd_97_int_loop_avx2(const int32_t *src, ptrdiff_t src_stride,
                                     int32_t *dst_e, int32_t *dst_o,
                                     ptrdiff_t dst_stride, int32_t *state,
                                     int width, int n_iters);
void ff_dwt_preshift_97_avx2(int32_t *data, ptrdiff_t stride,
                             int width, int height);
void ff_dwt_unshift_97_avx2(int32_t *data, int len);
int  ff_cblk_quant_prep_53_avx2(int32_t *dst_data, uint16_t *dst_flags,
                                int32_t *col_or, ptrdiff_t t1_stride,
                                const int32_t *src, ptrdiff_t src_stride,
                                int width, int height);
int  ff_cblk_quant_prep_97_avx2(int32_t *dst_data, uint16_t *dst_flags,
                                int32_t *col_or, ptrdiff_t t1_stride,
                                const int32_t *src, ptrdiff_t src_stride,
                                int width, int height, int32_t multiplier);
void ff_copy_plane_8_avx2(int32_t *dst, const uint8_t *src,
                          ptrdiff_t src_linesize, int width, int height,
                          int bias);
void ff_copy_plane_16_avx2(int32_t *dst, const uint16_t *src,
                           ptrdiff_t src_linesize, int width, int height,
                           int bias);

#if HAVE_AVX512_EXTERNAL
void ff_dwt_hor_fwd_53_avx512(int32_t *data, int32_t *tmp, int len, int cas);
void ff_dwt_hor_fwd_97_int_avx512(int32_t *data, int32_t *tmp, int len, int cas);
void ff_dwt_ver_fwd_53_loop_avx512(const int32_t *src, ptrdiff_t src_stride,
                                   int32_t *dst_e, int32_t *dst_o,
                                   ptrdiff_t dst_stride, int32_t *state,
                                   int width, int n_iters);
void ff_dwt_ver_fwd_97_int_loop_avx512(const int32_t *src, ptrdiff_t src_stride,
                                       int32_t *dst_e, int32_t *dst_o,
                                       ptrdiff_t dst_stride, int32_t *state,
                                       int width, int n_iters);
void ff_dwt_preshift_97_avx512(int32_t *data, ptrdiff_t stride,
                               int width, int height);
void ff_dwt_unshift_97_avx512(int32_t *data, int len);
int  ff_cblk_quant_prep_53_avx512(int32_t *dst_data, uint16_t *dst_flags,
                                  int32_t *col_or, ptrdiff_t t1_stride,
                                  const int32_t *src, ptrdiff_t src_stride,
                                  int width, int height);
int  ff_cblk_quant_prep_97_avx512(int32_t *dst_data, uint16_t *dst_flags,
                                  int32_t *col_or, ptrdiff_t t1_stride,
                                  const int32_t *src, ptrdiff_t src_stride,
                                  int width, int height, int32_t multiplier);
void ff_copy_plane_8_avx512(int32_t *dst, const uint8_t *src,
                            ptrdiff_t src_linesize, int width, int height,
                            int bias);
void ff_copy_plane_16_avx512(int32_t *dst, const uint16_t *src,
                             ptrdiff_t src_linesize, int width, int height,
                             int bias);
#endif
#endif

av_cold void ff_jpeg2000dsp_init_x86(Jpeg2000DSPContext *c)
{
    int cpu_flags = av_get_cpu_flags();
    if (EXTERNAL_SSE(cpu_flags)) {
        c->mct_decode[FF_DWT97] = ff_ict_float_sse;
    }

    if (EXTERNAL_SSE2(cpu_flags)) {
        c->mct_decode[FF_DWT53] = ff_rct_int_sse2;
    }

    if (EXTERNAL_AVX_FAST(cpu_flags)) {
        c->mct_decode[FF_DWT97] = ff_ict_float_avx;
    }

    if (EXTERNAL_FMA4(cpu_flags)) {
        c->mct_decode[FF_DWT97] = ff_ict_float_fma4;
    }

    if (EXTERNAL_FMA3_FAST(cpu_flags)) {
        c->mct_decode[FF_DWT97] = ff_ict_float_fma3;
    }

    if (EXTERNAL_AVX2_FAST(cpu_flags)) {
        c->mct_decode[FF_DWT53] = ff_rct_int_avx2;
#if ARCH_X86_64
        c->mct_decode[FF_DWT97_INT] = ff_ict_int_avx2;
        c->dwt_hor_53               = ff_dwt_hor_53_avx2;
        c->dwt_hor_97_float         = ff_dwt_hor_97_float_avx2;
        c->dwt_hor_97_int           = ff_dwt_hor_97_int_avx2;
        c->dwt_ver_53_loop          = ff_dwt_ver_53_loop_avx2;
        c->dwt_ver_97_float_loop    = ff_dwt_ver_97_float_loop_avx2;
        c->dwt_ver_97_int_loop      = ff_dwt_ver_97_int_loop_avx2;
        c->dwt_hor_fwd_53           = ff_dwt_hor_fwd_53_avx2;
        c->dwt_hor_fwd_97_int       = ff_dwt_hor_fwd_97_int_avx2;
        c->dwt_ver_fwd_53_loop      = ff_dwt_ver_fwd_53_loop_avx2;
        c->dwt_ver_fwd_97_int_loop  = ff_dwt_ver_fwd_97_int_loop_avx2;
        c->dwt_preshift_97          = ff_dwt_preshift_97_avx2;
        c->dwt_unshift_97           = ff_dwt_unshift_97_avx2;
        c->cblk_quant_prep_53       = ff_cblk_quant_prep_53_avx2;
        c->cblk_quant_prep_97       = ff_cblk_quant_prep_97_avx2;
        c->copy_plane_8             = ff_copy_plane_8_avx2;
        c->copy_plane_16            = ff_copy_plane_16_avx2;
#endif
    }

#if ARCH_X86_64 && HAVE_AVX512_EXTERNAL
    if (EXTERNAL_AVX512(cpu_flags)) {
        c->dwt_hor_fwd_53           = ff_dwt_hor_fwd_53_avx512;
        c->dwt_hor_fwd_97_int       = ff_dwt_hor_fwd_97_int_avx512;
        c->dwt_ver_fwd_53_loop      = ff_dwt_ver_fwd_53_loop_avx512;
        c->dwt_ver_fwd_97_int_loop  = ff_dwt_ver_fwd_97_int_loop_avx512;
        c->dwt_preshift_97          = ff_dwt_preshift_97_avx512;
        c->dwt_unshift_97           = ff_dwt_unshift_97_avx512;
        c->cblk_quant_prep_53       = ff_cblk_quant_prep_53_avx512;
        c->cblk_quant_prep_97       = ff_cblk_quant_prep_97_avx512;
        c->copy_plane_8             = ff_copy_plane_8_avx512;
        c->copy_plane_16            = ff_copy_plane_16_avx512;
    }
#endif
}
