/*
 * AArch64 NEON texture block compression (DXT1, DXT5, DXT5-YCoCg)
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

const enc_tables, align=4
// Offset 0: Alpha remap LUT [1, 7, 6, 5, 4, 3, 2, 0]
.L_alpha_lut:
        .byte   1, 7, 6, 5, 4, 3, 2, 0,  0, 0, 0, 0, 0, 0, 0, 0
// Offset 16: bit0/bit1 mask weights for 4-pixel 2-bit index packing
.L_b0_wt:
        .word   0x01, 0x04, 0x10, 0x40
.L_b1_wt:
        .word   0x02, 0x08, 0x20, 0x80
// Offset 48: 16-bit bit weights for first-index tie-breaking (lanes 0..3 -> 1,2,4,8; 4..7 -> 16..128)
.L_bit4_lo:
        .word   1, 2, 4, 8
.L_bit4_hi:
        .word   16, 32, 64, 128
// Offset 80: w1tab [3, 0, 2, 1]
.L_w1tab:
        .byte   3, 0, 2, 1, 0, 0, 0, 0,  0, 0, 0, 0, 0, 0, 0, 0
// Offset 96: mask byte broadcast [0,0,0,0, 1,1,1,1, 2,2,2,2, 3,3,3,3]
.L_mask_rep:
        .byte   0,0,0,0, 1,1,1,1, 2,2,2,2, 3,3,3,3
// Offset 112: 2-bit right shifts [0, -2, -4, -6] x2 (for ushl on 8h)
.L_2bit_shr:
        .short  0, -2, -4, -6, 0, -2, -4, -6
// Offset 128: Float/int constants
.L_f_255:
        .float  255.0, 255.0, 255.0, 255.0
.L_f_misc:
        .float  0.364705890417099, 63.0, 31.0, 0.5   // 93.0f/255.0f = 0x3eba2e8c
.L_clip_max:
        .word   31, 63, 31, 0
.L_d_512:
        .double 512.0, 512.0
// Offset 192: sqdmulh /3 constant (10923)
.L_rcp3:
        .short  10923, 10923, 10923, 10923, 10923, 10923, 10923, 10923
endconst

const arm64_match5, align=4
        .byte    0,  0,  0,  0,  0,  1,  0,  1,  1,  0,  1,  0,  1,  0,  1,  1
        .byte    1,  1,  2,  0,  2,  0,  0,  4,  2,  1,  2,  1,  2,  1,  3,  0
        .byte    3,  0,  3,  0,  3,  1,  1,  5,  3,  2,  3,  2,  4,  0,  4,  0
        .byte    4,  1,  4,  1,  4,  2,  4,  2,  4,  2,  3,  5,  5,  1,  5,  1
        .byte    5,  2,  4,  4,  5,  3,  5,  3,  5,  3,  6,  2,  6,  2,  6,  2
        .byte    6,  3,  5,  5,  6,  4,  6,  4,  4,  8,  7,  3,  7,  3,  7,  3
        .byte    7,  4,  7,  4,  7,  4,  7,  5,  5,  9,  7,  6,  7,  6,  8,  4
        .byte    8,  4,  8,  5,  8,  5,  8,  6,  8,  6,  8,  6,  7,  9,  9,  5
        .byte    9,  5,  9,  6,  8,  8,  9,  7,  9,  7,  9,  7, 10,  6, 10,  6
        .byte   10,  6, 10,  7,  9,  9, 10,  8, 10,  8,  8, 12, 11,  7, 11,  7
        .byte   11,  7, 11,  8, 11,  8, 11,  8, 11,  9,  9, 13, 11, 10, 11, 10
        .byte   12,  8, 12,  8, 12,  9, 12,  9, 12, 10, 12, 10, 12, 10, 11, 13
        .byte   13,  9, 13,  9, 13, 10, 12, 12, 13, 11, 13, 11, 13, 11, 14, 10
        .byte   14, 10, 14, 10, 14, 11, 13, 13, 14, 12, 14, 12, 12, 16, 15, 11
        .byte   15, 11, 15, 11, 15, 12, 15, 12, 15, 12, 15, 13, 13, 17, 15, 14
        .byte   15, 14, 16, 12, 16, 12, 16, 13, 16, 13, 16, 14, 16, 14, 16, 14
        .byte   15, 17, 17, 13, 17, 13, 17, 14, 16, 16, 17, 15, 17, 15, 17, 15
        .byte   18, 14, 18, 14, 18, 14, 18, 15, 17, 17, 18, 16, 18, 16, 16, 20
        .byte   19, 15, 19, 15, 19, 15, 19, 16, 19, 16, 19, 16, 19, 17, 17, 21
        .byte   19, 18, 19, 18, 20, 16, 20, 16, 20, 17, 20, 17, 20, 18, 20, 18
        .byte   20, 18, 19, 21, 21, 17, 21, 17, 21, 18, 20, 20, 21, 19, 21, 19
        .byte   21, 19, 22, 18, 22, 18, 22, 18, 22, 19, 21, 21, 22, 20, 22, 20
        .byte   20, 24, 23, 19, 23, 19, 23, 19, 23, 20, 23, 20, 23, 20, 23, 21
        .byte   21, 25, 23, 22, 23, 22, 24, 20, 24, 20, 24, 21, 24, 21, 24, 22
        .byte   24, 22, 24, 22, 23, 25, 25, 21, 25, 21, 25, 22, 24, 24, 25, 23
        .byte   25, 23, 25, 23, 26, 22, 26, 22, 26, 22, 26, 23, 25, 25, 26, 24
        .byte   26, 24, 24, 28, 27, 23, 27, 23, 27, 23, 27, 24, 27, 24, 27, 24
        .byte   27, 25, 25, 29, 27, 26, 27, 26, 28, 24, 28, 24, 28, 25, 28, 25
        .byte   28, 26, 28, 26, 28, 26, 27, 29, 29, 25, 29, 25, 29, 26, 28, 28
        .byte   29, 27, 29, 27, 29, 27, 30, 26, 30, 26, 30, 26, 30, 27, 29, 29
        .byte   30, 28, 30, 28, 30, 28, 31, 27, 31, 27, 31, 27, 31, 28, 31, 28
        .byte   31, 28, 31, 29, 31, 29, 31, 30, 31, 30, 31, 30, 31, 31, 31, 31
endconst

const arm64_match6, align=4
        .byte    0,  0,  0,  1,  1,  0,  1,  0,  1,  1,  2,  0,  2,  1,  3,  0
        .byte    3,  0,  3,  1,  4,  0,  4,  0,  4,  1,  5,  0,  5,  1,  6,  0
        .byte    6,  0,  6,  1,  7,  0,  7,  0,  7,  1,  8,  0,  8,  1,  8,  1
        .byte    8,  2,  9,  1,  9,  2,  9,  2,  9,  3, 10,  2, 10,  3, 10,  3
        .byte   10,  4, 11,  3, 11,  4, 11,  4, 11,  5, 12,  4, 12,  5, 12,  5
        .byte   12,  6, 13,  5, 13,  6,  8, 16, 13,  7, 14,  6, 14,  7,  9, 17
        .byte   14,  8, 15,  7, 15,  8, 11, 16, 15,  9, 15, 10, 16,  8, 16,  9
        .byte   16, 10, 15, 13, 17,  9, 17, 10, 17, 11, 15, 16, 18, 10, 18, 11
        .byte   18, 12, 16, 16, 19, 11, 19, 12, 19, 13, 17, 17, 20, 12, 20, 13
        .byte   20, 14, 19, 16, 21, 13, 21, 14, 21, 15, 20, 17, 22, 14, 22, 15
        .byte   25, 10, 22, 16, 23, 15, 23, 16, 26, 11, 23, 17, 24, 16, 24, 17
        .byte   27, 12, 24, 18, 25, 17, 25, 18, 28, 13, 25, 19, 26, 18, 26, 19
        .byte   29, 14, 26, 20, 27, 19, 27, 20, 30, 15, 27, 21, 28, 20, 28, 21
        .byte   28, 21, 28, 22, 29, 21, 29, 22, 24, 32, 29, 23, 30, 22, 30, 23
        .byte   25, 33, 30, 24, 31, 23, 31, 24, 27, 32, 31, 25, 31, 26, 32, 24
        .byte   32, 25, 32, 26, 31, 29, 33, 25, 33, 26, 33, 27, 31, 32, 34, 26
        .byte   34, 27, 34, 28, 32, 32, 35, 27, 35, 28, 35, 29, 33, 33, 36, 28
        .byte   36, 29, 36, 30, 35, 32, 37, 29, 37, 30, 37, 31, 36, 33, 38, 30
        .byte   38, 31, 41, 26, 38, 32, 39, 31, 39, 32, 42, 27, 39, 33, 40, 32
        .byte   40, 33, 43, 28, 40, 34, 41, 33, 41, 34, 44, 29, 41, 35, 42, 34
        .byte   42, 35, 45, 30, 42, 36, 43, 35, 43, 36, 46, 31, 43, 37, 44, 36
        .byte   44, 37, 44, 37, 44, 38, 45, 37, 45, 38, 40, 48, 45, 39, 46, 38
        .byte   46, 39, 41, 49, 46, 40, 47, 39, 47, 40, 43, 48, 47, 41, 47, 42
        .byte   48, 40, 48, 41, 48, 42, 47, 45, 49, 41, 49, 42, 49, 43, 47, 48
        .byte   50, 42, 50, 43, 50, 44, 48, 48, 51, 43, 51, 44, 51, 45, 49, 49
        .byte   52, 44, 52, 45, 52, 46, 51, 48, 53, 45, 53, 46, 53, 47, 52, 49
        .byte   54, 46, 54, 47, 57, 42, 54, 48, 55, 47, 55, 48, 58, 43, 55, 49
        .byte   56, 48, 56, 49, 59, 44, 56, 50, 57, 49, 57, 50, 60, 45, 57, 51
        .byte   58, 50, 58, 51, 61, 46, 58, 52, 59, 51, 59, 52, 62, 47, 59, 53
        .byte   60, 52, 60, 53, 60, 53, 60, 54, 61, 53, 61, 54, 61, 54, 61, 55
        .byte   62, 54, 62, 55, 62, 55, 62, 56, 63, 55, 63, 56, 63, 56, 63, 57
        .byte   63, 58, 63, 59, 63, 59, 63, 60, 63, 61, 63, 62, 63, 62, 63, 63
endconst

//=============================================================================
// Macro: load 4x4 RGBA block from [x2], stride x1 (2*stride in x5, 3*stride in x6)
// Outputs: v0=R[0..15], v1=G[0..15], v2=B[0..15], v3=A[0..15]
//          Also leaves raw rows in v4, v5, v6, v7 for constant_color check!
//=============================================================================
.macro LOAD_RGBA_4x4_NEON
        ldr     q4, [x2]
        ldr     q5, [x2, x1]
        ldr     q6, [x2, x5]
        ldr     q7, [x2, x6]
        uzp1    v16.16b, v4.16b, v5.16b
        uzp2    v17.16b, v4.16b, v5.16b
        uzp1    v18.16b, v6.16b, v7.16b
        uzp2    v19.16b, v6.16b, v7.16b
        uzp1    v0.16b, v16.16b, v18.16b        // R[0..15]
        uzp2    v2.16b, v16.16b, v18.16b        // B[0..15]
        uzp1    v1.16b, v17.16b, v19.16b        // G[0..15]
        uzp2    v3.16b, v17.16b, v19.16b        // A[0..15]
.endm

//=============================================================================
// Macro: RGBA -> unscaled YCoCg (v0=R, v1=G, v2=B -> v0=Co, v1=Cg, v2=0, v3=Y)
// Clobbers v4..v7, v16..v19
//=============================================================================
.macro RGBA_TO_YCOCG_NEON
        uxtl    v4.8h, v0.8b                    // R_lo
        uxtl2   v5.8h, v0.16b                   // R_hi
        uxtl    v6.8h, v1.8b                    // G_lo
        uxtl2   v7.8h, v1.16b                   // G_hi
        uxtl    v16.8h, v2.8b                   // B_lo
        uxtl2   v17.8h, v2.16b                  // B_hi

        urshr   v6.8h, v6.8h, #1                // g_lo = (G + 1) >> 1
        urshr   v7.8h, v7.8h, #1                // g_hi

        add     v18.8h, v4.8h, v16.8h           // R + B
        add     v19.8h, v5.8h, v17.8h
        urshr   v18.8h, v18.8h, #2              // t_lo = (2 + R + B) >> 2
        urshr   v19.8h, v19.8h, #2              // t_hi

        // Co = 128 + ((R - B + 1) >> 1)
        sub     v4.8h, v4.8h, v16.8h
        sub     v5.8h, v5.8h, v17.8h
        srshr   v4.8h, v4.8h, #1                // exact (R - B + 1) >> 1!
        srshr   v5.8h, v5.8h, #1
        movi    v16.8h, #128
        add     v4.8h, v4.8h, v16.8h
        add     v5.8h, v5.8h, v16.8h
        sqxtun  v0.8b, v4.8h
        sqxtun2 v0.16b, v5.8h                   // v0 = Co[0..15]

        // Cg = 128 + g - t
        sub     v4.8h, v6.8h, v18.8h
        sub     v5.8h, v7.8h, v19.8h
        add     v4.8h, v4.8h, v16.8h
        add     v5.8h, v5.8h, v16.8h
        sqxtun  v1.8b, v4.8h
        sqxtun2 v1.16b, v5.8h                   // v1 = Cg[0..15]

        // Y = g + t
        add     v4.8h, v6.8h, v18.8h
        add     v5.8h, v7.8h, v19.8h
        sqxtun  v3.8b, v4.8h
        sqxtun2 v3.16b, v5.8h                   // v3 = Y[0..15]

        movi    v2.16b, #0                      // v2 = 0
.endm

//=============================================================================
// Internal helper: compress_alpha_neon_core
// Input:  v3 = alpha[0..15] (uint8), x0 = dst (8 bytes), x19 = &enc_tables
// Preserves: x0..x6, x19..x28, v0, v1, v2
// Clobbers:  x9..x15, v4..v7, v16..v21
//=============================================================================
function compress_alpha_neon_core
        uminv   b4, v3.16b
        umaxv   b5, v3.16b
        umov    w9, v4.b[0]                     // mn
        umov    w10, v5.b[0]                    // mx
        orr     w11, w10, w9, lsl #8            // mx | (mn << 8)
        cmp     w9, w10
        b.ne    1f
        str     x11, [x0]                       // mono-alpha: bytes 2..7 = 0!
        ret
1:
        sub     w12, w10, w9                    // dist = mx - mn
        add     w13, w9, w9, lsl #2             // 5*mn
        add     w13, w13, w9, lsl #1            // 7*mn
        lsr     w14, w12, #1
        add     w14, w14, #2                    // dist/2 + 2
        sub     w15, w12, #1                    // dist - 1
        cmp     w12, #8
        csel    w14, w15, w14, lt               // branchless dist < 8!
        sub     w14, w14, w13                   // bias

        uxtl    v4.8h, v3.8b                    // a_lo
        uxtl2   v5.8h, v3.16b                   // a_hi
        movi    v16.8h, #7
        dup     v17.8h, w14                     // bias
        mul     v4.8h, v4.8h, v16.8h
        mul     v5.8h, v5.8h, v16.8h
        add     v4.8h, v4.8h, v17.8h            // alp_lo
        add     v5.8h, v5.8h, v17.8h            // alp_hi

        // dist4
        lsl     w13, w12, #2
        dup     v16.8h, w13
        cmge    v18.8h, v4.8h, v16.8h
        cmge    v19.8h, v5.8h, v16.8h
        movi    v17.8h, #4
        and     v6.16b, v18.16b, v17.16b        // ind_lo
        and     v7.16b, v19.16b, v17.16b        // ind_hi
        and     v18.16b, v18.16b, v16.16b
        and     v19.16b, v19.16b, v16.16b
        sub     v4.8h, v4.8h, v18.8h
        sub     v5.8h, v5.8h, v19.8h

        // dist2
        lsl     w13, w12, #1
        dup     v16.8h, w13
        cmge    v18.8h, v4.8h, v16.8h
        cmge    v19.8h, v5.8h, v16.8h
        movi    v17.8h, #2
        and     v20.16b, v18.16b, v17.16b
        and     v21.16b, v19.16b, v17.16b
        add     v6.8h, v6.8h, v20.8h
        add     v7.8h, v7.8h, v21.8h
        and     v18.16b, v18.16b, v16.16b
        and     v19.16b, v19.16b, v16.16b
        sub     v4.8h, v4.8h, v18.8h
        sub     v5.8h, v5.8h, v19.8h

        // dist
        dup     v16.8h, w12
        cmge    v18.8h, v4.8h, v16.8h
        cmge    v19.8h, v5.8h, v16.8h
        sub     v6.8h, v6.8h, v18.8h
        sub     v7.8h, v7.8h, v19.8h

        // Narrow & remap 0..7 -> [1,7,6,5,4,3,2,0]
        uzp1    v6.16b, v6.16b, v7.16b          // 16 bytes in 0..7
        ldr     q16, [x19, #0]                  // alpha_lut
        tbl     v6.16b, {v16.16b}, v6.16b

        // Pack 16 x 3-bit indices -> 48 bits
        uzp1    v4.16b, v6.16b, v6.16b
        uzp2    v5.16b, v6.16b, v6.16b
        shl     v5.8b, v5.8b, #3
        orr     v4.8b, v4.8b, v5.8b             // 8 x 6-bit values in low 8 bytes
        uxtl    v4.8h, v4.8b                    // 8 x uint16
        uzp1    v5.8h, v4.8h, v4.8h             // p0,p2,p4,p6 in low 4 hwords
        uzp2    v6.8h, v4.8h, v4.8h             // p1,p3,p5,p7 in low 4 hwords
        shl     v6.4h, v6.4h, #6
        orr     v5.8b, v5.8b, v6.8b             // 4 x 12-bit values in v5.4h
        uxtl    v5.4s, v5.4h                    // 4 x uint32 [d0, d1, d2, d3]
        uzp1    v6.4s, v5.4s, v5.4s             // [d0, d2, d0, d2]
        uzp2    v7.4s, v5.4s, v5.4s             // [d1, d3, d1, d3]
        shl     v7.2s, v7.2s, #12
        orr     v6.8b, v6.8b, v7.8b             // [lo24, hi24]
        umov    w9, v6.s[0]                     // lo24 (zero-extended into x9)
        umov    w10, v6.s[1]                    // hi24 (zero-extended into x10)
        orr     x11, x11, x9, lsl #16
        orr     x11, x11, x10, lsl #40
        str     x11, [x0]
        ret
endfunc

//=============================================================================
// Internal helper: const_color_store_neon
// Inputs: w9=R0, w10=G0, w11=B0, x7=color output pointer
// Clobbers: x9..x15
//=============================================================================
function const_color_store_neon
        movrel  x12, arm64_match5
        movrel  x13, arm64_match6
        ldrh    w9,  [x12, x9, lsl #1]          // lo=r_max, hi=r_min
        ldrh    w10, [x13, x10, lsl #1]         // lo=g_max, hi=g_min
        ldrh    w11, [x12, x11, lsl #1]         // lo=b_max, hi=b_min

        and     w14, w9, #0xFF
        lsl     w14, w14, #11
        and     w15, w10, #0xFF
        orr     w14, w14, w15, lsl #5
        and     w15, w11, #0xFF
        orr     w14, w14, w15                   // w14 = max16

        lsr     w9,  w9, #8
        lsr     w10, w10, #8
        lsr     w11, w11, #8
        lsl     w15, w9, #11
        orr     w15, w15, w10, lsl #5
        orr     w15, w15, w11                   // w15 = min16

        mov     w12, #0xAAAA
        movk    w12, #0xAAAA, lsl #16           // mask = 0xAAAAAAAA
        cmp     w14, w15
        b.ge    1f
        mov     w13, w14
        mov     w14, w15
        mov     w15, w13
        eor     w12, w12, #0x55555555
1:
        orr     w14, w14, w15, lsl #16          // max16 | (min16 << 16)
        orr     x14, x14, x12, lsl #32
        str     x14, [x7]
        ret
endfunc

//=============================================================================
// Internal helper: match_colors_neon_core
// Inputs:
//   w20 = max16 (c0), w21 = min16 (c1)
//   v20, v21 = R_lo, R_hi (16 x int16)
//   v22, v23 = G_lo, G_hi (16 x int16)
//   v24, v25 = B_lo, B_hi (16 x int16)
//   x19 = &enc_tables
// Output:
//   w9 = 32-bit color index mask
// Preserves: x0..x7, x19..x28, v20..v25
// Clobbers:  x9..x15, v0..v7, v16..v19, v26..v31
//=============================================================================
function match_colors_neon_core
        // Expand c0 (w20) -> r0,g0,b0 and c1 (w21) -> r1,g1,b1 via exact expand5/expand6
        ubfx    w9,  w20, #11, #5
        ubfx    w10, w20, #5,  #6
        and     w11, w20, #31
        lsl     w12, w9, #3
        orr     w9,  w12, w9, lsr #2            // r0
        lsl     w12, w10, #2
        orr     w10, w12, w10, lsr #4           // g0
        lsl     w12, w11, #3
        orr     w11, w12, w11, lsr #2           // b0

        ubfx    w12, w21, #11, #5
        ubfx    w13, w21, #5,  #6
        and     w14, w21, #31
        lsl     w15, w12, #3
        orr     w12, w15, w12, lsr #2           // r1
        lsl     w15, w13, #2
        orr     w13, w15, w13, lsr #4           // g1
        lsl     w15, w14, #3
        orr     w14, w15, w14, lsr #2           // b1

        // Pack [r0, g0, b0, 0, r1, g1, b1, 0] into v0.8h
        movi    v0.16b, #0
        ins     v0.h[0], w9
        ins     v0.h[1], w10
        ins     v0.h[2], w11
        ins     v0.h[4], w12
        ins     v0.h[5], w13
        ins     v0.h[6], w14

        // c2 = (2*c0+c1)/3, c3 = (2*c1+c0)/3 via 1-op sqdmulh!
        ext     v1.16b, v0.16b, v0.16b, #8      // [c1, c0]
        add     v2.8h, v0.8h, v0.8h
        add     v2.8h, v2.8h, v1.8h
        ldr     q3, [x19, #192]                 // rcp3 = 10923
        sqdmulh v2.8h, v2.8h, v3.8h             // v2 = [r2,g2,b2,0, r3,g3,b3,0]

        // dir = c0 - c1
        sub     w9,  w9,  w12                   // dirr
        sub     w10, w10, w13                   // dirg
        sub     w11, w11, w14                   // dirb

        // stops[0..3]
        movi    v3.16b, #0
        ins     v3.h[0], w9
        ins     v3.h[1], w10
        ins     v3.h[2], w11
        ins     v3.h[4], w9
        ins     v3.h[5], w10
        ins     v3.h[6], w11
        smull   v4.4s, v0.4h, v3.4h             // c0 * dir
        smull2  v5.4s, v0.8h, v3.8h             // c1 * dir
        smull   v6.4s, v2.4h, v3.4h             // c2 * dir
        smull2  v7.4s, v2.8h, v3.8h             // c3 * dir
        addv    s4, v4.4s
        addv    s5, v5.4s
        addv    s6, v6.4s
        addv    s7, v7.4s
        fmov    w12, s4                         // stops[0]
        fmov    w13, s5                         // stops[1]
        fmov    w14, s6                         // stops[2]
        fmov    w15, s7                         // stops[3]

        add     w13, w13, w15                   // stops[1] + stops[3]
        asr     w13, w13, #1                    // c0_point
        add     w15, w15, w14                   // stops[3] + stops[2]
        asr     w15, w15, #1                    // half_point
        add     w14, w14, w12                   // stops[2] + stops[0]
        asr     w14, w14, #1                    // c3_point

        dup     v26.4s, w13                     // c0_point
        dup     v27.4s, w15                     // half_point
        dup     v28.4s, w14                     // c3_point
        ldp     q29, q30, [x19, #16]            // v29=b0_wt [1,4,16,64], v30=b1_wt [2,8,32,128]

        // Broadcast dirr, dirg, dirb as int16 for smull/smlal
        dup     v16.8h, w9                      // dirr
        dup     v17.8h, w10                     // dirg
        dup     v18.8h, w11                     // dirb

        // Compute all 16 pixel dots -> v4 (0..3), v5 (4..7), v6 (8..11), v7 (12..15)
        smull   v4.4s,  v20.4h, v16.4h
        smlal   v4.4s,  v22.4h, v17.4h
        smlal   v4.4s,  v24.4h, v18.4h

        smull2  v5.4s,  v20.8h, v16.8h
        smlal2  v5.4s,  v22.8h, v17.8h
        smlal2  v5.4s,  v24.8h, v18.8h

        smull   v6.4s,  v21.4h, v16.4h
        smlal   v6.4s,  v23.4h, v17.4h
        smlal   v6.4s,  v25.4h, v18.4h

        smull2  v7.4s,  v21.8h, v16.8h
        smlal2  v7.4s,  v23.8h, v17.8h
        smlal2  v7.4s,  v25.8h, v18.8h

        // Quarter 0 (pixels 0..3) -> w9
        cmgt    v0.4s, v27.4s, v4.4s            // h = dot < half_point
        cmgt    v1.4s, v26.4s, v4.4s            // c0
        cmgt    v2.4s, v28.4s, v4.4s            // c3
        bic     v1.16b, v0.16b, v1.16b          // h & ~c0
        bic     v2.16b, v2.16b, v0.16b          // ~h & c3
        orr     v1.16b, v1.16b, v2.16b          // bit1
        and     v0.16b, v0.16b, v29.16b
        and     v1.16b, v1.16b, v30.16b
        orr     v0.16b, v0.16b, v1.16b
        addv    s0, v0.4s
        fmov    w9, s0

        // Quarter 1 (pixels 4..7) -> w10
        cmgt    v0.4s, v27.4s, v5.4s
        cmgt    v1.4s, v26.4s, v5.4s
        cmgt    v2.4s, v28.4s, v5.4s
        bic     v1.16b, v0.16b, v1.16b
        bic     v2.16b, v2.16b, v0.16b
        orr     v1.16b, v1.16b, v2.16b
        and     v0.16b, v0.16b, v29.16b
        and     v1.16b, v1.16b, v30.16b
        orr     v0.16b, v0.16b, v1.16b
        addv    s0, v0.4s
        fmov    w10, s0
        orr     w9, w9, w10, lsl #8

        // Quarter 2 (pixels 8..11) -> w10
        cmgt    v0.4s, v27.4s, v6.4s
        cmgt    v1.4s, v26.4s, v6.4s
        cmgt    v2.4s, v28.4s, v6.4s
        bic     v1.16b, v0.16b, v1.16b
        bic     v2.16b, v2.16b, v0.16b
        orr     v1.16b, v1.16b, v2.16b
        and     v0.16b, v0.16b, v29.16b
        and     v1.16b, v1.16b, v30.16b
        orr     v0.16b, v0.16b, v1.16b
        addv    s0, v0.4s
        fmov    w10, s0
        orr     w9, w9, w10, lsl #16

        // Quarter 3 (pixels 12..15) -> w10
        cmgt    v0.4s, v27.4s, v7.4s
        cmgt    v1.4s, v26.4s, v7.4s
        cmgt    v2.4s, v28.4s, v7.4s
        bic     v1.16b, v0.16b, v1.16b
        bic     v2.16b, v2.16b, v0.16b
        orr     v1.16b, v1.16b, v2.16b
        and     v0.16b, v0.16b, v29.16b
        and     v1.16b, v1.16b, v30.16b
        orr     v0.16b, v0.16b, v1.16b
        addv    s0, v0.4s
        fmov    w10, s0
        orr     w9, w9, w10, lsl #24
        ret
endfunc

//=============================================================================
// Internal helper: compress_color_neon_core (non-constant block)
// Inputs:
//   v0=R[0..15], v1=G[0..15], v2=B[0..15]
//   x7  = color block output pointer (8 bytes)
//   x19 = &enc_tables
//   sp  = 64-byte scratch buffer ([sp+0..47] = R,G,B; [sp+48..59] = sumR,sumG,sumB)
// Preserves: x0..x7, x19, x27, x28
// Clobbers:  x9..x15, x20..x26, x30 (caller saves lr!), v0..v7, v16..v31
//=============================================================================
function compress_color_neon_core
        mov     x26, x30                        // save return address

        // Store planar R, G, B at [sp+0..47]
        stp     q0, q1, [sp, #0]
        str     q2, [sp, #32]

        // Widen to persistent 16-bit vectors: v20/21=R, v22/23=G, v24/25=B
        uxtl    v20.8h, v0.8b
        uxtl2   v21.8h, v0.16b
        uxtl    v22.8h, v1.8b
        uxtl2   v23.8h, v1.16b
        uxtl    v24.8h, v2.8b
        uxtl2   v25.8h, v2.16b

        // 1-instruction sums per channel
        uaddlv  h4, v0.16b
        uaddlv  h5, v1.16b
        uaddlv  h6, v2.16b
        umov    w22, v4.h[0]                    // sum_R (saved in w22!)
        umov    w23, v5.h[0]                    // sum_G (saved in w23!)
        umov    w24, v6.h[0]                    // sum_B (saved in w24!)

        // Upstream quirk (texturedspenc.c:256-259): mu = (sum + pixel0 + 8) >> 4
        umov    w9,  v0.b[0]
        add     w9,  w9, w22
        add     w9,  w9, #8
        lsr     w9,  w9, #4                     // mu_R

        umov    w10, v1.b[0]
        add     w10, w10, w23
        add     w10, w10, #8
        lsr     w10, w10, #4                    // mu_G

        umov    w11, v2.b[0]
        add     w11, w11, w24
        add     w11, w11, #8
        lsr     w11, w11, #4                    // mu_B

        // Min/Max -> initial vector [maxR-minR, maxG-minG, maxB-minB, 0] in v19.4s (float)
        uminv   b4, v0.16b
        umaxv   b5, v0.16b
        umov    w12, v4.b[0]
        umov    w13, v5.b[0]
        sub     w12, w13, w12                   // maxR - minR

        uminv   b4, v1.16b
        umaxv   b5, v1.16b
        umov    w13, v4.b[0]
        umov    w14, v5.b[0]
        sub     w13, w14, w13                   // maxG - minG

        uminv   b4, v2.16b
        umaxv   b5, v2.16b
        umov    w14, v4.b[0]
        umov    w15, v5.b[0]
        sub     w14, w15, w14                   // maxB - minB

        movi    v19.4s, #0
        ins     v19.s[0], w12
        ins     v19.s[1], w13
        ins     v19.s[2], w14
        scvtf   v19.4s, v19.4s                  // [vfr, vfg, vfb, 0.0f]

        // Subtract mu -> dr (v26,v27), dg (v28,v29), db (v30,v31)
        dup     v4.8h, w9
        dup     v5.8h, w10
        dup     v6.8h, w11
        sub     v26.8h, v20.8h, v4.8h
        sub     v27.8h, v21.8h, v4.8h
        sub     v28.8h, v22.8h, v5.8h
        sub     v29.8h, v23.8h, v5.8h
        sub     v30.8h, v24.8h, v6.8h
        sub     v31.8h, v25.8h, v6.8h

        // 6-entry covariance matrix
        // cov0 = rr
        smull   v0.4s,  v26.4h, v26.4h
        smlal2  v0.4s,  v26.8h, v26.8h
        smlal   v0.4s,  v27.4h, v27.4h
        smlal2  v0.4s,  v27.8h, v27.8h
        addv    s0, v0.4s
        // cov1 = rg
        smull   v1.4s,  v26.4h, v28.4h
        smlal2  v1.4s,  v26.8h, v28.8h
        smlal   v1.4s,  v27.4h, v29.4h
        smlal2  v1.4s,  v27.8h, v29.8h
        addv    s1, v1.4s
        // cov2 = rb
        smull   v2.4s,  v26.4h, v30.4h
        smlal2  v2.4s,  v26.8h, v30.8h
        smlal   v2.4s,  v27.4h, v31.4h
        smlal2  v2.4s,  v27.8h, v31.8h
        addv    s2, v2.4s
        // cov3 = gg
        smull   v3.4s,  v28.4h, v28.4h
        smlal2  v3.4s,  v28.8h, v28.8h
        smlal   v3.4s,  v29.4h, v29.4h
        smlal2  v3.4s,  v29.8h, v29.8h
        addv    s3, v3.4s
        // cov4 = gb
        smull   v4.4s,  v28.4h, v30.4h
        smlal2  v4.4s,  v28.8h, v30.8h
        smlal   v4.4s,  v29.4h, v31.4h
        smlal2  v4.4s,  v29.8h, v31.8h
        addv    s4, v4.4s
        // cov5 = bb
        smull   v5.4s,  v30.4h, v30.4h
        smlal2  v5.4s,  v30.8h, v30.8h
        smlal   v5.4s,  v31.4h, v31.4h
        smlal2  v5.4s,  v31.8h, v31.8h
        addv    s5, v5.4s

        // Pack [c0,c1,c2,c3] in v0 and [c4,c5,0,0] in v4, convert & divide by 255.0f
        ins     v0.s[1], v1.s[0]
        ins     v0.s[2], v2.s[0]
        ins     v0.s[3], v3.s[0]
        ins     v4.s[1], v5.s[0]
        ldr     q6, [x19, #128]                 // 255.0f x4
        scvtf   v0.4s, v0.4s
        scvtf   v4.4s, v4.4s
        fdiv    v0.4s, v0.4s, v6.4s             // [c0, c1, c2, c3]
        fdiv    v4.4s, v4.4s, v6.4s             // [c4, c5, ?, ?]

        // Columns: v16=[c0,c1,c2,0], v17=[c1,c3,c4,0], v18=[c2,c4,c5,0]
        mov     v16.16b, v0.16b
        movi    v17.4s, #0
        ins     v17.s[0], v0.s[1]               // c1
        ins     v17.s[1], v0.s[3]               // c3
        ins     v17.s[2], v4.s[0]               // c4
        movi    v18.4s, #0
        ins     v18.s[0], v0.s[2]               // c2
        ins     v18.s[1], v4.s[0]               // c4
        ins     v18.s[2], v4.s[1]               // c5

        // 4 power iterations — STRICT IEEE-754 fmul+fadd (NO fmla!)
        .rept   4
        fmul    v1.4s, v16.4s, v19.s[0]
        fmul    v2.4s, v17.4s, v19.s[1]
        fmul    v3.4s, v18.4s, v19.s[2]
        fadd    v1.4s, v1.4s, v2.4s
        fadd    v19.4s, v1.4s, v3.4s
        .endr

        // magn = max(|vfr|, |vfg|, |vfb|)
        fabs    v1.4s, v19.4s
        mov     w9, #0
        ins     v1.s[3], w9                     // zero lane 3 so fmaxv only sees 0..2
        fmaxv   s2, v1.4s                       // s2 = magn (float)
        fmov    s3, #4.0
        fcmp    s2, s3
        b.lt    .L_pca_luma

        fcvt    d2, s2                          // double magn
        ldr     d3, [x19, #176]                 // 512.0
        fdiv    d2, d3, d2                      // 512.0 / magn
        fcvt    d4, s19                         // double(vfr)
        ins     v1.s[0], v19.s[1]
        fcvt    d5, s1                          // double(vfg)
        ins     v1.s[0], v19.s[2]
        fcvt    d6, s1                          // double(vfb)
        fmul    d4, d4, d2
        fmul    d5, d5, d2
        fmul    d6, d6, d2
        fcvtzs  w9, d4                          // v_r
        fcvtzs  w10, d5                         // v_g
        fcvtzs  w11, d6                         // v_b
        b       .L_pca_project

.L_pca_luma:
        mov     w9,  #299
        mov     w10, #587
        mov     w11, #114

.L_pca_project:
        // Project all 16 pixels onto (w9, w10, w11) -> v4, v5, v6, v7
        dup     v16.8h, w9
        dup     v17.8h, w10
        dup     v18.8h, w11

        smull   v4.4s,  v20.4h, v16.4h
        smlal   v4.4s,  v22.4h, v17.4h
        smlal   v4.4s,  v24.4h, v18.4h

        smull2  v5.4s,  v20.8h, v16.8h
        smlal2  v5.4s,  v22.8h, v17.8h
        smlal2  v5.4s,  v24.8h, v18.8h

        smull   v6.4s,  v21.4h, v16.4h
        smlal   v6.4s,  v23.4h, v17.4h
        smlal   v6.4s,  v25.4h, v18.4h

        smull2  v7.4s,  v21.8h, v16.8h
        smlal2  v7.4s,  v23.8h, v17.8h
        smlal2  v7.4s,  v25.8h, v18.8h

        // Global mind & maxd
        smin    v0.4s, v4.4s, v5.4s
        smin    v1.4s, v6.4s, v7.4s
        smin    v0.4s, v0.4s, v1.4s
        sminv   s0, v0.4s
        dup     v16.4s, v0.s[0]                 // mind

        smax    v0.4s, v4.4s, v5.4s
        smax    v1.4s, v6.4s, v7.4s
        smax    v0.4s, v0.4s, v1.4s
        smaxv   s0, v0.4s
        dup     v17.4s, v0.s[0]                 // maxd

        ldp     q26, q27, [x19, #48]            // v26=[1,2,4,8], v27=[16,32,64,128]

        // Exact FIRST min_idx (w10)
        cmeq    v0.4s, v4.4s, v16.4s
        cmeq    v1.4s, v5.4s, v16.4s
        cmeq    v2.4s, v6.4s, v16.4s
        cmeq    v3.4s, v7.4s, v16.4s
        and     v0.16b, v0.16b, v26.16b
        and     v1.16b, v1.16b, v27.16b
        and     v2.16b, v2.16b, v26.16b
        and     v3.16b, v3.16b, v27.16b
        orr     v0.16b, v0.16b, v1.16b
        orr     v2.16b, v2.16b, v3.16b
        addv    s0, v0.4s
        addv    s2, v2.4s
        fmov    w10, s0
        fmov    w11, s2
        orr     w10, w10, w11, lsl #8
        rbit    w10, w10
        clz     w10, w10                        // min_idx in 0..15

        // Exact FIRST max_idx (w9)
        cmeq    v0.4s, v4.4s, v17.4s
        cmeq    v1.4s, v5.4s, v17.4s
        cmeq    v2.4s, v6.4s, v17.4s
        cmeq    v3.4s, v7.4s, v17.4s
        and     v0.16b, v0.16b, v26.16b
        and     v1.16b, v1.16b, v27.16b
        and     v2.16b, v2.16b, v26.16b
        and     v3.16b, v3.16b, v27.16b
        orr     v0.16b, v0.16b, v1.16b
        orr     v2.16b, v2.16b, v3.16b
        addv    s0, v0.4s
        addv    s2, v2.4s
        fmov    w9, s0
        fmov    w11, s2
        orr     w9, w9, w11, lsl #8
        rbit    w9, w9
        clz     w9, w9                          // max_idx in 0..15

        // Convert maxp (x9) -> max16 (w20), minp (x10) -> min16 (w21)
        // mul8(a, k) = ((a*k + 128) * 257) >> 16
        mov     x15, sp
        ldrb    w11, [x15, x9]                  // R_max
        add     x14, x15, #16
        ldrb    w12, [x14, x9]                  // G_max
        add     x13, x15, #32
        ldrb    w13, [x13, x9]                  // B_max

        // R5: ((r*31 + 128) + ((r*31+128)>>8)) >> 8
        lsl     w14, w11, #5
        sub     w11, w14, w11
        add     w11, w11, #128
        add     w11, w11, w11, lsr #8
        lsr     w11, w11, #8
        // G6
        lsl     w14, w12, #6
        sub     w12, w14, w12
        add     w12, w12, #128
        add     w12, w12, w12, lsr #8
        lsr     w12, w12, #8
        // B5
        lsl     w14, w13, #5
        sub     w13, w14, w13
        add     w13, w13, #128
        add     w13, w13, w13, lsr #8
        lsr     w13, w13, #8
        lsl     w20, w11, #11
        orr     w20, w20, w12, lsl #5
        orr     w20, w20, w13                   // w20 = max16

        ldrb    w11, [x15, x10]                 // R_min
        add     x14, x15, #16
        ldrb    w12, [x14, x10]                 // G_min
        add     x13, x15, #32
        ldrb    w13, [x13, x10]                 // B_min
        lsl     w14, w11, #5
        sub     w11, w14, w11
        add     w11, w11, #128
        add     w11, w11, w11, lsr #8
        lsr     w11, w11, #8
        lsl     w14, w12, #6
        sub     w12, w14, w12
        add     w12, w12, #128
        add     w12, w12, w12, lsr #8
        lsr     w12, w12, #8
        lsl     w14, w13, #5
        sub     w13, w14, w13
        add     w13, w13, #128
        add     w13, w13, w13, lsr #8
        lsr     w13, w13, #8
        lsl     w21, w11, #11
        orr     w21, w21, w12, lsl #5
        orr     w21, w21, w13                   // w21 = min16

        // First match_colors if max16 != min16
        mov     w9, #0
        cmp     w20, w21
        b.eq    .L_do_refine
        bl      match_colors_neon_core          // w9 = mask

.L_do_refine:
        // Save oldMax | (oldMin << 16) in w25, mask in w28? (preserve x27/x28! use stack [sp+48]!)
        orr     w25, w20, w21, lsl #16
        str     w9, [sp, #48]

        // Check singular: (mask ^ (mask << 2)) < 4
        eor     w10, w9, w9, lsl #2
        cmp     w10, #4
        b.hs    .L_refine_general

        // Singular: average color (sum + 8) >> 4
        add     w9,  w22, #8
        lsr     w9,  w9, #4
        add     w10, w23, #8
        lsr     w10, w10, #4
        add     w11, w24, #8
        lsr     w11, w11, #4
        movrel  x12, arm64_match5
        movrel  x13, arm64_match6
        ldrh    w9,  [x12, x9, lsl #1]
        ldrh    w10, [x13, x10, lsl #1]
        ldrh    w11, [x12, x11, lsl #1]

        and     w20, w9, #0xFF
        lsl     w20, w20, #11
        and     w14, w10, #0xFF
        orr     w20, w20, w14, lsl #5
        and     w14, w11, #0xFF
        orr     w20, w20, w14                   // new max16

        lsr     w9,  w9, #8
        lsr     w10, w10, #8
        lsr     w11, w11, #8
        lsl     w21, w9, #11
        orr     w21, w21, w10, lsl #5
        orr     w21, w21, w11                   // new min16
        ldr     w9, [sp, #48]
        b       .L_check_refined

.L_refine_general:
        // Extract 16 x 2-bit steps from w9 -> w1_lo (v16.8h), w1_hi (v17.8h)
        dup     v0.4s, w9
        ldp     q1, q2, [x19, #96]              // v1=mask_rep, v2=2bit_shr
        tbl     v0.16b, {v0.16b}, v1.16b
        uxtl    v3.8h, v0.8b
        uxtl2   v4.8h, v0.16b
        ushl    v3.8h, v3.8h, v2.8h
        ushl    v4.8h, v4.8h, v2.8h
        uzp1    v0.16b, v3.16b, v4.16b
        movi    v1.16b, #3
        and     v0.16b, v0.16b, v1.16b          // 16 x 2-bit steps
        ldr     q1, [x19, #80]                  // w1tab [3,0,2,1]
        tbl     v0.16b, {v1.16b}, v0.16b        // w1[0..15] bytes!
        uaddlv  h5, v0.16b
        umov    w9, v5.h[0]                     // sum_w1
        uxtl    v16.8h, v0.8b                   // w1_lo
        uxtl2   v17.8h, v0.16b                  // w1_hi

        // at1_r, at1_g, at1_b, xx
        smull   v0.4s,  v16.4h, v20.4h
        smlal2  v0.4s,  v16.8h, v20.8h
        smlal   v0.4s,  v17.4h, v21.4h
        smlal2  v0.4s,  v17.8h, v21.8h
        addv    s0, v0.4s                       // at1_r

        smull   v1.4s,  v16.4h, v22.4h
        smlal2  v1.4s,  v16.8h, v22.8h
        smlal   v1.4s,  v17.4h, v23.4h
        smlal2  v1.4s,  v17.8h, v23.8h
        addv    s1, v1.4s                       // at1_g

        smull   v2.4s,  v16.4h, v24.4h
        smlal2  v2.4s,  v16.8h, v24.8h
        smlal   v2.4s,  v17.4h, v25.4h
        smlal2  v2.4s,  v17.8h, v25.8h
        addv    s2, v2.4s                       // at1_b

        smull   v3.4s,  v16.4h, v16.4h
        smlal2  v3.4s,  v16.8h, v16.8h
        smlal   v3.4s,  v17.4h, v17.4h
        smlal2  v3.4s,  v17.8h, v17.8h
        addv    s3, v3.4s
        fmov    w10, s3                         // xx

        // xy = 3 * sum_w1 - xx; yy = 144 - 2*xy - xx
        add     w11, w9, w9, lsl #1
        sub     w11, w11, w10                   // xy
        mov     w12, #144
        sub     w12, w12, w11, lsl #1
        sub     w12, w12, w10                   // yy

        // det = xx * yy - xy * xy
        mul     w13, w10, w12
        msub    w13, w11, w11, w13              // det

        // Pack at1 = [at1_r, at1_g, at1_b, 0] in v0.4s
        ins     v0.s[1], v1.s[0]
        ins     v0.s[2], v2.s[0]
        // Pack sum = [sum_R, sum_G, sum_B, 0] in v1.4s -> at2 = 3*sum - at1
        movi    v1.4s, #0
        ins     v1.s[0], w22
        ins     v1.s[1], w23
        ins     v1.s[2], w24
        add     v2.4s, v1.4s, v1.4s
        add     v1.4s, v1.4s, v2.4s             // 3 * sum
        sub     v1.4s, v1.4s, v0.4s             // v1 = at2

        // Exact IEEE-754 fr, fg (NO fmla!)
        ldr     q4, [x19, #144]                 // [93/255, 63.0, 31.0, 0.5]
        scvtf   s5, w13                         // float(det)
        fdiv    s6, s4, s5                      // fr = (93/255) / det
        ins     v5.s[0], v4.s[1]                // 63.0
        fmul    s7, s6, s5                      // fr * 63.0
        ins     v5.s[0], v4.s[2]                // 31.0
        fdiv    s7, s7, s5                      // fg = (fr * 63.0) / 31.0

        // v5 = [fr, fg, fr, 0], v6 = [0.5, 0.5, 0.5, 0.5]
        dup     v5.4s, v6.s[0]
        ins     v5.s[1], v7.s[0]
        dup     v6.4s, v4.s[3]                  // 0.5f x4

        // max_num = at1 * yy - at2 * xy
        // min_num = at2 * xx - at1 * xy
        dup     v2.4s, w12                      // yy
        dup     v3.4s, w11                      // xy
        dup     v4.4s, w10                      // xx

        mul     v7.4s, v0.4s, v2.4s
        mls     v7.4s, v1.4s, v3.4s             // max_num
        scvtf   v7.4s, v7.4s
        fmul    v7.4s, v7.4s, v5.4s             // NO fmla!
        fadd    v7.4s, v7.4s, v6.4s             // + 0.5f
        fcvtzs  v7.4s, v7.4s
        movi    v16.4s, #0
        ldr     q17, [x19, #160]                // [31, 63, 31, 0]
        smax    v7.4s, v7.4s, v16.4s
        smin    v7.4s, v7.4s, v17.4s

        mul     v1.4s, v1.4s, v4.4s
        mls     v1.4s, v0.4s, v3.4s             // min_num
        scvtf   v1.4s, v1.4s
        fmul    v1.4s, v1.4s, v5.4s             // NO fmla!
        fadd    v1.4s, v1.4s, v6.4s             // + 0.5f
        fcvtzs  v1.4s, v1.4s
        smax    v1.4s, v1.4s, v16.4s
        smin    v1.4s, v1.4s, v17.4s

        umov    w9,  v7.s[0]
        umov    w10, v7.s[1]
        umov    w11, v7.s[2]
        lsl     w20, w9, #11
        orr     w20, w20, w10, lsl #5
        orr     w20, w20, w11                   // new max16

        umov    w9,  v1.s[0]
        umov    w10, v1.s[1]
        umov    w11, v1.s[2]
        lsl     w21, w9, #11
        orr     w21, w21, w10, lsl #5
        orr     w21, w21, w11                   // new min16

        ldr     w9, [sp, #48]                   // restore mask

.L_check_refined:
        orr     w10, w20, w21, lsl #16
        cmp     w10, w25
        b.eq    .L_store_color

        mov     w9, #0
        cmp     w20, w21
        b.eq    .L_store_color
        bl      match_colors_neon_core          // w9 = new mask

.L_store_color:
        // Branchless swap when max16 < min16 (eliminates ~50% branch mispredicts!)
        eor     w10, w9, #0x55555555
        cmp     w20, w21
        csel    w9,  w10, w9,  lt
        csel    w11, w21, w20, lt
        csel    w21, w20, w21, lt
        orr     w20, w11, w21, lsl #16
        orr     x20, x20, x9,  lsl #32
        str     x20, [x7]
        mov     x30, x26
        ret
endfunc

//=============================================================================
// Public NEON Entry Points
//=============================================================================

function ff_dxt1_enc_row_neon, export=1
        cmp     w3, #0
        b.le    9f
        stp     x29, x30, [sp, #-80]!
        stp     x19, x20, [sp, #16]
        stp     x21, x22, [sp, #32]
        stp     x23, x24, [sp, #48]
        stp     x25, x26, [sp, #64]
        sub     sp, sp, #64

        movrel  x19, enc_tables
        add     x5, x1, x1                      // 2*stride
        add     x6, x5, x1                      // 3*stride
1:
        LOAD_RGBA_4x4_NEON
        mov     x7, x0
        // Fast constant_color check on full 32-bit RGBA rows v4..v7
        dup     v16.4s, v4.s[0]
        cmeq    v4.4s, v4.4s, v16.4s
        cmeq    v5.4s, v5.4s, v16.4s
        cmeq    v6.4s, v6.4s, v16.4s
        cmeq    v7.4s, v7.4s, v16.4s
        and     v4.16b, v4.16b, v5.16b
        and     v6.16b, v6.16b, v7.16b
        and     v4.16b, v4.16b, v6.16b
        uminv   s4, v4.4s
        fmov    w9, s4
        cmn     w9, #1
        b.eq    2f
        bl      compress_color_neon_core
        b       3f
2:
        ldrb    w9,  [x2, #0]
        ldrb    w10, [x2, #1]
        ldrb    w11, [x2, #2]
        bl      const_color_store_neon
3:
        add     x0, x0, #8
        add     x2, x2, #16
        subs    w3, w3, #1
        b.ne    1b

        add     sp, sp, #64
        ldp     x25, x26, [sp, #64]
        ldp     x23, x24, [sp, #48]
        ldp     x21, x22, [sp, #32]
        ldp     x19, x20, [sp, #16]
        ldp     x29, x30, [sp], #80
9:
        ret
endfunc

function ff_dxt1_enc_block_neon, export=1
        stp     x29, x30, [sp, #-16]!
        mov     w3, #1
        bl      X(ff_dxt1_enc_row_neon)
        mov     w0, #8
        ldp     x29, x30, [sp], #16
        ret
endfunc

function ff_dxt5_enc_row_neon, export=1
        cmp     w3, #0
        b.le    9f
        stp     x29, x30, [sp, #-80]!
        stp     x19, x20, [sp, #16]
        stp     x21, x22, [sp, #32]
        stp     x23, x24, [sp, #48]
        stp     x25, x26, [sp, #64]
        sub     sp, sp, #64

        movrel  x19, enc_tables
        add     x5, x1, x1
        add     x6, x5, x1
1:
        LOAD_RGBA_4x4_NEON
        dup     v16.4s, v4.s[0]
        cmeq    v4.4s, v4.4s, v16.4s
        cmeq    v5.4s, v5.4s, v16.4s
        cmeq    v6.4s, v6.4s, v16.4s
        cmeq    v7.4s, v7.4s, v16.4s
        and     v4.16b, v4.16b, v5.16b
        and     v6.16b, v6.16b, v7.16b
        and     v4.16b, v4.16b, v6.16b
        uminv   s4, v4.4s
        fmov    w25, s4                         // save constant flag across compress_alpha

        bl      compress_alpha_neon_core

        add     x7, x0, #8
        cmn     w25, #1
        b.eq    2f
        bl      compress_color_neon_core
        b       3f
2:
        ldrb    w9,  [x2, #0]
        ldrb    w10, [x2, #1]
        ldrb    w11, [x2, #2]
        bl      const_color_store_neon
3:
        add     x0, x0, #16
        add     x2, x2, #16
        subs    w3, w3, #1
        b.ne    1b

        add     sp, sp, #64
        ldp     x25, x26, [sp, #64]
        ldp     x23, x24, [sp, #48]
        ldp     x21, x22, [sp, #32]
        ldp     x19, x20, [sp, #16]
        ldp     x29, x30, [sp], #80
9:
        ret
endfunc

function ff_dxt5_enc_block_neon, export=1
        stp     x29, x30, [sp, #-16]!
        mov     w3, #1
        bl      X(ff_dxt5_enc_row_neon)
        mov     w0, #16
        ldp     x29, x30, [sp], #16
        ret
endfunc

function ff_dxt5ys_enc_row_neon, export=1
        cmp     w3, #0
        b.le    9f
        stp     x29, x30, [sp, #-80]!
        stp     x19, x20, [sp, #16]
        stp     x21, x22, [sp, #32]
        stp     x23, x24, [sp, #48]
        stp     x25, x26, [sp, #64]
        sub     sp, sp, #64

        movrel  x19, enc_tables
        add     x5, x1, x1
        add     x6, x5, x1
1:
        LOAD_RGBA_4x4_NEON
        RGBA_TO_YCOCG_NEON                      // v0=Co, v1=Cg, v2=0, v3=Y

        // constant_color check on [Co, Cg, 0, Y]
        dup     v4.16b, v0.b[0]
        cmeq    v4.16b, v4.16b, v0.16b
        dup     v5.16b, v1.b[0]
        cmeq    v5.16b, v5.16b, v1.16b
        dup     v6.16b, v3.b[0]
        cmeq    v6.16b, v6.16b, v3.16b
        and     v4.16b, v4.16b, v5.16b
        and     v4.16b, v4.16b, v6.16b
        uminv   b4, v4.16b
        umov    w25, v4.b[0]                    // 0xFF if constant

        bl      compress_alpha_neon_core        // compresses Y -> [x0 + 0..7]

        add     x7, x0, #8
        cmp     w25, #0xFF
        b.eq    2f
        bl      compress_color_neon_core
        b       3f
2:
        umov    w9,  v0.b[0]
        umov    w10, v1.b[0]
        mov     w11, #0
        bl      const_color_store_neon
3:
        add     x0, x0, #16
        add     x2, x2, #16
        subs    w3, w3, #1
        b.ne    1b

        add     sp, sp, #64
        ldp     x25, x26, [sp, #64]
        ldp     x23, x24, [sp, #48]
        ldp     x21, x22, [sp, #32]
        ldp     x19, x20, [sp, #16]
        ldp     x29, x30, [sp], #80
9:
        ret
endfunc

function ff_dxt5ys_enc_block_neon, export=1
        stp     x29, x30, [sp, #-16]!
        mov     w3, #1
        bl      X(ff_dxt5ys_enc_row_neon)
        mov     w0, #16
        ldp     x29, x30, [sp], #16
        ret
endfunc
