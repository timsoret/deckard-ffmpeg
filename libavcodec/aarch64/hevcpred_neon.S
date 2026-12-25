/*
 * HEVC Intra Prediction NEON optimizations
 *
 * Copyright (c) 2026 Jun Zhao <barryjzhao@tencent.com>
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

#include "libavutil/aarch64/asm.S"

/* HEVC Intra Prediction NEON functions
 *
 * Internal NEON function signatures — the C dispatch wrappers in
 * hevcpred_init_aarch64.c handle log2_size-based dispatch, so these
 * per-size functions do not take log2_size themselves:
 *
 * pred_dc_NxN:       void (uint8_t *src, const uint8_t *top,
 *                          const uint8_t *left, ptrdiff_t stride, int c_idx)
 * pred_planar_NxN:   void (uint8_t *src, const uint8_t *top,
 *                          const uint8_t *left, ptrdiff_t stride)
 * pred_angular_*_NxN: void (uint8_t *src, const uint8_t *top,
 *                           const uint8_t *left, ptrdiff_t stride,
 *                           int c_idx, int mode)
 *
 * Mode 10 and 26 accept log2_size since they share one entry point per mode.
 */

// =============================================================================
// DC Prediction
// =============================================================================

/*
 * DC prediction algorithm:
 * 1. dc = sum(top[0..size-1]) + sum(left[0..size-1]) + size
 * 2. dc >>= (log2_size + 1)
 * 3. Fill block with dc value
 * 4. If c_idx == 0 && size < 32: smooth edges
 *    - POS(0,0) = (left[0] + 2*dc + top[0] + 2) >> 2
 *    - First row: (top[x] + 3*dc + 2) >> 2
 *    - First col: (left[y] + 3*dc + 2) >> 2
*/

// -----------------------------------------------------------------------------
// pred_dc_4x4_8: DC prediction
// Arguments:
// x0: src
// x1: top
// x2: left
// x3: stride
// w4: c_idx
// -----------------------------------------------------------------------------
function ff_hevc_pred_dc_4x4_8_neon, export=1
        // Load top[0..3] and left[0..3]
        ldr             s0, [x1]                // top[0..3]
        ldr             s1, [x2]                // left[0..3]

        // Sum using NEON
        uaddlv          h2, v0.8b               // sum top (only 4 valid bytes)
        uaddlv          h3, v1.8b               // sum left (only 4 valid bytes)
        add             v2.4h, v2.4h, v3.4h     // total sum

        // Add rounding and shift by 3 (urshr = unsigned rounding shift right)
        add             x5, x0, x3, lsl #1      // row 2 address (early for str)
        urshr           v2.4h, v2.4h, #3        // (sum + 4) >> 3
        dup             v2.8b, v2.b[0]          // broadcast dc

        // Store 4 rows
        str             s2, [x0]
        str             s2, [x0, x3]
        str             s2, [x5]
        str             s2, [x5, x3]

        // Edge smoothing for luma only
        cbnz            w4, 2f

        // Compute 3*dc in NEON domain (16-bit)
        uxtl            v3.8h, v2.8b            // widen dc to 16-bit
        add             v6.8h, v3.8h, v3.8h     // 2*dc
        add             v3.8h, v6.8h, v3.8h     // 3*dc

        // Widen top and left to 16-bit
        uxtl            v4.8h, v0.8b            // top[0..3] widened
        uxtl            v5.8h, v1.8b            // left[0..3] widened

        // Corner: (top[0] + left[0] + 2*dc + 2) >> 2
        // First row: (top[x] + 3*dc + 2) >> 2
        // First column: (left[y] + 3*dc + 2) >> 2
        add             v7.4h, v4.4h, v5.4h     // corner: top[x] + left[x] (only lane 0 matters)
        add             v4.8h, v4.8h, v3.8h     // first row: top[x] + 3*dc
        add             v5.8h, v5.8h, v3.8h     // first column: left[y] + 3*dc
        add             v7.4h, v7.4h, v6.4h     // corner: + 2*dc
        rshrn           v4.8b, v4.8h, #2        // first row: (x + 2) >> 2
        rshrn           v5.8b, v5.8h, #2        // first column: (x + 2) >> 2
        rshrn           v7.8b, v7.8h, #2        // corner: (x + 2) >> 2

        // Overwrite corner byte in row result
        ins             v4.b[0], v7.b[0]

        // Store smoothed first row
        str             s4, [x0]

        // Store smoothed column for y=1..3
        add             x5, x0, x3
        add             x6, x0, x3, lsl #1
        add             x7, x5, x3, lsl #1
        st1             {v5.b}[1], [x5]
        st1             {v5.b}[2], [x6]
        st1             {v5.b}[3], [x7]

2:      ret
endfunc

// -----------------------------------------------------------------------------
// pred_dc_8x8_8: DC prediction
// Arguments:
// x0: src
// x1: top
// x2: left
// x3: stride
// w4: c_idx
// -----------------------------------------------------------------------------
function ff_hevc_pred_dc_8x8_8_neon, export=1
        // Load top[0..7] and left[0..7]
        ldr             d0, [x1]                // top[0..7]
        ldr             d1, [x2]                // left[0..7]

        // Sum all pixels
        uaddlv          h2, v0.8b               // sum top
        uaddlv          h3, v1.8b               // sum left
        add             v2.4h, v2.4h, v3.4h     // total sum

        // Add rounding and shift by 4
        urshr           v2.4h, v2.4h, #4        // (sum + 8) >> 4
        dup             v2.8b, v2.b[0]          // broadcast dc

        // Check if edge smoothing needed (luma only)
        cbnz            w4, 2f

        // === Luma path: fill + edge smoothing combined ===

        // Compute 3*dc in NEON domain (16-bit)
        uxtl            v3.8h, v2.8b            // widen dc to 16-bit
        add             v6.8h, v3.8h, v3.8h     // 2*dc
        add             v3.8h, v6.8h, v3.8h     // 3*dc

        // Widen top and left to 16-bit
        uxtl            v4.8h, v0.8b
        uxtl            v5.8h, v1.8b

        // Corner: (top[0] + left[0] + 2*dc + 2) >> 2
        // Smoothed first row: (top[x] + 3*dc + 2) >> 2
        // Smoothed column: (left[y] + 3*dc + 2) >> 2
        add             v7.4h, v4.4h, v5.4h     // corner: top[x] + left[x] (only lane 0 matters)
        add             v4.8h, v4.8h, v3.8h     // first row: top[x] + 3*dc
        add             v5.8h, v5.8h, v3.8h     // column: left[y] + 3*dc
        add             v7.4h, v7.4h, v6.4h     // corner: + 2*dc
        rshrn           v4.8b, v4.8h, #2        // first row: (x + 2) >> 2
        rshrn           v5.8b, v5.8h, #2        // column: (x + 2) >> 2
        rshrn           v7.8b, v7.8h, #2        // corner: (x + 2) >> 2
        // Overwrite corner byte
        ins             v4.b[0], v7.b[0]

        // Store row 0 (smoothed)
        str             d4, [x0]

        // Store DC fill for rows 1-7 with pre-computed addresses
        add             x15, x0, x3, lsl #1
        str             d2, [x0, x3]
        add             x5, x0, x3, lsl #2
        str             d2, [x15]
        str             d2, [x15, x3]
        str             d2, [x5]
        add             x15, x5, x3, lsl #1
        str             d2, [x5, x3]
        str             d2, [x15]
        str             d2, [x15, x3]

        // Scatter-store column bytes with pre-computed addresses
        add             x5, x0, x3
        add             x6, x0, x3, lsl #1
        add             x7, x5, x3, lsl #1
        add             x8, x0, x3, lsl #2
        st1             {v5.b}[1], [x5]
        st1             {v5.b}[2], [x6]
        st1             {v5.b}[3], [x7]
        st1             {v5.b}[4], [x8]
        add             x5, x8, x3
        add             x6, x8, x3, lsl #1
        add             x7, x5, x3, lsl #1
        st1             {v5.b}[5], [x5]
        st1             {v5.b}[6], [x6]
        st1             {v5.b}[7], [x7]
        ret

2:      // === Chroma path: plain DC fill ===
        str             d2, [x0]
        add             x15, x0, x3, lsl #1
        str             d2, [x0, x3]
        add             x0, x0, x3, lsl #2
        str             d2, [x15]
        str             d2, [x15, x3]
        str             d2, [x0]
        add             x15, x0, x3, lsl #1
        str             d2, [x0, x3]
        str             d2, [x15]
        str             d2, [x15, x3]
        ret
endfunc

// -----------------------------------------------------------------------------
// pred_dc_16x16_8: DC prediction
// Arguments:
// x0: src
// x1: top
// x2: left
// x3: stride
// w4: c_idx
// -----------------------------------------------------------------------------
function ff_hevc_pred_dc_16x16_8_neon, export=1
        // Load top[0..15] and left[0..15]
        ldr             q0, [x1]                // top[0..15]
        ldr             q1, [x2]                // left[0..15]

        // Sum all pixels
        uaddlv          h2, v0.16b              // sum top
        uaddlv          h3, v1.16b              // sum left
        add             v2.4h, v2.4h, v3.4h

        // Add rounding and shift by 5
        urshr           v2.4h, v2.4h, #5        // (sum + 16) >> 5
        dup             v2.16b, v2.b[0]         // broadcast dc

        // Check if edge smoothing needed (luma only)
        cbnz            w4, 2f

        // === Luma path: fill + edge smoothing combined ===

        // Compute 3*dc in NEON domain (16-bit)
        uxtl            v3.8h, v2.8b            // widen dc to 16-bit
        add             v6.8h, v3.8h, v3.8h     // 2*dc
        add             v3.8h, v6.8h, v3.8h     // 3*dc

        // Widen top to 16-bit
        uxtl            v4.8h, v0.8b
        uxtl2           v5.8h, v0.16b

        // Corner: (top[0] + left[0] + 2*dc + 2) >> 2
        // Smoothed first row: (top[x] + 3*dc + 2) >> 2
        uxtl            v7.8h, v1.8b            // widen left[0..7] (reuse for corner lane 0)
        add             v16.4h, v4.4h, v7.4h    // corner: top[x] + left[x] (only lane 0 matters)
        add             v4.8h, v4.8h, v3.8h     // first row lo: top[x] + 3*dc
        add             v5.8h, v5.8h, v3.8h     // first row hi: top[x] + 3*dc
        add             v16.4h, v16.4h, v6.4h   // corner: + 2*dc
        rshrn           v4.8b, v4.8h, #2        // first row lo: >> 2
        rshrn2          v4.16b, v5.8h, #2       // first row hi: >> 2 (smoothed first row)
        rshrn           v16.8b, v16.8h, #2      // corner: >> 2
        // Overwrite corner byte
        ins             v4.b[0], v16.b[0]

        // Smoothed column: (left[y] + 3*dc + 2) >> 2
        uxtl            v5.8h, v1.8b
        uxtl2           v6.8h, v1.16b
        add             v5.8h, v5.8h, v3.8h
        add             v6.8h, v6.8h, v3.8h
        rshrn           v5.8b, v5.8h, #2
        rshrn2          v5.16b, v6.8h, #2       // smoothed column values

        // Store row 0 (smoothed)
        str             q4, [x0]

        // Store DC fill for all 15 remaining rows
        add             x15, x0, x3, lsl #1
        str             q2, [x0, x3]            // row 1
        add             x5, x0, x3, lsl #2
        str             q2, [x15]               // row 2
        str             q2, [x15, x3]           // row 3
        str             q2, [x5]                // row 4
        add             x15, x5, x3, lsl #1
        str             q2, [x5, x3]            // row 5
        add             x5, x5, x3, lsl #2
        str             q2, [x15]               // row 6
        str             q2, [x15, x3]           // row 7
        str             q2, [x5]                // row 8
        add             x15, x5, x3, lsl #1
        str             q2, [x5, x3]            // row 9
        add             x5, x5, x3, lsl #2
        str             q2, [x15]               // row 10
        str             q2, [x15, x3]           // row 11
        str             q2, [x5]                // row 12
        add             x15, x5, x3, lsl #1
        str             q2, [x5, x3]            // row 13
        str             q2, [x15]               // row 14
        str             q2, [x15, x3]           // row 15

        // Now scatter-store column bytes over the DC fill
        add             x5, x0, x3
        add             x6, x0, x3, lsl #1
        add             x7, x5, x3, lsl #1
        add             x8, x0, x3, lsl #2
        st1             {v5.b}[1], [x5]
        st1             {v5.b}[2], [x6]
        st1             {v5.b}[3], [x7]
        st1             {v5.b}[4], [x8]
        add             x5, x8, x3
        add             x6, x8, x3, lsl #1
        add             x7, x5, x3, lsl #1
        add             x9, x8, x3, lsl #2
        st1             {v5.b}[5], [x5]
        st1             {v5.b}[6], [x6]
        st1             {v5.b}[7], [x7]
        st1             {v5.b}[8], [x9]
        add             x5, x9, x3
        add             x6, x9, x3, lsl #1
        add             x7, x5, x3, lsl #1
        add             x8, x9, x3, lsl #2
        st1             {v5.b}[9], [x5]
        st1             {v5.b}[10], [x6]
        st1             {v5.b}[11], [x7]
        st1             {v5.b}[12], [x8]
        add             x5, x8, x3
        add             x6, x8, x3, lsl #1
        add             x7, x5, x3, lsl #1
        st1             {v5.b}[13], [x5]
        st1             {v5.b}[14], [x6]
        st1             {v5.b}[15], [x7]
        ret

2:      // === Chroma path: plain DC fill ===
        str             q2, [x0]                // row 0
        add             x15, x0, x3, lsl #1
        str             q2, [x0, x3]            // row 1
        add             x5, x0, x3, lsl #2
        str             q2, [x15]               // row 2
        str             q2, [x15, x3]           // row 3
        str             q2, [x5]                // row 4
        add             x15, x5, x3, lsl #1
        str             q2, [x5, x3]            // row 5
        add             x5, x5, x3, lsl #2
        str             q2, [x15]               // row 6
        str             q2, [x15, x3]           // row 7
        str             q2, [x5]                // row 8
        add             x15, x5, x3, lsl #1
        str             q2, [x5, x3]            // row 9
        add             x5, x5, x3, lsl #2
        str             q2, [x15]               // row 10
        str             q2, [x15, x3]           // row 11
        str             q2, [x5]                // row 12
        add             x15, x5, x3, lsl #1
        str             q2, [x5, x3]            // row 13
        str             q2, [x15]               // row 14
        str             q2, [x15, x3]           // row 15
        ret
endfunc

// -----------------------------------------------------------------------------
// pred_dc_32x32_8: DC prediction (no edge smoothing)
// Arguments:
// x0: src
// x1: top
// x2: left
// x3: stride
// w4: c_idx
// -----------------------------------------------------------------------------
function ff_hevc_pred_dc_32x32_8_neon, export=1
        // Load top[0..31] and left[0..31]
        ldp             q0, q1, [x1]            // top[0..31]
        ldp             q2, q3, [x2]            // left[0..31]

        // Sum all pixels
        uaddlv          h0, v0.16b
        uaddlv          h1, v1.16b
        uaddlv          h2, v2.16b
        uaddlv          h3, v3.16b
        add             v0.4h, v0.4h, v1.4h
        add             v2.4h, v2.4h, v3.4h
        add             v0.4h, v0.4h, v2.4h

        // Add rounding and shift by 6 (urshr = unsigned rounding shift right)
        urshr           v0.4h, v0.4h, #6
        dup             v0.16b, v0.b[0]
        mov             v1.16b, v0.16b

        // Store 32 rows
        mov             w6, #32
2:
        subs            w6, w6, #1
        stp             q0, q1, [x0]
        add             x0, x0, x3
        b.ne            2b

        // No edge smoothing for 32x32 (size >= 32)
        ret
endfunc

// =============================================================================
// Planar Prediction
// =============================================================================

/*
 * Planar prediction algorithm:
 * For each pixel (x, y):
 * POS(x,y) = ((size-1-x)*left[y] + (x+1)*top[size] +
 *             (size-1-y)*top[x] + (y+1)*left[size] + size) >> (log2_size+1)
 */
// -----------------------------------------------------------------------------
// pred_planar_4x4_8: Planar prediction
// Arguments:
// x0: src
// x1: top
// x2: left
// x3: stride
// -----------------------------------------------------------------------------
function ff_hevc_pred_planar_4x4_8_neon, export=1
        // Load reference samples
        ldr             s0, [x1]                // top[0..3]
        ldr             s1, [x2]                // left[0..3]
        ldrb            w4, [x1, #4]            // top[4]
        ldrb            w5, [x2, #4]            // left[4]

        // Setup weight vectors for x direction
        movrel          x6, planar_weights_4
        ldp             d4, d5, [x6]            // weights_dec, weights_inc

        // Precompute base[x] = inc[x]*top[4] + 3*top[x] + left[4] + 4
        dup             v6.8b, w4               // top[4]
        umull           v2.8h, v5.8b, v6.8b     // inc[x]*top[4]
        uxtl            v3.8h, v0.8b            // widen top[x]
        ushll           v6.8h, v0.8b, #1        // top[x]<<1
        add             v6.8h, v6.8h, v3.8h     // 3*top[x]
        add             v2.8h, v2.8h, v6.8h     // + inc*top[4]
        dup             v5.8h, w5               // left[4] as 16-bit
        add             v2.8h, v2.8h, v5.8h     // + left[4]  (y=0: (y+1)*left[4]=1*left[4])
        // v2 = base for row 0 (rounding folded into rshrn below)

        // Precompute decrement: top[x] - left[4]
        sub             v5.8h, v3.8h, v5.8h     // decrement = top[x] - left[4]

        // Pre-dup all left values
        dup             v16.8b, v1.b[0]         // left[0]
        dup             v17.8b, v1.b[1]         // left[1]
        dup             v18.8b, v1.b[2]         // left[2]
        dup             v19.8b, v1.b[3]         // left[3]

        // Compute bases for all 4 rows
        mov             v3.16b, v2.16b          // base0 = base
        sub             v20.8h, v2.8h, v5.8h    // base1 = base - dec
        sub             v21.8h, v20.8h, v5.8h   // base2 = base1 - dec
        sub             v22.8h, v21.8h, v5.8h   // base3 = base2 - dec

        // Interleaved row 0/1 computation
        umull           v6.8h, v4.8b, v16.8b    // row0: dec*left[0]
        umull           v7.8h, v4.8b, v17.8b    // row1: dec*left[1]
        add             v6.8h, v6.8h, v3.8h     // row0: + base0
        add             v7.8h, v7.8h, v20.8h    // row1: + base1
        rshrn           v6.8b, v6.8h, #3        // row0: >>3
        rshrn           v7.8b, v7.8h, #3        // row1: >>3

        // Interleaved row 2/3 computation
        umull           v23.8h, v4.8b, v18.8b   // row2: dec*left[2]
        st1             {v6.s}[0], [x0], x3     // store row0
        umull           v24.8h, v4.8b, v19.8b   // row3: dec*left[3]
        st1             {v7.s}[0], [x0], x3     // store row1
        add             v23.8h, v23.8h, v21.8h  // row2: + base2
        add             v24.8h, v24.8h, v22.8h  // row3: + base3
        rshrn           v23.8b, v23.8h, #3      // row2
        rshrn           v24.8b, v24.8h, #3      // row3
        st1             {v23.s}[0], [x0], x3    // store row2
        str             s24, [x0]               // store row3

        ret
endfunc

// -----------------------------------------------------------------------------
// pred_planar_8x8_8: Planar prediction
// Arguments:
// x0: src
// x1: top
// x2: left
// x3: stride
// -----------------------------------------------------------------------------
function ff_hevc_pred_planar_8x8_8_neon, export=1
        // Load reference samples
        ldr             d0, [x1]                // top[0..7]
        ldr             d1, [x2]                // left[0..7]
        ldrb            w4, [x1, #8]            // top[8]
        ldrb            w5, [x2, #8]            // left[8]

        // Setup weight vectors
        movrel          x6, planar_weights_8
        ldp             d4, d5, [x6]            // weights_dec, weights_inc

        // Precompute base[x] = inc[x]*top[8] + 7*top[x] + left[8] + 8
        dup             v6.8b, w4               // top[8]
        umull           v2.8h, v5.8b, v6.8b     // inc[x]*top[8]
        uxtl            v3.8h, v0.8b            // widen top[x]
        ushll           v6.8h, v0.8b, #3        // top[x]<<3
        sub             v6.8h, v6.8h, v3.8h     // 7*top[x]
        add             v2.8h, v2.8h, v6.8h     // + inc*top[8]
        dup             v5.8h, w5               // left[8] as 16-bit
        add             v2.8h, v2.8h, v5.8h     // + left[8]
        // v2 = base for row 0 (rounding folded into rshrn below)

        // Precompute decrement: top[x] - left[8]
        sub             v5.8h, v3.8h, v5.8h     // decrement

        // Precompute all 8 row bases to break serial dependency chain
        mov             v16.16b, v2.16b         // base0
        sub             v17.8h, v16.8h, v5.8h   // base1
        sub             v18.8h, v17.8h, v5.8h   // base2
        sub             v19.8h, v18.8h, v5.8h   // base3
        sub             v20.8h, v19.8h, v5.8h   // base4
        sub             v21.8h, v20.8h, v5.8h   // base5
        sub             v22.8h, v21.8h, v5.8h   // base6
        sub             v23.8h, v22.8h, v5.8h   // base7

        // Rows 0-1
        dup             v6.8b, v1.b[0]
        dup             v7.8b, v1.b[1]
        umull           v2.8h, v4.8b, v6.8b
        umull           v3.8h, v4.8b, v7.8b
        add             v2.8h, v2.8h, v16.8h
        add             v3.8h, v3.8h, v17.8h
        rshrn           v2.8b, v2.8h, #4
        rshrn           v3.8b, v3.8h, #4
        st1             {v2.d}[0], [x0], x3
        st1             {v3.d}[0], [x0], x3

        // Rows 2-3
        dup             v6.8b, v1.b[2]
        dup             v7.8b, v1.b[3]
        umull           v2.8h, v4.8b, v6.8b
        umull           v3.8h, v4.8b, v7.8b
        add             v2.8h, v2.8h, v18.8h
        add             v3.8h, v3.8h, v19.8h
        rshrn           v2.8b, v2.8h, #4
        rshrn           v3.8b, v3.8h, #4
        st1             {v2.d}[0], [x0], x3
        st1             {v3.d}[0], [x0], x3

        // Rows 4-5
        dup             v6.8b, v1.b[4]
        dup             v7.8b, v1.b[5]
        umull           v2.8h, v4.8b, v6.8b
        umull           v3.8h, v4.8b, v7.8b
        add             v2.8h, v2.8h, v20.8h
        add             v3.8h, v3.8h, v21.8h
        rshrn           v2.8b, v2.8h, #4
        rshrn           v3.8b, v3.8h, #4
        st1             {v2.d}[0], [x0], x3
        st1             {v3.d}[0], [x0], x3

        // Rows 6-7
        dup             v6.8b, v1.b[6]
        dup             v7.8b, v1.b[7]
        umull           v2.8h, v4.8b, v6.8b
        umull           v3.8h, v4.8b, v7.8b
        add             v2.8h, v2.8h, v22.8h
        add             v3.8h, v3.8h, v23.8h
        rshrn           v2.8b, v2.8h, #4
        rshrn           v3.8b, v3.8h, #4
        st1             {v2.d}[0], [x0], x3
        str             d3, [x0]

        ret
endfunc

// -----------------------------------------------------------------------------
// pred_planar_16x16_8: Planar prediction
//
// Formula: POS(x,y) = ((15-x)*left[y] + (x+1)*top[16]
//                     + (15-y)*top[x]  + (y+1)*left[16] + 16) >> 5
//
// Decomposed into incremental base update (same as 4x4/8x8/32x32):
//   base_0[x] = inc[x]*top[16] + 15*top[x] + left[16] + 16
//   base_{y+1}[x] = base_y[x] - (top[x] - left[16])
//   POS(x,y) = (base_y[x] + weights_dec[x]*left[y]) >> 5
//
// 16-wide requires split-half processing (umull/umull2).
// 16 rows fully unrolled with NEON-domain left[y] broadcast.
//
// Arguments:
// x0: src
// x1: top
// x2: left
// x3: stride
// -----------------------------------------------------------------------------
function ff_hevc_pred_planar_16x16_8_neon, export=1
        // Load reference samples
        ldr             q0, [x1]                // top[0..15]
        ldr             q1, [x2]                // left[0..15]
        ldrb            w4, [x1, #16]           // top[16]
        ldrb            w5, [x2, #16]           // left[16]

        // Setup weight vectors for 16 elements
        movrel          x6, planar_weights_16
        ldp             q4, q5, [x6]            // weights_dec [15..0], weights_inc [1..16]

        // Precompute base[x] = inc[x]*top[16] + 15*top[x] + left[16]
        dup             v6.16b, w4              // top[16] broadcast
        umull           v19.8h, v5.8b, v6.8b    // inc[x]*top[16] lo
        umull2          v20.8h, v5.16b, v6.16b  // inc[x]*top[16] hi

        // 15*top[x] = (top[x]<<4) - top[x]
        uxtl            v2.8h, v0.8b            // widen top[0..7]
        uxtl2           v3.8h, v0.16b           // widen top[8..15]
        ushll           v6.8h, v0.8b, #4        // top[0..7]<<4
        ushll2          v7.8h, v0.16b, #4       // top[8..15]<<4
        sub             v6.8h, v6.8h, v2.8h     // 15*top[0..7]
        sub             v7.8h, v7.8h, v3.8h     // 15*top[8..15]

        add             v19.8h, v19.8h, v6.8h   // + 15*top lo
        add             v20.8h, v20.8h, v7.8h   // + 15*top hi

        dup             v5.8h, w5               // left[16] as 16-bit
        add             v19.8h, v19.8h, v5.8h   // + left[16]
        add             v20.8h, v20.8h, v5.8h
        // v19/v20 = base_lo/base_hi for row 0 (rounding folded into rshrn below)

        // Precompute decrement: top[x] - left[16]
        sub             v21.8h, v2.8h, v5.8h    // dec lo = top[0..7] - left[16]
        sub             v22.8h, v3.8h, v5.8h    // dec hi = top[8..15] - left[16]

        // Persistent registers:
        //   v19,v20 = base[0..15] (16-bit, decremented each row)
        //   v21,v22 = decrement[0..15] (16-bit, constant)
        //   v4      = weight_dec[0..15] (8-bit, constant)
        //   v1      = left[0..15] (8-bit, preloaded for NEON-domain broadcast)

.macro planar16_row lane, last=0
        dup             v6.16b, v1.b[\lane]     // left[y] NEON-domain broadcast
        umull           v16.8h, v4.8b, v6.8b    // dec[x]*left[y] lo
        umull2          v17.8h, v4.16b, v6.16b  // dec[x]*left[y] hi
        add             v16.8h, v16.8h, v19.8h  // + base lo
        add             v17.8h, v17.8h, v20.8h  // + base hi
        rshrn           v16.8b, v16.8h, #5      // >>5 lo (rounded)
        rshrn2          v16.16b, v17.8h, #5     // >>5 hi, merge into q16
  .if \last == 0
        st1             {v16.16b}, [x0], x3
        sub             v19.8h, v19.8h, v21.8h  // base -= decrement
        sub             v20.8h, v20.8h, v22.8h
  .else
        str             q16, [x0]
  .endif
.endm

        planar16_row    0
        planar16_row    1
        planar16_row    2
        planar16_row    3
        planar16_row    4
        planar16_row    5
        planar16_row    6
        planar16_row    7
        planar16_row    8
        planar16_row    9
        planar16_row    10
        planar16_row    11
        planar16_row    12
        planar16_row    13
        planar16_row    14
        planar16_row    15, last=1

.purgem planar16_row

        ret
endfunc

// -----------------------------------------------------------------------------
// pred_planar_32x32_8: Planar prediction
//
// Formula: POS(x,y) = ((31-x)*left[y] + (x+1)*top[32]
//                     + (31-y)*top[x]  + (y+1)*left[32] + 32) >> 6
//
// Decomposed as:  base[x] = weight_inc[x]*top[32] + 31*top[x] + 32
//                 Per row:  base[x] += left[32]    (incremental for (y+1)*left[32])
//                           base[x] -= top[x]      (incremental for (31-y)*top[x])
//                           result   = base[x] + weight_dec[x]*left[y]
//
// Both row_add and the (31-y)*top[x] term are folded into the base,
// eliminating all GP→NEON scalar broadcasts except for left[y].
// The loop processes 8 rows per iteration (macro-expanded), with 4
// iterations total. left[y] values are loaded 8 at a time and
// broadcast per-lane within each iteration.
//
// Arguments:
// x0: src
// x1: top
// x2: left
// x3: stride
// -----------------------------------------------------------------------------
function ff_hevc_pred_planar_32x32_8_neon, export=1
        // Load top[0..31]
        ldp             q0, q1, [x1]            // top[0..15], top[16..31]
        ldrb            w4, [x1, #32]           // top[32]
        ldrb            w5, [x2, #32]           // left[32]

        // Load weight vectors
        movrel          x6, planar_weights_32
        ldp             q4, q5, [x6]            // weight_dec = {31,30,...,0}
        ldp             q6, q7, [x6, #32]       // weight_inc = {1,2,...,32}

        // Precompute term_A = weight_inc * top[32]  (16-bit)
        dup             v2.16b, w4
        umull           v20.8h, v6.8b, v2.8b
        umull2          v21.8h, v6.16b, v2.16b
        umull           v22.8h, v7.8b, v2.8b
        umull2          v23.8h, v7.16b, v2.16b

        // Widen top[x] for incremental subtraction
        uxtl            v24.8h, v0.8b
        uxtl2           v25.8h, v0.16b

        // 31*top[x] = top[x]<<5 - top[x]
        ushll           v6.8h, v0.8b, #5
        ushll2          v7.8h, v0.16b, #5
        sub             v6.8h, v6.8h, v24.8h    // 31*top[0..7]
        sub             v7.8h, v7.8h, v25.8h    // 31*top[8..15]

        // base[0..15] = term_A + 31*top[0..15]
        add             v20.8h, v20.8h, v6.8h
        add             v21.8h, v21.8h, v7.8h

        // Same for top[16..31]
        uxtl            v26.8h, v1.8b
        uxtl2           v27.8h, v1.16b
        ushll           v6.8h, v1.8b, #5
        ushll2          v7.8h, v1.16b, #5
        sub             v6.8h, v6.8h, v26.8h     // 31*top[16..23]
        sub             v7.8h, v7.8h, v27.8h     // 31*top[24..31]
        add             v22.8h, v22.8h, v6.8h
        add             v23.8h, v23.8h, v7.8h

        // Compute combined decrement: top[x] - left[32]
        // Each row: base += left[32] and base -= top[x]
        // Combined: base -= (top[x] - left[32])
        dup             v3.8h, w5               // left[32] as 16-bit
        sub             v24.8h, v24.8h, v3.8h   // top[0..7] - left[32]
        sub             v25.8h, v25.8h, v3.8h   // top[8..15] - left[32]
        sub             v26.8h, v26.8h, v3.8h   // top[16..23] - left[32]
        sub             v27.8h, v27.8h, v3.8h   // top[24..31] - left[32]

        // Now base needs initial +=left[32] for y=0 (row_add = 1*left[32])
        add             v20.8h, v20.8h, v3.8h
        add             v21.8h, v21.8h, v3.8h
        add             v22.8h, v22.8h, v3.8h
        add             v23.8h, v23.8h, v3.8h

        // Persistent registers:
        //   v20-v23 = base[0..31] (includes running row_add, decremented by combined each row)
        //   v24,v25 = top[0..15] - left[32] (combined decrement)
        //   v26,v27 = top[16..31] - left[32] (combined decrement)
        //   v4,v5   = weight_dec[0..31] (8-bit)

.macro planar32_row lane, leftreg
        dup             v2.16b, \leftreg\().b[\lane]
        umull           v16.8h, v4.8b, v2.8b
        umull2          v17.8h, v4.16b, v2.16b
        umull           v18.8h, v5.8b, v2.8b
        umull2          v19.8h, v5.16b, v2.16b
        add             v16.8h, v16.8h, v20.8h
        add             v17.8h, v17.8h, v21.8h
        add             v18.8h, v18.8h, v22.8h
        add             v19.8h, v19.8h, v23.8h
        rshrn           v28.8b, v16.8h, #6
        rshrn2          v28.16b, v17.8h, #6
        rshrn           v29.8b, v18.8h, #6
        rshrn2          v29.16b, v19.8h, #6
        stp             q28, q29, [x0]
        add             x0, x0, x3
        sub             v20.8h, v20.8h, v24.8h
        sub             v21.8h, v21.8h, v25.8h
        sub             v22.8h, v22.8h, v26.8h
        sub             v23.8h, v23.8h, v27.8h
.endm

        // Process 32 rows in 4 iterations of 8 rows each
        mov             w7, #4
.Lplanar32_loop:
        ld1             {v1.8b}, [x2], #8       // load 8 left[] bytes for this iteration

        planar32_row    0, v1
        planar32_row    1, v1
        planar32_row    2, v1
        planar32_row    3, v1
        planar32_row    4, v1
        planar32_row    5, v1
        planar32_row    6, v1
        planar32_row    7, v1

        subs            w7, w7, #1
        b.gt            .Lplanar32_loop

.purgem planar32_row

        ret
endfunc


// =============================================================================
// Weight tables for planar prediction
// =============================================================================

const planar_weights_4, align=4
        .byte   3, 2, 1, 0, 0, 0, 0, 0          // weights_dec for 4x4
        .byte   1, 2, 3, 4, 0, 0, 0, 0          // weights_inc for 4x4
endconst

const planar_weights_8, align=4
        .byte   7, 6, 5, 4, 3, 2, 1, 0          // weights_dec
        .byte   1, 2, 3, 4, 5, 6, 7, 8          // weights_inc
endconst

const planar_weights_16, align=4
        .byte   15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1, 0
        .byte   1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16
endconst

const planar_weights_32, align=4
        .byte   31, 30, 29, 28, 27, 26, 25, 24, 23, 22, 21, 20, 19, 18, 17, 16
        .byte   15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1, 0
        .byte   1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16
        .byte   17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32
endconst

// =============================================================================
// Reference Sample Filtering — 3-tap filter [1,2,1]>>2
// =============================================================================

/*
 * 3-tap filter: out[i] = (in[i-1] + 2*in[i] + in[i+1] + 2) >> 2
 *
 * Signature: void ff_hevc_ref_filter_3tap_NxN_8_neon(
 *     uint8_t *filtered_left,   // x0
 *     uint8_t *filtered_top,    // x1
 *     const uint8_t *left,      // x2
 *     const uint8_t *top,       // x3
 *     int size)                 // w4 — (unused, size is hardcoded per entry point)
 *
 * All pointers point to index [0]; caller has adjusted for [-1] accessibility.
 *
 * NEON approach: load 32 bytes via ld1, use ext #1/#2 to form
 *   prev(v0)/curr(v2)/next(v3). Fold the 3-tap kernel into two
 *   halving-adds on 16 bytes (no widen/narrow):
 *     uhadd  v4, v0, v3        // floor((prev + next) / 2)
 *     urhadd v4, v4, v2        // (h + curr + 1) / 2
 *   equivalent to (prev + 2*curr + next + 2) >> 2 for all u8 inputs.
 *   Caller pads input arrays by 16 bytes to guarantee safe 32-byte loads.
 *   Forward processing is safe since output goes to a separate buffer.
 */

// Load 32 bytes from [x12], compute 16 filtered samples into v4.16b
.macro filter_3tap_compute
        ld1             {v0.16b, v1.16b}, [x12]
        ext             v2.16b, v0.16b, v1.16b, #1 // curr
        ext             v3.16b, v0.16b, v1.16b, #2 // next
        uhadd           v4.16b, v0.16b, v3.16b   // floor((prev + next) / 2)
        urhadd          v4.16b, v4.16b, v2.16b   // (prev + 2*curr + next + 2) >> 2
.endm

// Filter one array. n_reg holds 2*size; filters n-1 samples, copies last.
// Caller guarantees 16 bytes of readable padding beyond in[n-1].
// For total >= 16, overlap-last-16 avoids partial stores.
// For total < 16 (8x8), overlap-last-8 stores two 8-byte halves.
.macro filter_3tap_array x_out, x_in, n_reg
        // Copy last element: out[n-1] = in[n-1]
        sub             x10, \n_reg, #1
        ldrb            w11, [\x_in, x10]
        strb            w11, [\x_out, x10]

        sub             x12, \x_in, #1          // x12 = load ptr (&in[-1])
        mov             x13, \x_out             // x13 = store ptr (&out[0])
        sub             x14, \n_reg, #1         // x14 = total samples to filter

        cmp             x14, #16
        b.lt            6f                      // total < 16: small path (8x8)

        // --- Main loop: 16 samples per iteration ---
1:      filter_3tap_compute
        st1             {v4.16b}, [x13], #16
        add             x12, x12, #16
        sub             x14, x14, #16
        cmp             x14, #16
        b.ge            1b

        // --- Overlap last 16 samples ---
        cbz             x14, 9f
        add             x12, \x_in, \n_reg
        sub             x12, x12, #18          // &in[n-18]
        add             x13, \x_out, \n_reg
        sub             x13, x13, #17          // &out[n-17]
        filter_3tap_compute
        st1             {v4.16b}, [x13]
        b               9f

        // --- Small path: total < 16 (8x8, total=15) ---
        // Store as two overlapping 8-byte halves: out[0..7] + out[7..14]
6:      filter_3tap_compute
        ext             v5.16b, v4.16b, v4.16b, #7
        str             d4, [x13]               // out[0..7]
        str             d5, [x13, #7]           // out[7..14]
9:
.endm

// Corner: filtered[-1] = (left[0] + 2*left[-1] + top[0] + 2) >> 2
.macro filter_3tap_corner
        ldrb            w10, [x2]               // left[0]
        ldrb            w11, [x2, #-1]          // left[-1]
        ldrb            w12, [x3]               // top[0]
        add             w10, w10, w12           // left[0] + top[0]
        add             w10, w10, w11, lsl #1   // + 2*left[-1]
        add             w10, w10, #2            // + 2
        lsr             w10, w10, #2            // >> 2
        strb            w10, [x0, #-1]          // filtered_left[-1]
        strb            w10, [x1, #-1]          // filtered_top[-1]
.endm

function ff_hevc_ref_filter_3tap_8x8_8_neon, export=1
        mov             x4, #16                 // n = 2*8
        b               hevc_ref_filter_3tap_common_8_neon
endfunc

function ff_hevc_ref_filter_3tap_16x16_8_neon, export=1
        mov             x4, #32                 // n = 2*16
        b               hevc_ref_filter_3tap_common_8_neon
endfunc

function ff_hevc_ref_filter_3tap_32x32_8_neon, export=1
        mov             x4, #64                 // n = 2*32
        b               hevc_ref_filter_3tap_common_8_neon
endfunc

function hevc_ref_filter_3tap_common_8_neon, export=0
        filter_3tap_array x0, x2, x4
        filter_3tap_corner
        filter_3tap_array x1, x3, x4
        ret
endfunc

.purgem filter_3tap_compute
.purgem filter_3tap_array
.purgem filter_3tap_corner

// =============================================================================
// Reference Sample Filtering — Strong Intra Smoothing
// =============================================================================

/*
 * Strong intra smoothing (32x32 luma only):
 *   filtered_top[i] = ((64-(i+1))*top[-1] + (i+1)*top[63] + 32) >> 6
 *   left[i]         = ((64-(i+1))*left[-1] + (i+1)*left[63] + 32) >> 6
 *   for i = 0..62
 *
 * Also sets: filtered_top[-1] = top[-1], filtered_top[63] = top[63]
 *
 * Signature: void ff_hevc_ref_filter_strong_8_neon(
 *     uint8_t *filtered_top,  // x0
 *     uint8_t *left,          // x1
 *     const uint8_t *top)     // x2
 *
 * NEON approach:
 *   Preloaded weights dec={63..1,0} in v0-v3, inc={1..63,0} in v4-v7.
 *   Two 16-byte blocks interleaved per pair, written via st1 {v22,v23},
 *   hiding the rshrn→st1 latency. Weight[63]=0 lets lane 15 fall out as
 *   zero; one strb restores output[63] to the correct end value.
 */

// Precomputed weight tables in .rodata
const filter_strong_weights_inc, align=4
        .byte    1,  2,  3,  4,  5,  6,  7,  8
        .byte    9, 10, 11, 12, 13, 14, 15, 16
        .byte   17, 18, 19, 20, 21, 22, 23, 24
        .byte   25, 26, 27, 28, 29, 30, 31, 32
        .byte   33, 34, 35, 36, 37, 38, 39, 40
        .byte   41, 42, 43, 44, 45, 46, 47, 48
        .byte   49, 50, 51, 52, 53, 54, 55, 56
        .byte   57, 58, 59, 60, 61, 62, 63,  0
endconst

const filter_strong_weights_dec, align=4
        .byte   63, 62, 61, 60, 59, 58, 57, 56
        .byte   55, 54, 53, 52, 51, 50, 49, 48
        .byte   47, 46, 45, 44, 43, 42, 41, 40
        .byte   39, 38, 37, 36, 35, 34, 33, 32
        .byte   31, 30, 29, 28, 27, 26, 25, 24
        .byte   23, 22, 21, 20, 19, 18, 17, 16
        .byte   15, 14, 13, 12, 11, 10,  9,  8
        .byte    7,  6,  5,  4,  3,  2,  1,  0
endconst

// Macro: apply strong smoothing to one 63-element array
// x_out = output pointer (index 0), w_start = start pixel, w_end = end pixel
// Weights must be preloaded: v0-v3 = dec weights, v4-v7 = inc weights (16b each)
// Interleave two 16-byte blocks to hide rshrn→st1 latency on in-order cores.
.macro strong_smooth x_out, w_start, w_end
        dup             v16.16b, \w_start       // broadcast start
        dup             v17.16b, \w_end         // broadcast end
        mov             x14, \x_out

        // Blocks 0+1 interleaved: indices 0-31
        umull           v18.8h, v0.8b, v16.8b   // blk0: dec_lo * start
        umull           v20.8h, v1.8b, v16.8b   // blk1: dec_lo * start
        umull2          v19.8h, v0.16b, v16.16b // blk0: dec_hi * start
        umull2          v21.8h, v1.16b, v16.16b // blk1: dec_hi * start
        umlal           v18.8h, v4.8b, v17.8b   // blk0: + inc_lo * end
        umlal           v20.8h, v5.8b, v17.8b   // blk1: + inc_lo * end
        umlal2          v19.8h, v4.16b, v17.16b // blk0: + inc_hi * end
        umlal2          v21.8h, v5.16b, v17.16b // blk1: + inc_hi * end
        rshrn           v22.8b, v18.8h, #6      // blk0: narrow lo
        rshrn           v23.8b, v20.8h, #6      // blk1: narrow lo
        rshrn2          v22.16b, v19.8h, #6     // blk0: narrow hi
        rshrn2          v23.16b, v21.8h, #6     // blk1: narrow hi
        st1             {v22.16b, v23.16b}, [x14], #32

        // Blocks 2+3 interleaved: indices 32-63
        // Weight at index 63 is zero, so v23.b[15] computes 0; we store all
        // 32 bytes and fix up output[63] with a scalar strb afterward.
        umull           v18.8h, v2.8b, v16.8b   // blk2: dec_lo * start
        umull           v20.8h, v3.8b, v16.8b   // blk3: dec_lo * start
        umull2          v19.8h, v2.16b, v16.16b // blk2: dec_hi * start
        umull2          v21.8h, v3.16b, v16.16b // blk3: dec_hi * start
        umlal           v18.8h, v6.8b, v17.8b   // blk2: + inc_lo * end
        umlal           v20.8h, v7.8b, v17.8b   // blk3: + inc_lo * end
        umlal2          v19.8h, v6.16b, v17.16b // blk2: + inc_hi * end
        umlal2          v21.8h, v7.16b, v17.16b // blk3: + inc_hi * end
        rshrn           v22.8b, v18.8h, #6      // blk2: narrow lo
        rshrn           v23.8b, v20.8h, #6      // blk3: narrow lo
        rshrn2          v22.16b, v19.8h, #6     // blk2: narrow hi
        rshrn2          v23.16b, v21.8h, #6     // blk3: narrow hi
        st1             {v22.16b, v23.16b}, [x14] // indices 32-63
        strb            \w_end, [x14, #31]      // restore output[63]
.endm

function ff_hevc_ref_filter_strong_8_neon, export=1
        ldrb            w10, [x2, #-1]          // top[-1]
        strb            w10, [x0, #-1]          // filtered_top[-1]
        ldrb            w11, [x2, #63]          // top[63]
        strb            w11, [x0, #63]          // filtered_top[63]

        // Preload all weight tables into registers (shared across both passes)
        movrel          x8, filter_strong_weights_dec
        movrel          x9, filter_strong_weights_inc
        ld1             {v0.16b, v1.16b, v2.16b, v3.16b}, [x8]
        ld1             {v4.16b, v5.16b, v6.16b, v7.16b}, [x9]

        // Smooth top → filtered_top[0..62]
        strong_smooth   x0, w10, w11

        // Smooth left → left[0..62] in-place
        ldrb            w10, [x1, #-1]          // left[-1]
        ldrb            w11, [x1, #63]          // left[63]
        strong_smooth   x1, w10, w11

        ret
endfunc

.purgem strong_smooth

// =============================================================================
// Shared Angular & 10-bit Constant Tables
// =============================================================================

// intra_pred_angle[mode - 2] for mode = 2..34 (signed 8-bit)
const hevc_intra_pred_angle, align=4
        .byte    32,  26,  21,  17,  13,   9,   5,   2,   0,  -2,  -5,  -9, -13, -17, -21, -26
        .byte   -32, -26, -21, -17, -13,  -9,  -5,  -2,   0,   2,   5,   9,  13,  17,  21,  26
        .byte    32,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0,   0
endconst

// -inv_angle[mode - 11] for mode = 11..25 (positive uint16_t)
const hevc_pos_inv_angle, align=4
        .hword  4096, 1638,  910,  630,  482,  390,  315,  256
        .hword   315,  390,  482,  630,  910, 1638, 4096,    0
endconst

// 16-bit planar weight tables (suffixes of dec and prefixes of inc serve all sizes)
const planar_weights16_dec, align=4
        .hword  31, 30, 29, 28, 27, 26, 25, 24
        .hword  23, 22, 21, 20, 19, 18, 17, 16
        .hword  15, 14, 13, 12, 11, 10,  9,  8
        .hword   7,  6,  5,  4,  3,  2,  1,  0
endconst

const planar_weights16_inc, align=4
        .hword   1,  2,  3,  4,  5,  6,  7,  8
        .hword   9, 10, 11, 12, 13, 14, 15, 16
        .hword  17, 18, 19, 20, 21, 22, 23, 24
        .hword  25, 26, 27, 28, 29, 30, 31, 32
endconst

// =============================================================================
// Transpose Helpers (scratch v0-v7 -> v16-v23, zero callee-saved regs)
// =============================================================================

// 8x8 byte transpose: v0.8b..v7.8b -> v16.8b..v23.8b
.macro transpose_8x8_8b
        trn1            v16.8b, v0.8b, v1.8b
        trn2            v17.8b, v0.8b, v1.8b
        trn1            v18.8b, v2.8b, v3.8b
        trn2            v19.8b, v2.8b, v3.8b
        trn1            v20.8b, v4.8b, v5.8b
        trn2            v21.8b, v4.8b, v5.8b
        trn1            v22.8b, v6.8b, v7.8b
        trn2            v23.8b, v6.8b, v7.8b

        trn1            v0.4h,  v16.4h, v18.4h
        trn2            v4.4h,  v16.4h, v18.4h
        trn1            v1.4h,  v17.4h, v19.4h
        trn2            v5.4h,  v17.4h, v19.4h
        trn1            v2.4h,  v20.4h, v22.4h
        trn2            v6.4h,  v20.4h, v22.4h
        trn1            v3.4h,  v21.4h, v23.4h
        trn2            v7.4h,  v21.4h, v23.4h

        trn1            v16.2s, v0.2s, v2.2s    // row 0
        trn2            v20.2s, v0.2s, v2.2s    // row 4
        trn1            v17.2s, v1.2s, v3.2s    // row 1
        trn2            v21.2s, v1.2s, v3.2s    // row 5
        trn1            v18.2s, v4.2s, v6.2s    // row 2
        trn2            v22.2s, v4.2s, v6.2s    // row 6
        trn1            v19.2s, v5.2s, v7.2s    // row 3
        trn2            v23.2s, v5.2s, v7.2s    // row 7
.endm

// Double-pumped 8x16 byte transpose: v0.16b..v7.16b -> v16.16b..v23.16b
// Low 64b of v16..v23 = rows 0..7, High 64b of v16..v23 = rows 8..15
.macro transpose_8x16_8b
        trn1            v16.16b, v0.16b, v1.16b
        trn2            v17.16b, v0.16b, v1.16b
        trn1            v18.16b, v2.16b, v3.16b
        trn2            v19.16b, v2.16b, v3.16b
        trn1            v20.16b, v4.16b, v5.16b
        trn2            v21.16b, v4.16b, v5.16b
        trn1            v22.16b, v6.16b, v7.16b
        trn2            v23.16b, v6.16b, v7.16b

        trn1            v0.8h,   v16.8h, v18.8h
        trn2            v4.8h,   v16.8h, v18.8h
        trn1            v1.8h,   v17.8h, v19.8h
        trn2            v5.8h,   v17.8h, v19.8h
        trn1            v2.8h,   v20.8h, v22.8h
        trn2            v6.8h,   v20.8h, v22.8h
        trn1            v3.8h,   v21.8h, v23.8h
        trn2            v7.8h,   v21.8h, v23.8h

        trn1            v16.4s,  v0.4s,  v2.4s  // rows 0 | 8
        trn2            v20.4s,  v0.4s,  v2.4s  // rows 4 | 12
        trn1            v17.4s,  v1.4s,  v3.4s  // rows 1 | 9
        trn2            v21.4s,  v1.4s,  v3.4s  // rows 5 | 13
        trn1            v18.4s,  v4.4s,  v6.4s  // rows 2 | 10
        trn2            v22.4s,  v4.4s,  v6.4s  // rows 6 | 14
        trn1            v19.4s,  v5.4s,  v7.4s  // rows 3 | 11
        trn2            v23.4s,  v5.4s,  v7.4s  // rows 7 | 15
.endm

// 8x8 16-bit transpose: v0.8h..v7.8h -> v16.8h..v23.8h
.macro transpose_8x8_16b
        trn1            v16.8h, v0.8h, v1.8h
        trn2            v17.8h, v0.8h, v1.8h
        trn1            v18.8h, v2.8h, v3.8h
        trn2            v19.8h, v2.8h, v3.8h
        trn1            v20.8h, v4.8h, v5.8h
        trn2            v21.8h, v4.8h, v5.8h
        trn1            v22.8h, v6.8h, v7.8h
        trn2            v23.8h, v6.8h, v7.8h

        trn1            v0.4s,  v16.4s, v18.4s
        trn2            v4.4s,  v16.4s, v18.4s
        trn1            v1.4s,  v17.4s, v19.4s
        trn2            v5.4s,  v17.4s, v19.4s
        trn1            v2.4s,  v20.4s, v22.4s
        trn2            v6.4s,  v20.4s, v22.4s
        trn1            v3.4s,  v21.4s, v23.4s
        trn2            v7.4s,  v21.4s, v23.4s

        trn1            v16.2d, v0.2d, v2.2d    // row 0
        trn2            v20.2d, v0.2d, v2.2d    // row 4
        trn1            v17.2d, v1.2d, v3.2d    // row 1
        trn2            v21.2d, v1.2d, v3.2d    // row 5
        trn1            v18.2d, v4.2d, v6.2d    // row 2
        trn2            v22.2d, v4.2d, v6.2d    // row 6
        trn1            v19.2d, v5.2d, v7.2d    // row 3
        trn2            v23.2d, v5.2d, v7.2d    // row 7
.endm

// =============================================================================
// 8-bit Angular Prediction — All 33 Modes (2..34) x 4 Sizes (4x4..32x32)
// =============================================================================

.macro ang_ref_setup_8 size, shift
        mov             x14, sp
        tbz             w7, #31, 2f
  .if \shift > 0
        asr             w8, w7, #\shift
  .else
        mov             w8, w7
  .endif
        cmn             w8, #1
        b.ge            2f
        sub             sp, sp, #160
        mov             x9, x6
        add             x6, sp, #64
  .if \size == 4
        ldr             d0, [x9]
        str             d0, [x6]
  .elseif \size == 8
        ldr             q0, [x9]
        str             q0, [x6]
  .elseif \size == 16
        ldp             q0, q1, [x9]
        stp             q0, q1, [x6]
  .else
        ldp             q0, q1, [x9]
        ldr             q2, [x9, #32]
        stp             q0, q1, [x6]
        str             q2, [x6, #32]
  .endif
        sub             w10, w5, #11
        movrel          x9, hevc_pos_inv_angle
        ldrh            w10, [x9, x10, lsl #1]
        add             w11, w10, #128
        mov             x13, x6
        neg             w8, w8
1:
        lsr             w15, w11, #8
        ldrb            w15, [x12, x15]
        strb            w15, [x13, #-1]!
        add             w11, w11, w10
        subs            w8, w8, #1
        b.ne            1b
2:
        add             x6, x6, #1              // x6 = ref + 1
.endm

.macro ang8_col8 dst_v
        asr             w10, w9, #5
        and             w11, w9, #31
        sub             w12, w15, w11
        add             w9, w9, w7
        add             x13, x6, w10, sxtw
        ldr             d24, [x13]
        ldr             d25, [x13, #1]
        dup             v26.8b, w12
        dup             v27.8b, w11
        umull           v24.8h, v24.8b, v26.8b
        umlal           v24.8h, v25.8b, v27.8b
        rshrn           \dst_v\().8b, v24.8h, #5
.endm

.macro ang8_col16 dst_v
        asr             w10, w9, #5
        and             w11, w9, #31
        sub             w12, w15, w11
        add             w9, w9, w7
        add             x13, x6, w10, sxtw
        ldr             q24, [x13]
        ldr             q25, [x13, #1]
        dup             v26.16b, w12
        dup             v27.16b, w11
        umull           v28.8h, v24.8b, v26.8b
        umull2          v29.8h, v24.16b, v26.16b
        umlal           v28.8h, v25.8b, v27.8b
        umlal2          v29.8h, v25.16b, v27.16b
        rshrn           \dst_v\().8b, v28.8h, #5
        rshrn2          \dst_v\().16b, v29.8h, #5
.endm

// -----------------------------------------------------------------------------
// pred_angular_4x4_8_neon
// -----------------------------------------------------------------------------
function ff_hevc_pred_angular_4x4_8_neon, export=1
        cmp             w5, #18
        b.lt            .Lang4_8_h

        cmp             w5, #26
        b.eq            .Lang4_8_m26
        cmp             w5, #34
        b.eq            .Lang4_8_m34
        cmp             w5, #18
        b.eq            .Lang4_8_m18

        movrel          x8, hevc_intra_pred_angle
        sub             w9, w5, #2
        ldrsb           w7, [x8, x9]
        sub             x6, x1, #1
        sub             x12, x2, #1
        ang_ref_setup_8 4, 3

        mov             w9, w7
        mov             w15, #32
        mov             w16, #4
.Lang4_8_vloop:
        asr             w10, w9, #5
        and             w11, w9, #31
        sub             w12, w15, w11
        add             w9, w9, w7
        add             x13, x6, w10, sxtw
        ldr             s0, [x13]
        ldr             s1, [x13, #1]
        dup             v2.8b, w12
        dup             v3.8b, w11
        umull           v0.8h, v0.8b, v2.8b
        umlal           v0.8h, v1.8b, v3.8b
        rshrn           v0.8b, v0.8h, #5
        str             s0, [x0]
        add             x0, x0, x3
        subs            w16, w16, #1
        b.ne            .Lang4_8_vloop
        mov             sp, x14
        ret

.Lang4_8_m26:
        ldr             s0, [x1]
        add             x10, x0, x3, lsl #1
        str             s0, [x0]
        str             s0, [x0, x3]
        str             s0, [x10]
        str             s0, [x10, x3]
        cbnz            w4, 9f
        ld1r            {v5.8b}, [x1]
        sub             x8, x2, #1
        ld1r            {v1.8b}, [x8]
        ldr             s2, [x2]
        uhsub           v2.8b, v2.8b, v1.8b
        usqadd          v5.8b, v2.8b
        add             x9, x0, x3
        add             x11, x10, x3
        st1             {v5.b}[0], [x0]
        st1             {v5.b}[1], [x9]
        st1             {v5.b}[2], [x10]
        st1             {v5.b}[3], [x11]
9:      ret

.Lang4_8_m34:
        ldr             s0, [x1, #1]
        ldr             s1, [x1, #2]
        ldr             s2, [x1, #3]
        ldr             s3, [x1, #4]
        add             x10, x0, x3, lsl #1
        str             s0, [x0]
        str             s1, [x0, x3]
        str             s2, [x10]
        str             s3, [x10, x3]
        ret

.Lang4_8_m18:
        ldr             s0, [x2]
        rev32           v0.8b, v0.8b
        ldr             s1, [x1, #-1]
        ins             v0.s[1], v1.s[0]
        ext             v2.8b, v0.8b, v0.8b, #3
        ext             v3.8b, v0.8b, v0.8b, #2
        ext             v4.8b, v0.8b, v0.8b, #1
        add             x10, x0, x3, lsl #1
        str             s1, [x0]
        str             s2, [x0, x3]
        str             s3, [x10]
        str             s4, [x10, x3]
        ret

.Lang4_8_h:
        cmp             w5, #10
        b.eq            .Lang4_8_m10
        cmp             w5, #2
        b.eq            .Lang4_8_m2

        movrel          x8, hevc_intra_pred_angle
        sub             w9, w5, #2
        ldrsb           w7, [x8, x9]
        sub             x6, x2, #1
        sub             x12, x1, #1
        ang_ref_setup_8 4, 3

        mov             w9, w7
        mov             w15, #32
.macro ang4_8_col dst_v
        asr             w10, w9, #5
        and             w11, w9, #31
        sub             w12, w15, w11
        add             w9, w9, w7
        add             x13, x6, w10, sxtw
        ldr             s24, [x13]
        ldr             s25, [x13, #1]
        dup             v26.8b, w12
        dup             v27.8b, w11
        umull           v24.8h, v24.8b, v26.8b
        umlal           v24.8h, v25.8b, v27.8b
        rshrn           \dst_v\().8b, v24.8h, #5
.endm
        ang4_8_col      v0
        ang4_8_col      v1
        ang4_8_col      v2
        ang4_8_col      v3
.purgem ang4_8_col

        zip1            v4.8b, v0.8b, v1.8b
        zip1            v5.8b, v2.8b, v3.8b
        zip1            v0.4h, v4.4h, v5.4h
        zip2            v1.4h, v4.4h, v5.4h
        st1             {v0.s}[0], [x0], x3
        st1             {v0.s}[1], [x0], x3
        st1             {v1.s}[0], [x0], x3
        st1             {v1.s}[1], [x0]
        mov             sp, x14
        ret

.Lang4_8_m10:
        ld4r            {v0.8b, v1.8b, v2.8b, v3.8b}, [x2]
        add             x10, x0, x3, lsl #1
        str             s0, [x0]
        str             s1, [x0, x3]
        str             s2, [x10]
        str             s3, [x10, x3]
        cbnz            w4, 9f
        sub             x7, x1, #1
        ld1r            {v5.8b}, [x2]
        ld1r            {v1.8b}, [x7]
        ldr             s2, [x1]
        uhsub           v2.8b, v2.8b, v1.8b
        usqadd          v5.8b, v2.8b
        str             s5, [x0]
9:      ret

.Lang4_8_m2:
        ldr             s0, [x2, #1]
        ldr             s1, [x2, #2]
        ldr             s2, [x2, #3]
        ldr             s3, [x2, #4]
        add             x10, x0, x3, lsl #1
        str             s0, [x0]
        str             s1, [x0, x3]
        str             s2, [x10]
        str             s3, [x10, x3]
        ret
endfunc

// -----------------------------------------------------------------------------
// pred_angular_8x8_8_neon
// -----------------------------------------------------------------------------
function ff_hevc_pred_angular_8x8_8_neon, export=1
        cmp             w5, #18
        b.lt            .Lang8_8_h

        cmp             w5, #26
        b.eq            .Lang8_8_m26
        cmp             w5, #34
        b.eq            .Lang8_8_m34
        cmp             w5, #18
        b.eq            .Lang8_8_m18

        movrel          x8, hevc_intra_pred_angle
        sub             w9, w5, #2
        ldrsb           w7, [x8, x9]
        sub             x6, x1, #1
        sub             x12, x2, #1
        ang_ref_setup_8 8, 2

        mov             w9, w7
        mov             w15, #32
        mov             w16, #8
.Lang8_8_vloop:
        asr             w10, w9, #5
        and             w11, w9, #31
        sub             w12, w15, w11
        add             w9, w9, w7
        add             x13, x6, w10, sxtw
        ldr             d0, [x13]
        ldr             d1, [x13, #1]
        dup             v2.8b, w12
        dup             v3.8b, w11
        umull           v0.8h, v0.8b, v2.8b
        umlal           v0.8h, v1.8b, v3.8b
        rshrn           v0.8b, v0.8h, #5
        str             d0, [x0]
        add             x0, x0, x3
        subs            w16, w16, #1
        b.ne            .Lang8_8_vloop
        mov             sp, x14
        ret

.Lang8_8_m26:
        ldr             d0, [x1]
        add             x10, x0, x3, lsl #1
        add             x11, x0, x3, lsl #2
        str             d0, [x0]
        str             d0, [x0, x3]
        str             d0, [x10]
        str             d0, [x10, x3]
        add             x12, x11, x3, lsl #1
        str             d0, [x11]
        str             d0, [x11, x3]
        str             d0, [x12]
        str             d0, [x12, x3]
        cbnz            w4, 9f
        ld1r            {v5.8b}, [x1]
        sub             x8, x2, #1
        ld1r            {v1.8b}, [x8]
        ldr             d2, [x2]
        uhsub           v2.8b, v2.8b, v1.8b
        usqadd          v5.8b, v2.8b
        add             x9, x0, x3
        add             x13, x10, x3
        st1             {v5.b}[0], [x0]
        st1             {v5.b}[1], [x9]
        st1             {v5.b}[2], [x10]
        st1             {v5.b}[3], [x13]
        add             x9, x11, x3
        add             x13, x12, x3
        st1             {v5.b}[4], [x11]
        st1             {v5.b}[5], [x9]
        st1             {v5.b}[6], [x12]
        st1             {v5.b}[7], [x13]
9:      ret

.Lang8_8_m34:
        ldr             d0, [x1, #1]
        ldr             d1, [x1, #2]
        ldr             d2, [x1, #3]
        ldr             d3, [x1, #4]
        ldr             d4, [x1, #5]
        ldr             d5, [x1, #6]
        ldr             d6, [x1, #7]
        ldr             d7, [x1, #8]
        add             x10, x0, x3, lsl #1
        add             x11, x0, x3, lsl #2
        str             d0, [x0]
        str             d1, [x0, x3]
        str             d2, [x10]
        str             d3, [x10, x3]
        add             x12, x11, x3, lsl #1
        str             d4, [x11]
        str             d5, [x11, x3]
        str             d6, [x12]
        str             d7, [x12, x3]
        ret

.Lang8_8_m18:
        ldr             d0, [x2]
        rev64           v0.8b, v0.8b
        ldr             d1, [x1, #-1]
        ext             v2.8b, v0.8b, v1.8b, #7
        ext             v3.8b, v0.8b, v1.8b, #6
        ext             v4.8b, v0.8b, v1.8b, #5
        ext             v5.8b, v0.8b, v1.8b, #4
        ext             v6.8b, v0.8b, v1.8b, #3
        ext             v7.8b, v0.8b, v1.8b, #2
        ext             v16.8b, v0.8b, v1.8b, #1
        add             x10, x0, x3, lsl #1
        add             x11, x0, x3, lsl #2
        str             d1, [x0]
        str             d2, [x0, x3]
        str             d3, [x10]
        str             d4, [x10, x3]
        add             x12, x11, x3, lsl #1
        str             d5, [x11]
        str             d6, [x11, x3]
        str             d7, [x12]
        str             d16, [x12, x3]
        ret

.Lang8_8_h:
        cmp             w5, #10
        b.eq            .Lang8_8_m10
        cmp             w5, #2
        b.eq            .Lang8_8_m2

        movrel          x8, hevc_intra_pred_angle
        sub             w9, w5, #2
        ldrsb           w7, [x8, x9]
        sub             x6, x2, #1
        sub             x12, x1, #1
        ang_ref_setup_8 8, 2

        mov             w9, w7
        mov             w15, #32
        ang8_col8       v0
        ang8_col8       v1
        ang8_col8       v2
        ang8_col8       v3
        ang8_col8       v4
        ang8_col8       v5
        ang8_col8       v6
        ang8_col8       v7

        transpose_8x8_8b

        add             x10, x0, x3, lsl #1
        add             x11, x0, x3, lsl #2
        str             d16, [x0]
        str             d17, [x0, x3]
        str             d18, [x10]
        str             d19, [x10, x3]
        add             x12, x11, x3, lsl #1
        str             d20, [x11]
        str             d21, [x11, x3]
        str             d22, [x12]
        str             d23, [x12, x3]
        mov             sp, x14
        ret

.Lang8_8_m10:
        add             x8, x0, x3
        lsl             x9, x3, #1
        mov             x6, x0
        mov             x7, x2
        ld4r            {v0.8b, v1.8b, v2.8b, v3.8b}, [x2], #4
        st1             {v0.8b}, [x0], x9
        st1             {v1.8b}, [x8], x9
        ld4r            {v4.8b, v5.8b, v6.8b, v7.8b}, [x2]
        st1             {v2.8b}, [x0], x9
        st1             {v3.8b}, [x8], x9
        st1             {v4.8b}, [x0], x9
        st1             {v5.8b}, [x8], x9
        st1             {v6.8b}, [x0]
        st1             {v7.8b}, [x8]
        cbnz            w4, 9f
        sub             x10, x1, #1
        ld1r            {v5.8b}, [x7]
        ld1r            {v1.8b}, [x10]
        ldr             d2, [x1]
        uhsub           v2.8b, v2.8b, v1.8b
        usqadd          v5.8b, v2.8b
        str             d5, [x6]
9:      ret

.Lang8_8_m2:
        ldr             d0, [x2, #1]
        ldr             d1, [x2, #2]
        ldr             d2, [x2, #3]
        ldr             d3, [x2, #4]
        ldr             d4, [x2, #5]
        ldr             d5, [x2, #6]
        ldr             d6, [x2, #7]
        ldr             d7, [x2, #8]
        add             x10, x0, x3, lsl #1
        add             x11, x0, x3, lsl #2
        str             d0, [x0]
        str             d1, [x0, x3]
        str             d2, [x10]
        str             d3, [x10, x3]
        add             x12, x11, x3, lsl #1
        str             d4, [x11]
        str             d5, [x11, x3]
        str             d6, [x12]
        str             d7, [x12, x3]
        ret
endfunc

// -----------------------------------------------------------------------------
// pred_angular_16x16_8_neon
// -----------------------------------------------------------------------------
function ff_hevc_pred_angular_16x16_8_neon, export=1
        cmp             w5, #18
        b.lt            .Lang16_8_h

        cmp             w5, #26
        b.eq            .Lang16_8_m26
        cmp             w5, #34
        b.eq            .Lang16_8_m34
        cmp             w5, #18
        b.eq            .Lang16_8_m18

        movrel          x8, hevc_intra_pred_angle
        sub             w9, w5, #2
        ldrsb           w7, [x8, x9]
        sub             x6, x1, #1
        sub             x12, x2, #1
        ang_ref_setup_8 16, 1

        mov             w9, w7
        mov             w15, #32
        mov             w16, #16
.Lang16_8_vloop:
        asr             w10, w9, #5
        and             w11, w9, #31
        sub             w12, w15, w11
        add             w9, w9, w7
        add             x13, x6, w10, sxtw
        ldr             q0, [x13]
        ldr             q1, [x13, #1]
        dup             v2.16b, w12
        dup             v3.16b, w11
        umull           v4.8h, v0.8b, v2.8b
        umull2          v5.8h, v0.16b, v2.16b
        umlal           v4.8h, v1.8b, v3.8b
        umlal2          v5.8h, v1.16b, v3.16b
        rshrn           v4.8b, v4.8h, #5
        rshrn2          v4.16b, v5.8h, #5
        str             q4, [x0]
        add             x0, x0, x3
        subs            w16, w16, #1
        b.ne            .Lang16_8_vloop
        mov             sp, x14
        ret

.Lang16_8_m26:
        ldr             q0, [x1]
        mov             x7, x0
        add             x8, x0, x3
        lsl             x9, x3, #1
        mov             w10, #8
1:
        str             q0, [x7]
        str             q0, [x8]
        add             x7, x7, x9
        add             x8, x8, x9
        subs            w10, w10, #1
        b.ne            1b
        cbnz            w4, 9f
        ld1r            {v5.16b}, [x1]
        sub             x8, x2, #1
        ld1r            {v1.16b}, [x8]
        ldr             q2, [x2]
        uhsub           v2.16b, v2.16b, v1.16b
        usqadd          v5.16b, v2.16b
        add             x10, x0, x3, lsl #1
        add             x9, x0, x3
        add             x11, x10, x3
        st1             {v5.b}[0], [x0]
        add             x0, x10, x3, lsl #1
        st1             {v5.b}[1], [x9]
        st1             {v5.b}[2], [x10]
        st1             {v5.b}[3], [x11]
        add             x10, x0, x3, lsl #1
        add             x9, x0, x3
        add             x11, x10, x3
        st1             {v5.b}[4], [x0]
        add             x0, x10, x3, lsl #1
        st1             {v5.b}[5], [x9]
        st1             {v5.b}[6], [x10]
        st1             {v5.b}[7], [x11]
        add             x10, x0, x3, lsl #1
        add             x9, x0, x3
        add             x11, x10, x3
        st1             {v5.b}[8], [x0]
        add             x0, x10, x3, lsl #1
        st1             {v5.b}[9], [x9]
        st1             {v5.b}[10], [x10]
        st1             {v5.b}[11], [x11]
        add             x10, x0, x3, lsl #1
        add             x9, x0, x3
        add             x11, x10, x3
        st1             {v5.b}[12], [x0]
        st1             {v5.b}[13], [x9]
        st1             {v5.b}[14], [x10]
        st1             {v5.b}[15], [x11]
9:      ret

.Lang16_8_m34:
        add             x6, x1, #1
        mov             w9, #8
1:
        ldr             q0, [x6]
        ldr             q1, [x6, #1]
        add             x6, x6, #2
        str             q0, [x0]
        add             x0, x0, x3
        str             q1, [x0]
        add             x0, x0, x3
        subs            w9, w9, #1
        b.ne            1b
        ret

.Lang16_8_m18:
        ldr             q0, [x2]
        rev64           v0.16b, v0.16b
        ext             v0.16b, v0.16b, v0.16b, #8
        ldr             q1, [x1, #-1]
        str             q1, [x0]
        add             x0, x0, x3
.irp k, 15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1
        ext             v2.16b, v0.16b, v1.16b, #\k
        str             q2, [x0]
  .if \k > 1
        add             x0, x0, x3
  .endif
.endr
        ret

.Lang16_8_h:
        cmp             w5, #10
        b.eq            .Lang16_8_m10
        cmp             w5, #2
        b.eq            .Lang16_8_m2

        movrel          x8, hevc_intra_pred_angle
        sub             w9, w5, #2
        ldrsb           w7, [x8, x9]
        sub             x6, x2, #1
        sub             x12, x1, #1
        ang_ref_setup_8 16, 1

        mov             w9, w7
        mov             w15, #32
        mov             w16, #2
.Lang16_8_hloop:
        ang8_col16      v0
        ang8_col16      v1
        ang8_col16      v2
        ang8_col16      v3
        ang8_col16      v4
        ang8_col16      v5
        ang8_col16      v6
        ang8_col16      v7

        transpose_8x16_8b

        mov             x10, x0
        add             x11, x0, x3, lsl #3
        st1             {v16.d}[0], [x10], x3
        st1             {v16.d}[1], [x11], x3
        st1             {v17.d}[0], [x10], x3
        st1             {v17.d}[1], [x11], x3
        st1             {v18.d}[0], [x10], x3
        st1             {v18.d}[1], [x11], x3
        st1             {v19.d}[0], [x10], x3
        st1             {v19.d}[1], [x11], x3
        st1             {v20.d}[0], [x10], x3
        st1             {v20.d}[1], [x11], x3
        st1             {v21.d}[0], [x10], x3
        st1             {v21.d}[1], [x11], x3
        st1             {v22.d}[0], [x10], x3
        st1             {v22.d}[1], [x11], x3
        st1             {v23.d}[0], [x10]
        st1             {v23.d}[1], [x11]

        add             x0, x0, #8
        subs            w16, w16, #1
        b.ne            .Lang16_8_hloop
        mov             sp, x14
        ret

.Lang16_8_m10:
        mov             x6, x0
        mov             x7, x2
        add             x8, x0, x3
        lsl             x9, x3, #1
        add             x10, x0, x9
        add             x11, x10, x3
        lsl             x12, x3, #2
        ld4r            {v0.16b, v1.16b, v2.16b, v3.16b}, [x2], #4
        str             q0, [x0]
        str             q1, [x8]
        str             q2, [x10]
        str             q3, [x11]
        add             x0, x0, x12
        add             x8, x8, x12
        add             x10, x10, x12
        add             x11, x11, x12
        ld4r            {v0.16b, v1.16b, v2.16b, v3.16b}, [x2], #4
        str             q0, [x0]
        str             q1, [x8]
        str             q2, [x10]
        str             q3, [x11]
        add             x0, x0, x12
        add             x8, x8, x12
        add             x10, x10, x12
        add             x11, x11, x12
        ld4r            {v0.16b, v1.16b, v2.16b, v3.16b}, [x2], #4
        str             q0, [x0]
        str             q1, [x8]
        str             q2, [x10]
        str             q3, [x11]
        add             x0, x0, x12
        add             x8, x8, x12
        add             x10, x10, x12
        add             x11, x11, x12
        ld4r            {v0.16b, v1.16b, v2.16b, v3.16b}, [x2]
        str             q0, [x0]
        str             q1, [x8]
        str             q2, [x10]
        str             q3, [x11]
        cbnz            w4, 9f
        sub             x10, x1, #1
        ld1r            {v5.16b}, [x7]
        ld1r            {v1.16b}, [x10]
        ldr             q2, [x1]
        uhsub           v2.16b, v2.16b, v1.16b
        usqadd          v5.16b, v2.16b
        str             q5, [x6]
9:      ret

.Lang16_8_m2:
        add             x6, x2, #1
        mov             w9, #8
1:
        ldr             q0, [x6]
        ldr             q1, [x6, #1]
        add             x6, x6, #2
        str             q0, [x0]
        add             x0, x0, x3
        str             q1, [x0]
        add             x0, x0, x3
        subs            w9, w9, #1
        b.ne            1b
        ret
endfunc

// -----------------------------------------------------------------------------
// pred_angular_32x32_8_neon
// -----------------------------------------------------------------------------
function ff_hevc_pred_angular_32x32_8_neon, export=1
        cmp             w5, #18
        b.lt            .Lang32_8_h

        cmp             w5, #26
        b.eq            .Lang32_8_m26
        cmp             w5, #34
        b.eq            .Lang32_8_m34
        cmp             w5, #18
        b.eq            .Lang32_8_m18

        movrel          x8, hevc_intra_pred_angle
        sub             w9, w5, #2
        ldrsb           w7, [x8, x9]
        sub             x6, x1, #1
        sub             x12, x2, #1
        ang_ref_setup_8 32, 0

        mov             w9, w7
        mov             w15, #32
        mov             w16, #32
.Lang32_8_vloop:
        asr             w10, w9, #5
        and             w11, w9, #31
        sub             w12, w15, w11
        add             w9, w9, w7
        add             x13, x6, w10, sxtw
        ldp             q0, q1, [x13]
        add             x17, x13, #1
        ldp             q2, q3, [x17]
        dup             v4.16b, w12
        dup             v5.16b, w11
        umull           v6.8h,  v0.8b,  v4.8b
        umull2          v7.8h,  v0.16b, v4.16b
        umull           v16.8h, v1.8b,  v4.8b
        umull2          v17.8h, v1.16b, v4.16b
        umlal           v6.8h,  v2.8b,  v5.8b
        umlal2          v7.8h,  v2.16b, v5.16b
        umlal           v16.8h, v3.8b,  v5.8b
        umlal2          v17.8h, v3.16b, v5.16b
        rshrn           v6.8b,  v6.8h,  #5
        rshrn2          v6.16b, v7.8h,  #5
        rshrn           v16.8b, v16.8h, #5
        rshrn2          v16.16b, v17.8h, #5
        stp             q6, q16, [x0]
        add             x0, x0, x3
        subs            w16, w16, #1
        b.ne            .Lang32_8_vloop
        mov             sp, x14
        ret

.Lang32_8_m26:
        ldp             q0, q1, [x1]
        add             x8, x0, x3
        lsl             x9, x3, #1
        mov             w10, #16
1:
        stp             q0, q1, [x0]
        stp             q0, q1, [x8]
        add             x0, x0, x9
        add             x8, x8, x9
        subs            w10, w10, #1
        b.ne            1b
        ret

.Lang32_8_m34:
        add             x6, x1, #1
        add             x7, x1, #2
        add             x8, x0, x3
        lsl             x10, x3, #1
        mov             w9, #16
1:
        ldp             q0, q1, [x6]
        ldp             q2, q3, [x7]
        add             x6, x6, #2
        add             x7, x7, #2
        stp             q0, q1, [x0]
        stp             q2, q3, [x8]
        add             x0, x0, x10
        add             x8, x8, x10
        subs            w9, w9, #1
        b.ne            1b
        ret

.Lang32_8_m18:
        sub             sp, sp, #64
        ldp             q0, q1, [x2]
        rev64           v0.16b, v0.16b
        rev64           v1.16b, v1.16b
        ext             v0.16b, v0.16b, v0.16b, #8
        ext             v1.16b, v1.16b, v1.16b, #8
        stp             q1, q0, [sp]
        sub             x8, x1, #1
        ldp             q2, q3, [x8]
        stp             q2, q3, [sp, #32]
        add             x9, sp, #32
        mov             w10, #32
1:
        ldp             q0, q1, [x9]
        sub             x9, x9, #1
        stp             q0, q1, [x0]
        add             x0, x0, x3
        subs            w10, w10, #1
        b.ne            1b
        add             sp, sp, #64
        ret

.Lang32_8_h:
        cmp             w5, #10
        b.eq            .Lang32_8_m10
        cmp             w5, #2
        b.eq            .Lang32_8_m2

        movrel          x8, hevc_intra_pred_angle
        sub             w9, w5, #2
        ldrsb           w7, [x8, x9]
        sub             x6, x2, #1
        sub             x12, x1, #1
        ang_ref_setup_8 32, 0

        mov             w15, #32
        mov             w4, #2
.Lang32_8_hy:
        mov             x17, x0
        mov             w9, w7
        mov             w16, #4
.Lang32_8_hx:
        ang8_col16      v0
        ang8_col16      v1
        ang8_col16      v2
        ang8_col16      v3
        ang8_col16      v4
        ang8_col16      v5
        ang8_col16      v6
        ang8_col16      v7

        transpose_8x16_8b

        mov             x10, x17
        add             x11, x17, x3, lsl #3
        st1             {v16.d}[0], [x10], x3
        st1             {v16.d}[1], [x11], x3
        st1             {v17.d}[0], [x10], x3
        st1             {v17.d}[1], [x11], x3
        st1             {v18.d}[0], [x10], x3
        st1             {v18.d}[1], [x11], x3
        st1             {v19.d}[0], [x10], x3
        st1             {v19.d}[1], [x11], x3
        st1             {v20.d}[0], [x10], x3
        st1             {v20.d}[1], [x11], x3
        st1             {v21.d}[0], [x10], x3
        st1             {v21.d}[1], [x11], x3
        st1             {v22.d}[0], [x10], x3
        st1             {v22.d}[1], [x11], x3
        st1             {v23.d}[0], [x10]
        st1             {v23.d}[1], [x11]

        add             x17, x17, #8
        subs            w16, w16, #1
        b.ne            .Lang32_8_hx

        add             x6, x6, #16
        add             x0, x0, x3, lsl #4
        subs            w4, w4, #1
        b.ne            .Lang32_8_hy
        mov             sp, x14
        ret

.Lang32_8_m10:
        mov             w7, #32
        add             x8, x0, x3
        lsl             x9, x3, #1
1:
        ld2r            {v0.16b, v1.16b}, [x2], #2
        subs            w7, w7, #2
        stp             q0, q0, [x0]
        stp             q1, q1, [x8]
        add             x0, x0, x9
        add             x8, x8, x9
        b.gt            1b
        ret

.Lang32_8_m2:
        add             x6, x2, #1
        add             x7, x2, #2
        add             x8, x0, x3
        lsl             x10, x3, #1
        mov             w9, #16
1:
        ldp             q0, q1, [x6]
        ldp             q2, q3, [x7]
        add             x6, x6, #2
        add             x7, x7, #2
        stp             q0, q1, [x0]
        stp             q2, q3, [x8]
        add             x0, x0, x10
        add             x8, x8, x10
        subs            w9, w9, #1
        b.ne            1b
        ret
endfunc

.purgem ang_ref_setup_8
.purgem ang8_col8
.purgem ang8_col16

// =============================================================================
// 10-bit (and 9/12-bit where valid) HEVC Intra Prediction NEON
// NOTE: stride (x3) is passed in PIXELS -> shifted left by 1 for byte stride!
// =============================================================================

function ff_hevc_pred_dc_4x4_10_neon, export=1
        lsl             x3, x3, #1
        ldr             d0, [x1]
        ldr             d1, [x2]
        uaddlv          s2, v0.4h
        uaddlv          s3, v1.4h
        add             v2.2s, v2.2s, v3.2s
        add             x5, x0, x3, lsl #1
        urshr           v2.2s, v2.2s, #3
        dup             v2.4h, v2.h[0]

        str             d2, [x0]
        str             d2, [x0, x3]
        str             d2, [x5]
        str             d2, [x5, x3]
        cbnz            w4, 2f

        add             v6.4h, v2.4h, v2.4h
        add             v3.4h, v6.4h, v2.4h
        add             v7.4h, v0.4h, v1.4h
        add             v4.4h, v0.4h, v3.4h
        add             v5.4h, v1.4h, v3.4h
        add             v7.4h, v7.4h, v6.4h
        urshr           v4.4h, v4.4h, #2
        urshr           v5.4h, v5.4h, #2
        urshr           v7.4h, v7.4h, #2
        ins             v4.h[0], v7.h[0]
        str             d4, [x0]

        add             x6, x0, x3
        add             x7, x5, x3
        st1             {v5.h}[1], [x6]
        st1             {v5.h}[2], [x5]
        st1             {v5.h}[3], [x7]
2:      ret
endfunc

function ff_hevc_pred_dc_8x8_10_neon, export=1
        lsl             x3, x3, #1
        ldr             q0, [x1]
        ldr             q1, [x2]
        uaddlv          s2, v0.8h
        uaddlv          s3, v1.8h
        add             v2.2s, v2.2s, v3.2s
        urshr           v2.2s, v2.2s, #4
        dup             v2.8h, v2.h[0]
        cbnz            w4, 2f

        add             v6.8h, v2.8h, v2.8h
        add             v3.8h, v6.8h, v2.8h
        add             v7.4h, v0.4h, v1.4h
        add             v4.8h, v0.8h, v3.8h
        add             v5.8h, v1.8h, v3.8h
        add             v7.4h, v7.4h, v6.4h
        urshr           v4.8h, v4.8h, #2
        urshr           v5.8h, v5.8h, #2
        urshr           v7.4h, v7.4h, #2
        ins             v4.h[0], v7.h[0]

        str             q4, [x0]
        add             x15, x0, x3, lsl #1
        str             q2, [x0, x3]
        add             x5, x0, x3, lsl #2
        str             q2, [x15]
        str             q2, [x15, x3]
        str             q2, [x5]
        add             x15, x5, x3, lsl #1
        str             q2, [x5, x3]
        str             q2, [x15]
        str             q2, [x15, x3]

        add             x6, x0, x3
        add             x7, x0, x3, lsl #1
        add             x8, x7, x3
        st1             {v5.h}[1], [x6]
        st1             {v5.h}[2], [x7]
        st1             {v5.h}[3], [x8]
        st1             {v5.h}[4], [x5]
        add             x6, x5, x3
        add             x7, x5, x3, lsl #1
        add             x8, x7, x3
        st1             {v5.h}[5], [x6]
        st1             {v5.h}[6], [x7]
        st1             {v5.h}[7], [x8]
        ret

2:
        str             q2, [x0]
        add             x15, x0, x3, lsl #1
        str             q2, [x0, x3]
        add             x5, x0, x3, lsl #2
        str             q2, [x15]
        str             q2, [x15, x3]
        str             q2, [x5]
        add             x15, x5, x3, lsl #1
        str             q2, [x5, x3]
        str             q2, [x15]
        str             q2, [x15, x3]
        ret
endfunc

function ff_hevc_pred_dc_16x16_10_neon, export=1
        lsl             x3, x3, #1
        ldp             q0, q1, [x1]
        ldp             q2, q3, [x2]
        add             v4.8h, v0.8h, v1.8h
        add             v5.8h, v2.8h, v3.8h
        uaddlv          s4, v4.8h
        uaddlv          s5, v5.8h
        add             v4.2s, v4.2s, v5.2s
        urshr           v4.2s, v4.2s, #5
        dup             v4.8h, v4.h[0]
        cbnz            w4, 2f

        add             v6.8h, v4.8h, v4.8h
        add             v7.8h, v6.8h, v4.8h
        add             v18.4h, v0.4h, v2.4h
        add             v0.8h, v0.8h, v7.8h
        add             v1.8h, v1.8h, v7.8h
        add             v2.8h, v2.8h, v7.8h
        add             v3.8h, v3.8h, v7.8h
        add             v18.4h, v18.4h, v6.4h
        urshr           v0.8h, v0.8h, #2
        urshr           v1.8h, v1.8h, #2
        urshr           v2.8h, v2.8h, #2
        urshr           v3.8h, v3.8h, #2
        urshr           v18.4h, v18.4h, #2
        ins             v0.h[0], v18.h[0]

        stp             q0, q1, [x0]
        add             x5, x0, x3
        mov             w6, #15
1:
        stp             q4, q4, [x5]
        add             x5, x5, x3
        subs            w6, w6, #1
        b.ne            1b

        add             x5, x0, x3
        add             x6, x0, x3, lsl #1
        add             x7, x6, x3
        add             x8, x0, x3, lsl #2
        st1             {v2.h}[1], [x5]
        st1             {v2.h}[2], [x6]
        st1             {v2.h}[3], [x7]
        st1             {v2.h}[4], [x8]
        add             x5, x8, x3
        add             x6, x8, x3, lsl #1
        add             x7, x6, x3
        add             x9, x8, x3, lsl #2
        st1             {v2.h}[5], [x5]
        st1             {v2.h}[6], [x6]
        st1             {v2.h}[7], [x7]
        st1             {v3.h}[0], [x9]
        add             x5, x9, x3
        add             x6, x9, x3, lsl #1
        add             x7, x6, x3
        add             x8, x9, x3, lsl #2
        st1             {v3.h}[1], [x5]
        st1             {v3.h}[2], [x6]
        st1             {v3.h}[3], [x7]
        st1             {v3.h}[4], [x8]
        add             x5, x8, x3
        add             x6, x8, x3, lsl #1
        add             x7, x6, x3
        st1             {v3.h}[5], [x5]
        st1             {v3.h}[6], [x6]
        st1             {v3.h}[7], [x7]
        ret

2:
        add             x5, x0, x3
        lsl             x6, x3, #1
        mov             w7, #8
3:
        stp             q4, q4, [x0]
        stp             q4, q4, [x5]
        add             x0, x0, x6
        add             x5, x5, x6
        subs            w7, w7, #1
        b.ne            3b
        ret
endfunc

function ff_hevc_pred_dc_32x32_10_neon, export=1
        lsl             x3, x3, #1
        ldp             q0, q1, [x1]
        ldp             q2, q3, [x1, #32]
        ldp             q4, q5, [x2]
        ldp             q6, q7, [x2, #32]
        add             v0.8h, v0.8h, v1.8h
        add             v2.8h, v2.8h, v3.8h
        add             v4.8h, v4.8h, v5.8h
        add             v6.8h, v6.8h, v7.8h
        add             v0.8h, v0.8h, v2.8h
        add             v4.8h, v4.8h, v6.8h
        add             v0.8h, v0.8h, v4.8h
        uaddlv          s0, v0.8h
        urshr           v0.2s, v0.2s, #6
        dup             v0.8h, v0.h[0]

        add             x5, x0, x3
        lsl             x7, x3, #1
        mov             w6, #16
1:
        stp             q0, q0, [x0]
        stp             q0, q0, [x0, #32]
        stp             q0, q0, [x5]
        stp             q0, q0, [x5, #32]
        add             x0, x0, x7
        add             x5, x5, x7
        subs            w6, w6, #1
        b.ne            1b
        ret
endfunc

// -----------------------------------------------------------------------------
// Planar Prediction (9/10-bit)
// -----------------------------------------------------------------------------
function ff_hevc_pred_planar_4x4_10_neon, export=1
        lsl             x3, x3, #1
        ldr             d0, [x1]
        ldr             d1, [x2]
        ldrh            w4, [x1, #8]
        ldrh            w5, [x2, #8]

        movrel          x6, planar_weights16_dec
        ldr             d4, [x6, #56]
        movrel          x7, planar_weights16_inc
        ldr             d5, [x7]

        dup             v6.4h, w4
        dup             v7.4h, w5
        mul             v2.4h, v5.4h, v6.4h
        shl             v3.4h, v0.4h, #2
        sub             v3.4h, v3.4h, v0.4h
        add             v2.4h, v2.4h, v3.4h
        add             v2.4h, v2.4h, v7.4h
        sub             v5.4h, v0.4h, v7.4h

        sub             v16.4h, v2.4h, v5.4h
        sub             v17.4h, v16.4h, v5.4h
        sub             v18.4h, v17.4h, v5.4h

        mla             v2.4h,  v4.4h, v1.h[0]
        mla             v16.4h, v4.4h, v1.h[1]
        mla             v17.4h, v4.4h, v1.h[2]
        mla             v18.4h, v4.4h, v1.h[3]
        urshr           v2.4h,  v2.4h,  #3
        urshr           v16.4h, v16.4h, #3
        urshr           v17.4h, v17.4h, #3
        urshr           v18.4h, v18.4h, #3

        add             x8, x0, x3, lsl #1
        str             d2,  [x0]
        str             d16, [x0, x3]
        str             d17, [x8]
        str             d18, [x8, x3]
        ret
endfunc

function ff_hevc_pred_planar_8x8_10_neon, export=1
        lsl             x3, x3, #1
        ldr             q0, [x1]
        ldr             q1, [x2]
        ldrh            w4, [x1, #16]
        ldrh            w5, [x2, #16]

        movrel          x6, planar_weights16_dec
        ldr             q4, [x6, #48]
        movrel          x7, planar_weights16_inc
        ldr             q5, [x7]

        dup             v6.8h, w4
        dup             v7.8h, w5
        mul             v16.8h, v5.8h, v6.8h
        shl             v3.8h, v0.8h, #3
        sub             v3.8h, v3.8h, v0.8h
        add             v16.8h, v16.8h, v3.8h
        add             v16.8h, v16.8h, v7.8h
        sub             v5.8h, v0.8h, v7.8h

        sub             v17.8h, v16.8h, v5.8h
        sub             v18.8h, v17.8h, v5.8h
        sub             v19.8h, v18.8h, v5.8h
        sub             v20.8h, v19.8h, v5.8h
        sub             v21.8h, v20.8h, v5.8h
        sub             v22.8h, v21.8h, v5.8h
        sub             v23.8h, v22.8h, v5.8h

        mla             v16.8h, v4.8h, v1.h[0]
        mla             v17.8h, v4.8h, v1.h[1]
        mla             v18.8h, v4.8h, v1.h[2]
        mla             v19.8h, v4.8h, v1.h[3]
        urshr           v16.8h, v16.8h, #4
        urshr           v17.8h, v17.8h, #4
        urshr           v18.8h, v18.8h, #4
        urshr           v19.8h, v19.8h, #4
        add             x8, x0, x3, lsl #1
        add             x9, x0, x3, lsl #2
        str             q16, [x0]
        str             q17, [x0, x3]
        str             q18, [x8]
        str             q19, [x8, x3]

        mla             v20.8h, v4.8h, v1.h[4]
        mla             v21.8h, v4.8h, v1.h[5]
        mla             v22.8h, v4.8h, v1.h[6]
        mla             v23.8h, v4.8h, v1.h[7]
        urshr           v20.8h, v20.8h, #4
        urshr           v21.8h, v21.8h, #4
        urshr           v22.8h, v22.8h, #4
        urshr           v23.8h, v23.8h, #4
        add             x10, x9, x3, lsl #1
        str             q20, [x9]
        str             q21, [x9, x3]
        str             q22, [x10]
        str             q23, [x10, x3]
        ret
endfunc

function ff_hevc_pred_planar_16x16_10_neon, export=1
        lsl             x3, x3, #1
        ldp             q0, q1, [x1]
        ldp             q2, q3, [x2]
        ldrh            w4, [x1, #32]
        ldrh            w5, [x2, #32]

        movrel          x6, planar_weights16_dec
        ldp             q4, q5, [x6, #32]
        movrel          x7, planar_weights16_inc
        ldp             q6, q7, [x7]

        dup             v16.8h, w4
        dup             v17.8h, w5
        mul             v18.8h, v6.8h, v16.8h
        mul             v19.8h, v7.8h, v16.8h
        shl             v20.8h, v0.8h, #4
        shl             v21.8h, v1.8h, #4
        sub             v20.8h, v20.8h, v0.8h
        sub             v21.8h, v21.8h, v1.8h
        add             v18.8h, v18.8h, v20.8h
        add             v19.8h, v19.8h, v21.8h
        add             v18.8h, v18.8h, v17.8h
        add             v19.8h, v19.8h, v17.8h

        sub             v20.8h, v0.8h, v17.8h
        sub             v21.8h, v1.8h, v17.8h

.macro planar16_10_row lreg, lane, last=0
        mov             v22.16b, v18.16b
        mov             v23.16b, v19.16b
        mla             v22.8h, v4.8h, \lreg\().h[\lane]
        mla             v23.8h, v5.8h, \lreg\().h[\lane]
        urshr           v22.8h, v22.8h, #5
        urshr           v23.8h, v23.8h, #5
        stp             q22, q23, [x0]
  .if \last == 0
        add             x0, x0, x3
        sub             v18.8h, v18.8h, v20.8h
        sub             v19.8h, v19.8h, v21.8h
  .endif
.endm
        planar16_10_row v2, 0
        planar16_10_row v2, 1
        planar16_10_row v2, 2
        planar16_10_row v2, 3
        planar16_10_row v2, 4
        planar16_10_row v2, 5
        planar16_10_row v2, 6
        planar16_10_row v2, 7
        planar16_10_row v3, 0
        planar16_10_row v3, 1
        planar16_10_row v3, 2
        planar16_10_row v3, 3
        planar16_10_row v3, 4
        planar16_10_row v3, 5
        planar16_10_row v3, 6
        planar16_10_row v3, 7, last=1
.purgem planar16_10_row
        ret
endfunc

function ff_hevc_pred_planar_32x32_10_neon, export=1
        lsl             x3, x3, #1
        ldp             q0, q1, [x1]
        ldp             q2, q3, [x1, #32]
        ldrh            w4, [x1, #64]
        ldrh            w5, [x2, #64]

        movrel          x6, planar_weights16_inc
        ldp             q16, q17, [x6]
        ldp             q18, q19, [x6, #32]

        dup             v6.8h, w4
        dup             v7.8h, w5
        mul             v20.8h, v16.8h, v6.8h
        mul             v21.8h, v17.8h, v6.8h
        mul             v22.8h, v18.8h, v6.8h
        mul             v23.8h, v19.8h, v6.8h

        shl             v16.8h, v0.8h, #5
        shl             v17.8h, v1.8h, #5
        shl             v18.8h, v2.8h, #5
        shl             v19.8h, v3.8h, #5
        sub             v16.8h, v16.8h, v0.8h
        sub             v17.8h, v17.8h, v1.8h
        sub             v18.8h, v18.8h, v2.8h
        sub             v19.8h, v19.8h, v3.8h
        add             v20.8h, v20.8h, v16.8h
        add             v21.8h, v21.8h, v17.8h
        add             v22.8h, v22.8h, v18.8h
        add             v23.8h, v23.8h, v19.8h
        add             v20.8h, v20.8h, v7.8h
        add             v21.8h, v21.8h, v7.8h
        add             v22.8h, v22.8h, v7.8h
        add             v23.8h, v23.8h, v7.8h

        sub             v24.8h, v0.8h, v7.8h
        sub             v25.8h, v1.8h, v7.8h
        sub             v26.8h, v2.8h, v7.8h
        sub             v27.8h, v3.8h, v7.8h

        movrel          x6, planar_weights16_dec
        ldp             q4, q5, [x6]
        ldp             q6, q7, [x6, #32]

.macro planar32_10_row lane
        mov             v28.16b, v20.16b
        mov             v29.16b, v21.16b
        mov             v30.16b, v22.16b
        mov             v31.16b, v23.16b
        mla             v28.8h, v4.8h, v0.h[\lane]
        mla             v29.8h, v5.8h, v0.h[\lane]
        mla             v30.8h, v6.8h, v0.h[\lane]
        mla             v31.8h, v7.8h, v0.h[\lane]
        urshr           v28.8h, v28.8h, #6
        urshr           v29.8h, v29.8h, #6
        urshr           v30.8h, v30.8h, #6
        urshr           v31.8h, v31.8h, #6
        stp             q28, q29, [x0]
        stp             q30, q31, [x0, #32]
        add             x0, x0, x3
        sub             v20.8h, v20.8h, v24.8h
        sub             v21.8h, v21.8h, v25.8h
        sub             v22.8h, v22.8h, v26.8h
        sub             v23.8h, v23.8h, v27.8h
.endm

        mov             w8, #4
.Lplanar32_10_loop:
        ldr             q0, [x2], #16
        planar32_10_row 0
        planar32_10_row 1
        planar32_10_row 2
        planar32_10_row 3
        planar32_10_row 4
        planar32_10_row 5
        planar32_10_row 6
        planar32_10_row 7
        subs            w8, w8, #1
        b.ne            .Lplanar32_10_loop
.purgem planar32_10_row
        ret
endfunc

// -----------------------------------------------------------------------------
// Reference Sample Filtering — 3-tap [1,2,1]>>2 (9/10/12-bit, zero overread!)
// -----------------------------------------------------------------------------
.macro filter_3tap_10_vec dst, prev, next
        ext             v24.16b, \prev\().16b, \next\().16b, #2
        ext             v25.16b, \prev\().16b, \next\().16b, #4
        uhadd           \dst\().8h, \prev\().8h, v25.8h
        urhadd          \dst\().8h, \dst\().8h, v24.8h
.endm

.macro filter_3tap_corner_10
        ldrh            w10, [x2]
        ldrh            w11, [x2, #-2]
        ldrh            w12, [x3]
        add             w10, w10, w12
        add             w10, w10, w11, lsl #1
        add             w10, w10, #2
        lsr             w10, w10, #2
        strh            w10, [x0, #-2]
        strh            w10, [x1, #-2]
.endm

function ff_hevc_ref_filter_3tap_8x8_10_neon, export=1
        sub             x9, x2, #2
        ldp             q0, q1, [x9]
        ldr             h2, [x2, #30]
        filter_3tap_10_vec v4, v0, v1
        filter_3tap_10_vec v5, v1, v2
        ins             v5.h[7], v2.h[0]
        stp             q4, q5, [x0]

        filter_3tap_corner_10

        sub             x9, x3, #2
        ldp             q0, q1, [x9]
        ldr             h2, [x3, #30]
        filter_3tap_10_vec v4, v0, v1
        filter_3tap_10_vec v5, v1, v2
        ins             v5.h[7], v2.h[0]
        stp             q4, q5, [x1]
        ret
endfunc

function ff_hevc_ref_filter_3tap_16x16_10_neon, export=1
        sub             x9, x2, #2
        ldp             q0, q1, [x9]
        ldp             q2, q3, [x9, #32]
        ldr             h4, [x2, #62]
        filter_3tap_10_vec v16, v0, v1
        filter_3tap_10_vec v17, v1, v2
        filter_3tap_10_vec v18, v2, v3
        filter_3tap_10_vec v19, v3, v4
        ins             v19.h[7], v4.h[0]
        stp             q16, q17, [x0]
        stp             q18, q19, [x0, #32]

        filter_3tap_corner_10

        sub             x9, x3, #2
        ldp             q0, q1, [x9]
        ldp             q2, q3, [x9, #32]
        ldr             h4, [x3, #62]
        filter_3tap_10_vec v16, v0, v1
        filter_3tap_10_vec v17, v1, v2
        filter_3tap_10_vec v18, v2, v3
        filter_3tap_10_vec v19, v3, v4
        ins             v19.h[7], v4.h[0]
        stp             q16, q17, [x1]
        stp             q18, q19, [x1, #32]
        ret
endfunc

.macro filter_3tap_32_10_arr dst_p, src_p
        sub             x9, \src_p, #2
        ldp             q0, q1, [x9]
        ldp             q2, q3, [x9, #32]
        ldp             q4, q5, [x9, #64]
        ldp             q6, q7, [x9, #96]
        ldr             h26, [\src_p, #126]
        filter_3tap_10_vec v16, v0, v1
        filter_3tap_10_vec v17, v1, v2
        filter_3tap_10_vec v18, v2, v3
        filter_3tap_10_vec v19, v3, v4
        filter_3tap_10_vec v20, v4, v5
        filter_3tap_10_vec v21, v5, v6
        filter_3tap_10_vec v22, v6, v7
        filter_3tap_10_vec v23, v7, v26
        ins             v23.h[7], v26.h[0]
        stp             q16, q17, [\dst_p]
        stp             q18, q19, [\dst_p, #32]
        stp             q20, q21, [\dst_p, #64]
        stp             q22, q23, [\dst_p, #96]
.endm

function ff_hevc_ref_filter_3tap_32x32_10_neon, export=1
        filter_3tap_32_10_arr x0, x2
        filter_3tap_corner_10
        filter_3tap_32_10_arr x1, x3
        ret
endfunc

.purgem filter_3tap_10_vec
.purgem filter_3tap_corner_10
.purgem filter_3tap_32_10_arr

// -----------------------------------------------------------------------------
// Reference Sample Filtering — Strong Intra Smoothing (9/10-bit)
// -----------------------------------------------------------------------------
function ff_hevc_ref_filter_strong_10_neon, export=1
        ldrh            w10, [x2, #-2]
        strh            w10, [x0, #-2]
        ldrh            w11, [x2, #126]
        ldrh            w12, [x1, #-2]
        ldrh            w13, [x1, #126]

        dup             v0.8h, w10
        dup             v1.8h, w11
        dup             v2.8h, w12
        dup             v3.8h, w13

        movrel          x8, planar_weights16_inc
        ldp             q4, q20, [x8]           // inc0={1..8}, inc1={9..16}
        movi            v6.8h, #64
        movi            v7.8h, #16
        sub             v5.8h, v6.8h, v4.8h     // dec0={63..56}
        sub             v21.8h, v6.8h, v20.8h   // dec1={55..48}

        mov             w9, #4
1:
        mul             v16.8h, v5.8h,  v0.8h
        mul             v17.8h, v5.8h,  v2.8h
        mul             v18.8h, v21.8h, v0.8h
        mul             v19.8h, v21.8h, v2.8h
        mla             v16.8h, v4.8h,  v1.8h
        mla             v17.8h, v4.8h,  v3.8h
        mla             v18.8h, v20.8h, v1.8h
        mla             v19.8h, v20.8h, v3.8h
        add             v4.8h,  v4.8h,  v7.8h
        sub             v5.8h,  v5.8h,  v7.8h
        add             v20.8h, v20.8h, v7.8h
        sub             v21.8h, v21.8h, v7.8h
        urshr           v16.8h, v16.8h, #6
        urshr           v17.8h, v17.8h, #6
        urshr           v18.8h, v18.8h, #6
        urshr           v19.8h, v19.8h, #6

        stp             q16, q18, [x0], #32
        stp             q17, q19, [x1], #32
        subs            w9, w9, #1
        b.ne            1b
        ret
endfunc

// =============================================================================
// 10-bit Angular Prediction — All 33 Modes (2..34) x 4 Sizes (4x4..32x32)
// =============================================================================

.macro ang_ref_setup_10 size, shift
        mov             x14, sp
        tbz             w7, #31, 2f
  .if \shift > 0
        asr             w8, w7, #\shift
  .else
        mov             w8, w7
  .endif
        cmn             w8, #1
        b.ge            2f
        sub             sp, sp, #160
        mov             x9, x6
        add             x6, sp, #64
  .if \size == 4
        ldr             q0, [x9]
        str             q0, [x6]
  .elseif \size == 8
        ldp             q0, q1, [x9]
        stp             q0, q1, [x6]
  .elseif \size == 16
        ldp             q0, q1, [x9]
        ldr             q2, [x9, #32]
        stp             q0, q1, [x6]
        str             q2, [x6, #32]
  .else
        ldp             q0, q1, [x9]
        ldp             q2, q3, [x9, #32]
        ldrh            w10, [x9, #64]
        stp             q0, q1, [x6]
        stp             q2, q3, [x6, #32]
        strh            w10, [x6, #64]
  .endif
        sub             w10, w5, #11
        movrel          x9, hevc_pos_inv_angle
        ldrh            w10, [x9, x10, lsl #1]
        add             w11, w10, #128
        mov             x13, x6
        neg             w8, w8
1:
        lsr             w15, w11, #8
        ldrh            w15, [x12, x15, lsl #1]
        strh            w15, [x13, #-2]!
        add             w11, w11, w10
        subs            w8, w8, #1
        b.ne            1b
2:
        add             x6, x6, #2
.endm

.macro ang10_col8 dst_v
        asr             w10, w9, #5
        and             w11, w9, #31
        sub             w12, w15, w11
        add             w9, w9, w7
        add             x13, x6, w10, sxtw #1
        ldr             q24, [x13]
        ldr             q25, [x13, #2]
        dup             v26.8h, w12
        dup             v27.8h, w11
        mul             \dst_v\().8h, v24.8h, v26.8h
        mla             \dst_v\().8h, v25.8h, v27.8h
        urshr           \dst_v\().8h, \dst_v\().8h, #5
.endm

// -----------------------------------------------------------------------------
// pred_angular_4x4_10_neon
// -----------------------------------------------------------------------------
function ff_hevc_pred_angular_4x4_10_neon, export=1
        lsl             x3, x3, #1
        cmp             w5, #18
        b.lt            .Lang4_10_h

        cmp             w5, #26
        b.eq            .Lang4_10_m26
        cmp             w5, #34
        b.eq            .Lang4_10_m34
        cmp             w5, #18
        b.eq            .Lang4_10_m18

        movrel          x8, hevc_intra_pred_angle
        sub             w9, w5, #2
        ldrsb           w7, [x8, x9]
        sub             x6, x1, #2
        sub             x12, x2, #2
        ang_ref_setup_10 4, 3

        mov             w9, w7
        mov             w15, #32
        mov             w16, #4
.Lang4_10_vloop:
        asr             w10, w9, #5
        and             w11, w9, #31
        sub             w12, w15, w11
        add             w9, w9, w7
        add             x13, x6, w10, sxtw #1
        ldr             d0, [x13]
        ldr             d1, [x13, #2]
        dup             v2.4h, w12
        dup             v3.4h, w11
        mul             v0.4h, v0.4h, v2.4h
        mla             v0.4h, v1.4h, v3.4h
        urshr           v0.4h, v0.4h, #5
        str             d0, [x0]
        add             x0, x0, x3
        subs            w16, w16, #1
        b.ne            .Lang4_10_vloop
        mov             sp, x14
        ret

.Lang4_10_m26:
        ldr             d0, [x1]
        add             x10, x0, x3, lsl #1
        str             d0, [x0]
        str             d0, [x0, x3]
        str             d0, [x10]
        str             d0, [x10, x3]
        cbnz            w4, 9f
        ld1r            {v5.4h}, [x1]
        sub             x8, x2, #2
        ld1r            {v1.4h}, [x8]
        ldr             d2, [x2]
        mov             w8, #1023
        movi            v6.4h, #0
        dup             v7.4h, w8
        shsub           v2.4h, v2.4h, v1.4h
        add             v5.4h, v5.4h, v2.4h
        smax            v5.4h, v5.4h, v6.4h
        smin            v5.4h, v5.4h, v7.4h
        add             x9, x0, x3
        add             x11, x10, x3
        st1             {v5.h}[0], [x0]
        st1             {v5.h}[1], [x9]
        st1             {v5.h}[2], [x10]
        st1             {v5.h}[3], [x11]
9:      ret

.Lang4_10_m34:
        ldr             d0, [x1, #2]
        ldr             d1, [x1, #4]
        ldr             d2, [x1, #6]
        ldr             d3, [x1, #8]
        add             x10, x0, x3, lsl #1
        str             d0, [x0]
        str             d1, [x0, x3]
        str             d2, [x10]
        str             d3, [x10, x3]
        ret

.Lang4_10_m18:
        ldr             d0, [x2]
        rev64           v0.4h, v0.4h
        ldr             d1, [x1, #-2]
        ext             v2.8b, v0.8b, v1.8b, #6
        ext             v3.8b, v0.8b, v1.8b, #4
        ext             v4.8b, v0.8b, v1.8b, #2
        add             x10, x0, x3, lsl #1
        str             d1, [x0]
        str             d2, [x0, x3]
        str             d3, [x10]
        str             d4, [x10, x3]
        ret

.Lang4_10_h:
        cmp             w5, #10
        b.eq            .Lang4_10_m10
        cmp             w5, #2
        b.eq            .Lang4_10_m2

        movrel          x8, hevc_intra_pred_angle
        sub             w9, w5, #2
        ldrsb           w7, [x8, x9]
        sub             x6, x2, #2
        sub             x12, x1, #2
        ang_ref_setup_10 4, 3

        mov             w9, w7
        mov             w15, #32
.macro ang4_10_col dst_v
        asr             w10, w9, #5
        and             w11, w9, #31
        sub             w12, w15, w11
        add             w9, w9, w7
        add             x13, x6, w10, sxtw #1
        ldr             d24, [x13]
        ldr             d25, [x13, #2]
        dup             v26.4h, w12
        dup             v27.4h, w11
        mul             \dst_v\().4h, v24.4h, v26.4h
        mla             \dst_v\().4h, v25.4h, v27.4h
        urshr           \dst_v\().4h, \dst_v\().4h, #5
.endm
        ang4_10_col     v0
        ang4_10_col     v1
        ang4_10_col     v2
        ang4_10_col     v3
.purgem ang4_10_col

        trn1            v4.4h, v0.4h, v1.4h
        trn2            v5.4h, v0.4h, v1.4h
        trn1            v6.4h, v2.4h, v3.4h
        trn2            v7.4h, v2.4h, v3.4h
        trn1            v0.2s, v4.2s, v6.2s
        trn2            v2.2s, v4.2s, v6.2s
        trn1            v1.2s, v5.2s, v7.2s
        trn2            v3.2s, v5.2s, v7.2s

        add             x10, x0, x3, lsl #1
        str             d0, [x0]
        str             d1, [x0, x3]
        str             d2, [x10]
        str             d3, [x10, x3]
        mov             sp, x14
        ret

.Lang4_10_m10:
        ld4r            {v0.4h, v1.4h, v2.4h, v3.4h}, [x2]
        add             x10, x0, x3, lsl #1
        str             d0, [x0]
        str             d1, [x0, x3]
        str             d2, [x10]
        str             d3, [x10, x3]
        cbnz            w4, 9f
        sub             x7, x1, #2
        ld1r            {v5.4h}, [x2]
        ld1r            {v1.4h}, [x7]
        ldr             d2, [x1]
        mov             w8, #1023
        movi            v6.4h, #0
        dup             v7.4h, w8
        shsub           v2.4h, v2.4h, v1.4h
        add             v5.4h, v5.4h, v2.4h
        smax            v5.4h, v5.4h, v6.4h
        smin            v5.4h, v5.4h, v7.4h
        str             d5, [x0]
9:      ret

.Lang4_10_m2:
        ldr             d0, [x2, #2]
        ldr             d1, [x2, #4]
        ldr             d2, [x2, #6]
        ldr             d3, [x2, #8]
        add             x10, x0, x3, lsl #1
        str             d0, [x0]
        str             d1, [x0, x3]
        str             d2, [x10]
        str             d3, [x10, x3]
        ret
endfunc

// -----------------------------------------------------------------------------
// pred_angular_8x8_10_neon
// -----------------------------------------------------------------------------
function ff_hevc_pred_angular_8x8_10_neon, export=1
        lsl             x3, x3, #1
        cmp             w5, #18
        b.lt            .Lang8_10_h

        cmp             w5, #26
        b.eq            .Lang8_10_m26
        cmp             w5, #34
        b.eq            .Lang8_10_m34
        cmp             w5, #18
        b.eq            .Lang8_10_m18

        movrel          x8, hevc_intra_pred_angle
        sub             w9, w5, #2
        ldrsb           w7, [x8, x9]
        sub             x6, x1, #2
        sub             x12, x2, #2
        ang_ref_setup_10 8, 2

        mov             w9, w7
        mov             w15, #32
        mov             w16, #8
.Lang8_10_vloop:
        asr             w10, w9, #5
        and             w11, w9, #31
        sub             w12, w15, w11
        add             w9, w9, w7
        add             x13, x6, w10, sxtw #1
        ldr             q0, [x13]
        ldr             q1, [x13, #2]
        dup             v2.8h, w12
        dup             v3.8h, w11
        mul             v0.8h, v0.8h, v2.8h
        mla             v0.8h, v1.8h, v3.8h
        urshr           v0.8h, v0.8h, #5
        str             q0, [x0]
        add             x0, x0, x3
        subs            w16, w16, #1
        b.ne            .Lang8_10_vloop
        mov             sp, x14
        ret

.Lang8_10_m26:
        ldr             q0, [x1]
        add             x10, x0, x3, lsl #1
        add             x11, x0, x3, lsl #2
        str             q0, [x0]
        str             q0, [x0, x3]
        str             q0, [x10]
        str             q0, [x10, x3]
        add             x12, x11, x3, lsl #1
        str             q0, [x11]
        str             q0, [x11, x3]
        str             q0, [x12]
        str             q0, [x12, x3]
        cbnz            w4, 9f
        ld1r            {v5.8h}, [x1]
        sub             x8, x2, #2
        ld1r            {v1.8h}, [x8]
        ldr             q2, [x2]
        mov             w8, #1023
        movi            v6.8h, #0
        dup             v7.8h, w8
        shsub           v2.8h, v2.8h, v1.8h
        add             v5.8h, v5.8h, v2.8h
        smax            v5.8h, v5.8h, v6.8h
        smin            v5.8h, v5.8h, v7.8h
        add             x9, x0, x3
        add             x13, x10, x3
        st1             {v5.h}[0], [x0]
        st1             {v5.h}[1], [x9]
        st1             {v5.h}[2], [x10]
        st1             {v5.h}[3], [x13]
        add             x9, x11, x3
        add             x13, x12, x3
        st1             {v5.h}[4], [x11]
        st1             {v5.h}[5], [x9]
        st1             {v5.h}[6], [x12]
        st1             {v5.h}[7], [x13]
9:      ret

.Lang8_10_m34:
        ldr             q0, [x1, #2]
        ldr             q1, [x1, #4]
        ldr             q2, [x1, #6]
        ldr             q3, [x1, #8]
        ldr             q4, [x1, #10]
        ldr             q5, [x1, #12]
        ldr             q6, [x1, #14]
        ldr             q7, [x1, #16]
        add             x10, x0, x3, lsl #1
        add             x11, x0, x3, lsl #2
        str             q0, [x0]
        str             q1, [x0, x3]
        str             q2, [x10]
        str             q3, [x10, x3]
        add             x12, x11, x3, lsl #1
        str             q4, [x11]
        str             q5, [x11, x3]
        str             q6, [x12]
        str             q7, [x12, x3]
        ret

.Lang8_10_m18:
        ldr             q0, [x2]
        rev64           v0.8h, v0.8h
        ext             v0.16b, v0.16b, v0.16b, #8
        ldr             q1, [x1, #-2]
        ext             v2.16b, v0.16b, v1.16b, #14
        ext             v3.16b, v0.16b, v1.16b, #12
        ext             v4.16b, v0.16b, v1.16b, #10
        ext             v5.16b, v0.16b, v1.16b, #8
        ext             v6.16b, v0.16b, v1.16b, #6
        ext             v7.16b, v0.16b, v1.16b, #4
        ext             v16.16b, v0.16b, v1.16b, #2
        add             x10, x0, x3, lsl #1
        add             x11, x0, x3, lsl #2
        str             q1, [x0]
        str             q2, [x0, x3]
        str             q3, [x10]
        str             q4, [x10, x3]
        add             x12, x11, x3, lsl #1
        str             q5, [x11]
        str             q6, [x11, x3]
        str             q7, [x12]
        str             q16, [x12, x3]
        ret

.Lang8_10_h:
        cmp             w5, #10
        b.eq            .Lang8_10_m10
        cmp             w5, #2
        b.eq            .Lang8_10_m2

        movrel          x8, hevc_intra_pred_angle
        sub             w9, w5, #2
        ldrsb           w7, [x8, x9]
        sub             x6, x2, #2
        sub             x12, x1, #2
        ang_ref_setup_10 8, 2

        mov             w9, w7
        mov             w15, #32
        ang10_col8      v0
        ang10_col8      v1
        ang10_col8      v2
        ang10_col8      v3
        ang10_col8      v4
        ang10_col8      v5
        ang10_col8      v6
        ang10_col8      v7

        transpose_8x8_16b

        add             x10, x0, x3, lsl #1
        add             x11, x0, x3, lsl #2
        str             q16, [x0]
        str             q17, [x0, x3]
        str             q18, [x10]
        str             q19, [x10, x3]
        add             x12, x11, x3, lsl #1
        str             q20, [x11]
        str             q21, [x11, x3]
        str             q22, [x12]
        str             q23, [x12, x3]
        mov             sp, x14
        ret

.Lang8_10_m10:
        add             x8, x0, x3
        lsl             x9, x3, #1
        mov             x6, x0
        mov             x7, x2
        ld4r            {v0.8h, v1.8h, v2.8h, v3.8h}, [x2], #8
        st1             {v0.8h}, [x0], x9
        st1             {v1.8h}, [x8], x9
        ld4r            {v4.8h, v5.8h, v6.8h, v7.8h}, [x2]
        st1             {v2.8h}, [x0], x9
        st1             {v3.8h}, [x8], x9
        st1             {v4.8h}, [x0], x9
        st1             {v5.8h}, [x8], x9
        st1             {v6.8h}, [x0]
        st1             {v7.8h}, [x8]
        cbnz            w4, 9f
        sub             x10, x1, #2
        ld1r            {v5.8h}, [x7]
        ld1r            {v1.8h}, [x10]
        ldr             q2, [x1]
        mov             w8, #1023
        movi            v6.8h, #0
        dup             v7.8h, w8
        shsub           v2.8h, v2.8h, v1.8h
        add             v5.8h, v5.8h, v2.8h
        smax            v5.8h, v5.8h, v6.8h
        smin            v5.8h, v5.8h, v7.8h
        str             q5, [x6]
9:      ret

.Lang8_10_m2:
        ldr             q0, [x2, #2]
        ldr             q1, [x2, #4]
        ldr             q2, [x2, #6]
        ldr             q3, [x2, #8]
        ldr             q4, [x2, #10]
        ldr             q5, [x2, #12]
        ldr             q6, [x2, #14]
        ldr             q7, [x2, #16]
        add             x10, x0, x3, lsl #1
        add             x11, x0, x3, lsl #2
        str             q0, [x0]
        str             q1, [x0, x3]
        str             q2, [x10]
        str             q3, [x10, x3]
        add             x12, x11, x3, lsl #1
        str             q4, [x11]
        str             q5, [x11, x3]
        str             q6, [x12]
        str             q7, [x12, x3]
        ret
endfunc

// -----------------------------------------------------------------------------
// pred_angular_16x16_10_neon
// -----------------------------------------------------------------------------
function ff_hevc_pred_angular_16x16_10_neon, export=1
        lsl             x3, x3, #1
        cmp             w5, #18
        b.lt            .Lang16_10_h

        cmp             w5, #26
        b.eq            .Lang16_10_m26
        cmp             w5, #34
        b.eq            .Lang16_10_m34
        cmp             w5, #18
        b.eq            .Lang16_10_m18

        movrel          x8, hevc_intra_pred_angle
        sub             w9, w5, #2
        ldrsb           w7, [x8, x9]
        sub             x6, x1, #2
        sub             x12, x2, #2
        ang_ref_setup_10 16, 1

        mov             w9, w7
        mov             w15, #32
        mov             w16, #16
.Lang16_10_vloop:
        asr             w10, w9, #5
        and             w11, w9, #31
        sub             w12, w15, w11
        add             w9, w9, w7
        add             x13, x6, w10, sxtw #1
        ldp             q0, q1, [x13]
        add             x17, x13, #2
        ldp             q2, q3, [x17]
        dup             v4.8h, w12
        dup             v5.8h, w11
        mul             v0.8h, v0.8h, v4.8h
        mul             v1.8h, v1.8h, v4.8h
        mla             v0.8h, v2.8h, v5.8h
        mla             v1.8h, v3.8h, v5.8h
        urshr           v0.8h, v0.8h, #5
        urshr           v1.8h, v1.8h, #5
        stp             q0, q1, [x0]
        add             x0, x0, x3
        subs            w16, w16, #1
        b.ne            .Lang16_10_vloop
        mov             sp, x14
        ret

.Lang16_10_m26:
        ldp             q0, q1, [x1]
        mov             x7, x0
        add             x8, x0, x3
        lsl             x9, x3, #1
        mov             w10, #8
1:
        stp             q0, q1, [x7]
        stp             q0, q1, [x8]
        add             x7, x7, x9
        add             x8, x8, x9
        subs            w10, w10, #1
        b.ne            1b
        cbnz            w4, 9f
        ld1r            {v5.8h}, [x1]
        sub             x8, x2, #2
        ld1r            {v1.8h}, [x8]
        ldp             q2, q3, [x2]
        mov             w8, #1023
        movi            v6.8h, #0
        dup             v7.8h, w8
        shsub           v2.8h, v2.8h, v1.8h
        shsub           v3.8h, v3.8h, v1.8h
        add             v2.8h, v2.8h, v5.8h
        add             v3.8h, v3.8h, v5.8h
        smax            v2.8h, v2.8h, v6.8h
        smax            v3.8h, v3.8h, v6.8h
        smin            v2.8h, v2.8h, v7.8h
        smin            v3.8h, v3.8h, v7.8h
        add             x10, x0, x3, lsl #1
        add             x9, x0, x3
        add             x11, x10, x3
        st1             {v2.h}[0], [x0]
        add             x0, x10, x3, lsl #1
        st1             {v2.h}[1], [x9]
        st1             {v2.h}[2], [x10]
        st1             {v2.h}[3], [x11]
        add             x10, x0, x3, lsl #1
        add             x9, x0, x3
        add             x11, x10, x3
        st1             {v2.h}[4], [x0]
        add             x0, x10, x3, lsl #1
        st1             {v2.h}[5], [x9]
        st1             {v2.h}[6], [x10]
        st1             {v2.h}[7], [x11]
        add             x10, x0, x3, lsl #1
        add             x9, x0, x3
        add             x11, x10, x3
        st1             {v3.h}[0], [x0]
        add             x0, x10, x3, lsl #1
        st1             {v3.h}[1], [x9]
        st1             {v3.h}[2], [x10]
        st1             {v3.h}[3], [x11]
        add             x10, x0, x3, lsl #1
        add             x9, x0, x3
        add             x11, x10, x3
        st1             {v3.h}[4], [x0]
        st1             {v3.h}[5], [x9]
        st1             {v3.h}[6], [x10]
        st1             {v3.h}[7], [x11]
9:      ret

.Lang16_10_m34:
        add             x6, x1, #2
        add             x7, x1, #4
        add             x8, x0, x3
        lsl             x10, x3, #1
        mov             w9, #8
1:
        ldp             q0, q1, [x6]
        ldp             q2, q3, [x7]
        add             x6, x6, #4
        add             x7, x7, #4
        stp             q0, q1, [x0]
        stp             q2, q3, [x8]
        add             x0, x0, x10
        add             x8, x8, x10
        subs            w9, w9, #1
        b.ne            1b
        ret

.Lang16_10_m18:
        sub             sp, sp, #64
        ldp             q0, q1, [x2]
        rev64           v0.8h, v0.8h
        rev64           v1.8h, v1.8h
        ext             v0.16b, v0.16b, v0.16b, #8
        ext             v1.16b, v1.16b, v1.16b, #8
        stp             q1, q0, [sp]
        sub             x8, x1, #2
        ldp             q2, q3, [x8]
        stp             q2, q3, [sp, #32]
        add             x9, sp, #32
        mov             w10, #16
1:
        ldp             q0, q1, [x9]
        sub             x9, x9, #2
        stp             q0, q1, [x0]
        add             x0, x0, x3
        subs            w10, w10, #1
        b.ne            1b
        add             sp, sp, #64
        ret

.Lang16_10_h:
        cmp             w5, #10
        b.eq            .Lang16_10_m10
        cmp             w5, #2
        b.eq            .Lang16_10_m2

        movrel          x8, hevc_intra_pred_angle
        sub             w9, w5, #2
        ldrsb           w7, [x8, x9]
        sub             x6, x2, #2
        sub             x12, x1, #2
        ang_ref_setup_10 16, 1

        mov             w15, #32
        mov             w4, #2
.Lang16_10_hy:
        mov             x17, x0
        mov             w9, w7
        mov             w16, #2
.Lang16_10_hx:
        ang10_col8      v0
        ang10_col8      v1
        ang10_col8      v2
        ang10_col8      v3
        ang10_col8      v4
        ang10_col8      v5
        ang10_col8      v6
        ang10_col8      v7

        transpose_8x8_16b

        add             x10, x17, x3, lsl #1
        add             x11, x17, x3, lsl #2
        str             q16, [x17]
        str             q17, [x17, x3]
        str             q18, [x10]
        str             q19, [x10, x3]
        add             x12, x11, x3, lsl #1
        str             q20, [x11]
        str             q21, [x11, x3]
        str             q22, [x12]
        str             q23, [x12, x3]

        add             x17, x17, #16
        subs            w16, w16, #1
        b.ne            .Lang16_10_hx

        add             x6, x6, #16
        add             x0, x0, x3, lsl #3
        subs            w4, w4, #1
        b.ne            .Lang16_10_hy
        mov             sp, x14
        ret

.Lang16_10_m10:
        mov             x6, x0
        mov             x7, x2
        add             x8, x0, x3
        lsl             x9, x3, #1
        mov             w10, #8
1:
        ld2r            {v0.8h, v1.8h}, [x2], #4
        stp             q0, q0, [x0]
        stp             q1, q1, [x8]
        add             x0, x0, x9
        add             x8, x8, x9
        subs            w10, w10, #1
        b.ne            1b
        cbnz            w4, 9f
        sub             x10, x1, #2
        ld1r            {v5.8h}, [x7]
        ld1r            {v1.8h}, [x10]
        ldp             q2, q3, [x1]
        mov             w8, #1023
        movi            v6.8h, #0
        dup             v7.8h, w8
        shsub           v2.8h, v2.8h, v1.8h
        shsub           v3.8h, v3.8h, v1.8h
        add             v2.8h, v2.8h, v5.8h
        add             v3.8h, v3.8h, v5.8h
        smax            v2.8h, v2.8h, v6.8h
        smax            v3.8h, v3.8h, v6.8h
        smin            v2.8h, v2.8h, v7.8h
        smin            v3.8h, v3.8h, v7.8h
        stp             q2, q3, [x6]
9:      ret

.Lang16_10_m2:
        add             x6, x2, #2
        add             x7, x2, #4
        add             x8, x0, x3
        lsl             x10, x3, #1
        mov             w9, #8
1:
        ldp             q0, q1, [x6]
        ldp             q2, q3, [x7]
        add             x6, x6, #4
        add             x7, x7, #4
        stp             q0, q1, [x0]
        stp             q2, q3, [x8]
        add             x0, x0, x10
        add             x8, x8, x10
        subs            w9, w9, #1
        b.ne            1b
        ret
endfunc

// -----------------------------------------------------------------------------
// pred_angular_32x32_10_neon
// -----------------------------------------------------------------------------
function ff_hevc_pred_angular_32x32_10_neon, export=1
        lsl             x3, x3, #1
        cmp             w5, #18
        b.lt            .Lang32_10_h

        cmp             w5, #26
        b.eq            .Lang32_10_m26
        cmp             w5, #34
        b.eq            .Lang32_10_m34
        cmp             w5, #18
        b.eq            .Lang32_10_m18

        movrel          x8, hevc_intra_pred_angle
        sub             w9, w5, #2
        ldrsb           w7, [x8, x9]
        sub             x6, x1, #2
        sub             x12, x2, #2
        ang_ref_setup_10 32, 0

        mov             w9, w7
        mov             w15, #32
        mov             w16, #32
.Lang32_10_vloop:
        asr             w10, w9, #5
        and             w11, w9, #31
        sub             w12, w15, w11
        add             w9, w9, w7
        add             x13, x6, w10, sxtw #1
        ldp             q0, q1, [x13]
        ldp             q2, q3, [x13, #32]
        add             x17, x13, #2
        ldp             q4, q5, [x17]
        ldp             q6, q7, [x17, #32]
        dup             v16.8h, w12
        dup             v17.8h, w11
        mul             v0.8h, v0.8h, v16.8h
        mul             v1.8h, v1.8h, v16.8h
        mul             v2.8h, v2.8h, v16.8h
        mul             v3.8h, v3.8h, v16.8h
        mla             v0.8h, v4.8h, v17.8h
        mla             v1.8h, v5.8h, v17.8h
        mla             v2.8h, v6.8h, v17.8h
        mla             v3.8h, v7.8h, v17.8h
        urshr           v0.8h, v0.8h, #5
        urshr           v1.8h, v1.8h, #5
        urshr           v2.8h, v2.8h, #5
        urshr           v3.8h, v3.8h, #5
        stp             q0, q1, [x0]
        stp             q2, q3, [x0, #32]
        add             x0, x0, x3
        subs            w16, w16, #1
        b.ne            .Lang32_10_vloop
        mov             sp, x14
        ret

.Lang32_10_m26:
        ldp             q0, q1, [x1]
        ldp             q2, q3, [x1, #32]
        add             x8, x0, x3
        lsl             x10, x3, #1
        mov             w9, #16
1:
        stp             q0, q1, [x0]
        stp             q2, q3, [x0, #32]
        stp             q0, q1, [x8]
        stp             q2, q3, [x8, #32]
        add             x0, x0, x10
        add             x8, x8, x10
        subs            w9, w9, #1
        b.ne            1b
        ret

.Lang32_10_m34:
        add             x6, x1, #2
        add             x7, x1, #4
        add             x8, x0, x3
        lsl             x10, x3, #1
        mov             w9, #16
1:
        ldp             q0, q1, [x6]
        ldp             q2, q3, [x6, #32]
        ldp             q4, q5, [x7]
        ldp             q6, q7, [x7, #32]
        add             x6, x6, #4
        add             x7, x7, #4
        stp             q0, q1, [x0]
        stp             q2, q3, [x0, #32]
        stp             q4, q5, [x8]
        stp             q6, q7, [x8, #32]
        add             x0, x0, x10
        add             x8, x8, x10
        subs            w9, w9, #1
        b.ne            1b
        ret

.Lang32_10_m18:
        sub             sp, sp, #128
        ldp             q0, q1, [x2]
        ldp             q2, q3, [x2, #32]
        rev64           v0.8h, v0.8h
        rev64           v1.8h, v1.8h
        rev64           v2.8h, v2.8h
        rev64           v3.8h, v3.8h
        ext             v0.16b, v0.16b, v0.16b, #8
        ext             v1.16b, v1.16b, v1.16b, #8
        ext             v2.16b, v2.16b, v2.16b, #8
        ext             v3.16b, v3.16b, v3.16b, #8
        stp             q3, q2, [sp]
        stp             q1, q0, [sp, #32]
        sub             x8, x1, #2
        ldp             q4, q5, [x8]
        ldp             q6, q7, [x8, #32]
        stp             q4, q5, [sp, #64]
        stp             q6, q7, [sp, #96]
        add             x9, sp, #64
        mov             w10, #32
1:
        ldp             q0, q1, [x9]
        ldp             q2, q3, [x9, #32]
        sub             x9, x9, #2
        stp             q0, q1, [x0]
        stp             q2, q3, [x0, #32]
        add             x0, x0, x3
        subs            w10, w10, #1
        b.ne            1b
        add             sp, sp, #128
        ret

.Lang32_10_h:
        cmp             w5, #10
        b.eq            .Lang32_10_m10
        cmp             w5, #2
        b.eq            .Lang32_10_m2

        movrel          x8, hevc_intra_pred_angle
        sub             w9, w5, #2
        ldrsb           w7, [x8, x9]
        sub             x6, x2, #2
        sub             x12, x1, #2
        ang_ref_setup_10 32, 0

        mov             w15, #32
        mov             w4, #4
.Lang32_10_hy:
        mov             x17, x0
        mov             w9, w7
        mov             w16, #4
.Lang32_10_hx:
        ang10_col8      v0
        ang10_col8      v1
        ang10_col8      v2
        ang10_col8      v3
        ang10_col8      v4
        ang10_col8      v5
        ang10_col8      v6
        ang10_col8      v7

        transpose_8x8_16b

        add             x10, x17, x3, lsl #1
        add             x11, x17, x3, lsl #2
        str             q16, [x17]
        str             q17, [x17, x3]
        str             q18, [x10]
        str             q19, [x10, x3]
        add             x12, x11, x3, lsl #1
        str             q20, [x11]
        str             q21, [x11, x3]
        str             q22, [x12]
        str             q23, [x12, x3]

        add             x17, x17, #16
        subs            w16, w16, #1
        b.ne            .Lang32_10_hx

        add             x6, x6, #16
        add             x0, x0, x3, lsl #3
        subs            w4, w4, #1
        b.ne            .Lang32_10_hy
        mov             sp, x14
        ret

.Lang32_10_m10:
        add             x8, x0, x3
        lsl             x9, x3, #1
        mov             w10, #16
1:
        ld2r            {v0.8h, v1.8h}, [x2], #4
        stp             q0, q0, [x0]
        stp             q0, q0, [x0, #32]
        stp             q1, q1, [x8]
        stp             q1, q1, [x8, #32]
        add             x0, x0, x9
        add             x8, x8, x9
        subs            w10, w10, #1
        b.ne            1b
        ret

.Lang32_10_m2:
        add             x6, x2, #2
        add             x7, x2, #4
        add             x8, x0, x3
        lsl             x10, x3, #1
        mov             w9, #16
1:
        ldp             q0, q1, [x6]
        ldp             q2, q3, [x6, #32]
        ldp             q4, q5, [x7]
        ldp             q6, q7, [x7, #32]
        add             x6, x6, #4
        add             x7, x7, #4
        stp             q0, q1, [x0]
        stp             q2, q3, [x0, #32]
        stp             q4, q5, [x8]
        stp             q6, q7, [x8, #32]
        add             x0, x0, x10
        add             x8, x8, x10
        subs            w9, w9, #1
        b.ne            1b
        ret
endfunc

.purgem ang_ref_setup_10
.purgem ang10_col8
.purgem transpose_8x8_8b
.purgem transpose_8x16_8b
.purgem transpose_8x8_16b
