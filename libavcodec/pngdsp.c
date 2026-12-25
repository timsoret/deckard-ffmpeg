/*
 * PNG image format
 * Copyright (c) 2008 Loren Merrit <lorenm@u.washington.edu>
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

#include <stdlib.h>

#include "config.h"
#include "libavutil/attributes.h"
#include "libavutil/intreadwrite.h"
#include "libavutil/macros.h"
#include "pngdsp.h"

#if HAVE_FAST_64BIT
#define BITS 64
typedef uint64_t uint_native;
#else
#define BITS 32
typedef uint32_t uint_native;
#endif
#define RN  AV_JOIN(AV_RN, BITS)
#define RNA AV_JOIN(AV_JOIN(AV_RN, BITS),  A)
#define WN  AV_JOIN(AV_WN, BITS)

// 0x7f7f7f7f or 0x7f7f7f7f7f7f7f7f or whatever, depending on the cpu's native arithmetic size
#define pb_7f (~(uint_native)0 / 255 * 0x7f)
#define pb_80 (~(uint_native)0 / 255 * 0x80)

static void add_bytes_l2_c(uint8_t *dst, const uint8_t *src1,
                           const uint8_t *src2, int w)
{
    long i;
    for (i = 0; i <= w - (int) sizeof(uint_native); i += sizeof(uint_native)) {
        uint_native a = RNA(src1 + i);
        uint_native b = RN (src2 + i);
        WN(dst + i, ((a & pb_7f) + (b & pb_7f)) ^ ((a ^ b) & pb_80));
    }
    for (; i < w; i++)
        dst[i] = src1[i] + src2[i];
}

void ff_png_add_paeth_prediction(uint8_t *dst, const uint8_t *src,
                                 const uint8_t *top, int w, int bpp)
{
    for (int i = 0; i < w; ++i) {
        int a, b, c, p, pa, pb, pc;

        a = dst[i - bpp];
        b = top[i];
        c = top[i - bpp];

        p  = b - c;
        pc = a - c;

        pa = abs(p);
        pb = abs(pc);
        pc = abs(p + pc);

        if (pa <= pb && pa <= pc)
            p = a;
        else if (pb <= pc)
            p = b;
        else
            p = c;
        dst[i] = p + src[i];
    }
}

void ff_png_add_sub_prediction(uint8_t *dst, const uint8_t *src,
                               int w, int bpp)
{
    int i, r, g, b;
    int first = FFMIN(bpp, w);

    for (i = 0; i < first; i++)
        dst[i] = src[i];

    if (bpp == 4 && w >= 4) {
        uint32_t p = AV_RN32(dst);
        for (; i <= w - 4; i += 4) {
            uint32_t s = AV_RN32(src + i);
            p = ((s & 0x7f7f7f7fU) + (p & 0x7f7f7f7fU)) ^ ((s ^ p) & 0x80808080U);
            AV_WN32(dst + i, p);
        }
    } else if (bpp == 1 && w >= 1) {
        r = dst[0];
        for (; i < w; i++)
            dst[i] = r = (uint8_t)(r + src[i]);
    } else if (bpp == 2 && w >= 2) {
        r = dst[0];
        g = dst[1];
        for (; i <= w - 2; i += 2) {
            dst[i + 0] = r = (uint8_t)(r + src[i + 0]);
            dst[i + 1] = g = (uint8_t)(g + src[i + 1]);
        }
    } else if (bpp == 3 && w >= 3) {
        r = dst[0];
        g = dst[1];
        b = dst[2];
        for (; i <= w - 3; i += 3) {
            dst[i + 0] = r = (uint8_t)(r + src[i + 0]);
            dst[i + 1] = g = (uint8_t)(g + src[i + 1]);
            dst[i + 2] = b = (uint8_t)(b + src[i + 2]);
        }
    }
    for (; i < w; i++)
        dst[i] = (uint8_t)(dst[i - bpp] + src[i]);
}

void ff_png_add_avg_prediction(uint8_t *dst, const uint8_t *src,
                               const uint8_t *top, int w, int bpp)
{
    int i, r, g, b, a;
    int first = FFMIN(bpp, w);

    for (i = 0; i < first; i++)
        dst[i] = (uint8_t)((top[i] >> 1) + src[i]);

    if (bpp == 1 && w >= 1) {
        r = dst[0];
        for (; i < w; i++)
            dst[i] = r = (((r + top[i]) >> 1) + src[i]) & 0xff;
    } else if (bpp == 2 && w >= 2) {
        r = dst[0];
        g = dst[1];
        for (; i <= w - 2; i += 2) {
            dst[i + 0] = r = (((r + top[i + 0]) >> 1) + src[i + 0]) & 0xff;
            dst[i + 1] = g = (((g + top[i + 1]) >> 1) + src[i + 1]) & 0xff;
        }
    } else if (bpp == 3 && w >= 3) {
        r = dst[0];
        g = dst[1];
        b = dst[2];
        for (; i <= w - 3; i += 3) {
            dst[i + 0] = r = (((r + top[i + 0]) >> 1) + src[i + 0]) & 0xff;
            dst[i + 1] = g = (((g + top[i + 1]) >> 1) + src[i + 1]) & 0xff;
            dst[i + 2] = b = (((b + top[i + 2]) >> 1) + src[i + 2]) & 0xff;
        }
    } else if (bpp == 4 && w >= 4) {
        r = dst[0];
        g = dst[1];
        b = dst[2];
        a = dst[3];
        for (; i <= w - 4; i += 4) {
            dst[i + 0] = r = (((r + top[i + 0]) >> 1) + src[i + 0]) & 0xff;
            dst[i + 1] = g = (((g + top[i + 1]) >> 1) + src[i + 1]) & 0xff;
            dst[i + 2] = b = (((b + top[i + 2]) >> 1) + src[i + 2]) & 0xff;
            dst[i + 3] = a = (((a + top[i + 3]) >> 1) + src[i + 3]) & 0xff;
        }
    }
    for (; i < w; i++)
        dst[i] = (((dst[i - bpp] + top[i]) >> 1) + src[i]) & 0xff;
}

void ff_png_sub_avg_prediction(uint8_t *dst, const uint8_t *src,
                               const uint8_t *top, int w, int bpp)
{
    for (int i = 0; i < w; i++)
        dst[i] = src[i] - ((src[i - bpp] + top[i]) >> 1);
}

void ff_png_sub_paeth_prediction(uint8_t *dst, const uint8_t *src,
                                 const uint8_t *top, int w, int bpp)
{
    for (int i = 0; i < w; i++) {
        int a, b, c, p, pa, pb, pc;

        a = src[i - bpp];
        b = top[i];
        c = top[i - bpp];

        p  = b - c;
        pc = a - c;

        pa = abs(p);
        pb = abs(pc);
        pc = abs(p + pc);

        if (pa <= pb && pa <= pc)
            p = a;
        else if (pb <= pc)
            p = b;
        else
            p = c;
        dst[i] = src[i] - p;
    }
}

int ff_png_filter_cost(const uint8_t *buf, int len)
{
    int cost = 0;
    for (int i = 0; i < len; i++)
        cost += abs((int8_t)buf[i]);
    return cost;
}

void ff_png_eval_mixed_costs(const uint8_t *src, const uint8_t *top,
                             int w, int bpp, int costs[5])
{
    int c0 = 0, c1 = 1, c2 = 2, c3 = 3, c4 = 4;
    int first = FFMIN(w, bpp);

    for (int i = 0; i < first; i++) {
        int s = src[i];
        int t = top[i];
        int as  = abs((int8_t)s);
        int ast = abs((int8_t)(s - t));
        c0 += as;
        c1 += as;
        c2 += ast;
        c3 += abs((int8_t)(s - (t >> 1)));
        c4 += ast;
    }

    for (int i = first; i < w; i++) {
        int s = src[i];
        int a = src[i - bpp];
        int b = top[i];
        int c = top[i - bpp];
        int p  = b - c;
        int pc = a - c;
        int pa = abs(p);
        int pb = abs(pc);
        pc = abs(p + pc);
        if (pa <= pb && pa <= pc)
            p = a;
        else if (pb <= pc)
            p = b;
        else
            p = c;
        c0 += abs((int8_t)s);
        c1 += abs((int8_t)(s - a));
        c2 += abs((int8_t)(s - b));
        c3 += abs((int8_t)(s - ((a + b) >> 1)));
        c4 += abs((int8_t)(s - p));
    }

    costs[0] = c0;
    costs[1] = c1;
    costs[2] = c2;
    costs[3] = c3;
    costs[4] = c4;
}

av_cold void ff_pngdsp_init(PNGDSPContext *dsp)
{
    dsp->add_bytes_l2         = add_bytes_l2_c;
    dsp->add_paeth_prediction = ff_png_add_paeth_prediction;
    dsp->add_sub_prediction   = ff_png_add_sub_prediction;
    dsp->add_avg_prediction   = ff_png_add_avg_prediction;
    dsp->sub_avg_prediction   = ff_png_sub_avg_prediction;
    dsp->sub_paeth_prediction = ff_png_sub_paeth_prediction;
    dsp->filter_cost          = ff_png_filter_cost;
    dsp->eval_mixed_costs     = ff_png_eval_mixed_costs;

#if ARCH_AARCH64
    ff_pngdsp_init_aarch64(dsp);
#elif ARCH_X86 && HAVE_X86ASM
    ff_pngdsp_init_x86(dsp);
#endif
}
