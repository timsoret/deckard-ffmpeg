/*
 * Apple ProRes compatible decoder
 *
 * Copyright (c) 2010-2011 Maxim Poliakovski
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

#ifndef AVCODEC_PRORESDSP_H
#define AVCODEC_PRORESDSP_H

#include <stddef.h>
#include <stdint.h>

typedef struct ProresAcDualState {
    const uint8_t  *ptr_a;       /* +0   */
    const uint8_t  *safe_a;      /* +8   */
    const uint8_t  *ptr_b;       /* +16  */
    const uint8_t  *safe_b;      /* +24  */
    uint64_t        bb_a;        /* +32  */
    uint64_t        bb_b;        /* +40  */
    int16_t        *out_a;       /* +48  */
    int16_t        *out_b;       /* +56  */
    const uint16_t *scatter;     /* +64  */
    const uint16_t *run_lut;     /* +72  */
    const uint16_t *lev_lut;     /* +80  */
    const uint16_t *run_q_lut;   /* +88  */
    const uint16_t *lev_q_lut;   /* +96  */
    uint32_t        va;          /* +104 */
    uint32_t        vb;          /* +108 */
    uint32_t        pos_a;       /* +112 */
    uint32_t        pos_b;       /* +116 */
    uint32_t        run_cb_a;    /* +120 */
    uint32_t        lev_cb_a;    /* +124 */
    uint32_t        run_cb_b;    /* +128 */
    uint32_t        lev_cb_b;    /* +132 */
    uint32_t        ac_mask_a;   /* +136 */
    uint32_t        ac_mask_b;   /* +140 */
} ProresAcDualState;

typedef struct ProresAcSingleState {
    const uint8_t  *buf;         /* +0   */
    const uint16_t *scatter;     /* +8   */
    const uint16_t *run_lut;     /* +16  */
    const uint16_t *lev_lut;     /* +24  */
    const uint16_t *run_q_lut;   /* +32  */
    const uint16_t *lev_q_lut;   /* +40  */
    int16_t        *out;         /* +48  */
    uint32_t        buf_size;    /* +56  */
    uint32_t        bit_idx;     /* +60  */
    uint32_t        pos;         /* +64  */
    uint32_t        run_cb;      /* +68  */
    uint32_t        lev_cb;      /* +72  */
    uint32_t        ac_mask;     /* +76  */
} ProresAcSingleState;

typedef struct ProresDcDualState {
    const uint8_t  *ptr_a;       /* +0   */
    const uint8_t  *safe_a;      /* +8   */
    const uint8_t  *ptr_b;       /* +16  */
    const uint8_t  *safe_b;      /* +24  */
    uint64_t        bb_a;        /* +32  */
    uint64_t        bb_b;        /* +40  */
    int16_t        *out_a;       /* +48  */
    int16_t        *out_b;       /* +56  */
    const uint16_t *dc_lut;      /* +64  */
    const uint16_t *dc_q_lut;    /* +72  */
    uint32_t        va;          /* +80  */
    uint32_t        vb;          /* +84  */
    int32_t         prev_a;      /* +88  */
    int32_t         prev_b;      /* +92  */
    int32_t         sign_a;      /* +96  */
    int32_t         sign_b;      /* +100 */
    uint32_t        dc_cb_a;     /* +104 */
    uint32_t        dc_cb_b;     /* +108 */
    uint32_t        count;       /* +112 */
} ProresDcDualState;

typedef struct ProresRawAcState {
    const uint8_t  *ptr;         /* +0   */
    const uint8_t  *safe_end;    /* +8   */
    uint64_t        bb;          /* +16  */
    int32_t        *out;         /* +24  */
    const uint16_t *scatter;     /* +32  */
    const uint32_t *acln_lut;    /* +40  */
    const uint16_t *rn_lut;      /* +48  */
    const uint16_t *ln_lut;      /* +56  */
    const uint16_t *ac_q_lut;    /* +64  */
    const uint16_t *rn_q_lut;    /* +72  */
    const uint16_t *ln_q_lut;    /* +80  */
    uint32_t        v;           /* +88  */
    uint32_t        n;           /* +92  */
    uint32_t        nb_codes;    /* +96  */
    uint32_t        ac_cb;       /* +100 */
    uint32_t        rn_cb;       /* +104 */
    uint32_t        ln_cb;       /* +108 */
    uint32_t        ln_rem;      /* +112 */
    uint32_t        phase;       /* +116 */
    uint32_t        ac_mask;     /* +120 */
} ProresRawAcState;

typedef struct ProresDSPContext {
    int idct_permutation_type;
    uint8_t idct_permutation[64];
    void (*idct_put)(uint16_t *out, ptrdiff_t linesize, int16_t *block, const int16_t *qmat);
    void (*idct_put2)(uint16_t *out0, uint16_t *out1, ptrdiff_t linesize, int16_t *block, const int16_t *qmat);
    void (*idct_put2h)(uint16_t *out, ptrdiff_t linesize, int16_t *blk0, int16_t *blk1, const int16_t *qmat);
    void (*dc_splat2h)(uint16_t *out, ptrdiff_t linesize, int16_t *blk0, int16_t *blk1, const int16_t *qmat);
    void (*idct_put_bayer)(uint16_t *out, ptrdiff_t linesize, int32_t *block, const int16_t *qmat,
                           const uint16_t *lin_curve);
    void (*idct_put_bayer_pair)(uint16_t *out, ptrdiff_t linesize, int32_t *blk0, int32_t *blk1,
                                const int16_t *qmat, const uint16_t *lin_curve);
    void (*dc_splat_bayer_pair)(uint16_t *out, ptrdiff_t linesize, int32_t *blk0, int32_t *blk1,
                                const int16_t *qmat, const uint16_t *lin_curve);
    int  (*decode_dc_dual)(ProresDcDualState *st);
    int  (*decode_ac_dual5)(ProresAcDualState *st);
    int  (*decode_ac_dual4)(ProresAcDualState *st);
    int  (*decode_ac_single5)(ProresAcSingleState *st);
    int  (*decode_ac_single4)(ProresAcSingleState *st);
    void (*decode_raw_ac)(ProresRawAcState *st);
} ProresDSPContext;

void ff_proresdsp_init(ProresDSPContext *dsp, int bits_per_raw_sample);

void ff_proresdsp_init_x86(ProresDSPContext *dsp, int bits_per_raw_sample);
void ff_proresdsp_init_aarch64(ProresDSPContext *dsp, int bits_per_raw_sample);

#endif /* AVCODEC_PRORESDSP_H */
