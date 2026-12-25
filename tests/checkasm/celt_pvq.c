/*
 * Copyright (c) 2026 Tim Soret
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

#include <math.h>
#include <stdlib.h>

#include "libavutil/mem_internal.h"
#include "libavcodec/opus/pvq.h"
#include "checkasm.h"

static void fill_unit_vec(float *X, int N, int mode)
{
    double sum2 = 0.0;

    for (int i = 0; i < N; i++) {
        float v;
        if (mode == 0) {
            /* Uniform signed [-1, 1] */
            v = ((float)(int)rnd() / (float)INT32_MAX);
        } else if (mode == 1) {
            /* Sparse / peaked spectrum (typical tonal MDCT band) */
            float r = ((float)(int)rnd() / (float)INT32_MAX);
            v = r * r * r;
            if ((rnd() & 3) == 0 && i > 0)
                v = 0.0f;
        } else {
            /* Nearly equal magnitudes (stresses tie-breaking and K overshoot/undershoot) */
            float r = 0.5f + 0.05f * ((float)(int)rnd() / (float)INT32_MAX);
            v = (rnd() & 1) ? r : -r;
        }
        X[i] = v;
        sum2 += (double)v * (double)v;
    }

    if (sum2 < 1e-12) {
        X[0] = 1.0f;
        sum2 = 1.0;
    }

    float inv = (float)(1.0 / sqrt(sum2));
    for (int i = 0; i < N; i++)
        X[i] *= inv;
}

static int verify_pvq(const float *X, const int *y_ref, float norm_ref,
                      const int *y_new, float norm_new, int K, int N)
{
    int sum_abs = 0;
    int sum_sq  = 0;
    double xy_ref = 0.0, xy_new = 0.0;
    double corr_ref, corr_new;

    for (int i = 0; i < N; i++) {
        int v = y_new[i];
        if ((X[i] > 0.0f && v < 0) || (X[i] < 0.0f && v > 0))
            return 1;
        sum_abs += abs(v);
        sum_sq  += v * v;
        xy_ref  += (double)X[i] * (double)y_ref[i];
        xy_new  += (double)X[i] * (double)v;
    }

    if (sum_abs != K)
        return 1;

    if (norm_new != (float)sum_sq)
        return 1;

    corr_ref = (norm_ref > 0.0f) ? xy_ref / sqrt((double)norm_ref) : 0.0;
    corr_new = (norm_new > 0.0f) ? xy_new / sqrt((double)norm_new) : 0.0;

    /* Allow small tolerance for rsqrtps/rcpss approx (sse2/sse4) and FMA tie-breaks */
    if (corr_new < corr_ref - 0.01)
        return 1;

    return 0;
}

void checkasm_check_celt_pvq(void)
{
    static const int test_N[] = { 2, 4, 8, 12, 16, 24, 32, 48, 64, 96, 144, 176 };
    static const int test_K[][4] = {
        { 1, 3, 7, 16 },   /* N =   2 */
        { 1, 4, 12, 32 },  /* N =   4 */
        { 1, 4, 10, 24 },  /* N =   8 */
        { 2, 6, 12, 16 },  /* N =  12 */
        { 2, 6, 12, 20 },  /* N =  16 */
        { 3, 6, 10, 16 },  /* N =  24 */
        { 3, 6, 10, 16 },  /* N =  32 */
        { 3, 6,  8, 12 },  /* N =  48 */
        { 3, 6,  8, 12 },  /* N =  64 */
        { 3, 5,  8, 10 },  /* N =  96 */
        { 3, 5,  6,  8 },  /* N = 144 */
        { 3, 5,  6,  8 },  /* N = 176 */
    };
    DECLARE_ALIGNED(32, float, X)[256];
    DECLARE_ALIGNED(32, int, y_ref)[256];
    DECLARE_ALIGNED(32, int, y_new)[256];
    CeltPVQ *pvq = NULL;

    declare_func_float(float, float *X, int *y, int K, int N);

    if (ff_celt_pvq_init(&pvq, 1) < 0) {
        fail();
        return;
    }

    for (int ni = 0; ni < FF_ARRAY_ELEMS(test_N); ni++) {
        const int N = test_N[ni];

        if (check_func(pvq->pvq_search, "pvq_search_%d", N)) {
            for (int ki = 0; ki < 4; ki++) {
                const int K = test_K[ni][ki];
                for (int trial = 0; trial < 12; trial++) {
                    float norm_ref, norm_new;

                    memset(X, 0, sizeof(X));
                    memset(y_ref, 0x55, sizeof(y_ref));
                    memset(y_new, 0x55, sizeof(y_new));
                    fill_unit_vec(X, N, trial % 3);

                    norm_ref = call_ref(X, y_ref, K, N);
                    norm_new = call_new(X, y_new, K, N);

                    if (verify_pvq(X, y_ref, norm_ref, y_new, norm_new, K, N)) {
                        fail();
                        break;
                    }
                }
            }

            /* Benchmark with representative CELT K for this band size */
            memset(X, 0, sizeof(X));
            fill_unit_vec(X, N, 0);
            bench_new(X, y_new, test_K[ni][2], N);
        }
    }

    ff_celt_pvq_uninit(&pvq);
    report("pvq_search");
}
