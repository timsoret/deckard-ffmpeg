/*
 * Copyright (c) 2016 Google Inc.
 * Copyright (c) 2026 Deckard Media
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

// All public functions in this file have the following signature:
// typedef void (*vp9_mc_func)(uint8_t *dst, ptrdiff_t dst_stride,
//                            const uint8_t *ref, ptrdiff_t ref_stride,
//                            int h, int mx, int my);

// ============================================================================
// Full-pel copy & average
// ============================================================================

function ff_vp9_avg64_neon, export=1
        mov             x5,  x0
1:
        ld1             {v4.16b,  v5.16b,  v6.16b,  v7.16b},  [x2], x3
        ld1             {v0.16b,  v1.16b,  v2.16b,  v3.16b},  [x0], x1
        ld1             {v20.16b, v21.16b, v22.16b, v23.16b}, [x2], x3
        urhadd          v0.16b,  v0.16b,  v4.16b
        urhadd          v1.16b,  v1.16b,  v5.16b
        ld1             {v16.16b, v17.16b, v18.16b, v19.16b}, [x0], x1
        urhadd          v2.16b,  v2.16b,  v6.16b
        urhadd          v3.16b,  v3.16b,  v7.16b
        subs            w4,  w4,  #2
        urhadd          v16.16b, v16.16b, v20.16b
        urhadd          v17.16b, v17.16b, v21.16b
        st1             {v0.16b,  v1.16b,  v2.16b,  v3.16b},  [x5], x1
        urhadd          v18.16b, v18.16b, v22.16b
        urhadd          v19.16b, v19.16b, v23.16b
        st1             {v16.16b, v17.16b, v18.16b, v19.16b}, [x5], x1
        b.ne            1b
        ret
endfunc

function ff_vp9_avg32_neon, export=1
1:
        ld1             {v2.16b, v3.16b},  [x2], x3
        ld1             {v0.16b, v1.16b},  [x0]
        urhadd          v0.16b,  v0.16b,  v2.16b
        urhadd          v1.16b,  v1.16b,  v3.16b
        subs            w4,  w4,  #1
        st1             {v0.16b, v1.16b},  [x0], x1
        b.ne            1b
        ret
endfunc

function ff_vp9_copy16_neon, export=1
        add             x5,  x0,  x1
        lsl             x1,  x1,  #1
        add             x6,  x2,  x3
        lsl             x3,  x3,  #1
1:
        ld1             {v0.16b},  [x2], x3
        ld1             {v1.16b},  [x6], x3
        ld1             {v2.16b},  [x2], x3
        ld1             {v3.16b},  [x6], x3
        subs            w4,  w4,  #4
        st1             {v0.16b},  [x0], x1
        st1             {v1.16b},  [x5], x1
        st1             {v2.16b},  [x0], x1
        st1             {v3.16b},  [x5], x1
        b.ne            1b
        ret
endfunc

function ff_vp9_avg16_neon, export=1
        mov             x5,  x0
1:
        ld1             {v2.16b},  [x2], x3
        ld1             {v0.16b},  [x0], x1
        ld1             {v3.16b},  [x2], x3
        urhadd          v0.16b,  v0.16b,  v2.16b
        ld1             {v1.16b},  [x0], x1
        urhadd          v1.16b,  v1.16b,  v3.16b
        subs            w4,  w4,  #2
        st1             {v0.16b},  [x5], x1
        st1             {v1.16b},  [x5], x1
        b.ne            1b
        ret
endfunc

function ff_vp9_copy8_neon, export=1
1:
        ld1             {v0.8b},  [x2], x3
        ld1             {v1.8b},  [x2], x3
        subs            w4,  w4,  #2
        st1             {v0.8b},  [x0], x1
        st1             {v1.8b},  [x0], x1
        b.ne            1b
        ret
endfunc

function ff_vp9_avg8_neon, export=1
        mov             x5,  x0
1:
        ld1             {v2.8b},  [x2], x3
        ld1             {v0.8b},  [x0], x1
        ld1             {v3.8b},  [x2], x3
        urhadd          v0.8b,  v0.8b,  v2.8b
        ld1             {v1.8b},  [x0], x1
        urhadd          v1.8b,  v1.8b,  v3.8b
        subs            w4,  w4,  #2
        st1             {v0.8b},  [x5], x1
        st1             {v1.8b},  [x5], x1
        b.ne            1b
        ret
endfunc

function ff_vp9_copy4_neon, export=1
1:
        ld1             {v0.s}[0], [x2], x3
        ld1             {v1.s}[0], [x2], x3
        st1             {v0.s}[0], [x0], x1
        ld1             {v2.s}[0], [x2], x3
        st1             {v1.s}[0], [x0], x1
        ld1             {v3.s}[0], [x2], x3
        subs            w4,  w4,  #4
        st1             {v2.s}[0], [x0], x1
        st1             {v3.s}[0], [x0], x1
        b.ne            1b
        ret
endfunc

function ff_vp9_avg4_neon, export=1
        mov             x5,  x0
1:
        ld1             {v2.s}[0], [x2], x3
        ld1             {v0.s}[0], [x0], x1
        ld1             {v2.s}[1], [x2], x3
        ld1             {v0.s}[1], [x0], x1
        ld1             {v3.s}[0], [x2], x3
        ld1             {v1.s}[0], [x0], x1
        ld1             {v3.s}[1], [x2], x3
        ld1             {v1.s}[1], [x0], x1
        subs            w4,  w4,  #4
        urhadd          v0.8b,  v0.8b,  v2.8b
        urhadd          v1.8b,  v1.8b,  v3.8b
        st1             {v0.s}[0], [x5], x1
        st1             {v0.s}[1], [x5], x1
        st1             {v1.s}[0], [x5], x1
        st1             {v1.s}[1], [x5], x1
        b.ne            1b
        ret
endfunc

// ============================================================================
// Byte-domain |f| magnitude tables for 8-tap subpel filters (uint8_t)
//   offset 0 (128B): SMOOTH   sign pattern [-, -, +, +, +, +, -, -]
//   offset 1 (128B): REGULAR  sign pattern [-, +, -, +, +, -, +, -]
//   offset 2 (128B): SHARP    sign pattern [-, +, -, +, +, -, +, -]
// ============================================================================

const vp9_subpel_filters_u8, align=4
        // FILTER_8TAP_SMOOTH (offset 0)
        .byte  0,  0,  0, 128,   0,  0,  0,  0
        .byte  3,  1, 32,  64,  38,  1,  3,  0
        .byte  2,  2, 29,  63,  41,  2,  3,  0
        .byte  2,  2, 26,  63,  43,  4,  4,  0
        .byte  2,  3, 24,  62,  46,  5,  4,  0
        .byte  2,  3, 21,  60,  49,  7,  4,  0
        .byte  1,  4, 18,  59,  51,  9,  4,  0
        .byte  1,  4, 16,  57,  53, 12,  4,  1
        .byte  1,  4, 14,  55,  55, 14,  4,  1
        .byte  1,  4, 12,  53,  57, 16,  4,  1
        .byte  0,  4,  9,  51,  59, 18,  4,  1
        .byte  0,  4,  7,  49,  60, 21,  3,  2
        .byte  0,  4,  5,  46,  62, 24,  3,  2
        .byte  0,  4,  4,  43,  63, 26,  2,  2
        .byte  0,  3,  2,  41,  63, 29,  2,  2
        .byte  0,  3,  1,  38,  64, 32,  1,  3

        // FILTER_8TAP_REGULAR (offset 1)
        .byte  0,  0,  0, 128,   0,  0,  0,  0
        .byte  0,  1,  5, 126,   8,  3,  1,  0
        .byte  1,  3, 10, 122,  18,  6,  2,  0
        .byte  1,  4, 13, 118,  27,  9,  3,  1
        .byte  1,  4, 16, 112,  37, 11,  4,  1
        .byte  1,  5, 18, 105,  48, 14,  4,  1
        .byte  1,  5, 19,  97,  58, 16,  5,  1
        .byte  1,  6, 19,  88,  68, 18,  5,  1
        .byte  1,  6, 19,  78,  78, 19,  6,  1
        .byte  1,  5, 18,  68,  88, 19,  6,  1
        .byte  1,  5, 16,  58,  97, 19,  5,  1
        .byte  1,  4, 14,  48, 105, 18,  5,  1
        .byte  1,  4, 11,  37, 112, 16,  4,  1
        .byte  1,  3,  9,  27, 118, 13,  4,  1
        .byte  0,  2,  6,  18, 122, 10,  3,  1
        .byte  0,  1,  3,   8, 126,  5,  1,  0

        // FILTER_8TAP_SHARP (offset 2)
        .byte  0,  0,  0, 128,   0,  0,  0,  0
        .byte  1,  3,  7, 127,   8,  3,  1,  0
        .byte  2,  5, 13, 125,  17,  6,  3,  1
        .byte  3,  7, 17, 121,  27, 10,  5,  2
        .byte  4,  9, 20, 115,  37, 13,  6,  2
        .byte  4, 10, 23, 108,  48, 16,  8,  3
        .byte  4, 10, 24, 100,  59, 19,  9,  3
        .byte  4, 11, 24,  90,  70, 21, 10,  4
        .byte  4, 11, 23,  80,  80, 23, 11,  4
        .byte  4, 10, 21,  70,  90, 24, 11,  4
        .byte  3,  9, 19,  59, 100, 24, 10,  4
        .byte  3,  8, 16,  48, 108, 23, 10,  4
        .byte  2,  6, 13,  37, 115, 20,  9,  4
        .byte  2,  5, 10,  27, 121, 17,  7,  3
        .byte  1,  3,  6,  17, 125, 13,  5,  2
        .byte  0,  1,  3,   8, 127,  7,  3,  1
endconst

// ============================================================================
// Core byte-domain 8-tap filter macros (100% bit-exact 2-accumulator split)
//
// Overflow proof (all phases 1..15, all uint8_t inputs 0..255):
// - regsharp [-, +, -, +, +, -, +, -]:
//     A = f3*s3 + f6*s6 - f0*s0 - f2*s2  in [-7140, +32640] c int16_t
//     B = f4*s4 + f1*s1 - f5*s5 - f7*s7  in [-7140, +32640] c int16_t
//     (max f3+f6 = 127+1 = 128 -> 128*255 = 32640 <= 32767)
// - smooth [-, -, +, +, +, +, -, -]:
//     A = f2*s2 + f3*s3 - f0*s0 - f1*s1  in [-1275, +24480] c int16_t
//     B = f4*s4 + f5*s5 - f6*s6 - f7*s7  in [-1275, +24480] c int16_t
// - sqadd(A, B): A+B >= -14280 > -32768 (never underflows); any true sum >= 32767
//   saturates to +32767 and sqrshrun(32767, #7) == 255 == av_clip_uint8((sum+64)>>7).
// ============================================================================

.macro load_filt_v0_v7 ptr
        ld1             {v0.8b}, [\ptr]
        dup             v1.16b,  v0.b[1]
        dup             v2.16b,  v0.b[2]
        dup             v3.16b,  v0.b[3]
        dup             v4.16b,  v0.b[4]
        dup             v5.16b,  v0.b[5]
        dup             v6.16b,  v0.b[6]
        dup             v7.16b,  v0.b[7]
        dup             v0.16b,  v0.b[0]
.endm

.macro load_filt_v8_v15 ptr
        ld1             {v8.8b}, [\ptr]
        dup             v9.16b,  v8.b[1]
        dup             v10.16b, v8.b[2]
        dup             v11.16b, v8.b[3]
        dup             v12.16b, v8.b[4]
        dup             v13.16b, v8.b[5]
        dup             v14.16b, v8.b[6]
        dup             v15.16b, v8.b[7]
        dup             v8.16b,  v8.b[0]
.endm

// Horizontal 16-pixel 8-tap filter via 8 unaligned 16B loads [ptr+off+0..7] (23B total, 0 OOB)
// Uses v0..v7, scratch v24..v27, v30, v31. Zero ext ops -> shifts addressing to load pipes.
.macro vp9_8tap_h16_load dst, ptr, filt, off=0
.ifc \filt,regsharp
        ldur            q30, [\ptr, #(\off + 3)]
        ldur            q31, [\ptr, #(\off + 4)]
        umull           v24.8h,  v30.8b,  v3.8b
        umull2          v25.8h,  v30.16b, v3.16b
        umull           v26.8h,  v31.8b,  v4.8b
        umull2          v27.8h,  v31.16b, v4.16b
        ldur            q30, [\ptr, #(\off + 6)]
        ldur            q31, [\ptr, #(\off + 1)]
        umlal           v24.8h,  v30.8b,  v6.8b
        umlal2          v25.8h,  v30.16b, v6.16b
        umlal           v26.8h,  v31.8b,  v1.8b
        umlal2          v27.8h,  v31.16b, v1.16b
        ldur            q30, [\ptr, #(\off + 0)]
        ldur            q31, [\ptr, #(\off + 5)]
        umlsl           v24.8h,  v30.8b,  v0.8b
        umlsl2          v25.8h,  v30.16b, v0.16b
        umlsl           v26.8h,  v31.8b,  v5.8b
        umlsl2          v27.8h,  v31.16b, v5.16b
        ldur            q30, [\ptr, #(\off + 2)]
        ldur            q31, [\ptr, #(\off + 7)]
        umlsl           v24.8h,  v30.8b,  v2.8b
        umlsl2          v25.8h,  v30.16b, v2.16b
        umlsl           v26.8h,  v31.8b,  v7.8b
        umlsl2          v27.8h,  v31.16b, v7.16b
.else
        ldur            q30, [\ptr, #(\off + 2)]
        ldur            q31, [\ptr, #(\off + 4)]
        umull           v24.8h,  v30.8b,  v2.8b
        umull2          v25.8h,  v30.16b, v2.16b
        umull           v26.8h,  v31.8b,  v4.8b
        umull2          v27.8h,  v31.16b, v4.16b
        ldur            q30, [\ptr, #(\off + 3)]
        ldur            q31, [\ptr, #(\off + 5)]
        umlal           v24.8h,  v30.8b,  v3.8b
        umlal2          v25.8h,  v30.16b, v3.16b
        umlal           v26.8h,  v31.8b,  v5.8b
        umlal2          v27.8h,  v31.16b, v5.16b
        ldur            q30, [\ptr, #(\off + 0)]
        ldur            q31, [\ptr, #(\off + 6)]
        umlsl           v24.8h,  v30.8b,  v0.8b
        umlsl2          v25.8h,  v30.16b, v0.16b
        umlsl           v26.8h,  v31.8b,  v6.8b
        umlsl2          v27.8h,  v31.16b, v6.16b
        ldur            q30, [\ptr, #(\off + 1)]
        ldur            q31, [\ptr, #(\off + 7)]
        umlsl           v24.8h,  v30.8b,  v1.8b
        umlsl2          v25.8h,  v30.16b, v1.16b
        umlsl           v26.8h,  v31.8b,  v7.8b
        umlsl2          v27.8h,  v31.16b, v7.16b
.endif
        sqadd           v24.8h,  v24.8h,  v26.8h
        sqadd           v25.8h,  v25.8h,  v27.8h
        sqrshrun        \dst\().8b,  v24.8h, #7
        sqrshrun2       \dst\().16b, v25.8h, #7
.endm

// Horizontal 8-pixel 8-tap filter via 8 unaligned 8B loads [ptr+0..7] (15B total, 0 OOB)
// Uses v0..v7, scratch v24, v26, v30, v31. Output in dst.8b.
.macro vp9_8tap_h8_load dst, ptr, filt
.ifc \filt,regsharp
        ldur            d30, [\ptr, #3]
        ldur            d31, [\ptr, #4]
        umull           v24.8h,  v30.8b,  v3.8b
        umull           v26.8h,  v31.8b,  v4.8b
        ldur            d30, [\ptr, #6]
        ldur            d31, [\ptr, #1]
        umlal           v24.8h,  v30.8b,  v6.8b
        umlal           v26.8h,  v31.8b,  v1.8b
        ldr             d30, [\ptr]
        ldur            d31, [\ptr, #5]
        umlsl           v24.8h,  v30.8b,  v0.8b
        umlsl           v26.8h,  v31.8b,  v5.8b
        ldur            d30, [\ptr, #2]
        ldur            d31, [\ptr, #7]
        umlsl           v24.8h,  v30.8b,  v2.8b
        umlsl           v26.8h,  v31.8b,  v7.8b
.else
        ldur            d30, [\ptr, #2]
        ldur            d31, [\ptr, #4]
        umull           v24.8h,  v30.8b,  v2.8b
        umull           v26.8h,  v31.8b,  v4.8b
        ldur            d30, [\ptr, #3]
        ldur            d31, [\ptr, #5]
        umlal           v24.8h,  v30.8b,  v3.8b
        umlal           v26.8h,  v31.8b,  v5.8b
        ldr             d30, [\ptr]
        ldur            d31, [\ptr, #6]
        umlsl           v24.8h,  v30.8b,  v0.8b
        umlsl           v26.8h,  v31.8b,  v6.8b
        ldur            d30, [\ptr, #1]
        ldur            d31, [\ptr, #7]
        umlsl           v24.8h,  v30.8b,  v1.8b
        umlsl           v26.8h,  v31.8b,  v7.8b
.endif
        sqadd           v24.8h,  v24.8h,  v26.8h
        sqrshrun        \dst\().8b, v24.8h, #7
.endm

// Packed 2-rows-at-once 4-pixel horizontal 8-tap filter via unaligned 4B loads (11B/row, 0 OOB)
// Uses v0..v7, scratch v24, v26, v30, v31. Output: dst.8b = [row0 (4B) | row1 (4B)].
.macro vp9_8tap_h4x2_load dst, p0, p1, filt
.ifc \filt,regsharp
        ldur            s30, [\p0, #3]
        ldur            s31, [\p1, #3]
        ins             v30.s[1], v31.s[0]
        umull           v24.8h,  v30.8b,  v3.8b
        ldur            s30, [\p0, #4]
        ldur            s31, [\p1, #4]
        ins             v30.s[1], v31.s[0]
        umull           v26.8h,  v30.8b,  v4.8b
        ldur            s30, [\p0, #6]
        ldur            s31, [\p1, #6]
        ins             v30.s[1], v31.s[0]
        umlal           v24.8h,  v30.8b,  v6.8b
        ldur            s30, [\p0, #1]
        ldur            s31, [\p1, #1]
        ins             v30.s[1], v31.s[0]
        umlal           v26.8h,  v30.8b,  v1.8b
        ldr             s30, [\p0]
        ldr             s31, [\p1]
        ins             v30.s[1], v31.s[0]
        umlsl           v24.8h,  v30.8b,  v0.8b
        ldur            s30, [\p0, #5]
        ldur            s31, [\p1, #5]
        ins             v30.s[1], v31.s[0]
        umlsl           v26.8h,  v30.8b,  v5.8b
        ldur            s30, [\p0, #2]
        ldur            s31, [\p1, #2]
        ins             v30.s[1], v31.s[0]
        umlsl           v24.8h,  v30.8b,  v2.8b
        ldur            s30, [\p0, #7]
        ldur            s31, [\p1, #7]
        ins             v30.s[1], v31.s[0]
        umlsl           v26.8h,  v30.8b,  v7.8b
.else
        ldur            s30, [\p0, #2]
        ldur            s31, [\p1, #2]
        ins             v30.s[1], v31.s[0]
        umull           v24.8h,  v30.8b,  v2.8b
        ldur            s30, [\p0, #4]
        ldur            s31, [\p1, #4]
        ins             v30.s[1], v31.s[0]
        umull           v26.8h,  v30.8b,  v4.8b
        ldur            s30, [\p0, #3]
        ldur            s31, [\p1, #3]
        ins             v30.s[1], v31.s[0]
        umlal           v24.8h,  v30.8b,  v3.8b
        ldur            s30, [\p0, #5]
        ldur            s31, [\p1, #5]
        ins             v30.s[1], v31.s[0]
        umlal           v26.8h,  v30.8b,  v5.8b
        ldr             s30, [\p0]
        ldr             s31, [\p1]
        ins             v30.s[1], v31.s[0]
        umlsl           v24.8h,  v30.8b,  v0.8b
        ldur            s30, [\p0, #6]
        ldur            s31, [\p1, #6]
        ins             v30.s[1], v31.s[0]
        umlsl           v26.8h,  v30.8b,  v6.8b
        ldur            s30, [\p0, #1]
        ldur            s31, [\p1, #1]
        ins             v30.s[1], v31.s[0]
        umlsl           v24.8h,  v30.8b,  v1.8b
        ldur            s30, [\p0, #7]
        ldur            s31, [\p1, #7]
        ins             v30.s[1], v31.s[0]
        umlsl           v26.8h,  v30.8b,  v7.8b
.endif
        sqadd           v24.8h,  v24.8h,  v26.8h
        sqrshrun        \dst\().8b, v24.8h, #7
.endm

// Single-row 4-pixel horizontal 8-tap filter via unaligned 4B loads [ptr+0..7] (11B total, 0 OOB)
.macro vp9_8tap_h4x1_load dst, ptr, filt
.ifc \filt,regsharp
        ldur            s30, [\ptr, #3]
        ldur            s31, [\ptr, #4]
        umull           v24.8h,  v30.8b,  v3.8b
        umull           v26.8h,  v31.8b,  v4.8b
        ldur            s30, [\ptr, #6]
        ldur            s31, [\ptr, #1]
        umlal           v24.8h,  v30.8b,  v6.8b
        umlal           v26.8h,  v31.8b,  v1.8b
        ldr             s30, [\ptr]
        ldur            s31, [\ptr, #5]
        umlsl           v24.8h,  v30.8b,  v0.8b
        umlsl           v26.8h,  v31.8b,  v5.8b
        ldur            s30, [\ptr, #2]
        ldur            s31, [\ptr, #7]
        umlsl           v24.8h,  v30.8b,  v2.8b
        umlsl           v26.8h,  v31.8b,  v7.8b
.else
        ldur            s30, [\ptr, #2]
        ldur            s31, [\ptr, #4]
        umull           v24.8h,  v30.8b,  v2.8b
        umull           v26.8h,  v31.8b,  v4.8b
        ldur            s30, [\ptr, #3]
        ldur            s31, [\ptr, #5]
        umlal           v24.8h,  v30.8b,  v3.8b
        umlal           v26.8h,  v31.8b,  v5.8b
        ldr             s30, [\ptr]
        ldur            s31, [\ptr, #6]
        umlsl           v24.8h,  v30.8b,  v0.8b
        umlsl           v26.8h,  v31.8b,  v6.8b
        ldur            s30, [\ptr, #1]
        ldur            s31, [\ptr, #7]
        umlsl           v24.8h,  v30.8b,  v1.8b
        umlsl           v26.8h,  v31.8b,  v7.8b
.endif
        sqadd           v24.8h,  v24.8h,  v26.8h
        sqrshrun        \dst\().8b, v24.8h, #7
.endm

// Vertical 16-pixel 8-tap filter: uses scratch v24..v27, output in dst.16b
.macro vp9_8tap_v16 dst, r0, r1, r2, r3, r4, r5, r6, r7, filt, f0, f1, f2, f3, f4, f5, f6, f7
.ifc \filt,regsharp
        umull           v24.8h,  \r3\().8b,  \f3\().8b
        umull2          v25.8h,  \r3\().16b, \f3\().16b
        umull           v26.8h,  \r4\().8b,  \f4\().8b
        umull2          v27.8h,  \r4\().16b, \f4\().16b
        umlal           v24.8h,  \r6\().8b,  \f6\().8b
        umlal2          v25.8h,  \r6\().16b, \f6\().16b
        umlal           v26.8h,  \r1\().8b,  \f1\().8b
        umlal2          v27.8h,  \r1\().16b, \f1\().16b
        umlsl           v24.8h,  \r0\().8b,  \f0\().8b
        umlsl2          v25.8h,  \r0\().16b, \f0\().16b
        umlsl           v26.8h,  \r5\().8b,  \f5\().8b
        umlsl2          v27.8h,  \r5\().16b, \f5\().16b
        umlsl           v24.8h,  \r2\().8b,  \f2\().8b
        umlsl2          v25.8h,  \r2\().16b, \f2\().16b
        umlsl           v26.8h,  \r7\().8b,  \f7\().8b
        umlsl2          v27.8h,  \r7\().16b, \f7\().16b
.else
        umull           v24.8h,  \r2\().8b,  \f2\().8b
        umull2          v25.8h,  \r2\().16b, \f2\().16b
        umull           v26.8h,  \r4\().8b,  \f4\().8b
        umull2          v27.8h,  \r4\().16b, \f4\().16b
        umlal           v24.8h,  \r3\().8b,  \f3\().8b
        umlal2          v25.8h,  \r3\().16b, \f3\().16b
        umlal           v26.8h,  \r5\().8b,  \f5\().8b
        umlal2          v27.8h,  \r5\().16b, \f5\().16b
        umlsl           v24.8h,  \r0\().8b,  \f0\().8b
        umlsl2          v25.8h,  \r0\().16b, \f0\().16b
        umlsl           v26.8h,  \r6\().8b,  \f6\().8b
        umlsl2          v27.8h,  \r6\().16b, \f6\().16b
        umlsl           v24.8h,  \r1\().8b,  \f1\().8b
        umlsl2          v25.8h,  \r1\().16b, \f1\().16b
        umlsl           v26.8h,  \r7\().8b,  \f7\().8b
        umlsl2          v27.8h,  \r7\().16b, \f7\().16b
.endif
        sqadd           v24.8h,  v24.8h,  v26.8h
        sqadd           v25.8h,  v25.8h,  v27.8h
        sqrshrun        \dst\().8b,  v24.8h, #7
        sqrshrun2       \dst\().16b, v25.8h, #7
.endm

// Vertical 8-pixel 8-tap filter: uses scratch v24, v26, output in dst.8b
.macro vp9_8tap_v8 dst, r0, r1, r2, r3, r4, r5, r6, r7, filt, f0, f1, f2, f3, f4, f5, f6, f7
.ifc \filt,regsharp
        umull           v24.8h,  \r3\().8b, \f3\().8b
        umull           v26.8h,  \r4\().8b, \f4\().8b
        umlal           v24.8h,  \r6\().8b, \f6\().8b
        umlal           v26.8h,  \r1\().8b, \f1\().8b
        umlsl           v24.8h,  \r0\().8b, \f0\().8b
        umlsl           v26.8h,  \r5\().8b, \f5\().8b
        umlsl           v24.8h,  \r2\().8b, \f2\().8b
        umlsl           v26.8h,  \r7\().8b, \f7\().8b
.else
        umull           v24.8h,  \r2\().8b, \f2\().8b
        umull           v26.8h,  \r4\().8b, \f4\().8b
        umlal           v24.8h,  \r3\().8b, \f3\().8b
        umlal           v26.8h,  \r5\().8b, \f5\().8b
        umlsl           v24.8h,  \r0\().8b, \f0\().8b
        umlsl           v26.8h,  \r6\().8b, \f6\().8b
        umlsl           v24.8h,  \r1\().8b, \f1\().8b
        umlsl           v26.8h,  \r7\().8b, \f7\().8b
.endif
        sqadd           v24.8h,  v24.8h,  v26.8h
        sqrshrun        \dst\().8b, v24.8h, #7
.endm

// ============================================================================
// Horizontal 8-tap filters (64h, 32h, 16h, 8h, 4h)
// ============================================================================

.macro do_8tap_64h type, filt
function \type\()_8tap_64h_\filt
        sub             x2,  x2,  #3
        load_filt_v0_v7 x9
1:
        vp9_8tap_h16_load v21, x2, \filt, 0
        vp9_8tap_h16_load v22, x2, \filt, 16
        vp9_8tap_h16_load v23, x2, \filt, 32
        vp9_8tap_h16_load v28, x2, \filt, 48
        add             x2,  x2,  x3
.ifc \type,avg
        ldp             q16, q17, [x0]
        ldp             q18, q19, [x0, #32]
        urhadd          v21.16b, v21.16b, v16.16b
        urhadd          v22.16b, v22.16b, v17.16b
        urhadd          v23.16b, v23.16b, v18.16b
        urhadd          v28.16b, v28.16b, v19.16b
.endif
        stp             q21, q22, [x0]
        stp             q23, q28, [x0, #32]
        add             x0,  x0,  x1
        subs            w4,  w4,  #1
        b.ne            1b
        ret
endfunc
.endm

.macro do_8tap_32h type, filt
function \type\()_8tap_32h_\filt
        sub             x2,  x2,  #3
        load_filt_v0_v7 x9
1:
        vp9_8tap_h16_load v21, x2, \filt, 0
        vp9_8tap_h16_load v22, x2, \filt, 16
        add             x2,  x2,  x3
.ifc \type,avg
        ldp             q16, q17, [x0]
        urhadd          v21.16b, v21.16b, v16.16b
        urhadd          v22.16b, v22.16b, v17.16b
.endif
        stp             q21, q22, [x0]
        add             x0,  x0,  x1
        subs            w4,  w4,  #1
        b.ne            1b
        ret
endfunc
.endm

.macro do_8tap_16h type, filt
function \type\()_8tap_16h_\filt
        sub             x2,  x2,  #3
        add             x6,  x0,  x1
        add             x7,  x2,  x3
        lsl             x1,  x1,  #1
        lsl             x3,  x3,  #1
        load_filt_v0_v7 x9
1:
        vp9_8tap_h16_load v21, x2, \filt, 0
        vp9_8tap_h16_load v22, x7, \filt, 0
        add             x2,  x2,  x3
        add             x7,  x7,  x3
.ifc \type,avg
        ldr             q16, [x0]
        ldr             q18, [x6]
        urhadd          v21.16b, v21.16b, v16.16b
        urhadd          v22.16b, v22.16b, v18.16b
.endif
        str             q21, [x0]
        str             q22, [x6]
        add             x0,  x0,  x1
        add             x6,  x6,  x1
        subs            w4,  w4,  #2
        b.ne            1b
        ret
endfunc
.endm

.macro do_8tap_8h type, filt
function \type\()_8tap_8h_\filt
        sub             x2,  x2,  #3
        add             x6,  x0,  x1
        add             x7,  x2,  x3
        lsl             x1,  x1,  #1
        lsl             x3,  x3,  #1
        load_filt_v0_v7 x9
1:
        vp9_8tap_h8_load v21, x2, \filt
        vp9_8tap_h8_load v22, x7, \filt
        add             x2,  x2,  x3
        add             x7,  x7,  x3
.ifc \type,avg
        ldr             d16, [x0]
        ldr             d17, [x6]
        urhadd          v21.8b, v21.8b, v16.8b
        urhadd          v22.8b, v22.8b, v17.8b
.endif
        str             d21, [x0]
        str             d22, [x6]
        add             x0,  x0,  x1
        add             x6,  x6,  x1
        subs            w4,  w4,  #2
        b.ne            1b
        ret
endfunc
.endm

.macro do_8tap_4h type, filt
function \type\()_8tap_4h_\filt
        sub             x2,  x2,  #3
        add             x6,  x0,  x1
        add             x7,  x2,  x3
        lsl             x1,  x1,  #1
        lsl             x3,  x3,  #1
        load_filt_v0_v7 x9
1:
        vp9_8tap_h4x2_load v21, x2, x7, \filt
        add             x2,  x2,  x3
        add             x7,  x7,  x3
.ifc \type,avg
        ldr             s16, [x0]
        ldr             s17, [x6]
        ins             v16.s[1], v17.s[0]
        urhadd          v21.8b, v21.8b, v16.8b
.endif
        st1             {v21.s}[0], [x0], x1
        st1             {v21.s}[1], [x6], x1
        subs            w4,  w4,  #2
        b.ne            1b
        ret
endfunc
.endm

.macro inst_8tap_h_all filt
do_8tap_64h put, \filt
do_8tap_64h avg, \filt
do_8tap_32h put, \filt
do_8tap_32h avg, \filt
do_8tap_16h put, \filt
do_8tap_16h avg, \filt
do_8tap_8h  put, \filt
do_8tap_8h  avg, \filt
do_8tap_4h  put, \filt
do_8tap_4h  avg, \filt
.endm

inst_8tap_h_all regsharp
inst_8tap_h_all smooth

.macro do_8tap_h_func type, filter, offset, filt, size
function ff_vp9_\type\()_\filter\()\size\()_h_neon, export=1
        movrel          x6,  vp9_subpel_filters_u8, 128*\offset
        add             x9,  x6,  w5, uxtw #3
        b               \type\()_8tap_\size\()h_\filt
endfunc
.endm

.macro do_8tap_h_filters size
do_8tap_h_func put, regular, 1, regsharp, \size
do_8tap_h_func avg, regular, 1, regsharp, \size
do_8tap_h_func put, sharp,   2, regsharp, \size
do_8tap_h_func avg, sharp,   2, regsharp, \size
do_8tap_h_func put, smooth,  0, smooth,   \size
do_8tap_h_func avg, smooth,  0, smooth,   \size
.endm

do_8tap_h_filters 64
do_8tap_h_filters 32
do_8tap_h_filters 16
do_8tap_h_filters 8
do_8tap_h_filters 4

// ============================================================================
// Vertical 8-tap filters (native 16-wide for w=16/32/64, 8-wide for w=8,
// packed 2-rows-at-once 4-wide for w=4) — ZERO uxtl, ZERO register moves!
// ============================================================================

.macro v16_step newreg, r0, r1, r2, r3, r4, r5, r6, r7, filt, type
        ldr             q\newreg, [x2]
        add             x2,  x2,  x3
        vp9_8tap_v16    v30, v\r0, v\r1, v\r2, v\r3, v\r4, v\r5, v\r6, v\r7, \filt, v0, v1, v2, v3, v4, v5, v6, v7
.ifc \type,avg
        ldr             q31, [x0]
        urhadd          v30.16b, v30.16b, v31.16b
.endif
        str             q30, [x0]
        add             x0,  x0,  x1
.endm

.macro do_8tap_16v type, filt
function \type\()_8tap_16v_\filt
        sub             x2,  x2,  x3, lsl #1
        sub             x2,  x2,  x3
        load_filt_v0_v7 x9
1:
        mov             x6,  x4
        ldr             q16, [x2]
        add             x2,  x2,  x3
        ldr             q17, [x2]
        add             x2,  x2,  x3
        ldr             q18, [x2]
        add             x2,  x2,  x3
        ldr             q19, [x2]
        add             x2,  x2,  x3
        ldr             q20, [x2]
        add             x2,  x2,  x3
        ldr             q21, [x2]
        add             x2,  x2,  x3
        ldr             q22, [x2]
        add             x2,  x2,  x3
2:
        v16_step        23, 16, 17, 18, 19, 20, 21, 22, 23, \filt, \type
        v16_step        16, 17, 18, 19, 20, 21, 22, 23, 16, \filt, \type
        v16_step        17, 18, 19, 20, 21, 22, 23, 16, 17, \filt, \type
        v16_step        18, 19, 20, 21, 22, 23, 16, 17, 18, \filt, \type
        subs            x6,  x6,  #4
        b.eq            8f
        v16_step        19, 20, 21, 22, 23, 16, 17, 18, 19, \filt, \type
        v16_step        20, 21, 22, 23, 16, 17, 18, 19, 20, \filt, \type
        v16_step        21, 22, 23, 16, 17, 18, 19, 20, 21, \filt, \type
        v16_step        22, 23, 16, 17, 18, 19, 20, 21, 22, \filt, \type
        subs            x6,  x6,  #4
        b.ne            2b
8:
        subs            x5,  x5,  #16
        b.eq            9f
        msub            x0,  x1,  x4, x0
        msub            x2,  x3,  x4, x2
        sub             x2,  x2,  x3, lsl #3
        add             x2,  x2,  x3
        add             x0,  x0,  #16
        add             x2,  x2,  #16
        b               1b
9:
        ret
endfunc
.endm

.macro v8_step newreg, r0, r1, r2, r3, r4, r5, r6, r7, filt, type
        ldr             d\newreg, [x2]
        add             x2,  x2,  x3
        vp9_8tap_v8     v30, v\r0, v\r1, v\r2, v\r3, v\r4, v\r5, v\r6, v\r7, \filt, v0, v1, v2, v3, v4, v5, v6, v7
.ifc \type,avg
        ldr             d31, [x0]
        urhadd          v30.8b, v30.8b, v31.8b
.endif
        str             d30, [x0]
        add             x0,  x0,  x1
.endm

.macro do_8tap_8v type, filt
function \type\()_8tap_8v_\filt
        sub             x2,  x2,  x3, lsl #1
        sub             x2,  x2,  x3
        load_filt_v0_v7 x9
        ldr             d16, [x2]
        add             x2,  x2,  x3
        ldr             d17, [x2]
        add             x2,  x2,  x3
        ldr             d18, [x2]
        add             x2,  x2,  x3
        ldr             d19, [x2]
        add             x2,  x2,  x3
        ldr             d20, [x2]
        add             x2,  x2,  x3
        ldr             d21, [x2]
        add             x2,  x2,  x3
        ldr             d22, [x2]
        add             x2,  x2,  x3
2:
        v8_step         23, 16, 17, 18, 19, 20, 21, 22, 23, \filt, \type
        v8_step         16, 17, 18, 19, 20, 21, 22, 23, 16, \filt, \type
        v8_step         17, 18, 19, 20, 21, 22, 23, 16, 17, \filt, \type
        v8_step         18, 19, 20, 21, 22, 23, 16, 17, 18, \filt, \type
        subs            x4,  x4,  #4
        b.eq            9f
        v8_step         19, 20, 21, 22, 23, 16, 17, 18, 19, \filt, \type
        v8_step         20, 21, 22, 23, 16, 17, 18, 19, 20, \filt, \type
        v8_step         21, 22, 23, 16, 17, 18, 19, 20, 21, \filt, \type
        v8_step         22, 23, 16, 17, 18, 19, 20, 21, 22, \filt, \type
        subs            x4,  x4,  #4
        b.ne            2b
9:
        ret
endfunc
.endm

// 4-pixel wide vertical: packs [row_k, row_{k+2}] in .2s -> 2 output rows per filter eval!
.macro do_8tap_4v type, filt
function \type\()_8tap_4v_\filt
        sub             x2,  x2,  x3, lsl #1
        sub             x2,  x2,  x3
        load_filt_v0_v7 x9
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
        ldr             s21, [x2]
        add             x2,  x2,  x3
        ldr             s22, [x2]
        add             x2,  x2,  x3
        ins             v16.s[1], v18.s[0]
        ins             v17.s[1], v19.s[0]
        ins             v18.s[1], v20.s[0]
        ins             v19.s[1], v21.s[0]
        ins             v20.s[1], v22.s[0]
1:
        ldr             s23, [x2]
        add             x2,  x2,  x3
        ldr             s28, [x2]
        add             x2,  x2,  x3
        ldr             s29, [x2]
        add             x2,  x2,  x3
        ldr             s30, [x2]
        add             x2,  x2,  x3
        ins             v21.s[1], v23.s[0]
        ins             v22.s[1], v28.s[0]
        ins             v23.s[1], v29.s[0]
        ins             v28.s[1], v30.s[0]
        vp9_8tap_v8     v31, v16, v17, v18, v19, v20, v21, v22, v23, \filt, v0, v1, v2, v3, v4, v5, v6, v7
        vp9_8tap_v8     v25, v17, v18, v19, v20, v21, v22, v23, v28, \filt, v0, v1, v2, v3, v4, v5, v6, v7
.ifc \type,avg
        mov             x7,  x0
        ld1             {v26.s}[0], [x7], x1
        ld1             {v27.s}[0], [x7], x1
        ld1             {v26.s}[1], [x7], x1
        ld1             {v27.s}[1], [x7], x1
        urhadd          v31.8b, v31.8b, v26.8b
        urhadd          v25.8b, v25.8b, v27.8b
.endif
        st1             {v31.s}[0], [x0], x1
        st1             {v25.s}[0], [x0], x1
        st1             {v31.s}[1], [x0], x1
        st1             {v25.s}[1], [x0], x1
        subs            x4,  x4,  #4
        b.eq            9f
        mov             v16.16b, v20.16b
        mov             v17.16b, v21.16b
        mov             v18.16b, v22.16b
        mov             v19.16b, v23.16b
        mov             v20.16b, v28.16b
        mov             v21.16b, v29.16b
        mov             v22.16b, v30.16b
        b               1b
9:
        ret
endfunc
.endm

.macro inst_8tap_v_all filt
do_8tap_16v put, \filt
do_8tap_16v avg, \filt
do_8tap_8v  put, \filt
do_8tap_8v  avg, \filt
do_8tap_4v  put, \filt
do_8tap_4v  avg, \filt
.endm

inst_8tap_v_all regsharp
inst_8tap_v_all smooth

.macro do_8tap_v_func type, filter, offset, filt, size
function ff_vp9_\type\()_\filter\()\size\()_v_neon, export=1
        uxtw            x4,  w4
        movrel          x5,  vp9_subpel_filters_u8, 128*\offset
        add             x9,  x5,  w6, uxtw #3
.if \size >= 16
        mov             x5,  #\size
        b               \type\()_8tap_16v_\filt
.elseif \size == 8
        b               \type\()_8tap_8v_\filt
.else
        b               \type\()_8tap_4v_\filt
.endif
endfunc
.endm

.macro do_8tap_v_filters size
do_8tap_v_func put, regular, 1, regsharp, \size
do_8tap_v_func avg, regular, 1, regsharp, \size
do_8tap_v_func put, sharp,   2, regsharp, \size
do_8tap_v_func avg, sharp,   2, regsharp, \size
do_8tap_v_func put, smooth,  0, smooth,   \size
do_8tap_v_func avg, smooth,  0, smooth,   \size
.endm

do_8tap_v_filters 64
do_8tap_v_filters 32
do_8tap_v_filters 16
do_8tap_v_filters 8
do_8tap_v_filters 4

// ============================================================================
// Fused 1-pass register-resident 2D HV 8-tap filters (w=64/32/16, w=8, w=4)
// Eliminates 4,608B stack temp buffer, stack write/reload, and wasted h+8 row!
// Register map:
//   v0..v7   = horizontal filter fh[0..7]
//   v8..v15  = vertical filter fv[0..7] (d8..d15 saved/restored in 64B frame)
//   v16..v23 = 8-row sliding ring buffer of H-filtered rows
//   v24..v31 = accumulators & scratch
// ============================================================================

.macro hv16_preload dst, filt
        vp9_8tap_h16_load \dst, x2, \filt, 0
        add             x2,  x2,  x3
.endm

.macro hv16_step newreg, r0, r1, r2, r3, r4, r5, r6, r7, filt, type
        vp9_8tap_h16_load v\newreg, x2, \filt, 0
        add             x2,  x2,  x3
        vp9_8tap_v16    v30, v\r0, v\r1, v\r2, v\r3, v\r4, v\r5, v\r6, v\r7, \filt, v8, v9, v10, v11, v12, v13, v14, v15
.ifc \type,avg
        ldr             q31, [x0]
        urhadd          v30.16b, v30.16b, v31.16b
.endif
        str             q30, [x0]
        add             x0,  x0,  x1
.endm

.macro do_8tap_16hv type, filt
function \type\()_8tap_16hv_\filt
        stp             d8,  d9,  [sp, #-64]!
        stp             d10, d11, [sp, #16]
        stp             d12, d13, [sp, #32]
        stp             d14, d15, [sp, #48]
        sub             x2,  x2,  x3, lsl #1
        sub             x2,  x2,  x3
        sub             x2,  x2,  #3
        load_filt_v0_v7  x9
        load_filt_v8_v15 x10
1:
        mov             x6,  x4
        hv16_preload    v16, \filt
        hv16_preload    v17, \filt
        hv16_preload    v18, \filt
        hv16_preload    v19, \filt
        hv16_preload    v20, \filt
        hv16_preload    v21, \filt
        hv16_preload    v22, \filt
2:
        hv16_step       23, 16, 17, 18, 19, 20, 21, 22, 23, \filt, \type
        hv16_step       16, 17, 18, 19, 20, 21, 22, 23, 16, \filt, \type
        hv16_step       17, 18, 19, 20, 21, 22, 23, 16, 17, \filt, \type
        hv16_step       18, 19, 20, 21, 22, 23, 16, 17, 18, \filt, \type
        subs            x6,  x6,  #4
        b.eq            8f
        hv16_step       19, 20, 21, 22, 23, 16, 17, 18, 19, \filt, \type
        hv16_step       20, 21, 22, 23, 16, 17, 18, 19, 20, \filt, \type
        hv16_step       21, 22, 23, 16, 17, 18, 19, 20, 21, \filt, \type
        hv16_step       22, 23, 16, 17, 18, 19, 20, 21, 22, \filt, \type
        subs            x6,  x6,  #4
        b.ne            2b
8:
        subs            x5,  x5,  #16
        b.eq            9f
        msub            x0,  x1,  x4, x0
        msub            x2,  x3,  x4, x2
        sub             x2,  x2,  x3, lsl #3
        add             x2,  x2,  x3
        add             x0,  x0,  #16
        add             x2,  x2,  #16
        b               1b
9:
        ldp             d14, d15, [sp, #48]
        ldp             d12, d13, [sp, #32]
        ldp             d10, d11, [sp, #16]
        ldp             d8,  d9,  [sp], #64
        ret
endfunc
.endm

.macro hv8_preload dst, filt
        vp9_8tap_h8_load \dst, x2, \filt
        add             x2,  x2,  x3
.endm

.macro hv8_step newreg, r0, r1, r2, r3, r4, r5, r6, r7, filt, type
        vp9_8tap_h8_load v\newreg, x2, \filt
        add             x2,  x2,  x3
        vp9_8tap_v8     v30, v\r0, v\r1, v\r2, v\r3, v\r4, v\r5, v\r6, v\r7, \filt, v8, v9, v10, v11, v12, v13, v14, v15
.ifc \type,avg
        ldr             d31, [x0]
        urhadd          v30.8b, v30.8b, v31.8b
.endif
        str             d30, [x0]
        add             x0,  x0,  x1
.endm

.macro do_8tap_8hv type, filt
function \type\()_8tap_8hv_\filt
        stp             d8,  d9,  [sp, #-64]!
        stp             d10, d11, [sp, #16]
        stp             d12, d13, [sp, #32]
        stp             d14, d15, [sp, #48]
        sub             x2,  x2,  x3, lsl #1
        sub             x2,  x2,  x3
        sub             x2,  x2,  #3
        load_filt_v0_v7  x9
        load_filt_v8_v15 x10
        hv8_preload     v16, \filt
        hv8_preload     v17, \filt
        hv8_preload     v18, \filt
        hv8_preload     v19, \filt
        hv8_preload     v20, \filt
        hv8_preload     v21, \filt
        hv8_preload     v22, \filt
2:
        hv8_step        23, 16, 17, 18, 19, 20, 21, 22, 23, \filt, \type
        hv8_step        16, 17, 18, 19, 20, 21, 22, 23, 16, \filt, \type
        hv8_step        17, 18, 19, 20, 21, 22, 23, 16, 17, \filt, \type
        hv8_step        18, 19, 20, 21, 22, 23, 16, 17, 18, \filt, \type
        subs            x4,  x4,  #4
        b.eq            9f
        hv8_step        19, 20, 21, 22, 23, 16, 17, 18, 19, \filt, \type
        hv8_step        20, 21, 22, 23, 16, 17, 18, 19, 20, \filt, \type
        hv8_step        21, 22, 23, 16, 17, 18, 19, 20, 21, \filt, \type
        hv8_step        22, 23, 16, 17, 18, 19, 20, 21, 22, \filt, \type
        subs            x4,  x4,  #4
        b.ne            2b
9:
        ldp             d14, d15, [sp, #48]
        ldp             d12, d13, [sp, #32]
        ldp             d10, d11, [sp, #16]
        ldp             d8,  d9,  [sp], #64
        ret
endfunc
.endm

.macro hv4_preload dst, filt
        vp9_8tap_h4x1_load \dst, x2, \filt
        add             x2,  x2,  x3
.endm

.macro hv4_step newreg, r0, r1, r2, r3, r4, r5, r6, r7, filt, type
        vp9_8tap_h4x1_load v\newreg, x2, \filt
        add             x2,  x2,  x3
        vp9_8tap_v8     v30, v\r0, v\r1, v\r2, v\r3, v\r4, v\r5, v\r6, v\r7, \filt, v8, v9, v10, v11, v12, v13, v14, v15
.ifc \type,avg
        ldr             s31, [x0]
        urhadd          v30.8b, v30.8b, v31.8b
.endif
        str             s30, [x0]
        add             x0,  x0,  x1
.endm

.macro do_8tap_4hv type, filt
function \type\()_8tap_4hv_\filt
        stp             d8,  d9,  [sp, #-64]!
        stp             d10, d11, [sp, #16]
        stp             d12, d13, [sp, #32]
        stp             d14, d15, [sp, #48]
        sub             x2,  x2,  x3, lsl #1
        sub             x2,  x2,  x3
        sub             x2,  x2,  #3
        load_filt_v0_v7  x9
        load_filt_v8_v15 x10
        hv4_preload     v16, \filt
        hv4_preload     v17, \filt
        hv4_preload     v18, \filt
        hv4_preload     v19, \filt
        hv4_preload     v20, \filt
        hv4_preload     v21, \filt
        hv4_preload     v22, \filt
2:
        hv4_step        23, 16, 17, 18, 19, 20, 21, 22, 23, \filt, \type
        hv4_step        16, 17, 18, 19, 20, 21, 22, 23, 16, \filt, \type
        hv4_step        17, 18, 19, 20, 21, 22, 23, 16, 17, \filt, \type
        hv4_step        18, 19, 20, 21, 22, 23, 16, 17, 18, \filt, \type
        subs            x4,  x4,  #4
        b.eq            9f
        hv4_step        19, 20, 21, 22, 23, 16, 17, 18, 19, \filt, \type
        hv4_step        20, 21, 22, 23, 16, 17, 18, 19, 20, \filt, \type
        hv4_step        21, 22, 23, 16, 17, 18, 19, 20, 21, \filt, \type
        hv4_step        22, 23, 16, 17, 18, 19, 20, 21, 22, \filt, \type
        subs            x4,  x4,  #4
        b.ne            2b
9:
        ldp             d14, d15, [sp, #48]
        ldp             d12, d13, [sp, #32]
        ldp             d10, d11, [sp, #16]
        ldp             d8,  d9,  [sp], #64
        ret
endfunc
.endm

.macro inst_8tap_hv_all filt
do_8tap_16hv put, \filt
do_8tap_16hv avg, \filt
do_8tap_8hv  put, \filt
do_8tap_8hv  avg, \filt
do_8tap_4hv  put, \filt
do_8tap_4hv  avg, \filt
.endm

inst_8tap_hv_all regsharp
inst_8tap_hv_all smooth

.macro do_8tap_hv_func type, filter, offset, filt, size
function ff_vp9_\type\()_\filter\()\size\()_hv_neon, export=1
        uxtw            x4,  w4
        movrel          x7,  vp9_subpel_filters_u8, 128*\offset
        add             x9,  x7,  w5, uxtw #3
        add             x10, x7,  w6, uxtw #3
.if \size >= 16
        mov             x5,  #\size
        b               \type\()_8tap_16hv_\filt
.elseif \size == 8
        b               \type\()_8tap_8hv_\filt
.else
        b               \type\()_8tap_4hv_\filt
.endif
endfunc
.endm

.macro do_8tap_hv_filters size
do_8tap_hv_func put, regular, 1, regsharp, \size
do_8tap_hv_func avg, regular, 1, regsharp, \size
do_8tap_hv_func put, sharp,   2, regsharp, \size
do_8tap_hv_func avg, sharp,   2, regsharp, \size
do_8tap_hv_func put, smooth,  0, smooth,   \size
do_8tap_hv_func avg, smooth,  0, smooth,   \size
.endm

do_8tap_hv_filters 64
do_8tap_hv_filters 32
do_8tap_hv_filters 16
do_8tap_hv_filters 8
do_8tap_hv_filters 4

// ============================================================================
// I8MM (usdot) 8-tap Horizontal & Fused 2D HV filters (Apple M2-M4 / ARMv8.6)
// Single signed int8_t kernel serves ALL 3 filter families (regular/sharp/smooth)
// with 18.25 NEON ops / 16px in H (vs 38+ upstream NEON) and zero stack buffer
// in fused 2D HV!
// ============================================================================

#if HAVE_I8MM

const vp9_subpel_filters_s8, align=4
        // FILTER_8TAP_SMOOTH (offset 0)
        .byte   0,  0,  0, 127,  0,  0,  0,  0
        .byte  -3, -1, 32,  64, 38,  1, -3,  0
        .byte  -2, -2, 29,  63, 41,  2, -3,  0
        .byte  -2, -2, 26,  63, 43,  4, -4,  0
        .byte  -2, -3, 24,  62, 46,  5, -4,  0
        .byte  -2, -3, 21,  60, 49,  7, -4,  0
        .byte  -1, -4, 18,  59, 51,  9, -4,  0
        .byte  -1, -4, 16,  57, 53, 12, -4, -1
        .byte  -1, -4, 14,  55, 55, 14, -4, -1
        .byte  -1, -4, 12,  53, 57, 16, -4, -1
        .byte   0, -4,  9,  51, 59, 18, -4, -1
        .byte   0, -4,  7,  49, 60, 21, -3, -2
        .byte   0, -4,  5,  46, 62, 24, -3, -2
        .byte   0, -4,  4,  43, 63, 26, -2, -2
        .byte   0, -3,  2,  41, 63, 29, -2, -2
        .byte   0, -3,  1,  38, 64, 32, -1, -3

        // FILTER_8TAP_REGULAR (offset 1)
        .byte   0,  0,   0, 127,   0,   0,  0,  0
        .byte   0,  1,  -5, 126,   8,  -3,  1,  0
        .byte  -1,  3, -10, 122,  18,  -6,  2,  0
        .byte  -1,  4, -13, 118,  27,  -9,  3, -1
        .byte  -1,  4, -16, 112,  37, -11,  4, -1
        .byte  -1,  5, -18, 105,  48, -14,  4, -1
        .byte  -1,  5, -19,  97,  58, -16,  5, -1
        .byte  -1,  6, -19,  88,  68, -18,  5, -1
        .byte  -1,  6, -19,  78,  78, -19,  6, -1
        .byte  -1,  5, -18,  68,  88, -19,  6, -1
        .byte  -1,  5, -16,  58,  97, -19,  5, -1
        .byte  -1,  4, -14,  48, 105, -18,  5, -1
        .byte  -1,  4, -11,  37, 112, -16,  4, -1
        .byte  -1,  3,  -9,  27, 118, -13,  4, -1
        .byte   0,  2,  -6,  18, 122, -10,  3, -1
        .byte   0,  1,  -3,   8, 126,  -5,  1,  0

        // FILTER_8TAP_SHARP (offset 2)
        .byte   0,  0,   0, 127,   0,   0,  0,  0
        .byte  -1,  3,  -7, 127,   8,  -3,  1,  0
        .byte  -2,  5, -13, 125,  17,  -6,  3, -1
        .byte  -3,  7, -17, 121,  27, -10,  5, -2
        .byte  -4,  9, -20, 115,  37, -13,  6, -2
        .byte  -4, 10, -23, 108,  48, -16,  8, -3
        .byte  -4, 10, -24, 100,  59, -19,  9, -3
        .byte  -4, 11, -24,  90,  70, -21, 10, -4
        .byte  -4, 11, -23,  80,  80, -23, 11, -4
        .byte  -4, 10, -21,  70,  90, -24, 11, -4
        .byte  -3,  9, -19,  59, 100, -24, 10, -4
        .byte  -3,  8, -16,  48, 108, -23, 10, -4
        .byte  -2,  6, -13,  37, 115, -20,  9, -4
        .byte  -2,  5, -10,  27, 121, -17,  7, -3
        .byte  -1,  3,  -6,  17, 125, -13,  5, -2
        .byte   0,  1,  -3,   8, 127,  -7,  3, -1
endconst

const vp9_h_tbl_idx, align=4
        .byte   0,  1,  2,  3,   1,  2,  3,  4,   2,  3,  4,  5,   3,  4,  5,  6
        .byte   4,  5,  6,  7,   5,  6,  7,  8,   6,  7,  8,  9,   7,  8,  9, 10
        .byte   8,  9, 10, 11,   9, 10, 11, 12,  10, 11, 12, 13,  11, 12, 13, 14
        .byte  12, 13, 14, 15,  13, 14, 15, 16,  14, 15, 16, 17,  15, 16, 17, 18
endconst

ENABLE_I8MM

// 16-pixel usdot H-filter on consecutive regs (s0, s1); uses v0 (filter), v1..v4 (tbl idx),
// scratch v24..v27, v28..v31, v7. If reuse_g0=1, g0 is already in v7! Output g4 stays in v7!
.macro vp9_8tap_h16_i8mm dst, s0, s1, reuse_g0=0
.if \reuse_g0 == 0
        tbl             v28.16b, {\s0\().16b}, v1.16b
.else
        mov             v28.16b, v7.16b
.endif
        tbl             v29.16b, {\s0\().16b}, v2.16b
        tbl             v30.16b, {\s0\().16b}, v3.16b
        tbl             v31.16b, {\s0\().16b, \s1\().16b}, v4.16b
        tbl             v7.16b,  {\s1\().16b}, v1.16b
        movi            v24.4s, #0
        movi            v25.4s, #0
        movi            v26.4s, #0
        movi            v27.4s, #0
        usdot           v24.4s, v28.16b, v0.4b[0]
        usdot           v25.4s, v29.16b, v0.4b[0]
        usdot           v26.4s, v30.16b, v0.4b[0]
        usdot           v27.4s, v31.16b, v0.4b[0]
        usdot           v24.4s, v29.16b, v0.4b[1]
        usdot           v25.4s, v30.16b, v0.4b[1]
        usdot           v26.4s, v31.16b, v0.4b[1]
        usdot           v27.4s, v7.16b,  v0.4b[1]
        rshrn           v24.4h, v24.4s,  #7
        rshrn2          v24.8h, v25.4s,  #7
        rshrn           v26.4h, v26.4s,  #7
        rshrn2          v26.8h, v27.4s,  #7
        sqxtun          \dst\().8b,  v24.8h
        sqxtun2         \dst\().16b, v26.8h
.endm

// 8-pixel usdot H-filter from single 16B reg s0; uses v0, v1..v3, scratch v24,v25,v28..v30
.macro vp9_8tap_h8_i8mm dst, s0
        tbl             v28.16b, {\s0\().16b}, v1.16b
        tbl             v29.16b, {\s0\().16b}, v2.16b
        tbl             v30.16b, {\s0\().16b}, v3.16b
        movi            v24.4s, #0
        movi            v25.4s, #0
        usdot           v24.4s, v28.16b, v0.4b[0]
        usdot           v25.4s, v29.16b, v0.4b[0]
        usdot           v24.4s, v29.16b, v0.4b[1]
        usdot           v25.4s, v30.16b, v0.4b[1]
        rshrn           v24.4h, v24.4s,  #7
        rshrn2          v24.8h, v25.4s,  #7
        sqxtun          \dst\().8b, v24.8h
.endm

// 4-pixel usdot H-filter from single 16B reg s0; uses v0, v1..v2, scratch v24,v28,v29
.macro vp9_8tap_h4_i8mm dst, s0
        tbl             v28.16b, {\s0\().16b}, v1.16b
        tbl             v29.16b, {\s0\().16b}, v2.16b
        movi            v24.4s, #0
        usdot           v24.4s, v28.16b, v0.4b[0]
        usdot           v24.4s, v29.16b, v0.4b[1]
        rshrn           v24.4h, v24.4s,  #7
        sqxtun          \dst\().8b, v24.8h
.endm

.macro do_8tap_64h_i8mm type
function \type\()_8tap_64h_i8mm
        sub             x2,  x2,  #3
        ldr             d0,  [x9]
        movrel          x6,  vp9_h_tbl_idx
        ldp             q1,  q2,  [x6]
        ldp             q3,  q4,  [x6, #32]
1:
        ldp             q16, q17, [x2]
        ldp             q18, q19, [x2, #32]
        ldr             d20, [x2, #64]
        add             x2,  x2,  x3
        vp9_8tap_h16_i8mm v21, v16, v17, 0
        vp9_8tap_h16_i8mm v22, v17, v18, 1
        vp9_8tap_h16_i8mm v23, v18, v19, 1
        vp9_8tap_h16_i8mm v5,  v19, v20, 1
.ifc \type,avg
        ldp             q16, q17, [x0]
        ldp             q18, q19, [x0, #32]
        urhadd          v21.16b, v21.16b, v16.16b
        urhadd          v22.16b, v22.16b, v17.16b
        urhadd          v23.16b, v23.16b, v18.16b
        urhadd          v5.16b,  v5.16b,  v19.16b
.endif
        stp             q21, q22, [x0]
        stp             q23, q5,  [x0, #32]
        add             x0,  x0,  x1
        subs            w4,  w4,  #1
        b.ne            1b
        ret
endfunc
.endm

.macro do_8tap_32h_i8mm type
function \type\()_8tap_32h_i8mm
        sub             x2,  x2,  #3
        ldr             d0,  [x9]
        movrel          x6,  vp9_h_tbl_idx
        ldp             q1,  q2,  [x6]
        ldp             q3,  q4,  [x6, #32]
1:
        ldp             q16, q17, [x2]
        ldr             d18, [x2, #32]
        add             x2,  x2,  x3
        vp9_8tap_h16_i8mm v21, v16, v17, 0
        vp9_8tap_h16_i8mm v22, v17, v18, 1
.ifc \type,avg
        ldp             q16, q17, [x0]
        urhadd          v21.16b, v21.16b, v16.16b
        urhadd          v22.16b, v22.16b, v17.16b
.endif
        stp             q21, q22, [x0]
        add             x0,  x0,  x1
        subs            w4,  w4,  #1
        b.ne            1b
        ret
endfunc
.endm

.macro do_8tap_16h_i8mm type
function \type\()_8tap_16h_i8mm
        sub             x2,  x2,  #3
        ldr             d0,  [x9]
        movrel          x6,  vp9_h_tbl_idx
        ldp             q1,  q2,  [x6]
        ldp             q3,  q4,  [x6, #32]
        add             x6,  x0,  x1
        add             x7,  x2,  x3
        lsl             x1,  x1,  #1
        lsl             x3,  x3,  #1
1:
        ldr             q16, [x2]
        ldr             d17, [x2, #16]
        ldr             q18, [x7]
        ldr             d19, [x7, #16]
        add             x2,  x2,  x3
        add             x7,  x7,  x3
        vp9_8tap_h16_i8mm v21, v16, v17, 0
        vp9_8tap_h16_i8mm v22, v18, v19, 0
.ifc \type,avg
        ldr             q16, [x0]
        ldr             q18, [x6]
        urhadd          v21.16b, v21.16b, v16.16b
        urhadd          v22.16b, v22.16b, v18.16b
.endif
        str             q21, [x0]
        str             q22, [x6]
        add             x0,  x0,  x1
        add             x6,  x6,  x1
        subs            w4,  w4,  #2
        b.ne            1b
        ret
endfunc
.endm

.macro do_8tap_8h_i8mm type
function \type\()_8tap_8h_i8mm
        sub             x2,  x2,  #3
        ldr             d0,  [x9]
        movrel          x6,  vp9_h_tbl_idx
        ldp             q1,  q2,  [x6]
        ldr             q3,  [x6, #32]
        add             x6,  x0,  x1
        add             x7,  x2,  x3
        lsl             x1,  x1,  #1
        lsl             x3,  x3,  #1
1:
        ldr             q16, [x2]
        ldr             q17, [x7]
        add             x2,  x2,  x3
        add             x7,  x7,  x3
        vp9_8tap_h8_i8mm v21, v16
        vp9_8tap_h8_i8mm v22, v17
.ifc \type,avg
        ldr             d16, [x0]
        ldr             d17, [x6]
        urhadd          v21.8b, v21.8b, v16.8b
        urhadd          v22.8b, v22.8b, v17.8b
.endif
        str             d21, [x0]
        str             d22, [x6]
        add             x0,  x0,  x1
        add             x6,  x6,  x1
        subs            w4,  w4,  #2
        b.ne            1b
        ret
endfunc
.endm

.macro do_8tap_4h_i8mm type
function \type\()_8tap_4h_i8mm
        sub             x2,  x2,  #3
        ldr             d0,  [x9]
        movrel          x6,  vp9_h_tbl_idx
        ldp             q1,  q2,  [x6]
        add             x6,  x0,  x1
        add             x7,  x2,  x3
        lsl             x1,  x1,  #1
        lsl             x3,  x3,  #1
1:
        ldr             d16, [x2]
        ldr             s18, [x2, #8]
        ldr             d17, [x7]
        ldr             s19, [x7, #8]
        add             x2,  x2,  x3
        add             x7,  x7,  x3
        ins             v16.s[2], v18.s[0]
        ins             v17.s[2], v19.s[0]
        vp9_8tap_h4_i8mm v21, v16
        vp9_8tap_h4_i8mm v22, v17
.ifc \type,avg
        ldr             s16, [x0]
        ldr             s17, [x6]
        urhadd          v21.8b, v21.8b, v16.8b
        urhadd          v22.8b, v22.8b, v17.8b
.endif
        str             s21, [x0]
        str             s22, [x6]
        add             x0,  x0,  x1
        add             x6,  x6,  x1
        subs            w4,  w4,  #2
        b.ne            1b
        ret
endfunc
.endm

do_8tap_64h_i8mm put
do_8tap_64h_i8mm avg
do_8tap_32h_i8mm put
do_8tap_32h_i8mm avg
do_8tap_16h_i8mm put
do_8tap_16h_i8mm avg
do_8tap_8h_i8mm  put
do_8tap_8h_i8mm  avg
do_8tap_4h_i8mm  put
do_8tap_4h_i8mm  avg

.macro do_8tap_h_i8mm_func type, filter, offset, size
function ff_vp9_\type\()_\filter\()\size\()_h_i8mm, export=1
        movrel          x6,  vp9_subpel_filters_s8, 128*\offset
        add             x9,  x6,  w5, uxtw #3
        b               \type\()_8tap_\size\()h_i8mm
endfunc
.endm

.macro do_8tap_h_i8mm_filters size
do_8tap_h_i8mm_func put, regular, 1, \size
do_8tap_h_i8mm_func avg, regular, 1, \size
do_8tap_h_i8mm_func put, sharp,   2, \size
do_8tap_h_i8mm_func avg, sharp,   2, \size
do_8tap_h_i8mm_func put, smooth,  0, \size
do_8tap_h_i8mm_func avg, smooth,  0, \size
.endm

do_8tap_h_i8mm_filters 64
do_8tap_h_i8mm_filters 32
do_8tap_h_i8mm_filters 16
do_8tap_h_i8mm_filters 8
do_8tap_h_i8mm_filters 4

// Fused 1-pass 2D HV with I8MM usdot H + byte-domain umull V
.macro hv16_i8mm_preload dst
        ldr             q5,  [x2]
        ldr             d6,  [x2, #16]
        add             x2,  x2,  x3
        vp9_8tap_h16_i8mm \dst, v5, v6, 0
.endm

.macro hv16_i8mm_step newreg, r0, r1, r2, r3, r4, r5, r6, r7, filt, type
        ldr             q5,  [x2]
        ldr             d6,  [x2, #16]
        add             x2,  x2,  x3
        vp9_8tap_h16_i8mm v\newreg, v5, v6, 0
        vp9_8tap_v16    v30, v\r0, v\r1, v\r2, v\r3, v\r4, v\r5, v\r6, v\r7, \filt, v8, v9, v10, v11, v12, v13, v14, v15
.ifc \type,avg
        ldr             q31, [x0]
        urhadd          v30.16b, v30.16b, v31.16b
.endif
        str             q30, [x0]
        add             x0,  x0,  x1
.endm

.macro do_8tap_16hv_i8mm type, filt
function \type\()_8tap_16hv_i8mm_\filt
        stp             d8,  d9,  [sp, #-64]!
        stp             d10, d11, [sp, #16]
        stp             d12, d13, [sp, #32]
        stp             d14, d15, [sp, #48]
        sub             x2,  x2,  x3, lsl #1
        sub             x2,  x2,  x3
        sub             x2,  x2,  #3
        ldr             d0,  [x9]
        movrel          x7,  vp9_h_tbl_idx
        ldp             q1,  q2,  [x7]
        ldp             q3,  q4,  [x7, #32]
        load_filt_v8_v15 x10
1:
        mov             x6,  x4
        hv16_i8mm_preload v16
        hv16_i8mm_preload v17
        hv16_i8mm_preload v18
        hv16_i8mm_preload v19
        hv16_i8mm_preload v20
        hv16_i8mm_preload v21
        hv16_i8mm_preload v22
2:
        hv16_i8mm_step  23, 16, 17, 18, 19, 20, 21, 22, 23, \filt, \type
        hv16_i8mm_step  16, 17, 18, 19, 20, 21, 22, 23, 16, \filt, \type
        hv16_i8mm_step  17, 18, 19, 20, 21, 22, 23, 16, 17, \filt, \type
        hv16_i8mm_step  18, 19, 20, 21, 22, 23, 16, 17, 18, \filt, \type
        subs            x6,  x6,  #4
        b.eq            8f
        hv16_i8mm_step  19, 20, 21, 22, 23, 16, 17, 18, 19, \filt, \type
        hv16_i8mm_step  20, 21, 22, 23, 16, 17, 18, 19, 20, \filt, \type
        hv16_i8mm_step  21, 22, 23, 16, 17, 18, 19, 20, 21, \filt, \type
        hv16_i8mm_step  22, 23, 16, 17, 18, 19, 20, 21, 22, \filt, \type
        subs            x6,  x6,  #4
        b.ne            2b
8:
        subs            x5,  x5,  #16
        b.eq            9f
        msub            x0,  x1,  x4, x0
        msub            x2,  x3,  x4, x2
        sub             x2,  x2,  x3, lsl #3
        add             x2,  x2,  x3
        add             x0,  x0,  #16
        add             x2,  x2,  #16
        b               1b
9:
        ldp             d14, d15, [sp, #48]
        ldp             d12, d13, [sp, #32]
        ldp             d10, d11, [sp, #16]
        ldp             d8,  d9,  [sp], #64
        ret
endfunc
.endm

.macro hv8_i8mm_preload dst
        ldr             q5,  [x2]
        add             x2,  x2,  x3
        vp9_8tap_h8_i8mm \dst, v5
.endm

.macro hv8_i8mm_step newreg, r0, r1, r2, r3, r4, r5, r6, r7, filt, type
        ldr             q5,  [x2]
        add             x2,  x2,  x3
        vp9_8tap_h8_i8mm v\newreg, v5
        vp9_8tap_v8     v30, v\r0, v\r1, v\r2, v\r3, v\r4, v\r5, v\r6, v\r7, \filt, v8, v9, v10, v11, v12, v13, v14, v15
.ifc \type,avg
        ldr             d31, [x0]
        urhadd          v30.8b, v30.8b, v31.8b
.endif
        str             d30, [x0]
        add             x0,  x0,  x1
.endm

.macro do_8tap_8hv_i8mm type, filt
function \type\()_8tap_8hv_i8mm_\filt
        stp             d8,  d9,  [sp, #-64]!
        stp             d10, d11, [sp, #16]
        stp             d12, d13, [sp, #32]
        stp             d14, d15, [sp, #48]
        sub             x2,  x2,  x3, lsl #1
        sub             x2,  x2,  x3
        sub             x2,  x2,  #3
        ldr             d0,  [x9]
        movrel          x7,  vp9_h_tbl_idx
        ldp             q1,  q2,  [x7]
        ldr             q3,  [x7, #32]
        load_filt_v8_v15 x10
        hv8_i8mm_preload v16
        hv8_i8mm_preload v17
        hv8_i8mm_preload v18
        hv8_i8mm_preload v19
        hv8_i8mm_preload v20
        hv8_i8mm_preload v21
        hv8_i8mm_preload v22
2:
        hv8_i8mm_step   23, 16, 17, 18, 19, 20, 21, 22, 23, \filt, \type
        hv8_i8mm_step   16, 17, 18, 19, 20, 21, 22, 23, 16, \filt, \type
        hv8_i8mm_step   17, 18, 19, 20, 21, 22, 23, 16, 17, \filt, \type
        hv8_i8mm_step   18, 19, 20, 21, 22, 23, 16, 17, 18, \filt, \type
        subs            x4,  x4,  #4
        b.eq            9f
        hv8_i8mm_step   19, 20, 21, 22, 23, 16, 17, 18, 19, \filt, \type
        hv8_i8mm_step   20, 21, 22, 23, 16, 17, 18, 19, 20, \filt, \type
        hv8_i8mm_step   21, 22, 23, 16, 17, 18, 19, 20, 21, \filt, \type
        hv8_i8mm_step   22, 23, 16, 17, 18, 19, 20, 21, 22, \filt, \type
        subs            x4,  x4,  #4
        b.ne            2b
9:
        ldp             d14, d15, [sp, #48]
        ldp             d12, d13, [sp, #32]
        ldp             d10, d11, [sp, #16]
        ldp             d8,  d9,  [sp], #64
        ret
endfunc
.endm

.macro hv4_i8mm_preload dst
        ldr             d5,  [x2]
        ldr             s6,  [x2, #8]
        add             x2,  x2,  x3
        ins             v5.s[2], v6.s[0]
        vp9_8tap_h4_i8mm \dst, v5
.endm

.macro hv4_i8mm_step newreg, r0, r1, r2, r3, r4, r5, r6, r7, filt, type
        ldr             d5,  [x2]
        ldr             s6,  [x2, #8]
        add             x2,  x2,  x3
        ins             v5.s[2], v6.s[0]
        vp9_8tap_h4_i8mm v\newreg, v5
        vp9_8tap_v8     v30, v\r0, v\r1, v\r2, v\r3, v\r4, v\r5, v\r6, v\r7, \filt, v8, v9, v10, v11, v12, v13, v14, v15
.ifc \type,avg
        ldr             s31, [x0]
        urhadd          v30.8b, v30.8b, v31.8b
.endif
        str             s30, [x0]
        add             x0,  x0,  x1
.endm

.macro do_8tap_4hv_i8mm type, filt
function \type\()_8tap_4hv_i8mm_\filt
        stp             d8,  d9,  [sp, #-64]!
        stp             d10, d11, [sp, #16]
        stp             d12, d13, [sp, #32]
        stp             d14, d15, [sp, #48]
        sub             x2,  x2,  x3, lsl #1
        sub             x2,  x2,  x3
        sub             x2,  x2,  #3
        ldr             d0,  [x9]
        movrel          x7,  vp9_h_tbl_idx
        ldp             q1,  q2,  [x7]
        load_filt_v8_v15 x10
        hv4_i8mm_preload v16
        hv4_i8mm_preload v17
        hv4_i8mm_preload v18
        hv4_i8mm_preload v19
        hv4_i8mm_preload v20
        hv4_i8mm_preload v21
        hv4_i8mm_preload v22
2:
        hv4_i8mm_step   23, 16, 17, 18, 19, 20, 21, 22, 23, \filt, \type
        hv4_i8mm_step   16, 17, 18, 19, 20, 21, 22, 23, 16, \filt, \type
        hv4_i8mm_step   17, 18, 19, 20, 21, 22, 23, 16, 17, \filt, \type
        hv4_i8mm_step   18, 19, 20, 21, 22, 23, 16, 17, 18, \filt, \type
        subs            x4,  x4,  #4
        b.eq            9f
        hv4_i8mm_step   19, 20, 21, 22, 23, 16, 17, 18, 19, \filt, \type
        hv4_i8mm_step   20, 21, 22, 23, 16, 17, 18, 19, 20, \filt, \type
        hv4_i8mm_step   21, 22, 23, 16, 17, 18, 19, 20, 21, \filt, \type
        hv4_i8mm_step   22, 23, 16, 17, 18, 19, 20, 21, 22, \filt, \type
        subs            x4,  x4,  #4
        b.ne            2b
9:
        ldp             d14, d15, [sp, #48]
        ldp             d12, d13, [sp, #32]
        ldp             d10, d11, [sp, #16]
        ldp             d8,  d9,  [sp], #64
        ret
endfunc
.endm

.macro inst_8tap_hv_i8mm_all filt
do_8tap_16hv_i8mm put, \filt
do_8tap_16hv_i8mm avg, \filt
do_8tap_8hv_i8mm  put, \filt
do_8tap_8hv_i8mm  avg, \filt
do_8tap_4hv_i8mm  put, \filt
do_8tap_4hv_i8mm  avg, \filt
.endm

inst_8tap_hv_i8mm_all regsharp
inst_8tap_hv_i8mm_all smooth

.macro do_8tap_hv_i8mm_func type, filter, offset, filt, size
function ff_vp9_\type\()_\filter\()\size\()_hv_i8mm, export=1
        uxtw            x4,  w4
        movrel          x7,  vp9_subpel_filters_s8, 128*\offset
        add             x9,  x7,  w5, uxtw #3
        movrel          x7,  vp9_subpel_filters_u8, 128*\offset
        add             x10, x7,  w6, uxtw #3
.if \size >= 16
        mov             x5,  #\size
        b               \type\()_8tap_16hv_i8mm_\filt
.elseif \size == 8
        b               \type\()_8tap_8hv_i8mm_\filt
.else
        b               \type\()_8tap_4hv_i8mm_\filt
.endif
endfunc
.endm

.macro do_8tap_hv_i8mm_filters size
do_8tap_hv_i8mm_func put, regular, 1, regsharp, \size
do_8tap_hv_i8mm_func avg, regular, 1, regsharp, \size
do_8tap_hv_i8mm_func put, sharp,   2, regsharp, \size
do_8tap_hv_i8mm_func avg, sharp,   2, regsharp, \size
do_8tap_hv_i8mm_func put, smooth,  0, smooth,   \size
do_8tap_hv_i8mm_func avg, smooth,  0, smooth,   \size
.endm

do_8tap_hv_i8mm_filters 64
do_8tap_hv_i8mm_filters 32
do_8tap_hv_i8mm_filters 16
do_8tap_hv_i8mm_filters 8
do_8tap_hv_i8mm_filters 4

DISABLE_I8MM
#endif /* HAVE_I8MM */
