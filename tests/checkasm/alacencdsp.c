/*
 * Checkasm unit tests for ALAC encoder DSP functions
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

#include <string.h>

#include "checkasm.h"
#include "libavcodec/alacencdsp.h"
#include "libavcodec/mathops.h"
#include "libavutil/common.h"
#include "libavutil/mem_internal.h"

#define BENCH_LEN 4096
#define PAD_LEN   32

static void check_lpc_prediction(ALACEncDSPContext *c)
{
    LOCAL_ALIGNED_32(int32_t, samples, [BENCH_LEN + PAD_LEN]);
    LOCAL_ALIGNED_32(int32_t, ref_res, [BENCH_LEN + PAD_LEN]);
    LOCAL_ALIGNED_32(int32_t, new_res, [BENCH_LEN + PAD_LEN]);
    LOCAL_ALIGNED_32(int32_t, coefs,   [16]);
    static const int bps_list[] = { 16, 17, 24, 25 };

    for (int idx = 0; idx < 5; idx++) {
        int order = idx + 4;
        if (check_func(c->lpc_prediction[idx], "alac_enc_lpc_prediction_%d", order)) {
            declare_func(void, const int32_t *samples, int32_t *residual,
                         int nb_samples, int bps, const int32_t *lpc_coefs,
                         int lpc_quant);
            const int test_lens[] = { 1, 2, order, order + 1, order + 2, 137, 512 };

            for (size_t bi = 0; bi < FF_ARRAY_ELEMS(bps_list); bi++) {
                int bps   = bps_list[bi];
                int quant = (rnd() % 15) + 1;
                for (size_t li = 0; li < FF_ARRAY_ELEMS(test_lens); li++) {
                    int len = test_lens[li];
                    for (int i = 0; i < len + 16; i++) {
                        samples[i] = sign_extend(rnd(), bps > 17 ? 18 : 16);
                        ref_res[i] = new_res[i] = 0x5A5A5A5A;
                    }
                    for (int j = 0; j < 16; j++)
                        coefs[j] = sign_extend(rnd(), 9);

                    call_ref(samples, ref_res, len, bps, coefs, quant);
                    call_new(samples, new_res, len, bps, coefs, quant);

                    if (memcmp(ref_res, new_res, (len + 16) * sizeof(int32_t))) {
                        fail();
                        break;
                    }
                }
            }

            /* Realistic correlated 16-bit audio signal benchmark */
            {
                int32_t acc = 0;
                for (int i = 0; i < BENCH_LEN; i++) {
                    acc = (acc * 7 + sign_extend(rnd(), 15)) >> 3;
                    samples[i] = acc;
                }
            }
            coefs[0] = 160; coefs[1] = -190; coefs[2] = 170; coefs[3] = -130;
            coefs[4] = 80;  coefs[5] = -25;  coefs[6] = 10;  coefs[7] = -4;
            bench_new(samples, new_res, BENCH_LEN, 16, coefs, 6);
        }
    }
    report("lpc_prediction");
}

static void check_estimate_stereo_sums(ALACEncDSPContext *c)
{
    LOCAL_ALIGNED_32(int32_t, left,  [BENCH_LEN]);
    LOCAL_ALIGNED_32(int32_t, right, [BENCH_LEN]);
    uint64_t ref_sum[4], new_sum[4];
    static const int lens[] = { 0, 1, 2, 3, 7, 9, 10, 17, 137, BENCH_LEN };

    if (check_func(c->estimate_stereo_sums, "alac_enc_estimate_stereo_sums")) {
        declare_func(void, const int32_t *left_ch, const int32_t *right_ch,
                     int n, uint64_t sum[4]);
        for (int i = 0; i < BENCH_LEN; i++) {
            left[i]  = sign_extend(rnd(), 16);
            right[i] = sign_extend(rnd(), 16);
        }
        for (size_t li = 0; li < FF_ARRAY_ELEMS(lens); li++) {
            call_ref(left, right, lens[li], ref_sum);
            call_new(left, right, lens[li], new_sum);
            if (memcmp(ref_sum, new_sum, sizeof(ref_sum)))
                fail();
        }
        bench_new(left, right, BENCH_LEN, new_sum);
    }
    report("estimate_stereo_sums");
}

static void check_stereo_decorrelate(ALACEncDSPContext *c)
{
    LOCAL_ALIGNED_32(int32_t, ref_l, [BENCH_LEN + PAD_LEN]);
    LOCAL_ALIGNED_32(int32_t, ref_r, [BENCH_LEN + PAD_LEN]);
    LOCAL_ALIGNED_32(int32_t, new_l, [BENCH_LEN + PAD_LEN]);
    LOCAL_ALIGNED_32(int32_t, new_r, [BENCH_LEN + PAD_LEN]);
    static const char *const names[3] = { "left_side", "right_side", "mid_side" };
    static const int lens[] = { 0, 1, 7, 15, 16, 17, 137, BENCH_LEN };

    for (int mode = 1; mode <= 3; mode++) {
        if (check_func(c->stereo_decorrelate, "alac_enc_decorrelate_%s", names[mode - 1])) {
            declare_func(void, int32_t *left, int32_t *right, int n, int mode);
            for (size_t li = 0; li < FF_ARRAY_ELEMS(lens); li++) {
                int len = lens[li];
                for (int i = 0; i < len + 16; i++) {
                    int32_t l = i < len ? sign_extend(rnd(), 16) : 0x5A5A5A5A;
                    int32_t r = i < len ? sign_extend(rnd(), 16) : 0x5A5A5A5A;
                    ref_l[i] = new_l[i] = l;
                    ref_r[i] = new_r[i] = r;
                }
                call_ref(ref_l, ref_r, len, mode);
                call_new(new_l, new_r, len, mode);
                if (memcmp(ref_l, new_l, (len + 16) * sizeof(int32_t)) ||
                    memcmp(ref_r, new_r, (len + 16) * sizeof(int32_t)))
                    fail();
            }
            bench_new(new_l, new_r, BENCH_LEN, mode);
        }
    }
    report("stereo_decorrelate");
}

static void check_extract_s32_extra_bits(ALACEncDSPContext *c)
{
    LOCAL_ALIGNED_32(int32_t, src,       [BENCH_LEN + PAD_LEN]);
    LOCAL_ALIGNED_32(int32_t, ref_smp,   [BENCH_LEN + PAD_LEN]);
    LOCAL_ALIGNED_32(int32_t, ref_extra, [BENCH_LEN + PAD_LEN]);
    LOCAL_ALIGNED_32(int32_t, new_smp,   [BENCH_LEN + PAD_LEN]);
    LOCAL_ALIGNED_32(int32_t, new_extra, [BENCH_LEN + PAD_LEN]);
    static const int lens[] = { 0, 1, 7, 8, 15, 16, 17, 137, BENCH_LEN };

    if (check_func(c->extract_s32_extra_bits, "alac_enc_extract_s32_extra_bits")) {
        declare_func(void, int32_t *smp, int32_t *extra, const int32_t *src, int n);
        for (int i = 0; i < BENCH_LEN + PAD_LEN; i++)
            src[i] = (int32_t)rnd();
        for (size_t li = 0; li < FF_ARRAY_ELEMS(lens); li++) {
            int len = lens[li];
            for (int i = 0; i < len + 16; i++) {
                ref_smp[i] = new_smp[i] = 0x5A5A5A5A;
                ref_extra[i] = new_extra[i] = 0x5A5A5A5A;
            }
            call_ref(ref_smp, ref_extra, src, len);
            call_new(new_smp, new_extra, src, len);
            if (memcmp(ref_smp, new_smp, (len + 16) * sizeof(int32_t)) ||
                memcmp(ref_extra, new_extra, (len + 16) * sizeof(int32_t)))
                fail();
        }
        bench_new(new_smp, new_extra, src, BENCH_LEN);
    }
    report("extract_s32_extra_bits");
}

void checkasm_check_alacencdsp(void)
{
    ALACEncDSPContext c;

    ff_alacencdsp_init(&c);
    check_lpc_prediction(&c);
    check_estimate_stereo_sums(&c);
    check_stereo_decorrelate(&c);
    check_extract_s32_extra_bits(&c);
}
