/*
 * Copyright (C) 2012 Michael Niedermayer (michaelni@gmx.at)
 *
 * This file is part of libswresample
 *
 * libswresample is free software; you can redistribute it and/or
 * modify it under the terms of the GNU Lesser General Public
 * License as published by the Free Software Foundation; either
 * version 2.1 of the License, or (at your option) any later version.
 *
 * libswresample is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
 * Lesser General Public License for more details.
 *
 * You should have received a copy of the GNU Lesser General Public
 * License along with libswresample; if not, write to the Free Software
 * Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA
 */

#include "libavutil/attributes.h"
#include "libavutil/mem.h"
#include "libavutil/x86/cpu.h"
#include "libswresample/swresample_internal.h"

#define D(type, simd) \
mix_1_1_func_type ff_mix_1_1_a_## type ## _ ## simd;\
mix_2_1_func_type ff_mix_2_1_a_## type ## _ ## simd;

D(float, sse)
D(float, avx)
D(int16, sse2)
D(int16, avx2)
mix_2_1_func_type ff_mix_2_1_a_float_fma3;
mix_2_1_func_type ff_mix_2_1_a_float_avx512;

mix_any_func_type ff_mix6to2_float_fma3;
mix_any_func_type ff_mix8to2_float_fma3;
mix_any_func_type ff_mix6to2_float_avx512;
mix_any_func_type ff_mix8to2_float_avx512;
mix_any_func_type ff_mix6to2_s16_avx2;
mix_any_func_type ff_mix8to2_s16_avx2;
mix_any_func_type ff_mix6to2_clip_s16_avx2;
mix_any_func_type ff_mix8to2_clip_s16_avx2;

av_cold int swri_rematrix_init_x86(struct SwrContext *s){
    int mm_flags = av_get_cpu_flags();
    int nb_in  = s->used_ch_layout.nb_channels;
    int nb_out = s->out.ch_count;
    int num    = nb_in * nb_out;
    int i,j;
#if ARCH_X86_64
    int is_6to2 = 0, is_8to2 = 0;

    if (s->mix_any_f && nb_out == 2 &&
        !av_channel_layout_compare(&s->out_ch_layout, &(AVChannelLayout)AV_CHANNEL_LAYOUT_STEREO) &&
        s->matrix[0][2] == s->matrix[1][2] && s->matrix[0][3] == s->matrix[1][3] &&
        !s->matrix[0][1] && !s->matrix[0][5] && !s->matrix[1][0] && !s->matrix[1][4]) {
        if (nb_in == 6 &&
            (!av_channel_layout_compare(&s->in_ch_layout, &(AVChannelLayout)AV_CHANNEL_LAYOUT_5POINT1) ||
             !av_channel_layout_compare(&s->in_ch_layout, &(AVChannelLayout)AV_CHANNEL_LAYOUT_5POINT1_BACK)))
            is_6to2 = 1;
        else if (nb_in == 8 &&
                 !av_channel_layout_compare(&s->in_ch_layout, &(AVChannelLayout)AV_CHANNEL_LAYOUT_7POINT1) &&
                 !s->matrix[0][7] && !s->matrix[1][6])
            is_8to2 = 1;
    }
#endif

    s->mix_1_1_simd = NULL;
    s->mix_2_1_simd = NULL;

    if (s->midbuf.fmt == AV_SAMPLE_FMT_S16P){
        if(EXTERNAL_SSE2(mm_flags)) {
            s->mix_1_1_simd = ff_mix_1_1_a_int16_sse2;
            s->mix_2_1_simd = ff_mix_2_1_a_int16_sse2;
        }
        if(EXTERNAL_AVX2_FAST(mm_flags)) {
            s->mix_1_1_simd = ff_mix_1_1_a_int16_avx2;
            s->mix_2_1_simd = ff_mix_2_1_a_int16_avx2;
        }
#if ARCH_X86_64
        if (EXTERNAL_AVX2_FAST(mm_flags) && (is_6to2 || is_8to2)) {
            int maxsum = 0, fit_s16 = 1, has_neg = 0;
            for (i = 0; i < nb_out; i++) {
                int sum = 0;
                for (j = 0; j < nb_in; j++) {
                    int c = ((int*)s->native_matrix)[i * nb_in + j];
                    sum += FFABS(c);
                    if (c < -32767 || c > 32767)
                        fit_s16 = 0;
                    if (c < 0)
                        has_neg = 1;
                }
                maxsum = FFMAX(maxsum, sum);
            }
            if (maxsum != 32768 || !has_neg) {
                if (is_6to2)
                    s->mix_any_f = fit_s16 ? ff_mix6to2_s16_avx2 : ff_mix6to2_clip_s16_avx2;
                else
                    s->mix_any_f = fit_s16 ? ff_mix8to2_s16_avx2 : ff_mix8to2_clip_s16_avx2;
            }
        }
#endif
        s->native_simd_matrix = av_calloc(num,  2 * sizeof(int16_t));
        if (!s->native_simd_matrix)
            return AVERROR(ENOMEM);

        for(i=0; i<nb_out; i++){
            int sh = 0;
            for(j=0; j<nb_in; j++)
                sh = FFMAX(sh, FFABS(((int*)s->native_matrix)[i * nb_in + j]));
            sh = FFMAX(av_log2(sh) - 14, 0);
            for(j=0; j<nb_in; j++) {
                ((int16_t*)s->native_simd_matrix)[2*(i * nb_in + j)+1] = 15 - sh;
                ((int16_t*)s->native_simd_matrix)[2*(i * nb_in + j)] =
                    ((((int*)s->native_matrix)[i * nb_in + j]) + (1<<sh>>1)) >> sh;
            }
        }
        s->native_simd_one.i16[1] = 14;
        s->native_simd_one.i16[0] = 16384;
    } else if(s->midbuf.fmt == AV_SAMPLE_FMT_FLTP){
        if(EXTERNAL_SSE(mm_flags)) {
            s->mix_1_1_simd = ff_mix_1_1_a_float_sse;
            s->mix_2_1_simd = ff_mix_2_1_a_float_sse;
        }
        if(EXTERNAL_AVX_FAST(mm_flags)) {
            s->mix_1_1_simd = ff_mix_1_1_a_float_avx;
            s->mix_2_1_simd = ff_mix_2_1_a_float_avx;
        }
        if(EXTERNAL_FMA3_FAST(mm_flags)) {
            s->mix_2_1_simd = ff_mix_2_1_a_float_fma3;
#if ARCH_X86_64
            if (is_6to2)
                s->mix_any_f = ff_mix6to2_float_fma3;
            else if (is_8to2)
                s->mix_any_f = ff_mix8to2_float_fma3;
#endif
        }
#if ARCH_X86_64
        if (EXTERNAL_AVX512(mm_flags)) {
            s->mix_2_1_simd = ff_mix_2_1_a_float_avx512;
            if (is_6to2)
                s->mix_any_f = ff_mix6to2_float_avx512;
            else if (is_8to2)
                s->mix_any_f = ff_mix8to2_float_avx512;
        }
#endif
        s->native_simd_matrix = av_calloc(num, sizeof(float));
        if (!s->native_simd_matrix)
            return AVERROR(ENOMEM);
        memcpy(s->native_simd_matrix, s->native_matrix, num * sizeof(float));
        s->native_simd_one.f = s->native_one.f;
    }

    return 0;
}
