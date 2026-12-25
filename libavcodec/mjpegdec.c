/*
 * MJPEG decoder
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
 * MJPEG decoder.
 */

#include "config_components.h"

#include "libavutil/attributes.h"
#include "libavutil/imgutils.h"
#include "libavutil/avassert.h"
#include "libavutil/mem.h"
#include "libavutil/opt.h"
#include "avcodec.h"
#include "blockdsp.h"
#include "codec_internal.h"
#include "copy_block.h"
#include "decode.h"
#include "exif.h"
#include "exif_internal.h"
#include "gain_map.h"
#include "hwaccel_internal.h"
#include "hwconfig.h"
#include "idctdsp.h"
#include "internal.h"
#include "jpegtables.h"
#include "mjpeg.h"
#include "mjpegdec.h"
#include "jpeglsdec.h"
#include "profiles.h"
#include "put_bits.h"


static void mjpeg_find_raw_scan_data(MJpegDecodeContext *s,
                                     const uint8_t **pbuf_ptr, size_t *pbuf_size);

static int init_default_huffman_tables(MJpegDecodeContext *s)
{
    static const struct {
        int class;
        int index;
        const uint8_t *bits;
        const uint8_t *values;
        int length;
    } ht[] = {
        { 0, 0, ff_mjpeg_bits_dc_luminance,
                ff_mjpeg_val_dc, 12 },
        { 0, 1, ff_mjpeg_bits_dc_chrominance,
                ff_mjpeg_val_dc, 12 },
        { 1, 0, ff_mjpeg_bits_ac_luminance,
                ff_mjpeg_val_ac_luminance,   162 },
        { 1, 1, ff_mjpeg_bits_ac_chrominance,
                ff_mjpeg_val_ac_chrominance, 162 },
        { 2, 0, ff_mjpeg_bits_ac_luminance,
                ff_mjpeg_val_ac_luminance,   162 },
        { 2, 1, ff_mjpeg_bits_ac_chrominance,
                ff_mjpeg_val_ac_chrominance, 162 },
    };
    int i, ret;

    for (i = 0; i < FF_ARRAY_ELEMS(ht); i++) {
        ff_vlc_free(&s->vlcs[ht[i].class][ht[i].index]);
        ret = ff_mjpeg_build_vlc(&s->vlcs[ht[i].class][ht[i].index],
                                 ht[i].bits, ht[i].values,
                                 ht[i].class == 1, s->avctx);
        if (ret < 0)
            return ret;

        if (ht[i].class < 2) {
            memcpy(s->raw_huffman_lengths[ht[i].class][ht[i].index],
                   ht[i].bits + 1, 16);
            memcpy(s->raw_huffman_values[ht[i].class][ht[i].index],
                   ht[i].values, ht[i].length);
        }
    }

    return 0;
}

static void parse_avid(MJpegDecodeContext *s, uint8_t *buf, int len)
{
    if (len > 12 && buf[12] == 1) /* 1 - NTSC */
        s->interlace_polarity = 1;
    if (len > 12 && buf[12] == 2) /* 2 - PAL */
        s->interlace_polarity = 0;
    if (s->avctx->debug & FF_DEBUG_PICT_INFO)
        av_log(s->avctx, AV_LOG_INFO, "AVID: len:%d %d\n", len, len > 12 ? buf[12] : -1);
}

static void init_idct(AVCodecContext *avctx)
{
    MJpegDecodeContext *s = avctx->priv_data;

    ff_idctdsp_init(&s->idsp, avctx);
    ff_permute_scantable(s->permutated_scantable, ff_zigzag_direct,
                         s->idsp.idct_permutation);
}

av_cold int ff_mjpeg_decode_init(AVCodecContext *avctx)
{
    MJpegDecodeContext *s = avctx->priv_data;
    int ret;

    if (!s->picture_ptr) {
        s->picture = av_frame_alloc();
        if (!s->picture)
            return AVERROR(ENOMEM);
        s->picture_ptr = s->picture;
    }

    s->avctx = avctx;
    ff_blockdsp_init(&s->bdsp);
    ff_mjpegdsp_init(&s->dsp);
    init_idct(avctx);
    s->buffer_size   = 0;
    s->buffer        = NULL;
    s->first_picture = 1;
    s->got_picture   = 0;
    s->orig_height    = avctx->coded_height;
    avctx->chroma_sample_location = AVCHROMA_LOC_CENTER;
    avctx->colorspace = AVCOL_SPC_BT470BG;
    s->hwaccel_pix_fmt = s->hwaccel_sw_pix_fmt = AV_PIX_FMT_NONE;

    if ((ret = init_default_huffman_tables(s)) < 0)
        return ret;

#if FF_API_MJPEG_EXTERN_HUFF
    if (s->extern_huff && avctx->extradata) {
        av_log(avctx, AV_LOG_INFO, "using external huffman table\n");
        bytestream2_init(&s->gB, avctx->extradata, avctx->extradata_size);
        if (ff_mjpeg_decode_dht(s)) {
            av_log(avctx, AV_LOG_ERROR,
                   "error using external huffman table, switching back to internal\n");
            if ((ret = init_default_huffman_tables(s)) < 0)
                return ret;
        }
    }
#endif
    if (avctx->field_order == AV_FIELD_BB) { /* quicktime icefloe 019 */
        s->interlace_polarity = 1;           /* bottom field first */
        av_log(avctx, AV_LOG_DEBUG, "bottom field first\n");
    } else if (avctx->field_order == AV_FIELD_UNKNOWN) {
        if (avctx->codec_tag == AV_RL32("MJPG"))
            s->interlace_polarity = 1;
    }

    if (avctx->codec_id == AV_CODEC_ID_SMVJPEG) {
        if (avctx->extradata_size >= 4)
            s->smv_frames_per_jpeg = AV_RL32(avctx->extradata);

        if (s->smv_frames_per_jpeg <= 0) {
            av_log(avctx, AV_LOG_ERROR, "Invalid number of frames per jpeg.\n");
            return AVERROR_INVALIDDATA;
        }

        s->smv_frame = av_frame_alloc();
        if (!s->smv_frame)
            return AVERROR(ENOMEM);
    } else if (avctx->extradata_size > 8
        && AV_RL32(avctx->extradata) == 0x2C
        && AV_RL32(avctx->extradata + 4) == 0x18) {
        parse_avid(s, avctx->extradata, avctx->extradata_size);
    }

    if (avctx->codec->id == AV_CODEC_ID_AMV)
        s->flipped = 1;

    return 0;
}


static int mjpeg_parse_len(MJpegDecodeContext *s, int *plen, const char *name)
{
    int len = bytestream2_get_be16u(&s->gB);
    if (len < 2 || bytestream2_get_bytes_left(&s->gB) < (len - 2)) {
        av_log(s->avctx, AV_LOG_ERROR, "%s: invalid len %d\n", name, len);
        return AVERROR_INVALIDDATA;
    }
    *plen = len - 2;
    return 0;
}

/* quantize tables */
int ff_mjpeg_decode_dqt(MJpegDecodeContext *s)
{
    int len, index, i;

    int ret = mjpeg_parse_len(s, &len, "dqt");
    if (ret < 0)
        return ret;

    while (len >= 65) {
        uint8_t b = bytestream2_get_byteu(&s->gB);
        int pr = b >> 4;
        if (pr > 1) {
            av_log(s->avctx, AV_LOG_ERROR, "dqt: invalid precision\n");
            return AVERROR_INVALIDDATA;
        }
        if (len < (1 + 64 * (1 + pr)))
            return AVERROR_INVALIDDATA;
        index = b & 0x0F;
        if (index >= 4)
            return AVERROR_INVALIDDATA;
        av_log(s->avctx, AV_LOG_DEBUG, "index=%d\n", index);
        /* read quant table */
        for (i = 0; i < 64; i++) {
            s->quant_matrixes[index][i] = pr ? bytestream2_get_be16u(&s->gB) : bytestream2_get_byteu(&s->gB);
            if (s->quant_matrixes[index][i] == 0) {
                int log_level = s->avctx->err_recognition & AV_EF_EXPLODE ? AV_LOG_ERROR : AV_LOG_WARNING;
                av_log(s->avctx, log_level, "dqt: 0 quant value\n");
                if (s->avctx->err_recognition & AV_EF_EXPLODE)
                    return AVERROR_INVALIDDATA;
            }
        }

        // XXX FIXME fine-tune, and perhaps add dc too
        s->qscale[index] = FFMAX(s->quant_matrixes[index][1],
                                 s->quant_matrixes[index][8]) >> 1;
        av_log(s->avctx, AV_LOG_DEBUG, "qscale[%d]: %d\n",
               index, s->qscale[index]);
        len -= 1 + 64 * (1 + pr);
    }
    return 0;
}

/* decode huffman tables and build VLC decoders */
int ff_mjpeg_decode_dht(MJpegDecodeContext *s)
{
    int len, index, i, class, n, v;
    uint8_t bits_table[17];
    uint8_t val_table[256];
    int ret = 0;

    ret = mjpeg_parse_len(s, &len, "dht");
    if (ret < 0)
        return ret;

    while (len > 0) {
        if (len < 17)
            return AVERROR_INVALIDDATA;
        uint8_t b = bytestream2_get_byteu(&s->gB);
        class = b >> 4;
        if (class >= 2)
            return AVERROR_INVALIDDATA;
        index = b & 0x0F;
        if (index >= 4)
            return AVERROR_INVALIDDATA;
        n = 0;
        for (i = 1; i <= 16; i++) {
            bits_table[i] = bytestream2_get_byteu(&s->gB);
            n += bits_table[i];
        }
        len -= 17;
        if (len < n || n > 256)
            return AVERROR_INVALIDDATA;

        for (i = 0; i < n; i++) {
            v = bytestream2_get_byteu(&s->gB);
            val_table[i] = v;
        }
        len -= n;

        /* build VLC and flush previous vlc if present */
        ff_vlc_free(&s->vlcs[class][index]);
        av_log(s->avctx, AV_LOG_DEBUG, "class=%d index=%d nb_codes=%d\n",
               class, index, n);
        if ((ret = ff_mjpeg_build_vlc(&s->vlcs[class][index], bits_table,
                                      val_table, class > 0, s->avctx)) < 0)
            return ret;

        if (class > 0) {
            ff_vlc_free(&s->vlcs[2][index]);
            if ((ret = ff_mjpeg_build_vlc(&s->vlcs[2][index], bits_table,
                                          val_table, 0, s->avctx)) < 0)
                return ret;
        }

        for (i = 0; i < 16; i++)
            s->raw_huffman_lengths[class][index][i] = bits_table[i + 1];
        for (i = 0; i < 256; i++)
            s->raw_huffman_values[class][index][i] = val_table[i];
    }
    return 0;
}

int ff_mjpeg_decode_sof(MJpegDecodeContext *s)
{
    int len, nb_components, i, width, height, bits, ret, size_change;
    unsigned pix_fmt_id;
    int h_count[MAX_COMPONENTS] = { 0 };
    int v_count[MAX_COMPONENTS] = { 0 };

    s->cur_scan = 0;
    memset(s->upscale_h, 0, sizeof(s->upscale_h));
    memset(s->upscale_v, 0, sizeof(s->upscale_v));

    ret = mjpeg_parse_len(s, &len, "sof");
    if (ret < 0)
        return ret;
    if (len < 6)
        return AVERROR_INVALIDDATA;
    bits = bytestream2_get_byteu(&s->gB);

    if (bits > 16 || bits < 1) {
        av_log(s->avctx, AV_LOG_ERROR, "bits %d is invalid\n", bits);
        return AVERROR_INVALIDDATA;
    }

    if (s->avctx->bits_per_raw_sample != bits) {
        av_log(s->avctx, s->avctx->bits_per_raw_sample > 0 ? AV_LOG_INFO : AV_LOG_DEBUG, "Changing bps from %d to %d\n", s->avctx->bits_per_raw_sample, bits);
        s->avctx->bits_per_raw_sample = bits;
        init_idct(s->avctx);
    }
    if (s->pegasus_rct)
        bits = 9;
    if (bits == 9 && !s->pegasus_rct)
        s->rct  = 1;    // FIXME ugly

    if (s->lossless && s->avctx->lowres) {
        av_log(s->avctx, AV_LOG_ERROR, "lowres is not possible with lossless jpeg\n");
        return AVERROR(ENOSYS);
    }

    height = bytestream2_get_be16u(&s->gB);
    width  = bytestream2_get_be16u(&s->gB);

    // HACK for odd_height.mov
    if (s->interlaced && s->width == width && s->height == height + 1)
        height = s->height;

    av_log(s->avctx, AV_LOG_DEBUG, "sof0: picture: %dx%d\n", width, height);
    if (av_image_check_size(width, height, 0, s->avctx) < 0)
        return AVERROR_INVALIDDATA;

    if (!s->progressive && !s->ls) {
        // A valid frame requires at least 1 bit for DC + 1 bit for AC for each 8x8 block.
        if (s->buf_size && (width + 7) / 8 * ((height + 7) / 8) > s->buf_size * 4LL)
            return AVERROR_INVALIDDATA;
    }

    nb_components = bytestream2_get_byteu(&s->gB);
    if (nb_components <= 0 ||
        nb_components > MAX_COMPONENTS)
        return AVERROR_INVALIDDATA;
    if (s->interlaced && (s->bottom_field == !s->interlace_polarity)) {
        if (nb_components != s->nb_components) {
            av_log(s->avctx, AV_LOG_ERROR,
                   "nb_components changing in interlaced picture\n");
            return AVERROR_INVALIDDATA;
        }
    }
    if (s->ls && !(bits <= 8 || nb_components == 1)) {
        avpriv_report_missing_feature(s->avctx,
                                      "JPEG-LS that is not <= 8 "
                                      "bits/component or 16-bit gray");
        return AVERROR_PATCHWELCOME;
    }
    len -= 6;
    if (len != 3 * nb_components) {
        av_log(s->avctx, AV_LOG_ERROR, "decode_sof0: error, len(%d) mismatch %d components\n", len, nb_components);
        return AVERROR_INVALIDDATA;
    }

    s->nb_components = nb_components;
    s->nb_seq_component_scans = 0;
    s->h_max         = 1;
    s->v_max         = 1;
    for (i = 0; i < nb_components; i++) {
        /* component id */
        s->component_id[i] = bytestream2_get_byteu(&s->gB);
        uint8_t b = bytestream2_get_byteu(&s->gB);
        h_count[i]         = b >> 4;
        v_count[i]         = b & 0x0F;
        /* compute hmax and vmax (only used in interleaved case) */
        if (h_count[i] > s->h_max)
            s->h_max = h_count[i];
        if (v_count[i] > s->v_max)
            s->v_max = v_count[i];
        s->quant_index[i] = bytestream2_get_byteu(&s->gB);
        if (s->quant_index[i] >= 4) {
            av_log(s->avctx, AV_LOG_ERROR, "quant_index is invalid\n");
            return AVERROR_INVALIDDATA;
        }
        if (!h_count[i] || !v_count[i]) {
            av_log(s->avctx, AV_LOG_ERROR,
                   "Invalid sampling factor in component %d %d:%d\n",
                   i, h_count[i], v_count[i]);
            return AVERROR_INVALIDDATA;
        }

        av_log(s->avctx, AV_LOG_DEBUG, "component %d %d:%d id: %d quant:%d\n",
               i, h_count[i], v_count[i],
               s->component_id[i], s->quant_index[i]);
    }
    if (   nb_components == 4
        && s->component_id[0] == 'C'
        && s->component_id[1] == 'M'
        && s->component_id[2] == 'Y'
        && s->component_id[3] == 'K')
        s->adobe_transform = 0;

    if (s->ls && (s->h_max > 1 || s->v_max > 1)) {
        avpriv_report_missing_feature(s->avctx, "Subsampling in JPEG-LS");
        return AVERROR_PATCHWELCOME;
    }

    /* if different size, realloc/alloc picture */
    if (width != s->width || height != s->height || bits != s->bits ||
        memcmp(s->h_count, h_count, sizeof(h_count))                ||
        memcmp(s->v_count, v_count, sizeof(v_count))) {
        size_change = 1;

        s->width      = width;
        s->height     = height;
        s->bits       = bits;
        memcpy(s->h_count, h_count, sizeof(h_count));
        memcpy(s->v_count, v_count, sizeof(v_count));
        s->interlaced = 0;
        s->got_picture = 0;

        /* test interlaced mode */
        if (s->first_picture   &&
            (s->multiscope != 2 || s->avctx->pkt_timebase.den >= 25 * s->avctx->pkt_timebase.num) &&
            s->orig_height != 0 &&
            s->height < ((s->orig_height * 3) / 4)) {
            s->interlaced                    = 1;
            s->bottom_field                  = s->interlace_polarity;
            s->picture_ptr->flags |= AV_FRAME_FLAG_INTERLACED;
            s->picture_ptr->flags |= AV_FRAME_FLAG_TOP_FIELD_FIRST * !s->interlace_polarity;
            height *= 2;
        }

        ret = ff_set_dimensions(s->avctx, width, height);
        if (ret < 0)
            return ret;

        if (s->avctx->codec_id != AV_CODEC_ID_SMVJPEG &&
            (s->avctx->codec_tag == MKTAG('A', 'V', 'R', 'n') ||
             s->avctx->codec_tag == MKTAG('A', 'V', 'D', 'J')) &&
            s->orig_height < height)
            s->avctx->height = AV_CEIL_RSHIFT(s->orig_height, s->avctx->lowres);

        if (s->bayer) {
            if (nb_components == 2) {
                /* Bayer images embedded in DNGs can contain 2 interleaved components and the
                 * width stored in their SOF3 markers is the width of each one.  We only output
                 * a single component, therefore we need to adjust the output image width.  We
                 * handle the deinterleaving (but not the debayering) in this file. */
                s->avctx->width *= 2;
            }
            /* They can also contain 1 component, which is double the width and half the height
             * of the final image (rows are interleaved).  We don't handle the decoding in this
             * file, but leave that to the TIFF/DNG decoder. */
        }

        s->first_picture = 0;
    } else {
        size_change = 0;
    }

    if (s->avctx->codec_id == AV_CODEC_ID_SMVJPEG) {
        s->avctx->height = s->avctx->coded_height / s->smv_frames_per_jpeg;
        if (s->avctx->height <= 0)
            return AVERROR_INVALIDDATA;
    }
    if (s->bayer && s->progressive) {
        avpriv_request_sample(s->avctx, "progressively coded bayer picture");
        return AVERROR_INVALIDDATA;
    }

    if (s->got_picture && s->interlaced && (s->bottom_field == !s->interlace_polarity)) {
        if (s->progressive) {
            avpriv_request_sample(s->avctx, "progressively coded interlaced picture");
            return AVERROR_INVALIDDATA;
        }
    } else {
        if (s->v_max == 1 && s->h_max == 1 && s->lossless == 1 && (nb_components == 3 || nb_components == 4))
            s->rgb = 1;
        else if (!s->lossless)
            s->rgb = 0;
        /* XXX: not complete test ! */
        pix_fmt_id = ((unsigned)s->h_count[0] << 28) | (s->v_count[0] << 24) |
                     (s->h_count[1] << 20) | (s->v_count[1] << 16) |
                     (s->h_count[2] << 12) | (s->v_count[2] <<  8) |
                     (s->h_count[3] <<  4) |  s->v_count[3];
        av_log(s->avctx, AV_LOG_DEBUG, "pix fmt id %x\n", pix_fmt_id);
        /* NOTE we do not allocate pictures large enough for the possible
         * padding of h/v_count being 4 */
        if (!(pix_fmt_id & 0xD0D0D0D0))
            pix_fmt_id -= (pix_fmt_id & 0xF0F0F0F0) >> 1;
        if (!(pix_fmt_id & 0x0D0D0D0D))
            pix_fmt_id -= (pix_fmt_id & 0x0F0F0F0F) >> 1;

        for (i = 0; i < 8; i++) {
            int j = 6 + (i & 1) - (i & 6);
            int is = (pix_fmt_id >> (4 * i)) & 0xF;
            int js = (pix_fmt_id >> (4 * j)) & 0xF;

            if (is == 1 && js != 2 && (i < 2 || i > 5))
                js = (pix_fmt_id >> ( 8 + 4 * (i & 1))) & 0xF;
            if (is == 1 && js != 2 && (i < 2 || i > 5))
                js = (pix_fmt_id >> (16 + 4 * (i & 1))) & 0xF;

            if (is == 1 && js == 2) {
                if (i & 1) s->upscale_h[j / 2] = 1;
                else       s->upscale_v[j / 2] = 1;
            }
        }

        if (s->bayer) {
            if (pix_fmt_id != 0x11110000 && pix_fmt_id != 0x11000000)
                goto unk_pixfmt;
        }

        switch (pix_fmt_id) {
        case 0x11110000: /* for bayer-encoded huffman lossless JPEGs embedded in DNGs */
            if (!s->bayer)
                goto unk_pixfmt;
            s->avctx->pix_fmt = AV_PIX_FMT_GRAY16LE;
            break;
        case 0x11111100:
            if (s->rgb)
                s->avctx->pix_fmt = s->bits <= 9 ? AV_PIX_FMT_BGR24 : AV_PIX_FMT_BGR48;
            else {
                if (   s->adobe_transform == 0
                    || s->component_id[0] == 'R' && s->component_id[1] == 'G' && s->component_id[2] == 'B') {
                    s->avctx->pix_fmt = s->bits <= 8 ? AV_PIX_FMT_GBRP : AV_PIX_FMT_GBRP16;
                } else {
                    if (s->bits <= 8) s->avctx->pix_fmt = s->cs_itu601 ? AV_PIX_FMT_YUV444P : AV_PIX_FMT_YUVJ444P;
                    else              s->avctx->pix_fmt = AV_PIX_FMT_YUV444P16;
                    s->avctx->color_range = s->cs_itu601 ? AVCOL_RANGE_MPEG : AVCOL_RANGE_JPEG;
                }
            }
            av_assert0(s->nb_components == 3);
            break;
        case 0x11111111:
            if (s->rgb)
                s->avctx->pix_fmt = s->bits <= 9 ? AV_PIX_FMT_ABGR : AV_PIX_FMT_RGBA64;
            else {
                if (s->adobe_transform == 0 && s->bits <= 8) {
                    s->avctx->pix_fmt = AV_PIX_FMT_GBRAP;
                } else {
                    s->avctx->pix_fmt = s->bits <= 8 ? AV_PIX_FMT_YUVA444P : AV_PIX_FMT_YUVA444P16;
                    s->avctx->color_range = s->cs_itu601 ? AVCOL_RANGE_MPEG : AVCOL_RANGE_JPEG;
                }
            }
            av_assert0(s->nb_components == 4);
            break;
        case 0x11412100:
            if (s->bits > 8)
                goto unk_pixfmt;
            if (s->component_id[0] == 'R' && s->component_id[1] == 'G' && s->component_id[2] == 'B') {
                s->avctx->pix_fmt = AV_PIX_FMT_GBRP;
                s->upscale_h[0] = 4;
                s->upscale_h[1] = 0;
                s->upscale_h[2] = 1;
            } else {
                goto unk_pixfmt;
            }
            break;
        case 0x22111122:
        case 0x22111111:
            if (s->adobe_transform == 0 && s->bits <= 8) {
                s->avctx->pix_fmt = AV_PIX_FMT_GBRAP;
                s->upscale_v[1] = s->upscale_v[2] = 1;
                s->upscale_h[1] = s->upscale_h[2] = 1;
            } else if (s->adobe_transform == 2 && s->bits <= 8) {
                s->avctx->pix_fmt = AV_PIX_FMT_YUVA444P;
                s->upscale_v[1] = s->upscale_v[2] = 1;
                s->upscale_h[1] = s->upscale_h[2] = 1;
                s->avctx->color_range = s->cs_itu601 ? AVCOL_RANGE_MPEG : AVCOL_RANGE_JPEG;
            } else {
                if (s->bits <= 8) s->avctx->pix_fmt = AV_PIX_FMT_YUVA420P;
                else              s->avctx->pix_fmt = AV_PIX_FMT_YUVA420P16;
                s->avctx->color_range = s->cs_itu601 ? AVCOL_RANGE_MPEG : AVCOL_RANGE_JPEG;
            }
            av_assert0(s->nb_components == 4);
            break;
        case 0x12121100:
        case 0x22122100:
        case 0x21211100:
        case 0x21112100:
        case 0x22211200:
        case 0x22221100:
        case 0x22112200:
        case 0x11222200:
            if (s->bits > 8)
                goto unk_pixfmt;
            if (s->adobe_transform == 0 || s->component_id[0] == 'R' &&
                s->component_id[1] == 'G' && s->component_id[2] == 'B') {
                s->avctx->pix_fmt = AV_PIX_FMT_GBRP;
            } else {
                s->avctx->pix_fmt = s->cs_itu601 ? AV_PIX_FMT_YUV444P : AV_PIX_FMT_YUVJ444P;
                s->avctx->color_range = s->cs_itu601 ? AVCOL_RANGE_MPEG : AVCOL_RANGE_JPEG;
            }
            break;
        case 0x11000000:
        case 0x13000000:
        case 0x14000000:
        case 0x31000000:
        case 0x33000000:
        case 0x34000000:
        case 0x41000000:
        case 0x43000000:
        case 0x44000000:
            if (s->bits <= 8)
                s->avctx->pix_fmt = s->force_pal8 ? AV_PIX_FMT_PAL8 : AV_PIX_FMT_GRAY8;
            else
                s->avctx->pix_fmt = AV_PIX_FMT_GRAY16;
            break;
        case 0x12111100:
        case 0x14121200:
        case 0x14111100:
        case 0x22211100:
        case 0x22112100:
            if (s->component_id[0] == 'R' && s->component_id[1] == 'G' && s->component_id[2] == 'B') {
                if (s->bits <= 8) s->avctx->pix_fmt = AV_PIX_FMT_GBRP;
                else
                    goto unk_pixfmt;
                s->upscale_v[1] = s->upscale_v[2] = 1;
            } else {
                if (pix_fmt_id == 0x14111100)
                    s->upscale_v[1] = s->upscale_v[2] = 1;
                if (s->bits <= 8) s->avctx->pix_fmt = s->cs_itu601 ? AV_PIX_FMT_YUV440P : AV_PIX_FMT_YUVJ440P;
                else
                    goto unk_pixfmt;
                s->avctx->color_range = s->cs_itu601 ? AVCOL_RANGE_MPEG : AVCOL_RANGE_JPEG;
            }
            break;
        case 0x21111100:
            if (s->component_id[0] == 'R' && s->component_id[1] == 'G' && s->component_id[2] == 'B') {
                if (s->bits <= 8) s->avctx->pix_fmt = AV_PIX_FMT_GBRP;
                else
                    goto unk_pixfmt;
                s->upscale_h[1] = s->upscale_h[2] = 1;
            } else {
                if (s->bits <= 8) s->avctx->pix_fmt = s->cs_itu601 ? AV_PIX_FMT_YUV422P : AV_PIX_FMT_YUVJ422P;
                else              s->avctx->pix_fmt = AV_PIX_FMT_YUV422P16;
                s->avctx->color_range = s->cs_itu601 ? AVCOL_RANGE_MPEG : AVCOL_RANGE_JPEG;
            }
            break;
        case 0x11311100:
            if (s->bits > 8)
                goto unk_pixfmt;
            if (s->component_id[0] == 'R' && s->component_id[1] == 'G' && s->component_id[2] == 'B')
                s->avctx->pix_fmt = AV_PIX_FMT_GBRP;
            else
                goto unk_pixfmt;
            s->upscale_h[0] = s->upscale_h[2] = 2;
            break;
        case 0x31111100:
            if (s->bits > 8)
                goto unk_pixfmt;
            s->avctx->pix_fmt = s->cs_itu601 ? AV_PIX_FMT_YUV444P : AV_PIX_FMT_YUVJ444P;
            s->avctx->color_range = s->cs_itu601 ? AVCOL_RANGE_MPEG : AVCOL_RANGE_JPEG;
            s->upscale_h[1] = s->upscale_h[2] = 2;
            break;
        case 0x22121100:
        case 0x22111200:
        case 0x41211100:
            if (s->bits <= 8) s->avctx->pix_fmt = s->cs_itu601 ? AV_PIX_FMT_YUV422P : AV_PIX_FMT_YUVJ422P;
            else
                goto unk_pixfmt;
            s->avctx->color_range = s->cs_itu601 ? AVCOL_RANGE_MPEG : AVCOL_RANGE_JPEG;
            break;
        case 0x22111100:
        case 0x23111100:
        case 0x42111100:
        case 0x24111100:
            if (s->bits <= 8) s->avctx->pix_fmt = s->cs_itu601 ? AV_PIX_FMT_YUV420P : AV_PIX_FMT_YUVJ420P;
            else              s->avctx->pix_fmt = AV_PIX_FMT_YUV420P16;
            s->avctx->color_range = s->cs_itu601 ? AVCOL_RANGE_MPEG : AVCOL_RANGE_JPEG;
            if (pix_fmt_id == 0x42111100) {
                if (s->bits > 8)
                    goto unk_pixfmt;
                s->upscale_h[1] = s->upscale_h[2] = 1;
            } else if (pix_fmt_id == 0x24111100) {
                if (s->bits > 8)
                    goto unk_pixfmt;
                s->upscale_v[1] = s->upscale_v[2] = 1;
            } else if (pix_fmt_id == 0x23111100) {
                if (s->bits > 8)
                    goto unk_pixfmt;
                s->upscale_v[1] = s->upscale_v[2] = 2;
            }
            break;
        case 0x41111100:
            if (s->bits <= 8) s->avctx->pix_fmt = s->cs_itu601 ? AV_PIX_FMT_YUV411P : AV_PIX_FMT_YUVJ411P;
            else
                goto unk_pixfmt;
            s->avctx->color_range = s->cs_itu601 ? AVCOL_RANGE_MPEG : AVCOL_RANGE_JPEG;
            break;
        default:
    unk_pixfmt:
            avpriv_report_missing_feature(s->avctx, "Pixel format 0x%x bits:%d", pix_fmt_id, s->bits);
            memset(s->upscale_h, 0, sizeof(s->upscale_h));
            memset(s->upscale_v, 0, sizeof(s->upscale_v));
            return AVERROR_PATCHWELCOME;
        }
        if ((AV_RB32(s->upscale_h) || AV_RB32(s->upscale_v)) && s->avctx->lowres) {
            avpriv_report_missing_feature(s->avctx, "Lowres for weird subsampling");
            return AVERROR_PATCHWELCOME;
        }
        if (s->ls) {
            memset(s->upscale_h, 0, sizeof(s->upscale_h));
            memset(s->upscale_v, 0, sizeof(s->upscale_v));
            if (s->nb_components == 3) {
                s->avctx->pix_fmt = AV_PIX_FMT_RGB24;
            } else if (s->nb_components != 1) {
                av_log(s->avctx, AV_LOG_ERROR, "Unsupported number of components %d\n", s->nb_components);
                return AVERROR_PATCHWELCOME;
            } else if ((s->palette_index || s->force_pal8) && s->bits <= 8)
                s->avctx->pix_fmt = AV_PIX_FMT_PAL8;
            else if (s->bits <= 8)
                s->avctx->pix_fmt = AV_PIX_FMT_GRAY8;
            else
                s->avctx->pix_fmt = AV_PIX_FMT_GRAY16;
        }

        s->pix_desc = av_pix_fmt_desc_get(s->avctx->pix_fmt);
        if (!s->pix_desc) {
            av_log(s->avctx, AV_LOG_ERROR, "Could not get a pixel format descriptor.\n");
            return AVERROR_BUG;
        }

        if (s->avctx->pix_fmt == s->hwaccel_sw_pix_fmt && !size_change) {
            s->avctx->pix_fmt = s->hwaccel_pix_fmt;
        } else {
            enum AVPixelFormat pix_fmts[] = {
#if CONFIG_MJPEG_NVDEC_HWACCEL
                AV_PIX_FMT_CUDA,
#endif
#if CONFIG_MJPEG_VAAPI_HWACCEL
                AV_PIX_FMT_VAAPI,
#endif
                s->avctx->pix_fmt,
                AV_PIX_FMT_NONE,
            };
            av_refstruct_unref(&s->hwaccel_picture_private);
            s->hwaccel_pix_fmt = ff_get_format(s->avctx, pix_fmts);
            if (s->hwaccel_pix_fmt < 0)
                return AVERROR(EINVAL);

            s->hwaccel_sw_pix_fmt = s->avctx->pix_fmt;
            s->avctx->pix_fmt     = s->hwaccel_pix_fmt;
        }

        if (s->avctx->skip_frame == AVDISCARD_ALL) {
            s->picture_ptr->pict_type = AV_PICTURE_TYPE_I;
            s->picture_ptr->flags |= AV_FRAME_FLAG_KEY;
            s->got_picture            = 1;
            return 0;
        }

        av_frame_unref(s->picture_ptr);
        ret = ff_get_buffer(s->avctx, s->picture_ptr, AV_GET_BUFFER_FLAG_REF);
        if (ret < 0)
            return ret;
        s->picture_ptr->pict_type = AV_PICTURE_TYPE_I;
        s->picture_ptr->flags |= AV_FRAME_FLAG_KEY;
        s->got_picture            = 1;

        // Lets clear the palette to avoid leaving uninitialized values in it
        if (s->avctx->pix_fmt == AV_PIX_FMT_PAL8)
            memset(s->picture_ptr->data[1], 0, 1024);

        for (i = 0; i < 4; i++)
            s->linesize[i] = s->picture_ptr->linesize[i] << s->interlaced;

        ff_dlog(s->avctx, "%d %d %d %d %d %d\n",
                s->width, s->height, s->linesize[0], s->linesize[1],
                s->interlaced, s->avctx->height);

    }

    if ((s->rgb && !s->lossless && !s->ls) ||
        (!s->rgb && s->ls && s->nb_components > 1) ||
        (s->avctx->pix_fmt == AV_PIX_FMT_PAL8 && !s->ls)
    ) {
        av_log(s->avctx, AV_LOG_ERROR, "Unsupported coding and pixel format combination\n");
        return AVERROR_PATCHWELCOME;
    }

    /* totally blank picture as progressive JPEG will only add details to it */
    if (s->progressive) {
        int bw = (width  + s->h_max * 8 - 1) / (s->h_max * 8);
        int bh = (height + s->v_max * 8 - 1) / (s->v_max * 8);
        for (i = 0; i < s->nb_components; i++) {
            int size = bw * bh * s->h_count[i] * s->v_count[i];
            av_freep(&s->blocks[i]);
            av_freep(&s->last_nnz[i]);
            s->blocks[i]       = av_calloc(size, sizeof(**s->blocks));
            s->last_nnz[i]     = av_calloc(size, sizeof(**s->last_nnz));
            if (!s->blocks[i] || !s->last_nnz[i])
                return AVERROR(ENOMEM);
            s->block_stride[i] = bw * s->h_count[i];
        }
        memset(s->coefs_finished, 0, sizeof(s->coefs_finished));
    }

    if (s->avctx->hwaccel) {
        const FFHWAccel *hwaccel = ffhwaccel(s->avctx->hwaccel);
        if (!s->raw_image_buffer) {
            av_log(s->avctx, AV_LOG_ERROR, "SOF without SOI\n");
            return AVERROR_INVALIDDATA;
        }

        /* A previous frame may have been aborted before its end_frame call,
         * leaving the private data behind. */
        av_refstruct_unref(&s->hwaccel_picture_private);

        ret = ff_hwaccel_frame_priv_alloc(s->avctx, &s->hwaccel_picture_private);
        if (ret < 0)
            return ret;

        ret = hwaccel->start_frame(s->avctx, NULL, s->raw_image_buffer,
                                   s->raw_image_buffer_size);
        if (ret < 0) {
            av_refstruct_unref(&s->hwaccel_picture_private);
            return ret;
        }
    }

    return 0;
}

static inline int mjpeg_decode_dc_gb(MJpegDecodeContext *s, GetBitContext *gb,
                                     int dc_index, int *val)
{
    int code;
    code = get_vlc2(gb, s->vlcs[0][dc_index].table, 9, 2);
    if (code < 0 || code > 16) {
        av_log(s->avctx, AV_LOG_ERROR,
               "mjpeg_decode_dc: bad vlc: %d\n", dc_index);
        return AVERROR_INVALIDDATA;
    }

    *val = code ? get_xbits(gb, code) : 0;
    return 0;
}

static inline int mjpeg_decode_dc(MJpegDecodeContext *s, int dc_index, int *val)
{
    return mjpeg_decode_dc_gb(s, &s->gb, dc_index, val);
}

/* decode block and dequantize (thread-local gb / last_dc / block) */
static int decode_block_local(MJpegDecodeContext *s, GetBitContext *gb,
                              int *last_dc, int16_t *block, int component,
                              int dc_index, int ac_index, const uint16_t *quant_matrix)
{
    int code, i, j, level, val;

    /* DC coef */
    int ret = mjpeg_decode_dc_gb(s, gb, dc_index, &val);
    if (ret < 0)
        return ret;

    val = val * (unsigned)quant_matrix[0] + last_dc[component];
    last_dc[component] = val;
    block[0] = av_clip_int16(val);
    /* AC coefs */
    i = 0;
    {
        OPEN_READER(re, gb);
        do {
            UPDATE_CACHE(re, gb);
            GET_VLC(code, re, gb, s->vlcs[1][ac_index].table, 9, 2);

            i += ((unsigned)code) >> 4;
            code &= 0xf;
            if (code) {
                {
                    int cache = GET_CACHE(re, gb);
                    int sign  = (~cache) >> 31;
                    level     = (NEG_USR32(sign ^ cache, code) ^ sign) - sign;
                }

                LAST_SKIP_BITS(re, gb, code);

                if (i > 63) {
                    av_log(s->avctx, AV_LOG_ERROR, "error count: %d\n", i);
                    return AVERROR_INVALIDDATA;
                }
                j        = s->permutated_scantable[i];
                block[j] = level * quant_matrix[i];
            }
        } while (i < 63);
        CLOSE_READER(re, gb);
    }

    return 0;
}

static int decode_block(MJpegDecodeContext *s, int16_t *block, int component,
                        int dc_index, int ac_index, uint16_t *quant_matrix)
{
    return decode_block_local(s, &s->gb, s->last_dc, block, component,
                              dc_index, ac_index, quant_matrix);
}

#define MJPEG_FAST_BITS 10
#define MJPEG_FAST_SIZE (1 << MJPEG_FAST_BITS)

static int build_mjpeg_fast_dc_lut(int32_t lut[MJPEG_FAST_SIZE],
                                   const uint8_t lengths[16],
                                   const uint8_t values[256])
{
    uint32_t code = 0;
    int k = 0;

    memset(lut, 0, sizeof(int32_t) * MJPEG_FAST_SIZE);
    for (int len = 1; len <= 16; len++) {
        int cnt = lengths[len - 1];
        if (k + cnt > 256)
            return 0;
        for (int j = 0; j < cnt; j++, k++) {
            int cat = values[k];
            if (code >= (1u << len))
                return 0;
            if (len <= MJPEG_FAST_BITS && cat <= 15) {
                if (cat == 0) {
                    int shift = MJPEG_FAST_BITS - len;
                    uint32_t base = code << shift;
                    uint32_t end  = base + (1u << shift);
                    for (uint32_t idx = base; idx < end; idx++)
                        lut[idx] = len;
                } else if (len + cat <= MJPEG_FAST_BITS) {
                    int total   = len + cat;
                    int shift   = MJPEG_FAST_BITS - total;
                    int n_amp   = 1 << cat;
                    int half    = 1 << (cat - 1);
                    int neg_off = (1 << cat) - 1;
                    uint32_t prefix = code << (MJPEG_FAST_BITS - len);
                    for (int u = 0; u < n_amp; u++) {
                        int val = (u < half) ? (u - neg_off) : u;
                        int32_t entry = (int32_t)(((uint32_t)val << 8) | (uint32_t)total);
                        uint32_t base = prefix | ((uint32_t)u << shift);
                        uint32_t end  = base + (1u << shift);
                        for (uint32_t idx = base; idx < end; idx++)
                            lut[idx] = entry;
                    }
                } else {
                    int shift = MJPEG_FAST_BITS - len;
                    uint32_t base = code << shift;
                    uint32_t end  = base + (1u << shift);
                    int32_t entry = 0x80 | len | (cat << 8);
                    for (uint32_t idx = base; idx < end; idx++)
                        lut[idx] = entry;
                }
            }
            code++;
        }
        code <<= 1;
    }
    return k > 0;
}

static int build_mjpeg_fast_ac_lut(int32_t lut[MJPEG_FAST_SIZE],
                                   const uint8_t lengths[16],
                                   const uint8_t values[256])
{
    uint32_t code = 0;
    int k = 0;

    for (int i = 0; i < MJPEG_FAST_SIZE; i++)
        lut[i] = 0x8000;
    for (int len = 1; len <= 16; len++) {
        int cnt = lengths[len - 1];
        if (k + cnt > 256)
            return 0;
        for (int j = 0; j < cnt; j++, k++) {
            uint8_t sym = values[k];
            int run = sym >> 4;
            int cat = sym & 0x0F;
            if (code >= (1u << len))
                return 0;
            if (len <= MJPEG_FAST_BITS) {
                if (sym == 0) {
                    int shift = MJPEG_FAST_BITS - len;
                    uint32_t base = code << shift;
                    uint32_t end  = base + (1u << shift);
                    int32_t entry = 0x1000 | len;
                    for (uint32_t idx = base; idx < end; idx++)
                        lut[idx] = entry;
                } else if (cat == 0) {
                    int shift = MJPEG_FAST_BITS - len;
                    uint32_t base = code << shift;
                    uint32_t end  = base + (1u << shift);
                    int32_t entry = 0x2000 | ((run + 1) << 5) | len;
                    for (uint32_t idx = base; idx < end; idx++)
                        lut[idx] = entry;
                } else if (len + cat <= MJPEG_FAST_BITS) {
                    int total   = len + cat;
                    int shift   = MJPEG_FAST_BITS - total;
                    int n_amp   = 1 << cat;
                    int half    = 1 << (cat - 1);
                    int neg_off = (1 << cat) - 1;
                    uint32_t prefix   = code << (MJPEG_FAST_BITS - len);
                    uint32_t low_meta = (uint32_t)(((run + 1) << 5) | total);
                    for (int u = 0; u < n_amp; u++) {
                        int val = (u < half) ? (u - neg_off) : u;
                        int32_t entry = (int32_t)(((uint32_t)val << 16) | low_meta);
                        uint32_t base = prefix | ((uint32_t)u << shift);
                        uint32_t end  = base + (1u << shift);
                        for (uint32_t idx = base; idx < end; idx++)
                            lut[idx] = entry;
                    }
                } else {
                    int shift = MJPEG_FAST_BITS - len;
                    uint32_t base = code << shift;
                    uint32_t end  = base + (1u << shift);
                    int32_t entry = 0x4000 | (cat << 16) | ((run + 1) << 5) | len;
                    for (uint32_t idx = base; idx < end; idx++)
                        lut[idx] = entry;
                }
            }
            code++;
        }
        code <<= 1;
    }
    return k > 0;
}

/* Fast baseline/sequential block decode using unified 10-bit DC & AC LUTs.
 * Returns: < 0 on error, 1 if DC-only (dc_out set, block untouched),
 *          0 if AC coefficients present (block cleared & populated). */
#if HAVE_FAST_64BIT && !CACHED_BITSTREAM_READER
static av_always_inline int decode_block_fast_local(MJpegDecodeContext *s,
                                                    GetBitContext *gb, int *last_dc,
                                                    int16_t *block,
                                                    int component, int dc_index, int ac_index,
                                                    const uint16_t *quant_matrix,
                                                    const int32_t *dc_lut, const int32_t *ac_lut,
                                                    int16_t *dc_out)
{
    const uint8_t *const buf = gb->buffer;
    const unsigned int size_plus8 = gb->size_in_bits_plus8;
    const uint8_t *const perm = s->permutated_scantable;
    const VLCElem *const ac_vlc = s->vlcs[1][ac_index].table;
    unsigned int idx = gb->index;
    uint64_t cache;
    int avail, val, i;
    int32_t dce, e;
    int16_t dc_val;

#define MJPEG_REFILL64() do {                                   \
    if (idx > size_plus8)                                       \
        idx = size_plus8;                                       \
    cache = AV_RB64(buf + (idx >> 3)) << (idx & 7);             \
    avail = 64 - (idx & 7);                                     \
} while (0)

    MJPEG_REFILL64();

    /* DC coef */
    dce = dc_lut[cache >> (64 - MJPEG_FAST_BITS)];
    if (dce && !(dce & 0x80)) {
        int nb = dce & 31;
        val = (int16_t)((uint32_t)dce >> 8);
        cache <<= nb;
        idx   += nb;
        avail -= nb;
    } else if (dce & 0x80) {
        int hlen = dce & 31;
        int cat  = (dce >> 8) & 31;
        cache <<= hlen;
        idx   += hlen;
        avail -= hlen;
        {
            int32_t top32 = (int32_t)(cache >> 32);
            int sign = (~top32) >> 31;
            val = (NEG_USR32(sign ^ (uint32_t)top32, cat) ^ sign) - sign;
        }
        cache <<= cat;
        idx   += cat;
        avail -= cat;
    } else {
        gb->index = FFMIN(idx, size_plus8);
        if (mjpeg_decode_dc_gb(s, gb, dc_index, &val) < 0)
            return AVERROR_INVALIDDATA;
        idx = gb->index;
        MJPEG_REFILL64();
    }

    val = val * (unsigned)quant_matrix[0] + last_dc[component];
    last_dc[component] = val;
    dc_val = av_clip_int16(val);

    /* Fast exit on DC-only block (avail >= 32 >= MJPEG_FAST_BITS) */
    e = ac_lut[cache >> (64 - MJPEG_FAST_BITS)];
    if (e & 0x1000) {
        idx += e & 31;
        gb->index = FFMIN(idx, size_plus8);
        *dc_out = dc_val;
        return 1;
    }

    memset(block, 0, 64 * sizeof(*block));
    block[0] = dc_val;
    i = 0;

    for (;;) {
        if (!(e & 0xF000)) {
            int nb    = e & 31;
            int level = (int16_t)((uint32_t)e >> 16);
            cache <<= nb;
            idx   += nb;
            avail -= nb;
            i += (e >> 5) & 31;
            if (i > 63) {
                av_log(s->avctx, AV_LOG_ERROR, "error count: %d\n", i);
                return AVERROR_INVALIDDATA;
            }
            block[perm[i]] = level * quant_matrix[i];
        } else if (e & 0x1000) {
            idx += e & 31;
            break;
        } else if (e & 0x2000) {
            int nb = e & 31;
            cache <<= nb;
            idx   += nb;
            avail -= nb;
            i += (e >> 5) & 31;
        } else if (e & 0x4000) {
            int hlen = e & 31;
            int cat  = (uint32_t)e >> 16;
            int level;
            if (avail < 25)
                MJPEG_REFILL64();
            cache <<= hlen;
            idx   += hlen;
            avail -= hlen;
            {
                int32_t top32 = (int32_t)(cache >> 32);
                int sign = (~top32) >> 31;
                level = (NEG_USR32(sign ^ (uint32_t)top32, cat) ^ sign) - sign;
            }
            cache <<= cat;
            idx   += cat;
            avail -= cat;
            i += (e >> 5) & 31;
            if (i > 63) {
                av_log(s->avctx, AV_LOG_ERROR, "error count: %d\n", i);
                return AVERROR_INVALIDDATA;
            }
            block[perm[i]] = level * quant_matrix[i];
        } else {
            int code;
            gb->index = FFMIN(idx, size_plus8);
            OPEN_READER(re, gb);
            UPDATE_CACHE(re, gb);
            GET_VLC(code, re, gb, ac_vlc, 9, 2);
            i += ((unsigned)code) >> 4;
            code &= 0xf;
            if (code) {
                int c32   = GET_CACHE(re, gb);
                int sign  = (~c32) >> 31;
                int level = (NEG_USR32(sign ^ c32, code) ^ sign) - sign;
                LAST_SKIP_BITS(re, gb, code);
                if (i > 63) {
                    av_log(s->avctx, AV_LOG_ERROR, "error count: %d\n", i);
                    return AVERROR_INVALIDDATA;
                }
                block[perm[i]] = level * quant_matrix[i];
            }
            CLOSE_READER(re, gb);
            idx   = gb->index;
            avail = 0;
        }
        if (i >= 63)
            break;
        if (avail < MJPEG_FAST_BITS)
            MJPEG_REFILL64();
        e = ac_lut[cache >> (64 - MJPEG_FAST_BITS)];
    }

    gb->index = FFMIN(idx, size_plus8);
#undef MJPEG_REFILL64
    return 0;
}
#else
static av_always_inline int decode_block_fast_local(MJpegDecodeContext *s,
                                                    GetBitContext *gb, int *last_dc,
                                                    int16_t *block,
                                                    int component, int dc_index, int ac_index,
                                                    const uint16_t *quant_matrix,
                                                    const int32_t *dc_lut, const int32_t *ac_lut,
                                                    int16_t *dc_out)
{
    const uint8_t *const perm = s->permutated_scantable;
    const VLCElem *const ac_vlc = s->vlcs[1][ac_index].table;
    int val, i, code;
    int32_t dce, e;
    int16_t dc_val;

    OPEN_READER(re, gb);

    /* DC coef */
    UPDATE_CACHE(re, gb);
    dce = dc_lut[SHOW_UBITS(re, gb, MJPEG_FAST_BITS)];
    if (dce && !(dce & 0x80)) {
        val = (int16_t)((uint32_t)dce >> 8);
        SKIP_BITS(re, gb, dce & 31);
        e = ac_lut[SHOW_UBITS(re, gb, MJPEG_FAST_BITS)];
    } else if (dce & 0x80) {
        int hlen = dce & 31;
        int cat  = (dce >> 8) & 31;
        SKIP_BITS(re, gb, hlen);
        {
            int cache = GET_CACHE(re, gb);
            int sign  = (~cache) >> 31;
            val = (NEG_USR32(sign ^ cache, cat) ^ sign) - sign;
        }
        LAST_SKIP_BITS(re, gb, cat);
        UPDATE_CACHE(re, gb);
        e = ac_lut[SHOW_UBITS(re, gb, MJPEG_FAST_BITS)];
    } else {
        CLOSE_READER(re, gb);
        if (mjpeg_decode_dc_gb(s, gb, dc_index, &val) < 0)
            return AVERROR_INVALIDDATA;
        OPEN_READER(re, gb);
        UPDATE_CACHE(re, gb);
        e = ac_lut[SHOW_UBITS(re, gb, MJPEG_FAST_BITS)];
    }

    val = val * (unsigned)quant_matrix[0] + last_dc[component];
    last_dc[component] = val;
    dc_val = av_clip_int16(val);

    if (e & 0x1000) {
        LAST_SKIP_BITS(re, gb, e & 31);
        CLOSE_READER(re, gb);
        *dc_out = dc_val;
        return 1;
    }

    s->bdsp.clear_block(block);
    block[0] = dc_val;
    i = 0;

    if (e & 0xC000)
        UPDATE_CACHE(re, gb);

    for (;;) {
        if (!(e & 0xF000)) {
            int level = (int16_t)((uint32_t)e >> 16);
            LAST_SKIP_BITS(re, gb, e & 31);
            i += (e >> 5) & 31;
            if (i > 63) {
                av_log(s->avctx, AV_LOG_ERROR, "error count: %d\n", i);
                return AVERROR_INVALIDDATA;
            }
            block[perm[i]] = level * quant_matrix[i];
        } else if (e & 0x1000) {
            LAST_SKIP_BITS(re, gb, e & 31);
            break;
        } else if (e & 0x2000) {
            LAST_SKIP_BITS(re, gb, e & 31);
            i += (e >> 5) & 31;
        } else if (e & 0x4000) {
            int hlen = e & 31;
            int cat  = (uint32_t)e >> 16;
            int level;
            SKIP_BITS(re, gb, hlen);
            {
                int cache = GET_CACHE(re, gb);
                int sign  = (~cache) >> 31;
                level = (NEG_USR32(sign ^ cache, cat) ^ sign) - sign;
            }
            LAST_SKIP_BITS(re, gb, cat);
            i += (e >> 5) & 31;
            if (i > 63) {
                av_log(s->avctx, AV_LOG_ERROR, "error count: %d\n", i);
                return AVERROR_INVALIDDATA;
            }
            block[perm[i]] = level * quant_matrix[i];
        } else {
            GET_VLC(code, re, gb, ac_vlc, 9, 2);
            i += ((unsigned)code) >> 4;
            code &= 0xf;
            if (code) {
                int cache = GET_CACHE(re, gb);
                int sign  = (~cache) >> 31;
                int level = (NEG_USR32(sign ^ cache, code) ^ sign) - sign;
                LAST_SKIP_BITS(re, gb, code);
                if (i > 63) {
                    av_log(s->avctx, AV_LOG_ERROR, "error count: %d\n", i);
                    return AVERROR_INVALIDDATA;
                }
                block[perm[i]] = level * quant_matrix[i];
            }
        }
        if (i >= 63)
            break;
        UPDATE_CACHE(re, gb);
        e = ac_lut[SHOW_UBITS(re, gb, MJPEG_FAST_BITS)];
    }

    CLOSE_READER(re, gb);
    return 0;
}
#endif

static av_always_inline int decode_block_fast(MJpegDecodeContext *s, int16_t *block,
                                              int component, int dc_index, int ac_index,
                                              const uint16_t *quant_matrix,
                                              const int32_t *dc_lut, const int32_t *ac_lut,
                                              int16_t *dc_out)
{
    return decode_block_fast_local(s, &s->gb, s->last_dc, block, component,
                                   dc_index, ac_index, quant_matrix,
                                   dc_lut, ac_lut, dc_out);
}

static int decode_dc_progressive(MJpegDecodeContext *s, int16_t *block,
                                 int component, int dc_index,
                                 uint16_t *quant_matrix, int Al)
{
    unsigned val;
    s->bdsp.clear_block(block);
    int ret = mjpeg_decode_dc(s, dc_index, &val);
    if (ret < 0)
        return ret;

    val = (val * (quant_matrix[0] << Al)) + s->last_dc[component];
    s->last_dc[component] = val;
    block[0] = val;
    return 0;
}

/* decode block and dequantize - progressive JPEG version */
static int decode_block_progressive(MJpegDecodeContext *s, int16_t *block,
                                    uint8_t *last_nnz, int ac_index,
                                    uint16_t *quant_matrix,
                                    int Ss, int Se, int Al, int *EOBRUN)
{
    int code, i, j, val, run;
    unsigned level;

    if (*EOBRUN) {
        (*EOBRUN)--;
        return 0;
    }

    {
        OPEN_READER(re, &s->gb);
        for (i = Ss; ; i++) {
            UPDATE_CACHE(re, &s->gb);
            GET_VLC(code, re, &s->gb, s->vlcs[2][ac_index].table, 9, 2);

            run = ((unsigned) code) >> 4;
            code &= 0xF;
            if (code) {
                i += run;

                {
                    int cache = GET_CACHE(re, &s->gb);
                    int sign  = (~cache) >> 31;
                    level     = (NEG_USR32(sign ^ cache,code) ^ sign) - sign;
                }

                LAST_SKIP_BITS(re, &s->gb, code);

                if (i >= Se) {
                    if (i == Se) {
                        j = s->permutated_scantable[Se];
                        block[j] = level * (quant_matrix[Se] << Al);
                        break;
                    }
                    av_log(s->avctx, AV_LOG_ERROR, "error count: %d\n", i);
                    return AVERROR_INVALIDDATA;
                }
                j = s->permutated_scantable[i];
                block[j] = level * (quant_matrix[i] << Al);
            } else {
                if (run == 0xF) { // ZRL - skip 15 coefficients
                    i += 15;
                    if (i >= Se) {
                        av_log(s->avctx, AV_LOG_ERROR, "ZRL overflow: %d\n", i);
                        return AVERROR_INVALIDDATA;
                    }
                } else {
                    val = (1 << run);
                    if (run) {
                        // Given that GET_VLC reloads internally, we always
                        // have at least 16 bits in the cache here.
                        val += NEG_USR32(GET_CACHE(re, &s->gb), run);
                        LAST_SKIP_BITS(re, &s->gb, run);
                    }
                    *EOBRUN = val - 1;
                    break;
                }
            }
        }
        CLOSE_READER(re, &s->gb);
    }

    if (i > *last_nnz)
        *last_nnz = i;

    return 0;
}

#define REFINE_BIT(j) {                                             \
    UPDATE_CACHE(re, &s->gb);                                       \
    sign = block[j] >> 15;                                          \
    block[j] += SHOW_UBITS(re, &s->gb, 1) *                         \
                ((quant_matrix[i] ^ sign) - sign) << Al;            \
    LAST_SKIP_BITS(re, &s->gb, 1);                                  \
}

#define ZERO_RUN                                                    \
for (; ; i++) {                                                     \
    if (i > last) {                                                 \
        i += run;                                                   \
        if (i > Se) {                                               \
            av_log(s->avctx, AV_LOG_ERROR, "error count: %d\n", i); \
            return -1;                                              \
        }                                                           \
        break;                                                      \
    }                                                               \
    j = s->permutated_scantable[i];                                 \
    if (block[j])                                                   \
        REFINE_BIT(j)                                               \
    else if (run-- == 0)                                            \
        break;                                                      \
}

/* decode block and dequantize - progressive JPEG refinement pass */
static int decode_block_refinement(MJpegDecodeContext *s, int16_t *block,
                                   uint8_t *last_nnz,
                                   int ac_index, uint16_t *quant_matrix,
                                   int Ss, int Se, int Al, int *EOBRUN)
{
    int code, i = Ss, j, sign, val, run;
    int last    = FFMIN(Se, *last_nnz);

    OPEN_READER(re, &s->gb);
    if (*EOBRUN) {
        (*EOBRUN)--;
    } else {
        for (; ; i++) {
            UPDATE_CACHE(re, &s->gb);
            GET_VLC(code, re, &s->gb, s->vlcs[2][ac_index].table, 9, 2);

            if (code & 0xF) {
                run = ((unsigned) code) >> 4;
                val = SHOW_UBITS(re, &s->gb, 1);
                LAST_SKIP_BITS(re, &s->gb, 1);
                ZERO_RUN;
                j = s->permutated_scantable[i];
                val--;
                block[j] = ((quant_matrix[i] << Al) ^ val) - val;
                if (i == Se) {
                    if (i > *last_nnz)
                        *last_nnz = i;
                    CLOSE_READER(re, &s->gb);
                    return 0;
                }
            } else {
                run = ((unsigned) code) >> 4;
                if (run == 0xF) {
                    ZERO_RUN;
                } else {
                    val = run;
                    run = (1 << run);
                    if (val) {
                        // Given that GET_VLC reloads internally, we always
                        // have at least 16 bits in the cache here.
                        run += SHOW_UBITS(re, &s->gb, val);
                        LAST_SKIP_BITS(re, &s->gb, val);
                    }
                    *EOBRUN = run - 1;
                    break;
                }
            }
        }

        if (i > *last_nnz)
            *last_nnz = i;
    }

    for (; i <= last; i++) {
        j = s->permutated_scantable[i];
        if (block[j])
            REFINE_BIT(j)
    }
    CLOSE_READER(re, &s->gb);

    return 0;
}
#undef REFINE_BIT
#undef ZERO_RUN

#if HAVE_FAST_64BIT && !CACHED_BITSTREAM_READER
#define LJPEG_REFILL64(cache, idx, avail, buf, size_plus8) do {             \
    if ((idx) > (size_plus8))                                               \
        (idx) = (size_plus8);                                               \
    (cache) = AV_RB64((buf) + ((idx) >> 3)) << ((idx) & 7);                 \
    (avail) = 64 - ((idx) & 7);                                             \
} while (0)

#define LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8,         \
                             dc_lut, dc_idx, out_val) do {                  \
    int32_t _dce;                                                           \
    if ((avail) < 25)                                                       \
        LJPEG_REFILL64(cache, idx, avail, buf, size_plus8);                 \
    _dce = (dc_lut)[(cache) >> (64 - MJPEG_FAST_BITS)];                     \
    if (_dce && !(_dce & 0x80)) {                                           \
        int _nb = _dce & 31;                                                \
        (out_val) = (int16_t)((uint32_t)_dce >> 8);                         \
        (cache) <<= _nb;                                                    \
        (idx)    += _nb;                                                    \
        (avail)  -= _nb;                                                    \
    } else if (_dce & 0x80) {                                               \
        int _hlen = _dce & 31;                                              \
        int _cat  = (_dce >> 8) & 31;                                       \
        int32_t _top32;                                                     \
        int _sign;                                                          \
        (cache) <<= _hlen;                                                  \
        (idx)    += _hlen;                                                  \
        (avail)  -= _hlen;                                                  \
        _top32 = (int32_t)((cache) >> 32);                                  \
        _sign  = (~_top32) >> 31;                                           \
        (out_val) = (NEG_USR32(_sign ^ (uint32_t)_top32, _cat) ^ _sign) - _sign; \
        (cache) <<= _cat;                                                   \
        (idx)    += _cat;                                                   \
        (avail)  -= _cat;                                                   \
    } else {                                                                \
        int _ret;                                                           \
        (s)->gb.index = FFMIN((idx), (size_plus8));                         \
        _ret = mjpeg_decode_dc((s), (dc_idx), &(out_val));                  \
        if (_ret < 0)                                                       \
            return _ret;                                                    \
        (idx) = (s)->gb.index;                                              \
        LJPEG_REFILL64(cache, idx, avail, buf, size_plus8);                 \
    }                                                                       \
} while (0)

static av_always_inline int ljpeg_predict_val(int topleft, int top, int left, int pred)
{
    int ret;
    PREDICT(ret, topleft, top, left, pred);
    return ret;
}

static int ljpeg_decode_rgb_scan_fast(MJpegDecodeContext *s,
                                      int32_t dc_luts[4][MJPEG_FAST_SIZE])
{
    const int nb_components   = s->nb_components_sos;
    const int predictor       = s->Ss;
    const int point_transform = s->Al;
    const int linesize        = s->linesize[0];
    const int mb_width        = s->mb_width;
    const int mb_height       = s->mb_height;
    const int mask            = ((1 << s->bits) - 1) << point_transform;
    const uint16_t mask16     = (uint16_t)mask;
    const int init_val        = 1 << (s->bits - 1);
    uint16_t (*buffer)[4]     = s->ljpeg_buffer;
    int ret;

    ret = ff_mjpeg_unescape_sos(s);
    if (ret < 0)
        return ret;
    s->restart_count = 0;

    const uint8_t *const buf      = s->gb.buffer;
    const int size_in_bits        = s->gb.size_in_bits;
    const unsigned int size_plus8 = s->gb.size_in_bits_plus8;
    unsigned int idx              = s->gb.index;
    uint64_t cache                = 0;
    int avail                     = 0;

    LJPEG_REFILL64(cache, idx, avail, buf, size_plus8);

    /* Fast path 1: CinemaDNG 2-component Bayer (12/14/16-bit lossless JPEG) */
    if (s->bayer && nb_components == 2 && s->nb_components == 2 && s->bits > 8) {
        const int di0 = s->dc_index[0], di1 = s->dc_index[1];
        const int32_t *lut0 = dc_luts[di0];
        const int32_t *lut1 = dc_luts[di1];
        int16_t *diff_buf = NULL;

        if (predictor == 2 && point_transform == 0) {
            av_fast_malloc(&s->ljpeg_diff_buf, &s->ljpeg_diff_buf_size,
                           (unsigned)mb_width * 2 * sizeof(*s->ljpeg_diff_buf));
            if (!s->ljpeg_diff_buf)
                return AVERROR(ENOMEM);
            diff_buf = s->ljpeg_diff_buf;
        }

        for (int mb_y = 0; mb_y < mb_height; mb_y++) {
            uint8_t *ptr = s->picture_ptr->data[0] + (ptrdiff_t)linesize * mb_y;
            uint16_t *dst16;
            const uint16_t *prev16;
            if (s->interlaced && s->bottom_field)
                ptr += linesize >> 1;
            dst16  = (uint16_t *)ptr;
            prev16 = mb_y ? (const uint16_t *)(ptr - linesize) : NULL;

            if (mb_y == 0 || predictor == 1) {
                int l0 = mb_y ? prev16[0] : init_val;
                int l1 = mb_y ? prev16[1] : init_val;
                if (point_transform == 0) {
                    for (int mb_x = 0; mb_x < mb_width; mb_x++) {
                        int dc0, dc1;
                        if ((int)idx >= size_in_bits) {
                            s->gb.index = FFMIN(idx, size_plus8);
                            av_log(s->avctx, AV_LOG_ERROR, "bitstream end in rgb_scan\n");
                            return AVERROR_INVALIDDATA;
                        }
                        LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut0, di0, dc0);
                        LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut1, di1, dc1);
                        l0 = mask & (l0 + (unsigned)dc0);
                        l1 = mask & (l1 + (unsigned)dc1);
                        dst16[2 * mb_x + 0] = (uint16_t)l0;
                        dst16[2 * mb_x + 1] = (uint16_t)l1;
                    }
                } else {
                    for (int mb_x = 0; mb_x < mb_width; mb_x++) {
                        int dc0, dc1;
                        if ((int)idx >= size_in_bits) {
                            s->gb.index = FFMIN(idx, size_plus8);
                            av_log(s->avctx, AV_LOG_ERROR, "bitstream end in rgb_scan\n");
                            return AVERROR_INVALIDDATA;
                        }
                        LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut0, di0, dc0);
                        LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut1, di1, dc1);
                        l0 = mask & (l0 + ((unsigned)dc0 << point_transform));
                        l1 = mask & (l1 + ((unsigned)dc1 << point_transform));
                        dst16[2 * mb_x + 0] = (uint16_t)l0;
                        dst16[2 * mb_x + 1] = (uint16_t)l1;
                    }
                }
            } else if (predictor == 2 && point_transform == 0) {
                for (int mb_x = 0; mb_x < mb_width; mb_x++) {
                    int dc0, dc1;
                    if ((int)idx >= size_in_bits) {
                        s->gb.index = FFMIN(idx, size_plus8);
                        av_log(s->avctx, AV_LOG_ERROR, "bitstream end in rgb_scan\n");
                        return AVERROR_INVALIDDATA;
                    }
                    LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut0, di0, dc0);
                    LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut1, di1, dc1);
                    diff_buf[2 * mb_x + 0] = (int16_t)dc0;
                    diff_buf[2 * mb_x + 1] = (int16_t)dc1;
                }
                s->dsp.add_pred2_u16(dst16, prev16, diff_buf, 2 * mb_width, mask16);
            } else {
                int l0, l1, t0 = prev16[0], t1 = prev16[1];
                int dc0, dc1;
                if ((int)idx >= size_in_bits) {
                    s->gb.index = FFMIN(idx, size_plus8);
                    av_log(s->avctx, AV_LOG_ERROR, "bitstream end in rgb_scan\n");
                    return AVERROR_INVALIDDATA;
                }
                LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut0, di0, dc0);
                LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut1, di1, dc1);
                l0 = mask & (t0 + ((unsigned)dc0 << point_transform));
                l1 = mask & (t1 + ((unsigned)dc1 << point_transform));
                dst16[0] = (uint16_t)l0;
                dst16[1] = (uint16_t)l1;

                for (int mb_x = 1; mb_x < mb_width; mb_x++) {
                    int tl0 = t0, tl1 = t1;
                    int p0, p1;
                    if ((int)idx >= size_in_bits) {
                        s->gb.index = FFMIN(idx, size_plus8);
                        av_log(s->avctx, AV_LOG_ERROR, "bitstream end in rgb_scan\n");
                        return AVERROR_INVALIDDATA;
                    }
                    t0 = prev16[2 * mb_x + 0];
                    t1 = prev16[2 * mb_x + 1];
                    p0 = ljpeg_predict_val(tl0, t0, l0, predictor);
                    p1 = ljpeg_predict_val(tl1, t1, l1, predictor);
                    LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut0, di0, dc0);
                    LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut1, di1, dc1);
                    l0 = mask & (p0 + ((unsigned)dc0 << point_transform));
                    l1 = mask & (p1 + ((unsigned)dc1 << point_transform));
                    dst16[2 * mb_x + 0] = (uint16_t)l0;
                    dst16[2 * mb_x + 1] = (uint16_t)l1;
                }
            }
        }
        s->gb.index = FFMIN(idx, size_plus8);
        return 0;
    }

    /* Fast path 2: 3 or 4 components (LJPEG BGR24 / BGRA / RGB48 / RGBA64) & 1-comp Bayer */
    int16_t *diff_buf = NULL;
    if (predictor == 2 && point_transform == 0) {
        av_fast_malloc(&s->ljpeg_diff_buf, &s->ljpeg_diff_buf_size,
                       (unsigned)mb_width * 4 * sizeof(*s->ljpeg_diff_buf));
        if (!s->ljpeg_diff_buf)
            return AVERROR(ENOMEM);
        diff_buf = s->ljpeg_diff_buf;
    }

    for (int i = 0; i < 4; i++)
        buffer[0][i] = init_val;

    for (int mb_y = 0; mb_y < mb_height; mb_y++) {
        uint8_t *ptr = s->picture_ptr->data[0] + (ptrdiff_t)linesize * mb_y;
        if (s->interlaced && s->bottom_field)
            ptr += linesize >> 1;

        if (nb_components == 3 && point_transform == 0) {
            const int di0 = s->dc_index[0], di1 = s->dc_index[1], di2 = s->dc_index[2];
            const int32_t *lut0 = dc_luts[di0];
            const int32_t *lut1 = dc_luts[di1];
            const int32_t *lut2 = dc_luts[di2];

            if (mb_y == 0 || predictor == 1) {
                int l0 = buffer[0][0], l1 = buffer[0][1], l2 = buffer[0][2];
                for (int mb_x = 0; mb_x < mb_width; mb_x++) {
                    int dc0, dc1, dc2;
                    if ((int)idx >= size_in_bits) {
                        s->gb.index = FFMIN(idx, size_plus8);
                        av_log(s->avctx, AV_LOG_ERROR, "bitstream end in rgb_scan\n");
                        return AVERROR_INVALIDDATA;
                    }
                    LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut0, di0, dc0);
                    LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut1, di1, dc1);
                    LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut2, di2, dc2);
                    l0 = mask & (l0 + (unsigned)dc0);
                    l1 = mask & (l1 + (unsigned)dc1);
                    l2 = mask & (l2 + (unsigned)dc2);
                    buffer[mb_x][0] = (uint16_t)l0;
                    buffer[mb_x][1] = (uint16_t)l1;
                    buffer[mb_x][2] = (uint16_t)l2;
                }
            } else if (predictor == 2) {
                for (int mb_x = 0; mb_x < mb_width; mb_x++) {
                    int dc0, dc1, dc2;
                    if ((int)idx >= size_in_bits) {
                        s->gb.index = FFMIN(idx, size_plus8);
                        av_log(s->avctx, AV_LOG_ERROR, "bitstream end in rgb_scan\n");
                        return AVERROR_INVALIDDATA;
                    }
                    LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut0, di0, dc0);
                    LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut1, di1, dc1);
                    LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut2, di2, dc2);
                    diff_buf[4 * mb_x + 0] = (int16_t)dc0;
                    diff_buf[4 * mb_x + 1] = (int16_t)dc1;
                    diff_buf[4 * mb_x + 2] = (int16_t)dc2;
                    diff_buf[4 * mb_x + 3] = 0;
                }
                s->dsp.add_pred2_u16(&buffer[0][0], &buffer[0][0], diff_buf,
                                     4 * mb_width, mask16);
            } else if (predictor == 3) {
                int t0 = buffer[0][0], t1 = buffer[0][1], t2 = buffer[0][2];
                int dc0, dc1, dc2;
                if ((int)idx >= size_in_bits) {
                    s->gb.index = FFMIN(idx, size_plus8);
                    av_log(s->avctx, AV_LOG_ERROR, "bitstream end in rgb_scan\n");
                    return AVERROR_INVALIDDATA;
                }
                LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut0, di0, dc0);
                LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut1, di1, dc1);
                LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut2, di2, dc2);
                buffer[0][0] = (uint16_t)(mask & (t0 + (unsigned)dc0));
                buffer[0][1] = (uint16_t)(mask & (t1 + (unsigned)dc1));
                buffer[0][2] = (uint16_t)(mask & (t2 + (unsigned)dc2));
                for (int mb_x = 1; mb_x < mb_width; mb_x++) {
                    int tl0 = t0, tl1 = t1, tl2 = t2;
                    if ((int)idx >= size_in_bits) {
                        s->gb.index = FFMIN(idx, size_plus8);
                        av_log(s->avctx, AV_LOG_ERROR, "bitstream end in rgb_scan\n");
                        return AVERROR_INVALIDDATA;
                    }
                    t0 = buffer[mb_x][0]; t1 = buffer[mb_x][1]; t2 = buffer[mb_x][2];
                    LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut0, di0, dc0);
                    LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut1, di1, dc1);
                    LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut2, di2, dc2);
                    buffer[mb_x][0] = (uint16_t)(mask & (tl0 + (unsigned)dc0));
                    buffer[mb_x][1] = (uint16_t)(mask & (tl1 + (unsigned)dc1));
                    buffer[mb_x][2] = (uint16_t)(mask & (tl2 + (unsigned)dc2));
                }
            } else {
                int t0 = buffer[0][0], t1 = buffer[0][1], t2 = buffer[0][2];
                int l0, l1, l2, dc0, dc1, dc2;
                if ((int)idx >= size_in_bits) {
                    s->gb.index = FFMIN(idx, size_plus8);
                    av_log(s->avctx, AV_LOG_ERROR, "bitstream end in rgb_scan\n");
                    return AVERROR_INVALIDDATA;
                }
                LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut0, di0, dc0);
                LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut1, di1, dc1);
                LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut2, di2, dc2);
                l0 = mask & (t0 + (unsigned)dc0);
                l1 = mask & (t1 + (unsigned)dc1);
                l2 = mask & (t2 + (unsigned)dc2);
                buffer[0][0] = (uint16_t)l0; buffer[0][1] = (uint16_t)l1; buffer[0][2] = (uint16_t)l2;
                for (int mb_x = 1; mb_x < mb_width; mb_x++) {
                    int tl0 = t0, tl1 = t1, tl2 = t2;
                    int p0, p1, p2;
                    if ((int)idx >= size_in_bits) {
                        s->gb.index = FFMIN(idx, size_plus8);
                        av_log(s->avctx, AV_LOG_ERROR, "bitstream end in rgb_scan\n");
                        return AVERROR_INVALIDDATA;
                    }
                    t0 = buffer[mb_x][0]; t1 = buffer[mb_x][1]; t2 = buffer[mb_x][2];
                    p0 = ljpeg_predict_val(tl0, t0, l0, predictor);
                    p1 = ljpeg_predict_val(tl1, t1, l1, predictor);
                    p2 = ljpeg_predict_val(tl2, t2, l2, predictor);
                    LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut0, di0, dc0);
                    LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut1, di1, dc1);
                    LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut2, di2, dc2);
                    l0 = mask & (p0 + (unsigned)dc0);
                    l1 = mask & (p1 + (unsigned)dc1);
                    l2 = mask & (p2 + (unsigned)dc2);
                    buffer[mb_x][0] = (uint16_t)l0;
                    buffer[mb_x][1] = (uint16_t)l1;
                    buffer[mb_x][2] = (uint16_t)l2;
                }
            }
        } else if (nb_components == 4 && point_transform == 0) {
            const int di0 = s->dc_index[0], di1 = s->dc_index[1];
            const int di2 = s->dc_index[2], di3 = s->dc_index[3];
            const int32_t *lut0 = dc_luts[di0], *lut1 = dc_luts[di1];
            const int32_t *lut2 = dc_luts[di2], *lut3 = dc_luts[di3];

            if (mb_y == 0 || predictor == 1) {
                int l0 = buffer[0][0], l1 = buffer[0][1], l2 = buffer[0][2], l3 = buffer[0][3];
                for (int mb_x = 0; mb_x < mb_width; mb_x++) {
                    int dc0, dc1, dc2, dc3;
                    if ((int)idx >= size_in_bits) {
                        s->gb.index = FFMIN(idx, size_plus8);
                        av_log(s->avctx, AV_LOG_ERROR, "bitstream end in rgb_scan\n");
                        return AVERROR_INVALIDDATA;
                    }
                    LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut0, di0, dc0);
                    LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut1, di1, dc1);
                    LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut2, di2, dc2);
                    LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut3, di3, dc3);
                    l0 = mask & (l0 + (unsigned)dc0);
                    l1 = mask & (l1 + (unsigned)dc1);
                    l2 = mask & (l2 + (unsigned)dc2);
                    l3 = mask & (l3 + (unsigned)dc3);
                    buffer[mb_x][0] = (uint16_t)l0; buffer[mb_x][1] = (uint16_t)l1;
                    buffer[mb_x][2] = (uint16_t)l2; buffer[mb_x][3] = (uint16_t)l3;
                }
            } else if (predictor == 2) {
                for (int mb_x = 0; mb_x < mb_width; mb_x++) {
                    int dc0, dc1, dc2, dc3;
                    if ((int)idx >= size_in_bits) {
                        s->gb.index = FFMIN(idx, size_plus8);
                        av_log(s->avctx, AV_LOG_ERROR, "bitstream end in rgb_scan\n");
                        return AVERROR_INVALIDDATA;
                    }
                    LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut0, di0, dc0);
                    LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut1, di1, dc1);
                    LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut2, di2, dc2);
                    LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut3, di3, dc3);
                    diff_buf[4 * mb_x + 0] = (int16_t)dc0;
                    diff_buf[4 * mb_x + 1] = (int16_t)dc1;
                    diff_buf[4 * mb_x + 2] = (int16_t)dc2;
                    diff_buf[4 * mb_x + 3] = (int16_t)dc3;
                }
                s->dsp.add_pred2_u16(&buffer[0][0], &buffer[0][0], diff_buf,
                                     4 * mb_width, mask16);
            } else if (predictor == 3) {
                int t0 = buffer[0][0], t1 = buffer[0][1], t2 = buffer[0][2], t3 = buffer[0][3];
                int dc0, dc1, dc2, dc3;
                if ((int)idx >= size_in_bits) {
                    s->gb.index = FFMIN(idx, size_plus8);
                    av_log(s->avctx, AV_LOG_ERROR, "bitstream end in rgb_scan\n");
                    return AVERROR_INVALIDDATA;
                }
                LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut0, di0, dc0);
                LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut1, di1, dc1);
                LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut2, di2, dc2);
                LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut3, di3, dc3);
                buffer[0][0] = (uint16_t)(mask & (t0 + (unsigned)dc0));
                buffer[0][1] = (uint16_t)(mask & (t1 + (unsigned)dc1));
                buffer[0][2] = (uint16_t)(mask & (t2 + (unsigned)dc2));
                buffer[0][3] = (uint16_t)(mask & (t3 + (unsigned)dc3));
                for (int mb_x = 1; mb_x < mb_width; mb_x++) {
                    int tl0 = t0, tl1 = t1, tl2 = t2, tl3 = t3;
                    if ((int)idx >= size_in_bits) {
                        s->gb.index = FFMIN(idx, size_plus8);
                        av_log(s->avctx, AV_LOG_ERROR, "bitstream end in rgb_scan\n");
                        return AVERROR_INVALIDDATA;
                    }
                    t0 = buffer[mb_x][0]; t1 = buffer[mb_x][1];
                    t2 = buffer[mb_x][2]; t3 = buffer[mb_x][3];
                    LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut0, di0, dc0);
                    LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut1, di1, dc1);
                    LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut2, di2, dc2);
                    LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut3, di3, dc3);
                    buffer[mb_x][0] = (uint16_t)(mask & (tl0 + (unsigned)dc0));
                    buffer[mb_x][1] = (uint16_t)(mask & (tl1 + (unsigned)dc1));
                    buffer[mb_x][2] = (uint16_t)(mask & (tl2 + (unsigned)dc2));
                    buffer[mb_x][3] = (uint16_t)(mask & (tl3 + (unsigned)dc3));
                }
            } else {
                int t0 = buffer[0][0], t1 = buffer[0][1], t2 = buffer[0][2], t3 = buffer[0][3];
                int l0, l1, l2, l3, dc0, dc1, dc2, dc3;
                if ((int)idx >= size_in_bits) {
                    s->gb.index = FFMIN(idx, size_plus8);
                    av_log(s->avctx, AV_LOG_ERROR, "bitstream end in rgb_scan\n");
                    return AVERROR_INVALIDDATA;
                }
                LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut0, di0, dc0);
                LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut1, di1, dc1);
                LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut2, di2, dc2);
                LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut3, di3, dc3);
                l0 = mask & (t0 + (unsigned)dc0); l1 = mask & (t1 + (unsigned)dc1);
                l2 = mask & (t2 + (unsigned)dc2); l3 = mask & (t3 + (unsigned)dc3);
                buffer[0][0] = (uint16_t)l0; buffer[0][1] = (uint16_t)l1;
                buffer[0][2] = (uint16_t)l2; buffer[0][3] = (uint16_t)l3;
                for (int mb_x = 1; mb_x < mb_width; mb_x++) {
                    int tl0 = t0, tl1 = t1, tl2 = t2, tl3 = t3;
                    int p0, p1, p2, p3;
                    if ((int)idx >= size_in_bits) {
                        s->gb.index = FFMIN(idx, size_plus8);
                        av_log(s->avctx, AV_LOG_ERROR, "bitstream end in rgb_scan\n");
                        return AVERROR_INVALIDDATA;
                    }
                    t0 = buffer[mb_x][0]; t1 = buffer[mb_x][1];
                    t2 = buffer[mb_x][2]; t3 = buffer[mb_x][3];
                    p0 = ljpeg_predict_val(tl0, t0, l0, predictor);
                    p1 = ljpeg_predict_val(tl1, t1, l1, predictor);
                    p2 = ljpeg_predict_val(tl2, t2, l2, predictor);
                    p3 = ljpeg_predict_val(tl3, t3, l3, predictor);
                    LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut0, di0, dc0);
                    LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut1, di1, dc1);
                    LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut2, di2, dc2);
                    LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut3, di3, dc3);
                    l0 = mask & (p0 + (unsigned)dc0); l1 = mask & (p1 + (unsigned)dc1);
                    l2 = mask & (p2 + (unsigned)dc2); l3 = mask & (p3 + (unsigned)dc3);
                    buffer[mb_x][0] = (uint16_t)l0; buffer[mb_x][1] = (uint16_t)l1;
                    buffer[mb_x][2] = (uint16_t)l2; buffer[mb_x][3] = (uint16_t)l3;
                }
            }
        } else {
            int left[4], top[4], topleft[4];
            for (int i = 0; i < 4; i++)
                top[i] = left[i] = topleft[i] = buffer[0][i];

            for (int mb_x = 0; mb_x < mb_width; mb_x++) {
                int modified_predictor = (mb_y == 0 || !mb_x) ? 1 : predictor;
                if ((int)idx >= size_in_bits) {
                    s->gb.index = FFMIN(idx, size_plus8);
                    av_log(s->avctx, AV_LOG_ERROR, "bitstream end in rgb_scan\n");
                    return AVERROR_INVALIDDATA;
                }
                for (int i = 0; i < nb_components; i++) {
                    int pred, dc;
                    int di = s->dc_index[i];
                    topleft[i] = top[i];
                    top[i]     = buffer[mb_x][i];
                    PREDICT(pred, topleft[i], top[i], left[i], modified_predictor);
                    LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, dc_luts[di], di, dc);
                    left[i] = buffer[mb_x][i] =
                        mask & (pred + (unsigned)(dc * (1 << point_transform)));
                }
            }
        }

        if (s->rct && s->nb_components == 4) {
            s->dsp.rct_to_abgr(ptr, buffer, mb_width);
        } else if (s->nb_components == 4) {
            for (int i = 0; i < nb_components; i++) {
                int c = s->comp_index[i];
                if (s->bits <= 8) {
                    for (int mb_x = 0; mb_x < mb_width; mb_x++)
                        ptr[4 * mb_x + 3 - c] = buffer[mb_x][i];
                } else if (s->bits == 9) {
                    return AVERROR_PATCHWELCOME;
                } else {
                    for (int mb_x = 0; mb_x < mb_width; mb_x++)
                        ((uint16_t *)ptr)[4 * mb_x + c] = buffer[mb_x][i];
                }
            }
        } else if (s->rct) {
            s->dsp.rct_to_bgr24(ptr, buffer, mb_width);
        } else if (s->pegasus_rct) {
            for (int mb_x = 0; mb_x < mb_width; mb_x++) {
                ptr[3 * mb_x + 1] = buffer[mb_x][0] - ((buffer[mb_x][1] + buffer[mb_x][2]) >> 2);
                ptr[3 * mb_x + 0] = buffer[mb_x][1] + ptr[3 * mb_x + 1];
                ptr[3 * mb_x + 2] = buffer[mb_x][2] + ptr[3 * mb_x + 1];
            }
        } else if (s->bayer) {
            if (s->bits <= 8)
                return AVERROR_PATCHWELCOME;
            if (nb_components == 1) {
                for (int mb_x = 0; mb_x < mb_width; mb_x++)
                    ((uint16_t *)ptr)[mb_x] = buffer[mb_x][0];
            } else if (nb_components == 2) {
                for (int mb_x = 0; mb_x < mb_width; mb_x++) {
                    ((uint16_t *)ptr)[2 * mb_x + 0] = buffer[mb_x][0];
                    ((uint16_t *)ptr)[2 * mb_x + 1] = buffer[mb_x][1];
                }
            }
        } else {
            for (int i = 0; i < nb_components; i++) {
                int c = s->comp_index[i];
                if (s->bits <= 8) {
                    for (int mb_x = 0; mb_x < mb_width; mb_x++)
                        ptr[3 * mb_x + 2 - c] = buffer[mb_x][i];
                } else if (s->bits == 9) {
                    return AVERROR_PATCHWELCOME;
                } else {
                    for (int mb_x = 0; mb_x < mb_width; mb_x++)
                        ((uint16_t *)ptr)[3 * mb_x + 2 - c] = buffer[mb_x][i];
                }
            }
        }
    }

    s->gb.index = FFMIN(idx, size_plus8);
    return 0;
}
#endif

/* Handles 1 to 4 components */
static int ljpeg_decode_rgb_scan(MJpegDecodeContext *s)
{
    int nb_components = s->nb_components_sos;
    int predictor = s->Ss;
    int point_transform = s->Al;
    int i, mb_x, mb_y;
    uint16_t (*buffer)[4];
    int left[4], top[4], topleft[4];
    const int linesize = s->linesize[0];
    const int mask     = ((1 << s->bits) - 1) << point_transform;
    int resync_mb_y = 0;
    int resync_mb_x = 0;
    int ret;

    if (!s->bayer && s->nb_components < 3)
        return AVERROR_INVALIDDATA;
    if (s->bayer && s->nb_components > 2)
        return AVERROR_INVALIDDATA;
    if (s->nb_components <= 0 || s->nb_components > 4)
        return AVERROR_INVALIDDATA;
    if (s->v_max != 1 || s->h_max != 1 || !s->lossless)
        return AVERROR_INVALIDDATA;
    if (s->bayer) {
        if (s->rct || s->pegasus_rct)
            return AVERROR_INVALIDDATA;
    }
    if ((s->rct || s->pegasus_rct) && nb_components != s->nb_components)
        return AVERROR_INVALIDDATA;

    av_fast_malloc(&s->ljpeg_buffer, &s->ljpeg_buffer_size,
                   (unsigned)s->mb_width * 4 * sizeof(s->ljpeg_buffer[0][0]));
    if (!s->ljpeg_buffer)
        return AVERROR(ENOMEM);

#if HAVE_FAST_64BIT && !CACHED_BITSTREAM_READER
    if (s->restart_interval == 0 && (int64_t)s->mb_width * s->mb_height >= 16) {
        int32_t dc_luts[4][MJPEG_FAST_SIZE];
        int dc_built[4] = { 0 };
        int use_fast = 1;
        for (i = 0; i < nb_components; i++) {
            int di = s->dc_index[i];
            if (!dc_built[di]) {
                if (!build_mjpeg_fast_dc_lut(dc_luts[di],
                                             s->raw_huffman_lengths[0][di],
                                             s->raw_huffman_values[0][di])) {
                    use_fast = 0;
                    break;
                }
                dc_built[di] = 1;
            }
        }
        if (use_fast)
            return ljpeg_decode_rgb_scan_fast(s, dc_luts);
    }
#endif

    buffer = s->ljpeg_buffer;

    for (i = 0; i < 4; i++)
        buffer[0][i] = 1 << (s->bits - 1);

    s->restart_count = -1;

    for (mb_y = 0; mb_y < s->mb_height; mb_y++) {
        uint8_t *ptr = s->picture_ptr->data[0] + (linesize * mb_y);

        if (s->interlaced && s->bottom_field)
            ptr += linesize >> 1;

        for (i = 0; i < 4; i++)
            top[i] = left[i] = topleft[i] = buffer[0][i];

        for (mb_x = 0; mb_x < s->mb_width; mb_x++) {
            int modified_predictor = predictor;
            int restart;

            ret = ff_mjpeg_handle_restart(s, &restart);
            if (ret < 0)
                return ret;
            if (restart) {
                resync_mb_x = mb_x;
                resync_mb_y = mb_y;
                for (i = 0; i < 4; i++)
                    top[i] = left[i] = topleft[i] = 1 << (s->bits - 1);
            }

            if (get_bits_left(&s->gb) < 1) {
                av_log(s->avctx, AV_LOG_ERROR, "bitstream end in rgb_scan\n");
                return AVERROR_INVALIDDATA;
            }

            if (mb_y == resync_mb_y || mb_y == resync_mb_y + 1 && mb_x < resync_mb_x || !mb_x)
                modified_predictor = 1;

            for (i = 0; i < nb_components; i++) {
                int pred, dc;

                topleft[i] = top[i];
                top[i]     = buffer[mb_x][i];

                PREDICT(pred, topleft[i], top[i], left[i], modified_predictor);

                ret = mjpeg_decode_dc(s, s->dc_index[i], &dc);
                if (ret < 0)
                    return ret;

                left[i] = buffer[mb_x][i] =
                    mask & (pred + (unsigned)(dc * (1 << point_transform)));
            }
        }
        if (s->rct && s->nb_components == 4) {
            s->dsp.rct_to_abgr(ptr, buffer, s->mb_width);
        } else if (s->nb_components == 4) {
            for (i = 0; i < nb_components; i++) {
                int c = s->comp_index[i];
                if (s->bits <= 8) {
                    for (mb_x = 0; mb_x < s->mb_width; mb_x++) {
                        ptr[4 * mb_x + 3 - c] = buffer[mb_x][i];
                    }
                } else if (s->bits == 9) {
                    return AVERROR_PATCHWELCOME;
                } else {
                    for (mb_x = 0; mb_x < s->mb_width; mb_x++) {
                        ((uint16_t*)ptr)[4 * mb_x + c] = buffer[mb_x][i];
                    }
                }
            }
        } else if (s->rct) {
            s->dsp.rct_to_bgr24(ptr, buffer, s->mb_width);
        } else if (s->pegasus_rct) {
            for (mb_x = 0; mb_x < s->mb_width; mb_x++) {
                ptr[3 * mb_x + 1] = buffer[mb_x][0] - ((buffer[mb_x][1] + buffer[mb_x][2]) >> 2);
                ptr[3 * mb_x + 0] = buffer[mb_x][1] + ptr[3 * mb_x + 1];
                ptr[3 * mb_x + 2] = buffer[mb_x][2] + ptr[3 * mb_x + 1];
            }
        } else if (s->bayer) {
            if (s->bits <= 8)
                return AVERROR_PATCHWELCOME;
            if (nb_components == 1) {
                /* Leave decoding to the TIFF/DNG decoder (see comment in ff_mjpeg_decode_sof) */
                for (mb_x = 0; mb_x < s->mb_width; mb_x++)
                    ((uint16_t*)ptr)[mb_x] = buffer[mb_x][0];
            } else if (nb_components == 2) {
                for (mb_x = 0; mb_x < s->mb_width; mb_x++) {
                    ((uint16_t*)ptr)[2 * mb_x + 0] = buffer[mb_x][0];
                    ((uint16_t*)ptr)[2 * mb_x + 1] = buffer[mb_x][1];
                }
            }
        } else {
            for (i = 0; i < nb_components; i++) {
                int c = s->comp_index[i];
                if (s->bits <= 8) {
                    for (mb_x = 0; mb_x < s->mb_width; mb_x++) {
                        ptr[3 * mb_x + 2 - c] = buffer[mb_x][i];
                    }
                } else if (s->bits == 9) {
                    return AVERROR_PATCHWELCOME;
                } else {
                    for (mb_x = 0; mb_x < s->mb_width; mb_x++) {
                        ((uint16_t*)ptr)[3 * mb_x + 2 - c] = buffer[mb_x][i];
                    }
                }
            }
        }
    }
    return 0;
}

#if HAVE_FAST_64BIT && !CACHED_BITSTREAM_READER
static int ljpeg_decode_yuv_scan_fast(MJpegDecodeContext *s,
                                      int32_t dc_luts[4][MJPEG_FAST_SIZE])
{
    const int predictor     = s->Ss;
    const int nb_components = s->nb_components_sos;
    const int bits          = (s->bits + 7) & ~7;
    const int point_transform = s->Al + (bits - s->bits);
    const int mask          = ((1 << s->bits) - 1) << point_transform;
    const int mb_width      = s->mb_width;
    const int mb_height     = s->mb_height;
    int ret;

    ret = ff_mjpeg_unescape_sos(s);
    if (ret < 0)
        return ret;
    s->restart_count = 0;

    const uint8_t *const buf      = s->gb.buffer;
    const int size_in_bits        = s->gb.size_in_bits;
    const unsigned int size_plus8 = s->gb.size_in_bits_plus8;
    unsigned int idx              = s->gb.index;
    uint64_t cache                = 0;
    int avail                     = 0;

    LJPEG_REFILL64(cache, idx, avail, buf, size_plus8);

    /* Specialized 8-bit full-range YUV420/422/444 interior fast path */
    if (bits == 8 && point_transform == 0 && mask == 0xFF && nb_components == 3 &&
        s->h_scount[1] == 1 && s->h_scount[2] == 1 &&
        (s->h_scount[0] == 2 || s->h_scount[0] == 1) &&
        s->v_scount[0] == 2 &&
        (s->v_scount[1] == 1 || s->v_scount[1] == 2) &&
        s->v_scount[2] == s->v_scount[1]) {
        const int h0 = s->h_scount[0];
        const int vc = s->v_scount[1];
        const int c0 = s->comp_index[0], c1 = s->comp_index[1], c2 = s->comp_index[2];
        const int di0 = s->dc_index[0], di1 = s->dc_index[1], di2 = s->dc_index[2];
        const int32_t *lut0 = dc_luts[di0], *lut1 = dc_luts[di1], *lut2 = dc_luts[di2];
        const ptrdiff_t ls0 = s->linesize[c0], ls1 = s->linesize[c1], ls2 = s->linesize[c2];
        const int full_w = s->width / h0;
        const int full_h = s->height / 2;

        for (int mb_y = 0; mb_y < mb_height; mb_y++) {
            const int interior_y = (mb_y > 0 && mb_y < full_h);
            for (int mb_x = 0; mb_x < mb_width; mb_x++) {
                if (interior_y && mb_x == 1 && full_w > 1) {
                    /* Tight interior loop for mb_x = 1 .. full_w - 1 */
                    uint8_t *y0 = s->picture_ptr->data[c0] + ls0 * (2 * mb_y) + h0;
                    uint8_t *y1 = y0 + ls0;
                    uint8_t *u0 = s->picture_ptr->data[c1] + ls1 * (vc * mb_y) + 1;
                    uint8_t *v0 = s->picture_ptr->data[c2] + ls2 * (vc * mb_y) + 1;

                    if (h0 == 2 && vc == 1 && predictor == 1) {
                        for (; mb_x < full_w; mb_x++, y0 += 2, y1 += 2, u0++, v0++) {
                            int dc;
                            if ((int)idx >= size_in_bits) goto bsend;
                            LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut0, di0, dc);
                            y0[0] = (uint8_t)(y0[-1] + dc);
                            LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut0, di0, dc);
                            y0[1] = (uint8_t)(y0[0] + dc);
                            LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut0, di0, dc);
                            y1[0] = (uint8_t)(y1[-1] + dc);
                            LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut0, di0, dc);
                            y1[1] = (uint8_t)(y1[0] + dc);
                            LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut1, di1, dc);
                            u0[0] = (uint8_t)(u0[-1] + dc);
                            LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut2, di2, dc);
                            v0[0] = (uint8_t)(v0[-1] + dc);
                        }
                    } else if (h0 == 2 && vc == 1 && predictor == 2) {
                        for (; mb_x < full_w; mb_x++, y0 += 2, y1 += 2, u0++, v0++) {
                            int dc;
                            if ((int)idx >= size_in_bits) goto bsend;
                            LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut0, di0, dc);
                            y0[0] = (uint8_t)(y0[-ls0] + dc);
                            LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut0, di0, dc);
                            y0[1] = (uint8_t)(y0[1 - ls0] + dc);
                            LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut0, di0, dc);
                            y1[0] = (uint8_t)(y0[0] + dc);
                            LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut0, di0, dc);
                            y1[1] = (uint8_t)(y0[1] + dc);
                            LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut1, di1, dc);
                            u0[0] = (uint8_t)(u0[-ls1] + dc);
                            LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut2, di2, dc);
                            v0[0] = (uint8_t)(v0[-ls2] + dc);
                        }
                    } else if (h0 == 2 && vc == 1 && predictor == 3) {
                        for (; mb_x < full_w; mb_x++, y0 += 2, y1 += 2, u0++, v0++) {
                            int dc;
                            if ((int)idx >= size_in_bits) goto bsend;
                            LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut0, di0, dc);
                            y0[0] = (uint8_t)(y0[-ls0 - 1] + dc);
                            LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut0, di0, dc);
                            y0[1] = (uint8_t)(y0[-ls0] + dc);
                            LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut0, di0, dc);
                            y1[0] = (uint8_t)(y0[-1] + dc);
                            LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut0, di0, dc);
                            y1[1] = (uint8_t)(y0[0] + dc);
                            LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut1, di1, dc);
                            u0[0] = (uint8_t)(u0[-ls1 - 1] + dc);
                            LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut2, di2, dc);
                            v0[0] = (uint8_t)(v0[-ls2 - 1] + dc);
                        }
                    } else {
                        for (; mb_x < full_w; mb_x++, y0 += h0, y1 += h0, u0++, v0++) {
                            int dc, p;
                            if ((int)idx >= size_in_bits) goto bsend;
                            LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut0, di0, dc);
                            p = ljpeg_predict_val(y0[-ls0 - 1], y0[-ls0], y0[-1], predictor);
                            y0[0] = (uint8_t)(p + dc);
                            if (h0 == 2) {
                                LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut0, di0, dc);
                                p = ljpeg_predict_val(y0[-ls0], y0[1 - ls0], y0[0], predictor);
                                y0[1] = (uint8_t)(p + dc);
                            }
                            LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut0, di0, dc);
                            p = ljpeg_predict_val(y0[-1], y0[0], y1[-1], predictor);
                            y1[0] = (uint8_t)(p + dc);
                            if (h0 == 2) {
                                LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut0, di0, dc);
                                p = ljpeg_predict_val(y0[0], y0[1], y1[0], predictor);
                                y1[1] = (uint8_t)(p + dc);
                            }
                            LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut1, di1, dc);
                            p = ljpeg_predict_val(u0[-ls1 - 1], u0[-ls1], u0[-1], predictor);
                            u0[0] = (uint8_t)(p + dc);
                            if (vc == 2) {
                                uint8_t *u1 = u0 + ls1;
                                LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut1, di1, dc);
                                p = ljpeg_predict_val(u0[-1], u0[0], u1[-1], predictor);
                                u1[0] = (uint8_t)(p + dc);
                            }
                            LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut2, di2, dc);
                            p = ljpeg_predict_val(v0[-ls2 - 1], v0[-ls2], v0[-1], predictor);
                            v0[0] = (uint8_t)(p + dc);
                            if (vc == 2) {
                                uint8_t *v1 = v0 + ls2;
                                LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut2, di2, dc);
                                p = ljpeg_predict_val(v0[-1], v0[0], v1[-1], predictor);
                                v1[0] = (uint8_t)(p + dc);
                            }
                        }
                    }
                    if (mb_x >= mb_width)
                        break;
                }

                /* Border MCU (mb_y == 0, mb_x == 0, or partial right/bottom edge) */
                if ((int)idx >= size_in_bits) goto bsend;
                for (int i = 0; i < 3; i++) {
                    int n = s->nb_blocks[i], c = s->comp_index[i];
                    int h = s->h_scount[i], v = s->v_scount[i];
                    int di = s->dc_index[i];
                    const int32_t *lut = dc_luts[di];
                    int linesize = s->linesize[c];
                    int x = 0, y = 0;
                    for (int j = 0; j < n; j++) {
                        int dc, pred;
                        LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut, di, dc);
                        if (h * mb_x + x < s->width && v * mb_y + y < s->height) {
                            uint8_t *ptr = s->picture_ptr->data[c] +
                                           (ptrdiff_t)linesize * (v * mb_y + y) + (h * mb_x + x);
                            if (y == 0 && mb_y == 0) {
                                pred = (x == 0 && !mb_x) ? 128 : ptr[-1];
                            } else if (x == 0 && !mb_x) {
                                pred = ptr[-linesize];
                            } else {
                                PREDICT(pred, ptr[-linesize - 1], ptr[-linesize], ptr[-1], predictor);
                            }
                            *ptr = (uint8_t)(pred + dc);
                        }
                        if (++x == h) { x = 0; y++; }
                    }
                }
            }
        }
        s->gb.index = FFMIN(idx, size_plus8);
        return 0;
    }

    /* Fast path for 1-component (12/14/16-bit grayscale / CinemaDNG 1-comp Bayer) */
    if (nb_components == 1 && s->h_scount[0] == 1 && s->v_scount[0] == 1 && bits == 16) {
        const int c = s->comp_index[0];
        const int di = s->dc_index[0];
        const int32_t *lut = dc_luts[di];
        const ptrdiff_t ls = s->linesize[c] / 2;
        const int w = FFMIN(mb_width, s->width);
        const int h = FFMIN(mb_height, s->height);
        const uint16_t mask16 = (uint16_t)mask;
        int16_t *diff_buf = NULL;

        if (predictor == 2 && point_transform == 0) {
            av_fast_malloc(&s->ljpeg_diff_buf, &s->ljpeg_diff_buf_size,
                           (unsigned)mb_width * sizeof(*s->ljpeg_diff_buf));
            if (!s->ljpeg_diff_buf)
                return AVERROR(ENOMEM);
            diff_buf = s->ljpeg_diff_buf;
        }

        for (int mb_y = 0; mb_y < h; mb_y++) {
            uint16_t *row = (uint16_t *)s->picture_ptr->data[c] + ls * mb_y;
            const uint16_t *prev = mb_y ? row - ls : NULL;
            if (mb_y == 0 || predictor == 1) {
                int l = mb_y ? (prev[0] & mask) : ((1 << (bits - 1)) & mask);
                for (int mb_x = 0; mb_x < w; mb_x++) {
                    int dc;
                    if ((int)idx >= size_in_bits) goto bsend;
                    LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut, di, dc);
                    l = (l & mask) + ((unsigned)dc << point_transform);
                    row[mb_x] = (uint16_t)l;
                }
            } else if (predictor == 2 && point_transform == 0) {
                for (int mb_x = 0; mb_x < w; mb_x++) {
                    int dc;
                    if ((int)idx >= size_in_bits) goto bsend;
                    LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut, di, dc);
                    diff_buf[mb_x] = (int16_t)dc;
                }
                s->dsp.add_pred2_u16(row, prev, diff_buf, w, mask16);
            } else {
                int dc, l;
                if ((int)idx >= size_in_bits) goto bsend;
                LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut, di, dc);
                l = (prev[0] & mask) + ((unsigned)dc << point_transform);
                row[0] = (uint16_t)l;
                for (int mb_x = 1; mb_x < w; mb_x++) {
                    int pred;
                    if ((int)idx >= size_in_bits) goto bsend;
                    LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut, di, dc);
                    pred = ljpeg_predict_val(prev[mb_x - 1], prev[mb_x], row[mb_x - 1], predictor) & mask;
                    row[mb_x] = (uint16_t)(pred + ((unsigned)dc << point_transform));
                }
            }
            for (int mb_x = w; mb_x < mb_width; mb_x++) {
                int dc;
                if ((int)idx >= size_in_bits) goto bsend;
                LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut, di, dc);
            }
        }
        for (int mb_y = h; mb_y < mb_height; mb_y++) {
            for (int mb_x = 0; mb_x < mb_width; mb_x++) {
                int dc;
                if ((int)idx >= size_in_bits) goto bsend;
                LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut, di, dc);
            }
        }
        s->gb.index = FFMIN(idx, size_plus8);
        return 0;
    }

    /* General YUV lossless with fast 64-bit LUT bitreader */
    for (int mb_y = 0; mb_y < mb_height; mb_y++) {
        for (int mb_x = 0; mb_x < mb_width; mb_x++) {
            if ((int)idx >= size_in_bits) goto bsend;
            for (int i = 0; i < nb_components; i++) {
                int n = s->nb_blocks[i], c = s->comp_index[i];
                int h = s->h_scount[i], v = s->v_scount[i];
                int di = s->dc_index[i];
                const int32_t *lut = dc_luts[di];
                int linesize = s->linesize[c];
                int x = 0, y = 0;
                if (bits > 8) linesize /= 2;
                for (int j = 0; j < n; j++) {
                    int pred, dc;
                    LJPEG_DECODE_DC_FAST(s, cache, idx, avail, buf, size_plus8, lut, di, dc);
                    if (h * mb_x + x < s->width && v * mb_y + y < s->height) {
                        if (bits <= 8) {
                            uint8_t *ptr = s->picture_ptr->data[c] +
                                           (ptrdiff_t)linesize * (v * mb_y + y) + (h * mb_x + x);
                            if (y == 0 && mb_y == 0)
                                pred = (x == 0 && !mb_x) ? (1 << (bits - 1)) : ptr[-1];
                            else if (x == 0 && !mb_x)
                                pred = ptr[-linesize];
                            else
                                PREDICT(pred, ptr[-linesize - 1], ptr[-linesize], ptr[-1], predictor);
                            pred &= mask;
                            *ptr = (uint8_t)(pred + ((unsigned)dc << point_transform));
                        } else {
                            uint16_t *ptr16 = (uint16_t *)s->picture_ptr->data[c] +
                                              (ptrdiff_t)linesize * (v * mb_y + y) + (h * mb_x + x);
                            if (y == 0 && mb_y == 0)
                                pred = (x == 0 && !mb_x) ? (1 << (bits - 1)) : ptr16[-1];
                            else if (x == 0 && !mb_x)
                                pred = ptr16[-linesize];
                            else
                                PREDICT(pred, ptr16[-linesize - 1], ptr16[-linesize], ptr16[-1], predictor);
                            pred &= mask;
                            *ptr16 = (uint16_t)(pred + ((unsigned)dc << point_transform));
                        }
                    }
                    if (++x == h) { x = 0; y++; }
                }
            }
        }
    }
    s->gb.index = FFMIN(idx, size_plus8);
    return 0;

bsend:
    s->gb.index = FFMIN(idx, size_plus8);
    av_log(s->avctx, AV_LOG_ERROR, "bitstream end in yuv_scan\n");
    return AVERROR_INVALIDDATA;
}
#endif

static int ljpeg_decode_yuv_scan(MJpegDecodeContext *s)
{
    int predictor = s->Ss;
    int point_transform = s->Al;
    int nb_components = s->nb_components_sos;
    int i, mb_x, mb_y, mask;
    int bits = (s->bits + 7) & ~7;
    int resync_mb_y = 0;
    int resync_mb_x = 0;
    int ret;

    point_transform += bits - s->bits;
    mask = ((1 << s->bits) - 1) << point_transform;

    av_assert0(nb_components >= 1 && nb_components <= 4);

#if HAVE_FAST_64BIT && !CACHED_BITSTREAM_READER
    if (s->restart_interval == 0 && !s->interlaced &&
        (int64_t)s->mb_width * s->mb_height >= 16) {
        int32_t dc_luts[4][MJPEG_FAST_SIZE];
        int dc_built[4] = { 0 };
        int use_fast = 1;
        for (i = 0; i < nb_components; i++) {
            int di = s->dc_index[i];
            if (!dc_built[di]) {
                if (!build_mjpeg_fast_dc_lut(dc_luts[di],
                                             s->raw_huffman_lengths[0][di],
                                             s->raw_huffman_values[0][di])) {
                    use_fast = 0;
                    break;
                }
                dc_built[di] = 1;
            }
        }
        if (use_fast)
            return ljpeg_decode_yuv_scan_fast(s, dc_luts);
    }
#endif

    s->restart_count = -1;

    for (mb_y = 0; mb_y < s->mb_height; mb_y++) {
        for (mb_x = 0; mb_x < s->mb_width; mb_x++) {
            int restart;
            ret = ff_mjpeg_handle_restart(s, &restart);
            if (ret < 0)
                return ret;
            if (restart) {
                resync_mb_x = mb_x;
                resync_mb_y = mb_y;
            }

            if (get_bits_left(&s->gb) < 1) {
                av_log(s->avctx, AV_LOG_ERROR, "bitstream end in yuv_scan\n");
                return AVERROR_INVALIDDATA;
            }

            if (!mb_x || mb_y == resync_mb_y || mb_y == resync_mb_y + 1 && mb_x < resync_mb_x || s->interlaced) {
                int toprow  = mb_y == resync_mb_y || mb_y == resync_mb_y + 1 && mb_x < resync_mb_x;
                int leftcol = !mb_x || mb_y == resync_mb_y && mb_x == resync_mb_x;
                for (i = 0; i < nb_components; i++) {
                    uint8_t *ptr;
                    uint16_t *ptr16;
                    int n, h, v, x, y, c, j, linesize;
                    n = s->nb_blocks[i];
                    c = s->comp_index[i];
                    h = s->h_scount[i];
                    v = s->v_scount[i];
                    x = 0;
                    y = 0;
                    linesize = s->linesize[c];

                    if (bits > 8) linesize /= 2;

                    for (j = 0; j < n; j++) {
                        int pred, dc;

                        ret = mjpeg_decode_dc(s, s->dc_index[i], &dc);
                        if (ret < 0)
                            return ret;

                        if (   h * mb_x + x >= s->width
                            || v * mb_y + y >= s->height) {
                            // Nothing to do
                        } else if (bits <= 8) {
                            ptr = s->picture_ptr->data[c] + (linesize * (v * mb_y + y)) + (h * mb_x + x); // FIXME optimize this crap
                            if (y == 0 && toprow) {
                                if (x == 0 && leftcol) {
                                    pred = 1 << (bits - 1);
                                } else {
                                    pred = ptr[-1];
                                }
                            } else {
                                if (x == 0 && leftcol) {
                                    pred = ptr[-linesize];
                                } else {
                                    PREDICT(pred, ptr[-linesize - 1], ptr[-linesize], ptr[-1], predictor);
                                }
                            }

                            if (s->interlaced && s->bottom_field)
                                ptr += linesize >> 1;
                            pred &= mask;
                            *ptr = pred + ((unsigned)dc << point_transform);
                        } else {
                            ptr16 = (uint16_t*)(s->picture_ptr->data[c] + 2 * (linesize * (v * mb_y + y)) + 2 * (h * mb_x + x)); // FIXME optimize this crap
                            if (y == 0 && toprow) {
                                if (x == 0 && leftcol) {
                                    pred = 1 << (bits - 1);
                                } else {
                                    pred = ptr16[-1];
                                }
                            } else {
                                if (x == 0 && leftcol) {
                                    pred = ptr16[-linesize];
                                } else {
                                    PREDICT(pred, ptr16[-linesize - 1], ptr16[-linesize], ptr16[-1], predictor);
                                }
                            }

                            if (s->interlaced && s->bottom_field)
                                ptr16 += linesize >> 1;
                            pred &= mask;
                            *ptr16 = pred + ((unsigned)dc << point_transform);
                        }
                        if (++x == h) {
                            x = 0;
                            y++;
                        }
                    }
                }
            } else {
                for (i = 0; i < nb_components; i++) {
                    uint8_t *ptr;
                    uint16_t *ptr16;
                    int n, h, v, x, y, c, j, linesize, dc;
                    n        = s->nb_blocks[i];
                    c        = s->comp_index[i];
                    h        = s->h_scount[i];
                    v        = s->v_scount[i];
                    x        = 0;
                    y        = 0;
                    linesize = s->linesize[c];

                    if (bits > 8) linesize /= 2;

                    for (j = 0; j < n; j++) {
                        int pred;

                        ret = mjpeg_decode_dc(s, s->dc_index[i], &dc);
                        if (ret < 0)
                            return ret;

                        if (   h * mb_x + x >= s->width
                            || v * mb_y + y >= s->height) {
                            // Nothing to do
                        } else if (bits <= 8) {
                            ptr = s->picture_ptr->data[c] +
                              (linesize * (v * mb_y + y)) +
                              (h * mb_x + x); // FIXME optimize this crap
                            PREDICT(pred, ptr[-linesize - 1], ptr[-linesize], ptr[-1], predictor);

                            pred &= mask;
                            *ptr = pred + ((unsigned)dc << point_transform);
                        } else {
                            ptr16 = (uint16_t*)(s->picture_ptr->data[c] + 2 * (linesize * (v * mb_y + y)) + 2 * (h * mb_x + x)); // FIXME optimize this crap
                            PREDICT(pred, ptr16[-linesize - 1], ptr16[-linesize], ptr16[-1], predictor);

                            pred &= mask;
                            *ptr16 = pred + ((unsigned)dc << point_transform);
                        }

                        if (++x == h) {
                            x = 0;
                            y++;
                        }
                    }
                }
            }
        }
    }
    return 0;
}

static av_always_inline void mjpeg_copy_block(MJpegDecodeContext *s,
                                              uint8_t *dst, const uint8_t *src,
                                              int linesize, int lowres)
{
    switch (lowres) {
    case 0: s->copy_block(dst, src, linesize, 8);
        break;
    case 1: copy_block4(dst, src, linesize, linesize, 4);
        break;
    case 2: copy_block2(dst, src, linesize, linesize, 2);
        break;
    case 3: *dst = *src;
        break;
    }
}

static void shift_output(MJpegDecodeContext *s, uint8_t *ptr, int linesize)
{
    int block_x, block_y;
    int size = 8 >> s->avctx->lowres;
    if (s->bits > 8) {
        for (block_y = 0; block_y < size; block_y++)
            for (block_x = 0; block_x < size; block_x++)
                *(uint16_t*)(ptr + 2 * block_x + block_y * linesize) <<= 16 - s->bits;
    } else {
        for (block_y = 0; block_y < size; block_y++)
            for (block_x = 0; block_x < size; block_x++)
                *(ptr + block_x + block_y * linesize) <<= 8 - s->bits;
    }
}

typedef struct MjpegSliceSpan {
    const uint8_t *start;
    const uint8_t *end;
} MjpegSliceSpan;

typedef struct MjpegSliceArgs {
    MJpegDecodeContext *s;
    const MjpegSliceSpan *slices;
    int nb_slices;
    int nb_jobs;
    uint8_t *data[MAX_COMPONENTS];
    int linesize[MAX_COMPONENTS];
    int chroma_width;
    int chroma_height;
    int bytes_per_pixel;
    int nb_components;
    int total_mbs;
    int use_fast_huff;
    int can_fast_dc;
    const int32_t (*dc_luts)[MJPEG_FAST_SIZE];
    const int32_t (*ac_luts)[MJPEG_FAST_SIZE];
} MjpegSliceArgs;

static size_t mjpeg_unescape_slice(uint8_t *dst, const uint8_t *src, const uint8_t *end)
{
    uint8_t *d = dst;
    const uint8_t *ptr = src;

    while ((ptr = memchr(ptr, 0xff, end - ptr))) {
        ptrdiff_t len = ptr - src;
        if (len > 0) {
            memcpy(d, src, len);
            d += len;
        }
        ptr++;
        if (ptr < end) {
            uint8_t x = *ptr++;
            while (x == 0xff && ptr < end)
                x = *ptr++;
            src = ptr;
            if (x == 0)
                *d++ = 0xff;
        } else {
            *d++ = 0xff;
            src = end;
            break;
        }
    }
    if (end > src) {
        ptrdiff_t len = end - src;
        memcpy(d, src, len);
        d += len;
    }
    memset(d, 0, AV_INPUT_BUFFER_PADDING_SIZE);
    return (size_t)(d - dst);
}

static int mjpeg_decode_slice_worker(AVCodecContext *avctx, void *arg,
                                     int jobnr, int threadnr)
{
    const MjpegSliceArgs *sa = arg;
    MJpegDecodeContext *s = sa->s;
    const int nb_components = sa->nb_components;
    const int mb_width      = s->mb_width;
    const int lowres        = s->avctx->lowres;
    const int bytes_per_pixel = sa->bytes_per_pixel;
    const int chroma_width  = sa->chroma_width;
    const int chroma_height = sa->chroma_height;
    const int use_fast_huff = sa->use_fast_huff;
    const int can_fast_dc   = sa->can_fast_dc;
    const int s0 = (int)(((int64_t)jobnr * sa->nb_slices) / sa->nb_jobs);
    const int s1 = (int)(((int64_t)(jobnr + 1) * sa->nb_slices) / sa->nb_jobs);
    uint8_t *buf = s->slice_bufs[threadnr];
    LOCAL_ALIGNED_32(int16_t, block, [64]);

    for (int sl = s0; sl < s1; sl++) {
        const int start_mb = sl * s->restart_interval;
        const int end_mb   = FFMIN(start_mb + s->restart_interval, sa->total_mbs);
        int mb_y = start_mb / mb_width;
        int mb_x = start_mb % mb_width;
        int last_dc[MAX_COMPONENTS];
        GetBitContext gb;
        size_t unescaped_size;
        int ret;

        for (int i = 0; i < nb_components; i++)
            last_dc[i] = (4 << s->bits);

        unescaped_size = mjpeg_unescape_slice(buf, sa->slices[sl].start, sa->slices[sl].end);
        ret = init_get_bits8(&gb, buf, unescaped_size);
        if (ret < 0)
            return ret;

        for (int mb_idx = start_mb; mb_idx < end_mb; mb_idx++) {
            if (get_bits_left(&gb) < 0) {
                av_log(s->avctx, AV_LOG_ERROR, "overread %d\n",
                       -get_bits_left(&gb));
                return AVERROR_INVALIDDATA;
            }
            for (int i = 0; i < nb_components; i++) {
                const int n = s->nb_blocks[i];
                const int c = s->comp_index[i];
                const int h = s->h_scount[i];
                const int v = s->v_scount[i];
                const int ls = sa->linesize[c];
                const int lim_w = (c == 1 || c == 2) ? chroma_width  : s->width;
                const int lim_h = (c == 1 || c == 2) ? chroma_height : s->height;
                int x = 0, y = 0;

                for (int j = 0; j < n; j++) {
                    uint8_t *ptr = NULL;
                    if (8 * (h * mb_x + x) < lim_w && 8 * (v * mb_y + y) < lim_h) {
                        ptrdiff_t block_offset = (((ptrdiff_t)ls * (v * mb_y + y) * 8 +
                                                   (h * mb_x + x) * 8 * bytes_per_pixel) >> lowres);
                        ptr = sa->data[c] + block_offset;
                    }
                    if (use_fast_huff) {
                        int16_t dc_val;
                        int blk_ret = decode_block_fast_local(s, &gb, last_dc, block, i,
                                                              s->dc_index[i], s->ac_index[i],
                                                              s->quant_matrixes[s->quant_sindex[i]],
                                                              sa->dc_luts[s->dc_index[i]],
                                                              sa->ac_luts[s->ac_index[i]],
                                                              &dc_val);
                        if (blk_ret < 0) {
                            av_log(s->avctx, AV_LOG_ERROR,
                                   "error y=%d x=%d\n", mb_y, mb_x);
                            return AVERROR_INVALIDDATA;
                        }
                        if (ptr && ls) {
                            if (blk_ret > 0) {
                                if (can_fast_dc && dc_val >= -4092 && dc_val <= 4091) {
                                    int dv = ((int)((int16_t)(dc_val << 3) + 32) * 16383) >> 20;
                                    uint64_t dc8 = (uint64_t)av_clip_uint8(dv) * 0x0101010101010101ULL;
                                    ptrdiff_t lsd = ls;
                                    AV_WN64(ptr,           dc8);
                                    AV_WN64(ptr + lsd,     dc8);
                                    AV_WN64(ptr + 2 * lsd, dc8);
                                    AV_WN64(ptr + 3 * lsd, dc8);
                                    ptr += 4 * lsd;
                                    AV_WN64(ptr,           dc8);
                                    AV_WN64(ptr + lsd,     dc8);
                                    AV_WN64(ptr + 2 * lsd, dc8);
                                    AV_WN64(ptr + 3 * lsd, dc8);
                                } else {
                                    s->bdsp.clear_block(block);
                                    block[0] = dc_val;
                                    s->idsp.idct_put(ptr, ls, block);
                                    if (s->bits & 7)
                                        shift_output(s, ptr, ls);
                                }
                            } else {
                                s->idsp.idct_put(ptr, ls, block);
                                if (s->bits & 7)
                                    shift_output(s, ptr, ls);
                            }
                        }
                    } else {
                        s->bdsp.clear_block(block);
                        if (decode_block_local(s, &gb, last_dc, block, i,
                                               s->dc_index[i], s->ac_index[i],
                                               s->quant_matrixes[s->quant_sindex[i]]) < 0) {
                            av_log(s->avctx, AV_LOG_ERROR,
                                   "error y=%d x=%d\n", mb_y, mb_x);
                            return AVERROR_INVALIDDATA;
                        }
                        if (ptr && ls) {
                            s->idsp.idct_put(ptr, ls, block);
                            if (s->bits & 7)
                                shift_output(s, ptr, ls);
                        }
                    }
                    if (++x == h) {
                        x = 0;
                        y++;
                    }
                }
            }
            if (++mb_x == mb_width) {
                mb_x = 0;
                mb_y++;
            }
        }
    }
    return 0;
}

static int mjpeg_decode_scan(MJpegDecodeContext *s)
{
    int nb_components = s->nb_components_sos;
    int Ah = s->Ah;
    int Al = s->Al;
    const uint8_t *mb_bitmask = NULL;
    const AVFrame *reference = NULL;
    int i, mb_x, mb_y, chroma_h_shift, chroma_v_shift, chroma_width, chroma_height;
    uint8_t *data[MAX_COMPONENTS] = { NULL };
    const uint8_t *reference_data[MAX_COMPONENTS] = { NULL };
    int linesize[MAX_COMPONENTS] = { 0 };
    GetBitContext mb_bitmask_gb = {0}; // initialize to silence gcc warning
    int bytes_per_pixel = 1 + (s->bits > 8);
    int field_pos = -1;
    int ret;
    int32_t dc_luts[4][MJPEG_FAST_SIZE];
    int32_t ac_luts[4][MJPEG_FAST_SIZE];
    int use_fast_huff = 0;
    const int can_fast_dc = (s->bits == 8 && s->avctx->bits_per_raw_sample <= 8 &&
                             s->avctx->lowres == 0 &&
                             (s->avctx->idct_algo == FF_IDCT_AUTO ||
                              s->avctx->idct_algo == FF_IDCT_SIMPLEAUTO ||
                              s->avctx->idct_algo == FF_IDCT_SIMPLEMMX ||
                              s->avctx->idct_algo == FF_IDCT_SIMPLE));

    if (!s->progressive && (int64_t)s->mb_width * s->mb_height >= 16) {
        int dc_built[4] = { 0 };
        int ac_built[4] = { 0 };
        use_fast_huff = 1;
        for (i = 0; i < nb_components; i++) {
            int di = s->dc_index[i];
            int ai = s->ac_index[i];
            if (!dc_built[di]) {
                if (!build_mjpeg_fast_dc_lut(dc_luts[di],
                                             s->raw_huffman_lengths[0][di],
                                             s->raw_huffman_values[0][di])) {
                    use_fast_huff = 0;
                    break;
                }
                dc_built[di] = 1;
            }
            if (!ac_built[ai]) {
                if (!build_mjpeg_fast_ac_lut(ac_luts[ai],
                                             s->raw_huffman_lengths[1][ai],
                                             s->raw_huffman_values[1][ai])) {
                    use_fast_huff = 0;
                    break;
                }
                ac_built[ai] = 1;
            }
        }
    }

    if (s->avctx->codec_id == AV_CODEC_ID_MXPEG) {
        mb_bitmask = s->mb_bitmask;
        reference = s->reference;
    }

    if (mb_bitmask) {
        if (s->mb_bitmask_size != (s->mb_width * s->mb_height + 7) >> 3) {
            av_log(s->avctx, AV_LOG_ERROR, "mb_bitmask_size mismatches\n");
            return AVERROR_INVALIDDATA;
        }
        init_get_bits(&mb_bitmask_gb, mb_bitmask, s->mb_width * s->mb_height);
    }

    av_pix_fmt_get_chroma_sub_sample(s->avctx->pix_fmt, &chroma_h_shift,
                                     &chroma_v_shift);
    chroma_width  = AV_CEIL_RSHIFT(s->width,  chroma_h_shift);
    chroma_height = AV_CEIL_RSHIFT(s->height, chroma_v_shift);

    for (i = 0; i < nb_components; i++) {
        int c   = s->comp_index[i];
        data[c] = s->picture_ptr->data[c];
        reference_data[c] = reference ? reference->data[c] : NULL;
        linesize[c] = s->linesize[c];
        s->coefs_finished[c] |= 1;
    }

    /* Parallel DRI slice decode when stream carries valid restart intervals */
    if (!s->progressive && !s->lossless && !s->ls && !s->interlaced &&
        s->restart_interval > 0 && s->avctx->codec_id == AV_CODEC_ID_MJPEG &&
        (s->avctx->active_thread_type & FF_THREAD_SLICE) &&
        s->avctx->thread_count > 1 &&
        (int64_t)s->mb_width * s->mb_height <= INT_MAX) {
        const int total_mbs = s->mb_width * s->mb_height;
        const int nb_slices = (total_mbs + s->restart_interval - 1) / s->restart_interval;
        if (nb_slices >= 2) {
            MjpegSliceSpan stack_spans[256];
            MjpegSliceSpan *spans = stack_spans;
            const uint8_t *buf_ptr = s->gB.buffer;
            const uint8_t *buf_end = buf_ptr + bytestream2_get_bytes_left(&s->gB);
            const uint8_t *ptr = buf_ptr;
            const uint8_t *cur_start = buf_ptr;
            const uint8_t *scan_end = buf_end;
            size_t max_slice_len = 0;
            int found = 0;
            int ok = 1;

            if (nb_slices > (int)FF_ARRAY_ELEMS(stack_spans)) {
                spans = av_malloc_array(nb_slices, sizeof(*spans));
                if (!spans)
                    return AVERROR(ENOMEM);
            }

            while ((ptr = memchr(ptr, 0xff, buf_end - ptr))) {
                const uint8_t *ff_pos = ptr;
                ptr++;
                if (ptr < buf_end) {
                    uint8_t x = *ptr++;
                    while (x == 0xff && ptr < buf_end)
                        x = *ptr++;
                    if (x == 0) {
                        continue;
                    } else if (x >= RST0 && x <= RST7) {
                        if (found >= nb_slices) {
                            ok = 0;
                            break;
                        }
                        spans[found].start = cur_start;
                        spans[found].end   = ff_pos;
                        if ((size_t)(ff_pos - cur_start) > max_slice_len)
                            max_slice_len = (size_t)(ff_pos - cur_start);
                        found++;
                        cur_start = ptr;
                    } else {
                        ptr -= 2;
                        scan_end = ptr;
                        if (found < nb_slices) {
                            spans[found].start = cur_start;
                            spans[found].end   = ff_pos;
                            if ((size_t)(ff_pos - cur_start) > max_slice_len)
                                max_slice_len = (size_t)(ff_pos - cur_start);
                            found++;
                        } else {
                            ok = 0;
                        }
                        goto prescan_done;
                    }
                }
            }
            scan_end = buf_end;
            if (found < nb_slices) {
                spans[found].start = cur_start;
                spans[found].end   = buf_end;
                if ((size_t)(buf_end - cur_start) > max_slice_len)
                    max_slice_len = (size_t)(buf_end - cur_start);
                found++;
            } else {
                ok = 0;
            }

prescan_done:
            if (ok && found == nb_slices) {
                const int nthreads = s->avctx->thread_count;
                const int nb_jobs  = FFMIN(nb_slices, FFMIN(nthreads * 4, 256));
                int rets[256];
                MjpegSliceArgs sa;

                if (nthreads > s->nb_slice_bufs) {
                    uint8_t **nbufs = av_realloc_array(s->slice_bufs, nthreads, sizeof(*nbufs));
                    if (!nbufs) {
                        if (spans != stack_spans)
                            av_free(spans);
                        return AVERROR(ENOMEM);
                    }
                    s->slice_bufs = nbufs;
                    unsigned int *nsizes = av_realloc_array(s->slice_buf_sizes, nthreads, sizeof(*nsizes));
                    if (!nsizes) {
                        if (spans != stack_spans)
                            av_free(spans);
                        return AVERROR(ENOMEM);
                    }
                    s->slice_buf_sizes = nsizes;
                    for (int t = s->nb_slice_bufs; t < nthreads; t++) {
                        s->slice_bufs[t]      = NULL;
                        s->slice_buf_sizes[t] = 0;
                    }
                    s->nb_slice_bufs = nthreads;
                }
                for (int t = 0; t < nthreads; t++) {
                    av_fast_padded_malloc(&s->slice_bufs[t], &s->slice_buf_sizes[t],
                                          FFMAX(max_slice_len, (size_t)1));
                    if (!s->slice_bufs[t]) {
                        if (spans != stack_spans)
                            av_free(spans);
                        return AVERROR(ENOMEM);
                    }
                }

                sa.s               = s;
                sa.slices          = spans;
                sa.nb_slices       = nb_slices;
                sa.nb_jobs         = nb_jobs;
                for (int c = 0; c < MAX_COMPONENTS; c++) {
                    sa.data[c]     = data[c];
                    sa.linesize[c] = linesize[c];
                }
                sa.chroma_width    = chroma_width;
                sa.chroma_height   = chroma_height;
                sa.bytes_per_pixel = bytes_per_pixel;
                sa.nb_components   = nb_components;
                sa.total_mbs       = total_mbs;
                sa.use_fast_huff   = use_fast_huff;
                sa.can_fast_dc     = can_fast_dc;
                sa.dc_luts         = dc_luts;
                sa.ac_luts         = ac_luts;

                s->avctx->execute2(s->avctx, mjpeg_decode_slice_worker, &sa, rets, nb_jobs);
                if (spans != stack_spans)
                    av_free(spans);

                bytestream2_skipu(&s->gB, scan_end - buf_ptr);
                s->restart_count = 0;
                for (int j = 0; j < nb_jobs; j++) {
                    if (rets[j] < 0)
                        return rets[j];
                }
                return 0;
            }
            if (spans != stack_spans)
                av_free(spans);
        }
    }

next_field:
    s->restart_count = -1;

    for (mb_y = 0; mb_y < s->mb_height; mb_y++) {
        for (mb_x = 0; mb_x < s->mb_width; mb_x++) {
            const int copy_mb = mb_bitmask && !get_bits1(&mb_bitmask_gb);
            int restart;

            ret = ff_mjpeg_handle_restart(s, &restart);
            if (ret < 0)
                return ret;
            if (restart) {
                for (i = 0; i < nb_components; i++)
                    s->last_dc[i] = (4 << s->bits);
            }

            if (get_bits_left(&s->gb) < 0) {
                av_log(s->avctx, AV_LOG_ERROR, "overread %d\n",
                       -get_bits_left(&s->gb));
                return AVERROR_INVALIDDATA;
            }
            for (i = 0; i < nb_components; i++) {
                uint8_t *ptr;
                int n, h, v, x, y, c, j;
                int block_offset;
                n = s->nb_blocks[i];
                c = s->comp_index[i];
                h = s->h_scount[i];
                v = s->v_scount[i];
                x = 0;
                y = 0;
                for (j = 0; j < n; j++) {
                    block_offset = (((linesize[c] * (v * mb_y + y) * 8) +
                                     (h * mb_x + x) * 8 * bytes_per_pixel) >> s->avctx->lowres);

                    if (s->interlaced && s->bottom_field)
                        block_offset += linesize[c] >> 1;
                    if (   8 * (h * mb_x + x) < ((c == 1) || (c == 2) ? chroma_width  : s->width)
                        && 8 * (v * mb_y + y) < ((c == 1) || (c == 2) ? chroma_height : s->height)) {
                        ptr = data[c] + block_offset;
                    } else
                        ptr = NULL;
                    if (!s->progressive) {
                        if (copy_mb) {
                            if (ptr)
                                mjpeg_copy_block(s, ptr, reference_data[c] + block_offset,
                                                 linesize[c], s->avctx->lowres);

                        } else if (use_fast_huff) {
                            int16_t dc_val;
                            int blk_ret = decode_block_fast(s, s->block, i,
                                                            s->dc_index[i], s->ac_index[i],
                                                            s->quant_matrixes[s->quant_sindex[i]],
                                                            dc_luts[s->dc_index[i]],
                                                            ac_luts[s->ac_index[i]],
                                                            &dc_val);
                            if (blk_ret < 0) {
                                av_log(s->avctx, AV_LOG_ERROR,
                                       "error y=%d x=%d\n", mb_y, mb_x);
                                return AVERROR_INVALIDDATA;
                            }
                            if (ptr && linesize[c]) {
                                if (blk_ret > 0) {
                                    if (can_fast_dc && dc_val >= -4092 && dc_val <= 4091) {
                                        int v = ((int)((int16_t)(dc_val << 3) + 32) * 16383) >> 20;
                                        uint64_t dc8 = (uint64_t)av_clip_uint8(v) * 0x0101010101010101ULL;
                                        ptrdiff_t ls = linesize[c];
                                        AV_WN64(ptr,          dc8);
                                        AV_WN64(ptr + ls,     dc8);
                                        AV_WN64(ptr + 2 * ls, dc8);
                                        AV_WN64(ptr + 3 * ls, dc8);
                                        ptr += 4 * ls;
                                        AV_WN64(ptr,          dc8);
                                        AV_WN64(ptr + ls,     dc8);
                                        AV_WN64(ptr + 2 * ls, dc8);
                                        AV_WN64(ptr + 3 * ls, dc8);
                                    } else {
                                        s->bdsp.clear_block(s->block);
                                        s->block[0] = dc_val;
                                        s->idsp.idct_put(ptr, linesize[c], s->block);
                                        if (s->bits & 7)
                                            shift_output(s, ptr, linesize[c]);
                                    }
                                } else {
                                    s->idsp.idct_put(ptr, linesize[c], s->block);
                                    if (s->bits & 7)
                                        shift_output(s, ptr, linesize[c]);
                                }
                            }
                        } else {
                            s->bdsp.clear_block(s->block);
                            if (decode_block(s, s->block, i,
                                             s->dc_index[i], s->ac_index[i],
                                             s->quant_matrixes[s->quant_sindex[i]]) < 0) {
                                av_log(s->avctx, AV_LOG_ERROR,
                                       "error y=%d x=%d\n", mb_y, mb_x);
                                return AVERROR_INVALIDDATA;
                            }
                            if (ptr && linesize[c]) {
                                s->idsp.idct_put(ptr, linesize[c], s->block);
                                if (s->bits & 7)
                                    shift_output(s, ptr, linesize[c]);
                            }
                        }
                    } else {
                        int block_idx  = s->block_stride[c] * (v * mb_y + y) +
                                         (h * mb_x + x);
                        int16_t *block = s->blocks[c][block_idx];
                        if (Ah)
                            block[0] += get_bits1(&s->gb) *
                                        s->quant_matrixes[s->quant_sindex[i]][0] << Al;
                        else if (decode_dc_progressive(s, block, i, s->dc_index[i],
                                                       s->quant_matrixes[s->quant_sindex[i]],
                                                       Al) < 0) {
                            av_log(s->avctx, AV_LOG_ERROR,
                                   "error y=%d x=%d\n", mb_y, mb_x);
                            return AVERROR_INVALIDDATA;
                        }
                    }
                    ff_dlog(s->avctx, "mb: %d %d processed\n", mb_y, mb_x);
                    ff_dlog(s->avctx, "%d %d %d %d %d %d %d %d \n",
                            mb_x, mb_y, x, y, c, s->bottom_field,
                            (v * mb_y + y) * 8, (h * mb_x + x) * 8);
                    if (++x == h) {
                        x = 0;
                        y++;
                    }
                }
            }
        }
    }

    if (s->interlaced &&
        bytestream2_get_bytes_left(&s->gB) > 2 &&
        bytestream2_tell(&s->gB) > 2 &&
        bytestream2_tell(&s->gB) != field_pos &&
        s->gB.buffer[-2] == 0xFF &&
        s->gB.buffer[-1] == 0xD1) {
        av_log(s->avctx, AV_LOG_DEBUG, "AVRn interlaced picture marker found\n");
        field_pos = bytestream2_tell(&s->gB);
        s->bottom_field ^= 1;

        goto next_field;
    }

    return 0;
}

static int mjpeg_decode_scan_progressive_ac(MJpegDecodeContext *s)
{
    int Ss = s->Ss;
    int Se = s->Se;
    int Ah = s->Ah;
    int Al = s->Al;
    int mb_x, mb_y;
    int EOBRUN = 0;
    int c = s->comp_index[0];
    uint16_t *quant_matrix = s->quant_matrixes[s->quant_sindex[0]];

    av_assert0(Ss >= 0 && Ah >= 0 && Al >= 0);
    if (Se < Ss || Se > 63) {
        av_log(s->avctx, AV_LOG_ERROR, "SS/SE %d/%d is invalid\n", Ss, Se);
        return AVERROR_INVALIDDATA;
    }

    // s->coefs_finished is a bitmask for coefficients coded
    // Ss and Se are parameters telling start and end coefficients
    s->coefs_finished[c] |= (2ULL << Se) - (1ULL << Ss);

    s->restart_count = -1;

    for (mb_y = 0; mb_y < s->mb_height; mb_y++) {
        int block_idx    = mb_y * s->block_stride[c];
        int16_t (*block)[64] = &s->blocks[c][block_idx];
        uint8_t *last_nnz    = &s->last_nnz[c][block_idx];
        for (mb_x = 0; mb_x < s->mb_width; mb_x++, block++, last_nnz++) {
            int ret;
            int restart;
            ret = ff_mjpeg_handle_restart(s, &restart);
            if (ret < 0)
                return ret;
            if (restart)
                EOBRUN = 0;

            if (Ah)
                ret = decode_block_refinement(s, *block, last_nnz, s->ac_index[0],
                                              quant_matrix, Ss, Se, Al, &EOBRUN);
            else
                ret = decode_block_progressive(s, *block, last_nnz, s->ac_index[0],
                                               quant_matrix, Ss, Se, Al, &EOBRUN);

            if (ret >= 0 && get_bits_left(&s->gb) < 0)
                ret = AVERROR_INVALIDDATA;
            if (ret < 0) {
                av_log(s->avctx, AV_LOG_ERROR,
                       "error y=%d x=%d\n", mb_y, mb_x);
                return AVERROR_INVALIDDATA;
            }
        }
    }
    return 0;
}

static void mjpeg_idct_scan_progressive_ac(MJpegDecodeContext *s)
{
    int mb_x, mb_y;
    int c;
    const int bytes_per_pixel = 1 + (s->bits > 8);
    const int block_size = s->lossless ? 1 : 8;

    for (c = 0; c < s->nb_components; c++) {
        uint8_t *data = s->picture_ptr->data[c];
        int linesize  = s->linesize[c];
        int h = s->h_max / s->h_count[c];
        int v = s->v_max / s->v_count[c];
        int mb_width     = (s->width  + h * block_size - 1) / (h * block_size);
        int mb_height    = (s->height + v * block_size - 1) / (v * block_size);

        if (~s->coefs_finished[c])
            av_log(s->avctx, AV_LOG_WARNING, "component %d is incomplete\n", c);

        if (s->interlaced && s->bottom_field)
            data += linesize >> 1;

        for (mb_y = 0; mb_y < mb_height; mb_y++) {
            uint8_t *ptr     = data + (mb_y * linesize * 8 >> s->avctx->lowres);
            int block_idx    = mb_y * s->block_stride[c];
            int16_t (*block)[64] = &s->blocks[c][block_idx];
            for (mb_x = 0; mb_x < mb_width; mb_x++, block++) {
                s->idsp.idct_put(ptr, linesize, *block);
                if (s->bits & 7)
                    shift_output(s, ptr, linesize);
                ptr += bytes_per_pixel * 8 >> s->avctx->lowres;
            }
        }
    }
}

int ff_mjpeg_decode_sos(MJpegDecodeContext *s)
{
    int len, i, h, v;
    int index, id, ret;
    const int block_size = s->lossless ? 1 : 8;

    if (!s->got_picture) {
        av_log(s->avctx, AV_LOG_WARNING,
                "Can not process SOS before SOF, skipping\n");
        return AVERROR_INVALIDDATA;
    }

    ret = mjpeg_parse_len(s, &len, "sos");
    if (ret < 0)
        return ret;
    if (len < 1)
        return AVERROR_INVALIDDATA;
    s->nb_components_sos = bytestream2_get_byteu(&s->gB);
    if (s->nb_components_sos == 0 || s->nb_components_sos > MAX_COMPONENTS) {
        avpriv_report_missing_feature(s->avctx,
                                      "decode_sos: nb_components (%d)",
                                      s->nb_components_sos);
        return AVERROR_PATCHWELCOME;
    }
    if (len != 4 + 2 * s->nb_components_sos) {
        av_log(s->avctx, AV_LOG_ERROR, "decode_sos: len(%d) mismatch %d components\n", len, s->nb_components_sos);
        return AVERROR_INVALIDDATA;
    }
    for (i = 0; i < s->nb_components_sos; i++) {
        id = bytestream2_get_byteu(&s->gB);
        av_log(s->avctx, AV_LOG_DEBUG, "component: %d\n", id);
        /* find component index */
        for (index = 0; index < s->nb_components; index++)
            if (id == s->component_id[index])
                break;
        if (index == s->nb_components) {
            av_log(s->avctx, AV_LOG_ERROR,
                   "decode_sos: index(%d) out of components\n", index);
            return AVERROR_INVALIDDATA;
        }
        /* Metasoft MJPEG codec has Cb and Cr swapped */
        if (s->avctx->codec_tag == MKTAG('M', 'T', 'S', 'J')
            && s->nb_components_sos == 3 && s->nb_components == 3 && i)
            index = 3 - i;

        s->quant_sindex[i] = s->quant_index[index];
        s->nb_blocks[i] = s->h_count[index] * s->v_count[index];
        s->h_scount[i]  = s->h_count[index];
        s->v_scount[i]  = s->v_count[index];

        s->comp_index[i] = index;

        uint8_t b = bytestream2_get_byteu(&s->gB);
        s->dc_index[i] = b >> 4;
        s->ac_index[i] = b & 0x0F;

        if (s->dc_index[i] <  0 || s->ac_index[i] < 0 ||
            s->dc_index[i] >= 4 || s->ac_index[i] >= 4)
            goto out_of_range;
        if (!s->vlcs[0][s->dc_index[i]].table || !(s->progressive ? s->vlcs[2][s->ac_index[0]].table : s->vlcs[1][s->ac_index[i]].table))
            goto out_of_range;
    }

    s->Ss = bytestream2_get_byteu(&s->gB); /* JPEG Ss / lossless JPEG predictor / JPEG-LS NEAR */
    s->Se = bytestream2_get_byteu(&s->gB); /* JPEG Se / JPEG-LS ILV */
    uint8_t b = bytestream2_get_byteu(&s->gB);
    s->Ah = b >> 4;   /* Ah */
    s->Al = b & 0x0F; /* Al */

    if (s->nb_components_sos > 1) {
        /* interleaved stream */
        s->mb_width  = (s->width  + s->h_max * block_size - 1) / (s->h_max * block_size);
        s->mb_height = (s->height + s->v_max * block_size - 1) / (s->v_max * block_size);
    } else if (!s->ls) { /* skip this for JPEG-LS */
        h = s->h_max / s->h_scount[0];
        v = s->v_max / s->v_scount[0];
        s->mb_width     = (s->width  + h * block_size - 1) / (h * block_size);
        s->mb_height    = (s->height + v * block_size - 1) / (v * block_size);
        s->nb_blocks[0] = 1;
        s->h_scount[0]  = 1;
        s->v_scount[0]  = 1;
    }

    if (s->avctx->debug & FF_DEBUG_PICT_INFO)
        av_log(s->avctx, AV_LOG_DEBUG, "%s %s p:%d >>:%d ilv:%d bits:%d skip:%d %s comp:%d\n",
               s->lossless ? "lossless" : "sequential DCT", s->rgb ? "RGB" : "",
               s->Ss, s->Al, s->Se, s->bits, s->mjpb_skiptosod,
               s->pegasus_rct ? "PRCT" : (s->rct ? "RCT" : ""), s->nb_components_sos);


    /* mjpeg-b can have padding bytes between sos and image data, skip them */
    if (s->mjpb_skiptosod)
        bytestream2_skip(&s->gB, s->mjpb_skiptosod);

    if (!s->progressive && !s->lossless &&
        s->avctx->codec_id != AV_CODEC_ID_MXPEG) {
        s->nb_seq_component_scans += s->nb_components_sos;
        if (s->nb_seq_component_scans > s->nb_components) {
            av_log(s->avctx, AV_LOG_ERROR,
                   "too many scans for a sequential image\n");
            return AVERROR_INVALIDDATA;
        }
    }

    if (s->avctx->hwaccel) {
        const uint8_t *buf_ptr;
        size_t buf_size;

        mjpeg_find_raw_scan_data(s, &buf_ptr, &buf_size);

        ret = FF_HW_CALL(s->avctx, decode_slice, buf_ptr, buf_size);
        if (ret < 0)
            return ret;

    } else {
        if (s->lossless) {
            av_assert0(s->picture_ptr == s->picture);
#if CONFIG_JPEGLS_DECODER
            if (s->ls) {
                if ((ret = ff_jpegls_decode_picture(s)) < 0)
                    return ret;
            } else {
#else
            {
#endif
                if (s->rgb || s->bayer) {
                    if ((ret = ljpeg_decode_rgb_scan(s)) < 0)
                        return ret;
                } else {
                    if ((ret = ljpeg_decode_yuv_scan(s)) < 0)
                        return ret;
                }
            }
        } else {
            if (s->progressive && s->Ss) {
                av_assert0(s->picture_ptr == s->picture);
                if ((ret = mjpeg_decode_scan_progressive_ac(s)) < 0)
                    return ret;
            } else {
                if ((ret = mjpeg_decode_scan(s)) < 0)
                    return ret;
            }
        }
    }

    if (s->avctx->codec_id == AV_CODEC_ID_MEDIA100 ||
        s->avctx->codec_id == AV_CODEC_ID_MJPEGB ||
        s->avctx->codec_id == AV_CODEC_ID_THP) {
        /* Add the amount of bits read from the unescaped image data buffer
         * into the GetByteContext. */
        bytestream2_skipu(&s->gB, (get_bits_count(&s->gb) + 7) / 8);
    }

    return 0;
 out_of_range:
    av_log(s->avctx, AV_LOG_ERROR, "decode_sos: ac/dc index out of range\n");
    return AVERROR_INVALIDDATA;
}

static int mjpeg_decode_dri(MJpegDecodeContext *s)
{
    if (bytestream2_get_be16u(&s->gB) != 4)
        return AVERROR_INVALIDDATA;
    s->restart_interval = bytestream2_get_be16u(&s->gB);
    av_log(s->avctx, AV_LOG_DEBUG, "restart interval: %d\n",
           s->restart_interval);

    return 0;
}

static int mjpeg_decode_app(MJpegDecodeContext *s, int start_code)
{
    int len, id, i;

    int ret = mjpeg_parse_len(s, &len, "app");
    if (ret < 0)
        return AVERROR_INVALIDDATA;

    if (len < 4) {
        if (s->avctx->err_recognition & AV_EF_EXPLODE)
            return AVERROR_INVALIDDATA;
        av_log(s->avctx, AV_LOG_VERBOSE, "skipping APPx stub (len=%" PRId32 ")\n", len);
        goto out;
    }

    id   = bytestream2_get_be32u(&s->gB);
    len -= 4;

    if (s->avctx->debug & FF_DEBUG_STARTCODE)
        av_log(s->avctx, AV_LOG_DEBUG, "APPx (%s / %8X) len=%d\n",
               av_fourcc2str(av_bswap32(id)), id, len);

    /* This fourcc is used by non-avid files too, it holds some
       information, but it's always present in AVID-created files. */
    if (id == AV_RB32("AVI1")) {
        /* structure:
            4bytes      AVI1
            1bytes      polarity
            1bytes      always zero
            4bytes      field_size
            4bytes      field_size_less_padding
        */
        if (len < 1)
            goto out;
        i = bytestream2_get_byteu(&s->gB); len--;
        av_log(s->avctx, AV_LOG_DEBUG, "polarity %d\n", i);
        goto out;
    }

    if (id == AV_RB32("JFIF")) {
        int t_w, t_h, v1, v2;
        if (len < 8)
            goto out;
        bytestream2_skipu(&s->gB, 1); /* the trailing zero-byte */
        v1 = bytestream2_get_byteu(&s->gB);
        v2 = bytestream2_get_byteu(&s->gB);
        bytestream2_skipu(&s->gB, 1);

        s->avctx->sample_aspect_ratio.num = bytestream2_get_be16u(&s->gB);
        s->avctx->sample_aspect_ratio.den = bytestream2_get_be16u(&s->gB);
        if (   s->avctx->sample_aspect_ratio.num <= 0
            || s->avctx->sample_aspect_ratio.den <= 0) {
            s->avctx->sample_aspect_ratio.num = 0;
            s->avctx->sample_aspect_ratio.den = 1;
        }

        if (s->avctx->debug & FF_DEBUG_PICT_INFO)
            av_log(s->avctx, AV_LOG_INFO,
                   "mjpeg: JFIF header found (version: %x.%x) SAR=%d/%d\n",
                   v1, v2,
                   s->avctx->sample_aspect_ratio.num,
                   s->avctx->sample_aspect_ratio.den);

        len -= 8;
        if (len >= 2) {
            t_w = bytestream2_get_byteu(&s->gB);
            t_h = bytestream2_get_byteu(&s->gB);
            if (t_w && t_h) {
                /* skip thumbnail */
                if (len - 10 - (t_w * t_h * 3) > 0)
                    len -= t_w * t_h * 3;
            }
            len -= 2;
        }
        goto out;
    }

    if (   id == AV_RB32("Adob")
        && len >= 8
        && bytestream2_peek_byteu(&s->gB) == 'e'
        && bytestream2_peek_be32u(&s->gB) != AV_RB32("e_CM")) {
        bytestream2_skipu(&s->gB, 1); /* 'e' */
        bytestream2_skipu(&s->gB, 2); /* version */
        bytestream2_skipu(&s->gB, 2); /* flags0 */
        bytestream2_skipu(&s->gB, 2); /* flags1 */
        s->adobe_transform = bytestream2_get_byteu(&s->gB);
        if (s->avctx->debug & FF_DEBUG_PICT_INFO)
            av_log(s->avctx, AV_LOG_INFO, "mjpeg: Adobe header found, transform=%d\n", s->adobe_transform);
        len -= 8;
        goto out;
    }

    if (id == AV_RB32("LJIF")) {
        int rgb = s->rgb;
        int pegasus_rct = s->pegasus_rct;
        if (s->avctx->debug & FF_DEBUG_PICT_INFO)
            av_log(s->avctx, AV_LOG_INFO,
                   "Pegasus lossless jpeg header found\n");
        if (len < 9)
            goto out;
        bytestream2_skipu(&s->gB, 2); /* version ? */
        bytestream2_skipu(&s->gB, 2); /* unknown always 0? */
        bytestream2_skipu(&s->gB, 2); /* unknown always 0? */
        bytestream2_skipu(&s->gB, 2); /* unknown always 0? */
        switch (i = bytestream2_get_byteu(&s->gB)) {
        case 1:
            rgb         = 1;
            pegasus_rct = 0;
            break;
        case 2:
            rgb         = 1;
            pegasus_rct = 1;
            break;
        default:
            av_log(s->avctx, AV_LOG_ERROR, "unknown colorspace %d\n", i);
        }

        len -= 9;
        if (s->bayer)
            goto out;
        if (s->got_picture)
            if (rgb != s->rgb || pegasus_rct != s->pegasus_rct) {
                av_log(s->avctx, AV_LOG_WARNING, "Mismatching LJIF tag\n");
                goto out;
            }

        s->rgb = rgb;
        s->pegasus_rct = pegasus_rct;

        goto out;
    }
    if (id == AV_RL32("colr") && len > 0) {
        s->colr = bytestream2_get_byteu(&s->gB);
        if (s->avctx->debug & FF_DEBUG_PICT_INFO)
            av_log(s->avctx, AV_LOG_INFO, "COLR %d\n", s->colr);
        len--;
        goto out;
    }
    if (id == AV_RL32("xfrm") && len > 0) {
        s->xfrm = bytestream2_get_byteu(&s->gB);
        if (s->avctx->debug & FF_DEBUG_PICT_INFO)
            av_log(s->avctx, AV_LOG_INFO, "XFRM %d\n", s->xfrm);
        len--;
        goto out;
    }

    /* JPS extension by VRex */
    if (start_code == APP3 && id == AV_RB32("_JPS") && len >= 10) {
        int flags, layout, type;
        if (s->avctx->debug & FF_DEBUG_PICT_INFO)
            av_log(s->avctx, AV_LOG_INFO, "_JPSJPS_\n");

        bytestream2_skipu(&s->gB, 4); len -= 4;  /* JPS_ */
        bytestream2_skipu(&s->gB, 2); len -= 2;  /* block length */
        bytestream2_skipu(&s->gB, 1);            /* reserved */
        flags  = bytestream2_get_byteu(&s->gB);
        layout = bytestream2_get_byteu(&s->gB);
        type   = bytestream2_get_byteu(&s->gB);
        len -= 4;

        av_freep(&s->stereo3d);
        s->stereo3d = av_stereo3d_alloc();
        if (!s->stereo3d) {
            goto out;
        }
        if (type == 0) {
            s->stereo3d->type = AV_STEREO3D_2D;
        } else if (type == 1) {
            switch (layout) {
            case 0x01:
                s->stereo3d->type = AV_STEREO3D_LINES;
                break;
            case 0x02:
                s->stereo3d->type = AV_STEREO3D_SIDEBYSIDE;
                break;
            case 0x03:
                s->stereo3d->type = AV_STEREO3D_TOPBOTTOM;
                break;
            }
            if (!(flags & 0x04)) {
                s->stereo3d->flags = AV_STEREO3D_FLAG_INVERT;
            }
        }
        goto out;
    }

    /* EXIF metadata */
    if (start_code == APP1 && id == AV_RB32("Exif") && len >= 2) {
        int ret;

        bytestream2_skipu(&s->gB, 2); // skip padding
        len -= 2;

        if (s->exif_metadata.entries) {
            av_log(s->avctx, AV_LOG_WARNING, "multiple EXIF\n");
            goto out;
        }

        ret = av_exif_parse_buffer(s->avctx, s->gB.buffer, len, &s->exif_metadata, AV_EXIF_TIFF_HEADER);
        if (ret < 0) {
            av_log(s->avctx, AV_LOG_WARNING, "unable to parse EXIF buffer\n");
            goto out;
        }

        bytestream2_skipu(&s->gB, ret);
        len -= ret;

        goto out;
    }

    /* Apple MJPEG-A */
    if ((start_code == APP1) && (len > (0x28 - 8))) {
        id   = bytestream2_get_be32u(&s->gB);
        len -= 4;
        /* Apple MJPEG-A */
        if (id == AV_RB32("mjpg")) {
            /* structure:
                4bytes      field size
                4bytes      pad field size
                4bytes      next off
                4bytes      quant off
                4bytes      huff off
                4bytes      image off
                4bytes      scan off
                4bytes      data off
            */
            if (s->avctx->debug & FF_DEBUG_PICT_INFO)
                av_log(s->avctx, AV_LOG_INFO, "mjpeg: Apple MJPEG-A header found\n");
        }
    }

    if (start_code == APP2 && id == AV_RB32("ICC_") && len >= 10) {
        int id2;
        unsigned seqno;
        unsigned nummarkers;

        id   = bytestream2_get_be32u(&s->gB);
        id2  = bytestream2_get_be24u(&s->gB);
        len -= 7;
        if (id != AV_RB32("PROF") || id2 != AV_RB24("ILE")) {
            av_log(s->avctx, AV_LOG_WARNING, "Invalid ICC_PROFILE header in APP2\n");
            goto out;
        }

        bytestream2_skipu(&s->gB, 1);
        seqno  = bytestream2_get_byteu(&s->gB);
        len   -= 2;
        if (seqno == 0) {
            av_log(s->avctx, AV_LOG_WARNING, "Invalid sequence number in APP2\n");
            goto out;
        }

        nummarkers  = bytestream2_get_byteu(&s->gB);
        len        -= 1;
        if (nummarkers == 0) {
            av_log(s->avctx, AV_LOG_WARNING, "Invalid number of markers coded in APP2\n");
            goto out;
        } else if (s->iccnum != 0 && nummarkers != s->iccnum) {
            av_log(s->avctx, AV_LOG_WARNING, "Mismatch in coded number of ICC markers between markers\n");
            goto out;
        } else if (seqno > nummarkers) {
            av_log(s->avctx, AV_LOG_WARNING, "Mismatching sequence number and coded number of ICC markers\n");
            goto out;
        }

        /* Allocate if this is the first APP2 we've seen. */
        if (s->iccnum == 0) {
            if (!FF_ALLOCZ_TYPED_ARRAY(s->iccentries, nummarkers)) {
                av_log(s->avctx, AV_LOG_ERROR, "Could not allocate ICC data arrays\n");
                return AVERROR(ENOMEM);
            }
            s->iccnum = nummarkers;
        }

        if (s->iccentries[seqno - 1].data) {
            av_log(s->avctx, AV_LOG_WARNING, "Duplicate ICC sequence number\n");
            goto out;
        }

        s->iccentries[seqno - 1].length = len;
        s->iccentries[seqno - 1].data   = av_malloc(len);
        if (!s->iccentries[seqno - 1].data) {
            av_log(s->avctx, AV_LOG_ERROR, "Could not allocate ICC data buffer\n");
            return AVERROR(ENOMEM);
        }

        bytestream2_get_bufferu(&s->gB, s->iccentries[seqno - 1].data, len);
        len = 0;
        s->iccread++;

        if (s->iccread > s->iccnum)
            av_log(s->avctx, AV_LOG_WARNING, "Read more ICC markers than are supposed to be coded\n");
    }

    if (start_code == APP2 && id == AV_RB32("urn:")) {
        bytestream2_seek(&s->gB, -4, SEEK_CUR); /* include `urn:` in the string */
        len += 4;

        if (len >= sizeof(AV_ISO21496_IDENTIFIER) &&
            !memcmp(s->gB.buffer, AV_ISO21496_IDENTIFIER, sizeof(AV_ISO21496_IDENTIFIER)))
        {
            bytestream2_skipu(&s->gB, sizeof(AV_ISO21496_IDENTIFIER));
            len -= sizeof(AV_ISO21496_IDENTIFIER);

            /* Discard gain map version stubs from base layer */
            if (len <= sizeof(uint16_t[2]))
                goto out;
            else if (s->gain_map) {
                av_log(s->avctx, AV_LOG_WARNING, "Multiple ISO 21496 gain map headers\n");
                goto out;
            }

            s->gain_map = av_gain_map_params_alloc(&s->gain_map_size);
            if (!s->gain_map)
                return AVERROR(ENOMEM);

            ret = av_gain_map_params_from_iso21496(s->gain_map, s->gB.buffer, len);
            if (ret < 0) {
                av_log(s->avctx, AV_LOG_WARNING, "Failed to parse ISO 21496 gain map header\n");
                av_freep(&s->gain_map);
                s->gain_map_size = 0;
                goto out;
            }
        }
    }

out:
    /* slow but needed for extreme adobe jpegs */
    if (len < 0)
        av_log(s->avctx, AV_LOG_ERROR,
               "mjpeg: error, decode_app parser read over the end\n");
    if (len > 0)
        bytestream2_skipu(&s->gB, len);

    return 0;
}

static int mjpeg_decode_com(MJpegDecodeContext *s)
{
    int len;
    int ret = mjpeg_parse_len(s, &len, "com");
    if (ret < 0)
        return ret;
    if (!len)
        return 0;

    int i;
    char *cbuf = av_malloc(len + 1);
    if (!cbuf)
        return AVERROR(ENOMEM);

    for (i = 0; i < len; i++)
        cbuf[i] = bytestream2_get_byteu(&s->gB);
    if (cbuf[i - 1] == '\n')
        cbuf[i - 1] = 0;
    else
        cbuf[i] = 0;

    if (s->avctx->debug & FF_DEBUG_PICT_INFO)
        av_log(s->avctx, AV_LOG_INFO, "comment: '%s'\n", cbuf);

    /* buggy avid, it puts EOI only at every 10th frame */
    if (!strncmp(cbuf, "AVID", 4)) {
        parse_avid(s, cbuf, len);
    } else if (!strcmp(cbuf, "CS=ITU601"))
        s->cs_itu601 = 1;
    else if ((!strncmp(cbuf, "Intel(R) JPEG Library, version 1", 32) && s->avctx->codec_tag) ||
             (!strncmp(cbuf, "Metasoft MJPEG Codec", 20)))
        s->flipped = 1;
    else if (!strcmp(cbuf, "MULTISCOPE II")) {
        s->avctx->sample_aspect_ratio = (AVRational) { 1, 2 };
        s->multiscope = 2;
    }

    av_free(cbuf);

    return 0;
}

/* return the 8 bit start code value and update the search
   state. Return -1 if no start code found */
int ff_mjpeg_find_marker(const uint8_t **pbuf_ptr, const uint8_t *buf_end)
{
    const uint8_t *buf_ptr;
    int val;

    buf_ptr = *pbuf_ptr;
    while ((buf_ptr = memchr(buf_ptr, 0xff, buf_end - buf_ptr))) {
        buf_ptr++;
        while (buf_ptr < buf_end) {
            val = *buf_ptr++;
            if (val != 0xff) {
                if ((val >= SOF0) && (val <= COM))
                    goto found;
                break;
            }
        }
    }
    buf_ptr = buf_end;
    val = -1;
found:
    ff_dlog(NULL, "find_marker skipped %td bytes\n",
            (buf_ptr - *pbuf_ptr) - (val < 0 ? 0 : 2));
    *pbuf_ptr = buf_ptr;
    return val;
}

static void mjpeg_find_raw_scan_data(MJpegDecodeContext *s,
                                     const uint8_t **pbuf_ptr, size_t *pbuf_size)
{
    const uint8_t *buf_ptr = s->gB.buffer;
    const uint8_t *buf_end = buf_ptr + bytestream2_get_bytes_left(&s->gB);

    /* Find size of image data buffer (including restart markers).
     * No unescaping is performed. */
    const uint8_t *ptr = buf_ptr;
    while ((ptr = memchr(ptr, 0xff, buf_end - ptr))) {
        ptr++;
        if (ptr < buf_end) {
            uint8_t x = *ptr++;
            /* Discard multiple optional 0xFF fill bytes. */
            while (x == 0xff && ptr < buf_end)
                x = *ptr++;
            if (x && (x < RST0 || x > RST7)) {
                /* Non-restart marker */
                ptr -= 2;
                goto found_hw;
            }
        }
    }
    ptr = buf_end;
found_hw:
    *pbuf_ptr = buf_ptr;
    *pbuf_size = ptr - buf_ptr;
    bytestream2_skipu(&s->gB, *pbuf_size);
}

int ff_mjpeg_unescape_sos(MJpegDecodeContext *s)
{
    const uint8_t *buf_ptr = s->gB.buffer;
    const uint8_t *buf_end = buf_ptr + bytestream2_get_bytes_left(&s->gB);
    const uint8_t *unescaped_buf_ptr;
    size_t unescaped_buf_size;

    if (s->avctx->codec_id == AV_CODEC_ID_MEDIA100 ||
        s->avctx->codec_id == AV_CODEC_ID_MJPEGB ||
        s->avctx->codec_id == AV_CODEC_ID_THP) {
        /* The image data buffer is already unescaped. The only way to
         * find the size of the buffer is by fully decoding it. */
        unescaped_buf_ptr  = buf_ptr;
        unescaped_buf_size = buf_end - buf_ptr;
        goto the_end;
    }

    av_fast_padded_malloc(&s->buffer, &s->buffer_size, buf_end - buf_ptr);
    if (!s->buffer)
        return AVERROR(ENOMEM);

    /* unescape buffer of SOS, use special treatment for JPEG-LS */
    if (!s->ls) {
        const uint8_t *src = buf_ptr;
        const uint8_t *ptr = src;
        uint8_t *dst = s->buffer;
        PutByteContext pb;

        bytestream2_init_writer(&pb, dst, buf_end - src);

        while ((ptr = memchr(ptr, 0xff, buf_end - ptr))) {
            ptr++;
            if (ptr < buf_end) {
                /* Copy verbatim data. */
                ptrdiff_t length = (ptr - 1) - src;
                if (length > 0)
                    bytestream2_put_bufferu(&pb, src, length);

                uint8_t x = *ptr++;
                /* Discard multiple optional 0xFF fill bytes. */
                while (x == 0xff && ptr < buf_end)
                    x = *ptr++;

                src = ptr;
                if (x == 0) {
                    /* Stuffed zero byte */
                    bytestream2_put_byteu(&pb, 0xff);
                } else if (x >= RST0 && x <= RST7) {
                    /* Restart marker */
                    goto found;
                } else {
                    /* Non-restart marker */
                    ptr -= 2;
                    goto found;
                }
            }
        }
        /* Copy remaining verbatim data. */
        ptr = buf_end;
        ptrdiff_t length = ptr - src;
        if (length > 0)
            bytestream2_put_bufferu(&pb, src, length);

found:
        unescaped_buf_ptr  = s->buffer;
        unescaped_buf_size = bytestream2_tell_p(&pb);
        memset(s->buffer + unescaped_buf_size, 0,
               AV_INPUT_BUFFER_PADDING_SIZE);

        bytestream2_skipu(&s->gB, ptr - buf_ptr);

        av_log(s->avctx, AV_LOG_DEBUG, "escaping removed %td bytes\n",
               (buf_end - buf_ptr) - (unescaped_buf_size));
    } else {
        const uint8_t *src = buf_ptr;
        const uint8_t *ptr = src;
        uint8_t *dst  = s->buffer;
        PutBitContext pb;

        init_put_bits(&pb, dst, buf_end - src);

        while ((ptr = memchr(ptr, 0xff, buf_end - ptr))) {
            ptr++;
            if (ptr < buf_end) {
                /* Copy verbatim data. */
                ptrdiff_t length = (ptr - 1) - src;
                if (length > 0)
                    ff_copy_bits(&pb, src, length * 8);

                uint8_t x = *ptr++;
                /* Discard multiple optional 0xFF fill bytes. */
                while (x == 0xff && ptr < buf_end)
                    x = *ptr++;

                src = ptr;
                if (!(x & 0x80)) {
                    /* Stuffed zero bit */
                    put_bits(&pb, 15, 0x7f80 | x);
                } else if (x >= RST0 && x <= RST7) {
                    /* Restart marker */
                    goto found_ls;
                } else {
                    /* Non-restart marker */
                    ptr -= 2;
                    goto found_ls;
                }
            }
        }
        /* Copy remaining verbatim data. */
        ptr = buf_end;
        ptrdiff_t length = ptr - src;
        if (length > 0)
            ff_copy_bits(&pb, src, length * 8);

found_ls:
        flush_put_bits(&pb);

        unescaped_buf_ptr  = dst;
        unescaped_buf_size = put_bytes_output(&pb);
        memset(s->buffer + unescaped_buf_size, 0,
               AV_INPUT_BUFFER_PADDING_SIZE);

        bytestream2_skipu(&s->gB, ptr - buf_ptr);
    }

the_end:
    return init_get_bits8(&s->gb, unescaped_buf_ptr, unescaped_buf_size);
}

static void reset_icc_profile(MJpegDecodeContext *s)
{
    int i;

    if (s->iccentries) {
        for (i = 0; i < s->iccnum; i++)
            av_freep(&s->iccentries[i].data);
        av_freep(&s->iccentries);
    }

    s->iccread = 0;
    s->iccnum  = 0;
}

int ff_mjpeg_decode_frame_from_buf(AVCodecContext *avctx, AVFrame *frame,
                                   int *got_frame, const AVPacket *avpkt,
                                   const uint8_t *buf, const int buf_size)
{
    MJpegDecodeContext *s = avctx->priv_data;
    const uint8_t *buf_end, *buf_ptr;
    int hshift, vshift;
    int start_code;
    int index;
    int ret = 0;
    int is16bit;

    s->force_pal8 = 0;
    s->total_ls_decoded_height = 0;

    s->buf_size = buf_size;
    s->raw_image_buffer      = NULL;
    s->raw_image_buffer_size = 0;

    av_exif_free(&s->exif_metadata);
    av_freep(&s->stereo3d);
    av_freep(&s->gain_map);
    s->adobe_transform = -1;

    if (s->iccnum != 0)
        reset_icc_profile(s);

redo_for_pal8:
    buf_ptr = buf;
    buf_end = buf + buf_size;
    while (buf_ptr < buf_end) {
        /* find start next marker */
        start_code = ff_mjpeg_find_marker(&buf_ptr, buf_end);
        /* EOF */
        if (start_code < 0)
            break;

        ptrdiff_t bytes_left = buf_end - buf_ptr;
        if (bytes_left > INT_MAX / 8) {
            av_log(avctx, AV_LOG_ERROR,
                   "MJPEG packet 0x%x too big (%td/%d), corrupt data?\n",
                   start_code, bytes_left, buf_size);
            return AVERROR_INVALIDDATA;
        }
        av_log(avctx, AV_LOG_DEBUG, "marker=%x avail_size_in_buf=%td\n",
               start_code, buf_end - buf_ptr);

        bytestream2_init(&s->gB, buf_ptr, bytes_left);

        if (avctx->debug & FF_DEBUG_STARTCODE)
            av_log(avctx, AV_LOG_DEBUG, "startcode: %X\n", start_code);

        /* process markers */
        if (start_code >= RST0 && start_code <= RST7) {
            av_log(avctx, AV_LOG_DEBUG,
                   "restart marker: %d\n", start_code & 0x0f);
            /* APP fields */
        } else if (start_code >= APP0 && start_code <= APP15) {
            if ((ret = mjpeg_decode_app(s, start_code)) < 0)
                av_log(avctx, AV_LOG_ERROR, "unable to decode APP fields: %s\n",
                       av_err2str(ret));
            /* Comment */
        } else if (start_code == COM) {
            ret = mjpeg_decode_com(s);
            if (ret < 0)
                return ret;
        } else if (start_code == DQT) {
            ret = ff_mjpeg_decode_dqt(s);
            if (ret < 0)
                return ret;
        }

        ret = -1;

        if (!CONFIG_JPEGLS_DECODER &&
            (start_code == SOF55 || start_code == LSE)) {
            av_log(avctx, AV_LOG_ERROR, "JPEG-LS support not enabled.\n");
            return AVERROR(ENOSYS);
        }

        if (avctx->skip_frame == AVDISCARD_ALL) {
            switch (start_code) {
            case SOF0:
            case SOF1:
            case SOF2:
            case SOF3:
            case SOF55:
                break;
            default:
                goto skip;
            }
        }

        switch (start_code) {
        case SOI:
            s->restart_interval = 0;
            s->raw_image_buffer      = buf_ptr;
            s->raw_image_buffer_size = buf_end - buf_ptr;
            /* nothing to do on SOI */
            break;
        case DHT:
            if ((ret = ff_mjpeg_decode_dht(s)) < 0) {
                av_log(avctx, AV_LOG_ERROR, "huffman table decode error\n");
                goto fail;
            }
            break;
        case SOF0:
        case SOF1:
            if (start_code == SOF0)
                avctx->profile = AV_PROFILE_MJPEG_HUFFMAN_BASELINE_DCT;
            else
                avctx->profile = AV_PROFILE_MJPEG_HUFFMAN_EXTENDED_SEQUENTIAL_DCT;
            s->lossless    = 0;
            s->ls          = 0;
            s->progressive = 0;
            if ((ret = ff_mjpeg_decode_sof(s)) < 0)
                goto fail;
            break;
        case SOF2:
            avctx->profile = AV_PROFILE_MJPEG_HUFFMAN_PROGRESSIVE_DCT;
            s->lossless    = 0;
            s->ls          = 0;
            s->progressive = 1;
            if ((ret = ff_mjpeg_decode_sof(s)) < 0)
                goto fail;
            break;
        case SOF3:
            avctx->profile     = AV_PROFILE_MJPEG_HUFFMAN_LOSSLESS;
            s->lossless    = 1;
            s->ls          = 0;
            s->progressive = 0;
            if ((ret = ff_mjpeg_decode_sof(s)) < 0)
                goto fail;
            break;
        case SOF55:
            avctx->profile     = AV_PROFILE_MJPEG_JPEG_LS;
            s->lossless    = 1;
            s->ls          = 1;
            s->progressive = 0;
            if ((ret = ff_mjpeg_decode_sof(s)) < 0)
                goto fail;
            break;
        case LSE:
            if (!CONFIG_JPEGLS_DECODER ||
                (ret = ff_jpegls_decode_lse(s)) < 0)
                goto fail;
            if (ret == 1)
                goto redo_for_pal8;
            break;
        case EOI:
eoi_parser:
            if (!avctx->hwaccel &&
                s->progressive && s->cur_scan && s->got_picture)
                mjpeg_idct_scan_progressive_ac(s);
            s->cur_scan = 0;
            if (!s->got_picture) {
                av_log(avctx, AV_LOG_WARNING,
                       "Found EOI before any SOF, ignoring\n");
                break;
            }
            if (s->interlaced) {
                s->bottom_field ^= 1;
                /* if not bottom field, do not output image yet */
                if (s->bottom_field == !s->interlace_polarity)
                    break;
            }
            if (avctx->hwaccel) {
                ret = FF_HW_SIMPLE_CALL(avctx, end_frame);
                if (ret < 0)
                    return ret;

                av_refstruct_unref(&s->hwaccel_picture_private);
            }
            if ((ret = av_frame_ref(frame, s->picture_ptr)) < 0)
                return ret;
            if (s->lossless)
                frame->flags |= AV_FRAME_FLAG_LOSSLESS;
            *got_frame = 1;
            s->got_picture = 0;

            if (!s->lossless && avctx->debug & FF_DEBUG_QP) {
                int qp = FFMAX3(s->qscale[0],
                                s->qscale[1],
                                s->qscale[2]);

                av_log(avctx, AV_LOG_DEBUG, "QP: %d\n", qp);
            }

            goto the_end;
        case SOS:
            s->cur_scan++;

            if ((ret = ff_mjpeg_decode_sos(s)) < 0 &&
                (avctx->err_recognition & AV_EF_EXPLODE))
                goto fail;
            break;
        case DRI:
            if ((ret = mjpeg_decode_dri(s)) < 0)
                return ret;
            break;
        case SOF5:
        case SOF6:
        case SOF7:
        case SOF9:
        case SOF10:
        case SOF11:
        case SOF13:
        case SOF14:
        case SOF15:
        case JPG:
            av_log(avctx, AV_LOG_ERROR,
                   "mjpeg: unsupported coding type (%x)\n", start_code);
            break;
        }

        if (avctx->skip_frame == AVDISCARD_ALL) {
            switch (start_code) {
            case SOF0:
            case SOF1:
            case SOF2:
            case SOF3:
            case SOF55:
                s->got_picture = 0;
                goto the_end_no_picture;
            }
        }

skip:
        /* eof process start code */
        buf_ptr += bytestream2_tell(&s->gB);
        av_log(avctx, AV_LOG_DEBUG,
               "marker parser used %d bytes\n",
               bytestream2_tell(&s->gB));
    }
    if (s->got_picture && s->cur_scan) {
        av_log(avctx, AV_LOG_WARNING, "EOI missing, emulating\n");
        goto eoi_parser;
    }
    av_log(avctx, AV_LOG_FATAL, "No JPEG data found in image\n");
    return AVERROR_INVALIDDATA;
fail:
    s->got_picture = 0;
    return ret;
the_end:

    is16bit = av_pix_fmt_desc_get(avctx->pix_fmt)->comp[0].step > 1;

    if (AV_RB32(s->upscale_h)) {
        int p;
        av_assert0(avctx->pix_fmt == AV_PIX_FMT_YUVJ444P ||
                   avctx->pix_fmt == AV_PIX_FMT_YUV444P  ||
                   avctx->pix_fmt == AV_PIX_FMT_YUVJ440P ||
                   avctx->pix_fmt == AV_PIX_FMT_YUV440P  ||
                   avctx->pix_fmt == AV_PIX_FMT_YUVA444P ||
                   avctx->pix_fmt == AV_PIX_FMT_YUVJ422P ||
                   avctx->pix_fmt == AV_PIX_FMT_YUV422P  ||
                   avctx->pix_fmt == AV_PIX_FMT_YUVJ420P ||
                   avctx->pix_fmt == AV_PIX_FMT_YUV420P  ||
                   avctx->pix_fmt == AV_PIX_FMT_YUV420P16||
                   avctx->pix_fmt == AV_PIX_FMT_YUVA420P  ||
                   avctx->pix_fmt == AV_PIX_FMT_YUVA420P16||
                   avctx->pix_fmt == AV_PIX_FMT_GBRP     ||
                   avctx->pix_fmt == AV_PIX_FMT_GBRAP
                  );
        ret = av_pix_fmt_get_chroma_sub_sample(avctx->pix_fmt, &hshift, &vshift);
        if (ret)
            return ret;

        av_assert0(s->nb_components == av_pix_fmt_count_planes(s->picture_ptr->format));
        for (p = 0; p < s->nb_components; p++) {
            uint8_t *line = s->picture_ptr->data[p];
            int w = s->width;
            int h = s->height;
            if (!s->upscale_h[p])
                continue;
            if (p == 1 || p == 2) {
                w = AV_CEIL_RSHIFT(w, hshift);
                h = AV_CEIL_RSHIFT(h, vshift);
            }
            if (s->upscale_v[p] == 1)
                h = (h + 1) >> 1;
            av_assert0(w > 0);
            for (int i = 0; i < h; i++) {
                if (s->upscale_h[p] == 1) {
                    if (is16bit) ((uint16_t*)line)[w - 1] = ((uint16_t*)line)[(w - 1) / 2];
                    else                      line[w - 1] = line[(w - 1) / 2];
                    for (index = w - 2; index > 0; index--) {
                        if (is16bit)
                            ((uint16_t*)line)[index] = (((uint16_t*)line)[index / 2] + ((uint16_t*)line)[(index + 1) / 2]) >> 1;
                        else
                            line[index] = (line[index / 2] + line[(index + 1) / 2]) >> 1;
                    }
                } else if (s->upscale_h[p] == 2) {
                    if (is16bit) {
                        ((uint16_t*)line)[w - 1] = ((uint16_t*)line)[(w - 1) / 3];
                        if (w > 1)
                            ((uint16_t*)line)[w - 2] = ((uint16_t*)line)[w - 1];
                    } else {
                        line[w - 1] = line[(w - 1) / 3];
                        if (w > 1)
                            line[w - 2] = line[w - 1];
                    }
                    for (index = w - 3; index > 0; index--) {
                        line[index] = (line[index / 3] + line[(index + 1) / 3] + line[(index + 2) / 3] + 1) / 3;
                    }
                } else if (s->upscale_h[p] == 4) {
                    if (is16bit) {
                        uint16_t *line16 = (uint16_t *) line;
                        line16[w - 1] = line16[(w - 1) >> 2];
                        if (w > 1)
                            line16[w - 2] = (line16[(w - 1) >> 2] * 3 + line16[(w - 2) >> 2]) >> 2;
                        if (w > 2)
                            line16[w - 3] = (line16[(w - 1) >> 2] + line16[(w - 2) >> 2]) >> 1;
                    } else {
                        line[w - 1] = line[(w - 1) >> 2];
                        if (w > 1)
                            line[w - 2] = (line[(w - 1) >> 2] * 3 + line[(w - 2) >> 2]) >> 2;
                        if (w > 2)
                            line[w - 3] = (line[(w - 1) >> 2] + line[(w - 2) >> 2]) >> 1;
                    }
                    for (index = w - 4; index > 0; index--)
                        line[index] = (line[(index + 3) >> 2] + line[(index + 2) >> 2]
                            + line[(index + 1) >> 2] + line[index >> 2]) >> 2;
                }
                line += s->linesize[p];
            }
        }
    }
    if (AV_RB32(s->upscale_v)) {
        int p;
        av_assert0(avctx->pix_fmt == AV_PIX_FMT_YUVJ444P ||
                   avctx->pix_fmt == AV_PIX_FMT_YUV444P  ||
                   avctx->pix_fmt == AV_PIX_FMT_YUVJ422P ||
                   avctx->pix_fmt == AV_PIX_FMT_YUV422P  ||
                   avctx->pix_fmt == AV_PIX_FMT_YUVJ420P ||
                   avctx->pix_fmt == AV_PIX_FMT_YUV420P  ||
                   avctx->pix_fmt == AV_PIX_FMT_YUV440P  ||
                   avctx->pix_fmt == AV_PIX_FMT_YUVJ440P ||
                   avctx->pix_fmt == AV_PIX_FMT_YUVA444P ||
                   avctx->pix_fmt == AV_PIX_FMT_YUVA420P  ||
                   avctx->pix_fmt == AV_PIX_FMT_YUVA420P16||
                   avctx->pix_fmt == AV_PIX_FMT_GBRP     ||
                   avctx->pix_fmt == AV_PIX_FMT_GBRAP
                   );
        ret = av_pix_fmt_get_chroma_sub_sample(avctx->pix_fmt, &hshift, &vshift);
        if (ret)
            return ret;

        av_assert0(s->nb_components == av_pix_fmt_count_planes(s->picture_ptr->format));
        for (p = 0; p < s->nb_components; p++) {
            uint8_t *dst;
            int w = s->width;
            int h = s->height;
            if (!s->upscale_v[p])
                continue;
            if (p == 1 || p == 2) {
                w = AV_CEIL_RSHIFT(w, hshift);
                h = AV_CEIL_RSHIFT(h, vshift);
            }
            dst = &((uint8_t *)s->picture_ptr->data[p])[(h - 1) * s->linesize[p]];
            for (int i = h - 1; i; i--) {
                uint8_t *src1 = &((uint8_t *)s->picture_ptr->data[p])[i * s->upscale_v[p] / (s->upscale_v[p] + 1) * s->linesize[p]];
                uint8_t *src2 = &((uint8_t *)s->picture_ptr->data[p])[(i + 1) * s->upscale_v[p] / (s->upscale_v[p] + 1) * s->linesize[p]];
                if (s->upscale_v[p] != 2 && (src1 == src2 || i == h - 1)) {
                    memcpy(dst, src1, w);
                } else {
                    for (index = 0; index < w; index++)
                        dst[index] = (src1[index] + src2[index]) >> 1;
                }
                dst -= s->linesize[p];
            }
        }
    }
    if (avctx->codec_id != AV_CODEC_ID_SMVJPEG &&
        (avctx->codec_tag == MKTAG('A', 'V', 'R', 'n') ||
         avctx->codec_tag == MKTAG('A', 'V', 'D', 'J')) &&
        avctx->coded_height > s->orig_height) {
        frame->height   = AV_CEIL_RSHIFT(avctx->coded_height, avctx->lowres);
        frame->crop_top = frame->height - avctx->height;
    }

    if (s->flipped && !s->rgb && !s->bayer) {
        ret = av_pix_fmt_get_chroma_sub_sample(avctx->pix_fmt, &hshift, &vshift);
        if (ret)
            return ret;

        av_assert0(s->nb_components == av_pix_fmt_count_planes(frame->format));
        for (index = 0; index < s->nb_components; index++) {
            int h = frame->height;
            if (index && index < 3)
                h = AV_CEIL_RSHIFT(h, vshift);
            if (frame->data[index]) {
                frame->data[index]     += (h - 1) * frame->linesize[index];
                frame->linesize[index] *= -1;
            }
        }
    }

    if (avctx->pix_fmt == AV_PIX_FMT_GBRP) {
        av_assert0(s->nb_components == 3);
        FFSWAP(uint8_t *, frame->data[0], frame->data[2]);
        FFSWAP(uint8_t *, frame->data[0], frame->data[1]);
        FFSWAP(int, frame->linesize[0], frame->linesize[2]);
        FFSWAP(int, frame->linesize[0], frame->linesize[1]);
    }

    if (s->adobe_transform == 0 && avctx->pix_fmt == AV_PIX_FMT_GBRAP) {
        int w = s->picture_ptr->width;
        int h = s->picture_ptr->height;
        av_assert0(s->nb_components == 4);
        for (int i = 0; i < h; i++) {
            int j;
            uint8_t *dst[4];
            for (index = 0; index < 4; index++) {
                dst[index] =   s->picture_ptr->data[index]
                             + s->picture_ptr->linesize[index]*i;
            }
            for (j = 0; j < w; j++) {
                int k = dst[3][j];
                int r = dst[0][j] * k;
                int g = dst[1][j] * k;
                int b = dst[2][j] * k;
                dst[0][j] = g * 257 >> 16;
                dst[1][j] = b * 257 >> 16;
                dst[2][j] = r * 257 >> 16;
            }
            memset(dst[3], 255, w);
        }
    }
    if (s->adobe_transform == 2 && avctx->pix_fmt == AV_PIX_FMT_YUVA444P) {
        int w = s->picture_ptr->width;
        int h = s->picture_ptr->height;
        av_assert0(s->nb_components == 4);
        for (int i = 0; i < h; i++) {
            int j;
            uint8_t *dst[4];
            for (index = 0; index < 4; index++) {
                dst[index] =   s->picture_ptr->data[index]
                             + s->picture_ptr->linesize[index]*i;
            }
            for (j = 0; j < w; j++) {
                int k = dst[3][j];
                int r = (255 - dst[0][j]) * k;
                int g = (128 - dst[1][j]) * k;
                int b = (128 - dst[2][j]) * k;
                dst[0][j] = r * 257 >> 16;
                dst[1][j] = (g * 257 >> 16) + 128;
                dst[2][j] = (b * 257 >> 16) + 128;
            }
            memset(dst[3], 255, w);
        }
    }

    if (s->stereo3d) {
        AVStereo3D *stereo = av_stereo3d_create_side_data(frame);
        if (stereo) {
            stereo->type  = s->stereo3d->type;
            stereo->flags = s->stereo3d->flags;
        }
        av_freep(&s->stereo3d);
    }

    if (s->gain_map) {
        AVFrameSideData *sd;
        ret = ff_frame_new_side_data(avctx, frame, AV_FRAME_DATA_GAIN_MAP_PARAMS, s->gain_map_size, &sd);
        if (ret < 0)
            return ret;

        if (sd)
            memcpy(sd->data, s->gain_map, s->gain_map_size);
        av_freep(&s->gain_map);
        s->gain_map_size = 0;
    }

    if (s->iccnum != 0 && s->iccnum == s->iccread) {
        AVFrameSideData *sd;
        size_t offset = 0;
        int total_size = 0;

        /* Sum size of all parts. */
        for (int i = 0; i < s->iccnum; i++)
            total_size += s->iccentries[i].length;

        ret = ff_frame_new_side_data(avctx, frame, AV_FRAME_DATA_ICC_PROFILE, total_size, &sd);
        if (ret < 0) {
            av_log(avctx, AV_LOG_ERROR, "Could not allocate frame side data\n");
            return ret;
        }

        if (sd) {
            /* Reassemble the parts, which are now in-order. */
            for (int i = 0; i < s->iccnum; i++) {
                memcpy(sd->data + offset, s->iccentries[i].data, s->iccentries[i].length);
                offset += s->iccentries[i].length;
            }
        }
    }

    if (s->exif_metadata.entries) {
        ret = ff_decode_exif_attach_ifd(avctx, frame, &s->exif_metadata);
        av_exif_free(&s->exif_metadata);
        if (ret < 0)
            av_log(avctx, AV_LOG_WARNING, "couldn't attach EXIF metadata\n");
    }

the_end_no_picture:
    av_log(avctx, AV_LOG_DEBUG, "decode frame unused %td bytes\n",
           buf_end - buf_ptr);
    return buf_ptr - buf;
}

int ff_mjpeg_decode_frame(AVCodecContext *avctx, AVFrame *frame, int *got_frame,
                          AVPacket *avpkt)
{
    return ff_mjpeg_decode_frame_from_buf(avctx, frame, got_frame,
                                          avpkt, avpkt->data, avpkt->size);
}


/* mxpeg may call the following function (with a blank MJpegDecodeContext)
 * even without having called ff_mjpeg_decode_init(). */
av_cold int ff_mjpeg_decode_end(AVCodecContext *avctx)
{
    MJpegDecodeContext *s = avctx->priv_data;
    int i, j;

    if (s->interlaced && s->bottom_field == !s->interlace_polarity && s->got_picture && !avctx->frame_num) {
        av_log(avctx, AV_LOG_INFO, "Single field\n");
    }

    av_refstruct_unref(&s->hwaccel_picture_private);
    av_frame_free(&s->picture);
    s->picture_ptr = NULL;

    av_frame_free(&s->smv_frame);

    av_freep(&s->buffer);
    av_freep(&s->stereo3d);
    av_freep(&s->ljpeg_buffer);
    s->ljpeg_buffer_size = 0;
    av_freep(&s->ljpeg_diff_buf);
    s->ljpeg_diff_buf_size = 0;
    if (s->slice_bufs) {
        for (i = 0; i < s->nb_slice_bufs; i++)
            av_freep(&s->slice_bufs[i]);
        av_freep(&s->slice_bufs);
    }
    av_freep(&s->slice_buf_sizes);
    s->nb_slice_bufs = 0;
    av_freep(&s->gain_map);
    s->gain_map_size = 0;

    for (i = 0; i < 3; i++) {
        for (j = 0; j < 4; j++)
            ff_vlc_free(&s->vlcs[i][j]);
    }
    for (i = 0; i < MAX_COMPONENTS; i++) {
        av_freep(&s->blocks[i]);
        av_freep(&s->last_nnz[i]);
    }
    av_exif_free(&s->exif_metadata);

    reset_icc_profile(s);

    av_freep(&s->jls_state);

    return 0;
}

static av_cold void decode_flush(AVCodecContext *avctx)
{
    MJpegDecodeContext *s = avctx->priv_data;
    s->got_picture = 0;

    av_refstruct_unref(&s->hwaccel_picture_private);

    s->smv_next_frame = 0;
    av_frame_unref(s->smv_frame);
}

#if CONFIG_MJPEG_DECODER
#if FF_API_MJPEG_EXTERN_HUFF
#define OFFSET(x) offsetof(MJpegDecodeContext, x)
#define VD AV_OPT_FLAG_VIDEO_PARAM | AV_OPT_FLAG_DECODING_PARAM
static const AVOption options[] = {
    { "extern_huff", "Use external huffman table.",
      OFFSET(extern_huff), AV_OPT_TYPE_BOOL, { .i64 = 0 }, 0, 1, VD | AV_OPT_FLAG_DEPRECATED },
    { NULL },
};
#endif

static const AVClass mjpegdec_class = {
    .class_name = "MJPEG decoder",
    .item_name  = av_default_item_name,
#if FF_API_MJPEG_EXTERN_HUFF
    .option     = options,
#endif
    .version    = LIBAVUTIL_VERSION_INT,
};

const FFCodec ff_mjpeg_decoder = {
    .p.name         = "mjpeg",
    CODEC_LONG_NAME("MJPEG (Motion JPEG)"),
    .p.type         = AVMEDIA_TYPE_VIDEO,
    .p.id           = AV_CODEC_ID_MJPEG,
    .priv_data_size = sizeof(MJpegDecodeContext),
    .init           = ff_mjpeg_decode_init,
    .close          = ff_mjpeg_decode_end,
    FF_CODEC_DECODE_CB(ff_mjpeg_decode_frame),
    .flush          = decode_flush,
    .p.capabilities = AV_CODEC_CAP_DR1 | AV_CODEC_CAP_SLICE_THREADS,
    .p.max_lowres   = 3,
    .p.priv_class   = &mjpegdec_class,
    .p.profiles     = NULL_IF_CONFIG_SMALL(ff_mjpeg_profiles),
    .caps_internal  = FF_CODEC_CAP_INIT_CLEANUP |
                      FF_CODEC_CAP_SKIP_FRAME_FILL_PARAM |
                      FF_CODEC_CAP_ICC_PROFILES,
    .hw_configs     = (const AVCodecHWConfigInternal *const []) {
#if CONFIG_MJPEG_NVDEC_HWACCEL
                        HWACCEL_NVDEC(mjpeg),
#endif
#if CONFIG_MJPEG_VAAPI_HWACCEL
                        HWACCEL_VAAPI(mjpeg),
#endif
                        NULL
                    },
};
#endif
#if CONFIG_THP_DECODER
const FFCodec ff_thp_decoder = {
    .p.name         = "thp",
    CODEC_LONG_NAME("Nintendo Gamecube THP video"),
    .p.type         = AVMEDIA_TYPE_VIDEO,
    .p.id           = AV_CODEC_ID_THP,
    .priv_data_size = sizeof(MJpegDecodeContext),
    .init           = ff_mjpeg_decode_init,
    .close          = ff_mjpeg_decode_end,
    FF_CODEC_DECODE_CB(ff_mjpeg_decode_frame),
    .flush          = decode_flush,
    .p.capabilities = AV_CODEC_CAP_DR1,
    .p.max_lowres   = 3,
    .caps_internal  = FF_CODEC_CAP_INIT_CLEANUP,
};
#endif

#if CONFIG_SMVJPEG_DECODER
// SMV JPEG just stacks several output frames into one JPEG picture
// we handle that by setting up the cropping parameters appropriately
static void smv_process_frame(AVCodecContext *avctx, AVFrame *frame)
{
    MJpegDecodeContext *s = avctx->priv_data;

    av_assert0((s->smv_next_frame + 1) * avctx->height <= avctx->coded_height);

    frame->width       = avctx->coded_width;
    frame->height      = avctx->coded_height;
    frame->crop_top    = FFMIN(s->smv_next_frame * avctx->height, frame->height);
    frame->crop_bottom = frame->height - (s->smv_next_frame + 1) * avctx->height;

    if (s->smv_frame->pts != AV_NOPTS_VALUE)
        s->smv_frame->pts += s->smv_frame->duration;
    s->smv_next_frame = (s->smv_next_frame + 1) % s->smv_frames_per_jpeg;

    if (s->smv_next_frame == 0)
        av_frame_unref(s->smv_frame);
}

static int smvjpeg_receive_frame(AVCodecContext *avctx, AVFrame *frame)
{
    MJpegDecodeContext *s = avctx->priv_data;
    AVPacket *const pkt = avctx->internal->in_pkt;
    int got_frame = 0;
    int ret;

    if (s->smv_next_frame > 0)
        goto return_frame;

    ret = ff_decode_get_packet(avctx, pkt);
    if (ret < 0)
        return ret;

    av_frame_unref(s->smv_frame);

    ret = ff_mjpeg_decode_frame(avctx, s->smv_frame, &got_frame, pkt);
    s->smv_frame->pkt_dts = pkt->dts;
    av_packet_unref(pkt);
    if (ret < 0)
        return ret;

    if (!got_frame)
        return AVERROR(EAGAIN);

    // packet duration covers all the frames in the packet
    s->smv_frame->duration /= s->smv_frames_per_jpeg;

return_frame:
    av_assert0(s->smv_frame->buf[0]);
    ret = av_frame_ref(frame, s->smv_frame);
    if (ret < 0)
        return ret;

    smv_process_frame(avctx, frame);
    return 0;
}

const FFCodec ff_smvjpeg_decoder = {
    .p.name         = "smvjpeg",
    CODEC_LONG_NAME("SMV JPEG"),
    .p.type         = AVMEDIA_TYPE_VIDEO,
    .p.id           = AV_CODEC_ID_SMVJPEG,
    .priv_data_size = sizeof(MJpegDecodeContext),
    .init           = ff_mjpeg_decode_init,
    .close          = ff_mjpeg_decode_end,
    FF_CODEC_RECEIVE_FRAME_CB(smvjpeg_receive_frame),
    .flush          = decode_flush,
    .p.capabilities = AV_CODEC_CAP_DR1,
    .caps_internal  = FF_CODEC_CAP_EXPORTS_CROPPING |
                      FF_CODEC_CAP_INIT_CLEANUP,
};
#endif
