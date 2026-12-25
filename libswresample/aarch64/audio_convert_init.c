/*
 * This file is part of libswresample.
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

#include <stdint.h>

#include "config.h"
#include "libavutil/attributes.h"
#include "libavutil/cpu.h"
#include "libavutil/aarch64/cpu.h"
#include "libavutil/samplefmt.h"
#include "libswresample/swresample_internal.h"
#include "libswresample/audioconvert.h"

void swri_oldapi_conv_flt_to_s16_neon(int16_t *dst, const float *src, int len);
void swri_oldapi_conv_fltp_to_s16_2ch_neon(int16_t *dst, float *const *src, int len, int channels);
void swri_oldapi_conv_fltp_to_s16_nch_neon(int16_t *dst, float *const *src, int len, int channels);

void ff_int16_to_int32_neon(uint8_t **dst, const uint8_t **src, int len);
void ff_int32_to_int16_neon(uint8_t **dst, const uint8_t **src, int len);
void ff_int16_to_float_neon(uint8_t **dst, const uint8_t **src, int len);
void ff_int32_to_float_neon(uint8_t **dst, const uint8_t **src, int len);
void ff_float_to_int32_neon(uint8_t **dst, const uint8_t **src, int len);
void ff_float_to_int16_neon(uint8_t **dst, const uint8_t **src, int len);

void ff_pack_2ch_int32_to_int32_neon(uint8_t **dst, const uint8_t **src, int len);
void ff_unpack_2ch_int32_to_int32_neon(uint8_t **dst, const uint8_t **src, int len);
void ff_pack_2ch_int16_to_int16_neon(uint8_t **dst, const uint8_t **src, int len);
void ff_unpack_2ch_int16_to_int16_neon(uint8_t **dst, const uint8_t **src, int len);
void ff_pack_2ch_int16_to_int32_neon(uint8_t **dst, const uint8_t **src, int len);
void ff_unpack_2ch_int16_to_int32_neon(uint8_t **dst, const uint8_t **src, int len);
void ff_pack_2ch_int32_to_int16_neon(uint8_t **dst, const uint8_t **src, int len);
void ff_unpack_2ch_int32_to_int16_neon(uint8_t **dst, const uint8_t **src, int len);
void ff_pack_2ch_int32_to_float_neon(uint8_t **dst, const uint8_t **src, int len);
void ff_unpack_2ch_int32_to_float_neon(uint8_t **dst, const uint8_t **src, int len);
void ff_pack_2ch_float_to_int32_neon(uint8_t **dst, const uint8_t **src, int len);
void ff_unpack_2ch_float_to_int32_neon(uint8_t **dst, const uint8_t **src, int len);
void ff_pack_2ch_int16_to_float_neon(uint8_t **dst, const uint8_t **src, int len);
void ff_unpack_2ch_int16_to_float_neon(uint8_t **dst, const uint8_t **src, int len);
void ff_pack_2ch_float_to_int16_neon(uint8_t **dst, const uint8_t **src, int len);
void ff_unpack_2ch_float_to_int16_neon(uint8_t **dst, const uint8_t **src, int len);

void ff_pack_6ch_float_to_float_neon(uint8_t **dst, const uint8_t **src, int len);
void ff_pack_6ch_int32_to_float_neon(uint8_t **dst, const uint8_t **src, int len);
void ff_pack_6ch_float_to_int32_neon(uint8_t **dst, const uint8_t **src, int len);
void ff_unpack_6ch_float_to_float_neon(uint8_t **dst, const uint8_t **src, int len);
void ff_unpack_6ch_int32_to_float_neon(uint8_t **dst, const uint8_t **src, int len);
void ff_unpack_6ch_float_to_int32_neon(uint8_t **dst, const uint8_t **src, int len);
void ff_pack_6ch_int16_to_int16_neon(uint8_t **dst, const uint8_t **src, int len);
void ff_unpack_6ch_int16_to_int16_neon(uint8_t **dst, const uint8_t **src, int len);
void ff_pack_6ch_float_to_int16_neon(uint8_t **dst, const uint8_t **src, int len);

void ff_pack_8ch_float_to_float_neon(uint8_t **dst, const uint8_t **src, int len);
void ff_pack_8ch_int32_to_float_neon(uint8_t **dst, const uint8_t **src, int len);
void ff_pack_8ch_float_to_int32_neon(uint8_t **dst, const uint8_t **src, int len);
void ff_unpack_8ch_float_to_float_neon(uint8_t **dst, const uint8_t **src, int len);
void ff_unpack_8ch_int32_to_float_neon(uint8_t **dst, const uint8_t **src, int len);
void ff_unpack_8ch_float_to_int32_neon(uint8_t **dst, const uint8_t **src, int len);
void ff_pack_8ch_int16_to_int16_neon(uint8_t **dst, const uint8_t **src, int len);
void ff_unpack_8ch_int16_to_int16_neon(uint8_t **dst, const uint8_t **src, int len);
void ff_pack_8ch_float_to_int16_neon(uint8_t **dst, const uint8_t **src, int len);

static void conv_fltp_to_s16_nch_neon(uint8_t **dst, const uint8_t **src, int len){
    int channels;
    for(channels=3; channels<SWR_CH_MAX && src[channels]; channels++)
        ;
    swri_oldapi_conv_fltp_to_s16_nch_neon((int16_t*)*dst, (float *const*)src, len, channels);
}

av_cold void swri_audio_convert_init_aarch64(struct AudioConvert *ac,
                                       enum AVSampleFormat out_fmt,
                                       enum AVSampleFormat in_fmt,
                                       int channels)
{
    int cpu_flags = av_get_cpu_flags();

    if (!have_neon(cpu_flags))
        return;

    if ((out_fmt == AV_SAMPLE_FMT_S32 && in_fmt == AV_SAMPLE_FMT_S16) ||
        (out_fmt == AV_SAMPLE_FMT_S32P && in_fmt == AV_SAMPLE_FMT_S16P))
        ac->simd_f = ff_int16_to_int32_neon;
    else if ((out_fmt == AV_SAMPLE_FMT_S16 && in_fmt == AV_SAMPLE_FMT_S32) ||
             (out_fmt == AV_SAMPLE_FMT_S16P && in_fmt == AV_SAMPLE_FMT_S32P))
        ac->simd_f = ff_int32_to_int16_neon;
    else if ((out_fmt == AV_SAMPLE_FMT_FLT && in_fmt == AV_SAMPLE_FMT_S16) ||
             (out_fmt == AV_SAMPLE_FMT_FLTP && in_fmt == AV_SAMPLE_FMT_S16P))
        ac->simd_f = ff_int16_to_float_neon;
    else if ((out_fmt == AV_SAMPLE_FMT_FLT && in_fmt == AV_SAMPLE_FMT_S32) ||
             (out_fmt == AV_SAMPLE_FMT_FLTP && in_fmt == AV_SAMPLE_FMT_S32P))
        ac->simd_f = ff_int32_to_float_neon;
    else if ((out_fmt == AV_SAMPLE_FMT_S32 && in_fmt == AV_SAMPLE_FMT_FLT) ||
             (out_fmt == AV_SAMPLE_FMT_S32P && in_fmt == AV_SAMPLE_FMT_FLTP))
        ac->simd_f = ff_float_to_int32_neon;
    else if ((out_fmt == AV_SAMPLE_FMT_S16 && in_fmt == AV_SAMPLE_FMT_FLT) ||
             (out_fmt == AV_SAMPLE_FMT_S16P && in_fmt == AV_SAMPLE_FMT_FLTP))
        ac->simd_f = ff_float_to_int16_neon;
    else if (channels == 2) {
        if ((out_fmt == AV_SAMPLE_FMT_FLT && in_fmt == AV_SAMPLE_FMT_FLTP) ||
            (out_fmt == AV_SAMPLE_FMT_S32 && in_fmt == AV_SAMPLE_FMT_S32P))
            ac->simd_f = ff_pack_2ch_int32_to_int32_neon;
        else if ((out_fmt == AV_SAMPLE_FMT_FLTP && in_fmt == AV_SAMPLE_FMT_FLT) ||
                 (out_fmt == AV_SAMPLE_FMT_S32P && in_fmt == AV_SAMPLE_FMT_S32))
            ac->simd_f = ff_unpack_2ch_int32_to_int32_neon;
        else if (out_fmt == AV_SAMPLE_FMT_S16 && in_fmt == AV_SAMPLE_FMT_S16P)
            ac->simd_f = ff_pack_2ch_int16_to_int16_neon;
        else if (out_fmt == AV_SAMPLE_FMT_S16P && in_fmt == AV_SAMPLE_FMT_S16)
            ac->simd_f = ff_unpack_2ch_int16_to_int16_neon;
        else if (out_fmt == AV_SAMPLE_FMT_S32 && in_fmt == AV_SAMPLE_FMT_S16P)
            ac->simd_f = ff_pack_2ch_int16_to_int32_neon;
        else if (out_fmt == AV_SAMPLE_FMT_S32P && in_fmt == AV_SAMPLE_FMT_S16)
            ac->simd_f = ff_unpack_2ch_int16_to_int32_neon;
        else if (out_fmt == AV_SAMPLE_FMT_S16 && in_fmt == AV_SAMPLE_FMT_S32P)
            ac->simd_f = ff_pack_2ch_int32_to_int16_neon;
        else if (out_fmt == AV_SAMPLE_FMT_S16P && in_fmt == AV_SAMPLE_FMT_S32)
            ac->simd_f = ff_unpack_2ch_int32_to_int16_neon;
        else if (out_fmt == AV_SAMPLE_FMT_FLT && in_fmt == AV_SAMPLE_FMT_S32P)
            ac->simd_f = ff_pack_2ch_int32_to_float_neon;
        else if (out_fmt == AV_SAMPLE_FMT_FLTP && in_fmt == AV_SAMPLE_FMT_S32)
            ac->simd_f = ff_unpack_2ch_int32_to_float_neon;
        else if (out_fmt == AV_SAMPLE_FMT_S32 && in_fmt == AV_SAMPLE_FMT_FLTP)
            ac->simd_f = ff_pack_2ch_float_to_int32_neon;
        else if (out_fmt == AV_SAMPLE_FMT_S32P && in_fmt == AV_SAMPLE_FMT_FLT)
            ac->simd_f = ff_unpack_2ch_float_to_int32_neon;
        else if (out_fmt == AV_SAMPLE_FMT_FLT && in_fmt == AV_SAMPLE_FMT_S16P)
            ac->simd_f = ff_pack_2ch_int16_to_float_neon;
        else if (out_fmt == AV_SAMPLE_FMT_FLTP && in_fmt == AV_SAMPLE_FMT_S16)
            ac->simd_f = ff_unpack_2ch_int16_to_float_neon;
        else if (out_fmt == AV_SAMPLE_FMT_S16 && in_fmt == AV_SAMPLE_FMT_FLTP)
            ac->simd_f = ff_pack_2ch_float_to_int16_neon;
        else if (out_fmt == AV_SAMPLE_FMT_S16P && in_fmt == AV_SAMPLE_FMT_FLT)
            ac->simd_f = ff_unpack_2ch_float_to_int16_neon;
    } else if (channels == 6) {
        if ((out_fmt == AV_SAMPLE_FMT_FLT && in_fmt == AV_SAMPLE_FMT_FLTP) ||
            (out_fmt == AV_SAMPLE_FMT_S32 && in_fmt == AV_SAMPLE_FMT_S32P))
            ac->simd_f = ff_pack_6ch_float_to_float_neon;
        else if ((out_fmt == AV_SAMPLE_FMT_FLTP && in_fmt == AV_SAMPLE_FMT_FLT) ||
                 (out_fmt == AV_SAMPLE_FMT_S32P && in_fmt == AV_SAMPLE_FMT_S32))
            ac->simd_f = ff_unpack_6ch_float_to_float_neon;
        else if (out_fmt == AV_SAMPLE_FMT_FLT && in_fmt == AV_SAMPLE_FMT_S32P)
            ac->simd_f = ff_pack_6ch_int32_to_float_neon;
        else if (out_fmt == AV_SAMPLE_FMT_FLTP && in_fmt == AV_SAMPLE_FMT_S32)
            ac->simd_f = ff_unpack_6ch_int32_to_float_neon;
        else if (out_fmt == AV_SAMPLE_FMT_S32 && in_fmt == AV_SAMPLE_FMT_FLTP)
            ac->simd_f = ff_pack_6ch_float_to_int32_neon;
        else if (out_fmt == AV_SAMPLE_FMT_S32P && in_fmt == AV_SAMPLE_FMT_FLT)
            ac->simd_f = ff_unpack_6ch_float_to_int32_neon;
        else if (out_fmt == AV_SAMPLE_FMT_S16 && in_fmt == AV_SAMPLE_FMT_S16P)
            ac->simd_f = ff_pack_6ch_int16_to_int16_neon;
        else if (out_fmt == AV_SAMPLE_FMT_S16P && in_fmt == AV_SAMPLE_FMT_S16)
            ac->simd_f = ff_unpack_6ch_int16_to_int16_neon;
        else if (out_fmt == AV_SAMPLE_FMT_S16 && in_fmt == AV_SAMPLE_FMT_FLTP)
            ac->simd_f = ff_pack_6ch_float_to_int16_neon;
    } else if (channels == 8) {
        if ((out_fmt == AV_SAMPLE_FMT_FLT && in_fmt == AV_SAMPLE_FMT_FLTP) ||
            (out_fmt == AV_SAMPLE_FMT_S32 && in_fmt == AV_SAMPLE_FMT_S32P))
            ac->simd_f = ff_pack_8ch_float_to_float_neon;
        else if ((out_fmt == AV_SAMPLE_FMT_FLTP && in_fmt == AV_SAMPLE_FMT_FLT) ||
                 (out_fmt == AV_SAMPLE_FMT_S32P && in_fmt == AV_SAMPLE_FMT_S32))
            ac->simd_f = ff_unpack_8ch_float_to_float_neon;
        else if (out_fmt == AV_SAMPLE_FMT_FLT && in_fmt == AV_SAMPLE_FMT_S32P)
            ac->simd_f = ff_pack_8ch_int32_to_float_neon;
        else if (out_fmt == AV_SAMPLE_FMT_FLTP && in_fmt == AV_SAMPLE_FMT_S32)
            ac->simd_f = ff_unpack_8ch_int32_to_float_neon;
        else if (out_fmt == AV_SAMPLE_FMT_S32 && in_fmt == AV_SAMPLE_FMT_FLTP)
            ac->simd_f = ff_pack_8ch_float_to_int32_neon;
        else if (out_fmt == AV_SAMPLE_FMT_S32P && in_fmt == AV_SAMPLE_FMT_FLT)
            ac->simd_f = ff_unpack_8ch_float_to_int32_neon;
        else if (out_fmt == AV_SAMPLE_FMT_S16 && in_fmt == AV_SAMPLE_FMT_S16P)
            ac->simd_f = ff_pack_8ch_int16_to_int16_neon;
        else if (out_fmt == AV_SAMPLE_FMT_S16P && in_fmt == AV_SAMPLE_FMT_S16)
            ac->simd_f = ff_unpack_8ch_int16_to_int16_neon;
        else if (out_fmt == AV_SAMPLE_FMT_S16 && in_fmt == AV_SAMPLE_FMT_FLTP)
            ac->simd_f = ff_pack_8ch_float_to_int16_neon;
    } else if (out_fmt == AV_SAMPLE_FMT_S16 && in_fmt == AV_SAMPLE_FMT_FLTP && channels > 2) {
        ac->simd_f = conv_fltp_to_s16_nch_neon;
    }
}
