/*
 * MJPEG / Lossless JPEG DSP functions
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

#include "config.h"
#include "libavutil/attributes.h"
#include "mjpegdsp.h"

static int escape_ff_c(uint8_t *buf, int size)
{
    int ff_count = 0;

    for (int i = 0; i < size; i++) {
        if (buf[i] == 0xFF)
            ff_count++;
    }
    if (!ff_count)
        return 0;

    int rem = ff_count;
    for (int i = size - 1; rem; i--) {
        uint8_t v = buf[i];
        if (v == 0xFF) {
            buf[i + rem] = 0;
            rem--;
        }
        buf[i + rem] = v;
    }
    return ff_count;
}

static void add_pred2_u16_c(uint16_t *dst, const uint16_t *top,
                            const int16_t *diff, int width, uint16_t mask)
{
    for (int x = 0; x < width; x++)
        dst[x] = (uint16_t)((top[x] + (uint16_t)diff[x]) & mask);
}

static void rct_to_bgr24_c(uint8_t *dst, const uint16_t (*src)[4], int width)
{
    for (int x = 0; x < width; x++) {
        int y  = src[x][0];
        int cb = src[x][1];
        int cr = src[x][2];
        uint8_t g = (uint8_t)(y - ((cb + cr - 0x200) >> 2));
        dst[3 * x + 0] = (uint8_t)(cb + g);
        dst[3 * x + 1] = g;
        dst[3 * x + 2] = (uint8_t)(cr + g);
    }
}

static void rct_to_abgr_c(uint8_t *dst, const uint16_t (*src)[4], int width)
{
    for (int x = 0; x < width; x++) {
        int y  = src[x][0];
        int cb = src[x][1];
        int cr = src[x][2];
        uint8_t g = (uint8_t)(y - ((cb + cr - 0x200) >> 2));
        dst[4 * x + 0] = (uint8_t)src[x][3];
        dst[4 * x + 1] = (uint8_t)(cb + g);
        dst[4 * x + 2] = g;
        dst[4 * x + 3] = (uint8_t)(cr + g);
    }
}

static av_always_inline void ljpeg_pred_bgr_common_c(uint16_t *diff_idx,
                                                     uint16_t (*cur)[4],
                                                     const uint16_t (*prev)[4],
                                                     const uint8_t *src,
                                                     int width, int pred,
                                                     int stride, int has_alpha)
{
    const int ncomp = 3 + has_alpha;
    if (width <= 0)
        return;

    for (int x = 0; x < width; x++) {
        int b = src[stride * x + 0];
        int g = src[stride * x + 1];
        int r = src[stride * x + 2];
        cur[x][0] = (uint16_t)((b + 2 * g + r) >> 2);
        cur[x][1] = (uint16_t)(b - g + 0x100);
        cur[x][2] = (uint16_t)(r - g + 0x100);
        cur[x][3] = has_alpha ? src[stride * x + 3] : 0;
    }

    for (int i = 0; i < ncomp; i++)
        diff_idx[i] = (uint16_t)((cur[0][i] - prev[0][i] + 0x100) & 0x1FF);

    if (pred == 1) {
        for (int x = 1; x < width; x++) {
            for (int i = 0; i < ncomp; i++)
                diff_idx[ncomp * x + i] =
                    (uint16_t)((cur[x][i] - cur[x - 1][i] + 0x100) & 0x1FF);
        }
    } else if (pred == 2) {
        for (int x = 1; x < width; x++) {
            for (int i = 0; i < ncomp; i++)
                diff_idx[ncomp * x + i] =
                    (uint16_t)((cur[x][i] - prev[x][i] + 0x100) & 0x1FF);
        }
    } else {
        for (int x = 1; x < width; x++) {
            for (int i = 0; i < ncomp; i++)
                diff_idx[ncomp * x + i] =
                    (uint16_t)((cur[x][i] - prev[x - 1][i] + 0x100) & 0x1FF);
        }
    }
}

static void ljpeg_pred_bgr24_c(uint16_t *diff_idx, uint16_t (*cur)[4],
                               const uint16_t (*prev)[4], const uint8_t *src,
                               int width, int pred)
{
    ljpeg_pred_bgr_common_c(diff_idx, cur, prev, src, width, pred, 3, 0);
}

static void ljpeg_pred_bgra_c(uint16_t *diff_idx, uint16_t (*cur)[4],
                              const uint16_t (*prev)[4], const uint8_t *src,
                              int width, int pred)
{
    ljpeg_pred_bgr_common_c(diff_idx, cur, prev, src, width, pred, 4, 1);
}

static void ljpeg_pred_bgr0_c(uint16_t *diff_idx, uint16_t (*cur)[4],
                              const uint16_t (*prev)[4], const uint8_t *src,
                              int width, int pred)
{
    ljpeg_pred_bgr_common_c(diff_idx, cur, prev, src, width, pred, 4, 0);
}

static void ljpeg_pred_yuv_c(uint16_t *diff_idx, const uint8_t *cur,
                             const uint8_t *prev, int width, int pred)
{
    if (width <= 0)
        return;

    if (!prev) {
        diff_idx[0] = (uint16_t)((int)cur[0] - 128 + 256);
        for (int x = 1; x < width; x++)
            diff_idx[x] = (uint16_t)((int)cur[x] - (int)cur[x - 1] + 256);
        return;
    }

    diff_idx[0] = (uint16_t)((int)cur[0] - (int)prev[0] + 256);
    const uint8_t *pred_ptr = (pred == 1) ? (cur - 1) :
                              (pred == 2) ? prev : (prev - 1);
    for (int x = 1; x < width; x++)
        diff_idx[x] = (uint16_t)((int)cur[x] - (int)pred_ptr[x] + 256);
}

static uint64_t zigzag_nz_mask_c(int16_t zz[64], const int16_t block[64],
                                 const uint8_t perm[64], int last_index)
{
    uint64_t mask = 0;

    if (last_index <= 0)
        return 0;
    if (last_index > 63)
        last_index = 63;

    zz[0] = block[perm[0]];
    for (int i = 1; i <= last_index; i++) {
        int16_t v = block[perm[i]];
        zz[i] = v;
        if (v)
            mask |= UINT64_C(1) << i;
    }
    return mask;
}

av_cold void ff_mjpegdsp_init(MJpegDSPContext *c)
{
    c->escape_ff        = escape_ff_c;
    c->add_pred2_u16    = add_pred2_u16_c;
    c->rct_to_bgr24     = rct_to_bgr24_c;
    c->rct_to_abgr      = rct_to_abgr_c;
    c->ljpeg_pred_bgr24 = ljpeg_pred_bgr24_c;
    c->ljpeg_pred_bgra  = ljpeg_pred_bgra_c;
    c->ljpeg_pred_bgr0  = ljpeg_pred_bgr0_c;
    c->ljpeg_pred_yuv   = ljpeg_pred_yuv_c;
    c->zigzag_nz_mask   = zigzag_nz_mask_c;

#if ARCH_AARCH64
    ff_mjpegdsp_init_aarch64(c);
#elif ARCH_X86 && HAVE_X86ASM
    ff_mjpegdsp_init_x86(c);
#endif
}
