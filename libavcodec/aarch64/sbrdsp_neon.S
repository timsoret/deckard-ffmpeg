/*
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

const rev4_idx, align=4
        .byte 12, 13, 14, 15,  8,  9, 10, 11,  4,  5,  6,  7,  0,  1,  2,  3
endconst

const phi_noise_0, align=4
        .float 1.0, 0.0, 1.0, 0.0
endconst

const phi_noise_1, align=4
        .float 0.0,  1.0,  0.0, -1.0
        .float 0.0, -1.0,  0.0,  1.0
endconst

const phi_noise_2, align=4
        .float -1.0, 0.0, -1.0, 0.0
endconst

const phi_noise_3, align=4
        .float 0.0, -1.0,  0.0,  1.0
        .float 0.0,  1.0,  0.0, -1.0
endconst

.macro sum64x5_chunk off
        ldp             q0,  q1,  [x0, #\off]
        ldp             q2,  q3,  [x0, #\off + 32]
        ldp             q4,  q5,  [x0, #\off + 256]
        ldp             q6,  q7,  [x0, #\off + 288]
        fadd            v0.4s,   v0.4s,   v4.4s
        fadd            v1.4s,   v1.4s,   v5.4s
        fadd            v2.4s,   v2.4s,   v6.4s
        fadd            v3.4s,   v3.4s,   v7.4s
        ldp             q16, q17, [x0, #\off + 512]
        ldp             q18, q19, [x0, #\off + 544]
        ldp             q20, q21, [x0, #\off + 768]
        ldp             q22, q23, [x0, #\off + 800]
        fadd            v16.4s,  v16.4s,  v20.4s
        fadd            v17.4s,  v17.4s,  v21.4s
        fadd            v18.4s,  v18.4s,  v22.4s
        fadd            v19.4s,  v19.4s,  v23.4s
        ldp             q24, q25, [x1, #\off]
        ldp             q26, q27, [x1, #\off + 32]
        fadd            v0.4s,   v0.4s,   v16.4s
        fadd            v1.4s,   v1.4s,   v17.4s
        fadd            v2.4s,   v2.4s,   v18.4s
        fadd            v3.4s,   v3.4s,   v19.4s
        fadd            v0.4s,   v0.4s,   v24.4s
        fadd            v1.4s,   v1.4s,   v25.4s
        fadd            v2.4s,   v2.4s,   v26.4s
        fadd            v3.4s,   v3.4s,   v27.4s
        stp             q0,  q1,  [x0, #\off]
        stp             q2,  q3,  [x0, #\off + 32]
.endm

function ff_sbr_sum64x5_neon, export=1
        add             x1, x0, #256*4
        sum64x5_chunk     0
        sum64x5_chunk    64
        sum64x5_chunk   128
        sum64x5_chunk   192
        ret
endfunc

function ff_sbr_sum_square_neon, export=1
        movi            v0.4s, #0
        cmp             w1, #16
        b.lt            2f
        ldp             q16, q17, [x0]
        ldp             q18, q19, [x0, #32]
        ldp             q20, q21, [x0, #64]
        ldp             q22, q23, [x0, #96]
        add             x0,  x0,  #128
        subs            w1,  w1,  #16
        fmul            v0.4s, v16.4s, v16.4s
        fmul            v1.4s, v17.4s, v17.4s
        fmul            v2.4s, v18.4s, v18.4s
        fmul            v3.4s, v19.4s, v19.4s
        fmul            v4.4s, v20.4s, v20.4s
        fmul            v5.4s, v21.4s, v21.4s
        fmul            v6.4s, v22.4s, v22.4s
        fmul            v7.4s, v23.4s, v23.4s
        cmp             w1, #16
        b.lt            1f
0:      ldp             q16, q17, [x0]
        ldp             q18, q19, [x0, #32]
        ldp             q20, q21, [x0, #64]
        ldp             q22, q23, [x0, #96]
        add             x0,  x0,  #128
        subs            w1,  w1,  #16
        fmla            v0.4s, v16.4s, v16.4s
        fmla            v1.4s, v17.4s, v17.4s
        fmla            v2.4s, v18.4s, v18.4s
        fmla            v3.4s, v19.4s, v19.4s
        fmla            v4.4s, v20.4s, v20.4s
        fmla            v5.4s, v21.4s, v21.4s
        fmla            v6.4s, v22.4s, v22.4s
        fmla            v7.4s, v23.4s, v23.4s
        cmp             w1, #16
        b.ge            0b
1:      fadd            v0.4s, v0.4s, v1.4s
        fadd            v2.4s, v2.4s, v3.4s
        fadd            v4.4s, v4.4s, v5.4s
        fadd            v6.4s, v6.4s, v7.4s
        fadd            v0.4s, v0.4s, v2.4s
        fadd            v4.4s, v4.4s, v6.4s
        fadd            v0.4s, v0.4s, v4.4s
2:      tbz             w1, #3, 3f
        ldp             q16, q17, [x0], #32
        ldp             q18, q19, [x0], #32
        fmul            v16.4s, v16.4s, v16.4s
        fmul            v17.4s, v17.4s, v17.4s
        fmul            v18.4s, v18.4s, v18.4s
        fmul            v19.4s, v19.4s, v19.4s
        fadd            v16.4s, v16.4s, v17.4s
        fadd            v18.4s, v18.4s, v19.4s
        fadd            v16.4s, v16.4s, v18.4s
        fadd            v0.4s,  v0.4s,  v16.4s
3:      tbz             w1, #2, 4f
        ldp             q16, q17, [x0], #32
        fmla            v0.4s, v16.4s, v16.4s
        fmul            v17.4s, v17.4s, v17.4s
        fadd            v0.4s, v0.4s, v17.4s
4:      tbz             w1, #1, 5f
        ldr             q16, [x0]
        fmla            v0.4s, v16.4s, v16.4s
5:      faddp           v0.4s, v0.4s, v0.4s
        faddp           s0, v0.2s
        ret
endfunc

.macro neg_odd_blk off
        ldp             x1, x2, [x0, #\off]
        ldp             x3, x4, [x0, #\off + 16]
        ldp             x5, x6, [x0, #\off + 32]
        ldp             x7, x8, [x0, #\off + 48]
        eor             x1, x1, x9
        eor             x2, x2, x9
        eor             x3, x3, x9
        eor             x4, x4, x9
        eor             x5, x5, x9
        eor             x6, x6, x9
        eor             x7, x7, x9
        eor             x8, x8, x9
        stp             x1, x2, [x0, #\off]
        stp             x3, x4, [x0, #\off + 16]
        stp             x5, x6, [x0, #\off + 32]
        stp             x7, x8, [x0, #\off + 48]
.endm

function ff_sbr_neg_odd_64_neon, export=1
#if HAVE_BIGENDIAN
        movz            x9, #0x8000, lsl #16
#else
        movz            x9, #0x8000, lsl #48
#endif
        neg_odd_blk       0
        neg_odd_blk      64
        neg_odd_blk     128
        neg_odd_blk     192
        ret
endfunc

.macro qmf_shuf8 fwd_base, fwd_off, rev_base, rev_off, dst_base, dst_off
        ldp             q0, q1, [\fwd_base, #\fwd_off]
        ldp             q2, q3, [\rev_base, #\rev_off]
        tbl             v4.16b, {v3.16b}, v31.16b
        tbl             v5.16b, {v2.16b}, v31.16b
        eor             v4.16b, v4.16b, v30.16b
        eor             v5.16b, v5.16b, v30.16b
        zip1            v16.4s, v4.4s, v0.4s
        zip2            v17.4s, v4.4s, v0.4s
        zip1            v18.4s, v5.4s, v1.4s
        zip2            v19.4s, v5.4s, v1.4s
        stp             q16, q17, [\dst_base, #\dst_off]
        stp             q18, q19, [\dst_base, #\dst_off + 32]
.endm

function ff_sbr_qmf_pre_shuffle_neon, export=1
        movrel          x3, rev4_idx
        ldr             q31, [x3]
        movi            v30.4s, #1<<7, lsl #24
        ldr             d20, [x0]
        add             x1, x0, #8
        add             x2, x0, #264
        add             x3, x0, #100
        str             d20, [x0, #256]
        qmf_shuf8       x1,  0, x0, 224, x2,   0
        qmf_shuf8       x1, 32, x0, 192, x2,  64
        qmf_shuf8       x1, 64, x0, 160, x2, 128
        qmf_shuf8       x3,  0, x3,  32, x0, 448
        ret
endfunc

function ff_sbr_qmf_post_shuffle_neon, export=1
        movrel          x2, rev4_idx
        ldr             q31, [x2]
        movi            v30.4s, #1<<7, lsl #24
        qmf_shuf8       x1,  0, x1, 224, x0,   0
        qmf_shuf8       x1, 32, x1, 192, x0,  64
        qmf_shuf8       x1, 64, x1, 160, x0, 128
        qmf_shuf8       x1, 96, x1, 128, x0, 192
        ret
endfunc

.macro qmf_deint_neg_chunk src_off, dst_even_off, dst_odd_off
        ldp             q0, q1, [x1, #\src_off]
        ldp             q2, q3, [x1, #\src_off + 32]
        uzp1            v4.4s, v0.4s, v1.4s
        uzp1            v5.4s, v2.4s, v3.4s
        uzp2            v6.4s, v0.4s, v1.4s
        uzp2            v7.4s, v2.4s, v3.4s
        eor             v4.16b, v4.16b, v30.16b
        eor             v5.16b, v5.16b, v30.16b
        tbl             v16.16b, {v7.16b}, v31.16b
        tbl             v17.16b, {v6.16b}, v31.16b
        stp             q4,  q5,  [x0, #\dst_even_off]
        stp             q16, q17, [x0, #\dst_odd_off]
.endm

function ff_sbr_qmf_deint_neg_neon, export=1
        movrel          x2, rev4_idx
        ldr             q31, [x2]
        movi            v30.4s, #1<<7, lsl #24
        qmf_deint_neg_chunk   0, 128, 96
        qmf_deint_neg_chunk  64, 160, 64
        qmf_deint_neg_chunk 128, 192, 32
        qmf_deint_neg_chunk 192, 224,  0
        ret
endfunc

function ff_sbr_qmf_deint_bfly_neon, export=1
        movrel          x4, rev4_idx
        ldr             q31, [x4]
        add             x2, x2, #48*4
        add             x3, x0, #112*4
        mov             w4, #4
1:      ldp             q0, q1, [x1], #32
        ldp             q2, q3, [x1], #32
        ldp             q4, q5, [x2]
        ldp             q6, q7, [x2, #32]
        sub             x2, x2, #64
        tbl             v16.16b, {v3.16b}, v31.16b
        tbl             v17.16b, {v2.16b}, v31.16b
        tbl             v18.16b, {v1.16b}, v31.16b
        tbl             v19.16b, {v0.16b}, v31.16b
        tbl             v20.16b, {v7.16b}, v31.16b
        tbl             v21.16b, {v6.16b}, v31.16b
        tbl             v22.16b, {v5.16b}, v31.16b
        tbl             v23.16b, {v4.16b}, v31.16b
        fsub            v0.4s, v0.4s, v20.4s
        fsub            v1.4s, v1.4s, v21.4s
        fsub            v2.4s, v2.4s, v22.4s
        fsub            v3.4s, v3.4s, v23.4s
        fadd            v4.4s, v4.4s, v16.4s
        fadd            v5.4s, v5.4s, v17.4s
        fadd            v6.4s, v6.4s, v18.4s
        fadd            v7.4s, v7.4s, v19.4s
        stp             q0, q1, [x0], #32
        stp             q2, q3, [x0], #32
        stp             q4, q5, [x3]
        stp             q6, q7, [x3, #32]
        sub             x3, x3, #64
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_sbr_hf_gen_neon, export=1
        subs            w6, w5, w4
        b.le            9f
        sxtw            x4, w4
        add             x0, x0, x4, lsl #3
        add             x1, x1, x4, lsl #3
        sub             x1, x1, #16
        ldr             d1, [x2]
        ldr             d2, [x3]
        movi            v30.4s, #1<<7, lsl #24
        movi            v31.4s, #0
        zip1            v30.4s, v30.4s, v31.4s
        fmul            v1.2s, v1.2s, v0.s[0]
        fmul            v2.2s, v2.2s, v0.s[0]
        fmul            v2.2s, v2.2s, v0.s[0]
        dup             v16.4s, v2.s[0]
        dup             v17.4s, v2.s[1]
        dup             v18.4s, v1.s[0]
        dup             v19.4s, v1.s[1]
        eor             v17.16b, v17.16b, v30.16b
        eor             v19.16b, v19.16b, v30.16b
        ldr             q0, [x1]
        subs            w6, w6, #8
        b.lt            1f
0:      ldp             q1, q4, [x1, #16]
        ldp             q25, q26, [x1, #48]
        add             x1, x1, #64
        ext             v2.16b,  v0.16b,  v1.16b,  #8
        ext             v3.16b,  v1.16b,  v4.16b,  #8
        ext             v27.16b, v4.16b,  v25.16b, #8
        ext             v28.16b, v25.16b, v26.16b, #8
        rev64           v5.4s,  v0.4s
        rev64           v6.4s,  v1.4s
        rev64           v7.4s,  v2.4s
        rev64           v20.4s, v3.4s
        mov             v21.16b, v1.16b
        mov             v22.16b, v4.16b
        mov             v23.16b, v25.16b
        mov             v24.16b, v26.16b
        fmla            v21.4s, v0.4s,  v16.4s
        fmla            v22.4s, v1.4s,  v16.4s
        fmla            v23.4s, v4.4s,  v16.4s
        fmla            v24.4s, v25.4s, v16.4s
        fmla            v21.4s, v5.4s,  v17.4s
        fmla            v22.4s, v6.4s,  v17.4s
        rev64           v29.4s, v4.4s
        rev64           v30.4s, v25.4s
        fmla            v23.4s, v29.4s, v17.4s
        fmla            v24.4s, v30.4s, v17.4s
        fmla            v21.4s, v2.4s,  v18.4s
        fmla            v22.4s, v3.4s,  v18.4s
        fmla            v23.4s, v27.4s, v18.4s
        fmla            v24.4s, v28.4s, v18.4s
        rev64           v29.4s, v27.4s
        rev64           v30.4s, v28.4s
        fmla            v21.4s, v7.4s,  v19.4s
        fmla            v22.4s, v20.4s, v19.4s
        fmla            v23.4s, v29.4s, v19.4s
        fmla            v24.4s, v30.4s, v19.4s
        mov             v0.16b, v26.16b
        stp             q21, q22, [x0]
        stp             q23, q24, [x0, #32]
        add             x0, x0, #64
        subs            w6, w6, #8
        b.ge            0b
1:      adds            w6, w6, #8
        b.eq            9f
        tbz             w6, #2, 2f
        ldp             q1, q4, [x1, #16]
        add             x1, x1, #32
        ext             v2.16b, v0.16b, v1.16b, #8
        ext             v3.16b, v1.16b, v4.16b, #8
        rev64           v5.4s,  v0.4s
        rev64           v6.4s,  v1.4s
        rev64           v7.4s,  v2.4s
        rev64           v20.4s, v3.4s
        mov             v21.16b, v1.16b
        mov             v22.16b, v4.16b
        fmla            v21.4s, v0.4s,  v16.4s
        fmla            v22.4s, v1.4s,  v16.4s
        fmla            v21.4s, v5.4s,  v17.4s
        fmla            v22.4s, v6.4s,  v17.4s
        fmla            v21.4s, v2.4s,  v18.4s
        fmla            v22.4s, v3.4s,  v18.4s
        fmla            v21.4s, v7.4s,  v19.4s
        fmla            v22.4s, v20.4s, v19.4s
        mov             v0.16b, v4.16b
        stp             q21, q22, [x0], #32
2:      tbz             w6, #1, 3f
        ldr             q1, [x1, #16]
        add             x1, x1, #16
        ext             v2.16b, v0.16b, v1.16b, #8
        rev64           v5.4s,  v0.4s
        rev64           v7.4s,  v2.4s
        mov             v21.16b, v1.16b
        fmla            v21.4s, v0.4s,  v16.4s
        fmla            v21.4s, v5.4s,  v17.4s
        fmla            v21.4s, v2.4s,  v18.4s
        fmla            v21.4s, v7.4s,  v19.4s
        mov             v0.16b, v1.16b
        str             q21, [x0], #16
3:      tbz             w6, #0, 9f
        ldr             d1, [x1, #16]
        ext             v2.16b, v0.16b, v1.16b, #8
        rev64           v5.2s,  v0.2s
        rev64           v7.2s,  v2.2s
        fmla            v1.2s,  v0.2s,  v16.2s
        fmla            v1.2s,  v5.2s,  v17.2s
        fmla            v1.2s,  v2.2s,  v18.2s
        fmla            v1.2s,  v7.2s,  v19.2s
        str             d1, [x0]
9:      ret
endfunc

function ff_sbr_hf_g_filt_neon, export=1
        cmp             w3, #0
        b.le            9f
        add             x1, x1, x4, lsl #3
        subs            w3, w3, #8
        b.lt            2f
1:      ldp             q16, q17, [x2], #32
        ldr             d0, [x1]
        ldr             d1, [x1, #320]
        ldr             d2, [x1, #640]
        ldr             d3, [x1, #960]
        ldr             d4, [x1, #1280]
        ldr             d5, [x1, #1600]
        ldr             d6, [x1, #1920]
        ldr             d7, [x1, #2240]
        add             x1, x1, #2560
        zip1            v18.4s, v16.4s, v16.4s
        zip2            v19.4s, v16.4s, v16.4s
        zip1            v20.4s, v17.4s, v17.4s
        zip2            v21.4s, v17.4s, v17.4s
        zip1            v0.2d,  v0.2d,  v1.2d
        zip1            v2.2d,  v2.2d,  v3.2d
        zip1            v4.2d,  v4.2d,  v5.2d
        zip1            v6.2d,  v6.2d,  v7.2d
        fmul            v0.4s,  v0.4s,  v18.4s
        fmul            v2.4s,  v2.4s,  v19.4s
        fmul            v4.4s,  v4.4s,  v20.4s
        fmul            v6.4s,  v6.4s,  v21.4s
        stp             q0, q2, [x0], #32
        stp             q4, q6, [x0], #32
        subs            w3, w3, #8
        b.ge            1b
2:      adds            w3, w3, #8
        b.eq            9f
        tbz             w3, #2, 3f
        ldr             q16, [x2], #16
        ldr             d0, [x1]
        ldr             d1, [x1, #320]
        ldr             d2, [x1, #640]
        ldr             d3, [x1, #960]
        add             x1, x1, #1280
        zip1            v18.4s, v16.4s, v16.4s
        zip2            v19.4s, v16.4s, v16.4s
        zip1            v0.2d,  v0.2d,  v1.2d
        zip1            v2.2d,  v2.2d,  v3.2d
        fmul            v0.4s,  v0.4s,  v18.4s
        fmul            v2.4s,  v2.4s,  v19.4s
        stp             q0, q2, [x0], #32
3:      ands            w3, w3, #3
        b.eq            9f
4:      ldr             d0, [x1]
        add             x1, x1, #320
        ldr             s1, [x2], #4
        fmul            v0.2s, v0.2s, v1.s[0]
        str             d0, [x0], #8
        subs            w3, w3, #1
        b.ne            4b
9:      ret
endfunc

.macro acorr_step op, a0, a1, a2
        ext             v22.16b, \a0\().16b, \a1\().16b, #8
        ext             v23.16b, \a1\().16b, \a2\().16b, #8
        rev64           v24.4s,  \a0\().4s
        rev64           v25.4s,  \a1\().4s
        \op             v0.4s,   \a0\().4s,  \a0\().4s
        \op             v16.4s,  \a1\().4s,  \a1\().4s
        \op             v1.4s,   \a0\().4s,  v22.4s
        \op             v17.4s,  \a1\().4s,  v23.4s
        \op             v2.4s,   v24.4s,     v22.4s
        \op             v18.4s,  v25.4s,     v23.4s
        \op             v3.4s,   \a0\().4s,  \a1\().4s
        \op             v19.4s,  \a1\().4s,  \a2\().4s
        \op             v4.4s,   v24.4s,     \a1\().4s
        \op             v20.4s,  v25.4s,     \a2\().4s
.endm

function ff_sbr_autocorrelate_neon, export=1
        // All loads 16-byte aligned from x0: i = 2..37 in 9 groups of 4 samples
        ldp             q26, q5, [x0]           // v26 = x[0,1], v5 = x[2,3]
        ldp             q6,  q7, [x0, #32]      // v6 = x[4,5],  v7 = x[6,7]
        ldr             q21,     [x0, #64]      // v21 = x[8,9]
        add             x2,  x0, #80            // &x[10]
        // i = 2..5
        acorr_step      fmul, v5, v6, v7
        mov             w3, #3
1:      // i = 6..9, 14..17, 22..25
        ldp             q5, q6, [x2], #32
        acorr_step      fmla, v7, v21, v5
        // i = 10..13, 18..21, 26..29
        ldp             q7, q21, [x2], #32
        acorr_step      fmla, v5, v6, v7
        subs            w3, w3, #1
        b.ne            1b
        // i = 30..33
        ldp             q5, q6, [x2], #32       // v5 = x[34,35], v6 = x[36,37]
        acorr_step      fmla, v7, v21, v5
        // i = 34..37
        ldr             q7, [x2]                // v7 = x[38,39]
        acorr_step      fmla, v5, v6, v7
        // Merge banks A and B
        fadd            v0.4s, v0.4s, v16.4s
        fadd            v1.4s, v1.4s, v17.4s
        fadd            v2.4s, v2.4s, v18.4s
        fadd            v3.4s, v3.4s, v19.4s
        fadd            v4.4s, v4.4s, v20.4s
        // Add i = 1 (sum0, sum1) and i = 0,1 (sum2) using v26 = x[0,1], v27 = x[2,3]
        ldr             q27, [x0, #16]          // v27 = x[2,3]
        ext             v29.16b, v26.16b, v27.16b, #8   // {x[1], x[2]}
        rev64           v28.4s, v26.4s          // {rev(x[0]), rev(x[1])}
        rev64           v24.2s, v29.2s          // {rev(x[1]), 0}
        fmla            v3.4s, v26.4s, v27.4s   // lag2 i=0,1
        fmla            v4.4s, v28.4s, v27.4s   // lag2_im i=0,1
        fmul            v22.2s, v29.2s, v29.2s  // lag0 i=1 (upper 64b zero)
        fmul            v23.2s, v29.2s, v27.2s  // lag1_re i=1 (upper 64b zero)
        fmul            v24.2s, v24.2s, v27.2s  // lag1_im i=1 (upper 64b zero)
        movi            v30.4s, #1<<7, lsl #24
        movi            v31.4s, #0
        zip1            v30.4s, v30.4s, v31.4s  // neg_even_mask
        fadd            v0.4s, v0.4s, v22.4s
        fadd            v1.4s, v1.4s, v23.4s
        fadd            v2.4s, v2.4s, v24.4s
        eor             v2.16b, v2.16b, v30.16b
        eor             v4.16b, v4.16b, v30.16b
        // Packed pairwise horizontal reduction:
        // v0 -> {real_sum0, real_sum1, imag_sum1, real_sum2}, s4 -> imag_sum2
        faddp           v0.4s, v0.4s, v1.4s
        faddp           v2.4s, v2.4s, v3.4s
        faddp           v4.4s, v4.4s, v4.4s
        faddp           v0.4s, v0.4s, v2.4s
        faddp           s4, v4.2s
        // Boundary terms for i = 0 (v26 = {x[0],x[1]}) and i = 38 (v7 = {x[38],x[39]})
        trn1            v16.2d, v26.2d, v7.2d   // {x[0], x[38]}
        trn2            v17.2d, v26.2d, v7.2d   // {x[1], x[39]}
        rev64           v18.4s, v16.4s
        fmul            v19.4s, v16.4s, v16.4s
        fmul            v20.4s, v16.4s, v17.4s
        fmul            v21.4s, v18.4s, v17.4s
        eor             v21.16b, v21.16b, v30.16b
        faddp           v19.4s, v19.4s, v19.4s  // {|x[0]|^2, |x[38]|^2, ...}
        faddp           v20.4s, v20.4s, v21.4s  // {re0, re38, im0, im38}
        // phi[0][1][0..1] = {v0.s[3], s4}
        ins             v4.s[1], v4.s[0]
        ins             v4.s[0], v0.s[3]
        str             d4, [x1, #8]
        // phi[2][1][0] and phi[1][0][0]
        dup             v16.2s, v0.s[0]
        fadd            v19.2s, v19.2s, v16.2s
        str             s19, [x1, #40]
        dup             s22, v19.s[1]
        str             s22, [x1, #16]
        // phi[1][1][0..1] and phi[0][0][0..1]
        ext             v23.16b, v20.16b, v20.16b, #8
        zip1            v20.4s, v20.4s, v23.4s          // {re0, im0, re38, im38}
        ext             v1.16b, v0.16b, v0.16b, #4      // {real_sum1, imag_sum1, ...}
        dup             v1.2d, v1.d[0]
        fadd            v20.4s, v20.4s, v1.4s
        str             d20, [x1, #24]
        st1             {v20.d}[1], [x1]
        ret
endfunc

function ff_sbr_hf_apply_noise_0_neon, export=1
        movrel          x9, phi_noise_0
        ldr             q0, [x9]
        b               apply_noise_common_neon
endfunc

function ff_sbr_hf_apply_noise_1_neon, export=1
        movrel          x9, phi_noise_1
        and             x4, x4, #1
        add             x9, x9, x4, lsl #4
        ldr             q0, [x9]
        b               apply_noise_common_neon
endfunc

function ff_sbr_hf_apply_noise_2_neon, export=1
        movrel          x9, phi_noise_2
        ldr             q0, [x9]
        b               apply_noise_common_neon
endfunc

function ff_sbr_hf_apply_noise_3_neon, export=1
        movrel          x9, phi_noise_3
        and             x4, x4, #1
        add             x9, x9, x4, lsl #4
        ldr             q0, [x9]
        b               apply_noise_common_neon
endfunc

function apply_noise_common_neon
        cmp             w5, #0
        b.le            9f
        movrel          x7, X(ff_sbr_noise_table)
        add             w3, w3, #1
        and             x3, x3, #0x1ff
        subs            w5, w5, #8
        b.lt            2f
1:      ldp             q1, q2, [x1], #32
        ldp             q3, q4, [x2], #32
        add             x8, x7, x3, lsl #3
        add             w3, w3, #8
        and             x3, x3, #0x1ff
        ldp             q16, q17, [x8]
        ldp             q18, q19, [x8, #32]
        zip1            v5.4s,  v1.4s, v1.4s
        zip2            v6.4s,  v1.4s, v1.4s
        zip1            v7.4s,  v2.4s, v2.4s
        zip2            v20.4s, v2.4s, v2.4s
        zip1            v21.4s, v3.4s, v3.4s
        zip2            v22.4s, v3.4s, v3.4s
        zip1            v23.4s, v4.4s, v4.4s
        zip2            v24.4s, v4.4s, v4.4s
        ldp             q1, q2, [x0]
        ldp             q3, q4, [x0, #32]
        mov             v25.16b, v1.16b
        mov             v26.16b, v2.16b
        mov             v27.16b, v3.16b
        mov             v28.16b, v4.16b
        fmla            v25.4s, v0.4s,  v5.4s
        fmla            v26.4s, v0.4s,  v6.4s
        fmla            v27.4s, v0.4s,  v7.4s
        fmla            v28.4s, v0.4s,  v20.4s
        fmla            v1.4s,  v16.4s, v21.4s
        fmla            v2.4s,  v17.4s, v22.4s
        fmla            v3.4s,  v18.4s, v23.4s
        fmla            v4.4s,  v19.4s, v24.4s
        fcmeq           v5.4s,  v5.4s,  #0
        fcmeq           v6.4s,  v6.4s,  #0
        fcmeq           v7.4s,  v7.4s,  #0
        fcmeq           v20.4s, v20.4s, #0
        bif             v1.16b, v25.16b, v5.16b
        bif             v2.16b, v26.16b, v6.16b
        bif             v3.16b, v27.16b, v7.16b
        bif             v4.16b, v28.16b, v20.16b
        stp             q1, q2, [x0]
        stp             q3, q4, [x0, #32]
        add             x0, x0, #64
        subs            w5, w5, #8
        b.ge            1b
2:      adds            w5, w5, #8
        b.eq            9f
        tbz             w5, #2, 3f
        ldr             q1, [x1], #16
        ldr             q3, [x2], #16
        add             x8, x7, x3, lsl #3
        add             w3, w3, #4
        and             x3, x3, #0x1ff
        ldp             q16, q17, [x8]
        zip1            v5.4s,  v1.4s, v1.4s
        zip2            v6.4s,  v1.4s, v1.4s
        zip1            v21.4s, v3.4s, v3.4s
        zip2            v22.4s, v3.4s, v3.4s
        ldp             q1, q2, [x0]
        mov             v25.16b, v1.16b
        mov             v26.16b, v2.16b
        fmla            v25.4s, v0.4s,  v5.4s
        fmla            v26.4s, v0.4s,  v6.4s
        fmla            v1.4s,  v16.4s, v21.4s
        fmla            v2.4s,  v17.4s, v22.4s
        fcmeq           v5.4s,  v5.4s,  #0
        fcmeq           v6.4s,  v6.4s,  #0
        bif             v1.16b, v25.16b, v5.16b
        bif             v2.16b, v26.16b, v6.16b
        stp             q1, q2, [x0], #32
3:      tbz             w5, #1, 4f
        ldr             d1, [x1], #8
        ldr             d3, [x2], #8
        add             x8, x7, x3, lsl #3
        add             w3, w3, #2
        and             x3, x3, #0x1ff
        ldr             q16, [x8]
        zip1            v5.4s,  v1.4s, v1.4s
        zip1            v21.4s, v3.4s, v3.4s
        ldr             q1, [x0]
        mov             v25.16b, v1.16b
        fmla            v25.4s, v0.4s,  v5.4s
        fmla            v1.4s,  v16.4s, v21.4s
        fcmeq           v5.4s,  v5.4s,  #0
        bif             v1.16b, v25.16b, v5.16b
        str             q1, [x0], #16
4:      tbz             w5, #0, 9f
        ldr             s1, [x1]
        ldr             s3, [x2]
        add             x8, x7, x3, lsl #3
        ldr             d16, [x8]
        dup             v5.2s,  v1.s[0]
        dup             v21.2s, v3.s[0]
        ldr             d1, [x0]
        mov             v25.8b, v1.8b
        fmla            v25.2s, v0.2s,  v5.2s
        fmla            v1.2s,  v16.2s, v21.2s
        fcmeq           v5.2s,  v5.2s,  #0
        bif             v1.8b,  v25.8b, v5.8b
        str             d1, [x0]
9:      ret
endfunc

.macro qmf_win_tap8 op, v_off, w_off
        ldp             q16, q17, [x3, #\v_off]
        ldp             q18, q19, [x3, #\v_off + 32]
        ldp             q24, q25, [x4, #\w_off]
        ldp             q26, q27, [x4, #\w_off + 32]
        \op             v0.4s, v16.4s, v24.4s
        \op             v1.4s, v17.4s, v25.4s
        \op             v2.4s, v18.4s, v26.4s
        \op             v3.4s, v19.4s, v27.4s
        ldp             q20, q21, [x3, #\v_off + 64]
        ldp             q22, q23, [x3, #\v_off + 96]
        ldp             q28, q29, [x4, #\w_off + 64]
        ldp             q30, q31, [x4, #\w_off + 96]
        \op             v4.4s, v20.4s, v28.4s
        \op             v5.4s, v21.4s, v29.4s
        \op             v6.4s, v22.4s, v30.4s
        \op             v7.4s, v23.4s, v31.4s
.endm

// void ff_sbr_qmf_window_us_neon(float *out, const float *v, const float *win)
function ff_sbr_qmf_window_us_neon, export=1
        mov             w5, #2
1:      mov             x3, x1
        mov             x4, x2
        qmf_win_tap8    fmul,   0,   0
        qmf_win_tap8    fmla, 768, 256
        add             x3, x3, #1024
        add             x4, x4, #512
        qmf_win_tap8    fmla,   0,   0
        qmf_win_tap8    fmla, 768, 256
        add             x3, x3, #1024
        add             x4, x4, #512
        qmf_win_tap8    fmla,   0,   0
        qmf_win_tap8    fmla, 768, 256
        add             x3, x3, #1024
        add             x4, x4, #512
        qmf_win_tap8    fmla,   0,   0
        qmf_win_tap8    fmla, 768, 256
        add             x3, x3, #1024
        add             x4, x4, #512
        qmf_win_tap8    fmla,   0,   0
        qmf_win_tap8    fmla, 768, 256
        stp             q0, q1, [x0]
        stp             q2, q3, [x0, #32]
        stp             q4, q5, [x0, #64]
        stp             q6, q7, [x0, #96]
        add             x0, x0, #128
        add             x1, x1, #128
        add             x2, x2, #128
        subs            w5, w5, #1
        b.ne            1b
        ret
endfunc

// void ff_sbr_qmf_window_ds_neon(float *out, const float *v, const float *win)
function ff_sbr_qmf_window_ds_neon, export=1
        mov             x3, x1
        mov             x4, x2
        qmf_win_tap8    fmul,   0,   0
        qmf_win_tap8    fmla, 384, 128
        add             x3, x3, #512
        add             x4, x4, #256
        qmf_win_tap8    fmla,   0,   0
        qmf_win_tap8    fmla, 384, 128
        add             x3, x3, #512
        add             x4, x4, #256
        qmf_win_tap8    fmla,   0,   0
        qmf_win_tap8    fmla, 384, 128
        add             x3, x3, #512
        add             x4, x4, #256
        qmf_win_tap8    fmla,   0,   0
        qmf_win_tap8    fmla, 384, 128
        add             x3, x3, #512
        add             x4, x4, #256
        qmf_win_tap8    fmla,   0,   0
        qmf_win_tap8    fmla, 384, 128
        stp             q0, q1, [x0]
        stp             q2, q3, [x0, #32]
        stp             q4, q5, [x0, #64]
        stp             q6, q7, [x0, #96]
        ret
endfunc

.macro qmf_ana_stride8 first, x_base, x_off, w_base, w_off
        ldp             q16, q17, [\x_base, #\x_off + 64]
        ldp             q18, q19, [\x_base, #\x_off + 96]
        ldp             q20, q21, [\w_base, #\w_off]
        ldp             q22, q23, [\w_base, #\w_off + 32]
        tbl             v24.16b, {v19.16b}, v31.16b
        tbl             v25.16b, {v18.16b}, v31.16b
        tbl             v26.16b, {v17.16b}, v31.16b
        tbl             v27.16b, {v16.16b}, v31.16b
.if \first
        fmul            v0.4s, v20.4s, v24.4s
        fmul            v1.4s, v21.4s, v25.4s
        fmul            v2.4s, v22.4s, v26.4s
        fmul            v3.4s, v23.4s, v27.4s
.else
        fmul            v24.4s, v20.4s, v24.4s
        fmul            v25.4s, v21.4s, v25.4s
        fmul            v26.4s, v22.4s, v26.4s
        fmul            v27.4s, v23.4s, v27.4s
        fadd            v0.4s, v0.4s, v24.4s
        fadd            v1.4s, v1.4s, v25.4s
        fadd            v2.4s, v2.4s, v26.4s
        fadd            v3.4s, v3.4s, v27.4s
.endif
        ldp             q16, q17, [\x_base, #\x_off]
        ldp             q18, q19, [\x_base, #\x_off + 32]
        ldp             q20, q21, [\w_base, #\w_off + 64]
        ldp             q22, q23, [\w_base, #\w_off + 96]
        tbl             v24.16b, {v19.16b}, v31.16b
        tbl             v25.16b, {v18.16b}, v31.16b
        tbl             v26.16b, {v17.16b}, v31.16b
        tbl             v27.16b, {v16.16b}, v31.16b
.if \first
        fmul            v4.4s, v20.4s, v24.4s
        fmul            v5.4s, v21.4s, v25.4s
        fmul            v6.4s, v22.4s, v26.4s
        fmul            v7.4s, v23.4s, v27.4s
.else
        fmul            v24.4s, v20.4s, v24.4s
        fmul            v25.4s, v21.4s, v25.4s
        fmul            v26.4s, v22.4s, v26.4s
        fmul            v27.4s, v23.4s, v27.4s
        fadd            v4.4s, v4.4s, v24.4s
        fadd            v5.4s, v5.4s, v25.4s
        fadd            v6.4s, v6.4s, v26.4s
        fadd            v7.4s, v7.4s, v27.4s
.endif
.endm

// void ff_sbr_qmf_ana_window_neon(float *z, const float *win, const float *x)
function ff_sbr_qmf_ana_window_neon, export=1
        movrel          x5, rev4_idx
        ldr             q31, [x5]
        add             x3, x1, #256*4
        add             x2, x2, #32*4
        add             x4, x2, #256*4
        mov             w6, #2
1:      qmf_ana_stride8 1, x4,   0, x1,   0
        qmf_ana_stride8 0, x2, 768, x1, 256
        qmf_ana_stride8 0, x2, 512, x1, 512
        qmf_ana_stride8 0, x2, 256, x1, 768
        qmf_ana_stride8 0, x2,   0, x3,   0
        stp             q0, q1, [x0]
        stp             q2, q3, [x0, #32]
        stp             q4, q5, [x0, #64]
        stp             q6, q7, [x0, #96]
        add             x0, x0, #128
        add             x1, x1, #128
        add             x3, x3, #128
        sub             x2, x2, #128
        sub             x4, x4, #128
        subs            w6, w6, #1
        b.ne            1b
        ret
endfunc
