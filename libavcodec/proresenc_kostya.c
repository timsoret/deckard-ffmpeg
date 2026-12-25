/*
 * Apple ProRes encoder
 *
 * Copyright (c) 2011 Anatoliy Wasserman
 * Copyright (c) 2012 Konstantin Shishkov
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

#include "libavutil/intmath.h"
#include "libavutil/mem.h"
#include "libavutil/mem_internal.h"
#include "libavutil/opt.h"
#include "libavutil/pixdesc.h"
#include "avcodec.h"
#include "codec_internal.h"
#include "encode.h"
#include "fdctdsp.h"
#include "put_bits.h"
#include "profiles.h"
#include "bytestream.h"
#include "proresdata.h"
#include "proresencdsp.h"
#include "proresenc_kostya_common.h"

#define TRELLIS_WIDTH 16
#define SCORE_LIMIT   INT_MAX / 2

struct TrellisNode {
    int prev_node;
    int quant;
    int bits;
    int score;
};

typedef struct ProresThreadData {
    int16_t *row_scan_blocks;
    DECLARE_ALIGNED(32, int16_t,  tmp_blocks)[64 * 4 * MAX_MBS_PER_SLICE];
    DECLARE_ALIGNED(32, uint16_t, emu_buf)[16 * 16];
    DECLARE_ALIGNED(32, uint16_t, est_abs_levels)[64 * 4 * MAX_MBS_PER_SLICE];
    DECLARE_ALIGNED(32, int16_t,  enc_q_levels)[64 * 4 * MAX_MBS_PER_SLICE];
    ProresQuantParam custom_qp;
    ProresQuantParam custom_chroma_qp;
    struct TrellisNode *nodes;
} ProresThreadData;

typedef struct ProresRowBuf {
    uint8_t  *data;
    int       alloc_size;
    int       data_size;
} ProresRowBuf;

typedef struct ProresKsContext {
    ProresContext base;
    ProresEncDSPContext dsp;
    ProresQuantParam qparam[MAX_STORED_Q];
    ProresQuantParam qparam_chroma[MAX_STORED_Q];
    ProresRowBuf *row_bufs;
    uint16_t *row_slice_sizes;
    int *job_rets;
    const uint8_t *inv_scan;
    int plane_off[MAX_PLANES];
    int slice_scan_elems;
    int num_tdata;
    int use_slice_mt;
} ProresKsContext;

_Static_assert(offsetof(ProresKsContext, base) == 0,
               "ProresContext must be first member of ProresKsContext");

static void get_slice_data_scan(const ProresKsContext *ks, const uint16_t *src,
                                ptrdiff_t linesize, int x, int y, int w, int h,
                                int16_t *scan_blocks, int16_t *tmp_blocks,
                                uint16_t *emu_buf, int mbs_per_slice,
                                int blocks_per_mb, int is_chroma)
{
    const ProresEncDSPContext *dsp = &ks->dsp;
    const uint16_t *esrc;
    const int mb_width = 4 * blocks_per_mb;
    int16_t *blocks = tmp_blocks;
    ptrdiff_t elinesize;
    int i, j, k;

    for (i = 0; i < mbs_per_slice; i++, src += mb_width) {
        if (x >= w) {
            memset(blocks, 0, 64 * (mbs_per_slice - i) * blocks_per_mb
                              * sizeof(*blocks));
            break;
        }
        if (x + mb_width <= w && y + 16 <= h) {
            esrc      = src;
            elinesize = linesize;
        } else {
            int bw, bh, pix;

            esrc      = emu_buf;
            elinesize = 16 * sizeof(*emu_buf);

            bw = FFMIN(w - x, mb_width);
            bh = FFMIN(h - y, 16);

            for (j = 0; j < bh; j++) {
                memcpy(emu_buf + j * 16,
                       (const uint8_t *)src + j * linesize,
                       bw * sizeof(*src));
                pix = emu_buf[j * 16 + bw - 1];
                for (k = bw; k < mb_width; k++)
                    emu_buf[j * 16 + k] = pix;
            }
            for (; j < 16; j++)
                memcpy(emu_buf + j * 16,
                       emu_buf + (bh - 1) * 16,
                       mb_width * sizeof(*emu_buf));
        }

        if (!is_chroma) {
            if (blocks_per_mb > 2) {
                dsp->fdct_get2(esrc, esrc + 8, elinesize,
                               blocks, blocks + 64);
                dsp->fdct_get2(esrc + elinesize * 4, esrc + elinesize * 4 + 8,
                               elinesize, blocks + 128, blocks + 192);
                blocks += 256;
            } else {
                dsp->fdct_get2(esrc, esrc + elinesize * 4, elinesize,
                               blocks, blocks + 64);
                blocks += 128;
            }
        } else {
            dsp->fdct_get2(esrc, esrc + elinesize * 4, elinesize,
                           blocks, blocks + 64);
            blocks += 128;
            if (blocks_per_mb > 2) {
                dsp->fdct_get2(esrc + 8, esrc + elinesize * 4 + 8, elinesize,
                               blocks, blocks + 64);
                blocks += 128;
            }
        }

        x += mb_width;
    }

    dsp->transpose_scan_blocks(scan_blocks, tmp_blocks, ks->inv_scan,
                               mbs_per_slice * blocks_per_mb);
}

static void get_alpha_data(const ProresKsContext *ks, const uint16_t *src,
                           ptrdiff_t linesize, int x, int y, int w, int h,
                           uint16_t *blocks, int mbs_per_slice, int abits)
{
    const ProresEncDSPContext *dsp = &ks->dsp;
    const int slice_width = 16 * mbs_per_slice;
    int i, j, copy_w, copy_h;

    copy_w = FFMIN(w - x, slice_width);
    copy_h = FFMIN(h - y, 16);
    for (i = 0; i < copy_h; i++) {
        if (abits == 8)
            dsp->get_alpha_data_8(blocks, src, copy_w);
        else
            dsp->get_alpha_data_16(blocks, src, copy_w);
        for (j = copy_w; j < slice_width; j++)
            blocks[j] = blocks[copy_w - 1];
        blocks += slice_width;
        src    += linesize >> 1;
    }
    for (; i < 16; i++) {
        memcpy(blocks, blocks - slice_width, slice_width * sizeof(*blocks));
        blocks += slice_width;
    }
}

#define GET_SIGN(x)  ((x) >> 31)
#define MAKE_CODE(x) (((x) * 2) ^ GET_SIGN(x))

static void encode_slice_plane_scan(const ProresKsContext *ks, PutBitContext *pb,
                                    const int16_t *scan_blocks,
                                    int blocks_per_slice,
                                    const ProresQuantParam *qp,
                                    int16_t *q_levels)
{
    ff_prores_encode_dcs_scan(pb, scan_blocks, blocks_per_slice, qp);
    ff_prores_encode_acs_scan(&ks->dsp, pb, scan_blocks, blocks_per_slice,
                              qp, q_levels);
}

static void put_alpha_diff(PutBitContext *pb, int cur, int prev, int abits)
{
    const int dbits = (abits == 8) ? 4 : 7;
    const int dsize = 1 << (dbits - 1);
    int diff = cur - prev;

    diff = av_zero_extend(diff, abits);
    if (diff >= (1 << abits) - dsize)
        diff -= 1 << abits;
    if (diff < -dsize || diff > dsize || !diff) {
        put_bits(pb, 1, 1);
        put_bits(pb, abits, diff);
    } else {
        put_bits(pb, 1, 0);
        put_bits(pb, dbits - 1, FFABS(diff) - 1);
        put_bits(pb, 1, diff < 0);
    }
}

static void put_alpha_run(PutBitContext *pb, int run)
{
    if (run) {
        put_bits(pb, 1, 0);
        if (run < 0x10)
            put_bits(pb, 4, run);
        else
            put_bits(pb, 15, run);
    } else {
        put_bits(pb, 1, 1);
    }
}

// todo alpha quantisation for high quants
static void encode_alpha_plane(const ProresKsContext *ks, PutBitContext *pb,
                               int mbs_per_slice, const uint16_t *blocks,
                               int quant)
{
    const ProresContext *ctx = &ks->base;
    const ProresEncDSPContext *dsp = &ks->dsp;
    const int abits = ctx->alpha_bits;
    const int mask  = (1 << abits) - 1;
    const int num_coeffs = mbs_per_slice * 256;
    int prev = mask, cur;
    int idx = 0;
    int run = 0;

    cur = blocks[idx++];
    put_alpha_diff(pb, cur, prev, abits);
    prev = cur;
    while (idx < num_coeffs) {
        int next = dsp->alpha_scan_run(blocks, idx, num_coeffs, (uint16_t)prev);
        run = next - idx;
        idx = next;
        if (idx < num_coeffs) {
            cur = blocks[idx++];
            put_alpha_run(pb, run);
            put_alpha_diff(pb, cur, prev, abits);
            prev = cur;
            run  = 0;
        }
    }
    put_alpha_run(pb, run);
}

static int encode_slice_into_buf(const ProresKsContext *ks, ProresThreadData *td,
                                 uint8_t *dst, int dst_cap,
                                 const int16_t *slice_scan, int quant,
                                 int mbs_per_slice)
{
    const ProresContext *ctx = &ks->base;
    const int slice_hdr_size = 2 * ctx->num_planes;
    const ProresQuantParam *qp;
    const ProresQuantParam *qp_chroma;
    uint8_t *buf = dst, *slice_hdr;
    PutBitContext pb;
    int sizes[4] = { 0 };
    int total_size = 0, slice_size, i;

    if (ctx->force_quant) {
        qp        = &ks->qparam[0];
        qp_chroma = &ks->qparam_chroma[0];
    } else if (quant < MAX_STORED_Q) {
        qp        = &ks->qparam[quant];
        qp_chroma = &ks->qparam_chroma[quant];
    } else {
        ff_prores_init_quant_param(&td->custom_qp, ctx->quant_mat, quant,
                                   ctx->scantable);
        ff_prores_init_quant_param(&td->custom_chroma_qp, ctx->quant_chroma_mat,
                                   quant, ctx->scantable);
        qp        = &td->custom_qp;
        qp_chroma = &td->custom_chroma_qp;
    }

    bytestream_put_byte(&buf, slice_hdr_size << 3);
    slice_hdr = buf;
    buf += slice_hdr_size - 1;

    init_put_bits(&pb, buf, dst_cap - slice_hdr_size);

    for (i = 0; i < ctx->num_planes; i++) {
        const int16_t *plane_scan = slice_scan + ks->plane_off[i];
        if (i < 3) {
            int is_chroma = (i == 1 || i == 2);
            int num_cblocks = (!is_chroma || ctx->chroma_factor == CFACTOR_Y444) ? 4 : 2;
            encode_slice_plane_scan(ks, &pb, plane_scan,
                                    mbs_per_slice * num_cblocks,
                                    is_chroma ? qp_chroma : qp,
                                    td->enc_q_levels);
        } else {
            encode_alpha_plane(ks, &pb, mbs_per_slice,
                               (const uint16_t *)plane_scan, quant);
        }
        flush_put_bits(&pb);
        sizes[i]   = put_bytes_output(&pb) - total_size;
        total_size = put_bytes_output(&pb);
    }

    bytestream_put_byte(&slice_hdr, quant);
    slice_size = slice_hdr_size + sizes[ctx->num_planes - 1];
    for (i = 0; i < ctx->num_planes - 1; i++) {
        bytestream_put_be16(&slice_hdr, sizes[i]);
        slice_size += sizes[i];
    }

    return slice_size;
}

static int encode_slice_to_row(const ProresKsContext *ks, ProresThreadData *td,
                               ProresRowBuf *rb, uint16_t *row_slice_sizes,
                               const int16_t *slice_scan,
                               int mb, int quant, int mbs_per_slice)
{
    const ProresContext *ctx = &ks->base;
    const int slice_hdr_size = 2 * ctx->num_planes;
    const int needed = slice_hdr_size + ctx->slice_size_upper_bound + 64;
    int slice_size;

    if (rb->alloc_size - rb->data_size < needed) {
        int new_alloc = FFMAX(rb->alloc_size * 2, rb->data_size + needed);
        uint8_t *new_data = av_realloc(rb->data, new_alloc);
        if (!new_data)
            return AVERROR(ENOMEM);
        rb->data       = new_data;
        rb->alloc_size = new_alloc;
    }

    slice_size = encode_slice_into_buf(ks, td, rb->data + rb->data_size,
                                       rb->alloc_size - rb->data_size,
                                       slice_scan, quant, mbs_per_slice);
    row_slice_sizes[mb] = (uint16_t)slice_size;
    rb->data_size      += slice_size;
    return 0;
}

static int estimate_dcs_scan(int *error, const int16_t *dc_row,
                             int blocks_per_slice, const ProresQuantParam *qp)
{
    const int scale = qp->qmat[0];
    const uint16_t mul = qp->qmul[0];
    const uint32_t shift = qp->qshift[0];
    int i, codebook = 5, code, dc, prev_dc, delta, sign, new_sign;
    int bits;

    prev_dc = ff_prores_div_rem(dc_row[0] - 0x4000, scale, mul, shift, NULL);
    bits    = ff_prores_estimate_vlc_cb(FIRST_DC_CB, MAKE_CODE(prev_dc));
    sign    = 0;

    for (i = 1; i < blocks_per_slice; i++) {
        int rem;
        dc       = ff_prores_div_rem(dc_row[i] - 0x4000, scale, mul, shift, &rem);
        /* Match upstream quirk where block 1 DC error is added before the loop as well. */
        *error  += (i == 1) ? (rem + rem) : rem;
        delta    = dc - prev_dc;
        new_sign = GET_SIGN(delta);
        delta    = (delta ^ sign) - sign;
        code     = MAKE_CODE(delta);
        bits    += ff_prores_estimate_vlc_cb(ff_prores_dc_codebook[codebook], code);
        codebook = FFMIN(code, 6);
        sign     = new_sign;
        prev_dc  = dc;
    }

    return bits;
}

static int estimate_acs_scan(const ProresEncDSPContext *dsp, int *error,
                             const int16_t *scan_blocks, int blocks_per_slice,
                             const ProresQuantParam *qp, uint16_t *abs_levels)
{
    uint32_t nz_masks[64];
    uint64_t row_mask;
    int prev_run = 4, prev_level = 2;
    int next_pos = 0;
    int bits = 0;

    *error += dsp->quant_est_acs(scan_blocks + blocks_per_slice, abs_levels,
                                 nz_masks, &row_mask, qp, blocks_per_slice);

    while (row_mask) {
        int r = ff_ctzll(row_mask);
        uint32_t m = nz_masks[r];
        int row_base = r * blocks_per_slice;
        const uint16_t *row_abs = abs_levels + row_base;
        row_mask &= row_mask - 1;

        do {
            int b = ff_ctz(m);
            int pos = row_base + b;
            int run = pos - next_pos;
            int abs_level = row_abs[b];
            m &= m - 1;
            next_pos = pos + 1;

            bits += ff_prores_estimate_vlc_id(ff_prores_run_to_cb_id[prev_run], run);
            bits += ff_prores_estimate_vlc_id(ff_prores_level_to_cb_id[prev_level],
                                              abs_level - 1) + 1;
            prev_run   = FFMIN(run, 15);
            prev_level = FFMIN(abs_level, 9);
        } while (m);
    }

    return bits;
}

static int estimate_slice_plane_scan(const ProresKsContext *ks, int *error,
                                     const int16_t *plane_scan,
                                     int blocks_per_slice,
                                     const ProresQuantParam *qp,
                                     ProresThreadData *td)
{
    int bits;

    bits  = estimate_dcs_scan(error, plane_scan, blocks_per_slice, qp);
    bits += estimate_acs_scan(&ks->dsp, error, plane_scan, blocks_per_slice,
                              qp, td->est_abs_levels);

    return FFALIGN(bits, 8);
}

static int est_alpha_diff(int cur, int prev, int abits)
{
    const int dbits = (abits == 8) ? 4 : 7;
    const int dsize = 1 << (dbits - 1);
    int diff = cur - prev;

    diff = av_zero_extend(diff, abits);
    if (diff >= (1 << abits) - dsize)
        diff -= 1 << abits;
    if (diff < -dsize || diff > dsize || !diff)
        return abits + 1;
    else
        return dbits + 1;
}

static int estimate_alpha_plane(const ProresKsContext *ks,
                                int mbs_per_slice, const int16_t *blocks)
{
    const ProresContext *ctx = &ks->base;
    const ProresEncDSPContext *dsp = &ks->dsp;
    const int abits = ctx->alpha_bits;
    const int mask  = (1 << abits) - 1;
    const int num_coeffs = mbs_per_slice * 256;
    int prev = mask, cur;
    int idx = 0;
    int run = 0;
    int bits;

    cur = blocks[idx++];
    bits = est_alpha_diff(cur, prev, abits);
    prev = cur;
    while (idx < num_coeffs) {
        int next = dsp->alpha_scan_run((const uint16_t *)blocks, idx,
                                       num_coeffs, (uint16_t)prev);
        run = next - idx;
        idx = next;
        if (idx < num_coeffs) {
            cur = blocks[idx++];
            if (!run)
                bits++;
            else if (run < 0x10)
                bits += 4;
            else
                bits += 15;
            bits += est_alpha_diff(cur, prev, abits);
            prev = cur;
            run  = 0;
        }
    }

    if (run) {
        if (run < 0x10)
            bits += 4;
        else
            bits += 15;
    }

    return bits;
}

static void load_slice_planes(const ProresKsContext *ks, AVCodecContext *avctx,
                              int x, int y, int mbs_per_slice,
                              ProresThreadData *td, int16_t *slice_scan)
{
    const ProresContext *ctx = &ks->base;
    int i, xp, yp, pwidth, line_add, picture_height;

    if (ctx->pictures_per_frame == 1)
        line_add = 0;
    else
        line_add = ctx->cur_picture_idx ^ !(ctx->pic->flags & AV_FRAME_FLAG_TOP_FIELD_FIRST);

    if ((y << 4) * ctx->pictures_per_frame + line_add >= avctx->height)
        line_add = 0;
    picture_height = (avctx->height - line_add + ctx->pictures_per_frame - 1) / ctx->pictures_per_frame;

    for (i = 0; i < ctx->num_planes; i++) {
        int is_chroma = (i == 1 || i == 2);
        int num_cblocks;
        ptrdiff_t linesize;
        const uint16_t *src;
        int16_t *plane_dst = slice_scan + ks->plane_off[i];

        if (!is_chroma || ctx->chroma_factor == CFACTOR_Y444) {
            xp          = x << 4;
            yp          = y << 4;
            num_cblocks = 4;
            pwidth      = avctx->width;
        } else {
            xp          = x << 3;
            yp          = y << 4;
            num_cblocks = 2;
            pwidth      = avctx->width >> 1;
        }

        linesize = ctx->pic->linesize[i] * ctx->pictures_per_frame;
        src = (const uint16_t *)(ctx->pic->data[i] + yp * linesize +
                                 line_add * ctx->pic->linesize[i]) + xp;

        if (i < 3) {
            get_slice_data_scan(ks, src, linesize, xp, yp,
                                pwidth, picture_height,
                                plane_dst, td->tmp_blocks, td->emu_buf,
                                mbs_per_slice, num_cblocks, is_chroma);
        } else {
            get_alpha_data(ks, src, linesize, xp, yp,
                           pwidth, picture_height,
                           (uint16_t *)plane_dst, mbs_per_slice, ctx->alpha_bits);
        }
    }
}

static int find_slice_quant(AVCodecContext *avctx,
                            int trellis_node, int x, int y, int mbs_per_slice,
                            ProresThreadData *td, int16_t *slice_scan)
{
    ProresKsContext *ks = avctx->priv_data;
    ProresContext *ctx = &ks->base;
    int i, q, pq;
    int num_cblocks[3];
    const int min_quant = ctx->profile_info->min_quant;
    const int max_quant = ctx->profile_info->max_quant;
    int error, bits, bits_limit;
    int mbs, prev, cur, new_score;
    int slice_bits[TRELLIS_WIDTH], slice_score[TRELLIS_WIDTH];
    int overquant;
    const ProresQuantParam *qp;
    const ProresQuantParam *qp_chroma;
    int alpha_bits = 0;

    mbs = x + mbs_per_slice;

    num_cblocks[0] = 4;
    num_cblocks[1] = (ctx->chroma_factor == CFACTOR_Y444) ? 4 : 2;
    num_cblocks[2] = num_cblocks[1];

    load_slice_planes(ks, avctx, x, y, mbs_per_slice, td, slice_scan);

    for (q = min_quant; q < max_quant + 2; q++) {
        td->nodes[trellis_node + q].prev_node = -1;
        td->nodes[trellis_node + q].quant     = q;
    }

    if (ctx->alpha_bits)
        alpha_bits = estimate_alpha_plane(ks, mbs_per_slice,
                                          slice_scan + ks->plane_off[3]);

    // todo: maybe perform coarser quantising to fit into frame size when needed
    for (q = min_quant; q <= max_quant; q++) {
        bits  = alpha_bits;
        error = 0;
        bits += estimate_slice_plane_scan(ks, &error,
                                          slice_scan + ks->plane_off[0],
                                          mbs_per_slice * num_cblocks[0],
                                          &ks->qparam[q], td);
        for (i = 1; i < ctx->num_planes - !!ctx->alpha_bits; i++) {
            bits += estimate_slice_plane_scan(ks, &error,
                                              slice_scan + ks->plane_off[i],
                                              mbs_per_slice * num_cblocks[i],
                                              &ks->qparam_chroma[q], td);
        }
        if (bits > 65000 * 8)
            error = SCORE_LIMIT;

        slice_bits[q]  = bits;
        slice_score[q] = error;
    }

    if (slice_bits[max_quant] <= ctx->bits_per_mb * mbs_per_slice) {
        slice_bits[max_quant + 1]  = slice_bits[max_quant];
        slice_score[max_quant + 1] = slice_score[max_quant] + 1;
        overquant = max_quant;
    } else {
        for (q = max_quant + 1; q < 128; q++) {
            bits  = alpha_bits;
            error = 0;
            if (q < MAX_STORED_Q) {
                qp        = &ks->qparam[q];
                qp_chroma = &ks->qparam_chroma[q];
            } else {
                ff_prores_init_quant_param(&td->custom_qp, ctx->quant_mat, q,
                                           ctx->scantable);
                ff_prores_init_quant_param(&td->custom_chroma_qp,
                                           ctx->quant_chroma_mat, q,
                                           ctx->scantable);
                qp        = &td->custom_qp;
                qp_chroma = &td->custom_chroma_qp;
            }
            bits += estimate_slice_plane_scan(ks, &error,
                                              slice_scan + ks->plane_off[0],
                                              mbs_per_slice * num_cblocks[0],
                                              qp, td);
            for (i = 1; i < ctx->num_planes - !!ctx->alpha_bits; i++) {
                bits += estimate_slice_plane_scan(ks, &error,
                                                  slice_scan + ks->plane_off[i],
                                                  mbs_per_slice * num_cblocks[i],
                                                  qp_chroma, td);
            }
            if (bits <= ctx->bits_per_mb * mbs_per_slice)
                break;
        }

        slice_bits[max_quant + 1]  = bits;
        slice_score[max_quant + 1] = error;
        overquant = q;
    }
    td->nodes[trellis_node + max_quant + 1].quant = overquant;

    bits_limit = mbs * ctx->bits_per_mb;
    for (pq = min_quant; pq < max_quant + 2; pq++) {
        prev = trellis_node - TRELLIS_WIDTH + pq;

        for (q = min_quant; q < max_quant + 2; q++) {
            cur   = trellis_node + q;
            bits  = td->nodes[prev].bits + slice_bits[q];
            error = slice_score[q];
            if (bits > bits_limit)
                error = SCORE_LIMIT;

            if (td->nodes[prev].score < SCORE_LIMIT && error < SCORE_LIMIT)
                new_score = td->nodes[prev].score + error;
            else
                new_score = SCORE_LIMIT;
            if (td->nodes[cur].prev_node == -1 ||
                td->nodes[cur].score >= new_score) {

                td->nodes[cur].bits      = bits;
                td->nodes[cur].score     = new_score;
                td->nodes[cur].prev_node = prev;
            }
        }
    }

    error = td->nodes[trellis_node + min_quant].score;
    pq    = trellis_node + min_quant;
    for (q = min_quant + 1; q < max_quant + 2; q++) {
        if (td->nodes[trellis_node + q].score <= error) {
            error = td->nodes[trellis_node + q].score;
            pq    = trellis_node + q;
        }
    }

    return pq;
}

static int find_quant_and_encode_thread(AVCodecContext *avctx, void *arg,
                                        int jobnr, int threadnr)
{
    ProresKsContext *ks = avctx->priv_data;
    ProresContext *ctx = &ks->base;
    ProresThreadData *td = ctx->tdata + threadnr;
    ProresRowBuf *rb = ks->row_bufs + jobnr;
    int mbs_per_slice = ctx->mbs_per_slice;
    int x, y = jobnr, mb, q = 0;

    for (x = mb = 0; x < ctx->mb_width; x += mbs_per_slice, mb++) {
        while (ctx->mb_width - x < mbs_per_slice)
            mbs_per_slice >>= 1;
        q = find_slice_quant(avctx,
                             (mb + 1) * TRELLIS_WIDTH, x, y,
                             mbs_per_slice, td,
                             td->row_scan_blocks + (ptrdiff_t)mb * ks->slice_scan_elems);
    }

    for (x = ctx->slices_width - 1; x >= 0; x--) {
        ctx->slice_q[x + y * ctx->slices_width] = td->nodes[q].quant;
        q = td->nodes[q].prev_node;
    }

    rb->data_size = 0;
    mbs_per_slice = ctx->mbs_per_slice;
    for (x = mb = 0; x < ctx->mb_width; x += mbs_per_slice, mb++) {
        int sq = ctx->slice_q[mb + y * ctx->slices_width];
        int ret;
        while (ctx->mb_width - x < mbs_per_slice)
            mbs_per_slice >>= 1;
        ret = encode_slice_to_row(ks, td, rb,
                                  ks->row_slice_sizes + (ptrdiff_t)y * ctx->slices_width,
                                  td->row_scan_blocks + (ptrdiff_t)mb * ks->slice_scan_elems,
                                  mb, sq, mbs_per_slice);
        if (ret < 0)
            return ret;
    }

    return 0;
}

static int encode_row_force_quant_thread(AVCodecContext *avctx, void *arg,
                                         int jobnr, int threadnr)
{
    ProresKsContext *ks = avctx->priv_data;
    ProresContext *ctx = &ks->base;
    ProresThreadData *td = ctx->tdata + threadnr;
    ProresRowBuf *rb = ks->row_bufs + jobnr;
    int mbs_per_slice = ctx->mbs_per_slice;
    int x, y = jobnr, mb;

    rb->data_size = 0;
    for (x = mb = 0; x < ctx->mb_width; x += mbs_per_slice, mb++) {
        int ret;
        while (ctx->mb_width - x < mbs_per_slice)
            mbs_per_slice >>= 1;
        load_slice_planes(ks, avctx, x, y, mbs_per_slice, td, td->row_scan_blocks);
        ret = encode_slice_to_row(ks, td, rb,
                                  ks->row_slice_sizes + (ptrdiff_t)y * ctx->slices_width,
                                  td->row_scan_blocks,
                                  mb, ctx->force_quant, mbs_per_slice);
        if (ret < 0)
            return ret;
    }

    return 0;
}

static int encode_frame(AVCodecContext *avctx, AVPacket *pkt,
                        const AVFrame *pic, int *got_packet)
{
    ProresKsContext *ks = avctx->priv_data;
    ProresContext *ctx = &ks->base;
    uint8_t *orig_buf, *buf, *slice_sizes, *tmp;
    uint8_t *picture_size_pos;
    int y, mb;
    int frame_size, picture_size;
    int pkt_size, ret;
    int slice_size_upper_bound = ctx->slice_size_upper_bound;
    uint8_t frame_flags;

    ctx->pic = pic;
    pkt_size = ctx->frame_size_upper_bound + slice_size_upper_bound;

    if ((ret = ff_alloc_packet(avctx, pkt, pkt_size + FF_INPUT_BUFFER_MIN_SIZE)) < 0)
        return ret;

    orig_buf = pkt->data;

    // frame atom
    orig_buf += 4;                              // frame size
    bytestream_put_be32  (&orig_buf, FRAME_ID); // frame container ID
    buf = orig_buf;

    // frame header
    tmp = buf;
    buf += 2;                                   // frame header size will be stored here
    bytestream_put_be16  (&buf, ctx->chroma_factor != CFACTOR_Y422 || ctx->alpha_bits ? 1 : 0);
    bytestream_put_buffer(&buf, ctx->vendor, 4);
    bytestream_put_be16  (&buf, avctx->width);
    bytestream_put_be16  (&buf, avctx->height);

    frame_flags = ctx->chroma_factor << 6;
    if (avctx->flags & AV_CODEC_FLAG_INTERLACED_DCT)
        frame_flags |= (pic->flags & AV_FRAME_FLAG_TOP_FIELD_FIRST) ? 0x04 : 0x08;
    bytestream_put_byte  (&buf, frame_flags);

    bytestream_put_byte  (&buf, 0);             // reserved
    bytestream_put_byte  (&buf, pic->color_primaries);
    bytestream_put_byte  (&buf, pic->color_trc);
    bytestream_put_byte  (&buf, pic->colorspace);
    bytestream_put_byte  (&buf, ctx->alpha_bits >> 3);
    bytestream_put_byte  (&buf, 0);             // reserved
    if (ctx->quant_sel != QUANT_MAT_DEFAULT) {
        bytestream_put_byte  (&buf, 0x03);      // matrix flags - both matrices are present
        bytestream_put_buffer(&buf, ctx->quant_mat, 64);        // luma quantisation matrix
        bytestream_put_buffer(&buf, ctx->quant_chroma_mat, 64); // chroma quantisation matrix
    } else {
        bytestream_put_byte  (&buf, 0x00);      // matrix flags - default matrices are used
    }
    bytestream_put_be16  (&tmp, buf - orig_buf); // write back frame header size

    for (ctx->cur_picture_idx = 0;
         ctx->cur_picture_idx < ctx->pictures_per_frame;
         ctx->cur_picture_idx++) {
        if (ks->use_slice_mt) {
            int64_t pic_slices_bytes = 0;

            // Parallelize both trellis+FDCT and slice VLC encoding per MB row
            ret = avctx->execute2(avctx,
                                  ctx->force_quant ? encode_row_force_quant_thread
                                                   : find_quant_and_encode_thread,
                                  NULL, ks->job_rets, ctx->mb_height);
            if (ret < 0)
                return ret;
            for (y = 0; y < ctx->mb_height; y++) {
                if (ks->job_rets[y] < 0)
                    return ks->job_rets[y];
                pic_slices_bytes += ks->row_bufs[y].data_size;
            }

            {
                int64_t need_bytes = (buf - orig_buf) + 8 +
                                     (int64_t)ctx->slices_per_picture * 2 +
                                     pic_slices_bytes;
                if (ctx->cur_picture_idx + 1 < ctx->pictures_per_frame)
                    need_bytes += 8 + (int64_t)ctx->slices_per_picture * 2;
                if (need_bytes > pkt_size) {
                    uint8_t *start = pkt->data;
                    int64_t delta64 = need_bytes - pkt_size + slice_size_upper_bound;
                    int delta;
                    if (delta64 > INT_MAX - pkt_size)
                        return AVERROR(ENOMEM);
                    delta = (int)delta64;
                    ctx->frame_size_upper_bound += delta;
                    if (!ctx->warn) {
                        avpriv_request_sample(avctx,
                                              "Packet too small: is %i, needs %i. "
                                              "Correct allocation",
                                              pkt_size, delta);
                        ctx->warn = 1;
                    }
                    ret = av_grow_packet(pkt, delta);
                    if (ret < 0)
                        return ret;
                    pkt_size += delta;
                    orig_buf = pkt->data + (orig_buf - start);
                    buf      = pkt->data + (buf      - start);
                }
            }

            // picture header
            picture_size_pos = buf + 1;
            bytestream_put_byte  (&buf, 0x40);
            buf += 4;
            bytestream_put_be16  (&buf, ctx->slices_per_picture);
            bytestream_put_byte  (&buf, av_log2(ctx->mbs_per_slice) << 4);

            // seek table
            slice_sizes = buf;
            buf += ctx->slices_per_picture * 2;
            for (y = 0; y < ctx->mb_height; y++) {
                const uint16_t *ss = ks->row_slice_sizes + (ptrdiff_t)y * ctx->slices_width;
                for (mb = 0; mb < ctx->slices_width; mb++)
                    bytestream_put_be16(&slice_sizes, ss[mb]);
            }

            // copy parallel-encoded row slice payloads
            for (y = 0; y < ctx->mb_height; y++) {
                int rsize = ks->row_bufs[y].data_size;
                memcpy(buf, ks->row_bufs[y].data, rsize);
                buf += rsize;
            }
        } else {
            // 1T or Frame-MT: zero intermediate row_bufs, stream L2-hot rows directly into pkt->data
            ProresThreadData *td = ctx->tdata;
            int max_slice_size = (ctx->frame_size_upper_bound - 200) /
                                 (ctx->pictures_per_frame * ctx->slices_per_picture + 1);

            picture_size_pos = buf + 1;
            bytestream_put_byte  (&buf, 0x40);
            buf += 4;
            bytestream_put_be16  (&buf, ctx->slices_per_picture);
            bytestream_put_byte  (&buf, av_log2(ctx->mbs_per_slice) << 4);

            slice_sizes = buf;
            buf += ctx->slices_per_picture * 2;

            for (y = 0; y < ctx->mb_height; y++) {
                int mbs_per_slice = ctx->mbs_per_slice;
                int x, q = 0;

                if (!ctx->force_quant) {
                    for (x = mb = 0; x < ctx->mb_width; x += mbs_per_slice, mb++) {
                        while (ctx->mb_width - x < mbs_per_slice)
                            mbs_per_slice >>= 1;
                        q = find_slice_quant(avctx,
                                             (mb + 1) * TRELLIS_WIDTH, x, y,
                                             mbs_per_slice, td,
                                             td->row_scan_blocks + (ptrdiff_t)mb * ks->slice_scan_elems);
                    }
                    for (x = ctx->slices_width - 1; x >= 0; x--) {
                        ctx->slice_q[x + y * ctx->slices_width] = td->nodes[q].quant;
                        q = td->nodes[q].prev_node;
                    }
                }

                mbs_per_slice = ctx->mbs_per_slice;
                for (x = mb = 0; x < ctx->mb_width; x += mbs_per_slice, mb++) {
                    int sq = ctx->force_quant ? ctx->force_quant
                                              : ctx->slice_q[mb + y * ctx->slices_width];
                    const int16_t *slice_scan;
                    int slice_size;

                    while (ctx->mb_width - x < mbs_per_slice)
                        mbs_per_slice >>= 1;

                    if (pkt_size - (buf - orig_buf) < slice_size_upper_bound + 64) {
                        uint8_t *start = pkt->data;
                        int delta = 200 + (ctx->pictures_per_frame *
                                    ctx->slices_per_picture + 1) *
                                    max_slice_size - pkt_size;
                        delta = FFMAX(delta, slice_size_upper_bound + 64);
                        ctx->frame_size_upper_bound += delta;
                        if (!ctx->warn) {
                            avpriv_request_sample(avctx,
                                                  "Packet too small: is %i, needs %i. "
                                                  "Correct allocation",
                                                  pkt_size, delta);
                            ctx->warn = 1;
                        }
                        ret = av_grow_packet(pkt, delta);
                        if (ret < 0)
                            return ret;
                        pkt_size += delta;
                        orig_buf         = pkt->data + (orig_buf         - start);
                        buf              = pkt->data + (buf              - start);
                        picture_size_pos = pkt->data + (picture_size_pos - start);
                        slice_sizes      = pkt->data + (slice_sizes      - start);
                    }

                    if (ctx->force_quant) {
                        load_slice_planes(ks, avctx, x, y, mbs_per_slice, td, td->row_scan_blocks);
                        slice_scan = td->row_scan_blocks;
                    } else {
                        slice_scan = td->row_scan_blocks + (ptrdiff_t)mb * ks->slice_scan_elems;
                    }

                    slice_size = encode_slice_into_buf(ks, td, buf,
                                                       pkt_size - (int)(buf - orig_buf),
                                                       slice_scan, sq, mbs_per_slice);
                    bytestream_put_be16(&slice_sizes, slice_size);
                    buf += slice_size;
                    if (max_slice_size < slice_size)
                        max_slice_size = slice_size;
                }
            }
        }

        picture_size = buf - (picture_size_pos - 1);
        bytestream_put_be32(&picture_size_pos, picture_size);
    }

    orig_buf -= 8;
    frame_size = buf - orig_buf;
    bytestream_put_be32(&orig_buf, frame_size);

    pkt->size   = frame_size;
    *got_packet = 1;

    return 0;
}

static av_cold int encode_close(AVCodecContext *avctx)
{
    ProresKsContext *ks = avctx->priv_data;
    ProresContext *ctx = &ks->base;
    int i;

    if (ctx->tdata) {
        for (i = 0; i < ks->num_tdata; i++) {
            av_freep(&ctx->tdata[i].nodes);
            av_freep(&ctx->tdata[i].row_scan_blocks);
        }
    }
    av_freep(&ctx->tdata);
    av_freep(&ctx->slice_q);

    if (ks->row_bufs) {
        for (i = 0; i < ctx->mb_height; i++)
            av_freep(&ks->row_bufs[i].data);
    }
    av_freep(&ks->row_bufs);
    av_freep(&ks->row_slice_sizes);
    av_freep(&ks->job_rets);

    return 0;
}

static void prores_fdct(FDCTDSPContext *fdsp, const uint16_t *src,
                        ptrdiff_t linesize, int16_t *block)
{
    int x, y;
    const uint16_t *tsrc = src;

    for (y = 0; y < 8; y++) {
        for (x = 0; x < 8; x++)
            block[y * 8 + x] = tsrc[x];
        tsrc += linesize >> 1;
    }
    fdsp->fdct(block);
}

static av_cold int encode_init(AVCodecContext *avctx)
{
    ProresKsContext *ks = avctx->priv_data;
    ProresContext *ctx = &ks->base;
    int err = 0, i, j, min_quant, max_quant;
    int chroma_blocks_per_mb, row_init_alloc, slices_per_td;

    err = ff_prores_kostya_encode_init(avctx, ctx, avctx->pix_fmt);
    if (err < 0)
        return err;

    ctx->fdct = prores_fdct;
    ff_fdctdsp_init(&ctx->fdsp, avctx);
    ff_proresencdsp_init(&ks->dsp);

    ks->inv_scan = (ctx->scantable == ff_prores_interlaced_scan)
                   ? ff_prores_interlaced_inv_scan
                   : ff_prores_progressive_inv_scan;

    chroma_blocks_per_mb = (ctx->chroma_factor == CFACTOR_Y444) ? 4 : 2;
    ks->plane_off[0] = 0;
    ks->plane_off[1] = 64 * 4 * ctx->mbs_per_slice;
    ks->plane_off[2] = ks->plane_off[1] + 64 * chroma_blocks_per_mb * ctx->mbs_per_slice;
    ks->plane_off[3] = ks->plane_off[2] + 64 * chroma_blocks_per_mb * ctx->mbs_per_slice;
    ks->slice_scan_elems = ks->plane_off[3] +
                           (ctx->alpha_bits ? 256 * ctx->mbs_per_slice : 0);

    if (!ctx->force_quant) {
        min_quant = ctx->profile_info->min_quant;
        max_quant = ctx->profile_info->max_quant;

        for (i = min_quant; i < MAX_STORED_Q; i++) {
            ff_prores_init_quant_param(&ks->qparam[i], ctx->quant_mat, i,
                                       ctx->scantable);
            ff_prores_init_quant_param(&ks->qparam_chroma[i],
                                       ctx->quant_chroma_mat, i,
                                       ctx->scantable);
        }

        ctx->slice_q = av_malloc_array(ctx->slices_per_picture, sizeof(*ctx->slice_q));
        if (!ctx->slice_q)
            return AVERROR(ENOMEM);
    } else {
        ff_prores_init_quant_param(&ks->qparam[0], ctx->quant_mat,
                                   ctx->force_quant, ctx->scantable);
        ff_prores_init_quant_param(&ks->qparam_chroma[0], ctx->quant_chroma_mat,
                                   ctx->force_quant, ctx->scantable);
    }

    ks->use_slice_mt = !!(avctx->active_thread_type & FF_THREAD_SLICE) &&
                       avctx->thread_count > 1;
    ks->num_tdata = ks->use_slice_mt ? avctx->thread_count : 1;
    ctx->tdata = av_calloc(ks->num_tdata, sizeof(*ctx->tdata));
    if (!ctx->tdata)
        return AVERROR(ENOMEM);

    slices_per_td = ctx->force_quant ? 1 : ctx->slices_width;
    for (j = 0; j < ks->num_tdata; j++) {
        ctx->tdata[j].row_scan_blocks = av_malloc_array(slices_per_td,
                                                        ks->slice_scan_elems * sizeof(int16_t));
        if (!ctx->tdata[j].row_scan_blocks)
            return AVERROR(ENOMEM);

        if (!ctx->force_quant) {
            min_quant = ctx->profile_info->min_quant;
            max_quant = ctx->profile_info->max_quant;
            ctx->tdata[j].nodes = av_malloc_array(ctx->slices_width + 1,
                                                  TRELLIS_WIDTH * sizeof(*ctx->tdata->nodes));
            if (!ctx->tdata[j].nodes)
                return AVERROR(ENOMEM);
            for (i = min_quant; i < max_quant + 2; i++) {
                ctx->tdata[j].nodes[i].prev_node = -1;
                ctx->tdata[j].nodes[i].bits      = 0;
                ctx->tdata[j].nodes[i].score     = 0;
            }
        }
    }

    if (ks->use_slice_mt) {
        ks->row_bufs        = av_calloc(ctx->mb_height, sizeof(*ks->row_bufs));
        ks->row_slice_sizes = av_malloc_array(ctx->slices_per_picture,
                                              sizeof(*ks->row_slice_sizes));
        ks->job_rets        = av_calloc(ctx->mb_height, sizeof(*ks->job_rets));
        if (!ks->row_bufs || !ks->row_slice_sizes || !ks->job_rets)
            return AVERROR(ENOMEM);

        row_init_alloc = ctx->slices_width *
                         (2 * ctx->num_planes + (ctx->mbs_per_slice * ctx->bits_per_mb) / 8 + 16) +
                         ctx->slice_size_upper_bound + 128;
        for (i = 0; i < ctx->mb_height; i++) {
            ks->row_bufs[i].data = av_malloc(row_init_alloc);
            if (!ks->row_bufs[i].data)
                return AVERROR(ENOMEM);
            ks->row_bufs[i].alloc_size = row_init_alloc;
        }
    }

    return 0;
}

#define OFFSET(x) offsetof(ProresContext, x)
#define VE     AV_OPT_FLAG_VIDEO_PARAM | AV_OPT_FLAG_ENCODING_PARAM

static const AVOption options[] = {
    { "mbs_per_slice", "macroblocks per slice", OFFSET(mbs_per_slice),
        AV_OPT_TYPE_INT, { .i64 = 8 }, 1, MAX_MBS_PER_SLICE, VE },
    { "profile",       NULL, OFFSET(profile), AV_OPT_TYPE_INT,
        { .i64 = PRORES_PROFILE_AUTO },
        PRORES_PROFILE_AUTO, PRORES_PROFILE_4444XQ, VE, .unit = "profile" },
    { "auto",         NULL, 0, AV_OPT_TYPE_CONST, { .i64 = PRORES_PROFILE_AUTO },
        0, 0, VE, .unit = "profile" },
    { "proxy",         NULL, 0, AV_OPT_TYPE_CONST, { .i64 = PRORES_PROFILE_PROXY },
        0, 0, VE, .unit = "profile" },
    { "lt",            NULL, 0, AV_OPT_TYPE_CONST, { .i64 = PRORES_PROFILE_LT },
        0, 0, VE, .unit = "profile" },
    { "standard",      NULL, 0, AV_OPT_TYPE_CONST, { .i64 = PRORES_PROFILE_STANDARD },
        0, 0, VE, .unit = "profile" },
    { "hq",            NULL, 0, AV_OPT_TYPE_CONST, { .i64 = PRORES_PROFILE_HQ },
        0, 0, VE, .unit = "profile" },
    { "4444",          NULL, 0, AV_OPT_TYPE_CONST, { .i64 = PRORES_PROFILE_4444 },
        0, 0, VE, .unit = "profile" },
    { "4444xq",        NULL, 0, AV_OPT_TYPE_CONST, { .i64 = PRORES_PROFILE_4444XQ },
        0, 0, VE, .unit = "profile" },
    { "vendor", "vendor ID", OFFSET(vendor),
        AV_OPT_TYPE_STRING, { .str = "Lavc" }, 0, 0, VE },
    { "bits_per_mb", "desired bits per macroblock", OFFSET(bits_per_mb),
        AV_OPT_TYPE_INT, { .i64 = 0 }, 0, 8192, VE },
    { "quant_mat", "quantiser matrix", OFFSET(quant_sel), AV_OPT_TYPE_INT,
        { .i64 = -1 }, -1, QUANT_MAT_DEFAULT, VE, .unit = "quant_mat" },
    { "auto",          NULL, 0, AV_OPT_TYPE_CONST, { .i64 = -1 },
        0, 0, VE, .unit = "quant_mat" },
    { "proxy",         NULL, 0, AV_OPT_TYPE_CONST, { .i64 = QUANT_MAT_PROXY },
        0, 0, VE, .unit = "quant_mat" },
    { "lt",            NULL, 0, AV_OPT_TYPE_CONST, { .i64 = QUANT_MAT_LT },
        0, 0, VE, .unit = "quant_mat" },
    { "standard",      NULL, 0, AV_OPT_TYPE_CONST, { .i64 = QUANT_MAT_STANDARD },
        0, 0, VE, .unit = "quant_mat" },
    { "hq",            NULL, 0, AV_OPT_TYPE_CONST, { .i64 = QUANT_MAT_HQ },
        0, 0, VE, .unit = "quant_mat" },
    { "default",       NULL, 0, AV_OPT_TYPE_CONST, { .i64 = QUANT_MAT_DEFAULT },
        0, 0, VE, .unit = "quant_mat" },
    { "alpha_bits", "bits for alpha plane", OFFSET(alpha_bits), AV_OPT_TYPE_INT,
        { .i64 = 16 }, 0, 16, VE },
    { NULL }
};

static const AVClass proresenc_class = {
    .class_name = "ProRes encoder",
    .item_name  = av_default_item_name,
    .option     = options,
    .version    = LIBAVUTIL_VERSION_INT,
};

const FFCodec ff_prores_ks_encoder = {
    .p.name         = "prores_ks",
    CODEC_LONG_NAME("Apple ProRes (iCodec Pro)"),
    .p.type         = AVMEDIA_TYPE_VIDEO,
    .p.id           = AV_CODEC_ID_PRORES,
    .priv_data_size = sizeof(ProresKsContext),
    .init           = encode_init,
    .close          = encode_close,
    FF_CODEC_ENCODE_CB(encode_frame),
    .p.capabilities = AV_CODEC_CAP_SLICE_THREADS | AV_CODEC_CAP_FRAME_THREADS |
                      AV_CODEC_CAP_ENCODER_REORDERED_OPAQUE,
    CODEC_PIXFMTS(AV_PIX_FMT_YUV422P10, AV_PIX_FMT_YUV444P10, AV_PIX_FMT_YUVA444P10),
    .color_ranges   = AVCOL_RANGE_MPEG,
    .p.priv_class   = &proresenc_class,
    .p.profiles     = NULL_IF_CONFIG_SMALL(ff_prores_profiles),
    .caps_internal  = FF_CODEC_CAP_INIT_CLEANUP,
};
