/*
 * Audio resampling
 *
 * Copyright (c) 2004-2012 Michael Niedermayer <michaelni@gmx.at>
 * Copyright (c) 2026 Deckard Player Contributors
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

#include "config.h"

#include "libavutil/attributes.h"
#include "libavutil/cpu.h"
#include "libavutil/avassert.h"

#include "libavutil/aarch64/cpu.h"
#include "libswresample/resample.h"

void ff_resample_common_float_loop_neon(float *dst, const float *src,
                                        const float *filter_bank, int n,
                                        int state[3], const int params[6]);

void ff_resample_common_s16_loop_neon(int16_t *dst, const int16_t *src,
                                      const int16_t *filter_bank, int n,
                                      int state[3], const int params[6]);

void ff_resample_linear_float_loop_neon(float *dst, const float *src,
                                        const float *filter_bank, int n,
                                        int state[3], const int params[6]);

void ff_resample_linear_s16_loop_neon(int16_t *dst, const int16_t *src,
                                      const int16_t *filter_bank, int n,
                                      int state[3], const int params[6]);

#define DEFINE_RESAMPLE_NEON(MODE, TYPE, ELEM)                                             \
static int ff_resample_##MODE##_##TYPE##_neon(ResampleContext *c, void *dest,              \
                                              const void *source, int n, int update_ctx)   \
{                                                                                          \
    ELEM *dst = dest;                                                                      \
    const ELEM *src = source;                                                              \
    int state[3];                                                                          \
    int params[6];                                                                         \
    int index = c->index;                                                                  \
    int sample_index = 0;                                                                  \
                                                                                           \
    while (index >= c->phase_count) {                                                      \
        sample_index++;                                                                    \
        index -= c->phase_count;                                                           \
    }                                                                                      \
                                                                                           \
    state[0] = sample_index;                                                               \
    state[1] = index;                                                                      \
    state[2] = c->frac;                                                                    \
                                                                                           \
    params[0] = c->filter_length;                                                          \
    params[1] = c->filter_alloc * (int)sizeof(ELEM);                                       \
    params[2] = c->dst_incr_div;                                                           \
    params[3] = c->dst_incr_mod;                                                           \
    params[4] = c->src_incr;                                                               \
    params[5] = c->phase_count;                                                            \
                                                                                           \
    ff_resample_##MODE##_##TYPE##_loop_neon(dst, src + sample_index,                       \
                                            (const ELEM *)c->filter_bank, n,               \
                                            state, params);                                \
                                                                                           \
    if (update_ctx) {                                                                      \
        c->index = state[1];                                                               \
        c->frac  = state[2];                                                               \
    }                                                                                      \
                                                                                           \
    return state[0];                                                                       \
}

DEFINE_RESAMPLE_NEON(common, float, float)
DEFINE_RESAMPLE_NEON(common, s16,   int16_t)
DEFINE_RESAMPLE_NEON(linear, float, float)
DEFINE_RESAMPLE_NEON(linear, s16,   int16_t)

av_cold void swri_resample_dsp_aarch64_init(ResampleContext *c)
{
    int cpu_flags = av_get_cpu_flags();

    if (!have_neon(cpu_flags))
        return;

    switch (c->format) {
    case AV_SAMPLE_FMT_FLTP:
        c->dsp.resample_common = ff_resample_common_float_neon;
        c->dsp.resample_linear = ff_resample_linear_float_neon;
        break;
    case AV_SAMPLE_FMT_S16P:
        c->dsp.resample_common = ff_resample_common_s16_neon;
        c->dsp.resample_linear = ff_resample_linear_s16_neon;
        break;
    }
}
