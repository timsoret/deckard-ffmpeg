/*
 * ARM NEON optimised IDCT functions for HEVC decoding
 * Copyright (c) 2014 Seppo Tomperi <seppo.tomperi@vtt.fi>
 * Copyright (c) 2017 Alexandra Hájková
 *
 * Ported from arm/hevcdsp_idct_neon.S by
 * Copyright (c) 2020 Reimar Döffinger
 * Copyright (c) 2023 J. Dekker <jdek@itanimul.li>
 * Copyright (c) 2023 xu fulong <839789740@qq.com>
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
#include "neon.S"

const trans, align=4
        .short          64, 83, 64, 36
        .short          89, 75, 50, 18
        .short          90, 87, 80, 70
        .short          57, 43, 25, 9
        .short          90, 90, 88, 85
        .short          82, 78, 73, 67
        .short          61, 54, 46, 38
        .short          31, 22, 13, 4
endconst

function ff_hevc_add_residual_4x4_8_neon, export=1
        ld1             {v0.8h-v1.8h}, [x1]
        ld1             {v2.s}[0], [x0], x2
        ld1             {v2.s}[1], [x0], x2
        ld1             {v2.s}[2], [x0], x2
        ld1             {v2.s}[3], [x0], x2
        sub             x0, x0, x2, lsl #2
        uxtl            v6.8h,  v2.8b
        uxtl2           v7.8h,  v2.16b
        sqadd           v0.8h,  v0.8h, v6.8h
        sqadd           v1.8h,  v1.8h, v7.8h
        sqxtun          v0.8b,  v0.8h
        sqxtun2         v0.16b, v1.8h
        st1             {v0.s}[0], [x0], x2
        st1             {v0.s}[1], [x0], x2
        st1             {v0.s}[2], [x0], x2
        st1             {v0.s}[3], [x0], x2
        ret
endfunc

function ff_hevc_add_residual_8x8_8_neon, export=1
        add             x12, x0, x2
        add             x2, x2, x2
        mov             x3, #8
1:      subs            x3, x3, #2
        ld1             {v2.d}[0], [x0]
        ld1             {v2.d}[1], [x12]
        uxtl            v3.8h,  v2.8b
        ld1             {v0.8h-v1.8h}, [x1], #32
        uxtl2           v2.8h,  v2.16b
        sqadd           v0.8h,  v0.8h, v3.8h
        sqadd           v1.8h,  v1.8h, v2.8h
        sqxtun          v0.8b,  v0.8h
        sqxtun2         v0.16b, v1.8h
        st1             {v0.d}[0], [x0],  x2
        st1             {v0.d}[1], [x12], x2
        bne             1b
        ret
endfunc

function ff_hevc_add_residual_16x16_8_neon, export=1
        mov             x3,  #16
        add             x12, x0, x2
        add             x2,  x2, x2
1:      subs            x3,  x3, #2
        ld1             {v16.16b},     [x0]
        ld1             {v0.8h-v3.8h}, [x1], #64
        ld1             {v19.16b},    [x12]
        uxtl            v17.8h, v16.8b
        uxtl2           v18.8h, v16.16b
        uxtl            v20.8h, v19.8b
        uxtl2           v21.8h, v19.16b
        sqadd           v0.8h,  v0.8h, v17.8h
        sqadd           v1.8h,  v1.8h, v18.8h
        sqadd           v2.8h,  v2.8h, v20.8h
        sqadd           v3.8h,  v3.8h, v21.8h
        sqxtun          v0.8b,  v0.8h
        sqxtun2         v0.16b,  v1.8h
        sqxtun          v1.8b,  v2.8h
        sqxtun2         v1.16b,  v3.8h
        st1             {v0.16b},     [x0], x2
        st1             {v1.16b},    [x12], x2
        bne             1b
        ret
endfunc

function ff_hevc_add_residual_32x32_8_neon, export=1
        add             x12,  x0, x2
        add             x2,  x2, x2
        mov             x3,  #32
1:      subs            x3,  x3, #2
        ld1             {v20.16b, v21.16b}, [x0]
        uxtl            v16.8h,  v20.8b
        uxtl2           v17.8h,  v20.16b
        ld1             {v22.16b, v23.16b}, [x12]
        uxtl            v18.8h,  v21.8b
        uxtl2           v19.8h,  v21.16b
        uxtl            v20.8h,  v22.8b
        ld1             {v0.8h-v3.8h}, [x1], #64
        ld1             {v4.8h-v7.8h}, [x1], #64
        uxtl2           v21.8h,  v22.16b
        uxtl            v22.8h,  v23.8b
        uxtl2           v23.8h,  v23.16b
        sqadd           v0.8h,   v0.8h,   v16.8h
        sqadd           v1.8h,   v1.8h,   v17.8h
        sqadd           v2.8h,   v2.8h,   v18.8h
        sqadd           v3.8h,   v3.8h,   v19.8h
        sqadd           v4.8h,   v4.8h,   v20.8h
        sqadd           v5.8h,   v5.8h,   v21.8h
        sqadd           v6.8h,   v6.8h,   v22.8h
        sqadd           v7.8h,   v7.8h,   v23.8h
        sqxtun          v0.8b,   v0.8h
        sqxtun2         v0.16b,  v1.8h
        sqxtun          v1.8b,   v2.8h
        sqxtun2         v1.16b,  v3.8h
        sqxtun          v2.8b,   v4.8h
        sqxtun2         v2.16b,  v5.8h
        st1             {v0.16b, v1.16b}, [x0],  x2
        sqxtun          v3.8b,   v6.8h
        sqxtun2         v3.16b,  v7.8h
        st1             {v2.16b, v3.16b}, [x12], x2
        bne             1b
        ret
endfunc

.macro add_res bitdepth
function ff_hevc_add_residual_4x4_\bitdepth\()_neon, export=1
        mvni            v21.8h, #((0xFF << (\bitdepth - 8)) & 0xFF), lsl #8
        b               hevc_add_residual_4x4_16_neon
endfunc
function ff_hevc_add_residual_8x8_\bitdepth\()_neon, export=1
        mvni            v21.8h, #((0xFF << (\bitdepth - 8)) & 0xFF), lsl #8
        b               hevc_add_residual_8x8_16_neon
endfunc
function ff_hevc_add_residual_16x16_\bitdepth\()_neon, export=1
        mvni            v21.8h, #((0xFF << (\bitdepth - 8)) & 0xFF), lsl #8
        b               hevc_add_residual_16x16_16_neon
endfunc
function ff_hevc_add_residual_32x32_\bitdepth\()_neon, export=1
        mvni            v21.8h, #((0xFF << (\bitdepth - 8)) & 0xFF), lsl #8
        b               hevc_add_residual_32x32_16_neon
endfunc
.endm

add_res 10
add_res 12

function hevc_add_residual_4x4_16_neon, export=0
        mov             x12,  x0
        ld1             {v0.8h-v1.8h}, [x1]
        ld1             {v2.d}[0], [x12], x2
        ld1             {v2.d}[1], [x12], x2
        ld1             {v3.d}[0], [x12], x2
        sqadd           v0.8h, v0.8h, v2.8h
        ld1             {v3.d}[1], [x12], x2
        movi            v4.8h, #0
        sqadd           v1.8h, v1.8h, v3.8h
        clip            v4.8h, v21.8h, v0.8h, v1.8h
        st1             {v0.d}[0], [x0],  x2
        st1             {v0.d}[1], [x0],  x2
        st1             {v1.d}[0], [x0],  x2
        st1             {v1.d}[1], [x0],  x2
        ret
endfunc

function hevc_add_residual_8x8_16_neon, export=0
        add             x12, x0, x2
        add             x2,  x2, x2
        mov             x3,  #8
        movi            v4.8h, #0
1:      subs            x3,  x3, #2
        ld1             {v0.8h-v1.8h}, [x1], #32
        ld1             {v2.8h}, [x0]
        sqadd           v0.8h, v0.8h, v2.8h
        ld1             {v3.8h}, [x12]
        sqadd           v1.8h, v1.8h, v3.8h
        clip            v4.8h, v21.8h, v0.8h, v1.8h
        st1             {v0.8h}, [x0],  x2
        st1             {v1.8h}, [x12], x2
        bne             1b
        ret
endfunc

function hevc_add_residual_16x16_16_neon, export=0
        mov             x3,  #16
        movi            v20.8h, #0
        add             x12,  x0, x2
        add             x2,  x2, x2
1:      subs            x3,  x3, #2
        ld1             {v16.8h-v17.8h}, [x0]
        ld1             {v0.8h-v3.8h},   [x1], #64
        sqadd           v0.8h, v0.8h, v16.8h
        ld1             {v18.8h-v19.8h}, [x12]
        sqadd           v1.8h, v1.8h, v17.8h
        sqadd           v2.8h, v2.8h, v18.8h
        sqadd           v3.8h, v3.8h, v19.8h
        clip            v20.8h, v21.8h, v0.8h, v1.8h, v2.8h, v3.8h
        st1             {v0.8h-v1.8h}, [x0],  x2
        st1             {v2.8h-v3.8h}, [x12], x2
        bne             1b
        ret
endfunc

function hevc_add_residual_32x32_16_neon, export=0
        mov             x3, #32
        movi            v20.8h, #0
1:      subs            x3, x3, #1
        ld1             {v0.8h -v3.8h},  [x1], #64
        ld1             {v16.8h-v19.8h}, [x0]
        sqadd           v0.8h, v0.8h, v16.8h
        sqadd           v1.8h, v1.8h, v17.8h
        sqadd           v2.8h, v2.8h, v18.8h
        sqadd           v3.8h, v3.8h, v19.8h
        clip            v20.8h, v21.8h, v0.8h, v1.8h, v2.8h, v3.8h
        st1             {v0.8h-v3.8h}, [x0], x2
        bne             1b
        ret
endfunc


.macro tr_4x4 in0, in1, in2, in3, out0, out1, out2, out3, shift
        saddl           v20.4s, \in0, \in2
        ssubl           v21.4s, \in0, \in2
        smull           v22.4s, \in1, v4.h[1]
        smull           v23.4s, \in1, v4.h[3]
        shl             v20.4s, v20.4s, #6
        shl             v21.4s, v21.4s, #6
        smlal           v22.4s, \in3, v4.h[3]
        smlsl           v23.4s, \in3, v4.h[1]

        add             v24.4s, v20.4s, v22.4s
        sub             v20.4s, v20.4s, v22.4s
        add             v22.4s, v21.4s, v23.4s
        sub             v21.4s, v21.4s, v23.4s
        sqrshrn         \out0, v24.4s, #\shift
        sqrshrn         \out3, v20.4s, #\shift
        sqrshrn         \out1, v22.4s, #\shift
        sqrshrn         \out2, v21.4s, #\shift
.endm

.macro idct_4x4 bitdepth
function ff_hevc_idct_4x4_\bitdepth\()_neon, export=1
        ld1             {v0.4h-v3.4h}, [x0]
        movrel          x1, trans
        ldr             d4, [x1]

        tr_4x4          v0.4h, v1.4h, v2.4h, v3.4h, v16.4h, v17.4h, v18.4h, v19.4h, 7
        transpose_4x4H  v16, v17, v18, v19, v26, v27, v28, v29

        tr_4x4          v16.4h, v17.4h, v18.4h, v19.4h, v0.4h, v1.4h, v2.4h, v3.4h, 20 - \bitdepth
        transpose_4x4H  v0, v1, v2, v3, v26, v27, v28, v29
        st1             {v0.4h-v3.4h}, [x0]
        ret
endfunc
.endm


.macro tr_8x8_pass i0, i1, i2, i3, i4, i5, i6, i7, o0, o1, o2, o3, o4, o5, o6, o7, shift
        saddl           v25.4s, \i0\().4h, \i4\().4h
        ssubl           v26.4s, \i0\().4h, \i4\().4h
        smull           v27.4s, \i2\().4h, v0.h[1]
        smull           v28.4s, \i2\().4h, v0.h[3]
        shl             v25.4s, v25.4s, #6
        shl             v26.4s, v26.4s, #6
        smlal           v27.4s, \i6\().4h, v0.h[3]
        smlsl           v28.4s, \i6\().4h, v0.h[1]

        add             v29.4s, v25.4s, v27.4s
        sub             v25.4s, v25.4s, v27.4s
        add             v30.4s, v26.4s, v28.4s
        sub             v26.4s, v26.4s, v28.4s

        smull           v27.4s, \i1\().4h, v0.h[4]
        smull           v28.4s, \i1\().4h, v0.h[5]
        smull           v31.4s, \i1\().4h, v0.h[6]
        smull           \o0\().4s, \i1\().4h, v0.h[7]
        smlal           v27.4s, \i3\().4h, v0.h[5]
        smlsl           v28.4s, \i3\().4h, v0.h[7]
        smlsl           v31.4s, \i3\().4h, v0.h[4]
        smlsl           \o0\().4s, \i3\().4h, v0.h[6]
        smlal           v27.4s, \i5\().4h, v0.h[6]
        smlsl           v28.4s, \i5\().4h, v0.h[4]
        smlal           v31.4s, \i5\().4h, v0.h[7]
        smlal           \o0\().4s, \i5\().4h, v0.h[5]
        smlal           v27.4s, \i7\().4h, v0.h[7]
        smlsl           v28.4s, \i7\().4h, v0.h[6]
        smlal           v31.4s, \i7\().4h, v0.h[5]
        smlsl           \o0\().4s, \i7\().4h, v0.h[4]

        add             \o3\().4s, v25.4s, \o0\().4s
        sub             v25.4s, v25.4s, \o0\().4s
        add             \o0\().4s, v29.4s, v27.4s
        sub             v29.4s, v29.4s, v27.4s
        add             \o1\().4s, v30.4s, v28.4s
        sub             v30.4s, v30.4s, v28.4s
        add             \o2\().4s, v26.4s, v31.4s
        sub             v26.4s, v26.4s, v31.4s

        sqrshrn         \o0\().4h, \o0\().4s, #\shift
        sqrshrn         \o7\().4h, v29.4s, #\shift
        sqrshrn         \o1\().4h, \o1\().4s, #\shift
        sqrshrn         \o6\().4h, v30.4s, #\shift
        sqrshrn         \o2\().4h, \o2\().4s, #\shift
        sqrshrn         \o5\().4h, v26.4s, #\shift
        sqrshrn         \o3\().4h, \o3\().4s, #\shift
        sqrshrn         \o4\().4h, v25.4s, #\shift

        saddl2          v25.4s, \i0\().8h, \i4\().8h
        ssubl2          v26.4s, \i0\().8h, \i4\().8h
        smull2          v27.4s, \i2\().8h, v0.h[1]
        smull2          v28.4s, \i2\().8h, v0.h[3]
        shl             v25.4s, v25.4s, #6
        shl             v26.4s, v26.4s, #6
        smlal2          v27.4s, \i6\().8h, v0.h[3]
        smlsl2          v28.4s, \i6\().8h, v0.h[1]

        add             v29.4s, v25.4s, v27.4s
        sub             v25.4s, v25.4s, v27.4s
        add             v30.4s, v26.4s, v28.4s
        sub             v26.4s, v26.4s, v28.4s

        smull2          v27.4s, \i1\().8h, v0.h[4]
        smull2          v28.4s, \i1\().8h, v0.h[5]
        smull2          v31.4s, \i1\().8h, v0.h[6]
        smull2          \i0\().4s, \i1\().8h, v0.h[7]
        smlal2          v27.4s, \i3\().8h, v0.h[5]
        smlsl2          v28.4s, \i3\().8h, v0.h[7]
        smlsl2          v31.4s, \i3\().8h, v0.h[4]
        smlsl2          \i0\().4s, \i3\().8h, v0.h[6]
        smlal2          v27.4s, \i5\().8h, v0.h[6]
        smlsl2          v28.4s, \i5\().8h, v0.h[4]
        smlal2          v31.4s, \i5\().8h, v0.h[7]
        smlal2          \i0\().4s, \i5\().8h, v0.h[5]
        smlal2          v27.4s, \i7\().8h, v0.h[7]
        smlsl2          v28.4s, \i7\().8h, v0.h[6]
        smlal2          v31.4s, \i7\().8h, v0.h[5]
        smlsl2          \i0\().4s, \i7\().8h, v0.h[4]

        add             \i2\().4s, v29.4s, v27.4s
        sub             v29.4s, v29.4s, v27.4s
        add             \i4\().4s, v30.4s, v28.4s
        sub             v30.4s, v30.4s, v28.4s
        add             \i6\().4s, v26.4s, v31.4s
        sub             v26.4s, v26.4s, v31.4s
        add             v27.4s, v25.4s, \i0\().4s
        sub             v25.4s, v25.4s, \i0\().4s

        sqrshrn2        \o0\().8h, \i2\().4s, #\shift
        sqrshrn2        \o7\().8h, v29.4s, #\shift
        sqrshrn2        \o1\().8h, \i4\().4s, #\shift
        sqrshrn2        \o6\().8h, v30.4s, #\shift
        sqrshrn2        \o2\().8h, \i6\().4s, #\shift
        sqrshrn2        \o5\().8h, v26.4s, #\shift
        sqrshrn2        \o3\().8h, v27.4s, #\shift
        sqrshrn2        \o4\().8h, v25.4s, #\shift
.endm

.macro tr_8x4_rows4 i0, i1, i2, i3, o0, o1, o2, o3, o4, o5, o6, o7, shift, p, dt
        sshll\p        v25.4s, \i0\dt, #6
        smull\p        v27.4s, \i2\dt, v0.h[1]
        smull\p        v28.4s, \i2\dt, v0.h[3]
        add             v29.4s, v25.4s, v27.4s
        sub             v26.4s, v25.4s, v27.4s
        add             v30.4s, v25.4s, v28.4s
        sub             v25.4s, v25.4s, v28.4s

        smull\p        v27.4s, \i1\dt, v0.h[4]
        smull\p        v28.4s, \i1\dt, v0.h[5]
        smull\p        v31.4s, \i1\dt, v0.h[6]
        smull\p        v5.4s,  \i1\dt, v0.h[7]
        smlal\p        v27.4s, \i3\dt, v0.h[5]
        smlsl\p        v28.4s, \i3\dt, v0.h[7]
        smlsl\p        v31.4s, \i3\dt, v0.h[4]
        smlsl\p        v5.4s,  \i3\dt, v0.h[6]

        add             v6.4s,  v29.4s, v27.4s
        sub             v29.4s, v29.4s, v27.4s
        add             v7.4s,  v30.4s, v28.4s
        sub             v30.4s, v30.4s, v28.4s
        add             v27.4s, v25.4s, v31.4s
        sub             v25.4s, v25.4s, v31.4s
        add             v28.4s, v26.4s, v5.4s
        sub             v26.4s, v26.4s, v5.4s

        sqrshrn\p      \o0\dt, v6.4s,  #\shift
        sqrshrn\p      \o7\dt, v29.4s, #\shift
        sqrshrn\p      \o1\dt, v7.4s,  #\shift
        sqrshrn\p      \o6\dt, v30.4s, #\shift
        sqrshrn\p      \o2\dt, v27.4s, #\shift
        sqrshrn\p      \o5\dt, v25.4s, #\shift
        sqrshrn\p      \o3\dt, v28.4s, #\shift
        sqrshrn\p      \o4\dt, v26.4s, #\shift
.endm

.macro idct_8x8 bitdepth
function ff_hevc_idct_8x8_\bitdepth\()_neon, export=1
        movrel          x2, trans
        ldr             q0, [x2]
        cmp             w1, #4
        b.le            1f

        ldp             q16, q17, [x0]
        ldp             q18, q19, [x0, #32]
        ldp             q20, q21, [x0, #64]
        ldp             q22, q23, [x0, #96]

        tr_8x8_pass     v16, v17, v18, v19, v20, v21, v22, v23, v1, v2, v3, v4, v5, v6, v7, v24, 7
        transpose_8x8H  v1, v2, v3, v4, v5, v6, v7, v24, v25, v26

        tr_8x8_pass     v1, v2, v3, v4, v5, v6, v7, v24, v16, v17, v18, v19, v20, v21, v22, v23, (20 - \bitdepth)
        transpose_8x8H  v16, v17, v18, v19, v20, v21, v22, v23, v25, v26

        stp             q16, q17, [x0]
        stp             q18, q19, [x0, #32]
        stp             q20, q21, [x0, #64]
        stp             q22, q23, [x0, #96]
        ret
1:
        ldr             d1, [x0]
        ldr             d2, [x0, #16]
        ldr             d3, [x0, #32]
        ldr             d4, [x0, #48]
        tr_8x4_rows4    v1, v2, v3, v4, v16, v17, v18, v19, v20, v21, v22, v23, 7, , .4h
        transpose_4x4H  v16, v17, v18, v19, v25, v26, v27, v28
        transpose_4x4H  v20, v21, v22, v23, v25, v26, v27, v28
        zip1            v1.2d, v16.2d, v20.2d
        zip1            v2.2d, v17.2d, v21.2d
        zip1            v3.2d, v18.2d, v22.2d
        zip1            v4.2d, v19.2d, v23.2d

        tr_8x4_rows4    v1, v2, v3, v4, v16, v17, v18, v19, v20, v21, v22, v23, (20 - \bitdepth), , .4h
        tr_8x4_rows4    v1, v2, v3, v4, v16, v17, v18, v19, v20, v21, v22, v23, (20 - \bitdepth), 2, .8h
        transpose_8x8H  v16, v17, v18, v19, v20, v21, v22, v23, v25, v26

        stp             q16, q17, [x0]
        stp             q18, q19, [x0, #32]
        stp             q20, q21, [x0, #64]
        stp             q22, q23, [x0, #96]
        ret
endfunc
.endm


.macro load_8x8_tile r0, r1, r2, r3, r4, r5, r6, r7, base, off, stride
        ldr             q\r0, [\base, #(\off + 0 * \stride)]
        ldr             q\r1, [\base, #(\off + 1 * \stride)]
        ldr             q\r2, [\base, #(\off + 2 * \stride)]
        ldr             q\r3, [\base, #(\off + 3 * \stride)]
        ldr             q\r4, [\base, #(\off + 4 * \stride)]
        ldr             q\r5, [\base, #(\off + 5 * \stride)]
        ldr             q\r6, [\base, #(\off + 6 * \stride)]
        ldr             q\r7, [\base, #(\off + 7 * \stride)]
.endm

.macro store_8x8_tile r0, r1, r2, r3, r4, r5, r6, r7, base, off, stride
        str             q\r0, [\base, #(\off + 0 * \stride)]
        str             q\r1, [\base, #(\off + 1 * \stride)]
        str             q\r2, [\base, #(\off + 2 * \stride)]
        str             q\r3, [\base, #(\off + 3 * \stride)]
        str             q\r4, [\base, #(\off + 4 * \stride)]
        str             q\r5, [\base, #(\off + 5 * \stride)]
        str             q\r6, [\base, #(\off + 6 * \stride)]
        str             q\r7, [\base, #(\off + 7 * \stride)]
.endm

.macro transpose_tile_inplace base, off, stride
        load_8x8_tile   16, 17, 18, 19, 20, 21, 22, 23, \base, \off, \stride
        transpose_8x8H  v16, v17, v18, v19, v20, v21, v22, v23, v2, v3
        store_8x8_tile  16, 17, 18, 19, 20, 21, 22, 23, \base, \off, \stride
.endm

.macro transpose_tile_copy base, src_off, dst_off, stride
        load_8x8_tile   16, 17, 18, 19, 20, 21, 22, 23, \base, \src_off, \stride
        transpose_8x8H  v16, v17, v18, v19, v20, v21, v22, v23, v2, v3
        store_8x8_tile  16, 17, 18, 19, 20, 21, 22, 23, \base, \dst_off, \stride
.endm

.macro swap_8x8_tiles base, offA, offB, stride
        load_8x8_tile   16, 17, 18, 19, 20, 21, 22, 23, \base, \offA, \stride
        load_8x8_tile   24, 25, 26, 27, 28, 29, 30, 31, \base, \offB, \stride
        transpose_8x8H  v16, v17, v18, v19, v20, v21, v22, v23, v2, v3
        transpose_8x8H  v24, v25, v26, v27, v28, v29, v30, v31, v4, v5
        store_8x8_tile  16, 17, 18, 19, 20, 21, 22, 23, \base, \offB, \stride
        store_8x8_tile  24, 25, 26, 27, 28, 29, 30, 31, \base, \offA, \stride
.endm

function func_transpose_16x16, export=0
        transpose_tile_inplace  x0,   0, 32
        swap_8x8_tiles          x0,  16, 256, 32
        transpose_tile_inplace  x0, 272, 32
        ret
endfunc

function func_transpose_16x16_left8, export=0
        transpose_tile_inplace  x0,   0, 32
        transpose_tile_copy     x0, 256,  16, 32
        ret
endfunc

function func_transpose_32x32, export=0
        transpose_tile_inplace  x0,    0, 64
        swap_8x8_tiles          x0,   16,  512, 64
        swap_8x8_tiles          x0,   32, 1024, 64
        swap_8x8_tiles          x0,   48, 1536, 64
        transpose_tile_inplace  x0,  528, 64
        swap_8x8_tiles          x0,  544, 1040, 64
        swap_8x8_tiles          x0,  560, 1552, 64
        transpose_tile_inplace  x0, 1056, 64
        swap_8x8_tiles          x0, 1072, 1568, 64
        transpose_tile_inplace  x0, 1584, 64
        ret
endfunc

function func_transpose_32x32_left8, export=0
        transpose_tile_inplace  x0,    0, 64
        transpose_tile_copy     x0,  512, 16, 64
        transpose_tile_copy     x0, 1024, 32, 64
        transpose_tile_copy     x0, 1536, 48, 64
        ret
endfunc

function func_transpose_32x32_left16, export=0
        transpose_tile_inplace  x0,    0, 64
        swap_8x8_tiles          x0,   16,  512, 64
        transpose_tile_inplace  x0,  528, 64
        transpose_tile_copy     x0, 1024,   32, 64
        transpose_tile_copy     x0, 1536,   48, 64
        transpose_tile_copy     x0, 1040,  544, 64
        transpose_tile_copy     x0, 1552,  560, 64
        ret
endfunc


.macro tr_16x8_pair k, k2, e8l, e8h, o8l, o8h, o16kl, o16kh, o16ml, o16mh, stride, shift, is_32
        add             v23.4s,      v\e8l\().4s, v\o8l\().4s
        sub             v\e8l\().4s, v\e8l\().4s, v\o8l\().4s
        add             v24.4s,      v\e8h\().4s, v\o8h\().4s
        sub             v\e8h\().4s, v\e8h\().4s, v\o8h\().4s
.if \is_32 == 0
        add             v\o8l\().4s, v23.4s, v\o16kl\().4s
        sub             v23.4s,      v23.4s, v\o16kl\().4s
        add             v\o8h\().4s, v24.4s, v\o16kh\().4s
        sub             v24.4s,      v24.4s, v\o16kh\().4s
        sqrshrn         v\o8l\().4h, v\o8l\().4s, #\shift
        sqrshrn2        v\o8l\().8h, v\o8h\().4s, #\shift
        sqrshrn         v23.4h,      v23.4s,      #\shift
        sqrshrn2        v23.8h,      v24.4s,      #\shift
        str             q\o8l, [x2, #(\k * \stride)]
        str             q23,    [x2, #((15 - \k) * \stride)]
        add             v\o8l\().4s, v\e8l\().4s, v\o16ml\().4s
        sub             v\e8l\().4s, v\e8l\().4s, v\o16ml\().4s
        add             v\o8h\().4s, v\e8h\().4s, v\o16mh\().4s
        sub             v\e8h\().4s, v\e8h\().4s, v\o16mh\().4s
        sqrshrn         v\o8l\().4h, v\o8l\().4s, #\shift
        sqrshrn2        v\o8l\().8h, v\o8h\().4s, #\shift
        sqrshrn         v\e8l\().4h, v\e8l\().4s, #\shift
        sqrshrn2        v\e8l\().8h, v\e8h\().4s, #\shift
        str             q\o8l, [x2, #(\k2 * \stride)]
        str             q\e8l, [x2, #((15 - \k2) * \stride)]
.else
        add             v\o8l\().4s, v23.4s, v\o16kl\().4s
        add             v\o8h\().4s, v24.4s, v\o16kh\().4s
        sub             v23.4s,      v23.4s, v\o16kl\().4s
        sub             v24.4s,      v24.4s, v\o16kh\().4s
        stp             q\o8l, q\o8h, [sp, #(\k * 32)]
        stp             q23,   q24,    [sp, #((15 - \k) * 32)]
        add             v\o8l\().4s, v\e8l\().4s, v\o16ml\().4s
        add             v\o8h\().4s, v\e8h\().4s, v\o16mh\().4s
        sub             v\e8l\().4s, v\e8l\().4s, v\o16ml\().4s
        sub             v\e8h\().4s, v\e8h\().4s, v\o16mh\().4s
        stp             q\o8l, q\o8h, [sp, #(\k2 * 32)]
        stp             q\e8l, q\e8h, [sp, #((15 - \k2) * 32)]
.endif
.endm

.macro tr_16x8_core stride, odd_step, nrows_odd, shift, is_32
        .set _step, (\stride * \odd_step)
        ldr             q8, [x2, #(1 * _step)]
        ldr             q9, [x2, #(3 * _step)]
        ldr             q10, [x2, #(5 * _step)]
        ldr             q11, [x2, #(7 * _step)]
.if \nrows_odd == 8
        ldr             q12, [x2, #(9 * _step)]
        ldr             q13, [x2, #(11 * _step)]
        ldr             q14, [x2, #(13 * _step)]
        ldr             q15, [x2, #(15 * _step)]
.endif
        smull           v16.4s, v8.4h, v1.h[0]
        smull2          v24.4s, v8.8h, v1.h[0]
        smull           v17.4s, v8.4h, v1.h[1]
        smull2          v25.4s, v8.8h, v1.h[1]
        smull           v18.4s, v8.4h, v1.h[2]
        smull2          v26.4s, v8.8h, v1.h[2]
        smull           v19.4s, v8.4h, v1.h[3]
        smull2          v27.4s, v8.8h, v1.h[3]
        smull           v20.4s, v8.4h, v1.h[4]
        smull2          v28.4s, v8.8h, v1.h[4]
        smull           v21.4s, v8.4h, v1.h[5]
        smull2          v29.4s, v8.8h, v1.h[5]
        smull           v22.4s, v8.4h, v1.h[6]
        smull2          v30.4s, v8.8h, v1.h[6]
        smull           v23.4s, v8.4h, v1.h[7]
        smull2          v31.4s, v8.8h, v1.h[7]
        smlal           v16.4s, v9.4h, v1.h[1]
        smlal2          v24.4s, v9.8h, v1.h[1]
        smlal           v17.4s, v9.4h, v1.h[4]
        smlal2          v25.4s, v9.8h, v1.h[4]
        smlal           v18.4s, v9.4h, v1.h[7]
        smlal2          v26.4s, v9.8h, v1.h[7]
        smlsl           v19.4s, v9.4h, v1.h[5]
        smlsl2          v27.4s, v9.8h, v1.h[5]
        smlsl           v20.4s, v9.4h, v1.h[2]
        smlsl2          v28.4s, v9.8h, v1.h[2]
        smlsl           v21.4s, v9.4h, v1.h[0]
        smlsl2          v29.4s, v9.8h, v1.h[0]
        smlsl           v22.4s, v9.4h, v1.h[3]
        smlsl2          v30.4s, v9.8h, v1.h[3]
        smlsl           v23.4s, v9.4h, v1.h[6]
        smlsl2          v31.4s, v9.8h, v1.h[6]
        smlal           v16.4s, v10.4h, v1.h[2]
        smlal2          v24.4s, v10.8h, v1.h[2]
        smlal           v17.4s, v10.4h, v1.h[7]
        smlal2          v25.4s, v10.8h, v1.h[7]
        smlsl           v18.4s, v10.4h, v1.h[3]
        smlsl2          v26.4s, v10.8h, v1.h[3]
        smlsl           v19.4s, v10.4h, v1.h[1]
        smlsl2          v27.4s, v10.8h, v1.h[1]
        smlsl           v20.4s, v10.4h, v1.h[6]
        smlsl2          v28.4s, v10.8h, v1.h[6]
        smlal           v21.4s, v10.4h, v1.h[4]
        smlal2          v29.4s, v10.8h, v1.h[4]
        smlal           v22.4s, v10.4h, v1.h[0]
        smlal2          v30.4s, v10.8h, v1.h[0]
        smlal           v23.4s, v10.4h, v1.h[5]
        smlal2          v31.4s, v10.8h, v1.h[5]
        smlal           v16.4s, v11.4h, v1.h[3]
        smlal2          v24.4s, v11.8h, v1.h[3]
        smlsl           v17.4s, v11.4h, v1.h[5]
        smlsl2          v25.4s, v11.8h, v1.h[5]
        smlsl           v18.4s, v11.4h, v1.h[1]
        smlsl2          v26.4s, v11.8h, v1.h[1]
        smlal           v19.4s, v11.4h, v1.h[7]
        smlal2          v27.4s, v11.8h, v1.h[7]
        smlal           v20.4s, v11.4h, v1.h[0]
        smlal2          v28.4s, v11.8h, v1.h[0]
        smlal           v21.4s, v11.4h, v1.h[6]
        smlal2          v29.4s, v11.8h, v1.h[6]
        smlsl           v22.4s, v11.4h, v1.h[2]
        smlsl2          v30.4s, v11.8h, v1.h[2]
        smlsl           v23.4s, v11.4h, v1.h[4]
        smlsl2          v31.4s, v11.8h, v1.h[4]
.if \nrows_odd == 8
        smlal           v16.4s, v12.4h, v1.h[4]
        smlal2          v24.4s, v12.8h, v1.h[4]
        smlsl           v17.4s, v12.4h, v1.h[2]
        smlsl2          v25.4s, v12.8h, v1.h[2]
        smlsl           v18.4s, v12.4h, v1.h[6]
        smlsl2          v26.4s, v12.8h, v1.h[6]
        smlal           v19.4s, v12.4h, v1.h[0]
        smlal2          v27.4s, v12.8h, v1.h[0]
        smlsl           v20.4s, v12.4h, v1.h[7]
        smlsl2          v28.4s, v12.8h, v1.h[7]
        smlsl           v21.4s, v12.4h, v1.h[1]
        smlsl2          v29.4s, v12.8h, v1.h[1]
        smlal           v22.4s, v12.4h, v1.h[5]
        smlal2          v30.4s, v12.8h, v1.h[5]
        smlal           v23.4s, v12.4h, v1.h[3]
        smlal2          v31.4s, v12.8h, v1.h[3]
        smlal           v16.4s, v13.4h, v1.h[5]
        smlal2          v24.4s, v13.8h, v1.h[5]
        smlsl           v17.4s, v13.4h, v1.h[0]
        smlsl2          v25.4s, v13.8h, v1.h[0]
        smlal           v18.4s, v13.4h, v1.h[4]
        smlal2          v26.4s, v13.8h, v1.h[4]
        smlal           v19.4s, v13.4h, v1.h[6]
        smlal2          v27.4s, v13.8h, v1.h[6]
        smlsl           v20.4s, v13.4h, v1.h[1]
        smlsl2          v28.4s, v13.8h, v1.h[1]
        smlal           v21.4s, v13.4h, v1.h[3]
        smlal2          v29.4s, v13.8h, v1.h[3]
        smlal           v22.4s, v13.4h, v1.h[7]
        smlal2          v30.4s, v13.8h, v1.h[7]
        smlsl           v23.4s, v13.4h, v1.h[2]
        smlsl2          v31.4s, v13.8h, v1.h[2]
        smlal           v16.4s, v14.4h, v1.h[6]
        smlal2          v24.4s, v14.8h, v1.h[6]
        smlsl           v17.4s, v14.4h, v1.h[3]
        smlsl2          v25.4s, v14.8h, v1.h[3]
        smlal           v18.4s, v14.4h, v1.h[0]
        smlal2          v26.4s, v14.8h, v1.h[0]
        smlsl           v19.4s, v14.4h, v1.h[2]
        smlsl2          v27.4s, v14.8h, v1.h[2]
        smlal           v20.4s, v14.4h, v1.h[5]
        smlal2          v28.4s, v14.8h, v1.h[5]
        smlal           v21.4s, v14.4h, v1.h[7]
        smlal2          v29.4s, v14.8h, v1.h[7]
        smlsl           v22.4s, v14.4h, v1.h[4]
        smlsl2          v30.4s, v14.8h, v1.h[4]
        smlal           v23.4s, v14.4h, v1.h[1]
        smlal2          v31.4s, v14.8h, v1.h[1]
        smlal           v16.4s, v15.4h, v1.h[7]
        smlal2          v24.4s, v15.8h, v1.h[7]
        smlsl           v17.4s, v15.4h, v1.h[6]
        smlsl2          v25.4s, v15.8h, v1.h[6]
        smlal           v18.4s, v15.4h, v1.h[5]
        smlal2          v26.4s, v15.8h, v1.h[5]
        smlsl           v19.4s, v15.4h, v1.h[4]
        smlsl2          v27.4s, v15.8h, v1.h[4]
        smlal           v20.4s, v15.4h, v1.h[3]
        smlal2          v28.4s, v15.8h, v1.h[3]
        smlsl           v21.4s, v15.4h, v1.h[2]
        smlsl2          v29.4s, v15.8h, v1.h[2]
        smlal           v22.4s, v15.4h, v1.h[1]
        smlal2          v30.4s, v15.8h, v1.h[1]
        smlsl           v23.4s, v15.4h, v1.h[0]
        smlsl2          v31.4s, v15.8h, v1.h[0]
.endif
.if \nrows_odd == 8
        ldr             q8,  [x2, #(0 * _step)]
        ldr             q9,  [x2, #(2 * _step)]
        ldr             q10, [x2, #(4 * _step)]
        ldr             q11, [x2, #(6 * _step)]
        ldr             q12, [x2, #(8 * _step)]
        ldr             q13, [x2, #(10 * _step)]
        ldr             q14, [x2, #(12 * _step)]
        ldr             q15, [x2, #(14 * _step)]
        saddl           v1.4s,  v8.4h,  v12.4h
        ssubl           v6.4s,  v8.4h,  v12.4h
        smull           v7.4s,  v10.4h, v0.h[1]
        smull           v2.4s,  v10.4h, v0.h[3]
        shl             v1.4s,  v1.4s,  #6
        shl             v6.4s,  v6.4s,  #6
        smlal           v7.4s,  v14.4h, v0.h[3]
        smlsl           v2.4s,  v14.4h, v0.h[1]
        add             v3.4s,  v6.4s,  v2.4s
        sub             v4.4s,  v6.4s,  v2.4s
        add             v2.4s,  v1.4s,  v7.4s
        sub             v5.4s,  v1.4s,  v7.4s

        saddl2          v1.4s,  v8.8h,  v12.8h
        ssubl2          v6.4s,  v8.8h,  v12.8h
        smull2          v7.4s,  v10.8h, v0.h[1]
        smull2          v8.4s,  v10.8h, v0.h[3]
        shl             v1.4s,  v1.4s,  #6
        shl             v6.4s,  v6.4s,  #6
        smlal2          v7.4s,  v14.8h, v0.h[3]
        smlsl2          v8.4s,  v14.8h, v0.h[1]
        add             v10.4s, v6.4s,  v8.4s
        sub             v12.4s, v6.4s,  v8.4s
        add             v8.4s,  v1.4s,  v7.4s
        sub             v14.4s, v1.4s,  v7.4s

        smull           v1.4s,  v9.4h,  v0.h[4]
        smull2          v6.4s,  v9.8h,  v0.h[4]
        smlal           v1.4s,  v11.4h, v0.h[5]
        smlal2          v6.4s,  v11.8h, v0.h[5]
        smlal           v1.4s,  v13.4h, v0.h[6]
        smlal2          v6.4s,  v13.8h, v0.h[6]
        smlal           v1.4s,  v15.4h, v0.h[7]
        smlal2          v6.4s,  v15.8h, v0.h[7]
.else
        ldr             q8,  [x2, #(0 * _step)]
        ldr             q9,  [x2, #(2 * _step)]
        ldr             q10, [x2, #(4 * _step)]
        ldr             q11, [x2, #(6 * _step)]
        sshll           v1.4s,  v8.4h,  #6
        smull           v7.4s,  v10.4h, v0.h[1]
        smull           v6.4s,  v10.4h, v0.h[3]
        add             v2.4s,  v1.4s,  v7.4s
        sub             v5.4s,  v1.4s,  v7.4s
        add             v3.4s,  v1.4s,  v6.4s
        sub             v4.4s,  v1.4s,  v6.4s

        sshll2          v1.4s,  v8.8h,  #6
        smull2          v7.4s,  v10.8h, v0.h[1]
        smull2          v6.4s,  v10.8h, v0.h[3]
        add             v8.4s,  v1.4s,  v7.4s
        sub             v14.4s, v1.4s,  v7.4s
        add             v10.4s, v1.4s,  v6.4s
        sub             v12.4s, v1.4s,  v6.4s

        smull           v1.4s,  v9.4h,  v0.h[4]
        smull2          v6.4s,  v9.8h,  v0.h[4]
        smlal           v1.4s,  v11.4h, v0.h[5]
        smlal2          v6.4s,  v11.8h, v0.h[5]
.endif

        add             v7.4s,  v2.4s,  v1.4s
        sub             v2.4s,  v2.4s,  v1.4s
        add             v1.4s,  v7.4s,  v16.4s
        sub             v7.4s,  v7.4s,  v16.4s
        add             v16.4s, v8.4s,  v6.4s
        sub             v8.4s,  v8.4s,  v6.4s
        add             v6.4s,  v16.4s, v24.4s
        sub             v16.4s, v16.4s, v24.4s
.if \is_32 == 0
        sqrshrn         v1.4h,  v1.4s,  #\shift
        sqrshrn2        v1.8h,  v6.4s,  #\shift
        sqrshrn         v7.4h,  v7.4s,  #\shift
        sqrshrn2        v7.8h,  v16.4s, #\shift
        str             q1, [x2, #0]
        str             q7, [x2, #(15 * \stride)]
        add             v1.4s,  v2.4s,  v23.4s
        sub             v2.4s,  v2.4s,  v23.4s
        add             v6.4s,  v8.4s,  v31.4s
        sub             v8.4s,  v8.4s,  v31.4s
        sqrshrn         v1.4h,  v1.4s,  #\shift
        sqrshrn2        v1.8h,  v6.4s,  #\shift
        sqrshrn         v2.4h,  v2.4s,  #\shift
        sqrshrn2        v2.8h,  v8.4s,  #\shift
        str             q1, [x2, #(7 * \stride)]
        str             q2, [x2, #(8 * \stride)]
.else
        stp             q1, q6,  [sp, #0]
        stp             q7, q16, [sp, #(15 * 32)]
        add             v1.4s,  v2.4s,  v23.4s
        sub             v2.4s,  v2.4s,  v23.4s
        add             v6.4s,  v8.4s,  v31.4s
        sub             v8.4s,  v8.4s,  v31.4s
        stp             q1, q6,  [sp, #(7 * 32)]
        stp             q2, q8,  [sp, #(8 * 32)]
.endif

        smull           v1.4s,  v9.4h,  v0.h[5]
        smull2          v6.4s,  v9.8h,  v0.h[5]
        smull           v7.4s,  v9.4h,  v0.h[6]
        smull2          v2.4s,  v9.8h,  v0.h[6]
        smull           v8.4s,  v9.4h,  v0.h[7]
        smull2          v16.4s, v9.8h,  v0.h[7]
        smlsl           v1.4s,  v11.4h, v0.h[7]
        smlsl2          v6.4s,  v11.8h, v0.h[7]
        smlsl           v7.4s,  v11.4h, v0.h[4]
        smlsl2          v2.4s,  v11.8h, v0.h[4]
        smlsl           v8.4s,  v11.4h, v0.h[6]
        smlsl2          v16.4s, v11.8h, v0.h[6]
.if \nrows_odd == 8
        smlsl           v1.4s,  v13.4h, v0.h[4]
        smlsl2          v6.4s,  v13.8h, v0.h[4]
        smlal           v7.4s,  v13.4h, v0.h[7]
        smlal2          v2.4s,  v13.8h, v0.h[7]
        smlal           v8.4s,  v13.4h, v0.h[5]
        smlal2          v16.4s, v13.8h, v0.h[5]
        smlsl           v1.4s,  v15.4h, v0.h[6]
        smlsl2          v6.4s,  v15.8h, v0.h[6]
        smlal           v7.4s,  v15.4h, v0.h[5]
        smlal2          v2.4s,  v15.8h, v0.h[5]
        smlsl           v8.4s,  v15.4h, v0.h[4]
        smlsl2          v16.4s, v15.8h, v0.h[4]
.endif

        tr_16x8_pair    1, 6, 3, 10, 1, 6,  17, 25, 22, 30, \stride, \shift, \is_32
        tr_16x8_pair    2, 5, 4, 12, 7, 2,  18, 26, 21, 29, \stride, \shift, \is_32
        tr_16x8_pair    3, 4, 5, 14, 8, 16, 19, 27, 20, 28, \stride, \shift, \is_32
.endm

function func_tr_16x4_r4_p1, export=0
        ldr             d2, [x0]
        ldr             d3, [x0, #32]
        ldr             d4, [x0, #64]
        ldr             d5, [x0, #96]
        sshll           v6.4s, v2.4h, #6
        smull           v7.4s,  v4.4h, v0.h[4]
        add             v24.4s, v6.4s, v7.4s
        sub             v25.4s, v6.4s, v7.4s
        smull           v26.4s, v3.4h, v1.h[0]
        smull           v27.4s, v3.4h, v1.h[7]
        smlal           v26.4s, v5.4h, v1.h[1]
        smlsl           v27.4s, v5.4h, v1.h[6]
        add             v28.4s, v24.4s, v26.4s
        sub             v24.4s, v24.4s, v26.4s
        add             v29.4s, v25.4s, v27.4s
        sub             v25.4s, v25.4s, v27.4s
        sqrshrn         v16.4h, v28.4s, #7
        sqrshrn2        v16.8h, v24.4s, #7
        sqrshrn         v23.4h, v29.4s, #7
        sqrshrn2        v23.8h, v25.4s, #7
        smull           v7.4s,  v4.4h, v0.h[5]
        add             v24.4s, v6.4s, v7.4s
        sub             v25.4s, v6.4s, v7.4s
        smull           v26.4s, v3.4h, v1.h[1]
        smull           v27.4s, v3.4h, v1.h[6]
        smlal           v26.4s, v5.4h, v1.h[4]
        smlsl           v27.4s, v5.4h, v1.h[3]
        add             v28.4s, v24.4s, v26.4s
        sub             v24.4s, v24.4s, v26.4s
        add             v29.4s, v25.4s, v27.4s
        sub             v25.4s, v25.4s, v27.4s
        sqrshrn         v17.4h, v28.4s, #7
        sqrshrn2        v17.8h, v24.4s, #7
        sqrshrn         v22.4h, v29.4s, #7
        sqrshrn2        v22.8h, v25.4s, #7
        smull           v7.4s,  v4.4h, v0.h[6]
        add             v24.4s, v6.4s, v7.4s
        sub             v25.4s, v6.4s, v7.4s
        smull           v26.4s, v3.4h, v1.h[2]
        smull           v27.4s, v3.4h, v1.h[5]
        smlal           v26.4s, v5.4h, v1.h[7]
        smlsl           v27.4s, v5.4h, v1.h[0]
        add             v28.4s, v24.4s, v26.4s
        sub             v24.4s, v24.4s, v26.4s
        add             v29.4s, v25.4s, v27.4s
        sub             v25.4s, v25.4s, v27.4s
        sqrshrn         v18.4h, v28.4s, #7
        sqrshrn2        v18.8h, v24.4s, #7
        sqrshrn         v21.4h, v29.4s, #7
        sqrshrn2        v21.8h, v25.4s, #7
        smull           v7.4s,  v4.4h, v0.h[7]
        add             v24.4s, v6.4s, v7.4s
        sub             v25.4s, v6.4s, v7.4s
        smull           v26.4s, v3.4h, v1.h[3]
        smull           v27.4s, v3.4h, v1.h[4]
        smlsl           v26.4s, v5.4h, v1.h[5]
        smlsl           v27.4s, v5.4h, v1.h[2]
        add             v28.4s, v24.4s, v26.4s
        sub             v24.4s, v24.4s, v26.4s
        add             v29.4s, v25.4s, v27.4s
        sub             v25.4s, v25.4s, v27.4s
        sqrshrn         v19.4h, v28.4s, #7
        sqrshrn2        v19.8h, v24.4s, #7
        sqrshrn         v20.4h, v29.4s, #7
        sqrshrn2        v20.8h, v25.4s, #7
        transpose_4x8H  v16, v17, v18, v19, v24, v25, v26, v27
        transpose_4x8H  v20, v21, v22, v23, v24, v25, v26, v27
        zip1            v24.2d, v16.2d, v20.2d
        zip1            v25.2d, v17.2d, v21.2d
        zip1            v26.2d, v18.2d, v22.2d
        zip1            v27.2d, v19.2d, v23.2d
        zip2            v28.2d, v20.2d, v16.2d
        zip2            v29.2d, v21.2d, v17.2d
        zip2            v30.2d, v22.2d, v18.2d
        zip2            v31.2d, v23.2d, v19.2d
        rev64           v28.8h, v28.8h
        rev64           v29.8h, v29.8h
        rev64           v30.8h, v30.8h
        rev64           v31.8h, v31.8h
        stp             q24, q28, [x0]
        stp             q25, q29, [x0, #32]
        stp             q26, q30, [x0, #64]
        stp             q27, q31, [x0, #96]
        ret
endfunc
.macro def_tr_16x8_r4_p2 bitdepth, shift
function func_tr_16x8_r4_p2_\bitdepth, export=0
        mov             x2, x0
        mov             w3, #2
1:
        ldr             q2, [x2]
        ldr             q3, [x2, #32]
        ldr             q4, [x2, #64]
        ldr             q5, [x2, #96]
        sshll           v6.4s, v2.4h, #6
        sshll2          v7.4s, v2.8h, #6
        smull           v16.4s, v4.4h, v0.h[4]
        smull2          v17.4s, v4.8h, v0.h[4]
        smull           v22.4s, v3.4h, v1.h[0]
        smull2          v23.4s, v3.8h, v1.h[0]
        smull           v24.4s, v3.4h, v1.h[7]
        smull2          v25.4s, v3.8h, v1.h[7]
        smlal           v22.4s, v5.4h, v1.h[1]
        smlal2          v23.4s, v5.8h, v1.h[1]
        smlsl           v24.4s, v5.4h, v1.h[6]
        smlsl2          v25.4s, v5.8h, v1.h[6]
        add             v18.4s, v6.4s, v16.4s
        add             v19.4s, v7.4s, v17.4s
        sub             v20.4s, v6.4s, v16.4s
        sub             v21.4s, v7.4s, v17.4s
        add             v26.4s, v18.4s, v22.4s
        sub             v18.4s, v18.4s, v22.4s
        add             v27.4s, v19.4s, v23.4s
        sub             v19.4s, v19.4s, v23.4s
        sqrshrn         v26.4h, v26.4s, #\shift
        sqrshrn2        v26.8h, v27.4s, #\shift
        sqrshrn         v18.4h, v18.4s, #\shift
        sqrshrn2        v18.8h, v19.4s, #\shift
        str             q26, [x2, #0]
        str             q18, [x2, #480]
        add             v28.4s, v20.4s, v24.4s
        sub             v20.4s, v20.4s, v24.4s
        add             v29.4s, v21.4s, v25.4s
        sub             v21.4s, v21.4s, v25.4s
        sqrshrn         v28.4h, v28.4s, #\shift
        sqrshrn2        v28.8h, v29.4s, #\shift
        sqrshrn         v20.4h, v20.4s, #\shift
        sqrshrn2        v20.8h, v21.4s, #\shift
        str             q28, [x2, #224]
        str             q20, [x2, #256]
        smull           v16.4s, v4.4h, v0.h[5]
        smull2          v17.4s, v4.8h, v0.h[5]
        smull           v22.4s, v3.4h, v1.h[1]
        smull2          v23.4s, v3.8h, v1.h[1]
        smull           v24.4s, v3.4h, v1.h[6]
        smull2          v25.4s, v3.8h, v1.h[6]
        smlal           v22.4s, v5.4h, v1.h[4]
        smlal2          v23.4s, v5.8h, v1.h[4]
        smlsl           v24.4s, v5.4h, v1.h[3]
        smlsl2          v25.4s, v5.8h, v1.h[3]
        add             v18.4s, v6.4s, v16.4s
        add             v19.4s, v7.4s, v17.4s
        sub             v20.4s, v6.4s, v16.4s
        sub             v21.4s, v7.4s, v17.4s
        add             v26.4s, v18.4s, v22.4s
        sub             v18.4s, v18.4s, v22.4s
        add             v27.4s, v19.4s, v23.4s
        sub             v19.4s, v19.4s, v23.4s
        sqrshrn         v26.4h, v26.4s, #\shift
        sqrshrn2        v26.8h, v27.4s, #\shift
        sqrshrn         v18.4h, v18.4s, #\shift
        sqrshrn2        v18.8h, v19.4s, #\shift
        str             q26, [x2, #32]
        str             q18, [x2, #448]
        add             v28.4s, v20.4s, v24.4s
        sub             v20.4s, v20.4s, v24.4s
        add             v29.4s, v21.4s, v25.4s
        sub             v21.4s, v21.4s, v25.4s
        sqrshrn         v28.4h, v28.4s, #\shift
        sqrshrn2        v28.8h, v29.4s, #\shift
        sqrshrn         v20.4h, v20.4s, #\shift
        sqrshrn2        v20.8h, v21.4s, #\shift
        str             q28, [x2, #192]
        str             q20, [x2, #288]
        smull           v16.4s, v4.4h, v0.h[6]
        smull2          v17.4s, v4.8h, v0.h[6]
        smull           v22.4s, v3.4h, v1.h[2]
        smull2          v23.4s, v3.8h, v1.h[2]
        smull           v24.4s, v3.4h, v1.h[5]
        smull2          v25.4s, v3.8h, v1.h[5]
        smlal           v22.4s, v5.4h, v1.h[7]
        smlal2          v23.4s, v5.8h, v1.h[7]
        smlsl           v24.4s, v5.4h, v1.h[0]
        smlsl2          v25.4s, v5.8h, v1.h[0]
        add             v18.4s, v6.4s, v16.4s
        add             v19.4s, v7.4s, v17.4s
        sub             v20.4s, v6.4s, v16.4s
        sub             v21.4s, v7.4s, v17.4s
        add             v26.4s, v18.4s, v22.4s
        sub             v18.4s, v18.4s, v22.4s
        add             v27.4s, v19.4s, v23.4s
        sub             v19.4s, v19.4s, v23.4s
        sqrshrn         v26.4h, v26.4s, #\shift
        sqrshrn2        v26.8h, v27.4s, #\shift
        sqrshrn         v18.4h, v18.4s, #\shift
        sqrshrn2        v18.8h, v19.4s, #\shift
        str             q26, [x2, #64]
        str             q18, [x2, #416]
        add             v28.4s, v20.4s, v24.4s
        sub             v20.4s, v20.4s, v24.4s
        add             v29.4s, v21.4s, v25.4s
        sub             v21.4s, v21.4s, v25.4s
        sqrshrn         v28.4h, v28.4s, #\shift
        sqrshrn2        v28.8h, v29.4s, #\shift
        sqrshrn         v20.4h, v20.4s, #\shift
        sqrshrn2        v20.8h, v21.4s, #\shift
        str             q28, [x2, #160]
        str             q20, [x2, #320]
        smull           v16.4s, v4.4h, v0.h[7]
        smull2          v17.4s, v4.8h, v0.h[7]
        smull           v22.4s, v3.4h, v1.h[3]
        smull2          v23.4s, v3.8h, v1.h[3]
        smull           v24.4s, v3.4h, v1.h[4]
        smull2          v25.4s, v3.8h, v1.h[4]
        smlsl           v22.4s, v5.4h, v1.h[5]
        smlsl2          v23.4s, v5.8h, v1.h[5]
        smlsl           v24.4s, v5.4h, v1.h[2]
        smlsl2          v25.4s, v5.8h, v1.h[2]
        add             v18.4s, v6.4s, v16.4s
        add             v19.4s, v7.4s, v17.4s
        sub             v20.4s, v6.4s, v16.4s
        sub             v21.4s, v7.4s, v17.4s
        add             v26.4s, v18.4s, v22.4s
        sub             v18.4s, v18.4s, v22.4s
        add             v27.4s, v19.4s, v23.4s
        sub             v19.4s, v19.4s, v23.4s
        sqrshrn         v26.4h, v26.4s, #\shift
        sqrshrn2        v26.8h, v27.4s, #\shift
        sqrshrn         v18.4h, v18.4s, #\shift
        sqrshrn2        v18.8h, v19.4s, #\shift
        str             q26, [x2, #96]
        str             q18, [x2, #384]
        add             v28.4s, v20.4s, v24.4s
        sub             v20.4s, v20.4s, v24.4s
        add             v29.4s, v21.4s, v25.4s
        sub             v21.4s, v21.4s, v25.4s
        sqrshrn         v28.4h, v28.4s, #\shift
        sqrshrn2        v28.8h, v29.4s, #\shift
        sqrshrn         v20.4h, v20.4s, #\shift
        sqrshrn2        v20.8h, v21.4s, #\shift
        str             q28, [x2, #128]
        str             q20, [x2, #352]
        add             x2, x2, #16
        subs            w3, w3, #1
        b.ne            1b
        ret
endfunc
.endm

.macro def_tr_16x8 name, nrows_odd, shift, set_w3=0
function \name, export=0
        mov             x2, x0
.if \set_w3
        mov             w3, #2
.endif
1:
        ldr             q1, [x4, #16]
        tr_16x8_core    32, 1, \nrows_odd, \shift, 0
        add             x2, x2, #16
        subs            w3, w3, #1
        b.ne            1b
        ret
endfunc
.endm

def_tr_16x8 func_tr_16x8_p1, 8, 7, 0
.irp bd, 8, 10, 12
def_tr_16x8 func_tr_16x8_p2_\bd, 8, (20 - \bd), 1
def_tr_16x8 func_tr_16x8_r8_p2_\bd, 4, (20 - \bd), 1
def_tr_16x8_r4_p2 \bd, (20 - \bd)
.endr

.macro idct_16x16 bitdepth
function ff_hevc_idct_16x16_\bitdepth\()_neon, export=1
        movrel          x4, trans
        ldp             q0, q1, [x4]
        cmp             w1, #4
        b.le            2f

        stp             x29, x30, [sp, #-80]!
        stp             d8,  d9,  [sp, #16]
        stp             d10, d11, [sp, #32]
        stp             d12, d13, [sp, #48]
        stp             d14, d15, [sp, #64]

        cmp             w1, #8
        b.le            1f

        mov             w3, #2
        bl              func_tr_16x8_p1
        bl              func_transpose_16x16
        bl              func_tr_16x8_p2_\bitdepth
        bl              func_transpose_16x16
        b               3f
1:
        mov             w3, #1
        bl              func_tr_16x8_p1
        bl              func_transpose_16x16_left8
        bl              func_tr_16x8_r8_p2_\bitdepth
        bl              func_transpose_16x16
3:
        ldp             d14, d15, [sp, #64]
        ldp             d12, d13, [sp, #48]
        ldp             d10, d11, [sp, #32]
        ldp             d8,  d9,  [sp, #16]
        ldp             x29, x30, [sp], #80
        ret
2:
        mov             x15, x30
        bl              func_tr_16x4_r4_p1
        bl              func_tr_16x8_r4_p2_\bitdepth
        bl              func_transpose_16x16
        mov             x30, x15
        ret
endfunc
.endm

.macro tr_32x8_e32_rows4
        ldr             q8,  [x2]
        ldr             q9,  [x2, #128]
        ldr             q10, [x2, #256]
        ldr             q11, [x2, #384]
        sshll           v12.4s, v8.4h,  #6
        sshll2          v13.4s, v8.8h,  #6
        smull           v2.4s,  v10.4h, v0.h[4]
        smull2          v3.4s,  v10.8h, v0.h[4]
        smull           v4.4s, v9.4h, v1.h[0]
        smull2          v5.4s, v9.8h, v1.h[0]
        smull           v6.4s, v9.4h, v1.h[7]
        smull2          v7.4s, v9.8h, v1.h[7]
        smlal           v4.4s, v11.4h, v1.h[1]
        smlal2          v5.4s, v11.8h, v1.h[1]
        smlsl           v6.4s, v11.4h, v1.h[6]
        smlsl2          v7.4s, v11.8h, v1.h[6]
        add             v16.4s, v12.4s, v2.4s
        add             v17.4s, v13.4s, v3.4s
        sub             v18.4s, v12.4s, v2.4s
        sub             v19.4s, v13.4s, v3.4s
        add             v20.4s, v16.4s, v4.4s
        add             v21.4s, v17.4s, v5.4s
        sub             v16.4s, v16.4s, v4.4s
        sub             v17.4s, v17.4s, v5.4s
        stp             q20, q21, [sp, #0]
        stp             q16, q17, [sp, #480]
        add             v22.4s, v18.4s, v6.4s
        add             v23.4s, v19.4s, v7.4s
        sub             v18.4s, v18.4s, v6.4s
        sub             v19.4s, v19.4s, v7.4s
        stp             q22, q23, [sp, #224]
        stp             q18, q19, [sp, #256]
        smull           v2.4s,  v10.4h, v0.h[5]
        smull2          v3.4s,  v10.8h, v0.h[5]
        smull           v4.4s, v9.4h, v1.h[1]
        smull2          v5.4s, v9.8h, v1.h[1]
        smull           v6.4s, v9.4h, v1.h[6]
        smull2          v7.4s, v9.8h, v1.h[6]
        smlal           v4.4s, v11.4h, v1.h[4]
        smlal2          v5.4s, v11.8h, v1.h[4]
        smlsl           v6.4s, v11.4h, v1.h[3]
        smlsl2          v7.4s, v11.8h, v1.h[3]
        add             v16.4s, v12.4s, v2.4s
        add             v17.4s, v13.4s, v3.4s
        sub             v18.4s, v12.4s, v2.4s
        sub             v19.4s, v13.4s, v3.4s
        add             v20.4s, v16.4s, v4.4s
        add             v21.4s, v17.4s, v5.4s
        sub             v16.4s, v16.4s, v4.4s
        sub             v17.4s, v17.4s, v5.4s
        stp             q20, q21, [sp, #32]
        stp             q16, q17, [sp, #448]
        add             v22.4s, v18.4s, v6.4s
        add             v23.4s, v19.4s, v7.4s
        sub             v18.4s, v18.4s, v6.4s
        sub             v19.4s, v19.4s, v7.4s
        stp             q22, q23, [sp, #192]
        stp             q18, q19, [sp, #288]
        smull           v2.4s,  v10.4h, v0.h[6]
        smull2          v3.4s,  v10.8h, v0.h[6]
        smull           v4.4s, v9.4h, v1.h[2]
        smull2          v5.4s, v9.8h, v1.h[2]
        smull           v6.4s, v9.4h, v1.h[5]
        smull2          v7.4s, v9.8h, v1.h[5]
        smlal           v4.4s, v11.4h, v1.h[7]
        smlal2          v5.4s, v11.8h, v1.h[7]
        smlsl           v6.4s, v11.4h, v1.h[0]
        smlsl2          v7.4s, v11.8h, v1.h[0]
        add             v16.4s, v12.4s, v2.4s
        add             v17.4s, v13.4s, v3.4s
        sub             v18.4s, v12.4s, v2.4s
        sub             v19.4s, v13.4s, v3.4s
        add             v20.4s, v16.4s, v4.4s
        add             v21.4s, v17.4s, v5.4s
        sub             v16.4s, v16.4s, v4.4s
        sub             v17.4s, v17.4s, v5.4s
        stp             q20, q21, [sp, #64]
        stp             q16, q17, [sp, #416]
        add             v22.4s, v18.4s, v6.4s
        add             v23.4s, v19.4s, v7.4s
        sub             v18.4s, v18.4s, v6.4s
        sub             v19.4s, v19.4s, v7.4s
        stp             q22, q23, [sp, #160]
        stp             q18, q19, [sp, #320]
        smull           v2.4s,  v10.4h, v0.h[7]
        smull2          v3.4s,  v10.8h, v0.h[7]
        smull           v4.4s, v9.4h, v1.h[3]
        smull2          v5.4s, v9.8h, v1.h[3]
        smull           v6.4s, v9.4h, v1.h[4]
        smull2          v7.4s, v9.8h, v1.h[4]
        smlsl           v4.4s, v11.4h, v1.h[5]
        smlsl2          v5.4s, v11.8h, v1.h[5]
        smlsl           v6.4s, v11.4h, v1.h[2]
        smlsl2          v7.4s, v11.8h, v1.h[2]
        add             v16.4s, v12.4s, v2.4s
        add             v17.4s, v13.4s, v3.4s
        sub             v18.4s, v12.4s, v2.4s
        sub             v19.4s, v13.4s, v3.4s
        add             v20.4s, v16.4s, v4.4s
        add             v21.4s, v17.4s, v5.4s
        sub             v16.4s, v16.4s, v4.4s
        sub             v17.4s, v17.4s, v5.4s
        stp             q20, q21, [sp, #96]
        stp             q16, q17, [sp, #384]
        add             v22.4s, v18.4s, v6.4s
        add             v23.4s, v19.4s, v7.4s
        sub             v18.4s, v18.4s, v6.4s
        sub             v19.4s, v19.4s, v7.4s
        stp             q22, q23, [sp, #128]
        stp             q18, q19, [sp, #352]
.endm
.macro def_tr_32x8 name, nrows_odd, shift
function \name, export=0
        movrel          x4, trans
        mov             x2, x0
1:
        ldp             q0, q1, [x4]
.if \nrows_odd == 16
        tr_16x8_core    64, 2, 8, 0, 1
.elseif \nrows_odd == 8
        tr_16x8_core    64, 2, 4, 0, 1
.else
        tr_32x8_e32_rows4
.endif
        ldp             q0, q1, [x4, #32]
        ldr             q2, [x2, #64]
        ldr             q3, [x2, #192]
        ldr             q4, [x2, #320]
        ldr             q5, [x2, #448]
        smull           v16.4s, v2.4h, v0.h[0]
        smull2          v17.4s, v2.8h, v0.h[0]
        smull           v18.4s, v2.4h, v0.h[0]
        smull2          v19.4s, v2.8h, v0.h[0]
        smull           v20.4s, v2.4h, v0.h[2]
        smull2          v21.4s, v2.8h, v0.h[2]
        smull           v22.4s, v2.4h, v0.h[3]
        smull2          v23.4s, v2.8h, v0.h[3]
        smull           v24.4s, v2.4h, v0.h[4]
        smull2          v25.4s, v2.8h, v0.h[4]
        smull           v26.4s, v2.4h, v0.h[5]
        smull2          v27.4s, v2.8h, v0.h[5]
        smull           v28.4s, v2.4h, v0.h[6]
        smull2          v29.4s, v2.8h, v0.h[6]
        smull           v30.4s, v2.4h, v0.h[7]
        smull2          v31.4s, v2.8h, v0.h[7]
        smlal           v16.4s, v3.4h, v0.h[0]
        smlal2          v17.4s, v3.8h, v0.h[0]
        smlal           v18.4s, v3.4h, v0.h[4]
        smlal2          v19.4s, v3.8h, v0.h[4]
        smlal           v20.4s, v3.4h, v0.h[7]
        smlal2          v21.4s, v3.8h, v0.h[7]
        smlal           v22.4s, v3.4h, v1.h[2]
        smlal2          v23.4s, v3.8h, v1.h[2]
        smlal           v24.4s, v3.4h, v1.h[5]
        smlal2          v25.4s, v3.8h, v1.h[5]
        smlsl           v26.4s, v3.4h, v1.h[7]
        smlsl2          v27.4s, v3.8h, v1.h[7]
        smlsl           v28.4s, v3.4h, v1.h[4]
        smlsl2          v29.4s, v3.8h, v1.h[4]
        smlsl           v30.4s, v3.4h, v1.h[1]
        smlsl2          v31.4s, v3.8h, v1.h[1]
        smlal           v16.4s, v4.4h, v0.h[2]
        smlal2          v17.4s, v4.8h, v0.h[2]
        smlal           v18.4s, v4.4h, v0.h[7]
        smlal2          v19.4s, v4.8h, v0.h[7]
        smlal           v20.4s, v4.4h, v1.h[4]
        smlal2          v21.4s, v4.8h, v1.h[4]
        smlsl           v22.4s, v4.4h, v1.h[6]
        smlsl2          v23.4s, v4.8h, v1.h[6]
        smlsl           v24.4s, v4.4h, v1.h[1]
        smlsl2          v25.4s, v4.8h, v1.h[1]
        smlsl           v26.4s, v4.4h, v0.h[4]
        smlsl2          v27.4s, v4.8h, v0.h[4]
        smlsl           v28.4s, v4.4h, v0.h[0]
        smlsl2          v29.4s, v4.8h, v0.h[0]
        smlsl           v30.4s, v4.4h, v0.h[5]
        smlsl2          v31.4s, v4.8h, v0.h[5]
        smlal           v16.4s, v5.4h, v0.h[3]
        smlal2          v17.4s, v5.8h, v0.h[3]
        smlal           v18.4s, v5.4h, v1.h[2]
        smlal2          v19.4s, v5.8h, v1.h[2]
        smlsl           v20.4s, v5.4h, v1.h[6]
        smlsl2          v21.4s, v5.8h, v1.h[6]
        smlsl           v22.4s, v5.4h, v0.h[7]
        smlsl2          v23.4s, v5.8h, v0.h[7]
        smlsl           v24.4s, v5.4h, v0.h[0]
        smlsl2          v25.4s, v5.8h, v0.h[0]
        smlsl           v26.4s, v5.4h, v0.h[6]
        smlsl2          v27.4s, v5.8h, v0.h[6]
        smlsl           v28.4s, v5.4h, v1.h[5]
        smlsl2          v29.4s, v5.8h, v1.h[5]
        smlal           v30.4s, v5.4h, v1.h[3]
        smlal2          v31.4s, v5.8h, v1.h[3]
.if \nrows_odd >= 8
        ldr             q2, [x2, #576]
        ldr             q3, [x2, #704]
        ldr             q4, [x2, #832]
        ldr             q5, [x2, #960]
        smlal           v16.4s, v2.4h, v0.h[4]
        smlal2          v17.4s, v2.8h, v0.h[4]
        smlal           v18.4s, v2.4h, v1.h[5]
        smlal2          v19.4s, v2.8h, v1.h[5]
        smlsl           v20.4s, v2.4h, v1.h[1]
        smlsl2          v21.4s, v2.8h, v1.h[1]
        smlsl           v22.4s, v2.4h, v0.h[0]
        smlsl2          v23.4s, v2.8h, v0.h[0]
        smlsl           v24.4s, v2.4h, v1.h[0]
        smlsl2          v25.4s, v2.8h, v1.h[0]
        smlal           v26.4s, v2.4h, v1.h[6]
        smlal2          v27.4s, v2.8h, v1.h[6]
        smlal           v28.4s, v2.4h, v0.h[5]
        smlal2          v29.4s, v2.8h, v0.h[5]
        smlal           v30.4s, v2.4h, v0.h[3]
        smlal2          v31.4s, v2.8h, v0.h[3]
        smlal           v16.4s, v3.4h, v0.h[5]
        smlal2          v17.4s, v3.8h, v0.h[5]
        smlsl           v18.4s, v3.4h, v1.h[7]
        smlsl2          v19.4s, v3.8h, v1.h[7]
        smlsl           v20.4s, v3.4h, v0.h[4]
        smlsl2          v21.4s, v3.8h, v0.h[4]
        smlsl           v22.4s, v3.4h, v0.h[6]
        smlsl2          v23.4s, v3.8h, v0.h[6]
        smlal           v24.4s, v3.4h, v1.h[6]
        smlal2          v25.4s, v3.8h, v1.h[6]
        smlal           v26.4s, v3.4h, v0.h[3]
        smlal2          v27.4s, v3.8h, v0.h[3]
        smlal           v28.4s, v3.4h, v0.h[7]
        smlal2          v29.4s, v3.8h, v0.h[7]
        smlsl           v30.4s, v3.4h, v1.h[5]
        smlsl2          v31.4s, v3.8h, v1.h[5]
        smlal           v16.4s, v4.4h, v0.h[6]
        smlal2          v17.4s, v4.8h, v0.h[6]
        smlsl           v18.4s, v4.4h, v1.h[4]
        smlsl2          v19.4s, v4.8h, v1.h[4]
        smlsl           v20.4s, v4.4h, v0.h[0]
        smlsl2          v21.4s, v4.8h, v0.h[0]
        smlsl           v22.4s, v4.4h, v1.h[5]
        smlsl2          v23.4s, v4.8h, v1.h[5]
        smlal           v24.4s, v4.4h, v0.h[5]
        smlal2          v25.4s, v4.8h, v0.h[5]
        smlal           v26.4s, v4.4h, v0.h[7]
        smlal2          v27.4s, v4.8h, v0.h[7]
        smlsl           v28.4s, v4.4h, v1.h[3]
        smlsl2          v29.4s, v4.8h, v1.h[3]
        smlsl           v30.4s, v4.4h, v0.h[0]
        smlsl2          v31.4s, v4.8h, v0.h[0]
        smlal           v16.4s, v5.4h, v0.h[7]
        smlal2          v17.4s, v5.8h, v0.h[7]
        smlsl           v18.4s, v5.4h, v1.h[1]
        smlsl2          v19.4s, v5.8h, v1.h[1]
        smlsl           v20.4s, v5.4h, v0.h[5]
        smlsl2          v21.4s, v5.8h, v0.h[5]
        smlal           v22.4s, v5.4h, v1.h[3]
        smlal2          v23.4s, v5.8h, v1.h[3]
        smlal           v24.4s, v5.4h, v0.h[3]
        smlal2          v25.4s, v5.8h, v0.h[3]
        smlsl           v26.4s, v5.4h, v1.h[5]
        smlsl2          v27.4s, v5.8h, v1.h[5]
        smlsl           v28.4s, v5.4h, v0.h[0]
        smlsl2          v29.4s, v5.8h, v0.h[0]
        smlal           v30.4s, v5.4h, v1.h[7]
        smlal2          v31.4s, v5.8h, v1.h[7]
.if \nrows_odd == 16
        ldr             q2, [x2, #1088]
        ldr             q3, [x2, #1216]
        ldr             q4, [x2, #1344]
        ldr             q5, [x2, #1472]
        smlal           v16.4s, v2.4h, v1.h[0]
        smlal2          v17.4s, v2.8h, v1.h[0]
        smlsl           v18.4s, v2.4h, v0.h[6]
        smlsl2          v19.4s, v2.8h, v0.h[6]
        smlsl           v20.4s, v2.4h, v1.h[2]
        smlsl2          v21.4s, v2.8h, v1.h[2]
        smlal           v22.4s, v2.4h, v0.h[4]
        smlal2          v23.4s, v2.8h, v0.h[4]
        smlal           v24.4s, v2.4h, v1.h[4]
        smlal2          v25.4s, v2.8h, v1.h[4]
        smlsl           v26.4s, v2.4h, v0.h[2]
        smlsl2          v27.4s, v2.8h, v0.h[2]
        smlsl           v28.4s, v2.4h, v1.h[6]
        smlsl2          v29.4s, v2.8h, v1.h[6]
        smlal           v30.4s, v2.4h, v0.h[0]
        smlal2          v31.4s, v2.8h, v0.h[0]
        smlal           v16.4s, v3.4h, v1.h[1]
        smlal2          v17.4s, v3.8h, v1.h[1]
        smlsl           v18.4s, v3.4h, v0.h[3]
        smlsl2          v19.4s, v3.8h, v0.h[3]
        smlsl           v20.4s, v3.4h, v1.h[7]
        smlsl2          v21.4s, v3.8h, v1.h[7]
        smlal           v22.4s, v3.4h, v0.h[2]
        smlal2          v23.4s, v3.8h, v0.h[2]
        smlsl           v24.4s, v3.4h, v1.h[2]
        smlsl2          v25.4s, v3.8h, v1.h[2]
        smlsl           v26.4s, v3.4h, v1.h[0]
        smlsl2          v27.4s, v3.8h, v1.h[0]
        smlal           v28.4s, v3.4h, v0.h[4]
        smlal2          v29.4s, v3.8h, v0.h[4]
        smlal           v30.4s, v3.4h, v1.h[6]
        smlal2          v31.4s, v3.8h, v1.h[6]
        smlal           v16.4s, v4.4h, v1.h[2]
        smlal2          v17.4s, v4.8h, v1.h[2]
        smlsl           v18.4s, v4.4h, v0.h[0]
        smlsl2          v19.4s, v4.8h, v0.h[0]
        smlal           v20.4s, v4.4h, v1.h[3]
        smlal2          v21.4s, v4.8h, v1.h[3]
        smlal           v22.4s, v4.4h, v1.h[1]
        smlal2          v23.4s, v4.8h, v1.h[1]
        smlsl           v24.4s, v4.4h, v0.h[0]
        smlsl2          v25.4s, v4.8h, v0.h[0]
        smlal           v26.4s, v4.4h, v1.h[4]
        smlal2          v27.4s, v4.8h, v1.h[4]
        smlal           v28.4s, v4.4h, v1.h[0]
        smlal2          v29.4s, v4.8h, v1.h[0]
        smlsl           v30.4s, v4.4h, v0.h[2]
        smlsl2          v31.4s, v4.8h, v0.h[2]
        smlal           v16.4s, v5.4h, v1.h[3]
        smlal2          v17.4s, v5.8h, v1.h[3]
        smlsl           v18.4s, v5.4h, v0.h[2]
        smlsl2          v19.4s, v5.8h, v0.h[2]
        smlal           v20.4s, v5.4h, v0.h[6]
        smlal2          v21.4s, v5.8h, v0.h[6]
        smlsl           v22.4s, v5.4h, v1.h[7]
        smlsl2          v23.4s, v5.8h, v1.h[7]
        smlsl           v24.4s, v5.4h, v0.h[7]
        smlsl2          v25.4s, v5.8h, v0.h[7]
        smlal           v26.4s, v5.4h, v0.h[0]
        smlal2          v27.4s, v5.8h, v0.h[0]
        smlsl           v28.4s, v5.4h, v1.h[2]
        smlsl2          v29.4s, v5.8h, v1.h[2]
        smlsl           v30.4s, v5.4h, v1.h[4]
        smlsl2          v31.4s, v5.8h, v1.h[4]
        ldr             q2, [x2, #1600]
        ldr             q3, [x2, #1728]
        ldr             q4, [x2, #1856]
        ldr             q5, [x2, #1984]
        smlal           v16.4s, v2.4h, v1.h[4]
        smlal2          v17.4s, v2.8h, v1.h[4]
        smlsl           v18.4s, v2.4h, v0.h[5]
        smlsl2          v19.4s, v2.8h, v0.h[5]
        smlal           v20.4s, v2.4h, v0.h[0]
        smlal2          v21.4s, v2.8h, v0.h[0]
        smlsl           v22.4s, v2.4h, v1.h[0]
        smlsl2          v23.4s, v2.8h, v1.h[0]
        smlal           v24.4s, v2.4h, v1.h[7]
        smlal2          v25.4s, v2.8h, v1.h[7]
        smlal           v26.4s, v2.4h, v1.h[1]
        smlal2          v27.4s, v2.8h, v1.h[1]
        smlsl           v28.4s, v2.4h, v0.h[2]
        smlsl2          v29.4s, v2.8h, v0.h[2]
        smlal           v30.4s, v2.4h, v0.h[4]
        smlal2          v31.4s, v2.8h, v0.h[4]
        smlal           v16.4s, v3.4h, v1.h[5]
        smlal2          v17.4s, v3.8h, v1.h[5]
        smlsl           v18.4s, v3.4h, v1.h[0]
        smlsl2          v19.4s, v3.8h, v1.h[0]
        smlal           v20.4s, v3.4h, v0.h[3]
        smlal2          v21.4s, v3.8h, v0.h[3]
        smlsl           v22.4s, v3.4h, v0.h[0]
        smlsl2          v23.4s, v3.8h, v0.h[0]
        smlal           v24.4s, v3.4h, v0.h[6]
        smlal2          v25.4s, v3.8h, v0.h[6]
        smlsl           v26.4s, v3.4h, v1.h[3]
        smlsl2          v27.4s, v3.8h, v1.h[3]
        smlsl           v28.4s, v3.4h, v1.h[7]
        smlsl2          v29.4s, v3.8h, v1.h[7]
        smlal           v30.4s, v3.4h, v1.h[2]
        smlal2          v31.4s, v3.8h, v1.h[2]
        smlal           v16.4s, v4.4h, v1.h[6]
        smlal2          v17.4s, v4.8h, v1.h[6]
        smlsl           v18.4s, v4.4h, v1.h[3]
        smlsl2          v19.4s, v4.8h, v1.h[3]
        smlal           v20.4s, v4.4h, v1.h[0]
        smlal2          v21.4s, v4.8h, v1.h[0]
        smlsl           v22.4s, v4.4h, v0.h[5]
        smlsl2          v23.4s, v4.8h, v0.h[5]
        smlal           v24.4s, v4.4h, v0.h[2]
        smlal2          v25.4s, v4.8h, v0.h[2]
        smlsl           v26.4s, v4.4h, v0.h[0]
        smlsl2          v27.4s, v4.8h, v0.h[0]
        smlal           v28.4s, v4.4h, v0.h[3]
        smlal2          v29.4s, v4.8h, v0.h[3]
        smlsl           v30.4s, v4.4h, v0.h[6]
        smlsl2          v31.4s, v4.8h, v0.h[6]
        smlal           v16.4s, v5.4h, v1.h[7]
        smlal2          v17.4s, v5.8h, v1.h[7]
        smlsl           v18.4s, v5.4h, v1.h[6]
        smlsl2          v19.4s, v5.8h, v1.h[6]
        smlal           v20.4s, v5.4h, v1.h[5]
        smlal2          v21.4s, v5.8h, v1.h[5]
        smlsl           v22.4s, v5.4h, v1.h[4]
        smlsl2          v23.4s, v5.8h, v1.h[4]
        smlal           v24.4s, v5.4h, v1.h[3]
        smlal2          v25.4s, v5.8h, v1.h[3]
        smlsl           v26.4s, v5.4h, v1.h[2]
        smlsl2          v27.4s, v5.8h, v1.h[2]
        smlal           v28.4s, v5.4h, v1.h[1]
        smlal2          v29.4s, v5.8h, v1.h[1]
        smlsl           v30.4s, v5.4h, v1.h[0]
        smlsl2          v31.4s, v5.8h, v1.h[0]
.endif
.endif
        ldp             q2, q3, [sp, #0]
        ldp             q4, q5, [sp, #32]
        add             v6.4s, v2.4s, v16.4s
        sub             v2.4s, v2.4s, v16.4s
        add             v7.4s, v3.4s, v17.4s
        sub             v3.4s, v3.4s, v17.4s
        add             v8.4s, v4.4s, v18.4s
        sub             v4.4s, v4.4s, v18.4s
        add             v9.4s, v5.4s, v19.4s
        sub             v5.4s, v5.4s, v19.4s
        sqrshrn         v6.4h, v6.4s, #\shift
        sqrshrn2        v6.8h, v7.4s, #\shift
        sqrshrn         v2.4h, v2.4s, #\shift
        sqrshrn2        v2.8h, v3.4s, #\shift
        sqrshrn         v8.4h, v8.4s, #\shift
        sqrshrn2        v8.8h, v9.4s, #\shift
        sqrshrn         v4.4h, v4.4s, #\shift
        sqrshrn2        v4.8h, v5.4s, #\shift
        stp             q6, q2, [sp, #0]
        stp             q8, q4, [sp, #32]
        ldp             q2, q3, [sp, #64]
        ldp             q4, q5, [sp, #96]
        add             v6.4s, v2.4s, v20.4s
        sub             v2.4s, v2.4s, v20.4s
        add             v7.4s, v3.4s, v21.4s
        sub             v3.4s, v3.4s, v21.4s
        add             v8.4s, v4.4s, v22.4s
        sub             v4.4s, v4.4s, v22.4s
        add             v9.4s, v5.4s, v23.4s
        sub             v5.4s, v5.4s, v23.4s
        sqrshrn         v6.4h, v6.4s, #\shift
        sqrshrn2        v6.8h, v7.4s, #\shift
        sqrshrn         v2.4h, v2.4s, #\shift
        sqrshrn2        v2.8h, v3.4s, #\shift
        sqrshrn         v8.4h, v8.4s, #\shift
        sqrshrn2        v8.8h, v9.4s, #\shift
        sqrshrn         v4.4h, v4.4s, #\shift
        sqrshrn2        v4.8h, v5.4s, #\shift
        stp             q6, q2, [sp, #64]
        stp             q8, q4, [sp, #96]
        ldp             q2, q3, [sp, #128]
        ldp             q4, q5, [sp, #160]
        add             v6.4s, v2.4s, v24.4s
        sub             v2.4s, v2.4s, v24.4s
        add             v7.4s, v3.4s, v25.4s
        sub             v3.4s, v3.4s, v25.4s
        add             v8.4s, v4.4s, v26.4s
        sub             v4.4s, v4.4s, v26.4s
        add             v9.4s, v5.4s, v27.4s
        sub             v5.4s, v5.4s, v27.4s
        sqrshrn         v6.4h, v6.4s, #\shift
        sqrshrn2        v6.8h, v7.4s, #\shift
        sqrshrn         v2.4h, v2.4s, #\shift
        sqrshrn2        v2.8h, v3.4s, #\shift
        sqrshrn         v8.4h, v8.4s, #\shift
        sqrshrn2        v8.8h, v9.4s, #\shift
        sqrshrn         v4.4h, v4.4s, #\shift
        sqrshrn2        v4.8h, v5.4s, #\shift
        stp             q6, q2, [sp, #128]
        stp             q8, q4, [sp, #160]
        ldp             q2, q3, [sp, #192]
        ldp             q4, q5, [sp, #224]
        add             v6.4s, v2.4s, v28.4s
        sub             v2.4s, v2.4s, v28.4s
        add             v7.4s, v3.4s, v29.4s
        sub             v3.4s, v3.4s, v29.4s
        add             v8.4s, v4.4s, v30.4s
        sub             v4.4s, v4.4s, v30.4s
        add             v9.4s, v5.4s, v31.4s
        sub             v5.4s, v5.4s, v31.4s
        sqrshrn         v6.4h, v6.4s, #\shift
        sqrshrn2        v6.8h, v7.4s, #\shift
        sqrshrn         v2.4h, v2.4s, #\shift
        sqrshrn2        v2.8h, v3.4s, #\shift
        sqrshrn         v8.4h, v8.4s, #\shift
        sqrshrn2        v8.8h, v9.4s, #\shift
        sqrshrn         v4.4h, v4.4s, #\shift
        sqrshrn2        v4.8h, v5.4s, #\shift
        stp             q6, q2, [sp, #192]
        stp             q8, q4, [sp, #224]
        ldr             q2, [x2, #64]
        ldr             q3, [x2, #192]
        ldr             q4, [x2, #320]
        ldr             q5, [x2, #448]
        smull           v16.4s, v2.4h, v1.h[0]
        smull2          v17.4s, v2.8h, v1.h[0]
        smull           v18.4s, v2.4h, v1.h[1]
        smull2          v19.4s, v2.8h, v1.h[1]
        smull           v20.4s, v2.4h, v1.h[2]
        smull2          v21.4s, v2.8h, v1.h[2]
        smull           v22.4s, v2.4h, v1.h[3]
        smull2          v23.4s, v2.8h, v1.h[3]
        smull           v24.4s, v2.4h, v1.h[4]
        smull2          v25.4s, v2.8h, v1.h[4]
        smull           v26.4s, v2.4h, v1.h[5]
        smull2          v27.4s, v2.8h, v1.h[5]
        smull           v28.4s, v2.4h, v1.h[6]
        smull2          v29.4s, v2.8h, v1.h[6]
        smull           v30.4s, v2.4h, v1.h[7]
        smull2          v31.4s, v2.8h, v1.h[7]
        smlsl           v16.4s, v3.4h, v0.h[6]
        smlsl2          v17.4s, v3.8h, v0.h[6]
        smlsl           v18.4s, v3.4h, v0.h[3]
        smlsl2          v19.4s, v3.8h, v0.h[3]
        smlsl           v20.4s, v3.4h, v0.h[0]
        smlsl2          v21.4s, v3.8h, v0.h[0]
        smlsl           v22.4s, v3.4h, v0.h[2]
        smlsl2          v23.4s, v3.8h, v0.h[2]
        smlsl           v24.4s, v3.4h, v0.h[5]
        smlsl2          v25.4s, v3.8h, v0.h[5]
        smlsl           v26.4s, v3.4h, v1.h[0]
        smlsl2          v27.4s, v3.8h, v1.h[0]
        smlsl           v28.4s, v3.4h, v1.h[3]
        smlsl2          v29.4s, v3.8h, v1.h[3]
        smlsl           v30.4s, v3.4h, v1.h[6]
        smlsl2          v31.4s, v3.8h, v1.h[6]
        smlsl           v16.4s, v4.4h, v1.h[2]
        smlsl2          v17.4s, v4.8h, v1.h[2]
        smlsl           v18.4s, v4.4h, v1.h[7]
        smlsl2          v19.4s, v4.8h, v1.h[7]
        smlal           v20.4s, v4.4h, v1.h[3]
        smlal2          v21.4s, v4.8h, v1.h[3]
        smlal           v22.4s, v4.4h, v0.h[6]
        smlal2          v23.4s, v4.8h, v0.h[6]
        smlal           v24.4s, v4.4h, v0.h[0]
        smlal2          v25.4s, v4.8h, v0.h[0]
        smlal           v26.4s, v4.4h, v0.h[3]
        smlal2          v27.4s, v4.8h, v0.h[3]
        smlal           v28.4s, v4.4h, v1.h[0]
        smlal2          v29.4s, v4.8h, v1.h[0]
        smlal           v30.4s, v4.4h, v1.h[5]
        smlal2          v31.4s, v4.8h, v1.h[5]
        smlal           v16.4s, v5.4h, v0.h[4]
        smlal2          v17.4s, v5.8h, v0.h[4]
        smlal           v18.4s, v5.4h, v0.h[2]
        smlal2          v19.4s, v5.8h, v0.h[2]
        smlal           v20.4s, v5.4h, v1.h[1]
        smlal2          v21.4s, v5.8h, v1.h[1]
        smlsl           v22.4s, v5.4h, v1.h[7]
        smlsl2          v23.4s, v5.8h, v1.h[7]
        smlsl           v24.4s, v5.4h, v1.h[0]
        smlsl2          v25.4s, v5.8h, v1.h[0]
        smlsl           v26.4s, v5.4h, v0.h[0]
        smlsl2          v27.4s, v5.8h, v0.h[0]
        smlsl           v28.4s, v5.4h, v0.h[5]
        smlsl2          v29.4s, v5.8h, v0.h[5]
        smlsl           v30.4s, v5.4h, v1.h[4]
        smlsl2          v31.4s, v5.8h, v1.h[4]
.if \nrows_odd >= 8
        ldr             q2, [x2, #576]
        ldr             q3, [x2, #704]
        ldr             q4, [x2, #832]
        ldr             q5, [x2, #960]
        smlal           v16.4s, v2.4h, v1.h[4]
        smlal2          v17.4s, v2.8h, v1.h[4]
        smlsl           v18.4s, v2.4h, v1.h[2]
        smlsl2          v19.4s, v2.8h, v1.h[2]
        smlsl           v20.4s, v2.4h, v0.h[0]
        smlsl2          v21.4s, v2.8h, v0.h[0]
        smlsl           v22.4s, v2.4h, v0.h[7]
        smlsl2          v23.4s, v2.8h, v0.h[7]
        smlal           v24.4s, v2.4h, v1.h[7]
        smlal2          v25.4s, v2.8h, v1.h[7]
        smlal           v26.4s, v2.4h, v0.h[6]
        smlal2          v27.4s, v2.8h, v0.h[6]
        smlal           v28.4s, v2.4h, v0.h[2]
        smlal2          v29.4s, v2.8h, v0.h[2]
        smlal           v30.4s, v2.4h, v1.h[3]
        smlal2          v31.4s, v2.8h, v1.h[3]
        smlsl           v16.4s, v3.4h, v0.h[2]
        smlsl2          v17.4s, v3.8h, v0.h[2]
        smlsl           v18.4s, v3.4h, v1.h[0]
        smlsl2          v19.4s, v3.8h, v1.h[0]
        smlal           v20.4s, v3.4h, v1.h[4]
        smlal2          v21.4s, v3.8h, v1.h[4]
        smlal           v22.4s, v3.4h, v0.h[0]
        smlal2          v23.4s, v3.8h, v0.h[0]
        smlal           v24.4s, v3.4h, v1.h[1]
        smlal2          v25.4s, v3.8h, v1.h[1]
        smlsl           v26.4s, v3.4h, v1.h[3]
        smlsl2          v27.4s, v3.8h, v1.h[3]
        smlsl           v28.4s, v3.4h, v0.h[0]
        smlsl2          v29.4s, v3.8h, v0.h[0]
        smlsl           v30.4s, v3.4h, v1.h[2]
        smlsl2          v31.4s, v3.8h, v1.h[2]
        smlsl           v16.4s, v4.4h, v1.h[6]
        smlsl2          v17.4s, v4.8h, v1.h[6]
        smlal           v18.4s, v4.4h, v0.h[4]
        smlal2          v19.4s, v4.8h, v0.h[4]
        smlal           v20.4s, v4.4h, v1.h[0]
        smlal2          v21.4s, v4.8h, v1.h[0]
        smlsl           v22.4s, v4.4h, v1.h[2]
        smlsl2          v23.4s, v4.8h, v1.h[2]
        smlsl           v24.4s, v4.4h, v0.h[2]
        smlsl2          v25.4s, v4.8h, v0.h[2]
        smlsl           v26.4s, v4.4h, v1.h[7]
        smlsl2          v27.4s, v4.8h, v1.h[7]
        smlal           v28.4s, v4.4h, v0.h[3]
        smlal2          v29.4s, v4.8h, v0.h[3]
        smlal           v30.4s, v4.4h, v1.h[1]
        smlal2          v31.4s, v4.8h, v1.h[1]
        smlal           v16.4s, v5.4h, v0.h[0]
        smlal2          v17.4s, v5.8h, v0.h[0]
        smlal           v18.4s, v5.4h, v1.h[6]
        smlal2          v19.4s, v5.8h, v1.h[6]
        smlsl           v20.4s, v5.4h, v0.h[2]
        smlsl2          v21.4s, v5.8h, v0.h[2]
        smlsl           v22.4s, v5.4h, v1.h[4]
        smlsl2          v23.4s, v5.8h, v1.h[4]
        smlal           v24.4s, v5.4h, v0.h[4]
        smlal2          v25.4s, v5.8h, v0.h[4]
        smlal           v26.4s, v5.4h, v1.h[2]
        smlal2          v27.4s, v5.8h, v1.h[2]
        smlsl           v28.4s, v5.4h, v0.h[6]
        smlsl2          v29.4s, v5.8h, v0.h[6]
        smlsl           v30.4s, v5.4h, v1.h[0]
        smlsl2          v31.4s, v5.8h, v1.h[0]
.if \nrows_odd == 16
        ldr             q2, [x2, #1088]
        ldr             q3, [x2, #1216]
        ldr             q4, [x2, #1344]
        ldr             q5, [x2, #1472]
        smlsl           v16.4s, v2.4h, v1.h[7]
        smlsl2          v17.4s, v2.8h, v1.h[7]
        smlsl           v18.4s, v2.4h, v0.h[0]
        smlsl2          v19.4s, v2.8h, v0.h[0]
        smlal           v20.4s, v2.4h, v1.h[5]
        smlal2          v21.4s, v2.8h, v1.h[5]
        smlal           v22.4s, v2.4h, v0.h[3]
        smlal2          v23.4s, v2.8h, v0.h[3]
        smlsl           v24.4s, v2.4h, v1.h[3]
        smlsl2          v25.4s, v2.8h, v1.h[3]
        smlsl           v26.4s, v2.4h, v0.h[5]
        smlsl2          v27.4s, v2.8h, v0.h[5]
        smlal           v28.4s, v2.4h, v1.h[1]
        smlal2          v29.4s, v2.8h, v1.h[1]
        smlal           v30.4s, v2.4h, v0.h[7]
        smlal2          v31.4s, v2.8h, v0.h[7]
        smlsl           v16.4s, v3.4h, v0.h[0]
        smlsl2          v17.4s, v3.8h, v0.h[0]
        smlal           v18.4s, v3.4h, v1.h[3]
        smlal2          v19.4s, v3.8h, v1.h[3]
        smlal           v20.4s, v3.4h, v0.h[7]
        smlal2          v21.4s, v3.8h, v0.h[7]
        smlsl           v22.4s, v3.4h, v0.h[5]
        smlsl2          v23.4s, v3.8h, v0.h[5]
        smlsl           v24.4s, v3.4h, v1.h[5]
        smlsl2          v25.4s, v3.8h, v1.h[5]
        smlal           v26.4s, v3.4h, v0.h[0]
        smlal2          v27.4s, v3.8h, v0.h[0]
        smlsl           v28.4s, v3.4h, v1.h[4]
        smlsl2          v29.4s, v3.8h, v1.h[4]
        smlsl           v30.4s, v3.4h, v0.h[6]
        smlsl2          v31.4s, v3.8h, v0.h[6]
        smlal           v16.4s, v4.4h, v1.h[5]
        smlal2          v17.4s, v4.8h, v1.h[5]
        smlal           v18.4s, v4.4h, v0.h[7]
        smlal2          v19.4s, v4.8h, v0.h[7]
        smlsl           v20.4s, v4.4h, v0.h[3]
        smlsl2          v21.4s, v4.8h, v0.h[3]
        smlal           v22.4s, v4.4h, v1.h[6]
        smlal2          v23.4s, v4.8h, v1.h[6]
        smlal           v24.4s, v4.4h, v0.h[6]
        smlal2          v25.4s, v4.8h, v0.h[6]
        smlsl           v26.4s, v4.4h, v0.h[4]
        smlsl2          v27.4s, v4.8h, v0.h[4]
        smlal           v28.4s, v4.4h, v1.h[7]
        smlal2          v29.4s, v4.8h, v1.h[7]
        smlal           v30.4s, v4.4h, v0.h[5]
        smlal2          v31.4s, v4.8h, v0.h[5]
        smlal           v16.4s, v5.4h, v0.h[3]
        smlal2          v17.4s, v5.8h, v0.h[3]
        smlsl           v18.4s, v5.4h, v0.h[5]
        smlsl2          v19.4s, v5.8h, v0.h[5]
        smlal           v20.4s, v5.4h, v1.h[6]
        smlal2          v21.4s, v5.8h, v1.h[6]
        smlal           v22.4s, v5.4h, v1.h[0]
        smlal2          v23.4s, v5.8h, v1.h[0]
        smlsl           v24.4s, v5.4h, v0.h[0]
        smlsl2          v25.4s, v5.8h, v0.h[0]
        smlal           v26.4s, v5.4h, v1.h[1]
        smlal2          v27.4s, v5.8h, v1.h[1]
        smlal           v28.4s, v5.4h, v1.h[5]
        smlal2          v29.4s, v5.8h, v1.h[5]
        smlsl           v30.4s, v5.4h, v0.h[4]
        smlsl2          v31.4s, v5.8h, v0.h[4]
        ldr             q2, [x2, #1600]
        ldr             q3, [x2, #1728]
        ldr             q4, [x2, #1856]
        ldr             q5, [x2, #1984]
        smlsl           v16.4s, v2.4h, v1.h[3]
        smlsl2          v17.4s, v2.8h, v1.h[3]
        smlsl           v18.4s, v2.4h, v1.h[5]
        smlsl2          v19.4s, v2.8h, v1.h[5]
        smlal           v20.4s, v2.4h, v0.h[6]
        smlal2          v21.4s, v2.8h, v0.h[6]
        smlsl           v22.4s, v2.4h, v0.h[0]
        smlsl2          v23.4s, v2.8h, v0.h[0]
        smlal           v24.4s, v2.4h, v0.h[7]
        smlal2          v25.4s, v2.8h, v0.h[7]
        smlsl           v26.4s, v2.4h, v1.h[6]
        smlsl2          v27.4s, v2.8h, v1.h[6]
        smlsl           v28.4s, v2.4h, v1.h[2]
        smlsl2          v29.4s, v2.8h, v1.h[2]
        smlal           v30.4s, v2.4h, v0.h[3]
        smlal2          v31.4s, v2.8h, v0.h[3]
        smlsl           v16.4s, v3.4h, v0.h[5]
        smlsl2          v17.4s, v3.8h, v0.h[5]
        smlal           v18.4s, v3.4h, v0.h[0]
        smlal2          v19.4s, v3.8h, v0.h[0]
        smlsl           v20.4s, v3.4h, v0.h[4]
        smlsl2          v21.4s, v3.8h, v0.h[4]
        smlal           v22.4s, v3.4h, v1.h[1]
        smlal2          v23.4s, v3.8h, v1.h[1]
        smlsl           v24.4s, v3.4h, v1.h[6]
        smlsl2          v25.4s, v3.8h, v1.h[6]
        smlsl           v26.4s, v3.4h, v1.h[4]
        smlsl2          v27.4s, v3.8h, v1.h[4]
        smlal           v28.4s, v3.4h, v0.h[7]
        smlal2          v29.4s, v3.8h, v0.h[7]
        smlsl           v30.4s, v3.4h, v0.h[2]
        smlsl2          v31.4s, v3.8h, v0.h[2]
        smlal           v16.4s, v4.4h, v1.h[1]
        smlal2          v17.4s, v4.8h, v1.h[1]
        smlsl           v18.4s, v4.4h, v1.h[4]
        smlsl2          v19.4s, v4.8h, v1.h[4]
        smlal           v20.4s, v4.4h, v1.h[7]
        smlal2          v21.4s, v4.8h, v1.h[7]
        smlal           v22.4s, v4.4h, v1.h[5]
        smlal2          v23.4s, v4.8h, v1.h[5]
        smlsl           v24.4s, v4.4h, v1.h[2]
        smlsl2          v25.4s, v4.8h, v1.h[2]
        smlal           v26.4s, v4.4h, v0.h[7]
        smlal2          v27.4s, v4.8h, v0.h[7]
        smlsl           v28.4s, v4.4h, v0.h[4]
        smlsl2          v29.4s, v4.8h, v0.h[4]
        smlal           v30.4s, v4.4h, v0.h[0]
        smlal2          v31.4s, v4.8h, v0.h[0]
        smlal           v16.4s, v5.4h, v0.h[7]
        smlal2          v17.4s, v5.8h, v0.h[7]
        smlsl           v18.4s, v5.4h, v0.h[6]
        smlsl2          v19.4s, v5.8h, v0.h[6]
        smlal           v20.4s, v5.4h, v0.h[5]
        smlal2          v21.4s, v5.8h, v0.h[5]
        smlsl           v22.4s, v5.4h, v0.h[4]
        smlsl2          v23.4s, v5.8h, v0.h[4]
        smlal           v24.4s, v5.4h, v0.h[3]
        smlal2          v25.4s, v5.8h, v0.h[3]
        smlsl           v26.4s, v5.4h, v0.h[2]
        smlsl2          v27.4s, v5.8h, v0.h[2]
        smlal           v28.4s, v5.4h, v0.h[0]
        smlal2          v29.4s, v5.8h, v0.h[0]
        smlsl           v30.4s, v5.4h, v0.h[0]
        smlsl2          v31.4s, v5.8h, v0.h[0]
.endif
.endif
        ldp             q2, q3, [sp, #256]
        ldp             q4, q5, [sp, #288]
        add             v6.4s, v2.4s, v16.4s
        sub             v2.4s, v2.4s, v16.4s
        add             v7.4s, v3.4s, v17.4s
        sub             v3.4s, v3.4s, v17.4s
        add             v8.4s, v4.4s, v18.4s
        sub             v4.4s, v4.4s, v18.4s
        add             v9.4s, v5.4s, v19.4s
        sub             v5.4s, v5.4s, v19.4s
        sqrshrn         v6.4h, v6.4s, #\shift
        sqrshrn2        v6.8h, v7.4s, #\shift
        sqrshrn         v2.4h, v2.4s, #\shift
        sqrshrn2        v2.8h, v3.4s, #\shift
        sqrshrn         v8.4h, v8.4s, #\shift
        sqrshrn2        v8.8h, v9.4s, #\shift
        sqrshrn         v4.4h, v4.4s, #\shift
        sqrshrn2        v4.8h, v5.4s, #\shift
        str             q6, [x2, #512]
        str             q2, [x2, #1472]
        str             q8, [x2, #576]
        str             q4, [x2, #1408]
        ldp             q2, q3, [sp, #320]
        ldp             q4, q5, [sp, #352]
        add             v6.4s, v2.4s, v20.4s
        sub             v2.4s, v2.4s, v20.4s
        add             v7.4s, v3.4s, v21.4s
        sub             v3.4s, v3.4s, v21.4s
        add             v8.4s, v4.4s, v22.4s
        sub             v4.4s, v4.4s, v22.4s
        add             v9.4s, v5.4s, v23.4s
        sub             v5.4s, v5.4s, v23.4s
        sqrshrn         v6.4h, v6.4s, #\shift
        sqrshrn2        v6.8h, v7.4s, #\shift
        sqrshrn         v2.4h, v2.4s, #\shift
        sqrshrn2        v2.8h, v3.4s, #\shift
        sqrshrn         v8.4h, v8.4s, #\shift
        sqrshrn2        v8.8h, v9.4s, #\shift
        sqrshrn         v4.4h, v4.4s, #\shift
        sqrshrn2        v4.8h, v5.4s, #\shift
        str             q6, [x2, #640]
        str             q2, [x2, #1344]
        str             q8, [x2, #704]
        str             q4, [x2, #1280]
        ldp             q2, q3, [sp, #384]
        ldp             q4, q5, [sp, #416]
        add             v6.4s, v2.4s, v24.4s
        sub             v2.4s, v2.4s, v24.4s
        add             v7.4s, v3.4s, v25.4s
        sub             v3.4s, v3.4s, v25.4s
        add             v8.4s, v4.4s, v26.4s
        sub             v4.4s, v4.4s, v26.4s
        add             v9.4s, v5.4s, v27.4s
        sub             v5.4s, v5.4s, v27.4s
        sqrshrn         v6.4h, v6.4s, #\shift
        sqrshrn2        v6.8h, v7.4s, #\shift
        sqrshrn         v2.4h, v2.4s, #\shift
        sqrshrn2        v2.8h, v3.4s, #\shift
        sqrshrn         v8.4h, v8.4s, #\shift
        sqrshrn2        v8.8h, v9.4s, #\shift
        sqrshrn         v4.4h, v4.4s, #\shift
        sqrshrn2        v4.8h, v5.4s, #\shift
        str             q6, [x2, #768]
        str             q2, [x2, #1216]
        str             q8, [x2, #832]
        str             q4, [x2, #1152]
        ldp             q2, q3, [sp, #448]
        ldp             q4, q5, [sp, #480]
        add             v6.4s, v2.4s, v28.4s
        sub             v2.4s, v2.4s, v28.4s
        add             v7.4s, v3.4s, v29.4s
        sub             v3.4s, v3.4s, v29.4s
        add             v8.4s, v4.4s, v30.4s
        sub             v4.4s, v4.4s, v30.4s
        add             v9.4s, v5.4s, v31.4s
        sub             v5.4s, v5.4s, v31.4s
        sqrshrn         v6.4h, v6.4s, #\shift
        sqrshrn2        v6.8h, v7.4s, #\shift
        sqrshrn         v2.4h, v2.4s, #\shift
        sqrshrn2        v2.8h, v3.4s, #\shift
        sqrshrn         v8.4h, v8.4s, #\shift
        sqrshrn2        v8.8h, v9.4s, #\shift
        sqrshrn         v4.4h, v4.4s, #\shift
        sqrshrn2        v4.8h, v5.4s, #\shift
        str             q6, [x2, #896]
        str             q2, [x2, #1088]
        str             q8, [x2, #960]
        str             q4, [x2, #1024]
        ldp             q2, q3, [sp, #0]
        ldp             q4, q5, [sp, #32]
        str             q2, [x2, #0]
        str             q3, [x2, #1984]
        str             q4, [x2, #64]
        str             q5, [x2, #1920]
        ldp             q2, q3, [sp, #64]
        ldp             q4, q5, [sp, #96]
        str             q2, [x2, #128]
        str             q3, [x2, #1856]
        str             q4, [x2, #192]
        str             q5, [x2, #1792]
        ldp             q2, q3, [sp, #128]
        ldp             q4, q5, [sp, #160]
        str             q2, [x2, #256]
        str             q3, [x2, #1728]
        str             q4, [x2, #320]
        str             q5, [x2, #1664]
        ldp             q2, q3, [sp, #192]
        ldp             q4, q5, [sp, #224]
        str             q2, [x2, #384]
        str             q3, [x2, #1600]
        str             q4, [x2, #448]
        str             q5, [x2, #1536]
        add             x2, x2, #16
        subs            w3, w3, #1
        b.ne            1b
        ret
endfunc
.endm
function func_tr_32x4_r4_p1, export=0
        movrel          x4, trans
        ldr             q2, [x4, #16]
        ldp             q0, q1, [x4, #32]
        ldr             d17, [x0]
        ldr             d18, [x0, #64]
        ldr             d19, [x0, #128]
        ldr             d20, [x0, #192]
        sshll           v21.4s, v17.4h, #6
        smull           v3.4s, v19.4h, v2.h[0]
        smull           v4.4s, v18.4h, v0.h[0]
        add             v5.4s, v21.4s, v3.4s
        smlal           v4.4s, v20.4h, v0.h[0]
        add             v6.4s, v5.4s, v4.4s
        sub             v5.4s, v5.4s, v4.4s
        sqrshrn         v22.4h, v6.4s, #7
        sqrshrn2        v22.8h, v5.4s, #7
        smull           v3.4s, v19.4h, v2.h[1]
        smull           v4.4s, v18.4h, v0.h[0]
        add             v5.4s, v21.4s, v3.4s
        smlal           v4.4s, v20.4h, v0.h[4]
        add             v6.4s, v5.4s, v4.4s
        sub             v5.4s, v5.4s, v4.4s
        sqrshrn         v23.4h, v6.4s, #7
        sqrshrn2        v23.8h, v5.4s, #7
        smull           v3.4s, v19.4h, v2.h[2]
        smull           v4.4s, v18.4h, v0.h[2]
        add             v5.4s, v21.4s, v3.4s
        smlal           v4.4s, v20.4h, v0.h[7]
        add             v6.4s, v5.4s, v4.4s
        sub             v5.4s, v5.4s, v4.4s
        sqrshrn         v24.4h, v6.4s, #7
        sqrshrn2        v24.8h, v5.4s, #7
        smull           v3.4s, v19.4h, v2.h[3]
        smull           v4.4s, v18.4h, v0.h[3]
        add             v5.4s, v21.4s, v3.4s
        smlal           v4.4s, v20.4h, v1.h[2]
        add             v6.4s, v5.4s, v4.4s
        sub             v5.4s, v5.4s, v4.4s
        sqrshrn         v25.4h, v6.4s, #7
        sqrshrn2        v25.8h, v5.4s, #7
        smull           v3.4s, v19.4h, v2.h[4]
        smull           v4.4s, v18.4h, v0.h[4]
        add             v5.4s, v21.4s, v3.4s
        smlal           v4.4s, v20.4h, v1.h[5]
        add             v6.4s, v5.4s, v4.4s
        sub             v5.4s, v5.4s, v4.4s
        sqrshrn         v26.4h, v6.4s, #7
        sqrshrn2        v26.8h, v5.4s, #7
        smull           v3.4s, v19.4h, v2.h[5]
        smull           v4.4s, v18.4h, v0.h[5]
        add             v5.4s, v21.4s, v3.4s
        smlsl           v4.4s, v20.4h, v1.h[7]
        add             v6.4s, v5.4s, v4.4s
        sub             v5.4s, v5.4s, v4.4s
        sqrshrn         v27.4h, v6.4s, #7
        sqrshrn2        v27.8h, v5.4s, #7
        smull           v3.4s, v19.4h, v2.h[6]
        smull           v4.4s, v18.4h, v0.h[6]
        add             v5.4s, v21.4s, v3.4s
        smlsl           v4.4s, v20.4h, v1.h[4]
        add             v6.4s, v5.4s, v4.4s
        sub             v5.4s, v5.4s, v4.4s
        sqrshrn         v28.4h, v6.4s, #7
        sqrshrn2        v28.8h, v5.4s, #7
        smull           v3.4s, v19.4h, v2.h[7]
        smull           v4.4s, v18.4h, v0.h[7]
        add             v5.4s, v21.4s, v3.4s
        smlsl           v4.4s, v20.4h, v1.h[1]
        add             v6.4s, v5.4s, v4.4s
        sub             v5.4s, v5.4s, v4.4s
        sqrshrn         v29.4h, v6.4s, #7
        sqrshrn2        v29.8h, v5.4s, #7
        transpose_4x8H  v22, v23, v24, v25, v3, v4, v5, v6
        transpose_4x8H  v26, v27, v28, v29, v3, v4, v5, v6
        zip1            v3.2d,  v22.2d, v26.2d
        zip1            v4.2d,  v23.2d, v27.2d
        zip1            v5.2d,  v24.2d, v28.2d
        zip1            v6.2d,  v25.2d, v29.2d
        str             q3, [x0, #0]
        str             q4, [x0, #64]
        str             q5, [x0, #128]
        str             q6, [x0, #192]
        zip2            v3.2d,  v26.2d, v22.2d
        zip2            v4.2d,  v27.2d, v23.2d
        zip2            v5.2d,  v28.2d, v24.2d
        zip2            v6.2d,  v29.2d, v25.2d
        rev64           v3.8h,  v3.8h
        rev64           v4.8h,  v4.8h
        rev64           v5.8h,  v5.8h
        rev64           v6.8h,  v6.8h
        str             q3, [x0, #48]
        str             q4, [x0, #112]
        str             q5, [x0, #176]
        str             q6, [x0, #240]
        smull           v3.4s, v19.4h, v2.h[0]
        smull           v4.4s, v18.4h, v1.h[7]
        sub             v5.4s, v21.4s, v3.4s
        smlsl           v4.4s, v20.4h, v1.h[6]
        add             v6.4s, v5.4s, v4.4s
        sub             v5.4s, v5.4s, v4.4s
        sqrshrn         v22.4h, v6.4s, #7
        sqrshrn2        v22.8h, v5.4s, #7
        smull           v3.4s, v19.4h, v2.h[1]
        smull           v4.4s, v18.4h, v1.h[6]
        sub             v5.4s, v21.4s, v3.4s
        smlsl           v4.4s, v20.4h, v1.h[3]
        add             v6.4s, v5.4s, v4.4s
        sub             v5.4s, v5.4s, v4.4s
        sqrshrn         v23.4h, v6.4s, #7
        sqrshrn2        v23.8h, v5.4s, #7
        smull           v3.4s, v19.4h, v2.h[2]
        smull           v4.4s, v18.4h, v1.h[5]
        sub             v5.4s, v21.4s, v3.4s
        smlsl           v4.4s, v20.4h, v1.h[0]
        add             v6.4s, v5.4s, v4.4s
        sub             v5.4s, v5.4s, v4.4s
        sqrshrn         v24.4h, v6.4s, #7
        sqrshrn2        v24.8h, v5.4s, #7
        smull           v3.4s, v19.4h, v2.h[3]
        smull           v4.4s, v18.4h, v1.h[4]
        sub             v5.4s, v21.4s, v3.4s
        smlsl           v4.4s, v20.4h, v0.h[5]
        add             v6.4s, v5.4s, v4.4s
        sub             v5.4s, v5.4s, v4.4s
        sqrshrn         v25.4h, v6.4s, #7
        sqrshrn2        v25.8h, v5.4s, #7
        smull           v3.4s, v19.4h, v2.h[4]
        smull           v4.4s, v18.4h, v1.h[3]
        sub             v5.4s, v21.4s, v3.4s
        smlsl           v4.4s, v20.4h, v0.h[2]
        add             v6.4s, v5.4s, v4.4s
        sub             v5.4s, v5.4s, v4.4s
        sqrshrn         v26.4h, v6.4s, #7
        sqrshrn2        v26.8h, v5.4s, #7
        smull           v3.4s, v19.4h, v2.h[5]
        smull           v4.4s, v18.4h, v1.h[2]
        sub             v5.4s, v21.4s, v3.4s
        smlsl           v4.4s, v20.4h, v0.h[0]
        add             v6.4s, v5.4s, v4.4s
        sub             v5.4s, v5.4s, v4.4s
        sqrshrn         v27.4h, v6.4s, #7
        sqrshrn2        v27.8h, v5.4s, #7
        smull           v3.4s, v19.4h, v2.h[6]
        smull           v4.4s, v18.4h, v1.h[1]
        sub             v5.4s, v21.4s, v3.4s
        smlsl           v4.4s, v20.4h, v0.h[3]
        add             v6.4s, v5.4s, v4.4s
        sub             v5.4s, v5.4s, v4.4s
        sqrshrn         v28.4h, v6.4s, #7
        sqrshrn2        v28.8h, v5.4s, #7
        smull           v3.4s, v19.4h, v2.h[7]
        smull           v4.4s, v18.4h, v1.h[0]
        sub             v5.4s, v21.4s, v3.4s
        smlsl           v4.4s, v20.4h, v0.h[6]
        add             v6.4s, v5.4s, v4.4s
        sub             v5.4s, v5.4s, v4.4s
        sqrshrn         v29.4h, v6.4s, #7
        sqrshrn2        v29.8h, v5.4s, #7
        transpose_4x8H  v22, v23, v24, v25, v3, v4, v5, v6
        transpose_4x8H  v26, v27, v28, v29, v3, v4, v5, v6
        zip1            v3.2d,  v26.2d, v22.2d
        zip1            v4.2d,  v27.2d, v23.2d
        zip1            v5.2d,  v28.2d, v24.2d
        zip1            v6.2d,  v29.2d, v25.2d
        rev64           v3.8h,  v3.8h
        rev64           v4.8h,  v4.8h
        rev64           v5.8h,  v5.8h
        rev64           v6.8h,  v6.8h
        zip2            v7.2d,  v22.2d, v26.2d
        zip2            v16.2d, v23.2d, v27.2d
        zip2            v30.2d, v24.2d, v28.2d
        zip2            v31.2d, v25.2d, v29.2d
        stp             q3, q7,  [x0, #16]
        stp             q4, q16, [x0, #80]
        stp             q5, q30, [x0, #144]
        stp             q6, q31, [x0, #208]
        ret
endfunc
.macro def_tr_32x8_r4_p2 bitdepth, shift
function func_tr_32x8_r4_p2_\bitdepth, export=0
        movrel          x4, trans
        ldr             q2, [x4, #16]
        ldp             q0, q1, [x4, #32]
        mov             x2, x0
        mov             w3, #4
1:
        ldr             q17, [x2]
        ldr             q18, [x2, #64]
        ldr             q19, [x2, #128]
        ldr             q20, [x2, #192]
        sshll           v21.4s, v17.4h, #6
        sshll2          v22.4s, v17.8h, #6
        smull           v3.4s,  v19.4h, v2.h[0]
        smull2          v4.4s,  v19.8h, v2.h[0]
        smull           v5.4s, v18.4h, v0.h[0]
        smull2          v6.4s, v18.8h, v0.h[0]
        smull           v7.4s, v18.4h, v1.h[7]
        smull2          v16.4s, v18.8h, v1.h[7]
        smlal           v5.4s, v20.4h, v0.h[0]
        smlal2          v6.4s, v20.8h, v0.h[0]
        smlsl           v7.4s, v20.4h, v1.h[6]
        smlsl2          v16.4s, v20.8h, v1.h[6]
        add             v23.4s, v21.4s, v3.4s
        add             v24.4s, v22.4s, v4.4s
        sub             v25.4s, v21.4s, v3.4s
        sub             v26.4s, v22.4s, v4.4s
        add             v27.4s, v23.4s, v5.4s
        sub             v23.4s, v23.4s, v5.4s
        add             v28.4s, v24.4s, v6.4s
        sub             v24.4s, v24.4s, v6.4s
        sqrshrn         v27.4h, v27.4s, #\shift
        sqrshrn2        v27.8h, v28.4s, #\shift
        sqrshrn         v23.4h, v23.4s, #\shift
        sqrshrn2        v23.8h, v24.4s, #\shift
        str             q27, [x2, #0]
        str             q23, [x2, #1984]
        add             v29.4s, v25.4s, v7.4s
        sub             v25.4s, v25.4s, v7.4s
        add             v30.4s, v26.4s, v16.4s
        sub             v26.4s, v26.4s, v16.4s
        sqrshrn         v29.4h, v29.4s, #\shift
        sqrshrn2        v29.8h, v30.4s, #\shift
        sqrshrn         v25.4h, v25.4s, #\shift
        sqrshrn2        v25.8h, v26.4s, #\shift
        str             q29, [x2, #960]
        str             q25, [x2, #1024]
        smull           v3.4s,  v19.4h, v2.h[1]
        smull2          v4.4s,  v19.8h, v2.h[1]
        smull           v5.4s, v18.4h, v0.h[0]
        smull2          v6.4s, v18.8h, v0.h[0]
        smull           v7.4s, v18.4h, v1.h[6]
        smull2          v16.4s, v18.8h, v1.h[6]
        smlal           v5.4s, v20.4h, v0.h[4]
        smlal2          v6.4s, v20.8h, v0.h[4]
        smlsl           v7.4s, v20.4h, v1.h[3]
        smlsl2          v16.4s, v20.8h, v1.h[3]
        add             v23.4s, v21.4s, v3.4s
        add             v24.4s, v22.4s, v4.4s
        sub             v25.4s, v21.4s, v3.4s
        sub             v26.4s, v22.4s, v4.4s
        add             v27.4s, v23.4s, v5.4s
        sub             v23.4s, v23.4s, v5.4s
        add             v28.4s, v24.4s, v6.4s
        sub             v24.4s, v24.4s, v6.4s
        sqrshrn         v27.4h, v27.4s, #\shift
        sqrshrn2        v27.8h, v28.4s, #\shift
        sqrshrn         v23.4h, v23.4s, #\shift
        sqrshrn2        v23.8h, v24.4s, #\shift
        str             q27, [x2, #64]
        str             q23, [x2, #1920]
        add             v29.4s, v25.4s, v7.4s
        sub             v25.4s, v25.4s, v7.4s
        add             v30.4s, v26.4s, v16.4s
        sub             v26.4s, v26.4s, v16.4s
        sqrshrn         v29.4h, v29.4s, #\shift
        sqrshrn2        v29.8h, v30.4s, #\shift
        sqrshrn         v25.4h, v25.4s, #\shift
        sqrshrn2        v25.8h, v26.4s, #\shift
        str             q29, [x2, #896]
        str             q25, [x2, #1088]
        smull           v3.4s,  v19.4h, v2.h[2]
        smull2          v4.4s,  v19.8h, v2.h[2]
        smull           v5.4s, v18.4h, v0.h[2]
        smull2          v6.4s, v18.8h, v0.h[2]
        smull           v7.4s, v18.4h, v1.h[5]
        smull2          v16.4s, v18.8h, v1.h[5]
        smlal           v5.4s, v20.4h, v0.h[7]
        smlal2          v6.4s, v20.8h, v0.h[7]
        smlsl           v7.4s, v20.4h, v1.h[0]
        smlsl2          v16.4s, v20.8h, v1.h[0]
        add             v23.4s, v21.4s, v3.4s
        add             v24.4s, v22.4s, v4.4s
        sub             v25.4s, v21.4s, v3.4s
        sub             v26.4s, v22.4s, v4.4s
        add             v27.4s, v23.4s, v5.4s
        sub             v23.4s, v23.4s, v5.4s
        add             v28.4s, v24.4s, v6.4s
        sub             v24.4s, v24.4s, v6.4s
        sqrshrn         v27.4h, v27.4s, #\shift
        sqrshrn2        v27.8h, v28.4s, #\shift
        sqrshrn         v23.4h, v23.4s, #\shift
        sqrshrn2        v23.8h, v24.4s, #\shift
        str             q27, [x2, #128]
        str             q23, [x2, #1856]
        add             v29.4s, v25.4s, v7.4s
        sub             v25.4s, v25.4s, v7.4s
        add             v30.4s, v26.4s, v16.4s
        sub             v26.4s, v26.4s, v16.4s
        sqrshrn         v29.4h, v29.4s, #\shift
        sqrshrn2        v29.8h, v30.4s, #\shift
        sqrshrn         v25.4h, v25.4s, #\shift
        sqrshrn2        v25.8h, v26.4s, #\shift
        str             q29, [x2, #832]
        str             q25, [x2, #1152]
        smull           v3.4s,  v19.4h, v2.h[3]
        smull2          v4.4s,  v19.8h, v2.h[3]
        smull           v5.4s, v18.4h, v0.h[3]
        smull2          v6.4s, v18.8h, v0.h[3]
        smull           v7.4s, v18.4h, v1.h[4]
        smull2          v16.4s, v18.8h, v1.h[4]
        smlal           v5.4s, v20.4h, v1.h[2]
        smlal2          v6.4s, v20.8h, v1.h[2]
        smlsl           v7.4s, v20.4h, v0.h[5]
        smlsl2          v16.4s, v20.8h, v0.h[5]
        add             v23.4s, v21.4s, v3.4s
        add             v24.4s, v22.4s, v4.4s
        sub             v25.4s, v21.4s, v3.4s
        sub             v26.4s, v22.4s, v4.4s
        add             v27.4s, v23.4s, v5.4s
        sub             v23.4s, v23.4s, v5.4s
        add             v28.4s, v24.4s, v6.4s
        sub             v24.4s, v24.4s, v6.4s
        sqrshrn         v27.4h, v27.4s, #\shift
        sqrshrn2        v27.8h, v28.4s, #\shift
        sqrshrn         v23.4h, v23.4s, #\shift
        sqrshrn2        v23.8h, v24.4s, #\shift
        str             q27, [x2, #192]
        str             q23, [x2, #1792]
        add             v29.4s, v25.4s, v7.4s
        sub             v25.4s, v25.4s, v7.4s
        add             v30.4s, v26.4s, v16.4s
        sub             v26.4s, v26.4s, v16.4s
        sqrshrn         v29.4h, v29.4s, #\shift
        sqrshrn2        v29.8h, v30.4s, #\shift
        sqrshrn         v25.4h, v25.4s, #\shift
        sqrshrn2        v25.8h, v26.4s, #\shift
        str             q29, [x2, #768]
        str             q25, [x2, #1216]
        smull           v3.4s,  v19.4h, v2.h[4]
        smull2          v4.4s,  v19.8h, v2.h[4]
        smull           v5.4s, v18.4h, v0.h[4]
        smull2          v6.4s, v18.8h, v0.h[4]
        smull           v7.4s, v18.4h, v1.h[3]
        smull2          v16.4s, v18.8h, v1.h[3]
        smlal           v5.4s, v20.4h, v1.h[5]
        smlal2          v6.4s, v20.8h, v1.h[5]
        smlsl           v7.4s, v20.4h, v0.h[2]
        smlsl2          v16.4s, v20.8h, v0.h[2]
        add             v23.4s, v21.4s, v3.4s
        add             v24.4s, v22.4s, v4.4s
        sub             v25.4s, v21.4s, v3.4s
        sub             v26.4s, v22.4s, v4.4s
        add             v27.4s, v23.4s, v5.4s
        sub             v23.4s, v23.4s, v5.4s
        add             v28.4s, v24.4s, v6.4s
        sub             v24.4s, v24.4s, v6.4s
        sqrshrn         v27.4h, v27.4s, #\shift
        sqrshrn2        v27.8h, v28.4s, #\shift
        sqrshrn         v23.4h, v23.4s, #\shift
        sqrshrn2        v23.8h, v24.4s, #\shift
        str             q27, [x2, #256]
        str             q23, [x2, #1728]
        add             v29.4s, v25.4s, v7.4s
        sub             v25.4s, v25.4s, v7.4s
        add             v30.4s, v26.4s, v16.4s
        sub             v26.4s, v26.4s, v16.4s
        sqrshrn         v29.4h, v29.4s, #\shift
        sqrshrn2        v29.8h, v30.4s, #\shift
        sqrshrn         v25.4h, v25.4s, #\shift
        sqrshrn2        v25.8h, v26.4s, #\shift
        str             q29, [x2, #704]
        str             q25, [x2, #1280]
        smull           v3.4s,  v19.4h, v2.h[5]
        smull2          v4.4s,  v19.8h, v2.h[5]
        smull           v5.4s, v18.4h, v0.h[5]
        smull2          v6.4s, v18.8h, v0.h[5]
        smull           v7.4s, v18.4h, v1.h[2]
        smull2          v16.4s, v18.8h, v1.h[2]
        smlsl           v5.4s, v20.4h, v1.h[7]
        smlsl2          v6.4s, v20.8h, v1.h[7]
        smlsl           v7.4s, v20.4h, v0.h[0]
        smlsl2          v16.4s, v20.8h, v0.h[0]
        add             v23.4s, v21.4s, v3.4s
        add             v24.4s, v22.4s, v4.4s
        sub             v25.4s, v21.4s, v3.4s
        sub             v26.4s, v22.4s, v4.4s
        add             v27.4s, v23.4s, v5.4s
        sub             v23.4s, v23.4s, v5.4s
        add             v28.4s, v24.4s, v6.4s
        sub             v24.4s, v24.4s, v6.4s
        sqrshrn         v27.4h, v27.4s, #\shift
        sqrshrn2        v27.8h, v28.4s, #\shift
        sqrshrn         v23.4h, v23.4s, #\shift
        sqrshrn2        v23.8h, v24.4s, #\shift
        str             q27, [x2, #320]
        str             q23, [x2, #1664]
        add             v29.4s, v25.4s, v7.4s
        sub             v25.4s, v25.4s, v7.4s
        add             v30.4s, v26.4s, v16.4s
        sub             v26.4s, v26.4s, v16.4s
        sqrshrn         v29.4h, v29.4s, #\shift
        sqrshrn2        v29.8h, v30.4s, #\shift
        sqrshrn         v25.4h, v25.4s, #\shift
        sqrshrn2        v25.8h, v26.4s, #\shift
        str             q29, [x2, #640]
        str             q25, [x2, #1344]
        smull           v3.4s,  v19.4h, v2.h[6]
        smull2          v4.4s,  v19.8h, v2.h[6]
        smull           v5.4s, v18.4h, v0.h[6]
        smull2          v6.4s, v18.8h, v0.h[6]
        smull           v7.4s, v18.4h, v1.h[1]
        smull2          v16.4s, v18.8h, v1.h[1]
        smlsl           v5.4s, v20.4h, v1.h[4]
        smlsl2          v6.4s, v20.8h, v1.h[4]
        smlsl           v7.4s, v20.4h, v0.h[3]
        smlsl2          v16.4s, v20.8h, v0.h[3]
        add             v23.4s, v21.4s, v3.4s
        add             v24.4s, v22.4s, v4.4s
        sub             v25.4s, v21.4s, v3.4s
        sub             v26.4s, v22.4s, v4.4s
        add             v27.4s, v23.4s, v5.4s
        sub             v23.4s, v23.4s, v5.4s
        add             v28.4s, v24.4s, v6.4s
        sub             v24.4s, v24.4s, v6.4s
        sqrshrn         v27.4h, v27.4s, #\shift
        sqrshrn2        v27.8h, v28.4s, #\shift
        sqrshrn         v23.4h, v23.4s, #\shift
        sqrshrn2        v23.8h, v24.4s, #\shift
        str             q27, [x2, #384]
        str             q23, [x2, #1600]
        add             v29.4s, v25.4s, v7.4s
        sub             v25.4s, v25.4s, v7.4s
        add             v30.4s, v26.4s, v16.4s
        sub             v26.4s, v26.4s, v16.4s
        sqrshrn         v29.4h, v29.4s, #\shift
        sqrshrn2        v29.8h, v30.4s, #\shift
        sqrshrn         v25.4h, v25.4s, #\shift
        sqrshrn2        v25.8h, v26.4s, #\shift
        str             q29, [x2, #576]
        str             q25, [x2, #1408]
        smull           v3.4s,  v19.4h, v2.h[7]
        smull2          v4.4s,  v19.8h, v2.h[7]
        smull           v5.4s, v18.4h, v0.h[7]
        smull2          v6.4s, v18.8h, v0.h[7]
        smull           v7.4s, v18.4h, v1.h[0]
        smull2          v16.4s, v18.8h, v1.h[0]
        smlsl           v5.4s, v20.4h, v1.h[1]
        smlsl2          v6.4s, v20.8h, v1.h[1]
        smlsl           v7.4s, v20.4h, v0.h[6]
        smlsl2          v16.4s, v20.8h, v0.h[6]
        add             v23.4s, v21.4s, v3.4s
        add             v24.4s, v22.4s, v4.4s
        sub             v25.4s, v21.4s, v3.4s
        sub             v26.4s, v22.4s, v4.4s
        add             v27.4s, v23.4s, v5.4s
        sub             v23.4s, v23.4s, v5.4s
        add             v28.4s, v24.4s, v6.4s
        sub             v24.4s, v24.4s, v6.4s
        sqrshrn         v27.4h, v27.4s, #\shift
        sqrshrn2        v27.8h, v28.4s, #\shift
        sqrshrn         v23.4h, v23.4s, #\shift
        sqrshrn2        v23.8h, v24.4s, #\shift
        str             q27, [x2, #448]
        str             q23, [x2, #1536]
        add             v29.4s, v25.4s, v7.4s
        sub             v25.4s, v25.4s, v7.4s
        add             v30.4s, v26.4s, v16.4s
        sub             v26.4s, v26.4s, v16.4s
        sqrshrn         v29.4h, v29.4s, #\shift
        sqrshrn2        v29.8h, v30.4s, #\shift
        sqrshrn         v25.4h, v25.4s, #\shift
        sqrshrn2        v25.8h, v26.4s, #\shift
        str             q29, [x2, #512]
        str             q25, [x2, #1472]
        add             x2, x2, #16
        subs            w3, w3, #1
        b.ne            1b
        ret
endfunc
.endm

def_tr_32x8 func_tr_32x8_p1, 16, 7
def_tr_32x8 func_tr_32x8_r16_p1, 8, 7
.irp bd, 8, 10, 12
def_tr_32x8 func_tr_32x8_p2_\bd, 16, (20 - \bd)
def_tr_32x8 func_tr_32x8_r16_p2_\bd, 8, (20 - \bd)
def_tr_32x8 func_tr_32x8_r8_p2_\bd, 4, (20 - \bd)
def_tr_32x8_r4_p2 \bd, (20 - \bd)
.endr

.macro idct_32x32 bitdepth
function ff_hevc_idct_32x32_\bitdepth\()_neon, export=1
        cmp             w1, #4
        b.le            4f

        stp             x29, x30, [sp, #-80]!
        stp             d8,  d9,  [sp, #16]
        stp             d10, d11, [sp, #32]
        stp             d12, d13, [sp, #48]
        stp             d14, d15, [sp, #64]
        sub             sp,  sp,  #512

        cmp             w1, #16
        b.le            1f

        cmp             w1, #24
        mov             w3, #3
        mov             w4, #4
        csel            w3, w3, w4, le
        bl              func_tr_32x8_p1
        bl              func_transpose_32x32
        mov             w3, #4
        bl              func_tr_32x8_p2_\bitdepth
        bl              func_transpose_32x32
        b               3f
1:
        cmp             w1, #8
        b.le            2f

        mov             w3, #2
        bl              func_tr_32x8_r16_p1
        bl              func_transpose_32x32_left16
        mov             w3, #4
        bl              func_tr_32x8_r16_p2_\bitdepth
        bl              func_transpose_32x32
        b               3f
2:
        mov             w3, #1
        bl              func_tr_32x8_r16_p1
        bl              func_transpose_32x32_left8
        mov             w3, #4
        bl              func_tr_32x8_r8_p2_\bitdepth
        bl              func_transpose_32x32
3:
        add             sp,  sp,  #512
        ldp             d14, d15, [sp, #64]
        ldp             d12, d13, [sp, #48]
        ldp             d10, d11, [sp, #32]
        ldp             d8,  d9,  [sp, #16]
        ldp             x29, x30, [sp], #80
        ret
4:
        mov             x15, x30
        bl              func_tr_32x4_r4_p1
        bl              func_tr_32x8_r4_p2_\bitdepth
        bl              func_transpose_32x32
        mov             x30, x15
        ret
endfunc
.endm

.irp bd, 8, 10, 12
idct_4x4 \bd
idct_8x8 \bd
idct_16x16 \bd
idct_32x32 \bd
.endr

#if HAVE_DOTPROD && !HAVE_BIGENDIAN
ENABLE_DOTPROD

const trans32_i8, align=4
        .byte            90,  90,  88,  85,  82,  78,  73,  67,  61,  54,  46,  38,  31,  22,  13,   4
        .byte            90,  82,  67,  46,  22,  -4, -31, -54, -73, -85, -90, -88, -78, -61, -38, -13
        .byte            88,  67,  31, -13, -54, -82, -90, -78, -46,  -4,  38,  73,  90,  85,  61,  22
        .byte            85,  46, -13, -67, -90, -73, -22,  38,  82,  88,  54,  -4, -61, -90, -78, -31
        .byte            82,  22, -54, -90, -61,  13,  78,  85,  31, -46, -90, -67,   4,  73,  88,  38
        .byte            78,  -4, -82, -73,  13,  85,  67, -22, -88, -61,  31,  90,  54, -38, -90, -46
        .byte            73, -31, -90, -22,  78,  67, -38, -90, -13,  82,  61, -46, -88,  -4,  85,  54
        .byte            67, -54, -78,  38,  85, -22, -90,   4,  90,  13, -88, -31,  82,  46, -73, -61
        .byte            61, -73, -46,  82,  31, -88, -13,  90,  -4, -90,  22,  85, -38, -78,  54,  67
        .byte            54, -85,  -4,  88, -46, -61,  82,  13, -90,  38,  67, -78, -22,  90, -31, -73
        .byte            46, -90,  38,  54, -90,  31,  61, -88,  22,  67, -85,  13,  73, -82,   4,  78
        .byte            38, -88,  73,  -4, -67,  90, -46, -31,  85, -78,  13,  61, -90,  54,  22, -82
        .byte            31, -78,  90, -61,   4,  54, -88,  82, -38, -22,  73, -90,  67, -13, -46,  85
        .byte            22, -61,  85, -90,  73, -38,  -4,  46, -78,  90, -82,  54, -13, -31,  67, -88
        .byte            13, -38,  61, -78,  88, -90,  85, -73,  54, -31,   4,  22, -46,  67, -82,  90
        .byte             4, -13,  22, -31,  38, -46,  54, -61,  67, -73,  78, -82,  85, -88,  90, -90
endconst

const bias32_16, align=4
        .word           118016, -39424, 24064, -17408
        .word           13568, -11008, 9984, -9216
        .word           7936, -7424, 6656, -6400
        .word           6400, -6144, 5888, -5888
endconst
const bias32_8, align=4
        .word           83584, 27904, -16768, -12288
        .word           9600, 7936, -6784, -6400
        .word           5632, 5248, -4864, -4480
        .word           4352, 4224, -4096, -4224
endconst

.macro pack_4rows_8cols_dot base_off, d0, d1, d2, d3, use_i8mm
        ldr             q0, [x2, #(\base_off + 0 * 64)]
        ldr             q1, [x2, #(\base_off + 2 * 64)]
        ldr             q2, [x2, #(\base_off + 4 * 64)]
        ldr             q3, [x2, #(\base_off + 6 * 64)]
        transpose_4x8H  v0, v1, v2, v3, v4, v5, v6, v7
        zip1            v4.2d, v0.2d, v1.2d
        zip1            v5.2d, v2.2d, v3.2d
        zip2            v6.2d, v0.2d, v1.2d
        zip2            v7.2d, v2.2d, v3.2d
        uzp1            v\d0\().16b, v4.16b, v5.16b
        uzp2            v\d1\().16b, v4.16b, v5.16b
        uzp1            v\d2\().16b, v6.16b, v7.16b
        uzp2            v\d3\().16b, v6.16b, v7.16b
.if \use_i8mm == 0
        eor             v\d0\().16b, v\d0\().16b, v15.16b
        eor             v\d2\().16b, v\d2\().16b, v15.16b
.endif
.endm

.macro dot_batch_3 k0, nrows_odd, shift, use_i8mm, lo_op
        ldp             q0, q1, [x6, #(\k0 * 16)]
        ldr             q2,     [x6, #((\k0 + 2) * 16)]
.if \use_i8mm
        movi            v3.4s,  #0
        movi            v4.4s,  #0
        movi            v5.4s,  #0
        movi            v6.4s,  #0
        movi            v7.4s,  #0
        movi            v8.4s,  #0
        movi            v9.4s,  #0
        movi            v10.4s, #0
        movi            v11.4s, #0
        movi            v12.4s, #0
        movi            v13.4s, #0
        movi            v14.4s, #0
.else
        ldr             q15, [x7, #((\k0 / 4) * 16)]
        dup             v3.4s,  v15.s[\k0 % 4]
        mov             v5.16b, v3.16b
        movi            v4.4s,  #0
        movi            v6.4s,  #0
.if ((\k0 + 1) / 4) != (\k0 / 4)
        ldr             q15, [x7, #(((\k0 + 1) / 4) * 16)]
.endif
        dup             v7.4s,  v15.s[(\k0 + 1) % 4]
        mov             v9.16b, v7.16b
        movi            v8.4s,  #0
        movi            v10.4s, #0
.if ((\k0 + 2) / 4) != ((\k0 + 1) / 4)
        ldr             q15, [x7, #(((\k0 + 2) / 4) * 16)]
.endif
        dup             v11.4s, v15.s[(\k0 + 2) % 4]
        mov             v13.16b, v11.16b
        movi            v12.4s, #0
        movi            v14.4s, #0
.endif
        dot_accum_3     0, 16, 17, 18, 19, \lo_op
        dot_accum_3     1, 20, 21, 22, 23, \lo_op
.if \nrows_odd == 16
        dot_accum_3     2, 24, 25, 26, 27, \lo_op
        dot_accum_3     3, 28, 29, 30, 31, \lo_op
.endif
        shl             v4.4s,  v4.4s,  #8
        shl             v6.4s,  v6.4s,  #8
        shl             v8.4s,  v8.4s,  #8
        shl             v10.4s, v10.4s, #8
        shl             v12.4s, v12.4s, #8
        shl             v14.4s, v14.4s, #8
        add             v3.4s,  v3.4s,  v4.4s
        add             v5.4s,  v5.4s,  v6.4s
        add             v7.4s,  v7.4s,  v8.4s
        add             v9.4s,  v9.4s,  v10.4s
        add             v11.4s, v11.4s, v12.4s
        add             v13.4s, v13.4s, v14.4s
        dot_finish_one  \k0,       3,  5,  0, 1,  2,  4, \shift
        dot_finish_one  (\k0 + 1), 7,  9,  6, 8, 10, 12, \shift
        dot_finish_one  (\k0 + 2), 11, 13, 0, 1, 14, 15, \shift
.endm

.macro dot_batch_2 k0, nrows_odd, shift, use_i8mm, lo_op
        ldp             q0, q1, [x6, #(\k0 * 16)]
.if \use_i8mm
        movi            v3.4s,  #0
        movi            v4.4s,  #0
        movi            v5.4s,  #0
        movi            v6.4s,  #0
        movi            v7.4s,  #0
        movi            v8.4s,  #0
        movi            v9.4s,  #0
        movi            v10.4s, #0
.else
        ldr             q15, [x7, #((\k0 / 4) * 16)]
        dup             v3.4s,  v15.s[\k0 % 4]
        mov             v5.16b, v3.16b
        movi            v4.4s,  #0
        movi            v6.4s,  #0
        dup             v7.4s,  v15.s[(\k0 + 1) % 4]
        mov             v9.16b, v7.16b
        movi            v8.4s,  #0
        movi            v10.4s, #0
.endif
        dot_accum_2     0, 16, 17, 18, 19, \lo_op
        dot_accum_2     1, 20, 21, 22, 23, \lo_op
.if \nrows_odd == 16
        dot_accum_2     2, 24, 25, 26, 27, \lo_op
        dot_accum_2     3, 28, 29, 30, 31, \lo_op
.endif
        shl             v4.4s,  v4.4s,  #8
        shl             v6.4s,  v6.4s,  #8
        shl             v8.4s,  v8.4s,  #8
        shl             v10.4s, v10.4s, #8
        add             v3.4s,  v3.4s,  v4.4s
        add             v5.4s,  v5.4s,  v6.4s
        add             v7.4s,  v7.4s,  v8.4s
        add             v9.4s,  v9.4s,  v10.4s
        dot_finish_one  \k0,       3, 5, 0, 1,  2,  4, \shift
        dot_finish_one  (\k0 + 1), 7, 9, 6, 8, 10, 12, \shift
.endm

.macro dot_accum_3 g, loL, hiL, loH, hiH, lo_op
        \lo_op         v3.4s,  v\loL\().16b, v0.4b[\g]
        sdot            v4.4s,  v\hiL\().16b, v0.4b[\g]
        \lo_op         v5.4s,  v\loH\().16b, v0.4b[\g]
        sdot            v6.4s,  v\hiH\().16b, v0.4b[\g]
        \lo_op         v7.4s,  v\loL\().16b, v1.4b[\g]
        sdot            v8.4s,  v\hiL\().16b, v1.4b[\g]
        \lo_op         v9.4s,  v\loH\().16b, v1.4b[\g]
        sdot            v10.4s, v\hiH\().16b, v1.4b[\g]
        \lo_op         v11.4s, v\loL\().16b, v2.4b[\g]
        sdot            v12.4s, v\hiL\().16b, v2.4b[\g]
        \lo_op         v13.4s, v\loH\().16b, v2.4b[\g]
        sdot            v14.4s, v\hiH\().16b, v2.4b[\g]
.endm

.macro dot_accum_2 g, loL, hiL, loH, hiH, lo_op
        \lo_op         v3.4s,  v\loL\().16b, v0.4b[\g]
        sdot            v4.4s,  v\hiL\().16b, v0.4b[\g]
        \lo_op         v5.4s,  v\loH\().16b, v0.4b[\g]
        sdot            v6.4s,  v\hiH\().16b, v0.4b[\g]
        \lo_op         v7.4s,  v\loL\().16b, v1.4b[\g]
        sdot            v8.4s,  v\hiL\().16b, v1.4b[\g]
        \lo_op         v9.4s,  v\loH\().16b, v1.4b[\g]
        sdot            v10.4s, v\hiH\().16b, v1.4b[\g]
.endm

.macro dot_finish_one k, ol, oh, t0, t1, t2, t3, shift
        ldp             q\t0, q\t1, [sp, #(\k * 32)]
        add             v\t2\().4s, v\t0\().4s, v\ol\().4s
        sub             v\t0\().4s, v\t0\().4s, v\ol\().4s
        add             v\t3\().4s, v\t1\().4s, v\oh\().4s
        sub             v\t1\().4s, v\t1\().4s, v\oh\().4s
        sqrshrn         v\t2\().4h, v\t2\().4s, #\shift
        sqrshrn2        v\t2\().8h, v\t3\().4s, #\shift
        sqrshrn         v\t0\().4h, v\t0\().4s, #\shift
        sqrshrn2        v\t0\().8h, v\t1\().4s, #\shift
        str             q\t2, [x2, #(\k * 64)]
        str             q\t0, [x2, #((31 - \k) * 64)]
.endm

.macro def_tr_32x8_dot name, nrows_odd, shift, use_i8mm, lo_op
function \name, export=0
        movrel          x4, trans
        movrel          x6, trans32_i8
.if \use_i8mm == 0
        movrel          x7, bias32_\nrows_odd
.endif
        mov             x2, x0
1:
        ldp             q0, q1, [x4]
.if \nrows_odd == 16
        tr_16x8_core    64, 2, 8, 0, 1
.else
        tr_16x8_core    64, 2, 4, 0, 1
.endif
.if \use_i8mm == 0
        movi            v15.16b, #0x80
.endif
        pack_4rows_8cols_dot  (1 * 64), 16, 17, 18, 19, \use_i8mm
        pack_4rows_8cols_dot  (9 * 64), 20, 21, 22, 23, \use_i8mm
.if \nrows_odd == 16
        pack_4rows_8cols_dot (17 * 64), 24, 25, 26, 27, \use_i8mm
        pack_4rows_8cols_dot (25 * 64), 28, 29, 30, 31, \use_i8mm
.endif
        dot_batch_3      0, \nrows_odd, \shift, \use_i8mm, \lo_op
        dot_batch_3      3, \nrows_odd, \shift, \use_i8mm, \lo_op
        dot_batch_3      6, \nrows_odd, \shift, \use_i8mm, \lo_op
        dot_batch_3      9, \nrows_odd, \shift, \use_i8mm, \lo_op
        dot_batch_2     12, \nrows_odd, \shift, \use_i8mm, \lo_op
        dot_batch_2     14, \nrows_odd, \shift, \use_i8mm, \lo_op
        add             x2, x2, #16
        subs            w3, w3, #1
        b.ne            1b
        ret
endfunc
.endm

.macro idct_32x32_ext bitdepth, ext, hsuf
function ff_hevc_idct_32x32_\bitdepth\()_\ext, export=1
        cmp             w1, #4
        b.le            4f

        stp             x29, x30, [sp, #-80]!
        stp             d8,  d9,  [sp, #16]
        stp             d10, d11, [sp, #32]
        stp             d12, d13, [sp, #48]
        stp             d14, d15, [sp, #64]
        sub             sp,  sp,  #512

        cmp             w1, #16
        b.le            1f

        cmp             w1, #24
        mov             w3, #3
        mov             w4, #4
        csel            w3, w3, w4, le
        bl              func_tr_32x8_p1_\hsuf
        bl              func_transpose_32x32
        mov             w3, #4
        bl              func_tr_32x8_p2_\bitdepth\()_\hsuf
        bl              func_transpose_32x32
        b               3f
1:
        cmp             w1, #8
        b.le            2f

        mov             w3, #2
        bl              func_tr_32x8_r16_p1_\hsuf
        bl              func_transpose_32x32_left16
        mov             w3, #4
        bl              func_tr_32x8_r16_p2_\bitdepth\()_\hsuf
        bl              func_transpose_32x32
        b               3f
2:
        mov             w3, #1
        bl              func_tr_32x8_r16_p1
        bl              func_transpose_32x32_left8
        mov             w3, #4
        bl              func_tr_32x8_r8_p2_\bitdepth
        bl              func_transpose_32x32
3:
        add             sp,  sp,  #512
        ldp             d14, d15, [sp, #64]
        ldp             d12, d13, [sp, #48]
        ldp             d10, d11, [sp, #32]
        ldp             d8,  d9,  [sp, #16]
        ldp             x29, x30, [sp], #80
        ret
4:
        mov             x15, x30
        bl              func_tr_32x4_r4_p1
        bl              func_tr_32x8_r4_p2_\bitdepth
        bl              func_transpose_32x32
        mov             x30, x15
        ret
endfunc
.endm

def_tr_32x8_dot func_tr_32x8_p1_dp, 16, 7, 0, sdot
def_tr_32x8_dot func_tr_32x8_r16_p1_dp, 8, 7, 0, sdot
.irp bd, 8, 10, 12
def_tr_32x8_dot func_tr_32x8_p2_\bd\()_dp, 16, (20 - \bd), 0, sdot
def_tr_32x8_dot func_tr_32x8_r16_p2_\bd\()_dp, 8, (20 - \bd), 0, sdot
idct_32x32_ext  \bd, dotprod, dp
.endr

#if HAVE_I8MM
ENABLE_I8MM
def_tr_32x8_dot func_tr_32x8_p1_i8mm, 16, 7, 1, usdot
def_tr_32x8_dot func_tr_32x8_r16_p1_i8mm, 8, 7, 1, usdot
.irp bd, 8, 10, 12
def_tr_32x8_dot func_tr_32x8_p2_\bd\()_i8mm, 16, (20 - \bd), 1, usdot
def_tr_32x8_dot func_tr_32x8_r16_p2_\bd\()_i8mm, 8, (20 - \bd), 1, usdot
idct_32x32_ext  \bd, i8mm, i8mm
.endr
DISABLE_I8MM
#endif // HAVE_I8MM

DISABLE_DOTPROD
#endif // HAVE_DOTPROD && !HAVE_BIGENDIAN


.macro tr4_luma_shift r0, r1, r2, r3, shift
        saddl           v0.4s, \r0, \r2
        saddl           v1.4s, \r2, \r3
        ssubl           v2.4s, \r0, \r3
        smull           v3.4s, \r1, v21.4h

        saddl           v7.4s, \r0, \r3
        ssubw           v7.4s, v7.4s, \r2
        mul             v7.4s, v7.4s, v18.4s

        mul             v5.4s, v0.4s, v19.4s
        mul             v6.4s, v1.4s, v20.4s
        add             v5.4s, v5.4s, v6.4s
        add             v5.4s, v5.4s, v3.4s

        mul             v1.4s, v1.4s, v19.4s
        mul             v6.4s, v2.4s, v20.4s
        sub             v6.4s, v6.4s, v1.4s
        add             v6.4s, v6.4s, v3.4s

        mul             v0.4s, v0.4s, v20.4s
        mul             v2.4s, v2.4s, v19.4s
        add             v0.4s, v0.4s, v2.4s
        sub             v0.4s, v0.4s, v3.4s

        sqrshrn         \r0, v5.4s, #\shift
        sqrshrn         \r1, v6.4s, #\shift
        sqrshrn         \r2, v7.4s, #\shift
        sqrshrn         \r3, v0.4s, #\shift
.endm

.macro transform_luma_4x4 bitdepth
function ff_hevc_transform_luma_4x4_neon_\bitdepth, export=1
        ld1             {v28.4h-v31.4h}, [x0]
        movi            v18.4s, #74
        movi            v19.4s, #29
        movi            v20.4s, #55
        movi            v21.4h, #74

        tr4_luma_shift  v28.4h, v29.4h, v30.4h, v31.4h, 7
        transpose_4x4H  v28, v29, v30, v31, v22, v23, v24, v25

        tr4_luma_shift  v28.4h, v29.4h, v30.4h, v31.4h, (20 - \bitdepth)
        transpose_4x4H  v28, v29, v30, v31, v22, v23, v24, v25

        st1             {v28.4h-v31.4h}, [x0]
        ret
endfunc
.endm

transform_luma_4x4 8
transform_luma_4x4 10
transform_luma_4x4 12

.macro idct_8x8_dc_store offset
.irp    i, 0x0, 0x20, 0x40, 0x60
        stp             q0, q0, [x0, #(\offset + \i)]
.endr
.endm

.macro idct_16x16_dc_store
.irp    index, 0x0, 0x80, 0x100, 0x180
        idct_8x8_dc_store offset=\index
.endr
.endm

// void ff_hevc_idct_NxN_dc_DEPTH_neon(int16_t *coeffs)
.macro idct_dc size
function ff_hevc_idct_\size\()x\size\()_dc_10_neon, export=1
        ldrsh           w1, [x0]
        add             w1, w1, #1
        asr             w1, w1, #1
        add             w1, w1, #(1 << (13 - 10))
        asr             w1, w1, #(14 - 10)
        b               2f
endfunc

function ff_hevc_idct_\size\()x\size\()_dc_12_neon, export=1
        ldrsh           w1, [x0]
        add             w1, w1, #1
        asr             w1, w1, #1
        add             w1, w1, #(1 << (13 - 12))
        asr             w1, w1, #(14 - 12)
        b               2f
endfunc

function ff_hevc_idct_\size\()x\size\()_dc_8_neon, export=1
        ldrsh           w1, [x0]
        add             w1, w1, #1
        asr             w1, w1, #1
        add             w1, w1, #(1 << (13 - 8))
        asr             w1, w1, #(14 - 8)
2:
        dup             v0.8h, w1
.if \size < 8
        stp             q0, q0, [x0]
.elseif \size < 16
        idct_8x8_dc_store 0x0
.elseif \size < 32
        idct_16x16_dc_store
.else
        add             x2, x0, #(32 * 32 * 2)
1:
        idct_16x16_dc_store
        add             x0, x0, #(16 * 16 * 2)
        cmp             x0, x2
        b.lt            1b
.endif
        ret
endfunc
.endm

idct_dc 4
idct_dc 8
idct_dc 16
idct_dc 32
