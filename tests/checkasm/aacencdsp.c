/*
 * Copyright (c) 2023 Institute of Software Chinese Academy of Sciences (ISCAS).
 *
 * This file is part of FFmpeg.
 *
 * FFmpeg is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * (at your option) any later version.
 *
 * FFmpeg is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License along
 * with FFmpeg; if not, write to the Free Software Foundation; if not,
 * write to the Free Software Foundation, Inc., 51 Franklin Street, Fifth
 * Floor, Boston, MA 02110-1301 USA.
 */

#include <float.h>
#include <string.h>

#include "libavutil/mem_internal.h"

#include "libavcodec/aacenc_utils.h"
#include "libavcodec/aacencdsp.h"
#include "libavcodec/aactab.h"

#include "checkasm.h"

#define randomize_float(buf, len)                               \
    do {                                                        \
        int i;                                                  \
        for (i = 0; i < len; i++) {                             \
            float f = (float)rnd() / (UINT_MAX >> 5) - 16.0f;   \
            buf[i] = f;                                         \
        }                                                       \
    } while (0)

#define randomize_elem(tab) (tab[rnd() % FF_ARRAY_ELEMS(tab)])

static void test_abs_pow34(AACEncDSPContext *s)
{
#define BUF_SIZE 1024
    static const int sizes[] = { 4, 8, 12, 16, 28, 96, BUF_SIZE };
    LOCAL_ALIGNED_32(float, in_buf, [BUF_SIZE + 8]);

    declare_func(void, float *, const float *, int);

    randomize_float(in_buf, BUF_SIZE + 8);

    if (check_func(s->abs_pow34, "abs_pow34")) {
        LOCAL_ALIGNED_32(float, out,  [BUF_SIZE + 16]);
        LOCAL_ALIGNED_32(float, out2, [BUF_SIZE + 16]);

        for (int idx = 0; idx < FF_ARRAY_ELEMS(sizes); idx++) {
            int sz = sizes[idx];
            for (int off = 0; off <= 4; off += 4) {
                memset(out,  0x5a, sizeof(float) * (BUF_SIZE + 16));
                memset(out2, 0x5a, sizeof(float) * (BUF_SIZE + 16));

                call_ref(out  + off, in_buf + off, sz);
                call_new(out2 + off, in_buf + off, sz);

                if (!float_near_ulp_array(out + off, out2 + off, 1, sz) ||
                    memcmp(out, out2, sizeof(float) * off) ||
                    memcmp(out + off + sz, out2 + off + sz,
                           sizeof(float) * (BUF_SIZE + 16 - off - sz)))
                    fail();
            }
        }

        bench_new(out, in_buf, BUF_SIZE);
    }

    report("abs_pow34");
}

static void test_quant_bands(AACEncDSPContext *s)
{
    static const int sizes[] = { 4, 8, 12, 16, 20, 28, 36, 96, BUF_SIZE };
    int maxval = randomize_elem(aac_cb_maxval);
    float q34 = (float)rnd() / (UINT_MAX / 1024);
    float rounding = (rnd() & 1) ? ROUND_TO_ZERO : ROUND_STANDARD;
    LOCAL_ALIGNED_16(float, in_buf,     [BUF_SIZE + 8]);
    LOCAL_ALIGNED_16(float, scaled_buf, [BUF_SIZE + 8]);

    declare_func(void, int *, const float *, const float *, int, int, int,
                 const float, const float);

    randomize_float(in_buf,     BUF_SIZE + 8);
    randomize_float(scaled_buf, BUF_SIZE + 8);

    for (int sign = 0; sign <= 1; sign++) {
        if (check_func(s->quant_bands, "quant_bands_%s",
                       sign ? "signed" : "unsigned")) {
            LOCAL_ALIGNED_32(int, out,  [BUF_SIZE + 16]);
            LOCAL_ALIGNED_32(int, out2, [BUF_SIZE + 16]);

            for (int idx = 0; idx < FF_ARRAY_ELEMS(sizes); idx++) {
                int sz = sizes[idx];
                for (int off = 0; off <= 4; off += 4) {
                    memset(out,  0x5a, sizeof(int) * (BUF_SIZE + 16));
                    memset(out2, 0x5a, sizeof(int) * (BUF_SIZE + 16));

                    call_ref(out  + off, in_buf + off, scaled_buf + off,
                             sz, sign, maxval, q34, rounding);
                    call_new(out2 + off, in_buf + off, scaled_buf + off,
                             sz, sign, maxval, q34, rounding);

                    if (memcmp(out, out2, sizeof(int) * (BUF_SIZE + 16)))
                        fail();
                }
            }

            bench_new(out, in_buf, scaled_buf, BUF_SIZE, sign, maxval, q34, rounding);
        }
    }

    report("quant_bands");
}

static void test_nmr_trellis_step(AACEncDSPContext *s)
{
    static const int steps[]  = { 1, 8, 3 };
    static const int bases[]  = { -70, -60, -13, 0, 13, 60, 70 };
    static const int dims[][2] = {
        { 1, 1 }, { 4, 4 }, { 7, 9 }, { 8, 8 }, { 15, 17 },
        { 16, 16 }, { 17, 17 }, { 31, 33 }, { 96, 96 }, { 12, 0 }
    };
    const int mdiff = 60;
    LOCAL_ALIGNED_32(float, dpp,   [96]);
    LOCAL_ALIGNED_32(float, node,  [96]);
    LOCAL_ALIGNED_32(float, lamsf, [121]);
    LOCAL_ALIGNED_32(float, dp0,   [112]);
    LOCAL_ALIGNED_32(float, dp1,   [112]);
    LOCAL_ALIGNED_32(uint8_t, bp0, [112]);
    LOCAL_ALIGNED_32(uint8_t, bp1, [112]);

    declare_func(void, float *, uint8_t *, const float *, const float *,
                 const float *, int, int, int, int, int);

    for (int i = 0; i < 96; i++) {
        /* Include repeated quantized values to stress exact tie-breaking */
        dpp[i]  = (float)(rnd() & 31) * 0.5f;
        node[i] = (float)(rnd() & 63) * 0.25f;
    }
    for (int i = 0; i < 121; i++)
        lamsf[i] = (float)(rnd() & 15) * 0.5f;

    for (int si = 0; si < FF_ARRAY_ELEMS(steps); si++) {
        int step = steps[si];
        if (check_func(s->nmr_trellis_step, "nmr_trellis_step_s%d", step)) {
            for (int di = 0; di < FF_ARRAY_ELEMS(dims); di++) {
                int n_cur  = dims[di][0];
                int n_prev = dims[di][1];
                for (int bi = 0; bi < FF_ARRAY_ELEMS(bases); bi++) {
                    int base = bases[bi];
                    memset(dp0, 0x5a, sizeof(float) * 112);
                    memset(dp1, 0x5a, sizeof(float) * 112);
                    memset(bp0, 0xa5, 112);
                    memset(bp1, 0xa5, 112);

                    call_ref(dp0, bp0, dpp, node, lamsf,
                             n_cur, n_prev, base, step, mdiff);
                    call_new(dp1, bp1, dpp, node, lamsf,
                             n_cur, n_prev, base, step, mdiff);

                    if (memcmp(dp0, dp1, sizeof(float) * 112) ||
                        memcmp(bp0, bp1, 112))
                        fail();
                }
            }

            /* Benchmark realistic fine (17x17, step=1) and coarse (16x16, step=8) */
            if (step == 1)
                bench_new(dp0, bp0, dpp, node, lamsf, 17, 17, 0, 1, mdiff);
            else if (step == 8)
                bench_new(dp0, bp0, dpp, node, lamsf, 16, 16, 0, 8, mdiff);
        }
    }

    if (check_func(s->nmr_trellis_step, "nmr_trellis_step_s1_96")) {
        bench_new(dp0, bp0, dpp, node, lamsf, 96, 96, 0, 1, mdiff);
    }

    report("nmr_trellis_step");
}

static void test_psy_hp_filter(AACEncDSPContext *s)
{
    LOCAL_ALIGNED_32(float, firbuf,  [1024 + 22]);
    LOCAL_ALIGNED_32(float, coeffs,  [10]);
    LOCAL_ALIGNED_32(float, out0,    [1024 + 16]);
    LOCAL_ALIGNED_32(float, out1,    [1024 + 16]);

    declare_func(void, const float *, float *, const float *);

    for (int i = 0; i < 1024 + 22; i++)
        firbuf[i] = (float)rnd() / (UINT_MAX >> 1) - 1.0f;
    for (int i = 0; i < 10; i++)
        coeffs[i] = (float)rnd() / (UINT_MAX >> 1) - 1.0f;

    if (check_func(s->psy_hp_filter, "psy_hp_filter")) {
        memset(out0, 0x5a, sizeof(float) * (1024 + 16));
        memset(out1, 0x5a, sizeof(float) * (1024 + 16));

        call_ref(firbuf, out0, coeffs);
        call_new(firbuf, out1, coeffs);

        if (!float_near_abs_eps_array(out0, out1, 0.05f, 1024) ||
            memcmp(out0 + 1024, out1 + 1024, sizeof(float) * 16))
            fail();

        bench_new(firbuf, out1, coeffs);
    }

    report("psy_hp_filter");
}

void checkasm_check_aacencdsp(void)
{
    AACEncDSPContext s = { 0 };
    ff_aacenc_dsp_init(&s);

    test_abs_pow34(&s);
    test_quant_bands(&s);
    test_nmr_trellis_step(&s);
    test_psy_hp_filter(&s);
}
