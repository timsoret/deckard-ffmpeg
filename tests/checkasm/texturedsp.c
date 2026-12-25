/*
 * Checkasm tests for TextureDSP (decompress) and TextureDSPEnc (compress)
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

#include "config_components.h"
#include "checkasm.h"
#include "libavcodec/texturedsp.h"
#include "libavutil/common.h"
#include "libavutil/intreadwrite.h"
#include "libavutil/mem_internal.h"

#define MAX_BLOCKS 256
#define RGBA_ROW_STRIDE (MAX_BLOCKS * 16 + 64)
#define GRAY_ROW_STRIDE (MAX_BLOCKS * 4 + 64)

static void fill_random(uint8_t *buf, size_t len)
{
    size_t i;
    for (i = 0; i + 4 <= len; i += 4)
        AV_WN32(buf + i, rnd());
    for (; i < len; i++)
        buf[i] = (uint8_t)rnd();
}

#if CONFIG_TEXTUREDSP

static void make_dxt1_blocks(uint8_t *buf, int n, int mode)
{
    for (int i = 0; i < n; i++) {
        uint8_t *b = buf + i * 8;
        uint16_t c0, c1;
        uint32_t code = rnd();

        if (mode == 0) {
            c0 = (uint16_t)rnd();
            c1 = (uint16_t)rnd();
        } else if (mode == 1) {
            /* Force c0 > c1 */
            c0 = (uint16_t)rnd();
            c1 = (uint16_t)rnd();
            if (c0 < c1) { uint16_t t = c0; c0 = c1; c1 = t; }
            if (c0 == c1) c0 = (c0 < 0xFFFF) ? (c0 + 1) : 0xFFFF, c1 = c0 ? (c0 - 1) : 0;
        } else if (mode == 2) {
            /* Force c0 <= c1 */
            c0 = (uint16_t)rnd();
            c1 = (uint16_t)rnd();
            if (c0 > c1) { uint16_t t = c0; c0 = c1; c1 = t; }
        } else {
            /* Edge values for 5/6-bit expansion & c0 == c1 */
            static const uint8_t e5[] = { 0, 1, 3, 7, 15, 16, 20, 24, 25, 28, 29, 31 };
            static const uint8_t e6[] = { 0, 1, 11, 12, 13, 14, 15, 31, 48, 50, 53, 63 };
            int k = i % 12;
            c0 = (e5[k] << 11) | (e6[k] << 5) | e5[(k + 5) % 12];
            c1 = (i & 1) ? c0 : ((e5[(k + 3) % 12] << 11) | (e6[(k + 7) % 12] << 5) | e5[(k + 1) % 12]);
            code = 0xE4E4E4E4U ^ (i * 0x11111111U);
        }
        AV_WL16(b + 0, c0);
        AV_WL16(b + 2, c1);
        AV_WL32(b + 4, code);
    }
}

static void make_dxt5_blocks(uint8_t *buf, int n, int mode, int scaled_ycocg)
{
    for (int i = 0; i < n; i++) {
        uint8_t *b = buf + i * 16;
        uint8_t a0 = (uint8_t)rnd();
        uint8_t a1 = (uint8_t)rnd();

        if (mode == 1) {
            if (a0 < a1) { uint8_t t = a0; a0 = a1; a1 = t; }
            if (a0 == a1) { a0 = 200; a1 = 50; }
        } else if (mode == 2) {
            if (a0 > a1) { uint8_t t = a0; a0 = a1; a1 = t; }
        } else if (mode == 3) {
            a0 = (i & 1) ? 0 : 255;
            a1 = (i & 2) ? 255 : 0;
        }
        b[0] = a0;
        b[1] = a1;
        fill_random(b + 2, 6);
        if (mode == 3) {
            /* Hit every alpha code 0..7 */
            b[2] = 0x88; b[3] = 0xC6; b[4] = 0xFA;
            b[5] = 0xFA; b[6] = 0xC6; b[7] = 0x88;
        }

        make_dxt1_blocks(b + 8, 1, mode);
        if (scaled_ycocg) {
            /* Sweep all 32 scale values (b >> 3) in 0..31 */
            uint16_t c0 = AV_RL16(b + 8);
            uint16_t c1 = AV_RL16(b + 10);
            int s0 = i & 31;
            int s1 = (i * 7 + 3) & 31;
            if (mode == 3) {
                /* Extreme Co/Cg values (0, 128, 255) with all scales */
                int r5 = (i & 1) ? 31 : 0;
                int g6 = (i & 2) ? 63 : 0;
                c0 = (uint16_t)((r5 << 11) | (g6 << 5) | s0);
                c1 = (uint16_t)(((31 - r5) << 11) | ((63 - g6) << 5) | s1);
            } else {
                c0 = (uint16_t)((c0 & 0xFFE0) | s0);
                c1 = (uint16_t)((c1 & 0xFFE0) | s1);
            }
            AV_WL16(b + 8, c0);
            AV_WL16(b + 10, c1);
        }
    }
}

static void make_rgtc_blocks(uint8_t *buf, int n, int mode)
{
    for (int i = 0; i < n; i++) {
        uint8_t *b = buf + i * 8;
        uint8_t r0 = (uint8_t)rnd();
        uint8_t r1 = (uint8_t)rnd();
        if (mode == 1) {
            if (r0 < r1) { uint8_t t = r0; r0 = r1; r1 = t; }
            if (r0 == r1) { r0 = 250; r1 = 10; }
        } else if (mode == 2) {
            if (r0 > r1) { uint8_t t = r0; r0 = r1; r1 = t; }
        } else if (mode == 3) {
            r0 = (i & 1) ? 0 : 255;
            r1 = (i & 2) ? 255 : 0;
        }
        b[0] = r0;
        b[1] = r1;
        fill_random(b + 2, 6);
        if (mode == 3) {
            b[2] = 0x88; b[3] = 0xC6; b[4] = 0xFA;
            b[5] = 0xFA; b[6] = 0xC6; b[7] = 0x88;
        }
    }
}

static void check_dec_block(int (*func)(uint8_t *, ptrdiff_t, const uint8_t *),
                            int tex_ratio, int raw_ratio, int kind,
                            const char *name)
{
    enum { DST_BYTES = 4 * 64 };
    LOCAL_ALIGNED_64(uint8_t, blk, [16 * 64]);
    LOCAL_ALIGNED_64(uint8_t, dst_ref, [DST_BYTES]);
    LOCAL_ALIGNED_64(uint8_t, dst_new, [DST_BYTES]);

    declare_func(int, uint8_t *dst, ptrdiff_t stride, const uint8_t *block);

    if (!check_func(func, "%s", name))
        return;

    for (int mode = 0; mode < 4; mode++) {
        if (kind == 0)
            make_dxt1_blocks(blk, 64, mode);
        else if (kind == 1)
            make_dxt5_blocks(blk, 64, mode, 0);
        else if (kind == 2)
            make_dxt5_blocks(blk, 64, mode, 1);
        else
            make_rgtc_blocks(blk, 64, mode);

        for (int i = 0; i < 64; i++) {
            for (int sign = 0; sign < 2; sign++) {
                ptrdiff_t stride = sign ? -64 : 64;
                size_t start_off = sign ? (3 * 64) : 0;

                fill_random(dst_ref, DST_BYTES);
                memcpy(dst_new, dst_ref, DST_BYTES);

                int ret_ref = call_ref(dst_ref + start_off, stride, blk + i * tex_ratio);
                int ret_new = call_new(dst_new + start_off, stride, blk + i * tex_ratio);
                if (ret_ref != ret_new || memcmp(dst_ref, dst_new, DST_BYTES)) {
                    fail();
                    return;
                }
            }
        }
    }

    (void)raw_ratio;
    bench_new(dst_new, 64, blk);
}

static void check_dec_row(void (*func)(uint8_t *, ptrdiff_t, const uint8_t *, int),
                          int tex_ratio, int raw_ratio, int kind,
                          const char *name)
{
    static const int widths[] = { 1, 2, 3, 4, 5, 7, 8, 9, 15, 16, 17, 33, 64, MAX_BLOCKS };
    LOCAL_ALIGNED_64(uint8_t, blk, [MAX_BLOCKS * 16]);
    LOCAL_ALIGNED_64(uint8_t, dst_ref, [4 * RGBA_ROW_STRIDE]);
    LOCAL_ALIGNED_64(uint8_t, dst_new, [4 * RGBA_ROW_STRIDE]);
    ptrdiff_t stride = (raw_ratio == 4) ? GRAY_ROW_STRIDE : RGBA_ROW_STRIDE;

    declare_func(void, uint8_t *dst, ptrdiff_t stride, const uint8_t *block, int w_blocks);

    if (!check_func(func, "%s", name))
        return;

    for (int mode = 0; mode < 4; mode++) {
        if (kind == 0)
            make_dxt1_blocks(blk, MAX_BLOCKS, mode);
        else if (kind == 1)
            make_dxt5_blocks(blk, MAX_BLOCKS, mode, 0);
        else if (kind == 2)
            make_dxt5_blocks(blk, MAX_BLOCKS, mode, 1);
        else
            make_rgtc_blocks(blk, MAX_BLOCKS, mode);

        for (int wi = 0; wi < FF_ARRAY_ELEMS(widths); wi++) {
            int w = widths[wi];
            for (int sign = 0; sign < 2; sign++) {
                ptrdiff_t s = sign ? -stride : stride;
                size_t start_off = sign ? (3 * (size_t)stride) : 0;

                fill_random(dst_ref, 4 * (size_t)stride);
                memcpy(dst_new, dst_ref, 4 * (size_t)stride);

                call_ref(dst_ref + start_off, s, blk, w);
                call_new(dst_new + start_off, s, blk, w);
                if (memcmp(dst_ref, dst_new, 4 * (size_t)stride)) {
                    fail();
                    return;
                }
            }
        }
    }

    bench_new(dst_new, stride, blk, MAX_BLOCKS);
}
#endif /* CONFIG_TEXTUREDSP */

#if CONFIG_TEXTUREDSPENC

static void fill_enc_blocks(uint8_t *pix, ptrdiff_t stride, int n_blocks, int pattern)
{
    for (int b = 0; b < n_blocks; b++) {
        uint8_t *base = pix + b * 16;
        uint8_t r0 = (uint8_t)rnd();
        uint8_t g0 = (uint8_t)rnd();
        uint8_t b0 = (uint8_t)rnd();
        uint8_t a0 = (uint8_t)rnd();

        if (pattern == 0) {
            /* Fully random pixels */
            for (int y = 0; y < 4; y++)
                fill_random(base + y * stride, 16);
        } else if (pattern == 1) {
            /* Solid constant color blocks (including swap cases like r=11) */
            if (b == 0) { r0 = 11; g0 = 43; b0 = 19; a0 = 255; }
            else if (b == 1) { r0 = 0; g0 = 0; b0 = 0; a0 = 0; }
            else if (b == 2) { r0 = 255; g0 = 255; b0 = 255; a0 = 255; }
            else if (b == 3) { r0 = 255; g0 = 0; b0 = 0; a0 = 128; }
            for (int y = 0; y < 4; y++)
                for (int x = 0; x < 4; x++) {
                    base[y * stride + x * 4 + 0] = r0;
                    base[y * stride + x * 4 + 1] = g0;
                    base[y * stride + x * 4 + 2] = b0;
                    base[y * stride + x * 4 + 3] = a0;
                }
        } else if (pattern == 2) {
            /* Constant RGB with varying alpha (hits magn < 4.0f & singular refine!) */
            int dist = (b % 10) + 1; /* hits dist < 8 and dist >= 8 */
            for (int y = 0; y < 4; y++)
                for (int x = 0; x < 4; x++) {
                    base[y * stride + x * 4 + 0] = r0;
                    base[y * stride + x * 4 + 1] = g0;
                    base[y * stride + x * 4 + 2] = b0;
                    base[y * stride + x * 4 + 3] = (uint8_t)((a0 + ((y * 4 + x) * dist) / 15) & 255);
                }
        } else if (pattern == 3) {
            /* Smooth gradient + small-delta alpha (dist 1..7 and 8..255) */
            int dr = ((int)(rnd() % 33)) - 16;
            int dg = ((int)(rnd() % 33)) - 16;
            int db = ((int)(rnd() % 33)) - 16;
            int da = (b & 1) ? 1 : 17;
            for (int y = 0; y < 4; y++)
                for (int x = 0; x < 4; x++) {
                    int k = y * 4 + x;
                    base[y * stride + x * 4 + 0] = av_clip_uint8(r0 + (dr * k) / 15);
                    base[y * stride + x * 4 + 1] = av_clip_uint8(g0 + (dg * k) / 15);
                    base[y * stride + x * 4 + 2] = av_clip_uint8(b0 + (db * k) / 15);
                    base[y * stride + x * 4 + 3] = av_clip_uint8(a0 + (da * k) / 15);
                }
        } else {
            /* Sharp 2-color / tie-breaking + YCoCg 256->255 clip extremes */
            uint8_t r1 = (b & 1) ? 255 : (uint8_t)rnd();
            uint8_t g1 = (b & 2) ? 255 : (uint8_t)rnd();
            uint8_t b1 = (b & 4) ? 0   : (uint8_t)rnd();
            uint8_t a1 = (b & 8) ? a0  : (uint8_t)rnd();
            for (int y = 0; y < 4; y++)
                for (int x = 0; x < 4; x++) {
                    int sel = ((x + y + b) & 1);
                    base[y * stride + x * 4 + 0] = sel ? r1 : r0;
                    base[y * stride + x * 4 + 1] = sel ? g1 : g0;
                    base[y * stride + x * 4 + 2] = sel ? b1 : b0;
                    base[y * stride + x * 4 + 3] = sel ? a1 : a0;
                }
        }
    }
}

static void check_enc_block(int (*func)(uint8_t *, ptrdiff_t, const uint8_t *),
                            int tex_ratio, const char *name)
{
    enum { DST_BYTES = 32 };
    LOCAL_ALIGNED_64(uint8_t, pix, [4 * 64 * 16]);
    LOCAL_ALIGNED_64(uint8_t, dst_ref, [DST_BYTES]);
    LOCAL_ALIGNED_64(uint8_t, dst_new, [DST_BYTES]);
    const ptrdiff_t stride = 64 * 16;

    declare_func(int, uint8_t *dst, ptrdiff_t stride, const uint8_t *block);

    if (!check_func(func, "%s", name))
        return;

    for (int pat = 0; pat < 5; pat++) {
        fill_enc_blocks(pix, stride, 64, pat);
        for (int b = 0; b < 64; b++) {
            for (int sign = 0; sign < 2; sign++) {
                ptrdiff_t s = sign ? -stride : stride;
                const uint8_t *src = pix + b * 16 + (sign ? 3 * stride : 0);

                memset(dst_ref, 0xA5, DST_BYTES);
                memset(dst_new, 0xA5, DST_BYTES);

                int ret_ref = call_ref(dst_ref, s, src);
                int ret_new = call_new(dst_new, s, src);
                if (ret_ref != ret_new || ret_ref != tex_ratio ||
                    memcmp(dst_ref, dst_new, DST_BYTES)) {
                    fail();
                    return;
                }
            }
        }
    }

    fill_enc_blocks(pix, stride, 64, 0);
    bench_new(dst_new, stride, pix);
}

static void check_enc_row(void (*func)(uint8_t *, ptrdiff_t, const uint8_t *, int),
                          int tex_ratio, const char *name)
{
    static const int widths[] = { 1, 2, 3, 4, 5, 7, 8, 15, 16, 33, 64, MAX_BLOCKS };
    enum { DST_BYTES = MAX_BLOCKS * 16 + 64 };
    LOCAL_ALIGNED_64(uint8_t, pix, [4 * RGBA_ROW_STRIDE]);
    LOCAL_ALIGNED_64(uint8_t, dst_ref, [DST_BYTES]);
    LOCAL_ALIGNED_64(uint8_t, dst_new, [DST_BYTES]);
    const ptrdiff_t stride = RGBA_ROW_STRIDE;

    declare_func(void, uint8_t *dst, ptrdiff_t stride, const uint8_t *block, int w_blocks);

    if (!check_func(func, "%s", name))
        return;

    for (int pat = 0; pat < 5; pat++) {
        fill_enc_blocks(pix, stride, MAX_BLOCKS, pat);
        for (int wi = 0; wi < FF_ARRAY_ELEMS(widths); wi++) {
            int w = widths[wi];
            for (int sign = 0; sign < 2; sign++) {
                ptrdiff_t s = sign ? -stride : stride;
                const uint8_t *src = pix + (sign ? 3 * stride : 0);

                memset(dst_ref, 0x5A, DST_BYTES);
                memset(dst_new, 0x5A, DST_BYTES);

                call_ref(dst_ref, s, src, w);
                call_new(dst_new, s, src, w);
                if (memcmp(dst_ref, dst_new, DST_BYTES)) {
                    fail();
                    return;
                }
            }
        }
    }

    (void)tex_ratio;
    fill_enc_blocks(pix, stride, MAX_BLOCKS, 0);
    bench_new(dst_new, stride, pix, MAX_BLOCKS);
}
#endif /* CONFIG_TEXTUREDSPENC */

void checkasm_check_texturedsp(void)
{
#if CONFIG_TEXTUREDSP
    TextureDSPContext dec;
    ff_texturedsp_init(&dec);

    check_dec_block(dec.dxt1_block,          8, 16, 0, "dec_dxt1_block");
    check_dec_block(dec.dxt5_block,         16, 16, 1, "dec_dxt5_block");
    check_dec_block(dec.dxt5ys_block,       16, 16, 2, "dec_dxt5ys_block");
    check_dec_block(dec.rgtc1u_gray_block,   8,  4, 3, "dec_rgtc1u_gray_block");
    check_dec_block(dec.rgtc1u_alpha_block,  8, 16, 3, "dec_rgtc1u_alpha_block");

    check_dec_row(dec.dxt1_row,              8, 16, 0, "dec_dxt1_row");
    check_dec_row(dec.dxt5_row,             16, 16, 1, "dec_dxt5_row");
    check_dec_row(dec.dxt5ys_row,           16, 16, 2, "dec_dxt5ys_row");
    check_dec_row(dec.rgtc1u_gray_row,       8,  4, 3, "dec_rgtc1u_gray_row");
    check_dec_row(dec.rgtc1u_alpha_row,      8, 16, 3, "dec_rgtc1u_alpha_row");
    report("texturedsp_dec");
#endif

#if CONFIG_TEXTUREDSPENC
    TextureDSPEncContext enc;
    ff_texturedspenc_init(&enc);

    check_enc_block(enc.dxt1_block,          8, "enc_dxt1_block");
    check_enc_block(enc.dxt5_block,         16, "enc_dxt5_block");
    check_enc_block(enc.dxt5ys_block,       16, "enc_dxt5ys_block");

    check_enc_row(enc.dxt1_row,              8, "enc_dxt1_row");
    check_enc_row(enc.dxt5_row,             16, "enc_dxt5_row");
    check_enc_row(enc.dxt5ys_row,           16, "enc_dxt5ys_row");
    report("texturedsp_enc");
#endif
}
