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
        cbnz            w1, 2f
        cmp             w4, #32
        b.lt            2f

        // Fast path: 12-bit byte-aligned, 32 codes per 48 bytes via ld3 + st2
        mov             w8, #0x0fff
        dup             v16.8h, w8              // 0x0FFF mask
        mov             w8, #0xfffe
        dup             v17.8h, w8              // ~1 mask
        dup             v18.8h, w5              // clear_code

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

// void ff_gif_composite_trans_inplace_neon(uint32_t *dst, const uint8_t *idx,
//                                          const uint32_t *pal, const uint8_t *pal_planar,
//                                          int width, int trans_idx)
// Note: x3=pal_planar (unused on NEON), w4=width, w5=trans_idx
function ff_gif_composite_trans_inplace_neon, export=1
        mov             w3, w4
        mov             w4, w5
        cmp             w3, #16
        b.lt            4f
        dup             v2.16b, w4

1:
        ldr             q0, [x1]
        cmeq            v1.16b, v0.16b, v2.16b
        uminv           b3, v1.16b
        fmov            w5, s3
        cmp             w5, #0xff
        b.eq            3f                      // All 16 transparent -> skip 64B!

        umaxv           b3, v1.16b
        fmov            w5, s3
        cbz             w5, 2f                  // All 16 opaque -> branchless LUT!

        // Mixed 16 pixels
        mov             w6, #0
10:
        ldrb            w7, [x1, w6, uxtw]
        cmp             w7, w4
        b.eq            11f
        ldr             w8, [x2, w7, uxtw #2]
        str             w8, [x0, w6, uxtw #2]
11:
        add             w6, w6, #1
        cmp             w6, #16
        b.lt            10b
        b               3f

2:
        // All 16 opaque: 4x unrolled scalar LUT
        mov             x12, x1
        mov             x13, x0
        mov             w6, #4
22:
        ldrb            w7,  [x12], #1
        ldrb            w8,  [x12], #1
        ldrb            w9,  [x12], #1
        ldrb            w10, [x12], #1
        ldr             w7,  [x2, w7, uxtw #2]
        ldr             w8,  [x2, w8, uxtw #2]
        ldr             w9,  [x2, w9, uxtw #2]
        ldr             w10, [x2, w10, uxtw #2]
        stp             w7, w8, [x13], #8
        stp             w9, w10, [x13], #8
        subs            w6, w6, #1
        b.gt            22b

3:
        add             x1, x1, #16
        add             x0, x0, #64
        sub             w3, w3, #16
        cmp             w3, #16
        b.ge            1b

4:
        cmp             w3, #0
        b.le            5f
40:
        ldrb            w7, [x1], #1
        cmp             w7, w4
        b.eq            41f
        ldr             w8, [x2, w7, uxtw #2]
        str             w8, [x0]
41:
        add             x0, x0, #4
        subs            w3, w3, #1
        b.gt            40b
5:
        ret
endfunc

// void ff_gif_composite_trans_oop_neon(uint32_t *dst, const uint32_t *src_prev,
//                                      const uint8_t *idx, const uint32_t *pal,
//                                      const uint8_t *pal_planar, int width,
//                                      int trans_idx)
// Note: x4=pal_planar (unused on NEON), w5=width, w6=trans_idx
function ff_gif_composite_trans_oop_neon, export=1
        mov             w4, w5
        mov             w5, w6
        cmp             w4, #16
        b.lt            4f
        dup             v2.16b, w5

1:
        ldr             q0, [x2]
        cmeq            v1.16b, v0.16b, v2.16b
        umaxv           b3, v1.16b
        fmov            w6, s3
        cbz             w6, 2f                  // All 16 opaque -> zero src_prev reads!

        // Copy 64B src_prev -> dst
        ldp             q4, q5, [x1]
        ldp             q6, q7, [x1, #32]
        stp             q4, q5, [x0]
        stp             q6, q7, [x0, #32]

        uminv           b3, v1.16b
        fmov            w6, s3
        cmp             w6, #0xff
        b.eq            3f                      // All 16 transparent -> done!

        // Mixed 16 pixels: patch opaque pixels over copied prev
        mov             w6, #0
10:
        ldrb            w7, [x2, w6, uxtw]
        cmp             w7, w5
        b.eq            11f
        ldr             w8, [x3, w7, uxtw #2]
        str             w8, [x0, w6, uxtw #2]
11:
        add             w6, w6, #1
        cmp             w6, #16
        b.lt            10b
        b               3f

2:
        mov             x12, x2
        mov             x13, x0
        mov             w6, #4
22:
        ldrb            w7,  [x12], #1
        ldrb            w8,  [x12], #1
        ldrb            w9,  [x12], #1
        ldrb            w10, [x12], #1
        ldr             w7,  [x3, w7, uxtw #2]
        ldr             w8,  [x3, w8, uxtw #2]
        ldr             w9,  [x3, w9, uxtw #2]
        ldr             w10, [x3, w10, uxtw #2]
        stp             w7, w8, [x13], #8
        stp             w9, w10, [x13], #8
        subs            w6, w6, #1
        b.gt            22b

3:
        add             x2, x2, #16
        add             x1, x1, #64
        add             x0, x0, #64
        sub             w4, w4, #16
        cmp             w4, #16
        b.ge            1b

4:
        cmp             w4, #0
        b.le            5f
40:
        ldrb            w7, [x2], #1
        ldr             w8, [x1], #4
        cmp             w7, w5
        b.eq            41f
        ldr             w8, [x3, w7, uxtw #2]
41:
        str             w8, [x0], #4
        subs            w4, w4, #1
        b.gt            40b
5:
        ret
endfunc

// void ff_gif_fill_u32_neon(uint32_t *dst, uint32_t color, int count)
function ff_gif_fill_u32_neon, export=1
        dup             v0.4s, w1
        cmp             w2, #16
        b.lt            2f
1:
        stp             q0, q0, [x0], #32
        stp             q0, q0, [x0], #32
        sub             w2, w2, #16
        cmp             w2, #16
        b.ge            1b
2:
        cmp             w2, #0
        b.le            3f
20:
        str             w1, [x0], #4
        subs            w2, w2, #1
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
