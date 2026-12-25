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

#include <string.h>
#include "config.h"
#include "libavutil/attributes.h"
#include "libavutil/macros.h"
#include "jpeg2000dsp.h"

/* Inverse ICT parameters in float and integer.
 * int value = (float value) * (1<<16) */
const float ff_jpeg2000_f_ict_params[4] = {
    1.402f,
    0.34413f,
    0.71414f,
    1.772f
};

static const int i_ict_params[4] = {
     91881,
     22553,
     46802,
    116130
};

static void ict_float(void *_src0, void *_src1, void *_src2, int csize)
{
    const float *const f_ict_params = ff_jpeg2000_f_ict_params;
    float *src0 = _src0, *src1 = _src1, *src2 = _src2;
    float i0f, i1f, i2f;
    int i;

    for (i = 0; i < csize; i++) {
        i0f = *src0 + (f_ict_params[0] * *src2);
        i1f = *src0 - (f_ict_params[1] * *src1)
                    - (f_ict_params[2] * *src2);
        i2f = *src0 + (f_ict_params[3] * *src1);
        *src0++ = i0f;
        *src1++ = i1f;
        *src2++ = i2f;
    }
}

static void ict_int(void *_src0, void *_src1, void *_src2, int csize)
{
    int32_t *src0 = _src0, *src1 = _src1, *src2 = _src2;
    int32_t i0, i1, i2;
    int i;

    for (i = 0; i < csize; i++) {
        i0 = *src0 + *src2 + ((int)((26345U * *src2) + (1 << 15)) >> 16);
        i1 = *src0 - ((int)(((unsigned)i_ict_params[1] * *src1) + (1 << 15)) >> 16)
                   - ((int)(((unsigned)i_ict_params[2] * *src2) + (1 << 15)) >> 16);
        i2 = *src0 + (2 * *src1) + ((int)((-14942U * *src1) + (1 << 15)) >> 16);
        *src0++ = i0;
        *src1++ = i1;
        *src2++ = i2;
    }
}

static void rct_int(void *_src0, void *_src1, void *_src2, int csize)
{
    uint32_t *src0 = _src0, *src1 = _src1, *src2 = _src2;
    int i;

    for (i = 0; i < csize; i++) {
        uint32_t i1 = *src0 - ((int32_t)(*src2 + *src1) >> 2);
        int32_t i0 = i1 + *src2;
        int32_t i2 = i1 + *src1;
        *src0++ = i0;
        *src1++ = i1;
        *src2++ = i2;
    }
}

static void dwt_hor_53_c(int32_t *data, int32_t *tmp, int len, int cas)
{
    int n_even, n_odd, pairs, k;
    int32_t *ebuf, *obuf;
    const int32_t *oleft, *eleft;

    if (len <= 1) {
        if (len == 1 && cas)
            data[0] >>= 1;
        return;
    }

    n_even = (len + 1 - cas) >> 1;
    n_odd  = (len + cas) >> 1;
    ebuf   = tmp + 8;
    obuf   = ebuf + ((n_even + 15) & ~7);

    memcpy(obuf, data + n_even, n_odd * sizeof(*obuf));
    obuf[-1]    = obuf[0];
    obuf[n_odd] = obuf[n_odd - 1];
    oleft = cas ? obuf : obuf - 1;

    for (k = 0; k < n_even; k++)
        ebuf[k] = (uint32_t)data[k] - ((int32_t)((uint32_t)oleft[k] + (uint32_t)oleft[k + 1] + 2U) >> 2);

    ebuf[-1]     = ebuf[0];
    ebuf[n_even] = ebuf[n_even - 1];
    eleft = cas ? ebuf - 1 : ebuf;

    pairs = len >> 1;
    if (!cas) {
        for (k = 0; k < pairs; k++) {
            int32_t o1 = (uint32_t)obuf[k] + ((int32_t)((uint32_t)eleft[k] + (uint32_t)eleft[k + 1]) >> 1);
            data[2 * k]     = ebuf[k];
            data[2 * k + 1] = o1;
        }
        if (len & 1)
            data[len - 1] = ebuf[pairs];
    } else {
        for (k = 0; k < pairs; k++) {
            int32_t o1 = (uint32_t)obuf[k] + ((int32_t)((uint32_t)eleft[k] + (uint32_t)eleft[k + 1]) >> 1);
            data[2 * k]     = o1;
            data[2 * k + 1] = ebuf[k];
        }
        if (len & 1)
            data[len - 1] = (uint32_t)obuf[pairs] + ((int32_t)((uint32_t)eleft[pairs] + (uint32_t)eleft[pairs + 1]) >> 1);
    }
}

static void dwt_hor_97_float_c(float *data, float *tmp, int len, int cas)
{
    int n_even, n_odd, pairs, k;
    float *ebuf, *obuf;
    const float *oleft, *eleft;

    if (len <= 1) {
        if (len == 1)
            data[0] *= cas ? (F_LFTG_K / 2.0f) : F_LFTG_X;
        return;
    }

    n_even = (len + 1 - cas) >> 1;
    n_odd  = (len + cas) >> 1;
    ebuf   = tmp + 8;
    obuf   = ebuf + ((n_even + 15) & ~7);

    memcpy(obuf, data + n_even, n_odd * sizeof(*obuf));
    obuf[-1]    = obuf[0];
    obuf[n_odd] = obuf[n_odd - 1];
    oleft = cas ? obuf : obuf - 1;

    for (k = 0; k < n_even; k++)
        ebuf[k] = data[k] - F_LFTG_DELTA * (oleft[k] + oleft[k + 1]);

    ebuf[-1]     = ebuf[0];
    ebuf[n_even] = ebuf[n_even - 1];
    eleft = cas ? ebuf - 1 : ebuf;

    for (k = 0; k < n_odd; k++)
        obuf[k] -= F_LFTG_GAMMA * (eleft[k] + eleft[k + 1]);

    obuf[-1]    = obuf[0];
    obuf[n_odd] = obuf[n_odd - 1];

    for (k = 0; k < n_even; k++)
        ebuf[k] += F_LFTG_BETA * (oleft[k] + oleft[k + 1]);

    ebuf[-1]     = ebuf[0];
    ebuf[n_even] = ebuf[n_even - 1];

    pairs = len >> 1;
    if (!cas) {
        for (k = 0; k < pairs; k++) {
            float o1 = obuf[k] + F_LFTG_ALPHA * (eleft[k] + eleft[k + 1]);
            data[2 * k]     = ebuf[k];
            data[2 * k + 1] = o1;
        }
        if (len & 1)
            data[len - 1] = ebuf[pairs];
    } else {
        for (k = 0; k < pairs; k++) {
            float o1 = obuf[k] + F_LFTG_ALPHA * (eleft[k] + eleft[k + 1]);
            data[2 * k]     = o1;
            data[2 * k + 1] = ebuf[k];
        }
        if (len & 1)
            data[len - 1] = obuf[pairs] + F_LFTG_ALPHA * (eleft[pairs] + eleft[pairs + 1]);
    }
}

static void dwt_hor_97_int_c(int32_t *data, int32_t *tmp, int len, int cas)
{
    int n_even, n_odd, pairs, k;
    int32_t *ebuf, *obuf;
    const int32_t *oleft, *eleft;

    if (len <= 1) {
        if (len == 1) {
            if (cas)
                data[0] = (data[0] * I_LFTG_K + (1 << 16)) >> 17;
            else
                data[0] = (data[0] * I_LFTG_X + (1 << 15)) >> 16;
        }
        return;
    }

    n_even = (len + 1 - cas) >> 1;
    n_odd  = (len + cas) >> 1;
    ebuf   = tmp + 8;
    obuf   = ebuf + ((n_even + 15) & ~7);

    memcpy(obuf, data + n_even, n_odd * sizeof(*obuf));
    obuf[-1]    = obuf[0];
    obuf[n_odd] = obuf[n_odd - 1];
    oleft = cas ? obuf : obuf - 1;

    for (k = 0; k < n_even; k++)
        ebuf[k] = (int32_t)((uint32_t)data[k] - (uint32_t)(int32_t)((I_LFTG_DELTA * (oleft[k] + (int64_t)oleft[k + 1]) + (1 << 15)) >> 16));

    ebuf[-1]     = ebuf[0];
    ebuf[n_even] = ebuf[n_even - 1];
    eleft = cas ? ebuf - 1 : ebuf;

    for (k = 0; k < n_odd; k++)
        obuf[k] = (int32_t)((uint32_t)obuf[k] - (uint32_t)(int32_t)((I_LFTG_GAMMA * (eleft[k] + (int64_t)eleft[k + 1]) + (1 << 15)) >> 16));

    obuf[-1]    = obuf[0];
    obuf[n_odd] = obuf[n_odd - 1];

    for (k = 0; k < n_even; k++)
        ebuf[k] = (int32_t)((uint32_t)ebuf[k] + (uint32_t)(int32_t)((I_LFTG_BETA * (oleft[k] + (int64_t)oleft[k + 1]) + (1 << 15)) >> 16));

    ebuf[-1]     = ebuf[0];
    ebuf[n_even] = ebuf[n_even - 1];

    pairs = len >> 1;
    if (!cas) {
        for (k = 0; k < pairs; k++) {
            int64_t sum = eleft[k] + (int64_t)eleft[k + 1];
            int32_t o1  = (int32_t)((uint32_t)obuf[k] + (uint32_t)(int32_t)sum + (uint32_t)(int32_t)((I_LFTG_ALPHA_PRIME * sum + (1 << 15)) >> 16));
            data[2 * k]     = ebuf[k];
            data[2 * k + 1] = o1;
        }
        if (len & 1)
            data[len - 1] = ebuf[pairs];
    } else {
        for (k = 0; k < pairs; k++) {
            int64_t sum = eleft[k] + (int64_t)eleft[k + 1];
            int32_t o1  = (int32_t)((uint32_t)obuf[k] + (uint32_t)(int32_t)sum + (uint32_t)(int32_t)((I_LFTG_ALPHA_PRIME * sum + (1 << 15)) >> 16));
            data[2 * k]     = o1;
            data[2 * k + 1] = ebuf[k];
        }
        if (len & 1) {
            int64_t sum = eleft[pairs] + (int64_t)eleft[pairs + 1];
            data[len - 1] = (int32_t)((uint32_t)obuf[pairs] + (uint32_t)(int32_t)sum + (uint32_t)(int32_t)((I_LFTG_ALPHA_PRIME * sum + (1 << 15)) >> 16));
        }
    }
}

static void dwt_ver_53_loop_c(const int32_t *src_e, const int32_t *src_o,
                              ptrdiff_t src_stride, int32_t *dst,
                              ptrdiff_t dst_stride, int32_t *state,
                              int width, int n_iters)
{
    int32_t *st0 = state;
    int32_t *st1 = state + FF_DWT_VER_STRIP_MAX;
    ptrdiff_t s_step = src_stride / (ptrdiff_t)sizeof(int32_t);
    ptrdiff_t d_step = dst_stride / (ptrdiff_t)sizeof(int32_t);

    for (int k = 0; k < n_iters; k++) {
        int32_t *dst1 = dst + d_step;
        for (int x = 0; x < width; x++) {
            uint32_t o_prev  = st0[x];
            uint32_t e1_prev = st1[x];
            uint32_t o_cur   = src_o[x];
            uint32_t e1_cur  = (uint32_t)src_e[x] - ((int32_t)(o_prev + o_cur + 2U) >> 2);
            uint32_t o1_prev = o_prev + ((int32_t)(e1_prev + e1_cur) >> 1);
            dst[x]  = o1_prev;
            dst1[x] = e1_cur;
            st0[x]  = o_cur;
            st1[x]  = e1_cur;
        }
        src_e += s_step;
        src_o += s_step;
        dst   += 2 * d_step;
    }
}

static void dwt_ver_97_float_loop_c(const float *src_e, const float *src_o,
                                    ptrdiff_t src_stride, float *dst,
                                    ptrdiff_t dst_stride, float *state,
                                    int width, int n_iters)
{
    float *st0 = state;
    float *st1 = state + FF_DWT_VER_STRIP_MAX;
    float *st2 = state + 2 * FF_DWT_VER_STRIP_MAX;
    float *st3 = state + 3 * FF_DWT_VER_STRIP_MAX;
    ptrdiff_t s_step = src_stride / (ptrdiff_t)sizeof(float);
    ptrdiff_t d_step = dst_stride / (ptrdiff_t)sizeof(float);

    for (int k = 0; k < n_iters; k++) {
        float *dst1 = dst + d_step;
        for (int x = 0; x < width; x++) {
            float o_prev  = st0[x];
            float e1_prev = st1[x];
            float o1_prev = st2[x];
            float e2_prev = st3[x];
            float o_cur   = src_o[x];
            float e1_cur  = src_e[x] - F_LFTG_DELTA * (o_prev  + o_cur);
            float o1_cur  = o_prev   - F_LFTG_GAMMA * (e1_prev + e1_cur);
            float e2_cur  = e1_prev  + F_LFTG_BETA  * (o1_prev + o1_cur);
            float o2_prev = o1_prev  + F_LFTG_ALPHA * (e2_prev + e2_cur);
            dst[x]  = o2_prev;
            dst1[x] = e2_cur;
            st0[x]  = o_cur;
            st1[x]  = e1_cur;
            st2[x]  = o1_cur;
            st3[x]  = e2_cur;
        }
        src_e += s_step;
        src_o += s_step;
        dst   += 2 * d_step;
    }
}

static void dwt_ver_97_int_loop_c(const int32_t *src_e, const int32_t *src_o,
                                  ptrdiff_t src_stride, int32_t *dst,
                                  ptrdiff_t dst_stride, int32_t *state,
                                  int width, int n_iters)
{
    int32_t *st0 = state;
    int32_t *st1 = state + FF_DWT_VER_STRIP_MAX;
    int32_t *st2 = state + 2 * FF_DWT_VER_STRIP_MAX;
    int32_t *st3 = state + 3 * FF_DWT_VER_STRIP_MAX;
    ptrdiff_t s_step = src_stride / (ptrdiff_t)sizeof(int32_t);
    ptrdiff_t d_step = dst_stride / (ptrdiff_t)sizeof(int32_t);

    for (int k = 0; k < n_iters; k++) {
        int32_t *dst1 = dst + d_step;
        for (int x = 0; x < width; x++) {
            int32_t o_prev  = st0[x];
            int32_t e1_prev = st1[x];
            int32_t o1_prev = st2[x];
            int32_t e2_prev = st3[x];
            int32_t o_cur   = src_o[x];
            int32_t e1_cur  = (int32_t)((uint32_t)src_e[x] - (uint32_t)(int32_t)((I_LFTG_DELTA * (o_prev  + (int64_t)o_cur)  + (1 << 15)) >> 16));
            int32_t o1_cur  = (int32_t)((uint32_t)o_prev   - (uint32_t)(int32_t)((I_LFTG_GAMMA * (e1_prev + (int64_t)e1_cur) + (1 << 15)) >> 16));
            int32_t e2_cur  = (int32_t)((uint32_t)e1_prev  + (uint32_t)(int32_t)((I_LFTG_BETA  * (o1_prev + (int64_t)o1_cur) + (1 << 15)) >> 16));
            int64_t sum     = e2_prev + (int64_t)e2_cur;
            int32_t o2_prev = (int32_t)((uint32_t)o1_prev  + (uint32_t)(int32_t)sum + (uint32_t)(int32_t)((I_LFTG_ALPHA_PRIME * sum + (1 << 15)) >> 16));
            dst[x]  = o2_prev;
            dst1[x] = e2_cur;
            st0[x]  = o_cur;
            st1[x]  = e1_cur;
            st2[x]  = o1_cur;
            st3[x]  = e2_cur;
        }
        src_e += s_step;
        src_o += s_step;
        dst   += 2 * d_step;
    }
}

static void dwt_hor_fwd_53_c(int32_t *data, int32_t *tmp, int len, int cas)
{
    int n_even, n_odd, pairs, k;
    int32_t *ebuf, *obuf;
    const int32_t *eleft, *oleft;

    if (len <= 1) {
        if (len == 1 && cas)
            data[0] = (int32_t)((uint32_t)data[0] << 1);
        return;
    }

    n_even = (len + 1 - cas) >> 1;
    n_odd  = (len + cas) >> 1;
    pairs  = len >> 1;
    ebuf   = tmp + 8;
    obuf   = ebuf + ((n_even + 15) & ~7);

    if (!cas) {
        for (k = 0; k < pairs; k++) {
            ebuf[k] = data[2 * k];
            obuf[k] = data[2 * k + 1];
        }
        if (len & 1)
            ebuf[pairs] = data[len - 1];
    } else {
        for (k = 0; k < pairs; k++) {
            obuf[k] = data[2 * k];
            ebuf[k] = data[2 * k + 1];
        }
        if (len & 1)
            obuf[pairs] = data[len - 1];
    }

    ebuf[-1]     = ebuf[0];
    ebuf[n_even] = ebuf[n_even - 1];
    eleft = cas ? ebuf - 1 : ebuf;

    for (k = 0; k < n_odd; k++)
        obuf[k] = (int32_t)((uint32_t)obuf[k] - (uint32_t)((int32_t)((uint32_t)eleft[k] + (uint32_t)eleft[k + 1]) >> 1));

    obuf[-1]    = obuf[0];
    obuf[n_odd] = obuf[n_odd - 1];
    oleft = cas ? obuf : obuf - 1;

    for (k = 0; k < n_even; k++)
        data[k] = (int32_t)((uint32_t)ebuf[k] + (uint32_t)((int32_t)((uint32_t)oleft[k] + (uint32_t)oleft[k + 1] + 2U) >> 2));

    memcpy(data + n_even, obuf, n_odd * sizeof(*obuf));
}

static void dwt_hor_fwd_97_int_c(int32_t *data, int32_t *tmp, int len, int cas)
{
    int n_even, n_odd, pairs, k;
    int32_t *ebuf, *obuf;
    const int32_t *eleft, *oleft;

    if (len <= 1) {
        if (len == 1) {
            if (cas)
                data[0] = (int32_t)((data[0] * I_LFTG_X + (1 << 14)) >> 15);
            else
                data[0] = (int32_t)((data[0] * I_LFTG_K + (1 << 15)) >> 16);
        }
        return;
    }

    n_even = (len + 1 - cas) >> 1;
    n_odd  = (len + cas) >> 1;
    pairs  = len >> 1;
    ebuf   = tmp + 8;
    obuf   = ebuf + ((n_even + 15) & ~7);

    if (!cas) {
        for (k = 0; k < pairs; k++) {
            ebuf[k] = data[2 * k];
            obuf[k] = data[2 * k + 1];
        }
        if (len & 1)
            ebuf[pairs] = data[len - 1];
    } else {
        for (k = 0; k < pairs; k++) {
            obuf[k] = data[2 * k];
            ebuf[k] = data[2 * k + 1];
        }
        if (len & 1)
            obuf[pairs] = data[len - 1];
    }

    ebuf[-1]     = ebuf[0];
    ebuf[n_even] = ebuf[n_even - 1];
    eleft = cas ? ebuf - 1 : ebuf;
    oleft = cas ? obuf : obuf - 1;

    for (k = 0; k < n_odd; k++) {
        int64_t sum = eleft[k] + (int64_t)eleft[k + 1];
        obuf[k] = (int32_t)((uint32_t)obuf[k] - (uint32_t)(int32_t)sum
                            - (uint32_t)(int32_t)((I_LFTG_ALPHA_PRIME * sum + (1 << 15)) >> 16));
    }

    obuf[-1]    = obuf[0];
    obuf[n_odd] = obuf[n_odd - 1];

    for (k = 0; k < n_even; k++)
        ebuf[k] = (int32_t)((uint32_t)ebuf[k] - (uint32_t)(int32_t)((I_LFTG_BETA * (oleft[k] + (int64_t)oleft[k + 1]) + (1 << 15)) >> 16));

    ebuf[-1]     = ebuf[0];
    ebuf[n_even] = ebuf[n_even - 1];

    for (k = 0; k < n_odd; k++)
        obuf[k] = (int32_t)((uint32_t)obuf[k] + (uint32_t)(int32_t)((I_LFTG_GAMMA * (eleft[k] + (int64_t)eleft[k + 1]) + (1 << 15)) >> 16));

    obuf[-1]    = obuf[0];
    obuf[n_odd] = obuf[n_odd - 1];

    for (k = 0; k < n_even; k++)
        data[k] = (int32_t)((uint32_t)ebuf[k] + (uint32_t)(int32_t)((I_LFTG_DELTA * (oleft[k] + (int64_t)oleft[k + 1]) + (1 << 15)) >> 16));

    memcpy(data + n_even, obuf, n_odd * sizeof(*obuf));
}

static void dwt_ver_fwd_53_loop_c(const int32_t *src, ptrdiff_t src_stride,
                                  int32_t *dst_e, int32_t *dst_o,
                                  ptrdiff_t dst_stride, int32_t *state,
                                  int width, int n_iters)
{
    int32_t *st0 = state;
    int32_t *st1 = state + FF_DWT_VER_STRIP_MAX;
    ptrdiff_t s_step = src_stride / (ptrdiff_t)sizeof(int32_t);
    ptrdiff_t d_step = dst_stride / (ptrdiff_t)sizeof(int32_t);

    for (int k = 0; k < n_iters; k++) {
        const int32_t *src_e = src + s_step;
        for (int x = 0; x < width; x++) {
            uint32_t e_prev  = st0[x];
            uint32_t o1_prev = st1[x];
            uint32_t e_cur   = src_e[x];
            uint32_t o1_cur  = (uint32_t)src[x] - (uint32_t)((int32_t)(e_prev + e_cur) >> 1);
            uint32_t e1_prev = e_prev + (uint32_t)((int32_t)(o1_prev + o1_cur + 2U) >> 2);
            dst_e[x] = e1_prev;
            dst_o[x] = o1_cur;
            st0[x]   = e_cur;
            st1[x]   = o1_cur;
        }
        src   += 2 * s_step;
        dst_e += d_step;
        dst_o += d_step;
    }
}

static void dwt_ver_fwd_97_int_loop_c(const int32_t *src, ptrdiff_t src_stride,
                                      int32_t *dst_e, int32_t *dst_o,
                                      ptrdiff_t dst_stride, int32_t *state,
                                      int width, int n_iters)
{
    int32_t *st0 = state;
    int32_t *st1 = state + FF_DWT_VER_STRIP_MAX;
    int32_t *st2 = state + 2 * FF_DWT_VER_STRIP_MAX;
    int32_t *st3 = state + 3 * FF_DWT_VER_STRIP_MAX;
    ptrdiff_t s_step = src_stride / (ptrdiff_t)sizeof(int32_t);
    ptrdiff_t d_step = dst_stride / (ptrdiff_t)sizeof(int32_t);

    for (int k = 0; k < n_iters; k++) {
        const int32_t *src_e = src + s_step;
        for (int x = 0; x < width; x++) {
            int32_t e0_prev = st0[x];
            int32_t o1_prev = st1[x];
            int32_t e1_prev = st2[x];
            int32_t o2_prev = st3[x];
            int32_t e0_cur  = src_e[x];
            int64_t sum     = e0_prev + (int64_t)e0_cur;
            int32_t o1_cur  = (int32_t)((uint32_t)src[x] - (uint32_t)(int32_t)sum
                                        - (uint32_t)(int32_t)((I_LFTG_ALPHA_PRIME * sum + (1 << 15)) >> 16));
            int32_t e1_cur  = (int32_t)((uint32_t)e0_prev - (uint32_t)(int32_t)((I_LFTG_BETA  * (o1_prev + (int64_t)o1_cur) + (1 << 15)) >> 16));
            int32_t o2_cur  = (int32_t)((uint32_t)o1_prev + (uint32_t)(int32_t)((I_LFTG_GAMMA * (e1_prev + (int64_t)e1_cur) + (1 << 15)) >> 16));
            int32_t e2_prev = (int32_t)((uint32_t)e1_prev + (uint32_t)(int32_t)((I_LFTG_DELTA * (o2_prev + (int64_t)o2_cur) + (1 << 15)) >> 16));
            dst_e[x] = e2_prev;
            dst_o[x] = o2_cur;
            st0[x]   = e0_cur;
            st1[x]   = o1_cur;
            st2[x]   = e1_cur;
            st3[x]   = o2_cur;
        }
        src   += 2 * s_step;
        dst_e += d_step;
        dst_o += d_step;
    }
}

static void dwt_preshift_97_c(int32_t *data, ptrdiff_t stride,
                              int width, int height)
{
    for (int y = 0; y < height; y++) {
        for (int x = 0; x < width; x++)
            data[x] = (int32_t)((uint32_t)data[x] << I_PRESHIFT);
        data = (int32_t *)((uint8_t *)data + stride);
    }
}

static void dwt_unshift_97_c(int32_t *data, int len)
{
    for (int i = 0; i < len; i++)
        data[i] = (int32_t)((uint32_t)data[i] + (1U << (I_PRESHIFT - 1))) >> I_PRESHIFT;
}

static int cblk_quant_prep_53_c(int32_t *dst_data, uint16_t *dst_flags,
                                int32_t *col_or, ptrdiff_t t1_stride,
                                const int32_t *src, ptrdiff_t src_stride,
                                int width, int height)
{
    int32_t max_val = 0;

    memset(dst_flags, 0, (size_t)(width + 2) * sizeof(uint16_t));
    memset(dst_flags + (ptrdiff_t)(height + 1) * t1_stride, 0,
           (size_t)(width + 2) * sizeof(uint16_t));

    for (int y0 = 0; y0 < height; y0 += 4) {
        int32_t *co = col_or + (ptrdiff_t)(y0 >> 2) * FF_J2K_COL_OR_STRIDE;
        int y1 = FFMIN(y0 + 4, height);

        for (int x = 0; x < width; x++)
            co[x] = 0;

        for (int y = y0; y < y1; y++) {
            uint16_t *frow      = dst_flags + (ptrdiff_t)(y + 1) * t1_stride;
            int32_t *drow       = dst_data  + (ptrdiff_t)y * t1_stride;
            const int32_t *srow = src       + (ptrdiff_t)y * src_stride;

            frow[0]         = 0;
            frow[width + 1] = 0;
            for (int x = 0; x < width; x++) {
                int32_t q   = (int32_t)((uint32_t)srow[x] << 6);
                int32_t mag = q < 0 ? (int32_t)(-(uint32_t)q) : q;
                frow[x + 1] = q < 0 ? 0x8000 : 0;
                drow[x]     = mag;
                co[x]      |= mag;
                if (mag > max_val)
                    max_val = mag;
            }
        }
    }
    return max_val;
}

static int cblk_quant_prep_97_c(int32_t *dst_data, uint16_t *dst_flags,
                                int32_t *col_or, ptrdiff_t t1_stride,
                                const int32_t *src, ptrdiff_t src_stride,
                                int width, int height, int32_t multiplier)
{
    int32_t max_val = 0;

    memset(dst_flags, 0, (size_t)(width + 2) * sizeof(uint16_t));
    memset(dst_flags + (ptrdiff_t)(height + 1) * t1_stride, 0,
           (size_t)(width + 2) * sizeof(uint16_t));

    for (int y0 = 0; y0 < height; y0 += 4) {
        int32_t *co = col_or + (ptrdiff_t)(y0 >> 2) * FF_J2K_COL_OR_STRIDE;
        int y1 = FFMIN(y0 + 4, height);

        for (int x = 0; x < width; x++)
            co[x] = 0;

        for (int y = y0; y < y1; y++) {
            uint16_t *frow      = dst_flags + (ptrdiff_t)(y + 1) * t1_stride;
            int32_t *drow       = dst_data  + (ptrdiff_t)y * t1_stride;
            const int32_t *srow = src       + (ptrdiff_t)y * src_stride;

            frow[0]         = 0;
            frow[width + 1] = 0;
            for (int x = 0; x < width; x++) {
                int32_t q   = (int32_t)(((int64_t)srow[x] * (int64_t)multiplier) >> 9);
                int32_t mag = q < 0 ? (int32_t)(-(uint32_t)q) : q;
                frow[x + 1] = q < 0 ? 0x8000 : 0;
                drow[x]     = mag;
                co[x]      |= mag;
                if (mag > max_val)
                    max_val = mag;
            }
        }
    }
    return max_val;
}

static void copy_plane_8_c(int32_t *dst, const uint8_t *src,
                           ptrdiff_t src_linesize, int width, int height,
                           int bias)
{
    for (int y = 0; y < height; y++) {
        for (int x = 0; x < width; x++)
            *dst++ = (int32_t)src[x] - bias;
        src += src_linesize;
    }
}

static void copy_plane_16_c(int32_t *dst, const uint16_t *src,
                            ptrdiff_t src_linesize, int width, int height,
                            int bias)
{
    for (int y = 0; y < height; y++) {
        for (int x = 0; x < width; x++)
            *dst++ = (int32_t)src[x] - bias;
        src = (const uint16_t *)((const uint8_t *)src + src_linesize);
    }
}

av_cold void ff_jpeg2000dsp_init(Jpeg2000DSPContext *c)
{
    c->mct_decode[FF_DWT97]     = ict_float;
    c->mct_decode[FF_DWT53]     = rct_int;
    c->mct_decode[FF_DWT97_INT] = ict_int;

    c->dwt_hor_53              = dwt_hor_53_c;
    c->dwt_hor_97_float        = dwt_hor_97_float_c;
    c->dwt_hor_97_int          = dwt_hor_97_int_c;
    c->dwt_ver_53_loop         = dwt_ver_53_loop_c;
    c->dwt_ver_97_float_loop   = dwt_ver_97_float_loop_c;
    c->dwt_ver_97_int_loop     = dwt_ver_97_int_loop_c;

    c->dwt_hor_fwd_53          = dwt_hor_fwd_53_c;
    c->dwt_hor_fwd_97_int      = dwt_hor_fwd_97_int_c;
    c->dwt_ver_fwd_53_loop     = dwt_ver_fwd_53_loop_c;
    c->dwt_ver_fwd_97_int_loop = dwt_ver_fwd_97_int_loop_c;
    c->dwt_preshift_97         = dwt_preshift_97_c;
    c->dwt_unshift_97          = dwt_unshift_97_c;
    c->cblk_quant_prep_53      = cblk_quant_prep_53_c;
    c->cblk_quant_prep_97      = cblk_quant_prep_97_c;
    c->copy_plane_8            = copy_plane_8_c;
    c->copy_plane_16           = copy_plane_16_c;

#if ARCH_AARCH64
    ff_jpeg2000dsp_init_aarch64(c);
#elif ARCH_RISCV
    ff_jpeg2000dsp_init_riscv(c);
#elif ARCH_X86 && HAVE_X86ASM
    ff_jpeg2000dsp_init_x86(c);
#endif
}
