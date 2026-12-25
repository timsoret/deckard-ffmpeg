/*
 * ARM NEON optimised Float DSP functions
 * Copyright (c) 2008 Mans Rullgard <mans@mansr.com>
 * Copyright (c) 2014 Janne Grunau <janne-libav@jannau.net>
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

#include "config.h"
#include "asm.S"

const rev4_idx, align=4
        .byte 12, 13, 14, 15,  8,  9, 10, 11,  4,  5,  6,  7,  0,  1,  2,  3
endconst

function ff_vector_fmul_neon, export=1
1:      subs            w3,  w3,  #16
        ld1             {v0.4s, v1.4s}, [x1], #32
        ld1             {v2.4s, v3.4s}, [x1], #32
        ld1             {v4.4s, v5.4s}, [x2], #32
        ld1             {v6.4s, v7.4s}, [x2], #32
        fmul            v16.4s, v0.4s,  v4.4s
        fmul            v17.4s, v1.4s,  v5.4s
        fmul            v18.4s, v2.4s,  v6.4s
        fmul            v19.4s, v3.4s,  v7.4s
        st1             {v16.4s, v17.4s}, [x0], #32
        st1             {v18.4s, v19.4s}, [x0], #32
        b.ne            1b
        ret
endfunc

function ff_vector_fmac_scalar_neon, export=1
        dup             v1.4s, v0.s[0]
        add             x0, x0, #32
        add             x1, x1, #32
1:      ldp             q16, q17, [x0, #-32]
        ldp             q18, q19, [x0]
        ldp             q4,  q5,  [x1, #-32]
        ldp             q6,  q7,  [x1], #64
        subs            w2,  w2,  #16
        fmla            v16.4s, v4.4s, v1.4s
        fmla            v17.4s, v5.4s, v1.4s
        fmla            v18.4s, v6.4s, v1.4s
        fmla            v19.4s, v7.4s, v1.4s
        stp             q16, q17, [x0, #-32]
        stp             q18, q19, [x0], #64
        b.ne            1b
        ret
endfunc

function ff_vector_fmul_scalar_neon, export=1
        mov             w4,  #15
        bics            w3,  w2,  w4
        dup             v16.4s, v0.s[0]
        b.eq            3f
        ld1             {v0.4s, v1.4s}, [x1], #32
1:      subs            w3,  w3,  #16
        fmul            v0.4s,  v0.4s,  v16.4s
        ld1             {v2.4s, v3.4s}, [x1], #32
        fmul            v1.4s,  v1.4s,  v16.4s
        fmul            v2.4s,  v2.4s,  v16.4s
        st1             {v0.4s, v1.4s}, [x0], #32
        fmul            v3.4s,  v3.4s,  v16.4s
        b.eq            2f
        ld1             {v0.4s, v1.4s}, [x1], #32
        st1             {v2.4s, v3.4s}, [x0], #32
        b               1b
2:      ands            w2,  w2,  #15
        st1             {v2.4s, v3.4s}, [x0], #32
        b.eq            4f
3:      ld1             {v0.4s}, [x1], #16
        fmul            v0.4s,  v0.4s,  v16.4s
        st1             {v0.4s}, [x0], #16
        subs            w2,  w2,  #4
        b.gt            3b
4:      ret
endfunc

function ff_vector_dmul_scalar_neon, export=1
        dup             v16.2d, v0.d[0]
        ld1             {v0.2d, v1.2d}, [x1], #32
1:      subs            w2,  w2,  #8
        fmul            v0.2d,  v0.2d,  v16.2d
        ld1             {v2.2d, v3.2d}, [x1], #32
        fmul            v1.2d,  v1.2d,  v16.2d
        fmul            v2.2d,  v2.2d,  v16.2d
        st1             {v0.2d, v1.2d}, [x0], #32
        fmul            v3.2d,  v3.2d,  v16.2d
        ld1             {v0.2d, v1.2d}, [x1], #32
        st1             {v2.2d, v3.2d}, [x0], #32
        b.gt            1b
        ret
endfunc

.macro fmul_win8 fwd_off, bwd_off
        ldp             q0, q1, [x1, #\fwd_off]
        ldp             q2, q3, [x3, #\fwd_off]
        ldp             q4, q5, [x2, #\bwd_off]
        ldp             q6, q7, [x6, #\bwd_off]
        tbl             v16.16b, {v5.16b}, v31.16b
        tbl             v17.16b, {v4.16b}, v31.16b
        tbl             v18.16b, {v7.16b}, v31.16b
        tbl             v19.16b, {v6.16b}, v31.16b
        fmul            v20.4s,  v0.4s,    v18.4s
        fmul            v21.4s,  v1.4s,    v19.4s
        fmul            v22.4s,  v0.4s,    v2.4s
        fmul            v23.4s,  v1.4s,    v3.4s
        fmls            v20.4s,  v16.4s,   v2.4s
        fmls            v21.4s,  v17.4s,   v3.4s
        tbl             v24.16b, {v22.16b}, v31.16b
        tbl             v25.16b, {v23.16b}, v31.16b
        fmla            v24.4s,  v5.4s,    v7.4s
        fmla            v25.4s,  v4.4s,    v6.4s
        stp             q20, q21, [x0, #\fwd_off]
        stp             q25, q24, [x5, #\bwd_off]
.endm

function ff_vector_fmul_window_neon, export=1
        sxtw            x4, w4                  // len (multiple of 4)
        movrel          x7, rev4_idx
        ldr             q31, [x7]
        add             x5, x0, x4, lsl #3      // dst  + 2 * len
        add             x6, x3, x4, lsl #3      // win  + 2 * len
        add             x2, x2, x4, lsl #2      // src1 + len
        subs            x4, x4, #16
        b.lt            2f
1:      fmul_win8        0, -32
        fmul_win8       32, -64
        add             x0, x0, #64
        add             x1, x1, #64
        add             x3, x3, #64
        sub             x2, x2, #64
        sub             x5, x5, #64
        sub             x6, x6, #64
        subs            x4, x4, #16
        b.ge            1b
2:      tbz             w4, #3, 3f
        fmul_win8        0, -32
        add             x0, x0, #32
        add             x1, x1, #32
        add             x3, x3, #32
        sub             x2, x2, #32
        sub             x5, x5, #32
        sub             x6, x6, #32
3:      tbz             w4, #2, 4f
        ldr             q0, [x1]
        ldr             q2, [x3]
        ldr             q4, [x2, #-16]
        ldr             q6, [x6, #-16]
        tbl             v16.16b, {v4.16b}, v31.16b
        tbl             v18.16b, {v6.16b}, v31.16b
        fmul            v20.4s,  v0.4s,    v18.4s
        fmul            v22.4s,  v0.4s,    v2.4s
        fmls            v20.4s,  v16.4s,   v2.4s
        tbl             v24.16b, {v22.16b}, v31.16b
        fmla            v24.4s,  v4.4s,    v6.4s
        str             q20, [x0]
        str             q24, [x5, #-16]
4:      ret
endfunc

function ff_vector_fmul_add_neon, export=1
        add             x0, x0, #32
        add             x1, x1, #32
        add             x2, x2, #32
        add             x3, x3, #32
1:      ldp             q0,  q1,  [x1, #-32]
        ldp             q2,  q3,  [x1], #64
        ldp             q4,  q5,  [x2, #-32]
        ldp             q6,  q7,  [x2], #64
        ldp             q16, q17, [x3, #-32]
        ldp             q18, q19, [x3], #64
        subs            w4,  w4,  #16
        fmla            v16.4s, v0.4s, v4.4s
        fmla            v17.4s, v1.4s, v5.4s
        fmla            v18.4s, v2.4s, v6.4s
        fmla            v19.4s, v3.4s, v7.4s
        stp             q16, q17, [x0, #-32]
        stp             q18, q19, [x0], #64
        b.ne            1b
        ret
endfunc

function ff_vector_fmul_reverse_neon, export=1
        sxtw            x3,  w3
        add             x2,  x2,  x3,  lsl #2
        sub             x2,  x2,  #32
        mov             x4, #-32
        ld1             {v2.4s, v3.4s},  [x2], x4
        ld1             {v0.4s, v1.4s},  [x1], #32
1:      subs            x3,  x3,  #8
        rev64           v3.4s,  v3.4s
        rev64           v2.4s,  v2.4s
        ext             v3.16b, v3.16b, v3.16b,  #8
        ext             v2.16b, v2.16b, v2.16b,  #8
        fmul            v16.4s, v0.4s,  v3.4s
        fmul            v17.4s, v1.4s,  v2.4s
        b.eq            2f
        ld1             {v2.4s, v3.4s},  [x2], x4
        ld1             {v0.4s, v1.4s},  [x1], #32
        st1             {v16.4s, v17.4s},  [x0], #32
        b               1b
2:      st1             {v16.4s, v17.4s},  [x0], #32
        ret
endfunc

function ff_butterflies_float_neon, export=1
        subs            w2,  w2,  #8
        b.lt            2f
1:      ldp             q0,  q1,  [x0]
        ldp             q2,  q3,  [x1]
        subs            w2,  w2,  #8
        fadd            v4.4s,   v0.4s,  v2.4s
        fadd            v5.4s,   v1.4s,  v3.4s
        fsub            v0.4s,   v0.4s,  v2.4s
        fsub            v1.4s,   v1.4s,  v3.4s
        st1             {v4.4s,  v5.4s}, [x0], #32
        st1             {v0.4s,  v1.4s}, [x1], #32
        b.ge            1b
2:      tbz             w2,  #2,  3f
        ld1             {v0.4s}, [x0]
        ld1             {v1.4s}, [x1]
        fsub            v2.4s,   v0.4s,  v1.4s
        fadd            v3.4s,   v0.4s,  v1.4s
        st1             {v2.4s}, [x1]
        st1             {v3.4s}, [x0]
3:      ret
endfunc

function ff_scalarproduct_float_neon, export=1
        // 16 elements per iteration; w3 = len / 16.
        lsr             w3, w2, #4
        movi            v2.4s, #0
        movi            v3.4s, #0
        movi            v4.4s, #0
        movi            v5.4s, #0
        cbz             w3, 2f
1:      ld1             {v16.4s, v17.4s}, [x0], #32
        ld1             {v20.4s, v21.4s}, [x1], #32
        ld1             {v18.4s, v19.4s}, [x0], #32
        ld1             {v22.4s, v23.4s}, [x1], #32
        subs            w3, w3, #1
        fmla            v2.4s, v16.4s, v20.4s
        fmla            v3.4s, v17.4s, v21.4s
        fmla            v4.4s, v18.4s, v22.4s
        fmla            v5.4s, v19.4s, v23.4s
        b.ne            1b
2:      // len is a multiple of 4
        and             w2, w2, #12
        cbz             w2, 4f
3:      ld1             {v0.4s}, [x0], #16
        ld1             {v1.4s}, [x1], #16
        subs            w2, w2, #4
        fmla            v2.4s, v0.4s, v1.4s
        b.ne            3b
4:      fadd            v2.4s, v2.4s, v3.4s
        fadd            v4.4s, v4.4s, v5.4s
        fadd            v2.4s, v2.4s, v4.4s
        faddp           v0.4s, v2.4s, v2.4s
        faddp           s0, v0.2s
        ret
endfunc

function ff_scalarproduct_double_neon, export=1
        // len is a multiple of 16; 8 accumulators (16 doubles = 128B per iter)
        movi            v0.2d, #0
        movi            v1.2d, #0
        movi            v2.2d, #0
        movi            v3.2d, #0
        movi            v4.2d, #0
        movi            v5.2d, #0
        movi            v6.2d, #0
        movi            v7.2d, #0
        cbz             x2, 2f
1:      ldp             q16, q17, [x0]
        ldp             q20, q21, [x1]
        ldp             q18, q19, [x0, #32]
        ldp             q22, q23, [x1, #32]
        fmla            v0.2d, v16.2d, v20.2d
        fmla            v1.2d, v17.2d, v21.2d
        fmla            v2.2d, v18.2d, v22.2d
        fmla            v3.2d, v19.2d, v23.2d
        ldp             q24, q25, [x0, #64]
        ldp             q28, q29, [x1, #64]
        ldp             q26, q27, [x0, #96]
        ldp             q30, q31, [x1, #96]
        add             x0, x0, #128
        add             x1, x1, #128
        subs            x2, x2, #16
        fmla            v4.2d, v24.2d, v28.2d
        fmla            v5.2d, v25.2d, v29.2d
        fmla            v6.2d, v26.2d, v30.2d
        fmla            v7.2d, v27.2d, v31.2d
        b.ne            1b
2:      fadd            v0.2d, v0.2d, v1.2d
        fadd            v2.2d, v2.2d, v3.2d
        fadd            v4.2d, v4.2d, v5.2d
        fadd            v6.2d, v6.2d, v7.2d
        fadd            v0.2d, v0.2d, v2.2d
        fadd            v4.2d, v4.2d, v6.2d
        fadd            v0.2d, v0.2d, v4.2d
        faddp           d0, v0.2d
        ret
endfunc
