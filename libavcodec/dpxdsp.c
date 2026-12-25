/*
 * DPX (.dpx) image DSP functions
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

#include <stdint.h>

#include "config.h"
#include "libavutil/attributes.h"
#include "libavutil/intreadwrite.h"
#include "dpxdsp.h"

static av_always_inline void unpack_10bit_rgb_c(uint16_t *dst_g, uint16_t *dst_b,
                                                uint16_t *dst_r, const uint8_t *src,
                                                int width, int packing, int be)
{
    if (packing == 1) {
        for (int x = 0; x < width; x++) {
            uint32_t w = be ? AV_RB32(src + 4 * x) : AV_RL32(src + 4 * x);
            dst_r[x] = (w >> 22) & 0x3FF;
            dst_g[x] = (w >> 12) & 0x3FF;
            dst_b[x] = (w >>  2) & 0x3FF;
        }
    } else {
        for (int x = 0; x < width; x++) {
            uint32_t w = be ? AV_RB32(src + 4 * x) : AV_RL32(src + 4 * x);
            dst_r[x] = (w >> 20) & 0x3FF;
            dst_g[x] = (w >> 10) & 0x3FF;
            dst_b[x] = (w & 0x3FF) | (w >> 30);
        }
    }
}

static void unpack_10bit_rgb_be_c(uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
                                  const uint8_t *src, int width, int packing)
{
    unpack_10bit_rgb_c(dst_g, dst_b, dst_r, src, width, packing, 1);
}

static void unpack_10bit_rgb_le_c(uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
                                  const uint8_t *src, int width, int packing)
{
    unpack_10bit_rgb_c(dst_g, dst_b, dst_r, src, width, packing, 0);
}

static av_always_inline void unpack_10bit_gray_c(uint16_t *dst, const uint8_t *src,
                                                 int width, int packing, int be)
{
    const int shift = (packing == 1) ? 2 : 0;
    int x = 0;
    for (; x + 2 < width; x += 3, src += 4) {
        uint32_t w = be ? AV_RB32(src) : AV_RL32(src);
        dst[x + 0] = (w >> shift) & 0x3FF;
        dst[x + 1] = (w >> (10 + shift)) & 0x3FF;
        dst[x + 2] = (w >> (20 + shift)) & 0x3FF;
    }
    if (x < width) {
        uint32_t w = be ? AV_RB32(src) : AV_RL32(src);
        dst[x] = (w >> shift) & 0x3FF;
        if (x + 1 < width)
            dst[x + 1] = (w >> (10 + shift)) & 0x3FF;
    }
}

static void unpack_10bit_gray_be_c(uint16_t *dst, const uint8_t *src,
                                   int width, int packing)
{
    unpack_10bit_gray_c(dst, src, width, packing, 1);
}

static void unpack_10bit_gray_le_c(uint16_t *dst, const uint8_t *src,
                                   int width, int packing)
{
    unpack_10bit_gray_c(dst, src, width, packing, 0);
}

static av_always_inline void unpack_word_10(uint32_t w, int packing,
                                            uint16_t *s0, uint16_t *s1, uint16_t *s2)
{
    if (packing == 1) {
        *s0 = (w >> 22) & 0x3FF;
        *s1 = (w >> 12) & 0x3FF;
        *s2 = (w >>  2) & 0x3FF;
    } else {
        *s0 = (w >> 20) & 0x3FF;
        *s1 = (w >> 10) & 0x3FF;
        *s2 = (w & 0x3FF) | (w >> 30);
    }
}

static av_always_inline void unpack_10bit_rgba_c(uint16_t *const dst[4],
                                                 const uint8_t *src,
                                                 int width, int packing, int be)
{
    uint16_t *dst_g = dst[0];
    uint16_t *dst_b = dst[1];
    uint16_t *dst_r = dst[2];
    uint16_t *dst_a = dst[3];
    int x = 0;

    for (; x + 2 < width; x += 3, src += 16) {
        uint32_t w0 = be ? AV_RB32(src +  0) : AV_RL32(src +  0);
        uint32_t w1 = be ? AV_RB32(src +  4) : AV_RL32(src +  4);
        uint32_t w2 = be ? AV_RB32(src +  8) : AV_RL32(src +  8);
        uint32_t w3 = be ? AV_RB32(src + 12) : AV_RL32(src + 12);
        uint16_t a, b, c;

        unpack_word_10(w0, packing, &a, &b, &c);
        dst_r[x + 0] = a; dst_g[x + 0] = b; dst_b[x + 0] = c;

        unpack_word_10(w1, packing, &a, &b, &c);
        dst_a[x + 0] = a; dst_r[x + 1] = b; dst_g[x + 1] = c;

        unpack_word_10(w2, packing, &a, &b, &c);
        dst_b[x + 1] = a; dst_a[x + 1] = b; dst_r[x + 2] = c;

        unpack_word_10(w3, packing, &a, &b, &c);
        dst_g[x + 2] = a; dst_b[x + 2] = b; dst_a[x + 2] = c;
    }

    if (x < width) {
        uint32_t w0 = be ? AV_RB32(src + 0) : AV_RL32(src + 0);
        uint32_t w1 = be ? AV_RB32(src + 4) : AV_RL32(src + 4);
        uint16_t a, b, c;

        unpack_word_10(w0, packing, &a, &b, &c);
        dst_r[x] = a; dst_g[x] = b; dst_b[x] = c;

        unpack_word_10(w1, packing, &a, &b, &c);
        dst_a[x] = a;

        if (x + 1 < width) {
            uint32_t w2 = be ? AV_RB32(src + 8) : AV_RL32(src + 8);
            dst_r[x + 1] = b; dst_g[x + 1] = c;
            unpack_word_10(w2, packing, &a, &b, &c);
            dst_b[x + 1] = a; dst_a[x + 1] = b;
        }
    }
}

static void unpack_10bit_rgba_be_c(uint16_t *const dst[4], const uint8_t *src,
                                   int width, int packing)
{
    unpack_10bit_rgba_c(dst, src, width, packing, 1);
}

static void unpack_10bit_rgba_le_c(uint16_t *const dst[4], const uint8_t *src,
                                   int width, int packing)
{
    unpack_10bit_rgba_c(dst, src, width, packing, 0);
}

static av_always_inline void unpack_12bit_rgb_padded_c(uint16_t *dst_g, uint16_t *dst_b,
                                                       uint16_t *dst_r, const uint8_t *src,
                                                       int width, int packing, int be)
{
    const int shift = (packing == 1) ? 4 : 0;
    for (int x = 0; x < width; x++) {
        uint16_t r = be ? AV_RB16(src + 6 * x + 0) : AV_RL16(src + 6 * x + 0);
        uint16_t g = be ? AV_RB16(src + 6 * x + 2) : AV_RL16(src + 6 * x + 2);
        uint16_t b = be ? AV_RB16(src + 6 * x + 4) : AV_RL16(src + 6 * x + 4);
        dst_r[x] = (r >> shift) & 0xFFF;
        dst_g[x] = (g >> shift) & 0xFFF;
        dst_b[x] = (b >> shift) & 0xFFF;
    }
}

static void unpack_12bit_rgb_padded_be_c(uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
                                         const uint8_t *src, int width, int packing)
{
    unpack_12bit_rgb_padded_c(dst_g, dst_b, dst_r, src, width, packing, 1);
}

static void unpack_12bit_rgb_padded_le_c(uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
                                         const uint8_t *src, int width, int packing)
{
    unpack_12bit_rgb_padded_c(dst_g, dst_b, dst_r, src, width, packing, 0);
}

static av_always_inline uint16_t read12_sample(const uint8_t **ptr, uint32_t *lbuf,
                                               int *n_datum, int be)
{
    if (*n_datum)
        (*n_datum)--;
    else {
        *lbuf = be ? AV_RB32(*ptr) : AV_RL32(*ptr);
        *ptr += 4;
        *n_datum = 7;
    }

    switch (*n_datum) {
    case 7: return *lbuf & 0xFFF;
    case 6: return (*lbuf >> 12) & 0xFFF;
    case 5: {
        uint32_t c = *lbuf >> 24;
        *lbuf = be ? AV_RB32(*ptr) : AV_RL32(*ptr);
        *ptr += 4;
        c |= *lbuf << 8;
        return c & 0xFFF;
    }
    case 4: return (*lbuf >> 4) & 0xFFF;
    case 3: return (*lbuf >> 16) & 0xFFF;
    case 2: {
        uint32_t c = *lbuf >> 28;
        *lbuf = be ? AV_RB32(*ptr) : AV_RL32(*ptr);
        *ptr += 4;
        c |= *lbuf << 4;
        return c & 0xFFF;
    }
    case 1: return (*lbuf >> 8) & 0xFFF;
    default: return *lbuf >> 20;
    }
}

static av_always_inline void unpack_12bit_rgb_packed_c(uint16_t *dst_g, uint16_t *dst_b,
                                                       uint16_t *dst_r, const uint8_t *src,
                                                       int width, int be)
{
    int x = 0;
    for (; x + 7 < width; x += 8, src += 36) {
        uint32_t w0 = be ? AV_RB32(src +  0) : AV_RL32(src +  0);
        uint32_t w1 = be ? AV_RB32(src +  4) : AV_RL32(src +  4);
        uint32_t w2 = be ? AV_RB32(src +  8) : AV_RL32(src +  8);
        uint32_t w3 = be ? AV_RB32(src + 12) : AV_RL32(src + 12);
        uint32_t w4 = be ? AV_RB32(src + 16) : AV_RL32(src + 16);
        uint32_t w5 = be ? AV_RB32(src + 20) : AV_RL32(src + 20);
        uint32_t w6 = be ? AV_RB32(src + 24) : AV_RL32(src + 24);
        uint32_t w7 = be ? AV_RB32(src + 28) : AV_RL32(src + 28);
        uint32_t w8 = be ? AV_RB32(src + 32) : AV_RL32(src + 32);

        dst_r[x + 0] = w0 & 0xFFF;
        dst_g[x + 0] = (w0 >> 12) & 0xFFF;
        dst_b[x + 0] = ((w0 >> 24) | (w1 << 8)) & 0xFFF;
        dst_r[x + 1] = (w1 >> 4) & 0xFFF;
        dst_g[x + 1] = (w1 >> 16) & 0xFFF;
        dst_b[x + 1] = ((w1 >> 28) | (w2 << 4)) & 0xFFF;
        dst_r[x + 2] = (w2 >> 8) & 0xFFF;
        dst_g[x + 2] = w2 >> 20;

        dst_b[x + 2] = w3 & 0xFFF;
        dst_r[x + 3] = (w3 >> 12) & 0xFFF;
        dst_g[x + 3] = ((w3 >> 24) | (w4 << 8)) & 0xFFF;
        dst_b[x + 3] = (w4 >> 4) & 0xFFF;
        dst_r[x + 4] = (w4 >> 16) & 0xFFF;
        dst_g[x + 4] = ((w4 >> 28) | (w5 << 4)) & 0xFFF;
        dst_b[x + 4] = (w5 >> 8) & 0xFFF;
        dst_r[x + 5] = w5 >> 20;

        dst_g[x + 5] = w6 & 0xFFF;
        dst_b[x + 5] = (w6 >> 12) & 0xFFF;
        dst_r[x + 6] = ((w6 >> 24) | (w7 << 8)) & 0xFFF;
        dst_g[x + 6] = (w7 >> 4) & 0xFFF;
        dst_b[x + 6] = (w7 >> 16) & 0xFFF;
        dst_r[x + 7] = ((w7 >> 28) | (w8 << 4)) & 0xFFF;
        dst_g[x + 7] = (w8 >> 8) & 0xFFF;
        dst_b[x + 7] = w8 >> 20;
    }

    if (x < width) {
        uint32_t lbuf = 0;
        int n_datum = 0;
        for (; x < width; x++) {
            dst_r[x] = read12_sample(&src, &lbuf, &n_datum, be);
            dst_g[x] = read12_sample(&src, &lbuf, &n_datum, be);
            dst_b[x] = read12_sample(&src, &lbuf, &n_datum, be);
        }
    }
}

static void unpack_12bit_rgb_packed_be_c(uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
                                         const uint8_t *src, int width)
{
    unpack_12bit_rgb_packed_c(dst_g, dst_b, dst_r, src, width, 1);
}

static void unpack_12bit_rgb_packed_le_c(uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
                                         const uint8_t *src, int width)
{
    unpack_12bit_rgb_packed_c(dst_g, dst_b, dst_r, src, width, 0);
}

static av_always_inline void pack_gbrp10_c(uint8_t *dst, const uint16_t *src_g,
                                           const uint16_t *src_b, const uint16_t *src_r,
                                           int width, int be)
{
    for (int x = 0; x < width; x++) {
        uint32_t g = be ? AV_RB16(src_g + x) : AV_RL16(src_g + x);
        uint32_t b = be ? AV_RB16(src_b + x) : AV_RL16(src_b + x);
        uint32_t r = be ? AV_RB16(src_r + x) : AV_RL16(src_r + x);
        uint32_t val = (g << 12) | (b << 2) | (r << 22);
        if (be)
            AV_WB32(dst + 4 * x, val);
        else
            AV_WL32(dst + 4 * x, val);
    }
}

static void pack_gbrp10_be_c(uint8_t *dst, const uint16_t *src_g,
                             const uint16_t *src_b, const uint16_t *src_r, int width)
{
    pack_gbrp10_c(dst, src_g, src_b, src_r, width, 1);
}

static void pack_gbrp10_le_c(uint8_t *dst, const uint16_t *src_g,
                             const uint16_t *src_b, const uint16_t *src_r, int width)
{
    pack_gbrp10_c(dst, src_g, src_b, src_r, width, 0);
}

static av_always_inline void pack_rgb48_10bit_c(uint8_t *dst, const uint8_t *src,
                                                int width, int be)
{
    for (int x = 0; x < width; x++) {
        uint32_t r = (be ? AV_RB16(src + 6 * x + 0) : AV_RL16(src + 6 * x + 0)) & 0xFFC0U;
        uint32_t g = (be ? AV_RB16(src + 6 * x + 2) : AV_RL16(src + 6 * x + 2)) & 0xFFC0U;
        uint32_t b = (be ? AV_RB16(src + 6 * x + 4) : AV_RL16(src + 6 * x + 4)) & 0xFFC0U;
        uint32_t val = (r << 16) | (g << 6) | (b >> 4);
        if (be)
            AV_WB32(dst + 4 * x, val);
        else
            AV_WL32(dst + 4 * x, val);
    }
}

static void pack_rgb48_10bit_be_c(uint8_t *dst, const uint8_t *src, int width)
{
    pack_rgb48_10bit_c(dst, src, width, 1);
}

static void pack_rgb48_10bit_le_c(uint8_t *dst, const uint8_t *src, int width)
{
    pack_rgb48_10bit_c(dst, src, width, 0);
}

static av_always_inline void pack_gbrp12_c(uint8_t *dst, const uint16_t *src_g,
                                           const uint16_t *src_b, const uint16_t *src_r,
                                           int width, int be)
{
    for (int x = 0; x < width; x++) {
        uint16_t g = (uint16_t)((be ? AV_RB16(src_g + x) : AV_RL16(src_g + x)) << 4);
        uint16_t b = (uint16_t)((be ? AV_RB16(src_b + x) : AV_RL16(src_b + x)) << 4);
        uint16_t r = (uint16_t)((be ? AV_RB16(src_r + x) : AV_RL16(src_r + x)) << 4);
        if (be) {
            AV_WB16(dst + 6 * x + 0, r);
            AV_WB16(dst + 6 * x + 2, g);
            AV_WB16(dst + 6 * x + 4, b);
        } else {
            AV_WL16(dst + 6 * x + 0, r);
            AV_WL16(dst + 6 * x + 2, g);
            AV_WL16(dst + 6 * x + 4, b);
        }
    }
}

static void pack_gbrp12_be_c(uint8_t *dst, const uint16_t *src_g,
                             const uint16_t *src_b, const uint16_t *src_r, int width)
{
    pack_gbrp12_c(dst, src_g, src_b, src_r, width, 1);
}

static void pack_gbrp12_le_c(uint8_t *dst, const uint16_t *src_g,
                             const uint16_t *src_b, const uint16_t *src_r, int width)
{
    pack_gbrp12_c(dst, src_g, src_b, src_r, width, 0);
}

av_cold void ff_dpxdsp_init(DPXDSPContext *c)
{
    c->unpack_10bit_rgb_be        = unpack_10bit_rgb_be_c;
    c->unpack_10bit_rgb_le        = unpack_10bit_rgb_le_c;
    c->unpack_10bit_gray_be       = unpack_10bit_gray_be_c;
    c->unpack_10bit_gray_le       = unpack_10bit_gray_le_c;
    c->unpack_10bit_rgba_be       = unpack_10bit_rgba_be_c;
    c->unpack_10bit_rgba_le       = unpack_10bit_rgba_le_c;
    c->unpack_12bit_rgb_padded_be = unpack_12bit_rgb_padded_be_c;
    c->unpack_12bit_rgb_padded_le = unpack_12bit_rgb_padded_le_c;
    c->unpack_12bit_rgb_packed_be = unpack_12bit_rgb_packed_be_c;
    c->unpack_12bit_rgb_packed_le = unpack_12bit_rgb_packed_le_c;
    c->pack_gbrp10_be             = pack_gbrp10_be_c;
    c->pack_gbrp10_le             = pack_gbrp10_le_c;
    c->pack_rgb48_10bit_be        = pack_rgb48_10bit_be_c;
    c->pack_rgb48_10bit_le        = pack_rgb48_10bit_le_c;
    c->pack_gbrp12_be             = pack_gbrp12_be_c;
    c->pack_gbrp12_le             = pack_gbrp12_le_c;

#if ARCH_AARCH64
    ff_dpxdsp_init_aarch64(c);
#elif ARCH_X86 && HAVE_X86ASM
    ff_dpxdsp_init_x86(c);
#endif
}
