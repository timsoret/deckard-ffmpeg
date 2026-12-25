/*
 * AArch64 NEON optimized functions for FFV1 encoder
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

const ffv1_tab_q11, align=4
        .byte  0,  1,  2,  2,  2,  3,  3,  3,  3,  3,  3,  3,  4,  4,  4,  4
        .byte  4,  4,  4,  4,  4,  4,  4,  4,  4,  4,  4,  4,  4,  4,  4,  4
        .byte  4,  4,  4,  5,  5,  5,  5,  5,  5,  5,  5,  5,  5,  5,  5,  5
        .fill 80, 1, 5
        .fill 94, 1, -5
        .fill 23, 1, -4
        .fill  7, 1, -3
        .byte -2, -2, -2, -1
endconst

const ffv1_tab_q5, align=4
        .byte  0,  1,  1,  1
        .fill 124, 1, 2
        .fill 125, 1, -2
        .byte -1, -1, -1
endconst

const ffv1_tab_q9_10, align=4
        .byte  0,  0,  0,  0,  0
        .fill  8, 1, 1
        .fill 14, 1, 2
        .fill 29, 1, 3
        .fill 72, 1, 4
        .fill 73, 1, -4
        .fill 29, 1, -3
        .fill 14, 1, -2
        .fill  8, 1, -1
        .byte  0,  0,  0,  0
endconst

const ffv1_tab_q5_10, align=4
        .fill 11, 1, 0
        .fill 39, 1, 1
        .fill 78, 1, 2
        .fill 79, 1, -2
        .fill 39, 1, -1
        .fill 10, 1, 0
endconst

/*=============================================================================
 * Range Coder: ff_ffv1_encode_line_ac_{16,32}_neon
 * void (RangeCoder *c, uint8_t (*states)[32], const int16_t *ctx_buf,
 *       const int16_t/int32_t *diff_buf, int w)
 *
 * Register map (uses ONLY caller-saved x0..x17 + saved x29/x30):
 *   x0  = c (RangeCoder *)
 *   x1  = states
 *   x2  = ctx_buf
 *   x3  = diff_buf
 *   w4  = w
 *   w5  = low
 *   w6  = range
 *   x7  = c->zero_state (c + 16; one_state = x7 + 256)
 *   x8  = current state ptr (states + ctx*32)
 *   w9  = aval = abs(v)
 *   w10 = sign (v < 0 ? 1 : 0)
 *   w11 = e = av_log2(aval)
 *   w12 = loop index i
 *   x13..x17 = scratch
 *=============================================================================*/

.macro put_rac_const0 addr_reg, off
        ldrb            w15, [\addr_reg, #\off]
        mul             w16, w6, w15
        lsr             w16, w16, #8
        sub             w6,  w6, w16
        ldrb            w15, [x7, x15]
        strb            w15, [\addr_reg, #\off]
        cmp             w6,  #0x100
        b.hs            90f
        bl              99f
90:
.endm

.macro put_rac_const1 addr_reg, off
        ldrb            w15, [\addr_reg, #\off]
        mul             w16, w6, w15
        lsr             w16, w16, #8
        sub             w17, w6, w16
        add             w15, w15, #256
        add             w5,  w5, w17
        mov             w6,  w16
        ldrb            w15, [x7, x15]
        strb            w15, [\addr_reg, #\off]
        cmp             w6,  #0x100
        b.hs            91f
        bl              99f
91:
.endm

/* Branchless put_rac with state addr in x14, bit (0 or 1) in w13 */
.macro put_rac_var
        ldrb            w15, [x14]
        mul             w16, w6, w15
        lsr             w16, w16, #8
        sub             w17, w6, w16
        tst             w13, #1
        add             w15, w15, w13, lsl #8
        csel            w6,  w16, w17, ne
        csel            w17, w17, wzr, ne
        ldrb            w15, [x7, x15]
        add             w5,  w5, w17
        strb            w15, [x14]
        cmp             w6,  #0x100
        b.hs            92f
        bl              99f
92:
.endm

/* Branchless put_rac with immediate state offset & immediate bit from src_reg */
.macro put_rac_bit_imm addr_reg, off, src_reg, bit_pos
        ldrb            w15, [\addr_reg, #\off]
        ubfx            w13, \src_reg, #\bit_pos, #1
        mul             w16, w6, w15
        lsr             w16, w16, #8
        sub             w17, w6, w16
        tst             w13, #1
        add             w15, w15, w13, lsl #8
        csel            w6,  w16, w17, ne
        csel            w17, w17, wzr, ne
        ldrb            w15, [x7, x15]
        add             w5,  w5, w17
        strb            w15, [\addr_reg, #\off]
        cmp             w6,  #0x100
        b.hs            93f
        bl              99f
93:
.endm

.macro encode_line_ac_fn suffix, diff_bytes
function ff_ffv1_encode_line_ac_\suffix\()_neon, export=1
        cmp             w4, #0
        b.le            88f
        stp             x29, x30, [sp, #-16]!
        ldr             w5, [x0, #0]                // low
        ldr             w6, [x0, #4]                // range
        add             x7, x0, #16                 // zero_state

1:
        ldrsh           x8, [x2], #2                // ctx
        add             x8, x1, x8, lsl #5          // st = states[ctx]
    .if \diff_bytes == 2
        ldrsh           w9, [x3], #2                // v
    .else
        ldr             w9, [x3], #4                // v
    .endif
        // Hoist state[0] split before cbnz to hide mul latency
        ldrb            w15, [x8, #0]
        mul             w16, w6, w15
        lsr             w16, w16, #8
        sub             w17, w6, w16
        cbnz            w9, 2f

        // Fast path: v == 0 -> bit 0 = 1
        add             w15, w15, #256
        add             w5,  w5, w17
        mov             w6,  w16
        ldrb            w15, [x7, x15]
        strb            w15, [x8, #0]
        cmp             w6,  #0x100
        b.hs            10f
        bl              99f
10:
        subs            w4, w4, #1
        b.ne            1b
        b               87f

2:
        // Finish bit 0 = 0
        mov             w6,  w17
        ldrb            w15, [x7, x15]
        mov             w10, w9                     // keep original v (bit 31 = sign)
        cmp             w9,  #0
        cneg            w9,  w9, lt                 // aval = abs(v)
        strb            w15, [x8, #0]
        cmp             w6,  #0x100
        b.hs            11f
        bl              99f
11:
        cmp             w9,  #1
        b.ne            3f

        // Straight-line e == 0 (|v| == 1)
        put_rac_const0  x8, 1
        put_rac_bit_imm x8, 11, w10, 31
        subs            w4, w4, #1
        b.ne            1b
        b               87f

3:
        clz             w11, w9
        eor             w11, w11, #31               // e = av_log2(aval) >= 1
        cmp             w11, #1
        b.ne            12f

        // Straight-line e == 1 (|v| in 2..3)
        put_rac_const1  x8, 1
        put_rac_const0  x8, 2
        put_rac_bit_imm x8, 22, w9,  0
        put_rac_bit_imm x8, 12, w10, 31
        subs            w4, w4, #1
        b.ne            1b
        b               87f

12:
        cmp             w11, #2
        b.ne            13f

        // Straight-line e == 2 (|v| in 4..7)
        put_rac_const1  x8, 1
        put_rac_const1  x8, 2
        put_rac_const0  x8, 3
        put_rac_bit_imm x8, 23, w9,  1
        put_rac_bit_imm x8, 22, w9,  0
        put_rac_bit_imm x8, 13, w10, 31
        subs            w4, w4, #1
        b.ne            1b
        b               87f

13:
        cmp             w11, #3
        b.ne            14f

        // Straight-line e == 3 (|v| in 8..15)
        put_rac_const1  x8, 1
        put_rac_const1  x8, 2
        put_rac_const1  x8, 3
        put_rac_const0  x8, 4
        put_rac_bit_imm x8, 24, w9,  2
        put_rac_bit_imm x8, 23, w9,  1
        put_rac_bit_imm x8, 22, w9,  0
        put_rac_bit_imm x8, 14, w10, 31
        subs            w4, w4, #1
        b.ne            1b
        b               87f

14:
        cmp             w11, #9
        b.hi            6f

        // 4 <= e <= 9: unified unary-1 + direct mantissa fall-through!
        put_rac_const1  x8, 1
        put_rac_const1  x8, 2
        put_rac_const1  x8, 3
        put_rac_const1  x8, 4
        cmp             w11, #4
        b.eq            24f
        put_rac_const1  x8, 5
        cmp             w11, #5
        b.eq            25f
        put_rac_const1  x8, 6
        cmp             w11, #6
        b.eq            26f
        put_rac_const1  x8, 7
        cmp             w11, #7
        b.eq            27f
        put_rac_const1  x8, 8
        cmp             w11, #8
        b.eq            28f
        put_rac_const1  x8, 9
        put_rac_const0  x8, 10
        put_rac_bit_imm x8, 30, w9, 8
        b               37f
28:
        put_rac_const0  x8, 9
37:
        put_rac_bit_imm x8, 29, w9, 7
        b               36f
27:
        put_rac_const0  x8, 8
36:
        put_rac_bit_imm x8, 28, w9, 6
        b               35f
26:
        put_rac_const0  x8, 7
35:
        put_rac_bit_imm x8, 27, w9, 5
        b               34f
25:
        put_rac_const0  x8, 6
34:
        put_rac_bit_imm x8, 26, w9, 4
        b               33f
24:
        put_rac_const0  x8, 5
33:
        put_rac_bit_imm x8, 25, w9, 3
        put_rac_bit_imm x8, 24, w9, 2
        put_rac_bit_imm x8, 23, w9, 1
        put_rac_bit_imm x8, 22, w9, 0

        add             x14, x8, #11
        add             x14, x14, x11
        lsr             w13, w10, #31
        put_rac_var
        subs            w4, w4, #1
        b.ne            1b
        b               87f

6:
        // Rare path: e > 9
        mov             w12, #0
7:
        mov             w13, #9
        cmp             w12, #9
        csel            w13, w12, w13, lo
        add             x14, x8, #1
        add             x14, x14, x13
        put_rac_const1  x14, 0
        add             w12, w12, #1
        cmp             w12, w11
        b.lo            7b
        put_rac_const0  x8, 10

        sub             w12, w11, #1
8:
        mov             w13, #9
        cmp             w12, #9
        csel            w13, w12, w13, lo
        add             x14, x8, #22
        add             x14, x14, x13
        lsr             w13, w9, w12
        and             w13, w13, #1
        put_rac_var
        subs            w12, w12, #1
        b.pl            8b

        put_rac_bit_imm x8, 21, w10, 31
        subs            w4, w4, #1
        b.ne            1b

87:
        str             w5, [x0, #0]
        str             w6, [x0, #4]
        ldp             x29, x30, [sp], #16
88:
        ret

// Cold out-of-line renorm_encoder (clobbers only x14..x17; preserves x14? NO: caller does not rely on x14 across renorm? WAIT!)
// Note: in loops 4 & 5, x14 IS preserved across put_rac_const1/put_rac_var! So save x14 by using x13/x15/x16/x17 in .renorm!
99:
        mov             w15, #0xFF01
        sub             w15, w5, w15                // low - 0xFF01
        cmp             w15, #0xFF
        b.lo            98f
        asr             w15, w15, #31               // mask
        ldr             w16, [x0, #12]              // outstanding_byte
        ldr             x17, [x0, #536]             // bytestream
        add             w13, w16, #1
        add             w13, w13, w15
        strb            w13, [x17]
        cmp             w16, #0
        cinc            x17, x17, ge
        ldr             w16, [x0, #8]               // outstanding_count
        cbz             w16, 97f
96:
        strb            w15, [x17], #1
        subs            w16, w16, #1
        b.ne            96b
        str             wzr, [x0, #8]
97:
        str             x17, [x0, #536]
        asr             w15, w5, #8
        str             w15, [x0, #12]
        and             w5,  w5, #0xFF
        lsl             w5,  w5, #8
        lsl             w6,  w6, #8
        ret
98:
        ldr             w16, [x0, #8]
        add             w16, w16, #1
        str             w16, [x0, #8]
        and             w5,  w5, #0xFF
        lsl             w5,  w5, #8
        lsl             w6,  w6, #8
        ret
endfunc
.endm

encode_line_ac_fn 16, 2
encode_line_ac_fn 32, 4

/*=============================================================================
 * NEON Zero-Gather Quantization & Combine Macros (16 bytes at once!)
 *=============================================================================*/

/* Load threshold constants into v24..v30 for given mode (0..5) */
.macro load_quant_consts mode
    .if \mode == 0 || \mode == 1
        movi            v24.16b, #1
        movi            v25.16b, #2
        movi            v26.16b, #5
        movi            v27.16b, #12
        movi            v28.16b, #35
        mov             w8, #121
        dup             v31.8h, w8
        .if \mode == 1
        movi            v29.16b, #4                 // quant5 uses (v24=1, v29=4)
        .endif
    .elseif \mode == 2 || \mode == 3
        movi            v24.16b, #5
        movi            v25.16b, #13
        movi            v26.16b, #27
        movi            v27.16b, #56
        mov             w8, #81
        dup             v31.8h, w8
        .if \mode == 3
        movi            v29.16b, #11
        movi            v30.16b, #50
        .endif
    .elseif \mode == 4
        movi            v24.16b, #1
        movi            v25.16b, #4
    .else
        movi            v24.16b, #11
        movi            v25.16b, #50
    .endif
.endm

/* Zero-gather quantize 16 signed int8_t in \reg in-place. Clobbers \t0, \t1, \t2. */
.macro quant_neon reg, t0, t1, t2, tbl
        abs             \t0\().16b, \reg\().16b
    .if \tbl == 11
        cmhs            \t1\().16b, \t0\().16b, v24.16b
        cmhs            \t2\().16b, \t0\().16b, v25.16b
        add             \t1\().16b, \t1\().16b, \t2\().16b
        cmhs            \t2\().16b, \t0\().16b, v26.16b
        add             \t1\().16b, \t1\().16b, \t2\().16b
        cmhs            \t2\().16b, \t0\().16b, v27.16b
        add             \t1\().16b, \t1\().16b, \t2\().16b
        cmhs            \t2\().16b, \t0\().16b, v28.16b
        add             \t1\().16b, \t1\().16b, \t2\().16b
    .elseif \tbl == 51  // quant5 secondary (mode 1: v24=1, v29=4)
        cmhs            \t1\().16b, \t0\().16b, v24.16b
        cmhs            \t2\().16b, \t0\().16b, v29.16b
        add             \t1\().16b, \t1\().16b, \t2\().16b
    .elseif \tbl == 910
        cmhs            \t1\().16b, \t0\().16b, v24.16b
        cmhs            \t2\().16b, \t0\().16b, v25.16b
        add             \t1\().16b, \t1\().16b, \t2\().16b
        cmhs            \t2\().16b, \t0\().16b, v26.16b
        add             \t1\().16b, \t1\().16b, \t2\().16b
        cmhs            \t2\().16b, \t0\().16b, v27.16b
        add             \t1\().16b, \t1\().16b, \t2\().16b
    .elseif \tbl == 5103 // quant5_10bit secondary (mode 3: v29=11, v30=50)
        cmhs            \t1\().16b, \t0\().16b, v29.16b
        cmhs            \t2\().16b, \t0\().16b, v30.16b
        add             \t1\().16b, \t1\().16b, \t2\().16b
    .else // mode 4 (v24=1, v25=4) or mode 5 (v24=11, v25=50)
        cmhs            \t1\().16b, \t0\().16b, v24.16b
        cmhs            \t2\().16b, \t0\().16b, v25.16b
        add             \t1\().16b, \t1\().16b, \t2\().16b
    .endif
        cmge            \t2\().16b, \reg\().16b, #0
        eor             \reg\().16b, \t1\().16b, \t2\().16b
        sub             \reg\().16b, \reg\().16b, \t2\().16b
.endm

/* Combine q0 + M*q1 into q0 (int8_t) */
.macro combine_s01_neon q0, q1, tmp, mult
        add             \tmp\().16b, \q1\().16b, \q1\().16b
    .if \mult == 11
        add             \q0\().16b, \q0\().16b, \q1\().16b
        add             \q0\().16b, \q0\().16b, \tmp\().16b
        add             \tmp\().16b, \tmp\().16b, \tmp\().16b
        add             \tmp\().16b, \tmp\().16b, \tmp\().16b
        add             \q0\().16b, \q0\().16b, \tmp\().16b
    .elseif \mult == 9
        add             \q0\().16b, \q0\().16b, \q1\().16b
        add             \tmp\().16b, \tmp\().16b, \tmp\().16b
        add             \tmp\().16b, \tmp\().16b, \tmp\().16b
        add             \q0\().16b, \q0\().16b, \tmp\().16b
    .else
        add             \q0\().16b, \q0\().16b, \q1\().16b
        add             \tmp\().16b, \tmp\().16b, \tmp\().16b
        add             \q0\().16b, \q0\().16b, \tmp\().16b
    .endif
.endm

/* Combine q2 + 5*(q3 + 5*q4) into q2 (int8_t) */
.macro combine_s234_neon q2, q3, q4, tmp
        add             \tmp\().16b, \q4\().16b, \q4\().16b
        add             \tmp\().16b, \tmp\().16b, \tmp\().16b
        add             \tmp\().16b, \tmp\().16b, \q4\().16b
        add             \q3\().16b, \q3\().16b, \tmp\().16b
        add             \tmp\().16b, \q3\().16b, \q3\().16b
        add             \tmp\().16b, \tmp\().16b, \tmp\().16b
        add             \tmp\().16b, \tmp\().16b, \q3\().16b
        add             \q2\().16b, \q2\().16b, \tmp\().16b
.endm

/* Scalar tail for row_pred_ctx_*_neon (w in w5, bits in w6) */
.macro row_pred_ctx_scalar_neon sample_bytes, diff_bytes, mode
80:
        cmp             w5, #0
        b.le            89f
        mov             w7, #32
        sub             w7, w7, w6                  // sh32 = 32 - bits
    .if \mode == 0 || \mode == 1
        movrel          x8, ffv1_tab_q11
    .elseif \mode == 2 || \mode == 3
        movrel          x8, ffv1_tab_q9_10
    .elseif \mode == 4
        movrel          x8, ffv1_tab_q5
    .else
        movrel          x8, ffv1_tab_q5_10
    .endif
    .if \mode == 1
        movrel          x9, ffv1_tab_q5
    .elseif \mode == 3
        movrel          x9, ffv1_tab_q5_10
    .endif
81:
    .if \sample_bytes == 2
        ldursh          w10, [x2, #-2]              // L
        ldursh          w11, [x3, #-2]              // LT
        ldrsh           w12, [x3]                   // T
    .else
        ldur            w10, [x2, #-4]              // L
        ldur            w11, [x3, #-4]              // LT
        ldr             w12, [x3]                   // T
    .endif
        add             w13, w10, w12
        sub             w13, w13, w11               // L + T - LT
        cmp             w10, w12
        csel            w14, w10, w12, lt           // min(L, T)
        csel            w15, w10, w12, gt           // max(L, T)
        cmp             w14, w13
        csel            w14, w13, w14, lt           // max(min, L+T-LT)
        cmp             w14, w15
        csel            w14, w15, w14, gt           // pred
    .if \sample_bytes == 2
        ldrsh           w13, [x2]                   // cur
    .else
        ldr             w13, [x2]                   // cur
    .endif
        sub             w13, w13, w14               // diff = cur - pred

        sub             w14, w10, w11
        and             w14, w14, #0xFF
        ldrsb           w15, [x8, x14]              // ctx = q0

        sub             w14, w11, w12
        and             w14, w14, #0xFF
        ldrsb           w14, [x8, x14]              // q1
    .if \mode == 0 || \mode == 1
        add             w16, w14, w14, lsl #2       // 5*q1
        add             w14, w14, w16, lsl #1       // 11*q1
    .elseif \mode == 2 || \mode == 3
        add             w14, w14, w14, lsl #3       // 9*q1
    .else
        add             w14, w14, w14, lsl #2       // 5*q1
    .endif
        add             w15, w15, w14

    .if \mode == 0 || \mode == 1 || \mode == 2 || \mode == 3
        .if \sample_bytes == 2
        ldursh          w14, [x3, #2]               // RT
        .else
        ldur            w14, [x3, #4]               // RT
        .endif
        sub             w14, w12, w14
        and             w14, w14, #0xFF
        .if \mode == 0
        ldrsb           w14, [x8, x14]
        mov             w16, #121
        madd            w15, w14, w16, w15
        .elseif \mode == 2
        ldrsb           w14, [x8, x14]
        mov             w16, #81
        madd            w15, w14, w16, w15
        .else
        ldrsb           w11, [x9, x14]              // q2
            .if \sample_bytes == 2
        ldursh          w14, [x2, #-4]              // LL
            .else
        ldur            w14, [x2, #-8]              // LL
            .endif
        sub             w14, w14, w10
        and             w14, w14, #0xFF
        ldrsb           w14, [x9, x14]              // q3
        add             w14, w14, w14, lsl #2       // 5*q3
        add             w11, w11, w14
            .if \sample_bytes == 2
        ldrsh           w14, [x4]                   // TT
            .else
        ldr             w14, [x4]                   // TT
            .endif
        sub             w14, w14, w12
        and             w14, w14, #0xFF
        ldrsb           w14, [x9, x14]              // q4
        mov             w16, #25
        madd            w11, w14, w16, w11
            .if \mode == 1
        mov             w16, #121
            .else
        mov             w16, #81
            .endif
        madd            w15, w11, w16, w15
        .endif
    .endif

        cmp             w15, #0
        cneg            w15, w15, lt
        cneg            w13, w13, lt
        lsl             w13, w13, w7
        asr             w13, w13, w7
        strh            w15, [x0], #2
    .if \diff_bytes == 2
        strh            w13, [x1], #2
    .else
        str             w13, [x1], #4
    .endif
        add             x2, x2, #\sample_bytes
        add             x3, x3, #\sample_bytes
    .if \mode == 1 || \mode == 3
        add             x4, x4, #\sample_bytes
    .endif
        subs            w5, w5, #1
        b.ne            81b
89:
.endm

/*=============================================================================
 * row_pred_ctx_16_{0..5}_neon (bits <= 14, 16px/iter + 8px tail + scalar tail)
 * Args: x0=ctx, x1=diff, x2=src, x3=last, x4=last2, w5=w, w6=bits
 *=============================================================================*/
.macro row_pred_ctx_16_neon mode, tbl_main, tbl_sec, mult, mult2
function ff_ffv1_row_pred_ctx_16_\mode\()_neon, export=1
        mov             w7, #16
        sub             w7, w7, w6                  // sh = 16 - bits
        dup             v22.8h, w7                  // +sh
        neg             w7, w7
        dup             v23.8h, w7                  // -sh
        load_quant_consts \mode

        cmp             w5, #16
        b.lt            2f
1:
        ldur            q0, [x2, #-2]               // L_a
        ldur            q1, [x2, #14]               // L_b
        ldur            q2, [x3, #-2]               // LT_a
        ldur            q3, [x3, #14]               // LT_b
        ldp             q4, q5, [x3]                // T_a, T_b

        // d0 = (L - LT) & 0xFF -> v16.16b
        sub             v6.8h, v0.8h, v2.8h
        sub             v7.8h, v1.8h, v3.8h
        xtn             v16.8b, v6.8h
        xtn2            v16.16b, v7.8h

        // d1 = (LT - T) & 0xFF -> v17.16b
        sub             v6.8h, v2.8h, v4.8h
        sub             v7.8h, v3.8h, v5.8h
        xtn             v17.8b, v6.8h
        xtn2            v17.16b, v7.8h

        // median3 + diff -> v18, v19
        add             v6.8h, v0.8h, v4.8h
        add             v7.8h, v1.8h, v5.8h
        sub             v6.8h, v6.8h, v2.8h
        sub             v7.8h, v7.8h, v3.8h
        smin            v2.8h, v0.8h, v4.8h
        smax            v0.8h, v0.8h, v4.8h
        smin            v3.8h, v1.8h, v5.8h
        smax            v1.8h, v1.8h, v5.8h
        smax            v2.8h, v2.8h, v6.8h
        smax            v3.8h, v3.8h, v7.8h
        smin            v2.8h, v2.8h, v0.8h
        smin            v3.8h, v3.8h, v1.8h
        ldp             q0, q1, [x2]                // cur_a, cur_b
        sub             v18.8h, v0.8h, v2.8h        // diff_a
        sub             v19.8h, v1.8h, v3.8h        // diff_b

        quant_neon      v16, v0, v1, v2, \tbl_main
        quant_neon      v17, v0, v1, v2, \tbl_main
        combine_s01_neon v16, v17, v0, \mult

    .if \mult2 != 0
        ldur            q0, [x3, #2]                // RT_a
        ldur            q1, [x3, #18]               // RT_b
        sub             v6.8h, v4.8h, v0.8h
        sub             v7.8h, v5.8h, v1.8h
        xtn             v17.8b, v6.8h
        xtn2            v17.16b, v7.8h
        .if \mode == 1 || \mode == 3
        quant_neon      v17, v0, v1, v2, \tbl_sec
        ldp             q0, q1, [x4]                // TT_a, TT_b
        sub             v6.8h, v0.8h, v4.8h
        sub             v7.8h, v1.8h, v5.8h
        xtn             v20.8b, v6.8h
        xtn2            v20.16b, v7.8h
        quant_neon      v20, v0, v1, v2, \tbl_sec
        ldur            q0, [x2, #-4]               // LL_a
        ldur            q1, [x2, #12]               // LL_b
        ldur            q2, [x2, #-2]               // L_a
        ldur            q3, [x2, #14]               // L_b
        sub             v6.8h, v0.8h, v2.8h
        sub             v7.8h, v1.8h, v3.8h
        xtn             v21.8b, v6.8h
        xtn2            v21.16b, v7.8h
        quant_neon      v21, v0, v1, v2, \tbl_sec
        combine_s234_neon v17, v21, v20, v0
        .else
        quant_neon      v17, v0, v1, v2, \tbl_main
        .endif
    .endif

        sxtl            v0.8h,  v16.8b              // ctx_a = s01_a
        sxtl2           v1.8h,  v16.16b             // ctx_b = s01_b
    .if \mult2 != 0
        sxtl            v2.8h,  v17.8b              // s234_a
        sxtl2           v3.8h,  v17.16b             // s234_b
        mla             v0.8h,  v2.8h, v31.8h
        mla             v1.8h,  v3.8h, v31.8h
    .endif

        cmlt            v2.8h,  v0.8h, #0
        cmlt            v3.8h,  v1.8h, #0
        abs             v0.8h,  v0.8h
        abs             v1.8h,  v1.8h
        eor             v18.16b, v18.16b, v2.16b
        eor             v19.16b, v19.16b, v3.16b
        sub             v18.8h, v18.8h, v2.8h
        sub             v19.8h, v19.8h, v3.8h
        sshl            v18.8h, v18.8h, v22.8h
        sshl            v19.8h, v19.8h, v22.8h
        sshl            v18.8h, v18.8h, v23.8h
        sshl            v19.8h, v19.8h, v23.8h

        stp             q0,  q1,  [x0], #32
        stp             q18, q19, [x1], #32
        add             x2, x2, #32
        add             x3, x3, #32
    .if \mode == 1 || \mode == 3
        add             x4, x4, #32
    .endif
        sub             w5, w5, #16
        cmp             w5, #16
        b.ge            1b

2:
        cmp             w5, #8
        b.lt            80f
        ldur            q0, [x2, #-2]               // L
        ldur            q2, [x3, #-2]               // LT
        ldr             q4, [x3]                    // T

        sub             v6.8h, v0.8h, v2.8h
        xtn             v16.8b, v6.8h
        sub             v6.8h, v2.8h, v4.8h
        xtn             v17.8b, v6.8h

        add             v6.8h, v0.8h, v4.8h
        sub             v6.8h, v6.8h, v2.8h
        smin            v2.8h, v0.8h, v4.8h
        smax            v0.8h, v0.8h, v4.8h
        smax            v2.8h, v2.8h, v6.8h
        smin            v2.8h, v2.8h, v0.8h
        ldr             q0, [x2]
        sub             v18.8h, v0.8h, v2.8h        // diff

        quant_neon      v16, v0, v1, v2, \tbl_main
        quant_neon      v17, v0, v1, v2, \tbl_main
        combine_s01_neon v16, v17, v0, \mult

    .if \mult2 != 0
        ldur            q0, [x3, #2]                // RT
        sub             v6.8h, v4.8h, v0.8h
        xtn             v17.8b, v6.8h
        .if \mode == 1 || \mode == 3
        quant_neon      v17, v0, v1, v2, \tbl_sec
        ldr             q0, [x4]                    // TT
        sub             v6.8h, v0.8h, v4.8h
        xtn             v20.8b, v6.8h
        quant_neon      v20, v0, v1, v2, \tbl_sec
        ldur            q0, [x2, #-4]               // LL
        ldur            q2, [x2, #-2]               // L
        sub             v6.8h, v0.8h, v2.8h
        xtn             v21.8b, v6.8h
        quant_neon      v21, v0, v1, v2, \tbl_sec
        combine_s234_neon v17, v21, v20, v0
        .else
        quant_neon      v17, v0, v1, v2, \tbl_main
        .endif
    .endif

        sxtl            v0.8h, v16.8b
    .if \mult2 != 0
        sxtl            v2.8h, v17.8b
        mla             v0.8h, v2.8h, v31.8h
    .endif

        cmlt            v2.8h, v0.8h, #0
        abs             v0.8h, v0.8h
        eor             v18.16b, v18.16b, v2.16b
        sub             v18.8h, v18.8h, v2.8h
        sshl            v18.8h, v18.8h, v22.8h
        sshl            v18.8h, v18.8h, v23.8h

        str             q0,  [x0], #16
        str             q18, [x1], #16
        add             x2, x2, #16
        add             x3, x3, #16
    .if \mode == 1 || \mode == 3
        add             x4, x4, #16
    .endif
        sub             w5, w5, #8

        row_pred_ctx_scalar_neon 2, 2, \mode
        ret
endfunc
.endm

row_pred_ctx_16_neon 0, 11,  51,   11, 121
row_pred_ctx_16_neon 1, 11,  51,   11, 121
row_pred_ctx_16_neon 2, 910, 5103,  9,  81
row_pred_ctx_16_neon 3, 910, 5103,  9,  81
row_pred_ctx_16_neon 4, 5,   5,     5,   0
row_pred_ctx_16_neon 5, 510, 510,   5,   0

/*=============================================================================
 * row_pred_ctx_16_wide_{0..5}_neon (bits == 15/16, widened int32_t mid_pred)
 * 8px/iter + scalar tail
 *=============================================================================*/
.macro row_pred_ctx_16_wide_neon mode, tbl_main, tbl_sec, mult, mult2
function ff_ffv1_row_pred_ctx_16_wide_\mode\()_neon, export=1
        mov             w7, #32
        sub             w7, w7, w6                  // sh32 = 32 - bits
        dup             v22.4s, w7
        neg             w7, w7
        dup             v23.4s, w7
        load_quant_consts \mode

        cmp             w5, #8
        b.lt            80f
1:
        ldur            q0, [x2, #-2]               // L (8h)
        ldur            q2, [x3, #-2]               // LT (8h)
        ldr             q4, [x3]                    // T (8h)

        sub             v6.8h, v0.8h, v2.8h
        xtn             v16.8b, v6.8h               // d0
        sub             v6.8h, v2.8h, v4.8h
        xtn             v17.8b, v6.8h               // d1

        // Widened int32_t mid_pred + diff -> v18 (px 0..3), v19 (px 4..7)
        sxtl            v1.4s, v0.4h                // L_lo
        sxtl2           v0.4s, v0.8h                // L_hi
        sxtl            v3.4s, v2.4h                // LT_lo
        sxtl2           v2.4s, v2.8h                // LT_hi
        sxtl            v5.4s, v4.4h                // T_lo
        sxtl2           v6.4s, v4.8h                // T_hi (keep v4 = T.8h!)

        add             v7.4s, v1.4s, v5.4s
        sub             v7.4s, v7.4s, v3.4s
        smin            v3.4s, v1.4s, v5.4s
        smax            v1.4s, v1.4s, v5.4s
        smax            v3.4s, v3.4s, v7.4s
        smin            v3.4s, v3.4s, v1.4s         // pred_lo

        add             v7.4s, v0.4s, v6.4s
        sub             v7.4s, v7.4s, v2.4s
        smin            v2.4s, v0.4s, v6.4s
        smax            v0.4s, v0.4s, v6.4s
        smax            v2.4s, v2.4s, v7.4s
        smin            v2.4s, v2.4s, v0.4s         // pred_hi

        ldr             q0, [x2]                    // cur (8h)
        sxtl            v1.4s, v0.4h
        sxtl2           v0.4s, v0.8h
        sub             v18.4s, v1.4s, v3.4s        // diff_lo
        sub             v19.4s, v0.4s, v2.4s        // diff_hi

        quant_neon      v16, v0, v1, v2, \tbl_main
        quant_neon      v17, v0, v1, v2, \tbl_main
        combine_s01_neon v16, v17, v0, \mult

    .if \mult2 != 0
        ldur            q0, [x3, #2]                // RT
        sub             v6.8h, v4.8h, v0.8h
        xtn             v17.8b, v6.8h
        .if \mode == 1 || \mode == 3
        quant_neon      v17, v0, v1, v2, \tbl_sec
        ldr             q0, [x4]                    // TT
        sub             v6.8h, v0.8h, v4.8h
        xtn             v20.8b, v6.8h
        quant_neon      v20, v0, v1, v2, \tbl_sec
        ldur            q0, [x2, #-4]               // LL
        ldur            q2, [x2, #-2]               // L
        sub             v6.8h, v0.8h, v2.8h
        xtn             v21.8b, v6.8h
        quant_neon      v21, v0, v1, v2, \tbl_sec
        combine_s234_neon v17, v21, v20, v0
        .else
        quant_neon      v17, v0, v1, v2, \tbl_main
        .endif
    .endif

        sxtl            v0.8h, v16.8b
    .if \mult2 != 0
        sxtl            v2.8h, v17.8b
        mla             v0.8h, v2.8h, v31.8h
    .endif

        cmlt            v1.8h, v0.8h, #0
        abs             v0.8h, v0.8h
        sxtl            v2.4s, v1.4h                // mask_lo
        sxtl2           v3.4s, v1.8h                // mask_hi

        eor             v18.16b, v18.16b, v2.16b
        eor             v19.16b, v19.16b, v3.16b
        sub             v18.4s, v18.4s, v2.4s
        sub             v19.4s, v19.4s, v3.4s
        sshl            v18.4s, v18.4s, v22.4s
        sshl            v19.4s, v19.4s, v22.4s
        sshl            v18.4s, v18.4s, v23.4s
        sshl            v19.4s, v19.4s, v23.4s
        xtn             v18.4h, v18.4s
        xtn2            v18.8h, v19.4s

        str             q0,  [x0], #16
        str             q18, [x1], #16
        add             x2, x2, #16
        add             x3, x3, #16
    .if \mode == 1 || \mode == 3
        add             x4, x4, #16
    .endif
        sub             w5, w5, #8
        cmp             w5, #8
        b.ge            1b

        row_pred_ctx_scalar_neon 2, 2, \mode
        ret
endfunc
.endm

row_pred_ctx_16_wide_neon 0, 11,  51,   11, 121
row_pred_ctx_16_wide_neon 1, 11,  51,   11, 121
row_pred_ctx_16_wide_neon 2, 910, 5103,  9,  81
row_pred_ctx_16_wide_neon 3, 910, 5103,  9,  81
row_pred_ctx_16_wide_neon 4, 5,   5,     5,   0
row_pred_ctx_16_wide_neon 5, 510, 510,   5,   0

/*=============================================================================
 * row_pred_ctx_32_{0..5}_neon (int32_t samples -> int16_t ctx, int32_t diff)
 * 8px/iter + scalar tail
 *=============================================================================*/
.macro row_pred_ctx_32_neon mode, tbl_main, tbl_sec, mult, mult2
function ff_ffv1_row_pred_ctx_32_\mode\()_neon, export=1
        mov             w7, #32
        sub             w7, w7, w6                  // sh = 32 - bits
        dup             v22.4s, w7
        neg             w7, w7
        dup             v23.4s, w7
        load_quant_consts \mode

        cmp             w5, #8
        b.lt            80f
1:
        ldur            q0, [x2, #-4]               // L_a
        ldur            q1, [x2, #12]               // L_b
        ldur            q2, [x3, #-4]               // LT_a
        ldur            q3, [x3, #12]               // LT_b
        ldp             q4, q5, [x3]                // T_a, T_b

        // d0 = (L - LT) & 0xFF -> v16.8b
        sub             v6.4s, v0.4s, v2.4s
        sub             v7.4s, v1.4s, v3.4s
        xtn             v6.4h, v6.4s
        xtn2            v6.8h, v7.4s
        xtn             v16.8b, v6.8h

        // d1 = (LT - T) & 0xFF -> v17.8b
        sub             v6.4s, v2.4s, v4.4s
        sub             v7.4s, v3.4s, v5.4s
        xtn             v6.4h, v6.4s
        xtn2            v6.8h, v7.4s
        xtn             v17.8b, v6.8h

        // median3 + diff -> v18, v19
        add             v6.4s, v0.4s, v4.4s
        add             v7.4s, v1.4s, v5.4s
        sub             v6.4s, v6.4s, v2.4s
        sub             v7.4s, v7.4s, v3.4s
        smin            v2.4s, v0.4s, v4.4s
        smax            v0.4s, v0.4s, v4.4s
        smin            v3.4s, v1.4s, v5.4s
        smax            v1.4s, v1.4s, v5.4s
        smax            v2.4s, v2.4s, v6.4s
        smax            v3.4s, v3.4s, v7.4s
        smin            v2.4s, v2.4s, v0.4s
        smin            v3.4s, v3.4s, v1.4s
        ldp             q0, q1, [x2]                // cur_a, cur_b
        sub             v18.4s, v0.4s, v2.4s        // diff_a
        sub             v19.4s, v1.4s, v3.4s        // diff_b

        quant_neon      v16, v0, v1, v2, \tbl_main
        quant_neon      v17, v0, v1, v2, \tbl_main
        combine_s01_neon v16, v17, v0, \mult

    .if \mult2 != 0
        ldur            q0, [x3, #4]                // RT_a
        ldur            q1, [x3, #20]               // RT_b
        sub             v6.4s, v4.4s, v0.4s
        sub             v7.4s, v5.4s, v1.4s
        xtn             v6.4h, v6.4s
        xtn2            v6.8h, v7.4s
        xtn             v17.8b, v6.8h
        .if \mode == 1 || \mode == 3
        quant_neon      v17, v0, v1, v2, \tbl_sec
        ldp             q0, q1, [x4]                // TT_a, TT_b
        sub             v6.4s, v0.4s, v4.4s
        sub             v7.4s, v1.4s, v5.4s
        xtn             v6.4h, v6.4s
        xtn2            v6.8h, v7.4s
        xtn             v20.8b, v6.8h
        quant_neon      v20, v0, v1, v2, \tbl_sec
        ldur            q0, [x2, #-8]               // LL_a
        ldur            q1, [x2, #8]                // LL_b
        ldur            q2, [x2, #-4]               // L_a
        ldur            q3, [x2, #12]               // L_b
        sub             v6.4s, v0.4s, v2.4s
        sub             v7.4s, v1.4s, v3.4s
        xtn             v6.4h, v6.4s
        xtn2            v6.8h, v7.4s
        xtn             v21.8b, v6.8h
        quant_neon      v21, v0, v1, v2, \tbl_sec
        combine_s234_neon v17, v21, v20, v0
        .else
        quant_neon      v17, v0, v1, v2, \tbl_main
        .endif
    .endif

        sxtl            v0.8h, v16.8b
    .if \mult2 != 0
        sxtl            v2.8h, v17.8b
        mla             v0.8h, v2.8h, v31.8h
    .endif

        cmlt            v1.8h, v0.8h, #0
        abs             v0.8h, v0.8h
        sxtl            v2.4s, v1.4h
        sxtl2           v3.4s, v1.8h
        eor             v18.16b, v18.16b, v2.16b
        eor             v19.16b, v19.16b, v3.16b
        sub             v18.4s, v18.4s, v2.4s
        sub             v19.4s, v19.4s, v3.4s
        sshl            v18.4s, v18.4s, v22.4s
        sshl            v19.4s, v19.4s, v22.4s
        sshl            v18.4s, v18.4s, v23.4s
        sshl            v19.4s, v19.4s, v23.4s

        str             q0,  [x0], #16
        stp             q18, q19, [x1], #32
        add             x2, x2, #32
        add             x3, x3, #32
    .if \mode == 1 || \mode == 3
        add             x4, x4, #32
    .endif
        sub             w5, w5, #8
        cmp             w5, #8
        b.ge            1b

        row_pred_ctx_scalar_neon 4, 4, \mode
        ret
endfunc
.endm

row_pred_ctx_32_neon 0, 11,  51,   11, 121
row_pred_ctx_32_neon 1, 11,  51,   11, 121
row_pred_ctx_32_neon 2, 910, 5103,  9,  81
row_pred_ctx_32_neon 3, 910, 5103,  9,  81
row_pred_ctx_32_neon 4, 5,   5,     5,   0
row_pred_ctx_32_neon 5, 510, 510,   5,   0

/*=============================================================================
 * load_line_8_neon (64px/iter + 32px + 16px + scalar)
 *=============================================================================*/
function ff_ffv1_load_line_8_neon, export=1
        cmp             w2, #64
        b.lt            10f
1:
        ldp             q0, q1, [x1], #32
        ldp             q2, q3, [x1], #32
        uxtl            v4.8h,  v0.8b
        uxtl2           v5.8h,  v0.16b
        uxtl            v6.8h,  v1.8b
        uxtl2           v7.8h,  v1.16b
        uxtl            v16.8h, v2.8b
        uxtl2           v17.8h, v2.16b
        uxtl            v18.8h, v3.8b
        uxtl2           v19.8h, v3.16b
        stp             q4,  q5,  [x0], #32
        stp             q6,  q7,  [x0], #32
        stp             q16, q17, [x0], #32
        stp             q18, q19, [x0], #32
        sub             w2, w2, #64
        cmp             w2, #64
        b.ge            1b
10:
        cmp             w2, #32
        b.lt            2f
        ldp             q0, q1, [x1], #32
        uxtl            v2.8h,  v0.8b
        uxtl2           v3.8h,  v0.16b
        uxtl            v4.8h,  v1.8b
        uxtl2           v5.8h,  v1.16b
        stp             q2, q3, [x0], #32
        stp             q4, q5, [x0], #32
        sub             w2, w2, #32
2:
        cmp             w2, #16
        b.lt            3f
        ldr             q0, [x1], #16
        uxtl            v2.8h,  v0.8b
        uxtl2           v3.8h,  v0.16b
        stp             q2, q3, [x0], #32
        sub             w2, w2, #16
3:
        cmp             w2, #0
        b.le            5f
4:
        ldrb            w3, [x1], #1
        strh            w3, [x0], #2
        subs            w2, w2, #1
        b.ne            4b
5:
        ret
endfunc

function ff_ffv1_load_line_16_shift_neon, export=1
        neg             w4, w3
        dup             v7.8h, w4                   // -shift for logical right ushl
        cmp             w2, #16
        b.lt            2f
1:
        ldp             q0, q1, [x1], #32
        ushl            v0.8h, v0.8h, v7.8h
        ushl            v1.8h, v1.8h, v7.8h
        stp             q0, q1, [x0], #32
        sub             w2, w2, #16
        cmp             w2, #16
        b.ge            1b
2:
        cmp             w2, #8
        b.lt            3f
        ldr             q0, [x1], #16
        ushl            v0.8h, v0.8h, v7.8h
        str             q0, [x0], #16
        sub             w2, w2, #8
3:
        cmp             w2, #0
        b.le            5f
4:
        ldrh            w4, [x1], #2
        lsr             w4, w4, w3
        strh            w4, [x0], #2
        subs            w2, w2, #1
        b.ne            4b
5:
        ret
endfunc

/*=============================================================================
 * Forward RCT: ff_ffv1_rgb_rct_bgr0_16_neon
 * x0=dg, x1=db, x2=dr, x3=da, x4=src, w5=w, w6=by, w7=ry, [sp,#0]=offset
 * Hardware ld4 {v0.16b..v3.16b} deinterleaves 16 pixels/iter!
 *=============================================================================*/
function ff_ffv1_rgb_rct_bgr0_16_neon, export=1
        ldr             w8, [sp, #0]                // offset
        dup             v31.8h, w8                  // offset
        cmp             w6, #1
        b.ne            10f
        cmp             w7, #1
        b.ne            10f

        cmp             w5, #16
        b.lt            20f
1:
        ld4             {v0.16b, v1.16b, v2.16b, v3.16b}, [x4], #64 // B, G, R, A
        uxtl            v4.8h,  v0.8b               // B_lo
        uxtl2           v5.8h,  v0.16b              // B_hi
        uxtl            v6.8h,  v1.8b               // G_lo
        uxtl2           v7.8h,  v1.16b              // G_hi
        uxtl            v16.8h, v2.8b               // R_lo
        uxtl2           v17.8h, v2.16b              // R_hi
        cbz             x3, 2f
        uxtl            v18.8h, v3.8b               // A_lo
        uxtl2           v19.8h, v3.16b              // A_hi
        stp             q18, q19, [x3], #32
2:
        sub             v4.8h,  v4.8h,  v6.8h       // b -= g
        sub             v5.8h,  v5.8h,  v7.8h
        sub             v16.8h, v16.8h, v6.8h       // r -= g
        sub             v17.8h, v17.8h, v7.8h
        add             v20.8h, v4.8h,  v16.8h
        add             v21.8h, v5.8h,  v17.8h
        sshr            v20.8h, v20.8h, #2
        sshr            v21.8h, v21.8h, #2
        add             v6.8h,  v6.8h,  v20.8h      // g += (b + r) >> 2
        add             v7.8h,  v7.8h,  v21.8h
        add             v4.8h,  v4.8h,  v31.8h      // b += offset
        add             v5.8h,  v5.8h,  v31.8h
        add             v16.8h, v16.8h, v31.8h      // r += offset
        add             v17.8h, v17.8h, v31.8h
        stp             q6,  q7,  [x0], #32
        stp             q4,  q5,  [x1], #32
        stp             q16, q17, [x2], #32
        sub             w5, w5, #16
        cmp             w5, #16
        b.ge            1b
        b               20f

10:
        dup             v29.8h, w6                  // by
        dup             v30.8h, w7                  // ry
        cmp             w5, #16
        b.lt            20f
11:
        ld4             {v0.16b, v1.16b, v2.16b, v3.16b}, [x4], #64
        uxtl            v4.8h,  v0.8b
        uxtl2           v5.8h,  v0.16b
        uxtl            v6.8h,  v1.8b
        uxtl2           v7.8h,  v1.16b
        uxtl            v16.8h, v2.8b
        uxtl2           v17.8h, v2.16b
        cbz             x3, 12f
        uxtl            v18.8h, v3.8b
        uxtl2           v19.8h, v3.16b
        stp             q18, q19, [x3], #32
12:
        sub             v4.8h,  v4.8h,  v6.8h
        sub             v5.8h,  v5.8h,  v7.8h
        sub             v16.8h, v16.8h, v6.8h
        sub             v17.8h, v17.8h, v7.8h
        mul             v20.8h, v4.8h,  v29.8h
        mul             v21.8h, v5.8h,  v29.8h
        mla             v20.8h, v16.8h, v30.8h
        mla             v21.8h, v17.8h, v30.8h
        sshr            v20.8h, v20.8h, #2
        sshr            v21.8h, v21.8h, #2
        add             v6.8h,  v6.8h,  v20.8h
        add             v7.8h,  v7.8h,  v21.8h
        add             v4.8h,  v4.8h,  v31.8h
        add             v5.8h,  v5.8h,  v31.8h
        add             v16.8h, v16.8h, v31.8h
        add             v17.8h, v17.8h, v31.8h
        stp             q6,  q7,  [x0], #32
        stp             q4,  q5,  [x1], #32
        stp             q16, q17, [x2], #32
        sub             w5, w5, #16
        cmp             w5, #16
        b.ge            11b

20:
        cmp             w5, #0
        b.le            29f
21:
        ldrb            w9,  [x4], #1               // b
        ldrb            w10, [x4], #1               // g
        ldrb            w11, [x4], #1               // r
        ldrb            w12, [x4], #1               // a
        cbz             x3, 22f
        strh            w12, [x3], #2
22:
        sub             w9,  w9,  w10
        sub             w11, w11, w10
        mul             w12, w9,  w6
        madd            w12, w11, w7, w12
        add             w10, w10, w12, asr #2
        add             w9,  w9,  w8
        add             w11, w11, w8
        strh            w10, [x0], #2
        strh            w9,  [x1], #2
        strh            w11, [x2], #2
        subs            w5, w5, #1
        b.ne            21b
29:
        ret
endfunc

/*=============================================================================
 * Forward RCT: ff_ffv1_rgb_rct_planar_16_neon
 * x0=dg, x1=db, x2=dr, x3=sg, x4=sb, x5=sr, w6=w, w7=by,
 * stack: ry at [sp,#0], offset at [sp,#4] (__APPLE__) or [sp,#8] (AAPCS64)
 *=============================================================================*/
function ff_ffv1_rgb_rct_planar_16_neon, export=1
        ldr             w8, [sp, #0]                // ry
#ifdef __APPLE__
        ldr             w9, [sp, #4]                // offset
#else
        ldr             w9, [sp, #8]                // offset
#endif
        cmp             w7, #1
        b.ne            10f
        cmp             w8, #1
        b.ne            10f

        dup             v31.8h, w9
        cmp             w6, #8
        b.lt            20f
1:
        ldr             q0, [x3], #16               // g
        ldr             q1, [x4], #16               // b
        ldr             q2, [x5], #16               // r
        sub             v1.8h, v1.8h, v0.8h
        sub             v2.8h, v2.8h, v0.8h
        add             v3.8h, v1.8h, v2.8h
        sshr            v3.8h, v3.8h, #2
        add             v0.8h, v0.8h, v3.8h
        add             v1.8h, v1.8h, v31.8h
        add             v2.8h, v2.8h, v31.8h
        str             q0, [x0], #16
        str             q1, [x1], #16
        str             q2, [x2], #16
        sub             w6, w6, #8
        cmp             w6, #8
        b.ge            1b
        b               20f

10:
        // Widened int32_t general path (zero overflow up to 14-bit by=4)
        dup             v29.4s, w7                  // by
        dup             v30.4s, w8                  // ry
        dup             v31.4s, w9                  // offset
        cmp             w6, #8
        b.lt            20f
11:
        ldr             q0, [x3], #16
        ldr             q1, [x4], #16
        ldr             q2, [x5], #16
        uxtl            v3.4s,  v0.4h
        uxtl2           v4.4s,  v0.8h
        uxtl            v5.4s,  v1.4h
        uxtl2           v6.4s,  v1.8h
        uxtl            v16.4s, v2.4h
        uxtl2           v17.4s, v2.8h
        sub             v5.4s,  v5.4s,  v3.4s
        sub             v6.4s,  v6.4s,  v4.4s
        sub             v16.4s, v16.4s, v3.4s
        sub             v17.4s, v17.4s, v4.4s
        mul             v18.4s, v5.4s,  v29.4s
        mul             v19.4s, v6.4s,  v29.4s
        mla             v18.4s, v16.4s, v30.4s
        mla             v19.4s, v17.4s, v30.4s
        sshr            v18.4s, v18.4s, #2
        sshr            v19.4s, v19.4s, #2
        add             v3.4s,  v3.4s,  v18.4s
        add             v4.4s,  v4.4s,  v19.4s
        add             v5.4s,  v5.4s,  v31.4s
        add             v6.4s,  v6.4s,  v31.4s
        add             v16.4s, v16.4s, v31.4s
        add             v17.4s, v17.4s, v31.4s
        xtn             v0.4h,  v3.4s
        xtn2            v0.8h,  v4.4s
        xtn             v1.4h,  v5.4s
        xtn2            v1.8h,  v6.4s
        xtn             v2.4h,  v16.4s
        xtn2            v2.8h,  v17.4s
        str             q0, [x0], #16
        str             q1, [x1], #16
        str             q2, [x2], #16
        sub             w6, w6, #8
        cmp             w6, #8
        b.ge            11b

20:
        cmp             w6, #0
        b.le            29f
21:
        ldrh            w10, [x3], #2
        ldrh            w11, [x4], #2
        ldrh            w12, [x5], #2
        sub             w11, w11, w10
        sub             w12, w12, w10
        mul             w13, w11, w7
        madd            w13, w12, w8, w13
        add             w10, w10, w13, asr #2
        add             w11, w11, w9
        add             w12, w12, w9
        strh            w10, [x0], #2
        strh            w11, [x1], #2
        strh            w12, [x2], #2
        subs            w6, w6, #1
        b.ne            21b
29:
        ret
endfunc

/*=============================================================================
 * Forward RCT: ff_ffv1_rgb_rct_planar_32_neon (usubl + ssra + uaddw2!)
 *=============================================================================*/
function ff_ffv1_rgb_rct_planar_32_neon, export=1
        ldr             w8, [sp, #0]                // ry
#ifdef __APPLE__
        ldr             w9, [sp, #4]                // offset
#else
        ldr             w9, [sp, #8]                // offset
#endif
        dup             v31.4s, w9
        cmp             w7, #1
        b.ne            10f
        cmp             w8, #1
        b.ne            10f

        cmp             w6, #16
        b.lt            2f
1:
        ldp             q0, q20, [x3], #32          // g0, g1
        ldp             q1, q21, [x4], #32          // b0, b1
        ldp             q2, q22, [x5], #32          // r0, r1
        usubl           v5.4s,  v1.4h,  v0.4h       // b0_lo - g0_lo
        usubl2          v6.4s,  v1.8h,  v0.8h       // b0_hi - g0_hi
        usubl           v16.4s, v2.4h,  v0.4h       // r0_lo - g0_lo
        usubl2          v17.4s, v2.8h,  v0.8h       // r0_hi - g0_hi
        usubl           v25.4s, v21.4h, v20.4h      // b1_lo - g1_lo
        usubl2          v26.4s, v21.8h, v20.8h      // b1_hi - g1_hi
        usubl           v27.4s, v22.4h, v20.4h      // r1_lo - g1_lo
        usubl2          v28.4s, v22.8h, v20.8h      // r1_hi - g1_hi

        uxtl            v3.4s,  v0.4h               // g0_lo
        uxtl            v23.4s, v20.4h              // g1_lo
        add             v18.4s, v5.4s,  v16.4s
        add             v19.4s, v6.4s,  v17.4s
        add             v29.4s, v25.4s, v27.4s
        add             v30.4s, v26.4s, v28.4s
        ssra            v3.4s,  v18.4s, #2          // g0_lo += (b+r)>>2
        sshr            v19.4s, v19.4s, #2
        ssra            v23.4s, v29.4s, #2          // g1_lo += (b+r)>>2
        sshr            v30.4s, v30.4s, #2
        uaddw2          v4.4s,  v19.4s, v0.8h       // g0_hi += (b+r)>>2
        uaddw2          v24.4s, v30.4s, v20.8h      // g1_hi += (b+r)>>2

        add             v5.4s,  v5.4s,  v31.4s
        add             v6.4s,  v6.4s,  v31.4s
        add             v16.4s, v16.4s, v31.4s
        add             v17.4s, v17.4s, v31.4s
        add             v25.4s, v25.4s, v31.4s
        add             v26.4s, v26.4s, v31.4s
        add             v27.4s, v27.4s, v31.4s
        add             v28.4s, v28.4s, v31.4s

        stp             q3,  q4,  [x0], #32
        stp             q23, q24, [x0], #32
        stp             q5,  q6,  [x1], #32
        stp             q25, q26, [x1], #32
        stp             q16, q17, [x2], #32
        stp             q27, q28, [x2], #32
        sub             w6, w6, #16
        cmp             w6, #16
        b.ge            1b
2:
        cmp             w6, #8
        b.lt            20f
        ldr             q0, [x3], #16
        ldr             q1, [x4], #16
        ldr             q2, [x5], #16
        usubl           v5.4s,  v1.4h, v0.4h
        usubl2          v6.4s,  v1.8h, v0.8h
        usubl           v16.4s, v2.4h, v0.4h
        usubl2          v17.4s, v2.8h, v0.8h
        uxtl            v3.4s,  v0.4h
        add             v18.4s, v5.4s, v16.4s
        add             v19.4s, v6.4s, v17.4s
        ssra            v3.4s,  v18.4s, #2
        sshr            v19.4s, v19.4s, #2
        uaddw2          v4.4s,  v19.4s, v0.8h
        add             v5.4s,  v5.4s,  v31.4s
        add             v6.4s,  v6.4s,  v31.4s
        add             v16.4s, v16.4s, v31.4s
        add             v17.4s, v17.4s, v31.4s
        stp             q3,  q4,  [x0], #32
        stp             q5,  q6,  [x1], #32
        stp             q16, q17, [x2], #32
        sub             w6, w6, #8
        b               20f

10:
        dup             v29.4s, w7
        dup             v30.4s, w8
        cmp             w6, #8
        b.lt            20f
11:
        ldr             q0, [x3], #16
        ldr             q1, [x4], #16
        ldr             q2, [x5], #16
        uxtl            v3.4s,  v0.4h
        uxtl2           v4.4s,  v0.8h
        uxtl            v5.4s,  v1.4h
        uxtl2           v6.4s,  v1.8h
        uxtl            v16.4s, v2.4h
        uxtl2           v17.4s, v2.8h
        sub             v5.4s,  v5.4s,  v3.4s
        sub             v6.4s,  v6.4s,  v4.4s
        sub             v16.4s, v16.4s, v3.4s
        sub             v17.4s, v17.4s, v4.4s
        mul             v18.4s, v5.4s,  v29.4s
        mul             v19.4s, v6.4s,  v29.4s
        mla             v18.4s, v16.4s, v30.4s
        mla             v19.4s, v17.4s, v30.4s
        sshr            v18.4s, v18.4s, #2
        sshr            v19.4s, v19.4s, #2
        add             v3.4s,  v3.4s,  v18.4s
        add             v4.4s,  v4.4s,  v19.4s
        add             v5.4s,  v5.4s,  v31.4s
        add             v6.4s,  v6.4s,  v31.4s
        add             v16.4s, v16.4s, v31.4s
        add             v17.4s, v17.4s, v31.4s
        stp             q3,  q4,  [x0], #32
        stp             q5,  q6,  [x1], #32
        stp             q16, q17, [x2], #32
        sub             w6, w6, #8
        cmp             w6, #8
        b.ge            11b

20:
        cmp             w6, #0
        b.le            29f
21:
        ldrh            w10, [x3], #2
        ldrh            w11, [x4], #2
        ldrh            w12, [x5], #2
        sub             w11, w11, w10
        sub             w12, w12, w10
        mul             w13, w11, w7
        madd            w13, w12, w8, w13
        add             w10, w10, w13, asr #2
        add             w11, w11, w9
        add             w12, w12, w9
        str             w10, [x0], #4
        str             w11, [x1], #4
        str             w12, [x2], #4
        subs            w6, w6, #1
        b.ne            21b
29:
        ret
endfunc

/*=============================================================================
 * Forward RCT: ff_ffv1_rgb_rct_rgb48_32_neon (usubl + ssra + uaddw2!)
 *=============================================================================*/
function ff_ffv1_rgb_rct_rgb48_32_neon, export=1
        dup             v31.4s, w7
        cmp             w5, #1
        b.ne            10f
        cmp             w6, #1
        b.ne            10f

        cmp             w4, #16
        b.lt            2f
1:
        ld3             {v0.8h,  v1.8h,  v2.8h},  [x3], #48 // R0, G0, B0
        ld3             {v20.8h, v21.8h, v22.8h}, [x3], #48 // R1, G1, B1
        usubl           v5.4s,  v2.4h,  v1.4h       // B0_lo - G0_lo
        usubl2          v6.4s,  v2.8h,  v1.8h       // B0_hi - G0_hi
        usubl           v16.4s, v0.4h,  v1.4h       // R0_lo - G0_lo
        usubl2          v17.4s, v0.8h,  v1.8h       // R0_hi - G0_hi
        usubl           v25.4s, v22.4h, v21.4h      // B1_lo - G1_lo
        usubl2          v26.4s, v22.8h, v21.8h      // B1_hi - G1_hi
        usubl           v27.4s, v20.4h, v21.4h      // R1_lo - G1_lo
        usubl2          v28.4s, v20.8h, v21.8h      // R1_hi - G1_hi

        uxtl            v3.4s,  v1.4h
        uxtl            v23.4s, v21.4h
        add             v18.4s, v5.4s,  v16.4s
        add             v19.4s, v6.4s,  v17.4s
        add             v29.4s, v25.4s, v27.4s
        add             v30.4s, v26.4s, v28.4s
        ssra            v3.4s,  v18.4s, #2
        sshr            v19.4s, v19.4s, #2
        ssra            v23.4s, v29.4s, #2
        sshr            v30.4s, v30.4s, #2
        uaddw2          v4.4s,  v19.4s, v1.8h
        uaddw2          v24.4s, v30.4s, v21.8h

        add             v5.4s,  v5.4s,  v31.4s
        add             v6.4s,  v6.4s,  v31.4s
        add             v16.4s, v16.4s, v31.4s
        add             v17.4s, v17.4s, v31.4s
        add             v25.4s, v25.4s, v31.4s
        add             v26.4s, v26.4s, v31.4s
        add             v27.4s, v27.4s, v31.4s
        add             v28.4s, v28.4s, v31.4s

        stp             q3,  q4,  [x0], #32
        stp             q23, q24, [x0], #32
        stp             q5,  q6,  [x1], #32
        stp             q25, q26, [x1], #32
        stp             q16, q17, [x2], #32
        stp             q27, q28, [x2], #32
        sub             w4, w4, #16
        cmp             w4, #16
        b.ge            1b
2:
        cmp             w4, #8
        b.lt            20f
        ld3             {v0.8h, v1.8h, v2.8h}, [x3], #48
        usubl           v5.4s,  v2.4h, v1.4h
        usubl2          v6.4s,  v2.8h, v1.8h
        usubl           v16.4s, v0.4h, v1.4h
        usubl2          v17.4s, v0.8h, v1.8h
        uxtl            v3.4s,  v1.4h
        add             v18.4s, v5.4s, v16.4s
        add             v19.4s, v6.4s, v17.4s
        ssra            v3.4s,  v18.4s, #2
        sshr            v19.4s, v19.4s, #2
        uaddw2          v4.4s,  v19.4s, v1.8h
        add             v5.4s,  v5.4s,  v31.4s
        add             v6.4s,  v6.4s,  v31.4s
        add             v16.4s, v16.4s, v31.4s
        add             v17.4s, v17.4s, v31.4s
        stp             q3,  q4,  [x0], #32
        stp             q5,  q6,  [x1], #32
        stp             q16, q17, [x2], #32
        sub             w4, w4, #8
        b               20f

10:
        dup             v29.4s, w5
        dup             v30.4s, w6
        cmp             w4, #8
        b.lt            20f
11:
        ld3             {v0.8h, v1.8h, v2.8h}, [x3], #48
        uxtl            v3.4s,  v1.4h
        uxtl2           v4.4s,  v1.8h
        uxtl            v5.4s,  v2.4h
        uxtl2           v6.4s,  v2.8h
        uxtl            v16.4s, v0.4h
        uxtl2           v17.4s, v0.8h
        sub             v5.4s,  v5.4s,  v3.4s
        sub             v6.4s,  v6.4s,  v4.4s
        sub             v16.4s, v16.4s, v3.4s
        sub             v17.4s, v17.4s, v4.4s
        mul             v18.4s, v5.4s,  v29.4s
        mul             v19.4s, v6.4s,  v29.4s
        mla             v18.4s, v16.4s, v30.4s
        mla             v19.4s, v17.4s, v30.4s
        sshr            v18.4s, v18.4s, #2
        sshr            v19.4s, v19.4s, #2
        add             v3.4s,  v3.4s,  v18.4s
        add             v4.4s,  v4.4s,  v19.4s
        add             v5.4s,  v5.4s,  v31.4s
        add             v6.4s,  v6.4s,  v31.4s
        add             v16.4s, v16.4s, v31.4s
        add             v17.4s, v17.4s, v31.4s
        stp             q3,  q4,  [x0], #32
        stp             q5,  q6,  [x1], #32
        stp             q16, q17, [x2], #32
        sub             w4, w4, #8
        cmp             w4, #8
        b.ge            11b

20:
        cmp             w4, #0
        b.le            29f
21:
        ldrh            w8,  [x3], #2               // r
        ldrh            w9,  [x3], #2               // g
        ldrh            w10, [x3], #2               // b
        sub             w10, w10, w9
        sub             w8,  w8,  w9
        mul             w11, w10, w5
        madd            w11, w8,  w6, w11
        add             w9,  w9,  w11, asr #2
        add             w10, w10, w7
        add             w8,  w8,  w7
        str             w9,  [x0], #4
        str             w10, [x1], #4
        str             w8,  [x2], #4
        subs            w4, w4, #1
        b.ne            21b
29:
        ret
endfunc

/*=============================================================================
 * Forward RCT: ff_ffv1_rgb_rct_rgba64_32_neon (usubl + ssra + uaddw2!)
 *=============================================================================*/
function ff_ffv1_rgb_rct_rgba64_32_neon, export=1
        ldr             w8, [sp, #0]                // offset
        dup             v31.4s, w8
        cmp             w6, #1
        b.ne            10f
        cmp             w7, #1
        b.ne            10f

        cmp             w5, #16
        b.lt            3f
1:
        ld4             {v0.8h,  v1.8h,  v2.8h,  v3.8h},  [x4], #64 // R0,G0,B0,A0
        ld4             {v20.8h, v21.8h, v22.8h, v23.8h}, [x4], #64 // R1,G1,B1,A1
        cbz             x3, 2f
        uxtl            v18.4s, v3.4h
        uxtl2           v19.4s, v3.8h
        uxtl            v24.4s, v23.4h
        uxtl2           v25.4s, v23.8h
        stp             q18, q19, [x3], #32
        stp             q24, q25, [x3], #32
2:
        usubl           v6.4s,  v2.4h,  v1.4h       // B0_lo - G0_lo
        usubl2          v7.4s,  v2.8h,  v1.8h       // B0_hi - G0_hi
        usubl           v16.4s, v0.4h,  v1.4h       // R0_lo - G0_lo
        usubl2          v17.4s, v0.8h,  v1.8h       // R0_hi - G0_hi
        usubl           v26.4s, v22.4h, v21.4h      // B1_lo - G1_lo
        usubl2          v27.4s, v22.8h, v21.8h      // B1_hi - G1_hi
        usubl           v28.4s, v20.4h, v21.4h      // R1_lo - G1_lo
        usubl2          v29.4s, v20.8h, v21.8h      // R1_hi - G1_hi

        uxtl            v4.4s,  v1.4h
        uxtl            v24.4s, v21.4h
        add             v18.4s, v6.4s,  v16.4s
        add             v19.4s, v7.4s,  v17.4s
        add             v30.4s, v26.4s, v28.4s
        add             v20.4s, v27.4s, v29.4s
        ssra            v4.4s,  v18.4s, #2
        sshr            v19.4s, v19.4s, #2
        ssra            v24.4s, v30.4s, #2
        sshr            v20.4s, v20.4s, #2
        uaddw2          v5.4s,  v19.4s, v1.8h
        uaddw2          v25.4s, v20.4s, v21.8h

        add             v6.4s,  v6.4s,  v31.4s
        add             v7.4s,  v7.4s,  v31.4s
        add             v16.4s, v16.4s, v31.4s
        add             v17.4s, v17.4s, v31.4s
        add             v26.4s, v26.4s, v31.4s
        add             v27.4s, v27.4s, v31.4s
        add             v28.4s, v28.4s, v31.4s
        add             v29.4s, v29.4s, v31.4s

        stp             q4,  q5,  [x0], #32
        stp             q24, q25, [x0], #32
        stp             q6,  q7,  [x1], #32
        stp             q26, q27, [x1], #32
        stp             q16, q17, [x2], #32
        stp             q28, q29, [x2], #32
        sub             w5, w5, #16
        cmp             w5, #16
        b.ge            1b
3:
        cmp             w5, #8
        b.lt            20f
        ld4             {v0.8h, v1.8h, v2.8h, v3.8h}, [x4], #64
        cbz             x3, 4f
        uxtl            v18.4s, v3.4h
        uxtl2           v19.4s, v3.8h
        stp             q18, q19, [x3], #32
4:
        usubl           v6.4s,  v2.4h, v1.4h
        usubl2          v7.4s,  v2.8h, v1.8h
        usubl           v16.4s, v0.4h, v1.4h
        usubl2          v17.4s, v0.8h, v1.8h
        uxtl            v4.4s,  v1.4h
        add             v20.4s, v6.4s, v16.4s
        add             v21.4s, v7.4s, v17.4s
        ssra            v4.4s,  v20.4s, #2
        sshr            v21.4s, v21.4s, #2
        uaddw2          v5.4s,  v21.4s, v1.8h
        add             v6.4s,  v6.4s,  v31.4s
        add             v7.4s,  v7.4s,  v31.4s
        add             v16.4s, v16.4s, v31.4s
        add             v17.4s, v17.4s, v31.4s
        stp             q4,  q5,  [x0], #32
        stp             q6,  q7,  [x1], #32
        stp             q16, q17, [x2], #32
        sub             w5, w5, #8
        b               20f

10:
        dup             v29.4s, w6
        dup             v30.4s, w7
        cmp             w5, #8
        b.lt            20f
11:
        ld4             {v0.8h, v1.8h, v2.8h, v3.8h}, [x4], #64
        uxtl            v4.4s,  v1.4h
        uxtl2           v5.4s,  v1.8h
        uxtl            v6.4s,  v2.4h
        uxtl2           v7.4s,  v2.8h
        uxtl            v16.4s, v0.4h
        uxtl2           v17.4s, v0.8h
        cbz             x3, 12f
        uxtl            v18.4s, v3.4h
        uxtl2           v19.4s, v3.8h
        stp             q18, q19, [x3], #32
12:
        sub             v6.4s,  v6.4s,  v4.4s
        sub             v7.4s,  v7.4s,  v5.4s
        sub             v16.4s, v16.4s, v4.4s
        sub             v17.4s, v17.4s, v5.4s
        mul             v20.4s, v6.4s,  v29.4s
        mul             v21.4s, v7.4s,  v29.4s
        mla             v20.4s, v16.4s, v30.4s
        mla             v21.4s, v17.4s, v30.4s
        sshr            v20.4s, v20.4s, #2
        sshr            v21.4s, v21.4s, #2
        add             v4.4s,  v4.4s,  v20.4s
        add             v5.4s,  v5.4s,  v21.4s
        add             v6.4s,  v6.4s,  v31.4s
        add             v7.4s,  v7.4s,  v31.4s
        add             v16.4s, v16.4s, v31.4s
        add             v17.4s, v17.4s, v31.4s
        stp             q4,  q5,  [x0], #32
        stp             q6,  q7,  [x1], #32
        stp             q16, q17, [x2], #32
        sub             w5, w5, #8
        cmp             w5, #8
        b.ge            11b

20:
        cmp             w5, #0
        b.le            29f
21:
        ldrh            w9,  [x4], #2               // r
        ldrh            w10, [x4], #2               // g
        ldrh            w11, [x4], #2               // b
        ldrh            w12, [x4], #2               // a
        cbz             x3, 22f
        str             w12, [x3], #4
22:
        sub             w11, w11, w10
        sub             w9,  w9,  w10
        mul             w12, w11, w6
        madd            w12, w9,  w7, w12
        add             w10, w10, w12, asr #2
        add             w11, w11, w8
        add             w9,  w9,  w8
        str             w10, [x0], #4
        str             w11, [x1], #4
        str             w9,  [x2], #4
        subs            w5, w5, #1
        b.ne            21b
29:
        ret
endfunc

/*=============================================================================
 * FFV1 v4 RCT 15-candidate search: ff_ffv1_rct_search_line_neon
 * x0=stat[15], x1=bg, x2=bb, x3=br, w4=w
 * 8px/iter (2x 4s interleaved across all 4 NEON ALU pipes!)
 * ALL 15 accumulators pinned in v8..v22 (save d8..d15 once).
 *=============================================================================*/
.macro hsum_add_stat reg, idx
        addv            s0, \reg\().4s
        fmov            w5, s0
        ldr             w6, [x0, #(\idx * 4)]
        add             w6, w6, w5
        str             w6, [x0, #(\idx * 4)]
.endm

.macro scalar_cand_neon expr_reg, idx
        add             w9, w5, \expr_reg, asr #2
        cmp             w9, #0
        cneg            w9, w9, lt
        ldr             w10, [x0, #(\idx * 4)]
        add             w10, w10, w9
        str             w10, [x0, #(\idx * 4)]
.endm

function ff_ffv1_rct_search_line_neon, export=1
        cmp             w4, #8
        b.lt            10f

        stp             d8,  d9,  [sp, #-64]!
        stp             d10, d11, [sp, #16]
        stp             d12, d13, [sp, #32]
        stp             d14, d15, [sp, #48]

        movi            v8.4s,  #0
        movi            v9.4s,  #0
        movi            v10.4s, #0
        movi            v11.4s, #0
        movi            v12.4s, #0
        movi            v13.4s, #0
        movi            v14.4s, #0
        movi            v15.4s, #0
        movi            v16.4s, #0
        movi            v17.4s, #0
        movi            v18.4s, #0
        movi            v19.4s, #0
        movi            v20.4s, #0
        movi            v21.4s, #0
        movi            v22.4s, #0

1:
        ldp             q0, q3, [x1], #32           // bg_a, bg_b
        ldp             q1, q4, [x2], #32           // bb_a, bb_b
        ldp             q2, q5, [x3], #32           // br_a, br_b
        add             v6.4s,  v1.4s,  v2.4s       // rb_a = br_a + bb_a
        add             v7.4s,  v4.4s,  v5.4s       // rb_b = br_b + bb_b

        // Wave A: candidates 0, 1, 2, 3 using zero-cycle mov + ssra!
        abs             v24.4s, v0.4s
        abs             v25.4s, v3.4s
        mov             v26.16b, v0.16b
        mov             v27.16b, v3.16b
        mov             v28.16b, v0.16b
        mov             v29.16b, v3.16b
        mov             v30.16b, v0.16b
        mov             v31.16b, v3.16b
        ssra            v26.4s, v6.4s,  #2
        ssra            v27.4s, v7.4s,  #2
        ssra            v28.4s, v6.4s,  #1
        ssra            v29.4s, v7.4s,  #1
        ssra            v30.4s, v1.4s,  #1
        ssra            v31.4s, v4.4s,  #1
        add             v24.4s, v24.4s, v25.4s
        abs             v26.4s, v26.4s
        abs             v27.4s, v27.4s
        abs             v28.4s, v28.4s
        abs             v29.4s, v29.4s
        abs             v30.4s, v30.4s
        abs             v31.4s, v31.4s
        add             v8.4s,  v8.4s,  v24.4s      // 0: |bg|
        add             v26.4s, v26.4s, v27.4s
        add             v28.4s, v28.4s, v29.4s
        add             v30.4s, v30.4s, v31.4s
        add             v9.4s,  v9.4s,  v26.4s      // 1: {1,1}
        add             v10.4s, v10.4s, v28.4s      // 2: {2,2}
        add             v11.4s, v11.4s, v30.4s      // 3: {0,2}

        // Wave B: candidates 4, 5, 6, 13, 14 (mov + ssra!)
        mov             v24.16b, v0.16b
        mov             v25.16b, v3.16b
        add             v26.4s, v0.4s,  v2.4s
        add             v27.4s, v3.4s,  v5.4s
        add             v28.4s, v0.4s,  v1.4s
        add             v29.4s, v3.4s,  v4.4s
        mov             v30.16b, v0.16b
        mov             v31.16b, v3.16b
        ssra            v24.4s, v2.4s,  #1
        ssra            v25.4s, v5.4s,  #1
        ssra            v30.4s, v1.4s,  #2
        ssra            v31.4s, v4.4s,  #2
        abs             v26.4s, v26.4s
        abs             v27.4s, v27.4s
        abs             v28.4s, v28.4s
        abs             v29.4s, v29.4s
        abs             v24.4s, v24.4s
        abs             v25.4s, v25.4s
        abs             v30.4s, v30.4s
        abs             v31.4s, v31.4s
        add             v26.4s, v26.4s, v27.4s
        add             v28.4s, v28.4s, v29.4s
        add             v24.4s, v24.4s, v25.4s
        add             v30.4s, v30.4s, v31.4s
        add             v12.4s, v12.4s, v24.4s      // 4: {2,0}
        add             v13.4s, v13.4s, v26.4s      // 5: {4,0}
        add             v14.4s, v14.4s, v28.4s      // 6: {0,4}
        add             v21.4s, v21.4s, v30.4s      // 13: {0,1}

        mov             v24.16b, v0.16b
        mov             v25.16b, v3.16b
        ssra            v24.4s, v2.4s,  #2
        ssra            v25.4s, v5.4s,  #2
        add             v6.4s,  v1.4s,  v1.4s       // b2_a
        add             v7.4s,  v4.4s,  v4.4s       // b2_b
        add             v26.4s, v2.4s,  v2.4s       // r2_a
        add             v27.4s, v5.4s,  v5.4s       // r2_b
        add             v28.4s, v6.4s,  v1.4s       // b3_a
        add             v29.4s, v7.4s,  v4.4s       // b3_b
        add             v30.4s, v26.4s, v2.4s       // r3_a
        add             v31.4s, v27.4s, v5.4s       // r3_b
        abs             v24.4s, v24.4s
        abs             v25.4s, v25.4s
        add             v24.4s, v24.4s, v25.4s
        add             v22.4s, v22.4s, v24.4s      // 14: {1,0}

        // Wave C: candidates 7, 8a, 11, 12 (mov + ssra!)
        add             v24.4s, v2.4s,  v6.4s       // br + 2*bb (a)
        add             v25.4s, v5.4s,  v7.4s       // br + 2*bb (b)
        add             v6.4s,  v26.4s, v1.4s       // 2*br + bb (a)
        add             v7.4s,  v27.4s, v4.4s       // 2*br + bb (b)
        mov             v26.16b, v0.16b
        mov             v27.16b, v3.16b
        mov             v23.16b, v0.16b
        ssra            v26.4s, v28.4s, #2          // bg + (3*bb)>>2 (a)
        ssra            v27.4s, v29.4s, #2          // bg + (3*bb)>>2 (b)
        ssra            v23.4s, v30.4s, #2          // bg + (3*br)>>2 (a)
        sshr            v24.4s, v24.4s, #2
        sshr            v25.4s, v25.4s, #2
        sshr            v6.4s,  v6.4s,  #2
        sshr            v7.4s,  v7.4s,  #2
        add             v24.4s, v24.4s, v0.4s
        add             v25.4s, v25.4s, v3.4s
        add             v6.4s,  v6.4s,  v0.4s
        add             v7.4s,  v7.4s,  v3.4s
        abs             v26.4s, v26.4s
        abs             v27.4s, v27.4s
        abs             v23.4s, v23.4s
        abs             v24.4s, v24.4s
        abs             v25.4s, v25.4s
        abs             v6.4s,  v6.4s
        abs             v7.4s,  v7.4s
        add             v26.4s, v26.4s, v27.4s
        add             v24.4s, v24.4s, v25.4s
        add             v6.4s,  v6.4s,  v7.4s
        add             v15.4s, v15.4s, v26.4s      // 7: {0,3}
        add             v19.4s, v19.4s, v24.4s      // 11: {1,2}
        add             v20.4s, v20.4s, v6.4s       // 12: {2,1}

        // Wave D: candidate 8b + candidates 9, 10 (mov + ssra!)
        mov             v27.16b, v3.16b
        add             v24.4s, v30.4s, v1.4s       // 3*br + bb (a)
        add             v25.4s, v31.4s, v4.4s       // 3*br + bb (b)
        add             v26.4s, v2.4s,  v28.4s      // br + 3*bb (a)
        add             v28.4s, v5.4s,  v29.4s      // br + 3*bb (b)
        ssra            v27.4s, v31.4s, #2          // bg + (3*br)>>2 (b)
        mov             v29.16b, v0.16b
        mov             v30.16b, v3.16b
        mov             v31.16b, v0.16b
        mov             v6.16b,  v3.16b
        ssra            v29.4s, v24.4s, #2
        ssra            v30.4s, v25.4s, #2
        ssra            v31.4s, v26.4s, #2
        ssra            v6.4s,  v28.4s, #2
        abs             v27.4s, v27.4s
        abs             v29.4s, v29.4s
        abs             v30.4s, v30.4s
        abs             v31.4s, v31.4s
        abs             v6.4s,  v6.4s
        add             v23.4s, v23.4s, v27.4s
        add             v29.4s, v29.4s, v30.4s
        add             v31.4s, v31.4s, v6.4s
        add             v16.4s, v16.4s, v23.4s      // 8: {3,0}
        add             v17.4s, v17.4s, v29.4s      // 9: {3,1}
        add             v18.4s, v18.4s, v31.4s      // 10: {1,3}

        sub             w4, w4, #8
        cmp             w4, #8
        b.ge            1b

        hsum_add_stat   v8,  0
        hsum_add_stat   v9,  1
        hsum_add_stat   v10, 2
        hsum_add_stat   v11, 3
        hsum_add_stat   v12, 4
        hsum_add_stat   v13, 5
        hsum_add_stat   v14, 6
        hsum_add_stat   v15, 7
        hsum_add_stat   v16, 8
        hsum_add_stat   v17, 9
        hsum_add_stat   v18, 10
        hsum_add_stat   v19, 11
        hsum_add_stat   v20, 12
        hsum_add_stat   v21, 13
        hsum_add_stat   v22, 14

        ldp             d14, d15, [sp, #48]
        ldp             d12, d13, [sp, #32]
        ldp             d10, d11, [sp, #16]
        ldp             d8,  d9,  [sp], #64

10:
        cmp             w4, #0
        b.le            19f
11:
        ldr             w5, [x1], #4                // g
        ldr             w6, [x2], #4                // b
        ldr             w7, [x3], #4                // r
        // 0: |g|
        cmp             w5, #0
        cneg            w9, w5, lt
        ldr             w10, [x0, #0]
        add             w10, w10, w9
        str             w10, [x0, #0]
        // 1: {1,1}
        add             w8, w7, w6
        scalar_cand_neon w8, 1
        // 2: {2,2}
        lsl             w8, w8, #1
        scalar_cand_neon w8, 2
        // 3: {0,2}
        lsl             w8, w6, #1
        scalar_cand_neon w8, 3
        // 4: {2,0}
        lsl             w8, w7, #1
        scalar_cand_neon w8, 4
        // 5: {4,0}
        add             w9, w5, w7
        cmp             w9, #0
        cneg            w9, w9, lt
        ldr             w10, [x0, #20]
        add             w10, w10, w9
        str             w10, [x0, #20]
        // 6: {0,4}
        add             w9, w5, w6
        cmp             w9, #0
        cneg            w9, w9, lt
        ldr             w10, [x0, #24]
        add             w10, w10, w9
        str             w10, [x0, #24]
        // 7: {0,3}
        add             w8, w6, w6, lsl #1
        scalar_cand_neon w8, 7
        // 8: {3,0}
        add             w11, w7, w7, lsl #1
        scalar_cand_neon w11, 8
        // 9: {3,1}
        add             w12, w11, w6
        scalar_cand_neon w12, 9
        // 10: {1,3}
        add             w12, w8, w7
        scalar_cand_neon w12, 10
        // 11: {1,2}
        add             w12, w7, w6, lsl #1
        scalar_cand_neon w12, 11
        // 12: {2,1}
        add             w12, w6, w7, lsl #1
        scalar_cand_neon w12, 12
        // 13: {0,1}
        scalar_cand_neon w6, 13
        // 14: {1,0}
        scalar_cand_neon w7, 14

        subs            w4, w4, #1
        b.ne            11b
19:
        ret
endfunc
