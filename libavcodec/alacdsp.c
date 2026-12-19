/*
 * ALAC (Apple Lossless Audio Codec) decoder
 * Copyright (c) 2005 David Hammerton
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
#include "libavutil/common.h"
#include "mathops.h"
#include "alacdsp.h"
#include "config.h"

static inline int alac_sign_only(int v)
{
    return FFDIFFSIGN(v, 0);
}

static av_always_inline void alac_lpc_pred_order_c(int32_t *error_buffer,
                                                   uint32_t *buffer_out,
                                                   int nb_samples, int bps,
                                                   int16_t *lpc_coefs,
                                                   int lpc_order, int lpc_quant)
{
    int i;
    uint32_t *pred = buffer_out;

    *buffer_out = *error_buffer;
    if (nb_samples <= 1)
        return;

    for (i = 1; i <= lpc_order && i < nb_samples; i++)
        buffer_out[i] = sign_extend(buffer_out[i - 1] + error_buffer[i], bps);

    for (; i < nb_samples; i++) {
        int j;
        int val = 0;
        unsigned error_val = error_buffer[i];
        int error_sign;
        int d = *pred++;

        for (j = 0; j < lpc_order; j++)
            val += (pred[j] - d) * lpc_coefs[j];
        val = (val + (1LL << (lpc_quant - 1))) >> lpc_quant;
        val += d + error_val;
        buffer_out[i] = sign_extend(val, bps);

        error_sign = alac_sign_only(error_val);
        if (error_sign) {
            for (j = 0; j < lpc_order && (int)(error_val * error_sign) > 0; j++) {
                int sign;
                val  = d - pred[j];
                sign = alac_sign_only(val) * error_sign;
                lpc_coefs[j] -= sign;
                val *= (unsigned)sign;
                error_val -= (val >> lpc_quant) * (j + 1U);
            }
        }
    }
}

#define ALAC_LPC_PRED_C(ORDER)                                                 \
static void alac_lpc_prediction_##ORDER##_c(int32_t *error_buffer,             \
                                            uint32_t *buffer_out,              \
                                            int nb_samples, int bps,           \
                                            int16_t *lpc_coefs, int lpc_quant) \
{                                                                              \
    alac_lpc_pred_order_c(error_buffer, buffer_out, nb_samples, bps,           \
                          lpc_coefs, ORDER, lpc_quant);                        \
}

ALAC_LPC_PRED_C(4)
ALAC_LPC_PRED_C(5)
ALAC_LPC_PRED_C(6)
ALAC_LPC_PRED_C(7)
ALAC_LPC_PRED_C(8)

static void decorrelate_stereo(int32_t *buffer[2], int nb_samples,
                               int decorr_shift, int decorr_left_weight)
{
    int i;

    for (i = 0; i < nb_samples; i++) {
        uint32_t a, b;

        a = buffer[0][i];
        b = buffer[1][i];

        a -= (int)(b * decorr_left_weight) >> decorr_shift;
        b += a;

        buffer[0][i] = b;
        buffer[1][i] = a;
    }
}

static void append_extra_bits(int32_t *buffer[2], int32_t *extra_bits_buffer[2],
                              int extra_bits, int channels, int nb_samples)
{
    int i, ch;

    for (ch = 0; ch < channels; ch++)
        for (i = 0; i < nb_samples; i++)
            buffer[ch][i] = ((unsigned)buffer[ch][i] << extra_bits) | extra_bits_buffer[ch][i];
}

av_cold void ff_alacdsp_init(ALACDSPContext *c)
{
    c->decorrelate_stereo   = decorrelate_stereo;
    c->append_extra_bits[0] =
    c->append_extra_bits[1] = append_extra_bits;
    c->lpc_prediction[0]    = alac_lpc_prediction_4_c;
    c->lpc_prediction[1]    = alac_lpc_prediction_5_c;
    c->lpc_prediction[2]    = alac_lpc_prediction_6_c;
    c->lpc_prediction[3]    = alac_lpc_prediction_7_c;
    c->lpc_prediction[4]    = alac_lpc_prediction_8_c;

#if ARCH_AARCH64
    ff_alacdsp_init_aarch64(c);
#elif ARCH_RISCV
    ff_alacdsp_init_riscv(c);
#elif ARCH_X86 && HAVE_X86ASM
    ff_alacdsp_init_x86(c);
#endif
}
