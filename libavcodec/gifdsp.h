/*
 * GIF decoder DSP functions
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

#ifndef AVCODEC_GIFDSP_H
#define AVCODEC_GIFDSP_H

#include <stddef.h>
#include <stdint.h>

typedef struct GifDSPContext {
    /**
     * Batch-unpack up to `count` LSB-first LZW codes of width `code_bits` (9..12)
     * starting at `bitpos` bits into `src` (caller guarantees >= 64 bytes of
     * readable padding past the last bit).
     *
     * Stops immediately before any control code matching `(code & ~1) == clear_code`
     * (i.e., `clear_code` or `clear_code + 1` EOI).
     *
     * @return Number of non-control codes written to dst[0..ret-1] (0..count).
     */
    int (*unpack_lzw_codes)(const uint8_t *src, int bitpos, int code_bits,
                            uint16_t *dst, int count, int clear_code);

    /**
     * Expand opaque 8-bit palette indices to 32-bit RGB32 (BGRA on LE).
     * `pal_planar` holds 3 contiguous 256-byte planes (B, G, R) for SIMD LUTs
     * when all indices are guaranteed < pal_size (alpha == 0xFF).
     */
    void (*expand_pal256)(uint32_t *dst, const uint8_t *idx,
                          const uint32_t *pal, const uint8_t *pal_planar,
                          int width, int all_opaque_alpha);

    /**
     * Expand opaque indices guaranteed < 16 using planar B/G/R tables (alpha=0xFF).
     */
    void (*expand_pal16)(uint32_t *dst, const uint8_t *idx,
                         const uint8_t *pal_planar, int width);

    /**
     * Expand opaque indices guaranteed < 32 (or < 64 on NEON) using planar B/G/R
     * tables (alpha=0xFF).
     */
    void (*expand_pal32)(uint32_t *dst, const uint8_t *idx,
                         const uint8_t *pal_planar, int width);
    void (*expand_pal64)(uint32_t *dst, const uint8_t *idx,
                         const uint8_t *pal_planar, int width);

    /**
     * In-place transparent compositing: for x in 0..width-1,
     * if (idx[x] != trans_idx) dst[x] = pal[idx[x]].
     * `pal_planar` is non-NULL iff all indices are guaranteed < pal_size (alpha=0xFF).
     */
    void (*composite_trans_inplace)(uint32_t *dst, const uint8_t *idx,
                                    const uint32_t *pal, const uint8_t *pal_planar,
                                    int width, int trans_idx);

    /**
     * In-place transparent compositing for palettes guaranteed <= 16 colors
     * with opaque alpha (uses zero-gather vpshufb + branchless blend).
     */
    void (*composite_trans_pal16_inplace)(uint32_t *dst, const uint8_t *idx,
                                          const uint8_t *pal_planar, int width,
                                          int trans_idx);

    /**
     * Fused 1-pass out-of-place transparent compositing: for x in 0..width-1,
     * dst[x] = (idx[x] == trans_idx) ? src_prev[x] : pal[idx[x]].
     * `pal_planar` is non-NULL iff all indices are guaranteed < pal_size (alpha=0xFF).
     */
    void (*composite_trans_oop)(uint32_t *dst, const uint32_t *src_prev,
                                const uint8_t *idx, const uint32_t *pal,
                                const uint8_t *pal_planar, int width,
                                int trans_idx);

    /**
     * Fill `count` uint32_t pixels with `color`.
     */
    void (*fill_u32)(uint32_t *dst, uint32_t color, int count);

    /**
     * Convert `count` RGB24 palette entries into RGB32 (0xFFRRGGBB) + planar B,G,R.
     */
    void (*read_palette)(uint32_t *pal, uint8_t *pal_planar,
                         const uint8_t *src, int count);
} GifDSPContext;

void ff_gifdsp_init(GifDSPContext *dsp);
void ff_gifdsp_init_x86(GifDSPContext *dsp);
void ff_gifdsp_init_aarch64(GifDSPContext *dsp);

#endif /* AVCODEC_GIFDSP_H */
