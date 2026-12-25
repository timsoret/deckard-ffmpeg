/*
 * Copyright (c) 2025 Krzysztof Aleksander Pyrkosz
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

#include <float.h>
#include <math.h>
#include <string.h>

#include "config.h"

#include "libavutil/arm/cpu.h"
#include "libavutil/attributes.h"
#include "libavutil/common.h"
#include "libavutil/mem_internal.h"
#include "libavcodec/aacencdsp.h"

void ff_abs_pow34_neon(float *out, const float *in, const int size);
void ff_aac_quant_bands_neon(int *, const float *, const float *, int, int,
                             int, const float, const float);
void ff_aac_psy_hp_filter_neon(const float *firbuf, float *hpfsmpl,
                               const float *psy_fir_coeffs);
void ff_nmr_trellis_step_core_neon(float *dp, uint8_t *bp, const float *dpp,
                                   const float *node, const float *lbuf_mid,
                                   int n_cur, int n_prev, int dlo, int dhi);

#define NMR_PAD   8
#define NMR_MAX_K 128

static const float nmr_inf_pad[NMR_PAD] = {
    INFINITY, INFINITY, INFINITY, INFINITY,
    INFINITY, INFINITY, INFINITY, INFINITY,
};

static void nmr_trellis_step_neon(float *dp, uint8_t *bp, const float *dpp,
                                  const float *node, const float *lamsf,
                                  int n_cur, int n_prev, int base, int step, int mdiff)
{
    if (n_cur <= 0)
        return;

    if (step == 1) {
        const int dlo = mdiff - base;
        const int dhi = mdiff + base;
        const int n_pad = (n_cur + 7) & ~7;
        if (n_prev <= 0 || mdiff < 0) {
            memset(bp, 0, n_cur);
            for (int o = 0; o < n_cur; o++)
                dp[o] = FLT_MAX;
            return;
        }
        if (dhi >= n_prev - 1 && dlo >= n_cur - 1 &&
            n_pad - 1 + dhi <= 2 * mdiff) {
            ff_nmr_trellis_step_core_neon(dp, bp, dpp, node, lamsf,
                                          n_cur, n_prev, dlo, dhi);
            return;
        }
    }

    const int dlo = FFUDIV(mdiff - base, step);
    const int dhi = FFUDIV(mdiff + base, step);
    const int K   = dlo + dhi + 1;

    if (n_prev <= 0 || K <= 0) {
        memset(bp, 0, n_cur);
        for (int o = 0; o < n_cur; o++)
            dp[o] = FLT_MAX;
        return;
    }

    const int idx_lo = FFMAX(0, dhi - (n_prev - 1));
    const int idx_hi = FFMIN(K - 1, (n_cur - 1) + dhi);
    const int M      = idx_hi - idx_lo + 1;

    if (M <= 0) {
        memset(bp, 0, n_cur);
        for (int o = 0; o < n_cur; o++)
            dp[o] = FLT_MAX;
        return;
    }

    if (M > NMR_MAX_K) {
        for (int o = 0; o < n_cur; o++) {
            const int op_end = FFMIN(n_prev, o + dhi + 1);
            const int edge   = base + o * step + mdiff;
            int best = -1;
            float bestc = FLT_MAX;
            for (int op = FFMAX(0, o - dlo); op < op_end; op++) {
                float c = dpp[op] + lamsf[edge - op * step];
                if (c < bestc) {
                    bestc = c;
                    best  = op;
                }
            }
            bp[o] = best < 0 ? 0 : best;
            dp[o] = best < 0 ? FLT_MAX : node[o] + bestc;
        }
        return;
    }

    LOCAL_ALIGNED_16(float, lbuf, [NMR_PAD + NMR_MAX_K + NMR_PAD]);
    memcpy(lbuf,               nmr_inf_pad, sizeof(nmr_inf_pad));
    memcpy(lbuf + NMR_PAD + M, nmr_inf_pad, sizeof(nmr_inf_pad));
    if (step == 1) {
        memcpy(lbuf + NMR_PAD, lamsf + idx_lo, M * sizeof(float));
    } else {
        const int rem = (mdiff + base) - dhi * step;
        const float *src = lamsf + rem + idx_lo * step;
        for (int i = 0; i < M; i++)
            lbuf[NMR_PAD + i] = src[i * step];
    }

    ff_nmr_trellis_step_core_neon(dp, bp, dpp, node, lbuf + NMR_PAD,
                                  n_cur, n_prev, dlo, dhi - idx_lo);
}

av_cold void ff_aacenc_dsp_init_aarch64(AACEncDSPContext *s)
{
    int cpu_flags = av_get_cpu_flags();
    if (!have_neon(cpu_flags)) return;

    s->abs_pow34        = ff_abs_pow34_neon;
    s->quant_bands      = ff_aac_quant_bands_neon;
    s->psy_hp_filter    = ff_aac_psy_hp_filter_neon;
    s->nmr_trellis_step = nmr_trellis_step_neon;
}
