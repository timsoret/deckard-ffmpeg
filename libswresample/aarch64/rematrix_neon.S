/*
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

/*
 * void ff_mix_1_1_a_float_neon(void *out, const void *in,
 *                              const void *coeffp, int index, int len)
 */
function ff_mix_1_1_a_float_neon, export=1
        subs            w4, w4, #16
        b.lt            2f
        ldr             s7, [x2, w3, sxtw #2]
        dup             v7.4s, v7.s[0]
        subs            w4, w4, #16
        b.lt            15f
1:
        ldp             q0, q1, [x1]
        ldp             q2, q3, [x1, #32]
        ldp             q4, q5, [x1, #64]
        ldp             q6, q16, [x1, #96]
        add             x1, x1, #128
        fmul            v0.4s,  v0.4s,  v7.4s
        fmul            v1.4s,  v1.4s,  v7.4s
        fmul            v2.4s,  v2.4s,  v7.4s
        fmul            v3.4s,  v3.4s,  v7.4s
        fmul            v4.4s,  v4.4s,  v7.4s
        fmul            v5.4s,  v5.4s,  v7.4s
        fmul            v6.4s,  v6.4s,  v7.4s
        fmul            v16.4s, v16.4s, v7.4s
        stp             q0, q1, [x0]
        stp             q2, q3, [x0, #32]
        stp             q4, q5, [x0, #64]
        stp             q6, q16, [x0, #96]
        add             x0, x0, #128
        subs            w4, w4, #32
        b.ge            1b
15:
        adds            w4, w4, #16
        b.lt            2f
        ldp             q0, q1, [x1]
        ldp             q2, q3, [x1, #32]
        fmul            v0.4s, v0.4s, v7.4s
        fmul            v1.4s, v1.4s, v7.4s
        fmul            v2.4s, v2.4s, v7.4s
        fmul            v3.4s, v3.4s, v7.4s
        stp             q0, q1, [x0]
        stp             q2, q3, [x0, #32]
2:
        ret
endfunc

/*
 * void ff_mix_2_1_a_float_neon(void *out, const void *in1, const void *in2,
 *                              const void *coeffp, int index1, int index2, int len)
 */
function ff_mix_2_1_a_float_neon, export=1
        subs            w6, w6, #16
        b.lt            2f
        ldr             s6, [x3, w4, sxtw #2]
        ldr             s7, [x3, w5, sxtw #2]
        dup             v6.4s, v6.s[0]
        dup             v7.4s, v7.s[0]
        subs            w6, w6, #16
        b.lt            15f
1:
        ldp             q0,  q1,  [x1]
        ldp             q2,  q3,  [x2]
        ldp             q16, q17, [x1, #32]
        ldp             q18, q19, [x2, #32]
        fmul            v0.4s,  v0.4s,  v6.4s
        fmul            v1.4s,  v1.4s,  v6.4s
        fmul            v16.4s, v16.4s, v6.4s
        fmul            v17.4s, v17.4s, v6.4s
        ldp             q4,  q5,  [x1, #64]
        ldp             q20, q21, [x2, #64]
        ldp             q22, q23, [x1, #96]
        ldp             q24, q25, [x2, #96]
        add             x1, x1, #128
        add             x2, x2, #128
        fmla            v0.4s,  v2.4s,  v7.4s
        fmla            v1.4s,  v3.4s,  v7.4s
        fmla            v16.4s, v18.4s, v7.4s
        fmla            v17.4s, v19.4s, v7.4s
        fmul            v4.4s,  v4.4s,  v6.4s
        fmul            v5.4s,  v5.4s,  v6.4s
        fmul            v22.4s, v22.4s, v6.4s
        fmul            v23.4s, v23.4s, v6.4s
        fmla            v4.4s,  v20.4s, v7.4s
        fmla            v5.4s,  v21.4s, v7.4s
        fmla            v22.4s, v24.4s, v7.4s
        fmla            v23.4s, v25.4s, v7.4s
        stp             q0,  q1,  [x0]
        stp             q16, q17, [x0, #32]
        stp             q4,  q5,  [x0, #64]
        stp             q22, q23, [x0, #96]
        add             x0, x0, #128
        subs            w6, w6, #32
        b.ge            1b
15:
        adds            w6, w6, #16
        b.lt            2f
        ldp             q0,  q1,  [x1]
        ldp             q2,  q3,  [x2]
        ldp             q16, q17, [x1, #32]
        ldp             q18, q19, [x2, #32]
        fmul            v0.4s,  v0.4s,  v6.4s
        fmul            v1.4s,  v1.4s,  v6.4s
        fmul            v16.4s, v16.4s, v6.4s
        fmul            v17.4s, v17.4s, v6.4s
        fmla            v0.4s,  v2.4s,  v7.4s
        fmla            v1.4s,  v3.4s,  v7.4s
        fmla            v16.4s, v18.4s, v7.4s
        fmla            v17.4s, v19.4s, v7.4s
        stp             q0,  q1,  [x0]
        stp             q16, q17, [x0, #32]
2:
        ret
endfunc

/*
 * void ff_mix_1_1_a_int16_neon(void *out, const void *in,
 *                              const void *coeffp, int index, int len)
 * Fast path: sqrdmulh (1 insn / 8 samples) when coeff fits in int16_t.
 * General path: exact int32_t multiply + sqrshrn #15.
 */
function ff_mix_1_1_a_int16_neon, export=1
        subs            w4, w4, #16
        b.lt            9f
        ldr             w5, [x2, w3, sxtw #2]
        sxth            w6, w5
        cmp             w5, w6
        b.ne            2f
        dup             v7.8h, w5
1:
        ldp             q0, q1, [x1], #32
        sqrdmulh        v0.8h, v0.8h, v7.h[0]
        sqrdmulh        v1.8h, v1.8h, v7.h[0]
        stp             q0, q1, [x0], #32
        subs            w4, w4, #16
        b.ge            1b
        ret
2:
        ins             v7.s[0], w5
3:
        ldp             q0, q1, [x1], #32
        sxtl            v2.4s,  v0.4h
        sxtl2           v3.4s,  v0.8h
        sxtl            v4.4s,  v1.4h
        sxtl2           v5.4s,  v1.8h
        mul             v2.4s,  v2.4s, v7.s[0]
        mul             v3.4s,  v3.4s, v7.s[0]
        mul             v4.4s,  v4.4s, v7.s[0]
        mul             v5.4s,  v5.4s, v7.s[0]
        sqrshrn         v0.4h,  v2.4s, #15
        sqrshrn2        v0.8h,  v3.4s, #15
        sqrshrn         v1.4h,  v4.4s, #15
        sqrshrn2        v1.8h,  v5.4s, #15
        stp             q0, q1, [x0], #32
        subs            w4, w4, #16
        b.ge            3b
9:
        ret
endfunc

/*
 * void ff_mix_2_1_a_int16_neon(void *out, const void *in1, const void *in2,
 *                              const void *coeffp, int index1, int index2, int len)
 * Fast path: smull/smlal (zero sxtl) when both coeffs fit in int16_t.
 * General path: exact int32_t multiply + sqrshrn #15.
 */
function ff_mix_2_1_a_int16_neon, export=1
        subs            w6, w6, #16
        b.lt            9f
        ldr             w7, [x3, w4, sxtw #2]
        ldr             w8, [x3, w5, sxtw #2]
        sxth            w9, w7
        sxth            w10, w8
        eor             w9, w9, w7
        eor             w10, w10, w8
        orr             w9, w9, w10
        cbnz            w9, 2f
        ins             v7.h[0], w7
        ins             v7.h[1], w8
1:
        ldp             q0, q1, [x1], #32
        ldp             q16, q17, [x2], #32
        smull           v2.4s,  v0.4h,  v7.h[0]
        smull2          v3.4s,  v0.8h,  v7.h[0]
        smull           v4.4s,  v1.4h,  v7.h[0]
        smull2          v5.4s,  v1.8h,  v7.h[0]
        smlal           v2.4s,  v16.4h, v7.h[1]
        smlal2          v3.4s,  v16.8h, v7.h[1]
        smlal           v4.4s,  v17.4h, v7.h[1]
        smlal2          v5.4s,  v17.8h, v7.h[1]
        sqrshrn         v0.4h,  v2.4s,  #15
        sqrshrn2        v0.8h,  v3.4s,  #15
        sqrshrn         v1.4h,  v4.4s,  #15
        sqrshrn2        v1.8h,  v5.4s,  #15
        stp             q0, q1, [x0], #32
        subs            w6, w6, #16
        b.ge            1b
        ret
2:
        ins             v6.s[0], w7
        ins             v7.s[0], w8
3:
        ldp             q0, q1, [x1], #32
        ldp             q16, q17, [x2], #32
        sxtl            v2.4s,  v0.4h
        sxtl2           v3.4s,  v0.8h
        sxtl            v4.4s,  v1.4h
        sxtl2           v5.4s,  v1.8h
        mul             v2.4s,  v2.4s, v6.s[0]
        mul             v3.4s,  v3.4s, v6.s[0]
        mul             v4.4s,  v4.4s, v6.s[0]
        mul             v5.4s,  v5.4s, v6.s[0]
        sxtl            v18.4s, v16.4h
        sxtl2           v19.4s, v16.8h
        sxtl            v20.4s, v17.4h
        sxtl2           v21.4s, v17.8h
        mla             v2.4s,  v18.4s, v7.s[0]
        mla             v3.4s,  v19.4s, v7.s[0]
        mla             v4.4s,  v20.4s, v7.s[0]
        mla             v5.4s,  v21.4s, v7.s[0]
        sqrshrn         v0.4h,  v2.4s, #15
        sqrshrn2        v0.8h,  v3.4s, #15
        sqrshrn         v1.4h,  v4.4s, #15
        sqrshrn2        v1.8h,  v5.4s, #15
        stp             q0, q1, [x0], #32
        subs            w6, w6, #16
        b.ge            3b
9:
        ret
endfunc

/*
 * Load 6-channel / 8-channel 32-bit float coeffs into v16, v17.
 */
.macro load_mix6_coeffs_f
        ldr             w12, [x2, #0]
        ldr             w13, [x2, #8]
        ldr             w14, [x2, #12]
        ldr             w15, [x2, #16]
        ins             v16.s[0], w12
        ins             v16.s[1], w13
        ins             v16.s[2], w14
        ins             v16.s[3], w15
        ldr             w12, [x2, #28]
        ldr             w13, [x2, #44]
        ins             v17.s[0], w12
        ins             v17.s[1], w13
.endm

.macro load_mix8_coeffs_f
        ldr             w12, [x2, #0]
        ldr             w13, [x2, #8]
        ldr             w14, [x2, #12]
        ldr             w15, [x2, #16]
        ins             v16.s[0], w12
        ins             v16.s[1], w13
        ins             v16.s[2], w14
        ins             v16.s[3], w15
        ldr             w12, [x2, #36]
        ldr             w13, [x2, #52]
        ldr             w16, [x2, #24]
        ldr             w17, [x2, #60]
        ins             v17.s[0], w12
        ins             v17.s[1], w13
        ins             v17.s[2], w16
        ins             v17.s[3], w17
.endm

/*
 * void ff_mix6to2_float_neon(uint8_t *const *out, const uint8_t *const *in,
 *                            const void *coeffp, int len)
 */
function ff_mix6to2_float_neon, export=1
        cmp             w3, #0
        b.le            9f
        load_mix6_coeffs_f                          // w14 holds raw bits of c3 (LFE)
        ldp             x4, x5, [x1, #0]            // in[0]=FL, in[1]=FR
        ldp             x6, x7, [x1, #16]           // in[2]=FC, in[3]=LFE
        ldp             x8, x9, [x1, #32]           // in[4]=BL, in[5]=BR
        ldp             x0, x1, [x0]                // out[0]=L, out[1]=R

        subs            w3, w3, #8
        b.lt            2f
        cbnz            w14, 15f                    // if LFE != 0, include in[3]
1:
        ldp             q0, q1, [x6], #32           // in[2]
        ldp             q4, q5, [x4], #32           // in[0]
        ldp             q6, q7, [x8], #32           // in[4]
        fmul            v0.4s, v0.4s, v16.s[1]
        fmul            v1.4s, v1.4s, v16.s[1]
        ldp             q20, q21, [x5], #32         // in[1]
        ldp             q22, q23, [x9], #32         // in[5]
        mov             v18.16b, v0.16b
        mov             v19.16b, v1.16b
        fmla            v18.4s, v4.4s,  v16.s[0]
        fmla            v19.4s, v5.4s,  v16.s[0]
        fmla            v0.4s,  v20.4s, v17.s[0]
        fmla            v1.4s,  v21.4s, v17.s[0]
        fmla            v18.4s, v6.4s,  v16.s[3]
        fmla            v19.4s, v7.4s,  v16.s[3]
        fmla            v0.4s,  v22.4s, v17.s[1]
        fmla            v1.4s,  v23.4s, v17.s[1]
        stp             q18, q19, [x0], #32
        stp             q0,  q1,  [x1], #32
        add             x7, x7, #32
        subs            w3, w3, #8
        b.ge            1b
        b               2f
15:
        ldp             q0, q1, [x6], #32           // in[2]
        ldp             q2, q3, [x7], #32           // in[3]
        fmul            v0.4s, v0.4s, v16.s[1]
        fmul            v1.4s, v1.4s, v16.s[1]
        ldp             q4, q5, [x4], #32           // in[0]
        ldp             q6, q7, [x8], #32           // in[4]
        fmla            v0.4s, v2.4s, v16.s[2]
        fmla            v1.4s, v3.4s, v16.s[2]
        ldp             q20, q21, [x5], #32         // in[1]
        ldp             q22, q23, [x9], #32         // in[5]
        mov             v18.16b, v0.16b
        mov             v19.16b, v1.16b
        fmla            v18.4s, v4.4s,  v16.s[0]
        fmla            v19.4s, v5.4s,  v16.s[0]
        fmla            v0.4s,  v20.4s, v17.s[0]
        fmla            v1.4s,  v21.4s, v17.s[0]
        fmla            v18.4s, v6.4s,  v16.s[3]
        fmla            v19.4s, v7.4s,  v16.s[3]
        fmla            v0.4s,  v22.4s, v17.s[1]
        fmla            v1.4s,  v23.4s, v17.s[1]
        stp             q18, q19, [x0], #32
        stp             q0,  q1,  [x1], #32
        subs            w3, w3, #8
        b.ge            15b
2:
        adds            w3, w3, #8
        b.eq            9f
        cmp             w3, #4
        b.lt            3f
        ldr             q0,  [x6], #16
        ldr             q2,  [x7], #16
        ldr             q4,  [x4], #16
        ldr             q6,  [x8], #16
        ldr             q20, [x5], #16
        ldr             q22, [x9], #16
        fmul            v0.4s,  v0.4s,  v16.s[1]
        fmla            v0.4s,  v2.4s,  v16.s[2]
        mov             v18.16b, v0.16b
        fmla            v18.4s, v4.4s,  v16.s[0]
        fmla            v18.4s, v6.4s,  v16.s[3]
        fmla            v0.4s,  v20.4s, v17.s[0]
        fmla            v0.4s,  v22.4s, v17.s[1]
        str             q18, [x0], #16
        str             q0,  [x1], #16
        subs            w3, w3, #4
        b.eq            9f
3:
        ldr             s0,  [x6], #4
        ldr             s2,  [x7], #4
        ldr             s4,  [x4], #4
        ldr             s6,  [x8], #4
        ldr             s20, [x5], #4
        ldr             s22, [x9], #4
        fmul            s0,  s0,  v16.s[1]
        fmla            s0,  s2,  v16.s[2]
        fmov            s18, s0
        fmla            s18, s4,  v16.s[0]
        fmla            s18, s6,  v16.s[3]
        fmla            s0,  s20, v17.s[0]
        fmla            s0,  s22, v17.s[1]
        str             s18, [x0], #4
        str             s0,  [x1], #4
        subs            w3, w3, #1
        b.ne            3b
9:
        ret
endfunc

/*
 * void ff_mix8to2_float_neon(uint8_t *const *out, const uint8_t *const *in,
 *                            const void *coeffp, int len)
 */
function ff_mix8to2_float_neon, export=1
        cmp             w3, #0
        b.le            9f
        load_mix8_coeffs_f                          // w14 holds raw bits of c3 (LFE)
        ldp             x4,  x5,  [x1, #0]          // in[0]=FL, in[1]=FR
        ldp             x6,  x7,  [x1, #16]         // in[2]=FC, in[3]=LFE
        ldp             x8,  x9,  [x1, #32]         // in[4]=BL, in[5]=BR
        ldp             x10, x11, [x1, #48]         // in[6]=SL, in[7]=SR
        ldp             x0,  x1,  [x0]              // out[0]=L, out[1]=R

        subs            w3, w3, #8
        b.lt            2f
        cbnz            w14, 15f
1:
        ldp             q0,  q1,  [x6],  #32        // in[2]
        ldp             q4,  q5,  [x4],  #32        // in[0]
        ldp             q6,  q7,  [x8],  #32        // in[4]
        fmul            v0.4s, v0.4s, v16.s[1]
        fmul            v1.4s, v1.4s, v16.s[1]
        ldp             q20, q21, [x5],  #32        // in[1]
        ldp             q22, q23, [x9],  #32        // in[5]
        mov             v18.16b, v0.16b
        mov             v19.16b, v1.16b
        fmla            v18.4s, v4.4s,  v16.s[0]
        fmla            v19.4s, v5.4s,  v16.s[0]
        fmla            v0.4s,  v20.4s, v17.s[0]
        fmla            v1.4s,  v21.4s, v17.s[0]
        ldp             q24, q25, [x10], #32        // in[6]
        ldp             q26, q27, [x11], #32        // in[7]
        fmla            v18.4s, v6.4s,  v16.s[3]
        fmla            v19.4s, v7.4s,  v16.s[3]
        fmla            v0.4s,  v22.4s, v17.s[1]
        fmla            v1.4s,  v23.4s, v17.s[1]
        fmla            v18.4s, v24.4s, v17.s[2]
        fmla            v19.4s, v25.4s, v17.s[2]
        fmla            v0.4s,  v26.4s, v17.s[3]
        fmla            v1.4s,  v27.4s, v17.s[3]
        stp             q18, q19, [x0], #32
        stp             q0,  q1,  [x1], #32
        add             x7, x7, #32
        subs            w3, w3, #8
        b.ge            1b
        b               2f
15:
        ldp             q0,  q1,  [x6],  #32        // in[2]
        ldp             q2,  q3,  [x7],  #32        // in[3]
        fmul            v0.4s, v0.4s, v16.s[1]
        fmul            v1.4s, v1.4s, v16.s[1]
        ldp             q4,  q5,  [x4],  #32        // in[0]
        ldp             q6,  q7,  [x8],  #32        // in[4]
        fmla            v0.4s, v2.4s, v16.s[2]
        fmla            v1.4s, v3.4s, v16.s[2]
        ldp             q20, q21, [x5],  #32        // in[1]
        ldp             q22, q23, [x9],  #32        // in[5]
        mov             v18.16b, v0.16b
        mov             v19.16b, v1.16b
        fmla            v18.4s, v4.4s,  v16.s[0]
        fmla            v19.4s, v5.4s,  v16.s[0]
        fmla            v0.4s,  v20.4s, v17.s[0]
        fmla            v1.4s,  v21.4s, v17.s[0]
        ldp             q24, q25, [x10], #32        // in[6]
        ldp             q26, q27, [x11], #32        // in[7]
        fmla            v18.4s, v6.4s,  v16.s[3]
        fmla            v19.4s, v7.4s,  v16.s[3]
        fmla            v0.4s,  v22.4s, v17.s[1]
        fmla            v1.4s,  v23.4s, v17.s[1]
        fmla            v18.4s, v24.4s, v17.s[2]
        fmla            v19.4s, v25.4s, v17.s[2]
        fmla            v0.4s,  v26.4s, v17.s[3]
        fmla            v1.4s,  v27.4s, v17.s[3]
        stp             q18, q19, [x0], #32
        stp             q0,  q1,  [x1], #32
        subs            w3, w3, #8
        b.ge            15b
2:
        adds            w3, w3, #8
        b.eq            9f
        cmp             w3, #4
        b.lt            3f
        ldr             q0,  [x6],  #16
        ldr             q2,  [x7],  #16
        ldr             q4,  [x4],  #16
        ldr             q6,  [x8],  #16
        ldr             q20, [x5],  #16
        ldr             q22, [x9],  #16
        ldr             q24, [x10], #16
        ldr             q26, [x11], #16
        fmul            v0.4s,  v0.4s,  v16.s[1]
        fmla            v0.4s,  v2.4s,  v16.s[2]
        mov             v18.16b, v0.16b
        fmla            v18.4s, v4.4s,  v16.s[0]
        fmla            v18.4s, v6.4s,  v16.s[3]
        fmla            v18.4s, v24.4s, v17.s[2]
        fmla            v0.4s,  v20.4s, v17.s[0]
        fmla            v0.4s,  v22.4s, v17.s[1]
        fmla            v0.4s,  v26.4s, v17.s[3]
        str             q18, [x0], #16
        str             q0,  [x1], #16
        subs            w3, w3, #4
        b.eq            9f
3:
        ldr             s0,  [x6],  #4
        ldr             s2,  [x7],  #4
        ldr             s4,  [x4],  #4
        ldr             s6,  [x8],  #4
        ldr             s20, [x5],  #4
        ldr             s22, [x9],  #4
        ldr             s24, [x10], #4
        ldr             s26, [x11], #4
        fmul            s0,  s0,  v16.s[1]
        fmla            s0,  s2,  v16.s[2]
        fmov            s18, s0
        fmla            s18, s4,  v16.s[0]
        fmla            s18, s6,  v16.s[3]
        fmla            s18, s24, v17.s[2]
        fmla            s0,  s20, v17.s[0]
        fmla            s0,  s22, v17.s[1]
        fmla            s0,  s26, v17.s[3]
        str             s18, [x0], #4
        str             s0,  [x1], #4
        subs            w3, w3, #1
        b.ne            3b
9:
        ret
endfunc

/*
 * S16P 6->2 and 8->2 rematrix kernels (exact int32_t coeffs from native_matrix).
 * Fast path: smull/smlal (zero sxtl, 16 samples/iter, LFE skipped if c3 == 0)
 *            when all 6/8 coefficients fit in int16_t (v7.h[0..7]).
 * General path: exact 32-bit sxtl + mul/mla (for coeffs > 32767 such as 32768).
 */
.macro check_i16 reg, acc
        sxth            w16, \reg
        eor             w16, w16, \reg
        orr             \acc, \acc, w16
.endm

.macro mix6to2_s16_func name, shift_op
function ff_\name\()_neon, export=1
        cmp             w3, #0
        b.le            9f
        ldr             w12, [x2, #0]               // c0
        ldr             w13, [x2, #8]               // c2
        ldr             w14, [x2, #12]              // c3 (LFE)
        ldr             w15, [x2, #16]              // c4
        ins             v16.s[0], w12
        ins             v16.s[1], w13
        ins             v16.s[2], w14
        ins             v16.s[3], w15
        ins             v7.h[0], w12
        ins             v7.h[1], w13
        ins             v7.h[2], w14
        ins             v7.h[3], w15
        sxth            w17, w12
        eor             w17, w17, w12
        check_i16       w13, w17
        check_i16       w14, w17
        check_i16       w15, w17
        ldr             w12, [x2, #28]              // c1
        ldr             w13, [x2, #44]              // c5
        ins             v17.s[0], w12
        ins             v17.s[1], w13
        ins             v7.h[4], w12
        ins             v7.h[5], w13
        check_i16       w12, w17
        check_i16       w13, w17

        ldp             x4, x5, [x1, #0]            // in[0]=FL, in[1]=FR
        ldp             x6, x7, [x1, #16]           // in[2]=FC, in[3]=LFE
        ldp             x8, x9, [x1, #32]           // in[4]=BL, in[5]=BR
        ldp             x0, x1, [x0]                // out[0]=L, out[1]=R

        cbnz            w17, 10f                    // fallback to 32-bit if any coeff > 32767

        /* Fast smull/smlal path (16 samples/iter) */
        subs            w3, w3, #16
        b.lt            18f
        cbnz            w14, 12f
11:     /* 16 samples/iter, LFE == 0 */
        ldp             q0,  q1,  [x6], #32         // in[2]
        ldp             q4,  q5,  [x4], #32         // in[0]
        smull           v2.4s,  v0.4h, v7.h[1]
        smull2          v3.4s,  v0.8h, v7.h[1]
        smull           v20.4s, v1.4h, v7.h[1]
        smull2          v21.4s, v1.8h, v7.h[1]
        ldp             q6,  q22, [x8], #32         // in[4]
        ldp             q24, q25, [x5], #32         // in[1]
        ldp             q26, q27, [x9], #32         // in[5]
        mov             v18.16b, v2.16b
        mov             v19.16b, v3.16b
        mov             v28.16b, v20.16b
        mov             v29.16b, v21.16b
        smlal           v18.4s, v4.4h,  v7.h[0]
        smlal2          v19.4s, v4.8h,  v7.h[0]
        smlal           v28.4s, v5.4h,  v7.h[0]
        smlal2          v29.4s, v5.8h,  v7.h[0]
        smlal           v18.4s, v6.4h,  v7.h[3]
        smlal2          v19.4s, v6.8h,  v7.h[3]
        smlal           v28.4s, v22.4h, v7.h[3]
        smlal2          v29.4s, v22.8h, v7.h[3]
        smlal           v2.4s,  v24.4h, v7.h[4]
        smlal2          v3.4s,  v24.8h, v7.h[4]
        smlal           v20.4s, v25.4h, v7.h[4]
        smlal2          v21.4s, v25.8h, v7.h[4]
        smlal           v2.4s,  v26.4h, v7.h[5]
        smlal2          v3.4s,  v26.8h, v7.h[5]
        smlal           v20.4s, v27.4h, v7.h[5]
        smlal2          v21.4s, v27.8h, v7.h[5]
        \shift_op       v18.4h, v18.4s, #15
        \shift_op\()2   v18.8h, v19.4s, #15
        \shift_op       v19.4h, v28.4s, #15
        \shift_op\()2   v19.8h, v29.4s, #15
        \shift_op       v2.4h,  v2.4s,  #15
        \shift_op\()2   v2.8h,  v3.4s,  #15
        \shift_op       v3.4h,  v20.4s, #15
        \shift_op\()2   v3.8h,  v21.4s, #15
        stp             q18, q19, [x0], #32
        stp             q2,  q3,  [x1], #32
        add             x7, x7, #32
        subs            w3, w3, #16
        b.ge            11b
        b               18f
12:     /* 16 samples/iter, LFE != 0 */
        ldp             q0,  q1,  [x6], #32         // in[2]
        ldp             q4,  q5,  [x7], #32         // in[3]
        smull           v2.4s,  v0.4h, v7.h[1]
        smull2          v3.4s,  v0.8h, v7.h[1]
        smull           v20.4s, v1.4h, v7.h[1]
        smull2          v21.4s, v1.8h, v7.h[1]
        smlal           v2.4s,  v4.4h, v7.h[2]
        smlal2          v3.4s,  v4.8h, v7.h[2]
        smlal           v20.4s, v5.4h, v7.h[2]
        smlal2          v21.4s, v5.8h, v7.h[2]
        ldp             q4,  q5,  [x4], #32         // in[0]
        ldp             q6,  q22, [x8], #32         // in[4]
        ldp             q24, q25, [x5], #32         // in[1]
        ldp             q26, q27, [x9], #32         // in[5]
        mov             v18.16b, v2.16b
        mov             v19.16b, v3.16b
        mov             v28.16b, v20.16b
        mov             v29.16b, v21.16b
        smlal           v18.4s, v4.4h,  v7.h[0]
        smlal2          v19.4s, v4.8h,  v7.h[0]
        smlal           v28.4s, v5.4h,  v7.h[0]
        smlal2          v29.4s, v5.8h,  v7.h[0]
        smlal           v18.4s, v6.4h,  v7.h[3]
        smlal2          v19.4s, v6.8h,  v7.h[3]
        smlal           v28.4s, v22.4h, v7.h[3]
        smlal2          v29.4s, v22.8h, v7.h[3]
        smlal           v2.4s,  v24.4h, v7.h[4]
        smlal2          v3.4s,  v24.8h, v7.h[4]
        smlal           v20.4s, v25.4h, v7.h[4]
        smlal2          v21.4s, v25.8h, v7.h[4]
        smlal           v2.4s,  v26.4h, v7.h[5]
        smlal2          v3.4s,  v26.8h, v7.h[5]
        smlal           v20.4s, v27.4h, v7.h[5]
        smlal2          v21.4s, v27.8h, v7.h[5]
        \shift_op       v18.4h, v18.4s, #15
        \shift_op\()2   v18.8h, v19.4s, #15
        \shift_op       v19.4h, v28.4s, #15
        \shift_op\()2   v19.8h, v29.4s, #15
        \shift_op       v2.4h,  v2.4s,  #15
        \shift_op\()2   v2.8h,  v3.4s,  #15
        \shift_op       v3.4h,  v20.4s, #15
        \shift_op\()2   v3.8h,  v21.4s, #15
        stp             q18, q19, [x0], #32
        stp             q2,  q3,  [x1], #32
        subs            w3, w3, #16
        b.ge            12b
18:
        adds            w3, w3, #16
        b.eq            9f

10:     /* General exact 32-bit coeff loop (8 samples/iter) */
        subs            w3, w3, #8
        b.lt            2f
1:
        ldr             q0, [x6], #16               // in[2]
        ldr             q1, [x7], #16               // in[3]
        sxtl            v2.4s, v0.4h
        sxtl2           v3.4s, v0.8h
        sxtl            v4.4s, v1.4h
        sxtl2           v5.4s, v1.8h
        mul             v2.4s, v2.4s, v16.s[1]
        mul             v3.4s, v3.4s, v16.s[1]
        ldr             q0, [x4], #16               // in[0]
        ldr             q1, [x8], #16               // in[4]
        mla             v2.4s, v4.4s, v16.s[2]
        mla             v3.4s, v5.4s, v16.s[2]
        ldr             q6, [x5], #16               // in[1]
        ldr             q7, [x9], #16               // in[5]
        mov             v18.16b, v2.16b
        mov             v19.16b, v3.16b
        sxtl            v4.4s, v0.4h
        sxtl2           v5.4s, v0.8h
        mla             v18.4s, v4.4s, v16.s[0]
        mla             v19.4s, v5.4s, v16.s[0]
        sxtl            v4.4s, v1.4h
        sxtl2           v5.4s, v1.8h
        mla             v18.4s, v4.4s, v16.s[3]
        mla             v19.4s, v5.4s, v16.s[3]
        sxtl            v4.4s, v6.4h
        sxtl2           v5.4s, v6.8h
        mla             v2.4s, v4.4s, v17.s[0]
        mla             v3.4s, v5.4s, v17.s[0]
        sxtl            v4.4s, v7.4h
        sxtl2           v5.4s, v7.8h
        mla             v2.4s, v4.4s, v17.s[1]
        mla             v3.4s, v5.4s, v17.s[1]
        \shift_op       v18.4h, v18.4s, #15
        \shift_op\()2   v18.8h, v19.4s, #15
        \shift_op       v2.4h,  v2.4s,  #15
        \shift_op\()2   v2.8h,  v3.4s,  #15
        str             q18, [x0], #16
        str             q2,  [x1], #16
        subs            w3, w3, #8
        b.ge            1b
2:
        adds            w3, w3, #8
        b.eq            9f
        cmp             w3, #4
        b.lt            3f
        ldr             d0, [x6], #8
        ldr             d1, [x7], #8
        ldr             d4, [x4], #8
        ldr             d5, [x8], #8
        ldr             d6, [x5], #8
        ldr             d7, [x9], #8
        sxtl            v2.4s, v0.4h
        sxtl            v3.4s, v1.4h
        mul             v2.4s, v2.4s, v16.s[1]
        mla             v2.4s, v3.4s, v16.s[2]
        mov             v18.16b, v2.16b
        sxtl            v4.4s, v4.4h
        sxtl            v5.4s, v5.4h
        mla             v18.4s, v4.4s, v16.s[0]
        mla             v18.4s, v5.4s, v16.s[3]
        sxtl            v6.4s, v6.4h
        sxtl            v7.4s, v7.4h
        mla             v2.4s, v6.4s, v17.s[0]
        mla             v2.4s, v7.4s, v17.s[1]
        \shift_op       v18.4h, v18.4s, #15
        \shift_op       v2.4h,  v2.4s,  #15
        str             d18, [x0], #8
        str             d2,  [x1], #8
        subs            w3, w3, #4
        b.eq            9f
3:
        ldr             h0, [x6], #2
        ldr             h1, [x7], #2
        ldr             h4, [x4], #2
        ldr             h5, [x8], #2
        ldr             h6, [x5], #2
        ldr             h7, [x9], #2
        sxtl            v2.4s, v0.4h
        sxtl            v3.4s, v1.4h
        mul             v2.4s, v2.4s, v16.s[1]
        mla             v2.4s, v3.4s, v16.s[2]
        mov             v18.16b, v2.16b
        sxtl            v4.4s, v4.4h
        sxtl            v5.4s, v5.4h
        mla             v18.4s, v4.4s, v16.s[0]
        mla             v18.4s, v5.4s, v16.s[3]
        sxtl            v6.4s, v6.4h
        sxtl            v7.4s, v7.4h
        mla             v2.4s, v6.4s, v17.s[0]
        mla             v2.4s, v7.4s, v17.s[1]
        \shift_op       v18.4h, v18.4s, #15
        \shift_op       v2.4h,  v2.4s,  #15
        str             h18, [x0], #2
        str             h2,  [x1], #2
        subs            w3, w3, #1
        b.ne            3b
9:
        ret
endfunc
.endm

.macro mix8to2_s16_func name, shift_op
function ff_\name\()_neon, export=1
        cmp             w3, #0
        b.le            9f
        ldr             w12, [x2, #0]               // c0
        ldr             w13, [x2, #8]               // c2
        ldr             w14, [x2, #12]              // c3 (LFE)
        ldr             w15, [x2, #16]              // c4
        ins             v16.s[0], w12
        ins             v16.s[1], w13
        ins             v16.s[2], w14
        ins             v16.s[3], w15
        ins             v7.h[0], w12
        ins             v7.h[1], w13
        ins             v7.h[2], w14
        ins             v7.h[3], w15
        sxth            w17, w12
        eor             w17, w17, w12
        check_i16       w13, w17
        check_i16       w14, w17
        check_i16       w15, w17
        ldr             w12, [x2, #36]              // c1
        ldr             w13, [x2, #52]              // c5
        ldr             w15, [x2, #24]              // c6
        ins             v17.s[0], w12
        ins             v17.s[1], w13
        ins             v17.s[2], w15
        ins             v7.h[4], w12
        ins             v7.h[5], w13
        ins             v7.h[6], w15
        check_i16       w12, w17
        check_i16       w13, w17
        check_i16       w15, w17
        ldr             w12, [x2, #60]              // c7
        ins             v17.s[3], w12
        ins             v7.h[7], w12
        check_i16       w12, w17

        ldp             x4,  x5,  [x1, #0]          // in[0]=FL, in[1]=FR
        ldp             x6,  x7,  [x1, #16]         // in[2]=FC, in[3]=LFE
        ldp             x8,  x9,  [x1, #32]         // in[4]=BL, in[5]=BR
        ldp             x10, x11, [x1, #48]         // in[6]=SL, in[7]=SR
        ldp             x0,  x1,  [x0]              // out[0]=L, out[1]=R

        cbnz            w17, 10f

        /* Fast smull/smlal path (16 samples/iter) */
        subs            w3, w3, #16
        b.lt            18f
        cbnz            w14, 12f
11:     /* 16 samples/iter, LFE == 0 */
        ldp             q0,  q1,  [x6],  #32        // in[2]
        ldp             q4,  q5,  [x4],  #32        // in[0]
        smull           v2.4s,  v0.4h, v7.h[1]
        smull2          v3.4s,  v0.8h, v7.h[1]
        smull           v20.4s, v1.4h, v7.h[1]
        smull2          v21.4s, v1.8h, v7.h[1]
        ldp             q6,  q22, [x8],  #32        // in[4]
        ldp             q24, q25, [x5],  #32        // in[1]
        ldp             q26, q27, [x9],  #32        // in[5]
        mov             v18.16b, v2.16b
        mov             v19.16b, v3.16b
        mov             v28.16b, v20.16b
        mov             v29.16b, v21.16b
        smlal           v18.4s, v4.4h,  v7.h[0]
        smlal2          v19.4s, v4.8h,  v7.h[0]
        smlal           v28.4s, v5.4h,  v7.h[0]
        smlal2          v29.4s, v5.8h,  v7.h[0]
        ldp             q30, q31, [x10], #32        // in[6]
        smlal           v18.4s, v6.4h,  v7.h[3]
        smlal2          v19.4s, v6.8h,  v7.h[3]
        smlal           v28.4s, v22.4h, v7.h[3]
        smlal2          v29.4s, v22.8h, v7.h[3]
        ldp             q4,  q5,  [x11], #32        // in[7]
        smlal           v18.4s, v30.4h, v7.h[6]
        smlal2          v19.4s, v30.8h, v7.h[6]
        smlal           v28.4s, v31.4h, v7.h[6]
        smlal2          v29.4s, v31.8h, v7.h[6]
        smlal           v2.4s,  v24.4h, v7.h[4]
        smlal2          v3.4s,  v24.8h, v7.h[4]
        smlal           v20.4s, v25.4h, v7.h[4]
        smlal2          v21.4s, v25.8h, v7.h[4]
        smlal           v2.4s,  v26.4h, v7.h[5]
        smlal2          v3.4s,  v26.8h, v7.h[5]
        smlal           v20.4s, v27.4h, v7.h[5]
        smlal2          v21.4s, v27.8h, v7.h[5]
        smlal           v2.4s,  v4.4h,  v7.h[7]
        smlal2          v3.4s,  v4.8h,  v7.h[7]
        smlal           v20.4s, v5.4h,  v7.h[7]
        smlal2          v21.4s, v5.8h,  v7.h[7]
        \shift_op       v18.4h, v18.4s, #15
        \shift_op\()2   v18.8h, v19.4s, #15
        \shift_op       v19.4h, v28.4s, #15
        \shift_op\()2   v19.8h, v29.4s, #15
        \shift_op       v2.4h,  v2.4s,  #15
        \shift_op\()2   v2.8h,  v3.4s,  #15
        \shift_op       v3.4h,  v20.4s, #15
        \shift_op\()2   v3.8h,  v21.4s, #15
        stp             q18, q19, [x0], #32
        stp             q2,  q3,  [x1], #32
        add             x7, x7, #32
        subs            w3, w3, #16
        b.ge            11b
        b               18f
12:     /* 16 samples/iter, LFE != 0 */
        ldp             q0,  q1,  [x6],  #32        // in[2]
        ldp             q4,  q5,  [x7],  #32        // in[3]
        smull           v2.4s,  v0.4h, v7.h[1]
        smull2          v3.4s,  v0.8h, v7.h[1]
        smull           v20.4s, v1.4h, v7.h[1]
        smull2          v21.4s, v1.8h, v7.h[1]
        smlal           v2.4s,  v4.4h, v7.h[2]
        smlal2          v3.4s,  v4.8h, v7.h[2]
        smlal           v20.4s, v5.4h, v7.h[2]
        smlal2          v21.4s, v5.8h, v7.h[2]
        ldp             q4,  q5,  [x4],  #32        // in[0]
        ldp             q6,  q22, [x8],  #32        // in[4]
        ldp             q24, q25, [x5],  #32        // in[1]
        ldp             q26, q27, [x9],  #32        // in[5]
        mov             v18.16b, v2.16b
        mov             v19.16b, v3.16b
        mov             v28.16b, v20.16b
        mov             v29.16b, v21.16b
        smlal           v18.4s, v4.4h,  v7.h[0]
        smlal2          v19.4s, v4.8h,  v7.h[0]
        smlal           v28.4s, v5.4h,  v7.h[0]
        smlal2          v29.4s, v5.8h,  v7.h[0]
        ldp             q30, q31, [x10], #32        // in[6]
        smlal           v18.4s, v6.4h,  v7.h[3]
        smlal2          v19.4s, v6.8h,  v7.h[3]
        smlal           v28.4s, v22.4h, v7.h[3]
        smlal2          v29.4s, v22.8h, v7.h[3]
        ldp             q4,  q5,  [x11], #32        // in[7]
        smlal           v18.4s, v30.4h, v7.h[6]
        smlal2          v19.4s, v30.8h, v7.h[6]
        smlal           v28.4s, v31.4h, v7.h[6]
        smlal2          v29.4s, v31.8h, v7.h[6]
        smlal           v2.4s,  v24.4h, v7.h[4]
        smlal2          v3.4s,  v24.8h, v7.h[4]
        smlal           v20.4s, v25.4h, v7.h[4]
        smlal2          v21.4s, v25.8h, v7.h[4]
        smlal           v2.4s,  v26.4h, v7.h[5]
        smlal2          v3.4s,  v26.8h, v7.h[5]
        smlal           v20.4s, v27.4h, v7.h[5]
        smlal2          v21.4s, v27.8h, v7.h[5]
        smlal           v2.4s,  v4.4h,  v7.h[7]
        smlal2          v3.4s,  v4.8h,  v7.h[7]
        smlal           v20.4s, v5.4h,  v7.h[7]
        smlal2          v21.4s, v5.8h,  v7.h[7]
        \shift_op       v18.4h, v18.4s, #15
        \shift_op\()2   v18.8h, v19.4s, #15
        \shift_op       v19.4h, v28.4s, #15
        \shift_op\()2   v19.8h, v29.4s, #15
        \shift_op       v2.4h,  v2.4s,  #15
        \shift_op\()2   v2.8h,  v3.4s,  #15
        \shift_op       v3.4h,  v20.4s, #15
        \shift_op\()2   v3.8h,  v21.4s, #15
        stp             q18, q19, [x0], #32
        stp             q2,  q3,  [x1], #32
        subs            w3, w3, #16
        b.ge            12b
18:
        adds            w3, w3, #16
        b.eq            9f

10:     /* General exact 32-bit coeff loop (8 samples/iter) */
        subs            w3, w3, #8
        b.lt            2f
1:
        ldr             q0,  [x6],  #16             // in[2]
        ldr             q1,  [x7],  #16             // in[3]
        sxtl            v2.4s, v0.4h
        sxtl2           v3.4s, v0.8h
        sxtl            v4.4s, v1.4h
        sxtl2           v5.4s, v1.8h
        mul             v2.4s, v2.4s, v16.s[1]
        mul             v3.4s, v3.4s, v16.s[1]
        ldr             q0,  [x4],  #16             // in[0]
        ldr             q1,  [x8],  #16             // in[4]
        mla             v2.4s, v4.4s, v16.s[2]
        mla             v3.4s, v5.4s, v16.s[2]
        ldr             q6,  [x5],  #16             // in[1]
        ldr             q7,  [x9],  #16             // in[5]
        ldr             q20, [x10], #16             // in[6]
        ldr             q21, [x11], #16             // in[7]
        mov             v18.16b, v2.16b
        mov             v19.16b, v3.16b
        sxtl            v4.4s, v0.4h
        sxtl2           v5.4s, v0.8h
        mla             v18.4s, v4.4s, v16.s[0]
        mla             v19.4s, v5.4s, v16.s[0]
        sxtl            v4.4s, v1.4h
        sxtl2           v5.4s, v1.8h
        mla             v18.4s, v4.4s, v16.s[3]
        mla             v19.4s, v5.4s, v16.s[3]
        sxtl            v4.4s, v20.4h
        sxtl2           v5.4s, v20.8h
        mla             v18.4s, v4.4s, v17.s[2]
        mla             v19.4s, v5.4s, v17.s[2]
        sxtl            v4.4s, v6.4h
        sxtl2           v5.4s, v6.8h
        mla             v2.4s, v4.4s, v17.s[0]
        mla             v3.4s, v5.4s, v17.s[0]
        sxtl            v4.4s, v7.4h
        sxtl2           v5.4s, v7.8h
        mla             v2.4s, v4.4s, v17.s[1]
        mla             v3.4s, v5.4s, v17.s[1]
        sxtl            v4.4s, v21.4h
        sxtl2           v5.4s, v21.8h
        mla             v2.4s, v4.4s, v17.s[3]
        mla             v3.4s, v5.4s, v17.s[3]
        \shift_op       v18.4h, v18.4s, #15
        \shift_op\()2   v18.8h, v19.4s, #15
        \shift_op       v2.4h,  v2.4s,  #15
        \shift_op\()2   v2.8h,  v3.4s,  #15
        str             q18, [x0], #16
        str             q2,  [x1], #16
        subs            w3, w3, #8
        b.ge            1b
2:
        adds            w3, w3, #8
        b.eq            9f
        cmp             w3, #4
        b.lt            3f
        ldr             d0,  [x6],  #8
        ldr             d1,  [x7],  #8
        ldr             d4,  [x4],  #8
        ldr             d5,  [x8],  #8
        ldr             d6,  [x5],  #8
        ldr             d7,  [x9],  #8
        ldr             d20, [x10], #8
        ldr             d21, [x11], #8
        sxtl            v2.4s, v0.4h
        sxtl            v3.4s, v1.4h
        mul             v2.4s, v2.4s, v16.s[1]
        mla             v2.4s, v3.4s, v16.s[2]
        mov             v18.16b, v2.16b
        sxtl            v4.4s,  v4.4h
        sxtl            v5.4s,  v5.4h
        sxtl            v20.4s, v20.4h
        mla             v18.4s, v4.4s,  v16.s[0]
        mla             v18.4s, v5.4s,  v16.s[3]
        mla             v18.4s, v20.4s, v17.s[2]
        sxtl            v6.4s,  v6.4h
        sxtl            v7.4s,  v7.4h
        sxtl            v21.4s, v21.4h
        mla             v2.4s,  v6.4s,  v17.s[0]
        mla             v2.4s,  v7.4s,  v17.s[1]
        mla             v2.4s,  v21.4s, v17.s[3]
        \shift_op       v18.4h, v18.4s, #15
        \shift_op       v2.4h,  v2.4s,  #15
        str             d18, [x0], #8
        str             d2,  [x1], #8
        subs            w3, w3, #4
        b.eq            9f
3:
        ldr             h0,  [x6],  #2
        ldr             h1,  [x7],  #2
        ldr             h4,  [x4],  #2
        ldr             h5,  [x8],  #2
        ldr             h6,  [x5],  #2
        ldr             h7,  [x9],  #2
        ldr             h20, [x10], #2
        ldr             h21, [x11], #2
        sxtl            v2.4s, v0.4h
        sxtl            v3.4s, v1.4h
        mul             v2.4s, v2.4s, v16.s[1]
        mla             v2.4s, v3.4s, v16.s[2]
        mov             v18.16b, v2.16b
        sxtl            v4.4s,  v4.4h
        sxtl            v5.4s,  v5.4h
        sxtl            v20.4s, v20.4h
        mla             v18.4s, v4.4s,  v16.s[0]
        mla             v18.4s, v5.4s,  v16.s[3]
        mla             v18.4s, v20.4s, v17.s[2]
        sxtl            v6.4s,  v6.4h
        sxtl            v7.4s,  v7.4h
        sxtl            v21.4s, v21.4h
        mla             v2.4s,  v6.4s,  v17.s[0]
        mla             v2.4s,  v7.4s,  v17.s[1]
        mla             v2.4s,  v21.4s, v17.s[3]
        \shift_op       v18.4h, v18.4s, #15
        \shift_op       v2.4h,  v2.4s,  #15
        str             h18, [x0], #2
        str             h2,  [x1], #2
        subs            w3, w3, #1
        b.ne            3b
9:
        ret
endfunc
.endm

mix6to2_s16_func mix6to2_s16,      rshrn
mix6to2_s16_func mix6to2_clip_s16, sqrshrn
mix8to2_s16_func mix8to2_s16,      rshrn
mix8to2_s16_func mix8to2_clip_s16, sqrshrn
