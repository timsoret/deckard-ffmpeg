/*
 * libdav2d AV2 decoder wrapper
 * Copyright (c) 2026 Deckard Player / Deckard FFmpeg contributors
 * Based on libdav1d.c by Ronald S. Bultje and James Almer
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

#include <dav2d/dav2d.h>

#include "libavutil/avassert.h"
#include "libavutil/cpu.h"
#include "libavutil/film_grain_params.h"
#include "libavutil/hdr_dynamic_metadata.h"
#include "libavutil/mastering_display_metadata.h"
#include "libavutil/imgutils.h"
#include "libavutil/opt.h"

#include "avcodec.h"
#include "codec_internal.h"
#include "decode.h"
#include "dovi_rpu.h"
#include "internal.h"
#include "itut35.h"

#define FF_DAV2D_MAX_THREADS     256
#define FF_DAV2D_MAX_FRAME_DELAY 256

typedef struct Libdav2dContext {
    AVClass *class;
    Dav2dContext *c;
    AVBufferPool *pool;
    DOVIContext dovi;
    size_t pool_size;

    Dav2dData data;
    AVPacket *pkt_scratch;
    int draining;

    int max_frame_delay;
    int apply_grain;
    int want_grain;
    int operating_point;
    int all_layers;
} Libdav2dContext;

static const enum AVPixelFormat pix_fmt[][3] = {
    [DAV2D_PIXEL_LAYOUT_I400] = { AV_PIX_FMT_GRAY8,   AV_PIX_FMT_GRAY10,    AV_PIX_FMT_GRAY12 },
    [DAV2D_PIXEL_LAYOUT_I420] = { AV_PIX_FMT_YUV420P, AV_PIX_FMT_YUV420P10, AV_PIX_FMT_YUV420P12 },
    [DAV2D_PIXEL_LAYOUT_I422] = { AV_PIX_FMT_YUV422P, AV_PIX_FMT_YUV422P10, AV_PIX_FMT_YUV422P12 },
    [DAV2D_PIXEL_LAYOUT_I444] = { AV_PIX_FMT_YUV444P, AV_PIX_FMT_YUV444P10, AV_PIX_FMT_YUV444P12 },
};

static const enum AVPixelFormat pix_fmt_rgb[3] = {
    AV_PIX_FMT_GBRP, AV_PIX_FMT_GBRP10, AV_PIX_FMT_GBRP12,
};

static const AVRational av2_sar_table[] = {
    [DAV2D_SAR_UNKNOWN] = {   0,  1 },
    [DAV2D_SAR_1_1]     = {   1,  1 },
    [DAV2D_SAR_12_11]   = {  12, 11 },
    [DAV2D_SAR_10_11]   = {  10, 11 },
    [DAV2D_SAR_16_11]   = {  16, 11 },
    [DAV2D_SAR_40_33]   = {  40, 33 },
    [DAV2D_SAR_24_11]   = {  24, 11 },
    [DAV2D_SAR_20_11]   = {  20, 11 },
    [DAV2D_SAR_32_11]   = {  32, 11 },
    [DAV2D_SAR_80_33]   = {  80, 33 },
    [DAV2D_SAR_18_11]   = {  18, 11 },
    [DAV2D_SAR_15_11]   = {  15, 11 },
    [DAV2D_SAR_64_33]   = {  64, 33 },
    [DAV2D_SAR_160_99]  = { 160, 99 },
    [DAV2D_SAR_4_3]     = {   4,  3 },
    [DAV2D_SAR_3_2]     = {   3,  2 },
    [DAV2D_SAR_2_1]     = {   2,  1 },
};

static void libdav2d_log_callback(void *opaque, const char *fmt, va_list vl)
{
    AVCodecContext *c = opaque;

    av_vlog(c, AV_LOG_ERROR, fmt, vl);
}

static int libdav2d_picture_allocator(Dav2dPicture *p, void *cookie)
{
    Libdav2dContext *dav2d = cookie;
    const int hbd = p->p.bpc > 8;
    const int aligned_w = FFALIGN(p->p.w, 128);
    const int aligned_h = FFALIGN(p->p.h, 128);
    const int has_chroma = p->p.layout != DAV2D_PIXEL_LAYOUT_I400;
    const int ss_ver = p->p.layout == DAV2D_PIXEL_LAYOUT_I420;
    const int ss_hor = p->p.layout != DAV2D_PIXEL_LAYOUT_I444;
    ptrdiff_t y_stride, uv_stride;
    size_t y_sz, uv_sz, pic_size;
    uint8_t *aligned_ptr;
    AVBufferRef *buf;

    if (p->p.w <= 0 || p->p.h <= 0 || aligned_w <= 0 || aligned_h <= 0)
        return DAV2D_ERR(EINVAL);

    y_stride  = (ptrdiff_t)aligned_w << hbd;
    uv_stride = has_chroma ? y_stride >> ss_hor : 0;

    /* Avoid power-of-two cache set aliasing on large superblock strides,
     * matching dav2d_default_picture_alloc while preserving 64-byte alignment. */
    if (!(y_stride & 1023))
        y_stride += DAV2D_PICTURE_ALIGNMENT;
    if (!(uv_stride & 1023) && has_chroma)
        uv_stride += DAV2D_PICTURE_ALIGNMENT;

    y_sz  = (size_t)y_stride * (size_t)aligned_h;
    uv_sz = (size_t)uv_stride * (size_t)(aligned_h >> ss_ver);
    if (y_sz > SIZE_MAX / 2 || uv_sz > SIZE_MAX / 4)
        return DAV2D_ERR(ENOMEM);
    pic_size = y_sz + 2 * uv_sz;
    if (pic_size > INT_MAX - DAV2D_PICTURE_ALIGNMENT * 2)
        return DAV2D_ERR(ENOMEM);

    if (pic_size != dav2d->pool_size) {
        av_buffer_pool_uninit(&dav2d->pool);
        dav2d->pool = av_buffer_pool_init(pic_size + DAV2D_PICTURE_ALIGNMENT * 2, NULL);
        if (!dav2d->pool) {
            dav2d->pool_size = 0;
            return DAV2D_ERR(ENOMEM);
        }
        dav2d->pool_size = pic_size;
    }

    buf = av_buffer_pool_get(dav2d->pool);
    if (!buf)
        return DAV2D_ERR(ENOMEM);

    aligned_ptr = (uint8_t *)FFALIGN((uintptr_t)buf->data, DAV2D_PICTURE_ALIGNMENT);
    p->data[0] = aligned_ptr;
    p->data[1] = has_chroma ? aligned_ptr + y_sz : NULL;
    p->data[2] = has_chroma ? aligned_ptr + y_sz + uv_sz : NULL;
    p->stride[0] = y_stride;
    p->stride[1] = uv_stride;
    p->allocator_data = buf;

    return 0;
}

static void libdav2d_picture_release(Dav2dPicture *p, void *cookie)
{
    AVBufferRef *buf = p->allocator_data;

    av_buffer_unref(&buf);
}

static void libdav2d_init_params(AVCodecContext *c,
                                 const Dav2dSequenceHeader *seq,
                                 const Dav2dContentInterpretation *ci)
{
    unsigned layout = seq->layout <= DAV2D_PIXEL_LAYOUT_I444
                      ? seq->layout : DAV2D_PIXEL_LAYOUT_I420;
    unsigned hbd = seq->hbd <= 2 ? seq->hbd : 0;

    c->profile = seq->profile;
    c->level   = seq->level;

    if (ci) {
        if (ci->chroma_sample_position_present) {
            switch (ci->chr[0]) {
            case DAV2D_CHR_LEFT:
                c->chroma_sample_location = AVCHROMA_LOC_LEFT;
                break;
            case DAV2D_CHR_CENTER:
                c->chroma_sample_location = AVCHROMA_LOC_CENTER;
                break;
            case DAV2D_CHR_TOPLEFT:
                c->chroma_sample_location = AVCHROMA_LOC_TOPLEFT;
                break;
            case DAV2D_CHR_TOP:
                c->chroma_sample_location = AVCHROMA_LOC_TOP;
                break;
            case DAV2D_CHR_BOTTOMLEFT:
                c->chroma_sample_location = AVCHROMA_LOC_BOTTOMLEFT;
                break;
            case DAV2D_CHR_BOTTOM:
                c->chroma_sample_location = AVCHROMA_LOC_BOTTOM;
                break;
            default:
                c->chroma_sample_location = AVCHROMA_LOC_UNSPECIFIED;
                break;
            }
        }
        if (ci->color_description_present) {
            c->colorspace      = (enum AVColorSpace) ci->color.mtrx;
            c->color_primaries = (enum AVColorPrimaries) ci->color.pri;
            c->color_trc       = (enum AVColorTransferCharacteristic) ci->color.trc;
            c->color_range     = ci->color.range ? AVCOL_RANGE_JPEG : AVCOL_RANGE_MPEG;
        }
        if (ci->timing_info_present && ci->timing.equal_elemental_interval &&
            ci->timing.num_units_in_display_tick && ci->timing.time_scale &&
            ci->timing.num_ticks_per_elemental_duration) {
            int64_t den = (int64_t)ci->timing.num_units_in_display_tick *
                          (int64_t)ci->timing.num_ticks_per_elemental_duration;
            av_reduce(&c->framerate.num, &c->framerate.den,
                      ci->timing.time_scale, den, INT_MAX);
        }
    }

    if (layout == DAV2D_PIXEL_LAYOUT_I444 && c->colorspace == AVCOL_SPC_RGB)
        c->pix_fmt = pix_fmt_rgb[hbd];
    else
        c->pix_fmt = pix_fmt[layout][hbd];
}

static int libdav2d_parse_extradata(AVCodecContext *c)
{
    Dav2dSequenceHeader seq;
    int res;

    if (!c->extradata || c->extradata_size <= 0)
        return 0;

    res = dav2d_parse_sequence_header(&seq, c->extradata, c->extradata_size);
    if (res < 0 && c->extradata_size > 4 && (c->extradata[0] & 0x80)) {
        /* Try skipping a 4-byte ISOBMFF configuration box header if present. */
        res = dav2d_parse_sequence_header(&seq, c->extradata + 4, c->extradata_size - 4);
    }
    if (res < 0)
        return 0; /* No sequence header OBU in extradata; wait for in-band OBU. */

    libdav2d_init_params(c, &seq, NULL);
    return ff_set_dimensions(c, seq.max_width, seq.max_height);
}

static av_cold int libdav2d_init(AVCodecContext *c)
{
    Libdav2dContext *dav2d = c->priv_data;
    Dav2dSettings s;
    int threads = c->thread_count;
    const AVPacketSideData *sd;
    int res;

    av_log(c, AV_LOG_VERBOSE, "libdav2d %s\n", dav2d_version());

    dav2d_default_settings(&s);
    s.logger.cookie = c;
    s.logger.callback = libdav2d_log_callback;
    s.allocator.cookie = dav2d;
    s.allocator.alloc_picture_callback = libdav2d_picture_allocator;
    s.allocator.release_picture_callback = libdav2d_picture_release;
    s.frame_size_limit = (unsigned)FFMIN(c->max_pixels, UINT_MAX);

    if (dav2d->apply_grain >= 0)
        dav2d->want_grain = dav2d->apply_grain;
    else
        dav2d->want_grain = !(c->export_side_data & AV_CODEC_EXPORT_DATA_FILM_GRAIN);
    /* Apply film grain lazily in libdav2d_receive_frame() so seek-discarded
     * reference frames never pay display-only film-grain synthesis cost. */
    s.apply_grain = 0;

    s.all_layers = dav2d->all_layers;
    if (dav2d->operating_point >= 0)
        s.operating_point = dav2d->operating_point;
    s.strict_std_compliance = c->strict_std_compliance > 0;

    s.n_threads = threads > 0 ? (unsigned)FFMIN(threads, FF_DAV2D_MAX_THREADS) : 0;
    if (dav2d->max_frame_delay > 0 && (c->flags & AV_CODEC_FLAG_LOW_DELAY))
        av_log(c, AV_LOG_WARNING, "Low delay mode requested, forcing max_frame_delay 1\n");
    s.max_frame_delay = (c->flags & AV_CODEC_FLAG_LOW_DELAY) ? 1 : (unsigned)dav2d->max_frame_delay;
    av_log(c, AV_LOG_DEBUG, "Using %u threads, %u max_frame_delay\n",
           s.n_threads, s.max_frame_delay);

    if (c->skip_frame >= AVDISCARD_NONKEY)
        s.decode_frame_type = DAV2D_DECODEFRAMETYPE_KEY;
    else if (c->skip_frame >= AVDISCARD_NONINTRA)
        s.decode_frame_type = DAV2D_DECODEFRAMETYPE_INTRA;
    else if (c->skip_frame >= AVDISCARD_NONREF)
        s.decode_frame_type = DAV2D_DECODEFRAMETYPE_REFERENCE;

    res = libdav2d_parse_extradata(c);
    if (res < 0)
        return res;

    res = dav2d_open(&dav2d->c, &s);
    if (res < 0)
        return AVERROR(ENOMEM);

    res = dav2d_get_frame_delay(&s);
    if (res < 0)
        return AVERROR_EXTERNAL;
    c->delay = res > 1 ? res : 0;

    dav2d->dovi.logctx = c;
    dav2d->dovi.cfg.dv_profile = 10;
    sd = ff_get_coded_side_data(c, AV_PKT_DATA_DOVI_CONF);
    if (sd && sd->size >= sizeof(dav2d->dovi.cfg))
        dav2d->dovi.cfg = *(AVDOVIDecoderConfigurationRecord *) sd->data;

    return 0;
}

static void libdav2d_flush(AVCodecContext *c)
{
    Libdav2dContext *dav2d = c->priv_data;

    dav2d_data_unref(&dav2d->data);
    if (dav2d->pkt_scratch)
        av_packet_unref(dav2d->pkt_scratch);
    dav2d->draining = 0;
    dav2d_flush(dav2d->c);
}

static void libdav2d_data_free(const uint8_t *data, void *opaque)
{
    AVBufferRef *buf = opaque;

    av_buffer_unref(&buf);
}

static void libdav2d_user_data_free(const uint8_t *data, void *opaque)
{
    AVPacket *pkt = opaque;

    av_assert0(data == opaque);
    av_packet_free(&pkt);
}

static int libdav2d_receive_frame_internal(AVCodecContext *c, Dav2dPicture *p)
{
    Libdav2dContext *dav2d = c->priv_data;
    Dav2dData *data = &dav2d->data;
    int res;

    if (!data->sz && !dav2d->draining) {
        AVPacket *pkt;
        if (!dav2d->pkt_scratch) {
            dav2d->pkt_scratch = av_packet_alloc();
            if (!dav2d->pkt_scratch)
                return AVERROR(ENOMEM);
        }
        pkt = dav2d->pkt_scratch;

        res = ff_decode_get_packet(c, pkt);
        if (res < 0 && res != AVERROR_EOF)
            return res;

        if (res == AVERROR_EOF) {
            dav2d->draining = 1;
            dav2d_send_data(dav2d->c, NULL);
        } else if (pkt->size) {
            if (c->skip_frame >= AVDISCARD_ALL) {
                av_packet_unref(pkt);
                return AVERROR(EAGAIN);
            }
            AVPacket *owned = av_packet_alloc();
            if (!owned) {
                av_packet_unref(pkt);
                return AVERROR(ENOMEM);
            }
            av_packet_move_ref(owned, pkt);

            if (owned->buf) {
                res = dav2d_data_wrap(data, owned->data, owned->size,
                                      libdav2d_data_free, owned->buf);
                if (res < 0) {
                    av_packet_free(&owned);
                    return res;
                }
                owned->buf = NULL;
            } else {
                uint8_t *dst = dav2d_data_create(data, owned->size);
                if (!dst) {
                    av_packet_free(&owned);
                    return AVERROR(ENOMEM);
                }
                memcpy(dst, owned->data, owned->size);
            }

            res = dav2d_data_wrap_user_data(data, (const uint8_t *)owned,
                                            libdav2d_user_data_free, owned);
            if (res < 0) {
                av_packet_free(&owned);
                dav2d_data_unref(data);
                return res;
            }
        } else {
            return AVERROR(EAGAIN);
        }
    }

    if (data->sz) {
        res = dav2d_send_data(dav2d->c, data);
        if (res < 0) {
            if (res == DAV2D_ERR(EINVAL))
                res = AVERROR_INVALIDDATA;
            if (res != DAV2D_ERR(EAGAIN)) {
                dav2d_data_unref(data);
                return res;
            }
        }
    }

    res = dav2d_get_picture(dav2d->c, p);
    if (res < 0) {
        if (res == DAV2D_EOF) {
            res = AVERROR_EOF;
        } else if (res == DAV2D_ERR(EINVAL)) {
            dav2d_data_unref(data);
            res = AVERROR_INVALIDDATA;
        } else if (res == DAV2D_ERR(EAGAIN)) {
            res = (dav2d->draining || c->internal->draining) ? AVERROR_EOF : 1;
        }
    }

    return res;
}

static int parse_itut_t35_metadata(Libdav2dContext *dav2d,
                                   const Dav2dITUTT35 *itut_t35,
                                   AVCodecContext *c,
                                   AVFrame *frame)
{
    FFITUTT35 itut35 = { .country_code = itut_t35->country_code };
    FFITUTT35Aux aux = { .dovi = &dav2d->dovi };
    int res;

    res = ff_itut_t35_parse_buffer(&itut35, itut_t35->payload, itut_t35->payload_size,
                                   FF_ITUT_T35_FLAG_COUNTRY_CODE);
    if (res <= 0)
        return res;

    return ff_itut_t35_parse_payload_to_frame(&itut35, &aux, c, frame);
}

static int libdav2d_receive_frame(AVCodecContext *c, AVFrame *frame)
{
    Libdav2dContext *dav2d = c->priv_data;
    Dav2dPicture pic = { 0 }, *p = &pic;
    const AVPacket *pkt;
    enum Dav2dEventFlags event_flags = 0;
    int res;

    do {
        res = libdav2d_receive_frame_internal(c, p);
    } while (res > 0);

    if (res < 0)
        return res;

    if (dav2d->want_grain && p->frame_hdr->film_grain.present && p->fgm) {
        const AVPacket *upkt = (const AVPacket *)p->m.user_data.data;
        if (!(upkt && (upkt->flags & AV_PKT_FLAG_DISCARD))) {
            Dav2dPicture grained = { 0 };
            res = dav2d_apply_grain(dav2d->c, &grained, p);
            if (res < 0) {
                dav2d_picture_unref(p);
                return res == DAV2D_ERR(ENOMEM) ? AVERROR(ENOMEM) : AVERROR_EXTERNAL;
            }
            dav2d_picture_unref(p);
            pic = grained;
        }
    }

    av_assert0(p->data[0] && p->allocator_data);

    frame->buf[0] = av_buffer_ref(p->allocator_data);
    if (!frame->buf[0]) {
        dav2d_picture_unref(p);
        return AVERROR(ENOMEM);
    }

    frame->data[0] = p->data[0];
    frame->data[1] = p->data[1];
    frame->data[2] = p->data[2];
    frame->linesize[0] = (int)p->stride[0];
    frame->linesize[1] = (int)p->stride[1];
    frame->linesize[2] = (int)p->stride[1];

    dav2d_get_event_flags(dav2d->c, &event_flags);
    if (c->pix_fmt == AV_PIX_FMT_NONE || (event_flags & DAV2D_EVENT_FLAG_NEW_SEQUENCE) || p->ci)
        libdav2d_init_params(c, p->seq_hdr, p->ci);

    res = ff_decode_frame_props(c, frame);
    if (res < 0)
        goto fail;

    frame->width  = p->p.w;
    frame->height = p->p.h;
    if (c->width != p->p.w || c->height != p->p.h) {
        res = ff_set_dimensions(c, p->p.w, p->p.h);
        if (res < 0)
            goto fail;
    }

    if (p->ci && p->ci->aspect_ratio_info_present) {
        AVRational sar = { 0, 1 };
        if (p->ci->sar.type == DAV2D_SAR_EXPLICIT && p->ci->sar.w && p->ci->sar.h) {
            av_reduce(&sar.num, &sar.den, p->ci->sar.w, p->ci->sar.h, INT_MAX);
        } else if (p->ci->sar.type < FF_ARRAY_ELEMS(av2_sar_table)) {
            sar = av2_sar_table[p->ci->sar.type];
        }
        frame->sample_aspect_ratio = sar;
        ff_set_sar(c, sar);
    }

    pkt = (const AVPacket *)p->m.user_data.data;
    if (pkt) {
        res = ff_decode_frame_props_from_pkt(c, frame, pkt);
        if (res < 0)
            goto fail;
    }

    if (p->frame_hdr->frame_type == DAV2D_FRAME_TYPE_KEY)
        frame->flags |= AV_FRAME_FLAG_KEY;
    else
        frame->flags &= ~AV_FRAME_FLAG_KEY;

    switch (p->frame_hdr->frame_type) {
    case DAV2D_FRAME_TYPE_KEY:
    case DAV2D_FRAME_TYPE_INTRA:
        frame->pict_type = AV_PICTURE_TYPE_I;
        break;
    case DAV2D_FRAME_TYPE_INTER:
        frame->pict_type = AV_PICTURE_TYPE_P;
        break;
    case DAV2D_FRAME_TYPE_SWITCH:
        frame->pict_type = AV_PICTURE_TYPE_SP;
        break;
    default:
        res = AVERROR_INVALIDDATA;
        goto fail;
    }

    if (p->mastering_display) {
        AVMasteringDisplayMetadata *mastering;

        res = ff_decode_mastering_display_new(c, frame, &mastering);
        if (res < 0)
            goto fail;

        if (mastering) {
            for (int i = 0; i < 3; i++) {
                mastering->display_primaries[i][0] = av_make_q(p->mastering_display->primaries[i][0], 1 << 16);
                mastering->display_primaries[i][1] = av_make_q(p->mastering_display->primaries[i][1], 1 << 16);
            }
            mastering->white_point[0] = av_make_q(p->mastering_display->white_point[0], 1 << 16);
            mastering->white_point[1] = av_make_q(p->mastering_display->white_point[1], 1 << 16);

            mastering->max_luminance = av_make_q(p->mastering_display->max_luminance, 1 << 8);
            mastering->min_luminance = av_make_q(p->mastering_display->min_luminance, 1 << 14);

            mastering->has_primaries = 1;
            mastering->has_luminance = 1;
        }
    }

    if (p->content_light) {
        AVContentLightMetadata *light;

        res = ff_decode_content_light_new(c, frame, &light);
        if (res < 0)
            goto fail;

        if (light) {
            light->MaxCLL  = p->content_light->max_content_light_level;
            light->MaxFALL = p->content_light->max_frame_average_light_level;
        }
    }

    if (p->itut_t35) {
        for (size_t i = 0; i < p->n_itut_t35; i++) {
            res = parse_itut_t35_metadata(dav2d, &p->itut_t35[i], c, frame);
            if (res < 0)
                goto fail;
        }
    }

    res = ff_attach_decode_data(c, frame);
    if (res < 0)
        goto fail;

    res = 0;
fail:
    dav2d_picture_unref(p);
    if (res < 0)
        av_frame_unref(frame);
    return res;
}

static av_cold int libdav2d_close(AVCodecContext *c)
{
    Libdav2dContext *dav2d = c->priv_data;

    av_buffer_pool_uninit(&dav2d->pool);
    ff_dovi_ctx_unref(&dav2d->dovi);
    dav2d_data_unref(&dav2d->data);
    av_packet_free(&dav2d->pkt_scratch);
    dav2d_close(&dav2d->c);

    return 0;
}

#define OFFSET(x) offsetof(Libdav2dContext, x)
#define VD AV_OPT_FLAG_VIDEO_PARAM | AV_OPT_FLAG_DECODING_PARAM
static const AVOption libdav2d_options[] = {
    { "max_frame_delay", "Max frame delay", OFFSET(max_frame_delay), AV_OPT_TYPE_INT, { .i64 = 0 }, 0, FF_DAV2D_MAX_FRAME_DELAY, VD },
    { "filmgrain", "Apply Film Grain", OFFSET(apply_grain), AV_OPT_TYPE_BOOL, { .i64 = -1 }, -1, 1, VD },
    { "oppoint", "Select an operating point of the scalable bitstream", OFFSET(operating_point), AV_OPT_TYPE_INT, { .i64 = -1 }, -1, 31, VD },
    { "alllayers", "Output all spatial layers", OFFSET(all_layers), AV_OPT_TYPE_BOOL, { .i64 = 1 }, 0, 1, VD },
    { NULL }
};

static const AVClass libdav2d_class = {
    .class_name = "libdav2d decoder",
    .item_name  = av_default_item_name,
    .option     = libdav2d_options,
    .version    = LIBAVUTIL_VERSION_INT,
};

const FFCodec ff_libdav2d_decoder = {
    .p.name         = "libdav2d",
    CODEC_LONG_NAME("dav2d AV2 decoder by VideoLAN"),
    .p.type         = AVMEDIA_TYPE_VIDEO,
    .p.id           = AV_CODEC_ID_AV2,
    .priv_data_size = sizeof(Libdav2dContext),
    .init           = libdav2d_init,
    .close          = libdav2d_close,
    .flush          = libdav2d_flush,
    FF_CODEC_RECEIVE_FRAME_CB(libdav2d_receive_frame),
    .p.capabilities = AV_CODEC_CAP_DELAY | AV_CODEC_CAP_OTHER_THREADS,
    .caps_internal  = FF_CODEC_CAP_SETS_FRAME_PROPS |
                      FF_CODEC_CAP_AUTO_THREADS,
    .p.priv_class   = &libdav2d_class,
    .p.wrapper_name = "libdav2d",
};
