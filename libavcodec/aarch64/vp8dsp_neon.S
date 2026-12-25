/*
 * VP8 NEON optimisations
 *
 * Copyright (c) 2010 Rob Clark <rob@ti.com>
 * Copyright (c) 2011 Mans Rullgard <mans@mansr.com>
 * Copyright (c) 2018 Magnus Röös <mla2.roos@gmail.com>
 * Copyright (c) 2019 Martin Storsjo <martin@martin.st>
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

function ff_vp8_luma_dc_wht_neon, export=1
        ld1             {v0.4h - v3.4h}, [x1]
        movi            v30.8h, #0

        add             v4.4h,  v0.4h,  v3.4h
        add             v6.4h,  v1.4h,  v2.4h
        st1             {v30.8h}, [x1], #16
        sub             v7.4h,  v1.4h,  v2.4h
        sub             v5.4h,  v0.4h,  v3.4h
        st1             {v30.8h}, [x1]
        add             v0.4h,  v4.4h,  v6.4h
        add             v1.4h,  v5.4h,  v7.4h
        sub             v2.4h,  v4.4h,  v6.4h
        sub             v3.4h,  v5.4h,  v7.4h

        movi            v16.4h, #3

        transpose_4x4H  v0, v1, v2, v3, v4, v5, v6, v7

        add             v0.4h,  v0.4h,  v16.4h

        add             v4.4h,  v0.4h,  v3.4h
        add             v6.4h,  v1.4h,  v2.4h
        sub             v7.4h,  v1.4h,  v2.4h
        sub             v5.4h,  v0.4h,  v3.4h
        add             v0.4h,  v4.4h,  v6.4h
        add             v1.4h,  v5.4h,  v7.4h
        sub             v2.4h,  v4.4h,  v6.4h
        sub             v3.4h,  v5.4h,  v7.4h

        sshr            v0.4h,  v0.4h,  #3
        sshr            v1.4h,  v1.4h,  #3
        sshr            v2.4h,  v2.4h,  #3
        sshr            v3.4h,  v3.4h,  #3

        mov             x3,  #32
        st1             {v0.h}[0],  [x0], x3
        st1             {v1.h}[0],  [x0], x3
        st1             {v2.h}[0],  [x0], x3
        st1             {v3.h}[0],  [x0], x3
        st1             {v0.h}[1],  [x0], x3
        st1             {v1.h}[1],  [x0], x3
        st1             {v2.h}[1],  [x0], x3
        st1             {v3.h}[1],  [x0], x3
        st1             {v0.h}[2],  [x0], x3
        st1             {v1.h}[2],  [x0], x3
        st1             {v2.h}[2],  [x0], x3
        st1             {v3.h}[2],  [x0], x3
        st1             {v0.h}[3],  [x0], x3
        st1             {v1.h}[3],  [x0], x3
        st1             {v2.h}[3],  [x0], x3
        st1             {v3.h}[3],  [x0], x3

        ret
endfunc

function ff_vp8_idct_add_neon, export=1
        ld1             {v0.8b - v3.8b},  [x1]
        mov             w4,  #20091
        movk            w4,  #35468/2, lsl #16
        dup             v4.2s, w4

        smull           v26.4s, v1.4h,  v4.h[0]
        smull           v27.4s, v3.4h,  v4.h[0]
        sqdmulh         v20.4h, v1.4h,  v4.h[1]
        sqdmulh         v23.4h, v3.4h,  v4.h[1]
        shrn            v21.4h, v26.4s, #16
        shrn            v22.4h, v27.4s, #16
        add             v21.4h, v21.4h, v1.4h
        add             v22.4h, v22.4h, v3.4h

        add             v16.4h,  v0.4h,   v2.4h
        sub             v17.4h,  v0.4h,   v2.4h

        add             v18.4h,  v21.4h,  v23.4h
        sub             v19.4h,  v20.4h,  v22.4h

        add             v0.4h,   v16.4h,  v18.4h
        add             v1.4h,   v17.4h,  v19.4h
        sub             v3.4h,   v16.4h,  v18.4h
        sub             v2.4h,   v17.4h,  v19.4h

        transpose_4x4H  v0, v1, v2, v3, v24, v5, v6, v7

        movi            v29.8h, #0
        smull           v26.4s,     v1.4h,  v4.h[0]
        st1             {v29.8h},   [x1],   #16
        smull           v27.4s,     v3.4h,  v4.h[0]
        st1             {v29.16b},  [x1]
        sqdmulh         v21.4h,     v1.4h,  v4.h[1]
        sqdmulh         v23.4h,     v3.4h,  v4.h[1]
        shrn            v20.4h,     v26.4s, #16
        shrn            v22.4h,     v27.4s, #16
        add             v20.4h,     v20.4h, v1.4h
        add             v22.4h,     v22.4h, v3.4h
        add             v16.4h,     v0.4h,  v2.4h
        sub             v17.4h,     v0.4h,  v2.4h

        add             v18.4h,     v20.4h, v23.4h
        ld1             {v24.s}[0], [x0],   x2
        sub             v19.4h, v21.4h, v22.4h
        ld1             {v25.s}[0], [x0],   x2
        add             v0.4h,      v16.4h, v18.4h
        add             v1.4h,      v17.4h, v19.4h
        ld1             {v26.s}[0], [x0],   x2
        sub             v3.4h,      v16.4h, v18.4h
        sub             v2.4h,      v17.4h, v19.4h
        ld1             {v27.s}[0], [x0],   x2
        srshr           v0.4h,      v0.4h,  #3
        srshr           v1.4h,      v1.4h,  #3
        srshr           v2.4h,      v2.4h,  #3
        srshr           v3.4h,      v3.4h,  #3

        sub             x0,  x0,  x2,  lsl #2

        transpose_4x4H  v0, v1, v2, v3, v5, v6, v7, v16

        uaddw           v0.8h,  v0.8h, v24.8b
        uaddw           v1.8h,  v1.8h, v25.8b
        uaddw           v2.8h,  v2.8h, v26.8b
        uaddw           v3.8h,  v3.8h, v27.8b
        sqxtun          v0.8b,  v0.8h
        sqxtun          v1.8b,  v1.8h
        sqxtun          v2.8b,  v2.8h
        sqxtun          v3.8b,  v3.8h

        st1             {v0.s}[0],  [x0], x2
        st1             {v1.s}[0],  [x0], x2
        st1             {v2.s}[0],  [x0], x2
        st1             {v3.s}[0],  [x0], x2

        ret
endfunc

function ff_vp8_idct_dc_add4uv_neon, export=1
        movi            v0.4h,  #0
        mov             x3,     #32
        ld1r            {v16.4h},  [x1]
        st1             {v0.h}[0], [x1], x3
        ld1r            {v17.4h},  [x1]
        st1             {v0.h}[0], [x1], x3
        ld1r            {v18.4h},  [x1]
        st1             {v0.h}[0], [x1], x3
        ld1r            {v19.4h},  [x1]
        st1             {v0.h}[0], [x1], x3
        ins             v16.d[1],  v17.d[0]
        ins             v18.d[1],  v19.d[0]
        mov             x3,  x0
        srshr           v16.8h,    v16.8h,  #3            // dc >>= 3
        ld1             {v0.8b},   [x0], x2
        srshr           v18.8h,    v18.8h,  #3
        ld1             {v1.8b},   [x0], x2
        uaddw           v20.8h,    v16.8h, v0.8b
        ld1             {v2.8b},   [x0], x2
        uaddw           v0.8h,     v16.8h, v1.8b
        ld1             {v3.8b},   [x0], x2
        uaddw           v22.8h,    v16.8h, v2.8b
        ld1             {v4.8b},   [x0], x2
        uaddw           v2.8h,     v16.8h, v3.8b
        ld1             {v5.8b},   [x0], x2
        uaddw           v24.8h,    v18.8h, v4.8b
        ld1             {v6.8b},   [x0], x2
        uaddw           v4.8h,     v18.8h, v5.8b
        ld1             {v7.8b},   [x0], x2
        uaddw           v26.8h,    v18.8h, v6.8b
        sqxtun          v20.8b,    v20.8h
        uaddw           v6.8h,     v18.8h, v7.8b
        sqxtun          v21.8b,    v0.8h
        sqxtun          v22.8b,    v22.8h
        st1             {v20.8b},  [x3], x2
        sqxtun          v23.8b,    v2.8h
        st1             {v21.8b},  [x3], x2
        sqxtun          v24.8b,    v24.8h
        st1             {v22.8b},  [x3], x2
        sqxtun          v25.8b,    v4.8h
        st1             {v23.8b},  [x3], x2
        sqxtun          v26.8b,    v26.8h
        st1             {v24.8b},  [x3], x2
        sqxtun          v27.8b,    v6.8h
        st1             {v25.8b},  [x3], x2
        st1             {v26.8b},  [x3], x2
        st1             {v27.8b},  [x3], x2

        ret
endfunc

function ff_vp8_idct_dc_add4y_neon, export=1
        movi            v0.16b,  #0
        mov             x3,  #32
        ld1r            {v16.4h},    [x1]
        st1             {v0.h}[0],   [x1], x3
        ld1r            {v17.4h},    [x1]
        st1             {v0.h}[0],   [x1], x3
        zip1            v16.2d,      v16.2d, v17.2d
        ld1r            {v18.4h},    [x1]
        st1             {v0.h}[0],   [x1], x3
        ld1r            {v19.4h},    [x1]
        st1             {v0.h}[0],   [x1], x3
        zip1            v18.2d,      v18.2d, v19.2d
        srshr           v16.8h,      v16.8h,  #3            // dc >>= 3
        ld1             {v0.16b},     [x0], x2
        srshr           v18.8h,       v18.8h,  #3
        ld1             {v1.16b},     [x0], x2
        uaddw           v20.8h,       v16.8h,  v0.8b
        ld1             {v2.16b},     [x0], x2
        uaddw2          v0.8h,        v18.8h,   v0.16b
        ld1             {v3.16b},     [x0], x2
        uaddw           v21.8h, v16.8h,  v1.8b
        uaddw2          v1.8h,  v18.8h,  v1.16b
        uaddw           v22.8h, v16.8h,  v2.8b
        uaddw2          v2.8h,  v18.8h,  v2.16b
        uaddw           v23.8h, v16.8h,  v3.8b
        uaddw2          v3.8h,  v18.8h,  v3.16b
        sub             x0,  x0,  x2,  lsl #2
        sqxtun          v20.8b,  v20.8h
        sqxtun2         v20.16b, v0.8h
        sqxtun          v21.8b,  v21.8h
        sqxtun2         v21.16b, v1.8h
        sqxtun          v22.8b,  v22.8h
        st1             {v20.16b},    [x0], x2
        sqxtun2         v22.16b, v2.8h
        st1             {v21.16b},    [x0], x2
        sqxtun          v23.8b,  v23.8h
        st1             {v22.16b},    [x0], x2
        sqxtun2         v23.16b, v3.8h
        st1             {v23.16b},    [x0], x2

        ret
endfunc

function ff_vp8_idct_dc_add_neon, export=1
        mov             w3,       #0
        ld1r            {v2.8h},  [x1]
        strh            w3,       [x1]
        srshr           v2.8h,  v2.8h,  #3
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

// Register layout:
//   P3..Q3 -> v0..v7
//   flim_E -> v22
//   flim_I -> v23
//   hev_thresh -> x5
//
.macro  vp8_loop_filter, inner=0, simple=0, hev_thresh
    .if \simple
        uabd            v17.16b, v3.16b,  v4.16b      // abs(P0-Q0)
        uabd            v23.16b, v2.16b,  v5.16b      // abs(P1-Q1)
        uqadd           v17.16b, v17.16b, v17.16b     // abs(P0-Q0) * 2
        ushr            v18.16b, v23.16b, #1          // abs(P1-Q1) / 2
        uqadd           v19.16b, v17.16b,  v18.16b    // (abs(P0-Q0)*2) + (abs(P1-Q1)/2)
        movi            v21.16b, #0x80
        cmhs            v16.16b, v22.16b, v19.16b    // (abs(P0-Q0)*2) + (abs(P1-Q1)/2) <= flim
    .else
        // calculate hev and normal_limit:
        uabd            v20.16b, v2.16b,  v3.16b      // abs(P1-P0)
        uabd            v21.16b, v5.16b,  v4.16b      // abs(Q1-Q0)
        uabd            v18.16b, v0.16b,  v1.16b      // abs(P3-P2)
        uabd            v19.16b, v1.16b,  v2.16b      // abs(P2-P1)
        cmhs            v16.16b, v23.16b, v20.16b     // abs(P1-P0) <= flim_I
        cmhs            v17.16b, v23.16b, v21.16b     // abs(Q1-Q0) <= flim_I
        cmhs            v18.16b, v23.16b, v18.16b     // abs(P3-P2) <= flim_I
        cmhs            v19.16b, v23.16b, v19.16b     // abs(P2-P1) <= flim_I
        and             v16.16b, v17.16b, v16.16b
        uabd            v17.16b, v7.16b,  v6.16b      // abs(Q3-Q2)
        and             v16.16b, v16.16b, v19.16b
        uabd            v19.16b, v6.16b,  v5.16b      // abs(Q2-Q1)
        and             v16.16b, v16.16b, v18.16b
        cmhs            v18.16b, v23.16b, v17.16b     // abs(Q3-Q2) <= flim_I
        cmhs            v19.16b, v23.16b, v19.16b     // abs(Q2-Q1) <= flim_I
        uabd            v17.16b, v3.16b,  v4.16b      // abs(P0-Q0)
        uabd            v23.16b, v2.16b,  v5.16b      // abs(P1-Q1)
        and             v16.16b, v16.16b, v18.16b
        uqadd           v17.16b, v17.16b, v17.16b     // abs(P0-Q0) * 2
        and             v16.16b, v16.16b, v19.16b
        ushr            v18.16b, v23.16b, #1          // abs(P1-Q1) / 2
        dup             v23.16b, \hev_thresh          // hev_thresh
        uqadd           v19.16b, v17.16b, v18.16b     // (abs(P0-Q0)*2) + (abs(P1-Q1)/2)
        cmhi            v20.16b, v20.16b, v23.16b     // abs(P1-P0) > hev_thresh
        cmhs            v19.16b, v22.16b, v19.16b     // (abs(P0-Q0)*2) + (abs(P1-Q1)/2) <= flim_E
        cmhi            v22.16b, v21.16b, v23.16b     // abs(Q1-Q0) > hev_thresh
        and             v16.16b, v16.16b, v19.16b
        movi            v21.16b, #0x80
        orr             v17.16b, v20.16b, v22.16b
    .endif

        // at this point:
        //   v16: normal_limit
        //   v17: hev

        // convert to signed value:
        eor             v3.16b, v3.16b, v21.16b           // PS0 = P0 ^ 0x80
        eor             v4.16b, v4.16b, v21.16b           // QS0 = Q0 ^ 0x80

        movi            v20.8h, #3
        ssubl           v18.8h, v4.8b,  v3.8b             // QS0 - PS0
        ssubl2          v19.8h, v4.16b, v3.16b            //   (widened to 16bit)
        eor             v2.16b, v2.16b, v21.16b           // PS1 = P1 ^ 0x80
        eor             v5.16b, v5.16b, v21.16b           // QS1 = Q1 ^ 0x80
        mul             v18.8h, v18.8h, v20.8h            // w = 3 * (QS0 - PS0)
        mul             v19.8h, v19.8h, v20.8h

        sqsub           v20.16b, v2.16b, v5.16b           // clamp(PS1-QS1)
        movi            v22.16b, #4
        movi            v23.16b, #3
    .if \inner
        and             v20.16b, v20.16b, v17.16b         // if(hev) w += clamp(PS1-QS1)
    .endif
        saddw           v18.8h,  v18.8h, v20.8b           // w += clamp(PS1-QS1)
        saddw2          v19.8h,  v19.8h, v20.16b
        sqxtn           v18.8b,  v18.8h                   // narrow result back into v18
        sqxtn2          v18.16b, v19.8h
    .if !\inner && !\simple
        eor             v1.16b,  v1.16b,  v21.16b         // PS2 = P2 ^ 0x80
        eor             v6.16b,  v6.16b,  v21.16b         // QS2 = Q2 ^ 0x80
    .endif
        and             v18.16b, v18.16b, v16.16b         // w &= normal_limit

        // registers used at this point..
        //   v0 -> P3  (don't corrupt)
        //   v1-v6 -> PS2-QS2
        //   v7 -> Q3  (don't corrupt)
        //   v17 -> hev
        //   v18 -> w
        //   v21 -> #0x80
        //   v22 -> #4
        //   v23 -> #3
        //   v16, v19, v29 -> unused
        //
        // filter_common:   is4tap==1
        //   c1 = clamp(w + 4) >> 3;
        //   c2 = clamp(w + 3) >> 3;
        //   Q0 = s2u(QS0 - c1);
        //   P0 = s2u(PS0 + c2);

    .if \simple
        sqadd           v19.16b, v18.16b, v22.16b           // c1 = clamp((w&hev)+4)
        sqadd           v20.16b, v18.16b, v23.16b           // c2 = clamp((w&hev)+3)
        sshr            v19.16b, v19.16b, #3                // c1 >>= 3
        sshr            v20.16b, v20.16b, #3                // c2 >>= 3
        sqsub           v4.16b,  v4.16b,  v19.16b           // QS0 = clamp(QS0-c1)
        sqadd           v3.16b,  v3.16b,  v20.16b           // PS0 = clamp(PS0+c2)
        eor             v4.16b,  v4.16b,  v21.16b           // Q0 = QS0 ^ 0x80
        eor             v3.16b,  v3.16b,  v21.16b           // P0 = PS0 ^ 0x80
        eor             v5.16b,  v5.16b,  v21.16b           // Q1 = QS1 ^ 0x80
        eor             v2.16b,  v2.16b,  v21.16b           // P1 = PS1 ^ 0x80
    .elseif \inner
        // the !is4tap case of filter_common, only used for inner blocks
        //   c3 = ((c1&~hev) + 1) >> 1;
        //   Q1 = s2u(QS1 - c3);
        //   P1 = s2u(PS1 + c3);
        sqadd           v19.16b, v18.16b, v22.16b           // c1 = clamp((w&hev)+4)
        sqadd           v20.16b, v18.16b, v23.16b           // c2 = clamp((w&hev)+3)
        sshr            v19.16b, v19.16b, #3                // c1 >>= 3
        sshr            v20.16b, v20.16b, #3                // c2 >>= 3
        sqsub           v4.16b,  v4.16b,  v19.16b           // QS0 = clamp(QS0-c1)
        sqadd           v3.16b,  v3.16b,  v20.16b           // PS0 = clamp(PS0+c2)
        bic             v19.16b, v19.16b, v17.16b           // c1 & ~hev
        eor             v4.16b,  v4.16b,  v21.16b           // Q0 = QS0 ^ 0x80
        srshr           v19.16b, v19.16b, #1                // c3 >>= 1
        eor             v3.16b,  v3.16b,  v21.16b           // P0 = PS0 ^ 0x80
        sqsub           v5.16b,  v5.16b,  v19.16b           // QS1 = clamp(QS1-c3)
        sqadd           v2.16b,  v2.16b,  v19.16b           // PS1 = clamp(PS1+c3)
        eor             v5.16b,  v5.16b,  v21.16b           // Q1 = QS1 ^ 0x80
        eor             v2.16b,  v2.16b,  v21.16b           // P1 = PS1 ^ 0x80
    .else
        and             v20.16b, v18.16b, v17.16b           // w & hev
        sqadd           v19.16b, v20.16b, v22.16b           // c1 = clamp((w&hev)+4)
        sqadd           v20.16b, v20.16b, v23.16b           // c2 = clamp((w&hev)+3)
        sshr            v19.16b, v19.16b, #3                // c1 >>= 3
        sshr            v20.16b, v20.16b, #3                // c2 >>= 3
        bic             v18.16b, v18.16b, v17.16b           // w &= ~hev
        sqsub           v4.16b,  v4.16b,  v19.16b           // QS0 = clamp(QS0-c1)
        sqadd           v3.16b,  v3.16b,  v20.16b           // PS0 = clamp(PS0+c2)

        // filter_mbedge:
        //   a = clamp((27*w + 63) >> 7);
        //   Q0 = s2u(QS0 - a);
        //   P0 = s2u(PS0 + a);
        //   a = clamp((18*w + 63) >> 7);
        //   Q1 = s2u(QS1 - a);
        //   P1 = s2u(PS1 + a);
        //   a = clamp((9*w + 63) >> 7);
        //   Q2 = s2u(QS2 - a);
        //   P2 = s2u(PS2 + a);
        movi            v17.8h,  #63
        sshll           v22.8h,  v18.8b, #3
        sshll2          v23.8h,  v18.16b, #3
        saddw           v22.8h,  v22.8h, v18.8b
        saddw2          v23.8h,  v23.8h, v18.16b
        add             v16.8h,  v17.8h, v22.8h
        add             v17.8h,  v17.8h, v23.8h           //  9*w + 63
        add             v19.8h,  v16.8h, v22.8h
        add             v20.8h,  v17.8h, v23.8h           // 18*w + 63
        add             v22.8h,  v19.8h, v22.8h
        add             v23.8h,  v20.8h, v23.8h           // 27*w + 63
        sqshrn          v16.8b,  v16.8h,  #7
        sqshrn2         v16.16b, v17.8h, #7              // clamp(( 9*w + 63)>>7)
        sqshrn          v19.8b,  v19.8h, #7
        sqshrn2         v19.16b, v20.8h, #7              // clamp((18*w + 63)>>7)
        sqshrn          v22.8b,  v22.8h, #7
        sqshrn2         v22.16b, v23.8h, #7              // clamp((27*w + 63)>>7)
        sqadd           v1.16b,  v1.16b,  v16.16b        // PS2 = clamp(PS2+a)
        sqsub           v6.16b,  v6.16b,  v16.16b        // QS2 = clamp(QS2-a)
        sqadd           v2.16b,  v2.16b,  v19.16b        // PS1 = clamp(PS1+a)
        sqsub           v5.16b,  v5.16b,  v19.16b        // QS1 = clamp(QS1-a)
        sqadd           v3.16b,  v3.16b,  v22.16b        // PS0 = clamp(PS0+a)
        sqsub           v4.16b,  v4.16b,  v22.16b        // QS0 = clamp(QS0-a)
        eor             v3.16b,  v3.16b,  v21.16b        // P0 = PS0 ^ 0x80
        eor             v4.16b,  v4.16b,  v21.16b        // Q0 = QS0 ^ 0x80
        eor             v2.16b,  v2.16b,  v21.16b        // P1 = PS1 ^ 0x80
        eor             v5.16b,  v5.16b,  v21.16b        // Q1 = QS1 ^ 0x80
        eor             v1.16b,  v1.16b,  v21.16b        // P2 = PS2 ^ 0x80
        eor             v6.16b,  v6.16b,  v21.16b        // Q2 = QS2 ^ 0x80
    .endif
.endm

.macro  vp8_v_loop_filter16 name, inner=0, simple=0
function ff_vp8_v_loop_filter16\name\()_neon, export=1
        sub             x0,  x0,  x1,  lsl #1+!\simple

        // Load pixels:
    .if !\simple
        ld1             {v0.16b},     [x0], x1 // P3
        ld1             {v1.16b},     [x0], x1 // P2
    .endif
        ld1             {v2.16b},     [x0], x1 // P1
        ld1             {v3.16b},     [x0], x1 // P0
        ld1             {v4.16b},     [x0], x1 // Q0
        ld1             {v5.16b},     [x0], x1 // Q1
    .if !\simple
        ld1             {v6.16b},     [x0], x1 // Q2
        ld1             {v7.16b},     [x0]     // Q3
        dup             v23.16b, w3                 // flim_I
    .endif
        dup             v22.16b, w2                 // flim_E

        vp8_loop_filter inner=\inner, simple=\simple, hev_thresh=w4

        // back up to P2:  dst -= stride * 6
        sub             x0,  x0,  x1,  lsl #2
    .if !\simple
        sub             x0,  x0,  x1,  lsl #1

        // Store pixels:
        st1             {v1.16b},     [x0], x1 // P2
    .endif
        st1             {v2.16b},     [x0], x1 // P1
        st1             {v3.16b},     [x0], x1 // P0
        st1             {v4.16b},     [x0], x1 // Q0
        st1             {v5.16b},     [x0], x1 // Q1
    .if !\simple
        st1             {v6.16b},     [x0]     // Q2
    .endif

        ret
endfunc
.endm

vp8_v_loop_filter16
vp8_v_loop_filter16 _inner,  inner=1
vp8_v_loop_filter16 _simple, simple=1

.macro  vp8_v_loop_filter8uv name, inner=0
function ff_vp8_v_loop_filter8uv\name\()_neon, export=1
        sub             x0,  x0,  x2,  lsl #2
        sub             x1,  x1,  x2,  lsl #2
        // Load pixels:
        ld1             {v0.d}[0],     [x0], x2  // P3
        ld1             {v0.d}[1],     [x1], x2  // P3
        ld1             {v1.d}[0],     [x0], x2  // P2
        ld1             {v1.d}[1],     [x1], x2  // P2
        ld1             {v2.d}[0],     [x0], x2  // P1
        ld1             {v2.d}[1],     [x1], x2  // P1
        ld1             {v3.d}[0],     [x0], x2  // P0
        ld1             {v3.d}[1],     [x1], x2  // P0
        ld1             {v4.d}[0],     [x0], x2  // Q0
        ld1             {v4.d}[1],     [x1], x2  // Q0
        ld1             {v5.d}[0],     [x0], x2  // Q1
        ld1             {v5.d}[1],     [x1], x2  // Q1
        ld1             {v6.d}[0],     [x0], x2  // Q2
        ld1             {v6.d}[1],     [x1], x2  // Q2
        ld1             {v7.d}[0],     [x0]      // Q3
        ld1             {v7.d}[1],     [x1]      // Q3

        dup             v22.16b, w3                 // flim_E
        dup             v23.16b, w4                 // flim_I

        vp8_loop_filter inner=\inner, hev_thresh=w5

        // back up to P2:  u,v -= stride * 6
        sub             x0,  x0,  x2,  lsl #2
        sub             x1,  x1,  x2,  lsl #2
        sub             x0,  x0,  x2,  lsl #1
        sub             x1,  x1,  x2,  lsl #1

        // Store pixels:

        st1             {v1.d}[0],     [x0], x2  // P2
        st1             {v1.d}[1],     [x1], x2  // P2
        st1             {v2.d}[0],     [x0], x2  // P1
        st1             {v2.d}[1],     [x1], x2  // P1
        st1             {v3.d}[0],     [x0], x2  // P0
        st1             {v3.d}[1],     [x1], x2  // P0
        st1             {v4.d}[0],     [x0], x2  // Q0
        st1             {v4.d}[1],     [x1], x2  // Q0
        st1             {v5.d}[0],     [x0], x2  // Q1
        st1             {v5.d}[1],     [x1], x2  // Q1
        st1             {v6.d}[0],     [x0]      // Q2
        st1             {v6.d}[1],     [x1]      // Q2

        ret
endfunc
.endm

vp8_v_loop_filter8uv
vp8_v_loop_filter8uv _inner, inner=1

.macro  vp8_h_loop_filter16 name, inner=0, simple=0
function ff_vp8_h_loop_filter16\name\()_neon, export=1

        sub             x0,  x0,  #4
        // Load pixels:
        ld1             {v0.d}[0], [x0], x1
        ld1             {v1.d}[0], [x0], x1
        ld1             {v2.d}[0], [x0], x1
        ld1             {v3.d}[0], [x0], x1
        ld1             {v4.d}[0], [x0], x1
        ld1             {v5.d}[0], [x0], x1
        ld1             {v6.d}[0], [x0], x1
        ld1             {v7.d}[0], [x0], x1
        ld1             {v0.d}[1], [x0], x1
        ld1             {v1.d}[1], [x0], x1
        ld1             {v2.d}[1], [x0], x1
        ld1             {v3.d}[1], [x0], x1
        ld1             {v4.d}[1], [x0], x1
        ld1             {v5.d}[1], [x0], x1
        ld1             {v6.d}[1], [x0], x1
        ld1             {v7.d}[1], [x0], x1

        transpose_8x16B v0,  v1,  v2,  v3,  v4,  v5,  v6,  v7, v30, v31

        dup             v22.16b, w2                 // flim_E
    .if !\simple
        dup             v23.16b, w3                 // flim_I
    .endif

        vp8_loop_filter inner=\inner, simple=\simple, hev_thresh=w4

        sub             x0,  x0,  x1, lsl #4    // backup 16 rows

        transpose_8x16B v0,  v1,  v2,  v3,  v4,  v5,  v6,  v7, v30, v31

        // Store pixels:
        st1             {v0.d}[0], [x0], x1
        st1             {v1.d}[0], [x0], x1
        st1             {v2.d}[0], [x0], x1
        st1             {v3.d}[0], [x0], x1
        st1             {v4.d}[0], [x0], x1
        st1             {v5.d}[0], [x0], x1
        st1             {v6.d}[0], [x0], x1
        st1             {v7.d}[0], [x0], x1
        st1             {v0.d}[1], [x0], x1
        st1             {v1.d}[1], [x0], x1
        st1             {v2.d}[1], [x0], x1
        st1             {v3.d}[1], [x0], x1
        st1             {v4.d}[1], [x0], x1
        st1             {v5.d}[1], [x0], x1
        st1             {v6.d}[1], [x0], x1
        st1             {v7.d}[1], [x0]

        ret
endfunc
.endm

vp8_h_loop_filter16
vp8_h_loop_filter16 _inner,  inner=1
vp8_h_loop_filter16 _simple, simple=1

.macro  vp8_h_loop_filter8uv name, inner=0
function ff_vp8_h_loop_filter8uv\name\()_neon, export=1
        sub             x0,  x0,  #4
        sub             x1,  x1,  #4

        // Load pixels:
        ld1             {v0.d}[0],     [x0], x2 // load u
        ld1             {v0.d}[1],     [x1], x2 // load v
        ld1             {v1.d}[0],     [x0], x2
        ld1             {v1.d}[1],     [x1], x2
        ld1             {v2.d}[0],     [x0], x2
        ld1             {v2.d}[1],     [x1], x2
        ld1             {v3.d}[0],     [x0], x2
        ld1             {v3.d}[1],     [x1], x2
        ld1             {v4.d}[0],     [x0], x2
        ld1             {v4.d}[1],     [x1], x2
        ld1             {v5.d}[0],     [x0], x2
        ld1             {v5.d}[1],     [x1], x2
        ld1             {v6.d}[0],     [x0], x2
        ld1             {v6.d}[1],     [x1], x2
        ld1             {v7.d}[0],     [x0], x2
        ld1             {v7.d}[1],     [x1], x2

        transpose_8x16B v0,  v1,  v2,  v3,  v4,  v5,  v6,  v7, v30, v31

        dup             v22.16b, w3                 // flim_E
        dup             v23.16b, w4                 // flim_I

        vp8_loop_filter inner=\inner, hev_thresh=w5

        sub             x0,  x0,  x2, lsl #3    // backup u 8 rows
        sub             x1,  x1,  x2, lsl #3    // backup v 8 rows

        transpose_8x16B v0,  v1,  v2,  v3,  v4,  v5,  v6,  v7, v30, v31

        // Store pixels:
        st1             {v0.d}[0],     [x0], x2 // load u
        st1             {v0.d}[1],     [x1], x2 // load v
        st1             {v1.d}[0],     [x0], x2
        st1             {v1.d}[1],     [x1], x2
        st1             {v2.d}[0],     [x0], x2
        st1             {v2.d}[1],     [x1], x2
        st1             {v3.d}[0],     [x0], x2
        st1             {v3.d}[1],     [x1], x2
        st1             {v4.d}[0],     [x0], x2
        st1             {v4.d}[1],     [x1], x2
        st1             {v5.d}[0],     [x0], x2
        st1             {v5.d}[1],     [x1], x2
        st1             {v6.d}[0],     [x0], x2
        st1             {v6.d}[1],     [x1], x2
        st1             {v7.d}[0],     [x0]
        st1             {v7.d}[1],     [x1]

        ret

endfunc
.endm

vp8_h_loop_filter8uv
vp8_h_loop_filter8uv _inner, inner=1


function ff_put_vp8_pixels16_neon, export=1
1:
        subs            w4, w4, #4
        ld1             {v0.16b},     [x2], x3
        ld1             {v1.16b},     [x2], x3
        ld1             {v2.16b},     [x2], x3
        ld1             {v3.16b},     [x2], x3
        st1             {v0.16b},     [x0], x1
        st1             {v1.16b},     [x0], x1
        st1             {v2.16b},     [x0], x1
        st1             {v3.16b},     [x0], x1
        b.gt            1b
        ret
endfunc

function ff_put_vp8_pixels8_neon, export=1
1:
        subs            w4, w4, #4
        ld1             {v0.8b},   [x2], x3
        ld1             {v0.d}[1], [x2], x3
        ld1             {v1.8b},   [x2], x3
        ld1             {v1.d}[1], [x2], x3
        st1             {v0.8b},   [x0], x1
        st1             {v0.d}[1], [x0], x1
        st1             {v1.8b},   [x0], x1
        st1             {v1.d}[1], [x0], x1
        b.gt            1b
        ret
endfunc

/* 4/6-tap 8th-pel MC (byte-domain umull/umlal/umlsl, sliding window, fused 1-pass HV) */

// Unsigned filter magnitudes (index 0..7, 8 bytes/entry):
//   6-tap signs: [+, -, +, +, -, +]   (f0, -f1, f2, f3, -f4, f5)
//   4-tap signs:    [-, +, +, -]      (-f1, f2, f3, -f4)
// Overflow proof (all phases 1..7, all uint8_t inputs 0..255):
//   6-tap: A = f2*s2 + f0*s0 - f1*s1 in [-4080, +31365] c int16_t
//          B = f3*s3 + f5*s5 - f4*s4 in [-4080, +31365] c int16_t
//          A + B >= -8160 > -32768; positive saturation in sqadd(A, B) at +32767
//          yields sqrshrun(+32767, #7) = 255 == av_clip_uint8((sum + 64) >> 7).
//   4-tap: A = f2*s1 - f1*s0, B = f3*s2 - f4*s3 in [-4080, +31365] c int16_t.
const   subpel_filters_u8, align=4
        .byte     0,   0, 128,   0,   0,   0,   0,   0
        .byte     0,   6, 123,  12,   1,   0,   0,   0
        .byte     2,  11, 108,  36,   8,   1,   0,   0
        .byte     0,   9,  93,  50,   6,   0,   0,   0
        .byte     3,  16,  77,  77,  16,   3,   0,   0
        .byte     0,   6,  50,  93,   9,   0,   0,   0
        .byte     1,   8,  36, 108,  11,   2,   0,   0
        .byte     0,   1,  12, 123,   6,   0,   0,   0
endconst

.macro  vp8_load_f6 ptr, f0, f1, f2, f3, f4, f5
        ld1             {\f0\().8b}, [\ptr]
        dup             \f1\().16b, \f0\().b[1]
        dup             \f2\().16b, \f0\().b[2]
        dup             \f3\().16b, \f0\().b[3]
        dup             \f4\().16b, \f0\().b[4]
        dup             \f5\().16b, \f0\().b[5]
        dup             \f0\().16b, \f0\().b[0]
.endm

.macro  vp8_load_f4 ptr, f1, f2, f3, f4
        ld1             {\f1\().8b}, [\ptr]
        dup             \f2\().16b, \f1\().b[2]
        dup             \f3\().16b, \f1\().b[3]
        dup             \f4\().16b, \f1\().b[4]
        dup             \f1\().16b, \f1\().b[1]
.endm

// 16-pixel horizontal 6-tap filter via 6 unaligned 16B loads [ptr+0..5] (21B total, 0 OOB)
// Uses v0..v5 (fh[0..5]), scratch v26..v31. Zero ext ops -> shifts addressing to load pipes.
.macro  vp8_epel16_h6_load dst, ptr
        ldur            q30, [\ptr, #2]
        ldur            q31, [\ptr, #3]
        umull           v26.8h, v30.8b,  v2.8b
        umull2          v27.8h, v30.16b, v2.16b
        umull           v28.8h, v31.8b,  v3.8b
        umull2          v29.8h, v31.16b, v3.16b
        ldr             q30, [\ptr]
        ldur            q31, [\ptr, #5]
        umlal           v26.8h, v30.8b,  v0.8b
        umlal2          v27.8h, v30.16b, v0.16b
        umlal           v28.8h, v31.8b,  v5.8b
        umlal2          v29.8h, v31.16b, v5.16b
        ldur            q30, [\ptr, #1]
        ldur            q31, [\ptr, #4]
        umlsl           v26.8h, v30.8b,  v1.8b
        umlsl2          v27.8h, v30.16b, v1.16b
        umlsl           v28.8h, v31.8b,  v4.8b
        umlsl2          v29.8h, v31.16b, v4.16b
        sqadd           v26.8h, v26.8h, v28.8h
        sqadd           v27.8h, v27.8h, v29.8h
        sqrshrun        \dst\().8b,  v26.8h, #7
        sqrshrun2       \dst\().16b, v27.8h, #7
.endm

// 8-pixel horizontal 6-tap filter via 6 unaligned 8B loads [ptr+0..5] (13B total, 0 OOB)
// Uses v0..v5, scratch v26, v28, v30, v31. Output in dst.8b.
.macro  vp8_epel8_h6_load dst, ptr
        ldur            d30, [\ptr, #2]
        ldur            d31, [\ptr, #3]
        umull           v26.8h, v30.8b, v2.8b
        umull           v28.8h, v31.8b, v3.8b
        ldr             d30, [\ptr]
        ldur            d31, [\ptr, #5]
        umlal           v26.8h, v30.8b, v0.8b
        umlal           v28.8h, v31.8b, v5.8b
        ldur            d30, [\ptr, #1]
        ldur            d31, [\ptr, #4]
        umlsl           v26.8h, v30.8b, v1.8b
        umlsl           v28.8h, v31.8b, v4.8b
        sqadd           v26.8h, v26.8h, v28.8h
        sqrshrun        \dst\().8b, v26.8h, #7
.endm

// 8-pixel horizontal 4-tap filter via 4 unaligned 8B loads [ptr+0..3] (11B total, 0 OOB)
// Uses v1..v4, scratch v26, v28, v30, v31. Output in dst.8b.
.macro  vp8_epel8_h4_load dst, ptr
        ldur            d30, [\ptr, #1]
        ldur            d31, [\ptr, #2]
        umull           v26.8h, v30.8b, v2.8b
        umull           v28.8h, v31.8b, v3.8b
        ldr             d30, [\ptr]
        ldur            d31, [\ptr, #3]
        umlsl           v26.8h, v30.8b, v1.8b
        umlsl           v28.8h, v31.8b, v4.8b
        sqadd           v26.8h, v26.8h, v28.8h
        sqrshrun        \dst\().8b, v26.8h, #7
.endm

// Packed 2-rows-at-once 4-pixel horizontal 6-tap filter via unaligned 4B loads (9B/row, 0 OOB)
// Uses v0..v5, scratch v26, v28, v30, v31. Output: dst.8b = [row0 (4B) | row1 (4B)].
.macro  vp8_epel4x2_h6_load dst, p0, p1
        ldur            s30, [\p0, #2]
        ldur            s31, [\p1, #2]
        ins             v30.s[1], v31.s[0]
        umull           v26.8h, v30.8b, v2.8b
        ldur            s30, [\p0, #3]
        ldur            s31, [\p1, #3]
        ins             v30.s[1], v31.s[0]
        umull           v28.8h, v30.8b, v3.8b
        ldr             s30, [\p0]
        ldr             s31, [\p1]
        ins             v30.s[1], v31.s[0]
        umlal           v26.8h, v30.8b, v0.8b
        ldur            s30, [\p0, #5]
        ldur            s31, [\p1, #5]
        ins             v30.s[1], v31.s[0]
        umlal           v28.8h, v30.8b, v5.8b
        ldur            s30, [\p0, #1]
        ldur            s31, [\p1, #1]
        ins             v30.s[1], v31.s[0]
        umlsl           v26.8h, v30.8b, v1.8b
        ldur            s30, [\p0, #4]
        ldur            s31, [\p1, #4]
        ins             v30.s[1], v31.s[0]
        umlsl           v28.8h, v30.8b, v4.8b
        sqadd           v26.8h, v26.8h, v28.8h
        sqrshrun        \dst\().8b, v26.8h, #7
.endm

// Single-row 4-pixel horizontal 6-tap filter via unaligned 4B loads (9B total, 0 OOB)
.macro  vp8_epel4x1_h6_load dst, ptr
        ldur            s30, [\ptr, #2]
        ldur            s31, [\ptr, #3]
        umull           v26.8h, v30.8b, v2.8b
        umull           v28.8h, v31.8b, v3.8b
        ldr             s30, [\ptr]
        ldur            s31, [\ptr, #5]
        umlal           v26.8h, v30.8b, v0.8b
        umlal           v28.8h, v31.8b, v5.8b
        ldur            s30, [\ptr, #1]
        ldur            s31, [\ptr, #4]
        umlsl           v26.8h, v30.8b, v1.8b
        umlsl           v28.8h, v31.8b, v4.8b
        sqadd           v26.8h, v26.8h, v28.8h
        sqrshrun        \dst\().8b, v26.8h, #7
.endm

// Packed 2-rows-at-once 4-pixel horizontal 4-tap filter via unaligned 4B loads (7B/row, 0 OOB)
.macro  vp8_epel4x2_h4_load dst, p0, p1
        ldur            s30, [\p0, #1]
        ldur            s31, [\p1, #1]
        ins             v30.s[1], v31.s[0]
        umull           v26.8h, v30.8b, v2.8b
        ldur            s30, [\p0, #2]
        ldur            s31, [\p1, #2]
        ins             v30.s[1], v31.s[0]
        umull           v28.8h, v30.8b, v3.8b
        ldr             s30, [\p0]
        ldr             s31, [\p1]
        ins             v30.s[1], v31.s[0]
        umlsl           v26.8h, v30.8b, v1.8b
        ldur            s30, [\p0, #3]
        ldur            s31, [\p1, #3]
        ins             v30.s[1], v31.s[0]
        umlsl           v28.8h, v30.8b, v4.8b
        sqadd           v26.8h, v26.8h, v28.8h
        sqrshrun        \dst\().8b, v26.8h, #7
.endm

// Single-row 4-pixel horizontal 4-tap filter via unaligned 4B loads (7B total, 0 OOB)
.macro  vp8_epel4x1_h4_load dst, ptr
        ldur            s30, [\ptr, #1]
        ldur            s31, [\ptr, #2]
        umull           v26.8h, v30.8b, v2.8b
        umull           v28.8h, v31.8b, v3.8b
        ldr             s30, [\ptr]
        ldur            s31, [\ptr, #3]
        umlsl           v26.8h, v30.8b, v1.8b
        umlsl           v28.8h, v31.8b, v4.8b
        sqadd           v26.8h, v26.8h, v28.8h
        sqrshrun        \dst\().8b, v26.8h, #7
.endm

// 16-pixel vertical 6-tap filter: scratch v26..v29, output in dst.16b
.macro  vp8_epel16_v6_u8 dst, r0, r1, r2, r3, r4, r5, f0, f1, f2, f3, f4, f5
        umull           v26.8h, \r2\().8b,  \f2\().8b
        umull2          v27.8h, \r2\().16b, \f2\().16b
        umull           v28.8h, \r3\().8b,  \f3\().8b
        umull2          v29.8h, \r3\().16b, \f3\().16b
        umlal           v26.8h, \r0\().8b,  \f0\().8b
        umlal2          v27.8h, \r0\().16b, \f0\().16b
        umlal           v28.8h, \r5\().8b,  \f5\().8b
        umlal2          v29.8h, \r5\().16b, \f5\().16b
        umlsl           v26.8h, \r1\().8b,  \f1\().8b
        umlsl2          v27.8h, \r1\().16b, \f1\().16b
        umlsl           v28.8h, \r4\().8b,  \f4\().8b
        umlsl2          v29.8h, \r4\().16b, \f4\().16b
        sqadd           v26.8h, v26.8h, v28.8h
        sqadd           v27.8h, v27.8h, v29.8h
        sqrshrun        \dst\().8b,  v26.8h, #7
        sqrshrun2       \dst\().16b, v27.8h, #7
.endm

// 8-pixel vertical 6-tap filter: scratch v26, v28, output in dst.8b
.macro  vp8_epel8_v6_u8 dst, r0, r1, r2, r3, r4, r5, f0, f1, f2, f3, f4, f5
        umull           v26.8h, \r2\().8b, \f2\().8b
        umull           v28.8h, \r3\().8b, \f3\().8b
        umlal           v26.8h, \r0\().8b, \f0\().8b
        umlal           v28.8h, \r5\().8b, \f5\().8b
        umlsl           v26.8h, \r1\().8b, \f1\().8b
        umlsl           v28.8h, \r4\().8b, \f4\().8b
        sqadd           v26.8h, v26.8h, v28.8h
        sqrshrun        \dst\().8b, v26.8h, #7
.endm

// 8-pixel vertical 4-tap filter: scratch v26, v28, output in dst.8b
.macro  vp8_epel8_v4_u8 dst, r0, r1, r2, r3, f1, f2, f3, f4
        umull           v26.8h, \r1\().8b, \f2\().8b
        umull           v28.8h, \r2\().8b, \f3\().8b
        umlsl           v26.8h, \r0\().8b, \f1\().8b
        umlsl           v28.8h, \r3\().8b, \f4\().8b
        sqadd           v26.8h, v26.8h, v28.8h
        sqrshrun        \dst\().8b, v26.8h, #7
.endm

// ---------- Width 16 EPEL (NEON) ----------

.macro  vp8_v16_step newreg, r0, r1, r2, r3, r4, r5
        ldr             q\newreg, [x2]
        add             x2,  x2,  x3
        vp8_epel16_v6_u8 v30, v\r0, v\r1, v\r2, v\r3, v\r4, v\r5, v0, v1, v2, v3, v4, v5
        str             q30, [x0]
        add             x0,  x0,  x1
.endm

function ff_put_vp8_epel16_v6_neon, export=1
        sub             x2,  x2,  x3,  lsl #1
        movrel          x17, subpel_filters_u8
        add             x6,  x17, w6,  uxtw #3
        vp8_load_f6     x6,  v0, v1, v2, v3, v4, v5
        ldr             q20, [x2]
        add             x2,  x2,  x3
        ldr             q21, [x2]
        add             x2,  x2,  x3
        ldr             q22, [x2]
        add             x2,  x2,  x3
        ldr             q23, [x2]
        add             x2,  x2,  x3
        ldr             q24, [x2]
        add             x2,  x2,  x3
1:
        vp8_v16_step    25, 20, 21, 22, 23, 24, 25
        vp8_v16_step    20, 21, 22, 23, 24, 25, 20
        subs            w4,  w4,  #2
        b.eq            9f
        vp8_v16_step    21, 22, 23, 24, 25, 20, 21
        vp8_v16_step    22, 23, 24, 25, 20, 21, 22
        subs            w4,  w4,  #2
        b.eq            9f
        vp8_v16_step    23, 24, 25, 20, 21, 22, 23
        vp8_v16_step    24, 25, 20, 21, 22, 23, 24
        subs            w4,  w4,  #2
        b.ne            1b
9:
        ret
endfunc

function ff_put_vp8_epel16_h6_neon, export=1
        sub             x2,  x2,  #2
        movrel          x17, subpel_filters_u8
        add             x5,  x17, w5,  uxtw #3
        vp8_load_f6     x5,  v0, v1, v2, v3, v4, v5
        subs            w4,  w4,  #2
        b.lt            2f
1:
        add             x8,  x2,  x3
        vp8_epel16_h6_load v20, x2
        add             x2,  x8,  x3
        vp8_epel16_h6_load v21, x8
        str             q20, [x0]
        add             x0,  x0,  x1
        str             q21, [x0]
        add             x0,  x0,  x1
        subs            w4,  w4,  #2
        b.ge            1b
2:
        adds            w4,  w4,  #1
        b.ne            9f
        vp8_epel16_h6_load v20, x2
        str             q20, [x0]
9:
        ret
endfunc

.macro  vp8_hv16_preload dst
        vp8_epel16_h6_load \dst, x2
        add             x2,  x2,  x3
.endm

.macro  vp8_hv16_step newreg, r0, r1, r2, r3, r4, r5
        vp8_epel16_h6_load v\newreg, x2
        add             x2,  x2,  x3
        vp8_epel16_v6_u8 v30, v\r0, v\r1, v\r2, v\r3, v\r4, v\r5, v6, v7, v16, v17, v18, v19
        str             q30, [x0]
        add             x0,  x0,  x1
.endm

// Fused 1-pass 16-wide h6v6: ZERO stack, ZERO callee-saved regs!
// v0..v5 = fh[0..5], v6,v7,v16..v19 = fv[0..5], v20..v25 = 6-row H ring, v26..v31 = scratch
function ff_put_vp8_epel16_h6v6_neon, export=1
        sub             x2,  x2,  x3,  lsl #1
        sub             x2,  x2,  #2
        movrel          x17, subpel_filters_u8
        add             x5,  x17, w5,  uxtw #3
        add             x6,  x17, w6,  uxtw #3
        vp8_load_f6     x5,  v0, v1, v2, v3, v4, v5
        vp8_load_f6     x6,  v6, v7, v16, v17, v18, v19
        vp8_hv16_preload v20
        vp8_hv16_preload v21
        vp8_hv16_preload v22
        vp8_hv16_preload v23
        vp8_hv16_preload v24
1:
        vp8_hv16_step   25, 20, 21, 22, 23, 24, 25
        vp8_hv16_step   20, 21, 22, 23, 24, 25, 20
        subs            w4,  w4,  #2
        b.eq            9f
        vp8_hv16_step   21, 22, 23, 24, 25, 20, 21
        vp8_hv16_step   22, 23, 24, 25, 20, 21, 22
        subs            w4,  w4,  #2
        b.eq            9f
        vp8_hv16_step   23, 24, 25, 20, 21, 22, 23
        vp8_hv16_step   24, 25, 20, 21, 22, 23, 24
        subs            w4,  w4,  #2
        b.ne            1b
9:
        ret
endfunc

// ---------- Width 8 EPEL (NEON) ----------

.macro  vp8_v8_6_step newreg, r0, r1, r2, r3, r4, r5
        ldr             d\newreg, [x2]
        add             x2,  x2,  x3
        vp8_epel8_v6_u8 v30, v\r0, v\r1, v\r2, v\r3, v\r4, v\r5, v0, v1, v2, v3, v4, v5
        str             d30, [x0]
        add             x0,  x0,  x1
.endm

function ff_put_vp8_epel8_v6_neon, export=1
        sub             x2,  x2,  x3,  lsl #1
        movrel          x7,  subpel_filters_u8
        add             x6,  x7,  w6,  uxtw #3
        vp8_load_f6     x6,  v0, v1, v2, v3, v4, v5
        ldr             d20, [x2]
        add             x2,  x2,  x3
        ldr             d21, [x2]
        add             x2,  x2,  x3
        ldr             d22, [x2]
        add             x2,  x2,  x3
        ldr             d23, [x2]
        add             x2,  x2,  x3
        ldr             d24, [x2]
        add             x2,  x2,  x3
1:
        vp8_v8_6_step   25, 20, 21, 22, 23, 24, 25
        vp8_v8_6_step   20, 21, 22, 23, 24, 25, 20
        subs            w4,  w4,  #2
        b.eq            9f
        vp8_v8_6_step   21, 22, 23, 24, 25, 20, 21
        vp8_v8_6_step   22, 23, 24, 25, 20, 21, 22
        subs            w4,  w4,  #2
        b.eq            9f
        vp8_v8_6_step   23, 24, 25, 20, 21, 22, 23
        vp8_v8_6_step   24, 25, 20, 21, 22, 23, 24
        subs            w4,  w4,  #2
        b.ne            1b
9:
        ret
endfunc

function ff_put_vp8_epel8_h6_neon, export=1
        sub             x2,  x2,  #2
        movrel          x7,  subpel_filters_u8
        add             x5,  x7,  w5,  uxtw #3
        vp8_load_f6     x5,  v0, v1, v2, v3, v4, v5
        subs            w4,  w4,  #2
        b.lt            2f
1:
        add             x8,  x2,  x3
        vp8_epel8_h6_load v20, x2
        add             x2,  x8,  x3
        vp8_epel8_h6_load v21, x8
        str             d20, [x0]
        add             x0,  x0,  x1
        str             d21, [x0]
        add             x0,  x0,  x1
        subs            w4,  w4,  #2
        b.ge            1b
2:
        adds            w4,  w4,  #1
        b.ne            9f
        vp8_epel8_h6_load v20, x2
        str             d20, [x0]
9:
        ret
endfunc

.macro  vp8_hv8_h6_preload dst
        vp8_epel8_h6_load \dst, x2
        add             x2,  x2,  x3
.endm

.macro  vp8_hv8_h4_preload dst
        vp8_epel8_h4_load \dst, x2
        add             x2,  x2,  x3
.endm

.macro  vp8_hv8_h6v6_step newreg, r0, r1, r2, r3, r4, r5
        vp8_epel8_h6_load v\newreg, x2
        add             x2,  x2,  x3
        vp8_epel8_v6_u8 v30, v\r0, v\r1, v\r2, v\r3, v\r4, v\r5, v6, v7, v16, v17, v18, v19
        str             d30, [x0]
        add             x0,  x0,  x1
.endm

function ff_put_vp8_epel8_h6v6_neon, export=1
        sub             x2,  x2,  x3,  lsl #1
        sub             x2,  x2,  #2
        movrel          x17, subpel_filters_u8
        add             x5,  x17, w5,  uxtw #3
        add             x6,  x17, w6,  uxtw #3
        vp8_load_f6     x5,  v0, v1, v2, v3, v4, v5
        vp8_load_f6     x6,  v6, v7, v16, v17, v18, v19
        vp8_hv8_h6_preload v20
        vp8_hv8_h6_preload v21
        vp8_hv8_h6_preload v22
        vp8_hv8_h6_preload v23
        vp8_hv8_h6_preload v24
1:
        vp8_hv8_h6v6_step 25, 20, 21, 22, 23, 24, 25
        vp8_hv8_h6v6_step 20, 21, 22, 23, 24, 25, 20
        subs            w4,  w4,  #2
        b.eq            9f
        vp8_hv8_h6v6_step 21, 22, 23, 24, 25, 20, 21
        vp8_hv8_h6v6_step 22, 23, 24, 25, 20, 21, 22
        subs            w4,  w4,  #2
        b.eq            9f
        vp8_hv8_h6v6_step 23, 24, 25, 20, 21, 22, 23
        vp8_hv8_h6v6_step 24, 25, 20, 21, 22, 23, 24
        subs            w4,  w4,  #2
        b.ne            1b
9:
        ret
endfunc

.macro  vp8_v8_4_step newreg, r0, r1, r2, r3
        ldr             d\newreg, [x2]
        add             x2,  x2,  x3
        vp8_epel8_v4_u8 v30, v\r0, v\r1, v\r2, v\r3, v1, v2, v3, v4
        str             d30, [x0]
        add             x0,  x0,  x1
.endm

function ff_put_vp8_epel8_v4_neon, export=1
        sub             x2,  x2,  x3
        movrel          x7,  subpel_filters_u8
        add             x6,  x7,  w6,  uxtw #3
        vp8_load_f4     x6,  v1, v2, v3, v4
        ldr             d20, [x2]
        add             x2,  x2,  x3
        ldr             d21, [x2]
        add             x2,  x2,  x3
        ldr             d22, [x2]
        add             x2,  x2,  x3
1:
        vp8_v8_4_step   23, 20, 21, 22, 23
        vp8_v8_4_step   20, 21, 22, 23, 20
        subs            w4,  w4,  #2
        b.eq            9f
        vp8_v8_4_step   21, 22, 23, 20, 21
        vp8_v8_4_step   22, 23, 20, 21, 22
        subs            w4,  w4,  #2
        b.ne            1b
9:
        ret
endfunc

function ff_put_vp8_epel8_h4_neon, export=1
        sub             x2,  x2,  #1
        movrel          x7,  subpel_filters_u8
        add             x5,  x7,  w5,  uxtw #3
        vp8_load_f4     x5,  v1, v2, v3, v4
        subs            w4,  w4,  #2
        b.lt            2f
1:
        add             x8,  x2,  x3
        vp8_epel8_h4_load v20, x2
        add             x2,  x8,  x3
        vp8_epel8_h4_load v21, x8
        str             d20, [x0]
        add             x0,  x0,  x1
        str             d21, [x0]
        add             x0,  x0,  x1
        subs            w4,  w4,  #2
        b.ge            1b
2:
        adds            w4,  w4,  #1
        b.ne            9f
        vp8_epel8_h4_load v20, x2
        str             d20, [x0]
9:
        ret
endfunc

.macro  vp8_hv8_h4v6_step newreg, r0, r1, r2, r3, r4, r5
        vp8_epel8_h4_load v\newreg, x2
        add             x2,  x2,  x3
        vp8_epel8_v6_u8 v30, v\r0, v\r1, v\r2, v\r3, v\r4, v\r5, v6, v7, v16, v17, v18, v19
        str             d30, [x0]
        add             x0,  x0,  x1
.endm

function ff_put_vp8_epel8_h4v6_neon, export=1
        sub             x2,  x2,  x3,  lsl #1
        sub             x2,  x2,  #1
        movrel          x17, subpel_filters_u8
        add             x5,  x17, w5,  uxtw #3
        add             x6,  x17, w6,  uxtw #3
        vp8_load_f4     x5,  v1, v2, v3, v4
        vp8_load_f6     x6,  v6, v7, v16, v17, v18, v19
        vp8_hv8_h4_preload v20
        vp8_hv8_h4_preload v21
        vp8_hv8_h4_preload v22
        vp8_hv8_h4_preload v23
        vp8_hv8_h4_preload v24
1:
        vp8_hv8_h4v6_step 25, 20, 21, 22, 23, 24, 25
        vp8_hv8_h4v6_step 20, 21, 22, 23, 24, 25, 20
        subs            w4,  w4,  #2
        b.eq            9f
        vp8_hv8_h4v6_step 21, 22, 23, 24, 25, 20, 21
        vp8_hv8_h4v6_step 22, 23, 24, 25, 20, 21, 22
        subs            w4,  w4,  #2
        b.eq            9f
        vp8_hv8_h4v6_step 23, 24, 25, 20, 21, 22, 23
        vp8_hv8_h4v6_step 24, 25, 20, 21, 22, 23, 24
        subs            w4,  w4,  #2
        b.ne            1b
9:
        ret
endfunc

.macro  vp8_hv8_h4v4_step newreg, r0, r1, r2, r3
        vp8_epel8_h4_load v\newreg, x2
        add             x2,  x2,  x3
        vp8_epel8_v4_u8 v30, v\r0, v\r1, v\r2, v\r3, v7, v16, v17, v18
        str             d30, [x0]
        add             x0,  x0,  x1
.endm

function ff_put_vp8_epel8_h4v4_neon, export=1
        sub             x2,  x2,  x3
        sub             x2,  x2,  #1
        movrel          x17, subpel_filters_u8
        add             x5,  x17, w5,  uxtw #3
        add             x6,  x17, w6,  uxtw #3
        vp8_load_f4     x5,  v1, v2, v3, v4
        vp8_load_f4     x6,  v7, v16, v17, v18
        vp8_hv8_h4_preload v20
        vp8_hv8_h4_preload v21
        vp8_hv8_h4_preload v22
1:
        vp8_hv8_h4v4_step 23, 20, 21, 22, 23
        vp8_hv8_h4v4_step 20, 21, 22, 23, 20
        subs            w4,  w4,  #2
        b.eq            9f
        vp8_hv8_h4v4_step 21, 22, 23, 20, 21
        vp8_hv8_h4v4_step 22, 23, 20, 21, 22
        subs            w4,  w4,  #2
        b.ne            1b
9:
        ret
endfunc

.macro  vp8_hv8_h6v4_step newreg, r0, r1, r2, r3
        vp8_epel8_h6_load v\newreg, x2
        add             x2,  x2,  x3
        vp8_epel8_v4_u8 v30, v\r0, v\r1, v\r2, v\r3, v7, v16, v17, v18
        str             d30, [x0]
        add             x0,  x0,  x1
.endm

function ff_put_vp8_epel8_h6v4_neon, export=1
        sub             x2,  x2,  x3
        sub             x2,  x2,  #2
        movrel          x17, subpel_filters_u8
        add             x5,  x17, w5,  uxtw #3
        add             x6,  x17, w6,  uxtw #3
        vp8_load_f6     x5,  v0, v1, v2, v3, v4, v5
        vp8_load_f4     x6,  v7, v16, v17, v18
        vp8_hv8_h6_preload v20
        vp8_hv8_h6_preload v21
        vp8_hv8_h6_preload v22
1:
        vp8_hv8_h6v4_step 23, 20, 21, 22, 23
        vp8_hv8_h6v4_step 20, 21, 22, 23, 20
        subs            w4,  w4,  #2
        b.eq            9f
        vp8_hv8_h6v4_step 21, 22, 23, 20, 21
        vp8_hv8_h6v4_step 22, 23, 20, 21, 22
        subs            w4,  w4,  #2
        b.ne            1b
9:
        ret
endfunc

// ---------- Width 4 EPEL (NEON) ----------

// Packed 2-rows-at-once 4-wide v6: loads h+5 rows total (zero rewinds, zero uxtl!)
function ff_put_vp8_epel4_v6_neon, export=1
        sub             x2,  x2,  x3,  lsl #1
        movrel          x7,  subpel_filters_u8
        add             x6,  x7,  w6,  uxtw #3
        vp8_load_f6     x6,  v0, v1, v2, v3, v4, v5
        ldr             s16, [x2]
        add             x2,  x2,  x3
        ldr             s17, [x2]
        add             x2,  x2,  x3
        ldr             s18, [x2]
        add             x2,  x2,  x3
        ldr             s19, [x2]
        add             x2,  x2,  x3
        ldr             s20, [x2]
        add             x2,  x2,  x3
        ins             v16.s[1], v18.s[0]
        ins             v17.s[1], v19.s[0]
        ins             v18.s[1], v20.s[0]
1:
        ldr             s21, [x2]
        add             x2,  x2,  x3
        ldr             s22, [x2]
        add             x2,  x2,  x3
        ldr             s23, [x2]
        add             x2,  x2,  x3
        ldr             s24, [x2]
        add             x2,  x2,  x3
        ins             v19.s[1], v21.s[0]
        ins             v20.s[1], v22.s[0]
        ins             v21.s[1], v23.s[0]
        ins             v22.s[1], v24.s[0]
        vp8_epel8_v6_u8 v30, v16, v17, v18, v19, v20, v21, v0, v1, v2, v3, v4, v5
        vp8_epel8_v6_u8 v31, v17, v18, v19, v20, v21, v22, v0, v1, v2, v3, v4, v5
        st1             {v30.s}[0], [x0], x1
        st1             {v31.s}[0], [x0], x1
        st1             {v30.s}[1], [x0], x1
        st1             {v31.s}[1], [x0], x1
        subs            w4,  w4,  #4
        b.eq            9f
        mov             v16.16b, v20.16b
        mov             v17.16b, v21.16b
        mov             v18.16b, v22.16b
        mov             v19.16b, v23.16b
        mov             v20.16b, v24.16b
        b               1b
9:
        ret
endfunc

function ff_put_vp8_epel4_h6_neon, export=1
        sub             x2,  x2,  #2
        movrel          x7,  subpel_filters_u8
        add             x5,  x7,  w5,  uxtw #3
        vp8_load_f6     x5,  v0, v1, v2, v3, v4, v5
        subs            w4,  w4,  #2
        b.lt            2f
1:
        add             x8,  x2,  x3
        vp8_epel4x2_h6_load v20, x2, x8
        add             x2,  x8,  x3
        st1             {v20.s}[0], [x0], x1
        st1             {v20.s}[1], [x0], x1
        subs            w4,  w4,  #2
        b.ge            1b
2:
        adds            w4,  w4,  #1
        b.ne            9f
        vp8_epel4x1_h6_load v20, x2
        str             s20, [x0]
9:
        ret
endfunc

// Packed 2-rows-at-once fused 4-wide h*v6 (w4 multiple of 4, zero stack, zero callee-saved)
.macro  def_vp8_epel4_hv6_neon hname, hsub, hload2, hload1, loadf
function ff_put_vp8_epel4_\hname\()v6_neon, export=1
        sub             x2,  x2,  x3,  lsl #1
        sub             x2,  x2,  #\hsub
        movrel          x17, subpel_filters_u8
        add             x5,  x17, w5,  uxtw #3
        add             x6,  x17, w6,  uxtw #3
        \loadf
        vp8_load_f6     x6,  v6, v7, v16, v17, v18, v19
        add             x8,  x2,  x3
        \hload2         v20, x2,  x8
        add             x2,  x8,  x3
        add             x8,  x2,  x3
        \hload2         v21, x2,  x8
        add             x2,  x8,  x3
        \hload1         v22, x2
        add             x2,  x2,  x3
        trn1            v23.2s, v20.2s, v21.2s
        trn2            v24.2s, v20.2s, v21.2s
        trn1            v25.2s, v21.2s, v22.2s
        ext             v20.8b, v21.8b, v21.8b, #4
        mov             v21.8b, v22.8b
1:
        add             x8,  x2,  x3
        \hload2         v22, x2,  x8
        add             x2,  x8,  x3
        add             x8,  x2,  x3
        \hload2         v27, x2,  x8
        add             x2,  x8,  x3
        ins             v20.s[1], v22.s[0]
        ins             v21.s[1], v22.s[1]
        trn1            v29.2s, v22.2s, v27.2s
        trn2            v22.2s, v22.2s, v27.2s
        vp8_epel8_v6_u8 v30, v23, v24, v25, v20, v21, v29, v6, v7, v16, v17, v18, v19
        vp8_epel8_v6_u8 v31, v24, v25, v20, v21, v29, v22, v6, v7, v16, v17, v18, v19
        st1             {v30.s}[0], [x0], x1
        st1             {v31.s}[0], [x0], x1
        st1             {v30.s}[1], [x0], x1
        st1             {v31.s}[1], [x0], x1
        subs            w4,  w4,  #4
        b.eq            9f
        mov             v23.8b, v21.8b
        mov             v24.8b, v29.8b
        mov             v25.8b, v22.8b
        mov             v20.8b, v27.8b
        ext             v21.8b, v27.8b, v27.8b, #4
        b               1b
9:
        ret
endfunc
.endm

// Packed 2-rows-at-once fused 4-wide h*v4 (w4 multiple of 4, zero stack, zero callee-saved)
.macro  def_vp8_epel4_hv4_neon hname, hsub, hload2, hload1, loadf
function ff_put_vp8_epel4_\hname\()v4_neon, export=1
        sub             x2,  x2,  x3
        sub             x2,  x2,  #\hsub
        movrel          x17, subpel_filters_u8
        add             x5,  x17, w5,  uxtw #3
        add             x6,  x17, w6,  uxtw #3
        \loadf
        vp8_load_f4     x6,  v7, v16, v17, v18
        add             x8,  x2,  x3
        \hload2         v20, x2,  x8
        add             x2,  x8,  x3
        \hload1         v21, x2
        add             x2,  x2,  x3
        trn1            v23.2s, v20.2s, v21.2s
        ext             v24.8b, v20.8b, v20.8b, #4
        mov             v25.8b, v21.8b
1:
        add             x8,  x2,  x3
        \hload2         v22, x2,  x8
        add             x2,  x8,  x3
        add             x8,  x2,  x3
        \hload2         v27, x2,  x8
        add             x2,  x8,  x3
        ins             v24.s[1], v22.s[0]
        ins             v25.s[1], v22.s[1]
        trn1            v29.2s, v22.2s, v27.2s
        trn2            v22.2s, v22.2s, v27.2s
        vp8_epel8_v4_u8 v30, v23, v24, v25, v29, v7, v16, v17, v18
        vp8_epel8_v4_u8 v31, v24, v25, v29, v22, v7, v16, v17, v18
        st1             {v30.s}[0], [x0], x1
        st1             {v31.s}[0], [x0], x1
        st1             {v30.s}[1], [x0], x1
        st1             {v31.s}[1], [x0], x1
        subs            w4,  w4,  #4
        b.eq            9f
        mov             v23.8b, v22.8b
        mov             v24.8b, v27.8b
        ext             v25.8b, v27.8b, v27.8b, #4
        b               1b
9:
        ret
endfunc
.endm

def_vp8_epel4_hv6_neon h6, 2, vp8_epel4x2_h6_load, vp8_epel4x1_h6_load, "vp8_load_f6 x5, v0, v1, v2, v3, v4, v5"
def_vp8_epel4_hv6_neon h4, 1, vp8_epel4x2_h4_load, vp8_epel4x1_h4_load, "vp8_load_f4 x5, v1, v2, v3, v4"
def_vp8_epel4_hv4_neon h6, 2, vp8_epel4x2_h6_load, vp8_epel4x1_h6_load, "vp8_load_f6 x5, v0, v1, v2, v3, v4, v5"

function ff_put_vp8_epel4_h4_neon, export=1
        sub             x2,  x2,  #1
        movrel          x7,  subpel_filters_u8
        add             x5,  x7,  w5,  uxtw #3
        vp8_load_f4     x5,  v1, v2, v3, v4
        subs            w4,  w4,  #2
        b.lt            2f
1:
        add             x8,  x2,  x3
        vp8_epel4x2_h4_load v20, x2, x8
        add             x2,  x8,  x3
        st1             {v20.s}[0], [x0], x1
        st1             {v20.s}[1], [x0], x1
        subs            w4,  w4,  #2
        b.ge            1b
2:
        adds            w4,  w4,  #1
        b.ne            9f
        vp8_epel4x1_h4_load v20, x2
        str             s20, [x0]
9:
        ret
endfunc

// Packed 2-rows-at-once 4-wide v4: loads h+3 rows total (zero rewinds, zero uxtl!)
function ff_put_vp8_epel4_v4_neon, export=1
        sub             x2,  x2,  x3
        movrel          x7,  subpel_filters_u8
        add             x6,  x7,  w6,  uxtw #3
        vp8_load_f4     x6,  v1, v2, v3, v4
        ldr             s16, [x2]
        add             x2,  x2,  x3
        ldr             s17, [x2]
        add             x2,  x2,  x3
        ldr             s18, [x2]
        add             x2,  x2,  x3
        ins             v16.s[1], v18.s[0]
1:
        ldr             s19, [x2]
        add             x2,  x2,  x3
        ldr             s20, [x2]
        add             x2,  x2,  x3
        ldr             s21, [x2]
        add             x2,  x2,  x3
        ldr             s22, [x2]
        add             x2,  x2,  x3
        ins             v17.s[1], v19.s[0]
        ins             v18.s[1], v20.s[0]
        ins             v19.s[1], v21.s[0]
        ins             v20.s[1], v22.s[0]
        vp8_epel8_v4_u8 v30, v16, v17, v18, v19, v1, v2, v3, v4
        vp8_epel8_v4_u8 v31, v17, v18, v19, v20, v1, v2, v3, v4
        st1             {v30.s}[0], [x0], x1
        st1             {v31.s}[0], [x0], x1
        st1             {v30.s}[1], [x0], x1
        st1             {v31.s}[1], [x0], x1
        subs            w4,  w4,  #4
        b.eq            9f
        mov             v16.16b, v20.16b
        mov             v17.16b, v21.16b
        mov             v18.16b, v22.16b
        b               1b
9:
        ret
endfunc

def_vp8_epel4_hv4_neon h4, 1, vp8_epel4x2_h4_load, vp8_epel4x1_h4_load, "vp8_load_f4 x5, v1, v2, v3, v4"

// ============================================================================
// I8MM (usmmla) 4/6-tap Horizontal & Fused 2D HV EPEL (Apple M2-M4 / ARMv8.6)
// Computes 4 complete consecutive 6-tap (or 4-tap) outputs per SINGLE usmmla!
// ============================================================================

#if HAVE_I8MM

// 2x8 signed int8_t matrices for 6-tap usmmla:
//   col 0: [f0, -f1, f2, f3, -f4, f5, 0, 0]
//   col 1: [ 0,  f0,-f1, f2,  f3,-f4,f5, 0]
const   vp8_h6_filters_mat, align=4
        .byte    0,   0, 127,   0,   0,   0,   0,   0,    0,   0,   0, 127,   0,   0,   0,   0
        .byte    0,  -6, 123,  12,  -1,   0,   0,   0,    0,   0,  -6, 123,  12,  -1,   0,   0
        .byte    2, -11, 108,  36,  -8,   1,   0,   0,    0,   2, -11, 108,  36,  -8,   1,   0
        .byte    0,  -9,  93,  50,  -6,   0,   0,   0,    0,   0,  -9,  93,  50,  -6,   0,   0
        .byte    3, -16,  77,  77, -16,   3,   0,   0,    0,   3, -16,  77,  77, -16,   3,   0
        .byte    0,  -6,  50,  93,  -9,   0,   0,   0,    0,   0,  -6,  50,  93,  -9,   0,   0
        .byte    1,  -8,  36, 108, -11,   2,   0,   0,    0,   1,  -8,  36, 108, -11,   2,   0
        .byte    0,  -1,  12, 123,  -6,   0,   0,   0,    0,   0,  -1,  12, 123,  -6,   0,   0
endconst

// 2x8 signed int8_t matrices for 4-tap usmmla (src-1):
//   col 0: [-f1, f2, f3, -f4, 0, 0, 0, 0]
//   col 1: [  0,-f1, f2,  f3,-f4, 0, 0, 0]
const   vp8_h4_filters_mat, align=4
        .byte    0, 127,   0,   0,   0,   0,   0,   0,    0,   0, 127,   0,   0,   0,   0,   0
        .byte   -6, 123,  12,  -1,   0,   0,   0,   0,    0,  -6, 123,  12,  -1,   0,   0,   0
        .byte  -11, 108,  36,  -8,   0,   0,   0,   0,    0, -11, 108,  36,  -8,   0,   0,   0
        .byte   -9,  93,  50,  -6,   0,   0,   0,   0,    0,  -9,  93,  50,  -6,   0,   0,   0
        .byte  -16,  77,  77, -16,   0,   0,   0,   0,    0, -16,  77,  77, -16,   0,   0,   0
        .byte   -6,  50,  93,  -9,   0,   0,   0,   0,    0,  -6,  50,  93,  -9,   0,   0,   0
        .byte   -8,  36, 108, -11,   0,   0,   0,   0,    0,  -8,  36, 108, -11,   0,   0,   0
        .byte   -1,  12, 123,  -6,   0,   0,   0,   0,    0,  -1,  12, 123,  -6,   0,   0,   0
endconst

const   vp8_usmmla_tbl_idx, align=4
        .byte    0,  1,  2,  3,  4,  5,  6,  7,    2,  3,  4,  5,  6,  7,  8,  9
endconst

ENABLE_I8MM

// Packed 2-rows-at-once 4-wide usmmla H-filter -> dst.8b = [row0 (4B) | row1 (4B)]
// Uses v0 (F_h), v1 (idx0), scratch v4, v5, v26, v28, v30, v31. Preserves v27!
.macro  vp8_epel4x2_h_i8mm dst, ldop
        ldr             \ldop\()4, [x2]
        add             x2,  x2,  x3
        ldr             \ldop\()5, [x2]
        add             x2,  x2,  x3
        tbl             v30.16b, {v4.16b}, v1.16b
        tbl             v31.16b, {v5.16b}, v1.16b
        movi            v26.4s, #0
        movi            v28.4s, #0
        usmmla          v26.4s, v30.16b, v0.16b
        usmmla          v28.4s, v31.16b, v0.16b
        rshrn           v26.4h, v26.4s, #7
        rshrn2          v26.8h, v28.4s, #7
        sqxtun          \dst\().8b, v26.8h
.endm

.macro  vp8_epel4x1_h_i8mm dst, ldop
        ldr             \ldop\()4, [x2]
        add             x2,  x2,  x3
        tbl             v30.16b, {v4.16b}, v1.16b
        movi            v26.4s, #0
        usmmla          v26.4s, v30.16b, v0.16b
        rshrn           v26.4h, v26.4s, #7
        sqxtun          \dst\().8b, v26.8h
.endm

function ff_put_vp8_epel4_h6_i8mm, export=1
        sub             x2,  x2,  #2
        movrel          x17, vp8_h6_filters_mat
        add             x5,  x17, w5,  uxtw #4
        ldr             q0,  [x5]
        movrel          x17, vp8_usmmla_tbl_idx
        ldr             q1,  [x17]
        subs            w4,  w4,  #2
        b.lt            2f
1:
        vp8_epel4x2_h_i8mm v20, q
        st1             {v20.s}[0], [x0], x1
        st1             {v20.s}[1], [x0], x1
        subs            w4,  w4,  #2
        b.ge            1b
2:
        adds            w4,  w4,  #1
        b.ne            9f
        vp8_epel4x1_h_i8mm v20, q
        str             s20, [x0]
9:
        ret
endfunc

function ff_put_vp8_epel4_h4_i8mm, export=1
        sub             x2,  x2,  #1
        movrel          x17, vp8_h4_filters_mat
        add             x5,  x17, w5,  uxtw #4
        ldr             q0,  [x5]
        movrel          x17, vp8_usmmla_tbl_idx
        ldr             q1,  [x17]
        subs            w4,  w4,  #2
        b.lt            2f
1:
        vp8_epel4x2_h_i8mm v20, d
        st1             {v20.s}[0], [x0], x1
        st1             {v20.s}[1], [x0], x1
        subs            w4,  w4,  #2
        b.ge            1b
2:
        adds            w4,  w4,  #1
        b.ne            9f
        vp8_epel4x1_h_i8mm v20, d
        str             s20, [x0]
9:
        ret
endfunc

.macro  def_vp8_epel4_hv6_i8mm hname, hsub, fmat, ldop
function ff_put_vp8_epel4_\hname\()v6_i8mm, export=1
        sub             x2,  x2,  x3,  lsl #1
        sub             x2,  x2,  #\hsub
        movrel          x17, \fmat
        add             x5,  x17, w5,  uxtw #4
        ldr             q0,  [x5]
        movrel          x17, vp8_usmmla_tbl_idx
        ldr             q1,  [x17]
        movrel          x17, subpel_filters_u8
        add             x6,  x17, w6,  uxtw #3
        vp8_load_f6     x6,  v6, v7, v16, v17, v18, v19
        vp8_epel4x2_h_i8mm v20, \ldop
        vp8_epel4x2_h_i8mm v21, \ldop
        vp8_epel4x1_h_i8mm v22, \ldop
        trn1            v23.2s, v20.2s, v21.2s
        trn2            v24.2s, v20.2s, v21.2s
        trn1            v25.2s, v21.2s, v22.2s
        ext             v20.8b, v21.8b, v21.8b, #4
        mov             v21.8b, v22.8b
1:
        vp8_epel4x2_h_i8mm v22, \ldop
        vp8_epel4x2_h_i8mm v27, \ldop
        ins             v20.s[1], v22.s[0]
        ins             v21.s[1], v22.s[1]
        trn1            v29.2s, v22.2s, v27.2s
        trn2            v22.2s, v22.2s, v27.2s
        vp8_epel8_v6_u8 v30, v23, v24, v25, v20, v21, v29, v6, v7, v16, v17, v18, v19
        vp8_epel8_v6_u8 v31, v24, v25, v20, v21, v29, v22, v6, v7, v16, v17, v18, v19
        st1             {v30.s}[0], [x0], x1
        st1             {v31.s}[0], [x0], x1
        st1             {v30.s}[1], [x0], x1
        st1             {v31.s}[1], [x0], x1
        subs            w4,  w4,  #4
        b.eq            9f
        mov             v23.8b, v21.8b
        mov             v24.8b, v29.8b
        mov             v25.8b, v22.8b
        mov             v20.8b, v27.8b
        ext             v21.8b, v27.8b, v27.8b, #4
        b               1b
9:
        ret
endfunc
.endm

.macro  def_vp8_epel4_hv4_i8mm hname, hsub, fmat, ldop
function ff_put_vp8_epel4_\hname\()v4_i8mm, export=1
        sub             x2,  x2,  x3
        sub             x2,  x2,  #\hsub
        movrel          x17, \fmat
        add             x5,  x17, w5,  uxtw #4
        ldr             q0,  [x5]
        movrel          x17, vp8_usmmla_tbl_idx
        ldr             q1,  [x17]
        movrel          x17, subpel_filters_u8
        add             x6,  x17, w6,  uxtw #3
        vp8_load_f4     x6,  v7, v16, v17, v18
        vp8_epel4x2_h_i8mm v20, \ldop
        vp8_epel4x1_h_i8mm v21, \ldop
        trn1            v23.2s, v20.2s, v21.2s
        ext             v24.8b, v20.8b, v20.8b, #4
        mov             v25.8b, v21.8b
1:
        vp8_epel4x2_h_i8mm v22, \ldop
        vp8_epel4x2_h_i8mm v27, \ldop
        ins             v24.s[1], v22.s[0]
        ins             v25.s[1], v22.s[1]
        trn1            v29.2s, v22.2s, v27.2s
        trn2            v22.2s, v22.2s, v27.2s
        vp8_epel8_v4_u8 v30, v23, v24, v25, v29, v7, v16, v17, v18
        vp8_epel8_v4_u8 v31, v24, v25, v29, v22, v7, v16, v17, v18
        st1             {v30.s}[0], [x0], x1
        st1             {v31.s}[0], [x0], x1
        st1             {v30.s}[1], [x0], x1
        st1             {v31.s}[1], [x0], x1
        subs            w4,  w4,  #4
        b.eq            9f
        mov             v23.8b, v22.8b
        mov             v24.8b, v27.8b
        ext             v25.8b, v27.8b, v27.8b, #4
        b               1b
9:
        ret
endfunc
.endm

def_vp8_epel4_hv6_i8mm h6, 2, vp8_h6_filters_mat, q
def_vp8_epel4_hv6_i8mm h4, 1, vp8_h4_filters_mat, d
def_vp8_epel4_hv4_i8mm h6, 2, vp8_h6_filters_mat, q
def_vp8_epel4_hv4_i8mm h4, 1, vp8_h4_filters_mat, d

DISABLE_I8MM
#endif /* HAVE_I8MM */

/* Bilinear MC */

function ff_put_vp8_bilin16_h_neon, export=1
        mov             w7,     #8
        dup             v0.8b,  w5
        sub             w5,     w7,     w5
        dup             v1.8b,  w5
1:
        subs            w4,     w4,     #2
        ld1             {v2.8b,v3.8b,v4.8b},    [x2], x3
        ext             v5.8b,  v3.8b,  v4.8b,  #1
        ext             v4.8b,  v2.8b,  v3.8b,  #1
        umull           v16.8h, v2.8b,  v1.8b
        umlal           v16.8h, v4.8b,  v0.8b
        ld1             {v18.8b,v19.8b,v20.8b}, [x2], x3
        umull           v6.8h,  v3.8b,  v1.8b
        umlal           v6.8h,  v5.8b,  v0.8b
        ext             v21.8b, v19.8b, v20.8b, #1
        ext             v20.8b, v18.8b, v19.8b, #1
        umull           v22.8h, v18.8b, v1.8b
        umlal           v22.8h, v20.8b, v0.8b
        umull           v24.8h, v19.8b, v1.8b
        umlal           v24.8h, v21.8b, v0.8b
        rshrn           v4.8b,  v16.8h, #3
        rshrn2          v4.16b, v6.8h,  #3
        rshrn           v6.8b,  v22.8h, #3
        rshrn2          v6.16b, v24.8h, #3
        st1             {v4.16b}, [x0], x1
        st1             {v6.16b}, [x0], x1
        b.gt            1b

        ret
endfunc

function ff_put_vp8_bilin16_v_neon, export=1
        mov             w7,     #8
        dup             v0.16b, w6
        sub             w6,     w7,     w6
        dup             v1.16b, w6

        ld1             {v2.16b}, [x2], x3
1:
        subs            w4,     w4,     #2
        ld1             {v4.16b}, [x2], x3
        umull           v6.8h,  v2.8b,  v1.8b
        umlal           v6.8h,  v4.8b,  v0.8b
        umull2          v16.8h, v2.16b, v1.16b
        umlal2          v16.8h, v4.16b, v0.16b
        ld1             {v2.16b}, [x2], x3
        umull           v18.8h, v4.8b,  v1.8b
        umlal           v18.8h, v2.8b,  v0.8b
        umull2          v20.8h, v4.16b, v1.16b
        umlal2          v20.8h, v2.16b, v0.16b
        rshrn           v4.8b,  v6.8h,  #3
        rshrn2          v4.16b, v16.8h, #3
        rshrn           v6.8b,  v18.8h, #3
        rshrn2          v6.16b, v20.8h, #3
        st1             {v4.16b}, [x0], x1
        st1             {v6.16b}, [x0], x1
        b.gt            1b

        ret
endfunc

function ff_put_vp8_bilin16_hv_neon, export=1
        mov             w7,      #8
        dup             v0.8b,   w5            // mx
        sub             w5,      w7,     w5
        dup             v1.8b,   w5
        dup             v2.16b,  w6            // my
        sub             w6,      w7,     w6
        dup             v3.16b,  w6

        ld1             {v4.8b,v5.8b,v6.8b},    [x2], x3

        ext             v7.8b,   v5.8b,  v6.8b, #1
        ext             v6.8b,   v4.8b,  v5.8b, #1
        umull           v16.8h,  v4.8b,  v1.8b
        umlal           v16.8h,  v6.8b,  v0.8b
        umull           v18.8h,  v5.8b,  v1.8b
        umlal           v18.8h,  v7.8b,  v0.8b
        rshrn           v4.8b,   v16.8h, #3
        rshrn2          v4.16b,  v18.8h, #3
1:
        subs            w4,  w4,  #2
        ld1             {v18.8b,v19.8b,v20.8b},  [x2], x3
        ext             v21.8b,  v19.8b, v20.8b, #1
        ext             v20.8b,  v18.8b, v19.8b, #1
        umull           v22.8h,  v18.8b, v1.8b
        umlal           v22.8h,  v20.8b, v0.8b
        ld1             {v26.8b,v27.8b,v28.8b},  [x2], x3
        umull           v24.8h,  v19.8b, v1.8b
        umlal           v24.8h,  v21.8b, v0.8b
        ext             v29.8b,  v27.8b, v28.8b, #1
        ext             v28.8b,  v26.8b, v27.8b, #1
        umull           v16.8h,  v26.8b, v1.8b
        umlal           v16.8h,  v28.8b, v0.8b
        umull           v18.8h,  v27.8b, v1.8b
        umlal           v18.8h,  v29.8b, v0.8b
        rshrn           v6.8b,   v22.8h, #3
        rshrn2          v6.16b,  v24.8h, #3
        umull           v24.8h,  v4.8b,  v3.8b
        umlal           v24.8h,  v6.8b,  v2.8b
        umull2          v30.8h,  v4.16b, v3.16b
        umlal2          v30.8h,  v6.16b, v2.16b
        rshrn           v4.8b,   v16.8h, #3
        rshrn2          v4.16b,  v18.8h, #3
        umull           v20.8h,  v6.8b,  v3.8b
        umlal           v20.8h,  v4.8b,  v2.8b
        umull2          v22.8h,  v6.16b, v3.16b
        umlal2          v22.8h,  v4.16b, v2.16b
        rshrn           v24.8b,  v24.8h, #3
        rshrn2          v24.16b, v30.8h, #3
        st1             {v24.16b}, [x0], x1
        rshrn           v20.8b,  v20.8h, #3
        rshrn2          v20.16b, v22.8h, #3
        st1             {v20.16b}, [x0], x1
        b.gt            1b

        ret
endfunc

function ff_put_vp8_bilin8_h_neon, export=1
        mov             w7,     #8
        dup             v0.8b,  w5
        sub             w5,     w7,     w5
        dup             v1.8b,  w5
1:
        subs            w4,     w4,     #2
        ld1             {v2.8b,v3.8b},  [x2],  x3
        ext             v3.8b,  v2.8b,  v3.8b, #1
        umull           v4.8h,  v2.8b,  v1.8b
        umlal           v4.8h,  v3.8b,  v0.8b
        ld1             {v6.8b,v7.8b},  [x2],  x3
        ext             v7.8b,  v6.8b,  v7.8b, #1
        umull           v16.8h, v6.8b,  v1.8b
        umlal           v16.8h, v7.8b,  v0.8b
        rshrn           v4.8b,  v4.8h,  #3
        rshrn           v16.8b, v16.8h, #3
        st1             {v4.8b},  [x0], x1
        st1             {v16.8b}, [x0], x1
        b.gt            1b

        ret
endfunc

function ff_put_vp8_bilin8_v_neon, export=1
        mov             w7,      #8
        dup             v0.8b,   w6
        sub             w6,      w7,    w6
        dup             v1.8b,   w6

        ld1             {v2.8b}, [x2],  x3
1:
        subs            w4,      w4,    #2
        ld1             {v3.8b}, [x2],  x3
        umull           v4.8h,   v2.8b, v1.8b
        umlal           v4.8h,   v3.8b, v0.8b
        ld1             {v2.8b}, [x2],  x3
        umull           v6.8h,   v3.8b, v1.8b
        umlal           v6.8h,   v2.8b, v0.8b
        rshrn           v4.8b,   v4.8h, #3
        rshrn           v6.8b,   v6.8h, #3
        st1             {v4.8b}, [x0],  x1
        st1             {v6.8b}, [x0],  x1
        b.gt            1b

        ret
endfunc

function ff_put_vp8_bilin8_hv_neon, export=1
        mov             w7,     #8
        dup             v0.8b,  w5             // mx
        sub             w5,     w7,     w5
        dup             v1.8b,  w5
        dup             v2.8b,  w6             // my
        sub             w6,     w7,     w6
        dup             v3.8b,  w6

        ld1             {v4.8b,v5.8b},  [x2],  x3
        ext             v5.8b,  v4.8b,  v5.8b, #1
        umull           v18.8h, v4.8b,  v1.8b
        umlal           v18.8h, v5.8b,  v0.8b
        rshrn           v22.8b, v18.8h, #3
1:
        subs            w4,     w4,     #2
        ld1             {v6.8b,v7.8b},  [x2],  x3
        ext             v7.8b,  v6.8b,  v7.8b, #1
        umull           v16.8h, v6.8b,  v1.8b
        umlal           v16.8h, v7.8b,  v0.8b
        ld1             {v4.8b,v5.8b},  [x2],  x3
        ext             v5.8b,  v4.8b,  v5.8b, #1
        umull           v18.8h, v4.8b,  v1.8b
        umlal           v18.8h, v5.8b,  v0.8b
        rshrn           v16.8b, v16.8h, #3
        umull           v20.8h, v22.8b, v3.8b
        umlal           v20.8h, v16.8b, v2.8b
        rshrn           v22.8b, v18.8h, #3
        umull           v24.8h, v16.8b, v3.8b
        umlal           v24.8h, v22.8b, v2.8b
        rshrn           v20.8b, v20.8h, #3
        st1             {v20.8b}, [x0], x1
        rshrn           v23.8b, v24.8h, #3
        st1             {v23.8b}, [x0], x1
        b.gt            1b

        ret
endfunc

function ff_put_vp8_bilin4_h_neon, export=1
        mov             w7,      #8
        dup             v0.8b,   w5
        sub             w5,      w7,     w5
        dup             v1.8b,   w5
1:
        subs            w4,      w4,     #2
        ld1             {v2.8b}, [x2],   x3
        ext             v3.8b,   v2.8b,  v3.8b,  #1
        ld1             {v6.8b}, [x2],   x3
        ext             v7.8b,   v6.8b,  v7.8b,  #1
        trn1            v2.2s,   v2.2s,  v6.2s
        trn1            v3.2s,   v3.2s,  v7.2s
        umull           v4.8h,   v2.8b,  v1.8b
        umlal           v4.8h,   v3.8b,  v0.8b
        rshrn           v4.8b,   v4.8h,  #3
        st1             {v4.s}[0], [x0], x1
        st1             {v4.s}[1], [x0], x1
        b.gt            1b

        ret
endfunc

function ff_put_vp8_bilin4_v_neon, export=1
        mov             w7,     #8
        dup             v0.8b,  w6
        sub             w6,     w7,  w6
        dup             v1.8b,  w6

        ld1r            {v2.2s},    [x2], x3
1:
        ld1r            {v3.2s},   [x2]
        ld1             {v2.s}[1], [x2], x3
        ld1             {v3.s}[1], [x2], x3
        umull           v4.8h,  v2.8b,  v1.8b
        umlal           v4.8h,  v3.8b,  v0.8b
        trn2            v2.2s,  v3.2s,  v2.2s
        rshrn           v4.8b,  v4.8h,  #3
        st1             {v4.s}[0], [x0], x1
        st1             {v4.s}[1], [x0], x1
        subs            w4,     w4,     #2
        b.gt            1b

        ret
endfunc

function ff_put_vp8_bilin4_hv_neon, export=1
        mov             w7,      #8
        dup             v0.8b,   w5             // mx
        sub             w5,      w7,     w5
        dup             v1.8b,   w5
        dup             v2.8b,   w6             // my
        sub             w6,      w7,     w6
        dup             v3.8b,   w6

        ld1             {v4.8b}, [x2],   x3
        ext             v5.8b,   v4.8b,  v4.8b,  #1
        umull           v18.8h,  v4.8b,  v1.8b
        umlal           v18.8h,  v5.8b,  v0.8b
        rshrn           v22.8b,  v18.8h, #3
1:
        subs            w4,      w4,     #2
        ld1             {v6.8b}, [x2],   x3
        ext             v7.8b,   v6.8b,  v6.8b,  #1
        ld1             {v4.8b}, [x2],   x3
        ext             v5.8b,   v4.8b,  v4.8b,  #1
        trn1            v6.2s,   v6.2s,  v4.2s
        trn1            v7.2s,   v7.2s,  v5.2s
        umull           v16.8h,  v6.8b,  v1.8b
        umlal           v16.8h,  v7.8b,  v0.8b
        rshrn           v16.8b,  v16.8h, #3
        umull           v20.8h,  v16.8b, v2.8b
        trn1            v22.2s,  v22.2s, v16.2s
        umlal           v20.8h,  v22.8b, v3.8b
        rev64           v22.2s,  v16.2s
        rshrn           v20.8b,  v20.8h, #3
        st1             {v20.s}[0], [x0], x1
        st1             {v20.s}[1], [x0], x1
        b.gt            1b

        ret
endfunc
