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

#include <stddef.h>
#include <stdint.h>

#include "config.h"
#include "libavutil/attributes.h"
#include "libavutil/common.h"
#include "libavutil/intmath.h"
#include "mathops.h"
#include "rangecoder.h"
#include "ffv1encdsp.h"

_Static_assert(offsetof(RangeCoder, low)               == 0,   "RangeCoder.low offset mismatch");
_Static_assert(offsetof(RangeCoder, range)             == 4,   "RangeCoder.range offset mismatch");
_Static_assert(offsetof(RangeCoder, outstanding_count) == 8,   "RangeCoder.outstanding_count offset mismatch");
_Static_assert(offsetof(RangeCoder, outstanding_byte)  == 12,  "RangeCoder.outstanding_byte offset mismatch");
_Static_assert(offsetof(RangeCoder, zero_state)        == 16,  "RangeCoder.zero_state offset mismatch");
_Static_assert(offsetof(RangeCoder, one_state)         == 272, "RangeCoder.one_state offset mismatch");
#if ARCH_X86_64 || ARCH_AARCH64
_Static_assert(offsetof(RangeCoder, bytestream)        == 536, "RangeCoder.bytestream offset mismatch");
#endif

static inline int quant11_scalar(int d)
{
    int8_t s = (int8_t)d;
    int a = s < 0 ? -(int)s : (int)s;
    int q = (a >= 1) + (a >= 2) + (a >= 5) + (a >= 12) + (a >= 35);
    return s < 0 ? -q : q;
}

static inline int quant5_scalar(int d)
{
    int8_t s = (int8_t)d;
    int a = s < 0 ? -(int)s : (int)s;
    int q = (a >= 1) + (a >= 4);
    return s < 0 ? -q : q;
}

static inline int quant9_10bit_scalar(int d)
{
    int8_t s = (int8_t)d;
    int a = s < 0 ? -(int)s : (int)s;
    int q = (a >= 5) + (a >= 13) + (a >= 27) + (a >= 56);
    return s < 0 ? -q : q;
}

static inline int quant5_10bit_scalar(int d)
{
    int8_t s = (int8_t)d;
    int a = s < 0 ? -(int)s : (int)s;
    int q = (a >= 11) + (a >= 50);
    return s < 0 ? -q : q;
}

int ff_ffv1_detect_quant_mode(const int16_t quant_table[5][256])
{
    int match[FFV1_QT_NB] = { 1, 1, 1, 1, 1, 1 };

    for (int i = 0; i < 256; i++) {
        int q11   = quant11_scalar(i);
        int q5    = quant5_scalar(i);
        int q9_10 = quant9_10bit_scalar(i);
        int q5_10 = quant5_10bit_scalar(i);

        int16_t t0 = quant_table[0][i];
        int16_t t1 = quant_table[1][i];
        int16_t t2 = quant_table[2][i];
        int16_t t3 = quant_table[3][i];
        int16_t t4 = quant_table[4][i];

        if (t0 != q11 || t1 != 11 * q11 || t2 != 121 * q11 || t3 != 0 || t4 != 0)
            match[FFV1_QT_8BIT_CTX0] = 0;
        if (t0 != q11 || t1 != 11 * q11 || t2 != 121 * q5 || t3 != 605 * q5 || t4 != 3025 * q5)
            match[FFV1_QT_8BIT_CTX1] = 0;
        if (t0 != q9_10 || t1 != 9 * q9_10 || t2 != 81 * q9_10 || t3 != 0 || t4 != 0)
            match[FFV1_QT_GT8BIT_CTX0] = 0;
        if (t0 != q9_10 || t1 != 9 * q9_10 || t2 != 81 * q5_10 || t3 != 405 * q5_10 || t4 != 2025 * q5_10)
            match[FFV1_QT_GT8BIT_CTX1] = 0;
        if (t0 != q5 || t1 != 5 * q5 || t2 != 0 || t3 != 0 || t4 != 0)
            match[FFV1_QT_8BIT_CTX2] = 0;
        if (t0 != q5_10 || t1 != 5 * q5_10 || t2 != 0 || t3 != 0 || t4 != 0)
            match[FFV1_QT_GT8BIT_CTX2] = 0;
    }

    for (int m = 0; m < FFV1_QT_NB; m++) {
        if (match[m])
            return m;
    }
    return FFV1_QT_CUSTOM;
}

static inline int fold_scalar(int diff, int bits)
{
    if (bits == 8)
        return (int8_t)diff;
    return sign_extend(diff, bits);
}

#define DEFINE_ROW_PRED_CTX_C(SUFFIX, SAMPLE_T, DIFF_T, MODE, EXPR)              \
static void row_pred_ctx_##SUFFIX##_##MODE##_c(int16_t *ctx_buf,                 \
                                               DIFF_T *diff_buf,                 \
                                               const SAMPLE_T *src,              \
                                               const SAMPLE_T *last,             \
                                               const SAMPLE_T *last2,            \
                                               int w, int bits)                  \
{                                                                                \
    for (int x = 0; x < w; x++) {                                                \
        const int LT = last[x - 1];                                              \
        const int T  = last[x];                                                  \
        const int RT = last[x + 1];                                              \
        const int L  = src[x - 1];                                               \
        int pred = mid_pred(L, L + T - LT, T);                                   \
        int diff = src[x] - pred;                                                \
        int ctx  = (EXPR);                                                       \
        (void)RT;                                                                \
        (void)last2;                                                             \
        if (ctx < 0) {                                                           \
            ctx  = -ctx;                                                         \
            diff = -diff;                                                        \
        }                                                                        \
        ctx_buf[x]  = (int16_t)ctx;                                              \
        diff_buf[x] = (DIFF_T)fold_scalar(diff, bits);                           \
    }                                                                            \
}

#define CTX_EXPR_0 (quant11_scalar(L - LT) + 11 * quant11_scalar(LT - T) +       \
                    121 * quant11_scalar(T - RT))
#define CTX_EXPR_1 (quant11_scalar(L - LT) + 11 * quant11_scalar(LT - T) +       \
                    121 * quant5_scalar(T - RT) + 605 * quant5_scalar(src[x - 2] - L) + \
                    3025 * quant5_scalar(last2[x] - T))
#define CTX_EXPR_2 (quant9_10bit_scalar(L - LT) + 9 * quant9_10bit_scalar(LT - T) + \
                    81 * quant9_10bit_scalar(T - RT))
#define CTX_EXPR_3 (quant9_10bit_scalar(L - LT) + 9 * quant9_10bit_scalar(LT - T) + \
                    81 * quant5_10bit_scalar(T - RT) + 405 * quant5_10bit_scalar(src[x - 2] - L) + \
                    2025 * quant5_10bit_scalar(last2[x] - T))
#define CTX_EXPR_4 (quant5_scalar(L - LT) + 5 * quant5_scalar(LT - T))
#define CTX_EXPR_5 (quant5_10bit_scalar(L - LT) + 5 * quant5_10bit_scalar(LT - T))

DEFINE_ROW_PRED_CTX_C(16, int16_t, int16_t, 0, CTX_EXPR_0)
DEFINE_ROW_PRED_CTX_C(16, int16_t, int16_t, 1, CTX_EXPR_1)
DEFINE_ROW_PRED_CTX_C(16, int16_t, int16_t, 2, CTX_EXPR_2)
DEFINE_ROW_PRED_CTX_C(16, int16_t, int16_t, 3, CTX_EXPR_3)
DEFINE_ROW_PRED_CTX_C(16, int16_t, int16_t, 4, CTX_EXPR_4)
DEFINE_ROW_PRED_CTX_C(16, int16_t, int16_t, 5, CTX_EXPR_5)

DEFINE_ROW_PRED_CTX_C(32, int32_t, int32_t, 0, CTX_EXPR_0)
DEFINE_ROW_PRED_CTX_C(32, int32_t, int32_t, 1, CTX_EXPR_1)
DEFINE_ROW_PRED_CTX_C(32, int32_t, int32_t, 2, CTX_EXPR_2)
DEFINE_ROW_PRED_CTX_C(32, int32_t, int32_t, 3, CTX_EXPR_3)
DEFINE_ROW_PRED_CTX_C(32, int32_t, int32_t, 4, CTX_EXPR_4)
DEFINE_ROW_PRED_CTX_C(32, int32_t, int32_t, 5, CTX_EXPR_5)

static void load_line_8_c(int16_t *dst, const uint8_t *src, int w)
{
    for (int x = 0; x < w; x++)
        dst[x] = src[x];
}

static void load_line_16_shift_c(int16_t *dst, const uint16_t *src, int w, int shift)
{
    for (int x = 0; x < w; x++)
        dst[x] = src[x] >> shift;
}

static void rgb_rct_bgr0_16_c(int16_t *dst_g, int16_t *dst_b, int16_t *dst_r,
                              int16_t *dst_a, const uint8_t *src, int w,
                              int by, int ry, int offset)
{
    const uint32_t *src32 = (const uint32_t *)src;
    for (int x = 0; x < w; x++) {
        unsigned v = src32[x];
        int b =  v        & 0xFF;
        int g = (v >>  8) & 0xFF;
        int r = (v >> 16) & 0xFF;
        int a =  v >> 24;

        b -= g;
        r -= g;
        g += (b * by + r * ry) >> 2;
        b += offset;
        r += offset;

        dst_g[x] = (int16_t)g;
        dst_b[x] = (int16_t)b;
        dst_r[x] = (int16_t)r;
        if (dst_a)
            dst_a[x] = (int16_t)a;
    }
}

static void rgb_rct_planar_16_c(int16_t *dst_g, int16_t *dst_b, int16_t *dst_r,
                                const uint16_t *src_g, const uint16_t *src_b,
                                const uint16_t *src_r, int w,
                                int by, int ry, int offset)
{
    for (int x = 0; x < w; x++) {
        int g = src_g[x];
        int b = src_b[x];
        int r = src_r[x];

        b -= g;
        r -= g;
        g += (b * by + r * ry) >> 2;
        b += offset;
        r += offset;

        dst_g[x] = (int16_t)g;
        dst_b[x] = (int16_t)b;
        dst_r[x] = (int16_t)r;
    }
}

static void rgb_rct_planar_32_c(int32_t *dst_g, int32_t *dst_b, int32_t *dst_r,
                                const uint16_t *src_g, const uint16_t *src_b,
                                const uint16_t *src_r, int w,
                                int by, int ry, int offset)
{
    for (int x = 0; x < w; x++) {
        int g = src_g[x];
        int b = src_b[x];
        int r = src_r[x];

        b -= g;
        r -= g;
        g += (b * by + r * ry) >> 2;
        b += offset;
        r += offset;

        dst_g[x] = g;
        dst_b[x] = b;
        dst_r[x] = r;
    }
}

static void rgb_rct_rgb48_32_c(int32_t *dst_g, int32_t *dst_b, int32_t *dst_r,
                               const uint16_t *src, int w,
                               int by, int ry, int offset)
{
    for (int x = 0; x < w; x++) {
        int r = src[3 * x + 0];
        int g = src[3 * x + 1];
        int b = src[3 * x + 2];

        b -= g;
        r -= g;
        g += (b * by + r * ry) >> 2;
        b += offset;
        r += offset;

        dst_g[x] = g;
        dst_b[x] = b;
        dst_r[x] = r;
    }
}

static void rgb_rct_rgba64_32_c(int32_t *dst_g, int32_t *dst_b, int32_t *dst_r,
                                int32_t *dst_a, const uint16_t *src, int w,
                                int by, int ry, int offset)
{
    for (int x = 0; x < w; x++) {
        int r = src[4 * x + 0];
        int g = src[4 * x + 1];
        int b = src[4 * x + 2];
        int a = src[4 * x + 3];

        b -= g;
        r -= g;
        g += (b * by + r * ry) >> 2;
        b += offset;
        r += offset;

        dst_g[x] = g;
        dst_b[x] = b;
        dst_r[x] = r;
        if (dst_a)
            dst_a[x] = a;
    }
}

static void rct_search_line_c(int32_t stat[15], const int32_t *bg,
                              const int32_t *bb, const int32_t *br, int w)
{
    static const int8_t rct_y_coeff[15][2] = {
        {0, 0}, {1, 1}, {2, 2}, {0, 2}, {2, 0}, {4, 0}, {0, 4},
        {0, 3}, {3, 0}, {3, 1}, {1, 3}, {1, 2}, {2, 1}, {0, 1}, {1, 0},
    };
    int32_t s[15];

    for (int i = 0; i < 15; i++)
        s[i] = stat[i];

    for (int x = 0; x < w; x++) {
        int g = bg[x];
        int b = bb[x];
        int r = br[x];
        for (int i = 0; i < 15; i++)
            s[i] += FFABS(g + ((r * rct_y_coeff[i][0] + b * rct_y_coeff[i][1]) >> 2));
    }

    for (int i = 0; i < 15; i++)
        stat[i] = s[i];
}

#define DEFINE_ENCODE_LINE_AC_C(SUFFIX, DIFF_T)                                 \
static void encode_line_ac_##SUFFIX##_c(RangeCoder *c, uint8_t (*states)[32],   \
                                        const int16_t *ctx_buf,                 \
                                        const DIFF_T *diff_buf, int w)          \
{                                                                               \
    RangeCoder rc = *c;                                                         \
    for (int x = 0; x < w; x++) {                                               \
        uint8_t *const state = states[ctx_buf[x]];                              \
        int v = diff_buf[x];                                                    \
        if (!v) {                                                               \
            put_rac(&rc, state + 0, 1);                                         \
        } else {                                                                \
            const unsigned a = FFABS(v);                                        \
            const int e = av_log2(a);                                           \
            put_rac(&rc, state + 0, 0);                                         \
            if (e <= 9) {                                                       \
                int i;                                                          \
                for (i = 0; i < e; i++)                                         \
                    put_rac(&rc, state + 1 + i, 1);                             \
                put_rac(&rc, state + 1 + i, 0);                                 \
                for (i = e - 1; i >= 0; i--)                                    \
                    put_rac(&rc, state + 22 + i, (a >> i) & 1);                 \
                put_rac(&rc, state + 11 + e, v < 0);                            \
            } else {                                                            \
                int i;                                                          \
                for (i = 0; i < e; i++)                                         \
                    put_rac(&rc, state + 1 + FFMIN(i, 9), 1);                   \
                put_rac(&rc, state + 1 + 9, 0);                                 \
                for (i = e - 1; i >= 0; i--)                                    \
                    put_rac(&rc, state + 22 + FFMIN(i, 9), (a >> i) & 1);       \
                put_rac(&rc, state + 11 + 10, v < 0);                           \
            }                                                                   \
        }                                                                       \
    }                                                                           \
    *c = rc;                                                                    \
}

DEFINE_ENCODE_LINE_AC_C(16, int16_t)
DEFINE_ENCODE_LINE_AC_C(32, int32_t)

av_cold void ff_ffv1encdsp_init(FFV1EncDSPContext *dsp)
{
    dsp->row_pred_ctx_16[FFV1_QT_8BIT_CTX0]   = row_pred_ctx_16_0_c;
    dsp->row_pred_ctx_16[FFV1_QT_8BIT_CTX1]   = row_pred_ctx_16_1_c;
    dsp->row_pred_ctx_16[FFV1_QT_GT8BIT_CTX0] = row_pred_ctx_16_2_c;
    dsp->row_pred_ctx_16[FFV1_QT_GT8BIT_CTX1] = row_pred_ctx_16_3_c;
    dsp->row_pred_ctx_16[FFV1_QT_8BIT_CTX2]   = row_pred_ctx_16_4_c;
    dsp->row_pred_ctx_16[FFV1_QT_GT8BIT_CTX2] = row_pred_ctx_16_5_c;

    dsp->row_pred_ctx_16_wide[FFV1_QT_8BIT_CTX0]   = row_pred_ctx_16_0_c;
    dsp->row_pred_ctx_16_wide[FFV1_QT_8BIT_CTX1]   = row_pred_ctx_16_1_c;
    dsp->row_pred_ctx_16_wide[FFV1_QT_GT8BIT_CTX0] = row_pred_ctx_16_2_c;
    dsp->row_pred_ctx_16_wide[FFV1_QT_GT8BIT_CTX1] = row_pred_ctx_16_3_c;
    dsp->row_pred_ctx_16_wide[FFV1_QT_8BIT_CTX2]   = row_pred_ctx_16_4_c;
    dsp->row_pred_ctx_16_wide[FFV1_QT_GT8BIT_CTX2] = row_pred_ctx_16_5_c;

    dsp->row_pred_ctx_32[FFV1_QT_8BIT_CTX0]   = row_pred_ctx_32_0_c;
    dsp->row_pred_ctx_32[FFV1_QT_8BIT_CTX1]   = row_pred_ctx_32_1_c;
    dsp->row_pred_ctx_32[FFV1_QT_GT8BIT_CTX0] = row_pred_ctx_32_2_c;
    dsp->row_pred_ctx_32[FFV1_QT_GT8BIT_CTX1] = row_pred_ctx_32_3_c;
    dsp->row_pred_ctx_32[FFV1_QT_8BIT_CTX2]   = row_pred_ctx_32_4_c;
    dsp->row_pred_ctx_32[FFV1_QT_GT8BIT_CTX2] = row_pred_ctx_32_5_c;

    dsp->load_line_8        = load_line_8_c;
    dsp->load_line_16_shift = load_line_16_shift_c;

    dsp->rgb_rct_bgr0_16    = rgb_rct_bgr0_16_c;
    dsp->rgb_rct_planar_16  = rgb_rct_planar_16_c;
    dsp->rgb_rct_planar_32  = rgb_rct_planar_32_c;
    dsp->rgb_rct_rgb48_32   = rgb_rct_rgb48_32_c;
    dsp->rgb_rct_rgba64_32  = rgb_rct_rgba64_32_c;
    dsp->rct_search_line    = rct_search_line_c;

    dsp->encode_line_ac_16  = encode_line_ac_16_c;
    dsp->encode_line_ac_32  = encode_line_ac_32_c;

#if ARCH_X86
    ff_ffv1encdsp_init_x86(dsp);
#elif ARCH_AARCH64
    ff_ffv1encdsp_init_aarch64(dsp);
#endif
}
