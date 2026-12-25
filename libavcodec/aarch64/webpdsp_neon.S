/*
 * WebP decoder AArch64 NEON DSP functions
 * Copyright (c) 2026 Deckard Player Contributors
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

const webp_add_green_tbl, align=4
        .byte 255,  2, 255,  2,  255,  6, 255,  6
        .byte 255, 10, 255, 10,  255, 14, 255, 14
endconst

/*
 * void ff_webp_add_green_neon(uint8_t *dst, int width)
 * For each ARGB pixel [A, R, G, B]: R += G; B += G.
 */
function ff_webp_add_green_neon, export=1
        cmp             w1, #0
        b.le            9f
        movrel          x2, webp_add_green_tbl
        ldr             q16, [x2]
        subs            w1, w1, #16
        b.lt            2f
1:
        ldp             q0, q1, [x0, #0]
        ldp             q2, q3, [x0, #32]
        tbl             v4.16b, {v0.16b}, v16.16b
        tbl             v5.16b, {v1.16b}, v16.16b
        tbl             v6.16b, {v2.16b}, v16.16b
        tbl             v7.16b, {v3.16b}, v16.16b
        add             v0.16b, v0.16b, v4.16b
        add             v1.16b, v1.16b, v5.16b
        add             v2.16b, v2.16b, v6.16b
        add             v3.16b, v3.16b, v7.16b
        stp             q0, q1, [x0, #0]
        stp             q2, q3, [x0, #32]
        add             x0, x0, #64
        subs            w1, w1, #16
        b.ge            1b
2:
        adds            w1, w1, #16
        subs            w1, w1, #4
        b.lt            4f
3:
        ldr             q0, [x0]
        tbl             v4.16b, {v0.16b}, v16.16b
        add             v0.16b, v0.16b, v4.16b
        str             q0, [x0], #16
        subs            w1, w1, #4
        b.ge            3b
4:
        adds            w1, w1, #4
        cbz             w1, 9f
5:
        ldrb            w2, [x0, #2]
        ldrb            w3, [x0, #1]
        ldrb            w4, [x0, #3]
        add             w3, w3, w2
        add             w4, w4, w2
        strb            w3, [x0, #1]
        strb            w4, [x0, #3]
        add             x0, x0, #4
        subs            w1, w1, #1
        b.ne            5b
9:
        ret
endfunc

/*
 * void ff_webp_color_transform_span_neon(uint8_t *dst, int width,
 *                                        int g2r, int g2b, int r2b)
 */
function ff_webp_color_transform_span_neon, export=1
        cmp             w1, #0
        b.le            9f
        sxtb            w2, w2
        sxtb            w3, w3
        sxtb            w4, w4
        dup             v4.16b, w2              // g2r
        dup             v5.16b, w3              // g2b
        dup             v6.16b, w4              // r2b
        subs            w1, w1, #16
        b.lt            2f
1:
        ld4             {v0.16b, v1.16b, v2.16b, v3.16b}, [x0]
        smull           v16.8h, v2.8b,  v4.8b
        smull2          v17.8h, v2.16b, v4.16b
        shrn            v16.8b, v16.8h, #5
        shrn2           v16.16b, v17.8h, #5
        add             v1.16b, v1.16b, v16.16b // R' = R + delta(g2r, G)

        smull           v18.8h, v2.8b,  v5.8b
        smull2          v19.8h, v2.16b, v5.16b
        shrn            v18.8b, v18.8h, #5
        shrn2           v18.16b, v19.8h, #5
        add             v3.16b, v3.16b, v18.16b // B += delta(g2b, G)

        smull           v20.8h, v1.8b,  v6.8b
        smull2          v21.8h, v1.16b, v6.16b
        shrn            v20.8b, v20.8h, #5
        shrn2           v20.16b, v21.8h, #5
        add             v3.16b, v3.16b, v20.16b // B += delta(r2b, R')

        st4             {v0.16b, v1.16b, v2.16b, v3.16b}, [x0], #64
        subs            w1, w1, #16
        b.ge            1b
2:
        adds            w1, w1, #16
        cmp             w1, #8
        b.lt            4f
        ld4             {v0.8b, v1.8b, v2.8b, v3.8b}, [x0]
        smull           v16.8h, v2.8b, v4.8b
        shrn            v16.8b, v16.8h, #5
        add             v1.8b,  v1.8b, v16.8b

        smull           v18.8h, v2.8b, v5.8b
        shrn            v18.8b, v18.8h, #5
        add             v3.8b,  v3.8b, v18.8b

        smull           v20.8h, v1.8b, v6.8b
        shrn            v20.8b, v20.8h, #5
        add             v3.8b,  v3.8b, v20.8b

        st4             {v0.8b, v1.8b, v2.8b, v3.8b}, [x0], #32
        sub             w1, w1, #8
4:
        cbz             w1, 9f
5:
        ldrsb           w5, [x0, #2]            // (int8_t)G
        ldrb            w6, [x0, #1]            // R
        ldrb            w7, [x0, #3]            // B
        mul             w8, w2, w5
        add             w6, w6, w8, asr #5
        strb            w6, [x0, #1]
        sxtb            w6, w6                  // (int8_t)R'
        mul             w8, w3, w5
        mul             w9, w4, w6
        add             w7, w7, w8, asr #5
        add             w7, w7, w9, asr #5
        strb            w7, [x0, #3]
        add             x0, x0, #4
        subs            w1, w1, #1
        b.ne            5b
9:
        ret
endfunc

/*
 * Predictor 0: dst[0] += 0xFF (alpha -= 1)
 */
function ff_webp_pred0_neon, export=1
        cmp             w2, #0
        b.le            9f
        mov             w3, #0xff
        dup             v16.4s, w3
        subs            w2, w2, #16
        b.lt            2f
1:
        ldp             q0, q1, [x0, #0]
        ldp             q2, q3, [x0, #32]
        add             v0.16b, v0.16b, v16.16b
        add             v1.16b, v1.16b, v16.16b
        add             v2.16b, v2.16b, v16.16b
        add             v3.16b, v3.16b, v16.16b
        stp             q0, q1, [x0, #0]
        stp             q2, q3, [x0, #32]
        add             x0, x0, #64
        subs            w2, w2, #16
        b.ge            1b
2:
        adds            w2, w2, #16
        subs            w2, w2, #4
        b.lt            4f
3:
        ldr             q0, [x0]
        add             v0.16b, v0.16b, v16.16b
        str             q0, [x0], #16
        subs            w2, w2, #4
        b.ge            3b
4:
        adds            w2, w2, #4
        cbz             w2, 9f
5:
        ldrb            w3, [x0]
        sub             w3, w3, #1
        strb            w3, [x0]
        add             x0, x0, #4
        subs            w2, w2, #1
        b.ne            5b
9:
        ret
endfunc

/*
 * Predictor 1: horizontal 4-byte-lane prefix sum (Hillis-Steele 8px/iter)
 */
function ff_webp_pred1_neon, export=1
        cmp             w2, #0
        b.le            9f
        sub             x3, x0, #4
        ld1r            {v16.4s}, [x3]          // prev pixel replicated x4
        movi            v17.16b, #0
        subs            w2, w2, #8
        b.lt            2f
1:
        ldp             q0, q2, [x0]
        ext             v1.16b, v17.16b, v0.16b, #12
        ext             v3.16b, v17.16b, v2.16b, #12
        add             v0.16b, v0.16b,  v1.16b
        add             v2.16b, v2.16b,  v3.16b
        ext             v1.16b, v17.16b, v0.16b, #8
        ext             v3.16b, v17.16b, v2.16b, #8
        add             v0.16b, v0.16b,  v1.16b
        add             v2.16b, v2.16b,  v3.16b
        add             v0.16b, v0.16b,  v16.16b
        dup             v16.4s, v0.s[3]
        add             v2.16b, v2.16b,  v16.16b
        dup             v16.4s, v2.s[3]
        stp             q0, q2, [x0], #32
        subs            w2, w2, #8
        b.ge            1b
2:
        adds            w2, w2, #8
        cmp             w2, #4
        b.lt            4f
        ldr             q0, [x0]
        ext             v1.16b, v17.16b, v0.16b, #12
        add             v0.16b, v0.16b,  v1.16b
        ext             v1.16b, v17.16b, v0.16b, #8
        add             v0.16b, v0.16b,  v1.16b
        add             v0.16b, v0.16b,  v16.16b
        dup             v16.4s, v0.s[3]
        str             q0, [x0], #16
        sub             w2, w2, #4
4:
        cbz             w2, 9f
5:
        ldr             s0, [x0]
        add             v0.8b, v0.8b, v16.8b
        str             s0, [x0], #4
        mov             v16.8b, v0.8b
        subs            w2, w2, #1
        b.ne            5b
9:
        ret
endfunc

/*
 * Predictor 2 / 3 / 4: dst += top / (top + 4) / (top - 4)
 */
function ff_webp_pred3_neon, export=1
        add             x1, x1, #4
        b               X(ff_webp_pred2_neon)
endfunc

function ff_webp_pred4_neon, export=1
        sub             x1, x1, #4
        b               X(ff_webp_pred2_neon)
endfunc

function ff_webp_pred2_neon, export=1
        cmp             w2, #0
        b.le            9f
        subs            w2, w2, #32
        b.lt            20f
1:
        ldp             q0,  q1,  [x0, #0]
        ldp             q2,  q3,  [x0, #32]
        ldp             q4,  q5,  [x1, #0]
        ldp             q6,  q7,  [x1, #32]
        ldp             q16, q17, [x0, #64]
        ldp             q18, q19, [x0, #96]
        ldp             q20, q21, [x1, #64]
        ldp             q22, q23, [x1, #96]
        add             v0.16b,  v0.16b,  v4.16b
        add             v1.16b,  v1.16b,  v5.16b
        add             v2.16b,  v2.16b,  v6.16b
        add             v3.16b,  v3.16b,  v7.16b
        add             v16.16b, v16.16b, v20.16b
        add             v17.16b, v17.16b, v21.16b
        add             v18.16b, v18.16b, v22.16b
        add             v19.16b, v19.16b, v23.16b
        stp             q0,  q1,  [x0, #0]
        stp             q2,  q3,  [x0, #32]
        stp             q16, q17, [x0, #64]
        stp             q18, q19, [x0, #96]
        add             x0, x0, #128
        add             x1, x1, #128
        subs            w2, w2, #32
        b.ge            1b
20:
        adds            w2, w2, #32
        subs            w2, w2, #4
        b.lt            4f
3:
        ldr             q0, [x0]
        ldr             q4, [x1], #16
        add             v0.16b, v0.16b, v4.16b
        str             q0, [x0], #16
        subs            w2, w2, #4
        b.ge            3b
4:
        adds            w2, w2, #4
        cbz             w2, 9f
5:
        ldr             s0, [x0]
        ldr             s4, [x1], #4
        add             v0.8b, v0.8b, v4.8b
        str             s0, [x0], #4
        subs            w2, w2, #1
        b.ne            5b
9:
        ret
endfunc

/*
 * Predictor 5: dst += (top + ((p_l + top_r) >> 1)) >> 1
 */
function ff_webp_pred5_neon, export=1
        cmp             w2, #0
        b.le            9f
        ldr             s0, [x0, #-4]           // p_l
        ldr             s1, [x1]                // top
1:
        ldr             s2, [x1, #4]            // top_r
        ldr             s3, [x0]                // residual
        uhadd           v0.8b, v0.8b, v2.8b     // (p_l + top_r) >> 1
        uhadd           v0.8b, v0.8b, v1.8b     // (top + avg) >> 1
        add             v0.8b, v0.8b, v3.8b     // new p_l
        str             s0, [x0], #4
        add             x1, x1, #4
        mov             v1.8b, v2.8b            // next top = top_r
        subs            w2, w2, #1
        b.ne            1b
9:
        ret
endfunc

/*
 * Predictor 6 / 7: dst += (p_l + top[-4]) >> 1 / (p_l + top[0]) >> 1
 */
function ff_webp_pred6_neon, export=1
        sub             x1, x1, #4
        b               X(ff_webp_pred7_neon)
endfunc

function ff_webp_pred7_neon, export=1
        cmp             w2, #0
        b.le            9f
        ldr             s0, [x0, #-4]           // p_l
1:
        ldr             s1, [x1], #4            // top (or p_tl)
        ldr             s2, [x0]                // residual
        uhadd           v0.8b, v0.8b, v1.8b
        add             v0.8b, v0.8b, v2.8b
        str             s0, [x0], #4
        subs            w2, w2, #1
        b.ne            1b
9:
        ret
endfunc

/*
 * Predictor 8 / 9: dst += (top[-4] + top[0]) >> 1 / (top[0] + top[4]) >> 1
 */
function ff_webp_pred9_neon, export=1
        add             x1, x1, #4
        b               X(ff_webp_pred8_neon)
endfunc

function ff_webp_pred8_neon, export=1
        cmp             w2, #0
        b.le            9f
        sub             x3, x1, #4
        subs            w2, w2, #16
        b.lt            2f
        ld1             {v20.s}[3], [x3]        // top[-4] in bytes 12..15
1:
        ldp             q0, q1, [x0, #0]
        ldp             q2, q3, [x0, #32]
        ldp             q4, q5, [x1, #0]
        ldp             q6, q7, [x1, #32]
        ext             v16.16b, v20.16b, v4.16b, #12
        ext             v17.16b, v4.16b,  v5.16b, #12
        ext             v18.16b, v5.16b,  v6.16b, #12
        ext             v19.16b, v6.16b,  v7.16b, #12
        mov             v20.16b, v7.16b
        uhadd           v16.16b, v16.16b, v4.16b
        uhadd           v17.16b, v17.16b, v5.16b
        uhadd           v18.16b, v18.16b, v6.16b
        uhadd           v19.16b, v19.16b, v7.16b
        add             v0.16b,  v0.16b,  v16.16b
        add             v1.16b,  v1.16b,  v17.16b
        add             v2.16b,  v2.16b,  v18.16b
        add             v3.16b,  v3.16b,  v19.16b
        stp             q0, q1, [x0, #0]
        stp             q2, q3, [x0, #32]
        add             x0, x0, #64
        add             x1, x1, #64
        subs            w2, w2, #16
        b.ge            1b
2:
        adds            w2, w2, #16
        subs            w2, w2, #4
        b.lt            4f
        sub             x3, x1, #4
3:
        ldr             q0, [x0]
        ldr             q4, [x1], #16
        ldr             q5, [x3], #16
        uhadd           v4.16b, v4.16b, v5.16b
        add             v0.16b, v0.16b, v4.16b
        str             q0, [x0], #16
        subs            w2, w2, #4
        b.ge            3b
4:
        adds            w2, w2, #4
        cbz             w2, 9f
        ldr             s5, [x1, #-4]
5:
        ldr             s4, [x1], #4
        ldr             s0, [x0]
        uhadd           v5.8b, v5.8b, v4.8b
        add             v0.8b, v0.8b, v5.8b
        str             s0, [x0], #4
        mov             v5.8b, v4.8b
        subs            w2, w2, #1
        b.ne            5b
9:
        ret
endfunc

/*
 * Predictor 10: dst += (((p_l + p_tl) >> 1) + ((top + top_r) >> 1)) >> 1
 */
function ff_webp_pred10_neon, export=1
        cmp             w2, #0
        b.le            9f
        ldr             s0, [x0, #-4]           // p_l
        ldr             s1, [x1, #-4]           // p_tl
        ldr             s2, [x1, #0]            // top
1:
        ldr             s3, [x1, #4]            // top_r
        ldr             s4, [x0]                // residual
        uhadd           v5.8b, v2.8b, v3.8b     // (top + top_r) >> 1
        uhadd           v0.8b, v0.8b, v1.8b     // (p_l + p_tl) >> 1
        uhadd           v0.8b, v0.8b, v5.8b     // final avg
        add             v0.8b, v0.8b, v4.8b     // new p_l
        str             s0, [x0], #4
        add             x1, x1, #4
        mov             v1.8b, v2.8b            // next p_tl = top
        mov             v2.8b, v3.8b            // next top  = top_r
        subs            w2, w2, #1
        b.ne            1b
9:
        ret
endfunc

/*
 * Predictor 11: Select predictor (100% branchless via uabd + uaddlv + cmhi + bsl)
 */
function ff_webp_pred11_neon, export=1
        cmp             w2, #0
        b.le            9f
        ldr             s0, [x0, #-4]           // p_l (upper bytes zeroed)
        ldr             s1, [x1, #-4]           // p_tl (upper bytes zeroed)
1:
        ldr             s2, [x1], #4            // top (upper bytes zeroed)
        ldr             s3, [x0]                // residual (upper bytes zeroed)
        uabd            v4.8b, v0.8b, v1.8b     // |p_l - p_tl|
        uabd            v5.8b, v2.8b, v1.8b     // |top - p_tl|
        uaddlv          h4, v4.8b               // sum_l
        uaddlv          h5, v5.8b               // sum_t
        cmhi            v4.4h, v4.4h, v5.4h     // mask = (sum_l > sum_t) ? -1 : 0
        dup             v4.4h, v4.h[0]
        bsl             v4.8b, v0.8b, v2.8b     // (diff > 0) ? p_l : top
        add             v0.8b, v4.8b, v3.8b     // new p_l (upper bytes stay 0)
        str             s0, [x0], #4
        mov             v1.8b, v2.8b            // next p_tl = top
        subs            w2, w2, #1
        b.ne            1b
9:
        ret
endfunc

/*
 * Predictor 12: dst += av_clip_uint8(p_l + (top - p_tl))
 * Precomputes (top - p_tl) off the loop-carried p_l dependency chain (3-stage chain!).
 */
function ff_webp_pred12_neon, export=1
        cmp             w2, #0
        b.le            9f
        ldr             s0, [x0, #-4]           // p_l
        ldr             s1, [x1, #-4]           // p_tl
1:
        ldr             s2, [x1], #4            // top
        ldr             s3, [x0]                // residual
        usubl           v4.8h, v2.8b, v1.8b     // top - p_tl (off critical path!)
        mov             v1.8b, v2.8b            // next p_tl = top
        uaddw           v4.8h, v4.8h, v0.8b     // (top - p_tl) + p_l
        sqxtun          v4.8b, v4.8h            // av_clip_uint8
        add             v0.8b, v4.8b, v3.8b     // new p_l
        str             s0, [x0], #4
        subs            w2, w2, #1
        b.ne            1b
9:
        ret
endfunc

/*
 * Predictor 13: d = (p_l + top) >> 1; dst += av_clip_uint8(d + (d - p_tl) / 2)
 * Uses exact identity av_clip_uint8((3*d - p_tl + (p_tl > d)) >> 1) via sqshrun #1!
 */
function ff_webp_pred13_neon, export=1
        cmp             w2, #0
        b.le            9f
        ldr             s0, [x0, #-4]           // p_l
        ldr             s1, [x1, #-4]           // p_tl
1:
        ldr             s2, [x1], #4            // top
        ldr             s3, [x0]                // residual
        uhadd           v4.8b, v0.8b, v2.8b     // d = (p_l + top) >> 1
        usubl           v5.8h, v4.8b, v1.8b     // d - p_tl
        cmhi            v6.8b, v1.8b, v4.8b     // (p_tl > d) ? -1 : 0 (signed byte)
        ushll           v7.8h, v4.8b, #1        // 2*d
        mov             v1.8b, v2.8b            // next p_tl = top
        ssubw           v5.8h, v5.8h, v6.8b     // d - p_tl + (p_tl > d)
        add             v5.8h, v5.8h, v7.8h     // 3*d - p_tl + (p_tl > d)
        sqshrun         v5.8b, v5.8h, #1        // av_clip_uint8(s >> 1)
        add             v0.8b, v5.8b, v3.8b     // new p_l
        str             s0, [x0], #4
        subs            w2, w2, #1
        b.ne            1b
9:
        ret
endfunc

/*
 * void ff_webp_expand_pal8_neon(uint8_t *dst, const uint32_t *palette, int width)
 * 8-way unrolled parallel L1 palette gather with non-aliasing store batching.
 */
function ff_webp_expand_pal8_neon, export=1
        cmp             w2, #0
        b.le            9f
        subs            w2, w2, #8
        b.lt            2f
1:
        ldrb            w3,  [x0, #2]
        ldrb            w4,  [x0, #6]
        ldrb            w5,  [x0, #10]
        ldrb            w6,  [x0, #14]
        ldrb            w7,  [x0, #18]
        ldrb            w8,  [x0, #22]
        ldrb            w9,  [x0, #26]
        ldrb            w10, [x0, #30]
        ldr             w11, [x1, x3,  lsl #2]
        ldr             w12, [x1, x4,  lsl #2]
        ldr             w13, [x1, x5,  lsl #2]
        ldr             w14, [x1, x6,  lsl #2]
        ldr             w15, [x1, x7,  lsl #2]
        ldr             w16, [x1, x8,  lsl #2]
        ldr             w17, [x1, x9,  lsl #2]
        ldr             w3,  [x1, x10, lsl #2]
        stp             w11, w12, [x0, #0]
        stp             w13, w14, [x0, #8]
        stp             w15, w16, [x0, #16]
        stp             w17, w3,  [x0, #24]
        add             x0, x0, #32
        subs            w2, w2, #8
        b.ge            1b
2:
        adds            w2, w2, #8
        cbz             w2, 9f
3:
        ldrb            w3, [x0, #2]
        ldr             w4, [x1, x3, lsl #2]
        str             w4, [x0], #4
        subs            w2, w2, #1
        b.ne            3b
9:
        ret
endfunc

/*
 * void ff_webp_unpack_pal4_rev_neon(uint8_t *row, const uint32_t *palette,
 *                                   const uint8_t *pal_planar, int width)
 * Right-to-left fused 4-bit unpack + 16-entry palette lookup via NEON tbl!
 */
function ff_webp_unpack_pal4_rev_neon, export=1
        cmp             w3, #0
        b.le            9f
        lsr             w4, w3, #1              // full = width >> 1
        tbz             w3, #0, 1f
        // Handle trailing odd pixel at width - 1
        add             x5, x0, x4, lsl #2
        ldrb            w6, [x5, #2]
        and             w6, w6, #15
        ldr             w7, [x1, x6, lsl #2]
        sub             w8, w3, #1
        str             w7, [x0, w8, uxtw #2]
1:
        cbz             w4, 9f
        cmp             w4, #8
        b.lt            3f

        ldp             q0, q1, [x2, #0]        // A[0..15], R[0..15]
        ldp             q2, q3, [x2, #32]       // G[0..15], B[0..15]
        movi            v24.16b, #15
        add             x5, x0, x4, lsl #2      // src end
        add             x6, x0, x4, lsl #3      // dst end
        subs            w4, w4, #8
2:
        sub             x5, x5, #32
        sub             x6, x6, #64
        ld4             {v4.8b, v5.8b, v6.8b, v7.8b}, [x5]
        and             v16.8b,  v6.8b,   v24.8b
        ushr            v17.8b,  v6.8b,   #4
        zip1            v18.16b, v16.16b, v17.16b
        tbl             v20.16b, {v0.16b}, v18.16b
        tbl             v21.16b, {v1.16b}, v18.16b
        tbl             v22.16b, {v2.16b}, v18.16b
        tbl             v23.16b, {v3.16b}, v18.16b
        st4             {v20.16b, v21.16b, v22.16b, v23.16b}, [x6]
        subs            w4, w4, #8
        b.ge            2b
        adds            w4, w4, #8
        cbz             w4, 9f
3:
        sub             w4, w4, #1
4:
        add             x5, x0, w4, uxtw #2
        ldrb            w6, [x5, #2]
        and             w7, w6, #15
        lsr             w6, w6, #4
        ldr             w8, [x1, x7, lsl #2]
        ldr             w9, [x1, x6, lsl #2]
        add             x6, x0, w4, uxtw #3
        stp             w8, w9, [x6]
        subs            w4, w4, #1
        b.ge            4b
9:
        ret
endfunc

/*
 * void ff_webp_extract_green_neon(uint8_t *dst, const uint8_t *src_argb, int width)
 */
function ff_webp_extract_green_neon, export=1
        cmp             w2, #0
        b.le            9f
        subs            w2, w2, #32
        b.lt            2f
1:
        ld4             {v0.16b, v1.16b, v2.16b, v3.16b}, [x1], #64
        ld4             {v4.16b, v5.16b, v6.16b, v7.16b}, [x1], #64
        stp             q2, q6, [x0], #32
        subs            w2, w2, #32
        b.ge            1b
2:
        adds            w2, w2, #32
        cmp             w2, #16
        b.lt            3f
        ld4             {v0.16b, v1.16b, v2.16b, v3.16b}, [x1], #64
        str             q2, [x0], #16
        sub             w2, w2, #16
3:
        cmp             w2, #8
        b.lt            4f
        ld4             {v0.8b, v1.8b, v2.8b, v3.8b}, [x1], #32
        str             d2, [x0], #8
        sub             w2, w2, #8
4:
        cbz             w2, 9f
5:
        ldrb            w3, [x1, #2]
        add             x1, x1, #4
        strb            w3, [x0], #1
        subs            w2, w2, #1
        b.ne            5b
9:
        ret
endfunc

/*
 * void ff_webp_alpha_filter_vert_neon(uint8_t *dst, const uint8_t *top, int width)
 */
function ff_webp_alpha_filter_vert_neon, export=1
        cmp             w2, #0
        b.le            9f
        subs            w2, w2, #64
        b.lt            2f
1:
        ldp             q0, q1, [x0, #0]
        ldp             q2, q3, [x0, #32]
        ldp             q4, q5, [x1, #0]
        ldp             q6, q7, [x1, #32]
        add             v0.16b, v0.16b, v4.16b
        add             v1.16b, v1.16b, v5.16b
        add             v2.16b, v2.16b, v6.16b
        add             v3.16b, v3.16b, v7.16b
        stp             q0, q1, [x0, #0]
        stp             q2, q3, [x0, #32]
        add             x0, x0, #64
        add             x1, x1, #64
        subs            w2, w2, #64
        b.ge            1b
2:
        adds            w2, w2, #64
        subs            w2, w2, #16
        b.lt            4f
3:
        ldr             q0, [x0]
        ldr             q4, [x1], #16
        add             v0.16b, v0.16b, v4.16b
        str             q0, [x0], #16
        subs            w2, w2, #16
        b.ge            3b
4:
        adds            w2, w2, #16
        cbz             w2, 9f
5:
        ldrb            w3, [x0]
        ldrb            w4, [x1], #1
        add             w3, w3, w4
        strb            w3, [x0], #1
        subs            w2, w2, #1
        b.ne            5b
9:
        ret
endfunc

/*
 * void ff_webp_alpha_filter_horiz_neon(uint8_t *dst, int width)
 * Parallel 16-byte Hillis-Steele byte-wise prefix sum.
 */
function ff_webp_alpha_filter_horiz_neon, export=1
        cmp             w1, #0
        b.le            9f
        sub             x2, x0, #1
        ld1r            {v16.16b}, [x2]         // dst[-1] replicated x16
        movi            v17.16b, #0
        subs            w1, w1, #16
        b.lt            2f
1:
        ldr             q0, [x0]
        ext             v1.16b, v17.16b, v0.16b, #15
        add             v0.16b, v0.16b,  v1.16b
        ext             v1.16b, v17.16b, v0.16b, #14
        add             v0.16b, v0.16b,  v1.16b
        ext             v1.16b, v17.16b, v0.16b, #12
        add             v0.16b, v0.16b,  v1.16b
        ext             v1.16b, v17.16b, v0.16b, #8
        add             v0.16b, v0.16b,  v1.16b
        add             v0.16b, v0.16b,  v16.16b
        dup             v16.16b, v0.b[15]
        str             q0, [x0], #16
        subs            w1, w1, #16
        b.ge            1b
2:
        adds            w1, w1, #16
        cbz             w1, 9f
        umov            w2, v16.b[0]
3:
        ldrb            w3, [x0]
        add             w2, w2, w3
        strb            w2, [x0], #1
        subs            w1, w1, #1
        b.ne            3b
9:
        ret
endfunc
