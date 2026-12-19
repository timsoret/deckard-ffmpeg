/*
 * AArch64 NEON FLAC DSP optimizations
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

/*
 * void ff_flac_lpc_16_neon(int32_t *decoded, const int coeffs[32],
 *                          int pred_order, int qlevel, int len)
 *
 * - Orders 1..8: zero-branch 5-cycle/sample GPR register-pipelined madd fast path.
 * - Orders 9..32: zero-STLF 16B-store-aligned smlal/smlal2 + ext Block-4 NEON
 *   followed by exact 32-bit lower-triangular 4x4 GPR solve (16B store, 0 STLF).
 */
function ff_flac_lpc_16_neon, export=1
        subs            w4,  w4,  w2            // rem = len - pred_order
        b.le            9f
        sxtw            x2,  w2                 // pred_order (64-bit)
        add             x0,  x0,  x2, lsl #2    // decoded += pred_order

        cmp             x2,  #4
        b.gt            10f

        // ---- Fast GPR path: pred_order 1..4 ----
        sub             x5,  x2,  #1
        ldr             w6,  [x1, x5, lsl #2]   // c0
        mov             w7,  #0                 // c1
        mov             w8,  #0                 // c2
        mov             w9,  #0                 // c3
        ldur            w10, [x0, #-4]          // y1
        mov             w11, #0                 // y2
        mov             w12, #0                 // y3
        mov             w13, #0                 // y4
        cmp             x2,  #2
        b.lt            1f
        sub             x5,  x2,  #2
        ldr             w7,  [x1, x5, lsl #2]
        ldur            w11, [x0, #-8]
        cmp             x2,  #3
        b.lt            1f
        sub             x5,  x2,  #3
        ldr             w8,  [x1, x5, lsl #2]
        ldur            w12, [x0, #-12]
        cmp             x2,  #4
        b.lt            1f
        ldr             w9,  [x1]
        ldur            w13, [x0, #-16]
1:
        mul             w14, w13, w9
        madd            w14, w12, w8,  w14
        madd            w14, w11, w7,  w14
        madd            w14, w10, w6,  w14
        ldr             w15, [x0]
        asr             w14, w14, w3
        add             w14, w14, w15
        str             w14, [x0], #4
        mov             w13, w12
        mov             w12, w11
        mov             w11, w10
        mov             w10, w14
        subs            w4,  w4,  #1
        b.gt            1b
        ret

10:
        cmp             x2,  #8
        b.gt            20f

        // ---- Fast GPR path: pred_order 5..8 ----
        // Warm up (8 - pred_order) scalar samples so [x0 - 32] is 100% in-bounds
        mov             x5,  #8
        sub             x5,  x5,  x2
        cbz             x5,  12f
11:
        mov             w10, #0
        sub             x11, x0,  x2, lsl #2
        mov             x12, #0
110:
        ldr             w13, [x11, x12, lsl #2]
        ldr             w14, [x1,  x12, lsl #2]
        madd            w10, w13, w14, w10
        add             x12, x12, #1
        cmp             x12, x2
        b.lt            110b
        ldr             w13, [x0]
        asr             w10, w10, w3
        add             w13, w13, w10
        str             w13, [x0], #4
        subs            w4,  w4,  #1
        b.le            9f
        subs            x5,  x5,  #1
        b.gt            11b
12:
        // Load c0..c7 into w6..w13 (zero-padded for taps > pred_order)
        sub             x5,  x2,  #1
        ldr             w6,  [x1, x5, lsl #2]   // c0
        sub             x5,  x2,  #2
        ldr             w7,  [x1, x5, lsl #2]   // c1
        sub             x5,  x2,  #3
        ldr             w8,  [x1, x5, lsl #2]   // c2
        sub             x5,  x2,  #4
        ldr             w9,  [x1, x5, lsl #2]   // c3
        sub             x5,  x2,  #5
        ldr             w10, [x1, x5, lsl #2]   // c4
        mov             w11, #0                 // c5
        mov             w12, #0                 // c6
        mov             w13, #0                 // c7
        cmp             x2,  #6
        b.lt            13f
        sub             x5,  x2,  #6
        ldr             w11, [x1, x5, lsl #2]
        cmp             x2,  #7
        b.lt            13f
        sub             x5,  x2,  #7
        ldr             w12, [x1, x5, lsl #2]
        cmp             x2,  #8
        b.lt            13f
        ldr             w13, [x1]
13:
        // x1, x2 are dead now: hold y1..y4 in w1, w2, w14, w15
        ldur            w1,  [x0, #-4]          // y1
        ldur            w2,  [x0, #-8]          // y2
        ldur            w14, [x0, #-12]         // y3
        ldur            w15, [x0, #-16]         // y4
14:
        ldur            w5,  [x0, #-32]         // y8
        ldur            w16, [x0, #-28]         // y7
        mul             w17, w5,  w13           // y8 * c7
        ldur            w5,  [x0, #-24]         // y6
        madd            w17, w16, w12, w17      // + y7 * c6
        ldur            w16, [x0, #-20]         // y5
        madd            w17, w5,  w11, w17      // + y6 * c5
        madd            w17, w16, w10, w17      // + y5 * c4
        madd            w17, w15, w9,  w17      // + y4 * c3
        madd            w17, w14, w8,  w17      // + y3 * c2
        madd            w17, w2,  w7,  w17      // + y2 * c1
        madd            w17, w1,  w6,  w17      // + y1 * c0 (critical path!)
        ldr             w5,  [x0]
        asr             w17, w17, w3
        add             w17, w17, w5
        str             w17, [x0], #4
        mov             w15, w14
        mov             w14, w2
        mov             w2,  w1
        mov             w1,  w17
        subs            w4,  w4,  #1
        b.gt            14b
        ret

        // ---- Zero-STLF 16B-aligned Block-4 NEON path: pred_order 9..32 ----
20:
        sub             sp,  sp,  #144
        movi            v7.4s, #0
        stp             q7,  q7,  [sp, #0]
        stp             q7,  q7,  [sp, #32]
        stp             q7,  q7,  [sp, #64]
        stp             q7,  q7,  [sp, #96]

        // Reverse coeffs into stack c_rev[0..pred_order-1] (zero-padded to 32)
        mov             x13, sp
        mov             x11, #0
        mov             x12, x2
21:
        sub             x12, x12, #1
        ldr             w14, [x1,  x12, lsl #2]
        str             w14, [x13, x11, lsl #2]
        add             x11, x11, #1
        cbnz            x12, 21b

        // Load c0, c1, c2 for 4x4 lower-triangular solve
        ldr             w6,  [sp, #0]
        ldr             w7,  [sp, #4]
        ldr             w8,  [sp, #8]

        // Compute B*16 = ((pred_order + 3) & ~3) * 4 and pad = 4*B - pred_order
        add             x9,  x2,  #3
        and             x9,  x9,  #~3
        lsl             x10, x9,  #2            // B * 16 bytes (>= 48, <= 128)
        str             x10, [sp, #128]
        subs            x9,  x9,  x2            // pad in [0..3]
        b.le            23f
22:
        mov             w10, #0
        sub             x11, x0,  x2, lsl #2
        mov             x12, #0
220:
        ldr             w13, [x11, x12, lsl #2]
        ldr             w14, [x1,  x12, lsl #2]
        madd            w10, w13, w14, w10
        add             x12, x12, #1
        cmp             x12, x2
        b.lt            220b
        ldr             w13, [x0]
        asr             w10, w10, w3
        add             w13, w13, w10
        str             w13, [x0], #4
        subs            w4,  w4,  #1
        b.le            8f
        subs            x9,  x9,  #1
        b.gt            22b
23:
        cmp             w4,  #4
        b.lt            5f

        ldr             x9,  [sp, #128]         // B * 16 (cached in x9!)
        ldur            q28, [x0, #-16]         // V_1 = [y_{-4}..y_{-1}]

        // Main Zero-STLF Block-4 loop (single 16B store, 4x fewer loads!)
24:
        ldr             q29, [x0]               // save residuals r[0..3]
        movi            v0.2d, #0               // P[0..1]
        movi            v1.2d, #0               // P[2..3]

        // Phase A: 16B-store-aligned blocks b = B down to 3 (OOO ready!)
        mov             x11, x9                 // b * 16 (>= 48)
        sub             x10, x0,  x11           // &decoded[i - 4*B]
        ldr             q24, [x10]              // V_B
        mov             x13, sp
25:
        ldr             q25, [x10, #16]         // V_{b-1} (exact 16B store hit!)
        sub             x12, x11, #16
        add             x14, x13, x12
        ldr             q2,  [x14]              // c_rev[4b-4..4b-1]
        smlal           v0.2d, v24.2s, v2.s[3]
        smlal2          v1.2d, v24.4s, v2.s[3]
        ext             v3.16b, v24.16b, v25.16b, #4
        smlal           v0.2d, v3.2s,  v2.s[2]
        smlal2          v1.2d, v3.4s,  v2.s[2]
        ext             v4.16b, v24.16b, v25.16b, #8
        smlal           v0.2d, v4.2s,  v2.s[1]
        smlal2          v1.2d, v4.4s,  v2.s[1]
        ext             v5.16b, v24.16b, v25.16b, #12
        smlal           v0.2d, v5.2s,  v2.s[0]
        smlal2          v1.2d, v5.4s,  v2.s[0]
        mov             v24.16b, v25.16b
        add             x10, x10, #16
        sub             x11, x11, #16
        cmp             x11, #32
        b.gt            25b

        // Phase B2: block b = 2 (v24 = V_2, v28 = V_1 in register!)
        ldr             q2,  [sp, #16]          // c_rev[4..7]
        smlal           v0.2d, v24.2s, v2.s[3]
        smlal2          v1.2d, v24.4s, v2.s[3]
        ext             v3.16b, v24.16b, v28.16b, #4
        smlal           v0.2d, v3.2s,  v2.s[2]
        smlal2          v1.2d, v3.4s,  v2.s[2]
        ext             v4.16b, v24.16b, v28.16b, #8
        smlal           v0.2d, v4.2s,  v2.s[1]
        smlal2          v1.2d, v4.4s,  v2.s[1]
        ext             v5.16b, v24.16b, v28.16b, #12
        smlal           v0.2d, v5.2s,  v2.s[0]
        smlal2          v1.2d, v5.4s,  v2.s[0]

        // Phase B1: block b = 1 (v28 = V_1, v7 = 0)
        ldr             q2,  [sp]               // c_rev[0..3]
        smlal           v0.2d, v28.2s, v2.s[3]
        smlal2          v1.2d, v28.4s, v2.s[3]
        ext             v3.16b, v28.16b, v7.16b, #4
        smlal           v0.2d, v3.2s,  v2.s[2]
        smlal2          v1.2d, v3.4s,  v2.s[2]
        ext             v4.16b, v28.16b, v7.16b, #8
        smlal           v0.2d, v4.2s,  v2.s[1]
        smlal2          v1.2d, v4.4s,  v2.s[1]
        ext             v5.16b, v28.16b, v7.16b, #12
        smlal           v0.2d, v5.2s,  v2.s[0]
        smlal2          v1.2d, v5.4s,  v2.s[0]

        // Extract low 32 bits of 64-bit sums (exact mod 2^32 == int32 wrap)
        umov            w10, v0.s[0]            // P0
        umov            w11, v0.s[2]            // P1
        umov            w12, v1.s[0]            // P2
        umov            w13, v1.s[2]            // P3
        umov            w14, v29.s[0]           // r0
        umov            w15, v29.s[1]           // r1
        umov            w16, v29.s[2]           // r2
        umov            w17, v29.s[3]           // r3

        asr             w5,  w10, w3
        add             w10, w14, w5            // y0
        madd            w11, w10, w6,  w11
        madd            w12, w10, w7,  w12
        madd            w13, w10, w8,  w13

        asr             w5,  w11, w3
        add             w11, w15, w5            // y1
        madd            w12, w11, w6,  w12
        madd            w13, w11, w7,  w13

        asr             w5,  w12, w3
        add             w12, w16, w5            // y2
        madd            w13, w12, w6,  w13

        asr             w5,  w13, w3
        add             w13, w17, w5            // y3

        // Pack [y0, y1, y2, y3] into v28 and write ONE 16B store (zero STLF!)
        bfi             x10, x11, #32, #32
        bfi             x12, x13, #32, #32
        ins             v28.d[0], x10
        ins             v28.d[1], x12
        str             q28, [x0], #16

        subs            w4,  w4,  #4
        cmp             w4,  #4
        b.ge            24b

        cbz             w4,  8f

        // Scalar tail (1..3 samples)
5:
        mov             w10, #0
        sub             x11, x0,  x2, lsl #2
        mov             x12, #0
6:
        ldr             w13, [x11, x12, lsl #2]
        ldr             w14, [x1,  x12, lsl #2]
        madd            w10, w13, w14, w10
        add             x12, x12, #1
        cmp             x12, x2
        b.lt            6b
        ldr             w13, [x0]
        asr             w10, w10, w3
        add             w13, w13, w10
        str             w13, [x0], #4
        subs            w4,  w4,  #1
        b.gt            5b
8:
        add             sp,  sp,  #144
9:
        ret
endfunc

/*
 * void ff_flac_lpc_32_neon(int32_t *decoded, const int coeffs[32],
 *                          int pred_order, int qlevel, int len)
 *
 * - Orders 1..8: zero-branch 64-bit GPR register-pipelined madd fast path.
 * - Orders 9..32: zero-STLF 16B-store-aligned smlal/smlal2 + ext Block-4 NEON
 *   followed by exact 64-bit lower-triangular 4x4 GPR solve (16B store, 0 STLF).
 */
function ff_flac_lpc_32_neon, export=1
        subs            w4,  w4,  w2
        b.le            9f
        sxtw            x2,  w2
        add             x0,  x0,  x2, lsl #2

        cmp             x2,  #4
        b.gt            10f

        // ---- Fast 64-bit GPR path: pred_order 1..4 ----
        sub             x5,  x2,  #1
        ldrsw           x6,  [x1, x5, lsl #2]   // c0
        mov             x7,  #0                 // c1
        mov             x8,  #0                 // c2
        mov             x9,  #0                 // c3
        ldursw          x10, [x0, #-4]          // y1
        mov             x11, #0                 // y2
        mov             x12, #0                 // y3
        mov             x13, #0                 // y4
        cmp             x2,  #2
        b.lt            1f
        sub             x5,  x2,  #2
        ldrsw           x7,  [x1, x5, lsl #2]
        ldursw          x11, [x0, #-8]
        cmp             x2,  #3
        b.lt            1f
        sub             x5,  x2,  #3
        ldrsw           x8,  [x1, x5, lsl #2]
        ldursw          x12, [x0, #-12]
        cmp             x2,  #4
        b.lt            1f
        ldrsw           x9,  [x1]
        ldursw          x13, [x0, #-16]
1:
        mul             x14, x13, x9
        madd            x14, x12, x8,  x14
        madd            x14, x11, x7,  x14
        madd            x14, x10, x6,  x14
        ldr             w15, [x0]
        asr             x14, x14, x3
        add             w14, w14, w15
        str             w14, [x0], #4
        sxtw            x14, w14
        mov             x13, x12
        mov             x12, x11
        mov             x11, x10
        mov             x10, x14
        subs            w4,  w4,  #1
        b.gt            1b
        ret

10:
        cmp             x2,  #8
        b.gt            20f

        // ---- Fast 64-bit GPR path: pred_order 5..8 ----
        mov             x5,  #8
        sub             x5,  x5,  x2
        cbz             x5,  12f
11:
        mov             x10, #0
        sub             x11, x0,  x2, lsl #2
        mov             x12, #0
110:
        ldrsw           x13, [x11, x12, lsl #2]
        ldrsw           x14, [x1,  x12, lsl #2]
        madd            x10, x13, x14, x10
        add             x12, x12, #1
        cmp             x12, x2
        b.lt            110b
        ldr             w13, [x0]
        asr             x10, x10, x3
        add             w13, w13, w10
        str             w13, [x0], #4
        subs            w4,  w4,  #1
        b.le            9f
        subs            x5,  x5,  #1
        b.gt            11b
12:
        sub             x5,  x2,  #1
        ldrsw           x6,  [x1, x5, lsl #2]   // c0
        sub             x5,  x2,  #2
        ldrsw           x7,  [x1, x5, lsl #2]   // c1
        sub             x5,  x2,  #3
        ldrsw           x8,  [x1, x5, lsl #2]   // c2
        sub             x5,  x2,  #4
        ldrsw           x9,  [x1, x5, lsl #2]   // c3
        sub             x5,  x2,  #5
        ldrsw           x10, [x1, x5, lsl #2]   // c4
        mov             x11, #0                 // c5
        mov             x12, #0                 // c6
        mov             x13, #0                 // c7
        cmp             x2,  #6
        b.lt            13f
        sub             x5,  x2,  #6
        ldrsw           x11, [x1, x5, lsl #2]
        cmp             x2,  #7
        b.lt            13f
        sub             x5,  x2,  #7
        ldrsw           x12, [x1, x5, lsl #2]
        cmp             x2,  #8
        b.lt            13f
        ldrsw           x13, [x1]
13:
        ldursw          x1,  [x0, #-4]          // y1
        ldursw          x2,  [x0, #-8]          // y2
        ldursw          x14, [x0, #-12]         // y3
        ldursw          x15, [x0, #-16]         // y4
14:
        ldursw          x5,  [x0, #-32]         // y8
        ldursw          x16, [x0, #-28]         // y7
        mul             x17, x5,  x13
        ldursw          x5,  [x0, #-24]         // y6
        madd            x17, x16, x12, x17
        ldursw          x16, [x0, #-20]         // y5
        madd            x17, x5,  x11, x17
        madd            x17, x16, x10, x17
        madd            x17, x15, x9,  x17
        madd            x17, x14, x8,  x17
        madd            x17, x2,  x7,  x17
        madd            x17, x1,  x6,  x17
        ldr             w5,  [x0]
        asr             x17, x17, x3
        add             w17, w17, w5
        str             w17, [x0], #4
        sxtw            x17, w17
        mov             x15, x14
        mov             x14, x2
        mov             x2,  x1
        mov             x1,  x17
        subs            w4,  w4,  #1
        b.gt            14b
        ret

        // ---- Zero-STLF 16B-aligned Block-4 NEON path: pred_order 9..32 ----
20:
        sub             sp,  sp,  #144
        movi            v7.4s, #0
        stp             q7,  q7,  [sp, #0]
        stp             q7,  q7,  [sp, #32]
        stp             q7,  q7,  [sp, #64]
        stp             q7,  q7,  [sp, #96]

        mov             x13, sp
        mov             x11, #0
        mov             x12, x2
21:
        sub             x12, x12, #1
        ldr             w14, [x1,  x12, lsl #2]
        str             w14, [x13, x11, lsl #2]
        add             x11, x11, #1
        cbnz            x12, 21b

        ldrsw           x6,  [sp, #0]
        ldrsw           x7,  [sp, #4]
        ldrsw           x8,  [sp, #8]

        add             x9,  x2,  #3
        and             x9,  x9,  #~3
        lsl             x10, x9,  #2
        str             x10, [sp, #128]
        subs            x9,  x9,  x2
        b.le            23f
22:
        mov             x10, #0
        sub             x11, x0,  x2, lsl #2
        mov             x12, #0
220:
        ldrsw           x13, [x11, x12, lsl #2]
        ldrsw           x14, [x1,  x12, lsl #2]
        madd            x10, x13, x14, x10
        add             x12, x12, #1
        cmp             x12, x2
        b.lt            220b
        ldr             w13, [x0]
        asr             x10, x10, x3
        add             w13, w13, w10
        str             w13, [x0], #4
        subs            w4,  w4,  #1
        b.le            8f
        subs            x9,  x9,  #1
        b.gt            22b
23:
        cmp             w4,  #4
        b.lt            5f

        ldr             x9,  [sp, #128]
        ldur            q28, [x0, #-16]

24:
        ldr             q29, [x0]               // residuals r[0..3]
        movi            v0.2d, #0               // P[0..1]
        movi            v1.2d, #0               // P[2..3]

        mov             x11, x9
        sub             x10, x0,  x11
        ldr             q24, [x10]              // V_B
        mov             x13, sp
25:
        ldr             q25, [x10, #16]         // V_{b-1}
        sub             x12, x11, #16
        add             x14, x13, x12
        ldr             q2,  [x14]
        smlal           v0.2d, v24.2s, v2.s[3]
        smlal2          v1.2d, v24.4s, v2.s[3]
        ext             v3.16b, v24.16b, v25.16b, #4
        smlal           v0.2d, v3.2s,  v2.s[2]
        smlal2          v1.2d, v3.4s,  v2.s[2]
        ext             v4.16b, v24.16b, v25.16b, #8
        smlal           v0.2d, v4.2s,  v2.s[1]
        smlal2          v1.2d, v4.4s,  v2.s[1]
        ext             v5.16b, v24.16b, v25.16b, #12
        smlal           v0.2d, v5.2s,  v2.s[0]
        smlal2          v1.2d, v5.4s,  v2.s[0]
        mov             v24.16b, v25.16b
        add             x10, x10, #16
        sub             x11, x11, #16
        cmp             x11, #32
        b.gt            25b

        ldr             q2,  [sp, #16]
        smlal           v0.2d, v24.2s, v2.s[3]
        smlal2          v1.2d, v24.4s, v2.s[3]
        ext             v3.16b, v24.16b, v28.16b, #4
        smlal           v0.2d, v3.2s,  v2.s[2]
        smlal2          v1.2d, v3.4s,  v2.s[2]
        ext             v4.16b, v24.16b, v28.16b, #8
        smlal           v0.2d, v4.2s,  v2.s[1]
        smlal2          v1.2d, v4.4s,  v2.s[1]
        ext             v5.16b, v24.16b, v28.16b, #12
        smlal           v0.2d, v5.2s,  v2.s[0]
        smlal2          v1.2d, v5.4s,  v2.s[0]

        ldr             q2,  [sp]
        smlal           v0.2d, v28.2s, v2.s[3]
        smlal2          v1.2d, v28.4s, v2.s[3]
        ext             v3.16b, v28.16b, v7.16b, #4
        smlal           v0.2d, v3.2s,  v2.s[2]
        smlal2          v1.2d, v3.4s,  v2.s[2]
        ext             v4.16b, v28.16b, v7.16b, #8
        smlal           v0.2d, v4.2s,  v2.s[1]
        smlal2          v1.2d, v4.4s,  v2.s[1]
        ext             v5.16b, v28.16b, v7.16b, #12
        smlal           v0.2d, v5.2s,  v2.s[0]
        smlal2          v1.2d, v5.4s,  v2.s[0]

        umov            x10, v0.d[0]            // P0 (int64)
        umov            x11, v0.d[1]            // P1
        umov            x12, v1.d[0]            // P2
        umov            x13, v1.d[1]            // P3
        umov            w14, v29.s[0]           // r0
        umov            w15, v29.s[1]           // r1
        umov            w16, v29.s[2]           // r2
        umov            w17, v29.s[3]           // r3

        asr             x5,  x10, x3
        add             w10, w14, w5
        sxtw            x10, w10                // y0
        madd            x11, x10, x6,  x11
        madd            x12, x10, x7,  x12
        madd            x13, x10, x8,  x13

        asr             x5,  x11, x3
        add             w11, w15, w5
        sxtw            x11, w11                // y1
        madd            x12, x11, x6,  x12
        madd            x13, x11, x7,  x13

        asr             x5,  x12, x3
        add             w12, w16, w5
        sxtw            x12, w12                // y2
        madd            x13, x12, x6,  x13

        asr             x5,  x13, x3
        add             w13, w17, w5            // y3

        bfi             x10, x11, #32, #32
        bfi             x12, x13, #32, #32
        ins             v28.d[0], x10
        ins             v28.d[1], x12
        str             q28, [x0], #16

        subs            w4,  w4,  #4
        cmp             w4,  #4
        b.ge            24b

        cbz             w4,  8f
5:
        mov             x10, #0
        sub             x11, x0,  x2, lsl #2
        mov             x12, #0
6:
        ldrsw           x13, [x11, x12, lsl #2]
        ldrsw           x14, [x1,  x12, lsl #2]
        madd            x10, x13, x14, x10
        add             x12, x12, #1
        cmp             x12, x2
        b.lt            6b
        ldr             w13, [x0]
        asr             x10, x10, x3
        add             w13, w13, w10
        str             w13, [x0], #4
        subs            w4,  w4,  #1
        b.gt            5b
8:
        add             sp,  sp,  #144
9:
        ret
endfunc

/* 8-wide unrolled stereo 16-bit decorrelate (st2.8h = 32B/iter!) */
.macro FLAC_DECORR_16 name, mode
function ff_flac_decorrelate_\name\()_16_neon, export=1
        ldr             x0,  [x0]               // out = out[0]
        ldp             x5,  x6,  [x1]          // in0 = in[0], in1 = in[1]
        dup             v7.4s, w4               // shift (32-bit for sshl)
        cmp             w3,  #8
        b.lt            2f
1:
        ld1             {v0.4s, v1.4s}, [x5], #32 // a0, a1
        ld1             {v2.4s, v3.4s}, [x6], #32 // b0, b1
.if \mode == 1                                  // ls: L=a, R=a-b
        sub             v4.4s, v0.4s, v2.4s
        sub             v5.4s, v1.4s, v3.4s
        sshl            v0.4s, v0.4s, v7.4s
        sshl            v1.4s, v1.4s, v7.4s
        sshl            v4.4s, v4.4s, v7.4s
        sshl            v5.4s, v5.4s, v7.4s
        xtn             v0.4h, v0.4s
        xtn2            v0.8h, v1.4s
        xtn             v1.4h, v4.4s
        xtn2            v1.8h, v5.4s
.elseif \mode == 2                              // rs: L=a+b, R=b
        add             v4.4s, v0.4s, v2.4s
        add             v5.4s, v1.4s, v3.4s
        sshl            v4.4s, v4.4s, v7.4s
        sshl            v5.4s, v5.4s, v7.4s
        sshl            v2.4s, v2.4s, v7.4s
        sshl            v3.4s, v3.4s, v7.4s
        xtn             v0.4h, v4.4s
        xtn2            v0.8h, v5.4s
        xtn             v1.4h, v2.4s
        xtn2            v1.8h, v3.4s
.elseif \mode == 3                              // ms: a -= b>>1; L=a+b, R=a
        sshr            v4.4s, v2.4s, #1
        sshr            v5.4s, v3.4s, #1
        sub             v0.4s, v0.4s, v4.4s
        sub             v1.4s, v1.4s, v5.4s
        add             v4.4s, v0.4s, v2.4s
        add             v5.4s, v1.4s, v3.4s
        sshl            v4.4s, v4.4s, v7.4s
        sshl            v5.4s, v5.4s, v7.4s
        sshl            v0.4s, v0.4s, v7.4s
        sshl            v1.4s, v1.4s, v7.4s
        xtn             v6.4h, v0.4s
        xtn2            v6.8h, v1.4s
        xtn             v0.4h, v4.4s
        xtn2            v0.8h, v5.4s
        mov             v1.16b, v6.16b
.else                                           // indep2: L=a, R=b
        sshl            v0.4s, v0.4s, v7.4s
        sshl            v1.4s, v1.4s, v7.4s
        sshl            v2.4s, v2.4s, v7.4s
        sshl            v3.4s, v3.4s, v7.4s
        xtn             v0.4h, v0.4s
        xtn2            v0.8h, v1.4s
        xtn             v1.4h, v2.4s
        xtn2            v1.8h, v3.4s
.endif
        st2             {v0.8h, v1.8h}, [x0], #32
        subs            w3,  w3,  #8
        cmp             w3,  #8
        b.ge            1b
2:
        cmp             w3,  #0
        b.le            3f
        ldr             w7,  [x5], #4
        ldr             w8,  [x6], #4
.if \mode == 1
        sub             w9,  w7,  w8
        lsl             w7,  w7,  w4
        lsl             w9,  w9,  w4
        strh            w7,  [x0], #2
        strh            w9,  [x0], #2
.elseif \mode == 2
        add             w9,  w7,  w8
        lsl             w9,  w9,  w4
        lsl             w8,  w8,  w4
        strh            w9,  [x0], #2
        strh            w8,  [x0], #2
.elseif \mode == 3
        sub             w7,  w7,  w8, asr #1
        add             w9,  w7,  w8
        lsl             w9,  w9,  w4
        lsl             w7,  w7,  w4
        strh            w9,  [x0], #2
        strh            w7,  [x0], #2
.else
        lsl             w7,  w7,  w4
        lsl             w8,  w8,  w4
        strh            w7,  [x0], #2
        strh            w8,  [x0], #2
.endif
        subs            w3,  w3,  #1
        b.gt            2b
3:
        ret
endfunc
.endm

/* 8-wide unrolled stereo 32-bit decorrelate (64B/iter!) */
.macro FLAC_DECORR_32 name, mode
function ff_flac_decorrelate_\name\()_32_neon, export=1
        ldr             x0,  [x0]
        ldp             x5,  x6,  [x1]
        dup             v7.4s, w4
        cmp             w3,  #8
        b.lt            2f
1:
        ld1             {v0.4s, v1.4s}, [x5], #32
        ld1             {v2.4s, v3.4s}, [x6], #32
.if \mode == 1
        sub             v4.4s, v0.4s, v2.4s
        sub             v5.4s, v1.4s, v3.4s
        sshl            v0.4s, v0.4s, v7.4s
        sshl            v2.4s, v1.4s, v7.4s
        sshl            v1.4s, v4.4s, v7.4s
        sshl            v3.4s, v5.4s, v7.4s
.elseif \mode == 2
        add             v4.4s, v0.4s, v2.4s
        add             v5.4s, v1.4s, v3.4s
        sshl            v0.4s, v4.4s, v7.4s
        sshl            v1.4s, v2.4s, v7.4s
        sshl            v2.4s, v5.4s, v7.4s
        sshl            v3.4s, v3.4s, v7.4s
.elseif \mode == 3
        sshr            v4.4s, v2.4s, #1
        sshr            v5.4s, v3.4s, #1
        sub             v0.4s, v0.4s, v4.4s
        sub             v1.4s, v1.4s, v5.4s
        add             v4.4s, v0.4s, v2.4s
        add             v5.4s, v1.4s, v3.4s
        sshl            v6.4s, v1.4s, v7.4s
        sshl            v1.4s, v0.4s, v7.4s
        sshl            v0.4s, v4.4s, v7.4s
        sshl            v2.4s, v5.4s, v7.4s
        mov             v3.16b, v6.16b
.else
        sshl            v0.4s, v0.4s, v7.4s
        sshl            v6.4s, v1.4s, v7.4s
        sshl            v1.4s, v2.4s, v7.4s
        mov             v2.16b, v6.16b
        sshl            v3.4s, v3.4s, v7.4s
.endif
        st2             {v0.4s, v1.4s}, [x0], #32
        st2             {v2.4s, v3.4s}, [x0], #32
        subs            w3,  w3,  #8
        cmp             w3,  #8
        b.ge            1b
2:
        cmp             w3,  #0
        b.le            3f
        ldr             w7,  [x5], #4
        ldr             w8,  [x6], #4
.if \mode == 1
        sub             w9,  w7,  w8
        lsl             w7,  w7,  w4
        lsl             w9,  w9,  w4
        stp             w7,  w9,  [x0], #8
.elseif \mode == 2
        add             w9,  w7,  w8
        lsl             w9,  w9,  w4
        lsl             w8,  w8,  w4
        stp             w9,  w8,  [x0], #8
.elseif \mode == 3
        sub             w7,  w7,  w8, asr #1
        add             w9,  w7,  w8
        lsl             w9,  w9,  w4
        lsl             w7,  w7,  w4
        stp             w9,  w7,  [x0], #8
.else
        lsl             w7,  w7,  w4
        lsl             w8,  w8,  w4
        stp             w7,  w8,  [x0], #8
.endif
        subs            w3,  w3,  #1
        b.gt            2b
3:
        ret
endfunc
.endm

FLAC_DECORR_16 indep2, 0
FLAC_DECORR_16 ls,     1
FLAC_DECORR_16 rs,     2
FLAC_DECORR_16 ms,     3

FLAC_DECORR_32 indep2, 0
FLAC_DECORR_32 ls,     1
FLAC_DECORR_32 rs,     2
FLAC_DECORR_32 ms,     3
