/*
 * Copyright (c) 2026 Deckard Media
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

// All public functions in this file have the signature:
// void (*intra_pred)(uint8_t *dst, ptrdiff_t stride,
//                    const uint8_t *left, const uint8_t *top);
// x0 = dst, x1 = stride, x2 = left, x3 = top

// ============================================================================
// Vertical prediction (VERT_PRED)
// ============================================================================

function ff_vp9_ipred_vert_4x4_neon, export=1
        ldr             w4,  [x3]
        add             x5,  x0,  x1, lsl #1
        str             w4,  [x0]
        str             w4,  [x0, x1]
        str             w4,  [x5]
        str             w4,  [x5, x1]
        ret
endfunc

function ff_vp9_ipred_vert_8x8_neon, export=1
        ldr             x4,  [x3]
        add             x5,  x0,  x1, lsl #1
        add             x6,  x5,  x1, lsl #1
        add             x7,  x6,  x1, lsl #1
        str             x4,  [x0]
        str             x4,  [x0, x1]
        str             x4,  [x5]
        str             x4,  [x5, x1]
        str             x4,  [x6]
        str             x4,  [x6, x1]
        str             x4,  [x7]
        str             x4,  [x7, x1]
        ret
endfunc

.macro fill16_16rows_q reg
        add             x5,  x0,  x1, lsl #1
        lsl             x4,  x1,  #2
        str             \reg, [x0]
        str             \reg, [x0, x1]
        add             x0,  x0,  x4
        str             \reg, [x5]
        str             \reg, [x5, x1]
        add             x5,  x5,  x4
        str             \reg, [x0]
        str             \reg, [x0, x1]
        add             x0,  x0,  x4
        str             \reg, [x5]
        str             \reg, [x5, x1]
        add             x5,  x5,  x4
        str             \reg, [x0]
        str             \reg, [x0, x1]
        add             x0,  x0,  x4
        str             \reg, [x5]
        str             \reg, [x5, x1]
        add             x5,  x5,  x4
        str             \reg, [x0]
        str             \reg, [x0, x1]
        str             \reg, [x5]
        str             \reg, [x5, x1]
.endm

.macro fill32_32rows_q r0, r1
        add             x5,  x0,  x1
        lsl             x4,  x1,  #1
.rept 15
        stp             \r0, \r1, [x0]
        add             x0,  x0,  x4
        stp             \r0, \r1, [x5]
        add             x5,  x5,  x4
.endr
        stp             \r0, \r1, [x0]
        stp             \r0, \r1, [x5]
.endm

function ff_vp9_ipred_vert_16x16_neon, export=1
        ldr             q0,  [x3]
        fill16_16rows_q q0
        ret
endfunc

function ff_vp9_ipred_vert_32x32_neon, export=1
        ldp             q0,  q1,  [x3]
        fill32_32rows_q q0, q1
        ret
endfunc

// ============================================================================
// DC predictions (DC, DC_LEFT, DC_TOP, DC_128, DC_127, DC_129)
// ============================================================================

.macro fill_4x4_gpr wreg
        add             x5,  x0,  x1, lsl #1
        str             \wreg, [x0]
        str             \wreg, [x0, x1]
        str             \wreg, [x5]
        str             \wreg, [x5, x1]
.endm

.macro fill_8x8_gpr xreg
        add             x5,  x0,  x1, lsl #1
        add             x6,  x5,  x1, lsl #1
        add             x7,  x6,  x1, lsl #1
        str             \xreg, [x0]
        str             \xreg, [x0, x1]
        str             \xreg, [x5]
        str             \xreg, [x5, x1]
        str             \xreg, [x6]
        str             \xreg, [x6, x1]
        str             \xreg, [x7]
        str             \xreg, [x7, x1]
.endm

function ff_vp9_ipred_dc_128_4x4_neon, export=1
        mov             w4,  #0x80808080
        fill_4x4_gpr    w4
        ret
endfunc

function ff_vp9_ipred_dc_127_4x4_neon, export=1
        mov             w4,  #0x7f7f7f7f
        fill_4x4_gpr    w4
        ret
endfunc

function ff_vp9_ipred_dc_129_4x4_neon, export=1
        mov             w4,  #0x81818181
        fill_4x4_gpr    w4
        ret
endfunc

function ff_vp9_ipred_dc_left_4x4_neon, export=1
        ldr             s0,  [x2]
        add             x5,  x0,  x1, lsl #1
        uaddlv          h0,  v0.8b
        rshrn           v0.8b, v0.8h, #2
        dup             v0.8b, v0.b[0]
        str             s0,  [x0]
        str             s0,  [x0, x1]
        str             s0,  [x5]
        str             s0,  [x5, x1]
        ret
endfunc

function ff_vp9_ipred_dc_top_4x4_neon, export=1
        ldr             s0,  [x3]
        add             x5,  x0,  x1, lsl #1
        uaddlv          h0,  v0.8b
        rshrn           v0.8b, v0.8h, #2
        dup             v0.8b, v0.b[0]
        str             s0,  [x0]
        str             s0,  [x0, x1]
        str             s0,  [x5]
        str             s0,  [x5, x1]
        ret
endfunc

function ff_vp9_ipred_dc_4x4_neon, export=1
        ldr             s0,  [x2]
        ld1             {v0.s}[1], [x3]
        add             x5,  x0,  x1, lsl #1
        uaddlv          h0,  v0.8b
        rshrn           v0.8b, v0.8h, #3
        dup             v0.8b, v0.b[0]
        str             s0,  [x0]
        str             s0,  [x0, x1]
        str             s0,  [x5]
        str             s0,  [x5, x1]
        ret
endfunc

function ff_vp9_ipred_dc_128_8x8_neon, export=1
        mov             x4,  #0x8080808080808080
        fill_8x8_gpr    x4
        ret
endfunc

function ff_vp9_ipred_dc_127_8x8_neon, export=1
        mov             x4,  #0x7f7f7f7f7f7f7f7f
        fill_8x8_gpr    x4
        ret
endfunc

function ff_vp9_ipred_dc_129_8x8_neon, export=1
        mov             x4,  #0x8181818181818181
        fill_8x8_gpr    x4
        ret
endfunc

function ff_vp9_ipred_dc_left_8x8_neon, export=1
        ldr             d0,  [x2]
        uaddlv          h0,  v0.8b
        rshrn           v0.8b, v0.8h, #3
        dup             v0.8b, v0.b[0]
        b               .L_fill_8x8_8
endfunc

function ff_vp9_ipred_dc_top_8x8_neon, export=1
        ldr             d0,  [x3]
        uaddlv          h0,  v0.8b
        rshrn           v0.8b, v0.8h, #3
        dup             v0.8b, v0.b[0]
        b               .L_fill_8x8_8
endfunc

function ff_vp9_ipred_dc_8x8_neon, export=1
        ldr             d0,  [x2]
        ld1             {v0.d}[1], [x3]
        uaddlv          h0,  v0.16b
        rshrn           v0.8b, v0.8h, #4
        dup             v0.8b, v0.b[0]
.L_fill_8x8_8:
        add             x5,  x0,  x1, lsl #1
        add             x6,  x5,  x1, lsl #1
        add             x7,  x6,  x1, lsl #1
        str             d0,  [x0]
        str             d0,  [x0, x1]
        str             d0,  [x5]
        str             d0,  [x5, x1]
        str             d0,  [x6]
        str             d0,  [x6, x1]
        str             d0,  [x7]
        str             d0,  [x7, x1]
        ret
endfunc

function ff_vp9_ipred_dc_128_16x16_neon, export=1
        movi            v0.16b, #128
        fill16_16rows_q q0
        ret
endfunc

function ff_vp9_ipred_dc_127_16x16_neon, export=1
        movi            v0.16b, #127
        fill16_16rows_q q0
        ret
endfunc

function ff_vp9_ipred_dc_129_16x16_neon, export=1
        movi            v0.16b, #129
        fill16_16rows_q q0
        ret
endfunc

function ff_vp9_ipred_dc_left_16x16_neon, export=1
        ldr             q0,  [x2]
        uaddlv          h0,  v0.16b
        rshrn           v0.8b, v0.8h, #4
        dup             v0.16b, v0.b[0]
        b               .L_fill_16x16_8
endfunc

function ff_vp9_ipred_dc_top_16x16_neon, export=1
        ldr             q0,  [x3]
        uaddlv          h0,  v0.16b
        rshrn           v0.8b, v0.8h, #4
        dup             v0.16b, v0.b[0]
        b               .L_fill_16x16_8
endfunc

function ff_vp9_ipred_dc_16x16_neon, export=1
        ldr             q0,  [x2]
        ldr             q1,  [x3]
        uaddlv          h0,  v0.16b
        uaddlv          h1,  v1.16b
        add             v0.4h, v0.4h, v1.4h
        rshrn           v0.8b, v0.8h, #5
        dup             v0.16b, v0.b[0]
.L_fill_16x16_8:
        fill16_16rows_q q0
        ret
endfunc

function ff_vp9_ipred_dc_128_32x32_neon, export=1
        movi            v0.16b, #128
        fill32_32rows_q q0, q0
        ret
endfunc

function ff_vp9_ipred_dc_127_32x32_neon, export=1
        movi            v0.16b, #127
        fill32_32rows_q q0, q0
        ret
endfunc

function ff_vp9_ipred_dc_129_32x32_neon, export=1
        movi            v0.16b, #129
        fill32_32rows_q q0, q0
        ret
endfunc

function ff_vp9_ipred_dc_left_32x32_neon, export=1
        ldp             q0,  q1,  [x2]
        uaddlv          h0,  v0.16b
        uaddlv          h1,  v1.16b
        add             v0.4h, v0.4h, v1.4h
        rshrn           v0.8b, v0.8h, #5
        dup             v0.16b, v0.b[0]
        b               .L_fill_32x32_8
endfunc

function ff_vp9_ipred_dc_top_32x32_neon, export=1
        ldp             q0,  q1,  [x3]
        uaddlv          h0,  v0.16b
        uaddlv          h1,  v1.16b
        add             v0.4h, v0.4h, v1.4h
        rshrn           v0.8b, v0.8h, #5
        dup             v0.16b, v0.b[0]
        b               .L_fill_32x32_8
endfunc

function ff_vp9_ipred_dc_32x32_neon, export=1
        ldp             q0,  q1,  [x2]
        ldp             q2,  q3,  [x3]
        uaddlv          h0,  v0.16b
        uaddlv          h1,  v1.16b
        uaddlv          h2,  v2.16b
        uaddlv          h3,  v3.16b
        add             v0.4h, v0.4h, v1.4h
        add             v2.4h, v2.4h, v3.4h
        add             v0.4h, v0.4h, v2.4h
        rshrn           v0.8b, v0.8h, #6
        dup             v0.16b, v0.b[0]
.L_fill_32x32_8:
        fill32_32rows_q q0, q0
        ret
endfunc

// ============================================================================
// Horizontal prediction (HOR_PRED)
// ============================================================================

function ff_vp9_ipred_hor_4x4_neon, export=1
        ldr             s0,  [x2]
        add             x5,  x0,  x1, lsl #1
        dup             v1.8b, v0.b[3]
        dup             v2.8b, v0.b[2]
        dup             v3.8b, v0.b[1]
        dup             v4.8b, v0.b[0]
        str             s1,  [x0]
        str             s2,  [x0, x1]
        str             s3,  [x5]
        str             s4,  [x5, x1]
        ret
endfunc

function ff_vp9_ipred_hor_8x8_neon, export=1
        ldr             d0,  [x2]
        add             x5,  x0,  x1, lsl #1
        add             x6,  x5,  x1, lsl #1
        add             x7,  x6,  x1, lsl #1
        dup             v1.8b, v0.b[7]
        dup             v2.8b, v0.b[6]
        dup             v3.8b, v0.b[5]
        dup             v4.8b, v0.b[4]
        dup             v5.8b, v0.b[3]
        dup             v6.8b, v0.b[2]
        dup             v7.8b, v0.b[1]
        dup             v0.8b, v0.b[0]
        str             d1,  [x0]
        str             d2,  [x0, x1]
        str             d3,  [x5]
        str             d4,  [x5, x1]
        str             d5,  [x6]
        str             d6,  [x6, x1]
        str             d7,  [x7]
        str             d0,  [x7, x1]
        ret
endfunc

.macro hor16_4rows_8 src, i0, i1, i2, i3
        dup             v1.16b, \src\().b[\i0]
        dup             v2.16b, \src\().b[\i1]
        dup             v3.16b, \src\().b[\i2]
        dup             v4.16b, \src\().b[\i3]
        str             q1,  [x0]
        str             q2,  [x0, x1]
        add             x0,  x0,  x4
        str             q3,  [x5]
        str             q4,  [x5, x1]
        add             x5,  x5,  x4
.endm

function ff_vp9_ipred_hor_16x16_neon, export=1
        ldr             q0,  [x2]
        add             x5,  x0,  x1, lsl #1
        lsl             x4,  x1,  #2
        hor16_4rows_8   v0, 15, 14, 13, 12
        hor16_4rows_8   v0, 11, 10,  9,  8
        hor16_4rows_8   v0,  7,  6,  5,  4
        hor16_4rows_8   v0,  3,  2,  1,  0
        ret
endfunc

.macro hor32_4rows_8 src, i0, i1, i2, i3
        dup             v2.16b, \src\().b[\i0]
        dup             v3.16b, \src\().b[\i1]
        dup             v4.16b, \src\().b[\i2]
        dup             v5.16b, \src\().b[\i3]
        stp             q2,  q2,  [x0]
        add             x0,  x0,  x4
        stp             q3,  q3,  [x5]
        add             x5,  x5,  x4
        stp             q4,  q4,  [x0]
        add             x0,  x0,  x4
        stp             q5,  q5,  [x5]
        add             x5,  x5,  x4
.endm

function ff_vp9_ipred_hor_32x32_neon, export=1
        ldp             q0,  q1,  [x2]
        add             x5,  x0,  x1
        lsl             x4,  x1,  #1
        hor32_4rows_8   v1, 15, 14, 13, 12
        hor32_4rows_8   v1, 11, 10,  9,  8
        hor32_4rows_8   v1,  7,  6,  5,  4
        hor32_4rows_8   v1,  3,  2,  1,  0
        hor32_4rows_8   v0, 15, 14, 13, 12
        hor32_4rows_8   v0, 11, 10,  9,  8
        hor32_4rows_8   v0,  7,  6,  5,  4
        hor32_4rows_8   v0,  3,  2,  1,  0
        ret
endfunc

// ============================================================================
// TrueMotion prediction (TM_VP8_PRED) — Zero-widening pure 8-bit uqsub/uqadd
// Proof: let p = uqsub(left, tl) = max(left-tl, 0), n = uqsub(tl, left) = max(tl-left, 0).
// Exactly one of (p, n) is zero, so uqsub(uqadd(top, p), n) == av_clip_uint8(top + left - tl).
// ============================================================================

function ff_vp9_ipred_tm_4x4_neon, export=1
        ldr             s0,  [x3]
        ldurb           w4,  [x3, #-1]
        ldr             s3,  [x2]
        dup             v0.4s, v0.s[0]
        dup             v2.8b, w4
        uqsub           v4.8b, v3.8b, v2.8b
        uqsub           v5.8b, v2.8b, v3.8b
        rev32           v4.8b, v4.8b
        rev32           v5.8b, v5.8b
        zip1            v4.8b, v4.8b, v4.8b
        zip1            v5.8b, v5.8b, v5.8b
        zip1            v4.16b, v4.16b, v4.16b
        zip1            v5.16b, v5.16b, v5.16b
        uqadd           v0.16b, v0.16b, v4.16b
        uqsub           v0.16b, v0.16b, v5.16b
        st1             {v0.s}[0], [x0], x1
        st1             {v0.s}[1], [x0], x1
        st1             {v0.s}[2], [x0], x1
        st1             {v0.s}[3], [x0]
        ret
endfunc

.macro tm8_4rows_8 i0, i1, i2, i3, p0, p1
        dup             v6.8b,  v4.b[\i0]
        dup             v7.8b,  v4.b[\i1]
        dup             v16.8b, v4.b[\i2]
        dup             v17.8b, v4.b[\i3]
        dup             v18.8b, v5.b[\i0]
        dup             v19.8b, v5.b[\i1]
        dup             v20.8b, v5.b[\i2]
        dup             v21.8b, v5.b[\i3]
        uqadd           v6.8b,  v0.8b,  v6.8b
        uqadd           v7.8b,  v0.8b,  v7.8b
        uqadd           v16.8b, v0.8b,  v16.8b
        uqadd           v17.8b, v0.8b,  v17.8b
        uqsub           v6.8b,  v6.8b,  v18.8b
        uqsub           v7.8b,  v7.8b,  v19.8b
        uqsub           v16.8b, v16.8b, v20.8b
        uqsub           v17.8b, v17.8b, v21.8b
        str             d6,  [\p0]
        str             d7,  [\p0, x1]
        str             d16, [\p1]
        str             d17, [\p1, x1]
.endm

function ff_vp9_ipred_tm_8x8_neon, export=1
        ldr             d0,  [x3]
        ldurb           w4,  [x3, #-1]
        ldr             d3,  [x2]
        dup             v2.8b, w4
        add             x5,  x0,  x1, lsl #1
        add             x6,  x5,  x1, lsl #1
        add             x7,  x6,  x1, lsl #1
        uqsub           v4.8b, v3.8b, v2.8b
        uqsub           v5.8b, v2.8b, v3.8b
        tm8_4rows_8     7, 6, 5, 4, x0, x5
        tm8_4rows_8     3, 2, 1, 0, x6, x7
        ret
endfunc

.macro tm16_4rows_8 i0, i1, i2, i3
        dup             v6.16b,  v4.b[\i0]
        dup             v7.16b,  v4.b[\i1]
        dup             v16.16b, v4.b[\i2]
        dup             v17.16b, v4.b[\i3]
        dup             v18.16b, v5.b[\i0]
        dup             v19.16b, v5.b[\i1]
        dup             v20.16b, v5.b[\i2]
        dup             v21.16b, v5.b[\i3]
        uqadd           v6.16b,  v0.16b, v6.16b
        uqadd           v7.16b,  v0.16b, v7.16b
        uqadd           v16.16b, v0.16b, v16.16b
        uqadd           v17.16b, v0.16b, v17.16b
        uqsub           v6.16b,  v6.16b,  v18.16b
        uqsub           v7.16b,  v7.16b,  v19.16b
        uqsub           v16.16b, v16.16b, v20.16b
        uqsub           v17.16b, v17.16b, v21.16b
        str             q6,  [x0]
        str             q7,  [x0, x1]
        add             x0,  x0,  x4
        str             q16, [x5]
        str             q17, [x5, x1]
        add             x5,  x5,  x4
.endm

function ff_vp9_ipred_tm_16x16_neon, export=1
        ldr             q0,  [x3]
        ldurb           w4,  [x3, #-1]
        ldr             q3,  [x2]
        dup             v2.16b, w4
        add             x5,  x0,  x1, lsl #1
        lsl             x4,  x1,  #2
        uqsub           v4.16b, v3.16b, v2.16b
        uqsub           v5.16b, v2.16b, v3.16b
        tm16_4rows_8    15, 14, 13, 12
        tm16_4rows_8    11, 10,  9,  8
        tm16_4rows_8     7,  6,  5,  4
        tm16_4rows_8     3,  2,  1,  0
        ret
endfunc

.macro tm32_2rows_8 psrc, nsrc, i0, i1
        dup             v18.16b, \psrc\().b[\i0]
        dup             v19.16b, \nsrc\().b[\i0]
        dup             v20.16b, \psrc\().b[\i1]
        dup             v21.16b, \nsrc\().b[\i1]
        uqadd           v22.16b, v0.16b, v18.16b
        uqadd           v23.16b, v1.16b, v18.16b
        uqadd           v24.16b, v0.16b, v20.16b
        uqadd           v25.16b, v1.16b, v20.16b
        uqsub           v22.16b, v22.16b, v19.16b
        uqsub           v23.16b, v23.16b, v19.16b
        uqsub           v24.16b, v24.16b, v21.16b
        uqsub           v25.16b, v25.16b, v21.16b
        stp             q22, q23, [x0]
        add             x0,  x0,  x4
        stp             q24, q25, [x5]
        add             x5,  x5,  x4
.endm

function ff_vp9_ipred_tm_32x32_neon, export=1
        ldp             q0,  q1,  [x3]
        ldurb           w4,  [x3, #-1]
        ldp             q3,  q4,  [x2]
        dup             v2.16b, w4
        add             x5,  x0,  x1
        lsl             x4,  x1,  #1
        uqsub           v5.16b,  v3.16b, v2.16b
        uqsub           v6.16b,  v4.16b, v2.16b
        uqsub           v7.16b,  v2.16b, v3.16b
        uqsub           v16.16b, v2.16b, v4.16b
        tm32_2rows_8    v6, v16, 15, 14
        tm32_2rows_8    v6, v16, 13, 12
        tm32_2rows_8    v6, v16, 11, 10
        tm32_2rows_8    v6, v16,  9,  8
        tm32_2rows_8    v6, v16,  7,  6
        tm32_2rows_8    v6, v16,  5,  4
        tm32_2rows_8    v6, v16,  3,  2
        tm32_2rows_8    v6, v16,  1,  0
        tm32_2rows_8    v5, v7,  15, 14
        tm32_2rows_8    v5, v7,  13, 12
        tm32_2rows_8    v5, v7,  11, 10
        tm32_2rows_8    v5, v7,   9,  8
        tm32_2rows_8    v5, v7,   7,  6
        tm32_2rows_8    v5, v7,   5,  4
        tm32_2rows_8    v5, v7,   3,  2
        tm32_2rows_8    v5, v7,   1,  0
        ret
endfunc

// ============================================================================
// Diagonal Down-Left prediction (DIAG_DOWN_LEFT_PRED)
// Exact [1, 2, 1] filter: uhadd(a, c) + urhadd(res, b) == (a + 2*b + c + 2) >> 2
// ============================================================================

function ff_vp9_ipred_diag_downleft_4x4_neon, export=1
        ldr             d0,  [x3]
        add             x5,  x0,  x1, lsl #1
        ext             v1.8b, v0.8b, v0.8b, #1
        ext             v2.8b, v0.8b, v0.8b, #2
        uhadd           v3.8b, v0.8b, v2.8b
        urhadd          v3.8b, v3.8b, v1.8b
        ins             v3.b[6], v0.b[7]
        ext             v4.8b, v3.8b, v3.8b, #1
        ext             v5.8b, v3.8b, v3.8b, #2
        ext             v6.8b, v3.8b, v3.8b, #3
        str             s3,  [x0]
        str             s4,  [x0, x1]
        str             s5,  [x5]
        str             s6,  [x5, x1]
        ret
endfunc

function ff_vp9_ipred_diag_downleft_8x8_neon, export=1
        ldr             d0,  [x3]
        add             x5,  x0,  x1, lsl #1
        add             x6,  x5,  x1, lsl #1
        add             x7,  x6,  x1, lsl #1
        dup             v1.8b, v0.b[7]
        ext             v2.8b, v0.8b, v1.8b, #1
        ext             v3.8b, v0.8b, v1.8b, #2
        uhadd           v4.8b, v0.8b, v3.8b
        urhadd          v4.8b, v4.8b, v2.8b
        ext             v5.8b,  v4.8b, v1.8b, #1
        ext             v6.8b,  v4.8b, v1.8b, #2
        ext             v7.8b,  v4.8b, v1.8b, #3
        ext             v16.8b, v4.8b, v1.8b, #4
        ext             v17.8b, v4.8b, v1.8b, #5
        ext             v18.8b, v4.8b, v1.8b, #6
        str             d4,  [x0]
        str             d5,  [x0, x1]
        str             d6,  [x5]
        str             d7,  [x5, x1]
        str             d16, [x6]
        str             d17, [x6, x1]
        str             d18, [x7]
        str             d1,  [x7, x1]
        ret
endfunc

function ff_vp9_ipred_diag_downleft_16x16_neon, export=1
        ldr             q0,  [x3]
        add             x5,  x0,  x1, lsl #1
        lsl             x4,  x1,  #2
        dup             v1.16b, v0.b[15]
        ext             v2.16b, v0.16b, v1.16b, #1
        ext             v3.16b, v0.16b, v1.16b, #2
        uhadd           v4.16b, v0.16b, v3.16b
        urhadd          v4.16b, v4.16b, v2.16b
        ext             v5.16b,  v4.16b, v1.16b, #1
        ext             v6.16b,  v4.16b, v1.16b, #2
        ext             v7.16b,  v4.16b, v1.16b, #3
        str             q4,  [x0]
        str             q5,  [x0, x1]
        add             x0,  x0,  x4
        str             q6,  [x5]
        str             q7,  [x5, x1]
        add             x5,  x5,  x4
        ext             v16.16b, v4.16b, v1.16b, #4
        ext             v17.16b, v4.16b, v1.16b, #5
        ext             v18.16b, v4.16b, v1.16b, #6
        ext             v19.16b, v4.16b, v1.16b, #7
        str             q16, [x0]
        str             q17, [x0, x1]
        add             x0,  x0,  x4
        str             q18, [x5]
        str             q19, [x5, x1]
        add             x5,  x5,  x4
        ext             v20.16b, v4.16b, v1.16b, #8
        ext             v21.16b, v4.16b, v1.16b, #9
        ext             v22.16b, v4.16b, v1.16b, #10
        ext             v23.16b, v4.16b, v1.16b, #11
        str             q20, [x0]
        str             q21, [x0, x1]
        add             x0,  x0,  x4
        str             q22, [x5]
        str             q23, [x5, x1]
        add             x5,  x5,  x4
        ext             v24.16b, v4.16b, v1.16b, #12
        ext             v25.16b, v4.16b, v1.16b, #13
        ext             v26.16b, v4.16b, v1.16b, #14
        str             q24, [x0]
        str             q25, [x0, x1]
        str             q26, [x5]
        str             q1,  [x5, x1]
        ret
endfunc

// Shared ext(v5, v2, #k) serves BOTH row k (right half) AND row k+16 (left half)
.macro ddl32_pair_8 k
.if \k == 0
        stp             q4,  q5,  [x0]
        stp             q5,  q2,  [x5]
.else
        ext             v16.16b, v4.16b, v5.16b, #\k
        ext             v17.16b, v5.16b, v2.16b, #\k
        stp             q16, q17, [x0]
        stp             q17, q2,  [x5]
.endif
        add             x0,  x0,  x1
        add             x5,  x5,  x1
.endm

function ff_vp9_ipred_diag_downleft_32x32_neon, export=1
        ldp             q0,  q1,  [x3]
        add             x5,  x0,  x1, lsl #4
        dup             v2.16b, v1.b[15]
        ext             v16.16b, v0.16b, v1.16b, #1
        ext             v17.16b, v0.16b, v1.16b, #2
        ext             v18.16b, v1.16b, v2.16b, #1
        ext             v19.16b, v1.16b, v2.16b, #2
        uhadd           v4.16b,  v0.16b, v17.16b
        uhadd           v5.16b,  v1.16b, v19.16b
        urhadd          v4.16b,  v4.16b, v16.16b
        urhadd          v5.16b,  v5.16b, v18.16b
        ddl32_pair_8    0
        ddl32_pair_8    1
        ddl32_pair_8    2
        ddl32_pair_8    3
        ddl32_pair_8    4
        ddl32_pair_8    5
        ddl32_pair_8    6
        ddl32_pair_8    7
        ddl32_pair_8    8
        ddl32_pair_8    9
        ddl32_pair_8    10
        ddl32_pair_8    11
        ddl32_pair_8    12
        ddl32_pair_8    13
        ddl32_pair_8    14
        ext             v16.16b, v4.16b, v5.16b, #15
        stp             q16, q2,  [x0]
        stp             q2,  q2,  [x5]
        ret
endfunc

// ============================================================================
// Diagonal Down-Right prediction (DIAG_DOWN_RIGHT_PRED)
// ============================================================================

function ff_vp9_ipred_diag_downright_4x4_neon, export=1
        sub             x4,  x3,  #1
        ldr             s0,  [x2]
        ld1             {v0.s}[1], [x4]
        ldrb            w6,  [x3, #3]
        add             x5,  x0,  x1, lsl #1
        ins             v0.b[8], w6
        ext             v1.16b, v0.16b, v0.16b, #1
        ext             v2.16b, v0.16b, v0.16b, #2
        uhadd           v3.8b,  v0.8b,  v2.8b
        urhadd          v3.8b,  v3.8b,  v1.8b
        ext             v4.8b,  v3.8b,  v3.8b,  #3
        ext             v5.8b,  v3.8b,  v3.8b,  #2
        ext             v6.8b,  v3.8b,  v3.8b,  #1
        str             s4,  [x0]
        str             s5,  [x0, x1]
        str             s6,  [x5]
        str             s3,  [x5, x1]
        ret
endfunc

function ff_vp9_ipred_diag_downright_8x8_neon, export=1
        sub             x4,  x3,  #1
        ldr             d0,  [x2]
        ld1             {v0.d}[1], [x4]
        ldrb            w8,  [x3, #7]
        fmov            s1,  w8
        add             x5,  x0,  x1, lsl #1
        add             x6,  x5,  x1, lsl #1
        add             x7,  x6,  x1, lsl #1
        ext             v2.16b, v0.16b, v1.16b, #1
        ext             v3.16b, v0.16b, v1.16b, #2
        uhadd           v4.16b, v0.16b, v3.16b
        urhadd          v4.16b, v4.16b, v2.16b
        ext             v5.16b,  v4.16b, v4.16b, #7
        ext             v6.16b,  v4.16b, v4.16b, #6
        ext             v7.16b,  v4.16b, v4.16b, #5
        ext             v16.16b, v4.16b, v4.16b, #4
        ext             v17.16b, v4.16b, v4.16b, #3
        ext             v18.16b, v4.16b, v4.16b, #2
        ext             v19.16b, v4.16b, v4.16b, #1
        str             d5,  [x0]
        str             d6,  [x0, x1]
        str             d7,  [x5]
        str             d16, [x5, x1]
        str             d17, [x6]
        str             d18, [x6, x1]
        str             d19, [x7]
        str             d4,  [x7, x1]
        ret
endfunc

function ff_vp9_ipred_diag_downright_16x16_neon, export=1
        sub             x4,  x3,  #1
        ldr             q0,  [x2]
        ldr             q1,  [x4]
        ldrb            w6,  [x3, #15]
        fmov            s2,  w6
        add             x5,  x0,  x1, lsl #1
        lsl             x4,  x1,  #2
        ext             v16.16b, v0.16b, v1.16b, #1
        ext             v17.16b, v0.16b, v1.16b, #2
        ext             v18.16b, v1.16b, v2.16b, #1
        ext             v19.16b, v1.16b, v2.16b, #2
        uhadd           v4.16b,  v0.16b, v17.16b
        uhadd           v5.16b,  v1.16b, v19.16b
        urhadd          v4.16b,  v4.16b, v16.16b
        urhadd          v5.16b,  v5.16b, v18.16b
        ext             v20.16b, v4.16b, v5.16b, #15
        ext             v21.16b, v4.16b, v5.16b, #14
        ext             v22.16b, v4.16b, v5.16b, #13
        ext             v23.16b, v4.16b, v5.16b, #12
        str             q20, [x0]
        str             q21, [x0, x1]
        add             x0,  x0,  x4
        str             q22, [x5]
        str             q23, [x5, x1]
        add             x5,  x5,  x4
        ext             v24.16b, v4.16b, v5.16b, #11
        ext             v25.16b, v4.16b, v5.16b, #10
        ext             v26.16b, v4.16b, v5.16b, #9
        ext             v27.16b, v4.16b, v5.16b, #8
        str             q24, [x0]
        str             q25, [x0, x1]
        add             x0,  x0,  x4
        str             q26, [x5]
        str             q27, [x5, x1]
        add             x5,  x5,  x4
        ext             v28.16b, v4.16b, v5.16b, #7
        ext             v29.16b, v4.16b, v5.16b, #6
        ext             v30.16b, v4.16b, v5.16b, #5
        ext             v31.16b, v4.16b, v5.16b, #4
        str             q28, [x0]
        str             q29, [x0, x1]
        add             x0,  x0,  x4
        str             q30, [x5]
        str             q31, [x5, x1]
        add             x5,  x5,  x4
        ext             v20.16b, v4.16b, v5.16b, #3
        ext             v21.16b, v4.16b, v5.16b, #2
        ext             v22.16b, v4.16b, v5.16b, #1
        str             q20, [x0]
        str             q21, [x0, x1]
        str             q22, [x5]
        str             q4,  [x5, x1]
        ret
endfunc

// Shared ext(v6, v7, #k) serves BOTH row (15-k) left half AND row (31-k) right half
.macro ddr32_pair_8 k
.if \k == 0
        stp             q6,  q7,  [x0]
        stp             q5,  q6,  [x5]
.else
        ext             v17.16b, v6.16b, v7.16b,  #\k
        ext             v18.16b, v7.16b, v16.16b, #\k
        ext             v19.16b, v5.16b, v6.16b,  #\k
        stp             q17, q18, [x0]
        stp             q19, q17, [x5]
.endif
        add             x0,  x0,  x1
        add             x5,  x5,  x1
.endm

function ff_vp9_ipred_diag_downright_32x32_neon, export=1
        sub             x4,  x3,  #1
        ldp             q0,  q1,  [x2]
        ldp             q2,  q3,  [x4]
        ldrb            w6,  [x3, #31]
        fmov            s4,  w6
        add             x5,  x0,  x1, lsl #4
        ext             v17.16b, v0.16b, v1.16b, #1
        ext             v18.16b, v0.16b, v1.16b, #2
        ext             v19.16b, v1.16b, v2.16b, #1
        ext             v20.16b, v1.16b, v2.16b, #2
        uhadd           v5.16b,  v0.16b, v18.16b
        uhadd           v6.16b,  v1.16b, v20.16b
        urhadd          v5.16b,  v5.16b, v17.16b
        urhadd          v6.16b,  v6.16b, v19.16b
        ext             v21.16b, v2.16b, v3.16b, #1
        ext             v22.16b, v2.16b, v3.16b, #2
        ext             v23.16b, v3.16b, v4.16b, #1
        ext             v24.16b, v3.16b, v4.16b, #2
        uhadd           v7.16b,  v2.16b, v22.16b
        uhadd           v16.16b, v3.16b, v24.16b
        urhadd          v7.16b,  v7.16b,  v21.16b
        urhadd          v16.16b, v16.16b, v23.16b
        ddr32_pair_8    15
        ddr32_pair_8    14
        ddr32_pair_8    13
        ddr32_pair_8    12
        ddr32_pair_8    11
        ddr32_pair_8    10
        ddr32_pair_8    9
        ddr32_pair_8    8
        ddr32_pair_8    7
        ddr32_pair_8    6
        ddr32_pair_8    5
        ddr32_pair_8    4
        ddr32_pair_8    3
        ddr32_pair_8    2
        ddr32_pair_8    1
        ddr32_pair_8    0
        ret
endfunc

// ============================================================================
// Vertical-Left prediction (VERT_LEFT_PRED)
// ============================================================================

function ff_vp9_ipred_vert_left_4x4_neon, export=1
        ldr             d0,  [x3]
        add             x5,  x0,  x1, lsl #1
        ext             v1.8b, v0.8b, v0.8b, #1
        ext             v2.8b, v0.8b, v0.8b, #2
        urhadd          v3.8b, v0.8b, v1.8b
        uhadd           v4.8b, v0.8b, v2.8b
        urhadd          v4.8b, v4.8b, v1.8b
        ext             v5.8b, v3.8b, v3.8b, #1
        ext             v6.8b, v4.8b, v4.8b, #1
        str             s3,  [x0]
        str             s4,  [x0, x1]
        str             s5,  [x5]
        str             s6,  [x5, x1]
        ret
endfunc

function ff_vp9_ipred_vert_left_8x8_neon, export=1
        ldr             d0,  [x3]
        add             x5,  x0,  x1, lsl #1
        add             x6,  x5,  x1, lsl #1
        add             x7,  x6,  x1, lsl #1
        dup             v1.8b, v0.b[7]
        ext             v2.8b, v0.8b, v1.8b, #1
        ext             v3.8b, v0.8b, v1.8b, #2
        urhadd          v4.8b, v0.8b, v2.8b
        uhadd           v5.8b, v0.8b, v3.8b
        urhadd          v5.8b, v5.8b, v2.8b
        ext             v6.8b,  v4.8b, v1.8b, #1
        ext             v7.8b,  v5.8b, v1.8b, #1
        ext             v16.8b, v4.8b, v1.8b, #2
        ext             v17.8b, v5.8b, v1.8b, #2
        ext             v18.8b, v4.8b, v1.8b, #3
        ext             v19.8b, v5.8b, v1.8b, #3
        str             d4,  [x0]
        str             d5,  [x0, x1]
        str             d6,  [x5]
        str             d7,  [x5, x1]
        str             d16, [x6]
        str             d17, [x6, x1]
        str             d18, [x7]
        str             d19, [x7, x1]
        ret
endfunc

function ff_vp9_ipred_vert_left_16x16_neon, export=1
        ldr             q0,  [x3]
        add             x5,  x0,  x1, lsl #1
        lsl             x4,  x1,  #2
        dup             v1.16b, v0.b[15]
        ext             v2.16b, v0.16b, v1.16b, #1
        ext             v3.16b, v0.16b, v1.16b, #2
        urhadd          v4.16b, v0.16b, v2.16b
        uhadd           v5.16b, v0.16b, v3.16b
        urhadd          v5.16b, v5.16b, v2.16b
        ext             v6.16b,  v4.16b, v1.16b, #1
        ext             v7.16b,  v5.16b, v1.16b, #1
        str             q4,  [x0]
        str             q5,  [x0, x1]
        add             x0,  x0,  x4
        str             q6,  [x5]
        str             q7,  [x5, x1]
        add             x5,  x5,  x4
        ext             v16.16b, v4.16b, v1.16b, #2
        ext             v17.16b, v5.16b, v1.16b, #2
        ext             v18.16b, v4.16b, v1.16b, #3
        ext             v19.16b, v5.16b, v1.16b, #3
        str             q16, [x0]
        str             q17, [x0, x1]
        add             x0,  x0,  x4
        str             q18, [x5]
        str             q19, [x5, x1]
        add             x5,  x5,  x4
        ext             v20.16b, v4.16b, v1.16b, #4
        ext             v21.16b, v5.16b, v1.16b, #4
        ext             v22.16b, v4.16b, v1.16b, #5
        ext             v23.16b, v5.16b, v1.16b, #5
        str             q20, [x0]
        str             q21, [x0, x1]
        add             x0,  x0,  x4
        str             q22, [x5]
        str             q23, [x5, x1]
        add             x5,  x5,  x4
        ext             v24.16b, v4.16b, v1.16b, #6
        ext             v25.16b, v5.16b, v1.16b, #6
        ext             v26.16b, v4.16b, v1.16b, #7
        ext             v27.16b, v5.16b, v1.16b, #7
        str             q24, [x0]
        str             q25, [x0, x1]
        str             q26, [x5]
        str             q27, [x5, x1]
        ret
endfunc

.macro vl32_2rows_8 j
.if \j == 0
        stp             q4,  q5,  [x0]
        stp             q6,  q7,  [x5]
.else
        ext             v16.16b, v4.16b, v5.16b, #\j
        ext             v17.16b, v5.16b, v2.16b, #\j
        ext             v18.16b, v6.16b, v7.16b, #\j
        ext             v19.16b, v7.16b, v2.16b, #\j
        stp             q16, q17, [x0]
        stp             q18, q19, [x5]
.endif
        add             x0,  x0,  x4
        add             x5,  x5,  x4
.endm

function ff_vp9_ipred_vert_left_32x32_neon, export=1
        ldp             q0,  q1,  [x3]
        add             x5,  x0,  x1
        lsl             x4,  x1,  #1
        dup             v2.16b, v1.b[15]
        ext             v16.16b, v0.16b, v1.16b, #1
        ext             v17.16b, v0.16b, v1.16b, #2
        ext             v18.16b, v1.16b, v2.16b, #1
        ext             v19.16b, v1.16b, v2.16b, #2
        urhadd          v4.16b,  v0.16b, v16.16b
        urhadd          v5.16b,  v1.16b, v18.16b
        uhadd           v6.16b,  v0.16b, v17.16b
        uhadd           v7.16b,  v1.16b, v19.16b
        urhadd          v6.16b,  v6.16b, v16.16b
        urhadd          v7.16b,  v7.16b, v18.16b
        vl32_2rows_8    0
        vl32_2rows_8    1
        vl32_2rows_8    2
        vl32_2rows_8    3
        vl32_2rows_8    4
        vl32_2rows_8    5
        vl32_2rows_8    6
        vl32_2rows_8    7
        vl32_2rows_8    8
        vl32_2rows_8    9
        vl32_2rows_8    10
        vl32_2rows_8    11
        vl32_2rows_8    12
        vl32_2rows_8    13
        vl32_2rows_8    14
        vl32_2rows_8    15
        ret
endfunc

// ============================================================================
// Vertical-Right prediction (VERT_RIGHT_PRED)
// ============================================================================

function ff_vp9_ipred_vert_right_4x4_neon, export=1
        sub             x4,  x3,  #1
        ldr             s0,  [x2]
        ld1             {v0.s}[1], [x4]
        ldrb            w6,  [x3, #3]
        add             x5,  x0,  x1, lsl #1
        ins             v0.b[8], w6
        ext             v1.16b, v0.16b, v0.16b, #1
        ext             v2.16b, v0.16b, v0.16b, #2
        uhadd           v3.8b,  v0.8b,  v2.8b
        urhadd          v4.8b,  v0.8b,  v1.8b
        urhadd          v3.8b,  v3.8b,  v1.8b
        // v4[4..7] = ve[1..4], v3[2] = ve[0] -> pack ve[0..4] in v4[3..7]
        // v3[3..6] = vo[1..4], v3[1] = vo[0] -> pack vo[0..4] in v3[2..6]
        ins             v4.b[3], v3.b[2]
        ins             v3.b[2], v3.b[1]
        ext             v5.8b,  v3.8b,  v3.8b,  #3
        ext             v6.8b,  v4.8b,  v4.8b,  #3
        ext             v7.8b,  v3.8b,  v3.8b,  #2
        st1             {v4.s}[1], [x0]
        str             s5,  [x0, x1]
        str             s6,  [x5]
        str             s7,  [x5, x1]
        ret
endfunc

function ff_vp9_ipred_vert_right_8x8_neon, export=1
        sub             x4,  x3,  #1
        ldr             d0,  [x2]
        ld1             {v0.d}[1], [x4]
        ldrb            w8,  [x3, #7]
        fmov            s1,  w8
        add             x5,  x0,  x1, lsl #1
        add             x6,  x5,  x1, lsl #1
        add             x7,  x6,  x1, lsl #1
        ext             v2.16b, v0.16b, v1.16b, #1
        ext             v3.16b, v0.16b, v1.16b, #2
        uhadd           v4.16b, v0.16b, v3.16b
        urhadd          v5.16b, v0.16b, v2.16b
        urhadd          v4.16b, v4.16b, v2.16b
        // v4[1..6] = vo0,ve0,vo1,ve1,vo2,ve2; v4[7..14] = vo[3..10]; v5[8..15] = ve[3..10]
        ext             v6.16b, v4.16b, v4.16b, #1
        uzp1            v7.8b,  v6.8b,  v6.8b
        uzp2            v16.8b, v6.8b,  v6.8b
        ext             v4.16b, v4.16b, v4.16b, #15
        ext             v7.8b,  v7.8b,  v7.8b,  #3
        ext             v16.8b, v16.8b, v16.8b, #3
        ins             v5.d[0], v16.d[0]
        ins             v4.d[0], v7.d[0]
        ext             v17.16b, v5.16b, v5.16b, #7
        ext             v18.16b, v4.16b, v4.16b, #7
        ext             v19.16b, v5.16b, v5.16b, #6
        ext             v20.16b, v4.16b, v4.16b, #6
        ext             v21.16b, v5.16b, v5.16b, #5
        ext             v22.16b, v4.16b, v4.16b, #5
        ext             v23.16b, v5.16b, v5.16b, #8
        ext             v24.16b, v4.16b, v4.16b, #8
        str             d23, [x0]
        str             d24, [x0, x1]
        str             d17, [x5]
        str             d18, [x5, x1]
        str             d19, [x6]
        str             d20, [x6, x1]
        str             d21, [x7]
        str             d22, [x7, x1]
        ret
endfunc

function ff_vp9_ipred_vert_right_16x16_neon, export=1
        sub             x4,  x3,  #1
        ldr             q0,  [x2]
        ldr             q1,  [x4]
        ldrb            w6,  [x3, #15]
        fmov            s2,  w6
        add             x5,  x0,  x1, lsl #1
        lsl             x4,  x1,  #2
        ext             v16.16b, v0.16b, v1.16b, #1
        ext             v17.16b, v0.16b, v1.16b, #2
        ext             v18.16b, v1.16b, v2.16b, #1
        ext             v19.16b, v1.16b, v2.16b, #2
        uhadd           v4.16b,  v0.16b, v17.16b
        uhadd           v5.16b,  v1.16b, v19.16b
        urhadd          v4.16b,  v4.16b, v16.16b
        urhadd          v5.16b,  v5.16b, v18.16b
        // ve[7..22] = urhadd(v1, v18)
        urhadd          v20.16b, v1.16b, v18.16b
        // vo[7..22] = ext(v4, v5, #15)
        ext             v21.16b, v4.16b, v5.16b, #15
        // Left part: v4[1..14] = vo0,ve0..vo6,ve6
        ext             v6.16b,  v4.16b, v5.16b, #1
        uzp1            v7.16b,  v6.16b, v6.16b
        uzp2            v22.16b, v6.16b, v6.16b
        ext             v7.16b,  v7.16b,  v7.16b,  #7
        ext             v22.16b, v22.16b, v22.16b, #7
        // (v22, v20) has ve[0..22] at bytes 9..31; (v7, v21) has vo[0..22] at bytes 9..31
        ext             v23.16b, v22.16b, v20.16b, #15
        ext             v24.16b, v7.16b,  v21.16b, #15
        str             q20, [x0]
        str             q21, [x0, x1]
        add             x0,  x0,  x4
        str             q23, [x5]
        str             q24, [x5, x1]
        add             x5,  x5,  x4
        ext             v25.16b, v22.16b, v20.16b, #14
        ext             v26.16b, v7.16b,  v21.16b, #14
        ext             v27.16b, v22.16b, v20.16b, #13
        ext             v28.16b, v7.16b,  v21.16b, #13
        str             q25, [x0]
        str             q26, [x0, x1]
        add             x0,  x0,  x4
        str             q27, [x5]
        str             q28, [x5, x1]
        add             x5,  x5,  x4
        ext             v29.16b, v22.16b, v20.16b, #12
        ext             v30.16b, v7.16b,  v21.16b, #12
        ext             v31.16b, v22.16b, v20.16b, #11
        ext             v16.16b, v7.16b,  v21.16b, #11
        str             q29, [x0]
        str             q30, [x0, x1]
        add             x0,  x0,  x4
        str             q31, [x5]
        str             q16, [x5, x1]
        add             x5,  x5,  x4
        ext             v17.16b, v22.16b, v20.16b, #10
        ext             v18.16b, v7.16b,  v21.16b, #10
        ext             v19.16b, v22.16b, v20.16b, #9
        ext             v23.16b, v7.16b,  v21.16b, #9
        str             q17, [x0]
        str             q18, [x0, x1]
        str             q19, [x5]
        str             q23, [x5, x1]
        ret
endfunc

.macro vr32_2rows_8 k
        ext             v25.16b, v20.16b, v23.16b, #\k
        ext             v26.16b, v23.16b, v24.16b, #\k
        ext             v27.16b, v19.16b, v21.16b, #\k
        ext             v28.16b, v21.16b, v22.16b, #\k
        stp             q25, q26, [x0]
        stp             q27, q28, [x5]
        add             x0,  x0,  x4
        add             x5,  x5,  x4
.endm

function ff_vp9_ipred_vert_right_32x32_neon, export=1
        sub             x4,  x3,  #1
        ldp             q0,  q1,  [x2]
        ldp             q2,  q3,  [x4]
        ldrb            w6,  [x3, #31]
        fmov            s4,  w6
        add             x5,  x0,  x1
        lsl             x4,  x1,  #1
        ext             v17.16b, v0.16b, v1.16b, #1
        ext             v18.16b, v0.16b, v1.16b, #2
        ext             v19.16b, v1.16b, v2.16b, #1
        ext             v20.16b, v1.16b, v2.16b, #2
        uhadd           v5.16b,  v0.16b, v18.16b
        uhadd           v6.16b,  v1.16b, v20.16b
        urhadd          v5.16b,  v5.16b, v17.16b
        urhadd          v6.16b,  v6.16b, v19.16b
        ext             v21.16b, v2.16b, v3.16b, #1
        ext             v22.16b, v2.16b, v3.16b, #2
        ext             v23.16b, v3.16b, v4.16b, #1
        ext             v24.16b, v3.16b, v4.16b, #2
        uhadd           v7.16b,  v2.16b, v22.16b
        uhadd           v16.16b, v3.16b, v24.16b
        urhadd          v7.16b,  v7.16b,  v21.16b
        urhadd          v16.16b, v16.16b, v23.16b
        // ve[15..46] in (v23, v24)
        urhadd          v24.16b, v3.16b, v23.16b
        urhadd          v23.16b, v2.16b, v21.16b
        // vo[15..46] in (v21, v22)
        ext             v21.16b, v6.16b, v7.16b,  #15
        ext             v22.16b, v7.16b, v16.16b, #15
        // Left 30 bytes: v5[1..15] + v6[0..14]
        ext             v17.16b, v5.16b, v6.16b, #1
        ext             v18.16b, v6.16b, v7.16b, #1
        uzp1            v19.16b, v17.16b, v18.16b
        uzp2            v20.16b, v17.16b, v18.16b
        ext             v19.16b, v19.16b, v19.16b, #15
        ext             v20.16b, v20.16b, v20.16b, #15
        // j=0:
        stp             q23, q24, [x0]
        stp             q21, q22, [x5]
        add             x0,  x0,  x4
        add             x5,  x5,  x4
        vr32_2rows_8    15
        vr32_2rows_8    14
        vr32_2rows_8    13
        vr32_2rows_8    12
        vr32_2rows_8    11
        vr32_2rows_8    10
        vr32_2rows_8    9
        vr32_2rows_8    8
        vr32_2rows_8    7
        vr32_2rows_8    6
        vr32_2rows_8    5
        vr32_2rows_8    4
        vr32_2rows_8    3
        vr32_2rows_8    2
        vr32_2rows_8    1
        ret
endfunc

// ============================================================================
// Horizontal-Down prediction (HOR_DOWN_PRED)
// ============================================================================

function ff_vp9_ipred_hor_down_4x4_neon, export=1
        sub             x4,  x3,  #1
        ldr             s0,  [x2]
        ld1             {v0.s}[1], [x4]
        add             x5,  x0,  x1, lsl #1
        ext             v1.8b, v0.8b, v0.8b, #1
        ext             v2.8b, v0.8b, v0.8b, #2
        urhadd          v3.8b, v0.8b, v1.8b
        uhadd           v4.8b, v0.8b, v2.8b
        urhadd          v4.8b, v4.8b, v1.8b
        zip1            v5.8b, v3.8b, v4.8b
        ext             v4.8b, v4.8b, v4.8b, #4
        ins             v5.h[4], v4.h[0]
        ext             v6.16b, v5.16b, v5.16b, #6
        ext             v16.16b, v5.16b, v5.16b, #4
        ext             v7.16b, v5.16b, v5.16b, #2
        str             s6,  [x0]
        str             s16, [x0, x1]
        str             s7,  [x5]
        str             s5,  [x5, x1]
        ret
endfunc

function ff_vp9_ipred_hor_down_8x8_neon, export=1
        sub             x4,  x3,  #1
        ldr             d0,  [x2]
        ld1             {v0.d}[1], [x4]
        add             x5,  x0,  x1, lsl #1
        add             x6,  x5,  x1, lsl #1
        add             x7,  x6,  x1, lsl #1
        ext             v1.16b, v0.16b, v0.16b, #1
        ext             v2.16b, v0.16b, v0.16b, #2
        urhadd          v3.8b,  v0.8b,  v1.8b
        uhadd           v4.16b, v0.16b, v2.16b
        urhadd          v4.16b, v4.16b, v1.16b
        zip1            v5.16b, v3.16b, v4.16b
        ext             v6.16b, v4.16b, v4.16b, #8
        ext             v7.16b,  v5.16b, v6.16b, #14
        ext             v16.16b, v5.16b, v6.16b, #12
        ext             v17.16b, v5.16b, v6.16b, #10
        ext             v18.16b, v5.16b, v6.16b, #6
        ext             v19.16b, v5.16b, v6.16b, #4
        ext             v20.16b, v5.16b, v6.16b, #2
        ext             v21.16b, v5.16b, v6.16b, #8
        str             d7,  [x0]
        str             d16, [x0, x1]
        str             d17, [x5]
        str             d21, [x5, x1]
        str             d18, [x6]
        str             d19, [x6, x1]
        str             d20, [x7]
        str             d5,  [x7, x1]
        ret
endfunc

function ff_vp9_ipred_hor_down_16x16_neon, export=1
        sub             x4,  x3,  #1
        ldr             q0,  [x2]
        ldr             q1,  [x4]
        add             x5,  x0,  x1, lsl #1
        lsl             x4,  x1,  #2
        ext             v2.16b,  v0.16b, v1.16b, #1
        ext             v3.16b,  v0.16b, v1.16b, #2
        ext             v16.16b, v1.16b, v1.16b, #1
        ext             v17.16b, v1.16b, v1.16b, #2
        urhadd          v4.16b,  v0.16b, v2.16b
        uhadd           v5.16b,  v0.16b, v3.16b
        uhadd           v18.16b, v1.16b, v17.16b
        urhadd          v5.16b,  v5.16b, v2.16b
        urhadd          v18.16b, v18.16b, v16.16b
        zip1            v6.16b,  v4.16b, v5.16b
        zip2            v7.16b,  v4.16b, v5.16b
        ext             v19.16b, v7.16b, v18.16b, #14
        ext             v20.16b, v7.16b, v18.16b, #12
        ext             v21.16b, v7.16b, v18.16b, #10
        ext             v22.16b, v7.16b, v18.16b, #8
        str             q19, [x0]
        str             q20, [x0, x1]
        add             x0,  x0,  x4
        str             q21, [x5]
        str             q22, [x5, x1]
        add             x5,  x5,  x4
        ext             v23.16b, v7.16b, v18.16b, #6
        ext             v24.16b, v7.16b, v18.16b, #4
        ext             v25.16b, v7.16b, v18.16b, #2
        str             q23, [x0]
        str             q24, [x0, x1]
        add             x0,  x0,  x4
        str             q25, [x5]
        str             q7,  [x5, x1]
        add             x5,  x5,  x4
        ext             v26.16b, v6.16b, v7.16b, #14
        ext             v27.16b, v6.16b, v7.16b, #12
        ext             v28.16b, v6.16b, v7.16b, #10
        ext             v29.16b, v6.16b, v7.16b, #8
        str             q26, [x0]
        str             q27, [x0, x1]
        add             x0,  x0,  x4
        str             q28, [x5]
        str             q29, [x5, x1]
        add             x5,  x5,  x4
        ext             v30.16b, v6.16b, v7.16b, #6
        ext             v31.16b, v6.16b, v7.16b, #4
        ext             v19.16b, v6.16b, v7.16b, #2
        str             q30, [x0]
        str             q31, [x0, x1]
        str             q19, [x5]
        str             q6,  [x5, x1]
        ret
endfunc

// Emit 4 rows at a time (rows j, j+8, j+16, j+24) sharing ALL middle exts!
.macro hd32_quad_8 k
.if \k == 0
        stp             q7,  q16, [x0]
        stp             q6,  q7,  [x5]
        stp             q5,  q6,  [x6]
        stp             q4,  q5,  [x7]
.else
        ext             v26.16b, v16.16b, v17.16b, #\k
        ext             v27.16b, v7.16b,  v16.16b, #\k
        ext             v28.16b, v6.16b,  v7.16b,  #\k
        ext             v29.16b, v5.16b,  v6.16b,  #\k
        ext             v30.16b, v4.16b,  v5.16b,  #\k
        stp             q27, q26, [x0]
        stp             q28, q27, [x5]
        stp             q29, q28, [x6]
        stp             q30, q29, [x7]
.endif
        add             x0,  x0,  x1
        add             x5,  x5,  x1
        add             x6,  x6,  x1
        add             x7,  x7,  x1
.endm

function ff_vp9_ipred_hor_down_32x32_neon, export=1
        sub             x4,  x3,  #1
        ldp             q0,  q1,  [x2]
        ldp             q2,  q3,  [x4]
        add             x5,  x0,  x1, lsl #3
        add             x6,  x5,  x1, lsl #3
        add             x7,  x6,  x1, lsl #3
        ext             v18.16b, v0.16b, v1.16b, #1
        ext             v19.16b, v0.16b, v1.16b, #2
        ext             v20.16b, v1.16b, v2.16b, #1
        ext             v21.16b, v1.16b, v2.16b, #2
        urhadd          v22.16b, v0.16b, v18.16b
        uhadd           v23.16b, v0.16b, v19.16b
        urhadd          v24.16b, v1.16b, v20.16b
        uhadd           v25.16b, v1.16b, v21.16b
        urhadd          v23.16b, v23.16b, v18.16b
        urhadd          v25.16b, v25.16b, v20.16b
        zip1            v4.16b,  v22.16b, v23.16b
        zip2            v5.16b,  v22.16b, v23.16b
        zip1            v6.16b,  v24.16b, v25.16b
        zip2            v7.16b,  v24.16b, v25.16b
        ext             v18.16b, v2.16b, v3.16b, #1
        ext             v19.16b, v2.16b, v3.16b, #2
        ext             v20.16b, v3.16b, v3.16b, #1
        ext             v21.16b, v3.16b, v3.16b, #2
        uhadd           v16.16b, v2.16b, v19.16b
        uhadd           v17.16b, v3.16b, v21.16b
        urhadd          v16.16b, v16.16b, v18.16b
        urhadd          v17.16b, v17.16b, v20.16b
        hd32_quad_8     14
        hd32_quad_8     12
        hd32_quad_8     10
        hd32_quad_8     8
        hd32_quad_8     6
        hd32_quad_8     4
        hd32_quad_8     2
        hd32_quad_8     0
        ret
endfunc

// ============================================================================
// Horizontal-Up prediction (HOR_UP_PRED)
// Note: left[0] is top-most, left[size-1] is bottom-most.
// ============================================================================

function ff_vp9_ipred_hor_up_4x4_neon, export=1
        ldr             s0,  [x2]
        add             x5,  x0,  x1, lsl #1
        dup             v1.8b, v0.b[3]
        ins             v0.s[1], v1.s[0]
        ext             v2.8b, v0.8b, v1.8b, #1
        ext             v3.8b, v0.8b, v1.8b, #2
        urhadd          v4.8b, v0.8b, v2.8b
        uhadd           v5.8b, v0.8b, v3.8b
        urhadd          v5.8b, v5.8b, v2.8b
        zip1            v6.16b, v4.16b, v5.16b
        ext             v7.8b, v6.8b, v6.8b, #2
        str             s6,  [x0]
        str             s7,  [x0, x1]
        st1             {v6.s}[1], [x5]
        str             s1,  [x5, x1]
        ret
endfunc

function ff_vp9_ipred_hor_up_8x8_neon, export=1
        ldr             d0,  [x2]
        add             x5,  x0,  x1, lsl #1
        add             x6,  x5,  x1, lsl #1
        add             x7,  x6,  x1, lsl #1
        dup             v1.16b, v0.b[7]
        ext             v2.8b, v0.8b, v1.8b, #1
        ext             v3.8b, v0.8b, v1.8b, #2
        urhadd          v4.8b, v0.8b, v2.8b
        uhadd           v5.8b, v0.8b, v3.8b
        urhadd          v5.8b, v5.8b, v2.8b
        zip1            v6.16b, v4.16b, v5.16b
        ext             v7.16b,  v6.16b, v1.16b, #2
        ext             v16.16b, v6.16b, v1.16b, #4
        ext             v17.16b, v6.16b, v1.16b, #6
        ext             v18.16b, v6.16b, v1.16b, #10
        ext             v19.16b, v6.16b, v1.16b, #12
        str             d6,  [x0]
        str             d7,  [x0, x1]
        str             d16, [x5]
        str             d17, [x5, x1]
        st1             {v6.d}[1], [x6]
        str             d18, [x6, x1]
        str             d19, [x7]
        str             d1,  [x7, x1]
        ret
endfunc

function ff_vp9_ipred_hor_up_16x16_neon, export=1
        ldr             q0,  [x2]
        add             x5,  x0,  x1, lsl #1
        lsl             x4,  x1,  #2
        dup             v1.16b, v0.b[15]
        ext             v2.16b, v0.16b, v1.16b, #1
        ext             v3.16b, v0.16b, v1.16b, #2
        urhadd          v4.16b, v0.16b, v2.16b
        uhadd           v5.16b, v0.16b, v3.16b
        urhadd          v5.16b, v5.16b, v2.16b
        zip1            v6.16b, v4.16b, v5.16b
        zip2            v7.16b, v4.16b, v5.16b
        ext             v16.16b, v6.16b, v7.16b, #2
        ext             v17.16b, v6.16b, v7.16b, #4
        ext             v18.16b, v6.16b, v7.16b, #6
        str             q6,  [x0]
        str             q16, [x0, x1]
        add             x0,  x0,  x4
        str             q17, [x5]
        str             q18, [x5, x1]
        add             x5,  x5,  x4
        ext             v19.16b, v6.16b, v7.16b, #8
        ext             v20.16b, v6.16b, v7.16b, #10
        ext             v21.16b, v6.16b, v7.16b, #12
        ext             v22.16b, v6.16b, v7.16b, #14
        str             q19, [x0]
        str             q20, [x0, x1]
        add             x0,  x0,  x4
        str             q21, [x5]
        str             q22, [x5, x1]
        add             x5,  x5,  x4
        ext             v23.16b, v7.16b, v1.16b, #2
        ext             v24.16b, v7.16b, v1.16b, #4
        ext             v25.16b, v7.16b, v1.16b, #6
        str             q7,  [x0]
        str             q23, [x0, x1]
        add             x0,  x0,  x4
        str             q24, [x5]
        str             q25, [x5, x1]
        add             x5,  x5,  x4
        ext             v26.16b, v7.16b, v1.16b, #8
        ext             v27.16b, v7.16b, v1.16b, #10
        ext             v28.16b, v7.16b, v1.16b, #12
        str             q26, [x0]
        str             q27, [x0, x1]
        str             q28, [x5]
        str             q1,  [x5, x1]
        ret
endfunc

// Shared exts across 4 rows separated by 8 (rows k, k+8, k+16, k+24)
.macro hu32_quad_8 off
.if \off == 0
        stp             q4,  q5,  [x0]
        stp             q5,  q6,  [x5]
        stp             q6,  q7,  [x6]
        stp             q7,  q2,  [x7]
.elseif \off == 14
        ext             v26.16b, v4.16b, v5.16b, #14
        ext             v27.16b, v5.16b, v6.16b, #14
        ext             v28.16b, v6.16b, v7.16b, #14
        stp             q26, q27, [x0]
        stp             q27, q28, [x5]
        stp             q28, q2,  [x6]
        stp             q2,  q2,  [x7]
.else
        ext             v26.16b, v4.16b, v5.16b, #\off
        ext             v27.16b, v5.16b, v6.16b, #\off
        ext             v28.16b, v6.16b, v7.16b, #\off
        ext             v29.16b, v7.16b, v2.16b, #\off
        stp             q26, q27, [x0]
        stp             q27, q28, [x5]
        stp             q28, q29, [x6]
        stp             q29, q2,  [x7]
.endif
        add             x0,  x0,  x1
        add             x5,  x5,  x1
        add             x6,  x6,  x1
        add             x7,  x7,  x1
.endm

function ff_vp9_ipred_hor_up_32x32_neon, export=1
        ldp             q0,  q1,  [x2]
        add             x5,  x0,  x1, lsl #3
        add             x6,  x5,  x1, lsl #3
        add             x7,  x6,  x1, lsl #3
        dup             v2.16b, v1.b[15]
        ext             v18.16b, v0.16b, v1.16b, #1
        ext             v19.16b, v0.16b, v1.16b, #2
        ext             v20.16b, v1.16b, v2.16b, #1
        ext             v21.16b, v1.16b, v2.16b, #2
        urhadd          v22.16b, v0.16b, v18.16b
        uhadd           v23.16b, v0.16b, v19.16b
        urhadd          v24.16b, v1.16b, v20.16b
        uhadd           v25.16b, v1.16b, v21.16b
        urhadd          v23.16b, v23.16b, v18.16b
        urhadd          v25.16b, v25.16b, v20.16b
        zip1            v4.16b,  v22.16b, v23.16b
        zip2            v5.16b,  v22.16b, v23.16b
        zip1            v6.16b,  v24.16b, v25.16b
        zip2            v7.16b,  v24.16b, v25.16b
        hu32_quad_8     0
        hu32_quad_8     2
        hu32_quad_8     4
        hu32_quad_8     6
        hu32_quad_8     8
        hu32_quad_8     10
        hu32_quad_8     12
        hu32_quad_8     14
        ret
endfunc
