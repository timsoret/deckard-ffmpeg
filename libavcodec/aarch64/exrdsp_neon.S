/*
 * AArch64 NEON optimized functions for OpenEXR decoder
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

const b44_tables, align=4
        // tbl0: gathers col0 (lanes 0..3) and col1 (lanes 4..7) from v0 = [b0..b7, b6..b13]
        .byte           0x80, 0x80,  3,  2,  4,  3,  4, 0x80
        .byte           0x80,  5,    6,  5,  7,  6,  7, 0x80
        // tbl1: gathers col2 (lanes 0..3) and col3 (lanes 4..7) from v0 = [b0..b7, b6..b13]
        .byte           0x80, 10,   11, 10, 12, 11, 12, 0x80
        .byte           0x80, 13,   14, 13, 15, 14, 15, 0x80
        // ushl right shifts per lane: -10, -4, -6, 0 (repeated)
        .short          -10, -4, -6, 0, -10, -4, -6, 0
endconst

/* void ff_reorder_pixels_neon(uint8_t *dst, const uint8_t *src, ptrdiff_t size);
 * x0: dst, x1: src, x2: size
 */
function ff_reorder_pixels_neon, export=1
        lsr             x2, x2, #1                  // half_size = size / 2
        add             x3, x1, x2                  // t2 = src + half_size
        cmp             x2, #64
        b.lt            2f
1:
        ldp             q0, q1, [x1], #32
        ldp             q2, q3, [x1], #32
        ldp             q4, q5, [x3], #32
        ldp             q6, q7, [x3], #32
        sub             x2, x2, #64
        zip1            v16.16b, v0.16b, v4.16b
        zip2            v17.16b, v0.16b, v4.16b
        zip1            v18.16b, v1.16b, v5.16b
        zip2            v19.16b, v1.16b, v5.16b
        stp             q16, q17, [x0], #32
        stp             q18, q19, [x0], #32
        zip1            v20.16b, v2.16b, v6.16b
        zip2            v21.16b, v2.16b, v6.16b
        zip1            v22.16b, v3.16b, v7.16b
        zip2            v23.16b, v3.16b, v7.16b
        stp             q20, q21, [x0], #32
        stp             q22, q23, [x0], #32
        cmp             x2, #64
        b.ge            1b
2:
        cmp             x2, #16
        b.lt            4f
3:
        ldr             q0, [x1], #16
        ldr             q4, [x3], #16
        sub             x2, x2, #16
        zip1            v16.16b, v0.16b, v4.16b
        zip2            v17.16b, v0.16b, v4.16b
        stp             q16, q17, [x0], #32
        cmp             x2, #16
        b.ge            3b
4:
        cbz             x2, 6f
5:
        ldrb            w4, [x1], #1
        ldrb            w5, [x3], #1
        subs            x2, x2, #1
        strb            w4, [x0], #1
        strb            w5, [x0], #1
        b.ne            5b
6:
        ret
endfunc

/* void ff_predictor_neon(uint8_t *src, ptrdiff_t size);
 * x0: src, x1: size
 */
function ff_predictor_neon, export=1
        cbz             x1, 6f
        movi            v0.16b, #0                  // zero
        movi            v1.16b, #0x80               // pb_80
        mov             v2.16b, v1.16b              // carry = 0x80
        cmp             x1, #32
        b.lt            2f
1:
        ldp             q3, q4, [x0]
        eor             v3.16b, v3.16b, v1.16b
        eor             v4.16b, v4.16b, v1.16b

        // Parallel 16-byte Kogge-Stone prefix sums for both halves
        ext             v5.16b, v0.16b, v3.16b, #15
        ext             v6.16b, v0.16b, v4.16b, #15
        add             v3.16b, v3.16b, v5.16b
        add             v4.16b, v4.16b, v6.16b

        ext             v5.16b, v0.16b, v3.16b, #14
        ext             v6.16b, v0.16b, v4.16b, #14
        add             v3.16b, v3.16b, v5.16b
        add             v4.16b, v4.16b, v6.16b

        ext             v5.16b, v0.16b, v3.16b, #12
        ext             v6.16b, v0.16b, v4.16b, #12
        add             v3.16b, v3.16b, v5.16b
        add             v4.16b, v4.16b, v6.16b

        ext             v5.16b, v0.16b, v3.16b, #8
        ext             v6.16b, v0.16b, v4.16b, #8
        add             v3.16b, v3.16b, v5.16b
        add             v4.16b, v4.16b, v6.16b

        // Combine chunk totals off the carry critical path
        dup             v5.16b, v3.b[15]
        dup             v6.16b, v4.b[15]
        add             v4.16b, v4.16b, v5.16b
        add             v7.16b, v5.16b, v6.16b

        add             v3.16b, v3.16b, v2.16b
        add             v4.16b, v4.16b, v2.16b
        add             v2.16b, v2.16b, v7.16b      // single 2c loop-carried op!
        stp             q3, q4, [x0], #32
        sub             x1, x1, #32
        cmp             x1, #32
        b.ge            1b
2:
        cmp             x1, #16
        b.lt            4f
        ldr             q3, [x0]
        eor             v3.16b, v3.16b, v1.16b
        ext             v5.16b, v0.16b, v3.16b, #15
        add             v3.16b, v3.16b, v5.16b
        ext             v5.16b, v0.16b, v3.16b, #14
        add             v3.16b, v3.16b, v5.16b
        ext             v5.16b, v0.16b, v3.16b, #12
        add             v3.16b, v3.16b, v5.16b
        ext             v5.16b, v0.16b, v3.16b, #8
        add             v3.16b, v3.16b, v5.16b
        add             v3.16b, v3.16b, v2.16b
        str             q3, [x0], #16
        dup             v2.16b, v3.b[15]
        sub             x1, x1, #16
4:
        cbz             x1, 6f
        umov            w2, v2.b[0]
5:
        ldrb            w3, [x0]
        eor             w3, w3, #0x80
        add             w2, w2, w3
        strb            w2, [x0], #1
        subs            x1, x1, #1
        b.ne            5b
6:
        ret
endfunc

/* void ff_b44_unpack_block_neon(uint8_t *dst, ptrdiff_t stride, const uint8_t src[14]);
 * x0: dst, x1: stride, x2: src
 */
function ff_b44_unpack_block_neon, export=1
        movrel          x3, b44_tables
        ldr             d0, [x2]                    // b[0..7]
        ldur            d1, [x2, #6]                // b[6..13] (exact 14B, zero overread)
        ldrh            w4, [x2]
        ldrb            w5, [x2, #2]
        ldp             q16, q17, [x3]              // tbl0, tbl1
        ldr             q18, [x3, #32]              // rshift
        ins             v0.d[1], v1.d[0]            // v0 = [b0..b7, b6..b13]
        rev16           w4, w4                      // s[0] = (b[0] << 8) | b[1]
        ubfx            w5, w5, #2, #4              // shift = (b[2] >> 2) & 15

        tbl             v2.16b, {v0.16b}, v16.16b   // [0, d4, d8, d12 | d1, d5, d9, d13]
        tbl             v3.16b, {v0.16b}, v17.16b   // [d2, d6, d10, d14 | d3, d7, d11, d15]
        dup             v5.8h, w5
        movi            v6.8h, #0x3f
        movi            v7.8h, #0x20

        ushl            v2.8h, v2.8h, v18.8h
        ushl            v3.8h, v3.8h, v18.8h
        and             v2.16b, v2.16b, v6.16b
        and             v3.16b, v3.16b, v6.16b
        sub             v2.8h, v2.8h, v7.8h
        sub             v3.8h, v3.8h, v7.8h
        ushl            v2.8h, v2.8h, v5.8h
        ushl            v3.8h, v3.8h, v5.8h
        ins             v2.h[0], w4                 // lane 0 = s[0]

        // Prefix sum col0 = [s0, s4, s8, s12]
        shl             d4, d2, #16
        add             v4.4h, v2.4h, v4.4h
        shl             d5, d4, #32
        add             v4.4h, v4.4h, v5.4h

        // Accumulate col1, col2, col3 across rows
        ext             v5.16b, v2.16b, v2.16b, #8
        ext             v7.16b, v3.16b, v3.16b, #8
        add             v5.4h, v4.4h, v5.4h         // col1
        add             v6.4h, v5.4h, v3.4h         // col2
        add             v7.4h, v6.4h, v7.4h         // col3

        // 4x4 transpose: v16 = [row0 | row2], v17 = [row1 | row3]
        trn1            v0.4h, v4.4h, v5.4h
        trn2            v1.4h, v4.4h, v5.4h
        trn1            v2.4h, v6.4h, v7.4h
        trn2            v3.4h, v6.4h, v7.4h
        zip1            v16.4s, v0.4s, v2.4s
        zip1            v17.4s, v1.4s, v3.4s

        // Undo B44 half-float mapping: (s & 0x8000) ? (s & 0x7fff) : ~s
        cmge            v0.8h, v16.8h, #0
        cmge            v1.8h, v17.8h, #0
        add             x4, x0, x1
        add             x5, x4, x1
        orr             v0.8h, #0x80, lsl #8
        orr             v1.8h, #0x80, lsl #8
        add             x6, x5, x1
        eor             v16.16b, v16.16b, v0.16b
        eor             v17.16b, v17.16b, v1.16b

        st1             {v16.d}[0], [x0]
        st1             {v17.d}[0], [x4]
        st1             {v16.d}[1], [x5]
        st1             {v17.d}[1], [x6]
        ret
endfunc

/* Macro for 2-row Haar inverse wavelet step (14-bit or 16-bit) */
.macro wdec_step mode, l, h, a, b, tmp
    .if \mode == 14
        sshr            \tmp\().8h, \h\().8h, #1
        sub             \b\().8h, \l\().8h, \tmp\().8h
        add             \a\().8h, \b\().8h, \h\().8h
    .else
        ushr            \tmp\().8h, \h\().8h, #1
        sub             \b\().8h, \l\().8h, \tmp\().8h
        add             \a\().8h, \b\().8h, \h\().8h
        eor             \a\().16b, \a\().16b, v31.16b
    .endif
.endm

/* void ff_wav_decode_{14,16}_p1_neon(uint16_t *r0, uint16_t *r1, int nx);
 * x0: r0, x1: r1, w2: nx
 */
.macro wav_decode_p1 mode
function ff_wav_decode_\mode\()_p1_neon, export=1
    .if \mode == 16
        movi            v31.8h, #0x80, lsl #8       // 0x8000
    .endif
        cmp             w2, #32
        b.lt            2f
1:
        // 32 elements (16 pairs) per iteration using ld2/st2 (zero uzp/zip!)
        mov             x3, x0
        mov             x4, x1
        ld2             {v0.8h, v1.8h},   [x3], #32 // r0 even/odd [0..15]
        ld2             {v16.8h, v17.8h}, [x3]      // r0 even/odd [16..31]
        ld2             {v2.8h, v3.8h},   [x4], #32 // r1 even/odd [0..15]
        ld2             {v18.8h, v19.8h}, [x4]      // r1 even/odd [16..31]

    .if \mode == 14
        // Vertical pass (block 0 & 1 interleaved)
        sshr            v24.8h, v2.8h,  #1
        sshr            v25.8h, v3.8h,  #1
        sshr            v26.8h, v18.8h, #1
        sshr            v27.8h, v19.8h, #1
        sub             v5.8h,  v0.8h,  v24.8h      // i10
        sub             v7.8h,  v1.8h,  v25.8h      // i11
        sub             v21.8h, v16.8h, v26.8h      // i10'
        sub             v23.8h, v17.8h, v27.8h      // i11'
        add             v4.8h,  v5.8h,  v2.8h       // i00
        add             v6.8h,  v7.8h,  v3.8h       // i01
        add             v20.8h, v21.8h, v18.8h      // i00'
        add             v22.8h, v23.8h, v19.8h      // i01'

        // Horizontal pass
        sshr            v24.8h, v6.8h,  #1
        sshr            v25.8h, v7.8h,  #1
        sshr            v26.8h, v22.8h, #1
        sshr            v27.8h, v23.8h, #1
        sub             v1.8h,  v4.8h,  v24.8h      // r0 odd
        sub             v3.8h,  v5.8h,  v25.8h      // r1 odd
        sub             v17.8h, v20.8h, v26.8h      // r0 odd'
        sub             v19.8h, v21.8h, v27.8h      // r1 odd'
        add             v0.8h,  v1.8h,  v6.8h       // r0 even
        add             v2.8h,  v3.8h,  v7.8h       // r1 even
        add             v16.8h, v17.8h, v22.8h      // r0 even'
        add             v18.8h, v19.8h, v23.8h      // r1 even'
    .else
        // Vertical pass (defer ^0x8000 on i00: cancels with horizontal ^0x8000 on r0_even!)
        ushr            v24.8h, v2.8h,  #1
        ushr            v25.8h, v3.8h,  #1
        ushr            v26.8h, v18.8h, #1
        ushr            v27.8h, v19.8h, #1
        sub             v5.8h,  v0.8h,  v24.8h      // i10
        sub             v7.8h,  v1.8h,  v25.8h      // i11
        sub             v21.8h, v16.8h, v26.8h      // i10'
        sub             v23.8h, v17.8h, v27.8h      // i11'
        add             v4.8h,  v5.8h,  v2.8h       // i00 ^ 0x8000
        add             v6.8h,  v7.8h,  v3.8h       // i01 ^ 0x8000
        add             v20.8h, v21.8h, v18.8h      // i00' ^ 0x8000
        add             v22.8h, v23.8h, v19.8h      // i01' ^ 0x8000
        eor             v6.16b,  v6.16b,  v31.16b   // i01
        eor             v22.16b, v22.16b, v31.16b   // i01'

        // Horizontal pass
        ushr            v24.8h, v6.8h,  #1
        ushr            v25.8h, v7.8h,  #1
        ushr            v26.8h, v22.8h, #1
        ushr            v27.8h, v23.8h, #1
        sub             v1.8h,  v4.8h,  v24.8h      // r0 odd ^ 0x8000
        sub             v3.8h,  v5.8h,  v25.8h      // r1 odd
        sub             v17.8h, v20.8h, v26.8h      // r0 odd' ^ 0x8000
        sub             v19.8h, v21.8h, v27.8h      // r1 odd'
        add             v0.8h,  v1.8h,  v6.8h       // r0 even (exact!)
        add             v2.8h,  v3.8h,  v7.8h       // r1 even ^ 0x8000
        add             v16.8h, v17.8h, v22.8h      // r0 even' (exact!)
        add             v18.8h, v19.8h, v23.8h      // r1 even' ^ 0x8000
        eor             v1.16b,  v1.16b,  v31.16b   // r0 odd
        eor             v2.16b,  v2.16b,  v31.16b   // r1 even
        eor             v17.16b, v17.16b, v31.16b   // r0 odd'
        eor             v18.16b, v18.16b, v31.16b   // r1 even'
    .endif

        st2             {v0.8h, v1.8h},   [x0], #32
        st2             {v16.8h, v17.8h}, [x0], #32
        st2             {v2.8h, v3.8h},   [x1], #32
        st2             {v18.8h, v19.8h}, [x1], #32
        sub             w2, w2, #32
        cmp             w2, #32
        b.ge            1b
2:
        cmp             w2, #16
        b.lt            3f
        ld2             {v0.8h, v1.8h}, [x0]
        ld2             {v2.8h, v3.8h}, [x1]
        wdec_step       \mode, v0, v2, v4, v5, v24
        wdec_step       \mode, v1, v3, v6, v7, v25
        wdec_step       \mode, v4, v6, v0, v1, v24
        wdec_step       \mode, v5, v7, v2, v3, v25
        st2             {v0.8h, v1.8h}, [x0], #32
        st2             {v2.8h, v3.8h}, [x1], #32
        sub             w2, w2, #16
3:
        cmp             w2, #2
        b.lt            5f
4:
        ldrh            w3, [x0]                    // r0[0]
        ldrh            w4, [x0, #2]                // r0[1]
    .if \mode == 14
        ldrsh           w5, [x1]                    // r1[0]
        ldrsh           w6, [x1, #2]                // r1[1]
        sub             w7, w3, w5, asr #1          // i10
        add             w3, w7, w5                  // i00
        sub             w8, w4, w6, asr #1          // i11
        add             w4, w8, w6                  // i01
        sxth            w4, w4
        sxth            w8, w8
        sub             w5, w3, w4, asr #1          // r0[1]
        add             w3, w5, w4                  // r0[0]
        sub             w6, w7, w8, asr #1          // r1[1]
        add             w7, w6, w8                  // r1[0]
    .else
        ldrh            w5, [x1]                    // r1[0]
        ldrh            w6, [x1, #2]                // r1[1]
        sub             w7, w3, w5, lsr #1          // i10
        add             w3, w7, w5
        eor             w3, w3, #0x8000             // i00
        sub             w8, w4, w6, lsr #1          // i11
        add             w4, w8, w6
        eor             w4, w4, #0x8000             // i01
        and             w4, w4, #0xffff
        and             w8, w8, #0xffff
        sub             w5, w3, w4, lsr #1          // r0[1]
        add             w3, w5, w4
        eor             w3, w3, #0x8000             // r0[0]
        sub             w6, w7, w8, lsr #1          // r1[1]
        add             w7, w6, w8
        eor             w7, w7, #0x8000             // r1[0]
    .endif
        strh            w3, [x0]
        strh            w5, [x0, #2]
        strh            w7, [x1]
        strh            w6, [x1, #2]
        add             x0, x0, #4
        add             x1, x1, #4
        sub             w2, w2, #2
        cmp             w2, #2
        b.ge            4b
5:
        tbz             w2, #0, 6f
        ldrh            w3, [x0]
    .if \mode == 14
        ldrsh           w5, [x1]
        sub             w7, w3, w5, asr #1
        add             w3, w7, w5
    .else
        ldrh            w5, [x1]
        sub             w7, w3, w5, lsr #1
        add             w3, w7, w5
        eor             w3, w3, #0x8000
    .endif
        strh            w3, [x0]
        strh            w7, [x1]
6:
        ret
endfunc
.endm

wav_decode_p1 14
wav_decode_p1 16

/* void ff_pxr24_half_neon(uint8_t *dst, const uint8_t *hi, const uint8_t *lo, ptrdiff_t width);
 * x0: dst, x1: hi, x2: lo, x3: width
 */
function ff_pxr24_half_neon, export=1
        movi            v0.16b, #0                  // zero
        movi            v7.8h,  #0                  // running carry
        cmp             x3, #32
        b.lt            10f
1:
        // 32 pixels per iter: 4 parallel 8x uint16 Hillis-Steele prefix sums + single 2c carry!
        ldp             q1,  q2,  [x2], #32         // lo[0..31]
        ldp             q16, q17, [x1], #32         // hi[0..31]
        zip1            v3.16b,  v1.16b, v16.16b    // diff[0..7]
        zip2            v4.16b,  v1.16b, v16.16b    // diff[8..15]
        zip1            v18.16b, v2.16b, v17.16b    // diff[16..23]
        zip2            v19.16b, v2.16b, v17.16b    // diff[24..31]

        ext             v5.16b,  v0.16b, v3.16b,  #14
        ext             v6.16b,  v0.16b, v4.16b,  #14
        ext             v20.16b, v0.16b, v18.16b, #14
        ext             v21.16b, v0.16b, v19.16b, #14
        add             v3.8h,   v3.8h,  v5.8h
        add             v4.8h,   v4.8h,  v6.8h
        add             v18.8h,  v18.8h, v20.8h
        add             v19.8h,  v19.8h, v21.8h

        ext             v5.16b,  v0.16b, v3.16b,  #12
        ext             v6.16b,  v0.16b, v4.16b,  #12
        ext             v20.16b, v0.16b, v18.16b, #12
        ext             v21.16b, v0.16b, v19.16b, #12
        add             v3.8h,   v3.8h,  v5.8h
        add             v4.8h,   v4.8h,  v6.8h
        add             v18.8h,  v18.8h, v20.8h
        add             v19.8h,  v19.8h, v21.8h

        ext             v5.16b,  v0.16b, v3.16b,  #8
        ext             v6.16b,  v0.16b, v4.16b,  #8
        ext             v20.16b, v0.16b, v18.16b, #8
        ext             v21.16b, v0.16b, v19.16b, #8
        add             v3.8h,   v3.8h,  v5.8h
        add             v4.8h,   v4.8h,  v6.8h
        add             v18.8h,  v18.8h, v20.8h
        add             v19.8h,  v19.8h, v21.8h

        dup             v5.8h,   v3.h[7]            // s0
        dup             v6.8h,   v4.h[7]            // s1
        dup             v20.8h,  v18.h[7]           // s2
        dup             v21.8h,  v19.h[7]           // s3
        add             v6.8h,   v5.8h,  v6.8h      // s01
        add             v22.8h,  v20.8h, v21.8h     // s23
        add             v4.8h,   v4.8h,  v5.8h      // p1 + s0
        add             v19.8h,  v19.8h, v20.8h     // p3 + s2
        add             v18.8h,  v18.8h, v6.8h      // p2 + s01
        add             v19.8h,  v19.8h, v6.8h      // p3 + s2 + s01
        add             v22.8h,  v6.8h,  v22.8h     // total = s01 + s23

        add             v3.8h,   v3.8h,  v7.8h
        add             v4.8h,   v4.8h,  v7.8h
        add             v18.8h,  v18.8h, v7.8h
        add             v19.8h,  v19.8h, v7.8h
        add             v7.8h,   v7.8h,  v22.8h     // single 2c loop-carried op!
        stp             q3,  q4,  [x0], #32
        stp             q18, q19, [x0], #32
        sub             x3, x3, #32
        cmp             x3, #32
        b.ge            1b
10:
        cmp             x3, #16
        b.lt            2f
        ldr             q1, [x2], #16
        ldr             q2, [x1], #16
        zip1            v3.16b, v1.16b, v2.16b
        zip2            v4.16b, v1.16b, v2.16b
        ext             v5.16b, v0.16b, v3.16b, #14
        ext             v6.16b, v0.16b, v4.16b, #14
        add             v3.8h, v3.8h, v5.8h
        add             v4.8h, v4.8h, v6.8h
        ext             v5.16b, v0.16b, v3.16b, #12
        ext             v6.16b, v0.16b, v4.16b, #12
        add             v3.8h, v3.8h, v5.8h
        add             v4.8h, v4.8h, v6.8h
        ext             v5.16b, v0.16b, v3.16b, #8
        ext             v6.16b, v0.16b, v4.16b, #8
        add             v3.8h, v3.8h, v5.8h
        add             v4.8h, v4.8h, v6.8h
        dup             v5.8h, v3.h[7]
        dup             v6.8h, v4.h[7]
        add             v4.8h, v4.8h, v5.8h
        add             v6.8h, v6.8h, v5.8h
        add             v3.8h, v3.8h, v7.8h
        add             v4.8h, v4.8h, v7.8h
        add             v7.8h, v7.8h, v6.8h
        stp             q3, q4, [x0], #32
        sub             x3, x3, #16
2:
        cbz             x3, 4f
        umov            w4, v7.h[0]
3:
        ldrb            w5, [x1], #1
        ldrb            w6, [x2], #1
        orr             w5, w6, w5, lsl #8
        add             w4, w4, w5
        strh            w4, [x0], #2
        subs            x3, x3, #1
        b.ne            3b
4:
        ret
endfunc

/* Strictly non-FMA IEEE-754 single-precision 1D DWA IDCT on 4 parallel lanes.
 * coef[0..3] = [a, b, c, d] in v0.4s; coef[4..6] = [e, f, g, _] in v1.4s.
 * Clobbers v2..v7.
 */
.macro dwa_idct_1d_4s r0, r1, r2, r3, r4, r5, r6, r7
        // alpha[0..3], theta[1..2]
        fmul            v2.4s, \r2\().4s, v0.s[2]   // c * r2
        fmul            v3.4s, \r2\().4s, v1.s[1]   // f * r2
        fmul            v4.4s, \r6\().4s, v0.s[2]   // c * r6
        fmul            v5.4s, \r6\().4s, v1.s[1]   // f * r6
        fadd            \r2\().4s, v2.4s, v5.4s     // theta1 = alpha0 + alpha3
        fsub            \r6\().4s, v3.4s, v4.4s     // theta2 = alpha1 - alpha2

        // theta[0,3], gamma[0..3]
        fadd            v2.4s, \r0\().4s, \r4\().4s
        fsub            v3.4s, \r0\().4s, \r4\().4s
        fmul            v2.4s, v2.4s, v0.s[0]       // theta0 = a * (r0 + r4)
        fmul            v3.4s, v3.4s, v0.s[0]       // theta3 = a * (r0 - r4)
        fadd            \r0\().4s, v2.4s, \r2\().4s // gamma0
        fsub            \r4\().4s, v2.4s, \r2\().4s // gamma3
        fadd            \r2\().4s, v3.4s, \r6\().4s // gamma1
        fsub            \r6\().4s, v3.4s, \r6\().4s // gamma2

        // beta[0..3] in strict left-to-right non-FMA evaluation order:
        // Term 1: * r1
        fmul            v2.4s, \r1\().4s, v0.s[1]   // b * r1
        fmul            v3.4s, \r1\().4s, v0.s[3]   // d * r1
        fmul            v4.4s, \r1\().4s, v1.s[0]   // e * r1
        fmul            v5.4s, \r1\().4s, v1.s[2]   // g * r1

        // Term 2: * r3
        fmul            v6.4s, \r3\().4s, v0.s[3]   // d * r3
        fmul            v7.4s, \r3\().4s, v1.s[2]   // g * r3
        fadd            v2.4s, v2.4s, v6.4s
        fsub            v3.4s, v3.4s, v7.4s
        fmul            v6.4s, \r3\().4s, v0.s[1]   // b * r3
        fmul            v7.4s, \r3\().4s, v1.s[0]   // e * r3
        fsub            v4.4s, v4.4s, v6.4s
        fsub            v5.4s, v5.4s, v7.4s

        // Term 3: * r5
        fmul            v6.4s, \r5\().4s, v1.s[0]   // e * r5
        fmul            v7.4s, \r5\().4s, v0.s[1]   // b * r5
        fadd            v2.4s, v2.4s, v6.4s
        fsub            v3.4s, v3.4s, v7.4s
        fmul            v6.4s, \r5\().4s, v1.s[2]   // g * r5
        fmul            v7.4s, \r5\().4s, v0.s[3]   // d * r5
        fadd            v4.4s, v4.4s, v6.4s
        fadd            v5.4s, v5.4s, v7.4s

        // Term 4: * r7
        fmul            v6.4s, \r7\().4s, v1.s[2]   // g * r7
        fmul            v7.4s, \r7\().4s, v1.s[0]   // e * r7
        fadd            v2.4s, v2.4s, v6.4s         // beta0
        fsub            v3.4s, v3.4s, v7.4s         // beta1
        fmul            v6.4s, \r7\().4s, v0.s[3]   // d * r7
        fmul            v7.4s, \r7\().4s, v0.s[1]   // b * r7
        fadd            v4.4s, v4.4s, v6.4s         // beta2
        fsub            v5.4s, v5.4s, v7.4s         // beta3

        // Final butterfly: r0=g0, r2=g1, r6=g2, r4=g3
        fsub            \r7\().4s, \r0\().4s, v2.4s // out7 = g0 - beta0
        fadd            \r0\().4s, \r0\().4s, v2.4s // out0 = g0 + beta0
        fadd            \r1\().4s, \r2\().4s, v3.4s // out1 = g1 + beta1
        fsub            v6.4s,     \r2\().4s, v3.4s // out6 = g1 - beta1
        fadd            \r2\().4s, \r6\().4s, v4.4s // out2 = g2 + beta2
        fsub            \r5\().4s, \r6\().4s, v4.4s // out5 = g2 - beta2
        mov             \r6\().16b, v6.16b          // out6
        fadd            \r3\().4s, \r4\().4s, v5.4s // out3 = g3 + beta3
        fsub            \r4\().4s, \r4\().4s, v5.4s // out4 = g3 - beta3
.endm

.macro transpose_4x4s_inplace a0, a1, a2, a3, t0, t1, t2, t3
        trn1            \t0\().4s, \a0\().4s, \a1\().4s
        trn2            \t1\().4s, \a0\().4s, \a1\().4s
        trn1            \t2\().4s, \a2\().4s, \a3\().4s
        trn2            \t3\().4s, \a2\().4s, \a3\().4s
        trn1            \a0\().2d, \t0\().2d, \t2\().2d
        trn1            \a1\().2d, \t1\().2d, \t3\().2d
        trn2            \a2\().2d, \t0\().2d, \t2\().2d
        trn2            \a3\().2d, \t1\().2d, \t3\().2d
.endm

.macro transpose_8x8s
        // Top-left 4x4 (v16..v19) in-place
        transpose_4x4s_inplace v16, v17, v18, v19, v2, v3, v4, v5
        // Bottom-right 4x4 (v28..v31) in-place
        transpose_4x4s_inplace v28, v29, v30, v31, v2, v3, v4, v5
        // Swap-transpose top-right (v24..v27) <-> bottom-left (v20..v23)
        trn1            v2.4s,  v24.4s, v25.4s
        trn2            v3.4s,  v24.4s, v25.4s
        trn1            v4.4s,  v26.4s, v27.4s
        trn2            v5.4s,  v26.4s, v27.4s

        trn1            v24.4s, v20.4s, v21.4s
        trn2            v25.4s, v20.4s, v21.4s
        trn1            v26.4s, v22.4s, v23.4s
        trn2            v27.4s, v22.4s, v23.4s

        trn1            v20.2d, v2.2d,  v4.2d
        trn1            v21.2d, v3.2d,  v5.2d
        trn2            v22.2d, v2.2d,  v4.2d
        trn2            v23.2d, v3.2d,  v5.2d

        trn1            v2.2d,  v24.2d, v26.2d
        trn1            v3.2d,  v25.2d, v27.2d
        trn2            v26.2d, v24.2d, v26.2d
        trn2            v27.2d, v25.2d, v27.2d
        mov             v24.16b, v2.16b
        mov             v25.16b, v3.16b
.endm

/* void ff_dwa_idct_8x8_neon(float *block, const float coef[7]);
 * x0: block (64 floats), x1: coef (7 floats)
 * Zero callee-saved registers, zero stack frame!
 */
function ff_dwa_idct_8x8_neon, export=1
        ldr             q0, [x1]                    // coef[0..3] = [a, b, c, d]
        ldr             d1, [x1, #16]               // coef[4..5] = [e, f]
        ldr             s2, [x1, #24]               // coef[6]    = g
        ins             v1.s[2], v2.s[0]

        // Load 8x8 block: v16..v23 = cols 0..3, v24..v31 = cols 4..7
        ldp             q16, q24, [x0, #0*32]
        ldp             q17, q25, [x0, #1*32]
        ldp             q18, q26, [x0, #2*32]
        ldp             q19, q27, [x0, #3*32]
        ldp             q20, q28, [x0, #4*32]
        ldp             q21, q29, [x0, #5*32]
        ldp             q22, q30, [x0, #6*32]
        ldp             q23, q31, [x0, #7*32]

        // Pass 1: columns
        dwa_idct_1d_4s  v16, v17, v18, v19, v20, v21, v22, v23
        dwa_idct_1d_4s  v24, v25, v26, v27, v28, v29, v30, v31
        transpose_8x8s

        // Pass 2: rows
        dwa_idct_1d_4s  v16, v17, v18, v19, v20, v21, v22, v23
        dwa_idct_1d_4s  v24, v25, v26, v27, v28, v29, v30, v31
        transpose_8x8s

        stp             q16, q24, [x0, #0*32]
        stp             q17, q25, [x0, #1*32]
        stp             q18, q26, [x0, #2*32]
        stp             q19, q27, [x0, #3*32]
        stp             q20, q28, [x0, #4*32]
        stp             q21, q29, [x0, #5*32]
        stp             q22, q30, [x0, #6*32]
        stp             q23, q31, [x0, #7*32]
        ret
endfunc
