/*
 * AAC encoder assembly optimizations
 * Copyright (C) 2016 Rostislav Pehlivanov <atomnuker@gmail.com>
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

#include "libavutil/attributes.h"
#include "libavutil/common.h"
#include "libavutil/mem_internal.h"
#include "libavutil/x86/cpu.h"
#include "libavcodec/aacencdsp.h"

void ff_abs_pow34_sse(float *out, const float *in, const int size);
void ff_abs_pow34_avx(float *out, const float *in, const int size);
void ff_abs_pow34_avx512(float *out, const float *in, const int size);

void ff_aac_quantize_bands_sse2(int *out, const float *in, const float *scaled,
                                int size, int is_signed, int maxval, const float Q34,
                                const float rounding);
void ff_aac_quantize_bands_avx(int *out, const float *in, const float *scaled,
                               int size, int is_signed, int maxval, const float Q34,
                               const float rounding);
void ff_aac_quantize_bands_avx512(int *out, const float *in, const float *scaled,
                                  int size, int is_signed, int maxval, const float Q34,
                                  const float rounding);

void ff_aac_psy_hp_filter_avx(const float *firbuf, float *hpfsmpl,
                              const float *psy_fir_coeffs);
void ff_aac_psy_hp_filter_avx512(const float *firbuf, float *hpfsmpl,
                                 const float *psy_fir_coeffs);

void ff_nmr_trellis_step_core_avx2(float *dp, uint8_t *bp, const float *dpp,
                                   const float *node, const float *lbuf_zero,
                                   int n_cur, int n_prev, int dlo, int dhi);
void ff_nmr_trellis_step_core_avx512(float *dp, uint8_t *bp, const float *dpp,
                                     const float *node, const float *lbuf_zero,
                                     int n_cur, int n_prev, int dlo, int dhi);

#if ARCH_X86_64 && (HAVE_AVX2_EXTERNAL || HAVE_AVX512_EXTERNAL)
#define NMR_MAX_K 128

static const float nmr_inf_pad[16] = {
    INFINITY, INFINITY, INFINITY, INFINITY,
    INFINITY, INFINITY, INFINITY, INFINITY,
    INFINITY, INFINITY, INFINITY, INFINITY,
    INFINITY, INFINITY, INFINITY, INFINITY,
};

static av_always_inline void nmr_trellis_step_dispatch(
    float *dp, uint8_t *bp, const float *dpp,
    const float *node, const float *lamsf,
    int n_cur, int n_prev, int base, int step, int mdiff,
    int vec_w,
    void (*core_fn)(float *, uint8_t *, const float *, const float *,
                    const float *, int, int, int, int))
{
    if (n_cur <= 0)
        return;

    if (step == 1) {
        const int dlo = mdiff - base;
        const int dhi = mdiff + base;
        const int n_pad = (n_cur + vec_w - 1) & ~(vec_w - 1);
        if (n_prev <= 0 || mdiff < 0) {
            memset(bp, 0, n_cur);
            for (int o = 0; o < n_cur; o++)
                dp[o] = FLT_MAX;
            return;
        }
        /* Fast path: every accessed index (including tail vector lanes) lies
         * strictly within lamsf[0..2*mdiff] and all (o, op) pairs are valid. */
        if (dhi >= n_prev - 1 && dlo >= n_cur - 1 &&
            n_pad - 1 + dhi <= 2 * mdiff) {
            core_fn(dp, bp, dpp, node, lamsf, n_cur, n_prev, dlo, dhi);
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

    LOCAL_ALIGNED_32(float, lbuf, [16 + NMR_MAX_K + 16]);
    memcpy(lbuf,                nmr_inf_pad, vec_w * sizeof(float));
    memcpy(lbuf + vec_w + M,    nmr_inf_pad, vec_w * sizeof(float));
    if (step == 1) {
        memcpy(lbuf + vec_w, lamsf + idx_lo, M * sizeof(float));
    } else {
        const int rem = (mdiff + base) - dhi * step;
        const float *src = lamsf + rem + idx_lo * step;
        for (int i = 0; i < M; i++)
            lbuf[vec_w + i] = src[i * step];
    }

    core_fn(dp, bp, dpp, node, lbuf + vec_w, n_cur, n_prev, dlo, dhi - idx_lo);
}

#if HAVE_AVX2_EXTERNAL
static void nmr_trellis_step_avx2(float *dp, uint8_t *bp, const float *dpp,
                                  const float *node, const float *lamsf,
                                  int n_cur, int n_prev, int base, int step, int mdiff)
{
    nmr_trellis_step_dispatch(dp, bp, dpp, node, lamsf, n_cur, n_prev,
                              base, step, mdiff, 8, ff_nmr_trellis_step_core_avx2);
}
#endif

#if HAVE_AVX512_EXTERNAL
static void nmr_trellis_step_avx512(float *dp, uint8_t *bp, const float *dpp,
                                    const float *node, const float *lamsf,
                                    int n_cur, int n_prev, int base, int step, int mdiff)
{
    nmr_trellis_step_dispatch(dp, bp, dpp, node, lamsf, n_cur, n_prev,
                              base, step, mdiff, 16, ff_nmr_trellis_step_core_avx512);
}
#endif
#endif /* ARCH_X86_64 */

av_cold void ff_aacenc_dsp_init_x86(AACEncDSPContext *s)
{
    int cpu_flags = av_get_cpu_flags();

    if (EXTERNAL_SSE(cpu_flags))
        s->abs_pow34   = ff_abs_pow34_sse;

    if (EXTERNAL_SSE2(cpu_flags))
        s->quant_bands = ff_aac_quantize_bands_sse2;

    if (EXTERNAL_AVX_FAST(cpu_flags)) {
        s->abs_pow34   = ff_abs_pow34_avx;
        s->quant_bands = ff_aac_quantize_bands_avx;
#if ARCH_X86_64
        s->psy_hp_filter = ff_aac_psy_hp_filter_avx;
#endif
    }

#if ARCH_X86_64
#if HAVE_AVX2_EXTERNAL
    if (EXTERNAL_AVX2_FAST(cpu_flags))
        s->nmr_trellis_step = nmr_trellis_step_avx2;
#endif
#if HAVE_AVX512_EXTERNAL
    if (EXTERNAL_AVX512(cpu_flags)) {
        s->abs_pow34        = ff_abs_pow34_avx512;
        s->quant_bands      = ff_aac_quantize_bands_avx512;
        s->psy_hp_filter    = ff_aac_psy_hp_filter_avx512;
        s->nmr_trellis_step = nmr_trellis_step_avx512;
    }
#endif
#endif
}
