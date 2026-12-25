/*
 * software YUV to RGB converter
 *
 * Copyright (C) 2001-2007 Michael Niedermayer
 * Copyright (C) 2009-2010 Konstantin Shishkov
 *
 * MMX/MMXEXT template stuff (needed for fast movntq support),
 * 1,4,8bpp support and context / deglobalize stuff
 * by Michael Niedermayer (michaelni@gmx.at)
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

#include <stdio.h>
#include <stdlib.h>
#include <inttypes.h>

#include "config.h"
#include "libswscale/rgb2rgb.h"
#include "libswscale/swscale.h"
#include "libswscale/swscale_internal.h"
#include "libavutil/attributes.h"
#include "libavutil/x86/asm.h"
#include "libavutil/x86/cpu.h"
#include "libavutil/cpu.h"

#if HAVE_X86ASM

#define YUV2RGB_LOOP(depth)                                          \
    h_size = c->opts.dst_w;                                          \
                                                                     \
    vshift = c->opts.src_format != AV_PIX_FMT_YUV422P;               \
                                                                     \
    for (y = 0; y < srcSliceH; y++) {                                \
        uint8_t *image    = dst[0] + (y + srcSliceY) * dstStride[0]; \
        const uint8_t *py = src[0] +               y * srcStride[0]; \
        const uint8_t *pu = src[1] +   (y >> vshift) * srcStride[1]; \
        const uint8_t *pv = src[2] +   (y >> vshift) * srcStride[2]; \
        x86_reg index = -h_size / 2;                                 \

#define YUV2RGB_ODD_PIXEL(depth, convert, ...)                       \
    if (h_size & 1) {                                                \
        uint8_t block[16 * depth];                                   \
        convert(-8, block, pu - index + 1, pv - index + 1,           \
                &(c->redDither), __VA_ARGS__);                       \
        memcpy(image + (h_size - 1) * depth, block + 14 * depth,     \
               depth);                                               \
    }

extern void ff_yuv_420_rgb24_ssse3(x86_reg index, uint8_t *image, const uint8_t *pu_index,
                                   const uint8_t *pv_index, const uint64_t *pointer_c_dither,
                                   const uint8_t *py_2index);
extern void ff_yuv_420_bgr24_ssse3(x86_reg index, uint8_t *image, const uint8_t *pu_index,
                                   const uint8_t *pv_index, const uint64_t *pointer_c_dither,
                                   const uint8_t *py_2index);

extern void ff_yuv_420_rgb15_ssse3(x86_reg index, uint8_t *image, const uint8_t *pu_index,
                                   const uint8_t *pv_index, const uint64_t *pointer_c_dither,
                                   const uint8_t *py_2index);
extern void ff_yuv_420_rgb16_ssse3(x86_reg index, uint8_t *image, const uint8_t *pu_index,
                                   const uint8_t *pv_index, const uint64_t *pointer_c_dither,
                                   const uint8_t *py_2index);
extern void ff_yuv_420_rgb32_ssse3(x86_reg index, uint8_t *image, const uint8_t *pu_index,
                                   const uint8_t *pv_index, const uint64_t *pointer_c_dither,
                                   const uint8_t *py_2index);
extern void ff_yuv_420_bgr32_ssse3(x86_reg index, uint8_t *image, const uint8_t *pu_index,
                                   const uint8_t *pv_index, const uint64_t *pointer_c_dither,
                                   const uint8_t *py_2index);
extern void ff_yuva_420_rgb32_ssse3(x86_reg index, uint8_t *image, const uint8_t *pu_index,
                                    const uint8_t *pv_index, const uint64_t *pointer_c_dither,
                                    const uint8_t *py_2index, const uint8_t *pa_2index);
extern void ff_yuva_420_bgr32_ssse3(x86_reg index, uint8_t *image, const uint8_t *pu_index,
                                    const uint8_t *pv_index, const uint64_t *pointer_c_dither,
                                    const uint8_t *py_2index, const uint8_t *pa_2index);
#if ARCH_X86_64
extern void ff_yuv_420_gbrp24_ssse3(x86_reg index, uint8_t *image, uint8_t *dst_b, uint8_t *dst_r,
                                    const uint8_t *pu_index, const uint8_t *pv_index,
                                    const uint64_t *pointer_c_dither,
                                    const uint8_t *py_2index);
#endif

static inline int yuv420_rgb15_ssse3(SwsInternal *c, const uint8_t *const src[],
                                     const int srcStride[],
                                     int srcSliceY, int srcSliceH,
                                     uint8_t *const dst[], const int dstStride[])
{
    int y, h_size, vshift;

    YUV2RGB_LOOP(2)

        c->blueDither  = ff_dither8[y       & 1];
        c->greenDither = ff_dither8[y       & 1];
        c->redDither   = ff_dither8[(y + 1) & 1];

        ff_yuv_420_rgb15_ssse3(index, image, pu - index, pv - index, &(c->redDither), py - 2 * index);
        YUV2RGB_ODD_PIXEL(2, ff_yuv_420_rgb15_ssse3, py - 2 * index + 2)
    }
    return srcSliceH;
}

static inline int yuv420_rgb16_ssse3(SwsInternal *c, const uint8_t *const src[],
                                     const int srcStride[],
                                     int srcSliceY, int srcSliceH,
                                     uint8_t *const dst[], const int dstStride[])
{
    int y, h_size, vshift;

    YUV2RGB_LOOP(2)

        c->blueDither  = ff_dither8[y       & 1];
        c->greenDither = ff_dither4[y       & 1];
        c->redDither   = ff_dither8[(y + 1) & 1];

        ff_yuv_420_rgb16_ssse3(index, image, pu - index, pv - index, &(c->redDither), py - 2 * index);
        YUV2RGB_ODD_PIXEL(2, ff_yuv_420_rgb16_ssse3, py - 2 * index + 2)
    }
    return srcSliceH;
}

static inline int yuv420_rgb32_ssse3(SwsInternal *c, const uint8_t *const src[],
                                     const int srcStride[],
                                     int srcSliceY, int srcSliceH,
                                     uint8_t *const dst[], const int dstStride[])
{
    int y, h_size, vshift;

    YUV2RGB_LOOP(4)

        ff_yuv_420_rgb32_ssse3(index, image, pu - index, pv - index, &(c->redDither), py - 2 * index);
        YUV2RGB_ODD_PIXEL(4, ff_yuv_420_rgb32_ssse3, py - 2 * index + 2)
    }
    return srcSliceH;
}

static inline int yuv420_bgr32_ssse3(SwsInternal *c, const uint8_t *const src[],
                                     const int srcStride[],
                                     int srcSliceY, int srcSliceH,
                                     uint8_t *const dst[], const int dstStride[])
{
    int y, h_size, vshift;

    YUV2RGB_LOOP(4)

        ff_yuv_420_bgr32_ssse3(index, image, pu - index, pv - index, &(c->redDither), py - 2 * index);
        YUV2RGB_ODD_PIXEL(4, ff_yuv_420_bgr32_ssse3, py - 2 * index + 2)
    }
    return srcSliceH;
}

static inline int yuva420_rgb32_ssse3(SwsInternal *c, const uint8_t *const src[],
                                      const int srcStride[],
                                      int srcSliceY, int srcSliceH,
                                      uint8_t *const dst[], const int dstStride[])
{
    int y, h_size, vshift;
    YUV2RGB_LOOP(4)

        const uint8_t *pa = src[3] + y * srcStride[3];
        ff_yuva_420_rgb32_ssse3(index, image, pu - index, pv - index, &(c->redDither), py - 2 * index, pa - 2 * index);
        YUV2RGB_ODD_PIXEL(4, ff_yuva_420_rgb32_ssse3, py - 2 * index + 2, pa - 2 * index + 2)
    }
    return srcSliceH;
}

static inline int yuva420_bgr32_ssse3(SwsInternal *c, const uint8_t *const src[],
                                      const int srcStride[],
                                      int srcSliceY, int srcSliceH,
                                      uint8_t *const dst[], const int dstStride[])
{
    int y, h_size, vshift;

    YUV2RGB_LOOP(4)

        const uint8_t *pa = src[3] + y * srcStride[3];
        ff_yuva_420_bgr32_ssse3(index, image, pu - index, pv - index, &(c->redDither), py - 2 * index, pa - 2 * index);
        YUV2RGB_ODD_PIXEL(4, ff_yuva_420_bgr32_ssse3, py - 2 * index + 2, pa - 2 * index + 2)
    }
    return srcSliceH;
}

static inline int yuv420_rgb24_ssse3(SwsInternal *c, const uint8_t *const src[],
                                     const int srcStride[],
                                     int srcSliceY, int srcSliceH,
                                     uint8_t *const dst[], const int dstStride[])
{
    int y, h_size, vshift;

    YUV2RGB_LOOP(3)

        ff_yuv_420_rgb24_ssse3(index, image, pu - index, pv - index, &(c->redDither), py - 2 * index);
        YUV2RGB_ODD_PIXEL(3, ff_yuv_420_rgb24_ssse3, py - 2 * index + 2)
    }
    return srcSliceH;
}

static inline int yuv420_bgr24_ssse3(SwsInternal *c, const uint8_t *const src[],
                                     const int srcStride[],
                                     int srcSliceY, int srcSliceH,
                                     uint8_t *const dst[], const int dstStride[])
{
    int y, h_size, vshift;

    YUV2RGB_LOOP(3)

        ff_yuv_420_bgr24_ssse3(index, image, pu - index, pv - index, &(c->redDither), py - 2 * index);
        YUV2RGB_ODD_PIXEL(3, ff_yuv_420_bgr24_ssse3, py - 2 * index + 2)
    }
    return srcSliceH;
}

#if ARCH_X86_64
static inline int yuv420_gbrp_ssse3(SwsInternal *c, const uint8_t *const src[],
                                    const int srcStride[],
                                    int srcSliceY, int srcSliceH,
                                    uint8_t *const dst[], const int dstStride[])
{
    int y, h_size, vshift;

    h_size = c->opts.dst_w;

    vshift = c->opts.src_format != AV_PIX_FMT_YUV422P;

    for (y = 0; y < srcSliceH; y++) {
        uint8_t *dst_g    = dst[0] + (y + srcSliceY) * dstStride[0];
        uint8_t *dst_b    = dst[1] + (y + srcSliceY) * dstStride[1];
        uint8_t *dst_r    = dst[2] + (y + srcSliceY) * dstStride[2];
        const uint8_t *py = src[0] +               y * srcStride[0];
        const uint8_t *pu = src[1] +   (y >> vshift) * srcStride[1];
        const uint8_t *pv = src[2] +   (y >> vshift) * srcStride[2];
        x86_reg index = -h_size / 2;

        ff_yuv_420_gbrp24_ssse3(index, dst_g, dst_b, dst_r, pu - index, pv - index, &(c->redDither), py - 2 * index);
        if (h_size & 1) {
            uint8_t block[3][16];
            ff_yuv_420_gbrp24_ssse3(-8, block[0], block[1], block[2], pu - index + 1, pv - index + 1,
                                    &(c->redDither), py - 2 * index + 2);
            dst_g[h_size - 1] = block[0][14];
            dst_b[h_size - 1] = block[1][14];
            dst_r[h_size - 1] = block[2][14];
        }
    }
    return srcSliceH;
}

#define YUV2RGB_ODD_PIXEL_W(depth, blk, convert, ...)                \
    if (h_size & 1) {                                                \
        uint8_t block[(blk) * (depth)];                              \
        convert(-(blk) / 2, block, pu - index + 1, pv - index + 1,   \
                &(c->redDither), __VA_ARGS__);                       \
        memcpy(image + (h_size - 1) * (depth),                       \
               block + ((blk) - 2) * (depth), (depth));              \
    }

#define DEFINE_YUV2RGB_WIDE_FUNCS(opt, blk)                                             \
extern void ff_yuv_420_rgb24_##opt(x86_reg index, uint8_t *image,                       \
                                   const uint8_t *pu_index, const uint8_t *pv_index,    \
                                   const uint64_t *pointer_c_dither,                    \
                                   const uint8_t *py_2index);                           \
extern void ff_yuv_420_bgr24_##opt(x86_reg index, uint8_t *image,                       \
                                   const uint8_t *pu_index, const uint8_t *pv_index,    \
                                   const uint64_t *pointer_c_dither,                    \
                                   const uint8_t *py_2index);                           \
extern void ff_yuv_420_rgb15_##opt(x86_reg index, uint8_t *image,                       \
                                   const uint8_t *pu_index, const uint8_t *pv_index,    \
                                   const uint64_t *pointer_c_dither,                    \
                                   const uint8_t *py_2index);                           \
extern void ff_yuv_420_rgb16_##opt(x86_reg index, uint8_t *image,                       \
                                   const uint8_t *pu_index, const uint8_t *pv_index,    \
                                   const uint64_t *pointer_c_dither,                    \
                                   const uint8_t *py_2index);                           \
extern void ff_yuv_420_bgr15_##opt(x86_reg index, uint8_t *image,                       \
                                   const uint8_t *pu_index, const uint8_t *pv_index,    \
                                   const uint64_t *pointer_c_dither,                    \
                                   const uint8_t *py_2index);                           \
extern void ff_yuv_420_bgr16_##opt(x86_reg index, uint8_t *image,                       \
                                   const uint8_t *pu_index, const uint8_t *pv_index,    \
                                   const uint64_t *pointer_c_dither,                    \
                                   const uint8_t *py_2index);                           \
extern void ff_yuv_420_rgb32_##opt(x86_reg index, uint8_t *image,                       \
                                   const uint8_t *pu_index, const uint8_t *pv_index,    \
                                   const uint64_t *pointer_c_dither,                    \
                                   const uint8_t *py_2index);                           \
extern void ff_yuv_420_bgr32_##opt(x86_reg index, uint8_t *image,                       \
                                   const uint8_t *pu_index, const uint8_t *pv_index,    \
                                   const uint64_t *pointer_c_dither,                    \
                                   const uint8_t *py_2index);                           \
extern void ff_yuv_420_abgr32_##opt(x86_reg index, uint8_t *image,                      \
                                    const uint8_t *pu_index, const uint8_t *pv_index,   \
                                    const uint64_t *pointer_c_dither,                   \
                                    const uint8_t *py_2index);                          \
extern void ff_yuv_420_argb32_##opt(x86_reg index, uint8_t *image,                      \
                                    const uint8_t *pu_index, const uint8_t *pv_index,   \
                                    const uint64_t *pointer_c_dither,                   \
                                    const uint8_t *py_2index);                          \
extern void ff_yuva_420_rgb32_##opt(x86_reg index, uint8_t *image,                      \
                                    const uint8_t *pu_index, const uint8_t *pv_index,   \
                                    const uint64_t *pointer_c_dither,                   \
                                    const uint8_t *py_2index, const uint8_t *pa_2index);\
extern void ff_yuva_420_bgr32_##opt(x86_reg index, uint8_t *image,                      \
                                    const uint8_t *pu_index, const uint8_t *pv_index,   \
                                    const uint64_t *pointer_c_dither,                   \
                                    const uint8_t *py_2index, const uint8_t *pa_2index);\
extern void ff_yuva_420_abgr32_##opt(x86_reg index, uint8_t *image,                     \
                                     const uint8_t *pu_index, const uint8_t *pv_index,  \
                                     const uint64_t *pointer_c_dither,                  \
                                     const uint8_t *py_2index, const uint8_t *pa_2index);\
extern void ff_yuva_420_argb32_##opt(x86_reg index, uint8_t *image,                     \
                                     const uint8_t *pu_index, const uint8_t *pv_index,  \
                                     const uint64_t *pointer_c_dither,                  \
                                     const uint8_t *py_2index, const uint8_t *pa_2index);\
extern void ff_yuv_420_gbrp24_##opt(x86_reg index, uint8_t *image,                      \
                                    uint8_t *dst_b, uint8_t *dst_r,                     \
                                    const uint8_t *pu_index, const uint8_t *pv_index,   \
                                    const uint64_t *pointer_c_dither,                   \
                                    const uint8_t *py_2index);                          \
                                                                                        \
static int yuv420_rgb15_##opt(SwsInternal *c, const uint8_t *const src[],               \
                              const int srcStride[], int srcSliceY, int srcSliceH,      \
                              uint8_t *const dst[], const int dstStride[])              \
{                                                                                       \
    int y, h_size, vshift;                                                              \
    YUV2RGB_LOOP(2)                                                                     \
        c->blueDither  = ff_dither8[y       & 1];                                       \
        c->greenDither = ff_dither8[y       & 1];                                       \
        c->redDither   = ff_dither8[(y + 1) & 1];                                       \
        ff_yuv_420_rgb15_##opt(index, image, pu - index, pv - index,                    \
                               &(c->redDither), py - 2 * index);                        \
        YUV2RGB_ODD_PIXEL_W(2, blk, ff_yuv_420_rgb15_##opt, py - 2 * index + 2)         \
    }                                                                                   \
    return srcSliceH;                                                                   \
}                                                                                       \
                                                                                        \
static int yuv420_rgb16_##opt(SwsInternal *c, const uint8_t *const src[],               \
                              const int srcStride[], int srcSliceY, int srcSliceH,      \
                              uint8_t *const dst[], const int dstStride[])              \
{                                                                                       \
    int y, h_size, vshift;                                                              \
    YUV2RGB_LOOP(2)                                                                     \
        c->blueDither  = ff_dither8[y       & 1];                                       \
        c->greenDither = ff_dither4[y       & 1];                                       \
        c->redDither   = ff_dither8[(y + 1) & 1];                                       \
        ff_yuv_420_rgb16_##opt(index, image, pu - index, pv - index,                    \
                               &(c->redDither), py - 2 * index);                        \
        YUV2RGB_ODD_PIXEL_W(2, blk, ff_yuv_420_rgb16_##opt, py - 2 * index + 2)         \
    }                                                                                   \
    return srcSliceH;                                                                   \
}                                                                                       \
                                                                                        \
static int yuv420_bgr15_##opt(SwsInternal *c, const uint8_t *const src[],               \
                              const int srcStride[], int srcSliceY, int srcSliceH,      \
                              uint8_t *const dst[], const int dstStride[])              \
{                                                                                       \
    int y, h_size, vshift;                                                              \
    YUV2RGB_LOOP(2)                                                                     \
        c->blueDither  = ff_dither8[y       & 1];                                       \
        c->greenDither = ff_dither8[y       & 1];                                       \
        c->redDither   = ff_dither8[(y + 1) & 1];                                       \
        ff_yuv_420_bgr15_##opt(index, image, pu - index, pv - index,                    \
                               &(c->redDither), py - 2 * index);                        \
        YUV2RGB_ODD_PIXEL_W(2, blk, ff_yuv_420_bgr15_##opt, py - 2 * index + 2)         \
    }                                                                                   \
    return srcSliceH;                                                                   \
}                                                                                       \
                                                                                        \
static int yuv420_bgr16_##opt(SwsInternal *c, const uint8_t *const src[],               \
                              const int srcStride[], int srcSliceY, int srcSliceH,      \
                              uint8_t *const dst[], const int dstStride[])              \
{                                                                                       \
    int y, h_size, vshift;                                                              \
    YUV2RGB_LOOP(2)                                                                     \
        c->blueDither  = ff_dither8[y       & 1];                                       \
        c->greenDither = ff_dither4[y       & 1];                                       \
        c->redDither   = ff_dither8[(y + 1) & 1];                                       \
        ff_yuv_420_bgr16_##opt(index, image, pu - index, pv - index,                    \
                               &(c->redDither), py - 2 * index);                        \
        YUV2RGB_ODD_PIXEL_W(2, blk, ff_yuv_420_bgr16_##opt, py - 2 * index + 2)         \
    }                                                                                   \
    return srcSliceH;                                                                   \
}                                                                                       \
                                                                                        \
static int yuv420_rgb32_##opt(SwsInternal *c, const uint8_t *const src[],               \
                              const int srcStride[], int srcSliceY, int srcSliceH,      \
                              uint8_t *const dst[], const int dstStride[])              \
{                                                                                       \
    int y, h_size, vshift;                                                              \
    YUV2RGB_LOOP(4)                                                                     \
        ff_yuv_420_rgb32_##opt(index, image, pu - index, pv - index,                    \
                               &(c->redDither), py - 2 * index);                        \
        YUV2RGB_ODD_PIXEL_W(4, blk, ff_yuv_420_rgb32_##opt, py - 2 * index + 2)         \
    }                                                                                   \
    return srcSliceH;                                                                   \
}                                                                                       \
                                                                                        \
static int yuv420_bgr32_##opt(SwsInternal *c, const uint8_t *const src[],               \
                              const int srcStride[], int srcSliceY, int srcSliceH,      \
                              uint8_t *const dst[], const int dstStride[])              \
{                                                                                       \
    int y, h_size, vshift;                                                              \
    YUV2RGB_LOOP(4)                                                                     \
        ff_yuv_420_bgr32_##opt(index, image, pu - index, pv - index,                    \
                               &(c->redDither), py - 2 * index);                        \
        YUV2RGB_ODD_PIXEL_W(4, blk, ff_yuv_420_bgr32_##opt, py - 2 * index + 2)         \
    }                                                                                   \
    return srcSliceH;                                                                   \
}                                                                                       \
                                                                                        \
static int yuv420_abgr32_##opt(SwsInternal *c, const uint8_t *const src[],              \
                               const int srcStride[], int srcSliceY, int srcSliceH,     \
                               uint8_t *const dst[], const int dstStride[])             \
{                                                                                       \
    int y, h_size, vshift;                                                              \
    YUV2RGB_LOOP(4)                                                                     \
        ff_yuv_420_abgr32_##opt(index, image, pu - index, pv - index,                   \
                                &(c->redDither), py - 2 * index);                       \
        YUV2RGB_ODD_PIXEL_W(4, blk, ff_yuv_420_abgr32_##opt, py - 2 * index + 2)        \
    }                                                                                   \
    return srcSliceH;                                                                   \
}                                                                                       \
                                                                                        \
static int yuv420_argb32_##opt(SwsInternal *c, const uint8_t *const src[],              \
                               const int srcStride[], int srcSliceY, int srcSliceH,     \
                               uint8_t *const dst[], const int dstStride[])             \
{                                                                                       \
    int y, h_size, vshift;                                                              \
    YUV2RGB_LOOP(4)                                                                     \
        ff_yuv_420_argb32_##opt(index, image, pu - index, pv - index,                   \
                                &(c->redDither), py - 2 * index);                       \
        YUV2RGB_ODD_PIXEL_W(4, blk, ff_yuv_420_argb32_##opt, py - 2 * index + 2)        \
    }                                                                                   \
    return srcSliceH;                                                                   \
}                                                                                       \
                                                                                        \
static int yuva420_rgb32_##opt(SwsInternal *c, const uint8_t *const src[],              \
                               const int srcStride[], int srcSliceY, int srcSliceH,     \
                               uint8_t *const dst[], const int dstStride[])             \
{                                                                                       \
    int y, h_size, vshift;                                                              \
    YUV2RGB_LOOP(4)                                                                     \
        const uint8_t *pa = src[3] + y * srcStride[3];                                  \
        ff_yuva_420_rgb32_##opt(index, image, pu - index, pv - index,                   \
                                &(c->redDither), py - 2 * index, pa - 2 * index);       \
        YUV2RGB_ODD_PIXEL_W(4, blk, ff_yuva_420_rgb32_##opt,                            \
                            py - 2 * index + 2, pa - 2 * index + 2)                     \
    }                                                                                   \
    return srcSliceH;                                                                   \
}                                                                                       \
                                                                                        \
static int yuva420_bgr32_##opt(SwsInternal *c, const uint8_t *const src[],              \
                               const int srcStride[], int srcSliceY, int srcSliceH,     \
                               uint8_t *const dst[], const int dstStride[])             \
{                                                                                       \
    int y, h_size, vshift;                                                              \
    YUV2RGB_LOOP(4)                                                                     \
        const uint8_t *pa = src[3] + y * srcStride[3];                                  \
        ff_yuva_420_bgr32_##opt(index, image, pu - index, pv - index,                   \
                                &(c->redDither), py - 2 * index, pa - 2 * index);       \
        YUV2RGB_ODD_PIXEL_W(4, blk, ff_yuva_420_bgr32_##opt,                            \
                            py - 2 * index + 2, pa - 2 * index + 2)                     \
    }                                                                                   \
    return srcSliceH;                                                                   \
}                                                                                       \
                                                                                        \
static int yuva420_abgr32_##opt(SwsInternal *c, const uint8_t *const src[],             \
                                const int srcStride[], int srcSliceY, int srcSliceH,    \
                                uint8_t *const dst[], const int dstStride[])            \
{                                                                                       \
    int y, h_size, vshift;                                                              \
    YUV2RGB_LOOP(4)                                                                     \
        const uint8_t *pa = src[3] + y * srcStride[3];                                  \
        ff_yuva_420_abgr32_##opt(index, image, pu - index, pv - index,                  \
                                 &(c->redDither), py - 2 * index, pa - 2 * index);      \
        YUV2RGB_ODD_PIXEL_W(4, blk, ff_yuva_420_abgr32_##opt,                           \
                            py - 2 * index + 2, pa - 2 * index + 2)                     \
    }                                                                                   \
    return srcSliceH;                                                                   \
}                                                                                       \
                                                                                        \
static int yuva420_argb32_##opt(SwsInternal *c, const uint8_t *const src[],             \
                                const int srcStride[], int srcSliceY, int srcSliceH,    \
                                uint8_t *const dst[], const int dstStride[])            \
{                                                                                       \
    int y, h_size, vshift;                                                              \
    YUV2RGB_LOOP(4)                                                                     \
        const uint8_t *pa = src[3] + y * srcStride[3];                                  \
        ff_yuva_420_argb32_##opt(index, image, pu - index, pv - index,                  \
                                 &(c->redDither), py - 2 * index, pa - 2 * index);      \
        YUV2RGB_ODD_PIXEL_W(4, blk, ff_yuva_420_argb32_##opt,                           \
                            py - 2 * index + 2, pa - 2 * index + 2)                     \
    }                                                                                   \
    return srcSliceH;                                                                   \
}                                                                                       \
                                                                                        \
static int yuv420_rgb24_##opt(SwsInternal *c, const uint8_t *const src[],               \
                              const int srcStride[], int srcSliceY, int srcSliceH,      \
                              uint8_t *const dst[], const int dstStride[])              \
{                                                                                       \
    int y, h_size, vshift;                                                              \
    YUV2RGB_LOOP(3)                                                                     \
        ff_yuv_420_rgb24_##opt(index, image, pu - index, pv - index,                    \
                               &(c->redDither), py - 2 * index);                        \
        YUV2RGB_ODD_PIXEL_W(3, blk, ff_yuv_420_rgb24_##opt, py - 2 * index + 2)         \
    }                                                                                   \
    return srcSliceH;                                                                   \
}                                                                                       \
                                                                                        \
static int yuv420_bgr24_##opt(SwsInternal *c, const uint8_t *const src[],               \
                              const int srcStride[], int srcSliceY, int srcSliceH,      \
                              uint8_t *const dst[], const int dstStride[])              \
{                                                                                       \
    int y, h_size, vshift;                                                              \
    YUV2RGB_LOOP(3)                                                                     \
        ff_yuv_420_bgr24_##opt(index, image, pu - index, pv - index,                    \
                               &(c->redDither), py - 2 * index);                        \
        YUV2RGB_ODD_PIXEL_W(3, blk, ff_yuv_420_bgr24_##opt, py - 2 * index + 2)         \
    }                                                                                   \
    return srcSliceH;                                                                   \
}                                                                                       \
                                                                                        \
static int yuv420_gbrp_##opt(SwsInternal *c, const uint8_t *const src[],                \
                             const int srcStride[], int srcSliceY, int srcSliceH,       \
                             uint8_t *const dst[], const int dstStride[])               \
{                                                                                       \
    int y, h_size, vshift;                                                              \
    h_size = c->opts.dst_w;                                                             \
    vshift = c->opts.src_format != AV_PIX_FMT_YUV422P;                                  \
    for (y = 0; y < srcSliceH; y++) {                                                   \
        uint8_t *dst_g    = dst[0] + (y + srcSliceY) * dstStride[0];                    \
        uint8_t *dst_b    = dst[1] + (y + srcSliceY) * dstStride[1];                    \
        uint8_t *dst_r    = dst[2] + (y + srcSliceY) * dstStride[2];                    \
        const uint8_t *py = src[0] +               y * srcStride[0];                    \
        const uint8_t *pu = src[1] +   (y >> vshift) * srcStride[1];                    \
        const uint8_t *pv = src[2] +   (y >> vshift) * srcStride[2];                    \
        x86_reg index = -h_size / 2;                                                    \
        ff_yuv_420_gbrp24_##opt(index, dst_g, dst_b, dst_r, pu - index, pv - index,     \
                                &(c->redDither), py - 2 * index);                       \
        if (h_size & 1) {                                                               \
            uint8_t block[3][blk];                                                      \
            ff_yuv_420_gbrp24_##opt(-(blk) / 2, block[0], block[1], block[2],           \
                                    pu - index + 1, pv - index + 1,                     \
                                    &(c->redDither), py - 2 * index + 2);               \
            dst_g[h_size - 1] = block[0][(blk) - 2];                                    \
            dst_b[h_size - 1] = block[1][(blk) - 2];                                    \
            dst_r[h_size - 1] = block[2][(blk) - 2];                                    \
        }                                                                               \
    }                                                                                   \
    return srcSliceH;                                                                   \
}

#define NVXX_PACKED_2ROW_FUNC(nv, fmt, depth, opt, blk)                                 \
extern void ff_##nv##_420_##fmt##_##opt(x86_reg index, uint8_t *image0, uint8_t *image1,\
                                        const uint8_t *puv_2index,                      \
                                        const uint64_t *pointer_c_dither,               \
                                        const uint8_t *py0_2index,                      \
                                        const uint8_t *py1_2index);                     \
static int nv##_##fmt##_##opt(SwsInternal *c, const uint8_t *const src[],               \
                              const int srcStride[], int srcSliceY, int srcSliceH,      \
                              uint8_t *const dst[], const int dstStride[])              \
{                                                                                       \
    int y, h_size = c->opts.dst_w;                                                      \
    x86_reg index = -h_size / 2;                                                        \
    for (y = 0; y + 1 < srcSliceH; y += 2) {                                            \
        uint8_t *image0    = dst[0] + (y + srcSliceY)     * dstStride[0];               \
        uint8_t *image1    = dst[0] + (y + srcSliceY + 1) * dstStride[0];               \
        const uint8_t *py0 = src[0] +  y      * srcStride[0];                           \
        const uint8_t *py1 = src[0] + (y + 1) * srcStride[0];                           \
        const uint8_t *puv = src[1] + (y >> 1) * srcStride[1];                          \
        ff_##nv##_420_##fmt##_##opt(index, image0, image1, puv - 2 * index,             \
                                    &(c->redDither), py0 - 2 * index, py1 - 2 * index); \
        if (h_size & 1) {                                                               \
            uint8_t y0_tmp[blk] = {0}, y1_tmp[blk] = {0}, uv_tmp[blk] = {0};            \
            uint8_t block0[(blk) * (depth)], block1[(blk) * (depth)];                   \
            y0_tmp[(blk) - 2] = py0[h_size - 1];                                        \
            y1_tmp[(blk) - 2] = py1[h_size - 1];                                        \
            uv_tmp[(blk) - 2] = puv[h_size - 1];                                        \
            uv_tmp[(blk) - 1] = puv[h_size];                                            \
            ff_##nv##_420_##fmt##_##opt(-(blk) / 2, block0, block1, uv_tmp + (blk),     \
                                        &(c->redDither), y0_tmp + (blk),                \
                                        y1_tmp + (blk));                                \
            memcpy(image0 + (h_size - 1) * (depth),                                     \
                   block0 + ((blk) - 2) * (depth), (depth));                            \
            memcpy(image1 + (h_size - 1) * (depth),                                     \
                   block1 + ((blk) - 2) * (depth), (depth));                            \
        }                                                                               \
    }                                                                                   \
    if (y < srcSliceH) {                                                                \
        uint8_t *image0    = dst[0] + (y + srcSliceY) * dstStride[0];                   \
        const uint8_t *py0 = src[0] +  y      * srcStride[0];                           \
        const uint8_t *puv = src[1] + (y >> 1) * srcStride[1];                          \
        ff_##nv##_420_##fmt##_##opt(index, image0, image0, puv - 2 * index,             \
                                    &(c->redDither), py0 - 2 * index, py0 - 2 * index); \
        if (h_size & 1) {                                                               \
            uint8_t y0_tmp[blk] = {0}, uv_tmp[blk] = {0}, block0[(blk) * (depth)];      \
            y0_tmp[(blk) - 2] = py0[h_size - 1];                                        \
            uv_tmp[(blk) - 2] = puv[h_size - 1];                                        \
            uv_tmp[(blk) - 1] = puv[h_size];                                            \
            ff_##nv##_420_##fmt##_##opt(-(blk) / 2, block0, block0, uv_tmp + (blk),     \
                                        &(c->redDither), y0_tmp + (blk),                \
                                        y0_tmp + (blk));                                \
            memcpy(image0 + (h_size - 1) * (depth),                                     \
                   block0 + ((blk) - 2) * (depth), (depth));                            \
        }                                                                               \
    }                                                                                   \
    return srcSliceH;                                                                   \
}

#define NVXX_16BPP_FUNC(nv, fmt, gdither, opt, blk)                                     \
extern void ff_##nv##_420_##fmt##_##opt(x86_reg index, uint8_t *image,                  \
                                        const uint8_t *puv_2index,                      \
                                        const uint64_t *pointer_c_dither,               \
                                        const uint8_t *py_2index);                      \
static int nv##_##fmt##_##opt(SwsInternal *c, const uint8_t *const src[],               \
                              const int srcStride[], int srcSliceY, int srcSliceH,      \
                              uint8_t *const dst[], const int dstStride[])              \
{                                                                                       \
    int y, h_size = c->opts.dst_w;                                                      \
    x86_reg index = -h_size / 2;                                                        \
    for (y = 0; y < srcSliceH; y++) {                                                   \
        uint8_t *image    = dst[0] + (y + srcSliceY) * dstStride[0];                    \
        const uint8_t *py = src[0] +  y      * srcStride[0];                            \
        const uint8_t *puv = src[1] + (y >> 1) * srcStride[1];                          \
        c->blueDither  = ff_dither8[y       & 1];                                       \
        c->greenDither = gdither[y          & 1];                                       \
        c->redDither   = ff_dither8[(y + 1) & 1];                                       \
        ff_##nv##_420_##fmt##_##opt(index, image, puv - 2 * index,                      \
                                    &(c->redDither), py - 2 * index);                   \
        if (h_size & 1) {                                                               \
            uint8_t y_tmp[blk] = {0}, uv_tmp[blk] = {0}, block[(blk) * 2];              \
            y_tmp[(blk) - 2]  = py[h_size - 1];                                         \
            uv_tmp[(blk) - 2] = puv[h_size - 1];                                        \
            uv_tmp[(blk) - 1] = puv[h_size];                                            \
            ff_##nv##_420_##fmt##_##opt(-(blk) / 2, block, uv_tmp + (blk),              \
                                        &(c->redDither), y_tmp + (blk));                \
            memcpy(image + (h_size - 1) * 2, block + ((blk) - 2) * 2, 2);               \
        }                                                                               \
    }                                                                                   \
    return srcSliceH;                                                                   \
}

#define NVXX_GBRP_2ROW_FUNC(nv, opt, blk)                                               \
extern void ff_##nv##_420_gbrp24_##opt(x86_reg index,                                   \
                                       uint8_t *dst_g0, uint8_t *dst_b0,                \
                                       uint8_t *dst_r0, uint8_t *dst_g1,                \
                                       uint8_t *dst_b1, uint8_t *dst_r1,                \
                                       const uint8_t *puv_2index,                       \
                                       const uint64_t *pointer_c_dither,                \
                                       const uint8_t *py0_2index,                       \
                                       const uint8_t *py1_2index);                      \
static int nv##_gbrp_##opt(SwsInternal *c, const uint8_t *const src[],                  \
                           const int srcStride[], int srcSliceY, int srcSliceH,         \
                           uint8_t *const dst[], const int dstStride[])                 \
{                                                                                       \
    int y, h_size = c->opts.dst_w;                                                      \
    x86_reg index = -h_size / 2;                                                        \
    for (y = 0; y + 1 < srcSliceH; y += 2) {                                            \
        uint8_t *dst_g0    = dst[0] + (y + srcSliceY)     * dstStride[0];               \
        uint8_t *dst_b0    = dst[1] + (y + srcSliceY)     * dstStride[1];               \
        uint8_t *dst_r0    = dst[2] + (y + srcSliceY)     * dstStride[2];               \
        uint8_t *dst_g1    = dst[0] + (y + srcSliceY + 1) * dstStride[0];               \
        uint8_t *dst_b1    = dst[1] + (y + srcSliceY + 1) * dstStride[1];               \
        uint8_t *dst_r1    = dst[2] + (y + srcSliceY + 1) * dstStride[2];               \
        const uint8_t *py0 = src[0] +  y      * srcStride[0];                           \
        const uint8_t *py1 = src[0] + (y + 1) * srcStride[0];                           \
        const uint8_t *puv = src[1] + (y >> 1) * srcStride[1];                          \
        ff_##nv##_420_gbrp24_##opt(index, dst_g0, dst_b0, dst_r0,                       \
                                   dst_g1, dst_b1, dst_r1, puv - 2 * index,             \
                                   &(c->redDither), py0 - 2 * index, py1 - 2 * index);  \
        if (h_size & 1) {                                                               \
            uint8_t y0_tmp[blk] = {0}, y1_tmp[blk] = {0}, uv_tmp[blk] = {0};            \
            uint8_t b0[3][blk], b1[3][blk];                                             \
            y0_tmp[(blk) - 2] = py0[h_size - 1];                                        \
            y1_tmp[(blk) - 2] = py1[h_size - 1];                                        \
            uv_tmp[(blk) - 2] = puv[h_size - 1];                                        \
            uv_tmp[(blk) - 1] = puv[h_size];                                            \
            ff_##nv##_420_gbrp24_##opt(-(blk) / 2, b0[0], b0[1], b0[2],                 \
                                       b1[0], b1[1], b1[2], uv_tmp + (blk),             \
                                       &(c->redDither), y0_tmp + (blk),                 \
                                       y1_tmp + (blk));                                 \
            dst_g0[h_size - 1] = b0[0][(blk) - 2];                                      \
            dst_b0[h_size - 1] = b0[1][(blk) - 2];                                      \
            dst_r0[h_size - 1] = b0[2][(blk) - 2];                                      \
            dst_g1[h_size - 1] = b1[0][(blk) - 2];                                      \
            dst_b1[h_size - 1] = b1[1][(blk) - 2];                                      \
            dst_r1[h_size - 1] = b1[2][(blk) - 2];                                      \
        }                                                                               \
    }                                                                                   \
    if (y < srcSliceH) {                                                                \
        uint8_t *dst_g0    = dst[0] + (y + srcSliceY) * dstStride[0];                   \
        uint8_t *dst_b0    = dst[1] + (y + srcSliceY) * dstStride[1];                   \
        uint8_t *dst_r0    = dst[2] + (y + srcSliceY) * dstStride[2];                   \
        const uint8_t *py0 = src[0] +  y      * srcStride[0];                           \
        const uint8_t *puv = src[1] + (y >> 1) * srcStride[1];                          \
        ff_##nv##_420_gbrp24_##opt(index, dst_g0, dst_b0, dst_r0,                       \
                                   dst_g0, dst_b0, dst_r0, puv - 2 * index,             \
                                   &(c->redDither), py0 - 2 * index, py0 - 2 * index);  \
        if (h_size & 1) {                                                               \
            uint8_t y0_tmp[blk] = {0}, uv_tmp[blk] = {0}, b0[3][blk];                   \
            y0_tmp[(blk) - 2] = py0[h_size - 1];                                        \
            uv_tmp[(blk) - 2] = puv[h_size - 1];                                        \
            uv_tmp[(blk) - 1] = puv[h_size];                                            \
            ff_##nv##_420_gbrp24_##opt(-(blk) / 2, b0[0], b0[1], b0[2],                 \
                                       b0[0], b0[1], b0[2], uv_tmp + (blk),             \
                                       &(c->redDither), y0_tmp + (blk),                 \
                                       y0_tmp + (blk));                                 \
            dst_g0[h_size - 1] = b0[0][(blk) - 2];                                      \
            dst_b0[h_size - 1] = b0[1][(blk) - 2];                                      \
            dst_r0[h_size - 1] = b0[2][(blk) - 2];                                      \
        }                                                                               \
    }                                                                                   \
    return srcSliceH;                                                                   \
}

#define NVXX_GBRP_1ROW_FUNC(nv, opt, blk)                                               \
extern void ff_##nv##_420_gbrp24_##opt(x86_reg index, uint8_t *image,                   \
                                       uint8_t *dst_b, uint8_t *dst_r,                  \
                                       const uint8_t *puv_2index,                       \
                                       const uint64_t *pointer_c_dither,                \
                                       const uint8_t *py_2index);                       \
static int nv##_gbrp_##opt(SwsInternal *c, const uint8_t *const src[],                  \
                           const int srcStride[], int srcSliceY, int srcSliceH,         \
                           uint8_t *const dst[], const int dstStride[])                 \
{                                                                                       \
    int y, h_size = c->opts.dst_w;                                                      \
    x86_reg index = -h_size / 2;                                                        \
    for (y = 0; y < srcSliceH; y++) {                                                   \
        uint8_t *dst_g    = dst[0] + (y + srcSliceY) * dstStride[0];                    \
        uint8_t *dst_b    = dst[1] + (y + srcSliceY) * dstStride[1];                    \
        uint8_t *dst_r    = dst[2] + (y + srcSliceY) * dstStride[2];                    \
        const uint8_t *py = src[0] +  y      * srcStride[0];                            \
        const uint8_t *puv = src[1] + (y >> 1) * srcStride[1];                          \
        ff_##nv##_420_gbrp24_##opt(index, dst_g, dst_b, dst_r, puv - 2 * index,         \
                                   &(c->redDither), py - 2 * index);                    \
        if (h_size & 1) {                                                               \
            uint8_t y_tmp[blk] = {0}, uv_tmp[blk] = {0}, block[3][blk];                 \
            y_tmp[(blk) - 2]  = py[h_size - 1];                                         \
            uv_tmp[(blk) - 2] = puv[h_size - 1];                                        \
            uv_tmp[(blk) - 1] = puv[h_size];                                            \
            ff_##nv##_420_gbrp24_##opt(-(blk) / 2, block[0], block[1], block[2],        \
                                       uv_tmp + (blk), &(c->redDither), y_tmp + (blk)); \
            dst_g[h_size - 1] = block[0][(blk) - 2];                                    \
            dst_b[h_size - 1] = block[1][(blk) - 2];                                    \
            dst_r[h_size - 1] = block[2][(blk) - 2];                                    \
        }                                                                               \
    }                                                                                   \
    return srcSliceH;                                                                   \
}

#define DEFINE_NVXX_WIDE_FUNCS(nv, opt, blk)                                            \
NVXX_PACKED_2ROW_FUNC(nv, rgb32,  4, opt, blk)                                          \
NVXX_PACKED_2ROW_FUNC(nv, bgr32,  4, opt, blk)                                          \
NVXX_PACKED_2ROW_FUNC(nv, abgr32, 4, opt, blk)                                          \
NVXX_PACKED_2ROW_FUNC(nv, argb32, 4, opt, blk)                                          \
NVXX_PACKED_2ROW_FUNC(nv, rgb24,  3, opt, blk)                                          \
NVXX_PACKED_2ROW_FUNC(nv, bgr24,  3, opt, blk)                                          \
NVXX_GBRP_2ROW_FUNC(nv, opt, blk)                                                       \
NVXX_16BPP_FUNC(nv, rgb15, ff_dither8, opt, blk)                                        \
NVXX_16BPP_FUNC(nv, rgb16, ff_dither4, opt, blk)                                        \
NVXX_16BPP_FUNC(nv, bgr15, ff_dither8, opt, blk)                                        \
NVXX_16BPP_FUNC(nv, bgr16, ff_dither4, opt, blk)

#define DEFINE_NVXX_WIDE_FUNCS_AVX512(nv, opt, blk)                                     \
NVXX_PACKED_2ROW_FUNC(nv, rgb32,  4, opt, blk)                                          \
NVXX_PACKED_2ROW_FUNC(nv, bgr32,  4, opt, blk)                                          \
NVXX_PACKED_2ROW_FUNC(nv, abgr32, 4, opt, blk)                                          \
NVXX_PACKED_2ROW_FUNC(nv, argb32, 4, opt, blk)                                          \
NVXX_PACKED_2ROW_FUNC(nv, rgb24,  3, opt, blk)                                          \
NVXX_PACKED_2ROW_FUNC(nv, bgr24,  3, opt, blk)                                          \
NVXX_GBRP_1ROW_FUNC(nv, opt, blk)                                                       \
NVXX_16BPP_FUNC(nv, rgb15, ff_dither8, opt, blk)                                        \
NVXX_16BPP_FUNC(nv, rgb16, ff_dither4, opt, blk)                                        \
NVXX_16BPP_FUNC(nv, bgr15, ff_dither8, opt, blk)                                        \
NVXX_16BPP_FUNC(nv, bgr16, ff_dither4, opt, blk)

#if HAVE_AVX2_EXTERNAL
DEFINE_YUV2RGB_WIDE_FUNCS(avx2, 32)
DEFINE_NVXX_WIDE_FUNCS(nv12, avx2, 32)
DEFINE_NVXX_WIDE_FUNCS(nv21, avx2, 32)
#endif
#if HAVE_AVX512_EXTERNAL
DEFINE_YUV2RGB_WIDE_FUNCS(avx512, 64)
DEFINE_NVXX_WIDE_FUNCS_AVX512(nv12, avx512, 64)
DEFINE_NVXX_WIDE_FUNCS_AVX512(nv21, avx512, 64)
#endif

#define NVXX_DISPATCH_WIDE(nv, opt)                                     \
    switch (c->opts.dst_format) {                                       \
    case AV_PIX_FMT_RGB32:   return nv##_rgb32_##opt;                   \
    case AV_PIX_FMT_BGR32:   return nv##_bgr32_##opt;                   \
    case AV_PIX_FMT_RGB32_1: return nv##_abgr32_##opt;                  \
    case AV_PIX_FMT_BGR32_1: return nv##_argb32_##opt;                  \
    case AV_PIX_FMT_RGB24:   return nv##_rgb24_##opt;                   \
    case AV_PIX_FMT_BGR24:   return nv##_bgr24_##opt;                   \
    case AV_PIX_FMT_RGB565:  return nv##_rgb16_##opt;                   \
    case AV_PIX_FMT_RGB555:  return nv##_rgb15_##opt;                   \
    case AV_PIX_FMT_BGR565:  return nv##_bgr16_##opt;                   \
    case AV_PIX_FMT_BGR555:  return nv##_bgr15_##opt;                   \
    case AV_PIX_FMT_GBRP:    return nv##_gbrp_##opt;                    \
    }

#define YUV2RGB_DISPATCH_WIDE(opt)                                      \
    switch (c->opts.dst_format) {                                       \
    case AV_PIX_FMT_RGB32:                                              \
        if (c->opts.src_format == AV_PIX_FMT_YUVA420P) {                \
            if (CONFIG_SWSCALE_ALPHA)                                   \
                return yuva420_rgb32_##opt;                             \
            break;                                                      \
        } else                                                          \
            return yuv420_rgb32_##opt;                                  \
    case AV_PIX_FMT_BGR32:                                              \
        if (c->opts.src_format == AV_PIX_FMT_YUVA420P) {                \
            if (CONFIG_SWSCALE_ALPHA)                                   \
                return yuva420_bgr32_##opt;                             \
            break;                                                      \
        } else                                                          \
            return yuv420_bgr32_##opt;                                  \
    case AV_PIX_FMT_RGB32_1:                                            \
        if (c->opts.src_format == AV_PIX_FMT_YUVA420P) {                \
            if (CONFIG_SWSCALE_ALPHA)                                   \
                return yuva420_abgr32_##opt;                            \
            break;                                                      \
        } else                                                          \
            return yuv420_abgr32_##opt;                                 \
    case AV_PIX_FMT_BGR32_1:                                            \
        if (c->opts.src_format == AV_PIX_FMT_YUVA420P) {                \
            if (CONFIG_SWSCALE_ALPHA)                                   \
                return yuva420_argb32_##opt;                            \
            break;                                                      \
        } else                                                          \
            return yuv420_argb32_##opt;                                 \
    case AV_PIX_FMT_RGB24:                                              \
        return yuv420_rgb24_##opt;                                      \
    case AV_PIX_FMT_BGR24:                                              \
        return yuv420_bgr24_##opt;                                      \
    case AV_PIX_FMT_RGB565:                                             \
        return yuv420_rgb16_##opt;                                      \
    case AV_PIX_FMT_RGB555:                                             \
        return yuv420_rgb15_##opt;                                      \
    case AV_PIX_FMT_BGR565:                                             \
        return yuv420_bgr16_##opt;                                      \
    case AV_PIX_FMT_BGR555:                                             \
        return yuv420_bgr15_##opt;                                      \
    case AV_PIX_FMT_GBRP:                                               \
        return yuv420_gbrp_##opt;                                       \
    }
#endif

#endif /* HAVE_X86ASM */

av_cold SwsFunc ff_yuv2rgb_init_x86(SwsInternal *c)
{
#if HAVE_X86ASM
    int cpu_flags = av_get_cpu_flags();

    if (c->opts.src_format == AV_PIX_FMT_NV12 ||
        c->opts.src_format == AV_PIX_FMT_NV21) {
#if ARCH_X86_64
        int is_nv21 = c->opts.src_format == AV_PIX_FMT_NV21;
#if HAVE_AVX512_EXTERNAL
        if (EXTERNAL_AVX512(cpu_flags) && c->opts.dst_w >= 64) {
            if (is_nv21) {
                NVXX_DISPATCH_WIDE(nv21, avx512)
            } else {
                NVXX_DISPATCH_WIDE(nv12, avx512)
            }
        }
#endif
#if HAVE_AVX2_EXTERNAL
        if (EXTERNAL_AVX2_FAST(cpu_flags) && c->opts.dst_w >= 32) {
            if (is_nv21) {
                NVXX_DISPATCH_WIDE(nv21, avx2)
            } else {
                NVXX_DISPATCH_WIDE(nv12, avx2)
            }
        }
#endif
#endif
        return NULL;
    }

#if ARCH_X86_64
#if HAVE_AVX512_EXTERNAL
    if (EXTERNAL_AVX512(cpu_flags) && c->opts.dst_w >= 64) {
        YUV2RGB_DISPATCH_WIDE(avx512)
    }
#endif
#if HAVE_AVX2_EXTERNAL
    if (EXTERNAL_AVX2_FAST(cpu_flags) && c->opts.dst_w >= 32) {
        YUV2RGB_DISPATCH_WIDE(avx2)
    }
#endif
#endif

    /* the converters need at least one block of 16 pixels */
    if (EXTERNAL_SSSE3(cpu_flags) && c->opts.dst_w >= 16) {
        switch (c->opts.dst_format) {
        case AV_PIX_FMT_RGB32:
            if (c->opts.src_format == AV_PIX_FMT_YUVA420P) {
#if CONFIG_SWSCALE_ALPHA
                return yuva420_rgb32_ssse3;
#endif
                break;
            } else
                return yuv420_rgb32_ssse3;
        case AV_PIX_FMT_BGR32:
            if (c->opts.src_format == AV_PIX_FMT_YUVA420P) {
#if CONFIG_SWSCALE_ALPHA
                return yuva420_bgr32_ssse3;
#endif
                break;
            } else
                return yuv420_bgr32_ssse3;
        case AV_PIX_FMT_RGB24:
            return yuv420_rgb24_ssse3;
        case AV_PIX_FMT_BGR24:
            return yuv420_bgr24_ssse3;
        case AV_PIX_FMT_RGB565:
            return yuv420_rgb16_ssse3;
        case AV_PIX_FMT_RGB555:
            return yuv420_rgb15_ssse3;
#if ARCH_X86_64
        case AV_PIX_FMT_GBRP:
            return yuv420_gbrp_ssse3;
#endif
        }
    }

#endif /* HAVE_X86ASM */
    return NULL;
}
