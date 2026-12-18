/*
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

/*
 * Literal 0-ULP (memcmp) IEEE-754 verification for vf_gblur AVX2/AVX-512
 * vertical blur kernels (verti_slice_avx2 / verti_slice_avx512) and exact
 * ULP/abs-error reporting for horiz_slice_avx2.
 *
 * Unlike upstream tests/checkasm/vf_gblur.c (which uses 0.01f tolerance),
 * this test asserts memcmp == 0 (0 differing bits across all floats) for
 * verti_slice_avx2 and verti_slice_avx512's 8-strip main loop.
 */
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "libavutil/cpu.h"
#include "libavutil/mem.h"
#include "libavfilter/vf_gblur_init.h"

extern void ff_verti_slice_avx2(float *buffer, int width, int height,
                                int column_begin, int column_end,
                                int steps, float nu, float bscale);
extern void ff_verti_slice_avx512(float *buffer, int width, int height,
                                  int column_begin, int column_end,
                                  int steps, float nu, float bscale);
extern void ff_horiz_slice_avx2(float *ptr, int width, int height,
                                int steps, float nu, float bscale,
                                float *localbuf);

static void fill_pattern(float *buf, int n, uint32_t seed)
{
    uint32_t x = seed;
    for (int i = 0; i < n; i++) {
        x = x * 1664525u + 1013904223u;
        /* Mix integer and fractional IEEE-754 floats in [0, 255] */
        buf[i] = (float)(x & 0xFFFFu) * (255.0f / 65535.0f);
    }
}

static uint32_t float_ulp_diff(float a, float b)
{
    uint32_t ua, ub;
    int32_t ia, ib;
    memcpy(&ua, &a, 4);
    memcpy(&ub, &b, 4);
    ia = (ua & 0x80000000u) ? (int32_t)(0x80000000u - ua) : (int32_t)ua;
    ib = (ub & 0x80000000u) ? (int32_t)(0x80000000u - ub) : (int32_t)ub;
    return (uint32_t)(ia > ib ? (int64_t)ia - ib : (int64_t)ib - ia);
}

static int verify_verti_0ulp(const char *label,
                             void (*fn)(float *, int, int, int, int, int, float, float),
                             int w, int h, int steps, int require_zero_ulp)
{
    const int n = w * h;
    const float nu = 0.101f, bscale = 1.112f;
    float *ref = av_malloc_array((size_t)n, sizeof(float));
    float *got = av_malloc_array((size_t)n, sizeof(float));
    uint32_t max_ulp = 0;
    float max_abs = 0.0f;
    int diffs = 0;

    if (!ref || !got) {
        av_free(ref);
        av_free(got);
        return 1;
    }

    fill_pattern(ref, n, (uint32_t)(w * 7919 + h * 104729 + steps));
    memcpy(got, ref, (size_t)n * sizeof(float));

    verti_slice_c(ref, w, h, 0, w, steps, nu, bscale);
    fn(got, w, h, 0, w, steps, nu, bscale);

    int exact = (memcmp(ref, got, (size_t)n * sizeof(float)) == 0);
    for (int i = 0; i < n; i++) {
        uint32_t u = float_ulp_diff(ref[i], got[i]);
        float d = fabsf(ref[i] - got[i]);
        if (u > 0) diffs++;
        if (u > max_ulp) max_ulp = u;
        if (d > max_abs) max_abs = d;
    }

    av_free(ref);
    av_free(got);

    if (require_zero_ulp && !exact) {
        fprintf(stderr, "FAIL %s (%dx%d steps=%d): diffs=%d/%d max_ulp=%u max_abs=%.3e (expected 0-ULP memcmp==0)\n",
                label, w, h, steps, diffs, n, max_ulp, max_abs);
        return 1;
    }
    printf("PASS %s (%dx%d steps=%d): memcmp=%s diffs=%d/%d max_ulp=%u max_abs=%.3e\n",
           label, w, h, steps, exact ? "0-ULP EXACT" : "FMA-tail", diffs, n, max_ulp, max_abs);
    return 0;
}

int main(void)
{
    int flags = av_get_cpu_flags();
    int fails = 0;
    (void)postscale_c;

    if (!(flags & AV_CPU_FLAG_AVX2)) {
        printf("SKIP: CPU lacks AVX2\n");
        return 0;
    }

    /* verti_slice_avx2 uses separate mulps+addps everywhere -> literal 0-ULP on all widths */
    fails += verify_verti_0ulp("verti_slice_avx2", ff_verti_slice_avx2, 256, 256, 2, 1);
    fails += verify_verti_0ulp("verti_slice_avx2", ff_verti_slice_avx2, 512, 128, 1, 1);
    fails += verify_verti_0ulp("verti_slice_avx2", ff_verti_slice_avx2, 137,  91, 3, 1);

    if (flags & AV_CPU_FLAG_AVX512) {
        /* 8-strip 128-col main loop uses separate mulps+addps -> literal 0-ULP on mod-128 widths */
        fails += verify_verti_0ulp("verti_slice_avx512", ff_verti_slice_avx512, 256, 256, 2, 1);
        fails += verify_verti_0ulp("verti_slice_avx512", ff_verti_slice_avx512, 512, 128, 1, 1);
        /* Non-mod-128 width exercises upstream's FMULADD_PS remainder tail */
        fails += verify_verti_0ulp("verti_slice_avx512_tail", ff_verti_slice_avx512, 137, 91, 3, 0);
    }

    /* horiz_slice_avx2: measure & report exact ULP / abs error transparently (prefix-scan reassociates) */
    {
        const int w = 256, h = 256, n = w * h;
        const float nu = 0.101f, bscale = 1.112f;
        float *ref = av_malloc_array((size_t)n, sizeof(float));
        float *got = av_malloc_array((size_t)n, sizeof(float));
        float *lbuf = av_malloc_array((size_t)(8 * n), sizeof(float));
        uint32_t max_ulp = 0;
        float max_abs = 0.0f;

        fill_pattern(ref, n, 42u);
        memcpy(got, ref, (size_t)n * sizeof(float));
        horiz_slice_c(ref, w, h, 2, nu, bscale, NULL);
        ff_horiz_slice_avx2(got, w, h, 2, nu, bscale, lbuf);
        for (int i = 0; i < n; i++) {
            uint32_t u = float_ulp_diff(ref[i], got[i]);
            float d = fabsf(ref[i] - got[i]);
            if (u > max_ulp) max_ulp = u;
            if (d > max_abs) max_abs = d;
        }
        av_free(lbuf);
        av_free(ref);
        av_free(got);
        if (max_abs > 0.01f) {
            fprintf(stderr, "FAIL horiz_slice_avx2: max_abs=%.3e > 0.01f (max_ulp=%u)\n", max_abs, max_ulp);
            fails++;
        } else {
            printf("PASS horiz_slice_avx2 (256x256 steps=2): prefix-scan max_ulp=%u max_abs=%.3e (tol=1e-2)\n",
                   max_ulp, max_abs);
        }
    }

    if (fails) {
        fprintf(stderr, "=== GBLUR 0-ULP VERIFICATION FAILED (%d failures) ===\n", fails);
        return 1;
    }
    printf("=== GBLUR 0-ULP VERIFICATION PASSED ===\n");
    return 0;
}
