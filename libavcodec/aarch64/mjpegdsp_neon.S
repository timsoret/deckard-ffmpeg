/*
 * AArch64 NEON SIMD optimizations for MJPEG / Lossless JPEG DSP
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

const mjpeg_neon_tables, align=4
        // +0: bit weights for 8x int16 -> 8-bit mask
        .short 1, 2, 4, 8, 16, 32, 64, 128
        // +16: pq_nz_mask[64]
        .quad 0x0000000000000000, 0x0000000000000002, 0x0000000000000006, 0x000000000000000e
        .quad 0x000000000000001e, 0x000000000000003e, 0x000000000000007e, 0x00000000000000fe
        .quad 0x00000000000001fe, 0x00000000000003fe, 0x00000000000007fe, 0x0000000000000ffe
        .quad 0x0000000000001ffe, 0x0000000000003ffe, 0x0000000000007ffe, 0x000000000000fffe
        .quad 0x000000000001fffe, 0x000000000003fffe, 0x000000000007fffe, 0x00000000000ffffe
        .quad 0x00000000001ffffe, 0x00000000003ffffe, 0x00000000007ffffe, 0x0000000000fffffe
        .quad 0x0000000001fffffe, 0x0000000003fffffe, 0x0000000007fffffe, 0x000000000ffffffe
        .quad 0x000000001ffffffe, 0x000000003ffffffe, 0x000000007ffffffe, 0x00000000fffffffe
        .quad 0x00000001fffffffe, 0x00000003fffffffe, 0x00000007fffffffe, 0x0000000ffffffffe
        .quad 0x0000001ffffffffe, 0x0000003ffffffffe, 0x0000007ffffffffe, 0x000000fffffffffe
        .quad 0x000001fffffffffe, 0x000003fffffffffe, 0x000007fffffffffe, 0x00000ffffffffffe
        .quad 0x00001ffffffffffe, 0x00003ffffffffffe, 0x00007ffffffffffe, 0x0000fffffffffffe
        .quad 0x0001fffffffffffe, 0x0003fffffffffffe, 0x0007fffffffffffe, 0x000ffffffffffffe
        .quad 0x001ffffffffffffe, 0x003ffffffffffffe, 0x007ffffffffffffe, 0x00fffffffffffffe
        .quad 0x01fffffffffffffe, 0x03fffffffffffffe, 0x07fffffffffffffe, 0x0ffffffffffffffe
        .quad 0x1ffffffffffffffe, 0x3ffffffffffffffe, 0x7ffffffffffffffe, 0xfffffffffffffffe
endconst

/*=============================================================================
 * int ff_mjpeg_escape_ff_neon(uint8_t *buf, int size);
 * x0=buf, w1=size
 *============================================================================*/
function ff_mjpeg_escape_ff_neon, export=1
        cmp             w1, #0
        b.le            .Lret0
        sxtw            x1, w1                      // size (64-bit)
        mov             x2, x0                      // ptr = buf
        mov             x3, x1                      // rem = size
        movi            v31.16b, #0xff
        movi            v30.4s, #0                  // 32-bit lane totals

        // Pass 1: 64 bytes/iter batched up to 60 iterations
        cmp             x3, #64
        b.lt            .Lp1_chk16
.Lp1_outer:
        movi            v29.16b, #0
        mov             w4, #60
.Lp1_inner64:
        ldp             q0, q1, [x2], #32
        ldp             q2, q3, [x2], #32
        cmeq            v0.16b, v0.16b, v31.16b
        cmeq            v1.16b, v1.16b, v31.16b
        cmeq            v2.16b, v2.16b, v31.16b
        cmeq            v3.16b, v3.16b, v31.16b
        sub             v29.16b, v29.16b, v0.16b
        sub             v29.16b, v29.16b, v1.16b
        sub             v29.16b, v29.16b, v2.16b
        sub             v29.16b, v29.16b, v3.16b
        sub             x3, x3, #64
        subs            w4, w4, #1
        b.eq            .Lp1_flush
        cmp             x3, #64
        b.ge            .Lp1_inner64
.Lp1_flush:
        uaddlp          v28.8h, v29.16b
        uadalp          v30.4s, v28.8h
        cmp             x3, #64
        b.ge            .Lp1_outer

.Lp1_chk16:
        movi            v29.16b, #0
        cmp             x3, #16
        b.lt            .Lp1_hsum
.Lp1_loop16:
        ldr             q0, [x2], #16
        cmeq            v0.16b, v0.16b, v31.16b
        sub             v29.16b, v29.16b, v0.16b
        sub             x3, x3, #16
        cmp             x3, #16
        b.ge            .Lp1_loop16
        uaddlp          v28.8h, v29.16b
        uadalp          v30.4s, v28.8h

.Lp1_hsum:
        addv            s30, v30.4s
        fmov            w4, s30                     // x4 = ff_count (zero-extended)
        cbz             x3, .Lp1_done
.Lp1_scalar:
        ldrb            w5, [x2], #1
        cmp             w5, #0xff
        cinc            x4, x4, eq
        subs            x3, x3, #1
        b.ne            .Lp1_scalar

.Lp1_done:
        cbz             x4, .Lret0

        // Pass 2: backwards SIMD copy + 0x00 insertion
        mov             w5, w4                      // orig_ff
        add             x6, x0, x1                  // src = buf + size
        add             x7, x6, x4                  // dst = src + ff_count
        add             x2, x0, #16                 // buf_plus_16
        mov             w11, #0x00ff

        cmp             x4, #16
        b.lt            .Lmed_chk
        cmp             x6, x2
        b.lo            .Lsc_tail

.Lfast_loop:
        ldur            q0, [x6, #-16]
        cmeq            v1.16b, v0.16b, v31.16b
        stur            q0, [x7, #-16]              // safe: ff_count >= 16 => dst-16 >= src
        umaxp           v2.16b, v1.16b, v1.16b
        fmov            x9, d2
        cbnz            x9, .Lfast_hit
        sub             x6, x6, #16
        sub             x7, x7, #16
        cmp             x6, x2
        b.hs            .Lfast_loop
        b               .Lsc_tail

.Lfast_hit:
        fmov            x9, v1.d[1]
        cbnz            x9, .Lfast_hi
        fmov            x9, d1
        clz             x10, x9
        lsr             x10, x10, #3
        add             x10, x10, #8
        b               .Lfast_gotn
.Lfast_hi:
        clz             x10, x9
        lsr             x10, x10, #3
.Lfast_gotn:
        sub             x7, x7, x10
        sub             x6, x6, x10
        sub             x6, x6, #1
        sturh           w11, [x7, #-2]
        sub             x7, x7, #2
        sub             x4, x4, #1
        cmp             x4, #16
        b.lt            .Lmed_chk
        cmp             x6, x2
        b.hs            .Lfast_loop
        b               .Lsc_tail

.Lmed_chk:
        cbz             x4, .Ldone
        cmp             x6, x2
        b.lo            .Lsc_tail
.Lmed_loop:
        ldur            q0, [x6, #-16]
        cmeq            v1.16b, v0.16b, v31.16b
        umaxp           v2.16b, v1.16b, v1.16b
        fmov            x9, d2
        cbnz            x9, .Lmed_hit
        stur            q0, [x7, #-16]              // safe: no 0xFF in chunk
        sub             x6, x6, #16
        sub             x7, x7, #16
        cmp             x6, x2
        b.hs            .Lmed_loop
        b               .Lsc_tail

.Lmed_hit:
        fmov            x9, v1.d[1]
        cbnz            x9, .Lmed_hi
        fmov            x9, d1
        clz             x10, x9
        lsr             x10, x10, #3
        add             x10, x10, #8
        b               .Lmed_gotn
.Lmed_hi:
        clz             x10, x9
        lsr             x10, x10, #3
.Lmed_gotn:
        cbz             x10, .Lmed_esc
.Lmed_cp:
        ldrb            w9, [x6, #-1]!
        strb            w9, [x7, #-1]!
        subs            x10, x10, #1
        b.ne            .Lmed_cp
.Lmed_esc:
        sub             x6, x6, #1
        sturh           w11, [x7, #-2]
        sub             x7, x7, #2
        sub             x4, x4, #1
        b               .Lmed_chk

.Lsc_tail:
        cbz             x4, .Ldone
.Lsc_loop:
        ldrb            w9, [x6, #-1]!
        cmp             w9, #0xff
        b.ne            .Lsc_notff
        strb            wzr, [x7, #-1]!
        sub             x4, x4, #1
.Lsc_notff:
        strb            w9, [x7, #-1]!
        cbnz            x4, .Lsc_loop

.Ldone:
        mov             w0, w5
        ret
.Lret0:
        mov             w0, #0
        ret
endfunc

/*=============================================================================
 * void ff_mjpeg_add_pred2_u16_neon(uint16_t *dst, const uint16_t *top,
 *                                  const int16_t *diff, int width, uint16_t mask);
 * x0=dst, x1=top, x2=diff, w3=width, w4=mask
 *============================================================================*/
function ff_mjpeg_add_pred2_u16_neon, export=1
        cmp             w3, #0
        b.le            9f
        dup             v30.8h, w4
        cmp             w3, #32
        b.lt            15f
1:
        ldp             q0, q1, [x1], #32
        ldp             q4, q5, [x1], #32
        ldp             q2, q3, [x2], #32
        ldp             q6, q7, [x2], #32
        add             v0.8h, v0.8h, v2.8h
        add             v1.8h, v1.8h, v3.8h
        add             v4.8h, v4.8h, v6.8h
        add             v5.8h, v5.8h, v7.8h
        and             v0.16b, v0.16b, v30.16b
        and             v1.16b, v1.16b, v30.16b
        and             v4.16b, v4.16b, v30.16b
        and             v5.16b, v5.16b, v30.16b
        stp             q0, q1, [x0], #32
        stp             q4, q5, [x0], #32
        sub             w3, w3, #32
        cmp             w3, #32
        b.ge            1b
15:
        cmp             w3, #16
        b.lt            2f
        ldp             q0, q1, [x1], #32
        ldp             q2, q3, [x2], #32
        add             v0.8h, v0.8h, v2.8h
        add             v1.8h, v1.8h, v3.8h
        and             v0.16b, v0.16b, v30.16b
        and             v1.16b, v1.16b, v30.16b
        stp             q0, q1, [x0], #32
        sub             w3, w3, #16
2:
        cmp             w3, #8
        b.lt            4f
        ldr             q0, [x1], #16
        ldr             q2, [x2], #16
        add             v0.8h, v0.8h, v2.8h
        and             v0.16b, v0.16b, v30.16b
        str             q0, [x0], #16
        sub             w3, w3, #8
4:
        cbz             w3, 9f
5:
        ldrh            w5, [x1], #2
        ldrh            w6, [x2], #2
        add             w5, w5, w6
        and             w5, w5, w4
        strh            w5, [x0], #2
        subs            w3, w3, #1
        b.ne            5b
9:
        ret
endfunc

/*=============================================================================
 * void ff_mjpeg_rct_to_{bgr24,abgr}_neon(uint8_t *dst, const uint16_t (*src)[4], int width);
 * x0=dst, x1=src, w2=width
 *============================================================================*/
.macro RCT_TO_OUT_NEON name, is_abgr
function ff_mjpeg_rct_to_\name\()_neon, export=1
        cmp             w2, #0
        b.le            9f
        cmp             w2, #16
        b.lt            15f
        mov             w3, #0x200
        dup             v30.8h, w3
1:
        ld4             {v0.8h, v1.8h, v2.8h, v3.8h}, [x1], #64
        ld4             {v4.8h, v5.8h, v6.8h, v7.8h}, [x1], #64
        add             v20.8h, v1.8h, v2.8h
        add             v21.8h, v5.8h, v6.8h
        sub             v20.8h, v20.8h, v30.8h
        sub             v21.8h, v21.8h, v30.8h
        sshr            v20.8h, v20.8h, #2
        sshr            v21.8h, v21.8h, #2
        sub             v0.8h, v0.8h, v20.8h        // G0
        sub             v4.8h, v4.8h, v21.8h        // G1
        add             v1.8h, v1.8h, v0.8h         // B0
        add             v5.8h, v5.8h, v4.8h         // B1
        add             v2.8h, v2.8h, v0.8h         // R0
        add             v6.8h, v6.8h, v4.8h         // R1
        xtn             v17.8b, v1.8h
        xtn2            v17.16b, v5.8h              // B[0..15]
        xtn             v18.8b, v0.8h
        xtn2            v18.16b, v4.8h              // G[0..15]
        xtn             v19.8b, v2.8h
        xtn2            v19.16b, v6.8h              // R[0..15]
.if \is_abgr
        xtn             v16.8b, v3.8h
        xtn2            v16.16b, v7.8h              // A[0..15]
        st4             {v16.16b, v17.16b, v18.16b, v19.16b}, [x0], #64
.else
        st3             {v17.16b, v18.16b, v19.16b}, [x0], #48
.endif
        sub             w2, w2, #16
        cmp             w2, #16
        b.ge            1b
15:
        cmp             w2, #8
        b.lt            2f
        mov             w3, #0x200
        dup             v30.8h, w3
        ld4             {v0.8h, v1.8h, v2.8h, v3.8h}, [x1], #64
        add             v4.8h, v1.8h, v2.8h
        sub             v4.8h, v4.8h, v30.8h
        sshr            v4.8h, v4.8h, #2
        sub             v0.8h, v0.8h, v4.8h
        add             v1.8h, v1.8h, v0.8h
        add             v2.8h, v2.8h, v0.8h
        xtn             v17.8b, v1.8h
        xtn             v18.8b, v0.8h
        xtn             v19.8b, v2.8h
.if \is_abgr
        xtn             v16.8b, v3.8h
        st4             {v16.8b, v17.8b, v18.8b, v19.8b}, [x0], #32
.else
        st3             {v17.8b, v18.8b, v19.8b}, [x0], #24
.endif
        sub             w2, w2, #8
2:
        cbz             w2, 9f
3:
        ldrh            w3, [x1]
        ldrh            w4, [x1, #2]
        ldrh            w5, [x1, #4]
        add             w6, w4, w5
        sub             w6, w6, #0x200
        asr             w6, w6, #2
        sub             w3, w3, w6                  // G
        add             w4, w4, w3                  // B
        add             w5, w5, w3                  // R
.if \is_abgr
        ldrh            w6, [x1, #6]
        strb            w6, [x0]
        strb            w4, [x0, #1]
        strb            w3, [x0, #2]
        strb            w5, [x0, #3]
        add             x0, x0, #4
.else
        strb            w4, [x0]
        strb            w3, [x0, #1]
        strb            w5, [x0, #2]
        add             x0, x0, #3
.endif
        add             x1, x1, #8
        subs            w2, w2, #1
        b.ne            3b
9:
        ret
endfunc
.endm

RCT_TO_OUT_NEON bgr24, 0
RCT_TO_OUT_NEON abgr,  1

/*=============================================================================
 * ljpeg_pred_{bgr24,bgra,bgr0}
 * void (uint16_t *diff_idx, uint16_t (*cur)[4], const uint16_t (*prev)[4],
 *       const uint8_t *src, int width, int pred)
 * x0=diff, x1=cur, x2=prev, x3=src, w4=width, w5=pred
 *============================================================================*/
.macro LJPEG_PRED_BGR_NEON name, stride, has_alpha
function ff_mjpeg_ljpeg_pred_\name\()_neon, export=1
        cmp             w4, #0
        b.le            9f

        // Pixel 0 (always predicted from prev[0])
        ldrb            w6, [x3]                    // B
        ldrb            w7, [x3, #1]                // G
        ldrb            w9, [x3, #2]                // R
        add             w10, w6, w9
        add             w10, w10, w7, lsl #1
        lsr             w10, w10, #2                // Y
        sub             w11, w6, w7
        add             w11, w11, #0x100            // Cb
        sub             w12, w9, w7
        add             w12, w12, #0x100            // Cr
.if \has_alpha
        ldrb            w13, [x3, #3]               // A
.else
        mov             w13, #0
.endif
        strh            w10, [x1]
        strh            w11, [x1, #2]
        strh            w12, [x1, #4]
        strh            w13, [x1, #6]

        // Seed last_cur lane 7 for pred == 1
        dup             v24.8h, w10
        dup             v25.8h, w11
        dup             v26.8h, w12
        dup             v27.8h, w13

        ldrh            w6, [x2]
        ldrh            w7, [x2, #2]
        ldrh            w9, [x2, #4]
        sub             w10, w10, w6
        add             w10, w10, #0x100
        and             w10, w10, #0x1ff
        sub             w11, w11, w7
        add             w11, w11, #0x100
        and             w11, w11, #0x1ff
        sub             w12, w12, w9
        add             w12, w12, #0x100
        and             w12, w12, #0x1ff
        strh            w10, [x0]
        strh            w11, [x0, #2]
        strh            w12, [x0, #4]
.if \has_alpha
        ldrh            w6, [x2, #6]
        sub             w13, w13, w6
        add             w13, w13, #0x100
        and             w13, w13, #0x1ff
        strh            w13, [x0, #6]
        add             x0, x0, #8
.else
        add             x0, x0, #6
.endif
        add             x1, x1, #8
        add             x2, x2, #8
        add             x3, x3, #\stride
        subs            w4, w4, #1
        b.eq            9f

        cmp             w4, #8
        b.lt            4f

        mov             w6, #0x100
        dup             v28.8h, w6
        mov             w6, #0x1ff
        dup             v29.8h, w6
        sub             x14, x2, #8                 // prev - 1 for pred == 3

1:
.if \stride == 3
        ld3             {v0.8b, v1.8b, v2.8b}, [x3], #24
        movi            v7.8h, #0
.else
        ld4             {v0.8b, v1.8b, v2.8b, v3.8b}, [x3], #32
.if \has_alpha
        uxtl            v7.8h, v3.8b                // A
.else
        movi            v7.8h, #0
.endif
.endif
        uxtl            v0.8h, v0.8b                // B
        uxtl            v1.8h, v1.8b                // G
        uxtl            v2.8h, v2.8b                // R

        add             v4.8h, v0.8h, v2.8h         // B + R
        add             v5.8h, v1.8h, v1.8h         // 2G
        add             v4.8h, v4.8h, v5.8h
        ushr            v4.8h, v4.8h, #2            // Y
        sub             v5.8h, v0.8h, v1.8h
        add             v5.8h, v5.8h, v28.8h        // Cb
        sub             v6.8h, v2.8h, v1.8h
        add             v6.8h, v6.8h, v28.8h        // Cr

        st4             {v4.8h, v5.8h, v6.8h, v7.8h}, [x1], #64

        cmp             w5, #1
        b.eq            2f
        cmp             w5, #2
        b.eq            3f
        // pred == 3 (topleft = prev[x-1])
        ld4             {v16.8h, v17.8h, v18.8h, v19.8h}, [x14], #64
        add             x2, x2, #64
        b               31f
2:      // pred == 1 (left)
        ext             v16.16b, v24.16b, v4.16b, #14
        ext             v17.16b, v25.16b, v5.16b, #14
        ext             v18.16b, v26.16b, v6.16b, #14
        ext             v19.16b, v27.16b, v7.16b, #14
        mov             v24.16b, v4.16b
        mov             v25.16b, v5.16b
        mov             v26.16b, v6.16b
        mov             v27.16b, v7.16b
        add             x2, x2, #64
        add             x14, x14, #64
        b               31f
3:      // pred == 2 (top)
        ld4             {v16.8h, v17.8h, v18.8h, v19.8h}, [x2], #64
        add             x14, x14, #64
31:
        sub             v4.8h, v4.8h, v16.8h
        sub             v5.8h, v5.8h, v17.8h
        sub             v6.8h, v6.8h, v18.8h
        add             v4.8h, v4.8h, v28.8h
        add             v5.8h, v5.8h, v28.8h
        add             v6.8h, v6.8h, v28.8h
        and             v4.16b, v4.16b, v29.16b
        and             v5.16b, v5.16b, v29.16b
        and             v6.16b, v6.16b, v29.16b
.if \has_alpha
        sub             v7.8h, v7.8h, v19.8h
        add             v7.8h, v7.8h, v28.8h
        and             v7.16b, v7.16b, v29.16b
        st4             {v4.8h, v5.8h, v6.8h, v7.8h}, [x0], #64
.else
        st3             {v4.8h, v5.8h, v6.8h}, [x0], #48
.endif
        sub             w4, w4, #8
        cmp             w4, #8
        b.ge            1b

4:
        cbz             w4, 9f
        cmp             w5, #1
        b.eq            5f
        cmp             w5, #2
        b.eq            6f
        sub             x2, x2, #8                  // pred 3: prev[x-1]
        b               6f
5:
        sub             x2, x1, #8                  // pred 1: cur[x-1]
6:
        ldrb            w6, [x3]
        ldrb            w7, [x3, #1]
        ldrb            w9, [x3, #2]
        add             w10, w6, w9
        add             w10, w10, w7, lsl #1
        lsr             w10, w10, #2
        sub             w11, w6, w7
        add             w11, w11, #0x100
        sub             w12, w9, w7
        add             w12, w12, #0x100
.if \has_alpha
        ldrb            w13, [x3, #3]
.else
        mov             w13, #0
.endif
        strh            w10, [x1]
        strh            w11, [x1, #2]
        strh            w12, [x1, #4]
        strh            w13, [x1, #6]

        ldrh            w6, [x2]
        ldrh            w7, [x2, #2]
        ldrh            w9, [x2, #4]
        sub             w10, w10, w6
        add             w10, w10, #0x100
        and             w10, w10, #0x1ff
        sub             w11, w11, w7
        add             w11, w11, #0x100
        and             w11, w11, #0x1ff
        sub             w12, w12, w9
        add             w12, w12, #0x100
        and             w12, w12, #0x1ff
        strh            w10, [x0]
        strh            w11, [x0, #2]
        strh            w12, [x0, #4]
.if \has_alpha
        ldrh            w6, [x2, #6]
        sub             w13, w13, w6
        add             w13, w13, #0x100
        and             w13, w13, #0x1ff
        strh            w13, [x0, #6]
        add             x0, x0, #8
.else
        add             x0, x0, #6
.endif
        add             x1, x1, #8
        add             x2, x2, #8
        add             x3, x3, #\stride
        subs            w4, w4, #1
        b.ne            6b
9:
        ret
endfunc
.endm

LJPEG_PRED_BGR_NEON bgr24, 3, 0
LJPEG_PRED_BGR_NEON bgra,  4, 1
LJPEG_PRED_BGR_NEON bgr0,  4, 0

/*=============================================================================
 * void ff_mjpeg_ljpeg_pred_yuv_neon(uint16_t *diff_idx, const uint8_t *cur,
 *                                   const uint8_t *prev, int width, int pred);
 * x0=dst, x1=cur, x2=prev, w3=width, w4=pred
 *============================================================================*/
function ff_mjpeg_ljpeg_pred_yuv_neon, export=1
        cmp             w3, #0
        b.le            9f
        ldrb            w5, [x1]
        cbz             x2, 10f
        ldrb            w6, [x2]
        sub             w5, w5, w6
        add             w5, w5, #256
        strh            w5, [x0], #2
        cmp             w4, #1
        b.eq            11f
        cmp             w4, #2
        b.eq            12f
        sub             x2, x2, #1                  // pred 3: prev - 1
        b               12f
10:
        add             w5, w5, #128
        strh            w5, [x0], #2
11:
        sub             x2, x1, #1                  // pred 1 / top row: cur - 1
12:
        add             x1, x1, #1
        add             x2, x2, #1
        subs            w3, w3, #1
        b.eq            9f

        mov             w5, #256
        dup             v30.8h, w5
        cmp             w3, #32
        b.lt            15f
1:
        ldp             q0, q4, [x1], #32
        ldp             q1, q5, [x2], #32
        usubl           v2.8h, v0.8b, v1.8b
        usubl2          v3.8h, v0.16b, v1.16b
        usubl           v6.8h, v4.8b, v5.8b
        usubl2          v7.8h, v4.16b, v5.16b
        add             v2.8h, v2.8h, v30.8h
        add             v3.8h, v3.8h, v30.8h
        add             v6.8h, v6.8h, v30.8h
        add             v7.8h, v7.8h, v30.8h
        stp             q2, q3, [x0], #32
        stp             q6, q7, [x0], #32
        sub             w3, w3, #32
        cmp             w3, #32
        b.ge            1b
15:
        cmp             w3, #16
        b.lt            2f
        ldr             q0, [x1], #16
        ldr             q1, [x2], #16
        usubl           v2.8h, v0.8b, v1.8b
        usubl2          v3.8h, v0.16b, v1.16b
        add             v2.8h, v2.8h, v30.8h
        add             v3.8h, v3.8h, v30.8h
        stp             q2, q3, [x0], #32
        sub             w3, w3, #16
2:
        cbz             w3, 9f
3:
        ldrb            w5, [x1], #1
        ldrb            w6, [x2], #1
        sub             w5, w5, w6
        add             w5, w5, #256
        strh            w5, [x0], #2
        subs            w3, w3, #1
        b.ne            3b
9:
        ret
endfunc

/*=============================================================================
 * uint64_t ff_mjpeg_zigzag_nz_mask_neon(int16_t zz[64], const int16_t block[64],
 *                                       const uint8_t perm[64], int last_index);
 * x0=zz, x1=block, x2=perm, w3=last_index
 *============================================================================*/
function ff_mjpeg_zigzag_nz_mask_neon, export=1
        cmp             w3, #0
        b.le            .Lzz_ret0
        cmp             w3, #63
        b.le            1f
        mov             w3, #63
1:
        ldp             q0, q1, [x1]
        ldp             q2, q3, [x1, #32]
        ldp             q4, q5, [x1, #64]
        ldp             q6, q7, [x1, #96]

        movrel          x4, mjpeg_neon_tables
        ldr             q31, [x4]                   // {1,2,4,8,16,32,64,128}
        movi            v29.8b, #1
        movi            v30.16b, #64

        mov             x5, #0                      // mask accumulator
        mov             w6, #0                      // bit shift (0, 8, 16, ...)
        mov             w7, w3                      // remaining = last_index
2:
        ldr             d16, [x2], #8
        shl             v16.8b, v16.8b, #1          // perm * 2
        add             v17.8b, v16.8b, v29.8b      // perm * 2 + 1
        zip1            v16.16b, v16.16b, v17.16b   // byte indices 0..127
        sub             v17.16b, v16.16b, v30.16b   // -64 for upper table
        tbl             v18.16b, {v0.16b, v1.16b, v2.16b, v3.16b}, v16.16b
        tbx             v18.16b, {v4.16b, v5.16b, v6.16b, v7.16b}, v17.16b
        str             q18, [x0], #16

        cmtst           v19.8h, v18.8h, v18.8h
        and             v19.16b, v19.16b, v31.16b
        addv            h19, v19.8h
        umov            w9, v19.h[0]
        lsl             x9, x9, x6
        orr             x5, x5, x9

        add             w6, w6, #8
        subs            w7, w7, #8
        b.ge            2b

        add             x4, x4, #16                 // pq_nz_mask
        ldr             x9, [x4, w3, uxtw #3]
        and             x0, x5, x9
        ret
.Lzz_ret0:
        mov             x0, #0
        ret
endfunc
