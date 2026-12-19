/*
 * Copyright (c) 2015 James Almer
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

#include <string.h>
#include "checkasm.h"
#include "libavcodec/alacdsp.h"
#include "libavcodec/mathops.h"
#include "libavutil/common.h"
#include "libavutil/internal.h"
#include "libavutil/mem_internal.h"

#define BUF_SIZE 256
#define MAX_CHANNELS 2

#define randomize_buffers()                           \
    do {                                              \
        int i;                                        \
        for (i = 0; i < BUF_SIZE*MAX_CHANNELS; i++) { \
            int32_t r = sign_extend(rnd(), 24);       \
            ref_buf[i] = r;                           \
            new_buf[i] = r;                           \
        }                                             \
    } while (0)

static void check_decorrelate_stereo(void)
{
    LOCAL_ALIGNED_16(int32_t, ref_buf, [BUF_SIZE*MAX_CHANNELS]);
    LOCAL_ALIGNED_16(int32_t, new_buf, [BUF_SIZE*MAX_CHANNELS]);
    int32_t *ref[2] = { &ref_buf[BUF_SIZE*0], &ref_buf[BUF_SIZE*1] };
    int32_t *new[2] = { &new_buf[BUF_SIZE*0], &new_buf[BUF_SIZE*1] };
    ALACDSPContext c;

    ff_alacdsp_init(&c);
    if (check_func(c.decorrelate_stereo, "alac_decorrelate_stereo")) {
        int len    = (rnd() & 0xFF) + 1;
        int shift  =  rnd() & 0x1F;
        int weight =  rnd() & 0xFF;
        declare_func(void, int32_t *buf[2], int len, int shift, int weight);

        randomize_buffers();
        call_ref(ref, len, shift, weight);
        call_new(new, len, shift, weight);
        if (memcmp(ref[0], new[0], len * sizeof(int32_t)) ||
            memcmp(ref[1], new[1], len * sizeof(int32_t)))
            fail();
        bench_new(new, BUF_SIZE, shift, weight);
    }

    report("decorrelate_stereo");
}

#undef randomize_buffers
#define randomize_buffers()                           \
    do {                                              \
        int i, j;                                     \
        for (i = 0; i < BUF_SIZE; i++) {              \
            for (j = 0; j < ch; j++) {                \
                int32_t r = sign_extend(rnd(), 24);   \
                ref[j][i] = r;                        \
                new[j][i] = r;                        \
                r = rnd() & 0xFF;                     \
                ref_ebb[j][i] = r;                    \
                new_ebb[j][i] = r;                    \
            }                                         \
        }                                             \
    } while (0)

static void check_append_extra_bits(void)
{
    LOCAL_ALIGNED_16(int32_t, ref_buf, [BUF_SIZE*MAX_CHANNELS*2]);
    LOCAL_ALIGNED_16(int32_t, new_buf, [BUF_SIZE*MAX_CHANNELS*2]);
    int32_t *ref[2]     = { &ref_buf[BUF_SIZE*0], &ref_buf[BUF_SIZE*1] };
    int32_t *new[2]     = { &new_buf[BUF_SIZE*0], &new_buf[BUF_SIZE*1] };
    int32_t *ref_ebb[2] = { &ref_buf[BUF_SIZE*2], &ref_buf[BUF_SIZE*3] };
    int32_t *new_ebb[2] = { &new_buf[BUF_SIZE*2], &new_buf[BUF_SIZE*3] };
    ALACDSPContext c;
    static const char * const channels[2] = { "mono", "stereo" };
    int ch;

    ff_alacdsp_init(&c);
    for (ch = 1; ch <= 2; ch++) {
        if (check_func(c.append_extra_bits[ch-1], "alac_append_extra_bits_%s", channels[ch-1])) {
            int len    = (rnd() & 0xFF) + 1;
            declare_func(void, int32_t *buf[2], int32_t *ebb[2], int ebits, int ch, int len);

            randomize_buffers();
            call_ref(ref, ref_ebb, 8, ch, len);
            call_new(new, new_ebb, 8, ch, len);
            if (            memcmp(ref[0], new[0], len * sizeof(int32_t)) ||
                (ch == 2 && memcmp(ref[1], new[1], len * sizeof(int32_t))))
                fail();
            bench_new(new, new_ebb, 8, ch, BUF_SIZE);
        }
    }

    report("append_extra_bits");
}

static void check_lpc_prediction(void)
{
    LOCAL_ALIGNED_16(int32_t, err_buf, [BUF_SIZE]);
    LOCAL_ALIGNED_16(uint32_t, ref_out, [BUF_SIZE]);
    LOCAL_ALIGNED_16(uint32_t, new_out, [BUF_SIZE]);
    int16_t ref_coefs[16], new_coefs[16];
    ALACDSPContext c;
    static const int bps_list[] = { 16, 17, 24, 25 };

    ff_alacdsp_init(&c);
    for (int idx = 0; idx < 5; idx++) {
        int order = idx + 4;
        if (check_func(c.lpc_prediction[idx], "alac_lpc_prediction_%d", order)) {
            declare_func(void, int32_t *error_buffer, uint32_t *buffer_out,
                         int nb_samples, int bps, int16_t *lpc_coefs, int lpc_quant);
            for (int b = 0; b < FF_ARRAY_ELEMS(bps_list); b++) {
                int bps = bps_list[b];
                int quant = (rnd() % 12) + 4;
                const int test_lens[] = { 1, 2, order, order + 1, order + 2, BUF_SIZE };
                for (int t = 0; t < FF_ARRAY_ELEMS(test_lens); t++) {
                    int len = test_lens[t];
                    for (int i = 0; i < BUF_SIZE; i++) {
                        err_buf[i] = sign_extend(rnd(), bps > 16 ? 18 : 12);
                        ref_out[i] = new_out[i] = 0x5A5A5A5Au;
                    }
                    for (int j = 0; j < 16; j++)
                        ref_coefs[j] = new_coefs[j] = sign_extend(rnd(), 12);

                    call_ref(err_buf, ref_out, len, bps, ref_coefs, quant);
                    call_new(err_buf, new_out, len, bps, new_coefs, quant);
                    if (memcmp(ref_out, new_out, BUF_SIZE * sizeof(uint32_t)) ||
                        memcmp(ref_coefs, new_coefs, sizeof(ref_coefs)))
                        fail();
                }
            }
            for (int i = 0; i < BUF_SIZE; i++)
                err_buf[i] = sign_extend(rnd(), 12);
            for (int j = 0; j < 16; j++)
                new_coefs[j] = sign_extend(rnd(), 12);
            bench_new(err_buf, new_out, BUF_SIZE, 16, new_coefs, 9);
        }
    }

    report("lpc_prediction");
}

void checkasm_check_alacdsp(void)
{
    check_decorrelate_stereo();
    check_append_extra_bits();
    check_lpc_prediction();
}
