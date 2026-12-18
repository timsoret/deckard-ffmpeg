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
// Zero-gather tiled 256-color NEON lookup via full 256B in-register LUT (v16..v31)
// with 4-way tbl/tbx per channel + st4 BGRA pack. Zero callee-saved regs used.
function ff_gif_expand_pal256_neon, export=1
        cbz             w5, 50f
        cbz             x3, 50f
        cmp             w4, #16
        b.lt            50f

        sub             sp, sp, #1024
        movi            v5.16b, #64
        movi            v6.16b, #128
        movi            v7.16b, #192
1:
        mov             w8, #512
        cmp             w4, w8
        csel            w8, w4, w8, lt
        bic             w8, w8, #15             // tile = min(width, 512) & ~15

        // Pass 1: B channel -> [sp .. sp + tile]
        mov             x9, x3
        ld1             {v16.16b-v19.16b}, [x9], #64
        ld1             {v20.16b-v23.16b}, [x9], #64
        ld1             {v24.16b-v27.16b}, [x9], #64
        ld1             {v28.16b-v31.16b}, [x9]
        mov             x11, x1
        mov             x12, sp
        mov             w10, w8
2:
        ldr             q0, [x11], #16
        sub             v1.16b, v0.16b, v5.16b
        sub             v2.16b, v0.16b, v6.16b
        sub             v3.16b, v0.16b, v7.16b
        tbl             v4.16b, {v16.16b-v19.16b}, v0.16b
        tbx             v4.16b, {v20.16b-v23.16b}, v1.16b
        tbx             v4.16b, {v24.16b-v27.16b}, v2.16b
        tbx             v4.16b, {v28.16b-v31.16b}, v3.16b
        str             q4, [x12], #16
        subs            w10, w10, #16
        b.gt            2b

        // Pass 2: G channel -> [sp + 512 .. sp + 512 + tile]
        add             x9, x3, #256
        ld1             {v16.16b-v19.16b}, [x9], #64
        ld1             {v20.16b-v23.16b}, [x9], #64
        ld1             {v24.16b-v27.16b}, [x9], #64
        ld1             {v28.16b-v31.16b}, [x9]
        mov             x11, x1
        add             x12, sp, #512
        mov             w10, w8
3:
        ldr             q0, [x11], #16
        sub             v1.16b, v0.16b, v5.16b
        sub             v2.16b, v0.16b, v6.16b
        sub             v3.16b, v0.16b, v7.16b
        tbl             v4.16b, {v16.16b-v19.16b}, v0.16b
        tbx             v4.16b, {v20.16b-v23.16b}, v1.16b
        tbx             v4.16b, {v24.16b-v27.16b}, v2.16b
        tbx             v4.16b, {v28.16b-v31.16b}, v3.16b
        str             q4, [x12], #16
        subs            w10, w10, #16
        b.gt            3b

        // Pass 3: R channel + fused st4 BGRA store
        add             x9, x3, #512
        ld1             {v16.16b-v19.16b}, [x9], #64
        ld1             {v20.16b-v23.16b}, [x9], #64
        ld1             {v24.16b-v27.16b}, [x9], #64
        ld1             {v28.16b-v31.16b}, [x9]
        mov             x11, x1
        mov             x12, sp
        add             x13, sp, #512
        mov             w10, w8
4:
        ldr             q0, [x11], #16
        sub             v1.16b, v0.16b, v5.16b
        sub             v2.16b, v0.16b, v6.16b
        sub             v3.16b, v0.16b, v7.16b
        tbl             v4.16b, {v16.16b-v19.16b}, v0.16b
        tbx             v4.16b, {v20.16b-v23.16b}, v1.16b
        tbx             v4.16b, {v24.16b-v27.16b}, v2.16b
        tbx             v4.16b, {v28.16b-v31.16b}, v3.16b
        ldr             q0, [x12], #16          // B
        ldr             q1, [x13], #16          // G
        mov             v2.16b, v4.16b          // R
        movi            v3.16b, #0xff           // A
        st4             {v0.16b, v1.16b, v2.16b, v3.16b}, [x0], #64
        subs            w10, w10, #16
        b.gt            4b

        add             x1, x1, w8, uxtw
        sub             w4, w4, w8
        cmp             w4, #16
        b.ge            1b

        add             sp, sp, #1024

50:
        // Fast 4x unrolled scalar fallback / tail via scaled [pal, idx, lsl #2]
        cmp             w4, #4
        b.lt            52f
51:
        ldrb            w6, [x1, #0]
        ldrb            w7, [x1, #1]
        ldrb            w8, [x1, #2]
        ldrb            w9, [x1, #3]
        add             x1, x1, #4
        ldr             w6, [x2, x6, lsl #2]
        ldr             w7, [x2, x7, lsl #2]
        ldr             w8, [x2, x8, lsl #2]
        ldr             w9, [x2, x9, lsl #2]
        stp             w6, w7, [x0], #8
        stp             w8, w9, [x0], #8
        sub             w4, w4, #4
        cmp             w4, #4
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

// void ff_gif_composite_trans_inplace_neon(uint32_t *dst, const uint8_t *idx,
//                                          const uint32_t *pal, const uint8_t *pal_planar,
//                                          int width, int trans_idx)
// 16-pixel NEON all-transparent skip + zero-gather <=64-color tbl/bit/st4 fast path
// + scaled [pal, idx, lsl #2] fallback for indices >= 64 or pal_planar == NULL.
function ff_gif_composite_trans_inplace_neon, export=1
        cmp             w4, #16
        b.lt            20f

        dup             v28.16b, w5             // trans_idx
        movi            v29.16b, #0xff          // opaque alpha
        cbz             x3, 10f

        ld1             {v16.16b-v19.16b}, [x3]
        add             x6, x3, #256
        ld1             {v20.16b-v23.16b}, [x6]
        add             x6, x3, #512
        ld1             {v24.16b-v27.16b}, [x6]

1:
        ldr             q0, [x1], #16
        cmeq            v30.16b, v0.16b, v28.16b
        uminv           b1, v30.16b
        fmov            w8, s1
        cbnz            w8, 4f                  // all 16 transparent -> skip dst touch!

        bic             v2.16b, v0.16b, v30.16b
        umaxv           b3, v2.16b
        fmov            w9, s3
        cmp             w9, #63
        b.gt            3f                      // some opaque idx >= 64 -> scalar 16

        // Zero-gather <=64-color NEON path
        tbl             v4.16b, {v16.16b-v19.16b}, v0.16b
        tbl             v5.16b, {v20.16b-v23.16b}, v0.16b
        tbl             v6.16b, {v24.16b-v27.16b}, v0.16b
        mov             v7.16b, v29.16b
        umaxv           b3, v30.16b
        fmov            w9, s3
        cbz             w9, 2f                  // all 16 opaque -> skip ld4 + bit!
        ld4             {v0.16b, v1.16b, v2.16b, v3.16b}, [x0]
        bit             v4.16b, v0.16b, v30.16b
        bit             v5.16b, v1.16b, v30.16b
        bit             v6.16b, v2.16b, v30.16b
        bit             v7.16b, v3.16b, v30.16b
2:
        st4             {v4.16b, v5.16b, v6.16b, v7.16b}, [x0], #64
        b               5f
3:
        sub             x10, x1, #16
        mov             w11, #16
30:
        ldrb            w8, [x10], #1
        cmp             w8, w5
        b.eq            31f
        ldr             w9, [x2, x8, lsl #2]
        str             w9, [x0]
31:
        add             x0, x0, #4
        subs            w11, w11, #1
        b.gt            30b
        b               5f
4:
        add             x0, x0, #64
5:
        sub             w4, w4, #16
        cmp             w4, #16
        b.ge            1b
        b               20f

10:
        // pal_planar == NULL: 16-pixel NEON all-transparent skip + scalar pal[]
        ldr             q0, [x1], #16
        cmeq            v30.16b, v0.16b, v28.16b
        uminv           b1, v30.16b
        fmov            w8, s1
        cbnz            w8, 12f
        sub             x10, x1, #16
        mov             w11, #16
11:
        ldrb            w8, [x10], #1
        cmp             w8, w5
        b.eq            110f
        ldr             w9, [x2, x8, lsl #2]
        str             w9, [x0]
110:
        add             x0, x0, #4
        subs            w11, w11, #1
        b.gt            11b
        b               13f
12:
        add             x0, x0, #64
13:
        sub             w4, w4, #16
        cmp             w4, #16
        b.ge            10b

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

// void ff_gif_composite_trans_oop_neon(uint32_t *dst, const uint32_t *src_prev,
//                                      const uint8_t *idx, const uint32_t *pal,
//                                      const uint8_t *pal_planar, int width,
//                                      int trans_idx)
function ff_gif_composite_trans_oop_neon, export=1
        cmp             w5, #16
        b.lt            20f

        dup             v28.16b, w6             // trans_idx
        movi            v29.16b, #0xff
        cbz             x4, 10f

        ld1             {v16.16b-v19.16b}, [x4]
        add             x7, x4, #256
        ld1             {v20.16b-v23.16b}, [x7]
        add             x7, x4, #512
        ld1             {v24.16b-v27.16b}, [x7]

1:
        ldr             q0, [x2], #16
        cmeq            v30.16b, v0.16b, v28.16b
        uminv           b1, v30.16b
        fmov            w8, s1
        cbnz            w8, 4f                  // all 16 trans -> 64B NEON copy from src_prev

        bic             v2.16b, v0.16b, v30.16b
        umaxv           b3, v2.16b
        fmov            w9, s3
        cmp             w9, #63
        b.gt            3f

        tbl             v4.16b, {v16.16b-v19.16b}, v0.16b
        tbl             v5.16b, {v20.16b-v23.16b}, v0.16b
        tbl             v6.16b, {v24.16b-v27.16b}, v0.16b
        mov             v7.16b, v29.16b
        umaxv           b3, v30.16b
        fmov            w9, s3
        cbz             w9, 2f
        ld4             {v0.16b, v1.16b, v2.16b, v3.16b}, [x1], #64
        bit             v4.16b, v0.16b, v30.16b
        bit             v5.16b, v1.16b, v30.16b
        bit             v6.16b, v2.16b, v30.16b
        bit             v7.16b, v3.16b, v30.16b
        st4             {v4.16b, v5.16b, v6.16b, v7.16b}, [x0], #64
        b               5f
2:
        add             x1, x1, #64
        st4             {v4.16b, v5.16b, v6.16b, v7.16b}, [x0], #64
        b               5f
3:
        sub             x10, x2, #16
        mov             w11, #16
30:
        ldrb            w8, [x10], #1
        ldr             w12, [x1], #4
        cmp             w8, w6
        b.eq            31f
        ldr             w12, [x3, x8, lsl #2]
31:
        str             w12, [x0], #4
        subs            w11, w11, #1
        b.gt            30b
        b               5f
4:
        ldp             q4, q5, [x1], #32
        ldp             q6, q7, [x1], #32
        stp             q4, q5, [x0], #32
        stp             q6, q7, [x0], #32
5:
        sub             w5, w5, #16
        cmp             w5, #16
        b.ge            1b
        b               20f

10:
        ldr             q0, [x2], #16
        cmeq            v30.16b, v0.16b, v28.16b
        uminv           b1, v30.16b
        fmov            w8, s1
        cbnz            w8, 12f
        sub             x10, x2, #16
        mov             w11, #16
11:
        ldrb            w8, [x10], #1
        ldr             w12, [x1], #4
        cmp             w8, w6
        b.eq            110f
        ldr             w12, [x3, x8, lsl #2]
110:
        str             w12, [x0], #4
        subs            w11, w11, #1
        b.gt            11b
        b               13f
12:
        ldp             q4, q5, [x1], #32
        ldp             q6, q7, [x1], #32
        stp             q4, q5, [x0], #32
        stp             q6, q7, [x0], #32
13:
        sub             w5, w5, #16
        cmp             w5, #16
        b.ge            10b

20:
        cmp             w5, #0
        b.le            22f
21:
        ldrb            w8, [x2], #1
        ldr             w12, [x1], #4
        cmp             w8, w6
        b.eq            210f
        ldr             w12, [x3, x8, lsl #2]
210:
        str             w12, [x0], #4
        subs            w5, w5, #1
        b.gt            21b
22:
        ret
endfunc

// void ff_gif_fill_u32_neon(uint32_t *dst, uint32_t color, int count)
function ff_gif_fill_u32_neon, export=1
        cmp             w2, #0
        b.le            4f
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
