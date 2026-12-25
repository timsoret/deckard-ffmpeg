/*
 * AArch64 NEON lossless video encoding DSP functions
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

/* void ff_diff_bytes_neon(uint8_t *dst, const uint8_t *src1,
 *                         const uint8_t *src2, intptr_t w);
 * x0: dst, x1: src1, x2: src2, x3: w
 */
function ff_diff_bytes_neon, export=1
        cmp             x3, #64
        b.lt            2f
1:
        ldp             q0, q1, [x1]
        ldp             q2, q3, [x1, #32]
        ldp             q4, q5, [x2]
        ldp             q6, q7, [x2, #32]
        add             x1, x1, #64
        add             x2, x2, #64
        sub             v0.16b, v0.16b, v4.16b
        sub             v1.16b, v1.16b, v5.16b
        sub             v2.16b, v2.16b, v6.16b
        sub             v3.16b, v3.16b, v7.16b
        stp             q0, q1, [x0]
        stp             q2, q3, [x0, #32]
        add             x0, x0, #64
        sub             x3, x3, #64
        cmp             x3, #64
        b.ge            1b
2:
        cmp             x3, #16
        b.lt            4f
3:
        ldr             q0, [x1], #16
        ldr             q4, [x2], #16
        sub             v0.16b, v0.16b, v4.16b
        str             q0, [x0], #16
        sub             x3, x3, #16
        cmp             x3, #16
        b.ge            3b
4:
        cmp             x3, #0
        b.le            6f
5:
        ldrb            w4, [x1], #1
        ldrb            w5, [x2], #1
        sub             w4, w4, w5
        strb            w4, [x0], #1
        subs            x3, x3, #1
        b.ne            5b
6:
        ret
endfunc

/* void ff_sub_median_pred_neon(uint8_t *dst, const uint8_t *src1,
 *                              const uint8_t *src2, intptr_t w,
 *                              int *left, int *left_top);
 * x0: dst, x1: src1 (top), x2: src2 (cur), x3: w, x4: left, x5: left_top
 */
function ff_sub_median_pred_neon, export=1
        ldr             w6, [x4]
        ldr             w7, [x5]
        and             w6, w6, #0xff
        and             w7, w7, #0xff
        cmp             x3, #0
        b.le            5f
        ins             v20.b[15], w6               // prev_l
        ins             v21.b[15], w7               // prev_lt
        cmp             x3, #32
        b.lt            2f
1:
        ldp             q0, q1, [x1], #32           // T0, T1
        ldp             q2, q3, [x2], #32           // X0, X1
        ext             v4.16b, v21.16b, v0.16b, #15 // LT0
        ext             v5.16b, v0.16b,  v1.16b, #15 // LT1
        ext             v6.16b, v20.16b, v2.16b, #15 // L0
        ext             v7.16b, v2.16b,  v3.16b, #15 // L1
        mov             v21.16b, v1.16b
        mov             v20.16b, v3.16b
        sub             v16.16b, v6.16b, v4.16b
        sub             v19.16b, v7.16b, v5.16b
        add             v16.16b, v16.16b, v0.16b    // G0 = L0 + T0 - LT0
        add             v19.16b, v19.16b, v1.16b    // G1 = L1 + T1 - LT1
        umax            v17.16b, v6.16b, v0.16b
        umin            v18.16b, v6.16b, v0.16b
        umax            v22.16b, v7.16b, v1.16b
        umin            v23.16b, v7.16b, v1.16b
        umin            v17.16b, v17.16b, v16.16b
        umin            v22.16b, v22.16b, v19.16b
        umax            v17.16b, v17.16b, v18.16b   // pred0
        umax            v22.16b, v22.16b, v23.16b   // pred1
        sub             v16.16b, v2.16b, v17.16b
        sub             v19.16b, v3.16b, v22.16b
        stp             q16, q19, [x0], #32
        sub             x3, x3, #32
        cmp             x3, #32
        b.ge            1b
2:
        cmp             x3, #16
        b.lt            3f
        ldr             q0, [x1], #16
        ldr             q2, [x2], #16
        ext             v4.16b, v21.16b, v0.16b, #15
        ext             v6.16b, v20.16b, v2.16b, #15
        mov             v21.16b, v0.16b
        mov             v20.16b, v2.16b
        sub             v16.16b, v6.16b, v4.16b
        add             v16.16b, v16.16b, v0.16b
        umax            v17.16b, v6.16b, v0.16b
        umin            v18.16b, v6.16b, v0.16b
        umin            v17.16b, v17.16b, v16.16b
        umax            v17.16b, v17.16b, v18.16b
        sub             v16.16b, v2.16b, v17.16b
        str             q16, [x0], #16
        sub             x3, x3, #16
3:
        umov            w6, v20.b[15]
        umov            w7, v21.b[15]
        cbz             x3, 5f
4:
        ldrb            w8, [x1], #1                // t
        ldrb            w9, [x2], #1                // x
        add             w10, w6, w8
        sub             w10, w10, w7
        and             w10, w10, #0xff             // g
        cmp             w6, w8
        csel            w11, w6, w8, hi             // max(l, t)
        csel            w12, w6, w8, lo             // min(l, t)
        cmp             w11, w10
        csel            w11, w11, w10, lo           // min(max, g)
        cmp             w11, w12
        csel            w11, w11, w12, hi           // median
        sub             w13, w9, w11
        strb            w13, [x0], #1
        mov             w7, w8
        mov             w6, w9
        subs            x3, x3, #1
        b.ne            4b
5:
        str             w6, [x4]
        str             w7, [x5]
        ret
endfunc

/* void ff_sub_left_predict_neon(uint8_t *dst, const uint8_t *src,
 *                               ptrdiff_t stride, ptrdiff_t width, int height);
 * x0: dst, x1: src, x2: stride, x3: width, w4: height
 */
function ff_sub_left_predict_neon, export=1
        cmp             w4, #0
        b.le            9f
        cmp             x3, #0
        b.le            9f
        mov             w5, #0x80
        ins             v20.b[15], w5
1:
        mov             x6, x1
        mov             x7, x3
        cmp             x7, #64
        b.lt            3f
2:
        ldp             q0, q1, [x6]
        ldp             q2, q3, [x6, #32]
        add             x6, x6, #64
        ext             v4.16b, v20.16b, v0.16b, #15
        ext             v5.16b, v0.16b,  v1.16b, #15
        ext             v6.16b, v1.16b,  v2.16b, #15
        ext             v7.16b, v2.16b,  v3.16b, #15
        mov             v20.16b, v3.16b
        sub             v4.16b, v0.16b, v4.16b
        sub             v5.16b, v1.16b, v5.16b
        sub             v6.16b, v2.16b, v6.16b
        sub             v7.16b, v3.16b, v7.16b
        stp             q4, q5, [x0]
        stp             q6, q7, [x0, #32]
        add             x0, x0, #64
        sub             x7, x7, #64
        cmp             x7, #64
        b.ge            2b
3:
        cmp             x7, #16
        b.lt            5f
4:
        ldr             q0, [x6], #16
        ext             v4.16b, v20.16b, v0.16b, #15
        mov             v20.16b, v0.16b
        sub             v4.16b, v0.16b, v4.16b
        str             q4, [x0], #16
        sub             x7, x7, #16
        cmp             x7, #16
        b.ge            4b
5:
        cbz             x7, 7f
        umov            w5, v20.b[15]
6:
        ldrb            w8, [x6], #1
        sub             w9, w8, w5
        strb            w9, [x0], #1
        mov             w5, w8
        subs            x7, x7, #1
        b.ne            6b
        ins             v20.b[15], w5
7:
        add             x1, x1, x2
        subs            w4, w4, #1
        b.ne            1b
9:
        ret
endfunc
