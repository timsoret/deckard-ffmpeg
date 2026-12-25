/*
 * Copyright (c) 2021 Paul B Mahol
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
 * OpenEXR encoder
 */

#include <float.h>
#include <string.h>
#include <zlib.h>

#include "libavutil/avassert.h"
#include "libavutil/bswap.h"
#include "libavutil/intfloat.h"
#include "libavutil/intreadwrite.h"
#include "libavutil/mem.h"
#include "libavutil/opt.h"
#include "libavutil/imgutils.h"
#include "avcodec.h"
#include "bytestream.h"
#include "codec_internal.h"
#include "encode.h"
#include "exrdsp.h"

enum ExrCompr {
    EXR_RAW,
    EXR_RLE,
    EXR_ZIP1,
    EXR_ZIP16,
    EXR_NBCOMPR,
};

enum ExrPixelType {
    EXR_UINT,
    EXR_HALF,
    EXR_FLOAT,
    EXR_UNKNOWN,
};

static const char abgr_chlist[4] = { 'A', 'B', 'G', 'R' };
static const char bgr_chlist[4] = { 'B', 'G', 'R', 'A' };
static const char y_chlist[4] = { 'Y' };
static const uint8_t gbra_order[4] = { 3, 1, 0, 2 };
static const uint8_t gbr_order[4] = { 1, 0, 2, 0 };
static const uint8_t y_order[4] = { 0 };

typedef struct EXRScanlineData {
    uint8_t *compressed_data;
    unsigned int compressed_size;

    int64_t actual_size;
    int ret;
} EXRScanlineData;

typedef struct EXRThreadData {
    uint8_t *uncompressed_data;
    unsigned int uncompressed_size;

    uint8_t *tmp;
    unsigned int tmp_size;

    z_stream zstream;
    int zstream_init;
} EXRThreadData;

typedef struct EXRRawSliceCtx {
    const AVFrame *frame;
    uint8_t *data_start;
    int64_t line_stride;
    int64_t line_payload;
} EXRRawSliceCtx;

typedef struct EXRContext {
    const AVClass *class;

    int compression;
    int compression_level;
    int pixel_type;
    int planes;
    int nb_scanlines;
    int scanline_height;
    int nb_threads;
    float gamma;
    const char *ch_names;
    const uint8_t *ch_order;
    PutByteContext pb;

    EXRScanlineData *scanline;
    EXRThreadData *thread_data;

    ExrDSPContext dsp;
} EXRContext;

static av_cold int encode_init(AVCodecContext *avctx)
{
    EXRContext *s = avctx->priv_data;

    ff_exrdsp_init(&s->dsp);

    if (avctx->compression_level == FF_COMPRESSION_DEFAULT)
        s->compression_level = Z_DEFAULT_COMPRESSION;
    else
        s->compression_level = av_clip(avctx->compression_level, 0, 9);

    switch (avctx->pix_fmt) {
    case AV_PIX_FMT_GBRPF32:
        s->planes = 3;
        s->ch_names = bgr_chlist;
        s->ch_order = gbr_order;
        break;
    case AV_PIX_FMT_GBRAPF32:
        s->planes = 4;
        s->ch_names = abgr_chlist;
        s->ch_order = gbra_order;
        break;
    case AV_PIX_FMT_GRAYF32:
        s->planes = 1;
        s->ch_names = y_chlist;
        s->ch_order = y_order;
        break;
    default:
        av_assert0(0);
    }

    switch (s->compression) {
    case EXR_RAW:
    case EXR_RLE:
    case EXR_ZIP1:
        s->scanline_height = 1;
        s->nb_scanlines = avctx->height;
        break;
    case EXR_ZIP16:
        s->scanline_height = 16;
        s->nb_scanlines = (avctx->height + s->scanline_height - 1) / s->scanline_height;
        break;
    default:
        av_assert0(0);
    }

    s->nb_threads = FFMAX(avctx->thread_count, 1);

    if (s->compression != EXR_RAW) {
        s->scanline = av_calloc(s->nb_scanlines, sizeof(*s->scanline));
        if (!s->scanline)
            return AVERROR(ENOMEM);

        s->thread_data = av_calloc(s->nb_threads, sizeof(*s->thread_data));
        if (!s->thread_data) {
            av_freep(&s->scanline);
            return AVERROR(ENOMEM);
        }
    }

    return 0;
}

static av_cold int encode_close(AVCodecContext *avctx)
{
    EXRContext *s = avctx->priv_data;

    if (s->scanline) {
        for (int y = 0; y < s->nb_scanlines; y++)
            av_freep(&s->scanline[y].compressed_data);
        av_freep(&s->scanline);
    }

    if (s->thread_data) {
        for (int i = 0; i < s->nb_threads; i++) {
            EXRThreadData *td = &s->thread_data[i];

            av_freep(&td->tmp);
            av_freep(&td->uncompressed_data);
            if (td->zstream_init) {
                deflateEnd(&td->zstream);
                td->zstream_init = 0;
            }
        }
        av_freep(&s->thread_data);
    }

    return 0;
}

static inline void convert_half_row(const EXRContext *s, uint8_t *dst_bytes,
                                    const uint8_t *src_bytes, int width)
{
    uint16_t *dst = (uint16_t *)dst_bytes;
    s->dsp.float_to_half(dst, (const float *)src_bytes, width);
#if HAVE_BIGENDIAN
    for (int x = 0; x < width; x++)
        AV_WL16(dst_bytes + x * 2, dst[x]);
#endif
}

static int encode_scanline_rle_slice(AVCodecContext *avctx, void *arg,
                                     int y, int threadnr)
{
    EXRContext *s = avctx->priv_data;
    const AVFrame *frame = arg;
    EXRScanlineData *scanline = &s->scanline[y];
    EXRThreadData *td = &s->thread_data[threadnr];
    const int64_t element_size = s->pixel_type == EXR_HALF ? 2LL : 4LL;
    const int64_t tmp_size = element_size * s->planes * frame->width;

    av_fast_padded_malloc(&td->uncompressed_data, &td->uncompressed_size, tmp_size);
    if (!td->uncompressed_data) {
        scanline->ret = AVERROR(ENOMEM);
        return scanline->ret;
    }

    av_fast_padded_malloc(&td->tmp, &td->tmp_size, tmp_size);
    if (!td->tmp) {
        scanline->ret = AVERROR(ENOMEM);
        return scanline->ret;
    }

    av_fast_padded_malloc(&scanline->compressed_data, &scanline->compressed_size, tmp_size);
    if (!scanline->compressed_data) {
        scanline->ret = AVERROR(ENOMEM);
        return scanline->ret;
    }

    switch (s->pixel_type) {
    case EXR_FLOAT:
        for (int p = 0; p < s->planes; p++) {
            int ch = s->ch_order[p];
            memcpy(td->uncompressed_data + (ptrdiff_t)frame->width * 4 * p,
                   frame->data[ch] + (ptrdiff_t)y * frame->linesize[ch],
                   (size_t)frame->width * 4);
        }
        break;
    case EXR_HALF:
        for (int p = 0; p < s->planes; p++) {
            int ch = s->ch_order[p];
            convert_half_row(s,
                             td->uncompressed_data + (ptrdiff_t)frame->width * 2 * p,
                             frame->data[ch] + (ptrdiff_t)y * frame->linesize[ch],
                             frame->width);
        }
        break;
    }

    s->dsp.reorder_and_predict(td->tmp, td->uncompressed_data, tmp_size);
    scanline->actual_size = s->dsp.rle_compress(scanline->compressed_data,
                                                tmp_size - 1,
                                                td->tmp, tmp_size);

    if (scanline->actual_size <= 0 || scanline->actual_size >= tmp_size) {
        memcpy(scanline->compressed_data, td->uncompressed_data, tmp_size);
        scanline->actual_size = tmp_size;
    }

    scanline->ret = 0;
    return 0;
}

static int encode_scanline_rle(AVCodecContext *avctx, const AVFrame *frame)
{
    EXRContext *s = avctx->priv_data;

    avctx->execute2(avctx, encode_scanline_rle_slice, (void *)frame, NULL, s->nb_scanlines);

    for (int y = 0; y < s->nb_scanlines; y++)
        if (s->scanline[y].ret < 0)
            return s->scanline[y].ret;

    return 0;
}

static int encode_scanline_zip_slice(AVCodecContext *avctx, void *arg,
                                     int y, int threadnr)
{
    EXRContext *s = avctx->priv_data;
    const AVFrame *frame = arg;
    EXRScanlineData *scanline = &s->scanline[y];
    EXRThreadData *td = &s->thread_data[threadnr];
    const int64_t element_size = s->pixel_type == EXR_HALF ? 2LL : 4LL;
    const int scanline_height = FFMIN(s->scanline_height, frame->height - y * s->scanline_height);
    const int64_t tmp_size = element_size * s->planes * frame->width * scanline_height;
    int zret;

    av_fast_padded_malloc(&td->uncompressed_data, &td->uncompressed_size, tmp_size);
    if (!td->uncompressed_data) {
        scanline->ret = AVERROR(ENOMEM);
        return scanline->ret;
    }

    av_fast_padded_malloc(&td->tmp, &td->tmp_size, tmp_size);
    if (!td->tmp) {
        scanline->ret = AVERROR(ENOMEM);
        return scanline->ret;
    }

    av_fast_padded_malloc(&scanline->compressed_data, &scanline->compressed_size, tmp_size);
    if (!scanline->compressed_data) {
        scanline->ret = AVERROR(ENOMEM);
        return scanline->ret;
    }

    if (!td->zstream_init) {
        memset(&td->zstream, 0, sizeof(td->zstream));
        if (deflateInit(&td->zstream, s->compression_level) != Z_OK) {
            scanline->ret = AVERROR(ENOMEM);
            return scanline->ret;
        }
        td->zstream_init = 1;
    } else if (deflateReset(&td->zstream) != Z_OK) {
        scanline->ret = AVERROR_EXTERNAL;
        return scanline->ret;
    }

    switch (s->pixel_type) {
    case EXR_FLOAT:
        for (int l = 0; l < scanline_height; l++) {
            const ptrdiff_t scanline_size = (ptrdiff_t)frame->width * 4 * s->planes;

            for (int p = 0; p < s->planes; p++) {
                int ch = s->ch_order[p];
                memcpy(td->uncompressed_data + scanline_size * l + (ptrdiff_t)p * frame->width * 4,
                       frame->data[ch] + (ptrdiff_t)(y * s->scanline_height + l) * frame->linesize[ch],
                       (size_t)frame->width * 4);
            }
        }
        break;
    case EXR_HALF:
        for (int l = 0; l < scanline_height; l++) {
            const ptrdiff_t scanline_size = (ptrdiff_t)frame->width * 2 * s->planes;

            for (int p = 0; p < s->planes; p++) {
                int ch = s->ch_order[p];
                convert_half_row(s,
                                 td->uncompressed_data + scanline_size * l + (ptrdiff_t)p * frame->width * 2,
                                 frame->data[ch] + (ptrdiff_t)(y * s->scanline_height + l) * frame->linesize[ch],
                                 frame->width);
            }
        }
        break;
    }

    s->dsp.reorder_and_predict(td->tmp, td->uncompressed_data, tmp_size);

    td->zstream.next_in   = (Bytef *)td->tmp;
    td->zstream.avail_in  = (uInt)tmp_size;
    td->zstream.next_out  = scanline->compressed_data;
    td->zstream.avail_out = (uInt)tmp_size;

    zret = deflate(&td->zstream, Z_FINISH);
    if (zret == Z_STREAM_END && (int64_t)td->zstream.total_out < tmp_size) {
        scanline->actual_size = td->zstream.total_out;
    } else {
        memcpy(scanline->compressed_data, td->uncompressed_data, tmp_size);
        scanline->actual_size = tmp_size;
    }

    scanline->ret = 0;
    return 0;
}

static int encode_scanline_zip(AVCodecContext *avctx, const AVFrame *frame)
{
    EXRContext *s = avctx->priv_data;

    avctx->execute2(avctx, encode_scanline_zip_slice, (void *)frame, NULL, s->nb_scanlines);

    for (int y = 0; y < s->nb_scanlines; y++)
        if (s->scanline[y].ret < 0)
            return s->scanline[y].ret;

    return 0;
}

static int encode_scanline_raw_slice(AVCodecContext *avctx, void *arg,
                                     int y, int threadnr)
{
    EXRContext *s = avctx->priv_data;
    const EXRRawSliceCtx *raw = arg;
    const AVFrame *frame = raw->frame;
    uint8_t *dst = raw->data_start + (int64_t)y * raw->line_stride;

    AV_WL32(dst,     y);
    AV_WL32(dst + 4, (uint32_t)raw->line_payload);
    dst += 8;

    if (s->pixel_type == EXR_FLOAT) {
        for (int p = 0; p < s->planes; p++) {
            int ch = s->ch_order[p];
            memcpy(dst + (ptrdiff_t)p * avctx->width * 4,
                   frame->data[ch] + (ptrdiff_t)y * frame->linesize[ch],
                   (size_t)avctx->width * 4);
        }
    } else {
        for (int p = 0; p < s->planes; p++) {
            int ch = s->ch_order[p];
            convert_half_row(s,
                             dst + (ptrdiff_t)p * avctx->width * 2,
                             frame->data[ch] + (ptrdiff_t)y * frame->linesize[ch],
                             avctx->width);
        }
    }

    return 0;
}

static int encode_frame(AVCodecContext *avctx, AVPacket *pkt,
                        const AVFrame *frame, int *got_packet)
{
    EXRContext *s = avctx->priv_data;
    PutByteContext *pb = &s->pb;
    int64_t offset;
    int ret;
    int64_t out_size = 2048LL + avctx->height * 16LL +
                      av_image_get_buffer_size(avctx->pix_fmt,
                                               avctx->width,
                                               avctx->height, 64) * 3LL / 2;

    if ((ret = ff_get_encode_buffer(avctx, pkt, out_size, 0)) < 0)
        return ret;

    bytestream2_init_writer(pb, pkt->data, pkt->size);

    bytestream2_put_le32(pb, 20000630);
    bytestream2_put_byte(pb, 2);
    bytestream2_put_le24(pb, 0);
    bytestream2_put_buffer(pb, "channels\0chlist\0", 16);
    bytestream2_put_le32(pb, s->planes * 18 + 1);

    for (int p = 0; p < s->planes; p++) {
        bytestream2_put_byte(pb, s->ch_names[p]);
        bytestream2_put_byte(pb, 0);
        bytestream2_put_le32(pb, s->pixel_type);
        bytestream2_put_le32(pb, 0);
        bytestream2_put_le32(pb, 1);
        bytestream2_put_le32(pb, 1);
    }
    bytestream2_put_byte(pb, 0);

    bytestream2_put_buffer(pb, "compression\0compression\0", 24);
    bytestream2_put_le32(pb, 1);
    bytestream2_put_byte(pb, s->compression);

    bytestream2_put_buffer(pb, "dataWindow\0box2i\0", 17);
    bytestream2_put_le32(pb, 16);
    bytestream2_put_le32(pb, 0);
    bytestream2_put_le32(pb, 0);
    bytestream2_put_le32(pb, avctx->width - 1);
    bytestream2_put_le32(pb, avctx->height - 1);

    bytestream2_put_buffer(pb, "displayWindow\0box2i\0", 20);
    bytestream2_put_le32(pb, 16);
    bytestream2_put_le32(pb, 0);
    bytestream2_put_le32(pb, 0);
    bytestream2_put_le32(pb, avctx->width - 1);
    bytestream2_put_le32(pb, avctx->height - 1);

    bytestream2_put_buffer(pb, "lineOrder\0lineOrder\0", 20);
    bytestream2_put_le32(pb, 1);
    bytestream2_put_byte(pb, 0);

    bytestream2_put_buffer(pb, "screenWindowCenter\0v2f\0", 23);
    bytestream2_put_le32(pb, 8);
    bytestream2_put_le64(pb, 0);

    bytestream2_put_buffer(pb, "screenWindowWidth\0float\0", 24);
    bytestream2_put_le32(pb, 4);
    bytestream2_put_le32(pb, av_float2int(1.f));

    if (avctx->sample_aspect_ratio.num && avctx->sample_aspect_ratio.den) {
        bytestream2_put_buffer(pb, "pixelAspectRatio\0float\0", 23);
        bytestream2_put_le32(pb, 4);
        bytestream2_put_le32(pb, av_float2int(av_q2d(avctx->sample_aspect_ratio)));
    }

    if (avctx->framerate.num && avctx->framerate.den) {
        bytestream2_put_buffer(pb, "framesPerSecond\0rational\0", 25);
        bytestream2_put_le32(pb, 8);
        bytestream2_put_le32(pb, avctx->framerate.num);
        bytestream2_put_le32(pb, avctx->framerate.den);
    }

    bytestream2_put_buffer(pb, "gamma\0float\0", 12);
    bytestream2_put_le32(pb, 4);
    bytestream2_put_le32(pb, av_float2int(s->gamma));

    bytestream2_put_buffer(pb, "writer\0string\0", 14);
    bytestream2_put_le32(pb, 4);
    bytestream2_put_buffer(pb, "lavc", 4);
    bytestream2_put_byte(pb, 0);

    switch (s->compression) {
    case EXR_RAW:
        /* encoded directly into pkt->data below */
        break;
    case EXR_RLE:
        ret = encode_scanline_rle(avctx, frame);
        break;
    case EXR_ZIP16:
    case EXR_ZIP1:
        ret = encode_scanline_zip(avctx, frame);
        break;
    default:
        av_assert0(0);
    }
    if (ret < 0)
        return ret;

    switch (s->compression) {
    case EXR_RAW: {
        const int64_t element_size = s->pixel_type == EXR_HALF ? 2LL : 4LL;
        const int64_t line_payload = (int64_t)avctx->width * s->planes * element_size;
        const int64_t line_stride  = line_payload + 8;
        const int64_t total_raw    = (int64_t)avctx->height * line_stride;
        EXRRawSliceCtx raw_ctx;

        offset = bytestream2_tell_p(pb) + avctx->height * 8LL;
        for (int y = 0; y < avctx->height; y++) {
            bytestream2_put_le64(pb, offset);
            offset += line_stride;
        }

        if (bytestream2_get_bytes_left_p(pb) < total_raw)
            return AVERROR_BUFFER_TOO_SMALL;

        raw_ctx.frame        = frame;
        raw_ctx.data_start   = pb->buffer;
        raw_ctx.line_stride  = line_stride;
        raw_ctx.line_payload = line_payload;

        avctx->execute2(avctx, encode_scanline_raw_slice, &raw_ctx, NULL, avctx->height);
        bytestream2_skip_p(pb, (unsigned int)total_raw);
        break;
    }
    case EXR_ZIP16:
    case EXR_ZIP1:
    case EXR_RLE:
        offset = bytestream2_tell_p(pb) + s->nb_scanlines * 8LL;

        for (int y = 0; y < s->nb_scanlines; y++) {
            EXRScanlineData *scanline = &s->scanline[y];

            bytestream2_put_le64(pb, offset);
            offset += scanline->actual_size + 8;
        }

        for (int y = 0; y < s->nb_scanlines; y++) {
            EXRScanlineData *scanline = &s->scanline[y];

            bytestream2_put_le32(pb, y * s->scanline_height);
            bytestream2_put_le32(pb, scanline->actual_size);
            bytestream2_put_buffer(pb, scanline->compressed_data,
                                   scanline->actual_size);
        }
        break;
    default:
        av_assert0(0);
    }

    av_shrink_packet(pkt, bytestream2_tell_p(pb));

    *got_packet = 1;

    return 0;
}

#define OFFSET(x) offsetof(EXRContext, x)
#define VE AV_OPT_FLAG_VIDEO_PARAM | AV_OPT_FLAG_ENCODING_PARAM
static const AVOption options[] = {
    { "compression", "set compression type", OFFSET(compression), AV_OPT_TYPE_INT,   {.i64=0}, 0, EXR_NBCOMPR-1, VE, .unit = "compr" },
    { "none",        "none",                 0,                   AV_OPT_TYPE_CONST, {.i64=EXR_RAW}, 0, 0, VE, .unit = "compr" },
    { "rle" ,        "RLE",                  0,                   AV_OPT_TYPE_CONST, {.i64=EXR_RLE}, 0, 0, VE, .unit = "compr" },
    { "zip1",        "ZIP1",                 0,                   AV_OPT_TYPE_CONST, {.i64=EXR_ZIP1}, 0, 0, VE, .unit = "compr" },
    { "zip16",       "ZIP16",                0,                   AV_OPT_TYPE_CONST, {.i64=EXR_ZIP16}, 0, 0, VE, .unit = "compr" },
    { "format", "set pixel type", OFFSET(pixel_type), AV_OPT_TYPE_INT,   {.i64=EXR_FLOAT}, EXR_HALF, EXR_UNKNOWN-1, VE, .unit = "pixel" },
    { "half" ,       NULL,                   0,                   AV_OPT_TYPE_CONST, {.i64=EXR_HALF},  0, 0, VE, .unit = "pixel" },
    { "float",       NULL,                   0,                   AV_OPT_TYPE_CONST, {.i64=EXR_FLOAT}, 0, 0, VE, .unit = "pixel" },
    { "gamma", "set gamma", OFFSET(gamma), AV_OPT_TYPE_FLOAT, {.dbl=1.f}, 0.001, FLT_MAX, VE },
    { NULL},
};

static const AVClass exr_class = {
    .class_name = "exr",
    .item_name  = av_default_item_name,
    .option     = options,
    .version    = LIBAVUTIL_VERSION_INT,
};

const FFCodec ff_exr_encoder = {
    .p.name         = "exr",
    CODEC_LONG_NAME("OpenEXR image"),
    .priv_data_size = sizeof(EXRContext),
    .p.priv_class   = &exr_class,
    .p.type         = AVMEDIA_TYPE_VIDEO,
    .p.id           = AV_CODEC_ID_EXR,
    .p.capabilities = AV_CODEC_CAP_DR1 | AV_CODEC_CAP_FRAME_THREADS |
                      AV_CODEC_CAP_SLICE_THREADS |
                      AV_CODEC_CAP_ENCODER_REORDERED_OPAQUE,
    .init           = encode_init,
    FF_CODEC_ENCODE_CB(encode_frame),
    .close          = encode_close,
    CODEC_PIXFMTS(AV_PIX_FMT_GRAYF32, AV_PIX_FMT_GBRPF32, AV_PIX_FMT_GBRAPF32),
    .alpha_modes    = AVALPHA_MODE_PREMULTIPLIED,
};
