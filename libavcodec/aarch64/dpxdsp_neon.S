/*
 * AArch64 NEON SIMD optimizations for DPX DSP functions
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

const dpx_neon_tables, align=4
        // +0:  shuf_12to16_le
        .byte  0, 1,  1, 2,  3, 4,  4, 5,  6, 7,  7, 8,  9,10, 10,11
        // +16: shuf_12to16_off4_le
        .byte  4, 5,  5, 6,  7, 8,  8, 9, 10,11, 11,12, 13,14, 14,15
        // +32: shuf_12to16_be
        .byte  3, 2,  2, 1,  0, 7,  7, 6,  5, 4,  4,11, 10, 9,  9, 8
        // +48: shuf_12to16_off4_be
        .byte  7, 6,  6, 5,  4,11, 11,10,  9, 8,  8,15, 14,13, 13,12
        // +64: ushl shifts for odd-word >> 4 (0, -4, 0, -4, 0, -4, 0, -4)
        .short 0, -4, 0, -4, 0, -4, 0, -4
        // +80: 3-reg tbl deinterleave R (from 48 bytes {v0,v1,v2})
        .byte  0, 1,  6, 7, 12,13, 18,19, 24,25, 30,31, 36,37, 42,43
        // +96: 3-reg tbl deinterleave G
        .byte  2, 3,  8, 9, 14,15, 20,21, 26,27, 32,33, 38,39, 44,45
        // +112: 3-reg tbl deinterleave B
        .byte  4, 5, 10,11, 16,17, 22,23, 28,29, 34,35, 40,41, 46,47
        // +128: 3-reg tbl RGBA R[0..5] from {s0[0..7]=0..15, s1[0..7]=16..31, s2[0..7]=32..47}
        .byte  0, 1, 18,19, 36,37,  8, 9, 26,27, 44,45, 0xff,0xff,0xff,0xff
        // +144: 3-reg tbl RGBA G[0..5]
        .byte 16,17, 34,35,  6, 7, 24,25, 42,43, 14,15, 0xff,0xff,0xff,0xff
        // +160: 3-reg tbl RGBA B[0..5]
        .byte 32,33,  4, 5, 22,23, 40,41, 12,13, 30,31, 0xff,0xff,0xff,0xff
        // +176: 3-reg tbl RGBA A[0..5]
        .byte  2, 3, 20,21, 38,39, 10,11, 28,29, 46,47, 0xff,0xff,0xff,0xff
endconst

/*=============================================================================
 * unpack_10bit_rgb_{be,le}
 * void (uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
 *       const uint8_t *src, int width, int packing)
 * x0=dst_g, x1=dst_b, x2=dst_r, x3=src, w4=width, w5=packing
 *============================================================================*/
.macro UNPACK_10BIT_RGB_NEON suffix, is_be
function ff_dpx_unpack_10bit_rgb_\suffix\()_neon, export=1
        cmp             w4, #0
        b.le            9f
        mov             w6, #0x3ff
        dup             v30.8h, w6
        cmp             w5, #1
        b.ne            5f

        cmp             w4, #16
        b.lt            15f
1:
        ldp             q0, q1, [x3], #32
        ldp             q2, q3, [x3], #32
.if \is_be
        rev32           v0.16b, v0.16b
        rev32           v1.16b, v1.16b
        rev32           v2.16b, v2.16b
        rev32           v3.16b, v3.16b
.endif
        uzp1            v4.8h, v0.8h, v1.8h         // lo0
        uzp2            v5.8h, v0.8h, v1.8h         // hi0
        uzp1            v6.8h, v2.8h, v3.8h         // lo1
        uzp2            v7.8h, v2.8h, v3.8h         // hi1

        ushr            v16.8h, v5.8h, #6           // R0
        ushr            v17.8h, v7.8h, #6           // R1

        ushr            v18.8h, v4.8h, #12
        ushr            v19.8h, v6.8h, #12
        sli             v18.8h, v5.8h, #4
        sli             v19.8h, v7.8h, #4
        and             v18.16b, v18.16b, v30.16b   // G0
        and             v19.16b, v19.16b, v30.16b   // G1

        ushr            v20.8h, v4.8h, #2
        ushr            v21.8h, v6.8h, #2
        and             v20.16b, v20.16b, v30.16b   // B0
        and             v21.16b, v21.16b, v30.16b   // B1

        stp             q16, q17, [x2], #32
        stp             q18, q19, [x0], #32
        stp             q20, q21, [x1], #32
        sub             w4, w4, #16
        cmp             w4, #16
        b.ge            1b
15:
        cmp             w4, #8
        b.lt            2f
        ldp             q0, q1, [x3], #32
.if \is_be
        rev32           v0.16b, v0.16b
        rev32           v1.16b, v1.16b
.endif
        uzp1            v4.8h, v0.8h, v1.8h
        uzp2            v5.8h, v0.8h, v1.8h
        ushr            v16.8h, v5.8h, #6
        ushr            v18.8h, v4.8h, #12
        sli             v18.8h, v5.8h, #4
        and             v18.16b, v18.16b, v30.16b
        ushr            v20.8h, v4.8h, #2
        and             v20.16b, v20.16b, v30.16b
        str             q16, [x2], #16
        str             q18, [x0], #16
        str             q20, [x1], #16
        sub             w4, w4, #8
2:
        cbz             w4, 9f
3:
        ldr             w6, [x3], #4
.if \is_be
        rev             w6, w6
.endif
        lsr             w7, w6, #22
        ubfx            w9, w6, #12, #10
        ubfx            w10, w6, #2, #10
        strh            w7, [x2], #2
        strh            w9, [x0], #2
        strh            w10, [x1], #2
        subs            w4, w4, #1
        b.ne            3b
        ret

5:      // Method B (packing != 1)
        cmp             w4, #16
        b.lt            65f
6:
        ldp             q0, q1, [x3], #32
        ldp             q2, q3, [x3], #32
.if \is_be
        rev32           v0.16b, v0.16b
        rev32           v1.16b, v1.16b
        rev32           v2.16b, v2.16b
        rev32           v3.16b, v3.16b
.endif
        uzp1            v4.8h, v0.8h, v1.8h         // lo0
        uzp2            v5.8h, v0.8h, v1.8h         // hi0
        uzp1            v6.8h, v2.8h, v3.8h         // lo1
        uzp2            v7.8h, v2.8h, v3.8h         // hi1

        ushr            v16.8h, v5.8h, #4
        ushr            v17.8h, v7.8h, #4
        and             v16.16b, v16.16b, v30.16b   // R0
        and             v17.16b, v17.16b, v30.16b   // R1

        ushr            v18.8h, v4.8h, #10
        ushr            v19.8h, v6.8h, #10
        sli             v18.8h, v5.8h, #6
        sli             v19.8h, v7.8h, #6
        and             v18.16b, v18.16b, v30.16b   // G0
        and             v19.16b, v19.16b, v30.16b   // G1

        ushr            v22.8h, v5.8h, #14
        ushr            v23.8h, v7.8h, #14
        and             v20.16b, v4.16b, v30.16b
        and             v21.16b, v6.16b, v30.16b
        orr             v20.16b, v20.16b, v22.16b   // B0
        orr             v21.16b, v21.16b, v23.16b   // B1

        stp             q16, q17, [x2], #32
        stp             q18, q19, [x0], #32
        stp             q20, q21, [x1], #32
        sub             w4, w4, #16
        cmp             w4, #16
        b.ge            6b
65:
        cmp             w4, #8
        b.lt            7f
        ldp             q0, q1, [x3], #32
.if \is_be
        rev32           v0.16b, v0.16b
        rev32           v1.16b, v1.16b
.endif
        uzp1            v4.8h, v0.8h, v1.8h
        uzp2            v5.8h, v0.8h, v1.8h
        ushr            v16.8h, v5.8h, #4
        and             v16.16b, v16.16b, v30.16b
        ushr            v18.8h, v4.8h, #10
        sli             v18.8h, v5.8h, #6
        and             v18.16b, v18.16b, v30.16b
        ushr            v22.8h, v5.8h, #14
        and             v20.16b, v4.16b, v30.16b
        orr             v20.16b, v20.16b, v22.16b
        str             q16, [x2], #16
        str             q18, [x0], #16
        str             q20, [x1], #16
        sub             w4, w4, #8
7:
        cbz             w4, 9f
8:
        ldr             w6, [x3], #4
.if \is_be
        rev             w6, w6
.endif
        ubfx            w7, w6, #20, #10
        ubfx            w9, w6, #10, #10
        and             w10, w6, #0x3ff
        orr             w10, w10, w6, lsr #30
        strh            w7, [x2], #2
        strh            w9, [x0], #2
        strh            w10, [x1], #2
        subs            w4, w4, #1
        b.ne            8b
9:
        ret
endfunc
.endm

UNPACK_10BIT_RGB_NEON be, 1
UNPACK_10BIT_RGB_NEON le, 0

/*=============================================================================
 * unpack_10bit_gray_{be,le}
 * void (uint16_t *dst, const uint8_t *src, int width, int packing)
 * x0=dst, x1=src, w2=width, w3=packing
 *============================================================================*/
.macro UNPACK_10BIT_GRAY_NEON suffix, is_be
function ff_dpx_unpack_10bit_gray_\suffix\()_neon, export=1
        cmp             w2, #0
        b.le            9f
        mov             w4, #0x3ff
        dup             v30.8h, w4
        cmp             w3, #1
        cset            w5, eq
        lsl             w5, w5, #1                  // shift = (packing == 1) ? 2 : 0
        neg             w6, w5
        dup             v29.4s, w6                  // -shift for ushl

        cmp             w2, #24
        b.lt            2f
1:
        ldp             q0, q1, [x1], #32
.if \is_be
        rev32           v0.16b, v0.16b
        rev32           v1.16b, v1.16b
.endif
        ushl            v0.4s, v0.4s, v29.4s
        ushl            v1.4s, v1.4s, v29.4s

        xtn             v2.4h, v0.4s
        xtn2            v2.8h, v1.4s
        and             v2.16b, v2.16b, v30.16b

        shrn            v3.4h, v0.4s, #10
        shrn2           v3.8h, v1.4s, #10
        and             v3.16b, v3.16b, v30.16b

        shrn            v4.4h, v0.4s, #16
        shrn2           v4.8h, v1.4s, #16
        ushr            v4.8h, v4.8h, #4
        and             v4.16b, v4.16b, v30.16b

        st3             {v2.8h, v3.8h, v4.8h}, [x0], #48
        sub             w2, w2, #24
        cmp             w2, #24
        b.ge            1b
2:
        cmp             w2, #3
        b.lt            4f
3:
        ldr             w6, [x1], #4
.if \is_be
        rev             w6, w6
.endif
        lsr             w6, w6, w5
        and             w7, w6, #0x3ff
        ubfx            w9, w6, #10, #10
        ubfx            w10, w6, #20, #10
        strh            w7, [x0], #2
        strh            w9, [x0], #2
        strh            w10, [x0], #2
        sub             w2, w2, #3
        cmp             w2, #3
        b.ge            3b
4:
        cbz             w2, 9f
        ldr             w6, [x1]
.if \is_be
        rev             w6, w6
.endif
        lsr             w6, w6, w5
        and             w7, w6, #0x3ff
        strh            w7, [x0], #2
        cmp             w2, #1
        b.eq            9f
        ubfx            w9, w6, #10, #10
        strh            w9, [x0]
9:
        ret
endfunc
.endm

UNPACK_10BIT_GRAY_NEON be, 1
UNPACK_10BIT_GRAY_NEON le, 0

/*=============================================================================
 * unpack_10bit_rgba_{be,le}
 * void (uint16_t *const dst[4], const uint8_t *src, int width, int packing)
 * x0=dst[4], x1=src, w2=width, w3=packing
 *============================================================================*/
.macro UNPACK_10BIT_RGBA_NEON suffix, is_be
function ff_dpx_unpack_10bit_rgba_\suffix\()_neon, export=1
        cmp             w2, #0
        b.le            9f
        ldp             x4, x5, [x0]                // x4=dst_g, x5=dst_b
        ldp             x6, x7, [x0, #16]           // x6=dst_r, x7=dst_a
        cmp             w2, #12
        b.lt            4f
        mov             w9, #0x3ff
        dup             v30.8h, w9
        cmp             w3, #1
        b.ne            2f
1:
        // 16 words = 64 bytes -> 12 RGBA pixels (ZERO tbl: ld4 + uzp + 4x st3.4h!)
        ld4             {v0.4s, v1.4s, v2.4s, v3.4s}, [x1], #64
.if \is_be
        rev32           v0.16b, v0.16b
        rev32           v1.16b, v1.16b
        rev32           v2.16b, v2.16b
        rev32           v3.16b, v3.16b
.endif
        uzp1            v4.8h, v0.8h, v1.8h         // lo01
        uzp2            v5.8h, v0.8h, v1.8h         // hi01
        uzp1            v6.8h, v2.8h, v3.8h         // lo23
        uzp2            v7.8h, v2.8h, v3.8h         // hi23

        ushr            v16.8h, v5.8h, #6           // [R0, A0]
        ushr            v17.8h, v4.8h, #12
        sli             v17.8h, v5.8h, #4
        and             v17.16b, v17.16b, v30.16b   // [G0, R1]
        ushr            v18.8h, v4.8h, #2
        and             v18.16b, v18.16b, v30.16b   // [B0, G1]

        ushr            v19.8h, v7.8h, #6           // [B1, G2]
        ushr            v20.8h, v6.8h, #12
        sli             v20.8h, v7.8h, #4
        and             v20.16b, v20.16b, v30.16b   // [A1, B2]
        ushr            v21.8h, v6.8h, #2
        and             v21.16b, v21.16b, v30.16b   // [R2, A2]

        // R = {v16.lo, v17.hi, v21.lo}
        mov             d24, v16.d[0]
        mov             d25, v17.d[1]
        mov             d26, v21.d[0]
        st3             {v24.4h, v25.4h, v26.4h}, [x6], #24
        // G = {v17.lo, v18.hi, v19.hi}
        mov             d24, v17.d[0]
        mov             d25, v18.d[1]
        mov             d26, v19.d[1]
        st3             {v24.4h, v25.4h, v26.4h}, [x4], #24
        // B = {v18.lo, v19.lo, v20.hi}
        mov             d24, v18.d[0]
        mov             d25, v19.d[0]
        mov             d26, v20.d[1]
        st3             {v24.4h, v25.4h, v26.4h}, [x5], #24
        // A = {v16.hi, v20.lo, v21.hi}
        mov             d24, v16.d[1]
        mov             d25, v20.d[0]
        mov             d26, v21.d[1]
        st3             {v24.4h, v25.4h, v26.4h}, [x7], #24

        sub             w2, w2, #12
        cmp             w2, #12
        b.ge            1b
        b               4f

2:      // Method B
        ld4             {v0.4s, v1.4s, v2.4s, v3.4s}, [x1], #64
.if \is_be
        rev32           v0.16b, v0.16b
        rev32           v1.16b, v1.16b
        rev32           v2.16b, v2.16b
        rev32           v3.16b, v3.16b
.endif
        uzp1            v4.8h, v0.8h, v1.8h         // lo01
        uzp2            v5.8h, v0.8h, v1.8h         // hi01
        uzp1            v6.8h, v2.8h, v3.8h         // lo23
        uzp2            v7.8h, v2.8h, v3.8h         // hi23

        ushr            v16.8h, v5.8h, #4
        and             v16.16b, v16.16b, v30.16b   // [R0, A0]
        ushr            v17.8h, v4.8h, #10
        sli             v17.8h, v5.8h, #6
        and             v17.16b, v17.16b, v30.16b   // [G0, R1]
        ushr            v22.8h, v5.8h, #14
        and             v18.16b, v4.16b, v30.16b
        orr             v18.16b, v18.16b, v22.16b   // [B0, G1]

        ushr            v19.8h, v7.8h, #4
        and             v19.16b, v19.16b, v30.16b   // [B1, G2]
        ushr            v20.8h, v6.8h, #10
        sli             v20.8h, v7.8h, #6
        and             v20.16b, v20.16b, v30.16b   // [A1, B2]
        ushr            v23.8h, v7.8h, #14
        and             v21.16b, v6.16b, v30.16b
        orr             v21.16b, v21.16b, v23.16b   // [R2, A2]

        mov             d24, v16.d[0]
        mov             d25, v17.d[1]
        mov             d26, v21.d[0]
        st3             {v24.4h, v25.4h, v26.4h}, [x6], #24
        mov             d24, v17.d[0]
        mov             d25, v18.d[1]
        mov             d26, v19.d[1]
        st3             {v24.4h, v25.4h, v26.4h}, [x4], #24
        mov             d24, v18.d[0]
        mov             d25, v19.d[0]
        mov             d26, v20.d[1]
        st3             {v24.4h, v25.4h, v26.4h}, [x5], #24
        mov             d24, v16.d[1]
        mov             d25, v20.d[0]
        mov             d26, v21.d[1]
        st3             {v24.4h, v25.4h, v26.4h}, [x7], #24

        sub             w2, w2, #12
        cmp             w2, #12
        b.ge            2b

4:
        cbz             w2, 9f
        cmp             w3, #1
        b.ne            6f
5:
        ldr             w9, [x1]
.if \is_be
        rev             w9, w9
.endif
        lsr             w10, w9, #22
        ubfx            w11, w9, #12, #10
        ubfx            w12, w9, #2, #10
        strh            w10, [x6]
        strh            w11, [x4]
        strh            w12, [x5]

        ldr             w9, [x1, #4]
.if \is_be
        rev             w9, w9
.endif
        lsr             w10, w9, #22
        strh            w10, [x7]
        cmp             w2, #1
        b.eq            9f
        ubfx            w11, w9, #12, #10
        ubfx            w12, w9, #2, #10
        strh            w11, [x6, #2]
        strh            w12, [x4, #2]

        ldr             w9, [x1, #8]
.if \is_be
        rev             w9, w9
.endif
        lsr             w10, w9, #22
        ubfx            w11, w9, #12, #10
        strh            w10, [x5, #2]
        strh            w11, [x7, #2]
        cmp             w2, #2
        b.eq            9f
        ubfx            w12, w9, #2, #10
        strh            w12, [x6, #4]

        ldr             w9, [x1, #12]
.if \is_be
        rev             w9, w9
.endif
        lsr             w10, w9, #22
        ubfx            w11, w9, #12, #10
        ubfx            w12, w9, #2, #10
        strh            w10, [x4, #4]
        strh            w11, [x5, #4]
        strh            w12, [x7, #4]

        add             x1, x1, #16
        add             x6, x6, #6
        add             x4, x4, #6
        add             x5, x5, #6
        add             x7, x7, #6
        subs            w2, w2, #3
        b.ne            5b
        ret

6:
        ldr             w9, [x1]
.if \is_be
        rev             w9, w9
.endif
        ubfx            w10, w9, #20, #10
        ubfx            w11, w9, #10, #10
        and             w12, w9, #0x3ff
        orr             w12, w12, w9, lsr #30
        strh            w10, [x6]
        strh            w11, [x4]
        strh            w12, [x5]

        ldr             w9, [x1, #4]
.if \is_be
        rev             w9, w9
.endif
        ubfx            w10, w9, #20, #10
        strh            w10, [x7]
        cmp             w2, #1
        b.eq            9f
        ubfx            w11, w9, #10, #10
        and             w12, w9, #0x3ff
        orr             w12, w12, w9, lsr #30
        strh            w11, [x6, #2]
        strh            w12, [x4, #2]

        ldr             w9, [x1, #8]
.if \is_be
        rev             w9, w9
.endif
        ubfx            w10, w9, #20, #10
        ubfx            w11, w9, #10, #10
        strh            w10, [x5, #2]
        strh            w11, [x7, #2]
        cmp             w2, #2
        b.eq            9f
        and             w12, w9, #0x3ff
        orr             w12, w12, w9, lsr #30
        strh            w12, [x6, #4]

        ldr             w9, [x1, #12]
.if \is_be
        rev             w9, w9
.endif
        ubfx            w10, w9, #20, #10
        ubfx            w11, w9, #10, #10
        and             w12, w9, #0x3ff
        orr             w12, w12, w9, lsr #30
        strh            w10, [x4, #4]
        strh            w11, [x5, #4]
        strh            w12, [x7, #4]

        add             x1, x1, #16
        add             x6, x6, #6
        add             x4, x4, #6
        add             x5, x5, #6
        add             x7, x7, #6
        subs            w2, w2, #3
        b.ne            6b
9:
        ret
endfunc
.endm

UNPACK_10BIT_RGBA_NEON be, 1
UNPACK_10BIT_RGBA_NEON le, 0

/*=============================================================================
 * unpack_12bit_rgb_padded_{be,le}
 * void (uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
 *       const uint8_t *src, int width, int packing)
 * x0=dst_g, x1=dst_b, x2=dst_r, x3=src, w4=width, w5=packing
 *============================================================================*/
.macro UNPACK_12BIT_RGB_PADDED_NEON suffix, is_be
function ff_dpx_unpack_12bit_rgb_padded_\suffix\()_neon, export=1
        cmp             w4, #0
        b.le            9f
        cmp             w5, #1
        b.ne            5f

        cmp             w4, #8
        b.lt            2f
1:
        ld3             {v0.8h, v1.8h, v2.8h}, [x3], #48
.if \is_be
        rev16           v0.16b, v0.16b
        rev16           v1.16b, v1.16b
        rev16           v2.16b, v2.16b
.endif
        ushr            v0.8h, v0.8h, #4
        ushr            v1.8h, v1.8h, #4
        ushr            v2.8h, v2.8h, #4
        str             q0, [x2], #16
        str             q1, [x0], #16
        str             q2, [x1], #16
        sub             w4, w4, #8
        cmp             w4, #8
        b.ge            1b
2:
        cbz             w4, 9f
3:
        ldrh            w6, [x3]
        ldrh            w7, [x3, #2]
        ldrh            w9, [x3, #4]
        add             x3, x3, #6
.if \is_be
        rev16           w6, w6
        rev16           w7, w7
        rev16           w9, w9
.endif
        lsr             w6, w6, #4
        lsr             w7, w7, #4
        lsr             w9, w9, #4
        strh            w6, [x2], #2
        strh            w7, [x0], #2
        strh            w9, [x1], #2
        subs            w4, w4, #1
        b.ne            3b
        ret

5:
        mov             w6, #0xfff
        dup             v30.8h, w6
        cmp             w4, #8
        b.lt            7f
6:
        ld3             {v0.8h, v1.8h, v2.8h}, [x3], #48
.if \is_be
        rev16           v0.16b, v0.16b
        rev16           v1.16b, v1.16b
        rev16           v2.16b, v2.16b
.endif
        and             v0.16b, v0.16b, v30.16b
        and             v1.16b, v1.16b, v30.16b
        and             v2.16b, v2.16b, v30.16b
        str             q0, [x2], #16
        str             q1, [x0], #16
        str             q2, [x1], #16
        sub             w4, w4, #8
        cmp             w4, #8
        b.ge            6b
7:
        cbz             w4, 9f
8:
        ldrh            w6, [x3]
        ldrh            w7, [x3, #2]
        ldrh            w9, [x3, #4]
        add             x3, x3, #6
.if \is_be
        rev16           w6, w6
        rev16           w7, w7
        rev16           w9, w9
.endif
        and             w6, w6, #0xfff
        and             w7, w7, #0xfff
        and             w9, w9, #0xfff
        strh            w6, [x2], #2
        strh            w7, [x0], #2
        strh            w9, [x1], #2
        subs            w4, w4, #1
        b.ne            8b
9:
        ret
endfunc
.endm

UNPACK_12BIT_RGB_PADDED_NEON be, 1
UNPACK_12BIT_RGB_PADDED_NEON le, 0

/*=============================================================================
 * unpack_12bit_rgb_packed_{be,le}
 * void (uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
 *       const uint8_t *src, int width)
 * x0=dst_g, x1=dst_b, x2=dst_r, x3=src, w4=width
 *============================================================================*/
.macro UNPACK_12BIT_RGB_PACKED_NEON suffix, is_be
function ff_dpx_unpack_12bit_rgb_packed_\suffix\()_neon, export=1
        cmp             w4, #0
        b.le            9f
        cmp             w4, #8
        b.lt            2f
        movrel          x5, dpx_neon_tables
.if \is_be
        ldp             q24, q25, [x5, #32]         // shuf_12to16_be, off4_be
.else
        ldp             q24, q25, [x5]              // shuf_12to16_le, off4_le
.endif
        ldr             q26, [x5, #64]              // ushl odd >> 4
        ldp             q27, q28, [x5, #80]         // deint R, G
        ldr             q29, [x5, #112]             // deint B
        mov             w6, #0xfff
        dup             v30.8h, w6
1:
        ldr             q0, [x3]
        ldr             q1, [x3, #12]
        ldr             q2, [x3, #20]
        add             x3, x3, #36

        tbl             v0.16b, {v0.16b}, v24.16b
        tbl             v1.16b, {v1.16b}, v24.16b
        tbl             v2.16b, {v2.16b}, v25.16b

        ushl            v0.8h, v0.8h, v26.8h
        ushl            v1.8h, v1.8h, v26.8h
        ushl            v2.8h, v2.8h, v26.8h

        and             v0.16b, v0.16b, v30.16b
        and             v1.16b, v1.16b, v30.16b
        and             v2.16b, v2.16b, v30.16b

        tbl             v3.16b, {v0.16b, v1.16b, v2.16b}, v27.16b
        tbl             v4.16b, {v0.16b, v1.16b, v2.16b}, v28.16b
        tbl             v5.16b, {v0.16b, v1.16b, v2.16b}, v29.16b

        str             q3, [x2], #16
        str             q4, [x0], #16
        str             q5, [x1], #16
        sub             w4, w4, #8
        cmp             w4, #8
        b.ge            1b
2:
        cbz             w4, 9f
        // Scalar tail for 1..7 remaining pixels (exact word reads, zero overread)
        ldr             w5, [x3]
        ldr             w6, [x3, #4]
.if \is_be
        rev             w5, w5
        rev             w6, w6
.endif
        and             w7, w5, #0xfff
        ubfx            w9, w5, #12, #12
        lsr             w10, w5, #24
        orr             w10, w10, w6, lsl #8
        and             w10, w10, #0xfff
        strh            w7, [x2]
        strh            w9, [x0]
        strh            w10, [x1]
        cmp             w4, #1
        b.eq            9f

        ubfx            w7, w6, #4, #12
        ubfx            w9, w6, #16, #12
        ldr             w5, [x3, #8]
.if \is_be
        rev             w5, w5
.endif
        lsr             w10, w6, #28
        orr             w10, w10, w5, lsl #4
        and             w10, w10, #0xfff
        strh            w7, [x2, #2]
        strh            w9, [x0, #2]
        strh            w10, [x1, #2]
        cmp             w4, #2
        b.eq            9f

        ubfx            w7, w5, #8, #12
        lsr             w9, w5, #20
        ldr             w5, [x3, #12]
.if \is_be
        rev             w5, w5
.endif
        and             w10, w5, #0xfff
        strh            w7, [x2, #4]
        strh            w9, [x0, #4]
        strh            w10, [x1, #4]
        cmp             w4, #3
        b.eq            9f

        ubfx            w7, w5, #12, #12
        ldr             w6, [x3, #16]
.if \is_be
        rev             w6, w6
.endif
        lsr             w9, w5, #24
        orr             w9, w9, w6, lsl #8
        and             w9, w9, #0xfff
        ubfx            w10, w6, #4, #12
        strh            w7, [x2, #6]
        strh            w9, [x0, #6]
        strh            w10, [x1, #6]
        cmp             w4, #4
        b.eq            9f

        ubfx            w7, w6, #16, #12
        ldr             w5, [x3, #20]
.if \is_be
        rev             w5, w5
.endif
        lsr             w9, w6, #28
        orr             w9, w9, w5, lsl #4
        and             w9, w9, #0xfff
        ubfx            w10, w5, #8, #12
        strh            w7, [x2, #8]
        strh            w9, [x0, #8]
        strh            w10, [x1, #8]
        cmp             w4, #5
        b.eq            9f

        lsr             w7, w5, #20
        ldr             w5, [x3, #24]
.if \is_be
        rev             w5, w5
.endif
        and             w9, w5, #0xfff
        ubfx            w10, w5, #12, #12
        strh            w7, [x2, #10]
        strh            w9, [x0, #10]
        strh            w10, [x1, #10]
        cmp             w4, #6
        b.eq            9f

        ldr             w6, [x3, #28]
.if \is_be
        rev             w6, w6
.endif
        lsr             w7, w5, #24
        orr             w7, w7, w6, lsl #8
        and             w7, w7, #0xfff
        ubfx            w9, w6, #4, #12
        ubfx            w10, w6, #16, #12
        strh            w7, [x2, #12]
        strh            w9, [x0, #12]
        strh            w10, [x1, #12]
9:
        ret
endfunc
.endm

UNPACK_12BIT_RGB_PACKED_NEON be, 1
UNPACK_12BIT_RGB_PACKED_NEON le, 0

/*=============================================================================
 * pack_gbrp10_{be,le}
 * void (uint8_t *dst, const uint16_t *src_g, const uint16_t *src_b,
 *       const uint16_t *src_r, int width)
 * x0=dst, x1=src_g, x2=src_b, x3=src_r, w4=width
 *============================================================================*/
.macro PACK_GBRP10_NEON suffix, is_be
function ff_dpx_pack_gbrp10_\suffix\()_neon, export=1
        cmp             w4, #0
        b.le            9f
        cmp             w4, #16
        b.lt            15f
1:
        ldp             q0, q1, [x3], #32           // R0, R1
        ldp             q2, q3, [x1], #32           // G0, G1
        ldp             q4, q5, [x2], #32           // B0, B1
.if \is_be
        rev16           v0.16b, v0.16b
        rev16           v1.16b, v1.16b
        rev16           v2.16b, v2.16b
        rev16           v3.16b, v3.16b
        rev16           v4.16b, v4.16b
        rev16           v5.16b, v5.16b
.endif
        shl             v6.8h, v0.8h, #6
        shl             v7.8h, v1.8h, #6
        usra            v6.8h, v2.8h, #4            // hi0 = (R0<<6)|(G0>>4)
        usra            v7.8h, v3.8h, #4            // hi1 = (R1<<6)|(G1>>4)
        shl             v16.8h, v4.8h, #2
        shl             v17.8h, v5.8h, #2
        sli             v16.8h, v2.8h, #12          // lo0 = (G0<<12)|(B0<<2)
        sli             v17.8h, v3.8h, #12          // lo1 = (G1<<12)|(B1<<2)
.if \is_be
        rev16           v6.16b, v6.16b
        rev16           v7.16b, v7.16b
        rev16           v16.16b, v16.16b
        rev16           v17.16b, v17.16b
        zip1            v18.8h, v6.8h, v16.8h
        zip2            v19.8h, v6.8h, v16.8h
        zip1            v20.8h, v7.8h, v17.8h
        zip2            v21.8h, v7.8h, v17.8h
.else
        zip1            v18.8h, v16.8h, v6.8h
        zip2            v19.8h, v16.8h, v6.8h
        zip1            v20.8h, v17.8h, v7.8h
        zip2            v21.8h, v17.8h, v7.8h
.endif
        stp             q18, q19, [x0], #32
        stp             q20, q21, [x0], #32
        sub             w4, w4, #16
        cmp             w4, #16
        b.ge            1b
15:
        cmp             w4, #8
        b.lt            2f
        ldr             q0, [x3], #16
        ldr             q2, [x1], #16
        ldr             q4, [x2], #16
.if \is_be
        rev16           v0.16b, v0.16b
        rev16           v2.16b, v2.16b
        rev16           v4.16b, v4.16b
.endif
        shl             v6.8h, v0.8h, #6
        usra            v6.8h, v2.8h, #4
        shl             v16.8h, v4.8h, #2
        sli             v16.8h, v2.8h, #12
.if \is_be
        rev16           v6.16b, v6.16b
        rev16           v16.16b, v16.16b
        zip1            v18.8h, v6.8h, v16.8h
        zip2            v19.8h, v6.8h, v16.8h
.else
        zip1            v18.8h, v16.8h, v6.8h
        zip2            v19.8h, v16.8h, v6.8h
.endif
        stp             q18, q19, [x0], #32
        sub             w4, w4, #8
2:
        cbz             w4, 9f
3:
        ldrh            w5, [x3], #2
        ldrh            w6, [x1], #2
        ldrh            w7, [x2], #2
.if \is_be
        rev16           w5, w5
        rev16           w6, w6
        rev16           w7, w7
.endif
        lsl             w5, w5, #22
        orr             w5, w5, w6, lsl #12
        orr             w5, w5, w7, lsl #2
.if \is_be
        rev             w5, w5
.endif
        str             w5, [x0], #4
        subs            w4, w4, #1
        b.ne            3b
9:
        ret
endfunc
.endm

PACK_GBRP10_NEON be, 1
PACK_GBRP10_NEON le, 0

/*=============================================================================
 * pack_rgb48_10bit_{be,le}
 * void (uint8_t *dst, const uint8_t *src, int width)
 * x0=dst, x1=src, w2=width
 *============================================================================*/
.macro PACK_RGB48_10BIT_NEON suffix, is_be
function ff_dpx_pack_rgb48_10bit_\suffix\()_neon, export=1
        cmp             w2, #0
        b.le            9f
        mov             w3, #0xffc0
        dup             v30.8h, w3
        cmp             w2, #16
        b.lt            15f
1:
        ld3             {v0.8h, v1.8h, v2.8h}, [x1], #48
        ld3             {v3.8h, v4.8h, v5.8h}, [x1], #48
.if \is_be
        rev16           v0.16b, v0.16b
        rev16           v1.16b, v1.16b
        rev16           v2.16b, v2.16b
        rev16           v3.16b, v3.16b
        rev16           v4.16b, v4.16b
        rev16           v5.16b, v5.16b
.endif
        ushr            v1.8h, v1.8h, #6
        ushr            v4.8h, v4.8h, #6
        ushr            v2.8h, v2.8h, #6
        ushr            v5.8h, v5.8h, #6
        and             v0.16b, v0.16b, v30.16b
        and             v3.16b, v3.16b, v30.16b
        usra            v0.8h, v1.8h, #4
        usra            v3.8h, v4.8h, #4
        shl             v2.8h, v2.8h, #2
        shl             v5.8h, v5.8h, #2
        sli             v2.8h, v1.8h, #12
        sli             v5.8h, v4.8h, #12
.if \is_be
        rev16           v0.16b, v0.16b
        rev16           v2.16b, v2.16b
        rev16           v3.16b, v3.16b
        rev16           v5.16b, v5.16b
        zip1            v16.8h, v0.8h, v2.8h
        zip2            v17.8h, v0.8h, v2.8h
        zip1            v18.8h, v3.8h, v5.8h
        zip2            v19.8h, v3.8h, v5.8h
.else
        zip1            v16.8h, v2.8h, v0.8h
        zip2            v17.8h, v2.8h, v0.8h
        zip1            v18.8h, v5.8h, v3.8h
        zip2            v19.8h, v5.8h, v3.8h
.endif
        stp             q16, q17, [x0], #32
        stp             q18, q19, [x0], #32
        sub             w2, w2, #16
        cmp             w2, #16
        b.ge            1b
15:
        cmp             w2, #8
        b.lt            2f
        ld3             {v0.8h, v1.8h, v2.8h}, [x1], #48
.if \is_be
        rev16           v0.16b, v0.16b
        rev16           v1.16b, v1.16b
        rev16           v2.16b, v2.16b
.endif
        ushr            v1.8h, v1.8h, #6
        ushr            v2.8h, v2.8h, #6
        and             v0.16b, v0.16b, v30.16b
        usra            v0.8h, v1.8h, #4
        shl             v2.8h, v2.8h, #2
        sli             v2.8h, v1.8h, #12
.if \is_be
        rev16           v0.16b, v0.16b
        rev16           v2.16b, v2.16b
        zip1            v16.8h, v0.8h, v2.8h
        zip2            v17.8h, v0.8h, v2.8h
.else
        zip1            v16.8h, v2.8h, v0.8h
        zip2            v17.8h, v2.8h, v0.8h
.endif
        stp             q16, q17, [x0], #32
        sub             w2, w2, #8
2:
        cbz             w2, 9f
3:
        ldrh            w3, [x1]
        ldrh            w4, [x1, #2]
        ldrh            w5, [x1, #4]
        add             x1, x1, #6
.if \is_be
        rev16           w3, w3
        rev16           w4, w4
        rev16           w5, w5
.endif
        lsr             w3, w3, #6
        lsr             w4, w4, #6
        lsr             w5, w5, #6
        lsl             w3, w3, #22
        orr             w3, w3, w4, lsl #12
        orr             w3, w3, w5, lsl #2
.if \is_be
        rev             w3, w3
.endif
        str             w3, [x0], #4
        subs            w2, w2, #1
        b.ne            3b
9:
        ret
endfunc
.endm

PACK_RGB48_10BIT_NEON be, 1
PACK_RGB48_10BIT_NEON le, 0

/*=============================================================================
 * pack_gbrp12_{be,le}
 * void (uint8_t *dst, const uint16_t *src_g, const uint16_t *src_b,
 *       const uint16_t *src_r, int width)
 * x0=dst, x1=src_g, x2=src_b, x3=src_r, w4=width
 *============================================================================*/
.macro PACK_GBRP12_NEON suffix, is_be
function ff_dpx_pack_gbrp12_\suffix\()_neon, export=1
        cmp             w4, #0
        b.le            9f
        cmp             w4, #16
        b.lt            15f
1:
        ldp             q0, q3, [x3], #32           // R0, R1
        ldp             q1, q4, [x1], #32           // G0, G1
        ldp             q2, q5, [x2], #32           // B0, B1
.if \is_be
        rev16           v0.16b, v0.16b
        rev16           v1.16b, v1.16b
        rev16           v2.16b, v2.16b
        rev16           v3.16b, v3.16b
        rev16           v4.16b, v4.16b
        rev16           v5.16b, v5.16b
.endif
        shl             v0.8h, v0.8h, #4
        shl             v1.8h, v1.8h, #4
        shl             v2.8h, v2.8h, #4
        shl             v3.8h, v3.8h, #4
        shl             v4.8h, v4.8h, #4
        shl             v5.8h, v5.8h, #4
.if \is_be
        rev16           v0.16b, v0.16b
        rev16           v1.16b, v1.16b
        rev16           v2.16b, v2.16b
        rev16           v3.16b, v3.16b
        rev16           v4.16b, v4.16b
        rev16           v5.16b, v5.16b
.endif
        st3             {v0.8h, v1.8h, v2.8h}, [x0], #48
        st3             {v3.8h, v4.8h, v5.8h}, [x0], #48
        sub             w4, w4, #16
        cmp             w4, #16
        b.ge            1b
15:
        cmp             w4, #8
        b.lt            2f
        ldr             q0, [x3], #16
        ldr             q1, [x1], #16
        ldr             q2, [x2], #16
.if \is_be
        rev16           v0.16b, v0.16b
        rev16           v1.16b, v1.16b
        rev16           v2.16b, v2.16b
.endif
        shl             v0.8h, v0.8h, #4
        shl             v1.8h, v1.8h, #4
        shl             v2.8h, v2.8h, #4
.if \is_be
        rev16           v0.16b, v0.16b
        rev16           v1.16b, v1.16b
        rev16           v2.16b, v2.16b
.endif
        st3             {v0.8h, v1.8h, v2.8h}, [x0], #48
        sub             w4, w4, #8
2:
        cbz             w4, 9f
3:
        ldrh            w5, [x3], #2
        ldrh            w6, [x1], #2
        ldrh            w7, [x2], #2
.if \is_be
        rev16           w5, w5
        rev16           w6, w6
        rev16           w7, w7
.endif
        lsl             w5, w5, #4
        lsl             w6, w6, #4
        lsl             w7, w7, #4
.if \is_be
        rev16           w5, w5
        rev16           w6, w6
        rev16           w7, w7
.endif
        strh            w5, [x0]
        strh            w6, [x0, #2]
        strh            w7, [x0, #4]
        add             x0, x0, #6
        subs            w4, w4, #1
        b.ne            3b
9:
        ret
endfunc
.endm

PACK_GBRP12_NEON be, 1
PACK_GBRP12_NEON le, 0
