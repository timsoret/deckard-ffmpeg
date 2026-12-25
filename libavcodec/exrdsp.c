/*
 * This file is part of FFmpeg.
 *
 * Copyright (c) 2006 Industrial Light & Magic, a division of Lucas Digital Ltd. LLC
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

#include <math.h>
#include <stdint.h>
#include <string.h>

#include "libavutil/attributes.h"
#include "libavutil/intfloat.h"
#include "libavutil/intreadwrite.h"
#include "libavutil/macros.h"
#include "libavutil/mathematics.h"
#include "exrdsp.h"
#include "config.h"

static void reorder_pixels_scalar(uint8_t *dst, const uint8_t *src, ptrdiff_t size)
{
    const uint8_t *t1 = src;
    int half_size     = size / 2;
    const uint8_t *t2 = src + half_size;
    uint8_t *s        = dst;
    int i;

    for (i = 0; i < half_size; i++) {
        *(s++) = *(t1++);
        *(s++) = *(t2++);
    }
}

static void predictor_scalar(uint8_t *src, ptrdiff_t size)
{
    /* Unrolled: `src[i + 1] += src[i] - 128;` */
    if ((size & 1) == 0) {
        src[1] += src[0] ^ 0x80;
        src++;
        size--;
    }

    for (ptrdiff_t i = 1; i < size; i += 2) {
        uint8_t a = src[i] + src[i - 1];

        src[i] = a;
        src[i + 1] += a;
        src[i] ^= 0x80;
    }
}

static void b44_unpack_block_c(uint8_t *dst, ptrdiff_t stride, const uint8_t b[14])
{
    uint16_t shift = (b[2] >> 2) & 15;
    uint16_t bias  = 0x20 << shift;
    uint16_t s[16];

    s[ 0] = (b[0] << 8) | b[1];

    s[ 4] = s[ 0] + ((((b[ 2] << 4) | (b[ 3] >> 4)) & 0x3f) << shift) - bias;
    s[ 8] = s[ 4] + ((((b[ 3] << 2) | (b[ 4] >> 6)) & 0x3f) << shift) - bias;
    s[12] = s[ 8] +   ((b[ 4]                       & 0x3f) << shift) - bias;

    s[ 1] = s[ 0] +   ((b[ 5] >> 2)                         << shift) - bias;
    s[ 5] = s[ 4] + ((((b[ 5] << 4) | (b[ 6] >> 4)) & 0x3f) << shift) - bias;
    s[ 9] = s[ 8] + ((((b[ 6] << 2) | (b[ 7] >> 6)) & 0x3f) << shift) - bias;
    s[13] = s[12] +   ((b[ 7]                       & 0x3f) << shift) - bias;

    s[ 2] = s[ 1] +   ((b[ 8] >> 2)                         << shift) - bias;
    s[ 6] = s[ 5] + ((((b[ 8] << 4) | (b[ 9] >> 4)) & 0x3f) << shift) - bias;
    s[10] = s[ 9] + ((((b[ 9] << 2) | (b[10] >> 6)) & 0x3f) << shift) - bias;
    s[14] = s[13] +   ((b[10]                       & 0x3f) << shift) - bias;

    s[ 3] = s[ 2] +   ((b[11] >> 2)                         << shift) - bias;
    s[ 7] = s[ 6] + ((((b[11] << 4) | (b[12] >> 4)) & 0x3f) << shift) - bias;
    s[11] = s[10] + ((((b[12] << 2) | (b[13] >> 6)) & 0x3f) << shift) - bias;
    s[15] = s[14] +   ((b[13]                       & 0x3f) << shift) - bias;

    for (int i = 0; i < 16; i++) {
        if (s[i] & 0x8000)
            s[i] &= 0x7fff;
        else
            s[i] = ~s[i];
    }

    for (int y = 0; y < 4; y++) {
        uint8_t *row = dst + y * stride;
        AV_WL16(row + 0, s[y * 4 + 0]);
        AV_WL16(row + 2, s[y * 4 + 1]);
        AV_WL16(row + 4, s[y * 4 + 2]);
        AV_WL16(row + 6, s[y * 4 + 3]);
    }
}

static inline void wdec14_c(uint16_t l, uint16_t h, uint16_t *a, uint16_t *b)
{
    int16_t ls = l;
    int16_t hs = h;
    int hi     = hs;
    int ai     = ls + (hi & 1) + (hi >> 1);
    int16_t as = ai;
    int16_t bs = ai - hi;

    *a = as;
    *b = bs;
}

static inline void wdec16_c(uint16_t l, uint16_t h, uint16_t *a, uint16_t *b)
{
    int m  = l;
    int d  = h;
    int bb = (m - (d >> 1)) & 0xffff;
    int aa = (d + bb - 0x8000) & 0xffff;
    *b = bb;
    *a = aa;
}

static void wav_decode_14_p1_c(uint16_t *r0, uint16_t *r1, int nx)
{
    int x = 0;
    for (; x <= nx - 2; x += 2) {
        uint16_t i00, i01, i10, i11;
        wdec14_c(r0[x],     r1[x],     &i00, &i10);
        wdec14_c(r0[x + 1], r1[x + 1], &i01, &i11);
        wdec14_c(i00, i01, &r0[x], &r0[x + 1]);
        wdec14_c(i10, i11, &r1[x], &r1[x + 1]);
    }
    if (nx & 1) {
        uint16_t i00;
        wdec14_c(r0[x], r1[x], &i00, &r1[x]);
        r0[x] = i00;
    }
}

static void wav_decode_16_p1_c(uint16_t *r0, uint16_t *r1, int nx)
{
    int x = 0;
    for (; x <= nx - 2; x += 2) {
        uint16_t i00, i01, i10, i11;
        wdec16_c(r0[x],     r1[x],     &i00, &i10);
        wdec16_c(r0[x + 1], r1[x + 1], &i01, &i11);
        wdec16_c(i00, i01, &r0[x], &r0[x + 1]);
        wdec16_c(i10, i11, &r1[x], &r1[x + 1]);
    }
    if (nx & 1) {
        uint16_t i00;
        wdec16_c(r0[x], r1[x], &i00, &r1[x]);
        r0[x] = i00;
    }
}

static void pxr24_half_c(uint8_t *dst, const uint8_t *hi, const uint8_t *lo,
                         ptrdiff_t width)
{
    uint32_t pixel = 0;
    for (ptrdiff_t j = 0; j < width; j++) {
        uint32_t diff = ((uint32_t)hi[j] << 8) | lo[j];
        pixel += diff;
        AV_WL16(dst + j * 2, pixel);
    }
}

static void dwa_idct_1d_c(float *blk, int step, const float coef[7])
{
#if defined(__clang__)
#pragma STDC FP_CONTRACT OFF
#endif
    const float a = coef[0];
    const float b = coef[1];
    const float c = coef[2];
    const float d = coef[3];
    const float e = coef[4];
    const float f = coef[5];
    const float g = coef[6];

    float alpha[4], beta[4], theta[4], gamma[4];

    alpha[0] = c * blk[2 * step];
    alpha[1] = f * blk[2 * step];
    alpha[2] = c * blk[6 * step];
    alpha[3] = f * blk[6 * step];

    beta[0] = b * blk[1 * step] + d * blk[3 * step] + e * blk[5 * step] + g * blk[7 * step];
    beta[1] = d * blk[1 * step] - g * blk[3 * step] - b * blk[5 * step] - e * blk[7 * step];
    beta[2] = e * blk[1 * step] - b * blk[3 * step] + g * blk[5 * step] + d * blk[7 * step];
    beta[3] = g * blk[1 * step] - e * blk[3 * step] + d * blk[5 * step] - b * blk[7 * step];

    theta[0] = a * (blk[0 * step] + blk[4 * step]);
    theta[3] = a * (blk[0 * step] - blk[4 * step]);

    theta[1] = alpha[0] + alpha[3];
    theta[2] = alpha[1] - alpha[2];

    gamma[0] = theta[0] + theta[1];
    gamma[1] = theta[3] + theta[2];
    gamma[2] = theta[3] - theta[2];
    gamma[3] = theta[0] - theta[1];

    blk[0 * step] = gamma[0] + beta[0];
    blk[1 * step] = gamma[1] + beta[1];
    blk[2 * step] = gamma[2] + beta[2];
    blk[3 * step] = gamma[3] + beta[3];

    blk[4 * step] = gamma[3] - beta[3];
    blk[5 * step] = gamma[2] - beta[2];
    blk[6 * step] = gamma[1] - beta[1];
    blk[7 * step] = gamma[0] - beta[0];
}

static void dwa_idct_8x8_c(float *block, const float coef[7])
{
    for (int i = 0; i < 8; i++)
        dwa_idct_1d_c(block + i, 8, coef);

    for (int i = 0; i < 8; i++) {
        dwa_idct_1d_c(block, 1, coef);
        block += 8;
    }
}

static void reorder_and_predict_c(uint8_t *dst, const uint8_t *src, ptrdiff_t size)
{
    if (size <= 0)
        return;

    const ptrdiff_t half  = (size + 1) >> 1;
    const ptrdiff_t n_odd = size >> 1;
    uint8_t *t1 = dst;
    uint8_t *t2 = dst + half;
    uint8_t prev_e = 0x80;
    uint8_t prev_o = src[(half - 1) * 2];

    for (ptrdiff_t i = 0; i < n_odd; i++) {
        uint8_t ce = src[2 * i];
        uint8_t co = src[2 * i + 1];
        t1[i]  = (uint8_t)(ce - prev_e) ^ 0x80;
        t2[i]  = (uint8_t)(co - prev_o) ^ 0x80;
        prev_e = ce;
        prev_o = co;
    }

    if (size & 1) {
        uint8_t ce = src[size - 1];
        t1[n_odd] = (uint8_t)(ce - prev_e) ^ 0x80;
    }
}

static void float_to_half_c(uint16_t *dst, const float *src, ptrdiff_t n)
{
#if HAVE_FAST_FLOAT16
    for (ptrdiff_t i = 0; i < n; i++) {
        union {
            _Float16 f;
            uint16_t u;
        } h;
        h.f = src[i];
        dst[i] = h.u;
    }
#else
    for (ptrdiff_t i = 0; i < n; i++) {
        uint32_t f    = av_float2int(src[i]);
        uint32_t sign = (f >> 16) & 0x8000u;
        uint32_t absf = f & 0x7FFFFFFFu;
        uint16_t res;

        if (absf >= 0x47800000u) {
            if (absf > 0x7F800000u)
                res = sign | 0x7E00u | ((absf & 0x007FFFFFu) >> 13);
            else
                res = sign | 0x7C00u;
        } else if (absf < 0x38800000u) {
            if (absf < 0x33000000u) {
                res = sign;
            } else {
                uint32_t shift = 126u - (absf >> 23);
                uint32_t sig   = 0x00800000u | (absf & 0x007FFFFFu);
                uint32_t round = (1u << (shift - 1)) - 1u + ((sig >> shift) & 1u);
                res = sign | ((sig + round) >> shift);
            }
        } else {
            uint32_t h     = absf - 0x38000000u;
            uint32_t round = 0x0FFFu + ((h >> 13) & 1u);
            res = sign | ((h + round) >> 13);
        }
        dst[i] = res;
    }
#endif
}

static int64_t rle_compress_c(uint8_t *out, int64_t out_size,
                              const uint8_t *in, int64_t in_size)
{
    int64_t i = 0, o = 0;

    while (i < in_size) {
        int64_t rem = in_size - i;
        int64_t max_run = FFMIN(rem, 128);
        int64_t run = 1;
        uint8_t v = in[i];

        while (run < max_run && in[i + run] == v)
            run++;

        if (run >= 3) {
            if (o + 2 > out_size)
                return -1;
            out[o++] = (uint8_t)(run - 1);
            out[o++] = v;
            i += run;
        } else {
            int64_t max_lit = FFMIN(rem, 127);
            int64_t lit = run;
            while (lit < max_lit) {
                if (i + lit + 2 < in_size &&
                    in[i + lit] == in[i + lit + 1] &&
                    in[i + lit] == in[i + lit + 2])
                    break;
                lit++;
            }
            if (o + 1 + lit > out_size)
                return -1;
            out[o++] = (uint8_t)(-lit);
            memcpy(out + o, in + i, lit);
            o += lit;
            i += lit;
        }
    }

    return o;
}

av_cold void ff_exrdsp_init(ExrDSPContext *c)
{
    c->reorder_pixels      = reorder_pixels_scalar;
    c->predictor           = predictor_scalar;
    c->b44_unpack_block    = b44_unpack_block_c;
    c->wav_decode_14_p1    = wav_decode_14_p1_c;
    c->wav_decode_16_p1    = wav_decode_16_p1_c;
    c->pxr24_half          = pxr24_half_c;
    c->dwa_idct_8x8        = dwa_idct_8x8_c;
    c->reorder_and_predict = reorder_and_predict_c;
    c->float_to_half       = float_to_half_c;
    c->rle_compress        = rle_compress_c;
    c->dwa_idct_coefs[0] = .5f * cosf(    M_PI / 4.f);
    c->dwa_idct_coefs[1] = .5f * cosf(    M_PI / 16.f);
    c->dwa_idct_coefs[2] = .5f * cosf(    M_PI / 8.f);
    c->dwa_idct_coefs[3] = .5f * cosf(3.f*M_PI / 16.f);
    c->dwa_idct_coefs[4] = .5f * cosf(5.f*M_PI / 16.f);
    c->dwa_idct_coefs[5] = .5f * cosf(3.f*M_PI / 8.f);
    c->dwa_idct_coefs[6] = .5f * cosf(7.f*M_PI / 16.f);

#if ARCH_AARCH64
    ff_exrdsp_init_aarch64(c);
#elif ARCH_RISCV
    ff_exrdsp_init_riscv(c);
#elif ARCH_X86 && HAVE_X86ASM
    ff_exrdsp_init_x86(c);
#endif
}
