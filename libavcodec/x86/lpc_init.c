/*
 * SIMD-optimized LPC functions
 * Copyright (c) 2007 Loren Merritt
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
#include "libavutil/x86/cpu.h"
#include "libavcodec/lpc.h"

void ff_lpc_apply_welch_window_sse2(const int32_t *data, ptrdiff_t len,
                                    double *w_data);
void ff_lpc_apply_welch_window_avx2(const int32_t *data, ptrdiff_t len,
                                    double *w_data);
void ff_lpc_compute_autocorr_sse2(const double *data, ptrdiff_t len, int lag,
                                  double *autoc);
void ff_lpc_compute_autocorr_fma3(const double *data, ptrdiff_t len, int lag,
                                  double *autoc);
void ff_lpc_compute_autocorr_avx512(const double *data, ptrdiff_t len, int lag,
                                    double *autoc);

av_cold void ff_lpc_init_x86(LPCContext *c)
{
    int cpu_flags = av_get_cpu_flags();

    if (EXTERNAL_SSE2(cpu_flags)) {
        c->lpc_apply_welch_window = ff_lpc_apply_welch_window_sse2;
#if ARCH_X86_64
        c->lpc_compute_autocorr   = ff_lpc_compute_autocorr_sse2;
#endif
    }

    if (EXTERNAL_AVX2(cpu_flags))
        c->lpc_apply_welch_window = ff_lpc_apply_welch_window_avx2;

#if ARCH_X86_64
    if (EXTERNAL_FMA3_FAST(cpu_flags))
        c->lpc_compute_autocorr   = ff_lpc_compute_autocorr_fma3;

    if (EXTERNAL_AVX512(cpu_flags))
        c->lpc_compute_autocorr   = ff_lpc_compute_autocorr_avx512;
#endif
}
