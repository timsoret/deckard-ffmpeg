/*
 * AArch64 NEON optimized functions for the CFHD encoder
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

const cfhdenc_bitweights, align=4
        .byte 1, 2, 4, 8, 16, 32, 64, 128
        .byte 1, 2, 4, 8, 16, 32, 64, 128
endconst

/* Scalar signed saturate 32-bit reg to int16_t [-32768, 32767] using tmp */
.macro SCALAR_CLIP16 reg, tmp
        mov             \tmp,   #32767
        cmp             \reg,   \tmp
        csel            \reg,   \tmp,   \reg,   gt
        mov             \tmp,   #-32768
        cmp             \reg,   \tmp
        csel            \reg,   \tmp,   \reg,   lt
.endm

/* Exact C truncating / 4 on signed int16_t vector reg using tmp */
.macro DIV4_VEC reg, tmp
        cmlt            \tmp\().8h, \reg\().8h, #0
        ushr            \tmp\().8h, \tmp\().8h, #14
        add             \reg\().8h, \reg\().8h, \tmp\().8h
        sshr            \reg\().8h, \reg\().8h, #2
.endm

/* Scalar exact C truncating / 4 on signed 32-bit reg using tmp */
.macro DIV4_SCALAR reg, tmp
        asr             \tmp,   \reg,   #31
        and             \tmp,   \tmp,   #3
        add             \reg,   \reg,   \tmp
        asr             \reg,   \reg,   #2
.endm

/*
 * Horizontal encode filter (8 outputs / 16 inputs per iter using ld2!)
 * void ff_cfhdenc_horiz_filter_neon(const int16_t *input, int16_t *low, int16_t *high,
 *                                   ptrdiff_t in_stride, ptrdiff_t low_stride,
 *                                   ptrdiff_t high_stride, int width, int height)
 */
.macro HORIZ_ENC_8PX
        // x12 = input + x*2 (where x = byte offset in low/high)
        // Zero-ld2 saddlp + ext kernel (no loop-carried deps!)
        ldp             q0,     q1,     [x12]       // in[2k .. 2k+15]
        saddlp          v4.4s,  v0.8h               // S[k..k+3]
        saddlp          v5.4s,  v1.8h               // S[k+4..k+7]
        sqxtn           v6.4h,  v4.4s
        sqxtn2          v6.8h,  v5.4s
        str             q6,     [x1, x8]            // low[k..k+7]

        ldur            q2,     [x12, #-4]          // in[2k-2 .. 2k+5]
        ldur            q3,     [x12, #20]          // in[2k+10 .. 2k+17]
        saddlp          v16.4s, v2.8h               // S_prev_lo = S[k-1..k+2]
        ext             v17.16b, v4.16b, v5.16b, #12 // S_prev_hi = S[k+3..k+6]
        ext             v18.16b, v4.16b, v5.16b, #4  // S_next_lo = S[k+1..k+4]
        saddlp          v19.4s, v3.8h               // S_next_hi = S[k+5..k+8]

        uzp1            v2.8h,  v0.8h,  v1.8h       // even[k..k+7]
        uzp2            v3.8h,  v0.8h,  v1.8h       // odd [k..k+7]
        ssubl           v20.4s, v2.4h,  v3.4h       // D_curr_lo
        ssubl2          v21.4s, v2.8h,  v3.8h       // D_curr_hi

        sub             v18.4s, v18.4s, v16.4s      // S_next - S_prev
        sub             v19.4s, v19.4s, v17.4s
        add             v18.4s, v18.4s, v28.4s      // + 4
        add             v19.4s, v19.4s, v28.4s
        sshr            v18.4s, v18.4s, #3
        sshr            v19.4s, v19.4s, #3
        add             v18.4s, v18.4s, v20.4s      // + D_curr
        add             v19.4s, v19.4s, v21.4s
        sqxtn           v0.4h,  v18.4s
        sqxtn2          v0.8h,  v19.4s
        str             q0,     [x2, x8]            // high[k..k+7]
.endm

function ff_cfhdenc_horiz_filter_neon, export=1
        lsl             x3,     x3,     #1          // istride * 2
        lsl             x4,     x4,     #1          // lstride * 2
        lsl             x5,     x5,     #1          // hstride * 2
        sxtw            x6,     w6                  // width (low/high bytes = width, in bytes = width*2)

        movi            v28.4s, #4
        sub             x14,    x6,     #2          // endx = width - 2
        sub             x15,    x14,    #16         // lim8 = endx - 16

1:
        // Left edge k = 0
        ldrsh           w9,     [x0, #0]
        ldrsh           w10,    [x0, #2]
        add             w11,    w9,     w10         // S[0] = in[0] + in[1] (unclipped 32-bit!)
        mov             w17,    w11                 // save S[0] for sliding pipeline!
        SCALAR_CLIP16   w11,    w12
        strh            w11,    [x1]

        // 5*r0 - 11*r1 + 4*(r2+r3) - r4 - r5 + 4 >> 3
        add             w11,    w9,     w9, lsl #2  // 5*r0
        add             w12,    w10,    w10, lsl #1 // 3*r1
        add             w12,    w12,    w10, lsl #3 // 11*r1
        sub             w11,    w11,    w12
        ldrsh           w9,     [x0, #4]
        ldrsh           w10,    [x0, #6]
        add             w9,     w9,     w10
        add             w11,    w11,    w9, lsl #2
        ldrsh           w9,     [x0, #8]
        ldrsh           w10,    [x0, #10]
        sub             w11,    w11,    w9
        sub             w11,    w11,    w10
        add             w11,    w11,    #4
        asr             w11,    w11,    #3
        SCALAR_CLIP16   w11,    w12
        strh            w11,    [x2]

        mov             x8,     #2
        cmp             x8,     x15
        b.gt            3f
26:
        add             x12,    x0,     x8, lsl #1
        HORIZ_ENC_8PX
        add             x8,     x8,     #16
        cmp             x8,     x15
        b.le            26b

3:
        cmp             x8,     x14
        b.ge            5f
        cmp             x15,    #2
        b.lt            4f
        mov             x8,     x15
        add             x12,    x0,     x8, lsl #1
        HORIZ_ENC_8PX
        b               5f

4:
        // Scalar fallback for tiny widths (6..18)
        add             x12,    x0,     x8, lsl #1
        ldrsh           w9,     [x12, #0]
        ldrsh           w10,    [x12, #2]
        add             w11,    w9,     w10
        sub             w9,     w9,     w10         // D_curr
        SCALAR_CLIP16   w11,    w13
        strh            w11,    [x1, x8]

        ldrsh           w10,    [x12, #4]
        ldrsh           w11,    [x12, #6]
        add             w10,    w10,    w11
        ldrsh           w11,    [x12, #-4]
        sub             w10,    w10,    w11
        ldrsh           w11,    [x12, #-2]
        sub             w10,    w10,    w11
        add             w10,    w10,    #4
        add             w9,     w9,     w10, asr #3
        SCALAR_CLIP16   w9,     w13
        strh            w9,     [x2, x8]
        add             x8,     x8,     #2
        cmp             x8,     x14
        b.lt            4b

5:
        // Right edge k = width/2 - 1
        add             x12,    x0,     x6, lsl #1
        ldrsh           w9,     [x12, #-4]          // in[w-2]
        ldrsh           w10,    [x12, #-2]          // in[w-1]
        add             w11,    w9,     w10
        SCALAR_CLIP16   w11,    w13
        strh            w11,    [x1, x14]

        // 11*r[w-2] - 5*r[w-1] - 4*(r[w-3]+r[w-4]) + r[w-5] + r[w-6] + 4 >> 3
        add             w11,    w9,     w9, lsl #1  // 3*r[w-2]
        add             w11,    w11,    w9, lsl #3  // 11*r[w-2]
        add             w13,    w10,    w10, lsl #2 // 5*r[w-1]
        sub             w11,    w11,    w13
        ldrsh           w9,     [x12, #-6]
        ldrsh           w10,    [x12, #-8]
        add             w9,     w9,     w10
        sub             w11,    w11,    w9, lsl #2
        ldrsh           w9,     [x12, #-10]
        ldrsh           w10,    [x12, #-12]
        add             w11,    w11,    w9
        add             w11,    w11,    w10
        add             w11,    w11,    #4
        asr             w11,    w11,    #3
        SCALAR_CLIP16   w11,    w13
        strh            w11,    [x2, x14]

        add             x0,     x0,     x3
        add             x1,     x1,     x4
        add             x2,     x2,     x5
        subs            w7,     w7,     #1
        b.gt            1b
        ret
endfunc

/*
 * Row-band 2-row sliding-window NEON vertical encode filter (plain & fused div4)
 */
.macro VERT_ENC_EDGE_NEON is_bot, div4
        // x9 = input + x
        ldr             q0,     [x9]
        add             x10,    x9,     x3
        ldr             q1,     [x10]
        add             x10,    x10,    x3
        ldr             q2,     [x10]
        add             x10,    x10,    x3
        ldr             q3,     [x10]
        add             x10,    x10,    x3
        ldr             q4,     [x10]
        add             x10,    x10,    x3
        ldr             q5,     [x10]

.if \is_bot == 0
        sqadd           v6.8h,  v0.8h,  v1.8h
.else
        sqadd           v6.8h,  v4.8h,  v5.8h
.endif
.if \div4
        DIV4_VEC        v6,     v7
.endif
        str             q6,     [x1, x8]

.if \is_bot == 0
        // (5*r0 - 11*r1 + 4*(r2+r3) - (r4+r5) + 4) >> 3
        smull           v16.4s, v0.4h,  v29.4h      // 5*r0
        smull2          v17.4s, v0.8h,  v29.8h
        smlsl           v16.4s, v1.4h,  v30.4h      // - 11*r1
        smlsl2          v17.4s, v1.8h,  v30.8h
        saddl           v18.4s, v2.4h,  v3.4h       // r2 + r3
        saddl2          v19.4s, v2.8h,  v3.8h
        shl             v18.4s, v18.4s, #2
        shl             v19.4s, v19.4s, #2
        add             v16.4s, v16.4s, v18.4s
        add             v17.4s, v17.4s, v19.4s
        saddl           v20.4s, v4.4h,  v5.4h       // r4 + r5
        saddl2          v21.4s, v4.8h,  v5.8h
        sub             v16.4s, v16.4s, v20.4s
        sub             v17.4s, v17.4s, v21.4s
.else
        // (11*r4 - 5*r5 - 4*(r2+r3) + (r0+r1) + 4) >> 3
        smull           v16.4s, v4.4h,  v30.4h      // 11*r4
        smull2          v17.4s, v4.8h,  v30.8h
        smlsl           v16.4s, v5.4h,  v29.4h      // - 5*r5
        smlsl2          v17.4s, v5.8h,  v29.8h
        saddl           v18.4s, v2.4h,  v3.4h       // r2 + r3
        saddl2          v19.4s, v2.8h,  v3.8h
        shl             v18.4s, v18.4s, #2
        shl             v19.4s, v19.4s, #2
        sub             v16.4s, v16.4s, v18.4s
        sub             v17.4s, v17.4s, v19.4s
        saddl           v20.4s, v0.4h,  v1.4h       // r0 + r1
        saddl2          v21.4s, v0.8h,  v1.8h
        add             v16.4s, v16.4s, v20.4s
        add             v17.4s, v17.4s, v21.4s
.endif
        add             v16.4s, v16.4s, v28.4s      // + 4
        add             v17.4s, v17.4s, v28.4s
        sshr            v16.4s, v16.4s, #3
        sshr            v17.4s, v17.4s, #3
        sqxtn           v6.4h,  v16.4s
        sqxtn2          v6.8h,  v17.4s
        str             q6,     [x2, x8]
.endm

.macro VERT_ENC_SLIDE_NEON div4
        // Prime S_prev (v16, v17), S_curr (v18, v19), D_curr (v20, v21)
        // x9 = input + x - 2*istride
        add             x9,     x0,     x8
        sub             x9,     x9,     x3, lsl #1
        ldr             q0,     [x9]
        add             x9,     x9,     x3
        ldr             q1,     [x9]
        add             x9,     x9,     x3
        saddl           v16.4s, v0.4h,  v1.4h       // S_prev_lo
        saddl2          v17.4s, v0.8h,  v1.8h       // S_prev_hi

        ldr             q0,     [x9]
        add             x9,     x9,     x3
        ldr             q1,     [x9]
        add             x9,     x9,     x3          // x9 -> row +2 (r_next0)
        saddl           v18.4s, v0.4h,  v1.4h       // S_curr_lo
        saddl2          v19.4s, v0.8h,  v1.8h       // S_curr_hi
        ssubl           v20.4s, v0.4h,  v1.4h       // D_curr_lo
        ssubl2          v21.4s, v0.8h,  v1.8h       // D_curr_hi

        add             x10,    x1,     x8          // lowp
        add             x11,    x2,     x8          // highp
        mov             w12,    w15                 // cnt = band_h

100:
        // Emit low = clip16(S_curr) [/ 4]
        sqxtn           v6.4h,  v18.4s
        sqxtn2          v6.8h,  v19.4s
.if \div4
        DIV4_VEC        v6,     v7
.endif
        str             q6,     [x10]

        // Load ONLY 2 new rows!
        ldr             q0,     [x9]
        ldr             q1,     [x9, x3]
        add             x9,     x9,     x3, lsl #1

        saddl           v22.4s, v0.4h,  v1.4h       // S_next_lo
        saddl2          v23.4s, v0.8h,  v1.8h       // S_next_hi

        // high = clip16(((S_next - S_prev + 4) >> 3) + D_curr)
        sub             v2.4s,  v22.4s, v16.4s
        sub             v3.4s,  v23.4s, v17.4s
        add             v2.4s,  v2.4s,  v28.4s
        add             v3.4s,  v3.4s,  v28.4s
        sshr            v2.4s,  v2.4s,  #3
        sshr            v3.4s,  v3.4s,  #3
        add             v2.4s,  v2.4s,  v20.4s
        add             v3.4s,  v3.4s,  v21.4s
        sqxtn           v4.4h,  v2.4s
        sqxtn2          v4.8h,  v3.4s
        str             q4,     [x11]

        // Slide window
        mov             v16.16b, v18.16b
        mov             v17.16b, v19.16b
        mov             v18.16b, v22.16b
        mov             v19.16b, v23.16b
        ssubl           v20.4s, v0.4h,  v1.4h
        ssubl2          v21.4s, v0.8h,  v1.8h

        add             x10,    x10,    x4
        add             x11,    x11,    x5
        subs            w12,    w12,    #1
        b.gt            100b
.endm

.macro CFHDENC_VERT_FILTER_NEON name, div4
function \name, export=1
        lsl             x3,     x3,     #1          // istride * 2
        lsl             x4,     x4,     #1          // lstride * 2
        lsl             x5,     x5,     #1          // hstride * 2
        sxtw            x6,     w6
        lsl             x6,     x6,     #1          // width * 2 bytes

        movi            v28.4s, #4
        mov             w9,     #5
        dup             v29.8h, w9
        mov             w9,     #11
        dup             v30.8h, w9

        sub             x14,    x6,     #16         // lim8 = width*2 - 16

        // Phase 1: Top row (k = 0)
        mov             x8,     #0
        cmp             x8,     x14
        b.gt            2f
1:
        add             x9,     x0,     x8
        VERT_ENC_EDGE_NEON 0, \div4
        add             x8,     x8,     #16
        cmp             x8,     x14
        b.le            1b
2:
        cmp             x8,     x6
        b.ge            4f
        tbnz            x14,    #63,    3f
        mov             x8,     x14
        add             x9,     x0,     x8
        VERT_ENC_EDGE_NEON 0, \div4
        b               4f
3:
        // Scalar top edge for width < 8
        add             x9,     x0,     x8
        ldrsh           w10,    [x9]
        add             x9,     x9,     x3
        ldrsh           w11,    [x9]
        add             x9,     x9,     x3
        ldrsh           w12,    [x9]
        add             x9,     x9,     x3
        ldrsh           w13,    [x9]
        add             x9,     x9,     x3
        ldrsh           w16,    [x9]
        add             x9,     x9,     x3
        ldrsh           w17,    [x9]
        add             w15,    w10,    w11
        SCALAR_CLIP16   w15,    w9
.if \div4
        DIV4_SCALAR     w15,    w9
.endif
        strh            w15,    [x1, x8]
        add             w15,    w10,    w10, lsl #2 // 5*r0
        add             w9,     w11,    w11, lsl #1
        add             w9,     w9,     w11, lsl #3 // 11*r1
        sub             w15,    w15,    w9
        add             w12,    w12,    w13
        add             w15,    w15,    w12, lsl #2
        sub             w15,    w15,    w16
        sub             w15,    w15,    w17
        add             w15,    w15,    #4
        asr             w15,    w15,    #3
        SCALAR_CLIP16   w15,    w9
        strh            w15,    [x2, x8]
        add             x8,     x8,     #2
        cmp             x8,     x6
        b.lt            3b

4:
        // Phase 2: Interior rows (k = 1 .. out_h - 2) in bands of 16 output rows
        add             x0,     x0,     x3, lsl #1
        add             x1,     x1,     x4
        add             x2,     x2,     x5
        lsr             w7,     w7,     #1
        subs            w7,     w7,     #2
        b.le            10f

5:
        mov             w15,    #16
        cmp             w7,     w15
        csel            w15,    w7,     w15,    lt  // band_h = min(mid_h, 16)

        mov             x8,     #0
        cmp             x8,     x14
        b.gt            7f
6:
        VERT_ENC_SLIDE_NEON \div4
        add             x8,     x8,     #16
        cmp             x8,     x14
        b.le            6b
7:
        cmp             x8,     x6
        b.ge            9f
        tbnz            x14,    #63,    8f
        mov             x8,     x14
        VERT_ENC_SLIDE_NEON \div4
        b               9f
8:
        // Scalar column slide for width < 8
        add             x9,     x0,     x8
        add             x10,    x1,     x8
        add             x11,    x2,     x8
        mov             w12,    w15
81:
        sub             x16,    x9,     x3, lsl #1
        ldrsh           w13,    [x16]
        ldrsh           w17,    [x16, x3]
        add             w13,    w13,    w17         // S_prev
        add             x16,    x9,     x3, lsl #1
        ldrsh           w17,    [x16]
        ldrsh           w16,    [x16, x3]
        add             w17,    w17,    w16         // S_next
        sub             w17,    w17,    w13
        add             w17,    w17,    #4
        asr             w17,    w17,    #3          // pred
        ldrsh           w13,    [x9]
        ldrsh           w16,    [x9, x3]
        add             w13,    w13,    w16         // low_raw
        SCALAR_CLIP16   w13,    w16
.if \div4
        DIV4_SCALAR     w13,    w16
.endif
        strh            w13,    [x10]
        ldrsh           w13,    [x9]
        ldrsh           w16,    [x9, x3]
        sub             w13,    w13,    w16         // D_curr
        add             w13,    w13,    w17
        SCALAR_CLIP16   w13,    w16
        strh            w13,    [x11]
        add             x9,     x9,     x3, lsl #1
        add             x10,    x10,    x4
        add             x11,    x11,    x5
        subs            w12,    w12,    #1
        b.gt            81b
        add             x8,     x8,     #2
        cmp             x8,     x6
        b.lt            8b
9:
        // Advance band base pointers by band_h (x15)
        sxtw            x15,    w15
        mul             x9,     x3,     x15
        add             x0,     x0,     x9, lsl #1
        madd            x1,     x4,     x15,    x1
        madd            x2,     x5,     x15,    x2
        subs            w7,     w7,     w15
        b.gt            5b

10:
        // Phase 3: Bottom row (k = out_h - 1); rewind input by 4*istride to row height - 6
        sub             x0,     x0,     x3, lsl #2

        mov             x8,     #0
        cmp             x8,     x14
        b.gt            12f
11:
        add             x9,     x0,     x8
        VERT_ENC_EDGE_NEON 1, \div4
        add             x8,     x8,     #16
        cmp             x8,     x14
        b.le            11b
12:
        cmp             x8,     x6
        b.ge            14f
        tbnz            x14,    #63,    13f
        mov             x8,     x14
        add             x9,     x0,     x8
        VERT_ENC_EDGE_NEON 1, \div4
        b               14f
13:
        add             x9,     x0,     x8
        ldrsh           w10,    [x9]
        add             x9,     x9,     x3
        ldrsh           w11,    [x9]
        add             x9,     x9,     x3
        ldrsh           w12,    [x9]
        add             x9,     x9,     x3
        ldrsh           w13,    [x9]
        add             x9,     x9,     x3
        ldrsh           w16,    [x9]
        add             x9,     x9,     x3
        ldrsh           w17,    [x9]
        add             w15,    w16,    w17
        SCALAR_CLIP16   w15,    w9
.if \div4
        DIV4_SCALAR     w15,    w9
.endif
        strh            w15,    [x1, x8]
        add             w15,    w16,    w16, lsl #1 // 3*r4
        add             w15,    w15,    w16, lsl #3 // 11*r4
        add             w9,     w17,    w17, lsl #2 // 5*r5
        sub             w15,    w15,    w9
        add             w12,    w12,    w13
        sub             w15,    w15,    w12, lsl #2
        add             w15,    w15,    w10
        add             w15,    w15,    w11
        add             w15,    w15,    #4
        asr             w15,    w15,    #3
        SCALAR_CLIP16   w15,    w9
        strh            w15,    [x2, x8]
        add             x8,     x8,     #2
        cmp             x8,     x6
        b.lt            13b
14:
        ret
endfunc
.endm

CFHDENC_VERT_FILTER_NEON ff_cfhdenc_vert_filter_neon,      0
CFHDENC_VERT_FILTER_NEON ff_cfhdenc_vert_filter_div4_neon, 1

/*
 * Fused NEON quantize_band (16 px/iter unrolled + 8 px + scalar tail, exact bit-for-bit!)
 * void ff_cfhdenc_quantize_band_neon(int16_t *input, int width, ptrdiff_t a_width,
 *                                    int height, unsigned quantization)
 */
function ff_cfhdenc_quantize_band_neon, export=1
        mov             w9,     #32768
        udiv            w9,     w9,     w4          // factor = 32768 / quant
        dup             v28.8h, w9

        mov             w10,    #-32767
        dup             v29.8h, w10
        mov             w10,    #-1024
        dup             v30.8h, w10
        mov             w10,    #1023
        dup             v31.8h, w10

        sxtw            x1,     w1
        lsl             x1,     x1,     #1          // width * 2 bytes
        lsl             x2,     x2,     #1          // stride * 2 bytes
        sub             x14,    x1,     #16         // lim8
        sub             x15,    x1,     #32         // lim16

1:
        mov             x8,     #0
        cmp             x8,     x15
        b.gt            3f
2:
        add             x11,    x0,     x8
        ldp             q0,     q1,     [x11]
        smax            v0.8h,  v0.8h,  v29.8h
        smax            v1.8h,  v1.8h,  v29.8h
        cmlt            v2.8h,  v0.8h,  #0
        cmlt            v3.8h,  v1.8h,  #0
        abs             v4.8h,  v0.8h
        abs             v5.8h,  v1.8h
        sqrdmulh        v4.8h,  v4.8h,  v28.8h
        sqrdmulh        v5.8h,  v5.8h,  v28.8h
        eor             v4.16b, v4.16b, v2.16b
        eor             v5.16b, v5.16b, v3.16b
        sub             v4.8h,  v4.8h,  v2.8h
        sub             v5.8h,  v5.8h,  v3.8h
        smax            v4.8h,  v4.8h,  v30.8h
        smax            v5.8h,  v5.8h,  v30.8h
        smin            v4.8h,  v4.8h,  v31.8h
        smin            v5.8h,  v5.8h,  v31.8h
        stp             q4,     q5,     [x11]
        add             x8,     x8,     #32
        cmp             x8,     x15
        b.le            2b
3:
        cmp             x8,     x14
        b.gt            4f
        ldr             q0,     [x0, x8]
        smax            v0.8h,  v0.8h,  v29.8h
        cmlt            v2.8h,  v0.8h,  #0
        abs             v4.8h,  v0.8h
        sqrdmulh        v4.8h,  v4.8h,  v28.8h
        eor             v4.16b, v4.16b, v2.16b
        sub             v4.8h,  v4.8h,  v2.8h
        smax            v4.8h,  v4.8h,  v30.8h
        smin            v4.8h,  v4.8h,  v31.8h
        str             q4,     [x0, x8]
        add             x8,     x8,     #16
4:
        cmp             x8,     x1
        b.ge            6f
5:
        ldrsh           w10,    [x0, x8]
        asr             w11,    w10,    #31         // sign mask: -1 if < 0, 0 if >= 0
        eor             w10,    w10,    w11
        sub             w10,    w10,    w11         // |x|
        mul             w10,    w10,    w9          // |x| * factor
        add             w10,    w10,    #16384
        asr             w10,    w10,    #15
        eor             w10,    w10,    w11
        sub             w10,    w10,    w11         // restore sign
        mov             w12,    #-1024
        cmp             w10,    w12
        csel            w10,    w12,    w10,    lt
        mov             w12,    #1023
        cmp             w10,    w12
        csel            w10,    w12,    w10,    gt
        strh            w10,    [x0, x8]
        add             x8,     x8,     #2
        cmp             x8,     x1
        b.lt            5b
6:
        add             x0,     x0,     x2
        subs            w3,     w3,     #1
        b.gt            1b
        ret
endfunc

/*
 * NEON nonzero_mask (64 int16_t -> 1 uint64_t per iteration!)
 * void ff_cfhdenc_nonzero_mask_neon(const int16_t *src, uint64_t *mask, int width)
 */
function ff_cfhdenc_nonzero_mask_neon, export=1
        movrel          x9,     cfhdenc_bitweights
        ldr             q28,    [x9]

        cmp             w2,     #64
        b.lt            2f
1:
        ldp             q0,     q1,     [x0], #32
        ldp             q2,     q3,     [x0], #32
        ldp             q4,     q5,     [x0], #32
        ldp             q6,     q7,     [x0], #32
        cmeq            v0.8h,  v0.8h,  #0
        cmeq            v1.8h,  v1.8h,  #0
        cmeq            v2.8h,  v2.8h,  #0
        cmeq            v3.8h,  v3.8h,  #0
        cmeq            v4.8h,  v4.8h,  #0
        cmeq            v5.8h,  v5.8h,  #0
        cmeq            v6.8h,  v6.8h,  #0
        cmeq            v7.8h,  v7.8h,  #0
        uzp1            v0.16b, v0.16b, v1.16b
        uzp1            v2.16b, v2.16b, v3.16b
        uzp1            v4.16b, v4.16b, v5.16b
        uzp1            v6.16b, v6.16b, v7.16b
        bic             v0.16b, v28.16b, v0.16b
        bic             v2.16b, v28.16b, v2.16b
        bic             v4.16b, v28.16b, v4.16b
        bic             v6.16b, v28.16b, v6.16b
        addp            v0.16b, v0.16b, v2.16b
        addp            v4.16b, v4.16b, v6.16b
        addp            v0.16b, v0.16b, v4.16b
        addp            v0.16b, v0.16b, v0.16b
        str             d0,     [x1], #8
        sub             w2,     w2,     #64
        cmp             w2,     #64
        b.ge            1b

2:
        cbz             w2,     4f
        mov             x9,     #0
        mov             x10,    #1
3:
        ldrh            w11,    [x0], #2
        cbz             w11,    35f
        orr             x9,     x9,     x10
35:
        lsl             x10,    x10,    #1
        subs            w2,     w2,     #1
        b.gt            3b
        str             x9,     [x1]
4:
        ret
endfunc
