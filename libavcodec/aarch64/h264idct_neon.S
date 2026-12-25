/*
 * Copyright (c) 2008 Mans Rullgard <mans@mansr.com>
 * Copyright (c) 2013 Janne Grunau <janne-libav@jannau.net>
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
#include "neon.S"

function ff_h264_idct_add_neon, export=1
.L_ff_h264_idct_add_neon:
        AARCH64_VALID_CALL_TARGET
        ld1             {v0.4h, v1.4h, v2.4h, v3.4h},  [x1]
        movi            v30.8h, #0

        add             v4.4h,  v0.4h,  v2.4h
        sshr            v16.4h, v1.4h,  #1
        st1             {v30.8h},    [x1], #16
        sshr            v17.4h, v3.4h,  #1
        st1             {v30.8h},    [x1], #16
        sub             v5.4h,  v0.4h,  v2.4h
        sub             v6.4h,  v16.4h, v3.4h
        add             v7.4h,  v1.4h,  v17.4h
        add             v0.4h,  v4.4h,  v7.4h
        add             v1.4h,  v5.4h,  v6.4h
        sub             v2.4h,  v5.4h,  v6.4h
        sub             v3.4h,  v4.4h,  v7.4h

        transpose_4x4H  v0, v1, v2, v3, v4, v5, v6, v7

        add             v4.4h,  v0.4h,  v2.4h
        ld1             {v18.s}[0], [x0], x2
        sshr            v16.4h,  v3.4h,  #1
        sshr            v17.4h,  v1.4h,  #1
        ld1             {v18.s}[1], [x0], x2
        sub             v5.4h,  v0.4h,  v2.4h
        ld1             {v19.s}[1], [x0], x2
        add             v6.4h,  v16.4h, v1.4h
        ins             v4.d[1],  v5.d[0]
        sub             v7.4h,  v17.4h, v3.4h
        ld1             {v19.s}[0], [x0], x2
        ins             v6.d[1],  v7.d[0]
        sub             x0,  x0,  x2, lsl #2
        add             v0.8h,  v4.8h,  v6.8h
        sub             v1.8h,  v4.8h,  v6.8h

        srshr           v0.8h,  v0.8h,  #6
        srshr           v1.8h,  v1.8h,  #6

        uaddw           v0.8h,  v0.8h,  v18.8b
        uaddw           v1.8h,  v1.8h,  v19.8b

        sqxtun          v0.8b, v0.8h
        sqxtun          v1.8b, v1.8h

        st1             {v0.s}[0],  [x0], x2
        st1             {v0.s}[1],  [x0], x2
        st1             {v1.s}[1],  [x0], x2
        st1             {v1.s}[0],  [x0], x2

        sub             x1,  x1,  #32
        ret
endfunc

function ff_h264_idct_dc_add_neon, export=1
.L_ff_h264_idct_dc_add_neon:
        AARCH64_VALID_CALL_TARGET
        mov             w3,       #0
        ld1r            {v2.8h},  [x1]
        strh            w3,       [x1]
        srshr           v2.8h,  v2.8h,  #6
        ld1             {v0.s}[0],  [x0], x2
        ld1             {v0.s}[1],  [x0], x2
        uaddw           v3.8h,  v2.8h,  v0.8b
        ld1             {v1.s}[0],  [x0], x2
        ld1             {v1.s}[1],  [x0], x2
        uaddw           v4.8h,  v2.8h,  v1.8b
        sqxtun          v0.8b,  v3.8h
        sqxtun          v1.8b,  v4.8h
        sub             x0,  x0,  x2, lsl #2
        st1             {v0.s}[0],  [x0], x2
        st1             {v0.s}[1],  [x0], x2
        st1             {v1.s}[0],  [x0], x2
        st1             {v1.s}[1],  [x0], x2
        ret
endfunc

function ff_h264_idct_add16_neon, export=1
        mov             x12, x30
        mov             x6,  x0         // dest
        mov             x5,  x1         // block_offset
        mov             x1,  x2         // block
        mov             x9,  x3         // stride
        movrel          x7,  scan8
        mov             x10, #16
        movrel          x13, .L_ff_h264_idct_dc_add_neon
        movrel          x14, .L_ff_h264_idct_add_neon
1:      mov             x2,  x9
        ldrb            w3,  [x7], #1
        ldrsw           x0,  [x5], #4
        ldrb            w3,  [x4,  w3,  uxtw]
        subs            w3,  w3,  #1
        b.lt            2f
        ldrsh           w3,  [x1]
        add             x0,  x0,  x6
        ccmp            w3,  #0,  #4,  eq
        csel            x15, x13, x14, ne
        blr             x15
2:      subs            x10, x10, #1
        add             x1,  x1,  #32
        b.ne            1b
        ret             x12
endfunc

function ff_h264_idct_add16intra_neon, export=1
        mov             x12, x30
        mov             x6,  x0         // dest
        mov             x5,  x1         // block_offset
        mov             x1,  x2         // block
        mov             x9,  x3         // stride
        movrel          x7,  scan8
        mov             x10, #16
        movrel          x13, .L_ff_h264_idct_dc_add_neon
        movrel          x14, .L_ff_h264_idct_add_neon
1:      mov             x2,  x9
        ldrb            w3,  [x7], #1
        ldrsw           x0,  [x5], #4
        ldrb            w3,  [x4,  w3,  uxtw]
        add             x0,  x0,  x6
        cmp             w3,  #0
        ldrsh           w3,  [x1]
        csel            x15, x13, x14, eq
        ccmp            w3,  #0,  #0,  eq
        b.eq            2f
        blr             x15
2:      subs            x10, x10, #1
        add             x1,  x1,  #32
        b.ne            1b
        ret             x12
endfunc

function ff_h264_idct_add8_neon, export=1
        stp             x19, x20, [sp, #-0x40]!
        mov             x12, x30
        ldp             x6,  x15, [x0]          // dest[0], dest[1]
        add             x5,  x1,  #16*4         // block_offset
        add             x9,  x2,  #16*32        // block
        mov             x19, x3                 // stride
        movrel          x13, .L_ff_h264_idct_dc_add_neon
        movrel          x14, .L_ff_h264_idct_add_neon
        movrel          x7,  scan8, 16
        mov             x10, #0
        mov             x11, #16
1:      mov             x2,  x19
        ldrb            w3,  [x7, x10]          // scan8[i]
        ldrsw           x0,  [x5, x10, lsl #2]  // block_offset[i]
        ldrb            w3,  [x4, w3,  uxtw]    // nnzc[ scan8[i] ]
        add             x0,  x0,  x6            // block_offset[i] + dst[j-1]
        add             x1,  x9,  x10, lsl #5   // block + i * 16
        cmp             w3,  #0
        ldrsh           w3,  [x1]               // block[i*16]
        csel            x20, x13, x14, eq
        ccmp            w3,  #0,  #0,  eq
        b.eq            2f
        blr             x20
2:      add             x10, x10, #1
        cmp             x10, #4
        csel            x10, x11, x10, eq     // mov x10, #16
        csel            x6,  x15, x6,  eq
        cmp             x10, #20
        b.lt            1b
        ldp             x19, x20, [sp], #0x40
        ret             x12
endfunc

.macro  idct8x8_cols    pass
  .if \pass == 0
        va      .req    v18
        vb      .req    v30
        sshr            v18.8h, v26.8h, #1
        add             v16.8h, v24.8h, v28.8h
        ld1             {v30.8h, v31.8h}, [x1]
        st1             {v19.8h}, [x1],  #16
        st1             {v19.8h}, [x1],  #16
        sub             v17.8h,  v24.8h, v28.8h
        sshr            v19.8h,  v30.8h, #1
        sub             v18.8h,  v18.8h,  v30.8h
        add             v19.8h,  v19.8h,  v26.8h
  .else
        va      .req    v30
        vb      .req    v18
        sshr            v30.8h, v26.8h, #1
        sshr            v19.8h, v18.8h, #1
        add             v16.8h, v24.8h, v28.8h
        sub             v17.8h, v24.8h, v28.8h
        sub             v30.8h, v30.8h, v18.8h
        add             v19.8h, v19.8h, v26.8h
  .endif
        add             v26.8h, v17.8h, va.8h
        sub             v28.8h, v17.8h, va.8h
        add             v24.8h, v16.8h, v19.8h
        sub             vb.8h,  v16.8h, v19.8h
        sub             v16.8h, v29.8h, v27.8h
        add             v17.8h, v31.8h, v25.8h
        sub             va.8h,  v31.8h, v25.8h
        add             v19.8h, v29.8h, v27.8h
        sub             v16.8h, v16.8h, v31.8h
        sub             v17.8h, v17.8h, v27.8h
        add             va.8h,  va.8h,  v29.8h
        add             v19.8h, v19.8h, v25.8h
        sshr            v25.8h, v25.8h, #1
        sshr            v27.8h, v27.8h, #1
        sshr            v29.8h, v29.8h, #1
        sshr            v31.8h, v31.8h, #1
        sub             v16.8h, v16.8h, v31.8h
        sub             v17.8h, v17.8h, v27.8h
        add             va.8h,  va.8h,  v29.8h
        add             v19.8h, v19.8h, v25.8h
        sshr            v25.8h, v16.8h, #2
        sshr            v27.8h, v17.8h, #2
        sshr            v29.8h, va.8h,  #2
        sshr            v31.8h, v19.8h, #2
        sub             v19.8h, v19.8h, v25.8h
        sub             va.8h,  v27.8h, va.8h
        add             v17.8h, v17.8h, v29.8h
        add             v16.8h, v16.8h, v31.8h
  .if \pass == 0
        sub             v31.8h, v24.8h, v19.8h
        add             v24.8h, v24.8h, v19.8h
        add             v25.8h, v26.8h, v18.8h
        sub             v18.8h, v26.8h, v18.8h
        add             v26.8h, v28.8h, v17.8h
        add             v27.8h, v30.8h, v16.8h
        sub             v29.8h, v28.8h, v17.8h
        sub             v28.8h, v30.8h, v16.8h
  .else
        sub             v31.8h, v24.8h, v19.8h
        add             v24.8h, v24.8h, v19.8h
        add             v25.8h, v26.8h, v30.8h
        sub             v30.8h, v26.8h, v30.8h
        add             v26.8h, v28.8h, v17.8h
        sub             v29.8h, v28.8h, v17.8h
        add             v27.8h, v18.8h, v16.8h
        sub             v28.8h, v18.8h, v16.8h
  .endif
        .unreq          va
        .unreq          vb
.endm

function ff_h264_idct8_add_neon, export=1
.L_ff_h264_idct8_add_neon:
        AARCH64_VALID_CALL_TARGET
        movi            v19.8h,   #0
        ld1             {v24.8h, v25.8h}, [x1]
        st1             {v19.8h},  [x1],   #16
        st1             {v19.8h},  [x1],   #16
        ld1             {v26.8h, v27.8h}, [x1]
        st1             {v19.8h},  [x1],   #16
        st1             {v19.8h},  [x1],   #16
        ld1             {v28.8h, v29.8h}, [x1]
        st1             {v19.8h},  [x1],   #16
        st1             {v19.8h},  [x1],   #16

        idct8x8_cols    0
        transpose_8x8H  v24, v25, v26, v27, v28, v29, v18, v31, v6, v7
        idct8x8_cols    1

        mov             x3,  x0
        srshr           v24.8h, v24.8h, #6
        ld1             {v0.8b},     [x0], x2
        srshr           v25.8h, v25.8h, #6
        ld1             {v1.8b},     [x0], x2
        srshr           v26.8h, v26.8h, #6
        ld1             {v2.8b},     [x0], x2
        srshr           v27.8h, v27.8h, #6
        ld1             {v3.8b},     [x0], x2
        srshr           v28.8h, v28.8h, #6
        ld1             {v4.8b},     [x0], x2
        srshr           v29.8h, v29.8h, #6
        ld1             {v5.8b},     [x0], x2
        srshr           v30.8h, v30.8h, #6
        ld1             {v6.8b},     [x0], x2
        srshr           v31.8h, v31.8h, #6
        ld1             {v7.8b},     [x0], x2
        uaddw           v24.8h, v24.8h, v0.8b
        uaddw           v25.8h, v25.8h, v1.8b
        uaddw           v26.8h, v26.8h, v2.8b
        sqxtun          v0.8b,  v24.8h
        uaddw           v27.8h, v27.8h, v3.8b
        sqxtun          v1.8b,  v25.8h
        uaddw           v28.8h, v28.8h, v4.8b
        sqxtun          v2.8b,  v26.8h
        st1             {v0.8b},     [x3], x2
        uaddw           v29.8h, v29.8h, v5.8b
        sqxtun          v3.8b,  v27.8h
        st1             {v1.8b},     [x3], x2
        uaddw           v30.8h, v30.8h, v6.8b
        sqxtun          v4.8b,  v28.8h
        st1             {v2.8b},     [x3], x2
        uaddw           v31.8h, v31.8h, v7.8b
        sqxtun          v5.8b,  v29.8h
        st1             {v3.8b},     [x3], x2
        sqxtun          v6.8b,  v30.8h
        sqxtun          v7.8b,  v31.8h
        st1             {v4.8b},     [x3], x2
        st1             {v5.8b},     [x3], x2
        st1             {v6.8b},     [x3], x2
        st1             {v7.8b},     [x3], x2

        sub             x1,  x1,  #128
        ret
endfunc

function ff_h264_idct8_dc_add_neon, export=1
.L_ff_h264_idct8_dc_add_neon:
        AARCH64_VALID_CALL_TARGET
        mov             w3,       #0
        ld1r            {v31.8h}, [x1]
        strh            w3,       [x1]
        ld1             {v0.8b},  [x0], x2
        srshr           v31.8h, v31.8h, #6
        ld1             {v1.8b},     [x0], x2
        ld1             {v2.8b},     [x0], x2
        uaddw           v24.8h, v31.8h, v0.8b
        ld1             {v3.8b},     [x0], x2
        uaddw           v25.8h, v31.8h, v1.8b
        ld1             {v4.8b},     [x0], x2
        uaddw           v26.8h, v31.8h, v2.8b
        ld1             {v5.8b},     [x0], x2
        uaddw           v27.8h, v31.8h, v3.8b
        ld1             {v6.8b},     [x0], x2
        uaddw           v28.8h, v31.8h, v4.8b
        ld1             {v7.8b},     [x0], x2
        uaddw           v29.8h, v31.8h, v5.8b
        uaddw           v30.8h, v31.8h, v6.8b
        uaddw           v31.8h, v31.8h, v7.8b
        sqxtun          v0.8b,  v24.8h
        sqxtun          v1.8b,  v25.8h
        sqxtun          v2.8b,  v26.8h
        sqxtun          v3.8b,  v27.8h
        sub             x0,  x0,  x2, lsl #3
        st1             {v0.8b},     [x0], x2
        sqxtun          v4.8b,  v28.8h
        st1             {v1.8b},     [x0], x2
        sqxtun          v5.8b,  v29.8h
        st1             {v2.8b},     [x0], x2
        sqxtun          v6.8b,  v30.8h
        st1             {v3.8b},     [x0], x2
        sqxtun          v7.8b,  v31.8h
        st1             {v4.8b},     [x0], x2
        st1             {v5.8b},     [x0], x2
        st1             {v6.8b},     [x0], x2
        st1             {v7.8b},     [x0], x2
        ret
endfunc

function ff_h264_idct8_add4_neon, export=1
        mov             x12, x30
        mov             x6,  x0
        mov             x5,  x1
        mov             x1,  x2
        mov             x2,  x3
        movrel          x7,  scan8
        mov             w10, #16
        movrel          x13, .L_ff_h264_idct8_dc_add_neon
        movrel          x14, .L_ff_h264_idct8_add_neon
1:      ldrb            w9,  [x7], #4
        ldrsw           x0,  [x5], #16
        ldrb            w9,  [x4, w9, uxtw]
        subs            w9,  w9,  #1
        b.lt            2f
        ldrsh           w11,  [x1]
        add             x0,  x6,  x0
        ccmp            w11, #0,  #4,  eq
        csel            x15, x13, x14, ne
        blr             x15
2:      subs            w10, w10, #4
        add             x1,  x1,  #128
        b.ne            1b
        ret             x12
endfunc

const   scan8
        .byte           4+ 1*8, 5+ 1*8, 4+ 2*8, 5+ 2*8
        .byte           6+ 1*8, 7+ 1*8, 6+ 2*8, 7+ 2*8
        .byte           4+ 3*8, 5+ 3*8, 4+ 4*8, 5+ 4*8
        .byte           6+ 3*8, 7+ 3*8, 6+ 4*8, 7+ 4*8
        .byte           4+ 6*8, 5+ 6*8, 4+ 7*8, 5+ 7*8
        .byte           6+ 6*8, 7+ 6*8, 6+ 7*8, 7+ 7*8
        .byte           4+ 8*8, 5+ 8*8, 4+ 9*8, 5+ 9*8
        .byte           6+ 8*8, 7+ 8*8, 6+ 9*8, 7+ 9*8
        .byte           4+11*8, 5+11*8, 4+12*8, 5+12*8
        .byte           6+11*8, 7+11*8, 6+12*8, 7+12*8
        .byte           4+13*8, 5+13*8, 4+14*8, 5+14*8
        .byte           6+13*8, 7+13*8, 6+14*8, 7+14*8
endconst

/* ----------------------------------------------------------------------------
 * 10-bit H.264 IDCT 4x4 & 8x8 (int32_t dctcoef, uint16_t pixels in [0, 1023])
 * ---------------------------------------------------------------------------- */

function ff_h264_idct_add_neon_10, export=1
.L_ff_h264_idct_add_neon_10:
        AARCH64_VALID_CALL_TARGET
        ldp             q0,  q1,  [x1]
        ldp             q2,  q3,  [x1, #32]
        movi            v30.4s, #0
        stp             q30, q30, [x1]
        stp             q30, q30, [x1, #32]

        add             v4.4s,  v0.4s,  v2.4s           // z0 = b0 + b2
        sub             v5.4s,  v0.4s,  v2.4s           // z1 = b0 - b2
        sshr            v16.4s, v1.4s,  #1              // b1 >> 1
        sshr            v17.4s, v3.4s,  #1              // b3 >> 1
        sub             v6.4s,  v16.4s, v3.4s           // z2 = (b1>>1) - b3
        add             v7.4s,  v1.4s,  v17.4s          // z3 = b1 + (b3>>1)
        add             v0.4s,  v4.4s,  v7.4s
        add             v1.4s,  v5.4s,  v6.4s
        sub             v2.4s,  v5.4s,  v6.4s
        sub             v3.4s,  v4.4s,  v7.4s

        trn1            v4.4s,  v0.4s,  v1.4s
        trn2            v5.4s,  v0.4s,  v1.4s
        trn1            v6.4s,  v2.4s,  v3.4s
        trn2            v7.4s,  v2.4s,  v3.4s
        trn1            v0.2d,  v4.2d,  v6.2d
        trn2            v2.2d,  v4.2d,  v6.2d
        trn1            v1.2d,  v5.2d,  v7.2d
        trn2            v3.2d,  v5.2d,  v7.2d

        add             x3,  x0,  x2
        add             x16, x0,  x2,  lsl #1
        add             x17, x3,  x2,  lsl #1
        ldr             d18, [x0]
        ldr             d19, [x3]
        ldr             d20, [x16]
        ldr             d21, [x17]

        add             v4.4s,  v0.4s,  v2.4s
        sub             v5.4s,  v0.4s,  v2.4s
        sshr            v16.4s, v1.4s,  #1
        sshr            v17.4s, v3.4s,  #1
        sub             v6.4s,  v16.4s, v3.4s
        add             v7.4s,  v1.4s,  v17.4s
        mvni            v30.4h, #0xFC,  lsl #8          // 1023

        add             v0.4s,  v4.4s,  v7.4s
        add             v1.4s,  v5.4s,  v6.4s
        sub             v2.4s,  v5.4s,  v6.4s
        sub             v3.4s,  v4.4s,  v7.4s

        srshr           v0.4s,  v0.4s,  #6
        srshr           v1.4s,  v1.4s,  #6
        srshr           v2.4s,  v2.4s,  #6
        srshr           v3.4s,  v3.4s,  #6

        uaddw           v0.4s,  v0.4s,  v18.4h
        uaddw           v1.4s,  v1.4s,  v19.4h
        uaddw           v2.4s,  v2.4s,  v20.4h
        uaddw           v3.4s,  v3.4s,  v21.4h

        sqxtun          v0.4h,  v0.4s
        sqxtun          v1.4h,  v1.4s
        sqxtun          v2.4h,  v2.4s
        sqxtun          v3.4h,  v3.4s

        umin            v0.4h,  v0.4h,  v30.4h
        umin            v1.4h,  v1.4h,  v30.4h
        umin            v2.4h,  v2.4h,  v30.4h
        umin            v3.4h,  v3.4h,  v30.4h

        str             d0,  [x0]
        str             d1,  [x3]
        str             d2,  [x16]
        str             d3,  [x17]
        ret
endfunc

function ff_h264_idct_dc_add_neon_10, export=1
.L_ff_h264_idct_dc_add_neon_10:
        AARCH64_VALID_CALL_TARGET
        ldr             w3,  [x1]
        add             w3,  w3,  #32
        asr             w3,  w3,  #6
        str             wzr, [x1]
        mov             w16, #1023
        cmp             w3,  w16
        csel            w3,  w16, w3,  gt
        neg             w16, w16
        cmp             w3,  w16
        csel            w3,  w16, w3,  lt
        dup             v2.4h,  w3
        movi            v29.4h, #0
        mvni            v30.4h, #0xFC,  lsl #8          // 1023
        ldr             d0,  [x0]
        add             v0.4h,  v0.4h,  v2.4h
        smax            v0.4h,  v0.4h,  v29.4h
        smin            v0.4h,  v0.4h,  v30.4h
        str             d0,  [x0]
        add             x3,  x0,  x2
        add             x16, x3,  x2
        ldr             d0,  [x3]
        add             v0.4h,  v0.4h,  v2.4h
        smax            v0.4h,  v0.4h,  v29.4h
        smin            v0.4h,  v0.4h,  v30.4h
        str             d0,  [x3]
        ldr             d0,  [x16]
        add             v0.4h,  v0.4h,  v2.4h
        smax            v0.4h,  v0.4h,  v29.4h
        smin            v0.4h,  v0.4h,  v30.4h
        str             d0,  [x16]
        ldr             d0,  [x16, x2]
        add             v0.4h,  v0.4h,  v2.4h
        smax            v0.4h,  v0.4h,  v29.4h
        smin            v0.4h,  v0.4h,  v30.4h
        str             d0,  [x16, x2]
        ret
endfunc

function ff_h264_idct_add16_neon_10, export=1
        mov             x12, x30
        mov             x6,  x0         // dest
        mov             x5,  x1         // block_offset
        mov             x1,  x2         // block
        mov             x9,  x3         // stride
        movrel          x7,  scan8
        mov             x10, #16
        movrel          x13, .L_ff_h264_idct_dc_add_neon_10
        movrel          x14, .L_ff_h264_idct_add_neon_10
1:      mov             x2,  x9
        ldrb            w3,  [x7], #1
        ldrsw           x0,  [x5], #4
        ldrb            w3,  [x4,  w3,  uxtw]
        subs            w3,  w3,  #1
        b.lt            2f
        ldr             w3,  [x1]
        add             x0,  x0,  x6
        ccmp            w3,  #0,  #4,  eq
        csel            x15, x13, x14, ne
        blr             x15
2:      subs            x10, x10, #1
        add             x1,  x1,  #64
        b.ne            1b
        ret             x12
endfunc

function ff_h264_idct_add16intra_neon_10, export=1
        mov             x12, x30
        mov             x6,  x0         // dest
        mov             x5,  x1         // block_offset
        mov             x1,  x2         // block
        mov             x9,  x3         // stride
        movrel          x7,  scan8
        mov             x10, #16
        movrel          x13, .L_ff_h264_idct_dc_add_neon_10
        movrel          x14, .L_ff_h264_idct_add_neon_10
1:      mov             x2,  x9
        ldrb            w3,  [x7], #1
        ldrsw           x0,  [x5], #4
        ldrb            w3,  [x4,  w3,  uxtw]
        add             x0,  x0,  x6
        cmp             w3,  #0
        ldr             w3,  [x1]
        csel            x15, x13, x14, eq
        ccmp            w3,  #0,  #0,  eq
        b.eq            2f
        blr             x15
2:      subs            x10, x10, #1
        add             x1,  x1,  #64
        b.ne            1b
        ret             x12
endfunc

function ff_h264_idct_add8_neon_10, export=1
        stp             x19, x20, [sp, #-0x10]!
        mov             x12, x30
        ldp             x6,  x15, [x0]          // dest[0], dest[1]
        add             x5,  x1,  #16*4         // block_offset + 16
        add             x9,  x2,  #16*64        // block + 16*16*4
        mov             x19, x3                 // stride
        movrel          x13, .L_ff_h264_idct_dc_add_neon_10
        movrel          x14, .L_ff_h264_idct_add_neon_10
        movrel          x7,  scan8, 16
        mov             x10, #0
        mov             x11, #16
1:      mov             x2,  x19
        ldrb            w3,  [x7, x10]
        ldrsw           x0,  [x5, x10, lsl #2]
        ldrb            w3,  [x4, w3,  uxtw]
        add             x0,  x0,  x6
        add             x1,  x9,  x10, lsl #6
        cmp             w3,  #0
        ldr             w3,  [x1]
        csel            x20, x13, x14, eq
        ccmp            w3,  #0,  #0,  eq
        b.eq            2f
        blr             x20
2:      add             x10, x10, #1
        cmp             x10, #4
        csel            x10, x11, x10, eq
        csel            x6,  x15, x6,  eq
        cmp             x10, #20
        b.lt            1b
        ldp             x19, x20, [sp], #0x10
        ret             x12
endfunc

function ff_h264_idct_add8_422_neon_10, export=1
        stp             x19, x20, [sp, #-0x20]!
        stp             x21, x22, [sp, #0x10]
        mov             x12, x30
        ldp             x6,  x15, [x0]          // dest[0], dest[1]
        add             x5,  x1,  #16*4         // block_offset + 16
        add             x9,  x2,  #16*64        // block + 16*64
        mov             x19, x3                 // stride
        movrel          x13, .L_ff_h264_idct_dc_add_neon_10
        movrel          x14, .L_ff_h264_idct_add_neon_10
        movrel          x7,  scan8, 16
        // 4 groups of 4 blocks:
        // (U top: scan/off 0..3, blk 0..3), (U bot: scan/off 8..11, blk 4..7),
        // (V top: scan/off 16..19, blk 16..19), (V bot: scan/off 24..27, blk 20..23)
        mov             x21, #0                 // plane idx: 0=U, 1=V
10:     mov             x22, #0                 // half idx: 0=top, 1=bot
20:     lsl             x10, x21, #4            // 0 or 16
        add             x11, x10, x22, lsl #3   // scan/off base: 0, 8, 16, 24
        add             x10, x10, x22, lsl #2   // blk base: 0, 4, 16, 20
        mov             x8,  #4
1:      mov             x2,  x19
        ldrb            w3,  [x7, x11]
        ldrsw           x0,  [x5, x11, lsl #2]
        ldrb            w3,  [x4, w3,  uxtw]
        add             x0,  x0,  x6
        add             x1,  x9,  x10, lsl #6
        cmp             w3,  #0
        ldr             w3,  [x1]
        csel            x20, x13, x14, eq
        ccmp            w3,  #0,  #0,  eq
        b.eq            2f
        blr             x20
2:      add             x10, x10, #1
        add             x11, x11, #1
        subs            x8,  x8,  #1
        b.ne            1b
        add             x22, x22, #1
        cmp             x22, #2
        b.lt            20b
        mov             x6,  x15
        add             x21, x21, #1
        cmp             x21, #2
        b.lt            10b
        ldp             x21, x22, [sp, #0x10]
        ldp             x19, x20, [sp], #0x20
        ret             x12
endfunc

.macro  idct8x8_10_1d   r0, r1, r2, r3, r4, r5, r6, r7
        add             v24.4s, \r0\().4s, \r4\().4s    // a0 = r0 + r4
        sub             v25.4s, \r0\().4s, \r4\().4s    // a2 = r0 - r4
        sshr            v26.4s, \r2\().4s, #1
        sshr            v27.4s, \r6\().4s, #1
        sub             v26.4s, v26.4s, \r6\().4s       // a4 = (r2>>1) - r6
        add             v27.4s, v27.4s, \r2\().4s       // a6 = (r6>>1) + r2
        add             \r0\().4s, v24.4s, v27.4s       // b0
        sub             \r6\().4s, v24.4s, v27.4s       // b6
        add             \r2\().4s, v25.4s, v26.4s       // b2
        sub             \r4\().4s, v25.4s, v26.4s       // b4

        sub             v24.4s, \r5\().4s, \r3\().4s
        add             v25.4s, \r1\().4s, \r7\().4s
        sub             v26.4s, \r7\().4s, \r1\().4s
        add             v27.4s, \r3\().4s, \r5\().4s
        sshr            v28.4s, \r7\().4s, #1
        sshr            v29.4s, \r3\().4s, #1
        sshr            v30.4s, \r5\().4s, #1
        sshr            v31.4s, \r1\().4s, #1
        sub             v24.4s, v24.4s, \r7\().4s
        sub             v25.4s, v25.4s, \r3\().4s
        add             v26.4s, v26.4s, \r5\().4s
        add             v27.4s, v27.4s, \r1\().4s
        sub             v24.4s, v24.4s, v28.4s          // a1
        sub             v25.4s, v25.4s, v29.4s          // a3
        add             v26.4s, v26.4s, v30.4s          // a5
        add             v27.4s, v27.4s, v31.4s          // a7
        sshr            v28.4s, v27.4s, #2              // a7 >> 2
        sshr            v29.4s, v26.4s, #2              // a5 >> 2
        sshr            v30.4s, v25.4s, #2              // a3 >> 2
        sshr            v31.4s, v24.4s, #2              // a1 >> 2
        add             v24.4s, v24.4s, v28.4s          // b1
        add             v25.4s, v25.4s, v29.4s          // b3
        sub             v26.4s, v30.4s, v26.4s          // b5
        sub             v27.4s, v27.4s, v31.4s          // b7

        sub             \r7\().4s, \r0\().4s, v27.4s    // out7 = b0 - b7
        add             \r0\().4s, \r0\().4s, v27.4s    // out0 = b0 + b7
        add             \r1\().4s, \r2\().4s, v26.4s    // out1 = b2 + b5
        sub             v28.4s,    \r2\().4s, v26.4s    // out6 = b2 - b5
        add             \r2\().4s, \r4\().4s, v25.4s    // out2 = b4 + b3
        sub             \r5\().4s, \r4\().4s, v25.4s    // out5 = b4 - b3
        add             \r3\().4s, \r6\().4s, v24.4s    // out3 = b6 + b1
        sub             \r4\().4s, \r6\().4s, v24.4s    // out4 = b6 - b1
        mov             \r6\().16b, v28.16b
.endm

.macro  idct8_10_add_pair       rl0, rr0, rl1, rr1
        ldr             q24, [x0]
        ldr             q25, [x3]
        srshr           \rl0\().4s, \rl0\().4s, #6
        srshr           \rr0\().4s, \rr0\().4s, #6
        srshr           \rl1\().4s, \rl1\().4s, #6
        srshr           \rr1\().4s, \rr1\().4s, #6
        uaddw           \rl0\().4s, \rl0\().4s, v24.4h
        uaddw2          \rr0\().4s, \rr0\().4s, v24.8h
        uaddw           \rl1\().4s, \rl1\().4s, v25.4h
        uaddw2          \rr1\().4s, \rr1\().4s, v25.8h
        sqxtun          v24.4h, \rl0\().4s
        sqxtun2         v24.8h, \rr0\().4s
        sqxtun          v25.4h, \rl1\().4s
        sqxtun2         v25.8h, \rr1\().4s
        umin            v24.8h, v24.8h, v30.8h
        umin            v25.8h, v25.8h, v30.8h
        str             q24, [x0]
        str             q25, [x3]
.endm

function ff_h264_idct8_add_neon_10, export=1
.L_ff_h264_idct8_add_neon_10:
        AARCH64_VALID_CALL_TARGET
        movi            v30.4s, #0
        ldp             q0,  q16, [x1]
        ldp             q1,  q17, [x1, #32]
        ldp             q2,  q18, [x1, #64]
        ldp             q3,  q19, [x1, #96]
        ldp             q4,  q20, [x1, #128]
        ldp             q5,  q21, [x1, #160]
        ldp             q6,  q22, [x1, #192]
        ldp             q7,  q23, [x1, #224]

        stp             q30, q30, [x1]
        stp             q30, q30, [x1, #32]
        stp             q30, q30, [x1, #64]
        stp             q30, q30, [x1, #96]
        stp             q30, q30, [x1, #128]
        stp             q30, q30, [x1, #160]
        stp             q30, q30, [x1, #192]
        stp             q30, q30, [x1, #224]

        // Pass 1 (vertical) on left 4 cols (v0..v7) and right 4 cols (v16..v23)
        idct8x8_10_1d   v0,  v1,  v2,  v3,  v4,  v5,  v6,  v7
        idct8x8_10_1d   v16, v17, v18, v19, v20, v21, v22, v23

        // 8x8 32-bit transpose (TL in v0..v3, BL in v4..v7, TR in v16..v19, BR in v20..v23)
        trn1            v24.4s, v0.4s,  v1.4s
        trn2            v25.4s, v0.4s,  v1.4s
        trn1            v26.4s, v2.4s,  v3.4s
        trn2            v27.4s, v2.4s,  v3.4s
        trn1            v28.4s, v20.4s, v21.4s
        trn2            v29.4s, v20.4s, v21.4s
        trn1            v30.4s, v22.4s, v23.4s
        trn2            v31.4s, v22.4s, v23.4s
        trn1            v0.2d,  v24.2d, v26.2d
        trn2            v2.2d,  v24.2d, v26.2d
        trn1            v1.2d,  v25.2d, v27.2d
        trn2            v3.2d,  v25.2d, v27.2d
        trn1            v20.2d, v28.2d, v30.2d
        trn2            v22.2d, v28.2d, v30.2d
        trn1            v21.2d, v29.2d, v31.2d
        trn2            v23.2d, v29.2d, v31.2d

        // Swap-transpose BL (v4..v7) <-> TR (v16..v19) with zero moves
        trn1            v24.4s, v4.4s,  v5.4s
        trn2            v25.4s, v4.4s,  v5.4s
        trn1            v26.4s, v6.4s,  v7.4s
        trn2            v27.4s, v6.4s,  v7.4s
        trn1            v28.4s, v16.4s, v17.4s
        trn2            v29.4s, v16.4s, v17.4s
        trn1            v30.4s, v18.4s, v19.4s
        trn2            v31.4s, v18.4s, v19.4s
        trn1            v16.2d, v24.2d, v26.2d
        trn2            v18.2d, v24.2d, v26.2d
        trn1            v17.2d, v25.2d, v27.2d
        trn2            v19.2d, v25.2d, v27.2d
        trn1            v4.2d,  v28.2d, v30.2d
        trn2            v6.2d,  v28.2d, v30.2d
        trn1            v5.2d,  v29.2d, v31.2d
        trn2            v7.2d,  v29.2d, v31.2d

        // Pass 2 (horizontal) -> dst rows 0..7 left 4 cols in v0..v7, right 4 cols in v16..v23
        idct8x8_10_1d   v0,  v1,  v2,  v3,  v4,  v5,  v6,  v7
        idct8x8_10_1d   v16, v17, v18, v19, v20, v21, v22, v23

        mvni            v30.8h, #0xFC,  lsl #8          // 1023
        add             x3,  x0,  x2
        idct8_10_add_pair v0, v16, v1, v17
        add             x0,  x0,  x2, lsl #1
        add             x3,  x3,  x2, lsl #1
        idct8_10_add_pair v2, v18, v3, v19
        add             x0,  x0,  x2, lsl #1
        add             x3,  x3,  x2, lsl #1
        idct8_10_add_pair v4, v20, v5, v21
        add             x0,  x0,  x2, lsl #1
        add             x3,  x3,  x2, lsl #1
        idct8_10_add_pair v6, v22, v7, v23
        ret
endfunc

.macro  idct8_dc_10_pair
        ldr             q0,  [x0]
        ldr             q1,  [x3]
        add             v0.8h,  v0.8h,  v24.8h
        add             v1.8h,  v1.8h,  v24.8h
        smax            v0.8h,  v0.8h,  v29.8h
        smax            v1.8h,  v1.8h,  v29.8h
        smin            v0.8h,  v0.8h,  v30.8h
        smin            v1.8h,  v1.8h,  v30.8h
        str             q0,  [x0]
        str             q1,  [x3]
.endm

function ff_h264_idct8_dc_add_neon_10, export=1
.L_ff_h264_idct8_dc_add_neon_10:
        AARCH64_VALID_CALL_TARGET
        ldr             w3,  [x1]
        add             w3,  w3,  #32
        asr             w3,  w3,  #6
        str             wzr, [x1]
        mov             w16, #1023
        cmp             w3,  w16
        csel            w3,  w16, w3,  gt
        neg             w16, w16
        cmp             w3,  w16
        csel            w3,  w16, w3,  lt
        dup             v24.8h, w3
        movi            v29.8h, #0
        mvni            v30.8h, #0xFC,  lsl #8          // 1023
        add             x3,  x0,  x2
        idct8_dc_10_pair
        add             x0,  x0,  x2, lsl #1
        add             x3,  x3,  x2, lsl #1
        idct8_dc_10_pair
        add             x0,  x0,  x2, lsl #1
        add             x3,  x3,  x2, lsl #1
        idct8_dc_10_pair
        add             x0,  x0,  x2, lsl #1
        add             x3,  x3,  x2, lsl #1
        idct8_dc_10_pair
        ret
endfunc

function ff_h264_idct8_add4_neon_10, export=1
        mov             x12, x30
        mov             x6,  x0
        mov             x5,  x1
        mov             x1,  x2
        mov             x2,  x3
        movrel          x7,  scan8
        mov             w10, #16
        movrel          x13, .L_ff_h264_idct8_dc_add_neon_10
        movrel          x14, .L_ff_h264_idct8_add_neon_10
1:      ldrb            w9,  [x7], #4
        ldrsw           x0,  [x5], #16
        ldrb            w9,  [x4, w9, uxtw]
        subs            w9,  w9,  #1
        b.lt            2f
        ldr             w11, [x1]
        add             x0,  x6,  x0
        ccmp            w11, #0,  #4,  eq
        csel            x15, x13, x14, ne
        blr             x15
2:      subs            w10, w10, #4
        add             x1,  x1,  #256
        b.ne            1b
        ret             x12
endfunc
