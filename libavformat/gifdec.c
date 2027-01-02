/*
 * GIF demuxer
 * Copyright (c) 2012 Vitaliy E Sugrobov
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
 * GIF demuxer.
 */

#include "avformat.h"
#include "demux.h"
#include "libavutil/bprint.h"
#include "libavutil/intreadwrite.h"
#include "libavutil/mem.h"
#include "libavutil/opt.h"
#include "avio_internal.h"
#include "internal.h"
#include "libavcodec/gif.h"

#define GIF_PACKET_SIZE 32768

typedef struct GifFrameIndex {
    int64_t pos;
    int64_t pts;
    int size;
    int duration;
} GifFrameIndex;

typedef struct GIFDemuxContext {
    const AVClass *class;
    /**
     * Time span in hundredths of second before
     * the next frame should be drawn on screen.
     */
    int delay;
    /**
     * Minimum allowed delay between frames in hundredths of
     * second. Values below this threshold considered to be
     * invalid and set to value of default_delay.
     */
    int min_delay;
    int max_delay;
    int default_delay;

    /**
     * loop options
     */
    int total_iter;
    int iter_count;
    int ignore_loop;

    /* Single-pass frame index built during gif_read_header() on seekable inputs */
    GifFrameIndex *frames;
    int nb_indexed_frames;
    int frames_cap;
    int cur_frame_idx;
    int use_index;
    int64_t total_pts_dur;
    int64_t loop_pts_offset;
} GIFDemuxContext;

/**
 * Major web browsers display gifs at ~10-15fps when rate
 * is not explicitly set or have too low values. We assume default rate to be 10.
 * Default delay = 100hundredths of second / 10fps = 10hos per frame.
 */
#define GIF_DEFAULT_DELAY   10
/**
 * By default delay values less than this threshold considered to be invalid.
 */
#define GIF_MIN_DELAY       2

static int gif_probe(const AVProbeData *p)
{
    /* check magick */
    if (memcmp(p->buf, gif87a_sig, 6) && memcmp(p->buf, gif89a_sig, 6))
        return 0;

    /* width or height contains zero? */
    if (!AV_RL16(&p->buf[6]) || !AV_RL16(&p->buf[8]))
        return 0;

    return AVPROBE_SCORE_MAX;
}

static int resync(AVIOContext *pb)
{
    int ret = ffio_ensure_seekback(pb, 13);
    if (ret < 0)
        return ret;

    for (int i = 0; i < 6; i++) {
        int b = avio_r8(pb);
        if (b != gif87a_sig[i] && b != gif89a_sig[i])
            i = -(b != 'G');
        if (avio_feof(pb))
            return AVERROR_EOF;
    }
    return 0;
}

static int gif_skip_subblocks(AVIOContext *pb)
{
    int sb_size, ret = 0;

    for (;;) {
        /* Fast inline AVIO buffer walk avoids per-subblock avio_r8/avio_skip calls */
        while (pb->buf_ptr < pb->buf_end) {
            sb_size = *pb->buf_ptr++;
            if (sb_size == 0)
                return 0;
            if (sb_size <= pb->buf_end - pb->buf_ptr) {
                pb->buf_ptr += sb_size;
            } else {
                ptrdiff_t avail = pb->buf_end - pb->buf_ptr;
                pb->buf_ptr = pb->buf_end;
                if ((ret = avio_skip(pb, sb_size - avail)) < 0)
                    return ret;
                break;
            }
        }
        if (pb->buf_ptr >= pb->buf_end) {
            sb_size = avio_r8(pb);
            if (sb_size == 0)
                return 0;
            if (avio_feof(pb))
                return 0;
            if ((ret = avio_skip(pb, sb_size)) < 0)
                return ret;
        }
    }
}

static int gif_index_add_frame(GIFDemuxContext *gdc, int64_t pos, int64_t size,
                               int64_t pts, int duration)
{
    if (size <= 0 || size > INT_MAX)
        return -1;
    if (gdc->nb_indexed_frames >= gdc->frames_cap) {
        int new_cap = gdc->frames_cap ? gdc->frames_cap * 2 : 64;
        GifFrameIndex *nf = av_realloc_array(gdc->frames, new_cap, sizeof(*nf));
        if (!nf)
            return AVERROR(ENOMEM);
        gdc->frames     = nf;
        gdc->frames_cap = new_cap;
    }
    gdc->frames[gdc->nb_indexed_frames++] = (GifFrameIndex) {
        .pos      = pos,
        .pts      = pts,
        .size     = (int)size,
        .duration = duration,
    };
    return 0;
}

static int gif_read_header(AVFormatContext *s)
{
    GIFDemuxContext *gdc = s->priv_data;
    AVIOContext     *pb  = s->pb;
    AVStream        *st;
    int type, width, height, ret, n, flags;
    int64_t nb_frames = 0, duration = 0, pos;
    int64_t ret64;
    int64_t cur_pkt_start = 0;
    int64_t cur_pts = 0;
    int seen_image_in_pkt = 0;
    int pkt_delay = 0;
    int index_ok = 1;

    if ((ret = resync(pb)) < 0)
        return ret;

    pos = avio_tell(pb);
    gdc->delay  = gdc->default_delay;
    width  = avio_rl16(pb);
    height = avio_rl16(pb);
    flags = avio_r8(pb);
    avio_skip(pb, 1);
    n      = avio_r8(pb);

    if (width == 0 || height == 0)
        return AVERROR_INVALIDDATA;

    st = avformat_new_stream(s, NULL);
    if (!st)
        return AVERROR(ENOMEM);

    if (!(pb->seekable & AVIO_SEEKABLE_NORMAL))
        goto skip;

    cur_pkt_start = pos - 6;

    if (flags & 0x80)
        avio_skip(pb, 3 * (1 << ((flags & 0x07) + 1)));

    while ((type = avio_r8(pb)) != GIF_TRAILER) {
        if (avio_feof(pb))
            break;
        if (type == GIF_EXTENSION_INTRODUCER) {
            if (seen_image_in_pkt && index_ok) {
                int64_t boundary = avio_tell(pb) - 1;
                int fdur = pkt_delay ? pkt_delay : GIF_DEFAULT_DELAY;
                if (gif_index_add_frame(gdc, cur_pkt_start, boundary - cur_pkt_start,
                                        cur_pts, fdur) < 0)
                    index_ok = 0;
                cur_pts += fdur;
                cur_pkt_start = boundary;
                seen_image_in_pkt = 0;
            }
            int subtype = avio_r8(pb);
            if (subtype == GIF_COM_EXT_LABEL) {
                AVBPrint bp;
                int block_size;

                av_bprint_init(&bp, 0, AV_BPRINT_SIZE_UNLIMITED);
                while ((block_size = avio_r8(pb)) != 0) {
                    avio_read_to_bprint(pb, &bp, block_size);
                }
                av_dict_set(&s->metadata, "comment", bp.str, 0);
                av_bprint_finalize(&bp, NULL);
            } else if (subtype == GIF_GCE_EXT_LABEL) {
                int block_size = avio_r8(pb);

                if (block_size == 4) {
                    int delay;

                    avio_skip(pb, 1);
                    delay = avio_rl16(pb);
                    pkt_delay = delay;
                    delay = delay ? delay : gdc->default_delay;
                    duration += delay;
                    avio_skip(pb, 1);
                } else {
                    avio_skip(pb, block_size);
                }
                gif_skip_subblocks(pb);
            } else if (subtype == GIF_APP_EXT_LABEL) {
                uint8_t data[256];
                int sb_size;

                sb_size = avio_r8(pb);
                ret = avio_read(pb, data, sb_size);
                if (ret < 0 || !sb_size)
                    break;

                if (sb_size == strlen(NETSCAPE_EXT_STR)) {
                    sb_size = avio_r8(pb);
                    ret = avio_read(pb, data, sb_size);
                    if (ret < 0 || !sb_size)
                        break;

                    if (sb_size == 3 && data[0] == 1) {
                        gdc->total_iter = AV_RL16(data+1);
                        av_log(s, AV_LOG_DEBUG, "Loop count is %d\n", gdc->total_iter);

                        if (gdc->total_iter == 0)
                            gdc->total_iter = -1;
                    }
                }
                gif_skip_subblocks(pb);
            } else {
                gif_skip_subblocks(pb);
            }
        } else if (type == GIF_IMAGE_SEPARATOR) {
            if (seen_image_in_pkt && index_ok) {
                int64_t boundary = avio_tell(pb) - 1;
                int fdur = pkt_delay ? pkt_delay : GIF_DEFAULT_DELAY;
                if (gif_index_add_frame(gdc, cur_pkt_start, boundary - cur_pkt_start,
                                        cur_pts, fdur) < 0)
                    index_ok = 0;
                cur_pts += fdur;
                cur_pkt_start = boundary;
                seen_image_in_pkt = 0;
            }
            avio_skip(pb, 8);
            flags = avio_r8(pb);
            if (flags & 0x80)
                avio_skip(pb, 3 * (1 << ((flags & 0x07) + 1)));
            avio_skip(pb, 1);
            gif_skip_subblocks(pb);
            nb_frames++;
            seen_image_in_pkt = 1;
        } else {
            index_ok = 0;
            break;
        }
    }

    if (index_ok && seen_image_in_pkt && nb_frames > 0) {
        int64_t end_pos = avio_tell(pb);
        int64_t file_size = avio_size(pb);
        /* Only bypass parser if clean single-GIF stream ending at trailer/EOF */
        if (file_size > 0 && end_pos == file_size) {
            int fdur = pkt_delay ? pkt_delay : GIF_DEFAULT_DELAY;
            if (gif_index_add_frame(gdc, cur_pkt_start, end_pos - cur_pkt_start,
                                    cur_pts, fdur) == 0 &&
                gdc->nb_indexed_frames == nb_frames) {
                gdc->use_index = 1;
                gdc->cur_frame_idx = 0;
                gdc->total_pts_dur = cur_pts + fdur;
                gdc->loop_pts_offset = 0;
            }
        }
    }

skip:
    /* jump to start because gif decoder needs header data too */
    ret64 = avio_seek(pb, pos - 6, SEEK_SET);
    if (ret64 < 0)
        return (int)ret64;

    /* GIF format operates with time in "hundredths of second",
     * therefore timebase is 1/100 */
    avpriv_set_pts_info(st, 64, 1, 100);
    ffstream(st)->need_parsing = gdc->use_index ? AVSTREAM_PARSE_NONE : AVSTREAM_PARSE_FULL_RAW;
    st->codecpar->codec_type = AVMEDIA_TYPE_VIDEO;
    st->codecpar->codec_id   = AV_CODEC_ID_GIF;
    st->codecpar->width      = width;
    st->codecpar->height     = height;
    if (nb_frames > 1) {
        av_reduce(&st->avg_frame_rate.num, &st->avg_frame_rate.den,
                  100, duration / nb_frames, INT_MAX);
    } else if (duration) {
        st->avg_frame_rate   = (AVRational) { 100, duration };
    }
    st->start_time           = 0;
    st->duration             = duration;
    st->nb_frames            = nb_frames;
    if (n)
        st->codecpar->sample_aspect_ratio = av_make_q(n + 15, 64);

    return 0;
}

static int gif_read_packet(AVFormatContext *s, AVPacket *pkt)
{
    GIFDemuxContext *gdc = s->priv_data;
    AVIOContext *pb = s->pb;
    int ret;

    if (gdc->use_index) {
        int64_t cur_io = avio_tell(pb);
        const GifFrameIndex *last_fi = &gdc->frames[gdc->nb_indexed_frames - 1];
        int64_t expected_io = (gdc->cur_frame_idx < gdc->nb_indexed_frames)
                                  ? gdc->frames[gdc->cur_frame_idx].pos
                                  : (last_fi->pos + last_fi->size);
        if (cur_io != expected_io) {
            if (cur_io == gdc->frames[0].pos) {
                gdc->cur_frame_idx = 0;
            } else {
                int lo = 0, hi = gdc->nb_indexed_frames;
                while (lo < hi) {
                    int mid = lo + ((hi - lo) >> 1);
                    if (gdc->frames[mid].pos < cur_io)
                        lo = mid + 1;
                    else
                        hi = mid;
                }
                gdc->cur_frame_idx = lo;
            }
            gdc->loop_pts_offset = 0;
            gdc->iter_count = 0;
        }
        if (gdc->cur_frame_idx >= gdc->nb_indexed_frames) {
            if (!gdc->ignore_loop &&
                (gdc->total_iter < 0 || (++gdc->iter_count < gdc->total_iter))) {
                if (avio_seek(pb, gdc->frames[0].pos, SEEK_SET) < 0)
                    return AVERROR_EOF;
                gdc->cur_frame_idx = 0;
                gdc->loop_pts_offset += gdc->total_pts_dur;
            } else {
                return AVERROR_EOF;
            }
        }
        const GifFrameIndex *fi = &gdc->frames[gdc->cur_frame_idx];
        if (avio_tell(pb) != fi->pos) {
            if (avio_seek(pb, fi->pos, SEEK_SET) < 0)
                return AVERROR_EOF;
        }
        ret = av_get_packet(pb, pkt, fi->size);
        if (ret < 0)
            return ret;
        pkt->pos          = fi->pos;
        pkt->pts          = pkt->dts = fi->pts + gdc->loop_pts_offset;
        pkt->duration     = fi->duration;
        pkt->stream_index = 0;
        if (gdc->cur_frame_idx == 0)
            pkt->flags |= AV_PKT_FLAG_KEY;
        gdc->cur_frame_idx++;
        return ret;
    }

    if ((pb->seekable & AVIO_SEEKABLE_NORMAL) &&
        !gdc->ignore_loop && avio_feof(pb) &&
        (gdc->total_iter < 0 || (++gdc->iter_count < gdc->total_iter))) {
        avio_seek(pb, 0, SEEK_SET);
    }
    if ((ret = av_new_packet(pkt, GIF_PACKET_SIZE)) < 0)
        return ret;

    pkt->pos = avio_tell(pb);
    pkt->stream_index = 0;
    ret = avio_read_partial(pb, pkt->data, GIF_PACKET_SIZE);
    if (ret < 0) {
        av_packet_unref(pkt);
        return ret;
    }
    av_shrink_packet(pkt, ret);
    return ret;
}

static int gif_read_seek(AVFormatContext *s, int stream_index,
                         int64_t timestamp, int flags)
{
    GIFDemuxContext *gdc = s->priv_data;
    AVIOContext *pb = s->pb;
    int64_t iter = 0;
    int64_t in_loop_ts;
    int target_idx = 0;

    /* Non-looping GIFs (including default ignore_loop=1) have loop_pts_offset==0
     * and iter_count==0 always; delegate to AVFMT_GENERIC_INDEX seek_frame_generic
     * to preserve exact upstream FFmpeg seek/bounds semantics (fate-seek-lavf-gif). */
    if (gdc->ignore_loop || (gdc->total_iter >= 0 && gdc->total_iter <= 1))
        return -1;

    if (!gdc->use_index || gdc->nb_indexed_frames <= 0 || gdc->total_pts_dur <= 0 ||
        !(pb->seekable & AVIO_SEEKABLE_NORMAL) ||
        (flags & (AVSEEK_FLAG_BYTE | AVSEEK_FLAG_FRAME)))
        return -1;

    if (timestamp < 0)
        timestamp = 0;

    iter = timestamp / gdc->total_pts_dur;
    if (gdc->total_iter > 0 && iter >= gdc->total_iter) {
        iter = gdc->total_iter - 1;
        in_loop_ts = gdc->total_pts_dur;
    } else {
        in_loop_ts = timestamp - iter * gdc->total_pts_dur;
    }

    if (flags & AVSEEK_FLAG_ANY) {
        int lo = 0, hi = gdc->nb_indexed_frames - 1;
        while (lo < hi) {
            int mid = lo + ((hi - lo + 1) >> 1);
            if (gdc->frames[mid].pts <= in_loop_ts)
                lo = mid;
            else
                hi = mid - 1;
        }
        if (!(flags & AVSEEK_FLAG_BACKWARD) && gdc->frames[lo].pts < in_loop_ts) {
            if (lo + 1 < gdc->nb_indexed_frames) {
                lo++;
            } else if ((gdc->total_iter < 0 || iter + 1 < gdc->total_iter) &&
                       iter < INT_MAX &&
                       iter < (INT64_MAX - gdc->frames[0].pts) / gdc->total_pts_dur) {
                iter++;
                lo = 0;
            }
        }
        target_idx = lo;
    } else {
        /* Only frame 0 of each loop resets the canvas (AV_PKT_FLAG_KEY). */
        if (!(flags & AVSEEK_FLAG_BACKWARD) && in_loop_ts > gdc->frames[0].pts &&
            (gdc->total_iter < 0 || iter + 1 < gdc->total_iter) &&
            iter < INT_MAX &&
            iter < (INT64_MAX - gdc->frames[0].pts) / gdc->total_pts_dur) {
            iter++;
        }
        target_idx = 0;
    }

    if (iter > INT_MAX)
        iter = INT_MAX;
    if (iter > (INT64_MAX - gdc->frames[target_idx].pts) / gdc->total_pts_dur)
        iter = (INT64_MAX - gdc->frames[target_idx].pts) / gdc->total_pts_dur;

    if (avio_seek(pb, gdc->frames[target_idx].pos, SEEK_SET) < 0)
        return -1;

    gdc->cur_frame_idx   = target_idx;
    gdc->iter_count      = (int)iter;
    gdc->loop_pts_offset = iter * gdc->total_pts_dur;
    avpriv_update_cur_dts(s, s->streams[0], gdc->frames[target_idx].pts + gdc->loop_pts_offset);
    return 0;
}

static int gif_read_close(AVFormatContext *s)
{
    GIFDemuxContext *gdc = s->priv_data;
    av_freep(&gdc->frames);
    return 0;
}

static const AVOption options[] = {
    { "min_delay"    , "minimum valid delay between frames (in hundredths of second)", offsetof(GIFDemuxContext, min_delay)    , AV_OPT_TYPE_INT, {.i64 = GIF_MIN_DELAY}    , 0, 100 * 60, AV_OPT_FLAG_DECODING_PARAM },
    { "max_gif_delay", "maximum valid delay between frames (in hundredths of seconds)", offsetof(GIFDemuxContext, max_delay)   , AV_OPT_TYPE_INT, {.i64 = 65535}            , 0, 65535   , AV_OPT_FLAG_DECODING_PARAM },
    { "default_delay", "default delay between frames (in hundredths of second)"      , offsetof(GIFDemuxContext, default_delay), AV_OPT_TYPE_INT, {.i64 = GIF_DEFAULT_DELAY}, 0, 100 * 60, AV_OPT_FLAG_DECODING_PARAM },
    { "ignore_loop"  , "ignore loop setting (netscape extension)"                    , offsetof(GIFDemuxContext, ignore_loop)  , AV_OPT_TYPE_BOOL,{.i64 = 1}                , 0,        1, AV_OPT_FLAG_DECODING_PARAM },
    { NULL },
};

static const AVClass demuxer_class = {
    .class_name = "GIF demuxer",
    .item_name  = av_default_item_name,
    .option     = options,
    .version    = LIBAVUTIL_VERSION_INT,
    .category   = AV_CLASS_CATEGORY_DEMUXER,
};

const FFInputFormat ff_gif_demuxer = {
    .p.name         = "gif",
    .p.long_name    = NULL_IF_CONFIG_SMALL("CompuServe Graphics Interchange Format (GIF)"),
    .p.flags        = AVFMT_GENERIC_INDEX,
    .p.extensions   = "gif",
    .p.priv_class   = &demuxer_class,
    .priv_data_size = sizeof(GIFDemuxContext),
    .read_probe     = gif_probe,
    .read_header    = gif_read_header,
    .read_packet    = gif_read_packet,
    .read_seek      = gif_read_seek,
    .read_close     = gif_read_close,
};
