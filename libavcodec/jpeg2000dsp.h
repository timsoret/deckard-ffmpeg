/*
 * JPEG 2000 DSP functions
 * Copyright (c) 2007 Kamil Nowosad
 * Copyright (c) 2013 Nicolas Bertrand <nicoinattendu@gmail.com>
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

#ifndef AVCODEC_JPEG2000DSP_H
#define AVCODEC_JPEG2000DSP_H

#include <stddef.h>
#include <stdint.h>
#include "jpeg2000dwt.h"

typedef struct Jpeg2000DSPContext {
    void (*mct_decode[FF_DWT_NB])(void *src0, void *src1, void *src2, int csize);

    void (*dwt_hor_53)(int32_t *data, int32_t *tmp, int len, int cas);
    void (*dwt_hor_97_float)(float *data, float *tmp, int len, int cas);
    void (*dwt_hor_97_int)(int32_t *data, int32_t *tmp, int len, int cas);

    void (*dwt_ver_53_loop)(const int32_t *src_e, const int32_t *src_o,
                            ptrdiff_t src_stride, int32_t *dst,
                            ptrdiff_t dst_stride, int32_t *state,
                            int width, int n_iters);
    void (*dwt_ver_97_float_loop)(const float *src_e, const float *src_o,
                                  ptrdiff_t src_stride, float *dst,
                                  ptrdiff_t dst_stride, float *state,
                                  int width, int n_iters);
    void (*dwt_ver_97_int_loop)(const int32_t *src_e, const int32_t *src_o,
                                ptrdiff_t src_stride, int32_t *dst,
                                ptrdiff_t dst_stride, int32_t *state,
                                int width, int n_iters);
} Jpeg2000DSPContext;

extern const float ff_jpeg2000_f_ict_params[4];

void ff_jpeg2000dsp_init(Jpeg2000DSPContext *c);
void ff_jpeg2000dsp_init_aarch64(Jpeg2000DSPContext *c);
void ff_jpeg2000dsp_init_riscv(Jpeg2000DSPContext *c);
void ff_jpeg2000dsp_init_x86(Jpeg2000DSPContext *c);

#endif /* AVCODEC_JPEG2000DSP_H */
