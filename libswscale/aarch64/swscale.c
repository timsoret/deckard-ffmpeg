/*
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
#include <string.h>
#include "libavutil/attributes.h"
#include "libswscale/swscale.h"
#include "libswscale/swscale_internal.h"
#include "libavutil/aarch64/cpu.h"
#include "asm-offsets.h"

#define SIZEOF_MEMBER(type, member) \
    sizeof(((type*)0)->member)

static_assert(offsetof(SwsLuts, in)  == SL_IN,  "struct layout mismatch");
static_assert(offsetof(SwsLuts, out) == SL_OUT, "struct layout mismatch");

static_assert(offsetof(SwsColorXform, gamma) == SCX_GAMMA,
              "struct layout mismatch");
static_assert(offsetof(SwsColorXform, mat) == SCX_MAT,
              "struct layout mismatch");

static_assert(offsetof(SwsColorXform, mat) +
              2 * SIZEOF_MEMBER(SwsColorXform, mat[0]) +
              2 * SIZEOF_MEMBER(SwsColorXform, mat[0][0]) == SCX_MAT_22,
              "struct layout mismatch");

void ff_xyz12Torgb48le_neon_asm(const SwsColorXform *c, uint8_t *dst,
                                int dst_stride, const uint8_t *src,
                                int src_stride, int w, int h);

static void xyz12Torgb48le_neon(const SwsInternal *c, uint8_t *dst,
                                int dst_stride, const uint8_t *src,
                                int src_stride, int w, int h)
{
    ff_xyz12Torgb48le_neon_asm(&c->xyz2rgb, dst, dst_stride, src, src_stride,
                               w, h);
}

void ff_hscale16to15_4_neon_asm(int shift, int16_t *_dst, int dstW,
                      const uint8_t *_src, const int16_t *filter,
                      const int32_t *filterPos, int filterSize);
void ff_hscale16to15_X8_neon_asm(int shift, int16_t *_dst, int dstW,
                      const uint8_t *_src, const int16_t *filter,
                      const int32_t *filterPos, int filterSize);
void ff_hscale16to15_X4_neon_asm(int shift, int16_t *_dst, int dstW,
                      const uint8_t *_src, const int16_t *filter,
                      const int32_t *filterPos, int filterSize);
void ff_hscale16to19_4_neon_asm(int shift, int16_t *_dst, int dstW,
                      const uint8_t *_src, const int16_t *filter,
                      const int32_t *filterPos, int filterSize);
void ff_hscale16to19_X8_neon_asm(int shift, int16_t *_dst, int dstW,
                      const uint8_t *_src, const int16_t *filter,
                      const int32_t *filterPos, int filterSize);
void ff_hscale16to19_X4_neon_asm(int shift, int16_t *_dst, int dstW,
                      const uint8_t *_src, const int16_t *filter,
                      const int32_t *filterPos, int filterSize);

void ff_hscale10to15_1_id_neon_asm(int shift_left, int16_t *dst, int dstW,
                                   const uint8_t *src);
void ff_hscale10to15_4_half_neon_asm(int sh, int16_t *dst, int n8,
                                     const uint16_t *src, const int16_t *filter);
void ff_hscale10to15_8_half_neon_asm(int sh, int16_t *dst, int n8,
                                     const uint16_t *src, const int16_t *filter);
void ff_hscale10to15_12_half_neon_asm(int sh, int16_t *dst, int n8,
                                      const uint16_t *src, const int16_t *filter);
void ff_hscale10to15_3to2_e3_o3_d2_neon_asm(int sh, int16_t *dst, int n16,
                                            const uint16_t *src,
                                            const int16_t *fe, const int16_t *fo);
void ff_hscale10to15_3to2_e6_o6_d1_neon_asm(int sh, int16_t *dst, int n16,
                                            const uint16_t *src,
                                            const int16_t *fe, const int16_t *fo);
void ff_hscale10to15_3to2_e9_o9_d2_neon_asm(int sh, int16_t *dst, int n16,
                                            const uint16_t *src,
                                            const int16_t *fe, const int16_t *fo);
void ff_hscale10to15_3to2_gen14_neon_asm(int sh, int16_t *dst, int n16,
                                         const uint16_t *src,
                                         const int16_t *fe_pad, const int16_t *fo_pad);

void ff_hscale14to15_4_neon_asm(int shift, int16_t *_dst, int dstW,
                                const uint8_t *_src, const int16_t *filter,
                                const int32_t *filterPos, int filterSize);
void ff_hscale14to15_X8_neon_asm(int shift, int16_t *_dst, int dstW,
                                 const uint8_t *_src, const int16_t *filter,
                                 const int32_t *filterPos, int filterSize);
void ff_hscale14to15_X4_neon_asm(int shift, int16_t *_dst, int dstW,
                                 const uint8_t *_src, const int16_t *filter,
                                 const int32_t *filterPos, int filterSize);

void ff_hscale16to19_1_id_neon_asm(int shift_left, int32_t *dst, int dstW,
                                   const uint8_t *src);
void ff_hscale16to19_4_half_neon_asm(int sh, int32_t *dst, int n8,
                                     const uint16_t *src, const int16_t *filter);
void ff_hscale16to19_8_half_neon_asm(int sh, int32_t *dst, int n8,
                                     const uint16_t *src, const int16_t *filter);
void ff_hscale16to19_12_half_neon_asm(int sh, int32_t *dst, int n8,
                                      const uint16_t *src, const int16_t *filter);
void ff_hscale16to19_3to2_e3_o3_d2_neon_asm(int sh, int32_t *dst, int n16,
                                            const uint16_t *src,
                                            const int16_t *fe, const int16_t *fo);
void ff_hscale16to19_3to2_e6_o6_d1_neon_asm(int sh, int32_t *dst, int n16,
                                            const uint16_t *src,
                                            const int16_t *fe, const int16_t *fo);
void ff_hscale16to19_3to2_e9_o9_d2_neon_asm(int sh, int32_t *dst, int n16,
                                            const uint16_t *src,
                                            const int16_t *fe, const int16_t *fo);

static int is_hscale_identity_filter_aarch64(const int16_t *filter,
                                             const int32_t *filterPos,
                                             int filterSize, int dstW, int srcW)
{
    if (!filter || !filterPos || filterSize <= 0 || dstW <= 0 || dstW > srcW)
        return 0;
    for (int x = 0; x < dstW; x++) {
        int k = x - filterPos[x];
        const int16_t *f = filter + (size_t)x * filterSize;
        if (k < 0 || k >= filterSize || f[k] != 16384)
            return 0;
        for (int j = 0; j < filterSize; j++) {
            if (j != k && f[j] != 0)
                return 0;
        }
    }
    return 1;
}

static int is_hscale_half_const_filter_aarch64(const int16_t *filter,
                                               const int32_t *filterPos,
                                               int filterSize, int dstW, int srcW)
{
    int left = filterSize / 2;
    int right = dstW - left;
    int base_off;
    const int16_t *ref_f;
    if (!filter || !filterPos || dstW < filterSize + 16 || srcW < 2 * dstW)
        return 0;
    base_off = filterPos[left] - 2 * left;
    ref_f = filter + (size_t)left * filterSize;
    for (int x = left; x < right; x++) {
        if (filterPos[x] != 2 * x + base_off)
            return 0;
        if (filterPos[x] < 0 || filterPos[x] + filterSize > srcW)
            return 0;
        if (memcmp(filter + (size_t)x * filterSize, ref_f, (size_t)filterSize * sizeof(int16_t)) != 0)
            return 0;
    }
    return 1;
}

static int hscale_eff_taps_aarch64(const int16_t *f, int filterSize)
{
    int n = filterSize;
    while (n > 0 && f[n - 1] == 0)
        n--;
    return n;
}

static int is_hscale_3to2_const_filter_aarch64(const int16_t *filter,
                                               const int32_t *filterPos,
                                               int filterSize, int dstW, int srcW,
                                               int require_fast_shape)
{
    int left, right, k0, off0, off1, d;
    const int16_t *fe, *fo;
    if (!filter || !filterPos ||
        (filterSize != 4 && filterSize != 8 && filterSize != 12))
        return 0;
    left  = (filterSize + 1) & ~1;
    right = (dstW - left) & ~1;
    if (right - left < 32 || srcW < 24)
        return 0;
    k0   = left >> 1;
    off0 = filterPos[left]     - 3 * k0;
    off1 = filterPos[left + 1] - 3 * k0;
    d    = off1 - off0;
    if (d != 1 && d != 2)
        return 0;
    fe = filter + (size_t)left * filterSize;
    fo = filter + (size_t)(left + 1) * filterSize;
    if (require_fast_shape) {
        int eff_e = hscale_eff_taps_aarch64(fe, filterSize);
        int eff_o = hscale_eff_taps_aarch64(fo, filterSize);
        int ok = (eff_e <= 3 && eff_o <= 3 && d == 2) ||
                 (filterSize >= 8 && eff_e <= 6 && eff_o <= 6 && d == 1) ||
                 (filterSize == 12 && eff_e <= 9 && eff_o <= 9 && d == 2);
        if (!ok)
            return 0;
    }
    for (int x = left; x < right; x += 2) {
        int k = x >> 1;
        if (filterPos[x] != 3 * k + off0 || filterPos[x + 1] != 3 * k + off1)
            return 0;
        if (filterPos[x] < 0 || filterPos[x] + filterSize > srcW ||
            filterPos[x + 1] < 0 || filterPos[x + 1] + filterSize > srcW)
            return 0;
        if (memcmp(filter + (size_t)x * filterSize, fe,
                   (size_t)filterSize * sizeof(int16_t)) != 0 ||
            memcmp(filter + (size_t)(x + 1) * filterSize, fo,
                   (size_t)filterSize * sizeof(int16_t)) != 0)
            return 0;
    }
    return 1;
}

static void ff_hscale10to15_1_id_neon(SwsInternal *c, int16_t *dst, int dstW,
                                      const uint8_t *src, const int16_t *filter,
                                      const int32_t *filterPos, int filterSize)
{
    const AVPixFmtDescriptor *desc = av_pix_fmt_desc_get(c->opts.src_format);
    int sh = desc->comp[0].depth - 1;
    ff_hscale10to15_1_id_neon_asm(14 - sh, dst, dstW, src);
}

static void hscale10to15_half_const_neon_common(SwsInternal *c, int16_t *dst, int dstW,
                                                const uint8_t *_src, const int16_t *filter,
                                                const int32_t *filterPos, int filterSize)
{
    const AVPixFmtDescriptor *desc = av_pix_fmt_desc_get(c->opts.src_format);
    const uint16_t *src = (const uint16_t *)_src;
    const int sh    = desc->comp[0].depth - 1;
    const int left  = filterSize / 2;
    const int right = dstW - left;
    const int start = filterPos[left];
    const int safe_end = filterPos[right - 1] + filterSize;
    const int max_n8_dst = (right - left) / 8;
    const int max_n8_src = (safe_end - start) / 16 - 1;
    const int n8 = FFMAX(0, FFMIN(max_n8_dst, max_n8_src));
    const int vec_end = left + n8 * 8;

    for (int x = 0; x < left; x++) {
        int val = 0;
        const int pos = filterPos[x];
        const int16_t *f = filter + (size_t)x * filterSize;
        for (int j = 0; j < filterSize; j++)
            val += src[pos + j] * f[j];
        dst[x] = FFMIN(val >> sh, 32767);
    }

    if (n8 > 0) {
        if (filterSize == 4)
            ff_hscale10to15_4_half_neon_asm(sh, dst + left, n8,
                                            src + start, filter + (size_t)left * 4);
        else if (filterSize == 8)
            ff_hscale10to15_8_half_neon_asm(sh, dst + left, n8,
                                            src + start, filter + (size_t)left * 8);
        else
            ff_hscale10to15_12_half_neon_asm(sh, dst + left, n8,
                                             src + start, filter + (size_t)left * 12);
    }

    for (int x = vec_end; x < dstW; x++) {
        int val = 0;
        const int pos = filterPos[x];
        const int16_t *f = filter + (size_t)x * filterSize;
        for (int j = 0; j < filterSize; j++)
            val += src[pos + j] * f[j];
        dst[x] = FFMIN(val >> sh, 32767);
    }
}

static void hscale10to15_3to2_const_neon_common(SwsInternal *c, int16_t *dst, int dstW,
                                                const uint8_t *_src, const int16_t *filter,
                                                const int32_t *filterPos, int filterSize)
{
    const AVPixFmtDescriptor *desc = av_pix_fmt_desc_get(c->opts.src_format);
    const uint16_t *src = (const uint16_t *)_src;
    const int sh    = desc->comp[0].depth - 1;
    const int left  = (filterSize + 1) & ~1;
    const int right = (dstW - left) & ~1;
    const int start = filterPos[left];
    const int d     = filterPos[left + 1] - start;
    const int safe_end   = filterPos[right - 1] + filterSize;
    const int max_n16_dst = (right - left) / 16;
    const int max_n16_src = (safe_end - start) / 24 - 1;
    const int n16 = FFMAX(0, FFMIN(max_n16_dst, max_n16_src));
    const int vec_end = left + n16 * 16;

    for (int x = 0; x < left; x++) {
        int val = 0;
        const int pos = filterPos[x];
        const int16_t *f = filter + (size_t)x * filterSize;
        for (int j = 0; j < filterSize; j++)
            val += src[pos + j] * f[j];
        dst[x] = FFMIN(val >> sh, 32767);
    }

    if (n16 > 0) {
        const int16_t *fe = filter + (size_t)left * filterSize;
        const int16_t *fo = filter + (size_t)(left + 1) * filterSize;
        int eff_e = hscale_eff_taps_aarch64(fe, filterSize);
        int eff_o = hscale_eff_taps_aarch64(fo, filterSize);

        if (eff_e <= 3 && eff_o <= 3 && d == 2) {
            ff_hscale10to15_3to2_e3_o3_d2_neon_asm(sh, dst + left, n16, src + start, fe, fo);
        } else if (filterSize >= 8 && eff_e <= 6 && eff_o <= 6 && d == 1) {
            ff_hscale10to15_3to2_e6_o6_d1_neon_asm(sh, dst + left, n16, src + start, fe, fo);
        } else if (filterSize == 12 && eff_e <= 9 && eff_o <= 9 && d == 2) {
            ff_hscale10to15_3to2_e9_o9_d2_neon_asm(sh, dst + left, n16, src + start, fe, fo);
        } else {
            int16_t fe_pad[16] = { 0 };
            int16_t fo_pad[16] = { 0 };
            memcpy(fe_pad, fe, (size_t)filterSize * sizeof(int16_t));
            memcpy(fo_pad + d, fo, (size_t)filterSize * sizeof(int16_t));
            ff_hscale10to15_3to2_gen14_neon_asm(sh, dst + left, n16, src + start, fe_pad, fo_pad);
        }
    }

    for (int x = vec_end; x < dstW; x++) {
        int val = 0;
        const int pos = filterPos[x];
        const int16_t *f = filter + (size_t)x * filterSize;
        for (int j = 0; j < filterSize; j++)
            val += src[pos + j] * f[j];
        dst[x] = FFMIN(val >> sh, 32767);
    }
}

static void ff_hscale14to15_4_neon(SwsInternal *c, int16_t *_dst, int dstW,
                                   const uint8_t *_src, const int16_t *filter,
                                   const int32_t *filterPos, int filterSize)
{
    const AVPixFmtDescriptor *desc = av_pix_fmt_desc_get(c->opts.src_format);
    int sh = desc->comp[0].depth - 1;
    ff_hscale14to15_4_neon_asm(sh, _dst, dstW, _src, filter, filterPos, filterSize);
}

static void ff_hscale14to15_X8_neon(SwsInternal *c, int16_t *_dst, int dstW,
                                    const uint8_t *_src, const int16_t *filter,
                                    const int32_t *filterPos, int filterSize)
{
    const AVPixFmtDescriptor *desc = av_pix_fmt_desc_get(c->opts.src_format);
    int sh = desc->comp[0].depth - 1;
    ff_hscale14to15_X8_neon_asm(sh, _dst, dstW, _src, filter, filterPos, filterSize);
}

static void ff_hscale14to15_X4_neon(SwsInternal *c, int16_t *_dst, int dstW,
                                    const uint8_t *_src, const int16_t *filter,
                                    const int32_t *filterPos, int filterSize)
{
    const AVPixFmtDescriptor *desc = av_pix_fmt_desc_get(c->opts.src_format);
    int sh = desc->comp[0].depth - 1;
    ff_hscale14to15_X4_neon_asm(sh, _dst, dstW, _src, filter, filterPos, filterSize);
}

static void ff_hscale16to19_1_id_neon(SwsInternal *c, int16_t *_dst, int dstW,
                                      const uint8_t *src, const int16_t *filter,
                                      const int32_t *filterPos, int filterSize)
{
    const AVPixFmtDescriptor *desc = av_pix_fmt_desc_get(c->opts.src_format);
    int sh = desc->comp[0].depth - 5;
    ff_hscale16to19_1_id_neon_asm(14 - sh, (int32_t *)_dst, dstW, src);
}

static void hscale16to19_half_const_neon_common(SwsInternal *c, int16_t *_dst, int dstW,
                                                const uint8_t *_src, const int16_t *filter,
                                                const int32_t *filterPos, int filterSize)
{
    const AVPixFmtDescriptor *desc = av_pix_fmt_desc_get(c->opts.src_format);
    int32_t *dst        = (int32_t *)_dst;
    const uint16_t *src = (const uint16_t *)_src;
    const int sh    = desc->comp[0].depth - 5;
    const int left  = filterSize / 2;
    const int right = dstW - left;
    const int start = filterPos[left];
    const int safe_end = filterPos[right - 1] + filterSize;
    const int max_n8_dst = (right - left) / 8;
    const int max_n8_src = (safe_end - start) / 16 - 1;
    const int n8 = FFMAX(0, FFMIN(max_n8_dst, max_n8_src));
    const int vec_end = left + n8 * 8;

    for (int x = 0; x < left; x++) {
        int val = 0;
        const int pos = filterPos[x];
        const int16_t *f = filter + (size_t)x * filterSize;
        for (int j = 0; j < filterSize; j++)
            val += src[pos + j] * f[j];
        dst[x] = FFMIN(val >> sh, (1 << 19) - 1);
    }

    if (n8 > 0) {
        if (filterSize == 4)
            ff_hscale16to19_4_half_neon_asm(sh, dst + left, n8,
                                            src + start, filter + (size_t)left * 4);
        else if (filterSize == 8)
            ff_hscale16to19_8_half_neon_asm(sh, dst + left, n8,
                                            src + start, filter + (size_t)left * 8);
        else
            ff_hscale16to19_12_half_neon_asm(sh, dst + left, n8,
                                             src + start, filter + (size_t)left * 12);
    }

    for (int x = vec_end; x < dstW; x++) {
        int val = 0;
        const int pos = filterPos[x];
        const int16_t *f = filter + (size_t)x * filterSize;
        for (int j = 0; j < filterSize; j++)
            val += src[pos + j] * f[j];
        dst[x] = FFMIN(val >> sh, (1 << 19) - 1);
    }
}

static void hscale16to19_3to2_const_neon_common(SwsInternal *c, int16_t *_dst, int dstW,
                                                const uint8_t *_src, const int16_t *filter,
                                                const int32_t *filterPos, int filterSize)
{
    const AVPixFmtDescriptor *desc = av_pix_fmt_desc_get(c->opts.src_format);
    int32_t *dst        = (int32_t *)_dst;
    const uint16_t *src = (const uint16_t *)_src;
    const int sh    = desc->comp[0].depth - 5;
    const int left  = (filterSize + 1) & ~1;
    const int right = (dstW - left) & ~1;
    const int start = filterPos[left];
    const int d     = filterPos[left + 1] - start;
    const int safe_end    = filterPos[right - 1] + filterSize;
    const int max_n16_dst = (right - left) / 16;
    const int max_n16_src = (safe_end - start) / 24 - 1;
    const int n16 = FFMAX(0, FFMIN(max_n16_dst, max_n16_src));
    const int vec_end = left + n16 * 16;

    for (int x = 0; x < left; x++) {
        int val = 0;
        const int pos = filterPos[x];
        const int16_t *f = filter + (size_t)x * filterSize;
        for (int j = 0; j < filterSize; j++)
            val += src[pos + j] * f[j];
        dst[x] = FFMIN(val >> sh, (1 << 19) - 1);
    }

    if (n16 > 0) {
        const int16_t *fe = filter + (size_t)left * filterSize;
        const int16_t *fo = filter + (size_t)(left + 1) * filterSize;
        int eff_e = hscale_eff_taps_aarch64(fe, filterSize);
        int eff_o = hscale_eff_taps_aarch64(fo, filterSize);

        if (eff_e <= 3 && eff_o <= 3 && d == 2)
            ff_hscale16to19_3to2_e3_o3_d2_neon_asm(sh, dst + left, n16, src + start, fe, fo);
        else if (filterSize >= 8 && eff_e <= 6 && eff_o <= 6 && d == 1)
            ff_hscale16to19_3to2_e6_o6_d1_neon_asm(sh, dst + left, n16, src + start, fe, fo);
        else
            ff_hscale16to19_3to2_e9_o9_d2_neon_asm(sh, dst + left, n16, src + start, fe, fo);
    }

    for (int x = vec_end; x < dstW; x++) {
        int val = 0;
        const int pos = filterPos[x];
        const int16_t *f = filter + (size_t)x * filterSize;
        for (int j = 0; j < filterSize; j++)
            val += src[pos + j] * f[j];
        dst[x] = FFMIN(val >> sh, (1 << 19) - 1);
    }
}

typedef struct SwsNeonFullXArgs {
    const int16_t  *lumFilter;
    const int16_t **lumSrc;
    const int16_t  *chrFilter;
    const int16_t **chrUSrc;
    const int16_t **chrVSrc;
    const int      *coeffs;
} SwsNeonFullXArgs;

static_assert(offsetof(SwsNeonFullXArgs, lumFilter) == 0,  "SwsNeonFullXArgs offset mismatch");
static_assert(offsetof(SwsNeonFullXArgs, lumSrc)    == 8,  "SwsNeonFullXArgs offset mismatch");
static_assert(offsetof(SwsNeonFullXArgs, chrFilter) == 16, "SwsNeonFullXArgs offset mismatch");
static_assert(offsetof(SwsNeonFullXArgs, chrUSrc)   == 24, "SwsNeonFullXArgs offset mismatch");
static_assert(offsetof(SwsNeonFullXArgs, chrVSrc)   == 32, "SwsNeonFullXArgs offset mismatch");
static_assert(offsetof(SwsNeonFullXArgs, coeffs)    == 40, "SwsNeonFullXArgs offset mismatch");
static_assert(offsetof(SwsInternal, yuv2rgb_y_coeff)   - offsetof(SwsInternal, yuv2rgb_y_offset) == 1 * sizeof(int), "yuv2rgb coeff layout mismatch");
static_assert(offsetof(SwsInternal, yuv2rgb_v2r_coeff) - offsetof(SwsInternal, yuv2rgb_y_offset) == 2 * sizeof(int), "yuv2rgb coeff layout mismatch");
static_assert(offsetof(SwsInternal, yuv2rgb_v2g_coeff) - offsetof(SwsInternal, yuv2rgb_y_offset) == 3 * sizeof(int), "yuv2rgb coeff layout mismatch");
static_assert(offsetof(SwsInternal, yuv2rgb_u2g_coeff) - offsetof(SwsInternal, yuv2rgb_y_offset) == 4 * sizeof(int), "yuv2rgb coeff layout mismatch");
static_assert(offsetof(SwsInternal, yuv2rgb_u2b_coeff) - offsetof(SwsInternal, yuv2rgb_y_offset) == 5 * sizeof(int), "yuv2rgb coeff layout mismatch");

void ff_yuv2p010l1_le_neon(const int16_t *src, uint8_t *dest, int dstW,
                           const uint8_t *dither, int offset);
void ff_yuv2p010lX_le_neon(const int16_t *filter, int filterSize,
                           const int16_t **src, uint8_t *dest, int dstW,
                           const uint8_t *dither, int offset);
void ff_yuv2p010cX_le_neon(enum AVPixelFormat dstFormat, const uint8_t *chrDither,
                           const int16_t *chrFilter, int chrFilterSize,
                           const int16_t **chrUSrc, const int16_t **chrVSrc,
                           uint8_t *dest, int chrDstW);
void ff_yuv2p012l1_le_neon(const int16_t *src, uint8_t *dest, int dstW,
                           const uint8_t *dither, int offset);
void ff_yuv2p012lX_le_neon(const int16_t *filter, int filterSize,
                           const int16_t **src, uint8_t *dest, int dstW,
                           const uint8_t *dither, int offset);
void ff_yuv2p012cX_le_neon(enum AVPixelFormat dstFormat, const uint8_t *chrDither,
                           const int16_t *chrFilter, int chrFilterSize,
                           const int16_t **chrUSrc, const int16_t **chrVSrc,
                           uint8_t *dest, int chrDstW);
void ff_yuv2nv20cX_le_neon(enum AVPixelFormat dstFormat, const uint8_t *chrDither,
                           const int16_t *chrFilter, int chrFilterSize,
                           const int16_t **chrUSrc, const int16_t **chrVSrc,
                           uint8_t *dest, int chrDstW);

#define DECL_PACKED32_NEON(fmt) \
void ff_yuv2##fmt##32_full_X_neon_asm(const SwsNeonFullXArgs *args, \
                                      int lumFilterSize, int chrFilterSize, \
                                      uint8_t *dest, int dstW); \
void ff_yuv2##fmt##32_half_X_neon_asm(const SwsNeonFullXArgs *args, \
                                      int lumFilterSize, int chrFilterSize, \
                                      uint8_t *dest, int pairs4); \
static void yuv2##fmt##32_full_X_neon(SwsInternal *c, const int16_t *lumFilter, \
                                      const int16_t **lumSrc, int lumFilterSize, \
                                      const int16_t *chrFilter, const int16_t **chrUSrc, \
                                      const int16_t **chrVSrc, int chrFilterSize, \
                                      const int16_t **alpSrc, uint8_t *dest, int dstW, int y) \
{ \
    const SwsNeonFullXArgs args = { \
        lumFilter, lumSrc, chrFilter, chrUSrc, chrVSrc, &c->yuv2rgb_y_offset \
    }; \
    ff_yuv2##fmt##32_full_X_neon_asm(&args, lumFilterSize, chrFilterSize, dest, dstW); \
}

DECL_PACKED32_NEON(bgrx)
DECL_PACKED32_NEON(rgbx)
DECL_PACKED32_NEON(xbgr)
DECL_PACKED32_NEON(xrgb)

static void yuv2rgbx32_X_neon(SwsInternal *c, const int16_t *lumFilter,
                              const int16_t **lumSrc, int lumFilterSize,
                              const int16_t *chrFilter, const int16_t **chrUSrc,
                              const int16_t **chrVSrc, int chrFilterSize,
                              const int16_t **alpSrc, uint8_t *_dest, int dstW, int y)
{
    uint32_t *dest = (uint32_t *)_dest;
    const int pairs = (dstW + 1) >> 1;
    const int pairs4 = (dstW >> 1) & ~3;
    int i = 0;

    if (pairs4 > 0 && c->yuv2rgb_half_params[0]) {
        const SwsNeonFullXArgs args = {
            lumFilter, lumSrc, chrFilter, chrUSrc, chrVSrc, c->yuv2rgb_half_params
        };
        switch (c->opts.dst_format) {
        case AV_PIX_FMT_BGRA:
            ff_yuv2bgrx32_half_X_neon_asm(&args, lumFilterSize, chrFilterSize, _dest, pairs4);
            i = pairs4;
            break;
        case AV_PIX_FMT_RGBA:
            ff_yuv2rgbx32_half_X_neon_asm(&args, lumFilterSize, chrFilterSize, _dest, pairs4);
            i = pairs4;
            break;
        case AV_PIX_FMT_ABGR:
            ff_yuv2xbgr32_half_X_neon_asm(&args, lumFilterSize, chrFilterSize, _dest, pairs4);
            i = pairs4;
            break;
        case AV_PIX_FMT_ARGB:
            ff_yuv2xrgb32_half_X_neon_asm(&args, lumFilterSize, chrFilterSize, _dest, pairs4);
            i = pairs4;
            break;
        default:
            break;
        }
    }

    for (; i < pairs; i++) {
        int Y1 = 1 << 18, Y2 = 1 << 18, U = 1 << 18, V = 1 << 18;
        const uint32_t *r, *g, *b;
        for (int j = 0; j < lumFilterSize; j++) {
            Y1 += lumSrc[j][i * 2 + 0] * (unsigned)lumFilter[j];
            Y2 += lumSrc[j][i * 2 + 1] * (unsigned)lumFilter[j];
        }
        for (int j = 0; j < chrFilterSize; j++) {
            U += chrUSrc[j][i] * (unsigned)chrFilter[j];
            V += chrVSrc[j][i] * (unsigned)chrFilter[j];
        }
        Y1 >>= 19; Y2 >>= 19; U >>= 19; V >>= 19;
        r = (const uint32_t *)c->table_rV[V + YUVRGB_TABLE_HEADROOM];
        g = (const uint32_t *)(c->table_gU[U + YUVRGB_TABLE_HEADROOM] +
                               c->table_gV[V + YUVRGB_TABLE_HEADROOM]);
        b = (const uint32_t *)c->table_bU[U + YUVRGB_TABLE_HEADROOM];
        dest[i * 2 + 0] = r[Y1] + g[Y1] + b[Y1];
        if (i * 2 + 1 < dstW)
            dest[i * 2 + 1] = r[Y2] + g[Y2] + b[Y2];
    }
}

static void ff_hscale16to15_4_neon(SwsInternal *c, int16_t *_dst, int dstW,
                      const uint8_t *_src, const int16_t *filter,
                      const int32_t *filterPos, int filterSize)
{
    const AVPixFmtDescriptor *desc = av_pix_fmt_desc_get(c->opts.src_format);
    int sh              = desc->comp[0].depth - 1;

    if (sh<15) {
        sh = isAnyRGB(c->opts.src_format) || c->opts.src_format==AV_PIX_FMT_PAL8 ? 13 : (desc->comp[0].depth - 1);
    } else if (desc->flags & AV_PIX_FMT_FLAG_FLOAT) { /* float input are process like uint 16bpc */
        sh = 16 - 1;
    }
    ff_hscale16to15_4_neon_asm(sh, _dst, dstW, _src, filter, filterPos, filterSize);

}

static void ff_hscale16to15_X8_neon(SwsInternal *c, int16_t *_dst, int dstW,
                      const uint8_t *_src, const int16_t *filter,
                      const int32_t *filterPos, int filterSize)
{
    const AVPixFmtDescriptor *desc = av_pix_fmt_desc_get(c->opts.src_format);
    int sh              = desc->comp[0].depth - 1;

    if (sh<15) {
        sh = isAnyRGB(c->opts.src_format) || c->opts.src_format==AV_PIX_FMT_PAL8 ? 13 : (desc->comp[0].depth - 1);
    } else if (desc->flags & AV_PIX_FMT_FLAG_FLOAT) { /* float input are process like uint 16bpc */
        sh = 16 - 1;
    }
    ff_hscale16to15_X8_neon_asm(sh, _dst, dstW, _src, filter, filterPos, filterSize);

}

static void ff_hscale16to15_X4_neon(SwsInternal *c, int16_t *_dst, int dstW,
                      const uint8_t *_src, const int16_t *filter,
                      const int32_t *filterPos, int filterSize)
{
    const AVPixFmtDescriptor *desc = av_pix_fmt_desc_get(c->opts.src_format);
    int sh              = desc->comp[0].depth - 1;

    if (sh<15) {
        sh = isAnyRGB(c->opts.src_format) || c->opts.src_format==AV_PIX_FMT_PAL8 ? 13 : (desc->comp[0].depth - 1);
    } else if (desc->flags & AV_PIX_FMT_FLAG_FLOAT) { /* float input are process like uint 16bpc */
        sh = 16 - 1;
    }
    ff_hscale16to15_X4_neon_asm(sh, _dst, dstW, _src, filter, filterPos, filterSize);
}

static void ff_hscale16to19_4_neon(SwsInternal *c, int16_t *_dst, int dstW,
                           const uint8_t *_src, const int16_t *filter,
                           const int32_t *filterPos, int filterSize)
{
    const AVPixFmtDescriptor *desc = av_pix_fmt_desc_get(c->opts.src_format);
    int bits            = desc->comp[0].depth - 1;
    int sh              = bits - 4;

    if ((isAnyRGB(c->opts.src_format) || c->opts.src_format==AV_PIX_FMT_PAL8) && desc->comp[0].depth<16) {
        sh = 9;
    } else if (desc->flags & AV_PIX_FMT_FLAG_FLOAT) { /* float input are process like uint 16bpc */
        sh = 16 - 1 - 4;
    }

    ff_hscale16to19_4_neon_asm(sh, _dst, dstW, _src, filter, filterPos, filterSize);

}

static void ff_hscale16to19_X8_neon(SwsInternal *c, int16_t *_dst, int dstW,
                           const uint8_t *_src, const int16_t *filter,
                           const int32_t *filterPos, int filterSize)
{
    const AVPixFmtDescriptor *desc = av_pix_fmt_desc_get(c->opts.src_format);
    int bits            = desc->comp[0].depth - 1;
    int sh              = bits - 4;

    if ((isAnyRGB(c->opts.src_format) || c->opts.src_format==AV_PIX_FMT_PAL8) && desc->comp[0].depth<16) {
        sh = 9;
    } else if (desc->flags & AV_PIX_FMT_FLAG_FLOAT) { /* float input are process like uint 16bpc */
        sh = 16 - 1 - 4;
    }

    ff_hscale16to19_X8_neon_asm(sh, _dst, dstW, _src, filter, filterPos, filterSize);

}

static void ff_hscale16to19_X4_neon(SwsInternal *c, int16_t *_dst, int dstW,
                           const uint8_t *_src, const int16_t *filter,
                           const int32_t *filterPos, int filterSize)
{
    const AVPixFmtDescriptor *desc = av_pix_fmt_desc_get(c->opts.src_format);
    int bits            = desc->comp[0].depth - 1;
    int sh              = bits - 4;

    if ((isAnyRGB(c->opts.src_format) || c->opts.src_format==AV_PIX_FMT_PAL8) && desc->comp[0].depth<16) {
        sh = 9;
    } else if (desc->flags & AV_PIX_FMT_FLAG_FLOAT) { /* float input are process like uint 16bpc */
        sh = 16 - 1 - 4;
    }

    ff_hscale16to19_X4_neon_asm(sh, _dst, dstW, _src, filter, filterPos, filterSize);

}

#define SCALE_FUNC(filter_n, from_bpc, to_bpc, opt) \
void ff_hscale ## from_bpc ## to ## to_bpc ## _ ## filter_n ## _ ## opt( \
                                                SwsInternal *c, int16_t *data, \
                                                int dstW, const uint8_t *src, \
                                                const int16_t *filter, \
                                                const int32_t *filterPos, int filterSize)
#define SCALE_FUNCS(filter_n, opt) \
    SCALE_FUNC(filter_n, 8, 15, opt); \
    SCALE_FUNC(filter_n, 8, 19, opt);
#define ALL_SCALE_FUNCS(opt) \
    SCALE_FUNCS(4, opt); \
    SCALE_FUNCS(X8, opt); \
    SCALE_FUNCS(X4, opt)

ALL_SCALE_FUNCS(neon);

void ff_yuv2plane1_10_neon(const int16_t *src, uint16_t *dest, int dstW,
                           int big_endian, int output_bits);
void ff_yuv2planeX_10_neon(const int16_t *filter, int filterSize,
                           const int16_t **src, uint16_t *dest, int dstW,
                           int big_endian, int output_bits);
void ff_yuv2plane1_16_neon(const int32_t *src, uint16_t *dest, int dstW,
                           int big_endian);
void ff_yuv2planeX_16_neon(const int16_t *filter, int filterSize,
                           const int32_t **src, uint16_t *dest, int dstW,
                           int big_endian);
void ff_yuv2nv12cX_16_neon(int big_endian, const int16_t *chrFilter,
                           int chrFilterSize, const int32_t **chrUSrc,
                           const int32_t **chrVSrc, uint16_t *dest,
                           int chrDstW);

#define yuv2NBPS(bits, BE_LE, is_be, template_size, typeX_t)                                    \
static void yuv2plane1_ ## bits ## BE_LE ## _neon(const int16_t *src, uint8_t *dest, int dstW,  \
                                                  const uint8_t *dither, int offset)            \
{                                                                                               \
    ff_yuv2plane1_ ## template_size ## _neon((const typeX_t *) src,                             \
                                             (uint16_t *) dest, dstW,                           \
                                             is_be ^ HAVE_BIGENDIAN, bits);                     \
}                                                                                               \
static void yuv2planeX_ ## bits ## BE_LE ## _neon(const int16_t *filter, int filterSize,        \
                                                  const int16_t **src, uint8_t *dest, int dstW, \
                                                  const uint8_t *dither, int offset)            \
{                                                                                               \
    ff_yuv2planeX_ ## template_size ## _neon(filter,                                            \
                                             filterSize, (const typeX_t **) src,                \
                                             (uint16_t *) dest, dstW,                           \
                                             is_be ^ HAVE_BIGENDIAN, bits);                     \
}

yuv2NBPS( 9, BE, 1, 10, int16_t)
yuv2NBPS( 9, LE, 0, 10, int16_t)
yuv2NBPS(10, BE, 1, 10, int16_t)
yuv2NBPS(10, LE, 0, 10, int16_t)
yuv2NBPS(12, BE, 1, 10, int16_t)
yuv2NBPS(12, LE, 0, 10, int16_t)
yuv2NBPS(14, BE, 1, 10, int16_t)
yuv2NBPS(14, LE, 0, 10, int16_t)

#define yuv2_16BPS(BE_LE, is_be)                                                                \
static void yuv2plane1_16 ## BE_LE ## _neon(const int16_t *src, uint8_t *dest, int dstW,        \
                                            const uint8_t *dither, int offset)                  \
{                                                                                               \
    ff_yuv2plane1_16_neon((const int32_t *) src, (uint16_t *) dest, dstW,                       \
                          is_be ^ HAVE_BIGENDIAN);                                              \
}                                                                                               \
static void yuv2planeX_16 ## BE_LE ## _neon(const int16_t *filter, int filterSize,              \
                                            const int16_t **src, uint8_t *dest, int dstW,       \
                                            const uint8_t *dither, int offset)                  \
{                                                                                               \
    ff_yuv2planeX_16_neon(filter, filterSize, (const int32_t **) src,                           \
                          (uint16_t *) dest, dstW, is_be ^ HAVE_BIGENDIAN);                     \
}                                                                                               \
static void yuv2nv12cX_16 ## BE_LE ## _neon(enum AVPixelFormat dstFormat,                       \
                                            const uint8_t *chrDither,                           \
                                            const int16_t *chrFilter, int chrFilterSize,        \
                                            const int16_t **chrUSrc, const int16_t **chrVSrc,   \
                                            uint8_t *dest, int chrDstW)                         \
{                                                                                               \
    ff_yuv2nv12cX_16_neon(is_be ^ HAVE_BIGENDIAN, chrFilter, chrFilterSize,                     \
                          (const int32_t **) chrUSrc, (const int32_t **) chrVSrc,               \
                          (uint16_t *) dest, chrDstW);                                          \
}

yuv2_16BPS(BE, 1)
yuv2_16BPS(LE, 0)

void ff_yuv2planeX_8_neon(const int16_t *filter, int filterSize,
                          const int16_t **src, uint8_t *dest, int dstW,
                          const uint8_t *dither, int offset);
void ff_yuv2plane1_8_neon(
        const int16_t *src,
        uint8_t *dest,
        int dstW,
        const uint8_t *dither,
        int offset);

void ff_yuv2nv12cX_neon_asm(int isSwapped, const uint8_t *chrDither,
                            const int16_t *chrFilter, int chrFilterSize,
                            const int16_t **chrUSrc, const int16_t **chrVSrc,
                            uint8_t *dest, int chrDstW);

static void ff_yuv2nv12cX_neon(enum AVPixelFormat dstFormat, const uint8_t *chrDither,
                               const int16_t *chrFilter, int chrFilterSize,
                               const int16_t **chrUSrc, const int16_t **chrVSrc,
                               uint8_t *dest, int chrDstW)
{
    if (!isSwappedChroma(dstFormat)) {
        ff_yuv2nv12cX_neon_asm(1, chrDither, chrFilter, chrFilterSize,
                               chrUSrc, chrVSrc, dest, chrDstW);
    } else {
        ff_yuv2nv12cX_neon_asm(0, chrDither, chrFilter, chrFilterSize,
                               chrUSrc, chrVSrc, dest, chrDstW);
    }
}

#define ASSIGN_SCALE_FUNC2(hscalefn, filtersize, opt) do {              \
    if (c->srcBpc == 8) {                                               \
        if(c->dstBpc <= 14) {                                           \
            hscalefn =                                                  \
                ff_hscale8to15_ ## filtersize ## _ ## opt;              \
        } else                                                          \
            hscalefn =                                                  \
                ff_hscale8to19_ ## filtersize ## _ ## opt;              \
    } else {                                                            \
        if (c->dstBpc <= 14)                                            \
            hscalefn =                                                  \
                ff_hscale16to15_ ## filtersize ## _ ## opt;             \
        else                                                            \
            hscalefn =                                                  \
                ff_hscale16to19_ ## filtersize ## _ ## opt;             \
    }                                                                   \
} while (0)

#define ASSIGN_SCALE_FUNC(hscalefn, filtersize, opt) do {               \
    if (filtersize == 4)                                                \
        ASSIGN_SCALE_FUNC2(hscalefn, 4, opt);                           \
    else if (filtersize % 8 == 0)                                       \
        ASSIGN_SCALE_FUNC2(hscalefn, X8, opt);                          \
    else if (filtersize % 4 == 0 && filtersize % 8 != 0)                \
        ASSIGN_SCALE_FUNC2(hscalefn, X4, opt);                          \
} while (0)

#define ASSIGN_VSCALE_FUNC(vscalefn, opt)                               \
    switch (c->dstBpc) {                                                \
    case 8: vscalefn = ff_yuv2plane1_8_  ## opt;  break;                \
    default: break;                                                     \
    }

#define NEON_INPUT(name) \
void ff_##name##ToY_neon(uint8_t *dst, const uint8_t *src, const uint8_t *, \
                        const uint8_t *, int w, uint32_t *coeffs, void *); \
void ff_##name##ToUV_neon(uint8_t *, uint8_t *, const uint8_t *, \
                         const uint8_t *, const uint8_t *, int w, \
                         uint32_t *coeffs, void *); \
void ff_##name##ToUV_half_neon(uint8_t *, uint8_t *, const uint8_t *, \
                              const uint8_t *, const uint8_t *, int w, \
                              uint32_t *coeffs, void *)
#define NEON_INPUT_DOTPROD(name) \
void ff_##name##ToY_neon_dotprod(uint8_t *dst, const uint8_t *src, const uint8_t *, \
                                 const uint8_t *, int w, uint32_t *coeffs, void *);

NEON_INPUT(abgr32);
NEON_INPUT(argb32);
NEON_INPUT(bgr24);
NEON_INPUT(bgra32);
NEON_INPUT(rgb24);
NEON_INPUT(rgba32);
NEON_INPUT_DOTPROD(bgra32);
NEON_INPUT_DOTPROD(rgba32);

void ff_p010LEToY_neon(uint8_t *dst, const uint8_t *src, const uint8_t *,
                       const uint8_t *, int w, uint32_t *coeffs, void *);
void ff_p012LEToY_neon(uint8_t *dst, const uint8_t *src, const uint8_t *,
                       const uint8_t *, int w, uint32_t *coeffs, void *);
void ff_p010LEToUV_neon(uint8_t *, uint8_t *, const uint8_t *,
                        const uint8_t *, const uint8_t *, int w,
                        uint32_t *coeffs, void *);
void ff_p012LEToUV_neon(uint8_t *, uint8_t *, const uint8_t *,
                        const uint8_t *, const uint8_t *, int w,
                        uint32_t *coeffs, void *);
void ff_p016LEToUV_neon(uint8_t *, uint8_t *, const uint8_t *,
                        const uint8_t *, const uint8_t *, int w,
                        uint32_t *coeffs, void *);

void ff_lumRangeFromJpeg8_neon(int16_t *dst, int width,
                               uint32_t coeff, int64_t offset);
void ff_chrRangeFromJpeg8_neon(int16_t *dstU, int16_t *dstV, int width,
                               uint32_t coeff, int64_t offset);
void ff_lumRangeToJpeg8_neon(int16_t *dst, int width,
                             uint32_t coeff, int64_t offset);
void ff_chrRangeToJpeg8_neon(int16_t *dstU, int16_t *dstV, int width,
                             uint32_t coeff, int64_t offset);
void ff_lumRangeFromJpeg16_neon(int16_t *dst, int width,
                                uint32_t coeff, int64_t offset);
void ff_chrRangeFromJpeg16_neon(int16_t *dstU, int16_t *dstV, int width,
                                uint32_t coeff, int64_t offset);
void ff_lumRangeToJpeg16_neon(int16_t *dst, int width,
                              uint32_t coeff, int64_t offset);
void ff_chrRangeToJpeg16_neon(int16_t *dstU, int16_t *dstV, int width,
                              uint32_t coeff, int64_t offset);

av_cold void ff_sws_init_range_convert_aarch64(SwsInternal *c)
{
    int cpu_flags = av_get_cpu_flags();

    if (have_neon(cpu_flags)) {
        if (c->dstBpc <= 14) {
            if (c->opts.src_range) {
                c->lumConvertRange = ff_lumRangeFromJpeg8_neon;
                c->chrConvertRange = ff_chrRangeFromJpeg8_neon;
            } else {
                c->lumConvertRange = ff_lumRangeToJpeg8_neon;
                c->chrConvertRange = ff_chrRangeToJpeg8_neon;
            }
        } else {
            if (c->opts.src_range) {
                c->lumConvertRange = ff_lumRangeFromJpeg16_neon;
                c->chrConvertRange = ff_chrRangeFromJpeg16_neon;
            } else {
                c->lumConvertRange = ff_lumRangeToJpeg16_neon;
                c->chrConvertRange = ff_chrRangeToJpeg16_neon;
            }
        }
    }
}

av_cold void ff_sws_init_xyzdsp_aarch64(SwsInternal *c)
{
    int cpu_flags = av_get_cpu_flags();

    if (have_neon(cpu_flags)) {
        if (!isBE(c->opts.src_format)) {
            c->xyz12Torgb48 = xyz12Torgb48le_neon;
        }
    }
}

av_cold void ff_sws_init_swscale_aarch64(SwsInternal *c)
{
    int cpu_flags = av_get_cpu_flags();
    enum AVPixelFormat dstFormat = c->opts.dst_format;
    const AVPixFmtDescriptor *desc = av_pix_fmt_desc_get(dstFormat);

    if (have_neon(cpu_flags)) {
        ASSIGN_SCALE_FUNC(c->hyScale, c->hLumFilterSize, neon);
        ASSIGN_SCALE_FUNC(c->hcScale, c->hChrFilterSize, neon);
        if (!HAVE_BIGENDIAN && c->dstBpc <= 14 && c->srcBpc >= 9 && c->srcBpc <= 14 &&
            !isAnyRGB(c->opts.src_format) && c->opts.src_format != AV_PIX_FMT_PAL8) {
            if (c->hLumFilterSize == 4)
                c->hyScale = ff_hscale14to15_4_neon;
            else if (c->hLumFilterSize % 8 == 0)
                c->hyScale = ff_hscale14to15_X8_neon;
            else if (c->hLumFilterSize % 4 == 0)
                c->hyScale = ff_hscale14to15_X4_neon;

            if (c->hChrFilterSize == 4)
                c->hcScale = ff_hscale14to15_4_neon;
            else if (c->hChrFilterSize % 8 == 0)
                c->hcScale = ff_hscale14to15_X8_neon;
            else if (c->hChrFilterSize % 4 == 0)
                c->hcScale = ff_hscale14to15_X4_neon;

            if (is_hscale_identity_filter_aarch64(c->hLumFilter, c->hLumFilterPos,
                                                  c->hLumFilterSize, c->opts.dst_w, c->opts.src_w))
                c->hyScale = ff_hscale10to15_1_id_neon;
            else if ((c->hLumFilterSize == 4 || c->hLumFilterSize == 8 || c->hLumFilterSize == 12) &&
                     is_hscale_half_const_filter_aarch64(c->hLumFilter, c->hLumFilterPos,
                                                         c->hLumFilterSize, c->opts.dst_w, c->opts.src_w))
                c->hyScale = hscale10to15_half_const_neon_common;
            else if (is_hscale_3to2_const_filter_aarch64(c->hLumFilter, c->hLumFilterPos,
                                                         c->hLumFilterSize, c->opts.dst_w, c->opts.src_w, 0))
                c->hyScale = hscale10to15_3to2_const_neon_common;

            if (is_hscale_identity_filter_aarch64(c->hChrFilter, c->hChrFilterPos,
                                                  c->hChrFilterSize, c->chrDstW, c->chrSrcW))
                c->hcScale = ff_hscale10to15_1_id_neon;
            else if ((c->hChrFilterSize == 4 || c->hChrFilterSize == 8 || c->hChrFilterSize == 12) &&
                     is_hscale_half_const_filter_aarch64(c->hChrFilter, c->hChrFilterPos,
                                                         c->hChrFilterSize, c->chrDstW, c->chrSrcW))
                c->hcScale = hscale10to15_half_const_neon_common;
            else if (is_hscale_3to2_const_filter_aarch64(c->hChrFilter, c->hChrFilterPos,
                                                         c->hChrFilterSize, c->chrDstW, c->chrSrcW, 0))
                c->hcScale = hscale10to15_3to2_const_neon_common;
        } else if (!HAVE_BIGENDIAN && c->dstBpc > 14 && c->srcBpc >= 9 &&
                   !isAnyRGB(c->opts.src_format) && c->opts.src_format != AV_PIX_FMT_PAL8 &&
                   !(av_pix_fmt_desc_get(c->opts.src_format)->flags & AV_PIX_FMT_FLAG_FLOAT)) {
            if (is_hscale_identity_filter_aarch64(c->hLumFilter, c->hLumFilterPos,
                                                  c->hLumFilterSize, c->opts.dst_w, c->opts.src_w))
                c->hyScale = ff_hscale16to19_1_id_neon;
            else if ((c->hLumFilterSize == 4 || c->hLumFilterSize == 8 || c->hLumFilterSize == 12) &&
                     is_hscale_half_const_filter_aarch64(c->hLumFilter, c->hLumFilterPos,
                                                         c->hLumFilterSize, c->opts.dst_w, c->opts.src_w))
                c->hyScale = hscale16to19_half_const_neon_common;
            else if (is_hscale_3to2_const_filter_aarch64(c->hLumFilter, c->hLumFilterPos,
                                                         c->hLumFilterSize, c->opts.dst_w, c->opts.src_w, 1))
                c->hyScale = hscale16to19_3to2_const_neon_common;

            if (is_hscale_identity_filter_aarch64(c->hChrFilter, c->hChrFilterPos,
                                                  c->hChrFilterSize, c->chrDstW, c->chrSrcW))
                c->hcScale = ff_hscale16to19_1_id_neon;
            else if ((c->hChrFilterSize == 4 || c->hChrFilterSize == 8 || c->hChrFilterSize == 12) &&
                     is_hscale_half_const_filter_aarch64(c->hChrFilter, c->hChrFilterPos,
                                                         c->hChrFilterSize, c->chrDstW, c->chrSrcW))
                c->hcScale = hscale16to19_half_const_neon_common;
            else if (is_hscale_3to2_const_filter_aarch64(c->hChrFilter, c->hChrFilterPos,
                                                         c->hChrFilterSize, c->chrDstW, c->chrSrcW, 1))
                c->hcScale = hscale16to19_3to2_const_neon_common;
        }
        ASSIGN_VSCALE_FUNC(c->yuv2plane1, neon);
        if (c->dstBpc == 8) {
            c->yuv2planeX = ff_yuv2planeX_8_neon;
            if (isSemiPlanarYUV(dstFormat) && !isDataInHighBits(dstFormat))
                c->yuv2nv12cX = ff_yuv2nv12cX_neon;
        }

        if (!HAVE_BIGENDIAN && isSemiPlanarYUV(dstFormat) && isDataInHighBits(dstFormat) &&
            !isBE(dstFormat)) {
            if (desc->comp[0].depth == 10) {
                c->yuv2plane1 = ff_yuv2p010l1_le_neon;
                c->yuv2planeX = ff_yuv2p010lX_le_neon;
                c->yuv2nv12cX = ff_yuv2p010cX_le_neon;
            } else if (desc->comp[0].depth == 12) {
                c->yuv2plane1 = ff_yuv2p012l1_le_neon;
                c->yuv2planeX = ff_yuv2p012lX_le_neon;
                c->yuv2nv12cX = ff_yuv2p012cX_le_neon;
            }
        } else if (!HAVE_BIGENDIAN && isSemiPlanarYUV(dstFormat) && isNBPS(dstFormat) &&
                   !isDataInHighBits(dstFormat) && !isBE(dstFormat) && desc->comp[0].depth == 10) {
            c->yuv2plane1 = yuv2plane1_10LE_neon;
            c->yuv2planeX = yuv2planeX_10LE_neon;
            c->yuv2nv12cX = ff_yuv2nv20cX_le_neon;
        }

        if (!HAVE_BIGENDIAN && !c->needAlpha) {
            if (c->opts.flags & SWS_FULL_CHR_H_INT) {
                switch (dstFormat) {
                case AV_PIX_FMT_BGRA: c->yuv2packedX = yuv2bgrx32_full_X_neon; break;
                case AV_PIX_FMT_RGBA: c->yuv2packedX = yuv2rgbx32_full_X_neon; break;
                case AV_PIX_FMT_ABGR: c->yuv2packedX = yuv2xbgr32_full_X_neon; break;
                case AV_PIX_FMT_ARGB: c->yuv2packedX = yuv2xrgb32_full_X_neon; break;
                default: break;
                }
            } else {
                switch (dstFormat) {
                case AV_PIX_FMT_BGRA:
                case AV_PIX_FMT_RGBA:
                case AV_PIX_FMT_ABGR:
                case AV_PIX_FMT_ARGB:
                    c->yuv2packedX = yuv2rgbx32_X_neon;
                    break;
                default:
                    break;
                }
            }
        }

        if (is16BPS(dstFormat) && !isFloat(dstFormat)) {
            c->yuv2plane1 = isBE(dstFormat) ? yuv2plane1_16BE_neon : yuv2plane1_16LE_neon;
            c->yuv2planeX = isBE(dstFormat) ? yuv2planeX_16BE_neon : yuv2planeX_16LE_neon;
            if (isSemiPlanarYUV(dstFormat))
                c->yuv2nv12cX = isBE(dstFormat) ? yuv2nv12cX_16BE_neon : yuv2nv12cX_16LE_neon;
        } else if (!HAVE_BIGENDIAN && isDataInHighBits(dstFormat) && isNBPS(dstFormat) &&
                   !isSemiPlanarYUV(dstFormat) && !isBE(dstFormat)) {
            if (desc->comp[0].depth == 10) {
                c->yuv2plane1 = ff_yuv2p010l1_le_neon;
                c->yuv2planeX = ff_yuv2p010lX_le_neon;
            } else if (desc->comp[0].depth == 12) {
                c->yuv2plane1 = ff_yuv2p012l1_le_neon;
                c->yuv2planeX = ff_yuv2p012lX_le_neon;
            }
        } else if (isNBPS(dstFormat) && !isSemiPlanarYUV(dstFormat) && !isDataInHighBits(dstFormat)) {
            if (desc->comp[0].depth == 9) {
                c->yuv2plane1 = isBE(dstFormat) ? yuv2plane1_9BE_neon  : yuv2plane1_9LE_neon;
                c->yuv2planeX = isBE(dstFormat) ? yuv2planeX_9BE_neon  : yuv2planeX_9LE_neon;
            } else if (desc->comp[0].depth == 10) {
                c->yuv2plane1 = isBE(dstFormat) ? yuv2plane1_10BE_neon : yuv2plane1_10LE_neon;
                c->yuv2planeX = isBE(dstFormat) ? yuv2planeX_10BE_neon : yuv2planeX_10LE_neon;
            } else if (desc->comp[0].depth == 12) {
                c->yuv2plane1 = isBE(dstFormat) ? yuv2plane1_12BE_neon : yuv2plane1_12LE_neon;
                c->yuv2planeX = isBE(dstFormat) ? yuv2planeX_12BE_neon : yuv2planeX_12LE_neon;
            } else if (desc->comp[0].depth == 14) {
                c->yuv2plane1 = isBE(dstFormat) ? yuv2plane1_14BE_neon : yuv2plane1_14LE_neon;
                c->yuv2planeX = isBE(dstFormat) ? yuv2planeX_14BE_neon : yuv2planeX_14LE_neon;
            } else
                av_assert0(0);
        }
        switch (c->opts.src_format) {
        case AV_PIX_FMT_ABGR:
            c->lumToYV12 = ff_abgr32ToY_neon;
            if (c->chrSrcHSubSample)
                c->chrToYV12 = ff_abgr32ToUV_half_neon;
            else
                c->chrToYV12 = ff_abgr32ToUV_neon;
            break;

        case AV_PIX_FMT_ARGB:
            c->lumToYV12 = ff_argb32ToY_neon;
            if (c->chrSrcHSubSample)
                c->chrToYV12 = ff_argb32ToUV_half_neon;
            else
                c->chrToYV12 = ff_argb32ToUV_neon;
            break;
        case AV_PIX_FMT_BGR24:
            c->lumToYV12 = ff_bgr24ToY_neon;
            if (c->chrSrcHSubSample)
                c->chrToYV12 = ff_bgr24ToUV_half_neon;
            else
                c->chrToYV12 = ff_bgr24ToUV_neon;
            break;
        case AV_PIX_FMT_BGRA:
            c->lumToYV12 = ff_bgra32ToY_neon;
#if HAVE_DOTPROD
            if (have_dotprod(cpu_flags)) {
                c->lumToYV12 = ff_bgra32ToY_neon_dotprod;
            }
#endif
            if (c->chrSrcHSubSample)
                c->chrToYV12 = ff_bgra32ToUV_half_neon;
            else
                c->chrToYV12 = ff_bgra32ToUV_neon;
            break;
        case AV_PIX_FMT_RGB24:
            c->lumToYV12 = ff_rgb24ToY_neon;
            if (c->chrSrcHSubSample)
                c->chrToYV12 = ff_rgb24ToUV_half_neon;
            else
                c->chrToYV12 = ff_rgb24ToUV_neon;
            break;
        case AV_PIX_FMT_RGBA:
            c->lumToYV12 = ff_rgba32ToY_neon;
#if HAVE_DOTPROD
            if (have_dotprod(cpu_flags)) {
                c->lumToYV12 = ff_rgba32ToY_neon_dotprod;
            }
#endif
            if (c->chrSrcHSubSample)
                c->chrToYV12 = ff_rgba32ToUV_half_neon;
            else
                c->chrToYV12 = ff_rgba32ToUV_neon;
            break;
        case AV_PIX_FMT_P010LE:
            c->lumToYV12 = ff_p010LEToY_neon;
            c->chrToYV12 = ff_p010LEToUV_neon;
            break;
        case AV_PIX_FMT_P012LE:
            c->lumToYV12 = ff_p012LEToY_neon;
            c->chrToYV12 = ff_p012LEToUV_neon;
            break;
        case AV_PIX_FMT_P016LE:
            c->chrToYV12 = ff_p016LEToUV_neon;
            break;
        default:
            break;
        }
    }
}
