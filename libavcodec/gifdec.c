/*
 * GIF decoder (high-speed LzwEntry8 + SIMD palette/compositor + frame threading)
 * Copyright (c) 2003 Fabrice Bellard
 * Copyright (c) 2006 Baptiste Coudurier
 * Copyright (c) 2012 Vitaliy E Sugrobov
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

#include "libavutil/attributes.h"
#include "libavutil/intreadwrite.h"
#include "libavutil/macros.h"
#include "libavutil/mem.h"
#include "libavutil/mem_internal.h"
#include "libavutil/opt.h"
#include "avcodec.h"
#include "bytestream.h"
#include "codec_internal.h"
#include "decode.h"
#include "gif.h"
#include "gifdsp.h"
#include "progressframe.h"
#include "thread.h"

/* This value is intentionally set to "transparent white" color.
 * It is much better to have white background instead of black
 * when gif image converted to format which not support transparency.
 */
#if defined(__GNUC__) || defined(__clang__)
#define GIF_LIKELY(x)   __builtin_expect(!!(x), 1)
#define GIF_UNLIKELY(x) __builtin_expect(!!(x), 0)
#else
#define GIF_LIKELY(x)   (x)
#define GIF_UNLIKELY(x) (x)
#endif

#define GIF_TRANSPARENT_COLOR    0x00ffffff
#define GIF_LZW_MAXBITS          12
#define GIF_LZW_MAXCODES         (1 << GIF_LZW_MAXBITS)
#define GIF_IDX_MAX_FAST_PIXELS  (16u * 1024u * 1024u)
#define GIF_SB_BUF_SIZE          4096
#define GIF_SB_BUF_PAD           128
#define GIF_BAND_BYTES           131072
#define GIF_LZW_BATCH            256

/* Packed 8-byte LZW dictionary entry (32 KB total for 4097 entries, 1 cache line/code):
 *   Short string (bit 63 == 0, len in 1..7):
 *     bits  0..55 : string bytes b0..b_{len-1} in forward order (unused upper bytes == 0)
 *     bits 56..63 : len (1..7)
 *   Long string  (bit 63 == 1, len in 8..4095):
 *     bits  0..7  : first_byte (identical byte-0 lane as short strings!)
 *     bits  8..19 : len (8..4095)
 *     bits 20..51 : dst_off (32-bit offset in idx_buf; non-overlapping forward copy!)
 *     bit  63     : 1
 */
#define LZW_SHORT_LEN_SHIFT      56
#define LZW_SHORT_LIMIT          (7ULL << 56)
#define LZW_LONG_FLAG            (1ULL << 63)
#define LZW_LONG_LEN_SHIFT       8
#define LZW_LONG_OFF_SHIFT       20

typedef struct GifLzwState {
    DECLARE_ALIGNED(64, uint64_t, dict)[GIF_LZW_MAXCODES + 1];
    DECLARE_ALIGNED(64, uint8_t,  sb_buf)[GIF_SB_BUF_SIZE + GIF_SB_BUF_PAD];
    DECLARE_ALIGNED(32, uint16_t, codes)[GIF_LZW_BATCH + 16];

    const uint8_t *raw_start;
    const uint8_t *raw_cur;
    const uint8_t *raw_end;
    int sb_len;         /* valid bytes currently in sb_buf */
    int sb_eof;         /* 1 once 0x00 terminator or raw_end reached */
    int bitpos;         /* current bit offset inside sb_buf */

    int codesize;
    int cursize;
    int top_slot;
    int clear_code;
    int end_code;
    int newcodes;
    int slot;
    int oc_valid;
    int stopped;
    uint64_t prev_entry;
    int init_csize;     /* last code_size used to populate dict[0..clear-1] */

    /* Bounded fallback tables only used if width*height > GIF_IDX_MAX_FAST_PIXELS */
    uint16_t fb_prefix[GIF_LZW_MAXCODES];
    uint8_t  fb_suffix[GIF_LZW_MAXCODES];
    uint8_t  fb_stack[GIF_LZW_MAXCODES];
} GifLzwState;

typedef struct GifState {
    const AVClass *class;
    GifDSPContext dsp;
    GifLzwState *lzw;

    /* Single-threaded persistent canvas */
    AVFrame *frame;

    /* Frame-threaded ProgressFrames (canvas state is always post-disposal) */
    ProgressFrame last_frame;
    ProgressFrame cur_frame;
    int prev_is_solid_bg;
    uint32_t prev_solid_color;
    int cur_is_solid_bg;
    uint32_t cur_solid_color;
    int cur_is_restore;

    int screen_width;
    int screen_height;
    int has_global_palette;
    int global_pal_size;
    int bits_per_pixel;
    uint32_t bg_color;
    int background_color_index;
    int transparent_color_index;
    int color_resolution;

    /* Contiguous per-frame index buffer (+64B tail pad) */
    uint8_t *idx_buf;
    unsigned int idx_buf_size;

    /* Single-threaded disposal state */
    int gce_prev_disposal;
    int gce_disposal;
    int gce_l, gce_t, gce_w, gce_h;
    uint8_t *stored_img;
    unsigned int stored_img_size;
    uint32_t stored_bg_color;

    GetByteContext gb;

    DECLARE_ALIGNED(64, uint32_t, global_palette)[256];
    DECLARE_ALIGNED(64, uint8_t,  global_pal_planar)[3 * 256];
    DECLARE_ALIGNED(64, uint32_t, local_palette)[256];
    DECLARE_ALIGNED(64, uint8_t,  local_pal_planar)[3 * 256];

    AVCodecContext *avctx;
    int keyframe;
    int keyframe_ok;
    int trans_color;
} GifState;

/* Exact non-overlapping forward copy for len >= 8 (zero over-read/over-write) */
static av_always_inline void gif_copy_nonoverlap_ge8(uint8_t *dst,
                                                     const uint8_t *src,
                                                     uint32_t len)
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

/* Refill the 4 KB L1-hot coalesced sub-block buffer */
static void gif_lzw_refill_sb(GifLzwState *st)
{
    int byte_pos = st->bitpos >> 3;
    int rem = st->sb_len - byte_pos;
    if (rem > 0 && byte_pos > 0)
        memmove(st->sb_buf, st->sb_buf + byte_pos, (size_t)rem);
    else if (rem < 0)
        rem = 0;

    st->bitpos &= 7;
    st->sb_len = rem;

    if (st->sb_eof) {
        memset(st->sb_buf + st->sb_len, 0, 64);
        return;
    }

    const uint8_t *p   = st->raw_cur;
    const uint8_t *end = st->raw_end;
    uint8_t *dst       = st->sb_buf + st->sb_len;
    int cap            = GIF_SB_BUF_SIZE - st->sb_len;

    while (cap >= 255) {
        if (p >= end) {
            st->sb_eof = 1;
            break;
        }
        int blen = *p++;
        if (blen == 0) {
            st->sb_eof = 1;
            break;
        }
        if (blen == 255 && p + 256 <= end) {
            /* Fast path: full 255-byte sub-block copied in 256B SIMD chunks */
            memcpy(dst, p, 256);
            p   += 255;
            dst += 255;
            cap -= 255;
        } else {
            ptrdiff_t avail = end - p;
            if (blen > avail) {
                if (avail > 0) {
                    memcpy(dst, p, (size_t)avail);
                    dst += avail;
                    p    = end;
                }
                st->sb_eof = 1;
                break;
            }
            memcpy(dst, p, (size_t)blen);
            p   += blen;
            dst += blen;
            cap -= blen;
        }
    }

    st->raw_cur = p;
    st->sb_len  = (int)(dst - st->sb_buf);
    memset(st->sb_buf + st->sb_len, 0, 64);
}

static int gif_lzw_init(GifLzwState *st, int csize,
                        const uint8_t *buf, int buf_size)
{
    if (csize < 1 || csize >= GIF_LZW_MAXBITS)
        return -1;

    st->raw_start = buf;
    st->raw_cur   = buf;
    st->raw_end   = buf + buf_size;
    st->sb_len    = 0;
    st->sb_eof    = 0;
    st->bitpos    = 0;

    st->codesize   = csize;
    st->cursize    = csize + 1;
    st->top_slot   = 1 << st->cursize;
    st->clear_code = 1 << csize;
    st->end_code   = st->clear_code + 1;
    st->newcodes   = st->clear_code + 2;
    st->slot       = st->newcodes;
    st->oc_valid   = 0;
    st->stopped    = 0;
    st->prev_entry = 0;

    /* Pre-populate immutable literal entries 0..clear-1 only when csize changes */
    if (st->init_csize != csize) {
        int lim = st->clear_code;
        for (int i = 0; i < lim; i++)
            st->dict[i] = (1ULL << LZW_SHORT_LEN_SHIFT) | (uint8_t)i;
        st->init_csize = csize;
    }

    gif_lzw_refill_sb(st);
    return 0;
}

static int gif_lzw_skip_tail(GifLzwState *st)
{
    const uint8_t *p   = st->raw_cur;
    const uint8_t *end = st->raw_end;

    if (!st->sb_eof) {
        while (p < end) {
            int blen = *p++;
            if (blen == 0)
                break;
            if (blen > end - p) {
                p = end;
                break;
            }
            p += blen;
        }
        st->raw_cur = p;
        st->sb_eof  = 1;
    }
    return (int)(st->raw_cur - st->raw_start);
}

/* Read a single code scalarly (used for post-CLEAR first code or cursize < 9) */
static av_always_inline int gif_lzw_get_code_one(GifLzwState *st)
{
    int avail_bits = (st->sb_len << 3) - st->bitpos;
    if (avail_bits < st->cursize) {
        if (!st->sb_eof) {
            gif_lzw_refill_sb(st);
            avail_bits = (st->sb_len << 3) - st->bitpos;
        }
        if (avail_bits < st->cursize)
            return -1;
    }
    uint64_t w = AV_RL64(st->sb_buf + (st->bitpos >> 3));
    uint32_t c = (uint32_t)(w >> (st->bitpos & 7)) & ((1u << st->cursize) - 1u);
    st->bitpos += st->cursize;
    return (int)c;
}

/* Unpack up to `want` non-control codes for small code widths (2..8 bits) */
static int gif_unpack_small_codes(const uint8_t *src, int bitpos, int code_bits,
                                  uint16_t *dst, int count, int clear_code)
{
    const uint32_t mask = (1u << code_bits) - 1u;
    const uint32_t cc   = (uint32_t)clear_code;
    for (int i = 0; i < count; i++) {
        uint32_t c = (uint32_t)(AV_RL64(src + (bitpos >> 3)) >> (bitpos & 7)) & mask;
        if ((c & ~1u) == cc)
            return i;
        dst[i] = (uint16_t)c;
        bitpos += code_bits;
    }
    return count;
}

/*
 * Decode LZW bytes into idx_buf[cur_pos .. limit_pos] (advancing up to limit_pos,
 * stopping cleanly at total_pixels, EOI, or invalid code).
 * Returns new offset in idx_buf.
 */
static size_t gif_lzw_decode_chunk(GifLzwState *st, const GifDSPContext *dsp,
                                   uint8_t *idx_buf, size_t cur_pos,
                                   size_t stop_pos, size_t total_pixels)
{
    if (st->stopped || cur_pos >= total_pixels)
        return cur_pos;

    uint64_t *const dict   = st->dict;
    uint16_t *const codes  = st->codes;
    uint8_t *dst           = idx_buf + cur_pos;
    uint8_t *const dst_end = idx_buf + total_pixels;
    uint8_t *const dst_lim = idx_buf + FFMIN(stop_pos, total_pixels);
    const int clear_code   = st->clear_code;
    const int end_code     = st->end_code;
    const int newcodes     = st->newcodes;

    int cursize    = st->cursize;
    int top_slot   = st->top_slot;
    int slot       = st->slot;
    int oc_valid   = st->oc_valid;
    uint64_t prev_entry = st->prev_entry;

    while (dst < dst_lim) {
        /* 1. Handle post-CLEAR / initial code scalarly (once per ~3,800 codes) */
        if (!oc_valid) {
            st->cursize = cursize;
            int c = gif_lzw_get_code_one(st);
            if (c < 0 || c == end_code) {
                st->stopped = 1;
                break;
            }
            if (c == clear_code) {
                cursize  = st->codesize + 1;
                top_slot = 1 << cursize;
                slot     = newcodes;
                continue;
            }
            if (c >= slot) {
                st->stopped = 1;
                break;
            }
            uint64_t e = dict[c];
            *dst++ = (uint8_t)e;
            prev_entry = e;
            oc_valid   = 1;
            if (slot >= top_slot && cursize < GIF_LZW_MAXBITS) {
                top_slot <<= 1;
                cursize++;
            }
            continue;
        }

        /* 2. Ensure enough buffered bits for a batch of up to GIF_LZW_BATCH codes */
        int need_bits  = GIF_LZW_BATCH * cursize;
        int avail_bits = (st->sb_len << 3) - st->bitpos;
        if (avail_bits < need_bits && !st->sb_eof) {
            gif_lzw_refill_sb(st);
            avail_bits = (st->sb_len << 3) - st->bitpos;
        }
        int batch = GIF_LIKELY(avail_bits >= need_bits) ? GIF_LZW_BATCH : (avail_bits / cursize);
        if (GIF_UNLIKELY(batch <= 0)) {
            st->stopped = 1;
            break;
        }
        if (cursize < GIF_LZW_MAXBITS) {
            int until_bump = top_slot - slot;
            if (batch > until_bump)
                batch = until_bump;
        } else if (slot < GIF_LZW_MAXCODES) {
            int until_full = GIF_LZW_MAXCODES - slot;
            if (batch > until_full)
                batch = until_full;
        }
        if (GIF_UNLIKELY(batch <= 0)) {
            st->stopped = 1;
            break;
        }

        /* 3. Decoupled SIMD batch unpack (guaranteed CLEAR-free & EOI-free!) */
        int n;
        if (cursize >= 9)
            n = dsp->unpack_lzw_codes(st->sb_buf, st->bitpos, cursize,
                                      codes, batch, clear_code);
        else
            n = gif_unpack_small_codes(st->sb_buf, st->bitpos, cursize,
                                       codes, batch, clear_code);

        /* 4A. READ-ONLY FAST LOOP when slot == 4096 (50-90% of 1080p/4K frames!)
         *     Zero dict writes, zero c >= slot checks, zero prev_entry updates! */
        if (slot == GIF_LZW_MAXCODES) {
            int i = 0;
            if (GIF_LIKELY((size_t)(dst_lim - dst) >= (size_t)n * 7u)) {
                /* Zero-bounds-check 2x-unrolled short-string superloop! */
                for (; i + 1 < n; i += 2) {
                    uint64_t e0 = dict[codes[i]];
                    uint64_t e1 = dict[codes[i + 1]];
                    if (GIF_LIKELY((int64_t)(e0 | e1) >= 0)) {
                        AV_WN64(dst, e0);
                        dst += (e0 >> LZW_SHORT_LEN_SHIFT);
                        AV_WN64(dst, e1);
                        dst += (e1 >> LZW_SHORT_LEN_SHIFT);
                        continue;
                    }
                    /* At least one of e0, e1 is a long string (>= 8B) */
                    if ((int64_t)e0 >= 0) {
                        uint32_t elen = (uint32_t)(e0 >> LZW_SHORT_LEN_SHIFT);
                        if (GIF_UNLIKELY(dst + elen > dst_end)) {
                            uint32_t rem = (uint32_t)(dst_end - dst);
                            for (uint32_t k = 0; k < rem; k++) dst[k] = (uint8_t)(e0 >> (k * 8));
                            dst = dst_end; i++; goto finish_batch_ro;
                        }
                        AV_WN64(dst, e0);
                        dst += elen;
                    } else {
                        uint32_t elen = (uint32_t)((e0 >> LZW_LONG_LEN_SHIFT) & 0xFFFu);
                        uint32_t eoff = (uint32_t)((e0 >> LZW_LONG_OFF_SHIFT) & 0xFFFFFFFFu);
                        if (GIF_UNLIKELY(dst + elen > dst_end)) {
                            memcpy(dst, idx_buf + eoff, (size_t)(dst_end - dst));
                            dst = dst_end; i++; goto finish_batch_ro;
                        }
                        gif_copy_nonoverlap_ge8(dst, idx_buf + eoff, elen);
                        dst += elen;
                    }
                    if (dst >= dst_lim) { i++; goto finish_batch_ro; }
                    if ((int64_t)e1 >= 0) {
                        uint32_t elen = (uint32_t)(e1 >> LZW_SHORT_LEN_SHIFT);
                        if (GIF_UNLIKELY(dst + elen > dst_end)) {
                            uint32_t rem = (uint32_t)(dst_end - dst);
                            for (uint32_t k = 0; k < rem; k++) dst[k] = (uint8_t)(e1 >> (k * 8));
                            dst = dst_end; i += 2; goto finish_batch_ro;
                        }
                        AV_WN64(dst, e1);
                        dst += elen;
                    } else {
                        uint32_t elen = (uint32_t)((e1 >> LZW_LONG_LEN_SHIFT) & 0xFFFu);
                        uint32_t eoff = (uint32_t)((e1 >> LZW_LONG_OFF_SHIFT) & 0xFFFFFFFFu);
                        if (GIF_UNLIKELY(dst + elen > dst_end)) {
                            memcpy(dst, idx_buf + eoff, (size_t)(dst_end - dst));
                            dst = dst_end; i += 2; goto finish_batch_ro;
                        }
                        gif_copy_nonoverlap_ge8(dst, idx_buf + eoff, elen);
                        dst += elen;
                    }
                    if (dst >= dst_lim || (size_t)(dst_lim - dst) < (size_t)(n - i - 2) * 7u) {
                        i += 2;
                        if (dst >= dst_lim) goto finish_batch_ro;
                        break;
                    }
                }
            }
            for (; i < n; i++) {
                uint64_t e = dict[codes[i]];
                if (GIF_LIKELY((int64_t)e >= 0)) {
                    uint32_t elen = (uint32_t)(e >> LZW_SHORT_LEN_SHIFT);
                    if (GIF_UNLIKELY(dst + elen > dst_end)) {
                        uint32_t rem = (uint32_t)(dst_end - dst);
                        for (uint32_t k = 0; k < rem; k++)
                            dst[k] = (uint8_t)(e >> (k * 8));
                        dst = dst_end;
                        i++;
                        goto finish_batch_ro;
                    }
                    AV_WN64(dst, e);
                    dst += elen;
                } else {
                    uint32_t elen = (uint32_t)((e >> LZW_LONG_LEN_SHIFT) & 0xFFFu);
                    uint32_t eoff = (uint32_t)((e >> LZW_LONG_OFF_SHIFT) & 0xFFFFFFFFu);
                    if (GIF_UNLIKELY(dst + elen > dst_end)) {
                        size_t rem = (size_t)(dst_end - dst);
                        memcpy(dst, idx_buf + eoff, rem);
                        dst = dst_end;
                        i++;
                        goto finish_batch_ro;
                    }
                    gif_copy_nonoverlap_ge8(dst, idx_buf + eoff, elen);
                    dst += elen;
                }
                if (dst >= dst_lim) {
                    i++;
                    goto finish_batch_ro;
                }
            }
finish_batch_ro:
            st->bitpos += i * cursize;
            if (i < n || dst >= dst_lim)
                continue;
            if (n < batch) {
                st->cursize = cursize;
                int ctrl = gif_lzw_get_code_one(st);
                if (ctrl == clear_code) {
                    cursize  = st->codesize + 1;
                    top_slot = 1 << cursize;
                    slot     = newcodes;
                    oc_valid = 0;
                } else {
                    st->stopped = 1;
                    break;
                }
            }
            continue;
        }

        /* 4B. ACTIVE DICTIONARY LOOP (slot < 4096):
         *     Branchless 3-instruction short-string emit + 1-store insert, zero prev_off! */
        int i = 0;
        if (GIF_LIKELY((size_t)(dst_lim - dst) >= (size_t)n * 7u)) {
            for (; i < n; i++) {
                int c = codes[i];
                if (GIF_LIKELY(c < slot)) {
                    uint64_t e = dict[c];
                    uint8_t *cur_dst = dst;
                    if (GIF_LIKELY((int64_t)e >= 0)) {
                        AV_WN64(dst, e);
                        dst += (e >> LZW_SHORT_LEN_SHIFT);
                        if (GIF_LIKELY(prev_entry < LZW_SHORT_LIMIT)) {
                            uint32_t pshift = (uint32_t)(prev_entry >> 53) & 0x38u;
                            dict[slot++] = (prev_entry + (1ULL << LZW_SHORT_LEN_SHIFT)) |
                                           ((uint64_t)(uint8_t)e << pshift);
                        } else {
                            uint32_t plen = ((int64_t)prev_entry >= 0)
                                                ? 7u
                                                : (uint32_t)((prev_entry >> LZW_LONG_LEN_SHIFT) & 0xFFFu);
                            uint32_t poff = (uint32_t)(cur_dst - idx_buf) - plen;
                            dict[slot++] = LZW_LONG_FLAG |
                                           ((uint64_t)poff << LZW_LONG_OFF_SHIFT) |
                                           ((uint64_t)(plen + 1u) << LZW_LONG_LEN_SHIFT) |
                                           (uint8_t)prev_entry;
                        }
                        prev_entry = e;
                        continue;
                    }
                    /* Long string >= 8B: drop to checked path at current i */
                    break;
                }
                /* KwKwK or invalid code: drop to checked path at current i */
                break;
            }
        }

        for (; i < n; i++) {
            int c = codes[i];
            uint8_t *cur_dst = dst;

            if (GIF_LIKELY(c < slot)) {
                uint64_t e = dict[c];
                if (GIF_LIKELY((int64_t)e >= 0)) {
                    uint32_t elen = (uint32_t)(e >> LZW_SHORT_LEN_SHIFT);
                    if (GIF_UNLIKELY(dst + elen > dst_end)) {
                        uint32_t rem = (uint32_t)(dst_end - dst);
                        for (uint32_t k = 0; k < rem; k++)
                            dst[k] = (uint8_t)(e >> (k * 8));
                        dst = dst_end;
                        i++;
                        goto finish_batch_rw;
                    }
                    AV_WN64(dst, e);
                    dst += elen;
                } else {
                    uint32_t elen = (uint32_t)((e >> LZW_LONG_LEN_SHIFT) & 0xFFFu);
                    uint32_t eoff = (uint32_t)((e >> LZW_LONG_OFF_SHIFT) & 0xFFFFFFFFu);
                    if (GIF_UNLIKELY(dst + elen > dst_end)) {
                        size_t rem = (size_t)(dst_end - dst);
                        memcpy(dst, idx_buf + eoff, rem);
                        dst = dst_end;
                        i++;
                        goto finish_batch_rw;
                    }
                    gif_copy_nonoverlap_ge8(dst, idx_buf + eoff, elen);
                    dst += elen;
                }

                if (GIF_LIKELY(prev_entry < LZW_SHORT_LIMIT)) {
                    uint32_t pshift = (uint32_t)(prev_entry >> 53) & 0x38u;
                    dict[slot++] = (prev_entry + (1ULL << LZW_SHORT_LEN_SHIFT)) |
                                   ((uint64_t)(uint8_t)e << pshift);
                } else {
                    uint32_t plen = ((int64_t)prev_entry >= 0)
                                        ? 7u
                                        : (uint32_t)((prev_entry >> LZW_LONG_LEN_SHIFT) & 0xFFFu);
                    uint32_t poff = (uint32_t)(cur_dst - idx_buf) - plen;
                    dict[slot++] = LZW_LONG_FLAG |
                                   ((uint64_t)poff << LZW_LONG_OFF_SHIFT) |
                                   ((uint64_t)(plen + 1u) << LZW_LONG_LEN_SHIFT) |
                                   (uint8_t)prev_entry;
                }
                prev_entry = e;
            } else if (c == slot) {
                uint8_t first_b = (uint8_t)prev_entry;
                if (prev_entry < LZW_SHORT_LIMIT) {
                    uint32_t pshift = (uint32_t)(prev_entry >> 53) & 0x38u;
                    uint64_t ne = (prev_entry + (1ULL << LZW_SHORT_LEN_SHIFT)) |
                                  ((uint64_t)first_b << pshift);
                    uint32_t elen = (uint32_t)(ne >> LZW_SHORT_LEN_SHIFT);
                    dict[slot++] = ne;
                    if (GIF_UNLIKELY(dst + elen > dst_end)) {
                        uint32_t rem = (uint32_t)(dst_end - dst);
                        for (uint32_t k = 0; k < rem; k++)
                            dst[k] = (uint8_t)(ne >> (k * 8));
                        dst = dst_end;
                        i++;
                        goto finish_batch_rw;
                    }
                    AV_WN64(dst, ne);
                    dst += elen;
                    prev_entry = ne;
                } else {
                    uint32_t plen = ((int64_t)prev_entry >= 0)
                                        ? 7u
                                        : (uint32_t)((prev_entry >> LZW_LONG_LEN_SHIFT) & 0xFFFu);
                    uint32_t cur_off = (uint32_t)(cur_dst - idx_buf);
                    uint32_t poff = cur_off - plen;
                    uint32_t nlen = plen + 1u;
                    if (GIF_UNLIKELY(dst + nlen > dst_end)) {
                        size_t rem = (size_t)(dst_end - dst);
                        if (rem <= plen) {
                            memcpy(dst, idx_buf + poff, rem);
                        } else {
                            memcpy(dst, idx_buf + poff, plen);
                            dst[plen] = first_b;
                        }
                        dst = dst_end;
                        i++;
                        goto finish_batch_rw;
                    }
                    if (plen == 7u) {
                        AV_WN64(dst, prev_entry);
                        dst[7] = first_b;
                    } else {
                        gif_copy_nonoverlap_ge8(dst, idx_buf + poff, plen);
                        dst[plen] = first_b;
                    }
                    dst += nlen;
                    uint64_t ne = LZW_LONG_FLAG |
                                  ((uint64_t)cur_off << LZW_LONG_OFF_SHIFT) |
                                  ((uint64_t)nlen << LZW_LONG_LEN_SHIFT) |
                                  first_b;
                    dict[slot++] = ne;
                    prev_entry = ne;
                }
            } else {
                st->stopped = 1;
                i++;
                goto finish_batch_rw;
            }

            if (dst >= dst_lim) {
                i++;
                goto finish_batch_rw;
            }
        }

finish_batch_rw:
        st->bitpos += i * cursize;
        if (slot >= top_slot && cursize < GIF_LZW_MAXBITS) {
            top_slot <<= 1;
            cursize++;
        }
        if (st->stopped)
            break;
        if (i < n || dst >= dst_lim)
            continue;
        if (n < batch) {
            st->cursize = cursize;
            int ctrl = gif_lzw_get_code_one(st);
            if (ctrl == clear_code) {
                cursize  = st->codesize + 1;
                top_slot = 1 << cursize;
                slot     = newcodes;
                oc_valid = 0;
            } else {
                st->stopped = 1;
                break;
            }
        }
    }

    st->cursize    = cursize;
    st->top_slot   = top_slot;
    st->slot       = slot;
    st->oc_valid   = oc_valid;
    st->prev_entry = prev_entry;
    return (size_t)(dst - idx_buf);
}

/* Bounded strip fallback for adversarial giant frames (> 16 MPix) */
static int gif_lzw_decode_row_fallback(GifLzwState *st, uint8_t *row, int width,
                                       int *p_sp_rem, int *p_oc, int *p_fc)
{
    int l = width;
    uint8_t *sp = st->fb_stack + *p_sp_rem;
    int oc = *p_oc;
    int fc = *p_fc;

    if (st->stopped)
        return 0;

    for (;;) {
        while (sp > st->fb_stack) {
            *row++ = *(--sp);
            if (--l == 0)
                goto done;
        }
        int c = gif_lzw_get_code_one(st);
        if (c < 0 || c == st->end_code) {
            st->stopped = 1;
            break;
        }
        if (c == st->clear_code) {
            st->cursize  = st->codesize + 1;
            st->top_slot = 1 << st->cursize;
            st->slot     = st->newcodes;
            fc = oc = -1;
            continue;
        }
        int code = c;
        if (code == st->slot && fc >= 0) {
            *sp++ = (uint8_t)fc;
            code = oc;
        } else if (code >= st->slot) {
            st->stopped = 1;
            break;
        }
        while (code >= st->newcodes) {
            *sp++ = st->fb_suffix[code];
            code  = st->fb_prefix[code];
        }
        *sp++ = (uint8_t)code;
        if (st->slot < st->top_slot && oc >= 0) {
            st->fb_suffix[st->slot] = (uint8_t)code;
            st->fb_prefix[st->slot++] = (uint16_t)oc;
        }
        fc = code;
        oc = c;
        if (st->slot >= st->top_slot && st->cursize < GIF_LZW_MAXBITS) {
            st->top_slot <<= 1;
            st->cursize++;
        }
    }
done:
    *p_sp_rem = (int)(sp - st->fb_stack);
    *p_oc     = oc;
    *p_fc     = fc;
    return width - l;
}

static void gif_fill(const GifDSPContext *dsp, AVFrame *picture, uint32_t color)
{
    const ptrdiff_t linesize = picture->linesize[0];
    uint8_t *py = picture->data[0];
    const int w = picture->width;
    const int h = picture->height;

    if (linesize == (ptrdiff_t)w * 4) {
        dsp->fill_u32((uint32_t *)py, color, w * h);
        return;
    }
    for (int y = 0; y < h; y++) {
        dsp->fill_u32((uint32_t *)py, color, w);
        py += linesize;
    }
}

static void gif_fill_rect(const GifDSPContext *dsp, AVFrame *picture,
                          uint32_t color, int l, int t, int w, int h)
{
    const ptrdiff_t linesize = picture->linesize[0];
    uint8_t *py = picture->data[0] + (ptrdiff_t)t * linesize;

    for (int y = 0; y < h; y++) {
        dsp->fill_u32(((uint32_t *)py) + l, color, w);
        py += linesize;
    }
}

static void gif_copy_rect_packed(const uint8_t *src, ptrdiff_t src_linesize,
                                 uint8_t *dst_packed, int l, int t, int w, int h)
{
    const uint8_t *sp = src + (ptrdiff_t)t * src_linesize + (ptrdiff_t)l * 4;
    const size_t row_bytes = (size_t)w * 4;
    for (int y = 0; y < h; y++) {
        memcpy(dst_packed + (size_t)y * row_bytes, sp, row_bytes);
        sp += src_linesize;
    }
}

static void gif_restore_rect_packed(const uint8_t *src_packed, uint8_t *dst,
                                    ptrdiff_t dst_linesize, int l, int t, int w, int h)
{
    uint8_t *dp = dst + (ptrdiff_t)t * dst_linesize + (ptrdiff_t)l * 4;
    const size_t row_bytes = (size_t)w * 4;
    for (int y = 0; y < h; y++) {
        memcpy(dp, src_packed + (size_t)y * row_bytes, row_bytes);
        dp += dst_linesize;
    }
}

/* Copy only pixels OUTSIDE active rect (l, t, pw, h) from src -> dst */
static void gif_copy_outside_rect(const AVFrame *src, AVFrame *dst,
                                  int l, int t, int pw, int h)
{
    const int sw = dst->width;
    const int sh = dst->height;
    const ptrdiff_t sls = src->linesize[0];
    const ptrdiff_t dls = dst->linesize[0];
    const size_t full_row = (size_t)sw * 4;

    /* Top strip: rows 0..t-1 */
    for (int y = 0; y < t; y++)
        memcpy(dst->data[0] + (ptrdiff_t)y * dls,
               src->data[0] + (ptrdiff_t)y * sls, full_row);

    /* Left and right strips inside rows t..t+h-1 */
    if (l > 0 || l + pw < sw) {
        const size_t lbytes = (size_t)l * 4;
        const size_t rbytes = (size_t)(sw - (l + pw)) * 4;
        const ptrdiff_t roff = (ptrdiff_t)(l + pw) * 4;
        for (int y = t; y < t + h; y++) {
            const uint8_t *sp = src->data[0] + (ptrdiff_t)y * sls;
            uint8_t *dp       = dst->data[0] + (ptrdiff_t)y * dls;
            if (lbytes)
                memcpy(dp, sp, lbytes);
            if (rbytes)
                memcpy(dp + roff, sp + roff, rbytes);
        }
    }

    /* Bottom strip: rows t+h..sh-1 */
    for (int y = t + h; y < sh; y++)
        memcpy(dst->data[0] + (ptrdiff_t)y * dls,
               src->data[0] + (ptrdiff_t)y * sls, full_row);
}

static av_always_inline void gif_composite_row(const GifDSPContext *dsp,
                                               uint32_t *dst_row,
                                               const uint32_t *prev_row,
                                               const uint8_t *idx_row,
                                               const uint32_t *pal,
                                               const uint8_t *pal_planar,
                                               int pw, int trans_idx,
                                               int code_size, int all_opaque_alpha)
{
    if (trans_idx < 0) {
        if (all_opaque_alpha && code_size <= 4) {
            dsp->expand_pal16(dst_row, idx_row, pal_planar, pw);
        } else if (all_opaque_alpha && code_size <= 5) {
            dsp->expand_pal32(dst_row, idx_row, pal_planar, pw);
        } else if (all_opaque_alpha && code_size <= 6 && ARCH_AARCH64) {
            dsp->expand_pal64(dst_row, idx_row, pal_planar, pw);
        } else {
            dsp->expand_pal256(dst_row, idx_row, pal, pal_planar, pw, all_opaque_alpha);
        }
    } else if (prev_row) {
        dsp->composite_trans_oop(dst_row, prev_row, idx_row, pal,
                                 all_opaque_alpha ? pal_planar : NULL, pw, trans_idx);
    } else if (all_opaque_alpha && code_size <= 4) {
        dsp->composite_trans_pal16_inplace(dst_row, idx_row, pal_planar, pw, trans_idx);
    } else {
        dsp->composite_trans_inplace(dst_row, idx_row, pal,
                                     all_opaque_alpha ? pal_planar : NULL, pw, trans_idx);
    }
}

/* Composite `nb_rows` non-interlaced rows starting at `row_start` */
static void gif_composite_linear_band(const GifDSPContext *dsp,
                                      AVFrame *frame, const AVFrame *prev_frame,
                                      const uint8_t *idx_buf, int width,
                                      int left, int top, int pw,
                                      int row_start, int row_end,
                                      const uint32_t *pal, const uint8_t *pal_planar,
                                      int trans_idx, int code_size, int all_opaque_alpha)
{
    const ptrdiff_t dls = frame->linesize[0];
    const ptrdiff_t pls = prev_frame ? prev_frame->linesize[0] : 0;

    for (int y = row_start; y < row_end; y++) {
        uint32_t *dst_row = (uint32_t *)(frame->data[0] + (ptrdiff_t)(top + y) * dls) + left;
        const uint32_t *prev_row = prev_frame
            ? (const uint32_t *)(prev_frame->data[0] + (ptrdiff_t)(top + y) * pls) + left
            : NULL;
        gif_composite_row(dsp, dst_row, prev_row, idx_buf + (size_t)y * width,
                          pal, pal_planar, pw, trans_idx, code_size, all_opaque_alpha);
    }
}

/* Composite up to `rows_done` interlaced rows using 4-pass outer loops */
static void gif_composite_interlaced(const GifDSPContext *dsp,
                                     AVFrame *frame, const AVFrame *prev_frame,
                                     const uint8_t *idx_buf, int width,
                                     int left, int top, int pw, int height,
                                     int rows_done,
                                     const uint32_t *pal, const uint8_t *pal_planar,
                                     int trans_idx, int code_size, int all_opaque_alpha)
{
    static const int pass_start[4] = { 0, 4, 2, 1 };
    static const int pass_step[4]  = { 8, 8, 4, 2 };
    const ptrdiff_t dls = frame->linesize[0];
    const ptrdiff_t pls = prev_frame ? prev_frame->linesize[0] : 0;
    int src_row = 0;

    for (int pass = 0; pass < 4 && src_row < rows_done; pass++) {
        for (int y = pass_start[pass]; y < height && src_row < rows_done; y += pass_step[pass]) {
            uint32_t *dst_row = (uint32_t *)(frame->data[0] + (ptrdiff_t)(top + y) * dls) + left;
            const uint32_t *prev_row = prev_frame
                ? (const uint32_t *)(prev_frame->data[0] + (ptrdiff_t)(top + y) * pls) + left
                : NULL;
            gif_composite_row(dsp, dst_row, prev_row, idx_buf + (size_t)src_row * width,
                              pal, pal_planar, pw, trans_idx, code_size, all_opaque_alpha);
            src_row++;
        }
    }
}

/* Fill any rows not overwritten if a full-screen keyframe LZW stream truncated early */
static void gif_fill_missing_rows(const GifDSPContext *dsp, AVFrame *frame,
                                  uint32_t color, int height, int rows_done,
                                  int is_interleaved)
{
    const ptrdiff_t dls = frame->linesize[0];
    const int sw = frame->width;

    if (!is_interleaved) {
        for (int y = rows_done; y < height; y++)
            dsp->fill_u32((uint32_t *)(frame->data[0] + (ptrdiff_t)y * dls), color, sw);
    } else {
        static const int pass_start[4] = { 0, 4, 2, 1 };
        static const int pass_step[4]  = { 8, 8, 4, 2 };
        int src_row = 0;
        for (int pass = 0; pass < 4; pass++) {
            for (int y = pass_start[pass]; y < height; y += pass_step[pass]) {
                if (src_row >= rows_done)
                    dsp->fill_u32((uint32_t *)(frame->data[0] + (ptrdiff_t)y * dls), color, sw);
                src_row++;
            }
        }
    }
}

static int gif_read_extension(GifState *s)
{
    int ext_code, ext_len, gce_flags, gce_transparent_index;

    if (bytestream2_get_bytes_left(&s->gb) < 2)
        return AVERROR_INVALIDDATA;

    ext_code = bytestream2_get_byteu(&s->gb);
    ext_len  = bytestream2_get_byteu(&s->gb);

    ff_dlog(s->avctx, "ext_code=0x%x len=%d\n", ext_code, ext_len);

    switch (ext_code) {
    case GIF_GCE_EXT_LABEL:
        if (ext_len != 4)
            goto discard_ext;

        if (bytestream2_get_bytes_left(&s->gb) < 5)
            return AVERROR_INVALIDDATA;

        gce_flags = bytestream2_get_byteu(&s->gb);
        bytestream2_skipu(&s->gb, 2);
        gce_transparent_index = bytestream2_get_byteu(&s->gb);
        if (gce_flags & 0x01)
            s->transparent_color_index = gce_transparent_index;
        else
            s->transparent_color_index = -1;
        s->gce_disposal = (gce_flags >> 2) & 0x7;

        ff_dlog(s->avctx, "gce_flags=%x tcolor=%d disposal=%d\n",
                gce_flags, s->transparent_color_index, s->gce_disposal);

        if (s->gce_disposal > 3) {
            s->gce_disposal = GCE_DISPOSAL_NONE;
            ff_dlog(s->avctx, "invalid value in gce_disposal (%d). Using default value of 0.\n", ext_len);
        }

        ext_len = bytestream2_get_byteu(&s->gb);
        break;
    }

discard_ext:
    while (ext_len) {
        if (bytestream2_get_bytes_left(&s->gb) < ext_len + 1)
            return AVERROR_INVALIDDATA;
        bytestream2_skipu(&s->gb, ext_len);
        ext_len = bytestream2_get_byteu(&s->gb);
    }
    return 0;
}

static int gif_read_header1(GifState *s)
{
    uint8_t sig[6];
    int v, n;
    int background_color_index;

    if (bytestream2_get_bytes_left(&s->gb) < 13)
        return AVERROR_INVALIDDATA;

    bytestream2_get_bufferu(&s->gb, sig, 6);
    if (memcmp(sig, gif87a_sig, 6) && memcmp(sig, gif89a_sig, 6))
        return AVERROR_INVALIDDATA;

    s->transparent_color_index = -1;
    s->screen_width  = bytestream2_get_le16u(&s->gb);
    s->screen_height = bytestream2_get_le16u(&s->gb);

    v = bytestream2_get_byteu(&s->gb);
    s->color_resolution   = ((v & 0x70) >> 4) + 1;
    s->has_global_palette = (v & 0x80);
    s->bits_per_pixel     = (v & 0x07) + 1;
    background_color_index = bytestream2_get_byteu(&s->gb);
    n = bytestream2_get_byteu(&s->gb);
    if (n) {
        s->avctx->sample_aspect_ratio.num = n + 15;
        s->avctx->sample_aspect_ratio.den = 64;
    }

    if (s->has_global_palette) {
        s->background_color_index = background_color_index;
        n = 1 << s->bits_per_pixel;
        s->global_pal_size = n;
        if (bytestream2_get_bytes_left(&s->gb) < n * 3)
            return AVERROR_INVALIDDATA;

        if (n < 256)
            memset(s->global_palette + n, 0, (size_t)(256 - n) * sizeof(uint32_t));
        s->dsp.read_palette(s->global_palette, s->global_pal_planar, s->gb.buffer, n);
        bytestream2_skipu(&s->gb, n * 3);
        s->bg_color = s->global_palette[s->background_color_index];
    } else {
        s->background_color_index = -1;
        s->global_pal_size = 0;
    }

    return 0;
}

typedef struct GifImageDesc {
    int left, top, width, height, pw;
    int is_interleaved;
    int has_local_palette;
    int pal_size;
    int code_size;
    const uint32_t *pal;
    const uint8_t  *pal_planar;
} GifImageDesc;

static int gif_parse_to_image(GifState *s, GifImageDesc *desc)
{
    while (bytestream2_get_bytes_left(&s->gb) > 0) {
        int code = bytestream2_get_byte(&s->gb);
        int ret;

        switch (code) {
        case GIF_IMAGE_SEPARATOR: {
            int flags, bpp;
            if (bytestream2_get_bytes_left(&s->gb) < 9)
                return AVERROR_INVALIDDATA;

            desc->left   = bytestream2_get_le16u(&s->gb);
            desc->top    = bytestream2_get_le16u(&s->gb);
            desc->width  = bytestream2_get_le16u(&s->gb);
            desc->height = bytestream2_get_le16u(&s->gb);
            flags        = bytestream2_get_byteu(&s->gb);
            desc->is_interleaved    = flags & 0x40;
            desc->has_local_palette = flags & 0x80;
            bpp = (flags & 0x07) + 1;

            if (desc->has_local_palette) {
                int pal_size = 1 << bpp;
                if (bytestream2_get_bytes_left(&s->gb) < pal_size * 3)
                    return AVERROR_INVALIDDATA;
                if (pal_size < 256)
                    memset(s->local_palette + pal_size, 0,
                           (size_t)(256 - pal_size) * sizeof(uint32_t));
                s->dsp.read_palette(s->local_palette, s->local_pal_planar,
                                    s->gb.buffer, pal_size);
                bytestream2_skipu(&s->gb, pal_size * 3);
                desc->pal        = s->local_palette;
                desc->pal_planar = s->local_pal_planar;
                desc->pal_size   = pal_size;
            } else {
                if (!s->has_global_palette) {
                    av_log(s->avctx, AV_LOG_ERROR,
                           "picture doesn't have either global or local palette.\n");
                    return AVERROR_INVALIDDATA;
                }
                desc->pal        = s->global_palette;
                desc->pal_planar = s->global_pal_planar;
                desc->pal_size   = s->global_pal_size;
            }

            if (!desc->width || desc->width > s->screen_width) {
                av_log(s->avctx, AV_LOG_WARNING,
                       "Invalid image width: %d, truncating.\n", desc->width);
                desc->width = s->screen_width;
            }
            if (desc->left >= s->screen_width) {
                av_log(s->avctx, AV_LOG_ERROR, "Invalid left position: %d.\n", desc->left);
                return AVERROR_INVALIDDATA;
            }
            if (!desc->height || desc->height > s->screen_height) {
                av_log(s->avctx, AV_LOG_WARNING,
                       "Invalid image height: %d, truncating.\n", desc->height);
                desc->height = s->screen_height;
            }
            if (desc->top >= s->screen_height) {
                av_log(s->avctx, AV_LOG_ERROR, "Invalid top position: %d.\n", desc->top);
                return AVERROR_INVALIDDATA;
            }
            if (desc->left + desc->width > s->screen_width) {
                desc->pw = s->screen_width - desc->left;
                av_log(s->avctx, AV_LOG_WARNING, "Image too wide by %d, truncating.\n",
                       desc->left + desc->width - s->screen_width);
            } else {
                desc->pw = desc->width;
            }
            if (desc->top + desc->height > s->screen_height) {
                av_log(s->avctx, AV_LOG_WARNING, "Image too high by %d, truncating.\n",
                       desc->top + desc->height - s->screen_height);
                desc->height = s->screen_height - desc->top;
            }

            if (bytestream2_get_bytes_left(&s->gb) < 2)
                return AVERROR_INVALIDDATA;
            desc->code_size = bytestream2_get_byteu(&s->gb);
            if (desc->code_size < 1 || desc->code_size >= GIF_LZW_MAXBITS) {
                av_log(s->avctx, AV_LOG_ERROR, "LZW init failed\n");
                return AVERROR_INVALIDDATA;
            }
            return 0;
        }
        case GIF_EXTENSION_INTRODUCER:
            if ((ret = gif_read_extension(s)) < 0)
                return ret;
            break;
        case GIF_TRAILER:
            return AVERROR_EOF;
        default:
            return AVERROR_INVALIDDATA;
        }
    }
    return AVERROR_EOF;
}

static av_cold int gif_decode_init(AVCodecContext *avctx)
{
    GifState *s = avctx->priv_data;

    s->avctx = avctx;
    s->transparent_color_index = -1;
    s->gce_disposal = GCE_DISPOSAL_NONE;
    avctx->pix_fmt = AV_PIX_FMT_RGB32;
    ff_gifdsp_init(&s->dsp);

    s->frame = av_frame_alloc();
    if (!s->frame)
        return AVERROR(ENOMEM);

    s->lzw = av_malloc(sizeof(*s->lzw));
    if (!s->lzw)
        return AVERROR(ENOMEM);
    s->lzw->init_csize = -1;

    return 0;
}

#if HAVE_THREADS
static int gif_update_thread_context(AVCodecContext *dst, const AVCodecContext *src)
{
    GifState *psrc = src->priv_data;
    GifState *pdst = dst->priv_data;

    if (dst == src)
        return 0;

    pdst->screen_width           = psrc->screen_width;
    pdst->screen_height          = psrc->screen_height;
    pdst->has_global_palette     = psrc->has_global_palette;
    pdst->global_pal_size        = psrc->global_pal_size;
    pdst->bits_per_pixel         = psrc->bits_per_pixel;
    pdst->bg_color               = psrc->bg_color;
    pdst->background_color_index = psrc->background_color_index;
    pdst->color_resolution       = psrc->color_resolution;
    pdst->keyframe_ok            = psrc->keyframe_ok;
    pdst->transparent_color_index = -1;
    pdst->gce_disposal           = GCE_DISPOSAL_NONE;

    if (psrc->has_global_palette) {
        memcpy(pdst->global_palette, psrc->global_palette, sizeof(pdst->global_palette));
        memcpy(pdst->global_pal_planar, psrc->global_pal_planar, sizeof(pdst->global_pal_planar));
    }

    pdst->prev_is_solid_bg = psrc->cur_is_solid_bg;
    pdst->prev_solid_color = psrc->cur_solid_color;
    if (psrc->cur_is_solid_bg) {
        ff_progress_frame_unref(&pdst->last_frame);
    } else {
        const ProgressFrame *next_ref =
            psrc->cur_is_restore
                ? &psrc->last_frame
                : &psrc->cur_frame;
        ff_progress_frame_replace(&pdst->last_frame, next_ref);
    }
    return 0;
}
#endif

static int gif_decode_frame_mt(AVCodecContext *avctx, AVFrame *rframe,
                               int *got_frame, GifState *s, const GifImageDesc *desc)
{
    const int full_opaque = (desc->left == 0 && desc->top == 0 &&
                             desc->pw == s->screen_width &&
                             desc->height == s->screen_height &&
                             s->transparent_color_index < 0);
    const int trans_idx = s->transparent_color_index;
    const int disposal  = s->gce_disposal;
    const int all_opaque_alpha = ((1 << desc->code_size) <= desc->pal_size);
    const uint32_t kf_fill_color = (trans_idx < 0 && s->has_global_palette)
                                       ? s->bg_color : (uint32_t)s->trans_color;
    const uint32_t bg_disp_color = (trans_idx >= 0)
                                       ? (uint32_t)s->trans_color : s->bg_color;
    const uint64_t total_pixels64 = (uint64_t)desc->width * desc->height;
    int ret;

    /* Prepare output buffer & next-frame post-disposal canvas before finish_setup */
    ff_progress_frame_unref(&s->cur_frame);
    int next_solid_bg = 0;
    uint32_t next_solid_col = 0;

    if (disposal == GCE_DISPOSAL_NONE || disposal == GCE_DISPOSAL_INPLACE) {
        ret = ff_progress_frame_get_buffer(avctx, &s->cur_frame, AV_GET_BUFFER_FLAG_REF);
        if (ret < 0)
            return ret;
        ret = av_frame_ref(rframe, s->cur_frame.f);
        if (ret < 0) {
            ff_progress_frame_unref(&s->cur_frame);
            return ret;
        }
    } else if (disposal == GCE_DISPOSAL_RESTORE) {
        ret = ff_thread_get_buffer(avctx, rframe, 0);
        if (ret < 0)
            return ret;
        if (s->keyframe) {
            /* Frame 0 RESTORE restores back to the post-keyframe-fill canvas */
            next_solid_bg  = 1;
            next_solid_col = kf_fill_color;
        } else if (s->prev_is_solid_bg) {
            next_solid_bg  = 1;
            next_solid_col = s->prev_solid_color;
        }
    } else { /* GCE_DISPOSAL_BACKGROUND */
        ret = ff_thread_get_buffer(avctx, rframe, 0);
        if (ret < 0)
            return ret;
        if (desc->left == 0 && desc->top == 0 &&
            desc->pw == s->screen_width && desc->height == s->screen_height) {
            next_solid_bg  = 1;
            next_solid_col = bg_disp_color;
        } else {
            ret = ff_progress_frame_get_buffer(avctx, &s->cur_frame, AV_GET_BUFFER_FLAG_REF);
            if (ret < 0)
                return ret;
        }
    }

    rframe->pict_type = s->keyframe ? AV_PICTURE_TYPE_I : AV_PICTURE_TYPE_P;
    rframe->flags     = AV_FRAME_FLAG_KEY * s->keyframe;
    s->keyframe_ok   |= !!s->keyframe;
    s->cur_is_solid_bg = next_solid_bg;
    s->cur_solid_color = next_solid_col;
    s->cur_is_restore  = (disposal == GCE_DISPOSAL_RESTORE && !s->keyframe);
    s->transparent_color_index = -1;
    s->gce_disposal   = GCE_DISPOSAL_NONE;

    /* Release next worker thread immediately so LZW runs 100% in parallel! */
    ff_thread_finish_setup(avctx);

    /* STAGE 1: Parallel independent LZW decode into thread-local idx_buf */
    if (gif_lzw_init(s->lzw, desc->code_size, s->gb.buffer,
                     bytestream2_get_bytes_left(&s->gb)) < 0) {
        if (s->cur_frame.f)
            ff_progress_frame_report(&s->cur_frame, INT_MAX);
        return AVERROR_INVALIDDATA;
    }

    int rows_done = 0;
    int truncated = 0;
    int use_fast = (total_pixels64 <= GIF_IDX_MAX_FAST_PIXELS);
    if (use_fast) {
        av_fast_malloc(&s->idx_buf, &s->idx_buf_size, (size_t)total_pixels64 + 64);
        if (!s->idx_buf) {
            if (s->cur_frame.f)
                ff_progress_frame_report(&s->cur_frame, INT_MAX);
            return AVERROR(ENOMEM);
        }
        size_t decoded = gif_lzw_decode_chunk(s->lzw, &s->dsp, s->idx_buf,
                                              0, (size_t)total_pixels64,
                                              (size_t)total_pixels64);
        rows_done = (int)(decoded / (size_t)desc->width);
        truncated = (decoded < total_pixels64);
        if (truncated && (decoded % (size_t)desc->width))
            av_log(s->avctx, AV_LOG_ERROR, "LZW decode failed\n");
    }

    /* STAGE 2: Row-band pipelined compositing!
     * Reporting progress in 128-row bands allows Frame k+1 to start compositing
     * rows 0..127 immediately while Frame k is still compositing rows 128..1079! */
    const int sh = s->screen_height;
    const int report_rows = (disposal == GCE_DISPOSAL_NONE || disposal == GCE_DISPOSAL_INPLACE) &&
                            s->cur_frame.f != NULL;
    const int pipe_linear = (use_fast && !desc->is_interleaved && !truncated &&
                             !s->keyframe && !s->prev_is_solid_bg &&
                             !full_opaque && s->last_frame.f != NULL &&
                             desc->left >= 0 && desc->top >= 0 &&
                             desc->pw > 0 && desc->height > 0 &&
                             desc->left + desc->pw <= s->screen_width &&
                             desc->top + desc->height <= sh);

    if (pipe_linear) {
        const AVFrame *prev_f = s->last_frame.f;
        const int sw = s->screen_width;
        const int rect_top = desc->top;
        const int rect_bot = desc->top + desc->height;
        const int left = desc->left;
        const int right_x = desc->left + desc->pw;
        const size_t full_row_bytes  = (size_t)sw * 4;
        const size_t left_bytes      = (size_t)left * 4;
        const size_t right_bytes     = (size_t)(sw - right_x) * 4;
        const ptrdiff_t sls = prev_f->linesize[0];
        const ptrdiff_t dls = rframe->linesize[0];
        if (prev_f->width != rframe->width || prev_f->height != rframe->height)
            goto non_pipe_path;
        const AVFrame *oop_src = (trans_idx >= 0) ? prev_f : NULL;
        for (int y0 = 0; y0 < sh; y0 += 128) {
            int y1 = FFMIN(sh, y0 + 128);
            int by0 = FFMAX(y0, rect_top);
            int by1 = FFMIN(y1, rect_bot);
            ff_progress_frame_await(&s->last_frame, y1);
            if (by0 >= by1) {
                for (int y = y0; y < y1; y++)
                    memcpy(rframe->data[0] + (ptrdiff_t)y * dls,
                           prev_f->data[0] + (ptrdiff_t)y * sls, full_row_bytes);
            } else {
                for (int y = y0; y < by0; y++)
                    memcpy(rframe->data[0] + (ptrdiff_t)y * dls,
                           prev_f->data[0] + (ptrdiff_t)y * sls, full_row_bytes);
                if (left_bytes || right_bytes) {
                    for (int y = by0; y < by1; y++) {
                        uint8_t *dst_r = rframe->data[0] + (ptrdiff_t)y * dls;
                        const uint8_t *src_r = prev_f->data[0] + (ptrdiff_t)y * sls;
                        if (left_bytes)
                            memcpy(dst_r, src_r, left_bytes);
                        if (right_bytes)
                            memcpy(dst_r + (size_t)right_x * 4, src_r + (size_t)right_x * 4, right_bytes);
                    }
                }
                gif_composite_linear_band(&s->dsp, rframe, oop_src, s->idx_buf, desc->width,
                                          left, rect_top, desc->pw,
                                          by0 - rect_top, by1 - rect_top,
                                          desc->pal, desc->pal_planar,
                                          trans_idx, desc->code_size, all_opaque_alpha);
                for (int y = by1; y < y1; y++)
                    memcpy(rframe->data[0] + (ptrdiff_t)y * dls,
                           prev_f->data[0] + (ptrdiff_t)y * sls, full_row_bytes);
            }
            if (report_rows)
                ff_progress_frame_report(&s->cur_frame, y1);
        }
    } else {
non_pipe_path: ;
        const AVFrame *prev_f = NULL;
        if (!s->keyframe && !s->prev_is_solid_bg && (!full_opaque || truncated) &&
            s->last_frame.f != NULL) {
            ff_progress_frame_await(&s->last_frame, sh);
            if (s->last_frame.f->width == rframe->width &&
                s->last_frame.f->height == rframe->height)
                prev_f = s->last_frame.f;
        }

        if (s->keyframe) {
            if (!full_opaque)
                gif_fill(&s->dsp, rframe, kf_fill_color);
            if (use_fast) {
                if (desc->is_interleaved) {
                    gif_composite_interlaced(&s->dsp, rframe, NULL, s->idx_buf, desc->width,
                                             desc->left, desc->top, desc->pw, desc->height,
                                             rows_done, desc->pal, desc->pal_planar,
                                             trans_idx, desc->code_size, all_opaque_alpha);
                } else if (report_rows && desc->top == 0 && desc->height == sh && !truncated) {
                    for (int y0 = 0; y0 < sh; y0 += 128) {
                        int y1 = FFMIN(sh, y0 + 128);
                        gif_composite_linear_band(&s->dsp, rframe, NULL, s->idx_buf, desc->width,
                                                  desc->left, 0, desc->pw, y0, y1,
                                                  desc->pal, desc->pal_planar,
                                                  trans_idx, desc->code_size, all_opaque_alpha);
                        ff_progress_frame_report(&s->cur_frame, y1);
                    }
                } else {
                    gif_composite_linear_band(&s->dsp, rframe, NULL, s->idx_buf, desc->width,
                                              desc->left, desc->top, desc->pw, 0, rows_done,
                                              desc->pal, desc->pal_planar,
                                              trans_idx, desc->code_size, all_opaque_alpha);
                }
                if (full_opaque && truncated)
                    gif_fill_missing_rows(&s->dsp, rframe, kf_fill_color, desc->height,
                                          rows_done, desc->is_interleaved);
            }
        } else if (s->prev_is_solid_bg) {
            if (!full_opaque)
                gif_fill(&s->dsp, rframe, s->prev_solid_color);
            if (use_fast) {
                if (desc->is_interleaved)
                    gif_composite_interlaced(&s->dsp, rframe, NULL, s->idx_buf, desc->width,
                                             desc->left, desc->top, desc->pw, desc->height,
                                             rows_done, desc->pal, desc->pal_planar,
                                             trans_idx, desc->code_size, all_opaque_alpha);
                else
                    gif_composite_linear_band(&s->dsp, rframe, NULL, s->idx_buf, desc->width,
                                              desc->left, desc->top, desc->pw, 0, rows_done,
                                              desc->pal, desc->pal_planar,
                                              trans_idx, desc->code_size, all_opaque_alpha);
                if (full_opaque && truncated)
                    gif_fill_missing_rows(&s->dsp, rframe, s->prev_solid_color, desc->height,
                                          rows_done, desc->is_interleaved);
            }
        } else {
            if (prev_f) {
                if (!full_opaque || truncated) {
                    if (truncated)
                        av_frame_copy(rframe, prev_f);
                    else
                        gif_copy_outside_rect(prev_f, rframe, desc->left, desc->top,
                                              desc->pw, desc->height);
                }
            } else if (!full_opaque || truncated) {
                gif_fill(&s->dsp, rframe, kf_fill_color);
            }
            if (use_fast) {
                const AVFrame *oop_src = (trans_idx >= 0 && !truncated) ? prev_f : NULL;
                if (desc->is_interleaved)
                    gif_composite_interlaced(&s->dsp, rframe, oop_src, s->idx_buf, desc->width,
                                             desc->left, desc->top, desc->pw, desc->height,
                                             rows_done, desc->pal, desc->pal_planar,
                                             trans_idx, desc->code_size, all_opaque_alpha);
                else
                    gif_composite_linear_band(&s->dsp, rframe, oop_src, s->idx_buf, desc->width,
                                              desc->left, desc->top, desc->pw, 0, rows_done,
                                              desc->pal, desc->pal_planar,
                                              trans_idx, desc->code_size, all_opaque_alpha);
            }
        }
    }

    /* Giant-image bounded fallback if > 16 MPix */
    if (!use_fast) {
        av_fast_malloc(&s->idx_buf, &s->idx_buf_size, (size_t)desc->width + 64);
        if (!s->idx_buf) {
            if (s->cur_frame.f)
                ff_progress_frame_report(&s->cur_frame, INT_MAX);
            return AVERROR(ENOMEM);
        }
        int sp_rem = 0, oc = -1, fc = -1;
        static const int pass_start[4] = { 0, 4, 2, 1 };
        static const int pass_step[4]  = { 8, 8, 4, 2 };
        int pass = 0, y1 = 0;
        for (int y = 0; y < desc->height; y++) {
            int cnt = gif_lzw_decode_row_fallback(s->lzw, s->idx_buf, desc->width,
                                                  &sp_rem, &oc, &fc);
            if (cnt != desc->width) {
                if (cnt)
                    av_log(s->avctx, AV_LOG_ERROR, "LZW decode failed\n");
                break;
            }
            int dst_y = desc->is_interleaved ? y1 : y;
            uint32_t *dst_row = (uint32_t *)(rframe->data[0] + (ptrdiff_t)(desc->top + dst_y) * rframe->linesize[0]) + desc->left;
            gif_composite_row(&s->dsp, dst_row, NULL, s->idx_buf, desc->pal, desc->pal_planar,
                              desc->pw, trans_idx, desc->code_size, all_opaque_alpha);
            if (desc->is_interleaved) {
                y1 += pass_step[pass];
                while (y1 >= desc->height && pass < 3) {
                    pass++;
                    y1 = pass_start[pass];
                }
            }
        }
    }

    int lzwed_len = gif_lzw_skip_tail(s->lzw);
    bytestream2_skipu(&s->gb, lzwed_len);

    /* Produce post-disposal canvas for partial-rect DISPOSAL_BACKGROUND */
    if (disposal == GCE_DISPOSAL_BACKGROUND && !s->cur_is_solid_bg && s->cur_frame.f) {
        av_frame_copy(s->cur_frame.f, rframe);
        gif_fill_rect(&s->dsp, s->cur_frame.f, bg_disp_color,
                      desc->left, desc->top, desc->pw, desc->height);
    }

    if (s->cur_frame.f)
        ff_progress_frame_report(&s->cur_frame, INT_MAX);

    *got_frame = 1;
    return bytestream2_tell(&s->gb);
}

static int gif_decode_frame(AVCodecContext *avctx, AVFrame *rframe,
                            int *got_frame, AVPacket *avpkt)
{
    GifState *s = avctx->priv_data;
    GifImageDesc desc;
    int ret;

    bytestream2_init(&s->gb, avpkt->data, avpkt->size);

    if (avpkt->size >= 6) {
        s->keyframe = memcmp(avpkt->data, gif87a_sig, 6) == 0 ||
                      memcmp(avpkt->data, gif89a_sig, 6) == 0;
    } else {
        s->keyframe = 0;
    }

    if (s->keyframe) {
        s->keyframe_ok       = 0;
        s->gce_prev_disposal = GCE_DISPOSAL_NONE;
        s->prev_is_solid_bg  = 0;
        if ((ret = gif_read_header1(s)) < 0)
            return ret;
        if ((ret = ff_set_dimensions(avctx, s->screen_width, s->screen_height)) < 0)
            return ret;
        av_frame_unref(s->frame);
        ff_progress_frame_unref(&s->last_frame);
        ff_progress_frame_unref(&s->cur_frame);
    } else if (!s->keyframe_ok) {
        av_log(avctx, AV_LOG_ERROR, "cannot decode frame without keyframe\n");
        return AVERROR_INVALIDDATA;
    } else if (avctx->active_thread_type & FF_THREAD_FRAME) {
        /* Default MT pass-through if this packet fails before producing a frame */
        s->cur_is_solid_bg = s->prev_is_solid_bg;
        s->cur_solid_color = s->prev_solid_color;
        s->cur_is_restore  = 1;
    }

    ret = gif_parse_to_image(s, &desc);
    if (ret < 0) {
        if (ret == AVERROR_EOF)
            ret = bytestream2_tell(&s->gb);
        return ret;
    }

    if (avctx->active_thread_type & FF_THREAD_FRAME)
        return gif_decode_frame_mt(avctx, rframe, got_frame, s, &desc);

    /* ========================================================================
     * SINGLE-THREADED ULTRA-FAST PATH:
     * Zero-copy canvas management + L2-hot banded LZW -> SIMD compositing!
     * ======================================================================== */
    const int trans_idx        = s->transparent_color_index;
    const int all_opaque_alpha = ((1 << desc.code_size) <= desc.pal_size);
    const int full_canvas      = (desc.left == 0 && desc.top == 0 &&
                                  desc.pw == s->screen_width &&
                                  desc.height == s->screen_height);
    const int full_opaque      = (full_canvas && trans_idx < 0);
    const uint32_t kf_fill_col = (trans_idx < 0 && s->has_global_palette)
                                     ? s->bg_color : (uint32_t)s->trans_color;
    const int prev_full_bg     = (!s->keyframe &&
                                  s->gce_prev_disposal == GCE_DISPOSAL_BACKGROUND &&
                                  s->gce_l == 0 && s->gce_t == 0 &&
                                  s->gce_w == s->screen_width &&
                                  s->gce_h == s->screen_height);

    AVFrame *prev_ref = NULL;   /* non-NULL when doing fused 1-pass OOP composite */
    int skip_kf_fill    = 0;
    int elided_bg_clear = 0;
    const int prev_gce_l = s->gce_l, prev_gce_t = s->gce_t;
    const int prev_gce_w = s->gce_w, prev_gce_h = s->gce_h;
    const uint32_t prev_stored_bg = s->stored_bg_color;

    if (s->keyframe) {
        av_frame_unref(s->frame);
        ret = ff_get_buffer(avctx, s->frame, AV_GET_BUFFER_FLAG_REF);
        if (ret < 0)
            return ret;
        if (full_opaque && s->gce_disposal != GCE_DISPOSAL_RESTORE) {
            skip_kf_fill = 1;
        } else {
            gif_fill(&s->dsp, s->frame, kf_fill_col);
        }
    } else if (full_opaque && s->gce_disposal != GCE_DISPOSAL_RESTORE &&
               (s->gce_prev_disposal == GCE_DISPOSAL_NONE ||
                s->gce_prev_disposal == GCE_DISPOSAL_INPLACE)) {
        /* Entire canvas overwritten by opaque frame -> zero copy even if prev held! */
        if (!av_frame_is_writable(s->frame)) {
            AVFrame *new_f = av_frame_alloc();
            if (!new_f)
                return AVERROR(ENOMEM);
            ret = ff_get_buffer(avctx, new_f, AV_GET_BUFFER_FLAG_REF);
            if (ret < 0) {
                av_frame_free(&new_f);
                return ret;
            }
            prev_ref = s->frame;
            s->frame = new_f;
        }
    } else if (prev_full_bg) {
        /* Previous disposal cleared entire canvas -> zero copy even if prev held! */
        if (!av_frame_is_writable(s->frame)) {
            av_frame_unref(s->frame);
            ret = ff_get_buffer(avctx, s->frame, AV_GET_BUFFER_FLAG_REF);
            if (ret < 0)
                return ret;
        }
        gif_fill(&s->dsp, s->frame, s->stored_bg_color);
    } else if (av_frame_is_writable(s->frame)) {
        /* Single-ref caller: modify canvas strictly in-place (zero copy!) */
        if (s->gce_prev_disposal == GCE_DISPOSAL_BACKGROUND) {
            /* Elide dead clear if current opaque non-interlaced frame covers gce rect */
            int covered = (!desc.is_interleaved &&
                           trans_idx < 0 && s->gce_disposal != GCE_DISPOSAL_RESTORE &&
                           desc.left <= s->gce_l && desc.top <= s->gce_t &&
                           desc.left + desc.pw >= s->gce_l + s->gce_w &&
                           desc.top + desc.height >= s->gce_t + s->gce_h);
            if (!covered)
                gif_fill_rect(&s->dsp, s->frame, s->stored_bg_color,
                              s->gce_l, s->gce_t, s->gce_w, s->gce_h);
            else
                elided_bg_clear = 1;
        } else if (s->gce_prev_disposal == GCE_DISPOSAL_RESTORE) {
            gif_restore_rect_packed(s->stored_img, s->frame->data[0],
                                    s->frame->linesize[0],
                                    s->gce_l, s->gce_t, s->gce_w, s->gce_h);
        }
    } else if ((s->gce_prev_disposal == GCE_DISPOSAL_NONE ||
                s->gce_prev_disposal == GCE_DISPOSAL_INPLACE) &&
               s->gce_disposal != GCE_DISPOSAL_RESTORE) {
        /* Caller holds prev frame ref: fused 1-pass OOP composite (2x-4x less DRAM!) */
        AVFrame *new_f = av_frame_alloc();
        if (!new_f)
            return AVERROR(ENOMEM);
        ret = ff_get_buffer(avctx, new_f, AV_GET_BUFFER_FLAG_REF);
        if (ret < 0) {
            av_frame_free(&new_f);
            return ret;
        }
        gif_copy_outside_rect(s->frame, new_f, desc.left, desc.top, desc.pw, desc.height);
        prev_ref = s->frame;
        s->frame = new_f;
    } else {
        /* Rare: held prev frame + partial disposal or RESTORE -> safe copy + dispose */
        ret = ff_reget_buffer(avctx, s->frame, 0);
        if (ret < 0)
            return ret;
        if (s->gce_prev_disposal == GCE_DISPOSAL_BACKGROUND) {
            gif_fill_rect(&s->dsp, s->frame, s->stored_bg_color,
                          s->gce_l, s->gce_t, s->gce_w, s->gce_h);
        } else if (s->gce_prev_disposal == GCE_DISPOSAL_RESTORE) {
            gif_restore_rect_packed(s->stored_img, s->frame->data[0],
                                    s->frame->linesize[0],
                                    s->gce_l, s->gce_t, s->gce_w, s->gce_h);
        }
    }

    /* Save disposal state for the NEXT frame (tightly packed sub-rect for RESTORE!) */
    s->gce_prev_disposal = s->gce_disposal;
    if (s->gce_disposal != GCE_DISPOSAL_NONE) {
        s->gce_l = desc.left;
        s->gce_t = desc.top;
        s->gce_w = desc.pw;
        s->gce_h = desc.height;
        if (s->gce_disposal == GCE_DISPOSAL_BACKGROUND) {
            s->stored_bg_color = (trans_idx >= 0) ? (uint32_t)s->trans_color : s->bg_color;
        } else if (s->gce_disposal == GCE_DISPOSAL_RESTORE) {
            size_t need = (size_t)desc.pw * 4 * (size_t)desc.height;
            av_fast_malloc(&s->stored_img, &s->stored_img_size, need);
            if (!s->stored_img) {
                av_frame_free(&prev_ref);
                return AVERROR(ENOMEM);
            }
            gif_copy_rect_packed(s->frame->data[0], s->frame->linesize[0],
                                 s->stored_img, desc.left, desc.top, desc.pw, desc.height);
        }
    }

    if ((ret = gif_lzw_init(s->lzw, desc.code_size, s->gb.buffer,
                            bytestream2_get_bytes_left(&s->gb))) < 0) {
        av_frame_free(&prev_ref);
        av_log(s->avctx, AV_LOG_ERROR, "LZW init failed\n");
        return AVERROR_INVALIDDATA;
    }

    const uint64_t total_pixels64 = (uint64_t)desc.width * desc.height;
    if (total_pixels64 <= GIF_IDX_MAX_FAST_PIXELS) {
        const size_t total_pixels = (size_t)total_pixels64;
        av_fast_malloc(&s->idx_buf, &s->idx_buf_size, total_pixels + 64);
        if (!s->idx_buf) {
            av_frame_free(&prev_ref);
            return AVERROR(ENOMEM);
        }

        int rows_done = 0;
        size_t decoded = 0;

        if (!desc.is_interleaved && total_pixels > GIF_BAND_BYTES) {
            /* L2-hot banded decode -> composite (keeps idx_buf band hot in L2 cache!) */
            int band_rows = FFMAX(16, GIF_BAND_BYTES / desc.width);
            int next_row  = 0;
            while (next_row < desc.height) {
                int target_row = FFMIN(desc.height, next_row + band_rows);
                size_t target_px = (size_t)target_row * desc.width;
                decoded = gif_lzw_decode_chunk(s->lzw, &s->dsp, s->idx_buf,
                                               decoded, target_px, total_pixels);
                int avail_rows = (int)(decoded / (size_t)desc.width);
                if (avail_rows > next_row) {
                    gif_composite_linear_band(&s->dsp, s->frame, prev_ref, s->idx_buf,
                                              desc.width, desc.left, desc.top, desc.pw,
                                              next_row, avail_rows, desc.pal, desc.pal_planar,
                                              trans_idx, desc.code_size, all_opaque_alpha);
                    next_row = avail_rows;
                }
                if (s->lzw->stopped || decoded < target_px)
                    break;
            }
            rows_done = next_row;
        } else {
            decoded = gif_lzw_decode_chunk(s->lzw, &s->dsp, s->idx_buf,
                                           0, total_pixels, total_pixels);
            rows_done = (int)(decoded / (size_t)desc.width);
            if (rows_done > 0) {
                if (desc.is_interleaved)
                    gif_composite_interlaced(&s->dsp, s->frame, prev_ref, s->idx_buf,
                                             desc.width, desc.left, desc.top, desc.pw,
                                             desc.height, rows_done, desc.pal, desc.pal_planar,
                                             trans_idx, desc.code_size, all_opaque_alpha);
                else
                    gif_composite_linear_band(&s->dsp, s->frame, prev_ref, s->idx_buf,
                                              desc.width, desc.left, desc.top, desc.pw,
                                              0, rows_done, desc.pal, desc.pal_planar,
                                              trans_idx, desc.code_size, all_opaque_alpha);
            }
        }

        if (decoded < total_pixels) {
            if (decoded % (size_t)desc.width)
                av_log(s->avctx, AV_LOG_ERROR, "LZW decode failed\n");
            /* Backfill untouched rows if we skipped upfront fill or did OOP composite */
            if (skip_kf_fill) {
                gif_fill_missing_rows(&s->dsp, s->frame, kf_fill_col, desc.height,
                                      rows_done, desc.is_interleaved);
            } else if (elided_bg_clear) {
                int y0 = FFMAX(prev_gce_t, desc.top + rows_done);
                int y1 = prev_gce_t + prev_gce_h;
                if (y0 < y1)
                    gif_fill_rect(&s->dsp, s->frame, prev_stored_bg,
                                  prev_gce_l, y0, prev_gce_w, y1 - y0);
            } else if (prev_ref) {
                if (!desc.is_interleaved) {
                    for (int y = rows_done; y < desc.height; y++)
                        memcpy(s->frame->data[0] + (ptrdiff_t)(desc.top + y) * s->frame->linesize[0] + (ptrdiff_t)desc.left * 4,
                               prev_ref->data[0] + (ptrdiff_t)(desc.top + y) * prev_ref->linesize[0] + (ptrdiff_t)desc.left * 4,
                               (size_t)desc.pw * 4);
                } else {
                    static const int pass_start[4] = { 0, 4, 2, 1 };
                    static const int pass_step[4]  = { 8, 8, 4, 2 };
                    int sr = 0;
                    for (int p = 0; p < 4; p++)
                        for (int y = pass_start[p]; y < desc.height; y += pass_step[p], sr++)
                            if (sr >= rows_done)
                                memcpy(s->frame->data[0] + (ptrdiff_t)(desc.top + y) * s->frame->linesize[0] + (ptrdiff_t)desc.left * 4,
                                       prev_ref->data[0] + (ptrdiff_t)(desc.top + y) * prev_ref->linesize[0] + (ptrdiff_t)desc.left * 4,
                                       (size_t)desc.pw * 4);
                }
            }
        }
    } else {
        /* Bounded strip fallback for > 16 MPix adversarial dimensions */
        av_fast_malloc(&s->idx_buf, &s->idx_buf_size, (size_t)desc.width + 64);
        if (!s->idx_buf) {
            av_frame_free(&prev_ref);
            return AVERROR(ENOMEM);
        }
        int sp_rem = 0, oc = -1, fc = -1;
        static const int pass_start[4] = { 0, 4, 2, 1 };
        static const int pass_step[4]  = { 8, 8, 4, 2 };
        int pass = 0, y1 = 0;
        for (int y = 0; y < desc.height; y++) {
            int cnt = gif_lzw_decode_row_fallback(s->lzw, s->idx_buf, desc.width,
                                                  &sp_rem, &oc, &fc);
            if (cnt != desc.width) {
                if (cnt)
                    av_log(s->avctx, AV_LOG_ERROR, "LZW decode failed\n");
                break;
            }
            int dst_y = desc.is_interleaved ? y1 : y;
            uint32_t *dst_row = (uint32_t *)(s->frame->data[0] + (ptrdiff_t)(desc.top + dst_y) * s->frame->linesize[0]) + desc.left;
            const uint32_t *prev_row = prev_ref
                ? (const uint32_t *)(prev_ref->data[0] + (ptrdiff_t)(desc.top + dst_y) * prev_ref->linesize[0]) + desc.left
                : NULL;
            gif_composite_row(&s->dsp, dst_row, prev_row, s->idx_buf, desc.pal, desc.pal_planar,
                              desc.pw, trans_idx, desc.code_size, all_opaque_alpha);
            if (desc.is_interleaved) {
                y1 += pass_step[pass];
                while (y1 >= desc.height && pass < 3) {
                    pass++;
                    y1 = pass_start[pass];
                }
            }
        }
    }

    av_frame_free(&prev_ref);

    int lzwed_len = gif_lzw_skip_tail(s->lzw);
    bytestream2_skipu(&s->gb, lzwed_len);

    s->transparent_color_index = -1;
    s->gce_disposal = GCE_DISPOSAL_NONE;

    if ((ret = av_frame_ref(rframe, s->frame)) < 0)
        return ret;

    rframe->pict_type = s->keyframe ? AV_PICTURE_TYPE_I : AV_PICTURE_TYPE_P;
    rframe->flags     = AV_FRAME_FLAG_KEY * s->keyframe;
    s->keyframe_ok   |= !!s->keyframe;

    *got_frame = 1;
    return bytestream2_tell(&s->gb);
}

static av_cold void gif_decode_flush(AVCodecContext *avctx)
{
    GifState *s = avctx->priv_data;

    s->gce_prev_disposal       = GCE_DISPOSAL_NONE;
    s->gce_disposal            = GCE_DISPOSAL_NONE;
    s->transparent_color_index = -1;
    s->prev_is_solid_bg        = 0;
    s->cur_is_solid_bg   = 0;
    s->cur_is_restore    = 0;
    av_frame_unref(s->frame);
    ff_progress_frame_unref(&s->last_frame);
    ff_progress_frame_unref(&s->cur_frame);
}

static av_cold int gif_decode_close(AVCodecContext *avctx)
{
    GifState *s = avctx->priv_data;

    av_freep(&s->lzw);
    av_frame_free(&s->frame);
    ff_progress_frame_unref(&s->last_frame);
    ff_progress_frame_unref(&s->cur_frame);
    av_freep(&s->idx_buf);
    av_freep(&s->stored_img);

    return 0;
}

static const AVOption options[] = {
    { "trans_color", "color value (ARGB) that is used instead of transparent color",
      offsetof(GifState, trans_color), AV_OPT_TYPE_INT,
      {.i64 = GIF_TRANSPARENT_COLOR}, 0, 0xffffffff,
      AV_OPT_FLAG_DECODING_PARAM|AV_OPT_FLAG_VIDEO_PARAM },
    { NULL },
};

static const AVClass decoder_class = {
    .class_name = "gif decoder",
    .item_name  = av_default_item_name,
    .option     = options,
    .version    = LIBAVUTIL_VERSION_INT,
    .category   = AV_CLASS_CATEGORY_DECODER,
};

const FFCodec ff_gif_decoder = {
    .p.name         = "gif",
    CODEC_LONG_NAME("GIF (Graphics Interchange Format)"),
    .p.type         = AVMEDIA_TYPE_VIDEO,
    .p.id           = AV_CODEC_ID_GIF,
    .priv_data_size = sizeof(GifState),
    .init           = gif_decode_init,
    .flush          = gif_decode_flush,
    .close          = gif_decode_close,
    FF_CODEC_DECODE_CB(gif_decode_frame),
    UPDATE_THREAD_CONTEXT(gif_update_thread_context),
    .p.capabilities = AV_CODEC_CAP_DR1 | AV_CODEC_CAP_FRAME_THREADS,
    .caps_internal  = FF_CODEC_CAP_INIT_CLEANUP | FF_CODEC_CAP_USES_PROGRESSFRAMES,
    .p.priv_class   = &decoder_class,
};
