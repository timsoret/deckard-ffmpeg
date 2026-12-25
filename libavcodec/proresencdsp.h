/*
 * Apple ProRes encoder DSP functions
 *
 * Copyright (c) 2026 Deckard Player contributors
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

#ifndef AVCODEC_PRORESENCDSP_H
#define AVCODEC_PRORESENCDSP_H

#include <stddef.h>
#include <stdint.h>

#include "libavutil/attributes_internal.h"
#include "libavutil/common.h"
#include "libavutil/mem_internal.h"
#include "put_bits.h"

#define PRORES_VLC_LUT_SIZE 128

/* Fixed struct offsets relied upon by x86-64 AVX2 and AArch64 NEON asm:
 *   offset   0: qmat[64]       (uint16_t)
 *   offset 128: qmul[64]       (uint16_t)
 *   offset 256: qshift[64]     (uint32_t)
 *   offset 512: neg_qshift[64] (int16_t)
 */
typedef struct ProresQuantParam {
    DECLARE_ALIGNED(32, uint16_t, qmat)[64];
    DECLARE_ALIGNED(32, uint16_t, qmul)[64];
    DECLARE_ALIGNED(32, uint32_t, qshift)[64];
    DECLARE_ALIGNED(32, int16_t,  neg_qshift)[64];
} ProresQuantParam;

typedef struct ProresVlcEntry {
    uint16_t code;
    uint8_t  len;
    uint8_t  pad;
} ProresVlcEntry;

typedef struct ProresEncDSPContext {
    void (*fdct_get2)(const uint16_t *src0, const uint16_t *src1,
                      ptrdiff_t linesize, int16_t *blk0, int16_t *blk1);

    void (*transpose_scan_blocks)(int16_t *dst, const int16_t *src,
                                  const uint8_t *inv_scan,
                                  int blocks_per_slice);

    int (*quant_est_acs)(const int16_t *scan_blocks,
                         uint16_t *abs_levels,
                         uint32_t *nz_masks,
                         uint64_t *nz_rows_mask,
                         const ProresQuantParam *qp,
                         int blocks_per_slice);

    uint64_t (*quant_enc_acs)(const int16_t *scan_blocks,
                              int16_t *q_levels,
                              uint32_t *nz_masks,
                              const ProresQuantParam *qp,
                              int blocks_per_slice);

    void (*get_alpha_data_8)(uint16_t *dst, const uint16_t *src, int w);
    void (*get_alpha_data_16)(uint16_t *dst, const uint16_t *src, int w);
    void (*get_alpha_data_aw)(uint16_t *dst, const uint16_t *src, int w);

    int (*alpha_scan_run)(const uint16_t *blocks, int idx, int num_coeffs,
                          uint16_t prev);
} ProresEncDSPContext;

FF_VISIBILITY_PUSH_HIDDEN

extern const uint8_t  ff_prores_progressive_inv_scan[64];
extern const uint8_t  ff_prores_interlaced_inv_scan[64];
extern const uint8_t  ff_prores_run_to_cb_id[16];
extern const uint8_t  ff_prores_level_to_cb_id[10];
extern const uint8_t  ff_prores_ac_cb_from_id[7];
extern const int8_t   ff_prores_ac_cb_sub[7];
extern const int8_t   ff_prores_ac_cb_len_bias[7];
extern uint8_t        ff_prores_vlc_len_lut[7][PRORES_VLC_LUT_SIZE];
extern ProresVlcEntry ff_prores_vlc_lut[7][PRORES_VLC_LUT_SIZE];

void ff_proresencdsp_init(ProresEncDSPContext *dsp);
void ff_proresencdsp_init_x86(ProresEncDSPContext *dsp);
void ff_proresencdsp_init_aarch64(ProresEncDSPContext *dsp);

void ff_prores_init_quant_param(ProresQuantParam *qp, const uint8_t *base_qmat,
                                int scale, const uint8_t *scan);

void ff_prores_encode_dcs_scan(PutBitContext *pb, const int16_t *dc_row,
                               int blocks_per_slice, const ProresQuantParam *qp);

void ff_prores_encode_acs_scan(const ProresEncDSPContext *dsp, PutBitContext *pb,
                               const int16_t *scan_blocks, int blocks_per_slice,
                               const ProresQuantParam *qp, int16_t *q_levels);

static av_always_inline int ff_prores_div_rem(int v, int scale, uint16_t mul,
                                              uint32_t shift, int *rem)
{
    int s = v >> 31;
    unsigned a = (unsigned)((v ^ s) - s);
    unsigned q = (a <= 32768U) ? ((a * mul) >> (16 + shift)) : (a / (unsigned)scale);
    if (rem)
        *rem = (int)(a - q * (unsigned)scale);
    return ((int)q ^ s) - s;
}

static av_always_inline int ff_prores_estimate_vlc_id(int cb_id, int val)
{
    if ((unsigned)val < PRORES_VLC_LUT_SIZE)
        return ff_prores_vlc_len_lut[cb_id][val];
    else {
        int v = val - ff_prores_ac_cb_sub[cb_id];
        return (av_log2(v) << 1) + ff_prores_ac_cb_len_bias[cb_id];
    }
}

static av_always_inline void ff_prores_get_vlc_id(int cb_id, int val,
                                                  uint32_t *code, int *len)
{
    if ((unsigned)val < PRORES_VLC_LUT_SIZE) {
        ProresVlcEntry e = ff_prores_vlc_lut[cb_id][val];
        *code = e.code;
        *len  = e.len;
    } else {
        int v = val - ff_prores_ac_cb_sub[cb_id];
        *code = (uint32_t)v;
        *len  = (av_log2(v) << 1) + ff_prores_ac_cb_len_bias[cb_id];
    }
}

static av_always_inline int ff_prores_estimate_vlc_cb(unsigned codebook, int val)
{
    unsigned switch_bits = (codebook & 3) + 1;
    unsigned rice_order  = codebook >> 5;
    unsigned exp_order   = (codebook >> 2) & 7;
    unsigned switch_val  = switch_bits << rice_order;

    if ((unsigned)val >= switch_val) {
        val -= switch_val - (1U << exp_order);
        return (av_log2(val) << 1) - (int)exp_order + (int)switch_bits + 1;
    } else {
        return (val >> rice_order) + (int)rice_order + 1;
    }
}

static av_always_inline void ff_prores_encode_vlc_cb(PutBitContext *pb,
                                                     unsigned codebook, int val)
{
    unsigned switch_bits = (codebook & 3) + 1;
    unsigned rice_order  = codebook >> 5;
    unsigned exp_order   = (codebook >> 2) & 7;
    unsigned switch_val  = switch_bits << rice_order;

    if ((unsigned)val >= switch_val) {
        int v = val - (int)(switch_val - (1U << exp_order));
        int exponent = av_log2(v);
        put_bits63(pb, (exponent << 1) - (int)exp_order + (int)switch_bits + 1,
                   (uint64_t)(unsigned)v);
    } else {
        int exponent = val >> rice_order;
        uint64_t code = (UINT64_C(1) << rice_order) |
                        ((uint64_t)val & ((UINT64_C(1) << rice_order) - 1));
        put_bits63(pb, exponent + 1 + (int)rice_order, code);
    }
}

FF_VISIBILITY_POP_HIDDEN

#endif /* AVCODEC_PRORESENCDSP_H */
