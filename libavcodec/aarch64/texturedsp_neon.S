/*
 * AArch64 NEON texture block decompression (DXT1, DXT5, DXT5YS, RGTC1)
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

const dec_tables, align=4
// Offset 0: RGB565 channel masks [R, G, B, 0] x2
.L_565_mask:
        .short  0xF800, 0x07E0, 0x001F, 0x0000, 0xF800, 0x07E0, 0x001F, 0x0000
// Offset 16: RGB565 right shifts [-11, -5, 0, 0] x2
.L_565_shr:
        .short  -11, -5, 0, 0, -11, -5, 0, 0
// Offset 32: exact RGB565->RGB888 multipliers [526, 259, 526, 0] x2 (followed by urshr #6)
.L_565_mul:
        .short  526, 259, 526, 0, 526, 259, 526, 0
// Offset 48: DXT1 alpha=255 in lane 3 and 7
.L_a255:
        .short  0, 0, 0, 255, 0, 0, 0, 255
// Offset 64: DXT1 c0<=c1 lane 7 = 255, lanes 4..6 = 0
.L_c3_le:
        .short  0, 0, 0, 0, 0, 0, 0, 255
// Offset 80: DXT1/DXT5 index shifts [2, 0, -2, -4] (gives 4*idx directly in bits 3..2)
.L_code_sh:
        .word   2, 0, -2, -4
// Offset 96: replicate byte 0,4,8,12 across each 32-bit pixel
.L_rep4:
        .byte   0,0,0,0, 4,4,4,4, 8,8,8,8, 12,12,12,12
// Offset 112: byte offsets 0,1,2,3 repeated 4x
.L_0123:
        .byte   0,1,2,3, 0,1,2,3, 0,1,2,3, 0,1,2,3
// Offset 128: DXT1 c0c1 broadcast from bytes 0..3 (blk A) and 8..11 (blk B)
.L_dxt1_c0c1:
        .byte   0,1,0,1,0,1,0,1, 2,3,2,3,2,3,2,3
// Offset 144: DXT5 c0c1 broadcast from bytes 8..11 (also DXT1 blk B!)
.L_dxt5_c0c1:
        .byte   8,9,8,9,8,9,8,9, 10,11,10,11,10,11,10,11
// Offset 160: Alpha weights (7-interp)
.L_a7_w0:
        .short  7, 0, 6, 5, 4, 3, 2, 1
.L_a7_w1:
        .short  0, 7, 1, 2, 3, 4, 5, 6
// Offset 192: Alpha weights (5-interp)
.L_a5_w0:
        .short  5, 0, 4, 3, 2, 1, 0, 0
.L_a5_w1:
        .short  0, 5, 1, 2, 3, 4, 0, 0
// Offset 224: Alpha 48-bit index extract shuffles (bytes 2..4 and 5..7)
.L_aidx_lo:
        .byte   2,3, 2,3, 2,3, 2,3, 2,3, 3,4, 3,4, 3,4
.L_aidx_hi:
        .byte   5,6, 5,6, 5,6, 5,6, 5,6, 6,7, 6,7, 6,7
// Offset 256: Alpha 3-bit left-align multipliers (followed by ushr #13)
.L_aidx_shl:
        .short  0x2000, 0x0400, 0x0080, 0x0010, 0x0002, 0x0040, 0x0008, 0x0001
// Offset 272: Alpha row scatter into byte 3 of RGBA pixels
.L_alpha_r0:
        .byte   0x80,0x80,0x80,0,  0x80,0x80,0x80,1,  0x80,0x80,0x80,2,  0x80,0x80,0x80,3
.L_alpha_r1:
        .byte   0x80,0x80,0x80,4,  0x80,0x80,0x80,5,  0x80,0x80,0x80,6,  0x80,0x80,0x80,7
.L_alpha_r2:
        .byte   0x80,0x80,0x80,8,  0x80,0x80,0x80,9,  0x80,0x80,0x80,10, 0x80,0x80,0x80,11
.L_alpha_r3:
        .byte   0x80,0x80,0x80,12, 0x80,0x80,0x80,13, 0x80,0x80,0x80,14, 0x80,0x80,0x80,15
// Offset 336: YCoCg inv14[0..31] split lo/hi 32-byte tables (for 2-reg tbl)
.L_inv14_lo:
        .byte   0x00,0x00,0x56,0x00,0xcd,0xab,0x25,0x00,0x1d,0x67,0xd2,0x56,0xed,0x93,0x45,0x00
        .byte   0xc4,0x8f,0x5f,0x34,0x0d,0xe9,0xc9,0xab,0x90,0x77,0x5f,0x4a,0x35,0x23,0x11,0x00
.L_inv14_hi:
        .byte   0x40,0x20,0x15,0x10,0x0c,0x0a,0x09,0x08,0x07,0x06,0x05,0x05,0x04,0x04,0x04,0x04
        .byte   0x03,0x03,0x03,0x03,0x03,0x02,0x02,0x02,0x02,0x02,0x02,0x02,0x02,0x02,0x02,0x02
// Offset 400: YCoCg s_idx duplicate bytes [0,0, 4,4, 8,8, 12,12, ...]
.L_s_dup8:
        .byte   0,0, 4,4, 8,8, 12,12, 0x80,0x80,0x80,0x80,0x80,0x80,0x80,0x80
// Offset 416: YCoCg RG/BA interleave from [R0,G0..R3,G3, B0,A0..B3,A3] -> RGBA x4
.L_rgba_int:
        .byte   0,1,8,9, 2,3,10,11, 4,5,12,13, 6,7,14,15
// Offset 432: YCoCg y-row duplicate to uint16 pairs
.L_y_r0:
        .byte   0,0x80,0,0x80,   1,0x80,1,0x80,   2,0x80,2,0x80,   3,0x80,3,0x80
.L_y_r1:
        .byte   4,0x80,4,0x80,   5,0x80,5,0x80,   6,0x80,6,0x80,   7,0x80,7,0x80
.L_y_r2:
        .byte   8,0x80,8,0x80,   9,0x80,9,0x80,   10,0x80,10,0x80, 11,0x80,11,0x80
.L_y_r3:
        .byte   12,0x80,12,0x80, 13,0x80,13,0x80, 14,0x80,14,0x80, 15,0x80,15,0x80
// Offset 496: Constants for sqdmulh /3 (10923), /7 (4682), /5 (6554)
.L_rcp3:
        .short  10923, 10923, 10923, 10923, 10923, 10923, 10923, 10923
.L_rcp7:
        .short  4682, 4682, 4682, 4682, 4682, 4682, 4682, 4682
.L_rcp5:
        .short  6554, 6554, 6554, 6554, 6554, 6554, 6554, 6554
// Offset 544: 0x0000FFFF and 0x00FF0000 masks
.L_0000ffff:
        .word   0x0000FFFF, 0x0000FFFF, 0x0000FFFF, 0x0000FFFF
.L_00ff0000:
        .word   0x00FF0000, 0x00FF0000, 0x00FF0000, 0x00FF0000
endconst

//=============================================================================
// Macro: expand 16 alpha/RGTC1 bytes from block in \src (bytes 0..7) -> \dst.16b
// Preloaded constants: v24=a7_w0, v25=a7_w1, v26=a5_w0, v27=a5_w1,
//   v28=aidx_lo, v29=aidx_hi, v30=aidx_shl, v31=rcp7, v23=rcp5, v22=c3_le
//=============================================================================
.macro ALPHA_DECODE_ONE src, dst, t1, t2, t3, t4, t5
        dup     \t1\().8b, \src\().b[0]
        dup     \t2\().8b, \src\().b[1]
        uxtl    \t1\().8h, \t1\().8b
        uxtl    \t2\().8h, \t2\().8b
        cmhi    \t5\().8h, \t1\().8h, \t2\().8h

        mul     \t3\().8h, \t1\().8h, v24.8h
        mla     \t3\().8h, \t2\().8h, v25.8h
        sqdmulh \t3\().8h, \t3\().8h, v31.8h

        mul     \t4\().8h, \t1\().8h, v26.8h
        mla     \t4\().8h, \t2\().8h, v27.8h
        sqdmulh \t4\().8h, \t4\().8h, v23.8h
        orr     \t4\().16b, \t4\().16b, v22.16b

        bsl     \t5\().16b, \t3\().16b, \t4\().16b
        uzp1    \dst\().16b, \t5\().16b, \t5\().16b

        tbl     \t1\().16b, {\src\().16b}, v28.16b
        tbl     \t2\().16b, {\src\().16b}, v29.16b
        mul     \t1\().8h, \t1\().8h, v30.8h
        mul     \t2\().8h, \t2\().8h, v30.8h
        ushr    \t1\().8h, \t1\().8h, #13
        ushr    \t2\().8h, \t2\().8h, #13
        uzp1    \t1\().16b, \t1\().16b, \t2\().16b
        tbl     \dst\().16b, {\dst\().16b}, \t1\().16b
.endm

//=============================================================================
// void ff_dxt1_row_neon(uint8_t *dst, ptrdiff_t stride, const uint8_t *block, int w_blocks)
// 2x interleaved unroll with paired 32-byte stores (stp q, q) to saturate Apple M4!
//=============================================================================
function ff_dxt1_row_neon, export=1
        cmp     w3, #0
        b.le    9f
        movrel  x4, dec_tables
        ldp     q20, q21, [x4, #0]      // v20 = 565_mask, v21 = 565_shr
        ldp     q22, q23, [x4, #32]     // v22 = 565_mul,  v23 = a255
        ldp     q24, q25, [x4, #64]     // v24 = c3_le,    v25 = code_sh
        ldp     q26, q27, [x4, #96]     // v26 = rep4,     v27 = 0123
        ldp     q28, q31, [x4, #128]    // v28 = dxt1_c0c1_A, v31 = dxt1_c0c1_B (bytes 8..11)
        ldr     q29, [x4, #496]         // v29 = rcp3 (10923)
        movi    v30.4s, #0x0C
        add     x5, x1, x1              // 2*stride
        add     x6, x5, x1              // 3*stride
        cmp     w3, #2
        b.lt    2f
1:
        ldr     q0, [x2], #16           // Block A (bytes 0..7) + Block B (bytes 8..15)
        // Extract c0, c1 for both blocks interleaved
        tbl     v1.16b, {v0.16b}, v28.16b
        tbl     v16.16b, {v0.16b}, v31.16b
        dup     v2.8h, v0.h[0]
        dup     v3.8h, v0.h[1]
        dup     v17.8h, v0.h[4]
        dup     v18.8h, v0.h[5]
        cmhi    v6.8h, v2.8h, v3.8h     // c0_A > c1_A
        cmhi    v19.8h, v17.8h, v18.8h  // c0_B > c1_B

        and     v1.16b, v1.16b, v20.16b
        and     v16.16b, v16.16b, v20.16b
        ushl    v1.8h, v1.8h, v21.8h
        ushl    v16.8h, v16.8h, v21.8h
        mul     v1.8h, v1.8h, v22.8h
        mul     v16.8h, v16.8h, v22.8h
        urshr   v1.8h, v1.8h, #6
        urshr   v16.8h, v16.8h, #6
        orr     v1.16b, v1.16b, v23.16b
        orr     v16.16b, v16.16b, v23.16b

        ext     v2.16b, v1.16b, v1.16b, #8
        ext     v17.16b, v16.16b, v16.16b, #8
        add     v3.8h, v1.8h, v1.8h
        add     v18.8h, v16.8h, v16.8h
        add     v3.8h, v3.8h, v2.8h
        add     v18.8h, v18.8h, v17.8h
        sqdmulh v3.8h, v3.8h, v29.8h
        sqdmulh v18.8h, v18.8h, v29.8h

        add     v4.8h, v1.8h, v2.8h
        add     v7.8h, v16.8h, v17.8h
        ushr    v4.8h, v4.8h, #1
        ushr    v7.8h, v7.8h, #1
        ins     v4.d[1], v24.d[1]
        ins     v7.d[1], v24.d[1]

        bsl     v6.16b, v3.16b, v4.16b
        bsl     v19.16b, v18.16b, v7.16b
        uzp1    v1.16b, v1.16b, v6.16b      // pal A
        uzp1    v16.16b, v16.16b, v19.16b   // pal B

        dup     v2.4s, v0.s[1]              // code A
        dup     v17.4s, v0.s[3]             // code B
        ushl    v2.4s, v2.4s, v25.4s
        ushl    v17.4s, v17.4s, v25.4s

        // Row 0
        and     v3.16b, v2.16b, v30.16b
        and     v18.16b, v17.16b, v30.16b
        tbl     v3.16b, {v3.16b}, v26.16b
        tbl     v18.16b, {v18.16b}, v26.16b
        orr     v3.16b, v3.16b, v27.16b
        orr     v18.16b, v18.16b, v27.16b
        tbl     v4.16b, {v1.16b}, v3.16b
        tbl     v5.16b, {v16.16b}, v18.16b
        stp     q4, q5, [x0]

        // Row 1
        ushr    v2.4s, v2.4s, #8
        ushr    v17.4s, v17.4s, #8
        and     v3.16b, v2.16b, v30.16b
        and     v18.16b, v17.16b, v30.16b
        tbl     v3.16b, {v3.16b}, v26.16b
        tbl     v18.16b, {v18.16b}, v26.16b
        orr     v3.16b, v3.16b, v27.16b
        orr     v18.16b, v18.16b, v27.16b
        tbl     v4.16b, {v1.16b}, v3.16b
        tbl     v5.16b, {v16.16b}, v18.16b
        add     x7, x0, x1
        stp     q4, q5, [x7]

        // Row 2
        ushr    v2.4s, v2.4s, #8
        ushr    v17.4s, v17.4s, #8
        and     v3.16b, v2.16b, v30.16b
        and     v18.16b, v17.16b, v30.16b
        tbl     v3.16b, {v3.16b}, v26.16b
        tbl     v18.16b, {v18.16b}, v26.16b
        orr     v3.16b, v3.16b, v27.16b
        orr     v18.16b, v18.16b, v27.16b
        tbl     v4.16b, {v1.16b}, v3.16b
        tbl     v5.16b, {v16.16b}, v18.16b
        add     x7, x0, x5
        stp     q4, q5, [x7]

        // Row 3
        ushr    v2.4s, v2.4s, #8
        ushr    v17.4s, v17.4s, #8
        and     v3.16b, v2.16b, v30.16b
        and     v18.16b, v17.16b, v30.16b
        tbl     v3.16b, {v3.16b}, v26.16b
        tbl     v18.16b, {v18.16b}, v26.16b
        orr     v3.16b, v3.16b, v27.16b
        orr     v18.16b, v18.16b, v27.16b
        tbl     v4.16b, {v1.16b}, v3.16b
        tbl     v5.16b, {v16.16b}, v18.16b
        add     x7, x0, x6
        stp     q4, q5, [x7]

        add     x0, x0, #32
        subs    w3, w3, #2
        cmp     w3, #2
        b.ge    1b
2:
        cbz     w3, 9f
        ldr     d0, [x2]
        tbl     v1.16b, {v0.16b}, v28.16b
        dup     v2.8h, v0.h[0]
        dup     v3.8h, v0.h[1]
        cmhi    v6.8h, v2.8h, v3.8h
        and     v1.16b, v1.16b, v20.16b
        ushl    v1.8h, v1.8h, v21.8h
        mul     v1.8h, v1.8h, v22.8h
        urshr   v1.8h, v1.8h, #6
        orr     v1.16b, v1.16b, v23.16b
        ext     v2.16b, v1.16b, v1.16b, #8
        add     v3.8h, v1.8h, v1.8h
        add     v3.8h, v3.8h, v2.8h
        sqdmulh v3.8h, v3.8h, v29.8h
        add     v4.8h, v1.8h, v2.8h
        ushr    v4.8h, v4.8h, #1
        ins     v4.d[1], v24.d[1]
        bsl     v6.16b, v3.16b, v4.16b
        uzp1    v1.16b, v1.16b, v6.16b
        dup     v2.4s, v0.s[1]
        ushl    v2.4s, v2.4s, v25.4s
        and     v3.16b, v2.16b, v30.16b
        tbl     v3.16b, {v3.16b}, v26.16b
        orr     v3.16b, v3.16b, v27.16b
        tbl     v4.16b, {v1.16b}, v3.16b
        str     q4, [x0]
        ushr    v2.4s, v2.4s, #8
        and     v3.16b, v2.16b, v30.16b
        tbl     v3.16b, {v3.16b}, v26.16b
        orr     v3.16b, v3.16b, v27.16b
        tbl     v4.16b, {v1.16b}, v3.16b
        str     q4, [x0, x1]
        ushr    v2.4s, v2.4s, #8
        and     v3.16b, v2.16b, v30.16b
        tbl     v3.16b, {v3.16b}, v26.16b
        orr     v3.16b, v3.16b, v27.16b
        tbl     v4.16b, {v1.16b}, v3.16b
        str     q4, [x0, x5]
        ushr    v2.4s, v2.4s, #8
        and     v3.16b, v2.16b, v30.16b
        tbl     v3.16b, {v3.16b}, v26.16b
        orr     v3.16b, v3.16b, v27.16b
        tbl     v4.16b, {v1.16b}, v3.16b
        str     q4, [x0, x6]
9:
        ret
endfunc

function ff_dxt1_block_neon, export=1
        mov     x9, x30
        mov     w3, #1
        bl      X(ff_dxt1_row_neon)
        mov     w0, #8
        mov     x30, x9
        ret
endfunc

//=============================================================================
// void ff_dxt5_row_neon(uint8_t *dst, ptrdiff_t stride, const uint8_t *block, int w_blocks)
// Hoists ALL constants in v8..v31 (zero loads inside inner loop!)
//=============================================================================
function ff_dxt5_row_neon, export=1
        cmp     w3, #0
        b.le    9f
        stp     d8,  d9,  [sp, #-64]!
        stp     d10, d11, [sp, #16]
        stp     d12, d13, [sp, #32]
        stp     d14, d15, [sp, #48]

        movrel  x4, dec_tables
        ldr     q8,  [x4, #80]          // v8  = code_sh
        ldp     q9,  q10, [x4, #96]     // v9  = rep4, v10 = 0123
        ldp     q11, q12, [x4, #272]    // v11 = alpha_r0, v12 = alpha_r1
        ldp     q13, q14, [x4, #304]    // v13 = alpha_r2, v14 = alpha_r3
        movi    v15.4s, #0x0C           // v15 = 0x0C
        ldp     q17, q18, [x4, #0]      // v17 = 565_mask, v18 = 565_shr
        ldr     q19, [x4, #32]          // v19 = 565_mul
        ldr     q20, [x4, #144]         // v20 = dxt5_c0c1
        ldr     q21, [x4, #496]         // v21 = rcp3
        ldr     q22, [x4, #64]          // v22 = c3_le
        ldr     q23, [x4, #528]         // v23 = rcp5
        ldp     q24, q25, [x4, #160]    // a7_w0, a7_w1
        ldp     q26, q27, [x4, #192]    // a5_w0, a5_w1
        ldp     q28, q29, [x4, #224]    // aidx_lo, aidx_hi
        ldr     q30, [x4, #256]         // aidx_shl
        ldr     q31, [x4, #512]         // rcp7
        add     x5, x1, x1
        add     x6, x5, x1
1:
        ldr     q0, [x2], #16
        ALPHA_DECODE_ONE v0, v16, v1, v2, v3, v4, v5

        tbl     v1.16b, {v0.16b}, v20.16b
        and     v1.16b, v1.16b, v17.16b
        ushl    v1.8h, v1.8h, v18.8h
        mul     v1.8h, v1.8h, v19.8h
        urshr   v1.8h, v1.8h, #6
        ext     v2.16b, v1.16b, v1.16b, #8
        add     v3.8h, v1.8h, v1.8h
        add     v3.8h, v3.8h, v2.8h
        sqdmulh v3.8h, v3.8h, v21.8h
        uzp1    v1.16b, v1.16b, v3.16b

        dup     v2.4s, v0.s[3]
        ushl    v2.4s, v2.4s, v8.4s

        // Row 0..3: ZERO table loads!
        and     v3.16b, v2.16b, v15.16b
        tbl     v3.16b, {v3.16b}, v9.16b
        orr     v3.16b, v3.16b, v10.16b
        tbl     v4.16b, {v1.16b}, v3.16b
        tbl     v5.16b, {v16.16b}, v11.16b
        orr     v4.16b, v4.16b, v5.16b
        str     q4, [x0]

        ushr    v2.4s, v2.4s, #8
        and     v3.16b, v2.16b, v15.16b
        tbl     v3.16b, {v3.16b}, v9.16b
        orr     v3.16b, v3.16b, v10.16b
        tbl     v4.16b, {v1.16b}, v3.16b
        tbl     v5.16b, {v16.16b}, v12.16b
        orr     v4.16b, v4.16b, v5.16b
        str     q4, [x0, x1]

        ushr    v2.4s, v2.4s, #8
        and     v3.16b, v2.16b, v15.16b
        tbl     v3.16b, {v3.16b}, v9.16b
        orr     v3.16b, v3.16b, v10.16b
        tbl     v4.16b, {v1.16b}, v3.16b
        tbl     v5.16b, {v16.16b}, v13.16b
        orr     v4.16b, v4.16b, v5.16b
        str     q4, [x0, x5]

        ushr    v2.4s, v2.4s, #8
        and     v3.16b, v2.16b, v15.16b
        tbl     v3.16b, {v3.16b}, v9.16b
        orr     v3.16b, v3.16b, v10.16b
        tbl     v4.16b, {v1.16b}, v3.16b
        tbl     v5.16b, {v16.16b}, v14.16b
        orr     v4.16b, v4.16b, v5.16b
        str     q4, [x0, x6]

        add     x0, x0, #16
        subs    w3, w3, #1
        b.ne    1b

        ldp     d14, d15, [sp, #48]
        ldp     d12, d13, [sp, #32]
        ldp     d10, d11, [sp, #16]
        ldp     d8,  d9,  [sp], #64
9:
        ret
endfunc

function ff_dxt5_block_neon, export=1
        mov     x9, x30
        mov     w3, #1
        bl      X(ff_dxt5_row_neon)
        mov     w0, #16
        mov     x30, x9
        ret
endfunc

//=============================================================================
// void ff_dxt5ys_row_neon(uint8_t *dst, ptrdiff_t stride, const uint8_t *block, int w_blocks)
// Hoists rep4, 0123, rgba_int, code_sh, y_r0..r3 in v8..v15 (cuts 16 loads/block!)
//=============================================================================
function ff_dxt5ys_row_neon, export=1
        cmp     w3, #0
        b.le    9f
        stp     d8,  d9,  [sp, #-64]!
        stp     d10, d11, [sp, #16]
        stp     d12, d13, [sp, #32]
        stp     d14, d15, [sp, #48]

        movrel  x4, dec_tables
        ldr     q8,  [x4, #80]          // v8  = code_sh
        ldp     q9,  q10, [x4, #96]     // v9  = rep4, v10 = 0123
        ldr     q11, [x4, #416]         // v11 = rgba_int
        ldp     q12, q13, [x4, #432]    // v12 = y_r0, v13 = y_r1
        ldp     q14, q15, [x4, #464]    // v14 = y_r2, v15 = y_r3
        ldp     q17, q18, [x4, #0]      // v17 = 565_mask, v18 = 565_shr
        ldr     q19, [x4, #32]          // v19 = 565_mul
        ldr     q20, [x4, #144]         // v20 = dxt5_c0c1
        ldr     q21, [x4, #496]         // v21 = rcp3
        ldr     q22, [x4, #64]          // v22 = c3_le
        ldr     q23, [x4, #528]         // v23 = rcp5
        ldp     q24, q25, [x4, #160]    // a7_w0, a7_w1
        ldp     q26, q27, [x4, #192]    // a5_w0, a5_w1
        ldp     q28, q29, [x4, #224]    // aidx_lo, aidx_hi
        ldr     q30, [x4, #256]         // aidx_shl
        ldr     q31, [x4, #512]         // rcp7
        add     x5, x1, x1
        add     x6, x5, x1
1:
        ldr     q0, [x2], #16
        ALPHA_DECODE_ONE v0, v16, v1, v2, v3, v4, v5

        tbl     v1.16b, {v0.16b}, v20.16b
        and     v1.16b, v1.16b, v17.16b
        ushl    v1.8h, v1.8h, v18.8h
        mul     v1.8h, v1.8h, v19.8h
        urshr   v1.8h, v1.8h, #6
        ext     v2.16b, v1.16b, v1.16b, #8
        add     v3.8h, v1.8h, v1.8h
        add     v3.8h, v3.8h, v2.8h
        sqdmulh v3.8h, v3.8h, v21.8h

        uzp1    v2.4s, v1.4s, v3.4s
        uzp2    v4.4s, v1.4s, v3.4s
        ushr    v4.8h, v4.8h, #3
        ldr     q5, [x4, #400]          // s_dup8
        tbl     v4.16b, {v4.16b}, v5.16b

        ldp     q5, q6, [x4, #336]      // inv14_lo
        tbl     v1.16b, {v5.16b, v6.16b}, v4.16b
        ldp     q5, q6, [x4, #368]      // inv14_hi
        tbl     v3.16b, {v5.16b, v6.16b}, v4.16b
        zip1    v1.16b, v1.16b, v3.16b

        movi    v5.8h, #128
        sub     v2.8h, v2.8h, v5.8h
        abs     v3.8h, v2.8h
        shl     v3.8h, v3.8h, #1
        sqdmulh v3.8h, v3.8h, v1.8h
        cmlt    v4.8h, v2.8h, #0
        eor     v3.16b, v3.16b, v4.16b
        sub     v3.8h, v3.8h, v4.8h

        ushr    v4.4s, v3.4s, #16
        sub     v1.8h, v3.8h, v4.8h     // pal_dRG
        add     v2.8h, v3.8h, v4.8h
        neg     v2.8h, v2.8h
        ldp     q5, q6, [x4, #544]      // 0x0000FFFF, 0x00FF0000
        and     v2.16b, v2.16b, v5.16b
        orr     v2.16b, v2.16b, v6.16b  // pal_dBA

        dup     v0.4s, v0.s[3]
        ushl    v0.4s, v0.4s, v8.4s
        movi    v7.4s, #0x0C

        // Row 0..3: ZERO table loads!
        .macro DXT5YS_ROW_FAST y_reg
        and     v3.16b, v0.16b, v7.16b
        tbl     v3.16b, {v3.16b}, v9.16b
        orr     v3.16b, v3.16b, v10.16b
        tbl     v4.16b, {v1.16b}, v3.16b
        tbl     v5.16b, {v2.16b}, v3.16b
        tbl     v6.16b, {v16.16b}, \y_reg\().16b
        add     v4.8h, v4.8h, v6.8h
        add     v5.8h, v5.8h, v6.8h
        sqxtun  v4.8b, v4.8h
        sqxtun2 v4.16b, v5.8h
        tbl     v4.16b, {v4.16b}, v11.16b
        .endm

        DXT5YS_ROW_FAST v12
        str     q4, [x0]
        ushr    v0.4s, v0.4s, #8
        DXT5YS_ROW_FAST v13
        str     q4, [x0, x1]
        ushr    v0.4s, v0.4s, #8
        DXT5YS_ROW_FAST v14
        str     q4, [x0, x5]
        ushr    v0.4s, v0.4s, #8
        DXT5YS_ROW_FAST v15
        str     q4, [x0, x6]
        .purgem DXT5YS_ROW_FAST

        add     x0, x0, #16
        subs    w3, w3, #1
        b.ne    1b

        ldp     d14, d15, [sp, #48]
        ldp     d12, d13, [sp, #32]
        ldp     d10, d11, [sp, #16]
        ldp     d8,  d9,  [sp], #64
9:
        ret
endfunc

function ff_dxt5ys_block_neon, export=1
        mov     x9, x30
        mov     w3, #1
        bl      X(ff_dxt5ys_row_neon)
        mov     w0, #16
        mov     x30, x9
        ret
endfunc

//=============================================================================
// void ff_rgtc1u_gray_row_neon (2x unroll -> 8-byte str d per scanline!)
//=============================================================================
function ff_rgtc1u_gray_row_neon, export=1
        cmp     w3, #0
        b.le    9f
        movrel  x4, dec_tables
        ldr     q22, [x4, #64]
        ldr     q23, [x4, #528]
        ldp     q24, q25, [x4, #160]
        ldp     q26, q27, [x4, #192]
        ldp     q28, q29, [x4, #224]
        ldr     q30, [x4, #256]
        ldr     q31, [x4, #512]
        add     x5, x1, x1
        add     x6, x5, x1
        cmp     w3, #2
        b.lt    2f
1:
        ldr     d0, [x2], #8
        ldr     d17, [x2], #8
        ALPHA_DECODE_ONE v0,  v16, v1, v2, v3, v4, v5
        ALPHA_DECODE_ONE v17, v18, v1, v2, v3, v4, v5
        zip1    v6.4s, v16.4s, v18.4s   // [r0_A, r0_B, r1_A, r1_B]
        zip2    v7.4s, v16.4s, v18.4s   // [r2_A, r2_B, r3_A, r3_B]
        str     d6, [x0]
        add     x7, x0, x1
        st1     {v6.d}[1], [x7]
        add     x7, x0, x5
        str     d7, [x7]
        add     x7, x0, x6
        st1     {v7.d}[1], [x7]
        add     x0, x0, #8
        subs    w3, w3, #2
        cmp     w3, #2
        b.ge    1b
2:
        cbz     w3, 9f
        ldr     d0, [x2]
        ALPHA_DECODE_ONE v0, v16, v1, v2, v3, v4, v5
        st1     {v16.s}[0], [x0]
        add     x7, x0, x1
        st1     {v16.s}[1], [x7]
        add     x7, x0, x5
        st1     {v16.s}[2], [x7]
        add     x7, x0, x6
        st1     {v16.s}[3], [x7]
9:
        ret
endfunc

function ff_rgtc1u_gray_block_neon, export=1
        mov     x9, x30
        mov     w3, #1
        bl      X(ff_rgtc1u_gray_row_neon)
        mov     w0, #8
        mov     x30, x9
        ret
endfunc

//=============================================================================
// void ff_rgtc1u_alpha_row_neon (2x unroll -> ldp/stp q6, q7 = 32 bytes/row!)
//=============================================================================
function ff_rgtc1u_alpha_row_neon, export=1
        cmp     w3, #0
        b.le    9f
        movrel  x4, dec_tables
        ldr     q22, [x4, #64]
        ldr     q23, [x4, #528]
        ldp     q24, q25, [x4, #160]
        ldp     q26, q27, [x4, #192]
        ldp     q28, q29, [x4, #224]
        ldr     q30, [x4, #256]
        ldr     q31, [x4, #512]
        ldp     q17, q18, [x4, #272]
        ldp     q19, q20, [x4, #304]
        movi    v21.4s, #0xFF, lsl #24
        add     x5, x1, x1
        add     x6, x5, x1
        cmp     w3, #2
        b.lt    2f
1:
        ldr     d0, [x2], #8
        ldr     d7, [x2], #8
        ALPHA_DECODE_ONE v0, v16, v1, v2, v3, v4, v5
        ALPHA_DECODE_ONE v7, v0,  v1, v2, v3, v4, v5

        ldp     q6, q7, [x0]
        bic     v6.16b, v6.16b, v21.16b
        bic     v7.16b, v7.16b, v21.16b
        tbl     v1.16b, {v16.16b}, v17.16b
        tbl     v2.16b, {v0.16b}, v17.16b
        orr     v6.16b, v6.16b, v1.16b
        orr     v7.16b, v7.16b, v2.16b
        stp     q6, q7, [x0]

        add     x7, x0, x1
        ldp     q6, q7, [x7]
        bic     v6.16b, v6.16b, v21.16b
        bic     v7.16b, v7.16b, v21.16b
        tbl     v1.16b, {v16.16b}, v18.16b
        tbl     v2.16b, {v0.16b}, v18.16b
        orr     v6.16b, v6.16b, v1.16b
        orr     v7.16b, v7.16b, v2.16b
        stp     q6, q7, [x7]

        add     x7, x0, x5
        ldp     q6, q7, [x7]
        bic     v6.16b, v6.16b, v21.16b
        bic     v7.16b, v7.16b, v21.16b
        tbl     v1.16b, {v16.16b}, v19.16b
        tbl     v2.16b, {v0.16b}, v19.16b
        orr     v6.16b, v6.16b, v1.16b
        orr     v7.16b, v7.16b, v2.16b
        stp     q6, q7, [x7]

        add     x7, x0, x6
        ldp     q6, q7, [x7]
        bic     v6.16b, v6.16b, v21.16b
        bic     v7.16b, v7.16b, v21.16b
        tbl     v1.16b, {v16.16b}, v20.16b
        tbl     v2.16b, {v0.16b}, v20.16b
        orr     v6.16b, v6.16b, v1.16b
        orr     v7.16b, v7.16b, v2.16b
        stp     q6, q7, [x7]

        add     x0, x0, #32
        subs    w3, w3, #2
        cmp     w3, #2
        b.ge    1b
2:
        cbz     w3, 9f
        ldr     d0, [x2]
        ALPHA_DECODE_ONE v0, v16, v1, v2, v3, v4, v5
        ldr     q6, [x0]
        bic     v6.16b, v6.16b, v21.16b
        tbl     v7.16b, {v16.16b}, v17.16b
        orr     v6.16b, v6.16b, v7.16b
        str     q6, [x0]
        ldr     q6, [x0, x1]
        bic     v6.16b, v6.16b, v21.16b
        tbl     v7.16b, {v16.16b}, v18.16b
        orr     v6.16b, v6.16b, v7.16b
        str     q6, [x0, x1]
        ldr     q6, [x0, x5]
        bic     v6.16b, v6.16b, v21.16b
        tbl     v7.16b, {v16.16b}, v19.16b
        orr     v6.16b, v6.16b, v7.16b
        str     q6, [x0, x5]
        ldr     q6, [x0, x6]
        bic     v6.16b, v6.16b, v21.16b
        tbl     v7.16b, {v16.16b}, v20.16b
        orr     v6.16b, v6.16b, v7.16b
        str     q6, [x0, x6]
9:
        ret
endfunc

function ff_rgtc1u_alpha_block_neon, export=1
        mov     x9, x30
        mov     w3, #1
        bl      X(ff_rgtc1u_alpha_row_neon)
        mov     w0, #8
        mov     x30, x9
        ret
endfunc
