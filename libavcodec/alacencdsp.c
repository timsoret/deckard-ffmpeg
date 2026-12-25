/*
 * ALAC encoder DSP functions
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
#include "libavutil/attributes.h"
#include "libavutil/common.h"
#include "mathops.h"
#include "alacencdsp.h"

static av_always_inline void alac_enc_lpc_prediction_c(const int32_t *samples,
                                                       int32_t *residual,
                                                       int nb_samples, int bps,
                                                       const int32_t *lpc_coefs,
                                                       int lpc_quant, int order)
{
    int32_t coefs[8];
    int i, warmup;

    if (nb_samples <= 0)
        return;

    residual[0] = samples[0];
    warmup = FFMIN(order, nb_samples - 1);
    for (i = 1; i <= warmup; i++)
        residual[i] = sign_extend(samples[i] - samples[i - 1], bps);

    if (nb_samples <= order + 1)
        return;

    memcpy(coefs, lpc_coefs, order * sizeof(int32_t));

    for (i = order + 1; i < nb_samples; i++) {
        int sum = 1 << (lpc_quant - 1);
        int res_val, j;

        for (j = 0; j < order; j++)
            sum += (samples[order - j] - samples[0]) * coefs[j];

        sum >>= lpc_quant;
        sum += samples[0];
        residual[i] = sign_extend(samples[order + 1] - sum, bps);
        res_val = residual[i];

        if (res_val) {
            int index = order - 1;
            int neg = (res_val < 0);

            while (index >= 0 && (neg ? (res_val < 0) : (res_val > 0))) {
                int val  = samples[0] - samples[order - index];
                int sign = (val ? FFSIGN(val) : 0);

                if (neg)
                    sign *= -1;

                coefs[index] -= sign;
                val *= sign;
                res_val -= (val >> lpc_quant) * (order - index);
                index--;
            }
        }
        samples++;
    }
}

#define DEFINE_ALAC_ENC_LPC_C(order)                                          \
static void alac_enc_lpc_prediction_##order##_c(const int32_t *samples,       \
                                                int32_t *residual,            \
                                                int nb_samples, int bps,      \
                                                const int32_t *lpc_coefs,     \
                                                int lpc_quant)                \
{                                                                             \
    alac_enc_lpc_prediction_c(samples, residual, nb_samples, bps,             \
                              lpc_coefs, lpc_quant, order);                   \
}

DEFINE_ALAC_ENC_LPC_C(4)
DEFINE_ALAC_ENC_LPC_C(5)
DEFINE_ALAC_ENC_LPC_C(6)
DEFINE_ALAC_ENC_LPC_C(7)
DEFINE_ALAC_ENC_LPC_C(8)

static void alac_enc_estimate_stereo_sums_c(const int32_t *left_ch,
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

static void alac_enc_stereo_decorrelate_c(int32_t *left, int32_t *right,
                                          int n, int mode)
{
    int i;
    int32_t tmp;

    switch (mode) {
    case ALAC_ENC_CHMODE_LEFT_SIDE:
        for (i = 0; i < n; i++)
            right[i] = left[i] - right[i];
        break;
    case ALAC_ENC_CHMODE_RIGHT_SIDE:
        for (i = 0; i < n; i++) {
            tmp = right[i];
            right[i] = left[i] - right[i];
            left[i]  = tmp + (right[i] >> 31);
        }
        break;
    case ALAC_ENC_CHMODE_MID_SIDE:
        for (i = 0; i < n; i++) {
            tmp = left[i];
            left[i]  = (tmp + right[i]) >> 1;
            right[i] =  tmp - right[i];
        }
        break;
    default:
        break;
    }
}

static void alac_enc_extract_s32_extra_bits_c(int32_t *smp, int32_t *extra,
                                              const int32_t *src, int n)
{
    for (int i = 0; i < n; i++) {
        int32_t v = src[i] >> 8;
        extra[i] = v & 0xFF;
        smp[i]   = v >> 8;
    }
}

av_cold void ff_alacencdsp_init(ALACEncDSPContext *c)
{
    c->lpc_prediction[0]      = alac_enc_lpc_prediction_4_c;
    c->lpc_prediction[1]      = alac_enc_lpc_prediction_5_c;
    c->lpc_prediction[2]      = alac_enc_lpc_prediction_6_c;
    c->lpc_prediction[3]      = alac_enc_lpc_prediction_7_c;
    c->lpc_prediction[4]      = alac_enc_lpc_prediction_8_c;
    c->estimate_stereo_sums   = alac_enc_estimate_stereo_sums_c;
    c->stereo_decorrelate     = alac_enc_stereo_decorrelate_c;
    c->extract_s32_extra_bits = alac_enc_extract_s32_extra_bits_c;

#if ARCH_X86 && HAVE_X86ASM
    ff_alacencdsp_init_x86(c);
#elif ARCH_AARCH64
    ff_alacencdsp_init_aarch64(c);
#endif
}
