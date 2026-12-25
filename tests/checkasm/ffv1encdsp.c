/*
 * Copyright (c) 2026 Deckard FFmpeg contributors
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
#include <string.h>

#include "checkasm.h"
#include "libavcodec/ffv1encdsp.h"
#include "libavcodec/rangecoder.h"
#include "libavutil/common.h"
#include "libavutil/mem_internal.h"

#define MAX_W 480
#define PAD   64

static const int test_widths[] = {
    1, 2, 3, 7, 8, 9, 15, 16, 17, 31, 32, 33, 63, 64, 65, 255, MAX_W
};

static const int test_rct_coefs[][2] = {
    { 1, 1 }, { 0, 0 }, { 2, 2 }, { 4, 0 }, { 0, 4 }, { 3, 1 }, { 1, 3 }, { 2, 1 }
};

static void check_row_pred_ctx_16(FFV1EncDSPContext *dsp, int wide)
{
    DECLARE_ALIGNED(32, int16_t, src_buf)[MAX_W + PAD];
    DECLARE_ALIGNED(32, int16_t, last_buf)[MAX_W + PAD];
    DECLARE_ALIGNED(32, int16_t, last2_buf)[MAX_W + PAD];
    DECLARE_ALIGNED(32, int16_t, ctx_ref)[MAX_W + PAD];
    DECLARE_ALIGNED(32, int16_t, ctx_new)[MAX_W + PAD];
    DECLARE_ALIGNED(32, int16_t, diff_ref)[MAX_W + PAD];
    DECLARE_ALIGNED(32, int16_t, diff_new)[MAX_W + PAD];

    const int bits_narrow[] = { 8, 9, 10, 12, 14 };
    const int bits_wide[]   = { 15, 16 };
    const int *bits_list    = wide ? bits_wide : bits_narrow;
    const int nb_bits       = wide ? FF_ARRAY_ELEMS(bits_wide) : FF_ARRAY_ELEMS(bits_narrow);

    declare_func(void, int16_t *ctx_buf, int16_t *diff_buf,
                 const int16_t *src, const int16_t *last,
                 const int16_t *last2, int w, int bits);

    for (int mode = 0; mode < FFV1_QT_NB; mode++) {
        void *fn = wide ? (void *)dsp->row_pred_ctx_16_wide[mode]
                        : (void *)dsp->row_pred_ctx_16[mode];
        if (!check_func(fn, "row_pred_ctx_16%s_m%d", wide ? "_wide" : "", mode))
            continue;

        for (int bi = 0; bi < nb_bits; bi++) {
            const int bits = bits_list[bi];
            const int mask = (1 << bits) - 1;

            for (int wi = 0; wi < FF_ARRAY_ELEMS(test_widths); wi++) {
                const int w = test_widths[wi];
                int16_t *src   = src_buf + 4;
                int16_t *last  = last_buf + 4;
                int16_t *last2 = last2_buf + 4;

                for (int i = -4; i < w + 8; i++) {
                    if (wide && bits == 16) {
                        src[i]   = (int16_t)rnd();
                        last[i]  = (int16_t)rnd();
                        last2[i] = (int16_t)rnd();
                    } else {
                        src[i]   = (int16_t)(rnd() & mask);
                        last[i]  = (int16_t)(rnd() & mask);
                        last2[i] = (int16_t)(rnd() & mask);
                    }
                }

                /* Force critical gradient boundary d = -128 (0x80) and threshold edges */
                if (w >= 16) {
                    const int deltas[] = { -128, -127, -56, -55, -50, -49, -35, -34,
                                           -27, -13, -12, -11, -5, -4, -2, -1,
                                            0, 1, 2, 4, 5, 11, 12, 13, 27, 35, 50, 56, 127 };
                    for (int k = 0; k < FF_ARRAY_ELEMS(deltas) && k < w; k++) {
                        int base = wide ? 0 : 128;
                        last[k - 1] = (int16_t)base;
                        src[k - 1]  = (int16_t)(base + deltas[k]);
                        last[k]     = (int16_t)(base - deltas[k]);
                    }
                }

                /* Force signed 16-bit L+T-LT overflow stress for wide path */
                if (wide && w >= 8) {
                    src[-1] = 32767; last[0] = 32767; last[-1] = -32768;
                    src[0]  = -32768; last[1] = -32768;
                }

                memset(ctx_ref,  0x5a, sizeof(ctx_ref));
                memset(ctx_new,  0x5a, sizeof(ctx_new));
                memset(diff_ref, 0x5a, sizeof(diff_ref));
                memset(diff_new, 0x5a, sizeof(diff_new));

                call_ref(ctx_ref, diff_ref, src, last, last2, w, bits);
                call_new(ctx_new, diff_new, src, last, last2, w, bits);

                if (memcmp(ctx_ref, ctx_new, sizeof(ctx_ref)) ||
                    memcmp(diff_ref, diff_new, sizeof(diff_ref))) {
                    fail();
                    break;
                }
            }
        }
        bench_new(ctx_new, diff_new, src_buf + 4, last_buf + 4, last2_buf + 4,
                  MAX_W, wide ? 16 : ((mode == 2 || mode == 3 || mode == 5) ? 10 : 8));
    }
}

static void check_row_pred_ctx_32(FFV1EncDSPContext *dsp)
{
    DECLARE_ALIGNED(32, int32_t, src_buf)[MAX_W + PAD];
    DECLARE_ALIGNED(32, int32_t, last_buf)[MAX_W + PAD];
    DECLARE_ALIGNED(32, int32_t, last2_buf)[MAX_W + PAD];
    DECLARE_ALIGNED(32, int16_t, ctx_ref)[MAX_W + PAD];
    DECLARE_ALIGNED(32, int16_t, ctx_new)[MAX_W + PAD];
    DECLARE_ALIGNED(32, int32_t, diff_ref)[MAX_W + PAD];
    DECLARE_ALIGNED(32, int32_t, diff_new)[MAX_W + PAD];

    const int bits_list[] = { 16, 17, 20, 24, 31 };

    declare_func(void, int16_t *ctx_buf, int32_t *diff_buf,
                 const int32_t *src, const int32_t *last,
                 const int32_t *last2, int w, int bits);

    for (int mode = 0; mode < FFV1_QT_NB; mode++) {
        if (!check_func(dsp->row_pred_ctx_32[mode], "row_pred_ctx_32_m%d", mode))
            continue;

        for (int bi = 0; bi < FF_ARRAY_ELEMS(bits_list); bi++) {
            const int bits = bits_list[bi];
            const uint32_t mask = (1U << FFMIN(bits, 25)) - 1U;

            for (int wi = 0; wi < FF_ARRAY_ELEMS(test_widths); wi++) {
                const int w = test_widths[wi];
                int32_t *src   = src_buf + 4;
                int32_t *last  = last_buf + 4;
                int32_t *last2 = last2_buf + 4;

                for (int i = -4; i < w + 8; i++) {
                    src[i]   = (int32_t)(rnd() & mask);
                    last[i]  = (int32_t)(rnd() & mask);
                    last2[i] = (int32_t)(rnd() & mask);
                }

                /* Force d = -128 (0x80) boundary in low 8 bits */
                if (w >= 8) {
                    last[-1] = 1000;
                    src[-1]  = 1000 - 128;
                    last[0]  = 1000 + 128;
                }

                memset(ctx_ref,  0x5a, sizeof(ctx_ref));
                memset(ctx_new,  0x5a, sizeof(ctx_new));
                memset(diff_ref, 0x5a, sizeof(diff_ref));
                memset(diff_new, 0x5a, sizeof(diff_new));

                call_ref(ctx_ref, diff_ref, src, last, last2, w, bits);
                call_new(ctx_new, diff_new, src, last, last2, w, bits);

                if (memcmp(ctx_ref, ctx_new, sizeof(ctx_ref)) ||
                    memcmp(diff_ref, diff_new, sizeof(diff_ref))) {
                    fail();
                    break;
                }
            }
        }
        bench_new(ctx_new, diff_new, src_buf + 4, last_buf + 4, last2_buf + 4, MAX_W, 17);
    }
}

static void check_load_lines(FFV1EncDSPContext *dsp)
{
    DECLARE_ALIGNED(32, uint8_t,  src8)[MAX_W + PAD];
    DECLARE_ALIGNED(32, uint16_t, src16)[MAX_W + PAD];
    DECLARE_ALIGNED(32, int16_t,  dst_ref)[MAX_W + PAD];
    DECLARE_ALIGNED(32, int16_t,  dst_new)[MAX_W + PAD];

    for (int i = 0; i < MAX_W + PAD; i++) {
        src8[i]  = (uint8_t)rnd();
        src16[i] = (uint16_t)rnd();
    }

    {
        declare_func(void, int16_t *dst, const uint8_t *src, int w);
        if (check_func(dsp->load_line_8, "load_line_8")) {
            for (int wi = 0; wi < FF_ARRAY_ELEMS(test_widths); wi++) {
                int w = test_widths[wi];
                memset(dst_ref, 0x5a, sizeof(dst_ref));
                memset(dst_new, 0x5a, sizeof(dst_new));
                call_ref(dst_ref, src8, w);
                call_new(dst_new, src8, w);
                if (memcmp(dst_ref, dst_new, sizeof(dst_ref)))
                    fail();
            }
            bench_new(dst_new, src8, MAX_W);
        }
    }

    {
        declare_func(void, int16_t *dst, const uint16_t *src, int w, int shift);
        if (check_func(dsp->load_line_16_shift, "load_line_16_shift")) {
            const int shifts[] = { 1, 2, 4, 6, 7 };
            for (int si = 0; si < FF_ARRAY_ELEMS(shifts); si++) {
                for (int wi = 0; wi < FF_ARRAY_ELEMS(test_widths); wi++) {
                    int w = test_widths[wi];
                    memset(dst_ref, 0x5a, sizeof(dst_ref));
                    memset(dst_new, 0x5a, sizeof(dst_new));
                    call_ref(dst_ref, src16, w, shifts[si]);
                    call_new(dst_new, src16, w, shifts[si]);
                    if (memcmp(dst_ref, dst_new, sizeof(dst_ref)))
                        fail();
                }
            }
            bench_new(dst_new, src16, MAX_W, 6);
        }
    }
}

static void check_rgb_rct(FFV1EncDSPContext *dsp)
{
    DECLARE_ALIGNED(32, uint8_t,  src8)[(MAX_W + PAD) * 4];
    DECLARE_ALIGNED(32, uint16_t, src16a)[(MAX_W + PAD) * 4];
    DECLARE_ALIGNED(32, uint16_t, src16b)[MAX_W + PAD];
    DECLARE_ALIGNED(32, uint16_t, src16c)[MAX_W + PAD];
    DECLARE_ALIGNED(32, int16_t,  g16_ref)[MAX_W + PAD];
    DECLARE_ALIGNED(32, int16_t,  b16_ref)[MAX_W + PAD];
    DECLARE_ALIGNED(32, int16_t,  r16_ref)[MAX_W + PAD];
    DECLARE_ALIGNED(32, int16_t,  a16_ref)[MAX_W + PAD];
    DECLARE_ALIGNED(32, int16_t,  g16_new)[MAX_W + PAD];
    DECLARE_ALIGNED(32, int16_t,  b16_new)[MAX_W + PAD];
    DECLARE_ALIGNED(32, int16_t,  r16_new)[MAX_W + PAD];
    DECLARE_ALIGNED(32, int16_t,  a16_new)[MAX_W + PAD];
    DECLARE_ALIGNED(32, int32_t,  g32_ref)[MAX_W + PAD];
    DECLARE_ALIGNED(32, int32_t,  b32_ref)[MAX_W + PAD];
    DECLARE_ALIGNED(32, int32_t,  r32_ref)[MAX_W + PAD];
    DECLARE_ALIGNED(32, int32_t,  a32_ref)[MAX_W + PAD];
    DECLARE_ALIGNED(32, int32_t,  g32_new)[MAX_W + PAD];
    DECLARE_ALIGNED(32, int32_t,  b32_new)[MAX_W + PAD];
    DECLARE_ALIGNED(32, int32_t,  r32_new)[MAX_W + PAD];
    DECLARE_ALIGNED(32, int32_t,  a32_new)[MAX_W + PAD];

    for (int i = 0; i < (MAX_W + PAD) * 4; i++) {
        src8[i]   = (uint8_t)rnd();
        src16a[i] = (uint16_t)rnd();
    }
    for (int i = 0; i < MAX_W + PAD; i++) {
        src16b[i] = (uint16_t)rnd();
        src16c[i] = (uint16_t)rnd();
    }

    /* rgb_rct_bgr0_16 */
    {
        declare_func(void, int16_t *dg, int16_t *db, int16_t *dr, int16_t *da,
                     const uint8_t *src, int w, int by, int ry, int offset);
        if (check_func(dsp->rgb_rct_bgr0_16, "rgb_rct_bgr0_16")) {
            for (int ci = 0; ci < FF_ARRAY_ELEMS(test_rct_coefs); ci++) {
                for (int alpha = 0; alpha < 2; alpha++) {
                    for (int wi = 0; wi < FF_ARRAY_ELEMS(test_widths); wi++) {
                        int w = test_widths[wi];
                        memset(g16_ref, 0x5a, sizeof(g16_ref));
                        memset(b16_ref, 0x5a, sizeof(b16_ref));
                        memset(r16_ref, 0x5a, sizeof(r16_ref));
                        memset(a16_ref, 0x5a, sizeof(a16_ref));
                        memset(g16_new, 0x5a, sizeof(g16_new));
                        memset(b16_new, 0x5a, sizeof(b16_new));
                        memset(r16_new, 0x5a, sizeof(r16_new));
                        memset(a16_new, 0x5a, sizeof(a16_new));
                        call_ref(g16_ref, b16_ref, r16_ref, alpha ? a16_ref : NULL,
                                 src8, w, test_rct_coefs[ci][0], test_rct_coefs[ci][1], 256);
                        call_new(g16_new, b16_new, r16_new, alpha ? a16_new : NULL,
                                 src8, w, test_rct_coefs[ci][0], test_rct_coefs[ci][1], 256);
                        if (memcmp(g16_ref, g16_new, sizeof(g16_ref)) ||
                            memcmp(b16_ref, b16_new, sizeof(b16_ref)) ||
                            memcmp(r16_ref, r16_new, sizeof(r16_ref)) ||
                            memcmp(a16_ref, a16_new, sizeof(a16_ref)))
                            fail();
                    }
                }
            }
            bench_new(g16_new, b16_new, r16_new, NULL, src8, MAX_W, 1, 1, 256);
        }
    }

    /* rgb_rct_planar_16 (10/12/14-bit) */
    {
        declare_func(void, int16_t *dg, int16_t *db, int16_t *dr,
                     const uint16_t *sg, const uint16_t *sb, const uint16_t *sr,
                     int w, int by, int ry, int offset);
        if (check_func(dsp->rgb_rct_planar_16, "rgb_rct_planar_16")) {
            DECLARE_ALIGNED(32, uint16_t, sg)[MAX_W + PAD];
            DECLARE_ALIGNED(32, uint16_t, sb)[MAX_W + PAD];
            DECLARE_ALIGNED(32, uint16_t, sr)[MAX_W + PAD];
            const int bdepths[] = { 10, 12, 14 };
            for (int bi = 0; bi < FF_ARRAY_ELEMS(bdepths); bi++) {
                int mask = (1 << bdepths[bi]) - 1;
                int off  = 1 << bdepths[bi];
                for (int i = 0; i < MAX_W + PAD; i++) {
                    sg[i] = src16a[i] & mask;
                    sb[i] = src16b[i] & mask;
                    sr[i] = src16c[i] & mask;
                }
                for (int ci = 0; ci < FF_ARRAY_ELEMS(test_rct_coefs); ci++) {
                    for (int wi = 0; wi < FF_ARRAY_ELEMS(test_widths); wi++) {
                        int w = test_widths[wi];
                        memset(g16_ref, 0x5a, sizeof(g16_ref));
                        memset(b16_ref, 0x5a, sizeof(b16_ref));
                        memset(r16_ref, 0x5a, sizeof(r16_ref));
                        memset(g16_new, 0x5a, sizeof(g16_new));
                        memset(b16_new, 0x5a, sizeof(b16_new));
                        memset(r16_new, 0x5a, sizeof(r16_new));
                        call_ref(g16_ref, b16_ref, r16_ref, sg, sb, sr, w,
                                 test_rct_coefs[ci][0], test_rct_coefs[ci][1], off);
                        call_new(g16_new, b16_new, r16_new, sg, sb, sr, w,
                                 test_rct_coefs[ci][0], test_rct_coefs[ci][1], off);
                        if (memcmp(g16_ref, g16_new, sizeof(g16_ref)) ||
                            memcmp(b16_ref, b16_new, sizeof(b16_ref)) ||
                            memcmp(r16_ref, r16_new, sizeof(r16_ref)))
                            fail();
                    }
                }
            }
            bench_new(g16_new, b16_new, r16_new, sg, sb, sr, MAX_W, 1, 1, 4096);
        }
    }

    /* rgb_rct_planar_32 (16-bit) */
    {
        declare_func(void, int32_t *dg, int32_t *db, int32_t *dr,
                     const uint16_t *sg, const uint16_t *sb, const uint16_t *sr,
                     int w, int by, int ry, int offset);
        if (check_func(dsp->rgb_rct_planar_32, "rgb_rct_planar_32")) {
            for (int ci = 0; ci < FF_ARRAY_ELEMS(test_rct_coefs); ci++) {
                for (int wi = 0; wi < FF_ARRAY_ELEMS(test_widths); wi++) {
                    int w = test_widths[wi];
                    memset(g32_ref, 0x5a, sizeof(g32_ref));
                    memset(b32_ref, 0x5a, sizeof(b32_ref));
                    memset(r32_ref, 0x5a, sizeof(r32_ref));
                    memset(g32_new, 0x5a, sizeof(g32_new));
                    memset(b32_new, 0x5a, sizeof(b32_new));
                    memset(r32_new, 0x5a, sizeof(r32_new));
                    call_ref(g32_ref, b32_ref, r32_ref, src16a, src16b, src16c, w,
                             test_rct_coefs[ci][0], test_rct_coefs[ci][1], 65536);
                    call_new(g32_new, b32_new, r32_new, src16a, src16b, src16c, w,
                             test_rct_coefs[ci][0], test_rct_coefs[ci][1], 65536);
                    if (memcmp(g32_ref, g32_new, sizeof(g32_ref)) ||
                        memcmp(b32_ref, b32_new, sizeof(b32_ref)) ||
                        memcmp(r32_ref, r32_new, sizeof(r32_ref)))
                        fail();
                }
            }
            bench_new(g32_new, b32_new, r32_new, src16a, src16b, src16c, MAX_W, 1, 1, 65536);
        }
    }

    /* rgb_rct_rgb48_32 */
    {
        declare_func(void, int32_t *dg, int32_t *db, int32_t *dr,
                     const uint16_t *src, int w, int by, int ry, int offset);
        if (check_func(dsp->rgb_rct_rgb48_32, "rgb_rct_rgb48_32")) {
            for (int ci = 0; ci < FF_ARRAY_ELEMS(test_rct_coefs); ci++) {
                for (int wi = 0; wi < FF_ARRAY_ELEMS(test_widths); wi++) {
                    int w = test_widths[wi];
                    memset(g32_ref, 0x5a, sizeof(g32_ref));
                    memset(b32_ref, 0x5a, sizeof(b32_ref));
                    memset(r32_ref, 0x5a, sizeof(r32_ref));
                    memset(g32_new, 0x5a, sizeof(g32_new));
                    memset(b32_new, 0x5a, sizeof(b32_new));
                    memset(r32_new, 0x5a, sizeof(r32_new));
                    call_ref(g32_ref, b32_ref, r32_ref, src16a, w,
                             test_rct_coefs[ci][0], test_rct_coefs[ci][1], 65536);
                    call_new(g32_new, b32_new, r32_new, src16a, w,
                             test_rct_coefs[ci][0], test_rct_coefs[ci][1], 65536);
                    if (memcmp(g32_ref, g32_new, sizeof(g32_ref)) ||
                        memcmp(b32_ref, b32_new, sizeof(b32_ref)) ||
                        memcmp(r32_ref, r32_new, sizeof(r32_ref)))
                        fail();
                }
            }
            bench_new(g32_new, b32_new, r32_new, src16a, MAX_W, 1, 1, 65536);
        }
    }

    /* rgb_rct_rgba64_32 */
    {
        declare_func(void, int32_t *dg, int32_t *db, int32_t *dr, int32_t *da,
                     const uint16_t *src, int w, int by, int ry, int offset);
        if (check_func(dsp->rgb_rct_rgba64_32, "rgb_rct_rgba64_32")) {
            for (int ci = 0; ci < FF_ARRAY_ELEMS(test_rct_coefs); ci++) {
                for (int alpha = 0; alpha < 2; alpha++) {
                    for (int wi = 0; wi < FF_ARRAY_ELEMS(test_widths); wi++) {
                        int w = test_widths[wi];
                        memset(g32_ref, 0x5a, sizeof(g32_ref));
                        memset(b32_ref, 0x5a, sizeof(b32_ref));
                        memset(r32_ref, 0x5a, sizeof(r32_ref));
                        memset(a32_ref, 0x5a, sizeof(a32_ref));
                        memset(g32_new, 0x5a, sizeof(g32_new));
                        memset(b32_new, 0x5a, sizeof(b32_new));
                        memset(r32_new, 0x5a, sizeof(r32_new));
                        memset(a32_new, 0x5a, sizeof(a32_new));
                        call_ref(g32_ref, b32_ref, r32_ref, alpha ? a32_ref : NULL, src16a, w,
                                 test_rct_coefs[ci][0], test_rct_coefs[ci][1], 65536);
                        call_new(g32_new, b32_new, r32_new, alpha ? a32_new : NULL, src16a, w,
                                 test_rct_coefs[ci][0], test_rct_coefs[ci][1], 65536);
                        if (memcmp(g32_ref, g32_new, sizeof(g32_ref)) ||
                            memcmp(b32_ref, b32_new, sizeof(b32_ref)) ||
                            memcmp(r32_ref, r32_new, sizeof(r32_ref)) ||
                            memcmp(a32_ref, a32_new, sizeof(a32_ref)))
                            fail();
                    }
                }
            }
            bench_new(g32_new, b32_new, r32_new, a32_new, src16a, MAX_W, 1, 1, 65536);
        }
    }
}

static void check_rct_search_line(FFV1EncDSPContext *dsp)
{
    DECLARE_ALIGNED(32, int32_t, bg)[MAX_W + PAD];
    DECLARE_ALIGNED(32, int32_t, bb)[MAX_W + PAD];
    DECLARE_ALIGNED(32, int32_t, br)[MAX_W + PAD];
    int32_t stat_ref[15], stat_new[15];

    declare_func(void, int32_t stat[15], const int32_t *bg,
                 const int32_t *bb, const int32_t *br, int w);

    if (!check_func(dsp->rct_search_line, "rct_search_line"))
        return;

    for (int i = 0; i < MAX_W + PAD; i++) {
        bg[i] = (int32_t)(rnd() & 0xFFFF) - 32768;
        bb[i] = (int32_t)(rnd() & 0xFFFF) - 32768;
        br[i] = (int32_t)(rnd() & 0xFFFF) - 32768;
    }

    for (int wi = 0; wi < FF_ARRAY_ELEMS(test_widths); wi++) {
        int w = test_widths[wi];
        for (int k = 0; k < 15; k++)
            stat_ref[k] = stat_new[k] = (int32_t)(rnd() & 0x3FFFF);
        call_ref(stat_ref, bg, bb, br, w);
        call_new(stat_new, bg, bb, br, w);
        if (memcmp(stat_ref, stat_new, sizeof(stat_ref)))
            fail();
    }
    bench_new(stat_new, bg, bb, br, MAX_W);
}

static void check_encode_line_ac(FFV1EncDSPContext *dsp)
{
    enum { NB_CTX = 365, BS_SIZE = MAX_W * 40 };
    DECLARE_ALIGNED(32, int16_t, ctx_buf)[MAX_W];
    DECLARE_ALIGNED(32, int16_t, diff16_buf)[MAX_W];
    DECLARE_ALIGNED(32, int32_t, diff32_buf)[MAX_W];
    DECLARE_ALIGNED(32, uint8_t, st_init)[NB_CTX][32];
    DECLARE_ALIGNED(32, uint8_t, st_ref)[NB_CTX][32];
    DECLARE_ALIGNED(32, uint8_t, st_new)[NB_CTX][32];
    static uint8_t bs_ref[BS_SIZE];
    static uint8_t bs_new[BS_SIZE];
    RangeCoder c_ref, c_new;

    for (int i = 0; i < NB_CTX; i++)
        for (int j = 0; j < 32; j++)
            st_init[i][j] = 8 + (rnd() % (248 - 8 + 1));

    /* Realistic mixed residuals: zeros, +-1, small (e<=9), and large (e>9) */
    for (int i = 0; i < MAX_W; i++) {
        unsigned r = rnd();
        ctx_buf[i] = (int16_t)(r % NB_CTX);
        switch (r & 15) {
        case 0: case 1: case 2: case 3: case 4: case 5:
            diff16_buf[i] = 0;
            diff32_buf[i] = 0;
            break;
        case 6: case 7: case 8:
            diff16_buf[i] = (r & 16) ? -1 : 1;
            diff32_buf[i] = diff16_buf[i];
            break;
        case 9: case 10: case 11: case 12: case 13:
            diff16_buf[i] = (int16_t)((int)(rnd() & 127) - 64);
            diff32_buf[i] = diff16_buf[i];
            break;
        case 14:
            diff16_buf[i] = (int16_t)((int)(rnd() & 1023) - 512);
            diff32_buf[i] = diff16_buf[i];
            break;
        default:
            /* Force e > 9 (|v| >= 1024) */
            diff16_buf[i] = (int16_t)((int)(rnd() & 0x7FFF) - 16384);
            diff32_buf[i] = (int32_t)((int)(rnd() & 0xFFFFF) - 524288);
            break;
        }
    }
    /* Ensure boundary values +-1024, +-32767, +-65536 are explicitly hit */
    diff16_buf[0] = 0;      diff16_buf[1] = 1;       diff16_buf[2] = -1;
    diff16_buf[3] = 1024;   diff16_buf[4] = -1024;   diff16_buf[5] = 32767;
    diff16_buf[6] = -32767;
    diff32_buf[0] = 0;      diff32_buf[1] = 1;       diff32_buf[2] = -1;
    diff32_buf[3] = 1024;   diff32_buf[4] = -1024;   diff32_buf[5] = 131071;
    diff32_buf[6] = -131071;

    /* encode_line_ac_16 */
    {
        declare_func(void, RangeCoder *c, uint8_t (*state)[32],
                     const int16_t *ctx_buf, const int16_t *diff_buf, int w);
        if (check_func(dsp->encode_line_ac_16, "encode_line_ac_16")) {
            for (int wi = 0; wi < FF_ARRAY_ELEMS(test_widths); wi++) {
                int w = test_widths[wi];
                memset(bs_ref, 0xaa, sizeof(bs_ref));
                memset(bs_new, 0xaa, sizeof(bs_new));
                memcpy(st_ref, st_init, sizeof(st_init));
                memcpy(st_new, st_init, sizeof(st_init));
                ff_init_range_encoder(&c_ref, bs_ref, sizeof(bs_ref));
                ff_init_range_encoder(&c_new, bs_new, sizeof(bs_new));
                ff_build_rac_states(&c_ref, 0.05 * (1LL << 32), 256 - 8);
                ff_build_rac_states(&c_new, 0.05 * (1LL << 32), 256 - 8);

                call_ref(&c_ref, st_ref, ctx_buf, diff16_buf, w);
                call_new(&c_new, st_new, ctx_buf, diff16_buf, w);

                ptrdiff_t n_ref = c_ref.bytestream - c_ref.bytestream_start;
                ptrdiff_t n_new = c_new.bytestream - c_new.bytestream_start;
                if (c_ref.low != c_new.low ||
                    c_ref.range != c_new.range ||
                    c_ref.outstanding_count != c_new.outstanding_count ||
                    c_ref.outstanding_byte != c_new.outstanding_byte ||
                    n_ref != n_new ||
                    memcmp(bs_ref, bs_new, n_ref) ||
                    memcmp(st_ref, st_new, sizeof(st_ref))) {
                    fail();
                    break;
                }
            }
            ff_init_range_encoder(&c_new, bs_new, sizeof(bs_new));
            ff_build_rac_states(&c_new, 0.05 * (1LL << 32), 256 - 8);
            memcpy(st_new, st_init, sizeof(st_init));
            bench_new((c_new.bytestream = bs_new, c_new.outstanding_count = 0, &c_new),
                      st_new, ctx_buf, diff16_buf, MAX_W);
        }
    }

    /* encode_line_ac_32 */
    {
        declare_func(void, RangeCoder *c, uint8_t (*state)[32],
                     const int16_t *ctx_buf, const int32_t *diff_buf, int w);
        if (check_func(dsp->encode_line_ac_32, "encode_line_ac_32")) {
            for (int wi = 0; wi < FF_ARRAY_ELEMS(test_widths); wi++) {
                int w = test_widths[wi];
                memset(bs_ref, 0xaa, sizeof(bs_ref));
                memset(bs_new, 0xaa, sizeof(bs_new));
                memcpy(st_ref, st_init, sizeof(st_init));
                memcpy(st_new, st_init, sizeof(st_init));
                ff_init_range_encoder(&c_ref, bs_ref, sizeof(bs_ref));
                ff_init_range_encoder(&c_new, bs_new, sizeof(bs_new));
                ff_build_rac_states(&c_ref, 0.05 * (1LL << 32), 256 - 8);
                ff_build_rac_states(&c_new, 0.05 * (1LL << 32), 256 - 8);

                call_ref(&c_ref, st_ref, ctx_buf, diff32_buf, w);
                call_new(&c_new, st_new, ctx_buf, diff32_buf, w);

                ptrdiff_t n_ref = c_ref.bytestream - c_ref.bytestream_start;
                ptrdiff_t n_new = c_new.bytestream - c_new.bytestream_start;
                if (c_ref.low != c_new.low ||
                    c_ref.range != c_new.range ||
                    c_ref.outstanding_count != c_new.outstanding_count ||
                    c_ref.outstanding_byte != c_new.outstanding_byte ||
                    n_ref != n_new ||
                    memcmp(bs_ref, bs_new, n_ref) ||
                    memcmp(st_ref, st_new, sizeof(st_ref))) {
                    fail();
                    break;
                }
            }
            ff_init_range_encoder(&c_new, bs_new, sizeof(bs_new));
            ff_build_rac_states(&c_new, 0.05 * (1LL << 32), 256 - 8);
            memcpy(st_new, st_init, sizeof(st_init));
            bench_new((c_new.bytestream = bs_new, c_new.outstanding_count = 0, &c_new),
                      st_new, ctx_buf, diff32_buf, MAX_W);
        }
    }
}

void checkasm_check_ffv1encdsp(void)
{
    FFV1EncDSPContext dsp;
    ff_ffv1encdsp_init(&dsp);

    check_row_pred_ctx_16(&dsp, 0);
    report("row_pred_ctx_16");

    check_row_pred_ctx_16(&dsp, 1);
    report("row_pred_ctx_16_wide");

    check_row_pred_ctx_32(&dsp);
    report("row_pred_ctx_32");

    check_load_lines(&dsp);
    report("load_line");

    check_rgb_rct(&dsp);
    report("rgb_rct");

    check_rct_search_line(&dsp);
    report("rct_search_line");

    check_encode_line_ac(&dsp);
    report("encode_line_ac");
}
