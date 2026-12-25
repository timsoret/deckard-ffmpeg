/*
 * AArch64 NEON VC3/DNxHD encoder DSP kernels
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

const dnxhd_zz_tbls, align=4
        // 0: g=0 lo (zz[0..7])
        .byte     0,   1,   2,   3,  16,  17,  32,  33,  18,  19,   4,   5,   6,   7,  20,  21
        // 1: g=1 lo (zz[8..15])
        .byte    34,  35,  48,  49, 255, 255,  50,  51,  36,  37,  22,  23,   8,   9,  10,  11
        // 2: g=1 hi
        .byte   255, 255, 255, 255,   0,   1, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255
        // 3: g=2 lo (zz[16..23])
        .byte    24,  25,  38,  39,  52,  53, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255
        // 4: g=2 hi
        .byte   255, 255, 255, 255, 255, 255,   2,   3,  16,  17,  32,  33,  18,  19,   4,   5
        // 5: g=3 lo (zz[24..31])
        .byte    54,  55,  40,  41,  26,  27,  12,  13,  14,  15,  28,  29,  42,  43,  56,  57
        // 6: g=4 hi (zz[32..39])
        .byte     6,   7,  20,  21,  34,  35,  48,  49,  50,  51,  36,  37,  22,  23,   8,   9
        // 7: g=5 lo (zz[40..47])
        .byte    58,  59,  44,  45,  30,  31,  46,  47,  60,  61, 255, 255, 255, 255, 255, 255
        // 8: g=5 hi
        .byte   255, 255, 255, 255, 255, 255, 255, 255, 255, 255,  10,  11,  24,  25,  38,  39
        // 9: g=6 lo (zz[48..55])
        .byte   255, 255, 255, 255, 255, 255, 255, 255, 255, 255,  62,  63, 255, 255, 255, 255
        // 10: g=6 hi
        .byte    52,  53,  54,  55,  40,  41,  26,  27,  12,  13, 255, 255,  14,  15,  28,  29
        // 11: g=7 hi (zz[56..63])
        .byte    42,  43,  56,  57,  58,  59,  44,  45,  30,  31,  46,  47,  60,  61,  62,  63
        // 12: bitmask for 64-bit nz_mask reduction
        .byte     1,   2,   4,   8,  16,  32,  64, 128,   1,   2,   4,   8,  16,  32,  64, 128
endconst

const dnxhd_inv_zigzag16, align=4
        .hword   1,  2,  6,  7, 15, 16, 28, 29
        .hword   3,  5,  8, 14, 17, 27, 30, 43
        .hword   4,  9, 13, 18, 26, 31, 42, 44
        .hword  10, 12, 19, 25, 32, 41, 45, 54
        .hword  11, 20, 24, 33, 40, 46, 53, 55
        .hword  21, 23, 34, 39, 47, 52, 56, 61
        .hword  22, 35, 38, 48, 51, 57, 60, 62
        .hword  36, 37, 49, 50, 58, 59, 63, 64
endconst

// Permute raster-order v0..v7 -> zigzag-order v16..v23, insert DC (w6) into v16.h[0],
// store to [x0], and compute 64-bit nz_mask (bit 0 cleared) into x0.
// Clobbers v16..v31, x7. Does not touch v8..v15.
.macro ZIGZAG_STORE_NZMASK
        movrel          x7, dnxhd_zz_tbls
        ld1             {v24.16b, v25.16b, v26.16b, v27.16b}, [x7], #64
        tbl             v16.16b, {v0.16b, v1.16b, v2.16b, v3.16b}, v24.16b
        tbl             v17.16b, {v0.16b, v1.16b, v2.16b, v3.16b}, v25.16b
        tbx             v17.16b, {v4.16b, v5.16b, v6.16b, v7.16b}, v26.16b
        tbl             v18.16b, {v0.16b, v1.16b, v2.16b, v3.16b}, v27.16b

        ld1             {v24.16b, v25.16b, v26.16b, v27.16b}, [x7], #64
        tbx             v18.16b, {v4.16b, v5.16b, v6.16b, v7.16b}, v24.16b
        tbl             v19.16b, {v0.16b, v1.16b, v2.16b, v3.16b}, v25.16b
        tbl             v20.16b, {v4.16b, v5.16b, v6.16b, v7.16b}, v26.16b
        tbl             v21.16b, {v0.16b, v1.16b, v2.16b, v3.16b}, v27.16b

        ld1             {v24.16b, v25.16b, v26.16b, v27.16b}, [x7], #64
        tbx             v21.16b, {v4.16b, v5.16b, v6.16b, v7.16b}, v24.16b
        tbl             v22.16b, {v0.16b, v1.16b, v2.16b, v3.16b}, v25.16b
        tbx             v22.16b, {v4.16b, v5.16b, v6.16b, v7.16b}, v26.16b
        tbl             v23.16b, {v4.16b, v5.16b, v6.16b, v7.16b}, v27.16b

        ins             v16.h[0], w6
        st1             {v16.8h, v17.8h, v18.8h, v19.8h}, [x0], #64
        st1             {v20.8h, v21.8h, v22.8h, v23.8h}, [x0]

        ldr             q24, [x7]
        cmtst           v16.8h, v16.8h, v16.8h
        cmtst           v17.8h, v17.8h, v17.8h
        cmtst           v18.8h, v18.8h, v18.8h
        cmtst           v19.8h, v19.8h, v19.8h
        cmtst           v20.8h, v20.8h, v20.8h
        cmtst           v21.8h, v21.8h, v21.8h
        cmtst           v22.8h, v22.8h, v22.8h
        cmtst           v23.8h, v23.8h, v23.8h

        uzp1            v16.16b, v16.16b, v17.16b
        uzp1            v18.16b, v18.16b, v19.16b
        uzp1            v20.16b, v20.16b, v21.16b
        uzp1            v22.16b, v22.16b, v23.16b

        and             v16.16b, v16.16b, v24.16b
        and             v18.16b, v18.16b, v24.16b
        and             v20.16b, v20.16b, v24.16b
        and             v22.16b, v22.16b, v24.16b

        addp            v16.16b, v16.16b, v18.16b
        addp            v20.16b, v20.16b, v22.16b
        addp            v16.16b, v16.16b, v20.16b
        addp            v16.16b, v16.16b, v16.16b
        fmov            x0, d16
        and             x0, x0, #~1
.endm

// In-register 8x8 16-bit transpose of v0..v7 -> v16..v23
.macro TRANSPOSE_8X8_TO_16_23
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

        trn1            v16.2d, v0.2d, v4.2d
        trn2            v20.2d, v0.2d, v4.2d
        trn1            v17.2d, v1.2d, v5.2d
        trn2            v21.2d, v1.2d, v5.2d
        trn1            v18.2d, v2.2d, v6.2d
        trn2            v22.2d, v2.2d, v6.2d
        trn1            v19.2d, v3.2d, v7.2d
        trn2            v23.2d, v3.2d, v7.2d
.endm

// Quantize one 8-element row (10-bit 444, bias == 0), accumulating OR into v24
.macro QUANT10_444_ROW_NOBIAS vr, qoff
        ldr             q16, [x2, #\qoff]
        cmlt            v17.8h, \vr\().8h, #0
        abs             v18.8h, \vr\().8h
        umull           v19.4s, v18.4h, v16.4h
        umull2          v20.4s, v18.8h, v16.8h
        shrn            v18.4h, v19.4s, #16
        shrn2           v18.8h, v20.4s, #16
        orr             v24.16b, v24.16b, v18.16b
        eor             \vr\().16b, v18.16b, v17.16b
        sub             \vr\().8h, \vr\().8h, v17.8h
.endm

// Quantize one 8-element row (10-bit 444, general bias in v25.4s, zero in v26.4s),
// accumulating OR into v24
.macro QUANT10_444_ROW_BIAS vr, qoff
        ldr             q16, [x2, #\qoff]
        cmlt            v17.8h, \vr\().8h, #0
        abs             v18.8h, \vr\().8h
        umull           v19.4s, v18.4h, v16.4h
        umull2          v20.4s, v18.8h, v16.8h
        add             v19.4s, v19.4s, v25.4s
        add             v20.4s, v20.4s, v25.4s
        smax            v19.4s, v19.4s, v26.4s
        smax            v20.4s, v20.4s, v26.4s
        shrn            v18.4h, v19.4s, #16
        shrn2           v18.8h, v20.4s, #16
        orr             v24.16b, v24.16b, v18.16b
        eor             \vr\().16b, v18.16b, v17.16b
        sub             \vr\().8h, \vr\().8h, v17.8h
.endm

// Quantize one 8-element row (10-bit DNxHD, shift = 18)
.macro QUANT10_ROW vr, qoff
        ldr             q16, [x2, #\qoff]
        cmlt            v17.8h, \vr\().8h, #0
        abs             v18.8h, \vr\().8h
        umull           v19.4s, v18.4h, v16.4h
        umull2          v20.4s, v18.8h, v16.8h
        shrn            v18.4h, v19.4s, #16
        shrn2           v18.8h, v20.4s, #16
        ushr            v18.8h, v18.8h, #2
        eor             \vr\().16b, v18.16b, v17.16b
        sub             \vr\().8h, \vr\().8h, v17.8h
.endm

// Quantize one 8-element row (8-bit QMAT_SHIFT = 21, bias == 0 fast path)
.macro QUANT8_ROW_NOBIAS vr, qoff
        ldp             q16, q17, [x2, #\qoff]
        cmlt            v18.8h, \vr\().8h, #0
        abs             v19.8h, \vr\().8h
        uxtl            v20.4s, v19.4h
        uxtl2           v21.4s, v19.8h

        umull           v22.2d, v20.2s, v16.2s
        umull2          v23.2d, v20.4s, v16.4s
        shrn            v20.2s, v22.2d, #21
        shrn2           v20.4s, v23.2d, #21

        umull           v22.2d, v21.2s, v17.2s
        umull2          v23.2d, v21.4s, v17.4s
        shrn            v21.2s, v22.2d, #21
        shrn2           v21.4s, v23.2d, #21

        xtn             v19.4h, v20.4s
        xtn2            v19.8h, v21.4s
        eor             \vr\().16b, v19.16b, v18.16b
        sub             \vr\().8h, \vr\().8h, v18.8h
.endm

// Quantize one 8-element row (8-bit QMAT_SHIFT = 21, exact 64-bit product)
// v25.2d = bias (int64_t), x2 points to int32_t qmat[64]
.macro QUANT8_ROW vr, qoff
        ldp             q16, q17, [x2, #\qoff]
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

        xtn             v19.4h, v20.4s
        xtn2            v19.8h, v21.4s
        eor             \vr\().16b, v19.16b, v18.16b
        sub             \vr\().8h, \vr\().8h, v18.8h
.endm

// Horizontal bitwise-OR of v24.8h, compare max_qcoeff (w4) < max -> store to [x5]
.macro STORE_OVERFLOW_FROM_V24
        ext             v16.16b, v24.16b, v24.16b, #8
        orr             v24.8b, v24.8b, v16.8b
        rev64           v16.2s, v24.2s
        orr             v24.8b, v24.8b, v16.8b
        umov            w7, v24.h[0]
        umov            w8, v24.h[1]
        orr             w7, w7, w8
        cmp             w4, w7
        cset            w7, lt
        str             w7, [x5]
.endm

// Track last_non_zero_p1 into v28.8h across raster v0..v7 (bit 0 already 0 before DC restore)
.macro FIND_LAST_NONZERO_P1
        movrel          x7, dnxhd_inv_zigzag16
        movi            v28.8h, #1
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
        sub             w9, w9, #1
.endm

// void ff_get_pixels_8x4_sym_neon(int16_t *restrict block, const uint8_t *pixels,
//                                 ptrdiff_t line_size)
function ff_get_pixels_8x4_sym_neon, export=1
        ldr             d0, [x1]
        add             x1, x1, x2
        ldr             d1, [x1]
        add             x1, x1, x2
        ldr             d2, [x1]
        add             x1, x1, x2
        ldr             d3, [x1]
        uxtl            v0.8h, v0.8b
        uxtl            v1.8h, v1.8b
        uxtl            v2.8h, v2.8b
        uxtl            v3.8h, v3.8b
        stp             q0, q1, [x0, #0]
        stp             q2, q3, [x0, #32]
        stp             q3, q2, [x0, #64]
        stp             q1, q0, [x0, #96]
        ret
endfunc

// uint64_t ff_dnxhd_quantize_10bit_444_zz_neon(int16_t *dst_zz,
//                                              const int16_t *src_dct,
//                                              const uint16_t *qmat16,
//                                              int bias, int max_qcoeff,
//                                              int *overflow)
function ff_dnxhd_quantize_10bit_444_zz_neon, export=1
        ldrsh           w6, [x1]
        add             w6, w6, #2
        asr             w6, w6, #2
        ld1             {v0.8h, v1.8h, v2.8h, v3.8h}, [x1], #64
        ld1             {v4.8h, v5.8h, v6.8h, v7.8h}, [x1]
        ins             v0.h[0], wzr
        movi            v24.8h, #0

        cbnz            w3, 1f

        QUANT10_444_ROW_NOBIAS v0,   0
        QUANT10_444_ROW_NOBIAS v1,  16
        QUANT10_444_ROW_NOBIAS v2,  32
        QUANT10_444_ROW_NOBIAS v3,  48
        QUANT10_444_ROW_NOBIAS v4,  64
        QUANT10_444_ROW_NOBIAS v5,  80
        QUANT10_444_ROW_NOBIAS v6,  96
        QUANT10_444_ROW_NOBIAS v7, 112
        b               2f

1:
        dup             v25.4s, w3
        movi            v26.4s, #0
        QUANT10_444_ROW_BIAS v0,   0
        QUANT10_444_ROW_BIAS v1,  16
        QUANT10_444_ROW_BIAS v2,  32
        QUANT10_444_ROW_BIAS v3,  48
        QUANT10_444_ROW_BIAS v4,  64
        QUANT10_444_ROW_BIAS v5,  80
        QUANT10_444_ROW_BIAS v6,  96
        QUANT10_444_ROW_BIAS v7, 112

2:
        STORE_OVERFLOW_FROM_V24
        ZIGZAG_STORE_NZMASK
        ret
endfunc

// uint64_t ff_dnxhd_quantize_10bit_zz_neon(int16_t *dst_zz,
//                                          const int16_t *src_dct,
//                                          const uint16_t *qmat16)
function ff_dnxhd_quantize_10bit_zz_neon, export=1
        ldrsh           w6, [x1]
        add             w6, w6, #2
        asr             w6, w6, #2
        ld1             {v0.8h, v1.8h, v2.8h, v3.8h}, [x1], #64
        ld1             {v4.8h, v5.8h, v6.8h, v7.8h}, [x1]
        ins             v0.h[0], wzr

        QUANT10_ROW     v0,   0
        QUANT10_ROW     v1,  16
        QUANT10_ROW     v2,  32
        QUANT10_ROW     v3,  48
        QUANT10_ROW     v4,  64
        QUANT10_ROW     v5,  80
        QUANT10_ROW     v6,  96
        QUANT10_ROW     v7, 112

        ZIGZAG_STORE_NZMASK
        ret
endfunc

// uint64_t ff_dnxhd_quantize_8bit_zz_neon(int16_t *dst_zz,
//                                         const int16_t *src_dct,
//                                         const int *qmat, int bias)
function ff_dnxhd_quantize_8bit_zz_neon, export=1
        ldrsh           w6, [x1]
        add             w6, w6, #4
        add             w7, w6, #7
        cmp             w6, #0
        csel            w6, w7, w6, lt
        asr             w6, w6, #3

        ld1             {v0.8h, v1.8h, v2.8h, v3.8h}, [x1], #64
        ld1             {v4.8h, v5.8h, v6.8h, v7.8h}, [x1]
        ins             v0.h[0], wzr
        cbnz            w3, 1f

        QUANT8_ROW_NOBIAS v0,   0
        QUANT8_ROW_NOBIAS v1,  32
        QUANT8_ROW_NOBIAS v2,  64
        QUANT8_ROW_NOBIAS v3,  96
        QUANT8_ROW_NOBIAS v4, 128
        QUANT8_ROW_NOBIAS v5, 160
        QUANT8_ROW_NOBIAS v6, 192
        QUANT8_ROW_NOBIAS v7, 224
        b               2f

1:
        sxtw            x3, w3
        dup             v25.2d, x3

        QUANT8_ROW      v0,   0
        QUANT8_ROW      v1,  32
        QUANT8_ROW      v2,  64
        QUANT8_ROW      v3,  96
        QUANT8_ROW      v4, 128
        QUANT8_ROW      v5, 160
        QUANT8_ROW      v6, 192
        QUANT8_ROW      v7, 224

2:
        ZIGZAG_STORE_NZMASK
        ret
endfunc

// int ff_dnxhd_quantize_10bit_444_perm_neon(int16_t *block, const uint16_t *qmat16,
//                                           int bias, int max_qcoeff,
//                                           int *overflow, int perm_type)
function ff_dnxhd_quantize_10bit_444_perm_neon, export=1
        // Shift args to match helper macros: x0=block, x2=qmat16, w3=bias, w4=max_qcoeff, x5=overflow, w10=perm_type
        mov             w10, w5
        mov             x5, x4
        mov             w4, w3
        mov             w3, w2
        mov             x2, x1

        ldrsh           w6, [x0]
        add             w6, w6, #2
        asr             w6, w6, #2
        mov             x1, x0
        ld1             {v0.8h, v1.8h, v2.8h, v3.8h}, [x1], #64
        ld1             {v4.8h, v5.8h, v6.8h, v7.8h}, [x1]
        ins             v0.h[0], wzr
        movi            v24.8h, #0

        cbnz            w3, 1f
        QUANT10_444_ROW_NOBIAS v0,   0
        QUANT10_444_ROW_NOBIAS v1,  16
        QUANT10_444_ROW_NOBIAS v2,  32
        QUANT10_444_ROW_NOBIAS v3,  48
        QUANT10_444_ROW_NOBIAS v4,  64
        QUANT10_444_ROW_NOBIAS v5,  80
        QUANT10_444_ROW_NOBIAS v6,  96
        QUANT10_444_ROW_NOBIAS v7, 112
        b               2f

1:
        dup             v25.4s, w3
        movi            v26.4s, #0
        QUANT10_444_ROW_BIAS v0,   0
        QUANT10_444_ROW_BIAS v1,  16
        QUANT10_444_ROW_BIAS v2,  32
        QUANT10_444_ROW_BIAS v3,  48
        QUANT10_444_ROW_BIAS v4,  64
        QUANT10_444_ROW_BIAS v5,  80
        QUANT10_444_ROW_BIAS v6,  96
        QUANT10_444_ROW_BIAS v7, 112

2:
        STORE_OVERFLOW_FROM_V24
        FIND_LAST_NONZERO_P1
        ins             v0.h[0], w6

        // FF_IDCT_PERM_TRANSPOSE == 3
        cmp             w10, #3
        b.ne            3f
        TRANSPOSE_8X8_TO_16_23
        st1             {v16.8h, v17.8h, v18.8h, v19.8h}, [x0], #64
        st1             {v20.8h, v21.8h, v22.8h, v23.8h}, [x0]
        mov             w0, w9
        ret

3:
        st1             {v0.8h, v1.8h, v2.8h, v3.8h}, [x0], #64
        st1             {v4.8h, v5.8h, v6.8h, v7.8h}, [x0]
        mov             w0, w9
        ret
endfunc

// int ff_dnxhd_quantize_10bit_perm_neon(int16_t *block, const uint16_t *qmat16,
//                                       int perm_type)
function ff_dnxhd_quantize_10bit_perm_neon, export=1
        mov             w10, w2
        mov             x2, x1

        ldrsh           w6, [x0]
        add             w6, w6, #2
        asr             w6, w6, #2
        mov             x1, x0
        ld1             {v0.8h, v1.8h, v2.8h, v3.8h}, [x1], #64
        ld1             {v4.8h, v5.8h, v6.8h, v7.8h}, [x1]
        ins             v0.h[0], wzr

        QUANT10_ROW     v0,   0
        QUANT10_ROW     v1,  16
        QUANT10_ROW     v2,  32
        QUANT10_ROW     v3,  48
        QUANT10_ROW     v4,  64
        QUANT10_ROW     v5,  80
        QUANT10_ROW     v6,  96
        QUANT10_ROW     v7, 112

        FIND_LAST_NONZERO_P1
        ins             v0.h[0], w6

        cmp             w10, #3
        b.ne            1f
        TRANSPOSE_8X8_TO_16_23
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

// int ff_dnxhd_mb_var_10_neon(const uint16_t *pix, ptrdiff_t linesize)
function ff_dnxhd_mb_var_10_neon, export=1
        add             x3, x0, x1
        lsl             x1, x1, #1
        movi            v4.4s, #0
        movi            v5.4s, #0
        movi            v6.4s, #0
        movi            v7.4s, #0
        movi            v16.4s, #0
        movi            v17.4s, #0
        mov             w2, #8

1:
        ldp             q0, q1, [x0]
        ldp             q2, q3, [x3]
        add             x0, x0, x1
        add             x3, x3, x1
        ushr            v0.8h, v0.8h, #6
        ushr            v1.8h, v1.8h, #6
        ushr            v2.8h, v2.8h, #6
        ushr            v3.8h, v3.8h, #6
        uadalp          v4.4s, v0.8h
        uadalp          v7.4s, v2.8h
        uadalp          v4.4s, v1.8h
        uadalp          v7.4s, v3.8h
        umlal           v5.4s,  v0.4h, v0.4h
        umlal2          v6.4s,  v0.8h, v0.8h
        umlal           v16.4s, v2.4h, v2.4h
        umlal2          v17.4s, v2.8h, v2.8h
        umlal           v5.4s,  v1.4h, v1.4h
        umlal2          v6.4s,  v1.8h, v1.8h
        umlal           v16.4s, v3.4h, v3.4h
        umlal2          v17.4s, v3.8h, v3.8h
        subs            w2, w2, #1
        b.ne            1b

        add             v4.4s, v4.4s, v7.4s
        add             v5.4s, v5.4s, v6.4s
        add             v16.4s, v16.4s, v17.4s
        add             v5.4s, v5.4s, v16.4s
        addv            s4, v4.4s
        addv            s5, v5.4s
        fmov            w0, s4
        fmov            w1, s5
        lsr             w0, w0, #8
        lsr             w1, w1, #8
        msub            w0, w0, w0, w1
        ret
endfunc

// int ff_dnxhd_ssd_block_neon(const int16_t *qblock, const int16_t *block)
function ff_dnxhd_ssd_block_neon, export=1
        movi            v16.4s, #0
        movi            v17.4s, #0
        ld1             {v0.8h, v1.8h, v2.8h, v3.8h}, [x0], #64
        ld1             {v4.8h, v5.8h, v6.8h, v7.8h}, [x1], #64
        sub             v0.8h, v4.8h, v0.8h
        sub             v1.8h, v5.8h, v1.8h
        sub             v2.8h, v6.8h, v2.8h
        sub             v3.8h, v7.8h, v3.8h
        smlal           v16.4s, v0.4h, v0.4h
        smlal2          v17.4s, v0.8h, v0.8h
        smlal           v16.4s, v1.4h, v1.4h
        smlal2          v17.4s, v1.8h, v1.8h
        smlal           v16.4s, v2.4h, v2.4h
        smlal2          v17.4s, v2.8h, v2.8h
        smlal           v16.4s, v3.4h, v3.4h
        smlal2          v17.4s, v3.8h, v3.8h

        ld1             {v0.8h, v1.8h, v2.8h, v3.8h}, [x0]
        ld1             {v4.8h, v5.8h, v6.8h, v7.8h}, [x1]
        sub             v0.8h, v4.8h, v0.8h
        sub             v1.8h, v5.8h, v1.8h
        sub             v2.8h, v6.8h, v2.8h
        sub             v3.8h, v7.8h, v3.8h
        smlal           v16.4s, v0.4h, v0.4h
        smlal2          v17.4s, v0.8h, v0.8h
        smlal           v16.4s, v1.4h, v1.4h
        smlal2          v17.4s, v1.8h, v1.8h
        smlal           v16.4s, v2.4h, v2.4h
        smlal2          v17.4s, v2.8h, v2.8h
        smlal           v16.4s, v3.4h, v3.4h
        smlal2          v17.4s, v3.8h, v3.8h

        add             v16.4s, v16.4s, v17.4s
        addv            s16, v16.4s
        fmov            w0, s16
        ret
endfunc
