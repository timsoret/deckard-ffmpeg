/*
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

#include <stdint.h>
#include <string.h>

#include "libavutil/attributes.h"
#include "libavutil/cpu.h"
#include "libavutil/mem.h"
#include "libavutil/aarch64/cpu.h"
#include "libswresample/swresample_internal.h"

mix_1_1_func_type ff_mix_1_1_a_float_neon;
mix_2_1_func_type ff_mix_2_1_a_float_neon;
mix_1_1_func_type ff_mix_1_1_a_int16_neon;
mix_2_1_func_type ff_mix_2_1_a_int16_neon;

mix_any_func_type ff_mix6to2_float_neon;
mix_any_func_type ff_mix8to2_float_neon;
mix_any_func_type ff_mix6to2_s16_neon;
mix_any_func_type ff_mix6to2_clip_s16_neon;
mix_any_func_type ff_mix8to2_s16_neon;
mix_any_func_type ff_mix8to2_clip_s16_neon;

int swri_rematrix_init_aarch64(struct SwrContext *s);

av_cold int swri_rematrix_init_aarch64(struct SwrContext *s)
{
    int cpu_flags = av_get_cpu_flags();
    int nb_in  = s->used_ch_layout.nb_channels;
    int nb_out = s->out.ch_count;
    int num    = nb_in * nb_out;

    s->mix_1_1_simd = NULL;
    s->mix_2_1_simd = NULL;

    if (!have_neon(cpu_flags))
        return 0;

    if (s->midbuf.fmt == AV_SAMPLE_FMT_FLTP) {
        s->mix_1_1_simd = ff_mix_1_1_a_float_neon;
        s->mix_2_1_simd = ff_mix_2_1_a_float_neon;
        s->native_simd_matrix = av_calloc(num, sizeof(float));
        if (!s->native_simd_matrix)
            return AVERROR(ENOMEM);
        memcpy(s->native_simd_matrix, s->native_matrix, num * sizeof(float));
        s->native_simd_one.f = s->native_one.f;

        if (s->mix_any_f && nb_out == 2) {
            if (nb_in == 6)
                s->mix_any_f = ff_mix6to2_float_neon;
            else if (nb_in == 8)
                s->mix_any_f = ff_mix8to2_float_neon;
        }
    } else if (s->midbuf.fmt == AV_SAMPLE_FMT_S16P) {
        int32_t one = s->native_one.i;

        s->mix_1_1_simd = ff_mix_1_1_a_int16_neon;
        s->mix_2_1_simd = ff_mix_2_1_a_int16_neon;
        s->native_simd_matrix = av_calloc(num, sizeof(int32_t));
        if (!s->native_simd_matrix)
            return AVERROR(ENOMEM);
        memcpy(s->native_simd_matrix, s->native_matrix, num * sizeof(int32_t));
        memcpy(&s->native_simd_one, &one, sizeof(one));

        if (s->mix_any_f && nb_out == 2) {
            const int *mat = (const int *)s->native_matrix;
            int maxsum = 0;
            for (int i = 0; i < nb_out; i++) {
                int sum = 0;
                for (int j = 0; j < nb_in; j++)
                    sum += FFABS(mat[i * nb_in + j]);
                maxsum = FFMAX(maxsum, sum);
            }
            if (nb_in == 6)
                s->mix_any_f = (maxsum <= 32768) ? ff_mix6to2_s16_neon
                                                 : ff_mix6to2_clip_s16_neon;
            else if (nb_in == 8)
                s->mix_any_f = (maxsum <= 32768) ? ff_mix8to2_s16_neon
                                                 : ff_mix8to2_clip_s16_neon;
        }
    }

    return 0;
}
