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
// x0 = dst (uint16_t *), x1 = stride (bytes), x2 = left, x3 = top

// Helper: [1, 2, 1] filter on 8x uint16_t lanes from (a, b) -> dst
.macro filter121_16 dst, a, b, t1, t2
        ext             \t1\().16b, \a\().16b, \b\().16b, #2
        ext             \t2\().16b, \a\().16b, \b\().16b, #4
        uhadd           \dst\().8h, \a\().8h,  \t2\().8h
        urhadd          \dst\().8h, \dst\().8h, \t1\().8h
.endm

// ============================================================================
// Vertical prediction (VERT_PRED) — shared by 10bpp & 12bpp
// ============================================================================

.macro fill4x4_16_gpr xreg
        add             x5,  x0,  x1, lsl #1
        str             \xreg, [x0]
        str             \xreg, [x0, x1]
        str             \xreg, [x5]
        str             \xreg, [x5, x1]
.endm

.macro fill8x8_16_q reg
        add             x5,  x0,  x1, lsl #1
        add             x6,  x5,  x1, lsl #1
        add             x7,  x6,  x1, lsl #1
        str             \reg, [x0]
        str             \reg, [x0, x1]
        str             \reg, [x5]
        str             \reg, [x5, x1]
        str             \reg, [x6]
        str             \reg, [x6, x1]
        str             \reg, [x7]
        str             \reg, [x7, x1]
.endm

.macro fill16x16_16_gpr r0, r1, r2, r3
        add             x5,  x0,  x1
        lsl             x4,  x1,  #1
.rept 7
        stp             \r0, \r1, [x0]
        stp             \r2, \r3, [x0, #16]
        add             x0,  x0,  x4
        stp             \r0, \r1, [x5]
        stp             \r2, \r3, [x5, #16]
        add             x5,  x5,  x4
.endr
        stp             \r0, \r1, [x0]
        stp             \r2, \r3, [x0, #16]
        stp             \r0, \r1, [x5]
        stp             \r2, \r3, [x5, #16]
.endm

.macro fill32x32_16_gpr r0, r1, r2, r3, r4, r5, r6, r7
        add             x5,  x0,  x1
        lsl             x4,  x1,  #1
.rept 15
        stp             \r0, \r1, [x0]
        stp             \r2, \r3, [x0, #16]
        stp             \r4, \r5, [x0, #32]
        stp             \r6, \r7, [x0, #48]
        add             x0,  x0,  x4
        stp             \r0, \r1, [x5]
        stp             \r2, \r3, [x5, #16]
        stp             \r4, \r5, [x5, #32]
        stp             \r6, \r7, [x5, #48]
        add             x5,  x5,  x4
.endr
        stp             \r0, \r1, [x0]
        stp             \r2, \r3, [x0, #16]
        stp             \r4, \r5, [x0, #32]
        stp             \r6, \r7, [x0, #48]
        stp             \r0, \r1, [x5]
        stp             \r2, \r3, [x5, #16]
        stp             \r4, \r5, [x5, #32]
        stp             \r6, \r7, [x5, #48]
.endm

function ff_vp9_ipred_vert_4x4_16_neon, export=1
        ldr             x4,  [x3]
        fill4x4_16_gpr  x4
        ret
endfunc

function ff_vp9_ipred_vert_8x8_16_neon, export=1
        ldr             q0,  [x3]
        fill8x8_16_q    q0
        ret
endfunc

function ff_vp9_ipred_vert_16x16_16_neon, export=1
        ldp             x8,  x9,  [x3]
        ldp             x10, x11, [x3, #16]
        fill16x16_16_gpr x8, x9, x10, x11
        ret
endfunc

function ff_vp9_ipred_vert_32x32_16_neon, export=1
        ldp             x8,  x9,  [x3]
        ldp             x10, x11, [x3, #16]
        ldp             x12, x13, [x3, #32]
        ldp             x14, x15, [x3, #48]
        fill32x32_16_gpr x8, x9, x10, x11, x12, x13, x14, x15
        ret
endfunc

// ============================================================================
// DC predictions (DC, DC_LEFT, DC_TOP shared 10/12bpp; DC_128/127/129 per bpp)
// ============================================================================

.macro mov_splat4_u16 xreg, imm
        movz            \xreg, #\imm
        movk            \xreg, #\imm, lsl #16
        movk            \xreg, #\imm, lsl #32
        movk            \xreg, #\imm, lsl #48
.endm

function ff_vp9_ipred_dc_128_4x4_10_neon, export=1
        mov_splat4_u16  x4, 512
        fill4x4_16_gpr  x4
        ret
endfunc

function ff_vp9_ipred_dc_127_4x4_10_neon, export=1
        mov_splat4_u16  x4, 511
        fill4x4_16_gpr  x4
        ret
endfunc

function ff_vp9_ipred_dc_129_4x4_10_neon, export=1
        mov_splat4_u16  x4, 513
        fill4x4_16_gpr  x4
        ret
endfunc

function ff_vp9_ipred_dc_128_4x4_12_neon, export=1
        mov_splat4_u16  x4, 2048
        fill4x4_16_gpr  x4
        ret
endfunc

function ff_vp9_ipred_dc_127_4x4_12_neon, export=1
        mov_splat4_u16  x4, 2047
        fill4x4_16_gpr  x4
        ret
endfunc

function ff_vp9_ipred_dc_129_4x4_12_neon, export=1
        mov_splat4_u16  x4, 2049
        fill4x4_16_gpr  x4
        ret
endfunc

function ff_vp9_ipred_dc_left_4x4_16_neon, export=1
        ldr             d0,  [x2]
        add             x5,  x0,  x1, lsl #1
        uaddlv          s0,  v0.4h
        rshrn           v0.4h, v0.4s, #2
        dup             v0.4h, v0.h[0]
        str             d0,  [x0]
        str             d0,  [x0, x1]
        str             d0,  [x5]
        str             d0,  [x5, x1]
        ret
endfunc

function ff_vp9_ipred_dc_top_4x4_16_neon, export=1
        ldr             d0,  [x3]
        add             x5,  x0,  x1, lsl #1
        uaddlv          s0,  v0.4h
        rshrn           v0.4h, v0.4s, #2
        dup             v0.4h, v0.h[0]
        str             d0,  [x0]
        str             d0,  [x0, x1]
        str             d0,  [x5]
        str             d0,  [x5, x1]
        ret
endfunc

function ff_vp9_ipred_dc_4x4_16_neon, export=1
        ldr             d0,  [x2]
        ld1             {v0.d}[1], [x3]
        add             x5,  x0,  x1, lsl #1
        uaddlv          s0,  v0.8h
        rshrn           v0.4h, v0.4s, #3
        dup             v0.4h, v0.h[0]
        str             d0,  [x0]
        str             d0,  [x0, x1]
        str             d0,  [x5]
        str             d0,  [x5, x1]
        ret
endfunc

function ff_vp9_ipred_dc_128_8x8_10_neon, export=1
        movi            v0.8h, #2, lsl #8
        fill8x8_16_q    q0
        ret
endfunc

function ff_vp9_ipred_dc_127_8x8_10_neon, export=1
        mov             w4,  #511
        dup             v0.8h, w4
        fill8x8_16_q    q0
        ret
endfunc

function ff_vp9_ipred_dc_129_8x8_10_neon, export=1
        mov             w4,  #513
        dup             v0.8h, w4
        fill8x8_16_q    q0
        ret
endfunc

function ff_vp9_ipred_dc_128_8x8_12_neon, export=1
        movi            v0.8h, #8, lsl #8
        fill8x8_16_q    q0
        ret
endfunc

function ff_vp9_ipred_dc_127_8x8_12_neon, export=1
        mov             w4,  #2047
        dup             v0.8h, w4
        fill8x8_16_q    q0
        ret
endfunc

function ff_vp9_ipred_dc_129_8x8_12_neon, export=1
        mov             w4,  #2049
        dup             v0.8h, w4
        fill8x8_16_q    q0
        ret
endfunc

function ff_vp9_ipred_dc_left_8x8_16_neon, export=1
        ldr             q0,  [x2]
        uaddlv          s0,  v0.8h
        rshrn           v0.4h, v0.4s, #3
        dup             v0.8h, v0.h[0]
        b               .L_fill_8x8_16
endfunc

function ff_vp9_ipred_dc_top_8x8_16_neon, export=1
        ldr             q0,  [x3]
        uaddlv          s0,  v0.8h
        rshrn           v0.4h, v0.4s, #3
        dup             v0.8h, v0.h[0]
        b               .L_fill_8x8_16
endfunc

function ff_vp9_ipred_dc_8x8_16_neon, export=1
        ldr             q0,  [x2]
        ldr             q1,  [x3]
        add             v0.8h, v0.8h, v1.8h
        uaddlv          s0,  v0.8h
        rshrn           v0.4h, v0.4s, #4
        dup             v0.8h, v0.h[0]
.L_fill_8x8_16:
        fill8x8_16_q    q0
        ret
endfunc

function ff_vp9_ipred_dc_128_16x16_10_neon, export=1
        mov_splat4_u16  x8, 512
        fill16x16_16_gpr x8, x8, x8, x8
        ret
endfunc

function ff_vp9_ipred_dc_127_16x16_10_neon, export=1
        mov_splat4_u16  x8, 511
        fill16x16_16_gpr x8, x8, x8, x8
        ret
endfunc

function ff_vp9_ipred_dc_129_16x16_10_neon, export=1
        mov_splat4_u16  x8, 513
        fill16x16_16_gpr x8, x8, x8, x8
        ret
endfunc

function ff_vp9_ipred_dc_128_16x16_12_neon, export=1
        mov_splat4_u16  x8, 2048
        fill16x16_16_gpr x8, x8, x8, x8
        ret
endfunc

function ff_vp9_ipred_dc_127_16x16_12_neon, export=1
        mov_splat4_u16  x8, 2047
        fill16x16_16_gpr x8, x8, x8, x8
        ret
endfunc

function ff_vp9_ipred_dc_129_16x16_12_neon, export=1
        mov_splat4_u16  x8, 2049
        fill16x16_16_gpr x8, x8, x8, x8
        ret
endfunc

function ff_vp9_ipred_dc_left_16x16_16_neon, export=1
        ldp             q0,  q1,  [x2]
        add             v0.8h, v0.8h, v1.8h
        uaddlv          s0,  v0.8h
        rshrn           v0.4h, v0.4s, #4
        dup             v0.8h, v0.h[0]
        b               .L_fill_16x16_16
endfunc

function ff_vp9_ipred_dc_top_16x16_16_neon, export=1
        ldp             q0,  q1,  [x3]
        add             v0.8h, v0.8h, v1.8h
        uaddlv          s0,  v0.8h
        rshrn           v0.4h, v0.4s, #4
        dup             v0.8h, v0.h[0]
        b               .L_fill_16x16_16
endfunc

function ff_vp9_ipred_dc_16x16_16_neon, export=1
        ldp             q0,  q1,  [x2]
        ldp             q2,  q3,  [x3]
        add             v0.8h, v0.8h, v1.8h
        add             v2.8h, v2.8h, v3.8h
        add             v0.8h, v0.8h, v2.8h
        uaddlv          s0,  v0.8h
        rshrn           v0.4h, v0.4s, #5
        dup             v0.8h, v0.h[0]
.L_fill_16x16_16:
        umov            x8,  v0.d[0]
        fill16x16_16_gpr x8, x8, x8, x8
        ret
endfunc

function ff_vp9_ipred_dc_128_32x32_10_neon, export=1
        mov_splat4_u16  x8, 512
        fill32x32_16_gpr x8, x8, x8, x8, x8, x8, x8, x8
        ret
endfunc

function ff_vp9_ipred_dc_127_32x32_10_neon, export=1
        mov_splat4_u16  x8, 511
        fill32x32_16_gpr x8, x8, x8, x8, x8, x8, x8, x8
        ret
endfunc

function ff_vp9_ipred_dc_129_32x32_10_neon, export=1
        mov_splat4_u16  x8, 513
        fill32x32_16_gpr x8, x8, x8, x8, x8, x8, x8, x8
        ret
endfunc

function ff_vp9_ipred_dc_128_32x32_12_neon, export=1
        mov_splat4_u16  x8, 2048
        fill32x32_16_gpr x8, x8, x8, x8, x8, x8, x8, x8
        ret
endfunc

function ff_vp9_ipred_dc_127_32x32_12_neon, export=1
        mov_splat4_u16  x8, 2047
        fill32x32_16_gpr x8, x8, x8, x8, x8, x8, x8, x8
        ret
endfunc

function ff_vp9_ipred_dc_129_32x32_12_neon, export=1
        mov_splat4_u16  x8, 2049
        fill32x32_16_gpr x8, x8, x8, x8, x8, x8, x8, x8
        ret
endfunc

function ff_vp9_ipred_dc_left_32x32_16_neon, export=1
        ldp             q0,  q1,  [x2]
        ldp             q2,  q3,  [x2, #32]
        add             v0.8h, v0.8h, v1.8h
        add             v2.8h, v2.8h, v3.8h
        add             v0.8h, v0.8h, v2.8h
        uaddlv          s0,  v0.8h
        rshrn           v0.4h, v0.4s, #5
        dup             v0.8h, v0.h[0]
        b               .L_fill_32x32_16
endfunc

function ff_vp9_ipred_dc_top_32x32_16_neon, export=1
        ldp             q0,  q1,  [x3]
        ldp             q2,  q3,  [x3, #32]
        add             v0.8h, v0.8h, v1.8h
        add             v2.8h, v2.8h, v3.8h
        add             v0.8h, v0.8h, v2.8h
        uaddlv          s0,  v0.8h
        rshrn           v0.4h, v0.4s, #5
        dup             v0.8h, v0.h[0]
        b               .L_fill_32x32_16
endfunc

function ff_vp9_ipred_dc_32x32_16_neon, export=1
        ldp             q0,  q1,  [x2]
        ldp             q2,  q3,  [x2, #32]
        ldp             q4,  q5,  [x3]
        ldp             q6,  q7,  [x3, #32]
        add             v0.8h, v0.8h, v1.8h
        add             v2.8h, v2.8h, v3.8h
        add             v4.8h, v4.8h, v5.8h
        add             v6.8h, v6.8h, v7.8h
        add             v0.8h, v0.8h, v2.8h
        add             v4.8h, v4.8h, v6.8h
        add             v0.8h, v0.8h, v4.8h
        uaddlv          s0,  v0.8h
        rshrn           v0.4h, v0.4s, #6
        dup             v0.8h, v0.h[0]
.L_fill_32x32_16:
        umov            x8,  v0.d[0]
        fill32x32_16_gpr x8, x8, x8, x8, x8, x8, x8, x8
        ret
endfunc

// ============================================================================
// Horizontal prediction (HOR_PRED)
// ============================================================================

function ff_vp9_ipred_hor_4x4_16_neon, export=1
        ldr             d0,  [x2]
        add             x5,  x0,  x1, lsl #1
        dup             v1.4h, v0.h[3]
        dup             v2.4h, v0.h[2]
        dup             v3.4h, v0.h[1]
        dup             v4.4h, v0.h[0]
        str             d1,  [x0]
        str             d2,  [x0, x1]
        str             d3,  [x5]
        str             d4,  [x5, x1]
        ret
endfunc

function ff_vp9_ipred_hor_8x8_16_neon, export=1
        ldr             q0,  [x2]
        add             x5,  x0,  x1, lsl #1
        add             x6,  x5,  x1, lsl #1
        add             x7,  x6,  x1, lsl #1
        dup             v1.8h, v0.h[7]
        dup             v2.8h, v0.h[6]
        dup             v3.8h, v0.h[5]
        dup             v4.8h, v0.h[4]
        dup             v5.8h, v0.h[3]
        dup             v6.8h, v0.h[2]
        dup             v7.8h, v0.h[1]
        dup             v0.8h, v0.h[0]
        str             q1,  [x0]
        str             q2,  [x0, x1]
        str             q3,  [x5]
        str             q4,  [x5, x1]
        str             q5,  [x6]
        str             q6,  [x6, x1]
        str             q7,  [x7]
        str             q0,  [x7, x1]
        ret
endfunc

.macro hor16_4rows_16 src, i0, i1, i2, i3
        dup             v2.8h, \src\().h[\i0]
        dup             v3.8h, \src\().h[\i1]
        dup             v4.8h, \src\().h[\i2]
        dup             v5.8h, \src\().h[\i3]
        stp             q2,  q2,  [x0]
        add             x0,  x0,  x4
        stp             q3,  q3,  [x5]
        add             x5,  x5,  x4
        stp             q4,  q4,  [x0]
        add             x0,  x0,  x4
        stp             q5,  q5,  [x5]
        add             x5,  x5,  x4
.endm

function ff_vp9_ipred_hor_16x16_16_neon, export=1
        ldp             q0,  q1,  [x2]
        add             x5,  x0,  x1
        lsl             x4,  x1,  #1
        hor16_4rows_16  v1, 7, 6, 5, 4
        hor16_4rows_16  v1, 3, 2, 1, 0
        hor16_4rows_16  v0, 7, 6, 5, 4
        hor16_4rows_16  v0, 3, 2, 1, 0
        ret
endfunc

.macro hor32_4rows_16 src, i0, i1, i2, i3
        dup             v4.8h, \src\().h[\i0]
        dup             v5.8h, \src\().h[\i1]
        dup             v6.8h, \src\().h[\i2]
        dup             v7.8h, \src\().h[\i3]
        stp             q4,  q4,  [x0]
        stp             q4,  q4,  [x0, #32]
        add             x0,  x0,  x4
        stp             q5,  q5,  [x5]
        stp             q5,  q5,  [x5, #32]
        add             x5,  x5,  x4
        stp             q6,  q6,  [x0]
        stp             q6,  q6,  [x0, #32]
        add             x0,  x0,  x4
        stp             q7,  q7,  [x5]
        stp             q7,  q7,  [x5, #32]
        add             x5,  x5,  x4
.endm

function ff_vp9_ipred_hor_32x32_16_neon, export=1
        ldp             q0,  q1,  [x2]
        ldp             q2,  q3,  [x2, #32]
        add             x5,  x0,  x1
        lsl             x4,  x1,  #1
        hor32_4rows_16  v3, 7, 6, 5, 4
        hor32_4rows_16  v3, 3, 2, 1, 0
        hor32_4rows_16  v2, 7, 6, 5, 4
        hor32_4rows_16  v2, 3, 2, 1, 0
        hor32_4rows_16  v1, 7, 6, 5, 4
        hor32_4rows_16  v1, 3, 2, 1, 0
        hor32_4rows_16  v0, 7, 6, 5, 4
        hor32_4rows_16  v0, 3, 2, 1, 0
        ret
endfunc

// ============================================================================
// TrueMotion prediction (TM_VP8_PRED) — 10bpp and 12bpp
// ============================================================================

.macro tm8_4rows_16 i0, i1, i2, i3, p0, p1
        dup             v6.8h,  v3.h[\i0]
        dup             v7.8h,  v3.h[\i1]
        dup             v16.8h, v3.h[\i2]
        dup             v17.8h, v3.h[\i3]
        add             v6.8h,  v0.8h,  v6.8h
        add             v7.8h,  v0.8h,  v7.8h
        add             v16.8h, v0.8h,  v16.8h
        add             v17.8h, v0.8h,  v17.8h
        smax            v6.8h,  v6.8h,  v4.8h
        smax            v7.8h,  v7.8h,  v4.8h
        smax            v16.8h, v16.8h, v4.8h
        smax            v17.8h, v17.8h, v4.8h
        smin            v6.8h,  v6.8h,  v5.8h
        smin            v7.8h,  v7.8h,  v5.8h
        smin            v16.8h, v16.8h, v5.8h
        smin            v17.8h, v17.8h, v5.8h
        str             q6,  [\p0]
        str             q7,  [\p0, x1]
        str             q16, [\p1]
        str             q17, [\p1, x1]
.endm

.macro tm16_2rows_16 lsrc, i0, i1
        dup             v16.8h, \lsrc\().h[\i0]
        dup             v17.8h, \lsrc\().h[\i1]
        add             v18.8h, v0.8h, v16.8h
        add             v19.8h, v1.8h, v16.8h
        add             v20.8h, v0.8h, v17.8h
        add             v21.8h, v1.8h, v17.8h
        smax            v18.8h, v18.8h, v6.8h
        smax            v19.8h, v19.8h, v6.8h
        smax            v20.8h, v20.8h, v6.8h
        smax            v21.8h, v21.8h, v6.8h
        smin            v18.8h, v18.8h, v7.8h
        smin            v19.8h, v19.8h, v7.8h
        smin            v20.8h, v20.8h, v7.8h
        smin            v21.8h, v21.8h, v7.8h
        stp             q18, q19, [x0]
        add             x0,  x0,  x4
        stp             q20, q21, [x5]
        add             x5,  x5,  x4
.endm

.macro tm32_1row_16 lsrc, idx, ptr
        dup             v18.8h, \lsrc\().h[\idx]
        add             v19.8h, v0.8h, v18.8h
        add             v20.8h, v1.8h, v18.8h
        add             v21.8h, v2.8h, v18.8h
        add             v22.8h, v3.8h, v18.8h
        smax            v19.8h, v19.8h, v16.8h
        smax            v20.8h, v20.8h, v16.8h
        smax            v21.8h, v21.8h, v16.8h
        smax            v22.8h, v22.8h, v16.8h
        smin            v19.8h, v19.8h, v17.8h
        smin            v20.8h, v20.8h, v17.8h
        smin            v21.8h, v21.8h, v17.8h
        smin            v22.8h, v22.8h, v17.8h
        stp             q19, q20, [\ptr]
        stp             q21, q22, [\ptr, #32]
        add             \ptr, \ptr, x4
.endm

.macro tm32_8rows_16 lsrc
        tm32_1row_16    \lsrc, 7, x0
        tm32_1row_16    \lsrc, 6, x5
        tm32_1row_16    \lsrc, 5, x0
        tm32_1row_16    \lsrc, 4, x5
        tm32_1row_16    \lsrc, 3, x0
        tm32_1row_16    \lsrc, 2, x5
        tm32_1row_16    \lsrc, 1, x0
        tm32_1row_16    \lsrc, 0, x5
.endm

.macro def_vp9_ipred_tm_bpp bpp, maxval
function ff_vp9_ipred_tm_4x4_\bpp\()_neon, export=1
        ldr             d0,  [x3]
        ldurh           w4,  [x3, #-2]
        ldr             d3,  [x2]
        mov             w6,  #\maxval
        dup             v2.4h, w4
        movi            v4.4h, #0
        dup             v5.4h, w6
        add             x5,  x0,  x1, lsl #1
        sub             v0.4h, v0.4h, v2.4h
        dup             v6.4h, v3.h[3]
        dup             v7.4h, v3.h[2]
        dup             v16.4h, v3.h[1]
        dup             v17.4h, v3.h[0]
        add             v6.4h,  v0.4h,  v6.4h
        add             v7.4h,  v0.4h,  v7.4h
        add             v16.4h, v0.4h,  v16.4h
        add             v17.4h, v0.4h,  v17.4h
        smax            v6.4h,  v6.4h,  v4.4h
        smax            v7.4h,  v7.4h,  v4.4h
        smax            v16.4h, v16.4h, v4.4h
        smax            v17.4h, v17.4h, v4.4h
        smin            v6.4h,  v6.4h,  v5.4h
        smin            v7.4h,  v7.4h,  v5.4h
        smin            v16.4h, v16.4h, v5.4h
        smin            v17.4h, v17.4h, v5.4h
        str             d6,  [x0]
        str             d7,  [x0, x1]
        str             d16, [x5]
        str             d17, [x5, x1]
        ret
endfunc

function ff_vp9_ipred_tm_8x8_\bpp\()_neon, export=1
        ldr             q0,  [x3]
        ldurh           w4,  [x3, #-2]
        ldr             q3,  [x2]
        mov             w8,  #\maxval
        dup             v2.8h, w4
        movi            v4.8h, #0
        dup             v5.8h, w8
        add             x5,  x0,  x1, lsl #1
        add             x6,  x5,  x1, lsl #1
        add             x7,  x6,  x1, lsl #1
        sub             v0.8h, v0.8h, v2.8h
        tm8_4rows_16    7, 6, 5, 4, x0, x5
        tm8_4rows_16    3, 2, 1, 0, x6, x7
        ret
endfunc

function ff_vp9_ipred_tm_16x16_\bpp\()_neon, export=1
        ldp             q0,  q1,  [x3]
        ldurh           w4,  [x3, #-2]
        ldp             q3,  q4,  [x2]
        mov             w6,  #\maxval
        dup             v2.8h, w4
        movi            v6.8h, #0
        dup             v7.8h, w6
        add             x5,  x0,  x1
        lsl             x4,  x1,  #1
        sub             v0.8h, v0.8h, v2.8h
        sub             v1.8h, v1.8h, v2.8h
        tm16_2rows_16   v4, 7, 6
        tm16_2rows_16   v4, 5, 4
        tm16_2rows_16   v4, 3, 2
        tm16_2rows_16   v4, 1, 0
        tm16_2rows_16   v3, 7, 6
        tm16_2rows_16   v3, 5, 4
        tm16_2rows_16   v3, 3, 2
        tm16_2rows_16   v3, 1, 0
        ret
endfunc

function ff_vp9_ipred_tm_32x32_\bpp\()_neon, export=1
        ldp             q0,  q1,  [x3]
        ldp             q2,  q3,  [x3, #32]
        ldurh           w4,  [x3, #-2]
        ldp             q4,  q5,  [x2]
        ldp             q6,  q7,  [x2, #32]
        mov             w6,  #\maxval
        dup             v18.8h, w4
        movi            v16.8h, #0
        dup             v17.8h, w6
        add             x5,  x0,  x1
        lsl             x4,  x1,  #1
        sub             v0.8h, v0.8h, v18.8h
        sub             v1.8h, v1.8h, v18.8h
        sub             v2.8h, v2.8h, v18.8h
        sub             v3.8h, v3.8h, v18.8h
        tm32_8rows_16   v7
        tm32_8rows_16   v6
        tm32_8rows_16   v5
        tm32_8rows_16   v4
        ret
endfunc
.endm

def_vp9_ipred_tm_bpp 10, 1023
def_vp9_ipred_tm_bpp 12, 4095

// ============================================================================
// Diagonal Down-Left prediction (DIAG_DOWN_LEFT_PRED)
// ============================================================================

function ff_vp9_ipred_diag_downleft_4x4_16_neon, export=1
        ldr             q0,  [x3]
        add             x5,  x0,  x1, lsl #1
        filter121_16    v3,  v0,  v0,  v1,  v2
        ins             v3.h[6], v0.h[7]
        ext             v4.16b, v3.16b, v3.16b, #2
        ext             v5.16b, v3.16b, v3.16b, #4
        ext             v6.16b, v3.16b, v3.16b, #6
        str             d3,  [x0]
        str             d4,  [x0, x1]
        str             d5,  [x5]
        str             d6,  [x5, x1]
        ret
endfunc

function ff_vp9_ipred_diag_downleft_8x8_16_neon, export=1
        ldr             q0,  [x3]
        add             x5,  x0,  x1, lsl #1
        add             x6,  x5,  x1, lsl #1
        add             x7,  x6,  x1, lsl #1
        dup             v1.8h, v0.h[7]
        filter121_16    v4,  v0,  v1,  v2,  v3
        ext             v5.16b,  v4.16b, v1.16b, #2
        ext             v6.16b,  v4.16b, v1.16b, #4
        ext             v7.16b,  v4.16b, v1.16b, #6
        ext             v16.16b, v4.16b, v1.16b, #8
        ext             v17.16b, v4.16b, v1.16b, #10
        ext             v18.16b, v4.16b, v1.16b, #12
        str             q4,  [x0]
        str             q5,  [x0, x1]
        str             q6,  [x5]
        str             q7,  [x5, x1]
        str             q16, [x6]
        str             q17, [x6, x1]
        str             q18, [x7]
        str             q1,  [x7, x1]
        ret
endfunc

.macro ddl16_pair_16 off
.if \off == 0
        stp             q4,  q5,  [x0]
        stp             q5,  q2,  [x5]
.elseif \off == 14
        ext             v16.16b, v4.16b, v5.16b, #14
        stp             q16, q2,  [x0]
        stp             q2,  q2,  [x5]
.else
        ext             v16.16b, v4.16b, v5.16b, #\off
        ext             v17.16b, v5.16b, v2.16b, #\off
        stp             q16, q17, [x0]
        stp             q17, q2,  [x5]
.endif
        add             x0,  x0,  x1
        add             x5,  x5,  x1
.endm

function ff_vp9_ipred_diag_downleft_16x16_16_neon, export=1
        ldp             q0,  q1,  [x3]
        add             x5,  x0,  x1, lsl #3
        dup             v2.8h, v1.h[7]
        filter121_16    v4,  v0,  v1,  v16, v17
        filter121_16    v5,  v1,  v2,  v18, v19
        ddl16_pair_16   0
        ddl16_pair_16   2
        ddl16_pair_16   4
        ddl16_pair_16   6
        ddl16_pair_16   8
        ddl16_pair_16   10
        ddl16_pair_16   12
        ddl16_pair_16   14
        ret
endfunc

// Emit 4 rows at a time (rows k, k+8, k+16, k+24) sharing all middle exts!
.macro ddl32_quad_16 off
.if \off == 0
        stp             q4,  q5,  [x0]
        stp             q6,  q7,  [x0, #32]
        stp             q5,  q6,  [x5]
        stp             q7,  q16, [x5, #32]
        stp             q6,  q7,  [x6]
        stp             q16, q16, [x6, #32]
        stp             q7,  q16, [x7]
        stp             q16, q16, [x7, #32]
.elseif \off == 14
        ext             v20.16b, v4.16b, v5.16b,  #14
        ext             v21.16b, v5.16b, v6.16b,  #14
        ext             v22.16b, v6.16b, v7.16b,  #14
        stp             q20, q21, [x0]
        stp             q22, q16, [x0, #32]
        stp             q21, q22, [x5]
        stp             q16, q16, [x5, #32]
        stp             q22, q16, [x6]
        stp             q16, q16, [x6, #32]
        stp             q16, q16, [x7]
        stp             q16, q16, [x7, #32]
.else
        ext             v20.16b, v4.16b, v5.16b,  #\off
        ext             v21.16b, v5.16b, v6.16b,  #\off
        ext             v22.16b, v6.16b, v7.16b,  #\off
        ext             v23.16b, v7.16b, v16.16b, #\off
        stp             q20, q21, [x0]
        stp             q22, q23, [x0, #32]
        stp             q21, q22, [x5]
        stp             q23, q16, [x5, #32]
        stp             q22, q23, [x6]
        stp             q16, q16, [x6, #32]
        stp             q23, q16, [x7]
        stp             q16, q16, [x7, #32]
.endif
        add             x0,  x0,  x1
        add             x5,  x5,  x1
        add             x6,  x6,  x1
        add             x7,  x7,  x1
.endm

function ff_vp9_ipred_diag_downleft_32x32_16_neon, export=1
        ldp             q0,  q1,  [x3]
        ldp             q2,  q3,  [x3, #32]
        add             x5,  x0,  x1, lsl #3
        add             x6,  x5,  x1, lsl #3
        add             x7,  x6,  x1, lsl #3
        dup             v16.8h, v3.h[7]
        filter121_16    v4,  v0,  v1,  v18, v19
        filter121_16    v5,  v1,  v2,  v20, v21
        filter121_16    v6,  v2,  v3,  v22, v23
        filter121_16    v7,  v3,  v16, v24, v25
        ddl32_quad_16   0
        ddl32_quad_16   2
        ddl32_quad_16   4
        ddl32_quad_16   6
        ddl32_quad_16   8
        ddl32_quad_16   10
        ddl32_quad_16   12
        ddl32_quad_16   14
        ret
endfunc

// ============================================================================
// Diagonal Down-Right prediction (DIAG_DOWN_RIGHT_PRED)
// ============================================================================

function ff_vp9_ipred_diag_downright_4x4_16_neon, export=1
        sub             x4,  x3,  #2
        ldr             d0,  [x2]
        ld1             {v0.d}[1], [x4]
        ldrh            w6,  [x3, #6]
        fmov            s1,  w6
        add             x5,  x0,  x1, lsl #1
        filter121_16    v4,  v0,  v1,  v2,  v3
        ext             v5.16b, v4.16b, v4.16b, #6
        ext             v6.16b, v4.16b, v4.16b, #4
        ext             v7.16b, v4.16b, v4.16b, #2
        str             d5,  [x0]
        str             d6,  [x0, x1]
        str             d7,  [x5]
        str             d4,  [x5, x1]
        ret
endfunc

function ff_vp9_ipred_diag_downright_8x8_16_neon, export=1
        sub             x4,  x3,  #2
        ldr             q0,  [x2]
        ldr             q1,  [x4]
        ldrh            w8,  [x3, #14]
        fmov            s2,  w8
        add             x5,  x0,  x1, lsl #1
        add             x6,  x5,  x1, lsl #1
        add             x7,  x6,  x1, lsl #1
        filter121_16    v4,  v0,  v1,  v16, v17
        filter121_16    v5,  v1,  v2,  v18, v19
        ext             v6.16b,  v4.16b, v5.16b, #14
        ext             v7.16b,  v4.16b, v5.16b, #12
        ext             v20.16b, v4.16b, v5.16b, #10
        ext             v21.16b, v4.16b, v5.16b, #8
        ext             v22.16b, v4.16b, v5.16b, #6
        ext             v23.16b, v4.16b, v5.16b, #4
        ext             v24.16b, v4.16b, v5.16b, #2
        str             q6,  [x0]
        str             q7,  [x0, x1]
        str             q20, [x5]
        str             q21, [x5, x1]
        str             q22, [x6]
        str             q23, [x6, x1]
        str             q24, [x7]
        str             q4,  [x7, x1]
        ret
endfunc

.macro ddr16_pair_16 off
.if \off == 0
        stp             q6,  q7,  [x0]
        stp             q5,  q6,  [x5]
.else
        ext             v17.16b, v6.16b, v7.16b,  #\off
        ext             v18.16b, v7.16b, v16.16b, #\off
        ext             v19.16b, v5.16b, v6.16b,  #\off
        stp             q17, q18, [x0]
        stp             q19, q17, [x5]
.endif
        add             x0,  x0,  x1
        add             x5,  x5,  x1
.endm

function ff_vp9_ipred_diag_downright_16x16_16_neon, export=1
        sub             x4,  x3,  #2
        ldp             q0,  q1,  [x2]
        ldp             q2,  q3,  [x4]
        ldrh            w6,  [x3, #30]
        fmov            s4,  w6
        add             x5,  x0,  x1, lsl #3
        filter121_16    v5,  v0,  v1,  v17, v18
        filter121_16    v6,  v1,  v2,  v19, v20
        filter121_16    v7,  v2,  v3,  v21, v22
        filter121_16    v16, v3,  v4,  v23, v24
        ddr16_pair_16   14
        ddr16_pair_16   12
        ddr16_pair_16   10
        ddr16_pair_16   8
        ddr16_pair_16   6
        ddr16_pair_16   4
        ddr16_pair_16   2
        ddr16_pair_16   0
        ret
endfunc

// 8 filtered vectors v16..v23 hold v[0..62] (64 halfwords)
// Emit 4 rows at a time (rows j, j+8, j+16, j+24) sharing all middle exts!
.macro ddr32_quad_16 off
.if \off == 0
        stp             q19, q20, [x0]
        stp             q21, q22, [x0, #32]
        stp             q18, q19, [x5]
        stp             q20, q21, [x5, #32]
        stp             q17, q18, [x6]
        stp             q19, q20, [x6, #32]
        stp             q16, q17, [x7]
        stp             q18, q19, [x7, #32]
.else
        ext             v24.16b, v16.16b, v17.16b, #\off
        ext             v25.16b, v17.16b, v18.16b, #\off
        ext             v26.16b, v18.16b, v19.16b, #\off
        ext             v27.16b, v19.16b, v20.16b, #\off
        ext             v28.16b, v20.16b, v21.16b, #\off
        ext             v29.16b, v21.16b, v22.16b, #\off
        ext             v30.16b, v22.16b, v23.16b, #\off
        stp             q27, q28, [x0]
        stp             q29, q30, [x0, #32]
        stp             q26, q27, [x5]
        stp             q28, q29, [x5, #32]
        stp             q25, q26, [x6]
        stp             q27, q28, [x6, #32]
        stp             q24, q25, [x7]
        stp             q26, q27, [x7, #32]
.endif
        add             x0,  x0,  x1
        add             x5,  x5,  x1
        add             x6,  x6,  x1
        add             x7,  x7,  x1
.endm

function ff_vp9_ipred_diag_downright_32x32_16_neon, export=1
        sub             x4,  x3,  #2
        ldp             q0,  q1,  [x2]
        ldp             q2,  q3,  [x2, #32]
        ldp             q4,  q5,  [x4]
        ldp             q6,  q7,  [x4, #32]
        ldrh            w8,  [x3, #62]
        fmov            s24, w8
        add             x5,  x0,  x1, lsl #3
        add             x6,  x5,  x1, lsl #3
        add             x7,  x6,  x1, lsl #3
        filter121_16    v16, v0,  v1,  v25, v26
        filter121_16    v17, v1,  v2,  v27, v28
        filter121_16    v18, v2,  v3,  v29, v30
        filter121_16    v19, v3,  v4,  v25, v26
        filter121_16    v20, v4,  v5,  v27, v28
        filter121_16    v21, v5,  v6,  v29, v30
        filter121_16    v22, v6,  v7,  v25, v26
        filter121_16    v23, v7,  v24, v27, v28
        ddr32_quad_16   14
        ddr32_quad_16   12
        ddr32_quad_16   10
        ddr32_quad_16   8
        ddr32_quad_16   6
        ddr32_quad_16   4
        ddr32_quad_16   2
        ddr32_quad_16   0
        ret
endfunc

// ============================================================================
// Vertical-Left prediction (VERT_LEFT_PRED)
// ============================================================================

function ff_vp9_ipred_vert_left_4x4_16_neon, export=1
        ldr             q0,  [x3]
        add             x5,  x0,  x1, lsl #1
        ext             v1.16b, v0.16b, v0.16b, #2
        ext             v2.16b, v0.16b, v0.16b, #4
        urhadd          v3.8h,  v0.8h,  v1.8h
        uhadd           v4.8h,  v0.8h,  v2.8h
        urhadd          v4.8h,  v4.8h,  v1.8h
        ext             v5.16b, v3.16b, v3.16b, #2
        ext             v6.16b, v4.16b, v4.16b, #2
        str             d3,  [x0]
        str             d4,  [x0, x1]
        str             d5,  [x5]
        str             d6,  [x5, x1]
        ret
endfunc

function ff_vp9_ipred_vert_left_8x8_16_neon, export=1
        ldr             q0,  [x3]
        add             x5,  x0,  x1, lsl #1
        add             x6,  x5,  x1, lsl #1
        add             x7,  x6,  x1, lsl #1
        dup             v1.8h, v0.h[7]
        ext             v2.16b, v0.16b, v1.16b, #2
        ext             v3.16b, v0.16b, v1.16b, #4
        urhadd          v4.8h,  v0.8h,  v2.8h
        uhadd           v5.8h,  v0.8h,  v3.8h
        urhadd          v5.8h,  v5.8h,  v2.8h
        ext             v6.16b,  v4.16b, v1.16b, #2
        ext             v7.16b,  v5.16b, v1.16b, #2
        ext             v16.16b, v4.16b, v1.16b, #4
        ext             v17.16b, v5.16b, v1.16b, #4
        ext             v18.16b, v4.16b, v1.16b, #6
        ext             v19.16b, v5.16b, v1.16b, #6
        str             q4,  [x0]
        str             q5,  [x0, x1]
        str             q6,  [x5]
        str             q7,  [x5, x1]
        str             q16, [x6]
        str             q17, [x6, x1]
        str             q18, [x7]
        str             q19, [x7, x1]
        ret
endfunc

.macro vl16_2rows_16 off
.if \off == 0
        stp             q4,  q5,  [x0]
        stp             q6,  q7,  [x5]
.else
        ext             v16.16b, v4.16b, v5.16b, #\off
        ext             v17.16b, v5.16b, v2.16b, #\off
        ext             v18.16b, v6.16b, v7.16b, #\off
        ext             v19.16b, v7.16b, v2.16b, #\off
        stp             q16, q17, [x0]
        stp             q18, q19, [x5]
.endif
        add             x0,  x0,  x4
        add             x5,  x5,  x4
.endm

function ff_vp9_ipred_vert_left_16x16_16_neon, export=1
        ldp             q0,  q1,  [x3]
        add             x5,  x0,  x1
        lsl             x4,  x1,  #1
        dup             v2.8h, v1.h[7]
        ext             v16.16b, v0.16b, v1.16b, #2
        ext             v17.16b, v0.16b, v1.16b, #4
        ext             v18.16b, v1.16b, v2.16b, #2
        ext             v19.16b, v1.16b, v2.16b, #4
        urhadd          v4.8h,   v0.8h,  v16.8h
        urhadd          v5.8h,   v1.8h,  v18.8h
        uhadd           v6.8h,   v0.8h,  v17.8h
        uhadd           v7.8h,   v1.8h,  v19.8h
        urhadd          v6.8h,   v6.8h,  v16.8h
        urhadd          v7.8h,   v7.8h,  v18.8h
        vl16_2rows_16   0
        vl16_2rows_16   2
        vl16_2rows_16   4
        vl16_2rows_16   6
        vl16_2rows_16   8
        vl16_2rows_16   10
        vl16_2rows_16   12
        vl16_2rows_16   14
        ret
endfunc

// Emit rows 2*j, 2*j+1 AND rows 2*(j+8), 2*(j+8)+1 sharing middle exts!
.macro vl32_quad_16 off
.if \off == 0
        stp             q16, q17, [x0]
        stp             q18, q19, [x0, #32]
        stp             q20, q21, [x5]
        stp             q22, q23, [x5, #32]
        stp             q17, q18, [x6]
        stp             q19, q24, [x6, #32]
        stp             q21, q22, [x7]
        stp             q23, q24, [x7, #32]
.else
        ext             v25.16b, v16.16b, v17.16b, #\off
        ext             v26.16b, v17.16b, v18.16b, #\off
        ext             v27.16b, v18.16b, v19.16b, #\off
        ext             v28.16b, v19.16b, v24.16b, #\off
        stp             q25, q26, [x0]
        stp             q27, q28, [x0, #32]
        stp             q26, q27, [x6]
        stp             q28, q24, [x6, #32]
        ext             v25.16b, v20.16b, v21.16b, #\off
        ext             v26.16b, v21.16b, v22.16b, #\off
        ext             v27.16b, v22.16b, v23.16b, #\off
        ext             v28.16b, v23.16b, v24.16b, #\off
        stp             q25, q26, [x5]
        stp             q27, q28, [x5, #32]
        stp             q26, q27, [x7]
        stp             q28, q24, [x7, #32]
.endif
        add             x0,  x0,  x4
        add             x5,  x5,  x4
        add             x6,  x6,  x4
        add             x7,  x7,  x4
.endm

function ff_vp9_ipred_vert_left_32x32_16_neon, export=1
        ldp             q0,  q1,  [x3]
        ldp             q2,  q3,  [x3, #32]
        add             x5,  x0,  x1
        add             x6,  x0,  x1, lsl #4
        add             x7,  x6,  x1
        lsl             x4,  x1,  #1
        dup             v24.8h, v3.h[7]
        ext             v4.16b,  v0.16b, v1.16b,  #2
        ext             v5.16b,  v0.16b, v1.16b,  #4
        ext             v6.16b,  v1.16b, v2.16b,  #2
        ext             v7.16b,  v1.16b, v2.16b,  #4
        urhadd          v16.8h,  v0.8h,  v4.8h
        urhadd          v17.8h,  v1.8h,  v6.8h
        uhadd           v20.8h,  v0.8h,  v5.8h
        uhadd           v21.8h,  v1.8h,  v7.8h
        urhadd          v20.8h,  v20.8h, v4.8h
        urhadd          v21.8h,  v21.8h, v6.8h
        ext             v4.16b,  v2.16b, v3.16b,  #2
        ext             v5.16b,  v2.16b, v3.16b,  #4
        ext             v6.16b,  v3.16b, v24.16b, #2
        ext             v7.16b,  v3.16b, v24.16b, #4
        urhadd          v18.8h,  v2.8h,  v4.8h
        urhadd          v19.8h,  v3.8h,  v6.8h
        uhadd           v22.8h,  v2.8h,  v5.8h
        uhadd           v23.8h,  v3.8h,  v7.8h
        urhadd          v22.8h,  v22.8h, v4.8h
        urhadd          v23.8h,  v23.8h, v6.8h
        vl32_quad_16    0
        vl32_quad_16    2
        vl32_quad_16    4
        vl32_quad_16    6
        vl32_quad_16    8
        vl32_quad_16    10
        vl32_quad_16    12
        vl32_quad_16    14
        ret
endfunc

// ============================================================================
// Vertical-Right prediction (VERT_RIGHT_PRED)
// ============================================================================

function ff_vp9_ipred_vert_right_4x4_16_neon, export=1
        sub             x4,  x3,  #2
        ldr             d0,  [x2]
        ld1             {v0.d}[1], [x4]
        ldrh            w6,  [x3, #6]
        fmov            s1,  w6
        add             x5,  x0,  x1, lsl #1
        ext             v2.16b, v0.16b, v1.16b, #2
        ext             v3.16b, v0.16b, v1.16b, #4
        uhadd           v4.8h,  v0.8h,  v3.8h
        urhadd          v5.8h,  v0.8h,  v2.8h
        urhadd          v4.8h,  v4.8h,  v2.8h
        ins             v5.h[3], v4.h[2]
        ins             v4.h[2], v4.h[1]
        ext             v6.16b, v5.16b, v5.16b, #8
        ext             v7.16b, v4.16b, v4.16b, #6
        ext             v16.16b, v5.16b, v5.16b, #6
        ext             v17.16b, v4.16b, v4.16b, #4
        str             d6,  [x0]
        str             d7,  [x0, x1]
        str             d16, [x5]
        str             d17, [x5, x1]
        ret
endfunc

function ff_vp9_ipred_vert_right_8x8_16_neon, export=1
        sub             x4,  x3,  #2
        ldr             q0,  [x2]
        ldr             q1,  [x4]
        ldrh            w8,  [x3, #14]
        fmov            s2,  w8
        add             x5,  x0,  x1, lsl #1
        add             x6,  x5,  x1, lsl #1
        add             x7,  x6,  x1, lsl #1
        ext             v16.16b, v0.16b, v1.16b, #2
        ext             v17.16b, v0.16b, v1.16b, #4
        ext             v18.16b, v1.16b, v2.16b, #2
        ext             v19.16b, v1.16b, v2.16b, #4
        uhadd           v4.8h,   v0.8h,  v17.8h
        uhadd           v5.8h,   v1.8h,  v19.8h
        urhadd          v4.8h,   v4.8h,  v16.8h
        urhadd          v5.8h,   v5.8h,  v18.8h
        // ve[3..10] = urhadd(v1, v18)
        urhadd          v20.8h,  v1.8h,  v18.8h
        // vo[3..10] = ext(v4, v5, #14)
        ext             v21.16b, v4.16b, v5.16b, #14
        // Left: v4.h[1..6] = vo0,ve0,vo1,ve1,vo2,ve2
        ext             v6.16b,  v4.16b, v5.16b, #2
        uzp1            v7.8h,   v6.8h,  v6.8h
        uzp2            v22.8h,  v6.8h,  v6.8h
        // Move 3 halfwords (6 bytes) from h[0..2] to h[5..7] (bytes 10..15) via ext #6
        ext             v7.16b,  v7.16b,  v7.16b,  #6
        ext             v22.16b, v22.16b, v22.16b, #6
        ext             v23.16b, v22.16b, v20.16b, #14
        ext             v24.16b, v7.16b,  v21.16b, #14
        ext             v25.16b, v22.16b, v20.16b, #12
        ext             v26.16b, v7.16b,  v21.16b, #12
        ext             v27.16b, v22.16b, v20.16b, #10
        ext             v28.16b, v7.16b,  v21.16b, #10
        str             q20, [x0]
        str             q21, [x0, x1]
        str             q23, [x5]
        str             q24, [x5, x1]
        str             q25, [x6]
        str             q26, [x6, x1]
        str             q27, [x7]
        str             q28, [x7, x1]
        ret
endfunc

.macro vr16_2rows_16 off
        ext             v25.16b, v20.16b, v23.16b, #\off
        ext             v26.16b, v23.16b, v24.16b, #\off
        ext             v27.16b, v19.16b, v21.16b, #\off
        ext             v28.16b, v21.16b, v22.16b, #\off
        stp             q25, q26, [x0]
        stp             q27, q28, [x5]
        add             x0,  x0,  x4
        add             x5,  x5,  x4
.endm

function ff_vp9_ipred_vert_right_16x16_16_neon, export=1
        sub             x4,  x3,  #2
        ldp             q0,  q1,  [x2]
        ldp             q2,  q3,  [x4]
        ldrh            w6,  [x3, #30]
        fmov            s4,  w6
        add             x5,  x0,  x1
        lsl             x4,  x1,  #1
        filter121_16    v5,  v0,  v1,  v17, v18
        filter121_16    v6,  v1,  v2,  v19, v20
        ext             v21.16b, v2.16b, v3.16b, #2
        ext             v22.16b, v2.16b, v3.16b, #4
        ext             v23.16b, v3.16b, v4.16b, #2
        ext             v24.16b, v3.16b, v4.16b, #4
        uhadd           v7.8h,   v2.8h,  v22.8h
        uhadd           v16.8h,  v3.8h,  v24.8h
        urhadd          v7.8h,   v7.8h,  v21.8h
        urhadd          v16.8h,  v16.8h, v23.8h
        // ve[7..22] in (v23, v24)
        urhadd          v24.8h,  v3.8h,  v23.8h
        urhadd          v23.8h,  v2.8h,  v21.8h
        // vo[7..22] in (v21, v22)
        ext             v21.16b, v6.16b, v7.16b,  #14
        ext             v22.16b, v7.16b, v16.16b, #14
        // Left 14 halfwords: v5.h[1..7] + v6.h[0..6]
        ext             v17.16b, v5.16b, v6.16b, #2
        ext             v18.16b, v6.16b, v7.16b, #2
        uzp1            v19.8h,  v17.8h, v18.8h
        uzp2            v20.8h,  v17.8h, v18.8h
        // Move 7 halfwords from h[0..6] to h[1..7] (bytes 2..15) via ext #14
        ext             v19.16b, v19.16b, v19.16b, #14
        ext             v20.16b, v20.16b, v20.16b, #14
        // j=0:
        stp             q23, q24, [x0]
        stp             q21, q22, [x5]
        add             x0,  x0,  x4
        add             x5,  x5,  x4
        vr16_2rows_16   14
        vr16_2rows_16   12
        vr16_2rows_16   10
        vr16_2rows_16   8
        vr16_2rows_16   6
        vr16_2rows_16   4
        vr16_2rows_16   2
        ret
endfunc

// ve[0..46] in (v16, v17, v18, v19, v20, v21) starting at v16.h[1]
// vo[0..46] in (v22, v23, v24, v25, v26, v27) starting at v22.h[1]
// Emit rows 2*j, 2*j+1 (j=1..7) AND 2*(j+8), 2*(j+8)+1 sharing middle exts!
.macro vr32_quad_16 off
        ext             v28.16b, v16.16b, v17.16b, #\off
        ext             v29.16b, v17.16b, v18.16b, #\off
        ext             v30.16b, v18.16b, v19.16b, #\off
        ext             v31.16b, v19.16b, v20.16b, #\off
        ext             v0.16b,  v20.16b, v21.16b, #\off
        stp             q29, q30, [x0]
        stp             q31, q0,  [x0, #32]
        stp             q28, q29, [x6]
        stp             q30, q31, [x6, #32]
        ext             v28.16b, v22.16b, v23.16b, #\off
        ext             v29.16b, v23.16b, v24.16b, #\off
        ext             v30.16b, v24.16b, v25.16b, #\off
        ext             v31.16b, v25.16b, v26.16b, #\off
        ext             v0.16b,  v26.16b, v27.16b, #\off
        stp             q29, q30, [x5]
        stp             q31, q0,  [x5, #32]
        stp             q28, q29, [x7]
        stp             q30, q31, [x7, #32]
        add             x0,  x0,  x4
        add             x5,  x5,  x4
        add             x6,  x6,  x4
        add             x7,  x7,  x4
.endm

function ff_vp9_ipred_vert_right_32x32_16_neon, export=1
        sub             x4,  x3,  #2
        ldp             q0,  q1,  [x2]
        ldp             q2,  q3,  [x2, #32]
        ldp             q4,  q5,  [x4]
        ldp             q6,  q7,  [x4, #32]
        ldrh            w8,  [x3, #62]
        fmov            s28, w8
        add             x5,  x0,  x1
        add             x6,  x0,  x1, lsl #4
        add             x7,  x6,  x1
        // 1. Left [1,2,1]: 30 halfwords across f0(v0,v1), f1(v1,v2), f2(v2,v3), f3(v3,v4)
        filter121_16    v29, v0,  v1,  v30, v31
        filter121_16    v0,  v1,  v2,  v30, v31
        filter121_16    v1,  v2,  v3,  v30, v31
        filter121_16    v2,  v3,  v4,  v30, v31
        // Deinterleave 30 halfwords: v29.h[1..7], v0.h[0..7], v1.h[0..7], v2.h[0..6]
        ext             v29.16b, v29.16b, v0.16b, #2
        ext             v0.16b,  v0.16b,  v1.16b, #2
        ext             v1.16b,  v1.16b,  v2.16b, #2
        ext             v3.16b,  v2.16b,  v2.16b, #2
        uzp1            v22.8h,  v29.8h,  v0.8h    // vo[0..7]
        uzp2            v16.8h,  v29.8h,  v0.8h    // ve[0..7]
        uzp1            v23.8h,  v1.8h,   v3.8h    // vo[8..14], x
        uzp2            v17.8h,  v1.8h,   v3.8h    // ve[8..14], x
        // Shift left 15 halfwords up by 1 lane so [0..14] sits at (v16.h[1..7], v17.h[0..7])!
        ext             v17.16b, v16.16b, v17.16b, #14
        ext             v16.16b, v16.16b, v16.16b, #14
        ext             v23.16b, v22.16b, v23.16b, #14
        ext             v22.16b, v22.16b, v22.16b, #14
        // 2. Top [1,1] -> ve[15..46] in v18..v21; Top [1,2,1] -> vo[15..46] in v24..v27
        ext             v29.16b, v4.16b, v5.16b,  #2
        ext             v30.16b, v4.16b, v5.16b,  #4
        urhadd          v18.8h,  v4.8h,  v29.8h
        uhadd           v0.8h,   v4.8h,  v30.8h
        urhadd          v0.8h,   v0.8h,  v29.8h
        ext             v29.16b, v5.16b, v6.16b,  #2
        ext             v30.16b, v5.16b, v6.16b,  #4
        urhadd          v19.8h,  v5.8h,  v29.8h
        uhadd           v1.8h,   v5.8h,  v30.8h
        urhadd          v1.8h,   v1.8h,  v29.8h
        ext             v29.16b, v6.16b, v7.16b,  #2
        ext             v30.16b, v6.16b, v7.16b,  #4
        urhadd          v20.8h,  v6.8h,  v29.8h
        uhadd           v3.8h,   v6.8h,  v30.8h
        urhadd          v3.8h,   v3.8h,  v29.8h
        ext             v29.16b, v7.16b, v28.16b, #2
        ext             v30.16b, v7.16b, v28.16b, #4
        urhadd          v21.8h,  v7.8h,  v29.8h
        uhadd           v31.8h,  v7.8h,  v30.8h
        urhadd          v31.8h,  v31.8h, v29.8h
        // vo[15] is v2.h[7], vo[16..46] in v0, v1, v3, v31[0..6]
        ext             v24.16b, v2.16b, v0.16b,  #14
        ext             v25.16b, v0.16b, v1.16b,  #14
        ext             v26.16b, v1.16b, v3.16b,  #14
        ext             v27.16b, v3.16b, v31.16b, #14
        lsl             x4,  x1,  #1
        // j=0 (rows 0, 1) and j=8 (rows 16, 17):
        stp             q18, q19, [x0]
        stp             q20, q21, [x0, #32]
        stp             q24, q25, [x5]
        stp             q26, q27, [x5, #32]
        stp             q17, q18, [x6]
        stp             q19, q20, [x6, #32]
        stp             q23, q24, [x7]
        stp             q25, q26, [x7, #32]
        add             x0,  x0,  x4
        add             x5,  x5,  x4
        add             x6,  x6,  x4
        add             x7,  x7,  x4
        vr32_quad_16    14
        vr32_quad_16    12
        vr32_quad_16    10
        vr32_quad_16    8
        vr32_quad_16    6
        vr32_quad_16    4
        vr32_quad_16    2
        ret
endfunc

// ============================================================================
// Horizontal-Down prediction (HOR_DOWN_PRED)
// ============================================================================

function ff_vp9_ipred_hor_down_4x4_16_neon, export=1
        sub             x4,  x3,  #2
        ldr             d0,  [x2]
        ld1             {v0.d}[1], [x4]
        add             x5,  x0,  x1, lsl #1
        ext             v1.16b, v0.16b, v0.16b, #2
        ext             v2.16b, v0.16b, v0.16b, #4
        urhadd          v3.4h,  v0.4h,  v1.4h
        uhadd           v4.8h,  v0.8h,  v2.8h
        urhadd          v4.8h,  v4.8h,  v1.8h
        zip1            v5.8h,  v3.8h,  v4.8h
        ext             v6.16b, v4.16b, v4.16b, #8
        ext             v7.16b,  v5.16b, v6.16b, #12
        ext             v16.16b, v5.16b, v6.16b, #8
        ext             v17.16b, v5.16b, v6.16b, #4
        str             d7,  [x0]
        str             d16, [x0, x1]
        str             d17, [x5]
        str             d5,  [x5, x1]
        ret
endfunc

function ff_vp9_ipred_hor_down_8x8_16_neon, export=1
        sub             x4,  x3,  #2
        ldr             q0,  [x2]
        ldr             q1,  [x4]
        add             x5,  x0,  x1, lsl #1
        add             x6,  x5,  x1, lsl #1
        add             x7,  x6,  x1, lsl #1
        ext             v2.16b,  v0.16b, v1.16b, #2
        ext             v3.16b,  v0.16b, v1.16b, #4
        ext             v16.16b, v1.16b, v1.16b, #2
        ext             v17.16b, v1.16b, v1.16b, #4
        urhadd          v4.8h,   v0.8h,  v2.8h
        uhadd           v5.8h,   v0.8h,  v3.8h
        uhadd           v18.8h,  v1.8h,  v17.8h
        urhadd          v5.8h,   v5.8h,  v2.8h
        urhadd          v18.8h,  v18.8h, v16.8h
        zip1            v6.8h,   v4.8h,  v5.8h
        zip2            v7.8h,   v4.8h,  v5.8h
        ext             v19.16b, v7.16b, v18.16b, #12
        ext             v20.16b, v7.16b, v18.16b, #8
        ext             v21.16b, v7.16b, v18.16b, #4
        ext             v22.16b, v6.16b, v7.16b,  #12
        ext             v23.16b, v6.16b, v7.16b,  #8
        ext             v24.16b, v6.16b, v7.16b,  #4
        str             q19, [x0]
        str             q20, [x0, x1]
        str             q21, [x5]
        str             q7,  [x5, x1]
        str             q22, [x6]
        str             q23, [x6, x1]
        str             q24, [x7]
        str             q6,  [x7, x1]
        ret
endfunc

.macro hd16_quad_16 off
.if \off == 0
        stp             q7,  q16, [x0]
        stp             q6,  q7,  [x5]
        stp             q5,  q6,  [x6]
        stp             q4,  q5,  [x7]
.else
        ext             v26.16b, v16.16b, v17.16b, #\off
        ext             v27.16b, v7.16b,  v16.16b, #\off
        ext             v28.16b, v6.16b,  v7.16b,  #\off
        ext             v29.16b, v5.16b,  v6.16b,  #\off
        ext             v30.16b, v4.16b,  v5.16b,  #\off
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

function ff_vp9_ipred_hor_down_16x16_16_neon, export=1
        sub             x4,  x3,  #2
        ldp             q0,  q1,  [x2]
        ldp             q2,  q3,  [x4]
        add             x5,  x0,  x1, lsl #2
        add             x6,  x5,  x1, lsl #2
        add             x7,  x6,  x1, lsl #2
        ext             v18.16b, v0.16b, v1.16b, #2
        ext             v19.16b, v0.16b, v1.16b, #4
        ext             v20.16b, v1.16b, v2.16b, #2
        ext             v21.16b, v1.16b, v2.16b, #4
        urhadd          v22.8h,  v0.8h,  v18.8h
        uhadd           v23.8h,  v0.8h,  v19.8h
        urhadd          v24.8h,  v1.8h,  v20.8h
        uhadd           v25.8h,  v1.8h,  v21.8h
        urhadd          v23.8h,  v23.8h, v18.8h
        urhadd          v25.8h,  v25.8h, v20.8h
        zip1            v4.8h,   v22.8h, v23.8h
        zip2            v5.8h,   v22.8h, v23.8h
        zip1            v6.8h,   v24.8h, v25.8h
        zip2            v7.8h,   v24.8h, v25.8h
        filter121_16    v16, v2,  v3,  v18, v19
        filter121_16    v17, v3,  v3,  v20, v21
        hd16_quad_16    12
        hd16_quad_16    8
        hd16_quad_16    4
        hd16_quad_16    0
        ret
endfunc

// Helper for hor_down_32x32_16: 12 vectors v16..v27 hold v[0..93] (96 halfwords)
// Emit 1 row starting at vector (r0, r1, r2, r3, r4) shifted by #off bytes
.macro hd32_row_16 r0, r1, r2, r3, r4, off
.if \off == 0
        stp             q\r0, q\r1, [x0]
        stp             q\r2, q\r3, [x0, #32]
.else
        ext             v28.16b, v\r0\().16b, v\r1\().16b, #\off
        ext             v29.16b, v\r1\().16b, v\r2\().16b, #\off
        ext             v30.16b, v\r2\().16b, v\r3\().16b, #\off
        ext             v31.16b, v\r3\().16b, v\r4\().16b, #\off
        stp             q28, q29, [x0]
        stp             q30, q31, [x0, #32]
.endif
        add             x0,  x0,  x1
.endm

.macro hd32_4rows_16 r0, r1, r2, r3, r4
        hd32_row_16     \r0, \r1, \r2, \r3, \r4, 12
        hd32_row_16     \r0, \r1, \r2, \r3, \r4, 8
        hd32_row_16     \r0, \r1, \r2, \r3, \r4, 4
        hd32_row_16     \r0, \r1, \r2, \r3, \r4, 0
.endm

function ff_vp9_ipred_hor_down_32x32_16_neon, export=1
        sub             x4,  x3,  #2
        ldp             q0,  q1,  [x2]
        ldp             q2,  q3,  [x2, #32]
        ldp             q4,  q5,  [x4]
        ldp             q6,  q7,  [x4, #32]
        // Left zip pairs -> v16..v23 (64 halfwords)
        ext             v28.16b, v0.16b, v1.16b, #2
        ext             v29.16b, v0.16b, v1.16b, #4
        urhadd          v30.8h,  v0.8h,  v28.8h
        uhadd           v31.8h,  v0.8h,  v29.8h
        urhadd          v31.8h,  v31.8h, v28.8h
        zip1            v16.8h,  v30.8h, v31.8h
        zip2            v17.8h,  v30.8h, v31.8h
        ext             v28.16b, v1.16b, v2.16b, #2
        ext             v29.16b, v1.16b, v2.16b, #4
        urhadd          v30.8h,  v1.8h,  v28.8h
        uhadd           v31.8h,  v1.8h,  v29.8h
        urhadd          v31.8h,  v31.8h, v28.8h
        zip1            v18.8h,  v30.8h, v31.8h
        zip2            v19.8h,  v30.8h, v31.8h
        ext             v28.16b, v2.16b, v3.16b, #2
        ext             v29.16b, v2.16b, v3.16b, #4
        urhadd          v30.8h,  v2.8h,  v28.8h
        uhadd           v31.8h,  v2.8h,  v29.8h
        urhadd          v31.8h,  v31.8h, v28.8h
        zip1            v20.8h,  v30.8h, v31.8h
        zip2            v21.8h,  v30.8h, v31.8h
        ext             v28.16b, v3.16b, v4.16b, #2
        ext             v29.16b, v3.16b, v4.16b, #4
        urhadd          v30.8h,  v3.8h,  v28.8h
        uhadd           v31.8h,  v3.8h,  v29.8h
        urhadd          v31.8h,  v31.8h, v28.8h
        zip1            v22.8h,  v30.8h, v31.8h
        zip2            v23.8h,  v30.8h, v31.8h
        // Top [1,2,1] -> v24..v27 (30 halfwords: v[64..93])
        filter121_16    v24, v4,  v5,  v28, v29
        filter121_16    v25, v5,  v6,  v30, v31
        filter121_16    v26, v6,  v7,  v28, v29
        filter121_16    v27, v7,  v7,  v30, v31
        // Row j=0 starts at v[62] = v23.h[6] (byte offset 12)
        hd32_4rows_16   23, 24, 25, 26, 27
        hd32_4rows_16   22, 23, 24, 25, 26
        hd32_4rows_16   21, 22, 23, 24, 25
        hd32_4rows_16   20, 21, 22, 23, 24
        hd32_4rows_16   19, 20, 21, 22, 23
        hd32_4rows_16   18, 19, 20, 21, 22
        hd32_4rows_16   17, 18, 19, 20, 21
        hd32_4rows_16   16, 17, 18, 19, 20
        ret
endfunc

// ============================================================================
// Horizontal-Up prediction (HOR_UP_PRED)
// ============================================================================

function ff_vp9_ipred_hor_up_4x4_16_neon, export=1
        ldr             d0,  [x2]
        add             x5,  x0,  x1, lsl #1
        dup             v1.8h, v0.h[3]
        ext             v2.8b, v0.8b, v1.8b, #2
        ext             v3.8b, v0.8b, v1.8b, #4
        urhadd          v4.4h, v0.4h, v2.4h
        uhadd           v5.4h, v0.4h, v3.4h
        urhadd          v5.4h, v5.4h, v2.4h
        zip1            v6.8h, v4.8h, v5.8h
        ext             v7.16b,  v6.16b, v1.16b, #4
        ext             v16.16b, v6.16b, v1.16b, #8
        str             d6,  [x0]
        str             d7,  [x0, x1]
        str             d16, [x5]
        str             d1,  [x5, x1]
        ret
endfunc

function ff_vp9_ipred_hor_up_8x8_16_neon, export=1
        ldr             q0,  [x2]
        add             x5,  x0,  x1, lsl #1
        add             x6,  x5,  x1, lsl #1
        add             x7,  x6,  x1, lsl #1
        dup             v1.8h, v0.h[7]
        ext             v2.16b, v0.16b, v1.16b, #2
        ext             v3.16b, v0.16b, v1.16b, #4
        urhadd          v4.8h,  v0.8h,  v2.8h
        uhadd           v5.8h,  v0.8h,  v3.8h
        urhadd          v5.8h,  v5.8h,  v2.8h
        zip1            v6.8h,  v4.8h,  v5.8h
        zip2            v7.8h,  v4.8h,  v5.8h
        ext             v16.16b, v6.16b, v7.16b, #4
        ext             v17.16b, v6.16b, v7.16b, #8
        ext             v18.16b, v6.16b, v7.16b, #12
        ext             v19.16b, v7.16b, v1.16b, #4
        ext             v20.16b, v7.16b, v1.16b, #8
        str             q6,  [x0]
        str             q16, [x0, x1]
        str             q17, [x5]
        str             q18, [x5, x1]
        str             q7,  [x6]
        str             q19, [x6, x1]
        str             q20, [x7]
        str             q1,  [x7, x1]
        ret
endfunc

.macro hu16_quad_16 off
.if \off == 0
        stp             q4,  q5,  [x0]
        stp             q5,  q6,  [x5]
        stp             q6,  q7,  [x6]
        stp             q7,  q2,  [x7]
.elseif \off == 12
        ext             v26.16b, v4.16b, v5.16b, #12
        ext             v27.16b, v5.16b, v6.16b, #12
        ext             v28.16b, v6.16b, v7.16b, #12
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

function ff_vp9_ipred_hor_up_16x16_16_neon, export=1
        ldp             q0,  q1,  [x2]
        add             x5,  x0,  x1, lsl #2
        add             x6,  x5,  x1, lsl #2
        add             x7,  x6,  x1, lsl #2
        dup             v2.8h, v1.h[7]
        ext             v18.16b, v0.16b, v1.16b, #2
        ext             v19.16b, v0.16b, v1.16b, #4
        ext             v20.16b, v1.16b, v2.16b, #2
        ext             v21.16b, v1.16b, v2.16b, #4
        urhadd          v22.8h,  v0.8h,  v18.8h
        uhadd           v23.8h,  v0.8h,  v19.8h
        urhadd          v24.8h,  v1.8h,  v20.8h
        uhadd           v25.8h,  v1.8h,  v21.8h
        urhadd          v23.8h,  v23.8h, v18.8h
        urhadd          v25.8h,  v25.8h, v20.8h
        zip1            v4.8h,   v22.8h, v23.8h
        zip2            v5.8h,   v22.8h, v23.8h
        zip1            v6.8h,   v24.8h, v25.8h
        zip2            v7.8h,   v24.8h, v25.8h
        hu16_quad_16    0
        hu16_quad_16    4
        hu16_quad_16    8
        hu16_quad_16    12
        ret
endfunc

// hor_up_32x32_16: v[0..63] in v16..v23, pad in v24
.macro hu32_row_16 r0, r1, r2, r3, r4, off
.if \off == 0
        stp             q\r0, q\r1, [x0]
        stp             q\r2, q\r3, [x0, #32]
.else
        ext             v28.16b, v\r0\().16b, v\r1\().16b, #\off
        ext             v29.16b, v\r1\().16b, v\r2\().16b, #\off
        ext             v30.16b, v\r2\().16b, v\r3\().16b, #\off
        ext             v31.16b, v\r3\().16b, v\r4\().16b, #\off
        stp             q28, q29, [x0]
        stp             q30, q31, [x0, #32]
.endif
        add             x0,  x0,  x1
.endm

.macro hu32_4rows_16 r0, r1, r2, r3, r4
        hu32_row_16     \r0, \r1, \r2, \r3, \r4, 0
        hu32_row_16     \r0, \r1, \r2, \r3, \r4, 4
        hu32_row_16     \r0, \r1, \r2, \r3, \r4, 8
        hu32_row_16     \r0, \r1, \r2, \r3, \r4, 12
.endm

function ff_vp9_ipred_hor_up_32x32_16_neon, export=1
        ldp             q0,  q1,  [x2]
        ldp             q2,  q3,  [x2, #32]
        dup             v24.8h, v3.h[7]
        ext             v28.16b, v0.16b, v1.16b,  #2
        ext             v29.16b, v0.16b, v1.16b,  #4
        urhadd          v30.8h,  v0.8h,  v28.8h
        uhadd           v31.8h,  v0.8h,  v29.8h
        urhadd          v31.8h,  v31.8h, v28.8h
        zip1            v16.8h,  v30.8h, v31.8h
        zip2            v17.8h,  v30.8h, v31.8h
        ext             v28.16b, v1.16b, v2.16b,  #2
        ext             v29.16b, v1.16b, v2.16b,  #4
        urhadd          v30.8h,  v1.8h,  v28.8h
        uhadd           v31.8h,  v1.8h,  v29.8h
        urhadd          v31.8h,  v31.8h, v28.8h
        zip1            v18.8h,  v30.8h, v31.8h
        zip2            v19.8h,  v30.8h, v31.8h
        ext             v28.16b, v2.16b, v3.16b,  #2
        ext             v29.16b, v2.16b, v3.16b,  #4
        urhadd          v30.8h,  v2.8h,  v28.8h
        uhadd           v31.8h,  v2.8h,  v29.8h
        urhadd          v31.8h,  v31.8h, v28.8h
        zip1            v20.8h,  v30.8h, v31.8h
        zip2            v21.8h,  v30.8h, v31.8h
        ext             v28.16b, v3.16b, v24.16b, #2
        ext             v29.16b, v3.16b, v24.16b, #4
        urhadd          v30.8h,  v3.8h,  v28.8h
        uhadd           v31.8h,  v3.8h,  v29.8h
        urhadd          v31.8h,  v31.8h, v28.8h
        zip1            v22.8h,  v30.8h, v31.8h
        zip2            v23.8h,  v30.8h, v31.8h
        hu32_4rows_16   16, 17, 18, 19, 20
        hu32_4rows_16   17, 18, 19, 20, 21
        hu32_4rows_16   18, 19, 20, 21, 22
        hu32_4rows_16   19, 20, 21, 22, 23
        hu32_4rows_16   20, 21, 22, 23, 24
        hu32_4rows_16   21, 22, 23, 24, 24
        hu32_4rows_16   22, 23, 24, 24, 24
        // Last 4 rows: j=28..31 (v23[0..7]=v[56..63] with v[62..63]=l31)
        hu32_row_16     23, 24, 24, 24, 24, 0
        hu32_row_16     23, 24, 24, 24, 24, 4
        hu32_row_16     23, 24, 24, 24, 24, 8
        stp             q24, q24, [x0]
        stp             q24, q24, [x0, #32]
        ret
endfunc
