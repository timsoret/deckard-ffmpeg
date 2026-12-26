/*
 * Copyright (c) 2022 Andreas Rheinhardt <andreas.rheinhardt@outlook.com>
 * Copyright (c) 2026 Tim Soret (bucketed wait queues & bounded spin for 16-32T scaling)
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
#include <stdatomic.h>

#include "pthread_internal.h"
#include "threadprogress.h"
#include "libavutil/attributes.h"
#include "libavutil/thread.h"

static inline unsigned tp_bucket(int n)
{
    if (n < 512)  return 0;
    if (n < 1024) return 1;
    if (n < 1536) return 2;
    return 3;
}

DEFINE_OFFSET_ARRAY(ThreadProgress, thread_progress, init,
                    (offsetof(ThreadProgress, progress_mutex)),
                    (offsetof(ThreadProgress, progress_cond[0]),
                     offsetof(ThreadProgress, progress_cond[1]),
                     offsetof(ThreadProgress, progress_cond[2]),
                     offsetof(ThreadProgress, progress_cond[3])));

av_cold int ff_thread_progress_init(ThreadProgress *pro, int init_mode)
{
    atomic_init(&pro->progress, init_mode ? -1 : INT_MAX);
    atomic_init(&pro->min_awaited, INT_MAX);
    pro->waiter_mask = 0;
    for (int i = 0; i < FF_THREAD_PROGRESS_BUCKETS; i++) {
        pro->bucket_min[i]     = INT_MAX;
        pro->bucket_waiters[i] = 0;
    }
#if HAVE_THREADS
    if (init_mode)
        return ff_pthread_init(pro, thread_progress_offsets);
#endif
    pro->init = init_mode;
    return 0;
}

av_cold void ff_thread_progress_destroy(ThreadProgress *pro)
{
#if HAVE_THREADS
    ff_pthread_free(pro, thread_progress_offsets);
#else
    pro->init = 0;
#endif
}

void ff_thread_progress_report(ThreadProgress *pro, int n)
{
    int cur = atomic_load_explicit(&pro->progress, memory_order_relaxed);
    if (cur >= n)
        return;

    while (cur < n) {
        if (atomic_compare_exchange_weak_explicit(&pro->progress, &cur, n,
                                                  memory_order_seq_cst,
                                                  memory_order_relaxed))
            break;
    }
    if (cur >= n)
        return;

    if (n < atomic_load_explicit(&pro->min_awaited, memory_order_seq_cst))
        return;

    ff_mutex_lock(&pro->progress_mutex);
    {
        int latest = atomic_load_explicit(&pro->progress, memory_order_relaxed);
        if (latest >= atomic_load_explicit(&pro->min_awaited, memory_order_relaxed)) {
            int next_min = INT_MAX;
            uint8_t mask = pro->waiter_mask;
            for (unsigned b = 0; mask; b++, mask >>= 1) {
                if (!(mask & 1U))
                    continue;
                if (latest >= pro->bucket_min[b]) {
                    pro->bucket_min[b] = INT_MAX;
                    ff_cond_broadcast(&pro->progress_cond[b]);
                } else if (pro->bucket_min[b] < next_min) {
                    next_min = pro->bucket_min[b];
                }
            }
            atomic_store_explicit(&pro->min_awaited, next_min, memory_order_relaxed);
        }
    }
    ff_mutex_unlock(&pro->progress_mutex);
}

void ff_thread_progress_await(const ThreadProgress *pro_c, int n)
{
    /* Casting const away here is safe, because we only read from progress
     * and will leave pro_c in the same state upon leaving the function
     * as it had at the beginning. */
    ThreadProgress *pro = (ThreadProgress*)pro_c;
    if (atomic_load_explicit(&pro->progress, memory_order_acquire) >= n)
        return;

    {
        unsigned b = tp_bucket(n);
        ff_mutex_lock(&pro->progress_mutex);
        pro->bucket_waiters[b]++;
        pro->waiter_mask |= (uint8_t)(1U << b);
        while (atomic_load_explicit(&pro->progress, memory_order_acquire) < n) {
            if (n < pro->bucket_min[b])
                pro->bucket_min[b] = n;
            int cur_min = atomic_load_explicit(&pro->min_awaited, memory_order_relaxed);
            if (n < cur_min)
                atomic_store_explicit(&pro->min_awaited, n, memory_order_seq_cst);
            if (atomic_load_explicit(&pro->progress, memory_order_seq_cst) >= n)
                break;
            ff_cond_wait(&pro->progress_cond[b], &pro->progress_mutex);
        }
        if (--pro->bucket_waiters[b] == 0) {
            pro->waiter_mask &= (uint8_t)~(1U << b);
            pro->bucket_min[b] = INT_MAX;
        }
        ff_mutex_unlock(&pro->progress_mutex);
    }
}
