/*
 * The simplest mpeg encoder (well, it was the simplest!)
 * Copyright (c) 2000,2001 Fabrice Bellard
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

#include "libavutil/attributes.h"
#include "libavutil/cpu.h"
#include "libavutil/mem_internal.h"
#include "libavutil/x86/cpu.h"
#include "libavcodec/avcodec.h"
#include "libavcodec/idctdsp.h"
#include "libavcodec/mathops.h"
#include "libavcodec/mpegvideoenc.h"

#define QUANT_BIAS_SHIFT 8
#define QMAT_SHIFT       21

/* not permutated inverse zigzag_direct + 1 */
DECLARE_ALIGNED(16, static const uint16_t, inv_zigzag_direct16)[64] = {
    1,  2,  6,  7,  15, 16, 28, 29,
    3,  5,  8,  14, 17, 27, 30, 43,
    4,  9,  13, 18, 26, 31, 42, 44,
    10, 12, 19, 25, 32, 41, 45, 54,
    11, 20, 24, 33, 40, 46, 53, 55,
    21, 23, 34, 39, 47, 52, 56, 61,
    22, 35, 38, 48, 51, 57, 60, 62,
    36, 37, 49, 50, 58, 59, 63, 64,
};

#if HAVE_SSE2_INLINE
#define COMPILE_TEMPLATE_SSSE3  0
#define RENAME(a)      a ## _sse2
#include "mpegvideoenc_template.c"
#endif /* HAVE_SSE2_INLINE */

#if HAVE_SSSE3_INLINE
#undef COMPILE_TEMPLATE_SSSE3
#define COMPILE_TEMPLATE_SSSE3  1
#undef RENAME
#define RENAME(a)      a ## _ssse3
#include "mpegvideoenc_template.c"
#endif /* HAVE_SSSE3_INLINE */

#if ARCH_X86_64 && HAVE_AVX2_EXTERNAL
int ff_mpv_quantize_q21_avx2(int16_t *block, const int *qmat, int bias,
                             int start_last_p1, int perm_type, int *max_out);

static int dct_quantize_avx2(MPVEncContext *const s,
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

    if (scantable == ff_zigzag_direct &&
        bias < (1 << QMAT_SHIFT) && bias > -(1 << 30)) {
        const enum idct_permutation_type perm = s->c.idsp.perm_type;
        int simd_perm = (perm == FF_IDCT_PERM_NONE ||
                         perm == FF_IDCT_PERM_TRANSPOSE) ? (int)perm : FF_IDCT_PERM_NONE;

        last_non_zero_p1 = ff_mpv_quantize_q21_avx2(block, qmat, bias,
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
#endif /* ARCH_X86_64 && HAVE_AVX2_EXTERNAL */

av_cold void ff_dct_encode_init_x86(MPVEncContext *const s)
{
    const int dct_algo = s->c.avctx->dct_algo;
    int cpu_flags = av_get_cpu_flags();

    if (dct_algo == FF_DCT_AUTO || dct_algo == FF_DCT_MMX) {
#if HAVE_SSE2_INLINE
        if (INLINE_SSE2(cpu_flags)) {
            s->dct_quantize = dct_quantize_sse2;
        }
#if HAVE_SSSE3_INLINE
        if (INLINE_SSSE3(cpu_flags))
            s->dct_quantize = dct_quantize_ssse3;
#endif
#endif
    }

#if ARCH_X86_64 && HAVE_AVX2_EXTERNAL
    if (EXTERNAL_AVX2_FAST(cpu_flags))
        s->dct_quantize = dct_quantize_avx2;
#endif
}
