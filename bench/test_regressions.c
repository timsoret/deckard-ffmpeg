/*
 * Permanent regression test suite for deckard-ffmpeg (Issues #1, #2, #5, #6, #7).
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
#include <libavutil/mem.h>
#include <libavutil/opt.h>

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

    /* With EBML Cluster-size hops, seeking from Cluster 0 to Cluster 4 reads < 15 MiB
     * (1 Cluster parse + a few 128-byte header hops), vs > 40 MiB linear scan! */
    if (landed == 40000 && cf.bytes_read < (int64_t)20 * 1024 * 1024) {
        printf("PASS #6 (>8 MiB Cue-less Clusters: landed=%lld ms, seek_read=%.2f MiB / %.1f MiB file)\n",
               (long long)landed, cf.bytes_read / 1048576.0, cf.size / 1048576.0);
        ret = 0;
    } else {
        fprintf(stderr, "FAIL #6: landed=%lld (exp 40000), seek_read=%.2f MiB (limit 20 MiB)\n",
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
    const int calls = 30;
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

int main(void)
{
    int fails = 0;
    av_log_set_level(AV_LOG_QUIET);
    fails += test_issue2_growing_file();
    fails += test_issue1_cueless_mkv();
    fails += test_issue6_large_clusters();
    fails += test_issue7_zero_stts_mp4();
    fails += test_issue5_idle_spin_ceiling();
    if (fails) {
        fprintf(stderr, "=== REGRESSION SUITE FAILED (%d failures) ===\n", fails);
        return 1;
    }
    printf("=== ALL REGRESSION TESTS PASSED (5/5) ===\n");
    return 0;
}
