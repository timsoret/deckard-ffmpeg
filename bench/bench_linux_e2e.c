/*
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

/*
 * Portable POSIX library-level benchmark & bit-exact parity harness for
 * same-compiler, zero-PGO Upstream vs Deckard real-footage A/B testing.
 */
#define _POSIX_C_SOURCE 200809L
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libavutil/cpu.h>
#include <libavutil/imgutils.h>
#include <libavutil/mem.h>
#include <libavutil/opt.h>
#include <libavutil/pixdesc.h>
#include <libavutil/samplefmt.h>
#include <libswscale/swscale.h>

static double now_ms(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (double)ts.tv_sec * 1000.0 + (double)ts.tv_nsec * 1e-6;
}

static uint64_t fnv1a_update(uint64_t h, const uint8_t *data, size_t n)
{
    for (size_t i = 0; i < n; i++) {
        h ^= data[i];
        h *= 1099511628211ULL;
    }
    return h;
}

static uint64_t hash_frame(uint64_t h, const AVFrame *f)
{
    const AVPixFmtDescriptor *desc = av_pix_fmt_desc_get((enum AVPixelFormat)f->format);
    if (!desc)
        return h;
    int planes = av_pix_fmt_count_planes((enum AVPixelFormat)f->format);
    for (int p = 0; p < planes; p++) {
        int line_bytes = av_image_get_linesize((enum AVPixelFormat)f->format, f->width, p);
        int rows = (p == 1 || p == 2) ? AV_CEIL_RSHIFT(f->height, desc->log2_chroma_h) : f->height;
        if (line_bytes <= 0 || !f->data[p])
            continue;
        for (int y = 0; y < rows; y++)
            h = fnv1a_update(h, f->data[p] + (size_t)y * (size_t)f->linesize[p], (size_t)line_bytes);
    }
    return h;
}

static int find_video_stream(AVFormatContext *fmt)
{
    for (unsigned i = 0; i < fmt->nb_streams; i++) {
        if (fmt->streams[i]->codecpar->codec_type == AVMEDIA_TYPE_VIDEO)
            return (int)i;
    }
    return -1;
}

static int cmd_probe(const char *path)
{
    AVFormatContext *fmt = NULL;
    double t0 = now_ms();
    int ret = avformat_open_input(&fmt, path, NULL, NULL);
    if (ret < 0) {
        fprintf(stderr, "avformat_open_input failed: %d\n", ret);
        return 1;
    }
    ret = avformat_find_stream_info(fmt, NULL);
    double dt = now_ms() - t0;
    if (ret < 0) {
        fprintf(stderr, "avformat_find_stream_info failed: %d\n", ret);
        avformat_close_input(&fmt);
        return 1;
    }
    int vs = find_video_stream(fmt);
    int w = vs >= 0 ? fmt->streams[vs]->codecpar->width : 0;
    int h = vs >= 0 ? fmt->streams[vs]->codecpar->height : 0;
    int pfmt = vs >= 0 ? fmt->streams[vs]->codecpar->format : -1;
    avformat_close_input(&fmt);
    printf("RESULT ms=%.3f fps=0.00 hash=%dx%d:%d\n", dt, w, h, pfmt);
    return 0;
}

static int cmd_decode(const char *path, int threads, int max_frames, const char *decoder_name, int force_slice)
{
    AVFormatContext *fmt = NULL;
    AVCodecContext *ctx = NULL;
    AVPacket *pkt = NULL;
    AVFrame *frm = NULL;
    int ret = 0, vs = -1, decoded = 0;
    uint64_t h = 14695981039346656037ULL;

    if (avformat_open_input(&fmt, path, NULL, NULL) < 0)
        return 1;
    if (avformat_find_stream_info(fmt, NULL) < 0) {
        avformat_close_input(&fmt);
        return 1;
    }
    vs = find_video_stream(fmt);
    if (vs < 0) {
        avformat_close_input(&fmt);
        return 1;
    }
    const AVCodec *dec = (decoder_name && decoder_name[0] && strcmp(decoder_name, "auto") != 0)
                         ? avcodec_find_decoder_by_name(decoder_name)
                         : avcodec_find_decoder(fmt->streams[vs]->codecpar->codec_id);
    if (!dec) {
        fprintf(stderr, "decoder not found\n");
        avformat_close_input(&fmt);
        return 1;
    }
    ctx = avcodec_alloc_context3(dec);
    if (!ctx || avcodec_parameters_to_context(ctx, fmt->streams[vs]->codecpar) < 0)
        goto fail;
    ctx->thread_count = threads;
    if (force_slice)
        ctx->thread_type = FF_THREAD_SLICE;
    if (avcodec_open2(ctx, dec, NULL) < 0)
        goto fail;
    pkt = av_packet_alloc();
    frm = av_frame_alloc();
    if (!pkt || !frm)
        goto fail;

    double t0 = now_ms();
    while (decoded < max_frames && av_read_frame(fmt, pkt) >= 0) {
        if (pkt->stream_index == vs) {
            if (avcodec_send_packet(ctx, pkt) >= 0) {
                while (decoded < max_frames && (ret = avcodec_receive_frame(ctx, frm)) == 0) {
                    if (decoded < 16)
                        h = hash_frame(h, frm);
                    decoded++;
                    av_frame_unref(frm);
                }
            }
        }
        av_packet_unref(pkt);
    }
    if (decoded < max_frames) {
        avcodec_send_packet(ctx, NULL);
        while (decoded < max_frames && avcodec_receive_frame(ctx, frm) == 0) {
            if (decoded < 16)
                h = hash_frame(h, frm);
            decoded++;
            av_frame_unref(frm);
        }
    }
    double dt = now_ms() - t0;
    double fps = dt > 0.0 ? ((double)decoded * 1000.0 / dt) : 0.0;
    printf("RESULT ms=%.3f fps=%.2f hash=%016llx frames=%d\n",
           dt, fps, (unsigned long long)h, decoded);

    av_frame_free(&frm);
    av_packet_free(&pkt);
    avcodec_free_context(&ctx);
    avformat_close_input(&fmt);
    return decoded > 0 ? 0 : 1;

fail:
    av_frame_free(&frm);
    av_packet_free(&pkt);
    avcodec_free_context(&ctx);
    avformat_close_input(&fmt);
    return 1;
}

static int cmd_seek_exact(const char *path, double target_sec, int threads, const char *decoder_name)
{
    AVFormatContext *fmt = NULL;
    AVCodecContext *ctx = NULL;
    AVPacket *pkt = NULL;
    AVFrame *frm = NULL;
    int vs = -1, found = 0;
    uint64_t h = 14695981039346656037ULL;
    int64_t landed_pts = AV_NOPTS_VALUE;

    if (avformat_open_input(&fmt, path, NULL, NULL) < 0)
        return 1;
    if (avformat_find_stream_info(fmt, NULL) < 0) {
        avformat_close_input(&fmt);
        return 1;
    }
    vs = find_video_stream(fmt);
    if (vs < 0) {
        avformat_close_input(&fmt);
        return 1;
    }
    AVStream *st = fmt->streams[vs];
    const AVCodec *dec = (decoder_name && decoder_name[0] && strcmp(decoder_name, "auto") != 0)
                         ? avcodec_find_decoder_by_name(decoder_name)
                         : avcodec_find_decoder(st->codecpar->codec_id);
    if (!dec) {
        avformat_close_input(&fmt);
        return 1;
    }
    ctx = avcodec_alloc_context3(dec);
    if (!ctx || avcodec_parameters_to_context(ctx, st->codecpar) < 0)
        goto fail;
    ctx->thread_count = threads;
    if (avcodec_open2(ctx, dec, NULL) < 0)
        goto fail;
    pkt = av_packet_alloc();
    frm = av_frame_alloc();
    if (!pkt || !frm)
        goto fail;

    int64_t target_ts = (int64_t)(target_sec / av_q2d(st->time_base));
    double t0 = now_ms();
    if (av_seek_frame(fmt, vs, target_ts, AVSEEK_FLAG_BACKWARD) < 0)
        goto fail;
    avcodec_flush_buffers(ctx);

    while (!found && av_read_frame(fmt, pkt) >= 0) {
        if (pkt->stream_index == vs) {
            int64_t pts = (pkt->pts != AV_NOPTS_VALUE) ? pkt->pts : pkt->dts;
            ctx->skip_frame = (pts != AV_NOPTS_VALUE && pts < target_ts)
                              ? AVDISCARD_NONREF : AVDISCARD_DEFAULT;
            if (avcodec_send_packet(ctx, pkt) >= 0) {
                while (avcodec_receive_frame(ctx, frm) == 0) {
                    int64_t fpts = frm->best_effort_timestamp;
                    if (fpts != AV_NOPTS_VALUE && fpts >= target_ts) {
                        h = hash_frame(h, frm);
                        landed_pts = fpts;
                        found = 1;
                        av_frame_unref(frm);
                        break;
                    }
                    av_frame_unref(frm);
                }
            }
        }
        av_packet_unref(pkt);
    }
    if (!found) {
        ctx->skip_frame = AVDISCARD_DEFAULT;
        avcodec_send_packet(ctx, NULL);
        while (avcodec_receive_frame(ctx, frm) == 0) {
            int64_t fpts = frm->best_effort_timestamp;
            if (fpts != AV_NOPTS_VALUE && fpts >= target_ts) {
                h = hash_frame(h, frm);
                landed_pts = fpts;
                found = 1;
                av_frame_unref(frm);
                break;
            }
            av_frame_unref(frm);
        }
    }
    double dt = now_ms() - t0;
    printf("RESULT ms=%.3f fps=0.00 hash=%016llx pts=%lld\n",
           dt, (unsigned long long)h, (long long)landed_pts);

    av_frame_free(&frm);
    av_packet_free(&pkt);
    avcodec_free_context(&ctx);
    avformat_close_input(&fmt);
    return found ? 0 : 1;

fail:
    av_frame_free(&frm);
    av_packet_free(&pkt);
    avcodec_free_context(&ctx);
    avformat_close_input(&fmt);
    return 1;
}

static int cmd_seek_mkv(const char *path, double target_sec)
{
    AVFormatContext *fmt = NULL;
    AVPacket *pkt = NULL;
    int vs = -1;
    int64_t landed_pts = AV_NOPTS_VALUE;

    if (avformat_open_input(&fmt, path, NULL, NULL) < 0)
        return 1;
    if (avformat_find_stream_info(fmt, NULL) < 0) {
        avformat_close_input(&fmt);
        return 1;
    }
    vs = find_video_stream(fmt);
    if (vs < 0) {
        avformat_close_input(&fmt);
        return 1;
    }
    AVStream *st = fmt->streams[vs];
    pkt = av_packet_alloc();
    if (!pkt) {
        avformat_close_input(&fmt);
        return 1;
    }
    int64_t target_ts = (int64_t)(target_sec / av_q2d(st->time_base));
    double t0 = now_ms();
    int ret = av_seek_frame(fmt, vs, target_ts, AVSEEK_FLAG_BACKWARD);
    if (ret >= 0) {
        while (av_read_frame(fmt, pkt) >= 0) {
            if (pkt->stream_index == vs) {
                landed_pts = (pkt->pts != AV_NOPTS_VALUE) ? pkt->pts : pkt->dts;
                av_packet_unref(pkt);
                break;
            }
            av_packet_unref(pkt);
        }
    }
    double dt = now_ms() - t0;
    av_packet_free(&pkt);
    avformat_close_input(&fmt);
    if (ret < 0 || landed_pts == AV_NOPTS_VALUE)
        return 1;
    printf("RESULT ms=%.3f fps=0.00 hash=%lld\n", dt, (long long)landed_pts);
    return 0;
}

static struct SwsContext *alloc_sws_ctx(int sw, int sh, enum AVPixelFormat sfmt,
                                        int dw, int dh, enum AVPixelFormat dfmt,
                                        int flags, int threads)
{
    if (threads <= 1)
        return sws_getContext(sw, sh, sfmt, dw, dh, dfmt, flags, NULL, NULL, NULL);
    struct SwsContext *sws = sws_alloc_context();
    if (!sws)
        return NULL;
    av_opt_set_int(sws, "srcw", sw, 0);
    av_opt_set_int(sws, "srch", sh, 0);
    av_opt_set_int(sws, "src_format", sfmt, 0);
    av_opt_set_int(sws, "dstw", dw, 0);
    av_opt_set_int(sws, "dsth", dh, 0);
    av_opt_set_int(sws, "dst_format", dfmt, 0);
    av_opt_set_int(sws, "sws_flags", flags, 0);
    av_opt_set_int(sws, "threads", threads, 0);
    if (sws_init_context(sws, NULL, NULL) < 0) {
        sws_freeContext(sws);
        return NULL;
    }
    return sws;
}

static int cmd_swscale(const char *raw_path, const char *mode, int iters, int threads)
{
    const int sw = 3840, sh = 2160;
    const enum AVPixelFormat sfmt = AV_PIX_FMT_YUV420P10LE;
    int dw = 1920, dh = 1080;
    enum AVPixelFormat dfmt = AV_PIX_FMT_BGRA;
    int flags = SWS_BICUBIC | SWS_FULL_CHR_H_INT;

    if (strcmp(mode, "bgra_lanczos") == 0) {
        dfmt = AV_PIX_FMT_BGRA; flags = SWS_LANCZOS | SWS_FULL_CHR_H_INT;
    } else if (strcmp(mode, "bgra_bicubic_full") == 0) {
        dfmt = AV_PIX_FMT_BGRA; flags = SWS_BICUBIC | SWS_FULL_CHR_H_INT;
    } else if (strcmp(mode, "bgra_bicubic_half") == 0) {
        dfmt = AV_PIX_FMT_BGRA; flags = SWS_BICUBIC;
    } else if (strcmp(mode, "p010_bicubic") == 0) {
        dfmt = AV_PIX_FMT_P010LE; flags = SWS_BICUBIC;
    } else if (strcmp(mode, "nv12_bilinear") == 0) {
        dfmt = AV_PIX_FMT_NV12; flags = SWS_BILINEAR;
    } else {
        fprintf(stderr, "unknown swscale mode: %s\n", mode);
        return 1;
    }

    int src_buf_sz = av_image_get_buffer_size(sfmt, sw, sh, 1);
    uint8_t *src_buf = av_malloc((size_t)src_buf_sz);
    FILE *fp = fopen(raw_path, "rb");
    if (!src_buf || !fp || (int)fread(src_buf, 1, (size_t)src_buf_sz, fp) != src_buf_sz) {
        fprintf(stderr, "failed reading raw 4K frame %s\n", raw_path);
        if (fp) fclose(fp);
        av_free(src_buf);
        return 1;
    }
    fclose(fp);

    uint8_t *src_data[4] = {0};
    int src_ls[4] = {0};
    av_image_fill_arrays(src_data, src_ls, src_buf, sfmt, sw, sh, 1);

    uint8_t *dst_simd[4] = {0}, *dst_c[4] = {0};
    int dst_ls_s[4] = {0}, dst_ls_c[4] = {0};
    int dst_sz = av_image_alloc(dst_simd, dst_ls_s, dw, dh, dfmt, 64);
    int dst_sz_c = av_image_alloc(dst_c, dst_ls_c, dw, dh, dfmt, 64);
    if (dst_sz <= 0 || dst_sz_c <= 0)
        return 1;
    memset(dst_simd[0], 0, (size_t)dst_sz);
    memset(dst_c[0], 0, (size_t)dst_sz_c);

    /* Pure C reference via av_force_cpu_flags(0) */
    int orig_flags = av_get_cpu_flags();
    av_force_cpu_flags(0);
    struct SwsContext *sws_c = sws_getContext(sw, sh, sfmt, dw, dh, dfmt, flags, NULL, NULL, NULL);
    sws_scale(sws_c, (const uint8_t *const *)src_data, src_ls, 0, sh, dst_c, dst_ls_c);
    sws_freeContext(sws_c);

    /* Full SIMD run & timing */
    av_force_cpu_flags(orig_flags);
    struct SwsContext *sws = alloc_sws_ctx(sw, sh, sfmt, dw, dh, dfmt, flags, threads);
    if (!sws)
        return 1;
    sws_scale(sws, (const uint8_t *const *)src_data, src_ls, 0, sh, dst_simd, dst_ls_s);

    size_t diffs = 0;
    for (int i = 0; i < dst_sz; i++) {
        if (dst_simd[0][i] != dst_c[0][i])
            diffs++;
    }
    uint64_t h = fnv1a_update(14695981039346656037ULL, dst_simd[0], (size_t)dst_sz);

    double t0 = now_ms();
    for (int i = 0; i < iters; i++)
        sws_scale(sws, (const uint8_t *const *)src_data, src_ls, 0, sh, dst_simd, dst_ls_s);
    double dt = (now_ms() - t0) / (double)iters;

    printf("RESULT ms=%.3f fps=%.2f hash=%016llx c_diffs=%zu\n",
           dt, 1000.0 / dt, (unsigned long long)h, diffs);

    sws_freeContext(sws);
    av_freep(&dst_simd[0]);
    av_freep(&dst_c[0]);
    av_free(src_buf);
    return 0;
}

typedef struct GifMemBuf {
    const uint8_t *data;
    size_t size;
    size_t pos;
} GifMemBuf;

static int gif_mem_read(void *opaque, uint8_t *buf, int buf_size)
{
    GifMemBuf *m = (GifMemBuf *)opaque;
    size_t rem = m->size - m->pos;
    if (rem == 0)
        return AVERROR_EOF;
    size_t n = (size_t)buf_size < rem ? (size_t)buf_size : rem;
    memcpy(buf, m->data + m->pos, n);
    m->pos += n;
    return (int)n;
}

static int64_t gif_mem_seek(void *opaque, int64_t offset, int whence)
{
    GifMemBuf *m = (GifMemBuf *)opaque;
    if (whence == AVSEEK_SIZE)
        return (int64_t)m->size;
    int64_t np = 0;
    if (whence == SEEK_SET)
        np = offset;
    else if (whence == SEEK_CUR)
        np = (int64_t)m->pos + offset;
    else if (whence == SEEK_END)
        np = (int64_t)m->size + offset;
    else
        return AVERROR(EINVAL);
    if (np < 0 || (size_t)np > m->size)
        return AVERROR(EINVAL);
    m->pos = (size_t)np;
    return np;
}

static int cmd_gif_mem(const char *path, int threads, int e2e, int iters)
{
    FILE *fp = fopen(path, "rb");
    if (!fp)
        return 1;
    fseek(fp, 0, SEEK_END);
    long sz = ftell(fp);
    fseek(fp, 0, SEEK_SET);
    if (sz <= 0) {
        fclose(fp);
        return 1;
    }
    uint8_t *raw = malloc((size_t)sz + 64);
    if (!raw) {
        fclose(fp);
        return 1;
    }
    size_t got = fread(raw, 1, (size_t)sz, fp);
    fclose(fp);
    memset(raw + got, 0, 64);

    const AVInputFormat *ifmt = av_find_input_format("gif");
    const AVCodec *codec = avcodec_find_decoder(AV_CODEC_ID_GIF);
    if (!ifmt || !codec) {
        free(raw);
        return 1;
    }

    AVPacket **pkts = NULL;
    int npkts = 0, cap = 64;
    if (!e2e) {
        GifMemBuf mb = { raw, got, 0 };
        uint8_t *iobuf = av_malloc(65536);
        AVIOContext *avio = avio_alloc_context(iobuf, 65536, 0, &mb, gif_mem_read, NULL, gif_mem_seek);
        AVFormatContext *fmt = avformat_alloc_context();
        fmt->pb = avio;
        fmt->flags |= AVFMT_FLAG_CUSTOM_IO;
        if (avformat_open_input(&fmt, "mem.gif", ifmt, NULL) < 0) {
            av_freep(&avio->buffer);
            avio_context_free(&avio);
            free(raw);
            return 1;
        }
        pkts = malloc(sizeof(AVPacket *) * (size_t)cap);
        for (;;) {
            AVPacket *p = av_packet_alloc();
            if (av_read_frame(fmt, p) < 0) {
                av_packet_free(&p);
                break;
            }
            if (npkts == cap) {
                cap *= 2;
                pkts = realloc(pkts, sizeof(AVPacket *) * (size_t)cap);
            }
            pkts[npkts++] = p;
        }
        avformat_close_input(&fmt);
        av_freep(&avio->buffer);
        avio_context_free(&avio);
    }

    uint64_t hash = 14695981039346656037ULL;
    uint64_t total_px = 0;
    int frames_once = 0;
    double t0 = 0.0;

    for (int it = -1; it < iters; it++) {
        if (it == 0)
            t0 = now_ms();
        AVCodecContext *ctx = avcodec_alloc_context3(codec);
        ctx->thread_count = threads;
        if (threads > 1)
            ctx->thread_type = FF_THREAD_FRAME;
        av_opt_set_int(ctx->priv_data, "trans_color", 0, 0);
        if (avcodec_open2(ctx, codec, NULL) < 0) {
            avcodec_free_context(&ctx);
            break;
        }
        AVFrame *f = av_frame_alloc();
        int fcnt = 0;
        uint64_t px = 0;

        if (!e2e) {
            for (int i = 0; i <= npkts; i++) {
                if (avcodec_send_packet(ctx, i < npkts ? pkts[i] : NULL) < 0 && i < npkts)
                    continue;
                while (avcodec_receive_frame(ctx, f) == 0) {
                    fcnt++;
                    px += (uint64_t)f->width * (uint64_t)f->height;
                    if (it == -1) {
                        for (int y = 0; y < f->height; y++)
                            hash = fnv1a_update(hash, f->data[0] + (size_t)y * (size_t)f->linesize[0],
                                                (size_t)f->width * 4u);
                    }
                    av_frame_unref(f);
                }
            }
        } else {
            GifMemBuf mb = { raw, got, 0 };
            uint8_t *iobuf = av_malloc(65536);
            AVIOContext *avio = avio_alloc_context(iobuf, 65536, 0, &mb, gif_mem_read, NULL, gif_mem_seek);
            AVFormatContext *fmt = avformat_alloc_context();
            fmt->pb = avio;
            fmt->flags |= AVFMT_FLAG_CUSTOM_IO;
            if (avformat_open_input(&fmt, "mem.gif", ifmt, NULL) >= 0) {
                AVPacket *pkt = av_packet_alloc();
                while (av_read_frame(fmt, pkt) >= 0) {
                    if (avcodec_send_packet(ctx, pkt) >= 0) {
                        while (avcodec_receive_frame(ctx, f) == 0) {
                            fcnt++;
                            px += (uint64_t)f->width * (uint64_t)f->height;
                            if (it == -1) {
                                for (int y = 0; y < f->height; y++)
                                    hash = fnv1a_update(hash, f->data[0] + (size_t)y * (size_t)f->linesize[0],
                                                        (size_t)f->width * 4u);
                            }
                            av_frame_unref(f);
                        }
                    }
                    av_packet_unref(pkt);
                }
                avcodec_send_packet(ctx, NULL);
                while (avcodec_receive_frame(ctx, f) == 0) {
                    fcnt++;
                    px += (uint64_t)f->width * (uint64_t)f->height;
                    if (it == -1) {
                        for (int y = 0; y < f->height; y++)
                            hash = fnv1a_update(hash, f->data[0] + (size_t)y * (size_t)f->linesize[0],
                                                (size_t)f->width * 4u);
                    }
                    av_frame_unref(f);
                }
                av_packet_free(&pkt);
                avformat_close_input(&fmt);
            }
            av_freep(&avio->buffer);
            avio_context_free(&avio);
        }

        if (it == -1) {
            frames_once = fcnt;
            total_px = px;
        }
        av_frame_free(&f);
        avcodec_free_context(&ctx);
    }

    double dt = (now_ms() - t0) / (double)(iters > 0 ? iters : 1);
    double mpix_s = dt > 0.0 ? ((double)total_px / 1e6) / (dt / 1000.0) : 0.0;
    printf("RESULT ms=%.3f fps=%.2f hash=%016llx frames=%d mpix_s=%.1f\n",
           dt, mpix_s, (unsigned long long)hash, frames_once, mpix_s);

    if (pkts) {
        for (int i = 0; i < npkts; i++)
            av_packet_free(&pkts[i]);
        free(pkts);
    }
    free(raw);
    return 0;
}

static uint64_t hash_audio_frame(uint64_t h, const AVFrame *f)
{
    int bps = av_get_bytes_per_sample((enum AVSampleFormat)f->format);
    int planar = av_sample_fmt_is_planar((enum AVSampleFormat)f->format);
    int ch = f->ch_layout.nb_channels;
    if (bps <= 0 || ch <= 0)
        return h;
    if (planar) {
        size_t sz = (size_t)f->nb_samples * (size_t)bps;
        for (int c = 0; c < ch; c++)
            if (f->extended_data[c])
                h = fnv1a_update(h, f->extended_data[c], sz);
    } else {
        size_t sz = (size_t)f->nb_samples * (size_t)bps * (size_t)ch;
        if (f->data[0])
            h = fnv1a_update(h, f->data[0], sz);
    }
    return h;
}

static int cmd_audio_mem(const char *path, int threads, int iters)
{
    AVFormatContext *fmt = NULL;
    if (avformat_open_input(&fmt, path, NULL, NULL) < 0)
        return 1;
    if (avformat_find_stream_info(fmt, NULL) < 0) {
        avformat_close_input(&fmt);
        return 1;
    }
    int si = -1;
    for (unsigned i = 0; i < fmt->nb_streams; i++) {
        if (fmt->streams[i]->codecpar->codec_type == AVMEDIA_TYPE_AUDIO) {
            si = (int)i;
            break;
        }
    }
    if (si < 0) {
        avformat_close_input(&fmt);
        return 1;
    }
    int cap = 1024, npkts = 0;
    AVPacket **pkts = malloc(sizeof(*pkts) * (size_t)cap);
    AVPacket *tmp = av_packet_alloc();
    if (!pkts || !tmp) {
        free(pkts);
        av_packet_free(&tmp);
        avformat_close_input(&fmt);
        return 1;
    }
    while (av_read_frame(fmt, tmp) >= 0) {
        if (tmp->stream_index == si) {
            if (npkts == cap) {
                cap *= 2;
                AVPacket **np = realloc(pkts, sizeof(*pkts) * (size_t)cap);
                if (!np) break;
                pkts = np;
            }
            pkts[npkts] = av_packet_alloc();
            av_packet_move_ref(pkts[npkts], tmp);
            npkts++;
        } else {
            av_packet_unref(tmp);
        }
    }
    av_packet_free(&tmp);

    const AVCodec *dec = avcodec_find_decoder(fmt->streams[si]->codecpar->codec_id);
    if (!dec || npkts == 0) {
        for (int i = 0; i < npkts; i++) av_packet_free(&pkts[i]);
        free(pkts);
        avformat_close_input(&fmt);
        return 1;
    }

    uint64_t ref_hash = 14695981039346656037ULL;
    int64_t total_samples = 0;
    double t0 = 0.0;
    if (iters < 1) iters = 1;

    for (int it = -1; it < iters; it++) {
        if (it == 0)
            t0 = now_ms();
        AVCodecContext *ctx = avcodec_alloc_context3(dec);
        avcodec_parameters_to_context(ctx, fmt->streams[si]->codecpar);
        ctx->thread_count = threads;
        if (avcodec_open2(ctx, dec, NULL) < 0) {
            avcodec_free_context(&ctx);
            break;
        }
        AVFrame *frm = av_frame_alloc();
        int64_t samps = 0;
        for (int i = 0; i <= npkts; i++) {
            if (avcodec_send_packet(ctx, i < npkts ? pkts[i] : NULL) < 0 && i < npkts)
                continue;
            while (avcodec_receive_frame(ctx, frm) == 0) {
                if (it == -1)
                    ref_hash = hash_audio_frame(ref_hash, frm);
                samps += frm->nb_samples;
                av_frame_unref(frm);
            }
        }
        if (it == -1)
            total_samples = samps;
        av_frame_free(&frm);
        avcodec_free_context(&ctx);
    }

    double dt = (now_ms() - t0) / (double)iters;
    double msps = dt > 0.0 ? ((double)total_samples / (dt * 1000.0)) : 0.0;
    printf("RESULT ms=%.3f fps=%.2f hash=%016llx samples=%lld\n",
           dt, msps, (unsigned long long)ref_hash, (long long)total_samples);

    for (int i = 0; i < npkts; i++)
        av_packet_free(&pkts[i]);
    free(pkts);
    avformat_close_input(&fmt);
    return total_samples > 0 ? 0 : 1;
}

int main(int argc, char **argv)
{
    av_log_set_level(AV_LOG_ERROR);
    if (argc < 3) {
        fprintf(stderr, "Usage: %s <probe|decode|decode-slice|seek-exact|seek-mkv|swscale|gif-mem|audio-mem> ...\n", argv[0]);
        return 2;
    }
    if (strcmp(argv[1], "probe") == 0)
        return cmd_probe(argv[2]);
    if (strcmp(argv[1], "decode") == 0 && argc >= 5)
        return cmd_decode(argv[2], atoi(argv[3]), atoi(argv[4]), argc >= 6 ? argv[5] : "auto", 0);
    if (strcmp(argv[1], "decode-slice") == 0 && argc >= 5)
        return cmd_decode(argv[2], atoi(argv[3]), atoi(argv[4]), argc >= 6 ? argv[5] : "auto", 1);
    if (strcmp(argv[1], "seek-exact") == 0 && argc >= 5)
        return cmd_seek_exact(argv[2], atof(argv[3]), atoi(argv[4]), argc >= 6 ? argv[5] : "auto");
    if (strcmp(argv[1], "seek-mkv") == 0 && argc >= 4)
        return cmd_seek_mkv(argv[2], atof(argv[3]));
    if (strcmp(argv[1], "swscale") == 0 && argc >= 5)
        return cmd_swscale(argv[2], argv[3], atoi(argv[4]), argc >= 6 ? atoi(argv[5]) : 1);
    if (strcmp(argv[1], "gif-mem") == 0 && argc >= 6)
        return cmd_gif_mem(argv[2], atoi(argv[3]), atoi(argv[4]), atoi(argv[5]));
    if (strcmp(argv[1], "audio-mem") == 0 && argc >= 5)
        return cmd_audio_mem(argv[2], atoi(argv[3]), atoi(argv[4]));
    fprintf(stderr, "Invalid arguments\n");
    return 2;
}
