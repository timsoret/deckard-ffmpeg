/*
 * AArch64 NEON optimized JPEG 2000 DSP functions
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

#include <stddef.h>
#include <stdint.h>

#include "libavutil/attributes.h"
#include "libavutil/cpu.h"
#include "libavutil/aarch64/cpu.h"
#include "libavcodec/jpeg2000dsp.h"

void ff_ict_float_neon(void *src0, void *src1, void *src2, int csize);
void ff_rct_int_neon(void *src0, void *src1, void *src2, int csize);
void ff_ict_int_neon(void *src0, void *src1, void *src2, int csize);

void ff_dwt_hor_53_neon(int32_t *data, int32_t *tmp, int len, int cas);
void ff_dwt_hor_97_float_neon(float *data, float *tmp, int len, int cas);
void ff_dwt_hor_97_int_neon(int32_t *data, int32_t *tmp, int len, int cas);

void ff_dwt_ver_53_loop_neon(const int32_t *src_e, const int32_t *src_o,
                             ptrdiff_t src_stride, int32_t *dst,
                             ptrdiff_t dst_stride, int32_t *state,
                             int width, int n_iters);
void ff_dwt_ver_97_float_loop_neon(const float *src_e, const float *src_o,
                                   ptrdiff_t src_stride, float *dst,
                                   ptrdiff_t dst_stride, float *state,
                                   int width, int n_iters);
void ff_dwt_ver_97_int_loop_neon(const int32_t *src_e, const int32_t *src_o,
                                 ptrdiff_t src_stride, int32_t *dst,
                                 ptrdiff_t dst_stride, int32_t *state,
                                 int width, int n_iters);

av_cold void ff_jpeg2000dsp_init_aarch64(Jpeg2000DSPContext *c)
{
    int cpu_flags = av_get_cpu_flags();

    if (have_neon(cpu_flags)) {
        c->mct_decode[FF_DWT97]     = ff_ict_float_neon;
        c->mct_decode[FF_DWT53]     = ff_rct_int_neon;
        c->mct_decode[FF_DWT97_INT] = ff_ict_int_neon;

        c->dwt_hor_53            = ff_dwt_hor_53_neon;
        c->dwt_hor_97_float      = ff_dwt_hor_97_float_neon;
        c->dwt_hor_97_int        = ff_dwt_hor_97_int_neon;
        c->dwt_ver_53_loop       = ff_dwt_ver_53_loop_neon;
        c->dwt_ver_97_float_loop = ff_dwt_ver_97_float_loop_neon;
        c->dwt_ver_97_int_loop   = ff_dwt_ver_97_int_loop_neon;
    }
}
