/*
 * GIF decoder DSP functions (portable C reference + CPUID dispatch)
 * Copyright (c) 2026 Deckard Player / Tim Soret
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
#include "libavutil/intreadwrite.h"
#include "gifdsp.h"

static int gif_unpack_lzw_codes_c(const uint8_t *src, int bitpos, int code_bits,
                                  uint16_t *dst, int count, int clear_code)
{
    const uint32_t mask = (1u << code_bits) - 1u;
    const uint32_t cc   = (uint32_t)clear_code;
    int i = 0;

    /* 4-code unrolled 64-bit little-endian extraction */
    for (; i + 3 < count; i += 4) {
        uint64_t w0 = AV_RL64(src + (bitpos >> 3));
        uint32_t c0 = (uint32_t)(w0 >> (bitpos & 7)) & mask;
        bitpos += code_bits;
        if ((c0 & ~1u) == cc) return i;
        dst[i] = (uint16_t)c0;

        uint32_t c1 = (uint32_t)(AV_RL64(src + (bitpos >> 3)) >> (bitpos & 7)) & mask;
        bitpos += code_bits;
        if ((c1 & ~1u) == cc) return i + 1;
        dst[i + 1] = (uint16_t)c1;

        uint32_t c2 = (uint32_t)(AV_RL64(src + (bitpos >> 3)) >> (bitpos & 7)) & mask;
        bitpos += code_bits;
        if ((c2 & ~1u) == cc) return i + 2;
        dst[i + 2] = (uint16_t)c2;

        uint32_t c3 = (uint32_t)(AV_RL64(src + (bitpos >> 3)) >> (bitpos & 7)) & mask;
        bitpos += code_bits;
        if ((c3 & ~1u) == cc) return i + 3;
        dst[i + 3] = (uint16_t)c3;
    }

    for (; i < count; i++) {
        uint32_t c = (uint32_t)(AV_RL64(src + (bitpos >> 3)) >> (bitpos & 7)) & mask;
        bitpos += code_bits;
        if ((c & ~1u) == cc)
            return i;
        dst[i] = (uint16_t)c;
    }
    return count;
}

static av_always_inline void gif_dsp_copy_ge8(uint8_t *dst, const uint8_t *src, uint32_t len)
{
    if (len <= 16) {
        uint64_t a = AV_RN64(src);
        uint64_t b = AV_RN64(src + len - 8);
        AV_WN64(dst, a);
        AV_WN64(dst + len - 8, b);
    } else if (len <= 32) {
        memcpy(dst, src, 16);
        memcpy(dst + len - 16, src + len - 16, 16);
    } else {
        uint32_t k = 0;
        do {
            memcpy(dst + k, src + k, 32);
            k += 32;
        } while (k + 32 < len);
        memcpy(dst + len - 32, src + len - 32, 32);
    }
}

static int gif_lzw_decode_rw_c(uint64_t *dict, const uint16_t *codes, int n,
                               GifLzwRwCtx *ctx)
{
    uint8_t *const idx_buf = ctx->idx_buf;
    uint8_t *dst           = ctx->dst;
    uint8_t *const dst_lim = ctx->dst_lim;
    uint8_t *const dst_end = ctx->dst_end;
    uint64_t prev_entry    = ctx->prev_entry;
    int slot               = ctx->slot;
    int i                  = 0;

    while (i < n && dst < dst_lim) {
        /* Zero-bounds-check short-string burst: (dst_lim - dst) >> 3 guarantees
         * every 8-byte write stays strictly inside [dst, dst_lim) <= dst_end. */
        ptrdiff_t safe = (dst_lim - dst) >> 3;
        if (safe > 0) {
            int fast_end = i + (int)(safe < (n - i) ? safe : (n - i));
            for (; i < fast_end; i++) {
                int c = codes[i];
                if (c >= slot)
                    goto slow_one;
                uint64_t e = dict[c];
                if ((int64_t)e < 0)
                    goto slow_one;
                uint8_t *cur_dst = dst;
                AV_WN64(dst, e);
                dst += (e >> GIF_LZW_SHORT_LEN_SHIFT);
                if (prev_entry < GIF_LZW_SHORT_LIMIT) {
                    uint32_t pshift = (uint32_t)(prev_entry >> 53) & 0x38u;
                    dict[slot++] = (prev_entry + (1ULL << GIF_LZW_SHORT_LEN_SHIFT)) |
                                   ((uint64_t)(uint8_t)e << pshift);
                } else {
                    uint32_t plen = ((int64_t)prev_entry >= 0)
                                        ? 7u
                                        : (uint32_t)((prev_entry >> GIF_LZW_LONG_LEN_SHIFT) & 0xFFFu);
                    uint32_t poff = (uint32_t)(cur_dst - idx_buf) - plen;
                    dict[slot++] = GIF_LZW_LONG_FLAG |
                                   ((uint64_t)poff << GIF_LZW_LONG_OFF_SHIFT) |
                                   ((uint64_t)(plen + 1u) << GIF_LZW_LONG_LEN_SHIFT) |
                                   (uint8_t)prev_entry;
                }
                prev_entry = e;
            }
            continue;
        }

slow_one:
        {
            int c = codes[i];
            uint8_t *cur_dst = dst;

            if (c < slot) {
                uint64_t e = dict[c];
                if ((int64_t)e >= 0) {
                    uint32_t elen = (uint32_t)(e >> GIF_LZW_SHORT_LEN_SHIFT);
                    if (dst + elen > dst_end) {
                        uint32_t rem = (uint32_t)(dst_end - dst);
                        for (uint32_t k = 0; k < rem; k++)
                            dst[k] = (uint8_t)(e >> (k * 8));
                        dst = dst_end;
                        i++;
                        break;
                    }
                    if (dst + 8 <= dst_end) {
                        AV_WN64(dst, e);
                    } else {
                        for (uint32_t k = 0; k < elen; k++)
                            dst[k] = (uint8_t)(e >> (k * 8));
                    }
                    dst += elen;
                } else {
                    uint32_t elen = (uint32_t)((e >> GIF_LZW_LONG_LEN_SHIFT) & 0xFFFu);
                    uint32_t eoff = (uint32_t)((e >> GIF_LZW_LONG_OFF_SHIFT) & 0xFFFFFFFFu);
                    if (dst + elen > dst_end) {
                        memcpy(dst, idx_buf + eoff, (size_t)(dst_end - dst));
                        dst = dst_end;
                        i++;
                        break;
                    }
                    gif_dsp_copy_ge8(dst, idx_buf + eoff, elen);
                    dst += elen;
                }

                if (prev_entry < GIF_LZW_SHORT_LIMIT) {
                    uint32_t pshift = (uint32_t)(prev_entry >> 53) & 0x38u;
                    dict[slot++] = (prev_entry + (1ULL << GIF_LZW_SHORT_LEN_SHIFT)) |
                                   ((uint64_t)(uint8_t)e << pshift);
                } else {
                    uint32_t plen = ((int64_t)prev_entry >= 0)
                                        ? 7u
                                        : (uint32_t)((prev_entry >> GIF_LZW_LONG_LEN_SHIFT) & 0xFFFu);
                    uint32_t poff = (uint32_t)(cur_dst - idx_buf) - plen;
                    dict[slot++] = GIF_LZW_LONG_FLAG |
                                   ((uint64_t)poff << GIF_LZW_LONG_OFF_SHIFT) |
                                   ((uint64_t)(plen + 1u) << GIF_LZW_LONG_LEN_SHIFT) |
                                   (uint8_t)prev_entry;
                }
                prev_entry = e;
                i++;
            } else if (c == slot) {
                uint8_t first_b = (uint8_t)prev_entry;
                if (prev_entry < GIF_LZW_SHORT_LIMIT) {
                    uint32_t pshift = (uint32_t)(prev_entry >> 53) & 0x38u;
                    uint64_t ne = (prev_entry + (1ULL << GIF_LZW_SHORT_LEN_SHIFT)) |
                                  ((uint64_t)first_b << pshift);
                    uint32_t elen = (uint32_t)(ne >> GIF_LZW_SHORT_LEN_SHIFT);
                    dict[slot++] = ne;
                    if (dst + elen > dst_end) {
                        uint32_t rem = (uint32_t)(dst_end - dst);
                        for (uint32_t k = 0; k < rem; k++)
                            dst[k] = (uint8_t)(ne >> (k * 8));
                        dst = dst_end;
                        i++;
                        break;
                    }
                    if (dst + 8 <= dst_end) {
                        AV_WN64(dst, ne);
                    } else {
                        for (uint32_t k = 0; k < elen; k++)
                            dst[k] = (uint8_t)(ne >> (k * 8));
                    }
                    dst += elen;
                    prev_entry = ne;
                } else {
                    uint32_t plen = ((int64_t)prev_entry >= 0)
                                        ? 7u
                                        : (uint32_t)((prev_entry >> GIF_LZW_LONG_LEN_SHIFT) & 0xFFFu);
                    uint32_t cur_off = (uint32_t)(cur_dst - idx_buf);
                    uint32_t poff = cur_off - plen;
                    uint32_t nlen = plen + 1u;
                    if (dst + nlen > dst_end) {
                        size_t rem = (size_t)(dst_end - dst);
                        if (rem <= plen) {
                            memcpy(dst, idx_buf + poff, rem);
                        } else {
                            memcpy(dst, idx_buf + poff, plen);
                            dst[plen] = first_b;
                        }
                        dst = dst_end;
                        i++;
                        break;
                    }
                    if (plen == 7u) {
                        AV_WN64(dst, prev_entry);
                        dst[7] = first_b;
                    } else {
                        gif_dsp_copy_ge8(dst, idx_buf + poff, plen);
                        dst[plen] = first_b;
                    }
                    dst += nlen;
                    uint64_t ne = GIF_LZW_LONG_FLAG |
                                  ((uint64_t)cur_off << GIF_LZW_LONG_OFF_SHIFT) |
                                  ((uint64_t)nlen << GIF_LZW_LONG_LEN_SHIFT) |
                                  first_b;
                    dict[slot++] = ne;
                    prev_entry = ne;
                }
                i++;
            } else {
                ctx->stopped = 1;
                i++;
                break;
            }
        }
    }

    ctx->dst        = dst;
    ctx->prev_entry = prev_entry;
    ctx->slot       = slot;
    return i;
}

static void gif_expand_pal256_c(uint32_t *dst, const uint8_t *idx,
                                const uint32_t *pal, const uint8_t *pal_planar,
                                int width, int all_opaque_alpha)
{
    int x = 0;
    (void)pal_planar;
    (void)all_opaque_alpha;

    /* Load 8 indices in 1 64-bit load, emit 4 packed 64-bit BGRA pairs (Downfall-immune) */
    for (; x + 7 < width; x += 8) {
        uint64_t ix = AV_RL64(idx + x);
        uint64_t p0 = (uint64_t)pal[(uint8_t)ix]        | ((uint64_t)pal[(uint8_t)(ix >> 8)]  << 32);
        uint64_t p1 = (uint64_t)pal[(uint8_t)(ix >> 16)] | ((uint64_t)pal[(uint8_t)(ix >> 24)] << 32);
        uint64_t p2 = (uint64_t)pal[(uint8_t)(ix >> 32)] | ((uint64_t)pal[(uint8_t)(ix >> 40)] << 32);
        uint64_t p3 = (uint64_t)pal[(uint8_t)(ix >> 48)] | ((uint64_t)pal[(uint8_t)(ix >> 56)] << 32);
        AV_WN64(dst + x + 0, p0);
        AV_WN64(dst + x + 2, p1);
        AV_WN64(dst + x + 4, p2);
        AV_WN64(dst + x + 6, p3);
    }
    for (; x < width; x++)
        dst[x] = pal[idx[x]];
}

static void gif_expand_planar_c(uint32_t *dst, const uint8_t *idx,
                                const uint8_t *pal_planar, int width)
{
    const uint8_t *pb = pal_planar;
    const uint8_t *pg = pal_planar + 256;
    const uint8_t *pr = pal_planar + 512;

    for (int x = 0; x < width; x++) {
        uint8_t k = idx[x];
        dst[x] = (0xffu << 24) | ((uint32_t)pr[k] << 16) |
                 ((uint32_t)pg[k] << 8) | pb[k];
    }
}

static void gif_composite_trans_inplace_c(uint32_t *dst, const uint8_t *idx,
                                          const uint32_t *pal, const uint8_t *pal_planar,
                                          int width, int trans_idx)
{
    const uint64_t t64 = (uint64_t)(uint8_t)trans_idx * 0x0101010101010101ULL;
    int x = 0;
    (void)pal_planar;

    for (; x + 7 < width; x += 8) {
        uint64_t ix = AV_RN64(idx + x);
        if (ix == t64)
            continue;
        uint64_t diff = ix ^ t64;
        /* Fast all-opaque check via SWAR zero-byte test */
        if (!(((diff - 0x0101010101010101ULL) & ~diff) & 0x8080808080808080ULL)) {
            uint64_t ixle = AV_RL64(idx + x);
            uint64_t p0 = (uint64_t)pal[(uint8_t)ixle]        | ((uint64_t)pal[(uint8_t)(ixle >> 8)]  << 32);
            uint64_t p1 = (uint64_t)pal[(uint8_t)(ixle >> 16)] | ((uint64_t)pal[(uint8_t)(ixle >> 24)] << 32);
            uint64_t p2 = (uint64_t)pal[(uint8_t)(ixle >> 32)] | ((uint64_t)pal[(uint8_t)(ixle >> 40)] << 32);
            uint64_t p3 = (uint64_t)pal[(uint8_t)(ixle >> 48)] | ((uint64_t)pal[(uint8_t)(ixle >> 56)] << 32);
            AV_WN64(dst + x + 0, p0);
            AV_WN64(dst + x + 2, p1);
            AV_WN64(dst + x + 4, p2);
            AV_WN64(dst + x + 6, p3);
        } else {
            for (int k = 0; k < 8; k++) {
                uint8_t v = idx[x + k];
                if (v != trans_idx)
                    dst[x + k] = pal[v];
            }
        }
    }
    for (; x < width; x++) {
        uint8_t v = idx[x];
        if (v != trans_idx)
            dst[x] = pal[v];
    }
}

static void gif_composite_trans_pal16_inplace_c(uint32_t *dst, const uint8_t *idx,
                                                const uint8_t *pal_planar, int width,
                                                int trans_idx)
{
    const uint8_t *pb = pal_planar;
    const uint8_t *pg = pal_planar + 256;
    const uint8_t *pr = pal_planar + 512;

    for (int x = 0; x < width; x++) {
        uint8_t k = idx[x];
        if (k != trans_idx)
            dst[x] = (0xffu << 24) | ((uint32_t)pr[k] << 16) |
                     ((uint32_t)pg[k] << 8) | pb[k];
    }
}

static void gif_composite_trans_oop_c(uint32_t *dst, const uint32_t *src_prev,
                                      const uint8_t *idx, const uint32_t *pal,
                                      const uint8_t *pal_planar, int width,
                                      int trans_idx)
{
    const uint64_t t64 = (uint64_t)(uint8_t)trans_idx * 0x0101010101010101ULL;
    int x = 0;
    (void)pal_planar;

    for (; x + 7 < width; x += 8) {
        uint64_t ix = AV_RN64(idx + x);
        if (ix == t64) {
            memcpy(dst + x, src_prev + x, 32);
            continue;
        }
        uint64_t diff = ix ^ t64;
        if (!(((diff - 0x0101010101010101ULL) & ~diff) & 0x8080808080808080ULL)) {
            uint64_t ixle = AV_RL64(idx + x);
            uint64_t p0 = (uint64_t)pal[(uint8_t)ixle]        | ((uint64_t)pal[(uint8_t)(ixle >> 8)]  << 32);
            uint64_t p1 = (uint64_t)pal[(uint8_t)(ixle >> 16)] | ((uint64_t)pal[(uint8_t)(ixle >> 24)] << 32);
            uint64_t p2 = (uint64_t)pal[(uint8_t)(ixle >> 32)] | ((uint64_t)pal[(uint8_t)(ixle >> 40)] << 32);
            uint64_t p3 = (uint64_t)pal[(uint8_t)(ixle >> 48)] | ((uint64_t)pal[(uint8_t)(ixle >> 56)] << 32);
            AV_WN64(dst + x + 0, p0);
            AV_WN64(dst + x + 2, p1);
            AV_WN64(dst + x + 4, p2);
            AV_WN64(dst + x + 6, p3);
        } else {
            for (int k = 0; k < 8; k++) {
                uint8_t v = idx[x + k];
                dst[x + k] = (v == trans_idx) ? src_prev[x + k] : pal[v];
            }
        }
    }
    for (; x < width; x++) {
        uint8_t v = idx[x];
        dst[x] = (v == trans_idx) ? src_prev[x] : pal[v];
    }
}

static void gif_fill_u32_c(uint32_t *dst, uint32_t color, int count)
{
    uint64_t c64 = (uint64_t)color | ((uint64_t)color << 32);
    int i = 0;
    for (; i + 7 < count; i += 8) {
        AV_WN64(dst + i + 0, c64);
        AV_WN64(dst + i + 2, c64);
        AV_WN64(dst + i + 4, c64);
        AV_WN64(dst + i + 6, c64);
    }
    for (; i < count; i++)
        dst[i] = color;
}

static void gif_read_palette_c(uint32_t *pal, uint8_t *pal_planar,
                               const uint8_t *src, int count)
{
    uint8_t *pb = pal_planar;
    uint8_t *pg = pal_planar + 256;
    uint8_t *pr = pal_planar + 512;

    for (int i = 0; i < count; i++) {
        uint8_t r = src[i * 3 + 0];
        uint8_t g = src[i * 3 + 1];
        uint8_t b = src[i * 3 + 2];
        pal[i] = (0xffu << 24) | ((uint32_t)r << 16) | ((uint32_t)g << 8) | b;
        pb[i] = b;
        pg[i] = g;
        pr[i] = r;
    }
}

av_cold void ff_gifdsp_init(GifDSPContext *dsp)
{
    dsp->unpack_lzw_codes        = gif_unpack_lzw_codes_c;
    dsp->lzw_decode_rw           = gif_lzw_decode_rw_c;
    dsp->expand_pal256           = gif_expand_pal256_c;
    dsp->expand_pal16            = gif_expand_planar_c;
    dsp->expand_pal32            = gif_expand_planar_c;
    dsp->expand_pal64            = gif_expand_planar_c;
    dsp->composite_trans_inplace       = gif_composite_trans_inplace_c;
    dsp->composite_trans_pal16_inplace = gif_composite_trans_pal16_inplace_c;
    dsp->composite_trans_oop           = gif_composite_trans_oop_c;
    dsp->fill_u32                = gif_fill_u32_c;
    dsp->read_palette            = gif_read_palette_c;

#if ARCH_X86 && HAVE_X86ASM
    ff_gifdsp_init_x86(dsp);
#elif ARCH_AARCH64
    ff_gifdsp_init_aarch64(dsp);
#endif
}
