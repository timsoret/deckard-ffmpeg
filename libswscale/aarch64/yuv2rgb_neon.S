/*
 * Copyright (c) 2016 Matthieu Bouron <matthieu.bouron stupeflix.com>
 * Copyright (c) 2016 Clément Bœsch <clement stupeflix.com>
 * Copyright (c) 2026 Ramiro Polla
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

// Calling convention for ff_<ifmt>_to_<ofmt>_neon:
//   w0  int  w           (even width >= 16; non-mod-16 handled via inline overlap tail)
//   w1  int  h
//   w2  int  y_offset
//   w3  int  y_coeff
//   x4  const int16_t        *yuv2rgb_table
//   x5  const uint8_t        *const src[]      (Y, U/C, V, A as needed)
//   x6  const int            *const srcStride[]
//   x7  uint8_t              *dst0
//   [sp +  0] int             linesize0
//   [sp +  8] uint8_t        *dst1             (planar only)
//   [sp + 16] int             linesize1        (planar only)
//   [sp + 24] uint8_t        *dst2             (planar only)
//   [sp + 32] int             linesize2        (planar only)

#define width         w0
#define widthx        x0
#define height        w1
#define y_offset      w2
#define y_coeff       w3
#define table_ptr     x4

// Source plane pointers.
#define srcY          x2
#define srcC          x3
#define srcU          x3
#define srcV          x4
#define srcA          x5

// Source plane padding.
#define srcPaddingY   x10
#define srcPaddingC   x11
#define srcPaddingU   x11
#define srcPaddingV   x12
#define srcPaddingA   x6
#define srcPaddingYw  w10
#define srcPaddingCw  w11
#define srcPaddingUw  w11
#define srcPaddingVw  w12
#define srcPaddingAw  w6

// Destination plane pointers.
#define dst0          x7
#define dst1          x6
#define dst2          x5

#define dstPadding0   x13
#define dstPadding1   x14
#define dstPadding2   x15
#define dstPadding0w  w13
#define dstPadding1w  w14
#define dstPadding2w  w15

// Loop state.
#define cur_width     w8
#define orig_height   w9

// Second-row pointers for the 2-lines-at-a-time paths.
#define l2_srcY       x16
#define l2_dst0       x17
// Planar 2-line variant spills x19/x20/x21 (callee-saved, 32B frame).
#define l2_dst1       x19
#define l2_dst2       x20
#define gbrp_tail_rw  x21
// Packed variants use x15 (free when not planar gbrp) for tail_rewind;
// yuv422p gbrp uses x16 (free in single-row 4:2:2).
#define packed_tail_rw x15
#define yuv422_gbrp_rw x16
// yuva420p 2-line carries a per-row alpha pointer in x14.
#define l2_srcA       x14

// --------------------------------------------------------------------
// Arbitrary even width >= 16 tail rewind setup.
// Computes \rw = (width & 15) ? (16 - (width & 15)) : 0 and rounds
// widthx down to (width & ~15). Clobbers x8.
.macro setup_tail_rewind rw
        ands            \rw, widthx, #15
        sub             widthx, widthx, \rw
        mov             x8, #16
        sub             x8, x8, \rw
        csel            \rw, x8, xzr, ne
.endm

.macro src_rewind_nv12_2l rw
        sub             srcY,    srcY,    \rw
        sub             l2_srcY, l2_srcY, \rw
        sub             srcC,    srcC,    \rw
.endm

.macro src_rewind_nv21_2l rw
        src_rewind_nv12_2l \rw
.endm

.macro src_rewind_yuv420p_2l rw
        sub             srcY,    srcY,    \rw
        sub             l2_srcY, l2_srcY, \rw
        sub             srcU,    srcU,    \rw, lsr #1
        sub             srcV,    srcV,    \rw, lsr #1
.endm

.macro src_rewind_yuva420p_2l rw
        sub             srcY,    srcY,    \rw
        sub             l2_srcY, l2_srcY, \rw
        sub             srcU,    srcU,    \rw, lsr #1
        sub             srcV,    srcV,    \rw, lsr #1
        sub             srcA,    srcA,    \rw
        sub             l2_srcA, l2_srcA, \rw
.endm

.macro src_rewind_yuv422p rw
        sub             srcY,    srcY,    \rw
        sub             srcU,    srcU,    \rw, lsr #1
        sub             srcV,    srcV,    \rw, lsr #1
.endm

.macro dst_rewind_packed_1l ofmt, rw
.ifc \ofmt,rgb24
        sub             dst0, dst0, \rw
        sub             dst0, dst0, \rw, lsl #1
.else
 .ifc \ofmt,bgr24
        sub             dst0, dst0, \rw
        sub             dst0, dst0, \rw, lsl #1
 .else
  .ifc \ofmt,gbrp
        sub             dst0, dst0, \rw
        sub             dst1, dst1, \rw
        sub             dst2, dst2, \rw
  .else
   .if rgb16
        sub             dst0, dst0, \rw, lsl #1
   .else
        sub             dst0, dst0, \rw, lsl #2
   .endif
  .endif
 .endif
.endif
.endm

.macro dst_rewind_packed_2l ofmt, rw
.ifc \ofmt,rgb24
        sub             dst0,    dst0,    \rw
        sub             dst0,    dst0,    \rw, lsl #1
        sub             l2_dst0, l2_dst0, \rw
        sub             l2_dst0, l2_dst0, \rw, lsl #1
.else
 .ifc \ofmt,bgr24
        sub             dst0,    dst0,    \rw
        sub             dst0,    dst0,    \rw, lsl #1
        sub             l2_dst0, l2_dst0, \rw
        sub             l2_dst0, l2_dst0, \rw, lsl #1
 .else
  .if rgb16
        sub             dst0,    dst0,    \rw, lsl #1
        sub             l2_dst0, l2_dst0, \rw, lsl #1
  .else
        sub             dst0,    dst0,    \rw, lsl #2
        sub             l2_dst0, l2_dst0, \rw, lsl #2
  .endif
 .endif
.endif
.endm

.macro dst_rewind_planar_2l rw
        sub             dst0,    dst0,    \rw
        sub             l2_dst0, l2_dst0, \rw
        sub             dst1,    dst1,    \rw
        sub             l2_dst1, l2_dst1, \rw
        sub             dst2,    dst2,    \rw
        sub             l2_dst2, l2_dst2, \rw
.endm

// --------------------------------------------------------------------
// Source-side argument unpacking.

.macro src_load_args_yuv422p
        ldp             srcPaddingYw, srcPaddingUw, [x6]
        ldr             srcPaddingVw, [x6, #8]
        ldp             srcY,         srcU,         [x5]
        ldr             srcV,         [x5, #16]
        sxtw            srcPaddingY,  srcPaddingYw
        sxtw            srcPaddingU,  srcPaddingUw
        sxtw            srcPaddingV,  srcPaddingVw
        sub             srcPaddingY,  srcPaddingY,  widthx
        sub             srcPaddingU,  srcPaddingU,  widthx, lsr #1
        sub             srcPaddingV,  srcPaddingV,  widthx, lsr #1
.endm

.macro src_load_args_nv12_2l
        ldp             srcPaddingYw, srcPaddingCw, [x6]
        ldp             srcY,         srcC,         [x5]
        sxtw            srcPaddingY,  srcPaddingYw
        sxtw            srcPaddingC,  srcPaddingCw
        add             l2_srcY,      srcY,         srcPaddingY
        lsl             srcPaddingY,  srcPaddingY,  #1
        sub             srcPaddingY,  srcPaddingY,  widthx
        sub             srcPaddingC,  srcPaddingC,  widthx
.endm

.macro src_load_args_nv21_2l
        src_load_args_nv12_2l
.endm

.macro src_load_args_yuv420p_2l
        ldp             srcPaddingYw, srcPaddingUw, [x6]
        ldr             srcPaddingVw, [x6, #8]
        ldp             srcY,         srcU,         [x5]
        ldr             srcV,         [x5, #16]
        sxtw            srcPaddingY,  srcPaddingYw
        sxtw            srcPaddingU,  srcPaddingUw
        sxtw            srcPaddingV,  srcPaddingVw
        add             l2_srcY,      srcY,         srcPaddingY
        lsl             srcPaddingY,  srcPaddingY,  #1
        sub             srcPaddingY,  srcPaddingY,  widthx
        sub             srcPaddingU,  srcPaddingU,  widthx, lsr #1
        sub             srcPaddingV,  srcPaddingV,  widthx, lsr #1
.endm

.macro src_load_args_yuva420p_2l
        ldp             srcPaddingYw, srcPaddingUw, [x6]
        ldr             srcPaddingVw, [x6, #8]
        ldr             srcPaddingAw, [x6, #12]
        ldp             srcY,         srcU,         [x5]
        ldr             srcV,         [x5, #16]
        ldr             srcA,         [x5, #24]
        sxtw            srcPaddingY,  srcPaddingYw
        sxtw            srcPaddingU,  srcPaddingUw
        sxtw            srcPaddingV,  srcPaddingVw
        sxtw            srcPaddingA,  srcPaddingAw
        add             l2_srcY,      srcY,         srcPaddingY
        add             l2_srcA,      srcA,         srcPaddingA
        lsl             srcPaddingY,  srcPaddingY,  #1
        lsl             srcPaddingA,  srcPaddingA,  #1
        sub             srcPaddingY,  srcPaddingY,  widthx
        sub             srcPaddingU,  srcPaddingU,  widthx, lsr #1
        sub             srcPaddingV,  srcPaddingV,  widthx, lsr #1
        sub             srcPaddingA,  srcPaddingA,  widthx
.endm

// --------------------------------------------------------------------
// Destination-side argument unpacking.

.macro dst_load_args_packed bpp
        ldr             dstPadding0w, [sp]
        sxtw            dstPadding0,  dstPadding0w
.ifc \bpp,2
        sub             dstPadding0,  dstPadding0,  widthx, lsl #1
.endif
.ifc \bpp,3
        sub             dstPadding0,  dstPadding0,  widthx, lsl #1
        sub             dstPadding0,  dstPadding0,  widthx
.endif
.ifc \bpp,4
        sub             dstPadding0,  dstPadding0,  widthx, lsl #2
.endif
.endm

.macro dst_load_args_planar
        ldr             dstPadding0w, [sp]
        ldr             dst1,         [sp, #8]
        ldr             dstPadding1w, [sp, #16]
        ldr             dst2,         [sp, #24]
        ldr             dstPadding2w, [sp, #32]
        sxtw            dstPadding0,  dstPadding0w
        sxtw            dstPadding1,  dstPadding1w
        sxtw            dstPadding2,  dstPadding2w
        sub             dstPadding0,  dstPadding0,  widthx
        sub             dstPadding1,  dstPadding1,  widthx
        sub             dstPadding2,  dstPadding2,  widthx
.endm

.macro dst_load_args_argb
        dst_load_args_packed 4
.endm
.macro dst_load_args_rgba
        dst_load_args_packed 4
.endm
.macro dst_load_args_abgr
        dst_load_args_packed 4
.endm
.macro dst_load_args_bgra
        dst_load_args_packed 4
.endm
.macro dst_load_args_rgb24
        dst_load_args_packed 3
.endm
.macro dst_load_args_bgr24
        dst_load_args_packed 3
.endm
.macro dst_load_args_rgb565le
        dst_load_args_packed 2
.endm
.macro dst_load_args_bgr565le
        dst_load_args_packed 2
.endm
.macro dst_load_args_rgb555le
        dst_load_args_packed 2
.endm
.macro dst_load_args_bgr555le
        dst_load_args_packed 2
.endm
.macro dst_load_args_rgb565be
        dst_load_args_packed 2
.endm
.macro dst_load_args_bgr565be
        dst_load_args_packed 2
.endm
.macro dst_load_args_rgb555be
        dst_load_args_packed 2
.endm
.macro dst_load_args_bgr555be
        dst_load_args_packed 2
.endm
.macro dst_load_args_gbrp
        dst_load_args_planar
.endm

.macro dst_load_args_packed_2l bpp
        ldr             dstPadding0w, [sp]
        sxtw            dstPadding0,  dstPadding0w
        add             l2_dst0,      dst0,         dstPadding0
        lsl             dstPadding0,  dstPadding0,  #1
.ifc \bpp,2
        sub             dstPadding0,  dstPadding0,  widthx, lsl #1
.endif
.ifc \bpp,3
        sub             dstPadding0,  dstPadding0,  widthx, lsl #1
        sub             dstPadding0,  dstPadding0,  widthx
.endif
.ifc \bpp,4
        sub             dstPadding0,  dstPadding0,  widthx, lsl #2
.endif
.endm

.macro dst_load_args_argb_2l
        dst_load_args_packed_2l 4
.endm
.macro dst_load_args_rgba_2l
        dst_load_args_packed_2l 4
.endm
.macro dst_load_args_abgr_2l
        dst_load_args_packed_2l 4
.endm
.macro dst_load_args_bgra_2l
        dst_load_args_packed_2l 4
.endm
.macro dst_load_args_rgb24_2l
        dst_load_args_packed_2l 3
.endm
.macro dst_load_args_bgr24_2l
        dst_load_args_packed_2l 3
.endm
.macro dst_load_args_rgb565le_2l
        dst_load_args_packed_2l 2
.endm
.macro dst_load_args_bgr565le_2l
        dst_load_args_packed_2l 2
.endm
.macro dst_load_args_rgb555le_2l
        dst_load_args_packed_2l 2
.endm
.macro dst_load_args_bgr555le_2l
        dst_load_args_packed_2l 2
.endm
.macro dst_load_args_rgb565be_2l
        dst_load_args_packed_2l 2
.endm
.macro dst_load_args_bgr565be_2l
        dst_load_args_packed_2l 2
.endm
.macro dst_load_args_rgb555be_2l
        dst_load_args_packed_2l 2
.endm
.macro dst_load_args_bgr555be_2l
        dst_load_args_packed_2l 2
.endm

.macro dst_load_args_planar_2l sp_off
        ldr             dstPadding0w, [sp, #(\sp_off +  0)]
        ldr             dst1,         [sp, #(\sp_off +  8)]
        ldr             dstPadding1w, [sp, #(\sp_off + 16)]
        ldr             dst2,         [sp, #(\sp_off + 24)]
        ldr             dstPadding2w, [sp, #(\sp_off + 32)]
        sxtw            dstPadding0,  dstPadding0w
        sxtw            dstPadding1,  dstPadding1w
        sxtw            dstPadding2,  dstPadding2w
        add             l2_dst0,      dst0,         dstPadding0
        add             l2_dst1,      dst1,         dstPadding1
        add             l2_dst2,      dst2,         dstPadding2
        lsl             dstPadding0,  dstPadding0,  #1
        lsl             dstPadding1,  dstPadding1,  #1
        lsl             dstPadding2,  dstPadding2,  #1
        sub             dstPadding0,  dstPadding0,  widthx
        sub             dstPadding1,  dstPadding1,  widthx
        sub             dstPadding2,  dstPadding2,  widthx
.endm

// --------------------------------------------------------------------
// Per-input chroma load (sign-centered via eor 0x80 + sshll #3,
// avoiding ld2 on NV12/NV21 and eliminating two sub.8h per 16px).

// 16-pixel chroma load -> v18.8h (U), v19.8h (V).
.macro load_chroma_nv12
        ldr             q16, [srcC], #16
        eor             v16.16b, v16.16b, v31.16b
        uzp1            v18.16b, v16.16b, v16.16b
        uzp2            v19.16b, v16.16b, v16.16b
        sshll           v18.8h,  v18.8b,  #3
        sshll           v19.8h,  v19.8b,  #3
.endm

.macro load_chroma_nv21
        ldr             q16, [srcC], #16
        eor             v16.16b, v16.16b, v31.16b
        uzp2            v18.16b, v16.16b, v16.16b
        uzp1            v19.16b, v16.16b, v16.16b
        sshll           v18.8h,  v18.8b,  #3
        sshll           v19.8h,  v19.8b,  #3
.endm

.macro load_chroma_yuv420p
        ldr             d16, [srcU], #8
        ldr             d17, [srcV], #8
        eor             v16.8b,  v16.8b,  v31.8b
        eor             v17.8b,  v17.8b,  v31.8b
        sshll           v18.8h,  v16.8b,  #3
        sshll           v19.8h,  v17.8b,  #3
.endm

.macro load_chroma_yuva420p
        load_chroma_yuv420p
.endm

.macro load_chroma_yuv422p
        load_chroma_yuv420p
.endm

// 32-pixel chroma load: widens first 8 UV pairs into v18.8h / v19.8h and
// packs the second 8 UV pairs into v30 ([U_hi(8B) | V_hi(8B)]) via trn2.2d.
.macro load_chroma32_nv12
        ldp             q16, q17, [srcC], #32
        eor             v16.16b, v16.16b, v31.16b
        eor             v17.16b, v17.16b, v31.16b
        uzp1            v18.16b, v16.16b, v17.16b
        uzp2            v19.16b, v16.16b, v17.16b
        trn2            v30.2d,  v18.2d,  v19.2d
        sshll           v18.8h,  v18.8b,  #3
        sshll           v19.8h,  v19.8b,  #3
.endm

.macro load_chroma32_nv21
        ldp             q16, q17, [srcC], #32
        eor             v16.16b, v16.16b, v31.16b
        eor             v17.16b, v17.16b, v31.16b
        uzp2            v18.16b, v16.16b, v17.16b
        uzp1            v19.16b, v16.16b, v17.16b
        trn2            v30.2d,  v18.2d,  v19.2d
        sshll           v18.8h,  v18.8b,  #3
        sshll           v19.8h,  v19.8b,  #3
.endm

.macro load_chroma32_yuv420p
        ldr             q18, [srcU], #16
        ldr             q19, [srcV], #16
        eor             v18.16b, v18.16b, v31.16b
        eor             v19.16b, v19.16b, v31.16b
        trn2            v30.2d,  v18.2d,  v19.2d
        sshll           v18.8h,  v18.8b,  #3
        sshll           v19.8h,  v19.8b,  #3
.endm

.macro load_chroma32_yuv422p
        load_chroma32_yuv420p
.endm

// Unpack the second 8 UV pairs saved in v30 into v18.8h / v19.8h.
.macro unpack_chroma32_hi
        sshll           v18.8h,  v30.8b,  #3
        sshll2          v19.8h,  v30.16b, #3
.endm

// --------------------------------------------------------------------
// Row-end increments.

.macro increment_yuv422p
        add             srcU, srcU, srcPaddingU
        add             srcV, srcV, srcPaddingV
.endm

.macro src_increment_nv12_2l
        add             srcY,    srcY,    srcPaddingY
        add             l2_srcY, l2_srcY, srcPaddingY
        add             srcC,    srcC,    srcPaddingC
.endm

.macro src_increment_nv21_2l
        src_increment_nv12_2l
.endm

.macro src_increment_yuv420p_2l
        add             srcY,    srcY,    srcPaddingY
        add             l2_srcY, l2_srcY, srcPaddingY
        add             srcU,    srcU,    srcPaddingU
        add             srcV,    srcV,    srcPaddingV
.endm

.macro src_increment_yuva420p_2l
        add             srcY,    srcY,    srcPaddingY
        add             l2_srcY, l2_srcY, srcPaddingY
        add             srcU,    srcU,    srcPaddingU
        add             srcV,    srcV,    srcPaddingV
        add             srcA,    srcA,    srcPaddingA
        add             l2_srcA, l2_srcA, srcPaddingA
.endm

.macro dst_increment_packed_2l
        add             dst0,    dst0,    dstPadding0
        add             l2_dst0, l2_dst0, dstPadding0
.endm

.macro dst_increment_planar_2l
        add             dst0,    dst0,    dstPadding0
        add             l2_dst0, l2_dst0, dstPadding0
        add             dst1,    dst1,    dstPadding1
        add             l2_dst1, l2_dst1, dstPadding1
        add             dst2,    dst2,    dstPadding2
        add             l2_dst2, l2_dst2, dstPadding2
.endm

// --------------------------------------------------------------------
// Format predicates for 16bpp and 32bpp output formats.

.macro set_format_predicates ofmt
        .set rgb16,     0
        .set r_first,   0
        .set is_565,    0
        .set is_be,     0
        .set alpha_v4,  0
        .set alpha_v7,  0
.ifc \ofmt,argb
        .set alpha_v4,  1
.endif
.ifc \ofmt,abgr
        .set alpha_v4,  1
.endif
.ifc \ofmt,rgba
        .set alpha_v7,  1
.endif
.ifc \ofmt,bgra
        .set alpha_v7,  1
.endif
.ifc \ofmt,rgb565le
        .set rgb16,     1
        .set r_first,   1
        .set is_565,    1
.endif
.ifc \ofmt,bgr565le
        .set rgb16,     1
        .set is_565,    1
.endif
.ifc \ofmt,rgb555le
        .set rgb16,     1
        .set r_first,   1
.endif
.ifc \ofmt,bgr555le
        .set rgb16,     1
.endif
.ifc \ofmt,rgb565be
        .set rgb16,     1
        .set r_first,   1
        .set is_565,    1
        .set is_be,     1
.endif
.ifc \ofmt,bgr565be
        .set rgb16,     1
        .set is_565,    1
        .set is_be,     1
.endif
.ifc \ofmt,rgb555be
        .set rgb16,     1
        .set r_first,   1
        .set is_be,     1
.endif
.ifc \ofmt,bgr555be
        .set rgb16,     1
        .set is_be,     1
.endif
.endm

// Initialize constant 0xFF alpha register once in the prologue (never clobbered
// inside the loop so 32bpp st4 {16b} needs zero alpha movs per iteration).
.macro init_const_alpha
.if alpha_v4
        movi            v4.16b, #255
.endif
.if alpha_v7
        movi            v7.16b, #255
.endif
.endm

// --------------------------------------------------------------------
// Shared compute / pack helpers.

// Compute 16 pixels into 3 full 16b registers (\dstR, \dstG, \dstB).
// Uses v16, v17, v18, v19, v2, v7 as scratch (not for alpha_v7 formats!).
.macro compute_rgb_16b dstR, dstG, dstB, y1, y2
        add             v16.8h, \y1\().8h, v20.8h
        add             v17.8h, \y2\().8h, v21.8h
        add             v18.8h, \y1\().8h, v22.8h
        add             v19.8h, \y2\().8h, v23.8h
        add             v2.8h,  \y1\().8h, v24.8h
        add             v7.8h,  \y2\().8h, v25.8h
        sqrshrun        \dstR\().8b,  v16.8h, #1
        sqrshrun        \dstG\().8b,  v18.8h, #1
        sqrshrun        \dstB\().8b,  v2.8h,  #1
        sqrshrun2       \dstR\().16b, v17.8h, #1
        sqrshrun2       \dstG\().16b, v19.8h, #1
        sqrshrun2       \dstB\().16b, v7.8h,  #1
.endm

// Pack & store 16 pixels of 16bpp RGB565/RGB555 (LE or BE) directly in 8-bit
// lanes using sri + zip1/zip2 + stp (zero rev16 for BE, zero d8/d9 spill).
.macro pack_store_rgb16 hi, mid, lo, rdst0
.if is_565
        sri             \hi\().16b,  \mid\().16b, #5    // high byte: [hi7..hi3 | g7..g5]
        shl             \mid\().16b, \mid\().16b, #3    // [g4..g2 ...]
        sri             \mid\().16b, \lo\().16b,  #3    // low byte:  [g4..g2 | lo7..lo3]
.else
        ushr            \hi\().16b,  \hi\().16b,  #1    // [0 | hi7..hi3 ...]
        sri             \hi\().16b,  \mid\().16b, #6    // high byte: [0 | hi7..hi3 | g7..g6]
        shl             \mid\().16b, \mid\().16b, #2    // [g5..g3 ...]
        sri             \mid\().16b, \lo\().16b,  #3    // low byte:  [g5..g3 | lo7..lo3]
.endif
.if is_be
        zip1            v16.16b, \hi\().16b,  \mid\().16b
        zip2            v17.16b, \hi\().16b,  \mid\().16b
.else
        zip1            v16.16b, \mid\().16b, \hi\().16b
        zip2            v17.16b, \mid\().16b, \hi\().16b
.endif
        stp             q16, q17, [\rdst0], #32
.endm

// Process one row given pre-scaled luma in (\y1, \y2) and chroma offsets in v20-v25.
// Preserves v30 (for 32px second-half chroma) and permanent alpha (v4 or v7).
.macro process_row_from_y ofmt, y1, y2, rdst0, rdst1, rdst2
        set_format_predicates \ofmt
.ifc \ofmt,bgra // v4=B, v5=G, v6=R, v7=A (preserved!)
        add             v16.8h, \y1\().8h, v20.8h                       // R1
        add             v17.8h, \y2\().8h, v21.8h                       // R2
        add             v18.8h, \y1\().8h, v22.8h                       // G1
        add             v19.8h, \y2\().8h, v23.8h                       // G2
        add             v2.8h,  \y1\().8h, v24.8h                       // B1
        add             v6.8h,  \y2\().8h, v25.8h                       // B2
        sqrshrun        v4.8b,  v2.8h,  #1
        sqrshrun        v5.8b,  v18.8h, #1
        sqrshrun2       v4.16b, v6.8h,  #1
        sqrshrun2       v5.16b, v19.8h, #1
        sqrshrun        v6.8b,  v16.8h, #1
        sqrshrun2       v6.16b, v17.8h, #1
        st4             {v4.16b, v5.16b, v6.16b, v7.16b}, [\rdst0], #64
.endif
.ifc \ofmt,rgba // v4=R, v5=G, v6=B, v7=A (preserved!)
        add             v16.8h, \y1\().8h, v24.8h                       // B1
        add             v17.8h, \y2\().8h, v25.8h                       // B2
        add             v18.8h, \y1\().8h, v22.8h                       // G1
        add             v19.8h, \y2\().8h, v23.8h                       // G2
        add             v2.8h,  \y1\().8h, v20.8h                       // R1
        add             v6.8h,  \y2\().8h, v21.8h                       // R2
        sqrshrun        v4.8b,  v2.8h,  #1
        sqrshrun        v5.8b,  v18.8h, #1
        sqrshrun2       v4.16b, v6.8h,  #1
        sqrshrun2       v5.16b, v19.8h, #1
        sqrshrun        v6.8b,  v16.8h, #1
        sqrshrun2       v6.16b, v17.8h, #1
        st4             {v4.16b, v5.16b, v6.16b, v7.16b}, [\rdst0], #64
.endif
.ifc \ofmt,argb // v4=A (preserved!), v5=R, v6=G, v7=B
        add             v16.8h, \y1\().8h, v24.8h                       // B1
        add             v17.8h, \y2\().8h, v25.8h                       // B2
        add             v18.8h, \y1\().8h, v22.8h                       // G1
        add             v19.8h, \y2\().8h, v23.8h                       // G2
        add             v2.8h,  \y1\().8h, v20.8h                       // R1
        add             v7.8h,  \y2\().8h, v21.8h                       // R2
        sqrshrun        v5.8b,  v2.8h,  #1
        sqrshrun        v6.8b,  v18.8h, #1
        sqrshrun2       v5.16b, v7.8h,  #1
        sqrshrun2       v6.16b, v19.8h, #1
        sqrshrun        v7.8b,  v16.8h, #1
        sqrshrun2       v7.16b, v17.8h, #1
        st4             {v4.16b, v5.16b, v6.16b, v7.16b}, [\rdst0], #64
.endif
.ifc \ofmt,abgr // v4=A (preserved!), v5=B, v6=G, v7=R
        add             v16.8h, \y1\().8h, v20.8h                       // R1
        add             v17.8h, \y2\().8h, v21.8h                       // R2
        add             v18.8h, \y1\().8h, v22.8h                       // G1
        add             v19.8h, \y2\().8h, v23.8h                       // G2
        add             v2.8h,  \y1\().8h, v24.8h                       // B1
        add             v7.8h,  \y2\().8h, v25.8h                       // B2
        sqrshrun        v5.8b,  v2.8h,  #1
        sqrshrun        v6.8b,  v18.8h, #1
        sqrshrun2       v5.16b, v7.8h,  #1
        sqrshrun2       v6.16b, v19.8h, #1
        sqrshrun        v7.8b,  v16.8h, #1
        sqrshrun2       v7.16b, v17.8h, #1
        st4             {v4.16b, v5.16b, v6.16b, v7.16b}, [\rdst0], #64
.endif
.ifc \ofmt,rgb24
        compute_rgb_16b v4, v5, v6, \y1, \y2
        st3             {v4.16b, v5.16b, v6.16b}, [\rdst0], #48
.endif
.ifc \ofmt,bgr24
        compute_rgb_16b v6, v5, v4, \y1, \y2
        st3             {v4.16b, v5.16b, v6.16b}, [\rdst0], #48
.endif
.ifc \ofmt,gbrp
        compute_rgb_16b v6, v4, v5, \y1, \y2
        str             q4, [\rdst0], #16
        str             q5, [\rdst1], #16
        str             q6, [\rdst2], #16
.endif
.if rgb16
 .if r_first
        compute_rgb_16b v4, v5, v6, \y1, \y2
        pack_store_rgb16 v4, v5, v6, \rdst0
 .else
        compute_rgb_16b v6, v5, v4, \y1, \y2
        pack_store_rgb16 v4, v5, v6, \rdst0
 .endif
.endif
.endm

// Interleaved chroma -> RGB offsets + 2-row luma load & scale.
// Preserves v4, v7 (permanent alpha) and v30 (second-half 32px chroma).
// Uses q2 and q5 for luma loads.
.macro offsets_and_2l_luma
        ldr             q2, [srcY],    #16
        ldr             q5, [l2_srcY], #16
        sqdmulh         v20.8h, v19.8h, v1.h[0]                         // V * v2r (R)
        sqdmulh         v22.8h, v18.8h, v1.h[1]                         // U * u2g
        sqdmulh         v19.8h, v19.8h, v1.h[2]                         // V * v2g
        sqdmulh         v24.8h, v18.8h, v1.h[3]                         // U * u2b (B)
        ushll           v26.8h, v2.8b,  #3                              // Row 1 Y1 << 3
        ushll2          v27.8h, v2.16b, #3                              // Row 1 Y2 << 3
        ushll           v28.8h, v5.8b,  #3                              // Row 2 Y1 << 3
        ushll2          v29.8h, v5.16b, #3                              // Row 2 Y2 << 3
        add             v22.8h, v22.8h, v19.8h                          // G = U*u2g + V*v2g
        sub             v26.8h, v26.8h, v3.8h
        sub             v27.8h, v27.8h, v3.8h
        sub             v28.8h, v28.8h, v3.8h
        sub             v29.8h, v29.8h, v3.8h
        zip2            v21.8h, v20.8h, v20.8h                          // R2
        zip1            v20.8h, v20.8h, v20.8h                          // R1
        sqdmulh         v26.8h, v26.8h, v0.8h                           // Row 1 Y1 scaled
        sqdmulh         v27.8h, v27.8h, v0.8h                           // Row 1 Y2 scaled
        zip2            v23.8h, v22.8h, v22.8h                          // G2
        zip1            v22.8h, v22.8h, v22.8h                          // G1
        sqdmulh         v28.8h, v28.8h, v0.8h                           // Row 2 Y1 scaled
        sqdmulh         v29.8h, v29.8h, v0.8h                           // Row 2 Y2 scaled
        zip2            v25.8h, v24.8h, v24.8h                          // B2
        zip1            v24.8h, v24.8h, v24.8h                          // B1
.endm

// Interleaved chroma -> RGB offsets + 1-row luma load & scale (for yuv422p).
// Preserves v4, v7 and v30.
.macro offsets_and_1l_luma
        ldr             q2, [srcY], #16
        sqdmulh         v20.8h, v19.8h, v1.h[0]
        sqdmulh         v22.8h, v18.8h, v1.h[1]
        sqdmulh         v19.8h, v19.8h, v1.h[2]
        sqdmulh         v24.8h, v18.8h, v1.h[3]
        ushll           v26.8h, v2.8b,  #3
        ushll2          v27.8h, v2.16b, #3
        add             v22.8h, v22.8h, v19.8h
        sub             v26.8h, v26.8h, v3.8h
        sub             v27.8h, v27.8h, v3.8h
        zip2            v21.8h, v20.8h, v20.8h
        zip1            v20.8h, v20.8h, v20.8h
        sqdmulh         v26.8h, v26.8h, v0.8h
        sqdmulh         v27.8h, v27.8h, v0.8h
        zip2            v23.8h, v22.8h, v22.8h
        zip1            v22.8h, v22.8h, v22.8h
        zip2            v25.8h, v24.8h, v24.8h
        zip1            v24.8h, v24.8h, v24.8h
.endm

// --------------------------------------------------------------------
// Single-row generator (used by yuv422p, 32px main loop + 16px/overlap tail).

.macro declare_func ifmt ofmt
function ff_\ifmt\()_to_\ofmt\()_neon, export=1
        set_format_predicates \ofmt
        uxtw            widthx, width
        dup             v3.8h, y_offset
        dup             v0.8h, y_coeff
        ld1             {v1.1d}, [table_ptr]
        src_load_args_\ifmt
        dst_load_args_\ofmt
.ifc \ofmt,gbrp
        setup_tail_rewind yuv422_gbrp_rw
.else
        setup_tail_rewind packed_tail_rw
.endif

        movi            v31.16b, #0x80
        init_const_alpha
        mov             orig_height, height
1:
        mov             cur_width, width
        cmp             cur_width, #32
        b.lt            4f
        .p2align 4
2:
        load_chroma32_\ifmt
        offsets_and_1l_luma
        process_row_from_y \ofmt, v26, v27, dst0, dst1, dst2
        unpack_chroma32_hi
        offsets_and_1l_luma
        process_row_from_y \ofmt, v26, v27, dst0, dst1, dst2
        sub             cur_width, cur_width, #32
        cmp             cur_width, #32
        b.ge            2b
4:
        cbz             cur_width, 5f
6:
        load_chroma_\ifmt
        offsets_and_1l_luma
        process_row_from_y \ofmt, v26, v27, dst0, dst1, dst2
        subs            cur_width, cur_width, #16
        b.lt            3f
5:
.ifc \ofmt,gbrp
        cbz             yuv422_gbrp_rw, 3f
        src_rewind_\ifmt yuv422_gbrp_rw
        dst_rewind_packed_1l \ofmt, yuv422_gbrp_rw
.else
        cbz             packed_tail_rw, 3f
        src_rewind_\ifmt packed_tail_rw
        dst_rewind_packed_1l \ofmt, packed_tail_rw
.endif
        b               6b
3:
        add             dst0, dst0, dstPadding0
.ifc \ofmt,gbrp
        add             dst1, dst1, dstPadding1
        add             dst2, dst2, dstPadding2
.endif
        add             srcY, srcY, srcPaddingY
        increment_\ifmt
        subs            height, height, #1
        b.gt            1b
        mov             w0, orig_height
        ret
endfunc
.endm

.macro declare_rgb_funcs ifmt
        declare_func    \ifmt, argb
        declare_func    \ifmt, rgba
        declare_func    \ifmt, abgr
        declare_func    \ifmt, bgra
        declare_func    \ifmt, gbrp
        declare_func    \ifmt, rgb24
        declare_func    \ifmt, bgr24
.endm

// --------------------------------------------------------------------
// 2-lines-at-a-time packed output generator (32px main loop + 16px/overlap tail).

.macro declare_2l_packed ifmt ofmt
function ff_\ifmt\()_to_\ofmt\()_neon, export=1
        set_format_predicates \ofmt
        uxtw            widthx, width
        dup             v3.8h, y_offset
        dup             v0.8h, y_coeff
        ld1             {v1.1d}, [table_ptr]
        src_load_args_\ifmt\()_2l
        dst_load_args_\ofmt\()_2l
        setup_tail_rewind packed_tail_rw

        movi            v31.16b, #0x80
        init_const_alpha
        mov             orig_height, height
1:
        mov             cur_width, width
        cmp             cur_width, #32
        b.lt            4f
        .p2align 4
2:
        load_chroma32_\ifmt
        offsets_and_2l_luma
        process_row_from_y \ofmt, v26, v27, dst0,    dst0,    dst0
        process_row_from_y \ofmt, v28, v29, l2_dst0, l2_dst0, l2_dst0
        unpack_chroma32_hi
        offsets_and_2l_luma
        process_row_from_y \ofmt, v26, v27, dst0,    dst0,    dst0
        process_row_from_y \ofmt, v28, v29, l2_dst0, l2_dst0, l2_dst0
        sub             cur_width, cur_width, #32
        cmp             cur_width, #32
        b.ge            2b
4:
        cbz             cur_width, 5f
6:
        load_chroma_\ifmt
        offsets_and_2l_luma
        process_row_from_y \ofmt, v26, v27, dst0,    dst0,    dst0
        process_row_from_y \ofmt, v28, v29, l2_dst0, l2_dst0, l2_dst0
        subs            cur_width, cur_width, #16
        b.lt            3f
5:
        cbz             packed_tail_rw, 3f
        src_rewind_\ifmt\()_2l packed_tail_rw
        dst_rewind_packed_2l \ofmt, packed_tail_rw
        b               6b
3:
        dst_increment_packed_2l
        src_increment_\ifmt\()_2l
        subs            height, height, #2
        b.gt            1b
        mov             w0, orig_height
        ret
endfunc
.endm

.macro declare_rgb_funcs_2l_packed ifmt
        declare_2l_packed \ifmt, argb
        declare_2l_packed \ifmt, rgba
        declare_2l_packed \ifmt, abgr
        declare_2l_packed \ifmt, bgra
        declare_2l_packed \ifmt, rgb24
        declare_2l_packed \ifmt, bgr24
.endm

// --------------------------------------------------------------------
// 2-lines-at-a-time planar gbrp generator (32px main loop + 16px/overlap tail).

.macro declare_2l_gbrp ifmt
function ff_\ifmt\()_to_gbrp_neon, export=1
        uxtw            widthx, width
        dup             v3.8h, y_offset
        dup             v0.8h, y_coeff
        ld1             {v1.1d}, [table_ptr]

        stp             x19, x20, [sp, #-32]!
        str             x21,      [sp, #16]

        src_load_args_\ifmt\()_2l
        dst_load_args_planar_2l 32
        setup_tail_rewind gbrp_tail_rw

        movi            v31.16b, #0x80
        mov             orig_height, height
1:
        mov             cur_width, width
        cmp             cur_width, #32
        b.lt            4f
        .p2align 4
2:
        load_chroma32_\ifmt
        offsets_and_2l_luma
        process_row_from_y gbrp, v26, v27, dst0,    dst1,    dst2
        process_row_from_y gbrp, v28, v29, l2_dst0, l2_dst1, l2_dst2
        unpack_chroma32_hi
        offsets_and_2l_luma
        process_row_from_y gbrp, v26, v27, dst0,    dst1,    dst2
        process_row_from_y gbrp, v28, v29, l2_dst0, l2_dst1, l2_dst2
        sub             cur_width, cur_width, #32
        cmp             cur_width, #32
        b.ge            2b
4:
        cbz             cur_width, 5f
6:
        load_chroma_\ifmt
        offsets_and_2l_luma
        process_row_from_y gbrp, v26, v27, dst0,    dst1,    dst2
        process_row_from_y gbrp, v28, v29, l2_dst0, l2_dst1, l2_dst2
        subs            cur_width, cur_width, #16
        b.lt            3f
5:
        cbz             gbrp_tail_rw, 3f
        src_rewind_\ifmt\()_2l gbrp_tail_rw
        dst_rewind_planar_2l gbrp_tail_rw
        b               6b
3:
        dst_increment_planar_2l
        src_increment_\ifmt\()_2l
        subs            height, height, #2
        b.gt            1b
        mov             w0, orig_height
        ldr             x21,      [sp, #16]
        ldp             x19, x20, [sp], #32
        ret
endfunc
.endm

declare_rgb_funcs_2l_packed nv12
declare_2l_gbrp             nv12
declare_rgb_funcs_2l_packed nv21
declare_2l_gbrp             nv21
declare_rgb_funcs_2l_packed yuv420p
declare_2l_gbrp             yuv420p
declare_rgb_funcs           yuv422p

.macro declare_rgb16le_funcs ifmt
        declare_func    \ifmt, rgb565le
        declare_func    \ifmt, bgr565le
        declare_func    \ifmt, rgb555le
        declare_func    \ifmt, bgr555le
.endm

.macro declare_rgb16le_funcs_2l ifmt
        declare_2l_packed \ifmt, rgb565le
        declare_2l_packed \ifmt, bgr565le
        declare_2l_packed \ifmt, rgb555le
        declare_2l_packed \ifmt, bgr555le
.endm

.macro declare_rgb16be_funcs ifmt
        declare_func    \ifmt, rgb565be
        declare_func    \ifmt, bgr565be
        declare_func    \ifmt, rgb555be
        declare_func    \ifmt, bgr555be
.endm

.macro declare_rgb16be_funcs_2l ifmt
        declare_2l_packed \ifmt, rgb565be
        declare_2l_packed \ifmt, bgr565be
        declare_2l_packed \ifmt, rgb555be
        declare_2l_packed \ifmt, bgr555be
.endm

declare_rgb16le_funcs_2l nv12
declare_rgb16be_funcs_2l nv12
declare_rgb16le_funcs_2l nv21
declare_rgb16be_funcs_2l nv21
declare_rgb16le_funcs_2l yuv420p
declare_rgb16be_funcs_2l yuv420p
declare_rgb16le_funcs    yuv422p
declare_rgb16be_funcs    yuv422p

// --------------------------------------------------------------------
// 2-lines-at-a-time path for yuva420p -> {argb,rgba,abgr,bgra}
// (32px main loop + 16px/overlap tail; loads real alpha directly into v4 or v7).

.macro load_alpha_reg rsrcA
.if alpha_v4
        ldr             q4, [\rsrcA], #16
.else
        ldr             q7, [\rsrcA], #16
.endif
.endm

.macro declare_2l_yuva ofmt
function ff_yuva420p_to_\ofmt\()_neon, export=1
        set_format_predicates \ofmt
        uxtw            widthx, width
        dup             v3.8h, y_offset
        dup             v0.8h, y_coeff
        ld1             {v1.1d}, [table_ptr]
        src_load_args_yuva420p_2l
        dst_load_args_\ofmt\()_2l
        setup_tail_rewind packed_tail_rw

        movi            v31.16b, #0x80
        mov             orig_height, height
1:
        mov             cur_width, width
        cmp             cur_width, #32
        b.lt            4f
        .p2align 4
2:
        load_chroma32_yuv420p
        offsets_and_2l_luma
        load_alpha_reg  srcA
        process_row_from_y \ofmt, v26, v27, dst0,    dst0,    dst0
        load_alpha_reg  l2_srcA
        process_row_from_y \ofmt, v28, v29, l2_dst0, l2_dst0, l2_dst0
        unpack_chroma32_hi
        offsets_and_2l_luma
        load_alpha_reg  srcA
        process_row_from_y \ofmt, v26, v27, dst0,    dst0,    dst0
        load_alpha_reg  l2_srcA
        process_row_from_y \ofmt, v28, v29, l2_dst0, l2_dst0, l2_dst0
        sub             cur_width, cur_width, #32
        cmp             cur_width, #32
        b.ge            2b
4:
        cbz             cur_width, 5f
6:
        load_chroma_yuv420p
        offsets_and_2l_luma
        load_alpha_reg  srcA
        process_row_from_y \ofmt, v26, v27, dst0,    dst0,    dst0
        load_alpha_reg  l2_srcA
        process_row_from_y \ofmt, v28, v29, l2_dst0, l2_dst0, l2_dst0
        subs            cur_width, cur_width, #16
        b.lt            3f
5:
        cbz             packed_tail_rw, 3f
        src_rewind_yuva420p_2l packed_tail_rw
        dst_rewind_packed_2l \ofmt, packed_tail_rw
        b               6b
3:
        dst_increment_packed_2l
        src_increment_yuva420p_2l
        subs            height, height, #2
        b.gt            1b
        mov             w0, orig_height
        ret
endfunc
.endm

declare_2l_yuva argb
declare_2l_yuva rgba
declare_2l_yuva abgr
declare_2l_yuva bgra
