/*
 * Copyright (c) 2024 Zhao Zhili <quinkblack@foxmail.com>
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

.macro rgb_to_yuv_load_rgb src, element=3
    .if \element == 3
        ld3             { v16.16b, v17.16b, v18.16b }, [\src]
    .else
        ld4             { v16.16b, v17.16b, v18.16b, v19.16b }, [\src]
    .endif
        uxtl            v19.8h, v16.8b             // v19: r
        uxtl            v20.8h, v17.8b             // v20: g
        uxtl            v21.8h, v18.8b             // v21: b
        uxtl2           v22.8h, v16.16b            // v22: r
        uxtl2           v23.8h, v17.16b            // v23: g
        uxtl2           v24.8h, v18.16b            // v24: b
.endm

.macro argb_to_yuv_load_rgb src
        ld4             { v16.16b, v17.16b, v18.16b, v19.16b }, [\src]
        uxtl            v21.8h, v19.8b             // v21: b
        uxtl2           v24.8h, v19.16b            // v24: b
        uxtl            v19.8h, v17.8b             // v19: r
        uxtl            v20.8h, v18.8b             // v20: g
        uxtl2           v22.8h, v17.16b            // v22: r
        uxtl2           v23.8h, v18.16b            // v23: g
.endm

.macro rgb_to_yuv_product r, g, b, dst1, dst2, dst, coef0, coef1, coef2, right_shift
        mov             \dst1\().16b, v6.16b                    // dst1 = const_offset
        mov             \dst2\().16b, v6.16b                    // dst2 = const_offset
        smlal           \dst1\().4s, \coef0\().4h, \r\().4h     // dst1 += rx * r
        smlal           \dst1\().4s, \coef1\().4h, \g\().4h     // dst1 += gx * g
        smlal           \dst1\().4s, \coef2\().4h, \b\().4h     // dst1 += bx * b
        smlal2          \dst2\().4s, \coef0\().8h, \r\().8h     // dst2 += rx * r
        smlal2          \dst2\().4s, \coef1\().8h, \g\().8h     // dst2 += gx * g
        smlal2          \dst2\().4s, \coef2\().8h, \b\().8h     // dst2 += bx * b
        sqshrn          \dst\().4h, \dst1\().4s, \right_shift   // dst_lower_half = dst1 >> right_shift
        sqshrn2         \dst\().8h, \dst2\().4s, \right_shift   // dst_higher_half = dst2 >> right_shift
.endm

.macro rgbToY_neon fmt_bgr, fmt_rgb, element, alpha_first=0
function ff_\fmt_bgr\()ToY_neon, export=1
L_\fmt_bgr\()ToY_neon:
        cmp             w4, #0                  // check width > 0
        ldp             w12, w11, [x5]          // w12: ry, w11: gy
        ldr             w10, [x5, #8]           // w10: by
        b.gt            4f
        ret
endfunc

function ff_\fmt_rgb\()ToY_neon, export=1
L_\fmt_rgb\()ToY_neon:
        cmp             w4, #0                  // check width > 0
        ldp             w10, w11, [x5]          // w10: ry, w11: gy
        ldr             w12, [x5, #8]           // w12: by
        b.le            3f
4:
        mov             w9, #256                // w9 = 1 << (RGB2YUV_SHIFT - 7)
        movk            w9, #8, lsl #16         // w9 += 32 << (RGB2YUV_SHIFT - 1)
        dup             v6.4s, w9               // w9: const_offset

        cmp             w4, #16
        dup             v0.8h, w10
        dup             v1.8h, w11
        dup             v2.8h, w12
        b.lt            15f
        .p2align 4
1:
    .if \alpha_first
        argb_to_yuv_load_rgb x1
    .else
        rgb_to_yuv_load_rgb x1, \element
    .endif
        rgb_to_yuv_product v19, v20, v21, v25, v26, v16, v0, v1, v2, #9
        rgb_to_yuv_product v22, v23, v24, v27, v28, v17, v0, v1, v2, #9
        sub             w4, w4, #16             // width -= 16
        add             x1, x1, #(16*\element)
        cmp             w4, #16                 // width >= 16 ?
        stp             q16, q17, [x0], #32     // store to dst
        b.ge            1b
15:
        cmp             w4, #8
        b.lt            16f
    .if \element == 3
        ld3             { v16.8b, v17.8b, v18.8b }, [x1], #24
    .else
        ld4             { v16.8b, v17.8b, v18.8b, v19.8b }, [x1], #32
    .endif
    .if \alpha_first
        uxtl            v21.8h, v19.8b
        uxtl            v19.8h, v17.8b
        uxtl            v20.8h, v18.8b
    .else
        uxtl            v19.8h, v16.8b
        uxtl            v20.8h, v17.8b
        uxtl            v21.8h, v18.8b
    .endif
        rgb_to_yuv_product v19, v20, v21, v25, v26, v16, v0, v1, v2, #9
        sub             w4, w4, #8
        str             q16, [x0], #16
16:
        cbz             w4, 3f
2:
    .if \alpha_first
        ldrb            w13, [x1, #1]           // w13: r
        ldrb            w14, [x1, #2]           // w14: g
        ldrb            w15, [x1, #3]           // w15: b
    .else
        ldrb            w13, [x1]               // w13: r
        ldrb            w14, [x1, #1]           // w14: g
        ldrb            w15, [x1, #2]           // w15: b
    .endif

        smaddl          x13, w13, w10, x9       // x13 = ry * r + const_offset
        smaddl          x13, w14, w11, x13      // x13 += gy * g
        smaddl          x13, w15, w12, x13      // x13 += by * b
        asr             w13, w13, #9            // x13 >>= 9
        sub             w4, w4, #1              // width--
        add             x1, x1, #\element
        strh            w13, [x0], #2           // store to dst
        cbnz            w4, 2b
3:
        ret
endfunc
.endm

rgbToY_neon bgr24, rgb24, element=3

rgbToY_neon bgra32, rgba32, element=4

rgbToY_neon abgr32, argb32, element=4, alpha_first=1

.macro rgb_set_uv_coeff half
    .if \half
        mov             w9, #512
        movk            w9, #128, lsl #16       // w9: const_offset
    .else
        mov             w9, #256
        movk            w9, #64, lsl #16        // w9: const_offset
    .endif
        dup             v0.8h, w10
        dup             v1.8h, w11
        dup             v2.8h, w12
        dup             v3.8h, w13
        dup             v4.8h, w14
        dup             v5.8h, w15
        dup             v6.4s, w9
.endm

.macro rgb_load_add_half off_r1, off_r2, off_g1, off_g2, off_b1, off_b2
        ldrb            w2, [x3, #\off_r1]     // w2: r1
        ldrb            w4, [x3, #\off_r2]     // w4: r2
        add             w2, w2, w4             // w2 = r1 + r2

        ldrb            w4, [x3, #\off_g1]     // w4: g1
        ldrb            w7, [x3, #\off_g2]     // w7: g2
        add             w4, w4, w7             // w4 = g1 + g2

        ldrb            w7, [x3, #\off_b1]     // w7: b1
        ldrb            w8, [x3, #\off_b2]     // w8: b2
        add             w7, w7, w8             // w7 = b1 + b2
.endm

.macro rgbToUV_half_neon fmt_bgr, fmt_rgb, element, alpha_first=0
function ff_\fmt_bgr\()ToUV_half_neon, export=1
        cmp             w5, #0          // check width > 0
        b.le            3f

        ldp             w12, w11, [x6, #12]
        ldp             w10, w15, [x6, #20]
        ldp             w14, w13, [x6, #28]
        b               4f
endfunc

function ff_\fmt_rgb\()ToUV_half_neon, export=1
        cmp             w5, #0          // check width > 0
        b.le            3f

        ldp             w10, w11, [x6, #12]     // w10: ru, w11: gu
        ldp             w12, w13, [x6, #20]     // w12: bu, w13: rv
        ldp             w14, w15, [x6, #28]     // w14: gv, w15: bv
4:
        mov             w9, #512
        movk            w9, #128, lsl #16       // w9: const_offset
        cmp             w5, #4
        b.lt            2f

        ins             v0.h[0], w10            // ru
        ins             v0.h[1], w11            // gu
        ins             v0.h[2], w12            // bu
        ins             v0.h[3], w13            // rv
        ins             v0.h[4], w14            // gv
        ins             v0.h[5], w15            // bv
        dup             v6.4s, w9

        cmp             w5, #16
        b.lt            15f
        .p2align 4
1:
    .if \element == 3
        ld3             { v16.16b, v17.16b, v18.16b }, [x3], #48
        ld3             { v20.16b, v21.16b, v22.16b }, [x3], #48
        uaddlp          v1.8h,  v16.16b         // r0
        uaddlp          v2.8h,  v17.16b         // g0
        uaddlp          v3.8h,  v18.16b         // b0
        uaddlp          v4.8h,  v20.16b         // r1
        uaddlp          v5.8h,  v21.16b         // g1
        uaddlp          v7.8h,  v22.16b         // b1
    .else
        ldp             q16, q17, [x3]
        ldp             q18, q19, [x3, #32]
        ldp             q20, q21, [x3, #64]
        ldp             q22, q23, [x3, #96]
        add             x3, x3, #128
        uzp1            v24.16b, v16.16b, v17.16b
        uzp2            v25.16b, v16.16b, v17.16b
        uzp1            v26.16b, v18.16b, v19.16b
        uzp2            v27.16b, v18.16b, v19.16b
        uzp1            v28.16b, v20.16b, v21.16b
        uzp2            v29.16b, v20.16b, v21.16b
        uzp1            v30.16b, v22.16b, v23.16b
        uzp2            v31.16b, v22.16b, v23.16b
      .if \alpha_first
        uzp1            v16.16b, v25.16b, v27.16b
        uzp2            v17.16b, v24.16b, v26.16b
        uzp2            v18.16b, v25.16b, v27.16b
        uzp1            v20.16b, v29.16b, v31.16b
        uzp2            v21.16b, v28.16b, v30.16b
        uzp2            v22.16b, v29.16b, v31.16b
      .else
        uzp1            v16.16b, v24.16b, v26.16b
        uzp1            v17.16b, v25.16b, v27.16b
        uzp2            v18.16b, v24.16b, v26.16b
        uzp1            v20.16b, v28.16b, v30.16b
        uzp1            v21.16b, v29.16b, v31.16b
        uzp2            v22.16b, v28.16b, v30.16b
      .endif
        uaddlp          v1.8h,  v16.16b
        uaddlp          v2.8h,  v17.16b
        uaddlp          v3.8h,  v18.16b
        uaddlp          v4.8h,  v20.16b
        uaddlp          v5.8h,  v21.16b
        uaddlp          v7.8h,  v22.16b
    .endif
        mov             v24.16b, v6.16b
        mov             v25.16b, v6.16b
        mov             v26.16b, v6.16b
        mov             v27.16b, v6.16b
        smlal           v24.4s, v1.4h, v0.h[0]
        smlal2          v25.4s, v1.8h, v0.h[0]
        smlal           v26.4s, v4.4h, v0.h[0]
        smlal2          v27.4s, v4.8h, v0.h[0]
        smlal           v24.4s, v2.4h, v0.h[1]
        smlal2          v25.4s, v2.8h, v0.h[1]
        smlal           v26.4s, v5.4h, v0.h[1]
        smlal2          v27.4s, v5.8h, v0.h[1]
        smlal           v24.4s, v3.4h, v0.h[2]
        smlal2          v25.4s, v3.8h, v0.h[2]
        smlal           v26.4s, v7.4h, v0.h[2]
        smlal2          v27.4s, v7.8h, v0.h[2]
        sqshrn          v28.4h, v24.4s, #10
        sqshrn2         v28.8h, v25.4s, #10
        sqshrn          v29.4h, v26.4s, #10
        sqshrn2         v29.8h, v27.4s, #10

        mov             v24.16b, v6.16b
        mov             v25.16b, v6.16b
        mov             v26.16b, v6.16b
        mov             v27.16b, v6.16b
        smlal           v24.4s, v1.4h, v0.h[3]
        smlal2          v25.4s, v1.8h, v0.h[3]
        smlal           v26.4s, v4.4h, v0.h[3]
        smlal2          v27.4s, v4.8h, v0.h[3]
        smlal           v24.4s, v2.4h, v0.h[4]
        smlal2          v25.4s, v2.8h, v0.h[4]
        smlal           v26.4s, v5.4h, v0.h[4]
        smlal2          v27.4s, v5.8h, v0.h[4]
        smlal           v24.4s, v3.4h, v0.h[5]
        smlal2          v25.4s, v3.8h, v0.h[5]
        smlal           v26.4s, v7.4h, v0.h[5]
        smlal2          v27.4s, v7.8h, v0.h[5]
        sqshrn          v30.4h, v24.4s, #10
        sqshrn2         v30.8h, v25.4s, #10
        sqshrn          v31.4h, v26.4s, #10
        sqshrn2         v31.8h, v27.4s, #10

        sub             w5, w5, #16
        stp             q28, q29, [x0], #32
        stp             q30, q31, [x1], #32
        cmp             w5, #16
        b.ge            1b
15:
        cmp             w5, #8
        b.lt            16f
    .if \element == 3
        ld3             { v16.16b, v17.16b, v18.16b }, [x3], #48
    .else
        ld4             { v16.16b, v17.16b, v18.16b, v19.16b }, [x3], #64
    .endif
    .if \alpha_first
        uaddlp          v1.8h, v17.16b
        uaddlp          v2.8h, v18.16b
        uaddlp          v3.8h, v19.16b
    .else
        uaddlp          v1.8h, v16.16b
        uaddlp          v2.8h, v17.16b
        uaddlp          v3.8h, v18.16b
    .endif
        mov             v24.16b, v6.16b
        mov             v25.16b, v6.16b
        mov             v26.16b, v6.16b
        mov             v27.16b, v6.16b
        smlal           v24.4s, v1.4h, v0.h[0]
        smlal2          v25.4s, v1.8h, v0.h[0]
        smlal           v26.4s, v1.4h, v0.h[3]
        smlal2          v27.4s, v1.8h, v0.h[3]
        smlal           v24.4s, v2.4h, v0.h[1]
        smlal2          v25.4s, v2.8h, v0.h[1]
        smlal           v26.4s, v2.4h, v0.h[4]
        smlal2          v27.4s, v2.8h, v0.h[4]
        smlal           v24.4s, v3.4h, v0.h[2]
        smlal2          v25.4s, v3.8h, v0.h[2]
        smlal           v26.4s, v3.4h, v0.h[5]
        smlal2          v27.4s, v3.8h, v0.h[5]
        sqshrn          v28.4h, v24.4s, #10
        sqshrn2         v28.8h, v25.4s, #10
        sqshrn          v29.4h, v26.4s, #10
        sqshrn2         v29.8h, v27.4s, #10
        sub             w5, w5, #8
        str             q28, [x0], #16
        str             q29, [x1], #16
16:
        cmp             w5, #4
        b.lt            17f
    .if \element == 3
        ld3             { v16.8b, v17.8b, v18.8b }, [x3], #24
    .else
        ld4             { v16.8b, v17.8b, v18.8b, v19.8b }, [x3], #32
    .endif
    .if \alpha_first
        uaddlp          v1.4h, v17.8b
        uaddlp          v2.4h, v18.8b
        uaddlp          v3.4h, v19.8b
    .else
        uaddlp          v1.4h, v16.8b
        uaddlp          v2.4h, v17.8b
        uaddlp          v3.4h, v18.8b
    .endif
        mov             v24.16b, v6.16b
        mov             v26.16b, v6.16b
        smlal           v24.4s, v1.4h, v0.h[0]
        smlal           v26.4s, v1.4h, v0.h[3]
        smlal           v24.4s, v2.4h, v0.h[1]
        smlal           v26.4s, v2.4h, v0.h[4]
        smlal           v24.4s, v3.4h, v0.h[2]
        smlal           v26.4s, v3.4h, v0.h[5]
        sqshrn          v28.4h, v24.4s, #10
        sqshrn          v29.4h, v26.4s, #10
        sub             w5, w5, #4
        str             d28, [x0], #8
        str             d29, [x1], #8
17:
        cbz             w5, 3f
2:
.if \alpha_first
        rgb_load_add_half 1, 5, 2, 6, 3, 7
.else
    .if \element == 3
        rgb_load_add_half 0, 3, 1, 4, 2, 5
    .else
        rgb_load_add_half 0, 4, 1, 5, 2, 6
    .endif
.endif

        smaddl          x8, w2, w10, x9         // dst_u = ru * r + const_offset
        smaddl          x8, w4, w11, x8         // dst_u += gu * g
        smaddl          x8, w7, w12, x8         // dst_u += bu * b
        asr             x8, x8, #10             // dst_u >>= 10
        strh            w8, [x0], #2            // store dst_u

        smaddl          x8, w2, w13, x9         // dst_v = rv * r + const_offset
        smaddl          x8, w4, w14, x8         // dst_v += gv * g
        smaddl          x8, w7, w15, x8         // dst_v += bv * b
        asr             x8, x8, #10             // dst_v >>= 10
        sub             w5, w5, #1
        add             x3, x3, #(2*\element)
        strh            w8, [x1], #2            // store dst_v
        cbnz            w5, 2b
3:
        ret
endfunc
.endm

rgbToUV_half_neon bgr24, rgb24, element=3

rgbToUV_half_neon bgra32, rgba32, element=4

rgbToUV_half_neon abgr32, argb32, element=4, alpha_first=1

.macro rgbToUV_neon fmt_bgr, fmt_rgb, element, alpha_first=0
function ff_\fmt_bgr\()ToUV_neon, export=1
L_\fmt_bgr\()ToUV_neon:
        cmp             w5, #0                  // check width > 0
        b.le            3f

        ldp             w12, w11, [x6, #12]
        ldp             w10, w15, [x6, #20]
        ldp             w14, w13, [x6, #28]
        b               4f
endfunc

function ff_\fmt_rgb\()ToUV_neon, export=1
L_\fmt_rgb\()ToUV_neon:
        cmp             w5, #0                  // check width > 0
        b.le            3f

        ldp             w10, w11, [x6, #12]     // w10: ru, w11: gu
        ldp             w12, w13, [x6, #20]     // w12: bu, w13: rv
        ldp             w14, w15, [x6, #28]     // w14: gv, w15: bv
4:
        cmp             w5, #16
        rgb_set_uv_coeff half=0
        b.lt            15f
        .p2align 4
1:
    .if \alpha_first
        argb_to_yuv_load_rgb x3
    .else
        rgb_to_yuv_load_rgb x3, \element
    .endif
        rgb_to_yuv_product v19, v20, v21, v25, v26, v16, v0, v1, v2, #9
        rgb_to_yuv_product v22, v23, v24, v27, v28, v17, v0, v1, v2, #9
        rgb_to_yuv_product v19, v20, v21, v25, v26, v18, v3, v4, v5, #9
        rgb_to_yuv_product v22, v23, v24, v27, v28, v19, v3, v4, v5, #9
        sub             w5, w5, #16
        add             x3, x3, #(16*\element)
        cmp             w5, #16
        stp             q16, q17, [x0], #32     // store to dst_u
        stp             q18, q19, [x1], #32     // store to dst_v
        b.ge            1b
15:
        cmp             w5, #8
        b.lt            16f
    .if \element == 3
        ld3             { v16.8b, v17.8b, v18.8b }, [x3], #24
    .else
        ld4             { v16.8b, v17.8b, v18.8b, v19.8b }, [x3], #32
    .endif
    .if \alpha_first
        uxtl            v21.8h, v19.8b
        uxtl            v19.8h, v17.8b
        uxtl            v20.8h, v18.8b
    .else
        uxtl            v19.8h, v16.8b
        uxtl            v20.8h, v17.8b
        uxtl            v21.8h, v18.8b
    .endif
        rgb_to_yuv_product v19, v20, v21, v25, v26, v16, v0, v1, v2, #9
        rgb_to_yuv_product v19, v20, v21, v25, v26, v18, v3, v4, v5, #9
        sub             w5, w5, #8
        str             q16, [x0], #16
        str             q18, [x1], #16
16:
        cbz             w5, 3f
2:
    .if \alpha_first
        ldrb            w16, [x3, #1]           // w16: r
        ldrb            w17, [x3, #2]           // w17: g
        ldrb            w4, [x3, #3]            // w4: b
    .else
        ldrb            w16, [x3]               // w16: r
        ldrb            w17, [x3, #1]           // w17: g
        ldrb            w4, [x3, #2]            // w4: b
    .endif

        smaddl          x8, w16, w10, x9        // x8 = ru * r + const_offset
        smaddl          x8, w17, w11, x8        // x8 += gu * g
        smaddl          x8, w4, w12, x8         // x8 += bu * b
        asr             w8, w8, #9              // x8 >>= 9
        strh            w8, [x0], #2            // store to dst_u

        smaddl          x8, w16, w13, x9        // x8 = rv * r + const_offset
        smaddl          x8, w17, w14, x8        // x8 += gv * g
        smaddl          x8, w4, w15, x8         // x8 += bv * b
        asr             w8, w8, #9              // x8 >>= 9
        sub             w5, w5, #1              // width--
        add             x3, x3, #\element
        strh            w8, [x1], #2            // store to dst_v
        cbnz            w5, 2b
3:
        ret
endfunc
.endm

rgbToUV_neon bgr24, rgb24, element=3

rgbToUV_neon bgra32, rgba32, element=4

rgbToUV_neon abgr32, argb32, element=4, alpha_first=1

#if HAVE_DOTPROD
ENABLE_DOTPROD

// Sliding-window 2-reg tbl masks to unpack 16 RGB24 pixels (48B in 3 q regs)
// into 4 q regs of [c0, c1, c2, 0] (out-of-range index 128 yields 0).
const rgb24_to_4b_tbl, align=4
        .byte  0,  1,  2, 128,  3,  4,  5, 128,  6,  7,  8, 128,  9, 10, 11, 128
        .byte 12, 13, 14, 128, 15, 16, 17, 128, 18, 19, 20, 128, 21, 22, 23, 128
        .byte  8,  9, 10, 128, 11, 12, 13, 128, 14, 15, 16, 128, 17, 18, 19, 128
        .byte  4,  5,  6, 128,  7,  8,  9, 128, 10, 11, 12, 128, 13, 14, 15, 128
endconst

.macro rgbToY_neon_dotprod fmt_bgr, fmt_rgb, alpha_first=0
function ff_\fmt_bgr\()ToY_neon_dotprod, export=1
        cmp             w4, #16
        b.lt            L_\fmt_bgr\()ToY_neon
        ldp             w12, w11, [x5]          // w12: ry, w11: gy
        ldr             w10, [x5, #8]           // w10: by
        b               4f
endfunc

function ff_\fmt_rgb\()ToY_neon_dotprod, export=1
        cmp             w4, #16
        b.lt            L_\fmt_rgb\()ToY_neon
        ldp             w10, w11, [x5]          // w10: ry, w11: gy
        ldr             w12, [x5, #8]           // w12: by
4:
        mov             w9, #256                // w9 = 1 << (RGB2YUV_SHIFT - 7)
        movk            w9, #8, lsl #16         // w9 += 32 << (RGB2YUV_SHIFT - 1)
        dup             v6.4s, w9               // w9: const_offset
        lsr             w6, w10, #8
        lsr             w7, w11, #8
        lsr             w8, w12, #8
    .if \alpha_first
        mov             w2, #0
        bfi             w2, w10, #8,  #8
        bfi             w2, w11, #16, #8
        bfi             w2, w12, #24, #8
        dup             v0.4s, w2               // v0: [0, r_lo, g_lo, b_lo]
        mov             w2, #0
        bfi             w2, w6,  #8,  #8
        bfi             w2, w7,  #16, #8
        bfi             w2, w8,  #24, #8
        dup             v1.4s, w2               // v1: [0, r_hi, g_hi, b_hi]
    .else
        mov             w2, #0
        bfi             w2, w10, #0,  #8
        bfi             w2, w11, #8,  #8
        bfi             w2, w12, #16, #8
        dup             v0.4s, w2               // v0: [r_lo, g_lo, b_lo, 0]
        mov             w2, #0
        bfi             w2, w6,  #0,  #8
        bfi             w2, w7,  #8,  #8
        bfi             w2, w8,  #16, #8
        dup             v1.4s, w2               // v1: [r_hi, g_hi, b_hi, 0]
    .endif
        .p2align 4
1:
        ld1             { v16.16b, v17.16b, v18.16b, v19.16b }, [x1], #64
        sub             w4, w4, #16             // width -= 16

        mov             v2.16b, v6.16b
        mov             v3.16b, v6.16b
        mov             v4.16b, v6.16b
        mov             v5.16b, v6.16b
        cmp             w4, #16                 // width >= 16 ?

        udot            v2.4s, v16.16b, v0.16b
        udot            v3.4s, v17.16b, v0.16b
        udot            v4.4s, v18.16b, v0.16b
        udot            v5.4s, v19.16b, v0.16b

        ushr            v2.4s, v2.4s, #8
        ushr            v3.4s, v3.4s, #8
        ushr            v4.4s, v4.4s, #8
        ushr            v5.4s, v5.4s, #8

        udot            v2.4s, v16.16b, v1.16b
        udot            v3.4s, v17.16b, v1.16b
        udot            v4.4s, v18.16b, v1.16b
        udot            v5.4s, v19.16b, v1.16b

        sqshrn          v16.4h, v2.4s, #1
        sqshrn2         v16.8h, v3.4s, #1
        sqshrn          v17.4h, v4.4s, #1
        sqshrn2         v17.8h, v5.4s, #1

        stp             q16, q17, [x0], #32     // store to dst
        b.ge            1b
        cmp             w4, #8
        b.lt            16f
        ldp             q16, q17, [x1], #32
        mov             v2.16b, v6.16b
        mov             v3.16b, v6.16b
        sub             w4, w4, #8
        udot            v2.4s, v16.16b, v0.16b
        udot            v3.4s, v17.16b, v0.16b
        ushr            v2.4s, v2.4s, #8
        ushr            v3.4s, v3.4s, #8
        udot            v2.4s, v16.16b, v1.16b
        udot            v3.4s, v17.16b, v1.16b
        sqshrn          v16.4h, v2.4s, #1
        sqshrn2         v16.8h, v3.4s, #1
        str             q16, [x0], #16
16:
        cmp             w4, #4
        b.lt            17f
        ldr             q16, [x1], #16
        mov             v2.16b, v6.16b
        sub             w4, w4, #4
        udot            v2.4s, v16.16b, v0.16b
        ushr            v2.4s, v2.4s, #8
        udot            v2.4s, v16.16b, v1.16b
        sqshrn          v16.4h, v2.4s, #1
        str             d16, [x0], #8
17:
        cbz             w4, 3f
2:
    .if \alpha_first
        ldrb            w13, [x1, #1]
        ldrb            w14, [x1, #2]
        ldrb            w15, [x1, #3]
    .else
        ldrb            w13, [x1]
        ldrb            w14, [x1, #1]
        ldrb            w15, [x1, #2]
    .endif
        smaddl          x13, w13, w10, x9
        smaddl          x13, w14, w11, x13
        smaddl          x13, w15, w12, x13
        asr             w13, w13, #9
        sub             w4, w4, #1
        add             x1, x1, #4
        strh            w13, [x0], #2
        cbnz            w4, 2b
3:
        ret
endfunc
.endm

rgbToY_neon_dotprod bgra32, rgba32, alpha_first=0
rgbToY_neon_dotprod abgr32, argb32, alpha_first=1

.macro rgb24ToY_neon_dotprod fmt_bgr, fmt_rgb
function ff_\fmt_bgr\()ToY_neon_dotprod, export=1
        cmp             w4, #16
        b.lt            L_\fmt_bgr\()ToY_neon
        ldp             w12, w11, [x5]
        ldr             w10, [x5, #8]
        b               4f
endfunc

function ff_\fmt_rgb\()ToY_neon_dotprod, export=1
        cmp             w4, #16
        b.lt            L_\fmt_rgb\()ToY_neon
        ldp             w10, w11, [x5]
        ldr             w12, [x5, #8]
4:
        mov             w9, #256
        movk            w9, #8, lsl #16
        dup             v6.4s, w9
        lsr             w6, w10, #8
        lsr             w7, w11, #8
        lsr             w8, w12, #8
        mov             w2, #0
        bfi             w2, w10, #0,  #8
        bfi             w2, w11, #8,  #8
        bfi             w2, w12, #16, #8
        dup             v0.4s, w2               // [c0_lo, c1_lo, c2_lo, 0]
        mov             w2, #0
        bfi             w2, w6,  #0,  #8
        bfi             w2, w7,  #8,  #8
        bfi             w2, w8,  #16, #8
        dup             v1.4s, w2               // [c0_hi, c1_hi, c2_hi, 0]

        movrel          x5, rgb24_to_4b_tbl
        ldp             q24, q25, [x5]
        ldp             q26, q27, [x5, #32]
        .p2align 4
1:
        ldp             q16, q17, [x1]
        ldr             q18, [x1, #32]
        add             x1, x1, #48
        sub             w4, w4, #16

        tbl             v20.16b, {v16.16b},           v24.16b
        tbl             v21.16b, {v16.16b, v17.16b},  v25.16b
        tbl             v22.16b, {v17.16b, v18.16b},  v26.16b
        tbl             v23.16b, {v18.16b},           v27.16b

        mov             v2.16b, v6.16b
        mov             v3.16b, v6.16b
        mov             v4.16b, v6.16b
        mov             v5.16b, v6.16b
        cmp             w4, #16

        udot            v2.4s, v20.16b, v0.16b
        udot            v3.4s, v21.16b, v0.16b
        udot            v4.4s, v22.16b, v0.16b
        udot            v5.4s, v23.16b, v0.16b

        ushr            v2.4s, v2.4s, #8
        ushr            v3.4s, v3.4s, #8
        ushr            v4.4s, v4.4s, #8
        ushr            v5.4s, v5.4s, #8

        udot            v2.4s, v20.16b, v1.16b
        udot            v3.4s, v21.16b, v1.16b
        udot            v4.4s, v22.16b, v1.16b
        udot            v5.4s, v23.16b, v1.16b

        sqshrn          v16.4h, v2.4s, #1
        sqshrn2         v16.8h, v3.4s, #1
        sqshrn          v17.4h, v4.4s, #1
        sqshrn2         v17.8h, v5.4s, #1

        stp             q16, q17, [x0], #32
        b.ge            1b
        cmp             w4, #8
        b.lt            16f
        ldr             q16, [x1]
        ldr             d17, [x1, #16]
        add             x1, x1, #24
        sub             w4, w4, #8
        tbl             v20.16b, {v16.16b},          v24.16b
        tbl             v21.16b, {v16.16b, v17.16b}, v25.16b
        mov             v2.16b, v6.16b
        mov             v3.16b, v6.16b
        udot            v2.4s, v20.16b, v0.16b
        udot            v3.4s, v21.16b, v0.16b
        ushr            v2.4s, v2.4s, #8
        ushr            v3.4s, v3.4s, #8
        udot            v2.4s, v20.16b, v1.16b
        udot            v3.4s, v21.16b, v1.16b
        sqshrn          v16.4h, v2.4s, #1
        sqshrn2         v16.8h, v3.4s, #1
        str             q16, [x0], #16
16:
        cbz             w4, 3f
2:
        ldrb            w13, [x1]
        ldrb            w14, [x1, #1]
        ldrb            w15, [x1, #2]
        smaddl          x13, w13, w10, x9
        smaddl          x13, w14, w11, x13
        smaddl          x13, w15, w12, x13
        asr             w13, w13, #9
        sub             w4, w4, #1
        add             x1, x1, #3
        strh            w13, [x0], #2
        cbnz            w4, 2b
3:
        ret
endfunc
.endm

rgb24ToY_neon_dotprod bgr24, rgb24

// Exact signed-16-bit decomposition c = (c_hi_s8 << 8) + c_lo_s8 for sdot
// on bias-flipped signed pixel bytes p' = p ^ 0x80 = p - 128.
// Valid for all |c| <= 32639 (all swscale RGB->YUV matrices are <= 24000).
.macro pack_sdot_coeffs c0, c1, c2, vlo, vhi, alpha_first
        sxtb            w2,  \c0
        sxtb            w4,  \c1
        sxtb            w7,  \c2
        sub             w8,  \c0, w2
        sub             w16, \c1, w4
        sub             w17, \c2, w7
        asr             w8,  w8,  #8
        asr             w16, w16, #8
        asr             w17, w17, #8
        mov             w6,  #0
    .if \alpha_first
        bfi             w6,  w2,  #8,  #8
        bfi             w6,  w4,  #16, #8
        bfi             w6,  w7,  #24, #8
        dup             \vlo\().4s, w6
        mov             w6,  #0
        bfi             w6,  w8,  #8,  #8
        bfi             w6,  w16, #16, #8
        bfi             w6,  w17, #24, #8
        dup             \vhi\().4s, w6
    .else
        bfi             w6,  w2,  #0,  #8
        bfi             w6,  w4,  #8,  #8
        bfi             w6,  w7,  #16, #8
        dup             \vlo\().4s, w6
        mov             w6,  #0
        bfi             w6,  w8,  #0,  #8
        bfi             w6,  w16, #8,  #8
        bfi             w6,  w17, #16, #8
        dup             \vhi\().4s, w6
    .endif
.endm

.macro rgbToUV_neon_dotprod fmt_bgr, fmt_rgb, alpha_first=0
function ff_\fmt_bgr\()ToUV_neon_dotprod, export=1
        cmp             w5, #16
        b.lt            L_\fmt_bgr\()ToUV_neon
        ldp             w12, w11, [x6, #12]
        ldp             w10, w15, [x6, #20]
        ldp             w14, w13, [x6, #28]
        b               4f
endfunc

function ff_\fmt_rgb\()ToUV_neon_dotprod, export=1
        cmp             w5, #16
        b.lt            L_\fmt_rgb\()ToUV_neon
        ldp             w10, w11, [x6, #12]     // ru, gu
        ldp             w12, w13, [x6, #20]     // bu, rv
        ldp             w14, w15, [x6, #28]     // gv, bv
4:
        mov             w9, #256
        movk            w9, #64, lsl #16        // const_offset = (64 << 16) + 256

        pack_sdot_coeffs w10, w11, w12, v0, v1, \alpha_first
        pack_sdot_coeffs w13, w14, w15, v2, v3, \alpha_first

        add             w8, w10, w11
        add             w8, w8,  w12
        add             w8, w9,  w8, lsl #7     // off_u = const_offset + 128*(ru+gu+bu)
        dup             v6.4s, w8

        add             w8, w13, w14
        add             w8, w8,  w15
        add             w8, w9,  w8, lsl #7     // off_v = const_offset + 128*(rv+gv+bv)
        dup             v7.4s, w8

        movi            v4.16b, #0x80
        .p2align 4
1:
        ld1             { v16.16b, v17.16b, v18.16b, v19.16b }, [x3], #64
        sub             w5, w5, #16
        eor             v16.16b, v16.16b, v4.16b
        eor             v17.16b, v17.16b, v4.16b
        eor             v18.16b, v18.16b, v4.16b
        eor             v19.16b, v19.16b, v4.16b

        mov             v20.16b, v6.16b
        mov             v21.16b, v6.16b
        mov             v22.16b, v6.16b
        mov             v23.16b, v6.16b
        mov             v24.16b, v7.16b
        mov             v25.16b, v7.16b
        mov             v26.16b, v7.16b
        mov             v27.16b, v7.16b

        sdot            v20.4s, v16.16b, v0.16b
        sdot            v21.4s, v17.16b, v0.16b
        sdot            v22.4s, v18.16b, v0.16b
        sdot            v23.4s, v19.16b, v0.16b
        sdot            v24.4s, v16.16b, v2.16b
        sdot            v25.4s, v17.16b, v2.16b
        sdot            v26.4s, v18.16b, v2.16b
        sdot            v27.4s, v19.16b, v2.16b

        sshr            v20.4s, v20.4s, #8
        sshr            v21.4s, v21.4s, #8
        sshr            v22.4s, v22.4s, #8
        sshr            v23.4s, v23.4s, #8
        sshr            v24.4s, v24.4s, #8
        sshr            v25.4s, v25.4s, #8
        sshr            v26.4s, v26.4s, #8
        sshr            v27.4s, v27.4s, #8

        sdot            v20.4s, v16.16b, v1.16b
        sdot            v21.4s, v17.16b, v1.16b
        sdot            v22.4s, v18.16b, v1.16b
        sdot            v23.4s, v19.16b, v1.16b
        sdot            v24.4s, v16.16b, v3.16b
        sdot            v25.4s, v17.16b, v3.16b
        sdot            v26.4s, v18.16b, v3.16b
        sdot            v27.4s, v19.16b, v3.16b

        sqshrn          v28.4h, v20.4s, #1
        sqshrn2         v28.8h, v21.4s, #1
        sqshrn          v29.4h, v22.4s, #1
        sqshrn2         v29.8h, v23.4s, #1
        sqshrn          v30.4h, v24.4s, #1
        sqshrn2         v30.8h, v25.4s, #1
        sqshrn          v31.4h, v26.4s, #1
        sqshrn2         v31.8h, v27.4s, #1

        cmp             w5, #16
        stp             q28, q29, [x0], #32
        stp             q30, q31, [x1], #32
        b.ge            1b
        cmp             w5, #8
        b.lt            16f
        ldp             q16, q17, [x3], #32
        sub             w5, w5, #8
        eor             v16.16b, v16.16b, v4.16b
        eor             v17.16b, v17.16b, v4.16b
        mov             v20.16b, v6.16b
        mov             v21.16b, v6.16b
        mov             v24.16b, v7.16b
        mov             v25.16b, v7.16b
        sdot            v20.4s, v16.16b, v0.16b
        sdot            v21.4s, v17.16b, v0.16b
        sdot            v24.4s, v16.16b, v2.16b
        sdot            v25.4s, v17.16b, v2.16b
        sshr            v20.4s, v20.4s, #8
        sshr            v21.4s, v21.4s, #8
        sshr            v24.4s, v24.4s, #8
        sshr            v25.4s, v25.4s, #8
        sdot            v20.4s, v16.16b, v1.16b
        sdot            v21.4s, v17.16b, v1.16b
        sdot            v24.4s, v16.16b, v3.16b
        sdot            v25.4s, v17.16b, v3.16b
        sqshrn          v28.4h, v20.4s, #1
        sqshrn2         v28.8h, v21.4s, #1
        sqshrn          v30.4h, v24.4s, #1
        sqshrn2         v30.8h, v25.4s, #1
        str             q28, [x0], #16
        str             q30, [x1], #16
16:
        cbz             w5, 3f
2:
    .if \alpha_first
        ldrb            w16, [x3, #1]
        ldrb            w17, [x3, #2]
        ldrb            w4,  [x3, #3]
    .else
        ldrb            w16, [x3]
        ldrb            w17, [x3, #1]
        ldrb            w4,  [x3, #2]
    .endif
        smaddl          x8, w16, w10, x9
        smaddl          x8, w17, w11, x8
        smaddl          x8, w4,  w12, x8
        asr             w8, w8, #9
        strh            w8, [x0], #2

        smaddl          x8, w16, w13, x9
        smaddl          x8, w17, w14, x8
        smaddl          x8, w4,  w15, x8
        asr             w8, w8, #9
        sub             w5, w5, #1
        add             x3, x3, #4
        strh            w8, [x1], #2
        cbnz            w5, 2b
3:
        ret
endfunc
.endm

rgbToUV_neon_dotprod bgra32, rgba32, alpha_first=0
rgbToUV_neon_dotprod abgr32, argb32, alpha_first=1

DISABLE_DOTPROD
#endif

/*
 * P010LE / P012LE / P016LE semi-planar 10/12/16-bit NEON input readers
 * (accelerates VideoToolbox / D3D11VA / VAAPI native P010LE frames on ARM64).
 */
.macro p01x_to_y_neon name, shift
function ff_\name\()LEToY_neon, export=1
        cmp             w4, #0
        b.le            3f
        cmp             w4, #16
        b.lt            2f
1:
        ld1             {v0.8h, v1.8h}, [x1], #32
        sub             w4, w4, #16
        ushr            v0.8h, v0.8h, #\shift
        ushr            v1.8h, v1.8h, #\shift
        st1             {v0.8h, v1.8h}, [x0], #32
        cmp             w4, #16
        b.ge            1b
2:
        cmp             w4, #8
        b.lt            4f
        ld1             {v0.8h}, [x1], #16
        sub             w4, w4, #8
        ushr            v0.8h, v0.8h, #\shift
        st1             {v0.8h}, [x0], #16
4:
        cbz             w4, 3f
5:
        ldrh            w9, [x1], #2
        subs            w4, w4, #1
        lsr             w9, w9, #\shift
        strh            w9, [x0], #2
        b.gt            5b
3:
        ret
endfunc
.endm

.macro p01x_to_uv_neon name, shift
function ff_\name\()LEToUV_neon, export=1
        cmp             w5, #0
        b.le            3f
        cmp             w5, #16
        b.lt            2f
1:
        ld2             {v0.8h, v1.8h}, [x3], #32
        ld2             {v2.8h, v3.8h}, [x3], #32
        sub             w5, w5, #16
    .if \shift > 0
        ushr            v0.8h, v0.8h, #\shift
        ushr            v1.8h, v1.8h, #\shift
        ushr            v2.8h, v2.8h, #\shift
        ushr            v3.8h, v3.8h, #\shift
    .endif
        stp             q0, q2, [x0], #32
        stp             q1, q3, [x1], #32
        cmp             w5, #16
        b.ge            1b
2:
        cmp             w5, #8
        b.lt            4f
        ld2             {v0.8h, v1.8h}, [x3], #32
        sub             w5, w5, #8
    .if \shift > 0
        ushr            v0.8h, v0.8h, #\shift
        ushr            v1.8h, v1.8h, #\shift
    .endif
        st1             {v0.8h}, [x0], #16
        st1             {v1.8h}, [x1], #16
4:
        cbz             w5, 3f
5:
        ldrh            w9,  [x3], #2
        ldrh            w10, [x3], #2
        subs            w5, w5, #1
    .if \shift > 0
        lsr             w9,  w9,  #\shift
        lsr             w10, w10, #\shift
    .endif
        strh            w9,  [x0], #2
        strh            w10, [x1], #2
        b.gt            5b
3:
        ret
endfunc
.endm

p01x_to_y_neon  p010, 6
p01x_to_y_neon  p012, 4
p01x_to_uv_neon p010, 6
p01x_to_uv_neon p012, 4
p01x_to_uv_neon p016, 0

/*
 * Planar RGB (8/9/10/12/14/16/f32 LE & BE) to Y / UV / A NEON input readers.
 * - Zero callee-saved spills (pure caller-saved v0..v7, v16..v31) + 8px NEON tail
 *   so small widths (w=8, 24) beat Clang auto-vec (zero alias checks).
 * - Fast 16x16->32 smlal path when coeffs fit in int16_t (100% of real FFmpeg
 *   matrices; uses exact p = (p ^ 0x8000) + 32768 identity for 16-bit inputs).
 * - Full 32-bit modular path with tbl zero-extension (8-bit) and lane-indexed
 *   mul/mla + constant shrn for arbitrary 32-bit checkasm coefficients.
 */

const planar_rgb_tbl_u8_to_u32, align=4
        .byte 0, 255, 255, 255,  1, 255, 255, 255,  2, 255, 255, 255,  3, 255, 255, 255
        .byte 4, 255, 255, 255,  5, 255, 255, 255,  6, 255, 255, 255,  7, 255, 255, 255
        .byte 8, 255, 255, 255,  9, 255, 255, 255, 10, 255, 255, 255, 11, 255, 255, 255
        .byte 12,255, 255, 255, 13, 255, 255, 255, 14, 255, 255, 255, 15, 255, 255, 255
endconst

// void ff_planar_rgb_to_y_neon(uint8_t *dst, const uint8_t *src[4], int w, int32_t *rgb2yuv, void *opq)
function ff_planar_rgb_to_y_neon, export=1
        cmp             w2, #0
        b.le            3f
        ldp             x5, x6, [x1, #0]        // x5 = G, x6 = B
        ldr             x7,     [x1, #16]       // x7 = R
        ldp             w10, w11, [x3, #0]      // w10 = ry, w11 = gy
        ldr             w12,      [x3, #8]      // w12 = by
        mov             w9, #0x0100
        movk            w9, #8, lsl #16         // 0x801 << 8
        cmp             w2, #8
        b.lt            20f

        // Check if ry, gy, by all fit in int16_t (true for all real RGB->YUV matrices)
        sxth            w13, w10
        sxth            w14, w11
        sxth            w15, w12
        eor             w13, w13, w10
        eor             w14, w14, w11
        eor             w15, w15, w12
        orr             w13, w13, w14
        orr             w13, w13, w15
        cbnz            w13, 10f

        // Fast 16x16->32 smlal path
        ins             v0.h[0], w10
        ins             v0.h[1], w11
        ins             v0.h[2], w12
        dup             v3.4s, w9
        subs            w2, w2, #16
        b.lt            18f
1:
        ldr             q4, [x5], #16           // G[0..15]
        ldr             q5, [x6], #16           // B[0..15]
        ldr             q6, [x7], #16           // R[0..15]
        uxtl            v16.8h, v4.8b
        uxtl2           v17.8h, v4.16b
        uxtl            v18.8h, v5.8b
        uxtl2           v19.8h, v5.16b
        uxtl            v20.8h, v6.8b
        uxtl2           v21.8h, v6.16b
        mov             v22.16b, v3.16b
        mov             v23.16b, v3.16b
        mov             v24.16b, v3.16b
        mov             v25.16b, v3.16b
        smlal           v22.4s, v16.4h, v0.h[1]
        smlal2          v23.4s, v16.8h, v0.h[1]
        smlal           v24.4s, v17.4h, v0.h[1]
        smlal2          v25.4s, v17.8h, v0.h[1]
        smlal           v22.4s, v18.4h, v0.h[2]
        smlal2          v23.4s, v18.8h, v0.h[2]
        smlal           v24.4s, v19.4h, v0.h[2]
        smlal2          v25.4s, v19.8h, v0.h[2]
        smlal           v22.4s, v20.4h, v0.h[0]
        smlal2          v23.4s, v20.8h, v0.h[0]
        smlal           v24.4s, v21.4h, v0.h[0]
        smlal2          v25.4s, v21.8h, v0.h[0]
        shrn            v26.4h, v22.4s, #9
        shrn2           v26.8h, v23.4s, #9
        shrn            v27.4h, v24.4s, #9
        shrn2           v27.8h, v25.4s, #9
        subs            w2, w2, #16
        stp             q26, q27, [x0], #32
        b.ge            1b
18:
        adds            w2, w2, #16
        cmp             w2, #8
        b.lt            20f
        ldr             d4, [x5], #8
        ldr             d5, [x6], #8
        ldr             d6, [x7], #8
        uxtl            v16.8h, v4.8b
        uxtl            v18.8h, v5.8b
        uxtl            v20.8h, v6.8b
        mov             v22.16b, v3.16b
        mov             v23.16b, v3.16b
        smlal           v22.4s, v16.4h, v0.h[1]
        smlal2          v23.4s, v16.8h, v0.h[1]
        smlal           v22.4s, v18.4h, v0.h[2]
        smlal2          v23.4s, v18.8h, v0.h[2]
        smlal           v22.4s, v20.4h, v0.h[0]
        smlal2          v23.4s, v20.8h, v0.h[0]
        shrn            v26.4h, v22.4s, #9
        shrn2           v26.8h, v23.4s, #9
        sub             w2, w2, #8
        str             q26, [x0], #16
        b               20f

        // Full 32-bit modular path (tbl u8->u32 + lane-indexed mul/mla + shrn #9)
10:
        ldr             d0, [x3, #0]            // v0.s[0]=ry, v0.s[1]=gy
        ins             v0.s[2], w12            // v0.s[2]=by
        dup             v1.4s, w9
        movrel          x13, planar_rgb_tbl_u8_to_u32
        ldp             q2, q3, [x13, #0]
        ldp             q4, q5, [x13, #32]
        subs            w2, w2, #16
        b.lt            19f
11:
        ldr             q6,  [x5], #16          // G
        ldr             q7,  [x6], #16          // B
        ldr             q16, [x7], #16          // R
        tbl             v17.16b, {v6.16b},  v2.16b
        tbl             v18.16b, {v6.16b},  v3.16b
        tbl             v19.16b, {v6.16b},  v4.16b
        tbl             v20.16b, {v6.16b},  v5.16b
        tbl             v21.16b, {v7.16b},  v2.16b
        tbl             v22.16b, {v7.16b},  v3.16b
        tbl             v23.16b, {v7.16b},  v4.16b
        tbl             v24.16b, {v7.16b},  v5.16b
        tbl             v25.16b, {v16.16b}, v2.16b
        tbl             v26.16b, {v16.16b}, v3.16b
        tbl             v27.16b, {v16.16b}, v4.16b
        tbl             v28.16b, {v16.16b}, v5.16b
        mul             v17.4s, v17.4s, v0.s[1]
        mul             v18.4s, v18.4s, v0.s[1]
        mul             v19.4s, v19.4s, v0.s[1]
        mul             v20.4s, v20.4s, v0.s[1]
        mla             v17.4s, v21.4s, v0.s[2]
        mla             v18.4s, v22.4s, v0.s[2]
        mla             v19.4s, v23.4s, v0.s[2]
        mla             v20.4s, v24.4s, v0.s[2]
        mla             v17.4s, v25.4s, v0.s[0]
        mla             v18.4s, v26.4s, v0.s[0]
        mla             v19.4s, v27.4s, v0.s[0]
        mla             v20.4s, v28.4s, v0.s[0]
        add             v17.4s, v17.4s, v1.4s
        add             v18.4s, v18.4s, v1.4s
        add             v19.4s, v19.4s, v1.4s
        add             v20.4s, v20.4s, v1.4s
        shrn            v29.4h, v17.4s, #9
        shrn2           v29.8h, v18.4s, #9
        shrn            v30.4h, v19.4s, #9
        shrn2           v30.8h, v20.4s, #9
        subs            w2, w2, #16
        stp             q29, q30, [x0], #32
        b.ge            11b
19:
        adds            w2, w2, #16
        cmp             w2, #8
        b.lt            20f
        ldr             d6,  [x5], #8
        ldr             d7,  [x6], #8
        ldr             d16, [x7], #8
        tbl             v17.16b, {v6.16b},  v2.16b
        tbl             v18.16b, {v6.16b},  v3.16b
        tbl             v21.16b, {v7.16b},  v2.16b
        tbl             v22.16b, {v7.16b},  v3.16b
        tbl             v25.16b, {v16.16b}, v2.16b
        tbl             v26.16b, {v16.16b}, v3.16b
        mul             v17.4s, v17.4s, v0.s[1]
        mul             v18.4s, v18.4s, v0.s[1]
        mla             v17.4s, v21.4s, v0.s[2]
        mla             v18.4s, v22.4s, v0.s[2]
        mla             v17.4s, v25.4s, v0.s[0]
        mla             v18.4s, v26.4s, v0.s[0]
        add             v17.4s, v17.4s, v1.4s
        add             v18.4s, v18.4s, v1.4s
        shrn            v29.4h, v17.4s, #9
        shrn2           v29.8h, v18.4s, #9
        sub             w2, w2, #8
        str             q29, [x0], #16
20:
        cbz             w2, 3f
2:
        ldrb            w13, [x5], #1           // g
        ldrb            w14, [x6], #1           // b
        ldrb            w15, [x7], #1           // r
        madd            w16, w10, w15, w9
        madd            w16, w11, w13, w16
        madd            w16, w12, w14, w16
        asr             w16, w16, #9
        strh            w16, [x0], #2
        subs            w2, w2, #1
        b.gt            2b
3:
        ret
endfunc

// void ff_planar_rgb_to_uv_neon(uint8_t *dstU, uint8_t *dstV, const uint8_t *src[4], int w, int32_t *rgb2yuv, void *opq)
function ff_planar_rgb_to_uv_neon, export=1
        cmp             w3, #0
        b.le            3f
        ldp             x5, x6, [x2, #0]        // x5 = G, x6 = B
        ldr             x7,     [x2, #16]       // x7 = R
        ldp             w10, w11, [x4, #12]     // ru, gu
        ldp             w12, w13, [x4, #20]     // bu, rv
        ldp             w14, w15, [x4, #28]     // gv, bv
        mov             w9, #0x0100
        movk            w9, #0x40, lsl #16      // 0x4001 << 8
        cmp             w3, #8
        b.lt            20f

        sxth            w2,  w10
        sxth            w8,  w11
        sxth            w16, w12
        eor             w2,  w2,  w10
        eor             w8,  w8,  w11
        eor             w16, w16, w12
        orr             w2,  w2,  w8
        orr             w2,  w2,  w16
        sxth            w8,  w13
        sxth            w16, w14
        sxth            w17, w15
        eor             w8,  w8,  w13
        eor             w16, w16, w14
        eor             w17, w17, w15
        orr             w2,  w2,  w8
        orr             w2,  w2,  w16
        orr             w2,  w2,  w17
        cbnz            w2,  10f

        // Fast 16x16->32 smlal path
        ins             v0.h[0], w10
        ins             v0.h[1], w11
        ins             v0.h[2], w12
        ins             v0.h[3], w13
        ins             v0.h[4], w14
        ins             v0.h[5], w15
        dup             v6.4s, w9
        subs            w3, w3, #16
        b.lt            18f
1:
        ldr             q1, [x5], #16           // G[0..15]
        ldr             q2, [x6], #16           // B[0..15]
        ldr             q3, [x7], #16           // R[0..15]
        uxtl            v16.8h, v1.8b
        uxtl2           v17.8h, v1.16b
        uxtl            v18.8h, v2.8b
        uxtl2           v19.8h, v2.16b
        uxtl            v20.8h, v3.8b
        uxtl2           v21.8h, v3.16b

        mov             v22.16b, v6.16b
        mov             v23.16b, v6.16b
        mov             v24.16b, v6.16b
        mov             v25.16b, v6.16b
        smlal           v22.4s, v20.4h, v0.h[0]
        smlal2          v23.4s, v20.8h, v0.h[0]
        smlal           v24.4s, v21.4h, v0.h[0]
        smlal2          v25.4s, v21.8h, v0.h[0]
        smlal           v22.4s, v16.4h, v0.h[1]
        smlal2          v23.4s, v16.8h, v0.h[1]
        smlal           v24.4s, v17.4h, v0.h[1]
        smlal2          v25.4s, v17.8h, v0.h[1]
        smlal           v22.4s, v18.4h, v0.h[2]
        smlal2          v23.4s, v18.8h, v0.h[2]
        smlal           v24.4s, v19.4h, v0.h[2]
        smlal2          v25.4s, v19.8h, v0.h[2]
        shrn            v26.4h, v22.4s, #9
        shrn2           v26.8h, v23.4s, #9
        shrn            v27.4h, v24.4s, #9
        shrn2           v27.8h, v25.4s, #9

        mov             v22.16b, v6.16b
        mov             v23.16b, v6.16b
        mov             v24.16b, v6.16b
        mov             v25.16b, v6.16b
        smlal           v22.4s, v20.4h, v0.h[3]
        smlal2          v23.4s, v20.8h, v0.h[3]
        smlal           v24.4s, v21.4h, v0.h[3]
        smlal2          v25.4s, v21.8h, v0.h[3]
        smlal           v22.4s, v16.4h, v0.h[4]
        smlal2          v23.4s, v16.8h, v0.h[4]
        smlal           v24.4s, v17.4h, v0.h[4]
        smlal2          v25.4s, v17.8h, v0.h[4]
        smlal           v22.4s, v18.4h, v0.h[5]
        smlal2          v23.4s, v18.8h, v0.h[5]
        smlal           v24.4s, v19.4h, v0.h[5]
        smlal2          v25.4s, v19.8h, v0.h[5]
        shrn            v28.4h, v22.4s, #9
        shrn2           v28.8h, v23.4s, #9
        shrn            v29.4h, v24.4s, #9
        shrn2           v29.8h, v25.4s, #9

        subs            w3, w3, #16
        stp             q26, q27, [x0], #32
        stp             q28, q29, [x1], #32
        b.ge            1b
18:
        adds            w3, w3, #16
        cmp             w3, #8
        b.lt            20f
        ldr             d1, [x5], #8
        ldr             d2, [x6], #8
        ldr             d3, [x7], #8
        uxtl            v16.8h, v1.8b
        uxtl            v18.8h, v2.8b
        uxtl            v20.8h, v3.8b
        mov             v22.16b, v6.16b
        mov             v23.16b, v6.16b
        mov             v24.16b, v6.16b
        mov             v25.16b, v6.16b
        smlal           v22.4s, v20.4h, v0.h[0]
        smlal2          v23.4s, v20.8h, v0.h[0]
        smlal           v24.4s, v20.4h, v0.h[3]
        smlal2          v25.4s, v20.8h, v0.h[3]
        smlal           v22.4s, v16.4h, v0.h[1]
        smlal2          v23.4s, v16.8h, v0.h[1]
        smlal           v24.4s, v16.4h, v0.h[4]
        smlal2          v25.4s, v16.8h, v0.h[4]
        smlal           v22.4s, v18.4h, v0.h[2]
        smlal2          v23.4s, v18.8h, v0.h[2]
        smlal           v24.4s, v18.4h, v0.h[5]
        smlal2          v25.4s, v18.8h, v0.h[5]
        shrn            v26.4h, v22.4s, #9
        shrn2           v26.8h, v23.4s, #9
        shrn            v28.4h, v24.4s, #9
        shrn2           v28.8h, v25.4s, #9
        sub             w3, w3, #8
        str             q26, [x0], #16
        str             q28, [x1], #16
        b               20f

        // Full 32-bit modular path (tbl u8->u32 + lane-indexed mul/mla + shrn #9)
10:
        ldr             q0, [x4, #12]           // ru, gu, bu, rv
        ldr             d1, [x4, #28]           // gv, bv
        dup             v2.4s, w9
        movrel          x8, planar_rgb_tbl_u8_to_u32
        ldp             q3, q4, [x8, #0]
        ldp             q5, q6, [x8, #32]
        subs            w3, w3, #16
        b.lt            19f
11:
        ldr             q7,  [x5], #16          // G
        ldr             q16, [x6], #16          // B
        ldr             q17, [x7], #16          // R

        tbl             v18.16b, {v7.16b},  v3.16b
        tbl             v19.16b, {v7.16b},  v4.16b
        tbl             v20.16b, {v16.16b}, v3.16b
        tbl             v21.16b, {v16.16b}, v4.16b
        tbl             v22.16b, {v17.16b}, v3.16b
        tbl             v23.16b, {v17.16b}, v4.16b
        mul             v24.4s, v22.4s, v0.s[0]
        mul             v25.4s, v23.4s, v0.s[0]
        mul             v26.4s, v22.4s, v0.s[3]
        mul             v27.4s, v23.4s, v0.s[3]
        mla             v24.4s, v18.4s, v0.s[1]
        mla             v25.4s, v19.4s, v0.s[1]
        mla             v26.4s, v18.4s, v1.s[0]
        mla             v27.4s, v19.4s, v1.s[0]
        mla             v24.4s, v20.4s, v0.s[2]
        mla             v25.4s, v21.4s, v0.s[2]
        mla             v26.4s, v20.4s, v1.s[1]
        mla             v27.4s, v21.4s, v1.s[1]
        add             v24.4s, v24.4s, v2.4s
        add             v25.4s, v25.4s, v2.4s
        add             v26.4s, v26.4s, v2.4s
        add             v27.4s, v27.4s, v2.4s
        shrn            v28.4h, v24.4s, #9
        shrn2           v28.8h, v25.4s, #9
        shrn            v29.4h, v26.4s, #9
        shrn2           v29.8h, v27.4s, #9

        tbl             v18.16b, {v7.16b},  v5.16b
        tbl             v19.16b, {v7.16b},  v6.16b
        tbl             v20.16b, {v16.16b}, v5.16b
        tbl             v21.16b, {v16.16b}, v6.16b
        tbl             v22.16b, {v17.16b}, v5.16b
        tbl             v23.16b, {v17.16b}, v6.16b
        mul             v24.4s, v22.4s, v0.s[0]
        mul             v25.4s, v23.4s, v0.s[0]
        mul             v26.4s, v22.4s, v0.s[3]
        mul             v27.4s, v23.4s, v0.s[3]
        mla             v24.4s, v18.4s, v0.s[1]
        mla             v25.4s, v19.4s, v0.s[1]
        mla             v26.4s, v18.4s, v1.s[0]
        mla             v27.4s, v19.4s, v1.s[0]
        mla             v24.4s, v20.4s, v0.s[2]
        mla             v25.4s, v21.4s, v0.s[2]
        mla             v26.4s, v20.4s, v1.s[1]
        mla             v27.4s, v21.4s, v1.s[1]
        add             v24.4s, v24.4s, v2.4s
        add             v25.4s, v25.4s, v2.4s
        add             v26.4s, v26.4s, v2.4s
        add             v27.4s, v27.4s, v2.4s
        shrn            v30.4h, v24.4s, #9
        shrn2           v30.8h, v25.4s, #9
        shrn            v31.4h, v26.4s, #9
        shrn2           v31.8h, v27.4s, #9

        subs            w3, w3, #16
        stp             q28, q30, [x0], #32
        stp             q29, q31, [x1], #32
        b.ge            11b
19:
        adds            w3, w3, #16
        cmp             w3, #8
        b.lt            20f
        ldr             d7,  [x5], #8
        ldr             d16, [x6], #8
        ldr             d17, [x7], #8
        tbl             v18.16b, {v7.16b},  v3.16b
        tbl             v19.16b, {v7.16b},  v4.16b
        tbl             v20.16b, {v16.16b}, v3.16b
        tbl             v21.16b, {v16.16b}, v4.16b
        tbl             v22.16b, {v17.16b}, v3.16b
        tbl             v23.16b, {v17.16b}, v4.16b
        mul             v24.4s, v22.4s, v0.s[0]
        mul             v25.4s, v23.4s, v0.s[0]
        mul             v26.4s, v22.4s, v0.s[3]
        mul             v27.4s, v23.4s, v0.s[3]
        mla             v24.4s, v18.4s, v0.s[1]
        mla             v25.4s, v19.4s, v0.s[1]
        mla             v26.4s, v18.4s, v1.s[0]
        mla             v27.4s, v19.4s, v1.s[0]
        mla             v24.4s, v20.4s, v0.s[2]
        mla             v25.4s, v21.4s, v0.s[2]
        mla             v26.4s, v20.4s, v1.s[1]
        mla             v27.4s, v21.4s, v1.s[1]
        add             v24.4s, v24.4s, v2.4s
        add             v25.4s, v25.4s, v2.4s
        add             v26.4s, v26.4s, v2.4s
        add             v27.4s, v27.4s, v2.4s
        shrn            v28.4h, v24.4s, #9
        shrn2           v28.8h, v25.4s, #9
        shrn            v29.4h, v26.4s, #9
        shrn2           v29.8h, v27.4s, #9
        sub             w3, w3, #8
        str             q28, [x0], #16
        str             q29, [x1], #16
20:
        cbz             w3, 3f
2:
        ldrb            w16, [x5], #1           // g
        ldrb            w17, [x6], #1           // b
        ldrb            w8,  [x7], #1           // r
        madd            w4, w10, w8,  w9
        madd            w4, w11, w16, w4
        madd            w4, w12, w17, w4
        asr             w4, w4, #9
        strh            w4, [x0], #2
        madd            w4, w13, w8,  w9
        madd            w4, w14, w16, w4
        madd            w4, w15, w17, w4
        asr             w4, w4, #9
        strh            w4, [x1], #2
        subs            w3, w3, #1
        b.gt            2b
3:
        ret
endfunc

// void ff_planar_rgb_to_a_neon(uint8_t *dst, const uint8_t *src[4], int w, int32_t *unused, void *opq)
function ff_planar_rgb_to_a_neon, export=1
        cmp             w2, #0
        b.le            4f
        ldr             x5, [x1, #24]           // src[3] = A
        subs            w2, w2, #64
        b.lt            15f
1:
        ldp             q0, q1, [x5, #0]
        ldp             q2, q3, [x5, #32]
        add             x5, x5, #64
        ushll           v4.8h,  v0.8b,  #6
        ushll2          v5.8h,  v0.16b, #6
        ushll           v6.8h,  v1.8b,  #6
        ushll2          v7.8h,  v1.16b, #6
        ushll           v16.8h, v2.8b,  #6
        ushll2          v17.8h, v2.16b, #6
        ushll           v18.8h, v3.8b,  #6
        ushll2          v19.8h, v3.16b, #6
        stp             q4,  q5,  [x0, #0]
        stp             q6,  q7,  [x0, #32]
        stp             q16, q17, [x0, #64]
        stp             q18, q19, [x0, #96]
        add             x0, x0, #128
        subs            w2, w2, #64
        b.ge            1b
15:
        adds            w2, w2, #64
        cmp             w2, #8
        b.lt            3f
20:
        ldr             d0, [x5], #8
        ushll           v2.8h, v0.8b, #6
        sub             w2, w2, #8
        str             q2, [x0], #16
        cmp             w2, #8
        b.ge            20b
3:
        cbz             w2, 4f
30:
        ldrb            w6, [x5], #1
        lsl             w6, w6, #6
        strh            w6, [x0], #2
        subs            w2, w2, #1
        b.gt            30b
4:
        ret
endfunc

// Immediate-shift 16-pixel/iter planar_rgb16_to_y (rshift in {10,11,13,15})
// Fast 16-bit smlal path when coeffs fit in int16_t: p = (p ^ 0x8000) + 32768
.macro PLANAR_RGB16_TO_Y_SH suf, is_be, rsh
function ff_planar_rgb16\suf\()_s\rsh\()_to_y_neon_asm, export=1
        cmp             w2, #0
        b.le            3f
        ldp             x6, x7, [x1, #0]        // G, B
        ldr             x8,     [x1, #16]       // R
        ldp             w10, w11, [x3, #0]      // ry, gy
        ldr             w12,      [x3, #8]      // by
        cmp             w2, #8
        b.lt            20f

        sxth            w13, w10
        sxth            w14, w11
        sxth            w15, w12
        eor             w13, w13, w10
        eor             w14, w14, w11
        eor             w15, w15, w12
        orr             w13, w13, w14
        orr             w13, w13, w15
        cbnz            w13, 10f

        // Fast 16-bit smlal path: bias_adj = offset + ((ry + gy + by) << 15)
        add             w13, w10, w11
        add             w13, w13, w12
        add             w13, w4, w13, lsl #15
        ins             v0.h[0], w10
        ins             v0.h[1], w11
        ins             v0.h[2], w12
        dup             v1.4s, w13
        movi            v2.8h, #0x80, lsl #8
        subs            w2, w2, #16
        b.lt            18f
1:
        ldp             q4,  q5,  [x6], #32     // G[0..15]
        ldp             q6,  q7,  [x7], #32     // B[0..15]
        ldp             q16, q17, [x8], #32     // R[0..15]
    .if \is_be
        rev16           v4.16b,  v4.16b
        rev16           v5.16b,  v5.16b
        rev16           v6.16b,  v6.16b
        rev16           v7.16b,  v7.16b
        rev16           v16.16b, v16.16b
        rev16           v17.16b, v17.16b
    .endif
        eor             v4.16b,  v4.16b,  v2.16b
        eor             v5.16b,  v5.16b,  v2.16b
        eor             v6.16b,  v6.16b,  v2.16b
        eor             v7.16b,  v7.16b,  v2.16b
        eor             v16.16b, v16.16b, v2.16b
        eor             v17.16b, v17.16b, v2.16b
        mov             v18.16b, v1.16b
        mov             v19.16b, v1.16b
        mov             v20.16b, v1.16b
        mov             v21.16b, v1.16b
        smlal           v18.4s, v4.4h,  v0.h[1]
        smlal2          v19.4s, v4.8h,  v0.h[1]
        smlal           v20.4s, v5.4h,  v0.h[1]
        smlal2          v21.4s, v5.8h,  v0.h[1]
        smlal           v18.4s, v6.4h,  v0.h[2]
        smlal2          v19.4s, v6.8h,  v0.h[2]
        smlal           v20.4s, v7.4h,  v0.h[2]
        smlal2          v21.4s, v7.8h,  v0.h[2]
        smlal           v18.4s, v16.4h, v0.h[0]
        smlal2          v19.4s, v16.8h, v0.h[0]
        smlal           v20.4s, v17.4h, v0.h[0]
        smlal2          v21.4s, v17.8h, v0.h[0]
        shrn            v28.4h, v18.4s, #\rsh
        shrn2           v28.8h, v19.4s, #\rsh
        shrn            v29.4h, v20.4s, #\rsh
        shrn2           v29.8h, v21.4s, #\rsh
        subs            w2, w2, #16
        stp             q28, q29, [x0], #32
        b.ge            1b
18:
        adds            w2, w2, #16
        cmp             w2, #8
        b.lt            20f
        ldr             q4,  [x6], #16
        ldr             q6,  [x7], #16
        ldr             q16, [x8], #16
    .if \is_be
        rev16           v4.16b,  v4.16b
        rev16           v6.16b,  v6.16b
        rev16           v16.16b, v16.16b
    .endif
        eor             v4.16b,  v4.16b,  v2.16b
        eor             v6.16b,  v6.16b,  v2.16b
        eor             v16.16b, v16.16b, v2.16b
        mov             v18.16b, v1.16b
        mov             v19.16b, v1.16b
        smlal           v18.4s, v4.4h,  v0.h[1]
        smlal2          v19.4s, v4.8h,  v0.h[1]
        smlal           v18.4s, v6.4h,  v0.h[2]
        smlal2          v19.4s, v6.8h,  v0.h[2]
        smlal           v18.4s, v16.4h, v0.h[0]
        smlal2          v19.4s, v16.8h, v0.h[0]
        shrn            v28.4h, v18.4s, #\rsh
        shrn2           v28.8h, v19.4s, #\rsh
        sub             w2, w2, #8
        str             q28, [x0], #16
        b               20f

        // Full 32-bit modular path (lane-indexed mul/mla + 8px tail)
10:
        ldr             d0, [x3, #0]            // ry, gy
        ins             v0.s[2], w12            // by
        dup             v3.4s, w4               // offset
        subs            w2, w2, #16
        b.lt            19f
11:
        ldp             q4,  q5,  [x6], #32     // G[0..15]
        ldp             q6,  q7,  [x7], #32     // B[0..15]
        ldp             q16, q17, [x8], #32     // R[0..15]
    .if \is_be
        rev16           v4.16b,  v4.16b
        rev16           v5.16b,  v5.16b
        rev16           v6.16b,  v6.16b
        rev16           v7.16b,  v7.16b
        rev16           v16.16b, v16.16b
        rev16           v17.16b, v17.16b
    .endif
        uxtl            v18.4s, v4.4h
        uxtl2           v19.4s, v4.8h
        uxtl            v20.4s, v6.4h
        uxtl2           v21.4s, v6.8h
        uxtl            v22.4s, v16.4h
        uxtl2           v23.4s, v16.8h
        mul             v18.4s, v18.4s, v0.s[1]
        mul             v19.4s, v19.4s, v0.s[1]
        mla             v18.4s, v20.4s, v0.s[2]
        mla             v19.4s, v21.4s, v0.s[2]
        mla             v18.4s, v22.4s, v0.s[0]
        mla             v19.4s, v23.4s, v0.s[0]
        add             v18.4s, v18.4s, v3.4s
        add             v19.4s, v19.4s, v3.4s
        shrn            v28.4h, v18.4s, #\rsh
        shrn2           v28.8h, v19.4s, #\rsh

        uxtl            v18.4s, v5.4h
        uxtl2           v19.4s, v5.8h
        uxtl            v20.4s, v7.4h
        uxtl2           v21.4s, v7.8h
        uxtl            v22.4s, v17.4h
        uxtl2           v23.4s, v17.8h
        mul             v18.4s, v18.4s, v0.s[1]
        mul             v19.4s, v19.4s, v0.s[1]
        mla             v18.4s, v20.4s, v0.s[2]
        mla             v19.4s, v21.4s, v0.s[2]
        mla             v18.4s, v22.4s, v0.s[0]
        mla             v19.4s, v23.4s, v0.s[0]
        add             v18.4s, v18.4s, v3.4s
        add             v19.4s, v19.4s, v3.4s
        shrn            v29.4h, v18.4s, #\rsh
        shrn2           v29.8h, v19.4s, #\rsh

        subs            w2, w2, #16
        stp             q28, q29, [x0], #32
        b.ge            11b
19:
        adds            w2, w2, #16
        cmp             w2, #8
        b.lt            20f
        ldr             q4,  [x6], #16
        ldr             q6,  [x7], #16
        ldr             q16, [x8], #16
    .if \is_be
        rev16           v4.16b,  v4.16b
        rev16           v6.16b,  v6.16b
        rev16           v16.16b, v16.16b
    .endif
        uxtl            v18.4s, v4.4h
        uxtl2           v19.4s, v4.8h
        uxtl            v20.4s, v6.4h
        uxtl2           v21.4s, v6.8h
        uxtl            v22.4s, v16.4h
        uxtl2           v23.4s, v16.8h
        mul             v18.4s, v18.4s, v0.s[1]
        mul             v19.4s, v19.4s, v0.s[1]
        mla             v18.4s, v20.4s, v0.s[2]
        mla             v19.4s, v21.4s, v0.s[2]
        mla             v18.4s, v22.4s, v0.s[0]
        mla             v19.4s, v23.4s, v0.s[0]
        add             v18.4s, v18.4s, v3.4s
        add             v19.4s, v19.4s, v3.4s
        shrn            v28.4h, v18.4s, #\rsh
        shrn2           v28.8h, v19.4s, #\rsh
        sub             w2, w2, #8
        str             q28, [x0], #16
20:
        cbz             w2, 3f
2:
        ldrh            w13, [x6], #2
        ldrh            w14, [x7], #2
        ldrh            w15, [x8], #2
    .if \is_be
        rev16           w13, w13
        rev16           w14, w14
        rev16           w15, w15
        and             w13, w13, #0xffff
        and             w14, w14, #0xffff
        and             w15, w15, #0xffff
    .endif
        madd            w16, w10, w15, w4
        madd            w16, w11, w13, w16
        madd            w16, w12, w14, w16
        asr             w16, w16, #\rsh
        strh            w16, [x0], #2
        subs            w2, w2, #1
        b.gt            2b
3:
        ret
endfunc
.endm

.macro PLANAR_RGB16_TO_UV_SH suf, is_be, rsh
function ff_planar_rgb16\suf\()_s\rsh\()_to_uv_neon_asm, export=1
        cmp             w3, #0
        b.le            3f
        ldp             x7, x8, [x2, #0]        // G, B
        ldr             x9,     [x2, #16]       // R
        ldp             w10, w11, [x4, #12]     // ru, gu
        ldp             w12, w13, [x4, #20]     // bu, rv
        ldp             w14, w15, [x4, #28]     // gv, bv
        cmp             w3, #8
        b.lt            20f

        sxth            w2,  w10
        sxth            w16, w11
        sxth            w17, w12
        eor             w2,  w2,  w10
        eor             w16, w16, w11
        eor             w17, w17, w12
        orr             w2,  w2,  w16
        orr             w2,  w2,  w17
        sxth            w16, w13
        sxth            w17, w14
        eor             w16, w16, w13
        eor             w17, w17, w14
        orr             w2,  w2,  w16
        orr             w2,  w2,  w17
        sxth            w16, w15
        eor             w16, w16, w15
        orr             w2,  w2,  w16
        cbnz            w2,  10f

        // Fast 16-bit smlal path
        add             w16, w10, w11
        add             w16, w16, w12
        add             w16, w5, w16, lsl #15   // biasU_adj
        add             w17, w13, w14
        add             w17, w17, w15
        add             w17, w5, w17, lsl #15   // biasV_adj
        ins             v0.h[0], w10
        ins             v0.h[1], w11
        ins             v0.h[2], w12
        ins             v0.h[3], w13
        ins             v0.h[4], w14
        ins             v0.h[5], w15
        dup             v1.4s, w16
        dup             v2.4s, w17
        movi            v3.8h, #0x80, lsl #8
        subs            w3, w3, #16
        b.lt            18f
1:
        ldp             q4,  q5,  [x7], #32     // G[0..15]
        ldp             q6,  q7,  [x8], #32     // B[0..15]
        ldp             q16, q17, [x9], #32     // R[0..15]
    .if \is_be
        rev16           v4.16b,  v4.16b
        rev16           v5.16b,  v5.16b
        rev16           v6.16b,  v6.16b
        rev16           v7.16b,  v7.16b
        rev16           v16.16b, v16.16b
        rev16           v17.16b, v17.16b
    .endif
        eor             v4.16b,  v4.16b,  v3.16b
        eor             v5.16b,  v5.16b,  v3.16b
        eor             v6.16b,  v6.16b,  v3.16b
        eor             v7.16b,  v7.16b,  v3.16b
        eor             v16.16b, v16.16b, v3.16b
        eor             v17.16b, v17.16b, v3.16b

        mov             v18.16b, v1.16b
        mov             v19.16b, v1.16b
        mov             v20.16b, v1.16b
        mov             v21.16b, v1.16b
        smlal           v18.4s, v16.4h, v0.h[0]
        smlal2          v19.4s, v16.8h, v0.h[0]
        smlal           v20.4s, v17.4h, v0.h[0]
        smlal2          v21.4s, v17.8h, v0.h[0]
        smlal           v18.4s, v4.4h,  v0.h[1]
        smlal2          v19.4s, v4.8h,  v0.h[1]
        smlal           v20.4s, v5.4h,  v0.h[1]
        smlal2          v21.4s, v5.8h,  v0.h[1]
        smlal           v18.4s, v6.4h,  v0.h[2]
        smlal2          v19.4s, v6.8h,  v0.h[2]
        smlal           v20.4s, v7.4h,  v0.h[2]
        smlal2          v21.4s, v7.8h,  v0.h[2]
        shrn            v26.4h, v18.4s, #\rsh
        shrn2           v26.8h, v19.4s, #\rsh
        shrn            v27.4h, v20.4s, #\rsh
        shrn2           v27.8h, v21.4s, #\rsh

        mov             v18.16b, v2.16b
        mov             v19.16b, v2.16b
        mov             v20.16b, v2.16b
        mov             v21.16b, v2.16b
        smlal           v18.4s, v16.4h, v0.h[3]
        smlal2          v19.4s, v16.8h, v0.h[3]
        smlal           v20.4s, v17.4h, v0.h[3]
        smlal2          v21.4s, v17.8h, v0.h[3]
        smlal           v18.4s, v4.4h,  v0.h[4]
        smlal2          v19.4s, v4.8h,  v0.h[4]
        smlal           v20.4s, v5.4h,  v0.h[4]
        smlal2          v21.4s, v5.8h,  v0.h[4]
        smlal           v18.4s, v6.4h,  v0.h[5]
        smlal2          v19.4s, v6.8h,  v0.h[5]
        smlal           v20.4s, v7.4h,  v0.h[5]
        smlal2          v21.4s, v7.8h,  v0.h[5]
        shrn            v28.4h, v18.4s, #\rsh
        shrn2           v28.8h, v19.4s, #\rsh
        shrn            v29.4h, v20.4s, #\rsh
        shrn2           v29.8h, v21.4s, #\rsh

        subs            w3, w3, #16
        stp             q26, q27, [x0], #32
        stp             q28, q29, [x1], #32
        b.ge            1b
18:
        adds            w3, w3, #16
        cmp             w3, #8
        b.lt            20f
        ldr             q4,  [x7], #16
        ldr             q6,  [x8], #16
        ldr             q16, [x9], #16
    .if \is_be
        rev16           v4.16b,  v4.16b
        rev16           v6.16b,  v6.16b
        rev16           v16.16b, v16.16b
    .endif
        eor             v4.16b,  v4.16b,  v3.16b
        eor             v6.16b,  v6.16b,  v3.16b
        eor             v16.16b, v16.16b, v3.16b
        mov             v18.16b, v1.16b
        mov             v19.16b, v1.16b
        mov             v20.16b, v2.16b
        mov             v21.16b, v2.16b
        smlal           v18.4s, v16.4h, v0.h[0]
        smlal2          v19.4s, v16.8h, v0.h[0]
        smlal           v20.4s, v16.4h, v0.h[3]
        smlal2          v21.4s, v16.8h, v0.h[3]
        smlal           v18.4s, v4.4h,  v0.h[1]
        smlal2          v19.4s, v4.8h,  v0.h[1]
        smlal           v20.4s, v4.4h,  v0.h[4]
        smlal2          v21.4s, v4.8h,  v0.h[4]
        smlal           v18.4s, v6.4h,  v0.h[2]
        smlal2          v19.4s, v6.8h,  v0.h[2]
        smlal           v20.4s, v6.4h,  v0.h[5]
        smlal2          v21.4s, v6.8h,  v0.h[5]
        shrn            v26.4h, v18.4s, #\rsh
        shrn2           v26.8h, v19.4s, #\rsh
        shrn            v28.4h, v20.4s, #\rsh
        shrn2           v28.8h, v21.4s, #\rsh
        sub             w3, w3, #8
        str             q26, [x0], #16
        str             q28, [x1], #16
        b               20f

        // Full 32-bit modular path (lane-indexed mul/mla + 8px tail)
10:
        ldr             q0, [x4, #12]           // ru, gu, bu, rv
        ldr             d1, [x4, #28]           // gv, bv
        dup             v6.4s, w5               // offset
        subs            w3, w3, #16
        b.lt            19f
11:
        ldp             q7,  q16, [x7], #32     // G[0..15]
        ldp             q17, q18, [x8], #32     // B[0..15]
        ldp             q19, q20, [x9], #32     // R[0..15]
    .if \is_be
        rev16           v7.16b,  v7.16b
        rev16           v16.16b, v16.16b
        rev16           v17.16b, v17.16b
        rev16           v18.16b, v18.16b
        rev16           v19.16b, v19.16b
        rev16           v20.16b, v20.16b
    .endif
        uxtl            v21.4s, v7.4h
        uxtl2           v22.4s, v7.8h
        uxtl            v23.4s, v17.4h
        uxtl2           v24.4s, v17.8h
        uxtl            v25.4s, v19.4h
        uxtl2           v26.4s, v19.8h
        mul             v27.4s, v25.4s, v0.s[0]
        mul             v28.4s, v26.4s, v0.s[0]
        mul             v29.4s, v25.4s, v0.s[3]
        mul             v30.4s, v26.4s, v0.s[3]
        mla             v27.4s, v21.4s, v0.s[1]
        mla             v28.4s, v22.4s, v0.s[1]
        mla             v29.4s, v21.4s, v1.s[0]
        mla             v30.4s, v22.4s, v1.s[0]
        mla             v27.4s, v23.4s, v0.s[2]
        mla             v28.4s, v24.4s, v0.s[2]
        mla             v29.4s, v23.4s, v1.s[1]
        mla             v30.4s, v24.4s, v1.s[1]
        add             v27.4s, v27.4s, v6.4s
        add             v28.4s, v28.4s, v6.4s
        add             v29.4s, v29.4s, v6.4s
        add             v30.4s, v30.4s, v6.4s
        shrn            v27.4h, v27.4s, #\rsh
        shrn2           v27.8h, v28.4s, #\rsh
        shrn            v29.4h, v29.4s, #\rsh
        shrn2           v29.8h, v30.4s, #\rsh

        uxtl            v21.4s, v16.4h
        uxtl2           v22.4s, v16.8h
        uxtl            v23.4s, v18.4h
        uxtl2           v24.4s, v18.8h
        uxtl            v25.4s, v20.4h
        uxtl2           v26.4s, v20.8h
        mul             v28.4s, v25.4s, v0.s[0]
        mul             v30.4s, v26.4s, v0.s[0]
        mul             v31.4s, v25.4s, v0.s[3]
        mul             v25.4s, v26.4s, v0.s[3]
        mla             v28.4s, v21.4s, v0.s[1]
        mla             v30.4s, v22.4s, v0.s[1]
        mla             v31.4s, v21.4s, v1.s[0]
        mla             v25.4s, v22.4s, v1.s[0]
        mla             v28.4s, v23.4s, v0.s[2]
        mla             v30.4s, v24.4s, v0.s[2]
        mla             v31.4s, v23.4s, v1.s[1]
        mla             v25.4s, v24.4s, v1.s[1]
        add             v28.4s, v28.4s, v6.4s
        add             v30.4s, v30.4s, v6.4s
        add             v31.4s, v31.4s, v6.4s
        add             v25.4s, v25.4s, v6.4s
        shrn            v28.4h, v28.4s, #\rsh
        shrn2           v28.8h, v30.4s, #\rsh
        shrn            v31.4h, v31.4s, #\rsh
        shrn2           v31.8h, v25.4s, #\rsh

        subs            w3, w3, #16
        stp             q27, q28, [x0], #32
        stp             q29, q31, [x1], #32
        b.ge            11b
19:
        adds            w3, w3, #16
        cmp             w3, #8
        b.lt            20f
        ldr             q7,  [x7], #16
        ldr             q17, [x8], #16
        ldr             q19, [x9], #16
    .if \is_be
        rev16           v7.16b,  v7.16b
        rev16           v17.16b, v17.16b
        rev16           v19.16b, v19.16b
    .endif
        uxtl            v21.4s, v7.4h
        uxtl2           v22.4s, v7.8h
        uxtl            v23.4s, v17.4h
        uxtl2           v24.4s, v17.8h
        uxtl            v25.4s, v19.4h
        uxtl2           v26.4s, v19.8h
        mul             v27.4s, v25.4s, v0.s[0]
        mul             v28.4s, v26.4s, v0.s[0]
        mul             v29.4s, v25.4s, v0.s[3]
        mul             v30.4s, v26.4s, v0.s[3]
        mla             v27.4s, v21.4s, v0.s[1]
        mla             v28.4s, v22.4s, v0.s[1]
        mla             v29.4s, v21.4s, v1.s[0]
        mla             v30.4s, v22.4s, v1.s[0]
        mla             v27.4s, v23.4s, v0.s[2]
        mla             v28.4s, v24.4s, v0.s[2]
        mla             v29.4s, v23.4s, v1.s[1]
        mla             v30.4s, v24.4s, v1.s[1]
        add             v27.4s, v27.4s, v6.4s
        add             v28.4s, v28.4s, v6.4s
        add             v29.4s, v29.4s, v6.4s
        add             v30.4s, v30.4s, v6.4s
        shrn            v27.4h, v27.4s, #\rsh
        shrn2           v27.8h, v28.4s, #\rsh
        shrn            v29.4h, v29.4s, #\rsh
        shrn2           v29.8h, v30.4s, #\rsh
        sub             w3, w3, #8
        str             q27, [x0], #16
        str             q29, [x1], #16
20:
        cbz             w3, 3f
2:
        ldrh            w16, [x7], #2
        ldrh            w17, [x8], #2
        ldrh            w4,  [x9], #2
    .if \is_be
        rev16           w16, w16
        rev16           w17, w17
        rev16           w4,  w4
        and             w16, w16, #0xffff
        and             w17, w17, #0xffff
        and             w4,  w4,  #0xffff
    .endif
        madd            w2, w10, w4,  w5
        madd            w2, w11, w16, w2
        madd            w2, w12, w17, w2
        asr             w2, w2, #\rsh
        strh            w2, [x0], #2
        madd            w2, w13, w4,  w5
        madd            w2, w14, w16, w2
        madd            w2, w15, w17, w2
        asr             w2, w2, #\rsh
        strh            w2, [x1], #2
        subs            w3, w3, #1
        b.gt            2b
3:
        ret
endfunc
.endm

.macro PLANAR_RGB16_TO_A_SH suf, is_be, lsh
function ff_planar_rgb16\suf\()_l\lsh\()_to_a_neon_asm, export=1
        cmp             w2, #0
        b.le            4f
        ldr             x5, [x1, #24]
        subs            w2, w2, #32
        b.lt            2f
1:
        ldp             q0, q1, [x5, #0]
        ldp             q2, q3, [x5, #32]
        add             x5, x5, #64
    .if \is_be
        rev16           v0.16b, v0.16b
        rev16           v1.16b, v1.16b
        rev16           v2.16b, v2.16b
        rev16           v3.16b, v3.16b
    .endif
    .if \lsh > 0
        shl             v0.8h, v0.8h, #\lsh
        shl             v1.8h, v1.8h, #\lsh
        shl             v2.8h, v2.8h, #\lsh
        shl             v3.8h, v3.8h, #\lsh
    .endif
        stp             q0, q1, [x0, #0]
        stp             q2, q3, [x0, #32]
        add             x0, x0, #64
        subs            w2, w2, #32
        b.ge            1b
2:
        adds            w2, w2, #32
        cmp             w2, #8
        b.lt            3f
20:
        ldr             q0, [x5], #16
    .if \is_be
        rev16           v0.16b, v0.16b
    .endif
    .if \lsh > 0
        shl             v0.8h, v0.8h, #\lsh
    .endif
        sub             w2, w2, #8
        str             q0, [x0], #16
        cmp             w2, #8
        b.ge            20b
3:
        cbz             w2, 4f
30:
        ldrh            w6, [x5], #2
    .if \is_be
        rev16           w6, w6
    .endif
    .if \lsh > 0
        lsl             w6, w6, #\lsh
    .endif
        strh            w6, [x0], #2
        subs            w2, w2, #1
        b.gt            30b
4:
        ret
endfunc
.endm

.macro PLANAR_RGB16_INPUT suf, is_be
PLANAR_RGB16_TO_Y_SH  \suf, \is_be, 10
PLANAR_RGB16_TO_Y_SH  \suf, \is_be, 11
PLANAR_RGB16_TO_Y_SH  \suf, \is_be, 13
PLANAR_RGB16_TO_Y_SH  \suf, \is_be, 15
PLANAR_RGB16_TO_UV_SH \suf, \is_be, 10
PLANAR_RGB16_TO_UV_SH \suf, \is_be, 11
PLANAR_RGB16_TO_UV_SH \suf, \is_be, 13
PLANAR_RGB16_TO_UV_SH \suf, \is_be, 15
PLANAR_RGB16_TO_A_SH  \suf, \is_be, 0
PLANAR_RGB16_TO_A_SH  \suf, \is_be, 2
PLANAR_RGB16_TO_A_SH  \suf, \is_be, 4
.endm

PLANAR_RGB16_INPUT le, 0
PLANAR_RGB16_INPUT be, 1

.macro PLANAR_RGBF32_INPUT suf, is_be
// void ff_planar_rgbf32<suf>_to_y_neon_asm(uint16_t *dst, const uint8_t *src[4], int w, const int32_t *rgb2yuv)
function ff_planar_rgbf32\suf\()_to_y_neon_asm, export=1
        cmp             w2, #0
        b.le            3f
        ldp             x5, x6, [x1, #0]        // G, B
        ldr             x7,     [x1, #16]       // R
        ldp             w10, w11, [x3, #0]      // ry, gy
        ldr             w12,      [x3, #8]      // by
        mov             w9, #0x4000
        movk            w9, #0x0800, lsl #16    // 0x2001 << 14
        mov             w4, #0xff00
        movk            w4, #0x477f, lsl #16    // 65535.0f
        dup             v22.4s, w4
        movi            v23.4s, #0              // 0.0f
        dup             v0.4s, w10
        dup             v1.4s, w11
        dup             v2.4s, w12
        dup             v3.4s, w9
        cmp             w2, #8
        b.lt            2f
1:
        ldp             q4,  q5,  [x5], #32     // G
        ldp             q6,  q7,  [x6], #32     // B
        ldp             q16, q17, [x7], #32     // R
    .if \is_be
        rev32           v4.16b,  v4.16b
        rev32           v5.16b,  v5.16b
        rev32           v6.16b,  v6.16b
        rev32           v7.16b,  v7.16b
        rev32           v16.16b, v16.16b
        rev32           v17.16b, v17.16b
    .endif
        fmul            v4.4s,  v4.4s,  v22.4s
        fmul            v5.4s,  v5.4s,  v22.4s
        fmul            v6.4s,  v6.4s,  v22.4s
        fmul            v7.4s,  v7.4s,  v22.4s
        fmul            v16.4s, v16.4s, v22.4s
        fmul            v17.4s, v17.4s, v22.4s
        fmaxnm          v4.4s,  v4.4s,  v23.4s
        fmaxnm          v5.4s,  v5.4s,  v23.4s
        fmaxnm          v6.4s,  v6.4s,  v23.4s
        fmaxnm          v7.4s,  v7.4s,  v23.4s
        fmaxnm          v16.4s, v16.4s, v23.4s
        fmaxnm          v17.4s, v17.4s, v23.4s
        fminnm          v4.4s,  v4.4s,  v22.4s
        fminnm          v5.4s,  v5.4s,  v22.4s
        fminnm          v6.4s,  v6.4s,  v22.4s
        fminnm          v7.4s,  v7.4s,  v22.4s
        fminnm          v16.4s, v16.4s, v22.4s
        fminnm          v17.4s, v17.4s, v22.4s
        fcvtns          v4.4s,  v4.4s
        fcvtns          v5.4s,  v5.4s
        fcvtns          v6.4s,  v6.4s
        fcvtns          v7.4s,  v7.4s
        fcvtns          v16.4s, v16.4s
        fcvtns          v17.4s, v17.4s
        mov             v18.16b, v3.16b
        mov             v19.16b, v3.16b
        mla             v18.4s, v4.4s,  v1.4s
        mla             v19.4s, v5.4s,  v1.4s
        mla             v18.4s, v6.4s,  v2.4s
        mla             v19.4s, v7.4s,  v2.4s
        mla             v18.4s, v16.4s, v0.4s
        mla             v19.4s, v17.4s, v0.4s
        sshr            v18.4s, v18.4s, #15
        sshr            v19.4s, v19.4s, #15
        xtn             v18.4h, v18.4s
        xtn2            v18.8h, v19.4s
        sub             w2, w2, #8
        str             q18, [x0], #16
        cmp             w2, #8
        b.ge            1b
        cbz             w2, 3f
2:
        ldr             w13, [x5], #4
        ldr             w14, [x6], #4
        ldr             w15, [x7], #4
    .if \is_be
        rev             w13, w13
        rev             w14, w14
        rev             w15, w15
    .endif
        fmov            s4, w13
        fmov            s5, w14
        fmov            s6, w15
        fmul            s4, s4, s22
        fmul            s5, s5, s22
        fmul            s6, s6, s22
        fmaxnm          s4, s4, s23
        fmaxnm          s5, s5, s23
        fmaxnm          s6, s6, s23
        fminnm          s4, s4, s22
        fminnm          s5, s5, s22
        fminnm          s6, s6, s22
        fcvtns          w13, s4
        fcvtns          w14, s5
        fcvtns          w15, s6
        madd            w16, w10, w15, w9
        madd            w16, w11, w13, w16
        madd            w16, w12, w14, w16
        asr             w16, w16, #15
        strh            w16, [x0], #2
        subs            w2, w2, #1
        b.gt            2b
3:
        ret
endfunc

// void ff_planar_rgbf32<suf>_to_uv_neon_asm(uint16_t *dstU, uint16_t *dstV, const uint8_t *src[4], int w, const int32_t *rgb2yuv)
function ff_planar_rgbf32\suf\()_to_uv_neon_asm, export=1
        cmp             w3, #0
        b.le            3f
        ldp             x5, x6, [x2, #0]        // G, B
        ldr             x7,     [x2, #16]       // R
        ldp             w10, w11, [x4, #12]     // ru, gu
        ldp             w12, w13, [x4, #20]     // bu, rv
        ldp             w14, w15, [x4, #28]     // gv, bv
        mov             w9, #0x4000
        movk            w9, #0x4000, lsl #16    // 0x10001 << 14
        mov             w8, #0xff00
        movk            w8, #0x477f, lsl #16    // 65535.0f
        dup             v22.4s, w8
        movi            v23.4s, #0
        dup             v0.4s, w10
        dup             v1.4s, w11
        dup             v2.4s, w12
        dup             v3.4s, w13
        dup             v4.4s, w14
        dup             v5.4s, w15
        dup             v6.4s, w9
        cmp             w3, #8
        b.lt            2f
1:
        ldp             q16, q17, [x5], #32     // G
        ldp             q18, q19, [x6], #32     // B
        ldp             q20, q21, [x7], #32     // R
    .if \is_be
        rev32           v16.16b, v16.16b
        rev32           v17.16b, v17.16b
        rev32           v18.16b, v18.16b
        rev32           v19.16b, v19.16b
        rev32           v20.16b, v20.16b
        rev32           v21.16b, v21.16b
    .endif
        fmul            v16.4s, v16.4s, v22.4s
        fmul            v17.4s, v17.4s, v22.4s
        fmul            v18.4s, v18.4s, v22.4s
        fmul            v19.4s, v19.4s, v22.4s
        fmul            v20.4s, v20.4s, v22.4s
        fmul            v21.4s, v21.4s, v22.4s
        fmaxnm          v16.4s, v16.4s, v23.4s
        fmaxnm          v17.4s, v17.4s, v23.4s
        fmaxnm          v18.4s, v18.4s, v23.4s
        fmaxnm          v19.4s, v19.4s, v23.4s
        fmaxnm          v20.4s, v20.4s, v23.4s
        fmaxnm          v21.4s, v21.4s, v23.4s
        fminnm          v16.4s, v16.4s, v22.4s
        fminnm          v17.4s, v17.4s, v22.4s
        fminnm          v18.4s, v18.4s, v22.4s
        fminnm          v19.4s, v19.4s, v22.4s
        fminnm          v20.4s, v20.4s, v22.4s
        fminnm          v21.4s, v21.4s, v22.4s
        fcvtns          v16.4s, v16.4s
        fcvtns          v17.4s, v17.4s
        fcvtns          v18.4s, v18.4s
        fcvtns          v19.4s, v19.4s
        fcvtns          v20.4s, v20.4s
        fcvtns          v21.4s, v21.4s
        mov             v24.16b, v6.16b
        mov             v25.16b, v6.16b
        mov             v26.16b, v6.16b
        mov             v27.16b, v6.16b
        mla             v24.4s, v20.4s, v0.4s
        mla             v25.4s, v21.4s, v0.4s
        mla             v26.4s, v20.4s, v3.4s
        mla             v27.4s, v21.4s, v3.4s
        mla             v24.4s, v16.4s, v1.4s
        mla             v25.4s, v17.4s, v1.4s
        mla             v26.4s, v16.4s, v4.4s
        mla             v27.4s, v17.4s, v4.4s
        mla             v24.4s, v18.4s, v2.4s
        mla             v25.4s, v19.4s, v2.4s
        mla             v26.4s, v18.4s, v5.4s
        mla             v27.4s, v19.4s, v5.4s
        sshr            v24.4s, v24.4s, #15
        sshr            v25.4s, v25.4s, #15
        sshr            v26.4s, v26.4s, #15
        sshr            v27.4s, v27.4s, #15
        xtn             v24.4h, v24.4s
        xtn2            v24.8h, v25.4s
        xtn             v26.4h, v26.4s
        xtn2            v26.8h, v27.4s
        sub             w3, w3, #8
        str             q24, [x0], #16
        str             q26, [x1], #16
        cmp             w3, #8
        b.ge            1b
        cbz             w3, 3f
2:
        ldr             w16, [x5], #4
        ldr             w17, [x6], #4
        ldr             w8,  [x7], #4
    .if \is_be
        rev             w16, w16
        rev             w17, w17
        rev             w8,  w8
    .endif
        fmov            s7,  w16
        fmov            s16, w17
        fmov            s17, w8
        fmul            s7,  s7,  s22
        fmul            s16, s16, s22
        fmul            s17, s17, s22
        fmaxnm          s7,  s7,  s23
        fmaxnm          s16, s16, s23
        fmaxnm          s17, s17, s23
        fminnm          s7,  s7,  s22
        fminnm          s16, s16, s22
        fminnm          s17, s17, s22
        fcvtns          w16, s7
        fcvtns          w17, s16
        fcvtns          w8,  s17
        madd            w4, w10, w8,  w9
        madd            w4, w11, w16, w4
        madd            w4, w12, w17, w4
        asr             w4, w4, #15
        strh            w4, [x0], #2
        madd            w4, w13, w8,  w9
        madd            w4, w14, w16, w4
        madd            w4, w15, w17, w4
        asr             w4, w4, #15
        strh            w4, [x1], #2
        subs            w3, w3, #1
        b.gt            2b
3:
        ret
endfunc

// void ff_planar_rgbf32<suf>_to_a_neon_asm(uint16_t *dst, const uint8_t *src[4], int w)
function ff_planar_rgbf32\suf\()_to_a_neon_asm, export=1
        cmp             w2, #0
        b.le            3f
        ldr             x5, [x1, #24]
        mov             w4, #0xff00
        movk            w4, #0x477f, lsl #16    // 65535.0f
        dup             v22.4s, w4
        movi            v23.4s, #0
        cmp             w2, #16
        b.lt            2f
1:
        ldp             q0, q1, [x5], #32
        ldp             q2, q3, [x5], #32
    .if \is_be
        rev32           v0.16b, v0.16b
        rev32           v1.16b, v1.16b
        rev32           v2.16b, v2.16b
        rev32           v3.16b, v3.16b
    .endif
        fmul            v0.4s, v0.4s, v22.4s
        fmul            v1.4s, v1.4s, v22.4s
        fmul            v2.4s, v2.4s, v22.4s
        fmul            v3.4s, v3.4s, v22.4s
        fmaxnm          v0.4s, v0.4s, v23.4s
        fmaxnm          v1.4s, v1.4s, v23.4s
        fmaxnm          v2.4s, v2.4s, v23.4s
        fmaxnm          v3.4s, v3.4s, v23.4s
        fminnm          v0.4s, v0.4s, v22.4s
        fminnm          v1.4s, v1.4s, v22.4s
        fminnm          v2.4s, v2.4s, v22.4s
        fminnm          v3.4s, v3.4s, v22.4s
        fcvtns          v0.4s, v0.4s
        fcvtns          v1.4s, v1.4s
        fcvtns          v2.4s, v2.4s
        fcvtns          v3.4s, v3.4s
        xtn             v0.4h, v0.4s
        xtn2            v0.8h, v1.4s
        xtn             v2.4h, v2.4s
        xtn2            v2.8h, v3.4s
        sub             w2, w2, #16
        stp             q0, q2, [x0], #32
        cmp             w2, #16
        b.ge            1b
2:
        cmp             w2, #8
        b.lt            25f
        ldp             q0, q1, [x5], #32
    .if \is_be
        rev32           v0.16b, v0.16b
        rev32           v1.16b, v1.16b
    .endif
        fmul            v0.4s, v0.4s, v22.4s
        fmul            v1.4s, v1.4s, v22.4s
        fmaxnm          v0.4s, v0.4s, v23.4s
        fmaxnm          v1.4s, v1.4s, v23.4s
        fminnm          v0.4s, v0.4s, v22.4s
        fminnm          v1.4s, v1.4s, v22.4s
        fcvtns          v0.4s, v0.4s
        fcvtns          v1.4s, v1.4s
        xtn             v0.4h, v0.4s
        xtn2            v0.8h, v1.4s
        sub             w2, w2, #8
        str             q0, [x0], #16
25:
        cbz             w2, 3f
26:
        ldr             w6, [x5], #4
    .if \is_be
        rev             w6, w6
    .endif
        fmov            s0, w6
        fmul            s0, s0, s22
        fmaxnm          s0, s0, s23
        fminnm          s0, s0, s22
        fcvtns          w6, s0
        strh            w6, [x0], #2
        subs            w2, w2, #1
        b.gt            26b
3:
        ret
endfunc
.endm

PLANAR_RGBF32_INPUT le, 0
PLANAR_RGBF32_INPUT be, 1
