/*
 * AV2 Section-5 OBU demuxer
 * Copyright (c) 2026 Deckard Player / Deckard FFmpeg contributors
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

#include <limits.h>
#include <string.h>

#include "libavutil/common.h"
#include "libavutil/opt.h"
#include "avformat.h"
#include "avio_internal.h"
#include "demux.h"
#include "internal.h"

/* AV2 OBU type identifiers (AV2 Specification Section 5) */
enum AV2ObuType {
    AV2_OBU_SEQ_HDR        = 1,
    AV2_OBU_TD             = 2,
    AV2_OBU_CLOSED_LOOP_KF = 4,
    AV2_OBU_OPEN_LOOP_KF   = 5,
    AV2_OBU_LAYER_CFG_REC  = 16,
    AV2_OBU_ATLAS_SEG      = 17,
    AV2_OBU_OP_PT_SET      = 18,
    AV2_OBU_MSDO           = 20,
    AV2_OBU_PADDING        = 25,
};

#define AV2_PROBE_MAX_BYTES 2048

typedef struct AV2DemuxContext {
    const AVClass *class;
    AVRational framerate;

    /* Lookahead state for next Temporal Unit's leading OBU_TD (works on non-seekable streams) */
    uint8_t next_hdr[16];
    int next_hdr_len;
    uint32_t next_payload_len;
    int64_t next_pos;
} AV2DemuxContext;

static int parse_av2_obu_mem(const uint8_t *buf, int buf_size,
                             uint32_t *payload_size, int *obu_type)
{
    uint64_t val = 0;
    int i = 0, more, has_ext;

    if (buf_size <= 0)
        return AVERROR_INVALIDDATA;

    do {
        int byte;
        if (i >= buf_size || i >= 8)
            return AVERROR_INVALIDDATA;
        byte = buf[i];
        more = byte & 0x80;
        val |= ((uint64_t)(byte & 0x7f)) << (i * 7);
        i++;
    } while (more);

    if (val > UINT32_MAX)
        return AVERROR_INVALIDDATA;

    if (i >= buf_size)
        return AVERROR_INVALIDDATA;

    has_ext   = buf[i] >> 7;
    *obu_type = (buf[i] >> 2) & 0x1f;

    if (val < (uint64_t)(1 + has_ext))
        return AVERROR_INVALIDDATA;
    if (i + 1 + has_ext > buf_size)
        return AVERROR_INVALIDDATA;

    *payload_size = (uint32_t)(val - (1 + has_ext));
    if (val > (uint64_t)(INT_MAX - i))
        return AVERROR_INVALIDDATA;

    return i + (int)val;
}

static int av2_probe(const AVProbeData *p)
{
    int size = FFMIN(p->buf_size, AV2_PROBE_MAX_BYTES);
    int cnt = 0, ret, type = 0;
    uint32_t payload = 0;
    int seq_seen = 0;

    if (size < 6)
        return 0;

    /* AV2 Section-5 streams start with an OBU_TD (type == 2). */
    ret = parse_av2_obu_mem(p->buf, size, &payload, &type);
    if (ret < 0 || type != AV2_OBU_TD || payload > 16)
        return 0;
    cnt += FFMIN(ret, size - cnt);

    /* Next must be optional layer config OBUs followed by OBU_SEQ_HDR. */
    while (cnt < size) {
        ret = parse_av2_obu_mem(p->buf + cnt, size - cnt, &payload, &type);
        if (ret < 0)
            return 0;
        cnt += FFMIN(ret, size - cnt);
        if (type == AV2_OBU_SEQ_HDR) {
            if (payload < 4)
                return 0;
            seq_seen = 1;
            break;
        }
        if (type != AV2_OBU_LAYER_CFG_REC && type != AV2_OBU_OP_PT_SET &&
            type != AV2_OBU_ATLAS_SEG && type != AV2_OBU_MSDO)
            return 0;
    }

    if (!seq_seen)
        return 0;

    /* Scan forward for the opening keyframe OBU. */
    while (cnt < size) {
        ret = parse_av2_obu_mem(p->buf + cnt, size - cnt, &payload, &type);
        if (ret < 0)
            return 0;
        if (type == AV2_OBU_CLOSED_LOOP_KF || type == AV2_OBU_OPEN_LOOP_KF)
            return AVPROBE_SCORE_EXTENSION + 2;
        if (type == 0 || type > AV2_OBU_PADDING)
            return 0;
        cnt += FFMIN(ret, size - cnt);
    }

    return size == AV2_PROBE_MAX_BYTES ? AVPROBE_SCORE_EXTENSION : 0;
}

static int av2_read_obu_hdr(AVIOContext *pb, uint8_t hdr[16], int *hdr_len,
                            uint32_t *payload_len, int *obu_type)
{
    uint64_t val = 0;
    int i = 0, more, has_ext, b;

    do {
        b = avio_r8(pb);
        if (pb->error)
            return pb->error;
        if (pb->eof_reached)
            return i == 0 ? AVERROR_EOF : AVERROR_INVALIDDATA;
        if (i >= 8)
            return AVERROR_INVALIDDATA;
        hdr[i] = (uint8_t)b;
        more = b & 0x80;
        val |= ((uint64_t)(b & 0x7f)) << (i * 7);
        i++;
    } while (more);

    if (val > UINT32_MAX)
        return AVERROR_INVALIDDATA;

    b = avio_r8(pb);
    if (pb->error)
        return pb->error;
    if (pb->eof_reached)
        return AVERROR_INVALIDDATA;
    hdr[i++] = (uint8_t)b;

    has_ext   = b >> 7;
    *obu_type = (b >> 2) & 0x1f;

    if (has_ext) {
        b = avio_r8(pb);
        if (pb->error)
            return pb->error;
        if (pb->eof_reached)
            return AVERROR_INVALIDDATA;
        hdr[i++] = (uint8_t)b;
    }

    if (val < (uint64_t)(1 + has_ext))
        return AVERROR_INVALIDDATA;

    *hdr_len     = i;
    *payload_len = (uint32_t)(val - (1 + has_ext));
    return 0;
}

static int append_obu_to_packet(AVIOContext *pb, AVPacket *pkt,
                                const uint8_t *hdr, int hdr_len,
                                uint32_t payload_len)
{
    int old_size = pkt->size;
    int add_size, ret;

    if (payload_len > (uint32_t)(INT_MAX - hdr_len - old_size))
        return AVERROR_INVALIDDATA;

    add_size = hdr_len + (int)payload_len;
    ret = av_grow_packet(pkt, add_size);
    if (ret < 0)
        return ret;

    memcpy(pkt->data + old_size, hdr, hdr_len);
    if (payload_len) {
        ret = avio_read(pb, pkt->data + old_size + hdr_len, (int)payload_len);
        if (ret != (int)payload_len) {
            av_shrink_packet(pkt, old_size);
            return ret < 0 ? ret : AVERROR_INVALIDDATA;
        }
    }
    return 0;
}

static int av2_read_header(AVFormatContext *s)
{
    AV2DemuxContext *const c = s->priv_data;
    AVStream *st = avformat_new_stream(s, NULL);
    if (!st)
        return AVERROR(ENOMEM);

    st->codecpar->codec_type = AVMEDIA_TYPE_VIDEO;
    st->codecpar->codec_id   = AV_CODEC_ID_AV2;
    st->avg_frame_rate       = c->framerate;
    avpriv_set_pts_info(st, 64, 1, 1200000);

    return 0;
}

static int av2_read_packet(AVFormatContext *s, AVPacket *pkt)
{
    AV2DemuxContext *const c = s->priv_data;
    uint8_t hdr[16];
    int hdr_len = 0, obu_type = 0, is_key = 0, ret;
    uint32_t payload_len = 0;
    int64_t tu_pos;

    if (s->io_repositioned) {
        c->next_hdr_len     = 0;
        c->next_payload_len = 0;
        s->io_repositioned  = 0;
    }

    if (c->next_hdr_len > 0) {
        tu_pos      = c->next_pos;
        memcpy(hdr, c->next_hdr, c->next_hdr_len);
        hdr_len     = c->next_hdr_len;
        payload_len = c->next_payload_len;
        c->next_hdr_len     = 0;
        c->next_payload_len = 0;
    } else {
        tu_pos = avio_tell(s->pb);
        ret = av2_read_obu_hdr(s->pb, hdr, &hdr_len, &payload_len, &obu_type);
        if (ret < 0)
            return ret;
    }

    ret = append_obu_to_packet(s->pb, pkt, hdr, hdr_len, payload_len);
    if (ret < 0)
        return ret;

    for (;;) {
        int64_t obu_pos = avio_tell(s->pb);
        ret = av2_read_obu_hdr(s->pb, hdr, &hdr_len, &payload_len, &obu_type);
        if (ret == AVERROR_EOF)
            break;
        if (ret < 0) {
            av_packet_unref(pkt);
            return ret;
        }
        if (obu_type == AV2_OBU_TD) {
            memcpy(c->next_hdr, hdr, hdr_len);
            c->next_hdr_len     = hdr_len;
            c->next_payload_len = payload_len;
            c->next_pos         = obu_pos;
            break;
        }
        if (obu_type == AV2_OBU_CLOSED_LOOP_KF || obu_type == AV2_OBU_OPEN_LOOP_KF)
            is_key = 1;
        ret = append_obu_to_packet(s->pb, pkt, hdr, hdr_len, payload_len);
        if (ret < 0) {
            av_packet_unref(pkt);
            return ret;
        }
    }

    pkt->stream_index = 0;
    pkt->pos          = tu_pos;
    if (is_key)
        pkt->flags |= AV_PKT_FLAG_KEY;

    return 0;
}

#define DEC AV_OPT_FLAG_DECODING_PARAM
#define OFFSET(x) offsetof(AV2DemuxContext, x)
static const AVOption av2_options[] = {
    { "framerate", "", OFFSET(framerate), AV_OPT_TYPE_VIDEO_RATE, {.str = "25"}, 0, INT_MAX, DEC },
    { NULL },
};
#undef OFFSET

static const AVClass av2_demuxer_class = {
    .class_name = "AV2 Section-5 OBU demuxer",
    .item_name  = av_default_item_name,
    .option     = av2_options,
    .version    = LIBAVUTIL_VERSION_INT,
};

const FFInputFormat ff_av2_demuxer = {
    .p.name         = "av2",
    .p.long_name    = NULL_IF_CONFIG_SMALL("AV2 Section-5 OBU"),
    .p.extensions   = "av2,obu",
    .p.flags        = AVFMT_GENERIC_INDEX | AVFMT_NOTIMESTAMPS,
    .p.priv_class   = &av2_demuxer_class,
    .priv_data_size = sizeof(AV2DemuxContext),
    .read_probe     = av2_probe,
    .read_header    = av2_read_header,
    .read_packet    = av2_read_packet,
};
