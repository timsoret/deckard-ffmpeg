/*
 * Copyright (c) 2023 Institute of Software Chinese Academy of Sciences (ISCAS).
 * Copyright (c) 2024 Geoff Hill <geoff@geoffhill.org>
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
 * with FFmpeg; if not, write to the Free Software Foundation, Inc.,
 * 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.
 */

#include <stdint.h>
#include <string.h>

#include "libavutil/mem_internal.h"

#include "libavcodec/ac3defs.h"
#include "libavcodec/ac3dsp.h"
#include "libavcodec/ac3tab.h"

#include "checkasm.h"

#define randomize_exp(buf, len)        \
    do {                               \
        int i;                         \
        for (i = 0; i < len; i++) {    \
            buf[i] = (uint8_t)rnd();   \
        }                              \
    } while (0)

#define randomize_i24(buf, len)          \
    do {                                 \
        int i;                           \
        for (i = 0; i < len; i++) {      \
            int32_t v = (int32_t)rnd();  \
            int32_t u = (v & 0xFFFFFF);  \
            buf[i] = (v < 0) ? -u : u;   \
        }                                \
    } while (0)

#define randomize_float(buf, len)                               \
    do {                                                        \
        int i;                                                  \
        for (i = 0; i < len; i++) {                             \
            float f = (float)rnd() / (UINT_MAX >> 5) - 16.0f;   \
            buf[i] = f;                                         \
        }                                                       \
    } while (0)

static void check_ac3_exponent_min(AC3DSPContext *c) {
#define MAX_COEFS 256
#define MAX_CTXT 6
#define EXP_SIZE (MAX_CTXT * MAX_COEFS)

    LOCAL_ALIGNED_16(uint8_t, src, [EXP_SIZE]);
    LOCAL_ALIGNED_16(uint8_t, v1, [EXP_SIZE]);
    LOCAL_ALIGNED_16(uint8_t, v2, [EXP_SIZE]);
    int n;

    declare_func(void, uint8_t *, int, int);

    for (n = 0; n < MAX_CTXT; ++n) {
        if (check_func(c->ac3_exponent_min, "ac3_exponent_min_reuse%d", n)) {
            randomize_exp(src, EXP_SIZE);

            memcpy(v1, src, EXP_SIZE);
            memcpy(v2, src, EXP_SIZE);

            call_ref(v1, n, MAX_COEFS);
            call_new(v2, n, MAX_COEFS);

            if (memcmp(v1, v2, EXP_SIZE) != 0)
                fail();

            bench_new(v2, n, MAX_COEFS);
        }
    }

    report("ac3_exponent_min");
}

static void check_ac3_extract_exponents(AC3DSPContext *c) {
#define MAX_EXPS 3072
    LOCAL_ALIGNED_16(int32_t, src, [MAX_EXPS]);
    LOCAL_ALIGNED_16(uint8_t, v1, [MAX_EXPS]);
    LOCAL_ALIGNED_16(uint8_t, v2, [MAX_EXPS]);
    int n;

    declare_func(void, uint8_t *, const int32_t *, int);

    for (n = 512; n <= MAX_EXPS; n += 256) {
        if (check_func(c->extract_exponents, "ac3_extract_exponents_n%d", n)) {
            randomize_i24(src, n);

            call_ref(v1, src, n);
            call_new(v2, src, n);

            if (memcmp(v1, v2, n) != 0)
                fail();

            bench_new(v1, src, n);
        }
    }

    report("ac3_extract_exponents");
}

static void check_float_to_fixed24(AC3DSPContext *c) {
#define BUF_SIZE 1024
    LOCAL_ALIGNED_32(float, src, [BUF_SIZE]);

    declare_func(void, int32_t *, const float *, size_t);

    randomize_float(src, BUF_SIZE);

    if (check_func(c->float_to_fixed24, "float_to_fixed24")) {
        LOCAL_ALIGNED_32(int32_t, dst, [BUF_SIZE]);
        LOCAL_ALIGNED_32(int32_t, dst2, [BUF_SIZE]);

        call_ref(dst, src, BUF_SIZE);
        call_new(dst2, src, BUF_SIZE);

        if (memcmp(dst, dst2, BUF_SIZE * sizeof(*dst)) != 0)
            fail();

        bench_new(dst, src, BUF_SIZE);
    }


    report("float_to_fixed24");
}

static void check_compute_mantissa_size(AC3DSPContext *const c)
{
    declare_func(int, const uint16_t mant_cnt[6][16]);

    if (!check_func(c->compute_mantissa_size, "compute_mantissa_size"))
        return;

    DECLARE_ALIGNED_16(uint16_t, mant_cnt)[AC3_MAX_BLOCKS][16];

    // The maximum of a single value is 3*60 (max_bandwith_code) + 73 + 2
    checkasm_randomize_mask16((uint16_t*)mant_cnt, AC3_MAX_BLOCKS*16, 0xFF);

    int size_ref = call_ref(mant_cnt);
    int size_new = call_new(mant_cnt);

    if (size_ref != size_new)
        fail();

    bench_new(mant_cnt);

    report("compute_mantissa_size");
}

static void check_ac3_sum_square_butterfly_int32(AC3DSPContext *c) {
#define ELEMS 240
    LOCAL_ALIGNED_16(int32_t, lt, [ELEMS]);
    LOCAL_ALIGNED_16(int32_t, rt, [ELEMS]);
    LOCAL_ALIGNED_16(uint64_t, v1, [4]);
    LOCAL_ALIGNED_16(uint64_t, v2, [4]);

    declare_func(void, int64_t[4], const int32_t *, const int32_t *, int);

    randomize_i24(lt, ELEMS);
    randomize_i24(rt, ELEMS);

    if (check_func(c->sum_square_butterfly_int32,
                   "ac3_sum_square_butterfly_int32")) {
        call_ref(v1, lt, rt, ELEMS);
        call_new(v2, lt, rt, ELEMS);

        if (memcmp(v1, v2, sizeof(int64_t[4])) != 0)
            fail();

        bench_new(v2, lt, rt, ELEMS);
    }

    report("ac3_sum_square_butterfly_int32");
}

static void check_ac3_sum_square_butterfly_float(AC3DSPContext *c) {
    LOCAL_ALIGNED_32(float, lt, [ELEMS]);
    LOCAL_ALIGNED_32(float, rt, [ELEMS]);
    LOCAL_ALIGNED_16(float, v1, [4]);
    LOCAL_ALIGNED_16(float, v2, [4]);

    declare_func(void, float[4], const float *, const float *, int);

    randomize_float(lt, ELEMS);
    randomize_float(rt, ELEMS);

    if (check_func(c->sum_square_butterfly_float,
                   "ac3_sum_square_butterfly_float")) {
        call_ref(v1, lt, rt, ELEMS);
        call_new(v2, lt, rt, ELEMS);

        if (!float_near_ulp_array(v1, v2, 15, 4))
            fail();

        bench_new(v2, lt, rt, ELEMS);
    }

    report("ac3_sum_square_butterfly_float");
}

static void check_ac3_bit_alloc_calc_bap(AC3DSPContext *c) {
    LOCAL_ALIGNED_16(int16_t, mask, [AC3_CRITICAL_BANDS]);
    LOCAL_ALIGNED_16(int16_t, psd,  [AC3_MAX_COEFS]);
    LOCAL_ALIGNED_16(uint8_t, bap1, [AC3_MAX_COEFS]);
    LOCAL_ALIGNED_16(uint8_t, bap2, [AC3_MAX_COEFS]);
    static const struct { int start, end, snr, floor; } cases[] = {
        {   0, 253,    0,  0x2f0 },
        {   0, 193, -240,  0x170 },
        {   0,   7,  120,  -2048 },
        {   0,  28,  -64,  0x0f0 },
        {  10,  24,    0,  0x2f0 },
        {  28,  30,    0,  0x2f0 },
        {  37, 253,  320,  0x2b0 },
        {  49, 157, -960,  0x2f0 },
        {  25, 133, 1020,  -2048 },
        {   0, 253, -956,  -2048 },
        { 100, 100,    0,  0x2f0 },
    };

    declare_func(void, int16_t *, int16_t *, int, int, int, int,
                 const uint8_t *, uint8_t *);

    for (int i = 0; i < AC3_CRITICAL_BANDS; i++)
        mask[i] = (int16_t)((int)(rnd() % 4096) - 512);
    for (int i = 0; i < AC3_MAX_COEFS; i++)
        psd[i] = (int16_t)((int)(rnd() % 4096) - 512);

    if (check_func(c->bit_alloc_calc_bap, "ac3_bit_alloc_calc_bap")) {
        for (size_t t = 0; t < FF_ARRAY_ELEMS(cases); t++) {
            memset(bap1, 0xAA, AC3_MAX_COEFS);
            memset(bap2, 0xAA, AC3_MAX_COEFS);
            call_ref(mask, psd, cases[t].start, cases[t].end,
                     cases[t].snr, cases[t].floor, ff_ac3_bap_tab, bap1);
            call_new(mask, psd, cases[t].start, cases[t].end,
                     cases[t].snr, cases[t].floor, ff_ac3_bap_tab, bap2);
            if (memcmp(bap1, bap2, AC3_MAX_COEFS) != 0)
                fail();
        }
        /* Extreme int16 range test */
        for (int i = 0; i < AC3_CRITICAL_BANDS; i++)
            mask[i] = (int16_t)rnd();
        for (int i = 0; i < AC3_MAX_COEFS; i++)
            psd[i] = (int16_t)rnd();
        memset(bap1, 0x55, AC3_MAX_COEFS);
        memset(bap2, 0x55, AC3_MAX_COEFS);
        call_ref(mask, psd, 0, 253, -956, -2048, ff_ac3_bap_tab, bap1);
        call_new(mask, psd, 0, 253, -956, -2048, ff_ac3_bap_tab, bap2);
        if (memcmp(bap1, bap2, AC3_MAX_COEFS) != 0)
            fail();

        bench_new(mask, psd, 0, 253, 0, 0x2f0, ff_ac3_bap_tab, bap2);
    }

    report("ac3_bit_alloc_calc_bap");
}

void checkasm_check_ac3dsp(void)
{
    AC3DSPContext c;
    ff_ac3dsp_init(&c);

    check_ac3_exponent_min(&c);
    check_ac3_extract_exponents(&c);
    check_float_to_fixed24(&c);
    check_compute_mantissa_size(&c);
    check_ac3_sum_square_butterfly_int32(&c);
    check_ac3_sum_square_butterfly_float(&c);
    check_ac3_bit_alloc_calc_bap(&c);
}
