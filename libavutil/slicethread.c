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
#if defined(_MSC_VER) && (defined(_M_X64) || defined(_M_IX86))
#include <emmintrin.h>
#endif

#define MAX_AUTO_THREADS 16

#if HAVE_PTHREADS || HAVE_W32THREADS || HAVE_OS2THREADS

enum WorkerState {
    WORKER_IDLE = 0,
    WORKER_WORK = 1,
    WORKER_EXIT = 2,
};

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

typedef struct WorkerContext {
    AVSliceThread   *ctx;
    pthread_t       thread;
    pthread_mutex_t mutex;
    pthread_cond_t  cond;
    atomic_uint     state;
    atomic_int      sleeping;
    int             ready;
    uint8_t         pad[64];
} WorkerContext;

struct AVSliceThread {
    WorkerContext   *workers;
    int             nb_threads;
    int             nb_active_threads;
    int             nb_jobs;

    int64_t         last_done_us;
    int             burst_streak;
    atomic_uint     spin_budget_us;

    uint8_t         pad1[64];
    atomic_uint     first_job;
    uint8_t         pad2[64];
    atomic_uint     current_job;
    uint8_t         pad3[64];
    atomic_uint     workers_done;
    atomic_uint     main_waiting;
    uint8_t         pad4[64];
    pthread_mutex_t done_mutex;
    pthread_cond_t  done_cond;
    atomic_int      error;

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
                          unsigned first_job, unsigned nb_jobs, unsigned nb_active_threads)
{
    for (unsigned job = start; job < end; job++) {
        int ret = atomic_load_explicit(&ctx->error, memory_order_relaxed);
        if (ret)
            break;
        ret = ctx->worker_func(ctx->priv, job, first_job, nb_jobs, nb_active_threads);
        if (ret) {
            int prev = 0;
            atomic_compare_exchange_strong_explicit(&ctx->error, &prev, ret,
                                                    memory_order_relaxed,
                                                    memory_order_relaxed);
            break;
        }
    }
}

static void run_jobs_work(AVSliceThread *ctx, unsigned nb_jobs, unsigned nb_active_threads)
{
    unsigned first_job = atomic_fetch_add_explicit(&ctx->first_job, 1, memory_order_acq_rel);
    unsigned cur;

    if (first_job < nb_jobs)
        run_job_range(ctx, first_job, first_job + 1, first_job, nb_jobs, nb_active_threads);

    /* Guided Self-Scheduling (GSS): large 16-job chunks during bulk, tapering smoothly to 1 */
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
                          first_job, nb_jobs, nb_active_threads);
            cur = atomic_load_explicit(&ctx->current_job, memory_order_relaxed);
        }
    }
}

static void *attribute_align_arg thread_worker(void *v)
{
    WorkerContext *w = v;
    AVSliceThread *ctx = w->ctx;

    pthread_mutex_lock(&w->mutex);
    w->ready = 1;
    pthread_cond_signal(&w->cond);
    pthread_mutex_unlock(&w->mutex);

    while (1) {
        unsigned st = atomic_load_explicit(&w->state, memory_order_acquire);
        if (st == WORKER_IDLE) {
            unsigned budget = atomic_load_explicit(&ctx->spin_budget_us, memory_order_relaxed);
            if (budget > 0) {
                int64_t deadline = av_gettime_relative() + (int64_t)budget;
                do {
                    for (int k = 0; k < 16; k++) {
                        slice_cpu_pause();
                        st = atomic_load_explicit(&w->state, memory_order_acquire);
                        if (st != WORKER_IDLE)
                            break;
                    }
                } while (st == WORKER_IDLE && av_gettime_relative() < deadline);
            }
        }
        if (st == WORKER_IDLE) {
            pthread_mutex_lock(&w->mutex);
            atomic_store_explicit(&w->sleeping, 1, memory_order_seq_cst);
            while ((st = atomic_load_explicit(&w->state, memory_order_seq_cst)) == WORKER_IDLE)
                pthread_cond_wait(&w->cond, &w->mutex);
            atomic_store_explicit(&w->sleeping, 0, memory_order_relaxed);
            pthread_mutex_unlock(&w->mutex);
        }

        if (st == WORKER_EXIT)
            return NULL;

        {
            unsigned nb_jobs           = (unsigned)ctx->nb_jobs;
            unsigned nb_active_threads = (unsigned)ctx->nb_active_threads;
            run_jobs_work(ctx, nb_jobs, nb_active_threads);
            /* Reset per-worker state to IDLE BEFORE incrementing workers_done so the
             * caller cannot start the next dispatch and race on w->state. */
            atomic_store_explicit(&w->state, WORKER_IDLE, memory_order_release);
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
    ctx->nb_active_threads = 0;
    ctx->nb_jobs           = 0;
    ctx->last_done_us      = 0;
    ctx->burst_streak      = 0;

    atomic_init(&ctx->spin_budget_us, 0);
    atomic_init(&ctx->first_job, 0);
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

    for (i = 0; i < nb_workers; i++) {
        WorkerContext *w = &ctx->workers[i];
        w->ctx = ctx;
        w->ready = 0;
        atomic_init(&w->state, WORKER_IDLE);
        atomic_init(&w->sleeping, 0);

        if ((ret = pthread_mutex_init(&w->mutex, NULL))) {
            ctx->nb_threads = main_func ? i : i + 1;
            avpriv_slicethread_free(pctx);
            return AVERROR(ret);
        }
        if ((ret = pthread_cond_init(&w->cond, NULL))) {
            pthread_mutex_destroy(&w->mutex);
            ctx->nb_threads = main_func ? i : i + 1;
            avpriv_slicethread_free(pctx);
            return AVERROR(ret);
        }
        if ((ret = pthread_create(&w->thread, NULL, thread_worker, w))) {
            pthread_cond_destroy(&w->cond);
            pthread_mutex_destroy(&w->mutex);
            ctx->nb_threads = main_func ? i : i + 1;
            avpriv_slicethread_free(pctx);
            return AVERROR(ret);
        }
    }

    for (i = 0; i < nb_workers; i++) {
        WorkerContext *w = &ctx->workers[i];
        pthread_mutex_lock(&w->mutex);
        while (!w->ready)
            pthread_cond_wait(&w->cond, &w->mutex);
        pthread_mutex_unlock(&w->mutex);
    }

    return nb_threads;
}

int avpriv_slicethread_execute2(AVSliceThread *ctx, int nb_jobs, int execute_main)
{
    int nb_workers, is_last = 0, ret = 0;
    unsigned nb_active, spin_us = 0;

    av_assert0(nb_jobs > 0);
    nb_active              = (unsigned)FFMIN(nb_jobs, ctx->nb_threads);
    ctx->nb_jobs           = nb_jobs;
    ctx->nb_active_threads = (int)nb_active;
    atomic_store_explicit(&ctx->error, 0, memory_order_relaxed);
    atomic_store_explicit(&ctx->first_job, 0, memory_order_relaxed);
    atomic_store_explicit(&ctx->current_job, nb_active, memory_order_relaxed);
    atomic_store_explicit(&ctx->workers_done, 0, memory_order_relaxed);
    atomic_store_explicit(&ctx->main_waiting, 0, memory_order_relaxed);

    nb_workers = (int)nb_active;
    if (!ctx->main_func || !execute_main)
        nb_workers--;

    if (nb_workers > 0) {
        /* Adaptive time-bounded spin: stay at 0 us (immediate sleep) for periodic
         * frame/filter dispatches (e.g. 60-240 Hz), and enable a short 25 us
         * time-bounded spin only during genuine back-to-back bursts (gap <= 100 us). */
        int64_t now_us = av_gettime_relative();
        if (ctx->last_done_us && (now_us - ctx->last_done_us) <= 100) {
            if (ctx->burst_streak < 4)
                ctx->burst_streak++;
        } else {
            ctx->burst_streak = 0;
        }
        spin_us = (ctx->burst_streak >= 2) ? 25U : 0U;
        atomic_store_explicit(&ctx->spin_budget_us, spin_us, memory_order_relaxed);

        /* Targeted per-worker wake: signal ONLY the nb_workers needed for this dispatch
         * so idle workers stay asleep and can never race across epochs. */
        for (int i = 0; i < nb_workers; i++) {
            WorkerContext *w = &ctx->workers[i];
            atomic_store_explicit(&w->state, WORKER_WORK, memory_order_seq_cst);
            if (atomic_load_explicit(&w->sleeping, memory_order_seq_cst)) {
                pthread_mutex_lock(&w->mutex);
                pthread_cond_signal(&w->cond);
                pthread_mutex_unlock(&w->mutex);
            }
        }
    }

    if (ctx->main_func && execute_main) {
        ret = ctx->main_func(ctx->priv);
    } else {
        run_jobs_work(ctx, (unsigned)nb_jobs, nb_active);
        is_last = (atomic_fetch_add_explicit(&ctx->workers_done, 1, memory_order_seq_cst) == nb_active - 1);
    }

    if (!is_last) {
        int done = (atomic_load_explicit(&ctx->workers_done, memory_order_acquire) >= nb_active);
        if (!done && spin_us > 0) {
            int64_t deadline = av_gettime_relative() + (int64_t)spin_us;
            do {
                for (int k = 0; k < 16; k++) {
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

    nb_workers = ctx->nb_threads;
    if (!ctx->main_func)
        nb_workers--;

    for (i = 0; i < nb_workers; i++) {
        WorkerContext *w = &ctx->workers[i];
        pthread_mutex_lock(&w->mutex);
        atomic_store_explicit(&w->state, WORKER_EXIT, memory_order_seq_cst);
        pthread_cond_signal(&w->cond);
        pthread_mutex_unlock(&w->mutex);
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
