/*
 * AAC encoder trellis codebook selector
 * Copyright (C) 2008-2009 Konstantin Shishkov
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
 * AAC encoder trellis codebook selector
 * @author Konstantin Shishkov
 */

/**
 * This file contains a template for the codebook_trellis_rate selector function.
 * It needs to be provided, externally, as an already included declaration,
 * the following functions from aacenc_quantization/util.h. They're not included
 * explicitly here to make it possible to provide alternative implementations:
 *  - quantize_band_cost_bits
 *  - abs_pow34_v
 */

#ifndef AVCODEC_AACCODER_TRELLIS_H
#define AVCODEC_AACCODER_TRELLIS_H

#include <float.h>
#include "libavutil/mathematics.h"
#include "avcodec.h"
#include "put_bits.h"
#include "aac.h"
#include "aacenc.h"
#include "aactab.h"
#include "aacenctab.h"

/**
 * structure used in optimal codebook search
 */
typedef struct TrellisBandCodingPath {
    int prev_idx; ///< pointer to the previous path point
    float cost;   ///< path cost
    int run;
} TrellisBandCodingPath;


static void codebook_trellis_rate(AACEncContext *s, SingleChannelElement *sce,
                                  int win, int group_len, const float lambda)
{
    TrellisBandCodingPath path[120][CB_TOT_ALL];
    int w, swb, cb, start, size;
    int i, j;
    const int max_sfb  = sce->ics.max_sfb;
    const int run_bits = sce->ics.num_windows == 1 ? 5 : 3;
    const int run_esc  = (1 << run_bits) - 1;
    int idx, ppos, count;
    int stackrun[120], stackcb[120], stack_len;
    float next_minbits = INFINITY;
    int next_mincb = 0;

    start = win*128;
    for (cb = 0; cb < CB_TOT_ALL; cb++) {
        path[0][cb].cost     = run_bits+4;
        path[0][cb].prev_idx = -1;
        path[0][cb].run      = 0;
    }
    for (swb = 0; swb < max_sfb; swb++) {
        size = sce->ics.swb_sizes[swb];
        if (sce->zeroes[win*16 + swb]) {
            float cost_stay_here = path[swb][0].cost;
            float cost_get_here  = next_minbits + run_bits + 4;
            if (   run_value_bits[sce->ics.num_windows == 8][path[swb][0].run]
                != run_value_bits[sce->ics.num_windows == 8][path[swb][0].run+1])
                cost_stay_here += run_bits;
            if (cost_get_here < cost_stay_here) {
                path[swb+1][0].prev_idx = next_mincb;
                path[swb+1][0].cost     = cost_get_here;
                path[swb+1][0].run      = 1;
            } else {
                path[swb+1][0].prev_idx = 0;
                path[swb+1][0].cost     = cost_stay_here;
                path[swb+1][0].run      = path[swb][0].run + 1;
            }
            next_minbits = path[swb+1][0].cost;
            next_mincb = 0;
            for (cb = 1; cb < CB_TOT_ALL; cb++) {
                path[swb+1][cb].cost = 61450;
                path[swb+1][cb].prev_idx = -1;
                path[swb+1][cb].run = 0;
            }
        } else {
            float minbits = next_minbits;
            int mincb = next_mincb;
            int startcb = sce->band_type[win*16+swb];
            int bits_cb[CB_TOT] = { 0 };
            startcb = aac_cb_in_map[startcb];
            next_minbits = INFINITY;
            next_mincb = 0;
            for (cb = 0; cb < startcb; cb++) {
                path[swb+1][cb].cost = 61450;
                path[swb+1][cb].prev_idx = -1;
                path[swb+1][cb].run = 0;
            }
            if (startcb < CB_TOT) {
                const int sf = sce->sf_idx[win*16+swb];
                const int q_idx = POW_SF2_ZERO - sf + SCALE_ONE_POS - SCALE_DIV_512;
                const float Q34 = ff_aac_pow34sf_tab[q_idx];
                const float Q   = ff_aac_pow2sf_tab[q_idx];
                const float IQ  = ff_aac_pow2sf_tab[POW_SF2_ZERO + sf - SCALE_ONE_POS + SCALE_DIV_512];
                const float CLIPPED_ESCAPE = 165140.0f * IQ;
                LOCAL_ALIGNED_32(int, uq, [96]);
                LOCAL_ALIGNED_32(int, sq, [96]);

                for (w = 0; w < group_len; w++) {
                    const float *in_w     = &sce->coeffs[start + w*128];
                    const float *scaled_w = &s->scoefs[start + w*128];
                    int max_q = 0;

                    s->aacdsp.quant_bands(uq, in_w, scaled_w, size, 0, 16, Q34, ROUND_STANDARD);
                    if (startcb <= 6)
                        s->aacdsp.quant_bands(sq, in_w, scaled_w, size, 1, 16, Q34, ROUND_STANDARD);
                    for (int k = 0; k < size; k++)
                        if (uq[k] > max_q)
                            max_q = uq[k];

                    if (startcb <= 2) {
                        const uint8_t *sb1 = ff_aac_spectral_bits[0];
                        const uint8_t *sb2 = ff_aac_spectral_bits[1];
                        int b1 = 0, b2 = 0;
                        if (max_q <= 1) {
                            for (int k = 0; k < size; k += 4) {
                                int qidx = sq[k]*27 + sq[k+1]*9 + sq[k+2]*3 + sq[k+3] + 40;
                                b1 += sb1[qidx];
                                b2 += sb2[qidx];
                            }
                        } else {
                            for (int k = 0; k < size; k += 4) {
                                int q0 = av_clip(sq[k],   -1, 1);
                                int q1 = av_clip(sq[k+1], -1, 1);
                                int q2 = av_clip(sq[k+2], -1, 1);
                                int q3 = av_clip(sq[k+3], -1, 1);
                                int qidx = q0*27 + q1*9 + q2*3 + q3 + 40;
                                b1 += sb1[qidx];
                                b2 += sb2[qidx];
                            }
                        }
                        bits_cb[1] += b1;
                        bits_cb[2] += b2;
                    }
                    if (startcb <= 4) {
                        const uint8_t *sb3 = ff_aac_spectral_bits[2];
                        const uint8_t *sb4 = ff_aac_spectral_bits[3];
                        int b3 = 0, b4 = 0;
                        if (max_q <= 2) {
                            for (int k = 0; k < size; k += 4) {
                                int q0 = uq[k], q1 = uq[k+1], q2 = uq[k+2], q3 = uq[k+3];
                                int qidx = q0*27 + q1*9 + q2*3 + q3;
                                int signb = (q0 != 0) + (q1 != 0) + (q2 != 0) + (q3 != 0);
                                b3 += sb3[qidx] + signb;
                                b4 += sb4[qidx] + signb;
                            }
                        } else {
                            for (int k = 0; k < size; k += 4) {
                                int q0 = FFMIN(uq[k],   2), q1 = FFMIN(uq[k+1], 2);
                                int q2 = FFMIN(uq[k+2], 2), q3 = FFMIN(uq[k+3], 2);
                                int qidx = q0*27 + q1*9 + q2*3 + q3;
                                int signb = (q0 != 0) + (q1 != 0) + (q2 != 0) + (q3 != 0);
                                b3 += sb3[qidx] + signb;
                                b4 += sb4[qidx] + signb;
                            }
                        }
                        bits_cb[3] += b3;
                        bits_cb[4] += b4;
                    }
                    if (startcb <= 6) {
                        const uint8_t *sb5 = ff_aac_spectral_bits[4];
                        const uint8_t *sb6 = ff_aac_spectral_bits[5];
                        int b5 = 0, b6 = 0;
                        if (max_q <= 4) {
                            for (int k = 0; k < size; k += 2) {
                                int qidx = sq[k]*9 + sq[k+1] + 40;
                                b5 += sb5[qidx];
                                b6 += sb6[qidx];
                            }
                        } else {
                            for (int k = 0; k < size; k += 2) {
                                int q0 = av_clip(sq[k], -4, 4), q1 = av_clip(sq[k+1], -4, 4);
                                int qidx = q0*9 + q1 + 40;
                                b5 += sb5[qidx];
                                b6 += sb6[qidx];
                            }
                        }
                        bits_cb[5] += b5;
                        bits_cb[6] += b6;
                    }
                    if (startcb <= 8) {
                        const uint8_t *sb7 = ff_aac_spectral_bits[6];
                        const uint8_t *sb8 = ff_aac_spectral_bits[7];
                        int b7 = 0, b8 = 0;
                        if (max_q <= 7) {
                            for (int k = 0; k < size; k += 2) {
                                int q0 = uq[k], q1 = uq[k+1];
                                int qidx = (q0 << 3) | q1;
                                int signb = (q0 != 0) + (q1 != 0);
                                b7 += sb7[qidx] + signb;
                                b8 += sb8[qidx] + signb;
                            }
                        } else {
                            for (int k = 0; k < size; k += 2) {
                                int q0 = FFMIN(uq[k], 7), q1 = FFMIN(uq[k+1], 7);
                                int qidx = (q0 << 3) | q1;
                                int signb = (q0 != 0) + (q1 != 0);
                                b7 += sb7[qidx] + signb;
                                b8 += sb8[qidx] + signb;
                            }
                        }
                        bits_cb[7] += b7;
                        bits_cb[8] += b8;
                    }
                    if (startcb <= 10) {
                        const uint8_t *sb9  = ff_aac_spectral_bits[8];
                        const uint8_t *sb10 = ff_aac_spectral_bits[9];
                        int b9 = 0, b10 = 0;
                        if (max_q <= 12) {
                            for (int k = 0; k < size; k += 2) {
                                int q0 = uq[k], q1 = uq[k+1];
                                int qidx = q0 * 13 + q1;
                                int signb = (q0 != 0) + (q1 != 0);
                                b9  += sb9[qidx]  + signb;
                                b10 += sb10[qidx] + signb;
                            }
                        } else {
                            for (int k = 0; k < size; k += 2) {
                                int q0 = FFMIN(uq[k], 12), q1 = FFMIN(uq[k+1], 12);
                                int qidx = q0 * 13 + q1;
                                int signb = (q0 != 0) + (q1 != 0);
                                b9  += sb9[qidx]  + signb;
                                b10 += sb10[qidx] + signb;
                            }
                        }
                        bits_cb[9]  += b9;
                        bits_cb[10] += b10;
                    }
                    {
                        const uint8_t *sb11 = ff_aac_spectral_bits[10];
                        int b11 = 0;
                        if (max_q < 16) {
                            for (int k = 0; k < size; k += 2) {
                                int q0 = uq[k], q1 = uq[k+1];
                                b11 += sb11[q0 * 17 + q1] + (q0 != 0) + (q1 != 0);
                            }
                        } else {
                            for (int k = 0; k < size; k += 2) {
                                int q0 = uq[k], q1 = uq[k+1];
                                b11 += sb11[q0 * 17 + q1] + (q0 != 0) + (q1 != 0);
                                if (q0 == 16) {
                                    float t = fabsf(in_w[k]);
                                    b11 += t >= CLIPPED_ESCAPE ? 21 :
                                           av_log2(av_clip_uintp2(quant_fast_exact(t, scaled_w[k], Q, Q34, ROUND_STANDARD), 13))*2 - 4 + 1;
                                }
                                if (q1 == 16) {
                                    float t = fabsf(in_w[k+1]);
                                    b11 += t >= CLIPPED_ESCAPE ? 21 :
                                           av_log2(av_clip_uintp2(quant_fast_exact(t, scaled_w[k+1], Q, Q34, ROUND_STANDARD), 13))*2 - 4 + 1;
                                }
                            }
                        }
                        bits_cb[11] += b11;
                    }
                }
            }
            for (cb = startcb; cb < CB_TOT_ALL; cb++) {
                float cost_stay_here, cost_get_here;
                float bits = 0.0f;
                if (cb >= 12) {
                    if (sce->band_type[win*16+swb] != aac_cb_out_map[cb]) {
                        path[swb+1][cb].cost = 61450;
                        path[swb+1][cb].prev_idx = -1;
                        path[swb+1][cb].run = 0;
                        continue;
                    }
                } else {
                    bits = bits_cb[cb];
                }
                cost_stay_here = path[swb][cb].cost + bits;
                cost_get_here  = minbits            + bits + run_bits + 4;
                if (   run_value_bits[sce->ics.num_windows == 8][path[swb][cb].run]
                    != run_value_bits[sce->ics.num_windows == 8][path[swb][cb].run+1])
                    cost_stay_here += run_bits;
                if (cost_get_here < cost_stay_here) {
                    path[swb+1][cb].prev_idx = mincb;
                    path[swb+1][cb].cost     = cost_get_here;
                    path[swb+1][cb].run      = 1;
                } else {
                    path[swb+1][cb].prev_idx = cb;
                    path[swb+1][cb].cost     = cost_stay_here;
                    path[swb+1][cb].run      = path[swb][cb].run + 1;
                }
                if (path[swb+1][cb].cost < next_minbits) {
                    next_minbits = path[swb+1][cb].cost;
                    next_mincb = cb;
                }
            }
        }
        start += sce->ics.swb_sizes[swb];
    }

    //convert resulting path from backward-linked list
    stack_len = 0;
    idx       = 0;
    for (cb = 1; cb < CB_TOT_ALL; cb++)
        if (path[max_sfb][cb].cost < path[max_sfb][idx].cost)
            idx = cb;
    ppos = max_sfb;
    while (ppos > 0) {
        av_assert1(idx >= 0);
        cb = idx;
        stackrun[stack_len] = path[ppos][cb].run;
        stackcb [stack_len] = cb;
        idx = path[ppos-path[ppos][cb].run+1][cb].prev_idx;
        ppos -= path[ppos][cb].run;
        stack_len++;
    }
    //perform actual band info encoding
    start = 0;
    for (i = stack_len - 1; i >= 0; i--) {
        cb = aac_cb_out_map[stackcb[i]];
        put_bits(&s->pb, 4, cb);
        count = stackrun[i];
        memset(sce->zeroes + win*16 + start, !cb, count);
        //XXX: memset when band_type is also uint8_t
        for (j = 0; j < count; j++) {
            sce->band_type[win*16 + start] = cb;
            start++;
        }
        while (count >= run_esc) {
            put_bits(&s->pb, run_bits, run_esc);
            count -= run_esc;
        }
        put_bits(&s->pb, run_bits, count);
    }
}


#endif /* AVCODEC_AACCODER_TRELLIS_H */
