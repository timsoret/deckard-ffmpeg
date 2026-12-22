/*
 * AArch64 NEON 10-bit & 12-bit Simple IDCT (DNxHD / DNxHR HQX / 444)
 *
 * Copyright (c) 2026 Tim Soret / Deckard Player contributors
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

const simple_idct10_consts, align=4
        .short 22725, 21407, 19265, 16384, 12873, 8867, 4520, 0
        .word  2048, 262144, 0, 1023
endconst

const simple_idct12_consts, align=4
        .word  45451, 42813, 38531, 32767
        .word  25746, 17734,  9041, 32768
        .word  65534,     0,     0,  4095
endconst

.macro smull1 a, b, c
        smull           \a, \b, \c
.endm
.macro smlal1 a, b, c
        smlal           \a, \b, \c
.endm
.macro smlsl1 a, b, c
        smlsl           \a, \b, \c
.endm
.macro xtn1 a, b
        xtn             \a, \b
.endm
.macro sqxtun1 a, b
        sqxtun          \a, \b
.endm
.macro shrn1 a, b, c
        shrn            \a, \b, \c
.endm
.macro sxtl1 a, b
        sxtl            \a, \b
.endm

.macro TRANSPOSE_8X8 r0, r1, r2, r3, r4, r5, r6, r7, t0, t1, t2, t3, t4, t5, t6, t7
        trn1            \t0\().8h, \r0\().8h, \r1\().8h
        trn2            \t1\().8h, \r0\().8h, \r1\().8h
        trn1            \t2\().8h, \r2\().8h, \r3\().8h
        trn2            \t3\().8h, \r2\().8h, \r3\().8h
        trn1            \t4\().8h, \r4\().8h, \r5\().8h
        trn2            \t5\().8h, \r4\().8h, \r5\().8h
        trn1            \t6\().8h, \r6\().8h, \r7\().8h
        trn2            \t7\().8h, \r6\().8h, \r7\().8h

        trn1            \r0\().4s, \t0\().4s, \t2\().4s
        trn2            \r2\().4s, \t0\().4s, \t2\().4s
        trn1            \r1\().4s, \t1\().4s, \t3\().4s
        trn2            \r3\().4s, \t1\().4s, \t3\().4s
        trn1            \r4\().4s, \t4\().4s, \t6\().4s
        trn2            \r6\().4s, \t4\().4s, \t6\().4s
        trn1            \r5\().4s, \t5\().4s, \t7\().4s
        trn2            \r7\().4s, \t5\().4s, \t7\().4s

        trn1            \t0\().2d, \r0\().2d, \r4\().2d
        trn2            \t4\().2d, \r0\().2d, \r4\().2d
        trn1            \t1\().2d, \r1\().2d, \r5\().2d
        trn2            \t5\().2d, \r1\().2d, \r5\().2d
        trn1            \t2\().2d, \r2\().2d, \r6\().2d
        trn2            \t6\().2d, \r2\().2d, \r6\().2d
        trn1            \t3\().2d, \r3\().2d, \r7\().2d
        trn2            \t7\().2d, \r3\().2d, \r7\().2d
.endm

/*
 * 10-bit 1D Simple IDCT half-pass (4 lanes: low .4h or high .8h).
 * Exact bit-for-bit match to ff_simple_idct_put_int16_10bit (ROW_SHIFT=12, COL_SHIFT=19).
 * Inputs: v16..v23 (x0..x7), v0.8h = [W1..W7, 0], v1.4s = bias
 * Outputs: v24..v31
 */
.macro SIDCT10_PASS_HALF m_suf, lane, mode
        mov             v2.16b, v1.16b
        smlal\m_suf     v2.4s,  v16\lane, v0.h[3]
        smull\m_suf     v3.4s,  v18\lane, v0.h[1]
        smull\m_suf     v4.4s,  v18\lane, v0.h[5]
        add             v8.4s,  v2.4s, v3.4s
        add             v9.4s,  v2.4s, v4.4s
        sub             v10.4s, v2.4s, v4.4s
        sub             v11.4s, v2.4s, v3.4s

        smull\m_suf     v2.4s,  v20\lane, v0.h[3]
        smull\m_suf     v3.4s,  v22\lane, v0.h[5]
        smull\m_suf     v4.4s,  v22\lane, v0.h[1]
        add             v5.4s,  v2.4s, v3.4s
        sub             v6.4s,  v2.4s, v3.4s
        add             v7.4s,  v2.4s, v4.4s
        sub             v2.4s,  v2.4s, v4.4s
        add             v8.4s,  v8.4s,  v5.4s
        sub             v9.4s,  v9.4s,  v7.4s
        sub             v10.4s, v10.4s, v2.4s
        add             v11.4s, v11.4s, v6.4s

        smull\m_suf     v12.4s, v17\lane, v0.h[0]
        smull\m_suf     v13.4s, v17\lane, v0.h[2]
        smull\m_suf     v14.4s, v17\lane, v0.h[4]
        smull\m_suf     v15.4s, v17\lane, v0.h[6]

        smlal\m_suf     v12.4s, v19\lane, v0.h[2]
        smlsl\m_suf     v13.4s, v19\lane, v0.h[6]
        smlsl\m_suf     v14.4s, v19\lane, v0.h[0]
        smlsl\m_suf     v15.4s, v19\lane, v0.h[4]

        smlal\m_suf     v12.4s, v21\lane, v0.h[4]
        smlsl\m_suf     v13.4s, v21\lane, v0.h[0]
        smlal\m_suf     v14.4s, v21\lane, v0.h[6]
        smlal\m_suf     v15.4s, v21\lane, v0.h[2]

        smlal\m_suf     v12.4s, v23\lane, v0.h[6]
        smlsl\m_suf     v13.4s, v23\lane, v0.h[4]
        smlal\m_suf     v14.4s, v23\lane, v0.h[2]
        smlsl\m_suf     v15.4s, v23\lane, v0.h[0]

        add             v2.4s,  v8.4s,  v12.4s
        sub             v3.4s,  v8.4s,  v12.4s
        add             v4.4s,  v9.4s,  v13.4s
        sub             v5.4s,  v9.4s,  v13.4s
        add             v6.4s,  v10.4s, v14.4s
        sub             v7.4s,  v10.4s, v14.4s
        add             v8.4s,  v11.4s, v15.4s
        sub             v9.4s,  v11.4s, v15.4s

.if \mode == 0
        // Row pass: >> 12, truncate to int16_t
        shrn\m_suf      v24\lane, v2.4s,  #12
        shrn\m_suf      v31\lane, v3.4s,  #12
        shrn\m_suf      v25\lane, v4.4s,  #12
        shrn\m_suf      v30\lane, v5.4s,  #12
        shrn\m_suf      v26\lane, v6.4s,  #12
        shrn\m_suf      v29\lane, v7.4s,  #12
        shrn\m_suf      v27\lane, v8.4s,  #12
        shrn\m_suf      v28\lane, v9.4s,  #12
.elseif \mode == 1
        // Col put pass: >> 19, clamp >= 0 via sqxtun
        sshr            v2.4s,  v2.4s,  #19
        sshr            v3.4s,  v3.4s,  #19
        sshr            v4.4s,  v4.4s,  #19
        sshr            v5.4s,  v5.4s,  #19
        sshr            v6.4s,  v6.4s,  #19
        sshr            v7.4s,  v7.4s,  #19
        sshr            v8.4s,  v8.4s,  #19
        sshr            v9.4s,  v9.4s,  #19
        sqxtun\m_suf    v24\lane, v2.4s
        sqxtun\m_suf    v31\lane, v3.4s
        sqxtun\m_suf    v25\lane, v4.4s
        sqxtun\m_suf    v30\lane, v5.4s
        sqxtun\m_suf    v26\lane, v6.4s
        sqxtun\m_suf    v29\lane, v7.4s
        sqxtun\m_suf    v27\lane, v8.4s
        sqxtun\m_suf    v28\lane, v9.4s
.else
        // Col in-place pass: >> 19, truncate to int16_t
        sshr            v2.4s,  v2.4s,  #19
        sshr            v3.4s,  v3.4s,  #19
        sshr            v4.4s,  v4.4s,  #19
        sshr            v5.4s,  v5.4s,  #19
        sshr            v6.4s,  v6.4s,  #19
        sshr            v7.4s,  v7.4s,  #19
        sshr            v8.4s,  v8.4s,  #19
        sshr            v9.4s,  v9.4s,  #19
        xtn\m_suf       v24\lane, v2.4s
        xtn\m_suf       v31\lane, v3.4s
        xtn\m_suf       v25\lane, v4.4s
        xtn\m_suf       v30\lane, v5.4s
        xtn\m_suf       v26\lane, v6.4s
        xtn\m_suf       v29\lane, v7.4s
        xtn\m_suf       v27\lane, v8.4s
        xtn\m_suf       v28\lane, v9.4s
.endif
.endm

/*
 * Core 10-bit Simple IDCT put on an already-transposed block in v16..v23.
 * Preserves out_reg, lsize_reg, consts_reg, and v0.
 */
.macro SIDCT10_PUT_CORE out_reg, lsize_reg, consts_reg, tmp_reg, wtmp_reg
        /* Row pass: v1.4s = 2048 (1 << 11) */
        ldr             \wtmp_reg, [\consts_reg, #16]
        dup             v1.4s, \wtmp_reg
        SIDCT10_PASS_HALF 1, .4h, 0
        SIDCT10_PASS_HALF 2, .8h, 0

        /* Transpose row results (v24..v31) -> column-major in v16..v23 */
        TRANSPOSE_8X8   v24, v25, v26, v27, v28, v29, v30, v31, v16, v17, v18, v19, v20, v21, v22, v23

        /* Column pass: v1.4s = 262144 (1 << 18) */
        ldr             \wtmp_reg, [\consts_reg, #20]
        dup             v1.4s, \wtmp_reg
        SIDCT10_PASS_HALF 1, .4h, 1
        SIDCT10_PASS_HALF 2, .8h, 1

        /* Upper clip to 1023 and store 8 rows */
        mov             \wtmp_reg, #1023
        dup             v2.8h, \wtmp_reg
        umin            v24.8h, v24.8h, v2.8h
        umin            v25.8h, v25.8h, v2.8h
        umin            v26.8h, v26.8h, v2.8h
        umin            v27.8h, v27.8h, v2.8h
        umin            v28.8h, v28.8h, v2.8h
        umin            v29.8h, v29.8h, v2.8h
        umin            v30.8h, v30.8h, v2.8h
        umin            v31.8h, v31.8h, v2.8h

        mov             \tmp_reg, \out_reg
        st1             {v24.8h}, [\tmp_reg], \lsize_reg
        st1             {v25.8h}, [\tmp_reg], \lsize_reg
        st1             {v26.8h}, [\tmp_reg], \lsize_reg
        st1             {v27.8h}, [\tmp_reg], \lsize_reg
        st1             {v28.8h}, [\tmp_reg], \lsize_reg
        st1             {v29.8h}, [\tmp_reg], \lsize_reg
        st1             {v30.8h}, [\tmp_reg], \lsize_reg
        st1             {v31.8h}, [\tmp_reg]
.endm

/*
 * void ff_simple_idct10_put_neon(uint8_t *dest, ptrdiff_t line_size, int16_t *block)
 * Expects FF_IDCT_PERM_TRANSPOSE input -> skips first 8x8 transpose!
 */
function ff_simple_idct10_put_neon, export=1
        stp             d8,  d9,  [sp, #-64]!
        stp             d10, d11, [sp, #16]
        stp             d12, d13, [sp, #32]
        stp             d14, d15, [sp, #48]

        movrel          x3, simple_idct10_consts
        ldr             q0, [x3]

        /* Load already-transposed block[64] directly into v16..v23 */
        ld1             {v16.8h, v17.8h, v18.8h, v19.8h}, [x2], #64
        ld1             {v20.8h, v21.8h, v22.8h, v23.8h}, [x2]
        SIDCT10_PUT_CORE x0, x1, x3, x4, w4

        ldp             d14, d15, [sp, #48]
        ldp             d12, d13, [sp, #32]
        ldp             d10, d11, [sp, #16]
        ldp             d8,  d9,  [sp], #64
        ret
endfunc

/*
 * void ff_simple_idct10_put2_neon(uint8_t *dest0, uint8_t *dest1,
 *                                 ptrdiff_t line_size, int16_t *blk0,
 *                                 int16_t *blk1)
 * Decodes blk0 -> dest0 and blk1 -> dest1 (horizontal, vertical, or interlaced),
 * and zeroes both 128-byte input blocks in-place.
 */
function ff_simple_idct10_put2_neon, export=1
        stp             d8,  d9,  [sp, #-64]!
        stp             d10, d11, [sp, #16]
        stp             d12, d13, [sp, #32]
        stp             d14, d15, [sp, #48]

        movrel          x5, simple_idct10_consts
        ldr             q0, [x5]

        add             x6, x3, #64
        ld1             {v16.8h, v17.8h, v18.8h, v19.8h}, [x3]
        ld1             {v20.8h, v21.8h, v22.8h, v23.8h}, [x6]
        SIDCT10_PUT_CORE x0, x2, x5, x6, w6

        add             x6, x4, #64
        ld1             {v16.8h, v17.8h, v18.8h, v19.8h}, [x4]
        ld1             {v20.8h, v21.8h, v22.8h, v23.8h}, [x6]

        /* Zero both 128-byte blocks after loading both */
        movi            v2.16b, #0
        stp             q2, q2, [x3]
        stp             q2, q2, [x3, #32]
        stp             q2, q2, [x3, #64]
        stp             q2, q2, [x3, #96]
        stp             q2, q2, [x4]
        stp             q2, q2, [x4, #32]
        stp             q2, q2, [x4, #64]
        stp             q2, q2, [x4, #96]

        SIDCT10_PUT_CORE x1, x2, x5, x6, w6

        ldp             d14, d15, [sp, #48]
        ldp             d12, d13, [sp, #32]
        ldp             d10, d11, [sp, #16]
        ldp             d8,  d9,  [sp], #64
        ret
endfunc

/*
 * void ff_simple_idct10_neon(int16_t *block)
 */
function ff_simple_idct10_neon, export=1
        stp             d8,  d9,  [sp, #-64]!
        stp             d10, d11, [sp, #16]
        stp             d12, d13, [sp, #32]
        stp             d14, d15, [sp, #48]

        mov             x1, x0
        movrel          x3, simple_idct10_consts
        ld1             {v0.8h, v1.8h}, [x3]

        ld1             {v16.8h, v17.8h, v18.8h, v19.8h}, [x1], #64
        ld1             {v20.8h, v21.8h, v22.8h, v23.8h}, [x1]

        dup             v1.4s, v1.s[0]
        SIDCT10_PASS_HALF 1, .4h, 0
        SIDCT10_PASS_HALF 2, .8h, 0

        TRANSPOSE_8X8   v24, v25, v26, v27, v28, v29, v30, v31, v16, v17, v18, v19, v20, v21, v22, v23

        ldr             q1, [x3, #16]
        dup             v1.4s, v1.s[1]
        SIDCT10_PASS_HALF 1, .4h, 2
        SIDCT10_PASS_HALF 2, .8h, 2

        st1             {v24.8h, v25.8h, v26.8h, v27.8h}, [x0], #64
        st1             {v28.8h, v29.8h, v30.8h, v31.8h}, [x0]

        ldp             d14, d15, [sp, #48]
        ldp             d12, d13, [sp, #32]
        ldp             d10, d11, [sp, #16]
        ldp             d8,  d9,  [sp], #64
        ret
endfunc

/*
 * 12-bit 1D Simple IDCT half-pass using exact 32-bit multiplies
 * (bit-exact against ff_simple_idct_put_int16_12bit: W1..W7=45451..9041,
 *  ROW_SHIFT=16, COL_SHIFT=17, plus branchless DC-only shortcut).
 */
.macro SIDCT12_PASS_HALF s_suf, lane, mode
        sxtl\s_suf      v2.4s,  v16\lane
        dup             v8.4s,  v1.s[3]
        mla             v8.4s,  v2.4s, v0.s[3]
        sxtl\s_suf      v2.4s,  v18\lane
        mul             v3.4s,  v2.4s, v0.s[1]
        mul             v4.4s,  v2.4s, v1.s[1]
        add             v9.4s,  v8.4s, v4.4s
        sub             v10.4s, v8.4s, v4.4s
        sub             v11.4s, v8.4s, v3.4s
        add             v8.4s,  v8.4s, v3.4s

        sxtl\s_suf      v2.4s,  v20\lane
        sxtl\s_suf      v3.4s,  v22\lane
        mul             v2.4s,  v2.4s, v0.s[3]
        mul             v4.4s,  v3.4s, v1.s[1]
        mul             v3.4s,  v3.4s, v0.s[1]
        add             v5.4s,  v2.4s, v4.4s
        sub             v6.4s,  v2.4s, v4.4s
        add             v7.4s,  v2.4s, v3.4s
        sub             v2.4s,  v2.4s, v3.4s
        add             v8.4s,  v8.4s,  v5.4s
        sub             v9.4s,  v9.4s,  v7.4s
        sub             v10.4s, v10.4s, v2.4s
        add             v11.4s, v11.4s, v6.4s

        sxtl\s_suf      v2.4s,  v17\lane
        sxtl\s_suf      v3.4s,  v19\lane
        sxtl\s_suf      v4.4s,  v21\lane
        sxtl\s_suf      v5.4s,  v23\lane

        mul             v12.4s, v2.4s, v0.s[0]
        mul             v13.4s, v2.4s, v0.s[2]
        mul             v14.4s, v2.4s, v1.s[0]
        mul             v15.4s, v2.4s, v1.s[2]

        mla             v12.4s, v3.4s, v0.s[2]
        mls             v13.4s, v3.4s, v1.s[2]
        mls             v14.4s, v3.4s, v0.s[0]
        mls             v15.4s, v3.4s, v1.s[0]

        mla             v12.4s, v4.4s, v1.s[0]
        mls             v13.4s, v4.4s, v0.s[0]
        mla             v14.4s, v4.4s, v1.s[2]
        mla             v15.4s, v4.4s, v0.s[2]

        mla             v12.4s, v5.4s, v1.s[2]
        mls             v13.4s, v5.4s, v1.s[0]
        mla             v14.4s, v5.4s, v0.s[2]
        mls             v15.4s, v5.4s, v0.s[0]

        add             v2.4s,  v8.4s,  v12.4s
        sub             v3.4s,  v8.4s,  v12.4s
        add             v4.4s,  v9.4s,  v13.4s
        sub             v5.4s,  v9.4s,  v13.4s
        add             v6.4s,  v10.4s, v14.4s
        sub             v7.4s,  v10.4s, v14.4s
        add             v8.4s,  v11.4s, v15.4s
        sub             v9.4s,  v11.4s, v15.4s

.if \mode == 0
        shrn\s_suf      v24\lane, v2.4s,  #16
        shrn\s_suf      v31\lane, v3.4s,  #16
        shrn\s_suf      v25\lane, v4.4s,  #16
        shrn\s_suf      v30\lane, v5.4s,  #16
        shrn\s_suf      v26\lane, v6.4s,  #16
        shrn\s_suf      v29\lane, v7.4s,  #16
        shrn\s_suf      v27\lane, v8.4s,  #16
        shrn\s_suf      v28\lane, v9.4s,  #16
.elseif \mode == 1
        sshr            v2.4s,  v2.4s,  #17
        sshr            v3.4s,  v3.4s,  #17
        sshr            v4.4s,  v4.4s,  #17
        sshr            v5.4s,  v5.4s,  #17
        sshr            v6.4s,  v6.4s,  #17
        sshr            v7.4s,  v7.4s,  #17
        sshr            v8.4s,  v8.4s,  #17
        sshr            v9.4s,  v9.4s,  #17
        sqxtun\s_suf    v24\lane, v2.4s
        sqxtun\s_suf    v31\lane, v3.4s
        sqxtun\s_suf    v25\lane, v4.4s
        sqxtun\s_suf    v30\lane, v5.4s
        sqxtun\s_suf    v26\lane, v6.4s
        sqxtun\s_suf    v29\lane, v7.4s
        sqxtun\s_suf    v27\lane, v8.4s
        sqxtun\s_suf    v28\lane, v9.4s
.else
        sshr            v2.4s,  v2.4s,  #17
        sshr            v3.4s,  v3.4s,  #17
        sshr            v4.4s,  v4.4s,  #17
        sshr            v5.4s,  v5.4s,  #17
        sshr            v6.4s,  v6.4s,  #17
        sshr            v7.4s,  v7.4s,  #17
        sshr            v8.4s,  v8.4s,  #17
        sshr            v9.4s,  v9.4s,  #17
        xtn\s_suf       v24\lane, v2.4s
        xtn\s_suf       v31\lane, v3.4s
        xtn\s_suf       v25\lane, v4.4s
        xtn\s_suf       v30\lane, v5.4s
        xtn\s_suf       v26\lane, v6.4s
        xtn\s_suf       v29\lane, v7.4s
        xtn\s_suf       v27\lane, v8.4s
        xtn\s_suf       v28\lane, v9.4s
.endif
.endm

/*
 * Core 12-bit Simple IDCT put on an already-transposed block in v16..v23.
 * Preserves out_reg, lsize_reg, consts_reg, v0, and v1.s[0..2].
 */
.macro SIDCT12_PUT_CORE out_reg, lsize_reg, consts_reg, tmp_reg, wtmp_reg
        /* Row pass: v1.s[3] = 32768 (1 << 15) */
        ldr             \wtmp_reg, [\consts_reg, #28]
        mov             v1.s[3], \wtmp_reg
        SIDCT12_PASS_HALF 1, .4h, 0
        SIDCT12_PASS_HALF 2, .8h, 0

        /* Exact branchless DC-only shortcut: (x0 + 1) >> 1 when x1..x7 == 0 */
        orr             v2.16b, v17.16b, v18.16b
        orr             v3.16b, v19.16b, v20.16b
        orr             v4.16b, v21.16b, v22.16b
        orr             v2.16b, v2.16b,  v3.16b
        orr             v4.16b, v4.16b,  v23.16b
        orr             v2.16b, v2.16b,  v4.16b
        cmeq            v2.8h,  v2.8h,   #0
        srshr           v3.8h,  v16.8h,  #1
        bit             v24.16b, v3.16b, v2.16b
        bit             v25.16b, v3.16b, v2.16b
        bit             v26.16b, v3.16b, v2.16b
        bit             v27.16b, v3.16b, v2.16b
        bit             v28.16b, v3.16b, v2.16b
        bit             v29.16b, v3.16b, v2.16b
        bit             v30.16b, v3.16b, v2.16b
        bit             v31.16b, v3.16b, v2.16b

        TRANSPOSE_8X8   v24, v25, v26, v27, v28, v29, v30, v31, v16, v17, v18, v19, v20, v21, v22, v23

        /* Column pass: v1.s[3] = 65534 (32767 * ((1 << 16) / 32767)) */
        ldr             \wtmp_reg, [\consts_reg, #32]
        mov             v1.s[3], \wtmp_reg
        SIDCT12_PASS_HALF 1, .4h, 1
        SIDCT12_PASS_HALF 2, .8h, 1

        /* Upper clip to 4095 and store 8 rows */
        mov             \wtmp_reg, #4095
        dup             v2.8h, \wtmp_reg
        umin            v24.8h, v24.8h, v2.8h
        umin            v25.8h, v25.8h, v2.8h
        umin            v26.8h, v26.8h, v2.8h
        umin            v27.8h, v27.8h, v2.8h
        umin            v28.8h, v28.8h, v2.8h
        umin            v29.8h, v29.8h, v2.8h
        umin            v30.8h, v30.8h, v2.8h
        umin            v31.8h, v31.8h, v2.8h

        mov             \tmp_reg, \out_reg
        st1             {v24.8h}, [\tmp_reg], \lsize_reg
        st1             {v25.8h}, [\tmp_reg], \lsize_reg
        st1             {v26.8h}, [\tmp_reg], \lsize_reg
        st1             {v27.8h}, [\tmp_reg], \lsize_reg
        st1             {v28.8h}, [\tmp_reg], \lsize_reg
        st1             {v29.8h}, [\tmp_reg], \lsize_reg
        st1             {v30.8h}, [\tmp_reg], \lsize_reg
        st1             {v31.8h}, [\tmp_reg]
.endm

/*
 * void ff_simple_idct12_put_neon(uint8_t *dest, ptrdiff_t line_size, int16_t *block)
 * Expects FF_IDCT_PERM_TRANSPOSE input -> skips first 8x8 transpose!
 */
function ff_simple_idct12_put_neon, export=1
        stp             d8,  d9,  [sp, #-64]!
        stp             d10, d11, [sp, #16]
        stp             d12, d13, [sp, #32]
        stp             d14, d15, [sp, #48]

        movrel          x3, simple_idct12_consts
        ld1             {v0.4s, v1.4s}, [x3]

        ld1             {v16.8h, v17.8h, v18.8h, v19.8h}, [x2], #64
        ld1             {v20.8h, v21.8h, v22.8h, v23.8h}, [x2]
        SIDCT12_PUT_CORE x0, x1, x3, x4, w4

        ldp             d14, d15, [sp, #48]
        ldp             d12, d13, [sp, #32]
        ldp             d10, d11, [sp, #16]
        ldp             d8,  d9,  [sp], #64
        ret
endfunc

/*
 * void ff_simple_idct12_put2_neon(uint8_t *dest0, uint8_t *dest1,
 *                                 ptrdiff_t line_size, int16_t *blk0,
 *                                 int16_t *blk1)
 * Decodes blk0 -> dest0 and blk1 -> dest1 (horizontal, vertical, or interlaced),
 * and zeroes both 128-byte input blocks in-place.
 */
function ff_simple_idct12_put2_neon, export=1
        stp             d8,  d9,  [sp, #-64]!
        stp             d10, d11, [sp, #16]
        stp             d12, d13, [sp, #32]
        stp             d14, d15, [sp, #48]

        movrel          x5, simple_idct12_consts
        ld1             {v0.4s, v1.4s}, [x5]

        add             x6, x3, #64
        ld1             {v16.8h, v17.8h, v18.8h, v19.8h}, [x3]
        ld1             {v20.8h, v21.8h, v22.8h, v23.8h}, [x6]
        SIDCT12_PUT_CORE x0, x2, x5, x6, w6

        add             x6, x4, #64
        ld1             {v16.8h, v17.8h, v18.8h, v19.8h}, [x4]
        ld1             {v20.8h, v21.8h, v22.8h, v23.8h}, [x6]

        /* Zero both 128-byte blocks after loading both */
        movi            v2.16b, #0
        stp             q2, q2, [x3]
        stp             q2, q2, [x3, #32]
        stp             q2, q2, [x3, #64]
        stp             q2, q2, [x3, #96]
        stp             q2, q2, [x4]
        stp             q2, q2, [x4, #32]
        stp             q2, q2, [x4, #64]
        stp             q2, q2, [x4, #96]

        SIDCT12_PUT_CORE x1, x2, x5, x6, w6

        ldp             d14, d15, [sp, #48]
        ldp             d12, d13, [sp, #32]
        ldp             d10, d11, [sp, #16]
        ldp             d8,  d9,  [sp], #64
        ret
endfunc

/*
 * void ff_simple_idct12_neon(int16_t *block)
 */
function ff_simple_idct12_neon, export=1
        stp             d8,  d9,  [sp, #-64]!
        stp             d10, d11, [sp, #16]
        stp             d12, d13, [sp, #32]
        stp             d14, d15, [sp, #48]

        mov             x1, x0
        movrel          x3, simple_idct12_consts
        ld1             {v0.4s, v1.4s}, [x3]

        ld1             {v16.8h, v17.8h, v18.8h, v19.8h}, [x1], #64
        ld1             {v20.8h, v21.8h, v22.8h, v23.8h}, [x1]

        SIDCT12_PASS_HALF 1, .4h, 0
        SIDCT12_PASS_HALF 2, .8h, 0

        orr             v2.16b, v17.16b, v18.16b
        orr             v3.16b, v19.16b, v20.16b
        orr             v4.16b, v21.16b, v22.16b
        orr             v2.16b, v2.16b,  v3.16b
        orr             v4.16b, v4.16b,  v23.16b
        orr             v2.16b, v2.16b,  v4.16b
        cmeq            v2.8h,  v2.8h,   #0
        srshr           v3.8h,  v16.8h,  #1
        bit             v24.16b, v3.16b, v2.16b
        bit             v25.16b, v3.16b, v2.16b
        bit             v26.16b, v3.16b, v2.16b
        bit             v27.16b, v3.16b, v2.16b
        bit             v28.16b, v3.16b, v2.16b
        bit             v29.16b, v3.16b, v2.16b
        bit             v30.16b, v3.16b, v2.16b
        bit             v31.16b, v3.16b, v2.16b

        TRANSPOSE_8X8   v24, v25, v26, v27, v28, v29, v30, v31, v16, v17, v18, v19, v20, v21, v22, v23

        ldr             w4, [x3, #32]
        mov             v1.s[3], w4
        SIDCT12_PASS_HALF 1, .4h, 2
        SIDCT12_PASS_HALF 2, .8h, 2

        st1             {v24.8h, v25.8h, v26.8h, v27.8h}, [x0], #64
        st1             {v28.8h, v29.8h, v30.8h, v31.8h}, [x0]

        ldp             d14, d15, [sp, #48]
        ldp             d12, d13, [sp, #32]
        ldp             d10, d11, [sp, #16]
        ldp             d8,  d9,  [sp], #64
        ret
endfunc
