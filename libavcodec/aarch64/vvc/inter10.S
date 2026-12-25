/* -*-arm64-*-
 * vim: syntax=arm64asm
 *
 * AArch64 NEON optimised VVC 8/10/12-bit motion compensation functions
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

#define VVC_MAX_PB_SIZE 128
#define MAX_PB_STRIDE   (VVC_MAX_PB_SIZE * 2)

/* ============================================================================
 * Calling Convention Normalization
 *   put:     (dst=x0, src=x1, src_stride=x2, height=w3, hf=x4, vf=x5, width=w6)
 *   put_uni: (dst=x0, dst_stride=x1, src=x2, src_stride=x3, height=w4, hf=x5, vf=x6, width=w7)
 *
 * Normalized internal layout:
 *   x0 = dst, x1 = dst_stride (256 for put), x2 = src, x3 = src_stride,
 *   w4 = height, x5 = hf, x6 = vf, w7 = width
 * ============================================================================ */

.macro vvc_mc_prolog mode, bd
.ifc \mode, put
        mov             w7, w6
        mov             x6, x5
        mov             x5, x4
        mov             w4, w3
        mov             x3, x2
        mov             x2, x1
        mov             x1, #MAX_PB_STRIDE
.else
  .if \bd == 10
        movi            v5.8h, #0
        mvni            v6.8h, #0xfc, lsl #8        // 1023
  .elseif \bd == 12
        movi            v5.8h, #0
        mvni            v6.8h, #0xf0, lsl #8        // 4095
  .endif
.endif
.endm

/* ============================================================================
 * 1. PUT_PIXELS & PUT_UNI_PIXELS (8-bit w=2, 10/12-bit w=2..128)
 * ============================================================================ */

function ff_vvc_put_pixels2_8_neon, export=1
        mov             x9, #MAX_PB_STRIDE
1:
        ldr             h16, [x1]
        add             x1, x1, x2
        ushll           v16.8h, v16.8b, #6
        str             s16, [x0]
        add             x0, x0, x9
        subs            w3, w3, #1
        b.ne            1b
        ret
endfunc

function ff_vvc_put_uni_pixels2_8_neon, export=1
        subs            w4, w4, #2
        b.lt            2f
        add             x8, x2, x3
        add             x9, x0, x1
        lsl             x10, x3, #1
        lsl             x11, x1, #1
1:
        ldrh            w12, [x2]
        ldrh            w13, [x8]
        add             x2, x2, x10
        add             x8, x8, x10
        strh            w12, [x0]
        strh            w13, [x9]
        add             x0, x0, x11
        add             x9, x9, x11
        subs            w4, w4, #2
        b.ge            1b
2:
        adds            w4, w4, #2
        cbz             w4, 3f
        ldrh            w12, [x2]
        strh            w12, [x0]
3:
        ret
endfunc

.macro vvc_put_pixels_16bpc bd, shift
function ff_vvc_put_pixels2_\bd\()_neon, export=1
        mov             x12, #MAX_PB_STRIDE
        subs            w3, w3, #2
        b.lt            2f
        add             x8, x1, x2
        add             x9, x0, x12
        lsl             x10, x2, #1
        lsl             x11, x12, #1
1:
        ldr             s16, [x1]
        ldr             s17, [x8]
        add             x1, x1, x10
        add             x8, x8, x10
        shl             v16.4h, v16.4h, #\shift
        shl             v17.4h, v17.4h, #\shift
        str             s16, [x0]
        str             s17, [x9]
        add             x0, x0, x11
        add             x9, x9, x11
        subs            w3, w3, #2
        b.ge            1b
2:
        adds            w3, w3, #2
        cbz             w3, 3f
        ldr             s16, [x1]
        shl             v16.4h, v16.4h, #\shift
        str             s16, [x0]
3:
        ret
endfunc

function ff_vvc_put_pixels4_\bd\()_neon, export=1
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
        shl             v16.4h, v16.4h, #\shift
        shl             v17.4h, v17.4h, #\shift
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
        shl             v16.4h, v16.4h, #\shift
        str             d16, [x0]
3:
        ret
endfunc

function ff_vvc_put_pixels8_\bd\()_neon, export=1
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
        shl             v16.8h, v16.8h, #\shift
        shl             v17.8h, v17.8h, #\shift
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
        shl             v16.8h, v16.8h, #\shift
        str             q16, [x0]
3:
        ret
endfunc

function ff_vvc_put_pixels16_\bd\()_neon, export=1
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
        shl             v16.8h, v16.8h, #\shift
        shl             v17.8h, v17.8h, #\shift
        shl             v18.8h, v18.8h, #\shift
        shl             v19.8h, v19.8h, #\shift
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
        shl             v16.8h, v16.8h, #\shift
        shl             v17.8h, v17.8h, #\shift
        stp             q16, q17, [x0]
3:
        ret
endfunc

function ff_vvc_put_pixels32_\bd\()_neon, export=1
        mov             x12, #MAX_PB_STRIDE
1:
        ldp             q16, q17, [x1]
        ldp             q18, q19, [x1, #32]
        add             x1, x1, x2
        shl             v16.8h, v16.8h, #\shift
        shl             v17.8h, v17.8h, #\shift
        shl             v18.8h, v18.8h, #\shift
        shl             v19.8h, v19.8h, #\shift
        stp             q16, q17, [x0]
        stp             q18, q19, [x0, #32]
        add             x0, x0, x12
        subs            w3, w3, #1
        b.ne            1b
        ret
endfunc

function ff_vvc_put_pixels64_\bd\()_neon, export=1
        mov             x12, #MAX_PB_STRIDE
1:
        ldp             q16, q17, [x1]
        ldp             q18, q19, [x1, #32]
        ldp             q20, q21, [x1, #64]
        ldp             q22, q23, [x1, #96]
        add             x1, x1, x2
        shl             v16.8h, v16.8h, #\shift
        shl             v17.8h, v17.8h, #\shift
        shl             v18.8h, v18.8h, #\shift
        shl             v19.8h, v19.8h, #\shift
        shl             v20.8h, v20.8h, #\shift
        shl             v21.8h, v21.8h, #\shift
        shl             v22.8h, v22.8h, #\shift
        shl             v23.8h, v23.8h, #\shift
        stp             q16, q17, [x0]
        stp             q18, q19, [x0, #32]
        stp             q20, q21, [x0, #64]
        stp             q22, q23, [x0, #96]
        add             x0, x0, x12
        subs            w3, w3, #1
        b.ne            1b
        ret
endfunc

function ff_vvc_put_pixels128_\bd\()_neon, export=1
        mov             x12, #MAX_PB_STRIDE
1:
        ldp             q16, q17, [x1]
        ldp             q18, q19, [x1, #32]
        ldp             q20, q21, [x1, #64]
        ldp             q22, q23, [x1, #96]
        ldp             q24, q25, [x1, #128]
        ldp             q26, q27, [x1, #160]
        ldp             q28, q29, [x1, #192]
        ldp             q30, q31, [x1, #224]
        add             x1, x1, x2
        shl             v16.8h, v16.8h, #\shift
        shl             v17.8h, v17.8h, #\shift
        shl             v18.8h, v18.8h, #\shift
        shl             v19.8h, v19.8h, #\shift
        shl             v20.8h, v20.8h, #\shift
        shl             v21.8h, v21.8h, #\shift
        shl             v22.8h, v22.8h, #\shift
        shl             v23.8h, v23.8h, #\shift
        stp             q16, q17, [x0]
        stp             q18, q19, [x0, #32]
        stp             q20, q21, [x0, #64]
        stp             q22, q23, [x0, #96]
        shl             v24.8h, v24.8h, #\shift
        shl             v25.8h, v25.8h, #\shift
        shl             v26.8h, v26.8h, #\shift
        shl             v27.8h, v27.8h, #\shift
        shl             v28.8h, v28.8h, #\shift
        shl             v29.8h, v29.8h, #\shift
        shl             v30.8h, v30.8h, #\shift
        shl             v31.8h, v31.8h, #\shift
        stp             q24, q25, [x0, #128]
        stp             q26, q27, [x0, #160]
        stp             q28, q29, [x0, #192]
        stp             q30, q31, [x0, #224]
        add             x0, x0, x12
        subs            w3, w3, #1
        b.ne            1b
        ret
endfunc
.endm

vvc_put_pixels_16bpc 10, 4
vvc_put_pixels_16bpc 12, 2

// Shared 16bpc (10-bit & 12-bit) put_uni_pixels (raw 16-bit copy)
function ff_vvc_put_uni_pixels2_16_neon, export=1
        subs            w4, w4, #2
        b.lt            2f
        add             x8, x2, x3
        add             x9, x0, x1
        lsl             x10, x3, #1
        lsl             x11, x1, #1
1:
        ldr             w12, [x2]
        ldr             w13, [x8]
        add             x2, x2, x10
        add             x8, x8, x10
        str             w12, [x0]
        str             w13, [x9]
        add             x0, x0, x11
        add             x9, x9, x11
        subs            w4, w4, #2
        b.ge            1b
2:
        adds            w4, w4, #2
        cbz             w4, 3f
        ldr             w12, [x2]
        str             w12, [x0]
3:
        ret
endfunc

function ff_vvc_put_uni_pixels4_16_neon, export=1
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

function ff_vvc_put_uni_pixels8_16_neon, export=1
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

function ff_vvc_put_uni_pixels16_16_neon, export=1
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

function ff_vvc_put_uni_pixels32_16_neon, export=1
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

function ff_vvc_put_uni_pixels64_16_neon, export=1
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

function ff_vvc_put_uni_pixels128_16_neon, export=1
1:
        ldp             q16, q17, [x2]
        ldp             q18, q19, [x2, #32]
        ldp             q20, q21, [x2, #64]
        ldp             q22, q23, [x2, #96]
        ldp             q24, q25, [x2, #128]
        ldp             q26, q27, [x2, #160]
        ldp             q28, q29, [x2, #192]
        ldp             q30, q31, [x2, #224]
        add             x2, x2, x3
        stp             q16, q17, [x0]
        stp             q18, q19, [x0, #32]
        stp             q20, q21, [x0, #64]
        stp             q22, q23, [x0, #96]
        stp             q24, q25, [x0, #128]
        stp             q26, q27, [x0, #160]
        stp             q28, q29, [x0, #192]
        stp             q30, q31, [x0, #224]
        add             x0, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

/* ============================================================================
 * 2. 8-BIT MISSING FILTERED MC (Chroma put v/w=2, Chroma put_uni, Luma put_uni v/hv)
 * ============================================================================ */

// 8-bit 4-tap filter on 8 widened (8h) rows/shifted vectors -> 16-bit result in \dst.8h
// Exact range: [-2550, +18870], strictly within int16_t. Clobbers v29.
.macro filter4_8b_8px dst, f, r0, r1, r2, r3
        mul             \dst\().8h, \r0\().8h, \f\().h[0]
        mul             v29.8h,     \r1\().8h, \f\().h[1]
        mla             \dst\().8h, \r2\().8h, \f\().h[2]
        mla             v29.8h,     \r3\().8h, \f\().h[3]
        add             \dst\().8h, \dst\().8h, v29.8h
.endm

.macro filter4_8b_4px dst, f, r0, r1, r2, r3
        mul             \dst\().4h, \r0\().4h, \f\().h[0]
        mul             v29.4h,     \r1\().4h, \f\().h[1]
        mla             \dst\().4h, \r2\().4h, \f\().h[2]
        mla             v29.4h,     \r3\().4h, \f\().h[3]
        add             \dst\().4h, \dst\().4h, v29.4h
.endm

// 8-bit 8-tap filter on 8 widened (8h) rows -> 16-bit result in \dst.8h
// Exact range: [-5865, +22185], strictly within int16_t. Clobbers v29.
.macro filter8_8b_8px dst, f, r0, r1, r2, r3, r4, r5, r6, r7
        mul             \dst\().8h, \r0\().8h, \f\().h[0]
        mul             v29.8h,     \r1\().8h, \f\().h[1]
        mla             \dst\().8h, \r2\().8h, \f\().h[2]
        mla             v29.8h,     \r3\().8h, \f\().h[3]
        mla             \dst\().8h, \r4\().8h, \f\().h[4]
        mla             v29.8h,     \r5\().8h, \f\().h[5]
        mla             \dst\().8h, \r6\().8h, \f\().h[6]
        mla             v29.8h,     \r7\().8h, \f\().h[7]
        add             \dst\().8h, \dst\().8h, v29.8h
.endm

.macro filter8_8b_4px dst, f, r0, r1, r2, r3, r4, r5, r6, r7
        mul             \dst\().4h, \r0\().4h, \f\().h[0]
        mul             v29.4h,     \r1\().4h, \f\().h[1]
        mla             \dst\().4h, \r2\().4h, \f\().h[2]
        mla             v29.4h,     \r3\().4h, \f\().h[3]
        mla             \dst\().4h, \r4\().4h, \f\().h[4]
        mla             v29.4h,     \r5\().4h, \f\().h[5]
        mla             \dst\().4h, \r6\().4h, \f\().h[6]
        mla             v29.4h,     \r7\().4h, \f\().h[7]
        add             \dst\().4h, \dst\().4h, v29.4h
.endm

// 32-bit V filters for 2D HV Pass 2 (on 16-bit H intermediates)
.macro vvc_hv_v8_8px f, r0, r1, r2, r3, r4, r5, r6, r7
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

.macro vvc_hv_v8_4px f, r0, r1, r2, r3, r4, r5, r6, r7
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

.macro vvc_hv_v4_8px f, r0, r1, r2, r3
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

.macro vvc_hv_v4_4px f, r0, r1, r2, r3
        smull           v28.4s, \r0\().4h, \f\().h[0]
        smull           v30.4s, \r1\().4h, \f\().h[1]
        smlal           v28.4s, \r2\().4h, \f\().h[2]
        smlal           v30.4s, \r3\().4h, \f\().h[3]
        add             v28.4s, v28.4s, v30.4s
.endm

// ---- 8-bit Chroma H (put w=2, put_uni w=2,4,8,x16) ----

.macro chroma_h_8b_w2 mode
        vvc_mc_prolog   \mode, 8
        ldr             s0, [x5]
        sxtl            v0.8h, v0.8b
        sub             x2, x2, #1
1:
        ldr             s24, [x2]
        ldrb            w9, [x2, #4]
        add             x2, x2, x3
        ins             v24.b[4], w9
        ext             v25.8b, v24.8b, v24.8b, #1
        ext             v26.8b, v24.8b, v24.8b, #2
        ext             v27.8b, v24.8b, v24.8b, #3
        uxtl            v24.8h, v24.8b
        uxtl            v25.8h, v25.8b
        uxtl            v26.8h, v26.8b
        uxtl            v27.8h, v27.8b
        filter4_8b_4px  v28, v0, v24, v25, v26, v27
.ifc \mode, put
        str             s28, [x0]
.else
        sqrshrun        v28.8b, v28.8h, #6
        str             h28, [x0]
.endif
        add             x0, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
.endm

function ff_vvc_put_chroma_h2_8_neon, export=1
        chroma_h_8b_w2  put
endfunc

function ff_vvc_put_uni_chroma_h2_8_neon, export=1
        chroma_h_8b_w2  uni
endfunc

function ff_vvc_put_uni_chroma_h4_8_neon, export=1
        ldr             s0, [x5]
        sxtl            v0.8h, v0.8b
        sub             x2, x2, #1
1:
        ldr             s24, [x2]
        ldr             s25, [x2, #3]
        add             x2, x2, x3
        ext             v25.8b, v25.8b, v25.8b, #1
        ins             v24.s[1], v25.s[0]
        ext             v26.8b, v24.8b, v24.8b, #1
        ext             v27.8b, v24.8b, v24.8b, #2
        ext             v25.8b, v24.8b, v24.8b, #3
        uxtl            v24.8h, v24.8b
        uxtl            v26.8h, v26.8b
        uxtl            v27.8h, v27.8b
        uxtl            v25.8h, v25.8b
        filter4_8b_4px  v28, v0, v24, v26, v27, v25
        sqrshrun        v28.8b, v28.8h, #6
        str             s28, [x0]
        add             x0, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_vvc_put_uni_chroma_h8_8_neon, export=1
        ldr             s0, [x5]
        sxtl            v0.8h, v0.8b
        sub             x2, x2, #1
1:
        ldr             d24, [x2]
        ldr             s25, [x2, #7]
        add             x2, x2, x3
        ext             v25.8b, v25.8b, v25.8b, #1
        ext             v26.8b, v24.8b, v25.8b, #1
        ext             v27.8b, v24.8b, v25.8b, #2
        ext             v25.8b, v24.8b, v25.8b, #3
        uxtl            v24.8h, v24.8b
        uxtl            v26.8h, v26.8b
        uxtl            v27.8h, v27.8b
        uxtl            v25.8h, v25.8b
        filter4_8b_8px  v28, v0, v24, v26, v27, v25
        sqrshrun        v28.8b, v28.8h, #6
        str             d28, [x0]
        add             x0, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_vvc_put_uni_chroma_h_x16_8_neon, export=1
        ldr             s0, [x5]
        sxtl            v0.8h, v0.8b
        sub             x2, x2, #1
        uxtw            x10, w7
        sub             x1, x1, x10
1:
        mov             x9, x2
        add             x2, x2, x3
        mov             w8, w7
        ldr             q24, [x9]
2:
        subs            w8, w8, #16
        b.eq            3f
        ldr             q25, [x9, #16]
        add             x9, x9, #16
        ext             v26.16b, v24.16b, v25.16b, #1
        ext             v27.16b, v24.16b, v25.16b, #2
        ext             v30.16b, v24.16b, v25.16b, #3
        uxtl            v16.8h, v24.8b
        uxtl2           v17.8h, v24.16b
        uxtl            v18.8h, v26.8b
        uxtl2           v19.8h, v26.16b
        uxtl            v20.8h, v27.8b
        uxtl2           v21.8h, v27.16b
        uxtl            v22.8h, v30.8b
        uxtl2           v23.8h, v30.16b
        filter4_8b_8px  v28, v0, v16, v18, v20, v22
        filter4_8b_8px  v31, v0, v17, v19, v21, v23
        sqrshrun        v28.8b, v28.8h, #6
        sqrshrun2       v28.16b, v31.8h, #6
        str             q28, [x0], #16
        mov             v24.16b, v25.16b
        b               2b
3:
        ldr             s25, [x9, #15]
        ext             v25.16b, v25.16b, v25.16b, #1
        ext             v26.16b, v24.16b, v25.16b, #1
        ext             v27.16b, v24.16b, v25.16b, #2
        ext             v30.16b, v24.16b, v25.16b, #3
        uxtl            v16.8h, v24.8b
        uxtl2           v17.8h, v24.16b
        uxtl            v18.8h, v26.8b
        uxtl2           v19.8h, v26.16b
        uxtl            v20.8h, v27.8b
        uxtl2           v21.8h, v27.16b
        uxtl            v22.8h, v30.8b
        uxtl2           v23.8h, v30.16b
        filter4_8b_8px  v28, v0, v16, v18, v20, v22
        filter4_8b_8px  v31, v0, v17, v19, v21, v23
        sqrshrun        v28.8b, v28.8h, #6
        sqrshrun2       v28.16b, v31.8h, #6
        str             q28, [x0], #16

        add             x0, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

// ---- 8-bit Chroma V (put + put_uni, w=2,4,8,x16) ----

.macro chroma_v_8b_step4 mode, r_new, r0, r1, r2, r3, is_w2
  .if \is_w2
        ldr             h\r_new, [x2]
  .else
        ldr             s\r_new, [x2]
  .endif
        add             x2, x2, x3
        uxtl            v\r_new\().8h, v\r_new\().8b
        filter4_8b_4px  v28, v1, v\r0, v\r1, v\r2, v\r3
  .ifc \mode, put
    .if \is_w2
        str             s28, [x0]
    .else
        str             d28, [x0]
    .endif
  .else
        sqrshrun        v28.8b, v28.8h, #6
    .if \is_w2
        str             h28, [x0]
    .else
        str             s28, [x0]
    .endif
  .endif
        add             x0, x0, x1
        subs            w4, w4, #1
.endm

.macro chroma_v_8b_step8 mode, r_new, r0, r1, r2, r3
        ldr             d\r_new, [x2]
        add             x2, x2, x3
        uxtl            v\r_new\().8h, v\r_new\().8b
        filter4_8b_8px  v28, v1, v\r0, v\r1, v\r2, v\r3
.ifc \mode, put
        str             q28, [x0]
.else
        sqrshrun        v28.8b, v28.8h, #6
        str             d28, [x0]
.endif
        add             x0, x0, x1
        subs            w4, w4, #1
.endm

.macro chroma_v_8b_step16 mode, lo_new, hi_new, lo0, hi0, lo1, hi1, lo2, hi2, lo3, hi3
        ldr             q24, [x2]
        add             x2, x2, x3
        uxtl            v\lo_new\().8h, v24.8b
        uxtl2           v\hi_new\().8h, v24.16b
        filter4_8b_8px  v28, v1, v\lo0, v\lo1, v\lo2, v\lo3
        filter4_8b_8px  v30, v1, v\hi0, v\hi1, v\hi2, v\hi3
.ifc \mode, put
        stp             q28, q30, [x0]
.else
        sqrshrun        v28.8b, v28.8h, #6
        sqrshrun2       v28.16b, v30.8h, #6
        str             q28, [x0]
.endif
        add             x0, x0, x1
        subs            w4, w4, #1
.endm

.macro chroma_v_8b_family mode, prefix
function ff_vvc_\prefix\()2_8_neon, export=1
        vvc_mc_prolog   \mode, 8
        ldr             s1, [x6]
        sxtl            v1.8h, v1.8b
        sub             x2, x2, x3
        ldr             h16, [x2]
        add             x2, x2, x3
        ldr             h17, [x2]
        add             x2, x2, x3
        ldr             h18, [x2]
        add             x2, x2, x3
        uxtl            v16.8h, v16.8b
        uxtl            v17.8h, v17.8b
        uxtl            v18.8h, v18.8b
1:
        chroma_v_8b_step4 \mode, 19, 16, 17, 18, 19, 1
        b.eq            2f
        chroma_v_8b_step4 \mode, 16, 17, 18, 19, 16, 1
        b.eq            2f
        chroma_v_8b_step4 \mode, 17, 18, 19, 16, 17, 1
        b.eq            2f
        chroma_v_8b_step4 \mode, 18, 19, 16, 17, 18, 1
        b.ne            1b
2:
        ret
endfunc

function ff_vvc_\prefix\()4_8_neon, export=1
        vvc_mc_prolog   \mode, 8
        ldr             s1, [x6]
        sxtl            v1.8h, v1.8b
        sub             x2, x2, x3
        ldr             s16, [x2]
        add             x2, x2, x3
        ldr             s17, [x2]
        add             x2, x2, x3
        ldr             s18, [x2]
        add             x2, x2, x3
        uxtl            v16.8h, v16.8b
        uxtl            v17.8h, v17.8b
        uxtl            v18.8h, v18.8b
1:
        chroma_v_8b_step4 \mode, 19, 16, 17, 18, 19, 0
        b.eq            2f
        chroma_v_8b_step4 \mode, 16, 17, 18, 19, 16, 0
        b.eq            2f
        chroma_v_8b_step4 \mode, 17, 18, 19, 16, 17, 0
        b.eq            2f
        chroma_v_8b_step4 \mode, 18, 19, 16, 17, 18, 0
        b.ne            1b
2:
        ret
endfunc

function ff_vvc_\prefix\()8_8_neon, export=1
        vvc_mc_prolog   \mode, 8
        ldr             s1, [x6]
        sxtl            v1.8h, v1.8b
        sub             x2, x2, x3
        ldr             d16, [x2]
        add             x2, x2, x3
        ldr             d17, [x2]
        add             x2, x2, x3
        ldr             d18, [x2]
        add             x2, x2, x3
        uxtl            v16.8h, v16.8b
        uxtl            v17.8h, v17.8b
        uxtl            v18.8h, v18.8b
1:
        chroma_v_8b_step8 \mode, 19, 16, 17, 18, 19
        b.eq            2f
        chroma_v_8b_step8 \mode, 16, 17, 18, 19, 16
        b.eq            2f
        chroma_v_8b_step8 \mode, 17, 18, 19, 16, 17
        b.eq            2f
        chroma_v_8b_step8 \mode, 18, 19, 16, 17, 18
        b.ne            1b
2:
        ret
endfunc

function ff_vvc_\prefix\()_x16_8_neon, export=1
        vvc_mc_prolog   \mode, 8
        ldr             s1, [x6]
        sxtl            v1.8h, v1.8b
        sub             x2, x2, x3
        mov             x8, x0
        mov             x9, x2
        mov             w10, w4
10:
        ldr             q24, [x2]
        add             x2, x2, x3
        uxtl            v16.8h, v24.8b
        uxtl2           v17.8h, v24.16b
        ldr             q24, [x2]
        add             x2, x2, x3
        uxtl            v18.8h, v24.8b
        uxtl2           v19.8h, v24.16b
        ldr             q24, [x2]
        add             x2, x2, x3
        uxtl            v20.8h, v24.8b
        uxtl2           v21.8h, v24.16b
11:
        chroma_v_8b_step16 \mode, 22, 23, 16, 17, 18, 19, 20, 21, 22, 23
        b.eq            12f
        chroma_v_8b_step16 \mode, 16, 17, 18, 19, 20, 21, 22, 23, 16, 17
        b.eq            12f
        chroma_v_8b_step16 \mode, 18, 19, 20, 21, 22, 23, 16, 17, 18, 19
        b.eq            12f
        chroma_v_8b_step16 \mode, 20, 21, 22, 23, 16, 17, 18, 19, 20, 21
        b.ne            11b
12:
        subs            w7, w7, #16
        b.eq            19f
.ifc \mode, put
        add             x8, x8, #32
.else
        add             x8, x8, #16
.endif
        add             x9, x9, #16
        mov             x0, x8
        mov             x2, x9
        mov             w4, w10
        b               10b
19:
        ret
endfunc
.endm

chroma_v_8b_family put, put_chroma_v
chroma_v_8b_family uni, put_uni_chroma_v

// ---- 8-bit Chroma HV (put w=2, put_uni w=2,4,8,x8) ----

.macro chroma_hv_8b_hrow2 dst_r
        ldr             s24, [x2]
        ldrb            w12, [x2, #4]
        add             x2, x2, x3
        ins             v24.b[4], w12
        ext             v25.8b, v24.8b, v24.8b, #1
        ext             v26.8b, v24.8b, v24.8b, #2
        ext             v27.8b, v24.8b, v24.8b, #3
        uxtl            v24.8h, v24.8b
        uxtl            v25.8h, v25.8b
        uxtl            v26.8h, v26.8b
        uxtl            v27.8h, v27.8b
        filter4_8b_4px  v\dst_r, v0, v24, v25, v26, v27
.endm

.macro chroma_hv_8b_hrow4 dst_r
        ldr             s24, [x2]
        ldr             s25, [x2, #3]
        add             x2, x2, x3
        ext             v25.8b, v25.8b, v25.8b, #1
        ins             v24.s[1], v25.s[0]
        ext             v26.8b, v24.8b, v24.8b, #1
        ext             v27.8b, v24.8b, v24.8b, #2
        ext             v25.8b, v24.8b, v24.8b, #3
        uxtl            v24.8h, v24.8b
        uxtl            v26.8h, v26.8b
        uxtl            v27.8h, v27.8b
        uxtl            v25.8h, v25.8b
        filter4_8b_4px  v\dst_r, v0, v24, v26, v27, v25
.endm

.macro chroma_hv_8b_hrow8 dst_r
        ldr             d24, [x2]
        ldr             s25, [x2, #7]
        add             x2, x2, x3
        ext             v25.8b, v25.8b, v25.8b, #1
        ext             v26.8b, v24.8b, v25.8b, #1
        ext             v27.8b, v24.8b, v25.8b, #2
        ext             v25.8b, v24.8b, v25.8b, #3
        uxtl            v24.8h, v24.8b
        uxtl            v26.8h, v26.8b
        uxtl            v27.8h, v27.8b
        uxtl            v25.8h, v25.8b
        filter4_8b_8px  v\dst_r, v0, v24, v26, v27, v25
.endm

.macro chroma_hv_8b_step2 mode, r_new, r0, r1, r2, r3
        chroma_hv_8b_hrow2 \r_new
        vvc_hv_v4_4px   v1, v\r0, v\r1, v\r2, v\r3
.ifc \mode, put
        shrn            v28.4h, v28.4s, #6
        str             s28, [x0]
.else
        rshrn           v28.4h, v28.4s, #12
        sqxtun          v28.8b, v28.8h
        str             h28, [x0]
.endif
        add             x0, x0, x1
        subs            w4, w4, #1
.endm

.macro chroma_hv_8b_w2 mode
        vvc_mc_prolog   \mode, 8
        ldr             s0, [x5]
        ldr             s1, [x6]
        sxtl            v0.8h, v0.8b
        sxtl            v1.8h, v1.8b
        sub             x2, x2, x3
        sub             x2, x2, #1
        chroma_hv_8b_hrow2 16
        chroma_hv_8b_hrow2 17
        chroma_hv_8b_hrow2 18
1:
        chroma_hv_8b_step2 \mode, 19, 16, 17, 18, 19
        b.eq            2f
        chroma_hv_8b_step2 \mode, 16, 17, 18, 19, 16
        b.eq            2f
        chroma_hv_8b_step2 \mode, 17, 18, 19, 16, 17
        b.eq            2f
        chroma_hv_8b_step2 \mode, 18, 19, 16, 17, 18
        b.ne            1b
2:
        ret
.endm

function ff_vvc_put_chroma_hv2_8_neon, export=1
        chroma_hv_8b_w2 put
endfunc

function ff_vvc_put_uni_chroma_hv2_8_neon, export=1
        chroma_hv_8b_w2 uni
endfunc

.macro chroma_hv_uni_8b_step4 r_new, r0, r1, r2, r3
        chroma_hv_8b_hrow4 \r_new
        vvc_hv_v4_4px   v1, v\r0, v\r1, v\r2, v\r3
        rshrn           v28.4h, v28.4s, #12
        sqxtun          v28.8b, v28.8h
        str             s28, [x0]
        add             x0, x0, x1
        subs            w4, w4, #1
.endm

function ff_vvc_put_uni_chroma_hv4_8_neon, export=1
        ldr             s0, [x5]
        ldr             s1, [x6]
        sxtl            v0.8h, v0.8b
        sxtl            v1.8h, v1.8b
        sub             x2, x2, x3
        sub             x2, x2, #1
        chroma_hv_8b_hrow4 16
        chroma_hv_8b_hrow4 17
        chroma_hv_8b_hrow4 18
1:
        chroma_hv_uni_8b_step4 19, 16, 17, 18, 19
        b.eq            2f
        chroma_hv_uni_8b_step4 16, 17, 18, 19, 16
        b.eq            2f
        chroma_hv_uni_8b_step4 17, 18, 19, 16, 17
        b.eq            2f
        chroma_hv_uni_8b_step4 18, 19, 16, 17, 18
        b.ne            1b
2:
        ret
endfunc

.macro chroma_hv_uni_8b_step8 r_new, r0, r1, r2, r3
        chroma_hv_8b_hrow8 \r_new
        vvc_hv_v4_8px   v1, v\r0, v\r1, v\r2, v\r3
        rshrn           v28.4h, v28.4s, #12
        rshrn2          v28.8h, v29.4s, #12
        sqxtun          v28.8b, v28.8h
        str             d28, [x0]
        add             x0, x0, x1
        subs            w4, w4, #1
.endm

function ff_vvc_put_uni_chroma_hv_x8_8_neon, export=1
        ldr             s0, [x5]
        ldr             s1, [x6]
        sxtl            v0.8h, v0.8b
        sxtl            v1.8h, v1.8b
        sub             x2, x2, x3
        sub             x2, x2, #1
        mov             x8, x0
        mov             x9, x2
        mov             w10, w4
10:
        chroma_hv_8b_hrow8 16
        chroma_hv_8b_hrow8 17
        chroma_hv_8b_hrow8 18
11:
        chroma_hv_uni_8b_step8 19, 16, 17, 18, 19
        b.eq            12f
        chroma_hv_uni_8b_step8 16, 17, 18, 19, 16
        b.eq            12f
        chroma_hv_uni_8b_step8 17, 18, 19, 16, 17
        b.eq            12f
        chroma_hv_uni_8b_step8 18, 19, 16, 17, 18
        b.ne            11b
12:
        subs            w7, w7, #8
        b.eq            19f
        add             x8, x8, #8
        add             x9, x9, #8
        mov             x0, x8
        mov             x2, x9
        mov             w4, w10
        b               10b
19:
        ret
endfunc

// ---- 8-bit Luma put_uni V (w=4, x8) ----

.macro luma_v_uni_8b_step4 r_new, r0, r1, r2, r3, r4, r5, r6, r7
        ldr             s\r_new, [x2]
        add             x2, x2, x3
        uxtl            v\r_new\().8h, v\r_new\().8b
        filter8_8b_4px  v28, v1, v\r0, v\r1, v\r2, v\r3, v\r4, v\r5, v\r6, v\r7
        sqrshrun        v28.8b, v28.8h, #6
        str             s28, [x0]
        add             x0, x0, x1
        subs            w4, w4, #1
.endm

.macro luma_v_uni_8b_step8 r_new, r0, r1, r2, r3, r4, r5, r6, r7
        ldr             d\r_new, [x2]
        add             x2, x2, x3
        uxtl            v\r_new\().8h, v\r_new\().8b
        filter8_8b_8px  v28, v1, v\r0, v\r1, v\r2, v\r3, v\r4, v\r5, v\r6, v\r7
        sqrshrun        v28.8b, v28.8h, #6
        str             d28, [x0]
        add             x0, x0, x1
        subs            w4, w4, #1
.endm

function ff_vvc_put_uni_luma_v4_8_neon, export=1
        ldr             d1, [x6]
        sxtl            v1.8h, v1.8b
        sub             x2, x2, x3, lsl #1
        sub             x2, x2, x3
        ldr             s16, [x2]
        add             x2, x2, x3
        ldr             s17, [x2]
        add             x2, x2, x3
        ldr             s18, [x2]
        add             x2, x2, x3
        ldr             s19, [x2]
        add             x2, x2, x3
        ldr             s20, [x2]
        add             x2, x2, x3
        ldr             s21, [x2]
        add             x2, x2, x3
        ldr             s22, [x2]
        add             x2, x2, x3
        uxtl            v16.8h, v16.8b
        uxtl            v17.8h, v17.8b
        uxtl            v18.8h, v18.8b
        uxtl            v19.8h, v19.8b
        uxtl            v20.8h, v20.8b
        uxtl            v21.8h, v21.8b
        uxtl            v22.8h, v22.8b
1:
        luma_v_uni_8b_step4 23, 16, 17, 18, 19, 20, 21, 22, 23
        b.eq            2f
        luma_v_uni_8b_step4 16, 17, 18, 19, 20, 21, 22, 23, 16
        b.eq            2f
        luma_v_uni_8b_step4 17, 18, 19, 20, 21, 22, 23, 16, 17
        b.eq            2f
        luma_v_uni_8b_step4 18, 19, 20, 21, 22, 23, 16, 17, 18
        b.eq            2f
        luma_v_uni_8b_step4 19, 20, 21, 22, 23, 16, 17, 18, 19
        b.eq            2f
        luma_v_uni_8b_step4 20, 21, 22, 23, 16, 17, 18, 19, 20
        b.eq            2f
        luma_v_uni_8b_step4 21, 22, 23, 16, 17, 18, 19, 20, 21
        b.eq            2f
        luma_v_uni_8b_step4 22, 23, 16, 17, 18, 19, 20, 21, 22
        b.ne            1b
2:
        ret
endfunc

function ff_vvc_put_uni_luma_v_x8_8_neon, export=1
        ldr             d1, [x6]
        sxtl            v1.8h, v1.8b
        sub             x2, x2, x3, lsl #1
        sub             x2, x2, x3
        mov             x8, x0
        mov             x9, x2
        mov             w10, w4
10:
        ldr             d16, [x2]
        add             x2, x2, x3
        ldr             d17, [x2]
        add             x2, x2, x3
        ldr             d18, [x2]
        add             x2, x2, x3
        ldr             d19, [x2]
        add             x2, x2, x3
        ldr             d20, [x2]
        add             x2, x2, x3
        ldr             d21, [x2]
        add             x2, x2, x3
        ldr             d22, [x2]
        add             x2, x2, x3
        uxtl            v16.8h, v16.8b
        uxtl            v17.8h, v17.8b
        uxtl            v18.8h, v18.8b
        uxtl            v19.8h, v19.8b
        uxtl            v20.8h, v20.8b
        uxtl            v21.8h, v21.8b
        uxtl            v22.8h, v22.8b
11:
        luma_v_uni_8b_step8 23, 16, 17, 18, 19, 20, 21, 22, 23
        b.eq            12f
        luma_v_uni_8b_step8 16, 17, 18, 19, 20, 21, 22, 23, 16
        b.eq            12f
        luma_v_uni_8b_step8 17, 18, 19, 20, 21, 22, 23, 16, 17
        b.eq            12f
        luma_v_uni_8b_step8 18, 19, 20, 21, 22, 23, 16, 17, 18
        b.eq            12f
        luma_v_uni_8b_step8 19, 20, 21, 22, 23, 16, 17, 18, 19
        b.eq            12f
        luma_v_uni_8b_step8 20, 21, 22, 23, 16, 17, 18, 19, 20
        b.eq            12f
        luma_v_uni_8b_step8 21, 22, 23, 16, 17, 18, 19, 20, 21
        b.eq            12f
        luma_v_uni_8b_step8 22, 23, 16, 17, 18, 19, 20, 21, 22
        b.ne            11b
12:
        subs            w7, w7, #8
        b.eq            19f
        add             x8, x8, #8
        add             x9, x9, #8
        mov             x0, x8
        mov             x2, x9
        mov             w4, w10
        b               10b
19:
        ret
endfunc

// ---- 8-bit Luma put_uni HV (w=4, x8) ----

.macro luma_hv_8b_hrow4 dst_r
        ldr             d24, [x2]
        ldr             s25, [x2, #7]
        add             x2, x2, x3
        ext             v25.8b, v25.8b, v25.8b, #1
        ext             v26.8b, v24.8b, v25.8b, #1
        ext             v27.8b, v24.8b, v25.8b, #2
        uxtl            v28.8h, v24.8b
        uxtl            v29.8h, v26.8b
        uxtl            v30.8h, v27.8b
        mul             v\dst_r\().4h, v28.4h, v0.h[0]
        mul             v31.4h,        v29.4h, v0.h[1]
        mla             v\dst_r\().4h, v30.4h, v0.h[2]
        ext             v26.8b, v24.8b, v25.8b, #3
        ext             v27.8b, v24.8b, v25.8b, #4
        ext             v28.8b, v24.8b, v25.8b, #5
        uxtl            v26.8h, v26.8b
        uxtl            v27.8h, v27.8b
        uxtl            v28.8h, v28.8b
        mla             v31.4h,        v26.4h, v0.h[3]
        mla             v\dst_r\().4h, v27.4h, v0.h[4]
        mla             v31.4h,        v28.4h, v0.h[5]
        ext             v26.8b, v24.8b, v25.8b, #6
        ext             v27.8b, v24.8b, v25.8b, #7
        uxtl            v26.8h, v26.8b
        uxtl            v27.8h, v27.8b
        mla             v\dst_r\().4h, v26.4h, v0.h[6]
        mla             v31.4h,        v27.4h, v0.h[7]
        add             v\dst_r\().4h, v\dst_r\().4h, v31.4h
.endm

.macro luma_hv_8b_hrow8 dst_r
        ldr             d24, [x2]
        ldr             d25, [x2, #7]
        add             x2, x2, x3
        ext             v25.8b, v25.8b, v25.8b, #1
        ext             v26.8b, v24.8b, v25.8b, #1
        ext             v27.8b, v24.8b, v25.8b, #2
        uxtl            v28.8h, v24.8b
        uxtl            v29.8h, v26.8b
        uxtl            v30.8h, v27.8b
        mul             v\dst_r\().8h, v28.8h, v0.h[0]
        mul             v31.8h,        v29.8h, v0.h[1]
        mla             v\dst_r\().8h, v30.8h, v0.h[2]
        ext             v26.8b, v24.8b, v25.8b, #3
        ext             v27.8b, v24.8b, v25.8b, #4
        ext             v28.8b, v24.8b, v25.8b, #5
        uxtl            v26.8h, v26.8b
        uxtl            v27.8h, v27.8b
        uxtl            v28.8h, v28.8b
        mla             v31.8h,        v26.8h, v0.h[3]
        mla             v\dst_r\().8h, v27.8h, v0.h[4]
        mla             v31.8h,        v28.8h, v0.h[5]
        ext             v26.8b, v24.8b, v25.8b, #6
        ext             v27.8b, v24.8b, v25.8b, #7
        uxtl            v26.8h, v26.8b
        uxtl            v27.8h, v27.8b
        mla             v\dst_r\().8h, v26.8h, v0.h[6]
        mla             v31.8h,        v27.8h, v0.h[7]
        add             v\dst_r\().8h, v\dst_r\().8h, v31.8h
.endm

.macro luma_hv_uni_8b_step4 r_new, r0, r1, r2, r3, r4, r5, r6, r7
        luma_hv_8b_hrow4 \r_new
        vvc_hv_v8_4px   v1, v\r0, v\r1, v\r2, v\r3, v\r4, v\r5, v\r6, v\r7
        rshrn           v28.4h, v28.4s, #12
        sqxtun          v28.8b, v28.8h
        str             s28, [x0]
        add             x0, x0, x1
        subs            w4, w4, #1
.endm

.macro luma_hv_uni_8b_step8 r_new, r0, r1, r2, r3, r4, r5, r6, r7
        luma_hv_8b_hrow8 \r_new
        vvc_hv_v8_8px   v1, v\r0, v\r1, v\r2, v\r3, v\r4, v\r5, v\r6, v\r7
        rshrn           v28.4h, v28.4s, #12
        rshrn2          v28.8h, v29.4s, #12
        sqxtun          v28.8b, v28.8h
        str             d28, [x0]
        add             x0, x0, x1
        subs            w4, w4, #1
.endm

function ff_vvc_put_uni_luma_hv4_8_neon, export=1
        ldr             d0, [x5]
        ldr             d1, [x6]
        sxtl            v0.8h, v0.8b
        sxtl            v1.8h, v1.8b
        sub             x2, x2, x3, lsl #1
        sub             x2, x2, x3
        sub             x2, x2, #3
        luma_hv_8b_hrow4 16
        luma_hv_8b_hrow4 17
        luma_hv_8b_hrow4 18
        luma_hv_8b_hrow4 19
        luma_hv_8b_hrow4 20
        luma_hv_8b_hrow4 21
        luma_hv_8b_hrow4 22
1:
        luma_hv_uni_8b_step4 23, 16, 17, 18, 19, 20, 21, 22, 23
        b.eq            2f
        luma_hv_uni_8b_step4 16, 17, 18, 19, 20, 21, 22, 23, 16
        b.eq            2f
        luma_hv_uni_8b_step4 17, 18, 19, 20, 21, 22, 23, 16, 17
        b.eq            2f
        luma_hv_uni_8b_step4 18, 19, 20, 21, 22, 23, 16, 17, 18
        b.eq            2f
        luma_hv_uni_8b_step4 19, 20, 21, 22, 23, 16, 17, 18, 19
        b.eq            2f
        luma_hv_uni_8b_step4 20, 21, 22, 23, 16, 17, 18, 19, 20
        b.eq            2f
        luma_hv_uni_8b_step4 21, 22, 23, 16, 17, 18, 19, 20, 21
        b.eq            2f
        luma_hv_uni_8b_step4 22, 23, 16, 17, 18, 19, 20, 21, 22
        b.ne            1b
2:
        ret
endfunc

function ff_vvc_put_uni_luma_hv_x8_8_neon, export=1
        ldr             d0, [x5]
        ldr             d1, [x6]
        sxtl            v0.8h, v0.8b
        sxtl            v1.8h, v1.8b
        sub             x2, x2, x3, lsl #1
        sub             x2, x2, x3
        sub             x2, x2, #3
        mov             x8, x0
        mov             x9, x2
        mov             w10, w4
10:
        luma_hv_8b_hrow8 16
        luma_hv_8b_hrow8 17
        luma_hv_8b_hrow8 18
        luma_hv_8b_hrow8 19
        luma_hv_8b_hrow8 20
        luma_hv_8b_hrow8 21
        luma_hv_8b_hrow8 22
11:
        luma_hv_uni_8b_step8 23, 16, 17, 18, 19, 20, 21, 22, 23
        b.eq            12f
        luma_hv_uni_8b_step8 16, 17, 18, 19, 20, 21, 22, 23, 16
        b.eq            12f
        luma_hv_uni_8b_step8 17, 18, 19, 20, 21, 22, 23, 16, 17
        b.eq            12f
        luma_hv_uni_8b_step8 18, 19, 20, 21, 22, 23, 16, 17, 18
        b.eq            12f
        luma_hv_uni_8b_step8 19, 20, 21, 22, 23, 16, 17, 18, 19
        b.eq            12f
        luma_hv_uni_8b_step8 20, 21, 22, 23, 16, 17, 18, 19, 20
        b.eq            12f
        luma_hv_uni_8b_step8 21, 22, 23, 16, 17, 18, 19, 20, 21
        b.eq            12f
        luma_hv_uni_8b_step8 22, 23, 16, 17, 18, 19, 20, 21, 22
        b.ne            11b
12:
        subs            w7, w7, #8
        b.eq            19f
        add             x8, x8, #8
        add             x9, x9, #8
        mov             x0, x8
        mov             x2, x9
        mov             w4, w10
        b               10b
19:
        ret
endfunc

/* ============================================================================
 * 3. 10-BIT FILTERED MC (16-bit biased src' = src - 512, proven overflow-free
 *    across all 112 VVC luma and 96 VVC chroma filter rows!)
 * ============================================================================ */

// 10-bit 8-tap 16-bit 3-accumulator filter on 8 biased pixels (r0..r7 in [-512, 511])
// Partition: A={0,1,2,5}, B={3,6}, C={4,7}. Outputs 32-bit biased sum in v31.4s, v29.4s.
.macro luma10_sum8 f, r0, r1, r2, r3, r4, r5, r6, r7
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
.endm

// 10-bit 8-tap 3-accum on 4 biased pixels -> 32-bit biased sum in v31.4s.
.macro luma10_sum4 f, r0, r1, r2, r3, r4, r5, r6, r7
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
.endm

// 10-bit 8-tap H filter on biased v24, v25 -> 32-bit biased sum in v31.4s, v29.4s.
.macro luma10_h_sum8
        ext             v26.16b, v24.16b, v25.16b, #6   // tap 3
        ext             v27.16b, v24.16b, v25.16b, #8   // tap 4
        mul             v28.8h,  v24.8h,  v0.h[0]
        mul             v29.8h,  v26.8h,  v0.h[3]
        mul             v30.8h,  v27.8h,  v0.h[4]
        ext             v26.16b, v24.16b, v25.16b, #2   // tap 1
        ext             v27.16b, v24.16b, v25.16b, #12  // tap 6
        mla             v28.8h,  v26.8h,  v0.h[1]
        mla             v29.8h,  v27.8h,  v0.h[6]
        ext             v26.16b, v24.16b, v25.16b, #4   // tap 2
        ext             v27.16b, v24.16b, v25.16b, #14  // tap 7
        mla             v28.8h,  v26.8h,  v0.h[2]
        mla             v30.8h,  v27.8h,  v0.h[7]
        ext             v26.16b, v24.16b, v25.16b, #10  // tap 5
        mla             v28.8h,  v26.8h,  v0.h[5]
        saddl           v31.4s,  v28.4h,  v29.4h
        saddl2          v29.4s,  v28.8h,  v29.8h
        saddw           v31.4s,  v31.4s,  v30.4h
        saddw2          v29.4s,  v29.4s,  v30.8h
.endm

.macro luma10_h_sum4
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
.endm

// 10-bit 4-tap 2-accum on 8 biased pixels (A={0,2}, B={1,3}) -> 32-bit biased sum in v31.4s, v29.4s
.macro chroma10_sum8 f, r0, r1, r2, r3
        mul             v28.8h, \r0\().8h, \f\().h[0]
        mul             v29.8h, \r1\().8h, \f\().h[1]
        mla             v28.8h, \r2\().8h, \f\().h[2]
        mla             v29.8h, \r3\().8h, \f\().h[3]
        saddl           v31.4s, v28.4h, v29.4h
        saddl2          v29.4s, v28.8h, v29.8h
.endm

.macro chroma10_sum4 f, r0, r1, r2, r3
        mul             v28.4h, \r0\().4h, \f\().h[0]
        mul             v29.4h, \r1\().4h, \f\().h[1]
        mla             v28.4h, \r2\().4h, \f\().h[2]
        mla             v29.4h, \r3\().4h, \f\().h[3]
        saddl           v31.4s, v28.4h, v29.4h
.endm

.macro chroma10_h_sum8
        ext             v26.16b, v24.16b, v25.16b, #2   // tap 1
        ext             v27.16b, v24.16b, v25.16b, #4   // tap 2
        mul             v28.8h,  v24.8h,  v0.h[0]
        mul             v29.8h,  v26.8h,  v0.h[1]
        ext             v26.16b, v24.16b, v25.16b, #6   // tap 3
        mla             v28.8h,  v27.8h,  v0.h[2]
        mla             v29.8h,  v26.8h,  v0.h[3]
        saddl           v31.4s,  v28.4h,  v29.4h
        saddl2          v29.4s,  v28.8h,  v29.8h
.endm

.macro chroma10_h_sum4
        ext             v26.8b, v24.8b, v25.8b, #2
        ext             v27.8b, v24.8b, v25.8b, #4
        mul             v28.4h, v24.4h, v0.h[0]
        mul             v29.4h, v26.4h, v0.h[1]
        ext             v26.8b, v24.8b, v25.8b, #6
        mla             v28.4h, v27.4h, v0.h[2]
        mla             v29.4h, v26.4h, v0.h[3]
        saddl           v31.4s, v28.4h, v29.4h
.endm

// Epilogues for 10-bit 1D biased sum (v31.4s, v29.4s):
//   put: (raw' >> 2) + 8192
//   uni: ((raw' + 32) >> 6) + 512 -> clip [0..1023]
.macro epilogue_1d_10_8 mode, dst_ptr, dst_inc
.ifc \mode, put
        movi            v30.8h, #0x20, lsl #8       // 8192
        shrn            v28.4h, v31.4s, #2
        shrn2           v28.8h, v29.4s, #2
        add             v28.8h, v28.8h, v30.8h
.else
        rshrn           v28.4h, v31.4s, #6
        rshrn2          v28.8h, v29.4s, #6
        add             v28.8h, v28.8h, v7.8h       // +512
        smax            v28.8h, v28.8h, v5.8h
        smin            v28.8h, v28.8h, v6.8h
.endif
        st1             {v28.8h}, [\dst_ptr], \dst_inc
.endm

.macro epilogue_1d_10_4 mode, dst_ptr, dst_inc, is_w2=0
.ifc \mode, put
        movi            v30.4h, #0x20, lsl #8
        shrn            v28.4h, v31.4s, #2
        add             v28.4h, v28.4h, v30.4h
.else
        rshrn           v28.4h, v31.4s, #6
        add             v28.4h, v28.4h, v7.4h
        smax            v28.4h, v28.4h, v5.4h
        smin            v28.4h, v28.4h, v6.4h
.endif
.if \is_w2
        str             s28, [\dst_ptr]
        add             \dst_ptr, \dst_ptr, \dst_inc
.else
        st1             {v28.4h}, [\dst_ptr], \dst_inc
.endif
.endm

// Epilogues for 10-bit 2D HV biased sum (v28.4s, v29.4s):
//   put: (raw_v' >> 6) + 8192
//   uni: ((raw_v' + 512) >> 10) + 512 -> clip [0..1023]
.macro epilogue_hv_10_8 mode, dst_ptr, dst_inc
.ifc \mode, put
        movi            v30.8h, #0x20, lsl #8
        shrn            v28.4h, v28.4s, #6
        shrn2           v28.8h, v29.4s, #6
        add             v28.8h, v28.8h, v30.8h
.else
        rshrn           v28.4h, v28.4s, #10
        rshrn2          v28.8h, v29.4s, #10
        add             v28.8h, v28.8h, v7.8h
        smax            v28.8h, v28.8h, v5.8h
        smin            v28.8h, v28.8h, v6.8h
.endif
        st1             {v28.8h}, [\dst_ptr], \dst_inc
.endm

.macro epilogue_hv_10_4 mode, dst_ptr, dst_inc, is_w2=0
.ifc \mode, put
        movi            v30.4h, #0x20, lsl #8
        shrn            v28.4h, v28.4s, #6
        add             v28.4h, v28.4h, v30.4h
.else
        rshrn           v28.4h, v28.4s, #10
        add             v28.4h, v28.4h, v7.4h
        smax            v28.4h, v28.4h, v5.4h
        smin            v28.4h, v28.4h, v6.4h
.endif
.if \is_w2
        str             s28, [\dst_ptr]
        add             \dst_ptr, \dst_ptr, \dst_inc
.else
        st1             {v28.4h}, [\dst_ptr], \dst_inc
.endif
.endm

// ---- 10-bit Luma H (put w=4; put_uni w=4,8,x8) ----

.macro luma_h4_10 mode
        vvc_mc_prolog   \mode, 10
        ldr             d0, [x5]
        sxtl            v0.8h, v0.8b
        movi            v7.8h, #0x02, lsl #8        // 512
        sub             x2, x2, #6
1:
        ldr             q24, [x2]
        ldr             d25, [x2, #14]
        add             x2, x2, x3
        ext             v25.8b, v25.8b, v25.8b, #2
        sub             v24.8h, v24.8h, v7.8h
        sub             v25.4h, v25.4h, v7.4h
        luma10_h_sum4
        epilogue_1d_10_4 \mode, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
.endm

function ff_vvc_put_luma_h4_10_neon, export=1
        luma_h4_10      put
endfunc

function ff_vvc_put_uni_luma_h4_10_neon, export=1
        luma_h4_10      uni
endfunc

function ff_vvc_put_uni_luma_h8_10_neon, export=1
        vvc_mc_prolog   uni, 10
        ldr             d0, [x5]
        sxtl            v0.8h, v0.8b
        movi            v7.8h, #0x02, lsl #8
        sub             x2, x2, #6
1:
        ldr             q24, [x2]
        ldr             q25, [x2, #14]
        add             x2, x2, x3
        ext             v25.16b, v25.16b, v25.16b, #2
        sub             v24.8h, v24.8h, v7.8h
        sub             v25.8h, v25.8h, v7.8h
        luma10_h_sum8
        epilogue_1d_10_8 uni, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_vvc_put_uni_luma_h_x8_10_neon, export=1
        vvc_mc_prolog   uni, 10
        ldr             d0, [x5]
        sxtl            v0.8h, v0.8b
        movi            v7.8h, #0x02, lsl #8
        sub             x2, x2, #6
        uxtw            x10, w7
        sub             x1, x1, x10, lsl #1
1:
        mov             x9, x2
        add             x2, x2, x3
        mov             w8, w7
        ldr             q24, [x9]
        sub             v24.8h, v24.8h, v7.8h
2:
        subs            w8, w8, #8
        b.eq            3f
        ldr             q25, [x9, #16]
        add             x9, x9, #16
        sub             v25.8h, v25.8h, v7.8h
        luma10_h_sum8
        epilogue_1d_10_8 uni, x0, #16
        mov             v24.16b, v25.16b
        b               2b
3:
        ldr             q25, [x9, #14]
        ext             v25.16b, v25.16b, v25.16b, #2
        sub             v25.8h, v25.8h, v7.8h
        luma10_h_sum8
        epilogue_1d_10_8 uni, x0, #16
        add             x0, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

// ---- 10-bit Luma put_uni V (w=4, x8) ----

.macro luma_v_uni_10_step4 r_new, r0, r1, r2, r3, r4, r5, r6, r7
        ldr             d\r_new, [x2]
        add             x2, x2, x3
        sub             v\r_new\().4h, v\r_new\().4h, v7.4h
        luma10_sum4     v1, v\r0, v\r1, v\r2, v\r3, v\r4, v\r5, v\r6, v\r7
        epilogue_1d_10_4 uni, x0, x1
        subs            w4, w4, #1
.endm

.macro luma_v_uni_10_step8 r_new, r0, r1, r2, r3, r4, r5, r6, r7
        ldr             q\r_new, [x2]
        add             x2, x2, x3
        sub             v\r_new\().8h, v\r_new\().8h, v7.8h
        luma10_sum8     v1, v\r0, v\r1, v\r2, v\r3, v\r4, v\r5, v\r6, v\r7
        epilogue_1d_10_8 uni, x0, x1
        subs            w4, w4, #1
.endm

function ff_vvc_put_uni_luma_v4_10_neon, export=1
        vvc_mc_prolog   uni, 10
        ldr             d1, [x6]
        sxtl            v1.8h, v1.8b
        movi            v7.8h, #0x02, lsl #8
        sub             x2, x2, x3, lsl #1
        sub             x2, x2, x3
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
1:
        luma_v_uni_10_step4 23, 16, 17, 18, 19, 20, 21, 22, 23
        b.eq            2f
        luma_v_uni_10_step4 16, 17, 18, 19, 20, 21, 22, 23, 16
        b.eq            2f
        luma_v_uni_10_step4 17, 18, 19, 20, 21, 22, 23, 16, 17
        b.eq            2f
        luma_v_uni_10_step4 18, 19, 20, 21, 22, 23, 16, 17, 18
        b.eq            2f
        luma_v_uni_10_step4 19, 20, 21, 22, 23, 16, 17, 18, 19
        b.eq            2f
        luma_v_uni_10_step4 20, 21, 22, 23, 16, 17, 18, 19, 20
        b.eq            2f
        luma_v_uni_10_step4 21, 22, 23, 16, 17, 18, 19, 20, 21
        b.eq            2f
        luma_v_uni_10_step4 22, 23, 16, 17, 18, 19, 20, 21, 22
        b.ne            1b
2:
        ret
endfunc

function ff_vvc_put_uni_luma_v_x8_10_neon, export=1
        vvc_mc_prolog   uni, 10
        ldr             d1, [x6]
        sxtl            v1.8h, v1.8b
        movi            v7.8h, #0x02, lsl #8
        sub             x2, x2, x3, lsl #1
        sub             x2, x2, x3
        mov             x8, x0
        mov             x9, x2
        mov             w10, w4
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
        luma_v_uni_10_step8 23, 16, 17, 18, 19, 20, 21, 22, 23
        b.eq            12f
        luma_v_uni_10_step8 16, 17, 18, 19, 20, 21, 22, 23, 16
        b.eq            12f
        luma_v_uni_10_step8 17, 18, 19, 20, 21, 22, 23, 16, 17
        b.eq            12f
        luma_v_uni_10_step8 18, 19, 20, 21, 22, 23, 16, 17, 18
        b.eq            12f
        luma_v_uni_10_step8 19, 20, 21, 22, 23, 16, 17, 18, 19
        b.eq            12f
        luma_v_uni_10_step8 20, 21, 22, 23, 16, 17, 18, 19, 20
        b.eq            12f
        luma_v_uni_10_step8 21, 22, 23, 16, 17, 18, 19, 20, 21
        b.eq            12f
        luma_v_uni_10_step8 22, 23, 16, 17, 18, 19, 20, 21, 22
        b.ne            11b
12:
        subs            w7, w7, #8
        b.eq            19f
        add             x8, x8, #16
        add             x9, x9, #16
        mov             x0, x8
        mov             x2, x9
        mov             w4, w10
        b               10b
19:
        ret
endfunc

// ---- 10-bit Luma HV (put w=4; put_uni w=4, x8) ----

.macro luma_hv10_hrow4 dst_r
        ldr             q24, [x2]
        ldr             d25, [x2, #14]
        add             x2, x2, x3
        ext             v25.8b, v25.8b, v25.8b, #2
        sub             v24.8h, v24.8h, v7.8h
        sub             v25.4h, v25.4h, v7.4h
        luma10_h_sum4
        shrn            v\dst_r\().4h, v31.4s, #2
.endm

.macro luma_hv10_hrow8 dst_r
        ldr             q24, [x2]
        ldr             q25, [x2, #14]
        add             x2, x2, x3
        ext             v25.16b, v25.16b, v25.16b, #2
        sub             v24.8h, v24.8h, v7.8h
        sub             v25.8h, v25.8h, v7.8h
        luma10_h_sum8
        shrn            v\dst_r\().4h, v31.4s, #2
        shrn2           v\dst_r\().8h, v29.4s, #2
.endm

.macro luma_hv10_step4 mode, r_new, r0, r1, r2, r3, r4, r5, r6, r7
        luma_hv10_hrow4 \r_new
        vvc_hv_v8_4px   v1, v\r0, v\r1, v\r2, v\r3, v\r4, v\r5, v\r6, v\r7
        epilogue_hv_10_4 \mode, x0, x1
        subs            w4, w4, #1
.endm

.macro luma_hv10_step8 mode, r_new, r0, r1, r2, r3, r4, r5, r6, r7
        luma_hv10_hrow8 \r_new
        vvc_hv_v8_8px   v1, v\r0, v\r1, v\r2, v\r3, v\r4, v\r5, v\r6, v\r7
        epilogue_hv_10_8 \mode, x0, x1
        subs            w4, w4, #1
.endm

.macro luma_hv4_10 mode
        vvc_mc_prolog   \mode, 10
        ldr             d0, [x5]
        ldr             d1, [x6]
        sxtl            v0.8h, v0.8b
        sxtl            v1.8h, v1.8b
        movi            v7.8h, #0x02, lsl #8
        sub             x2, x2, x3, lsl #1
        sub             x2, x2, x3
        sub             x2, x2, #6
        luma_hv10_hrow4 16
        luma_hv10_hrow4 17
        luma_hv10_hrow4 18
        luma_hv10_hrow4 19
        luma_hv10_hrow4 20
        luma_hv10_hrow4 21
        luma_hv10_hrow4 22
1:
        luma_hv10_step4 \mode, 23, 16, 17, 18, 19, 20, 21, 22, 23
        b.eq            2f
        luma_hv10_step4 \mode, 16, 17, 18, 19, 20, 21, 22, 23, 16
        b.eq            2f
        luma_hv10_step4 \mode, 17, 18, 19, 20, 21, 22, 23, 16, 17
        b.eq            2f
        luma_hv10_step4 \mode, 18, 19, 20, 21, 22, 23, 16, 17, 18
        b.eq            2f
        luma_hv10_step4 \mode, 19, 20, 21, 22, 23, 16, 17, 18, 19
        b.eq            2f
        luma_hv10_step4 \mode, 20, 21, 22, 23, 16, 17, 18, 19, 20
        b.eq            2f
        luma_hv10_step4 \mode, 21, 22, 23, 16, 17, 18, 19, 20, 21
        b.eq            2f
        luma_hv10_step4 \mode, 22, 23, 16, 17, 18, 19, 20, 21, 22
        b.ne            1b
2:
        ret
.endm

function ff_vvc_put_luma_hv4_10_neon, export=1
        luma_hv4_10     put
endfunc

function ff_vvc_put_uni_luma_hv4_10_neon, export=1
        luma_hv4_10     uni
endfunc

function ff_vvc_put_uni_luma_hv_x8_10_neon, export=1
        vvc_mc_prolog   uni, 10
        ldr             d0, [x5]
        ldr             d1, [x6]
        sxtl            v0.8h, v0.8b
        sxtl            v1.8h, v1.8b
        movi            v7.8h, #0x02, lsl #8
        sub             x2, x2, x3, lsl #1
        sub             x2, x2, x3
        sub             x2, x2, #6
        mov             x8, x0
        mov             x9, x2
        mov             w10, w4
10:
        luma_hv10_hrow8 16
        luma_hv10_hrow8 17
        luma_hv10_hrow8 18
        luma_hv10_hrow8 19
        luma_hv10_hrow8 20
        luma_hv10_hrow8 21
        luma_hv10_hrow8 22
11:
        luma_hv10_step8 uni, 23, 16, 17, 18, 19, 20, 21, 22, 23
        b.eq            12f
        luma_hv10_step8 uni, 16, 17, 18, 19, 20, 21, 22, 23, 16
        b.eq            12f
        luma_hv10_step8 uni, 17, 18, 19, 20, 21, 22, 23, 16, 17
        b.eq            12f
        luma_hv10_step8 uni, 18, 19, 20, 21, 22, 23, 16, 17, 18
        b.eq            12f
        luma_hv10_step8 uni, 19, 20, 21, 22, 23, 16, 17, 18, 19
        b.eq            12f
        luma_hv10_step8 uni, 20, 21, 22, 23, 16, 17, 18, 19, 20
        b.eq            12f
        luma_hv10_step8 uni, 21, 22, 23, 16, 17, 18, 19, 20, 21
        b.eq            12f
        luma_hv10_step8 uni, 22, 23, 16, 17, 18, 19, 20, 21, 22
        b.ne            11b
12:
        subs            w7, w7, #8
        b.eq            19f
        add             x8, x8, #16
        add             x9, x9, #16
        mov             x0, x8
        mov             x2, x9
        mov             w4, w10
        b               10b
19:
        ret
endfunc

// ---- 10-bit Chroma H (put w=2,4; put_uni w=2,4,8,x8) ----

.macro chroma_h2_10 mode
        vvc_mc_prolog   \mode, 10
        ldr             s0, [x5]
        sxtl            v0.8h, v0.8b
        movi            v7.8h, #0x02, lsl #8
        sub             x2, x2, #2
1:
        ldr             d24, [x2]
        ldrh            w9, [x2, #8]
        add             x2, x2, x3
        ins             v25.h[0], w9
        sub             v24.4h, v24.4h, v7.4h
        sub             v25.4h, v25.4h, v7.4h
        chroma10_h_sum4
        epilogue_1d_10_4 \mode, x0, x1, 1
        subs            w4, w4, #1
        b.ne            1b
        ret
.endm

.macro chroma_h4_10 mode
        vvc_mc_prolog   \mode, 10
        ldr             s0, [x5]
        sxtl            v0.8h, v0.8b
        movi            v7.8h, #0x02, lsl #8
        sub             x2, x2, #2
1:
        ldr             d24, [x2]
        ldr             d25, [x2, #6]
        add             x2, x2, x3
        ext             v25.8b, v25.8b, v25.8b, #2
        sub             v24.4h, v24.4h, v7.4h
        sub             v25.4h, v25.4h, v7.4h
        chroma10_h_sum4
        epilogue_1d_10_4 \mode, x0, x1, 0
        subs            w4, w4, #1
        b.ne            1b
        ret
.endm

function ff_vvc_put_chroma_h2_10_neon, export=1
        chroma_h2_10    put
endfunc

function ff_vvc_put_chroma_h4_10_neon, export=1
        chroma_h4_10    put
endfunc

function ff_vvc_put_uni_chroma_h2_10_neon, export=1
        chroma_h2_10    uni
endfunc

function ff_vvc_put_uni_chroma_h4_10_neon, export=1
        chroma_h4_10    uni
endfunc

function ff_vvc_put_uni_chroma_h8_10_neon, export=1
        vvc_mc_prolog   uni, 10
        ldr             s0, [x5]
        sxtl            v0.8h, v0.8b
        movi            v7.8h, #0x02, lsl #8
        sub             x2, x2, #2
1:
        ldr             q24, [x2]
        ldr             d25, [x2, #14]
        add             x2, x2, x3
        ext             v25.8b, v25.8b, v25.8b, #2
        sub             v24.8h, v24.8h, v7.8h
        sub             v25.4h, v25.4h, v7.4h
        chroma10_h_sum8
        epilogue_1d_10_8 uni, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_vvc_put_uni_chroma_h_x8_10_neon, export=1
        vvc_mc_prolog   uni, 10
        ldr             s0, [x5]
        sxtl            v0.8h, v0.8b
        movi            v7.8h, #0x02, lsl #8
        sub             x2, x2, #2
        uxtw            x10, w7
        sub             x1, x1, x10, lsl #1
1:
        mov             x9, x2
        add             x2, x2, x3
        mov             w8, w7
        ldr             q24, [x9]
        sub             v24.8h, v24.8h, v7.8h
2:
        subs            w8, w8, #8
        b.eq            3f
        ldr             q25, [x9, #16]
        add             x9, x9, #16
        sub             v25.8h, v25.8h, v7.8h
        chroma10_h_sum8
        epilogue_1d_10_8 uni, x0, #16
        mov             v24.16b, v25.16b
        b               2b
3:
        ldr             d25, [x9, #14]
        ext             v25.8b, v25.8b, v25.8b, #2
        sub             v25.4h, v25.4h, v7.4h
        chroma10_h_sum8
        epilogue_1d_10_8 uni, x0, #16
        add             x0, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

// ---- 10-bit Chroma V (put w=2; put_uni w=2,4,x8) ----

.macro chroma_v10_step4 mode, r_new, r0, r1, r2, r3, is_w2
.if \is_w2
        ldr             s\r_new, [x2]
.else
        ldr             d\r_new, [x2]
.endif
        add             x2, x2, x3
        sub             v\r_new\().4h, v\r_new\().4h, v7.4h
        chroma10_sum4   v1, v\r0, v\r1, v\r2, v\r3
        epilogue_1d_10_4 \mode, x0, x1, \is_w2
        subs            w4, w4, #1
.endm

.macro chroma_v10_step8 mode, r_new, r0, r1, r2, r3
        ldr             q\r_new, [x2]
        add             x2, x2, x3
        sub             v\r_new\().8h, v\r_new\().8h, v7.8h
        chroma10_sum8   v1, v\r0, v\r1, v\r2, v\r3
        epilogue_1d_10_8 \mode, x0, x1
        subs            w4, w4, #1
.endm

.macro chroma_v2_10 mode
        vvc_mc_prolog   \mode, 10
        ldr             s1, [x6]
        sxtl            v1.8h, v1.8b
        movi            v7.8h, #0x02, lsl #8
        sub             x2, x2, x3
        ldr             s16, [x2]
        add             x2, x2, x3
        sub             v16.4h, v16.4h, v7.4h
        ldr             s17, [x2]
        add             x2, x2, x3
        sub             v17.4h, v17.4h, v7.4h
        ldr             s18, [x2]
        add             x2, x2, x3
        sub             v18.4h, v18.4h, v7.4h
1:
        chroma_v10_step4 \mode, 19, 16, 17, 18, 19, 1
        b.eq            2f
        chroma_v10_step4 \mode, 16, 17, 18, 19, 16, 1
        b.eq            2f
        chroma_v10_step4 \mode, 17, 18, 19, 16, 17, 1
        b.eq            2f
        chroma_v10_step4 \mode, 18, 19, 16, 17, 18, 1
        b.ne            1b
2:
        ret
.endm

function ff_vvc_put_chroma_v2_10_neon, export=1
        chroma_v2_10    put
endfunc

function ff_vvc_put_uni_chroma_v2_10_neon, export=1
        chroma_v2_10    uni
endfunc

function ff_vvc_put_uni_chroma_v4_10_neon, export=1
        vvc_mc_prolog   uni, 10
        ldr             s1, [x6]
        sxtl            v1.8h, v1.8b
        movi            v7.8h, #0x02, lsl #8
        sub             x2, x2, x3
        ldr             d16, [x2]
        add             x2, x2, x3
        sub             v16.4h, v16.4h, v7.4h
        ldr             d17, [x2]
        add             x2, x2, x3
        sub             v17.4h, v17.4h, v7.4h
        ldr             d18, [x2]
        add             x2, x2, x3
        sub             v18.4h, v18.4h, v7.4h
1:
        chroma_v10_step4 uni, 19, 16, 17, 18, 19, 0
        b.eq            2f
        chroma_v10_step4 uni, 16, 17, 18, 19, 16, 0
        b.eq            2f
        chroma_v10_step4 uni, 17, 18, 19, 16, 17, 0
        b.eq            2f
        chroma_v10_step4 uni, 18, 19, 16, 17, 18, 0
        b.ne            1b
2:
        ret
endfunc

function ff_vvc_put_uni_chroma_v_x8_10_neon, export=1
        vvc_mc_prolog   uni, 10
        ldr             s1, [x6]
        sxtl            v1.8h, v1.8b
        movi            v7.8h, #0x02, lsl #8
        sub             x2, x2, x3
        mov             x8, x0
        mov             x9, x2
        mov             w10, w4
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
        chroma_v10_step8 uni, 19, 16, 17, 18, 19
        b.eq            12f
        chroma_v10_step8 uni, 16, 17, 18, 19, 16
        b.eq            12f
        chroma_v10_step8 uni, 17, 18, 19, 16, 17
        b.eq            12f
        chroma_v10_step8 uni, 18, 19, 16, 17, 18
        b.ne            11b
12:
        subs            w7, w7, #8
        b.eq            19f
        add             x8, x8, #16
        add             x9, x9, #16
        mov             x0, x8
        mov             x2, x9
        mov             w4, w10
        b               10b
19:
        ret
endfunc

// ---- 10-bit Chroma HV (put w=2,4; put_uni w=2,4,x8) ----

.macro chroma_hv10_hrow2 dst_r
        ldr             d24, [x2]
        ldrh            w12, [x2, #8]
        add             x2, x2, x3
        ins             v25.h[0], w12
        sub             v24.4h, v24.4h, v7.4h
        sub             v25.4h, v25.4h, v7.4h
        chroma10_h_sum4
        shrn            v\dst_r\().4h, v31.4s, #2
.endm

.macro chroma_hv10_hrow4 dst_r
        ldr             d24, [x2]
        ldr             d25, [x2, #6]
        add             x2, x2, x3
        ext             v25.8b, v25.8b, v25.8b, #2
        sub             v24.4h, v24.4h, v7.4h
        sub             v25.4h, v25.4h, v7.4h
        chroma10_h_sum4
        shrn            v\dst_r\().4h, v31.4s, #2
.endm

.macro chroma_hv10_hrow8 dst_r
        ldr             q24, [x2]
        ldr             d25, [x2, #14]
        add             x2, x2, x3
        ext             v25.8b, v25.8b, v25.8b, #2
        sub             v24.8h, v24.8h, v7.8h
        sub             v25.4h, v25.4h, v7.4h
        chroma10_h_sum8
        shrn            v\dst_r\().4h, v31.4s, #2
        shrn2           v\dst_r\().8h, v29.4s, #2
.endm

.macro chroma_hv10_step4 mode, r_new, r0, r1, r2, r3, is_w2
.if \is_w2
        chroma_hv10_hrow2 \r_new
.else
        chroma_hv10_hrow4 \r_new
.endif
        vvc_hv_v4_4px   v1, v\r0, v\r1, v\r2, v\r3
        epilogue_hv_10_4 \mode, x0, x1, \is_w2
        subs            w4, w4, #1
.endm

.macro chroma_hv10_step8 mode, r_new, r0, r1, r2, r3
        chroma_hv10_hrow8 \r_new
        vvc_hv_v4_8px   v1, v\r0, v\r1, v\r2, v\r3
        epilogue_hv_10_8 \mode, x0, x1
        subs            w4, w4, #1
.endm

.macro chroma_hv_small_10 mode, is_w2
        vvc_mc_prolog   \mode, 10
        ldr             s0, [x5]
        ldr             s1, [x6]
        sxtl            v0.8h, v0.8b
        sxtl            v1.8h, v1.8b
        movi            v7.8h, #0x02, lsl #8
        sub             x2, x2, x3
        sub             x2, x2, #2
.if \is_w2
        chroma_hv10_hrow2 16
        chroma_hv10_hrow2 17
        chroma_hv10_hrow2 18
.else
        chroma_hv10_hrow4 16
        chroma_hv10_hrow4 17
        chroma_hv10_hrow4 18
.endif
1:
        chroma_hv10_step4 \mode, 19, 16, 17, 18, 19, \is_w2
        b.eq            2f
        chroma_hv10_step4 \mode, 16, 17, 18, 19, 16, \is_w2
        b.eq            2f
        chroma_hv10_step4 \mode, 17, 18, 19, 16, 17, \is_w2
        b.eq            2f
        chroma_hv10_step4 \mode, 18, 19, 16, 17, 18, \is_w2
        b.ne            1b
2:
        ret
.endm

function ff_vvc_put_chroma_hv2_10_neon, export=1
        chroma_hv_small_10 put, 1
endfunc

function ff_vvc_put_chroma_hv4_10_neon, export=1
        chroma_hv_small_10 put, 0
endfunc

function ff_vvc_put_uni_chroma_hv2_10_neon, export=1
        chroma_hv_small_10 uni, 1
endfunc

function ff_vvc_put_uni_chroma_hv4_10_neon, export=1
        chroma_hv_small_10 uni, 0
endfunc

function ff_vvc_put_uni_chroma_hv_x8_10_neon, export=1
        vvc_mc_prolog   uni, 10
        ldr             s0, [x5]
        ldr             s1, [x6]
        sxtl            v0.8h, v0.8b
        sxtl            v1.8h, v1.8b
        movi            v7.8h, #0x02, lsl #8
        sub             x2, x2, x3
        sub             x2, x2, #2
        mov             x8, x0
        mov             x9, x2
        mov             w10, w4
10:
        chroma_hv10_hrow8 16
        chroma_hv10_hrow8 17
        chroma_hv10_hrow8 18
11:
        chroma_hv10_step8 uni, 19, 16, 17, 18, 19
        b.eq            12f
        chroma_hv10_step8 uni, 16, 17, 18, 19, 16
        b.eq            12f
        chroma_hv10_step8 uni, 17, 18, 19, 16, 17
        b.eq            12f
        chroma_hv10_step8 uni, 18, 19, 16, 17, 18
        b.ne            11b
12:
        subs            w7, w7, #8
        b.eq            19f
        add             x8, x8, #16
        add             x9, x9, #16
        mov             x0, x8
        mov             x2, x9
        mov             w4, w10
        b               10b
19:
        ret
endfunc

/* ============================================================================
 * 4. 12-BIT FILTERED MC (32-bit unbiased dual-accum smull/smlal, overflow-free)
 * ============================================================================ */

// 12-bit 8-tap H filter on unbiased v24, v25 -> 32-bit sum in v28.4s, v29.4s
.macro luma12_h_sum8
        ext             v26.16b, v24.16b, v25.16b, #2
        ext             v27.16b, v24.16b, v25.16b, #4
        smull           v28.4s, v24.4h, v0.h[0]
        smull2          v29.4s, v24.8h, v0.h[0]
        smull           v30.4s, v26.4h, v0.h[1]
        smull2          v31.4s, v26.8h, v0.h[1]
        smlal           v28.4s, v27.4h, v0.h[2]
        smlal2          v29.4s, v27.8h, v0.h[2]
        ext             v26.16b, v24.16b, v25.16b, #6
        ext             v27.16b, v24.16b, v25.16b, #8
        smlal           v30.4s, v26.4h, v0.h[3]
        smlal2          v31.4s, v26.8h, v0.h[3]
        smlal           v28.4s, v27.4h, v0.h[4]
        smlal2          v29.4s, v27.8h, v0.h[4]
        ext             v26.16b, v24.16b, v25.16b, #10
        ext             v27.16b, v24.16b, v25.16b, #12
        smlal           v30.4s, v26.4h, v0.h[5]
        smlal2          v31.4s, v26.8h, v0.h[5]
        smlal           v28.4s, v27.4h, v0.h[6]
        smlal2          v29.4s, v27.8h, v0.h[6]
        ext             v26.16b, v24.16b, v25.16b, #14
        smlal           v30.4s, v26.4h, v0.h[7]
        smlal2          v31.4s, v26.8h, v0.h[7]
        add             v28.4s, v28.4s, v30.4s
        add             v29.4s, v29.4s, v31.4s
.endm

.macro luma12_h_sum4
        ext             v26.16b, v24.16b, v25.16b, #2
        ext             v27.16b, v24.16b, v25.16b, #4
        smull           v28.4s, v24.4h, v0.h[0]
        smull           v30.4s, v26.4h, v0.h[1]
        smlal           v28.4s, v27.4h, v0.h[2]
        ext             v26.16b, v24.16b, v25.16b, #6
        ext             v27.16b, v24.16b, v25.16b, #8
        smlal           v30.4s, v26.4h, v0.h[3]
        smlal           v28.4s, v27.4h, v0.h[4]
        ext             v26.16b, v24.16b, v25.16b, #10
        ext             v27.16b, v24.16b, v25.16b, #12
        smlal           v30.4s, v26.4h, v0.h[5]
        smlal           v28.4s, v27.4h, v0.h[6]
        ext             v26.16b, v24.16b, v25.16b, #14
        smlal           v30.4s, v26.4h, v0.h[7]
        add             v28.4s, v28.4s, v30.4s
.endm

.macro chroma12_h_sum8
        ext             v26.16b, v24.16b, v25.16b, #2
        ext             v27.16b, v24.16b, v25.16b, #4
        smull           v28.4s, v24.4h, v0.h[0]
        smull2          v29.4s, v24.8h, v0.h[0]
        smull           v30.4s, v26.4h, v0.h[1]
        smull2          v31.4s, v26.8h, v0.h[1]
        ext             v26.16b, v24.16b, v25.16b, #6
        smlal           v28.4s, v27.4h, v0.h[2]
        smlal2          v29.4s, v27.8h, v0.h[2]
        smlal           v30.4s, v26.4h, v0.h[3]
        smlal2          v31.4s, v26.8h, v0.h[3]
        add             v28.4s, v28.4s, v30.4s
        add             v29.4s, v29.4s, v31.4s
.endm

.macro chroma12_h_sum4
        ext             v26.8b, v24.8b, v25.8b, #2
        ext             v27.8b, v24.8b, v25.8b, #4
        smull           v28.4s, v24.4h, v0.h[0]
        smull           v30.4s, v26.4h, v0.h[1]
        ext             v26.8b, v24.8b, v25.8b, #6
        smlal           v28.4s, v27.4h, v0.h[2]
        smlal           v30.4s, v26.4h, v0.h[3]
        add             v28.4s, v28.4s, v30.4s
.endm

// Epilogues for 12-bit 1D sum (v28.4s, v29.4s):
//   put: shrn #4
//   uni: rshrn #6 -> clip [0..4095]
.macro epilogue_1d_12_8 mode, dst_ptr, dst_inc
.ifc \mode, put
        shrn            v28.4h, v28.4s, #4
        shrn2           v28.8h, v29.4s, #4
.else
        rshrn           v28.4h, v28.4s, #6
        rshrn2          v28.8h, v29.4s, #6
        smax            v28.8h, v28.8h, v5.8h
        smin            v28.8h, v28.8h, v6.8h
.endif
        st1             {v28.8h}, [\dst_ptr], \dst_inc
.endm

.macro epilogue_1d_12_4 mode, dst_ptr, dst_inc, is_w2=0
.ifc \mode, put
        shrn            v28.4h, v28.4s, #4
.else
        rshrn           v28.4h, v28.4s, #6
        smax            v28.4h, v28.4h, v5.4h
        smin            v28.4h, v28.4h, v6.4h
.endif
.if \is_w2
        str             s28, [\dst_ptr]
        add             \dst_ptr, \dst_ptr, \dst_inc
.else
        st1             {v28.4h}, [\dst_ptr], \dst_inc
.endif
.endm

// Epilogues for 12-bit 2D HV sum (v28.4s, v29.4s):
//   put: shrn #6
//   uni: rshrn #8 -> clip [0..4095]
.macro epilogue_hv_12_8 mode, dst_ptr, dst_inc
.ifc \mode, put
        shrn            v28.4h, v28.4s, #6
        shrn2           v28.8h, v29.4s, #6
.else
        rshrn           v28.4h, v28.4s, #8
        rshrn2          v28.8h, v29.4s, #8
        smax            v28.8h, v28.8h, v5.8h
        smin            v28.8h, v28.8h, v6.8h
.endif
        st1             {v28.8h}, [\dst_ptr], \dst_inc
.endm

.macro epilogue_hv_12_4 mode, dst_ptr, dst_inc, is_w2=0
.ifc \mode, put
        shrn            v28.4h, v28.4s, #6
.else
        rshrn           v28.4h, v28.4s, #8
        smax            v28.4h, v28.4h, v5.4h
        smin            v28.4h, v28.4h, v6.4h
.endif
.if \is_w2
        str             s28, [\dst_ptr]
        add             \dst_ptr, \dst_ptr, \dst_inc
.else
        st1             {v28.4h}, [\dst_ptr], \dst_inc
.endif
.endm

// ---- 12-bit Luma H (put w=4; put_uni w=4,8,x8) ----

.macro luma_h4_12 mode
        vvc_mc_prolog   \mode, 12
        ldr             d0, [x5]
        sxtl            v0.8h, v0.8b
        sub             x2, x2, #6
1:
        ldr             q24, [x2]
        ldr             d25, [x2, #14]
        add             x2, x2, x3
        ext             v25.8b, v25.8b, v25.8b, #2
        luma12_h_sum4
        epilogue_1d_12_4 \mode, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
.endm

function ff_vvc_put_luma_h4_12_neon, export=1
        luma_h4_12      put
endfunc

function ff_vvc_put_uni_luma_h4_12_neon, export=1
        luma_h4_12      uni
endfunc

function ff_vvc_put_uni_luma_h8_12_neon, export=1
        vvc_mc_prolog   uni, 12
        ldr             d0, [x5]
        sxtl            v0.8h, v0.8b
        sub             x2, x2, #6
1:
        ldr             q24, [x2]
        ldr             q25, [x2, #14]
        add             x2, x2, x3
        ext             v25.16b, v25.16b, v25.16b, #2
        luma12_h_sum8
        epilogue_1d_12_8 uni, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_vvc_put_uni_luma_h_x8_12_neon, export=1
        vvc_mc_prolog   uni, 12
        ldr             d0, [x5]
        sxtl            v0.8h, v0.8b
        sub             x2, x2, #6
        uxtw            x10, w7
        sub             x1, x1, x10, lsl #1
1:
        mov             x9, x2
        add             x2, x2, x3
        mov             w8, w7
        ldr             q24, [x9]
2:
        subs            w8, w8, #8
        b.eq            3f
        ldr             q25, [x9, #16]
        add             x9, x9, #16
        luma12_h_sum8
        epilogue_1d_12_8 uni, x0, #16
        mov             v24.16b, v25.16b
        b               2b
3:
        ldr             q25, [x9, #14]
        ext             v25.16b, v25.16b, v25.16b, #2
        luma12_h_sum8
        epilogue_1d_12_8 uni, x0, #16
        add             x0, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

// ---- 12-bit Luma put_uni V (w=4, x8) ----

.macro luma_v_uni_12_step4 r_new, r0, r1, r2, r3, r4, r5, r6, r7
        ldr             d\r_new, [x2]
        add             x2, x2, x3
        vvc_hv_v8_4px   v1, v\r0, v\r1, v\r2, v\r3, v\r4, v\r5, v\r6, v\r7
        epilogue_1d_12_4 uni, x0, x1
        subs            w4, w4, #1
.endm

.macro luma_v_uni_12_step8 r_new, r0, r1, r2, r3, r4, r5, r6, r7
        ldr             q\r_new, [x2]
        add             x2, x2, x3
        vvc_hv_v8_8px   v1, v\r0, v\r1, v\r2, v\r3, v\r4, v\r5, v\r6, v\r7
        epilogue_1d_12_8 uni, x0, x1
        subs            w4, w4, #1
.endm

function ff_vvc_put_uni_luma_v4_12_neon, export=1
        vvc_mc_prolog   uni, 12
        ldr             d1, [x6]
        sxtl            v1.8h, v1.8b
        sub             x2, x2, x3, lsl #1
        sub             x2, x2, x3
        ldr             d16, [x2]
        add             x2, x2, x3
        ldr             d17, [x2]
        add             x2, x2, x3
        ldr             d18, [x2]
        add             x2, x2, x3
        ldr             d19, [x2]
        add             x2, x2, x3
        ldr             d20, [x2]
        add             x2, x2, x3
        ldr             d21, [x2]
        add             x2, x2, x3
        ldr             d22, [x2]
        add             x2, x2, x3
1:
        luma_v_uni_12_step4 23, 16, 17, 18, 19, 20, 21, 22, 23
        b.eq            2f
        luma_v_uni_12_step4 16, 17, 18, 19, 20, 21, 22, 23, 16
        b.eq            2f
        luma_v_uni_12_step4 17, 18, 19, 20, 21, 22, 23, 16, 17
        b.eq            2f
        luma_v_uni_12_step4 18, 19, 20, 21, 22, 23, 16, 17, 18
        b.eq            2f
        luma_v_uni_12_step4 19, 20, 21, 22, 23, 16, 17, 18, 19
        b.eq            2f
        luma_v_uni_12_step4 20, 21, 22, 23, 16, 17, 18, 19, 20
        b.eq            2f
        luma_v_uni_12_step4 21, 22, 23, 16, 17, 18, 19, 20, 21
        b.eq            2f
        luma_v_uni_12_step4 22, 23, 16, 17, 18, 19, 20, 21, 22
        b.ne            1b
2:
        ret
endfunc

function ff_vvc_put_uni_luma_v_x8_12_neon, export=1
        vvc_mc_prolog   uni, 12
        ldr             d1, [x6]
        sxtl            v1.8h, v1.8b
        sub             x2, x2, x3, lsl #1
        sub             x2, x2, x3
        mov             x8, x0
        mov             x9, x2
        mov             w10, w4
10:
        ldr             q16, [x2]
        add             x2, x2, x3
        ldr             q17, [x2]
        add             x2, x2, x3
        ldr             q18, [x2]
        add             x2, x2, x3
        ldr             q19, [x2]
        add             x2, x2, x3
        ldr             q20, [x2]
        add             x2, x2, x3
        ldr             q21, [x2]
        add             x2, x2, x3
        ldr             q22, [x2]
        add             x2, x2, x3
11:
        luma_v_uni_12_step8 23, 16, 17, 18, 19, 20, 21, 22, 23
        b.eq            12f
        luma_v_uni_12_step8 16, 17, 18, 19, 20, 21, 22, 23, 16
        b.eq            12f
        luma_v_uni_12_step8 17, 18, 19, 20, 21, 22, 23, 16, 17
        b.eq            12f
        luma_v_uni_12_step8 18, 19, 20, 21, 22, 23, 16, 17, 18
        b.eq            12f
        luma_v_uni_12_step8 19, 20, 21, 22, 23, 16, 17, 18, 19
        b.eq            12f
        luma_v_uni_12_step8 20, 21, 22, 23, 16, 17, 18, 19, 20
        b.eq            12f
        luma_v_uni_12_step8 21, 22, 23, 16, 17, 18, 19, 20, 21
        b.eq            12f
        luma_v_uni_12_step8 22, 23, 16, 17, 18, 19, 20, 21, 22
        b.ne            11b
12:
        subs            w7, w7, #8
        b.eq            19f
        add             x8, x8, #16
        add             x9, x9, #16
        mov             x0, x8
        mov             x2, x9
        mov             w4, w10
        b               10b
19:
        ret
endfunc

// ---- 12-bit Luma HV (put w=4; put_uni w=4, x8) ----

.macro luma_hv12_hrow4 dst_r
        ldr             q24, [x2]
        ldr             d25, [x2, #14]
        add             x2, x2, x3
        ext             v25.8b, v25.8b, v25.8b, #2
        luma12_h_sum4
        shrn            v\dst_r\().4h, v28.4s, #4
.endm

.macro luma_hv12_hrow8 dst_r
        ldr             q24, [x2]
        ldr             q25, [x2, #14]
        add             x2, x2, x3
        ext             v25.16b, v25.16b, v25.16b, #2
        luma12_h_sum8
        shrn            v\dst_r\().4h, v28.4s, #4
        shrn2           v\dst_r\().8h, v29.4s, #4
.endm

.macro luma_hv12_step4 mode, r_new, r0, r1, r2, r3, r4, r5, r6, r7
        luma_hv12_hrow4 \r_new
        vvc_hv_v8_4px   v1, v\r0, v\r1, v\r2, v\r3, v\r4, v\r5, v\r6, v\r7
        epilogue_hv_12_4 \mode, x0, x1
        subs            w4, w4, #1
.endm

.macro luma_hv12_step8 mode, r_new, r0, r1, r2, r3, r4, r5, r6, r7
        luma_hv12_hrow8 \r_new
        vvc_hv_v8_8px   v1, v\r0, v\r1, v\r2, v\r3, v\r4, v\r5, v\r6, v\r7
        epilogue_hv_12_8 \mode, x0, x1
        subs            w4, w4, #1
.endm

.macro luma_hv4_12 mode
        vvc_mc_prolog   \mode, 12
        ldr             d0, [x5]
        ldr             d1, [x6]
        sxtl            v0.8h, v0.8b
        sxtl            v1.8h, v1.8b
        sub             x2, x2, x3, lsl #1
        sub             x2, x2, x3
        sub             x2, x2, #6
        luma_hv12_hrow4 16
        luma_hv12_hrow4 17
        luma_hv12_hrow4 18
        luma_hv12_hrow4 19
        luma_hv12_hrow4 20
        luma_hv12_hrow4 21
        luma_hv12_hrow4 22
1:
        luma_hv12_step4 \mode, 23, 16, 17, 18, 19, 20, 21, 22, 23
        b.eq            2f
        luma_hv12_step4 \mode, 16, 17, 18, 19, 20, 21, 22, 23, 16
        b.eq            2f
        luma_hv12_step4 \mode, 17, 18, 19, 20, 21, 22, 23, 16, 17
        b.eq            2f
        luma_hv12_step4 \mode, 18, 19, 20, 21, 22, 23, 16, 17, 18
        b.eq            2f
        luma_hv12_step4 \mode, 19, 20, 21, 22, 23, 16, 17, 18, 19
        b.eq            2f
        luma_hv12_step4 \mode, 20, 21, 22, 23, 16, 17, 18, 19, 20
        b.eq            2f
        luma_hv12_step4 \mode, 21, 22, 23, 16, 17, 18, 19, 20, 21
        b.eq            2f
        luma_hv12_step4 \mode, 22, 23, 16, 17, 18, 19, 20, 21, 22
        b.ne            1b
2:
        ret
.endm

function ff_vvc_put_luma_hv4_12_neon, export=1
        luma_hv4_12     put
endfunc

function ff_vvc_put_uni_luma_hv4_12_neon, export=1
        luma_hv4_12     uni
endfunc

function ff_vvc_put_uni_luma_hv_x8_12_neon, export=1
        vvc_mc_prolog   uni, 12
        ldr             d0, [x5]
        ldr             d1, [x6]
        sxtl            v0.8h, v0.8b
        sxtl            v1.8h, v1.8b
        sub             x2, x2, x3, lsl #1
        sub             x2, x2, x3
        sub             x2, x2, #6
        mov             x8, x0
        mov             x9, x2
        mov             w10, w4
10:
        luma_hv12_hrow8 16
        luma_hv12_hrow8 17
        luma_hv12_hrow8 18
        luma_hv12_hrow8 19
        luma_hv12_hrow8 20
        luma_hv12_hrow8 21
        luma_hv12_hrow8 22
11:
        luma_hv12_step8 uni, 23, 16, 17, 18, 19, 20, 21, 22, 23
        b.eq            12f
        luma_hv12_step8 uni, 16, 17, 18, 19, 20, 21, 22, 23, 16
        b.eq            12f
        luma_hv12_step8 uni, 17, 18, 19, 20, 21, 22, 23, 16, 17
        b.eq            12f
        luma_hv12_step8 uni, 18, 19, 20, 21, 22, 23, 16, 17, 18
        b.eq            12f
        luma_hv12_step8 uni, 19, 20, 21, 22, 23, 16, 17, 18, 19
        b.eq            12f
        luma_hv12_step8 uni, 20, 21, 22, 23, 16, 17, 18, 19, 20
        b.eq            12f
        luma_hv12_step8 uni, 21, 22, 23, 16, 17, 18, 19, 20, 21
        b.eq            12f
        luma_hv12_step8 uni, 22, 23, 16, 17, 18, 19, 20, 21, 22
        b.ne            11b
12:
        subs            w7, w7, #8
        b.eq            19f
        add             x8, x8, #16
        add             x9, x9, #16
        mov             x0, x8
        mov             x2, x9
        mov             w4, w10
        b               10b
19:
        ret
endfunc

// ---- 12-bit Chroma H (put w=2,4; put_uni w=2,4,8,x8) ----

.macro chroma_h2_12 mode
        vvc_mc_prolog   \mode, 12
        ldr             s0, [x5]
        sxtl            v0.8h, v0.8b
        sub             x2, x2, #2
1:
        ldr             d24, [x2]
        ldrh            w9, [x2, #8]
        add             x2, x2, x3
        ins             v25.h[0], w9
        chroma12_h_sum4
        epilogue_1d_12_4 \mode, x0, x1, 1
        subs            w4, w4, #1
        b.ne            1b
        ret
.endm

.macro chroma_h4_12 mode
        vvc_mc_prolog   \mode, 12
        ldr             s0, [x5]
        sxtl            v0.8h, v0.8b
        sub             x2, x2, #2
1:
        ldr             d24, [x2]
        ldr             d25, [x2, #6]
        add             x2, x2, x3
        ext             v25.8b, v25.8b, v25.8b, #2
        chroma12_h_sum4
        epilogue_1d_12_4 \mode, x0, x1, 0
        subs            w4, w4, #1
        b.ne            1b
        ret
.endm

function ff_vvc_put_chroma_h2_12_neon, export=1
        chroma_h2_12    put
endfunc

function ff_vvc_put_chroma_h4_12_neon, export=1
        chroma_h4_12    put
endfunc

function ff_vvc_put_uni_chroma_h2_12_neon, export=1
        chroma_h2_12    uni
endfunc

function ff_vvc_put_uni_chroma_h4_12_neon, export=1
        chroma_h4_12    uni
endfunc

function ff_vvc_put_uni_chroma_h8_12_neon, export=1
        vvc_mc_prolog   uni, 12
        ldr             s0, [x5]
        sxtl            v0.8h, v0.8b
        sub             x2, x2, #2
1:
        ldr             q24, [x2]
        ldr             d25, [x2, #14]
        add             x2, x2, x3
        ext             v25.8b, v25.8b, v25.8b, #2
        chroma12_h_sum8
        epilogue_1d_12_8 uni, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_vvc_put_uni_chroma_h_x8_12_neon, export=1
        vvc_mc_prolog   uni, 12
        ldr             s0, [x5]
        sxtl            v0.8h, v0.8b
        sub             x2, x2, #2
        uxtw            x10, w7
        sub             x1, x1, x10, lsl #1
1:
        mov             x9, x2
        add             x2, x2, x3
        mov             w8, w7
        ldr             q24, [x9]
2:
        subs            w8, w8, #8
        b.eq            3f
        ldr             q25, [x9, #16]
        add             x9, x9, #16
        chroma12_h_sum8
        epilogue_1d_12_8 uni, x0, #16
        mov             v24.16b, v25.16b
        b               2b
3:
        ldr             d25, [x9, #14]
        ext             v25.8b, v25.8b, v25.8b, #2
        chroma12_h_sum8
        epilogue_1d_12_8 uni, x0, #16
        add             x0, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

// ---- 12-bit Chroma V (put w=2; put_uni w=2,4,x8) ----

.macro chroma_v12_step4 mode, r_new, r0, r1, r2, r3, is_w2
.if \is_w2
        ldr             s\r_new, [x2]
.else
        ldr             d\r_new, [x2]
.endif
        add             x2, x2, x3
        vvc_hv_v4_4px   v1, v\r0, v\r1, v\r2, v\r3
        epilogue_1d_12_4 \mode, x0, x1, \is_w2
        subs            w4, w4, #1
.endm

.macro chroma_v12_step8 mode, r_new, r0, r1, r2, r3
        ldr             q\r_new, [x2]
        add             x2, x2, x3
        vvc_hv_v4_8px   v1, v\r0, v\r1, v\r2, v\r3
        epilogue_1d_12_8 \mode, x0, x1
        subs            w4, w4, #1
.endm

.macro chroma_v2_12 mode
        vvc_mc_prolog   \mode, 12
        ldr             s1, [x6]
        sxtl            v1.8h, v1.8b
        sub             x2, x2, x3
        ldr             s16, [x2]
        add             x2, x2, x3
        ldr             s17, [x2]
        add             x2, x2, x3
        ldr             s18, [x2]
        add             x2, x2, x3
1:
        chroma_v12_step4 \mode, 19, 16, 17, 18, 19, 1
        b.eq            2f
        chroma_v12_step4 \mode, 16, 17, 18, 19, 16, 1
        b.eq            2f
        chroma_v12_step4 \mode, 17, 18, 19, 16, 17, 1
        b.eq            2f
        chroma_v12_step4 \mode, 18, 19, 16, 17, 18, 1
        b.ne            1b
2:
        ret
.endm

function ff_vvc_put_chroma_v2_12_neon, export=1
        chroma_v2_12    put
endfunc

function ff_vvc_put_uni_chroma_v2_12_neon, export=1
        chroma_v2_12    uni
endfunc

function ff_vvc_put_uni_chroma_v4_12_neon, export=1
        vvc_mc_prolog   uni, 12
        ldr             s1, [x6]
        sxtl            v1.8h, v1.8b
        sub             x2, x2, x3
        ldr             d16, [x2]
        add             x2, x2, x3
        ldr             d17, [x2]
        add             x2, x2, x3
        ldr             d18, [x2]
        add             x2, x2, x3
1:
        chroma_v12_step4 uni, 19, 16, 17, 18, 19, 0
        b.eq            2f
        chroma_v12_step4 uni, 16, 17, 18, 19, 16, 0
        b.eq            2f
        chroma_v12_step4 uni, 17, 18, 19, 16, 17, 0
        b.eq            2f
        chroma_v12_step4 uni, 18, 19, 16, 17, 18, 0
        b.ne            1b
2:
        ret
endfunc

function ff_vvc_put_uni_chroma_v_x8_12_neon, export=1
        vvc_mc_prolog   uni, 12
        ldr             s1, [x6]
        sxtl            v1.8h, v1.8b
        sub             x2, x2, x3
        mov             x8, x0
        mov             x9, x2
        mov             w10, w4
10:
        ldr             q16, [x2]
        add             x2, x2, x3
        ldr             q17, [x2]
        add             x2, x2, x3
        ldr             q18, [x2]
        add             x2, x2, x3
11:
        chroma_v12_step8 uni, 19, 16, 17, 18, 19
        b.eq            12f
        chroma_v12_step8 uni, 16, 17, 18, 19, 16
        b.eq            12f
        chroma_v12_step8 uni, 17, 18, 19, 16, 17
        b.eq            12f
        chroma_v12_step8 uni, 18, 19, 16, 17, 18
        b.ne            11b
12:
        subs            w7, w7, #8
        b.eq            19f
        add             x8, x8, #16
        add             x9, x9, #16
        mov             x0, x8
        mov             x2, x9
        mov             w4, w10
        b               10b
19:
        ret
endfunc

// ---- 12-bit Chroma HV (put w=2,4; put_uni w=2,4,x8) ----

.macro chroma_hv12_hrow2 dst_r
        ldr             d24, [x2]
        ldrh            w12, [x2, #8]
        add             x2, x2, x3
        ins             v25.h[0], w12
        chroma12_h_sum4
        shrn            v\dst_r\().4h, v28.4s, #4
.endm

.macro chroma_hv12_hrow4 dst_r
        ldr             d24, [x2]
        ldr             d25, [x2, #6]
        add             x2, x2, x3
        ext             v25.8b, v25.8b, v25.8b, #2
        chroma12_h_sum4
        shrn            v\dst_r\().4h, v28.4s, #4
.endm

.macro chroma_hv12_hrow8 dst_r
        ldr             q24, [x2]
        ldr             d25, [x2, #14]
        add             x2, x2, x3
        ext             v25.8b, v25.8b, v25.8b, #2
        chroma12_h_sum8
        shrn            v\dst_r\().4h, v28.4s, #4
        shrn2           v\dst_r\().8h, v29.4s, #4
.endm

.macro chroma_hv12_step4 mode, r_new, r0, r1, r2, r3, is_w2
.if \is_w2
        chroma_hv12_hrow2 \r_new
.else
        chroma_hv12_hrow4 \r_new
.endif
        vvc_hv_v4_4px   v1, v\r0, v\r1, v\r2, v\r3
        epilogue_hv_12_4 \mode, x0, x1, \is_w2
        subs            w4, w4, #1
.endm

.macro chroma_hv12_step8 mode, r_new, r0, r1, r2, r3
        chroma_hv12_hrow8 \r_new
        vvc_hv_v4_8px   v1, v\r0, v\r1, v\r2, v\r3
        epilogue_hv_12_8 \mode, x0, x1
        subs            w4, w4, #1
.endm

.macro chroma_hv_small_12 mode, is_w2
        vvc_mc_prolog   \mode, 12
        ldr             s0, [x5]
        ldr             s1, [x6]
        sxtl            v0.8h, v0.8b
        sxtl            v1.8h, v1.8b
        sub             x2, x2, x3
        sub             x2, x2, #2
.if \is_w2
        chroma_hv12_hrow2 16
        chroma_hv12_hrow2 17
        chroma_hv12_hrow2 18
.else
        chroma_hv12_hrow4 16
        chroma_hv12_hrow4 17
        chroma_hv12_hrow4 18
.endif
1:
        chroma_hv12_step4 \mode, 19, 16, 17, 18, 19, \is_w2
        b.eq            2f
        chroma_hv12_step4 \mode, 16, 17, 18, 19, 16, \is_w2
        b.eq            2f
        chroma_hv12_step4 \mode, 17, 18, 19, 16, 17, \is_w2
        b.eq            2f
        chroma_hv12_step4 \mode, 18, 19, 16, 17, 18, \is_w2
        b.ne            1b
2:
        ret
.endm

function ff_vvc_put_chroma_hv2_12_neon, export=1
        chroma_hv_small_12 put, 1
endfunc

function ff_vvc_put_chroma_hv4_12_neon, export=1
        chroma_hv_small_12 put, 0
endfunc

function ff_vvc_put_uni_chroma_hv2_12_neon, export=1
        chroma_hv_small_12 uni, 1
endfunc

function ff_vvc_put_uni_chroma_hv4_12_neon, export=1
        chroma_hv_small_12 uni, 0
endfunc

function ff_vvc_put_uni_chroma_hv_x8_12_neon, export=1
        vvc_mc_prolog   uni, 12
        ldr             s0, [x5]
        ldr             s1, [x6]
        sxtl            v0.8h, v0.8b
        sxtl            v1.8h, v1.8b
        sub             x2, x2, x3
        sub             x2, x2, #2
        mov             x8, x0
        mov             x9, x2
        mov             w10, w4
10:
        chroma_hv12_hrow8 16
        chroma_hv12_hrow8 17
        chroma_hv12_hrow8 18
11:
        chroma_hv12_step8 uni, 19, 16, 17, 18, 19
        b.eq            12f
        chroma_hv12_step8 uni, 16, 17, 18, 19, 16
        b.eq            12f
        chroma_hv12_step8 uni, 17, 18, 19, 16, 17
        b.eq            12f
        chroma_hv12_step8 uni, 18, 19, 16, 17, 18
        b.ne            11b
12:
        subs            w7, w7, #8
        b.eq            19f
        add             x8, x8, #16
        add             x9, x9, #16
        mov             x0, x8
        mov             x2, x9
        mov             w4, w10
        b               10b
19:
        ret
endfunc
