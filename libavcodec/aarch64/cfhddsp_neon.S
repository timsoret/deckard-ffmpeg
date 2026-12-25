/*
 * AArch64 NEON optimized functions for the CFHD decoder
 *
 * Copyright (c) 2026 Deckard Player contributors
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
 * Core 8-pixel interior inverse wavelet kernel.
 * Inputs:  v16 = low_prev, v17 = low_curr, v18 = low_next, v19 = high_curr
 * Consts:  v28.4s = 4
 * Outputs: v0.8h = even, v1.8h = odd
 * Clobbers: v0..v7
 */
.macro CFHD_MID_8PX
        ssubl           v0.4s,  v16.4h, v18.4h
        ssubl2          v1.4s,  v16.8h, v18.8h
        sub             v2.4s,  v28.4s, v0.4s
        sub             v3.4s,  v28.4s, v1.4s
        add             v0.4s,  v0.4s,  v28.4s
        add             v1.4s,  v1.4s,  v28.4s
        sshr            v0.4s,  v0.4s,  #3
        sshr            v1.4s,  v1.4s,  #3
        sshr            v2.4s,  v2.4s,  #3
        sshr            v3.4s,  v3.4s,  #3
        saddl           v4.4s,  v17.4h, v19.4h
        saddl2          v5.4s,  v17.8h, v19.8h
        ssubl           v6.4s,  v17.4h, v19.4h
        ssubl2          v7.4s,  v17.8h, v19.8h
        shadd           v0.4s,  v0.4s,  v4.4s
        shadd           v1.4s,  v1.4s,  v5.4s
        shadd           v2.4s,  v2.4s,  v6.4s
        shadd           v3.4s,  v3.4s,  v7.4s
        uzp1            v0.8h,  v0.8h,  v1.8h
        uzp1            v1.8h,  v2.8h,  v3.8h
.endm

/*
 * Core 8-pixel edge (top: is_bot=0, bottom: is_bot=1) inverse wavelet kernel.
 * Inputs:  v16 = low_edge, v17 = low_adj1, v18 = low_adj2, v19 = high_edge
 * Consts:  v26.8h = 11, v27.8h = 5, v28.4s = 4
 * Outputs: v0.8h = out0, v1.8h = out1
 * Clobbers: v0..v7, v20..v23
 */
.macro CFHD_EDGE_8PX is_bot
        smull           v0.4s,  v16.4h, v26.4h      // 11 * r0 (lo)
        smull2          v1.4s,  v16.8h, v26.8h      // 11 * r0 (hi)
        smull           v2.4s,  v16.4h, v27.4h      //  5 * r0 (lo)
        smull2          v3.4s,  v16.8h, v27.8h      //  5 * r0 (hi)

        sxtl            v4.4s,  v17.4h
        sxtl2           v5.4s,  v17.8h
        shl             v4.4s,  v4.4s,  #2          // 4 * r1 (lo)
        shl             v5.4s,  v5.4s,  #2          // 4 * r1 (hi)

        sxtl            v6.4s,  v18.4h              // r2 (lo)
        sxtl2           v7.4s,  v18.8h              // r2 (hi)

        sub             v0.4s,  v0.4s,  v4.4s       // 11*r0 - 4*r1
        sub             v1.4s,  v1.4s,  v5.4s
        add             v0.4s,  v0.4s,  v6.4s       // + r2
        add             v1.4s,  v1.4s,  v7.4s
        add             v0.4s,  v0.4s,  v28.4s      // + 4
        add             v1.4s,  v1.4s,  v28.4s
        sshr            v0.4s,  v0.4s,  #3          // tmp_11 (lo, hi)
        sshr            v1.4s,  v1.4s,  #3

        add             v2.4s,  v2.4s,  v4.4s       // 5*r0 + 4*r1
        add             v3.4s,  v3.4s,  v5.4s
        sub             v2.4s,  v2.4s,  v6.4s       // - r2
        sub             v3.4s,  v3.4s,  v7.4s
        add             v2.4s,  v2.4s,  v28.4s      // + 4
        add             v3.4s,  v3.4s,  v28.4s
        sshr            v2.4s,  v2.4s,  #3          // tmp_5 (lo, hi)
        sshr            v3.4s,  v3.4s,  #3

        sxtl            v4.4s,  v19.4h              // high (lo)
        sxtl2           v5.4s,  v19.8h              // high (hi)

.if \is_bot == 0
        add             v0.4s,  v0.4s,  v4.4s       // out0 = (tmp_11 + h) >> 1
        add             v1.4s,  v1.4s,  v5.4s
        sub             v2.4s,  v2.4s,  v4.4s       // out1 = (tmp_5 - h) >> 1
        sub             v3.4s,  v3.4s,  v5.4s
        shrn            v0.4h,  v0.4s,  #1
        shrn2           v0.8h,  v1.4s,  #1
        shrn            v1.4h,  v2.4s,  #1
        shrn2           v1.8h,  v3.4s,  #1
.else
        add             v2.4s,  v2.4s,  v4.4s       // out0 = (tmp_5 + h) >> 1
        add             v3.4s,  v3.4s,  v5.4s
        sub             v0.4s,  v0.4s,  v4.4s       // out1 = (tmp_11 - h) >> 1
        sub             v1.4s,  v1.4s,  v5.4s
        shrn            v6.4h,  v2.4s,  #1
        shrn2           v6.8h,  v3.4s,  #1
        shrn            v0.4h,  v0.4s,  #1
        shrn2           v0.8h,  v1.4s,  #1
        mov             v1.16b, v0.16b
        mov             v0.16b, v6.16b
.endif
.endm

.macro SCALAR_POSTOP reg, tmp, mode
.if \mode == 2
        lsl             \reg,   \reg,   #2
.elseif \mode == 1023 || \mode == 4095
        sxth            \reg,   \reg
        cmp             \reg,   #0
        csel            \reg,   wzr,    \reg,   lt
        mov             \tmp,   #\mode
        cmp             \reg,   \tmp
        csel            \reg,   \tmp,   \reg,   gt
.endif
.endm

.macro VEC_POSTOP mode
.if \mode == 2
        shl             v0.8h,  v0.8h,  #2
        shl             v1.8h,  v1.8h,  #2
.elseif \mode == 1023 || \mode == 4095
        smax            v0.8h,  v0.8h,  v29.8h
        smin            v0.8h,  v0.8h,  v30.8h
        smax            v1.8h,  v1.8h,  v29.8h
        smin            v1.8h,  v1.8h,  v30.8h
.endif
.endm

/*
 * Horizontal filter generator for:
 *   mode = 0    -> ff_cfhd_horiz_filter_neon
 *   mode = 2    -> ff_cfhd_horiz_filter_shl2_neon
 *   mode = 1023 -> ff_cfhd_horiz_filter_clip10_neon
 *   mode = 4095 -> ff_cfhd_horiz_filter_clip12_neon
 */
.macro CFHD_HORIZ_FILTER_NEON name, mode
function \name, export=1
.if \mode == 0 || \mode == 2
        // x0=out, x1=ostride, x2=low, x3=lstride, x4=high, x5=hstride, w6=width, w7=height
        lsl             x1,     x1,     #2          // ostride * 2 * sizeof(int16_t)
        lsl             x3,     x3,     #1          // lstride * 2
        lsl             x5,     x5,     #1          // hstride * 2
        sxtw            x6,     w6
        lsl             x6,     x6,     #1          // width * 2 bytes
        // Normalize pointers: x0=out, x2=low, x4=high, x6=width_bytes, w7=height
.else
        // x0=out, x1=low, x2=high, w3=width, w4=bpc
        mov             x4,     x2                  // high
        mov             x2,     x1                  // low
        sxtw            x6,     w3
        lsl             x6,     x6,     #1          // width * 2 bytes
.endif

        movi            v28.4s, #4
.if \mode == 1023 || \mode == 4095
        movi            v29.8h, #0
        mov             w9,     #\mode
        dup             v30.8h, w9
.endif

        sub             x14,    x6,     #4          // endx = width*2 - 4
        sub             x15,    x14,    #16         // lim8 = endx - 16

.if \mode == 0 || \mode == 2
1:
.endif
        // Left edge i = 0
        ldrsh           w9,     [x2]                // low[0]
        ldrsh           w10,    [x2, #2]            // low[1]
        ldrsh           w11,    [x2, #4]            // low[2]
        ldrsh           w12,    [x4]                // high[0]
        // out[0] = (((11*r0 - 4*r1 + r2 + 4) >> 3) + h0) >> 1
        add             w13,    w9,     w9, lsl #1  // 3*r0
        add             w13,    w13,    w9, lsl #3  // 11*r0
        sub             w13,    w13,    w10, lsl #2 // - 4*r1
        add             w13,    w13,    w11         // + r2
        add             w13,    w13,    #4
        asr             w13,    w13,    #3
        add             w13,    w13,    w12
        asr             w13,    w13,    #1
        SCALAR_POSTOP   w13,    w8,     \mode
        strh            w13,    [x0]

        // out[1] = (((5*r0 + 4*r1 - r2 + 4) >> 3) - h0) >> 1
        add             w13,    w9,     w9, lsl #2  // 5*r0
        add             w13,    w13,    w10, lsl #2 // + 4*r1
        sub             w13,    w13,    w11         // - r2
        add             w13,    w13,    #4
        asr             w13,    w13,    #3
        sub             w13,    w13,    w12
        asr             w13,    w13,    #1
        SCALAR_POSTOP   w13,    w8,     \mode
        strh            w13,    [x0, #2]

        // Interior x = 0 .. endx - 2 (zero loop-carried dep, zip1/zip2 + stp!)
        mov             x8,     #0
        add             x9,     x2,     #2          // low + 1
        add             x10,    x2,     #4          // low + 2
        add             x11,    x4,     #2          // high + 1
        add             x12,    x0,     #4          // out + 2

        sub             x16,    x14,    #32
        cmp             x8,     x16
        b.gt            25f
2:
        ldr             q16,    [x2,  x8]
        ldr             q17,    [x9,  x8]
        ldr             q18,    [x10, x8]
        ldr             q19,    [x11, x8]
        CFHD_MID_8PX
        VEC_POSTOP      \mode
        zip1            v20.8h, v0.8h,  v1.8h
        zip2            v21.8h, v0.8h,  v1.8h
        stp             q20,    q21,    [x12], #32

        add             x13,    x8,     #16
        ldr             q16,    [x2,  x13]
        ldr             q17,    [x9,  x13]
        ldr             q18,    [x10, x13]
        ldr             q19,    [x11, x13]
        CFHD_MID_8PX
        VEC_POSTOP      \mode
        zip1            v20.8h, v0.8h,  v1.8h
        zip2            v21.8h, v0.8h,  v1.8h
        stp             q20,    q21,    [x12], #32

        add             x8,     x8,     #32
        cmp             x8,     x16
        b.le            2b
25:
        cmp             x8,     x15
        b.gt            3f
26:
        ldr             q16,    [x2,  x8]
        ldr             q17,    [x9,  x8]
        ldr             q18,    [x10, x8]
        ldr             q19,    [x11, x8]
        CFHD_MID_8PX
        VEC_POSTOP      \mode
        zip1            v20.8h, v0.8h,  v1.8h
        zip2            v21.8h, v0.8h,  v1.8h
        stp             q20,    q21,    [x12], #32
        add             x8,     x8,     #16
        cmp             x8,     x15
        b.le            26b

3:
        cmp             x8,     x14
        b.ge            5f
        tbnz            x15,    #63,    4f          // width < 10 -> scalar
        // Overlapping 8-pixel tail at x = lim8
        mov             x8,     x15
        ldr             q16,    [x2,  x8]
        ldr             q17,    [x9,  x8]
        ldr             q18,    [x10, x8]
        ldr             q19,    [x11, x8]
        CFHD_MID_8PX
        VEC_POSTOP      \mode
        add             x12,    x0,     x8, lsl #1
        add             x12,    x12,    #4
        st2             {v0.8h, v1.8h}, [x12]
        b               5f

4:
        // Scalar fallback for tiny widths (3..9)
        ldrsh           w12,    [x2,  x8]           // lp
        ldrsh           w13,    [x10, x8]           // ln
        sub             w12,    w12,    w13         // d = lp - ln
        mov             w13,    #4
        sub             w13,    w13,    w12         // 4 - d
        add             w12,    w12,    #4          // 4 + d
        asr             w12,    w12,    #3          // tmp0
        asr             w13,    w13,    #3          // tmp1
        sxth            w12,    w12
        sxth            w13,    w13
        ldrsh           w16,    [x9,  x8]           // lc
        ldrsh           w17,    [x11, x8]           // hc
        add             w12,    w12,    w16
        add             w13,    w13,    w16
        add             w12,    w12,    w17
        sub             w13,    w13,    w17
        asr             w12,    w12,    #1
        asr             w13,    w13,    #1
        SCALAR_POSTOP   w12,    w16,    \mode
        SCALAR_POSTOP   w13,    w16,    \mode
        add             x16,    x0,     x8, lsl #1
        strh            w12,    [x16, #4]
        strh            w13,    [x16, #6]
        add             x8,     x8,     #2
        cmp             x8,     x14
        b.lt            4b

5:
        // Right edge i = width - 1
        add             x9,     x2,     x6
        add             x10,    x4,     x6
        add             x11,    x0,     x6, lsl #1
        ldrsh           w12,    [x9,  #-2]          // low[w-1]
        ldrsh           w13,    [x9,  #-4]          // low[w-2]
        ldrsh           w16,    [x9,  #-6]          // low[w-3]
        ldrsh           w17,    [x10, #-2]          // high[w-1]

        // out[2w-2] = (((5*r[w-1] + 4*r[w-2] - r[w-3] + 4) >> 3) + h) >> 1
        add             w8,     w12,    w12, lsl #2 // 5*r[w-1]
        add             w8,     w8,     w13, lsl #2 // + 4*r[w-2]
        sub             w8,     w8,     w16         // - r[w-3]
        add             w8,     w8,     #4
        asr             w8,     w8,     #3
        add             w8,     w8,     w17
        asr             w8,     w8,     #1
        SCALAR_POSTOP   w8,     w10,    \mode
        strh            w8,     [x11, #-4]

        // out[2w-1] = (((11*r[w-1] - 4*r[w-2] + r[w-3] + 4) >> 3) - h) >> 1
        add             w8,     w12,    w12, lsl #1 // 3*r[w-1]
        add             w8,     w8,     w12, lsl #3 // 11*r[w-1]
        sub             w8,     w8,     w13, lsl #2 // - 4*r[w-2]
        add             w8,     w8,     w16         // + r[w-3]
        add             w8,     w8,     #4
        asr             w8,     w8,     #3
        sub             w8,     w8,     w17
        asr             w8,     w8,     #1
        SCALAR_POSTOP   w8,     w10,    \mode
        strh            w8,     [x11, #-2]

.if \mode == 0 || \mode == 2
        add             x2,     x2,     x3
        add             x4,     x4,     x5
        add             x0,     x0,     x1
        subs            w7,     w7,     #1
        b.gt            1b
.endif
        ret
endfunc
.endm

CFHD_HORIZ_FILTER_NEON ff_cfhd_horiz_filter_neon,        0
CFHD_HORIZ_FILTER_NEON ff_cfhd_horiz_filter_shl2_neon,   2
CFHD_HORIZ_FILTER_NEON ff_cfhd_horiz_filter_clip10_neon, 1023
CFHD_HORIZ_FILTER_NEON ff_cfhd_horiz_filter_clip12_neon, 4095

/*
 * Row-major NEON vertical filter (8/16 px/iter)
 * void ff_cfhd_vert_filter_neon(int16_t *output, ptrdiff_t out_stride,
 *                               const int16_t *low, ptrdiff_t low_stride,
 *                               const int16_t *high, ptrdiff_t high_stride,
 *                               int width, int height)
 */
function ff_cfhd_vert_filter_neon, export=1
        lsl             x1,     x1,     #1          // ostride * 2
        lsl             x3,     x3,     #1          // lstride * 2
        lsl             x5,     x5,     #1          // hstride * 2
        sxtw            x6,     w6
        lsl             x6,     x6,     #1          // width * 2 bytes

        movi            v28.4s, #4
        mov             w9,     #11
        dup             v26.8h, w9
        mov             w9,     #5
        dup             v27.8h, w9

        sub             x14,    x6,     #16         // lim8 = width*2 - 16
        sub             x15,    x6,     #32         // lim16 = width*2 - 32

        // Phase 1: Top row (y = 0)
        // x2 = low[0], x9 = low[1], x10 = low[2], x4 = high[0], x0 = out[0], x11 = out[1]
        add             x9,     x2,     x3
        add             x10,    x9,     x3
        add             x11,    x0,     x1

        mov             x8,     #0
        cmp             x8,     x14
        b.gt            2f
1:
        ldr             q16,    [x2,  x8]
        ldr             q17,    [x9,  x8]
        ldr             q18,    [x10, x8]
        ldr             q19,    [x4,  x8]
        CFHD_EDGE_8PX   0
        str             q0,     [x0,  x8]
        str             q1,     [x11, x8]
        add             x8,     x8,     #16
        cmp             x8,     x14
        b.le            1b
2:
        cmp             x8,     x6
        b.ge            4f
        tbnz            x14,    #63,    3f
        mov             x8,     x14
        ldr             q16,    [x2,  x8]
        ldr             q17,    [x9,  x8]
        ldr             q18,    [x10, x8]
        ldr             q19,    [x4,  x8]
        CFHD_EDGE_8PX   0
        str             q0,     [x0,  x8]
        str             q1,     [x11, x8]
        b               4f
3:
        ldrsh           w12,    [x2,  x8]
        ldrsh           w13,    [x9,  x8]
        ldrsh           w16,    [x10, x8]
        ldrsh           w17,    [x4,  x8]
        // out0 = (((11*r0 - 4*r1 + r2 + 4) >> 3) + h) >> 1
        add             w1,     w12,    w12, lsl #1
        add             w1,     w1,     w12, lsl #3
        sub             w1,     w1,     w13, lsl #2
        add             w1,     w1,     w16
        add             w1,     w1,     #4
        asr             w1,     w1,     #3
        add             w1,     w1,     w17
        asr             w1,     w1,     #1
        strh            w1,     [x0,  x8]
        // out1 = (((5*r0 + 4*r1 - r2 + 4) >> 3) - h) >> 1
        add             w1,     w12,    w12, lsl #2
        add             w1,     w1,     w13, lsl #2
        sub             w1,     w1,     w16
        add             w1,     w1,     #4
        asr             w1,     w1,     #3
        sub             w1,     w1,     w17
        asr             w1,     w1,     #1
        strh            w1,     [x11, x8]
        sub             x1,     x11,    x0          // restore ostride (clobbered w1 above!)
        add             x8,     x8,     #2
        cmp             x8,     x6
        b.lt            3b

4:
        // Advance pointers for Phase 2: interior rows (y = 1 .. height - 2)
        // x9 = lprev, x2 = lcurr, x10 = lnext, x4 = high, x0 = out0, x11 = out1
        mov             x9,     x2
        add             x2,     x2,     x3
        add             x10,    x2,     x3
        add             x4,     x4,     x5
        add             x0,     x11,    x1
        add             x11,    x0,     x1

        subs            w7,     w7,     #2
        b.le            10f

5:
        mov             x8,     #0
        cmp             x8,     x15
        b.gt            7f
6:
        // Unrolled 16 pixels per iteration
        ldr             q16,    [x9,  x8]
        ldr             q17,    [x2,  x8]
        ldr             q18,    [x10, x8]
        ldr             q19,    [x4,  x8]
        CFHD_MID_8PX
        mov             v20.16b, v0.16b
        mov             v21.16b, v1.16b
        add             x12,    x8,     #16
        ldr             q16,    [x9,  x12]
        ldr             q17,    [x2,  x12]
        ldr             q18,    [x10, x12]
        ldr             q19,    [x4,  x12]
        CFHD_MID_8PX
        add             x16,    x0,     x8
        add             x17,    x11,    x8
        stp             q20,    q0,     [x16]
        stp             q21,    q1,     [x17]
        add             x8,     x8,     #32
        cmp             x8,     x15
        b.le            6b
7:
        cmp             x8,     x14
        b.gt            8f
        ldr             q16,    [x9,  x8]
        ldr             q17,    [x2,  x8]
        ldr             q18,    [x10, x8]
        ldr             q19,    [x4,  x8]
        CFHD_MID_8PX
        str             q0,     [x0,  x8]
        str             q1,     [x11, x8]
        add             x8,     x8,     #16
8:
        cmp             x8,     x6
        b.ge            9f
        tbnz            x14,    #63,    85f
        mov             x8,     x14
        ldr             q16,    [x9,  x8]
        ldr             q17,    [x2,  x8]
        ldr             q18,    [x10, x8]
        ldr             q19,    [x4,  x8]
        CFHD_MID_8PX
        str             q0,     [x0,  x8]
        str             q1,     [x11, x8]
        b               9f
85:
        ldrsh           w12,    [x9,  x8]
        ldrsh           w13,    [x10, x8]
        sub             w12,    w12,    w13
        mov             w13,    #4
        sub             w13,    w13,    w12
        add             w12,    w12,    #4
        asr             w12,    w12,    #3
        asr             w13,    w13,    #3
        sxth            w12,    w12
        sxth            w13,    w13
        ldrsh           w16,    [x2,  x8]
        ldrsh           w17,    [x4,  x8]
        add             w12,    w12,    w16
        add             w13,    w13,    w16
        add             w12,    w12,    w17
        sub             w13,    w13,    w17
        asr             w12,    w12,    #1
        asr             w13,    w13,    #1
        strh            w12,    [x0,  x8]
        strh            w13,    [x11, x8]
        add             x8,     x8,     #2
        cmp             x8,     x6
        b.lt            85b
9:
        add             x9,     x9,     x3
        add             x2,     x2,     x3
        add             x10,    x10,    x3
        add             x4,     x4,     x5
        add             x0,     x11,    x1
        add             x11,    x0,     x1
        subs            w7,     w7,     #1
        b.gt            5b

10:
        // Phase 3: Bottom edge row (y = height - 1)
        // x2 = low[h-1], x9 = low[h-2], set x10 = low[h-3]
        sub             x10,    x9,     x3

        mov             x8,     #0
        cmp             x8,     x14
        b.gt            12f
11:
        ldr             q16,    [x2,  x8]
        ldr             q17,    [x9,  x8]
        ldr             q18,    [x10, x8]
        ldr             q19,    [x4,  x8]
        CFHD_EDGE_8PX   1
        str             q0,     [x0,  x8]
        str             q1,     [x11, x8]
        add             x8,     x8,     #16
        cmp             x8,     x14
        b.le            11b
12:
        cmp             x8,     x6
        b.ge            14f
        tbnz            x14,    #63,    13f
        mov             x8,     x14
        ldr             q16,    [x2,  x8]
        ldr             q17,    [x9,  x8]
        ldr             q18,    [x10, x8]
        ldr             q19,    [x4,  x8]
        CFHD_EDGE_8PX   1
        str             q0,     [x0,  x8]
        str             q1,     [x11, x8]
        b               14f
13:
        ldrsh           w12,    [x2,  x8]
        ldrsh           w13,    [x9,  x8]
        ldrsh           w16,    [x10, x8]
        ldrsh           w17,    [x4,  x8]
        // out0 = (((5*r[h-1] + 4*r[h-2] - r[h-3] + 4) >> 3) + h) >> 1
        add             w1,     w12,    w12, lsl #2
        add             w1,     w1,     w13, lsl #2
        sub             w1,     w1,     w16
        add             w1,     w1,     #4
        asr             w1,     w1,     #3
        add             w1,     w1,     w17
        asr             w1,     w1,     #1
        strh            w1,     [x0,  x8]
        // out1 = (((11*r[h-1] - 4*r[h-2] + r[h-3] + 4) >> 3) - h) >> 1
        add             w1,     w12,    w12, lsl #1
        add             w1,     w1,     w12, lsl #3
        sub             w1,     w1,     w13, lsl #2
        add             w1,     w1,     w16
        add             w1,     w1,     #4
        asr             w1,     w1,     #3
        sub             w1,     w1,     w17
        asr             w1,     w1,     #1
        strh            w1,     [x11, x8]
        add             x8,     x8,     #2
        cmp             x8,     x6
        b.lt            13b
14:
        ret
endfunc

/*
 * Row-major NEON vertical interior-only filter (8/16 px/iter)
 * void ff_cfhd_vert_filter_mid_neon(int16_t *output, ptrdiff_t out_stride,
 *                                   const int16_t *low, ptrdiff_t low_stride,
 *                                   const int16_t *high, ptrdiff_t high_stride,
 *                                   int width, int height)
 */
function ff_cfhd_vert_filter_mid_neon, export=1
        lsl             x1,     x1,     #1          // ostride * 2
        lsl             x3,     x3,     #1          // lstride * 2
        lsl             x5,     x5,     #1          // hstride * 2
        sxtw            x6,     w6
        lsl             x6,     x6,     #1          // width * 2 bytes

        movi            v28.4s, #4
        sub             x14,    x6,     #16         // lim8
        sub             x15,    x6,     #32         // lim16

        sub             x9,     x2,     x3          // lprev = low - lstride
        add             x10,    x2,     x3          // lnext = low + lstride
        add             x11,    x0,     x1          // out1 = out + ostride

1:
        mov             x8,     #0
        cmp             x8,     x15
        b.gt            3f
2:
        ldr             q16,    [x9,  x8]
        ldr             q17,    [x2,  x8]
        ldr             q18,    [x10, x8]
        ldr             q19,    [x4,  x8]
        CFHD_MID_8PX
        mov             v20.16b, v0.16b
        mov             v21.16b, v1.16b
        add             x12,    x8,     #16
        ldr             q16,    [x9,  x12]
        ldr             q17,    [x2,  x12]
        ldr             q18,    [x10, x12]
        ldr             q19,    [x4,  x12]
        CFHD_MID_8PX
        add             x16,    x0,     x8
        add             x17,    x11,    x8
        stp             q20,    q0,     [x16]
        stp             q21,    q1,     [x17]
        add             x8,     x8,     #32
        cmp             x8,     x15
        b.le            2b
3:
        cmp             x8,     x14
        b.gt            4f
        ldr             q16,    [x9,  x8]
        ldr             q17,    [x2,  x8]
        ldr             q18,    [x10, x8]
        ldr             q19,    [x4,  x8]
        CFHD_MID_8PX
        str             q0,     [x0,  x8]
        str             q1,     [x11, x8]
        add             x8,     x8,     #16
4:
        cmp             x8,     x6
        b.ge            6f
        tbnz            x14,    #63,    5f
        mov             x8,     x14
        ldr             q16,    [x9,  x8]
        ldr             q17,    [x2,  x8]
        ldr             q18,    [x10, x8]
        ldr             q19,    [x4,  x8]
        CFHD_MID_8PX
        str             q0,     [x0,  x8]
        str             q1,     [x11, x8]
        b               6f
5:
        ldrsh           w12,    [x9,  x8]
        ldrsh           w13,    [x10, x8]
        sub             w12,    w12,    w13
        mov             w13,    #4
        sub             w13,    w13,    w12
        add             w12,    w12,    #4
        asr             w12,    w12,    #3
        asr             w13,    w13,    #3
        sxth            w12,    w12
        sxth            w13,    w13
        ldrsh           w16,    [x2,  x8]
        ldrsh           w17,    [x4,  x8]
        add             w12,    w12,    w16
        add             w13,    w13,    w16
        add             w12,    w12,    w17
        sub             w13,    w13,    w17
        asr             w12,    w12,    #1
        asr             w13,    w13,    #1
        strh            w12,    [x0,  x8]
        strh            w13,    [x11, x8]
        add             x8,     x8,     #2
        cmp             x8,     x6
        b.lt            5b
6:
        add             x9,     x9,     x3
        add             x2,     x2,     x3
        add             x10,    x10,    x3
        add             x4,     x4,     x5
        add             x0,     x11,    x1
        add             x11,    x0,     x1
        subs            w7,     w7,     #1
        b.gt            1b
        ret
endfunc
