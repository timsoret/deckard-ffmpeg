/*
 * Checkasm unit tests for FLAC encoder DSP functions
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
#include "libavcodec/flac.h"
#include "libavcodec/flacencdsp.h"
#include "libavcodec/mathops.h"
#include "libavutil/common.h"
#include "libavutil/mem_internal.h"

#define BENCH_LEN 4608
#define PAD_LEN   32

static void check_lpc16(FLACEncDSPContext *c)
{
    static const int orders[] = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 12, 16, 24, 32 };
    LOCAL_ALIGNED_32(int32_t, smp,     [BENCH_LEN + PAD_LEN]);
    LOCAL_ALIGNED_32(int32_t, ref_res, [BENCH_LEN + PAD_LEN]);
    LOCAL_ALIGNED_32(int32_t, new_res, [BENCH_LEN + PAD_LEN]);
    LOCAL_ALIGNED_32(int32_t, coefs,   [32]);

    for (size_t oi = 0; oi < FF_ARRAY_ELEMS(orders); oi++) {
        int order = orders[oi];
        if (check_func(c->lpc16_encode, "flac_lpc16_encode_%d", order)) {
            declare_func(void, int32_t *res, const int32_t *smp, int len,
                         int order, const int32_t coefs[32], int shift);
            int shift = rnd() % 16;
            int coeff_prec = av_clip(32 - 16 - av_log2(order), 1, 15);
            const int test_lens[] = {
                order, order + 1, order + 3, order + 7, order + 8,
                order + 15, order + 16, order + 31, order + 32, 137, 256
            };

            for (int j = 0; j < 32; j++)
                coefs[j] = sign_extend(rnd(), coeff_prec);
            for (int i = 0; i < BENCH_LEN + PAD_LEN; i++)
                smp[i] = sign_extend(rnd(), 16);

            for (size_t li = 0; li < FF_ARRAY_ELEMS(test_lens); li++) {
                int len = test_lens[li];
                for (int i = 0; i < len + 16; i++)
                    ref_res[i] = new_res[i] = 0x5A5A5A5A;

                call_ref(ref_res, smp, len, order, coefs, shift);
                call_new(new_res, smp, len, order, coefs, shift);

                if (memcmp(ref_res, new_res, len * sizeof(int32_t))) {
                    fail();
                    break;
                }
                if (func_new != func_ref) {
                    for (int i = len; i < len + 16; i++) {
                        if (new_res[i] != 0x5A5A5A5A) {
                            fprintf(stderr, "lpc16 overwrite past len=%d at idx=%d\n", len, i);
                            fail();
                            break;
                        }
                    }
                }
            }

            if (order == 8 || order == 12 || order == 32)
                bench_new(new_res, smp, BENCH_LEN, order, coefs, shift);
        }
    }
    report("lpc16_encode");
}

static void check_lpc32(FLACEncDSPContext *c)
{
    static const int orders[] = { 1, 2, 3, 4, 5, 6, 7, 8, 9, 12, 16, 24, 32 };
    LOCAL_ALIGNED_32(int32_t, smp,     [BENCH_LEN + PAD_LEN]);
    LOCAL_ALIGNED_32(int32_t, ref_res, [BENCH_LEN + PAD_LEN]);
    LOCAL_ALIGNED_32(int32_t, new_res, [BENCH_LEN + PAD_LEN]);
    LOCAL_ALIGNED_32(int32_t, coefs,   [32]);

    for (size_t oi = 0; oi < FF_ARRAY_ELEMS(orders); oi++) {
        int order = orders[oi];
        if (check_func(c->lpc32_encode, "flac_lpc32_encode_%d", order)) {
            declare_func(void, int32_t *res, const int32_t *smp, int len,
                         int order, const int32_t coefs[32], int shift);
            const int test_lens[] = {
                order, order + 1, order + 3, order + 7, order + 8,
                order + 15, order + 16, order + 31, order + 32, 137, 256
            };

            /* Test both normal 24-bit audio and extreme 32-bit saturating clip cases */
            for (int mode = 0; mode < 2; mode++) {
                int shift = mode ? (rnd() % 4) : (rnd() % 16);
                for (int j = 0; j < 32; j++)
                    coefs[j] = mode ? (int32_t)rnd() : sign_extend(rnd(), 15);
                for (int i = 0; i < BENCH_LEN + PAD_LEN; i++)
                    smp[i] = mode ? (int32_t)rnd() : sign_extend(rnd(), 24);

                for (size_t li = 0; li < FF_ARRAY_ELEMS(test_lens); li++) {
                    int len = test_lens[li];
                    for (int i = 0; i < len + 16; i++)
                        ref_res[i] = new_res[i] = 0x5A5A5A5A;

                    call_ref(ref_res, smp, len, order, coefs, shift);
                    call_new(new_res, smp, len, order, coefs, shift);

                    if (memcmp(ref_res, new_res, len * sizeof(int32_t))) {
                        fail();
                        break;
                    }
                    if (func_new != func_ref) {
                        for (int i = len; i < len + 16; i++) {
                            if (new_res[i] != 0x5A5A5A5A) {
                                fprintf(stderr, "lpc32 overwrite past len=%d at idx=%d\n", len, i);
                                fail();
                                break;
                            }
                        }
                    }
                }
            }

            if (order == 8 || order == 12 || order == 32)
                bench_new(new_res, smp, BENCH_LEN, order, coefs, 10);
        }
    }
    report("lpc32_encode");
}

static void check_rice_sum_top(FLACEncDSPContext *c)
{
    LOCAL_ALIGNED_32(int32_t, res, [BENCH_LEN]);
    LOCAL_ALIGNED_32(uint64_t, ref_sums, [256]);
    LOCAL_ALIGNED_32(uint64_t, new_sums, [256]);

    if (check_func(c->rice_sum_top, "flac_rice_sum_top")) {
        declare_func(void, uint64_t *sums, const int32_t *res, int n,
                     int pred_order, int pmax);
        static const struct { int n, pmax, pred; } cases[] = {
            { 4608, 8,  8 },
            { 4608, 8, 12 },
            { 4608, 8, 18 },
            { 4608, 3,  8 },
            { 4096, 8,  0 },
            { 4096, 8,  8 },
            { 4096, 7, 12 },
            { 1152, 0,  4 },
            { 1152, 6,  3 },
        };

        for (int i = 0; i < BENCH_LEN; i++)
            res[i] = (i & 63) == 0 ? (int32_t)rnd() : sign_extend(rnd(), 20);
        res[8]  = INT32_MIN;
        res[9]  = INT32_MAX;
        res[10] = 0;

        for (size_t ci = 0; ci < FF_ARRAY_ELEMS(cases); ci++) {
            int parts = 1 << cases[ci].pmax;
            memset(ref_sums, 0xCC, 256 * sizeof(uint64_t));
            memset(new_sums, 0xCC, 256 * sizeof(uint64_t));
            call_ref(ref_sums, res, cases[ci].n, cases[ci].pred, cases[ci].pmax);
            call_new(new_sums, res, cases[ci].n, cases[ci].pred, cases[ci].pmax);
            if (memcmp(ref_sums, new_sums, parts * sizeof(uint64_t)))
                fail();
        }
        bench_new(new_sums, res, BENCH_LEN, 8, 8);
    }
    report("rice_sum_top");
}

static void check_rice_count_exact(FLACEncDSPContext *c)
{
    LOCAL_ALIGNED_32(int32_t, res, [BENCH_LEN]);

    if (check_func(c->rice_count_exact, "flac_rice_count_exact")) {
        declare_func(uint64_t, const int32_t *res, int n, int k);
        static const int lens[] = { 0, 1, 3, 7, 8, 15, 16, 17, 18, 137, BENCH_LEN };
        static const int ks[]   = { 0, 1, 4, 8, 14, 15, 24, 30 };

        for (int i = 0; i < BENCH_LEN; i++)
            res[i] = (i & 31) == 0 ? (int32_t)rnd() : sign_extend(rnd(), 20);
        res[0] = INT32_MIN;
        res[1] = INT32_MAX;

        for (size_t ki = 0; ki < FF_ARRAY_ELEMS(ks); ki++) {
            for (size_t li = 0; li < FF_ARRAY_ELEMS(lens); li++) {
                uint64_t ref = call_ref(res, lens[li], ks[ki]);
                uint64_t got = call_new(res, lens[li], ks[ki]);
                if (ref != got)
                    fail();
            }
        }
        bench_new(res, BENCH_LEN, 8);
    }
    report("rice_count_exact");
}

static void check_estimate_stereo_sums(FLACEncDSPContext *c)
{
    LOCAL_ALIGNED_32(int32_t, left,  [BENCH_LEN]);
    LOCAL_ALIGNED_32(int32_t, right, [BENCH_LEN]);
    uint64_t ref_sum[4], new_sum[4];

    if (check_func(c->estimate_stereo_sums, "flac_estimate_stereo_sums")) {
        declare_func(void, const int32_t *left_ch, const int32_t *right_ch,
                     int n, uint64_t sum[4]);
        static const int lens[] = { 0, 1, 2, 3, 7, 9, 10, 17, 137, BENCH_LEN };

        for (int i = 0; i < BENCH_LEN; i++) {
            left[i]  = sign_extend(rnd(), 24);
            right[i] = sign_extend(rnd(), 24);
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

static void check_decorrelate_stereo(FLACEncDSPContext *c)
{
    LOCAL_ALIGNED_32(int32_t, ref_l, [BENCH_LEN + PAD_LEN]);
    LOCAL_ALIGNED_32(int32_t, ref_r, [BENCH_LEN + PAD_LEN]);
    LOCAL_ALIGNED_32(int32_t, new_l, [BENCH_LEN + PAD_LEN]);
    LOCAL_ALIGNED_32(int32_t, new_r, [BENCH_LEN + PAD_LEN]);
    static const char *const names[3] = { "left_side", "right_side", "mid_side" };
    static const int lens[] = { 0, 1, 7, 15, 16, 17, 137, BENCH_LEN };

    for (int mode = 1; mode <= 3; mode++) {
        if (check_func(c->decorrelate_stereo, "flac_decorrelate_%s", names[mode - 1])) {
            declare_func(void, int32_t *left, int32_t *right, int n, int ch_mode);
            for (size_t li = 0; li < FF_ARRAY_ELEMS(lens); li++) {
                int len = lens[li];
                for (int i = 0; i < len + 16; i++) {
                    int32_t l = i < len ? sign_extend(rnd(), 24) : 0x5A5A5A5A;
                    int32_t r = i < len ? sign_extend(rnd(), 24) : 0x5A5A5A5A;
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
    report("decorrelate_stereo");
}

static void check_encode_residual_fixed(FLACEncDSPContext *c)
{
    LOCAL_ALIGNED_32(int32_t, smp,     [BENCH_LEN + PAD_LEN]);
    LOCAL_ALIGNED_32(int32_t, ref_res, [BENCH_LEN + PAD_LEN]);
    LOCAL_ALIGNED_32(int32_t, new_res, [BENCH_LEN + PAD_LEN]);

    for (int order = 0; order <= 4; order++) {
        if (check_func(c->encode_residual_fixed, "flac_encode_residual_fixed_%d", order)) {
            declare_func(void, int32_t *res, const int32_t *smp, int n, int order);
            const int lens[] = { order, order + 1, order + 7, order + 8, order + 15, order + 16, 137, BENCH_LEN };

            for (int i = 0; i < BENCH_LEN + PAD_LEN; i++)
                smp[i] = sign_extend(rnd(), 24);

            for (size_t li = 0; li < FF_ARRAY_ELEMS(lens); li++) {
                int len = lens[li];
                for (int i = 0; i < len + 16; i++)
                    ref_res[i] = new_res[i] = 0x5A5A5A5A;
                call_ref(ref_res, smp, len, order);
                call_new(new_res, smp, len, order);
                if (memcmp(ref_res, new_res, (len + 16) * sizeof(int32_t)))
                    fail();
            }
            bench_new(new_res, smp, BENCH_LEN, order);
        }
    }
    report("encode_residual_fixed");
}

static void check_pack_s32_to_s24le(FLACEncDSPContext *c)
{
    LOCAL_ALIGNED_32(int32_t, src,     [BENCH_LEN * 2]);
    LOCAL_ALIGNED_32(uint8_t, ref_dst, [BENCH_LEN * 6 + PAD_LEN]);
    LOCAL_ALIGNED_32(uint8_t, new_dst, [BENCH_LEN * 6 + PAD_LEN]);

    if (check_func(c->pack_s32_to_s24le, "flac_pack_s32_to_s24le")) {
        declare_func(void, uint8_t *dst, const int32_t *src, int n);
        static const int lens[] = { 0, 1, 2, 3, 4, 5, 7, 8, 9, 15, 16, 17, 137, BENCH_LEN * 2 };

        for (int i = 0; i < BENCH_LEN * 2; i++)
            src[i] = (int32_t)rnd();

        for (size_t li = 0; li < FF_ARRAY_ELEMS(lens); li++) {
            int len = lens[li];
            memset(ref_dst, 0xA5, 3 * len + 16);
            memset(new_dst, 0xA5, 3 * len + 16);
            call_ref(ref_dst, src, len);
            call_new(new_dst, src, len);
            if (memcmp(ref_dst, new_dst, 3 * len + 16))
                fail();
        }
        bench_new(new_dst, src, BENCH_LEN * 2);
    }
    report("pack_s32_to_s24le");
}

void checkasm_check_flacencdsp(void)
{
    FLACEncDSPContext c;

    ff_flacencdsp_init(&c);
    check_lpc16(&c);
    check_lpc32(&c);
    check_rice_sum_top(&c);
    check_rice_count_exact(&c);
    check_estimate_stereo_sums(&c);
    check_decorrelate_stereo(&c);
    check_encode_residual_fixed(&c);
    check_pack_s32_to_s24le(&c);
}
