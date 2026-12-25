/*
 * AArch64 NEON optimized functions for FFV1 encoder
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
#include "libavutil/aarch64/cpu.h"
#include "libavcodec/ffv1encdsp.h"

#define DECL_ROW_PRED_CTX_NEON(SUFFIX, DIFF_T, SAMPLE_T)                       \
void ff_ffv1_row_pred_ctx_##SUFFIX##_0_neon(int16_t *ctx_buf, DIFF_T *diff_buf, \
                                            const SAMPLE_T *src, const SAMPLE_T *last, \
                                            const SAMPLE_T *last2, int w, int bits);   \
void ff_ffv1_row_pred_ctx_##SUFFIX##_1_neon(int16_t *ctx_buf, DIFF_T *diff_buf, \
                                            const SAMPLE_T *src, const SAMPLE_T *last, \
                                            const SAMPLE_T *last2, int w, int bits);   \
void ff_ffv1_row_pred_ctx_##SUFFIX##_2_neon(int16_t *ctx_buf, DIFF_T *diff_buf, \
                                            const SAMPLE_T *src, const SAMPLE_T *last, \
                                            const SAMPLE_T *last2, int w, int bits);   \
void ff_ffv1_row_pred_ctx_##SUFFIX##_3_neon(int16_t *ctx_buf, DIFF_T *diff_buf, \
                                            const SAMPLE_T *src, const SAMPLE_T *last, \
                                            const SAMPLE_T *last2, int w, int bits);   \
void ff_ffv1_row_pred_ctx_##SUFFIX##_4_neon(int16_t *ctx_buf, DIFF_T *diff_buf, \
                                            const SAMPLE_T *src, const SAMPLE_T *last, \
                                            const SAMPLE_T *last2, int w, int bits);   \
void ff_ffv1_row_pred_ctx_##SUFFIX##_5_neon(int16_t *ctx_buf, DIFF_T *diff_buf, \
                                            const SAMPLE_T *src, const SAMPLE_T *last, \
                                            const SAMPLE_T *last2, int w, int bits);

DECL_ROW_PRED_CTX_NEON(16,      int16_t, int16_t)
DECL_ROW_PRED_CTX_NEON(16_wide, int16_t, int16_t)
DECL_ROW_PRED_CTX_NEON(32,      int32_t, int32_t)

void ff_ffv1_load_line_8_neon(int16_t *dst, const uint8_t *src, int w);
void ff_ffv1_load_line_16_shift_neon(int16_t *dst, const uint16_t *src, int w, int shift);
void ff_ffv1_rgb_rct_bgr0_16_neon(int16_t *dst_g, int16_t *dst_b, int16_t *dst_r,
                                  int16_t *dst_a, const uint8_t *src, int w,
                                  int by, int ry, int offset);
void ff_ffv1_rgb_rct_planar_16_neon(int16_t *dst_g, int16_t *dst_b, int16_t *dst_r,
                                    const uint16_t *src_g, const uint16_t *src_b,
                                    const uint16_t *src_r, int w,
                                    int by, int ry, int offset);
void ff_ffv1_rgb_rct_planar_32_neon(int32_t *dst_g, int32_t *dst_b, int32_t *dst_r,
                                    const uint16_t *src_g, const uint16_t *src_b,
                                    const uint16_t *src_r, int w,
                                    int by, int ry, int offset);
void ff_ffv1_rgb_rct_rgb48_32_neon(int32_t *dst_g, int32_t *dst_b, int32_t *dst_r,
                                   const uint16_t *src, int w,
                                   int by, int ry, int offset);
void ff_ffv1_rgb_rct_rgba64_32_neon(int32_t *dst_g, int32_t *dst_b, int32_t *dst_r,
                                    int32_t *dst_a, const uint16_t *src, int w,
                                    int by, int ry, int offset);
void ff_ffv1_rct_search_line_neon(int32_t stat[15], const int32_t *bg,
                                  const int32_t *bb, const int32_t *br, int w);
void ff_ffv1_encode_line_ac_16_neon(RangeCoder *c, uint8_t (*state)[32],
                                    const int16_t *ctx_buf, const int16_t *diff_buf, int w);
void ff_ffv1_encode_line_ac_32_neon(RangeCoder *c, uint8_t (*state)[32],
                                    const int16_t *ctx_buf, const int32_t *diff_buf, int w);

av_cold void ff_ffv1encdsp_init_aarch64(FFV1EncDSPContext *dsp)
{
    int cpu_flags = av_get_cpu_flags();

    if (have_neon(cpu_flags)) {
        dsp->row_pred_ctx_16[FFV1_QT_8BIT_CTX0]        = ff_ffv1_row_pred_ctx_16_0_neon;
        dsp->row_pred_ctx_16[FFV1_QT_8BIT_CTX1]        = ff_ffv1_row_pred_ctx_16_1_neon;
        dsp->row_pred_ctx_16[FFV1_QT_GT8BIT_CTX0]      = ff_ffv1_row_pred_ctx_16_2_neon;
        dsp->row_pred_ctx_16[FFV1_QT_GT8BIT_CTX1]      = ff_ffv1_row_pred_ctx_16_3_neon;
        dsp->row_pred_ctx_16[FFV1_QT_8BIT_CTX2]        = ff_ffv1_row_pred_ctx_16_4_neon;
        dsp->row_pred_ctx_16[FFV1_QT_GT8BIT_CTX2]      = ff_ffv1_row_pred_ctx_16_5_neon;

        dsp->row_pred_ctx_16_wide[FFV1_QT_8BIT_CTX0]   = ff_ffv1_row_pred_ctx_16_wide_0_neon;
        dsp->row_pred_ctx_16_wide[FFV1_QT_8BIT_CTX1]   = ff_ffv1_row_pred_ctx_16_wide_1_neon;
        dsp->row_pred_ctx_16_wide[FFV1_QT_GT8BIT_CTX0] = ff_ffv1_row_pred_ctx_16_wide_2_neon;
        dsp->row_pred_ctx_16_wide[FFV1_QT_GT8BIT_CTX1] = ff_ffv1_row_pred_ctx_16_wide_3_neon;
        dsp->row_pred_ctx_16_wide[FFV1_QT_8BIT_CTX2]   = ff_ffv1_row_pred_ctx_16_wide_4_neon;
        dsp->row_pred_ctx_16_wide[FFV1_QT_GT8BIT_CTX2] = ff_ffv1_row_pred_ctx_16_wide_5_neon;

        dsp->row_pred_ctx_32[FFV1_QT_8BIT_CTX0]        = ff_ffv1_row_pred_ctx_32_0_neon;
        dsp->row_pred_ctx_32[FFV1_QT_8BIT_CTX1]        = ff_ffv1_row_pred_ctx_32_1_neon;
        dsp->row_pred_ctx_32[FFV1_QT_GT8BIT_CTX0]      = ff_ffv1_row_pred_ctx_32_2_neon;
        dsp->row_pred_ctx_32[FFV1_QT_GT8BIT_CTX1]      = ff_ffv1_row_pred_ctx_32_3_neon;
        dsp->row_pred_ctx_32[FFV1_QT_8BIT_CTX2]        = ff_ffv1_row_pred_ctx_32_4_neon;
        dsp->row_pred_ctx_32[FFV1_QT_GT8BIT_CTX2]      = ff_ffv1_row_pred_ctx_32_5_neon;

        dsp->load_line_8        = ff_ffv1_load_line_8_neon;
        dsp->load_line_16_shift = ff_ffv1_load_line_16_shift_neon;

#if !HAVE_BIGENDIAN
        dsp->rgb_rct_bgr0_16    = ff_ffv1_rgb_rct_bgr0_16_neon;
#endif
        dsp->rgb_rct_planar_16  = ff_ffv1_rgb_rct_planar_16_neon;
        dsp->rgb_rct_planar_32  = ff_ffv1_rgb_rct_planar_32_neon;
        dsp->rgb_rct_rgb48_32   = ff_ffv1_rgb_rct_rgb48_32_neon;
        dsp->rgb_rct_rgba64_32  = ff_ffv1_rgb_rct_rgba64_32_neon;
        dsp->rct_search_line    = ff_ffv1_rct_search_line_neon;

        dsp->encode_line_ac_16  = ff_ffv1_encode_line_ac_16_neon;
        dsp->encode_line_ac_32  = ff_ffv1_encode_line_ac_32_neon;
    }
}
