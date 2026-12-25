/*
 * AArch64 NEON MPEG video encoder 8-bit quantization (QMAT_SHIFT = 21)
 *
 * Copyright (c) 2026 Deckard FFmpeg contributors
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

const mpv_inv_zigzag16_neon, align=4
        .hword   1,  2,  6,  7, 15, 16, 28, 29
        .hword   3,  5,  8, 14, 17, 27, 30, 43
        .hword   4,  9, 13, 18, 26, 31, 42, 44
        .hword  10, 12, 19, 25, 32, 41, 45, 54
        .hword  11, 20, 24, 33, 40, 46, 53, 55
        .hword  21, 23, 34, 39, 47, 52, 56, 61
        .hword  22, 35, 38, 48, 51, 57, 60, 62
        .hword  36, 37, 49, 50, 58, 59, 63, 64
endconst

// Quantize one 8-element row (QMAT_SHIFT = 21, bias == 0 fast path)
.macro MPV_QUANT_Q21_ROW_NOBIAS vr, qoff
        ldp             q16, q17, [x1, #\qoff]
        cmlt            v18.8h, \vr\().8h, #0
        abs             v19.8h, \vr\().8h
        uxtl            v20.4s, v19.4h
        uxtl2           v21.4s, v19.8h

        umull           v22.2d, v20.2s, v16.2s
        umull2          v23.2d, v20.4s, v16.4s
        shrn            v20.2s, v22.2d, #21
        shrn2           v20.4s, v23.2d, #21
        orr             v24.16b, v24.16b, v20.16b

        umull           v22.2d, v21.2s, v17.2s
        umull2          v23.2d, v21.4s, v17.4s
        shrn            v21.2s, v22.2d, #21
        shrn2           v21.4s, v23.2d, #21
        orr             v24.16b, v24.16b, v21.16b

        xtn             v19.4h, v20.4s
        xtn2            v19.8h, v21.4s
        eor             \vr\().16b, v19.16b, v18.16b
        sub             \vr\().8h, \vr\().8h, v18.8h
.endm

// Quantize one 8-element row using 64-bit product ((|b| * qmat + bias) >> 21),
// accumulate bitwise-OR of 32-bit abs levels into v24.4s.
.macro MPV_QUANT_Q21_ROW vr, qoff
        ldp             q16, q17, [x1, #\qoff]
        cmlt            v18.8h, \vr\().8h, #0
        abs             v19.8h, \vr\().8h
        uxtl            v20.4s, v19.4h
        uxtl2           v21.4s, v19.8h

        umull           v22.2d, v20.2s, v16.2s
        umull2          v23.2d, v20.4s, v16.4s
        add             v22.2d, v22.2d, v25.2d
        add             v23.2d, v23.2d, v25.2d
        cmge            v26.2d, v22.2d, #0
        cmge            v27.2d, v23.2d, #0
        and             v22.16b, v22.16b, v26.16b
        and             v23.16b, v23.16b, v27.16b
        shrn            v20.2s, v22.2d, #21
        shrn2           v20.4s, v23.2d, #21
        orr             v24.16b, v24.16b, v20.16b

        umull           v22.2d, v21.2s, v17.2s
        umull2          v23.2d, v21.4s, v17.4s
        add             v22.2d, v22.2d, v25.2d
        add             v23.2d, v23.2d, v25.2d
        cmge            v26.2d, v22.2d, #0
        cmge            v27.2d, v23.2d, #0
        and             v22.16b, v22.16b, v26.16b
        and             v23.16b, v23.16b, v27.16b
        shrn            v21.2s, v22.2d, #21
        shrn2           v21.4s, v23.2d, #21
        orr             v24.16b, v24.16b, v21.16b

        xtn             v19.4h, v20.4s
        xtn2            v19.8h, v21.4s
        eor             \vr\().16b, v19.16b, v18.16b
        sub             \vr\().8h, \vr\().8h, v18.8h
.endm

// int ff_mpv_quantize_q21_neon(int16_t *block, const int *qmat, int bias,
//                              int start_last_p1, int perm_type, int *max_out)
// x0 = block, x1 = qmat, w2 = bias, w3 = start_last_p1, w4 = perm_type, x5 = max_out
function ff_mpv_quantize_q21_neon, export=1
        mov             x6, x0
        ld1             {v0.8h, v1.8h, v2.8h, v3.8h}, [x6], #64
        ld1             {v4.8h, v5.8h, v6.8h, v7.8h}, [x6]

        movi            v24.4s, #0
        cbnz            w2, 2f

        MPV_QUANT_Q21_ROW_NOBIAS v0,   0
        MPV_QUANT_Q21_ROW_NOBIAS v1,  32
        MPV_QUANT_Q21_ROW_NOBIAS v2,  64
        MPV_QUANT_Q21_ROW_NOBIAS v3,  96
        MPV_QUANT_Q21_ROW_NOBIAS v4, 128
        MPV_QUANT_Q21_ROW_NOBIAS v5, 160
        MPV_QUANT_Q21_ROW_NOBIAS v6, 192
        MPV_QUANT_Q21_ROW_NOBIAS v7, 224
        b               3f

2:
        sxtw            x2, w2
        dup             v25.2d, x2

        MPV_QUANT_Q21_ROW v0,   0
        MPV_QUANT_Q21_ROW v1,  32
        MPV_QUANT_Q21_ROW v2,  64
        MPV_QUANT_Q21_ROW v3,  96
        MPV_QUANT_Q21_ROW v4, 128
        MPV_QUANT_Q21_ROW v5, 160
        MPV_QUANT_Q21_ROW v6, 192
        MPV_QUANT_Q21_ROW v7, 224

3:
        // Horizontal bitwise-OR of v24.4s -> *max_out
        ext             v16.16b, v24.16b, v24.16b, #8
        orr             v24.8b, v24.8b, v16.8b
        umov            w6, v24.s[0]
        umov            w7, v24.s[1]
        orr             w6, w6, w7
        str             w6, [x5]

        // Compute last_non_zero_p1 using inv_zigzag_direct16
        movrel          x7, mpv_inv_zigzag16_neon
        dup             v28.8h, w3
        ld1             {v16.8h, v17.8h, v18.8h, v19.8h}, [x7], #64
        cmtst           v20.8h, v0.8h, v0.8h
        cmtst           v21.8h, v1.8h, v1.8h
        cmtst           v22.8h, v2.8h, v2.8h
        cmtst           v23.8h, v3.8h, v3.8h
        and             v16.16b, v16.16b, v20.16b
        and             v17.16b, v17.16b, v21.16b
        and             v18.16b, v18.16b, v22.16b
        and             v19.16b, v19.16b, v23.16b
        umax            v16.8h, v16.8h, v17.8h
        umax            v18.8h, v18.8h, v19.8h
        umax            v28.8h, v28.8h, v16.8h
        umax            v28.8h, v28.8h, v18.8h

        ld1             {v16.8h, v17.8h, v18.8h, v19.8h}, [x7]
        cmtst           v20.8h, v4.8h, v4.8h
        cmtst           v21.8h, v5.8h, v5.8h
        cmtst           v22.8h, v6.8h, v6.8h
        cmtst           v23.8h, v7.8h, v7.8h
        and             v16.16b, v16.16b, v20.16b
        and             v17.16b, v17.16b, v21.16b
        and             v18.16b, v18.16b, v22.16b
        and             v19.16b, v19.16b, v23.16b
        umax            v16.8h, v16.8h, v17.8h
        umax            v18.8h, v18.8h, v19.8h
        umax            v28.8h, v28.8h, v16.8h
        umax            v28.8h, v28.8h, v18.8h
        umaxv           h28, v28.8h
        umov            w9, v28.h[0]

        // Dispatch permutation:
        // FF_IDCT_PERM_NONE == 0, FF_IDCT_PERM_TRANSPOSE == 3, FF_IDCT_PERM_PARTTRANS == 4
        cbz             w4, 1f

        // Both PARTTRANS and TRANSPOSE start with 4x4 quadrant transposes:
        trn1            v16.8h, v0.8h, v1.8h
        trn2            v17.8h, v0.8h, v1.8h
        trn1            v18.8h, v2.8h, v3.8h
        trn2            v19.8h, v2.8h, v3.8h
        trn1            v20.8h, v4.8h, v5.8h
        trn2            v21.8h, v4.8h, v5.8h
        trn1            v22.8h, v6.8h, v7.8h
        trn2            v23.8h, v6.8h, v7.8h

        trn1            v0.4s,  v16.4s, v18.4s
        trn2            v2.4s,  v16.4s, v18.4s
        trn1            v1.4s,  v17.4s, v19.4s
        trn2            v3.4s,  v17.4s, v19.4s
        trn1            v4.4s,  v20.4s, v22.4s
        trn2            v6.4s,  v20.4s, v22.4s
        trn1            v5.4s,  v21.4s, v23.4s
        trn2            v7.4s,  v21.4s, v23.4s

        // If FF_IDCT_PERM_PARTTRANS (4), we are done!
        cmp             w4, #4
        b.eq            1f

        // Complete full 8x8 FF_IDCT_PERM_TRANSPOSE (3)
        trn1            v16.2d, v0.2d, v4.2d
        trn2            v20.2d, v0.2d, v4.2d
        trn1            v17.2d, v1.2d, v5.2d
        trn2            v21.2d, v1.2d, v5.2d
        trn1            v18.2d, v2.2d, v6.2d
        trn2            v22.2d, v2.2d, v6.2d
        trn1            v19.2d, v3.2d, v7.2d
        trn2            v23.2d, v3.2d, v7.2d

        st1             {v16.8h, v17.8h, v18.8h, v19.8h}, [x0], #64
        st1             {v20.8h, v21.8h, v22.8h, v23.8h}, [x0]
        mov             w0, w9
        ret

1:
        st1             {v0.8h, v1.8h, v2.8h, v3.8h}, [x0], #64
        st1             {v4.8h, v5.8h, v6.8h, v7.8h}, [x0]
        mov             w0, w9
        ret
endfunc
