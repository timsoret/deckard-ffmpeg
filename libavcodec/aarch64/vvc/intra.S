/* -*-arm64-*-
 * vim: syntax=arm64asm
 *
 * AArch64 NEON optimised VVC 8/10/12-bit intra prediction functions
 *
 * Copyright (c) 2026 Deckard Player Contributors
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

#ifdef __MACH__
#define L(x) L##x
#else
#define L(x) .L##x
#endif

const planar_ramp_h, align=4
        .hword 0, 1, 2, 3, 4, 5, 6, 7
endconst

const mip_up8_wb, align=4
        .hword 7, 6, 5, 4, 3, 2, 1, 0
endconst

const mip_up8_wa, align=4
        .hword 1, 2, 3, 4, 5, 6, 7, 8
endconst

const mip_up16_wb, align=4
        .hword 15, 14, 13, 12, 11, 10, 9, 8
        .hword  7,  6,  5,  4,  3,  2, 1, 0
endconst

const mip_up16_wa, align=4
        .hword  1,  2,  3,  4,  5,  6,  7,  8
        .hword  9, 10, 11, 12, 13, 14, 15, 16
endconst

const pdpc_v_shifts, align=4
        .hword -1, -3, -5, -1,  0,  0,  0,  0   // nscale = 0 (cols 0..2)
        .hword -1, -2, -3, -4, -5, -6,  0,  0   // nscale = 1 (cols 0..5)
        .hword -1, -1, -2, -2, -3, -3, -4, -4   // nscale = 2 (cols 0..7)
        .hword -5, -5, -6, -6,  0,  0,  0,  0   // nscale = 2 (cols 8..11)
endconst

const pdpc_mask3, align=4
        .hword 0xffff, 0xffff, 0xffff, 0x0000
        .hword 0xffff, 0xffff, 0xffff, 0x0000
endconst

const pdpc_mask2, align=4
        .hword 0xffff, 0xffff, 0x0000, 0x0000
        .hword 0xffff, 0xffff, 0x0000, 0x0000
endconst

/* ============================================================================
 * 1. PRED_V (8-bit and 10/12-bit shared via byte-width scaling)
 * void pred_v(uint8_t *src, const uint8_t *top, int w, int h, ptrdiff_t stride)
 * Note: stride is in pixels.
 * ============================================================================ */

function ff_vvc_pred_v_16_neon, export=1
        lsl             w2, w2, #1
        lsl             x4, x4, #1
        b               L(pred_v_bytes)
endfunc

function ff_vvc_pred_v_8_neon, export=1
L(pred_v_bytes):
        cmp             w2, #16
        b.lt            L(pred_v_small)
        b.eq            L(pred_v_16)
        cmp             w2, #32
        b.eq            L(pred_v_32)
        cmp             w2, #64
        b.eq            L(pred_v_64)
        // bw == 128 (w=64, 16bpc)
        ldp             q0, q1, [x1]
        ldp             q2, q3, [x1, #32]
        ldp             q4, q5, [x1, #64]
        ldp             q6, q7, [x1, #96]
1:
        stp             q0, q1, [x0]
        stp             q2, q3, [x0, #32]
        stp             q4, q5, [x0, #64]
        stp             q6, q7, [x0, #96]
        add             x0, x0, x4
        subs            w3, w3, #1
        b.ne            1b
        ret

L(pred_v_64):
        ldp             q0, q1, [x1]
        ldp             q2, q3, [x1, #32]
        subs            w3, w3, #2
        b.lt            2f
        add             x5, x0, x4
        lsl             x6, x4, #1
1:
        stp             q0, q1, [x0]
        stp             q2, q3, [x0, #32]
        stp             q0, q1, [x5]
        stp             q2, q3, [x5, #32]
        add             x0, x0, x6
        add             x5, x5, x6
        subs            w3, w3, #2
        b.ge            1b
2:
        adds            w3, w3, #2
        b.eq            3f
        stp             q0, q1, [x0]
        stp             q2, q3, [x0, #32]
3:
        ret

L(pred_v_32):
        ldp             q0, q1, [x1]
        subs            w3, w3, #4
        b.lt            2f
        add             x5, x0, x4
        add             x6, x5, x4
        add             x7, x6, x4
        lsl             x9, x4, #2
1:
        stp             q0, q1, [x0]
        stp             q0, q1, [x5]
        stp             q0, q1, [x6]
        stp             q0, q1, [x7]
        add             x0, x0, x9
        add             x5, x5, x9
        add             x6, x6, x9
        add             x7, x7, x9
        subs            w3, w3, #4
        b.ge            1b
2:
        adds            w3, w3, #4
        b.eq            4f
3:
        stp             q0, q1, [x0]
        add             x0, x0, x4
        subs            w3, w3, #1
        b.ne            3b
4:
        ret

L(pred_v_16):
        ldr             q0, [x1]
        subs            w3, w3, #4
        b.lt            2f
        add             x5, x0, x4
        add             x6, x5, x4
        add             x7, x6, x4
        lsl             x9, x4, #2
1:
        str             q0, [x0]
        str             q0, [x5]
        str             q0, [x6]
        str             q0, [x7]
        add             x0, x0, x9
        add             x5, x5, x9
        add             x6, x6, x9
        add             x7, x7, x9
        subs            w3, w3, #4
        b.ge            1b
2:
        adds            w3, w3, #4
        b.eq            4f
3:
        str             q0, [x0]
        add             x0, x0, x4
        subs            w3, w3, #1
        b.ne            3b
4:
        ret

L(pred_v_small):
        cmp             w2, #8
        b.eq            L(pred_v_8)
        cmp             w2, #4
        b.eq            L(pred_v_4)
        // bw == 2
        ldrh            w5, [x1]
1:
        strh            w5, [x0]
        add             x0, x0, x4
        subs            w3, w3, #1
        b.ne            1b
        ret

L(pred_v_8):
        ldr             x5, [x1]
        subs            w3, w3, #4
        b.lt            2f
        add             x6, x0, x4
        add             x7, x6, x4
        add             x9, x7, x4
        lsl             x10, x4, #2
1:
        str             x5, [x0]
        str             x5, [x6]
        str             x5, [x7]
        str             x5, [x9]
        add             x0, x0, x10
        add             x6, x6, x10
        add             x7, x7, x10
        add             x9, x9, x10
        subs            w3, w3, #4
        b.ge            1b
2:
        adds            w3, w3, #4
        b.eq            4f
3:
        str             x5, [x0]
        add             x0, x0, x4
        subs            w3, w3, #1
        b.ne            3b
4:
        ret

L(pred_v_4):
        ldr             w5, [x1]
        subs            w3, w3, #4
        b.lt            2f
        add             x6, x0, x4
        add             x7, x6, x4
        add             x9, x7, x4
        lsl             x10, x4, #2
1:
        str             w5, [x0]
        str             w5, [x6]
        str             w5, [x7]
        str             w5, [x9]
        add             x0, x0, x10
        add             x6, x6, x10
        add             x7, x7, x10
        add             x9, x9, x10
        subs            w3, w3, #4
        b.ge            1b
2:
        adds            w3, w3, #4
        b.eq            4f
3:
        str             w5, [x0]
        add             x0, x0, x4
        subs            w3, w3, #1
        b.ne            3b
4:
        ret
endfunc

/* ============================================================================
 * 2. PRED_H (8-bit and 10/12-bit)
 * void pred_h(uint8_t *src, const uint8_t *left, int w, int h, ptrdiff_t stride)
 * ============================================================================ */

.macro pred_h_store_row reg, ptr, bw
.if \bw == 4
        str             s\reg, [\ptr]
.elseif \bw == 8
        str             d\reg, [\ptr]
.elseif \bw == 16
        str             q\reg, [\ptr]
.elseif \bw == 32
        stp             q\reg, q\reg, [\ptr]
.elseif \bw == 64
        stp             q\reg, q\reg, [\ptr]
        stp             q\reg, q\reg, [\ptr, #32]
.elseif \bw == 128
        stp             q\reg, q\reg, [\ptr]
        stp             q\reg, q\reg, [\ptr, #32]
        stp             q\reg, q\reg, [\ptr, #64]
        stp             q\reg, q\reg, [\ptr, #96]
.endif
.endm

.macro pred_h_8_loop bw
        subs            w3, w3, #4
        b.lt            2f
        add             x5, x0, x4
        add             x6, x5, x4
        add             x7, x6, x4
        lsl             x9, x4, #2
1:
        ldr             s0, [x1], #4
        dup             v1.16b, v0.b[0]
        dup             v2.16b, v0.b[1]
        dup             v3.16b, v0.b[2]
        dup             v4.16b, v0.b[3]
        pred_h_store_row 1, x0, \bw
        pred_h_store_row 2, x5, \bw
        pred_h_store_row 3, x6, \bw
        pred_h_store_row 4, x7, \bw
        add             x0, x0, x9
        add             x5, x5, x9
        add             x6, x6, x9
        add             x7, x7, x9
        subs            w3, w3, #4
        b.ge            1b
2:
        adds            w3, w3, #4
        b.eq            4f
3:
        ld1r            {v1.16b}, [x1], #1
        pred_h_store_row 1, x0, \bw
        add             x0, x0, x4
        subs            w3, w3, #1
        b.ne            3b
4:
        ret
.endm

function ff_vvc_pred_h_8_neon, export=1
        cmp             w2, #16
        b.lt            L(pred_h8_lt16)
        b.eq            L(pred_h8_16)
        cmp             w2, #32
        b.eq            L(pred_h8_32)
        // w == 64
        pred_h_8_loop   64
L(pred_h8_32):
        pred_h_8_loop   32
L(pred_h8_16):
        pred_h_8_loop   16
L(pred_h8_lt16):
        cmp             w2, #8
        b.eq            L(pred_h8_8)
        cmp             w2, #4
        b.eq            L(pred_h8_4)
        // w == 2
1:
        ldrb            w5, [x1], #1
        orr             w5, w5, w5, lsl #8
        strh            w5, [x0]
        add             x0, x0, x4
        subs            w3, w3, #1
        b.ne            1b
        ret
L(pred_h8_8):
        pred_h_8_loop   8
L(pred_h8_4):
        pred_h_8_loop   4
endfunc

.macro pred_h_16_loop bw
        subs            w3, w3, #4
        b.lt            2f
        add             x5, x0, x4
        add             x6, x5, x4
        add             x7, x6, x4
        lsl             x9, x4, #2
1:
        ldr             d0, [x1], #8
        dup             v1.8h, v0.h[0]
        dup             v2.8h, v0.h[1]
        dup             v3.8h, v0.h[2]
        dup             v4.8h, v0.h[3]
        pred_h_store_row 1, x0, \bw
        pred_h_store_row 2, x5, \bw
        pred_h_store_row 3, x6, \bw
        pred_h_store_row 4, x7, \bw
        add             x0, x0, x9
        add             x5, x5, x9
        add             x6, x6, x9
        add             x7, x7, x9
        subs            w3, w3, #4
        b.ge            1b
2:
        adds            w3, w3, #4
        b.eq            4f
3:
        ld1r            {v1.8h}, [x1], #2
        pred_h_store_row 1, x0, \bw
        add             x0, x0, x4
        subs            w3, w3, #1
        b.ne            3b
4:
        ret
.endm

function ff_vvc_pred_h_16_neon, export=1
        lsl             x4, x4, #1
        cmp             w2, #16
        b.lt            L(pred_h16_lt16)
        b.eq            L(pred_h16_16)
        cmp             w2, #32
        b.eq            L(pred_h16_32)
        // w == 64 (128B)
        pred_h_16_loop  128
L(pred_h16_32):
        pred_h_16_loop  64
L(pred_h16_16):
        pred_h_16_loop  32
L(pred_h16_lt16):
        cmp             w2, #8
        b.eq            L(pred_h16_8)
        cmp             w2, #4
        b.eq            L(pred_h16_4)
        // w == 2 (4B)
        pred_h_16_loop  4
L(pred_h16_8):
        pred_h_16_loop  16
L(pred_h16_4):
        pred_h_16_loop  8
endfunc

/* ============================================================================
 * 3. PRED_DC (8-bit and 10/12-bit)
 * void pred_dc(uint8_t *src, const uint8_t *top, const uint8_t *left,
 *              int w, int h, ptrdiff_t stride)
 * ============================================================================ */

// Sum w_len 8-bit pixels at [ptr] into w_out (clobbers v16..v19, w12, w13)
.macro sum_u8_to_w ptr, w_len, w_out
        cmp             \w_len, #16
        b.lt            10f
        b.eq            11f
        cmp             \w_len, #32
        b.eq            12f
        // 64
        ldp             q16, q17, [\ptr]
        ldp             q18, q19, [\ptr, #32]
        uaddlp          v16.8h, v16.16b
        uadalp          v16.8h, v17.16b
        uadalp          v16.8h, v18.16b
        uadalp          v16.8h, v19.16b
        uaddlv          s16, v16.8h
        fmov            \w_out, s16
        b               19f
12:
        ldp             q16, q17, [\ptr]
        uaddlp          v16.8h, v16.16b
        uadalp          v16.8h, v17.16b
        uaddlv          s16, v16.8h
        fmov            \w_out, s16
        b               19f
11:
        ldr             q16, [\ptr]
        uaddlv          h16, v16.16b
        umov            \w_out, v16.h[0]
        b               19f
10:
        cmp             \w_len, #8
        b.eq            13f
        cmp             \w_len, #4
        b.eq            14f
        // 2
        ldrb            \w_out, [\ptr]
        ldrb            w12, [\ptr, #1]
        add             \w_out, \w_out, w12
        b               19f
13:
        ldr             d16, [\ptr]
        uaddlv          h16, v16.8b
        umov            \w_out, v16.h[0]
        b               19f
14:
        ldr             s16, [\ptr]
        uaddlv          h16, v16.8b
        umov            \w_out, v16.h[0]
19:
.endm

// Sum w_len 16-bit pixels at [ptr] into w_out (clobbers v16..v23)
.macro sum_u16_to_w ptr, w_len, w_out
        cmp             \w_len, #16
        b.lt            20f
        b.eq            21f
        cmp             \w_len, #32
        b.eq            22f
        // 64
        ldp             q16, q17, [\ptr]
        ldp             q18, q19, [\ptr, #32]
        ldp             q20, q21, [\ptr, #64]
        ldp             q22, q23, [\ptr, #96]
        uaddlp          v16.4s, v16.8h
        uadalp          v16.4s, v17.8h
        uadalp          v16.4s, v18.8h
        uadalp          v16.4s, v19.8h
        uadalp          v16.4s, v20.8h
        uadalp          v16.4s, v21.8h
        uadalp          v16.4s, v22.8h
        uadalp          v16.4s, v23.8h
        addv            s16, v16.4s
        fmov            \w_out, s16
        b               29f
22:
        ldp             q16, q17, [\ptr]
        ldp             q18, q19, [\ptr, #32]
        uaddlp          v16.4s, v16.8h
        uadalp          v16.4s, v17.8h
        uadalp          v16.4s, v18.8h
        uadalp          v16.4s, v19.8h
        addv            s16, v16.4s
        fmov            \w_out, s16
        b               29f
21:
        ldp             q16, q17, [\ptr]
        uaddlp          v16.4s, v16.8h
        uadalp          v16.4s, v17.8h
        addv            s16, v16.4s
        fmov            \w_out, s16
        b               29f
20:
        cmp             \w_len, #8
        b.eq            23f
        cmp             \w_len, #4
        b.eq            24f
        // 2
        ldr             s16, [\ptr]
        uaddlv          s16, v16.4h
        fmov            \w_out, s16
        b               29f
23:
        ldr             q16, [\ptr]
        uaddlv          s16, v16.8h
        fmov            \w_out, s16
        b               29f
24:
        ldr             d16, [\ptr]
        uaddlv          s16, v16.4h
        fmov            \w_out, s16
29:
.endm

// Fill w_bytes x h block at [x0] with stride x5 using constant vector v0
.macro fill_const_block
        cmp             w3, #16
        b.lt            30f
        b.eq            31f
        cmp             w3, #32
        b.eq            32f
        cmp             w3, #64
        b.eq            33f
        // 128 bytes
34:
        stp             q0, q0, [x0]
        stp             q0, q0, [x0, #32]
        stp             q0, q0, [x0, #64]
        stp             q0, q0, [x0, #96]
        add             x0, x0, x5
        subs            w4, w4, #1
        b.ne            34b
        ret
33:
        subs            w4, w4, #2
        b.lt            332f
        add             x6, x0, x5
        lsl             x7, x5, #1
331:
        stp             q0, q0, [x0]
        stp             q0, q0, [x0, #32]
        stp             q0, q0, [x6]
        stp             q0, q0, [x6, #32]
        add             x0, x0, x7
        add             x6, x6, x7
        subs            w4, w4, #2
        b.ge            331b
332:
        adds            w4, w4, #2
        b.eq            39f
        stp             q0, q0, [x0]
        stp             q0, q0, [x0, #32]
        ret
32:
        subs            w4, w4, #4
        b.lt            322f
        add             x6, x0, x5
        add             x7, x6, x5
        add             x9, x7, x5
        lsl             x10, x5, #2
321:
        stp             q0, q0, [x0]
        stp             q0, q0, [x6]
        stp             q0, q0, [x7]
        stp             q0, q0, [x9]
        add             x0, x0, x10
        add             x6, x6, x10
        add             x7, x7, x10
        add             x9, x9, x10
        subs            w4, w4, #4
        b.ge            321b
322:
        adds            w4, w4, #4
        b.eq            39f
323:
        stp             q0, q0, [x0]
        add             x0, x0, x5
        subs            w4, w4, #1
        b.ne            323b
        ret
31:
        subs            w4, w4, #4
        b.lt            312f
        add             x6, x0, x5
        add             x7, x6, x5
        add             x9, x7, x5
        lsl             x10, x5, #2
311:
        str             q0, [x0]
        str             q0, [x6]
        str             q0, [x7]
        str             q0, [x9]
        add             x0, x0, x10
        add             x6, x6, x10
        add             x7, x7, x10
        add             x9, x9, x10
        subs            w4, w4, #4
        b.ge            311b
312:
        adds            w4, w4, #4
        b.eq            39f
313:
        str             q0, [x0]
        add             x0, x0, x5
        subs            w4, w4, #1
        b.ne            313b
        ret
30:
        cmp             w3, #8
        b.eq            35f
        cmp             w3, #4
        b.eq            36f
        // 2 bytes
        umov            w6, v0.h[0]
37:
        strh            w6, [x0]
        add             x0, x0, x5
        subs            w4, w4, #1
        b.ne            37b
        ret
35:
        subs            w4, w4, #4
        b.lt            352f
        add             x6, x0, x5
        add             x7, x6, x5
        add             x9, x7, x5
        lsl             x10, x5, #2
351:
        str             d0, [x0]
        str             d0, [x6]
        str             d0, [x7]
        str             d0, [x9]
        add             x0, x0, x10
        add             x6, x6, x10
        add             x7, x7, x10
        add             x9, x9, x10
        subs            w4, w4, #4
        b.ge            351b
352:
        adds            w4, w4, #4
        b.eq            39f
353:
        str             d0, [x0]
        add             x0, x0, x5
        subs            w4, w4, #1
        b.ne            353b
        ret
36:
        subs            w4, w4, #4
        b.lt            362f
        add             x6, x0, x5
        add             x7, x6, x5
        add             x9, x7, x5
        lsl             x10, x5, #2
361:
        str             s0, [x0]
        str             s0, [x6]
        str             s0, [x7]
        str             s0, [x9]
        add             x0, x0, x10
        add             x6, x6, x10
        add             x7, x7, x10
        add             x9, x9, x10
        subs            w4, w4, #4
        b.ge            361b
362:
        adds            w4, w4, #4
        b.eq            39f
363:
        str             s0, [x0]
        add             x0, x0, x5
        subs            w4, w4, #1
        b.ne            363b
39:
        ret
.endm

function ff_vvc_pred_dc_8_neon, export=1
        cmp             w3, w4
        b.gt            L(dc8_top_only)
        b.lt            L(dc8_left_only)
        // w == h
        sum_u8_to_w     x1, w3, w9
        sum_u8_to_w     x2, w4, w10
        add             w9, w9, w10
        lsl             w11, w3, #1         // count = 2*w
        b               L(dc8_finish)
L(dc8_top_only):
        sum_u8_to_w     x1, w3, w9
        mov             w11, w3
        b               L(dc8_finish)
L(dc8_left_only):
        sum_u8_to_w     x2, w4, w9
        mov             w11, w4
L(dc8_finish):
        clz             w12, w11
        mov             w13, #31
        sub             w13, w13, w12       // shift = log2(count)
        add             w9, w9, w11, lsr #1
        lsr             w9, w9, w13
        dup             v0.16b, w9
        fill_const_block
endfunc

function ff_vvc_pred_dc_16_neon, export=1
        cmp             w3, w4
        b.gt            L(dc16_top_only)
        b.lt            L(dc16_left_only)
        // w == h
        sum_u16_to_w    x1, w3, w9
        sum_u16_to_w    x2, w4, w10
        add             w9, w9, w10
        lsl             w11, w3, #1
        b               L(dc16_finish)
L(dc16_top_only):
        sum_u16_to_w    x1, w3, w9
        mov             w11, w3
        b               L(dc16_finish)
L(dc16_left_only):
        sum_u16_to_w    x2, w4, w9
        mov             w11, w4
L(dc16_finish):
        clz             w12, w11
        mov             w13, #31
        sub             w13, w13, w12
        add             w9, w9, w11, lsr #1
        lsr             w9, w9, w13
        dup             v0.8h, w9
        lsl             w3, w3, #1          // byte width
        lsl             x5, x5, #1          // byte stride
        fill_const_block
endfunc

/* ============================================================================
 * 4. PRED_PLANAR (8-bit and 10/12-bit, w in {4..64}, h in {1..64} incl. ISP)
 * void pred_planar(uint8_t *src, const uint8_t *top, const uint8_t *left,
 *                  int w, int h, ptrdiff_t stride)
 * ============================================================================ */

function ff_vvc_pred_planar_8_neon, export=1
        // Compute m = min(logw, logh), M = max(logw, logh), dw = logw - m, dh = logh - m
        clz             w6, w3
        clz             w7, w4
        mov             w8, #31
        sub             w6, w8, w6          // logw
        sub             w7, w8, w7          // logh
        cmp             w6, w7
        csel            w9, w6, w7, lt      // m
        csel            w10, w6, w7, gt     // M
        sub             w11, w6, w9         // dw
        sub             w12, w7, w9         // dh
        add             w10, w10, #1
        neg             w10, w10            // -(M + 1)
        dup             v0.8h, w10          // vNegShift
        dup             v1.8h, w11          // vDw
        dup             v2.8h, w12          // vDh
        ldrb            w13, [x1, w3, uxtw] // top[w]
        ldrb            w14, [x2, w4, uxtw] // left[h]
        dup             v3.8h, w13          // vTopW
        dup             v4.8h, w14          // vLeftH
        sub             w15, w4, #1
        dup             v5.8h, w15          // vHm1
        sub             w15, w3, #1
        dup             v16.8h, w15         // vWm1
        movrel          x16, planar_ramp_h
        ldr             q17, [x16]          // {0..7}
        movi            v18.8h, #1          // {1..1}

        cmp             w3, #16
        b.ge            L(pl8_x16)
        cmp             w3, #8
        b.eq            L(pl8_w8)
        cmp             w3, #4
        b.eq            L(pl8_w4)

        // w == 2 (4:2:0/4:2:2 chroma)
        ldrh            w6, [x1]
        ins             v19.h[0], w6
        uxtl            v19.8h, v19.8b
        sub             v20.4h, v16.4h, v17.4h
        ushl            v20.4h, v20.4h, v2.4h
        add             v21.4h, v17.4h, v18.4h
        ushl            v21.4h, v21.4h, v2.4h
        mul             v21.4h, v21.4h, v3.4h
        mov             v22.8b, v4.8b
        mla             v22.4h, v19.4h, v5.4h
        ushl            v22.4h, v22.4h, v1.4h
        add             v22.4h, v22.4h, v21.4h
        sub             v23.4h, v4.4h, v19.4h
        sshl            v23.4h, v23.4h, v1.4h
100:
        ldrb            w6, [x2], #1
        dup             v6.4h, w6
        mov             v24.8b, v22.8b
        mla             v24.4h, v20.4h, v6.h[0]
        add             v22.4h, v22.4h, v23.4h
        urshl           v24.4h, v24.4h, v0.4h
        xtn             v24.8b, v24.8h
        st1             {v24.h}[0], [x0]
        add             x0, x0, x5
        subs            w4, w4, #1
        b.ne            100b
        ret

L(pl8_w4):
        // w == 4
        ldr             s19, [x1]
        uxtl            v19.8h, v19.8b      // top[0..3]
        sub             v20.4h, v16.4h, v17.4h
        ushl            v20.4h, v20.4h, v2.4h   // w_left = (w-1-x) << dh
        add             v21.4h, v17.4h, v18.4h
        ushl            v21.4h, v21.4h, v2.4h   // (x+1) << dh
        mul             v21.4h, v21.4h, v3.4h   // H_base
        mov             v22.8b, v4.8b
        mla             v22.4h, v19.4h, v5.4h   // (h-1)*top + left[h]
        ushl            v22.4h, v22.4h, v1.4h   // V0
        add             v22.4h, v22.4h, v21.4h  // B = V0 + H_base
        sub             v23.4h, v4.4h, v19.4h
        sshl            v23.4h, v23.4h, v1.4h   // dV

        subs            w4, w4, #4
        b.lt            2f
1:
        ldr             s6, [x2], #4
        uxtl            v6.8h, v6.8b
        mov             v24.8b, v22.8b
        mla             v24.4h, v20.4h, v6.h[0]
        add             v22.4h, v22.4h, v23.4h
        urshl           v24.4h, v24.4h, v0.4h
        xtn             v24.8b, v24.8h
        str             s24, [x0]
        add             x0, x0, x5

        mov             v24.8b, v22.8b
        mla             v24.4h, v20.4h, v6.h[1]
        add             v22.4h, v22.4h, v23.4h
        urshl           v24.4h, v24.4h, v0.4h
        xtn             v24.8b, v24.8h
        str             s24, [x0]
        add             x0, x0, x5

        mov             v24.8b, v22.8b
        mla             v24.4h, v20.4h, v6.h[2]
        add             v22.4h, v22.4h, v23.4h
        urshl           v24.4h, v24.4h, v0.4h
        xtn             v24.8b, v24.8h
        str             s24, [x0]
        add             x0, x0, x5

        mov             v24.8b, v22.8b
        mla             v24.4h, v20.4h, v6.h[3]
        add             v22.4h, v22.4h, v23.4h
        urshl           v24.4h, v24.4h, v0.4h
        xtn             v24.8b, v24.8h
        str             s24, [x0]
        add             x0, x0, x5

        subs            w4, w4, #4
        b.ge            1b
2:
        adds            w4, w4, #4
        b.eq            4f
3:
        ldrb            w6, [x2], #1
        dup             v6.4h, w6
        mov             v24.8b, v22.8b
        mla             v24.4h, v20.4h, v6.h[0]
        add             v22.4h, v22.4h, v23.4h
        urshl           v24.4h, v24.4h, v0.4h
        xtn             v24.8b, v24.8h
        str             s24, [x0]
        add             x0, x0, x5
        subs            w4, w4, #1
        b.ne            3b
4:
        ret

L(pl8_w8):
        ldr             d19, [x1]
        uxtl            v19.8h, v19.8b
        sub             v20.8h, v16.8h, v17.8h
        ushl            v20.8h, v20.8h, v2.8h   // w_left
        add             v21.8h, v17.8h, v18.8h
        ushl            v21.8h, v21.8h, v2.8h
        mul             v21.8h, v21.8h, v3.8h   // H_base
        mov             v22.16b, v4.16b
        mla             v22.8h, v19.8h, v5.8h
        ushl            v22.8h, v22.8h, v1.8h
        add             v22.8h, v22.8h, v21.8h  // B
        sub             v23.8h, v4.8h, v19.8h
        sshl            v23.8h, v23.8h, v1.8h   // dV

        subs            w4, w4, #4
        b.lt            2f
1:
        ldr             s6, [x2], #4
        uxtl            v6.8h, v6.8b
        mov             v24.16b, v22.16b
        mla             v24.8h, v20.8h, v6.h[0]
        add             v22.8h, v22.8h, v23.8h
        urshl           v24.8h, v24.8h, v0.8h
        xtn             v24.8b, v24.8h
        str             d24, [x0]
        add             x0, x0, x5

        mov             v24.16b, v22.16b
        mla             v24.8h, v20.8h, v6.h[1]
        add             v22.8h, v22.8h, v23.8h
        urshl           v24.8h, v24.8h, v0.8h
        xtn             v24.8b, v24.8h
        str             d24, [x0]
        add             x0, x0, x5

        mov             v24.16b, v22.16b
        mla             v24.8h, v20.8h, v6.h[2]
        add             v22.8h, v22.8h, v23.8h
        urshl           v24.8h, v24.8h, v0.8h
        xtn             v24.8b, v24.8h
        str             d24, [x0]
        add             x0, x0, x5

        mov             v24.16b, v22.16b
        mla             v24.8h, v20.8h, v6.h[3]
        add             v22.8h, v22.8h, v23.8h
        urshl           v24.8h, v24.8h, v0.8h
        xtn             v24.8b, v24.8h
        str             d24, [x0]
        add             x0, x0, x5

        subs            w4, w4, #4
        b.ge            1b
2:
        adds            w4, w4, #4
        b.eq            4f
3:
        ldrb            w6, [x2], #1
        dup             v6.8h, w6
        mov             v24.16b, v22.16b
        mla             v24.8h, v20.8h, v6.h[0]
        add             v22.8h, v22.8h, v23.8h
        urshl           v24.8h, v24.8h, v0.8h
        xtn             v24.8b, v24.8h
        str             d24, [x0]
        add             x0, x0, x5
        subs            w4, w4, #1
        b.ne            3b
4:
        ret

L(pl8_x16):
        // 16-pixel vertical strips across x = 0, 16, ..., w - 16
        mov             w15, #0                 // x_off
        movi            v7.8h, #8
10:
        dup             v19.8h, w15
        add             v19.8h, v19.8h, v17.8h  // x_lo = x_off + 0..7
        add             v20.8h, v19.8h, v7.8h   // x_hi = x_off + 8..15

        // w_left_lo (v21), w_left_hi (v22)
        sub             v21.8h, v16.8h, v19.8h
        sub             v22.8h, v16.8h, v20.8h
        ushl            v21.8h, v21.8h, v2.8h
        ushl            v22.8h, v22.8h, v2.8h

        // H_base_lo (v23), H_base_hi (v24)
        add             v23.8h, v19.8h, v18.8h
        add             v24.8h, v20.8h, v18.8h
        ushl            v23.8h, v23.8h, v2.8h
        ushl            v24.8h, v24.8h, v2.8h
        mul             v23.8h, v23.8h, v3.8h
        mul             v24.8h, v24.8h, v3.8h

        // top[x_off .. x_off+15]
        ldr             q25, [x1, x15]
        uxtl            v26.8h, v25.8b          // top_lo
        uxtl2           v27.8h, v25.16b         // top_hi

        // B_lo (v28), B_hi (v29)
        mov             v28.16b, v4.16b
        mov             v29.16b, v4.16b
        mla             v28.8h, v26.8h, v5.8h
        mla             v29.8h, v27.8h, v5.8h
        ushl            v28.8h, v28.8h, v1.8h
        ushl            v29.8h, v29.8h, v1.8h
        add             v28.8h, v28.8h, v23.8h
        add             v29.8h, v29.8h, v24.8h

        // dV_lo (v26), dV_hi (v27)
        sub             v26.8h, v4.8h, v26.8h
        sub             v27.8h, v4.8h, v27.8h
        sshl            v26.8h, v26.8h, v1.8h
        sshl            v27.8h, v27.8h, v1.8h

        add             x9, x0, x15             // dst_p
        mov             x10, x2                 // left_p
        mov             w11, w4                 // rows
        subs            w11, w11, #4
        b.lt            12f
11:
        ldr             s6, [x10], #4
        uxtl            v6.8h, v6.8b

        mov             v30.16b, v28.16b
        mov             v31.16b, v29.16b
        mla             v30.8h, v21.8h, v6.h[0]
        mla             v31.8h, v22.8h, v6.h[0]
        add             v28.8h, v28.8h, v26.8h
        add             v29.8h, v29.8h, v27.8h
        urshl           v30.8h, v30.8h, v0.8h
        urshl           v31.8h, v31.8h, v0.8h
        xtn             v30.8b, v30.8h
        xtn2            v30.16b, v31.8h
        str             q30, [x9]
        add             x9, x9, x5

        mov             v30.16b, v28.16b
        mov             v31.16b, v29.16b
        mla             v30.8h, v21.8h, v6.h[1]
        mla             v31.8h, v22.8h, v6.h[1]
        add             v28.8h, v28.8h, v26.8h
        add             v29.8h, v29.8h, v27.8h
        urshl           v30.8h, v30.8h, v0.8h
        urshl           v31.8h, v31.8h, v0.8h
        xtn             v30.8b, v30.8h
        xtn2            v30.16b, v31.8h
        str             q30, [x9]
        add             x9, x9, x5

        mov             v30.16b, v28.16b
        mov             v31.16b, v29.16b
        mla             v30.8h, v21.8h, v6.h[2]
        mla             v31.8h, v22.8h, v6.h[2]
        add             v28.8h, v28.8h, v26.8h
        add             v29.8h, v29.8h, v27.8h
        urshl           v30.8h, v30.8h, v0.8h
        urshl           v31.8h, v31.8h, v0.8h
        xtn             v30.8b, v30.8h
        xtn2            v30.16b, v31.8h
        str             q30, [x9]
        add             x9, x9, x5

        mov             v30.16b, v28.16b
        mov             v31.16b, v29.16b
        mla             v30.8h, v21.8h, v6.h[3]
        mla             v31.8h, v22.8h, v6.h[3]
        add             v28.8h, v28.8h, v26.8h
        add             v29.8h, v29.8h, v27.8h
        urshl           v30.8h, v30.8h, v0.8h
        urshl           v31.8h, v31.8h, v0.8h
        xtn             v30.8b, v30.8h
        xtn2            v30.16b, v31.8h
        str             q30, [x9]
        add             x9, x9, x5

        subs            w11, w11, #4
        b.ge            11b
12:
        adds            w11, w11, #4
        b.eq            14f
13:
        ldrb            w6, [x10], #1
        dup             v6.8h, w6
        mov             v30.16b, v28.16b
        mov             v31.16b, v29.16b
        mla             v30.8h, v21.8h, v6.h[0]
        mla             v31.8h, v22.8h, v6.h[0]
        add             v28.8h, v28.8h, v26.8h
        add             v29.8h, v29.8h, v27.8h
        urshl           v30.8h, v30.8h, v0.8h
        urshl           v31.8h, v31.8h, v0.8h
        xtn             v30.8b, v30.8h
        xtn2            v30.16b, v31.8h
        str             q30, [x9]
        add             x9, x9, x5
        subs            w11, w11, #1
        b.ne            13b
14:
        add             w15, w15, #16
        cmp             w15, w3
        b.lt            10b
        ret
endfunc

function ff_vvc_pred_planar_16_neon, export=1
        lsl             x5, x5, #1          // byte stride
        clz             w6, w3
        clz             w7, w4
        mov             w8, #31
        sub             w6, w8, w6          // logw
        sub             w7, w8, w7          // logh
        cmp             w6, w7
        csel            w9, w6, w7, lt      // m
        csel            w10, w6, w7, gt     // M
        sub             w11, w6, w9         // dw
        sub             w12, w7, w9         // dh
        add             w10, w10, #1
        neg             w10, w10            // -(M + 1)
        dup             v0.4s, w10          // vNegShift (32-bit)
        dup             v1.4s, w11          // vDw (32-bit)
        dup             v2.8h, w12          // vDh (16-bit)
        ldrh            w13, [x1, w3, uxtw #1]  // top[w]
        ldrh            w14, [x2, w4, uxtw #1]  // left[h]
        dup             v3.4h, w13          // vTopW (16-bit)
        dup             v4.4s, w14          // vLeftH (32-bit)
        sub             w15, w4, #1
        dup             v5.4h, w15          // vHm1 (16-bit)
        sub             w15, w3, #1
        dup             v16.8h, w15         // vWm1 (16-bit)
        movrel          x16, planar_ramp_h
        ldr             q17, [x16]          // {0..7}
        movi            v18.8h, #1

        cmp             w3, #8
        b.ge            L(pl16_x8)
        cmp             w3, #4
        b.eq            L(pl16_w4)

        // w == 2 (4:2:0/4:2:2 chroma)
        ldr             s19, [x1]
        sub             v20.4h, v16.4h, v17.4h
        ushl            v20.4h, v20.4h, v2.4h
        add             v21.4h, v17.4h, v18.4h
        ushl            v21.4h, v21.4h, v2.4h
        umull           v21.4s, v21.4h, v3.4h
        mov             v22.16b, v4.16b
        umlal           v22.4s, v19.4h, v5.4h
        ushl            v22.4s, v22.4s, v1.4s
        add             v22.4s, v22.4s, v21.4s
        uxtl            v23.4s, v19.4h
        sub             v23.4s, v4.4s, v23.4s
        sshl            v23.4s, v23.4s, v1.4s
100:
        ldrh            w6, [x2], #2
        dup             v6.4h, w6
        mov             v24.16b, v22.16b
        umlal           v24.4s, v20.4h, v6.h[0]
        add             v22.4s, v22.4s, v23.4s
        urshl           v24.4s, v24.4s, v0.4s
        xtn             v24.4h, v24.4s
        str             s24, [x0]
        add             x0, x0, x5
        subs            w4, w4, #1
        b.ne            100b
        ret

L(pl16_w4):
        // w == 4
        ldr             d19, [x1]           // top[0..3]
        sub             v20.4h, v16.4h, v17.4h
        ushl            v20.4h, v20.4h, v2.4h   // w_left (u16)
        add             v21.4h, v17.4h, v18.4h
        ushl            v21.4h, v21.4h, v2.4h   // w_right (u16)
        umull           v21.4s, v21.4h, v3.4h   // H_base (u32)
        mov             v22.16b, v4.16b
        umlal           v22.4s, v19.4h, v5.4h   // (h-1)*top + left[h]
        ushl            v22.4s, v22.4s, v1.4s   // V0
        add             v22.4s, v22.4s, v21.4s  // B
        uxtl            v23.4s, v19.4h
        sub             v23.4s, v4.4s, v23.4s
        sshl            v23.4s, v23.4s, v1.4s   // dV

        subs            w4, w4, #4
        b.lt            2f
1:
        ldr             d6, [x2], #8
        mov             v24.16b, v22.16b
        umlal           v24.4s, v20.4h, v6.h[0]
        add             v22.4s, v22.4s, v23.4s
        urshl           v24.4s, v24.4s, v0.4s
        xtn             v24.4h, v24.4s
        str             d24, [x0]
        add             x0, x0, x5

        mov             v24.16b, v22.16b
        umlal           v24.4s, v20.4h, v6.h[1]
        add             v22.4s, v22.4s, v23.4s
        urshl           v24.4s, v24.4s, v0.4s
        xtn             v24.4h, v24.4s
        str             d24, [x0]
        add             x0, x0, x5

        mov             v24.16b, v22.16b
        umlal           v24.4s, v20.4h, v6.h[2]
        add             v22.4s, v22.4s, v23.4s
        urshl           v24.4s, v24.4s, v0.4s
        xtn             v24.4h, v24.4s
        str             d24, [x0]
        add             x0, x0, x5

        mov             v24.16b, v22.16b
        umlal           v24.4s, v20.4h, v6.h[3]
        add             v22.4s, v22.4s, v23.4s
        urshl           v24.4s, v24.4s, v0.4s
        xtn             v24.4h, v24.4s
        str             d24, [x0]
        add             x0, x0, x5

        subs            w4, w4, #4
        b.ge            1b
2:
        adds            w4, w4, #4
        b.eq            4f
3:
        ldrh            w6, [x2], #2
        dup             v6.4h, w6
        mov             v24.16b, v22.16b
        umlal           v24.4s, v20.4h, v6.h[0]
        add             v22.4s, v22.4s, v23.4s
        urshl           v24.4s, v24.4s, v0.4s
        xtn             v24.4h, v24.4s
        str             d24, [x0]
        add             x0, x0, x5
        subs            w4, w4, #1
        b.ne            3b
4:
        ret

L(pl16_x8):
        // 8-pixel vertical strips across x = 0, 8, ..., w - 8
        dup             v3.8h, w13          // vTopW (8h for umull2)
        sub             w15, w4, #1
        dup             v5.8h, w15          // vHm1 (8h for umlal2)
        mov             w15, #0             // x_off (pixels)
10:
        dup             v19.8h, w15
        add             v19.8h, v19.8h, v17.8h  // x = x_off + 0..7
        sub             v20.8h, v16.8h, v19.8h
        ushl            v20.8h, v20.8h, v2.8h   // w_left (u16, 8 lanes)
        add             v21.8h, v19.8h, v18.8h
        ushl            v21.8h, v21.8h, v2.8h   // w_right (u16, 8 lanes)
        umull           v22.4s, v21.4h, v3.4h   // H_base_lo
        umull2          v23.4s, v21.8h, v3.8h   // H_base_hi

        add             x9, x1, x15, lsl #1
        ldr             q24, [x9]               // top[x_off .. +7]
        mov             v25.16b, v4.16b
        mov             v26.16b, v4.16b
        umlal           v25.4s, v24.4h, v5.4h
        umlal2          v26.4s, v24.8h, v5.8h
        ushl            v25.4s, v25.4s, v1.4s
        ushl            v26.4s, v26.4s, v1.4s
        add             v25.4s, v25.4s, v22.4s  // B_lo
        add             v26.4s, v26.4s, v23.4s  // B_hi

        uxtl            v27.4s, v24.4h
        uxtl2           v28.4s, v24.8h
        sub             v27.4s, v4.4s, v27.4s
        sub             v28.4s, v4.4s, v28.4s
        sshl            v27.4s, v27.4s, v1.4s   // dV_lo
        sshl            v28.4s, v28.4s, v1.4s   // dV_hi

        add             x9, x0, x15, lsl #1     // dst_p
        mov             x10, x2                 // left_p
        mov             w11, w4                 // rows
        subs            w11, w11, #4
        b.lt            12f
11:
        ldr             d6, [x10], #8           // 4 rows of left[y]

        mov             v30.16b, v25.16b
        mov             v31.16b, v26.16b
        umlal           v30.4s, v20.4h, v6.h[0]
        umlal2          v31.4s, v20.8h, v6.h[0]
        add             v25.4s, v25.4s, v27.4s
        add             v26.4s, v26.4s, v28.4s
        urshl           v30.4s, v30.4s, v0.4s
        urshl           v31.4s, v31.4s, v0.4s
        xtn             v30.4h, v30.4s
        xtn2            v30.8h, v31.4s
        str             q30, [x9]
        add             x9, x9, x5

        mov             v30.16b, v25.16b
        mov             v31.16b, v26.16b
        umlal           v30.4s, v20.4h, v6.h[1]
        umlal2          v31.4s, v20.8h, v6.h[1]
        add             v25.4s, v25.4s, v27.4s
        add             v26.4s, v26.4s, v28.4s
        urshl           v30.4s, v30.4s, v0.4s
        urshl           v31.4s, v31.4s, v0.4s
        xtn             v30.4h, v30.4s
        xtn2            v30.8h, v31.4s
        str             q30, [x9]
        add             x9, x9, x5

        mov             v30.16b, v25.16b
        mov             v31.16b, v26.16b
        umlal           v30.4s, v20.4h, v6.h[2]
        umlal2          v31.4s, v20.8h, v6.h[2]
        add             v25.4s, v25.4s, v27.4s
        add             v26.4s, v26.4s, v28.4s
        urshl           v30.4s, v30.4s, v0.4s
        urshl           v31.4s, v31.4s, v0.4s
        xtn             v30.4h, v30.4s
        xtn2            v30.8h, v31.4s
        str             q30, [x9]
        add             x9, x9, x5

        mov             v30.16b, v25.16b
        mov             v31.16b, v26.16b
        umlal           v30.4s, v20.4h, v6.h[3]
        umlal2          v31.4s, v20.8h, v6.h[3]
        add             v25.4s, v25.4s, v27.4s
        add             v26.4s, v26.4s, v28.4s
        urshl           v30.4s, v30.4s, v0.4s
        urshl           v31.4s, v31.4s, v0.4s
        xtn             v30.4h, v30.4s
        xtn2            v30.8h, v31.4s
        str             q30, [x9]
        add             x9, x9, x5

        subs            w11, w11, #4
        b.ge            11b
12:
        adds            w11, w11, #4
        b.eq            14f
13:
        ldrh            w6, [x10], #2
        dup             v6.4h, w6
        mov             v30.16b, v25.16b
        mov             v31.16b, v26.16b
        umlal           v30.4s, v20.4h, v6.h[0]
        umlal2          v31.4s, v20.8h, v6.h[0]
        add             v25.4s, v25.4s, v27.4s
        add             v26.4s, v26.4s, v28.4s
        urshl           v30.4s, v30.4s, v0.4s
        urshl           v31.4s, v31.4s, v0.4s
        xtn             v30.4h, v30.4s
        xtn2            v30.8h, v31.4s
        str             q30, [x9]
        add             x9, x9, x5
        subs            w11, w11, #1
        b.ne            13b
14:
        add             w15, w15, #8
        cmp             w15, w3
        b.lt            10b
        ret
endfunc

/* ============================================================================
 * 5. PRED_MIP (8-bit, 10-bit, 12-bit)
 * void ff_vvc_pred_mip_core_{8,10,12}_neon(
 *     uint8_t *src, const uint8_t *top, const uint8_t *left,
 *     int w, int h, ptrdiff_t stride, const uint8_t *matrix, int flags)
 * flags = size_id | (is_transposed << 2). stride is in pixels.
 * ============================================================================ */

// Downsample n (4..64) pixels at [ptr] to bsize (2 or 4) uint16_t elements in dst_v.4h
// When bsize==2, n is always 4 (size_id==0: w=4,h=4).
.macro mip_downsample_8 ptr, w_n, w_bsize, dst_v
        cmp             \w_bsize, #2
        b.eq            50f
        cmp             \w_n, #8
        b.lt            51f
        b.eq            52f
        cmp             \w_n, #16
        b.eq            53f
        cmp             \w_n, #32
        b.eq            54f
        // n == 64, bsize == 4
        ldp             q16, q17, [\ptr]
        ldp             q18, q19, [\ptr, #32]
        uaddlp          v16.8h, v16.16b
        uaddlp          v17.8h, v17.16b
        uaddlp          v18.8h, v18.16b
        uaddlp          v19.8h, v19.16b
        addp            v16.8h, v16.8h, v17.8h
        addp            v18.8h, v18.8h, v19.8h
        addp            v16.8h, v16.8h, v18.8h
        addp            \dst_v\().8h, v16.8h, v16.8h
        urshr           \dst_v\().4h, \dst_v\().4h, #4
        b               59f
54:     // n == 32, bsize == 4
        ldp             q16, q17, [\ptr]
        uaddlp          v16.8h, v16.16b
        uaddlp          v17.8h, v17.16b
        addp            v16.8h, v16.8h, v17.8h
        addp            \dst_v\().8h, v16.8h, v16.8h
        urshr           \dst_v\().4h, \dst_v\().4h, #3
        b               59f
53:     // n == 16, bsize == 4
        ldr             q16, [\ptr]
        uaddlp          v16.8h, v16.16b
        addp            \dst_v\().8h, v16.8h, v16.8h
        urshr           \dst_v\().4h, \dst_v\().4h, #2
        b               59f
52:     // n == 8, bsize == 4
        ldr             d16, [\ptr]
        uaddlp          \dst_v\().4h, v16.8b
        urshr           \dst_v\().4h, \dst_v\().4h, #1
        b               59f
51:     // n == 4, bsize == 4
        ldr             s16, [\ptr]
        uxtl            \dst_v\().8h, v16.8b
        b               59f
50:     // n == 4, bsize == 2
        ldr             s16, [\ptr]
        uaddlp          \dst_v\().4h, v16.8b
        urshr           \dst_v\().4h, \dst_v\().4h, #1
59:
.endm

.macro mip_downsample_16 ptr, w_n, w_bsize, dst_v
        cmp             \w_bsize, #2
        b.eq            60f
        cmp             \w_n, #8
        b.lt            61f
        b.eq            62f
        cmp             \w_n, #16
        b.eq            63f
        cmp             \w_n, #32
        b.eq            64f
        // n == 64, bsize == 4
        ldp             q16, q17, [\ptr]
        ldp             q18, q19, [\ptr, #32]
        ldp             q20, q21, [\ptr, #64]
        ldp             q22, q23, [\ptr, #96]
        addp            v16.8h, v16.8h, v17.8h
        addp            v18.8h, v18.8h, v19.8h
        addp            v20.8h, v20.8h, v21.8h
        addp            v22.8h, v22.8h, v23.8h
        addp            v16.8h, v16.8h, v18.8h
        addp            v20.8h, v20.8h, v22.8h
        addp            v16.8h, v16.8h, v20.8h
        addp            \dst_v\().8h, v16.8h, v16.8h
        urshr           \dst_v\().4h, \dst_v\().4h, #4
        b               69f
64:     // n == 32, bsize == 4
        ldp             q16, q17, [\ptr]
        ldp             q18, q19, [\ptr, #32]
        addp            v16.8h, v16.8h, v17.8h
        addp            v18.8h, v18.8h, v19.8h
        addp            v16.8h, v16.8h, v18.8h
        addp            \dst_v\().8h, v16.8h, v16.8h
        urshr           \dst_v\().4h, \dst_v\().4h, #3
        b               69f
63:     // n == 16, bsize == 4
        ldp             q16, q17, [\ptr]
        addp            v16.8h, v16.8h, v17.8h
        addp            \dst_v\().8h, v16.8h, v16.8h
        urshr           \dst_v\().4h, \dst_v\().4h, #2
        b               69f
62:     // n == 8, bsize == 4
        ldr             q16, [\ptr]
        addp            \dst_v\().8h, v16.8h, v16.8h
        urshr           \dst_v\().4h, \dst_v\().4h, #1
        b               69f
61:     // n == 4, bsize == 4
        ld1             {\dst_v\().4h}, [\ptr]
        b               69f
60:     // n == 4, bsize == 2
        ldr             d16, [\ptr]
        addp            \dst_v\().4h, v16.4h, v16.4h
        urshr           \dst_v\().4h, \dst_v\().4h, #1
69:
.endm

// 4x4 uint16_t transpose in-place on r0..r3 (.4h), using scratch t0..t3
.macro transpose_4x4_h r0, r1, r2, r3, t0, t1, t2, t3
        trn1            \t0\().4h, \r0\().4h, \r1\().4h
        trn2            \t1\().4h, \r0\().4h, \r1\().4h
        trn1            \t2\().4h, \r2\().4h, \r3\().4h
        trn2            \t3\().4h, \r2\().4h, \r3\().4h
        trn1            \r0\().2s, \t0\().2s, \t2\().2s
        trn1            \r1\().2s, \t1\().2s, \t3\().2s
        trn2            \r2\().2s, \t0\().2s, \t2\().2s
        trn2            \r3\().2s, \t1\().2s, \t3\().2s
.endm

// Compute 4 MIP output values from 4 widened matrix rows (v18..v21 .8h) dotted with v0.8h
// v3.4s = ow, v4.4s = temp0, v5.4s = 0, v6.4s = max_val -> output in dst_v.4h
.macro mip_dot4_x8 dst_v
        smull           v24.4s, v18.4h, v0.4h
        smull           v25.4s, v19.4h, v0.4h
        smull           v26.4s, v20.4h, v0.4h
        smull           v27.4s, v21.4h, v0.4h
        smlal2          v24.4s, v18.8h, v0.8h
        smlal2          v25.4s, v19.8h, v0.8h
        smlal2          v26.4s, v20.8h, v0.8h
        smlal2          v27.4s, v21.8h, v0.8h
        addp            v24.4s, v24.4s, v25.4s
        addp            v26.4s, v26.4s, v27.4s
        addp            v24.4s, v24.4s, v26.4s
        add             v24.4s, v24.4s, v3.4s
        sshr            v24.4s, v24.4s, #6
        add             v24.4s, v24.4s, v4.4s
        smax            v24.4s, v24.4s, v5.4s
        smin            v24.4s, v24.4s, v6.4s
        xtn             \dst_v\().4h, v24.4s
.endm

.macro vvc_pred_mip_func bd
function ff_vvc_pred_mip_core_\bd\()_neon, export=1
        // Stack: 128B for uint16_t pred[64] at [sp], plus saved x19..x22 at [sp, #128..159]
        sub             sp, sp, #160
        stp             x19, x20, [sp, #128]
        stp             x21, x22, [sp, #144]

.if \bd > 8
        lsl             x5, x5, #1          // byte stride
.endif
        and             w19, w7, #3         // size_id (0, 1, 2)
        lsr             w20, w7, #2         // is_transposed (0 or 1)
        cmp             w19, #0
        mov             w9, #2
        mov             w10, #4
        csel            w9, w9, w10, eq     // boundary_size = (size_id==0) ? 2 : 4

        // Downsample top -> v0.4h, left -> v1.4h
.if \bd == 8
        mip_downsample_8  x1, w3, w9, v0
        mip_downsample_8  x2, w4, w9, v1
.else
        mip_downsample_16 x1, w3, w9, v0
        mip_downsample_16 x2, w4, w9, v1
.endif
        // If transposed, swap v0 and v1
        cbz             w20, 1f
        mov             v2.8b, v0.8b
        mov             v0.8b, v1.8b
        mov             v1.8b, v2.8b
1:
        // Pack reduced into v0.8h
        cbz             w19, 2f
        ins             v0.d[1], v1.d[0]    // size_id 1 or 2: 8 elements
        b               3f
2:
        ins             v0.s[1], v1.s[0]    // size_id 0: 4 elements
3:
        // temp0 = v0.h[0]
        umov            w11, v0.h[0]
        dup             v4.4s, w11          // temp0 (32-bit)
        dup             v2.8h, w11          // temp0 (16-bit)
        sub             v0.8h, v0.8h, v2.8h

        cmp             w19, #2
        b.eq            4f
        // size_id 0 or 1: reduced[0] = (1 << (bd-1)) - temp0
        mov             w12, #(1 << (\bd - 1))
        sub             w12, w12, w11
        ins             v0.h[0], w12
        cbz             w19, 5f
        // size_id == 1: sum 8 elements
        saddlv          s3, v0.8h
        b               6f
5:      // size_id == 0: sum 4 elements
        saddlv          s3, v0.4h
        b               6f
4:      // size_id == 2: shift right by 1 element, lane 7 = 0
        movi            v5.16b, #0
        ext             v0.16b, v0.16b, v5.16b, #2
        saddlv          s3, v0.8h
6:
        fmov            w12, s3
        mov             w13, #32
        sub             w13, w13, w12, lsl #5
        dup             v3.4s, w13          // ow
        movi            v5.4s, #0
        mov             w13, #((1 << \bd) - 1)
        dup             v6.4s, w13          // max_val

        // Dispatch matvec by size_id
        cbz             w19, L(mip_s0_\bd)
        cmp             w19, #1
        b.eq            L(mip_s1_\bd)

        // ---- size_id == 2: 8x8 output, in_size = 7, 64 rows x 7 bytes = 448B ----
        mov             x9, sp
        mov             w10, #16            // 16 groups of 4 rows = 64 outputs
7:
        ldr             q16, [x6]           // bytes 0..15
        ldr             q17, [x6, #12]      // bytes 12..27 (zero over-read!)
        add             x6, x6, #28
        ext             v19.16b, v16.16b, v16.16b, #7
        ext             v20.16b, v17.16b, v17.16b, #2
        ext             v21.16b, v17.16b, v17.16b, #9
        uxtl            v18.8h, v16.8b
        uxtl            v19.8h, v19.8b
        uxtl            v20.8h, v20.8b
        uxtl            v21.8h, v21.8b
        mip_dot4_x8     v24
        str             d24, [x9], #8
        subs            w10, w10, #1
        b.ne            7b

        // Transpose 8x8 uint16_t in [sp] if is_transposed
        cbz             w20, L(mip_upsample_\bd)
        // Top-left 4x4 (rows 0..3, cols 0..3)
        ldr             d16, [sp, #0]
        ldr             d17, [sp, #16]
        ldr             d18, [sp, #32]
        ldr             d19, [sp, #48]
        transpose_4x4_h v16, v17, v18, v19, v24, v25, v26, v27
        str             d16, [sp, #0]
        str             d17, [sp, #16]
        str             d18, [sp, #32]
        str             d19, [sp, #48]
        // Bottom-right 4x4 (rows 4..7, cols 4..7)
        ldr             d16, [sp, #72]
        ldr             d17, [sp, #88]
        ldr             d18, [sp, #104]
        ldr             d19, [sp, #120]
        transpose_4x4_h v16, v17, v18, v19, v24, v25, v26, v27
        str             d16, [sp, #72]
        str             d17, [sp, #88]
        str             d18, [sp, #104]
        str             d19, [sp, #120]
        // Swap & transpose Top-right (rows 0..3, cols 4..7) <-> Bottom-left (rows 4..7, cols 0..3)
        ldr             d16, [sp, #8]
        ldr             d17, [sp, #24]
        ldr             d18, [sp, #40]
        ldr             d19, [sp, #56]
        ldr             d20, [sp, #64]
        ldr             d21, [sp, #80]
        ldr             d22, [sp, #96]
        ldr             d23, [sp, #112]
        transpose_4x4_h v16, v17, v18, v19, v24, v25, v26, v27
        transpose_4x4_h v20, v21, v22, v23, v24, v25, v26, v27
        str             d20, [sp, #8]
        str             d21, [sp, #24]
        str             d22, [sp, #40]
        str             d23, [sp, #56]
        str             d16, [sp, #64]
        str             d17, [sp, #80]
        str             d18, [sp, #96]
        str             d19, [sp, #112]
        b               L(mip_upsample_\bd)

L(mip_s0_\bd):
        // ---- size_id == 0: 4x4 output, in_size = 4, up_hor=1, up_ver=1 ----
        ld4             {v16.8b, v17.8b, v18.8b, v19.8b}, [x6], #32
        ld4             {v20.8b, v21.8b, v22.8b, v23.8b}, [x6]
        uxtl            v16.8h, v16.8b
        uxtl            v17.8h, v17.8b
        uxtl            v18.8h, v18.8b
        uxtl            v19.8h, v19.8b
        uxtl            v20.8h, v20.8b
        uxtl            v21.8h, v21.8b
        uxtl            v22.8h, v22.8b
        uxtl            v23.8h, v23.8b

        smull           v24.4s, v16.4h, v0.h[0]
        smull2          v25.4s, v16.8h, v0.h[0]
        smull           v26.4s, v20.4h, v0.h[0]
        smull2          v27.4s, v20.8h, v0.h[0]
        smlal           v24.4s, v17.4h, v0.h[1]
        smlal2          v25.4s, v17.8h, v0.h[1]
        smlal           v26.4s, v21.4h, v0.h[1]
        smlal2          v27.4s, v21.8h, v0.h[1]
        smlal           v24.4s, v18.4h, v0.h[2]
        smlal2          v25.4s, v18.8h, v0.h[2]
        smlal           v26.4s, v22.4h, v0.h[2]
        smlal2          v27.4s, v22.8h, v0.h[2]
        smlal           v24.4s, v19.4h, v0.h[3]
        smlal2          v25.4s, v19.8h, v0.h[3]
        smlal           v26.4s, v23.4h, v0.h[3]
        smlal2          v27.4s, v23.8h, v0.h[3]

        add             v24.4s, v24.4s, v3.4s
        add             v25.4s, v25.4s, v3.4s
        add             v26.4s, v26.4s, v3.4s
        add             v27.4s, v27.4s, v3.4s
        sshr            v24.4s, v24.4s, #6
        sshr            v25.4s, v25.4s, #6
        sshr            v26.4s, v26.4s, #6
        sshr            v27.4s, v27.4s, #6
        add             v24.4s, v24.4s, v4.4s
        add             v25.4s, v25.4s, v4.4s
        add             v26.4s, v26.4s, v4.4s
        add             v27.4s, v27.4s, v4.4s
        smax            v24.4s, v24.4s, v5.4s
        smax            v25.4s, v25.4s, v5.4s
        smax            v26.4s, v26.4s, v5.4s
        smax            v27.4s, v27.4s, v5.4s
        smin            v24.4s, v24.4s, v6.4s
        smin            v25.4s, v25.4s, v6.4s
        smin            v26.4s, v26.4s, v6.4s
        smin            v27.4s, v27.4s, v6.4s
        xtn             v24.4h, v24.4s
        xtn             v25.4h, v25.4s
        xtn             v26.4h, v26.4s
        xtn             v27.4h, v27.4s
        cbz             w20, 8f
        transpose_4x4_h v24, v25, v26, v27, v16, v17, v18, v19
8:
.if \bd == 8
        xtn             v24.8b, v24.8h
        xtn             v25.8b, v25.8h
        xtn             v26.8b, v26.8h
        xtn             v27.8b, v27.8h
        str             s24, [x0]
        add             x0, x0, x5
        str             s25, [x0]
        add             x0, x0, x5
        str             s26, [x0]
        add             x0, x0, x5
        str             s27, [x0]
.else
        str             d24, [x0]
        add             x0, x0, x5
        str             d25, [x0]
        add             x0, x0, x5
        str             d26, [x0]
        add             x0, x0, x5
        str             d27, [x0]
.endif
        ldp             x19, x20, [sp, #128]
        ldp             x21, x22, [sp, #144]
        add             sp, sp, #160
        ret

L(mip_s1_\bd):
        // ---- size_id == 1: 4x4 output, in_size = 8, 16 rows x 8B = 128B ----
        ldp             q16, q17, [x6]
        uxtl            v18.8h, v16.8b
        uxtl2           v19.8h, v16.16b
        uxtl            v20.8h, v17.8b
        uxtl2           v21.8h, v17.16b
        mip_dot4_x8     v28

        ldp             q16, q17, [x6, #32]
        uxtl            v18.8h, v16.8b
        uxtl2           v19.8h, v16.16b
        uxtl            v20.8h, v17.8b
        uxtl2           v21.8h, v17.16b
        mip_dot4_x8     v29

        ldp             q16, q17, [x6, #64]
        uxtl            v18.8h, v16.8b
        uxtl2           v19.8h, v16.16b
        uxtl            v20.8h, v17.8b
        uxtl2           v21.8h, v17.16b
        mip_dot4_x8     v30

        ldp             q16, q17, [x6, #96]
        uxtl            v18.8h, v16.8b
        uxtl2           v19.8h, v16.16b
        uxtl            v20.8h, v17.8b
        uxtl2           v21.8h, v17.16b
        mip_dot4_x8     v31

        cbz             w20, 9f
        transpose_4x4_h v28, v29, v30, v31, v16, v17, v18, v19
9:
        str             d28, [sp, #0]
        str             d29, [sp, #8]
        str             d30, [sp, #16]
        str             d31, [sp, #24]

L(mip_upsample_\bd):
        // pred_size = (size_id == 2) ? 8 : 4  -> w21
        cmp             w19, #2
        mov             w9, #8
        mov             w10, #4
        csel            w21, w9, w10, eq        // pred_size
        // log2(pred_size) = (size_id == 2) ? 3 : 2
        mov             w9, #3
        mov             w10, #2
        csel            w11, w9, w10, eq
        lsr             w22, w3, w11            // up_hor = w / pred_size (1,2,4,8,16)
        lsr             w19, w4, w11            // up_ver = h / pred_size (1,2,4,8,16)

        // Step D1: Horizontal upsampling into rows y_out = (y+1)*up_ver - 1
        // dst_row0 = x0 + (up_ver - 1) * x5, row_step = up_ver * x5
        sub             w9, w19, #1
        madd            x9, x9, x5, x0          // dst_row
        mul             x10, x19, x5            // row_step (bytes)
        // left_ptr = x2 + (up_ver - 1)*sizeof(pixel), left_step = up_ver*sizeof(pixel)
        sub             w11, w19, #1
.if \bd == 8
        add             x11, x2, x11
        mov             x12, x19
.else
        add             x11, x2, x11, lsl #1
        lsl             x12, x19, #1
.endif
        mov             x13, sp                 // pred_row ptr
        mov             w14, w21                // y counter = pred_size

        cmp             w22, #1
        b.eq            L(mip_uph1_\bd)
        cmp             w22, #2
        b.eq            L(mip_uph2_\bd)
        cmp             w22, #4
        b.eq            L(mip_uph4_\bd)
        cmp             w22, #8
        b.eq            L(mip_uph8_\bd)

        // ---- up_hor == 16 (only w=64, pred_size=4) ----
        movrel          x15, mip_up16_wb
        ldp             q16, q17, [x15]         // wb_lo (15..8), wb_hi (7..0)
        movrel          x15, mip_up16_wa
        ldp             q18, q19, [x15]         // wa_lo (1..8), wa_hi (9..16)
10:
        ldr             d1, [x13], #8           // after = pred[0..3]
.if \bd == 8
        ldrb            w15, [x11]
.else
        ldrh            w15, [x11]
.endif
        add             x11, x11, x12
        ins             v0.h[3], w15
        ext             v0.8b, v0.8b, v1.8b, #6 // [left, pred0, pred1, pred2]
        mov             x15, x9
        // j = 0..3 -> 4 x 16 = 64 pixels
.irp J, 0, 1, 2, 3
        mul             v20.8h, v16.8h, v0.h[\J]
        mul             v21.8h, v17.8h, v0.h[\J]
        mla             v20.8h, v18.8h, v1.h[\J]
        mla             v21.8h, v19.8h, v1.h[\J]
        urshr           v20.8h, v20.8h, #4
        urshr           v21.8h, v21.8h, #4
  .if \bd == 8
        xtn             v20.8b, v20.8h
        xtn2            v20.16b, v21.8h
        str             q20, [x15], #16
  .else
        stp             q20, q21, [x15], #32
  .endif
.endr
        add             x9, x9, x10
        subs            w14, w14, #1
        b.ne            10b
        b               L(mip_upv_\bd)

L(mip_uph1_\bd):
        // up_hor == 1: copy pred_size (4 or 8) pixels
        cmp             w21, #8
        b.eq            11f
12:
        ldr             d0, [x13], #8
.if \bd == 8
        xtn             v0.8b, v0.8h
        str             s0, [x9]
.else
        str             d0, [x9]
.endif
        add             x9, x9, x10
        subs            w14, w14, #1
        b.ne            12b
        b               L(mip_upv_\bd)
11:
        ldr             q0, [x13], #16
.if \bd == 8
        xtn             v0.8b, v0.8h
        str             d0, [x9]
.else
        str             q0, [x9]
.endif
        add             x9, x9, x10
        subs            w14, w14, #1
        b.ne            11b
        b               L(mip_upv_\bd)

L(mip_uph2_\bd):
        // up_hor == 2: urhadd + zip1(/zip2)
        cmp             w21, #8
        b.eq            14f
13:     // pred_size == 4 -> w == 8
        ldr             d1, [x13], #8
.if \bd == 8
        ldrb            w15, [x11]
.else
        ldrh            w15, [x11]
.endif
        add             x11, x11, x12
        ins             v0.h[3], w15
        ext             v0.8b, v0.8b, v1.8b, #6 // [left, p0, p1, p2]
        urhadd          v2.4h, v0.4h, v1.4h
        zip1            v3.4h, v2.4h, v1.4h
        zip2            v4.4h, v2.4h, v1.4h
.if \bd == 8
        xtn             v3.8b, v3.8h
        xtn             v4.8b, v4.8h
        ins             v3.s[1], v4.s[0]
        str             d3, [x9]
.else
        str             d3, [x9]
        str             d4, [x9, #8]
.endif
        add             x9, x9, x10
        subs            w14, w14, #1
        b.ne            13b
        b               L(mip_upv_\bd)

14:     // pred_size == 8 -> w == 16
        ldr             q1, [x13], #16
.if \bd == 8
        ldrb            w15, [x11]
.else
        ldrh            w15, [x11]
.endif
        add             x11, x11, x12
        ins             v0.h[7], w15
        ext             v0.16b, v0.16b, v1.16b, #14 // [left, p0..p6]
        urhadd          v2.8h, v0.8h, v1.8h
        zip1            v3.8h, v2.8h, v1.8h
        zip2            v4.8h, v2.8h, v1.8h
.if \bd == 8
        xtn             v3.8b, v3.8h
        xtn2            v3.16b, v4.8h
        str             q3, [x9]
.else
        stp             q3, q4, [x9]
.endif
        add             x9, x9, x10
        subs            w14, w14, #1
        b.ne            14b
        b               L(mip_upv_\bd)

L(mip_uph4_\bd):
        // up_hor == 4: k=1:(3B+A+2)>>2, k=2:urhadd(B,A), k=3:(B+3A+2)>>2, k=4:A -> st4!
        movi            v16.8h, #3
        cmp             w21, #8
        b.eq            16f
15:     // pred_size == 4 -> w == 16
        ldr             d23, [x13], #8
.if \bd == 8
        ldrb            w15, [x11]
.else
        ldrh            w15, [x11]
.endif
        add             x11, x11, x12
        ins             v0.h[3], w15
        ext             v0.8b, v0.8b, v23.8b, #6 // before[0..3]
        mul             v20.4h, v0.4h, v16.4h
        add             v20.4h, v20.4h, v23.4h
        urshr           v20.4h, v20.4h, #2
        urhadd          v21.4h, v0.4h, v23.4h
        mul             v22.4h, v23.4h, v16.4h
        add             v22.4h, v22.4h, v0.4h
        urshr           v22.4h, v22.4h, #2
.if \bd == 8
        xtn             v20.8b, v20.8h
        xtn             v21.8b, v21.8h
        xtn             v22.8b, v22.8h
        xtn             v23.8b, v23.8h
        // st4 of 4 lanes x 4 bytes = 16 bytes (interleave via zip!)
        zip1            v24.8b, v20.8b, v22.8b  // k1,k3 pairs
        zip1            v25.8b, v21.8b, v23.8b  // k2,k4 pairs
        zip1            v20.16b, v24.16b, v25.16b // [k1,k2,k3,k4] x 4 = 16B
        str             q20, [x9]
.else
        st4             {v20.4h, v21.4h, v22.4h, v23.4h}, [x9]
.endif
        add             x9, x9, x10
        subs            w14, w14, #1
        b.ne            15b
        b               L(mip_upv_\bd)

16:     // pred_size == 8 -> w == 32
        ldr             q23, [x13], #16
.if \bd == 8
        ldrb            w15, [x11]
.else
        ldrh            w15, [x11]
.endif
        add             x11, x11, x12
        ins             v0.h[7], w15
        ext             v0.16b, v0.16b, v23.16b, #14
        mul             v20.8h, v0.8h, v16.8h
        add             v20.8h, v20.8h, v23.8h
        urshr           v20.8h, v20.8h, #2
        urhadd          v21.8h, v0.8h, v23.8h
        mul             v22.8h, v23.8h, v16.8h
        add             v22.8h, v22.8h, v0.8h
        urshr           v22.8h, v22.8h, #2
.if \bd == 8
        xtn             v20.8b, v20.8h
        xtn             v21.8b, v21.8h
        xtn             v22.8b, v22.8h
        xtn             v23.8b, v23.8h
        st4             {v20.8b, v21.8b, v22.8b, v23.8b}, [x9]
.else
        st4             {v20.8h, v21.8h, v22.8h, v23.8h}, [x9]
.endif
        add             x9, x9, x10
        subs            w14, w14, #1
        b.ne            16b
        b               L(mip_upv_\bd)

L(mip_uph8_\bd):
        // up_hor == 8: pred_size == 4 (w=32) or pred_size == 8 (w=64)
        movrel          x15, mip_up8_wb
        ldr             q16, [x15]
        movrel          x15, mip_up8_wa
        ldr             q17, [x15]
        cmp             w21, #8
        b.eq            18f
17:     // pred_size == 4 -> w == 32
        ldr             d1, [x13], #8
.if \bd == 8
        ldrb            w15, [x11]
.else
        ldrh            w15, [x11]
.endif
        add             x11, x11, x12
        ins             v0.h[3], w15
        ext             v0.8b, v0.8b, v1.8b, #6
        mov             x15, x9
.irp J, 0, 1, 2, 3
        mul             v20.8h, v16.8h, v0.h[\J]
        mla             v20.8h, v17.8h, v1.h[\J]
        urshr           v20.8h, v20.8h, #3
  .if \bd == 8
        xtn             v20.8b, v20.8h
        str             d20, [x15], #8
  .else
        str             q20, [x15], #16
  .endif
.endr
        add             x9, x9, x10
        subs            w14, w14, #1
        b.ne            17b
        b               L(mip_upv_\bd)

18:     // pred_size == 8 -> w == 64
        ldr             q1, [x13], #16
.if \bd == 8
        ldrb            w15, [x11]
.else
        ldrh            w15, [x11]
.endif
        add             x11, x11, x12
        ins             v0.h[7], w15
        ext             v0.16b, v0.16b, v1.16b, #14
        mov             x15, x9
.irp J, 0, 1, 2, 3, 4, 5, 6, 7
        mul             v20.8h, v16.8h, v0.h[\J]
        mla             v20.8h, v17.8h, v1.h[\J]
        urshr           v20.8h, v20.8h, #3
  .if \bd == 8
        xtn             v20.8b, v20.8h
        str             d20, [x15], #8
  .else
        str             q20, [x15], #16
  .endif
.endr
        add             x9, x9, x10
        subs            w14, w14, #1
        b.ne            18b

L(mip_upv_\bd):
        // Step D2: Vertical upsampling (row-major across width w!)
        // w19 = up_ver (1,2,4,8,16), w21 = pred_size (4 or 8), x0 = src, x1 = top, w3 = w, x5 = byte stride
        cmp             w19, #1
        b.eq            L(mip_done_\bd)

        // before_row starts at top (x1); after_row starts at src + (up_ver-1)*x5
        mov             x9, x1                  // before_row
        sub             w10, w19, #1
        madd            x10, x10, x5, x0        // after_row
        mov             x11, x0                 // dst_seg_start (row j*up_ver)
        mul             x12, x19, x5            // seg_stride = up_ver * x5

        cmp             w19, #2
        b.eq            L(mip_upv2_\bd)

        // General up_ver in {4, 8, 16}: compute shift = log2(up_ver)
        clz             w13, w19
        mov             w14, #31
        sub             w13, w14, w13           // log2(up_ver) in {2, 3, 4}
        neg             w13, w13                // -shift for urshl!
        dup             v16.8h, w13             // vNegShift

20:     // segment loop j = 0..pred_size-1
        mov             w14, #1                 // k = 1..up_ver-1
        mov             x15, x11                // dst_row = dst_seg_start
21:
        sub             w16, w19, w14           // wb = up_ver - k
        dup             v17.8h, w16
        dup             v18.8h, w14             // wa = k
        // Row interpolation across width w3 (4, 8, 16, 32, 64)
.if \bd == 8
        cmp             w3, #16
        b.lt            22f
        mov             x16, #0
23:
        ldr             q19, [x9, x16]
        ldr             q20, [x10, x16]
        uxtl            v21.8h, v19.8b
        uxtl2           v22.8h, v19.16b
        uxtl            v23.8h, v20.8b
        uxtl2           v24.8h, v20.16b
        mul             v21.8h, v21.8h, v17.8h
        mul             v22.8h, v22.8h, v17.8h
        mla             v21.8h, v23.8h, v18.8h
        mla             v22.8h, v24.8h, v18.8h
        urshl           v21.8h, v21.8h, v16.8h
        urshl           v22.8h, v22.8h, v16.8h
        xtn             v21.8b, v21.8h
        xtn2            v21.16b, v22.8h
        str             q21, [x15, x16]
        add             x16, x16, #16
        cmp             w16, w3
        b.lt            23b
        b               25f
22:
        cmp             w3, #8
        b.eq            24f
        // w == 4
        ldr             s19, [x9]
        ldr             s20, [x10]
        uxtl            v21.8h, v19.8b
        uxtl            v23.8h, v20.8b
        mul             v21.4h, v21.4h, v17.4h
        mla             v21.4h, v23.4h, v18.4h
        urshl           v21.4h, v21.4h, v16.4h
        xtn             v21.8b, v21.8h
        str             s21, [x15]
        b               25f
24:     // w == 8
        ldr             d19, [x9]
        ldr             d20, [x10]
        uxtl            v21.8h, v19.8b
        uxtl            v23.8h, v20.8b
        mul             v21.8h, v21.8h, v17.8h
        mla             v21.8h, v23.8h, v18.8h
        urshl           v21.8h, v21.8h, v16.8h
        xtn             v21.8b, v21.8h
        str             d21, [x15]
.else
        cmp             w3, #8
        b.lt            22f
        mov             x16, #0
23:
        ldr             q19, [x9, x16]
        ldr             q20, [x10, x16]
        mul             v21.8h, v19.8h, v17.8h
        mla             v21.8h, v20.8h, v18.8h
        urshl           v21.8h, v21.8h, v16.8h
        str             q21, [x15, x16]
        add             x16, x16, #16
        cmp             w16, w3, lsl #1
        b.lt            23b
        b               25f
22:     // w == 4
        ldr             d19, [x9]
        ldr             d20, [x10]
        mul             v21.4h, v19.4h, v17.4h
        mla             v21.4h, v20.4h, v18.4h
        urshl           v21.4h, v21.4h, v16.4h
        str             d21, [x15]
.endif
25:
        add             x15, x15, x5
        add             w14, w14, #1
        cmp             w14, w19
        b.lt            21b

        mov             x9, x10                 // next before_row = this after_row
        add             x10, x10, x12
        add             x11, x11, x12
        subs            w21, w21, #1
        b.ne            20b
        b               L(mip_done_\bd)

L(mip_upv2_\bd):
        // Fast path for up_ver == 2: pure urhadd!
.if \bd == 8
        cmp             w3, #16
        b.lt            32f
30:
        mov             x16, #0
31:
        ldr             q19, [x9, x16]
        ldr             q20, [x10, x16]
        urhadd          v19.16b, v19.16b, v20.16b
        str             q19, [x11, x16]
        add             x16, x16, #16
        cmp             w16, w3
        b.lt            31b
        mov             x9, x10
        add             x10, x10, x12
        add             x11, x11, x12
        subs            w21, w21, #1
        b.ne            30b
        b               L(mip_done_\bd)
32:
        cmp             w3, #8
        b.eq            34f
33:     // w == 4
        ldr             s19, [x9]
        ldr             s20, [x10]
        urhadd          v19.8b, v19.8b, v20.8b
        str             s19, [x11]
        mov             x9, x10
        add             x10, x10, x12
        add             x11, x11, x12
        subs            w21, w21, #1
        b.ne            33b
        b               L(mip_done_\bd)
34:     // w == 8
        ldr             d19, [x9]
        ldr             d20, [x10]
        urhadd          v19.8b, v19.8b, v20.8b
        str             d19, [x11]
        mov             x9, x10
        add             x10, x10, x12
        add             x11, x11, x12
        subs            w21, w21, #1
        b.ne            34b
.else
        cmp             w3, #8
        b.lt            32f
30:
        mov             x16, #0
31:
        ldr             q19, [x9, x16]
        ldr             q20, [x10, x16]
        urhadd          v19.8h, v19.8h, v20.8h
        str             q19, [x11, x16]
        add             x16, x16, #16
        cmp             w16, w3, lsl #1
        b.lt            31b
        mov             x9, x10
        add             x10, x10, x12
        add             x11, x11, x12
        subs            w21, w21, #1
        b.ne            30b
        b               L(mip_done_\bd)
32:     // w == 4
        ldr             d19, [x9]
        ldr             d20, [x10]
        urhadd          v19.4h, v19.4h, v20.4h
        str             d19, [x11]
        mov             x9, x10
        add             x10, x10, x12
        add             x11, x11, x12
        subs            w21, w21, #1
        b.ne            32b
.endif

L(mip_done_\bd):
        ldp             x19, x20, [sp, #128]
        ldp             x21, x22, [sp, #144]
        add             sp, sp, #160
        ret
endfunc
.endm

vvc_pred_mip_func 8
vvc_pred_mip_func 10
vvc_pred_mip_func 12

/* ============================================================================
 * 6. PRED_ANGULAR_V CORE (8-bit, 10-bit, 12-bit)
 * void ff_vvc_pred_angular_v_core_{8,10,12}_neon(
 *     uint8_t *dst, const uint8_t *top, int w, int h, ptrdiff_t stride,
 *     int pos0, int dp, const int8_t *filter_tbl)
 * filter_tbl == NULL => chroma 2-tap; else luma 4-tap table (32 x 4 bytes).
 * filter_tbl[0] == 0 => cubic (copy fast-path when fact==0), else Gaussian.
 * ============================================================================ */

function ff_vvc_pred_angular_v_core_8_neon, export=1
        // x0=dst, x1=top, w2=w, w3=h, x4=stride, w5=pos, w6=dp, x7=filter_tbl
        // w8 = allow_copy_on_fact0 (1 if filter_tbl==NULL || filter_tbl[0]==0)
        mov             w8, #1
        cbz             x7, 100f
        ldrb            w9, [x7]
        cmp             w9, #0
        cset            w8, eq
100:
        // Pure-copy fast path when allow_copy_on_fact0 && (pos & 31)==0 && (dp & 31)==0
        cbz             w8, 1f
        orr             w9, w5, w6
        tst             w9, #31
        b.ne            1f
        asr             w9, w5, #5
        add             x11, x1, w9, sxtw
        asr             w9, w6, #5
        sxtw            x9, w9              // src row step (bytes)
        cmp             w2, #16
        b.lt            104f
        b.eq            103f
        cmp             w2, #32
        b.eq            102f
        // w == 64 (64B/row)
101:
        ldp             q16, q17, [x11]
        ldp             q18, q19, [x11, #32]
        add             x11, x11, x9
        stp             q16, q17, [x0]
        stp             q18, q19, [x0, #32]
        add             x0, x0, x4
        subs            w3, w3, #1
        b.ne            101b
        ret
102:    // w == 32 (32B/row)
        ldp             q16, q17, [x11]
        add             x11, x11, x9
        stp             q16, q17, [x0]
        add             x0, x0, x4
        subs            w3, w3, #1
        b.ne            102b
        ret
103:    // w == 16 (16B/row)
        ldr             q16, [x11]
        add             x11, x11, x9
        str             q16, [x0]
        add             x0, x0, x4
        subs            w3, w3, #1
        b.ne            103b
        ret
104:
        cmp             w2, #8
        b.eq            105f
106:    // w == 4
        ldr             w12, [x11]
        add             x11, x11, x9
        str             w12, [x0]
        add             x0, x0, x4
        subs            w3, w3, #1
        b.ne            106b
        ret
105:    // w == 8
        ldr             x12, [x11]
        add             x11, x11, x9
        str             x12, [x0]
        add             x0, x0, x4
        subs            w3, w3, #1
        b.ne            105b
        ret

1:
        // Row loop
        asr             w9, w5, #5          // pos >> 5 (signed)
        and             w10, w5, #31        // fact
        add             w5, w5, w6          // pos += dp
        add             x11, x1, w9, sxtw   // p1 = top + (pos >> 5)

        cbnz            w10, 2f
        cbnz            w8, L(ang8_copy)
2:
        cbz             x7, L(ang8_chroma)

        // ---- 8-bit Luma 4-tap ----
        sub             x11, x11, #1        // p = p1 - 1
        ldr             s0, [x7, w10, uxtw #2]
        sxtl            v0.8h, v0.8b
        cmp             w2, #16
        b.lt            L(ang8_luma_lt16)

        // w >= 16: ping-pong preload q16, stream q17 without overlap until final 16B
        ldr             q16, [x11]
        add             x13, x11, #16
        mov             x14, x0
        subs            w12, w2, #16
        b.eq            30f
3:
        ldr             q17, [x13], #16
        ext             v18.16b, v16.16b, v17.16b, #1
        ext             v19.16b, v16.16b, v17.16b, #2
        ext             v20.16b, v16.16b, v17.16b, #3
        uxtl            v21.8h, v16.8b
        uxtl            v22.8h, v18.8b
        uxtl            v23.8h, v19.8b
        uxtl            v24.8h, v20.8b
        mul             v25.8h, v21.8h, v0.h[0]
        mul             v26.8h, v22.8h, v0.h[1]
        mla             v25.8h, v23.8h, v0.h[2]
        mla             v26.8h, v24.8h, v0.h[3]
        add             v25.8h, v25.8h, v26.8h
        sqrshrun        v25.8b, v25.8h, #6

        uxtl2           v21.8h, v16.16b
        uxtl2           v22.8h, v18.16b
        uxtl2           v23.8h, v19.16b
        uxtl2           v24.8h, v20.16b
        mul             v27.8h, v21.8h, v0.h[0]
        mul             v26.8h, v22.8h, v0.h[1]
        mla             v27.8h, v23.8h, v0.h[2]
        mla             v26.8h, v24.8h, v0.h[3]
        add             v27.8h, v27.8h, v26.8h
        sqrshrun2       v25.16b, v27.8h, #6
        str             q25, [x14], #16
        mov             v16.16b, v17.16b
        subs            w12, w12, #16
        b.gt            3b
30:     // Final 16 pixels: read bytes [w-1 .. w+2] (zero over-read!)
        ldr             s17, [x13, #-1]
        ext             v17.16b, v17.16b, v17.16b, #1
        ext             v18.16b, v16.16b, v17.16b, #1
        ext             v19.16b, v16.16b, v17.16b, #2
        ext             v20.16b, v16.16b, v17.16b, #3
        uxtl            v21.8h, v16.8b
        uxtl            v22.8h, v18.8b
        uxtl            v23.8h, v19.8b
        uxtl            v24.8h, v20.8b
        mul             v25.8h, v21.8h, v0.h[0]
        mul             v26.8h, v22.8h, v0.h[1]
        mla             v25.8h, v23.8h, v0.h[2]
        mla             v26.8h, v24.8h, v0.h[3]
        add             v25.8h, v25.8h, v26.8h
        sqrshrun        v25.8b, v25.8h, #6

        uxtl2           v21.8h, v16.16b
        uxtl2           v22.8h, v18.16b
        uxtl2           v23.8h, v19.16b
        uxtl2           v24.8h, v20.16b
        mul             v27.8h, v21.8h, v0.h[0]
        mul             v26.8h, v22.8h, v0.h[1]
        mla             v27.8h, v23.8h, v0.h[2]
        mla             v26.8h, v24.8h, v0.h[3]
        add             v27.8h, v27.8h, v26.8h
        sqrshrun2       v25.16b, v27.8h, #6
        str             q25, [x14]
        b               L(ang8_next)

L(ang8_luma_lt16):
        cmp             w2, #8
        b.eq            4f
        // w == 4: read bytes 0..6
        ldr             s16, [x11]
        ldr             s17, [x11, #3]      // bytes 3..6
        ext             v17.8b, v17.8b, v17.8b, #1  // [b4,b5,b6, 0]
        ins             v16.s[1], v17.s[0]          // [b0,b1,b2,b3, b4,b5,b6, 0]
        ext             v18.8b, v16.8b, v16.8b, #1  // b1..b4
        ext             v19.8b, v16.8b, v16.8b, #2  // b2..b5
        ext             v20.8b, v16.8b, v16.8b, #3  // b3..b6
        uxtl            v21.8h, v16.8b
        uxtl            v22.8h, v18.8b
        uxtl            v23.8h, v19.8b
        uxtl            v24.8h, v20.8b
        mul             v25.4h, v21.4h, v0.h[0]
        mul             v26.4h, v22.4h, v0.h[1]
        mla             v25.4h, v23.4h, v0.h[2]
        mla             v26.4h, v24.4h, v0.h[3]
        add             v25.4h, v25.4h, v26.4h
        sqrshrun        v25.8b, v25.8h, #6
        str             s25, [x0]
        b               L(ang8_next)
4:      // w == 8: read bytes 0..10
        ldr             d16, [x11]
        ldr             s17, [x11, #7]      // bytes 7..10
        ext             v17.8b, v17.8b, v17.8b, #1  // bytes 8..10 at 0..2
        ext             v18.8b, v16.8b, v17.8b, #1
        ext             v19.8b, v16.8b, v17.8b, #2
        ext             v20.8b, v16.8b, v17.8b, #3
        uxtl            v21.8h, v16.8b
        uxtl            v22.8h, v18.8b
        uxtl            v23.8h, v19.8b
        uxtl            v24.8h, v20.8b
        mul             v25.8h, v21.8h, v0.h[0]
        mul             v26.8h, v22.8h, v0.h[1]
        mla             v25.8h, v23.8h, v0.h[2]
        mla             v26.8h, v24.8h, v0.h[3]
        add             v25.8h, v25.8h, v26.8h
        sqrshrun        v25.8b, v25.8h, #6
        str             d25, [x0]
        b               L(ang8_next)

L(ang8_chroma):
        // ---- 8-bit Chroma 2-tap: ((32-fact)*p1 + fact*p2 + 16) >> 5 ----
        mov             w12, #32
        sub             w12, w12, w10
        dup             v0.16b, w12
        dup             v1.16b, w10
        cmp             w2, #16
        b.lt            6f
        mov             x12, #0
5:
        add             x13, x11, x12
        ldr             q16, [x13]
        ldr             q17, [x13, #1]
        umull           v24.8h, v16.8b, v0.8b
        umull2          v25.8h, v16.16b, v0.16b
        umlal           v24.8h, v17.8b, v1.8b
        umlal2          v25.8h, v17.16b, v1.16b
        rshrn           v24.8b, v24.8h, #5
        rshrn2          v24.16b, v25.8h, #5
        str             q24, [x0, x12]
        add             x12, x12, #16
        cmp             w12, w2
        b.lt            5b
        b               L(ang8_next)
6:
        cmp             w2, #8
        b.eq            7f
        // w == 4
        ldr             s16, [x11]
        ldr             s17, [x11, #1]
        umull           v24.8h, v16.8b, v0.8b
        umlal           v24.8h, v17.8b, v1.8b
        rshrn           v24.8b, v24.8h, #5
        str             s24, [x0]
        b               L(ang8_next)
7:      // w == 8
        ldr             d16, [x11]
        ldr             d17, [x11, #1]
        umull           v24.8h, v16.8b, v0.8b
        umlal           v24.8h, v17.8b, v1.8b
        rshrn           v24.8b, v24.8h, #5
        str             d24, [x0]
        b               L(ang8_next)

L(ang8_copy):
        cmp             w2, #16
        b.lt            9f
        b.eq            81f
        cmp             w2, #32
        b.eq            82f
        // w == 64
        ldp             q16, q17, [x11]
        ldp             q18, q19, [x11, #32]
        stp             q16, q17, [x0]
        stp             q18, q19, [x0, #32]
        b               L(ang8_next)
82:
        ldp             q16, q17, [x11]
        stp             q16, q17, [x0]
        b               L(ang8_next)
81:
        ldr             q16, [x11]
        str             q16, [x0]
        b               L(ang8_next)
9:
        cmp             w2, #8
        b.eq            10f
        ldr             w12, [x11]
        str             w12, [x0]
        b               L(ang8_next)
10:
        ldr             x12, [x11]
        str             x12, [x0]

L(ang8_next):
        add             x0, x0, x4
        subs            w3, w3, #1
        b.ne            1b
        ret
endfunc

.macro vvc_pred_angular_v_16_func bd
function ff_vvc_pred_angular_v_core_\bd\()_neon, export=1
        // x0=dst, x1=top, w2=w, w3=h, x4=stride(pixels), w5=pos, w6=dp, x7=filter_tbl
        lsl             x4, x4, #1          // byte stride
        movi            v5.8h, #0
.if \bd == 10
        mvni            v6.8h, #0xfc, lsl #8    // 1023
.else
        mvni            v6.8h, #0xf0, lsl #8    // 4095
.endif
        mov             w8, #1
        cbz             x7, 100f
        ldrb            w9, [x7]
        cmp             w9, #0
        cset            w8, eq
100:
        // Pure-copy fast path when allow_copy_on_fact0 && (pos & 31)==0 && (dp & 31)==0
        cbz             w8, 1f
        orr             w9, w5, w6
        tst             w9, #31
        b.ne            1f
        asr             w9, w5, #5
        add             x11, x1, w9, sxtw #1
        asr             w9, w6, #5
        sxtw            x9, w9
        lsl             x9, x9, #1          // src row step (bytes)
        cmp             w2, #16
        b.lt            104f
        b.eq            103f
        cmp             w2, #32
        b.eq            102f
        // w == 64 (128B/row)
101:
        ldp             q16, q17, [x11]
        ldp             q18, q19, [x11, #32]
        ldp             q20, q21, [x11, #64]
        ldp             q22, q23, [x11, #96]
        add             x11, x11, x9
        stp             q16, q17, [x0]
        stp             q18, q19, [x0, #32]
        stp             q20, q21, [x0, #64]
        stp             q22, q23, [x0, #96]
        add             x0, x0, x4
        subs            w3, w3, #1
        b.ne            101b
        ret
102:    // w == 32 (64B/row)
        ldp             q16, q17, [x11]
        ldp             q18, q19, [x11, #32]
        add             x11, x11, x9
        stp             q16, q17, [x0]
        stp             q18, q19, [x0, #32]
        add             x0, x0, x4
        subs            w3, w3, #1
        b.ne            102b
        ret
103:    // w == 16 (32B/row)
        ldp             q16, q17, [x11]
        add             x11, x11, x9
        stp             q16, q17, [x0]
        add             x0, x0, x4
        subs            w3, w3, #1
        b.ne            103b
        ret
104:
        cmp             w2, #8
        b.eq            105f
106:    // w == 4 (8B/row)
        ldr             x12, [x11]
        add             x11, x11, x9
        str             x12, [x0]
        add             x0, x0, x4
        subs            w3, w3, #1
        b.ne            106b
        ret
105:    // w == 8 (16B/row)
        ldr             q16, [x11]
        add             x11, x11, x9
        str             q16, [x0]
        add             x0, x0, x4
        subs            w3, w3, #1
        b.ne            105b
        ret

1:
        asr             w9, w5, #5          // pos >> 5 (signed)
        and             w10, w5, #31        // fact
        add             w5, w5, w6          // pos += dp
        add             x11, x1, w9, sxtw #1 // p1 = top + (pos >> 5)

        cbnz            w10, 2f
        cbnz            w8, L(ang\bd\()_copy)
2:
        cbz             x7, L(ang\bd\()_chroma)

        // ---- 10/12-bit Luma 4-tap ----
        sub             x11, x11, #2        // p = p1 - 1
        ldr             s0, [x7, w10, uxtw #2]
        sxtl            v0.8h, v0.8b
        cmp             w2, #8
        b.lt            4f
        // w >= 8: ping-pong preload q16, stream q17 without overlap until final 8 pixels
        ldr             q16, [x11]
        add             x13, x11, #16
        mov             x14, x0
        subs            w12, w2, #8
        b.eq            30f
3:
        ldr             q17, [x13], #16
        ext             v18.16b, v16.16b, v17.16b, #2
        ext             v19.16b, v16.16b, v17.16b, #4
        ext             v20.16b, v16.16b, v17.16b, #6
        smull           v24.4s, v16.4h, v0.h[0]
        smull2          v25.4s, v16.8h, v0.h[0]
        smull           v26.4s, v18.4h, v0.h[1]
        smull2          v27.4s, v18.8h, v0.h[1]
        smlal           v24.4s, v19.4h, v0.h[2]
        smlal2          v25.4s, v19.8h, v0.h[2]
        smlal           v26.4s, v20.4h, v0.h[3]
        smlal2          v27.4s, v20.8h, v0.h[3]
        add             v24.4s, v24.4s, v26.4s
        add             v25.4s, v25.4s, v27.4s
        rshrn           v24.4h, v24.4s, #6
        rshrn2          v24.8h, v25.4s, #6
        smax            v24.8h, v24.8h, v5.8h
        smin            v24.8h, v24.8h, v6.8h
        str             q24, [x14], #16
        mov             v16.16b, v17.16b
        subs            w12, w12, #8
        b.gt            3b
30:     // Final 8 pixels: read halfwords [w-1 .. w+2] (zero over-read!)
        ldr             d17, [x13, #-2]
        ext             v17.16b, v17.16b, v17.16b, #2
        ext             v18.16b, v16.16b, v17.16b, #2
        ext             v19.16b, v16.16b, v17.16b, #4
        ext             v20.16b, v16.16b, v17.16b, #6
        smull           v24.4s, v16.4h, v0.h[0]
        smull2          v25.4s, v16.8h, v0.h[0]
        smull           v26.4s, v18.4h, v0.h[1]
        smull2          v27.4s, v18.8h, v0.h[1]
        smlal           v24.4s, v19.4h, v0.h[2]
        smlal2          v25.4s, v19.8h, v0.h[2]
        smlal           v26.4s, v20.4h, v0.h[3]
        smlal2          v27.4s, v20.8h, v0.h[3]
        add             v24.4s, v24.4s, v26.4s
        add             v25.4s, v25.4s, v27.4s
        rshrn           v24.4h, v24.4s, #6
        rshrn2          v24.8h, v25.4s, #6
        smax            v24.8h, v24.8h, v5.8h
        smin            v24.8h, v24.8h, v6.8h
        str             q24, [x14]
        b               L(ang\bd\()_next)

4:      // w == 4: halfwords 0..6 (14 bytes exact)
        ldr             d16, [x11]
        ldr             d17, [x11, #6]      // hw 3..6
        ext             v17.8b, v17.8b, v17.8b, #2  // hw 4..6 at 0..2
        ext             v18.8b, v16.8b, v17.8b, #2
        ext             v19.8b, v16.8b, v17.8b, #4
        ext             v20.8b, v16.8b, v17.8b, #6
        smull           v24.4s, v16.4h, v0.h[0]
        smull           v26.4s, v18.4h, v0.h[1]
        smlal           v24.4s, v19.4h, v0.h[2]
        smlal           v26.4s, v20.4h, v0.h[3]
        add             v24.4s, v24.4s, v26.4s
        rshrn           v24.4h, v24.4s, #6
        smax            v24.4h, v24.4h, v5.4h
        smin            v24.4h, v24.4h, v6.4h
        str             d24, [x0]
        b               L(ang\bd\()_next)

L(ang\bd\()_chroma):
        mov             w12, #32
        sub             w12, w12, w10
        dup             v0.8h, w12
        dup             v1.8h, w10
        cmp             w2, #8
        b.lt            6f
        mov             x12, #0
5:
        add             x13, x11, x12
        ldr             q16, [x13]
        ldr             q17, [x13, #2]
.if \bd == 10
        mul             v24.8h, v16.8h, v0.8h
        mla             v24.8h, v17.8h, v1.8h
        urshr           v24.8h, v24.8h, #5
.else
        umull           v24.4s, v16.4h, v0.4h
        umull2          v25.4s, v16.8h, v0.8h
        umlal           v24.4s, v17.4h, v1.4h
        umlal2          v25.4s, v17.8h, v1.8h
        rshrn           v24.4h, v24.4s, #5
        rshrn2          v24.8h, v25.4s, #5
.endif
        str             q24, [x0, x12]
        add             x12, x12, #16
        cmp             w12, w2, lsl #1
        b.lt            5b
        b               L(ang\bd\()_next)
6:      // w == 4
        ldr             d16, [x11]
        ldr             d17, [x11, #2]
.if \bd == 10
        mul             v24.4h, v16.4h, v0.4h
        mla             v24.4h, v17.4h, v1.4h
        urshr           v24.4h, v24.4h, #5
.else
        umull           v24.4s, v16.4h, v0.4h
        umlal           v24.4s, v17.4h, v1.4h
        rshrn           v24.4h, v24.4s, #5
.endif
        str             d24, [x0]
        b               L(ang\bd\()_next)

L(ang\bd\()_copy):
        cmp             w2, #16
        b.lt            80f
        b.eq            71f
        cmp             w2, #32
        b.eq            72f
        // w == 64 (128B)
        ldp             q16, q17, [x11]
        ldp             q18, q19, [x11, #32]
        ldp             q20, q21, [x11, #64]
        ldp             q22, q23, [x11, #96]
        stp             q16, q17, [x0]
        stp             q18, q19, [x0, #32]
        stp             q20, q21, [x0, #64]
        stp             q22, q23, [x0, #96]
        b               L(ang\bd\()_next)
72:
        ldp             q16, q17, [x11]
        ldp             q18, q19, [x11, #32]
        stp             q16, q17, [x0]
        stp             q18, q19, [x0, #32]
        b               L(ang\bd\()_next)
71:
        ldp             q16, q17, [x11]
        stp             q16, q17, [x0]
        b               L(ang\bd\()_next)
80:
        cmp             w2, #8
        b.lt            8f
        ldr             q16, [x11]
        str             q16, [x0]
        b               L(ang\bd\()_next)
8:
        ldr             x12, [x11]
        str             x12, [x0]

L(ang\bd\()_next):
        add             x0, x0, x4
        subs            w3, w3, #1
        b.ne            1b
        ret
endfunc
.endm

vvc_pred_angular_v_16_func 10
vvc_pred_angular_v_16_func 12

/* ============================================================================
 * 7. TRANSPOSE (8-bit and 16-bit) for PRED_ANGULAR_H
 * void ff_vvc_transpose_{8,16}_neon(uint8_t *dst, ptrdiff_t dst_stride,
 *                                   const uint8_t *src, int dst_w, int dst_h)
 * src is [dst_w][dst_h] (row stride = dst_h pixels); writes dst[y*dst_stride + x] = src[x*dst_h + y]
 * ============================================================================ */

function ff_vvc_transpose_8_neon, export=1
        // x0=dst, x1=dst_stride, x2=src, w3=dst_w, w4=dst_h
        // Both dst_w and dst_h are in {4, 8, 16, 32, 64}.
        uxtw            x5, w4              // src_stride = dst_h
        cmp             w3, #8
        b.lt            L(tr8_4x4)
        cmp             w4, #8
        b.lt            L(tr8_4x4)

        // 8x8 tiles
        mov             w6, #0              // y = 0..dst_h-8
1:
        mov             w7, #0              // x = 0..dst_w-8
2:
        // src tile at src + x*dst_h + y
        madd            x9, x7, x5, x2
        add             x9, x9, x6
        // dst tile at dst + y*dst_stride + x
        madd            x10, x6, x1, x0
        add             x10, x10, x7

        ldr             d0, [x9]
        add             x9, x9, x5
        ldr             d1, [x9]
        add             x9, x9, x5
        ldr             d2, [x9]
        add             x9, x9, x5
        ldr             d3, [x9]
        add             x9, x9, x5
        ldr             d4, [x9]
        add             x9, x9, x5
        ldr             d5, [x9]
        add             x9, x9, x5
        ldr             d6, [x9]
        add             x9, x9, x5
        ldr             d7, [x9]

        trn1            v16.8b, v0.8b, v1.8b
        trn2            v17.8b, v0.8b, v1.8b
        trn1            v18.8b, v2.8b, v3.8b
        trn2            v19.8b, v2.8b, v3.8b
        trn1            v20.8b, v4.8b, v5.8b
        trn2            v21.8b, v4.8b, v5.8b
        trn1            v22.8b, v6.8b, v7.8b
        trn2            v23.8b, v6.8b, v7.8b

        trn1            v0.4h, v16.4h, v18.4h
        trn2            v2.4h, v16.4h, v18.4h
        trn1            v1.4h, v17.4h, v19.4h
        trn2            v3.4h, v17.4h, v19.4h
        trn1            v4.4h, v20.4h, v22.4h
        trn2            v6.4h, v20.4h, v22.4h
        trn1            v5.4h, v21.4h, v23.4h
        trn2            v7.4h, v21.4h, v23.4h

        trn1            v16.2s, v0.2s, v4.2s
        trn2            v20.2s, v0.2s, v4.2s
        trn1            v17.2s, v1.2s, v5.2s
        trn2            v21.2s, v1.2s, v5.2s
        trn1            v18.2s, v2.2s, v6.2s
        trn2            v22.2s, v2.2s, v6.2s
        trn1            v19.2s, v3.2s, v7.2s
        trn2            v23.2s, v3.2s, v7.2s

        str             d16, [x10]
        add             x10, x10, x1
        str             d17, [x10]
        add             x10, x10, x1
        str             d18, [x10]
        add             x10, x10, x1
        str             d19, [x10]
        add             x10, x10, x1
        str             d20, [x10]
        add             x10, x10, x1
        str             d21, [x10]
        add             x10, x10, x1
        str             d22, [x10]
        add             x10, x10, x1
        str             d23, [x10]

        add             w7, w7, #8
        cmp             w7, w3
        b.lt            2b
        add             w6, w6, #8
        cmp             w6, w4
        b.lt            1b
        ret

L(tr8_4x4):
        mov             w6, #0              // y
3:
        mov             w7, #0              // x
4:
        madd            x9, x7, x5, x2
        add             x9, x9, x6
        madd            x10, x6, x1, x0
        add             x10, x10, x7

        ldr             s0, [x9]
        add             x9, x9, x5
        ldr             s1, [x9]
        add             x9, x9, x5
        ldr             s2, [x9]
        add             x9, x9, x5
        ldr             s3, [x9]

        trn1            v16.8b, v0.8b, v1.8b
        trn2            v17.8b, v0.8b, v1.8b
        trn1            v18.8b, v2.8b, v3.8b
        trn2            v19.8b, v2.8b, v3.8b
        trn1            v0.4h, v16.4h, v18.4h
        trn1            v1.4h, v17.4h, v19.4h
        trn2            v2.4h, v16.4h, v18.4h
        trn2            v3.4h, v17.4h, v19.4h

        str             s0, [x10]
        add             x10, x10, x1
        str             s1, [x10]
        add             x10, x10, x1
        str             s2, [x10]
        add             x10, x10, x1
        str             s3, [x10]

        add             w7, w7, #4
        cmp             w7, w3
        b.lt            4b
        add             w6, w6, #4
        cmp             w6, w4
        b.lt            3b
        ret
endfunc

function ff_vvc_transpose_16_neon, export=1
        // x0=dst, x1=dst_stride(pixels), x2=src, w3=dst_w, w4=dst_h
        lsl             x1, x1, #1          // dst byte stride
        ubfiz           x5, x4, #1, #32     // src byte stride = (uint32_t)dst_h * 2
        mov             w6, #0              // y (pixels)
1:
        mov             w7, #0              // x (pixels)
2:
        madd            x9, x7, x5, x2
        add             x9, x9, x6, lsl #1
        madd            x10, x6, x1, x0
        add             x10, x10, x7, lsl #1

        ldr             d0, [x9]
        add             x9, x9, x5
        ldr             d1, [x9]
        add             x9, x9, x5
        ldr             d2, [x9]
        add             x9, x9, x5
        ldr             d3, [x9]

        transpose_4x4_h v0, v1, v2, v3, v16, v17, v18, v19

        str             d0, [x10]
        add             x10, x10, x1
        str             d1, [x10]
        add             x10, x10, x1
        str             d2, [x10]
        add             x10, x10, x1
        str             d3, [x10]

        add             w7, w7, #4
        cmp             w7, w3
        b.lt            2b
        add             w6, w6, #4
        cmp             w6, w4
        b.lt            1b
        ret
endfunc

/* ============================================================================
 * 8. PDPC POST-FILTERS (8-bit and 10/12-bit)
 * Uses exact shift identity:
 *   val + (((ref - val) * (32 >> s) + 32) >> 6) == val + srshl(ref - val, -(s+1))
 * Valid for ALL 8/10/12-bit in signed 16-bit arithmetic!
 * ============================================================================ */

// void ff_vvc_pred_pdpc_h_{8,16}_neon(
//     uint8_t *src, const uint8_t *top, int w, int h, ptrdiff_t stride,
//     int inv_angle, int nscale)
function ff_vvc_pred_pdpc_h_8_neon, export=1
        // x0=src, x1=top, w2=w, w3=h, x4=stride, w5=inv_angle, w6=nscale
        mov             w7, #3
        lsl             w7, w7, w6          // 3 << nscale
        cmp             w3, w7
        csel            w3, w3, w7, lt      // rows = min(h, 3 << nscale)
        add             w8, w5, #256        // inv_angle_sum = 256 + inv_angle
        mov             w9, #0              // y
1:
        lsl             w10, w9, #1
        lsr             w10, w10, w6        // s = (y << 1) >> nscale
        add             w10, w10, #1
        neg             w10, w10            // -(s + 1)
        dup             v0.8h, w10
        asr             w11, w8, #9         // top offset
        add             w8, w8, w5
        add             x12, x1, w11, sxtw  // t_ptr

        cmp             w2, #16
        b.lt            3f
        mov             x13, #0
2:
        ldr             q16, [x0, x13]
        ldr             q17, [x12, x13]
        uxtl            v18.8h, v16.8b
        uxtl2           v19.8h, v16.16b
        uxtl            v20.8h, v17.8b
        uxtl2           v21.8h, v17.16b
        sub             v20.8h, v20.8h, v18.8h
        sub             v21.8h, v21.8h, v19.8h
        srshl           v20.8h, v20.8h, v0.8h
        srshl           v21.8h, v21.8h, v0.8h
        add             v18.8h, v18.8h, v20.8h
        add             v19.8h, v19.8h, v21.8h
        sqxtun          v18.8b, v18.8h
        sqxtun2         v18.16b, v19.8h
        str             q18, [x0, x13]
        add             x13, x13, #16
        cmp             w13, w2
        b.lt            2b
        b               5f
3:
        cmp             w2, #8
        b.eq            4f
        // w == 4
        ldr             s16, [x0]
        ldr             s17, [x12]
        uxtl            v18.8h, v16.8b
        uxtl            v20.8h, v17.8b
        sub             v20.4h, v20.4h, v18.4h
        srshl           v20.4h, v20.4h, v0.4h
        add             v18.4h, v18.4h, v20.4h
        sqxtun          v18.8b, v18.8h
        str             s18, [x0]
        b               5f
4:      // w == 8
        ldr             d16, [x0]
        ldr             d17, [x12]
        uxtl            v18.8h, v16.8b
        uxtl            v20.8h, v17.8b
        sub             v20.8h, v20.8h, v18.8h
        srshl           v20.8h, v20.8h, v0.8h
        add             v18.8h, v18.8h, v20.8h
        sqxtun          v18.8b, v18.8h
        str             d18, [x0]
5:
        add             x0, x0, x4
        add             w9, w9, #1
        cmp             w9, w3
        b.lt            1b
        ret
endfunc

function ff_vvc_pred_pdpc_h_16_neon, export=1
        lsl             x4, x4, #1          // byte stride
        mov             w7, #3
        lsl             w7, w7, w6
        cmp             w3, w7
        csel            w3, w3, w7, lt      // rows = min(h, 3 << nscale)
        add             w8, w5, #256
        mov             w9, #0
1:
        lsl             w10, w9, #1
        lsr             w10, w10, w6
        add             w10, w10, #1
        neg             w10, w10
        dup             v0.8h, w10
        asr             w11, w8, #9
        add             w8, w8, w5
        add             x12, x1, w11, sxtw #1

        cmp             w2, #8
        b.lt            3f
        mov             x13, #0
2:
        ldr             q16, [x0, x13]
        ldr             q17, [x12, x13]
        sub             v17.8h, v17.8h, v16.8h
        srshl           v17.8h, v17.8h, v0.8h
        add             v16.8h, v16.8h, v17.8h
        str             q16, [x0, x13]
        add             x13, x13, #16
        cmp             w13, w2, lsl #1
        b.lt            2b
        b               4f
3:      // w == 4
        ldr             d16, [x0]
        ldr             d17, [x12]
        sub             v17.4h, v17.4h, v16.4h
        srshl           v17.4h, v17.4h, v0.4h
        add             v16.4h, v16.4h, v17.4h
        str             d16, [x0]
4:
        add             x0, x0, x4
        add             w9, w9, #1
        cmp             w9, w3
        b.lt            1b
        ret
endfunc

// void ff_vvc_pred_pdpc_v_{8,16}_neon(
//     uint8_t *src, const uint8_t *left, int w, int h, ptrdiff_t stride,
//     int inv_angle, int nscale)
// Uses caller-saved x8..x17 only (never touches x18!).
.macro pdpc_v_setup_ptrs4 base_left, inv_sum, inv_ang, elem_shift
        asr             w17, \inv_sum, #9
        add             \inv_sum, \inv_sum, \inv_ang
        add             x9, \base_left, w17, sxtw #\elem_shift
        asr             w17, \inv_sum, #9
        add             \inv_sum, \inv_sum, \inv_ang
        add             x10, \base_left, w17, sxtw #\elem_shift
        asr             w17, \inv_sum, #9
        add             \inv_sum, \inv_sum, \inv_ang
        add             x11, \base_left, w17, sxtw #\elem_shift
        asr             w17, \inv_sum, #9
        add             \inv_sum, \inv_sum, \inv_ang
        add             x12, \base_left, w17, sxtw #\elem_shift
.endm

.macro pdpc_v_setup_ptrs8 base_left, inv_sum, inv_ang, elem_shift
        pdpc_v_setup_ptrs4 \base_left, \inv_sum, \inv_ang, \elem_shift
        asr             w17, \inv_sum, #9
        add             \inv_sum, \inv_sum, \inv_ang
        add             x13, \base_left, w17, sxtw #\elem_shift
        asr             w17, \inv_sum, #9
        add             \inv_sum, \inv_sum, \inv_ang
        add             x14, \base_left, w17, sxtw #\elem_shift
        asr             w17, \inv_sum, #9
        add             \inv_sum, \inv_sum, \inv_ang
        add             x15, \base_left, w17, sxtw #\elem_shift
        asr             w17, \inv_sum, #9
        add             \inv_sum, \inv_sum, \inv_ang
        add             x16, \base_left, w17, sxtw #\elem_shift
.endm

// 4-row x 4-col PDPC vertical core (8-bit): zero lane-insert dependency chain!
// Loads 4 contiguous bytes per column -> 4x4 byte transpose -> processes 2 rows/vec.
// Inputs: x0=src, x4=stride, w17=rows(multiple of 4), x9..x12=left col ptrs,
//         v0.8h = duplicated 4-lane shifts, v1.16b = mask (used when masked!=0).
.macro pdpc_v8_4col_4rows ncols, masked
        add             x13, x0, x4
        add             x14, x13, x4
        add             x15, x14, x4
        lsl             x16, x4, #2
11:
        ldr             s20, [x9], #4
        ldr             s21, [x10], #4
.if \ncols >= 3
        ldr             s22, [x11], #4
.endif
.if \ncols == 4
        ldr             s23, [x12], #4
.endif
        // 4x4 byte transpose -> v20=(row0,row1), v22=(row2,row3)
        trn1            v24.8b, v20.8b, v21.8b
        trn2            v25.8b, v20.8b, v21.8b
        trn1            v26.8b, v22.8b, v23.8b
        trn2            v27.8b, v22.8b, v23.8b
        trn1            v20.4h, v24.4h, v26.4h  // row0 in s[0]
        trn1            v21.4h, v25.4h, v27.4h  // row1 in s[0]
        trn2            v22.4h, v24.4h, v26.4h  // row2 in s[0]
        trn2            v23.4h, v25.4h, v27.4h  // row3 in s[0]
        ins             v20.s[1], v21.s[0]      // [row0 | row1]
        ins             v22.s[1], v23.s[0]      // [row2 | row3]

        ldr             s16, [x0]
        ldr             s17, [x13]
        ldr             s18, [x14]
        ldr             s19, [x15]
        ins             v16.s[1], v17.s[0]
        ins             v18.s[1], v19.s[0]

        uxtl            v24.8h, v16.8b
        uxtl            v25.8h, v18.8b
        uxtl            v20.8h, v20.8b
        uxtl            v22.8h, v22.8b
        sub             v20.8h, v20.8h, v24.8h
        sub             v22.8h, v22.8h, v25.8h
        srshl           v20.8h, v20.8h, v0.8h
        srshl           v22.8h, v22.8h, v0.8h
.if \masked
        and             v20.16b, v20.16b, v1.16b
        and             v22.16b, v22.16b, v1.16b
.endif
        add             v24.8h, v24.8h, v20.8h
        add             v25.8h, v25.8h, v22.8h
        sqxtun          v24.8b, v24.8h
        sqxtun          v25.8b, v25.8h

        str             s24, [x0]
        st1             {v24.s}[1], [x13]
        str             s25, [x14]
        st1             {v25.s}[1], [x15]
        add             x0, x0, x16
        add             x13, x13, x16
        add             x14, x14, x16
        add             x15, x15, x16
        subs            w17, w17, #4
        b.ne            11b
.endm

// 4-row x 4-col PDPC vertical core (16-bit): loads 4 contiguous halfwords per col -> 4x4 transpose!
.macro pdpc_v16_4col_4rows ncols, masked
        add             x13, x0, x4
        add             x14, x13, x4
        add             x15, x14, x4
        lsl             x16, x4, #2
12:
        ldr             d20, [x9], #8
        ldr             d21, [x10], #8
.if \ncols >= 3
        ldr             d22, [x11], #8
.endif
.if \ncols == 4
        ldr             d23, [x12], #8
.endif
        transpose_4x4_h v20, v21, v22, v23, v24, v25, v26, v27
        ldr             d16, [x0]
        ldr             d17, [x13]
        ldr             d18, [x14]
        ldr             d19, [x15]
        sub             v20.4h, v20.4h, v16.4h
        sub             v21.4h, v21.4h, v17.4h
        sub             v22.4h, v22.4h, v18.4h
        sub             v23.4h, v23.4h, v19.4h
        srshl           v20.4h, v20.4h, v0.4h
        srshl           v21.4h, v21.4h, v0.4h
        srshl           v22.4h, v22.4h, v0.4h
        srshl           v23.4h, v23.4h, v0.4h
.if \masked
        and             v20.8b, v20.8b, v1.8b
        and             v21.8b, v21.8b, v1.8b
        and             v22.8b, v22.8b, v1.8b
        and             v23.8b, v23.8b, v1.8b
.endif
        add             v16.4h, v16.4h, v20.4h
        add             v17.4h, v17.4h, v21.4h
        add             v18.4h, v18.4h, v22.4h
        add             v19.4h, v19.4h, v23.4h
        str             d16, [x0]
        str             d17, [x13]
        str             d18, [x14]
        str             d19, [x15]
        add             x0, x0, x16
        add             x13, x13, x16
        add             x14, x14, x16
        add             x15, x15, x16
        subs            w17, w17, #4
        b.ne            12b
.endm

function ff_vvc_pred_pdpc_v_8_neon, export=1
        // x0=src, x1=left, w2=w, w3=h (multiple of 4), x4=stride, w5=inv_angle, w6=nscale
        movrel          x7, pdpc_v_shifts
        ldr             q2, [x7, w6, uxtw #4]   // shift vector for cols 0..7
        dup             v0.2d, v2.d[0]          // duplicate cols 0..3 shifts for 2-row packing
        mov             w8, #3
        lsl             w8, w8, w6              // 3 << nscale
        cmp             w2, w8
        csel            w2, w2, w8, lt          // count in {3, 4, 6, 8, 12}
        add             w8, w5, #256            // inv_angle_sum

        cmp             w2, #4
        b.lt            L(pv8_c3)
        b.eq            L(pv8_c4)

        // count in {6, 8, 12}: Pass 1 = cols 0..3 (unmasked)
        mov             x7, x0                  // save src
        pdpc_v_setup_ptrs4 x1, w8, w5, 0
        mov             w17, w3
        pdpc_v8_4col_4rows 4, 0

        // Pass 2: cols 4..5 (count==6) or cols 4..7 (count==8,12)
        dup             v0.2d, v2.d[1]          // cols 4..7 shifts
        add             x0, x7, #4
        cmp             w2, #6
        b.eq            L(pv8_c6_p2)

        pdpc_v_setup_ptrs4 x1, w8, w5, 0
        mov             w17, w3
        pdpc_v8_4col_4rows 4, 0

        cmp             w2, #12
        b.ne            9f
        // Pass 3: cols 8..11 (nscale==2)
        movrel          x0, pdpc_v_shifts
        ldr             d0, [x0, #48]
        dup             v0.2d, v0.d[0]
        add             x0, x7, #8
        pdpc_v_setup_ptrs4 x1, w8, w5, 0
        mov             w17, w3
        pdpc_v8_4col_4rows 4, 0
9:
        ret

L(pv8_c6_p2):
        movrel          x13, pdpc_mask2
        ldr             q1, [x13]
        asr             w17, w8, #9
        add             w8, w8, w5
        add             x9, x1, w17, sxtw
        asr             w17, w8, #9
        add             x10, x1, w17, sxtw
        mov             w17, w3
        pdpc_v8_4col_4rows 2, 1
        ret

L(pv8_c4):
        pdpc_v_setup_ptrs4 x1, w8, w5, 0
        mov             w17, w3
        pdpc_v8_4col_4rows 4, 0
        ret

L(pv8_c3):
        movrel          x13, pdpc_mask3
        ldr             q1, [x13]
        asr             w17, w8, #9
        add             w8, w8, w5
        add             x9, x1, w17, sxtw
        asr             w17, w8, #9
        add             w8, w8, w5
        add             x10, x1, w17, sxtw
        asr             w17, w8, #9
        add             x11, x1, w17, sxtw
        mov             w17, w3
        pdpc_v8_4col_4rows 3, 1
        ret
endfunc

function ff_vvc_pred_pdpc_v_16_neon, export=1
        lsl             x4, x4, #1              // byte stride
        movrel          x7, pdpc_v_shifts
        ldr             q2, [x7, w6, uxtw #4]   // shift vector for cols 0..7
        mov             v0.8b, v2.8b            // cols 0..3 shifts
        mov             w8, #3
        lsl             w8, w8, w6
        cmp             w2, w8
        csel            w2, w2, w8, lt          // count in {3, 4, 6, 8, 12}
        add             w8, w5, #256

        cmp             w2, #4
        b.lt            L(pv16_c3)
        b.eq            L(pv16_c4)

        // count in {6, 8, 12}: Pass 1 = cols 0..3
        mov             x7, x0
        pdpc_v_setup_ptrs4 x1, w8, w5, 1
        mov             w17, w3
        pdpc_v16_4col_4rows 4, 0

        // Pass 2: cols 4..5 (count==6) or cols 4..7 (count==8,12)
        ext             v0.16b, v2.16b, v2.16b, #8
        add             x0, x7, #8
        cmp             w2, #6
        b.eq            L(pv16_c6_p2)

        pdpc_v_setup_ptrs4 x1, w8, w5, 1
        mov             w17, w3
        pdpc_v16_4col_4rows 4, 0

        cmp             w2, #12
        b.ne            9f
        // Pass 3: cols 8..11
        movrel          x0, pdpc_v_shifts
        ldr             d0, [x0, #48]
        add             x0, x7, #16
        pdpc_v_setup_ptrs4 x1, w8, w5, 1
        mov             w17, w3
        pdpc_v16_4col_4rows 4, 0
9:
        ret

L(pv16_c6_p2):
        movrel          x13, pdpc_mask2
        ldr             d1, [x13]
        asr             w17, w8, #9
        add             w8, w8, w5
        add             x9, x1, w17, sxtw #1
        asr             w17, w8, #9
        add             x10, x1, w17, sxtw #1
        mov             w17, w3
        pdpc_v16_4col_4rows 2, 1
        ret

L(pv16_c4):
        pdpc_v_setup_ptrs4 x1, w8, w5, 1
        mov             w17, w3
        pdpc_v16_4col_4rows 4, 0
        ret

L(pv16_c3):
        movrel          x13, pdpc_mask3
        ldr             d1, [x13]
        asr             w17, w8, #9
        add             w8, w8, w5
        add             x9, x1, w17, sxtw #1
        asr             w17, w8, #9
        add             w8, w8, w5
        add             x10, x1, w17, sxtw #1
        asr             w17, w8, #9
        add             x11, x1, w17, sxtw #1
        mov             w17, w3
        pdpc_v16_4col_4rows 3, 1
        ret
endfunc
