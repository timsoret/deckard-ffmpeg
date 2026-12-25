/* -*-arm64-*-
 * vim: syntax=arm64asm
 *
 * AArch64 NEON optimised 10-bit HEVC motion compensation functions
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

#define HEVC_MAX_PB_SIZE 64
#define MAX_PB_STRIDE    (HEVC_MAX_PB_SIZE * 2)

const hevc_qpel10_filters, align=4
        .byte            0,  0,   0,  0,  0,   0,  0,  0
        .byte           -1,  4, -10, 58, 17,  -5,  1,  0
        .byte           -1,  4, -11, 40, 40, -11,  4, -1
        .byte            0,  1,  -5, 17, 58, -10,  4, -1
endconst

// Full 4-tap epel coefficients (for HV vertical pass on 16-bit H intermediates)
const hevc_epel10_filters, align=4
        .byte            0,  0,  0,  0
        .byte           -2, 58, 10, -2
        .byte           -4, 54, 16, -2
        .byte           -6, 46, 28, -4
        .byte           -4, 36, 36, -4
        .byte           -4, 28, 46, -6
        .byte           -2, 16, 54, -4
        .byte           -2, 10, 58, -2
endconst

// Halved 4-tap epel coefficients (all HEVC epel taps are even!).
// With s' = src - 512 in [-512, 511], sum(f_half * s') lies in [-21504, +21504]
// (strictly within int16_t!), and shadd(sum_half, 16384) == sum(f * src) >> 2.
const hevc_epel10_filters_half, align=4
        .byte            0,  0,  0,  0
        .byte           -1, 29,  5, -1
        .byte           -2, 27,  8, -1
        .byte           -3, 23, 14, -2
        .byte           -2, 18, 18, -2
        .byte           -2, 14, 23, -3
        .byte           -1,  8, 27, -2
        .byte           -1,  5, 29, -1
endconst

/* ============================================================================
 * Mode Prologs — normalize arguments to:
 *   x0  = dst
 *   x1  = dststride (128 for put)
 *   x2  = src
 *   x3  = srcstride
 *   x4  = src2 (bi / bi_w only, stride x11 = 128)
 *   w5  = height
 *   x14 = mx, x15 = my
 *   w16 = width (preserved from trampoline)
 *   v2..v6 = mode constants
 * ============================================================================ */

.macro mc10_prolog mode
.ifc \mode, put
        mov             x14, x4
        mov             x15, x5
        mov             w5, w3
        mov             x3, x2
        mov             x2, x1
        mov             x1, #MAX_PB_STRIDE
.endif
.ifc \mode, uni
        mov             x14, x5
        mov             x15, x6
        mov             w5, w4
        movi            v5.8h, #0
        mvni            v6.8h, #0xfc, lsl #8
.endif
.ifc \mode, bi
        mov             x14, x6
        mov             x15, x7
        mov             x11, #MAX_PB_STRIDE
        movi            v5.8h, #0
        mvni            v6.8h, #0xfc, lsl #8
.endif
.ifc \mode, uni_w
        ldr             x14, [sp, #0]
        ldr             x15, [sp, #8]
        mov             v2.s[0], w6                 // wx (int32)
        mov             v2.h[2], w6                 // wx (int16)
        lsl             w12, w7, #2                 // ox << 2
        dup             v3.4s, w12
        add             w13, w5, #4                 // shift = denom + 4
        neg             w13, w13
        dup             v4.4s, w13
        movi            v5.8h, #0
        mvni            v6.8h, #0xfc, lsl #8
        mov             w5, w4                      // height
.endif
.ifc \mode, bi_w
        ldr             w12, [sp, #0]               // wx1
#if defined(__APPLE__)
        ldr             w13, [sp, #4]               // ox
        ldr             x14, [sp, #8]               // mx
        ldr             x15, [sp, #16]              // my
#else
        ldr             w13, [sp, #8]               // ox
        ldr             x14, [sp, #16]              // mx
        ldr             x15, [sp, #24]              // my
#endif
        mov             v2.s[0], w12                // wx1 (int32)
        mov             v2.h[2], w7                 // wx0 (int16)
        mov             v2.h[3], w12                // wx1 (int16)
        add             w6, w6, #4                  // log2Wd = denom + 4
        lsl             w13, w13, #2                // ox * 4
        add             w13, w13, #1                // ox * 4 + 1
        lsl             w13, w13, w6                // (ox * 4 + 1) << log2Wd
        dup             v3.4s, w13
        add             w6, w6, #1                  // log2Wd + 1
        neg             w6, w6
        dup             v4.4s, w6
        movi            v5.8h, #0
        mvni            v6.8h, #0xfc, lsl #8
        mov             x11, #MAX_PB_STRIDE
.endif
.endm

/* ============================================================================
 * Filter coefficient loaders
 * ============================================================================ */

.macro load_qpel_f dst_v, m_reg, tmp_x
        movrel          \tmp_x, hevc_qpel10_filters
        add             \tmp_x, \tmp_x, \m_reg, lsl #3
        ldr             d\dst_v, [\tmp_x]
        sxtl            v\dst_v\().8h, v\dst_v\().8b
.endm

.macro load_epel_f dst_v, m_reg, tmp_x
        movrel          \tmp_x, hevc_epel10_filters
        add             \tmp_x, \tmp_x, \m_reg, lsl #2
        ldr             s\dst_v, [\tmp_x]
        sxtl            v\dst_v\().8h, v\dst_v\().8b
.endm

.macro load_epel_f_half dst_v, m_reg, tmp_x
        movrel          \tmp_x, hevc_epel10_filters_half
        add             \tmp_x, \tmp_x, \m_reg, lsl #2
        ldr             s\dst_v, [\tmp_x]
        sxtl            v\dst_v\().8h, v\dst_v\().8b
.endm

/* ============================================================================
 * Epilogue Macros for 16-bit unbiased intermediate val in \v ([-6138..22506])
 * Used by 1D EPEL (where shadd(sum_half, 16384) produces exact 16-bit val!)
 * and 1D QPEL (where shrn #2 + 8192 produces exact 16-bit val!).
 * ============================================================================ */

.macro epilogue_val16_8 mode, v, dst_ptr, dst_inc, src2_ptr, src2_inc
.ifc \mode, uni
        srshr           \v\().8h, \v\().8h, #4
        smax            \v\().8h, \v\().8h, v5.8h
        smin            \v\().8h, \v\().8h, v6.8h
.endif
.ifc \mode, bi
        ld1             {v24.8h}, [\src2_ptr], \src2_inc
        saddl           v30.4s, \v\().4h, v24.4h
        saddl2          v31.4s, \v\().8h, v24.8h
        rshrn           \v\().4h, v30.4s, #5
        rshrn2          \v\().8h, v31.4s, #5
        smax            \v\().8h, \v\().8h, v5.8h
        smin            \v\().8h, \v\().8h, v6.8h
.endif
.ifc \mode, uni_w
        smull           v30.4s, \v\().4h, v2.h[2]
        smull2          v31.4s, \v\().8h, v2.h[2]
        srshl           v30.4s, v30.4s, v4.4s
        srshl           v31.4s, v31.4s, v4.4s
        add             v30.4s, v30.4s, v3.4s
        add             v31.4s, v31.4s, v3.4s
        sqxtn           \v\().4h, v30.4s
        sqxtn2          \v\().8h, v31.4s
        smax            \v\().8h, \v\().8h, v5.8h
        smin            \v\().8h, \v\().8h, v6.8h
.endif
.ifc \mode, bi_w
        ld1             {v24.8h}, [\src2_ptr], \src2_inc
        mov             v30.16b, v3.16b
        mov             v31.16b, v3.16b
        smlal           v30.4s, \v\().4h, v2.h[3]
        smlal2          v31.4s, \v\().8h, v2.h[3]
        smlal           v30.4s, v24.4h, v2.h[2]
        smlal2          v31.4s, v24.8h, v2.h[2]
        sshl            v30.4s, v30.4s, v4.4s
        sshl            v31.4s, v31.4s, v4.4s
        sqxtn           \v\().4h, v30.4s
        sqxtn2          \v\().8h, v31.4s
        smax            \v\().8h, \v\().8h, v5.8h
        smin            \v\().8h, \v\().8h, v6.8h
.endif
        st1             {\v\().8h}, [\dst_ptr], \dst_inc
.endm

.macro epilogue_val16_6 mode, v, dst_ptr, dst_inc, src2_ptr, src2_inc
.ifc \mode, uni
        srshr           \v\().8h, \v\().8h, #4
        smax            \v\().8h, \v\().8h, v5.8h
        smin            \v\().8h, \v\().8h, v6.8h
.endif
.ifc \mode, bi
        ld1             {v24.8h}, [\src2_ptr], \src2_inc
        saddl           v30.4s, \v\().4h, v24.4h
        saddl2          v31.4s, \v\().8h, v24.8h
        rshrn           \v\().4h, v30.4s, #5
        rshrn2          \v\().8h, v31.4s, #5
        smax            \v\().8h, \v\().8h, v5.8h
        smin            \v\().8h, \v\().8h, v6.8h
.endif
.ifc \mode, uni_w
        smull           v30.4s, \v\().4h, v2.h[2]
        smull2          v31.4s, \v\().8h, v2.h[2]
        srshl           v30.4s, v30.4s, v4.4s
        srshl           v31.4s, v31.4s, v4.4s
        add             v30.4s, v30.4s, v3.4s
        add             v31.4s, v31.4s, v3.4s
        sqxtn           \v\().4h, v30.4s
        sqxtn2          \v\().8h, v31.4s
        smax            \v\().8h, \v\().8h, v5.8h
        smin            \v\().8h, \v\().8h, v6.8h
.endif
.ifc \mode, bi_w
        ld1             {v24.8h}, [\src2_ptr], \src2_inc
        mov             v30.16b, v3.16b
        mov             v31.16b, v3.16b
        smlal           v30.4s, \v\().4h, v2.h[3]
        smlal2          v31.4s, \v\().8h, v2.h[3]
        smlal           v30.4s, v24.4h, v2.h[2]
        smlal2          v31.4s, v24.8h, v2.h[2]
        sshl            v30.4s, v30.4s, v4.4s
        sshl            v31.4s, v31.4s, v4.4s
        sqxtn           \v\().4h, v30.4s
        sqxtn2          \v\().8h, v31.4s
        smax            \v\().8h, \v\().8h, v5.8h
        smin            \v\().8h, \v\().8h, v6.8h
.endif
        ext             v30.16b, \v\().16b, \v\().16b, #8
        str             d28, [\dst_ptr]
        str             s30, [\dst_ptr, #8]
        add             \dst_ptr, \dst_ptr, \dst_inc
.endm

.macro epilogue_val16_4 mode, v, dst_ptr, dst_inc, src2_ptr, src2_inc
.ifc \mode, uni
        srshr           \v\().4h, \v\().4h, #4
        smax            \v\().4h, \v\().4h, v5.4h
        smin            \v\().4h, \v\().4h, v6.4h
.endif
.ifc \mode, bi
        ld1             {v24.4h}, [\src2_ptr], \src2_inc
        saddl           v30.4s, \v\().4h, v24.4h
        rshrn           \v\().4h, v30.4s, #5
        smax            \v\().4h, \v\().4h, v5.4h
        smin            \v\().4h, \v\().4h, v6.4h
.endif
.ifc \mode, uni_w
        smull           v30.4s, \v\().4h, v2.h[2]
        srshl           v30.4s, v30.4s, v4.4s
        add             v30.4s, v30.4s, v3.4s
        sqxtn           \v\().4h, v30.4s
        smax            \v\().4h, \v\().4h, v5.4h
        smin            \v\().4h, \v\().4h, v6.4h
.endif
.ifc \mode, bi_w
        ld1             {v24.4h}, [\src2_ptr], \src2_inc
        mov             v30.16b, v3.16b
        smlal           v30.4s, \v\().4h, v2.h[3]
        smlal           v30.4s, v24.4h, v2.h[2]
        sshl            v30.4s, v30.4s, v4.4s
        sqxtn           \v\().4h, v30.4s
        smax            \v\().4h, \v\().4h, v5.4h
        smin            \v\().4h, \v\().4h, v6.4h
.endif
        st1             {\v\().4h}, [\dst_ptr], \dst_inc
.endm

/* ============================================================================
 * Epilogue Macros for biased 32-bit HV vertical sum in v28.4s, v29.4s
 *   v28, v29 hold raw_v - 524288 (since H intermediates are shifted by -8192).
 *   For put:   (raw_v' >> 6) + 8192 (16-bit wrap matches C int16_t cast)
 *   For uni:   ((raw_v' + 512) >> 10) + 512 -> clip [0..1023]
 *   For bi/w:  (raw_v' >> 6) + 8192 in 32-bit -> blend/weight -> clip [0..1023]
 * ============================================================================ */

.macro epilogue_hv_8 mode, dst_ptr, dst_inc, src2_ptr, src2_inc
.ifc \mode, put
        movi            v30.8h, #0x20, lsl #8       // 8192
        shrn            v28.4h, v28.4s, #6
        shrn2           v28.8h, v29.4s, #6
        add             v28.8h, v28.8h, v30.8h
.endif
.ifc \mode, uni
        rshrn           v28.4h, v28.4s, #10
        rshrn2          v28.8h, v29.4s, #10
        add             v28.8h, v28.8h, v7.8h       // +512
        smax            v28.8h, v28.8h, v5.8h
        smin            v28.8h, v28.8h, v6.8h
.endif
.ifc \mode, bi
        ld1             {v24.8h}, [\src2_ptr], \src2_inc
        movi            v30.4s, #0x20, lsl #8       // 8192
        sshr            v28.4s, v28.4s, #6
        sshr            v29.4s, v29.4s, #6
        add             v28.4s, v28.4s, v30.4s
        add             v29.4s, v29.4s, v30.4s
        saddw           v28.4s, v28.4s, v24.4h
        saddw2          v29.4s, v29.4s, v24.8h
        rshrn           v28.4h, v28.4s, #5
        rshrn2          v28.8h, v29.4s, #5
        smax            v28.8h, v28.8h, v5.8h
        smin            v28.8h, v28.8h, v6.8h
.endif
.ifc \mode, uni_w
        movi            v30.4s, #0x20, lsl #8       // 8192
        sshr            v28.4s, v28.4s, #6
        sshr            v29.4s, v29.4s, #6
        add             v28.4s, v28.4s, v30.4s
        add             v29.4s, v29.4s, v30.4s
        mul             v28.4s, v28.4s, v2.s[0]
        mul             v29.4s, v29.4s, v2.s[0]
        srshl           v28.4s, v28.4s, v4.4s
        srshl           v29.4s, v29.4s, v4.4s
        add             v28.4s, v28.4s, v3.4s
        add             v29.4s, v29.4s, v3.4s
        sqxtn           v28.4h, v28.4s
        sqxtn2          v28.8h, v29.4s
        smax            v28.8h, v28.8h, v5.8h
        smin            v28.8h, v28.8h, v6.8h
.endif
.ifc \mode, bi_w
        ld1             {v24.8h}, [\src2_ptr], \src2_inc
        movi            v30.4s, #0x20, lsl #8       // 8192
        sshr            v28.4s, v28.4s, #6
        sshr            v29.4s, v29.4s, #6
        add             v28.4s, v28.4s, v30.4s
        add             v29.4s, v29.4s, v30.4s
        mov             v30.16b, v3.16b
        mov             v31.16b, v3.16b
        mla             v30.4s, v28.4s, v2.s[0]
        mla             v31.4s, v29.4s, v2.s[0]
        smlal           v30.4s, v24.4h, v2.h[2]
        smlal2          v31.4s, v24.8h, v2.h[2]
        sshl            v30.4s, v30.4s, v4.4s
        sshl            v31.4s, v31.4s, v4.4s
        sqxtn           v28.4h, v30.4s
        sqxtn2          v28.8h, v31.4s
        smax            v28.8h, v28.8h, v5.8h
        smin            v28.8h, v28.8h, v6.8h
.endif
        st1             {v28.8h}, [\dst_ptr], \dst_inc
.endm

.macro epilogue_hv_6 mode, dst_ptr, dst_inc, src2_ptr, src2_inc
.ifc \mode, put
        movi            v30.8h, #0x20, lsl #8
        shrn            v28.4h, v28.4s, #6
        shrn2           v28.8h, v29.4s, #6
        add             v28.8h, v28.8h, v30.8h
.endif
.ifc \mode, uni
        rshrn           v28.4h, v28.4s, #10
        rshrn2          v28.8h, v29.4s, #10
        add             v28.8h, v28.8h, v7.8h
        smax            v28.8h, v28.8h, v5.8h
        smin            v28.8h, v28.8h, v6.8h
.endif
.ifc \mode, bi
        ld1             {v24.8h}, [\src2_ptr], \src2_inc
        movi            v30.4s, #0x20, lsl #8
        sshr            v28.4s, v28.4s, #6
        sshr            v29.4s, v29.4s, #6
        add             v28.4s, v28.4s, v30.4s
        add             v29.4s, v29.4s, v30.4s
        saddw           v28.4s, v28.4s, v24.4h
        saddw2          v29.4s, v29.4s, v24.8h
        rshrn           v28.4h, v28.4s, #5
        rshrn2          v28.8h, v29.4s, #5
        smax            v28.8h, v28.8h, v5.8h
        smin            v28.8h, v28.8h, v6.8h
.endif
.ifc \mode, uni_w
        movi            v30.4s, #0x20, lsl #8
        sshr            v28.4s, v28.4s, #6
        sshr            v29.4s, v29.4s, #6
        add             v28.4s, v28.4s, v30.4s
        add             v29.4s, v29.4s, v30.4s
        mul             v28.4s, v28.4s, v2.s[0]
        mul             v29.4s, v29.4s, v2.s[0]
        srshl           v28.4s, v28.4s, v4.4s
        srshl           v29.4s, v29.4s, v4.4s
        add             v28.4s, v28.4s, v3.4s
        add             v29.4s, v29.4s, v3.4s
        sqxtn           v28.4h, v28.4s
        sqxtn2          v28.8h, v29.4s
        smax            v28.8h, v28.8h, v5.8h
        smin            v28.8h, v28.8h, v6.8h
.endif
.ifc \mode, bi_w
        ld1             {v24.8h}, [\src2_ptr], \src2_inc
        movi            v30.4s, #0x20, lsl #8
        sshr            v28.4s, v28.4s, #6
        sshr            v29.4s, v29.4s, #6
        add             v28.4s, v28.4s, v30.4s
        add             v29.4s, v29.4s, v30.4s
        mov             v30.16b, v3.16b
        mov             v31.16b, v3.16b
        mla             v30.4s, v28.4s, v2.s[0]
        mla             v31.4s, v29.4s, v2.s[0]
        smlal           v30.4s, v24.4h, v2.h[2]
        smlal2          v31.4s, v24.8h, v2.h[2]
        sshl            v30.4s, v30.4s, v4.4s
        sshl            v31.4s, v31.4s, v4.4s
        sqxtn           v28.4h, v30.4s
        sqxtn2          v28.8h, v31.4s
        smax            v28.8h, v28.8h, v5.8h
        smin            v28.8h, v28.8h, v6.8h
.endif
        ext             v29.16b, v28.16b, v28.16b, #8
        str             d28, [\dst_ptr]
        str             s29, [\dst_ptr, #8]
        add             \dst_ptr, \dst_ptr, \dst_inc
.endm

.macro epilogue_hv_4 mode, dst_ptr, dst_inc, src2_ptr, src2_inc
.ifc \mode, put
        movi            v30.4h, #0x20, lsl #8
        shrn            v28.4h, v28.4s, #6
        add             v28.4h, v28.4h, v30.4h
.endif
.ifc \mode, uni
        rshrn           v28.4h, v28.4s, #10
        add             v28.4h, v28.4h, v7.4h
        smax            v28.4h, v28.4h, v5.4h
        smin            v28.4h, v28.4h, v6.4h
.endif
.ifc \mode, bi
        ld1             {v24.4h}, [\src2_ptr], \src2_inc
        movi            v30.4s, #0x20, lsl #8
        sshr            v28.4s, v28.4s, #6
        add             v28.4s, v28.4s, v30.4s
        saddw           v28.4s, v28.4s, v24.4h
        rshrn           v28.4h, v28.4s, #5
        smax            v28.4h, v28.4h, v5.4h
        smin            v28.4h, v28.4h, v6.4h
.endif
.ifc \mode, uni_w
        movi            v30.4s, #0x20, lsl #8
        sshr            v28.4s, v28.4s, #6
        add             v28.4s, v28.4s, v30.4s
        mul             v28.4s, v28.4s, v2.s[0]
        srshl           v28.4s, v28.4s, v4.4s
        add             v28.4s, v28.4s, v3.4s
        sqxtn           v28.4h, v28.4s
        smax            v28.4h, v28.4h, v5.4h
        smin            v28.4h, v28.4h, v6.4h
.endif
.ifc \mode, bi_w
        ld1             {v24.4h}, [\src2_ptr], \src2_inc
        movi            v30.4s, #0x20, lsl #8
        sshr            v28.4s, v28.4s, #6
        add             v28.4s, v28.4s, v30.4s
        mov             v30.16b, v3.16b
        mla             v30.4s, v28.4s, v2.s[0]
        smlal           v30.4s, v24.4h, v2.h[2]
        sshl            v30.4s, v30.4s, v4.4s
        sqxtn           v28.4h, v30.4s
        smax            v28.4h, v28.4h, v5.4h
        smin            v28.4h, v28.4h, v6.4h
.endif
        st1             {v28.4h}, [\dst_ptr], \dst_inc
.endm

/* ============================================================================
 * 16-bit Core Filter Macros (on src' = src - 512 in [-512, 511])
 * ============================================================================ */

// 8-tap 16-bit 3-accumulator filter on 8 biased pixels (r0..r7 in [-512, 511]).
// Partition: A = {0,1,2,5} (|A|<=13824), B = {3,6} (|B|<=30208), C = {4,7} (|C|<=30208).
// Outputs biased 16-bit (val - 8192) in \dst_r.8h (or unbiased val if add_bias=1).
// Clobbers v28, v29, v30, v31.
.macro qpel16_8px dst_r, f, r0, r1, r2, r3, r4, r5, r6, r7, add_bias=1
        mul             v28.8h, \r0\().8h, \f\().h[0]
        mul             v29.8h, \r3\().8h, \f\().h[3]
        mul             v30.8h, \r4\().8h, \f\().h[4]
        mla             v28.8h, \r1\().8h, \f\().h[1]
        mla             v29.8h, \r6\().8h, \f\().h[6]
        mla             v30.8h, \r7\().8h, \f\().h[7]
        mla             v28.8h, \r2\().8h, \f\().h[2]
        mla             v28.8h, \r5\().8h, \f\().h[5]
        saddl           v31.4s, v28.4h, v29.4h
        saddl2          v29.4s, v28.8h, v29.8h
        saddw           v31.4s, v31.4s, v30.4h
        saddw2          v29.4s, v29.4s, v30.8h
        shrn            \dst_r\().4h, v31.4s, #2
        shrn2           \dst_r\().8h, v29.4s, #2
.if \add_bias
        movi            v30.8h, #0x20, lsl #8       // +8192
        add             \dst_r\().8h, \dst_r\().8h, v30.8h
.endif
.endm

// 8-tap 16-bit 3-accumulator filter on 4 biased pixels (low 4h of r0..r7).
// Outputs biased (val - 8192) or unbiased val in \dst_r.4h. Clobbers v28, v29, v30, v31.
.macro qpel16_4px dst_r, f, r0, r1, r2, r3, r4, r5, r6, r7, add_bias=1
        mul             v28.4h, \r0\().4h, \f\().h[0]
        mul             v29.4h, \r3\().4h, \f\().h[3]
        mul             v30.4h, \r4\().4h, \f\().h[4]
        mla             v28.4h, \r1\().4h, \f\().h[1]
        mla             v29.4h, \r6\().4h, \f\().h[6]
        mla             v30.4h, \r7\().4h, \f\().h[7]
        mla             v28.4h, \r2\().4h, \f\().h[2]
        mla             v28.4h, \r5\().4h, \f\().h[5]
        saddl           v31.4s, v28.4h, v29.4h
        saddw           v31.4s, v31.4s, v30.4h
        shrn            \dst_r\().4h, v31.4s, #2
.if \add_bias
        movi            v30.4h, #0x20, lsl #8
        add             \dst_r\().4h, \dst_r\().4h, v30.4h
.endif
.endm

// 8-tap 16-bit H filter on 8 biased pixels in v24 (p[-3..4]-512), v25 (p[5..12]-512).
// Outputs biased or unbiased 16-bit val in \dst_r.8h. Clobbers v26..v31.
.macro qpel16_h_core8 dst_r, add_bias=1
        ext             v26.16b, v24.16b, v25.16b, #6   // tap 3
        ext             v27.16b, v24.16b, v25.16b, #8   // tap 4
        mul             v28.8h,  v24.8h,  v0.h[0]       // A = f0*t0
        mul             v29.8h,  v26.8h,  v0.h[3]       // B = f3*t3
        mul             v30.8h,  v27.8h,  v0.h[4]       // C = f4*t4
        ext             v26.16b, v24.16b, v25.16b, #2   // tap 1
        ext             v27.16b, v24.16b, v25.16b, #12  // tap 6
        mla             v28.8h,  v26.8h,  v0.h[1]       // A += f1*t1
        mla             v29.8h,  v27.8h,  v0.h[6]       // B += f6*t6
        ext             v26.16b, v24.16b, v25.16b, #4   // tap 2
        ext             v27.16b, v24.16b, v25.16b, #14  // tap 7
        mla             v28.8h,  v26.8h,  v0.h[2]       // A += f2*t2
        mla             v30.8h,  v27.8h,  v0.h[7]       // C += f7*t7
        ext             v26.16b, v24.16b, v25.16b, #10  // tap 5
        mla             v28.8h,  v26.8h,  v0.h[5]       // A += f5*t5
        saddl           v31.4s,  v28.4h,  v29.4h
        saddl2          v29.4s,  v28.8h,  v29.8h
        saddw           v31.4s,  v31.4s,  v30.4h
        saddw2          v29.4s,  v29.4s,  v30.8h
        shrn            \dst_r\().4h, v31.4s, #2
        shrn2           \dst_r\().8h, v29.4s, #2
.if \add_bias
        movi            v30.8h, #0x20, lsl #8
        add             \dst_r\().8h, \dst_r\().8h, v30.8h
.endif
.endm

// 8-tap 16-bit H filter on 4 biased pixels in v24, v25. Clobbers v26..v31.
.macro qpel16_h_core4 dst_r, add_bias=1
        ext             v26.16b, v24.16b, v25.16b, #6
        ext             v27.16b, v24.16b, v25.16b, #8
        mul             v28.4h,  v24.4h,  v0.h[0]
        mul             v29.4h,  v26.4h,  v0.h[3]
        mul             v30.4h,  v27.4h,  v0.h[4]
        ext             v26.16b, v24.16b, v25.16b, #2
        ext             v27.16b, v24.16b, v25.16b, #12
        mla             v28.4h,  v26.4h,  v0.h[1]
        mla             v29.4h,  v27.4h,  v0.h[6]
        ext             v26.16b, v24.16b, v25.16b, #4
        ext             v27.16b, v24.16b, v25.16b, #14
        mla             v28.4h,  v26.4h,  v0.h[2]
        mla             v30.4h,  v27.4h,  v0.h[7]
        ext             v26.16b, v24.16b, v25.16b, #10
        mla             v28.4h,  v26.4h,  v0.h[5]
        saddl           v31.4s,  v28.4h,  v29.4h
        saddw           v31.4s,  v31.4s,  v30.4h
        shrn            \dst_r\().4h, v31.4s, #2
.if \add_bias
        movi            v30.4h, #0x20, lsl #8
        add             \dst_r\().4h, \dst_r\().4h, v30.4h
.endif
.endm

// 4-tap 16-bit halved-coeff filter on 8 biased pixels (r0..r3 in [-512, 511]).
// With f_half = f/2, sum_half in [-21504, +21504].
// If add_bias=1: shadd(sum_half, 16384) == exact val.
// If add_bias=0: sshr #1 == exact val - 8192 (for HV pass 1).
// Clobbers v29, v30.
.macro epel16_8px dst_r, f, r0, r1, r2, r3, add_bias=1
        mul             \dst_r\().8h, \r0\().8h, \f\().h[0]
        mul             v29.8h,       \r1\().8h, \f\().h[1]
        mla             \dst_r\().8h, \r2\().8h, \f\().h[2]
        mla             v29.8h,       \r3\().8h, \f\().h[3]
        add             \dst_r\().8h, \dst_r\().8h, v29.8h
.if \add_bias
        movi            v30.8h, #0x40, lsl #8       // 16384
        shadd           \dst_r\().8h, \dst_r\().8h, v30.8h
.else
        sshr            \dst_r\().8h, \dst_r\().8h, #1
.endif
.endm

// 4-tap 16-bit halved-coeff filter on 4 biased pixels. Clobbers v29, v30.
.macro epel16_4px dst_r, f, r0, r1, r2, r3, add_bias=1
        mul             \dst_r\().4h, \r0\().4h, \f\().h[0]
        mul             v29.4h,       \r1\().4h, \f\().h[1]
        mla             \dst_r\().4h, \r2\().4h, \f\().h[2]
        mla             v29.4h,       \r3\().4h, \f\().h[3]
        add             \dst_r\().4h, \dst_r\().4h, v29.4h
.if \add_bias
        movi            v30.4h, #0x40, lsl #8
        shadd           \dst_r\().4h, \dst_r\().4h, v30.4h
.else
        sshr            \dst_r\().4h, \dst_r\().4h, #1
.endif
.endm

// 4-tap 16-bit halved-coeff H filter on 8 biased pixels in v24, v25.
// Uses v0 = f_half. Clobbers v26, v27, v29, v30.
.macro epel16_h_core8 dst_r, add_bias=1
        ext             v26.16b, v24.16b, v25.16b, #2
        ext             v27.16b, v24.16b, v25.16b, #4
        mul             \dst_r\().8h, v24.8h, v0.h[0]
        mul             v29.8h,       v26.8h, v0.h[1]
        ext             v26.16b, v24.16b, v25.16b, #6
        mla             \dst_r\().8h, v27.8h, v0.h[2]
        mla             v29.8h,       v26.8h, v0.h[3]
        add             \dst_r\().8h, \dst_r\().8h, v29.8h
.if \add_bias
        movi            v30.8h, #0x40, lsl #8
        shadd           \dst_r\().8h, \dst_r\().8h, v30.8h
.else
        sshr            \dst_r\().8h, \dst_r\().8h, #1
.endif
.endm

// 4-tap 16-bit halved-coeff H filter on 4 biased pixels in v24.8b, v25.8b.
.macro epel16_h_core4 dst_r, add_bias=1
        ext             v26.8b, v24.8b, v25.8b, #2
        ext             v27.8b, v24.8b, v25.8b, #4
        mul             \dst_r\().4h, v24.4h, v0.h[0]
        mul             v29.4h,       v26.4h, v0.h[1]
        ext             v26.8b, v24.8b, v25.8b, #6
        mla             \dst_r\().4h, v27.4h, v0.h[2]
        mla             v29.4h,       v26.4h, v0.h[3]
        add             \dst_r\().4h, \dst_r\().4h, v29.4h
.if \add_bias
        movi            v30.4h, #0x40, lsl #8
        shadd           \dst_r\().4h, \dst_r\().4h, v30.4h
.else
        sshr            \dst_r\().4h, \dst_r\().4h, #1
.endif
.endm

// 32-bit V filters for 2D HV Pass 2 (on biased H intermediates in [-14330, +14314])
.macro filter8_8px f, r0, r1, r2, r3, r4, r5, r6, r7
        smull           v28.4s, \r0\().4h, \f\().h[0]
        smull2          v29.4s, \r0\().8h, \f\().h[0]
        smull           v30.4s, \r1\().4h, \f\().h[1]
        smull2          v31.4s, \r1\().8h, \f\().h[1]
        smlal           v28.4s, \r2\().4h, \f\().h[2]
        smlal2          v29.4s, \r2\().8h, \f\().h[2]
        smlal           v30.4s, \r3\().4h, \f\().h[3]
        smlal2          v31.4s, \r3\().8h, \f\().h[3]
        smlal           v28.4s, \r4\().4h, \f\().h[4]
        smlal2          v29.4s, \r4\().8h, \f\().h[4]
        smlal           v30.4s, \r5\().4h, \f\().h[5]
        smlal2          v31.4s, \r5\().8h, \f\().h[5]
        smlal           v28.4s, \r6\().4h, \f\().h[6]
        smlal2          v29.4s, \r6\().8h, \f\().h[6]
        smlal           v30.4s, \r7\().4h, \f\().h[7]
        smlal2          v31.4s, \r7\().8h, \f\().h[7]
        add             v28.4s, v28.4s, v30.4s
        add             v29.4s, v29.4s, v31.4s
.endm

.macro filter8_4px f, r0, r1, r2, r3, r4, r5, r6, r7
        smull           v28.4s, \r0\().4h, \f\().h[0]
        smull           v30.4s, \r1\().4h, \f\().h[1]
        smlal           v28.4s, \r2\().4h, \f\().h[2]
        smlal           v30.4s, \r3\().4h, \f\().h[3]
        smlal           v28.4s, \r4\().4h, \f\().h[4]
        smlal           v30.4s, \r5\().4h, \f\().h[5]
        smlal           v28.4s, \r6\().4h, \f\().h[6]
        smlal           v30.4s, \r7\().4h, \f\().h[7]
        add             v28.4s, v28.4s, v30.4s
.endm

.macro filter4_8px f, r0, r1, r2, r3
        smull           v28.4s, \r0\().4h, \f\().h[0]
        smull2          v29.4s, \r0\().8h, \f\().h[0]
        smull           v30.4s, \r1\().4h, \f\().h[1]
        smull2          v31.4s, \r1\().8h, \f\().h[1]
        smlal           v28.4s, \r2\().4h, \f\().h[2]
        smlal2          v29.4s, \r2\().8h, \f\().h[2]
        smlal           v30.4s, \r3\().4h, \f\().h[3]
        smlal2          v31.4s, \r3\().8h, \f\().h[3]
        add             v28.4s, v28.4s, v30.4s
        add             v29.4s, v29.4s, v31.4s
.endm

.macro filter4_4px f, r0, r1, r2, r3
        smull           v28.4s, \r0\().4h, \f\().h[0]
        smull           v30.4s, \r1\().4h, \f\().h[1]
        smlal           v28.4s, \r2\().4h, \f\().h[2]
        smlal           v30.4s, \r3\().4h, \f\().h[3]
        add             v28.4s, v28.4s, v30.4s
.endm

/* ============================================================================
 * Width Trampoline Helpers
 * ============================================================================ */

.macro define_width_entry prefix, body_prefix, w
function ff_hevc_put_hevc_\prefix\()\w\()_10_neon, export=1
        mov             w16, #\w
        b               .L\body_prefix\()_x8
endfunc
.endm

.macro define_width_entries prefix, body_prefix
function ff_hevc_put_hevc_\prefix\()4_10_neon, export=1
        b               .L\body_prefix\()_w4
endfunc
function ff_hevc_put_hevc_\prefix\()6_10_neon, export=1
        b               .L\body_prefix\()_w6
endfunc
        define_width_entry \prefix, \body_prefix, 8
        define_width_entry \prefix, \body_prefix, 12
        define_width_entry \prefix, \body_prefix, 16
        define_width_entry \prefix, \body_prefix, 24
        define_width_entry \prefix, \body_prefix, 32
        define_width_entry \prefix, \body_prefix, 48
        define_width_entry \prefix, \body_prefix, 64
.endm

.macro define_width_entries_w8 prefix, body_prefix
function ff_hevc_put_hevc_\prefix\()4_10_neon, export=1
        b               .L\body_prefix\()_w4
endfunc
function ff_hevc_put_hevc_\prefix\()6_10_neon, export=1
        b               .L\body_prefix\()_w6
endfunc
function ff_hevc_put_hevc_\prefix\()8_10_neon, export=1
        b               .L\body_prefix\()_w8
endfunc
        define_width_entry \prefix, \body_prefix, 12
        define_width_entry \prefix, \body_prefix, 16
        define_width_entry \prefix, \body_prefix, 24
        define_width_entry \prefix, \body_prefix, 32
        define_width_entry \prefix, \body_prefix, 48
        define_width_entry \prefix, \body_prefix, 64
.endm

.macro load_row6_bias r
        ldr             d\r, [x2]
        ldr             s27, [x2, #8]
        add             x2, x2, x3
        ins             v\r\().s[2], v27.s[0]
        sub             v\r\().8h, v\r\().8h, v7.8h
.endm

/* ============================================================================
 * 1. PEL PIXELS (mx == 0, my == 0) — dedicated branchless fast paths!
 * ============================================================================ */

// put_hevc_pel_pixels: dst[x] = src[x] << 4
function ff_hevc_put_hevc_pel_pixels4_10_neon, export=1
        mov             x12, #MAX_PB_STRIDE
        subs            w3, w3, #2
        b.lt            2f
        add             x8, x1, x2
        add             x9, x0, x12
        lsl             x10, x2, #1
        lsl             x11, x12, #1
1:
        ldr             d16, [x1]
        ldr             d17, [x8]
        add             x1, x1, x10
        add             x8, x8, x10
        shl             v16.4h, v16.4h, #4
        shl             v17.4h, v17.4h, #4
        str             d16, [x0]
        str             d17, [x9]
        add             x0, x0, x11
        add             x9, x9, x11
        subs            w3, w3, #2
        b.ge            1b
2:
        adds            w3, w3, #2
        cbz             w3, 3f
        ldr             d16, [x1]
        shl             v16.4h, v16.4h, #4
        str             d16, [x0]
3:
        ret
endfunc

function ff_hevc_put_hevc_pel_pixels6_10_neon, export=1
        mov             x12, #MAX_PB_STRIDE
1:
        ldr             d16, [x1]
        ldr             s17, [x1, #8]
        add             x1, x1, x2
        ins             v16.s[2], v17.s[0]
        shl             v16.8h, v16.8h, #4
        ext             v17.16b, v16.16b, v16.16b, #8
        str             d16, [x0]
        str             s17, [x0, #8]
        add             x0, x0, x12
        subs            w3, w3, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_pel_pixels8_10_neon, export=1
        mov             x12, #MAX_PB_STRIDE
        subs            w3, w3, #2
        b.lt            2f
        add             x8, x1, x2
        add             x9, x0, x12
        lsl             x10, x2, #1
        lsl             x11, x12, #1
1:
        ldr             q16, [x1]
        ldr             q17, [x8]
        add             x1, x1, x10
        add             x8, x8, x10
        shl             v16.8h, v16.8h, #4
        shl             v17.8h, v17.8h, #4
        str             q16, [x0]
        str             q17, [x9]
        add             x0, x0, x11
        add             x9, x9, x11
        subs            w3, w3, #2
        b.ge            1b
2:
        adds            w3, w3, #2
        cbz             w3, 3f
        ldr             q16, [x1]
        shl             v16.8h, v16.8h, #4
        str             q16, [x0]
3:
        ret
endfunc

function ff_hevc_put_hevc_pel_pixels12_10_neon, export=1
        mov             x12, #MAX_PB_STRIDE
1:
        ldr             q16, [x1]
        ldr             d17, [x1, #16]
        add             x1, x1, x2
        shl             v16.8h, v16.8h, #4
        shl             v17.4h, v17.4h, #4
        str             q16, [x0]
        str             d17, [x0, #16]
        add             x0, x0, x12
        subs            w3, w3, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_pel_pixels16_10_neon, export=1
        mov             x12, #MAX_PB_STRIDE
        subs            w3, w3, #2
        b.lt            2f
        add             x8, x1, x2
        add             x9, x0, x12
        lsl             x10, x2, #1
        lsl             x11, x12, #1
1:
        ldp             q16, q17, [x1]
        ldp             q18, q19, [x8]
        add             x1, x1, x10
        add             x8, x8, x10
        shl             v16.8h, v16.8h, #4
        shl             v17.8h, v17.8h, #4
        shl             v18.8h, v18.8h, #4
        shl             v19.8h, v19.8h, #4
        stp             q16, q17, [x0]
        stp             q18, q19, [x9]
        add             x0, x0, x11
        add             x9, x9, x11
        subs            w3, w3, #2
        b.ge            1b
2:
        adds            w3, w3, #2
        cbz             w3, 3f
        ldp             q16, q17, [x1]
        shl             v16.8h, v16.8h, #4
        shl             v17.8h, v17.8h, #4
        stp             q16, q17, [x0]
3:
        ret
endfunc

function ff_hevc_put_hevc_pel_pixels24_10_neon, export=1
        mov             x12, #MAX_PB_STRIDE
1:
        ldp             q16, q17, [x1]
        ldr             q18, [x1, #32]
        add             x1, x1, x2
        shl             v16.8h, v16.8h, #4
        shl             v17.8h, v17.8h, #4
        shl             v18.8h, v18.8h, #4
        stp             q16, q17, [x0]
        str             q18, [x0, #32]
        add             x0, x0, x12
        subs            w3, w3, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_pel_pixels32_10_neon, export=1
        mov             x12, #MAX_PB_STRIDE
1:
        ldp             q16, q17, [x1]
        ldp             q18, q19, [x1, #32]
        add             x1, x1, x2
        shl             v16.8h, v16.8h, #4
        shl             v17.8h, v17.8h, #4
        shl             v18.8h, v18.8h, #4
        shl             v19.8h, v19.8h, #4
        stp             q16, q17, [x0]
        stp             q18, q19, [x0, #32]
        add             x0, x0, x12
        subs            w3, w3, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_pel_pixels48_10_neon, export=1
        mov             x12, #MAX_PB_STRIDE
1:
        ldp             q16, q17, [x1]
        ldp             q18, q19, [x1, #32]
        ldp             q20, q21, [x1, #64]
        add             x1, x1, x2
        shl             v16.8h, v16.8h, #4
        shl             v17.8h, v17.8h, #4
        shl             v18.8h, v18.8h, #4
        shl             v19.8h, v19.8h, #4
        shl             v20.8h, v20.8h, #4
        shl             v21.8h, v21.8h, #4
        stp             q16, q17, [x0]
        stp             q18, q19, [x0, #32]
        stp             q20, q21, [x0, #64]
        add             x0, x0, x12
        subs            w3, w3, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_pel_pixels64_10_neon, export=1
        mov             x12, #MAX_PB_STRIDE
1:
        ldp             q16, q17, [x1]
        ldp             q18, q19, [x1, #32]
        ldp             q20, q21, [x1, #64]
        ldp             q22, q23, [x1, #96]
        add             x1, x1, x2
        shl             v16.8h, v16.8h, #4
        shl             v17.8h, v17.8h, #4
        shl             v18.8h, v18.8h, #4
        shl             v19.8h, v19.8h, #4
        shl             v20.8h, v20.8h, #4
        shl             v21.8h, v21.8h, #4
        shl             v22.8h, v22.8h, #4
        shl             v23.8h, v23.8h, #4
        stp             q16, q17, [x0]
        stp             q18, q19, [x0, #32]
        stp             q20, q21, [x0, #64]
        stp             q22, q23, [x0, #96]
        add             x0, x0, x12
        subs            w3, w3, #1
        b.ne            1b
        ret
endfunc

// put_hevc_pel_uni_pixels: raw 16-bit copy, 4-Q-reg unrolled for large widths
function ff_hevc_put_hevc_pel_uni_pixels4_10_neon, export=1
        subs            w4, w4, #2
        b.lt            2f
        add             x8, x2, x3
        add             x9, x0, x1
        lsl             x10, x3, #1
        lsl             x11, x1, #1
1:
        ldr             d16, [x2]
        ldr             d17, [x8]
        add             x2, x2, x10
        add             x8, x8, x10
        str             d16, [x0]
        str             d17, [x9]
        add             x0, x0, x11
        add             x9, x9, x11
        subs            w4, w4, #2
        b.ge            1b
2:
        adds            w4, w4, #2
        cbz             w4, 3f
        ldr             d16, [x2]
        str             d16, [x0]
3:
        ret
endfunc

function ff_hevc_put_hevc_pel_uni_pixels6_10_neon, export=1
1:
        ldr             d16, [x2]
        ldr             s17, [x2, #8]
        add             x2, x2, x3
        str             d16, [x0]
        str             s17, [x0, #8]
        add             x0, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_pel_uni_pixels8_10_neon, export=1
        subs            w4, w4, #2
        b.lt            2f
        add             x8, x2, x3
        add             x9, x0, x1
        lsl             x10, x3, #1
        lsl             x11, x1, #1
1:
        ldr             q16, [x2]
        ldr             q17, [x8]
        add             x2, x2, x10
        add             x8, x8, x10
        str             q16, [x0]
        str             q17, [x9]
        add             x0, x0, x11
        add             x9, x9, x11
        subs            w4, w4, #2
        b.ge            1b
2:
        adds            w4, w4, #2
        cbz             w4, 3f
        ldr             q16, [x2]
        str             q16, [x0]
3:
        ret
endfunc

function ff_hevc_put_hevc_pel_uni_pixels12_10_neon, export=1
1:
        ldr             q16, [x2]
        ldr             d17, [x2, #16]
        add             x2, x2, x3
        str             q16, [x0]
        str             d17, [x0, #16]
        add             x0, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_pel_uni_pixels16_10_neon, export=1
        subs            w4, w4, #2
        b.lt            2f
        add             x8, x2, x3
        add             x9, x0, x1
        lsl             x10, x3, #1
        lsl             x11, x1, #1
1:
        ldp             q16, q17, [x2]
        ldp             q18, q19, [x8]
        add             x2, x2, x10
        add             x8, x8, x10
        stp             q16, q17, [x0]
        stp             q18, q19, [x9]
        add             x0, x0, x11
        add             x9, x9, x11
        subs            w4, w4, #2
        b.ge            1b
2:
        adds            w4, w4, #2
        cbz             w4, 3f
        ldp             q16, q17, [x2]
        stp             q16, q17, [x0]
3:
        ret
endfunc

function ff_hevc_put_hevc_pel_uni_pixels24_10_neon, export=1
1:
        ldp             q16, q17, [x2]
        ldr             q18, [x2, #32]
        add             x2, x2, x3
        stp             q16, q17, [x0]
        str             q18, [x0, #32]
        add             x0, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_pel_uni_pixels32_10_neon, export=1
1:
        ldp             q16, q17, [x2]
        ldp             q18, q19, [x2, #32]
        add             x2, x2, x3
        stp             q16, q17, [x0]
        stp             q18, q19, [x0, #32]
        add             x0, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_pel_uni_pixels48_10_neon, export=1
1:
        ldp             q16, q17, [x2]
        ldp             q18, q19, [x2, #32]
        ldp             q20, q21, [x2, #64]
        add             x2, x2, x3
        stp             q16, q17, [x0]
        stp             q18, q19, [x0, #32]
        stp             q20, q21, [x0, #64]
        add             x0, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_pel_uni_pixels64_10_neon, export=1
1:
        ldp             q16, q17, [x2]
        ldp             q18, q19, [x2, #32]
        ldp             q20, q21, [x2, #64]
        ldp             q22, q23, [x2, #96]
        add             x2, x2, x3
        stp             q16, q17, [x0]
        stp             q18, q19, [x0, #32]
        stp             q20, q21, [x0, #64]
        stp             q22, q23, [x0, #96]
        add             x0, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

// pel_{bi, uni_w, bi_w}_pixels: branchless w8 + 2x unrolled 16px loop!
.macro pel_blend_family mode, prefix
define_width_entries_w8 \prefix, pel_\mode

.Lpel_\mode\()_w4:
        mc10_prolog     \mode
1:
        ldr             d28, [x2]
        add             x2, x2, x3
        shl             v28.4h, v28.4h, #4
        epilogue_val16_4 \mode, v28, x0, x1, x4, x11
        subs            w5, w5, #1
        b.ne            1b
        ret

.Lpel_\mode\()_w6:
        mc10_prolog     \mode
1:
        ldr             d28, [x2]
        ldr             s29, [x2, #8]
        add             x2, x2, x3
        ins             v28.s[2], v29.s[0]
        shl             v28.8h, v28.8h, #4
        epilogue_val16_6 \mode, v28, x0, x1, x4, x11
        subs            w5, w5, #1
        b.ne            1b
        ret

.Lpel_\mode\()_w8:
        mc10_prolog     \mode
1:
        ldr             q28, [x2]
        add             x2, x2, x3
        shl             v28.8h, v28.8h, #4
        epilogue_val16_8 \mode, v28, x0, x1, x4, x11
        subs            w5, w5, #1
        b.ne            1b
        ret

.Lpel_\mode\()_x8:
        mc10_prolog     \mode
        lsl             w16, w16, #1                // width in bytes
        sub             x1, x1, x16
        sub             x3, x3, x16
        mov             x12, #MAX_PB_STRIDE
        sub             x12, x12, x16
1:
        mov             w8, w16
        cmp             w8, #32
        b.lt            3f
2:
        ldp             q28, q16, [x2], #32
        subs            w8, w8, #32
        shl             v28.8h, v28.8h, #4
        shl             v16.8h, v16.8h, #4
        epilogue_val16_8 \mode, v28, x0, #16, x4, #16
        epilogue_val16_8 \mode, v16, x0, #16, x4, #16
        cmp             w8, #32
        b.ge            2b
3:
        cmp             w8, #16
        b.lt            4f
        ldr             q28, [x2], #16
        sub             w8, w8, #16
        shl             v28.8h, v28.8h, #4
        epilogue_val16_8 \mode, v28, x0, #16, x4, #16
4:
        cbz             w8, 5f
        ldr             d28, [x2], #8
        shl             v28.4h, v28.4h, #4
        epilogue_val16_4 \mode, v28, x0, #8, x4, #8
5:
        subs            w5, w5, #1
        add             x0, x0, x1
        add             x2, x2, x3
.ifc \mode, bi
        add             x4, x4, x12
.endif
.ifc \mode, bi_w
        add             x4, x4, x12
.endif
        b.ne            1b
        ret
.endm

pel_blend_family bi,    pel_bi_pixels
pel_blend_family uni_w, pel_uni_w_pixels
pel_blend_family bi_w,  pel_bi_w_pixels

/* ============================================================================
 * 2. 8-TAP LUMA QPEL HORIZONTAL (16-bit 3-accum on biased src - 512!)
 * ============================================================================ */

.macro qpel_h_family mode, prefix
define_width_entries_w8 \prefix, qpel_h_\mode

.Lqpel_h_\mode\()_w4:
        mc10_prolog     \mode
        load_qpel_f     0, x14, x12
        movi            v7.8h, #0x02, lsl #8        // 512
        sub             x2, x2, #6
1:
        ldr             q24, [x2]
        ldr             d25, [x2, #14]
        add             x2, x2, x3
        ext             v25.8b, v25.8b, v25.8b, #2
        sub             v24.8h, v24.8h, v7.8h
        sub             v25.4h, v25.4h, v7.4h
        qpel16_h_core4  v28, 1
        epilogue_val16_4 \mode, v28, x0, x1, x4, x11
        subs            w5, w5, #1
        b.ne            1b
        ret

.Lqpel_h_\mode\()_w6:
        mc10_prolog     \mode
        load_qpel_f     0, x14, x12
        movi            v7.8h, #0x02, lsl #8
        sub             x2, x2, #6
1:
        ldr             q24, [x2]
        ldr             q25, [x2, #10]
        add             x2, x2, x3
        ext             v25.16b, v25.16b, v25.16b, #6
        sub             v24.8h, v24.8h, v7.8h
        sub             v25.8h, v25.8h, v7.8h
        qpel16_h_core8  v28, 1
        epilogue_val16_6 \mode, v28, x0, x1, x4, x11
        subs            w5, w5, #1
        b.ne            1b
        ret

.Lqpel_h_\mode\()_w8:
        mc10_prolog     \mode
        load_qpel_f     0, x14, x12
        movi            v7.8h, #0x02, lsl #8
        sub             x2, x2, #6
1:
        ldr             q24, [x2]
        ldr             q25, [x2, #14]
        add             x2, x2, x3
        ext             v25.16b, v25.16b, v25.16b, #2
        sub             v24.8h, v24.8h, v7.8h
        sub             v25.8h, v25.8h, v7.8h
        qpel16_h_core8  v28, 1
        epilogue_val16_8 \mode, v28, x0, x1, x4, x11
        subs            w5, w5, #1
        b.ne            1b
        ret

.Lqpel_h_\mode\()_x8:
        mc10_prolog     \mode
        load_qpel_f     0, x14, x12
        movi            v7.8h, #0x02, lsl #8
        sub             x2, x2, #6
        lsl             w17, w16, #1
        sub             x1, x1, x17
        mov             x12, #MAX_PB_STRIDE
        sub             x12, x12, x17
1:
        mov             x9, x2
        add             x2, x2, x3
        mov             w8, w16
        ldr             q24, [x9]
        sub             v24.8h, v24.8h, v7.8h
2:
        ldr             q25, [x9, #16]
        add             x9, x9, #16
        subs            w8, w8, #8
        sub             v25.8h, v25.8h, v7.8h
        qpel16_h_core8  v28, 1
        epilogue_val16_8 \mode, v28, x0, #16, x4, #16
        mov             v24.16b, v25.16b
        cmp             w8, #12
        b.ge            2b
        cmp             w8, #8
        b.ne            4f
        ldr             q25, [x9, #14]
        ext             v25.16b, v25.16b, v25.16b, #2
        sub             v25.8h, v25.8h, v7.8h
        qpel16_h_core8  v28, 1
        epilogue_val16_8 \mode, v28, x0, #16, x4, #16
        b               5f
4:
        ldr             d25, [x9, #14]
        ext             v25.8b, v25.8b, v25.8b, #2
        sub             v25.4h, v25.4h, v7.4h
        qpel16_h_core4  v28, 1
        epilogue_val16_4 \mode, v28, x0, #8, x4, #8
5:
        subs            w5, w5, #1
        add             x0, x0, x1
.ifc \mode, bi
        add             x4, x4, x12
.endif
.ifc \mode, bi_w
        add             x4, x4, x12
.endif
        b.ne            1b
        ret
.endm

qpel_h_family put,   qpel_h
qpel_h_family uni,   qpel_uni_h
qpel_h_family bi,    qpel_bi_h
qpel_h_family uni_w, qpel_uni_w_h
qpel_h_family bi_w,  qpel_bi_w_h

/* ============================================================================
 * 3. 8-TAP LUMA QPEL VERTICAL (16-bit 3-accum + 8-row ring buffer v16..v23!)
 * ============================================================================ */

.macro qpel_v_step8 mode, r_new, r0, r1, r2, r3, r4, r5, r6, r7
        ldr             q\r_new, [x2]
        add             x2, x2, x3
        sub             v\r_new\().8h, v\r_new\().8h, v7.8h
        qpel16_8px      v28, v1, v\r0, v\r1, v\r2, v\r3, v\r4, v\r5, v\r6, v\r7, 1
        epilogue_val16_8 \mode, v28, x0, x1, x4, x11
        subs            w5, w5, #1
.endm

.macro qpel_v_step6 mode, r_new, r0, r1, r2, r3, r4, r5, r6, r7
        load_row6_bias  \r_new
        qpel16_8px      v28, v1, v\r0, v\r1, v\r2, v\r3, v\r4, v\r5, v\r6, v\r7, 1
        epilogue_val16_6 \mode, v28, x0, x1, x4, x11
        subs            w5, w5, #1
.endm

.macro qpel_v_step4 mode, r_new, r0, r1, r2, r3, r4, r5, r6, r7
        ldr             d\r_new, [x2]
        add             x2, x2, x3
        sub             v\r_new\().4h, v\r_new\().4h, v7.4h
        qpel16_4px      v28, v1, v\r0, v\r1, v\r2, v\r3, v\r4, v\r5, v\r6, v\r7, 1
        epilogue_val16_4 \mode, v28, x0, x1, x4, x11
        subs            w5, w5, #1
.endm

.macro qpel_v_family mode, prefix
define_width_entries \prefix, qpel_v_\mode

.Lqpel_v_\mode\()_w6:
        mc10_prolog     \mode
        load_qpel_f     1, x15, x12
        movi            v7.8h, #0x02, lsl #8
        sub             x2, x2, x3, lsl #1
        sub             x2, x2, x3
        load_row6_bias  16
        load_row6_bias  17
        load_row6_bias  18
        load_row6_bias  19
        load_row6_bias  20
        load_row6_bias  21
        load_row6_bias  22
1:
        qpel_v_step6    \mode, 23, 16, 17, 18, 19, 20, 21, 22, 23
        b.eq            2f
        qpel_v_step6    \mode, 16, 17, 18, 19, 20, 21, 22, 23, 16
        b.eq            2f
        qpel_v_step6    \mode, 17, 18, 19, 20, 21, 22, 23, 16, 17
        b.eq            2f
        qpel_v_step6    \mode, 18, 19, 20, 21, 22, 23, 16, 17, 18
        b.eq            2f
        qpel_v_step6    \mode, 19, 20, 21, 22, 23, 16, 17, 18, 19
        b.eq            2f
        qpel_v_step6    \mode, 20, 21, 22, 23, 16, 17, 18, 19, 20
        b.eq            2f
        qpel_v_step6    \mode, 21, 22, 23, 16, 17, 18, 19, 20, 21
        b.eq            2f
        qpel_v_step6    \mode, 22, 23, 16, 17, 18, 19, 20, 21, 22
        b.ne            1b
2:
        ret

.Lqpel_v_\mode\()_x8:
        mc10_prolog     \mode
        load_qpel_f     1, x15, x12
        movi            v7.8h, #0x02, lsl #8
        sub             x2, x2, x3, lsl #1
        sub             x2, x2, x3
        mov             w6, w5
        mov             x8, x0
        mov             x9, x2
        mov             x10, x4
10:
        ldr             q16, [x2]
        add             x2, x2, x3
        sub             v16.8h, v16.8h, v7.8h
        ldr             q17, [x2]
        add             x2, x2, x3
        sub             v17.8h, v17.8h, v7.8h
        ldr             q18, [x2]
        add             x2, x2, x3
        sub             v18.8h, v18.8h, v7.8h
        ldr             q19, [x2]
        add             x2, x2, x3
        sub             v19.8h, v19.8h, v7.8h
        ldr             q20, [x2]
        add             x2, x2, x3
        sub             v20.8h, v20.8h, v7.8h
        ldr             q21, [x2]
        add             x2, x2, x3
        sub             v21.8h, v21.8h, v7.8h
        ldr             q22, [x2]
        add             x2, x2, x3
        sub             v22.8h, v22.8h, v7.8h
11:
        qpel_v_step8    \mode, 23, 16, 17, 18, 19, 20, 21, 22, 23
        b.eq            12f
        qpel_v_step8    \mode, 16, 17, 18, 19, 20, 21, 22, 23, 16
        b.eq            12f
        qpel_v_step8    \mode, 17, 18, 19, 20, 21, 22, 23, 16, 17
        b.eq            12f
        qpel_v_step8    \mode, 18, 19, 20, 21, 22, 23, 16, 17, 18
        b.eq            12f
        qpel_v_step8    \mode, 19, 20, 21, 22, 23, 16, 17, 18, 19
        b.eq            12f
        qpel_v_step8    \mode, 20, 21, 22, 23, 16, 17, 18, 19, 20
        b.eq            12f
        qpel_v_step8    \mode, 21, 22, 23, 16, 17, 18, 19, 20, 21
        b.eq            12f
        qpel_v_step8    \mode, 22, 23, 16, 17, 18, 19, 20, 21, 22
        b.ne            11b
12:
        subs            w16, w16, #8
        b.eq            19f
        add             x8, x8, #16
        add             x9, x9, #16
        add             x10, x10, #16
        mov             x0, x8
        mov             x2, x9
        mov             x4, x10
        mov             w5, w6
        cmp             w16, #8
        b.ge            10b
        b               20f
19:
        ret

.Lqpel_v_\mode\()_w4:
        mc10_prolog     \mode
        load_qpel_f     1, x15, x12
        movi            v7.8h, #0x02, lsl #8
        sub             x2, x2, x3, lsl #1
        sub             x2, x2, x3
20:
        ldr             d16, [x2]
        add             x2, x2, x3
        sub             v16.4h, v16.4h, v7.4h
        ldr             d17, [x2]
        add             x2, x2, x3
        sub             v17.4h, v17.4h, v7.4h
        ldr             d18, [x2]
        add             x2, x2, x3
        sub             v18.4h, v18.4h, v7.4h
        ldr             d19, [x2]
        add             x2, x2, x3
        sub             v19.4h, v19.4h, v7.4h
        ldr             d20, [x2]
        add             x2, x2, x3
        sub             v20.4h, v20.4h, v7.4h
        ldr             d21, [x2]
        add             x2, x2, x3
        sub             v21.4h, v21.4h, v7.4h
        ldr             d22, [x2]
        add             x2, x2, x3
        sub             v22.4h, v22.4h, v7.4h
21:
        qpel_v_step4    \mode, 23, 16, 17, 18, 19, 20, 21, 22, 23
        b.eq            22f
        qpel_v_step4    \mode, 16, 17, 18, 19, 20, 21, 22, 23, 16
        b.eq            22f
        qpel_v_step4    \mode, 17, 18, 19, 20, 21, 22, 23, 16, 17
        b.eq            22f
        qpel_v_step4    \mode, 18, 19, 20, 21, 22, 23, 16, 17, 18
        b.eq            22f
        qpel_v_step4    \mode, 19, 20, 21, 22, 23, 16, 17, 18, 19
        b.eq            22f
        qpel_v_step4    \mode, 20, 21, 22, 23, 16, 17, 18, 19, 20
        b.eq            22f
        qpel_v_step4    \mode, 21, 22, 23, 16, 17, 18, 19, 20, 21
        b.eq            22f
        qpel_v_step4    \mode, 22, 23, 16, 17, 18, 19, 20, 21, 22
        b.ne            21b
22:
        ret
.endm

qpel_v_family put,   qpel_v
qpel_v_family uni,   qpel_uni_v
qpel_v_family bi,    qpel_bi_v
qpel_v_family uni_w, qpel_uni_w_v
qpel_v_family bi_w,  qpel_bi_w_v

/* ============================================================================
 * 4. 8-TAP LUMA QPEL 2D HV (16-bit H pass -> 8-row ring v16..v23 -> 32-bit V!)
 * ============================================================================ */

.macro qpel_hv_hrow8 dst_r
        ldr             q24, [x2]
        ldr             q25, [x2, #14]
        add             x2, x2, x3
        ext             v25.16b, v25.16b, v25.16b, #2
        sub             v24.8h, v24.8h, v7.8h
        sub             v25.8h, v25.8h, v7.8h
        qpel16_h_core8  v\dst_r, 0
.endm

.macro qpel_hv_hrow6 dst_r
        ldr             q24, [x2]
        ldr             q25, [x2, #10]
        add             x2, x2, x3
        ext             v25.16b, v25.16b, v25.16b, #6
        sub             v24.8h, v24.8h, v7.8h
        sub             v25.8h, v25.8h, v7.8h
        qpel16_h_core8  v\dst_r, 0
.endm

.macro qpel_hv_hrow4 dst_r
        ldr             q24, [x2]
        ldr             d25, [x2, #14]
        add             x2, x2, x3
        ext             v25.8b, v25.8b, v25.8b, #2
        sub             v24.8h, v24.8h, v7.8h
        sub             v25.4h, v25.4h, v7.4h
        qpel16_h_core4  v\dst_r, 0
.endm

.macro qpel_hv_step8 mode, r_new, r0, r1, r2, r3, r4, r5, r6, r7
        qpel_hv_hrow8   \r_new
        filter8_8px     v1, v\r0, v\r1, v\r2, v\r3, v\r4, v\r5, v\r6, v\r7
        epilogue_hv_8   \mode, x0, x1, x4, x11
        subs            w5, w5, #1
.endm

.macro qpel_hv_step6 mode, r_new, r0, r1, r2, r3, r4, r5, r6, r7
        qpel_hv_hrow6   \r_new
        filter8_8px     v1, v\r0, v\r1, v\r2, v\r3, v\r4, v\r5, v\r6, v\r7
        epilogue_hv_6   \mode, x0, x1, x4, x11
        subs            w5, w5, #1
.endm

.macro qpel_hv_step4 mode, r_new, r0, r1, r2, r3, r4, r5, r6, r7
        qpel_hv_hrow4   \r_new
        filter8_4px     v1, v\r0, v\r1, v\r2, v\r3, v\r4, v\r5, v\r6, v\r7
        epilogue_hv_4   \mode, x0, x1, x4, x11
        subs            w5, w5, #1
.endm

.macro qpel_hv_family mode, prefix
define_width_entries \prefix, qpel_hv_\mode

.Lqpel_hv_\mode\()_w6:
        mc10_prolog     \mode
        load_qpel_f     0, x14, x12
        load_qpel_f     1, x15, x12
        movi            v7.8h, #0x02, lsl #8
        sub             x2, x2, x3, lsl #1
        sub             x2, x2, x3
        sub             x2, x2, #6
        qpel_hv_hrow6   16
        qpel_hv_hrow6   17
        qpel_hv_hrow6   18
        qpel_hv_hrow6   19
        qpel_hv_hrow6   20
        qpel_hv_hrow6   21
        qpel_hv_hrow6   22
1:
        qpel_hv_step6   \mode, 23, 16, 17, 18, 19, 20, 21, 22, 23
        b.eq            2f
        qpel_hv_step6   \mode, 16, 17, 18, 19, 20, 21, 22, 23, 16
        b.eq            2f
        qpel_hv_step6   \mode, 17, 18, 19, 20, 21, 22, 23, 16, 17
        b.eq            2f
        qpel_hv_step6   \mode, 18, 19, 20, 21, 22, 23, 16, 17, 18
        b.eq            2f
        qpel_hv_step6   \mode, 19, 20, 21, 22, 23, 16, 17, 18, 19
        b.eq            2f
        qpel_hv_step6   \mode, 20, 21, 22, 23, 16, 17, 18, 19, 20
        b.eq            2f
        qpel_hv_step6   \mode, 21, 22, 23, 16, 17, 18, 19, 20, 21
        b.eq            2f
        qpel_hv_step6   \mode, 22, 23, 16, 17, 18, 19, 20, 21, 22
        b.ne            1b
2:
        ret

.Lqpel_hv_\mode\()_x8:
        mc10_prolog     \mode
        load_qpel_f     0, x14, x12
        load_qpel_f     1, x15, x12
        movi            v7.8h, #0x02, lsl #8
        sub             x2, x2, x3, lsl #1
        sub             x2, x2, x3
        sub             x2, x2, #6
        mov             w6, w5
        mov             x8, x0
        mov             x9, x2
        mov             x10, x4
10:
        qpel_hv_hrow8   16
        qpel_hv_hrow8   17
        qpel_hv_hrow8   18
        qpel_hv_hrow8   19
        qpel_hv_hrow8   20
        qpel_hv_hrow8   21
        qpel_hv_hrow8   22
11:
        qpel_hv_step8   \mode, 23, 16, 17, 18, 19, 20, 21, 22, 23
        b.eq            12f
        qpel_hv_step8   \mode, 16, 17, 18, 19, 20, 21, 22, 23, 16
        b.eq            12f
        qpel_hv_step8   \mode, 17, 18, 19, 20, 21, 22, 23, 16, 17
        b.eq            12f
        qpel_hv_step8   \mode, 18, 19, 20, 21, 22, 23, 16, 17, 18
        b.eq            12f
        qpel_hv_step8   \mode, 19, 20, 21, 22, 23, 16, 17, 18, 19
        b.eq            12f
        qpel_hv_step8   \mode, 20, 21, 22, 23, 16, 17, 18, 19, 20
        b.eq            12f
        qpel_hv_step8   \mode, 21, 22, 23, 16, 17, 18, 19, 20, 21
        b.eq            12f
        qpel_hv_step8   \mode, 22, 23, 16, 17, 18, 19, 20, 21, 22
        b.ne            11b
12:
        subs            w16, w16, #8
        b.eq            19f
        add             x8, x8, #16
        add             x9, x9, #16
        add             x10, x10, #16
        mov             x0, x8
        mov             x2, x9
        mov             x4, x10
        mov             w5, w6
        cmp             w16, #8
        b.ge            10b
        b               20f
19:
        ret

.Lqpel_hv_\mode\()_w4:
        mc10_prolog     \mode
        load_qpel_f     0, x14, x12
        load_qpel_f     1, x15, x12
        movi            v7.8h, #0x02, lsl #8
        sub             x2, x2, x3, lsl #1
        sub             x2, x2, x3
        sub             x2, x2, #6
20:
        qpel_hv_hrow4   16
        qpel_hv_hrow4   17
        qpel_hv_hrow4   18
        qpel_hv_hrow4   19
        qpel_hv_hrow4   20
        qpel_hv_hrow4   21
        qpel_hv_hrow4   22
21:
        qpel_hv_step4   \mode, 23, 16, 17, 18, 19, 20, 21, 22, 23
        b.eq            22f
        qpel_hv_step4   \mode, 16, 17, 18, 19, 20, 21, 22, 23, 16
        b.eq            22f
        qpel_hv_step4   \mode, 17, 18, 19, 20, 21, 22, 23, 16, 17
        b.eq            22f
        qpel_hv_step4   \mode, 18, 19, 20, 21, 22, 23, 16, 17, 18
        b.eq            22f
        qpel_hv_step4   \mode, 19, 20, 21, 22, 23, 16, 17, 18, 19
        b.eq            22f
        qpel_hv_step4   \mode, 20, 21, 22, 23, 16, 17, 18, 19, 20
        b.eq            22f
        qpel_hv_step4   \mode, 21, 22, 23, 16, 17, 18, 19, 20, 21
        b.eq            22f
        qpel_hv_step4   \mode, 22, 23, 16, 17, 18, 19, 20, 21, 22
        b.ne            21b
22:
        ret
.endm

qpel_hv_family put,   qpel_hv
qpel_hv_family uni,   qpel_uni_hv
qpel_hv_family bi,    qpel_bi_hv
qpel_hv_family uni_w, qpel_uni_w_hv
qpel_hv_family bi_w,  qpel_bi_w_hv

/* ============================================================================
 * 5. 4-TAP CHROMA EPEL HORIZONTAL (pure 16-bit halved-coeff on src - 512!)
 * ============================================================================ */

.macro epel_h_family mode, prefix
define_width_entries_w8 \prefix, epel_h_\mode

.Lepel_h_\mode\()_w4:
        mc10_prolog     \mode
        load_epel_f_half 0, x14, x12
        movi            v7.8h, #0x02, lsl #8
        sub             x2, x2, #2
1:
        ldr             d24, [x2]
        ldr             d25, [x2, #6]
        add             x2, x2, x3
        ext             v25.8b, v25.8b, v25.8b, #2
        sub             v24.4h, v24.4h, v7.4h
        sub             v25.4h, v25.4h, v7.4h
        epel16_h_core4  v28, 1
        epilogue_val16_4 \mode, v28, x0, x1, x4, x11
        subs            w5, w5, #1
        b.ne            1b
        ret

.Lepel_h_\mode\()_w6:
        mc10_prolog     \mode
        load_epel_f_half 0, x14, x12
        movi            v7.8h, #0x02, lsl #8
        sub             x2, x2, #2
1:
        ldr             q24, [x2]
        ldrh            w12, [x2, #16]
        add             x2, x2, x3
        ins             v25.h[0], w12
        sub             v24.8h, v24.8h, v7.8h
        sub             v25.8h, v25.8h, v7.8h
        epel16_h_core8  v28, 1
        epilogue_val16_6 \mode, v28, x0, x1, x4, x11
        subs            w5, w5, #1
        b.ne            1b
        ret

.Lepel_h_\mode\()_w8:
        mc10_prolog     \mode
        load_epel_f_half 0, x14, x12
        movi            v7.8h, #0x02, lsl #8
        sub             x2, x2, #2
1:
        ldr             q24, [x2]
        ldr             d25, [x2, #14]
        add             x2, x2, x3
        ext             v25.8b, v25.8b, v25.8b, #2
        sub             v24.8h, v24.8h, v7.8h
        sub             v25.4h, v25.4h, v7.4h
        epel16_h_core8  v28, 1
        epilogue_val16_8 \mode, v28, x0, x1, x4, x11
        subs            w5, w5, #1
        b.ne            1b
        ret

.Lepel_h_\mode\()_x8:
        mc10_prolog     \mode
        load_epel_f_half 0, x14, x12
        movi            v7.8h, #0x02, lsl #8
        sub             x2, x2, #2
        lsl             w17, w16, #1
        sub             x1, x1, x17
        mov             x12, #MAX_PB_STRIDE
        sub             x12, x12, x17
1:
        mov             x9, x2
        add             x2, x2, x3
        mov             w8, w16
        ldr             q24, [x9]
        sub             v24.8h, v24.8h, v7.8h
        cmp             w8, #16
        b.lt            3f
2:
        ldr             q25, [x9, #16]
        add             x9, x9, #16
        subs            w8, w8, #8
        sub             v25.8h, v25.8h, v7.8h
        epel16_h_core8  v28, 1
        epilogue_val16_8 \mode, v28, x0, #16, x4, #16
        mov             v24.16b, v25.16b
        cmp             w8, #16
        b.ge            2b
3:
        cmp             w8, #8
        b.eq            35f
        // w8 == 12
        ldr             d25, [x9, #14]
        ext             v25.8b, v25.8b, v25.8b, #2
        sub             v25.4h, v25.4h, v7.4h
        epel16_h_core8  v28, 1
        epilogue_val16_8 \mode, v28, x0, #16, x4, #16
        ldr             d24, [x9, #16]
        ldr             d25, [x9, #22]
        ext             v25.8b, v25.8b, v25.8b, #2
        sub             v24.4h, v24.4h, v7.4h
        sub             v25.4h, v25.4h, v7.4h
        epel16_h_core4  v28, 1
        epilogue_val16_4 \mode, v28, x0, #8, x4, #8
        b               5f
35:
        ldr             d25, [x9, #14]
        ext             v25.8b, v25.8b, v25.8b, #2
        sub             v25.4h, v25.4h, v7.4h
        epel16_h_core8  v28, 1
        epilogue_val16_8 \mode, v28, x0, #16, x4, #16
5:
        subs            w5, w5, #1
        add             x0, x0, x1
.ifc \mode, bi
        add             x4, x4, x12
.endif
.ifc \mode, bi_w
        add             x4, x4, x12
.endif
        b.ne            1b
        ret
.endm

epel_h_family put,   epel_h
epel_h_family uni,   epel_uni_h
epel_h_family bi,    epel_bi_h
epel_h_family uni_w, epel_uni_w_h
epel_h_family bi_w,  epel_bi_w_h

/* ============================================================================
 * 6. 4-TAP CHROMA EPEL VERTICAL (pure 16-bit halved-coeff + 4-row ring!)
 * ============================================================================ */

.macro epel_v_step8 mode, r_new, r0, r1, r2, r3
        ldr             q\r_new, [x2]
        add             x2, x2, x3
        sub             v\r_new\().8h, v\r_new\().8h, v7.8h
        epel16_8px      v28, v1, v\r0, v\r1, v\r2, v\r3, 1
        epilogue_val16_8 \mode, v28, x0, x1, x4, x11
        subs            w5, w5, #1
.endm

.macro epel_v_step6 mode, r_new, r0, r1, r2, r3
        load_row6_bias  \r_new
        epel16_8px      v28, v1, v\r0, v\r1, v\r2, v\r3, 1
        epilogue_val16_6 \mode, v28, x0, x1, x4, x11
        subs            w5, w5, #1
.endm

.macro epel_v_step4 mode, r_new, r0, r1, r2, r3
        ldr             d\r_new, [x2]
        add             x2, x2, x3
        sub             v\r_new\().4h, v\r_new\().4h, v7.4h
        epel16_4px      v28, v1, v\r0, v\r1, v\r2, v\r3, 1
        epilogue_val16_4 \mode, v28, x0, x1, x4, x11
        subs            w5, w5, #1
.endm

.macro epel_v_family mode, prefix
define_width_entries \prefix, epel_v_\mode

.Lepel_v_\mode\()_w6:
        mc10_prolog     \mode
        load_epel_f_half 1, x15, x12
        movi            v7.8h, #0x02, lsl #8
        sub             x2, x2, x3
        load_row6_bias  16
        load_row6_bias  17
        load_row6_bias  18
1:
        epel_v_step6    \mode, 19, 16, 17, 18, 19
        b.eq            2f
        epel_v_step6    \mode, 16, 17, 18, 19, 16
        b.eq            2f
        epel_v_step6    \mode, 17, 18, 19, 16, 17
        b.eq            2f
        epel_v_step6    \mode, 18, 19, 16, 17, 18
        b.ne            1b
2:
        ret

.Lepel_v_\mode\()_x8:
        mc10_prolog     \mode
        load_epel_f_half 1, x15, x12
        movi            v7.8h, #0x02, lsl #8
        sub             x2, x2, x3
        mov             w6, w5
        mov             x8, x0
        mov             x9, x2
        mov             x10, x4
10:
        ldr             q16, [x2]
        add             x2, x2, x3
        sub             v16.8h, v16.8h, v7.8h
        ldr             q17, [x2]
        add             x2, x2, x3
        sub             v17.8h, v17.8h, v7.8h
        ldr             q18, [x2]
        add             x2, x2, x3
        sub             v18.8h, v18.8h, v7.8h
11:
        epel_v_step8    \mode, 19, 16, 17, 18, 19
        b.eq            12f
        epel_v_step8    \mode, 16, 17, 18, 19, 16
        b.eq            12f
        epel_v_step8    \mode, 17, 18, 19, 16, 17
        b.eq            12f
        epel_v_step8    \mode, 18, 19, 16, 17, 18
        b.ne            11b
12:
        subs            w16, w16, #8
        b.eq            19f
        add             x8, x8, #16
        add             x9, x9, #16
        add             x10, x10, #16
        mov             x0, x8
        mov             x2, x9
        mov             x4, x10
        mov             w5, w6
        cmp             w16, #8
        b.ge            10b
        b               20f
19:
        ret

.Lepel_v_\mode\()_w4:
        mc10_prolog     \mode
        load_epel_f_half 1, x15, x12
        movi            v7.8h, #0x02, lsl #8
        sub             x2, x2, x3
20:
        ldr             d16, [x2]
        add             x2, x2, x3
        sub             v16.4h, v16.4h, v7.4h
        ldr             d17, [x2]
        add             x2, x2, x3
        sub             v17.4h, v17.4h, v7.4h
        ldr             d18, [x2]
        add             x2, x2, x3
        sub             v18.4h, v18.4h, v7.4h
21:
        epel_v_step4    \mode, 19, 16, 17, 18, 19
        b.eq            22f
        epel_v_step4    \mode, 16, 17, 18, 19, 16
        b.eq            22f
        epel_v_step4    \mode, 17, 18, 19, 16, 17
        b.eq            22f
        epel_v_step4    \mode, 18, 19, 16, 17, 18
        b.ne            21b
22:
        ret
.endm

epel_v_family put,   epel_v
epel_v_family uni,   epel_uni_v
epel_v_family bi,    epel_bi_v
epel_v_family uni_w, epel_uni_w_v
epel_v_family bi_w,  epel_bi_w_v

/* ============================================================================
 * 7. 4-TAP CHROMA EPEL 2D HV (16-bit halved H -> 4-row ring -> 32-bit V!)
 * ============================================================================ */

.macro epel_hv_hrow8 dst_r
        ldr             q24, [x2]
        ldr             d25, [x2, #14]
        add             x2, x2, x3
        ext             v25.8b, v25.8b, v25.8b, #2
        sub             v24.8h, v24.8h, v7.8h
        sub             v25.4h, v25.4h, v7.4h
        epel16_h_core8  v\dst_r, 0
.endm

.macro epel_hv_hrow6 dst_r
        ldr             q24, [x2]
        ldrh            w12, [x2, #16]
        add             x2, x2, x3
        ins             v25.h[0], w12
        sub             v24.8h, v24.8h, v7.8h
        sub             v25.8h, v25.8h, v7.8h
        epel16_h_core8  v\dst_r, 0
.endm

.macro epel_hv_hrow4 dst_r
        ldr             d24, [x2]
        ldr             d25, [x2, #6]
        add             x2, x2, x3
        ext             v25.8b, v25.8b, v25.8b, #2
        sub             v24.4h, v24.4h, v7.4h
        sub             v25.4h, v25.4h, v7.4h
        epel16_h_core4  v\dst_r, 0
.endm

.macro epel_hv_step8 mode, r_new, r0, r1, r2, r3
        epel_hv_hrow8   \r_new
        filter4_8px     v1, v\r0, v\r1, v\r2, v\r3
        epilogue_hv_8   \mode, x0, x1, x4, x11
        subs            w5, w5, #1
.endm

.macro epel_hv_step6 mode, r_new, r0, r1, r2, r3
        epel_hv_hrow6   \r_new
        filter4_8px     v1, v\r0, v\r1, v\r2, v\r3
        epilogue_hv_6   \mode, x0, x1, x4, x11
        subs            w5, w5, #1
.endm

.macro epel_hv_step4 mode, r_new, r0, r1, r2, r3
        epel_hv_hrow4   \r_new
        filter4_4px     v1, v\r0, v\r1, v\r2, v\r3
        epilogue_hv_4   \mode, x0, x1, x4, x11
        subs            w5, w5, #1
.endm

.macro epel_hv_family mode, prefix
define_width_entries \prefix, epel_hv_\mode

.Lepel_hv_\mode\()_w6:
        mc10_prolog     \mode
        load_epel_f_half 0, x14, x12
        load_epel_f     1, x15, x12
        movi            v7.8h, #0x02, lsl #8
        sub             x2, x2, x3
        sub             x2, x2, #2
        epel_hv_hrow6   16
        epel_hv_hrow6   17
        epel_hv_hrow6   18
1:
        epel_hv_step6   \mode, 19, 16, 17, 18, 19
        b.eq            2f
        epel_hv_step6   \mode, 16, 17, 18, 19, 16
        b.eq            2f
        epel_hv_step6   \mode, 17, 18, 19, 16, 17
        b.eq            2f
        epel_hv_step6   \mode, 18, 19, 16, 17, 18
        b.ne            1b
2:
        ret

.Lepel_hv_\mode\()_x8:
        mc10_prolog     \mode
        load_epel_f_half 0, x14, x12
        load_epel_f     1, x15, x12
        movi            v7.8h, #0x02, lsl #8
        sub             x2, x2, x3
        sub             x2, x2, #2
        mov             w6, w5
        mov             x8, x0
        mov             x9, x2
        mov             x10, x4
10:
        epel_hv_hrow8   16
        epel_hv_hrow8   17
        epel_hv_hrow8   18
11:
        epel_hv_step8   \mode, 19, 16, 17, 18, 19
        b.eq            12f
        epel_hv_step8   \mode, 16, 17, 18, 19, 16
        b.eq            12f
        epel_hv_step8   \mode, 17, 18, 19, 16, 17
        b.eq            12f
        epel_hv_step8   \mode, 18, 19, 16, 17, 18
        b.ne            11b
12:
        subs            w16, w16, #8
        b.eq            19f
        add             x8, x8, #16
        add             x9, x9, #16
        add             x10, x10, #16
        mov             x0, x8
        mov             x2, x9
        mov             x4, x10
        mov             w5, w6
        cmp             w16, #8
        b.ge            10b
        b               20f
19:
        ret

.Lepel_hv_\mode\()_w4:
        mc10_prolog     \mode
        load_epel_f_half 0, x14, x12
        load_epel_f     1, x15, x12
        movi            v7.8h, #0x02, lsl #8
        sub             x2, x2, x3
        sub             x2, x2, #2
20:
        epel_hv_hrow4   16
        epel_hv_hrow4   17
        epel_hv_hrow4   18
21:
        epel_hv_step4   \mode, 19, 16, 17, 18, 19
        b.eq            22f
        epel_hv_step4   \mode, 16, 17, 18, 19, 16
        b.eq            22f
        epel_hv_step4   \mode, 17, 18, 19, 16, 17
        b.eq            22f
        epel_hv_step4   \mode, 18, 19, 16, 17, 18
        b.ne            21b
22:
        ret
.endm

epel_hv_family put,   epel_hv
epel_hv_family uni,   epel_uni_hv
epel_hv_family bi,    epel_bi_hv
epel_hv_family uni_w, epel_uni_w_hv
epel_hv_family bi_w,  epel_bi_w_hv
