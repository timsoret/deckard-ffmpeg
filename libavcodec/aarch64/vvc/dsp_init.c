/*
 * VVC filters DSP
 *
 * Copyright (C) 2024 Zhao Zhili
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

#include "libavutil/cpu.h"
#include "libavutil/mem_internal.h"
#include "libavutil/aarch64/cpu.h"
#include "libavcodec/aarch64/h26x/dsp.h"
#include "libavcodec/vvc/data.h"
#include "libavcodec/vvc/dsp.h"
#include "libavcodec/vvc/dec.h"
#include "libavcodec/vvc/ctu.h"
#include "libavcodec/vvc/intra.h"

#define BDOF_BLOCK_SIZE         16
#define BDOF_MIN_BLOCK_SIZE     4

void ff_vvc_put_luma_h8_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_luma_h16_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                 const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_luma_h_x16_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                   const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_luma_h8_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_luma_h16_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                 const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_luma_h_x16_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                   const int height, const int8_t *hf, const int8_t *vf, const int width);

void ff_vvc_put_chroma_h8_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                  const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_chroma_h16_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                   const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_chroma_h_x16_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                     const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_chroma_h8_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                  const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_chroma_h16_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                   const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_chroma_h_x16_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                     const int height, const int8_t *hf, const int8_t *vf, const int width);

void ff_vvc_put_chroma_v4_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                  const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_chroma_v8_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                  const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_chroma_v16_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                   const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_chroma_v_x16_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                     const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_chroma_v4_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                  const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_chroma_v8_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                  const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_chroma_v16_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                   const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_chroma_v_x16_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                     const int height, const int8_t *hf, const int8_t *vf, const int width);

void ff_vvc_put_luma_v4_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_luma_v8_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_luma_v16_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                 const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_luma_v_x16_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                   const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_luma_v4_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_luma_v8_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_luma_v16_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                 const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_luma_v_x16_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                   const int height, const int8_t *hf, const int8_t *vf, const int width);

void ff_vvc_put_luma_hv8_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                 const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_luma_hv16_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                  const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_luma_hv_x16_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                    const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_luma_hv8_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                 const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_luma_hv16_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                  const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_luma_hv_x16_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                    const int height, const int8_t *hf, const int8_t *vf, const int width);

void ff_vvc_put_chroma_hv8_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                   const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_chroma_hv16_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                    const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_chroma_hv_x16_10_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                      const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_chroma_hv8_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                   const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_chroma_hv16_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                    const int height, const int8_t *hf, const int8_t *vf, const int width);
void ff_vvc_put_chroma_hv_x16_12_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride,
                                      const int height, const int8_t *hf, const int8_t *vf, const int width);

void ff_alf_classify_sum_neon(int *sum0, int *sum1, int16_t *grad, uint32_t gshift, uint32_t steps);

#define BIT_DEPTH 8
#include "alf_template.c"
#undef BIT_DEPTH

#define BIT_DEPTH 10
#include "alf_template.c"
#undef BIT_DEPTH

#define BIT_DEPTH 12
#include "alf_template.c"
#undef BIT_DEPTH

int ff_vvc_sad_neon(const int16_t *src0, const int16_t *src1, int dx, int dy,
                    const int block_w, const int block_h);

void ff_vvc_avg_8_neon(uint8_t *dst, ptrdiff_t dst_stride,
                       const int16_t *src0, const int16_t *src1, int width,
                       int height);
void ff_vvc_avg_10_neon(uint8_t *dst, ptrdiff_t dst_stride,
                       const int16_t *src0, const int16_t *src1, int width,
                       int height);
void ff_vvc_avg_12_neon(uint8_t *dst, ptrdiff_t dst_stride,
                        const int16_t *src0, const int16_t *src1, int width,
                        int height);

void ff_vvc_w_avg_8_neon(uint8_t *_dst, ptrdiff_t _dst_stride,
                         const int16_t *src0, const int16_t *src1,
                         int width, int height,
                         uintptr_t w0_w1, uintptr_t offset_shift);
void ff_vvc_w_avg_10_neon(uint8_t *_dst, ptrdiff_t _dst_stride,
                         const int16_t *src0, const int16_t *src1,
                         int width, int height,
                         uintptr_t w0_w1, uintptr_t offset_shift);
void ff_vvc_w_avg_12_neon(uint8_t *_dst, ptrdiff_t _dst_stride,
                          const int16_t *src0, const int16_t *src1,
                          int width, int height,
                          uintptr_t w0_w1, uintptr_t offset_shift);
/* When passing arguments to functions, Apple platforms diverge from the ARM64
 * standard ABI for functions that require passing arguments on the stack. To
 * simplify portability in the assembly function interface, use a different
 * function signature that doesn't require passing arguments on the stack.
 */
#define W_AVG_FUN(bit_depth) \
static void vvc_w_avg_ ## bit_depth(uint8_t *dst, ptrdiff_t dst_stride, \
    const int16_t *src0, const int16_t *src1, int width, int height, \
    int denom, int w0, int w1, int o) \
{ \
    int shift = denom + FFMAX(3, 15 - bit_depth); \
    int offset = (o * (1 << (bit_depth - 8)) + 1) * (1 << (shift - 1)); \
    uintptr_t w0_w1 = ((uintptr_t)w0 << 32) | (uint32_t)w1; \
    uintptr_t offset_shift = ((uintptr_t)offset << 32) | (uint32_t)shift; \
    ff_vvc_w_avg_ ## bit_depth ## _neon(dst, dst_stride, src0, src1, width, height, w0_w1, offset_shift); \
}

W_AVG_FUN(8)
W_AVG_FUN(10)
W_AVG_FUN(12)

#define DMVR_FUN(fn, bd) \
    void ff_vvc_dmvr_ ## fn ## bd ## _neon(int16_t *dst, \
        const uint8_t *_src, ptrdiff_t _src_stride, int height, \
        intptr_t mx, intptr_t my, int width);

DMVR_FUN(, 8)
DMVR_FUN(, 10)
DMVR_FUN(, 12)
DMVR_FUN(h_, 8)
DMVR_FUN(h_, 10)
DMVR_FUN(h_, 12)
DMVR_FUN(v_, 8)
DMVR_FUN(v_, 10)
DMVR_FUN(v_, 12)
DMVR_FUN(hv_, 8)
DMVR_FUN(hv_, 10)
DMVR_FUN(hv_, 12)

#define VVC_PUT_PROTO(name) \
    void ff_vvc_##name##_neon(int16_t *dst, const uint8_t *_src, const ptrdiff_t _src_stride, \
                              const int height, const int8_t *hf, const int8_t *vf, const int width);
#define VVC_PUT_UNI_PROTO(name) \
    void ff_vvc_##name##_neon(uint8_t *_dst, const ptrdiff_t _dst_stride, \
                              const uint8_t *_src, const ptrdiff_t _src_stride, \
                              const int height, const int8_t *hf, const int8_t *vf, const int width);

VVC_PUT_PROTO(put_pixels2_8)
VVC_PUT_PROTO(put_chroma_h2_8)
VVC_PUT_PROTO(put_chroma_v2_8)
VVC_PUT_PROTO(put_chroma_v4_8)
VVC_PUT_PROTO(put_chroma_v8_8)
VVC_PUT_PROTO(put_chroma_v_x16_8)
VVC_PUT_PROTO(put_chroma_hv2_8)

VVC_PUT_UNI_PROTO(put_uni_pixels2_8)
VVC_PUT_UNI_PROTO(put_uni_chroma_h2_8)
VVC_PUT_UNI_PROTO(put_uni_chroma_h4_8)
VVC_PUT_UNI_PROTO(put_uni_chroma_h8_8)
VVC_PUT_UNI_PROTO(put_uni_chroma_h_x16_8)
VVC_PUT_UNI_PROTO(put_uni_chroma_v2_8)
VVC_PUT_UNI_PROTO(put_uni_chroma_v4_8)
VVC_PUT_UNI_PROTO(put_uni_chroma_v8_8)
VVC_PUT_UNI_PROTO(put_uni_chroma_v_x16_8)
VVC_PUT_UNI_PROTO(put_uni_chroma_hv2_8)
VVC_PUT_UNI_PROTO(put_uni_chroma_hv4_8)
VVC_PUT_UNI_PROTO(put_uni_chroma_hv_x8_8)
VVC_PUT_UNI_PROTO(put_uni_luma_v4_8)
VVC_PUT_UNI_PROTO(put_uni_luma_v_x8_8)
VVC_PUT_UNI_PROTO(put_uni_luma_hv4_8)
VVC_PUT_UNI_PROTO(put_uni_luma_hv_x8_8)

VVC_PUT_UNI_PROTO(put_uni_pixels2_16)
VVC_PUT_UNI_PROTO(put_uni_pixels4_16)
VVC_PUT_UNI_PROTO(put_uni_pixels8_16)
VVC_PUT_UNI_PROTO(put_uni_pixels16_16)
VVC_PUT_UNI_PROTO(put_uni_pixels32_16)
VVC_PUT_UNI_PROTO(put_uni_pixels64_16)
VVC_PUT_UNI_PROTO(put_uni_pixels128_16)

#define VVC_INTER_16BPC_PROTOS(bd) \
    VVC_PUT_PROTO(put_pixels2_##bd) \
    VVC_PUT_PROTO(put_pixels4_##bd) \
    VVC_PUT_PROTO(put_pixels8_##bd) \
    VVC_PUT_PROTO(put_pixels16_##bd) \
    VVC_PUT_PROTO(put_pixels32_##bd) \
    VVC_PUT_PROTO(put_pixels64_##bd) \
    VVC_PUT_PROTO(put_pixels128_##bd) \
    VVC_PUT_PROTO(put_luma_h4_##bd) \
    VVC_PUT_PROTO(put_luma_hv4_##bd) \
    VVC_PUT_PROTO(put_chroma_h2_##bd) \
    VVC_PUT_PROTO(put_chroma_h4_##bd) \
    VVC_PUT_PROTO(put_chroma_v2_##bd) \
    VVC_PUT_PROTO(put_chroma_hv2_##bd) \
    VVC_PUT_PROTO(put_chroma_hv4_##bd) \
    VVC_PUT_UNI_PROTO(put_uni_luma_h4_##bd) \
    VVC_PUT_UNI_PROTO(put_uni_luma_h8_##bd) \
    VVC_PUT_UNI_PROTO(put_uni_luma_h_x8_##bd) \
    VVC_PUT_UNI_PROTO(put_uni_luma_v4_##bd) \
    VVC_PUT_UNI_PROTO(put_uni_luma_v_x8_##bd) \
    VVC_PUT_UNI_PROTO(put_uni_luma_hv4_##bd) \
    VVC_PUT_UNI_PROTO(put_uni_luma_hv_x8_##bd) \
    VVC_PUT_UNI_PROTO(put_uni_chroma_h2_##bd) \
    VVC_PUT_UNI_PROTO(put_uni_chroma_h4_##bd) \
    VVC_PUT_UNI_PROTO(put_uni_chroma_h8_##bd) \
    VVC_PUT_UNI_PROTO(put_uni_chroma_h_x8_##bd) \
    VVC_PUT_UNI_PROTO(put_uni_chroma_v2_##bd) \
    VVC_PUT_UNI_PROTO(put_uni_chroma_v4_##bd) \
    VVC_PUT_UNI_PROTO(put_uni_chroma_v_x8_##bd) \
    VVC_PUT_UNI_PROTO(put_uni_chroma_hv2_##bd) \
    VVC_PUT_UNI_PROTO(put_uni_chroma_hv4_##bd) \
    VVC_PUT_UNI_PROTO(put_uni_chroma_hv_x8_##bd)

VVC_INTER_16BPC_PROTOS(10)
VVC_INTER_16BPC_PROTOS(12)

#define APPLY_BDOF_FUNC(bd) \
    void ff_vvc_apply_bdof_ ## bd ## _neon(uint8_t *_dst, ptrdiff_t _dst_stride, \
        const int16_t *_src0, const int16_t *_src1, \
        int block_w, int block_h);

APPLY_BDOF_FUNC(8)
APPLY_BDOF_FUNC(10)
APPLY_BDOF_FUNC(12)

void ff_vvc_pred_v_8_neon(uint8_t *src, const uint8_t *top, const int w, const int h, const ptrdiff_t stride);
void ff_vvc_pred_v_16_neon(uint8_t *src, const uint8_t *top, const int w, const int h, const ptrdiff_t stride);
void ff_vvc_pred_h_8_neon(uint8_t *src, const uint8_t *left, const int w, const int h, const ptrdiff_t stride);
void ff_vvc_pred_h_16_neon(uint8_t *src, const uint8_t *left, const int w, const int h, const ptrdiff_t stride);
void ff_vvc_pred_dc_8_neon(uint8_t *src, const uint8_t *top, const uint8_t *left, const int w, const int h, const ptrdiff_t stride);
void ff_vvc_pred_dc_16_neon(uint8_t *src, const uint8_t *top, const uint8_t *left, const int w, const int h, const ptrdiff_t stride);
void ff_vvc_pred_planar_8_neon(uint8_t *src, const uint8_t *top, const uint8_t *left, const int w, const int h, const ptrdiff_t stride);
void ff_vvc_pred_planar_16_neon(uint8_t *src, const uint8_t *top, const uint8_t *left, const int w, const int h, const ptrdiff_t stride);

void ff_vvc_transpose_8_neon(uint8_t *dst, ptrdiff_t dst_stride, const uint8_t *src, int dst_w, int dst_h);
void ff_vvc_transpose_16_neon(uint8_t *dst, ptrdiff_t dst_stride, const uint8_t *src, int dst_w, int dst_h);
void ff_vvc_pred_pdpc_v_8_neon(uint8_t *src, const uint8_t *left, int w, int h, ptrdiff_t stride, int inv_angle, int nscale);
void ff_vvc_pred_pdpc_v_16_neon(uint8_t *src, const uint8_t *left, int w, int h, ptrdiff_t stride, int inv_angle, int nscale);
void ff_vvc_pred_pdpc_h_8_neon(uint8_t *src, const uint8_t *top, int w, int h, ptrdiff_t stride, int inv_angle, int nscale);
void ff_vvc_pred_pdpc_h_16_neon(uint8_t *src, const uint8_t *top, int w, int h, ptrdiff_t stride, int inv_angle, int nscale);

#define VVC_INTRA_WRAPPERS(bd, bpc, pixtype) \
void ff_vvc_pred_mip_core_##bd##_neon(uint8_t *src, const uint8_t *top, const uint8_t *left, \
                                      int w, int h, ptrdiff_t stride, const uint8_t *matrix, int flags); \
void ff_vvc_pred_angular_v_core_##bd##_neon(uint8_t *dst, const uint8_t *top, int w, int h, \
                                            ptrdiff_t stride, int pos0, int dp, const int8_t *filter_tbl); \
static void vvc_pred_mip_##bd##_neon(uint8_t *src, const uint8_t *top, const uint8_t *left, \
                                     const int w, const int h, const ptrdiff_t stride, \
                                     int mode_id, int is_transposed) \
{ \
    const int size_id = ff_vvc_get_mip_size_id(w, h); \
    const uint8_t *matrix = ff_vvc_get_mip_matrix(size_id, mode_id); \
    ff_vvc_pred_mip_core_##bd##_neon(src, top, left, w, h, stride, matrix, \
                                     size_id | (is_transposed << 2)); \
} \
static void vvc_pred_angular_v_##bd##_neon(uint8_t *src, const uint8_t *top, const uint8_t *left, \
                                           const int w, const int h, const ptrdiff_t stride, \
                                           const int c_idx, const int mode, const int ref_idx, \
                                           const int filter_flag, const int need_pdpc) \
{ \
    const int dp = ff_vvc_intra_pred_angle_derive(mode); \
    const int pos0 = (1 + ref_idx) * dp; \
    const int8_t *filter_tbl = c_idx ? NULL : ff_vvc_intra_luma_filter[filter_flag][0]; \
    if (w < 4) { \
        pixtype *dst = (pixtype *)src; \
        const pixtype *tp = (const pixtype *)top - (1 + ref_idx); \
        int pos = pos0; \
        for (int y = 0; y < h; y++) { \
            const int idx = (pos >> 5) + ref_idx; \
            const int fact = pos & 31; \
            for (int x = 0; x < w; x++) { \
                const pixtype *p = tp + x + idx; \
                if (!fact && (c_idx || !filter_flag)) \
                    dst[x] = p[1]; \
                else if (!c_idx) { \
                    const int8_t *f = ff_vvc_intra_luma_filter[filter_flag][fact]; \
                    dst[x] = av_clip_uintp2((p[0]*f[0] + p[1]*f[1] + p[2]*f[2] + p[3]*f[3] + 32) >> 6, bd); \
                } else \
                    dst[x] = ((32 - fact) * p[1] + fact * p[2] + 16) >> 5; \
            } \
            dst += stride; \
            pos += dp; \
        } \
        return; \
    } \
    ff_vvc_pred_angular_v_core_##bd##_neon(src, top, w, h, stride, pos0, dp, filter_tbl); \
    if (need_pdpc) { \
        const int inv_angle = ff_vvc_intra_inv_angle_derive(dp); \
        const int nscale = ff_vvc_nscale_derive(w, h, mode); \
        ff_vvc_pred_pdpc_v_##bpc##_neon(src, left, w, h, stride, inv_angle, nscale); \
    } \
} \
static void vvc_pred_angular_h_##bd##_neon(uint8_t *src, const uint8_t *top, const uint8_t *left, \
                                           const int w, const int h, const ptrdiff_t stride, \
                                           const int c_idx, const int mode, const int ref_idx, \
                                           const int filter_flag, const int need_pdpc) \
{ \
    const int dp = ff_vvc_intra_pred_angle_derive(mode); \
    const int pos0 = (1 + ref_idx) * dp; \
    if (w < 4 || h < 4) { \
        pixtype *dst = (pixtype *)src; \
        const pixtype *lp = (const pixtype *)left - (1 + ref_idx); \
        for (int y = 0; y < h; y++) { \
            int pos = pos0; \
            for (int x = 0; x < w; x++) { \
                const int idx = (pos >> 5) + ref_idx; \
                const int fact = pos & 31; \
                const pixtype *p = lp + y + idx; \
                if (!fact && (c_idx || !filter_flag)) \
                    dst[x] = p[1]; \
                else if (!c_idx) { \
                    const int8_t *f = ff_vvc_intra_luma_filter[filter_flag][fact]; \
                    dst[x] = av_clip_uintp2((p[0]*f[0] + p[1]*f[1] + p[2]*f[2] + p[3]*f[3] + 32) >> 6, bd); \
                } else \
                    dst[x] = ((32 - fact) * p[1] + fact * p[2] + 16) >> 5; \
                pos += dp; \
            } \
            dst += stride; \
        } \
        return; \
    } \
    { \
        LOCAL_ALIGNED_16(pixtype, tmp, [64 * 64]); \
        const int8_t *filter_tbl = c_idx ? NULL : ff_vvc_intra_luma_filter[filter_flag][0]; \
        ff_vvc_pred_angular_v_core_##bd##_neon((uint8_t *)tmp, left, h, w, h, pos0, dp, filter_tbl); \
        ff_vvc_transpose_##bpc##_neon(src, stride, (const uint8_t *)tmp, w, h); \
        if (need_pdpc) { \
            const int inv_angle = ff_vvc_intra_inv_angle_derive(dp); \
            const int nscale = ff_vvc_nscale_derive(w, h, mode); \
            ff_vvc_pred_pdpc_h_##bpc##_neon(src, top, w, h, stride, inv_angle, nscale); \
        } \
    } \
}

VVC_INTRA_WRAPPERS(8,  8,  uint8_t)
VVC_INTRA_WRAPPERS(10, 16, uint16_t)
VVC_INTRA_WRAPPERS(12, 16, uint16_t)

void ff_vvc_dsp_init_aarch64(VVCDSPContext *const c, const int bd)
{
    int cpu_flags = av_get_cpu_flags();
    if (!have_neon(cpu_flags))
        return;

    if (bd == 8) {
        c->inter.put[0][1][0][0] = ff_vvc_put_pel_pixels4_8_neon;
        c->inter.put[0][2][0][0] = ff_vvc_put_pel_pixels8_8_neon;
        c->inter.put[0][3][0][0] = ff_vvc_put_pel_pixels16_8_neon;
        c->inter.put[0][4][0][0] = ff_vvc_put_pel_pixels32_8_neon;
        c->inter.put[0][5][0][0] = ff_vvc_put_pel_pixels64_8_neon;
        c->inter.put[0][6][0][0] = ff_vvc_put_pel_pixels128_8_neon;

        c->inter.put[0][1][0][1] = ff_vvc_put_qpel_h4_8_neon;
        c->inter.put[0][2][0][1] = ff_vvc_put_qpel_h8_8_neon;
        c->inter.put[0][3][0][1] = ff_vvc_put_qpel_h16_8_neon;
        c->inter.put[0][4][0][1] =
        c->inter.put[0][5][0][1] =
        c->inter.put[0][6][0][1] = ff_vvc_put_qpel_h32_8_neon;

        c->inter.put[0][1][1][0] = ff_vvc_put_qpel_v4_8_neon;
        c->inter.put[0][2][1][0] =
        c->inter.put[0][3][1][0] =
        c->inter.put[0][4][1][0] =
        c->inter.put[0][5][1][0] =
        c->inter.put[0][6][1][0] = ff_vvc_put_qpel_v8_8_neon;

        c->inter.put[0][1][1][1] = ff_vvc_put_qpel_hv4_8_neon;
        c->inter.put[0][2][1][1] = ff_vvc_put_qpel_hv8_8_neon;
        c->inter.put[0][3][1][1] = ff_vvc_put_qpel_hv16_8_neon;
        c->inter.put[0][4][1][1] = ff_vvc_put_qpel_hv32_8_neon;
        c->inter.put[0][5][1][1] = ff_vvc_put_qpel_hv64_8_neon;
        c->inter.put[0][6][1][1] = ff_vvc_put_qpel_hv128_8_neon;

        c->inter.put[1][0][0][0] = ff_vvc_put_pixels2_8_neon;
        c->inter.put[1][1][0][0] = ff_vvc_put_pel_pixels4_8_neon;
        c->inter.put[1][2][0][0] = ff_vvc_put_pel_pixels8_8_neon;
        c->inter.put[1][3][0][0] = ff_vvc_put_pel_pixels16_8_neon;
        c->inter.put[1][4][0][0] = ff_vvc_put_pel_pixels32_8_neon;
        c->inter.put[1][5][0][0] = ff_vvc_put_pel_pixels64_8_neon;
        c->inter.put[1][6][0][0] = ff_vvc_put_pel_pixels128_8_neon;

        c->inter.put[1][0][0][1] = ff_vvc_put_chroma_h2_8_neon;
        c->inter.put[1][1][0][1] = ff_vvc_put_epel_h4_8_neon;
        c->inter.put[1][2][0][1] = ff_vvc_put_epel_h8_8_neon;
        c->inter.put[1][3][0][1] = ff_vvc_put_epel_h16_8_neon;
        c->inter.put[1][4][0][1] =
        c->inter.put[1][5][0][1] =
        c->inter.put[1][6][0][1] = ff_vvc_put_epel_h32_8_neon;

        c->inter.put[1][0][1][0] = ff_vvc_put_chroma_v2_8_neon;
        c->inter.put[1][1][1][0] = ff_vvc_put_chroma_v4_8_neon;
        c->inter.put[1][2][1][0] = ff_vvc_put_chroma_v8_8_neon;
        c->inter.put[1][3][1][0] =
        c->inter.put[1][4][1][0] =
        c->inter.put[1][5][1][0] =
        c->inter.put[1][6][1][0] = ff_vvc_put_chroma_v_x16_8_neon;

        c->inter.put[1][0][1][1] = ff_vvc_put_chroma_hv2_8_neon;
        c->inter.put[1][1][1][1] = ff_vvc_put_epel_hv4_8_neon;
        c->inter.put[1][2][1][1] = ff_vvc_put_epel_hv8_8_neon;
        c->inter.put[1][3][1][1] = ff_vvc_put_epel_hv16_8_neon;
        c->inter.put[1][4][1][1] = ff_vvc_put_epel_hv32_8_neon;
        c->inter.put[1][5][1][1] = ff_vvc_put_epel_hv64_8_neon;
        c->inter.put[1][6][1][1] = ff_vvc_put_epel_hv128_8_neon;

        c->inter.put_uni[0][1][0][0] = ff_vvc_put_pel_uni_pixels4_8_neon;
        c->inter.put_uni[0][2][0][0] = ff_vvc_put_pel_uni_pixels8_8_neon;
        c->inter.put_uni[0][3][0][0] = ff_vvc_put_pel_uni_pixels16_8_neon;
        c->inter.put_uni[0][4][0][0] = ff_vvc_put_pel_uni_pixels32_8_neon;
        c->inter.put_uni[0][5][0][0] = ff_vvc_put_pel_uni_pixels64_8_neon;
        c->inter.put_uni[0][6][0][0] = ff_vvc_put_pel_uni_pixels128_8_neon;

        c->inter.put_uni[0][1][0][1] = ff_vvc_put_qpel_uni_h4_8_neon;
        c->inter.put_uni[0][2][0][1] = ff_vvc_put_qpel_uni_h8_8_neon;
        c->inter.put_uni[0][3][0][1] = ff_vvc_put_qpel_uni_h16_8_neon;
        c->inter.put_uni[0][4][0][1] =
        c->inter.put_uni[0][5][0][1] =
        c->inter.put_uni[0][6][0][1] = ff_vvc_put_qpel_uni_h32_8_neon;

        c->inter.put_uni[0][1][1][0] = ff_vvc_put_uni_luma_v4_8_neon;
        c->inter.put_uni[0][2][1][0] =
        c->inter.put_uni[0][3][1][0] =
        c->inter.put_uni[0][4][1][0] =
        c->inter.put_uni[0][5][1][0] =
        c->inter.put_uni[0][6][1][0] = ff_vvc_put_uni_luma_v_x8_8_neon;

        c->inter.put_uni[0][1][1][1] = ff_vvc_put_uni_luma_hv4_8_neon;
        c->inter.put_uni[0][2][1][1] =
        c->inter.put_uni[0][3][1][1] =
        c->inter.put_uni[0][4][1][1] =
        c->inter.put_uni[0][5][1][1] =
        c->inter.put_uni[0][6][1][1] = ff_vvc_put_uni_luma_hv_x8_8_neon;

        c->inter.put_uni[1][0][0][0] = ff_vvc_put_uni_pixels2_8_neon;
        c->inter.put_uni[1][1][0][0] = ff_vvc_put_pel_uni_pixels4_8_neon;
        c->inter.put_uni[1][2][0][0] = ff_vvc_put_pel_uni_pixels8_8_neon;
        c->inter.put_uni[1][3][0][0] = ff_vvc_put_pel_uni_pixels16_8_neon;
        c->inter.put_uni[1][4][0][0] = ff_vvc_put_pel_uni_pixels32_8_neon;
        c->inter.put_uni[1][5][0][0] = ff_vvc_put_pel_uni_pixels64_8_neon;
        c->inter.put_uni[1][6][0][0] = ff_vvc_put_pel_uni_pixels128_8_neon;

        c->inter.put_uni[1][0][0][1] = ff_vvc_put_uni_chroma_h2_8_neon;
        c->inter.put_uni[1][1][0][1] = ff_vvc_put_uni_chroma_h4_8_neon;
        c->inter.put_uni[1][2][0][1] = ff_vvc_put_uni_chroma_h8_8_neon;
        c->inter.put_uni[1][3][0][1] =
        c->inter.put_uni[1][4][0][1] =
        c->inter.put_uni[1][5][0][1] =
        c->inter.put_uni[1][6][0][1] = ff_vvc_put_uni_chroma_h_x16_8_neon;

        c->inter.put_uni[1][0][1][0] = ff_vvc_put_uni_chroma_v2_8_neon;
        c->inter.put_uni[1][1][1][0] = ff_vvc_put_uni_chroma_v4_8_neon;
        c->inter.put_uni[1][2][1][0] = ff_vvc_put_uni_chroma_v8_8_neon;
        c->inter.put_uni[1][3][1][0] =
        c->inter.put_uni[1][4][1][0] =
        c->inter.put_uni[1][5][1][0] =
        c->inter.put_uni[1][6][1][0] = ff_vvc_put_uni_chroma_v_x16_8_neon;

        c->inter.put_uni[1][0][1][1] = ff_vvc_put_uni_chroma_hv2_8_neon;
        c->inter.put_uni[1][1][1][1] = ff_vvc_put_uni_chroma_hv4_8_neon;
        c->inter.put_uni[1][2][1][1] =
        c->inter.put_uni[1][3][1][1] =
        c->inter.put_uni[1][4][1][1] =
        c->inter.put_uni[1][5][1][1] =
        c->inter.put_uni[1][6][1][1] = ff_vvc_put_uni_chroma_hv_x8_8_neon;

        c->inter.put_uni_w[0][1][0][0] = ff_vvc_put_pel_uni_w_pixels4_8_neon;
        c->inter.put_uni_w[0][2][0][0] = ff_vvc_put_pel_uni_w_pixels8_8_neon;
        c->inter.put_uni_w[0][3][0][0] = ff_vvc_put_pel_uni_w_pixels16_8_neon;
        c->inter.put_uni_w[0][4][0][0] = ff_vvc_put_pel_uni_w_pixels32_8_neon;
        c->inter.put_uni_w[0][5][0][0] = ff_vvc_put_pel_uni_w_pixels64_8_neon;
        c->inter.put_uni_w[0][6][0][0] = ff_vvc_put_pel_uni_w_pixels128_8_neon;

        c->inter.avg = ff_vvc_avg_8_neon;
        c->inter.w_avg = vvc_w_avg_8;
        c->inter.dmvr[0][0] = ff_vvc_dmvr_8_neon;
        c->inter.dmvr[0][1] = ff_vvc_dmvr_h_8_neon;
        c->inter.dmvr[1][0] = ff_vvc_dmvr_v_8_neon;
        c->inter.dmvr[1][1] = ff_vvc_dmvr_hv_8_neon;
        c->inter.apply_bdof = ff_vvc_apply_bdof_8_neon;

        c->sao.band_filter[0] = ff_h26x_sao_band_filter_8x8_8_neon;
        for (int i = 1; i < FF_ARRAY_ELEMS(c->sao.band_filter); i++)
            c->sao.band_filter[i] = ff_h26x_sao_band_filter_16x16_8_neon;
        c->sao.edge_filter[0] = ff_vvc_sao_edge_filter_8x8_8_neon;
        for (int i = 1; i < FF_ARRAY_ELEMS(c->sao.edge_filter); i++)
            c->sao.edge_filter[i] = ff_vvc_sao_edge_filter_16x16_8_neon;
        c->alf.filter[LUMA] = alf_filter_luma_8_neon;
        c->alf.filter[CHROMA] = alf_filter_chroma_8_neon;
        c->alf.classify = alf_classify_8_neon;

        c->intra.pred_v         = ff_vvc_pred_v_8_neon;
        c->intra.pred_h         = ff_vvc_pred_h_8_neon;
        c->intra.pred_dc        = ff_vvc_pred_dc_8_neon;
        c->intra.pred_planar    = ff_vvc_pred_planar_8_neon;
        c->intra.pred_mip       = vvc_pred_mip_8_neon;
        c->intra.pred_angular_v = vvc_pred_angular_v_8_neon;
        c->intra.pred_angular_h = vvc_pred_angular_h_8_neon;

        if (have_i8mm(cpu_flags)) {
            c->inter.put[0][1][0][1] = ff_vvc_put_qpel_h4_8_neon_i8mm;
            c->inter.put[0][2][0][1] = ff_vvc_put_qpel_h8_8_neon_i8mm;
            c->inter.put[0][3][0][1] = ff_vvc_put_qpel_h16_8_neon_i8mm;
            c->inter.put[0][4][0][1] = ff_vvc_put_qpel_h32_8_neon_i8mm;
            c->inter.put[0][5][0][1] = ff_vvc_put_qpel_h64_8_neon_i8mm;
            c->inter.put[0][6][0][1] = ff_vvc_put_qpel_h128_8_neon_i8mm;

            c->inter.put[0][1][1][1] = ff_vvc_put_qpel_hv4_8_neon_i8mm;
            c->inter.put[0][2][1][1] = ff_vvc_put_qpel_hv8_8_neon_i8mm;
            c->inter.put[0][3][1][1] = ff_vvc_put_qpel_hv16_8_neon_i8mm;
            c->inter.put[0][4][1][1] = ff_vvc_put_qpel_hv32_8_neon_i8mm;
            c->inter.put[0][5][1][1] = ff_vvc_put_qpel_hv64_8_neon_i8mm;
            c->inter.put[0][6][1][1] = ff_vvc_put_qpel_hv128_8_neon_i8mm;

            c->inter.put[1][1][0][1] = ff_vvc_put_epel_h4_8_neon_i8mm;
            c->inter.put[1][2][0][1] = ff_vvc_put_epel_h8_8_neon_i8mm;
            c->inter.put[1][3][0][1] = ff_vvc_put_epel_h16_8_neon_i8mm;
            c->inter.put[1][4][0][1] = ff_vvc_put_epel_h32_8_neon_i8mm;
            c->inter.put[1][5][0][1] = ff_vvc_put_epel_h64_8_neon_i8mm;
            c->inter.put[1][6][0][1] = ff_vvc_put_epel_h128_8_neon_i8mm;

            c->inter.put[1][1][1][1] = ff_vvc_put_epel_hv4_8_neon_i8mm;
            c->inter.put[1][2][1][1] = ff_vvc_put_epel_hv8_8_neon_i8mm;
            c->inter.put[1][3][1][1] = ff_vvc_put_epel_hv16_8_neon_i8mm;
            c->inter.put[1][4][1][1] = ff_vvc_put_epel_hv32_8_neon_i8mm;
            c->inter.put[1][5][1][1] = ff_vvc_put_epel_hv64_8_neon_i8mm;
            c->inter.put[1][6][1][1] = ff_vvc_put_epel_hv128_8_neon_i8mm;
        }
        if (have_sme2(cpu_flags) && have_sme_i16i64(cpu_flags)) {
            c->alf.filter[LUMA] = alf_filter_luma_8_sme2;
        }
    } else if (bd == 10) {
        c->inter.avg = ff_vvc_avg_10_neon;
        c->inter.w_avg = vvc_w_avg_10;
        c->inter.dmvr[0][0] = ff_vvc_dmvr_10_neon;
        c->inter.dmvr[0][1] = ff_vvc_dmvr_h_10_neon;
        c->inter.dmvr[1][0] = ff_vvc_dmvr_v_10_neon;
        c->inter.dmvr[1][1] = ff_vvc_dmvr_hv_10_neon;
        c->inter.apply_bdof = ff_vvc_apply_bdof_10_neon;

        c->inter.put[0][1][0][0] = ff_vvc_put_pixels4_10_neon;
        c->inter.put[0][2][0][0] = ff_vvc_put_pixels8_10_neon;
        c->inter.put[0][3][0][0] = ff_vvc_put_pixels16_10_neon;
        c->inter.put[0][4][0][0] = ff_vvc_put_pixels32_10_neon;
        c->inter.put[0][5][0][0] = ff_vvc_put_pixels64_10_neon;
        c->inter.put[0][6][0][0] = ff_vvc_put_pixels128_10_neon;

        c->inter.put[1][0][0][0] = ff_vvc_put_pixels2_10_neon;
        c->inter.put[1][1][0][0] = ff_vvc_put_pixels4_10_neon;
        c->inter.put[1][2][0][0] = ff_vvc_put_pixels8_10_neon;
        c->inter.put[1][3][0][0] = ff_vvc_put_pixels16_10_neon;
        c->inter.put[1][4][0][0] = ff_vvc_put_pixels32_10_neon;
        c->inter.put[1][5][0][0] = ff_vvc_put_pixels64_10_neon;
        c->inter.put[1][6][0][0] = ff_vvc_put_pixels128_10_neon;

        c->inter.put[1][0][0][1] = ff_vvc_put_chroma_h2_10_neon;
        c->inter.put[1][1][0][1] = ff_vvc_put_chroma_h4_10_neon;
        c->inter.put[1][2][0][1] = ff_vvc_put_chroma_h8_10_neon;
        c->inter.put[1][3][0][1] = ff_vvc_put_chroma_h16_10_neon;
        c->inter.put[1][4][0][1] =
        c->inter.put[1][5][0][1] =
        c->inter.put[1][6][0][1] = ff_vvc_put_chroma_h_x16_10_neon;

        c->inter.put[0][1][0][1] = ff_vvc_put_luma_h4_10_neon;
        c->inter.put[0][2][0][1] = ff_vvc_put_luma_h8_10_neon;
        c->inter.put[0][3][0][1] = ff_vvc_put_luma_h16_10_neon;
        c->inter.put[0][4][0][1] =
        c->inter.put[0][5][0][1] =
        c->inter.put[0][6][0][1] = ff_vvc_put_luma_h_x16_10_neon;

        c->inter.put[1][0][1][0] = ff_vvc_put_chroma_v2_10_neon;
        c->inter.put[1][1][1][0] = ff_vvc_put_chroma_v4_10_neon;
        c->inter.put[1][2][1][0] = ff_vvc_put_chroma_v8_10_neon;
        c->inter.put[1][3][1][0] = ff_vvc_put_chroma_v16_10_neon;
        c->inter.put[1][4][1][0] =
        c->inter.put[1][5][1][0] =
        c->inter.put[1][6][1][0] = ff_vvc_put_chroma_v_x16_10_neon;

        c->inter.put[0][1][1][0] = ff_vvc_put_luma_v4_10_neon;
        c->inter.put[0][2][1][0] = ff_vvc_put_luma_v8_10_neon;
        c->inter.put[0][3][1][0] = ff_vvc_put_luma_v16_10_neon;
        c->inter.put[0][4][1][0] =
        c->inter.put[0][5][1][0] =
        c->inter.put[0][6][1][0] = ff_vvc_put_luma_v_x16_10_neon;

        c->inter.put[0][1][1][1] = ff_vvc_put_luma_hv4_10_neon;
        c->inter.put[0][2][1][1] = ff_vvc_put_luma_hv8_10_neon;
        c->inter.put[0][3][1][1] = ff_vvc_put_luma_hv16_10_neon;
        c->inter.put[0][4][1][1] =
        c->inter.put[0][5][1][1] =
        c->inter.put[0][6][1][1] = ff_vvc_put_luma_hv_x16_10_neon;

        c->inter.put[1][0][1][1] = ff_vvc_put_chroma_hv2_10_neon;
        c->inter.put[1][1][1][1] = ff_vvc_put_chroma_hv4_10_neon;
        c->inter.put[1][2][1][1] = ff_vvc_put_chroma_hv8_10_neon;
        c->inter.put[1][3][1][1] = ff_vvc_put_chroma_hv16_10_neon;
        c->inter.put[1][4][1][1] =
        c->inter.put[1][5][1][1] =
        c->inter.put[1][6][1][1] = ff_vvc_put_chroma_hv_x16_10_neon;

        c->inter.put_uni[0][1][0][0] = ff_vvc_put_uni_pixels4_16_neon;
        c->inter.put_uni[0][2][0][0] = ff_vvc_put_uni_pixels8_16_neon;
        c->inter.put_uni[0][3][0][0] = ff_vvc_put_uni_pixels16_16_neon;
        c->inter.put_uni[0][4][0][0] = ff_vvc_put_uni_pixels32_16_neon;
        c->inter.put_uni[0][5][0][0] = ff_vvc_put_uni_pixels64_16_neon;
        c->inter.put_uni[0][6][0][0] = ff_vvc_put_uni_pixels128_16_neon;

        c->inter.put_uni[0][1][0][1] = ff_vvc_put_uni_luma_h4_10_neon;
        c->inter.put_uni[0][2][0][1] = ff_vvc_put_uni_luma_h8_10_neon;
        c->inter.put_uni[0][3][0][1] =
        c->inter.put_uni[0][4][0][1] =
        c->inter.put_uni[0][5][0][1] =
        c->inter.put_uni[0][6][0][1] = ff_vvc_put_uni_luma_h_x8_10_neon;

        c->inter.put_uni[0][1][1][0] = ff_vvc_put_uni_luma_v4_10_neon;
        c->inter.put_uni[0][2][1][0] =
        c->inter.put_uni[0][3][1][0] =
        c->inter.put_uni[0][4][1][0] =
        c->inter.put_uni[0][5][1][0] =
        c->inter.put_uni[0][6][1][0] = ff_vvc_put_uni_luma_v_x8_10_neon;

        c->inter.put_uni[0][1][1][1] = ff_vvc_put_uni_luma_hv4_10_neon;
        c->inter.put_uni[0][2][1][1] =
        c->inter.put_uni[0][3][1][1] =
        c->inter.put_uni[0][4][1][1] =
        c->inter.put_uni[0][5][1][1] =
        c->inter.put_uni[0][6][1][1] = ff_vvc_put_uni_luma_hv_x8_10_neon;

        c->inter.put_uni[1][0][0][0] = ff_vvc_put_uni_pixels2_16_neon;
        c->inter.put_uni[1][1][0][0] = ff_vvc_put_uni_pixels4_16_neon;
        c->inter.put_uni[1][2][0][0] = ff_vvc_put_uni_pixels8_16_neon;
        c->inter.put_uni[1][3][0][0] = ff_vvc_put_uni_pixels16_16_neon;
        c->inter.put_uni[1][4][0][0] = ff_vvc_put_uni_pixels32_16_neon;
        c->inter.put_uni[1][5][0][0] = ff_vvc_put_uni_pixels64_16_neon;
        c->inter.put_uni[1][6][0][0] = ff_vvc_put_uni_pixels128_16_neon;

        c->inter.put_uni[1][0][0][1] = ff_vvc_put_uni_chroma_h2_10_neon;
        c->inter.put_uni[1][1][0][1] = ff_vvc_put_uni_chroma_h4_10_neon;
        c->inter.put_uni[1][2][0][1] = ff_vvc_put_uni_chroma_h8_10_neon;
        c->inter.put_uni[1][3][0][1] =
        c->inter.put_uni[1][4][0][1] =
        c->inter.put_uni[1][5][0][1] =
        c->inter.put_uni[1][6][0][1] = ff_vvc_put_uni_chroma_h_x8_10_neon;

        c->inter.put_uni[1][0][1][0] = ff_vvc_put_uni_chroma_v2_10_neon;
        c->inter.put_uni[1][1][1][0] = ff_vvc_put_uni_chroma_v4_10_neon;
        c->inter.put_uni[1][2][1][0] =
        c->inter.put_uni[1][3][1][0] =
        c->inter.put_uni[1][4][1][0] =
        c->inter.put_uni[1][5][1][0] =
        c->inter.put_uni[1][6][1][0] = ff_vvc_put_uni_chroma_v_x8_10_neon;

        c->inter.put_uni[1][0][1][1] = ff_vvc_put_uni_chroma_hv2_10_neon;
        c->inter.put_uni[1][1][1][1] = ff_vvc_put_uni_chroma_hv4_10_neon;
        c->inter.put_uni[1][2][1][1] =
        c->inter.put_uni[1][3][1][1] =
        c->inter.put_uni[1][4][1][1] =
        c->inter.put_uni[1][5][1][1] =
        c->inter.put_uni[1][6][1][1] = ff_vvc_put_uni_chroma_hv_x8_10_neon;

        c->sao.band_filter[0] = ff_h26x_sao_band_filter_8x8_10_neon;
        for (int i = 1; i < FF_ARRAY_ELEMS(c->sao.band_filter); i++)
            c->sao.band_filter[i] = ff_h26x_sao_band_filter_16x16_10_neon;
        c->sao.edge_filter[0] = ff_vvc_sao_edge_filter_8x8_10_neon;
        for (int i = 1; i < FF_ARRAY_ELEMS(c->sao.edge_filter); i++)
            c->sao.edge_filter[i] = ff_vvc_sao_edge_filter_16x16_10_neon;

        c->alf.filter[LUMA] = alf_filter_luma_10_neon;
        c->alf.filter[CHROMA] = alf_filter_chroma_10_neon;
        c->alf.classify = alf_classify_10_neon;

        c->intra.pred_v         = ff_vvc_pred_v_16_neon;
        c->intra.pred_h         = ff_vvc_pred_h_16_neon;
        c->intra.pred_dc        = ff_vvc_pred_dc_16_neon;
        c->intra.pred_planar    = ff_vvc_pred_planar_16_neon;
        c->intra.pred_mip       = vvc_pred_mip_10_neon;
        c->intra.pred_angular_v = vvc_pred_angular_v_10_neon;
        c->intra.pred_angular_h = vvc_pred_angular_h_10_neon;
        if (have_sme2(cpu_flags) && have_sme_i16i64(cpu_flags)) {
            c->alf.filter[LUMA] = alf_filter_luma_10_sme2;
        }
    } else if (bd == 12) {
        c->inter.avg = ff_vvc_avg_12_neon;
        c->inter.w_avg = vvc_w_avg_12;
        c->inter.dmvr[0][0] = ff_vvc_dmvr_12_neon;
        c->inter.dmvr[0][1] = ff_vvc_dmvr_h_12_neon;
        c->inter.dmvr[1][0] = ff_vvc_dmvr_v_12_neon;
        c->inter.dmvr[1][1] = ff_vvc_dmvr_hv_12_neon;
        c->inter.apply_bdof = ff_vvc_apply_bdof_12_neon;

        c->inter.put[0][1][0][0] = ff_vvc_put_pixels4_12_neon;
        c->inter.put[0][2][0][0] = ff_vvc_put_pixels8_12_neon;
        c->inter.put[0][3][0][0] = ff_vvc_put_pixels16_12_neon;
        c->inter.put[0][4][0][0] = ff_vvc_put_pixels32_12_neon;
        c->inter.put[0][5][0][0] = ff_vvc_put_pixels64_12_neon;
        c->inter.put[0][6][0][0] = ff_vvc_put_pixels128_12_neon;

        c->inter.put[1][0][0][0] = ff_vvc_put_pixels2_12_neon;
        c->inter.put[1][1][0][0] = ff_vvc_put_pixels4_12_neon;
        c->inter.put[1][2][0][0] = ff_vvc_put_pixels8_12_neon;
        c->inter.put[1][3][0][0] = ff_vvc_put_pixels16_12_neon;
        c->inter.put[1][4][0][0] = ff_vvc_put_pixels32_12_neon;
        c->inter.put[1][5][0][0] = ff_vvc_put_pixels64_12_neon;
        c->inter.put[1][6][0][0] = ff_vvc_put_pixels128_12_neon;

        c->inter.put[1][0][0][1] = ff_vvc_put_chroma_h2_12_neon;
        c->inter.put[1][1][0][1] = ff_vvc_put_chroma_h4_12_neon;
        c->inter.put[1][2][0][1] = ff_vvc_put_chroma_h8_12_neon;
        c->inter.put[1][3][0][1] = ff_vvc_put_chroma_h16_12_neon;
        c->inter.put[1][4][0][1] =
        c->inter.put[1][5][0][1] =
        c->inter.put[1][6][0][1] = ff_vvc_put_chroma_h_x16_12_neon;

        c->inter.put[0][1][0][1] = ff_vvc_put_luma_h4_12_neon;
        c->inter.put[0][2][0][1] = ff_vvc_put_luma_h8_12_neon;
        c->inter.put[0][3][0][1] = ff_vvc_put_luma_h16_12_neon;
        c->inter.put[0][4][0][1] =
        c->inter.put[0][5][0][1] =
        c->inter.put[0][6][0][1] = ff_vvc_put_luma_h_x16_12_neon;

        c->inter.put[0][1][1][1] = ff_vvc_put_luma_hv4_12_neon;
        c->inter.put[0][2][1][1] = ff_vvc_put_luma_hv8_12_neon;
        c->inter.put[0][3][1][1] = ff_vvc_put_luma_hv16_12_neon;
        c->inter.put[0][4][1][1] =
        c->inter.put[0][5][1][1] =
        c->inter.put[0][6][1][1] = ff_vvc_put_luma_hv_x16_12_neon;

        c->inter.put[0][1][1][0] = ff_vvc_put_luma_v4_12_neon;
        c->inter.put[0][2][1][0] = ff_vvc_put_luma_v8_12_neon;
        c->inter.put[0][3][1][0] = ff_vvc_put_luma_v16_12_neon;
        c->inter.put[0][4][1][0] =
        c->inter.put[0][5][1][0] =
        c->inter.put[0][6][1][0] = ff_vvc_put_luma_v_x16_12_neon;

        c->inter.put[1][0][1][0] = ff_vvc_put_chroma_v2_12_neon;
        c->inter.put[1][1][1][0] = ff_vvc_put_chroma_v4_12_neon;
        c->inter.put[1][2][1][0] = ff_vvc_put_chroma_v8_12_neon;
        c->inter.put[1][3][1][0] = ff_vvc_put_chroma_v16_12_neon;
        c->inter.put[1][4][1][0] =
        c->inter.put[1][5][1][0] =
        c->inter.put[1][6][1][0] = ff_vvc_put_chroma_v_x16_12_neon;

        c->inter.put[1][0][1][1] = ff_vvc_put_chroma_hv2_12_neon;
        c->inter.put[1][1][1][1] = ff_vvc_put_chroma_hv4_12_neon;
        c->inter.put[1][2][1][1] = ff_vvc_put_chroma_hv8_12_neon;
        c->inter.put[1][3][1][1] = ff_vvc_put_chroma_hv16_12_neon;
        c->inter.put[1][4][1][1] =
        c->inter.put[1][5][1][1] =
        c->inter.put[1][6][1][1] = ff_vvc_put_chroma_hv_x16_12_neon;

        c->inter.put_uni[0][1][0][0] = ff_vvc_put_uni_pixels4_16_neon;
        c->inter.put_uni[0][2][0][0] = ff_vvc_put_uni_pixels8_16_neon;
        c->inter.put_uni[0][3][0][0] = ff_vvc_put_uni_pixels16_16_neon;
        c->inter.put_uni[0][4][0][0] = ff_vvc_put_uni_pixels32_16_neon;
        c->inter.put_uni[0][5][0][0] = ff_vvc_put_uni_pixels64_16_neon;
        c->inter.put_uni[0][6][0][0] = ff_vvc_put_uni_pixels128_16_neon;

        c->inter.put_uni[0][1][0][1] = ff_vvc_put_uni_luma_h4_12_neon;
        c->inter.put_uni[0][2][0][1] = ff_vvc_put_uni_luma_h8_12_neon;
        c->inter.put_uni[0][3][0][1] =
        c->inter.put_uni[0][4][0][1] =
        c->inter.put_uni[0][5][0][1] =
        c->inter.put_uni[0][6][0][1] = ff_vvc_put_uni_luma_h_x8_12_neon;

        c->inter.put_uni[0][1][1][0] = ff_vvc_put_uni_luma_v4_12_neon;
        c->inter.put_uni[0][2][1][0] =
        c->inter.put_uni[0][3][1][0] =
        c->inter.put_uni[0][4][1][0] =
        c->inter.put_uni[0][5][1][0] =
        c->inter.put_uni[0][6][1][0] = ff_vvc_put_uni_luma_v_x8_12_neon;

        c->inter.put_uni[0][1][1][1] = ff_vvc_put_uni_luma_hv4_12_neon;
        c->inter.put_uni[0][2][1][1] =
        c->inter.put_uni[0][3][1][1] =
        c->inter.put_uni[0][4][1][1] =
        c->inter.put_uni[0][5][1][1] =
        c->inter.put_uni[0][6][1][1] = ff_vvc_put_uni_luma_hv_x8_12_neon;

        c->inter.put_uni[1][0][0][0] = ff_vvc_put_uni_pixels2_16_neon;
        c->inter.put_uni[1][1][0][0] = ff_vvc_put_uni_pixels4_16_neon;
        c->inter.put_uni[1][2][0][0] = ff_vvc_put_uni_pixels8_16_neon;
        c->inter.put_uni[1][3][0][0] = ff_vvc_put_uni_pixels16_16_neon;
        c->inter.put_uni[1][4][0][0] = ff_vvc_put_uni_pixels32_16_neon;
        c->inter.put_uni[1][5][0][0] = ff_vvc_put_uni_pixels64_16_neon;
        c->inter.put_uni[1][6][0][0] = ff_vvc_put_uni_pixels128_16_neon;

        c->inter.put_uni[1][0][0][1] = ff_vvc_put_uni_chroma_h2_12_neon;
        c->inter.put_uni[1][1][0][1] = ff_vvc_put_uni_chroma_h4_12_neon;
        c->inter.put_uni[1][2][0][1] = ff_vvc_put_uni_chroma_h8_12_neon;
        c->inter.put_uni[1][3][0][1] =
        c->inter.put_uni[1][4][0][1] =
        c->inter.put_uni[1][5][0][1] =
        c->inter.put_uni[1][6][0][1] = ff_vvc_put_uni_chroma_h_x8_12_neon;

        c->inter.put_uni[1][0][1][0] = ff_vvc_put_uni_chroma_v2_12_neon;
        c->inter.put_uni[1][1][1][0] = ff_vvc_put_uni_chroma_v4_12_neon;
        c->inter.put_uni[1][2][1][0] =
        c->inter.put_uni[1][3][1][0] =
        c->inter.put_uni[1][4][1][0] =
        c->inter.put_uni[1][5][1][0] =
        c->inter.put_uni[1][6][1][0] = ff_vvc_put_uni_chroma_v_x8_12_neon;

        c->inter.put_uni[1][0][1][1] = ff_vvc_put_uni_chroma_hv2_12_neon;
        c->inter.put_uni[1][1][1][1] = ff_vvc_put_uni_chroma_hv4_12_neon;
        c->inter.put_uni[1][2][1][1] =
        c->inter.put_uni[1][3][1][1] =
        c->inter.put_uni[1][4][1][1] =
        c->inter.put_uni[1][5][1][1] =
        c->inter.put_uni[1][6][1][1] = ff_vvc_put_uni_chroma_hv_x8_12_neon;

        c->sao.band_filter[0] = ff_h26x_sao_band_filter_8x8_12_neon;
        for (int i = 1; i < FF_ARRAY_ELEMS(c->sao.band_filter); i++)
            c->sao.band_filter[i] = ff_h26x_sao_band_filter_16x16_12_neon;
        c->sao.edge_filter[0] = ff_vvc_sao_edge_filter_8x8_12_neon;
        for (int i = 1; i < FF_ARRAY_ELEMS(c->sao.edge_filter); i++)
            c->sao.edge_filter[i] = ff_vvc_sao_edge_filter_16x16_12_neon;

        c->alf.filter[LUMA] = alf_filter_luma_12_neon;
        c->alf.filter[CHROMA] = alf_filter_chroma_12_neon;
        c->alf.classify = alf_classify_12_neon;

        c->intra.pred_v         = ff_vvc_pred_v_16_neon;
        c->intra.pred_h         = ff_vvc_pred_h_16_neon;
        c->intra.pred_dc        = ff_vvc_pred_dc_16_neon;
        c->intra.pred_planar    = ff_vvc_pred_planar_16_neon;
        c->intra.pred_mip       = vvc_pred_mip_12_neon;
        c->intra.pred_angular_v = vvc_pred_angular_v_12_neon;
        c->intra.pred_angular_h = vvc_pred_angular_h_12_neon;
        if (have_sme2(cpu_flags) && have_sme_i16i64(cpu_flags)) {
            c->alf.filter[LUMA] = alf_filter_luma_12_sme2;
        }
    }

    c->inter.sad = ff_vvc_sad_neon;
}
