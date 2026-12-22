/*
 * Apple ProRes 10-bit & 12-bit AArch64 NEON IDCT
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

const prores_idct10_consts, align=4
        .short 22725, 21407, 19265, 16384, 12873, 8867, 4520, 8192
        .word  16384, 131072, 4, 1019
endconst

const prores_idct12_consts, align=4
        .word  45451, 42813, 38531, 32767
        .word  25746, 17734,  9041, 32768
        .word  65534,  8192,     4,  4091
endconst

const prores_bayer_consts, align=4
        .short 22725, 21407, 19265, 16384, 12873, 8867, 4520, 4096
        .word  22725, 21407, 19265, 16384
        .word  12873,  8867,  4520,     1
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
 * 10-bit 1D IDCT half-pass on 4 parallel vectors (low .4h or high .8h).
 * Inputs: v16..v23 (x0..x7), v0.8h = [W1..W7, 8192], v1.4s = rounding bias
 * Outputs: v24..v31 (y0..y7, low or high half depending on m_suf/lane)
 */
.macro IDCT10_PASS_HALF m_suf, lane, is_col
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

.if \is_col
        sshr            v2.4s,  v2.4s,  #18
        sshr            v3.4s,  v3.4s,  #18
        sshr            v4.4s,  v4.4s,  #18
        sshr            v5.4s,  v5.4s,  #18
        sshr            v6.4s,  v6.4s,  #18
        sshr            v7.4s,  v7.4s,  #18
        sshr            v8.4s,  v8.4s,  #18
        sshr            v9.4s,  v9.4s,  #18
        xtn\m_suf       v24\lane, v2.4s
        xtn\m_suf       v31\lane, v3.4s
        xtn\m_suf       v25\lane, v4.4s
        xtn\m_suf       v30\lane, v5.4s
        xtn\m_suf       v26\lane, v6.4s
        xtn\m_suf       v29\lane, v7.4s
        xtn\m_suf       v27\lane, v8.4s
        xtn\m_suf       v28\lane, v9.4s
.else
        shrn\m_suf      v24\lane, v2.4s,  #15
        shrn\m_suf      v31\lane, v3.4s,  #15
        shrn\m_suf      v25\lane, v4.4s,  #15
        shrn\m_suf      v30\lane, v5.4s,  #15
        shrn\m_suf      v26\lane, v6.4s,  #15
        shrn\m_suf      v29\lane, v7.4s,  #15
        shrn\m_suf      v27\lane, v8.4s,  #15
        shrn\m_suf      v28\lane, v9.4s,  #15
.endif
.endm

/*
 * Core 10-bit ProRes IDCT on an already-transposed block in v16..v23.
 * Preserves out_reg, lsize_reg, qmat_reg, consts_reg, and v0.
 */
.macro PRORES_IDCT10_CORE out_reg, lsize_reg, qmat_reg, consts_reg, tmp_reg, wtmp_reg
        /* Load qmat[64] and dequantize in parallel (FF_IDCT_PERM_TRANSPOSE) */
        add             \tmp_reg, \qmat_reg, #64
        ld1             {v24.8h, v25.8h, v26.8h, v27.8h}, [\qmat_reg]
        ld1             {v28.8h, v29.8h, v30.8h, v31.8h}, [\tmp_reg]

        mul             v16.8h, v16.8h, v24.8h
        mul             v17.8h, v17.8h, v25.8h
        mul             v18.8h, v18.8h, v26.8h
        mul             v19.8h, v19.8h, v27.8h
        mul             v20.8h, v20.8h, v28.8h
        mul             v21.8h, v21.8h, v29.8h
        mul             v22.8h, v22.8h, v30.8h
        mul             v23.8h, v23.8h, v31.8h

        /* Row pass: v1.4s = 16384 (1 << 14) */
        ldr             \wtmp_reg, [\consts_reg, #16]
        dup             v1.4s, \wtmp_reg
        IDCT10_PASS_HALF 1, .4h, 0
        IDCT10_PASS_HALF 2, .8h, 0

        /* Transpose row-IDCT results (v24..v31) -> column-major in v16..v23 */
        TRANSPOSE_8X8   v24, v25, v26, v27, v28, v29, v30, v31, v16, v17, v18, v19, v20, v21, v22, v23

        /* Add DC bias +8192 (wrapping 16-bit) to row 0 (v16), load col bias 131072 */
        dup             v2.8h, v0.h[7]
        add             v16.8h, v16.8h, v2.8h
        ldr             \wtmp_reg, [\consts_reg, #20]
        dup             v1.4s, \wtmp_reg

        /* Column pass */
        IDCT10_PASS_HALF 1, .4h, 1
        IDCT10_PASS_HALF 2, .8h, 1

        /* Clip [4, 1019] and store 8 rows */
        movi            v2.8h, #4
        mov             \wtmp_reg, #1019
        dup             v3.8h, \wtmp_reg

        smax            v24.8h, v24.8h, v2.8h
        smax            v25.8h, v25.8h, v2.8h
        smax            v26.8h, v26.8h, v2.8h
        smax            v27.8h, v27.8h, v2.8h
        smax            v28.8h, v28.8h, v2.8h
        smax            v29.8h, v29.8h, v2.8h
        smax            v30.8h, v30.8h, v2.8h
        smax            v31.8h, v31.8h, v2.8h

        smin            v24.8h, v24.8h, v3.8h
        smin            v25.8h, v25.8h, v3.8h
        smin            v26.8h, v26.8h, v3.8h
        smin            v27.8h, v27.8h, v3.8h
        smin            v28.8h, v28.8h, v3.8h
        smin            v29.8h, v29.8h, v3.8h
        smin            v30.8h, v30.8h, v3.8h
        smin            v31.8h, v31.8h, v3.8h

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
 * void ff_prores_idct_put_10_neon(uint16_t *out, ptrdiff_t linesize,
 *                                 int16_t *block, const int16_t *qmat)
 * Expects FF_IDCT_PERM_TRANSPOSE input -> skips first 8x8 transpose!
 */
function ff_prores_idct_put_10_neon, export=1
        stp             d8,  d9,  [sp, #-64]!
        stp             d10, d11, [sp, #16]
        stp             d12, d13, [sp, #32]
        stp             d14, d15, [sp, #48]

        movrel          x4, prores_idct10_consts
        ldr             q0, [x4]

        ld1             {v16.8h, v17.8h, v18.8h, v19.8h}, [x2], #64
        ld1             {v20.8h, v21.8h, v22.8h, v23.8h}, [x2]
        PRORES_IDCT10_CORE x0, x1, x3, x4, x5, w5

        ldp             d14, d15, [sp, #48]
        ldp             d12, d13, [sp, #32]
        ldp             d10, d11, [sp, #16]
        ldp             d8,  d9,  [sp], #64
        ret
endfunc

/*
 * void ff_prores_idct_put2_10_neon(uint16_t *out0, uint16_t *out1,
 *                                  ptrdiff_t linesize, int16_t *block,
 *                                  const int16_t *qmat)
 */
function ff_prores_idct_put2_10_neon, export=1
        stp             d8,  d9,  [sp, #-64]!
        stp             d10, d11, [sp, #16]
        stp             d12, d13, [sp, #32]
        stp             d14, d15, [sp, #48]

        movrel          x5, prores_idct10_consts
        ldr             q0, [x5]

        ld1             {v16.8h, v17.8h, v18.8h, v19.8h}, [x3], #64
        ld1             {v20.8h, v21.8h, v22.8h, v23.8h}, [x3], #64
        PRORES_IDCT10_CORE x0, x2, x4, x5, x6, w6

        ld1             {v16.8h, v17.8h, v18.8h, v19.8h}, [x3], #64
        ld1             {v20.8h, v21.8h, v22.8h, v23.8h}, [x3]
        PRORES_IDCT10_CORE x1, x2, x4, x5, x6, w6

        ldp             d14, d15, [sp, #48]
        ldp             d12, d13, [sp, #32]
        ldp             d10, d11, [sp, #16]
        ldp             d8,  d9,  [sp], #64
        ret
endfunc

/*
 * void ff_prores_idct_put2h_10_neon(uint16_t *out, ptrdiff_t linesize,
 *                                   int16_t *blk0, int16_t *blk1,
 *                                   const int16_t *qmat)
 * Decodes blk0 -> out and blk1 -> out + 16 (8 pixels right), and zeroes both
 * 128-byte input blocks in-place.
 */
function ff_prores_idct_put2h_10_neon, export=1
        stp             d8,  d9,  [sp, #-64]!
        stp             d10, d11, [sp, #16]
        stp             d12, d13, [sp, #32]
        stp             d14, d15, [sp, #48]

        movrel          x5, prores_idct10_consts
        ldr             q0, [x5]

        add             x6, x2, #64
        ld1             {v16.8h, v17.8h, v18.8h, v19.8h}, [x2]
        ld1             {v20.8h, v21.8h, v22.8h, v23.8h}, [x6]
        PRORES_IDCT10_CORE x0, x1, x4, x5, x6, w6

        add             x6, x3, #64
        ld1             {v16.8h, v17.8h, v18.8h, v19.8h}, [x3]
        ld1             {v20.8h, v21.8h, v22.8h, v23.8h}, [x6]

        /* Zero both 128-byte blocks after loading both */
        movi            v2.16b, #0
        stp             q2, q2, [x2]
        stp             q2, q2, [x2, #32]
        stp             q2, q2, [x2, #64]
        stp             q2, q2, [x2, #96]
        stp             q2, q2, [x3]
        stp             q2, q2, [x3, #32]
        stp             q2, q2, [x3, #64]
        stp             q2, q2, [x3, #96]

        add             x0, x0, #16
        PRORES_IDCT10_CORE x0, x1, x4, x5, x6, w6

        ldp             d14, d15, [sp, #48]
        ldp             d12, d13, [sp, #32]
        ldp             d10, d11, [sp, #16]
        ldp             d8,  d9,  [sp], #64
        ret
endfunc

/*
 * void ff_prores_dc_splat2h_10_neon(uint16_t *out, ptrdiff_t linesize,
 *                                   int16_t *blk0, int16_t *blk1,
 *                                   const int16_t *qmat)
 * Zero-spill bit-exact DC-only horizontal pair splat (zeroes blk0[0] & blk1[0]).
 * Exact identity: ((((int16_t)(blk[0]*qmat[0]) + 1) >> 1) + 8192 + 8) >> 4
 *              == (((int16_t)(blk[0]*qmat[0]) + 17) >> 5) + 512, clamped [4, 1019].
 */
function ff_prores_dc_splat2h_10_neon, export=1
        ldrsh           w5,  [x2]
        ldrsh           w6,  [x3]
        ldrsh           w7,  [x4]
        strh            wzr, [x2]
        strh            wzr, [x3]
        mul             w5,  w5,  w7
        mul             w6,  w6,  w7
        sxth            w5,  w5
        sxth            w6,  w6
        add             w5,  w5,  #17
        add             w6,  w6,  #17
        asr             w5,  w5,  #5
        asr             w6,  w6,  #5
        add             w5,  w5,  #512
        add             w6,  w6,  #512
        mov             w7,  #4
        mov             w9,  #1019
        cmp             w5,  w7
        csel            w5,  w7,  w5,  lt
        cmp             w6,  w7
        csel            w6,  w7,  w6,  lt
        cmp             w5,  w9
        csel            w5,  w9,  w5,  gt
        cmp             w6,  w9
        csel            w6,  w9,  w6,  gt
        dup             v0.8h, w5
        dup             v1.8h, w6
        add             x5,  x0,  x1
        add             x6,  x0,  x1, lsl #1
        add             x7,  x5,  x1, lsl #1
        stp             q0,  q1,  [x0]
        stp             q0,  q1,  [x5]
        stp             q0,  q1,  [x6]
        stp             q0,  q1,  [x7]
        add             x0,  x0,  x1, lsl #2
        add             x5,  x5,  x1, lsl #2
        add             x6,  x6,  x1, lsl #2
        add             x7,  x7,  x1, lsl #2
        stp             q0,  q1,  [x0]
        stp             q0,  q1,  [x5]
        stp             q0,  q1,  [x6]
        stp             q0,  q1,  [x7]
        ret
endfunc

/*
 * 12-bit 1D IDCT half-pass on 4 parallel vectors using exact 32-bit multiplies
 * (required because W1=45451, W2=42813, W3=38531 exceed INT16_MAX).
 * Inputs: v16..v23 (x0..x7), v0.4s = [W1, W2, W3, W4], v1.4s = [W5, W6, W7, bias]
 * Outputs: v24..v31 (low or high half)
 */
.macro IDCT12_PASS_HALF s_suf, lane, is_col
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

.if \is_col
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
.else
        shrn\s_suf      v24\lane, v2.4s,  #16
        shrn\s_suf      v31\lane, v3.4s,  #16
        shrn\s_suf      v25\lane, v4.4s,  #16
        shrn\s_suf      v30\lane, v5.4s,  #16
        shrn\s_suf      v26\lane, v6.4s,  #16
        shrn\s_suf      v29\lane, v7.4s,  #16
        shrn\s_suf      v27\lane, v8.4s,  #16
        shrn\s_suf      v28\lane, v9.4s,  #16
.endif
.endm

/*
 * Core 12-bit ProRes IDCT on an already-transposed block in v16..v23.
 * Preserves out_reg, lsize_reg, qmat_reg, consts_reg, v0, and v1.s[0..2].
 */
.macro PRORES_IDCT12_CORE out_reg, lsize_reg, qmat_reg, consts_reg, tmp_reg, wtmp_reg
        /* Load qmat[64] and dequantize in parallel (FF_IDCT_PERM_TRANSPOSE) */
        add             \tmp_reg, \qmat_reg, #64
        ld1             {v24.8h, v25.8h, v26.8h, v27.8h}, [\qmat_reg]
        ld1             {v28.8h, v29.8h, v30.8h, v31.8h}, [\tmp_reg]

        mul             v16.8h, v16.8h, v24.8h
        mul             v17.8h, v17.8h, v25.8h
        mul             v18.8h, v18.8h, v26.8h
        mul             v19.8h, v19.8h, v27.8h
        mul             v20.8h, v20.8h, v28.8h
        mul             v21.8h, v21.8h, v29.8h
        mul             v22.8h, v22.8h, v30.8h
        mul             v23.8h, v23.8h, v31.8h

        /* Row pass: v1.s[3] = 32768 (1 << 15) */
        ldr             \wtmp_reg, [\consts_reg, #28]
        mov             v1.s[3], \wtmp_reg
        IDCT12_PASS_HALF 1, .4h, 0
        IDCT12_PASS_HALF 2, .8h, 0

        /* Exact branchless DC-only shortcut: when x1..x7 == 0, C computes (x0 + 1) >> 1
         * (which differs by 1 from (32767*x0 + 32768) >> 16 at extreme x0 values). */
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

        /* Transpose row-IDCT results (v24..v31) -> column-major in v16..v23 */
        TRANSPOSE_8X8   v24, v25, v26, v27, v28, v29, v30, v31, v16, v17, v18, v19, v20, v21, v22, v23

        /* Add DC bias +8192 (wrapping 16-bit) to row 0 (v16); set v1.s[3] = 65534 */
        mov             \wtmp_reg, #8192
        dup             v2.8h, \wtmp_reg
        add             v16.8h, v16.8h, v2.8h
        ldr             \wtmp_reg, [\consts_reg, #32]
        mov             v1.s[3], \wtmp_reg

        /* Column pass */
        IDCT12_PASS_HALF 1, .4h, 1
        IDCT12_PASS_HALF 2, .8h, 1

        /* Clip [4, 4091] and store 8 rows */
        movi            v2.8h, #4
        mov             \wtmp_reg, #4091
        dup             v3.8h, \wtmp_reg

        smax            v24.8h, v24.8h, v2.8h
        smax            v25.8h, v25.8h, v2.8h
        smax            v26.8h, v26.8h, v2.8h
        smax            v27.8h, v27.8h, v2.8h
        smax            v28.8h, v28.8h, v2.8h
        smax            v29.8h, v29.8h, v2.8h
        smax            v30.8h, v30.8h, v2.8h
        smax            v31.8h, v31.8h, v2.8h

        smin            v24.8h, v24.8h, v3.8h
        smin            v25.8h, v25.8h, v3.8h
        smin            v26.8h, v26.8h, v3.8h
        smin            v27.8h, v27.8h, v3.8h
        smin            v28.8h, v28.8h, v3.8h
        smin            v29.8h, v29.8h, v3.8h
        smin            v30.8h, v30.8h, v3.8h
        smin            v31.8h, v31.8h, v3.8h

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
 * void ff_prores_idct_put_12_neon(uint16_t *out, ptrdiff_t linesize,
 *                                 int16_t *block, const int16_t *qmat)
 * Expects FF_IDCT_PERM_TRANSPOSE input -> skips first 8x8 transpose!
 */
function ff_prores_idct_put_12_neon, export=1
        stp             d8,  d9,  [sp, #-64]!
        stp             d10, d11, [sp, #16]
        stp             d12, d13, [sp, #32]
        stp             d14, d15, [sp, #48]

        movrel          x4, prores_idct12_consts
        ld1             {v0.4s, v1.4s}, [x4]

        ld1             {v16.8h, v17.8h, v18.8h, v19.8h}, [x2], #64
        ld1             {v20.8h, v21.8h, v22.8h, v23.8h}, [x2]
        PRORES_IDCT12_CORE x0, x1, x3, x4, x5, w5

        ldp             d14, d15, [sp, #48]
        ldp             d12, d13, [sp, #32]
        ldp             d10, d11, [sp, #16]
        ldp             d8,  d9,  [sp], #64
        ret
endfunc

/*
 * void ff_prores_idct_put2_12_neon(uint16_t *out0, uint16_t *out1,
 *                                  ptrdiff_t linesize, int16_t *block,
 *                                  const int16_t *qmat)
 */
function ff_prores_idct_put2_12_neon, export=1
        stp             d8,  d9,  [sp, #-64]!
        stp             d10, d11, [sp, #16]
        stp             d12, d13, [sp, #32]
        stp             d14, d15, [sp, #48]

        movrel          x5, prores_idct12_consts
        ld1             {v0.4s, v1.4s}, [x5]

        ld1             {v16.8h, v17.8h, v18.8h, v19.8h}, [x3], #64
        ld1             {v20.8h, v21.8h, v22.8h, v23.8h}, [x3], #64
        PRORES_IDCT12_CORE x0, x2, x4, x5, x6, w6

        ld1             {v16.8h, v17.8h, v18.8h, v19.8h}, [x3], #64
        ld1             {v20.8h, v21.8h, v22.8h, v23.8h}, [x3]
        PRORES_IDCT12_CORE x1, x2, x4, x5, x6, w6

        ldp             d14, d15, [sp, #48]
        ldp             d12, d13, [sp, #32]
        ldp             d10, d11, [sp, #16]
        ldp             d8,  d9,  [sp], #64
        ret
endfunc

/*
 * void ff_prores_idct_put2h_12_neon(uint16_t *out, ptrdiff_t linesize,
 *                                   int16_t *blk0, int16_t *blk1,
 *                                   const int16_t *qmat)
 * Decodes blk0 -> out and blk1 -> out + 16 (8 pixels right), and zeroes both
 * 128-byte input blocks in-place.
 */
function ff_prores_idct_put2h_12_neon, export=1
        stp             d8,  d9,  [sp, #-64]!
        stp             d10, d11, [sp, #16]
        stp             d12, d13, [sp, #32]
        stp             d14, d15, [sp, #48]

        movrel          x5, prores_idct12_consts
        ld1             {v0.4s, v1.4s}, [x5]

        add             x6, x2, #64
        ld1             {v16.8h, v17.8h, v18.8h, v19.8h}, [x2]
        ld1             {v20.8h, v21.8h, v22.8h, v23.8h}, [x6]
        PRORES_IDCT12_CORE x0, x1, x4, x5, x6, w6

        add             x6, x3, #64
        ld1             {v16.8h, v17.8h, v18.8h, v19.8h}, [x3]
        ld1             {v20.8h, v21.8h, v22.8h, v23.8h}, [x6]

        /* Zero both 128-byte blocks after loading both */
        movi            v2.16b, #0
        stp             q2, q2, [x2]
        stp             q2, q2, [x2, #32]
        stp             q2, q2, [x2, #64]
        stp             q2, q2, [x2, #96]
        stp             q2, q2, [x3]
        stp             q2, q2, [x3, #32]
        stp             q2, q2, [x3, #64]
        stp             q2, q2, [x3, #96]

        add             x0, x0, #16
        PRORES_IDCT12_CORE x0, x1, x4, x5, x6, w6

        ldp             d14, d15, [sp, #48]
        ldp             d12, d13, [sp, #32]
        ldp             d10, d11, [sp, #16]
        ldp             d8,  d9,  [sp], #64
        ret
endfunc

/*
 * void ff_prores_dc_splat2h_12_neon(uint16_t *out, ptrdiff_t linesize,
 *                                   int16_t *blk0, int16_t *blk1,
 *                                   const int16_t *qmat)
 * Zero-spill bit-exact DC-only horizontal pair splat (zeroes blk0[0] & blk1[0]).
 * Exact 12-bit formula: r0 = ((int16_t)(blk[0]*qmat[0]) + 1) >> 1;
 * out = clip((32767 * (r0 + 8192 + 2)) >> 17, 4, 4091)  [0/65536 mismatches].
 */
function ff_prores_dc_splat2h_12_neon, export=1
        ldrsh           w5,  [x2]
        ldrsh           w6,  [x3]
        ldrsh           w7,  [x4]
        strh            wzr, [x2]
        strh            wzr, [x3]
        mul             w5,  w5,  w7
        mul             w6,  w6,  w7
        sxth            w5,  w5
        sxth            w6,  w6
        add             w5,  w5,  #1
        add             w6,  w6,  #1
        asr             w5,  w5,  #1
        asr             w6,  w6,  #1
        add             w5,  w5,  #8192
        add             w6,  w6,  #8192
        add             w5,  w5,  #2
        add             w6,  w6,  #2
        lsl             w7,  w5,  #15
        lsl             w9,  w6,  #15
        sub             w5,  w7,  w5
        sub             w6,  w9,  w6
        asr             w5,  w5,  #17
        asr             w6,  w6,  #17
        mov             w7,  #4
        mov             w9,  #4091
        cmp             w5,  w7
        csel            w5,  w7,  w5,  lt
        cmp             w6,  w7
        csel            w6,  w7,  w6,  lt
        cmp             w5,  w9
        csel            w5,  w9,  w5,  gt
        cmp             w6,  w9
        csel            w6,  w9,  w6,  gt
        dup             v0.8h, w5
        dup             v1.8h, w6
        add             x5,  x0,  x1
        add             x6,  x0,  x1, lsl #1
        add             x7,  x5,  x1, lsl #1
        stp             q0,  q1,  [x0]
        stp             q0,  q1,  [x5]
        stp             q0,  q1,  [x6]
        stp             q0,  q1,  [x7]
        add             x0,  x0,  x1, lsl #2
        add             x5,  x5,  x1, lsl #2
        add             x6,  x6,  x1, lsl #2
        add             x7,  x7,  x1, lsl #2
        stp             q0,  q1,  [x0]
        stp             q0,  q1,  [x5]
        stp             q0,  q1,  [x6]
        stp             q0,  q1,  [x7]
        ret
endfunc

/* ==========================================================================
 * ProRes RAW 16-bit Bayer IDCT + 8-point linearization curve (AArch64 NEON)
 * Bit-exact with C prores_idct_bayer_16 + put_pixel_bayer_lin_curve_12.
 * ========================================================================== */

.macro TRANSPOSE_4X4_S a0, a1, a2, a3, d0, d1, d2, d3, t0, t1, t2, t3
        trn1            \t0\().4s, \a0\().4s, \a1\().4s
        trn2            \t1\().4s, \a0\().4s, \a1\().4s
        trn1            \t2\().4s, \a2\().4s, \a3\().4s
        trn2            \t3\().4s, \a2\().4s, \a3\().4s
        trn1            \d0\().2d, \t0\().2d, \t2\().2d
        trn2            \d2\().2d, \t0\().2d, \t2\().2d
        trn1            \d1\().2d, \t1\().2d, \t3\().2d
        trn2            \d3\().2d, \t1\().2d, \t3\().2d
.endm

.macro BAYER_DEQUANT_ROW idx, dst, zero_blk
        ldp             q2, q3, [x6]
.if \zero_blk
        stp             q15, q15, [x6]
.endif
        add             x6, x6, #32
        ldr             q4, [x4, #(\idx * 16)]
        sxtl            v5.4s, v4.4h
        sxtl2           v6.4s, v4.8h
        mul             v2.4s, v2.4s, v5.4s
        mul             v3.4s, v3.4s, v6.4s
        sqxtn           \dst\().4h, v2.4s
        sqxtn2          \dst\().8h, v3.4s
.endm

/* Row half-pass: v16..v23 int16 cols -> v24..v31 int32 rows (>> 13) */
.macro BAYER_ROW_HALF m_suf, lane
        mov             v2.16b, v1.16b
        smlal\m_suf     v2.4s,  v16\lane, v0.h[3]
        smull\m_suf     v3.4s,  v18\lane, v0.h[1]
        smull\m_suf     v4.4s,  v18\lane, v0.h[5]
        add             v8.4s,  v2.4s,  v3.4s
        add             v9.4s,  v2.4s,  v4.4s
        sub             v10.4s, v2.4s,  v4.4s
        sub             v11.4s, v2.4s,  v3.4s

        smull\m_suf     v2.4s,  v20\lane, v0.h[3]
        smull\m_suf     v3.4s,  v22\lane, v0.h[5]
        smull\m_suf     v4.4s,  v22\lane, v0.h[1]
        add             v5.4s,  v2.4s,  v3.4s
        sub             v6.4s,  v2.4s,  v3.4s
        add             v7.4s,  v2.4s,  v4.4s
        sub             v2.4s,  v2.4s,  v4.4s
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

        add             v24.4s, v8.4s,  v12.4s
        sub             v31.4s, v8.4s,  v12.4s
        add             v25.4s, v9.4s,  v13.4s
        sub             v30.4s, v9.4s,  v13.4s
        add             v26.4s, v10.4s, v14.4s
        sub             v29.4s, v10.4s, v14.4s
        add             v27.4s, v11.4s, v15.4s
        sub             v28.4s, v11.4s, v15.4s

        sshr            v24.4s, v24.4s, #13
        sshr            v25.4s, v25.4s, #13
        sshr            v26.4s, v26.4s, #13
        sshr            v27.4s, v27.4s, #13
        sshr            v28.4s, v28.4s, #13
        sshr            v29.4s, v29.4s, #13
        sshr            v30.4s, v30.4s, #13
        sshr            v31.4s, v31.4s, #13
.endm

/* Column half-pass: v16..v23 int32 rows -> v2..v9 = [out0, out7, out1, out6, out2, out5, out3, out4] */
.macro BAYER_COL_HALF
        dup             v2.4s,  v1.s[3]
        add             v2.4s,  v16.4s, v2.4s
        shl             v2.4s,  v2.4s,  #14
        shl             v3.4s,  v20.4s, #14
        add             v4.4s,  v2.4s,  v3.4s
        sub             v5.4s,  v2.4s,  v3.4s
        mul             v6.4s,  v18.4s, v0.s[1]
        mla             v6.4s,  v22.4s, v1.s[1]
        mul             v7.4s,  v18.4s, v1.s[1]
        mls             v7.4s,  v22.4s, v0.s[1]
        add             v8.4s,  v4.4s,  v6.4s
        sub             v11.4s, v4.4s,  v6.4s
        add             v9.4s,  v5.4s,  v7.4s
        sub             v10.4s, v5.4s,  v7.4s

        mul             v12.4s, v17.4s, v0.s[0]
        mul             v13.4s, v17.4s, v0.s[2]
        mul             v14.4s, v17.4s, v1.s[0]
        mul             v15.4s, v17.4s, v1.s[2]

        mla             v12.4s, v19.4s, v0.s[2]
        mls             v13.4s, v19.4s, v1.s[2]
        mls             v14.4s, v19.4s, v0.s[0]
        mls             v15.4s, v19.4s, v1.s[0]

        mla             v12.4s, v21.4s, v1.s[0]
        mls             v13.4s, v21.4s, v0.s[0]
        mla             v14.4s, v21.4s, v1.s[2]
        mla             v15.4s, v21.4s, v0.s[2]

        mla             v12.4s, v23.4s, v1.s[2]
        mls             v13.4s, v23.4s, v1.s[0]
        mla             v14.4s, v23.4s, v0.s[2]
        mls             v15.4s, v23.4s, v0.s[0]

        add             v2.4s,  v8.4s,  v12.4s
        sub             v3.4s,  v8.4s,  v12.4s
        add             v4.4s,  v9.4s,  v13.4s
        sub             v5.4s,  v9.4s,  v13.4s
        add             v6.4s,  v10.4s, v14.4s
        sub             v7.4s,  v10.4s, v14.4s
        add             v8.4s,  v11.4s, v15.4s
        sub             v9.4s,  v11.4s, v15.4s
        sshr            v2.4s,  v2.4s,  #15
        sshr            v3.4s,  v3.4s,  #15
        sshr            v4.4s,  v4.4s,  #15
        sshr            v5.4s,  v5.4s,  #15
        sshr            v6.4s,  v6.4s,  #15
        sshr            v7.4s,  v7.4s,  #15
        sshr            v8.4s,  v8.4s,  #15
        sshr            v9.4s,  v9.4s,  #15
.endm

.macro BAYER_LIN_SETUP
        ldr             q10, [x5]
        movi            v11.16b, #0
        ext             v11.16b, v10.16b, v11.16b, #2
        sub             v11.8h,  v11.8h,  v10.8h
        movi            v12.4s,  #0x80, lsl #8
        movi            v13.8h,  #1, lsl #8
        movi            v14.4s,  #0x10, lsl #8
.endm

.macro BAYER_LIN_PAIR srcA, srcB, dstA, dstB, half
        add             v15.4s, \srcA\().4s, v12.4s
        add             v16.4s, \srcB\().4s, v12.4s
        sqxtun          v15.4h, v15.4s
        sqxtun2         v15.8h, v16.4s
        ushr            v16.8h, v15.8h, #13
        bic             v15.8h, #0xe0, lsl #8
        shl             v16.8h, v16.8h, #1
        shl             v17.8h, v16.8h, #8
        orr             v16.16b, v16.16b, v17.16b
        add             v16.8h, v16.8h, v13.8h
        tbl             v17.16b, {v10.16b}, v16.16b
        tbl             v18.16b, {v11.16b}, v16.16b
        uxtl            v19.4s, v17.4h
        uxtl2           v20.4s, v17.8h
        shl             v19.4s, v19.4s, #13
        shl             v20.4s, v20.4s, #13
        add             v19.4s, v19.4s, v14.4s
        add             v20.4s, v20.4s, v14.4s
        umlal           v19.4s, v18.4h, v15.4h
        umlal2          v20.4s, v18.8h, v15.8h
        ushr            v19.4s, v19.4s, #13
        ushr            v20.4s, v20.4s, #13
        uqxtn           v19.4h, v19.4s
        uqxtn2          v19.8h, v20.4s
        mov             \dstA\().d[\half], v19.d[0]
        mov             \dstB\().d[\half], v19.d[1]
.endm

/* Full 8x8 Bayer IDCT + linearization: x6=block, x4=qmat, x5=lin, x7=consts -> v24.8h..v31.8h */
.macro BAYER_IDCT_BLOCK zero_blk
.if \zero_blk
        movi            v15.16b, #0
.endif
        BAYER_DEQUANT_ROW 0, v16, \zero_blk
        BAYER_DEQUANT_ROW 1, v17, \zero_blk
        BAYER_DEQUANT_ROW 2, v18, \zero_blk
        BAYER_DEQUANT_ROW 3, v19, \zero_blk
        BAYER_DEQUANT_ROW 4, v20, \zero_blk
        BAYER_DEQUANT_ROW 5, v21, \zero_blk
        BAYER_DEQUANT_ROW 6, v22, \zero_blk
        BAYER_DEQUANT_ROW 7, v23, \zero_blk

        TRANSPOSE_8X8   v16, v17, v18, v19, v20, v21, v22, v23, v24, v25, v26, v27, v28, v29, v30, v31
        mov             v16.16b, v24.16b
        mov             v17.16b, v25.16b
        mov             v18.16b, v26.16b
        mov             v19.16b, v27.16b
        mov             v20.16b, v28.16b
        mov             v21.16b, v29.16b
        mov             v22.16b, v30.16b
        mov             v23.16b, v31.16b

        ldr             q0, [x7]
        movi            v1.4s, #0x10, lsl #8

        BAYER_ROW_HALF  1, .4h
        TRANSPOSE_4X4_S v24, v25, v26, v27, v2, v3, v4, v5, v6, v7, v8, v9
        stp             q2, q3, [sp, #64]
        stp             q4, q5, [sp, #96]
        TRANSPOSE_4X4_S v28, v29, v30, v31, v2, v3, v4, v5, v6, v7, v8, v9
        stp             q2, q3, [sp, #128]
        stp             q4, q5, [sp, #160]

        BAYER_ROW_HALF  2, .8h
        TRANSPOSE_4X4_S v28, v29, v30, v31, v2, v3, v4, v5, v6, v7, v8, v9
        stp             q2, q3, [sp, #192]
        stp             q4, q5, [sp, #224]
        TRANSPOSE_4X4_S v24, v25, v26, v27, v20, v21, v22, v23, v6, v7, v8, v9

        ldp             q16, q17, [sp, #64]
        ldp             q18, q19, [sp, #96]
        ldp             q0,  q1,  [x7, #16]
        BAYER_COL_HALF
        BAYER_LIN_SETUP
        BAYER_LIN_PAIR  v2, v3, v24, v31, 0
        BAYER_LIN_PAIR  v4, v5, v25, v30, 0
        BAYER_LIN_PAIR  v6, v7, v26, v29, 0
        BAYER_LIN_PAIR  v8, v9, v27, v28, 0

        ldp             q16, q17, [sp, #128]
        ldp             q18, q19, [sp, #160]
        ldp             q20, q21, [sp, #192]
        ldp             q22, q23, [sp, #224]
        BAYER_COL_HALF
        BAYER_LIN_SETUP
        BAYER_LIN_PAIR  v2, v3, v24, v31, 1
        BAYER_LIN_PAIR  v4, v5, v25, v30, 1
        BAYER_LIN_PAIR  v6, v7, v26, v29, 1
        BAYER_LIN_PAIR  v8, v9, v27, v28, 1
.endm

.macro BAYER_STORE_SINGLE_ROW vreg, advance
        umov            x8, \vreg\().d[0]
        umov            x9, \vreg\().d[1]
        strh            w8, [x0, #0]
        lsr             x8, x8, #16
        strh            w8, [x0, #4]
        lsr             x8, x8, #16
        strh            w8, [x0, #8]
        lsr             x8, x8, #16
        strh            w8, [x0, #12]
        strh            w9, [x0, #16]
        lsr             x9, x9, #16
        strh            w9, [x0, #20]
        lsr             x9, x9, #16
        strh            w9, [x0, #24]
        lsr             x9, x9, #16
        strh            w9, [x0, #28]
.if \advance
        add             x0, x0, x1
.endif
.endm

.macro BAYER_STORE_PAIR_ROW veven, vodd, advance
        zip1            v0.8h, \veven\().8h, \vodd\().8h
        zip2            v1.8h, \veven\().8h, \vodd\().8h
        stp             q0, q1, [x0]
.if \advance
        add             x0, x0, x1
.endif
.endm

/*
 * void ff_prores_idct_put_bayer_neon(uint16_t *out, ptrdiff_t linesize,
 *                                    int32_t *block, const int16_t *qmat,
 *                                    const uint16_t *lin_curve)
 */
function ff_prores_idct_put_bayer_neon, export=1
        sub             sp,  sp,  #256
        stp             d8,  d9,  [sp, #0]
        stp             d10, d11, [sp, #16]
        stp             d12, d13, [sp, #32]
        stp             d14, d15, [sp, #48]

        mov             x5, x4
        mov             x4, x3
        mov             x6, x2
        movrel          x7, prores_bayer_consts

        BAYER_IDCT_BLOCK 0

        lsl             x1, x1, #2
        BAYER_STORE_SINGLE_ROW v24, 1
        BAYER_STORE_SINGLE_ROW v25, 1
        BAYER_STORE_SINGLE_ROW v26, 1
        BAYER_STORE_SINGLE_ROW v27, 1
        BAYER_STORE_SINGLE_ROW v28, 1
        BAYER_STORE_SINGLE_ROW v29, 1
        BAYER_STORE_SINGLE_ROW v30, 1
        BAYER_STORE_SINGLE_ROW v31, 0

        ldp             d14, d15, [sp, #48]
        ldp             d12, d13, [sp, #32]
        ldp             d10, d11, [sp, #16]
        ldp             d8,  d9,  [sp, #0]
        add             sp,  sp,  #256
        ret
endfunc

/*
 * void ff_prores_idct_put_bayer_pair_neon(uint16_t *out, ptrdiff_t linesize,
 *                                         int32_t *blk0, int32_t *blk1,
 *                                         const int16_t *qmat,
 *                                         const uint16_t *lin_curve)
 */
function ff_prores_idct_put_bayer_pair_neon, export=1
        sub             sp,  sp,  #384
        stp             d8,  d9,  [sp, #0]
        stp             d10, d11, [sp, #16]
        stp             d12, d13, [sp, #32]
        stp             d14, d15, [sp, #48]

        movrel          x7, prores_bayer_consts

        mov             x6, x2
        BAYER_IDCT_BLOCK 1
        stp             q24, q25, [sp, #256]
        stp             q26, q27, [sp, #288]
        stp             q28, q29, [sp, #320]
        stp             q30, q31, [sp, #352]

        mov             x6, x3
        BAYER_IDCT_BLOCK 1

        ldp             q16, q17, [sp, #256]
        ldp             q18, q19, [sp, #288]
        ldp             q20, q21, [sp, #320]
        ldp             q22, q23, [sp, #352]

        lsl             x1, x1, #2
        BAYER_STORE_PAIR_ROW v16, v24, 1
        BAYER_STORE_PAIR_ROW v17, v25, 1
        BAYER_STORE_PAIR_ROW v18, v26, 1
        BAYER_STORE_PAIR_ROW v19, v27, 1
        BAYER_STORE_PAIR_ROW v20, v28, 1
        BAYER_STORE_PAIR_ROW v21, v29, 1
        BAYER_STORE_PAIR_ROW v22, v30, 1
        BAYER_STORE_PAIR_ROW v23, v31, 0

        ldp             d14, d15, [sp, #48]
        ldp             d12, d13, [sp, #32]
        ldp             d10, d11, [sp, #16]
        ldp             d8,  d9,  [sp, #0]
        add             sp,  sp,  #384
        ret
endfunc

/*
 * void ff_prores_dc_splat_bayer_pair_neon(uint16_t *out, ptrdiff_t linesize,
 *                                         int32_t *blk0, int32_t *blk1,
 *                                         const int16_t *qmat,
 *                                         const uint16_t *lin_curve)
 * Bit-exact DC-only paired Bayer splat (zeros blk0[0] & blk1[0], 0 stack).
 */
function ff_prores_dc_splat_bayer_pair_neon, export=1
        ldr             w6,  [x2]
        ldr             w7,  [x3]
        str             wzr, [x2]
        str             wzr, [x3]
        ldrsh           w8,  [x4]
        mul             w6,  w6, w8
        mul             w7,  w7, w8
        movi            v0.4s, #0
        ins             v0.s[0], w6
        ins             v0.s[1], w7
        sqxtn           v0.4h, v0.4s
        sxtl            v0.4s, v0.4h
        movi            v1.4s, #0x80, lsl #8
        add             v0.4s, v0.4s, v1.4s
        sqxtun          v0.4h, v0.4s

        ldr             q2, [x5]
        movi            v3.16b, #0
        ext             v3.16b, v2.16b, v3.16b, #2
        sub             v3.8h,  v3.8h,  v2.8h

        ushr            v4.8h, v0.8h, #13
        bic             v0.8h, #0xe0, lsl #8
        shl             v4.8h, v4.8h, #1
        shl             v5.8h, v4.8h, #8
        orr             v4.16b, v4.16b, v5.16b
        movi            v5.8h, #1, lsl #8
        add             v4.8h, v4.8h, v5.8h
        tbl             v6.16b, {v2.16b}, v4.16b
        tbl             v7.16b, {v3.16b}, v4.16b
        uxtl            v2.4s, v6.4h
        shl             v2.4s, v2.4s, #13
        movi            v3.4s, #0x10, lsl #8
        add             v2.4s, v2.4s, v3.4s
        umlal           v2.4s, v7.4h, v0.4h
        ushr            v2.4s, v2.4s, #13
        uqxtn           v2.4h, v2.4s
        dup             v0.4s, v2.s[0]

        lsl             x1, x1, #2
        stp             q0, q0, [x0]
        add             x0, x0, x1
        stp             q0, q0, [x0]
        add             x0, x0, x1
        stp             q0, q0, [x0]
        add             x0, x0, x1
        stp             q0, q0, [x0]
        add             x0, x0, x1
        stp             q0, q0, [x0]
        add             x0, x0, x1
        stp             q0, q0, [x0]
        add             x0, x0, x1
        stp             q0, q0, [x0]
        add             x0, x0, x1
        stp             q0, q0, [x0]
        ret
endfunc
