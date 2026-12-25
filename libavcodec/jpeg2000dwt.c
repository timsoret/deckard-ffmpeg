/*
 * Discrete wavelet transform
 * Copyright (c) 2007 Kamil Nowosad
 * Copyright (c) 2013 Nicolas Bertrand <nicoinattendu@gmail.com>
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

/**
 * @file
 * Discrete wavelet transform
 */

#include <string.h>
#include "config.h"
#include "config_components.h"
#include "libavutil/error.h"
#include "libavutil/macros.h"
#include "libavutil/mem.h"
#include "libavutil/mem_internal.h"
#include "jpeg2000dwt.h"
#if CONFIG_JPEG2000DSP
#include "jpeg2000dsp.h"
#endif

static inline void extend53(int *p, int i0, int i1)
{
    p[i0 - 1] = p[i0 + 1];
    p[i1]     = p[i1 - 2];
    p[i0 - 2] = p[i0 + 2];
    p[i1 + 1] = p[i1 - 3];
}

static inline void extend97_float(float *p, int i0, int i1)
{
    int i;

    for (i = 1; i <= 4; i++) {
        p[i0 - i]     = p[i0 + i];
        p[i1 + i - 1] = p[i1 - i - 1];
    }
}

static inline void extend97_int(int32_t *p, int i0, int i1)
{
    int i;

    for (i = 1; i <= 4; i++) {
        p[i0 - i]     = p[i0 + i];
        p[i1 + i - 1] = p[i1 - i - 1];
    }
}

static void sd_1d53(int *p, int i0, int i1)
{
    int i;

    if (i1 <= i0 + 1) {
        if (i0 == 1)
            p[1] *= 2;
        return;
    }

    extend53(p, i0, i1);

    for (i = ((i0+1)>>1) - 1; i < (i1+1)>>1; i++)
        p[2*i+1] -= (p[2*i] + p[2*i+2]) >> 1;
    for (i = ((i0+1)>>1); i < (i1+1)>>1; i++)
        p[2*i] += (p[2*i-1] + p[2*i+1] + 2) >> 2;
}

static void dwt_encode53(DWTContext *s, int *t)
{
    int lev;
    int w = s->linelen[s->ndeclevels - 1][0];
    int strip_w = s->strip_w;

    for (lev = s->ndeclevels - 1; lev >= 0; lev--) {
        int lh = s->linelen[lev][0],
            lv = s->linelen[lev][1],
            mh = s->mod[lev][0],
            mv = s->mod[lev][1],
            lp;

        if (lh <= 0 || lv <= 0)
            continue;

        // VER_SD (row-oriented, strictly before HOR_SD for bit-exact parity)
        if (lv == 1) {
            if (mv) {
                for (lp = 0; lp < lh; lp++)
                    t[lp] = (int32_t)((uint32_t)t[lp] << 1);
            }
        } else if (lv == 2) {
            int32_t *r0 = t;
            int32_t *r1 = t + w;
            for (lp = 0; lp < lh; lp++) {
                uint32_t e0 = mv ? r1[lp] : r0[lp];
                uint32_t o0 = mv ? r0[lp] : r1[lp];
                uint32_t o1 = o0 - (uint32_t)((int32_t)(e0 + e0) >> 1);
                uint32_t e1 = e0 + (uint32_t)((int32_t)(o1 + o1 + 2U) >> 2);
                r0[lp] = e1;
                r1[lp] = o1;
            }
        } else if (lv == 3) {
            int32_t *r0 = t;
            int32_t *r1 = t + w;
            int32_t *r2 = t + 2 * (ptrdiff_t)w;
            if (!mv) {
                for (lp = 0; lp < lh; lp++) {
                    uint32_t e0  = r0[lp];
                    uint32_t o0  = r1[lp];
                    uint32_t e1  = r2[lp];
                    uint32_t o1  = o0 - (uint32_t)((int32_t)(e0 + e1) >> 1);
                    uint32_t add = (uint32_t)((int32_t)(o1 + o1 + 2U) >> 2);
                    r0[lp] = e0 + add;
                    r1[lp] = e1 + add;
                    r2[lp] = o1;
                }
            } else {
                for (lp = 0; lp < lh; lp++) {
                    uint32_t o0   = r0[lp];
                    uint32_t e0   = r1[lp];
                    uint32_t o1   = r2[lp];
                    uint32_t sub  = (uint32_t)((int32_t)(e0 + e0) >> 1);
                    uint32_t o1_0 = o0 - sub;
                    uint32_t o1_1 = o1 - sub;
                    uint32_t e1_0 = e0 + (uint32_t)((int32_t)(o1_0 + o1_1 + 2U) >> 2);
                    r0[lp] = e1_0;
                    r1[lp] = o1_0;
                    r2[lp] = o1_1;
                }
            }
        } else if (s->dwt_ver_fwd_53_loop) {
            int n_even = (lv + 1 - mv) >> 1;
            int n_odd  = (lv + mv) >> 1;
            ptrdiff_t src_stride_b = (ptrdiff_t)w * sizeof(int32_t);
            ptrdiff_t dst_stride   = strip_w;
            ptrdiff_t dst_stride_b = dst_stride * sizeof(int32_t);
            int32_t *tmp_e = s->i_linebuf;
            int32_t *tmp_o = s->i_linebuf + (ptrdiff_t)n_even * dst_stride;
            DECLARE_ALIGNED(64, int32_t, state)[2 * FF_DWT_VER_STRIP_MAX];
            int32_t *st0 = state;
            int32_t *st1 = state + FF_DWT_VER_STRIP_MAX;

            for (int x0 = 0; x0 < lh; x0 += strip_w) {
                int bw = FFMIN(strip_w, lh - x0);
                const int32_t *src = t + x0;

                if (!mv) {
                    const int32_t *r1 = src + w;
                    const int32_t *r2 = src + 2 * (ptrdiff_t)w;
                    for (int x = 0; x < bw; x++) {
                        uint32_t e0   = src[x];
                        uint32_t o0   = r1[x];
                        uint32_t e1   = r2[x];
                        uint32_t o1_0 = o0 - (uint32_t)((int32_t)(e0 + e1) >> 1);
                        uint32_t e1_0 = e0 + (uint32_t)((int32_t)(o1_0 + o1_0 + 2U) >> 2);
                        tmp_e[x] = e1_0;
                        tmp_o[x] = o1_0;
                        st0[x]   = e1;
                        st1[x]   = o1_0;
                    }
                    s->dwt_ver_fwd_53_loop(src + 3 * (ptrdiff_t)w, src_stride_b,
                                           tmp_e + dst_stride, tmp_o + dst_stride,
                                           dst_stride_b, state, bw, n_even - 2);
                } else {
                    const int32_t *r1 = src + w;
                    for (int x = 0; x < bw; x++) {
                        uint32_t o0   = src[x];
                        uint32_t e0   = r1[x];
                        uint32_t o1_0 = o0 - (uint32_t)((int32_t)(e0 + e0) >> 1);
                        tmp_o[x] = o1_0;
                        st0[x]   = e0;
                        st1[x]   = o1_0;
                    }
                    s->dwt_ver_fwd_53_loop(src + 2 * (ptrdiff_t)w, src_stride_b,
                                           tmp_e, tmp_o + dst_stride,
                                           dst_stride_b, state, bw, n_even - 1);
                }

                if (((mv + lv - 1) & 1) == 0) {
                    int32_t *out_e_last = tmp_e + (ptrdiff_t)(n_even - 1) * dst_stride;
                    for (int x = 0; x < bw; x++) {
                        uint32_t ep  = st0[x];
                        uint32_t o1p = st1[x];
                        out_e_last[x] = ep + (uint32_t)((int32_t)(o1p + o1p + 2U) >> 2);
                    }
                } else {
                    const int32_t *o_last = src + (ptrdiff_t)(lv - 1) * w;
                    int32_t *out_e_last   = tmp_e + (ptrdiff_t)(n_even - 1) * dst_stride;
                    int32_t *out_o_last   = tmp_o + (ptrdiff_t)(n_odd  - 1) * dst_stride;
                    for (int x = 0; x < bw; x++) {
                        uint32_t ep  = st0[x];
                        uint32_t o1p = st1[x];
                        uint32_t o1l = (uint32_t)o_last[x] - (uint32_t)((int32_t)(ep + ep) >> 1);
                        out_o_last[x] = o1l;
                        out_e_last[x] = ep + (uint32_t)((int32_t)(o1p + o1l + 2U) >> 2);
                    }
                }

                for (int y = 0; y < lv; y++)
                    memcpy(t + (ptrdiff_t)y * w + x0, tmp_e + (ptrdiff_t)y * dst_stride,
                           bw * sizeof(int32_t));
            }
        } else {
            int *line = s->i_linebuf + 3;
            int *l = line + mv;
            for (lp = 0; lp < lh; lp++) {
                int i, j = 0;
                for (i = 0; i < lv; i++)
                    l[i] = t[w * i + lp];

                sd_1d53(line, mv, mv + lv);

                for (i = mv; i < lv; i += 2, j++)
                    t[w * j + lp] = l[i];
                for (i = 1 - mv; i < lv; i += 2, j++)
                    t[w * j + lp] = l[i];
            }
        }

        // HOR_SD
        if (s->dwt_hor_fwd_53) {
            for (lp = 0; lp < lv; lp++)
                s->dwt_hor_fwd_53(t + (ptrdiff_t)w * lp, s->i_linebuf, lh, mh);
        } else {
            int *line = s->i_linebuf + 3;
            int *l = line + mh;
            for (lp = 0; lp < lv; lp++) {
                int i, j = 0;
                for (i = 0; i < lh; i++)
                    l[i] = t[w * lp + i];

                sd_1d53(line, mh, mh + lh);

                for (i = mh; i < lh; i += 2, j++)
                    t[w * lp + j] = l[i];
                for (i = 1 - mh; i < lh; i += 2, j++)
                    t[w * lp + j] = l[i];
            }
        }
    }
}
static void sd_1d97_float(float *p, int i0, int i1)
{
    int i;

    if (i1 <= i0 + 1) {
        if (i0 == 1)
            p[1] *= F_LFTG_X * 2;
        else
            p[0] *= F_LFTG_K;
        return;
    }

    extend97_float(p, i0, i1);
    i0++; i1++;

    for (i = (i0>>1) - 2; i < (i1>>1) + 1; i++)
        p[2*i+1] -= 1.586134 * (p[2*i] + p[2*i+2]);
    for (i = (i0>>1) - 1; i < (i1>>1) + 1; i++)
        p[2*i] -= 0.052980 * (p[2*i-1] + p[2*i+1]);
    for (i = (i0>>1) - 1; i < (i1>>1); i++)
        p[2*i+1] += 0.882911 * (p[2*i] + p[2*i+2]);
    for (i = (i0>>1); i < (i1>>1); i++)
        p[2*i] += 0.443506 * (p[2*i-1] + p[2*i+1]);
}

static void dwt_encode97_float(DWTContext *s, float *t)
{
    int lev,
        w = s->linelen[s->ndeclevels-1][0];
    float *line = s->f_linebuf;
    line += 5;

    for (lev = s->ndeclevels-1; lev >= 0; lev--){
        int lh = s->linelen[lev][0],
            lv = s->linelen[lev][1],
            mh = s->mod[lev][0],
            mv = s->mod[lev][1],
            lp;
        float *l;

        // HOR_SD
        l = line + mh;
        for (lp = 0; lp < lv; lp++){
            int i, j = 0;

            for (i = 0; i < lh; i++)
                l[i] = t[w*lp + i];

            sd_1d97_float(line, mh, mh + lh);

            // copy back and deinterleave
            for (i =   mh; i < lh; i+=2, j++)
                t[w*lp + j] = l[i];
            for (i = 1-mh; i < lh; i+=2, j++)
                t[w*lp + j] = l[i];
        }

        // VER_SD
        l = line + mv;
        for (lp = 0; lp < lh; lp++) {
            int i, j = 0;

            for (i = 0; i < lv; i++)
                l[i] = t[w*i + lp];

            sd_1d97_float(line, mv, mv + lv);

            // copy back and deinterleave
            for (i =   mv; i < lv; i+=2, j++)
                t[w*j + lp] = l[i];
            for (i = 1-mv; i < lv; i+=2, j++)
                t[w*j + lp] = l[i];
        }
    }
}

static void sd_1d97_int(int *p, int i0, int i1)
{
    int i;

    if (i1 <= i0 + 1) {
        if (i0 == 1)
            p[1] = (p[1] * I_LFTG_X + (1<<14)) >> 15;
        else
            p[0] = (p[0] * I_LFTG_K + (1<<15)) >> 16;
        return;
    }

    extend97_int(p, i0, i1);
    i0++; i1++;

    for (i = (i0>>1) - 2; i < (i1>>1) + 1; i++) {
        const int64_t sum = p[2 * i] + p[2 * i + 2];
        p[2 * i + 1] -= sum;
        p[2 * i + 1] -= (I_LFTG_ALPHA_PRIME * sum + (1 << 15)) >> 16;
    }
    for (i = (i0>>1) - 1; i < (i1>>1) + 1; i++)
        p[2 * i]     -= (I_LFTG_BETA  * (p[2 * i - 1] + p[2 * i + 1]) + (1 << 15)) >> 16;
    for (i = (i0>>1) - 1; i < (i1>>1); i++)
        p[2 * i + 1] += (I_LFTG_GAMMA * (p[2 * i]     + p[2 * i + 2]) + (1 << 15)) >> 16;
    for (i = (i0>>1); i < (i1>>1); i++)
        p[2 * i]     += (I_LFTG_DELTA * (p[2 * i - 1] + p[2 * i + 1]) + (1 << 15)) >> 16;
}

static void dwt_encode97_int(DWTContext *s, int *t)
{
    int lev;
    int w = s->linelen[s->ndeclevels - 1][0];
    int h = s->linelen[s->ndeclevels - 1][1];
    int strip_w = s->strip_w;
    int use_fused_shift = (s->dwt_preshift_97 && s->dwt_unshift_97 && s->dwt_hor_fwd_97_int);

    if (!use_fused_shift) {
        for (int i = 0; i < w * h; i++)
            t[i] = (int32_t)((uint32_t)t[i] << I_PRESHIFT);
    }

    for (lev = s->ndeclevels - 1; lev >= 0; lev--) {
        int lh = s->linelen[lev][0],
            lv = s->linelen[lev][1],
            mh = s->mod[lev][0],
            mv = s->mod[lev][1],
            lp;
        int is_first = (lev == s->ndeclevels - 1);

        if (lh <= 0 || lv <= 0)
            continue;

        // VER_SD (row-oriented, strictly before HOR_SD for bit-exact parity)
        if (lv == 1) {
            if (is_first && use_fused_shift)
                s->dwt_preshift_97(t, 0, lh, 1);
            if (mv) {
                for (lp = 0; lp < lh; lp++)
                    t[lp] = (int32_t)((t[lp] * I_LFTG_X + (1 << 14)) >> 15);
            } else {
                for (lp = 0; lp < lh; lp++)
                    t[lp] = (int32_t)((t[lp] * I_LFTG_K + (1 << 15)) >> 16);
            }
        } else if (lv < 6) {
            int n_even = (lv + 1 - mv) >> 1;
            int n_odd  = (lv + mv) >> 1;
            int32_t eb[3][FF_DWT_VER_STRIP_MAX];
            int32_t ob[3][FF_DWT_VER_STRIP_MAX];

            for (int x0 = 0; x0 < lh; x0 += strip_w) {
                int bw = FFMIN(strip_w, lh - x0);
                if (is_first && use_fused_shift)
                    s->dwt_preshift_97(t + x0, (ptrdiff_t)w * sizeof(int32_t), bw, lv);
                for (int k = 0; k < n_even; k++)
                    memcpy(eb[k], t + (ptrdiff_t)(2 * k + mv) * w + x0, bw * sizeof(int32_t));
                for (int k = 0; k < n_odd; k++)
                    memcpy(ob[k], t + (ptrdiff_t)(2 * k + (1 - mv)) * w + x0, bw * sizeof(int32_t));

                for (int k = 0; k < n_odd; k++) {
                    int el = mv ? FFMAX(k - 1, 0) : k;
                    int er = mv ? FFMIN(k, n_even - 1) : FFMIN(k + 1, n_even - 1);
                    for (int x = 0; x < bw; x++) {
                        int64_t sum = eb[el][x] + (int64_t)eb[er][x];
                        ob[k][x] = (int32_t)((uint32_t)ob[k][x] - (uint32_t)(int32_t)sum
                                             - (uint32_t)(int32_t)((I_LFTG_ALPHA_PRIME * sum + (1 << 15)) >> 16));
                    }
                }
                for (int k = 0; k < n_even; k++) {
                    int ol = mv ? k : FFMAX(k - 1, 0);
                    int or = mv ? FFMIN(k + 1, n_odd - 1) : FFMIN(k, n_odd - 1);
                    for (int x = 0; x < bw; x++)
                        eb[k][x] = (int32_t)((uint32_t)eb[k][x] - (uint32_t)(int32_t)((I_LFTG_BETA * (ob[ol][x] + (int64_t)ob[or][x]) + (1 << 15)) >> 16));
                }
                for (int k = 0; k < n_odd; k++) {
                    int el = mv ? FFMAX(k - 1, 0) : k;
                    int er = mv ? FFMIN(k, n_even - 1) : FFMIN(k + 1, n_even - 1);
                    for (int x = 0; x < bw; x++)
                        ob[k][x] = (int32_t)((uint32_t)ob[k][x] + (uint32_t)(int32_t)((I_LFTG_GAMMA * (eb[el][x] + (int64_t)eb[er][x]) + (1 << 15)) >> 16));
                }
                for (int k = 0; k < n_even; k++) {
                    int ol = mv ? k : FFMAX(k - 1, 0);
                    int or = mv ? FFMIN(k + 1, n_odd - 1) : FFMIN(k, n_odd - 1);
                    for (int x = 0; x < bw; x++)
                        eb[k][x] = (int32_t)((uint32_t)eb[k][x] + (uint32_t)(int32_t)((I_LFTG_DELTA * (ob[ol][x] + (int64_t)ob[or][x]) + (1 << 15)) >> 16));
                }

                for (int k = 0; k < n_even; k++)
                    memcpy(t + (ptrdiff_t)k * w + x0, eb[k], bw * sizeof(int32_t));
                for (int k = 0; k < n_odd; k++)
                    memcpy(t + (ptrdiff_t)(n_even + k) * w + x0, ob[k], bw * sizeof(int32_t));
            }
        } else if (s->dwt_ver_fwd_97_int_loop) {
            int n_even = (lv + 1 - mv) >> 1;
            int n_odd  = (lv + mv) >> 1;
            ptrdiff_t src_stride_b = (ptrdiff_t)w * sizeof(int32_t);
            ptrdiff_t dst_stride   = strip_w;
            ptrdiff_t dst_stride_b = dst_stride * sizeof(int32_t);
            int32_t *tmp_e = s->i_linebuf;
            int32_t *tmp_o = s->i_linebuf + (ptrdiff_t)n_even * dst_stride;
            DECLARE_ALIGNED(64, int32_t, state)[4 * FF_DWT_VER_STRIP_MAX];
            int32_t *st0 = state;
            int32_t *st1 = state + FF_DWT_VER_STRIP_MAX;
            int32_t *st2 = state + 2 * FF_DWT_VER_STRIP_MAX;
            int32_t *st3 = state + 3 * FF_DWT_VER_STRIP_MAX;

            for (int x0 = 0; x0 < lh; x0 += strip_w) {
                int bw = FFMIN(strip_w, lh - x0);
                int32_t *src = t + x0;

                if (is_first && use_fused_shift)
                    s->dwt_preshift_97(src, src_stride_b, bw, lv);

                if (!mv) {
                    const int32_t *r1 = src + w;
                    const int32_t *r2 = src + 2 * (ptrdiff_t)w;
                    const int32_t *r3 = src + 3 * (ptrdiff_t)w;
                    const int32_t *r4 = src + 4 * (ptrdiff_t)w;
                    for (int x = 0; x < bw; x++) {
                        int32_t e00 = src[x];
                        int32_t o00 = r1[x];
                        int32_t e01 = r2[x];
                        int32_t o01 = r3[x];
                        int32_t e02 = r4[x];
                        int64_t s0  = e00 + (int64_t)e01;
                        int32_t o10 = (int32_t)((uint32_t)o00 - (uint32_t)(int32_t)s0 - (uint32_t)(int32_t)((I_LFTG_ALPHA_PRIME * s0 + (1 << 15)) >> 16));
                        int32_t e10 = (int32_t)((uint32_t)e00 - (uint32_t)(int32_t)((I_LFTG_BETA * (o10 + (int64_t)o10) + (1 << 15)) >> 16));
                        int64_t s1  = e01 + (int64_t)e02;
                        int32_t o11 = (int32_t)((uint32_t)o01 - (uint32_t)(int32_t)s1 - (uint32_t)(int32_t)((I_LFTG_ALPHA_PRIME * s1 + (1 << 15)) >> 16));
                        int32_t e11 = (int32_t)((uint32_t)e01 - (uint32_t)(int32_t)((I_LFTG_BETA  * (o10 + (int64_t)o11) + (1 << 15)) >> 16));
                        int32_t o20 = (int32_t)((uint32_t)o10 + (uint32_t)(int32_t)((I_LFTG_GAMMA * (e10 + (int64_t)e11) + (1 << 15)) >> 16));
                        int32_t e20 = (int32_t)((uint32_t)e10 + (uint32_t)(int32_t)((I_LFTG_DELTA * (o20 + (int64_t)o20) + (1 << 15)) >> 16));
                        tmp_e[x] = e20;
                        tmp_o[x] = o20;
                        st0[x]   = e02;
                        st1[x]   = o11;
                        st2[x]   = e11;
                        st3[x]   = o20;
                    }
                    s->dwt_ver_fwd_97_int_loop(src + 5 * (ptrdiff_t)w, src_stride_b,
                                               tmp_e + dst_stride, tmp_o + dst_stride,
                                               dst_stride_b, state, bw, n_even - 3);
                } else {
                    const int32_t *r1 = src + w;
                    const int32_t *r2 = src + 2 * (ptrdiff_t)w;
                    const int32_t *r3 = src + 3 * (ptrdiff_t)w;
                    for (int x = 0; x < bw; x++) {
                        int32_t o00 = src[x];
                        int32_t e00 = r1[x];
                        int32_t o01 = r2[x];
                        int32_t e01 = r3[x];
                        int64_t s0  = e00 + (int64_t)e00;
                        int32_t o10 = (int32_t)((uint32_t)o00 - (uint32_t)(int32_t)s0 - (uint32_t)(int32_t)((I_LFTG_ALPHA_PRIME * s0 + (1 << 15)) >> 16));
                        int64_t s1  = e00 + (int64_t)e01;
                        int32_t o11 = (int32_t)((uint32_t)o01 - (uint32_t)(int32_t)s1 - (uint32_t)(int32_t)((I_LFTG_ALPHA_PRIME * s1 + (1 << 15)) >> 16));
                        int32_t e10 = (int32_t)((uint32_t)e00 - (uint32_t)(int32_t)((I_LFTG_BETA  * (o10 + (int64_t)o11) + (1 << 15)) >> 16));
                        int32_t o20 = (int32_t)((uint32_t)o10 + (uint32_t)(int32_t)((I_LFTG_GAMMA * (e10 + (int64_t)e10) + (1 << 15)) >> 16));
                        tmp_o[x] = o20;
                        st0[x]   = e01;
                        st1[x]   = o11;
                        st2[x]   = e10;
                        st3[x]   = o20;
                    }
                    s->dwt_ver_fwd_97_int_loop(src + 4 * (ptrdiff_t)w, src_stride_b,
                                               tmp_e, tmp_o + dst_stride,
                                               dst_stride_b, state, bw, n_even - 2);
                }

                if (((mv + lv - 1) & 1) == 0) {
                    int32_t *out_em2 = tmp_e + (ptrdiff_t)(n_even - 2) * dst_stride;
                    int32_t *out_em1 = tmp_e + (ptrdiff_t)(n_even - 1) * dst_stride;
                    int32_t *out_om1 = tmp_o + (ptrdiff_t)(n_odd  - 1) * dst_stride;
                    for (int x = 0; x < bw; x++) {
                        int32_t ep  = st0[x];
                        int32_t o1p = st1[x];
                        int32_t e1p = st2[x];
                        int32_t o2p = st3[x];
                        int32_t e1c = (int32_t)((uint32_t)ep  - (uint32_t)(int32_t)((I_LFTG_BETA  * (o1p + (int64_t)o1p) + (1 << 15)) >> 16));
                        int32_t o2c = (int32_t)((uint32_t)o1p + (uint32_t)(int32_t)((I_LFTG_GAMMA * (e1p + (int64_t)e1c) + (1 << 15)) >> 16));
                        int32_t e2p = (int32_t)((uint32_t)e1p + (uint32_t)(int32_t)((I_LFTG_DELTA * (o2p + (int64_t)o2c) + (1 << 15)) >> 16));
                        int32_t e2c = (int32_t)((uint32_t)e1c + (uint32_t)(int32_t)((I_LFTG_DELTA * (o2c + (int64_t)o2c) + (1 << 15)) >> 16));
                        out_om1[x] = o2c;
                        out_em2[x] = e2p;
                        out_em1[x] = e2c;
                    }
                } else {
                    const int32_t *o_last = src + (ptrdiff_t)(lv - 1) * w;
                    int32_t *out_em2 = tmp_e + (ptrdiff_t)(n_even - 2) * dst_stride;
                    int32_t *out_em1 = tmp_e + (ptrdiff_t)(n_even - 1) * dst_stride;
                    int32_t *out_om2 = tmp_o + (ptrdiff_t)(n_odd  - 2) * dst_stride;
                    int32_t *out_om1 = tmp_o + (ptrdiff_t)(n_odd  - 1) * dst_stride;
                    for (int x = 0; x < bw; x++) {
                        int32_t ep  = st0[x];
                        int32_t o1p = st1[x];
                        int32_t e1p = st2[x];
                        int32_t o2p = st3[x];
                        int64_t sl  = ep + (int64_t)ep;
                        int32_t o1l = (int32_t)((uint32_t)o_last[x] - (uint32_t)(int32_t)sl - (uint32_t)(int32_t)((I_LFTG_ALPHA_PRIME * sl + (1 << 15)) >> 16));
                        int32_t e1c = (int32_t)((uint32_t)ep  - (uint32_t)(int32_t)((I_LFTG_BETA  * (o1p + (int64_t)o1l) + (1 << 15)) >> 16));
                        int32_t o2c = (int32_t)((uint32_t)o1p + (uint32_t)(int32_t)((I_LFTG_GAMMA * (e1p + (int64_t)e1c) + (1 << 15)) >> 16));
                        int32_t e2p = (int32_t)((uint32_t)e1p + (uint32_t)(int32_t)((I_LFTG_DELTA * (o2p + (int64_t)o2c) + (1 << 15)) >> 16));
                        int32_t o2l = (int32_t)((uint32_t)o1l + (uint32_t)(int32_t)((I_LFTG_GAMMA * (e1c + (int64_t)e1c) + (1 << 15)) >> 16));
                        int32_t e2c = (int32_t)((uint32_t)e1c + (uint32_t)(int32_t)((I_LFTG_DELTA * (o2c + (int64_t)o2l) + (1 << 15)) >> 16));
                        out_om2[x] = o2c;
                        out_om1[x] = o2l;
                        out_em2[x] = e2p;
                        out_em1[x] = e2c;
                    }
                }

                for (int y = 0; y < lv; y++)
                    memcpy(t + (ptrdiff_t)y * w + x0, tmp_e + (ptrdiff_t)y * dst_stride,
                           bw * sizeof(int32_t));
            }
        } else {
            int *line = s->i_linebuf + 5;
            int *l = line + mv;
            if (is_first && use_fused_shift)
                s->dwt_preshift_97(t, (ptrdiff_t)w * sizeof(int32_t), lh, lv);
            for (lp = 0; lp < lh; lp++) {
                int i, j = 0;
                for (i = 0; i < lv; i++)
                    l[i] = t[w * i + lp];

                sd_1d97_int(line, mv, mv + lv);

                for (i = mv; i < lv; i += 2, j++)
                    t[w * j + lp] = l[i];
                for (i = 1 - mv; i < lv; i += 2, j++)
                    t[w * j + lp] = l[i];
            }
        }

        // HOR_SD + L1-hot fused unshift of completed high-pass (and final LL) subbands
        if (s->dwt_hor_fwd_97_int) {
            int n_even_h = (lh + 1 - mh) >> 1;
            int n_even_v = (lv + 1 - mv) >> 1;
            for (lp = 0; lp < lv; lp++) {
                int32_t *row = t + (ptrdiff_t)w * lp;
                s->dwt_hor_fwd_97_int(row, s->i_linebuf, lh, mh);
                if (use_fused_shift) {
                    if (lev == 0 || lp >= n_even_v)
                        s->dwt_unshift_97(row, lh);
                    else if (lh > n_even_h)
                        s->dwt_unshift_97(row + n_even_h, lh - n_even_h);
                }
            }
        } else {
            int *line = s->i_linebuf + 5;
            int *l = line + mh;
            for (lp = 0; lp < lv; lp++) {
                int i, j = 0;
                for (i = 0; i < lh; i++)
                    l[i] = t[w * lp + i];

                sd_1d97_int(line, mh, mh + lh);

                for (i = mh; i < lh; i += 2, j++)
                    t[w * lp + j] = l[i];
                for (i = 1 - mh; i < lh; i += 2, j++)
                    t[w * lp + j] = l[i];
            }
        }
    }

    if (!use_fused_shift) {
        for (int i = 0; i < w * h; i++)
            t[i] = (t[i] + ((1 << I_PRESHIFT) >> 1)) >> I_PRESHIFT;
    }
}

static void sr_1d53(unsigned *p, int i0, int i1)
{
    int i;

    if (i1 <= i0 + 1) {
        if (i0 == 1)
            p[1] = (int)p[1] >> 1;
        return;
    }

    extend53(p, i0, i1);

    for (i = (i0 >> 1); i < (i1 >> 1) + 1; i++)
        p[2 * i] -= (int)(p[2 * i - 1] + p[2 * i + 1] + 2) >> 2;
    for (i = (i0 >> 1); i < (i1 >> 1); i++)
        p[2 * i + 1] += (int)(p[2 * i] + p[2 * i + 2]) >> 1;
}

static void dwt_decode53(DWTContext *s, int *t)
{
    int lev;
    int w = s->linelen[s->ndeclevels - 1][0];
    int strip_w = s->strip_w;

    for (lev = 0; lev < s->ndeclevels; lev++) {
        int lh = s->linelen[lev][0],
            lv = s->linelen[lev][1],
            mh = s->mod[lev][0],
            mv = s->mod[lev][1],
            lp;

        if (lh <= 0 || lv <= 0)
            continue;

        // HOR_SD
        if (s->dwt_hor_53) {
            for (lp = 0; lp < lv; lp++)
                s->dwt_hor_53(t + (ptrdiff_t)w * lp, s->i_linebuf, lh, mh);
        } else {
            int32_t *line = s->i_linebuf + 3;
            int *l = line + mh;
            for (lp = 0; lp < lv; lp++) {
                int i, j = 0;
                for (i = mh; i < lh; i += 2, j++)
                    l[i] = t[w * lp + j];
                for (i = 1 - mh; i < lh; i += 2, j++)
                    l[i] = t[w * lp + j];

                sr_1d53((unsigned *)line, mh, mh + lh);

                for (i = 0; i < lh; i++)
                    t[w * lp + i] = l[i];
            }
        }

        // VER_SD (row-oriented)
        if (lv == 1) {
            if (mv) {
                for (lp = 0; lp < lh; lp++)
                    t[lp] >>= 1;
            }
        } else if (lv == 2) {
            int32_t *r0 = t;
            int32_t *r1 = t + w;
            for (lp = 0; lp < lh; lp++) {
                uint32_t o0 = r1[lp];
                uint32_t e1 = (uint32_t)r0[lp] - ((int32_t)(o0 + o0 + 2U) >> 2);
                uint32_t o1 = o0 + ((int32_t)(e1 + e1) >> 1);
                if (!mv) {
                    r0[lp] = e1;
                    r1[lp] = o1;
                } else {
                    r0[lp] = o1;
                    r1[lp] = e1;
                }
            }
        } else if (lv == 3) {
            int32_t *r0 = t;
            int32_t *r1 = t + w;
            int32_t *r2 = t + 2 * (ptrdiff_t)w;
            if (!mv) {
                for (lp = 0; lp < lh; lp++) {
                    uint32_t o0   = r2[lp];
                    uint32_t sub  = (int32_t)(o0 + o0 + 2U) >> 2;
                    uint32_t e1_0 = (uint32_t)r0[lp] - sub;
                    uint32_t e1_1 = (uint32_t)r1[lp] - sub;
                    uint32_t o1_0 = o0 + ((int32_t)(e1_0 + e1_1) >> 1);
                    r0[lp] = e1_0;
                    r1[lp] = o1_0;
                    r2[lp] = e1_1;
                }
            } else {
                for (lp = 0; lp < lh; lp++) {
                    uint32_t o0   = r1[lp];
                    uint32_t o1   = r2[lp];
                    uint32_t e1_0 = (uint32_t)r0[lp] - ((int32_t)(o0 + o1 + 2U) >> 2);
                    uint32_t add  = (int32_t)(e1_0 + e1_0) >> 1;
                    r0[lp] = o0 + add;
                    r1[lp] = e1_0;
                    r2[lp] = o1 + add;
                }
            }
        } else if (s->dwt_ver_53_loop) {
            int n_even = (lv + 1 - mv) >> 1;
            int n_odd  = (lv + mv) >> 1;
            ptrdiff_t src_stride_b = (ptrdiff_t)w * sizeof(int32_t);
            ptrdiff_t dst_stride   = strip_w;
            ptrdiff_t dst_stride_b = dst_stride * sizeof(int32_t);
            int32_t *tmp = s->i_linebuf;
            DECLARE_ALIGNED(32, int32_t, state)[2 * FF_DWT_VER_STRIP_MAX];
            int32_t *st0 = state;
            int32_t *st1 = state + FF_DWT_VER_STRIP_MAX;

            for (int x0 = 0; x0 < lh; x0 += strip_w) {
                int bw = FFMIN(strip_w, lh - x0);
                const int32_t *src_e = t + x0;
                const int32_t *src_o = t + (ptrdiff_t)n_even * w + x0;

                if (!mv) {
                    for (int x = 0; x < bw; x++) {
                        uint32_t o0 = src_o[x];
                        uint32_t e1 = (uint32_t)src_e[x] - ((int32_t)(o0 + o0 + 2U) >> 2);
                        tmp[x] = e1;
                        st0[x] = o0;
                        st1[x] = e1;
                    }
                    s->dwt_ver_53_loop(src_e + w, src_o + w, src_stride_b,
                                       tmp + dst_stride, dst_stride_b,
                                       state, bw, n_odd - 1);
                } else {
                    const int32_t *src_o1 = src_o + w;
                    int32_t *tmp1 = tmp + dst_stride;
                    for (int x = 0; x < bw; x++) {
                        uint32_t o0   = src_o[x];
                        uint32_t o1   = src_o1[x];
                        uint32_t e1   = (uint32_t)src_e[x] - ((int32_t)(o0 + o1 + 2U) >> 2);
                        uint32_t o1_0 = o0 + ((int32_t)(e1 + e1) >> 1);
                        tmp[x]  = o1_0;
                        tmp1[x] = e1;
                        st0[x]  = o1;
                        st1[x]  = e1;
                    }
                    s->dwt_ver_53_loop(src_e + w, src_o + 2 * (ptrdiff_t)w, src_stride_b,
                                       tmp + 2 * dst_stride, dst_stride_b,
                                       state, bw, n_odd - 2);
                }

                if (((mv + lv - 1) & 1) == 1) {
                    int32_t *out_last = tmp + (ptrdiff_t)(lv - 1) * dst_stride;
                    for (int x = 0; x < bw; x++)
                        out_last[x] = (uint32_t)st0[x] + ((int32_t)((uint32_t)st1[x] + (uint32_t)st1[x]) >> 1);
                } else {
                    const int32_t *e_last = src_e + (ptrdiff_t)(n_even - 1) * w;
                    int32_t *out_prev = tmp + (ptrdiff_t)(lv - 2) * dst_stride;
                    int32_t *out_last = tmp + (ptrdiff_t)(lv - 1) * dst_stride;
                    for (int x = 0; x < bw; x++) {
                        uint32_t op = st0[x];
                        uint32_t e1 = (uint32_t)e_last[x] - ((int32_t)(op + op + 2U) >> 2);
                        out_last[x] = e1;
                        out_prev[x] = op + ((int32_t)((uint32_t)st1[x] + e1) >> 1);
                    }
                }

                for (int y = 0; y < lv; y++)
                    memcpy(t + (ptrdiff_t)y * w + x0, tmp + (ptrdiff_t)y * dst_stride,
                           bw * sizeof(int32_t));
            }
        } else {
            int32_t *line = s->i_linebuf + 3;
            int *l = line + mv;
            for (lp = 0; lp < lh; lp++) {
                int i, j = 0;
                for (i = mv; i < lv; i += 2, j++)
                    l[i] = t[w * j + lp];
                for (i = 1 - mv; i < lv; i += 2, j++)
                    l[i] = t[w * j + lp];

                sr_1d53((unsigned *)line, mv, mv + lv);

                for (i = 0; i < lv; i++)
                    t[w * i + lp] = l[i];
            }
        }
    }
}

static void sr_1d97_float(float *p, int i0, int i1)
{
    int i;

    if (i1 <= i0 + 1) {
        if (i0 == 1)
            p[1] *= F_LFTG_K/2;
        else
            p[0] *= F_LFTG_X;
        return;
    }

    extend97_float(p, i0, i1);

    for (i = (i0 >> 1) - 1; i < (i1 >> 1) + 2; i++)
        p[2 * i]     -= F_LFTG_DELTA * (p[2 * i - 1] + p[2 * i + 1]);
    /* step 4 */
    for (i = (i0 >> 1) - 1; i < (i1 >> 1) + 1; i++)
        p[2 * i + 1] -= F_LFTG_GAMMA * (p[2 * i]     + p[2 * i + 2]);
    /*step 5*/
    for (i = (i0 >> 1); i < (i1 >> 1) + 1; i++)
        p[2 * i]     += F_LFTG_BETA  * (p[2 * i - 1] + p[2 * i + 1]);
    /* step 6 */
    for (i = (i0 >> 1); i < (i1 >> 1); i++)
        p[2 * i + 1] += F_LFTG_ALPHA * (p[2 * i]     + p[2 * i + 2]);
}

static void dwt_decode97_float(DWTContext *s, float *t)
{
    int lev;
    int w       = s->linelen[s->ndeclevels - 1][0];
    int strip_w = s->strip_w;
    float *data = t;

    for (lev = 0; lev < s->ndeclevels; lev++) {
        int lh = s->linelen[lev][0],
            lv = s->linelen[lev][1],
            mh = s->mod[lev][0],
            mv = s->mod[lev][1],
            lp;

        if (lh <= 0 || lv <= 0)
            continue;

        // HOR_SD
        if (s->dwt_hor_97_float) {
            for (lp = 0; lp < lv; lp++)
                s->dwt_hor_97_float(data + (ptrdiff_t)w * lp, s->f_linebuf, lh, mh);
        } else {
            float *line = s->f_linebuf + 5;
            float *l = line + mh;
            for (lp = 0; lp < lv; lp++) {
                int i, j = 0;
                for (i = mh; i < lh; i += 2, j++)
                    l[i] = data[w * lp + j];
                for (i = 1 - mh; i < lh; i += 2, j++)
                    l[i] = data[w * lp + j];

                sr_1d97_float(line, mh, mh + lh);

                for (i = 0; i < lh; i++)
                    data[w * lp + i] = l[i];
            }
        }

        // VER_SD (row-oriented)
        if (lv == 1) {
            float scale = mv ? (F_LFTG_K / 2.0f) : F_LFTG_X;
            for (lp = 0; lp < lh; lp++)
                data[lp] *= scale;
        } else if (lv < 6) {
            int n_even = (lv + 1 - mv) >> 1;
            int n_odd  = (lv + mv) >> 1;
            float eb[3][FF_DWT_VER_STRIP_MAX];
            float ob[3][FF_DWT_VER_STRIP_MAX];

            for (int x0 = 0; x0 < lh; x0 += strip_w) {
                int bw = FFMIN(strip_w, lh - x0);
                for (int k = 0; k < n_even; k++)
                    memcpy(eb[k], data + (ptrdiff_t)k * w + x0, bw * sizeof(float));
                for (int k = 0; k < n_odd; k++)
                    memcpy(ob[k], data + (ptrdiff_t)(n_even + k) * w + x0, bw * sizeof(float));

                for (int k = 0; k < n_even; k++) {
                    int ol = mv ? k : FFMAX(k - 1, 0);
                    int or = mv ? FFMIN(k + 1, n_odd - 1) : FFMIN(k, n_odd - 1);
                    for (int x = 0; x < bw; x++)
                        eb[k][x] -= F_LFTG_DELTA * (ob[ol][x] + ob[or][x]);
                }
                for (int k = 0; k < n_odd; k++) {
                    int el = mv ? FFMAX(k - 1, 0) : k;
                    int er = mv ? FFMIN(k, n_even - 1) : FFMIN(k + 1, n_even - 1);
                    for (int x = 0; x < bw; x++)
                        ob[k][x] -= F_LFTG_GAMMA * (eb[el][x] + eb[er][x]);
                }
                for (int k = 0; k < n_even; k++) {
                    int ol = mv ? k : FFMAX(k - 1, 0);
                    int or = mv ? FFMIN(k + 1, n_odd - 1) : FFMIN(k, n_odd - 1);
                    for (int x = 0; x < bw; x++)
                        eb[k][x] += F_LFTG_BETA * (ob[ol][x] + ob[or][x]);
                }
                for (int k = 0; k < n_odd; k++) {
                    int el = mv ? FFMAX(k - 1, 0) : k;
                    int er = mv ? FFMIN(k, n_even - 1) : FFMIN(k + 1, n_even - 1);
                    for (int x = 0; x < bw; x++)
                        ob[k][x] += F_LFTG_ALPHA * (eb[el][x] + eb[er][x]);
                }

                for (int k = 0; k < n_even; k++)
                    memcpy(data + (ptrdiff_t)(2 * k + mv) * w + x0, eb[k], bw * sizeof(float));
                for (int k = 0; k < n_odd; k++)
                    memcpy(data + (ptrdiff_t)(2 * k + (1 - mv)) * w + x0, ob[k], bw * sizeof(float));
            }
        } else if (s->dwt_ver_97_float_loop) {
            int n_even = (lv + 1 - mv) >> 1;
            int n_odd  = (lv + mv) >> 1;
            ptrdiff_t src_stride_b = (ptrdiff_t)w * sizeof(float);
            ptrdiff_t dst_stride   = strip_w;
            ptrdiff_t dst_stride_b = dst_stride * sizeof(float);
            float *tmp = s->f_linebuf;
            DECLARE_ALIGNED(32, float, state)[4 * FF_DWT_VER_STRIP_MAX];
            float *st0 = state;
            float *st1 = state + FF_DWT_VER_STRIP_MAX;
            float *st2 = state + 2 * FF_DWT_VER_STRIP_MAX;
            float *st3 = state + 3 * FF_DWT_VER_STRIP_MAX;

            for (int x0 = 0; x0 < lh; x0 += strip_w) {
                int bw = FFMIN(strip_w, lh - x0);
                const float *src_e = data + x0;
                const float *src_o = data + (ptrdiff_t)n_even * w + x0;

                if (!mv) {
                    const float *e1_src = src_e + w;
                    const float *o1_src = src_o + w;
                    for (int x = 0; x < bw; x++) {
                        float o0  = src_o[x];
                        float o1  = o1_src[x];
                        float e10 = src_e[x]  - F_LFTG_DELTA * (o0 + o0);
                        float e11 = e1_src[x] - F_LFTG_DELTA * (o0 + o1);
                        float o10 = o0        - F_LFTG_GAMMA * (e10 + e11);
                        float e20 = e10       + F_LFTG_BETA  * (o10 + o10);
                        tmp[x] = e20;
                        st0[x] = o1;
                        st1[x] = e11;
                        st2[x] = o10;
                        st3[x] = e20;
                    }
                    s->dwt_ver_97_float_loop(src_e + 2 * (ptrdiff_t)w, src_o + 2 * (ptrdiff_t)w,
                                             src_stride_b, tmp + dst_stride, dst_stride_b,
                                             state, bw, n_odd - 2);
                } else {
                    const float *e1_src = src_e + w;
                    const float *o1_src = src_o + w;
                    const float *o2_src = src_o + 2 * (ptrdiff_t)w;
                    float *tmp1 = tmp + dst_stride;
                    for (int x = 0; x < bw; x++) {
                        float o0  = src_o[x];
                        float o1  = o1_src[x];
                        float o2  = o2_src[x];
                        float e10 = src_e[x]  - F_LFTG_DELTA * (o0 + o1);
                        float o10 = o0        - F_LFTG_GAMMA * (e10 + e10);
                        float e11 = e1_src[x] - F_LFTG_DELTA * (o1 + o2);
                        float o11 = o1        - F_LFTG_GAMMA * (e10 + e11);
                        float e20 = e10       + F_LFTG_BETA  * (o10 + o11);
                        float o20 = o10       + F_LFTG_ALPHA * (e20 + e20);
                        tmp[x]  = o20;
                        tmp1[x] = e20;
                        st0[x]  = o2;
                        st1[x]  = e11;
                        st2[x]  = o11;
                        st3[x]  = e20;
                    }
                    s->dwt_ver_97_float_loop(src_e + 2 * (ptrdiff_t)w, src_o + 3 * (ptrdiff_t)w,
                                             src_stride_b, tmp + 2 * dst_stride, dst_stride_b,
                                             state, bw, n_odd - 3);
                }

                if (((mv + lv - 1) & 1) == 1) {
                    float *out_m3 = tmp + (ptrdiff_t)(lv - 3) * dst_stride;
                    float *out_m2 = tmp + (ptrdiff_t)(lv - 2) * dst_stride;
                    float *out_m1 = tmp + (ptrdiff_t)(lv - 1) * dst_stride;
                    for (int x = 0; x < bw; x++) {
                        float op  = st0[x];
                        float e1p = st1[x];
                        float o1p = st2[x];
                        float e2p = st3[x];
                        float o1c = op  - F_LFTG_GAMMA * (e1p + e1p);
                        float e2c = e1p + F_LFTG_BETA  * (o1p + o1c);
                        float o2p = o1p + F_LFTG_ALPHA * (e2p + e2c);
                        float o2c = o1c + F_LFTG_ALPHA * (e2c + e2c);
                        out_m3[x] = o2p;
                        out_m2[x] = e2c;
                        out_m1[x] = o2c;
                    }
                } else {
                    const float *e_last = src_e + (ptrdiff_t)(n_even - 1) * w;
                    float *out_m4 = tmp + (ptrdiff_t)(lv - 4) * dst_stride;
                    float *out_m3 = tmp + (ptrdiff_t)(lv - 3) * dst_stride;
                    float *out_m2 = tmp + (ptrdiff_t)(lv - 2) * dst_stride;
                    float *out_m1 = tmp + (ptrdiff_t)(lv - 1) * dst_stride;
                    for (int x = 0; x < bw; x++) {
                        float op  = st0[x];
                        float e1p = st1[x];
                        float o1p = st2[x];
                        float e2p = st3[x];
                        float e1l = e_last[x] - F_LFTG_DELTA * (op  + op);
                        float o1c = op        - F_LFTG_GAMMA * (e1p + e1l);
                        float e2c = e1p       + F_LFTG_BETA  * (o1p + o1c);
                        float o2p = o1p       + F_LFTG_ALPHA * (e2p + e2c);
                        float e2l = e1l       + F_LFTG_BETA  * (o1c + o1c);
                        float o2c = o1c       + F_LFTG_ALPHA * (e2c + e2l);
                        out_m4[x] = o2p;
                        out_m3[x] = e2c;
                        out_m2[x] = o2c;
                        out_m1[x] = e2l;
                    }
                }

                for (int y = 0; y < lv; y++)
                    memcpy(data + (ptrdiff_t)y * w + x0, tmp + (ptrdiff_t)y * dst_stride,
                           bw * sizeof(float));
            }
        } else {
            float *line = s->f_linebuf + 5;
            float *l = line + mv;
            for (lp = 0; lp < lh; lp++) {
                int i, j = 0;
                for (i = mv; i < lv; i += 2, j++)
                    l[i] = data[w * j + lp];
                for (i = 1 - mv; i < lv; i += 2, j++)
                    l[i] = data[w * j + lp];

                sr_1d97_float(line, mv, mv + lv);

                for (i = 0; i < lv; i++)
                    data[w * i + lp] = l[i];
            }
        }
    }
}

static void sr_1d97_int(int32_t *p, int i0, int i1)
{
    int i;

    if (i1 <= i0 + 1) {
        if (i0 == 1)
            p[1] = (p[1] * I_LFTG_K + (1<<16)) >> 17;
        else
            p[0] = (p[0] * I_LFTG_X + (1<<15)) >> 16;
        return;
    }

    extend97_int(p, i0, i1);

    for (i = (i0 >> 1) - 1; i < (i1 >> 1) + 2; i++)
        p[2 * i]     -= (I_LFTG_DELTA * (p[2 * i - 1] + (int64_t)p[2 * i + 1]) + (1 << 15)) >> 16;
    /* step 4 */
    for (i = (i0 >> 1) - 1; i < (i1 >> 1) + 1; i++)
        p[2 * i + 1] -= (I_LFTG_GAMMA * (p[2 * i]     + (int64_t)p[2 * i + 2]) + (1 << 15)) >> 16;
    /*step 5*/
    for (i = (i0 >> 1); i < (i1 >> 1) + 1; i++)
        p[2 * i]     += (I_LFTG_BETA  * (p[2 * i - 1] + (int64_t)p[2 * i + 1]) + (1 << 15)) >> 16;
    /* step 6 */
    for (i = (i0 >> 1); i < (i1 >> 1); i++) {
        const int64_t sum = p[2 * i] + (int64_t) p[2 * i + 2];
        p[2 * i + 1] += sum;
        p[2 * i + 1] += (I_LFTG_ALPHA_PRIME * sum + (1 << 15)) >> 16;
    }
}

static void dwt_decode97_int(DWTContext *s, int32_t *t)
{
    int lev;
    int w       = s->linelen[s->ndeclevels - 1][0];
    int h       = s->linelen[s->ndeclevels - 1][1];
    int strip_w = s->strip_w;
    int preshifted = 0;
    int32_t *data = t;

    for (lev = 0; lev < s->ndeclevels; lev++) {
        int lh = s->linelen[lev][0],
            lv = s->linelen[lev][1],
            mh = s->mod[lev][0],
            mv = s->mod[lev][1],
            lp;
        int is_last = (lev == s->ndeclevels - 1);

        if (lh <= 0 || lv <= 0)
            continue;

        // HOR_SD
        if (s->dwt_hor_97_int) {
            for (lp = 0; lp < lv; lp++)
                s->dwt_hor_97_int(data + (ptrdiff_t)w * lp, s->i_linebuf, lh, mh);
        } else {
            int32_t *line = s->i_linebuf + 5;
            int32_t *l = line + mh;
            for (lp = 0; lp < lv; lp++) {
                int i, j = 0;
                for (i = mh; i < lh; i += 2, j++)
                    l[i] = data[w * lp + j];
                for (i = 1 - mh; i < lh; i += 2, j++)
                    l[i] = data[w * lp + j];

                sr_1d97_int(line, mh, mh + lh);

                for (i = 0; i < lh; i++)
                    data[w * lp + i] = l[i];
            }
        }

        // VER_SD (row-oriented)
        if (lv == 1) {
            if (mv) {
                for (lp = 0; lp < lh; lp++)
                    data[lp] = (data[lp] * I_LFTG_K + (1 << 16)) >> 17;
            } else {
                for (lp = 0; lp < lh; lp++)
                    data[lp] = (data[lp] * I_LFTG_X + (1 << 15)) >> 16;
            }
        } else if (lv < 6) {
            int n_even = (lv + 1 - mv) >> 1;
            int n_odd  = (lv + mv) >> 1;
            int32_t eb[3][FF_DWT_VER_STRIP_MAX];
            int32_t ob[3][FF_DWT_VER_STRIP_MAX];

            for (int x0 = 0; x0 < lh; x0 += strip_w) {
                int bw = FFMIN(strip_w, lh - x0);
                for (int k = 0; k < n_even; k++)
                    memcpy(eb[k], data + (ptrdiff_t)k * w + x0, bw * sizeof(int32_t));
                for (int k = 0; k < n_odd; k++)
                    memcpy(ob[k], data + (ptrdiff_t)(n_even + k) * w + x0, bw * sizeof(int32_t));

                for (int k = 0; k < n_even; k++) {
                    int ol = mv ? k : FFMAX(k - 1, 0);
                    int or = mv ? FFMIN(k + 1, n_odd - 1) : FFMIN(k, n_odd - 1);
                    for (int x = 0; x < bw; x++)
                        eb[k][x] -= (int32_t)((I_LFTG_DELTA * (ob[ol][x] + (int64_t)ob[or][x]) + (1 << 15)) >> 16);
                }
                for (int k = 0; k < n_odd; k++) {
                    int el = mv ? FFMAX(k - 1, 0) : k;
                    int er = mv ? FFMIN(k, n_even - 1) : FFMIN(k + 1, n_even - 1);
                    for (int x = 0; x < bw; x++)
                        ob[k][x] -= (int32_t)((I_LFTG_GAMMA * (eb[el][x] + (int64_t)eb[er][x]) + (1 << 15)) >> 16);
                }
                for (int k = 0; k < n_even; k++) {
                    int ol = mv ? k : FFMAX(k - 1, 0);
                    int or = mv ? FFMIN(k + 1, n_odd - 1) : FFMIN(k, n_odd - 1);
                    for (int x = 0; x < bw; x++)
                        eb[k][x] += (int32_t)((I_LFTG_BETA * (ob[ol][x] + (int64_t)ob[or][x]) + (1 << 15)) >> 16);
                }
                for (int k = 0; k < n_odd; k++) {
                    int el = mv ? FFMAX(k - 1, 0) : k;
                    int er = mv ? FFMIN(k, n_even - 1) : FFMIN(k + 1, n_even - 1);
                    for (int x = 0; x < bw; x++) {
                        int64_t sum = eb[el][x] + (int64_t)eb[er][x];
                        ob[k][x] += (int32_t)sum + (int32_t)((I_LFTG_ALPHA_PRIME * sum + (1 << 15)) >> 16);
                    }
                }

                for (int k = 0; k < n_even; k++)
                    memcpy(data + (ptrdiff_t)(2 * k + mv) * w + x0, eb[k], bw * sizeof(int32_t));
                for (int k = 0; k < n_odd; k++)
                    memcpy(data + (ptrdiff_t)(2 * k + (1 - mv)) * w + x0, ob[k], bw * sizeof(int32_t));
            }
        } else if (s->dwt_ver_97_int_loop) {
            int n_even = (lv + 1 - mv) >> 1;
            int n_odd  = (lv + mv) >> 1;
            ptrdiff_t src_stride_b = (ptrdiff_t)w * sizeof(int32_t);
            ptrdiff_t dst_stride   = strip_w;
            ptrdiff_t dst_stride_b = dst_stride * sizeof(int32_t);
            int32_t *tmp = s->i_linebuf;
            DECLARE_ALIGNED(32, int32_t, state)[4 * FF_DWT_VER_STRIP_MAX];
            int32_t *st0 = state;
            int32_t *st1 = state + FF_DWT_VER_STRIP_MAX;
            int32_t *st2 = state + 2 * FF_DWT_VER_STRIP_MAX;
            int32_t *st3 = state + 3 * FF_DWT_VER_STRIP_MAX;

            for (int x0 = 0; x0 < lh; x0 += strip_w) {
                int bw = FFMIN(strip_w, lh - x0);
                const int32_t *src_e = data + x0;
                const int32_t *src_o = data + (ptrdiff_t)n_even * w + x0;

                if (!mv) {
                    const int32_t *e1_src = src_e + w;
                    const int32_t *o1_src = src_o + w;
                    for (int x = 0; x < bw; x++) {
                        int32_t o0  = src_o[x];
                        int32_t o1  = o1_src[x];
                        int32_t e10 = src_e[x]  - (int32_t)((I_LFTG_DELTA * (o0  + (int64_t)o0)  + (1 << 15)) >> 16);
                        int32_t e11 = e1_src[x] - (int32_t)((I_LFTG_DELTA * (o0  + (int64_t)o1)  + (1 << 15)) >> 16);
                        int32_t o10 = o0        - (int32_t)((I_LFTG_GAMMA * (e10 + (int64_t)e11) + (1 << 15)) >> 16);
                        int32_t e20 = e10       + (int32_t)((I_LFTG_BETA  * (o10 + (int64_t)o10) + (1 << 15)) >> 16);
                        tmp[x] = e20;
                        st0[x] = o1;
                        st1[x] = e11;
                        st2[x] = o10;
                        st3[x] = e20;
                    }
                    s->dwt_ver_97_int_loop(src_e + 2 * (ptrdiff_t)w, src_o + 2 * (ptrdiff_t)w,
                                           src_stride_b, tmp + dst_stride, dst_stride_b,
                                           state, bw, n_odd - 2);
                } else {
                    const int32_t *e1_src = src_e + w;
                    const int32_t *o1_src = src_o + w;
                    const int32_t *o2_src = src_o + 2 * (ptrdiff_t)w;
                    int32_t *tmp1 = tmp + dst_stride;
                    for (int x = 0; x < bw; x++) {
                        int32_t o0  = src_o[x];
                        int32_t o1  = o1_src[x];
                        int32_t o2  = o2_src[x];
                        int32_t e10 = src_e[x]  - (int32_t)((I_LFTG_DELTA * (o0  + (int64_t)o1)  + (1 << 15)) >> 16);
                        int32_t o10 = o0        - (int32_t)((I_LFTG_GAMMA * (e10 + (int64_t)e10) + (1 << 15)) >> 16);
                        int32_t e11 = e1_src[x] - (int32_t)((I_LFTG_DELTA * (o1  + (int64_t)o2)  + (1 << 15)) >> 16);
                        int32_t o11 = o1        - (int32_t)((I_LFTG_GAMMA * (e10 + (int64_t)e11) + (1 << 15)) >> 16);
                        int32_t e20 = e10       + (int32_t)((I_LFTG_BETA  * (o10 + (int64_t)o11) + (1 << 15)) >> 16);
                        int64_t s0  = e20 + (int64_t)e20;
                        int32_t o20 = o10 + (int32_t)s0 + (int32_t)((I_LFTG_ALPHA_PRIME * s0 + (1 << 15)) >> 16);
                        tmp[x]  = o20;
                        tmp1[x] = e20;
                        st0[x]  = o2;
                        st1[x]  = e11;
                        st2[x]  = o11;
                        st3[x]  = e20;
                    }
                    s->dwt_ver_97_int_loop(src_e + 2 * (ptrdiff_t)w, src_o + 3 * (ptrdiff_t)w,
                                           src_stride_b, tmp + 2 * dst_stride, dst_stride_b,
                                           state, bw, n_odd - 3);
                }

                if (((mv + lv - 1) & 1) == 1) {
                    int32_t *out_m3 = tmp + (ptrdiff_t)(lv - 3) * dst_stride;
                    int32_t *out_m2 = tmp + (ptrdiff_t)(lv - 2) * dst_stride;
                    int32_t *out_m1 = tmp + (ptrdiff_t)(lv - 1) * dst_stride;
                    for (int x = 0; x < bw; x++) {
                        int32_t op  = st0[x];
                        int32_t e1p = st1[x];
                        int32_t o1p = st2[x];
                        int32_t e2p = st3[x];
                        int32_t o1c = op  - (int32_t)((I_LFTG_GAMMA * (e1p + (int64_t)e1p) + (1 << 15)) >> 16);
                        int32_t e2c = e1p + (int32_t)((I_LFTG_BETA  * (o1p + (int64_t)o1c) + (1 << 15)) >> 16);
                        int64_t sp  = e2p + (int64_t)e2c;
                        int64_t sc  = e2c + (int64_t)e2c;
                        out_m3[x] = o1p + (int32_t)sp + (int32_t)((I_LFTG_ALPHA_PRIME * sp + (1 << 15)) >> 16);
                        out_m2[x] = e2c;
                        out_m1[x] = o1c + (int32_t)sc + (int32_t)((I_LFTG_ALPHA_PRIME * sc + (1 << 15)) >> 16);
                    }
                } else {
                    const int32_t *e_last = src_e + (ptrdiff_t)(n_even - 1) * w;
                    int32_t *out_m4 = tmp + (ptrdiff_t)(lv - 4) * dst_stride;
                    int32_t *out_m3 = tmp + (ptrdiff_t)(lv - 3) * dst_stride;
                    int32_t *out_m2 = tmp + (ptrdiff_t)(lv - 2) * dst_stride;
                    int32_t *out_m1 = tmp + (ptrdiff_t)(lv - 1) * dst_stride;
                    for (int x = 0; x < bw; x++) {
                        int32_t op  = st0[x];
                        int32_t e1p = st1[x];
                        int32_t o1p = st2[x];
                        int32_t e2p = st3[x];
                        int32_t e1l = e_last[x] - (int32_t)((I_LFTG_DELTA * (op  + (int64_t)op)  + (1 << 15)) >> 16);
                        int32_t o1c = op        - (int32_t)((I_LFTG_GAMMA * (e1p + (int64_t)e1l) + (1 << 15)) >> 16);
                        int32_t e2c = e1p       + (int32_t)((I_LFTG_BETA  * (o1p + (int64_t)o1c) + (1 << 15)) >> 16);
                        int64_t sp  = e2p + (int64_t)e2c;
                        int32_t e2l = e1l       + (int32_t)((I_LFTG_BETA  * (o1c + (int64_t)o1c) + (1 << 15)) >> 16);
                        int64_t sc  = e2c + (int64_t)e2l;
                        out_m4[x] = o1p + (int32_t)sp + (int32_t)((I_LFTG_ALPHA_PRIME * sp + (1 << 15)) >> 16);
                        out_m3[x] = e2c;
                        out_m2[x] = o1c + (int32_t)sc + (int32_t)((I_LFTG_ALPHA_PRIME * sc + (1 << 15)) >> 16);
                        out_m1[x] = e2l;
                    }
                }

                if (is_last) {
                    for (int y = 0; y < lv; y++) {
                        int32_t *dst_row = data + (ptrdiff_t)y * w + x0;
                        const int32_t *src_row = tmp + (ptrdiff_t)y * dst_stride;
                        for (int x = 0; x < bw; x++)
                            dst_row[x] = (int32_t)((uint32_t)src_row[x] + (1U << (I_PRESHIFT - 1))) >> I_PRESHIFT;
                    }
                } else {
                    for (int y = 0; y < lv; y++)
                        memcpy(data + (ptrdiff_t)y * w + x0, tmp + (ptrdiff_t)y * dst_stride,
                               bw * sizeof(int32_t));
                }
            }
            if (is_last)
                preshifted = 1;
        } else {
            int32_t *line = s->i_linebuf + 5;
            int32_t *l = line + mv;
            for (lp = 0; lp < lh; lp++) {
                int i, j = 0;
                for (i = mv; i < lv; i += 2, j++)
                    l[i] = data[w * j + lp];
                for (i = 1 - mv; i < lv; i += 2, j++)
                    l[i] = data[w * j + lp];

                sr_1d97_int(line, mv, mv + lv);

                for (i = 0; i < lv; i++)
                    data[w * i + lp] = l[i];
            }
        }
    }

    if (!preshifted) {
        for (int i = 0; i < w * h; i++)
            // We shift down by `I_PRESHIFT` because the input coefficients `datap[]` were shifted up by `I_PRESHIFT` to secure the precision
            data[i] = (int32_t)(data[i] + ((1LL<<(I_PRESHIFT))>>1)) >> (I_PRESHIFT);
    }
}

int ff_jpeg2000_dwt_init(DWTContext *s, int border[2][2],
                         int decomp_levels, int type)
{
    int i, j, lev = decomp_levels, maxlen, w, h, strip_w,
        b[2][2];
    size_t buf_elems;

    s->ndeclevels = decomp_levels;
    s->type       = type;
    s->dwt_hor_53              = NULL;
    s->dwt_hor_97_float        = NULL;
    s->dwt_hor_97_int          = NULL;
    s->dwt_ver_53_loop         = NULL;
    s->dwt_ver_97_float_loop   = NULL;
    s->dwt_ver_97_int_loop     = NULL;
    s->dwt_hor_fwd_53          = NULL;
    s->dwt_hor_fwd_97_int      = NULL;
    s->dwt_ver_fwd_53_loop     = NULL;
    s->dwt_ver_fwd_97_int_loop = NULL;
    s->dwt_preshift_97         = NULL;
    s->dwt_unshift_97          = NULL;

#if CONFIG_JPEG2000DSP
    {
        Jpeg2000DSPContext dsp;
        ff_jpeg2000dsp_init(&dsp);
        s->dwt_hor_53              = dsp.dwt_hor_53;
        s->dwt_hor_97_float        = dsp.dwt_hor_97_float;
        s->dwt_hor_97_int          = dsp.dwt_hor_97_int;
        s->dwt_ver_53_loop         = dsp.dwt_ver_53_loop;
        s->dwt_ver_97_float_loop   = dsp.dwt_ver_97_float_loop;
        s->dwt_ver_97_int_loop     = dsp.dwt_ver_97_int_loop;
        s->dwt_hor_fwd_53          = dsp.dwt_hor_fwd_53;
        s->dwt_hor_fwd_97_int      = dsp.dwt_hor_fwd_97_int;
        s->dwt_ver_fwd_53_loop     = dsp.dwt_ver_fwd_53_loop;
        s->dwt_ver_fwd_97_int_loop = dsp.dwt_ver_fwd_97_int_loop;
        s->dwt_preshift_97         = dsp.dwt_preshift_97;
        s->dwt_unshift_97          = dsp.dwt_unshift_97;
    }
#endif

    for (i = 0; i < 2; i++)
        for (j = 0; j < 2; j++)
            b[i][j] = border[i][j];

    w = b[0][1] - b[0][0];
    h = b[1][1] - b[1][0];
    maxlen = FFMAX(w, h);

    strip_w = FF_DWT_VER_STRIP_MAX;
    while (strip_w > 16 && (int64_t)h * strip_w > 163840)
        strip_w >>= 1;
    if (strip_w > 8 && (int64_t)h * strip_w > 262144)
        strip_w = 8;
    if (w > 0 && w < strip_w)
        strip_w = FFALIGN(w, 8);
    if (strip_w > FF_DWT_VER_STRIP_MAX)
        strip_w = FF_DWT_VER_STRIP_MAX;
    s->strip_w = strip_w;

    while (--lev >= 0)
        for (i = 0; i < 2; i++) {
            s->linelen[lev][i] = b[i][1] - b[i][0];
            s->mod[lev][i]     = b[i][0] & 1;
            for (j = 0; j < 2; j++)
                b[i][j] = (b[i][j] + 1) >> 1;
        }

    buf_elems = (size_t)maxlen + 48;
    if (h > 0 && w > 0 && (uint64_t)h * (uint64_t)strip_w + 16 > buf_elems)
        buf_elems = (size_t)((uint64_t)h * (uint64_t)strip_w + 16);

    switch (type) {
    case FF_DWT97:
        s->f_linebuf = av_malloc_array(buf_elems, sizeof(*s->f_linebuf));
        if (!s->f_linebuf)
            return AVERROR(ENOMEM);
        break;
    case FF_DWT97_INT:
        s->i_linebuf = av_malloc_array(buf_elems, sizeof(*s->i_linebuf));
        if (!s->i_linebuf)
            return AVERROR(ENOMEM);
        break;
    case FF_DWT53:
        s->i_linebuf = av_malloc_array(buf_elems, sizeof(*s->i_linebuf));
        if (!s->i_linebuf)
            return AVERROR(ENOMEM);
        break;
    default:
        return -1;
    }
    return 0;
}

int ff_dwt_encode(DWTContext *s, void *t)
{
    if (s->ndeclevels == 0)
        return 0;

    switch(s->type){
        case FF_DWT97:
            dwt_encode97_float(s, t); break;
        case FF_DWT97_INT:
            dwt_encode97_int(s, t); break;
        case FF_DWT53:
            dwt_encode53(s, t); break;
        default:
            return -1;
    }
    return 0;
}

int ff_dwt_decode(DWTContext *s, void *t)
{
    if (s->ndeclevels == 0)
        return 0;

    switch (s->type) {
    case FF_DWT97:
        dwt_decode97_float(s, t);
        break;
    case FF_DWT97_INT:
        dwt_decode97_int(s, t);
        break;
    case FF_DWT53:
        dwt_decode53(s, t);
        break;
    default:
        return -1;
    }
    return 0;
}

void ff_dwt_destroy(DWTContext *s)
{
    av_freep(&s->f_linebuf);
    av_freep(&s->i_linebuf);
}
