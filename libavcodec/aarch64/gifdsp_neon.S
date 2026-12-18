/*
 * GIF decoder AArch64 NEON SIMD optimizations
 * Copyright (c) 2026 Deckard Player / Tim Soret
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

// int ff_gif_unpack_lzw_codes_neon(const uint8_t *src, int bitpos,
//                                  int code_bits, uint16_t *dst,
//                                  int count, int clear_code)
// Uses only caller-saved registers (v0..v7, v16..v23, x0..x15).
function ff_gif_unpack_lzw_codes_neon, export=1
        lsr             w6, w1, #3
        add             x0, x0, w6, uxtw
        and             w1, w1, #7              // bit_off in 0..7
        mov             w7, #0                  // done = 0

        cmp             w2, #12
        b.ne            2f
        cmp             w4, #32
        b.lt            2f

        mov             w8, #0x0fff
        dup             v16.8h, w8              // 0x0FFF mask
        mov             w8, #0xfffe
        dup             v17.8h, w8              // ~1 mask
        dup             v18.8h, w5              // clear_code
        cbnz            w1, 10f

        // Fast path A: 12-bit byte-aligned, 32 codes per 48 bytes via ld3 + st2
1:
        ld3             {v0.16b, v1.16b, v2.16b}, [x0], #48

        // Low 16 codes (8 even in v3, 8 odd in v4)
        uxtl            v3.8h, v0.8b
        uxtl            v4.8h, v1.8b
        uxtl            v5.8h, v2.8b
        shl             v6.8h, v4.8h, #8
        orr             v3.16b, v3.16b, v6.16b
        and             v3.16b, v3.16b, v16.16b
        ushr            v4.8h, v4.8h, #4
        sli             v4.8h, v5.8h, #4

        // High 16 codes (8 even in v5, 8 odd in v6)
        uxtl2           v5.8h, v0.16b
        uxtl2           v6.8h, v1.16b
        uxtl2           v7.8h, v2.16b
        shl             v19.8h, v6.8h, #8
        orr             v5.16b, v5.16b, v19.16b
        and             v5.16b, v5.16b, v16.16b
        ushr            v6.8h, v6.8h, #4
        sli             v6.8h, v7.8h, #4

        // Check all 32 codes for (code & ~1) == clear_code
        and             v19.16b, v3.16b, v17.16b
        and             v20.16b, v4.16b, v17.16b
        and             v21.16b, v5.16b, v17.16b
        and             v22.16b, v6.16b, v17.16b
        cmeq            v19.8h, v19.8h, v18.8h
        cmeq            v20.8h, v20.8h, v18.8h
        cmeq            v21.8h, v21.8h, v18.8h
        cmeq            v22.8h, v22.8h, v18.8h
        orr             v19.16b, v19.16b, v20.16b
        orr             v21.16b, v21.16b, v22.16b
        orr             v19.16b, v19.16b, v21.16b
        umaxv           h19, v19.8h
        fmov            w8, s19
        cbnz            w8, 4f                  // control code found -> rewind 48B and scalar scan

        st2             {v3.8h, v4.8h}, [x3], #32
        st2             {v5.8h, v6.8h}, [x3], #32
        add             w7, w7, #32
        sub             w4, w4, #32
        cmp             w4, #32
        b.ge            1b
        b               2f

        // Fast path B: 12-bit ANY non-zero bit offset (1..7), 32 codes per 48 bytes
10:
        neg             w8, w1
        dup             v23.16b, w8             // -bit_off (logical right shift)
        mov             w9, #8
        sub             w9, w9, w1
        dup             v24.16b, w9             // 8 - bit_off (logical left shift)
11:
        ld3             {v0.16b, v1.16b, v2.16b}, [x0], #48
        ldrb            w8, [x0]                // byte 48 (caller guarantees >=64B pad)
        dup             v7.16b, w8
        ext             v7.16b, v0.16b, v7.16b, #1

        ushl            v3.16b, v0.16b, v23.16b
        ushl            v4.16b, v1.16b, v24.16b
        orr             v0.16b, v3.16b, v4.16b
        ushl            v3.16b, v1.16b, v23.16b
        ushl            v4.16b, v2.16b, v24.16b
        orr             v1.16b, v3.16b, v4.16b
        ushl            v3.16b, v2.16b, v23.16b
        ushl            v4.16b, v7.16b, v24.16b
        orr             v2.16b, v3.16b, v4.16b

        uxtl            v3.8h, v0.8b
        uxtl            v4.8h, v1.8b
        uxtl            v5.8h, v2.8b
        shl             v6.8h, v4.8h, #8
        orr             v3.16b, v3.16b, v6.16b
        and             v3.16b, v3.16b, v16.16b
        ushr            v4.8h, v4.8h, #4
        sli             v4.8h, v5.8h, #4

        uxtl2           v5.8h, v0.16b
        uxtl2           v6.8h, v1.16b
        uxtl2           v7.8h, v2.16b
        shl             v19.8h, v6.8h, #8
        orr             v5.16b, v5.16b, v19.16b
        and             v5.16b, v5.16b, v16.16b
        ushr            v6.8h, v6.8h, #4
        sli             v6.8h, v7.8h, #4

        and             v19.16b, v3.16b, v17.16b
        and             v20.16b, v4.16b, v17.16b
        and             v21.16b, v5.16b, v17.16b
        and             v22.16b, v6.16b, v17.16b
        cmeq            v19.8h, v19.8h, v18.8h
        cmeq            v20.8h, v20.8h, v18.8h
        cmeq            v21.8h, v21.8h, v18.8h
        cmeq            v22.8h, v22.8h, v18.8h
        orr             v19.16b, v19.16b, v20.16b
        orr             v21.16b, v21.16b, v22.16b
        orr             v19.16b, v19.16b, v21.16b
        umaxv           h19, v19.8h
        fmov            w8, s19
        cbnz            w8, 4f

        st2             {v3.8h, v4.8h}, [x3], #32
        st2             {v5.8h, v6.8h}, [x3], #32
        add             w7, w7, #32
        sub             w4, w4, #32
        cmp             w4, #32
        b.ge            11b
        b               2f

4:
        sub             x0, x0, #48

2:
        // Scalar 64-bit path for remainder, non-12-bit, non-aligned, or control code hit
        cmp             w4, #0
        b.le            3f
        mov             w8, #1
        lsl             w8, w8, w2
        sub             w8, w8, #1              // mask = (1 << code_bits) - 1

20:
        lsr             w9, w1, #3
        ldr             x10, [x0, w9, uxtw]
        and             w11, w1, #7
        lsr             x10, x10, x11
        and             w10, w10, w8
        bic             w11, w10, #1
        cmp             w11, w5
        b.eq            3f
        strh            w10, [x3], #2
        add             w1, w1, w2
        add             w7, w7, #1
        subs            w4, w4, #1
        b.gt            20b

3:
        mov             w0, w7
        ret
endfunc

// void ff_gif_expand_pal64_neon(uint32_t *dst, const uint8_t *idx,
//                               const uint8_t *pal_planar, int width)
// Zero-gather <= 64-color expansion: 3x tbl + 1x st4 = 5 ops per 16 RGBA pixels!
function ff_gif_expand_pal64_neon, export=1
        cmp             w3, #16
        b.lt            2f

        ld1             {v16.16b-v19.16b}, [x2]
        add             x4, x2, #256
        ld1             {v20.16b-v23.16b}, [x4]
        add             x4, x2, #512
        ld1             {v24.16b-v27.16b}, [x4]
        movi            v3.16b, #0xff

1:
        ldr             q4, [x1], #16
        tbl             v0.16b, {v16.16b-v19.16b}, v4.16b
        tbl             v1.16b, {v20.16b-v23.16b}, v4.16b
        tbl             v2.16b, {v24.16b-v27.16b}, v4.16b
        st4             {v0.16b, v1.16b, v2.16b, v3.16b}, [x0], #64
        sub             w3, w3, #16
        cmp             w3, #16
        b.ge            1b

2:
        cmp             w3, #0
        b.le            3f
        add             x4, x2, #256
        add             x5, x2, #512
        mov             w9, #0xff000000
20:
        ldrb            w6, [x1], #1
        ldrb            w7, [x2, x6]
        ldrb            w8, [x4, x6]
        ldrb            w10, [x5, x6]
        orr             w7, w7, w9
        orr             w7, w7, w8, lsl #8
        orr             w7, w7, w10, lsl #16
        str             w7, [x0], #4
        subs            w3, w3, #1
        b.gt            20b
3:
        ret
endfunc

// void ff_gif_composite_trans_pal16_inplace_neon(uint32_t *dst, const uint8_t *idx,
//                                                const uint8_t *pal_planar, int width,
//                                                int trans_idx)
// Zero-gather <= 16-color transparent composite: 3x tbl + cmeq + ld4 + 4x bit + st4
// Pure vector (zero uminv/fmov cross-domain stalls, caller-saved registers only).
function ff_gif_composite_trans_pal16_inplace_neon, export=1
        cmp             w3, #16
        b.lt            2f

        ldr             q16, [x2]
        add             x5, x2, #256
        ldr             q17, [x5]
        add             x5, x2, #512
        ldr             q18, [x5]
        movi            v19.16b, #0xff
        dup             v20.16b, w4

1:
        ldr             q21, [x1], #16
        cmeq            v22.16b, v21.16b, v20.16b
        tbl             v4.16b, {v16.16b}, v21.16b
        tbl             v5.16b, {v17.16b}, v21.16b
        tbl             v6.16b, {v18.16b}, v21.16b
        mov             v7.16b, v19.16b
        ld4             {v0.16b, v1.16b, v2.16b, v3.16b}, [x0]
        bit             v4.16b, v0.16b, v22.16b
        bit             v5.16b, v1.16b, v22.16b
        bit             v6.16b, v2.16b, v22.16b
        bit             v7.16b, v3.16b, v22.16b
        st4             {v4.16b, v5.16b, v6.16b, v7.16b}, [x0], #64
        sub             w3, w3, #16
        cmp             w3, #16
        b.ge            1b

2:
        cmp             w3, #0
        b.le            3f
        add             x5, x2, #256
        add             x6, x2, #512
        mov             w9, #0xff000000
20:
        ldrb            w7, [x1], #1
        cmp             w7, w4
        b.eq            21f
        ldrb            w8,  [x2, x7]
        ldrb            w10, [x5, x7]
        ldrb            w11, [x6, x7]
        orr             w8, w8, w9
        orr             w8, w8, w10, lsl #8
        orr             w8, w8, w11, lsl #16
        str             w8, [x0]
21:
        add             x0, x0, #4
        subs            w3, w3, #1
        b.gt            20b
3:
        ret
endfunc

// void ff_gif_read_palette_neon(uint32_t *pal, uint8_t *pal_planar,
//                               const uint8_t *src, int count)
function ff_gif_read_palette_neon, export=1
        add             x4, x1, #256
        add             x5, x1, #512
        cmp             w3, #16
        b.lt            2f
        movi            v7.16b, #0xff
1:
        ld3             {v0.16b, v1.16b, v2.16b}, [x2], #48
        str             q2, [x1], #16           // B
        str             q1, [x4], #16           // G
        str             q0, [x5], #16           // R
        mov             v4.16b, v2.16b          // B
        mov             v5.16b, v1.16b          // G
        mov             v6.16b, v0.16b          // R
        st4             {v4.16b, v5.16b, v6.16b, v7.16b}, [x0], #64
        sub             w3, w3, #16
        cmp             w3, #16
        b.ge            1b
2:
        cmp             w3, #0
        b.le            3f
        mov             w9, #0xff000000
20:
        ldrb            w6, [x2], #1            // R
        ldrb            w7, [x2], #1            // G
        ldrb            w8, [x2], #1            // B
        strb            w8, [x1], #1
        strb            w7, [x4], #1
        strb            w6, [x5], #1
        orr             w8, w8, w9
        orr             w8, w8, w7, lsl #8
        orr             w8, w8, w6, lsl #16
        str             w8, [x0], #4
        subs            w3, w3, #1
        b.gt            20b
3:
        ret
endfunc

// void ff_gif_expand_pal256_neon(uint32_t *dst, const uint8_t *idx,
//                                const uint32_t *pal, const uint8_t *pal_planar,
//                                int width, int all_opaque_alpha)
// Apple Silicon / AArch64 Firestorm-tuned 8-pixel/iter LUT expansion:
// 1x 64-bit index load + 8 independent ubfx (6 ALU pipes) + 8 scaled [pal, idx, lsl #2]
// loads (3 load pipes) + 4x stp w,w stores (zero shift/OR combine dependency chain).
function ff_gif_expand_pal256_neon, export=1
        cmp             w4, #8
        b.lt            52f
51:
        ldr             x6,  [x1], #8
        and             x7,  x6, #0xff
        ubfx            x8,  x6, #8,  #8
        ubfx            x9,  x6, #16, #8
        ubfx            x10, x6, #24, #8
        ubfx            x11, x6, #32, #8
        ubfx            x12, x6, #40, #8
        ubfx            x13, x6, #48, #8
        lsr             x14, x6, #56
        ldr             w7,  [x2, x7,  lsl #2]
        ldr             w8,  [x2, x8,  lsl #2]
        ldr             w9,  [x2, x9,  lsl #2]
        ldr             w10, [x2, x10, lsl #2]
        stp             w7,  w8,  [x0, #0]
        stp             w9,  w10, [x0, #8]
        ldr             w11, [x2, x11, lsl #2]
        ldr             w12, [x2, x12, lsl #2]
        ldr             w13, [x2, x13, lsl #2]
        ldr             w14, [x2, x14, lsl #2]
        stp             w11, w12, [x0, #16]
        stp             w13, w14, [x0, #24]
        add             x0,  x0, #32
        sub             w4,  w4, #8
        cmp             w4,  #8
        b.ge            51b
52:
        cmp             w4, #0
        b.le            54f
53:
        ldrb            w6, [x1], #1
        ldr             w6, [x2, x6, lsl #2]
        str             w6, [x0], #4
        subs            w4, w4, #1
        b.gt            53b
54:
        ret
endfunc

// Helper macro: emit 8 all-opaque pixels from packed 64-bit idx reg \ireq into [x0]
.macro GIF_EMIT8_OPAQUE ireg, palreg
        and             x8,  \ireg, #0xff
        ubfx            x9,  \ireg, #8,  #8
        ubfx            x10, \ireg, #16, #8
        ubfx            x11, \ireg, #24, #8
        ubfx            x12, \ireg, #32, #8
        ubfx            x13, \ireg, #40, #8
        ubfx            x14, \ireg, #48, #8
        lsr             x17, \ireg, #56
        ldr             w8,  [\palreg, x8,  lsl #2]
        ldr             w9,  [\palreg, x9,  lsl #2]
        ldr             w10, [\palreg, x10, lsl #2]
        ldr             w11, [\palreg, x11, lsl #2]
        stp             w8,  w9,  [x0, #0]
        stp             w10, w11, [x0, #8]
        ldr             w12, [\palreg, x12, lsl #2]
        ldr             w13, [\palreg, x13, lsl #2]
        ldr             w14, [\palreg, x14, lsl #2]
        ldr             w17, [\palreg, x17, lsl #2]
        stp             w12, w13, [x0, #16]
        stp             w14, w17, [x0, #24]
        add             x0,  x0, #32
.endm

// void ff_gif_composite_trans_inplace_neon(uint32_t *dst, const uint8_t *idx,
//                                          const uint32_t *pal, const uint8_t *pal_planar,
//                                          int width, int trans_idx)
// 16-pixel pure-GPR ldp+cmp+ccmp transparent run skip (zero NEON<->GPR domain
// crossing stalls on Apple Silicon) + 8-pixel SWAR all-opaque stp w,w fast path.
function ff_gif_composite_trans_inplace_neon, export=1
        cmp             w4, #16
        b.lt            20f

        mov             x15, #0x0101
        movk            x15, #0x0101, lsl #16
        movk            x15, #0x0101, lsl #32
        movk            x15, #0x0101, lsl #48           // 0x0101010101010101
        and             w5, w5, #0xff
        mul             x3, x5, x15                     // t64 = 8x trans_idx
        lsl             x16, x15, #7                    // 0x8080808080808080

1:
        ldp             x6, x7, [x1], #16
        cmp             x6, x3
        ccmp            x7, x3, #0, eq
        b.eq            9f                              // all 16 transparent -> skip 64B!

        // First 8 pixels (x6)
        cmp             x6, x3
        b.eq            4f
        eor             x8, x6, x3
        sub             x9, x8, x15
        bic             x9, x9, x8
        tst             x9, x16
        b.ne            2f
        GIF_EMIT8_OPAQUE x6, x2
        b               5f
2:
        mov             w10, #8
3:
        and             w8, w6, #0xff
        lsr             x6, x6, #8
        cmp             w8, w5
        b.eq            30f
        ldr             w9, [x2, x8, lsl #2]
        str             w9, [x0]
30:
        add             x0, x0, #4
        subs            w10, w10, #1
        b.gt            3b
        b               5f
4:
        add             x0, x0, #32

5:
        // Second 8 pixels (x7)
        cmp             x7, x3
        b.eq            8f
        eor             x8, x7, x3
        sub             x9, x8, x15
        bic             x9, x9, x8
        tst             x9, x16
        b.ne            6f
        GIF_EMIT8_OPAQUE x7, x2
        b               10f
6:
        mov             w10, #8
7:
        and             w8, w7, #0xff
        lsr             x7, x7, #8
        cmp             w8, w5
        b.eq            70f
        ldr             w9, [x2, x8, lsl #2]
        str             w9, [x0]
70:
        add             x0, x0, #4
        subs            w10, w10, #1
        b.gt            7b
        b               10f
8:
        add             x0, x0, #32
        b               10f
9:
        add             x0, x0, #64
10:
        sub             w4, w4, #16
        cmp             w4, #16
        b.ge            1b

20:
        cmp             w4, #0
        b.le            22f
21:
        ldrb            w8, [x1], #1
        cmp             w8, w5
        b.eq            210f
        ldr             w9, [x2, x8, lsl #2]
        str             w9, [x0]
210:
        add             x0, x0, #4
        subs            w4, w4, #1
        b.gt            21b
22:
        ret
endfunc

// Helper macro for OOP: emit 8 all-opaque pixels from \ireg into [x0] and advance x1
.macro GIF_EMIT8_OPAQUE_OOP ireg, palreg
        and             x9,  \ireg, #0xff
        ubfx            x10, \ireg, #8,  #8
        ubfx            x11, \ireg, #16, #8
        ubfx            x12, \ireg, #24, #8
        ldr             w9,  [\palreg, x9,  lsl #2]
        ldr             w10, [\palreg, x10, lsl #2]
        ldr             w11, [\palreg, x11, lsl #2]
        ldr             w12, [\palreg, x12, lsl #2]
        stp             w9,  w10, [x0, #0]
        stp             w11, w12, [x0, #8]
        ubfx            x9,  \ireg, #32, #8
        ubfx            x10, \ireg, #40, #8
        ubfx            x11, \ireg, #48, #8
        lsr             x12, \ireg, #56
        ldr             w9,  [\palreg, x9,  lsl #2]
        ldr             w10, [\palreg, x10, lsl #2]
        ldr             w11, [\palreg, x11, lsl #2]
        ldr             w12, [\palreg, x12, lsl #2]
        stp             w9,  w10, [x0, #16]
        stp             w11, w12, [x0, #24]
        add             x0,  x0, #32
        add             x1,  x1, #32
.endm

// void ff_gif_composite_trans_oop_neon(uint32_t *dst, const uint32_t *src_prev,
//                                      const uint8_t *idx, const uint32_t *pal,
//                                      const uint8_t *pal_planar, int width,
//                                      int trans_idx)
// 16-pixel pure-GPR ldp+cmp+ccmp transparent run detection + 64B NEON copy
// + 8-pixel SWAR all-opaque stp w,w fast path.
function ff_gif_composite_trans_oop_neon, export=1
        cmp             w5, #16
        b.lt            20f

        mov             x15, #0x0101
        movk            x15, #0x0101, lsl #16
        movk            x15, #0x0101, lsl #32
        movk            x15, #0x0101, lsl #48
        and             w6, w6, #0xff
        mul             x4, x6, x15                     // t64 = 8x trans_idx
        lsl             x16, x15, #7                    // 0x8080808080808080

1:
        ldp             x7, x8, [x2], #16
        cmp             x7, x4
        ccmp            x8, x4, #0, eq
        b.eq            9f                              // all 16 trans -> 64B NEON copy

        // First 8 pixels (x7)
        cmp             x7, x4
        b.eq            4f
        eor             x9,  x7, x4
        sub             x10, x9, x15
        bic             x10, x10, x9
        tst             x10, x16
        b.ne            2f
        GIF_EMIT8_OPAQUE_OOP x7, x3
        b               5f
2:
        mov             w11, #8
3:
        and             w9, w7, #0xff
        lsr             x7, x7, #8
        ldr             w12, [x1], #4
        cmp             w9, w6
        b.eq            30f
        ldr             w12, [x3, x9, lsl #2]
30:
        str             w12, [x0], #4
        subs            w11, w11, #1
        b.gt            3b
        b               5f
4:
        ldp             q0, q1, [x1], #32
        stp             q0, q1, [x0], #32

5:
        // Second 8 pixels (x8)
        cmp             x8, x4
        b.eq            8f
        eor             x9,  x8, x4
        sub             x10, x9, x15
        bic             x10, x10, x9
        tst             x10, x16
        b.ne            6f
        GIF_EMIT8_OPAQUE_OOP x8, x3
        b               10f
6:
        mov             w11, #8
7:
        and             w9, w8, #0xff
        lsr             x8, x8, #8
        ldr             w12, [x1], #4
        cmp             w9, w6
        b.eq            70f
        ldr             w12, [x3, x9, lsl #2]
70:
        str             w12, [x0], #4
        subs            w11, w11, #1
        b.gt            7b
        b               10f
8:
        ldp             q0, q1, [x1], #32
        stp             q0, q1, [x0], #32
        b               10f
9:
        ldp             q0, q1, [x1], #32
        ldp             q2, q3, [x1], #32
        stp             q0, q1, [x0], #32
        stp             q2, q3, [x0], #32
10:
        sub             w5, w5, #16
        cmp             w5, #16
        b.ge            1b

20:
        cmp             w5, #0
        b.le            22f
21:
        ldrb            w9, [x2], #1
        ldr             w12, [x1], #4
        cmp             w9, w6
        b.eq            210f
        ldr             w12, [x3, x9, lsl #2]
210:
        str             w12, [x0], #4
        subs            w5, w5, #1
        b.gt            21b
22:
        ret
endfunc

// void ff_gif_fill_u32_neon(uint32_t *dst, uint32_t color, int count)
// 128B/iter (32 pixels) fixed-offset stp q0,q0 to saturate dual store pipes
function ff_gif_fill_u32_neon, export=1
        cmp             w2, #0
        b.le            4f
        dup             v0.4s, w1
        cmp             w2, #32
        b.lt            15f
1:
        stp             q0, q0, [x0, #0]
        stp             q0, q0, [x0, #32]
        stp             q0, q0, [x0, #64]
        stp             q0, q0, [x0, #96]
        add             x0, x0, #128
        sub             w2, w2, #32
        cmp             w2, #32
        b.ge            1b
15:
        cmp             w2, #16
        b.lt            2f
        stp             q0, q0, [x0], #32
        stp             q0, q0, [x0], #32
        sub             w2, w2, #16
2:
        cmp             w2, #4
        b.lt            3f
20:
        str             q0, [x0], #16
        sub             w2, w2, #4
        cmp             w2, #4
        b.ge            20b
3:
        cmp             w2, #0
        b.le            4f
30:
        str             w1, [x0], #4
        subs            w2, w2, #1
        b.gt            30b
4:
        ret
endfunc
