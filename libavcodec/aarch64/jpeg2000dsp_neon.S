/*
 * AArch64 NEON optimized JPEG 2000 DSP functions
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

const j2k_ict_float_params, align=4
        .word           0x3fb374bc                  //  1.402f
        .word           0x3eb031cf                  //  0.34413f
        .word           0x3f36d1e1                  //  0.71414f
        .word           0x3fe2d0e5                  //  1.772f
endconst

const j2k_ict_int_params, align=4
        .word           26345
        .word           22553
        .word           46802
        .word           -14942
endconst

const j2k_dwt97_float_params, align=4
        .word           0x3ee31355                  // F_LFTG_DELTA
        .word           0x3f620676                  // F_LFTG_GAMMA
        .word           0x3d5901ae                  // F_LFTG_BETA
        .word           0x3fcb0673                  // F_LFTG_ALPHA
        .word           0x3f5019c3                  // F_LFTG_X
        .word           0x3f1d7658                  // F_LFTG_K / 2
endconst

const j2k_dwt97_int_params, align=4
        .word           29066                       // I_LFTG_DELTA
        .word           57862                       // I_LFTG_GAMMA
        .word           3472                        // I_LFTG_BETA
        .word           38413                       // I_LFTG_ALPHA_PRIME
endconst

/* Exact 64-bit fixed-point 9/7 lifting step on 4 int32 lanes.
 * dst = dst +/- ((coeff * ((int64)a + (int64)b) + 32768) >> 16)
 * Uses broadcast vector coeff in \cvec (2x higher throughput than indexed smull on Apple Silicon).
 * Clobbers \t0, \t1. Preserves \a, \b, \cvec.
 */
.macro lift97_int_4s dst, a, b, cvec, op, add_sum, t0, t1
        smull           \t0\().2d, \a\().2s, \cvec\().2s
        smlal           \t0\().2d, \b\().2s, \cvec\().2s
        smull2          \t1\().2d, \a\().4s, \cvec\().4s
        smlal2          \t1\().2d, \b\().4s, \cvec\().4s
        rshrn           \t0\().2s, \t0\().2d, #16
        rshrn2          \t0\().4s, \t1\().2d, #16
    .if \add_sum
        add             \t1\().4s, \a\().4s, \b\().4s
        \op             \dst\().4s, \dst\().4s, \t1\().4s
    .endif
        \op             \dst\().4s, \dst\().4s, \t0\().4s
.endm

/* Exact 64-bit fixed-point 9/7 lifting step on 8 int32 lanes (2x interleaved for ILP).
 * Clobbers \t0, \t1, \t2, \t3. Preserves \a0, \b0, \a1, \b1, \cvec.
 */
.macro lift97_int_8s dst0, a0, b0, dst1, a1, b1, cvec, op, add_sum, t0, t1, t2, t3
        smull           \t0\().2d, \a0\().2s, \cvec\().2s
        smull2          \t1\().2d, \a0\().4s, \cvec\().4s
        smull           \t2\().2d, \a1\().2s, \cvec\().2s
        smull2          \t3\().2d, \a1\().4s, \cvec\().4s
        smlal           \t0\().2d, \b0\().2s, \cvec\().2s
        smlal2          \t1\().2d, \b0\().4s, \cvec\().4s
        smlal           \t2\().2d, \b1\().2s, \cvec\().2s
        smlal2          \t3\().2d, \b1\().4s, \cvec\().4s
        rshrn           \t0\().2s, \t0\().2d, #16
        rshrn2          \t0\().4s, \t1\().2d, #16
        rshrn           \t2\().2s, \t2\().2d, #16
        rshrn2          \t2\().4s, \t3\().2d, #16
    .if \add_sum
        add             \t1\().4s, \a0\().4s, \b0\().4s
        add             \t3\().4s, \a1\().4s, \b1\().4s
        \op             \dst0\().4s, \dst0\().4s, \t1\().4s
        \op             \dst1\().4s, \dst1\().4s, \t3\().4s
    .endif
        \op             \dst0\().4s, \dst0\().4s, \t0\().4s
        \op             \dst1\().4s, \dst1\().4s, \t2\().4s
.endm

/* Exact 64-bit scalar fixed-point 9/7 lifting step.
 * \dst_w = \dst_w \op ((coeff * (sxtw(\a_w) + sxtw(\b_w)) + 32768) >> 16) [\op (\a_w + \b_w)]
 */
.macro lift97_int_s dst_w, a_w, b_w, coeff_x, rnd_x, op, add_sum, tx, tw
        sxtw            \tx, \a_w
        add             \tx, \tx, \b_w, sxtw
    .if \add_sum
        \op             \dst_w, \dst_w, \tw
    .endif
        madd            \tx, \tx, \coeff_x, \rnd_x
        asr             \tx, \tx, #16
        \op             \dst_w, \dst_w, \tw
.endm

/* 1-pass 4-stage register-pipelined horizontal 9/7 float chunk (4 pairs -> 8 floats).
 * Arguments are vector register numbers (e.g. 16 for v16/q16).
 * Inputs:  \e0, \o0, carries \o0p, \e1p, \o1p, \e2p, coeff q0 = [DELTA, GAMMA, BETA, ALPHA]
 * Outputs: \e1_out (= \e0), \o1_out, \e2_out; stores 8 interleaved floats to [\dst], #32.
 * Preserves \o0. Clobbers \t0, \t1, \t2, \t3.
 */
.macro hor97_flt_pipe4 e0, o0, o0p, e1p, o1p, e2p, o1_out, e2_out, cas, t0, t1, t2, t3, dst
        ext             v\o1_out\().16b, v\o0p\().16b,   v\o0\().16b,     #12
        fadd            v\t0\().4s,      v\o1_out\().4s, v\o0\().4s
        fmls            v\e0\().4s,      v\t0\().4s,     v0.s[0]          // e1 in v\e0
        ext             v\e2_out\().16b, v\e1p\().16b,   v\e0\().16b,     #12
        fadd            v\t0\().4s,      v\e2_out\().4s, v\e0\().4s
        fmls            v\o1_out\().4s,  v\t0\().4s,     v0.s[1]          // o1 in v\o1_out
        ext             v\t1\().16b,     v\o1p\().16b,   v\o1_out\().16b, #12
        fadd            v\t0\().4s,      v\t1\().4s,     v\o1_out\().4s
        fmla            v\e2_out\().4s,  v\t0\().4s,     v0.s[2]          // e2 in v\e2_out
        ext             v\t2\().16b,     v\e2p\().16b,   v\e2_out\().16b, #12
        fadd            v\t0\().4s,      v\t2\().4s,     v\e2_out\().4s
        fmla            v\t1\().4s,      v\t0\().4s,     v0.s[3]          // o2 in v\t1
    .if \cas == 0
        zip1            v\t0\().4s,      v\t2\().4s,     v\t1\().4s
        zip2            v\t3\().4s,      v\t2\().4s,     v\t1\().4s
    .else
        zip1            v\t0\().4s,      v\t1\().4s,     v\e2_out\().4s
        zip2            v\t3\().4s,      v\t1\().4s,     v\e2_out\().4s
    .endif
        stp             q\t0, q\t3, [\dst], #32
.endm

/* Interleave 2x4 elements (first, second) -> store 32 bytes via zip1/zip2 + stp
 * (3-4x higher throughput than st2 on Apple Silicon M1..M4). */
.macro store_interleaved_4s a, b, t0, t1, dst
        zip1            \t0\().4s, \a\().4s, \b\().4s
        zip2            \t1\().4s, \a\().4s, \b\().4s
        stp             q\t0, q\t1, [\dst], #32
.endm

/* void ff_ict_float_neon(void *src0, void *src1, void *src2, int csize);
 * x0: src0, x1: src1, x2: src2, w3: csize
 * 4x unrolled (16 floats/iter), zero callee-saved registers.
 */
function ff_ict_float_neon, export=1
        cmp             w3, #0
        b.le            6f
        movrel          x4, j2k_ict_float_params
        ldr             q0, [x4]
        cmp             w3, #16
        b.lt            2f
1:
        ldp             q1,  q16, [x0]
        ldp             q21, q26, [x0, #32]
        ldp             q2,  q17, [x1]
        ldp             q22, q27, [x1, #32]
        ldp             q3,  q18, [x2]
        ldp             q23, q28, [x2, #32]

        mov             v4.16b,  v1.16b
        mov             v19.16b, v16.16b
        mov             v24.16b, v21.16b
        mov             v29.16b, v26.16b
        mov             v5.16b,  v1.16b
        mov             v20.16b, v16.16b
        mov             v25.16b, v21.16b
        mov             v30.16b, v26.16b

        fmla            v4.4s,  v3.4s,  v0.s[0]
        fmla            v19.4s, v18.4s, v0.s[0]
        fmla            v24.4s, v23.4s, v0.s[0]
        fmla            v29.4s, v28.4s, v0.s[0]

        fmls            v5.4s,  v2.4s,  v0.s[1]
        fmls            v20.4s, v17.4s, v0.s[1]
        fmls            v25.4s, v22.4s, v0.s[1]
        fmls            v30.4s, v27.4s, v0.s[1]

        fmla            v1.4s,  v2.4s,  v0.s[3]
        fmla            v16.4s, v17.4s, v0.s[3]
        fmla            v21.4s, v22.4s, v0.s[3]
        fmla            v26.4s, v27.4s, v0.s[3]

        fmls            v5.4s,  v3.4s,  v0.s[2]
        fmls            v20.4s, v18.4s, v0.s[2]
        fmls            v25.4s, v23.4s, v0.s[2]
        fmls            v30.4s, v28.4s, v0.s[2]

        stp             q4,  q19, [x0], #32
        stp             q24, q29, [x0], #32
        stp             q5,  q20, [x1], #32
        stp             q25, q30, [x1], #32
        stp             q1,  q16, [x2], #32
        stp             q21, q26, [x2], #32
        sub             w3, w3, #16
        cmp             w3, #16
        b.ge            1b
2:
        cmp             w3, #4
        b.lt            4f
3:
        ldr             q1, [x0]
        ldr             q2, [x1]
        ldr             q3, [x2]
        mov             v4.16b, v1.16b
        mov             v5.16b, v1.16b
        fmla            v4.4s, v3.4s, v0.s[0]
        fmls            v5.4s, v2.4s, v0.s[1]
        fmla            v1.4s, v2.4s, v0.s[3]
        fmls            v5.4s, v3.4s, v0.s[2]
        str             q4, [x0], #16
        str             q5, [x1], #16
        str             q1, [x2], #16
        sub             w3, w3, #4
        cmp             w3, #4
        b.ge            3b
4:
        cbz             w3, 6f
        dup             s16, v0.s[0]
        dup             s17, v0.s[1]
        dup             s18, v0.s[2]
        dup             s19, v0.s[3]
5:
        ldr             s1, [x0]
        ldr             s2, [x1]
        ldr             s3, [x2]
        fmadd           s4, s3, s16, s1
        fmsub           s5, s2, s17, s1
        fmadd           s1, s2, s19, s1
        fmsub           s5, s3, s18, s5
        str             s4, [x0], #4
        str             s5, [x1], #4
        str             s1, [x2], #4
        subs            w3, w3, #1
        b.ne            5b
6:
        ret
endfunc

/* void ff_rct_int_neon(void *src0, void *src1, void *src2, int csize);
 * x0: src0, x1: src1, x2: src2, w3: csize
 * 4x unrolled (16 int32s/iter), zero callee-saved registers.
 */
function ff_rct_int_neon, export=1
        cmp             w3, #0
        b.le            6f
        cmp             w3, #16
        b.lt            2f
1:
        ldp             q0,  q4,  [x0]
        ldp             q16, q20, [x0, #32]
        ldp             q1,  q5,  [x1]
        ldp             q17, q21, [x1, #32]
        ldp             q2,  q6,  [x2]
        ldp             q18, q22, [x2, #32]

        add             v3.4s,  v1.4s,  v2.4s
        add             v7.4s,  v5.4s,  v6.4s
        add             v19.4s, v17.4s, v18.4s
        add             v23.4s, v21.4s, v22.4s

        sshr            v3.4s,  v3.4s,  #2
        sshr            v7.4s,  v7.4s,  #2
        sshr            v19.4s, v19.4s, #2
        sshr            v23.4s, v23.4s, #2

        sub             v0.4s,  v0.4s,  v3.4s
        sub             v4.4s,  v4.4s,  v7.4s
        sub             v16.4s, v16.4s, v19.4s
        sub             v20.4s, v20.4s, v23.4s

        add             v2.4s,  v2.4s,  v0.4s
        add             v6.4s,  v6.4s,  v4.4s
        add             v18.4s, v18.4s, v16.4s
        add             v22.4s, v22.4s, v20.4s

        add             v1.4s,  v1.4s,  v0.4s
        add             v5.4s,  v5.4s,  v4.4s
        add             v17.4s, v17.4s, v16.4s
        add             v21.4s, v21.4s, v20.4s

        stp             q2,  q6,  [x0], #32
        stp             q18, q22, [x0], #32
        stp             q0,  q4,  [x1], #32
        stp             q16, q20, [x1], #32
        stp             q1,  q5,  [x2], #32
        stp             q17, q21, [x2], #32
        sub             w3, w3, #16
        cmp             w3, #16
        b.ge            1b
2:
        cmp             w3, #4
        b.lt            4f
3:
        ldr             q0, [x0]
        ldr             q1, [x1]
        ldr             q2, [x2]
        add             v3.4s, v1.4s, v2.4s
        sshr            v3.4s, v3.4s, #2
        sub             v0.4s, v0.4s, v3.4s
        add             v2.4s, v2.4s, v0.4s
        add             v1.4s, v1.4s, v0.4s
        str             q2, [x0], #16
        str             q0, [x1], #16
        str             q1, [x2], #16
        sub             w3, w3, #4
        cmp             w3, #4
        b.ge            3b
4:
        cbz             w3, 6f
5:
        ldr             w4, [x0]
        ldr             w5, [x1]
        ldr             w6, [x2]
        add             w7, w5, w6
        sub             w4, w4, w7, asr #2
        add             w6, w4, w6
        add             w5, w4, w5
        str             w6, [x0], #4
        str             w4, [x1], #4
        str             w5, [x2], #4
        subs            w3, w3, #1
        b.ne            5b
6:
        ret
endfunc

/* void ff_ict_int_neon(void *src0, void *src1, void *src2, int csize);
 * x0: src0, x1: src1, x2: src2, w3: csize
 * 4x unrolled (16 int32s/iter), hoisted round vector v31 + zero-cycle rename mov + mla + ssra.
 * Zero callee-saved registers.
 */
function ff_ict_int_neon, export=1
        cmp             w3, #0
        b.le            6f
        movrel          x4, j2k_ict_int_params
        ldr             q4, [x4]
        dup             v0.4s, v4.s[0]              // 26345
        dup             v1.4s, v4.s[1]              // 22553
        dup             v2.4s, v4.s[2]              // 46802
        dup             v3.4s, v4.s[3]              // -14942
        movi            v31.4s, #0x80, lsl #8       // 32768
        cmp             w3, #16
        b.lt            2f
1:
        ldp             q4,  q5,  [x0]              // s0[0..7]
        ldp             q6,  q7,  [x0, #32]         // s0[8..15]
        ldp             q16, q17, [x1]              // s1[0..7]
        ldp             q18, q19, [x1, #32]         // s1[8..15]
        ldp             q20, q21, [x2]              // s2[0..7]
        ldp             q22, q23, [x2, #32]         // s2[8..15]

        // i0 = (s0 + s2) + ((26345 * s2 + 32768) >> 16)
        mov             v24.16b, v31.16b
        mov             v25.16b, v31.16b
        mov             v26.16b, v31.16b
        mov             v27.16b, v31.16b
        mla             v24.4s, v20.4s, v0.4s
        mla             v25.4s, v21.4s, v0.4s
        mla             v26.4s, v22.4s, v0.4s
        mla             v27.4s, v23.4s, v0.4s
        add             v28.4s, v4.4s,  v20.4s
        add             v29.4s, v5.4s,  v21.4s
        ssra            v28.4s, v24.4s, #16
        ssra            v29.4s, v25.4s, #16
        stp             q28, q29, [x0], #32
        add             v28.4s, v6.4s,  v22.4s
        add             v29.4s, v7.4s,  v23.4s
        ssra            v28.4s, v26.4s, #16
        ssra            v29.4s, v27.4s, #16
        stp             q28, q29, [x0], #32

        // i1 = s0 - (((22553*s1 + 32768)>>16) + ((46802*s2 + 32768)>>16))
        mov             v24.16b, v31.16b
        mov             v25.16b, v31.16b
        mov             v26.16b, v31.16b
        mov             v27.16b, v31.16b
        mla             v24.4s, v16.4s, v1.4s
        mla             v25.4s, v17.4s, v1.4s
        mla             v26.4s, v18.4s, v1.4s
        mla             v27.4s, v19.4s, v1.4s
        mov             v28.16b, v31.16b
        mov             v29.16b, v31.16b
        mla             v28.4s, v20.4s, v2.4s
        mla             v29.4s, v21.4s, v2.4s
        sshr            v24.4s, v24.4s, #16
        sshr            v25.4s, v25.4s, #16
        ssra            v24.4s, v28.4s, #16
        ssra            v25.4s, v29.4s, #16
        sub             v24.4s, v4.4s,  v24.4s
        sub             v25.4s, v5.4s,  v25.4s
        stp             q24, q25, [x1], #32
        mov             v28.16b, v31.16b
        mov             v29.16b, v31.16b
        mla             v28.4s, v22.4s, v2.4s
        mla             v29.4s, v23.4s, v2.4s
        sshr            v26.4s, v26.4s, #16
        sshr            v27.4s, v27.4s, #16
        ssra            v26.4s, v28.4s, #16
        ssra            v27.4s, v29.4s, #16
        sub             v26.4s, v6.4s,  v26.4s
        sub             v27.4s, v7.4s,  v27.4s
        stp             q26, q27, [x1], #32

        // i2 = s0 + 2*s1 + ((-14942*s1 + 32768) >> 16)
        mov             v24.16b, v31.16b
        mov             v25.16b, v31.16b
        mov             v26.16b, v31.16b
        mov             v27.16b, v31.16b
        mla             v24.4s, v16.4s, v3.4s
        mla             v25.4s, v17.4s, v3.4s
        mla             v26.4s, v18.4s, v3.4s
        mla             v27.4s, v19.4s, v3.4s
        add             v28.4s, v16.4s, v16.4s
        add             v29.4s, v17.4s, v17.4s
        add             v4.4s,  v4.4s,  v28.4s
        add             v5.4s,  v5.4s,  v29.4s
        ssra            v4.4s,  v24.4s, #16
        ssra            v5.4s,  v25.4s, #16
        stp             q4,  q5,  [x2], #32
        add             v28.4s, v18.4s, v18.4s
        add             v29.4s, v19.4s, v19.4s
        add             v6.4s,  v6.4s,  v28.4s
        add             v7.4s,  v7.4s,  v29.4s
        ssra            v6.4s,  v26.4s, #16
        ssra            v7.4s,  v27.4s, #16
        stp             q6,  q7,  [x2], #32

        sub             w3, w3, #16
        cmp             w3, #16
        b.ge            1b
2:
        cmp             w3, #4
        b.lt            4f
3:
        ldr             q4, [x0]
        ldr             q5, [x1]
        ldr             q6, [x2]
        mov             v20.16b, v31.16b
        add             v7.4s,  v4.4s,  v6.4s
        mla             v20.4s, v6.4s,  v0.4s
        ssra            v7.4s,  v20.4s, #16
        str             q7, [x0], #16
        mov             v20.16b, v31.16b
        mov             v22.16b, v31.16b
        mla             v20.4s, v5.4s,  v1.4s
        mla             v22.4s, v6.4s,  v2.4s
        sshr            v20.4s, v20.4s, #16
        ssra            v20.4s, v22.4s, #16
        sub             v20.4s, v4.4s,  v20.4s
        str             q20, [x1], #16
        mov             v22.16b, v31.16b
        add             v7.4s,  v5.4s,  v5.4s
        mla             v22.4s, v5.4s,  v3.4s
        add             v4.4s,  v4.4s,  v7.4s
        ssra            v4.4s,  v22.4s, #16
        str             q4, [x2], #16
        sub             w3, w3, #4
        cmp             w3, #4
        b.ge            3b
4:
        cbz             w3, 6f
        mov             w5, #32768
        ldr             w9,  [x4, #0]
        ldr             w10, [x4, #4]
        ldr             w11, [x4, #8]
        ldr             w12, [x4, #12]
5:
        ldr             w6, [x0]
        ldr             w7, [x1]
        ldr             w13, [x2]
        madd            w14, w13, w9,  w5
        add             w15, w6,  w13
        add             w15, w15, w14, asr #16
        str             w15, [x0], #4
        madd            w14, w7,  w10, w5
        sub             w15, w6,  w14, asr #16
        madd            w14, w13, w11, w5
        sub             w15, w15, w14, asr #16
        str             w15, [x1], #4
        madd            w14, w7,  w12, w5
        add             w15, w6,  w7, lsl #1
        add             w15, w15, w14, asr #16
        str             w15, [x2], #4
        subs            w3, w3, #1
        b.ne            5b
6:
        ret
endfunc

/* void ff_dwt_hor_53_neon(int32_t *data, int32_t *tmp, int len, int cas);
 * x0: data, x1: tmp, w2: len, w3: cas
 * Zero-copy 2-pass synthesis: reads E and O directly from data (NO copy of E or O!),
 * uses dual-pointer ldp (zero ext/mov, offloading shifts to Apple Silicon load pipes),
 * 16 pairs/iter + ssra + zip1/zip2+stp. Zero callee-saved registers.
 */
function ff_dwt_hor_53_neon, export=1
        cmp             w2, #1
        b.lt            99f
        b.gt            1f
        cbz             w3, 99f
        ldr             w4, [x0]
        asr             w4, w4, #1
        str             w4, [x0]
        ret
1:
        sxtw            x2, w2
        and             x3, x3, #1
        add             x4, x2, #1
        sub             x4, x4, x3
        lsr             x4, x4, #1                  // n_even
        add             x5, x2, x3
        lsr             x5, x5, #1                  // n_odd
        add             x6, x1, #32                 // ebuf = tmp + 8 ints (16B aligned)
        add             x7, x0, x4, lsl #2          // src_o = data + 4 * n_even
        movi            v31.4s, #2

        // ============== Pass 1: E'[i] = E[i] - ((O[i-1+cas] + O[i+cas] + 2) >> 2) -> ebuf ==============
        // Read E and O directly from data without copying O!
        mov             x13, x0                     // &E[0]
        mov             x15, x6                     // &ebuf[0]
        cbnz            x3, 10f

        // cas == 0: E'[0] scalar (mirror O[-1] = O[0]), then interior i = 1..n_odd-1
        ldr             w16, [x7]                   // O[0]
        add             w16, w16, w16
        add             w16, w16, #2
        ldr             w17, [x13], #4              // E[0]
        sub             w17, w17, w16, asr #2
        str             w17, [x15], #4              // ebuf[0]

        mov             x14, x7                     // &O[i-1] starts at &O[0] (for i=1)
        add             x9,  x7, #4                 // &O[i]   starts at &O[1]
        sub             x12, x5, #1                 // interior count = n_odd - 1
        b               11f
10:
        // cas == 1: interior i = 0..n_odd-2 (O[i] and O[i+1] always in bounds!)
        mov             x14, x7                     // &O[0]
        add             x9,  x7, #4                 // &O[1]
        sub             x12, x5, #1                 // interior count = n_odd - 1
11:
        cmp             x12, #16
        b.lt            13f
12:
        ldp             q0,  q1,  [x13], #32
        ldp             q2,  q3,  [x13], #32
        ldp             q4,  q5,  [x14], #32
        ldp             q6,  q7,  [x14], #32
        ldp             q16, q17, [x9],  #32
        ldp             q18, q19, [x9],  #32
        add             v4.4s, v4.4s, v16.4s
        add             v5.4s, v5.4s, v17.4s
        add             v6.4s, v6.4s, v18.4s
        add             v7.4s, v7.4s, v19.4s
        add             v4.4s, v4.4s, v31.4s
        add             v5.4s, v5.4s, v31.4s
        add             v6.4s, v6.4s, v31.4s
        add             v7.4s, v7.4s, v31.4s
        sshr            v4.4s, v4.4s, #2
        sshr            v5.4s, v5.4s, #2
        sshr            v6.4s, v6.4s, #2
        sshr            v7.4s, v7.4s, #2
        sub             v0.4s, v0.4s, v4.4s
        sub             v1.4s, v1.4s, v5.4s
        sub             v2.4s, v2.4s, v6.4s
        sub             v3.4s, v3.4s, v7.4s
        stp             q0,  q1,  [x15], #32
        stp             q2,  q3,  [x15], #32
        sub             x12, x12, #16
        cmp             x12, #16
        b.ge            12b
13:
        cmp             x12, #4
        b.lt            15f
14:
        ldr             q0, [x13], #16
        ldr             q4, [x14], #16
        ldr             q16, [x9], #16
        add             v4.4s, v4.4s, v16.4s
        add             v4.4s, v4.4s, v31.4s
        sshr            v4.4s, v4.4s, #2
        sub             v0.4s, v0.4s, v4.4s
        str             q0, [x15], #16
        sub             x12, x12, #4
        cmp             x12, #4
        b.ge            14b
15:
        cbz             x12, 17f
16:
        ldr             w16, [x14], #4
        ldr             w17, [x9],  #4
        add             w16, w16, w17
        add             w16, w16, #2
        ldr             w17, [x13], #4
        sub             w17, w17, w16, asr #2
        str             w17, [x15], #4
        subs            x12, x12, #1
        b.ne            16b
17:
        // Last E'[n_even-1] when mirrored O[n_odd] = O[n_odd-1] is needed:
        //   cas == 0 && len odd  (n_even = n_odd + 1 -> 1 remaining)
        //   cas == 1 && len even (n_even = n_odd     -> 1 remaining)
        // i.e. needed iff (cas ^ (len & 1)) == 1!
        eor             x16, x3, x2
        tbz             x16, #0, 18f
        ldr             w16, [x14]                  // O[n_odd - 1]
        add             w16, w16, w16
        add             w16, w16, #2
        ldr             w17, [x13]                  // E[n_even - 1]
        sub             w17, w17, w16, asr #2
        str             w17, [x15], #4
18:
        // Mirror ebuf[-1] = ebuf[0], ebuf[n_even] = ebuf[n_even - 1]
        ldr             w16, [x6]
        stur            w16, [x6, #-4]
        ldur            w16, [x15, #-4]
        str             w16, [x15]

        // ============== Pass 2: O'[i] + interleave -> data directly (safe in-place!) ==============
        // Because k + W <= n_pairs <= n_even implies 2*k + 2*W - 1 < n_even + k + W,
        // loading O[k..k+W-1] before storing data[2*k..2*k+2*W-1] NEVER overwrites unread O!
        lsr             x12, x2, #1                 // pairs = len >> 1
        mov             x13, x7                     // &O[0] = data + 4 * n_even
        mov             x15, x0                     // dst = data
        cbnz            x3, 30f

        // cas == 0: eleft = ebuf (v4..v7 ARE E'[k..k+15]), eleft_p4 = ebuf + 4
        mov             x14, x6                     // &E'[0]
        add             x9,  x6, #4                 // &E'[1]
        cmp             x12, #16
        b.lt            22f
21:
        ldp             q0,  q1,  [x13], #32        // O[0..7]
        ldp             q2,  q3,  [x13], #32        // O[8..15]
        ldp             q4,  q5,  [x14], #32        // E'[0..7]
        ldp             q6,  q7,  [x14], #32        // E'[8..15]
        ldp             q16, q17, [x9],  #32        // E'[1..8]
        ldp             q18, q19, [x9],  #32        // E'[9..16]
        add             v16.4s, v4.4s, v16.4s
        add             v17.4s, v5.4s, v17.4s
        add             v18.4s, v6.4s, v18.4s
        add             v19.4s, v7.4s, v19.4s
        ssra            v0.4s,  v16.4s, #1          // O'[0..3]
        ssra            v1.4s,  v17.4s, #1          // O'[4..7]
        ssra            v2.4s,  v18.4s, #1          // O'[8..11]
        ssra            v3.4s,  v19.4s, #1          // O'[12..15]
        zip1            v20.4s, v4.4s, v0.4s
        zip2            v21.4s, v4.4s, v0.4s
        zip1            v22.4s, v5.4s, v1.4s
        zip2            v23.4s, v5.4s, v1.4s
        stp             q20, q21, [x15], #32
        stp             q22, q23, [x15], #32
        zip1            v24.4s, v6.4s, v2.4s
        zip2            v25.4s, v6.4s, v2.4s
        zip1            v26.4s, v7.4s, v3.4s
        zip2            v27.4s, v7.4s, v3.4s
        stp             q24, q25, [x15], #32
        stp             q26, q27, [x15], #32
        sub             x12, x12, #16
        cmp             x12, #16
        b.ge            21b
22:
        cmp             x12, #4
        b.lt            24f
23:
        ldr             q0,  [x13], #16
        ldr             q4,  [x14], #16
        ldr             q16, [x9],  #16
        add             v16.4s, v4.4s, v16.4s
        ssra            v0.4s,  v16.4s, #1
        zip1            v20.4s, v4.4s, v0.4s
        zip2            v21.4s, v4.4s, v0.4s
        stp             q20, q21, [x15], #32
        sub             x12, x12, #4
        cmp             x12, #4
        b.ge            23b
24:
        cbz             x12, 26f
25:
        ldr             w16, [x14], #4              // E'[i]
        ldr             w17, [x9],  #4              // E'[i+1]
        add             w17, w16, w17
        ldr             w1,  [x13], #4              // O[i]
        add             w1,  w1,  w17, asr #1
        stp             w16, w1,  [x15], #8
        subs            x12, x12, #1
        b.ne            25b
26:
        tbz             x2, #0, 99f
        ldr             w16, [x14]
        str             w16, [x15]
        ret

30:     // cas == 1: eleft = ebuf - 4, eleft_p4 = ebuf (v16..v19 ARE E'[k..k+15])
        sub             x14, x6, #4                 // &E'[-1]
        mov             x9,  x6                     // &E'[0]
        cmp             x12, #16
        b.lt            32f
31:
        ldp             q0,  q1,  [x13], #32        // O[0..7]
        ldp             q2,  q3,  [x13], #32        // O[8..15]
        ldp             q4,  q5,  [x14], #32        // E'[-1..6]
        ldp             q6,  q7,  [x14], #32        // E'[7..14]
        ldp             q16, q17, [x9],  #32        // E'[0..7]
        ldp             q18, q19, [x9],  #32        // E'[8..15]
        add             v4.4s,  v4.4s,  v16.4s
        add             v5.4s,  v5.4s,  v17.4s
        add             v6.4s,  v6.4s,  v18.4s
        add             v7.4s,  v7.4s,  v19.4s
        ssra            v0.4s,  v4.4s,  #1          // O'[0..3]
        ssra            v1.4s,  v5.4s,  #1          // O'[4..7]
        ssra            v2.4s,  v6.4s,  #1          // O'[8..11]
        ssra            v3.4s,  v7.4s,  #1          // O'[12..15]
        zip1            v20.4s, v0.4s, v16.4s
        zip2            v21.4s, v0.4s, v16.4s
        zip1            v22.4s, v1.4s, v17.4s
        zip2            v23.4s, v1.4s, v17.4s
        stp             q20, q21, [x15], #32
        stp             q22, q23, [x15], #32
        zip1            v24.4s, v2.4s, v18.4s
        zip2            v25.4s, v2.4s, v18.4s
        zip1            v26.4s, v3.4s, v19.4s
        zip2            v27.4s, v3.4s, v19.4s
        stp             q24, q25, [x15], #32
        stp             q26, q27, [x15], #32
        sub             x12, x12, #16
        cmp             x12, #16
        b.ge            31b
32:
        cmp             x12, #4
        b.lt            34f
33:
        ldr             q0,  [x13], #16
        ldr             q4,  [x14], #16
        ldr             q16, [x9],  #16
        add             v4.4s,  v4.4s,  v16.4s
        ssra            v0.4s,  v4.4s,  #1
        zip1            v20.4s, v0.4s, v16.4s
        zip2            v21.4s, v0.4s, v16.4s
        stp             q20, q21, [x15], #32
        sub             x12, x12, #4
        cmp             x12, #4
        b.ge            33b
34:
        cbz             x12, 36f
35:
        ldr             w16, [x14], #4              // E'[i-1]
        ldr             w17, [x9],  #4              // E'[i]
        add             w16, w16, w17
        ldr             w1,  [x13], #4              // O[i]
        add             w1,  w1,  w16, asr #1
        stp             w1,  w17, [x15], #8
        subs            x12, x12, #1
        b.ne            35b
36:
        tbz             x2, #0, 99f
        ldr             w16, [x14]                  // E'[n_even - 1]
        ldr             w17, [x9]                   // E'[n_even] (= E'[n_even - 1])
        add             w16, w16, w17
        ldr             w1,  [x13]                  // O[n_odd - 1]
        add             w1,  w1,  w16, asr #1
        str             w1,  [x15]
99:
        ret
endfunc

/* void ff_dwt_hor_97_float_neon(float *data, float *tmp, int len, int cas);
 * x0: data, x1: tmp, w2: len, w3: cas
 * 1-pass 4-stage register-pipelined synthesis: copies only E0 (len/2 floats) to tmp,
 * then streams DELTA -> GAMMA -> BETA -> ALPHA + zip1/zip2+stp directly into data
 * in ONE fused pass (8 pairs = 16 output floats/iter, 3.0*len total memory traffic vs 7.5*len 5-pass).
 * Uses fmls/fmla (matches Apple Clang FMA baseline 0-ULP). Zero callee-saved registers.
 */
function ff_dwt_hor_97_float_neon, export=1
        movrel          x16, j2k_dwt97_float_params
        cmp             w2, #1
        b.lt            99f
        b.gt            1f
        ldr             s1, [x0]
        cbnz            w3, 100f
        ldr             s2, [x16, #16]
        fmul            s1, s1, s2
        str             s1, [x0]
        ret
100:
        ldr             s2, [x16, #20]
        fmul            s1, s1, s2
        str             s1, [x0]
        ret
1:
        ldr             q0, [x16]                   // [DELTA, GAMMA, BETA, ALPHA]
        dup             s28, v0.s[0]                // DELTA
        dup             s29, v0.s[1]                // GAMMA
        dup             s30, v0.s[2]                // BETA
        dup             s31, v0.s[3]                // ALPHA
        sxtw            x2, w2
        and             x3, x3, #1
        add             x4, x2, #1
        sub             x4, x4, x3
        lsr             x4, x4, #1                  // n_even
        add             x5, x2, x3
        lsr             x5, x5, #1                  // n_odd
        add             x7, x0, x4, lsl #2          // src_o = data + 4 * n_even
        cmp             x2, #24
        b.lt            70f                         // tiny line scalar fallback

        // Align ebuf so main-loop E0 loads (ebuf+8 for cas=0, ebuf+4 for cas=1) hit tmp+32 (16B aligned)
        add             x6, x1, #24
        add             x8, x1, #28
        cmp             x3, #0
        csel            x6, x8, x6, ne              // ebuf

        // Copy E0[0..n_even-1] -> ebuf (16 floats/iter)
        mov             x13, x0
        mov             x14, x6
        mov             x12, x4
        cmp             x12, #16
        b.lt            3f
2:
        ldp             q1, q2, [x13], #32
        ldp             q3, q4, [x13], #32
        stp             q1, q2, [x14], #32
        stp             q3, q4, [x14], #32
        sub             x12, x12, #16
        cmp             x12, #16
        b.ge            2b
3:
        cmp             x12, #4
        b.lt            4f
300:
        ldr             q1, [x13], #16
        str             q1, [x14], #16
        sub             x12, x12, #4
        cmp             x12, #4
        b.ge            300b
4:
        cbz             x12, 6f
5:
        ldr             w15, [x13], #4
        str             w15, [x14], #4
        subs            x12, x12, #1
        b.ne            5b
6:
        cbnz            x3, 40f

        // ============== cas == 0: 1-pass 4-stage pipeline ==============
        // Prologue: E1[0], E1[1], O1[0], E2[0]
        ldr             s16, [x7]                   // O0[0]
        ldr             s17, [x7, #4]               // O0[1]
        ldr             s18, [x6]                   // E0[0]
        ldr             s19, [x6, #4]               // E0[1]
        fadd            s20, s16, s16
        fmsub           s18, s20, s28, s18          // E1[0]
        fadd            s20, s16, s17
        fmsub           s19, s20, s28, s19          // E1[1]
        fadd            s20, s18, s19
        fmsub           s16, s20, s29, s16          // O1[0]
        fadd            s20, s16, s16
        fmadd           s18, s20, s30, s18          // E2[0]
        dup             v4.4s, v17.s[0]             // o0_prev = O0[1]
        dup             v5.4s, v19.s[0]             // e1_prev = E1[1]
        dup             v6.4s, v16.s[0]             // o1_prev = O1[0]
        dup             v7.4s, v18.s[0]             // e2_prev = E2[0]

        add             x13, x6, #8                 // &E0[2] (16B aligned)
        add             x14, x7, #8                 // &O0[2]
        mov             x15, x0                     // dst = &data[0]
        sub             x12, x5, #2                 // rem = n_odd - 2 >= 10
        cmp             x12, #8
        b.lt            12f
11:
        ldp             q16, q24, [x13], #32
        ldp             q17, q25, [x14], #32
        hor97_flt_pipe4 16, 17, 4,  5,  6,  7,  18, 19, 0, 20, 21, 22, 23, x15
        hor97_flt_pipe4 24, 25, 17, 16, 18, 19, 6,  7,  0, 20, 21, 22, 23, x15
        mov             v4.16b, v25.16b
        mov             v5.16b, v24.16b
        sub             x12, x12, #8
        cmp             x12, #8
        b.ge            11b
12:
        cmp             x12, #4
        b.lt            13f
        ldr             q16, [x13], #16
        ldr             q17, [x14], #16
        hor97_flt_pipe4 16, 17, 4, 5, 6, 7, 18, 19, 0, 20, 21, 22, 23, x15
        mov             v4.16b, v17.16b
        mov             v5.16b, v16.16b
        mov             v6.16b, v18.16b
        mov             v7.16b, v19.16b
        sub             x12, x12, #4
13:
        // Epilogue (cas == 0): extract lane 3 carries -> s16..s19
        dup             s16, v4.s[3]                // o0_prev
        dup             s17, v5.s[3]                // e1_prev
        dup             s18, v6.s[3]                // o1_prev
        dup             s19, v7.s[3]                // e2_prev
        cbz             x12, 15f
14:
        ldr             s20, [x13], #4              // E0[i]
        ldr             s21, [x14], #4              // O0[i]
        fadd            s22, s16, s21
        fmsub           s20, s22, s28, s20          // e1
        fadd            s22, s17, s20
        fmsub           s16, s22, s29, s16          // o1
        fadd            s22, s18, s16
        fmadd           s17, s22, s30, s17          // e2
        fadd            s22, s19, s17
        fmadd           s18, s22, s31, s18          // o2
        stp             s19, s18, [x15], #8         // (e2_prev, o2)
        fmov            s18, s16                    // o1_prev = o1
        fmov            s19, s17                    // e2_prev = e2
        fmov            s16, s21                    // o0_prev = o0
        fmov            s17, s20                    // e1_prev = e1
        subs            x12, x12, #1
        b.ne            14b
15:
        tbnz            x2, #0, 16f
        // Right boundary, cas == 0, len even
        fadd            s22, s17, s17
        fmsub           s16, s22, s29, s16          // O1[N-1]
        fadd            s22, s18, s16
        fmadd           s17, s22, s30, s17          // E2[N-1]
        fadd            s22, s19, s17
        fmadd           s18, s22, s31, s18          // O2[N-2]
        stp             s19, s18, [x15], #8
        fadd            s22, s17, s17
        fmadd           s16, s22, s31, s16          // O2[N-1]
        stp             s17, s16, [x15]
        ret
16:
        // Right boundary, cas == 0, len odd
        ldr             s20, [x13]                  // E0[N]
        fadd            s22, s16, s16
        fmsub           s20, s22, s28, s20          // E1[N]
        fadd            s22, s17, s20
        fmsub           s16, s22, s29, s16          // O1[N-1]
        fadd            s22, s18, s16
        fmadd           s17, s22, s30, s17          // E2[N-1]
        fadd            s22, s19, s17
        fmadd           s18, s22, s31, s18          // O2[N-2]
        stp             s19, s18, [x15], #8
        fadd            s22, s16, s16
        fmadd           s20, s22, s30, s20          // E2[N]
        fadd            s22, s17, s20
        fmadd           s16, s22, s31, s16          // O2[N-1]
        stp             s17, s16, [x15], #8
        str             s20, [x15]
        ret

40:     // ============== cas == 1: 1-pass 4-stage pipeline ==============
        // Prologue: E1[0], E1[1], O1[0], O1[1], E2[0]
        ldr             s16, [x7]                   // O0[0]
        ldr             s17, [x7, #4]               // O0[1]
        ldr             s21, [x7, #8]               // O0[2]
        ldr             s18, [x6]                   // E0[0]
        ldr             s19, [x6, #4]               // E0[1]
        fadd            s20, s16, s17
        fmsub           s18, s20, s28, s18          // E1[0]
        fadd            s20, s17, s21
        fmsub           s19, s20, s28, s19          // E1[1]
        fadd            s20, s18, s18
        fmsub           s16, s20, s29, s16          // O1[0]
        fadd            s20, s18, s19
        fmsub           s21, s20, s29, s17          // O1[1]
        fadd            s20, s16, s21
        fmadd           s19, s20, s30, s18          // E2[0]
        dup             v4.4s, v17.s[0]             // o0_prev = O0[1]
        dup             v5.4s, v18.s[0]             // e1_prev = E1[0]
        dup             v6.4s, v16.s[0]             // o1_prev = O1[0]
        dup             v7.4s, v19.s[0]             // e2_prev = E2[0] (= E2[-1])

        add             x13, x6, #4                 // &E0[1] (16B aligned)
        add             x14, x7, #8                 // &O0[2]
        mov             x15, x0                     // dst = &data[0]
        sub             x12, x5, #2                 // rem = n_odd - 2 >= 10
        cmp             x12, #8
        b.lt            42f
41:
        ldp             q16, q24, [x13], #32
        ldp             q17, q25, [x14], #32
        hor97_flt_pipe4 16, 17, 4,  5,  6,  7,  18, 19, 1, 20, 21, 22, 23, x15
        hor97_flt_pipe4 24, 25, 17, 16, 18, 19, 6,  7,  1, 20, 21, 22, 23, x15
        mov             v4.16b, v25.16b
        mov             v5.16b, v24.16b
        sub             x12, x12, #8
        cmp             x12, #8
        b.ge            41b
42:
        cmp             x12, #4
        b.lt            43f
        ldr             q16, [x13], #16
        ldr             q17, [x14], #16
        hor97_flt_pipe4 16, 17, 4, 5, 6, 7, 18, 19, 1, 20, 21, 22, 23, x15
        mov             v4.16b, v17.16b
        mov             v5.16b, v16.16b
        mov             v6.16b, v18.16b
        mov             v7.16b, v19.16b
        sub             x12, x12, #4
43:
        dup             s16, v4.s[3]                // o0_prev
        dup             s17, v5.s[3]                // e1_prev
        dup             s18, v6.s[3]                // o1_prev
        dup             s19, v7.s[3]                // e2_prev
        cbz             x12, 45f
44:
        ldr             s20, [x13], #4              // E0[i-1]
        ldr             s21, [x14], #4              // O0[i]
        fadd            s22, s16, s21
        fmsub           s20, s22, s28, s20          // e1 = E1[i-1]
        fadd            s22, s17, s20
        fmsub           s16, s22, s29, s16          // o1 = O1[i-1]
        fadd            s22, s18, s16
        fmadd           s17, s22, s30, s17          // e2 = E2[i-2]
        fadd            s22, s19, s17
        fmadd           s18, s22, s31, s18          // o2 = O2[i-2]
        stp             s18, s17, [x15], #8         // (o2, e2)
        fmov            s18, s16
        fmov            s19, s17
        fmov            s16, s21
        fmov            s17, s20
        subs            x12, x12, #1
        b.ne            44b
45:
        tbnz            x2, #0, 46f
        // Right boundary, cas == 1, len even
        ldr             s20, [x13]                  // E0[N-1]
        fadd            s22, s16, s16
        fmsub           s20, s22, s28, s20          // E1[N-1]
        fadd            s22, s17, s20
        fmsub           s16, s22, s29, s16          // O1[N-1]
        fadd            s22, s18, s16
        fmadd           s17, s22, s30, s17          // E2[N-2]
        fadd            s22, s19, s17
        fmadd           s18, s22, s31, s18          // O2[N-2]
        stp             s18, s17, [x15], #8
        fadd            s22, s16, s16
        fmadd           s20, s22, s30, s20          // E2[N-1]
        fadd            s22, s17, s20
        fmadd           s16, s22, s31, s16          // O2[N-1]
        stp             s16, s20, [x15]
        ret
46:
        // Right boundary, cas == 1, len odd
        fadd            s22, s17, s17
        fmsub           s16, s22, s29, s16          // O1[N]
        fadd            s22, s18, s16
        fmadd           s17, s22, s30, s17          // E2[N-1]
        fadd            s22, s19, s17
        fmadd           s18, s22, s31, s18          // O2[N-1]
        stp             s18, s17, [x15], #8
        fadd            s22, s17, s17
        fmadd           s16, s22, s31, s16          // O2[N]
        str             s16, [x15]
        ret

70:     // ============== Tiny line fallback (2 <= len < 24) ==============
        add             x6, x1, #32                 // ebuf
        add             x8, x6, #128                // obuf
        mov             x13, x7
        mov             x14, x8
        mov             x12, x5
71:
        ldr             w15, [x13], #4
        str             w15, [x14], #4
        subs            x12, x12, #1
        b.ne            71b
        ldr             w15, [x8]
        stur            w15, [x8, #-4]
        ldur            w15, [x14, #-4]
        str             w15, [x14]
        sub             x9, x8, #4
        cmp             x3, #0
        csel            x9, x8, x9, ne              // oleft
        // DELTA
        mov             x13, x0
        mov             x14, x9
        mov             x15, x6
        mov             x12, x4
72:
        ldr             s1, [x13], #4
        ldr             s2, [x14]
        ldr             s3, [x14, #4]
        add             x14, x14, #4
        fadd            s2, s2, s3
        fmsub           s1, s2, s28, s1
        str             s1, [x15], #4
        subs            x12, x12, #1
        b.ne            72b
        ldr             w11, [x6]
        stur            w11, [x6, #-4]
        ldur            w11, [x15, #-4]
        str             w11, [x15]
        sub             x10, x6, #4
        cmp             x3, #0
        csel            x10, x10, x6, ne            // eleft
        // GAMMA
        mov             x13, x8
        mov             x14, x10
        mov             x12, x5
73:
        ldr             s1, [x13]
        ldr             s2, [x14]
        ldr             s3, [x14, #4]
        add             x14, x14, #4
        fadd            s2, s2, s3
        fmsub           s1, s2, s29, s1
        str             s1, [x13], #4
        subs            x12, x12, #1
        b.ne            73b
        ldr             w11, [x8]
        stur            w11, [x8, #-4]
        ldur            w11, [x13, #-4]
        str             w11, [x13]
        // BETA
        mov             x13, x6
        mov             x14, x9
        mov             x12, x4
74:
        ldr             s1, [x13]
        ldr             s2, [x14]
        ldr             s3, [x14, #4]
        add             x14, x14, #4
        fadd            s2, s2, s3
        fmadd           s1, s2, s30, s1
        str             s1, [x13], #4
        subs            x12, x12, #1
        b.ne            74b
        ldr             w11, [x6]
        stur            w11, [x6, #-4]
        ldur            w11, [x13, #-4]
        str             w11, [x13]
        // ALPHA + interleave
        lsr             x12, x2, #1
        mov             x13, x8
        mov             x14, x10
        mov             x15, x6
        mov             x11, x0
        cbnz            x3, 76f
75:
        ldr             s1, [x13], #4
        ldr             s2, [x14]
        ldr             s3, [x14, #4]
        add             x14, x14, #4
        ldr             s4, [x15], #4
        fadd            s2, s2, s3
        fmadd           s1, s2, s31, s1
        stp             s4, s1, [x11], #8
        subs            x12, x12, #1
        b.ne            75b
        tbz             x2, #0, 99f
        ldr             w17, [x15]
        str             w17, [x11]
        ret
76:
        ldr             s1, [x13], #4
        ldr             s2, [x14]
        ldr             s3, [x14, #4]
        add             x14, x14, #4
        ldr             s4, [x15], #4
        fadd            s2, s2, s3
        fmadd           s1, s2, s31, s1
        stp             s1, s4, [x11], #8
        subs            x12, x12, #1
        b.ne            76b
        tbz             x2, #0, 99f
        ldr             s1, [x13]
        ldr             s2, [x14]
        ldr             s3, [x14, #4]
        fadd            s2, s2, s3
        fmadd           s1, s2, s31, s1
        str             s1, [x11]
99:
        ret
endfunc

/* void ff_dwt_hor_97_int_neon(int32_t *data, int32_t *tmp, int len, int cas);
 * x0: data, x1: tmp, w2: len, w3: cas
 * Zero-copy-O 4-pass synthesis: reads O directly from data in Pass 1 & Pass 2 (eliminating
 * the O memcpy), uses dual-pointer ldp (zero ext/mov, offloading neighbor shifts to load pipes),
 * 2x-interleaved lift97_int_8s (broadcast vector coeffs + smull/smlal/rshrn), and st2/zip+stp.
 * Exact 64-bit intermediate rounding for all int32 inputs. Zero callee-saved registers.
 */
function ff_dwt_hor_97_int_neon, export=1
        cmp             w2, #1
        b.lt            99f
        b.gt            1f
        ldrsw           x4, [x0]
        cbnz            w3, 100f
        mov             w5, #53274
        mov             x6, #32768
        madd            x4, x4, x5, x6
        asr             x4, x4, #16
        str             w4, [x0]
        ret
100:
        movz            w5, #15085
        movk            w5, #1, lsl #16
        mov             x6, #65536
        madd            x4, x4, x5, x6
        asr             x4, x4, #17
        str             w4, [x0]
        ret
1:
        movrel          x16, j2k_dwt97_int_params
        ldr             q4, [x16]
        dup             v0.4s, v4.s[0]              // DELTA  = 29066
        dup             v1.4s, v4.s[1]              // GAMMA  = 57862
        dup             v2.4s, v4.s[2]              // BETA   = 3472
        dup             v3.4s, v4.s[3]              // ALPHA' = 38413
        sxtw            x2, w2
        and             x3, x3, #1
        add             x4, x2, #1
        sub             x4, x4, x3
        lsr             x4, x4, #1                  // n_even
        add             x5, x2, x3
        lsr             x5, x5, #1                  // n_odd
        add             x6, x1, #32                 // ebuf = tmp + 8 ints (16B aligned)
        add             x8, x4, #15
        and             x8, x8, #~7
        add             x8, x6, x8, lsl #2          // obuf (16B aligned)
        add             x7, x0, x4, lsl #2          // src_o = data + 4 * n_even
        mov             x11, #32768

        // ============== Pass 1: DELTA (reads E0 & O0 directly from data -> ebuf) ==============
        mov             x13, x0                     // &E0[0]
        mov             x15, x6                     // &ebuf[0]
        cbnz            x3, 10f
        // cas == 0: E1[0] scalar (mirror O0[-1] = O0[0])
        ldr             w16, [x7]                   // O0[0]
        ldr             w17, [x13], #4              // E0[0]
        mov             x10, #29066
        lift97_int_s    w17, w16, w16, x10, x11, sub, 0, x1, w1
        str             w17, [x15], #4
10:
        mov             x14, x7                     // &O0[0]
        add             x9,  x7, #4                 // &O0[1]
        sub             x12, x5, #1                 // interior count = n_odd - 1
        cmp             x12, #8
        b.lt            12f
11:
        ldp             q16, q17, [x13], #32        // E0[0..7]
        ldp             q4,  q5,  [x14], #32        // O0_left[0..7]
        ldp             q6,  q7,  [x9],  #32        // O0_right[0..7]
        lift97_int_8s   v16, v4, v6, v17, v5, v7, v0, sub, 0, v18, v19, v20, v21
        stp             q16, q17, [x15], #32
        sub             x12, x12, #8
        cmp             x12, #8
        b.ge            11b
12:
        cmp             x12, #4
        b.lt            13f
        ldr             q16, [x13], #16
        ldr             q4,  [x14], #16
        ldr             q6,  [x9],  #16
        lift97_int_4s   v16, v4, v6, v0, sub, 0, v18, v19
        str             q16, [x15], #16
        sub             x12, x12, #4
13:
        cbz             x12, 15f
        mov             x10, #29066
14:
        ldr             w16, [x14], #4
        ldr             w17, [x9],  #4
        ldr             w1,  [x13], #4
        lift97_int_s    w1,  w16, w17, x10, x11, sub, 0, x16, w16
        str             w1,  [x15], #4
        subs            x12, x12, #1
        b.ne            14b
15:
        // Last E1[n_even-1] when (cas ^ (len & 1)) == 1
        eor             x16, x3, x2
        tbz             x16, #0, 16f
        ldr             w16, [x14]                  // O0[n_odd - 1]
        ldr             w17, [x13]                  // E0[n_even - 1]
        mov             x10, #29066
        lift97_int_s    w17, w16, w16, x10, x11, sub, 0, x1, w1
        str             w17, [x15], #4
16:
        ldr             w16, [x6]
        stur            w16, [x6, #-4]
        ldur            w16, [x15, #-4]
        str             w16, [x15]

        // ============== Pass 2: GAMMA (reads O0 directly from data + ebuf -> obuf) ==============
        sub             x14, x6, #4
        cmp             x3, #0
        csel            x14, x14, x6, ne            // eleft
        add             x9,  x14, #4                // eleft + 1
        mov             x13, x7                     // src_o
        mov             x15, x8                     // obuf
        mov             x12, x5                     // n_odd
        cmp             x12, #8
        b.lt            22f
21:
        ldp             q16, q17, [x13], #32        // O0[0..7]
        ldp             q4,  q5,  [x14], #32        // eleft[0..7]
        ldp             q6,  q7,  [x9],  #32        // eleft[1..8]
        lift97_int_8s   v16, v4, v6, v17, v5, v7, v1, sub, 0, v18, v19, v20, v21
        stp             q16, q17, [x15], #32
        sub             x12, x12, #8
        cmp             x12, #8
        b.ge            21b
22:
        cmp             x12, #4
        b.lt            23f
        ldr             q16, [x13], #16
        ldr             q4,  [x14], #16
        ldr             q6,  [x9],  #16
        lift97_int_4s   v16, v4, v6, v1, sub, 0, v18, v19
        str             q16, [x15], #16
        sub             x12, x12, #4
23:
        cbz             x12, 25f
        mov             x10, #57862
24:
        ldr             w16, [x14], #4
        ldr             w17, [x9],  #4
        ldr             w1,  [x13], #4
        lift97_int_s    w1,  w16, w17, x10, x11, sub, 0, x16, w16
        str             w1,  [x15], #4
        subs            x12, x12, #1
        b.ne            24b
25:
        ldr             w16, [x8]
        stur            w16, [x8, #-4]
        ldur            w16, [x15, #-4]
        str             w16, [x15]

        // ============== Pass 3: BETA (ebuf in-place + obuf -> ebuf) ==============
        sub             x14, x8, #4
        cmp             x3, #0
        csel            x14, x8, x14, ne            // oleft
        add             x9,  x14, #4                // oleft + 1
        mov             x13, x6                     // ebuf
        mov             x12, x4                     // n_even
        cmp             x12, #8
        b.lt            32f
31:
        ldp             q16, q17, [x13]             // E1[0..7]
        ldp             q4,  q5,  [x14], #32        // oleft[0..7]
        ldp             q6,  q7,  [x9],  #32        // oleft[1..8]
        lift97_int_8s   v16, v4, v6, v17, v5, v7, v2, add, 0, v18, v19, v20, v21
        stp             q16, q17, [x13], #32
        sub             x12, x12, #8
        cmp             x12, #8
        b.ge            31b
32:
        cmp             x12, #4
        b.lt            33f
        ldr             q16, [x13]
        ldr             q4,  [x14], #16
        ldr             q6,  [x9],  #16
        lift97_int_4s   v16, v4, v6, v2, add, 0, v18, v19
        str             q16, [x13], #16
        sub             x12, x12, #4
33:
        cbz             x12, 35f
        mov             x10, #3472
34:
        ldr             w16, [x14], #4
        ldr             w17, [x9],  #4
        ldr             w1,  [x13]
        lift97_int_s    w1,  w16, w17, x10, x11, add, 0, x16, w16
        str             w1,  [x13], #4
        subs            x12, x12, #1
        b.ne            34b
35:
        ldr             w16, [x6]
        stur            w16, [x6, #-4]
        ldur            w16, [x13, #-4]
        str             w16, [x13]

        // ============== Pass 4: ALPHA_PRIME + sum + interleave -> data ==============
        lsr             x12, x2, #1                 // pairs = len >> 1
        mov             x13, x8                     // obuf
        mov             x15, x0                     // dst = data
        cbnz            x3, 50f

        // cas == 0: eleft = ebuf (v4,v5 ARE E2!), eleft+1 = ebuf+4
        mov             x14, x6                     // &E2[0]
        add             x9,  x6, #4                 // &E2[1]
        cmp             x12, #8
        b.lt            42f
41:
        ldp             q16, q17, [x13], #32        // O1[0..7]
        ldp             q4,  q5,  [x14], #32        // E2[0..7]
        ldp             q6,  q7,  [x9],  #32        // E2[1..8]
        lift97_int_8s   v16, v4, v6, v17, v5, v7, v3, add, 1, v18, v19, v20, v21
        zip1            v22.4s, v4.4s, v16.4s
        zip2            v23.4s, v4.4s, v16.4s
        zip1            v24.4s, v5.4s, v17.4s
        zip2            v25.4s, v5.4s, v17.4s
        stp             q22, q23, [x15], #32
        stp             q24, q25, [x15], #32
        sub             x12, x12, #8
        cmp             x12, #8
        b.ge            41b
42:
        cmp             x12, #4
        b.lt            43f
        ldr             q16, [x13], #16
        ldr             q4,  [x14], #16
        ldr             q6,  [x9],  #16
        lift97_int_4s   v16, v4, v6, v3, add, 1, v18, v19
        zip1            v22.4s, v4.4s, v16.4s
        zip2            v23.4s, v4.4s, v16.4s
        stp             q22, q23, [x15], #32
        sub             x12, x12, #4
43:
        cbz             x12, 45f
        mov             x10, #38413
44:
        ldr             w16, [x14], #4              // E2[i]
        ldr             w17, [x9],  #4              // E2[i+1]
        ldr             w1,  [x13], #4              // O1[i]
        lift97_int_s    w1,  w17, w16, x10, x11, add, 1, x17, w17
        stp             w16, w1,  [x15], #8
        subs            x12, x12, #1
        b.ne            44b
45:
        tbz             x2, #0, 99f
        ldr             w16, [x14]
        str             w16, [x15]
        ret

50:     // cas == 1: eleft = ebuf-4, eleft+1 = ebuf (v6,v7 ARE E2!)
        sub             x14, x6, #4                 // &E2[-1]
        mov             x9,  x6                     // &E2[0]
        cmp             x12, #8
        b.lt            52f
51:
        ldp             q16, q17, [x13], #32        // O1[0..7]
        ldp             q4,  q5,  [x14], #32        // E2[-1..6]
        ldp             q6,  q7,  [x9],  #32        // E2[0..7]
        lift97_int_8s   v16, v4, v6, v17, v5, v7, v3, add, 1, v18, v19, v20, v21
        zip1            v22.4s, v16.4s, v6.4s
        zip2            v23.4s, v16.4s, v6.4s
        zip1            v24.4s, v17.4s, v7.4s
        zip2            v25.4s, v17.4s, v7.4s
        stp             q22, q23, [x15], #32
        stp             q24, q25, [x15], #32
        sub             x12, x12, #8
        cmp             x12, #8
        b.ge            51b
52:
        cmp             x12, #4
        b.lt            53f
        ldr             q16, [x13], #16
        ldr             q4,  [x14], #16
        ldr             q6,  [x9],  #16
        lift97_int_4s   v16, v4, v6, v3, add, 1, v18, v19
        zip1            v22.4s, v16.4s, v6.4s
        zip2            v23.4s, v16.4s, v6.4s
        stp             q22, q23, [x15], #32
        sub             x12, x12, #4
53:
        mov             x10, #38413
        cbz             x12, 55f
54:
        ldr             w16, [x14], #4              // E2[i-1]
        ldr             w17, [x9],  #4              // E2[i]
        ldr             w1,  [x13], #4              // O1[i]
        lift97_int_s    w1,  w16, w17, x10, x11, add, 1, x16, w16
        stp             w1,  w17, [x15], #8
        subs            x12, x12, #1
        b.ne            54b
55:
        tbz             x2, #0, 99f
        ldr             w16, [x14]                  // E2[n_even - 1]
        ldr             w17, [x9]                   // E2[n_even]
        ldr             w1,  [x13]                  // O1[n_odd - 1]
        lift97_int_s    w1,  w16, w17, x10, x11, add, 1, x16, w16
        str             w1,  [x15]
99:
        ret
endfunc

/* Helper macros for 4-row register-blocked vertical DWT loops (NEON, 8 cols/iter) */
.macro ver53_row_8s s0a, s1a, lea, loa, s0b, s1b, leb, lob
        ldp             q\lea, q\leb, [x12]
        ldp             q\loa, q\lob, [x13]
        add             v4.4s,  v\s0a\().4s, v\loa\().4s
        add             v20.4s, v\s0b\().4s, v\lob\().4s
        add             v4.4s,  v4.4s,  v31.4s
        add             v20.4s, v20.4s, v31.4s
        sshr            v4.4s,  v4.4s,  #2
        sshr            v20.4s, v20.4s, #2
        sub             v\lea\().4s, v\lea\().4s, v4.4s
        sub             v\leb\().4s, v\leb\().4s, v20.4s
        add             v5.4s,  v\s1a\().4s, v\lea\().4s
        add             v21.4s, v\s1b\().4s, v\leb\().4s
        ssra            v\s0a\().4s, v5.4s,  #1
        ssra            v\s0b\().4s, v21.4s, #1
        stp             q\s0a, q\s0b, [x14]
        stp             q\lea, q\leb, [x16]
.endm

.macro ver97f_row_8s s0a, s1a, s2a, s3a, lea, loa, s0b, s1b, s2b, s3b, leb, lob
        ldp             q\lea, q\leb, [x12]
        ldp             q\loa, q\lob, [x13]
        fadd            v7.4s,  v\s0a\().4s, v\loa\().4s
        fadd            v23.4s, v\s0b\().4s, v\lob\().4s
        fmls            v\lea\().4s, v7.4s,  v0.s[0]
        fmls            v\leb\().4s, v23.4s, v0.s[0]
        fadd            v7.4s,  v\s1a\().4s, v\lea\().4s
        fadd            v23.4s, v\s1b\().4s, v\leb\().4s
        fmls            v\s0a\().4s, v7.4s,  v0.s[1]
        fmls            v\s0b\().4s, v23.4s, v0.s[1]
        fadd            v7.4s,  v\s2a\().4s, v\s0a\().4s
        fadd            v23.4s, v\s2b\().4s, v\s0b\().4s
        fmla            v\s1a\().4s, v7.4s,  v0.s[2]
        fmla            v\s1b\().4s, v23.4s, v0.s[2]
        fadd            v7.4s,  v\s3a\().4s, v\s1a\().4s
        fadd            v23.4s, v\s3b\().4s, v\s1b\().4s
        fmla            v\s2a\().4s, v7.4s,  v0.s[3]
        fmla            v\s2b\().4s, v23.4s, v0.s[3]
        stp             q\s2a, q\s2b, [x14]
        stp             q\s1a, q\s1b, [x16]
.endm

.macro ver97i_row_8s s0a, s1a, s2a, s3a, lea, loa, s0b, s1b, s2b, s3b, leb, lob
        ldp             q\lea, q\leb, [x12]
        ldp             q\loa, q\lob, [x13]
        lift97_int_4s   v\lea, v\s0a, v\loa, v26, sub, 0, v7,  v24
        lift97_int_4s   v\leb, v\s0b, v\lob, v26, sub, 0, v23, v25
        lift97_int_4s   v\s0a, v\s1a, v\lea, v27, sub, 0, v7,  v24
        lift97_int_4s   v\s0b, v\s1b, v\leb, v27, sub, 0, v23, v25
        lift97_int_4s   v\s1a, v\s2a, v\s0a, v28, add, 0, v7,  v24
        lift97_int_4s   v\s1b, v\s2b, v\s0b, v28, add, 0, v23, v25
        lift97_int_4s   v\s2a, v\s3a, v\s1a, v29, add, 1, v7,  v24
        lift97_int_4s   v\s2b, v\s3b, v\s1b, v29, add, 1, v23, v25
        stp             q\s2a, q\s2b, [x14]
        stp             q\s1a, q\s1b, [x16]
.endm

/* void ff_dwt_ver_53_loop_neon(src_e, src_o, src_stride, dst, dst_stride, state, width, n_iters);
 * 4-row register-blocked (8 cols x 4 rows per iter) + ssra, zero callee-saved regs.
 */
function ff_dwt_ver_53_loop_neon, export=1
        cmp             w7, #0
        b.le            99f
        cmp             w6, #0
        b.le            99f
        movi            v31.4s, #2
        tst             w6, #7
        b.ne            10f
        cmp             w7, #4
        b.lt            10f
        lsl             x8, x4, #1                  // 2 * dst_stride
100:
        mov             x10, #0                     // byte col offset
        mov             w11, w6                     // rem cols (multiple of 8)
101:
        add             x12, x0, x10
        add             x13, x1, x10
        add             x14, x3, x10
        add             x15, x5, x10
        add             x16, x14, x4
        ldp             q2, q18, [x15, #0]
        ldp             q3, q19, [x15, #256]

        ver53_row_8s    2, 3, 0, 1, 18, 19, 16, 17
        add             x12, x12, x2
        add             x13, x13, x2
        add             x14, x14, x8
        add             x16, x16, x8

        ver53_row_8s    1, 0, 2, 3, 17, 16, 18, 19
        add             x12, x12, x2
        add             x13, x13, x2
        add             x14, x14, x8
        add             x16, x16, x8

        ver53_row_8s    3, 2, 1, 0, 19, 18, 17, 16
        add             x12, x12, x2
        add             x13, x13, x2
        add             x14, x14, x8
        add             x16, x16, x8

        ver53_row_8s    0, 1, 3, 2, 16, 17, 19, 18

        stp             q2, q18, [x15, #0]
        stp             q3, q19, [x15, #256]
        add             x10, x10, #32
        subs            w11, w11, #8
        b.ne            101b

        add             x0, x0, x2, lsl #2
        add             x1, x1, x2, lsl #2
        add             x3, x3, x4, lsl #3
        sub             w7, w7, #4
        cmp             w7, #4
        b.ge            100b
        cbz             w7, 99f
10:
        add             x9, x3, x4
1:
        mov             x10, x0
        mov             x11, x1
        mov             x12, x3
        mov             x13, x9
        mov             x14, x5
        mov             w15, w6
        cmp             w15, #8
        b.lt            3f
2:
        ldp             q0,  q16, [x10], #32
        ldp             q1,  q17, [x11], #32
        ldp             q2,  q18, [x14, #0]
        ldp             q3,  q19, [x14, #256]
        add             v4.4s,  v2.4s,  v1.4s
        add             v20.4s, v18.4s, v17.4s
        add             v4.4s,  v4.4s,  v31.4s
        add             v20.4s, v20.4s, v31.4s
        sshr            v4.4s,  v4.4s,  #2
        sshr            v20.4s, v20.4s, #2
        sub             v0.4s,  v0.4s,  v4.4s
        sub             v16.4s, v16.4s, v20.4s
        add             v5.4s,  v3.4s,  v0.4s
        add             v21.4s, v19.4s, v16.4s
        ssra            v2.4s,  v5.4s,  #1
        ssra            v18.4s, v21.4s, #1
        stp             q2,  q18, [x12], #32
        stp             q0,  q16, [x13], #32
        stp             q1,  q17, [x14, #0]
        stp             q0,  q16, [x14, #256]
        add             x14, x14, #32
        sub             w15, w15, #8
        cmp             w15, #8
        b.ge            2b
3:
        cmp             w15, #4
        b.lt            4f
        ldr             q0, [x10], #16
        ldr             q1, [x11], #16
        ldr             q2, [x14, #0]
        ldr             q3, [x14, #256]
        add             v4.4s, v2.4s, v1.4s
        add             v4.4s, v4.4s, v31.4s
        sshr            v4.4s, v4.4s, #2
        sub             v0.4s, v0.4s, v4.4s
        add             v5.4s, v3.4s, v0.4s
        ssra            v2.4s, v5.4s, #1
        str             q2, [x12], #16
        str             q0, [x13], #16
        str             q1, [x14, #0]
        str             q0, [x14, #256]
        add             x14, x14, #16
        sub             w15, w15, #4
4:
        cbz             w15, 6f
5:
        ldr             w16, [x14, #0]
        ldr             w17, [x11], #4
        str             w17, [x14, #0]
        add             w17, w16, w17
        add             w17, w17, #2
        ldr             w8,  [x10], #4
        sub             w8,  w8,  w17, asr #2
        ldr             w17, [x14, #256]
        str             w8,  [x14, #256]
        add             w17, w17, w8
        add             w16, w16, w17, asr #1
        str             w16, [x12], #4
        str             w8,  [x13], #4
        add             x14, x14, #4
        subs            w15, w15, #1
        b.ne            5b
6:
        add             x0, x0, x2
        add             x1, x1, x2
        add             x3, x3, x4, lsl #1
        add             x9, x9, x4, lsl #1
        subs            w7, w7, #1
        b.ne            1b
99:
        ret
endfunc

/* void ff_dwt_ver_97_float_loop_neon(src_e, src_o, src_stride, dst, dst_stride, state, width, n_iters);
 * 4-row register-blocked (8 cols x 4 rows per iter), matches Apple Clang FMA 0-ULP.
 */
function ff_dwt_ver_97_float_loop_neon, export=1
        cmp             w7, #0
        b.le            99f
        cmp             w6, #0
        b.le            99f
        movrel          x8, j2k_dwt97_float_params
        ldr             q0, [x8]                    // [DELTA, GAMMA, BETA, ALPHA]
        tst             w6, #7
        b.ne            10f
        cmp             w7, #4
        b.lt            10f
        lsl             x8, x4, #1                  // 2 * dst_stride
100:
        mov             x10, #0
        mov             w11, w6
101:
        add             x12, x0, x10
        add             x13, x1, x10
        add             x14, x3, x10
        add             x15, x5, x10
        add             x16, x14, x4
        ldp             q2, q18, [x15, #0]
        ldp             q3, q19, [x15, #256]
        ldp             q4, q20, [x15, #512]
        ldp             q5, q21, [x15, #768]

        ver97f_row_8s   2, 3, 4, 5, 6, 1, 18, 19, 20, 21, 22, 17
        add             x12, x12, x2
        add             x13, x13, x2
        add             x14, x14, x8
        add             x16, x16, x8

        ver97f_row_8s   1, 6, 2, 3, 4, 5, 17, 22, 18, 19, 20, 21
        add             x12, x12, x2
        add             x13, x13, x2
        add             x14, x14, x8
        add             x16, x16, x8

        ver97f_row_8s   5, 4, 1, 6, 2, 3, 21, 20, 17, 22, 18, 19
        add             x12, x12, x2
        add             x13, x13, x2
        add             x14, x14, x8
        add             x16, x16, x8

        ver97f_row_8s   3, 2, 5, 4, 1, 6, 19, 18, 21, 20, 17, 22

        stp             q6, q22, [x15, #0]
        stp             q1, q17, [x15, #256]
        stp             q3, q19, [x15, #512]
        stp             q2, q18, [x15, #768]
        add             x10, x10, #32
        subs            w11, w11, #8
        b.ne            101b

        add             x0, x0, x2, lsl #2
        add             x1, x1, x2, lsl #2
        add             x3, x3, x4, lsl #3
        sub             w7, w7, #4
        cmp             w7, #4
        b.ge            100b
        cbz             w7, 99f
10:
        add             x9, x3, x4
1:
        mov             x10, x0
        mov             x11, x1
        mov             x12, x3
        mov             x13, x9
        mov             x14, x5
        mov             w15, w6
        cmp             w15, #8
        b.lt            3f
2:
        ldp             q6,  q22, [x10], #32
        ldp             q1,  q17, [x11], #32
        ldp             q2,  q18, [x14, #0]
        ldp             q3,  q19, [x14, #256]
        ldp             q4,  q20, [x14, #512]
        ldp             q5,  q21, [x14, #768]
        fadd            v7.4s,  v2.4s,  v1.4s
        fadd            v23.4s, v18.4s, v17.4s
        fmls            v6.4s,  v7.4s,  v0.s[0]
        fmls            v22.4s, v23.4s, v0.s[0]
        fadd            v7.4s,  v3.4s,  v6.4s
        fadd            v23.4s, v19.4s, v22.4s
        fmls            v2.4s,  v7.4s,  v0.s[1]
        fmls            v18.4s, v23.4s, v0.s[1]
        fadd            v7.4s,  v4.4s,  v2.4s
        fadd            v23.4s, v20.4s, v18.4s
        fmla            v3.4s,  v7.4s,  v0.s[2]
        fmla            v19.4s, v23.4s, v0.s[2]
        fadd            v7.4s,  v5.4s,  v3.4s
        fadd            v23.4s, v21.4s, v19.4s
        fmla            v4.4s,  v7.4s,  v0.s[3]
        fmla            v20.4s, v23.4s, v0.s[3]
        stp             q4,  q20, [x12], #32
        stp             q3,  q19, [x13], #32
        stp             q1,  q17, [x14, #0]
        stp             q6,  q22, [x14, #256]
        stp             q2,  q18, [x14, #512]
        stp             q3,  q19, [x14, #768]
        add             x14, x14, #32
        sub             w15, w15, #8
        cmp             w15, #8
        b.ge            2b
3:
        cmp             w15, #4
        b.lt            4f
        ldr             q6, [x10], #16
        ldr             q1, [x11], #16
        ldr             q2, [x14, #0]
        ldr             q3, [x14, #256]
        ldr             q4, [x14, #512]
        ldr             q5, [x14, #768]
        fadd            v7.4s, v2.4s, v1.4s
        fmls            v6.4s, v7.4s, v0.s[0]
        fadd            v7.4s, v3.4s, v6.4s
        fmls            v2.4s, v7.4s, v0.s[1]
        fadd            v7.4s, v4.4s, v2.4s
        fmla            v3.4s, v7.4s, v0.s[2]
        fadd            v7.4s, v5.4s, v3.4s
        fmla            v4.4s, v7.4s, v0.s[3]
        str             q4, [x12], #16
        str             q3, [x13], #16
        str             q1, [x14, #0]
        str             q6, [x14, #256]
        str             q2, [x14, #512]
        str             q3, [x14, #768]
        add             x14, x14, #16
        sub             w15, w15, #4
4:
        cbz             w15, 6f
        dup             s24, v0.s[0]
        dup             s25, v0.s[1]
        dup             s26, v0.s[2]
        dup             s27, v0.s[3]
5:
        ldr             s6, [x10], #4
        ldr             s1, [x11], #4
        ldr             s2, [x14, #0]
        ldr             s3, [x14, #256]
        ldr             s4, [x14, #512]
        ldr             s5, [x14, #768]
        fadd            s7, s2, s1
        fmsub           s6, s7, s24, s6
        fadd            s7, s3, s6
        fmsub           s2, s7, s25, s2
        fadd            s7, s4, s2
        fmadd           s3, s7, s26, s3
        fadd            s7, s5, s3
        fmadd           s4, s7, s27, s4
        str             s4, [x12], #4
        str             s3, [x13], #4
        str             s1, [x14, #0]
        str             s6, [x14, #256]
        str             s2, [x14, #512]
        str             s3, [x14, #768]
        add             x14, x14, #4
        subs            w15, w15, #1
        b.ne            5b
6:
        add             x0, x0, x2
        add             x1, x1, x2
        add             x3, x3, x4, lsl #1
        add             x9, x9, x4, lsl #1
        subs            w7, w7, #1
        b.ne            1b
99:
        ret
endfunc

/* void ff_dwt_ver_97_int_loop_neon(src_e, src_o, src_stride, dst, dst_stride, state, width, n_iters);
 * 4-row register-blocked (8 cols x 4 rows per iter), exact 64-bit intermediate fixed-point.
 */
function ff_dwt_ver_97_int_loop_neon, export=1
        cmp             w7, #0
        b.le            99f
        cmp             w6, #0
        b.le            99f
        movrel          x8, j2k_dwt97_int_params
        ldr             q0, [x8]                    // [DELTA, GAMMA, BETA, ALPHA_PRIME]
        dup             v26.4s, v0.s[0]             // DELTA
        dup             v27.4s, v0.s[1]             // GAMMA
        dup             v28.4s, v0.s[2]             // BETA
        dup             v29.4s, v0.s[3]             // ALPHA_PRIME
        tst             w6, #7
        b.ne            10f
        cmp             w7, #4
        b.lt            10f
        lsl             x8, x4, #1                  // 2 * dst_stride
100:
        mov             x10, #0
        mov             w11, w6
101:
        add             x12, x0, x10
        add             x13, x1, x10
        add             x14, x3, x10
        add             x15, x5, x10
        add             x16, x14, x4
        ldp             q2, q18, [x15, #0]
        ldp             q3, q19, [x15, #256]
        ldp             q4, q20, [x15, #512]
        ldp             q5, q21, [x15, #768]

        ver97i_row_8s   2, 3, 4, 5, 6, 1, 18, 19, 20, 21, 22, 17
        add             x12, x12, x2
        add             x13, x13, x2
        add             x14, x14, x8
        add             x16, x16, x8

        ver97i_row_8s   1, 6, 2, 3, 4, 5, 17, 22, 18, 19, 20, 21
        add             x12, x12, x2
        add             x13, x13, x2
        add             x14, x14, x8
        add             x16, x16, x8

        ver97i_row_8s   5, 4, 1, 6, 2, 3, 21, 20, 17, 22, 18, 19
        add             x12, x12, x2
        add             x13, x13, x2
        add             x14, x14, x8
        add             x16, x16, x8

        ver97i_row_8s   3, 2, 5, 4, 1, 6, 19, 18, 21, 20, 17, 22

        stp             q6, q22, [x15, #0]
        stp             q1, q17, [x15, #256]
        stp             q3, q19, [x15, #512]
        stp             q2, q18, [x15, #768]
        add             x10, x10, #32
        subs            w11, w11, #8
        b.ne            101b

        add             x0, x0, x2, lsl #2
        add             x1, x1, x2, lsl #2
        add             x3, x3, x4, lsl #3
        sub             w7, w7, #4
        cmp             w7, #4
        b.ge            100b
        cbz             w7, 99f
10:
        add             x9, x3, x4
1:
        mov             x10, x0
        mov             x11, x1
        mov             x12, x3
        mov             x13, x9
        mov             x14, x5
        mov             w15, w6
        cmp             w15, #8
        b.lt            3f
2:
        ldp             q6,  q22, [x10], #32
        ldp             q1,  q17, [x11], #32
        ldp             q2,  q18, [x14, #0]
        ldp             q3,  q19, [x14, #256]
        ldp             q4,  q20, [x14, #512]
        ldp             q5,  q21, [x14, #768]
        lift97_int_4s   v6,  v2,  v1,  v26, sub, 0, v7,  v24
        lift97_int_4s   v22, v18, v17, v26, sub, 0, v23, v25
        lift97_int_4s   v2,  v3,  v6,  v27, sub, 0, v7,  v24
        lift97_int_4s   v18, v19, v22, v27, sub, 0, v23, v25
        lift97_int_4s   v3,  v4,  v2,  v28, add, 0, v7,  v24
        lift97_int_4s   v19, v20, v18, v28, add, 0, v23, v25
        lift97_int_4s   v4,  v5,  v3,  v29, add, 1, v7,  v24
        lift97_int_4s   v20, v21, v19, v29, add, 1, v23, v25
        stp             q4,  q20, [x12], #32
        stp             q3,  q19, [x13], #32
        stp             q1,  q17, [x14, #0]
        stp             q6,  q22, [x14, #256]
        stp             q2,  q18, [x14, #512]
        stp             q3,  q19, [x14, #768]
        add             x14, x14, #32
        sub             w15, w15, #8
        cmp             w15, #8
        b.ge            2b
3:
        cmp             w15, #4
        b.lt            4f
        ldr             q6, [x10], #16
        ldr             q1, [x11], #16
        ldr             q2, [x14, #0]
        ldr             q3, [x14, #256]
        ldr             q4, [x14, #512]
        ldr             q5, [x14, #768]
        lift97_int_4s   v6, v2, v1, v26, sub, 0, v7, v24
        lift97_int_4s   v2, v3, v6, v27, sub, 0, v7, v24
        lift97_int_4s   v3, v4, v2, v28, add, 0, v7, v24
        lift97_int_4s   v4, v5, v3, v29, add, 1, v7, v24
        str             q4, [x12], #16
        str             q3, [x13], #16
        str             q1, [x14, #0]
        str             q6, [x14, #256]
        str             q2, [x14, #512]
        str             q3, [x14, #768]
        add             x14, x14, #16
        sub             w15, w15, #4
4:
        cbz             w15, 6f
        mov             x16, #32768
5:
        ldrsw           x17, [x14, #0]
        ldrsw           x8,  [x11], #4
        str             w8,  [x14, #0]
        fmov            s1,  w17
        add             x8,  x17, x8
        mov             x17, #29066
        madd            x8,  x8,  x17, x16
        asr             x8,  x8,  #16
        ldr             w17, [x10], #4
        sub             w17, w17, w8
        ldrsw           x8,  [x14, #256]
        str             w17, [x14, #256]
        fmov            s2,  w8
        sxtw            x17, w17
        add             x8,  x8,  x17
        mov             x17, #57862
        madd            x8,  x8,  x17, x16
        asr             x8,  x8,  #16
        fmov            w17, s1
        sub             w17, w17, w8
        ldrsw           x8,  [x14, #512]
        str             w17, [x14, #512]
        fmov            s1,  w8
        sxtw            x17, w17
        add             x8,  x8,  x17
        mov             x17, #3472
        madd            x8,  x8,  x17, x16
        asr             x8,  x8,  #16
        fmov            w17, s2
        add             w17, w17, w8
        str             w17, [x13], #4
        ldrsw           x8,  [x14, #768]
        str             w17, [x14, #768]
        sxtw            x17, w17
        add             x8,  x8,  x17
        mov             x17, #38413
        madd            x17, x8,  x17, x16
        asr             x17, x17, #16
        add             w17, w17, w8
        fmov            w8,  s1
        add             w17, w17, w8
        str             w17, [x12], #4
        add             x14, x14, #4
        subs            w15, w15, #1
        b.ne            5b
6:
        add             x0, x0, x2
        add             x1, x1, x2
        add             x3, x3, x4, lsl #1
        add             x9, x9, x4, lsl #1
        subs            w7, w7, #1
        b.ne            1b
99:
        ret
endfunc

/* ============================================================================
 * Forward DWT & Encoder DSP Kernels (AArch64 NEON, zero callee-saved regs)
 * ============================================================================ */

/* void ff_dwt_hor_fwd_53_neon(int32_t *data, int32_t *tmp, int len, int cas);
 * x0: data, x1: tmp, w2: len, w3: cas
 * Uses ldp + uzp1/uzp2 + stp deinterleave, fused O' store to obuf & data+n_even,
 * and ssra for E' update. Zero callee-saved registers.
 */
function ff_dwt_hor_fwd_53_neon, export=1
        cmp             w2, #1
        b.lt            99f
        b.gt            1f
        cbz             w3, 99f
        ldr             w4, [x0]
        lsl             w4, w4, #1
        str             w4, [x0]
        ret
1:
        sxtw            x2, w2
        and             x3, x3, #1
        add             x4, x2, #1
        sub             x4, x4, x3
        lsr             x4, x4, #1                  // n_even
        add             x5, x2, x3
        lsr             x5, x5, #1                  // n_odd
        add             x6, x1, #32                 // ebuf = tmp + 8 ints
        add             x8, x4, #15
        and             x8, x8, #~7
        add             x8, x6, x8, lsl #2          // obuf
        add             x7, x0, x4, lsl #2          // data_o = data + 4 * n_even

        // Pass 1: deinterleave data[0..len-1] -> ebuf, obuf
        mov             x13, x0
        lsr             x12, x2, #1                 // pairs = len >> 1
        cbnz            x3, 10f

        mov             x14, x6                     // ebuf
        mov             x15, x8                     // obuf
        b               11f
10:
        mov             x14, x8                     // first goes to obuf when cas=1
        mov             x15, x6                     // second goes to ebuf when cas=1
11:
        cmp             x12, #8
        b.lt            13f
12:
        ldp             q0, q1, [x13], #32
        ldp             q2, q3, [x13], #32
        uzp1            v4.4s, v0.4s, v1.4s
        uzp2            v6.4s, v0.4s, v1.4s
        uzp1            v5.4s, v2.4s, v3.4s
        uzp2            v7.4s, v2.4s, v3.4s
        stp             q4, q5, [x14], #32
        stp             q6, q7, [x15], #32
        sub             x12, x12, #8
        cmp             x12, #8
        b.ge            12b
13:
        cmp             x12, #4
        b.lt            14f
        ldp             q0, q1, [x13], #32
        uzp1            v4.4s, v0.4s, v1.4s
        uzp2            v6.4s, v0.4s, v1.4s
        str             q4, [x14], #16
        str             q6, [x15], #16
        sub             x12, x12, #4
14:
        cbz             x12, 16f
15:
        ldp             w16, w17, [x13], #8
        str             w16, [x14], #4
        str             w17, [x15], #4
        subs            x12, x12, #1
        b.ne            15b
16:
        tbz             x2, #0, 17f
        ldr             w16, [x13]
        str             w16, [x14]
17:
        // Mirror ebuf[-1] = ebuf[0], ebuf[n_even] = ebuf[n_even - 1]
        ldr             w16, [x6]
        stur            w16, [x6, #-4]
        add             x9,  x6, x4, lsl #2
        ldur            w16, [x9, #-4]
        str             w16, [x9]

        // Pass 2: obuf[k] -= (eleft[k] + eleft[k+1]) >> 1 -> obuf & data_o
        sub             x14, x6, #4
        cmp             x3, #0
        csel            x14, x14, x6, ne            // eleft
        add             x9,  x14, #4                // eleft + 1
        mov             x13, x8                     // obuf
        mov             x15, x7                     // data_o
        mov             x12, x5                     // n_odd
        cmp             x12, #16
        b.lt            22f
21:
        ldp             q0,  q1,  [x13]
        ldp             q2,  q3,  [x13, #32]
        ldp             q4,  q5,  [x14], #32
        ldp             q6,  q7,  [x14], #32
        ldp             q16, q17, [x9],  #32
        ldp             q18, q19, [x9],  #32
        add             v4.4s, v4.4s, v16.4s
        add             v5.4s, v5.4s, v17.4s
        add             v6.4s, v6.4s, v18.4s
        add             v7.4s, v7.4s, v19.4s
        sshr            v4.4s, v4.4s, #1
        sshr            v5.4s, v5.4s, #1
        sshr            v6.4s, v6.4s, #1
        sshr            v7.4s, v7.4s, #1
        sub             v0.4s, v0.4s, v4.4s
        sub             v1.4s, v1.4s, v5.4s
        sub             v2.4s, v2.4s, v6.4s
        sub             v3.4s, v3.4s, v7.4s
        stp             q0,  q1,  [x13], #32
        stp             q2,  q3,  [x13], #32
        stp             q0,  q1,  [x15], #32
        stp             q2,  q3,  [x15], #32
        sub             x12, x12, #16
        cmp             x12, #16
        b.ge            21b
22:
        cmp             x12, #4
        b.lt            24f
23:
        ldr             q0,  [x13]
        ldr             q4,  [x14], #16
        ldr             q16, [x9],  #16
        add             v4.4s, v4.4s, v16.4s
        sshr            v4.4s, v4.4s, #1
        sub             v0.4s, v0.4s, v4.4s
        str             q0,  [x13], #16
        str             q0,  [x15], #16
        sub             x12, x12, #4
        cmp             x12, #4
        b.ge            23b
24:
        cbz             x12, 26f
25:
        ldr             w16, [x14], #4
        ldr             w17, [x9],  #4
        add             w16, w16, w17
        ldr             w1,  [x13]
        sub             w1,  w1,  w16, asr #1
        str             w1,  [x13], #4
        str             w1,  [x15], #4
        subs            x12, x12, #1
        b.ne            25b
26:
        // Mirror obuf[-1] = obuf[0], obuf[n_odd] = obuf[n_odd - 1]
        ldr             w16, [x8]
        stur            w16, [x8, #-4]
        ldur            w16, [x13, #-4]
        str             w16, [x13]

        // Pass 3: data[k] = ebuf[k] + ((oleft[k] + oleft[k+1] + 2) >> 2)
        sub             x14, x8, #4
        cmp             x3, #0
        csel            x14, x8, x14, ne            // oleft
        add             x9,  x14, #4                // oleft + 1
        mov             x13, x6                     // ebuf
        mov             x15, x0                     // data
        mov             x12, x4                     // n_even
        movi            v31.4s, #2
        cmp             x12, #16
        b.lt            32f
31:
        ldp             q0,  q1,  [x13], #32
        ldp             q2,  q3,  [x13], #32
        ldp             q4,  q5,  [x14], #32
        ldp             q6,  q7,  [x14], #32
        ldp             q16, q17, [x9],  #32
        ldp             q18, q19, [x9],  #32
        add             v4.4s, v4.4s, v16.4s
        add             v5.4s, v5.4s, v17.4s
        add             v6.4s, v6.4s, v18.4s
        add             v7.4s, v7.4s, v19.4s
        add             v4.4s, v4.4s, v31.4s
        add             v5.4s, v5.4s, v31.4s
        add             v6.4s, v6.4s, v31.4s
        add             v7.4s, v7.4s, v31.4s
        ssra            v0.4s, v4.4s, #2
        ssra            v1.4s, v5.4s, #2
        ssra            v2.4s, v6.4s, #2
        ssra            v3.4s, v7.4s, #2
        stp             q0,  q1,  [x15], #32
        stp             q2,  q3,  [x15], #32
        sub             x12, x12, #16
        cmp             x12, #16
        b.ge            31b
32:
        cmp             x12, #4
        b.lt            34f
33:
        ldr             q0,  [x13], #16
        ldr             q4,  [x14], #16
        ldr             q16, [x9],  #16
        add             v4.4s, v4.4s, v16.4s
        add             v4.4s, v4.4s, v31.4s
        ssra            v0.4s, v4.4s, #2
        str             q0,  [x15], #16
        sub             x12, x12, #4
        cmp             x12, #4
        b.ge            33b
34:
        cbz             x12, 99f
35:
        ldr             w16, [x14], #4
        ldr             w17, [x9],  #4
        add             w16, w16, w17
        add             w16, w16, #2
        ldr             w1,  [x13], #4
        add             w1,  w1,  w16, asr #2
        str             w1,  [x15], #4
        subs            x12, x12, #1
        b.ne            35b
99:
        ret
endfunc

/* void ff_dwt_hor_fwd_97_int_neon(int32_t *data, int32_t *tmp, int len, int cas);
 * x0: data, x1: tmp, w2: len, w3: cas
 * Exact 64-bit intermediate fixed-point forward 9/7 lifting. Zero callee-saved regs.
 */
function ff_dwt_hor_fwd_97_int_neon, export=1
        cmp             w2, #1
        b.lt            99f
        b.gt            1f
        ldrsw           x4, [x0]
        cbnz            w3, 100f
        movz            w5, #15085
        movk            w5, #1, lsl #16             // I_LFTG_K = 80621
        mov             x6, #32768
        madd            x4, x4, x5, x6
        asr             x4, x4, #16
        str             w4, [x0]
        ret
100:
        mov             w5, #53274                  // I_LFTG_X = 53274
        mov             x6, #16384
        madd            x4, x4, x5, x6
        asr             x4, x4, #15
        str             w4, [x0]
        ret
1:
        movrel          x16, j2k_dwt97_int_params
        ldr             q4, [x16]
        dup             v3.4s, v4.s[0]              // DELTA  = 29066
        dup             v2.4s, v4.s[1]              // GAMMA  = 57862
        dup             v1.4s, v4.s[2]              // BETA   = 3472
        dup             v0.4s, v4.s[3]              // ALPHA' = 38413
        sxtw            x2, w2
        and             x3, x3, #1
        add             x4, x2, #1
        sub             x4, x4, x3
        lsr             x4, x4, #1                  // n_even
        add             x5, x2, x3
        lsr             x5, x5, #1                  // n_odd
        add             x6, x1, #32                 // ebuf
        add             x8, x4, #15
        and             x8, x8, #~7
        add             x8, x6, x8, lsl #2          // obuf
        add             x7, x0, x4, lsl #2          // data_o = data + 4 * n_even
        mov             x11, #32768

        // Deinterleave data -> ebuf, obuf
        mov             x13, x0
        lsr             x12, x2, #1
        cbnz            x3, 10f
        mov             x14, x6
        mov             x15, x8
        b               11f
10:
        mov             x14, x8
        mov             x15, x6
11:
        cmp             x12, #8
        b.lt            13f
12:
        ldp             q16, q17, [x13], #32
        ldp             q18, q19, [x13], #32
        uzp1            v4.4s, v16.4s, v17.4s
        uzp2            v6.4s, v16.4s, v17.4s
        uzp1            v5.4s, v18.4s, v19.4s
        uzp2            v7.4s, v18.4s, v19.4s
        stp             q4, q5, [x14], #32
        stp             q6, q7, [x15], #32
        sub             x12, x12, #8
        cmp             x12, #8
        b.ge            12b
13:
        cmp             x12, #4
        b.lt            14f
        ldp             q16, q17, [x13], #32
        uzp1            v4.4s, v16.4s, v17.4s
        uzp2            v6.4s, v16.4s, v17.4s
        str             q4, [x14], #16
        str             q6, [x15], #16
        sub             x12, x12, #4
14:
        cbz             x12, 16f
15:
        ldp             w16, w17, [x13], #8
        str             w16, [x14], #4
        str             w17, [x15], #4
        subs            x12, x12, #1
        b.ne            15b
16:
        tbz             x2, #0, 17f
        ldr             w16, [x13]
        str             w16, [x14]
17:
        // Step 1: ALPHA (obuf -= sum + ((38413 * sum + 32768) >> 16))
        ldr             w16, [x6]
        stur            w16, [x6, #-4]
        add             x9,  x6, x4, lsl #2
        ldur            w16, [x9, #-4]
        str             w16, [x9]

        sub             x14, x6, #4
        cmp             x3, #0
        csel            x14, x14, x6, ne            // eleft
        add             x9,  x14, #4
        mov             x13, x8                     // obuf
        mov             x12, x5                     // n_odd
        cmp             x12, #8
        b.lt            22f
21:
        ldp             q16, q17, [x13]
        ldp             q4,  q5,  [x14], #32
        ldp             q6,  q7,  [x9],  #32
        lift97_int_8s   v16, v4, v6, v17, v5, v7, v0, sub, 1, v18, v19, v20, v21
        stp             q16, q17, [x13], #32
        sub             x12, x12, #8
        cmp             x12, #8
        b.ge            21b
22:
        cmp             x12, #4
        b.lt            23f
        ldr             q16, [x13]
        ldr             q4,  [x14], #16
        ldr             q6,  [x9],  #16
        lift97_int_4s   v16, v4, v6, v0, sub, 1, v18, v19
        str             q16, [x13], #16
        sub             x12, x12, #4
23:
        cbz             x12, 25f
        mov             x10, #38413
24:
        ldr             w16, [x14], #4
        ldr             w17, [x9],  #4
        ldr             w1,  [x13]
        lift97_int_s    w1,  w16, w17, x10, x11, sub, 1, x16, w16
        str             w1,  [x13], #4
        subs            x12, x12, #1
        b.ne            24b
25:
        // Step 2: BETA (ebuf -= ((3472 * sum + 32768) >> 16))
        ldr             w16, [x8]
        stur            w16, [x8, #-4]
        ldur            w16, [x13, #-4]
        str             w16, [x13]

        sub             x14, x8, #4
        cmp             x3, #0
        csel            x14, x8, x14, ne            // oleft
        add             x9,  x14, #4
        mov             x13, x6                     // ebuf
        mov             x12, x4                     // n_even
        cmp             x12, #8
        b.lt            32f
31:
        ldp             q16, q17, [x13]
        ldp             q4,  q5,  [x14], #32
        ldp             q6,  q7,  [x9],  #32
        lift97_int_8s   v16, v4, v6, v17, v5, v7, v1, sub, 0, v18, v19, v20, v21
        stp             q16, q17, [x13], #32
        sub             x12, x12, #8
        cmp             x12, #8
        b.ge            31b
32:
        cmp             x12, #4
        b.lt            33f
        ldr             q16, [x13]
        ldr             q4,  [x14], #16
        ldr             q6,  [x9],  #16
        lift97_int_4s   v16, v4, v6, v1, sub, 0, v18, v19
        str             q16, [x13], #16
        sub             x12, x12, #4
33:
        cbz             x12, 35f
        mov             x10, #3472
34:
        ldr             w16, [x14], #4
        ldr             w17, [x9],  #4
        ldr             w1,  [x13]
        lift97_int_s    w1,  w16, w17, x10, x11, sub, 0, x16, w16
        str             w1,  [x13], #4
        subs            x12, x12, #1
        b.ne            34b
35:
        // Step 3: GAMMA (obuf += ((57862 * sum + 32768) >> 16)), store to obuf & data_o
        ldr             w16, [x6]
        stur            w16, [x6, #-4]
        ldur            w16, [x13, #-4]
        str             w16, [x13]

        sub             x14, x6, #4
        cmp             x3, #0
        csel            x14, x14, x6, ne            // eleft
        add             x9,  x14, #4
        mov             x13, x8                     // obuf
        mov             x15, x7                     // data_o
        mov             x12, x5                     // n_odd
        cmp             x12, #8
        b.lt            42f
41:
        ldp             q16, q17, [x13]
        ldp             q4,  q5,  [x14], #32
        ldp             q6,  q7,  [x9],  #32
        lift97_int_8s   v16, v4, v6, v17, v5, v7, v2, add, 0, v18, v19, v20, v21
        stp             q16, q17, [x13], #32
        stp             q16, q17, [x15], #32
        sub             x12, x12, #8
        cmp             x12, #8
        b.ge            41b
42:
        cmp             x12, #4
        b.lt            43f
        ldr             q16, [x13]
        ldr             q4,  [x14], #16
        ldr             q6,  [x9],  #16
        lift97_int_4s   v16, v4, v6, v2, add, 0, v18, v19
        str             q16, [x13], #16
        str             q16, [x15], #16
        sub             x12, x12, #4
43:
        cbz             x12, 45f
        mov             x10, #57862
44:
        ldr             w16, [x14], #4
        ldr             w17, [x9],  #4
        ldr             w1,  [x13]
        lift97_int_s    w1,  w16, w17, x10, x11, add, 0, x16, w16
        str             w1,  [x13], #4
        str             w1,  [x15], #4
        subs            x12, x12, #1
        b.ne            44b
45:
        // Step 4: DELTA (data[k] = ebuf[k] + ((29066 * sum + 32768) >> 16))
        ldr             w16, [x8]
        stur            w16, [x8, #-4]
        ldur            w16, [x13, #-4]
        str             w16, [x13]

        sub             x14, x8, #4
        cmp             x3, #0
        csel            x14, x8, x14, ne            // oleft
        add             x9,  x14, #4
        mov             x13, x6                     // ebuf
        mov             x15, x0                     // data
        mov             x12, x4                     // n_even
        cmp             x12, #8
        b.lt            52f
51:
        ldp             q16, q17, [x13], #32
        ldp             q4,  q5,  [x14], #32
        ldp             q6,  q7,  [x9],  #32
        lift97_int_8s   v16, v4, v6, v17, v5, v7, v3, add, 0, v18, v19, v20, v21
        stp             q16, q17, [x15], #32
        sub             x12, x12, #8
        cmp             x12, #8
        b.ge            51b
52:
        cmp             x12, #4
        b.lt            53f
        ldr             q16, [x13], #16
        ldr             q4,  [x14], #16
        ldr             q6,  [x9],  #16
        lift97_int_4s   v16, v4, v6, v3, add, 0, v18, v19
        str             q16, [x15], #16
        sub             x12, x12, #4
53:
        cbz             x12, 99f
        mov             x10, #29066
54:
        ldr             w16, [x14], #4
        ldr             w17, [x9],  #4
        ldr             w1,  [x13], #4
        lift97_int_s    w1,  w16, w17, x10, x11, add, 0, x16, w16
        str             w1,  [x15], #4
        subs            x12, x12, #1
        b.ne            54b
99:
        ret
endfunc

/* Helper macros for 4-row register-blocked forward vertical DWT loops (NEON, 8 cols/iter) */
.macro ver_fwd53_row_8s s0a, s1a, loa, lea, s0b, s1b, lob, leb
        ldp             q\loa, q\lob, [x12]
        ldp             q\lea, q\leb, [x13]
        add             v4.4s,  v\s0a\().4s, v\lea\().4s
        add             v20.4s, v\s0b\().4s, v\leb\().4s
        sshr            v4.4s,  v4.4s,  #1
        sshr            v20.4s, v20.4s, #1
        sub             v\loa\().4s, v\loa\().4s, v4.4s
        sub             v\lob\().4s, v\lob\().4s, v20.4s
        add             v5.4s,  v\s1a\().4s, v\loa\().4s
        add             v21.4s, v\s1b\().4s, v\lob\().4s
        add             v5.4s,  v5.4s,  v31.4s
        add             v21.4s, v21.4s, v31.4s
        ssra            v\s0a\().4s, v5.4s,  #2
        ssra            v\s0b\().4s, v21.4s, #2
        stp             q\s0a, q\s0b, [x14]
        stp             q\loa, q\lob, [x16]
.endm

.macro ver_fwd97i_row_8s s0a, s1a, s2a, s3a, loa, lea, s0b, s1b, s2b, s3b, lob, leb
        ldp             q\loa, q\lob, [x12]
        ldp             q\lea, q\leb, [x13]
        lift97_int_4s   v\loa, v\s0a, v\lea, v26, sub, 1, v7,  v24
        lift97_int_4s   v\lob, v\s0b, v\leb, v26, sub, 1, v23, v25
        lift97_int_4s   v\s0a, v\s1a, v\loa, v27, sub, 0, v7,  v24
        lift97_int_4s   v\s0b, v\s1b, v\lob, v27, sub, 0, v23, v25
        lift97_int_4s   v\s1a, v\s2a, v\s0a, v28, add, 0, v7,  v24
        lift97_int_4s   v\s1b, v\s2b, v\s0b, v28, add, 0, v23, v25
        lift97_int_4s   v\s2a, v\s3a, v\s1a, v29, add, 0, v7,  v24
        lift97_int_4s   v\s2b, v\s3b, v\s1b, v29, add, 0, v23, v25
        stp             q\s2a, q\s2b, [x14]
        stp             q\s1a, q\s1b, [x16]
.endm

/* void ff_dwt_ver_fwd_53_loop_neon(src, src_stride, dst_e, dst_o, dst_stride, state, width, n_iters);
 * x0: src, x1: src_stride, x2: dst_e, x3: dst_o, x4: dst_stride, x5: state, w6: width, w7: n_iters
 * 4-row register-blocked (8 cols x 4 rows/iter) + ssra, zero callee-saved regs.
 */
function ff_dwt_ver_fwd_53_loop_neon, export=1
        cmp             w7, #0
        b.le            99f
        cmp             w6, #0
        b.le            99f
        movi            v31.4s, #2
        lsl             x8, x1, #1                  // 2 * src_stride
        tst             w6, #7
        b.ne            10f
        cmp             w7, #4
        b.lt            10f
100:
        mov             x10, #0
        mov             w11, w6
101:
        add             x12, x0, x10
        add             x13, x12, x1
        add             x14, x2, x10
        add             x16, x3, x10
        add             x15, x5, x10
        ldp             q2, q18, [x15, #0]
        ldp             q3, q19, [x15, #256]

        ver_fwd53_row_8s 2, 3, 0, 1, 18, 19, 16, 17
        add             x12, x12, x8
        add             x13, x13, x8
        add             x14, x14, x4
        add             x16, x16, x4

        ver_fwd53_row_8s 1, 0, 2, 3, 17, 16, 18, 19
        add             x12, x12, x8
        add             x13, x13, x8
        add             x14, x14, x4
        add             x16, x16, x4

        ver_fwd53_row_8s 3, 2, 1, 0, 19, 18, 17, 16
        add             x12, x12, x8
        add             x13, x13, x8
        add             x14, x14, x4
        add             x16, x16, x4

        ver_fwd53_row_8s 0, 1, 3, 2, 16, 17, 19, 18

        stp             q2, q18, [x15, #0]
        stp             q3, q19, [x15, #256]
        add             x10, x10, #32
        subs            w11, w11, #8
        b.ne            101b

        add             x0, x0, x8, lsl #2
        add             x2, x2, x4, lsl #2
        add             x3, x3, x4, lsl #2
        sub             w7, w7, #4
        cmp             w7, #4
        b.ge            100b
        cbz             w7, 99f
10:
        add             x9, x0, x1
1:
        mov             x10, x0
        mov             x11, x9
        mov             x12, x2
        mov             x13, x3
        mov             x14, x5
        mov             w15, w6
        cmp             w15, #8
        b.lt            3f
2:
        ldp             q0,  q16, [x10], #32
        ldp             q1,  q17, [x11], #32
        ldp             q2,  q18, [x14, #0]
        ldp             q3,  q19, [x14, #256]
        add             v4.4s,  v2.4s,  v1.4s
        add             v20.4s, v18.4s, v17.4s
        sshr            v4.4s,  v4.4s,  #1
        sshr            v20.4s, v20.4s, #1
        sub             v0.4s,  v0.4s,  v4.4s
        sub             v16.4s, v16.4s, v20.4s
        add             v5.4s,  v3.4s,  v0.4s
        add             v21.4s, v19.4s, v16.4s
        add             v5.4s,  v5.4s,  v31.4s
        add             v21.4s, v21.4s, v31.4s
        ssra            v2.4s,  v5.4s,  #2
        ssra            v18.4s, v21.4s, #2
        stp             q2,  q18, [x12], #32
        stp             q0,  q16, [x13], #32
        stp             q1,  q17, [x14, #0]
        stp             q0,  q16, [x14, #256]
        add             x14, x14, #32
        sub             w15, w15, #8
        cmp             w15, #8
        b.ge            2b
3:
        cmp             w15, #4
        b.lt            4f
        ldr             q0, [x10], #16
        ldr             q1, [x11], #16
        ldr             q2, [x14, #0]
        ldr             q3, [x14, #256]
        add             v4.4s, v2.4s, v1.4s
        sshr            v4.4s, v4.4s, #1
        sub             v0.4s, v0.4s, v4.4s
        add             v5.4s, v3.4s, v0.4s
        add             v5.4s, v5.4s, v31.4s
        ssra            v2.4s, v5.4s, #2
        str             q2, [x12], #16
        str             q0, [x13], #16
        str             q1, [x14, #0]
        str             q0, [x14, #256]
        add             x14, x14, #16
        sub             w15, w15, #4
4:
        cbz             w15, 6f
5:
        ldr             w16, [x14, #0]
        ldr             w17, [x11], #4
        str             w17, [x14, #0]
        add             w17, w16, w17
        ldr             w1,  [x10], #4
        sub             w1,  w1,  w17, asr #1
        ldr             w17, [x14, #256]
        str             w1,  [x14, #256]
        add             w17, w17, w1
        add             w17, w17, #2
        add             w16, w16, w17, asr #2
        str             w16, [x12], #4
        str             w1,  [x13], #4
        add             x14, x14, #4
        subs            w15, w15, #1
        b.ne            5b
6:
        add             x0, x0, x8
        add             x9, x9, x8
        add             x2, x2, x4
        add             x3, x3, x4
        subs            w7, w7, #1
        b.ne            1b
99:
        ret
endfunc

/* void ff_dwt_ver_fwd_97_int_loop_neon(src, src_stride, dst_e, dst_o, dst_stride, state, width, n_iters);
 * 4-row register-blocked (8 cols x 4 rows/iter), exact 64-bit intermediate fixed-point.
 */
function ff_dwt_ver_fwd_97_int_loop_neon, export=1
        cmp             w7, #0
        b.le            99f
        cmp             w6, #0
        b.le            99f
        movrel          x8, j2k_dwt97_int_params
        ldr             q0, [x8]                    // [DELTA, GAMMA, BETA, ALPHA_PRIME]
        dup             v26.4s, v0.s[3]             // ALPHA_PRIME
        dup             v27.4s, v0.s[2]             // BETA
        dup             v28.4s, v0.s[1]             // GAMMA
        dup             v29.4s, v0.s[0]             // DELTA
        lsl             x8, x1, #1                  // 2 * src_stride
        tst             w6, #7
        b.ne            10f
        cmp             w7, #4
        b.lt            10f
100:
        mov             x10, #0
        mov             w11, w6
101:
        add             x12, x0, x10
        add             x13, x12, x1
        add             x14, x2, x10
        add             x16, x3, x10
        add             x15, x5, x10
        ldp             q2, q18, [x15, #0]
        ldp             q3, q19, [x15, #256]
        ldp             q4, q20, [x15, #512]
        ldp             q5, q21, [x15, #768]

        ver_fwd97i_row_8s 2, 3, 4, 5, 6, 1, 18, 19, 20, 21, 22, 17
        add             x12, x12, x8
        add             x13, x13, x8
        add             x14, x14, x4
        add             x16, x16, x4

        ver_fwd97i_row_8s 1, 6, 2, 3, 4, 5, 17, 22, 18, 19, 20, 21
        add             x12, x12, x8
        add             x13, x13, x8
        add             x14, x14, x4
        add             x16, x16, x4

        ver_fwd97i_row_8s 5, 4, 1, 6, 2, 3, 21, 20, 17, 22, 18, 19
        add             x12, x12, x8
        add             x13, x13, x8
        add             x14, x14, x4
        add             x16, x16, x4

        ver_fwd97i_row_8s 3, 2, 5, 4, 1, 6, 19, 18, 21, 20, 17, 22

        stp             q6, q22, [x15, #0]
        stp             q1, q17, [x15, #256]
        stp             q3, q19, [x15, #512]
        stp             q2, q18, [x15, #768]
        add             x10, x10, #32
        subs            w11, w11, #8
        b.ne            101b

        add             x0, x0, x8, lsl #2
        add             x2, x2, x4, lsl #2
        add             x3, x3, x4, lsl #2
        sub             w7, w7, #4
        cmp             w7, #4
        b.ge            100b
        cbz             w7, 99f
10:
        add             x9, x0, x1
1:
        mov             x10, x0
        mov             x11, x9
        mov             x12, x2
        mov             x13, x3
        mov             x14, x5
        mov             w15, w6
        cmp             w15, #8
        b.lt            3f
2:
        ldp             q6,  q22, [x10], #32
        ldp             q1,  q17, [x11], #32
        ldp             q2,  q18, [x14, #0]
        ldp             q3,  q19, [x14, #256]
        ldp             q4,  q20, [x14, #512]
        ldp             q5,  q21, [x14, #768]
        lift97_int_4s   v6,  v2,  v1,  v26, sub, 1, v7,  v24
        lift97_int_4s   v22, v18, v17, v26, sub, 1, v23, v25
        lift97_int_4s   v2,  v3,  v6,  v27, sub, 0, v7,  v24
        lift97_int_4s   v18, v19, v22, v27, sub, 0, v23, v25
        lift97_int_4s   v3,  v4,  v2,  v28, add, 0, v7,  v24
        lift97_int_4s   v19, v20, v18, v28, add, 0, v23, v25
        lift97_int_4s   v4,  v5,  v3,  v29, add, 0, v7,  v24
        lift97_int_4s   v20, v21, v19, v29, add, 0, v23, v25
        stp             q4,  q20, [x12], #32
        stp             q3,  q19, [x13], #32
        stp             q1,  q17, [x14, #0]
        stp             q6,  q22, [x14, #256]
        stp             q2,  q18, [x14, #512]
        stp             q3,  q19, [x14, #768]
        add             x14, x14, #32
        sub             w15, w15, #8
        cmp             w15, #8
        b.ge            2b
3:
        cmp             w15, #4
        b.lt            4f
        ldr             q6, [x10], #16
        ldr             q1, [x11], #16
        ldr             q2, [x14, #0]
        ldr             q3, [x14, #256]
        ldr             q4, [x14, #512]
        ldr             q5, [x14, #768]
        lift97_int_4s   v6, v2, v1, v26, sub, 1, v7, v24
        lift97_int_4s   v2, v3, v6, v27, sub, 0, v7, v24
        lift97_int_4s   v3, v4, v2, v28, add, 0, v7, v24
        lift97_int_4s   v4, v5, v3, v29, add, 0, v7, v24
        str             q4, [x12], #16
        str             q3, [x13], #16
        str             q1, [x14, #0]
        str             q6, [x14, #256]
        str             q2, [x14, #512]
        str             q3, [x14, #768]
        add             x14, x14, #16
        sub             w15, w15, #4
4:
        cbz             w15, 6f
        mov             x16, #32768
5:
        ldrsw           x17, [x14, #0]
        ldrsw           x1,  [x11], #4
        str             w1,  [x14, #0]
        fmov            s1,  w17
        add             x1,  x17, x1
        mov             x17, #38413
        madd            x17, x1,  x17, x16
        asr             x17, x17, #16
        add             w17, w17, w1
        ldr             w1,  [x10], #4
        sub             w17, w1,  w17
        ldrsw           x1,  [x14, #256]
        str             w17, [x14, #256]
        fmov            s2,  w1
        sxtw            x17, w17
        add             x1,  x1,  x17
        mov             x17, #3472
        madd            x1,  x1,  x17, x16
        asr             x1,  x1,  #16
        fmov            w17, s1
        sub             w17, w17, w1
        ldrsw           x1,  [x14, #512]
        str             w17, [x14, #512]
        fmov            s1,  w1
        sxtw            x17, w17
        add             x1,  x1,  x17
        mov             x17, #57862
        madd            x1,  x1,  x17, x16
        asr             x1,  x1,  #16
        fmov            w17, s2
        add             w17, w17, w1
        str             w17, [x13], #4
        ldrsw           x1,  [x14, #768]
        str             w17, [x14, #768]
        sxtw            x17, w17
        add             x1,  x1,  x17
        mov             x17, #29066
        madd            x1,  x1,  x17, x16
        asr             x1,  x1,  #16
        fmov            w17, s1
        add             w17, w17, w1
        str             w17, [x12], #4
        add             x14, x14, #4
        subs            w15, w15, #1
        b.ne            5b
6:
        add             x0, x0, x8
        add             x9, x9, x8
        add             x2, x2, x4
        add             x3, x3, x4
        subs            w7, w7, #1
        b.ne            1b
99:
        ret
endfunc

/* void ff_dwt_preshift_97_neon(int32_t *data, ptrdiff_t stride, int width, int height); */
function ff_dwt_preshift_97_neon, export=1
        cmp             w3, #0
        b.le            99f
        cmp             w2, #0
        b.le            99f
1:
        mov             x4, x0
        mov             w5, w2
        cmp             w5, #32
        b.lt            20f
2:
        ldp             q0, q1, [x4]
        ldp             q2, q3, [x4, #32]
        ldp             q4, q5, [x4, #64]
        ldp             q6, q7, [x4, #96]
        shl             v0.4s, v0.4s, #8
        shl             v1.4s, v1.4s, #8
        shl             v2.4s, v2.4s, #8
        shl             v3.4s, v3.4s, #8
        shl             v4.4s, v4.4s, #8
        shl             v5.4s, v5.4s, #8
        shl             v6.4s, v6.4s, #8
        shl             v7.4s, v7.4s, #8
        stp             q0, q1, [x4]
        stp             q2, q3, [x4, #32]
        stp             q4, q5, [x4, #64]
        stp             q6, q7, [x4, #96]
        add             x4, x4, #128
        sub             w5, w5, #32
        cmp             w5, #32
        b.ge            2b
20:
        cmp             w5, #16
        b.lt            3f
        ldp             q0, q1, [x4]
        ldp             q2, q3, [x4, #32]
        shl             v0.4s, v0.4s, #8
        shl             v1.4s, v1.4s, #8
        shl             v2.4s, v2.4s, #8
        shl             v3.4s, v3.4s, #8
        stp             q0, q1, [x4]
        stp             q2, q3, [x4, #32]
        add             x4, x4, #64
        sub             w5, w5, #16
3:
        cmp             w5, #4
        b.lt            5f
4:
        ldr             q0, [x4]
        shl             v0.4s, v0.4s, #8
        str             q0, [x4], #16
        sub             w5, w5, #4
        cmp             w5, #4
        b.ge            4b
5:
        cbz             w5, 7f
6:
        ldr             w6, [x4]
        lsl             w6, w6, #8
        str             w6, [x4], #4
        subs            w5, w5, #1
        b.ne            6b
7:
        add             x0, x0, x1
        subs            w3, w3, #1
        b.ne            1b
99:
        ret
endfunc

/* void ff_dwt_unshift_97_neon(int32_t *data, int len); */
function ff_dwt_unshift_97_neon, export=1
        cmp             w1, #0
        b.le            99f
        cmp             w1, #32
        b.lt            10f
1:
        ldp             q0, q1, [x0]
        ldp             q2, q3, [x0, #32]
        ldp             q4, q5, [x0, #64]
        ldp             q6, q7, [x0, #96]
        srshr           v0.4s, v0.4s, #8
        srshr           v1.4s, v1.4s, #8
        srshr           v2.4s, v2.4s, #8
        srshr           v3.4s, v3.4s, #8
        srshr           v4.4s, v4.4s, #8
        srshr           v5.4s, v5.4s, #8
        srshr           v6.4s, v6.4s, #8
        srshr           v7.4s, v7.4s, #8
        stp             q0, q1, [x0]
        stp             q2, q3, [x0, #32]
        stp             q4, q5, [x0, #64]
        stp             q6, q7, [x0, #96]
        add             x0, x0, #128
        sub             w1, w1, #32
        cmp             w1, #32
        b.ge            1b
10:
        cmp             w1, #16
        b.lt            2f
        ldp             q0, q1, [x0]
        ldp             q2, q3, [x0, #32]
        srshr           v0.4s, v0.4s, #8
        srshr           v1.4s, v1.4s, #8
        srshr           v2.4s, v2.4s, #8
        srshr           v3.4s, v3.4s, #8
        stp             q0, q1, [x0]
        stp             q2, q3, [x0, #32]
        add             x0, x0, #64
        sub             w1, w1, #16
2:
        cmp             w1, #4
        b.lt            4f
3:
        ldr             q0, [x0]
        srshr           v0.4s, v0.4s, #8
        str             q0, [x0], #16
        sub             w1, w1, #4
        cmp             w1, #4
        b.ge            3b
4:
        cbz             w1, 99f
5:
        ldr             w2, [x0]
        add             w2, w2, #128
        asr             w2, w2, #8
        str             w2, [x0], #4
        subs            w1, w1, #1
        b.ne            5b
99:
        ret
endfunc

/* int ff_cblk_quant_prep_53_neon(dst_data, dst_flags, col_or, t1_stride,
 *                                src, src_stride, width, height);
 * Uses uzp2.8h + and 0x8000 for 2-instruction 8-wide sign extraction!
 */
function ff_cblk_quant_prep_53_neon, export=1
        cmp             w6, #0
        b.le            98f
        cmp             w7, #0
        b.le            98f
        lsl             x5, x5, #2
        lsl             x9, x3, #1
        lsl             x3, x3, #2
        add             w10, w7, #1
        uxtw            x10, w10
        madd            x10, x10, x9, x1
        movi            v31.8h, #0x80, lsl #8
        movi            v30.4s, #0
        movi            v29.4s, #0

        cmp             w6, #16
        b.ne            30f

        stp             q29, q29, [x1]
        str             wzr, [x1, #32]
        stp             q29, q29, [x10]
        str             wzr, [x10, #32]
        add             x1, x1, x9
1:
        mov             w11, #4
        cmp             w7, #4
        csel            w11, w7, w11, lt
        sub             w7, w7, w11
        movi            v24.4s, #0
        movi            v25.4s, #0
        movi            v26.4s, #0
        movi            v27.4s, #0
2:
        ldp             q0, q1, [x4]
        ldp             q2, q3, [x4, #32]
        shl             v0.4s, v0.4s, #6
        shl             v1.4s, v1.4s, #6
        shl             v2.4s, v2.4s, #6
        shl             v3.4s, v3.4s, #6
        uzp2            v4.8h, v0.8h, v1.8h
        uzp2            v5.8h, v2.8h, v3.8h
        and             v4.16b, v4.16b, v31.16b
        and             v5.16b, v5.16b, v31.16b
        strh            wzr, [x1]
        add             x13, x1, #2
        stp             q4, q5, [x13]
        strh            wzr, [x1, #34]
        abs             v0.4s, v0.4s
        abs             v1.4s, v1.4s
        abs             v2.4s, v2.4s
        abs             v3.4s, v3.4s
        stp             q0, q1, [x0]
        stp             q2, q3, [x0, #32]
        orr             v24.16b, v24.16b, v0.16b
        orr             v25.16b, v25.16b, v1.16b
        orr             v26.16b, v26.16b, v2.16b
        orr             v27.16b, v27.16b, v3.16b
        smax            v0.4s, v0.4s, v1.4s
        smax            v2.4s, v2.4s, v3.4s
        smax            v0.4s, v0.4s, v2.4s
        smax            v30.4s, v30.4s, v0.4s
        add             x4, x4, x5
        add             x0, x0, x3
        add             x1, x1, x9
        subs            w11, w11, #1
        b.ne            2b
        stp             q24, q25, [x2]
        stp             q26, q27, [x2, #32]
        add             x2, x2, #256
        cbnz            w7, 1b
        smaxv           s30, v30.4s
        fmov            w0, s30
        ret

30:
        add             w12, w6, #2
        mov             x13, x1
        mov             x14, x10
31:
        cmp             w12, #8
        b.lt            32f
        str             q29, [x13], #16
        str             q29, [x14], #16
        sub             w12, w12, #8
        b               31b
32:
        cbz             w12, 34f
33:
        strh            wzr, [x13], #2
        strh            wzr, [x14], #2
        subs            w12, w12, #1
        b.ne            33b
34:
        add             x1, x1, x9
        mov             w10, #0
        uxtw            x17, w6
40:
        mov             w11, #4
        cmp             w7, #4
        csel            w11, w7, w11, lt
        sub             w7, w7, w11
        mov             x13, x2
        mov             w12, w6
41:
        cmp             w12, #4
        b.lt            42f
        str             q29, [x13], #16
        sub             w12, w12, #4
        b               41b
42:
        cbz             w12, 44f
43:
        str             wzr, [x13], #4
        subs            w12, w12, #1
        b.ne            43b
44:
        strh            wzr, [x1]
        add             x13, x1, x17, lsl #1
        strh            wzr, [x13, #2]
        mov             x12, x4
        mov             x13, x0
        add             x14, x1, #2
        mov             x15, x2
        mov             w16, w6
        cmp             w16, #8
        b.lt            46f
45:
        ldp             q0, q1, [x12], #32
        shl             v0.4s, v0.4s, #6
        shl             v1.4s, v1.4s, #6
        uzp2            v4.8h, v0.8h, v1.8h
        and             v4.16b, v4.16b, v31.16b
        str             q4, [x14], #16
        abs             v0.4s, v0.4s
        abs             v1.4s, v1.4s
        stp             q0, q1, [x13], #32
        ldp             q2, q3, [x15]
        orr             v2.16b, v2.16b, v0.16b
        orr             v3.16b, v3.16b, v1.16b
        stp             q2, q3, [x15], #32
        smax            v0.4s, v0.4s, v1.4s
        smax            v30.4s, v30.4s, v0.4s
        sub             w16, w16, #8
        cmp             w16, #8
        b.ge            45b
46:
        cmp             w16, #4
        b.lt            47f
        ldr             q0, [x12], #16
        shl             v0.4s, v0.4s, #6
        uzp2            v4.8h, v0.8h, v0.8h
        and             v4.16b, v4.16b, v31.16b
        str             d4, [x14], #8
        abs             v0.4s, v0.4s
        str             q0, [x13], #16
        ldr             q2, [x15]
        orr             v2.16b, v2.16b, v0.16b
        str             q2, [x15], #16
        smax            v30.4s, v30.4s, v0.4s
        sub             w16, w16, #4
47:
        cbz             w16, 49f
        mov             w8, #0x8000
48:
        ldr             w2, [x12], #4
        lsl             w2, w2, #6
        cmp             w2, #0
        csel            w6, w8, wzr, lt
        strh            w6, [x14], #2
        cneg            w2, w2, lt
        str             w2, [x13], #4
        ldr             w6, [x15]
        orr             w6, w6, w2
        str             w6, [x15], #4
        cmp             w2, w10
        csel            w10, w2, w10, gt
        subs            w16, w16, #1
        b.ne            48b
        mov             w6, w17
        sub             x2, x15, x17, lsl #2
49:
        add             x4, x4, x5
        add             x0, x0, x3
        add             x1, x1, x9
        subs            w11, w11, #1
        b.ne            44b
        add             x2, x2, #256
        cbnz            w7, 40b
        smaxv           s30, v30.4s
        fmov            w0, s30
        cmp             w10, w0
        csel            w0, w10, w0, gt
        ret
98:
        mov             w0, #0
        ret
endfunc

/* int ff_cblk_quant_prep_97_neon(dst_data, dst_flags, col_or, t1_stride,
 *                                src, src_stride, width, height, multiplier);
 * [sp, #0]: int32_t multiplier
 */
function ff_cblk_quant_prep_97_neon, export=1
        cmp             w6, #0
        b.le            98f
        cmp             w7, #0
        b.le            98f
        ldrsw           x8, [sp]
        dup             v28.4s, w8
        lsl             x5, x5, #2
        lsl             x9, x3, #1
        lsl             x3, x3, #2
        add             w10, w7, #1
        uxtw            x10, w10
        madd            x10, x10, x9, x1
        movi            v31.8h, #0x80, lsl #8
        movi            v30.4s, #0
        movi            v29.4s, #0

        cmp             w6, #16
        b.ne            30f

        stp             q29, q29, [x1]
        str             wzr, [x1, #32]
        stp             q29, q29, [x10]
        str             wzr, [x10, #32]
        add             x1, x1, x9
1:
        mov             w11, #4
        cmp             w7, #4
        csel            w11, w7, w11, lt
        sub             w7, w7, w11
        movi            v24.4s, #0
        movi            v25.4s, #0
        movi            v26.4s, #0
        movi            v27.4s, #0
2:
        ldp             q0, q1, [x4]
        ldp             q2, q3, [x4, #32]
        smull           v16.2d, v0.2s, v28.2s
        smull2          v17.2d, v0.4s, v28.4s
        smull           v18.2d, v1.2s, v28.2s
        smull2          v19.2d, v1.4s, v28.4s
        shrn            v0.2s,  v16.2d, #9
        shrn2           v0.4s,  v17.2d, #9
        shrn            v1.2s,  v18.2d, #9
        shrn2           v1.4s,  v19.2d, #9
        smull           v16.2d, v2.2s, v28.2s
        smull2          v17.2d, v2.4s, v28.4s
        smull           v18.2d, v3.2s, v28.2s
        smull2          v19.2d, v3.4s, v28.4s
        shrn            v2.2s,  v16.2d, #9
        shrn2           v2.4s,  v17.2d, #9
        shrn            v3.2s,  v18.2d, #9
        shrn2           v3.4s,  v19.2d, #9
        uzp2            v4.8h, v0.8h, v1.8h
        uzp2            v5.8h, v2.8h, v3.8h
        and             v4.16b, v4.16b, v31.16b
        and             v5.16b, v5.16b, v31.16b
        strh            wzr, [x1]
        add             x13, x1, #2
        stp             q4, q5, [x13]
        strh            wzr, [x1, #34]
        abs             v0.4s, v0.4s
        abs             v1.4s, v1.4s
        abs             v2.4s, v2.4s
        abs             v3.4s, v3.4s
        stp             q0, q1, [x0]
        stp             q2, q3, [x0, #32]
        orr             v24.16b, v24.16b, v0.16b
        orr             v25.16b, v25.16b, v1.16b
        orr             v26.16b, v26.16b, v2.16b
        orr             v27.16b, v27.16b, v3.16b
        smax            v0.4s, v0.4s, v1.4s
        smax            v2.4s, v2.4s, v3.4s
        smax            v0.4s, v0.4s, v2.4s
        smax            v30.4s, v30.4s, v0.4s
        add             x4, x4, x5
        add             x0, x0, x3
        add             x1, x1, x9
        subs            w11, w11, #1
        b.ne            2b
        stp             q24, q25, [x2]
        stp             q26, q27, [x2, #32]
        add             x2, x2, #256
        cbnz            w7, 1b
        smaxv           s30, v30.4s
        fmov            w0, s30
        ret

30:
        add             w12, w6, #2
        mov             x13, x1
        mov             x14, x10
31:
        cmp             w12, #8
        b.lt            32f
        str             q29, [x13], #16
        str             q29, [x14], #16
        sub             w12, w12, #8
        b               31b
32:
        cbz             w12, 34f
33:
        strh            wzr, [x13], #2
        strh            wzr, [x14], #2
        subs            w12, w12, #1
        b.ne            33b
34:
        add             x1, x1, x9
        mov             w10, #0
        uxtw            x17, w6
40:
        mov             w11, #4
        cmp             w7, #4
        csel            w11, w7, w11, lt
        sub             w7, w7, w11
        mov             x13, x2
        mov             w12, w6
41:
        cmp             w12, #4
        b.lt            42f
        str             q29, [x13], #16
        sub             w12, w12, #4
        b               41b
42:
        cbz             w12, 44f
43:
        str             wzr, [x13], #4
        subs            w12, w12, #1
        b.ne            43b
44:
        strh            wzr, [x1]
        add             x13, x1, x17, lsl #1
        strh            wzr, [x13, #2]
        mov             x12, x4
        mov             x13, x0
        add             x14, x1, #2
        mov             x15, x2
        mov             w16, w6
        cmp             w16, #8
        b.lt            46f
45:
        ldp             q0, q1, [x12], #32
        smull           v16.2d, v0.2s, v28.2s
        smull2          v17.2d, v0.4s, v28.4s
        smull           v18.2d, v1.2s, v28.2s
        smull2          v19.2d, v1.4s, v28.4s
        shrn            v0.2s,  v16.2d, #9
        shrn2           v0.4s,  v17.2d, #9
        shrn            v1.2s,  v18.2d, #9
        shrn2           v1.4s,  v19.2d, #9
        uzp2            v4.8h, v0.8h, v1.8h
        and             v4.16b, v4.16b, v31.16b
        str             q4, [x14], #16
        abs             v0.4s, v0.4s
        abs             v1.4s, v1.4s
        stp             q0, q1, [x13], #32
        ldp             q2, q3, [x15]
        orr             v2.16b, v2.16b, v0.16b
        orr             v3.16b, v3.16b, v1.16b
        stp             q2, q3, [x15], #32
        smax            v0.4s, v0.4s, v1.4s
        smax            v30.4s, v30.4s, v0.4s
        sub             w16, w16, #8
        cmp             w16, #8
        b.ge            45b
46:
        cmp             w16, #4
        b.lt            47f
        ldr             q0, [x12], #16
        smull           v16.2d, v0.2s, v28.2s
        smull2          v17.2d, v0.4s, v28.4s
        shrn            v0.2s,  v16.2d, #9
        shrn2           v0.4s,  v17.2d, #9
        uzp2            v4.8h, v0.8h, v0.8h
        and             v4.16b, v4.16b, v31.16b
        str             d4, [x14], #8
        abs             v0.4s, v0.4s
        str             q0, [x13], #16
        ldr             q2, [x15]
        orr             v2.16b, v2.16b, v0.16b
        str             q2, [x15], #16
        smax            v30.4s, v30.4s, v0.4s
        sub             w16, w16, #4
47:
        cbz             w16, 49f
        fmov            s24, w10
        fmov            d25, x2
        mov             w6, #0x8000
48:
        ldrsw           x2, [x12], #4
        mul             x2, x2, x8
        asr             x2, x2, #9
        cmp             w2, #0
        csel            w10, w6, wzr, lt
        strh            w10, [x14], #2
        cneg            w2, w2, lt
        str             w2, [x13], #4
        ldr             w10, [x15]
        orr             w10, w10, w2
        str             w10, [x15], #4
        fmov            w10, s24
        cmp             w2, w10
        csel            w10, w2, w10, gt
        fmov            s24, w10
        subs            w16, w16, #1
        b.ne            48b
        mov             w6, w17
        fmov            x2, d25
49:
        add             x4, x4, x5
        add             x0, x0, x3
        add             x1, x1, x9
        subs            w11, w11, #1
        b.ne            44b
        add             x2, x2, #256
        cbnz            w7, 40b
        smaxv           s30, v30.4s
        fmov            w0, s30
        cmp             w10, w0
        csel            w0, w10, w0, gt
        ret
98:
        mov             w0, #0
        ret
endfunc

/* void ff_copy_plane_8_neon(int32_t *dst, const uint8_t *src,
 *                           ptrdiff_t src_linesize, int width, int height, int bias);
 */
function ff_copy_plane_8_neon, export=1
        cmp             w3, #0
        b.le            99f
        cmp             w4, #0
        b.le            99f
        dup             v31.4s, w5
1:
        mov             x6, x1
        mov             w7, w3
        cmp             w7, #32
        b.lt            20f
2:
        ldp             q0, q1, [x6], #32
        uxtl            v2.8h, v0.8b
        uxtl2           v3.8h, v0.16b
        uxtl            v4.8h, v1.8b
        uxtl2           v5.8h, v1.16b
        uxtl            v16.4s, v2.4h
        uxtl2           v17.4s, v2.8h
        uxtl            v18.4s, v3.4h
        uxtl2           v19.4s, v3.8h
        uxtl            v20.4s, v4.4h
        uxtl2           v21.4s, v4.8h
        uxtl            v22.4s, v5.4h
        uxtl2           v23.4s, v5.8h
        sub             v16.4s, v16.4s, v31.4s
        sub             v17.4s, v17.4s, v31.4s
        sub             v18.4s, v18.4s, v31.4s
        sub             v19.4s, v19.4s, v31.4s
        sub             v20.4s, v20.4s, v31.4s
        sub             v21.4s, v21.4s, v31.4s
        sub             v22.4s, v22.4s, v31.4s
        sub             v23.4s, v23.4s, v31.4s
        stp             q16, q17, [x0]
        stp             q18, q19, [x0, #32]
        stp             q20, q21, [x0, #64]
        stp             q22, q23, [x0, #96]
        add             x0, x0, #128
        sub             w7, w7, #32
        cmp             w7, #32
        b.ge            2b
20:
        cmp             w7, #16
        b.lt            3f
        ldr             q0, [x6], #16
        uxtl            v1.8h, v0.8b
        uxtl2           v2.8h, v0.16b
        uxtl            v3.4s, v1.4h
        uxtl2           v4.4s, v1.8h
        uxtl            v5.4s, v2.4h
        uxtl2           v6.4s, v2.8h
        sub             v3.4s, v3.4s, v31.4s
        sub             v4.4s, v4.4s, v31.4s
        sub             v5.4s, v5.4s, v31.4s
        sub             v6.4s, v6.4s, v31.4s
        stp             q3, q4, [x0]
        stp             q5, q6, [x0, #32]
        add             x0, x0, #64
        sub             w7, w7, #16
3:
        cmp             w7, #4
        b.lt            5f
4:
        ldr             s0, [x6], #4
        uxtl            v1.8h, v0.8b
        uxtl            v3.4s, v1.4h
        sub             v3.4s, v3.4s, v31.4s
        str             q3, [x0], #16
        sub             w7, w7, #4
        cmp             w7, #4
        b.ge            4b
5:
        cbz             w7, 7f
6:
        ldrb            w8, [x6], #1
        sub             w8, w8, w5
        str             w8, [x0], #4
        subs            w7, w7, #1
        b.ne            6b
7:
        add             x1, x1, x2
        subs            w4, w4, #1
        b.ne            1b
99:
        ret
endfunc

/* void ff_copy_plane_16_neon(int32_t *dst, const uint16_t *src,
 *                            ptrdiff_t src_linesize, int width, int height, int bias);
 */
function ff_copy_plane_16_neon, export=1
        cmp             w3, #0
        b.le            99f
        cmp             w4, #0
        b.le            99f
        dup             v31.4s, w5
1:
        mov             x6, x1
        mov             w7, w3
        cmp             w7, #32
        b.lt            20f
2:
        ldp             q0, q1, [x6], #32
        ldp             q2, q3, [x6], #32
        uxtl            v16.4s, v0.4h
        uxtl2           v17.4s, v0.8h
        uxtl            v18.4s, v1.4h
        uxtl2           v19.4s, v1.8h
        uxtl            v20.4s, v2.4h
        uxtl2           v21.4s, v2.8h
        uxtl            v22.4s, v3.4h
        uxtl2           v23.4s, v3.8h
        sub             v16.4s, v16.4s, v31.4s
        sub             v17.4s, v17.4s, v31.4s
        sub             v18.4s, v18.4s, v31.4s
        sub             v19.4s, v19.4s, v31.4s
        sub             v20.4s, v20.4s, v31.4s
        sub             v21.4s, v21.4s, v31.4s
        sub             v22.4s, v22.4s, v31.4s
        sub             v23.4s, v23.4s, v31.4s
        stp             q16, q17, [x0]
        stp             q18, q19, [x0, #32]
        stp             q20, q21, [x0, #64]
        stp             q22, q23, [x0, #96]
        add             x0, x0, #128
        sub             w7, w7, #32
        cmp             w7, #32
        b.ge            2b
20:
        cmp             w7, #16
        b.lt            3f
        ldp             q0, q1, [x6], #32
        uxtl            v2.4s, v0.4h
        uxtl2           v3.4s, v0.8h
        uxtl            v4.4s, v1.4h
        uxtl2           v5.4s, v1.8h
        sub             v2.4s, v2.4s, v31.4s
        sub             v3.4s, v3.4s, v31.4s
        sub             v4.4s, v4.4s, v31.4s
        sub             v5.4s, v5.4s, v31.4s
        stp             q2, q3, [x0]
        stp             q4, q5, [x0, #32]
        add             x0, x0, #64
        sub             w7, w7, #16
3:
        cmp             w7, #4
        b.lt            5f
4:
        ldr             d0, [x6], #8
        uxtl            v2.4s, v0.4h
        sub             v2.4s, v2.4s, v31.4s
        str             q2, [x0], #16
        sub             w7, w7, #4
        cmp             w7, #4
        b.ge            4b
5:
        cbz             w7, 7f
6:
        ldrh            w8, [x6], #2
        sub             w8, w8, w5
        str             w8, [x0], #4
        subs            w7, w7, #1
        b.ne            6b
7:
        add             x1, x1, x2
        subs            w4, w4, #1
        b.ne            1b
99:
        ret
endfunc
