/*
 * FFV1 encoder DSP functions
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

#ifndef AVCODEC_FFV1ENCDSP_H
#define AVCODEC_FFV1ENCDSP_H

#include <stdint.h>

#include "libavutil/attributes.h"
#include "rangecoder.h"

/* Standard FFV1 encoder quantization table modes for zero-gather SIMD dispatch.
 * FFV1_QT_CUSTOM (-1) triggers the generic scalar table lookup fallback. */
enum FFV1QuantMode {
    FFV1_QT_CUSTOM      = -1,
    FFV1_QT_8BIT_CTX0   =  0, /* quant11: q0 + 11*q1 + 121*q2 */
    FFV1_QT_8BIT_CTX1   =  1, /* quant11/quant5: q0 + 11*q1 + 121*(q2 + 5*q3 + 25*q4) */
    FFV1_QT_GT8BIT_CTX0 =  2, /* quant9_10bit: q0 + 9*q1 + 81*q2 */
    FFV1_QT_GT8BIT_CTX1 =  3, /* quant9_10bit/quant5_10bit: q0 + 9*q1 + 81*(q2 + 5*q3 + 25*q4) */
    FFV1_QT_8BIT_CTX2   =  4, /* quant5: q0 + 5*q1 */
    FFV1_QT_GT8BIT_CTX2 =  5, /* quant5_10bit: q0 + 5*q1 */
    FFV1_QT_NB          =  6,
};

typedef struct FFV1EncDSPContext {
    /**
     * Whole-row median3 prediction, zero-gather context quantization,
     * branchless sign canonicalization, and fold() for int16_t samples
     * with bits <= 14 (samples in [0 .. 16383], zero int16_t overflow).
     */
    void (*row_pred_ctx_16[FFV1_QT_NB])(int16_t *ctx_buf, int16_t *diff_buf,
                                        const int16_t *src, const int16_t *last,
                                        const int16_t *last2, int w, int bits);

    /**
     * Same as row_pred_ctx_16, but widens L/T/LT to int32_t for median3
     * to prevent overflow for 15-bit and 16-bit int16_t samples.
     */
    void (*row_pred_ctx_16_wide[FFV1_QT_NB])(int16_t *ctx_buf, int16_t *diff_buf,
                                             const int16_t *src, const int16_t *last,
                                             const int16_t *last2, int w, int bits);

    /**
     * Whole-row prediction, context quantization, sign canonicalization,
     * and fold() for int32_t samples (RGB48/RGBA64/GBRP16/Bayer/Float32).
     */
    void (*row_pred_ctx_32[FFV1_QT_NB])(int16_t *ctx_buf, int32_t *diff_buf,
                                        const int32_t *src, const int32_t *last,
                                        const int32_t *last2, int w, int bits);

    /**
     * Widen a contiguous row of uint8_t pixels to int16_t.
     */
    void (*load_line_8)(int16_t *dst, const uint8_t *src, int w);

    /**
     * Right-shift a contiguous row of uint16_t pixels into int16_t.
     */
    void (*load_line_16_shift)(int16_t *dst, const uint16_t *src, int w, int shift);

    /**
     * Deinterleave packed 8-bit BGR0/BGRA (uint32_t LE: B,G,R,A) and apply forward RCT.
     * dst_a may be NULL when alpha is not encoded.
     */
    void (*rgb_rct_bgr0_16)(int16_t *dst_g, int16_t *dst_b, int16_t *dst_r,
                            int16_t *dst_a, const uint8_t *src, int w,
                            int by, int ry, int offset);

    /**
     * Apply forward RCT to planar 16-bit inputs (<= 14-bit) into int16_t sample buffers.
     */
    void (*rgb_rct_planar_16)(int16_t *dst_g, int16_t *dst_b, int16_t *dst_r,
                              const uint16_t *src_g, const uint16_t *src_b,
                              const uint16_t *src_r, int w,
                              int by, int ry, int offset);

    /**
     * Apply forward RCT to planar 16-bit inputs into int32_t sample buffers.
     */
    void (*rgb_rct_planar_32)(int32_t *dst_g, int32_t *dst_b, int32_t *dst_r,
                              const uint16_t *src_g, const uint16_t *src_b,
                              const uint16_t *src_r, int w,
                              int by, int ry, int offset);

    /**
     * Deinterleave packed RGB48 (uint16_t R,G,B) and apply forward RCT into int32_t.
     */
    void (*rgb_rct_rgb48_32)(int32_t *dst_g, int32_t *dst_b, int32_t *dst_r,
                             const uint16_t *src, int w,
                             int by, int ry, int offset);

    /**
     * Deinterleave packed RGBA64 (uint16_t R,G,B,A) and apply forward RCT into int32_t.
     */
    void (*rgb_rct_rgba64_32)(int32_t *dst_g, int32_t *dst_b, int32_t *dst_r,
                              int32_t *dst_a, const uint16_t *src, int w,
                              int by, int ry, int offset);

    /**
     * Accumulate L1 scores for all 15 FFV1 v4 RCT (ry, by) candidates over one row.
     */
    void (*rct_search_line)(int32_t stat[15], const int32_t *bg,
                            const int32_t *bb, const int32_t *br, int w);

    /**
     * Range-code a precomputed row of (ctx_buf[x], diff_buf[x]) symbols (non-pass1).
     */
    void (*encode_line_ac_16)(RangeCoder *c, uint8_t (*state)[32],
                              const int16_t *ctx_buf, const int16_t *diff_buf, int w);

    void (*encode_line_ac_32)(RangeCoder *c, uint8_t (*state)[32],
                              const int16_t *ctx_buf, const int32_t *diff_buf, int w);
} FFV1EncDSPContext;

int ff_ffv1_detect_quant_mode(const int16_t quant_table[5][256]);

av_cold void ff_ffv1encdsp_init(FFV1EncDSPContext *dsp);
av_cold void ff_ffv1encdsp_init_x86(FFV1EncDSPContext *dsp);
av_cold void ff_ffv1encdsp_init_aarch64(FFV1EncDSPContext *dsp);

#endif /* AVCODEC_FFV1ENCDSP_H */
