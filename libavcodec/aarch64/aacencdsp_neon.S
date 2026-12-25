/*
 * Copyright (c) 2025 Krzysztof Aleksander Pyrkosz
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

function ff_abs_pow34_neon, export=1
        subs            w2, w2, #16
        b.lt            2f
1:
        ldp             q0, q1, [x1], #32
        ldp             q2, q3, [x1], #32
        fabs            v0.4s, v0.4s
        fabs            v1.4s, v1.4s
        fabs            v2.4s, v2.4s
        fabs            v3.4s, v3.4s
        fsqrt           v4.4s, v0.4s
        fsqrt           v5.4s, v1.4s
        fsqrt           v6.4s, v2.4s
        fsqrt           v7.4s, v3.4s
        fmul            v0.4s, v4.4s, v0.4s
        fmul            v1.4s, v5.4s, v1.4s
        fmul            v2.4s, v6.4s, v2.4s
        fmul            v3.4s, v7.4s, v3.4s
        fsqrt           v0.4s, v0.4s
        fsqrt           v1.4s, v1.4s
        fsqrt           v2.4s, v2.4s
        fsqrt           v3.4s, v3.4s
        subs            w2, w2, #16
        stp             q0, q1, [x0], #32
        stp             q2, q3, [x0], #32
        b.ge            1b
2:
        adds            w2, w2, #16
        b.le            4f
3:
        ldr             q0, [x1], #16
        subs            w2, w2, #4
        fabs            v0.4s, v0.4s
        fsqrt           v4.4s, v0.4s
        fmul            v0.4s, v4.4s, v0.4s
        fsqrt           v0.4s, v0.4s
        str             q0, [x0], #16
        b.gt            3b
4:
        ret
endfunc

function ff_aac_quant_bands_neon, export=1
        scvtf           s2, w5
        dup             v1.4s, v1.s[0]
        dup             v2.4s, v2.s[0]
        cbz             w4, 0f
        movi            v5.4s, #0x80, lsl #24
.irp signed,1,0
\signed:
        subs            w3, w3, #16
        b.lt            \signed\()1f
\signed\()0:
        ldp             q3, q6, [x2], #32
        ldp             q16, q17, [x2], #32
.if \signed
        ldp             q4, q7, [x1], #32
        ldp             q18, q19, [x1], #32
.endif
        fmul            v3.4s, v3.4s, v0.s[0]
        fmul            v6.4s, v6.4s, v0.s[0]
        fmul            v16.4s, v16.4s, v0.s[0]
        fmul            v17.4s, v17.4s, v0.s[0]
        fadd            v3.4s, v3.4s, v1.4s
        fadd            v6.4s, v6.4s, v1.4s
        fadd            v16.4s, v16.4s, v1.4s
        fadd            v17.4s, v17.4s, v1.4s
.if \signed
        and             v4.16b, v4.16b, v5.16b
        and             v7.16b, v7.16b, v5.16b
        and             v18.16b, v18.16b, v5.16b
        and             v19.16b, v19.16b, v5.16b
.endif
        fmin            v3.4s, v3.4s, v2.4s
        fmin            v6.4s, v6.4s, v2.4s
        fmin            v16.4s, v16.4s, v2.4s
        fmin            v17.4s, v17.4s, v2.4s
.if \signed
        eor             v3.16b, v3.16b, v4.16b
        eor             v6.16b, v6.16b, v7.16b
        eor             v16.16b, v16.16b, v18.16b
        eor             v17.16b, v17.16b, v19.16b
.endif
        fcvtzs          v3.4s, v3.4s
        fcvtzs          v6.4s, v6.4s
        fcvtzs          v16.4s, v16.4s
        fcvtzs          v17.4s, v17.4s
        subs            w3, w3, #16
        stp             q3, q6, [x0], #32
        stp             q16, q17, [x0], #32
        b.ge            \signed\()0b
\signed\()1:
        adds            w3, w3, #16
        b.le            \signed\()4f
        cmp             w3, #8
        b.lt            \signed\()2f
        ldp             q3, q6, [x2], #32
.if \signed
        ldp             q4, q7, [x1], #32
.endif
        fmul            v3.4s, v3.4s, v0.s[0]
        fmul            v6.4s, v6.4s, v0.s[0]
        fadd            v3.4s, v3.4s, v1.4s
        fadd            v6.4s, v6.4s, v1.4s
.if \signed
        and             v4.16b, v4.16b, v5.16b
        and             v7.16b, v7.16b, v5.16b
.endif
        fmin            v3.4s, v3.4s, v2.4s
        fmin            v6.4s, v6.4s, v2.4s
.if \signed
        eor             v3.16b, v3.16b, v4.16b
        eor             v6.16b, v6.16b, v7.16b
.endif
        fcvtzs          v3.4s, v3.4s
        fcvtzs          v6.4s, v6.4s
        stp             q3, q6, [x0], #32
        subs            w3, w3, #8
        b.le            \signed\()4f
\signed\()2:
        ldr             q3, [x2], #16
.if \signed
        ldr             q4, [x1], #16
.endif
        fmul            v3.4s, v3.4s, v0.s[0]
        fadd            v3.4s, v3.4s, v1.4s
.if \signed
        and             v4.16b, v4.16b, v5.16b
.endif
        fmin            v3.4s, v3.4s, v2.4s
.if \signed
        eor             v3.16b, v3.16b, v4.16b
.endif
        fcvtzs          v3.4s, v3.4s
        str             q3, [x0], #16
\signed\()4:
        ret
.endr
endfunc

/*
 * void ff_aac_psy_hp_filter_neon(const float *firbuf, float *hpfsmpl,
 *                                const float *psy_fir_coeffs);
 */
function ff_aac_psy_hp_filter_neon, export=1
        ldp             q16, q17, [x2]          // c[0..3], c[4..7]
        ldr             d18, [x2, #32]          // c[8..9]
        movz            w3, #0x4700, lsl #16    // 32768.0f
        dup             v19.4s, w3

        add             x4, x0, #4
        add             x5, x0, #8
        add             x6, x0, #12
        mov             w3, #128
1:
        // Group 0 (mod 4 == 0): [0,4,8,12,16,20,24] -> v20..v26
        // Group 1 (mod 4 == 1): [1,5,9,13,17,21,25] -> v27..v31, v4, v5
        ldp             q0,  q1,  [x5, #32]     // sum1 = [10..17]
        ldp             q20, q21, [x0]          // [0..3],   [4..7]
        ldp             q22, q23, [x0, #32]     // [8..11],  [12..15]
        ldp             q24, q25, [x0, #64]     // [16..19], [20..23]
        ldr             q26,      [x0, #96]     // [24..27]

        ldp             q27, q28, [x4]          // [1..4],   [5..8]
        ldp             q29, q30, [x4, #32]     // [9..12],  [13..16]
        ldp             q31, q4,  [x4, #64]     // [17..20], [21..24]
        ldr             q5,       [x4, #96]     // [25..28]

        // j = 0: c[0]*([0..3]+[21..24], [4..7]+[25..28])
        fadd            v6.4s, v20.4s, v4.4s
        fadd            v7.4s, v21.4s, v5.4s
        fmla            v0.4s, v6.4s,  v16.s[0]
        fmla            v1.4s, v7.4s,  v16.s[0]
        // j = 1: c[1]*([1..4]+[20..23], [5..8]+[24..27])
        fadd            v6.4s, v27.4s, v25.4s
        fadd            v7.4s, v28.4s, v26.4s
        fmul            v2.4s, v6.4s,  v16.s[1]
        fmul            v3.4s, v7.4s,  v16.s[1]
        // j = 4: c[4]*([4..7]+[17..20], [8..11]+[21..24])
        fadd            v6.4s, v21.4s, v31.4s
        fadd            v7.4s, v22.4s, v4.4s
        fmla            v0.4s, v6.4s,  v17.s[0]
        fmla            v1.4s, v7.4s,  v17.s[0]
        // j = 5: c[5]*([5..8]+[16..19], [9..12]+[20..23])
        fadd            v6.4s, v28.4s, v24.4s
        fadd            v7.4s, v29.4s, v25.4s
        fmla            v2.4s, v6.4s,  v17.s[1]
        fmla            v3.4s, v7.4s,  v17.s[1]
        // j = 8: c[8]*([8..11]+[13..16], [12..15]+[17..20])
        fadd            v6.4s, v22.4s, v30.4s
        fadd            v7.4s, v23.4s, v31.4s
        fmla            v0.4s, v6.4s,  v18.s[0]
        fmla            v1.4s, v7.4s,  v18.s[0]
        // j = 9: c[9]*([9..12]+[12..15], [13..16]+[16..19])
        fadd            v6.4s, v29.4s, v23.4s
        fadd            v7.4s, v30.4s, v24.4s
        fmla            v2.4s, v6.4s,  v18.s[1]
        fmla            v3.4s, v7.4s,  v18.s[1]

        // Group 2 (mod 4 == 2): [2,6,10,14,18,22] -> v20..v25
        // Group 3 (mod 4 == 3): [3,7,11,15,19,23] -> v26..v31
        ldp             q20, q21, [x5]          // [2..5],   [6..9]
        ldp             q22, q23, [x5, #32]     // [10..13], [14..17]
        ldp             q24, q25, [x5, #64]     // [18..21], [22..25]

        ldp             q26, q27, [x6]          // [3..6],   [7..10]
        ldp             q28, q29, [x6, #32]     // [11..14], [15..18]
        ldp             q30, q31, [x6, #64]     // [19..22], [23..26]

        // j = 2: c[2]*([2..5]+[19..22], [6..9]+[23..26])
        fadd            v6.4s, v20.4s, v30.4s
        fadd            v7.4s, v21.4s, v31.4s
        fmla            v0.4s, v6.4s,  v16.s[2]
        fmla            v1.4s, v7.4s,  v16.s[2]
        // j = 3: c[3]*([3..6]+[18..21], [7..10]+[22..25])
        fadd            v6.4s, v26.4s, v24.4s
        fadd            v7.4s, v27.4s, v25.4s
        fmla            v2.4s, v6.4s,  v16.s[3]
        fmla            v3.4s, v7.4s,  v16.s[3]
        // j = 6: c[6]*([6..9]+[15..18], [10..13]+[19..22])
        fadd            v6.4s, v21.4s, v29.4s
        fadd            v7.4s, v22.4s, v30.4s
        fmla            v0.4s, v6.4s,  v17.s[2]
        fmla            v1.4s, v7.4s,  v17.s[2]
        // j = 7: c[7]*([7..10]+[14..17], [11..14]+[18..21])
        fadd            v6.4s, v27.4s, v23.4s
        fadd            v7.4s, v28.4s, v24.4s
        fmla            v2.4s, v6.4s,  v17.s[3]
        fmla            v3.4s, v7.4s,  v17.s[3]

        // hpfsmpl[i..i+7] = (sum1 + sum2) * 32768.0f
        fadd            v0.4s, v0.4s, v2.4s
        fadd            v1.4s, v1.4s, v3.4s
        fmul            v0.4s, v0.4s, v19.4s
        fmul            v1.4s, v1.4s, v19.4s
        stp             q0, q1, [x1], #32

        add             x0, x0, #32
        add             x4, x4, #32
        add             x5, x5, #32
        add             x6, x6, #32
        subs            w3, w3, #1
        b.ne            1b
        ret
endfunc

/*
 * void ff_nmr_trellis_step_core_neon(float *dp, uint8_t *bp, const float *dpp,
 *                                    const float *node, const float *lbuf_mid,
 *                                    int n_cur, int n_prev, int dlo, int dhi);
 */
function ff_nmr_trellis_step_core_neon, export=1
        ldr             w8, [sp]                // dhi
        sub             sp, sp, #64
        movi            v18.4s, #2
        mov             w14, #0xffff
        movk            w14, #0x7f7f, lsl #16   // FLT_MAX
        dup             v19.4s, w14
        mov             w9, #0                  // o = 0
1:
        sub             w15, w5, w9
        cmp             w15, #1
        b.eq            9f

        // w10 = op_min = max(0, o - dlo)
        subs            w10, w9, w7
        csel            w10, wzr, w10, lt

        // w11 = op_max = min(n_prev, min(n_cur, o + 8) + dhi)
        add             w11, w9, #8
        cmp             w11, w5
        csel            w11, w5, w11, gt
        add             w11, w11, w8
        cmp             w11, w6
        csel            w11, w6, w11, gt

        mov             v0.16b, v19.16b         // bestc0_lo = FLT_MAX
        mov             v1.16b, v19.16b         // bestc0_hi = FLT_MAX
        movi            v2.16b, #0xff           // best0_lo  = -1
        movi            v3.16b, #0xff           // best0_hi  = -1

        subs            w11, w11, w10           // cnt = op_max - op_min
        b.le            4f

        mov             v4.16b, v19.16b         // bestc1_lo = FLT_MAX
        mov             v5.16b, v19.16b         // bestc1_hi = FLT_MAX
        mov             v6.16b, v2.16b          // best1_lo  = -1
        mov             v7.16b, v3.16b          // best1_hi  = -1

        dup             v16.4s, w10             // op0 = op_min
        add             w14, w10, #1
        dup             v17.4s, w14             // op1 = op_min + 1

        // x12 = dpp + op_min * 4
        add             x12, x2, w10, uxtw #2
        // x13 = lbuf_mid + (o + dhi - op_min) * 4
        add             w14, w9, w8
        sub             w14, w14, w10
        add             x13, x4, w14, sxtw #2

        subs            w11, w11, #2
        b.lt            3f
2:
        ld1r            {v20.4s}, [x12], #4
        ld1r            {v21.4s}, [x12], #4
        ldp             q22, q23, [x13]
        ldur            q24, [x13, #-4]
        ldur            q25, [x13, #12]
        fadd            v26.4s, v22.4s, v20.4s
        fadd            v27.4s, v23.4s, v20.4s
        fadd            v28.4s, v24.4s, v21.4s
        fadd            v29.4s, v25.4s, v21.4s
        fcmgt           v30.4s, v0.4s, v26.4s
        fcmgt           v31.4s, v1.4s, v27.4s
        fcmgt           v22.4s, v4.4s, v28.4s
        fcmgt           v23.4s, v5.4s, v29.4s
        bit             v0.16b, v26.16b, v30.16b
        bit             v2.16b, v16.16b, v30.16b
        bit             v1.16b, v27.16b, v31.16b
        bit             v3.16b, v16.16b, v31.16b
        bit             v4.16b, v28.16b, v22.16b
        bit             v6.16b, v17.16b, v22.16b
        bit             v5.16b, v29.16b, v23.16b
        bit             v7.16b, v17.16b, v23.16b
        add             v16.4s, v16.4s, v18.4s
        add             v17.4s, v17.4s, v18.4s
        sub             x13, x13, #8
        subs            w11, w11, #2
        b.ge            2b
3:
        adds            w11, w11, #2
        b.eq            31f
        ld1r            {v20.4s}, [x12]
        ldp             q22, q23, [x13]
        fadd            v26.4s, v22.4s, v20.4s
        fadd            v27.4s, v23.4s, v20.4s
        fcmgt           v30.4s, v0.4s, v26.4s
        fcmgt           v31.4s, v1.4s, v27.4s
        bit             v0.16b, v26.16b, v30.16b
        bit             v2.16b, v16.16b, v30.16b
        bit             v1.16b, v27.16b, v31.16b
        bit             v3.16b, v16.16b, v31.16b
31:
        // Merge stream 0 & stream 1 with bit-exact tie-breaking
        fcmgt           v22.4s, v0.4s, v4.4s
        fcmeq           v23.4s, v0.4s, v4.4s
        cmgt            v24.4s, v2.4s, v6.4s
        and             v23.16b, v23.16b, v24.16b
        orr             v22.16b, v22.16b, v23.16b
        bit             v0.16b, v4.16b, v22.16b
        bit             v2.16b, v6.16b, v22.16b

        fcmgt           v25.4s, v1.4s, v5.4s
        fcmeq           v26.4s, v1.4s, v5.4s
        cmgt            v27.4s, v3.4s, v7.4s
        and             v26.16b, v26.16b, v27.16b
        orr             v25.16b, v25.16b, v26.16b
        bit             v1.16b, v5.16b, v25.16b
        bit             v3.16b, v7.16b, v25.16b
4:
        sub             w15, w5, w9             // rem = n_cur - o
        cmp             w15, #8
        b.lt            5f

        add             x14, x3, x9, lsl #2
        ldp             q20, q21, [x14]
        cmge            v22.4s, v2.4s, #0
        cmge            v23.4s, v3.4s, #0
        and             v2.16b, v2.16b, v22.16b
        and             v3.16b, v3.16b, v23.16b
        fadd            v0.4s, v0.4s, v20.4s
        fadd            v1.4s, v1.4s, v21.4s
        bif             v0.16b, v19.16b, v22.16b
        bif             v1.16b, v19.16b, v23.16b
        add             x14, x0, x9, lsl #2
        stp             q0, q1, [x14]
        xtn             v2.4h, v2.4s
        xtn2            v2.8h, v3.4s
        xtn             v2.8b, v2.8h
        str             d2, [x1, x9]

        add             w9, w9, #8
        cmp             w9, w5
        b.lt            1b
        add             sp, sp, #64
        ret
5:
        stp             q0, q1, [sp]
        stp             q2, q3, [sp, #32]
        mov             x14, #0
        mov             x13, sp
        add             x12, sp, #32
6:
        ldr             w10, [x12, x14, lsl #2]
        tbnz            w10, #31, 7f
        strb            w10, [x1, x9]
        ldr             s20, [x13, x14, lsl #2]
        ldr             s21, [x3, x9, lsl #2]
        fadd            s20, s20, s21
        str             s20, [x0, x9, lsl #2]
        b               8f
7:
        strb            wzr, [x1, x9]
        str             s19, [x0, x9, lsl #2]
8:
        add             x14, x14, #1
        add             w9, w9, #1
        subs            w15, w15, #1
        b.gt            6b
        add             sp, sp, #64
        ret

9:
        // Single remaining output lane o = n_cur - 1: vectorize across op (W = 4)
        subs            w10, w9, w7
        csel            w10, wzr, w10, lt
        add             w11, w9, #1
        add             w11, w11, w8
        cmp             w11, w6
        csel            w11, w6, w11, gt
        subs            w11, w11, w10
        b.le            95f

        add             x12, x2, w10, uxtw #2
        add             w14, w9, w8
        sub             w14, w14, w10
        add             x13, x4, w14, sxtw #2

        fmov            s0, s19                 // scalar bestc = FLT_MAX
        mov             w6, #-1                 // scalar best  = -1

        cmp             w11, #4
        b.lt            93f

        mov             v0.16b, v19.16b
        movi            v2.16b, #0xff
        mov             w14, #0
        ins             v16.s[0], w10
        add             w14, w10, #1
        ins             v16.s[1], w14
        add             w14, w10, #2
        ins             v16.s[2], w14
        add             w14, w10, #3
        ins             v16.s[3], w14
        movi            v18.4s, #4
        subs            w11, w11, #4
91:
        ldr             q20, [x12], #16
        ldur            q22, [x13, #-12]
        rev64           v22.4s, v22.4s
        ext             v22.16b, v22.16b, v22.16b, #8
        fadd            v20.4s, v20.4s, v22.4s
        fcmgt           v24.4s, v0.4s, v20.4s
        bit             v0.16b, v20.16b, v24.16b
        bit             v2.16b, v16.16b, v24.16b
        add             v16.4s, v16.4s, v18.4s
        sub             x13, x13, #16
        add             w10, w10, #4
        subs            w11, w11, #4
        b.ge            91b
        adds            w11, w11, #4

        // Horizontal fold 4 -> 2 -> 1 with exact tie-breaking
        ext             v4.16b, v0.16b, v0.16b, #8
        ext             v6.16b, v2.16b, v2.16b, #8
        fcmgt           v22.4s, v0.4s, v4.4s
        fcmeq           v23.4s, v0.4s, v4.4s
        cmgt            v24.4s, v2.4s, v6.4s
        and             v23.16b, v23.16b, v24.16b
        orr             v22.16b, v22.16b, v23.16b
        bit             v0.16b, v4.16b, v22.16b
        bit             v2.16b, v6.16b, v22.16b

        ext             v4.16b, v0.16b, v0.16b, #4
        ext             v6.16b, v2.16b, v2.16b, #4
        fcmgt           v22.4s, v0.4s, v4.4s
        fcmeq           v23.4s, v0.4s, v4.4s
        cmgt            v24.4s, v2.4s, v6.4s
        and             v23.16b, v23.16b, v24.16b
        orr             v22.16b, v22.16b, v23.16b
        bit             v0.16b, v4.16b, v22.16b
        bit             v2.16b, v6.16b, v22.16b

        fmov            w6, s2
        cbz             w11, 94f
93:
        ldr             s20, [x12], #4
        ldr             s22, [x13], #-4
        fadd            s20, s20, s22
        fcmp            s20, s0
        b.ge            931f
        fmov            s0, s20
        mov             w6, w10
931:
        add             w10, w10, #1
        subs            w11, w11, #1
        b.gt            93b
94:
        tbnz            w6, #31, 95f
        strb            w6, [x1, x9]
        ldr             s20, [x3, x9, lsl #2]
        fadd            s0, s0, s20
        str             s0, [x0, x9, lsl #2]
        add             sp, sp, #64
        ret
95:
        strb            wzr, [x1, x9]
        str             s19, [x0, x9, lsl #2]
        add             sp, sp, #64
        ret
endfunc
