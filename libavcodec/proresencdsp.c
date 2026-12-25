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

#include <stddef.h>
#include <string.h>

#include "config.h"
#include "libavutil/attributes.h"
#include "libavutil/common.h"
#include "libavutil/intmath.h"
#include "libavutil/thread.h"
#include "fdctdsp.h"
#include "proresdata.h"
#include "proresencdsp.h"

_Static_assert(offsetof(ProresQuantParam, qmat)       == 0,   "qmat offset");
_Static_assert(offsetof(ProresQuantParam, qmul)       == 128, "qmul offset");
_Static_assert(offsetof(ProresQuantParam, qshift)     == 256, "qshift offset");
_Static_assert(offsetof(ProresQuantParam, neg_qshift) == 512, "neg_qshift offset");

const uint8_t ff_prores_progressive_inv_scan[64] = {
     0,  1,  4,  5, 16, 17, 21, 22,
     2,  3,  6,  7, 18, 20, 23, 28,
     8,  9, 12, 13, 19, 24, 27, 29,
    10, 11, 14, 15, 25, 26, 30, 31,
    32, 33, 37, 38, 45, 46, 53, 54,
    34, 36, 39, 44, 47, 52, 55, 60,
    35, 40, 43, 48, 51, 56, 59, 61,
    41, 42, 49, 50, 57, 58, 62, 63,
};

const uint8_t ff_prores_interlaced_inv_scan[64] = {
     0,  2,  8, 10, 32, 34, 35, 41,
     1,  3,  9, 11, 33, 36, 40, 42,
     4,  6, 12, 14, 37, 39, 43, 49,
     5,  7, 13, 15, 38, 44, 48, 50,
    16, 18, 19, 25, 45, 47, 51, 57,
    17, 20, 24, 26, 46, 52, 56, 58,
    21, 23, 27, 30, 53, 55, 59, 62,
    22, 28, 29, 31, 54, 60, 61, 63,
};

const uint8_t ff_prores_run_to_cb_id[16] = {
    2, 2, 1, 1, 0, 5, 5, 5, 5, 4, 4, 4, 4, 4, 4, 6
};

const uint8_t ff_prores_level_to_cb_id[10] = {
    0, 3, 1, 2, 0, 4, 4, 4, 4, 6
};

const uint8_t ff_prores_ac_cb_from_id[7] = {
    0x04, 0x05, 0x06, 0x0A, 0x28, 0x29, 0x4C
};

const int8_t ff_prores_ac_cb_sub[7] = {
    -1, 0, 1, -1, -2, 0, -4
};

const int8_t ff_prores_ac_cb_len_bias[7] = {
    1, 2, 3, 2, 0, 1, -1
};

uint8_t        ff_prores_vlc_len_lut[7][PRORES_VLC_LUT_SIZE];
ProresVlcEntry ff_prores_vlc_lut[7][PRORES_VLC_LUT_SIZE];

static av_cold void prores_vlc_lut_init_once(void)
{
    for (int id = 0; id < 7; id++) {
        unsigned cb          = ff_prores_ac_cb_from_id[id];
        unsigned switch_bits = (cb & 3) + 1;
        unsigned rice_order  = cb >> 5;
        unsigned exp_order   = (cb >> 2) & 7;
        unsigned switch_val  = switch_bits << rice_order;

        for (int val = 0; val < PRORES_VLC_LUT_SIZE; val++) {
            uint32_t code;
            int len;
            if ((unsigned)val >= switch_val) {
                int v = val - (int)(switch_val - (1U << exp_order));
                int exponent = av_log2(v);
                len  = (exponent << 1) - (int)exp_order + (int)switch_bits + 1;
                code = (uint32_t)v;
            } else {
                int exponent = val >> rice_order;
                len  = exponent + 1 + (int)rice_order;
                code = (1U << rice_order) | (val & ((1U << rice_order) - 1));
            }
            ff_prores_vlc_len_lut[id][val] = (uint8_t)len;
            ff_prores_vlc_lut[id][val].code = (uint16_t)code;
            ff_prores_vlc_lut[id][val].len  = (uint8_t)len;
            ff_prores_vlc_lut[id][val].pad  = 0;
        }
    }
}

void ff_prores_init_quant_param(ProresQuantParam *qp, const uint8_t *base_qmat,
                                int scale, const uint8_t *scan)
{
    for (int i = 0; i < 64; i++) {
        uint32_t d = (uint32_t)base_qmat[scan[i]] * (uint32_t)scale;
        uint32_t sh = (uint32_t)av_log2(d);
        uint16_t mul;
        uint32_t shift;

        if (d == (1U << sh)) {
            mul   = 0x8000;
            shift = sh - 1;
        } else {
            mul   = (uint16_t)(((UINT64_C(1) << (16 + sh)) + d - 1) / d);
            shift = sh;
        }

        qp->qmat[i]       = (uint16_t)d;
        qp->qmul[i]       = mul;
        qp->qshift[i]     = shift;
        qp->neg_qshift[i] = (int16_t)(-(int)shift);
    }
}

#define PRORES_GET_SIGN(x)  ((x) >> 31)
#define PRORES_MAKE_CODE(x) (((x) * 2) ^ PRORES_GET_SIGN(x))

void ff_prores_encode_dcs_scan(PutBitContext *pb, const int16_t *dc_row,
                               int blocks_per_slice, const ProresQuantParam *qp)
{
    const int scale = qp->qmat[0];
    const uint16_t mul = qp->qmul[0];
    const uint32_t shift = qp->qshift[0];
    int codebook = 5, code, dc, prev_dc, delta, sign, new_sign;

    prev_dc = ff_prores_div_rem(dc_row[0] - 0x4000, scale, mul, shift, NULL);
    ff_prores_encode_vlc_cb(pb, FIRST_DC_CB, PRORES_MAKE_CODE(prev_dc));
    sign = 0;

    for (int i = 1; i < blocks_per_slice; i++) {
        dc       = ff_prores_div_rem(dc_row[i] - 0x4000, scale, mul, shift, NULL);
        delta    = dc - prev_dc;
        new_sign = PRORES_GET_SIGN(delta);
        delta    = (delta ^ sign) - sign;
        code     = PRORES_MAKE_CODE(delta);
        ff_prores_encode_vlc_cb(pb, ff_prores_dc_codebook[codebook], code);
        codebook = FFMIN(code, 6);
        sign     = new_sign;
        prev_dc  = dc;
    }
}

void ff_prores_encode_acs_scan(const ProresEncDSPContext *dsp, PutBitContext *pb,
                               const int16_t *scan_blocks, int blocks_per_slice,
                               const ProresQuantParam *qp, int16_t *q_levels)
{
    uint32_t nz_masks[64];
    uint64_t row_mask;
    int prev_run = 4, prev_level = 2;
    int next_pos = 0;

    row_mask = dsp->quant_enc_acs(scan_blocks + blocks_per_slice, q_levels,
                                  nz_masks, qp, blocks_per_slice);

#if BUF_BITS == 64
    uint64_t bit_buf  = pb->bit_buf;
    int      bit_left = pb->bit_left;
    uint8_t *buf_ptr  = pb->buf_ptr;
    uint8_t *buf_end  = pb->buf_end;
#endif

    while (row_mask) {
        int r = ff_ctzll(row_mask);
        uint32_t m = nz_masks[r];
        int row_base = r * blocks_per_slice;
        const int16_t *row_q = q_levels + row_base;
        row_mask &= row_mask - 1;

        do {
            int b = ff_ctz(m);
            int pos = row_base + b;
            int run = pos - next_pos;
            int level = row_q[b];
            int sign_mask = level >> 31;
            int abs_level = (level ^ sign_mask) - sign_mask;
            uint32_t r_code, l_code;
            int r_len, l_len, total_len;
            uint64_t combined;

            m &= m - 1;
            next_pos = pos + 1;

            ff_prores_get_vlc_id(ff_prores_run_to_cb_id[prev_run], run,
                                 &r_code, &r_len);
            ff_prores_get_vlc_id(ff_prores_level_to_cb_id[prev_level], abs_level - 1,
                                 &l_code, &l_len);

            total_len = r_len + l_len + 1;
            combined  = ((((uint64_t)r_code << l_len) | l_code) << 1) |
                        ((uint32_t)sign_mask & 1U);

#if BUF_BITS == 64
            if (total_len < bit_left) {
                bit_buf   = (bit_buf << total_len) | combined;
                bit_left -= total_len;
            } else {
                bit_buf <<= bit_left;
                bit_buf  |= combined >> (total_len - bit_left);
                if (buf_end - buf_ptr >= 8) {
                    AV_WB64(buf_ptr, bit_buf);
                    buf_ptr += 8;
                } else {
                    av_log(NULL, AV_LOG_ERROR, "Internal error, put_bits buffer too small\n");
                    av_assert2(0);
                }
                bit_left += 64 - total_len;
                bit_buf   = combined;
            }
#else
            put_bits63(pb, total_len, combined);
#endif
            prev_run   = FFMIN(run, 15);
            prev_level = FFMIN(abs_level, 9);
        } while (m);
    }

#if BUF_BITS == 64
    pb->bit_buf  = bit_buf;
    pb->bit_left = bit_left;
    pb->buf_ptr  = buf_ptr;
#endif
}

static void prores_fdct_get2_c(const uint16_t *src0, const uint16_t *src1,
                               ptrdiff_t linesize, int16_t *blk0, int16_t *blk1)
{
    const uint8_t *s0 = (const uint8_t *)src0;
    const uint8_t *s1 = (const uint8_t *)src1;
    for (int y = 0; y < 8; y++) {
        memcpy(blk0 + y * 8, s0, 16);
        memcpy(blk1 + y * 8, s1, 16);
        s0 += linesize;
        s1 += linesize;
    }
    ff_jpeg_fdct_islow_10(blk0);
    ff_jpeg_fdct_islow_10(blk1);
}

static void prores_transpose_scan_blocks_c(int16_t *dst, const int16_t *src,
                                           const uint8_t *inv_scan,
                                           int blocks_per_slice)
{
    for (int b = 0; b < blocks_per_slice; b++) {
        const int16_t *blk = src + b * 64;
        for (int k = 0; k < 64; k++)
            dst[inv_scan[k] * blocks_per_slice + b] = blk[k];
    }
}

static int prores_quant_est_acs_c(const int16_t *scan_blocks,
                                  uint16_t *abs_levels,
                                  uint32_t *nz_masks,
                                  uint64_t *nz_rows_mask,
                                  const ProresQuantParam *qp,
                                  int blocks_per_slice)
{
    int err_sum = 0;
    uint64_t row_mask = 0;

    for (int i = 1; i < 64; i++) {
        const uint32_t d = qp->qmat[i];
        const uint32_t mul = qp->qmul[i];
        const uint32_t shift = 16 + qp->qshift[i];
        uint32_t nz = 0;

        for (int b = 0; b < blocks_per_slice; b++) {
            int c = scan_blocks[b];
            uint32_t a = (uint32_t)(c < 0 ? -c : c);
            uint32_t q = (a * mul) >> shift;
            abs_levels[b] = (uint16_t)q;
            err_sum += (int)(a - q * d);
            if (q)
                nz |= 1U << b;
        }
        nz_masks[i - 1] = nz;
        if (nz)
            row_mask |= UINT64_C(1) << (i - 1);
        scan_blocks += blocks_per_slice;
        abs_levels  += blocks_per_slice;
    }
    *nz_rows_mask = row_mask;
    return err_sum;
}

static uint64_t prores_quant_enc_acs_c(const int16_t *scan_blocks,
                                       int16_t *q_levels,
                                       uint32_t *nz_masks,
                                       const ProresQuantParam *qp,
                                       int blocks_per_slice)
{
    uint64_t row_mask = 0;

    for (int i = 1; i < 64; i++) {
        const uint32_t mul = qp->qmul[i];
        const uint32_t shift = 16 + qp->qshift[i];
        uint32_t nz = 0;

        for (int b = 0; b < blocks_per_slice; b++) {
            int c = scan_blocks[b];
            int s = c >> 31;
            uint32_t a = (uint32_t)((c ^ s) - s);
            int q = (int)((a * mul) >> shift);
            q_levels[b] = (int16_t)((q ^ s) - s);
            if (q)
                nz |= 1U << b;
        }
        nz_masks[i - 1] = nz;
        if (nz)
            row_mask |= UINT64_C(1) << (i - 1);
        scan_blocks += blocks_per_slice;
        q_levels    += blocks_per_slice;
    }
    return row_mask;
}

static void prores_get_alpha_data_8_c(uint16_t *dst, const uint16_t *src, int w)
{
    for (int i = 0; i < w; i++)
        dst[i] = src[i] >> 2;
}

static void prores_get_alpha_data_16_c(uint16_t *dst, const uint16_t *src, int w)
{
    for (int i = 0; i < w; i++)
        dst[i] = (uint16_t)((src[i] << 6) | (src[i] >> 4));
}

static void prores_get_alpha_data_aw_c(uint16_t *dst, const uint16_t *src, int w)
{
    for (int i = 0; i < w; i++)
        dst[i] = (uint16_t)(src[i] << 6);
}

static int prores_alpha_scan_run_c(const uint16_t *blocks, int idx,
                                   int num_coeffs, uint16_t prev)
{
    while (idx < num_coeffs && blocks[idx] == prev)
        idx++;
    return idx;
}

av_cold void ff_proresencdsp_init(ProresEncDSPContext *dsp)
{
    static AVOnce init_static_once = AV_ONCE_INIT;
    ff_thread_once(&init_static_once, prores_vlc_lut_init_once);

    dsp->fdct_get2             = prores_fdct_get2_c;
    dsp->transpose_scan_blocks = prores_transpose_scan_blocks_c;
    dsp->quant_est_acs         = prores_quant_est_acs_c;
    dsp->quant_enc_acs         = prores_quant_enc_acs_c;
    dsp->get_alpha_data_8      = prores_get_alpha_data_8_c;
    dsp->get_alpha_data_16     = prores_get_alpha_data_16_c;
    dsp->get_alpha_data_aw     = prores_get_alpha_data_aw_c;
    dsp->alpha_scan_run        = prores_alpha_scan_run_c;

#if ARCH_X86
    ff_proresencdsp_init_x86(dsp);
#elif ARCH_AARCH64
    ff_proresencdsp_init_aarch64(dsp);
#endif
}
