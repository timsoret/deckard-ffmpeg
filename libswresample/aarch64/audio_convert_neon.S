/*
 * Copyright (c) 2008 Mans Rullgard <mans@mansr.com>
 * Copyright (c) 2014 Janne Grunau <janne-libav@jannau.net>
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

#include "config.h"
#include "libavutil/aarch64/asm.S"

function swri_oldapi_conv_flt_to_s16_neon, export=1
oldapi_conv_flt_to_s16_neon:
        subs            w2,  w2,  #8
        ld1             {v0.4s}, [x1],  #16
        fcvtzs          v4.4s,  v0.4s,  #31
        ld1             {v1.4s}, [x1],  #16
        fcvtzs          v5.4s,  v1.4s,  #31
        b.eq            3f
        ands            w12, w2,  #~15
        b.eq            2f
1:      subs            w12, w12, #16
        sqrshrn         v4.4h,  v4.4s,  #16
        ld1             {v2.4s}, [x1],  #16
        fcvtzs          v6.4s,  v2.4s,  #31
        sqrshrn2        v4.8h,  v5.4s,  #16
        ld1             {v3.4s}, [x1],  #16
        fcvtzs          v7.4s,  v3.4s,  #31
        sqrshrn         v6.4h,  v6.4s,  #16
        st1             {v4.8h}, [x0],  #16
        sqrshrn2        v6.8h,  v7.4s,  #16
        ld1             {v0.4s}, [x1],  #16
        fcvtzs          v4.4s,  v0.4s,  #31
        ld1             {v1.4s}, [x1],  #16
        fcvtzs          v5.4s,  v1.4s,  #31
        st1             {v6.8h}, [x0],  #16
        b.ne            1b
        ands            w2,  w2,  #15
        b.eq            3f
2:      ld1             {v2.4s}, [x1],  #16
        sqrshrn         v4.4h,  v4.4s,  #16
        fcvtzs          v6.4s,  v2.4s,  #31
        ld1             {v3.4s}, [x1],  #16
        sqrshrn2        v4.8h,  v5.4s,  #16
        fcvtzs          v7.4s,  v3.4s,  #31
        sqrshrn         v6.4h,  v6.4s,  #16
        st1             {v4.8h}, [x0],  #16
        sqrshrn2        v6.8h,  v7.4s,  #16
        st1             {v6.8h}, [x0]
        ret
3:      sqrshrn         v4.4h,  v4.4s,  #16
        sqrshrn2        v4.8h,  v5.4s,  #16
        st1             {v4.8h}, [x0]
        ret
endfunc

function swri_oldapi_conv_fltp_to_s16_2ch_neon, export=1
oldapi_conv_fltp_to_s16_2ch_neon:
        ldp             x4,  x5,  [x1]
        subs            w2,  w2,  #8
        ld1             {v0.4s},  [x4], #16
        fcvtzs          v4.4s,  v0.4s,  #31
        ld1             {v1.4s},  [x4], #16
        fcvtzs          v5.4s,  v1.4s,  #31
        ld1             {v2.4s},  [x5], #16
        fcvtzs          v6.4s,  v2.4s,  #31
        ld1             {v3.4s},  [x5], #16
        fcvtzs          v7.4s,  v3.4s,  #31
        b.eq            3f
        ands            w12, w2,  #~15
        b.eq            2f
1:      subs            w12, w12, #16
        ld1             {v16.4s}, [x4], #16
        fcvtzs          v20.4s, v16.4s, #31
        sri             v6.4s,  v4.4s,  #16
        ld1             {v17.4s}, [x4], #16
        fcvtzs          v21.4s, v17.4s, #31
        ld1             {v18.4s}, [x5], #16
        fcvtzs          v22.4s, v18.4s, #31
        ld1             {v19.4s}, [x5], #16
        sri             v7.4s,  v5.4s,  #16
        st1             {v6.4s},  [x0], #16
        fcvtzs          v23.4s, v19.4s, #31
        st1             {v7.4s},  [x0], #16
        sri             v22.4s, v20.4s, #16
        ld1             {v0.4s},  [x4], #16
        sri             v23.4s, v21.4s, #16
        st1             {v22.4s}, [x0], #16
        fcvtzs          v4.4s,  v0.4s,  #31
        ld1             {v1.4s},  [x4], #16
        fcvtzs          v5.4s,  v1.4s,  #31
        ld1             {v2.4s},  [x5], #16
        fcvtzs          v6.4s,  v2.4s,  #31
        ld1             {v3.4s},  [x5], #16
        fcvtzs          v7.4s,  v3.4s,  #31
        st1             {v23.4s}, [x0], #16
        b.ne            1b
        ands            w2,  w2,  #15
        b.eq            3f
2:      sri             v6.4s,  v4.4s,  #16
        ld1             {v0.4s},  [x4], #16
        fcvtzs          v0.4s,  v0.4s,  #31
        ld1             {v1.4s},  [x4], #16
        fcvtzs          v1.4s,  v1.4s,  #31
        ld1             {v2.4s},  [x5], #16
        fcvtzs          v2.4s,  v2.4s,  #31
        sri             v7.4s,  v5.4s,  #16
        ld1             {v3.4s},  [x5], #16
        fcvtzs          v3.4s,  v3.4s,  #31
        sri             v2.4s,  v0.4s,  #16
        st1             {v6.4s,v7.4s},  [x0], #32
        sri             v3.4s,  v1.4s,  #16
        st1             {v2.4s,v3.4s},  [x0], #32
        ret
3:      sri             v6.4s,  v4.4s,  #16
        sri             v7.4s,  v5.4s,  #16
        st1             {v6.4s,v7.4s},  [x0]
        ret
endfunc

function swri_oldapi_conv_fltp_to_s16_nch_neon, export=1
        sxtw            x3,  w3
        cmp             w3,  #2
        b.eq            oldapi_conv_fltp_to_s16_2ch_neon
        b.gt            1f
        ldr             x1,  [x1]
        b               oldapi_conv_flt_to_s16_neon
1:
        cmp             w3,  #4
        lsl             x12, x3,  #1
        b.lt            4f

5:      // 4 channels
        ldp             x4, x5, [x1], #16
        ldp             x6, x7, [x1], #16
        mov             w9,  w2
        mov             x8,  x0
        ld1             {v4.4s},        [x4], #16
        fcvtzs          v4.4s,  v4.4s,  #31
        ld1             {v5.4s},        [x5], #16
        fcvtzs          v5.4s,  v5.4s,  #31
        ld1             {v6.4s},        [x6], #16
        fcvtzs          v6.4s, v6.4s, #31
        ld1             {v7.4s},        [x7], #16
        fcvtzs          v7.4s, v7.4s, #31
6:
        subs            w9,  w9,  #8
        ld1             {v0.4s},        [x4], #16
        fcvtzs          v0.4s,  v0.4s,  #31
        sri             v5.4s,  v4.4s,  #16
        ld1             {v1.4s},        [x5], #16
        fcvtzs          v1.4s,  v1.4s,  #31
        sri             v7.4s,  v6.4s,  #16
        ld1             {v2.4s},        [x6], #16
        fcvtzs          v2.4s,  v2.4s,  #31
        zip1            v16.4s, v5.4s,  v7.4s
        ld1             {v3.4s},        [x7], #16
        fcvtzs          v3.4s,  v3.4s,  #31
        zip2            v17.4s, v5.4s,  v7.4s
        st1             {v16.d}[0],     [x8], x12
        sri             v1.4s,  v0.4s,  #16
        st1             {v16.d}[1],     [x8], x12
        sri             v3.4s,  v2.4s,  #16
        st1             {v17.d}[0],     [x8], x12
        zip1            v18.4s, v1.4s,  v3.4s
        st1             {v17.d}[1],     [x8], x12
        zip2            v19.4s, v1.4s,  v3.4s
        b.eq            7f
        ld1             {v4.4s},        [x4], #16
        fcvtzs          v4.4s,  v4.4s,  #31
        st1             {v18.d}[0],     [x8], x12
        ld1             {v5.4s},        [x5], #16
        fcvtzs          v5.4s,  v5.4s,  #31
        st1             {v18.d}[1],     [x8], x12
        ld1             {v6.4s},    [x6], #16
        fcvtzs          v6.4s, v6.4s, #31
        st1             {v19.d}[0],     [x8], x12
        ld1             {v7.4s},    [x7], #16
        fcvtzs          v7.4s, v7.4s, #31
        st1             {v19.d}[1],     [x8], x12
        b               6b
7:
        st1             {v18.d}[0],     [x8], x12
        st1             {v18.d}[1],     [x8], x12
        st1             {v19.d}[0],     [x8], x12
        st1             {v19.d}[1],     [x8], x12
        subs            w3,  w3,  #4
        b.eq            end
        cmp             w3,  #4
        add             x0,  x0,  #8
        b.ge            5b

4:      // 2 channels
        cmp             w3,  #2
        b.lt            4f
        ldp             x4,  x5,  [x1], #16
        mov             w9,  w2
        mov             x8,  x0
        tst             w9,  #8
        ld1             {v4.4s},        [x4], #16
        fcvtzs          v4.4s,  v4.4s,  #31
        ld1             {v5.4s},        [x5], #16
        fcvtzs          v5.4s,  v5.4s,  #31
        ld1             {v6.4s},        [x4], #16
        fcvtzs          v6.4s,  v6.4s,  #31
        ld1             {v7.4s},        [x5], #16
        fcvtzs          v7.4s,  v7.4s,  #31
        b.eq            6f
        subs            w9,  w9,  #8
        b.eq            7f
        sri             v5.4s,  v4.4s,  #16
        ld1             {v4.4s},        [x4], #16
        fcvtzs          v4.4s,  v4.4s,  #31
        st1             {v5.s}[0],      [x8], x12
        sri             v7.4s,  v6.4s,  #16
        st1             {v5.s}[1],      [x8], x12
        ld1             {v6.4s},        [x4], #16
        fcvtzs          v6.4s,  v6.4s, #31
        st1             {v5.s}[2],      [x8], x12
        st1             {v5.s}[3],      [x8], x12
        st1             {v7.s}[0],      [x8], x12
        st1             {v7.s}[1],      [x8], x12
        ld1             {v5.4s},        [x5], #16
        fcvtzs          v5.4s,  v5.4s,  #31
        st1             {v7.s}[2],      [x8], x12
        st1             {v7.s}[3],      [x8], x12
        ld1             {v7.4s},        [x5], #16
        fcvtzs          v7.4s,  v7.4s,  #31
6:
        subs            w9,  w9,  #16
        ld1             {v0.4s},        [x4], #16
        sri             v5.4s,  v4.4s,  #16
        fcvtzs          v0.4s,  v0.4s,  #31
        ld1             {v1.4s},        [x5], #16
        sri             v7.4s,  v6.4s,  #16
        st1             {v5.s}[0],      [x8], x12
        st1             {v5.s}[1],      [x8], x12
        fcvtzs          v1.4s,  v1.4s,  #31
        st1             {v5.s}[2],      [x8], x12
        st1             {v5.s}[3],      [x8], x12
        ld1             {v2.4s},        [x4], #16
        st1             {v7.s}[0],      [x8], x12
        fcvtzs          v2.4s,  v2.4s,  #31
        st1             {v7.s}[1],      [x8], x12
        ld1             {v3.4s},        [x5], #16
        st1             {v7.s}[2],      [x8], x12
        fcvtzs          v3.4s,  v3.4s,  #31
        st1             {v7.s}[3],      [x8], x12
        sri             v1.4s,  v0.4s,  #16
        sri             v3.4s,  v2.4s,  #16
        b.eq            6f
        ld1             {v4.4s},        [x4], #16
        st1             {v1.s}[0],      [x8], x12
        fcvtzs          v4.4s,  v4.4s,  #31
        st1             {v1.s}[1],      [x8], x12
        ld1             {v5.4s},        [x5], #16
        st1             {v1.s}[2],      [x8], x12
        fcvtzs          v5.4s,  v5.4s,  #31
        st1             {v1.s}[3],      [x8], x12
        ld1             {v6.4s},        [x4], #16
        st1             {v3.s}[0],      [x8], x12
        fcvtzs          v6.4s,  v6.4s,  #31
        st1             {v3.s}[1],      [x8], x12
        ld1             {v7.4s},        [x5], #16
        st1             {v3.s}[2],      [x8], x12
        fcvtzs          v7.4s,  v7.4s,  #31
        st1             {v3.s}[3],      [x8], x12
        b.gt            6b
6:
        st1             {v1.s}[0],      [x8], x12
        st1             {v1.s}[1],      [x8], x12
        st1             {v1.s}[2],      [x8], x12
        st1             {v1.s}[3],      [x8], x12
        st1             {v3.s}[0],      [x8], x12
        st1             {v3.s}[1],      [x8], x12
        st1             {v3.s}[2],      [x8], x12
        st1             {v3.s}[3],      [x8], x12
        b               8f
7:
        sri             v5.4s,  v4.4s,  #16
        sri             v7.4s,  v6.4s,  #16
        st1             {v5.s}[0],      [x8], x12
        st1             {v5.s}[1],      [x8], x12
        st1             {v5.s}[2],      [x8], x12
        st1             {v5.s}[3],      [x8], x12
        st1             {v7.s}[0],      [x8], x12
        st1             {v7.s}[1],      [x8], x12
        st1             {v7.s}[2],      [x8], x12
        st1             {v7.s}[3],      [x8], x12
8:
        subs            w3,  w3,  #2
        add             x0,  x0,  #4
        b.eq            end

4:      // 1 channel
        ldr             x4,  [x1]
        tst             w2,  #8
        mov             w9,  w2
        mov             x5,  x0
        ld1             {v0.4s},        [x4], #16
        fcvtzs          v0.4s,  v0.4s,  #31
        ld1             {v1.4s},        [x4], #16
        fcvtzs          v1.4s,  v1.4s,  #31
        b.ne            8f
6:
        subs            w9,  w9,  #16
        ld1             {v2.4s},        [x4], #16
        fcvtzs          v2.4s,  v2.4s,  #31
        ld1             {v3.4s},        [x4], #16
        fcvtzs          v3.4s,  v3.4s,  #31
        st1             {v0.h}[1],      [x5], x12
        st1             {v0.h}[3],      [x5], x12
        st1             {v0.h}[5],      [x5], x12
        st1             {v0.h}[7],      [x5], x12
        st1             {v1.h}[1],      [x5], x12
        st1             {v1.h}[3],      [x5], x12
        st1             {v1.h}[5],      [x5], x12
        st1             {v1.h}[7],      [x5], x12
        b.eq            7f
        ld1             {v0.4s},        [x4], #16
        fcvtzs          v0.4s,  v0.4s,  #31
        ld1             {v1.4s},        [x4], #16
        fcvtzs          v1.4s,  v1.4s,  #31
7:
        st1             {v2.h}[1],      [x5], x12
        st1             {v2.h}[3],      [x5], x12
        st1             {v2.h}[5],      [x5], x12
        st1             {v2.h}[7],      [x5], x12
        st1             {v3.h}[1],      [x5], x12
        st1             {v3.h}[3],      [x5], x12
        st1             {v3.h}[5],      [x5], x12
        st1             {v3.h}[7],      [x5], x12
        b.gt            6b
        ret
8:
        subs            w9,  w9,  #8
        st1             {v0.h}[1],      [x5], x12
        st1             {v0.h}[3],      [x5], x12
        st1             {v0.h}[5],      [x5], x12
        st1             {v0.h}[7],      [x5], x12
        st1             {v1.h}[1],      [x5], x12
        st1             {v1.h}[3],      [x5], x12
        st1             {v1.h}[5],      [x5], x12
        st1             {v1.h}[7],      [x5], x12
        b.eq            end
        ld1             {v0.4s},        [x4], #16
        fcvtzs          v0.4s,  v0.4s,  #31
        ld1             {v1.4s},        [x4], #16
        fcvtzs          v1.4s,  v1.4s,  #31
        b               6b
end:
        ret
endfunc

/*
 * Deckard AArch64 NEON Full AudioConvert Suite
 * Calling convention: void fn(uint8_t **dst, const uint8_t **src, int len)
 * Caller guarantees len > 0 and (len % 16) == 0.
 * Zero alignment restriction (AArch64 ld/st handle arbitrary alignment cleanly).
 */

/* ========================================================================= */
/* 1. Same-layout (planar->planar / packed->packed) conversions, 16 smp/iter */
/* ========================================================================= */

function ff_int16_to_int32_neon, export=1
        ldr             x0, [x0]
        ldr             x1, [x1]
1:
        ldp             q0, q1, [x1], #32
        shll            v2.4s,  v0.4h, #16
        shll2           v3.4s,  v0.8h, #16
        shll            v4.4s,  v1.4h, #16
        shll2           v5.4s,  v1.8h, #16
        subs            w2, w2, #16
        stp             q2, q3, [x0], #32
        stp             q4, q5, [x0], #32
        b.gt            1b
        ret
endfunc

function ff_int32_to_int16_neon, export=1
        ldr             x0, [x0]
        ldr             x1, [x1]
1:
        ldp             q0, q1, [x1], #32
        ldp             q2, q3, [x1], #32
        shrn            v0.4h,  v0.4s, #16
        shrn2           v0.8h,  v1.4s, #16
        shrn            v2.4h,  v2.4s, #16
        shrn2           v2.8h,  v3.4s, #16
        subs            w2, w2, #16
        stp             q0, q2, [x0], #32
        b.gt            1b
        ret
endfunc

function ff_int16_to_float_neon, export=1
        ldr             x0, [x0]
        ldr             x1, [x1]
1:
        ldp             q0, q1, [x1], #32
        sxtl            v2.4s,  v0.4h
        sxtl2           v3.4s,  v0.8h
        sxtl            v4.4s,  v1.4h
        sxtl2           v5.4s,  v1.8h
        scvtf           v2.4s,  v2.4s, #15
        scvtf           v3.4s,  v3.4s, #15
        scvtf           v4.4s,  v4.4s, #15
        scvtf           v5.4s,  v5.4s, #15
        subs            w2, w2, #16
        stp             q2, q3, [x0], #32
        stp             q4, q5, [x0], #32
        b.gt            1b
        ret
endfunc

function ff_int32_to_float_neon, export=1
        ldr             x0, [x0]
        ldr             x1, [x1]
1:
        ldp             q0, q1, [x1], #32
        ldp             q2, q3, [x1], #32
        scvtf           v0.4s,  v0.4s, #31
        scvtf           v1.4s,  v1.4s, #31
        scvtf           v2.4s,  v2.4s, #31
        scvtf           v3.4s,  v3.4s, #31
        subs            w2, w2, #16
        stp             q0, q1, [x0], #32
        stp             q2, q3, [x0], #32
        b.gt            1b
        ret
endfunc

function ff_float_to_int32_neon, export=1
        ldr             x0, [x0]
        ldr             x1, [x1]
        mov             w3, #0
        movk            w3, #0x4f00, lsl #16    // 2147483648.0f (2^31)
        dup             v16.4s, w3
1:
        ldp             q0, q1, [x1], #32
        ldp             q2, q3, [x1], #32
        fmul            v0.4s,  v0.4s, v16.4s
        fmul            v1.4s,  v1.4s, v16.4s
        fmul            v2.4s,  v2.4s, v16.4s
        fmul            v3.4s,  v3.4s, v16.4s
        fcvtns          v0.4s,  v0.4s
        fcvtns          v1.4s,  v1.4s
        fcvtns          v2.4s,  v2.4s
        fcvtns          v3.4s,  v3.4s
        subs            w2, w2, #16
        stp             q0, q1, [x0], #32
        stp             q2, q3, [x0], #32
        b.gt            1b
        ret
endfunc

function ff_float_to_int16_neon, export=1
        ldr             x0, [x0]
        ldr             x1, [x1]
        mov             w3, #0
        movk            w3, #0x4700, lsl #16    // 32768.0f (2^15)
        dup             v16.4s, w3
1:
        ldp             q0, q1, [x1], #32
        ldp             q2, q3, [x1], #32
        fmul            v0.4s,  v0.4s, v16.4s
        fmul            v1.4s,  v1.4s, v16.4s
        fmul            v2.4s,  v2.4s, v16.4s
        fmul            v3.4s,  v3.4s, v16.4s
        fcvtns          v0.4s,  v0.4s
        fcvtns          v1.4s,  v1.4s
        fcvtns          v2.4s,  v2.4s
        fcvtns          v3.4s,  v3.4s
        sqxtn           v0.4h,  v0.4s
        sqxtn2          v0.8h,  v1.4s
        sqxtn           v2.4h,  v2.4s
        sqxtn2          v2.8h,  v3.4s
        subs            w2, w2, #16
        stp             q0, q2, [x0], #32
        b.gt            1b
        ret
endfunc

/* ========================================================================= */
/* 2. 2-Channel Pack (planar -> packed) & Unpack (packed -> planar)          */
/* ========================================================================= */

function ff_pack_2ch_int32_to_int32_neon, export=1
        ldr             x0, [x0]
        ldp             x3, x4, [x1]
1:
        ldp             q0, q1, [x3], #32
        ldp             q2, q3, [x4], #32
        zip1            v4.4s, v0.4s, v2.4s
        zip2            v5.4s, v0.4s, v2.4s
        zip1            v6.4s, v1.4s, v3.4s
        zip2            v7.4s, v1.4s, v3.4s
        subs            w2, w2, #8
        stp             q4, q5, [x0], #32
        stp             q6, q7, [x0], #32
        b.gt            1b
        ret
endfunc

function ff_unpack_2ch_int32_to_int32_neon, export=1
        ldp             x3, x4, [x0]
        ldr             x1, [x1]
1:
        ldp             q0, q1, [x1], #32
        ldp             q2, q3, [x1], #32
        uzp1            v4.4s, v0.4s, v1.4s
        uzp2            v5.4s, v0.4s, v1.4s
        uzp1            v6.4s, v2.4s, v3.4s
        uzp2            v7.4s, v2.4s, v3.4s
        subs            w2, w2, #8
        stp             q4, q6, [x3], #32
        stp             q5, q7, [x4], #32
        b.gt            1b
        ret
endfunc

function ff_pack_2ch_int16_to_int16_neon, export=1
        ldr             x0, [x0]
        ldp             x3, x4, [x1]
1:
        ldp             q0, q1, [x3], #32
        ldp             q2, q3, [x4], #32
        zip1            v4.8h, v0.8h, v2.8h
        zip2            v5.8h, v0.8h, v2.8h
        zip1            v6.8h, v1.8h, v3.8h
        zip2            v7.8h, v1.8h, v3.8h
        subs            w2, w2, #16
        stp             q4, q5, [x0], #32
        stp             q6, q7, [x0], #32
        b.gt            1b
        ret
endfunc

function ff_unpack_2ch_int16_to_int16_neon, export=1
        ldp             x3, x4, [x0]
        ldr             x1, [x1]
1:
        ldp             q0, q1, [x1], #32
        ldp             q2, q3, [x1], #32
        uzp1            v4.8h, v0.8h, v1.8h
        uzp2            v5.8h, v0.8h, v1.8h
        uzp1            v6.8h, v2.8h, v3.8h
        uzp2            v7.8h, v2.8h, v3.8h
        subs            w2, w2, #16
        stp             q4, q6, [x3], #32
        stp             q5, q7, [x4], #32
        b.gt            1b
        ret
endfunc

function ff_pack_2ch_int16_to_int32_neon, export=1
        ldr             x0, [x0]
        ldp             x3, x4, [x1]
1:
        ldr             q0, [x3], #16
        ldr             q1, [x4], #16
        zip1            v2.8h, v0.8h, v1.8h
        zip2            v3.8h, v0.8h, v1.8h
        shll            v4.4s, v2.4h, #16
        shll2           v5.4s, v2.8h, #16
        shll            v6.4s, v3.4h, #16
        shll2           v7.4s, v3.8h, #16
        subs            w2, w2, #8
        stp             q4, q5, [x0], #32
        stp             q6, q7, [x0], #32
        b.gt            1b
        ret
endfunc

function ff_unpack_2ch_int16_to_int32_neon, export=1
        ldp             x3, x4, [x0]
        ldr             x1, [x1]
1:
        ldp             q0, q1, [x1], #32
        uzp1            v2.8h, v0.8h, v1.8h
        uzp2            v3.8h, v0.8h, v1.8h
        shll            v4.4s, v2.4h, #16
        shll2           v5.4s, v2.8h, #16
        shll            v6.4s, v3.4h, #16
        shll2           v7.4s, v3.8h, #16
        subs            w2, w2, #8
        stp             q4, q5, [x3], #32
        stp             q6, q7, [x4], #32
        b.gt            1b
        ret
endfunc

function ff_pack_2ch_int32_to_int16_neon, export=1
        ldr             x0, [x0]
        ldp             x3, x4, [x1]
1:
        ldp             q0, q1, [x3], #32
        ldp             q2, q3, [x4], #32
        shrn            v0.4h,  v0.4s, #16
        shrn2           v0.8h,  v1.4s, #16
        shrn            v2.4h,  v2.4s, #16
        shrn2           v2.8h,  v3.4s, #16
        zip1            v4.8h,  v0.8h, v2.8h
        zip2            v5.8h,  v0.8h, v2.8h
        subs            w2, w2, #8
        stp             q4, q5, [x0], #32
        b.gt            1b
        ret
endfunc

function ff_unpack_2ch_int32_to_int16_neon, export=1
        ldp             x3, x4, [x0]
        ldr             x1, [x1]
1:
        ldp             q0, q1, [x1], #32
        ldp             q2, q3, [x1], #32
        shrn            v0.4h,  v0.4s, #16
        shrn2           v0.8h,  v1.4s, #16
        shrn            v2.4h,  v2.4s, #16
        shrn2           v2.8h,  v3.4s, #16
        uzp1            v4.8h,  v0.8h, v2.8h
        uzp2            v5.8h,  v0.8h, v2.8h
        subs            w2, w2, #8
        str             q4, [x3], #16
        str             q5, [x4], #16
        b.gt            1b
        ret
endfunc

function ff_pack_2ch_int32_to_float_neon, export=1
        ldr             x0, [x0]
        ldp             x3, x4, [x1]
1:
        ldp             q0, q1, [x3], #32
        ldp             q2, q3, [x4], #32
        scvtf           v0.4s, v0.4s, #31
        scvtf           v1.4s, v1.4s, #31
        scvtf           v2.4s, v2.4s, #31
        scvtf           v3.4s, v3.4s, #31
        zip1            v4.4s, v0.4s, v2.4s
        zip2            v5.4s, v0.4s, v2.4s
        zip1            v6.4s, v1.4s, v3.4s
        zip2            v7.4s, v1.4s, v3.4s
        subs            w2, w2, #8
        stp             q4, q5, [x0], #32
        stp             q6, q7, [x0], #32
        b.gt            1b
        ret
endfunc

function ff_unpack_2ch_int32_to_float_neon, export=1
        ldp             x3, x4, [x0]
        ldr             x1, [x1]
1:
        ldp             q0, q1, [x1], #32
        ldp             q2, q3, [x1], #32
        uzp1            v4.4s, v0.4s, v1.4s
        uzp2            v5.4s, v0.4s, v1.4s
        uzp1            v6.4s, v2.4s, v3.4s
        uzp2            v7.4s, v2.4s, v3.4s
        scvtf           v4.4s, v4.4s, #31
        scvtf           v5.4s, v5.4s, #31
        scvtf           v6.4s, v6.4s, #31
        scvtf           v7.4s, v7.4s, #31
        subs            w2, w2, #8
        stp             q4, q6, [x3], #32
        stp             q5, q7, [x4], #32
        b.gt            1b
        ret
endfunc

function ff_pack_2ch_float_to_int32_neon, export=1
        ldr             x0, [x0]
        ldp             x3, x4, [x1]
        mov             w5, #0
        movk            w5, #0x4f00, lsl #16
        dup             v16.4s, w5
1:
        ldp             q0, q1, [x3], #32
        ldp             q2, q3, [x4], #32
        fmul            v0.4s, v0.4s, v16.4s
        fmul            v1.4s, v1.4s, v16.4s
        fmul            v2.4s, v2.4s, v16.4s
        fmul            v3.4s, v3.4s, v16.4s
        fcvtns          v0.4s, v0.4s
        fcvtns          v1.4s, v1.4s
        fcvtns          v2.4s, v2.4s
        fcvtns          v3.4s, v3.4s
        zip1            v4.4s, v0.4s, v2.4s
        zip2            v5.4s, v0.4s, v2.4s
        zip1            v6.4s, v1.4s, v3.4s
        zip2            v7.4s, v1.4s, v3.4s
        subs            w2, w2, #8
        stp             q4, q5, [x0], #32
        stp             q6, q7, [x0], #32
        b.gt            1b
        ret
endfunc

function ff_unpack_2ch_float_to_int32_neon, export=1
        ldp             x3, x4, [x0]
        ldr             x1, [x1]
        mov             w5, #0
        movk            w5, #0x4f00, lsl #16
        dup             v16.4s, w5
1:
        ldp             q0, q1, [x1], #32
        ldp             q2, q3, [x1], #32
        fmul            v0.4s, v0.4s, v16.4s
        fmul            v1.4s, v1.4s, v16.4s
        fmul            v2.4s, v2.4s, v16.4s
        fmul            v3.4s, v3.4s, v16.4s
        fcvtns          v0.4s, v0.4s
        fcvtns          v1.4s, v1.4s
        fcvtns          v2.4s, v2.4s
        fcvtns          v3.4s, v3.4s
        uzp1            v4.4s, v0.4s, v1.4s
        uzp2            v5.4s, v0.4s, v1.4s
        uzp1            v6.4s, v2.4s, v3.4s
        uzp2            v7.4s, v2.4s, v3.4s
        subs            w2, w2, #8
        stp             q4, q6, [x3], #32
        stp             q5, q7, [x4], #32
        b.gt            1b
        ret
endfunc

function ff_pack_2ch_int16_to_float_neon, export=1
        ldr             x0, [x0]
        ldp             x3, x4, [x1]
1:
        ldr             q0, [x3], #16
        ldr             q1, [x4], #16
        zip1            v2.8h, v0.8h, v1.8h
        zip2            v3.8h, v0.8h, v1.8h
        sxtl            v4.4s, v2.4h
        sxtl2           v5.4s, v2.8h
        sxtl            v6.4s, v3.4h
        sxtl2           v7.4s, v3.8h
        scvtf           v4.4s, v4.4s, #15
        scvtf           v5.4s, v5.4s, #15
        scvtf           v6.4s, v6.4s, #15
        scvtf           v7.4s, v7.4s, #15
        subs            w2, w2, #8
        stp             q4, q5, [x0], #32
        stp             q6, q7, [x0], #32
        b.gt            1b
        ret
endfunc

function ff_unpack_2ch_int16_to_float_neon, export=1
        ldp             x3, x4, [x0]
        ldr             x1, [x1]
1:
        ldp             q0, q1, [x1], #32
        uzp1            v2.8h, v0.8h, v1.8h
        uzp2            v3.8h, v0.8h, v1.8h
        sxtl            v4.4s, v2.4h
        sxtl2           v5.4s, v2.8h
        sxtl            v6.4s, v3.4h
        sxtl2           v7.4s, v3.8h
        scvtf           v4.4s, v4.4s, #15
        scvtf           v5.4s, v5.4s, #15
        scvtf           v6.4s, v6.4s, #15
        scvtf           v7.4s, v7.4s, #15
        subs            w2, w2, #8
        stp             q4, q5, [x3], #32
        stp             q6, q7, [x4], #32
        b.gt            1b
        ret
endfunc

function ff_pack_2ch_float_to_int16_neon, export=1
        ldr             x0, [x0]
        ldp             x3, x4, [x1]
        mov             w5, #0
        movk            w5, #0x4700, lsl #16
        dup             v16.4s, w5
1:
        ldp             q0, q1, [x3], #32
        ldp             q2, q3, [x4], #32
        fmul            v0.4s, v0.4s, v16.4s
        fmul            v1.4s, v1.4s, v16.4s
        fmul            v2.4s, v2.4s, v16.4s
        fmul            v3.4s, v3.4s, v16.4s
        fcvtns          v0.4s, v0.4s
        fcvtns          v1.4s, v1.4s
        fcvtns          v2.4s, v2.4s
        fcvtns          v3.4s, v3.4s
        sqxtn           v0.4h, v0.4s
        sqxtn2          v0.8h, v1.4s
        sqxtn           v2.4h, v2.4s
        sqxtn2          v2.8h, v3.4s
        zip1            v4.8h, v0.8h, v2.8h
        zip2            v5.8h, v0.8h, v2.8h
        subs            w2, w2, #8
        stp             q4, q5, [x0], #32
        b.gt            1b
        ret
endfunc

function ff_unpack_2ch_float_to_int16_neon, export=1
        ldp             x3, x4, [x0]
        ldr             x1, [x1]
        mov             w5, #0
        movk            w5, #0x4700, lsl #16
        dup             v16.4s, w5
1:
        ldp             q0, q1, [x1], #32
        ldp             q2, q3, [x1], #32
        fmul            v0.4s, v0.4s, v16.4s
        fmul            v1.4s, v1.4s, v16.4s
        fmul            v2.4s, v2.4s, v16.4s
        fmul            v3.4s, v3.4s, v16.4s
        fcvtns          v0.4s, v0.4s
        fcvtns          v1.4s, v1.4s
        fcvtns          v2.4s, v2.4s
        fcvtns          v3.4s, v3.4s
        sqxtn           v0.4h, v0.4s
        sqxtn2          v0.8h, v1.4s
        sqxtn           v2.4h, v2.4s
        sqxtn2          v2.8h, v3.4s
        uzp1            v4.8h, v0.8h, v2.8h
        uzp2            v5.8h, v0.8h, v2.8h
        subs            w2, w2, #8
        str             q4, [x3], #16
        str             q5, [x4], #16
        b.gt            1b
        ret
endfunc

/* ========================================================================= */
/* 3. 6-Channel (5.1) Pack & Unpack (4 frames/iter, contiguous 96B stp/ldp)  */
/* ========================================================================= */

// mode: 0 = copy32 (flt/s32), 1 = s32->flt, 2 = flt->s32
.macro PACK_6CH_32 name, mode
function ff_pack_6ch_\name\()_neon, export=1
        ldr             x0, [x0]
        ldp             x3, x4, [x1, #0]
        ldp             x5, x6, [x1, #16]
        ldp             x7, x8, [x1, #32]
    .if \mode == 2
        mov             w9, #0
        movk            w9, #0x4f00, lsl #16
        dup             v31.4s, w9
    .endif
1:
        ldr             q0, [x3], #16
        ldr             q1, [x4], #16
        ldr             q2, [x5], #16
        ldr             q3, [x6], #16
        ldr             q4, [x7], #16
        ldr             q5, [x8], #16
    .if \mode == 1
        scvtf           v0.4s, v0.4s, #31
        scvtf           v1.4s, v1.4s, #31
        scvtf           v2.4s, v2.4s, #31
        scvtf           v3.4s, v3.4s, #31
        scvtf           v4.4s, v4.4s, #31
        scvtf           v5.4s, v5.4s, #31
    .elseif \mode == 2
        fmul            v0.4s, v0.4s, v31.4s
        fmul            v1.4s, v1.4s, v31.4s
        fmul            v2.4s, v2.4s, v31.4s
        fmul            v3.4s, v3.4s, v31.4s
        fmul            v4.4s, v4.4s, v31.4s
        fmul            v5.4s, v5.4s, v31.4s
        fcvtns          v0.4s, v0.4s
        fcvtns          v1.4s, v1.4s
        fcvtns          v2.4s, v2.4s
        fcvtns          v3.4s, v3.4s
        fcvtns          v4.4s, v4.4s
        fcvtns          v5.4s, v5.4s
    .endif
        trn1            v16.4s, v0.4s, v1.4s
        trn2            v17.4s, v0.4s, v1.4s
        trn1            v18.4s, v2.4s, v3.4s
        trn2            v19.4s, v2.4s, v3.4s
        zip1            v20.2d, v16.2d, v18.2d  // f0: c0..c3
        zip1            v21.2d, v17.2d, v19.2d  // f1: c0..c3
        zip2            v22.2d, v16.2d, v18.2d  // f2: c0..c3
        zip2            v23.2d, v17.2d, v19.2d  // f3: c0..c3
        zip1            v24.4s, v4.4s,  v5.4s   // [c4_0,c5_0, c4_1,c5_1]
        zip2            v25.4s, v4.4s,  v5.4s   // [c4_2,c5_2, c4_3,c5_3]
        zip1            v26.2d, v24.2d, v21.2d  // [c4_0,c5_0, c0_1,c1_1]
        zip2            v27.2d, v21.2d, v24.2d  // [c2_1,c3_1, c4_1,c5_1]
        zip1            v28.2d, v25.2d, v23.2d  // [c4_2,c5_2, c0_3,c1_3]
        zip2            v29.2d, v23.2d, v25.2d  // [c2_3,c3_3, c4_3,c5_3]
        subs            w2, w2, #4
        stp             q20, q26, [x0], #32
        stp             q27, q22, [x0], #32
        stp             q28, q29, [x0], #32
        b.gt            1b
        ret
endfunc
.endm

.macro UNPACK_6CH_32 name, mode
function ff_unpack_6ch_\name\()_neon, export=1
        ldp             x3, x4, [x0, #0]
        ldp             x5, x6, [x0, #16]
        ldp             x7, x8, [x0, #32]
        ldr             x1, [x1]
    .if \mode == 2
        mov             w9, #0
        movk            w9, #0x4f00, lsl #16
        dup             v31.4s, w9
    .endif
1:
        ldp             q20, q26, [x1], #32
        ldp             q27, q22, [x1], #32
        ldp             q28, q29, [x1], #32
        ext             v21.16b, v26.16b, v27.16b, #8   // f1: c0..c3
        mov             v24.16b, v26.16b
        ins             v24.d[1], v27.d[1]              // [c4_0,c5_0, c4_1,c5_1]
        ext             v23.16b, v28.16b, v29.16b, #8   // f3: c0..c3
        mov             v25.16b, v28.16b
        ins             v25.d[1], v29.d[1]              // [c4_2,c5_2, c4_3,c5_3]
        trn1            v16.4s, v20.4s, v21.4s
        trn2            v17.4s, v20.4s, v21.4s
        trn1            v18.4s, v22.4s, v23.4s
        trn2            v19.4s, v22.4s, v23.4s
        zip1            v0.2d,  v16.2d, v18.2d          // ch0
        zip1            v1.2d,  v17.2d, v19.2d          // ch1
        zip2            v2.2d,  v16.2d, v18.2d          // ch2
        zip2            v3.2d,  v17.2d, v19.2d          // ch3
        uzp1            v4.4s,  v24.4s, v25.4s          // ch4
        uzp2            v5.4s,  v24.4s, v25.4s          // ch5
    .if \mode == 1
        scvtf           v0.4s, v0.4s, #31
        scvtf           v1.4s, v1.4s, #31
        scvtf           v2.4s, v2.4s, #31
        scvtf           v3.4s, v3.4s, #31
        scvtf           v4.4s, v4.4s, #31
        scvtf           v5.4s, v5.4s, #31
    .elseif \mode == 2
        fmul            v0.4s, v0.4s, v31.4s
        fmul            v1.4s, v1.4s, v31.4s
        fmul            v2.4s, v2.4s, v31.4s
        fmul            v3.4s, v3.4s, v31.4s
        fmul            v4.4s, v4.4s, v31.4s
        fmul            v5.4s, v5.4s, v31.4s
        fcvtns          v0.4s, v0.4s
        fcvtns          v1.4s, v1.4s
        fcvtns          v2.4s, v2.4s
        fcvtns          v3.4s, v3.4s
        fcvtns          v4.4s, v4.4s
        fcvtns          v5.4s, v5.4s
    .endif
        subs            w2, w2, #4
        str             q0, [x3], #16
        str             q1, [x4], #16
        str             q2, [x5], #16
        str             q3, [x6], #16
        str             q4, [x7], #16
        str             q5, [x8], #16
        b.gt            1b
        ret
endfunc
.endm

PACK_6CH_32   float_to_float, 0
PACK_6CH_32   int32_to_float, 1
PACK_6CH_32   float_to_int32, 2
UNPACK_6CH_32 float_to_float, 0
UNPACK_6CH_32 int32_to_float, 1
UNPACK_6CH_32 float_to_int32, 2

// 6-channel 16-bit pack/unpack (4 frames/iter, contiguous 48 bytes)
function ff_pack_6ch_int16_to_int16_neon, export=1
        ldr             x0, [x0]
        ldp             x3, x4, [x1, #0]
        ldp             x5, x6, [x1, #16]
        ldp             x7, x8, [x1, #32]
1:
        ldr             d0, [x3], #8
        ldr             d1, [x4], #8
        ldr             d2, [x5], #8
        ldr             d3, [x6], #8
        ldr             d4, [x7], #8
        ldr             d5, [x8], #8
        trn1            v16.4h, v0.4h, v1.4h    // [c0_0,c1_0, c0_2,c1_2]
        trn2            v17.4h, v0.4h, v1.4h    // [c0_1,c1_1, c0_3,c1_3]
        trn1            v18.4h, v2.4h, v3.4h    // [c2_0,c3_0, c2_2,c3_2]
        trn2            v19.4h, v2.4h, v3.4h    // [c2_1,c3_1, c2_3,c3_3]
        zip1            v20.2s, v16.2s, v18.2s  // f0: c0..c3 (d20)
        zip1            v21.2s, v17.2s, v19.2s  // f1: c0..c3 (d21)
        zip2            v22.2s, v16.2s, v18.2s  // f2: c0..c3 (d22)
        zip2            v23.2s, v17.2s, v19.2s  // f3: c0..c3 (d23)
        zip1            v24.4h, v4.4h,  v5.4h   // [c4_0,c5_0, c4_1,c5_1] (d24)
        zip2            v25.4h, v4.4h,  v5.4h   // [c4_2,c5_2, c4_3,c5_3] (d25)
        // Pack 48 bytes into q26, q27, q28:
        // q26 = [f0:c0..3 (8B) | f0:c4,5 (4B) | f1:c0,1 (4B)]
        zip1            v26.2s, v24.2s, v21.2s  // [c4_0,c5_0, c0_1,c1_1] (d26)
        ins             v20.d[1], v26.d[0]      // q20 = bytes 0..15
        zip2            v27.2s, v21.2s, v24.2s  // [c2_1,c3_1, c4_1,c5_1] (d27)
        ins             v27.d[1], v22.d[0]      // q27 = bytes 16..31
        zip1            v28.2s, v25.2s, v23.2s  // [c4_2,c5_2, c0_3,c1_3] (d28)
        zip2            v29.2s, v23.2s, v25.2s  // [c2_3,c3_3, c4_3,c5_3] (d29)
        ins             v28.d[1], v29.d[0]      // q28 = bytes 32..47
        subs            w2, w2, #4
        stp             q20, q27, [x0], #32
        str             q28, [x0], #16
        b.gt            1b
        ret
endfunc

function ff_unpack_6ch_int16_to_int16_neon, export=1
        ldp             x3, x4, [x0, #0]
        ldp             x5, x6, [x0, #16]
        ldp             x7, x8, [x0, #32]
        ldr             x1, [x1]
1:
        ldp             q20, q27, [x1], #32
        ldr             q28, [x1], #16
        // q20 = [f0:0..3 | f0:4,5, f1:0,1]
        // q27 = [f1:2,3, f1:4,5 | f2:0..3]
        // q28 = [f2:4,5, f3:0,1 | f3:2,3, f3:4,5]
        ext             v21.16b, v20.16b, v27.16b, #12  // d21 = f1:0..3
        ext             v22.16b, v27.16b, v27.16b, #8   // d22 = f2:0..3
        ext             v23.16b, v28.16b, v28.16b, #4   // d23 = f3:0..3
        // ch4,5 for f0..f3:
        ext             v24.16b, v20.16b, v27.16b, #8   // s0=f0:4,5, s3=f1:4,5
        ins             v24.s[1], v27.s[1]              // d24 = [f0:4,5, f1:4,5]
        mov             v25.16b, v28.16b
        ins             v25.s[1], v28.s[3]              // d25 = [f2:4,5, f3:4,5]
        trn1            v16.4h, v20.4h, v21.4h
        trn2            v17.4h, v20.4h, v21.4h
        trn1            v18.4h, v22.4h, v23.4h
        trn2            v19.4h, v22.4h, v23.4h
        zip1            v0.2s,  v16.2s, v18.2s
        zip1            v1.2s,  v17.2s, v19.2s
        zip2            v2.2s,  v16.2s, v18.2s
        zip2            v3.2s,  v17.2s, v19.2s
        uzp1            v4.4h,  v24.4h, v25.4h
        uzp2            v5.4h,  v24.4h, v25.4h
        subs            w2, w2, #4
        str             d0, [x3], #8
        str             d1, [x4], #8
        str             d2, [x5], #8
        str             d3, [x6], #8
        str             d4, [x7], #8
        str             d5, [x8], #8
        b.gt            1b
        ret
endfunc

/* ========================================================================= */
/* 4. 8-Channel (7.1) Pack & Unpack (4 frames/iter, contiguous 128B stp/ldp) */
/* ========================================================================= */

.macro PACK_8CH_32 name, mode
function ff_pack_8ch_\name\()_neon, export=1
        ldr             x0, [x0]
        ldp             x3, x4,  [x1, #0]
        ldp             x5, x6,  [x1, #16]
        ldp             x7, x8,  [x1, #32]
        ldp             x9, x10, [x1, #48]
    .if \mode == 2
        mov             w11, #0
        movk            w11, #0x4f00, lsl #16
        dup             v31.4s, w11
    .endif
1:
        ldr             q0, [x3],  #16
        ldr             q1, [x4],  #16
        ldr             q2, [x5],  #16
        ldr             q3, [x6],  #16
        ldr             q4, [x7],  #16
        ldr             q5, [x8],  #16
        ldr             q6, [x9],  #16
        ldr             q7, [x10], #16
    .if \mode == 1
        scvtf           v0.4s, v0.4s, #31
        scvtf           v1.4s, v1.4s, #31
        scvtf           v2.4s, v2.4s, #31
        scvtf           v3.4s, v3.4s, #31
        scvtf           v4.4s, v4.4s, #31
        scvtf           v5.4s, v5.4s, #31
        scvtf           v6.4s, v6.4s, #31
        scvtf           v7.4s, v7.4s, #31
    .elseif \mode == 2
        fmul            v0.4s, v0.4s, v31.4s
        fmul            v1.4s, v1.4s, v31.4s
        fmul            v2.4s, v2.4s, v31.4s
        fmul            v3.4s, v3.4s, v31.4s
        fmul            v4.4s, v4.4s, v31.4s
        fmul            v5.4s, v5.4s, v31.4s
        fmul            v6.4s, v6.4s, v31.4s
        fmul            v7.4s, v7.4s, v31.4s
        fcvtns          v0.4s, v0.4s
        fcvtns          v1.4s, v1.4s
        fcvtns          v2.4s, v2.4s
        fcvtns          v3.4s, v3.4s
        fcvtns          v4.4s, v4.4s
        fcvtns          v5.4s, v5.4s
        fcvtns          v6.4s, v6.4s
        fcvtns          v7.4s, v7.4s
    .endif
        trn1            v16.4s, v0.4s, v1.4s
        trn2            v17.4s, v0.4s, v1.4s
        trn1            v18.4s, v2.4s, v3.4s
        trn2            v19.4s, v2.4s, v3.4s
        zip1            v20.2d, v16.2d, v18.2d  // f0: c0..c3
        zip1            v21.2d, v17.2d, v19.2d  // f1: c0..c3
        zip2            v22.2d, v16.2d, v18.2d  // f2: c0..c3
        zip2            v23.2d, v17.2d, v19.2d  // f3: c0..c3

        trn1            v16.4s, v4.4s, v5.4s
        trn2            v17.4s, v4.4s, v5.4s
        trn1            v18.4s, v6.4s, v7.4s
        trn2            v19.4s, v6.4s, v7.4s
        zip1            v24.2d, v16.2d, v18.2d  // f0: c4..c7
        zip1            v25.2d, v17.2d, v19.2d  // f1: c4..c7
        zip2            v26.2d, v16.2d, v18.2d  // f2: c4..c7
        zip2            v27.2d, v17.2d, v19.2d  // f3: c4..c7

        subs            w2, w2, #4
        stp             q20, q24, [x0], #32
        stp             q21, q25, [x0], #32
        stp             q22, q26, [x0], #32
        stp             q23, q27, [x0], #32
        b.gt            1b
        ret
endfunc
.endm

.macro UNPACK_8CH_32 name, mode
function ff_unpack_8ch_\name\()_neon, export=1
        ldp             x3, x4,  [x0, #0]
        ldp             x5, x6,  [x0, #16]
        ldp             x7, x8,  [x0, #32]
        ldp             x9, x10, [x0, #48]
        ldr             x1, [x1]
    .if \mode == 2
        mov             w11, #0
        movk            w11, #0x4f00, lsl #16
        dup             v31.4s, w11
    .endif
1:
        ldp             q20, q24, [x1], #32
        ldp             q21, q25, [x1], #32
        ldp             q22, q26, [x1], #32
        ldp             q23, q27, [x1], #32

        trn1            v16.4s, v20.4s, v21.4s
        trn2            v17.4s, v20.4s, v21.4s
        trn1            v18.4s, v22.4s, v23.4s
        trn2            v19.4s, v22.4s, v23.4s
        zip1            v0.2d,  v16.2d, v18.2d
        zip1            v1.2d,  v17.2d, v19.2d
        zip2            v2.2d,  v16.2d, v18.2d
        zip2            v3.2d,  v17.2d, v19.2d

        trn1            v16.4s, v24.4s, v25.4s
        trn2            v17.4s, v24.4s, v25.4s
        trn1            v18.4s, v26.4s, v27.4s
        trn2            v19.4s, v26.4s, v27.4s
        zip1            v4.2d,  v16.2d, v18.2d
        zip1            v5.2d,  v17.2d, v19.2d
        zip2            v6.2d,  v16.2d, v18.2d
        zip2            v7.2d,  v17.2d, v19.2d
    .if \mode == 1
        scvtf           v0.4s, v0.4s, #31
        scvtf           v1.4s, v1.4s, #31
        scvtf           v2.4s, v2.4s, #31
        scvtf           v3.4s, v3.4s, #31
        scvtf           v4.4s, v4.4s, #31
        scvtf           v5.4s, v5.4s, #31
        scvtf           v6.4s, v6.4s, #31
        scvtf           v7.4s, v7.4s, #31
    .elseif \mode == 2
        fmul            v0.4s, v0.4s, v31.4s
        fmul            v1.4s, v1.4s, v31.4s
        fmul            v2.4s, v2.4s, v31.4s
        fmul            v3.4s, v3.4s, v31.4s
        fmul            v4.4s, v4.4s, v31.4s
        fmul            v5.4s, v5.4s, v31.4s
        fmul            v6.4s, v6.4s, v31.4s
        fmul            v7.4s, v7.4s, v31.4s
        fcvtns          v0.4s, v0.4s
        fcvtns          v1.4s, v1.4s
        fcvtns          v2.4s, v2.4s
        fcvtns          v3.4s, v3.4s
        fcvtns          v4.4s, v4.4s
        fcvtns          v5.4s, v5.4s
        fcvtns          v6.4s, v6.4s
        fcvtns          v7.4s, v7.4s
    .endif
        subs            w2, w2, #4
        str             q0, [x3],  #16
        str             q1, [x4],  #16
        str             q2, [x5],  #16
        str             q3, [x6],  #16
        str             q4, [x7],  #16
        str             q5, [x8],  #16
        str             q6, [x9],  #16
        str             q7, [x10], #16
        b.gt            1b
        ret
endfunc
.endm

PACK_8CH_32   float_to_float, 0
PACK_8CH_32   int32_to_float, 1
PACK_8CH_32   float_to_int32, 2
UNPACK_8CH_32 float_to_float, 0
UNPACK_8CH_32 int32_to_float, 1
UNPACK_8CH_32 float_to_int32, 2

// 8-channel 16-bit pack/unpack (4 frames/iter, contiguous 64 bytes)
function ff_pack_8ch_int16_to_int16_neon, export=1
        ldr             x0, [x0]
        ldp             x3, x4,  [x1, #0]
        ldp             x5, x6,  [x1, #16]
        ldp             x7, x8,  [x1, #32]
        ldp             x9, x10, [x1, #48]
1:
        ldr             d0, [x3],  #8
        ldr             d1, [x4],  #8
        ldr             d2, [x5],  #8
        ldr             d3, [x6],  #8
        ldr             d4, [x7],  #8
        ldr             d5, [x8],  #8
        ldr             d6, [x9],  #8
        ldr             d7, [x10], #8
        trn1            v16.4h, v0.4h, v1.4h
        trn2            v17.4h, v0.4h, v1.4h
        trn1            v18.4h, v2.4h, v3.4h
        trn2            v19.4h, v2.4h, v3.4h
        zip1            v20.2s, v16.2s, v18.2s  // f0: c0..c3
        zip1            v21.2s, v17.2s, v19.2s  // f1: c0..c3
        zip2            v22.2s, v16.2s, v18.2s  // f2: c0..c3
        zip2            v23.2s, v17.2s, v19.2s  // f3: c0..c3

        trn1            v16.4h, v4.4h, v5.4h
        trn2            v17.4h, v4.4h, v5.4h
        trn1            v18.4h, v6.4h, v7.4h
        trn2            v19.4h, v6.4h, v7.4h
        zip1            v24.2s, v16.2s, v18.2s  // f0: c4..c7
        zip1            v25.2s, v17.2s, v19.2s  // f1: c4..c7
        zip2            v26.2s, v16.2s, v18.2s  // f2: c4..c7
        zip2            v27.2s, v17.2s, v19.2s  // f3: c4..c7

        ins             v20.d[1], v24.d[0]      // f0: c0..c7
        ins             v21.d[1], v25.d[0]      // f1: c0..c7
        ins             v22.d[1], v26.d[0]      // f2: c0..c7
        ins             v23.d[1], v27.d[0]      // f3: c0..c7
        subs            w2, w2, #4
        stp             q20, q21, [x0], #32
        stp             q22, q23, [x0], #32
        b.gt            1b
        ret
endfunc

function ff_unpack_8ch_int16_to_int16_neon, export=1
        ldp             x3, x4,  [x0, #0]
        ldp             x5, x6,  [x0, #16]
        ldp             x7, x8,  [x0, #32]
        ldp             x9, x10, [x0, #48]
        ldr             x1, [x1]
1:
        ldp             q20, q21, [x1], #32
        ldp             q22, q23, [x1], #32
        ext             v24.16b, v20.16b, v20.16b, #8
        ext             v25.16b, v21.16b, v21.16b, #8
        ext             v26.16b, v22.16b, v22.16b, #8
        ext             v27.16b, v23.16b, v23.16b, #8

        trn1            v16.4h, v20.4h, v21.4h
        trn2            v17.4h, v20.4h, v21.4h
        trn1            v18.4h, v22.4h, v23.4h
        trn2            v19.4h, v22.4h, v23.4h
        zip1            v0.2s,  v16.2s, v18.2s
        zip1            v1.2s,  v17.2s, v19.2s
        zip2            v2.2s,  v16.2s, v18.2s
        zip2            v3.2s,  v17.2s, v19.2s

        trn1            v16.4h, v24.4h, v25.4h
        trn2            v17.4h, v24.4h, v25.4h
        trn1            v18.4h, v26.4h, v27.4h
        trn2            v19.4h, v26.4h, v27.4h
        zip1            v4.2s,  v16.2s, v18.2s
        zip1            v5.2s,  v17.2s, v19.2s
        zip2            v6.2s,  v16.2s, v18.2s
        zip2            v7.2s,  v17.2s, v19.2s

        subs            w2, w2, #4
        str             d0, [x3],  #8
        str             d1, [x4],  #8
        str             d2, [x5],  #8
        str             d3, [x6],  #8
        str             d4, [x7],  #8
        str             d5, [x8],  #8
        str             d6, [x9],  #8
        str             d7, [x10], #8
        b.gt            1b
        ret
endfunc

// 6-channel float planar -> int16 packed (4 frames/iter, exact fcvtns + sqxtn, 48B contiguous)
function ff_pack_6ch_float_to_int16_neon, export=1
        ldr             x0, [x0]
        ldp             x3, x4, [x1, #0]
        ldp             x5, x6, [x1, #16]
        ldp             x7, x8, [x1, #32]
        mov             w9, #0
        movk            w9, #0x4700, lsl #16    // 32768.0f
        dup             v31.4s, w9
1:
        ldr             q0, [x3], #16
        ldr             q1, [x4], #16
        ldr             q2, [x5], #16
        ldr             q3, [x6], #16
        ldr             q4, [x7], #16
        ldr             q5, [x8], #16
        fmul            v0.4s, v0.4s, v31.4s
        fmul            v1.4s, v1.4s, v31.4s
        fmul            v2.4s, v2.4s, v31.4s
        fmul            v3.4s, v3.4s, v31.4s
        fmul            v4.4s, v4.4s, v31.4s
        fmul            v5.4s, v5.4s, v31.4s
        fcvtns          v0.4s, v0.4s
        fcvtns          v1.4s, v1.4s
        fcvtns          v2.4s, v2.4s
        fcvtns          v3.4s, v3.4s
        fcvtns          v4.4s, v4.4s
        fcvtns          v5.4s, v5.4s
        sqxtn           v0.4h, v0.4s
        sqxtn           v1.4h, v1.4s
        sqxtn           v2.4h, v2.4s
        sqxtn           v3.4h, v3.4s
        sqxtn           v4.4h, v4.4s
        sqxtn           v5.4h, v5.4s
        trn1            v16.4h, v0.4h, v1.4h    // f0:c0,c1 f2:c0,c1
        trn2            v17.4h, v0.4h, v1.4h    // f1:c0,c1 f3:c0,c1
        trn1            v18.4h, v2.4h, v3.4h    // f0:c2,c3 f2:c2,c3
        trn2            v19.4h, v2.4h, v3.4h    // f1:c2,c3 f3:c2,c3
        trn1            v20.4h, v4.4h, v5.4h    // f0:c4,c5 f2:c4,c5
        trn2            v21.4h, v4.4h, v5.4h    // f1:c4,c5 f3:c4,c5
        zip1            v22.2s, v16.2s, v18.2s  // f0: c0..c3
        zip1            v23.2s, v17.2s, v19.2s  // f1: c0..c3
        zip2            v24.2s, v16.2s, v18.2s  // f2: c0..c3
        zip2            v25.2s, v17.2s, v19.2s  // f3: c0..c3
        ins             v22.s[2], v20.s[0]      // f0: c0..c5
        ins             v22.s[3], v23.s[0]      // f1: c0,c1
        ins             v26.s[0], v23.s[1]      // f1: c2,c3
        ins             v26.s[1], v21.s[0]      // f1: c4,c5
        ins             v26.d[1], v24.d[0]      // f2: c0..c3
        ins             v27.s[0], v20.s[1]      // f2: c4,c5
        ins             v27.s[1], v25.s[0]      // f3: c0,c1
        ins             v27.s[2], v25.s[1]      // f3: c2,c3
        ins             v27.s[3], v21.s[1]      // f3: c4,c5
        subs            w2, w2, #4
        stp             q22, q26, [x0], #32
        str             q27,      [x0], #16
        b.gt            1b
        ret
endfunc

// 8-channel float planar -> int16 packed (4 frames/iter, exact fcvtns + sqxtn, 64B contiguous)
function ff_pack_8ch_float_to_int16_neon, export=1
        ldr             x0, [x0]
        ldp             x3, x4,  [x1, #0]
        ldp             x5, x6,  [x1, #16]
        ldp             x7, x8,  [x1, #32]
        ldp             x9, x10, [x1, #48]
        mov             w11, #0
        movk            w11, #0x4700, lsl #16   // 32768.0f
        dup             v31.4s, w11
1:
        ldr             q0, [x3],  #16
        ldr             q1, [x4],  #16
        ldr             q2, [x5],  #16
        ldr             q3, [x6],  #16
        ldr             q4, [x7],  #16
        ldr             q5, [x8],  #16
        ldr             q6, [x9],  #16
        ldr             q7, [x10], #16
        fmul            v0.4s, v0.4s, v31.4s
        fmul            v1.4s, v1.4s, v31.4s
        fmul            v2.4s, v2.4s, v31.4s
        fmul            v3.4s, v3.4s, v31.4s
        fmul            v4.4s, v4.4s, v31.4s
        fmul            v5.4s, v5.4s, v31.4s
        fmul            v6.4s, v6.4s, v31.4s
        fmul            v7.4s, v7.4s, v31.4s
        fcvtns          v0.4s, v0.4s
        fcvtns          v1.4s, v1.4s
        fcvtns          v2.4s, v2.4s
        fcvtns          v3.4s, v3.4s
        fcvtns          v4.4s, v4.4s
        fcvtns          v5.4s, v5.4s
        fcvtns          v6.4s, v6.4s
        fcvtns          v7.4s, v7.4s
        sqxtn           v0.4h, v0.4s
        sqxtn           v1.4h, v1.4s
        sqxtn           v2.4h, v2.4s
        sqxtn           v3.4h, v3.4s
        sqxtn           v4.4h, v4.4s
        sqxtn           v5.4h, v5.4s
        sqxtn           v6.4h, v6.4s
        sqxtn           v7.4h, v7.4s
        trn1            v16.4h, v0.4h, v1.4h
        trn2            v17.4h, v0.4h, v1.4h
        trn1            v18.4h, v2.4h, v3.4h
        trn2            v19.4h, v2.4h, v3.4h
        zip1            v20.2s, v16.2s, v18.2s  // f0: c0..c3
        zip1            v21.2s, v17.2s, v19.2s  // f1: c0..c3
        zip2            v22.2s, v16.2s, v18.2s  // f2: c0..c3
        zip2            v23.2s, v17.2s, v19.2s  // f3: c0..c3

        trn1            v16.4h, v4.4h, v5.4h
        trn2            v17.4h, v4.4h, v5.4h
        trn1            v18.4h, v6.4h, v7.4h
        trn2            v19.4h, v6.4h, v7.4h
        zip1            v24.2s, v16.2s, v18.2s  // f0: c4..c7
        zip1            v25.2s, v17.2s, v19.2s  // f1: c4..c7
        zip2            v26.2s, v16.2s, v18.2s  // f2: c4..c7
        zip2            v27.2s, v17.2s, v19.2s  // f3: c4..c7

        ins             v20.d[1], v24.d[0]
        ins             v21.d[1], v25.d[0]
        ins             v22.d[1], v26.d[0]
        ins             v23.d[1], v27.d[0]
        subs            w2, w2, #4
        stp             q20, q21, [x0], #32
        stp             q22, q23, [x0], #32
        b.gt            1b
        ret
endfunc
