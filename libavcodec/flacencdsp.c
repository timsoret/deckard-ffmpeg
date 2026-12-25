/*
 * Copyright (c) 2012 Mans Rullgard <mans@mansr.com>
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

#include "config.h"
#include "libavutil/intreadwrite.h"
#include "flac.h"
#include "flacencdsp.h"

#define SAMPLE_SIZE 16
#include "flacdsp_lpc_template.c"

#undef  SAMPLE_SIZE
#define SAMPLE_SIZE 32
#include "flacdsp_lpc_template.c"

static void flac_rice_sum_top_c(uint64_t *sums, const int32_t *res, int n,
                                int pred_order, int pmax)
{
    int parts = 1 << pmax;
    int psize = n >> pmax;
    const int32_t *p     = &res[pred_order];
    const int32_t *p_end = &res[psize];

    for (int i = 0; i < parts; i++) {
        uint64_t sum = 0;
        while (p < p_end) {
            int32_t r = *p++;
            sum += ((uint32_t)r << 1) ^ (uint32_t)(r >> 31);
        }
        sums[i] = sum;
        p_end  += psize;
    }
}

static uint64_t flac_rice_count_exact_c(const int32_t *res, int n, int k)
{
    uint64_t count = (uint64_t)n * (1 + k);

    for (int i = 0; i < n; i++) {
        uint32_t v = ((uint32_t)res[i] << 1) ^ (uint32_t)(res[i] >> 31);
        count += v >> k;
    }
    return count;
}

static void flac_estimate_stereo_sums_c(const int32_t *left_ch,
                                        const int32_t *right_ch,
                                        int n, uint64_t sum[4])
{
    uint64_t s0 = 0, s1 = 0, s2 = 0, s3 = 0;

    for (int i = 2; i < n; i++) {
        int32_t lt = left_ch[i]  - 2 * left_ch[i - 1]  + left_ch[i - 2];
        int32_t rt = right_ch[i] - 2 * right_ch[i - 1] + right_ch[i - 2];
        s0 += (uint32_t)FFABS(lt);
        s1 += (uint32_t)FFABS(rt);
        s2 += (uint32_t)FFABS((lt + rt) >> 1);
        s3 += (uint32_t)FFABS(lt - rt);
    }

    sum[0] = s0;
    sum[1] = s1;
    sum[2] = s2;
    sum[3] = s3;
}

static void flac_decorrelate_stereo_c(int32_t *left, int32_t *right,
                                      int n, int ch_mode)
{
    if (ch_mode == FLAC_CHMODE_MID_SIDE) {
        for (int i = 0; i < n; i++) {
            int32_t tmp = left[i];
            left[i]  = (tmp + right[i]) >> 1;
            right[i] =  tmp - right[i];
        }
    } else if (ch_mode == FLAC_CHMODE_LEFT_SIDE) {
        for (int i = 0; i < n; i++)
            right[i] = left[i] - right[i];
    } else if (ch_mode == FLAC_CHMODE_RIGHT_SIDE) {
        for (int i = 0; i < n; i++)
            left[i] -= right[i];
    }
}

static void flac_encode_residual_fixed_c(int32_t *res, const int32_t *smp,
                                         int n, int order)
{
    int i;
    int warmup = FFMIN(order, n);

    for (i = 0; i < warmup; i++)
        res[i] = smp[i];

    if (order >= n)
        return;

    if (order == 0) {
        memcpy(res, smp, n * sizeof(int32_t));
    } else if (order == 1) {
        for (i = 1; i < n; i++)
            res[i] = smp[i] - smp[i - 1];
    } else if (order == 2) {
        for (i = 2; i < n; i++)
            res[i] = smp[i] - 2 * smp[i - 1] + smp[i - 2];
    } else if (order == 3) {
        for (i = 3; i < n; i++)
            res[i] = smp[i] - 3 * smp[i - 1] + 3 * smp[i - 2] - smp[i - 3];
    } else {
        for (i = 4; i < n; i++)
            res[i] = smp[i] - 4 * smp[i - 1] + 6 * smp[i - 2] - 4 * smp[i - 3] + smp[i - 4];
    }
}

static void flac_pack_s32_to_s24le_c(uint8_t *dst, const int32_t *src, int n)
{
    for (int i = 0; i < n; i++) {
        int32_t v = src[i] >> 8;
        AV_WL24(dst + 3 * i, v);
    }
}

av_cold void ff_flacencdsp_init(FLACEncDSPContext *c)
{
    c->lpc16_encode          = flac_lpc_encode_c_16;
    c->lpc32_encode          = flac_lpc_encode_c_32;
    c->rice_sum_top          = flac_rice_sum_top_c;
    c->rice_count_exact      = flac_rice_count_exact_c;
    c->estimate_stereo_sums  = flac_estimate_stereo_sums_c;
    c->decorrelate_stereo    = flac_decorrelate_stereo_c;
    c->encode_residual_fixed = flac_encode_residual_fixed_c;
    c->pack_s32_to_s24le     = flac_pack_s32_to_s24le_c;

#if ARCH_X86 && HAVE_X86ASM
    ff_flacencdsp_init_x86(c);
#elif ARCH_AARCH64
    ff_flacencdsp_init_aarch64(c);
#endif
}
