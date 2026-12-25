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

        /* H.264 8-bit qpel MC — native 16-wide & single-pass zero-stack NEON */

// Load [5, 20] into v7.h[0], v7.h[1] for 8-bit qpel kernels.
.macro  qpel8_const     r
        movz            \r, #20, lsl #16
        movk            \r, #5
        mov             v7.s[0], \r
.endm

// Keep lowpass_const for 10-bit section below (uses v6.h[0]=5, v6.h[1]=20).
.macro  lowpass_const   r
        movz            \r, #20, lsl #16
        movk            \r, #5
        mov             v6.s[0], \r
.endm

// Store 16 bytes in \v to [x0], averaging with existing [x0] if \type == avg.
// Advances x0 by x2. Clobbers \tmp.
.macro  store16         type, v, tmp
  .ifc \type, avg
        ldr             q\tmp, [x0]
        urhadd          \v\().16b, \v\().16b, v\tmp\().16b
  .endif
        st1             {\v\().16b}, [x0], x2
.endm

// Store 8 bytes in \v to [x0], averaging with existing [x0] if \type == avg.
// Advances x0 by x2. Clobbers \tmp.
.macro  store8          type, v, tmp
  .ifc \type, avg
        ldr             d\tmp, [x0]
        urhadd          \v\().8b, \v\().8b, v\tmp\().8b
  .endif
        st1             {\v\().8b}, [x0], x2
.endm

// 16-wide byte-domain 6-tap horizontal filter loaded directly from [\base, #0..#5]
// into unshifted int16 (\dlo.8h, \dhi.8h) in [-2550, +10710]. Zero `ext`, zero overread!
// If \save_off == 2 or 3, retains p[0..15] or p[1..16] in v\save_reg.
// Clobbers: v\t0, v\t1, v\t2, v\t3.
.macro  hfilt16_ld_u16  base, dlo, dhi, t0, t1, t2, t3, save_off=-1, save_reg=0
        ldr             q\t0, [\base]
        ldur            q\t1, [\base, #5]
        uaddl           \dlo\().8h, v\t0\().8b,  v\t1\().8b
        uaddl2          \dhi\().8h, v\t0\().16b, v\t1\().16b
  .if \save_off == 2
        ldur            q\save_reg, [\base, #2]
        ldur            q\t0, [\base, #3]
        uaddl           v\t2\().8h, v\save_reg\().8b,  v\t0\().8b
        uaddl2          v\t3\().8h, v\save_reg\().16b, v\t0\().16b
  .elseif \save_off == 3
        ldur            q\t0, [\base, #2]
        ldur            q\save_reg, [\base, #3]
        uaddl           v\t2\().8h, v\t0\().8b,  v\save_reg\().8b
        uaddl2          v\t3\().8h, v\t0\().16b, v\save_reg\().16b
  .else
        ldur            q\t0, [\base, #2]
        ldur            q\t1, [\base, #3]
        uaddl           v\t2\().8h, v\t0\().8b,  v\t1\().8b
        uaddl2          v\t3\().8h, v\t0\().16b, v\t1\().16b
  .endif
        ldur            q\t0, [\base, #1]
        ldur            q\t1, [\base, #4]
        mla             \dlo\().8h, v\t2\().8h,  v7.h[1]
        mla             \dhi\().8h, v\t3\().8h,  v7.h[1]
        uaddl           v\t2\().8h, v\t0\().8b,  v\t1\().8b
        uaddl2          v\t3\().8h, v\t0\().16b, v\t1\().16b
        mls             \dlo\().8h, v\t2\().8h,  v7.h[0]
        mls             \dhi\().8h, v\t3\().8h,  v7.h[0]
.endm

// 8-wide byte-domain 6-tap horizontal filter loaded directly from [\base, #0..#5]
// into unshifted int16 (\dst.8h). Zero `ext`, zero overread!
// If \save_off == 2 or 3, retains p[0..7] or p[1..8] in d\save_reg.
// Clobbers: v\t0, v\t1, v\t2.
.macro  hfilt8_ld_u16   base, dst, t0, t1, t2, save_off=-1, save_reg=0
        ldr             d\t0, [\base]
        ldur            d\t1, [\base, #5]
        uaddl           \dst\().8h, v\t0\().8b, v\t1\().8b
  .if \save_off == 2
        ldur            d\save_reg, [\base, #2]
        ldur            d\t0, [\base, #3]
        uaddl           v\t2\().8h, v\save_reg\().8b, v\t0\().8b
  .elseif \save_off == 3
        ldur            d\t0, [\base, #2]
        ldur            d\save_reg, [\base, #3]
        uaddl           v\t2\().8h, v\t0\().8b, v\save_reg\().8b
  .else
        ldur            d\t0, [\base, #2]
        ldur            d\t1, [\base, #3]
        uaddl           v\t2\().8h, v\t0\().8b, v\t1\().8b
  .endif
        ldur            d\t0, [\base, #1]
        ldur            d\t1, [\base, #4]
        mla             \dst\().8h, v\t2\().8h, v7.h[1]
        uaddl           v\t0\().8h, v\t0\().8b, v\t1\().8b
        mls             \dst\().8h, v\t0\().8h, v7.h[0]
.endm

// 16-wide byte-domain 6-tap vertical filter from 6 raw byte rows -> 16B output.
// Clobbers: \dlo, \dhi, \t0, \t1 (outputs 16B in \dlo.16b)
.macro  vfilt16_u8      dlo, dhi, r0, r1, r2, r3, r4, r5, t0, t1
        uaddl           \dlo\().8h, \r0\().8b,  \r5\().8b
        uaddl2          \dhi\().8h, \r0\().16b, \r5\().16b
        uaddl           \t0\().8h,  \r2\().8b,  \r3\().8b
        uaddl2          \t1\().8h,  \r2\().16b, \r3\().16b
        mla             \dlo\().8h, \t0\().8h,  v7.h[1]
        mla             \dhi\().8h, \t1\().8h,  v7.h[1]
        uaddl           \t0\().8h,  \r1\().8b,  \r4\().8b
        uaddl2          \t1\().8h,  \r1\().16b, \r4\().16b
        mls             \dlo\().8h, \t0\().8h,  v7.h[0]
        mls             \dhi\().8h, \t1\().8h,  v7.h[0]
        sqrshrun        \dlo\().8b, \dlo\().8h, #5
        sqrshrun2       \dlo\().16b, \dhi\().8h, #5
.endm

// 8-wide byte-domain 6-tap vertical filter from 6 raw byte rows -> 8B output in \dst.8b.
// Clobbers: \dst, \t0, \t1
.macro  vfilt8_u8       dst, r0, r1, r2, r3, r4, r5, t0, t1
        uaddl           \dst\().8h, \r0\().8b, \r5\().8b
        uaddl           \t0\().8h,  \r2\().8b, \r3\().8b
        uaddl           \t1\().8h,  \r1\().8b, \r4\().8b
        mla             \dst\().8h, \t0\().8h, v7.h[1]
        mls             \dst\().8h, \t1\().8h, v7.h[0]
        sqrshrun        \dst\().8b, \dst\().8h, #5
.endm

// 11-instruction HV vertical filter on 8x int16 H-filtered rows r0..r5 (in [-2550, 10710]).
// Pair sums r2+r3 and r1+r4 lie in [-5100, +21420] (strictly within int16_t!).
// Outputs 8 clipped bytes in \dst.8b (if hi=0) or inserts into high 8B of \dst.16b (if hi=1).
// Clobbers: \a0, \a1, \p0, \p1
.macro  hvfilt8_s16     dst, r0, r1, r2, r3, r4, r5, a0, a1, p0, p1, hi=0
        add             \p0\().8h, \r2\().8h, \r3\().8h
        add             \p1\().8h, \r1\().8h, \r4\().8h
        saddl           \a0\().4s, \r0\().4h, \r5\().4h
        saddl2          \a1\().4s, \r0\().8h, \r5\().8h
        smlal           \a0\().4s, \p0\().4h, v7.h[1]
        smlal2          \a1\().4s, \p0\().8h, v7.h[1]
        smlsl           \a0\().4s, \p1\().4h, v7.h[0]
        smlsl2          \a1\().4s, \p1\().8h, v7.h[0]
        rshrn           \a0\().4h, \a0\().4s, #10
        rshrn2          \a0\().8h, \a1\().4s, #10
  .if \hi
        sqxtun2         \dst\().16b, \a0\().8h
  .else
        sqxtun          \dst\().8b,  \a0\().8h
  .endif
.endm

/* ----------------------------------------------------------------------------
 * H-only 1D kernels: mc20, mc10, mc30 (16x16 & 8x8, put & avg)
 * Zero `ext`, zero second load for mc10/mc30, 2-row interleaved.
 * ---------------------------------------------------------------------------- */

.macro  qpel16_h_func   type, name, l2_off
function ff_\type\()_h264_qpel16_\name\()_neon, export=1
        qpel8_const     w3
        sub             x1, x1, #2
        add             x5, x1, x2
        mov             w4, #8                      // 8 iterations x 2 rows = 16 rows
1:
        hfilt16_ld_u16  x1, v20, v21, 0, 1, 2, 3, \l2_off, 16
        add             x1, x1, x2, lsl #1
        hfilt16_ld_u16  x5, v22, v23, 4, 5, 6, 18, \l2_off, 17
        add             x5, x5, x2, lsl #1
        sqrshrun        v20.8b,  v20.8h, #5
        sqrshrun2       v20.16b, v21.8h, #5
        sqrshrun        v22.8b,  v22.8h, #5
        sqrshrun2       v22.16b, v23.8h, #5
  .if \l2_off >= 0
        urhadd          v20.16b, v20.16b, v16.16b
        urhadd          v22.16b, v22.16b, v17.16b
  .endif
        store16         \type, v20, 24
        store16         \type, v22, 25
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc
.endm

.macro  qpel8_h_pair    type, l2_off, advance=1
        hfilt8_ld_u16   x1, v20, 0, 1, 2, \l2_off, 16
        hfilt8_ld_u16   x5, v22, 3, 4, 5, \l2_off, 17
  .if \advance
        add             x1, x1, x2, lsl #1
        add             x5, x5, x2, lsl #1
  .endif
        sqrshrun        v20.8b, v20.8h, #5
        sqrshrun        v22.8b, v22.8h, #5
  .if \l2_off >= 0
        urhadd          v20.8b, v20.8b, v16.8b
        urhadd          v22.8b, v22.8b, v17.8b
  .endif
        store8          \type, v20, 24
        store8          \type, v22, 25
.endm

.macro  qpel8_h_func    type, name, l2_off
function ff_\type\()_h264_qpel8_\name\()_neon, export=1
        qpel8_const     w3
        sub             x1, x1, #2
        add             x5, x1, x2
        qpel8_h_pair    \type, \l2_off, 1
        qpel8_h_pair    \type, \l2_off, 1
        qpel8_h_pair    \type, \l2_off, 1
        qpel8_h_pair    \type, \l2_off, 0
        ret
endfunc
.endm

/* ----------------------------------------------------------------------------
 * V-only 1D kernels: mc02, mc01, mc03 (16x16 & 8x8, put & avg)
 * Native 16-wide 8-register sliding ring (5 + 8 + 8 = 21 rows, zero overread),
 * 2-row interleaved, single loop branch for all 16 rows!
 * ---------------------------------------------------------------------------- */

.macro  qpel16_v_pair   type, l2_idx, n0, n1, r0, r1, r2, r3, r4, r5, r6
        ldr             q\n0, [x1]
        add             x1, x1, x2
        ldr             q\n1, [x1]
        add             x1, x1, x2
        vfilt16_u8      v24, v25, v\r0, v\r1, v\r2, v\r3, v\r4, v\r5, v0, v1
        vfilt16_u8      v26, v27, v\r1, v\r2, v\r3, v\r4, v\r5, v\r6, v2, v3
  .if \l2_idx == 2
        urhadd          v24.16b, v24.16b, v\r2\().16b
        urhadd          v26.16b, v26.16b, v\r3\().16b
  .endif
  .if \l2_idx == 3
        urhadd          v24.16b, v24.16b, v\r3\().16b
        urhadd          v26.16b, v26.16b, v\r4\().16b
  .endif
        store16         \type, v24, 4
        store16         \type, v26, 5
.endm

.macro  qpel16_v_func   type, name, l2_idx
function ff_\type\()_h264_qpel16_\name\()_neon, export=1
        qpel8_const     w3
        sub             x1, x1, x2, lsl #1
        ldr             q16, [x1]
        add             x1, x1, x2
        ldr             q17, [x1]
        add             x1, x1, x2
        ldr             q18, [x1]
        add             x1, x1, x2
        ldr             q19, [x1]
        add             x1, x1, x2
        ldr             q20, [x1]
        add             x1, x1, x2
        mov             w4, #2                      // 2 iterations x 8 rows = 16 rows
1:
        qpel16_v_pair   \type, \l2_idx, 21, 22, 16, 17, 18, 19, 20, 21, 22
        qpel16_v_pair   \type, \l2_idx, 23, 16, 18, 19, 20, 21, 22, 23, 16
        qpel16_v_pair   \type, \l2_idx, 17, 18, 20, 21, 22, 23, 16, 17, 18
        qpel16_v_pair   \type, \l2_idx, 19, 20, 22, 23, 16, 17, 18, 19, 20
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc
.endm

.macro  qpel8_v_pair    type, l2_idx, r0, r1, r2, r3, r4, r5, r6
        vfilt8_u8       v24, \r0, \r1, \r2, \r3, \r4, \r5, v0, v1
        vfilt8_u8       v25, \r1, \r2, \r3, \r4, \r5, \r6, v2, v3
  .if \l2_idx == 2
        urhadd          v24.8b, v24.8b, \r2\().8b
        urhadd          v25.8b, v25.8b, \r3\().8b
  .endif
  .if \l2_idx == 3
        urhadd          v24.8b, v24.8b, \r3\().8b
        urhadd          v25.8b, v25.8b, \r4\().8b
  .endif
        store8          \type, v24, 26
        store8          \type, v25, 27
.endm

.macro  qpel8_v_func    type, name, l2_idx
function ff_\type\()_h264_qpel8_\name\()_neon, export=1
        qpel8_const     w3
        sub             x1, x1, x2, lsl #1
        ldr             d16, [x1]
        add             x1, x1, x2
        ldr             d17, [x1]
        add             x1, x1, x2
        ldr             d18, [x1]
        add             x1, x1, x2
        ldr             d19, [x1]
        add             x1, x1, x2
        ldr             d20, [x1]
        add             x1, x1, x2
        ldr             d21, [x1]
        add             x1, x1, x2
        ldr             d22, [x1]
        add             x1, x1, x2
        qpel8_v_pair    \type, \l2_idx, v16, v17, v18, v19, v20, v21, v22
        ldr             d16, [x1]
        add             x1, x1, x2
        ldr             d17, [x1]
        add             x1, x1, x2
        qpel8_v_pair    \type, \l2_idx, v18, v19, v20, v21, v22, v16, v17
        ldr             d18, [x1]
        add             x1, x1, x2
        ldr             d19, [x1]
        add             x1, x1, x2
        qpel8_v_pair    \type, \l2_idx, v20, v21, v22, v16, v17, v18, v19
        ldr             d20, [x1]
        add             x1, x1, x2
        ldr             d21, [x1]
        qpel8_v_pair    \type, \l2_idx, v22, v16, v17, v18, v19, v20, v21
        ret
endfunc
.endm

/* ----------------------------------------------------------------------------
 * HV kernels: mc22, mc21, mc23 (16x16 & 8x8, put & avg)
 * Native 16-wide 6-row h16 ring in v16..v27 (zero stack, zero spills, zero ext!).
 * mc21 / mc23 extract H(y) / H(y+1) for FREE via sqrshrun on r2 / r3!
 * ---------------------------------------------------------------------------- */

.macro  qpel16_hv_hrow  rlo, rhi
        hfilt16_ld_u16  x1, v\rlo, v\rhi, 28, 29, 30, 31
        add             x1, x1, x2
.endm

.macro  qpel16_hv_step  type, h_idx, nlo, nhi, a0, b0, a1, b1, a2, b2, a3, b3, a4, b4, a5, b5
        qpel16_hv_hrow  \nlo, \nhi
        hvfilt8_s16     v6, v\a0, v\a1, v\a2, v\a3, v\a4, v\a5, v0, v1, v2, v3, 0
        hvfilt8_s16     v6, v\b0, v\b1, v\b2, v\b3, v\b4, v\b5, v0, v1, v2, v3, 1
  .if \h_idx == 2
        sqrshrun        v4.8b,  v\a2\().8h, #5
        sqrshrun2       v4.16b, v\b2\().8h, #5
        urhadd          v6.16b, v6.16b, v4.16b
  .endif
  .if \h_idx == 3
        sqrshrun        v4.8b,  v\a3\().8h, #5
        sqrshrun2       v4.16b, v\b3\().8h, #5
        urhadd          v6.16b, v6.16b, v4.16b
  .endif
        store16         \type, v6, 5
.endm

.macro  qpel16_hv_func  type, name, h_idx
function ff_\type\()_h264_qpel16_\name\()_neon, export=1
        qpel8_const     w3
        sub             x1, x1, x2, lsl #1
        sub             x1, x1, #2
        qpel16_hv_hrow  16, 17
        qpel16_hv_hrow  18, 19
        qpel16_hv_hrow  20, 21
        qpel16_hv_hrow  22, 23
        qpel16_hv_hrow  24, 25
        mov             w4, #3                      // 6 + 6 + 4 = 16 rows
1:
        qpel16_hv_step  \type, \h_idx, 26, 27, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27
        qpel16_hv_step  \type, \h_idx, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 16, 17
        qpel16_hv_step  \type, \h_idx, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 16, 17, 18, 19
        qpel16_hv_step  \type, \h_idx, 20, 21, 22, 23, 24, 25, 26, 27, 16, 17, 18, 19, 20, 21
        subs            w4, w4, #1
        b.eq            2f
        qpel16_hv_step  \type, \h_idx, 22, 23, 24, 25, 26, 27, 16, 17, 18, 19, 20, 21, 22, 23
        qpel16_hv_step  \type, \h_idx, 24, 25, 26, 27, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25
        b               1b
2:
        ret
endfunc
.endm

.macro  qpel8_hv_hrow   r
        hfilt8_ld_u16   x1, v\r, 28, 29, 30
        add             x1, x1, x2
.endm

.macro  qpel8_hv_step   type, h_idx, r_new, r0, r1, r2, r3, r4, r5
        qpel8_hv_hrow   \r_new
        hvfilt8_s16     v6, v\r0, v\r1, v\r2, v\r3, v\r4, v\r5, v0, v1, v2, v3, 0
  .if \h_idx == 2
        sqrshrun        v4.8b, v\r2\().8h, #5
        urhadd          v6.8b, v6.8b, v4.8b
  .endif
  .if \h_idx == 3
        sqrshrun        v4.8b, v\r3\().8h, #5
        urhadd          v6.8b, v6.8b, v4.8b
  .endif
        store8          \type, v6, 5
.endm

.macro  qpel8_hv_func   type, name, h_idx
function ff_\type\()_h264_qpel8_\name\()_neon, export=1
        qpel8_const     w3
        sub             x1, x1, x2, lsl #1
        sub             x1, x1, #2
        qpel8_hv_hrow   16
        qpel8_hv_hrow   17
        qpel8_hv_hrow   18
        qpel8_hv_hrow   19
        qpel8_hv_hrow   20
        qpel8_hv_step   \type, \h_idx, 21, 16, 17, 18, 19, 20, 21
        qpel8_hv_step   \type, \h_idx, 16, 17, 18, 19, 20, 21, 16
        qpel8_hv_step   \type, \h_idx, 17, 18, 19, 20, 21, 16, 17
        qpel8_hv_step   \type, \h_idx, 18, 19, 20, 21, 16, 17, 18
        qpel8_hv_step   \type, \h_idx, 19, 20, 21, 16, 17, 18, 19
        qpel8_hv_step   \type, \h_idx, 20, 21, 16, 17, 18, 19, 20
        qpel8_hv_step   \type, \h_idx, 21, 16, 17, 18, 19, 20, 21
        qpel8_hv_step   \type, \h_idx, 16, 17, 18, 19, 20, 21, 16
        ret
endfunc
.endm

/* ----------------------------------------------------------------------------
 * Fused HV+V kernels: mc12, mc32 (16x16 & 8x8, put & avg)
 * Single-pass, zero-stack, zero-callee-spill, zero `ext`!
 * v16..v27 hold 6x 16-wide h16 rows; v0..v5 hold 6x raw 16B rows loaded
 * directly as part of the horizontal filter tap loads!
 * ---------------------------------------------------------------------------- */

.macro  qpel16_hvv_hrow rlo, rhi, sreg, v_off
        hfilt16_ld_u16  x1, v\rlo, v\rhi, 28, 29, 30, 31, \v_off, \sreg
        add             x1, x1, x2
.endm

.macro  qpel16_hvv_step type, v_off, nlo, nhi, snew, a0, b0, s0, a1, b1, s1, a2, b2, s2, a3, b3, s3, a4, b4, s4, a5, b5, s5
        qpel16_hvv_hrow \nlo, \nhi, \snew, \v_off
        hvfilt8_s16     v6, v\a0, v\a1, v\a2, v\a3, v\a4, v\a5, v28, v29, v30, v31, 0
        hvfilt8_s16     v6, v\b0, v\b1, v\b2, v\b3, v\b4, v\b5, v28, v29, v30, v31, 1
        vfilt16_u8      v28, v29, v\s0, v\s1, v\s2, v\s3, v\s4, v\s5, v30, v31
        urhadd          v6.16b, v6.16b, v28.16b
        store16         \type, v6, 28
.endm

.macro  qpel16_hvv_func type, name, v_off
function ff_\type\()_h264_qpel16_\name\()_neon, export=1
        qpel8_const     w3
        sub             x1, x1, x2, lsl #1
        sub             x1, x1, #2
        qpel16_hvv_hrow 16, 17, 0, \v_off
        qpel16_hvv_hrow 18, 19, 1, \v_off
        qpel16_hvv_hrow 20, 21, 2, \v_off
        qpel16_hvv_hrow 22, 23, 3, \v_off
        qpel16_hvv_hrow 24, 25, 4, \v_off
        mov             w4, #3                      // 6 + 6 + 4 = 16 rows
1:
        qpel16_hvv_step \type, \v_off, 26, 27, 5, 16, 17, 0, 18, 19, 1, 20, 21, 2, 22, 23, 3, 24, 25, 4, 26, 27, 5
        qpel16_hvv_step \type, \v_off, 16, 17, 0, 18, 19, 1, 20, 21, 2, 22, 23, 3, 24, 25, 4, 26, 27, 5, 16, 17, 0
        qpel16_hvv_step \type, \v_off, 18, 19, 1, 20, 21, 2, 22, 23, 3, 24, 25, 4, 26, 27, 5, 16, 17, 0, 18, 19, 1
        qpel16_hvv_step \type, \v_off, 20, 21, 2, 22, 23, 3, 24, 25, 4, 26, 27, 5, 16, 17, 0, 18, 19, 1, 20, 21, 2
        subs            w4, w4, #1
        b.eq            2f
        qpel16_hvv_step \type, \v_off, 22, 23, 3, 24, 25, 4, 26, 27, 5, 16, 17, 0, 18, 19, 1, 20, 21, 2, 22, 23, 3
        qpel16_hvv_step \type, \v_off, 24, 25, 4, 26, 27, 5, 16, 17, 0, 18, 19, 1, 20, 21, 2, 22, 23, 3, 24, 25, 4
        b               1b
2:
        ret
endfunc
.endm

.macro  qpel8_hvv_hrow  r, sreg, v_off
        hfilt8_ld_u16   x1, v\r, 28, 29, 30, \v_off, \sreg
        add             x1, x1, x2
.endm

.macro  qpel8_hvv_step  type, v_off, rnew, snew, r0, s0, r1, s1, r2, s2, r3, s3, r4, s4, r5, s5
        qpel8_hvv_hrow  \rnew, \snew, \v_off
        hvfilt8_s16     v6, v\r0, v\r1, v\r2, v\r3, v\r4, v\r5, v28, v29, v30, v31, 0
        vfilt8_u8       v28, v\s0, v\s1, v\s2, v\s3, v\s4, v\s5, v30, v31
        urhadd          v6.8b, v6.8b, v28.8b
        store8          \type, v6, 28
.endm

.macro  qpel8_hvv_func  type, name, v_off
function ff_\type\()_h264_qpel8_\name\()_neon, export=1
        qpel8_const     w3
        sub             x1, x1, x2, lsl #1
        sub             x1, x1, #2
        qpel8_hvv_hrow  16, 0, \v_off
        qpel8_hvv_hrow  17, 1, \v_off
        qpel8_hvv_hrow  18, 2, \v_off
        qpel8_hvv_hrow  19, 3, \v_off
        qpel8_hvv_hrow  20, 4, \v_off
        qpel8_hvv_step  \type, \v_off, 21, 5, 16, 0, 17, 1, 18, 2, 19, 3, 20, 4, 21, 5
        qpel8_hvv_step  \type, \v_off, 16, 0, 17, 1, 18, 2, 19, 3, 20, 4, 21, 5, 16, 0
        qpel8_hvv_step  \type, \v_off, 17, 1, 18, 2, 19, 3, 20, 4, 21, 5, 16, 0, 17, 1
        qpel8_hvv_step  \type, \v_off, 18, 2, 19, 3, 20, 4, 21, 5, 16, 0, 17, 1, 18, 2
        qpel8_hvv_step  \type, \v_off, 19, 3, 20, 4, 21, 5, 16, 0, 17, 1, 18, 2, 19, 3
        qpel8_hvv_step  \type, \v_off, 20, 4, 21, 5, 16, 0, 17, 1, 18, 2, 19, 3, 20, 4
        qpel8_hvv_step  \type, \v_off, 21, 5, 16, 0, 17, 1, 18, 2, 19, 3, 20, 4, 21, 5
        qpel8_hvv_step  \type, \v_off, 16, 0, 17, 1, 18, 2, 19, 3, 20, 4, 21, 5, 16, 0
        ret
endfunc
.endm

/* ----------------------------------------------------------------------------
 * Fused H+V diagonal kernels: mc11, mc31, mc13, mc33 (16x16 & 8x8, put & avg)
 * Single-pass, zero-stack, zero `ext`! V ring in v16..v21, H computed on the fly.
 * ---------------------------------------------------------------------------- */

.macro  qpel16_diag_step type, r_new, r0, r1, r2, r3, r4, r5
        ldr             q\r_new, [x1]
        add             x1, x1, x2
        vfilt16_u8      v24, v25, v\r0, v\r1, v\r2, v\r3, v\r4, v\r5, v0, v1
        hfilt16_ld_u16  x5, v26, v27, 28, 29, 30, 31
        add             x5, x5, x2
        sqrshrun        v26.8b,  v26.8h, #5
        sqrshrun2       v26.16b, v27.8h, #5
        urhadd          v24.16b, v24.16b, v26.16b
        store16         \type, v24, 30
.endm

.macro  qpel16_diag_core type
.L\type\()_qpel16_diag:
        qpel8_const     w3
        ldr             q16, [x1]
        add             x1, x1, x2
        ldr             q17, [x1]
        add             x1, x1, x2
        ldr             q18, [x1]
        add             x1, x1, x2
        ldr             q19, [x1]
        add             x1, x1, x2
        ldr             q20, [x1]
        add             x1, x1, x2
        mov             w4, #3                      // 6 + 6 + 4 = 16 rows
1:
        qpel16_diag_step \type, 21, 16, 17, 18, 19, 20, 21
        qpel16_diag_step \type, 16, 17, 18, 19, 20, 21, 16
        qpel16_diag_step \type, 17, 18, 19, 20, 21, 16, 17
        qpel16_diag_step \type, 18, 19, 20, 21, 16, 17, 18
        subs            w4, w4, #1
        b.eq            2f
        qpel16_diag_step \type, 19, 20, 21, 16, 17, 18, 19
        qpel16_diag_step \type, 20, 21, 16, 17, 18, 19, 20
        b               1b
2:
        ret

function ff_\type\()_h264_qpel16_mc11_neon, export=1
        sub             x5, x1, #2
        sub             x1, x1, x2, lsl #1
        b               .L\type\()_qpel16_diag
endfunc

function ff_\type\()_h264_qpel16_mc31_neon, export=1
        sub             x5, x1, #2
        add             x1, x1, #1
        sub             x1, x1, x2, lsl #1
        b               .L\type\()_qpel16_diag
endfunc

function ff_\type\()_h264_qpel16_mc13_neon, export=1
        add             x5, x1, x2
        sub             x5, x5, #2
        sub             x1, x1, x2, lsl #1
        b               .L\type\()_qpel16_diag
endfunc

function ff_\type\()_h264_qpel16_mc33_neon, export=1
        add             x5, x1, x2
        sub             x5, x5, #2
        add             x1, x1, #1
        sub             x1, x1, x2, lsl #1
        b               .L\type\()_qpel16_diag
endfunc
.endm

.macro  qpel8_diag_step type, r_new, r0, r1, r2, r3, r4, r5
        ldr             d\r_new, [x1]
        add             x1, x1, x2
        vfilt8_u8       v24, v\r0, v\r1, v\r2, v\r3, v\r4, v\r5, v0, v1
        hfilt8_ld_u16   x5, v26, 28, 29, 30
        add             x5, x5, x2
        sqrshrun        v26.8b, v26.8h, #5
        urhadd          v24.8b, v24.8b, v26.8b
        store8          \type, v24, 30
.endm

.macro  qpel8_diag_core type
.L\type\()_qpel8_diag:
        qpel8_const     w3
        ldr             d16, [x1]
        add             x1, x1, x2
        ldr             d17, [x1]
        add             x1, x1, x2
        ldr             d18, [x1]
        add             x1, x1, x2
        ldr             d19, [x1]
        add             x1, x1, x2
        ldr             d20, [x1]
        add             x1, x1, x2
        qpel8_diag_step \type, 21, 16, 17, 18, 19, 20, 21
        qpel8_diag_step \type, 16, 17, 18, 19, 20, 21, 16
        qpel8_diag_step \type, 17, 18, 19, 20, 21, 16, 17
        qpel8_diag_step \type, 18, 19, 20, 21, 16, 17, 18
        qpel8_diag_step \type, 19, 20, 21, 16, 17, 18, 19
        qpel8_diag_step \type, 20, 21, 16, 17, 18, 19, 20
        qpel8_diag_step \type, 21, 16, 17, 18, 19, 20, 21
        qpel8_diag_step \type, 16, 17, 18, 19, 20, 21, 16
        ret

function ff_\type\()_h264_qpel8_mc11_neon, export=1
        sub             x5, x1, #2
        sub             x1, x1, x2, lsl #1
        b               .L\type\()_qpel8_diag
endfunc

function ff_\type\()_h264_qpel8_mc31_neon, export=1
        sub             x5, x1, #2
        add             x1, x1, #1
        sub             x1, x1, x2, lsl #1
        b               .L\type\()_qpel8_diag
endfunc

function ff_\type\()_h264_qpel8_mc13_neon, export=1
        add             x5, x1, x2
        sub             x5, x5, #2
        sub             x1, x1, x2, lsl #1
        b               .L\type\()_qpel8_diag
endfunc

function ff_\type\()_h264_qpel8_mc33_neon, export=1
        add             x5, x1, x2
        sub             x5, x5, #2
        add             x1, x1, #1
        sub             x1, x1, x2, lsl #1
        b               .L\type\()_qpel8_diag
endfunc
.endm

/* Emit all 60 8-bit H.264 qpel functions (15 modes x 2 sizes x put/avg) */
.macro  h264_qpel8bit_all type
        qpel16_h_func   \type, mc20, -1
        qpel16_h_func   \type, mc10,  2
        qpel16_h_func   \type, mc30,  3
        qpel8_h_func    \type, mc20, -1
        qpel8_h_func    \type, mc10,  2
        qpel8_h_func    \type, mc30,  3

        qpel16_v_func   \type, mc02,  0
        qpel16_v_func   \type, mc01,  2
        qpel16_v_func   \type, mc03,  3
        qpel8_v_func    \type, mc02,  0
        qpel8_v_func    \type, mc01,  2
        qpel8_v_func    \type, mc03,  3

        qpel16_hv_func  \type, mc22,  0
        qpel16_hv_func  \type, mc21,  2
        qpel16_hv_func  \type, mc23,  3
        qpel8_hv_func   \type, mc22,  0
        qpel8_hv_func   \type, mc21,  2
        qpel8_hv_func   \type, mc23,  3

        qpel16_hvv_func \type, mc12,  2
        qpel16_hvv_func \type, mc32,  3
        qpel8_hvv_func  \type, mc12,  2
        qpel8_hvv_func  \type, mc32,  3

        qpel16_diag_core \type
        qpel8_diag_core  \type
.endm

        h264_qpel8bit_all put
        h264_qpel8bit_all avg

        .p2align 6

//trashes v0-v4
.macro lowpass_8_10_v   r0,  r1,  r2,  r3,  r4,  r5,  r6,  d0,  d1
        add             v2.8h,      \r2\().8h,   \r3\().8h
        add             v0.8h,      \r3\().8h,   \r4\().8h
        add             v4.8h,      \r1\().8h,   \r4\().8h
        add             v1.8h,      \r2\().8h,   \r5\().8h

        add             \d0\().8h,  \r0\().8h,   \r5\().8h
        add             \d1\().8h,  \r1\().8h,   \r6\().8h
        mla             \d0\().8h,  v2.8h,       v6.h[1]
        mla             \d1\().8h,  v0.8h,       v6.h[1]
        mul             v2.8h,      v4.8h,       v6.h[0]
        mul             v0.8h,      v1.8h,       v6.h[0]
        uqsub           \d0\().8h,  \d0\().8h,   v2.8h
        uqsub           \d1\().8h,  \d1\().8h,   v0.8h

        mvni            v0.8h,      #0xFC,       lsl #8 // 1023 for clipping

        urshr           \d0\().8h,  \d0\().8h,   #5
        urshr           \d1\().8h,  \d1\().8h,   #5

        umin            \d0\().8h,  \d0\().8h,   v0.8h
        umin            \d1\().8h,  \d1\().8h,   v0.8h
.endm

.macro  h264_qpel_v_lowpass_10 type
function \type\()_h264_qpel16_v_lowpass_neon_10
        mov             x4,  x30
        bl              \type\()_h264_qpel8_v_lowpass_neon_10
        sub             x1,  x1,  x3, lsl #2
        bl              \type\()_h264_qpel8_v_lowpass_neon_10
        sub             x0,  x0,  x2, lsl #4
        add             x0,  x0,  #16
        sub             x1,  x1,  x3, lsl #4
        sub             x1,  x1,  x3, lsl #2
        add             x1,  x1,  #16
        bl              \type\()_h264_qpel8_v_lowpass_neon_10
        sub             x1,  x1,  x3, lsl #2
        mov             x30, x4
endfunc

function \type\()_h264_qpel8_v_lowpass_neon_10
        ld1             {v16.8h}, [x1], x3
        ld1             {v17.8h}, [x1], x3
        ld1             {v18.8h}, [x1], x3
        ld1             {v19.8h}, [x1], x3
        ld1             {v20.8h}, [x1], x3
        ld1             {v21.8h}, [x1], x3
        ld1             {v22.8h}, [x1], x3
        ld1             {v23.8h}, [x1], x3
        ld1             {v24.8h}, [x1], x3
        ld1             {v25.8h}, [x1], x3
        ld1             {v26.8h}, [x1], x3
        ld1             {v27.8h}, [x1], x3
        ld1             {v28.8h}, [x1]

        lowpass_8_10_v  v16, v17, v18, v19, v20, v21, v22, v16, v17
        lowpass_8_10_v  v18, v19, v20, v21, v22, v23, v24, v18, v19
        lowpass_8_10_v  v20, v21, v22, v23, v24, v25, v26, v20, v21
        lowpass_8_10_v  v22, v23, v24, v25, v26, v27, v28, v22, v23

  .ifc \type,avg
        ld1             {v24.8h},  [x0], x2
        ld1             {v25.8h}, [x0], x2
        ld1             {v26.8h}, [x0], x2
        urhadd          v16.8h, v16.8h, v24.8h
        ld1             {v27.8h}, [x0], x2
        urhadd          v17.8h, v17.8h, v25.8h
        ld1             {v28.8h}, [x0], x2
        urhadd          v18.8h, v18.8h, v26.8h
        ld1             {v29.8h}, [x0], x2
        urhadd          v19.8h, v19.8h, v27.8h
        ld1             {v30.8h}, [x0], x2
        urhadd          v20.8h, v20.8h, v28.8h
        ld1             {v31.8h}, [x0], x2
        urhadd          v21.8h, v21.8h, v29.8h
        urhadd          v22.8h, v22.8h, v30.8h
        urhadd          v23.8h, v23.8h, v31.8h
        sub             x0,  x0,  x2,  lsl #3
  .endif

        st1             {v16.8h}, [x0], x2
        st1             {v17.8h}, [x0], x2
        st1             {v18.8h}, [x0], x2
        st1             {v19.8h}, [x0], x2
        st1             {v20.8h}, [x0], x2
        st1             {v21.8h}, [x0], x2
        st1             {v22.8h}, [x0], x2
        st1             {v23.8h}, [x0], x2

        ret
endfunc
.endm

        h264_qpel_v_lowpass_10 put
        h264_qpel_v_lowpass_10 avg

.macro  h264_qpel_v_lowpass_l2_10 type
function \type\()_h264_qpel16_v_lowpass_l2_neon_10
        mov             x4,  x30
        bl              \type\()_h264_qpel8_v_lowpass_l2_neon_10
        sub             x1,  x1,  x3, lsl #2
        bl              \type\()_h264_qpel8_v_lowpass_l2_neon_10
        sub             x0,  x0,  x3, lsl #4
        sub             x12, x12, x2, lsl #4
        add             x0,  x0,  #16
        add             x12, x12, #16
        sub             x1,  x1,  x3, lsl #4
        sub             x1,  x1,  x3, lsl #2
        add             x1,  x1,  #16
        bl              \type\()_h264_qpel8_v_lowpass_l2_neon_10
        sub             x1,  x1,  x3, lsl #2
        mov             x30, x4
endfunc

function \type\()_h264_qpel8_v_lowpass_l2_neon_10
        ld1             {v16.8h}, [x1], x3
        ld1             {v17.8h}, [x1], x3
        ld1             {v18.8h}, [x1], x3
        ld1             {v19.8h}, [x1], x3
        ld1             {v20.8h}, [x1], x3
        ld1             {v21.8h}, [x1], x3
        ld1             {v22.8h}, [x1], x3
        ld1             {v23.8h}, [x1], x3
        ld1             {v24.8h}, [x1], x3
        ld1             {v25.8h}, [x1], x3
        ld1             {v26.8h}, [x1], x3
        ld1             {v27.8h}, [x1], x3
        ld1             {v28.8h}, [x1]

        lowpass_8_10_v  v16, v17, v18, v19, v20, v21, v22, v16, v17
        lowpass_8_10_v  v18, v19, v20, v21, v22, v23, v24, v18, v19
        lowpass_8_10_v  v20, v21, v22, v23, v24, v25, v26, v20, v21
        lowpass_8_10_v  v22, v23, v24, v25, v26, v27, v28, v22, v23

        ld1             {v24.8h},  [x12], x2
        ld1             {v25.8h},  [x12], x2
        ld1             {v26.8h},  [x12], x2
        ld1             {v27.8h},  [x12], x2
        ld1             {v28.8h},  [x12], x2
        urhadd          v16.8h, v24.8h, v16.8h
        urhadd          v17.8h, v25.8h, v17.8h
        ld1             {v29.8h},  [x12], x2
        urhadd          v18.8h, v26.8h, v18.8h
        urhadd          v19.8h, v27.8h, v19.8h
        ld1             {v30.8h}, [x12], x2
        urhadd          v20.8h, v28.8h, v20.8h
        urhadd          v21.8h, v29.8h, v21.8h
        ld1             {v31.8h}, [x12], x2
        urhadd          v22.8h, v30.8h, v22.8h
        urhadd          v23.8h, v31.8h, v23.8h

  .ifc \type,avg
        ld1             {v24.8h}, [x0], x3
        ld1             {v25.8h}, [x0], x3
        ld1             {v26.8h}, [x0], x3
        urhadd          v16.8h, v16.8h, v24.8h
        ld1             {v27.8h}, [x0], x3
        urhadd          v17.8h, v17.8h, v25.8h
        ld1             {v28.8h}, [x0], x3
        urhadd          v18.8h, v18.8h, v26.8h
        ld1             {v29.8h}, [x0], x3
        urhadd          v19.8h, v19.8h, v27.8h
        ld1             {v30.8h}, [x0], x3
        urhadd          v20.8h, v20.8h, v28.8h
        ld1             {v31.8h}, [x0], x3
        urhadd          v21.8h, v21.8h, v29.8h
        urhadd          v22.8h, v22.8h, v30.8h
        urhadd          v23.8h, v23.8h, v31.8h
        sub             x0,  x0,  x3,  lsl #3
  .endif

        st1             {v16.8h}, [x0], x3
        st1             {v17.8h}, [x0], x3
        st1             {v18.8h}, [x0], x3
        st1             {v19.8h}, [x0], x3
        st1             {v20.8h}, [x0], x3
        st1             {v21.8h}, [x0], x3
        st1             {v22.8h}, [x0], x3
        st1             {v23.8h}, [x0], x3

        ret
endfunc
.endm

        h264_qpel_v_lowpass_l2_10 put
        h264_qpel_v_lowpass_l2_10 avg

.macro  h264_qpel8_v_10 type
function ff_\type\()_h264_qpel8_mc01_neon_10, export=1
        mov             x14, x30
        mov             x12, x1
\type\()_h264_qpel8_mc01_10:
        lowpass_const   w3
        mov             x3,  x2
        sub             x1,  x1,  x2, lsl #1
        bl              \type\()_h264_qpel8_v_lowpass_l2_neon_10
        ret             x14
endfunc

function ff_\type\()_h264_qpel8_mc02_neon_10, export=1
        mov             x14, x30
        lowpass_const   w3
        sub             x1,  x1,  x2, lsl #1
        mov             x3,  x2
        bl              \type\()_h264_qpel8_v_lowpass_neon_10
        ret             x14
endfunc

function ff_\type\()_h264_qpel8_mc03_neon_10, export=1
        mov             x14, x30
        add             x12, x1,  x2
        b               \type\()_h264_qpel8_mc01_10
endfunc
.endm

        h264_qpel8_v_10 put
        h264_qpel8_v_10 avg

.macro  h264_qpel16_v_10 type
function ff_\type\()_h264_qpel16_mc01_neon_10, export=1
        mov             x14, x30
        mov             x12, x1
\type\()_h264_qpel16_mc01_10:
        lowpass_const   w3
        mov             x3,  x2
        sub             x1,  x1,  x2, lsl #1
        bl              \type\()_h264_qpel16_v_lowpass_l2_neon_10
        ret             x14
endfunc

function ff_\type\()_h264_qpel16_mc02_neon_10, export=1
        mov             x14, x30
        lowpass_const   w3
        sub             x1,  x1,  x2, lsl #1
        mov             x3,  x2
        bl              \type\()_h264_qpel16_v_lowpass_neon_10
        ret             x14
endfunc

function ff_\type\()_h264_qpel16_mc03_neon_10, export=1
        mov             x14, x30
        add             x12, x1,  x2
        b               \type\()_h264_qpel16_mc01_10
endfunc
.endm

        h264_qpel16_v_10 put
        h264_qpel16_v_10 avg

/* ----------------------------------------------------------------------------
 * 10-bit H.264 Missing QPel Kernels: mc00, mc22, mc21, mc23, mc12, mc32
 * (put & avg, 16x16 & 8x8 — 24 functions, single-pass, zero-stack, zero-ext!)
 * ---------------------------------------------------------------------------- */

.macro  h264_qpel16_mc00_10     type
function ff_\type\()_h264_qpel16_mc00_neon_10, export=1
        add             x3,  x1,  x2
        add             x4,  x0,  x2
        lsl             x5,  x2,  #1
        mov             w6,  #4
1:      ldp             q0,  q1,  [x1]
        ldp             q2,  q3,  [x3]
        add             x1,  x1,  x5
        add             x3,  x3,  x5
        ldp             q16, q17, [x1]
        ldp             q18, q19, [x3]
        add             x1,  x1,  x5
        add             x3,  x3,  x5
  .ifc \type, avg
        ldp             q4,  q5,  [x0]
        ldp             q6,  q7,  [x4]
        urhadd          v0.8h,  v0.8h,  v4.8h
        urhadd          v1.8h,  v1.8h,  v5.8h
        urhadd          v2.8h,  v2.8h,  v6.8h
        urhadd          v3.8h,  v3.8h,  v7.8h
        stp             q0,  q1,  [x0]
        stp             q2,  q3,  [x4]
        add             x0,  x0,  x5
        add             x4,  x4,  x5
        ldp             q4,  q5,  [x0]
        ldp             q6,  q7,  [x4]
        urhadd          v16.8h, v16.8h, v4.8h
        urhadd          v17.8h, v17.8h, v5.8h
        urhadd          v18.8h, v18.8h, v6.8h
        urhadd          v19.8h, v19.8h, v7.8h
        stp             q16, q17, [x0]
        stp             q18, q19, [x4]
        add             x0,  x0,  x5
        add             x4,  x4,  x5
  .else
        stp             q0,  q1,  [x0]
        stp             q2,  q3,  [x4]
        add             x0,  x0,  x5
        add             x4,  x4,  x5
        stp             q16, q17, [x0]
        stp             q18, q19, [x4]
        add             x0,  x0,  x5
        add             x4,  x4,  x5
  .endif
        subs            w6,  w6,  #1
        b.ne            1b
        ret
endfunc
.endm

.macro  qpel8_mc00_10_pair      type, advance=1
        ldr             q0,  [x1]
        ldr             q1,  [x3]
  .ifc \type, avg
        ldr             q2,  [x0]
        ldr             q3,  [x4]
        urhadd          v0.8h, v0.8h, v2.8h
        urhadd          v1.8h, v1.8h, v3.8h
  .endif
        str             q0,  [x0]
        str             q1,  [x4]
  .if \advance
        add             x1,  x1,  x5
        add             x3,  x3,  x5
        add             x0,  x0,  x5
        add             x4,  x4,  x5
  .endif
.endm

.macro  h264_qpel8_mc00_10      type
function ff_\type\()_h264_qpel8_mc00_neon_10, export=1
        add             x3,  x1,  x2
        add             x4,  x0,  x2
        lsl             x5,  x2,  #1
        qpel8_mc00_10_pair \type, 1
        qpel8_mc00_10_pair \type, 1
        qpel8_mc00_10_pair \type, 1
        qpel8_mc00_10_pair \type, 0
        ret
endfunc
.endm

        h264_qpel16_mc00_10 put
        h264_qpel16_mc00_10 avg
        h264_qpel8_mc00_10  put
        h264_qpel8_mc00_10  avg

.macro  qpel10_hv_const r
        lowpass_const   \r                              // v6.h[0]=5, v6.h[1]=20
        movi            v7.8h,  #0x40, lsl #8           // 16384 bias
        movi            v22.8h, #0x02, lsl #8           // 512 unbias
        mvni            v23.8h, #0xFC, lsl #8           // 1023 max
        movi            v24.8h, #0                      // 0 min
.endm

.macro  store8_10       type, v, tmp
  .ifc \type, avg
        ldr             q\tmp, [x0]
        urhadd          v\v\().8h, v\v\().8h, v\tmp\().8h
  .endif
        st1             {v\v\().8h}, [x0], x2
.endm

// 8-wide 10-bit horizontal 6-tap filter loaded directly from [\base, #0..#10]
// into signed int16 biased by -16384 (H' = H - 16384 in [-26614, +26582]).
// Zero `ext`, zero overread past s[10]!
// If \save_off == 4 or 6, retains raw s[0..7] or s[1..8] in q\save_reg.
.macro  hfilt8_10_ld    base, dst, t0, t1, t2, t3, save_off=-1, save_reg=0
        ldr             q\t0, [\base]
        ldur            q\t1, [\base, #10]
        add             v\dst\().8h, v\t0\().8h, v\t1\().8h
        sub             v\dst\().8h, v\dst\().8h, v7.8h
  .if \save_off == 4
        ldur            q\save_reg, [\base, #4]
        ldur            q\t2, [\base, #6]
        add             v\t2\().8h, v\save_reg\().8h, v\t2\().8h
  .elseif \save_off == 6
        ldur            q\t2, [\base, #4]
        ldur            q\save_reg, [\base, #6]
        add             v\t2\().8h, v\t2\().8h, v\save_reg\().8h
  .else
        ldur            q\t2, [\base, #4]
        ldur            q\t3, [\base, #6]
        add             v\t2\().8h, v\t2\().8h, v\t3\().8h
  .endif
        ldur            q\t0, [\base, #2]
        ldur            q\t1, [\base, #8]
        mla             v\dst\().8h, v\t2\().8h, v6.h[1]
        add             v\t0\().8h, v\t0\().8h, v\t1\().8h
        mls             v\dst\().8h, v\t0\().8h, v6.h[0]
.endm

// 8-wide 10-bit HV vertical 6-tap filter on biased int16 rows r0..r5 -> clipped [0,1023] in v\dst.8h.
.macro  hvfilt8_10_s16  dst, r0, r1, r2, r3, r4, r5, a1
        saddl           v\dst\().4s, v\r0\().4h, v\r5\().4h
        saddl2          v\a1\().4s,  v\r0\().8h, v\r5\().8h
        smlal           v\dst\().4s, v\r2\().4h, v6.h[1]
        smlal2          v\a1\().4s,  v\r2\().8h, v6.h[1]
        smlal           v\dst\().4s, v\r3\().4h, v6.h[1]
        smlal2          v\a1\().4s,  v\r3\().8h, v6.h[1]
        smlsl           v\dst\().4s, v\r1\().4h, v6.h[0]
        smlsl2          v\a1\().4s,  v\r1\().8h, v6.h[0]
        smlsl           v\dst\().4s, v\r4\().4h, v6.h[0]
        smlsl2          v\a1\().4s,  v\r4\().8h, v6.h[0]
        rshrn           v\dst\().4h, v\dst\().4s, #10
        rshrn2          v\dst\().8h, v\a1\().4s,  #10
        add             v\dst\().8h, v\dst\().8h, v22.8h
        smax            v\dst\().8h, v\dst\().8h, v24.8h
        smin            v\dst\().8h, v\dst\().8h, v23.8h
.endm

// 8-wide 10-bit vertical 6-tap filter on raw uint16 rows s0..s5 -> clipped [0,1023] in v\dst.8h.
.macro  vfilt8_10_u16   dst, s0, s1, s2, s3, s4, s5, t0, t1
        add             v\dst\().8h, v\s0\().8h, v\s5\().8h
        add             v\t0\().8h,  v\s2\().8h, v\s3\().8h
        add             v\t1\().8h,  v\s1\().8h, v\s4\().8h
        mla             v\dst\().8h, v\t0\().8h, v6.h[1]
        mul             v\t1\().8h,  v\t1\().8h, v6.h[0]
        uqsub           v\dst\().8h, v\dst\().8h, v\t1\().8h
        urshr           v\dst\().8h, v\dst\().8h, #5
        umin            v\dst\().8h, v\dst\().8h, v23.8h
.endm

/* 10-bit HV kernels: mc22, mc21, mc23 (8x8 and 16x16, put & avg) */

.macro  qpel8_10_hv_hrow r
        hfilt8_10_ld    x1, \r, 28, 29, 30, 31
        add             x1, x1, x2
.endm

.macro  qpel8_10_hv_step type, h_idx, r_new, r0, r1, r2, r3, r4, r5
        qpel8_10_hv_hrow \r_new
        hvfilt8_10_s16  25, \r0, \r1, \r2, \r3, \r4, \r5, 26
  .if \h_idx == 2
        srshr           v27.8h, v\r2\().8h, #5
        add             v27.8h, v27.8h, v22.8h
        smax            v27.8h, v27.8h, v24.8h
        smin            v27.8h, v27.8h, v23.8h
        urhadd          v25.8h, v25.8h, v27.8h
  .endif
  .if \h_idx == 3
        srshr           v27.8h, v\r3\().8h, #5
        add             v27.8h, v27.8h, v22.8h
        smax            v27.8h, v27.8h, v24.8h
        smin            v27.8h, v27.8h, v23.8h
        urhadd          v25.8h, v25.8h, v27.8h
  .endif
        store8_10       \type, 25, 28
.endm

.macro  qpel8_10_hv_func type, name, h_idx
function ff_\type\()_h264_qpel8_\name\()_neon_10, export=1
        qpel10_hv_const w3
        sub             x1, x1, x2, lsl #1
        sub             x1, x1, #4
        qpel8_10_hv_hrow 16
        qpel8_10_hv_hrow 17
        qpel8_10_hv_hrow 18
        qpel8_10_hv_hrow 19
        qpel8_10_hv_hrow 20
        qpel8_10_hv_step \type, \h_idx, 21, 16, 17, 18, 19, 20, 21
        qpel8_10_hv_step \type, \h_idx, 16, 17, 18, 19, 20, 21, 16
        qpel8_10_hv_step \type, \h_idx, 17, 18, 19, 20, 21, 16, 17
        qpel8_10_hv_step \type, \h_idx, 18, 19, 20, 21, 16, 17, 18
        qpel8_10_hv_step \type, \h_idx, 19, 20, 21, 16, 17, 18, 19
        qpel8_10_hv_step \type, \h_idx, 20, 21, 16, 17, 18, 19, 20
        qpel8_10_hv_step \type, \h_idx, 21, 16, 17, 18, 19, 20, 21
        qpel8_10_hv_step \type, \h_idx, 16, 17, 18, 19, 20, 21, 16
        ret
endfunc
.endm

.macro  qpel16_10_hv_func type, name, h_idx
function ff_\type\()_h264_qpel16_\name\()_neon_10, export=1
        qpel10_hv_const w3
        sub             x1, x1, x2, lsl #1
        sub             x1, x1, #4
        mov             x5, x0
        mov             x6, x1
        mov             w7, #2
10:
        qpel8_10_hv_hrow 16
        qpel8_10_hv_hrow 17
        qpel8_10_hv_hrow 18
        qpel8_10_hv_hrow 19
        qpel8_10_hv_hrow 20
        mov             w4, #3                  // 6 + 6 + 4 = 16 rows
1:
        qpel8_10_hv_step \type, \h_idx, 21, 16, 17, 18, 19, 20, 21
        qpel8_10_hv_step \type, \h_idx, 16, 17, 18, 19, 20, 21, 16
        qpel8_10_hv_step \type, \h_idx, 17, 18, 19, 20, 21, 16, 17
        qpel8_10_hv_step \type, \h_idx, 18, 19, 20, 21, 16, 17, 18
        subs            w4, w4, #1
        b.eq            2f
        qpel8_10_hv_step \type, \h_idx, 19, 20, 21, 16, 17, 18, 19
        qpel8_10_hv_step \type, \h_idx, 20, 21, 16, 17, 18, 19, 20
        b               1b
2:
        add             x5, x5, #16
        add             x6, x6, #16
        mov             x0, x5
        mov             x1, x6
        subs            w7, w7, #1
        b.ne            10b
        ret
endfunc
.endm

/* 10-bit Fused HV+V kernels: mc12, mc32 (8x8 and 16x16, put & avg) */

.macro  qpel8_10_hvv_hrow r, sreg, v_off
        hfilt8_10_ld    x1, \r, 28, 29, 30, 31, \v_off, \sreg
        add             x1, x1, x2
.endm

.macro  qpel8_10_hvv_step type, v_off, rnew, snew, r0, s0, r1, s1, r2, s2, r3, s3, r4, s4, r5, s5
        qpel8_10_hvv_hrow \rnew, \snew, \v_off
        hvfilt8_10_s16  25, \r0, \r1, \r2, \r3, \r4, \r5, 26
        vfilt8_10_u16   27, \s0, \s1, \s2, \s3, \s4, \s5, 28, 29
        urhadd          v25.8h, v25.8h, v27.8h
        store8_10       \type, 25, 28
.endm

.macro  qpel8_10_hvv_func type, name, v_off
function ff_\type\()_h264_qpel8_\name\()_neon_10, export=1
        qpel10_hv_const w3
        sub             x1, x1, x2, lsl #1
        sub             x1, x1, #4
        qpel8_10_hvv_hrow 16, 0, \v_off
        qpel8_10_hvv_hrow 17, 1, \v_off
        qpel8_10_hvv_hrow 18, 2, \v_off
        qpel8_10_hvv_hrow 19, 3, \v_off
        qpel8_10_hvv_hrow 20, 4, \v_off
        qpel8_10_hvv_step \type, \v_off, 21, 5, 16, 0, 17, 1, 18, 2, 19, 3, 20, 4, 21, 5
        qpel8_10_hvv_step \type, \v_off, 16, 0, 17, 1, 18, 2, 19, 3, 20, 4, 21, 5, 16, 0
        qpel8_10_hvv_step \type, \v_off, 17, 1, 18, 2, 19, 3, 20, 4, 21, 5, 16, 0, 17, 1
        qpel8_10_hvv_step \type, \v_off, 18, 2, 19, 3, 20, 4, 21, 5, 16, 0, 17, 1, 18, 2
        qpel8_10_hvv_step \type, \v_off, 19, 3, 20, 4, 21, 5, 16, 0, 17, 1, 18, 2, 19, 3
        qpel8_10_hvv_step \type, \v_off, 20, 4, 21, 5, 16, 0, 17, 1, 18, 2, 19, 3, 20, 4
        qpel8_10_hvv_step \type, \v_off, 21, 5, 16, 0, 17, 1, 18, 2, 19, 3, 20, 4, 21, 5
        qpel8_10_hvv_step \type, \v_off, 16, 0, 17, 1, 18, 2, 19, 3, 20, 4, 21, 5, 16, 0
        ret
endfunc
.endm

.macro  qpel16_10_hvv_func type, name, v_off
function ff_\type\()_h264_qpel16_\name\()_neon_10, export=1
        qpel10_hv_const w3
        sub             x1, x1, x2, lsl #1
        sub             x1, x1, #4
        mov             x5, x0
        mov             x6, x1
        mov             w7, #2
10:
        qpel8_10_hvv_hrow 16, 0, \v_off
        qpel8_10_hvv_hrow 17, 1, \v_off
        qpel8_10_hvv_hrow 18, 2, \v_off
        qpel8_10_hvv_hrow 19, 3, \v_off
        qpel8_10_hvv_hrow 20, 4, \v_off
        mov             w4, #3                  // 6 + 6 + 4 = 16 rows
1:
        qpel8_10_hvv_step \type, \v_off, 21, 5, 16, 0, 17, 1, 18, 2, 19, 3, 20, 4, 21, 5
        qpel8_10_hvv_step \type, \v_off, 16, 0, 17, 1, 18, 2, 19, 3, 20, 4, 21, 5, 16, 0
        qpel8_10_hvv_step \type, \v_off, 17, 1, 18, 2, 19, 3, 20, 4, 21, 5, 16, 0, 17, 1
        qpel8_10_hvv_step \type, \v_off, 18, 2, 19, 3, 20, 4, 21, 5, 16, 0, 17, 1, 18, 2
        subs            w4, w4, #1
        b.eq            2f
        qpel8_10_hvv_step \type, \v_off, 19, 3, 20, 4, 21, 5, 16, 0, 17, 1, 18, 2, 19, 3
        qpel8_10_hvv_step \type, \v_off, 20, 4, 21, 5, 16, 0, 17, 1, 18, 2, 19, 3, 20, 4
        b               1b
2:
        add             x5, x5, #16
        add             x6, x6, #16
        mov             x0, x5
        mov             x1, x6
        subs            w7, w7, #1
        b.ne            10b
        ret
endfunc
.endm

.macro  h264_qpel10_hv_all type
        qpel16_10_hv_func  \type, mc22, 0
        qpel16_10_hv_func  \type, mc21, 2
        qpel16_10_hv_func  \type, mc23, 3
        qpel8_10_hv_func   \type, mc22, 0
        qpel8_10_hv_func   \type, mc21, 2
        qpel8_10_hv_func   \type, mc23, 3

        qpel16_10_hvv_func \type, mc12, 4
        qpel16_10_hvv_func \type, mc32, 6
        qpel8_10_hvv_func  \type, mc12, 4
        qpel8_10_hvv_func  \type, mc32, 6
.endm

        h264_qpel10_hv_all put
        h264_qpel10_hv_all avg

/* ----------------------------------------------------------------------------
 * 10-bit H-only (mc10, mc20, mc30) & Fused Diagonal (mc11, mc31, mc13, mc33)
 * Zero `ext`, zero stack spills, direct tap loads!
 * ---------------------------------------------------------------------------- */

// 8-wide 10-bit horizontal 6-tap -> clipped [0, 1023] in v\dst.8h.
// Requires: v6.h[0]=5, v6.h[1]=20, v23.8h=1023.
.macro  hfilt8_10_u16   base, dst, t0, t1, t2, t3, save_off=-1, save_reg=0
        ldr             q\t0, [\base]
        ldur            q\t1, [\base, #10]
        add             v\dst\().8h, v\t0\().8h, v\t1\().8h
  .if \save_off == 4
        ldur            q\save_reg, [\base, #4]
        ldur            q\t2, [\base, #6]
        add             v\t2\().8h, v\save_reg\().8h, v\t2\().8h
  .elseif \save_off == 6
        ldur            q\t2, [\base, #4]
        ldur            q\save_reg, [\base, #6]
        add             v\t2\().8h, v\t2\().8h, v\save_reg\().8h
  .else
        ldur            q\t2, [\base, #4]
        ldur            q\t3, [\base, #6]
        add             v\t2\().8h, v\t2\().8h, v\t3\().8h
  .endif
        ldur            q\t0, [\base, #2]
        ldur            q\t1, [\base, #8]
        mla             v\dst\().8h, v\t2\().8h, v6.h[1]
        add             v\t0\().8h, v\t0\().8h, v\t1\().8h
        mul             v\t0\().8h, v\t0\().8h, v6.h[0]
        uqsub           v\dst\().8h, v\dst\().8h, v\t0\().8h
        urshr           v\dst\().8h, v\dst\().8h, #5
        umin            v\dst\().8h, v\dst\().8h, v23.8h
.endm

.macro  qpel16_10_h_func type, name, l2_off
function ff_\type\()_h264_qpel16_\name\()_neon_10, export=1
        lowpass_const   w3
        mvni            v23.8h, #0xFC, lsl #8           // 1023
        sub             x1,  x1,  #4
        add             x5,  x1,  #16
        mov             w4,  #16
1:      hfilt8_10_u16   x1, 20, 0, 1, 2, 3, \l2_off, 16
        hfilt8_10_u16   x5, 21, 4, 5, 7, 18, \l2_off, 17
        add             x1,  x1,  x2
        add             x5,  x5,  x2
  .if \l2_off >= 0
        urhadd          v20.8h, v20.8h, v16.8h
        urhadd          v21.8h, v21.8h, v17.8h
  .endif
  .ifc \type, avg
        ldp             q24, q25, [x0]
        urhadd          v20.8h, v20.8h, v24.8h
        urhadd          v21.8h, v21.8h, v25.8h
  .endif
        stp             q20, q21, [x0]
        add             x0,  x0,  x2
        subs            w4,  w4,  #1
        b.ne            1b
        ret
endfunc
.endm

.macro  qpel8_10_h_pair type, l2_off, advance=1
        hfilt8_10_u16   x1, 20, 0, 1, 2, 3, \l2_off, 16
        hfilt8_10_u16   x5, 21, 4, 5, 7, 18, \l2_off, 17
  .if \advance
        add             x1,  x1,  x2,  lsl #1
        add             x5,  x5,  x2,  lsl #1
  .endif
  .if \l2_off >= 0
        urhadd          v20.8h, v20.8h, v16.8h
        urhadd          v21.8h, v21.8h, v17.8h
  .endif
  .ifc \type, avg
        ldr             q24, [x0]
        ldr             q25, [x6]
        urhadd          v20.8h, v20.8h, v24.8h
        urhadd          v21.8h, v21.8h, v25.8h
  .endif
        str             q20, [x0]
        str             q21, [x6]
  .if \advance
        add             x0,  x0,  x2,  lsl #1
        add             x6,  x6,  x2,  lsl #1
  .endif
.endm

.macro  qpel8_10_h_func type, name, l2_off
function ff_\type\()_h264_qpel8_\name\()_neon_10, export=1
        lowpass_const   w3
        mvni            v23.8h, #0xFC, lsl #8           // 1023
        sub             x1,  x1,  #4
        add             x5,  x1,  x2
        add             x6,  x0,  x2
        qpel8_10_h_pair \type, \l2_off, 1
        qpel8_10_h_pair \type, \l2_off, 1
        qpel8_10_h_pair \type, \l2_off, 1
        qpel8_10_h_pair \type, \l2_off, 0
        ret
endfunc
.endm

.macro  qpel8_10_diag_step type, r_new, r0, r1, r2, r3, r4, r5
        ldr             q\r_new, [x1]
        add             x1,  x1,  x2
        vfilt8_10_u16   25, \r0, \r1, \r2, \r3, \r4, \r5, 28, 29
        hfilt8_10_u16   x5, 26, 28, 29, 30, 31
        add             x5,  x5,  x2
        urhadd          v25.8h, v25.8h, v26.8h
        store8_10       \type, 25, 28
.endm

.macro  qpel16_10_diag_core type
.L\type\()_qpel16_10_diag:
        lowpass_const   w3
        mvni            v23.8h, #0xFC, lsl #8           // 1023
        mov             x8,  x0                         // save dst base
        mov             x9,  x1                         // save V src base
        mov             x10, x5                         // save H src base
        mov             w7,  #2                         // 2 strips of 8 cols
10:
        ldr             q16, [x1]
        add             x1,  x1,  x2
        ldr             q17, [x1]
        add             x1,  x1,  x2
        ldr             q18, [x1]
        add             x1,  x1,  x2
        ldr             q19, [x1]
        add             x1,  x1,  x2
        ldr             q20, [x1]
        add             x1,  x1,  x2
        mov             w4,  #3                         // 6 + 6 + 4 = 16 rows
1:
        qpel8_10_diag_step \type, 21, 16, 17, 18, 19, 20, 21
        qpel8_10_diag_step \type, 16, 17, 18, 19, 20, 21, 16
        qpel8_10_diag_step \type, 17, 18, 19, 20, 21, 16, 17
        qpel8_10_diag_step \type, 18, 19, 20, 21, 16, 17, 18
        subs            w4,  w4,  #1
        b.eq            2f
        qpel8_10_diag_step \type, 19, 20, 21, 16, 17, 18, 19
        qpel8_10_diag_step \type, 20, 21, 16, 17, 18, 19, 20
        b               1b
2:
        add             x8,  x8,  #16
        add             x9,  x9,  #16
        add             x10, x10, #16
        mov             x0,  x8
        mov             x1,  x9
        mov             x5,  x10
        subs            w7,  w7,  #1
        b.ne            10b
        ret

function ff_\type\()_h264_qpel16_mc11_neon_10, export=1
        sub             x5,  x1,  #4
        sub             x1,  x1,  x2, lsl #1
        b               .L\type\()_qpel16_10_diag
endfunc

function ff_\type\()_h264_qpel16_mc31_neon_10, export=1
        sub             x5,  x1,  #4
        add             x1,  x1,  #2
        sub             x1,  x1,  x2, lsl #1
        b               .L\type\()_qpel16_10_diag
endfunc

function ff_\type\()_h264_qpel16_mc13_neon_10, export=1
        add             x5,  x1,  x2
        sub             x5,  x5,  #4
        sub             x1,  x1,  x2, lsl #1
        b               .L\type\()_qpel16_10_diag
endfunc

function ff_\type\()_h264_qpel16_mc33_neon_10, export=1
        add             x5,  x1,  x2
        sub             x5,  x5,  #4
        add             x1,  x1,  #2
        sub             x1,  x1,  x2, lsl #1
        b               .L\type\()_qpel16_10_diag
endfunc
.endm

.macro  qpel8_10_diag_core type
.L\type\()_qpel8_10_diag:
        lowpass_const   w3
        mvni            v23.8h, #0xFC, lsl #8           // 1023
        ldr             q16, [x1]
        add             x1,  x1,  x2
        ldr             q17, [x1]
        add             x1,  x1,  x2
        ldr             q18, [x1]
        add             x1,  x1,  x2
        ldr             q19, [x1]
        add             x1,  x1,  x2
        ldr             q20, [x1]
        add             x1,  x1,  x2
        qpel8_10_diag_step \type, 21, 16, 17, 18, 19, 20, 21
        qpel8_10_diag_step \type, 16, 17, 18, 19, 20, 21, 16
        qpel8_10_diag_step \type, 17, 18, 19, 20, 21, 16, 17
        qpel8_10_diag_step \type, 18, 19, 20, 21, 16, 17, 18
        qpel8_10_diag_step \type, 19, 20, 21, 16, 17, 18, 19
        qpel8_10_diag_step \type, 20, 21, 16, 17, 18, 19, 20
        qpel8_10_diag_step \type, 21, 16, 17, 18, 19, 20, 21
        qpel8_10_diag_step \type, 16, 17, 18, 19, 20, 21, 16
        ret

function ff_\type\()_h264_qpel8_mc11_neon_10, export=1
        sub             x5,  x1,  #4
        sub             x1,  x1,  x2, lsl #1
        b               .L\type\()_qpel8_10_diag
endfunc

function ff_\type\()_h264_qpel8_mc31_neon_10, export=1
        sub             x5,  x1,  #4
        add             x1,  x1,  #2
        sub             x1,  x1,  x2, lsl #1
        b               .L\type\()_qpel8_10_diag
endfunc

function ff_\type\()_h264_qpel8_mc13_neon_10, export=1
        add             x5,  x1,  x2
        sub             x5,  x5,  #4
        sub             x1,  x1,  x2, lsl #1
        b               .L\type\()_qpel8_10_diag
endfunc

function ff_\type\()_h264_qpel8_mc33_neon_10, export=1
        add             x5,  x1,  x2
        sub             x5,  x5,  #4
        add             x1,  x1,  #2
        sub             x1,  x1,  x2, lsl #1
        b               .L\type\()_qpel8_10_diag
endfunc
.endm

.macro  h264_qpel10_hd_all type
        qpel16_10_h_func   \type, mc20, -1
        qpel16_10_h_func   \type, mc10,  4
        qpel16_10_h_func   \type, mc30,  6
        qpel8_10_h_func    \type, mc20, -1
        qpel8_10_h_func    \type, mc10,  4
        qpel8_10_h_func    \type, mc30,  6

        qpel16_10_diag_core \type
        qpel8_10_diag_core  \type
.endm

        h264_qpel10_hd_all put
        h264_qpel10_hd_all avg
