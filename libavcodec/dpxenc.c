/*
 * DPX (.dpx) image encoder
 * Copyright (c) 2011 Peter Ross <pross@xvid.org>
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

#include "libavutil/attributes.h"
#include "libavutil/common.h"
#include "libavutil/intreadwrite.h"
#include "libavutil/imgutils.h"
#include "avcodec.h"
#include "codec_internal.h"
#include "encode.h"
#include "version.h"
#include "dpx.h"
#include "dpxdsp.h"

typedef struct DPXContext {
    int big_endian;
    int bits_per_component;
    int num_components;
    int descriptor;
    int planar;
    DPXDSPContext dsp;
} DPXContext;

static av_cold int encode_init(AVCodecContext *avctx)
{
    DPXContext *s = avctx->priv_data;
    const AVPixFmtDescriptor *desc = av_pix_fmt_desc_get(avctx->pix_fmt);

    s->big_endian         = !!(desc->flags & AV_PIX_FMT_FLAG_BE);
    s->bits_per_component = desc->comp[0].depth;
    s->num_components     = desc->nb_components;
    s->descriptor         = (desc->flags & AV_PIX_FMT_FLAG_ALPHA) ? 51 : 50;
    s->planar             = !!(desc->flags & AV_PIX_FMT_FLAG_PLANAR);

    switch (avctx->pix_fmt) {
    case AV_PIX_FMT_ABGR:
        s->descriptor = 52;
        break;
    case AV_PIX_FMT_GRAY16BE:
    case AV_PIX_FMT_GRAY16LE:
    case AV_PIX_FMT_GRAY8:
        s->descriptor = 6;
        break;
    case AV_PIX_FMT_GBRP10BE:
    case AV_PIX_FMT_GBRP10LE:
    case AV_PIX_FMT_GBRP12BE:
    case AV_PIX_FMT_GBRP12LE:
    case AV_PIX_FMT_RGB24:
    case AV_PIX_FMT_RGBA64BE:
    case AV_PIX_FMT_RGBA64LE:
    case AV_PIX_FMT_RGBA:
        break;
    case AV_PIX_FMT_RGB48LE:
    case AV_PIX_FMT_RGB48BE:
        if (avctx->bits_per_raw_sample == 10) {
            s->bits_per_component = 10;
        } else if (avctx->bits_per_raw_sample && avctx->bits_per_raw_sample != 16) {
            av_log(avctx, AV_LOG_ERROR, "Unsupported bit depth: %d\n", avctx->bits_per_raw_sample);
            return AVERROR(EINVAL);
        }
        break;
    }

    ff_dpxdsp_init(&s->dsp);

    return 0;
}

static av_always_inline void write16_internal(int big_endian, void *p, int value)
{
    if (big_endian) AV_WB16(p, value);
    else            AV_WL16(p, value);
}

static av_always_inline void write32_internal(int big_endian, void *p, int value)
{
    if (big_endian) AV_WB32(p, value);
    else            AV_WL32(p, value);
}

#define write16(p, value) write16_internal(s->big_endian, p, value)
#define write32(p, value) write32_internal(s->big_endian, p, value)

typedef struct DPXEncSliceArg {
    const AVFrame *frame;
    uint8_t *dst;
    int len;
    int need_align;
    int nb_jobs;
} DPXEncSliceArg;

static void encode_slice_rows(AVCodecContext *avctx, const DPXEncSliceArg *sa,
                              int y_start, int y_end)
{
    DPXContext *s = avctx->priv_data;
    const AVFrame *pic = sa->frame;
    const int width = avctx->width;

    switch (s->bits_per_component) {
    case 8:
    case 16: {
        const ptrdiff_t dst_stride = sa->len + sa->need_align;
        for (int y = y_start; y < y_end; y++) {
            uint8_t *dst = sa->dst + (ptrdiff_t)y * dst_stride;
            const uint8_t *src = pic->data[0] + (ptrdiff_t)y * pic->linesize[0];
            memcpy(dst, src, sa->len);
            if (sa->need_align)
                memset(dst + sa->len, 0, sa->need_align);
        }
        break;
    }
    case 10: {
        const ptrdiff_t dst_stride = (ptrdiff_t)width * 4;
        if (s->planar) {
            void (*pack_fn)(uint8_t *, const uint16_t *, const uint16_t *,
                            const uint16_t *, int) =
                s->big_endian ? s->dsp.pack_gbrp10_be : s->dsp.pack_gbrp10_le;
            for (int y = y_start; y < y_end; y++) {
                uint8_t *dst = sa->dst + (ptrdiff_t)y * dst_stride;
                const uint16_t *src_g = (const uint16_t *)(pic->data[0] + (ptrdiff_t)y * pic->linesize[0]);
                const uint16_t *src_b = (const uint16_t *)(pic->data[1] + (ptrdiff_t)y * pic->linesize[1]);
                const uint16_t *src_r = (const uint16_t *)(pic->data[2] + (ptrdiff_t)y * pic->linesize[2]);
                pack_fn(dst, src_g, src_b, src_r, width);
            }
        } else {
            void (*pack_fn)(uint8_t *, const uint8_t *, int) =
                s->big_endian ? s->dsp.pack_rgb48_10bit_be : s->dsp.pack_rgb48_10bit_le;
            for (int y = y_start; y < y_end; y++) {
                uint8_t *dst = sa->dst + (ptrdiff_t)y * dst_stride;
                const uint8_t *src = pic->data[0] + (ptrdiff_t)y * pic->linesize[0];
                pack_fn(dst, src, width);
            }
        }
        break;
    }
    case 12: {
        const ptrdiff_t dst_stride = sa->len + sa->need_align;
        void (*pack_fn)(uint8_t *, const uint16_t *, const uint16_t *,
                        const uint16_t *, int) =
            s->big_endian ? s->dsp.pack_gbrp12_be : s->dsp.pack_gbrp12_le;
        for (int y = y_start; y < y_end; y++) {
            uint8_t *dst = sa->dst + (ptrdiff_t)y * dst_stride;
            const uint16_t *src_g = (const uint16_t *)(pic->data[0] + (ptrdiff_t)y * pic->linesize[0]);
            const uint16_t *src_b = (const uint16_t *)(pic->data[1] + (ptrdiff_t)y * pic->linesize[1]);
            const uint16_t *src_r = (const uint16_t *)(pic->data[2] + (ptrdiff_t)y * pic->linesize[2]);
            pack_fn(dst, src_g, src_b, src_r, width);
            if (sa->need_align)
                memset(dst + sa->len, 0, sa->need_align);
        }
        break;
    }
    }
}

static int dpx_encode_slice(AVCodecContext *avctx, void *arg,
                            int jobnr, int threadnr)
{
    const DPXEncSliceArg *sa = arg;
    const int height  = avctx->height;
    const int y_start = (jobnr * height) / sa->nb_jobs;
    const int y_end   = ((jobnr + 1) * height) / sa->nb_jobs;

    if (y_start < y_end)
        encode_slice_rows(avctx, sa, y_start, y_end);
    return 0;
}

static int encode_frame(AVCodecContext *avctx, AVPacket *pkt,
                        const AVFrame *frame, int *got_packet)
{
    DPXContext *s = avctx->priv_data;
    int size, ret, need_align = 0, len = 0;
    uint8_t *buf;
    int color_trc, color_spec;

#define HEADER_SIZE 1664  /* DPX Generic header */
    if (s->bits_per_component == 10)
        size = avctx->height * avctx->width * 4;
    else if (s->bits_per_component == 12) {
        // 3 components, 12 bits put on 16 bits
        len  = avctx->width*6;
        size = FFALIGN(len, 4);
        need_align = size - len;
        size *= avctx->height;
    } else {
        // N components, M bits
        len = avctx->width * s->num_components * s->bits_per_component >> 3;
        size = FFALIGN(len, 4);
        need_align = size - len;
        size *= avctx->height;
    }
    if ((ret = ff_get_encode_buffer(avctx, pkt, size + HEADER_SIZE, 0)) < 0)
        return ret;
    buf = pkt->data;

    memset(buf, 0, HEADER_SIZE);

    /* File information header */
    write32(buf,       MKBETAG('S','D','P','X'));
    write32(buf +   4, HEADER_SIZE);
    memcpy (buf +   8, "V1.0", 4);
    write32(buf +  20, 1); /* new image */
    write32(buf +  24, HEADER_SIZE);
    if (!(avctx->flags & AV_CODEC_FLAG_BITEXACT))
        memcpy (buf + 160, LIBAVCODEC_IDENT, FFMIN(sizeof(LIBAVCODEC_IDENT), 100));
    write32(buf + 660, 0xFFFFFFFF); /* unencrypted */

    /* Image information header */
    write16(buf + 768, 0); /* orientation; left to right, top to bottom */
    write16(buf + 770, 1); /* number of elements */
    write32(buf + 772, avctx->width);
    write32(buf + 776, avctx->height);
    buf[800] = s->descriptor;

    switch (avctx->color_trc) {
    case AVCOL_TRC_BT709:
        color_trc = DPX_TRC_ITU_R_709_4;
        break;
    default:
        av_log(avctx, AV_LOG_WARNING, "unsupported color transfer\n");
        av_fallthrough;
    case AVCOL_TRC_UNSPECIFIED:
        color_trc = DPX_TRC_UNSPECIFIED_VIDEO;
        break;
    case AVCOL_TRC_GAMMA28:
        color_trc = DPX_TRC_ITU_R_624_4_PAL;
        break;
    case AVCOL_TRC_SMPTE170M:
        color_trc = DPX_TRC_SMPTE_170;
        break;
    case AVCOL_TRC_LINEAR:
        color_trc = DPX_TRC_LINEAR;
        break;
    }
    buf[801] = color_trc;

    switch (avctx->color_primaries) {
    case AVCOL_PRI_BT709:
        color_spec = DPX_COL_SPEC_ITU_R_709_4;
        break;
    default:
        av_log(avctx, AV_LOG_WARNING, "unsupported colorimetric specification\n");
        av_fallthrough;
    case AVCOL_PRI_UNSPECIFIED:
        color_spec = DPX_COL_SPEC_UNSPECIFIED_VIDEO;
        break;
    case AVCOL_PRI_BT470BG:
        color_spec = DPX_COL_SPEC_ITU_R_624_4_PAL;
        break;
    case AVCOL_PRI_SMPTE170M:
        color_spec = DPX_COL_SPEC_SMPTE_170;
        break;
    }
    buf[802] = color_spec;

    buf[803] = s->bits_per_component;
    write16(buf + 804, (s->bits_per_component == 10 || s->bits_per_component == 12) ?
                       1 : 0); /* packing method */
    write32(buf + 808, HEADER_SIZE); /* data offset */

    /* Image source information header */
    write32(buf + 1628, avctx->sample_aspect_ratio.num);
    write32(buf + 1632, avctx->sample_aspect_ratio.den);

    switch (s->bits_per_component) {
    case 8:
    case 10:
    case 12:
    case 16: {
        DPXEncSliceArg sa = {
            .frame      = frame,
            .dst        = buf + HEADER_SIZE,
            .len        = len,
            .need_align = need_align,
            .nb_jobs    = 1,
        };
        if ((avctx->active_thread_type & FF_THREAD_SLICE) &&
            avctx->thread_count > 1 && avctx->height > 1) {
            sa.nb_jobs = FFMIN(avctx->height, avctx->thread_count * 2);
            avctx->execute2(avctx, dpx_encode_slice, &sa, NULL, sa.nb_jobs);
        } else {
            encode_slice_rows(avctx, &sa, 0, avctx->height);
        }
        break;
    }
    default:
        av_log(avctx, AV_LOG_ERROR, "Unsupported bit depth: %d\n", s->bits_per_component);
        return -1;
    }

    size += HEADER_SIZE;

    write32(buf + 16, size); /* file size */

    *got_packet = 1;

    return 0;
}

const FFCodec ff_dpx_encoder = {
    .p.name         = "dpx",
    CODEC_LONG_NAME("DPX (Digital Picture Exchange) image"),
    .p.type         = AVMEDIA_TYPE_VIDEO,
    .p.id           = AV_CODEC_ID_DPX,
    .p.capabilities = AV_CODEC_CAP_DR1 | AV_CODEC_CAP_SLICE_THREADS,
    .priv_data_size = sizeof(DPXContext),
    .init           = encode_init,
    FF_CODEC_ENCODE_CB(encode_frame),
    CODEC_PIXFMTS(AV_PIX_FMT_GRAY8,
                  AV_PIX_FMT_RGB24,    AV_PIX_FMT_RGBA, AV_PIX_FMT_ABGR,
                  AV_PIX_FMT_GRAY16LE, AV_PIX_FMT_GRAY16BE,
                  AV_PIX_FMT_RGB48LE,  AV_PIX_FMT_RGB48BE,
                  AV_PIX_FMT_RGBA64LE, AV_PIX_FMT_RGBA64BE,
                  AV_PIX_FMT_GBRP10LE, AV_PIX_FMT_GBRP10BE,
                  AV_PIX_FMT_GBRP12LE, AV_PIX_FMT_GBRP12BE),
};
