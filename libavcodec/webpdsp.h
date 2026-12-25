/*
 * WebP decoder DSP functions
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

#ifndef AVCODEC_WEBPDSP_H
#define AVCODEC_WEBPDSP_H

#include <stdint.h>

typedef struct WebPDSPContext {
    /**
     * Inverse subtract-green transform on a row of `width` ARGB pixels:
     * for each pixel p = [A, R, G, B]: R += G; B += G.
     */
    void (*add_green)(uint8_t *dst, int width);

    /**
     * Inverse color transform on a span of `width` ARGB pixels sharing one tile's
     * multipliers (g2r = cp[3], g2b = cp[2], r2b = cp[1]).
     */
    void (*color_transform_span)(uint8_t *dst, int width,
                                 int g2r, int g2b, int r2b);

    /**
     * Inverse spatial predictor on a span of `width` ARGB pixels.
     * Caller guarantees:
     *   - dst - 4 is valid (left neighbor) for all modes using p_l
     *   - top - 4 .. top + 4*(width - 1) is valid for all modes using p_tl / p_t
     *   - top + 4*width is valid for modes 3, 5, 9, 10 (caller handles x == frame->width - 1)
     */
    void (*predictor_span[14])(uint8_t *dst, const uint8_t *top, int width);

    /**
     * In-place 8-bit color-indexing palette lookup on `width` ARGB pixels:
     * for each pixel p: p[0..3] = palette[p[2]]. `palette` has 256 entries.
     */
    void (*expand_pal8)(uint8_t *dst, const uint32_t *palette, int width);

    /**
     * Fused 1-pass right-to-left 4-bit pixel unpack + palette lookup on `width`
     * ARGB pixels (width_bits == 1). `palette` has 16 entries, `pal_planar`
     * holds 4 contiguous 16-byte planes [A[16], R[16], G[16], B[16]].
     */
    void (*unpack_pal4_rev)(uint8_t *row, const uint32_t *palette,
                            const uint8_t *pal_planar, int width);

    /**
     * Extract green byte (offset +2) from `width` ARGB pixels into `dst`.
     */
    void (*extract_green)(uint8_t *dst, const uint8_t *src_argb, int width);

    /**
     * Lossy WebP alpha vertical inverse prediction: dst[x] += top[x].
     */
    void (*alpha_filter_vert)(uint8_t *dst, const uint8_t *top, int width);

    /**
     * Lossy WebP alpha horizontal inverse prediction: dst[x] += dst[x - 1].
     * Caller guarantees dst[-1] is valid.
     */
    void (*alpha_filter_horiz)(uint8_t *dst, int width);
} WebPDSPContext;

void ff_webpdsp_init(WebPDSPContext *dsp);
void ff_webpdsp_init_x86(WebPDSPContext *dsp);
void ff_webpdsp_init_aarch64(WebPDSPContext *dsp);

#endif /* AVCODEC_WEBPDSP_H */
