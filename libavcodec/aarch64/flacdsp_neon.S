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
 * Block-4 zero-trick SIMD history dot product (mla.4s, exact 32-bit wrap)
 * followed by 6-madd 4x4 lower-triangular GPR solve.
 * Works for all 1 <= pred_order <= 32 and arbitrary len.
 */
function ff_flac_lpc_16_neon, export=1
        subs            w4,  w4,  w2            // rem = len - pred_order
        b.le            9f
        sxtw            x2,  w2                 // pred_order (64-bit)
        add             x0,  x0,  x2, lsl #2    // decoded += pred_order

        // Preload c0 = coeffs[order-1], c1 = coeffs[order-2] (or 0), c2 = coeffs[order-3] (or 0)
        sub             x5,  x2,  #1
        ldr             w6,  [x1, x5, lsl #2]   // c0
        mov             w7,  #0                 // c1
        mov             w8,  #0                 // c2
        cmp             x2,  #2
        b.lt            1f
        sub             x5,  x2,  #2
        ldr             w7,  [x1, x5, lsl #2]
        cmp             x2,  #3
        b.lt            1f
        sub             x5,  x2,  #3
        ldr             w8,  [x1, x5, lsl #2]
1:
        movi            v7.4s, #0               // permanent zero vector
        cmp             w4,  #4
        b.lt            5f

        sub             x9,  x2,  #1            // order - 1 (for 2x tap unroll)
        // Main Block-4 loop
2:
        ld1             {v6.4s}, [x0]           // save residuals r[0..3]
        st1             {v7.4s}, [x0]           // zero decoded[0..3]
        movi            v0.4s, #0               // acc0
        movi            v1.4s, #0               // acc1
        sub             x10, x0,  x2, lsl #2    // hist = decoded - order
        mov             x11, #0                 // m = 0
3:
        cmp             x11, x9
        b.ge            4f
        ld1r            {v2.4s}, [x1]
        add             x12, x1,  #4
        ld1r            {v3.4s}, [x12]
        ld1             {v4.4s}, [x10]
        add             x13, x10, #4
        ld1             {v5.4s}, [x13]
        mla             v0.4s, v4.4s, v2.4s
        mla             v1.4s, v5.4s, v3.4s
        add             x1,  x1,  #8
        add             x10, x10, #8
        add             x11, x11, #2
        b               3b
4:
        cmp             x11, x2
        b.ge            40f
        ld1r            {v2.4s}, [x1]
        ld1             {v4.4s}, [x10]
        mla             v0.4s, v4.4s, v2.4s
        add             x1,  x1,  #4
40:
        sub             x1,  x1,  x2, lsl #2    // restore coeffs pointer
        add             v0.4s, v0.4s, v1.4s     // P[0..3]

        // Extract P0..P3 and r0..r3 into GPRs
        umov            w10, v0.s[0]            // P0
        umov            w11, v0.s[1]            // P1
        umov            w12, v0.s[2]            // P2
        umov            w13, v0.s[3]            // P3
        umov            w14, v6.s[0]            // r0
        umov            w15, v6.s[1]            // r1
        umov            w16, v6.s[2]            // r2
        umov            w17, v6.s[3]            // r3

        // y0 = r0 + (P0 >> qlevel)
        asr             w5,  w10, w3
        add             w10, w14, w5            // y0
        madd            w11, w10, w6,  w11      // P1 += y0 * c0
        madd            w12, w10, w7,  w12      // P2 += y0 * c1
        madd            w13, w10, w8,  w13      // P3 += y0 * c2

        // y1 = r1 + (P1 >> qlevel)
        asr             w5,  w11, w3
        add             w11, w15, w5            // y1
        madd            w12, w11, w6,  w12      // P2 += y1 * c0
        madd            w13, w11, w7,  w13      // P3 += y1 * c1

        // y2 = r2 + (P2 >> qlevel)
        asr             w5,  w12, w3
        add             w12, w16, w5            // y2
        madd            w13, w12, w6,  w13      // P3 += y2 * c0

        // y3 = r3 + (P3 >> qlevel)
        asr             w5,  w13, w3
        add             w13, w17, w5            // y3

        stp             w10, w11, [x0]
        stp             w12, w13, [x0, #8]
        add             x0,  x0,  #16
        subs            w4,  w4,  #4
        cmp             w4,  #4
        b.ge            2b

        cbz             w4,  9f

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
9:
        ret
endfunc

/*
 * void ff_flac_lpc_32_neon(int32_t *decoded, const int coeffs[32],
 *                          int pred_order, int qlevel, int len)
 *
 * Block-4 64-bit widening SIMD history dot product (smlal/smlal2)
 * followed by 6-madd 64-bit 4x4 lower-triangular GPR solve.
 */
function ff_flac_lpc_32_neon, export=1
        subs            w4,  w4,  w2
        b.le            9f
        sxtw            x2,  w2
        add             x0,  x0,  x2, lsl #2

        sub             x5,  x2,  #1
        ldrsw           x6,  [x1, x5, lsl #2]   // c0 (sign-extended int64)
        mov             x7,  #0                 // c1
        mov             x8,  #0                 // c2
        cmp             x2,  #2
        b.lt            1f
        sub             x5,  x2,  #2
        ldrsw           x7,  [x1, x5, lsl #2]
        cmp             x2,  #3
        b.lt            1f
        sub             x5,  x2,  #3
        ldrsw           x8,  [x1, x5, lsl #2]
1:
        movi            v7.4s, #0
        cmp             w4,  #4
        b.lt            5f

        sub             x9,  x2,  #1
2:
        ld1             {v6.4s}, [x0]           // save residuals r[0..3]
        st1             {v7.4s}, [x0]           // zero decoded[0..3]
        movi            v0.2d, #0               // P[0..1]
        movi            v1.2d, #0               // P[2..3]
        sub             x10, x0,  x2, lsl #2
        mov             x11, #0
3:
        cmp             x11, x9
        b.ge            4f
        ld1r            {v2.4s}, [x1]
        add             x12, x1,  #4
        ld1r            {v3.4s}, [x12]
        ld1             {v4.4s}, [x10]
        add             x13, x10, #4
        ld1             {v5.4s}, [x13]
        smlal           v0.2d, v4.2s, v2.2s
        smlal2          v1.2d, v4.4s, v2.4s
        smlal           v0.2d, v5.2s, v3.2s
        smlal2          v1.2d, v5.4s, v3.4s
        add             x1,  x1,  #8
        add             x10, x10, #8
        add             x11, x11, #2
        b               3b
4:
        cmp             x11, x2
        b.ge            40f
        ld1r            {v2.4s}, [x1]
        ld1             {v4.4s}, [x10]
        smlal           v0.2d, v4.2s, v2.2s
        smlal2          v1.2d, v4.4s, v2.4s
        add             x1,  x1,  #4
40:
        sub             x1,  x1,  x2, lsl #2

        umov            x10, v0.d[0]            // P0 (int64)
        umov            x11, v0.d[1]            // P1
        umov            x12, v1.d[0]            // P2
        umov            x13, v1.d[1]            // P3
        umov            w14, v6.s[0]            // r0
        umov            w15, v6.s[1]            // r1
        umov            w16, v6.s[2]            // r2
        umov            w17, v6.s[3]            // r3

        asr             x5,  x10, x3
        add             w10, w14, w5
        sxtw            x10, w10                // y0 (int64)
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

        stp             w10, w11, [x0]
        stp             w12, w13, [x0, #8]
        add             x0,  x0,  #16
        subs            w4,  w4,  #4
        cmp             w4,  #4
        b.ge            2b

        cbz             w4,  9f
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
9:
        ret
endfunc

/* void ff_flac_wasted_32_neon(int32_t *decoded, int wasted, int len) */
function ff_flac_wasted_32_neon, export=1
        dup             v4.4s, w1
        cmp             w2,  #8
        b.lt            2f
1:
        ld1             {v0.4s, v1.4s}, [x0]
        sshl            v0.4s, v0.4s, v4.4s
        sshl            v1.4s, v1.4s, v4.4s
        st1             {v0.4s, v1.4s}, [x0], #32
        subs            w2,  w2,  #8
        cmp             w2,  #8
        b.ge            1b
2:
        cmp             w2,  #0
        b.le            3f
        ldr             w3,  [x0]
        lsl             w3,  w3,  w1
        str             w3,  [x0], #4
        subs            w2,  w2,  #1
        b.gt            2b
3:
        ret
endfunc

/* void ff_flac_wasted_33_neon(int64_t *decoded, const int32_t *residual, int wasted, int len) */
function ff_flac_wasted_33_neon, export=1
        uxtw            x2,  w2
        dup             v4.2d, x2
        cmp             w3,  #4
        b.lt            2f
1:
        ld1             {v0.4s}, [x1], #16
        sxtl            v1.2d, v0.2s
        sxtl2           v2.2d, v0.4s
        sshl            v1.2d, v1.2d, v4.2d
        sshl            v2.2d, v2.2d, v4.2d
        st1             {v1.2d, v2.2d}, [x0], #32
        subs            w3,  w3,  #4
        cmp             w3,  #4
        b.ge            1b
2:
        cmp             w3,  #0
        b.le            3f
        ldrsw           x4,  [x1], #4
        lsl             x4,  x4,  x2
        str             x4,  [x0], #8
        subs            w3,  w3,  #1
        b.gt            2b
3:
        ret
endfunc

.macro FLAC_DECORR_16 name, mode
function ff_flac_decorrelate_\name\()_16_neon, export=1
        ldr             x0,  [x0]               // out = out[0]
        ldp             x5,  x6,  [x1]          // in0 = in[0], in1 = in[1]
        dup             v4.4s, w4               // shift (32-bit for sshl)
        cmp             w3,  #4
        b.lt            2f
1:
        ld1             {v0.4s}, [x5], #16      // a
        ld1             {v1.4s}, [x6], #16      // b
.if \mode == 1                                  // ls: L=a, R=a-b
        sub             v2.4s, v0.4s, v1.4s
        sshl            v0.4s, v0.4s, v4.4s
        sshl            v2.4s, v2.4s, v4.4s
        xtn             v0.4h, v0.4s
        xtn             v1.4h, v2.4s
.elseif \mode == 2                              // rs: L=a+b, R=b
        add             v2.4s, v0.4s, v1.4s
        sshl            v2.4s, v2.4s, v4.4s
        sshl            v1.4s, v1.4s, v4.4s
        xtn             v0.4h, v2.4s
        xtn             v1.4h, v1.4s
.elseif \mode == 3                              // ms: a -= b>>1; L=a+b, R=a
        sshr            v2.4s, v1.4s, #1
        sub             v0.4s, v0.4s, v2.4s
        add             v2.4s, v0.4s, v1.4s
        sshl            v2.4s, v2.4s, v4.4s
        sshl            v0.4s, v0.4s, v4.4s
        xtn             v1.4h, v0.4s
        xtn             v0.4h, v2.4s
.else                                           // indep2: L=a, R=b
        sshl            v0.4s, v0.4s, v4.4s
        sshl            v1.4s, v1.4s, v4.4s
        xtn             v0.4h, v0.4s
        xtn             v1.4h, v1.4s
.endif
        st2             {v0.4h, v1.4h}, [x0], #16
        subs            w3,  w3,  #4
        cmp             w3,  #4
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

.macro FLAC_DECORR_32 name, mode
function ff_flac_decorrelate_\name\()_32_neon, export=1
        ldr             x0,  [x0]
        ldp             x5,  x6,  [x1]
        dup             v4.4s, w4
        cmp             w3,  #4
        b.lt            2f
1:
        ld1             {v0.4s}, [x5], #16
        ld1             {v1.4s}, [x6], #16
.if \mode == 1
        sub             v2.4s, v0.4s, v1.4s
        sshl            v0.4s, v0.4s, v4.4s
        sshl            v1.4s, v2.4s, v4.4s
.elseif \mode == 2
        add             v2.4s, v0.4s, v1.4s
        sshl            v0.4s, v2.4s, v4.4s
        sshl            v1.4s, v1.4s, v4.4s
.elseif \mode == 3
        sshr            v2.4s, v1.4s, #1
        sub             v0.4s, v0.4s, v2.4s
        add             v2.4s, v0.4s, v1.4s
        sshl            v1.4s, v0.4s, v4.4s
        sshl            v0.4s, v2.4s, v4.4s
.else
        sshl            v0.4s, v0.4s, v4.4s
        sshl            v1.4s, v1.4s, v4.4s
.endif
        st2             {v0.4s, v1.4s}, [x0], #32
        subs            w3,  w3,  #4
        cmp             w3,  #4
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
