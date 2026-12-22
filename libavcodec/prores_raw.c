/*
 * ProRes RAW decoder
 * Copyright (c) 2023-2025 Paul B Mahol
 * Copyright (c) 2025 Lynne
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

#include "libavutil/avassert.h"
#include "libavutil/intfloat.h"
#include "libavutil/intreadwrite.h"
#include "libavutil/mem_internal.h"
#include "libavutil/mem.h"
#include "libavutil/raw_color_params.h"
#include "libavutil/rational.h"
#include "libavutil/thread.h"

#include "config_components.h"
#include "avcodec.h"
#include "bytestream.h"
#include "codec_internal.h"
#include "decode.h"
#include "proresdata.h"
#include "thread.h"
#include "hwconfig.h"
#include "hwaccel_internal.h"

#include "prores_raw.h"

#if ARCH_X86_64
_Static_assert(offsetof(ProresRawAcState, ptr)      == 0,   "ProresRawAcState.ptr");
_Static_assert(offsetof(ProresRawAcState, safe_end) == 8,   "ProresRawAcState.safe_end");
_Static_assert(offsetof(ProresRawAcState, bb)       == 16,  "ProresRawAcState.bb");
_Static_assert(offsetof(ProresRawAcState, acln_lut) == 40,  "ProresRawAcState.acln_lut");
_Static_assert(offsetof(ProresRawAcState, v)        == 88,  "ProresRawAcState.v");
_Static_assert(offsetof(ProresRawAcState, ac_mask)  == 120, "ProresRawAcState.ac_mask");
#endif

static AVOnce prores_raw_lut_once = AV_ONCE_INIT;
static av_cold void prores_raw_init_luts(void);

static av_cold int decode_init(AVCodecContext *avctx)
{
    ProResRAWContext *s = avctx->priv_data;

    /* The codec outputs linear data, with the transfer function of the
     * camera and any adjustments built into an 8-point linearization curve */
    avctx->bits_per_raw_sample = 16;
    avctx->color_trc = AVCOL_TRC_LINEAR;
    avctx->color_primaries = AVCOL_PRI_UNSPECIFIED;
    avctx->colorspace = AVCOL_SPC_UNSPECIFIED;

    s->pix_fmt = AV_PIX_FMT_NONE;

    ff_blockdsp_init(&s->bdsp);
    ff_proresdsp_init(&s->prodsp, 12);
    ff_thread_once(&prores_raw_lut_once, prores_raw_init_luts);

    return 0;
}

#define TODCCODEBOOK(x) (((x) + 1) >> 1)

#define DC_CB_MAX 12
const uint8_t ff_prores_raw_dc_cb[DC_CB_MAX + 1] = {
    0x010, 0x021, 0x032, 0x033, 0x033, 0x033, 0x044, 0x044, 0x044, 0x044, 0x044, 0x044, 0x076,
};

#define AC_CB_MAX 94
const int16_t ff_prores_raw_ac_cb[AC_CB_MAX + 1] = {
    0x000, 0x211, 0x111, 0x111, 0x222, 0x222, 0x222, 0x122, 0x122, 0x122,
    0x233, 0x233, 0x233, 0x233, 0x233, 0x233, 0x233, 0x233, 0x133, 0x133,
    0x244, 0x244, 0x244, 0x244, 0x244, 0x244, 0x244, 0x244, 0x244, 0x244, 0x244,
    0x244, 0x244, 0x244, 0x244, 0x244, 0x244, 0x244, 0x244, 0x244, 0x244, 0x244,
    0x355, 0x355, 0x355, 0x355, 0x355, 0x355, 0x355, 0x355, 0x355, 0x355, 0x355, 0x355, 0x355,
    0x355, 0x355, 0x355, 0x355, 0x355, 0x355, 0x355, 0x355, 0x355, 0x355, 0x355, 0x355, 0x355,
    0x355, 0x355, 0x355, 0x355, 0x355, 0x355, 0x355, 0x355, 0x355, 0x355, 0x355, 0x355, 0x355,
    0x355, 0x355, 0x355, 0x355, 0x355, 0x355, 0x355, 0x355, 0x355, 0x355, 0x355, 0x355, 0x355, 0x166,
};

#define RN_CB_MAX 27
const int16_t ff_prores_raw_rn_cb[RN_CB_MAX + 1] = {
    0x200, 0x100, 0x000, 0x000, 0x211, 0x211, 0x111, 0x111, 0x011, 0x011, 0x021, 0x021, 0x222, 0x022,
    0x022, 0x022, 0x022, 0x022, 0x022, 0x022, 0x022, 0x022, 0x022, 0x022, 0x022, 0x032, 0x032, 0x044
};

#define LN_CB_MAX 14
const int16_t ff_prores_raw_ln_cb[LN_CB_MAX + 1] = {
    0x100, 0x111, 0x222, 0x222, 0x122, 0x122, 0x433, 0x433, 0x233, 0x233, 0x233, 0x233, 0x233, 0x233, 0x033,
};

/* Unique codebooks for compact L1d-resident Rice/Exp-Golomb LUTs */
#define PRRAW_DC_CBS 7
#define PRRAW_AC_CBS 11
#define PRRAW_RN_CBS 11
#define PRRAW_LN_CBS 8

static const uint16_t prraw_dc_cb_code[PRRAW_DC_CBS] = {
    0x010, 0x021, 0x032, 0x033, 0x044, 0x076, 0x064
};
static const uint8_t prraw_dc_to_idx[DC_CB_MAX + 1] = {
    0, 1, 2, 3, 3, 3, 4, 4, 4, 4, 4, 4, 5
};

static const uint16_t prraw_ac_cb_code[PRRAW_AC_CBS] = {
    0x000, 0x211, 0x111, 0x222, 0x122, 0x233, 0x133, 0x244, 0x355, 0x166, 0x031
};
static const uint8_t prraw_ac_to_idx[AC_CB_MAX + 1] = {
    0, 1, 2, 2, 3, 3, 3, 4, 4, 4,
    5, 5, 5, 5, 5, 5, 5, 5, 6, 6,
    7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7,
    7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7,
    8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8,
    8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8,
    8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8,
    8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 9
};

static const uint16_t prraw_rn_cb_code[PRRAW_RN_CBS] = {
    0x200, 0x100, 0x000, 0x211, 0x111, 0x011, 0x021, 0x222, 0x022, 0x032, 0x044
};
static const uint8_t prraw_rn_to_idx[RN_CB_MAX + 1] = {
    0, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 8,
    8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 9, 9, 10
};

static const uint16_t prraw_ln_cb_code[PRRAW_LN_CBS] = {
    0x100, 0x111, 0x222, 0x122, 0x433, 0x233, 0x033, 0x042
};
static const uint8_t prraw_ac_to_ln_idx[LN_CB_MAX + 1] = {
    0, 1, 2, 2, 3, 3, 4, 4, 5, 5, 5, 5, 5, 5, 6
};

/* Contiguous L1d-resident lookup tables (~14 KB active hot set):
 * - acln[cb][9b]: unified single-AC + fused AC+LN uint32_t entry:
 *                 bits1[3:0] | 0[5:4] | bits_ln[8:6] | (next_ac_cb<<9)[12:9] |
 *                 next_ln_cb[15:13] | (int8_t)slev[23:16] | (int8_t)ln[31:24]
 *                 (bits1 == 0 -> escape 0x80000000; ln >= 0 -> fused AC+LN; ln == -1 -> 1-sym AC)
 * - rn[cb][8b]:   bits[3:0] | next_rn_cb[7:4] | (rn + 1)[15:8]   (0 -> escape)
 * - ln[cb][9b]:   bits[3:0] | ln[15:4]                           (0 -> escape)
 * - dc[cb][8b]:   bits[3:0] | next_dc_cb[7:4] | code[15:8]       (0 -> escape)
 * - *_q_lut[cb][32]: bits[7:0] | (int8_t)bias[15:8], indexed by av_log2(hi32)
 */
static struct {
    uint32_t acln[PRRAW_AC_CBS][512];
    uint16_t rn[PRRAW_RN_CBS][256];
    uint16_t ln[PRRAW_LN_CBS][512];
} prraw_luts;
#define prraw_acln_lut prraw_luts.acln
#define prraw_rn_lut   prraw_luts.rn
#define prraw_ln_lut   prraw_luts.ln
static uint16_t prraw_dc_lut[PRRAW_DC_CBS][256];
static uint16_t prraw_ac_q_lut[PRRAW_AC_CBS][32];
static uint16_t prraw_rn_q_lut[PRRAW_RN_CBS][32];
static uint16_t prraw_ln_q_lut[PRRAW_LN_CBS][32];
static uint16_t prraw_dc_q_lut[PRRAW_DC_CBS][32];
static uint16_t prraw_scatter[5][1024];

static av_always_inline int prraw_decode_cw_slow(uint32_t b, uint16_t cb,
                                                 uint32_t *val_out, unsigned *bits_out)
{
    const unsigned switch_bits = cb >> 8;
    const unsigned rice_order  = cb & 0xf;
    const unsigned exp_order   = (cb >> 4) & 0xf;
    unsigned q, bits;

    if (!b)
        return -1;

    q = 31 - av_log2(b);
    if (q <= switch_bits) {
        bits = 1 + rice_order + q;
        *val_out  = (q << rice_order) +
                    (rice_order ? (((b << (q + 1)) >> 1) >> (31 - rice_order)) : 0);
        *bits_out = bits;
        return 0;
    }

    bits = exp_order + (q << 1) - switch_bits;
    if (bits > 32)
        return -1;
    *val_out  = (b >> (32 - bits)) +
                ((switch_bits + 1) << rice_order) -
                (1U << exp_order);
    *bits_out = bits;
    return 0;
}

static av_cold void prraw_fill_q_lut(uint16_t q_lut[32], uint16_t cb, int bias_add)
{
    const unsigned switch_bits = cb >> 8;
    const unsigned rice_order  = cb & 0xf;
    const unsigned exp_order   = (cb >> 4) & 0xf;

    for (unsigned idx = 0; idx < 32; idx++) {
        unsigned q = 31 - idx;
        unsigned bits;
        int bias;

        if (q <= switch_bits) {
            bits = 1 + rice_order + q;
            bias = ((int)q - 1) << rice_order;
        } else {
            bits = exp_order + (q << 1) - switch_bits;
            bias = (int)((switch_bits + 1) << rice_order) - (int)(1U << exp_order);
        }
        if (bits > 32) {
            q_lut[idx] = 0;
        } else {
            q_lut[idx] = (uint16_t)(bits | ((uint16_t)(uint8_t)(int8_t)(bias + bias_add) << 8));
        }
    }
}

static av_cold void prores_raw_init_luts(void)
{
    for (unsigned c = 0; c < PRRAW_AC_CBS; c++) {
        uint16_t cb = prraw_ac_cb_code[c];
        for (unsigned b = 0; b < 512; b++) {
            uint32_t val;
            unsigned bits;
            prraw_acln_lut[c][b] = 0x80000000U;
            if (!b)
                continue;
            if (prraw_decode_cw_slow((uint32_t)b << 23, cb, &val, &bits) < 0)
                continue;
            if (bits <= 8 && val + 1 <= 127) {
                unsigned lev     = val + 1;
                int sign_bit     = (b >> (8 - bits)) & 1;
                int8_t slev      = (int8_t)(sign_bit ? -(int)lev : (int)lev);
                unsigned next_cb = prraw_ac_to_idx[FFMIN(val, (uint32_t)AC_CB_MAX)];
                unsigned lncb_i  = prraw_ac_to_ln_idx[FFMIN(val, (uint32_t)LN_CB_MAX)];
                unsigned tot1    = bits + 1;
                unsigned rem     = 9 - tot1;

                /* Unified AC + fused AC+LN entry:
                 * bits1 in [3:0] (bits [5:4]=0 for zero-AND shlx), bits_ln in [8:6],
                 * next_ac_cb<<9 in [12:9], next_ln_cb in [15:13], slev in [23:16],
                 * ln_val in [31:24] (-1 = 0xFF if 1-sym only). */
                uint32_t entln = tot1 | (next_cb << 9) | (lncb_i << 13) |
                                 ((uint32_t)(uint8_t)slev << 16) | (0xFFU << 24);
                if (rem >= 1) {
                    uint32_t b2 = (uint32_t)b << (23 + tot1);
                    uint32_t ln_val;
                    unsigned bits_ln;
                    if (b2 && prraw_decode_cw_slow(b2, prraw_ln_cb_code[lncb_i], &ln_val, &bits_ln) == 0 &&
                        bits_ln <= rem && bits_ln <= 7 && ln_val <= 127) {
                        entln = tot1 | (bits_ln << 6) | (next_cb << 9) | (lncb_i << 13) |
                                ((uint32_t)(uint8_t)slev << 16) |
                                (ln_val << 24);
                    }
                }
                prraw_acln_lut[c][b] = entln;
            }
        }
        prraw_fill_q_lut(prraw_ac_q_lut[c], cb, 1);
    }

    for (unsigned c = 0; c < PRRAW_RN_CBS; c++) {
        uint16_t cb = prraw_rn_cb_code[c];
        for (unsigned b = 0; b < 256; b++) {
            uint32_t val;
            unsigned bits;
            prraw_rn_lut[c][b] = 0;
            if (!b)
                continue;
            if (prraw_decode_cw_slow((uint32_t)b << 24, cb, &val, &bits) < 0)
                continue;
            if (bits <= 8 && val + 1 <= 255) {
                unsigned next_cb = prraw_rn_to_idx[FFMIN(val, (uint32_t)RN_CB_MAX)];
                prraw_rn_lut[c][b] =
                    (uint16_t)(bits | (next_cb << 4) | ((val + 1) << 8));
            }
        }
        prraw_fill_q_lut(prraw_rn_q_lut[c], cb, 0);
    }

    for (unsigned c = 0; c < PRRAW_LN_CBS; c++) {
        uint16_t cb = prraw_ln_cb_code[c];
        for (unsigned b = 0; b < 512; b++) {
            uint32_t val;
            unsigned bits;
            prraw_ln_lut[c][b] = 0;
            if (!b)
                continue;
            if (prraw_decode_cw_slow((uint32_t)b << 23, cb, &val, &bits) < 0)
                continue;
            if (bits <= 9 && val <= 4095) {
                prraw_ln_lut[c][b] = (uint16_t)(bits | (val << 4));
            }
        }
        prraw_fill_q_lut(prraw_ln_q_lut[c], cb, 0);
    }

    for (unsigned c = 0; c < PRRAW_DC_CBS; c++) {
        uint16_t cb = prraw_dc_cb_code[c];
        for (unsigned b = 0; b < 256; b++) {
            uint32_t val;
            unsigned bits;
            prraw_dc_lut[c][b] = 0;
            if (!b)
                continue;
            if (prraw_decode_cw_slow((uint32_t)b << 24, cb, &val, &bits) < 0)
                continue;
            if (bits <= 8 && val <= 255) {
                unsigned next_cb = prraw_dc_to_idx[FFMIN(TODCCODEBOOK(val), (uint32_t)DC_CB_MAX)];
                prraw_dc_lut[c][b] =
                    (uint16_t)(bits | (next_cb << 4) | (val << 8));
            }
        }
        prraw_fill_q_lut(prraw_dc_q_lut[c], cb, 0);
    }

    for (unsigned e = 0; e <= 4; e++) {
        unsigned nb_blocks  = 1U << e;
        unsigned block_mask = nb_blocks - 1;
        unsigned nb_codes   = 64U << e;
        for (unsigned n = 0; n < nb_codes; n++) {
            prraw_scatter[e][n] =
                (uint16_t)(((n & block_mask) << 6) + ff_prores_interlaced_scan[n >> e]);
        }
    }
}

typedef struct PRRawBitReader {
    uint64_t bb;
    const uint8_t *ptr;
    const uint8_t *safe_end;
    int v;
    int left;
    int in_tail;
    uint8_t tail_buf[64];
} PRRawBitReader;

static av_always_inline void prraw_br_init(PRRawBitReader *br, const uint8_t *data, int size)
{
    br->left = size << 3;
    if (size >= 16) {
        br->bb       = AV_RB64(data);
        br->ptr      = data + 8;
        br->safe_end = data + size - 8;
        br->v        = 64;
        br->in_tail  = 0;
    } else {
        memset(br->tail_buf, 0, sizeof(br->tail_buf));
        if (size > 0)
            memcpy(br->tail_buf, data, size);
        br->bb       = AV_RB64(br->tail_buf);
        br->ptr      = br->tail_buf + 8;
        br->safe_end = br->tail_buf + 56;
        br->v        = 64;
        br->in_tail  = 1;
    }
}

static av_always_inline void prraw_br_enter_tail(PRRawBitReader *br, const uint8_t *data, int size)
{
    int consumed = (int)((br->ptr - data) * 8) - br->v;
    int byte_idx = consumed >> 3;
    int bit_off  = consumed & 7;
    int rem      = size - byte_idx;

    memset(br->tail_buf, 0, sizeof(br->tail_buf));
    if (rem > 0)
        memcpy(br->tail_buf, data + byte_idx, rem);
    br->bb       = AV_RB64(br->tail_buf) << bit_off;
    br->ptr      = br->tail_buf + 8;
    br->safe_end = br->tail_buf + 56;
    br->v        = 64 - bit_off;
    br->left     = (size << 3) - consumed;
    br->in_tail  = 1;
}

static av_always_inline void prraw_br_refill32(PRRawBitReader *br, const uint8_t *data, int size)
{
    if (br->v <= 32) {
        if (!br->in_tail && br->ptr >= br->safe_end) {
            prraw_br_enter_tail(br, data, size);
        } else {
            br->bb  |= (uint64_t)AV_RB32(br->ptr) << (32 - br->v);
            br->ptr += 4;
            br->v   += 32;
        }
    }
}

static av_always_inline int prraw_read_q_slow(PRRawBitReader *br, const uint8_t *data, int size,
                                              const uint16_t q_lut[32], uint32_t *val_out)
{
    uint32_t hi32;
    uint16_t qe;
    unsigned bits;
    int bias;

    if (br->in_tail && br->left <= 0)
        return -1;
    prraw_br_refill32(br, data, size);
    hi32 = (uint32_t)(br->bb >> 32);
    if (!hi32)
        return -1;

    qe   = q_lut[av_log2(hi32)];
    bits = qe & 0xFF;
    if (!bits)
        return -1;
    bias = (int8_t)(qe >> 8);
    *val_out = (uint32_t)(br->bb >> (64 - bits)) + bias;
    br->bb   <<= bits;
    br->v    -= bits;
    br->left -= bits;
    return 0;
}

static av_always_inline int prraw_read_ac_slow(PRRawBitReader *br, const uint8_t *data, int size,
                                               unsigned cb_idx, uint32_t *ac_out, int32_t *slev_out)
{
    uint32_t hi32, lev;
    uint16_t qe;
    unsigned bits;
    int bias, sign;
    uint64_t raw;

    if (br->in_tail && br->left <= 0)
        return -1;
    prraw_br_refill32(br, data, size);
    hi32 = (uint32_t)(br->bb >> 32);
    if (!hi32)
        return -1;

    qe   = prraw_ac_q_lut[cb_idx][av_log2(hi32)];
    bits = qe & 0xFF;
    if (!bits)
        return -1;
    bias = (int8_t)(qe >> 8); /* bias + 1 */
    raw  = br->bb >> (63 - bits);
    lev  = (uint32_t)(raw >> 1) + bias;
    sign = -(int)(raw & 1);
    *ac_out   = lev - 1;
    *slev_out = (int32_t)((lev ^ (uint32_t)sign) - (uint32_t)sign);
    if (bits + 1 < 64) {
        br->bb <<= (bits + 1);
    } else {
        br->bb = 0;
    }
    br->v    -= bits + 1;
    br->left -= bits + 1;
    return 0;
}

static av_always_inline uint32_t prraw_fold_ac_mask(uint32_t ac_mask, int nb_blocks)
{
    for (int sh = 16; sh >= nb_blocks; sh >>= 1)
        ac_mask |= ac_mask >> sh;
    return ac_mask & ((1U << nb_blocks) - 1);
}

static av_always_inline int decode_comp_dc(PRRawBitReader *br, const uint8_t *data,
                                           int size, int nb_blocks, int32_t *block)
{
    uint32_t dc;
    unsigned bits;
    uint32_t hi32;

    if (size <= 0)
        return -1;

    prraw_br_init(br, data, size);

    /* Special handling for first DC (codebook 700 = 0x2BC) */
    hi32 = (uint32_t)(br->bb >> 32);
    if (!hi32 || prraw_decode_cw_slow(hi32, 700, &dc, &bits) < 0)
        return -1;
    br->bb   <<= bits;
    br->v    -= bits;
    br->left -= bits;

    int32_t prev_dc = (int32_t)((dc >> 1) ^ (uint32_t)(-(int)(dc & 1)));
    int sign = 0;
    unsigned dc_cb = 6; /* 100 = 0x064 for n == 1 */
    block[0] = prev_dc;

    for (int n = 1; n < nb_blocks; n++) {
        uint16_t e;
        if (br->in_tail && br->left <= 0)
            return -1;
        if (br->v < 8)
            prraw_br_refill32(br, data, size);
        e = prraw_dc_lut[dc_cb][br->bb >> 56];
        if (e) {
            unsigned eb = e & 0xF;
            br->bb   <<= eb;
            br->v    -= eb;
            br->left -= eb;
            dc_cb = (e >> 4) & 0xF;
            dc    = e >> 8;
        } else {
            if (prraw_read_q_slow(br, data, size, prraw_dc_q_lut[dc_cb], &dc) < 0)
                return -1;
            dc_cb = prraw_dc_to_idx[FFMIN(TODCCODEBOOK(dc), (uint32_t)DC_CB_MAX)];
        }

        sign = sign ^ (dc & 1);
        int32_t dc_add = (int32_t)((-sign ^ (int32_t)TODCCODEBOOK(dc)) + sign);
        sign = dc_add < 0;
        prev_dc += dc_add;
        block[n << 6] = prev_dc;
    }

    return 0;
}

static uint32_t finish_comp_ac(const ProResRAWContext *s, PRRawBitReader *brp,
                               const uint8_t *data, int size, int log2_nb_blocks,
                               int32_t *block, int n,
                               unsigned ac_cb, unsigned rn_cb, unsigned ln_cb,
                               uint32_t tail_ln, unsigned phase, uint32_t ac_mask)
{
    const int nb_blocks = 1 << log2_nb_blocks;
    const int nb_codes  = 64 << log2_nb_blocks;
    const uint16_t *scatter = prraw_scatter[log2_nb_blocks];
    PRRawBitReader br = *brp;
    uint32_t hi32;

    if (phase == 4 || n >= nb_codes)
        return prraw_fold_ac_mask(ac_mask, nb_blocks);

    if (!br.in_tail && s->prodsp.decode_raw_ac) {
        ProresRawAcState st = {
            .ptr      = br.ptr,
            .safe_end = br.safe_end,
            .bb       = br.bb,
            .out      = block,
            .scatter  = scatter,
            .acln_lut = &prraw_acln_lut[0][0],
            .rn_lut   = &prraw_rn_lut[0][0],
            .ln_lut   = &prraw_ln_lut[0][0],
            .ac_q_lut = &prraw_ac_q_lut[0][0],
            .rn_q_lut = &prraw_rn_q_lut[0][0],
            .ln_q_lut = &prraw_ln_q_lut[0][0],
            .v        = (uint32_t)br.v,
            .n        = (uint32_t)n,
            .nb_codes = (uint32_t)nb_codes,
            .ac_cb    = ac_cb,
            .rn_cb    = rn_cb,
            .ln_cb    = ln_cb,
            .ln_rem   = tail_ln,
            .phase    = phase,
            .ac_mask  = ac_mask,
        };
        s->prodsp.decode_raw_ac(&st);
        ac_mask = prraw_fold_ac_mask(st.ac_mask, nb_blocks);
        if (st.phase == 4)
            return ac_mask;
        br.ptr  = st.ptr;
        br.bb   = st.bb;
        br.v    = (int)st.v;
        n       = (int)st.n;
        ac_cb   = st.ac_cb;
        rn_cb   = st.rn_cb;
        ln_cb   = st.ln_cb;
        tail_ln = st.ln_rem;
        phase   = st.phase;
        prraw_br_enter_tail(&br, data, size);
        if (phase == 1)
            goto tail_in_ln;
        if (phase == 2)
            goto tail_after_ln;
        if (phase == 3)
            goto tail_after_rn;
        goto tail_start;
    }

    /* Portable C fast path while >= 8 bytes remain ahead of ptr (starts at phase 0) */
    uint64_t bb        = br.bb;
    const uint8_t *ptr = br.ptr;
    const uint8_t *safe_end = br.safe_end;
    int v              = br.v;

    if (!br.in_tail && phase == 0) {
        while (n < nb_codes && ptr < safe_end) {
            uint16_t e;
            uint32_t ln, rn;

            if (v < 9) {
                bb  |= (uint64_t)AV_RB32(ptr) << (32 - v);
                ptr += 4;
                v   += 32;
            }
            e = prraw_ln_lut[ln_cb][bb >> 55];
            if (e) {
                unsigned eb = e & 0xF;
                bb <<= eb;
                v   -= eb;
                ln   = e >> 4;
            } else {
                if (v <= 32) {
                    if (ptr >= safe_end)
                        goto sync_tail;
                    bb  |= (uint64_t)AV_RB32(ptr) << (32 - v);
                    ptr += 4;
                    v   += 32;
                }
                hi32 = (uint32_t)(bb >> 32);
                if (!hi32)
                    return prraw_fold_ac_mask(ac_mask, nb_blocks);
                uint16_t qe = prraw_ln_q_lut[ln_cb][av_log2(hi32)];
                unsigned eb = qe & 0xFF;
                if (!eb)
                    return prraw_fold_ac_mask(ac_mask, nb_blocks);
                ln  = (uint32_t)(bb >> (64 - eb)) + (int8_t)(qe >> 8);
                bb <<= eb;
                v   -= eb;
            }

        c_after_ln:
            if (ln) {
                uint32_t rem_n = (uint32_t)(nb_codes - n);
                if (ln > rem_n)
                    ln = rem_n;
                for (uint32_t i = 0; i < ln; i++) {
                    int32_t slev;
                    uint32_t ae;
                    if (v < 9) {
                        if (ptr >= safe_end) {
                            br.bb = bb; br.ptr = ptr; br.v = v;
                            prraw_br_enter_tail(&br, data, size);
                            tail_ln = ln - i;
                            goto tail_in_ln;
                        }
                        bb  |= (AV_RB64(ptr) >> 8) << (8 - v);
                        ptr += 7;
                        v   += 56;
                    }
                    ae = prraw_acln_lut[ac_cb][bb >> 55];
                    if (ae & 0xF) {
                        unsigned eb = ae & 0xF;
                        bb   <<= eb;
                        v     -= eb;
                        ac_cb  = (ae >> 9) & 0xF;
                        slev   = (int8_t)(ae >> 16);
                    } else {
                        if (v <= 32) {
                            if (ptr >= safe_end) {
                                br.bb = bb; br.ptr = ptr; br.v = v;
                                prraw_br_enter_tail(&br, data, size);
                                tail_ln = ln - i;
                                goto tail_in_ln;
                            }
                            bb  |= (uint64_t)AV_RB32(ptr) << (32 - v);
                            ptr += 4;
                            v   += 32;
                        }
                        hi32 = (uint32_t)(bb >> 32);
                        if (!hi32)
                            return prraw_fold_ac_mask(ac_mask, nb_blocks);
                        uint16_t qe = prraw_ac_q_lut[ac_cb][av_log2(hi32)];
                        unsigned eb = qe & 0xFF;
                        if (!eb)
                            return prraw_fold_ac_mask(ac_mask, nb_blocks);
                        uint64_t raw = bb >> (63 - eb);
                        uint32_t lev = (uint32_t)(raw >> 1) + (int8_t)(qe >> 8);
                        int sgn      = -(int)(raw & 1);
                        slev         = (int32_t)((lev ^ (uint32_t)sgn) - (uint32_t)sgn);
                        ac_cb        = prraw_ac_to_idx[FFMIN(lev - 1, (uint32_t)AC_CB_MAX)];
                        bb         <<= (eb + 1);
                        v           -= eb + 1;
                    }
                    block[scatter[n]] = slev;
                    ac_mask |= 1U << (n & (nb_blocks - 1));
                    n++;
                }
                if (n >= nb_codes)
                    return prraw_fold_ac_mask(ac_mask, nb_blocks);
            }

        c_decode_rn:
            if (v < 17) {
                if (ptr >= safe_end) {
                    br.bb = bb; br.ptr = ptr; br.v = v;
                    prraw_br_enter_tail(&br, data, size);
                    goto tail_after_ln;
                }
                bb  |= (AV_RB64(ptr) >> 16) << (16 - v);
                ptr += 6;
                v   += 48;
            }
            e = prraw_rn_lut[rn_cb][bb >> 56];
            if (e) {
                unsigned eb = e & 0xF;
                bb   <<= eb;
                v     -= eb;
                rn_cb  = (e >> 4) & 0xF;
                n     += e >> 8;
            } else {
                if (v <= 32) {
                    if (ptr >= safe_end) {
                        br.bb = bb; br.ptr = ptr; br.v = v;
                        prraw_br_enter_tail(&br, data, size);
                        goto tail_after_ln;
                    }
                    bb  |= (uint64_t)AV_RB32(ptr) << (32 - v);
                    ptr += 4;
                    v   += 32;
                }
                hi32 = (uint32_t)(bb >> 32);
                if (!hi32)
                    return prraw_fold_ac_mask(ac_mask, nb_blocks);
                uint16_t qe = prraw_rn_q_lut[rn_cb][av_log2(hi32)];
                unsigned eb = qe & 0xFF;
                if (!eb)
                    return prraw_fold_ac_mask(ac_mask, nb_blocks);
                rn    = (uint32_t)(bb >> (64 - eb)) + (int8_t)(qe >> 8);
                bb   <<= eb;
                v     -= eb;
                rn_cb  = prraw_rn_to_idx[FFMIN(rn, (uint32_t)RN_CB_MAX)];
                n     += rn + 1;
            }
            if (n >= nb_codes)
                return prraw_fold_ac_mask(ac_mask, nb_blocks);

            if (v < 9) {
                if (ptr >= safe_end) {
                    br.bb = bb; br.ptr = ptr; br.v = v;
                    prraw_br_enter_tail(&br, data, size);
                    goto tail_after_rn;
                }
                bb  |= (AV_RB64(ptr) >> 8) << (8 - v);
                ptr += 7;
                v   += 56;
            }
            {
                int32_t slev;
                uint32_t ae = prraw_acln_lut[ac_cb][bb >> 55];
                int32_t fln = (int32_t)ae >> 24;
                if (fln >= 0) {
                    unsigned eb = (ae & 0xF) + ((ae >> 6) & 7);
                    bb   <<= eb;
                    v     -= eb;
                    ac_cb  = (ae >> 9) & 0xF;
                    slev   = (int8_t)(ae >> 16);
                    block[scatter[n]] = slev;
                    ac_mask |= 1U << (n & (nb_blocks - 1));
                    if (++n >= nb_codes)
                        return prraw_fold_ac_mask(ac_mask, nb_blocks);
                    ln = (uint32_t)fln;
                    if (!ln)
                        goto c_decode_rn;
                    goto c_after_ln;
                }
                if (ae & 0xF) {
                    unsigned eb = ae & 0xF;
                    bb   <<= eb;
                    v     -= eb;
                    ac_cb  = (ae >> 9) & 0xF;
                    ln_cb  = (ae >> 13) & 7;
                    slev   = (int8_t)(ae >> 16);
                } else {
                    if (v <= 32) {
                        if (ptr >= safe_end) {
                            br.bb = bb; br.ptr = ptr; br.v = v;
                            prraw_br_enter_tail(&br, data, size);
                            goto tail_after_rn;
                        }
                        bb  |= (uint64_t)AV_RB32(ptr) << (32 - v);
                        ptr += 4;
                        v   += 32;
                    }
                    hi32 = (uint32_t)(bb >> 32);
                    if (!hi32)
                        return prraw_fold_ac_mask(ac_mask, nb_blocks);
                    uint16_t qe = prraw_ac_q_lut[ac_cb][av_log2(hi32)];
                    unsigned eb = qe & 0xFF;
                    if (!eb)
                        return prraw_fold_ac_mask(ac_mask, nb_blocks);
                    uint64_t raw = bb >> (63 - eb);
                    uint32_t lev = (uint32_t)(raw >> 1) + (int8_t)(qe >> 8);
                    int sgn      = -(int)(raw & 1);
                    slev         = (int32_t)((lev ^ (uint32_t)sgn) - (uint32_t)sgn);
                    ac_cb        = prraw_ac_to_idx[FFMIN(lev - 1, (uint32_t)AC_CB_MAX)];
                    ln_cb        = prraw_ac_to_ln_idx[FFMIN(lev - 1, (uint32_t)LN_CB_MAX)];
                    bb         <<= (eb + 1);
                    v           -= eb + 1;
                }
                block[scatter[n]] = slev;
                ac_mask |= 1U << (n & (nb_blocks - 1));
                n++;
            }
        }
    sync_tail:
        if (n >= nb_codes)
            return prraw_fold_ac_mask(ac_mask, nb_blocks);
        br.bb  = bb;
        br.ptr = ptr;
        br.v   = v;
        prraw_br_enter_tail(&br, data, size);
    } else if (!br.in_tail) {
        prraw_br_enter_tail(&br, data, size);
        if (phase == 1)
            goto tail_in_ln;
        if (phase == 2)
            goto tail_after_ln;
        if (phase == 3)
            goto tail_after_rn;
    }

    /* Zero-padded tail loop (exact 32-bit zero-filled window semantics) */
tail_start:
    while (n < nb_codes) {
        uint32_t rn;
        uint16_t e;

        if (br.left <= 0)
            return prraw_fold_ac_mask(ac_mask, nb_blocks);
        if (br.v < 9)
            prraw_br_refill32(&br, data, size);
        e = prraw_ln_lut[ln_cb][br.bb >> 55];
        if (e) {
            unsigned eb = e & 0xF;
            br.bb   <<= eb;
            br.v    -= eb;
            br.left -= eb;
            tail_ln = e >> 4;
        } else {
            if (prraw_read_q_slow(&br, data, size, prraw_ln_q_lut[ln_cb], &tail_ln) < 0)
                return prraw_fold_ac_mask(ac_mask, nb_blocks);
        }

    tail_in_ln:
        for (uint32_t i = 0; i < tail_ln; i++) {
            int32_t slev;
            uint32_t ae;
            if (br.left <= 0)
                return prraw_fold_ac_mask(ac_mask, nb_blocks);
            if (br.v < 9)
                prraw_br_refill32(&br, data, size);
            ae = prraw_acln_lut[ac_cb][br.bb >> 55];
            if (ae & 0xF) {
                unsigned eb = ae & 0xF;
                br.bb   <<= eb;
                br.v    -= eb;
                br.left -= eb;
                ac_cb = (ae >> 9) & 0xF;
                slev  = (int8_t)(ae >> 16);
            } else {
                uint32_t ac;
                if (prraw_read_ac_slow(&br, data, size, ac_cb, &ac, &slev) < 0)
                    return prraw_fold_ac_mask(ac_mask, nb_blocks);
                ac_cb = prraw_ac_to_idx[FFMIN(ac, (uint32_t)AC_CB_MAX)];
            }
            block[scatter[n]] = slev;
            ac_mask |= 1U << (n & (nb_blocks - 1));
            if (++n == nb_codes)
                return prraw_fold_ac_mask(ac_mask, nb_blocks);
        }

    tail_after_ln:
        if (br.left <= 0)
            return prraw_fold_ac_mask(ac_mask, nb_blocks);
        if (br.v < 8)
            prraw_br_refill32(&br, data, size);
        e = prraw_rn_lut[rn_cb][br.bb >> 56];
        if (e) {
            unsigned eb = e & 0xF;
            br.bb   <<= eb;
            br.v    -= eb;
            br.left -= eb;
            rn_cb = (e >> 4) & 0xF;
            n    += e >> 8;
        } else {
            if (prraw_read_q_slow(&br, data, size, prraw_rn_q_lut[rn_cb], &rn) < 0)
                return prraw_fold_ac_mask(ac_mask, nb_blocks);
            rn_cb = prraw_rn_to_idx[FFMIN(rn, (uint32_t)RN_CB_MAX)];
            n    += rn + 1;
        }
        if (n >= nb_codes)
            return prraw_fold_ac_mask(ac_mask, nb_blocks);

    tail_after_rn:
        {
            int32_t slev;
            uint32_t ae;
            if (br.left <= 0)
                return prraw_fold_ac_mask(ac_mask, nb_blocks);
            if (br.v < 9)
                prraw_br_refill32(&br, data, size);
            ae = prraw_acln_lut[ac_cb][br.bb >> 55];
            if (ae & 0xF) {
                unsigned eb = ae & 0xF;
                br.bb   <<= eb;
                br.v    -= eb;
                br.left -= eb;
                ac_cb = (ae >> 9) & 0xF;
                ln_cb = (ae >> 13) & 7;
                slev  = (int8_t)(ae >> 16);
            } else {
                uint32_t ac;
                if (prraw_read_ac_slow(&br, data, size, ac_cb, &ac, &slev) < 0)
                    return prraw_fold_ac_mask(ac_mask, nb_blocks);
                ac_cb = prraw_ac_to_idx[FFMIN(ac, (uint32_t)AC_CB_MAX)];
                ln_cb = prraw_ac_to_ln_idx[FFMIN(ac, (uint32_t)LN_CB_MAX)];
            }
            block[scatter[n]] = slev;
            ac_mask |= 1U << (n & (nb_blocks - 1));
            n++;
        }
    }

    return prraw_fold_ac_mask(ac_mask, nb_blocks);
}

static void decode_bayer_pair(ProResRAWContext *s, uint16_t *dst, ptrdiff_t linesize,
                              int log2_nb_blocks,
                              const uint8_t *data_e, int size_e,
                              const uint8_t *data_o, int size_o,
                              int32_t *blk_e, int32_t *blk_o, const int16_t *qmat)
{
    const int nb_blocks = 1 << log2_nb_blocks;
    PRRawBitReader br_e, br_o;
    int ok_e = decode_comp_dc(&br_e, data_e, size_e, nb_blocks, blk_e) == 0;
    int ok_o = decode_comp_dc(&br_o, data_o, size_o, nb_blocks, blk_o) == 0;
    uint32_t mask_e = 0, mask_o = 0;

    if (ok_e)
        mask_e = finish_comp_ac(s, &br_e, data_e, size_e, log2_nb_blocks, blk_e,
                                nb_blocks, 10, 2, 7, 0, 0, 0);
    if (ok_o)
        mask_o = finish_comp_ac(s, &br_o, data_o, size_o, log2_nb_blocks, blk_o,
                                nb_blocks, 10, 2, 7, 0, 0, 0);

    uint32_t mask = mask_e | mask_o;

    if (s->prodsp.idct_put_bayer_pair) {
        for (int n = 0; n < nb_blocks; n++) {
            uint16_t *ptr = dst + (n << 4);
            if (!(mask & (1U << n)) && s->prodsp.dc_splat_bayer_pair) {
                s->prodsp.dc_splat_bayer_pair(ptr, linesize,
                                              blk_e + (n << 6), blk_o + (n << 6),
                                              qmat, s->lin_curve);
            } else {
                s->prodsp.idct_put_bayer_pair(ptr, linesize,
                                              blk_e + (n << 6), blk_o + (n << 6),
                                              qmat, s->lin_curve);
            }
        }
    } else {
        for (int n = 0; n < nb_blocks; n++) {
            uint16_t *ptr = dst + (n << 4);
            s->prodsp.idct_put_bayer(ptr,     linesize, blk_e + (n << 6), qmat, s->lin_curve);
            s->prodsp.idct_put_bayer(ptr + 1, linesize, blk_o + (n << 6), qmat, s->lin_curve);
        }
        memset(blk_e, 0, (size_t)nb_blocks * 64 * sizeof(*blk_e));
        memset(blk_o, 0, (size_t)nb_blocks * 64 * sizeof(*blk_o));
    }
}

static int decode_tile_row(AVCodecContext *avctx, void *arg,
                           int row_idx, int thread_nb)
{
    ProResRAWContext *s = avctx->priv_data;
    AVFrame *frame      = arg;
    const ptrdiff_t linesize = frame->linesize[0] >> 1;
    const int tile_start = row_idx * s->nb_tw;
    const int tile_end   = tile_start + s->nb_tw;
    int last_scale = -1;

    LOCAL_ALIGNED_32(int32_t, blk_e, [64 * 16]);
    LOCAL_ALIGNED_32(int32_t, blk_o, [64 * 16]);
    LOCAL_ALIGNED_32(int16_t, qmat,  [64]);

    memset(blk_e, 0, 64 * 16 * sizeof(*blk_e));
    memset(blk_o, 0, 64 * 16 * sizeof(*blk_o));

    for (int t = tile_start; t < tile_end; t++) {
        const TileContext *tile = &s->tiles[t];
        const uint8_t *buf      = tile->gb.buffer_start;
        const int tile_size     = (int)(tile->gb.buffer_end - buf);

        if (tile->x >= (unsigned)avctx->width)
            continue;
        if (tile_size < 8) {
            av_log(avctx, AV_LOG_ERROR, "tile %u/%u decoding error\n", tile->x, tile->y);
            return AVERROR_INVALIDDATA;
        }

        int header_len = buf[0] >> 3;
        int scale      = buf[1];
        int size[4];
        size[0] = AV_RB16(buf + 2);
        size[1] = AV_RB16(buf + 4);
        size[2] = AV_RB16(buf + 6);
        size[3] = tile_size - size[0] - size[1] - size[2] - header_len;
        if (size[3] < 0) {
            av_log(avctx, AV_LOG_ERROR, "tile %u/%u decoding error\n", tile->x, tile->y);
            return AVERROR_INVALIDDATA;
        }

        if (scale != last_scale) {
            for (int i = 0; i < 64; i++)
                qmat[i] = (int16_t)(s->qmat[i] * scale);
            last_scale = scale;
        }

        const uint8_t *comp_start = buf + header_len;
        uint16_t *dst_even = (uint16_t *)(frame->data[0] + tile->y * frame->linesize[0] + 2 * tile->x);
        uint16_t *dst_odd  = dst_even + linesize;

        /* Odd Bayer rows (y+1): comp 2 (even col, size[0]) & comp 3 (odd col, size[2]) */
        decode_bayer_pair(s, dst_odd, linesize, tile->log2_nb_blocks,
                          comp_start, size[0],
                          comp_start + size[0] + size[1], size[2],
                          blk_e, blk_o, qmat);

        /* Even Bayer rows (y+0): comp 0 (even col, size[3]) & comp 1 (odd col, size[1]) */
        decode_bayer_pair(s, dst_even, linesize, tile->log2_nb_blocks,
                          comp_start + size[0] + size[1] + size[2], size[3],
                          comp_start + size[0], size[1],
                          blk_e, blk_o, qmat);
    }

    return 0;
}

static enum AVPixelFormat get_pixel_format(AVCodecContext *avctx,
                                           enum AVPixelFormat pix_fmt)
{
    enum AVPixelFormat pix_fmts[] = {
#if CONFIG_PRORES_RAW_VULKAN_HWACCEL
        AV_PIX_FMT_VULKAN,
#endif
#if CONFIG_PRORES_RAW_VIDEOTOOLBOX_HWACCEL
        AV_PIX_FMT_VIDEOTOOLBOX,
#endif
        pix_fmt,
        AV_PIX_FMT_NONE,
    };

    return ff_get_format(avctx, pix_fmts);
}

static int decode_frame(AVCodecContext *avctx,
                        AVFrame *frame, int *got_frame_ptr,
                        AVPacket *avpkt)
{
    ProResRAWContext *s = avctx->priv_data;
    int ret, dimensions_changed = 0, old_version = s->version;
    DECLARE_ALIGNED(32, uint8_t, qmat)[64];
    memset(qmat, 1, 64);

    switch (avctx->codec_tag) {
    case 0:
        break;
    case MKTAG('a','p','r','n'):
        avctx->profile = AV_PROFILE_PRORES_RAW;
        break;
    case MKTAG('a','p','r','h'):
        avctx->profile = AV_PROFILE_PRORES_RAW_HQ;
        break;
    default:
        avpriv_request_sample(avctx, "Profile %d", avctx->codec_tag);
        return AVERROR_PATCHWELCOME;
        break;
    }

    GetByteContext gb;
    bytestream2_init(&gb, avpkt->data, avpkt->size);
    if (bytestream2_get_be32(&gb) != avpkt->size)
        return AVERROR_INVALIDDATA;

    /* ProRes RAW frame */
    if (bytestream2_get_be32(&gb) != MKBETAG('p','r','r','f'))
        return AVERROR_INVALIDDATA;

    int header_len = bytestream2_get_be16(&gb);
    if (header_len < 62 || bytestream2_get_bytes_left(&gb) < header_len - 2)
        return AVERROR_INVALIDDATA;

    GetByteContext gb_hdr;
    bytestream2_init(&gb_hdr, gb.buffer, header_len - 2);
    bytestream2_skip(&gb, header_len - 2);

    bytestream2_skip(&gb_hdr, 1); /* 1 reserved byte */
    s->version = bytestream2_get_byte(&gb_hdr);
    if (s->version > 1) {
        avpriv_request_sample(avctx, "Version %d", s->version);
        return AVERROR_PATCHWELCOME;
    }

    /* Vendor header (e.g. "peac" for Panasonic or "atm0" for Atmos) */
    bytestream2_skip(&gb_hdr, 4);

    /* Width and height must always be even */
    int w = bytestream2_get_be16(&gb_hdr);
    int h = bytestream2_get_be16(&gb_hdr);
    if ((w & 1) || (h & 1))
        return AVERROR_INVALIDDATA;

    if (w != avctx->width || h != avctx->height) {
        av_log(avctx, AV_LOG_WARNING, "picture resolution change: %ix%i -> %ix%i\n",
               avctx->width, avctx->height, w, h);
        if ((ret = ff_set_dimensions(avctx, w, h)) < 0)
            return ret;
        dimensions_changed = 1;
    }

    avctx->coded_width  = FFALIGN(w, 16);
    avctx->coded_height = FFALIGN(h, 16);

    enum AVPixelFormat pix_fmt = AV_PIX_FMT_BAYER_RGGB16;
    if (pix_fmt != s->pix_fmt || dimensions_changed ||
        s->version != old_version) {
        s->pix_fmt = pix_fmt;

        ret = get_pixel_format(avctx, pix_fmt);
        if (ret < 0)
            return ret;

        avctx->pix_fmt = ret;
    }

    /* RecommendedCrop: pixel margins to discard after debayer. Order is
     * left/right/top/bottom */
    uint8_t crop_l = bytestream2_get_byte(&gb_hdr);
    uint8_t crop_r = bytestream2_get_byte(&gb_hdr);
    uint8_t crop_t = bytestream2_get_byte(&gb_hdr);
    uint8_t crop_b = bytestream2_get_byte(&gb_hdr);

    /* BayerPattern: 0=RGGB, 1/2/3 = alternates */
    int bayer_pattern = bytestream2_get_be16(&gb_hdr) & 0x3;
    if (bayer_pattern != 0) {
        avpriv_request_sample(avctx, "Bayer pattern %d", bayer_pattern);
        return AVERROR_PATCHWELCOME;
    }

    /* senselValueRange: black_level is hardcoded to 0x100,
     * white_level = senselValueRange + 0x100 */
    uint16_t black_level = 0x100;
    uint16_t white_level = bytestream2_get_be16(&gb_hdr) + 0x100;

    float wb_red  = av_int2float(bytestream2_get_be32(&gb_hdr)); /* WhiteBalanceRedFactor */
    float wb_blue = av_int2float(bytestream2_get_be32(&gb_hdr)); /* WhiteBalanceBlueFactor */

    /* ColorMatrix (3x3 float, camera RGB -> CIE 1931 XYZ D65, row-major) */
    float color_matrix[3][3];
    for (int r = 0; r < 3; r++)
        for (int c = 0; c < 3; c++)
            color_matrix[r][c] = av_int2float(bytestream2_get_be32(&gb_hdr));

    float gain = av_int2float(bytestream2_get_be32(&gb_hdr)); /* GainFactor (post-matrix mult) */
    uint16_t wb_cct = bytestream2_get_be16(&gb_hdr); /* WhiteBalanceCCT (Kelvin, informational) */

    /* Flags */
    int flags = bytestream2_get_be16(&gb_hdr);
    int align = (flags >> 1) & 0x7;
    if (align > 4) {
        av_log(avctx, AV_LOG_ERROR,
               "Invalid tile alignment %d (max 4)\n", align);
        return AVERROR_INVALIDDATA;
    }

    /* Quantization matrix */
    if (flags & 1)
        bytestream2_get_buffer(&gb_hdr, qmat, 64);

    if ((flags >> 4) & 1) {
        /* 8-poing 16-bit control points, defining the combined linearization
         * curve (inv. transfer fn + encoder-defined shaping) */
        for (int i = 0; i < 8; i++)
            s->lin_curve[i] = bytestream2_get_be16(&gb_hdr);
    } else {
        /* default curve: ptwos */
        static const uint16_t default_lin_curve[8] =
            { 0, 512, 1024, 2048, 4096, 8192, 16384, 32768 };
        memcpy(s->lin_curve, default_lin_curve, sizeof(s->lin_curve));
    }

    memcpy(s->qmat, qmat, sizeof(s->qmat));

    int tw16 = (w + 15) >> 4;
    s->nb_tw = (tw16 >> align) + av_popcount(~(-1 * (1 << align)) & tw16);
    s->nb_th = (h + 15) >> 4;
    s->nb_tiles = s->nb_tw * s->nb_th;
    av_log(avctx, AV_LOG_DEBUG, "%dx%d | nb_tiles: %d\n", s->nb_tw, s->nb_th, s->nb_tiles);

    s->th = 16;

    av_fast_mallocz(&s->tiles, &s->tiles_size, s->nb_tiles * sizeof(*s->tiles));
    if (!s->tiles)
        return AVERROR(ENOMEM);

    if (bytestream2_get_bytes_left(&gb) < s->nb_tiles * 2)
        return AVERROR_INVALIDDATA;

    /* First tile that extends past the right edge gets halved in width,
     * next one gets quartered, and so on */
    int offset = bytestream2_tell(&gb) + s->nb_tiles * 2;
    int n = 0;
    for (int ty = 0; ty < s->nb_th; ty++) {
        unsigned tx = 0;
        int rem = tw16;
        for (int e = align; rem > 0; e--) {
            int unit = 1 << e;
            while (unit <= rem) {
                TileContext *tile = &s->tiles[n++];
                int size = bytestream2_get_be16(&gb);

                if (offset >= avpkt->size)
                    return AVERROR_INVALIDDATA;
                if (size >= avpkt->size)
                    return AVERROR_INVALIDDATA;
                if (offset > avpkt->size - size)
                    return AVERROR_INVALIDDATA;

                bytestream2_init(&tile->gb, avpkt->data + offset, size);
                tile->x = tx * 16;
                tile->y = ty * s->th;
                tile->log2_nb_blocks = e;
                offset += size;

                tx  += unit;
                rem -= unit;
            }
        }
    }
    av_assert1(n == s->nb_tiles);

    /* The stream parameters are all set by now, which is all that probing
     * with frames skipped needs */
    if (avctx->skip_frame >= AVDISCARD_ALL)
        return avpkt->size;

    /**
     * Any data between last tile and frame end is vendor-specific metadata:
     * [psim record]  4 be32 size + "psim" + pascal string + payload
     * <more records, if any>, or:
     * [eomd]         4 be32 size=8 + "eomd" fourcc (end of metadata)
     * [padding]      zero-fill to next-frame alignment
     *
     * Known records (feel free to extend):
     * com.panasonic.Semi-Pro.optical_correction (IEEE doubles):
     *     R - radial polynomial? + padding: [ k0, k1, k2, k3, pad0, pad1 ]
     *     G, B: same
     *     Trailer: optical center in normalized frame coords: [ x, y ]
     */

    ret = ff_thread_get_buffer(avctx, frame, 0);
    if (ret < 0)
        return ret;

    s->frame = frame;

    av_refstruct_unref(&s->hwaccel_picture_private);
    ret = ff_hwaccel_frame_priv_alloc(avctx, &s->hwaccel_picture_private);
    if (ret < 0)
        return ret;

    /* Everything the next frame thread needs is known, let it start */
    ff_thread_finish_setup(avctx);

    /* Start */
    if (avctx->hwaccel) {
        const FFHWAccel *hwaccel = ffhwaccel(avctx->hwaccel);

        ret = hwaccel->start_frame(avctx, avpkt->buf, avpkt->data, avpkt->size);
        if (ret < 0)
            return ret;

        for (int n = 0; n < s->nb_tiles; n++) {
            TileContext *tile = &s->tiles[n];
            ret = hwaccel->decode_slice(avctx, tile->gb.buffer,
                                        tile->gb.buffer_end - tile->gb.buffer);
            if (ret < 0)
                return ret;
        }

        ret = hwaccel->end_frame(avctx);
        if (ret < 0)
            return ret;

        av_refstruct_unref(&s->hwaccel_picture_private);
    } else {
        avctx->execute2(avctx, decode_tile_row, frame, NULL, s->nb_th);
    }

    frame->pict_type   = AV_PICTURE_TYPE_I;
    frame->flags      |= AV_FRAME_FLAG_KEY;
    frame->crop_left   = crop_l;
    frame->crop_right  = crop_r;
    frame->crop_top    = crop_t;
    frame->crop_bottom = crop_b;

    AVRawColorParams *rcp = av_raw_color_params_create_side_data(frame);
    if (!rcp)
        return AVERROR(ENOMEM);
    rcp->type        = AV_RAW_COLOR_PARAMS_PRORES_RAW;
    rcp->black_level = av_make_q(black_level, 65535);
    rcp->white_level = av_make_q(white_level, 65535);
    rcp->wb_cct      = wb_cct;

    AVProResRawColorParams *pr = &rcp->codec.prores_raw;
    pr->wb_red  = av_d2q(wb_red, INT_MAX);
    pr->wb_blue = av_d2q(wb_blue, INT_MAX);
    pr->gain    = av_d2q(gain, INT_MAX);
    for (int r = 0; r < 3; r++)
        for (int c = 0; c < 3; c++)
            pr->color_matrix[r][c] = av_d2q(color_matrix[r][c], INT_MAX);

    *got_frame_ptr = 1;

    return avpkt->size;
}

static av_cold int decode_end(AVCodecContext *avctx)
{
    ProResRAWContext *s = avctx->priv_data;
    av_refstruct_unref(&s->hwaccel_picture_private);
    av_freep(&s->tiles);
    return 0;
}

#if HAVE_THREADS
static int update_thread_context(AVCodecContext *dst, const AVCodecContext *src)
{
    ProResRAWContext *rsrc = src->priv_data;
    ProResRAWContext *rdst = dst->priv_data;

    rdst->pix_fmt = rsrc->pix_fmt;
    rdst->version = rsrc->version;

    return 0;
}
#endif

const FFCodec ff_prores_raw_decoder = {
    .p.name           = "prores_raw",
    CODEC_LONG_NAME("Apple ProRes RAW"),
    .p.type           = AVMEDIA_TYPE_VIDEO,
    .p.id             = AV_CODEC_ID_PRORES_RAW,
    .priv_data_size   = sizeof(ProResRAWContext),
    .init             = decode_init,
    .close            = decode_end,
    FF_CODEC_DECODE_CB(decode_frame),
    UPDATE_THREAD_CONTEXT(update_thread_context),
    .p.capabilities   = AV_CODEC_CAP_DR1 |
                        AV_CODEC_CAP_FRAME_THREADS |
                        AV_CODEC_CAP_SLICE_THREADS,
    .caps_internal  = FF_CODEC_CAP_INIT_CLEANUP |
                      FF_CODEC_CAP_SKIP_FRAME_FILL_PARAM,
    .hw_configs     = (const AVCodecHWConfigInternal *const []) {
#if CONFIG_PRORES_RAW_VULKAN_HWACCEL
        HWACCEL_VULKAN(prores_raw),
#endif
#if CONFIG_PRORES_RAW_VIDEOTOOLBOX_HWACCEL
        HWACCEL_VIDEOTOOLBOX(prores_raw),
#endif
        NULL
    },
};
