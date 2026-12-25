/*
 * JPEG2000 image encoder
 * Copyright (c) 2007 Kamil Nowosad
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
 *
 * **********************************************************************************************************************
 *
 *
 *
 * This source code incorporates work covered by the following copyright and
 * permission notice:
 *
 * Copyright (c) 2002-2007, Communications and Remote Sensing Laboratory, Universite catholique de Louvain (UCL), Belgium
 * Copyright (c) 2002-2007, Professor Benoit Macq
 * Copyright (c) 2001-2003, David Janssens
 * Copyright (c) 2002-2003, Yannick Verschueren
 * Copyright (c) 2003-2007, Francois-Olivier Devaux and Antonin Descampe
 * Copyright (c) 2005, Herve Drolon, FreeImage Team
 * Copyright (c) 2007, Callum Lerwick <seg@haxxed.com>
 * Copyright (c) 2020, Gautam Ramakrishnan <gautamramk@gmail.com>
 * All rights reserved.
 *
 * Redistribution and use in source and binary forms, with or without
 * modification, are permitted provided that the following conditions
 * are met:
 * 1. Redistributions of source code must retain the above copyright
 *    notice, this list of conditions and the following disclaimer.
 * 2. Redistributions in binary form must reproduce the above copyright
 *    notice, this list of conditions and the following disclaimer in the
 *    documentation and/or other materials provided with the distribution.
 *
 * THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS `AS IS'
 * AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
 * IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE
 * ARE DISCLAIMED.  IN NO EVENT SHALL THE COPYRIGHT OWNER OR CONTRIBUTORS BE
 * LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR
 * CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF
 * SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS
 * INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN
 * CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE)
 * ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE
 * POSSIBILITY OF SUCH DAMAGE.
 */


/**
 * JPEG2000 image encoder
 * @file
 * @author Kamil Nowosad
 */

#include <float.h>
#include "avcodec.h"
#include "codec_internal.h"
#include "encode.h"
#include "bytestream.h"
#include "jpeg2000.h"
#include "jpeg2000dsp.h"
#include "version.h"
#include "libavutil/attributes.h"
#include "libavutil/common.h"
#include "libavutil/mem.h"
#include "libavutil/mem_internal.h"
#include "libavutil/pixdesc.h"
#include "libavutil/opt.h"
#include "libavutil/intreadwrite.h"
#include "libavutil/avstring.h"
#include "libavutil/thread.h"

#define NMSEDEC_BITS 7
#define NMSEDEC_FRACBITS (NMSEDEC_BITS-1)
#define WMSEDEC_SHIFT 13 ///< must be >= 13
#define LAMBDA_SCALE (100000000LL << (WMSEDEC_SHIFT - 13))

#define CODEC_JP2 1
#define CODEC_J2K 0

static int lut_nmsedec_ref [1<<NMSEDEC_BITS],
           lut_nmsedec_ref0[1<<NMSEDEC_BITS],
           lut_nmsedec_sig [1<<NMSEDEC_BITS],
           lut_nmsedec_sig0[1<<NMSEDEC_BITS];

static uint32_t mqc_enc_lut[2 * 47];
static uint8_t  sigctx_by_band[4][256];
static uint8_t  sgn_ctx_lut[256];
static uint8_t  mqc_init_cx[19];

static const int dwt_norms[2][4][10] = { // [dwt_type][band][rlevel] (multiplied by 10000)
    {{10000, 19650, 41770,  84030, 169000, 338400,  676900, 1353000, 2706000, 5409000},
     {20220, 39890, 83550, 170400, 342700, 686300, 1373000, 2746000, 5490000},
     {20220, 39890, 83550, 170400, 342700, 686300, 1373000, 2746000, 5490000},
     {20800, 38650, 83070, 171800, 347100, 695900, 1393000, 2786000, 5572000}},

    {{10000, 15000, 27500, 53750, 106800, 213400, 426700, 853300, 1707000, 3413000},
     {10380, 15920, 29190, 57030, 113300, 226400, 452500, 904800, 1809000},
     {10380, 15920, 29190, 57030, 113300, 226400, 452500, 904800, 1809000},
     { 7186,  9218, 15860, 30430,  60190, 120100, 240000, 479700,  959300}}
};

#define J2K_SLAB_SIZE (1024 * 1024)

typedef struct J2kSlabChunk {
    uint8_t *data;
    size_t   size;
} J2kSlabChunk;

typedef struct J2kSlabArena {
    J2kSlabChunk *chunks;
    int           nb_chunks;
    int           cap_chunks;
    int           cur_chunk;
    size_t        cur_off;
} J2kSlabArena;

typedef struct J2kEncWorker {
    Jpeg2000T1Context t1;
    DECLARE_ALIGNED(64, int32_t, col_or[16 * FF_J2K_COL_OR_STRIDE]);
    uint8_t           mqc_buf[1 + 8192];
    Jpeg2000Pass      passes_buf[JPEG2000_MAX_PASSES];
    J2kSlabArena      arena;
    int               error;
} J2kEncWorker;

typedef struct J2kCblkTask {
    Jpeg2000Component *comp;
    Jpeg2000Cblk      *cblk;
    int32_t            multiplier;
    uint16_t           xx0;
    uint16_t           yy0;
    uint8_t            w;
    uint8_t            h;
    uint8_t            bandpos;
} J2kCblkTask;

typedef struct {
    Jpeg2000Component *comp;
    double *layer_rates;
    int task_start;
    int task_count;
} Jpeg2000Tile;

typedef struct {
    AVClass *class;
    AVCodecContext *avctx;
    const AVFrame *picture;

    int width, height; ///< image width and height
    uint8_t cbps[4]; ///< bits per sample in particular components
    uint8_t comp_remap[4];
    int chroma_shift[2];
    uint8_t planar;
    int ncomponents;
    int tile_width, tile_height; ///< tile size
    int numXtiles, numYtiles;

    uint8_t *buf_start;
    uint8_t *buf;
    uint8_t *buf_end;
    int bit_index;

    uint64_t lambda;

    Jpeg2000CodingStyle codsty;
    Jpeg2000QuantStyle  qntsty;
    Jpeg2000DSPContext  dsp;

    Jpeg2000Tile *tile;
    J2kEncWorker *workers;
    int           nb_workers;
    J2kCblkTask  *cblk_tasks;
    int           nb_cblk_tasks;
    int           cblk_chunk;
    int layer_rates[100];
    uint8_t compression_rate_enc; ///< Is compression done using compression ratio?

    int format;
    int pred;
    int sop;
    int eph;
    int prog;
    int nlayers;
    char *lr_str;
} Jpeg2000EncoderContext;

static void j2k_arena_reset(J2kSlabArena *a)
{
    a->cur_chunk = 0;
    a->cur_off   = 0;
}

static av_noinline uint8_t *j2k_arena_alloc_slow(J2kSlabArena *a, size_t size)
{
    size_t alloc_sz;
    uint8_t *buf;

    if (a->cur_chunk < a->nb_chunks) {
        a->cur_chunk++;
        a->cur_off = 0;
        while (a->cur_chunk < a->nb_chunks) {
            J2kSlabChunk *ch = &a->chunks[a->cur_chunk];
            if (ch->size >= size) {
                a->cur_off = size;
                return ch->data;
            }
            a->cur_chunk++;
        }
    }

    if (a->nb_chunks == a->cap_chunks) {
        int new_cap = a->cap_chunks ? a->cap_chunks * 2 : 8;
        J2kSlabChunk *nc = av_realloc_array(a->chunks, new_cap, sizeof(*nc));
        if (!nc)
            return NULL;
        a->chunks     = nc;
        a->cap_chunks = new_cap;
    }

    alloc_sz = FFMAX((size_t)J2K_SLAB_SIZE, size);
    buf = av_malloc(alloc_sz);
    if (!buf)
        return NULL;
    a->chunks[a->nb_chunks].data = buf;
    a->chunks[a->nb_chunks].size = alloc_sz;
    a->cur_chunk = a->nb_chunks;
    a->nb_chunks++;
    a->cur_off = size;
    return buf;
}

static av_always_inline uint8_t *j2k_arena_alloc(J2kSlabArena *a, size_t size)
{
    size = FFALIGN(size, 8);
    if (a->cur_chunk < a->nb_chunks) {
        J2kSlabChunk *ch = &a->chunks[a->cur_chunk];
        if (ch->size - a->cur_off >= size) {
            uint8_t *ptr = ch->data + a->cur_off;
            a->cur_off += size;
            return ptr;
        }
    }
    return j2k_arena_alloc_slow(a, size);
}

static void j2k_arena_free(J2kSlabArena *a)
{
    for (int i = 0; i < a->nb_chunks; i++)
        av_freep(&a->chunks[i].data);
    av_freep(&a->chunks);
    a->nb_chunks  = 0;
    a->cap_chunks = 0;
    a->cur_chunk  = 0;
    a->cur_off    = 0;
}


/* bitstream routines */

/** put n times val bit */
static av_always_inline void put_bits(Jpeg2000EncoderContext *s, int val, int n)
{
    uint8_t *buf = s->buf;
    int bit_index = s->bit_index;
    unsigned int cur = *buf;

    if (val) {
        while (n-- > 0) {
            if (bit_index == 8) {
                *buf = (uint8_t)cur;
                bit_index = (cur == 0xff);
                buf++;
                cur = 0;
            }
            cur |= 128u >> bit_index++;
        }
    } else {
        while (n > 0) {
            int rem = 8 - bit_index;
            if (n <= rem) {
                bit_index += n;
                break;
            }
            n -= rem;
            *buf = (uint8_t)cur;
            bit_index = (cur == 0xff);
            buf++;
            cur = 0;
        }
    }
    *buf = (uint8_t)cur;
    s->buf = buf;
    s->bit_index = bit_index;
}

/** put n least significant bits of a number num */
static av_always_inline void put_num(Jpeg2000EncoderContext *s, int num, int n)
{
    uint8_t *buf = s->buf;
    int bit_index = s->bit_index;
    unsigned int cur = *buf;

    while (n > 0) {
        if (bit_index == 8) {
            *buf = (uint8_t)cur;
            bit_index = (cur == 0xff);
            buf++;
            cur = 0;
        }
        {
            int rem = 8 - bit_index;
            int take = n < rem ? n : rem;
            n -= take;
            cur |= ((unsigned int)(num >> n) & ((1u << take) - 1u)) << (rem - take);
            bit_index += take;
        }
    }
    *buf = (uint8_t)cur;
    s->buf = buf;
    s->bit_index = bit_index;
}

/** flush the bitstream */
static void j2k_flush(Jpeg2000EncoderContext *s)
{
    if (s->bit_index){
        s->bit_index = 0;
        if (*s->buf == 0xff)
            *(++s->buf) = 0;
        s->buf++;
    }
}

/* tag tree routines */

/** code the value stored in node */
static void tag_tree_code(Jpeg2000EncoderContext *s, Jpeg2000TgtNode *node, int threshold)
{
    Jpeg2000TgtNode *stack[30];
    int sp = -1, curval = 0;

    while(node->parent){
        stack[++sp] = node;
        node = node->parent;
    }

    while (1) {
        if (curval > node->temp_val)
            node->temp_val = curval;
        else {
            curval = node->temp_val;
        }

        if (node->val >= threshold) {
            put_bits(s, 0, threshold - curval);
            curval = threshold;
        } else {
            put_bits(s, 0, node->val - curval);
            curval = node->val;
            if (!node->vis) {
                put_bits(s, 1, 1);
                node->vis = 1;
            }
        }

        node->temp_val = curval;
        if (sp < 0)
            break;
        node = stack[sp--];
    }
}

/** update the value in node */
static void tag_tree_update(Jpeg2000TgtNode *node)
{
    while (node->parent){
        if (node->parent->val <= node->val)
            break;
        node->parent->val = node->val;
        node = node->parent;
    }
}

static int put_siz(Jpeg2000EncoderContext *s)
{
    int i;

    if (s->buf_end - s->buf < 40 + 3 * s->ncomponents)
        return -1;

    bytestream_put_be16(&s->buf, JPEG2000_SIZ);
    bytestream_put_be16(&s->buf, 38 + 3 * s->ncomponents); // Lsiz
    bytestream_put_be16(&s->buf, 0); // Rsiz
    bytestream_put_be32(&s->buf, s->width); // width
    bytestream_put_be32(&s->buf, s->height); // height
    bytestream_put_be32(&s->buf, 0); // X0Siz
    bytestream_put_be32(&s->buf, 0); // Y0Siz

    bytestream_put_be32(&s->buf, s->tile_width); // XTSiz
    bytestream_put_be32(&s->buf, s->tile_height); // YTSiz
    bytestream_put_be32(&s->buf, 0); // XT0Siz
    bytestream_put_be32(&s->buf, 0); // YT0Siz
    bytestream_put_be16(&s->buf, s->ncomponents); // CSiz

    for (i = 0; i < s->ncomponents; i++){ // Ssiz_i XRsiz_i, YRsiz_i
        bytestream_put_byte(&s->buf, s->cbps[i] - 1);
        bytestream_put_byte(&s->buf, (i+1&2)?1<<s->chroma_shift[0]:1);
        bytestream_put_byte(&s->buf, (i+1&2)?1<<s->chroma_shift[1]:1);
    }
    return 0;
}

static int put_cod(Jpeg2000EncoderContext *s)
{
    Jpeg2000CodingStyle *codsty = &s->codsty;
    uint8_t scod = 0;

    if (s->buf_end - s->buf < 14)
        return -1;

    bytestream_put_be16(&s->buf, JPEG2000_COD);
    bytestream_put_be16(&s->buf, 12); // Lcod
    if (s->sop)
        scod |= JPEG2000_CSTY_SOP;
    if (s->eph)
        scod |= JPEG2000_CSTY_EPH;
    bytestream_put_byte(&s->buf, scod);  // Scod
    // SGcod
    bytestream_put_byte(&s->buf, s->prog); // progression level
    bytestream_put_be16(&s->buf, s->nlayers); // num of layers
    bytestream_put_byte(&s->buf, 0); // unspecified
    // SPcod
    bytestream_put_byte(&s->buf, codsty->nreslevels - 1); // num of decomp. levels
    bytestream_put_byte(&s->buf, codsty->log2_cblk_width-2); // cblk width
    bytestream_put_byte(&s->buf, codsty->log2_cblk_height-2); // cblk height
    bytestream_put_byte(&s->buf, 0); // cblk style
    bytestream_put_byte(&s->buf, codsty->transform == FF_DWT53); // transformation
    return 0;
}

static int put_qcd(Jpeg2000EncoderContext *s, int compno)
{
    int i, size;
    Jpeg2000CodingStyle *codsty = &s->codsty;
    Jpeg2000QuantStyle  *qntsty = &s->qntsty;

    if (qntsty->quantsty == JPEG2000_QSTY_NONE)
        size = 4 + 3 * (codsty->nreslevels-1);
    else // QSTY_SE
        size = 5 + 6 * (codsty->nreslevels-1);

    if (s->buf_end - s->buf < size + 2)
        return -1;

    bytestream_put_be16(&s->buf, JPEG2000_QCD);
    bytestream_put_be16(&s->buf, size);  // LQcd
    bytestream_put_byte(&s->buf, (qntsty->nguardbits << 5) | qntsty->quantsty);  // Sqcd
    if (qntsty->quantsty == JPEG2000_QSTY_NONE)
        for (i = 0; i < codsty->nreslevels * 3 - 2; i++)
            bytestream_put_byte(&s->buf, qntsty->expn[i] << 3);
    else // QSTY_SE
        for (i = 0; i < codsty->nreslevels * 3 - 2; i++)
            bytestream_put_be16(&s->buf, (qntsty->expn[i] << 11) | qntsty->mant[i]);
    return 0;
}

static int put_com(Jpeg2000EncoderContext *s, int compno)
{
    int size = 4 + strlen(LIBAVCODEC_IDENT);

    if (s->avctx->flags & AV_CODEC_FLAG_BITEXACT)
        return 0;

    if (s->buf_end - s->buf < size + 2)
        return -1;

    bytestream_put_be16(&s->buf, JPEG2000_COM);
    bytestream_put_be16(&s->buf, size);
    bytestream_put_be16(&s->buf, 1); // General use (ISO/IEC 8859-15 (Latin) values)

    bytestream_put_buffer(&s->buf, LIBAVCODEC_IDENT, strlen(LIBAVCODEC_IDENT));

    return 0;
}

static uint8_t *put_sot(Jpeg2000EncoderContext *s, int tileno)
{
    uint8_t *psotptr;

    if (s->buf_end - s->buf < 12)
        return NULL;

    bytestream_put_be16(&s->buf, JPEG2000_SOT);
    bytestream_put_be16(&s->buf, 10); // Lsot
    bytestream_put_be16(&s->buf, tileno); // Isot

    psotptr = s->buf;
    bytestream_put_be32(&s->buf, 0); // Psot (filled in later)

    bytestream_put_byte(&s->buf, 0); // TPsot
    bytestream_put_byte(&s->buf, 1); // TNsot
    return psotptr;
}

static void compute_rates(Jpeg2000EncoderContext* s)
{
    int i, j;
    int layno, compno;
    for (i = 0; i < s->numYtiles; i++) {
        for (j = 0; j < s->numXtiles; j++) {
            Jpeg2000Tile *tile = &s->tile[s->numXtiles * i + j];
            for (compno = 0; compno < s->ncomponents; compno++) {
                int tilew = tile->comp[compno].coord[0][1] - tile->comp[compno].coord[0][0];
                int tileh = tile->comp[compno].coord[1][1] - tile->comp[compno].coord[1][0];
                int scale = ((compno+1&2)?1 << s->chroma_shift[0]:1) * ((compno+1&2)?1 << s->chroma_shift[1]:1);
                for (layno = 0; layno < s->nlayers; layno++) {
                    if (s->layer_rates[layno] > 0) {
                        tile->layer_rates[layno] += (double)(tilew * tileh) * s->ncomponents * s->cbps[compno] /
                                                    (double)(s->layer_rates[layno] * 8 * scale);
                    } else {
                        tile->layer_rates[layno] = 0.0;
                    }
                }
            }
        }
    }

}

/**
 * compute the sizes of tiles, resolution levels, bands, etc.
 * allocate memory for them
 * divide the input image into tile-components
 */
static int init_tiles(Jpeg2000EncoderContext *s)
{
    int tileno, tilex, tiley, compno;
    Jpeg2000CodingStyle *codsty = &s->codsty;
    Jpeg2000QuantStyle  *qntsty = &s->qntsty;

    s->numXtiles = ff_jpeg2000_ceildiv(s->width, s->tile_width);
    s->numYtiles = ff_jpeg2000_ceildiv(s->height, s->tile_height);

    s->tile = av_calloc(s->numXtiles, s->numYtiles * sizeof(Jpeg2000Tile));
    if (!s->tile)
        return AVERROR(ENOMEM);
    for (tileno = 0, tiley = 0; tiley < s->numYtiles; tiley++)
        for (tilex = 0; tilex < s->numXtiles; tilex++, tileno++){
            Jpeg2000Tile *tile = s->tile + tileno;

            tile->comp = av_calloc(s->ncomponents, sizeof(*tile->comp));
            if (!tile->comp)
                return AVERROR(ENOMEM);

            tile->layer_rates = av_calloc(s->nlayers, sizeof(*tile->layer_rates));
            if (!tile->layer_rates)
                return AVERROR(ENOMEM);

            for (compno = 0; compno < s->ncomponents; compno++){
                Jpeg2000Component *comp = tile->comp + compno;
                int ret, i, j;

                comp->coord[0][0] = comp->coord_o[0][0] = tilex * s->tile_width;
                comp->coord[0][1] = comp->coord_o[0][1] = FFMIN((tilex+1)*s->tile_width, s->width);
                comp->coord[1][0] = comp->coord_o[1][0] = tiley * s->tile_height;
                comp->coord[1][1] = comp->coord_o[1][1] = FFMIN((tiley+1)*s->tile_height, s->height);
                if (compno + 1 & 2)
                    for (i = 0; i < 2; i++)
                        for (j = 0; j < 2; j++)
                            comp->coord[i][j] = comp->coord_o[i][j] = ff_jpeg2000_ceildivpow2(comp->coord[i][j], s->chroma_shift[i]);

                if ((ret = ff_jpeg2000_init_component(comp,
                                                codsty,
                                                qntsty,
                                                s->cbps[compno],
                                                (compno+1&2)?1<<s->chroma_shift[0]:1,
                                                (compno+1&2)?1<<s->chroma_shift[1]:1,
                                                s->avctx
                                               )) < 0)
                    return ret;
            }
        }
    compute_rates(s);

    /* Precompute flat codeblock task descriptors for all tiles/components */
    {
        int nb_tiles = s->numXtiles * s->numYtiles;
        int total_tasks = 0, task_idx = 0;

        for (tileno = 0; tileno < nb_tiles; tileno++) {
            Jpeg2000Tile *tile = s->tile + tileno;
            for (compno = 0; compno < s->ncomponents; compno++) {
                Jpeg2000Component *comp = tile->comp + compno;
                for (int reslevelno = 0; reslevelno < codsty->nreslevels; reslevelno++) {
                    Jpeg2000ResLevel *reslevel = comp->reslevel + reslevelno;
                    for (int bandno = 0; bandno < reslevel->nbands; bandno++) {
                        Jpeg2000Band *band = reslevel->band + bandno;
                        Jpeg2000Prec *prec = band->prec;
                        if (band->coord[0][0] == band->coord[0][1] ||
                            band->coord[1][0] == band->coord[1][1])
                            continue;
                        total_tasks += prec->nb_codeblocks_width * prec->nb_codeblocks_height;
                    }
                }
            }
        }

        s->nb_cblk_tasks = total_tasks;
        if (total_tasks > 0) {
            s->cblk_tasks = av_malloc_array(total_tasks, sizeof(*s->cblk_tasks));
            if (!s->cblk_tasks)
                return AVERROR(ENOMEM);
        }

        for (tileno = 0; tileno < nb_tiles; tileno++) {
            Jpeg2000Tile *tile = s->tile + tileno;
            tile->task_start = task_idx;
            for (compno = 0; compno < s->ncomponents; compno++) {
                Jpeg2000Component *comp = tile->comp + compno;
                for (int reslevelno = 0; reslevelno < codsty->nreslevels; reslevelno++) {
                    Jpeg2000ResLevel *reslevel = comp->reslevel + reslevelno;
                    for (int bandno = 0; bandno < reslevel->nbands; bandno++) {
                        Jpeg2000Band *band = reslevel->band + bandno;
                        Jpeg2000Prec *prec = band->prec;
                        int cblkx, cblky, cblkno = 0, xx0, x0, xx1, y0, yy0, yy1, bandpos;
                        int32_t multiplier;

                        if (band->coord[0][0] == band->coord[0][1] ||
                            band->coord[1][0] == band->coord[1][1])
                            continue;

                        yy0 = bandno == 0 ? 0 : comp->reslevel[reslevelno - 1].coord[1][1] - comp->reslevel[reslevelno - 1].coord[1][0];
                        y0  = yy0;
                        yy1 = FFMIN(ff_jpeg2000_ceildivpow2(band->coord[1][0] + 1, band->log2_cblk_height) << band->log2_cblk_height,
                                    band->coord[1][1]) - band->coord[1][0] + yy0;
                        bandpos = bandno + (reslevelno > 0);
                        multiplier = (codsty->transform == FF_DWT53) ? 0 : (int32_t)(16384 * 65536 / band->i_stepsize);

                        for (cblky = 0; cblky < prec->nb_codeblocks_height; cblky++) {
                            if (reslevelno == 0 || bandno == 1)
                                xx0 = 0;
                            else
                                xx0 = comp->reslevel[reslevelno - 1].coord[0][1] - comp->reslevel[reslevelno - 1].coord[0][0];
                            x0  = xx0;
                            xx1 = FFMIN(ff_jpeg2000_ceildivpow2(band->coord[0][0] + 1, band->log2_cblk_width) << band->log2_cblk_width,
                                        band->coord[0][1]) - band->coord[0][0] + xx0;

                            for (cblkx = 0; cblkx < prec->nb_codeblocks_width; cblkx++, cblkno++) {
                                J2kCblkTask *task = &s->cblk_tasks[task_idx++];
                                task->comp       = comp;
                                task->cblk       = prec->cblk + cblkno;
                                task->multiplier = multiplier;
                                task->xx0        = (uint16_t)xx0;
                                task->yy0        = (uint16_t)yy0;
                                task->w          = (uint8_t)(xx1 - xx0);
                                task->h          = (uint8_t)(yy1 - yy0);
                                task->bandpos    = (uint8_t)bandpos;

                                xx0 = xx1;
                                xx1 = FFMIN(xx1 + (1 << band->log2_cblk_width),
                                            band->coord[0][1] - band->coord[0][0] + x0);
                            }
                            yy0 = yy1;
                            yy1 = FFMIN(yy1 + (1 << band->log2_cblk_height),
                                        band->coord[1][1] - band->coord[1][0] + y0);
                        }
                    }
                }
            }
            tile->task_count = task_idx - tile->task_start;
        }
    }
    return 0;
}

static void copy_comp(const Jpeg2000EncoderContext *s, Jpeg2000Component *comp, int compno)
{
    int icompno = s->comp_remap[compno];
    int w = comp->coord[0][1] - comp->coord[0][0];
    int h = comp->coord[1][1] - comp->coord[1][0];
    int bias = 1 << (s->cbps[compno] - 1);
    ptrdiff_t ls = s->picture->linesize[icompno];

    if (s->cbps[0] > 8) {
        const uint16_t *src = (const uint16_t *)(s->picture->data[icompno] + (ptrdiff_t)comp->coord[1][0] * ls)
                              + comp->coord[0][0];
        s->dsp.copy_plane_16(comp->i_data, src, ls, w, h, bias);
    } else {
        const uint8_t *src = s->picture->data[icompno] + (ptrdiff_t)comp->coord[1][0] * ls
                             + comp->coord[0][0];
        s->dsp.copy_plane_8(comp->i_data, src, ls, w, h, bias);
    }
}

static void copy_tile_packed(const Jpeg2000EncoderContext *s, Jpeg2000Tile *tile)
{
    int compno, i = 0, y, x;
    int y0 = tile->comp[0].coord[1][0], y1 = tile->comp[0].coord[1][1];
    int x0 = tile->comp[0].coord[0][0], x1 = tile->comp[0].coord[0][1];
    ptrdiff_t ls = s->picture->linesize[0];
    int ncomp = s->ncomponents;

    if (s->cbps[0] > 8) {
        const uint8_t *row = s->picture->data[0] + (ptrdiff_t)y0 * ls;
        for (y = y0; y < y1; y++) {
            const uint16_t *ptr = (const uint16_t *)row + x0 * ncomp;
            for (x = x0; x < x1; x++, i++) {
                for (compno = 0; compno < ncomp; compno++)
                    tile->comp[compno].i_data[i] = *ptr++ - (1 << (s->cbps[compno] - 1));
            }
            row += ls;
        }
    } else {
        const uint8_t *row = s->picture->data[0] + (ptrdiff_t)y0 * ls;
        for (y = y0; y < y1; y++) {
            const uint8_t *ptr = row + x0 * ncomp;
            for (x = x0; x < x1; x++, i++) {
                for (compno = 0; compno < ncomp; compno++)
                    tile->comp[compno].i_data[i] = *ptr++ - (1 << (s->cbps[compno] - 1));
            }
            row += ls;
        }
    }
}

static void init_quantization(Jpeg2000EncoderContext *s)
{
    int compno, reslevelno, bandno;
    Jpeg2000QuantStyle  *qntsty = &s->qntsty;
    Jpeg2000CodingStyle *codsty = &s->codsty;

    for (compno = 0; compno < s->ncomponents; compno++){
        int gbandno = 0;
        for (reslevelno = 0; reslevelno < codsty->nreslevels; reslevelno++){
            int nbands, lev = codsty->nreslevels - reslevelno - 1;
            nbands = reslevelno ? 3 : 1;
            for (bandno = 0; bandno < nbands; bandno++, gbandno++){
                int expn, mant = 0;

                if (codsty->transform == FF_DWT97_INT){
                    int bandpos = bandno + (reslevelno>0),
                        ss = 81920000 / dwt_norms[0][bandpos][lev],
                        log = av_log2(ss);
                    mant = (11 - log < 0 ? ss >> log - 11 : ss << 11 - log) & 0x7ff;
                    expn = s->cbps[compno] - log + 13;
                } else
                    expn = ((bandno&2)>>1) + (reslevelno>0) + s->cbps[compno];

                qntsty->expn[gbandno] = expn;
                qntsty->mant[gbandno] = mant;
            }
        }
    }
}

static av_cold void init_luts(void)
{
    int i, a,
        mask = ~((1<<NMSEDEC_FRACBITS)-1);

    for (i = 0; i < (1 << NMSEDEC_BITS); i++){
        lut_nmsedec_sig[i]  = FFMAX((3 * i << (13 - NMSEDEC_FRACBITS)) - (9 << 11), 0);
        lut_nmsedec_sig0[i] = FFMAX((i*i + (1<<NMSEDEC_FRACBITS-1) & mask) << 1, 0);

        a = (i >> (NMSEDEC_BITS-2)&2) + 1;
        lut_nmsedec_ref[i]  = FFMAX((a - 2) * (i << (13 - NMSEDEC_FRACBITS)) +
                                    (1 << 13) - (a * a << 11), 0);
        lut_nmsedec_ref0[i] = FFMAX(((i * i - (i << NMSEDEC_BITS) + (1 << 2 * NMSEDEC_FRACBITS) + (1 << (NMSEDEC_FRACBITS - 1))) & mask)
                                    << 1, 0);
    }
    ff_jpeg2000_init_tier1_luts();
    memset(mqc_init_cx, 0, sizeof(mqc_init_cx));
    mqc_init_cx[0]          = 2 * 4;
    mqc_init_cx[MQC_CX_UNI] = 2 * 46;
    mqc_init_cx[MQC_CX_RL]  = 2 * 3;
    for (i = 0; i < 2 * 47; i++)
        mqc_enc_lut[i] = (uint32_t)ff_mqc_qe[i] |
                         ((uint32_t)ff_mqc_nmps[i] << 16) |
                         ((uint32_t)ff_mqc_nlps[i] << 24);
    for (i = 0; i < 256; i++) {
        for (int b = 0; b < 4; b++)
            sigctx_by_band[b][i] = ff_jpeg2000_sigctxno_lut[i][b];
    }
    for (int f0 = 0; f0 < 16; f0++) {
        for (int f1 = 0; f1 < 16; f1++) {
            sgn_ctx_lut[(f0 << 4) | f1] =
                (uint8_t)(ff_jpeg2000_sgnctxno_lut[f0][f1] |
                          (ff_jpeg2000_xorbit_lut[f0][f1] << 7));
        }
    }
}

/* Inline register-cached MQ encoder & EBCOT tier-1 routines */
static av_always_inline void mqc_byteout_reg(unsigned int *pc, unsigned int *pct, uint8_t **pbp)
{
    unsigned int c = *pc;
    uint8_t *bp = *pbp;
retry:
    if (*bp == 0xff) {
        bp++;
        *bp = c >> 20;
        c &= 0xfffff;
        *pct = 7;
    } else if (c & 0x8000000) {
        (*bp)++;
        c &= 0x7ffffff;
        goto retry;
    } else {
        bp++;
        *bp = c >> 19;
        c &= 0x7ffff;
        *pct = 8;
    }
    *pc = c;
    *pbp = bp;
}

static av_noinline void mqc_byteout_shift(unsigned int *pc, unsigned int *pct,
                                          uint8_t **pbp, unsigned int n)
{
    unsigned int c  = *pc;
    unsigned int ct = *pct;
    uint8_t *bp     = *pbp;
    do {
        c <<= ct;
        n -= ct;
        mqc_byteout_reg(&c, &ct, &bp);
    } while (n >= ct);
    *pc  = c << n;
    *pct = ct - n;
    *pbp = bp;
}

static av_always_inline void mqc_encode_reg(unsigned int *pa, unsigned int *pc,
                                            unsigned int *pct, uint8_t **pbp,
                                            uint8_t *cxstate, int d)
{
    unsigned int st      = *cxstate;
    uint32_t     ent     = mqc_enc_lut[st];
    unsigned int qe      = ent & 0xffff;
    unsigned int a       = *pa - qe;
    unsigned int lps     = (st ^ (unsigned int)d) & 1;
    unsigned int use_qe  = (a < qe) ^ lps;
    unsigned int c       = *pc + (use_qe ? 0 : qe);
    unsigned int next_st = lps ? (ent >> 24) : ((ent >> 16) & 0xff);
    unsigned int n, ct;

    a = use_qe ? qe : a;
    *cxstate = (uint8_t)((a & 0x8000) ? st : next_st);
    n  = 15 - av_log2(a);
    ct = *pct;
    *pa = a << n;
    if (n < ct) {
        *pc  = c << n;
        *pct = ct - n;
    } else {
        *pc = c;
        mqc_byteout_shift(pc, pct, pbp, n);
    }
}

static av_always_inline int getrefctxno_fast(unsigned int f)
{
    return (f & JPEG2000_T1_REF) ? 16 : (14 + ((f & JPEG2000_T1_SIG_NB) != 0));
}

static av_always_inline int mqc_flush_to_fast(const MqcState *mqc, uint8_t *dst, int *dst_len)
{
    unsigned int a   = mqc->a;
    unsigned int c   = mqc->c;
    unsigned int ct  = mqc->ct;
    unsigned int tmp = c + a;
    uint8_t *bp      = dst;

    *bp = *mqc->bp;
    c |= 0xffff;
    if (c >= tmp)
        c -= 0x8000;
    c <<= ct;
    mqc_byteout_reg(&c, &ct, &bp);
    c <<= ct;
    mqc_byteout_reg(&c, &ct, &bp);
    if (*bp != 0xff)
        bp++;
    *dst_len = (int)(bp - dst);
    if (mqc->bp < mqc->bpstart) {
        av_assert1(mqc->bpstart - mqc->bp == 1);
        av_assert1(*dst_len > 0);
        av_assert1(mqc->bp[0] == 0 && dst[0] == 0);
        (*dst_len)--;
        memmove(dst, dst + 1, *dst_len);
        return (int)(mqc->bp - mqc->bpstart) + 1 + *dst_len;
    }
    return (int)(mqc->bp - mqc->bpstart) + *dst_len;
}

static av_always_inline void set_significance_inline(uint16_t *fp, int stride, int negative)
{
    fp[0] |= JPEG2000_T1_SIG;
    if (negative) {
        fp[1]       |= JPEG2000_T1_SIG_W | JPEG2000_T1_SGN_W;
        fp[-1]      |= JPEG2000_T1_SIG_E | JPEG2000_T1_SGN_E;
        fp[stride]  |= JPEG2000_T1_SIG_N | JPEG2000_T1_SGN_N;
        fp[-stride] |= JPEG2000_T1_SIG_S | JPEG2000_T1_SGN_S;
    } else {
        fp[1]       |= JPEG2000_T1_SIG_W;
        fp[-1]      |= JPEG2000_T1_SIG_E;
        fp[stride]  |= JPEG2000_T1_SIG_N;
        fp[-stride] |= JPEG2000_T1_SIG_S;
    }
    fp[stride + 1]  |= JPEG2000_T1_SIG_NW;
    fp[stride - 1]  |= JPEG2000_T1_SIG_NE;
    fp[-stride + 1] |= JPEG2000_T1_SIG_SW;
    fp[-stride - 1] |= JPEG2000_T1_SIG_SE;
}

static av_always_inline void encode_sigpass_impl(Jpeg2000T1Context *t1, int width, int height,
                                                 const uint8_t *sigctx, int *nmsedec_out,
                                                 int bpno, uint32_t *psig_stripes,
                                                 uint32_t *pref_stripes, int calc_disto)
{
    const int stride = t1->stride;
    const int s2 = stride * 2;
    const int s3 = stride * 3;
    const int mask = 1 << (bpno + NMSEDEC_FRACBITS);
    const int *const lut = bpno > 0 ? lut_nmsedec_sig : lut_nmsedec_sig0;
    uint8_t *const cx = t1->mqc.cx_states;
    unsigned int a  = t1->mqc.a;
    unsigned int c  = t1->mqc.c;
    unsigned int ct = t1->mqc.ct;
    uint8_t *bp     = t1->mqc.bp;
    uint32_t sig_stripes = *psig_stripes;
    uint32_t ref_stripes = *pref_stripes;
    int nmsedec     = 0;
    int y0, stripe;

    for (y0 = 0, stripe = 0; y0 + 3 < height; y0 += 4, stripe++) {
        if (!(sig_stripes & (1u << stripe)))
            continue;
        uint16_t *fstripe = t1->flags + (y0 + 1) * stride + 1;
        const int *dstripe = t1->data + y0 * stride;
        for (int x = 0; x < width; x++) {
            uint16_t *fp = fstripe + x;
            unsigned f0 = fp[0], f1 = fp[stride], f2 = fp[s2], f3 = fp[s3];
            if (!((f0 | f1 | f2 | f3) & JPEG2000_T1_SIG_NB))
                continue;
            if ((f0 & f1 & f2 & f3) & JPEG2000_T1_SIG)
                continue;

            const int *dp = dstripe + x;
            for (int k = 0; k < 4; k++) {
                uint16_t *fpk = fp + k * stride;
                unsigned f = *fpk;
                if (!(f & JPEG2000_T1_SIG) && (f & JPEG2000_T1_SIG_NB)) {
                    int val = dp[k * stride];
                    int bit = (val & mask) != 0;
                    mqc_encode_reg(&a, &c, &ct, &bp, cx + sigctx[f & 255], bit);
                    if (bit) {
                        unsigned sc = sgn_ctx_lut[((f & 15) << 4) | ((f >> 8) & 15)];
                        int neg = f >> 15;
                        mqc_encode_reg(&a, &c, &ct, &bp, cx + (sc & 15), neg ^ (sc >> 7));
                        if (calc_disto)
                            nmsedec += lut[(val >> bpno) & ((1 << NMSEDEC_BITS) - 1)];
                        set_significance_inline(fpk, stride, neg);
                        ref_stripes |= (1u << stripe);
                        sig_stripes |= (7u << stripe) >> 1;
                    }
                    *fpk |= JPEG2000_T1_VIS;
                }
            }
        }
    }

    if (y0 < height && (sig_stripes & (1u << stripe))) {
        uint16_t *fstripe = t1->flags + (y0 + 1) * stride + 1;
        const int *dstripe = t1->data + y0 * stride;
        int rem = height - y0;
        for (int x = 0; x < width; x++) {
            uint16_t *fp = fstripe + x;
            const int *dp = dstripe + x;
            for (int k = 0; k < rem; k++) {
                uint16_t *fpk = fp + k * stride;
                unsigned f = *fpk;
                if (!(f & JPEG2000_T1_SIG) && (f & JPEG2000_T1_SIG_NB)) {
                    int val = dp[k * stride];
                    int bit = (val & mask) != 0;
                    mqc_encode_reg(&a, &c, &ct, &bp, cx + sigctx[f & 255], bit);
                    if (bit) {
                        unsigned sc = sgn_ctx_lut[((f & 15) << 4) | ((f >> 8) & 15)];
                        int neg = f >> 15;
                        mqc_encode_reg(&a, &c, &ct, &bp, cx + (sc & 15), neg ^ (sc >> 7));
                        if (calc_disto)
                            nmsedec += lut[(val >> bpno) & ((1 << NMSEDEC_BITS) - 1)];
                        set_significance_inline(fpk, stride, neg);
                        ref_stripes |= (1u << stripe);
                        sig_stripes |= (7u << stripe) >> 1;
                    }
                    *fpk |= JPEG2000_T1_VIS;
                }
            }
        }
    }

    *psig_stripes = sig_stripes;
    *pref_stripes = ref_stripes;
    t1->mqc.a  = a;
    t1->mqc.c  = c;
    t1->mqc.ct = ct;
    t1->mqc.bp = bp;
    if (calc_disto)
        *nmsedec_out = nmsedec;
}

static av_noinline void encode_sigpass_fast(Jpeg2000T1Context *t1, int width, int height,
                                            const uint8_t *sigctx, int bpno,
                                            uint32_t *psig_stripes, uint32_t *pref_stripes)
{
    encode_sigpass_impl(t1, width, height, sigctx, NULL, bpno, psig_stripes, pref_stripes, 0);
}

static av_noinline void encode_sigpass_disto(Jpeg2000T1Context *t1, int width, int height,
                                             const uint8_t *sigctx, int *nmsedec_out, int bpno,
                                             uint32_t *psig_stripes, uint32_t *pref_stripes)
{
    encode_sigpass_impl(t1, width, height, sigctx, nmsedec_out, bpno, psig_stripes, pref_stripes, 1);
}

static av_always_inline void encode_refpass_impl(Jpeg2000T1Context *t1, int width, int height,
                                                 int *nmsedec_out, int bpno,
                                                 uint32_t ref_stripes, int calc_disto)
{
    const int stride = t1->stride;
    const int s2 = stride * 2;
    const int s3 = stride * 3;
    const int mask = 1 << (bpno + NMSEDEC_FRACBITS);
    const int *const lut = bpno > 0 ? lut_nmsedec_ref : lut_nmsedec_ref0;
    uint8_t *const cx = t1->mqc.cx_states;
    unsigned int a  = t1->mqc.a;
    unsigned int c  = t1->mqc.c;
    unsigned int ct = t1->mqc.ct;
    uint8_t *bp     = t1->mqc.bp;
    int nmsedec     = 0;
    int y0, stripe;

    for (y0 = 0, stripe = 0; y0 + 3 < height; y0 += 4, stripe++) {
        if (!(ref_stripes & (1u << stripe)))
            continue;
        uint16_t *fstripe = t1->flags + (y0 + 1) * stride + 1;
        const int *dstripe = t1->data + y0 * stride;
        for (int x = 0; x < width; x++) {
            uint16_t *fp = fstripe + x;
            unsigned f0 = fp[0], f1 = fp[stride], f2 = fp[s2], f3 = fp[s3];
            unsigned m0 = f0 & ~(f0 << 1);
            unsigned m1 = f1 & ~(f1 << 1);
            unsigned m2 = f2 & ~(f2 << 1);
            unsigned m3 = f3 & ~(f3 << 1);
            if (!((m0 | m1 | m2 | m3) & JPEG2000_T1_SIG))
                continue;

            const int *dp = dstripe + x;
            if (m0 & JPEG2000_T1_SIG) {
                int val = dp[0];
                if (calc_disto)
                    nmsedec += lut[(val >> bpno) & ((1 << NMSEDEC_BITS) - 1)];
                mqc_encode_reg(&a, &c, &ct, &bp, cx + getrefctxno_fast(f0), (val & mask) != 0);
                fp[0] = (uint16_t)(f0 | JPEG2000_T1_REF);
            }
            if (m1 & JPEG2000_T1_SIG) {
                int val = dp[stride];
                if (calc_disto)
                    nmsedec += lut[(val >> bpno) & ((1 << NMSEDEC_BITS) - 1)];
                mqc_encode_reg(&a, &c, &ct, &bp, cx + getrefctxno_fast(f1), (val & mask) != 0);
                fp[stride] = (uint16_t)(f1 | JPEG2000_T1_REF);
            }
            if (m2 & JPEG2000_T1_SIG) {
                int val = dp[s2];
                if (calc_disto)
                    nmsedec += lut[(val >> bpno) & ((1 << NMSEDEC_BITS) - 1)];
                mqc_encode_reg(&a, &c, &ct, &bp, cx + getrefctxno_fast(f2), (val & mask) != 0);
                fp[s2] = (uint16_t)(f2 | JPEG2000_T1_REF);
            }
            if (m3 & JPEG2000_T1_SIG) {
                int val = dp[s3];
                if (calc_disto)
                    nmsedec += lut[(val >> bpno) & ((1 << NMSEDEC_BITS) - 1)];
                mqc_encode_reg(&a, &c, &ct, &bp, cx + getrefctxno_fast(f3), (val & mask) != 0);
                fp[s3] = (uint16_t)(f3 | JPEG2000_T1_REF);
            }
        }
    }

    if (y0 < height && (ref_stripes & (1u << stripe))) {
        uint16_t *fstripe = t1->flags + (y0 + 1) * stride + 1;
        const int *dstripe = t1->data + y0 * stride;
        int rem = height - y0;
        for (int x = 0; x < width; x++) {
            uint16_t *fp = fstripe + x;
            const int *dp = dstripe + x;
            for (int k = 0; k < rem; k++) {
                uint16_t *fpk = fp + k * stride;
                unsigned f = *fpk;
                if ((f & (JPEG2000_T1_SIG | JPEG2000_T1_VIS)) == JPEG2000_T1_SIG) {
                    int val = dp[k * stride];
                    if (calc_disto)
                        nmsedec += lut[(val >> bpno) & ((1 << NMSEDEC_BITS) - 1)];
                    mqc_encode_reg(&a, &c, &ct, &bp, cx + getrefctxno_fast(f), (val & mask) != 0);
                    *fpk = (uint16_t)(f | JPEG2000_T1_REF);
                }
            }
        }
    }

    t1->mqc.a  = a;
    t1->mqc.c  = c;
    t1->mqc.ct = ct;
    t1->mqc.bp = bp;
    if (calc_disto)
        *nmsedec_out = nmsedec;
}

static av_noinline void encode_refpass_fast(Jpeg2000T1Context *t1, int width, int height,
                                            int bpno, uint32_t ref_stripes)
{
    encode_refpass_impl(t1, width, height, NULL, bpno, ref_stripes, 0);
}

static av_noinline void encode_refpass_disto(Jpeg2000T1Context *t1, int width, int height,
                                             int *nmsedec_out, int bpno, uint32_t ref_stripes)
{
    encode_refpass_impl(t1, width, height, nmsedec_out, bpno, ref_stripes, 1);
}

static av_always_inline void encode_clnpass_impl(Jpeg2000T1Context *t1, const int32_t *col_or,
                                                 int width, int height, const uint8_t *sigctx,
                                                 int *nmsedec_out, int bpno,
                                                 uint32_t *psig_stripes, uint32_t *pref_stripes,
                                                 int calc_disto)
{
    const int stride = t1->stride;
    const int s2 = stride * 2;
    const int s3 = stride * 3;
    const int mask = 1 << (bpno + NMSEDEC_FRACBITS);
    const int *const lut = bpno > 0 ? lut_nmsedec_sig : lut_nmsedec_sig0;
    uint8_t *const cx = t1->mqc.cx_states;
    unsigned int a  = t1->mqc.a;
    unsigned int c  = t1->mqc.c;
    unsigned int ct = t1->mqc.ct;
    uint8_t *bp     = t1->mqc.bp;
    uint32_t sig_stripes = *psig_stripes;
    uint32_t ref_stripes = *pref_stripes;
    int nmsedec     = 0;
    int y0, stripe;

    for (y0 = 0, stripe = 0; y0 + 3 < height; y0 += 4, stripe++) {
        uint16_t *fstripe = t1->flags + (y0 + 1) * stride + 1;
        const int *dstripe = t1->data + y0 * stride;
        const int32_t *co_row = col_or + stripe * FF_J2K_COL_OR_STRIDE;

        for (int x = 0; x < width; x++) {
            uint16_t *fp = fstripe + x;
            unsigned f0 = fp[0], f1 = fp[stride], f2 = fp[s2], f3 = fp[s3];
            unsigned f_or = f0 | f1 | f2 | f3;

            if (!(f_or & (JPEG2000_T1_SIG_NB | JPEG2000_T1_VIS | JPEG2000_T1_SIG))) {
                // aggregation mode
                if (!(co_row[x] & mask)) {
                    mqc_encode_reg(&a, &c, &ct, &bp, cx + MQC_CX_RL, 0);
                    continue;
                }
                const int *dp = dstripe + x;
                int rlen;
                if      (dp[0]      & mask) rlen = 0;
                else if (dp[stride] & mask) rlen = 1;
                else if (dp[s2]     & mask) rlen = 2;
                else                        rlen = 3;

                mqc_encode_reg(&a, &c, &ct, &bp, cx + MQC_CX_RL, 1);
                mqc_encode_reg(&a, &c, &ct, &bp, cx + MQC_CX_UNI, rlen >> 1);
                mqc_encode_reg(&a, &c, &ct, &bp, cx + MQC_CX_UNI, rlen & 1);
                for (int k = rlen; k < 4; k++) {
                    uint16_t *fpk = fp + k * stride;
                    unsigned fk = *fpk;
                    int val = dp[k * stride];
                    if (k > rlen)
                        mqc_encode_reg(&a, &c, &ct, &bp, cx + sigctx[fk & 255], (val & mask) != 0);
                    if (val & mask) {
                        unsigned sc = sgn_ctx_lut[((fk & 15) << 4) | ((fk >> 8) & 15)];
                        int neg = fk >> 15;
                        if (calc_disto)
                            nmsedec += lut[(val >> bpno) & ((1 << NMSEDEC_BITS) - 1)];
                        mqc_encode_reg(&a, &c, &ct, &bp, cx + (sc & 15), neg ^ (sc >> 7));
                        set_significance_inline(fpk, stride, neg);
                        ref_stripes |= (1u << stripe);
                        sig_stripes |= (7u << stripe) >> 1;
                    }
                }
            } else {
                if ((f0 & (JPEG2000_T1_SIG | JPEG2000_T1_VIS)) &&
                    (f1 & (JPEG2000_T1_SIG | JPEG2000_T1_VIS)) &&
                    (f2 & (JPEG2000_T1_SIG | JPEG2000_T1_VIS)) &&
                    (f3 & (JPEG2000_T1_SIG | JPEG2000_T1_VIS))) {
                    if (f_or & JPEG2000_T1_VIS) {
                        fp[0]      = (uint16_t)(f0 & ~JPEG2000_T1_VIS);
                        fp[stride] = (uint16_t)(f1 & ~JPEG2000_T1_VIS);
                        fp[s2]     = (uint16_t)(f2 & ~JPEG2000_T1_VIS);
                        fp[s3]     = (uint16_t)(f3 & ~JPEG2000_T1_VIS);
                    }
                    continue;
                }
                const int *dp = dstripe + x;
                for (int k = 0; k < 4; k++) {
                    uint16_t *fpk = fp + k * stride;
                    unsigned fk = *fpk;
                    if (!(fk & (JPEG2000_T1_SIG | JPEG2000_T1_VIS))) {
                        int val = dp[k * stride];
                        mqc_encode_reg(&a, &c, &ct, &bp, cx + sigctx[fk & 255], (val & mask) != 0);
                        if (val & mask) {
                            unsigned sc = sgn_ctx_lut[((fk & 15) << 4) | ((fk >> 8) & 15)];
                            int neg = fk >> 15;
                            if (calc_disto)
                                nmsedec += lut[(val >> bpno) & ((1 << NMSEDEC_BITS) - 1)];
                            mqc_encode_reg(&a, &c, &ct, &bp, cx + (sc & 15), neg ^ (sc >> 7));
                            set_significance_inline(fpk, stride, neg);
                            ref_stripes |= (1u << stripe);
                            sig_stripes |= (7u << stripe) >> 1;
                        }
                    }
                    *fpk &= ~JPEG2000_T1_VIS;
                }
            }
        }
    }

    if (y0 < height) {
        uint16_t *fstripe = t1->flags + (y0 + 1) * stride + 1;
        const int *dstripe = t1->data + y0 * stride;
        int rem = height - y0;
        for (int x = 0; x < width; x++) {
            uint16_t *fp = fstripe + x;
            const int *dp = dstripe + x;
            for (int k = 0; k < rem; k++) {
                uint16_t *fpk = fp + k * stride;
                unsigned fk = *fpk;
                if (!(fk & (JPEG2000_T1_SIG | JPEG2000_T1_VIS))) {
                    int val = dp[k * stride];
                    mqc_encode_reg(&a, &c, &ct, &bp, cx + sigctx[fk & 255], (val & mask) != 0);
                    if (val & mask) {
                        unsigned sc = sgn_ctx_lut[((fk & 15) << 4) | ((fk >> 8) & 15)];
                        int neg = fk >> 15;
                        if (calc_disto)
                            nmsedec += lut[(val >> bpno) & ((1 << NMSEDEC_BITS) - 1)];
                        mqc_encode_reg(&a, &c, &ct, &bp, cx + (sc & 15), neg ^ (sc >> 7));
                        set_significance_inline(fpk, stride, neg);
                        ref_stripes |= (1u << stripe);
                        sig_stripes |= (7u << stripe) >> 1;
                    }
                }
                *fpk &= ~JPEG2000_T1_VIS;
            }
        }
    }

    *psig_stripes = sig_stripes;
    *pref_stripes = ref_stripes;
    t1->mqc.a  = a;
    t1->mqc.c  = c;
    t1->mqc.ct = ct;
    t1->mqc.bp = bp;
    if (calc_disto)
        *nmsedec_out = nmsedec;
}

static av_noinline void encode_clnpass_fast(Jpeg2000T1Context *t1, const int32_t *col_or,
                                            int width, int height, const uint8_t *sigctx,
                                            int bpno, uint32_t *psig_stripes, uint32_t *pref_stripes)
{
    encode_clnpass_impl(t1, col_or, width, height, sigctx, NULL, bpno, psig_stripes, pref_stripes, 0);
}

static av_noinline void encode_clnpass_disto(Jpeg2000T1Context *t1, const int32_t *col_or,
                                             int width, int height, const uint8_t *sigctx,
                                             int *nmsedec_out, int bpno,
                                             uint32_t *psig_stripes, uint32_t *pref_stripes)
{
    encode_clnpass_impl(t1, col_or, width, height, sigctx, nmsedec_out, bpno, psig_stripes, pref_stripes, 1);
}

static int encode_cblk_task(const Jpeg2000EncoderContext *s, J2kEncWorker *worker,
                            const J2kCblkTask *task)
{
    Jpeg2000T1Context *t1 = &worker->t1;
    Jpeg2000Component *comp = task->comp;
    Jpeg2000Cblk *cblk = task->cblk;
    int width = task->w;
    int height = task->h;
    const uint8_t *sigctx = sigctx_by_band[task->bandpos];
    int comp_w = comp->coord[0][1] - comp->coord[0][0];
    const int32_t *src = comp->i_data + (ptrdiff_t)task->yy0 * comp_w + task->xx0;
    int max, passno, bpno;
    uint32_t sig_stripes = 0, ref_stripes = 0;
    int skip_mid_flush = (s->lambda == 0 && !s->compression_rate_enc);

    if (s->codsty.transform == FF_DWT53)
        max = s->dsp.cblk_quant_prep_53(t1->data, t1->flags, worker->col_or, t1->stride,
                                        src, comp_w, width, height);
    else
        max = s->dsp.cblk_quant_prep_97(t1->data, t1->flags, worker->col_or, t1->stride,
                                        src, comp_w, width, height, task->multiplier);

    if (max == 0) {
        cblk->nonzerobits = 0;
        cblk->npasses     = 0;
        cblk->ninclpasses = 0;
        cblk->data        = NULL;
        cblk->passes      = NULL;
        return 0;
    }

    cblk->nonzerobits = av_log2(max) + 1 - NMSEDEC_FRACBITS;
    bpno = (int)cblk->nonzerobits - 1;
    if (bpno < 0) {
        cblk->npasses     = 0;
        cblk->ninclpasses = 0;
        cblk->data        = NULL;
        cblk->passes      = NULL;
        return 0;
    }

    worker->mqc_buf[0] = 0;
    memcpy(t1->mqc.cx_states, mqc_init_cx, sizeof(mqc_init_cx));
    t1->mqc.a       = 0x8000;
    t1->mqc.c       = 0;
    t1->mqc.ct      = 12;
    t1->mqc.bpstart = worker->mqc_buf + 1;
    t1->mqc.bp      = worker->mqc_buf;

    if (skip_mid_flush) {
        encode_clnpass_fast(t1, worker->col_or, width, height, sigctx, bpno,
                            &sig_stripes, &ref_stripes);
        passno = 1;
        for (bpno--; bpno >= 0; bpno--) {
            encode_sigpass_fast(t1, width, height, sigctx, bpno, &sig_stripes, &ref_stripes);
            encode_refpass_fast(t1, width, height, bpno, ref_stripes);
            encode_clnpass_fast(t1, worker->col_or, width, height, sigctx, bpno,
                                &sig_stripes, &ref_stripes);
            passno += 3;
        }
        {
            int rate = mqc_flush_to_fast(&t1->mqc,
                                         worker->passes_buf[passno - 1].flushed,
                                         &worker->passes_buf[passno - 1].flushed_len);
            worker->passes_buf[passno - 1].rate  = rate - worker->passes_buf[passno - 1].flushed_len;
            worker->passes_buf[passno - 1].disto = 0;
        }
    } else {
        int pass_t = 2, nmsedec;
        int64_t wmsedec = 0;

        for (passno = 0; bpno >= 0; passno++) {
            nmsedec = 0;
            switch (pass_t) {
            case 0:
                encode_sigpass_disto(t1, width, height, sigctx, &nmsedec, bpno,
                                     &sig_stripes, &ref_stripes);
                break;
            case 1:
                encode_refpass_disto(t1, width, height, &nmsedec, bpno, ref_stripes);
                break;
            case 2:
                encode_clnpass_disto(t1, worker->col_or, width, height, sigctx, &nmsedec, bpno,
                                     &sig_stripes, &ref_stripes);
                break;
            }
            {
                int rate = mqc_flush_to_fast(&t1->mqc,
                                             worker->passes_buf[passno].flushed,
                                             &worker->passes_buf[passno].flushed_len);
                worker->passes_buf[passno].rate = rate - worker->passes_buf[passno].flushed_len;
            }
            wmsedec += (int64_t)nmsedec << (2 * bpno);
            worker->passes_buf[passno].disto = wmsedec;

            if (++pass_t == 3) {
                pass_t = 0;
                bpno--;
            }
        }
    }

    cblk->npasses     = passno;
    cblk->ninclpasses = passno;

    if (passno > 0) {
        int final_rate = worker->passes_buf[passno - 1].rate;
        cblk->data   = j2k_arena_alloc(&worker->arena, (size_t)final_rate + 1);
        cblk->passes = (Jpeg2000Pass *)j2k_arena_alloc(&worker->arena,
                                                       (size_t)passno * sizeof(Jpeg2000Pass));
        if (!cblk->data || !cblk->passes)
            return AVERROR(ENOMEM);
        memcpy(cblk->data, worker->mqc_buf, (size_t)final_rate + 1);
        if (skip_mid_flush)
            cblk->passes[passno - 1] = worker->passes_buf[passno - 1];
        else
            memcpy(cblk->passes, worker->passes_buf, (size_t)passno * sizeof(Jpeg2000Pass));
    } else {
        cblk->data   = NULL;
        cblk->passes = NULL;
    }
    return 0;
}

/* tier-2 routines: */

static void putnumpasses(Jpeg2000EncoderContext *s, int n)
{
    if (n == 1)
        put_num(s, 0, 1);
    else if (n == 2)
        put_num(s, 2, 2);
    else if (n <= 5)
        put_num(s, 0xc | (n-3), 4);
    else if (n <= 36)
        put_num(s, 0x1e0 | (n-6), 9);
    else
        put_num(s, 0xff80 | (n-37), 16);
}


static int encode_packet(Jpeg2000EncoderContext *s, Jpeg2000ResLevel *rlevel, int layno,
                         int precno, const uint8_t *expn, int numgbits, int packetno,
                         int nlayers)
{
    int bandno, empty = 1;
    int i;
    if (s->sop) {
        bytestream_put_be16(&s->buf, JPEG2000_SOP);
        bytestream_put_be16(&s->buf, 4);
        bytestream_put_be16(&s->buf, packetno);
    }

    // init bitstream
    *s->buf = 0;
    s->bit_index = 0;

    // header

    if (!layno) {
        for (bandno = 0; bandno < rlevel->nbands; bandno++) {
            Jpeg2000Band *band = rlevel->band + bandno;
            if (band->coord[0][0] < band->coord[0][1]
            &&  band->coord[1][0] < band->coord[1][1]) {
                Jpeg2000Prec *prec = band->prec + precno;
                int nb_cblks = prec->nb_codeblocks_height * prec->nb_codeblocks_width;
                int pos;
                ff_tag_tree_zero(prec->zerobits, prec->nb_codeblocks_width, prec->nb_codeblocks_height, 99);
                ff_tag_tree_zero(prec->cblkincl, prec->nb_codeblocks_width, prec->nb_codeblocks_height, 99);
                for (pos = 0; pos < nb_cblks; pos++) {
                    Jpeg2000Cblk *cblk = &prec->cblk[pos];
                    prec->zerobits[pos].val = expn[bandno] + numgbits - 1 - cblk->nonzerobits;
                    cblk->incl = 0;
                    cblk->lblock = 3;
                    tag_tree_update(prec->zerobits + pos);
                    for (i = 0; i < nlayers; i++) {
                        if (cblk->layers[i].npasses > 0) {
                            prec->cblkincl[pos].val = i;
                            break;
                        }
                    }
                    if (i == nlayers)
                        prec->cblkincl[pos].val = i;
                    tag_tree_update(prec->cblkincl + pos);
                }
            }
        }
    }

    // is the packet empty?
    for (bandno = 0; bandno < rlevel->nbands; bandno++){
        Jpeg2000Band *band = rlevel->band + bandno;
        if (band->coord[0][0] < band->coord[0][1]
        &&  band->coord[1][0] < band->coord[1][1]) {
            Jpeg2000Prec *prec = band->prec + precno;
            int nb_cblks = prec->nb_codeblocks_height * prec->nb_codeblocks_width;
            int pos;
            for (pos = 0; pos < nb_cblks; pos++) {
                Jpeg2000Cblk *cblk = &prec->cblk[pos];
                if (cblk->layers[layno].npasses) {
                    empty = 0;
                    break;
                }
            }
            if (!empty)
                break;
        }
    }

    if (s->buf_end - s->buf < 3)
        return -1;

    put_bits(s, !empty, 1);
    if (empty){
        j2k_flush(s);
        if (s->eph)
            bytestream_put_be16(&s->buf, JPEG2000_EPH);
        return 0;
    }

    for (bandno = 0; bandno < rlevel->nbands; bandno++) {
        Jpeg2000Band *band = rlevel->band + bandno;
        Jpeg2000Prec *prec = band->prec + precno;
        int yi, xi, pos;
        int cblknw = prec->nb_codeblocks_width;

        if (band->coord[0][0] == band->coord[0][1]
        ||  band->coord[1][0] == band->coord[1][1])
            continue;

        for (pos=0, yi = 0; yi < prec->nb_codeblocks_height; yi++) {
            for (xi = 0; xi < cblknw; xi++, pos++){
                int llen = 0, length;
                Jpeg2000Cblk *cblk = prec->cblk + yi * cblknw + xi;

                if (s->buf_end - s->buf < 20) // approximately
                    return -1;

                // inclusion information
                if (!cblk->incl)
                    tag_tree_code(s, prec->cblkincl + pos, layno + 1);
                else {
                    put_bits(s, cblk->layers[layno].npasses > 0, 1);
                }

                if (!cblk->layers[layno].npasses)
                    continue;

                // zerobits information
                if (!cblk->incl) {
                    tag_tree_code(s, prec->zerobits + pos, 100);
                    cblk->incl = 1;
                }

                // number of passes
                putnumpasses(s, cblk->layers[layno].npasses);

                length = cblk->layers[layno].data_len;
                if (layno == nlayers - 1 && cblk->layers[layno].cum_passes){
                    length += cblk->passes[cblk->layers[layno].cum_passes-1].flushed_len;
                }
                if (cblk->lblock + av_log2(cblk->layers[layno].npasses) < av_log2(length) + 1) {
                    llen = av_log2(length) + 1 - cblk->lblock - av_log2(cblk->layers[layno].npasses);
                }

                // length of code block
                cblk->lblock += llen;
                put_bits(s, 1, llen);
                put_bits(s, 0, 1);
                put_num(s, length, cblk->lblock + av_log2(cblk->layers[layno].npasses));
            }
        }
    }

    if (s->buf_end - s->buf < 2 + 2 * s->eph)
        return -1;

    j2k_flush(s);
    if (s->eph) {
        bytestream_put_be16(&s->buf, JPEG2000_EPH);
    }

    for (bandno = 0; bandno < rlevel->nbands; bandno++) {
        Jpeg2000Band *band = rlevel->band + bandno;
        Jpeg2000Prec *prec = band->prec + precno;
        int yi, cblknw = prec->nb_codeblocks_width;
        for (yi =0; yi < prec->nb_codeblocks_height; yi++) {
            int xi;
            for (xi = 0; xi < cblknw; xi++){
                Jpeg2000Cblk *cblk = prec->cblk + yi * cblknw + xi;
                if (cblk->layers[layno].npasses) {
                    if (s->buf_end - s->buf < cblk->layers[layno].data_len + 2)
                        return -1;
                    bytestream_put_buffer(&s->buf, cblk->layers[layno].data_start + 1, cblk->layers[layno].data_len);
                    if (layno == nlayers - 1 && cblk->layers[layno].cum_passes) {
                        bytestream_put_buffer(&s->buf, cblk->passes[cblk->layers[layno].cum_passes-1].flushed,
                                                       cblk->passes[cblk->layers[layno].cum_passes-1].flushed_len);
                    }
                }
            }
        }
    }
    return 0;
}

static int encode_packets(Jpeg2000EncoderContext *s, Jpeg2000Tile *tile, int tileno, int nlayers)
{
    int compno, reslevelno, layno, ret;
    Jpeg2000CodingStyle *codsty = &s->codsty;
    Jpeg2000QuantStyle  *qntsty = &s->qntsty;
    int packetno = 0;
    int step_x, step_y;
    int x, y;
    int tile_coord[2][2];
    int col = tileno % s->numXtiles;
    int row = tileno / s->numXtiles;

    tile_coord[0][0] = col * s->tile_width;
    tile_coord[0][1] = FFMIN(tile_coord[0][0] + s->tile_width, s->width);
    tile_coord[1][0] = row * s->tile_height;
    tile_coord[1][1] = FFMIN(tile_coord[1][0] + s->tile_height, s->height);

    av_log(s->avctx, AV_LOG_DEBUG, "tier2\n");
    // lay-rlevel-comp-pos progression
    switch (s->prog) {
    case JPEG2000_PGOD_LRCP:
    for (layno = 0; layno < nlayers; layno++) {
        for (reslevelno = 0; reslevelno < codsty->nreslevels; reslevelno++){
            for (compno = 0; compno < s->ncomponents; compno++){
                int precno;
                Jpeg2000ResLevel *reslevel = s->tile[tileno].comp[compno].reslevel + reslevelno;
                for (precno = 0; precno < reslevel->num_precincts_x * reslevel->num_precincts_y; precno++){
                    if ((ret = encode_packet(s, reslevel, layno, precno, qntsty->expn + (reslevelno ? 3*reslevelno-2 : 0),
                                qntsty->nguardbits, packetno++, nlayers)) < 0)
                        return ret;
                }
            }
        }
    }
    break;
    case JPEG2000_PGOD_RLCP:
    for (reslevelno = 0; reslevelno < codsty->nreslevels; reslevelno++){
        for (layno = 0; layno < nlayers; layno++) {
            for (compno = 0; compno < s->ncomponents; compno++){
                int precno;
                Jpeg2000ResLevel *reslevel = s->tile[tileno].comp[compno].reslevel + reslevelno;
                for (precno = 0; precno < reslevel->num_precincts_x * reslevel->num_precincts_y; precno++){
                    if ((ret = encode_packet(s, reslevel, layno, precno, qntsty->expn + (reslevelno ? 3*reslevelno-2 : 0),
                                qntsty->nguardbits, packetno++, nlayers)) < 0)
                        return ret;
                }
            }
        }
    }
    break;
    case JPEG2000_PGOD_RPCL:
    for (reslevelno = 0; reslevelno < codsty->nreslevels; reslevelno++) {
        int precno;
        step_x = 30;
        step_y = 30;
        for (compno = 0; compno < s->ncomponents; compno++) {
            Jpeg2000Component *comp     = tile->comp + compno;
            if (reslevelno < codsty->nreslevels) {
                uint8_t reducedresno = codsty->nreslevels - 1 -reslevelno; //  ==> N_L - r
                Jpeg2000ResLevel *rlevel = comp->reslevel + reslevelno;
                step_x = FFMIN(step_x, rlevel->log2_prec_width  + reducedresno);
                step_y = FFMIN(step_y, rlevel->log2_prec_height + reducedresno);
            }
        }

        step_x = 1<<step_x;
        step_y = 1<<step_y;
        for (y = tile_coord[1][0]; y < tile_coord[1][1]; y = (y/step_y + 1)*step_y) {
            for (x = tile_coord[0][0]; x < tile_coord[0][1]; x = (x/step_x + 1)*step_x) {
                for (compno = 0; compno < s->ncomponents; compno++) {
                    Jpeg2000Component *comp     = tile->comp + compno;
                    uint8_t reducedresno = codsty->nreslevels - 1 -reslevelno; //  ==> N_L - r
                    Jpeg2000ResLevel *reslevel = comp->reslevel + reslevelno;
                    int log_subsampling[2] = { (compno+1&2)?s->chroma_shift[0]:0, (compno+1&2)?s->chroma_shift[1]:0};
                    unsigned prcx, prcy;
                    int trx0, try0;

                    trx0 = ff_jpeg2000_ceildivpow2(tile_coord[0][0], log_subsampling[0] + reducedresno);
                    try0 = ff_jpeg2000_ceildivpow2(tile_coord[1][0], log_subsampling[1] + reducedresno);

                    if (!(y % ((uint64_t)1 << (reslevel->log2_prec_height + reducedresno + log_subsampling[1])) == 0 ||
                        (y == tile_coord[1][0] && (try0 << reducedresno) % (1U << (reducedresno + reslevel->log2_prec_height)))))
                        continue;

                    if (!(x % ((uint64_t)1 << (reslevel->log2_prec_width + reducedresno + log_subsampling[0])) == 0 ||
                        (x == tile_coord[0][0] && (trx0 << reducedresno) % (1U << (reducedresno + reslevel->log2_prec_width)))))
                        continue;

                    // check if a precinct exists
                    prcx   = ff_jpeg2000_ceildivpow2(x, log_subsampling[0] + reducedresno) >> reslevel->log2_prec_width;
                    prcy   = ff_jpeg2000_ceildivpow2(y, log_subsampling[1] + reducedresno) >> reslevel->log2_prec_height;
                    prcx  -= ff_jpeg2000_ceildivpow2(comp->coord_o[0][0], reducedresno) >> reslevel->log2_prec_width;
                    prcy  -= ff_jpeg2000_ceildivpow2(comp->coord_o[1][0], reducedresno) >> reslevel->log2_prec_height;
                    precno = prcx + reslevel->num_precincts_x * prcy;

                    if (prcx >= reslevel->num_precincts_x || prcy >= reslevel->num_precincts_y) {
                        av_log(s->avctx, AV_LOG_WARNING, "prc %d %d outside limits %d %d\n",
                               prcx, prcy, reslevel->num_precincts_x, reslevel->num_precincts_y);
                        continue;
                    }
                    for (layno = 0; layno < nlayers; layno++) {
                        if ((ret = encode_packet(s, reslevel, layno, precno, qntsty->expn + (reslevelno ? 3*reslevelno-2 : 0),
                                qntsty->nguardbits, packetno++, nlayers)) < 0)
                            return ret;
                        }
                    }
                }
            }
    }
    break;
    case JPEG2000_PGOD_PCRL:
        step_x = 32;
        step_y = 32;
        for (compno = 0; compno < s->ncomponents; compno++) {
            Jpeg2000Component *comp     = tile->comp + compno;

            for (reslevelno = 0; reslevelno < codsty->nreslevels; reslevelno++) {
                uint8_t reducedresno = codsty->nreslevels - 1 -reslevelno; //  ==> N_L - r
                Jpeg2000ResLevel *rlevel = comp->reslevel + reslevelno;
                step_x = FFMIN(step_x, rlevel->log2_prec_width  + reducedresno);
                step_y = FFMIN(step_y, rlevel->log2_prec_height + reducedresno);
            }
        }
        if (step_x >= 31 || step_y >= 31){
            avpriv_request_sample(s->avctx, "PCRL with large step");
            return AVERROR_PATCHWELCOME;
        }
        step_x = 1<<step_x;
        step_y = 1<<step_y;

        for (y = tile_coord[1][0]; y < tile_coord[1][1]; y = (y/step_y + 1)*step_y) {
            for (x = tile_coord[0][0]; x < tile_coord[0][1]; x = (x/step_x + 1)*step_x) {
                for (compno = 0; compno < s->ncomponents; compno++) {
                    Jpeg2000Component *comp     = tile->comp + compno;
                    int log_subsampling[2] = { (compno+1&2)?s->chroma_shift[0]:0, (compno+1&2)?s->chroma_shift[1]:0};

                    for (reslevelno = 0; reslevelno < codsty->nreslevels; reslevelno++) {
                        unsigned prcx, prcy;
                        int precno;
                        uint8_t reducedresno = codsty->nreslevels - 1 -reslevelno; //  ==> N_L - r
                        Jpeg2000ResLevel *reslevel = comp->reslevel + reslevelno;
                        int trx0, try0;

                        trx0 = ff_jpeg2000_ceildivpow2(tile_coord[0][0], log_subsampling[0] + reducedresno);
                        try0 = ff_jpeg2000_ceildivpow2(tile_coord[1][0], log_subsampling[1] + reducedresno);

                        if (!(y % ((uint64_t)1 << (reslevel->log2_prec_height + reducedresno + log_subsampling[1])) == 0 ||
                            (y == tile_coord[1][0] && (try0 << reducedresno) % (1U << (reducedresno + reslevel->log2_prec_height)))))
                            continue;

                        if (!(x % ((uint64_t)1 << (reslevel->log2_prec_width + reducedresno + log_subsampling[0])) == 0 ||
                            (x == tile_coord[0][0] && (trx0 << reducedresno) % (1U << (reducedresno + reslevel->log2_prec_width)))))
                            continue;

                        // check if a precinct exists
                        prcx   = ff_jpeg2000_ceildivpow2(x, log_subsampling[0] + reducedresno) >> reslevel->log2_prec_width;
                        prcy   = ff_jpeg2000_ceildivpow2(y, log_subsampling[1] + reducedresno) >> reslevel->log2_prec_height;
                        prcx  -= ff_jpeg2000_ceildivpow2(comp->coord_o[0][0], reducedresno) >> reslevel->log2_prec_width;
                        prcy  -= ff_jpeg2000_ceildivpow2(comp->coord_o[1][0], reducedresno) >> reslevel->log2_prec_height;

                        precno = prcx + reslevel->num_precincts_x * prcy;

                        if (prcx >= reslevel->num_precincts_x || prcy >= reslevel->num_precincts_y) {
                            av_log(s->avctx, AV_LOG_WARNING, "prc %d %d outside limits %d %d\n",
                                   prcx, prcy, reslevel->num_precincts_x, reslevel->num_precincts_y);
                            continue;
                        }
                        for (layno = 0; layno < nlayers; layno++) {
                            if ((ret = encode_packet(s, reslevel, layno, precno, qntsty->expn + (reslevelno ? 3*reslevelno-2 : 0),
                                    qntsty->nguardbits, packetno++, nlayers)) < 0)
                                return ret;
                        }
                    }
                }
            }
        }
    break;
    case JPEG2000_PGOD_CPRL:
        for (compno = 0; compno < s->ncomponents; compno++) {
            Jpeg2000Component *comp     = tile->comp + compno;
            int log_subsampling[2] = { (compno+1&2)?s->chroma_shift[0]:0, (compno+1&2)?s->chroma_shift[1]:0};
            step_x = 32;
            step_y = 32;

            for (reslevelno = 0; reslevelno < codsty->nreslevels; reslevelno++) {
                uint8_t reducedresno = codsty->nreslevels - 1 -reslevelno; //  ==> N_L - r
                Jpeg2000ResLevel *rlevel = comp->reslevel + reslevelno;
                step_x = FFMIN(step_x, rlevel->log2_prec_width  + reducedresno);
                step_y = FFMIN(step_y, rlevel->log2_prec_height + reducedresno);
            }
            if (step_x >= 31 || step_y >= 31){
                avpriv_request_sample(s->avctx, "CPRL with large step");
                return AVERROR_PATCHWELCOME;
            }
            step_x = 1<<step_x;
            step_y = 1<<step_y;

            for (y = tile_coord[1][0]; y < tile_coord[1][1]; y = (y/step_y + 1)*step_y) {
                for (x = tile_coord[0][0]; x < tile_coord[0][1]; x = (x/step_x + 1)*step_x) {
                    for (reslevelno = 0; reslevelno < codsty->nreslevels; reslevelno++) {
                        unsigned prcx, prcy;
                        int precno;
                        int trx0, try0;
                        uint8_t reducedresno = codsty->nreslevels - 1 -reslevelno; //  ==> N_L - r
                        Jpeg2000ResLevel *reslevel = comp->reslevel + reslevelno;

                        trx0 = ff_jpeg2000_ceildivpow2(tile_coord[0][0], log_subsampling[0] + reducedresno);
                        try0 = ff_jpeg2000_ceildivpow2(tile_coord[1][0], log_subsampling[1] + reducedresno);

                        if (!(y % ((uint64_t)1 << (reslevel->log2_prec_height + reducedresno + log_subsampling[1])) == 0 ||
                            (y == tile_coord[1][0] && (try0 << reducedresno) % (1U << (reducedresno + reslevel->log2_prec_height)))))
                            continue;

                        if (!(x % ((uint64_t)1 << (reslevel->log2_prec_width + reducedresno + log_subsampling[0])) == 0 ||
                            (x == tile_coord[0][0] && (trx0 << reducedresno) % (1U << (reducedresno + reslevel->log2_prec_width)))))
                            continue;

                        // check if a precinct exists
                        prcx   = ff_jpeg2000_ceildivpow2(x, log_subsampling[0] + reducedresno) >> reslevel->log2_prec_width;
                        prcy   = ff_jpeg2000_ceildivpow2(y, log_subsampling[1] + reducedresno) >> reslevel->log2_prec_height;
                        prcx  -= ff_jpeg2000_ceildivpow2(comp->coord_o[0][0], reducedresno) >> reslevel->log2_prec_width;
                        prcy  -= ff_jpeg2000_ceildivpow2(comp->coord_o[1][0], reducedresno) >> reslevel->log2_prec_height;

                        precno = prcx + reslevel->num_precincts_x * prcy;

                        if (prcx >= reslevel->num_precincts_x || prcy >= reslevel->num_precincts_y) {
                            av_log(s->avctx, AV_LOG_WARNING, "prc %d %d outside limits %d %d\n",
                                   prcx, prcy, reslevel->num_precincts_x, reslevel->num_precincts_y);
                            continue;
                        }
                        for (layno = 0; layno < nlayers; layno++) {
                            if ((ret = encode_packet(s, reslevel, layno, precno, qntsty->expn + (reslevelno ? 3*reslevelno-2 : 0),
                                    qntsty->nguardbits, packetno++, nlayers)) < 0)
                                return ret;
                        }
                    }
                }
            }
        }

    }

    av_log(s->avctx, AV_LOG_DEBUG, "after tier2\n");
    return 0;
}

static void makelayer(Jpeg2000EncoderContext *s, int layno, double thresh, Jpeg2000Tile* tile, int final)
{
    int compno, resno, bandno, precno, cblkno;
    int passno;

    for (compno = 0; compno < s->ncomponents; compno++) {
        Jpeg2000Component *comp = &tile->comp[compno];

        for (resno = 0; resno < s->codsty.nreslevels; resno++) {
            Jpeg2000ResLevel *reslevel = comp->reslevel + resno;

            for (precno = 0; precno < reslevel->num_precincts_x * reslevel->num_precincts_y; precno++){
                for (bandno = 0; bandno < reslevel->nbands ; bandno++){
                    Jpeg2000Band *band = reslevel->band + bandno;
                    Jpeg2000Prec *prec = band->prec + precno;

                    for (cblkno = 0; cblkno < prec->nb_codeblocks_height * prec->nb_codeblocks_width; cblkno++){
                        Jpeg2000Cblk *cblk = prec->cblk + cblkno;
                        Jpeg2000Layer *layer = &cblk->layers[layno];
                        int n;

                        if (layno == 0) {
                            cblk->ninclpasses = 0;
                        }

                        n = cblk->ninclpasses;

                        if (thresh < 0) {
                            n = cblk->npasses;
                        } else {
                            for (passno = cblk->ninclpasses; passno < cblk->npasses; passno++) {
                                int32_t dr;
                                double dd;
                                Jpeg2000Pass *pass = &cblk->passes[passno];

                                if (n == 0) {
                                    dr = pass->rate;
                                    dd = pass->disto;
                                } else {
                                    dr = pass->rate - cblk->passes[n - 1].rate;
                                    dd = pass->disto - cblk->passes[n-1].disto;
                                }

                                if (!dr) {
                                    if (dd != 0.0) {
                                        n = passno + 1;
                                    }
                                    continue;
                                }

                                if (thresh - (dd / dr) < DBL_EPSILON)
                                    n = passno + 1;
                            }
                        }
                        layer->npasses = n - cblk->ninclpasses;
                        layer->cum_passes = n;

                        if (layer->npasses == 0) {
                            layer->disto = 0;
                            layer->data_len = 0;
                            continue;
                        }

                        if (cblk->ninclpasses == 0) {
                            layer->data_len = cblk->passes[n - 1].rate;
                            layer->data_start = cblk->data;
                            layer->disto = cblk->passes[n - 1].disto;
                        } else {
                            layer->data_len = cblk->passes[n - 1].rate - cblk->passes[cblk->ninclpasses - 1].rate;
                            layer->data_start = cblk->data + cblk->passes[cblk->ninclpasses - 1].rate;
                            layer->disto = cblk->passes[n - 1].disto -
                                           cblk->passes[cblk->ninclpasses - 1].disto;
                        }
                        if (final) {
                            cblk->ninclpasses = n;
                        }
                    }
                }
            }
        }
    }
}

static void makelayers(Jpeg2000EncoderContext *s, Jpeg2000Tile *tile)
{
    int precno, compno, reslevelno, bandno, cblkno, passno, layno;
    int i;
    double min = DBL_MAX;
    double max = 0;
    double thresh;

    Jpeg2000CodingStyle *codsty = &s->codsty;

    for (compno = 0; compno < s->ncomponents; compno++){
        Jpeg2000Component *comp = tile->comp + compno;

        for (reslevelno = 0; reslevelno < codsty->nreslevels; reslevelno++){
            Jpeg2000ResLevel *reslevel = comp->reslevel + reslevelno;

            for (precno = 0; precno < reslevel->num_precincts_x * reslevel->num_precincts_y; precno++){
                for (bandno = 0; bandno < reslevel->nbands ; bandno++){
                    Jpeg2000Band *band = reslevel->band + bandno;
                    Jpeg2000Prec *prec = band->prec + precno;

                    for (cblkno = 0; cblkno < prec->nb_codeblocks_height * prec->nb_codeblocks_width; cblkno++){
                        Jpeg2000Cblk *cblk = prec->cblk + cblkno;
                        for (passno = 0; passno < cblk->npasses; passno++) {
                            Jpeg2000Pass *pass = &cblk->passes[passno];
                            int dr;
                            double dd, drslope;

                            if (passno == 0) {
                                dr = (int32_t)pass->rate;
                                dd = pass->disto;
                            } else {
                                dr = (int32_t)(pass->rate - cblk->passes[passno - 1].rate);
                                dd = pass->disto - cblk->passes[passno - 1].disto;
                            }

                            if (dr <= 0)
                                continue;

                            drslope = dd / dr;
                            if (drslope < min)
                                min = drslope;

                            if (drslope > max)
                                max = drslope;
                        }
                    }
                }
            }
        }
    }

    for (layno = 0; layno < s->nlayers; layno++) {
        double lo = min;
        double hi = max;
        double stable_thresh = 0.0;
        double good_thresh = 0.0;
        if (!s->layer_rates[layno]) {
            good_thresh = -1.0;
        } else {
            for (i = 0; i < 128; i++) {
                uint8_t *stream_pos = s->buf;
                int ret;
                thresh = (lo + hi) / 2;
                makelayer(s, layno, thresh, tile, 0);
                ret = encode_packets(s, tile, (int)(tile - s->tile), layno + 1);
                memset(stream_pos, 0, s->buf - stream_pos);
                if ((s->buf - stream_pos > ceil(tile->layer_rates[layno])) || ret < 0) {
                    lo = thresh;
                    s->buf = stream_pos;
                    continue;
                }
                hi = thresh;
                stable_thresh = thresh;
                s->buf = stream_pos;
            }
        }
        if (good_thresh >= 0.0)
            good_thresh = stable_thresh == 0.0 ? thresh : stable_thresh;
        makelayer(s, layno, good_thresh, tile, 1);
    }
}

static int getcut(Jpeg2000Cblk *cblk, uint64_t lambda)
{
    int passno, res = 0;
    for (passno = 0; passno < cblk->npasses; passno++){
        int dr;
        int64_t dd;

        dr = cblk->passes[passno].rate
           - (res ? cblk->passes[res-1].rate : 0);
        dd = cblk->passes[passno].disto
           - (res ? cblk->passes[res-1].disto : 0);

        if (dd  >= dr * lambda)
            res = passno+1;
    }
    return res;
}

static void truncpasses(Jpeg2000EncoderContext *s, Jpeg2000Tile *tile)
{
    int precno, compno, reslevelno, bandno, cblkno, lev;
    Jpeg2000CodingStyle *codsty = &s->codsty;

    for (compno = 0; compno < s->ncomponents; compno++){
        Jpeg2000Component *comp = tile->comp + compno;

        for (reslevelno = 0, lev = codsty->nreslevels-1; reslevelno < codsty->nreslevels; reslevelno++, lev--){
            Jpeg2000ResLevel *reslevel = comp->reslevel + reslevelno;

            for (precno = 0; precno < reslevel->num_precincts_x * reslevel->num_precincts_y; precno++){
                for (bandno = 0; bandno < reslevel->nbands ; bandno++){
                    int bandpos = bandno + (reslevelno > 0);
                    Jpeg2000Band *band = reslevel->band + bandno;
                    Jpeg2000Prec *prec = band->prec + precno;

                    int64_t dwt_norm = dwt_norms[codsty->transform == FF_DWT53][bandpos][lev] * (int64_t)band->i_stepsize >> 15;
                    int64_t lambda_prime = s->lambda ? av_rescale(s->lambda, 1 << WMSEDEC_SHIFT, dwt_norm * dwt_norm) : 0;
                    for (cblkno = 0; cblkno < prec->nb_codeblocks_height * prec->nb_codeblocks_width; cblkno++) {
                        Jpeg2000Cblk *cblk = prec->cblk + cblkno;

                        cblk->ninclpasses = s->lambda ? getcut(cblk, lambda_prime) : cblk->npasses;
                        cblk->layers[0].data_start = cblk->data;
                        cblk->layers[0].cum_passes = cblk->ninclpasses;
                        cblk->layers[0].npasses = cblk->ninclpasses;
                        if (cblk->ninclpasses)
                            cblk->layers[0].data_len = cblk->passes[cblk->ninclpasses - 1].rate;
                    }
                }
            }
        }
    }
}

static int encode_tile_phase1(Jpeg2000EncoderContext *s, int tileno, int threadnr)
{
    Jpeg2000Tile *tile = s->tile + tileno;
    J2kEncWorker *worker = &s->workers[threadnr];
    int compno, ret;

    if (worker->error < 0)
        return worker->error;

    if (!s->planar && s->ncomponents > 1)
        copy_tile_packed(s, tile);

    for (compno = 0; compno < s->ncomponents; compno++) {
        Jpeg2000Component *comp = tile->comp + compno;
        if (s->planar || s->ncomponents == 1)
            copy_comp(s, comp, compno);
        if ((ret = ff_dwt_encode(&comp->dwt, comp->i_data)) < 0) {
            worker->error = ret;
            return ret;
        }
    }

    for (int i = tile->task_start; i < tile->task_start + tile->task_count; i++) {
        ret = encode_cblk_task(s, worker, &s->cblk_tasks[i]);
        if (ret < 0) {
            worker->error = ret;
            return ret;
        }
    }
    return 0;
}

static int encode_tile_phase1_job(AVCodecContext *avctx, void *arg, int jobnr, int threadnr)
{
    Jpeg2000EncoderContext *s = arg;
    return encode_tile_phase1(s, jobnr, threadnr);
}

static int copy_packed_tile_job(AVCodecContext *avctx, void *arg, int jobnr, int threadnr)
{
    Jpeg2000EncoderContext *s = arg;
    copy_tile_packed(s, s->tile + jobnr);
    return 0;
}

static int dwt_comp_job(AVCodecContext *avctx, void *arg, int jobnr, int threadnr)
{
    Jpeg2000EncoderContext *s = arg;
    J2kEncWorker *worker = &s->workers[threadnr];
    int tileno = jobnr / s->ncomponents;
    int compno = jobnr % s->ncomponents;
    Jpeg2000Component *comp = s->tile[tileno].comp + compno;
    int ret;

    if (worker->error < 0)
        return worker->error;

    if (s->planar || s->ncomponents == 1)
        copy_comp(s, comp, compno);

    ret = ff_dwt_encode(&comp->dwt, comp->i_data);
    if (ret < 0)
        worker->error = ret;
    return ret;
}

static int encode_cblk_chunk_job(AVCodecContext *avctx, void *arg, int jobnr, int threadnr)
{
    Jpeg2000EncoderContext *s = arg;
    J2kEncWorker *worker = &s->workers[threadnr];
    int start = jobnr * s->cblk_chunk;
    int end   = FFMIN(start + s->cblk_chunk, s->nb_cblk_tasks);

    if (worker->error < 0)
        return worker->error;

    for (int i = start; i < end; i++) {
        int ret = encode_cblk_task(s, worker, &s->cblk_tasks[i]);
        if (ret < 0) {
            worker->error = ret;
            return ret;
        }
    }
    return 0;
}

static void cleanup(Jpeg2000EncoderContext *s)
{
    int tileno, compno;
    Jpeg2000CodingStyle *codsty = &s->codsty;

    /* Detach arena-owned pointers before ff_jpeg2000_cleanup() calls av_freep() */
    for (int i = 0; i < s->nb_cblk_tasks; i++) {
        s->cblk_tasks[i].cblk->data   = NULL;
        s->cblk_tasks[i].cblk->passes = NULL;
    }
    av_freep(&s->cblk_tasks);
    s->nb_cblk_tasks = 0;

    if (s->workers) {
        for (int w = 0; w < s->nb_workers; w++)
            j2k_arena_free(&s->workers[w].arena);
        av_freep(&s->workers);
    }
    s->nb_workers = 0;

    if (!s->tile)
        return;
    for (tileno = 0; tileno < s->numXtiles * s->numYtiles; tileno++) {
        if (s->tile[tileno].comp) {
            for (compno = 0; compno < s->ncomponents; compno++) {
                Jpeg2000Component *comp = s->tile[tileno].comp + compno;
                ff_jpeg2000_cleanup(comp, codsty);
            }
            av_freep(&s->tile[tileno].comp);
        }
        av_freep(&s->tile[tileno].layer_rates);
    }
    av_freep(&s->tile);
}

static void update_size(uint8_t *size, const uint8_t *end)
{
    AV_WB32(size, end-size);
}

static int encode_frame(AVCodecContext *avctx, AVPacket *pkt,
                        const AVFrame *pict, int *got_packet)
{
    int tileno, ret;
    Jpeg2000EncoderContext *s = avctx->priv_data;
    uint8_t *chunkstart, *jp2cstart, *jp2hstart;
    const AVPixFmtDescriptor *desc = av_pix_fmt_desc_get(avctx->pix_fmt);

    if ((ret = ff_alloc_packet(avctx, pkt, avctx->width*avctx->height*9 + FF_INPUT_BUFFER_MIN_SIZE)) < 0)
        return ret;

    // init:
    s->buf = s->buf_start = pkt->data;
    s->buf_end = pkt->data + pkt->size;

    s->picture = pict;

    s->lambda = s->picture->quality * LAMBDA_SCALE;

    {
        int nb_tiles = s->numXtiles * s->numYtiles;
        for (int w = 0; w < s->nb_workers; w++) {
            j2k_arena_reset(&s->workers[w].arena);
            s->workers[w].error = 0;
        }

        /* Phase 1: Dual-Granularity Slice-MT (Copy + Forward 2D DWT + Tier-1 EBCOT) */
        if (s->nb_workers <= 1) {
            for (tileno = 0; tileno < nb_tiles; tileno++) {
                ret = encode_tile_phase1(s, tileno, 0);
                if (ret < 0)
                    return ret;
            }
        } else if (nb_tiles >= 2 * s->nb_workers) {
            avctx->execute2(avctx, encode_tile_phase1_job, s, NULL, nb_tiles);
            for (int w = 0; w < s->nb_workers; w++)
                if (s->workers[w].error < 0)
                    return s->workers[w].error;
        } else {
            if (!s->planar && s->ncomponents > 1) {
                if (nb_tiles > 1)
                    avctx->execute2(avctx, copy_packed_tile_job, s, NULL, nb_tiles);
                else
                    copy_tile_packed(s, s->tile);
            }
            avctx->execute2(avctx, dwt_comp_job, s, NULL, nb_tiles * s->ncomponents);
            for (int w = 0; w < s->nb_workers; w++)
                if (s->workers[w].error < 0)
                    return s->workers[w].error;

            if (s->nb_cblk_tasks > 0) {
                int chunk = (s->nb_cblk_tasks >= 512 * s->nb_workers) ? 32 : 16;
                int nb_jobs = (s->nb_cblk_tasks + chunk - 1) / chunk;
                s->cblk_chunk = chunk;
                avctx->execute2(avctx, encode_cblk_chunk_job, s, NULL, nb_jobs);
                for (int w = 0; w < s->nb_workers; w++)
                    if (s->workers[w].error < 0)
                        return s->workers[w].error;
            }
        }
    }

    if (s->format == CODEC_JP2) {
        av_assert0(s->buf == pkt->data);

        bytestream_put_be32(&s->buf, 0x0000000C);
        bytestream_put_be32(&s->buf, 0x6A502020);
        bytestream_put_be32(&s->buf, 0x0D0A870A);

        chunkstart = s->buf;
        bytestream_put_be32(&s->buf, 0);
        bytestream_put_buffer(&s->buf, "ftyp", 4);
        bytestream_put_buffer(&s->buf, "jp2\040\040", 4);
        bytestream_put_be32(&s->buf, 0);
        bytestream_put_buffer(&s->buf, "jp2\040", 4);
        update_size(chunkstart, s->buf);

        jp2hstart = s->buf;
        bytestream_put_be32(&s->buf, 0);
        bytestream_put_buffer(&s->buf, "jp2h", 4);

        chunkstart = s->buf;
        bytestream_put_be32(&s->buf, 0);
        bytestream_put_buffer(&s->buf, "ihdr", 4);
        bytestream_put_be32(&s->buf, avctx->height);
        bytestream_put_be32(&s->buf, avctx->width);
        bytestream_put_be16(&s->buf, s->ncomponents);
        bytestream_put_byte(&s->buf, s->cbps[0]);
        bytestream_put_byte(&s->buf, 7);
        bytestream_put_byte(&s->buf, 0);
        bytestream_put_byte(&s->buf, 0);
        update_size(chunkstart, s->buf);

        chunkstart = s->buf;
        bytestream_put_be32(&s->buf, 0);
        bytestream_put_buffer(&s->buf, "colr", 4);
        bytestream_put_byte(&s->buf, 1);
        bytestream_put_byte(&s->buf, 0);
        bytestream_put_byte(&s->buf, 0);
        if ((desc->flags & AV_PIX_FMT_FLAG_RGB) || avctx->pix_fmt == AV_PIX_FMT_PAL8) {
            bytestream_put_be32(&s->buf, 16);
        } else if (s->ncomponents == 1) {
            bytestream_put_be32(&s->buf, 17);
        } else {
            bytestream_put_be32(&s->buf, 18);
        }
        update_size(chunkstart, s->buf);
        if (avctx->pix_fmt == AV_PIX_FMT_PAL8) {
            int i;
            const uint8_t *palette = pict->data[1];
            chunkstart = s->buf;
            bytestream_put_be32(&s->buf, 0);
            bytestream_put_buffer(&s->buf, "pclr", 4);
            bytestream_put_be16(&s->buf, AVPALETTE_COUNT);
            bytestream_put_byte(&s->buf, 3); // colour channels
            bytestream_put_be24(&s->buf, 0x070707); //colour depths
            for (i = 0; i < AVPALETTE_COUNT; i++) {
                bytestream_put_be24(&s->buf, HAVE_BIGENDIAN ? AV_RB24(palette + 1) : AV_RL24(palette));
                palette += 4;
            }
            update_size(chunkstart, s->buf);
            chunkstart = s->buf;
            bytestream_put_be32(&s->buf, 0);
            bytestream_put_buffer(&s->buf, "cmap", 4);
            for (i = 0; i < 3; i++) {
                bytestream_put_be16(&s->buf, 0); // component
                bytestream_put_byte(&s->buf, 1); // palette mapping
                bytestream_put_byte(&s->buf, i); // index
            }
            update_size(chunkstart, s->buf);
        }
        update_size(jp2hstart, s->buf);

        jp2cstart = s->buf;
        bytestream_put_be32(&s->buf, 0);
        bytestream_put_buffer(&s->buf, "jp2c", 4);
    }

    if (s->buf_end - s->buf < 2)
        return -1;
    bytestream_put_be16(&s->buf, JPEG2000_SOC);
    if ((ret = put_siz(s)) < 0)
        return ret;
    if ((ret = put_cod(s)) < 0)
        return ret;
    if ((ret = put_qcd(s, 0)) < 0)
        return ret;
    if ((ret = put_com(s, 0)) < 0)
        return ret;

    for (tileno = 0; tileno < s->numXtiles * s->numYtiles; tileno++) {
        Jpeg2000Tile *tile = s->tile + tileno;
        uint8_t *psotptr;
        if (!(psotptr = put_sot(s, tileno)))
            return -1;
        if (s->buf_end - s->buf < 2)
            return -1;
        bytestream_put_be16(&s->buf, JPEG2000_SOD);
        if (s->compression_rate_enc)
            makelayers(s, tile);
        else
            truncpasses(s, tile);
        if ((ret = encode_packets(s, tile, tileno, s->nlayers)) < 0)
            return ret;
        bytestream_put_be32(&psotptr, s->buf - psotptr + 6);
    }
    if (s->buf_end - s->buf < 2)
        return -1;
    bytestream_put_be16(&s->buf, JPEG2000_EOC);

    if (s->format == CODEC_JP2)
        update_size(jp2cstart, s->buf);

    av_log(s->avctx, AV_LOG_DEBUG, "end\n");
    pkt->size = s->buf - s->buf_start;
    *got_packet = 1;

    return 0;
}

static int parse_layer_rates(Jpeg2000EncoderContext *s)
{
    int i;
    char *token;
    char *saveptr = NULL;
    int rate;
    int nlayers = 0;
    if (!s->lr_str) {
        s->nlayers = 1;
        s->layer_rates[0] = 0;
        s->compression_rate_enc = 0;
        return 0;
    }

    token = av_strtok(s->lr_str, ",", &saveptr);
    if (token && (rate = strtol(token, NULL, 10))) {
            s->layer_rates[0] = rate <= 1 ? 0:rate;
            nlayers++;
    } else {
            return AVERROR_INVALIDDATA;
    }

    while (1) {
        token = av_strtok(NULL, ",", &saveptr);
        if (!token)
            break;
        if (rate = strtol(token, NULL, 10)) {
            if (nlayers >= 100) {
                return AVERROR_INVALIDDATA;
            }
            s->layer_rates[nlayers] = rate <= 1 ? 0:rate;
            nlayers++;
        } else {
            return AVERROR_INVALIDDATA;
        }
    }

    for (i = 1; i < nlayers; i++) {
        if (s->layer_rates[i] >= s->layer_rates[i-1]) {
            return AVERROR_INVALIDDATA;
        }
    }
    s->nlayers = nlayers;
    s->compression_rate_enc = 1;
    return 0;
}

static av_cold int j2kenc_init(AVCodecContext *avctx)
{
    static AVOnce init_static_once = AV_ONCE_INIT;
    int i, ret;
    Jpeg2000EncoderContext *s = avctx->priv_data;
    Jpeg2000CodingStyle *codsty = &s->codsty;
    Jpeg2000QuantStyle  *qntsty = &s->qntsty;
    const AVPixFmtDescriptor *desc = av_pix_fmt_desc_get(avctx->pix_fmt);

    s->avctx = avctx;
    av_log(s->avctx, AV_LOG_DEBUG, "init\n");
    if (parse_layer_rates(s)) {
        av_log(avctx, AV_LOG_WARNING, "Layer rates invalid. Encoding with 1 layer based on quality metric.\n");
        s->nlayers = 1;
        s->layer_rates[0] = 0;
        s->compression_rate_enc = 0;
    }

    if (avctx->pix_fmt == AV_PIX_FMT_PAL8 && (s->pred != FF_DWT97_INT || s->format != CODEC_JP2)) {
        av_log(s->avctx, AV_LOG_WARNING, "Forcing lossless jp2 for pal8\n");
        s->pred = 1;
        s->format = CODEC_JP2;
    }

    // defaults:
    // TODO: implement setting non-standard precinct size
    memset(codsty->log2_prec_widths , 15, sizeof(codsty->log2_prec_widths ));
    memset(codsty->log2_prec_heights, 15, sizeof(codsty->log2_prec_heights));
    codsty->nreslevels2decode=
    codsty->nreslevels       = 7;
    codsty->nlayers          = s->nlayers;
    codsty->log2_cblk_width  = 4;
    codsty->log2_cblk_height = 4;
    codsty->transform        = s->pred ? FF_DWT53 : FF_DWT97_INT;

    qntsty->nguardbits       = 1;

    if ((s->tile_width  & (s->tile_width -1)) ||
        (s->tile_height & (s->tile_height-1))) {
        av_log(avctx, AV_LOG_WARNING, "Tile dimension not a power of 2\n");
    }

    if (codsty->transform == FF_DWT53)
        qntsty->quantsty = JPEG2000_QSTY_NONE;
    else
        qntsty->quantsty = JPEG2000_QSTY_SE;

    s->width = avctx->width;
    s->height = avctx->height;

    s->ncomponents = desc->nb_components;
    for (i = 0; i < 4; i++) {
        s->cbps[i] = desc->comp[i].depth;
        s->comp_remap[i] = i; //default
    }

    if ((desc->flags & AV_PIX_FMT_FLAG_PLANAR) && s->ncomponents > 1) {
        s->planar = 1;
        ret = av_pix_fmt_get_chroma_sub_sample(avctx->pix_fmt,
                                               s->chroma_shift, s->chroma_shift + 1);
        if (ret)
            return ret;
        if (desc->flags & AV_PIX_FMT_FLAG_RGB) {
            s->comp_remap[0] = 2;
            s->comp_remap[1] = 0;
            s->comp_remap[2] = 1;
        }
    }

    ff_thread_once(&init_static_once, init_luts);
    ff_jpeg2000dsp_init(&s->dsp);

    s->nb_workers = (avctx->active_thread_type & FF_THREAD_SLICE) ? FFMAX(avctx->thread_count, 1) : 1;
    s->workers = av_calloc(s->nb_workers, sizeof(*s->workers));
    if (!s->workers)
        return AVERROR(ENOMEM);
    for (i = 0; i < s->nb_workers; i++)
        s->workers[i].t1.stride = (1 << codsty->log2_cblk_width) + 2;

    init_quantization(s);
    if ((ret = init_tiles(s)) < 0)
        return ret;

    av_log(s->avctx, AV_LOG_DEBUG, "after init\n");

    return 0;
}

static int j2kenc_destroy(AVCodecContext *avctx)
{
    Jpeg2000EncoderContext *s = avctx->priv_data;

    cleanup(s);
    return 0;
}

// taken from the libopenjpeg wrapper so it matches

#define OFFSET(x) offsetof(Jpeg2000EncoderContext, x)
#define VE AV_OPT_FLAG_VIDEO_PARAM | AV_OPT_FLAG_ENCODING_PARAM
static const AVOption options[] = {
    { "format",        "Codec Format",      OFFSET(format),        AV_OPT_TYPE_INT,   { .i64 = CODEC_JP2   }, CODEC_J2K, CODEC_JP2,   VE, .unit = "format"      },
    { "j2k",           NULL,                0,                     AV_OPT_TYPE_CONST, { .i64 = CODEC_J2K   }, 0,         0,           VE, .unit = "format"      },
    { "jp2",           NULL,                0,                     AV_OPT_TYPE_CONST, { .i64 = CODEC_JP2   }, 0,         0,           VE, .unit = "format"      },
    { "tile_width",    "Tile Width",        OFFSET(tile_width),    AV_OPT_TYPE_INT,   { .i64 = 256         }, 1,     1<<30,           VE, },
    { "tile_height",   "Tile Height",       OFFSET(tile_height),   AV_OPT_TYPE_INT,   { .i64 = 256         }, 1,     1<<30,           VE, },
    { "pred",          "DWT Type",          OFFSET(pred),          AV_OPT_TYPE_INT,   { .i64 = 0           }, 0,         1,           VE, .unit = "pred"        },
    { "dwt97int",      NULL,                0,                     AV_OPT_TYPE_CONST, { .i64 = 0           }, INT_MIN, INT_MAX,       VE, .unit = "pred"        },
    { "dwt53",         NULL,                0,                     AV_OPT_TYPE_CONST, { .i64 = 1           }, INT_MIN, INT_MAX,       VE, .unit = "pred"        },
    { "sop",           "SOP marker",        OFFSET(sop),           AV_OPT_TYPE_INT,   { .i64 = 0           }, 0,         1,           VE, },
    { "eph",           "EPH marker",        OFFSET(eph),           AV_OPT_TYPE_INT,   { .i64 = 0           }, 0,         1,           VE, },
    { "prog",          "Progression Order", OFFSET(prog),          AV_OPT_TYPE_INT,   { .i64 = 0           }, JPEG2000_PGOD_LRCP,         JPEG2000_PGOD_CPRL,           VE, .unit = "prog" },
    { "lrcp",          NULL,                0,                     AV_OPT_TYPE_CONST,  { .i64 = JPEG2000_PGOD_LRCP }, 0,         0,           VE, .unit = "prog" },
    { "rlcp",          NULL,                0,                     AV_OPT_TYPE_CONST,  { .i64 = JPEG2000_PGOD_RLCP }, 0,         0,           VE, .unit = "prog" },
    { "rpcl",          NULL,                0,                     AV_OPT_TYPE_CONST,  { .i64 = JPEG2000_PGOD_RPCL }, 0,         0,           VE, .unit = "prog" },
    { "pcrl",          NULL,                0,                     AV_OPT_TYPE_CONST,  { .i64 = JPEG2000_PGOD_PCRL }, 0,         0,           VE, .unit = "prog" },
    { "cprl",          NULL,                0,                     AV_OPT_TYPE_CONST,  { .i64 = JPEG2000_PGOD_CPRL }, 0,         0,           VE, .unit = "prog" },
    { "layer_rates",   "Layer Rates",       OFFSET(lr_str),        AV_OPT_TYPE_STRING, { .str = NULL }, 0, 0, VE },
    { NULL }
};

static const AVClass j2k_class = {
    .class_name = "jpeg 2000 encoder",
    .item_name  = av_default_item_name,
    .option     = options,
    .version    = LIBAVUTIL_VERSION_INT,
};

const FFCodec ff_jpeg2000_encoder = {
    .p.name         = "jpeg2000",
    CODEC_LONG_NAME("JPEG 2000"),
    .p.type         = AVMEDIA_TYPE_VIDEO,
    .p.id           = AV_CODEC_ID_JPEG2000,
    .p.capabilities = AV_CODEC_CAP_DR1 | AV_CODEC_CAP_ENCODER_REORDERED_OPAQUE |
                      AV_CODEC_CAP_FRAME_THREADS | AV_CODEC_CAP_SLICE_THREADS,
    .priv_data_size = sizeof(Jpeg2000EncoderContext),
    .init           = j2kenc_init,
    FF_CODEC_ENCODE_CB(encode_frame),
    .close          = j2kenc_destroy,
    CODEC_PIXFMTS(
        AV_PIX_FMT_RGB24, AV_PIX_FMT_RGB48,
        AV_PIX_FMT_GBR24P,AV_PIX_FMT_GBRP9, AV_PIX_FMT_GBRP10, AV_PIX_FMT_GBRP12, AV_PIX_FMT_GBRP14, AV_PIX_FMT_GBRP16,
        AV_PIX_FMT_GRAY8, AV_PIX_FMT_GRAY9, AV_PIX_FMT_GRAY10, AV_PIX_FMT_GRAY12, AV_PIX_FMT_GRAY14, AV_PIX_FMT_GRAY16,
        AV_PIX_FMT_YUV420P, AV_PIX_FMT_YUV420P9, AV_PIX_FMT_YUV420P10, AV_PIX_FMT_YUV420P12, AV_PIX_FMT_YUV420P14, AV_PIX_FMT_YUV420P16,
        AV_PIX_FMT_YUV422P, AV_PIX_FMT_YUV422P9, AV_PIX_FMT_YUV422P10, AV_PIX_FMT_YUV422P12, AV_PIX_FMT_YUV422P14, AV_PIX_FMT_YUV422P16,
        AV_PIX_FMT_YUV444P, AV_PIX_FMT_YUV444P9, AV_PIX_FMT_YUV444P10, AV_PIX_FMT_YUV444P12, AV_PIX_FMT_YUV444P14, AV_PIX_FMT_YUV444P16,
        AV_PIX_FMT_YUV440P,                      AV_PIX_FMT_YUV440P10, AV_PIX_FMT_YUV440P12,
        AV_PIX_FMT_YUV411P,
        AV_PIX_FMT_YUV410P,
        AV_PIX_FMT_YA8,                                           AV_PIX_FMT_YA16,
        AV_PIX_FMT_RGBA,                                          AV_PIX_FMT_RGBA64,
        AV_PIX_FMT_GBRAP, AV_PIX_FMT_GBRAP10, AV_PIX_FMT_GBRAP12, AV_PIX_FMT_GBRAP16,
        AV_PIX_FMT_YUVA420P, AV_PIX_FMT_YUVA420P9, AV_PIX_FMT_YUVA420P10, AV_PIX_FMT_YUVA420P16,
        AV_PIX_FMT_YUVA422P, AV_PIX_FMT_YUVA422P9, AV_PIX_FMT_YUVA422P10, AV_PIX_FMT_YUVA422P16,
        AV_PIX_FMT_YUVA444P, AV_PIX_FMT_YUVA444P9, AV_PIX_FMT_YUVA444P10, AV_PIX_FMT_YUVA444P16,

        AV_PIX_FMT_PAL8),
    .color_ranges   = AVCOL_RANGE_MPEG,
    .p.priv_class   = &j2k_class,
    .caps_internal  = FF_CODEC_CAP_INIT_CLEANUP,
};
