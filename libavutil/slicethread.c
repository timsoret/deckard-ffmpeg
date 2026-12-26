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

#include <stdatomic.h>
#include "cpu.h"
#include "internal.h"
#include "slicethread.h"
#include "mem.h"
#include "thread.h"
#include "time.h"
#include "avassert.h"
#if defined(_MSC_VER) && (defined(_M_X64) || defined(_M_IX86) || defined(_M_ARM64))
#include <intrin.h>
#endif
#if defined(_MSC_VER) && (defined(_M_X64) || defined(_M_IX86))
#include <emmintrin.h>
#endif

#define MAX_AUTO_THREADS 32

#if HAVE_PTHREADS || HAVE_W32THREADS || HAVE_OS2THREADS

#define SLICE_DISPATCH_EXIT 0xFFFFu

static inline void slice_cpu_pause(void)
{
#if defined(_MSC_VER) && (defined(_M_X64) || defined(_M_IX86))
    _mm_pause();
#elif defined(__x86_64__) || defined(__i386__)
    __asm__ volatile("pause" ::: "memory");
#elif defined(__aarch64__)
    __asm__ volatile("yield" ::: "memory");
#endif
}

static inline unsigned slice_ctz64(uint64_t x)
{
#if defined(_MSC_VER) && (defined(_M_X64) || defined(_M_ARM64))
    unsigned long idx;
    _BitScanForward64(&idx, x);
    return (unsigned)idx;
#elif defined(__GNUC__) || defined(__clang__)
    return (unsigned)__builtin_ctzll(x);
#else
    unsigned idx = 0;
    while (!(x & 1ULL)) {
        x >>= 1;
        idx++;
    }
    return idx;
#endif
}

typedef struct WorkerContext {
    AVSliceThread   *ctx;
    pthread_t       thread;
    pthread_mutex_t mutex;
    pthread_cond_t  cond;
    unsigned        id;
    atomic_int      sleeping;
    int             ready;
    int             started;
    uint64_t        init_epoch;
    uint8_t         pad[64];
} WorkerContext;

struct AVSliceThread {
    WorkerContext   *workers;
    int             nb_threads;
    int             nb_started_workers;
    int             nb_active_threads;
    int             nb_jobs;
    unsigned        worker_tid_offset;

    int64_t         last_done_us;
    int             burst_streak;
    uint64_t        caller_epoch;

    /* Cache-line isolated dispatch broadcast: written once by caller,
     * read-shared by all workers. Bits [63:16] = epoch, [15:0] = active worker count
     * (or SLICE_DISPATCH_EXIT on teardown). */
    uint8_t              pad1[64];
    atomic_uint_fast64_t dispatch_word;
    atomic_uint          spin_budget_us;

    uint8_t              pad2[64];
    atomic_uint_fast64_t sleeping_mask;
    atomic_uint          sleeping_overflow;

    uint8_t              pad3[64];
    atomic_uint          current_job;

    uint8_t              pad4[64];
    atomic_uint          workers_done;
    atomic_uint          main_waiting;

    uint8_t              pad5[64];
    pthread_mutex_t      done_mutex;
    pthread_cond_t       done_cond;
    atomic_int           error;

    void            *priv;
    int            (*worker_func)(void *priv, int jobnr, int threadnr, int nb_jobs, int nb_threads);
    int            (*main_func)(void *priv);

#if LIBAVUTIL_VERSION_MAJOR < 62
    void           (*worker_func_v1)(void *priv, int jobnr, int threadnr, int nb_jobs, int nb_threads);
    void           (*main_func_v1)(void *priv);
    void            *priv_v1;
#endif
};

static void run_job_range(AVSliceThread *ctx, unsigned start, unsigned end,
                          unsigned threadnr, unsigned nb_jobs, unsigned nb_active_threads)
{
    for (unsigned job = start; job < end; job++) {
        int ret = atomic_load_explicit(&ctx->error, memory_order_relaxed);
        if (ret)
            break;
        ret = ctx->worker_func(ctx->priv, (int)job, (int)threadnr,
                               (int)nb_jobs, (int)nb_active_threads);
        if (ret) {
            int prev = 0;
            atomic_compare_exchange_strong_explicit(&ctx->error, &prev, ret,
                                                    memory_order_relaxed,
                                                    memory_order_relaxed);
            break;
        }
    }
}

static void run_jobs_work(AVSliceThread *ctx, unsigned threadnr,
                          unsigned nb_jobs, unsigned nb_active_threads)
{
    unsigned cur;

    /* Fast 1:1 dispatch (e.g. swscale slices where nb_jobs == nb_active_threads):
     * zero atomic traffic on current_job. */
    if (nb_jobs <= nb_active_threads) {
        if (threadnr < nb_jobs)
            run_job_range(ctx, threadnr, threadnr + 1, threadnr, nb_jobs, nb_active_threads);
        return;
    }

    /* Contiguous Guided Self-Scheduling (GSS) starting at job 0: preserves spatial
     * strip locality with core-pinned threadnr and tapers smoothly to 1 at the tail. */
    cur = atomic_load_explicit(&ctx->current_job, memory_order_relaxed);
    while (cur < nb_jobs) {
        unsigned rem, chunk;
        if (atomic_load_explicit(&ctx->error, memory_order_relaxed))
            break;
        rem = nb_jobs - cur;
        chunk = rem / (2U * nb_active_threads);
        if (chunk > 16U)
            chunk = 16U;
        else if (chunk < 1U)
            chunk = 1U;
        if (atomic_compare_exchange_weak_explicit(&ctx->current_job, &cur, cur + chunk,
                                                  memory_order_relaxed,
                                                  memory_order_relaxed)) {
            run_job_range(ctx, cur, FFMIN(cur + chunk, nb_jobs),
                          threadnr, nb_jobs, nb_active_threads);
            cur = atomic_load_explicit(&ctx->current_job, memory_order_relaxed);
        }
    }
}

static void *attribute_align_arg thread_worker(void *v)
{
    WorkerContext *w = v;
    AVSliceThread *ctx = w->ctx;
    const unsigned my_id = w->id;
    uint64_t seen_epoch = w->init_epoch;

    pthread_mutex_lock(&w->mutex);
    w->ready = 1;
    pthread_cond_signal(&w->cond);
    pthread_mutex_unlock(&w->mutex);

    while (1) {
        uint64_t dw = atomic_load_explicit(&ctx->dispatch_word, memory_order_acquire);
        uint64_t ep = dw >> 16;
        unsigned active = (unsigned)(dw & 0xFFFFu);

        if (active == SLICE_DISPATCH_EXIT)
            return NULL;

        if (ep == seen_epoch || my_id >= active) {
            seen_epoch = ep;
            unsigned budget = atomic_load_explicit(&ctx->spin_budget_us, memory_order_relaxed);
            if (budget > 0) {
                int64_t deadline = av_gettime_relative() + (int64_t)budget;
                do {
                    for (int k = 0; k < 64; k++) {
                        slice_cpu_pause();
                        dw = atomic_load_explicit(&ctx->dispatch_word, memory_order_acquire);
                        ep = dw >> 16;
                        active = (unsigned)(dw & 0xFFFFu);
                        if (active == SLICE_DISPATCH_EXIT)
                            return NULL;
                        if (ep != seen_epoch) {
                            if (my_id < active)
                                goto have_work;
                            seen_epoch = ep;
                        }
                    }
                } while (av_gettime_relative() < deadline);
            }

            pthread_mutex_lock(&w->mutex);
            if (my_id < 64u) {
                atomic_fetch_or_explicit(&ctx->sleeping_mask, 1ULL << my_id,
                                         memory_order_seq_cst);
            } else {
                atomic_store_explicit(&w->sleeping, 1, memory_order_seq_cst);
                atomic_fetch_add_explicit(&ctx->sleeping_overflow, 1, memory_order_seq_cst);
            }
            while (1) {
                dw = atomic_load_explicit(&ctx->dispatch_word, memory_order_seq_cst);
                ep = dw >> 16;
                active = (unsigned)(dw & 0xFFFFu);
                if (active == SLICE_DISPATCH_EXIT)
                    break;
                if (ep != seen_epoch && my_id < active)
                    break;
                seen_epoch = ep;
                pthread_cond_wait(&w->cond, &w->mutex);
            }
            if (my_id < 64u) {
                atomic_fetch_and_explicit(&ctx->sleeping_mask, ~(1ULL << my_id),
                                          memory_order_relaxed);
            } else {
                atomic_store_explicit(&w->sleeping, 0, memory_order_relaxed);
                atomic_fetch_sub_explicit(&ctx->sleeping_overflow, 1, memory_order_relaxed);
            }
            pthread_mutex_unlock(&w->mutex);

            if (active == SLICE_DISPATCH_EXIT)
                return NULL;
        }

have_work:
        seen_epoch = ep;
        {
            unsigned nb_jobs           = (unsigned)ctx->nb_jobs;
            unsigned nb_active_threads = (unsigned)ctx->nb_active_threads;
            unsigned threadnr          = my_id + ctx->worker_tid_offset;
            run_jobs_work(ctx, threadnr, nb_jobs, nb_active_threads);
            if (atomic_fetch_add_explicit(&ctx->workers_done, 1, memory_order_seq_cst) == nb_active_threads - 1) {
                if (atomic_load_explicit(&ctx->main_waiting, memory_order_seq_cst)) {
                    pthread_mutex_lock(&ctx->done_mutex);
                    pthread_cond_signal(&ctx->done_cond);
                    pthread_mutex_unlock(&ctx->done_mutex);
                }
            }
        }
    }
}

av_cold
int avpriv_slicethread_create2(AVSliceThread **pctx, void *priv,
                               int (*worker_func)(void *priv, int jobnr, int threadnr, int nb_jobs, int nb_threads),
                               int (*main_func)(void *priv),
                               int nb_threads)
{
    AVSliceThread *ctx;
    int nb_workers, i;
    int ret;

    av_assert0(nb_threads >= 0);
    if (!nb_threads) {
        int nb_cpus = av_cpu_count();
        if (nb_cpus > 1)
            nb_threads = FFMIN(nb_cpus + 1, MAX_AUTO_THREADS);
        else
            nb_threads = 1;
    }

    nb_workers = nb_threads;
    if (!main_func)
        nb_workers--;
    av_assert0(nb_workers < (int)SLICE_DISPATCH_EXIT);

    *pctx = ctx = av_mallocz(sizeof(*ctx));
    if (!ctx)
        return AVERROR(ENOMEM);

    if (nb_workers && !(ctx->workers = av_calloc(nb_workers, sizeof(*ctx->workers)))) {
        av_freep(pctx);
        return AVERROR(ENOMEM);
    }

    ctx->priv              = priv;
    ctx->worker_func       = worker_func;
    ctx->main_func         = main_func;
    ctx->nb_threads        = nb_threads;
    ctx->nb_started_workers = 0;
    ctx->nb_active_threads = 0;
    ctx->nb_jobs           = 0;
    ctx->worker_tid_offset = 0;
    ctx->last_done_us      = 0;
    ctx->burst_streak      = 0;
    ctx->caller_epoch      = 0;

    atomic_init(&ctx->dispatch_word, 0);
    atomic_init(&ctx->spin_budget_us, 0);
    atomic_init(&ctx->sleeping_mask, 0);
    atomic_init(&ctx->sleeping_overflow, 0);
    atomic_init(&ctx->current_job, 0);
    atomic_init(&ctx->workers_done, 0);
    atomic_init(&ctx->main_waiting, 0);
    atomic_init(&ctx->error, 0);

    ret = pthread_mutex_init(&ctx->done_mutex, NULL);
    if (ret) {
        av_freep(&ctx->workers);
        av_freep(pctx);
        return AVERROR(ret);
    }
    ret = pthread_cond_init(&ctx->done_cond, NULL);
    if (ret) {
        pthread_mutex_destroy(&ctx->done_mutex);
        av_freep(&ctx->workers);
        av_freep(pctx);
        return AVERROR(ret);
    }

    /* Lazy worker spin-up (Law 4 / I-028): workers are spawned on demand on
     * first execute2() that needs them, avoiding up to 31 pthread_create calls
     * on short opens, metadata probes, or low-job-count frames. */
    (void)i;
    return nb_threads;
}

static void slicethread_ensure_workers(AVSliceThread *ctx, int need_workers)
{
    int start_from = ctx->nb_started_workers;
    int i, created = start_from;

    if (need_workers <= start_from)
        return;

    for (i = start_from; i < need_workers; i++) {
        WorkerContext *w = &ctx->workers[i];
        w->ctx        = ctx;
        w->id         = (unsigned)i;
        w->ready      = 0;
        w->started    = 0;
        w->init_epoch = ctx->caller_epoch;
        atomic_init(&w->sleeping, 0);

        if (pthread_mutex_init(&w->mutex, NULL))
            break;
        if (pthread_cond_init(&w->cond, NULL)) {
            pthread_mutex_destroy(&w->mutex);
            break;
        }
        if (pthread_create(&w->thread, NULL, thread_worker, w)) {
            pthread_cond_destroy(&w->cond);
            pthread_mutex_destroy(&w->mutex);
            break;
        }
        w->started = 1;
        created = i + 1;
    }

    for (i = start_from; i < created; i++) {
        WorkerContext *w = &ctx->workers[i];
        pthread_mutex_lock(&w->mutex);
        while (!w->ready)
            pthread_cond_wait(&w->cond, &w->mutex);
        pthread_mutex_unlock(&w->mutex);
    }

    ctx->nb_started_workers = created;
    if (created < need_workers) {
        /* OS refused further thread creation; clamp nb_threads safely. */
        ctx->nb_threads = ctx->main_func ? created : (created + 1);
    }
}

int avpriv_slicethread_execute2(AVSliceThread *ctx, int nb_jobs, int execute_main)
{
    int nb_workers, is_last = 0, ret = 0;
    int run_main = ctx->main_func && execute_main;
    unsigned nb_active, spin_us = 0;

    av_assert0(nb_jobs > 0);
    nb_active  = (unsigned)FFMIN(nb_jobs, ctx->nb_threads);
    nb_workers = (int)nb_active - (run_main ? 0 : 1);
    if (nb_workers > ctx->nb_started_workers) {
        slicethread_ensure_workers(ctx, nb_workers);
        nb_active  = (unsigned)FFMIN(nb_jobs, ctx->nb_threads);
        nb_workers = (int)nb_active - (run_main ? 0 : 1);
        if (nb_workers > ctx->nb_started_workers) {
            nb_workers = ctx->nb_started_workers;
            nb_active  = (unsigned)(nb_workers + (run_main ? 0 : 1));
        }
    }
    ctx->nb_jobs           = nb_jobs;
    ctx->nb_active_threads = (int)nb_active;
    ctx->worker_tid_offset = run_main ? 0U : 1U;
    atomic_store_explicit(&ctx->error, 0, memory_order_relaxed);
    atomic_store_explicit(&ctx->current_job, 0, memory_order_relaxed);
    atomic_store_explicit(&ctx->workers_done, 0, memory_order_relaxed);
    atomic_store_explicit(&ctx->main_waiting, 0, memory_order_relaxed);

    if (nb_workers > 0) {
        /* Adaptive time-bounded spin: stay at 0 us (immediate OS sleep) for periodic
         * playback/filter cadence (e.g. 60 Hz = 16,667 us gap), and enable a bounded
         * 250 us spin only during genuine back-to-back decode bursts (gap <= 600 us). */
        int64_t now_us = av_gettime_relative();
        uint64_t next_epoch, dw, smask, need, wake;

        if (ctx->last_done_us && (now_us - ctx->last_done_us) <= 600) {
            if (ctx->burst_streak < 4)
                ctx->burst_streak++;
        } else {
            ctx->burst_streak = 0;
        }
        spin_us = (ctx->burst_streak >= 2) ? 250U : 0U;
        atomic_store_explicit(&ctx->spin_budget_us, spin_us, memory_order_relaxed);

        /* Single cache-line broadcast wakes all spinning workers in 1 atomic store;
         * sleeping_mask restricts mutex/cond signals strictly to sleeping workers. */
        next_epoch = ++ctx->caller_epoch;
        dw = (next_epoch << 16) | (uint64_t)(unsigned)nb_workers;
        atomic_store_explicit(&ctx->dispatch_word, dw, memory_order_seq_cst);

        smask = atomic_load_explicit(&ctx->sleeping_mask, memory_order_seq_cst);
        need  = (nb_workers >= 64) ? ~0ULL : ((1ULL << nb_workers) - 1ULL);
        wake  = smask & need;
        while (wake) {
            unsigned idx = slice_ctz64(wake);
            WorkerContext *w = &ctx->workers[idx];
            wake &= wake - 1ULL;
            pthread_mutex_lock(&w->mutex);
            pthread_cond_signal(&w->cond);
            pthread_mutex_unlock(&w->mutex);
        }
        if (nb_workers > 64 &&
            atomic_load_explicit(&ctx->sleeping_overflow, memory_order_seq_cst)) {
            for (int i = 64; i < nb_workers; i++) {
                WorkerContext *w = &ctx->workers[i];
                if (atomic_load_explicit(&w->sleeping, memory_order_seq_cst)) {
                    pthread_mutex_lock(&w->mutex);
                    pthread_cond_signal(&w->cond);
                    pthread_mutex_unlock(&w->mutex);
                }
            }
        }
    }

    if (run_main) {
        ret = ctx->main_func(ctx->priv);
        if (nb_workers == 0) {
            run_jobs_work(ctx, 0U, (unsigned)nb_jobs, 1U);
            is_last = 1;
        }
    } else {
        run_jobs_work(ctx, 0U, (unsigned)nb_jobs, nb_active);
        if (nb_workers == 0)
            is_last = 1;
        else
            is_last = (atomic_fetch_add_explicit(&ctx->workers_done, 1, memory_order_seq_cst) == nb_active - 1);
    }

    if (!is_last) {
        int done = (atomic_load_explicit(&ctx->workers_done, memory_order_acquire) >= nb_active);
        if (!done && spin_us > 0) {
            int64_t deadline = av_gettime_relative() + (int64_t)spin_us;
            do {
                for (int k = 0; k < 64; k++) {
                    if (atomic_load_explicit(&ctx->workers_done, memory_order_acquire) >= nb_active) {
                        done = 1;
                        break;
                    }
                    slice_cpu_pause();
                }
            } while (!done && av_gettime_relative() < deadline);
        }
        if (!done) {
            pthread_mutex_lock(&ctx->done_mutex);
            atomic_store_explicit(&ctx->main_waiting, 1, memory_order_seq_cst);
            while (atomic_load_explicit(&ctx->workers_done, memory_order_seq_cst) < nb_active)
                pthread_cond_wait(&ctx->done_cond, &ctx->done_mutex);
            atomic_store_explicit(&ctx->main_waiting, 0, memory_order_relaxed);
            pthread_mutex_unlock(&ctx->done_mutex);
        }
    }

    if (nb_workers > 0)
        ctx->last_done_us = av_gettime_relative();

    if (!ret)
        ret = atomic_load_explicit(&ctx->error, memory_order_relaxed);

    return ret;
}

av_cold void avpriv_slicethread_free(AVSliceThread **pctx)
{
    AVSliceThread *ctx = *pctx;
    int nb_workers, i;

    if (!ctx)
        return;

    nb_workers = ctx->nb_started_workers;

    if (nb_workers > 0) {
        uint64_t next_epoch = ++ctx->caller_epoch;
        uint64_t dw = (next_epoch << 16) | (uint64_t)SLICE_DISPATCH_EXIT;
        atomic_store_explicit(&ctx->dispatch_word, dw, memory_order_seq_cst);
        for (i = 0; i < nb_workers; i++) {
            WorkerContext *w = &ctx->workers[i];
            pthread_mutex_lock(&w->mutex);
            pthread_cond_signal(&w->cond);
            pthread_mutex_unlock(&w->mutex);
        }
    }

    for (i = 0; i < nb_workers; i++) {
        WorkerContext *w = &ctx->workers[i];
        pthread_join(w->thread, NULL);
        pthread_cond_destroy(&w->cond);
        pthread_mutex_destroy(&w->mutex);
    }

    pthread_cond_destroy(&ctx->done_cond);
    pthread_mutex_destroy(&ctx->done_mutex);
    av_freep(&ctx->workers);
    av_freep(pctx);
}

/**
 * Backwards compatibility wrapper for the deprecated avpriv_ slicethread API.
 */

#if LIBAVUTIL_VERSION_MAJOR < 62

static int wrapper_worker(void *priv, int jobnr, int threadnr, int nb_jobs, int nb_threads)
{
    AVSliceThread *ctx = priv;
    ctx->worker_func_v1(ctx->priv_v1, jobnr, threadnr, nb_jobs, nb_threads);
    return 0;
}

static int wrapper_main(void *priv)
{
    AVSliceThread *ctx = priv;
    ctx->main_func_v1(ctx->priv_v1);
    return 0;
}

int avpriv_slicethread_create(AVSliceThread **pctx, void *priv,
                              void (*worker_func)(void *priv, int jobnr, int threadnr, int nb_jobs, int nb_threads),
                              void (*main_func)(void *priv),
                              int nb_threads)
{
    int ret = avpriv_slicethread_create2(pctx, NULL, wrapper_worker,
                                         main_func ? wrapper_main : NULL,
                                         nb_threads);
    if (ret < 0)
        return ret;

    (*pctx)->priv           = *pctx;
    (*pctx)->priv_v1        = priv;
    (*pctx)->worker_func_v1 = worker_func;
    (*pctx)->main_func_v1   = main_func;
    return ret;
}

void avpriv_slicethread_execute(AVSliceThread *ctx, int nb_jobs, int execute_main)
{
    avpriv_slicethread_execute2(ctx, nb_jobs, execute_main);
}

#endif /* LIBAVUTIL_VERSION_MAJOR < 62 */

#else /* HAVE_PTHREADS || HAVE_W32THREADS || HAVE_OS32THREADS */

int avpriv_slicethread_create2(AVSliceThread **pctx, void *priv,
                               int (*worker_func)(void *priv, int jobnr, int threadnr, int nb_jobs, int nb_threads),
                               int (*main_func)(void *priv),
                               int nb_threads)
{
    *pctx = NULL;
    return AVERROR(ENOSYS);
}

int avpriv_slicethread_execute2(AVSliceThread *ctx, int nb_jobs, int execute_main)
{
    av_assert0(0);
}

void avpriv_slicethread_free(AVSliceThread **pctx)
{
    av_assert0(!pctx || !*pctx);
}

#if LIBAVUTIL_VERSION_MAJOR < 62

int avpriv_slicethread_create(AVSliceThread **pctx, void *priv,
                              void (*worker_func)(void *priv, int jobnr, int threadnr, int nb_jobs, int nb_threads),
                              void (*main_func)(void *priv),
                              int nb_threads)
{
    *pctx = NULL;
    return AVERROR(ENOSYS);
}

void avpriv_slicethread_execute(AVSliceThread *ctx, int nb_jobs, int execute_main)
{
    av_assert0(0);
}

#endif /* LIBAVUTIL_VERSION_MAJOR < 62 */

#endif /* HAVE_PTHREADS || HAVE_W32THREADS || HAVE_OS32THREADS */
