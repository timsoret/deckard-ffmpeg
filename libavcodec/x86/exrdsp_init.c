/*
 * OpenEXR (.exr) image decoder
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

#include "libavutil/attributes.h"
#include "libavutil/x86/cpu.h"
#include "libavcodec/exrdsp.h"

void ff_reorder_pixels_sse2(uint8_t *dst, const uint8_t *src, ptrdiff_t size);

void ff_reorder_pixels_avx2(uint8_t *dst, const uint8_t *src, ptrdiff_t size);

void ff_predictor_ssse3(uint8_t *src, ptrdiff_t size);

void ff_predictor_avx(uint8_t *src, ptrdiff_t size);

void ff_predictor_avx2(uint8_t *src, ptrdiff_t size);

#if ARCH_X86_64 && HAVE_AVX_EXTERNAL
void ff_dwa_idct_8x8_avx(float *block, const float coef[7]);
void ff_exr_float_to_half_f16c(uint16_t *dst, const float *src, ptrdiff_t n);
#endif

#if ARCH_X86_64 && HAVE_AVX2_EXTERNAL
void ff_b44_unpack_block_avx2(uint8_t *dst, ptrdiff_t stride, const uint8_t src[14]);
void ff_wav_decode_14_p1_avx2(uint16_t *r0, uint16_t *r1, int nx);
void ff_wav_decode_16_p1_avx2(uint16_t *r0, uint16_t *r1, int nx);
void ff_pxr24_half_avx2(uint8_t *dst, const uint8_t *hi, const uint8_t *lo, ptrdiff_t width);
void ff_exr_reorder_and_predict_avx2(uint8_t *dst, const uint8_t *src, ptrdiff_t size);
int64_t ff_exr_rle_compress_avx2(uint8_t *out, int64_t out_size, const uint8_t *in, int64_t in_size);
#endif

#if ARCH_X86_64 && HAVE_AVX512_EXTERNAL
void ff_exr_reorder_and_predict_avx512(uint8_t *dst, const uint8_t *src, ptrdiff_t size);
void ff_exr_float_to_half_avx512(uint16_t *dst, const float *src, ptrdiff_t n);
#endif

av_cold void ff_exrdsp_init_x86(ExrDSPContext *dsp)
{
    int cpu_flags = av_get_cpu_flags();

    if (EXTERNAL_SSE2(cpu_flags)) {
        dsp->reorder_pixels = ff_reorder_pixels_sse2;
    }
    if (EXTERNAL_SSSE3(cpu_flags)) {
        dsp->predictor = ff_predictor_ssse3;
    }
    if (EXTERNAL_AVX(cpu_flags)) {
        dsp->predictor = ff_predictor_avx;
#if ARCH_X86_64 && HAVE_AVX_EXTERNAL
        dsp->dwa_idct_8x8 = ff_dwa_idct_8x8_avx;
#endif
    }
    if (EXTERNAL_F16C_FAST(cpu_flags)) {
#if ARCH_X86_64 && HAVE_AVX_EXTERNAL
        dsp->float_to_half = ff_exr_float_to_half_f16c;
#endif
    }
    if (EXTERNAL_AVX2_FAST(cpu_flags)) {
        dsp->reorder_pixels = ff_reorder_pixels_avx2;
        dsp->predictor      = ff_predictor_avx2;
#if ARCH_X86_64 && HAVE_AVX2_EXTERNAL
        dsp->b44_unpack_block    = ff_b44_unpack_block_avx2;
        dsp->wav_decode_14_p1    = ff_wav_decode_14_p1_avx2;
        dsp->wav_decode_16_p1    = ff_wav_decode_16_p1_avx2;
        dsp->pxr24_half          = ff_pxr24_half_avx2;
        dsp->reorder_and_predict = ff_exr_reorder_and_predict_avx2;
        dsp->rle_compress        = ff_exr_rle_compress_avx2;
#endif
    }
    if (EXTERNAL_AVX512(cpu_flags)) {
#if ARCH_X86_64 && HAVE_AVX512_EXTERNAL
        dsp->reorder_and_predict = ff_exr_reorder_and_predict_avx512;
        dsp->float_to_half       = ff_exr_float_to_half_avx512;
#endif
    }
}
