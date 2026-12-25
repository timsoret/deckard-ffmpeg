/*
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

#include <stddef.h>
#include <stdint.h>

#include "libavutil/arm/cpu.h"
#include "libavutil/attributes.h"
#include "libavcodec/ac3dsp.h"
#include "config.h"

void ff_ac3_exponent_min_neon(uint8_t *exp, int num_reuse_blocks, int nb_coefs);
void ff_ac3_exponent_min_deckard_neon(uint8_t *exp, int num_reuse_blocks, int nb_coefs);
void ff_ac3_extract_exponents_neon(uint8_t *exp, const int32_t *coef, int nb_coefs);
void ff_ac3_extract_exponents_deckard_neon(uint8_t *exp, const int32_t *coef, int nb_coefs);
void ff_float_to_fixed24_neon(int32_t *dst, const float *src, size_t len);
void ff_ac3_sum_square_butterfly_int32_neon(int64_t sum[4],
                                            const int32_t *coef0,
                                            const int32_t *coef1,
                                            int len);
void ff_ac3_sum_square_butterfly_int32_deckard_neon(int64_t sum[4],
                                                    const int32_t *coef0,
                                                    const int32_t *coef1,
                                                    int len);
void ff_ac3_sum_square_butterfly_float_neon(float sum[4],
                                            const float *coef0,
                                            const float *coef1,
                                            int len);
void ff_ac3_sum_square_butterfly_float_deckard_neon(float sum[4],
                                                    const float *coef0,
                                                    const float *coef1,
                                                    int len);
void ff_ac3_bit_alloc_calc_bap_neon(int16_t *mask, int16_t *psd,
                                    int start, int end,
                                    int snr_offset, int floor,
                                    const uint8_t *bap_tab, uint8_t *bap);
int ff_ac3_compute_mantissa_size_deckard_neon(const uint16_t mant_cnt[6][16]);
int ff_ac3_decode_mantissas_float_aarch64(float *coeffs, const uint8_t *baps,
                                          const int8_t *exps, int start_freq,
                                          int end_freq, AC3MantDecodeState *st);

av_cold void ff_ac3dsp_init_aarch64(AC3DSPContext *c)
{
    int cpu_flags = av_get_cpu_flags();

    _Static_assert(offsetof(AC3MantDecodeState, tabs)       ==  0, "tabs offset");
    _Static_assert(offsetof(AC3MantDecodeState, buf)        ==  8, "buf offset");
    _Static_assert(offsetof(AC3MantDecodeState, dith_state) == 16, "dith_state offset");
    _Static_assert(offsetof(AC3MantDecodeState, dith_index) == 24, "dith_index offset");
    _Static_assert(offsetof(AC3MantDecodeState, b1_mant)    == 32, "b1_mant offset");
    _Static_assert(offsetof(AC3MantDecodeState, b2_mant)    == 40, "b2_mant offset");
    _Static_assert(offsetof(AC3MantDecodeState, b4_mant)    == 48, "b4_mant offset");
    _Static_assert(offsetof(AC3MantDecodeState, b1)         == 52, "b1 offset");
    _Static_assert(offsetof(AC3MantDecodeState, b2)         == 56, "b2 offset");
    _Static_assert(offsetof(AC3MantDecodeState, b4)         == 60, "b4 offset");
    _Static_assert(offsetof(AC3MantDecodeState, bitpos)     == 64, "bitpos offset");
    _Static_assert(offsetof(AC3MantDecodeState, safe_limit) == 68, "safe_limit offset");
    _Static_assert(offsetof(AC3MantDecodeState, dither)     == 72, "dither offset");
    _Static_assert(offsetof(AC3MantFloatTables, scale_factors) ==    0, "scale_factors offset");
    _Static_assert(offsetof(AC3MantFloatTables, bap1)          ==  128, "bap1 offset");
    _Static_assert(offsetof(AC3MantFloatTables, bap2)          ==  640, "bap2 offset");
    _Static_assert(offsetof(AC3MantFloatTables, bap3)          == 2688, "bap3 offset");
    _Static_assert(offsetof(AC3MantFloatTables, bap4)          == 2720, "bap4 offset");
    _Static_assert(offsetof(AC3MantFloatTables, bap5)          == 3744, "bap5 offset");
    _Static_assert(offsetof(AC3MantFloatTables, qbits)         == 3808, "qbits offset");
    _Static_assert(offsetof(AC3MantFloatTables, qmask)         == 3824, "qmask offset");

    if (!have_neon(cpu_flags)) return;

    c->ac3_exponent_min           = ff_ac3_exponent_min_deckard_neon;
    c->extract_exponents          = ff_ac3_extract_exponents_deckard_neon;
    c->float_to_fixed24           = ff_float_to_fixed24_neon;
    c->sum_square_butterfly_int32 = ff_ac3_sum_square_butterfly_int32_deckard_neon;
    c->sum_square_butterfly_float = ff_ac3_sum_square_butterfly_float_deckard_neon;
    c->bit_alloc_calc_bap         = ff_ac3_bit_alloc_calc_bap_neon;
    c->compute_mantissa_size      = ff_ac3_compute_mantissa_size_deckard_neon;
    c->decode_mantissas_float     = ff_ac3_decode_mantissas_float_aarch64;
}
