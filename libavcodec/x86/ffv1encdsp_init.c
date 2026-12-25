/*
 * x86 optimized functions for FFV1 encoder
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

#include "config.h"
#include "libavutil/attributes.h"
#include "libavutil/x86/cpu.h"
#include "libavcodec/ffv1encdsp.h"

#if ARCH_X86_64

#define DECL_ROW_PRED_CTX(SUFFIX, DIFF_T, SAMPLE_T, OPT)                       \
void ff_ffv1_row_pred_ctx_##SUFFIX##_0_##OPT(int16_t *ctx_buf, DIFF_T *diff_buf, \
                                             const SAMPLE_T *src, const SAMPLE_T *last, \
                                             const SAMPLE_T *last2, int w, int bits);   \
void ff_ffv1_row_pred_ctx_##SUFFIX##_1_##OPT(int16_t *ctx_buf, DIFF_T *diff_buf, \
                                             const SAMPLE_T *src, const SAMPLE_T *last, \
                                             const SAMPLE_T *last2, int w, int bits);   \
void ff_ffv1_row_pred_ctx_##SUFFIX##_2_##OPT(int16_t *ctx_buf, DIFF_T *diff_buf, \
                                             const SAMPLE_T *src, const SAMPLE_T *last, \
                                             const SAMPLE_T *last2, int w, int bits);   \
void ff_ffv1_row_pred_ctx_##SUFFIX##_3_##OPT(int16_t *ctx_buf, DIFF_T *diff_buf, \
                                             const SAMPLE_T *src, const SAMPLE_T *last, \
                                             const SAMPLE_T *last2, int w, int bits);   \
void ff_ffv1_row_pred_ctx_##SUFFIX##_4_##OPT(int16_t *ctx_buf, DIFF_T *diff_buf, \
                                             const SAMPLE_T *src, const SAMPLE_T *last, \
                                             const SAMPLE_T *last2, int w, int bits);   \
void ff_ffv1_row_pred_ctx_##SUFFIX##_5_##OPT(int16_t *ctx_buf, DIFF_T *diff_buf, \
                                             const SAMPLE_T *src, const SAMPLE_T *last, \
                                             const SAMPLE_T *last2, int w, int bits);

void ff_ffv1_encode_line_ac_16_sse2(RangeCoder *c, uint8_t (*state)[32],
                                    const int16_t *ctx_buf, const int16_t *diff_buf, int w);
void ff_ffv1_encode_line_ac_32_sse2(RangeCoder *c, uint8_t (*state)[32],
                                    const int16_t *ctx_buf, const int32_t *diff_buf, int w);

#if HAVE_AVX2_EXTERNAL
DECL_ROW_PRED_CTX(16,      int16_t, int16_t, avx2)
DECL_ROW_PRED_CTX(16_wide, int16_t, int16_t, avx2)
DECL_ROW_PRED_CTX(32,      int32_t, int32_t, avx2)

void ff_ffv1_load_line_8_avx2(int16_t *dst, const uint8_t *src, int w);
void ff_ffv1_load_line_16_shift_avx2(int16_t *dst, const uint16_t *src, int w, int shift);
void ff_ffv1_rgb_rct_bgr0_16_avx2(int16_t *dst_g, int16_t *dst_b, int16_t *dst_r,
                                  int16_t *dst_a, const uint8_t *src, int w,
                                  int by, int ry, int offset);
void ff_ffv1_rgb_rct_planar_16_avx2(int16_t *dst_g, int16_t *dst_b, int16_t *dst_r,
                                    const uint16_t *src_g, const uint16_t *src_b,
                                    const uint16_t *src_r, int w,
                                    int by, int ry, int offset);
void ff_ffv1_rgb_rct_planar_32_avx2(int32_t *dst_g, int32_t *dst_b, int32_t *dst_r,
                                    const uint16_t *src_g, const uint16_t *src_b,
                                    const uint16_t *src_r, int w,
                                    int by, int ry, int offset);
void ff_ffv1_rgb_rct_rgb48_32_avx2(int32_t *dst_g, int32_t *dst_b, int32_t *dst_r,
                                   const uint16_t *src, int w,
                                   int by, int ry, int offset);
void ff_ffv1_rgb_rct_rgba64_32_avx2(int32_t *dst_g, int32_t *dst_b, int32_t *dst_r,
                                    int32_t *dst_a, const uint16_t *src, int w,
                                    int by, int ry, int offset);
void ff_ffv1_rct_search_line_avx2(int32_t stat[15], const int32_t *bg,
                                  const int32_t *bb, const int32_t *br, int w);
#endif

#if HAVE_AVX512_EXTERNAL
DECL_ROW_PRED_CTX(16,      int16_t, int16_t, avx512)
DECL_ROW_PRED_CTX(16_wide, int16_t, int16_t, avx512)
DECL_ROW_PRED_CTX(32,      int32_t, int32_t, avx512)

void ff_ffv1_load_line_8_avx512(int16_t *dst, const uint8_t *src, int w);
void ff_ffv1_load_line_16_shift_avx512(int16_t *dst, const uint16_t *src, int w, int shift);
#endif

#endif /* ARCH_X86_64 */

av_cold void ff_ffv1encdsp_init_x86(FFV1EncDSPContext *dsp)
{
#if ARCH_X86_64
    int cpu_flags = av_get_cpu_flags();

    if (EXTERNAL_SSE2(cpu_flags)) {
        dsp->encode_line_ac_16 = ff_ffv1_encode_line_ac_16_sse2;
        dsp->encode_line_ac_32 = ff_ffv1_encode_line_ac_32_sse2;
    }

#if HAVE_AVX2_EXTERNAL
    if (EXTERNAL_AVX2_FAST(cpu_flags)) {
        dsp->row_pred_ctx_16[FFV1_QT_8BIT_CTX0]        = ff_ffv1_row_pred_ctx_16_0_avx2;
        dsp->row_pred_ctx_16[FFV1_QT_8BIT_CTX1]        = ff_ffv1_row_pred_ctx_16_1_avx2;
        dsp->row_pred_ctx_16[FFV1_QT_GT8BIT_CTX0]      = ff_ffv1_row_pred_ctx_16_2_avx2;
        dsp->row_pred_ctx_16[FFV1_QT_GT8BIT_CTX1]      = ff_ffv1_row_pred_ctx_16_3_avx2;
        dsp->row_pred_ctx_16[FFV1_QT_8BIT_CTX2]        = ff_ffv1_row_pred_ctx_16_4_avx2;
        dsp->row_pred_ctx_16[FFV1_QT_GT8BIT_CTX2]      = ff_ffv1_row_pred_ctx_16_5_avx2;

        dsp->row_pred_ctx_16_wide[FFV1_QT_8BIT_CTX0]   = ff_ffv1_row_pred_ctx_16_wide_0_avx2;
        dsp->row_pred_ctx_16_wide[FFV1_QT_8BIT_CTX1]   = ff_ffv1_row_pred_ctx_16_wide_1_avx2;
        dsp->row_pred_ctx_16_wide[FFV1_QT_GT8BIT_CTX0] = ff_ffv1_row_pred_ctx_16_wide_2_avx2;
        dsp->row_pred_ctx_16_wide[FFV1_QT_GT8BIT_CTX1] = ff_ffv1_row_pred_ctx_16_wide_3_avx2;
        dsp->row_pred_ctx_16_wide[FFV1_QT_8BIT_CTX2]   = ff_ffv1_row_pred_ctx_16_wide_4_avx2;
        dsp->row_pred_ctx_16_wide[FFV1_QT_GT8BIT_CTX2] = ff_ffv1_row_pred_ctx_16_wide_5_avx2;

        dsp->row_pred_ctx_32[FFV1_QT_8BIT_CTX0]        = ff_ffv1_row_pred_ctx_32_0_avx2;
        dsp->row_pred_ctx_32[FFV1_QT_8BIT_CTX1]        = ff_ffv1_row_pred_ctx_32_1_avx2;
        dsp->row_pred_ctx_32[FFV1_QT_GT8BIT_CTX0]      = ff_ffv1_row_pred_ctx_32_2_avx2;
        dsp->row_pred_ctx_32[FFV1_QT_GT8BIT_CTX1]      = ff_ffv1_row_pred_ctx_32_3_avx2;
        dsp->row_pred_ctx_32[FFV1_QT_8BIT_CTX2]        = ff_ffv1_row_pred_ctx_32_4_avx2;
        dsp->row_pred_ctx_32[FFV1_QT_GT8BIT_CTX2]      = ff_ffv1_row_pred_ctx_32_5_avx2;

        dsp->load_line_8        = ff_ffv1_load_line_8_avx2;
        dsp->load_line_16_shift = ff_ffv1_load_line_16_shift_avx2;

        dsp->rgb_rct_bgr0_16    = ff_ffv1_rgb_rct_bgr0_16_avx2;
        dsp->rgb_rct_planar_16  = ff_ffv1_rgb_rct_planar_16_avx2;
        dsp->rgb_rct_planar_32  = ff_ffv1_rgb_rct_planar_32_avx2;
        dsp->rgb_rct_rgb48_32   = ff_ffv1_rgb_rct_rgb48_32_avx2;
        dsp->rgb_rct_rgba64_32  = ff_ffv1_rgb_rct_rgba64_32_avx2;
        dsp->rct_search_line    = ff_ffv1_rct_search_line_avx2;
    }
#endif

#if HAVE_AVX512_EXTERNAL
    if (EXTERNAL_AVX512(cpu_flags)) {
        dsp->row_pred_ctx_16[FFV1_QT_8BIT_CTX0]        = ff_ffv1_row_pred_ctx_16_0_avx512;
        dsp->row_pred_ctx_16[FFV1_QT_8BIT_CTX1]        = ff_ffv1_row_pred_ctx_16_1_avx512;
        dsp->row_pred_ctx_16[FFV1_QT_GT8BIT_CTX0]      = ff_ffv1_row_pred_ctx_16_2_avx512;
        dsp->row_pred_ctx_16[FFV1_QT_GT8BIT_CTX1]      = ff_ffv1_row_pred_ctx_16_3_avx512;
        dsp->row_pred_ctx_16[FFV1_QT_8BIT_CTX2]        = ff_ffv1_row_pred_ctx_16_4_avx512;
        dsp->row_pred_ctx_16[FFV1_QT_GT8BIT_CTX2]      = ff_ffv1_row_pred_ctx_16_5_avx512;

        dsp->row_pred_ctx_16_wide[FFV1_QT_8BIT_CTX0]   = ff_ffv1_row_pred_ctx_16_wide_0_avx512;
        dsp->row_pred_ctx_16_wide[FFV1_QT_8BIT_CTX1]   = ff_ffv1_row_pred_ctx_16_wide_1_avx512;
        dsp->row_pred_ctx_16_wide[FFV1_QT_GT8BIT_CTX0] = ff_ffv1_row_pred_ctx_16_wide_2_avx512;
        dsp->row_pred_ctx_16_wide[FFV1_QT_GT8BIT_CTX1] = ff_ffv1_row_pred_ctx_16_wide_3_avx512;
        dsp->row_pred_ctx_16_wide[FFV1_QT_8BIT_CTX2]   = ff_ffv1_row_pred_ctx_16_wide_4_avx512;
        dsp->row_pred_ctx_16_wide[FFV1_QT_GT8BIT_CTX2] = ff_ffv1_row_pred_ctx_16_wide_5_avx512;

        dsp->row_pred_ctx_32[FFV1_QT_8BIT_CTX0]        = ff_ffv1_row_pred_ctx_32_0_avx512;
        dsp->row_pred_ctx_32[FFV1_QT_8BIT_CTX1]        = ff_ffv1_row_pred_ctx_32_1_avx512;
        dsp->row_pred_ctx_32[FFV1_QT_GT8BIT_CTX0]      = ff_ffv1_row_pred_ctx_32_2_avx512;
        dsp->row_pred_ctx_32[FFV1_QT_GT8BIT_CTX1]      = ff_ffv1_row_pred_ctx_32_3_avx512;
        dsp->row_pred_ctx_32[FFV1_QT_8BIT_CTX2]        = ff_ffv1_row_pred_ctx_32_4_avx512;
        dsp->row_pred_ctx_32[FFV1_QT_GT8BIT_CTX2]      = ff_ffv1_row_pred_ctx_32_5_avx512;

        dsp->load_line_8        = ff_ffv1_load_line_8_avx512;
        dsp->load_line_16_shift = ff_ffv1_load_line_16_shift_avx512;
    }
#endif
#endif /* ARCH_X86_64 */
}
