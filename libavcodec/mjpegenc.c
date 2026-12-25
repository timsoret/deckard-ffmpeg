/*
 * MJPEG encoder
 * Copyright (c) 2000, 2001 Fabrice Bellard
 * Copyright (c) 2003 Alex Beregszaszi
 * Copyright (c) 2003-2004 Michael Niedermayer
 *
 * Support for external huffman table, various fixes (AVID workaround),
 * aspecting, new decode_frame mechanism and apple mjpeg-b support
 *                                  by Alex Beregszaszi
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

/**
 * @file
 * MJPEG encoder.
 */

#include "config_components.h"

#include "libavutil/intmath.h"
#include "libavutil/mem.h"
#include "libavutil/mem_internal.h"

#include "avcodec.h"
#include "codec_internal.h"
#include "jpegtables.h"
#include "mjpegenc_common.h"
#include "mjpegenc_huffman.h"
#include "mpegvideo.h"
#include "mjpeg.h"
#include "mjpegenc.h"
#include "mpegvideoenc.h"
#include "profiles.h"

/**
 * Buffer of JPEG frame data.
 *
 * Optimal Huffman table generation requires the frame data to be loaded into
 * a buffer so that the tables can be computed.
 * There are at most mb_width*mb_height*12*64 of these per frame.
 */
typedef struct MJpegHuffmanCode {
    // 0=DC lum, 1=DC chrom, 2=AC lum, 3=AC chrom
    uint8_t table_id; ///< The Huffman table id associated with the data.
    uint8_t code;     ///< The exponent.
    uint16_t mant;    ///< The mantissa.
} MJpegHuffmanCode;

/* The following is the private context of MJPEG/AMV decoder.
 * Note that when using slice threading only the main thread's
 * MPVEncContext is followed by a MjpegContext; the other threads
 * can access this shared context via MPVEncContext.mjpeg. */
typedef struct MJPEGEncContext {
    MPVMainEncContext mpeg;
    MJpegContext   mjpeg;
} MJPEGEncContext;

static av_cold void init_uni_ac_vlc(const uint8_t huff_size_ac[256],
                                    uint8_t *uni_ac_vlc_len)
{
    for (int i = 0; i < 128; i++) {
        int level = i - 64;
        if (!level)
            continue;
        for (int run = 0; run < 64; run++) {
            int len, code, nbits;
            int alevel = FFABS(level);

            len = (run >> 4) * huff_size_ac[0xf0];

            nbits= av_log2_16bit(alevel) + 1;
            code = ((15&run) << 4) | nbits;

            len += huff_size_ac[code] + nbits;

            uni_ac_vlc_len[UNI_AC_ENC_INDEX(run, i)] = len;
            // We ignore EOB as its just a constant which does not change generally
        }
    }
}

static void mjpeg_encode_picture_header(MPVEncContext *const s)
{
    ff_mjpeg_encode_picture_header(s->c.avctx, &s->pb, s->c.cur_pic.ptr->f, s->mjpeg_ctx,
                                   s->c.intra_scantable.permutated, 0,
                                   s->c.intra_matrix, s->c.chroma_intra_matrix,
                                   s->c.slice_context_count > 1);

    s->esc_pos = put_bytes_count(&s->pb, 0);
    for (int i = 1; i < s->c.slice_context_count; i++)
        s->c.enc_contexts[i]->esc_pos = 0;
}

static int mjpeg_amv_encode_picture_header(MPVMainEncContext *const m)
{
    MJPEGEncContext *const m2 = (MJPEGEncContext*)m;
    MPVEncContext *const s = &m->s;
    av_assert2(s->mjpeg_ctx == &m2->mjpeg);
    /* s->huffman == HUFFMAN_TABLE_OPTIMAL can only be true for MJPEG. */
    if (!CONFIG_MJPEG_ENCODER || m2->mjpeg.huffman != HUFFMAN_TABLE_OPTIMAL)
        mjpeg_encode_picture_header(s);

    return 0;
}

#if BUF_BITS == 64
#define MJPEG_WB_BITBUF(p, v) AV_WB64((p), (v))
#else
#define MJPEG_WB_BITBUF(p, v) AV_WB32((p), (v))
#endif

#define MJPEG_PUT_BITS_REG(bit_buf, bit_left, buf_ptr, n, val) do {            \
    int    _n = (n);                                                           \
    BitBuf _v = (val);                                                         \
    if (_n < (bit_left)) {                                                     \
        (bit_buf)   = ((bit_buf) << _n) | _v;                                  \
        (bit_left) -= _n;                                                      \
    } else {                                                                   \
        (bit_buf)   = ((bit_buf) << (bit_left)) | (_v >> (_n - (bit_left)));   \
        MJPEG_WB_BITBUF((buf_ptr), (bit_buf));                                 \
        (buf_ptr)  += sizeof(BitBuf);                                          \
        (bit_left) += BUF_BITS - _n;                                           \
        (bit_buf)   = _v;                                                      \
    }                                                                          \
} while (0)

#if CONFIG_MJPEG_ENCODER
/**
 * Encodes and outputs the entire frame in the JPEG format.
 *
 * @param main The MPVMainEncContext.
 */
static void mjpeg_encode_picture_frame(MPVMainEncContext *const main)
{
    MPVEncContext *const s = &main->s;
    MJpegContext *m = s->mjpeg_ctx;
    const uint8_t  *huff_size[4] = { m->huff_size_dc_luminance,
                                     m->huff_size_dc_chrominance,
                                     m->huff_size_ac_luminance,
                                     m->huff_size_ac_chrominance };
    const uint16_t *huff_code[4] = { m->huff_code_dc_luminance,
                                     m->huff_code_dc_chrominance,
                                     m->huff_code_ac_luminance,
                                     m->huff_code_ac_chrominance };
    const MJpegHuffmanCode *const hb = m->huff_buffer;
    const size_t ncode = m->huff_ncode;
    size_t bytes_needed;

    main->header_bits = get_bits_diff(s);

    bytes_needed = (m->huff_total_bits + 7) / 8 + 16;
    ff_mpv_reallocate_putbitbuffer(s, bytes_needed, bytes_needed);

    {
        BitBuf   bit_buf  = s->pb.bit_buf;
        int      bit_left = s->pb.bit_left;
        uint8_t *buf_ptr  = s->pb.buf_ptr;

        for (size_t i = 0; i < ncode; i++) {
            int table_id = hb[i].table_id;
            int code     = hb[i].code;
            int nbits    = code & 0xf;
            uint32_t bits = ((uint32_t)huff_code[table_id][code] << nbits) |
                            (hb[i].mant & ((1U << nbits) - 1));
            int total     = huff_size[table_id][code] + nbits;
            MJPEG_PUT_BITS_REG(bit_buf, bit_left, buf_ptr, total, bits);
        }

        s->pb.bit_buf  = bit_buf;
        s->pb.bit_left = bit_left;
        s->pb.buf_ptr  = buf_ptr;
    }

    m->huff_ncode = 0;
    s->i_tex_bits = get_bits_diff(s);
}

/**
 * Builds all 4 optimal Huffman tables.
 *
 * Uses the data stored in the JPEG buffer to compute the tables.
 * Stores the Huffman tables in the bits_* and val_* arrays in the MJpegContext.
 *
 * @param m MJpegContext containing the JPEG buffer.
 */
static void mjpeg_build_optimal_huffman(MJpegContext *m)
{
    MJpegEncHuffmanContext dc_luminance_ctx;
    MJpegEncHuffmanContext dc_chrominance_ctx;
    MJpegEncHuffmanContext ac_luminance_ctx;
    MJpegEncHuffmanContext ac_chrominance_ctx;
    MJpegEncHuffmanContext *ctx[4] = { &dc_luminance_ctx,
                                       &dc_chrominance_ctx,
                                       &ac_luminance_ctx,
                                       &ac_chrominance_ctx };
    const MJpegHuffmanCode *const hb = m->huff_buffer;
    const size_t ncode = m->huff_ncode;
    const uint8_t *huff_size[4] = { m->huff_size_dc_luminance,
                                    m->huff_size_dc_chrominance,
                                    m->huff_size_ac_luminance,
                                    m->huff_size_ac_chrominance };
    size_t total_bits = 0;

    for (int i = 0; i < 4; i++)
        ff_mjpeg_encode_huffman_init(ctx[i]);

    for (size_t i = 0; i < ncode; i++)
        ctx[hb[i].table_id]->val_count[hb[i].code]++;

    ff_mjpeg_encode_huffman_close(&dc_luminance_ctx,
                                  m->bits_dc_luminance,
                                  m->val_dc_luminance, 12);
    ff_mjpeg_encode_huffman_close(&dc_chrominance_ctx,
                                  m->bits_dc_chrominance,
                                  m->val_dc_chrominance, 12);
    ff_mjpeg_encode_huffman_close(&ac_luminance_ctx,
                                  m->bits_ac_luminance,
                                  m->val_ac_luminance, 256);
    ff_mjpeg_encode_huffman_close(&ac_chrominance_ctx,
                                  m->bits_ac_chrominance,
                                  m->val_ac_chrominance, 256);

    ff_mjpeg_build_huffman_codes(m->huff_size_dc_luminance,
                                 m->huff_code_dc_luminance,
                                 m->bits_dc_luminance,
                                 m->val_dc_luminance);
    ff_mjpeg_build_huffman_codes(m->huff_size_dc_chrominance,
                                 m->huff_code_dc_chrominance,
                                 m->bits_dc_chrominance,
                                 m->val_dc_chrominance);
    ff_mjpeg_build_huffman_codes(m->huff_size_ac_luminance,
                                 m->huff_code_ac_luminance,
                                 m->bits_ac_luminance,
                                 m->val_ac_luminance);
    ff_mjpeg_build_huffman_codes(m->huff_size_ac_chrominance,
                                 m->huff_code_ac_chrominance,
                                 m->bits_ac_chrominance,
                                 m->val_ac_chrominance);

    for (int t = 0; t < 4; t++) {
        const int *vc = ctx[t]->val_count;
        const uint8_t *hs = huff_size[t];
        int max_c = (t < 2) ? 12 : 256;
        for (int c = 0; c < max_c; c++) {
            if (vc[c])
                total_bits += (size_t)vc[c] * (hs[c] + (c & 0xf));
        }
    }
    m->huff_total_bits = total_bits;
}
#endif

/**
 * Writes the complete JPEG frame when optimal huffman tables are enabled,
 * otherwise writes the stuffing.
 *
 * Header + values + stuffing.
 *
 * @param s The MPVEncContext.
 * @return int Error code, 0 if successful.
 */
int ff_mjpeg_encode_stuffing(MPVEncContext *const s)
{
    MJpegContext *const m = s->mjpeg_ctx;
    PutBitContext *pbc = &s->pb;
    int mb_y = s->c.mb_y - !s->c.mb_x;
    int ret;

#if CONFIG_MJPEG_ENCODER
    if (m->huffman == HUFFMAN_TABLE_OPTIMAL) {
        /* HUFFMAN_TABLE_OPTIMAL is incompatible with slice threading,
         * therefore the following cast is allowed. */
        MPVMainEncContext *const main = (MPVMainEncContext*)s;

        mjpeg_build_optimal_huffman(m);

        // Replace the VLCs with the optimal ones.
        // The default ones may be used for trellis during quantization.
        init_uni_ac_vlc(m->huff_size_ac_luminance,   m->uni_ac_vlc_len);
        init_uni_ac_vlc(m->huff_size_ac_chrominance, m->uni_chroma_ac_vlc_len);
        s->intra_ac_vlc_length      =
        s->intra_ac_vlc_last_length = m->uni_ac_vlc_len;
        s->intra_chroma_ac_vlc_length      =
        s->intra_chroma_ac_vlc_last_length = m->uni_chroma_ac_vlc_len;

        mjpeg_encode_picture_header(s);
        mjpeg_encode_picture_frame(main);
    }
#endif

    ret = ff_mpv_reallocate_putbitbuffer(s, put_bits_count(&s->pb) / 8 + 100,
                                            put_bits_count(&s->pb) / 4 + 1000);
    if (ret < 0) {
        av_log(s->c.avctx, AV_LOG_ERROR, "Buffer reallocation failed\n");
        goto fail;
    }

    ff_mjpeg_escape_FF(pbc, s->esc_pos);

    if (s->c.slice_context_count > 1 && mb_y < s->c.mb_height - 1)
        put_marker(pbc, RST0 + (mb_y&7));
    s->esc_pos = put_bytes_count(pbc, 0);

fail:
    for (int i = 0; i < 3; i++)
        s->last_dc[i] = 128 << s->c.intra_dc_precision;

    return ret;
}

static int alloc_huffman(MJPEGEncContext *const m2)
{
    MJpegContext   *const m = &m2->mjpeg;
    MPVEncContext *const s = &m2->mpeg.s;
    static const char blocks_per_mb[] = {
        [CHROMA_420] = 6, [CHROMA_422] = 8, [CHROMA_444] = 12
    };
    size_t num_blocks;

    // Make sure we have enough space to hold this frame.
    num_blocks = s->c.mb_num * blocks_per_mb[s->c.chroma_format];

    m->huff_buffer = av_malloc_array(num_blocks,
                                     64 /* codes per MB */ * sizeof(MJpegHuffmanCode));
    if (!m->huff_buffer)
        return AVERROR(ENOMEM);
    return 0;
}

static av_cold int mjpeg_encode_close(AVCodecContext *avctx)
{
    MJPEGEncContext *const mjpeg = avctx->priv_data;
    av_freep(&mjpeg->mjpeg.huff_buffer);
    ff_mpv_encode_end(avctx);
    return 0;
}

static void record_block(MPVEncContext *const s, int16_t block[], int n)
{
    int component = (n <= 3 ? 0 : (n & 1) + 1);
    uint8_t table_id = (n <= 3 ? 0 : 1);
    int dc = block[0];
    int val = dc - s->last_dc[component];
    int last_index = s->c.block_last_index[n];
    MJpegContext *m = s->mjpeg_ctx;
    MJpegHuffmanCode *c = &m->huff_buffer[m->huff_ncode];

    /* DC coef */
    s->last_dc[component] = dc;
    if (val == 0) {
        c->table_id = table_id;
        c->code     = 0;
        c->mant     = 0;
        c++;
    } else {
        int mant = val;
        if (val < 0) {
            val = -val;
            mant--;
        }
        c->table_id = table_id;
        c->code     = (uint8_t)(av_log2_16bit(val) + 1);
        c->mant     = (uint16_t)mant;
        c++;
    }

    /* AC coefs */
    table_id |= 2;
    if (last_index > 0) {
        LOCAL_ALIGNED_64(int16_t, zz, [64]);
        uint64_t nz = m->dsp.zigzag_nz_mask(zz, block,
                                            s->c.intra_scantable.permutated,
                                            last_index);
        int prev = 0;

        while (nz) {
            int i = ff_ctzll(nz);
            int run = i - prev - 1;
            int aval, mant;
            nz &= nz - 1;
            prev = i;

            while (run >= 16) {
                c->table_id = table_id;
                c->code     = 0xf0;
                c->mant     = 0;
                c++;
                run -= 16;
            }
            aval = zz[i];
            mant = aval;
            if (aval < 0) {
                aval = -aval;
                mant--;
            }
            c->table_id = table_id;
            c->code     = (uint8_t)((run << 4) | (av_log2_16bit(aval) + 1));
            c->mant     = (uint16_t)mant;
            c++;
        }

        if (prev < 63) {
            c->table_id = table_id;
            c->code     = 0;
            c->mant     = 0;
            c++;
        }
    } else {
        c->table_id = table_id;
        c->code     = 0;
        c->mant     = 0;
        c++;
    }

    m->huff_ncode = (size_t)(c - m->huff_buffer);
}

static void encode_block(MPVEncContext *const s, int16_t block[], int n)
{
    const MJpegContext *const m = s->mjpeg_ctx;
    int component = (n <= 3 ? 0 : (n & 1) + 1);
    int dc = block[0];
    int val = dc - s->last_dc[component];
    int last_index = s->c.block_last_index[n];
    const uint8_t  *huff_size_dc, *huff_size_ac;
    const uint16_t *huff_code_dc, *huff_code_ac;
    PutBitContext *const pb = &s->pb;

    if (n < 4) {
        huff_size_dc = m->huff_size_dc_luminance;
        huff_code_dc = m->huff_code_dc_luminance;
        huff_size_ac = m->huff_size_ac_luminance;
        huff_code_ac = m->huff_code_ac_luminance;
    } else {
        huff_size_dc = m->huff_size_dc_chrominance;
        huff_code_dc = m->huff_code_dc_chrominance;
        huff_size_ac = m->huff_size_ac_chrominance;
        huff_code_ac = m->huff_code_ac_chrominance;
    }
    s->last_dc[component] = dc;

    if (pb->buf_end - pb->buf_ptr >= 512) {
        BitBuf   bit_buf  = pb->bit_buf;
        int      bit_left = pb->bit_left;
        uint8_t *buf_ptr  = pb->buf_ptr;

        /* DC coef (combined single put) */
        if (val == 0) {
            MJPEG_PUT_BITS_REG(bit_buf, bit_left, buf_ptr,
                               huff_size_dc[0], huff_code_dc[0]);
        } else {
            int mant = val;
            int nbits;
            uint32_t bits;
            if (val < 0) {
                val = -val;
                mant--;
            }
            nbits = av_log2_16bit(val) + 1;
            bits = ((uint32_t)huff_code_dc[nbits] << nbits) |
                   av_zero_extend(mant, nbits);
            MJPEG_PUT_BITS_REG(bit_buf, bit_left, buf_ptr,
                               huff_size_dc[nbits] + nbits, bits);
        }

        /* AC coefs */
        if (last_index > 0) {
            LOCAL_ALIGNED_64(int16_t, zz, [64]);
            uint64_t nz = m->dsp.zigzag_nz_mask(zz, block,
                                                s->c.intra_scantable.permutated,
                                                last_index);
            int prev = 0;
            const int zrl_size = huff_size_ac[0xf0];
            const uint32_t zrl_code = huff_code_ac[0xf0];

            while (nz) {
                int i = ff_ctzll(nz);
                int run = i - prev - 1;
                int aval, mant, nbits, code;
                uint32_t bits;
                nz &= nz - 1;
                prev = i;

                while (run >= 16) {
                    MJPEG_PUT_BITS_REG(bit_buf, bit_left, buf_ptr, zrl_size, zrl_code);
                    run -= 16;
                }
                aval = zz[i];
                mant = aval;
                if (aval < 0) {
                    aval = -aval;
                    mant--;
                }
                nbits = av_log2_16bit(aval) + 1;
                code = (run << 4) | nbits;
                bits = ((uint32_t)huff_code_ac[code] << nbits) |
                       av_zero_extend(mant, nbits);
                MJPEG_PUT_BITS_REG(bit_buf, bit_left, buf_ptr,
                                   huff_size_ac[code] + nbits, bits);
            }

            if (prev < 63)
                MJPEG_PUT_BITS_REG(bit_buf, bit_left, buf_ptr,
                                   huff_size_ac[0], huff_code_ac[0]);
        } else {
            MJPEG_PUT_BITS_REG(bit_buf, bit_left, buf_ptr,
                               huff_size_ac[0], huff_code_ac[0]);
        }

        pb->bit_buf  = bit_buf;
        pb->bit_left = bit_left;
        pb->buf_ptr  = buf_ptr;
    } else {
        /* Fallback when near buffer end */
        if (val == 0) {
            put_bits(pb, huff_size_dc[0], huff_code_dc[0]);
        } else {
            int mant = val;
            int nbits;
            if (val < 0) {
                val = -val;
                mant--;
            }
            nbits = av_log2_16bit(val) + 1;
            put_bits(pb, huff_size_dc[nbits] + nbits,
                     ((uint32_t)huff_code_dc[nbits] << nbits) |
                     av_zero_extend(mant, nbits));
        }

        if (last_index > 0) {
            LOCAL_ALIGNED_64(int16_t, zz, [64]);
            uint64_t nz = m->dsp.zigzag_nz_mask(zz, block,
                                                s->c.intra_scantable.permutated,
                                                last_index);
            int prev = 0;

            while (nz) {
                int i = ff_ctzll(nz);
                int run = i - prev - 1;
                int aval, mant, nbits, code;
                nz &= nz - 1;
                prev = i;

                while (run >= 16) {
                    put_bits(pb, huff_size_ac[0xf0], huff_code_ac[0xf0]);
                    run -= 16;
                }
                aval = zz[i];
                mant = aval;
                if (aval < 0) {
                    aval = -aval;
                    mant--;
                }
                nbits = av_log2_16bit(aval) + 1;
                code = (run << 4) | nbits;
                put_bits(pb, huff_size_ac[code] + nbits,
                         ((uint32_t)huff_code_ac[code] << nbits) |
                         av_zero_extend(mant, nbits));
            }

            if (prev < 63)
                put_bits(pb, huff_size_ac[0], huff_code_ac[0]);
        } else {
            put_bits(pb, huff_size_ac[0], huff_code_ac[0]);
        }
    }
}

static void mjpeg_record_mb(MPVEncContext *const s, int16_t block[][64],
                            int unused_x, int unused_y)
{
    if (s->c.chroma_format == CHROMA_444) {
        record_block(s, block[0], 0);
        record_block(s, block[2], 2);
        record_block(s, block[4], 4);
        record_block(s, block[8], 8);
        record_block(s, block[5], 5);
        record_block(s, block[9], 9);

        if (16*s->c.mb_x+8 < s->c.width) {
            record_block(s, block[1],   1);
            record_block(s, block[3],   3);
            record_block(s, block[6],   6);
            record_block(s, block[10], 10);
            record_block(s, block[7],   7);
            record_block(s, block[11], 11);
        }
    } else {
        for (int i = 0; i < 5; i++)
            record_block(s, block[i], i);
        if (s->c.chroma_format == CHROMA_420) {
            record_block(s, block[5], 5);
        } else {
            record_block(s, block[6], 6);
            record_block(s, block[5], 5);
            record_block(s, block[7], 7);
        }
    }
}

static void mjpeg_encode_mb(MPVEncContext *const s, int16_t block[][64],
                            int unused_x, int unused_y)
{
    if (s->c.chroma_format == CHROMA_444) {
        encode_block(s, block[0], 0);
        encode_block(s, block[2], 2);
        encode_block(s, block[4], 4);
        encode_block(s, block[8], 8);
        encode_block(s, block[5], 5);
        encode_block(s, block[9], 9);

        if (16 * s->c.mb_x + 8 < s->c.width) {
            encode_block(s, block[1], 1);
            encode_block(s, block[3], 3);
            encode_block(s, block[6], 6);
            encode_block(s, block[10], 10);
            encode_block(s, block[7], 7);
            encode_block(s, block[11], 11);
        }
    } else {
        for (int i = 0; i < 5; i++)
            encode_block(s, block[i], i);
        if (s->c.chroma_format == CHROMA_420) {
            encode_block(s, block[5], 5);
        } else {
            encode_block(s, block[6], 6);
            encode_block(s, block[5], 5);
            encode_block(s, block[7], 7);
        }
    }

    s->i_tex_bits += get_bits_diff(s);
}

static av_cold int mjpeg_encode_init(AVCodecContext *avctx)
{
    MJPEGEncContext *const m2 = avctx->priv_data;
    MJpegContext    *const m  = &m2->mjpeg;
    MPVEncContext  *const s  = &m2->mpeg.s;
    int ret;

    s->mjpeg_ctx = m;
    ff_mjpegdsp_init(&m->dsp);
    m2->mpeg.encode_picture_header = mjpeg_amv_encode_picture_header;
    // May be overridden below
    s->encode_mb                   = mjpeg_encode_mb;

    if (s->mpv_flags & FF_MPV_FLAG_QP_RD) {
        // Used to produce garbage with MJPEG.
        av_log(avctx, AV_LOG_ERROR,
               "QP RD is no longer compatible with MJPEG or AMV\n");
        return AVERROR(EINVAL);
    }

    /* The following check is automatically true for AMV,
     * but it doesn't hurt either. */
    ret = ff_mjpeg_encode_check_pix_fmt(avctx);
    if (ret < 0)
        return ret;

    if (avctx->width > 65500 || avctx->height > 65500) {
        av_log(avctx, AV_LOG_ERROR, "JPEG does not support resolutions above 65500x65500\n");
        return AVERROR(EINVAL);
    }

    // Build default Huffman tables.
    // These may be overwritten later with more optimal Huffman tables, but
    // they are needed at least right now for some processes like trellis.
    ff_mjpeg_build_huffman_codes(m->huff_size_dc_luminance,
                                 m->huff_code_dc_luminance,
                                 ff_mjpeg_bits_dc_luminance,
                                 ff_mjpeg_val_dc);
    ff_mjpeg_build_huffman_codes(m->huff_size_dc_chrominance,
                                 m->huff_code_dc_chrominance,
                                 ff_mjpeg_bits_dc_chrominance,
                                 ff_mjpeg_val_dc);
    ff_mjpeg_build_huffman_codes(m->huff_size_ac_luminance,
                                 m->huff_code_ac_luminance,
                                 ff_mjpeg_bits_ac_luminance,
                                 ff_mjpeg_val_ac_luminance);
    ff_mjpeg_build_huffman_codes(m->huff_size_ac_chrominance,
                                 m->huff_code_ac_chrominance,
                                 ff_mjpeg_bits_ac_chrominance,
                                 ff_mjpeg_val_ac_chrominance);

    init_uni_ac_vlc(m->huff_size_ac_luminance,   m->uni_ac_vlc_len);
    init_uni_ac_vlc(m->huff_size_ac_chrominance, m->uni_chroma_ac_vlc_len);

    s->min_qcoeff = -1023;
    s->max_qcoeff =  1023;

    s->intra_ac_vlc_length      =
    s->intra_ac_vlc_last_length = m->uni_ac_vlc_len;
    s->intra_chroma_ac_vlc_length      =
    s->intra_chroma_ac_vlc_last_length = m->uni_chroma_ac_vlc_len;

    ret = ff_mpv_encode_init(avctx);
    if (ret < 0)
        return ret;

    // Buffers start out empty.
    m->huff_ncode = 0;

    if (s->c.slice_context_count > 1)
        m->huffman = HUFFMAN_TABLE_DEFAULT;

    if (m->huffman == HUFFMAN_TABLE_OPTIMAL) {
        // If we are here, we have only one slice_context. So no loop necessary.
        s->encode_mb = mjpeg_record_mb;
        return alloc_huffman(m2);
    }

    return 0;
}

#if CONFIG_AMV_ENCODER
static int amv_encode_picture(AVCodecContext *avctx, AVPacket *pkt,
                              const AVFrame *pic_arg, int *got_packet)
{
    MPVEncContext *const s = avctx->priv_data;
    AVFrame *pic;
    int i, ret;
    int chroma_v_shift = 1; /* AMV is 420-only */

    if ((avctx->height & 15) && avctx->strict_std_compliance > FF_COMPLIANCE_UNOFFICIAL) {
        av_log(avctx, AV_LOG_ERROR,
               "Heights which are not a multiple of 16 might fail with some decoders, "
               "use vstrict=-1 / -strict -1 to use %d anyway.\n", avctx->height);
        av_log(avctx, AV_LOG_WARNING, "If you have a device that plays AMV videos, please test if videos "
               "with such heights work with it and report your findings to ffmpeg-devel@ffmpeg.org\n");
        return AVERROR_EXPERIMENTAL;
    }

    pic = av_frame_clone(pic_arg);
    if (!pic)
        return AVERROR(ENOMEM);
    //picture should be flipped upside-down
    for(i=0; i < 3; i++) {
        int v_shift = i ? chroma_v_shift : 0;
        pic->data[i] += pic->linesize[i] * (AV_CEIL_RSHIFT(s->c.height, v_shift) - 1);
        pic->linesize[i] *= -1;
    }
    ret = ff_mpv_encode_picture(avctx, pkt, pic, got_packet);
    av_frame_free(&pic);
    return ret;
}
#endif

#define OFFSET(x) offsetof(MJPEGEncContext, mjpeg.x)
#define VE AV_OPT_FLAG_VIDEO_PARAM | AV_OPT_FLAG_ENCODING_PARAM
static const AVOption options[] = {
#define AMV_OPTIONS_OFFSET 6
{ "huffman", "Huffman table strategy", OFFSET(huffman), AV_OPT_TYPE_INT, { .i64 = HUFFMAN_TABLE_OPTIMAL }, 0, NB_HUFFMAN_TABLE_OPTION - 1, VE, .unit = "huffman" },
    { "default", NULL, 0, AV_OPT_TYPE_CONST, { .i64 = HUFFMAN_TABLE_DEFAULT }, INT_MIN, INT_MAX, VE, .unit = "huffman" },
    { "optimal", NULL, 0, AV_OPT_TYPE_CONST, { .i64 = HUFFMAN_TABLE_OPTIMAL }, INT_MIN, INT_MAX, VE, .unit = "huffman" },
{ "force_duplicated_matrix", "Always write luma and chroma matrix for mjpeg, useful for rtp streaming.", OFFSET(force_duplicated_matrix), AV_OPT_TYPE_BOOL, {.i64 = 0 }, 0, 1, VE },
{ "xmp_gain_map", "Write Ultra HDR gain map metadata as an XMP packet", OFFSET(xmp_gain_map), AV_OPT_TYPE_BOOL, { .i64 = -1 }, -1, 1, VE },
{ "intra_dc_precision", "Precision of the DC coefficient - 8", FF_MPV_OFFSET(c.intra_dc_precision), AV_OPT_TYPE_INT, { .i64 = 0 }, 0, 3, VE },
FF_MPV_COMMON_OPTS
{ NULL},
};

#if CONFIG_MJPEG_ENCODER
static const AVClass mjpeg_class = {
    .class_name = "mjpeg encoder",
    .item_name  = av_default_item_name,
    .option     = options,
    .version    = LIBAVUTIL_VERSION_INT,
};

static int mjpeg_get_supported_config(const AVCodecContext *avctx,
                                      const AVCodec *codec,
                                      enum AVCodecConfig config,
                                      unsigned flags, const void **out,
                                      int *out_num)
{
    if (config == AV_CODEC_CONFIG_COLOR_RANGE) {
        static const enum AVColorRange mjpeg_ranges[] = {
            AVCOL_RANGE_MPEG, AVCOL_RANGE_JPEG, AVCOL_RANGE_UNSPECIFIED,
        };
        int strict = avctx ? avctx->strict_std_compliance : 0;
        int index = strict > FF_COMPLIANCE_UNOFFICIAL ? 1 : 0;
        *out = &mjpeg_ranges[index];
        *out_num = FF_ARRAY_ELEMS(mjpeg_ranges) - index - 1;
        return 0;
    }

    return ff_default_get_supported_config(avctx, codec, config, flags, out, out_num);
}

const FFCodec ff_mjpeg_encoder = {
    .p.name         = "mjpeg",
    CODEC_LONG_NAME("MJPEG (Motion JPEG)"),
    .p.type         = AVMEDIA_TYPE_VIDEO,
    .p.id           = AV_CODEC_ID_MJPEG,
    .priv_data_size = sizeof(MJPEGEncContext),
    .init           = mjpeg_encode_init,
    FF_CODEC_ENCODE_CB(ff_mpv_encode_picture),
    .close          = mjpeg_encode_close,
    .p.capabilities = AV_CODEC_CAP_DR1 |
                      AV_CODEC_CAP_SLICE_THREADS | AV_CODEC_CAP_FRAME_THREADS |
                      AV_CODEC_CAP_ENCODER_REORDERED_OPAQUE,
    .caps_internal  = FF_CODEC_CAP_INIT_CLEANUP | FF_CODEC_CAP_ICC_PROFILES,
    CODEC_PIXFMTS(AV_PIX_FMT_YUVJ420P, AV_PIX_FMT_YUVJ422P, AV_PIX_FMT_YUVJ444P,
                  AV_PIX_FMT_YUV420P,  AV_PIX_FMT_YUV422P,  AV_PIX_FMT_YUV444P),
    .p.priv_class   = &mjpeg_class,
    .p.profiles     = NULL_IF_CONFIG_SMALL(ff_mjpeg_profiles),
    .get_supported_config = mjpeg_get_supported_config,
};
#endif

#if CONFIG_AMV_ENCODER
static const AVClass amv_class = {
    .class_name = "amv encoder",
    .item_name  = av_default_item_name,
    .option     = options + AMV_OPTIONS_OFFSET,
    .version    = LIBAVUTIL_VERSION_INT,
};

const FFCodec ff_amv_encoder = {
    .p.name         = "amv",
    CODEC_LONG_NAME("AMV Video"),
    .p.type         = AVMEDIA_TYPE_VIDEO,
    .p.id           = AV_CODEC_ID_AMV,
    .p.capabilities = AV_CODEC_CAP_DR1 | AV_CODEC_CAP_ENCODER_REORDERED_OPAQUE,
    .priv_data_size = sizeof(MJPEGEncContext),
    .init           = mjpeg_encode_init,
    FF_CODEC_ENCODE_CB(amv_encode_picture),
    .close          = mjpeg_encode_close,
    .caps_internal  = FF_CODEC_CAP_INIT_CLEANUP,
    CODEC_PIXFMTS(AV_PIX_FMT_YUVJ420P),
    .color_ranges   = AVCOL_RANGE_JPEG,
    .p.priv_class   = &amv_class,
};
#endif
