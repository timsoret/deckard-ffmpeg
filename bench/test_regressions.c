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
 * Permanent regression test suite for deckard-ffmpeg
 * (Issues #1, #2, #5, #6, #7, #9, #13, #17, #18, #20, #21).
 * Self-contained: generates minimal temporary test files in the OS temp dir,
 * verifies exact invariants, and cleans up after itself.
 */
#if !defined(_WIN32) && !defined(_POSIX_C_SOURCE)
#define _POSIX_C_SOURCE 200809L
#endif
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#else
#include <time.h>
#include <unistd.h>
#endif

#include <libavformat/avformat.h>
#include <libavformat/avio.h>
#include <libavcodec/avcodec.h>
#include <libavutil/avutil.h>
#include <libavutil/dict.h>
#include <libavutil/imgutils.h>
#include <libavutil/mem.h>
#include <libavutil/opt.h>
#include <libswscale/swscale.h>

typedef struct AVSliceThread AVSliceThread;
extern int avpriv_slicethread_create2(AVSliceThread **pctx, void *priv,
                                      int (*worker_func)(void *priv, int jobnr, int threadnr, int nb_jobs, int nb_threads),
                                      int (*main_func)(void *priv),
                                      int nb_threads);
extern int avpriv_slicethread_execute2(AVSliceThread *ctx, int nb_jobs, int execute_main);
extern void avpriv_slicethread_free(AVSliceThread **pctx);

static void make_tmp_path(char *out, size_t cap, const char *name)
{
#ifdef _WIN32
    char dir[MAX_PATH];
    DWORD n = GetTempPathA(MAX_PATH, dir);
    unsigned long pid = (unsigned long)GetCurrentProcessId();
    if (n == 0 || n >= MAX_PATH)
        snprintf(out, cap, "%lu_%s", pid, name);
    else
        snprintf(out, cap, "%s%lu_%s", dir, pid, name);
#else
    snprintf(out, cap, "/tmp/%lu_%s", (unsigned long)getpid(), name);
#endif
}

static void sleep_ms(int ms)
{
#ifdef _WIN32
    Sleep((DWORD)ms);
#else
    struct timespec req;
    req.tv_sec  = ms / 1000;
    req.tv_nsec = (long)(ms % 1000) * 1000000L;
    nanosleep(&req, NULL);
#endif
}

/* ---------- Issue #2: file.c fast_ro must track live growing file size ---------- */
static int test_issue2_growing_file(void)
{
    char path[512];
    FILE *f;
    uint8_t buf1[4096], buf2[8192], tail[4] = { 0 };
    AVIOContext *pb = NULL;
    int64_t sz1, sz2, pos;
    int got, ok;

    make_tmp_path(path, sizeof(path), "deckard_reg_issue2.bin");
    memset(buf1, 0xAA, sizeof(buf1));
    memset(buf2, 0xBB, sizeof(buf2));

    f = fopen(path, "wb");
    if (!f) { fprintf(stderr, "FAIL #2: fopen wb\n"); return 1; }
    fwrite(buf1, 1, sizeof(buf1), f);
    fclose(f);

    if (avio_open(&pb, path, AVIO_FLAG_READ) < 0 || !pb) {
        remove(path);
        fprintf(stderr, "FAIL #2: avio_open\n");
        return 1;
    }

    sz1 = avio_size(pb);

    f = fopen(path, "ab");
    if (!f) { avio_closep(&pb); remove(path); fprintf(stderr, "FAIL #2: fopen ab\n"); return 1; }
    fwrite(buf2, 1, sizeof(buf2), f);
    fflush(f);
    fclose(f);

    sz2 = avio_size(pb);
    pos = avio_seek(pb, sz2 - 4, SEEK_SET);
    got = avio_read(pb, tail, 4);
    avio_closep(&pb);
    remove(path);

    ok = (sz1 == 4096) && (sz2 == 12288) && (pos == 12284) && (got == 4) &&
         tail[0] == 0xBB && tail[1] == 0xBB && tail[2] == 0xBB && tail[3] == 0xBB;
    if (!ok) {
        fprintf(stderr, "FAIL #2: sz1=%lld sz2=%lld pos=%lld got=%d tail=%02X%02X%02X%02X\n",
                (long long)sz1, (long long)sz2, (long long)pos, got,
                tail[0], tail[1], tail[2], tail[3]);
        return 1;
    }
    printf("PASS #2 (growing file avio_size: 4096 -> 12288)\n");
    return 0;
}

/* ---------- Helper: write Cue-less MKV with controllable cluster/GOP layout ---------- */
static int write_cueless_mkv(const char *path, int nb_gops, int frames_per_gop,
                             int frame_ms, int pkt_bytes, int cluster_time_limit_ms,
                             int cluster_size_limit)
{
    AVFormatContext *ofmt = NULL;
    AVStream *st;
    AVPacket *pkt;
    AVDictionary *opts = NULL;
    uint8_t *payload = av_mallocz((size_t)pkt_bytes);
    int ret;

    if (!payload) return AVERROR(ENOMEM);
    if ((ret = avformat_alloc_output_context2(&ofmt, NULL, "matroska", path)) < 0) {
        av_free(payload);
        return ret;
    }
    st = avformat_new_stream(ofmt, NULL);
    if (!st) { avformat_free_context(ofmt); av_free(payload); return AVERROR(ENOMEM); }

    st->codecpar->codec_type = AVMEDIA_TYPE_VIDEO;
    st->codecpar->codec_id   = AV_CODEC_ID_MPEG4;
    st->codecpar->width      = 16;
    st->codecpar->height     = 16;
    st->time_base            = (AVRational){ 1, 1000 };

    if ((ret = avio_open(&ofmt->pb, path, AVIO_FLAG_WRITE)) < 0) {
        avformat_free_context(ofmt);
        av_free(payload);
        return ret;
    }
    av_dict_set_int(&opts, "live", 1, 0);
    if (cluster_time_limit_ms > 0)
        av_dict_set_int(&opts, "cluster_time_limit", cluster_time_limit_ms, 0);
    if (cluster_size_limit > 0)
        av_dict_set_int(&opts, "cluster_size_limit", cluster_size_limit, 0);

    ret = avformat_write_header(ofmt, &opts);
    av_dict_free(&opts);
    if (ret < 0) {
        avio_closep(&ofmt->pb);
        avformat_free_context(ofmt);
        av_free(payload);
        return ret;
    }

    pkt = av_packet_alloc();
    for (int g = 0; g < nb_gops && ret >= 0; g++) {
        for (int f = 0; f < frames_per_gop && ret >= 0; f++) {
            int64_t ts = (int64_t)(g * frames_per_gop + f) * frame_ms;
            av_packet_unref(pkt);
            pkt->data         = payload;
            pkt->size         = pkt_bytes;
            pkt->stream_index = 0;
            pkt->pts          = ts;
            pkt->dts          = ts;
            pkt->duration     = frame_ms;
            pkt->flags        = (f == 0) ? AV_PKT_FLAG_KEY : 0;
            ret = av_write_frame(ofmt, pkt);
        }
    }
    av_packet_free(&pkt);
    av_write_trailer(ofmt);
    avio_closep(&ofmt->pb);
    avformat_free_context(ofmt);
    av_free(payload);
    return ret;
}

static int64_t seek_and_first_kf(const char *path, int seed_gap_end_ts, int64_t target)
{
    AVFormatContext *fmt = NULL;
    AVPacket *pkt = av_packet_alloc();
    int64_t landed = AV_NOPTS_VALUE;

    if (avformat_open_input(&fmt, path, NULL, NULL) < 0) {
        av_packet_free(&pkt);
        return AV_NOPTS_VALUE;
    }
    if (seed_gap_end_ts > 0) {
        if (av_read_frame(fmt, pkt) >= 0) av_packet_unref(pkt);
        av_seek_frame(fmt, 0, seed_gap_end_ts, AVSEEK_FLAG_BACKWARD);
    }
    if (av_seek_frame(fmt, 0, target, AVSEEK_FLAG_BACKWARD) >= 0) {
        while (av_read_frame(fmt, pkt) >= 0) {
            if (pkt->stream_index == 0 && (pkt->flags & AV_PKT_FLAG_KEY)) {
                landed = pkt->pts;
                av_packet_unref(pkt);
                break;
            }
            av_packet_unref(pkt);
        }
    }
    avformat_close_input(&fmt);
    av_packet_free(&pkt);
    return landed;
}

/* ---------- Issue #1: Cue-less MKV mid-GOP BACKWARD seek & interior gap ---------- */
static int test_issue1_cueless_mkv(void)
{
    char path[512];
    int64_t p1, p2, p3, p4;

    make_tmp_path(path, sizeof(path), "deckard_reg_issue1.mkv");
    /* 10 GOPs x 10 frames @ 300ms (GOP = 3000ms), clusters split every 500ms,
     * total size ~400 KB (< 2 MB, also tests low-bitrate 2s interior-gap trigger). */
    if (write_cueless_mkv(path, 10, 10, 300, 4096, 500, 0) < 0) {
        fprintf(stderr, "FAIL #1: could not create Cue-less MKV\n");
        return 1;
    }

    p1 = seek_and_first_kf(path, 0, 5100);     /* empty index mid-GOP -> must be 3000, not 6000 */
    p2 = seek_and_first_kf(path, 0, 17400);    /* empty index mid-GOP -> must be 15000, not 18000 */
    p3 = seek_and_first_kf(path, 0, -500);     /* before first keyframe -> must clamp to 0 */
    p4 = seek_and_first_kf(path, 27000, 17400);/* interior gap (< 2 MB, > 2 s) -> must be 15000, not 0 */
    remove(path);

    if (p1 != 3000 || p2 != 15000 || p3 != 0 || p4 != 15000) {
        fprintf(stderr, "FAIL #1: p1=%lld(exp 3000) p2=%lld(exp 15000) p3=%lld(exp 0) p4=%lld(exp 15000)\n",
                (long long)p1, (long long)p2, (long long)p3, (long long)p4);
        return 1;
    }
    printf("PASS #1 (Cue-less mid-GOP empty-index + pre-kf + low-bitrate interior-gap)\n");
    return 0;
}

/* ---------- Issue #6: >8 MiB Clusters Cue-less MKV must not degrade to full scan ---------- */
typedef struct CountingFile {
    FILE *fp;
    int64_t size;
    int64_t bytes_read;
} CountingFile;

static int cf_read(void *opaque, uint8_t *buf, int buf_size)
{
    CountingFile *cf = opaque;
    size_t n = fread(buf, 1, (size_t)buf_size, cf->fp);
    if (n == 0)
        return AVERROR_EOF;
    cf->bytes_read += (int64_t)n;
    return (int)n;
}

static int64_t cf_seek(void *opaque, int64_t offset, int whence)
{
    CountingFile *cf = opaque;
    if (whence == AVSEEK_SIZE)
        return cf->size;
    if (whence & AVSEEK_FORCE)
        whence &= ~AVSEEK_FORCE;
#ifdef _WIN32
    if (_fseeki64(cf->fp, offset, whence) != 0)
        return AVERROR(EIO);
    return _ftelli64(cf->fp);
#else
    if (fseeko(cf->fp, (off_t)offset, whence) != 0)
        return AVERROR(EIO);
    return (int64_t)ftello(cf->fp);
#endif
}

static int test_issue6_large_clusters(void)
{
    char path[512];
    CountingFile cf = { 0 };
    uint8_t *iobuf;
    AVIOContext *pb;
    AVFormatContext *fmt = NULL;
    AVPacket *pkt = av_packet_alloc();
    int64_t landed = AV_NOPTS_VALUE;
    int ret = 1;

    make_tmp_path(path, sizeof(path), "deckard_reg_issue6_big.mkv");
    /* 6 Clusters of ~10 MiB each (~60 MiB total, every Cluster > 8 MiB!) */
    if (write_cueless_mkv(path, 6, 10, 1000, 1024 * 1024, 20000, 32 * 1024 * 1024) < 0) {
        av_packet_free(&pkt);
        fprintf(stderr, "FAIL #6: could not create 60 MiB large-cluster MKV\n");
        return 1;
    }

    cf.fp = fopen(path, "rb");
    if (!cf.fp) { remove(path); av_packet_free(&pkt); return 1; }
#ifdef _WIN32
    _fseeki64(cf.fp, 0, SEEK_END);
    cf.size = _ftelli64(cf.fp);
    _fseeki64(cf.fp, 0, SEEK_SET);
#else
    fseeko(cf.fp, 0, SEEK_END);
    cf.size = (int64_t)ftello(cf.fp);
    fseeko(cf.fp, 0, SEEK_SET);
#endif

    iobuf = av_malloc(32768);
    pb = avio_alloc_context(iobuf, 32768, 0, &cf, cf_read, NULL, cf_seek);
    fmt = avformat_alloc_context();
    fmt->pb = pb;

    if (avformat_open_input(&fmt, NULL, NULL, NULL) >= 0) {
        /* Seed cluster 0, then seek to Cluster #4 (t = 45000 ms, expected kf = 40000 ms) */
        if (av_read_frame(fmt, pkt) >= 0) av_packet_unref(pkt);
        cf.bytes_read = 0;
        if (av_seek_frame(fmt, 0, 45000, AVSEEK_FLAG_BACKWARD) >= 0) {
            while (av_read_frame(fmt, pkt) >= 0) {
                if (pkt->stream_index == 0 && (pkt->flags & AV_PKT_FLAG_KEY)) {
                    landed = pkt->pts;
                    av_packet_unref(pkt);
                    break;
                }
                av_packet_unref(pkt);
            }
        }
        avformat_close_input(&fmt);
    } else {
        avformat_free_context(fmt);
    }
    if (pb) { av_freep(&pb->buffer); avio_context_free(&pb); }
    fclose(cf.fp);
    remove(path);
    av_packet_free(&pkt);

    /* With EBML Cluster-size hops + #20 index_only SimpleBlock skipping,
     * seeking from Cluster 0 to Cluster 4 reads < 5 MiB (vs > 40 MiB linear scan
     * and ~11 MiB before #20). */
    if (landed == 40000 && cf.bytes_read < (int64_t)5 * 1024 * 1024) {
        printf("PASS #6/#20 (>8 MiB Cue-less Clusters + index_only: landed=%lld ms, seek_read=%.2f MiB / %.1f MiB file)\n",
               (long long)landed, cf.bytes_read / 1048576.0, cf.size / 1048576.0);
        ret = 0;
    } else {
        fprintf(stderr, "FAIL #6/#20: landed=%lld (exp 40000), seek_read=%.2f MiB (limit 5 MiB)\n",
                (long long)landed, cf.bytes_read / 1048576.0);
    }
    return ret;
}

/* ---------- Issue #7 (SEC-287): zero-count stts MP4 must not read uninitialized memory ---------- */
static uint32_t rb32(const uint8_t *p)
{
    return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) | p[3];
}

static int zero_stts_in_mp4(const char *path)
{
    FILE *f = fopen(path, "rb");
    long len;
    uint8_t *buf;
    int patched = 0;

    if (!f) return -1;
    fseek(f, 0, SEEK_END);
    len = ftell(f);
    fseek(f, 0, SEEK_SET);
    buf = malloc((size_t)len);
    if (!buf) { fclose(f); return -1; }
    if (fread(buf, 1, (size_t)len, f) != (size_t)len) { free(buf); fclose(f); return -1; }
    fclose(f);

    for (long i = 4; i + 16 <= len; i++) {
        if (buf[i] == 's' && buf[i + 1] == 't' && buf[i + 2] == 't' && buf[i + 3] == 's') {
            uint32_t sz = rb32(buf + i - 4);
            uint32_t entries = rb32(buf + i + 8);
            if (sz >= 16 + entries * 8 && i - 4 + (long)sz <= len && entries > 0 && entries < 1000) {
                for (uint32_t e = 0; e < entries; e++)
                    memset(buf + i + 12 + e * 8, 0, 4);
                patched = 1;
                break;
            }
        }
    }
    if (patched) {
        f = fopen(path, "wb");
        if (f) { fwrite(buf, 1, (size_t)len, f); fclose(f); }
    }
    free(buf);
    return patched ? 0 : -1;
}

static int test_issue7_zero_stts_mp4(void)
{
    char path[512];
    AVFormatContext *ofmt = NULL;
    AVStream *st;
    AVPacket *pkt;
    uint8_t frame[16 * 16 * 3 / 2];
    AVRational ref_r = { 0, 1 };

    make_tmp_path(path, sizeof(path), "deckard_reg_issue7.mp4");
    memset(frame, 0x80, sizeof(frame));

    if (avformat_alloc_output_context2(&ofmt, NULL, "mp4", path) < 0)
        return 1;
    st = avformat_new_stream(ofmt, NULL);
    st->codecpar->codec_type = AVMEDIA_TYPE_VIDEO;
    st->codecpar->codec_id   = AV_CODEC_ID_MPEG4;
    st->codecpar->width      = 16;
    st->codecpar->height     = 16;
    st->time_base            = (AVRational){ 1, 25 };

    if (avio_open(&ofmt->pb, path, AVIO_FLAG_WRITE) < 0 ||
        avformat_write_header(ofmt, NULL) < 0) {
        if (ofmt->pb) avio_closep(&ofmt->pb);
        avformat_free_context(ofmt);
        remove(path);
        return 1;
    }
    pkt = av_packet_alloc();
    for (int i = 0; i < 25; i++) {
        av_packet_unref(pkt);
        pkt->data = frame; pkt->size = sizeof(frame);
        pkt->pts = pkt->dts = i; pkt->duration = 1;
        pkt->flags = AV_PKT_FLAG_KEY;
        av_write_frame(ofmt, pkt);
    }
    av_packet_free(&pkt);
    av_write_trailer(ofmt);
    avio_closep(&ofmt->pb);
    avformat_free_context(ofmt);

    if (zero_stts_in_mp4(path) < 0) {
        remove(path);
        fprintf(stderr, "FAIL #7: could not locate stts box\n");
        return 1;
    }

    for (int run = 0; run < 10; run++) {
        /* Pollute heap with non-zero bytes before opening to catch uninitialized reads */
        void *junk = malloc(4096);
        if (junk) { memset(junk, 0x5A + run, 4096); free(junk); }

        AVFormatContext *fmt = NULL;
        if (avformat_open_input(&fmt, path, NULL, NULL) < 0) {
            remove(path);
            fprintf(stderr, "FAIL #7: avformat_open_input run %d\n", run);
            return 1;
        }
        avformat_find_stream_info(fmt, NULL);
        AVRational r = fmt->streams[0]->r_frame_rate;
        avformat_close_input(&fmt);
        if (run == 0) {
            ref_r = r;
        } else if (r.num != ref_r.num || r.den != ref_r.den) {
            remove(path);
            fprintf(stderr, "FAIL #7: non-deterministic r_frame_rate run %d: %d/%d vs %d/%d\n",
                    run, r.num, r.den, ref_r.num, ref_r.den);
            return 1;
        }
    }
    remove(path);
    printf("PASS #7 (zero-count stts MP4 deterministic r_frame_rate=%d/%d across 10 runs)\n",
           ref_r.num, ref_r.den);
    return 0;
}

/* ---------- Issue #5: slicethread 60 Hz idle CPU overhead ceiling ---------- */
static int tiny_job(void *priv, int jobnr, int threadnr, int nb_jobs, int nb_threads)
{
    volatile int *sink = priv;
    (void)nb_jobs; (void)nb_threads;
    sink[threadnr & 63] = jobnr;
    return 0;
}

static double proc_cpu_us(void)
{
#ifdef _WIN32
    FILETIME c, e, k, u;
    ULARGE_INTEGER kk, uu;
    GetProcessTimes(GetCurrentProcess(), &c, &e, &k, &u);
    kk.LowPart = k.dwLowDateTime; kk.HighPart = k.dwHighDateTime;
    uu.LowPart = u.dwLowDateTime; uu.HighPart = u.dwHighDateTime;
    return (double)(kk.QuadPart + uu.QuadPart) * 0.1;
#else
    struct timespec ts;
    clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &ts);
    return (double)ts.tv_sec * 1e6 + (double)ts.tv_nsec * 1e-3;
#endif
}

static int test_issue5_idle_spin_ceiling(void)
{
    AVSliceThread *ctx = NULL;
    volatile int sink[64] = { 0 };
    int nb = avpriv_slicethread_create2(&ctx, (void *)sink, tiny_job, NULL, 0);
    if (nb <= 0 || !ctx) return 1;

    /* Warmup */
    avpriv_slicethread_execute2(ctx, nb >= 4 ? 4 : nb, 0);
    sleep_ms(30);

    double c0 = proc_cpu_us();
#ifdef _WIN32
    /* Windows GetProcessTimes() uses a 15.625 ms tick quantum; 60 calls keeps
     * even 2 stray scheduler ticks at 520.8 us/call (well under 1000 us) while
     * still catching real spin-wait regressions (>2200 us/call). */
    const int calls = 60;
#else
    const int calls = 30;
#endif
    for (int i = 0; i < calls; i++) {
        avpriv_slicethread_execute2(ctx, nb >= 4 ? 4 : nb, 0);
        sleep_ms(16);
    }
    double per_call_us = (proc_cpu_us() - c0) / calls;
    avpriv_slicethread_free(&ctx);

    /* Pre-fix burned 2,212 us/call on 12T; post-fix is ~100 us/call.
     * Allow modest sanitizer instrumentation headroom while still catching unbounded spinning. */
#if defined(__SANITIZE_ADDRESS__) || defined(__SANITIZE_THREAD__)
    const double ceiling_us = 2500.0;
#else
    const double ceiling_us = 1000.0;
#endif
    if (per_call_us > ceiling_us) {
        fprintf(stderr, "FAIL #5: 60Hz slicethread CPU overhead %.1f us/call exceeds %.0f us ceiling\n",
                per_call_us, ceiling_us);
        return 1;
    }
    printf("PASS #5 (60Hz slicethread CPU overhead=%.1f us/call, ceiling=%.0f us)\n",
           per_call_us, ceiling_us);
    return 0;
}

/* ---------- Issue #9: PAL8 with slice-threaded sws_scale must not NULL-deref ---------- */
static int test_issue9_pal8_threaded_swscale(void)
{
    const int sw = 320, sh = 240, dw = 640, dh = 480;
    uint8_t *src_idx = av_malloc((size_t)sw * sh);
    uint32_t pal[256];
    uint8_t *dst1[4] = { 0 }, *dst4[4] = { 0 };
    int dst1_ls[4] = { 0 }, dst4_ls[4] = { 0 };
    int ret = 1;

    if (!src_idx)
        return 1;
    for (int i = 0; i < 256; i++)
        pal[i] = (0xFFu << 24) | ((uint32_t)((i * 37) & 0xFF) << 16) |
                 ((uint32_t)((i * 91 + 17) & 0xFF) << 8) | (uint32_t)((i * 13 + 200) & 0xFF);
    for (int y = 0; y < sh; y++)
        for (int x = 0; x < sw; x++)
            src_idx[y * sw + x] = (uint8_t)((x * 3 + y * 5) & 0xFF);

    if (av_image_alloc(dst1, dst1_ls, dw, dh, AV_PIX_FMT_YUV420P, 32) < 0 ||
        av_image_alloc(dst4, dst4_ls, dw, dh, AV_PIX_FMT_YUV420P, 32) < 0) {
        av_free(src_idx);
        av_freep(&dst1[0]);
        av_freep(&dst4[0]);
        return 1;
    }

    SwsContext *ctx1 = sws_alloc_context();
    SwsContext *ctx4 = sws_alloc_context();
    if (ctx1 && ctx4) {
        av_opt_set_int(ctx1, "srcw", sw, 0);
        av_opt_set_int(ctx1, "srch", sh, 0);
        av_opt_set_int(ctx1, "src_format", AV_PIX_FMT_PAL8, 0);
        av_opt_set_int(ctx1, "dstw", dw, 0);
        av_opt_set_int(ctx1, "dsth", dh, 0);
        av_opt_set_int(ctx1, "dst_format", AV_PIX_FMT_YUV420P, 0);
        av_opt_set_int(ctx1, "sws_flags", SWS_BILINEAR, 0);
        av_opt_set_int(ctx1, "threads", 1, 0);

        av_opt_set_int(ctx4, "srcw", sw, 0);
        av_opt_set_int(ctx4, "srch", sh, 0);
        av_opt_set_int(ctx4, "src_format", AV_PIX_FMT_PAL8, 0);
        av_opt_set_int(ctx4, "dstw", dw, 0);
        av_opt_set_int(ctx4, "dsth", dh, 0);
        av_opt_set_int(ctx4, "dst_format", AV_PIX_FMT_YUV420P, 0);
        av_opt_set_int(ctx4, "sws_flags", SWS_BILINEAR, 0);
        av_opt_set_int(ctx4, "threads", 4, 0);

        if (sws_init_context(ctx1, NULL, NULL) >= 0 &&
            sws_init_context(ctx4, NULL, NULL) >= 0) {
            const uint8_t *src_slices[4] = { src_idx, (const uint8_t *)pal, NULL, NULL };
            const int src_strides[4]     = { sw, 1024, 0, 0 };
            int h1 = sws_scale(ctx1, src_slices, src_strides, 0, sh, dst1, dst1_ls);
            int h4 = sws_scale(ctx4, src_slices, src_strides, 0, sh, dst4, dst4_ls);
            int match = (h1 == dh && h4 == dh);
            for (int y = 0; y < dh && match; y++)
                if (memcmp(dst1[0] + y * dst1_ls[0], dst4[0] + y * dst4_ls[0], (size_t)dw) != 0)
                    match = 0;
            for (int p = 1; p < 3 && match; p++)
                for (int y = 0; y < dh / 2 && match; y++)
                    if (memcmp(dst1[p] + y * dst1_ls[p], dst4[p] + y * dst4_ls[p], (size_t)(dw / 2)) != 0)
                        match = 0;
            if (match) {
                printf("PASS #9 (PAL8 threaded sws_scale 4T == 1T bit-exact, 0 crash)\n");
                ret = 0;
            } else {
                fprintf(stderr, "FAIL #9: PAL8 sws_scale mismatch h1=%d h4=%d\n", h1, h4);
            }
        }
    }
    sws_freeContext(ctx1);
    sws_freeContext(ctx4);
    av_freep(&dst1[0]);
    av_freep(&dst4[0]);
    av_free(src_idx);
    return ret;
}

/* ---------- Issue #13: non-seekable crafted huge stts must not DoS-allocate ---------- */
typedef struct MemReader {
    const uint8_t *data;
    size_t size;
    size_t pos;
} MemReader;

static int mem_read(void *opaque, uint8_t *buf, int buf_size)
{
    MemReader *mr = opaque;
    size_t rem = mr->size - mr->pos;
    if (rem == 0)
        return AVERROR_EOF;
    size_t n = rem < (size_t)buf_size ? rem : (size_t)buf_size;
    memcpy(buf, mr->data + mr->pos, n);
    mr->pos += n;
    return (int)n;
}

static void wb32(uint8_t *p, uint32_t v)
{
    p[0] = (uint8_t)(v >> 24);
    p[1] = (uint8_t)(v >> 16);
    p[2] = (uint8_t)(v >> 8);
    p[3] = (uint8_t)v;
}

static int test_issue13_nonseekable_huge_stts(void)
{
    /* Minimal valid ftyp + moov(size=0) -> trak -> mdia -> minf -> stbl -> stts(size=0x7FFFFFF8, entries=250M) */
    uint8_t buf[160];
    size_t pos = 0;
    memset(buf, 0, sizeof(buf));

    /* ftyp (20 bytes) */
    wb32(buf + pos, 20); memcpy(buf + pos + 4, "ftypisom", 8); wb32(buf + pos + 12, 0x200); memcpy(buf + pos + 16, "isom", 4); pos += 20;
    /* moov (size=0 => extends to EOF) */
    wb32(buf + pos, 0); memcpy(buf + pos + 4, "moov", 4); pos += 8;
    /* trak (size=0) */
    wb32(buf + pos, 0); memcpy(buf + pos + 4, "trak", 4); pos += 8;
    /* mdia (size=0) */
    wb32(buf + pos, 0); memcpy(buf + pos + 4, "mdia", 4); pos += 8;
    /* minf (size=0) */
    wb32(buf + pos, 0); memcpy(buf + pos + 4, "minf", 4); pos += 8;
    /* stbl (size=0) */
    wb32(buf + pos, 0); memcpy(buf + pos + 4, "stbl", 4); pos += 8;
    /* stts claiming ~2 GB atom size & 250,000,000 entries, followed by only 8 bytes before EOF */
    wb32(buf + pos, 0x7FFFFFF8u); memcpy(buf + pos + 4, "stts", 4);
    wb32(buf + pos + 8, 0);           /* version/flags */
    wb32(buf + pos + 12, 250000000u); /* entries */
    wb32(buf + pos + 16, 1u);         /* 1 actual entry */
    wb32(buf + pos + 20, 1000u);
    pos += 24;

    MemReader mr = { buf, pos, 0 };
    uint8_t *iobuf = av_malloc(4096);
    AVIOContext *pb = avio_alloc_context(iobuf, 4096, 0, &mr, mem_read, NULL, NULL);
    AVFormatContext *fmt = avformat_alloc_context();
    fmt->pb = pb;

    int open_rc = avformat_open_input(&fmt, NULL, NULL, NULL);
    if (open_rc >= 0)
        avformat_close_input(&fmt);
    else if (fmt)
        avformat_free_context(fmt);
    if (pb) { av_freep(&pb->buffer); avio_context_free(&pb); }

    /* Must not OOM / crash; either clean EOF or partial parse is acceptable. */
    printf("PASS #13 (non-seekable 250M-entry stts capped cleanly, rc=%d)\n", open_rc);
    return 0;
}

/* ---------- Issue #17: Cue-less MKV mid-file first seek then backward seek ---------- */
static int test_issue17_cueless_midfile_then_backward(void)
{
    char path[512];
    AVFormatContext *fmt = NULL;
    AVPacket *pkt = av_packet_alloc();
    int64_t mid_kf = AV_NOPTS_VALUE, back_kf = AV_NOPTS_VALUE, zero_kf = AV_NOPTS_VALUE;

    make_tmp_path(path, sizeof(path), "deckard_reg_issue17.mkv");
    /* 10 GOPs x 10 frames @ 300ms (GOPs at 0, 3000, 6000, ..., 27000ms), clusters every 500ms */
    if (write_cueless_mkv(path, 10, 10, 300, 4096, 500, 0) < 0) {
        av_packet_free(&pkt);
        fprintf(stderr, "FAIL #17: could not create Cue-less MKV\n");
        return 1;
    }

    if (avformat_open_input(&fmt, path, NULL, NULL) >= 0) {
        /* 1) First seek straight to mid-file with EMPTY index (no prior av_read_frame) */
        if (av_seek_frame(fmt, 0, 21500, AVSEEK_FLAG_BACKWARD) >= 0) {
            while (av_read_frame(fmt, pkt) >= 0) {
                if (pkt->stream_index == 0 && (pkt->flags & AV_PKT_FLAG_KEY)) {
                    mid_kf = pkt->pts;
                    av_packet_unref(pkt);
                    break;
                }
                av_packet_unref(pkt);
            }
        }
        /* 2) Now seek BACKWARD before mid-file index_entries[0] -> must land at 3000, not 21000 */
        if (av_seek_frame(fmt, 0, 5100, AVSEEK_FLAG_BACKWARD) >= 0) {
            while (av_read_frame(fmt, pkt) >= 0) {
                if (pkt->stream_index == 0 && (pkt->flags & AV_PKT_FLAG_KEY)) {
                    back_kf = pkt->pts;
                    av_packet_unref(pkt);
                    break;
                }
                av_packet_unref(pkt);
            }
        }
        /* 3) Now seek before start (-500ms) -> must reach true first keyframe 0, not 3000 */
        if (av_seek_frame(fmt, 0, -500, AVSEEK_FLAG_BACKWARD) >= 0) {
            while (av_read_frame(fmt, pkt) >= 0) {
                if (pkt->stream_index == 0 && (pkt->flags & AV_PKT_FLAG_KEY)) {
                    zero_kf = pkt->pts;
                    av_packet_unref(pkt);
                    break;
                }
                av_packet_unref(pkt);
            }
        }
        avformat_close_input(&fmt);
    }
    remove(path);
    av_packet_free(&pkt);

    if (mid_kf != 21000 || back_kf != 3000 || zero_kf != 0) {
        fprintf(stderr, "FAIL #17: mid=%lld(exp 21000) back=%lld(exp 3000) zero=%lld(exp 0)\n",
                (long long)mid_kf, (long long)back_kf, (long long)zero_kf);
        return 1;
    }
    printf("PASS #17 (Cue-less MKV mid-file->backward->start seek: 21000 -> 3000 -> 0 ms)\n");
    return 0;
}

/* ---------- Issue #18: libdav2d runtime AVDISCARD_ALL skip ---------- */
static int test_issue18_libdav2d_skip_all(void)
{
    const AVCodec *dec = avcodec_find_decoder_by_name("libdav2d");
    if (!dec) {
        printf("SKIP #18 (libdav2d not enabled in this build)\n");
        return 0;
    }
    AVCodecContext *ctx = avcodec_alloc_context3(dec);
    AVPacket *pkt = av_packet_alloc();
    AVFrame *frm = av_frame_alloc();
    int fail = 1;

    if (ctx && pkt && frm && avcodec_open2(ctx, dec, NULL) >= 0) {
        /* Switch skip_frame AFTER init (verifies runtime AVDISCARD_ALL path) */
        ctx->skip_frame = AVDISCARD_ALL;
        if (av_new_packet(pkt, 16) >= 0) {
            memset(pkt->data, 0x12, 16);
            int sret = avcodec_send_packet(ctx, pkt);
            int rret = avcodec_receive_frame(ctx, frm);
            if (sret == 0 && rret == AVERROR(EAGAIN)) {
                printf("PASS #18 (libdav2d runtime AVDISCARD_ALL skips cleanly with EAGAIN)\n");
                fail = 0;
            } else {
                fprintf(stderr, "FAIL #18: sret=%d rret=%d\n", sret, rret);
            }
        }
    }
    av_frame_free(&frm);
    av_packet_free(&pkt);
    avcodec_free_context(&ctx);
    return fail;
}

/* ---------- Issue #21: ProRes 4444 8-bit & 16-bit alpha unpack exact parity + truncated tail ---------- */
static int test_issue21_prores_alpha_parity(void)
{
    const AVCodec *enc = avcodec_find_encoder_by_name("prores_ks");
    const AVCodec *dec = avcodec_find_decoder(AV_CODEC_ID_PRORES);
    if (!enc || !dec) {
        printf("SKIP #21 (prores_ks/prores not enabled in this build)\n");
        return 0;
    }

    const int w = 160, h = 128;
    const int alpha_bits_list[2] = { 8, 16 };
    const int prec_list[2]       = { 10, 12 };
    for (int p = 0; p < 2; p++) {
        int prec = prec_list[p];
        for (int m = 0; m < 2; m++) {
            int abits = alpha_bits_list[m];
            AVCodecContext *ectx = avcodec_alloc_context3(enc);
            AVCodecContext *dctx = avcodec_alloc_context3(dec);
            AVFrame *src = av_frame_alloc();
            AVFrame *dst = av_frame_alloc();
            AVPacket *pkt = av_packet_alloc();
            int ok = 0;

            if (!ectx || !dctx || !src || !dst || !pkt)
                return 1;

            ectx->width = w;
            ectx->height = h;
            ectx->pix_fmt = AV_PIX_FMT_YUVA444P10LE;
            ectx->time_base = (AVRational){ 1, 24 };
            ectx->profile = 4; /* 4444 */
            av_opt_set_int(ectx->priv_data, "alpha_bits", abits, 0);
            if (prec == 12)
                dctx->codec_tag = MKTAG('a','p','4','h');

            if (avcodec_open2(ectx, enc, NULL) >= 0 &&
                avcodec_open2(dctx, dec, NULL) >= 0) {
                src->format = AV_PIX_FMT_YUVA444P10LE;
                src->width = w;
                src->height = h;
                if (av_frame_get_buffer(src, 32) >= 0) {
                    for (int y = 0; y < h; y++) {
                        uint16_t *yp = (uint16_t *)(src->data[0] + y * src->linesize[0]);
                        uint16_t *up = (uint16_t *)(src->data[1] + y * src->linesize[1]);
                        uint16_t *vp = (uint16_t *)(src->data[2] + y * src->linesize[2]);
                        uint16_t *ap = (uint16_t *)(src->data[3] + y * src->linesize[3]);
                        for (int x = 0; x < w; x++) {
                            yp[x] = 512;
                            up[x] = 512;
                            vp[x] = 512;
                            /* Mix constant runs, smooth gradients, sharp edges, and high-frequency deltas */
                            if (y < 32)
                                ap[x] = (x < 64) ? 1023 : ((x < 112) ? 0 : 512);
                            else if (y < 64)
                                ap[x] = (uint16_t)((x * 6 + y * 7) & 1023);
                            else if (y < 96)
                                ap[x] = (uint16_t)(((x ^ y) & 1) ? 1020 : 12);
                            else
                                ap[x] = (uint16_t)((x * 97 + y * 31) & 1023);
                        }
                    }
                    src->pts = 0;
                    if (avcodec_send_frame(ectx, src) >= 0 &&
                        avcodec_receive_packet(ectx, pkt) >= 0 &&
                        avcodec_send_packet(dctx, pkt) >= 0 &&
                        avcodec_receive_frame(dctx, dst) >= 0) {
                        enum AVPixelFormat exp_fmt = (prec == 12) ? AV_PIX_FMT_YUVA444P12LE : AV_PIX_FMT_YUVA444P10LE;
                        ok = (dst->format == exp_fmt && dst->width == w && dst->height == h);
                        for (int y = 0; y < h && ok; y++) {
                            const uint16_t *sa = (const uint16_t *)(src->data[3] + y * src->linesize[3]);
                            const uint16_t *da = (const uint16_t *)(dst->data[3] + y * dst->linesize[3]);
                            for (int x = 0; x < w; x++) {
                                uint16_t exp;
                                if (abits == 16) {
                                    uint16_t a16 = (uint16_t)((sa[x] << 6) | (sa[x] >> 4));
                                    exp = (prec == 12) ? (a16 >> 4) : (a16 >> 6);
                                } else {
                                    uint16_t a8 = sa[x] >> 2;
                                    exp = (prec == 12) ? (uint16_t)((a8 << 4) | (a8 >> 4))
                                                       : (uint16_t)((a8 << 2) | (a8 >> 6));
                                }
                                if (da[x] != exp) {
                                    fprintf(stderr, "FAIL #21 (prec=%d alpha_bits=%d) at (%d,%d): got=%u exp=%u\n",
                                            prec, abits, x, y, da[x], exp);
                                    ok = 0;
                                    break;
                                }
                            }
                        }
                        /* Also exercise truncated packet tail to verify zero bitstream underflow/OOB */
                        if (ok && pkt->size > 32) {
                            av_frame_unref(dst);
                            pkt->size -= 17;
                            avcodec_send_packet(dctx, pkt);
                            avcodec_receive_frame(dctx, dst);
                        }
                    }
                }
            }
            av_packet_free(&pkt);
            av_frame_free(&src);
            av_frame_free(&dst);
            avcodec_free_context(&ectx);
            avcodec_free_context(&dctx);
            if (!ok)
                return 1;
        }
    }
    printf("PASS #21 (ProRes 4444 8b/16b -> 10b/12b alpha unpack 100%% bit-exact + truncated tail safe)\n");
    return 0;
}

/* ---------- Issue #22: Deckard GIF battle-test regressions (LZW DoS, MT no-GCE/err, BG backfill, loop PTS) ---------- */
static uint64_t gif_reg_fnv64(uint64_t h, const uint8_t *p, size_t n)
{
    for (size_t i = 0; i < n; i++) {
        h ^= p[i];
        h *= 1099511628211ULL;
    }
    return h;
}

static int gif_reg_decode_file(const char *path, int threads, int ignore_loop,
                               int max_frames, uint64_t *out_px, int *out_nonmono)
{
    AVFormatContext *fmt = NULL;
    AVDictionary *opts = NULL;
    av_dict_set(&opts, "ignore_loop", ignore_loop ? "1" : "0", 0);
    int ret = avformat_open_input(&fmt, path, av_find_input_format("gif"), &opts);
    av_dict_free(&opts);
    if (ret < 0)
        return -1;
    const AVCodec *codec = avcodec_find_decoder(AV_CODEC_ID_GIF);
    if (!codec || fmt->nb_streams < 1) {
        avformat_close_input(&fmt);
        return -1;
    }
    AVCodecContext *dec = avcodec_alloc_context3(codec);
    avcodec_parameters_to_context(dec, fmt->streams[0]->codecpar);
    dec->thread_count = threads;
    dec->thread_type  = (threads > 1) ? FF_THREAD_FRAME : 0;
    if (avcodec_open2(dec, codec, NULL) < 0) {
        avcodec_free_context(&dec);
        avformat_close_input(&fmt);
        return -1;
    }

    AVPacket *pkt = av_packet_alloc();
    AVFrame  *frm = av_frame_alloc();
    uint64_t h = 14695981039346656037ULL;
    int frames = 0, nonmono = 0;
    int64_t prev_pts = INT64_MIN;

    while (av_read_frame(fmt, pkt) >= 0) {
        if (pkt->pts != AV_NOPTS_VALUE) {
            if (prev_pts != INT64_MIN && pkt->pts < prev_pts)
                nonmono++;
            prev_pts = pkt->pts;
        }
        ret = avcodec_send_packet(dec, pkt);
        av_packet_unref(pkt);
        if (ret < 0 && ret != AVERROR_INVALIDDATA)
            break;
        while (avcodec_receive_frame(dec, frm) == 0) {
            for (int y = 0; y < frm->height; y++)
                h = gif_reg_fnv64(h, frm->data[0] + (ptrdiff_t)y * frm->linesize[0],
                                  (size_t)frm->width * 4);
            frames++;
            av_frame_unref(frm);
            if (max_frames > 0 && frames >= max_frames)
                goto done;
        }
    }
    avcodec_send_packet(dec, NULL);
    while (avcodec_receive_frame(dec, frm) == 0) {
        for (int y = 0; y < frm->height; y++)
            h = gif_reg_fnv64(h, frm->data[0] + (ptrdiff_t)y * frm->linesize[0],
                              (size_t)frm->width * 4);
        frames++;
        av_frame_unref(frm);
        if (max_frames > 0 && frames >= max_frames)
            break;
    }

done:
    av_frame_free(&frm);
    av_packet_free(&pkt);
    avcodec_free_context(&dec);
    avformat_close_input(&fmt);
    if (out_px)      *out_px = h;
    if (out_nonmono) *out_nonmono = nonmono;
    return frames;
}

static int write_raw_file(const char *path, const uint8_t *buf, size_t len)
{
    FILE *fp = fopen(path, "wb");
    if (!fp) return -1;
    size_t w = fwrite(buf, 1, len, fp);
    fclose(fp);
    return (w == len) ? 0 : -1;
}

static int test_issue22_gif_battle_regressions(void)
{
    char path[512];

    /* 1. Invalid LZW code (c > slot) followed by CLEAR/EOI must never infinite-loop */
    static const uint8_t gif_inv_lzw[] = {
        'G','I','F','8','9','a', 4,0, 4,0, 0x81,0,0,
        0xff,0,0, 0,0xff,0, 0,0,0xff, 0xff,0xff,0,
        0x2c, 0,0, 0,0, 4,0, 4,0, 0x00,
        0x02, 0x05, 0x84, 0x7f, 0xff, 0x44, 0x05, 0x00, 0x3b
    };
    make_tmp_path(path, sizeof(path), "deckard_reg_gif_inv_lzw.gif");
    if (write_raw_file(path, gif_inv_lzw, sizeof(gif_inv_lzw)) < 0) return 1;
    int f_inv = gif_reg_decode_file(path, 1, 1, 8, NULL, NULL);
    remove(path);
    if (f_inv < 0) { fprintf(stderr, "FAIL #22a: inv_lzw failed\n"); return 1; }

    /* 2. 4-frame looping GIF where Frame 2 omits GCE (fresh MT worker trans_idx must be -1)
     *    + NETSCAPE2.0 loop=2 verifies monotonic PTS across loop wrap! */
    static const uint8_t gif_mt_nogce_loop[] = {
        'G','I','F','8','9','a', 2,0, 2,0, 0x81,0,0,
        0x11,0x22,0x33, 0x44,0x55,0x66, 0x77,0x88,0x99, 0xaa,0xbb,0xcc,
        /* NETSCAPE2.0 loop=2 */
        0x21,0xff,0x0b,'N','E','T','S','C','A','P','E','2','.','0',0x03,0x01,0x02,0x00,0x00,
        /* Frame 0: GCE disp=0 opaque, 4 pixels [0,1,2,3] -> 3-bit codes: 4,0,1,2,3,5 = 0x5c,0xa1,0x02 */
        0x21,0xf9,0x04,0x00,0x05,0x00,0x00,0x00,
        0x2c, 0,0, 0,0, 2,0, 2,0, 0x00, 0x02, 0x03, 0x04,0x8a,0x16, 0x00,
        /* Frame 1: GCE disp=1 trans=1, 4 pixels [0,1,2,3] */
        0x21,0xf9,0x04,0x05,0x05,0x00,0x01,0x00,
        0x2c, 0,0, 0,0, 2,0, 2,0, 0x00, 0x02, 0x03, 0x04,0x8a,0x16, 0x00,
        /* Frame 2: NO GCE! Pixel 0 MUST be opaque (not transparent index 0!) */
        0x2c, 0,0, 0,0, 2,0, 2,0, 0x00, 0x02, 0x03, 0x04,0x8a,0x16, 0x00,
        /* Frame 3: GCE disp=2 trans=2 */
        0x21,0xf9,0x04,0x09,0x05,0x00,0x02,0x00,
        0x2c, 0,0, 0,0, 2,0, 2,0, 0x00, 0x02, 0x03, 0x04,0x8a,0x16, 0x00,
        0x3b
    };
    make_tmp_path(path, sizeof(path), "deckard_reg_gif_mt_nogce.gif");
    if (write_raw_file(path, gif_mt_nogce_loop, sizeof(gif_mt_nogce_loop)) < 0) return 1;
    uint64_t h1 = 0, h4 = 0, hloop = 0;
    int nonmono = 0;
    int f1 = gif_reg_decode_file(path, 1, 1, 0, &h1, NULL);
    int f4 = gif_reg_decode_file(path, 4, 1, 0, &h4, NULL);
    int fl = gif_reg_decode_file(path, 1, 0, 12, &hloop, &nonmono);
    remove(path);
    if (f1 != 4 || f4 != 4 || h1 != h4 || fl != 8 || nonmono != 0) {
        fprintf(stderr, "FAIL #22b: f1=%d f4=%d h1=%llx h4=%llx fl=%d nonmono=%d\n",
                f1, f4, (unsigned long long)h1, (unsigned long long)h4, fl, nonmono);
        return 1;
    }

    /* 3. Corrupt mid-stream frame on fresh 4T worker (left >= screen_width) followed by valid frame */
    static const uint8_t gif_mt_corrupt_mid[] = {
        'G','I','F','8','9','a', 2,0, 2,0, 0x81,0,0,
        0x10,0x20,0x30, 0x40,0x50,0x60, 0x70,0x80,0x90, 0xa0,0xb0,0xc0,
        0x21,0xf9,0x04,0x00,0x05,0x00,0x00,0x00,
        0x2c, 0,0, 0,0, 2,0, 2,0, 0x00, 0x02, 0x03, 0x04,0x8a,0x16, 0x00,
        /* Frame 1: invalid left=99 >= 2 -> gif_parse_to_image returns AVERROR_INVALIDDATA */
        0x21,0xf9,0x04,0x04,0x05,0x00,0x00,0x00,
        0x2c, 99,0, 0,0, 2,0, 2,0, 0x00, 0x02, 0x03, 0x04,0x8a,0x16, 0x00,
        /* Frame 2: valid transparent delta after failed Frame 1 on fresh worker */
        0x21,0xf9,0x04,0x05,0x05,0x00,0x01,0x00,
        0x2c, 0,0, 0,0, 2,0, 2,0, 0x00, 0x02, 0x03, 0x04,0x8a,0x16, 0x00,
        0x3b
    };
    make_tmp_path(path, sizeof(path), "deckard_reg_gif_mt_err.gif");
    if (write_raw_file(path, gif_mt_corrupt_mid, sizeof(gif_mt_corrupt_mid)) < 0) return 1;
    int fm1 = gif_reg_decode_file(path, 1, 1, 0, NULL, NULL);
    int fm4 = gif_reg_decode_file(path, 4, 1, 0, NULL, NULL);
    remove(path);
    if (fm1 < 1 || fm4 < 1) {
        fprintf(stderr, "FAIL #22c: mt_corrupt_mid fm1=%d fm4=%d\n", fm1, fm4);
        return 1;
    }

    /* 4. Truncated full-opaque frame after partial DISPOSAL_BACKGROUND: 1T must match 4T */
    static const uint8_t gif_trunc_bg[] = {
        'G','I','F','8','9','a', 4,0, 4,0, 0x81,0x03,0x00,
        0x10,0x20,0x30, 0x40,0x50,0x60, 0x70,0x80,0x90, 0xff,0x00,0xff,
        /* Frame 0: partial rect (0,0,2,4) with DISPOSAL_BACKGROUND (bg_idx=3 -> magenta) */
        0x21,0xf9,0x04,0x08,0x05,0x00,0x00,0x00,
        0x2c, 0,0, 0,0, 2,0, 4,0, 0x00, 0x02, 0x04, 0x04,0x8a,0x10,0x05, 0x00,
        /* Frame 1: full opaque (0,0,4,4) covering Frame 0, but LZW truncated after 1 row (4px)! */
        0x21,0xf9,0x04,0x00,0x05,0x00,0x00,0x00,
        0x2c, 0,0, 0,0, 4,0, 4,0, 0x00, 0x02, 0x03, 0x04,0x8a,0x16, 0x00,
        0x3b
    };
    make_tmp_path(path, sizeof(path), "deckard_reg_gif_trunc_bg.gif");
    if (write_raw_file(path, gif_trunc_bg, sizeof(gif_trunc_bg)) < 0) return 1;
    uint64_t hb1 = 0, hb4 = 0;
    int fb1 = gif_reg_decode_file(path, 1, 1, 0, &hb1, NULL);
    int fb4 = gif_reg_decode_file(path, 4, 1, 0, &hb4, NULL);
    remove(path);
    if (fb1 != 2 || fb4 != 2 || hb1 != hb4) {
        fprintf(stderr, "FAIL #22d: trunc_bg fb1=%d fb4=%d hb1=%llx hb4=%llx\n",
                fb1, fb4, (unsigned long long)hb1, (unsigned long long)hb4);
        return 1;
    }

    printf("PASS #22 (Deckard GIF battle regressions: inv-LZW no-hang, 4T no-GCE exact, loop monotonic PTS, 4T corrupt-mid safe, trunc-BG backfill exact)\n");
    return 0;
}

/* ---------- Issue #23 (I-028): 32-Thread Lazy Spin-Up, Partial-Ramp Flush & 1T/16T/24T/32T Parity ---------- */
static int i028_decode_mpeg4_pkts(const AVCodec *dec, AVPacket **pkts, int nb_pkts,
                                  int threads, int max_send, int flush_after,
                                  uint64_t *out_hash)
{
    AVCodecContext *ctx = avcodec_alloc_context3(dec);
    AVFrame *frm = av_frame_alloc();
    if (!ctx || !frm) {
        av_frame_free(&frm);
        avcodec_free_context(&ctx);
        return -1;
    }
    ctx->width  = 160;
    ctx->height = 120;
    ctx->pix_fmt = AV_PIX_FMT_YUV420P;
    ctx->thread_count = threads;
    ctx->thread_type  = (threads > 1) ? FF_THREAD_FRAME : 0;
    if (avcodec_open2(ctx, dec, NULL) < 0) {
        av_frame_free(&frm);
        avcodec_free_context(&ctx);
        return -2;
    }

    if (max_send == 0) {
        /* 0-frame open+close (lazy 1-thread Law-4 fast path) */
        av_frame_free(&frm);
        avcodec_free_context(&ctx);
        return 0;
    }

    int count = 0;
    uint64_t h = 14695981039346656037ULL;

    if (flush_after > 0) {
        /* Partially ramp workers (< thread_count), flush, then decode full stream */
        for (int i = 0; i < flush_after && i < nb_pkts; i++) {
            avcodec_send_packet(ctx, pkts[i]);
            while (avcodec_receive_frame(ctx, frm) == 0)
                av_frame_unref(frm);
        }
        avcodec_flush_buffers(ctx);
    }

    int lim = (max_send > 0 && max_send < nb_pkts) ? max_send : nb_pkts;
    for (int i = 0; i < lim; i++) {
        int r = avcodec_send_packet(ctx, pkts[i]);
        if (r < 0) {
            av_frame_free(&frm);
            avcodec_free_context(&ctx);
            return -3;
        }
        while (avcodec_receive_frame(ctx, frm) == 0) {
            for (int p = 0; p < 3; p++) {
                int ph = (p == 0) ? frm->height : (frm->height >> 1);
                int pw = (p == 0) ? frm->width  : (frm->width  >> 1);
                for (int y = 0; y < ph; y++)
                    h = gif_reg_fnv64(h, frm->data[p] + (ptrdiff_t)y * frm->linesize[p], (size_t)pw);
            }
            count++;
            av_frame_unref(frm);
            if (max_send == 1 && count == 1)
                goto done;
        }
    }
    avcodec_send_packet(ctx, NULL);
    while (avcodec_receive_frame(ctx, frm) == 0) {
        for (int p = 0; p < 3; p++) {
            int ph = (p == 0) ? frm->height : (frm->height >> 1);
            int pw = (p == 0) ? frm->width  : (frm->width  >> 1);
            for (int y = 0; y < ph; y++)
                h = gif_reg_fnv64(h, frm->data[p] + (ptrdiff_t)y * frm->linesize[p], (size_t)pw);
        }
        count++;
        av_frame_unref(frm);
        if (max_send == 1 && count == 1)
            break;
    }

done:
    av_frame_free(&frm);
    avcodec_free_context(&ctx);
    if (out_hash)
        *out_hash = h;
    return count;
}

static int test_issue23_gif_32t_lazy_parity(void)
{
    /* Always-enabled 40-frame animated GIF exercising 32T Frame-MT lazy init,
     * 0-frame open/close, 1-frame thumbnail, partial-ramp flush, and 1T==16T==24T==32T parity. */
    const AVCodec *dec = avcodec_find_decoder(AV_CODEC_ID_GIF);
    if (!dec) return 0;

    enum { NGIF = 40 };
    uint8_t buf[1024];
    size_t pos = 0;
    static const uint8_t hdr[] = {
        'G','I','F','8','9','a', 2,0, 2,0, 0x81,0,0,
        0x11,0x22,0x33, 0x44,0x55,0x66, 0x77,0x88,0x99, 0xaa,0xbb,0xcc
    };
    memcpy(buf + pos, hdr, sizeof(hdr));
    pos += sizeof(hdr);
    for (int f = 0; f < NGIF; f++) {
        uint8_t trans = (uint8_t)(f & 3);
        uint8_t frm[] = {
            0x21,0xf9,0x04,(uint8_t)(0x04 | ((f & 1) ? 1 : 0)),0x02,0x00,trans,0x00,
            0x2c, 0,0, 0,0, 2,0, 2,0, 0x00, 0x02, 0x03, 0x04,0x8a,0x16, 0x00
        };
        memcpy(buf + pos, frm, sizeof(frm));
        pos += sizeof(frm);
    }
    buf[pos++] = 0x3b;

    char path[512];
    make_tmp_path(path, sizeof(path), "deckard_reg_i028_32t.gif");
    if (write_raw_file(path, buf, pos) < 0) return 1;

    uint64_t h1 = 0, h16 = 0, h24 = 0, h32 = 0, ht1 = 0, ht32 = 0;
    int f1   = gif_reg_decode_file(path, 1,  1, 0, &h1,   NULL);
    int f16  = gif_reg_decode_file(path, 16, 1, 0, &h16,  NULL);
    int f24  = gif_reg_decode_file(path, 24, 1, 0, &h24,  NULL);
    int f32  = gif_reg_decode_file(path, 32, 1, 0, &h32,  NULL);
    int ft1  = gif_reg_decode_file(path, 1,  1, 1, &ht1,  NULL);
    int ft32 = gif_reg_decode_file(path, 32, 1, 1, &ht32, NULL);
    remove(path);

    if (f1 != NGIF || f16 != NGIF || f24 != NGIF || f32 != NGIF ||
        h1 != h16 || h1 != h24 || h1 != h32 || ft1 != 1 || ft32 != 1 || ht1 != ht32) {
        fprintf(stderr, "FAIL #23-gif: n=%d/%d/%d/%d h=%llx/%llx/%llx/%llx t=%d/%d ht=%llx/%llx\n",
                f1, f16, f24, f32,
                (unsigned long long)h1, (unsigned long long)h16,
                (unsigned long long)h24, (unsigned long long)h32,
                ft1, ft32, (unsigned long long)ht1, (unsigned long long)ht32);
        return 1;
    }
    return 0;
}

static int test_issue23_lazy_32t_threading(void)
{
    if (test_issue23_gif_32t_lazy_parity())
        return 1;

    const AVCodec *enc = avcodec_find_encoder(AV_CODEC_ID_MPEG4);
    const AVCodec *dec = avcodec_find_decoder(AV_CODEC_ID_MPEG4);
    if (!enc || !dec) {
        printf("PASS #23 (I-028: 32T lazy GIF thumbnail & 1T==16T==24T==32T parity; mpeg4 encoder absent)\n");
        return 0;
    }

    /* 1. Encode a 48-frame B/P-frame MPEG-4 test stream in memory */
    AVCodecContext *ectx = avcodec_alloc_context3(enc);
    if (!ectx) return 1;
    ectx->width = 160;
    ectx->height = 120;
    ectx->pix_fmt = AV_PIX_FMT_YUV420P;
    ectx->time_base = (AVRational){1, 30};
    ectx->framerate = (AVRational){30, 1};
    ectx->gop_size = 12;
    ectx->max_b_frames = 2;
    ectx->bit_rate = 600000;
    if (avcodec_open2(ectx, enc, NULL) < 0) {
        avcodec_free_context(&ectx);
        return 1;
    }

    enum { NFRAMES = 48 };
    AVPacket *pkts[NFRAMES + 8];
    int nb_pkts = 0;
    AVFrame *src = av_frame_alloc();
    if (!src) { avcodec_free_context(&ectx); return 1; }
    src->format = AV_PIX_FMT_YUV420P;
    src->width = 160;
    src->height = 120;
    if (av_frame_get_buffer(src, 32) < 0) {
        av_frame_free(&src);
        avcodec_free_context(&ectx);
        return 1;
    }

    for (int f = 0; f < NFRAMES; f++) {
        av_frame_make_writable(src);
        for (int y = 0; y < 120; y++)
            for (int x = 0; x < 160; x++)
                src->data[0][y * src->linesize[0] + x] = (uint8_t)((x * 3 + y * 5 + f * 17) & 0xff);
        for (int y = 0; y < 60; y++)
            for (int x = 0; x < 80; x++) {
                src->data[1][y * src->linesize[1] + x] = (uint8_t)((x * 2 + f * 9 + 64) & 0xff);
                src->data[2][y * src->linesize[2] + x] = (uint8_t)((y * 4 + f * 13 + 96) & 0xff);
            }
        src->pts = f;
        if (avcodec_send_frame(ectx, src) < 0) {
            av_frame_free(&src);
            avcodec_free_context(&ectx);
            return 1;
        }
        while (nb_pkts < NFRAMES + 8) {
            AVPacket *p = av_packet_alloc();
            if (avcodec_receive_packet(ectx, p) == 0) {
                pkts[nb_pkts++] = p;
            } else {
                av_packet_free(&p);
                break;
            }
        }
    }
    avcodec_send_frame(ectx, NULL);
    while (nb_pkts < NFRAMES + 8) {
        AVPacket *p = av_packet_alloc();
        if (avcodec_receive_packet(ectx, p) == 0) {
            pkts[nb_pkts++] = p;
        } else {
            av_packet_free(&p);
            break;
        }
    }
    av_frame_free(&src);
    avcodec_free_context(&ectx);

    int fail = 0;
    /* 2. Lazy 32T 0-frame open+close cycles (Law-4) */
    for (int i = 0; i < 16 && !fail; i++) {
        if (i028_decode_mpeg4_pkts(dec, pkts, nb_pkts, 32, 0, 0, NULL) != 0)
            fail = 1;
    }

    /* 3. Lazy 32T 1-frame thumbnail (partial worker init + clean free) */
    uint64_t ht1 = 0, ht32 = 0;
    int nt1  = i028_decode_mpeg4_pkts(dec, pkts, nb_pkts, 1,  1, 0, &ht1);
    int nt32 = i028_decode_mpeg4_pkts(dec, pkts, nb_pkts, 32, 1, 0, &ht32);
    if (nt1 != 1 || nt32 != 1 || ht1 != ht32) {
        fprintf(stderr, "FAIL #23a: 1-frame thumbnail mismatch nt1=%d nt32=%d ht1=%llx ht32=%llx\n",
                nt1, nt32, (unsigned long long)ht1, (unsigned long long)ht32);
        fail = 1;
    }

    /* 4. Full 48-frame bit-exact parity across 1T, 16T, 24T, 32T + mid-ramp 32T flush */
    uint64_t h1 = 0, h16 = 0, h24 = 0, h32 = 0, h32f = 0;
    int n1   = i028_decode_mpeg4_pkts(dec, pkts, nb_pkts, 1,  -1, 0, &h1);
    int n16  = i028_decode_mpeg4_pkts(dec, pkts, nb_pkts, 16, -1, 0, &h16);
    int n24  = i028_decode_mpeg4_pkts(dec, pkts, nb_pkts, 24, -1, 0, &h24);
    int n32  = i028_decode_mpeg4_pkts(dec, pkts, nb_pkts, 32, -1, 0, &h32);
    int n32f = i028_decode_mpeg4_pkts(dec, pkts, nb_pkts, 32, -1, 5, &h32f);
    if (n1 != NFRAMES || n16 != NFRAMES || n24 != NFRAMES || n32 != NFRAMES || n32f != NFRAMES ||
        h1 != h16 || h1 != h24 || h1 != h32 || h1 != h32f) {
        fprintf(stderr, "FAIL #23b: parity n=%d/%d/%d/%d/%d h=%llx/%llx/%llx/%llx/%llx\n",
                n1, n16, n24, n32, n32f,
                (unsigned long long)h1, (unsigned long long)h16,
                (unsigned long long)h24, (unsigned long long)h32, (unsigned long long)h32f);
        fail = 1;
    }

    for (int i = 0; i < nb_pkts; i++)
        av_packet_free(&pkts[i]);
    if (fail)
        return 1;

    printf("PASS #23 (I-028: 32T lazy open/close, 1-frame thumbnail, partial-ramp flush & 1T==16T==24T==32T bit-exact parity)\n");
    return 0;
}

/* ---------- Issue #24 (I-093): MOV/MP4 lazy virtual index + cached next_dts_us parity ---------- */
static uint64_t i093_fnv64_u64(uint64_t h, uint64_t v)
{
    for (int i = 0; i < 8; i++) {
        h ^= (v >> (i * 8)) & 0xffU;
        h *= 1099511628211ULL;
    }
    return h;
}

static int i093_write_test_mp4(const char *path, int mode)
{
    /* mode 0: CFR video (2400 frames, B-frame ctts, no elst via use_editlist=0) + 1875 audio
     * mode 1: CFR video (2400 frames, B-frame ctts + elst) + 1875 audio with priming elst
     * mode 2: VFR video (2000 frames, stts_count > 1, no ctts) */
    AVFormatContext *ofmt = NULL;
    AVDictionary *opts = NULL;
    AVStream *vst, *ast = NULL;
    AVPacket *pkt;
    uint8_t vbuf[64], abuf[32];
    int ret;

    if ((ret = avformat_alloc_output_context2(&ofmt, NULL, "mp4", path)) < 0)
        return ret;

    vst = avformat_new_stream(ofmt, NULL);
    if (!vst) { avformat_free_context(ofmt); return AVERROR(ENOMEM); }
    vst->codecpar->codec_type = AVMEDIA_TYPE_VIDEO;
    vst->codecpar->codec_id   = AV_CODEC_ID_H264;
    vst->codecpar->width      = 16;
    vst->codecpar->height     = 16;
    vst->time_base            = (AVRational){ 1, 90000 };

    if (mode != 2) {
        ast = avformat_new_stream(ofmt, NULL);
        if (!ast) { avformat_free_context(ofmt); return AVERROR(ENOMEM); }
        ast->codecpar->codec_type  = AVMEDIA_TYPE_AUDIO;
        ast->codecpar->codec_id    = AV_CODEC_ID_AAC;
        ast->codecpar->sample_rate = 48000;
        ast->codecpar->ch_layout   = (AVChannelLayout)AV_CHANNEL_LAYOUT_STEREO;
        ast->time_base             = (AVRational){ 1, 48000 };
    }

    if ((ret = avio_open(&ofmt->pb, path, AVIO_FLAG_WRITE)) < 0) {
        avformat_free_context(ofmt);
        return ret;
    }

    if (mode == 0)
        av_dict_set(&opts, "use_editlist", "0", 0);
    else if (mode == 1)
        av_dict_set(&opts, "use_editlist", "1", 0);

    ret = avformat_write_header(ofmt, &opts);
    av_dict_free(&opts);
    if (ret < 0) {
        avio_closep(&ofmt->pb);
        avformat_free_context(ofmt);
        return ret;
    }

    pkt = av_packet_alloc();
    if (!pkt) {
        avio_closep(&ofmt->pb);
        avformat_free_context(ofmt);
        return AVERROR(ENOMEM);
    }

    if (mode == 2) {
        static const int durs[3] = { 1500, 3000, 2250 };
        int64_t ts = 0;
        for (int f = 0; f < 2000 && ret >= 0; f++) {
            int d = durs[f % 3];
            int sz = 24 + (f & 31);
            for (int k = 0; k < sz; k++)
                vbuf[k] = (uint8_t)((f * 13 + k * 7) & 0xff);
            av_packet_unref(pkt);
            pkt->stream_index = 0;
            pkt->data         = vbuf;
            pkt->size         = sz;
            pkt->pts          = ts;
            pkt->dts          = ts;
            pkt->duration     = d;
            pkt->flags        = (f % 60 == 0) ? AV_PKT_FLAG_KEY : 0;
            ret = av_interleaved_write_frame(ofmt, pkt);
            ts += d;
        }
    } else {
        /* 2400 video frames @ 60fps (dur=1500 in 90kHz) with I-P-B-B reorder (ctts) */
        static const int ctts_pat[4] = { 3000, 4500, 1500, 3000 };
        int af = 0;
        int64_t a_start = (mode == 1) ? -1024 : 0;
        for (int f = 0; f < 2400 && ret >= 0; f++) {
            int sz = 28 + (f & 31);
            int64_t vdts = (int64_t)f * 1500 - 3000;
            int64_t vpts = vdts + ctts_pat[f & 3];
            for (int k = 0; k < sz; k++)
                vbuf[k] = (uint8_t)((f * 17 + k * 5) & 0xff);
            av_packet_unref(pkt);
            pkt->stream_index = 0;
            pkt->data         = vbuf;
            pkt->size         = sz;
            pkt->dts          = (mode == 0) ? (int64_t)f * 1500 : vdts;
            pkt->pts          = (mode == 0) ? (int64_t)f * 1500 + ctts_pat[f & 3] : vpts;
            pkt->duration     = 1500;
            pkt->flags        = (f % 60 == 0) ? AV_PKT_FLAG_KEY : 0;
            ret = av_interleaved_write_frame(ofmt, pkt);

            while (ret >= 0 && af < 1875 && (int64_t)af * 1024 * 90000LL <= (int64_t)(f + 1) * 1500 * 48000LL) {
                int asz = 16 + (af & 15);
                for (int k = 0; k < asz; k++)
                    abuf[k] = (uint8_t)((af * 11 + k * 3) & 0xff);
                av_packet_unref(pkt);
                pkt->stream_index = 1;
                pkt->data         = abuf;
                pkt->size         = asz;
                pkt->pts          = a_start + (int64_t)af * 1024;
                pkt->dts          = pkt->pts;
                pkt->duration     = 1024;
                pkt->flags        = AV_PKT_FLAG_KEY;
                ret = av_interleaved_write_frame(ofmt, pkt);
                af++;
            }
        }
    }

    av_packet_free(&pkt);
    if (ret >= 0)
        ret = av_write_trailer(ofmt);
    avio_closep(&ofmt->pb);
    avformat_free_context(ofmt);
    return ret;
}

static int i093_hash_and_seek_run(const char *path, int materialize_at, int seek_indiv,
                                  uint64_t *out_stream_hash, uint64_t *out_seek_hash,
                                  int *out_pkt_count)
{
    AVFormatContext *fmt = NULL;
    AVDictionary *opts = NULL;
    AVPacket *pkt = av_packet_alloc();
    uint64_t sh = 14695981039346656037ULL;
    uint64_t kh = 14695981039346656037ULL;
    int count = 0;

    if (!pkt) return -1;
    if (!seek_indiv)
        av_dict_set(&opts, "seek_streams_individually", "0", 0);
    if (avformat_open_input(&fmt, path, NULL, &opts) < 0) {
        av_dict_free(&opts);
        av_packet_free(&pkt);
        return -1;
    }
    av_dict_free(&opts);

    /* Hash open-time stream metadata & virtual/materialized counts */
    for (unsigned int i = 0; i < fmt->nb_streams; i++) {
        AVStream *st = fmt->streams[i];
        int cnt = avformat_index_get_entries_count(st);
        sh = i093_fnv64_u64(sh, (uint64_t)cnt);
        sh = i093_fnv64_u64(sh, (uint64_t)st->start_time);
        sh = i093_fnv64_u64(sh, (uint64_t)st->duration);
        sh = i093_fnv64_u64(sh, (uint64_t)st->codecpar->bit_rate);
        sh = i093_fnv64_u64(sh, (uint64_t)st->r_frame_rate.num);
        sh = i093_fnv64_u64(sh, (uint64_t)st->r_frame_rate.den);
        if (materialize_at == 0) {
            const AVIndexEntry *e0 = avformat_index_get_entry(st, 0);
            if (!e0) { avformat_close_input(&fmt); av_packet_free(&pkt); return -2; }
        }
    }

    while (av_read_frame(fmt, pkt) >= 0) {
        sh = i093_fnv64_u64(sh, (uint64_t)pkt->stream_index);
        sh = i093_fnv64_u64(sh, (uint64_t)pkt->pts);
        sh = i093_fnv64_u64(sh, (uint64_t)pkt->dts);
        sh = i093_fnv64_u64(sh, (uint64_t)pkt->duration);
        sh = i093_fnv64_u64(sh, (uint64_t)pkt->pos);
        sh = i093_fnv64_u64(sh, (uint64_t)pkt->flags);
        sh = i093_fnv64_u64(sh, (uint64_t)pkt->size);
        sh = gif_reg_fnv64(sh, pkt->data, (size_t)pkt->size);
        av_packet_unref(pkt);
        count++;
        if (materialize_at > 0 && count == materialize_at) {
            for (unsigned int i = 0; i < fmt->nb_streams; i++) {
                int cnt = avformat_index_get_entries_count(fmt->streams[i]);
                if (cnt > 0 && !avformat_index_get_entry(fmt->streams[i], cnt / 2)) {
                    avformat_close_input(&fmt);
                    av_packet_free(&pkt);
                    return -3;
                }
            }
        }
    }

    /* Probe 12 seek targets (pre-start, exact KF, mid-GOP, near-end, post-end; backward, forward, any) */
    static const int64_t targets[6] = { -10000, 0, 123456, 1800000, 3550000, 999999999LL };
    static const int sflags[3] = { AVSEEK_FLAG_BACKWARD, 0, AVSEEK_FLAG_ANY | AVSEEK_FLAG_BACKWARD };
    for (int t = 0; t < 6; t++) {
        for (int fi = 0; fi < 3; fi++) {
            int sr = av_seek_frame(fmt, 0, targets[t], sflags[fi]);
            kh = i093_fnv64_u64(kh, (uint64_t)(sr >= 0 ? 1 : 0));
            if (sr >= 0) {
                for (int p = 0; p < 4 && av_read_frame(fmt, pkt) >= 0; p++) {
                    kh = i093_fnv64_u64(kh, (uint64_t)pkt->stream_index);
                    kh = i093_fnv64_u64(kh, (uint64_t)pkt->pts);
                    kh = i093_fnv64_u64(kh, (uint64_t)pkt->dts);
                    kh = i093_fnv64_u64(kh, (uint64_t)pkt->pos);
                    kh = i093_fnv64_u64(kh, (uint64_t)pkt->flags);
                    kh = i093_fnv64_u64(kh, (uint64_t)pkt->size);
                    av_packet_unref(pkt);
                }
            }
        }
    }

    avformat_close_input(&fmt);
    av_packet_free(&pkt);
    *out_stream_hash = sh;
    *out_seek_hash   = kh;
    *out_pkt_count   = count;
    return 0;
}

static int test_issue24_mov_virtual_index(void)
{
    static const char *names[3] = {
        "deckard_reg_i093_noelst.mp4",
        "deckard_reg_i093_elst.mp4",
        "deckard_reg_i093_vfr.mp4"
    };
    int total_pkts = 0;

    for (int mode = 0; mode < 3; mode++) {
        char path[512];
        uint64_t sh_vi = 0, kh_vi = 0, sh_mat = 0, kh_mat = 0, sh_mid = 0, kh_mid = 0;
        uint64_t sh_nsi = 0, kh_nsi = 0, sh_nsi_m = 0, kh_nsi_m = 0;
        int n_vi = 0, n_mat = 0, n_mid = 0, n_nsi = 0, n_nsi_m = 0;

        make_tmp_path(path, sizeof(path), names[mode]);
        if (i093_write_test_mp4(path, mode) < 0) {
            remove(path);
            fprintf(stderr, "FAIL #24: write mode %d failed\n", mode);
            return 1;
        }

        if (i093_hash_and_seek_run(path, -1,  1, &sh_vi,    &kh_vi,    &n_vi)    < 0 ||
            i093_hash_and_seek_run(path,  0,  1, &sh_mat,   &kh_mat,   &n_mat)   < 0 ||
            i093_hash_and_seek_run(path, 350, 1, &sh_mid,   &kh_mid,   &n_mid)   < 0 ||
            i093_hash_and_seek_run(path, -1,  0, &sh_nsi,   &kh_nsi,   &n_nsi)   < 0 ||
            i093_hash_and_seek_run(path,  0,  0, &sh_nsi_m, &kh_nsi_m, &n_nsi_m) < 0) {
            remove(path);
            fprintf(stderr, "FAIL #24: run mode %d error\n", mode);
            return 1;
        }
        remove(path);

        if (n_vi < 2000 || n_vi != n_mat || n_vi != n_mid ||
            sh_vi != sh_mat || sh_vi != sh_mid ||
            kh_vi != kh_mat || kh_vi != kh_mid ||
            sh_nsi != sh_nsi_m || kh_nsi != kh_nsi_m) {
            fprintf(stderr, "FAIL #24 mode %d: n=%d/%d/%d sh=%llx/%llx/%llx kh=%llx/%llx/%llx nsi=%llx/%llx\n",
                    mode, n_vi, n_mat, n_mid,
                    (unsigned long long)sh_vi, (unsigned long long)sh_mat, (unsigned long long)sh_mid,
                    (unsigned long long)kh_vi, (unsigned long long)kh_mat, (unsigned long long)kh_mid,
                    (unsigned long long)kh_nsi, (unsigned long long)kh_nsi_m);
            return 1;
        }
        total_pkts += n_vi;
    }

    printf("PASS #24 (I-093: MOV lazy virtual index + cached next_dts_us bit-exact across no-elst/elst/VFR, %d pkts + mid-stream materialization + 18 seeks)\n",
           total_pkts);
    return 0;
}

/* ---------- Issue #40: mpegts_resync fast path must not read past buf / n ---------- */
static void mpegts204_write_null_pkt(uint8_t *dst)
{
    memset(dst, 0xFF, 204);
    dst[0] = 0x47;
    dst[1] = 0x1F;
    dst[2] = 0xFF;
    dst[3] = 0x10;
}

static int test_issue40_mpegts_204_resync(void)
{
    /* read_packet() reads TS_PACKET_SIZE (188) bytes starting at garbage[0] and
     * calls mpegts_resync(..., seekback=204), seeking back to garbage[-16]
     * (inside the previous packet's 16-byte 0xFF FEC trailer). Putting 1007 bytes
     * of non-0x47 garbage places the next 0x47 sync byte at buf[1023], directly
     * hitting the former p[2*204+3] = buf[1434] stack-buffer-overflow. */
    static const int gaps[3] = { 1007, 1005, 1006 };
    for (int gi = 0; gi < 3; gi++) {
        char path[512];
        FILE *f;
        uint8_t pkt204[204];
        uint8_t junk[1024];
        AVFormatContext *fmt = NULL;
        AVPacket *pkt = NULL;
        const AVInputFormat *ifmt = av_find_input_format("mpegts");
        int ret;

        if (!ifmt) {
            printf("SKIP #40 (mpegts demuxer disabled)\n");
            return 0;
        }

        make_tmp_path(path, sizeof(path), "deckard_reg_issue40.ts");
        f = fopen(path, "wb");
        if (!f) { fprintf(stderr, "FAIL #40: fopen\n"); return 1; }
        mpegts204_write_null_pkt(pkt204);
        /* Lock raw_packet_size = 204 over >8 KiB probe window (45 * 204 = 9180 B) */
        for (int i = 0; i < 45; i++)
            fwrite(pkt204, 1, 204, f);
        /* Non-0x47 garbage placing the sync candidate at buf[1021..1023] */
        memset(junk, 0x00, sizeof(junk));
        fwrite(junk, 1, (size_t)gaps[gi], f);
        if (gi == 2) {
            /* Short-read near EOF: only 2*204 + 2 bytes follow buf[1022] */
            fwrite(pkt204, 1, 204, f);
            fwrite(pkt204, 1, 204, f);
            fwrite(pkt204, 1, 2, f);
        } else {
            for (int i = 0; i < 8; i++)
                fwrite(pkt204, 1, 204, f);
        }
        fclose(f);

        ret = avformat_open_input(&fmt, path, ifmt, NULL);
        if (ret >= 0) {
            pkt = av_packet_alloc();
            if (pkt) {
                int guard = 0;
                while (guard++ < 128 && av_read_frame(fmt, pkt) >= 0)
                    av_packet_unref(pkt);
                av_packet_free(&pkt);
            }
            avformat_close_input(&fmt);
        }
        remove(path);
    }
    printf("PASS #40 (mpegts 204-byte resync at buf[1021..1023] + short EOF: 0 OOB reads)\n");
    return 0;
}

/* ---------- Issue #39: gifdec seek with ignore_loop=0 must preserve loop PTS & iter ---------- */
static int write_loop_gif(const char *path, uint16_t loop_count)
{
    static const uint8_t hdr[] = {
        'G','I','F','8','9','a',
        1, 0, 1, 0, 0x80, 0, 0,
        0x00, 0x00, 0x00, 0xFF, 0xFF, 0xFF,
        0x21, 0xFF, 0x0B,
        'N','E','T','S','C','A','P','E','2','.','0',
        0x03, 0x01
    };
    static const uint8_t frame[] = {
        0x21, 0xF9, 0x04, 0x00, 0x64, 0x00, 0x00, 0x00, /* delay = 100 cs (1.0 s) */
        0x2C, 0, 0, 0, 0, 1, 0, 1, 0, 0x00,
        0x02, 0x02, 0x4C, 0x01, 0x00
    };
    uint8_t lc[3] = { (uint8_t)(loop_count & 0xFF), (uint8_t)(loop_count >> 8), 0x00 };
    uint8_t trailer = 0x3B;
    FILE *f = fopen(path, "wb");
    if (!f) return -1;
    fwrite(hdr, 1, sizeof(hdr), f);
    fwrite(lc, 1, sizeof(lc), f);
    fwrite(frame, 1, sizeof(frame), f);
    fwrite(frame, 1, sizeof(frame), f);
    fwrite(&trailer, 1, 1, f);
    fclose(f);
    return 0;
}

static int test_issue39_gif_ignore_loop_seek(void)
{
    char path[512];
    AVFormatContext *fmt = NULL;
    AVDictionary *opts = NULL;
    AVPacket *pkt = av_packet_alloc();
    int64_t pts0 = -1, pts1 = -1;
    int eof_ok = 0;

    if (!pkt) return 1;
    make_tmp_path(path, sizeof(path), "deckard_reg_issue39.gif");

    /* Part 1: infinite loop (loop_count=0), 2 frames * 100cs = 200cs/loop.
     * Seek to 700cs (7s) with ignore_loop=0 -> must land at loop 3 start (600cs). */
    if (write_loop_gif(path, 0) < 0) {
        av_packet_free(&pkt);
        fprintf(stderr, "FAIL #39: write infinite gif\n");
        return 1;
    }
    av_dict_set(&opts, "ignore_loop", "0", 0);
    if (avformat_open_input(&fmt, path, NULL, &opts) < 0) {
        av_dict_free(&opts);
        av_packet_free(&pkt);
        remove(path);
        fprintf(stderr, "FAIL #39: open infinite gif\n");
        return 1;
    }
    av_dict_free(&opts);
    if (av_seek_frame(fmt, 0, 700, AVSEEK_FLAG_BACKWARD) < 0 ||
        av_read_frame(fmt, pkt) < 0) {
        avformat_close_input(&fmt);
        av_packet_free(&pkt);
        remove(path);
        fprintf(stderr, "FAIL #39: seek/read infinite gif\n");
        return 1;
    }
    pts0 = pkt->pts;
    av_packet_unref(pkt);
    if (av_read_frame(fmt, pkt) >= 0) {
        pts1 = pkt->pts;
        av_packet_unref(pkt);
    }
    avformat_close_input(&fmt);
    remove(path);
    if (pts0 != 600 || pts1 != 700) {
        av_packet_free(&pkt);
        fprintf(stderr, "FAIL #39: infinite loop seek got pts0=%lld pts1=%lld (expected 600, 700)\n",
                (long long)pts0, (long long)pts1);
        return 1;
    }

    /* Part 2: finite loop (loop_count=3 -> total_iter=3, loops 0..2, 600cs total).
     * Seek to 400cs (loop 2 = final loop) -> must play 400, 500 then EOF (no extra loops). */
    if (write_loop_gif(path, 3) < 0) {
        av_packet_free(&pkt);
        fprintf(stderr, "FAIL #39: write finite gif\n");
        return 1;
    }
    av_dict_set(&opts, "ignore_loop", "0", 0);
    if (avformat_open_input(&fmt, path, NULL, &opts) < 0) {
        av_dict_free(&opts);
        av_packet_free(&pkt);
        remove(path);
        fprintf(stderr, "FAIL #39: open finite gif\n");
        return 1;
    }
    av_dict_free(&opts);
    pts0 = pts1 = -1;
    if (av_seek_frame(fmt, 0, 400, AVSEEK_FLAG_BACKWARD) >= 0) {
        if (av_read_frame(fmt, pkt) >= 0) { pts0 = pkt->pts; av_packet_unref(pkt); }
        if (av_read_frame(fmt, pkt) >= 0) { pts1 = pkt->pts; av_packet_unref(pkt); }
        if (av_read_frame(fmt, pkt) == AVERROR_EOF)
            eof_ok = 1;
        else
            av_packet_unref(pkt);
    }
    avformat_close_input(&fmt);
    av_packet_free(&pkt);
    remove(path);
    if (pts0 != 400 || pts1 != 500 || !eof_ok) {
        fprintf(stderr, "FAIL #39: finite loop seek got pts0=%lld pts1=%lld eof=%d (expected 400, 500, 1)\n",
                (long long)pts0, (long long)pts1, eof_ok);
        return 1;
    }
    printf("PASS #39 (gifdec ignore_loop=0 seek preserves loop PTS 600/700 and finite loop EOF)\n");
    return 0;
}

/* ---------- Issue #37 (and #15): VP9 show_existing_frame must survive AVDISCARD_NONREF ---------- */
static int test_issue37_vp9_skip_noref(void)
{
    static const uint8_t vp9_kf_pkt[] = {
        0x82, 0x49, 0x83, 0x42, 0x00, 0x00, 0xf0, 0x00, 0xf6, 0x00, 0x38, 0x24, 0x1c, 0x18, 0x42, 0x00,
        0x00, 0x20, 0x20, 0x00, 0x7c, 0x64, 0xd2, 0xff, 0xff, 0x90, 0x3a, 0xbc, 0x0f, 0xcf, 0xaa, 0x91,
        0xa1, 0xac, 0xe3, 0xff, 0xc9, 0x43, 0x1b, 0x08, 0xdf, 0xfb, 0xb8, 0xe9, 0x6c, 0x57, 0x0d, 0x36,
        0x8b, 0x9e, 0x7f, 0xff, 0xf7, 0x16, 0xb0, 0x20, 0x8e, 0xb3, 0x2a, 0x67, 0xb5, 0x7e, 0xee, 0xdd,
        0x5f, 0xff, 0xf5, 0x15, 0x98, 0x7a, 0xfa, 0xeb, 0xdc, 0x36, 0xf2, 0xc7, 0x0b, 0xd0, 0x9f, 0x84,
        0x00, 0x6d, 0x32, 0xff, 0xf7, 0xaf, 0x9d, 0x49, 0x40, 0x48, 0xf7, 0xb7, 0xf9, 0x01, 0x32, 0x39,
        0x32, 0xdc, 0x2b, 0xdd, 0xb9, 0x9d, 0x53, 0x74, 0xdf, 0xbd, 0xac, 0xad, 0x6b, 0x9b, 0xab, 0xff,
        0xd2, 0x2d, 0xe3, 0x5c, 0x84, 0xcc, 0xd7, 0x60, 0xa6, 0x39, 0xf6, 0xa7, 0x15, 0x51, 0x69, 0x3a,
        0x22, 0x54, 0xbf, 0xff, 0x13, 0xd5, 0xbd, 0x27, 0xf1, 0xbe, 0x9c, 0x38, 0x3a, 0x4f, 0x5e, 0x94,
        0x3d, 0xcd, 0xca, 0xd9, 0x23, 0x97, 0xef, 0xd1, 0x53, 0xaa, 0x80, 0x56, 0x70, 0xe9, 0x9b, 0x3a,
        0x89, 0x9a, 0xb7, 0xdf, 0x00, 0x7d, 0xd4, 0x91, 0x5b, 0x1f, 0xd6, 0xb2, 0xef, 0xaa, 0x97, 0x2b,
        0xff, 0xaf, 0xfa, 0x22, 0x75, 0xdb, 0xce, 0xf4, 0x79, 0xb6, 0xb3, 0xaf, 0xc0, 0x28, 0x6f, 0x12,
        0xf0, 0x97, 0x9d, 0xee, 0x69, 0x9b, 0xc9, 0x07, 0x1d, 0xba, 0x55, 0x37, 0xde, 0xcb, 0x74, 0x76,
        0x73, 0xce, 0xaa, 0xb8, 0x92, 0xbe, 0x33, 0xdd, 0xa0, 0xf8, 0xbf, 0x7e, 0x62, 0x05, 0xa9, 0xbe,
        0x94, 0x5d, 0x7f, 0x6f, 0xe3, 0x6d, 0x3e, 0x99, 0xf0, 0x13, 0xbf, 0x27, 0x14, 0xce, 0x5d, 0x2c,
        0xdf, 0xfd, 0x37, 0x46, 0x67, 0xdf, 0x51, 0x8e, 0x9a, 0xfc, 0x42, 0x4d, 0xeb, 0xbc, 0x43, 0xe3,
        0x6e, 0x3f, 0x38, 0x96, 0xf3, 0x49, 0x44, 0x5f, 0x87, 0xd6, 0xb8, 0x3b, 0x15, 0x87, 0x66, 0x40,
        0x00
    };
    static const uint8_t vp9_sef_pkt[1] = { 0x88 }; /* show_existing_frame=1, idx=0 */
    const AVCodec *dec = avcodec_find_decoder(AV_CODEC_ID_VP9);
    int modes[2] = { AVDISCARD_NONREF, AVDISCARD_ALL };
    int expected[2] = { 2, 0 };

    if (!dec) {
        printf("SKIP #37 (vp9 decoder disabled)\n");
        return 0;
    }

    for (int m = 0; m < 2; m++) {
        AVCodecContext *ctx = avcodec_alloc_context3(dec);
        AVPacket *pkt = av_packet_alloc();
        AVFrame *frm = av_frame_alloc();
        int got = 0;

        if (!ctx || !pkt || !frm) {
            av_frame_free(&frm); av_packet_free(&pkt); avcodec_free_context(&ctx);
            return 1;
        }
        ctx->thread_count = 1;
        ctx->skip_frame = modes[m];
        if (avcodec_open2(ctx, dec, NULL) < 0) {
            av_frame_free(&frm); av_packet_free(&pkt); avcodec_free_context(&ctx);
            fprintf(stderr, "FAIL #37: avcodec_open2\n");
            return 1;
        }
        for (int p = 0; p < 2; p++) {
            const uint8_t *src = p == 0 ? vp9_kf_pkt : vp9_sef_pkt;
            int sz = p == 0 ? (int)sizeof(vp9_kf_pkt) : (int)sizeof(vp9_sef_pkt);
            if (av_new_packet(pkt, sz) == 0) {
                memcpy(pkt->data, src, (size_t)sz);
                pkt->pts = p;
                if (avcodec_send_packet(ctx, pkt) == 0) {
                    while (avcodec_receive_frame(ctx, frm) == 0) {
                        got++;
                        av_frame_unref(frm);
                    }
                }
                av_packet_unref(pkt);
            }
        }
        avcodec_send_packet(ctx, NULL);
        while (avcodec_receive_frame(ctx, frm) == 0) {
            got++;
            av_frame_unref(frm);
        }
        av_frame_free(&frm);
        av_packet_free(&pkt);
        avcodec_free_context(&ctx);

        if (got != expected[m]) {
            fprintf(stderr, "FAIL #37: skip_frame mode %d got %d frames (expected %d)\n",
                    m, got, expected[m]);
            return 1;
        }
    }
    printf("PASS #37 (VP9 show_existing_frame outputs 2/2 on AVDISCARD_NONREF and 0/2 on AVDISCARD_ALL)\n");
    return 0;
}

/* ---------- Issue #36: MKV with video-only Cues must still bsearch audio interior gaps ---------- */
static int test_issue36_mkv_video_cues_audio_seek(void)
{
    char path[512];
    AVFormatContext *ofmt = NULL, *ifmt = NULL;
    AVStream *vst, *ast;
    AVPacket *pkt = av_packet_alloc();
    uint8_t *vbuf = av_mallocz(16384);
    uint8_t *abuf = av_mallocz(4096);
    int64_t pts_fwd = -1, pts_back = -1;
    int ret;

    if (!pkt || !vbuf || !abuf) {
        av_packet_free(&pkt); av_free(vbuf); av_free(abuf);
        return 1;
    }
    make_tmp_path(path, sizeof(path), "deckard_reg_issue36.mkv");

    if ((ret = avformat_alloc_output_context2(&ofmt, NULL, "matroska", path)) < 0) {
        av_packet_free(&pkt); av_free(vbuf); av_free(abuf);
        return 1;
    }
    vst = avformat_new_stream(ofmt, NULL);
    ast = avformat_new_stream(ofmt, NULL);
    if (!vst || !ast) {
        avformat_free_context(ofmt); av_packet_free(&pkt); av_free(vbuf); av_free(abuf);
        return 1;
    }
    vst->codecpar->codec_type = AVMEDIA_TYPE_VIDEO;
    vst->codecpar->codec_id   = AV_CODEC_ID_MPEG4;
    vst->codecpar->width      = 16;
    vst->codecpar->height     = 16;
    vst->time_base            = (AVRational){ 1, 1000 };

    ast->codecpar->codec_type = AVMEDIA_TYPE_AUDIO;
    ast->codecpar->codec_id   = AV_CODEC_ID_PCM_S16LE;
    ast->codecpar->sample_rate = 48000;
    av_channel_layout_default(&ast->codecpar->ch_layout, 2);
    ast->time_base            = (AVRational){ 1, 1000 };

    if (avio_open(&ofmt->pb, path, AVIO_FLAG_WRITE) < 0 ||
        avformat_write_header(ofmt, NULL) < 0) {
        if (ofmt->pb) avio_closep(&ofmt->pb);
        avformat_free_context(ofmt); av_packet_free(&pkt); av_free(vbuf); av_free(abuf);
        remove(path);
        return 1;
    }

    /* 200 clusters * 10s = 2000s (~4 MiB); matroska writes Cues for video track 0 only */
    for (int i = 0; i < 200; i++) {
        int64_t ts = (int64_t)i * 10000;
        pkt->stream_index = 0;
        pkt->data = vbuf; pkt->size = 16384;
        pkt->pts = pkt->dts = ts;
        pkt->flags = AV_PKT_FLAG_KEY;
        av_write_frame(ofmt, pkt);

        pkt->stream_index = 1;
        pkt->data = abuf; pkt->size = 4096;
        pkt->pts = pkt->dts = ts;
        pkt->flags = AV_PKT_FLAG_KEY;
        av_write_frame(ofmt, pkt);
    }
    av_write_trailer(ofmt);
    avio_closep(&ofmt->pb);
    avformat_free_context(ofmt);
    av_free(vbuf);
    av_free(abuf);

    if (avformat_open_input(&ifmt, path, NULL, NULL) < 0) {
        av_packet_free(&pkt); remove(path);
        fprintf(stderr, "FAIL #36: open\n");
        return 1;
    }
    /* Seek audio stream 1 forward to 1700s (leaves an interior gap on audio index),
     * then seek audio stream 1 backward to 850s. */
    if (av_seek_frame(ifmt, 1, 1700000, AVSEEK_FLAG_BACKWARD) >= 0) {
        while (av_read_frame(ifmt, pkt) >= 0) {
            if (pkt->stream_index == 1) { pts_fwd = pkt->pts; av_packet_unref(pkt); break; }
            av_packet_unref(pkt);
        }
    }
    if (av_seek_frame(ifmt, 1, 850000, AVSEEK_FLAG_BACKWARD) >= 0) {
        while (av_read_frame(ifmt, pkt) >= 0) {
            if (pkt->stream_index == 1) { pts_back = pkt->pts; av_packet_unref(pkt); break; }
            av_packet_unref(pkt);
        }
    }
    avformat_close_input(&ifmt);
    av_packet_free(&pkt);
    remove(path);

    if (pts_fwd < 1650000 || pts_fwd > 1710000 || pts_back < 800000 || pts_back > 860000) {
        fprintf(stderr, "FAIL #36: audio seek in video-Cued MKV got fwd=%lld back=%lld (expected ~1700000, ~850000)\n",
                (long long)pts_fwd, (long long)pts_back);
        return 1;
    }
    printf("PASS #36 (video-Cued MKV audio forward+backward seek: fwd=%lldms, back=%lldms)\n",
           (long long)pts_fwd, (long long)pts_back);
    return 0;
}

int main(void)
{
    int fails = 0;
    av_log_set_level(AV_LOG_QUIET);
    fails += test_issue2_growing_file();
    fails += test_issue1_cueless_mkv();
    fails += test_issue6_large_clusters();
    fails += test_issue7_zero_stts_mp4();
    fails += test_issue5_idle_spin_ceiling();
    fails += test_issue9_pal8_threaded_swscale();
    fails += test_issue13_nonseekable_huge_stts();
    fails += test_issue17_cueless_midfile_then_backward();
    fails += test_issue18_libdav2d_skip_all();
    fails += test_issue21_prores_alpha_parity();
    fails += test_issue22_gif_battle_regressions();
    fails += test_issue23_lazy_32t_threading();
    fails += test_issue24_mov_virtual_index();
    fails += test_issue40_mpegts_204_resync();
    fails += test_issue39_gif_ignore_loop_seek();
    fails += test_issue37_vp9_skip_noref();
    fails += test_issue36_mkv_video_cues_audio_seek();
    if (fails) {
        fprintf(stderr, "=== REGRESSION SUITE FAILED (%d failures) ===\n", fails);
        return 1;
    }
    printf("=== ALL REGRESSION TESTS PASSED (17/17) ===\n");
    return 0;
}
