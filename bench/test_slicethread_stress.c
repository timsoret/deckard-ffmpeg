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
 * Alternating-nb_jobs concurrency stress test for libavutil/slicethread.c
 * Verifies zero early returns, zero missed/duplicate/stray jobs, zero deadlocks,
 * main_func execute_main alternation, and error propagation.
 */
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
typedef volatile LONG atomic_i32;
static inline long a_inc(atomic_i32 *p) { return InterlockedIncrement(p); }
static inline long a_dec(atomic_i32 *p) { return InterlockedDecrement(p); }
static inline long a_load(const atomic_i32 *p) { return InterlockedCompareExchange((atomic_i32 *)p, 0, 0); }
static inline void a_store(atomic_i32 *p, long v) { InterlockedExchange(p, v); }
#else
typedef int atomic_i32;
static inline int a_inc(atomic_i32 *p) { return __atomic_add_fetch(p, 1, __ATOMIC_SEQ_CST); }
static inline int a_dec(atomic_i32 *p) { return __atomic_sub_fetch(p, 1, __ATOMIC_SEQ_CST); }
static inline int a_load(const atomic_i32 *p) { return __atomic_load_n(p, __ATOMIC_SEQ_CST); }
static inline void a_store(atomic_i32 *p, int v) { __atomic_store_n(p, v, __ATOMIC_SEQ_CST); }
#endif

typedef struct AVSliceThread AVSliceThread;
extern int avpriv_slicethread_create2(AVSliceThread **pctx, void *priv,
                                      int (*worker_func)(void *priv, int jobnr, int threadnr, int nb_jobs, int nb_threads),
                                      int (*main_func)(void *priv),
                                      int nb_threads);
extern int avpriv_slicethread_execute2(AVSliceThread *ctx, int nb_jobs, int execute_main);
extern void avpriv_slicethread_free(AVSliceThread **pctx);

#define MAXJ 64
static atomic_i32 g_counts[MAXJ];
static atomic_i32 g_in_flight;
static atomic_i32 g_dispatch_id;
static atomic_i32 g_wrong_dispatch;
static atomic_i32 g_main_ran;
static atomic_i32 g_fail_job;

static int stress_worker(void *priv, int jobnr, int threadnr, int nb_jobs, int nb_threads)
{
    int my = (int)a_load(&g_dispatch_id);
    volatile unsigned x = (unsigned)jobnr * 2654435761u;
    int lim = 120 + (int)(x % 400);
    (void)priv; (void)threadnr; (void)nb_jobs; (void)nb_threads;

    a_inc(&g_in_flight);
    if (jobnr >= 0 && jobnr < MAXJ)
        a_inc(&g_counts[jobnr]);
    for (int i = 0; i < lim; i++)
        x = x * 1103515245u + 12345u;
    if ((int)a_load(&g_dispatch_id) != my)
        a_inc(&g_wrong_dispatch);
    a_dec(&g_in_flight);
    if (jobnr == (int)a_load(&g_fail_job))
        return -42;
    return 0;
}

static int stress_main(void *priv)
{
    (void)priv;
    a_inc(&g_main_ran);
    return 0;
}

static int run_suite(int threads, int with_main, int iters)
{
    AVSliceThread *ctx = NULL;
    int nb = avpriv_slicethread_create2(&ctx, NULL, stress_worker,
                                        with_main ? stress_main : NULL, threads);
    if (nb <= 0 || !ctx) {
        fprintf(stderr, "create2 failed (threads=%d with_main=%d ret=%d)\n", threads, with_main, nb);
        return 1;
    }

    a_store(&g_fail_job, -1);
    a_store(&g_wrong_dispatch, 0);
    unsigned rng = 12345u + (unsigned)threads * 31u + (unsigned)with_main;
    long long early = 0, dup = 0, missing = 0, stray = 0, bad_main = 0;

    for (int iter = 0; iter < iters; iter++) {
        int n, em, rc;
        rng = rng * 1103515245u + 12345u;
        n = (iter & 1) ? nb : 1 + (int)((rng >> 16) % 3);
        if ((rng >> 8) % 7 == 0)
            n = 1 + (int)((rng >> 12) % (nb < MAXJ ? nb : MAXJ));
        if (n > MAXJ)
            n = MAXJ;
        em = with_main ? (iter & 1) : 0;

        for (int j = 0; j < MAXJ; j++)
            a_store(&g_counts[j], 0);
        a_store(&g_main_ran, 0);
        a_inc(&g_dispatch_id);

        rc = avpriv_slicethread_execute2(ctx, n, em);
        if (rc != 0) {
            fprintf(stderr, "unexpected rc=%d at iter=%d\n", rc, iter);
            avpriv_slicethread_free(&ctx);
            return 2;
        }
        if (a_load(&g_in_flight) != 0)
            early++;
        if ((int)a_load(&g_main_ran) != em)
            bad_main++;
        for (int j = 0; j < MAXJ; j++) {
            int c = (int)a_load(&g_counts[j]);
            if (j < n) {
                if (c > 1) dup++;
                else if (c == 0) missing++;
            } else if (c != 0) {
                stray++;
            }
        }
    }

    /* Verify error propagation */
    a_store(&g_fail_job, nb > 2 ? 2 : 0);
    if (avpriv_slicethread_execute2(ctx, nb, with_main ? 1 : 0) != -42) {
        fprintf(stderr, "error propagation failed\n");
        avpriv_slicethread_free(&ctx);
        return 3;
    }
    a_store(&g_fail_job, -1);

    avpriv_slicethread_free(&ctx);

    if (early || dup || missing || stray || bad_main || a_load(&g_wrong_dispatch)) {
        fprintf(stderr, "FAIL (nb=%d main=%d iters=%d): early=%lld dup=%lld missing=%lld stray=%lld bad_main=%lld wrong=%ld\n",
                nb, with_main, iters, early, dup, missing, stray, bad_main, (long)a_load(&g_wrong_dispatch));
        return 4;
    }
    printf("PASS slicethread stress (nb=%d, with_main=%d, iters=%d): 0 errors\n", nb, with_main, iters);
    return 0;
}

int main(int argc, char **argv)
{
    int iters = (argc > 1) ? atoi(argv[1]) : 20000;
    if (iters < 100) iters = 100;
    if (run_suite(0, 0, iters)) return 1;
    if (run_suite(0, 1, iters / 2)) return 1;
    if (run_suite(4, 0, iters)) return 1;
    /* I-028: 32-thread lazy worker spin-up (0-exec create/free + ramping 1..32 jobs) */
    for (int z = 0; z < 32; z++) {
        AVSliceThread *zctx = NULL;
        int znb = avpriv_slicethread_create2(&zctx, NULL, stress_worker, NULL, 32);
        if (znb != 32 || !zctx) {
            fprintf(stderr, "32T lazy 0-exec create2 failed (ret=%d)\n", znb);
            return 1;
        }
        avpriv_slicethread_free(&zctx);
    }
    if (run_suite(32, 0, iters / 4 > 500 ? iters / 4 : 500)) return 1;
    if (run_suite(32, 1, iters / 8 > 250 ? iters / 8 : 250)) return 1;
    return 0;
}
