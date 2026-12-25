/*
 * Copyright (c) 2026 Zhao Zhili <zhilizhao@tencent.com>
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

/* void ff_png_add_bytes_l2_neon(uint8_t *dst, const uint8_t *src1,
 *                               const uint8_t *src2, int w);
 * x0: dst
 * x1: src1
 * x2: src2
 * w3: w
 */
function ff_png_add_bytes_l2_neon, export=1
        bic             w4, w3, #63
        and             w3, w3, #63
        cbz             w4, 2f
1:
        // 64 bytes per loop iteration
        ldp             q0, q1, [x1]
        ldp             q2, q3, [x1, #32]
        subs            w4, w4, #64
        ldp             q4, q5, [x2]
        ldp             q6, q7, [x2, #32]
        add             x1, x1, #64
        add             v0.16b, v0.16b, v4.16b
        add             v1.16b, v1.16b, v5.16b
        add             x2, x2, #64
        add             v2.16b, v2.16b, v6.16b
        add             v3.16b, v3.16b, v7.16b
        st1             {v0.16b - v3.16b}, [x0], #64
        b.ne            1b
2:
        bic             w4, w3, #15
        and             w3, w3, #15
        cbz             w4, 4f
3:
        // 16 bytes per loop iteration
        ld1             {v0.16b}, [x1], #16
        ld1             {v4.16b}, [x2], #16
        subs            w4, w4, #16
        add             v0.16b, v0.16b, v4.16b
        st1             {v0.16b}, [x0], #16
        b.ne            3b
4:
        cbz             w3, 6f
5:
        ldrb            w5, [x1], #1
        ldrb            w6, [x2], #1
        subs            w3, w3, #1
        add             w5, w5, w6
        strb            w5, [x0], #1
        b.ne            5b
6:
        ret
endfunc

/* This is an iterative process where dst[n] depends on dst[n-bpp], so
 * add_paeth_prediction can only process bpp bytes each time.
 *
 * There are three state
 * 1. load: load data from memory
 * 2. shift: simple shift from previous iteration
 * 3. extract: extract data from registers which was loaded in state 1.
 *      Data is assembled by the caller.
 */
.macro add_paeth_prediction, bpp, state
        // load data from memory
.ifc \state,load
        ld1             {v18.16b, v19.16b, v20.16b}, [x2], x7
        ld1             {v21.16b, v22.16b, v23.16b}, [x1], x7
        mov             v1.8b, v18.8b                           // c = top[i - bpp]
        ext             v2.16b, v18.16b, v19.16b, #\bpp         // b = top[i]
        mov             v17.16b, v21.16b                        // src
.endif
        // simple shift from previous iteration
.ifc \state,shift
        mov             v1.8b, v2.8b
        ext             v2.16b, v2.16b, v2.16b, #(\bpp)
        ext             v17.16b, v17.16b, v17.16b, #(\bpp)
.endif
        // Only the first bpp bytes are useful.
        uabd            v4.8b, v2.8b, v1.8b         // pa = abs(b - c)
        uaddl           v7.8h, v1.8b, v1.8b         // 2 * c
        uabd            v3.8b, v0.8b, v1.8b         // pb = abs(a - c)
        uaddl           v5.8h, v0.8b, v2.8b         // a + b

        cmhs            v16.8b, v3.8b, v4.8b        // pb >= pa
        uabd            v5.8h, v5.8h, v7.8h
        umin            v6.8b, v4.8b, v3.8b         // min(pa, pb)
        uqxtn           v5.8b, v5.8h

        bsl             v16.8b, v0.8b, v2.8b        // pb >= pa ? a : b
        cmhs            v6.8b, v5.8b, v6.8b         // pc >= min(pa, pb)
        bsl             v6.8b, v16.8b, v1.8b        // pc >= min ? (a or b) : c

        add             v0.8b, v6.8b, v17.8b
.if \bpp == 3 || \bpp == 4
        str             s0, [x0], #\bpp
.else
        str             d0, [x0], #\bpp
.endif
.endm

/* void ff_png_add_paeth_prediction_neon(uint8_t *dst, const uint8_t *src,
 *                                       const uint8_t *top, int w, int bpp);
 * x0: dst
 * x1: src
 * x2: top
 * w3: w
 * w4: bpp
 */
function ff_png_add_paeth_prediction_neon, export=1
        cmp             w4, #3
        /* Load 48 bytes from memory in each loop.
         * The number of bytes processed in each loop is (48 - bpp)
         */
        mov             w7, #48
        /* Overwrite 1 byte in SIMD when bpp = 3, and 2 bytes when bpp = 6.
         * Let w5 = (w - 2) / (48 -bpp) * (48 -bpp), then fix the overwrite
         * in loop tail.
         */
        sub             w5, w3, #2
        sub             w7, w7, w4              // (48 - bpp)
        udiv            w5, w5, w7
        neg             w6, w4                  // -bpp
        sub             x2, x2, w4, uxtw        // top - bpp
        mul             w5, w5, w7              // w5 = (w - 2) / (48 - bpp) * (48 - bpp)
        sub             w3, w3, w5
        cbz             w5, 2f

        ldr             d0, [x0, w6, sxtw]

        b.gt            40f
30:     // bpp = 3
        // 15 bytes
        add_paeth_prediction 3, state=load
        subs            w5, w5, w7
.rept   4
        add_paeth_prediction 3, state=shift
.endr
        // 15 + 15 = 30 bytes
        ext             v1.16b, v18.16b, v19.16b, #15
        ext             v2.16b, v19.16b, v20.16b, #2
        ext             v17.16b, v21.16b, v22.16b, #15
        add_paeth_prediction 3, state=extract
.rept   4
        add_paeth_prediction 3, state=shift
.endr
        // 30 + 15 = 45 bytes
        ext             v1.16b, v19.16b, v20.16b, #14
        ext             v2.16b, v20.16b, v20.16b, #1
        ext             v17.16b, v22.16b, v23.16b, #14
        add_paeth_prediction 3, state=extract
.rept   4
        add_paeth_prediction 3, state=shift
.endr
        b.ne            30b
        b               2f

40:     // check bpp = 4
        cmp             w4, #4
        b.gt            60f
        // 44 bytes per loop
41:
        // 16 bytes
        add_paeth_prediction 4, state=load
        subs            w5, w5, w7
.rept   3
        add_paeth_prediction 4, state=shift
.endr
        // 16 + 16 = 32 bytes
        mov             v1.8b, v19.8b
        ext             v2.16b, v19.16b, v20.16b, #4
        mov             v17.16b, v22.16b
        add_paeth_prediction 4, state=extract
.rept   3
        add_paeth_prediction 4, state=shift
.endr
        // 32 + 12 bytes
        mov             v1.8b, v20.8b
        ext             v2.16b, v20.16b, v20.16b, #4
        mov             v17.16b, v23.16b
        add_paeth_prediction 4, state=extract
.rept   2
        add_paeth_prediction 4, state=shift
.endr
        b.ne            41b
        b               2f

60:     // check bpp = 6
        cmp             w4, #6
        b.gt            80f
61:
        // process 12 bytes
        add_paeth_prediction 6, state=load
        add_paeth_prediction 6, state=shift
        subs            w5, w5, w7

        // 12 + 12 = 24 bytes
        ext             v1.16b, v18.16b, v19.16b, #12
        ext             v2.16b, v19.16b, v20.16b, #2
        ext             v17.16b, v21.16b, v22.16b, #12
        add_paeth_prediction 6, state=extract
        add_paeth_prediction 6, state=shift
        // 24 + 12 = 36 bytes
        ext             v1.16b, v19.16b, v20.16b, #8
        ext             v2.16b, v19.16b, v20.16b, #14
        ext             v17.16b, v22.16b, v23.16b, #8
        add_paeth_prediction 6, state=extract
        add_paeth_prediction 6, state=shift
        // 36 + 6 = 42 bytes
        ext             v1.16b, v20.16b, v20.16b, #4
        ext             v2.16b, v20.16b, v20.16b, #10
        ext             v17.16b, v23.16b, v23.16b, #4
        add_paeth_prediction 6, state=extract

        b.ne            61b
        b               2f

80:     // 40 bytes per loop
        // 16 bytes
        add_paeth_prediction 8, state=load
        add_paeth_prediction 8, state=shift
        subs            w5, w5, w7

        // 16 + 16 = 32 bytes
        mov             v1.8b, v19.8b
        ext             v2.16b, v19.16b, v20.16b, #8
        mov             v17.16b, v22.16b
        add_paeth_prediction 8, state=extract
        add_paeth_prediction 8, state=shift

        // 32 + 8 = 40 bytes
        mov             v1.8b, v20.8b
        ext             v2.16b, v20.16b, v20.16b, #8
        mov             v17.8b, v23.8b
        add_paeth_prediction 8, state=extract

        b.ne            80b
2:
        cbz             w3, 8f
3:
        ldrb            w7, [x0, w6, sxtw]          // a = dst[i - bpp]
        ldrb            w8, [x2, w4, uxtw]          // b = top[i]
        ldrb            w9, [x2], #1                // c = top[i - bpp]

        sub             w10, w8, w9                 // p = b - c
        sub             w11, w7, w9                 // a - c

        cmp             w10, #0
        cneg            w12, w10, lt                // pa = abs(b - c)
        cmp             w11, #0
        add             w14, w10, w11
        cneg            w13, w11, lt                // pb = abs(a - c)
        cmp             w14, #0
        cneg            w14, w14, lt                // pc = abs(a + b - 2*c)

        ldrb            w16, [x1], #1

        cmp             w13, w14                    // pb vs pc
        csel            w15, w8, w9, le             // w15 = (pb <= pc) ? b : c
        cmp             w12, w13                    // pa vs pb
        ccmp            w12, w14, #2, le            // if pa <= pb, check pa vs pc
        csel            w15, w7, w15, le            // p = (pa <= pb && pa <= pc) ? a : w15

        subs            w3, w3, #1
        add             w15, w15, w16
        strb            w15, [x0], #1
        b.ne            3b
8:
        ret
endfunc

const png_sub_bcast_tbl, align=4
        // bpp=3: replicate bytes [9, 10, 11] across 12 bytes
        .byte           9, 10, 11,  9, 10, 11,  9, 10, 11,  9, 10, 11, 0x80, 0x80, 0x80, 0x80
        // bpp=6: replicate bytes [6..11] across 12 bytes
        .byte           6,  7,  8,  9, 10, 11,  6,  7,  8,  9, 10, 11, 0x80, 0x80, 0x80, 0x80
endconst

/* void ff_png_add_sub_prediction_neon(uint8_t *dst, const uint8_t *src,
 *                                     int w, int bpp);
 * x0: dst, x1: src, w2: w, w3: bpp
 */
function ff_png_add_sub_prediction_neon, export=1
        mov             x4, x0                      // orig_dst
        movi            v0.16b, #0                  // zero
        movi            v2.16b, #0                  // carry = 0

        cmp             w3, #4
        b.eq            40f
        cmp             w3, #8
        b.eq            80f
        cmp             w3, #3
        b.eq            30f
        cmp             w3, #6
        b.eq            60f
        cmp             w3, #1
        b.eq            10f
        cmp             w3, #2
        b.eq            20f
        b               90f

10:     // bpp == 1: 32B/iter parallel Kogge-Stone
        cmp             w2, #32
        b.lt            90f
11:
        ldp             q3, q4, [x1], #32
        ext             v5.16b, v0.16b, v3.16b, #15
        ext             v6.16b, v0.16b, v4.16b, #15
        add             v3.16b, v3.16b, v5.16b
        add             v4.16b, v4.16b, v6.16b
        ext             v5.16b, v0.16b, v3.16b, #14
        ext             v6.16b, v0.16b, v4.16b, #14
        add             v3.16b, v3.16b, v5.16b
        add             v4.16b, v4.16b, v6.16b
        ext             v5.16b, v0.16b, v3.16b, #12
        ext             v6.16b, v0.16b, v4.16b, #12
        add             v3.16b, v3.16b, v5.16b
        add             v4.16b, v4.16b, v6.16b
        ext             v5.16b, v0.16b, v3.16b, #8
        ext             v6.16b, v0.16b, v4.16b, #8
        add             v3.16b, v3.16b, v5.16b
        add             v4.16b, v4.16b, v6.16b
        dup             v5.16b, v3.b[15]
        dup             v6.16b, v4.b[15]
        add             v4.16b, v4.16b, v5.16b
        add             v7.16b, v5.16b, v6.16b
        add             v3.16b, v3.16b, v2.16b
        add             v4.16b, v4.16b, v2.16b
        add             v2.16b, v2.16b, v7.16b
        stp             q3, q4, [x0], #32
        sub             w2, w2, #32
        cmp             w2, #32
        b.ge            11b
        b               90f

20:     // bpp == 2: 32B/iter parallel Kogge-Stone
        cmp             w2, #32
        b.lt            90f
21:
        ldp             q3, q4, [x1], #32
        ext             v5.16b, v0.16b, v3.16b, #14
        ext             v6.16b, v0.16b, v4.16b, #14
        add             v3.16b, v3.16b, v5.16b
        add             v4.16b, v4.16b, v6.16b
        ext             v5.16b, v0.16b, v3.16b, #12
        ext             v6.16b, v0.16b, v4.16b, #12
        add             v3.16b, v3.16b, v5.16b
        add             v4.16b, v4.16b, v6.16b
        ext             v5.16b, v0.16b, v3.16b, #8
        ext             v6.16b, v0.16b, v4.16b, #8
        add             v3.16b, v3.16b, v5.16b
        add             v4.16b, v4.16b, v6.16b
        dup             v5.8h,  v3.h[7]
        dup             v6.8h,  v4.h[7]
        add             v4.16b, v4.16b, v5.16b
        add             v7.16b, v5.16b, v6.16b
        add             v3.16b, v3.16b, v2.16b
        add             v4.16b, v4.16b, v2.16b
        add             v2.16b, v2.16b, v7.16b
        stp             q3, q4, [x0], #32
        sub             w2, w2, #32
        cmp             w2, #32
        b.ge            21b
        b               90f

30:     // bpp == 3: 24B/iter (w >= 28 for zero overread on 16B loads at [x1], [x1+12])
        cmp             w2, #28
        b.lt            90f
        movrel          x5, png_sub_bcast_tbl
        ldr             q1, [x5]
31:
        ldr             q3, [x1]
        ldr             q4, [x1, #12]
        add             x1, x1, #24
        ext             v5.16b, v0.16b, v3.16b, #13
        ext             v6.16b, v0.16b, v4.16b, #13
        add             v3.16b, v3.16b, v5.16b
        add             v4.16b, v4.16b, v6.16b
        ext             v5.16b, v0.16b, v3.16b, #10
        ext             v6.16b, v0.16b, v4.16b, #10
        add             v3.16b, v3.16b, v5.16b
        add             v4.16b, v4.16b, v6.16b
        tbl             v5.16b, {v3.16b}, v1.16b
        tbl             v6.16b, {v4.16b}, v1.16b
        add             v4.16b, v4.16b, v5.16b
        add             v7.16b, v5.16b, v6.16b
        add             v3.16b, v3.16b, v2.16b
        add             v4.16b, v4.16b, v2.16b
        add             v2.16b, v2.16b, v7.16b
        ins             v3.s[3], v4.s[0]            // bytes 0..15
        ext             v16.16b, v4.16b, v4.16b, #4 // bytes 16..23
        str             q3, [x0]
        str             d16, [x0, #16]
        add             x0, x0, #24
        sub             w2, w2, #24
        cmp             w2, #28
        b.ge            31b
        b               90f

40:     // bpp == 4: 32B/iter parallel Kogge-Stone
        cmp             w2, #32
        b.lt            90f
41:
        ldp             q3, q4, [x1], #32
        ext             v5.16b, v0.16b, v3.16b, #12
        ext             v6.16b, v0.16b, v4.16b, #12
        add             v3.16b, v3.16b, v5.16b
        add             v4.16b, v4.16b, v6.16b
        ext             v5.16b, v0.16b, v3.16b, #8
        ext             v6.16b, v0.16b, v4.16b, #8
        add             v3.16b, v3.16b, v5.16b
        add             v4.16b, v4.16b, v6.16b
        dup             v5.4s,  v3.s[3]
        dup             v6.4s,  v4.s[3]
        add             v4.16b, v4.16b, v5.16b
        add             v7.16b, v5.16b, v6.16b
        add             v3.16b, v3.16b, v2.16b
        add             v4.16b, v4.16b, v2.16b
        add             v2.16b, v2.16b, v7.16b
        stp             q3, q4, [x0], #32
        sub             w2, w2, #32
        cmp             w2, #32
        b.ge            41b
        b               90f

60:     // bpp == 6: 24B/iter (w >= 28 for zero overread)
        cmp             w2, #28
        b.lt            90f
        movrel          x5, png_sub_bcast_tbl, 16
        ldr             q1, [x5]
61:
        ldr             q3, [x1]
        ldr             q4, [x1, #12]
        add             x1, x1, #24
        ext             v5.16b, v0.16b, v3.16b, #10
        ext             v6.16b, v0.16b, v4.16b, #10
        add             v3.16b, v3.16b, v5.16b
        add             v4.16b, v4.16b, v6.16b
        tbl             v5.16b, {v3.16b}, v1.16b
        tbl             v6.16b, {v4.16b}, v1.16b
        add             v4.16b, v4.16b, v5.16b
        add             v7.16b, v5.16b, v6.16b
        add             v3.16b, v3.16b, v2.16b
        add             v4.16b, v4.16b, v2.16b
        add             v2.16b, v2.16b, v7.16b
        ins             v3.s[3], v4.s[0]
        ext             v16.16b, v4.16b, v4.16b, #4
        str             q3, [x0]
        str             d16, [x0, #16]
        add             x0, x0, #24
        sub             w2, w2, #24
        cmp             w2, #28
        b.ge            61b
        b               90f

80:     // bpp == 8: 32B/iter parallel Kogge-Stone
        cmp             w2, #32
        b.lt            90f
81:
        ldp             q3, q4, [x1], #32
        ext             v5.16b, v0.16b, v3.16b, #8
        ext             v6.16b, v0.16b, v4.16b, #8
        add             v3.16b, v3.16b, v5.16b
        add             v4.16b, v4.16b, v6.16b
        dup             v5.2d,  v3.d[1]
        dup             v6.2d,  v4.d[1]
        add             v4.16b, v4.16b, v5.16b
        add             v7.16b, v5.16b, v6.16b
        add             v3.16b, v3.16b, v2.16b
        add             v4.16b, v4.16b, v2.16b
        add             v2.16b, v2.16b, v7.16b
        stp             q3, q4, [x0], #32
        sub             w2, w2, #32
        cmp             w2, #32
        b.ge            81b

90:     // Scalar tail (handles initial bytes if dst - orig_dst < bpp)
        cmp             w2, #0
        b.le            99f
        sub             x5, x0, x4                  // bytes written so far
        cmp             x5, w3, uxtw
        b.ge            92f
        sub             w5, w3, w5                  // remaining initial bytes
        cmp             w5, w2
        csel            w5, w2, w5, gt
        sub             w2, w2, w5
91:
        ldrb            w6, [x1], #1
        strb            w6, [x0], #1
        subs            w5, w5, #1
        b.ne            91b
        cbz             w2, 99f
92:
        neg             w6, w3
        sxtw            x6, w6                      // -bpp
93:
        ldrb            w7, [x0, x6]
        ldrb            w8, [x1], #1
        add             w7, w7, w8
        strb            w7, [x0], #1
        subs            w2, w2, #1
        b.ne            93b
99:
        ret
endfunc

/* void ff_png_add_avg_prediction_neon(uint8_t *dst, const uint8_t *src,
 *                                     const uint8_t *top, int w, int bpp);
 * x0: dst, x1: src, x2: top, w3: w, w4: bpp
 * 100% dst == top aliasing safe (all loads for a chunk complete before stores)!
 */
function ff_png_add_avg_prediction_neon, export=1
        mov             x5, x0                      // orig_dst

        cmp             w4, #4
        b.eq            40f
        cmp             w4, #8
        b.eq            80f
        cmp             w4, #3
        b.eq            30f
        cmp             w4, #6
        b.eq            60f
        cmp             w4, #1
        b.eq            10f
        cmp             w4, #2
        b.eq            20f
        b               90f

10:     // bpp == 1: direct ldrb/strb, 2-cycle/byte ubfx(r + (t + 2*s), 1, 8), 4B/iter
        cmp             w3, #4
        b.lt            90f
        mov             w9, #0
11:
        ldrb            w6,  [x2, #0]
        ldrb            w7,  [x1, #0]
        ldrb            w8,  [x2, #1]
        ldrb            w12, [x1, #1]
        ldrb            w13, [x2, #2]
        ldrb            w14, [x1, #2]
        ldrb            w15, [x2, #3]
        ldrb            w16, [x1, #3]
        add             x2,  x2,  #4
        add             x1,  x1,  #4
        add             w6,  w6,  w7,  lsl #1
        add             w8,  w8,  w12, lsl #1
        add             w13, w13, w14, lsl #1
        add             w15, w15, w16, lsl #1
        add             w9,  w9,  w6
        ubfx            w9,  w9,  #1, #8
        strb            w9,  [x0, #0]
        add             w9,  w9,  w8
        ubfx            w9,  w9,  #1, #8
        strb            w9,  [x0, #1]
        add             w9,  w9,  w13
        ubfx            w9,  w9,  #1, #8
        strb            w9,  [x0, #2]
        add             w9,  w9,  w15
        ubfx            w9,  w9,  #1, #8
        strb            w9,  [x0, #3]
        add             x0,  x0,  #4
        sub             w3,  w3,  #4
        cmp             w3,  #4
        b.ge            11b
        b               90f

20:     // bpp == 2: direct ldrb/strb, 2 independent 2-cycle chains, 4B/iter
        cmp             w3, #4
        b.lt            90f
        mov             w9,  #0
        mov             w10, #0
21:
        ldrb            w6,  [x2, #0]
        ldrb            w7,  [x1, #0]
        ldrb            w8,  [x2, #1]
        ldrb            w12, [x1, #1]
        ldrb            w13, [x2, #2]
        ldrb            w14, [x1, #2]
        ldrb            w15, [x2, #3]
        ldrb            w16, [x1, #3]
        add             x2,  x2,  #4
        add             x1,  x1,  #4
        add             w6,  w6,  w7,  lsl #1
        add             w8,  w8,  w12, lsl #1
        add             w13, w13, w14, lsl #1
        add             w15, w15, w16, lsl #1
        add             w9,  w9,  w6
        add             w10, w10, w8
        ubfx            w9,  w9,  #1, #8
        ubfx            w10, w10, #1, #8
        strb            w9,  [x0, #0]
        strb            w10, [x0, #1]
        add             w9,  w9,  w13
        add             w10, w10, w15
        ubfx            w9,  w9,  #1, #8
        ubfx            w10, w10, #1, #8
        strb            w9,  [x0, #2]
        strb            w10, [x0, #3]
        add             x0,  x0,  #4
        sub             w3,  w3,  #4
        cmp             w3,  #4
        b.ge            21b
        b               90f

30:     // bpp == 3: 3 independent 2-cycle chains, 6B (2 pixels)/iter
        cmp             w3, #6
        b.lt            90f
        mov             w9,  #0
        mov             w10, #0
        mov             w11, #0
31:
        ldrb            w6,  [x2, #0]
        ldrb            w7,  [x1, #0]
        ldrb            w8,  [x2, #1]
        ldrb            w12, [x1, #1]
        ldrb            w13, [x2, #2]
        ldrb            w14, [x1, #2]
        add             w6,  w6,  w7,  lsl #1
        add             w8,  w8,  w12, lsl #1
        add             w13, w13, w14, lsl #1
        add             w9,  w9,  w6
        add             w10, w10, w8
        add             w11, w11, w13
        ubfx            w9,  w9,  #1, #8
        ubfx            w10, w10, #1, #8
        ubfx            w11, w11, #1, #8
        ldrb            w6,  [x2, #3]
        ldrb            w7,  [x1, #3]
        ldrb            w8,  [x2, #4]
        ldrb            w12, [x1, #4]
        ldrb            w13, [x2, #5]
        ldrb            w14, [x1, #5]
        add             x2,  x2,  #6
        add             x1,  x1,  #6
        strb            w9,  [x0, #0]
        strb            w10, [x0, #1]
        strb            w11, [x0, #2]
        add             w6,  w6,  w7,  lsl #1
        add             w8,  w8,  w12, lsl #1
        add             w13, w13, w14, lsl #1
        add             w9,  w9,  w6
        add             w10, w10, w8
        add             w11, w11, w13
        ubfx            w9,  w9,  #1, #8
        ubfx            w10, w10, #1, #8
        ubfx            w11, w11, #1, #8
        strb            w9,  [x0, #3]
        strb            w10, [x0, #4]
        strb            w11, [x0, #5]
        add             x0,  x0,  #6
        sub             w3,  w3,  #6
        cmp             w3,  #6
        b.ge            31b
        b               90f

40:     // bpp == 4: direct ldrb/strb, 4 independent 2-cycle chains, 8B (2 pixels)/iter
        cmp             w3, #8
        b.lt            90f
        mov             w9,  #0
        mov             w10, #0
        mov             w11, #0
        mov             w12, #0
41:
        // Pixel 0: load all 4 top & src bytes BEFORE storing (dst == top safe!)
        ldrb            w6,  [x2, #0]
        ldrb            w7,  [x1, #0]
        ldrb            w8,  [x2, #1]
        ldrb            w13, [x1, #1]
        ldrb            w14, [x2, #2]
        ldrb            w15, [x1, #2]
        ldrb            w16, [x2, #3]
        ldrb            w17, [x1, #3]
        add             w6,  w6,  w7,  lsl #1
        add             w8,  w8,  w13, lsl #1
        add             w14, w14, w15, lsl #1
        add             w16, w16, w17, lsl #1
        add             w9,  w9,  w6
        add             w10, w10, w8
        add             w11, w11, w14
        add             w12, w12, w16
        ubfx            w9,  w9,  #1, #8
        ubfx            w10, w10, #1, #8
        ubfx            w11, w11, #1, #8
        ubfx            w12, w12, #1, #8
        strb            w9,  [x0, #0]
        strb            w10, [x0, #1]
        strb            w11, [x0, #2]
        strb            w12, [x0, #3]
        // Pixel 1
        ldrb            w6,  [x2, #4]
        ldrb            w7,  [x1, #4]
        ldrb            w8,  [x2, #5]
        ldrb            w13, [x1, #5]
        ldrb            w14, [x2, #6]
        ldrb            w15, [x1, #6]
        ldrb            w16, [x2, #7]
        ldrb            w17, [x1, #7]
        add             x2,  x2,  #8
        add             x1,  x1,  #8
        add             w6,  w6,  w7,  lsl #1
        add             w8,  w8,  w13, lsl #1
        add             w14, w14, w15, lsl #1
        add             w16, w16, w17, lsl #1
        add             w9,  w9,  w6
        add             w10, w10, w8
        add             w11, w11, w14
        add             w12, w12, w16
        ubfx            w9,  w9,  #1, #8
        ubfx            w10, w10, #1, #8
        ubfx            w11, w11, #1, #8
        ubfx            w12, w12, #1, #8
        strb            w9,  [x0, #4]
        strb            w10, [x0, #5]
        strb            w11, [x0, #6]
        strb            w12, [x0, #7]
        add             x0,  x0,  #8
        sub             w3,  w3,  #8
        cmp             w3,  #8
        b.ge            41b
        b               90f

60:     // bpp == 6: native 8-bit NEON uhadd+add, 12B/iter (w >= 16 for zero overread)
        cmp             w3, #16
        b.lt            90f
        movi            v0.8b, #0
61:
        ldr             q1, [x2]
        ldr             q2, [x1]
        add             x2, x2, #12
        add             x1, x1, #12
        ext             v3.16b, v1.16b, v1.16b, #6
        ext             v4.16b, v2.16b, v2.16b, #6
        uhadd           v5.8b, v0.8b, v1.8b
        add             v5.8b, v5.8b, v2.8b
        uhadd           v0.8b, v5.8b, v3.8b
        add             v0.8b, v0.8b, v4.8b
        add             x6, x0, #10
        str             d5, [x0]
        stur            s0, [x0, #6]
        st1             {v0.h}[2], [x6]
        add             x0, x0, #12
        sub             w3, w3, #12
        cmp             w3, #16
        b.ge            61b
        b               90f

80:     // bpp == 8: native 8-bit NEON uhadd+add, 16B/iter
        cmp             w3, #16
        b.lt            90f
        movi            v0.8b, #0
81:
        ldr             q1, [x2], #16
        ldr             q2, [x1], #16
        ext             v3.16b, v1.16b, v1.16b, #8
        ext             v4.16b, v2.16b, v2.16b, #8
        uhadd           v5.8b, v0.8b, v1.8b
        add             v5.8b, v5.8b, v2.8b
        uhadd           v0.8b, v5.8b, v3.8b
        add             v0.8b, v0.8b, v4.8b
        ins             v5.d[1], v0.d[0]
        str             q5, [x0], #16
        sub             w3, w3, #16
        cmp             w3, #16
        b.ge            81b

90:     // Scalar tail (dst == top safe!)
        cmp             w3, #0
        b.le            99f
        sub             x6, x0, x5
        cmp             x6, w4, uxtw
        b.ge            92f
        sub             w6, w4, w6
        cmp             w6, w3
        csel            w6, w3, w6, gt
        sub             w3, w3, w6
91:
        ldrb            w7, [x2], #1
        ldrb            w8, [x1], #1
        add             w8, w8, w7, lsr #1
        strb            w8, [x0], #1
        subs            w6, w6, #1
        b.ne            91b
        cbz             w3, 99f
92:
        neg             w6, w4
        sxtw            x6, w6                      // -bpp
93:
        ldrb            w7, [x0, x6]
        ldrb            w8, [x2], #1
        ldrb            w9, [x1], #1
        add             w7, w7, w8
        add             w9, w9, w7, lsr #1
        strb            w9, [x0], #1
        subs            w3, w3, #1
        b.ne            93b
99:
        ret
endfunc

/* Sliding-window 64B/iter sub_avg_prediction: loads src ONCE + ext (33% fewer loads!) */
.macro sub_avg_loop64 bpp
        ldr             q20, [x5]                   // src[-bpp .. 15-bpp] (in bounds since w>=64)
        ext             v20.16b, v20.16b, v20.16b, #\bpp // move src[-bpp..-1] to bytes [16-bpp..15]
100\bpp:
        ldp             q16, q17, [x1]
        ldp             q18, q19, [x1, #32]
        ldp             q4,  q5,  [x2]
        ldp             q6,  q7,  [x2, #32]
        add             x1,  x1,  #64
        add             x2,  x2,  #64
        add             x5,  x5,  #64
        ext             v0.16b, v20.16b, v16.16b, #(16 - \bpp)
        ext             v1.16b, v16.16b, v17.16b, #(16 - \bpp)
        ext             v2.16b, v17.16b, v18.16b, #(16 - \bpp)
        ext             v3.16b, v18.16b, v19.16b, #(16 - \bpp)
        mov             v20.16b, v19.16b
        uhadd           v0.16b, v0.16b, v4.16b
        uhadd           v1.16b, v1.16b, v5.16b
        uhadd           v2.16b, v2.16b, v6.16b
        uhadd           v3.16b, v3.16b, v7.16b
        sub             v0.16b, v16.16b, v0.16b
        sub             v1.16b, v17.16b, v1.16b
        sub             v2.16b, v18.16b, v2.16b
        sub             v3.16b, v19.16b, v3.16b
        stp             q0,  q1,  [x0]
        stp             q2,  q3,  [x0, #32]
        add             x0,  x0,  #64
        sub             w3,  w3,  #64
        cmp             w3,  #64
        b.ge            100\bpp\()b
        b               2f
.endm

/* void ff_png_sub_avg_prediction_neon(uint8_t *dst, const uint8_t *src,
 *                                     const uint8_t *top, int w, int bpp);
 * x0: dst, x1: src, x2: top, w3: w, w4: bpp
 */
function ff_png_sub_avg_prediction_neon, export=1
        sub             x5, x1, w4, uxtw            // src - bpp
        cmp             w3, #64
        b.lt            2f
        cmp             w4, #4
        b.eq            14f
        cmp             w4, #3
        b.eq            13f
        cmp             w4, #8
        b.eq            18f
        cmp             w4, #6
        b.eq            16f
        cmp             w4, #1
        b.eq            11f
        cmp             w4, #2
        b.eq            12f
1:      // Generic fallback 64B/iter
        ldp             q0,  q1,  [x5]
        ldp             q2,  q3,  [x5, #32]
        ldp             q4,  q5,  [x2]
        ldp             q6,  q7,  [x2, #32]
        ldp             q16, q17, [x1]
        ldp             q18, q19, [x1, #32]
        add             x5,  x5,  #64
        add             x2,  x2,  #64
        add             x1,  x1,  #64
        uhadd           v0.16b, v0.16b, v4.16b
        uhadd           v1.16b, v1.16b, v5.16b
        uhadd           v2.16b, v2.16b, v6.16b
        uhadd           v3.16b, v3.16b, v7.16b
        sub             v0.16b, v16.16b, v0.16b
        sub             v1.16b, v17.16b, v1.16b
        sub             v2.16b, v18.16b, v2.16b
        sub             v3.16b, v19.16b, v3.16b
        stp             q0,  q1,  [x0]
        stp             q2,  q3,  [x0, #32]
        add             x0,  x0,  #64
        sub             w3,  w3,  #64
        cmp             w3,  #64
        b.ge            1b
        b               2f
11:     sub_avg_loop64  1
12:     sub_avg_loop64  2
13:     sub_avg_loop64  3
14:     sub_avg_loop64  4
16:     sub_avg_loop64  6
18:     sub_avg_loop64  8
2:
        cmp             w3, #16
        b.lt            4f
3:
        ldr             q0, [x5], #16
        ldr             q4, [x2], #16
        ldr             q16, [x1], #16
        uhadd           v0.16b, v0.16b, v4.16b
        sub             v0.16b, v16.16b, v0.16b
        str             q0, [x0], #16
        sub             w3, w3, #16
        cmp             w3, #16
        b.ge            3b
4:
        cmp             w3, #0
        b.le            6f
5:
        ldrb            w6, [x5], #1
        ldrb            w7, [x2], #1
        ldrb            w8, [x1], #1
        add             w6, w6, w7
        sub             w8, w8, w6, lsr #1
        strb            w8, [x0], #1
        subs            w3, w3, #1
        b.ne            5b
6:
        ret
endfunc

/* Helper macro: 16-byte Paeth predictor (dst = src - Paeth(a, b, c)) */
.macro sub_paeth_16 a, b, c, src, pa, pb, pcl, pch, t0, t1
        uabd            \pa\().16b, \b\().16b, \c\().16b    // pa = |b - c|
        uabd            \pb\().16b, \a\().16b, \c\().16b    // pb = |a - c|
        uaddl           \pcl\().8h, \a\().8b,  \b\().8b     // a + b (lo)
        uaddl2          \pch\().8h, \a\().16b, \b\().16b    // a + b (hi)
        uaddl           \t0\().8h,  \c\().8b,  \c\().8b     // 2c (lo)
        uaddl2          \t1\().8h,  \c\().16b, \c\().16b    // 2c (hi)
        uabd            \pcl\().8h, \pcl\().8h, \t0\().8h   // pc (lo)
        uabd            \pch\().8h, \pch\().8h, \t1\().8h   // pc (hi)
        cmhs            \t0\().16b, \pb\().16b, \pa\().16b  // pa <= pb
        umin            \t1\().16b, \pa\().16b, \pb\().16b  // min(pa, pb)
        uqxtn           \pcl\().8b, \pcl\().8h
        uqxtn2          \pcl\().16b, \pch\().8h             // sat8(pc)
        bsl             \t0\().16b, \a\().16b,  \b\().16b   // (pa <= pb) ? a : b
        cmhs            \t1\().16b, \pcl\().16b, \t1\().16b // min(pa, pb) <= pc
        bsl             \t1\().16b, \t0\().16b, \c\().16b   // p
        sub             \src\().16b, \src\().16b, \t1\().16b
.endm

/* void ff_png_sub_paeth_prediction_neon(uint8_t *dst, const uint8_t *src,
 *                                       const uint8_t *top, int w, int bpp);
 * x0: dst, x1: src, x2: top, w3: w, w4: bpp
 */
function ff_png_sub_paeth_prediction_neon, export=1
        sub             x5, x1, w4, uxtw            // src - bpp
        sub             x6, x2, w4, uxtw            // top - bpp
        cmp             w3, #32
        b.lt            2f
1:
        ldp             q0,  q16, [x5], #32         // a0, a1
        ldp             q1,  q17, [x2], #32         // b0, b1
        ldp             q2,  q18, [x6], #32         // c0, c1
        ldp             q3,  q19, [x1], #32         // s0, s1
        sub_paeth_16    v0,  v1,  v2,  v3,  v4,  v5,  v6,  v7,  v20, v21
        sub_paeth_16    v16, v17, v18, v19, v22, v23, v24, v25, v26, v27
        stp             q3,  q19, [x0], #32
        sub             w3,  w3,  #32
        cmp             w3,  #32
        b.ge            1b
2:
        cmp             w3, #16
        b.lt            4f
        ldr             q0, [x5], #16
        ldr             q1, [x2], #16
        ldr             q2, [x6], #16
        ldr             q3, [x1], #16
        sub_paeth_16    v0, v1, v2, v3, v4, v5, v6, v7, v20, v21
        str             q3, [x0], #16
        sub             w3, w3, #16
4:
        cmp             w3, #0
        b.le            6f
5:
        ldrb            w7,  [x5], #1               // a
        ldrb            w8,  [x2], #1               // b
        ldrb            w9,  [x6], #1               // c
        sub             w10, w8,  w9                // b - c
        sub             w11, w7,  w9                // a - c
        add             w14, w10, w11               // a + b - 2c
        cmp             w10, #0
        cneg            w12, w10, lt                // pa
        cmp             w11, #0
        cneg            w13, w11, lt                // pb
        cmp             w14, #0
        cneg            w14, w14, lt                // pc
        ldrb            w16, [x1], #1
        cmp             w13, w14
        csel            w15, w8,  w9,  le
        cmp             w12, w13
        ccmp            w12, w14, #2, le
        csel            w15, w7,  w15, le
        sub             w16, w16, w15
        strb            w16, [x0], #1
        subs            w3,  w3,  #1
        b.ne            5b
6:
        ret
endfunc

/* int ff_png_filter_cost_neon(const uint8_t *buf, int len);
 * Exact sum of abs((int8_t)buf[i]) including abs(-128) == 128!
 * 128B/iter with 8 independent 16-bit accumulators (zero RMW stall!).
 * x0: buf, w1: len
 */
function ff_png_filter_cost_neon, export=1
        movi            v24.4s, #0                  // 32-bit total accumulator
        cmp             w1, #128
        b.lt            3f
1:      // Outer chunk: up to 255 * 128 = 32640B (255 uadalp per 16-bit acc <= 65280 < 65535!)
        mov             w2, #255
        lsr             w3, w1, #7                  // total 128B blocks left
        cmp             w3, w2
        csel            w2, w3, w2, lt
        sub             w1, w1, w2, lsl #7
        movi            v16.8h, #0
        movi            v17.8h, #0
        movi            v18.8h, #0
        movi            v19.8h, #0
        movi            v20.8h, #0
        movi            v21.8h, #0
        movi            v22.8h, #0
        movi            v23.8h, #0
2:
        ldp             q0, q1, [x0]
        ldp             q2, q3, [x0, #32]
        ldp             q4, q5, [x0, #64]
        ldp             q6, q7, [x0, #96]
        add             x0, x0, #128
        abs             v0.16b, v0.16b              // uint8 in [0..128], abs(-128)=128u!
        abs             v1.16b, v1.16b
        abs             v2.16b, v2.16b
        abs             v3.16b, v3.16b
        abs             v4.16b, v4.16b
        abs             v5.16b, v5.16b
        abs             v6.16b, v6.16b
        abs             v7.16b, v7.16b
        uadalp          v16.8h, v0.16b
        uadalp          v17.8h, v1.16b
        uadalp          v18.8h, v2.16b
        uadalp          v19.8h, v3.16b
        uadalp          v20.8h, v4.16b
        uadalp          v21.8h, v5.16b
        uadalp          v22.8h, v6.16b
        uadalp          v23.8h, v7.16b
        subs            w2, w2, #1
        b.ne            2b
        uadalp          v24.4s, v16.8h
        uadalp          v24.4s, v17.8h
        uadalp          v24.4s, v18.8h
        uadalp          v24.4s, v19.8h
        uadalp          v24.4s, v20.8h
        uadalp          v24.4s, v21.8h
        uadalp          v24.4s, v22.8h
        uadalp          v24.4s, v23.8h
        cmp             w1, #128
        b.ge            1b
3:
        cmp             w1, #16
        b.lt            5f
4:
        ldr             q0, [x0], #16
        abs             v0.16b, v0.16b
        uaddlp          v1.8h,  v0.16b
        uadalp          v24.4s, v1.8h
        sub             w1, w1, #16
        cmp             w1, #16
        b.ge            4b
5:
        addv            s24, v24.4s
        fmov            w3, s24
        cmp             w1, #0
        b.le            7f
6:
        ldrsb           w2, [x0], #1
        cmp             w2, #0
        cneg            w2, w2, lt
        add             w3, w3, w2
        subs            w1, w1, #1
        b.ne            6b
7:
        mov             w0, w3
        ret
endfunc

/* Scalar prologue + scalar tail helpers for eval_mixed_costs */
.macro eval_mixed_prologue
        mov             w5, #0                      // c0 (NONE)
        mov             w6, #1                      // c1 (SUB)
        mov             w7, #2                      // c2 (UP)
        mov             w8, #3                      // c3 (AVG)
        mov             w9, #4                      // c4 (PAETH)
        cmp             w2, #0
        b.le            99f
        cmp             w2, w3
        csel            w10, w2, w3, lt             // first = min(w, bpp)
        sub             w2, w2, w10
        cbz             w10, 10f
1:
        ldrb            w11, [x0], #1               // s
        ldrb            w12, [x1], #1               // t
        sxtb            w13, w11
        cmp             w13, #0
        cneg            w13, w13, lt
        add             w5, w5, w13
        add             w6, w6, w13
        sub             w14, w11, w12
        sxtb            w14, w14
        cmp             w14, #0
        cneg            w14, w14, lt
        add             w7, w7, w14
        add             w9, w9, w14
        sub             w15, w11, w12, lsr #1
        sxtb            w15, w15
        cmp             w15, #0
        cneg            w15, w15, lt
        add             w8, w8, w15
        subs            w10, w10, #1
        b.ne            1b
10:
        sub             x10, x0, w3, uxtw           // src - bpp
        sub             x11, x1, w3, uxtw           // top - bpp
.endm

.macro eval_mixed_scalar_tail
        cbz             w2, 99f
90:
        ldrb            w3,  [x0],  #1              // s
        ldrb            w12, [x10], #1              // a
        ldrb            w13, [x1],  #1              // b
        ldrb            w14, [x11], #1              // c
        // NONE
        sxtb            w15, w3
        cmp             w15, #0
        cneg            w15, w15, lt
        add             w5, w5, w15
        // SUB
        sub             w15, w3, w12
        sxtb            w15, w15
        cmp             w15, #0
        cneg            w15, w15, lt
        add             w6, w6, w15
        // UP
        sub             w15, w3, w13
        sxtb            w15, w15
        cmp             w15, #0
        cneg            w15, w15, lt
        add             w7, w7, w15
        // AVG
        add             w15, w12, w13
        sub             w15, w3, w15, lsr #1
        sxtb            w15, w15
        cmp             w15, #0
        cneg            w15, w15, lt
        add             w8, w8, w15
        // PAETH
        sub             w15, w13, w14               // p = b - c
        sub             w16, w12, w14               // pc = a - c
        add             w17, w15, w16               // a + b - 2c
        cmp             w15, #0
        cneg            w15, w15, lt                // pa
        cmp             w16, #0
        cneg            w16, w16, lt                // pb
        cmp             w17, #0
        cneg            w17, w17, lt                // pc
        cmp             w16, w17
        csel            w13, w13, w14, le           // (pb <= pc) ? b : c
        cmp             w15, w16
        ccmp            w15, w17, #2, le
        csel            w13, w12, w13, le           // p
        sub             w15, w3, w13
        sxtb            w15, w15
        cmp             w15, #0
        cneg            w15, w15, lt
        add             w9, w9, w15
        subs            w2, w2, #1
        b.ne            90b
99:
        stp             w5, w6, [x4]
        stp             w7, w8, [x4, #8]
        str             w9, [x4, #16]
        ret
.endm

/* void ff_png_eval_mixed_costs_neon(const uint8_t *src, const uint8_t *top,
 *                                   int w, int bpp, int costs[5]);
 * x0: src, x1: top, w2: w, w3: bpp, x4: costs
 */
function ff_png_eval_mixed_costs_neon, export=1
        eval_mixed_prologue
        movi            v27.4s, #0                  // total0..4
        movi            v28.4s, #0
        movi            v29.4s, #0
        movi            v30.4s, #0
        movi            v31.4s, #0
        cmp             w2, #16
        b.lt            25f
15:
        mov             w12, #255
        lsr             w13, w2, #4                 // 16B chunks remaining
        cmp             w13, w12
        csel            w12, w13, w12, lt
        sub             w2, w2, w12, lsl #4
        movi            v22.8h, #0
        movi            v23.8h, #0
        movi            v24.8h, #0
        movi            v25.8h, #0
        movi            v26.8h, #0
16:
        ldr             q0, [x0],  #16              // s
        ldr             q1, [x10], #16              // a
        ldr             q2, [x1],  #16              // b
        ldr             q3, [x11], #16              // c
        abs             v4.16b, v0.16b
        sub             v5.16b, v0.16b, v1.16b
        sub             v6.16b, v0.16b, v2.16b
        uhadd           v7.16b, v1.16b, v2.16b
        uadalp          v22.8h, v4.16b              // NONE
        abs             v5.16b, v5.16b
        abs             v6.16b, v6.16b
        sub             v7.16b, v0.16b, v7.16b
        uadalp          v23.8h, v5.16b              // SUB
        uadalp          v24.8h, v6.16b              // UP
        abs             v7.16b, v7.16b
        uadalp          v25.8h, v7.16b              // AVG
        sub_paeth_16    v1, v2, v3, v0, v4, v5, v6, v7, v20, v21
        abs             v0.16b, v0.16b
        uadalp          v26.8h, v0.16b              // PAETH
        subs            w12, w12, #1
        b.ne            16b
        uadalp          v27.4s, v22.8h
        uadalp          v28.4s, v23.8h
        uadalp          v29.4s, v24.8h
        uadalp          v30.4s, v25.8h
        uadalp          v31.4s, v26.8h
        cmp             w2, #16
        b.ge            15b
25:
        addv            s27, v27.4s
        addv            s28, v28.4s
        addv            s29, v29.4s
        addv            s30, v30.4s
        addv            s31, v31.4s
        fmov            w12, s27
        fmov            w13, s28
        fmov            w14, s29
        fmov            w15, s30
        fmov            w16, s31
        add             w5, w5, w12
        add             w6, w6, w13
        add             w7, w7, w14
        add             w8, w8, w15
        add             w9, w9, w16
        eval_mixed_scalar_tail
endfunc

#if HAVE_DOTPROD
/* int ff_png_filter_cost_dotprod(const uint8_t *buf, int len);
 * 128B/iter abs.16b + udot.4s into 8 independent 32-bit accumulators.
 */
function ff_png_filter_cost_dotprod, export=1
        .arch           armv8.2-a+dotprod
        movi            v16.4s, #0
        movi            v17.4s, #0
        movi            v18.4s, #0
        movi            v19.4s, #0
        movi            v20.4s, #0
        movi            v21.4s, #0
        movi            v22.4s, #0
        movi            v23.4s, #0
        movi            v24.16b, #1
        cmp             w1, #128
        b.lt            2f
1:
        ldp             q0, q1, [x0]
        ldp             q2, q3, [x0, #32]
        ldp             q4, q5, [x0, #64]
        ldp             q6, q7, [x0, #96]
        add             x0, x0, #128
        abs             v0.16b, v0.16b
        abs             v1.16b, v1.16b
        abs             v2.16b, v2.16b
        abs             v3.16b, v3.16b
        abs             v4.16b, v4.16b
        abs             v5.16b, v5.16b
        abs             v6.16b, v6.16b
        abs             v7.16b, v7.16b
        udot            v16.4s, v0.16b, v24.16b
        udot            v17.4s, v1.16b, v24.16b
        udot            v18.4s, v2.16b, v24.16b
        udot            v19.4s, v3.16b, v24.16b
        udot            v20.4s, v4.16b, v24.16b
        udot            v21.4s, v5.16b, v24.16b
        udot            v22.4s, v6.16b, v24.16b
        udot            v23.4s, v7.16b, v24.16b
        sub             w1, w1, #128
        cmp             w1, #128
        b.ge            1b
2:
        add             v16.4s, v16.4s, v17.4s
        add             v18.4s, v18.4s, v19.4s
        add             v20.4s, v20.4s, v21.4s
        add             v22.4s, v22.4s, v23.4s
        add             v16.4s, v16.4s, v18.4s
        add             v20.4s, v20.4s, v22.4s
        add             v16.4s, v16.4s, v20.4s
        cmp             w1, #16
        b.lt            4f
3:
        ldr             q0, [x0], #16
        abs             v0.16b, v0.16b
        udot            v16.4s, v0.16b, v24.16b
        sub             w1, w1, #16
        cmp             w1, #16
        b.ge            3b
4:
        addv            s16, v16.4s
        fmov            w3, s16
        cmp             w1, #0
        b.le            6f
5:
        ldrsb           w2, [x0], #1
        cmp             w2, #0
        cneg            w2, w2, lt
        add             w3, w3, w2
        subs            w1, w1, #1
        b.ne            5b
6:
        mov             w0, w3
        ret
endfunc

/* void ff_png_eval_mixed_costs_dotprod(const uint8_t *src, const uint8_t *top,
 *                                      int w, int bpp, int costs[5]);
 * 32B/iter single-pass with dual independent streams (disjoint scratch + accs)
 * for full 4-wide NEON ILP on Apple Silicon / Neoverse.
 */
function ff_png_eval_mixed_costs_dotprod, export=1
        .arch           armv8.2-a+dotprod
        eval_mixed_prologue
        movi            v24.16b, #1
        movi            v25.4s, #0
        movi            v26.4s, #0
        movi            v27.4s, #0
        movi            v28.4s, #0
        movi            v29.4s, #0
        cmp             w2, #32
        b.lt            20f
        stp             d8,  d9,  [sp, #-64]!
        stp             d10, d11, [sp, #16]
        stp             d12, d13, [sp, #32]
        stp             d14, d15, [sp, #48]
        movi            v14.4s, #0
        movi            v15.4s, #0
        movi            v22.4s, #0
        movi            v23.4s, #0
        movi            v30.4s, #0
15:
        ldp             q0, q16, [x0],  #32         // s0, s1
        ldp             q1, q17, [x10], #32         // a0, a1
        ldp             q2, q18, [x1],  #32         // b0, b1
        ldp             q3, q19, [x11], #32         // c0, c1
        abs             v4.16b,  v0.16b
        abs             v8.16b,  v16.16b
        sub             v5.16b,  v0.16b,  v1.16b
        sub             v9.16b,  v16.16b, v17.16b
        sub             v6.16b,  v0.16b,  v2.16b
        sub             v10.16b, v16.16b, v18.16b
        uhadd           v7.16b,  v1.16b,  v2.16b
        uhadd           v11.16b, v17.16b, v18.16b
        udot            v25.4s,  v4.16b,  v24.16b   // NONE 0
        udot            v14.4s,  v8.16b,  v24.16b   // NONE 1
        abs             v5.16b,  v5.16b
        abs             v9.16b,  v9.16b
        abs             v6.16b,  v6.16b
        abs             v10.16b, v10.16b
        sub             v7.16b,  v0.16b,  v7.16b
        sub             v11.16b, v16.16b, v11.16b
        udot            v26.4s,  v5.16b,  v24.16b   // SUB 0
        udot            v15.4s,  v9.16b,  v24.16b   // SUB 1
        udot            v27.4s,  v6.16b,  v24.16b   // UP 0
        udot            v22.4s,  v10.16b, v24.16b   // UP 1
        abs             v7.16b,  v7.16b
        abs             v11.16b, v11.16b
        udot            v28.4s,  v7.16b,  v24.16b   // AVG 0
        udot            v23.4s,  v11.16b, v24.16b   // AVG 1
        sub_paeth_16    v1,  v2,  v3,  v0,  v4, v5, v6,  v7,  v20, v21
        sub_paeth_16    v17, v18, v19, v16, v8, v9, v10, v11, v12, v13
        abs             v0.16b,  v0.16b
        abs             v16.16b, v16.16b
        udot            v29.4s,  v0.16b,  v24.16b   // PAETH 0
        udot            v30.4s,  v16.16b, v24.16b   // PAETH 1
        sub             w2, w2, #32
        cmp             w2, #32
        b.ge            15b
        add             v25.4s, v25.4s, v14.4s
        add             v26.4s, v26.4s, v15.4s
        add             v27.4s, v27.4s, v22.4s
        add             v28.4s, v28.4s, v23.4s
        add             v29.4s, v29.4s, v30.4s
        ldp             d14, d15, [sp, #48]
        ldp             d12, d13, [sp, #32]
        ldp             d10, d11, [sp, #16]
        ldp             d8,  d9,  [sp], #64
20:
        cmp             w2, #16
        b.lt            25f
        ldr             q0, [x0],  #16
        ldr             q1, [x10], #16
        ldr             q2, [x1],  #16
        ldr             q3, [x11], #16
        abs             v4.16b, v0.16b
        sub             v5.16b, v0.16b, v1.16b
        sub             v6.16b, v0.16b, v2.16b
        uhadd           v7.16b, v1.16b, v2.16b
        udot            v25.4s, v4.16b, v24.16b
        abs             v5.16b, v5.16b
        abs             v6.16b, v6.16b
        sub             v7.16b, v0.16b, v7.16b
        udot            v26.4s, v5.16b, v24.16b
        udot            v27.4s, v6.16b, v24.16b
        abs             v7.16b, v7.16b
        udot            v28.4s, v7.16b, v24.16b
        sub_paeth_16    v1, v2, v3, v0, v4, v5, v6, v7, v20, v21
        abs             v0.16b, v0.16b
        udot            v29.4s, v0.16b, v24.16b
        sub             w2, w2, #16
25:
        addv            s25, v25.4s
        addv            s26, v26.4s
        addv            s27, v27.4s
        addv            s28, v28.4s
        addv            s29, v29.4s
        fmov            w12, s25
        fmov            w13, s26
        fmov            w14, s27
        fmov            w15, s28
        fmov            w16, s29
        add             w5, w5, w12
        add             w6, w6, w13
        add             w7, w7, w14
        add             w8, w8, w15
        add             w9, w9, w16
        eval_mixed_scalar_tail
endfunc
#endif
