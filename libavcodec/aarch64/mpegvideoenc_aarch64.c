/*
 * AArch64 NEON MPEG video encoder DCT quantization
 *
 * Copyright (c) 2026 Deckard FFmpeg contributors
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

#include <stdint.h>

#include "libavutil/attributes.h"
#include "libavutil/aarch64/cpu.h"
#include "libavcodec/avcodec.h"
#include "libavcodec/idctdsp.h"
#include "libavcodec/mathops.h"
#include "libavcodec/mpegvideoenc.h"

#define QUANT_BIAS_SHIFT 8
#define QMAT_SHIFT       21

int ff_mpv_quantize_q21_neon(int16_t *block, const int *qmat, int bias,
                             int start_last_p1, int perm_type, int *max_out);

void ff_dct_encode_init_aarch64(MPVEncContext *const s);

static int dct_quantize_neon(MPVEncContext *const s,
                             int16_t *block, int n,
                             int qscale, int *overflow)
{
    int last_non_zero_p1, q, dc = 0, max = 0;
    const int *qmat;
    const uint8_t *scantable;
    int bias, start_i;

    s->fdsp.fdct(block);

    if (s->dct_error_sum) {
        const int intra = s->c.mb_intra;
        s->dct_count[intra]++;
        s->mpvencdsp.denoise_dct(block, s->dct_error_sum[intra], s->dct_offset[intra]);
    }

    if (s->c.mb_intra) {
        scantable = s->c.intra_scantable.scantable;
        if (!s->c.h263_aic) {
            q = (n < 4 ? s->c.y_dc_scale : s->c.c_dc_scale) << 3;
        } else {
            q = 1 << 3;
        }
        dc = (block[0] + (q >> 1)) / q;
        block[0] = 0;
        start_i = 1;
        qmat = n < 4 ? s->q_intra_matrix[qscale] : s->q_chroma_intra_matrix[qscale];
        bias = s->intra_quant_bias * (1 << (QMAT_SHIFT - QUANT_BIAS_SHIFT));
    } else {
        scantable = s->c.inter_scantable.scantable;
        start_i = 0;
        qmat = s->q_inter_matrix[qscale];
        bias = s->inter_quant_bias * (1 << (QMAT_SHIFT - QUANT_BIAS_SHIFT));
    }

    /* Fast NEON path when using standard zigzag scan and normal bias range */
    if (scantable == ff_zigzag_direct &&
        bias < (1 << QMAT_SHIFT) && bias > -(1 << 30)) {
        const enum idct_permutation_type perm = s->c.idsp.perm_type;
        int simd_perm = (perm == FF_IDCT_PERM_NONE ||
                         perm == FF_IDCT_PERM_TRANSPOSE ||
                         perm == FF_IDCT_PERM_PARTTRANS) ? (int)perm : FF_IDCT_PERM_NONE;

        last_non_zero_p1 = ff_mpv_quantize_q21_neon(block, qmat, bias,
                                                    start_i, simd_perm, &max);
        if (s->c.mb_intra)
            block[0] = dc;
        *overflow = s->max_qcoeff < max;

        if (perm != FF_IDCT_PERM_NONE && simd_perm == FF_IDCT_PERM_NONE)
            ff_block_permute(block, s->c.idsp.idct_permutation,
                             scantable, last_non_zero_p1 - 1);

        return last_non_zero_p1 - 1;
    }

    /* Scalar fallback for non-zigzag alternate_scan or extreme bias */
    {
        unsigned int threshold1 = (1U << QMAT_SHIFT) - bias - 1;
        unsigned int threshold2 = threshold1 << 1;
        int last_non_zero = start_i - 1;

        for (int i = 63; i >= start_i; i--) {
            const int j = scantable[i];
            int64_t level = (int64_t)block[j] * qmat[j];
            if ((uint64_t)(level + threshold1) > threshold2) {
                last_non_zero = i;
                break;
            } else {
                block[j] = 0;
            }
        }
        for (int i = start_i; i <= last_non_zero; i++) {
            const int j = scantable[i];
            int64_t level = (int64_t)block[j] * qmat[j];
            if ((uint64_t)(level + threshold1) > threshold2) {
                if (level > 0) {
                    level = (bias + level) >> QMAT_SHIFT;
                    block[j] = level;
                } else {
                    level = (bias - level) >> QMAT_SHIFT;
                    block[j] = -level;
                }
                max |= level;
            } else {
                block[j] = 0;
            }
        }
        if (s->c.mb_intra)
            block[0] = dc;
        *overflow = s->max_qcoeff < max;
        if (s->c.idsp.perm_type != FF_IDCT_PERM_NONE)
            ff_block_permute(block, s->c.idsp.idct_permutation,
                             scantable, last_non_zero);
        return last_non_zero;
    }
}

av_cold void ff_dct_encode_init_aarch64(MPVEncContext *const s)
{
    int cpu_flags = av_get_cpu_flags();

    if (have_neon(cpu_flags))
        s->dct_quantize = dct_quantize_neon;
}
