/*
 * AArch64 NEON V210 planar packing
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

const v210enc_10_consts, align=4
        // Y shift multipliers: [4, 1, 16, 4, 1, 16, 0, 0]
        .hword  4, 1, 16, 4, 1, 16, 0, 0
        // U shift multipliers: [1, 4, 16, 1, 4, 16, 0, 0]
        .hword  1, 4, 16, 1, 4, 16, 0, 0
        // V shift multipliers: [16, 1, 4, 16, 1, 4, 0, 0]
        .hword  16, 1, 4, 16, 1, 4, 0, 0
        // Y byte shuffle (6 luma samples in bytes 0..11 -> 16-byte v210)
        .byte   0xff, 0, 1, 0xff,  2, 3, 4, 5,  0xff, 6, 7, 0xff,  8, 9, 10, 11
        // UV byte shuffle 0 (U0..U2 in v_u[0..5], V0..V2 in v_v[0..5] -> idx 16..21)
        .byte   0, 1, 16, 17,  0xff, 2, 3, 0xff,  18, 19, 4, 5,  0xff, 20, 21, 0xff
        // UV byte shuffle 1 (U3..U5 in v_u[6..11], V3..V5 in v_v[6..11] -> idx 22..27)
        .byte   6, 7, 22, 23,  0xff, 8, 9, 0xff,  24, 25, 10, 11,  0xff, 26, 27, 0xff
endconst

const v210enc_8_consts, align=4
        // Words 0..3 from v_y=[Y0..Y11], v_uv=[U0..U5, x, x, V0..V5, x, x]
        .byte   16, 0, 24, 0xff,   1, 17, 2, 0xff,  25, 3, 18, 0xff,   4, 26, 5, 0xff
        // Words 4..7
        .byte   19, 6, 27, 0xff,   7, 20, 8, 0xff,  28, 9, 21, 0xff,  10, 29, 11, 0xff
        // Bit masks for 8-bit -> 10-bit packing in 32-bit words
        .word   0x000003fc, 0x000003fc, 0x000003fc, 0x000003fc
        .word   0x000ff000, 0x000ff000, 0x000ff000, 0x000ff000
        .word   0x3fc00000, 0x3fc00000, 0x3fc00000, 0x3fc00000
endconst

// Pack 12 8-bit pixels from consecutive {vy, vuv} into 2 output vectors dst0, dst1
.macro PACK8_12PX vy, vuv, dst0, dst1, t0, t1, t2
        tbl             \t0\().16b, {\vy\().16b, \vuv\().16b}, v18.16b
        tbl             \t1\().16b, {\vy\().16b, \vuv\().16b}, v19.16b

        shl             \dst0\().4s, \t0\().4s, #2
        shl             \t2\().4s,   \t0\().4s, #4
        shl             \t0\().4s,   \t0\().4s, #6
        and             \dst0\().16b, \dst0\().16b, v20.16b
        bit             \dst0\().16b, \t2\().16b,   v21.16b
        bit             \dst0\().16b, \t0\().16b,   v22.16b

        shl             \dst1\().4s, \t1\().4s, #2
        shl             \t2\().4s,   \t1\().4s, #4
        shl             \t1\().4s,   \t1\().4s, #6
        and             \dst1\().16b, \dst1\().16b, v20.16b
        bit             \dst1\().16b, \t2\().16b,   v21.16b
        bit             \dst1\().16b, \t1\().16b,   v22.16b
.endm

// void ff_v210_planar_pack_10_neon(const uint16_t *y, const uint16_t *u,
//                                  const uint16_t *v, uint8_t *dst,
//                                  ptrdiff_t width)
function ff_v210_planar_pack_10_neon, export=1
        movrel          x7, v210enc_10_consts
        movi            v16.8h, #4
        mov             w6, #0x03fb
        dup             v17.8h, w6
        ld1             {v18.8h, v19.8h, v20.8h}, [x7], #48
        ld1             {v21.16b, v22.16b, v23.16b}, [x7]

        cmp             x4, #24
        b.lt            2f

1:
        // Pure-SIMD 24-pixel loop: 48B Y, 24B U, 24B V -> 64B dst (zero GPR->SIMD stalls!)
        ldr             q0, [x0]                // Y0..Y7
        ldr             q1, [x0, #16]           // Y8..Y15
        ldr             q2, [x0, #32]           // Y16..Y23
        add             x0, x0, #48
        ext             v3.16b, v0.16b, v1.16b, #12 // Y6..Y11
        ext             v1.16b, v1.16b, v2.16b, #8  // Y12..Y17
        ext             v2.16b, v2.16b, v2.16b, #4  // Y18..Y23

        ldr             q4, [x1]                // U0..U7
        ldr             d6, [x1, #16]           // U8..U11
        add             x1, x1, #24
        ext             v6.16b, v4.16b, v6.16b, #12 // U6..U11

        ldr             q5, [x2]                // V0..V7
        ldr             d7, [x2, #16]           // V8..V11
        add             x2, x2, #24
        ext             v7.16b, v5.16b, v7.16b, #12 // V6..V11

        umax            v0.8h, v0.8h, v16.8h
        umax            v3.8h, v3.8h, v16.8h
        umax            v1.8h, v1.8h, v16.8h
        umax            v2.8h, v2.8h, v16.8h
        umax            v4.8h, v4.8h, v16.8h
        umax            v5.8h, v5.8h, v16.8h
        umax            v6.8h, v6.8h, v16.8h
        umax            v7.8h, v7.8h, v16.8h

        umin            v0.8h, v0.8h, v17.8h
        umin            v3.8h, v3.8h, v17.8h
        umin            v1.8h, v1.8h, v17.8h
        umin            v2.8h, v2.8h, v17.8h
        umin            v4.8h, v4.8h, v17.8h
        umin            v5.8h, v5.8h, v17.8h
        umin            v6.8h, v6.8h, v17.8h
        umin            v7.8h, v7.8h, v17.8h

        mul             v0.8h, v0.8h, v18.8h
        mul             v3.8h, v3.8h, v18.8h
        mul             v1.8h, v1.8h, v18.8h
        mul             v2.8h, v2.8h, v18.8h
        mul             v4.8h, v4.8h, v19.8h
        mul             v6.8h, v6.8h, v19.8h
        mul             v5.8h, v5.8h, v20.8h
        mul             v7.8h, v7.8h, v20.8h

        tbl             v0.16b, {v0.16b}, v21.16b
        tbl             v3.16b, {v3.16b}, v21.16b
        tbl             v1.16b, {v1.16b}, v21.16b
        tbl             v2.16b, {v2.16b}, v21.16b
        tbl             v24.16b, {v4.16b, v5.16b}, v22.16b
        tbl             v25.16b, {v4.16b, v5.16b}, v23.16b
        tbl             v26.16b, {v6.16b, v7.16b}, v22.16b
        tbl             v27.16b, {v6.16b, v7.16b}, v23.16b

        orr             v0.16b, v0.16b, v24.16b
        orr             v3.16b, v3.16b, v25.16b
        orr             v1.16b, v1.16b, v26.16b
        orr             v2.16b, v2.16b, v27.16b

        stp             q0, q3, [x3], #32
        stp             q1, q2, [x3], #32
        sub             x4, x4, #24
        cmp             x4, #24
        b.ge            1b

2:
        // 12-pixel tail using direct ld1 lane loads (zero GPR->SIMD stalls)
        cmp             x4, #12
        b.lt            3f

        ldr             q0, [x0]
        ldr             d1, [x0, #16]
        add             x0, x0, #24
        ext             v1.16b, v0.16b, v1.16b, #12

        ldr             d2, [x1], #8
        ld1             {v2.s}[2], [x1], #4
        ldr             d3, [x2], #8
        ld1             {v3.s}[2], [x2], #4

        umax            v0.8h, v0.8h, v16.8h
        umax            v1.8h, v1.8h, v16.8h
        umax            v2.8h, v2.8h, v16.8h
        umax            v3.8h, v3.8h, v16.8h

        umin            v0.8h, v0.8h, v17.8h
        umin            v1.8h, v1.8h, v17.8h
        umin            v2.8h, v2.8h, v17.8h
        umin            v3.8h, v3.8h, v17.8h

        mul             v0.8h, v0.8h, v18.8h
        mul             v1.8h, v1.8h, v18.8h
        mul             v2.8h, v2.8h, v19.8h
        mul             v3.8h, v3.8h, v20.8h

        tbl             v0.16b, {v0.16b}, v21.16b
        tbl             v1.16b, {v1.16b}, v21.16b
        tbl             v4.16b, {v2.16b, v3.16b}, v22.16b
        tbl             v5.16b, {v2.16b, v3.16b}, v23.16b

        orr             v0.16b, v0.16b, v4.16b
        orr             v1.16b, v1.16b, v5.16b
        stp             q0, q1, [x3], #32
        sub             x4, x4, #12

3:
        // 6-pixel tail (odd multiples of 6)
        cmp             x4, #6
        b.lt            4f

        ldr             d0, [x0], #8
        ld1             {v0.s}[2], [x0]
        ldr             s2, [x1], #4
        ld1             {v2.h}[2], [x1]
        ldr             s3, [x2], #4
        ld1             {v3.h}[2], [x2]

        umax            v0.8h, v0.8h, v16.8h
        umax            v2.8h, v2.8h, v16.8h
        umax            v3.8h, v3.8h, v16.8h

        umin            v0.8h, v0.8h, v17.8h
        umin            v2.8h, v2.8h, v17.8h
        umin            v3.8h, v3.8h, v17.8h

        mul             v0.8h, v0.8h, v18.8h
        mul             v2.8h, v2.8h, v19.8h
        mul             v3.8h, v3.8h, v20.8h

        tbl             v0.16b, {v0.16b}, v21.16b
        tbl             v4.16b, {v2.16b, v3.16b}, v22.16b
        orr             v0.16b, v0.16b, v4.16b
        str             q0, [x3]

4:
        ret
endfunc

// void ff_v210_planar_pack_8_neon(const uint8_t *y, const uint8_t *u,
//                                 const uint8_t *v, uint8_t *dst,
//                                 ptrdiff_t width)
function ff_v210_planar_pack_8_neon, export=1
        cmp             x4, #12
        b.lt            3f

        movrel          x7, v210enc_8_consts
        movi            v16.16b, #1
        movi            v17.16b, #254
        ld1             {v18.16b, v19.16b}, [x7], #32
        ld1             {v20.4s, v21.4s, v22.4s}, [x7]

        cmp             x4, #48
        b.lt            2f

1:
        // Pure-SIMD 48-pixel loop: 48B Y, 24B U, 24B V -> 128B dst (zero GPR->SIMD stalls!)
        ldr             q0, [x0]                // Y0..Y15
        ldr             q2, [x0, #16]           // Y16..Y31
        ldr             q4, [x0, #32]           // Y32..Y47
        add             x0, x0, #48

        ldr             q23, [x1]               // U0..U15
        ldr             d24, [x1, #16]          // U16..U23
        add             x1, x1, #24

        ldr             q25, [x2]               // V0..V15
        ldr             d26, [x2, #16]          // V16..V23
        add             x2, x2, #24

        umax            v0.16b,  v0.16b,  v16.16b
        umax            v2.16b,  v2.16b,  v16.16b
        umax            v4.16b,  v4.16b,  v16.16b
        umax            v23.16b, v23.16b, v16.16b
        umax            v24.16b, v24.16b, v16.16b
        umax            v25.16b, v25.16b, v16.16b
        umax            v26.16b, v26.16b, v16.16b

        umin            v0.16b,  v0.16b,  v17.16b
        umin            v2.16b,  v2.16b,  v17.16b
        umin            v4.16b,  v4.16b,  v17.16b
        umin            v23.16b, v23.16b, v17.16b
        umin            v24.16b, v24.16b, v17.16b
        umin            v25.16b, v25.16b, v17.16b
        umin            v26.16b, v26.16b, v17.16b

        // Chunk 0: Y0..Y11 in v0, UV0..5 in v1
        trn1            v1.2d, v23.2d, v25.2d
        PACK8_12PX      v0, v1, v27, v28, v29, v30, v31
        stp             q27, q28, [x3], #32

        // Chunk 1: Y12..Y23 in v0, UV6..11 in v1
        ext             v0.16b, v0.16b, v2.16b, #12
        ext             v27.16b, v23.16b, v24.16b, #6
        ext             v28.16b, v25.16b, v26.16b, #6
        trn1            v1.2d, v27.2d, v28.2d
        PACK8_12PX      v0, v1, v27, v28, v29, v30, v31
        stp             q27, q28, [x3], #32

        // Chunk 2: Y24..Y35 in v2, UV12..17 in v3
        ext             v2.16b, v2.16b, v4.16b, #8
        ext             v27.16b, v23.16b, v24.16b, #12
        ext             v28.16b, v25.16b, v26.16b, #12
        trn1            v3.2d, v27.2d, v28.2d
        PACK8_12PX      v2, v3, v27, v28, v29, v30, v31
        stp             q27, q28, [x3], #32

        // Chunk 3: Y36..Y47 in v4, UV18..23 in v5
        ext             v4.16b, v4.16b, v4.16b, #4
        ext             v27.16b, v24.16b, v24.16b, #2
        ext             v28.16b, v26.16b, v26.16b, #2
        trn1            v5.2d, v27.2d, v28.2d
        PACK8_12PX      v4, v5, v27, v28, v29, v30, v31
        stp             q27, q28, [x3], #32

        sub             x4, x4, #48
        cmp             x4, #48
        b.ge            1b

2:
        cmp             x4, #12
        b.lt            3f

        // 12-pixel tail using direct ld1 lane loads (zero GPR->SIMD stalls)
        ldr             d0, [x0], #8
        ld1             {v0.s}[2], [x0], #4

        ldr             s1, [x1], #4
        ld1             {v1.h}[2], [x1], #2
        ld1             {v1.s}[2], [x2], #4
        ld1             {v1.h}[6], [x2], #2

        umax            v0.16b, v0.16b, v16.16b
        umax            v1.16b, v1.16b, v16.16b
        umin            v0.16b, v0.16b, v17.16b
        umin            v1.16b, v1.16b, v17.16b

        PACK8_12PX      v0, v1, v4, v5, v2, v3, v6
        stp             q4, q5, [x3], #32

        sub             x4, x4, #12
        cmp             x4, #12
        b.ge            2b

3:
        ret
endfunc
