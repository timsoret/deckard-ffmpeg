/* -*-arm64-*-
 * vim: syntax=arm64asm
 *
 * Copyright (c) 2022 J. Dekker <jdek@itanimul.li>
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
#define VVC_MAX_PB_SIZE 128

const qpel_filters, align=4
        .byte           0,  0,  0,  0,  0,  0, 0,  0
        .byte           -1, 4,-10, 58, 17, -5, 1,  0
        .byte           -1, 4,-11, 40, 40,-11, 4, -1
        .byte           0,  1, -5, 17, 58,-10, 4, -1
endconst

const qpel_filters_abs, align=4
        .byte           0,  0,  0,  0,  0,  0, 0,  0
        .byte           1,  4, 10, 58, 17,  5, 1,  0
        .byte           1,  4, 11, 40, 40, 11, 4,  1
        .byte           0,  1,  5, 17, 58, 10, 4,  1
endconst

.macro load_filter m
        movrel          x15, qpel_filters
        add             x15, x15, \m, lsl #3
        ld1             {v0.8b}, [x15]
        sxtl            v0.8h, v0.8b
.endm

.macro vvc_load_filter m
        ld1             {v0.8b}, [\m]
        sxtl            v0.8h, v0.8b
.endm

.macro load_qpel_filterb freg, xreg
        movrel          \xreg, qpel_filters_abs
        add             \xreg, \xreg, \freg, lsl #3
        ld4r            {v0.16b, v1.16b, v2.16b, v3.16b}, [\xreg], #4
        ld4r            {v4.16b, v5.16b, v6.16b, v7.16b}, [\xreg]
.endm

.macro calc_qpelb dst, src0, src1, src2, src3, src4, src5, src6, src7
        umull           \dst\().8h, \src1\().8b, v1.8b
        umlsl           \dst\().8h, \src0\().8b, v0.8b
        umlsl           \dst\().8h, \src2\().8b, v2.8b
        umlal           \dst\().8h, \src3\().8b, v3.8b
        umlal           \dst\().8h, \src4\().8b, v4.8b
        umlsl           \dst\().8h, \src5\().8b, v5.8b
        umlal           \dst\().8h, \src6\().8b, v6.8b
        umlsl           \dst\().8h, \src7\().8b, v7.8b
.endm

.macro calc_qpelb2 dst, src0, src1, src2, src3, src4, src5, src6, src7
        umull2          \dst\().8h, \src1\().16b, v1.16b
        umlsl2          \dst\().8h, \src0\().16b, v0.16b
        umlsl2          \dst\().8h, \src2\().16b, v2.16b
        umlal2          \dst\().8h, \src3\().16b, v3.16b
        umlal2          \dst\().8h, \src4\().16b, v4.16b
        umlsl2          \dst\().8h, \src5\().16b, v5.16b
        umlal2          \dst\().8h, \src6\().16b, v6.16b
        umlsl2          \dst\().8h, \src7\().16b, v7.16b
.endm

.macro load_qpel_filterh freg, xreg
        movrel          \xreg, qpel_filters
        add             \xreg, \xreg, \freg, lsl #3
        ld1             {v0.8b}, [\xreg]
        sxtl            v0.8h, v0.8b
.endm

.macro vvc_load_qpel_filterh freg
        ld1             {v0.8b}, [\freg]
        sxtl            v0.8h, v0.8b
.endm

.macro calc_qpelh dst, src0, src1, src2, src3, src4, src5, src6, src7, op, shift=6
        smull           \dst\().4s, \src0\().4h, v0.h[0]
        smlal           \dst\().4s, \src1\().4h, v0.h[1]
        smlal           \dst\().4s, \src2\().4h, v0.h[2]
        smlal           \dst\().4s, \src3\().4h, v0.h[3]
        smlal           \dst\().4s, \src4\().4h, v0.h[4]
        smlal           \dst\().4s, \src5\().4h, v0.h[5]
        smlal           \dst\().4s, \src6\().4h, v0.h[6]
        smlal           \dst\().4s, \src7\().4h, v0.h[7]
.ifc \op, sqxtn
        sqxtn           \dst\().4h, \dst\().4s
.else
.ifc \op, sshr
        sshr            \dst\().4s, \dst\().4s, \shift
.else
        \op             \dst\().4h, \dst\().4s, \shift
.endif
.endif
.endm

.macro calc_qpelh2 dst, dstt, src0, src1, src2, src3, src4, src5, src6, src7, op, shift=6
        smull2          \dstt\().4s, \src0\().8h, v0.h[0]
        smlal2          \dstt\().4s, \src1\().8h, v0.h[1]
        smlal2          \dstt\().4s, \src2\().8h, v0.h[2]
        smlal2          \dstt\().4s, \src3\().8h, v0.h[3]
        smlal2          \dstt\().4s, \src4\().8h, v0.h[4]
        smlal2          \dstt\().4s, \src5\().8h, v0.h[5]
        smlal2          \dstt\().4s, \src6\().8h, v0.h[6]
        smlal2          \dstt\().4s, \src7\().8h, v0.h[7]
.ifc \op, sqxtn2
        sqxtn2          \dst\().8h, \dstt\().4s
.else
.ifc \op, sshr
        sshr            \dst\().4s, \dstt\().4s, \shift
.else
        \op             \dst\().8h, \dstt\().4s, \shift
.endif
.endif
.endm

.macro calc_all op=calc
        \op             v23, v16, v17, v18, v19, v20, v21, v22, v23
        b.eq            2f
        \op             v16, v17, v18, v19, v20, v21, v22, v23, v16
        b.eq            2f
        \op             v17, v18, v19, v20, v21, v22, v23, v16, v17
        b.eq            2f
        \op             v18, v19, v20, v21, v22, v23, v16, v17, v18
        b.eq            2f
        \op             v19, v20, v21, v22, v23, v16, v17, v18, v19
        b.eq            2f
        \op             v20, v21, v22, v23, v16, v17, v18, v19, v20
        b.eq            2f
        \op             v21, v22, v23, v16, v17, v18, v19, v20, v21
        b.eq            2f
        \op             v22, v23, v16, v17, v18, v19, v20, v21, v22
        b.hi            1b
.endm

.macro calc_all2 op=calc
        \op             v30, v31, v16, v18, v20, v22, v24, v26, v28, v30, v17, v19, v21, v23, v25, v27, v29, v31
        b.eq            2f
        \op             v16, v17, v18, v20, v22, v24, v26, v28, v30, v16, v19, v21, v23, v25, v27, v29, v31, v17
        b.eq            2f
        \op             v18, v19, v20, v22, v24, v26, v28, v30, v16, v18, v21, v23, v25, v27, v29, v31, v17, v19
        b.eq            2f
        \op             v20, v21, v22, v24, v26, v28, v30, v16, v18, v20, v23, v25, v27, v29, v31, v17, v19, v21
        b.eq            2f
        \op             v22, v23, v24, v26, v28, v30, v16, v18, v20, v22, v25, v27, v29, v31, v17, v19, v21, v23
        b.eq            2f
        \op             v24, v25, v26, v28, v30, v16, v18, v20, v22, v24, v27, v29, v31, v17, v19, v21, v23, v25
        b.eq            2f
        \op             v26, v27, v28, v30, v16, v18, v20, v22, v24, v26, v29, v31, v17, v19, v21, v23, v25, v27
        b.eq            2f
        \op             v28, v29, v30, v16, v18, v20, v22, v24, v26, v28, v31, v17, v19, v21, v23, v25, v27, v29
        b.hi            1b
.endm

/*
 * Blend-and-narrow tails shared by the qpel_uni and qpel_bi horizontal
 * filters.
 */
.macro post_h_2reg type, sz, r0, r1, s0, s1
.ifc \type, qpel_bi
        sqadd           \r0\sz, \r0\sz, \s0\sz
        sqadd           \r1\sz, \r1\sz, \s1\sz
        sqrshrun        \r0\().8b, \r0\().8h, #7
        sqrshrun        \r1\().8b, \r1\().8h, #7
.else
        sqrshrun        \r0\().8b, \r0\().8h, #6
        sqrshrun        \r1\().8b, \r1\().8h, #6
.endif
.endm

.macro post_h_4reg type, r0, r1, r2, r3, s0, s1, s2, s3
.ifc \type, qpel_bi
        sqadd           \r0\().8h, \r0\().8h, \s0\().8h
        sqadd           \r1\().8h, \r1\().8h, \s1\().8h
        sqadd           \r2\().8h, \r2\().8h, \s2\().8h
        sqadd           \r3\().8h, \r3\().8h, \s3\().8h
        sqrshrun        \r0\().8b, \r0\().8h, #7
        sqrshrun        \r1\().8b, \r1\().8h, #7
        sqrshrun        \r2\().8b, \r2\().8h, #7
        sqrshrun        \r3\().8b, \r3\().8h, #7
.else
        sqrshrun        \r0\().8b, \r0\().8h, #6
        sqrshrun        \r1\().8b, \r1\().8h, #6
        sqrshrun        \r2\().8b, \r2\().8h, #6
        sqrshrun        \r3\().8b, \r3\().8h, #6
.endif
.endm

.macro uni_w_mul o, i, t
        smull           \o\().4s, \i\().4h, v30.4h
.ifnb   \t
        smull2          \t\().4s, \i\().8h, v30.8h
.endif
.endm

.macro uni_w_shift o, i, t
        sqrshl          \o\().4s, \o\().4s, v31.4s
.ifnb   \t
        sqrshl          \t\().4s, \t\().4s, v31.4s
.endif
.endm

.macro uni_w_off o, i, t
        sqadd           \o\().4s, \o\().4s, v29.4s
.ifnb   \t
        sqadd           \t\().4s, \t\().4s, v29.4s
.endif
.endm

.macro uni_w_n16 o, i, t
        sqxtn           \o\().4h, \o\().4s
.ifnb   \t
        sqxtn2          \o\().8h, \t\().4s
.endif
.endm

.macro uni_w_n8 o, i, t
        sqxtun          \o\().8b, \o\().8h
.endm

/* Run one stage over every block of a row. */
.macro uni_w_stage op, o0, i0, t0, o1, i1, t1, o2, i2, t2
        \op             \o0, \i0, \t0
.ifnb   \o1
        \op             \o1, \i1, \t1
.endif
.ifnb   \o2
        \op             \o2, \i2, \t2
.endif
.endm

.macro uni_w_post o0, i0, t0, o1, i1, t1, o2, i2, t2
        uni_w_stage     uni_w_mul,   \o0, \i0, \t0, \o1, \i1, \t1, \o2, \i2, \t2
        uni_w_stage     uni_w_shift, \o0, \i0, \t0, \o1, \i1, \t1, \o2, \i2, \t2
        uni_w_stage     uni_w_off,   \o0, \i0, \t0, \o1, \i1, \t1, \o2, \i2, \t2
        uni_w_stage     uni_w_n16,   \o0, \i0, \t0, \o1, \i1, \t1, \o2, \i2, \t2
        uni_w_stage     uni_w_n8,    \o0, \i0, \t0, \o1, \i1, \t1, \o2, \i2, \t2
.endm

// =============================================================================
// VVC 16-bit NEON 1D Horizontal QPEL (put & uni, signed filter support)
// =============================================================================
.macro vvc_put_qpel_h type
.ifc \type, qpel
        dst        .req x0
        dststride  .req x7
        src        .req x1
        srcstride  .req x2
        height     .req x3
        heightw    .req w3
        mx         .req x4
        width      .req w6
.else
        dst        .req x0
        dststride  .req x1
        src        .req x2
        srcstride  .req x3
        height     .req x4
        heightw    .req w4
        mx         .req x5
        width      .req w7
.endif

.ifc \type, qpel
function ff_hevc_put_hevc_h4_8_neon, export=0
        uxtl            v16.8h,  v16.8b
        uxtl            v17.8h,  v17.8b
        uxtl            v18.8h,  v18.8b
        uxtl            v19.8h,  v19.8b
        mul             v23.4h,  v16.4h, v0.h[0]
        mul             v24.4h,  v18.4h, v0.h[0]
.irpc i, 1234567
        ext             v20.16b, v16.16b, v17.16b, #(2*\i)
        ext             v21.16b, v18.16b, v19.16b, #(2*\i)
        mla             v23.4h,  v20.4h, v0.h[\i]
        mla             v24.4h,  v21.4h, v0.h[\i]
.endr
        ret
endfunc

function ff_hevc_put_hevc_h8_8_neon, export=0
        uxtl            v16.8h,  v16.8b
        uxtl            v17.8h,  v17.8b
        uxtl            v18.8h,  v18.8b
        uxtl            v19.8h,  v19.8b
        mul             v23.8h,  v16.8h, v0.h[0]
        mul             v24.8h,  v18.8h, v0.h[0]
.irpc i, 1234567
        ext             v20.16b, v16.16b, v17.16b, #(2*\i)
        ext             v21.16b, v18.16b, v19.16b, #(2*\i)
        mla             v23.8h,  v20.8h, v0.h[\i]
        mla             v24.8h,  v21.8h, v0.h[\i]
.endr
        ret
endfunc

function ff_hevc_put_hevc_h16_8_neon, export=0
        uxtl            v17.8h,  v17.8b
        uxtl            v18.8h,  v18.8b
        uxtl            v20.8h,  v20.8b
        uxtl            v21.8h,  v21.8b
        mul             v26.8h,  v16.8h, v0.h[0]
        mul             v27.8h,  v17.8h, v0.h[0]
        mul             v28.8h,  v19.8h, v0.h[0]
        mul             v29.8h,  v20.8h, v0.h[0]
.irpc i, 1234567
        ext             v22.16b, v16.16b, v17.16b, #(2*\i)
        ext             v23.16b, v17.16b, v18.16b, #(2*\i)
        ext             v24.16b, v19.16b, v20.16b, #(2*\i)
        ext             v25.16b, v20.16b, v21.16b, #(2*\i)
        mla             v26.8h,  v22.8h, v0.h[\i]
        mla             v27.8h,  v23.8h, v0.h[\i]
        mla             v28.8h,  v24.8h, v0.h[\i]
        mla             v29.8h,  v25.8h, v0.h[\i]
.endr
        ret
endfunc
.endif

function ff_vvc_put_\type\()_h4_8_neon, export=1
        vvc_load_filter mx
        sub             src, src, #3
        mov             mx, x30
.ifc \type, qpel
        mov             dststride, #(VVC_MAX_PB_SIZE << 1)
        lsl             x13, srcstride, #1
        mov             x14, #(VVC_MAX_PB_SIZE << 2)
.else
        lsl             x14, dststride, #1
        lsl             x13, srcstride, #1
.endif
        add             x10, dst, dststride
        add             x12, src, srcstride
0:      ld1             {v16.8b, v17.8b}, [src], x13
        ld1             {v18.8b, v19.8b}, [x12], x13
        bl              ff_hevc_put_hevc_h4_8_neon
        subs            heightw, heightw, #2
.ifc \type, qpel
        st1             {v23.4h}, [dst], x14
        st1             {v24.4h}, [x10], x14
.else
        sqrshrun        v23.8b, v23.8h, #6
        sqrshrun        v24.8b, v24.8h, #6
        st1             {v23.s}[0], [dst], x14
        st1             {v24.s}[0], [x10], x14
.endif
        b.gt            0b
        ret             mx
endfunc

function ff_vvc_put_\type\()_h8_8_neon, export=1
        vvc_load_filter mx
        sub             src, src, #3
        mov             mx, x30
.ifc \type, qpel
        mov             dststride, #(VVC_MAX_PB_SIZE << 1)
        lsl             x13, srcstride, #1
        mov             x14, #(VVC_MAX_PB_SIZE << 2)
.else
        lsl             x14, dststride, #1
        lsl             x13, srcstride, #1
.endif
        add             x10, dst, dststride
        add             x12, src, srcstride
0:      ld1             {v16.8b, v17.8b}, [src], x13
        ld1             {v18.8b, v19.8b}, [x12], x13
        bl              ff_hevc_put_hevc_h8_8_neon
        subs            heightw, heightw, #2
.ifc \type, qpel
        st1             {v23.8h}, [dst], x14
        st1             {v24.8h}, [x10], x14
.else
        sqrshrun        v23.8b, v23.8h, #6
        sqrshrun        v24.8b, v24.8h, #6
        st1             {v23.8b}, [dst], x14
        st1             {v24.8b}, [x10], x14
.endif
        b.gt            0b
        ret             mx
endfunc

function ff_vvc_put_\type\()_h16_8_neon, export=1
        vvc_load_filter mx
        sxtw            height, heightw
        sub             src, src, #3
        mov             mx, x30
.ifc \type, qpel
        mov             dststride, #(VVC_MAX_PB_SIZE << 1)
        lsl             x13, srcstride, #1
        mov             x14, #(VVC_MAX_PB_SIZE << 2)
.else
        lsl             x14, dststride, #1
        lsl             x13, srcstride, #1
.endif
        add             x10, dst, dststride
        add             x12, src, srcstride
1:      ld1             {v16.8b-v18.8b}, [src], x13
        ld1             {v19.8b-v21.8b}, [x12], x13
        uxtl            v16.8h,  v16.8b
        uxtl            v19.8h,  v19.8b
        bl              ff_hevc_put_hevc_h16_8_neon
        subs            height, height, #2
.ifc \type, qpel
        st1             {v26.8h, v27.8h}, [dst], x14
        st1             {v28.8h, v29.8h}, [x10], x14
.else
        sqrshrun        v26.8b,  v26.8h, #6
        sqrshrun2       v26.16b, v27.8h, #6
        sqrshrun        v28.8b,  v28.8h, #6
        sqrshrun2       v28.16b, v29.8h, #6
        st1             {v26.16b}, [dst], x14
        st1             {v28.16b}, [x10], x14
.endif
        b.gt            1b
        ret             mx
endfunc

function ff_vvc_put_\type\()_h32_8_neon, export=1
        vvc_load_filter mx
        sxtw            height, heightw
        sub             src, src, #3
        mov             mx, x30
.ifc \type, qpel
        mov             dststride, #(VVC_MAX_PB_SIZE << 1)
        lsl             x13, srcstride, #1
        mov             x14, #(VVC_MAX_PB_SIZE << 2)
        sub             x14, x14, width, uxtw #1
.else
        lsl             x14, dststride, #1
        lsl             x13, srcstride, #1
        sub             x14, x14, width, uxtw
.endif
        sub             x13, x13, width, uxtw
        sub             x13, x13, #8
        add             x10, dst, dststride
        add             x12, src, srcstride
0:      mov             w9, width
        ld1             {v16.8b}, [src], #8
        ld1             {v19.8b}, [x12], #8
        uxtl            v16.8h, v16.8b
        uxtl            v19.8h, v19.8b
1:      ld1             {v17.8b-v18.8b}, [src], #16
        ld1             {v20.8b-v21.8b}, [x12], #16
        bl              ff_hevc_put_hevc_h16_8_neon
        subs            w9, w9, #16
        mov             v16.16b, v18.16b
        mov             v19.16b, v21.16b
.ifc \type, qpel
        st1             {v26.8h, v27.8h}, [dst], #32
        st1             {v28.8h, v29.8h}, [x10], #32
.else
        sqrshrun        v26.8b,  v26.8h, #6
        sqrshrun2       v26.16b, v27.8h, #6
        sqrshrun        v28.8b,  v28.8h, #6
        sqrshrun2       v28.16b, v29.8h, #6
        st1             {v26.16b}, [dst], #16
        st1             {v28.16b}, [x10], #16
.endif
        b.gt            1b
        subs            height, height, #2
        add             src, src, x13
        add             x12, x12, x13
        add             dst, dst, x14
        add             x10, x10, x14
        b.gt            0b
        ret             mx
endfunc

.unreq height
.unreq heightw
.unreq width
.unreq src
.unreq dst
.unreq srcstride
.unreq dststride
.unreq mx
.endm

vvc_put_qpel_h qpel
vvc_put_qpel_h qpel_uni

// =============================================================================
// HEVC Byte-Domain NEON 1D Horizontal QPEL (put, uni, bi — ALL widths 4..64)
// =============================================================================

.macro qpel_b_chunk8 d_lo, s0, s1
        ext             v18.16b, \s0\().16b, \s1\().16b, #1
        ext             v19.16b, \s0\().16b, \s1\().16b, #2
        ext             v20.16b, \s0\().16b, \s1\().16b, #3
        ext             v21.16b, \s0\().16b, \s1\().16b, #4
        ext             v22.16b, \s0\().16b, \s1\().16b, #5
        ext             v23.16b, \s0\().16b, \s1\().16b, #6
        ext             v24.16b, \s0\().16b, \s1\().16b, #7
        calc_qpelb      \d_lo, \s0, v18, v19, v20, v21, v22, v23, v24
.endm

.macro qpel_b_chunk16 d_lo, d_hi, s0, s1
        ext             v18.16b, \s0\().16b, \s1\().16b, #1
        ext             v19.16b, \s0\().16b, \s1\().16b, #2
        ext             v20.16b, \s0\().16b, \s1\().16b, #3
        ext             v21.16b, \s0\().16b, \s1\().16b, #4
        ext             v22.16b, \s0\().16b, \s1\().16b, #5
        ext             v23.16b, \s0\().16b, \s1\().16b, #6
        ext             v24.16b, \s0\().16b, \s1\().16b, #7
        calc_qpelb      \d_lo, \s0, v18, v19, v20, v21, v22, v23, v24
        calc_qpelb2     \d_hi, \s0, v18, v19, v20, v21, v22, v23, v24
.endm

.macro qpel_h_store16 mode, doff, s2off=0
  .ifc \mode, put
        stp             q25, q26, [x0, #\doff]
  .endif
  .ifc \mode, uni
        sqrshrun        v25.8b,  v25.8h, #6
        sqrshrun2       v25.16b, v26.8h, #6
        str             q25, [x0, #\doff]
  .endif
  .ifc \mode, bi
        ldp             q27, q28, [x4, #\s2off]
        sqadd           v25.8h, v25.8h, v27.8h
        sqadd           v26.8h, v26.8h, v28.8h
        sqrshrun        v25.8b,  v25.8h, #7
        sqrshrun2       v25.16b, v26.8h, #7
        str             q25, [x0, #\doff]
  .endif
.endm

.macro emit_hevc_qpel_h_neon mode, fn_prefix
.macro _qh_setup_\mode
  .ifc \mode, put
        load_qpel_filterb x4, x15
        mov             w5, w3
        mov             x3, x2
        sub             x2, x1, #3
        mov             x1, #(HEVC_MAX_PB_SIZE * 2)
  .endif
  .ifc \mode, uni
        load_qpel_filterb x5, x15
        mov             w5, w4
        sub             x2, x2, #3
  .endif
  .ifc \mode, bi
        load_qpel_filterb x6, x15
        sub             x2, x2, #3
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
  .endif
.endm

function \fn_prefix\()4_8_neon, export=1
        _qh_setup_\mode
1:      ldr             q16, [x2]
        add             x2, x2, x3
        qpel_b_chunk8   v25, v16, v16
  .ifc \mode, put
        str             d25, [x0]
  .endif
  .ifc \mode, uni
        sqrshrun        v25.8b, v25.8h, #6
        str             s25, [x0]
  .endif
  .ifc \mode, bi
        ldr             d27, [x4]
        add             x4, x4, x10
        sqadd           v25.4h, v25.4h, v27.4h
        sqrshrun        v25.8b, v25.8h, #7
        str             s25, [x0]
  .endif
        add             x0, x0, x1
        subs            w5, w5, #1
        b.ne            1b
        ret
endfunc

function \fn_prefix\()6_8_neon, export=1
        _qh_setup_\mode
1:      ldr             q16, [x2]
        add             x2, x2, x3
        qpel_b_chunk8   v25, v16, v16
  .ifc \mode, put
        str             d25, [x0]
        add             x9, x0, #8
        st1             {v25.s}[2], [x9]
  .endif
  .ifc \mode, uni
        sqrshrun        v25.8b, v25.8h, #6
        str             s25, [x0]
        add             x9, x0, #4
        st1             {v25.h}[2], [x9]
  .endif
  .ifc \mode, bi
        ldr             q27, [x4]
        add             x4, x4, x10
        sqadd           v25.8h, v25.8h, v27.8h
        sqrshrun        v25.8b, v25.8h, #7
        str             s25, [x0]
        add             x9, x0, #4
        st1             {v25.h}[2], [x9]
  .endif
        add             x0, x0, x1
        subs            w5, w5, #1
        b.ne            1b
        ret
endfunc

function \fn_prefix\()8_8_neon, export=1
        _qh_setup_\mode
1:      ldr             q16, [x2]
        add             x2, x2, x3
        qpel_b_chunk8   v25, v16, v16
  .ifc \mode, put
        str             q25, [x0]
  .endif
  .ifc \mode, uni
        sqrshrun        v25.8b, v25.8h, #6
        str             d25, [x0]
  .endif
  .ifc \mode, bi
        ldr             q27, [x4]
        add             x4, x4, x10
        sqadd           v25.8h, v25.8h, v27.8h
        sqrshrun        v25.8b, v25.8h, #7
        str             d25, [x0]
  .endif
        add             x0, x0, x1
        subs            w5, w5, #1
        b.ne            1b
        ret
endfunc

function \fn_prefix\()12_8_neon, export=1
        _qh_setup_\mode
1:      ldr             q16, [x2]
        ldr             s17, [x2, #16]
        add             x2, x2, x3
        qpel_b_chunk16  v25, v26, v16, v17
  .ifc \mode, put
        str             q25, [x0]
        str             d26, [x0, #16]
  .endif
  .ifc \mode, uni
        sqrshrun        v25.8b, v25.8h, #6
        sqrshrun        v26.8b, v26.8h, #6
        str             d25, [x0]
        str             s26, [x0, #8]
  .endif
  .ifc \mode, bi
        ldr             q27, [x4]
        ldr             d28, [x4, #16]
        add             x4, x4, x10
        sqadd           v25.8h, v25.8h, v27.8h
        sqadd           v26.4h, v26.4h, v28.4h
        sqrshrun        v25.8b, v25.8h, #7
        sqrshrun        v26.8b, v26.8h, #7
        str             d25, [x0]
        str             s26, [x0, #8]
  .endif
        add             x0, x0, x1
        subs            w5, w5, #1
        b.ne            1b
        ret
endfunc

function \fn_prefix\()16_8_neon, export=1
        _qh_setup_\mode
1:      ldr             q16, [x2]
        ldr             d17, [x2, #16]
        add             x2, x2, x3
        qpel_b_chunk16  v25, v26, v16, v17
        qpel_h_store16  \mode, 0, 0
  .ifc \mode, bi
        add             x4, x4, x10
  .endif
        add             x0, x0, x1
        subs            w5, w5, #1
        b.ne            1b
        ret
endfunc

function \fn_prefix\()24_8_neon, export=1
        _qh_setup_\mode
1:      ldp             q16, q17, [x2]
        add             x2, x2, x3
        qpel_b_chunk16  v25, v26, v16, v17
        qpel_h_store16  \mode, 0, 0
        qpel_b_chunk8   v25, v17, v17
  .ifc \mode, put
        str             q25, [x0, #32]
  .endif
  .ifc \mode, uni
        sqrshrun        v25.8b, v25.8h, #6
        str             d25, [x0, #16]
  .endif
  .ifc \mode, bi
        ldr             q27, [x4, #32]
        add             x4, x4, x10
        sqadd           v25.8h, v25.8h, v27.8h
        sqrshrun        v25.8b, v25.8h, #7
        str             d25, [x0, #16]
  .endif
        add             x0, x0, x1
        subs            w5, w5, #1
        b.ne            1b
        ret
endfunc

function \fn_prefix\()32_8_neon, export=1
        _qh_setup_\mode
1:      ldp             q16, q17, [x2]
        ldr             d29, [x2, #32]
        add             x2, x2, x3
        qpel_b_chunk16  v25, v26, v16, v17
        qpel_h_store16  \mode, 0, 0
        qpel_b_chunk16  v25, v26, v17, v29
  .ifc \mode, put
        qpel_h_store16  \mode, 32, 0
  .else
        qpel_h_store16  \mode, 16, 32
  .endif
  .ifc \mode, bi
        add             x4, x4, x10
  .endif
        add             x0, x0, x1
        subs            w5, w5, #1
        b.ne            1b
        ret
endfunc

function \fn_prefix\()48_8_neon, export=1
        _qh_setup_\mode
1:      ldp             q16, q17, [x2]
        qpel_b_chunk16  v25, v26, v16, v17
        qpel_h_store16  \mode, 0, 0
        ldr             q16, [x2, #32]
        qpel_b_chunk16  v25, v26, v17, v16
  .ifc \mode, put
        qpel_h_store16  \mode, 32, 0
  .else
        qpel_h_store16  \mode, 16, 32
  .endif
        ldr             d17, [x2, #48]
        add             x2, x2, x3
        qpel_b_chunk16  v25, v26, v16, v17
  .ifc \mode, put
        qpel_h_store16  \mode, 64, 0
  .else
        qpel_h_store16  \mode, 32, 64
  .endif
  .ifc \mode, bi
        add             x4, x4, x10
  .endif
        add             x0, x0, x1
        subs            w5, w5, #1
        b.ne            1b
        ret
endfunc

function \fn_prefix\()64_8_neon, export=1
        _qh_setup_\mode
1:      ldp             q16, q17, [x2]
        qpel_b_chunk16  v25, v26, v16, v17
        qpel_h_store16  \mode, 0, 0
        ldr             q16, [x2, #32]
        qpel_b_chunk16  v25, v26, v17, v16
  .ifc \mode, put
        qpel_h_store16  \mode, 32, 0
  .else
        qpel_h_store16  \mode, 16, 32
  .endif
        ldr             q17, [x2, #48]
        qpel_b_chunk16  v25, v26, v16, v17
  .ifc \mode, put
        qpel_h_store16  \mode, 64, 0
  .else
        qpel_h_store16  \mode, 32, 64
  .endif
        ldr             d16, [x2, #64]
        add             x2, x2, x3
        qpel_b_chunk16  v25, v26, v17, v16
  .ifc \mode, put
        qpel_h_store16  \mode, 96, 0
  .else
        qpel_h_store16  \mode, 48, 96
  .endif
  .ifc \mode, bi
        add             x4, x4, x10
  .endif
        add             x0, x0, x1
        subs            w5, w5, #1
        b.ne            1b
        ret
endfunc
.endm

emit_hevc_qpel_h_neon put, ff_hevc_put_hevc_qpel_h
emit_hevc_qpel_h_neon uni, ff_hevc_put_hevc_qpel_uni_h
emit_hevc_qpel_h_neon bi,  ff_hevc_put_hevc_qpel_bi_h

.macro qpel_v4_step tmp, src0, src1, src2, src3, src4, src5, src6, src7
        ld1             {\tmp\().s}[0], [x1], x2
        calc_qpelb      v24, \src0, \src1, \src2, \src3, \src4, \src5, \src6, \src7
        st1             {v24.4h}, [x0], x9
        subs            w3, w3, #1
.endm

function ff_hevc_put_hevc_qpel_v4_8_neon, export=1
        load_qpel_filterb x5, x4
        sub             x1, x1, x2, lsl #1
        mov             x9, #(HEVC_MAX_PB_SIZE * 2)
        sub             x1, x1, x2
        ldr             s16, [x1]
        ldr             s17, [x1, x2]
        add             x1, x1, x2, lsl #1
        ldr             s18, [x1]
        ldr             s19, [x1, x2]
        add             x1, x1, x2, lsl #1
        ldr             s20, [x1]
        ldr             s21, [x1, x2]
        add             x1, x1, x2, lsl #1
        ldr             s22, [x1]
        add             x1, x1, x2
1:      calc_all qpel_v4_step
2:      ret
endfunc

.macro qpel_v6_step tmp, src0, src1, src2, src3, src4, src5, src6, src7
        ld1             {\tmp\().8b}, [x1], x2
        calc_qpelb      v24, \src0, \src1, \src2, \src3, \src4, \src5, \src6, \src7
        st1             {v24.4h}, [x0], #8
        st1             {v24.s}[2], [x0], x9
        subs            w3, w3, #1
.endm

function ff_hevc_put_hevc_qpel_v6_8_neon, export=1
        load_qpel_filterb x5, x4
        sub             x1, x1, x2, lsl #1
        mov             x9, #(HEVC_MAX_PB_SIZE * 2 - 8)
        sub             x1, x1, x2
        ldr             d16, [x1]
        ldr             d17, [x1, x2]
        add             x1, x1, x2, lsl #1
        ldr             d18, [x1]
        ldr             d19, [x1, x2]
        add             x1, x1, x2, lsl #1
        ldr             d20, [x1]
        ldr             d21, [x1, x2]
        add             x1, x1, x2, lsl #1
        ldr             d22, [x1]
        add             x1, x1, x2
1:      calc_all qpel_v6_step
2:      ret
endfunc

.macro qpel_v8_step tmp, src0, src1, src2, src3, src4, src5, src6, src7
        ld1             {\tmp\().8b}, [x1], x2
        calc_qpelb      v24, \src0, \src1, \src2, \src3, \src4, \src5, \src6, \src7
        st1             {v24.8h}, [x0], x9
        subs            w3, w3, #1
.endm

function ff_hevc_put_hevc_qpel_v8_8_neon, export=1
        load_qpel_filterb x5, x4
        sub             x1, x1, x2, lsl #1
        mov             x9, #(HEVC_MAX_PB_SIZE * 2)
        sub             x1, x1, x2
        ldr             d16, [x1]
        ldr             d17, [x1, x2]
        add             x1, x1, x2, lsl #1
        ldr             d18, [x1]
        ldr             d19, [x1, x2]
        add             x1, x1, x2, lsl #1
        ldr             d20, [x1]
        ldr             d21, [x1, x2]
        add             x1, x1, x2, lsl #1
        ldr             d22, [x1]
        add             x1, x1, x2
1:      calc_all qpel_v8_step
2:      ret
endfunc

.macro qpel_v12_step tmp, src0, src1, src2, src3, src4, src5, src6, src7
        ld1             {\tmp\().16b}, [x1], x2
        calc_qpelb      v24, \src0, \src1, \src2, \src3, \src4, \src5, \src6, \src7
        calc_qpelb2     v25, \src0, \src1, \src2, \src3, \src4, \src5, \src6, \src7
        st1             {v24.8h}, [x0], #16
        subs            w3, w3, #1
        st1             {v25.4h}, [x0], x9
.endm

function ff_hevc_put_hevc_qpel_v12_8_neon, export=1
        load_qpel_filterb x5, x4
        sub             x1, x1, x2, lsl #1
        mov             x9, #(HEVC_MAX_PB_SIZE * 2 - 16)
        sub             x1, x1, x2
        ldr             q16, [x1]
        ldr             q17, [x1, x2]
        add             x1, x1, x2, lsl #1
        ldr             q18, [x1]
        ldr             q19, [x1, x2]
        add             x1, x1, x2, lsl #1
        ldr             q20, [x1]
        ldr             q21, [x1, x2]
        add             x1, x1, x2, lsl #1
        ldr             q22, [x1]
        add             x1, x1, x2
1:      calc_all qpel_v12_step
2:      ret
endfunc

.macro qpel_v16_step tmp, src0, src1, src2, src3, src4, src5, src6, src7
        ld1             {\tmp\().16b}, [x1], x2
        calc_qpelb      v24, \src0, \src1, \src2, \src3, \src4, \src5, \src6, \src7
        calc_qpelb2     v25, \src0, \src1, \src2, \src3, \src4, \src5, \src6, \src7
        subs            w3, w3, #1
        st1             {v24.8h, v25.8h}, [x0], x9
.endm

function ff_hevc_put_hevc_qpel_v16_8_neon, export=1
        load_qpel_filterb x5, x4
        sub             x1, x1, x2, lsl #1
        mov             x9, #(HEVC_MAX_PB_SIZE * 2)
        sub             x1, x1, x2
        ldr             q16, [x1]
        ldr             q17, [x1, x2]
        add             x1, x1, x2, lsl #1
        ldr             q18, [x1]
        ldr             q19, [x1, x2]
        add             x1, x1, x2, lsl #1
        ldr             q20, [x1]
        ldr             q21, [x1, x2]
        add             x1, x1, x2, lsl #1
        ldr             q22, [x1]
        add             x1, x1, x2
1:      calc_all qpel_v16_step
2:      ret
endfunc

.macro qpel_v24_step tmp0, tmp1, src0, src1, src2, src3, src4, src5, src6, src7, src8, src9, src10, src11, src12, src13, src14, src15
        ld1             {\tmp0\().16b, \tmp1\().16b}, [x1], x2
        calc_qpelb      v8,  \src0, \src1, \src2,  \src3,  \src4,  \src5,  \src6,  \src7
        calc_qpelb2     v9,  \src0, \src1, \src2,  \src3,  \src4,  \src5,  \src6,  \src7
        calc_qpelb      v10, \src8, \src9, \src10, \src11, \src12, \src13, \src14, \src15
        subs            w3, w3, #1
        st1             {v8.8h, v9.8h, v10.8h}, [x0], x9
.endm

// todo: reads #32 bytes

function ff_hevc_put_hevc_qpel_v24_8_neon, export=1
        sub             sp, sp, #32
        st1             {v8.8b, v9.8b, v10.8b}, [sp]
        load_qpel_filterb x5, x4
        sub             x1, x1, x2, lsl #1
        sub             x1, x1, x2
        mov             x9, #(HEVC_MAX_PB_SIZE * 2)
        ld1             {v16.16b, v17.16b}, [x1], x2
        ld1             {v18.16b, v19.16b}, [x1], x2
        ld1             {v20.16b, v21.16b}, [x1], x2
        ld1             {v22.16b, v23.16b}, [x1], x2
        ld1             {v24.16b, v25.16b}, [x1], x2
        ld1             {v26.16b, v27.16b}, [x1], x2
        ld1             {v28.16b, v29.16b}, [x1], x2
1:      calc_all2 qpel_v24_step
2:      ld1             {v8.8b, v9.8b, v10.8b}, [sp]
        add             sp, sp, #32
        ret
endfunc

.macro qpel_v32_step tmp0, tmp1, src0, src1, src2, src3, src4, src5, src6, src7, src8, src9, src10, src11, src12, src13, src14, src15
        ld1             {\tmp0\().16b, \tmp1\().16b}, [x1], x2
        calc_qpelb      v8,  \src0, \src1, \src2,  \src3,  \src4,  \src5,  \src6,  \src7
        calc_qpelb2     v9,  \src0, \src1, \src2,  \src3,  \src4,  \src5,  \src6,  \src7
        calc_qpelb      v10, \src8, \src9, \src10, \src11, \src12, \src13, \src14, \src15
        calc_qpelb2     v11, \src8, \src9, \src10, \src11, \src12, \src13, \src14, \src15
        subs            w3, w3, #1
        st1             {v8.8h-v11.8h}, [x0], x9
.endm

function ff_hevc_put_hevc_qpel_v32_8_neon, export=1
        sub             sp, sp, #32
        st1             {v8.8b-v11.8b}, [sp]
        load_qpel_filterb x5, x4
        sub             x1, x1, x2, lsl #1
        mov             x9, #(HEVC_MAX_PB_SIZE * 2)
        sub             x1, x1, x2
        ld1             {v16.16b, v17.16b}, [x1], x2
        ld1             {v18.16b, v19.16b}, [x1], x2
        ld1             {v20.16b, v21.16b}, [x1], x2
        ld1             {v22.16b, v23.16b}, [x1], x2
        ld1             {v24.16b, v25.16b}, [x1], x2
        ld1             {v26.16b, v27.16b}, [x1], x2
        ld1             {v28.16b, v29.16b}, [x1], x2
1:      calc_all2 qpel_v32_step
2:      ld1             {v8.8b-v11.8b}, [sp], #32
        ret
endfunc

function ff_hevc_put_hevc_qpel_v48_8_neon, export=1
        AARCH64_SIGN_LINK_REGISTER
        stp             x2, x3, [sp, #-48]!
        stp             x0, x1, [sp, #16]
        stp             x5, x30, [sp, #32]
        bl              X(ff_hevc_put_hevc_qpel_v24_8_neon)
        ldr             x5, [sp, #32]
        ldp             x0, x1, [sp, #16]
        ldp             x2, x3, [sp], #32
        add             x0, x0, #48
        add             x1, x1, #24
        bl              X(ff_hevc_put_hevc_qpel_v24_8_neon)
        ldr             x30, [sp, #8]
        add             sp, sp, #16
        AARCH64_VALIDATE_LINK_REGISTER
        ret
endfunc

.macro qpel_v64_step tmp0, tmp1, src0, src1, src2, src3, src4, src5, src6, src7, src8, src9, src10, src11, src12, src13, src14, src15
        ld1             {\tmp0\().16b, \tmp1\().16b}, [x8], x2
        calc_qpelb      v8,  \src0, \src1, \src2,  \src3,  \src4,  \src5,  \src6,  \src7
        calc_qpelb2     v9,  \src0, \src1, \src2,  \src3,  \src4,  \src5,  \src6,  \src7
        calc_qpelb      v10, \src8, \src9, \src10, \src11, \src12, \src13, \src14, \src15
        calc_qpelb2     v11, \src8, \src9, \src10, \src11, \src12, \src13, \src14, \src15
        subs            x11, x11, #1
        st1             {v8.8h-v11.8h}, [x10], x9
.endm

function ff_hevc_put_hevc_qpel_v64_8_neon, export=1
        sub             sp, sp, #32
        st1             {v8.8b-v11.8b}, [sp]
        load_qpel_filterb x5, x4
        sub             x1, x1, x2, lsl #1
        sub             x1, x1, x2
        mov             x9, #(HEVC_MAX_PB_SIZE * 2)
0:      mov             x8, x1          // src
        ld1             {v16.16b, v17.16b}, [x8], x2
        mov             w11, w3         // height
        ld1             {v18.16b, v19.16b}, [x8], x2
        mov             x10, x0         // dst
        ld1             {v20.16b, v21.16b}, [x8], x2
        ld1             {v22.16b, v23.16b}, [x8], x2
        ld1             {v24.16b, v25.16b}, [x8], x2
        ld1             {v26.16b, v27.16b}, [x8], x2
        ld1             {v28.16b, v29.16b}, [x8], x2
1:      calc_all2 qpel_v64_step
2:      add             x0, x0, #64
        add             x1, x1, #32
        subs            w6, w6, #32
        b.hi            0b
        ld1             {v8.8b-v11.8b}, [sp], #32
        ret
endfunc

/* ff_hevc_put_hevc_qpel_vx require filter parameters be
 * [-, +, -, +, +, -, +, -],
 * vvc doesn't meet the requirement.
 */
.macro vvc_qpel_v4_step tmp, src0, src1, src2, src3, src4, src5, src6, src7
        ld1             {\tmp\().s}[0], [x1], x2
        uxtl            \tmp\().8h, \tmp\().8b
        calc_qpelh      v24, \src0, \src1, \src2, \src3, \src4, \src5, \src6, \src7, sqxtn
        subs            w3, w3, #1
        st1             {v24.4h}, [x0], x9
.endm

function ff_vvc_put_qpel_v4_8_neon, export=1
        vvc_load_qpel_filterh x5
        sub             x1, x1, x2, lsl #1
        mov             x9, #(VVC_MAX_PB_SIZE * 2)
        sub             x1, x1, x2
        ldr             s16, [x1]
        ldr             s17, [x1, x2]
        add             x1, x1, x2, lsl #1
        ldr             s18, [x1]
        ldr             s19, [x1, x2]
        uxtl            v16.8h, v16.8b
        uxtl            v17.8h, v17.8b
        add             x1, x1, x2, lsl #1
        ldr             s20, [x1]
        ldr             s21, [x1, x2]
        uxtl            v18.8h, v18.8b
        uxtl            v19.8h, v19.8b
        add             x1, x1, x2, lsl #1
        ldr             s22, [x1]
        add             x1, x1, x2
        uxtl            v20.8h, v20.8b
        uxtl            v21.8h, v21.8b
        uxtl            v22.8h, v22.8b
1:
        calc_all vvc_qpel_v4_step
2:
        ret
endfunc

.macro vvc_qpel_v8_step tmp, src0, src1, src2, src3, src4, src5, src6, src7
        ld1             {\tmp\().8b}, [x8], x2
        uxtl            \tmp\().8h, \tmp\().8b
        calc_qpelh      v24, \src0, \src1, \src2, \src3, \src4, \src5, \src6, \src7, sqxtn
        calc_qpelh2     v24, v25, \src0, \src1, \src2, \src3, \src4, \src5, \src6, \src7, sqxtn2
        subs            w11, w11, #1
        st1             {v24.8h}, [x10], x9
.endm

function ff_vvc_put_qpel_v8_8_neon, export=1
        vvc_load_qpel_filterh x5
        sub             x1, x1, x2, lsl #1
        sub             x1, x1, x2
        mov             x9, #(VVC_MAX_PB_SIZE * 2)
0:
        mov             x8, x1
        ldr             d16, [x8]
        ldr             d17, [x8, x2]
        mov             x10, x0
        mov             w11, w3
        add             x8, x8, x2, lsl #1
        ldr             d18, [x8]
        ldr             d19, [x8, x2]
        uxtl            v16.8h, v16.8b
        uxtl            v17.8h, v17.8b
        add             x8, x8, x2, lsl #1
        ldr             d20, [x8]
        ldr             d21, [x8, x2]
        uxtl            v18.8h, v18.8b
        uxtl            v19.8h, v19.8b
        add             x8, x8, x2, lsl #1
        ldr             d22, [x8]
        add             x8, x8, x2
        uxtl            v20.8h, v20.8b
        uxtl            v21.8h, v21.8b
        uxtl            v22.8h, v22.8b
1:
        calc_all vvc_qpel_v8_step
2:
        subs            w6, w6, #8
        add             x0, x0, #16
        add             x1, x1, #8
        b.ne            0b
        ret
endfunc

.macro qpel_bi_v4_step tmp, src0, src1, src2, src3, src4, src5, src6, src7
        ld1             {\tmp\().s}[0], [x2], x3
        calc_qpelb      v24, \src0, \src1, \src2, \src3, \src4, \src5, \src6, \src7
        ld1             {v25.4h}, [x4], x12 // src2
        sqadd           v24.8h, v24.8h, v25.8h
        sqrshrun        v25.8b, v24.8h, #7
        subs            w5, w5, #1
        st1             {v25.s}[0], [x0], x1
.endm

function ff_hevc_put_hevc_qpel_bi_v4_8_neon, export=1
        load_qpel_filterb x7, x6
        sub             x2, x2, x3, lsl #1
        sub             x2, x2, x3
        mov             x12, #(HEVC_MAX_PB_SIZE * 2)
        ld1             {v16.s}[0], [x2], x3
        ld1             {v17.s}[0], [x2], x3
        ld1             {v18.s}[0], [x2], x3
        ld1             {v19.s}[0], [x2], x3
        ld1             {v20.s}[0], [x2], x3
        ld1             {v21.s}[0], [x2], x3
        ld1             {v22.s}[0], [x2], x3
1:      calc_all qpel_bi_v4_step
2:      ret
endfunc

.macro qpel_bi_v6_step tmp, src0, src1, src2, src3, src4, src5, src6, src7
        ld1             {\tmp\().8b}, [x2], x3
        calc_qpelb      v24, \src0, \src1, \src2, \src3, \src4, \src5, \src6, \src7
        ld1             {v25.8h}, [x4], x12 // src2
        sqadd           v24.8h, v24.8h, v25.8h
        sqrshrun        v25.8b, v24.8h, #7
        st1             {v25.s}[0], [x0], #4
        subs            w5, w5, #1
        st1             {v25.h}[2], [x0], x1
.endm

function ff_hevc_put_hevc_qpel_bi_v6_8_neon, export=1
        load_qpel_filterb x7, x6
        sub             x2, x2, x3, lsl #1
        sub             x2, x2, x3
        ld1             {v16.8b}, [x2], x3
        sub             x1, x1, #4
        ld1             {v17.8b}, [x2], x3
        mov             x12, #(HEVC_MAX_PB_SIZE * 2)
        ld1             {v18.8b}, [x2], x3
        ld1             {v19.8b}, [x2], x3
        ld1             {v20.8b}, [x2], x3
        ld1             {v21.8b}, [x2], x3
        ld1             {v22.8b}, [x2], x3
1:      calc_all qpel_bi_v6_step
2:      ret
endfunc

 .macro qpel_bi_v8_step tmp, src0, src1, src2, src3, src4, src5, src6, src7
        ld1             {\tmp\().8b}, [x2], x3
        calc_qpelb      v24, \src0, \src1, \src2, \src3, \src4, \src5, \src6, \src7
        ld1             {v25.8h}, [x4], x12   // src2
        sqadd           v24.8h, v24.8h, v25.8h
        sqrshrun        v25.8b, v24.8h, #7
        subs            w5, w5, #1
        st1             {v25.8b}, [x0], x1
.endm

function ff_hevc_put_hevc_qpel_bi_v8_8_neon, export=1
        load_qpel_filterb x7, x6
        sub             x2, x2, x3, lsl #1
        sub             x2, x2, x3
        mov             x12, #(HEVC_MAX_PB_SIZE * 2)
        ld1             {v16.8b}, [x2], x3
        ld1             {v17.8b}, [x2], x3
        ld1             {v18.8b}, [x2], x3
        ld1             {v19.8b}, [x2], x3
        ld1             {v20.8b}, [x2], x3
        ld1             {v21.8b}, [x2], x3
        ld1             {v22.8b}, [x2], x3
1:      calc_all qpel_bi_v8_step
2:      ret
endfunc

.macro qpel_bi_v12_step tmp, src0, src1, src2, src3, src4, src5, src6, src7
        ld1             {\tmp\().16b}, [x2], x3
        calc_qpelb      v24, \src0, \src1, \src2, \src3, \src4, \src5, \src6, \src7
        calc_qpelb2     v25, \src0, \src1, \src2, \src3, \src4, \src5, \src6, \src7
        ld1             {v26.8h, v27.8h}, [x4], x12   // src2
        sqadd           v24.8h, v24.8h, v26.8h
        sqadd           v25.8h, v25.8h, v27.8h
        sqrshrun        v26.8b, v24.8h, #7
        sqrshrun2       v26.16b, v25.8h, #7
        st1             {v26.8b}, [x0], #8
        subs            w5, w5, #1
        st1             {v26.s}[2], [x0], x1
.endm

function ff_hevc_put_hevc_qpel_bi_v12_8_neon, export=1
        load_qpel_filterb x7, x6
        sub             x2, x2, x3, lsl #1
        sub             x2, x2, x3
        sub             x1, x1, #8
        ld1             {v16.16b}, [x2], x3
        mov             x12, #(HEVC_MAX_PB_SIZE * 2)
        ld1             {v17.16b}, [x2], x3
        ld1             {v18.16b}, [x2], x3
        ld1             {v19.16b}, [x2], x3
        ld1             {v20.16b}, [x2], x3
        ld1             {v21.16b}, [x2], x3
        ld1             {v22.16b}, [x2], x3
1:      calc_all qpel_bi_v12_step
2:      ret
endfunc

.macro qpel_bi_v16_step tmp, src0, src1, src2, src3, src4, src5, src6, src7
        ld1             {\tmp\().16b}, [x2], x3
        calc_qpelb      v24, \src0, \src1, \src2, \src3, \src4, \src5, \src6, \src7
        calc_qpelb2     v25, \src0, \src1, \src2, \src3, \src4, \src5, \src6, \src7
        ld1             {v26.8h, v27.8h}, [x4], x12   // src2
        sqadd           v24.8h, v24.8h, v26.8h
        sqadd           v25.8h, v25.8h, v27.8h
        sqrshrun        v26.8b, v24.8h, #7
        subs            w5, w5, #1
        sqrshrun2       v26.16b, v25.8h, #7
        st1             {v26.16b}, [x0], x1
.endm

function ff_hevc_put_hevc_qpel_bi_v16_8_neon, export=1
        load_qpel_filterb x7, x6
        sub             x2, x2, x3, lsl #1
        sub             x2, x2, x3
        mov             x12, #(HEVC_MAX_PB_SIZE * 2)
        ld1             {v16.16b}, [x2], x3
        ld1             {v17.16b}, [x2], x3
        ld1             {v18.16b}, [x2], x3
        ld1             {v19.16b}, [x2], x3
        ld1             {v20.16b}, [x2], x3
        ld1             {v21.16b}, [x2], x3
        ld1             {v22.16b}, [x2], x3
1:      calc_all qpel_bi_v16_step
2:      ret
endfunc

function ff_hevc_put_hevc_qpel_bi_v24_8_neon, export=1
        AARCH64_SIGN_LINK_REGISTER
        stp             x4, x5, [sp, #-64]!
        stp             x2, x3, [sp, #16]
        stp             x0, x1, [sp, #32]
        stp             x7, x30, [sp, #48]
        bl              X(ff_hevc_put_hevc_qpel_bi_v16_8_neon)
        ldp             x2, x3, [sp, #16]
        ldp             x0, x1, [sp, #32]
        ldr             x7, [sp, #48]
        ldp             x4, x5, [sp], #48
        add             x0, x0, #16
        add             x2, x2, #16
        add             x4, x4, #32
        bl              X(ff_hevc_put_hevc_qpel_bi_v8_8_neon)
        ldr             x30, [sp, #8]
        add             sp, sp, #16
        AARCH64_VALIDATE_LINK_REGISTER
        ret
endfunc

.macro qpel_bi_v32_step tmp0, tmp1, src0, src1, src2, src3, src4, src5, src6, src7, src8, src9, src10, src11, src12, src13, src14, src15
        ld1             {\tmp0\().8h, \tmp1\().8h}, [x8], x3
        calc_qpelb      v8,  \src0,  \src1, \src2,  \src3,  \src4,  \src5,  \src6,  \src7
        calc_qpelb2     v9,  \src0, \src1,  \src2,  \src3,  \src4,  \src5,  \src6,  \src7
        calc_qpelb      v10, \src8, \src9, \src10, \src11, \src12, \src13, \src14, \src15
        calc_qpelb2     v11, \src8, \src9, \src10, \src11, \src12, \src13, \src14, \src15
        ld1             {v12.8h, v13.8h, v14.8h, v15.8h}, [x9], x12   // src2
        sqadd           v8.8h, v8.8h, v12.8h
        sqadd           v9.8h, v9.8h, v13.8h
        sqadd           v10.8h, v10.8h, v14.8h
        sqadd           v11.8h, v11.8h, v15.8h
        sqrshrun        v12.8b, v8.8h, #7
        sqrshrun2       v12.16b, v9.8h, #7
        sqrshrun        v13.8b, v10.8h, #7
        sqrshrun2       v13.16b, v11.8h, #7
        subs            x11, x11, #1
        st1             {v12.16b, v13.16b}, [x10], x1
.endm

function ff_hevc_put_hevc_qpel_bi_v32_8_neon, export=1
        stp             d8, d9, [sp, #-64]!
        stp             d10, d11, [sp, #16]
        stp             d12, d13, [sp, #32]
        stp             d14, d15, [sp, #48]
        sub             x2, x2, x3, lsl #1
        sub             x2, x2, x3
        load_qpel_filterb x7, x6
        ldr             w6, [sp, #64]
        mov             x12, #(HEVC_MAX_PB_SIZE * 2)
0:      mov             x8, x2          // src
        ld1             {v16.16b, v17.16b}, [x8], x3
        mov             w11, w5         // height
        ld1             {v18.16b, v19.16b}, [x8], x3
        mov             x10, x0         // dst
        ld1             {v20.16b, v21.16b}, [x8], x3
        mov             x9, x4          // src2
        ld1             {v22.16b, v23.16b}, [x8], x3
        ld1             {v24.16b, v25.16b}, [x8], x3
        ld1             {v26.16b, v27.16b}, [x8], x3
        ld1             {v28.16b, v29.16b}, [x8], x3
1:      calc_all2 qpel_bi_v32_step
2:      add             x0, x0, #32 // dst
        add             x2, x2, #32 // src
        add             x4, x4, #64 // src2
        subs            w6, w6, #32
        b.ne            0b
        ldp             d10, d11, [sp, #16]
        ldp             d12, d13, [sp, #32]
        ldp             d14, d15, [sp, #48]
        ldp             d8, d9, [sp], #64
        ret
endfunc

function ff_hevc_put_hevc_qpel_bi_v48_8_neon, export=1
        AARCH64_SIGN_LINK_REGISTER
        mov             x8, #32
        str             x8, [sp, #-80]!
        stp             x4, x5, [sp, #16]
        stp             x2, x3, [sp, #32]
        stp             x0, x1, [sp, #48]
        stp             x7, x30, [sp, #64]
        bl              X(ff_hevc_put_hevc_qpel_bi_v32_8_neon)
        ldp             x4, x5, [sp, #16]
        ldp             x2, x3, [sp, #32]
        ldp             x0, x1, [sp, #48]
        ldr             x7, [sp, #64]
        add             sp, sp, #64
        add             x0, x0, #32
        add             x2, x2, #32
        add             x4, x4, #64
        bl              X(ff_hevc_put_hevc_qpel_bi_v16_8_neon)
        ldr             x30, [sp, #8]
        add             sp, sp, #16
        AARCH64_VALIDATE_LINK_REGISTER
        ret
endfunc

function ff_hevc_put_hevc_qpel_bi_v64_8_neon, export=1
        b               X(ff_hevc_put_hevc_qpel_bi_v32_8_neon)
endfunc

function ff_vvc_put_pel_uni_pixels4_8_neon, export=1
        b               X(ff_hevc_put_hevc_pel_uni_pixels4_8_neon)
endfunc

function ff_hevc_put_hevc_pel_uni_pixels4_8_neon, export=1
1:
        ldr             s0, [x2]
        ldr             s1, [x2, x3]
        subs            w4, w4, #2
        add             x2, x2, x3, lsl #1
        str             s0, [x0]
        str             s1, [x0, x1]
        add             x0, x0, x1, lsl #1
        b.hi            1b
        ret
endfunc

function ff_hevc_put_hevc_pel_uni_pixels6_8_neon, export=1
        sub             x1, x1, #4
1:
        ldr             d0, [x2]
        ldr             d1, [x2, x3]
        subs            w4, w4, #2
        add             x2, x2, x3, lsl #1
        str             s0, [x0], #4
        st1             {v0.h}[2], [x0], x1
        str             s1, [x0], #4
        st1             {v1.h}[2], [x0], x1
        b.hi            1b
        ret
endfunc

function ff_vvc_put_pel_uni_pixels8_8_neon, export=1
        b               X(ff_hevc_put_hevc_pel_uni_pixels8_8_neon)
endfunc

function ff_hevc_put_hevc_pel_uni_pixels8_8_neon, export=1
1:
        ldr             d0, [x2]
        ldr             d1, [x2, x3]
        subs            w4, w4, #2
        add             x2, x2, x3, lsl #1
        str             d0, [x0]
        str             d1, [x0, x1]
        add             x0, x0, x1, lsl #1
        b.hi            1b
        ret
endfunc

function ff_hevc_put_hevc_pel_uni_pixels12_8_neon, export=1
        sub             x1, x1, #8
1:
        ldr             q0, [x2]
        ldr             q1, [x2, x3]
        subs            w4, w4, #2
        add             x2, x2, x3, lsl #1
        str             d0, [x0], #8
        st1             {v0.s}[2], [x0], x1
        str             d1, [x0], #8
        st1             {v1.s}[2], [x0], x1
        b.hi            1b
        ret
endfunc

function ff_vvc_put_pel_uni_pixels16_8_neon, export=1
        b               X(ff_hevc_put_hevc_pel_uni_pixels16_8_neon)
endfunc

function ff_hevc_put_hevc_pel_uni_pixels16_8_neon, export=1
1:
        ldr             q0, [x2]
        ldr             q1, [x2, x3]
        subs            w4, w4, #2
        add             x2, x2, x3, lsl #1
        str             q0, [x0]
        str             q1, [x0, x1]
        add             x0, x0, x1, lsl #1
        b.hi            1b
        ret
endfunc

function ff_hevc_put_hevc_pel_uni_pixels24_8_neon, export=1
1:
        ld1             {v0.8b, v1.8b, v2.8b}, [x2], x3
        subs            w4, w4, #1
        st1             {v0.8b, v1.8b, v2.8b}, [x0], x1
        b.hi            1b
        ret
endfunc

function ff_vvc_put_pel_uni_pixels32_8_neon, export=1
        b               X(ff_hevc_put_hevc_pel_uni_pixels32_8_neon)
endfunc

function ff_hevc_put_hevc_pel_uni_pixels32_8_neon, export=1
1:
        ld1             {v0.16b, v1.16b}, [x2], x3
        subs            w4, w4, #1
        st1             {v0.16b, v1.16b}, [x0], x1
        b.hi            1b
        ret
endfunc

function ff_hevc_put_hevc_pel_uni_pixels48_8_neon, export=1
1:
        ld1             {v0.16b, v1.16b, v2.16b}, [x2], x3
        subs            w4, w4, #1
        st1             {v0.16b, v1.16b, v2.16b}, [x0], x1
        b.hi            1b
        ret
endfunc

function ff_vvc_put_pel_uni_pixels64_8_neon, export=1
        b               X(ff_hevc_put_hevc_pel_uni_pixels64_8_neon)
endfunc

function ff_hevc_put_hevc_pel_uni_pixels64_8_neon, export=1
1:
        ld1             {v0.16b, v1.16b, v2.16b, v3.16b}, [x2], x3
        subs            w4, w4, #1
        st1             {v0.16b, v1.16b, v2.16b, v3.16b}, [x0], x1
        b.hi            1b
        ret
endfunc

function ff_vvc_put_pel_uni_pixels128_8_neon, export=1
        sub             x1, x1, #64
        sub             x3, x3, #64
1:
        ld1             {v0.16b, v1.16b, v2.16b, v3.16b}, [x2], #64
        subs            w4, w4, #1
        ld1             {v4.16b, v5.16b, v6.16b, v7.16b}, [x2], x3
        st1             {v0.16b, v1.16b, v2.16b, v3.16b}, [x0], #64
        st1             {v4.16b, v5.16b, v6.16b, v7.16b}, [x0], x1
        b.ne            1b
        ret
endfunc

.macro qpel_uni_v4_step tmp, src0, src1, src2, src3, src4, src5, src6, src7
        ld1             {\tmp\().s}[0], [x2], x3
        calc_qpelb      v24, \src0, \src1, \src2, \src3, \src4, \src5, \src6, \src7
        sqrshrun        v24.8b, v24.8h, #6
        subs            w4, w4, #1
        st1             {v24.s}[0], [x0], x1
.endm

function ff_hevc_put_hevc_qpel_uni_v4_8_neon, export=1
        load_qpel_filterb x6, x5
        sub             x2, x2, x3, lsl #1
        sub             x2, x2, x3
        ldr             s16, [x2]
        ldr             s17, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             s18, [x2]
        ldr             s19, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             s20, [x2]
        ldr             s21, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             s22, [x2]
        add             x2, x2, x3
1:      calc_all qpel_uni_v4_step
2:      ret
endfunc

.macro qpel_uni_v6_step tmp, src0, src1, src2, src3, src4, src5, src6, src7
        ld1             {\tmp\().8b}, [x2], x3
        calc_qpelb      v24, \src0, \src1, \src2, \src3, \src4, \src5, \src6, \src7
        sqrshrun        v24.8b, v24.8h, #6
        st1             {v24.s}[0], [x0], #4
        subs            w4, w4, #1
        st1             {v24.h}[2], [x0], x1
.endm

function ff_hevc_put_hevc_qpel_uni_v6_8_neon, export=1
        load_qpel_filterb x6, x5
        sub             x2, x2, x3, lsl #1
        sub             x1, x1, #4
        sub             x2, x2, x3
        ldr             d16, [x2]
        ldr             d17, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             d18, [x2]
        ldr             d19, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             d20, [x2]
        ldr             d21, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             d22, [x2]
        add             x2, x2, x3
1:      calc_all qpel_uni_v6_step
2:      ret
endfunc

.macro qpel_uni_v8_step tmp, src0, src1, src2, src3, src4, src5, src6, src7
        ld1             {\tmp\().8b}, [x2], x3
        calc_qpelb      v24, \src0, \src1, \src2, \src3, \src4, \src5, \src6, \src7
        sqrshrun        v24.8b, v24.8h, #6
        subs            w4, w4, #1
        st1             {v24.8b}, [x0], x1
.endm

function ff_hevc_put_hevc_qpel_uni_v8_8_neon, export=1
        load_qpel_filterb x6, x5
        sub             x2, x2, x3, lsl #1
        sub             x2, x2, x3
        ldr             d16, [x2]
        ldr             d17, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             d18, [x2]
        ldr             d19, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             d20, [x2]
        ldr             d21, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             d22, [x2]
        add             x2, x2, x3
1:      calc_all qpel_uni_v8_step
2:      ret
endfunc

.macro qpel_uni_v12_step tmp, src0, src1, src2, src3, src4, src5, src6, src7
        ld1             {\tmp\().16b}, [x8], x3
        calc_qpelb      v24, \src0, \src1, \src2, \src3, \src4, \src5, \src6, \src7
        calc_qpelb2     v25, \src0, \src1, \src2, \src3, \src4, \src5, \src6, \src7
        sqrshrun        v24.8b, v24.8h, #6
        sqrshrun2       v24.16b, v25.8h, #6
        st1             {v24.8b}, [x10], #8
        subs            x11, x11, #1
        st1             {v24.s}[2], [x10], x1
.endm

function ff_hevc_put_hevc_qpel_uni_v12_8_neon, export=1
        load_qpel_filterb x6, x5
        sub             x2, x2, x3, lsl #1
        sub             x1, x1, #8
        sub             x2, x2, x3
0:      mov             x8, x2          // src
        mov             w11, w4         // height
        mov             x10, x0         // dst
        ldr             q16, [x8]
        ldr             q17, [x8, x3]
        add             x8, x8, x3, lsl #1
        ldr             q18, [x8]
        ldr             q19, [x8, x3]
        add             x8, x8, x3, lsl #1
        ldr             q20, [x8]
        ldr             q21, [x8, x3]
        add             x8, x8, x3, lsl #1
        ldr             q22, [x8]
        add             x8, x8, x3
1:      calc_all qpel_uni_v12_step
2:      add             x0, x0, #12
        add             x2, x2, #12
        subs            w7, w7, #12
        b.ne            0b
        ret
endfunc

.macro qpel_uni_v16_step tmp, src0, src1, src2, src3, src4, src5, src6, src7
        ld1             {\tmp\().16b}, [x8], x3
        calc_qpelb      v24, \src0, \src1, \src2, \src3, \src4, \src5, \src6, \src7
        calc_qpelb2     v25, \src0, \src1, \src2, \src3, \src4, \src5, \src6, \src7
        sqrshrun        v24.8b, v24.8h, #6
        sqrshrun2       v24.16b, v25.8h, #6
        subs            x11, x11, #1
        st1             {v24.16b}, [x10], x1
.endm

function ff_hevc_put_hevc_qpel_uni_v16_8_neon, export=1
        load_qpel_filterb x6, x5
        sub             x2, x2, x3, lsl #1
        sub             x2, x2, x3
0:      mov             x8, x2          // src
        mov             w11, w4         // height
        mov             x10, x0         // dst
        ldr             q16, [x8]
        ldr             q17, [x8, x3]
        add             x8, x8, x3, lsl #1
        ldr             q18, [x8]
        ldr             q19, [x8, x3]
        add             x8, x8, x3, lsl #1
        ldr             q20, [x8]
        ldr             q21, [x8, x3]
        add             x8, x8, x3, lsl #1
        ldr             q22, [x8]
        add             x8, x8, x3
1:      calc_all qpel_uni_v16_step
2:      add             x0, x0, #16
        add             x2, x2, #16
        subs            w7, w7, #16
        b.ne            0b
        ret
endfunc

function ff_hevc_put_hevc_qpel_uni_v24_8_neon, export=1
        b               X(ff_hevc_put_hevc_qpel_uni_v12_8_neon)
endfunc

function ff_hevc_put_hevc_qpel_uni_v32_8_neon, export=1
        b               X(ff_hevc_put_hevc_qpel_uni_v16_8_neon)
endfunc

function ff_hevc_put_hevc_qpel_uni_v48_8_neon, export=1
        b               X(ff_hevc_put_hevc_qpel_uni_v16_8_neon)
endfunc

function ff_hevc_put_hevc_qpel_uni_v64_8_neon, export=1
        b               X(ff_hevc_put_hevc_qpel_uni_v16_8_neon)
endfunc

function ff_vvc_put_pel_uni_w_pixels4_8_neon, export=1
        b               X(ff_hevc_put_hevc_pel_uni_w_pixels4_8_neon)
endfunc

function ff_hevc_put_hevc_pel_uni_w_pixels4_8_neon, export=1
        mov             w10, #-6
        sub             w10, w10, w5
        dup             v30.8h, w6
        dup             v31.4s, w10
        dup             v29.4s, w7
1:
        ldr             s0, [x2]
        ldr             s1, [x2, x3]
        add             x2, x2, x3, lsl #1
        ushll           v0.8h, v0.8b, #6
        ushll           v1.8h, v1.8b, #6
        smull           v0.4s, v0.4h, v30.4h
        smull           v1.4s, v1.4h, v30.4h
        sqrshl          v0.4s, v0.4s, v31.4s
        sqrshl          v1.4s, v1.4s, v31.4s
        sqadd           v0.4s, v0.4s, v29.4s
        sqadd           v1.4s, v1.4s, v29.4s
        sqxtn           v0.4h, v0.4s
        sqxtn           v1.4h, v1.4s
        sqxtun          v0.8b, v0.8h
        sqxtun          v1.8b, v1.8h
        str             s0, [x0]
        str             s1, [x0, x1]
        add             x0, x0, x1, lsl #1
        subs            w4, w4, #2
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_pel_uni_w_pixels6_8_neon, export=1
        mov             w10, #-6
        sub             w10, w10, w5
        dup             v30.8h, w6
        dup             v31.4s, w10
        dup             v29.4s, w7
        sub             x1, x1, #4
1:
        ldr             d0, [x2]
        ldr             d1, [x2, x3]
        add             x2, x2, x3, lsl #1
        ushll           v0.8h, v0.8b, #6
        ushll           v1.8h, v1.8b, #6
        smull           v4.4s, v0.4h, v30.4h
        smull2          v5.4s, v0.8h, v30.8h
        smull           v6.4s, v1.4h, v30.4h
        smull2          v7.4s, v1.8h, v30.8h
        sqrshl          v4.4s, v4.4s, v31.4s
        sqrshl          v5.4s, v5.4s, v31.4s
        sqrshl          v6.4s, v6.4s, v31.4s
        sqrshl          v7.4s, v7.4s, v31.4s
        sqadd           v4.4s, v4.4s, v29.4s
        sqadd           v5.4s, v5.4s, v29.4s
        sqadd           v6.4s, v6.4s, v29.4s
        sqadd           v7.4s, v7.4s, v29.4s
        sqxtn           v0.4h, v4.4s
        sqxtn2          v0.8h, v5.4s
        sqxtn           v1.4h, v6.4s
        sqxtn2          v1.8h, v7.4s
        sqxtun          v0.8b, v0.8h
        sqxtun          v1.8b, v1.8h
        str             s0, [x0], #4
        st1             {v0.h}[2], [x0], x1
        str             s1, [x0], #4
        st1             {v1.h}[2], [x0], x1
        subs            w4, w4, #2
        b.ne            1b
        ret
endfunc

function ff_vvc_put_pel_uni_w_pixels8_8_neon, export=1
        b               X(ff_hevc_put_hevc_pel_uni_w_pixels8_8_neon)
endfunc

function ff_hevc_put_hevc_pel_uni_w_pixels8_8_neon, export=1
        mov             w10, #-6
        sub             w10, w10, w5
        dup             v30.8h, w6
        dup             v31.4s, w10
        dup             v29.4s, w7
1:
        ldr             d0, [x2]
        ldr             d1, [x2, x3]
        add             x2, x2, x3, lsl #1
        ushll           v0.8h, v0.8b, #6
        ushll           v1.8h, v1.8b, #6
        smull           v4.4s, v0.4h, v30.4h
        smull2          v5.4s, v0.8h, v30.8h
        smull           v6.4s, v1.4h, v30.4h
        smull2          v7.4s, v1.8h, v30.8h
        sqrshl          v4.4s, v4.4s, v31.4s
        sqrshl          v5.4s, v5.4s, v31.4s
        sqrshl          v6.4s, v6.4s, v31.4s
        sqrshl          v7.4s, v7.4s, v31.4s
        sqadd           v4.4s, v4.4s, v29.4s
        sqadd           v5.4s, v5.4s, v29.4s
        sqadd           v6.4s, v6.4s, v29.4s
        sqadd           v7.4s, v7.4s, v29.4s
        sqxtn           v0.4h, v4.4s
        sqxtn2          v0.8h, v5.4s
        sqxtn           v1.4h, v6.4s
        sqxtn2          v1.8h, v7.4s
        sqxtun          v0.8b, v0.8h
        sqxtun          v1.8b, v1.8h
        str             d0, [x0]
        str             d1, [x0, x1]
        add             x0, x0, x1, lsl #1
        subs            w4, w4, #2
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_pel_uni_w_pixels12_8_neon, export=1
        mov             w10, #-6
        sub             w10, w10, w5
        dup             v30.8h, w6
        dup             v31.4s, w10
        dup             v29.4s, w7
        sub             x1, x1, #8
1:
        ldr             q0, [x2]
        ldr             q1, [x2, x3]
        add             x2, x2, x3, lsl #1
        ushll           v4.8h, v0.8b, #6
        ushll2          v5.8h, v0.16b, #6
        ushll           v6.8h, v1.8b, #6
        ushll2          v7.8h, v1.16b, #6
        smull           v16.4s, v4.4h, v30.4h
        smull2          v17.4s, v4.8h, v30.8h
        smull           v18.4s, v5.4h, v30.4h
        smull2          v19.4s, v5.8h, v30.8h
        smull           v20.4s, v6.4h, v30.4h
        smull2          v21.4s, v6.8h, v30.8h
        smull           v22.4s, v7.4h, v30.4h
        smull2          v23.4s, v7.8h, v30.8h

        sqrshl          v16.4s, v16.4s, v31.4s
        sqrshl          v17.4s, v17.4s, v31.4s
        sqrshl          v18.4s, v18.4s, v31.4s
        sqrshl          v19.4s, v19.4s, v31.4s
        sqrshl          v20.4s, v20.4s, v31.4s
        sqrshl          v21.4s, v21.4s, v31.4s
        sqrshl          v22.4s, v22.4s, v31.4s
        sqrshl          v23.4s, v23.4s, v31.4s
        sqadd           v16.4s, v16.4s, v29.4s
        sqadd           v17.4s, v17.4s, v29.4s
        sqadd           v18.4s, v18.4s, v29.4s
        sqadd           v19.4s, v19.4s, v29.4s
        sqadd           v20.4s, v20.4s, v29.4s
        sqadd           v21.4s, v21.4s, v29.4s
        sqadd           v22.4s, v22.4s, v29.4s
        sqadd           v23.4s, v23.4s, v29.4s
        sqxtn           v0.4h, v16.4s
        sqxtn2          v0.8h, v17.4s
        sqxtn           v1.4h, v18.4s
        sqxtn2          v1.8h, v19.4s
        sqxtn           v2.4h, v20.4s
        sqxtn2          v2.8h, v21.4s
        sqxtn           v3.4h, v22.4s
        sqxtn2          v3.8h, v23.4s
        sqxtun          v0.8b, v0.8h
        sqxtun2         v0.16b, v1.8h
        sqxtun          v2.8b, v2.8h
        sqxtun2         v2.16b, v3.8h
        str             d0, [x0], #8
        st1             {v0.s}[2], [x0], x1
        str             d2, [x0], #8
        st1             {v2.s}[2], [x0], x1
        subs            w4, w4, #2
        b.ne            1b
        ret
endfunc

.macro PEL_UNI_W_PIXEL_CALC     s0, t0, t1, d0, d1, d2, d3
        ushll           \t0\().8h, \s0\().8b, #6
        ushll2          \t1\().8h, \s0\().16b, #6
        smull           \d0\().4s, \t0\().4h, v30.4h
        smull2          \d1\().4s, \t0\().8h, v30.8h
        smull           \d2\().4s, \t1\().4h, v30.4h
        smull2          \d3\().4s, \t1\().8h, v30.8h
        sqrshl          \d0\().4s, \d0\().4s, v31.4s
        sqrshl          \d1\().4s, \d1\().4s, v31.4s
        sqrshl          \d2\().4s, \d2\().4s, v31.4s
        sqrshl          \d3\().4s, \d3\().4s, v31.4s
        sqadd           \d0\().4s, \d0\().4s, v29.4s
        sqadd           \d1\().4s, \d1\().4s, v29.4s
        sqadd           \d2\().4s, \d2\().4s, v29.4s
        sqadd           \d3\().4s, \d3\().4s, v29.4s
        sqxtn           \t0\().4h, \d0\().4s
        sqxtn2          \t0\().8h, \d1\().4s
        sqxtn           \t1\().4h, \d2\().4s
        sqxtn2          \t1\().8h, \d3\().4s
        sqxtun          \s0\().8b,  \t0\().8h
        sqxtun2         \s0\().16b, \t1\().8h
.endm


function ff_hevc_put_hevc_pel_uni_w_pixels16_8_neon, export=1
        mov             w10, #-6
        sub             w10, w10, w5
        dup             v30.8h, w6
        dup             v31.4s, w10
        dup             v29.4s, w7
1:
        ldr             q0, [x2]
        ldr             q1, [x2, x3]
        add             x2, x2, x3, lsl #1
        PEL_UNI_W_PIXEL_CALC v0, v4, v5, v16, v17, v18, v19
        PEL_UNI_W_PIXEL_CALC v1, v6, v7, v20, v21, v22, v23
        str             q0, [x0]
        str             q1, [x0, x1]
        add             x0, x0, x1, lsl #1
        subs            w4, w4, #2
        b.ne            1b
        ret
endfunc

function ff_vvc_put_pel_uni_w_pixels16_8_neon, export=1
        b               X(ff_hevc_put_hevc_pel_uni_w_pixels16_8_neon)
endfunc

function ff_hevc_put_hevc_pel_uni_w_pixels24_8_neon, export=1
        mov             w10, #-6
        sub             w10, w10, w5
        dup             v30.8h, w6
        dup             v31.4s, w10
        dup             v29.4s, w7
1:
        ld1             {v0.16b, v1.16b}, [x2], x3
        ushll           v4.8h, v0.8b, #6
        ushll2          v5.8h, v0.16b, #6
        ushll           v6.8h, v1.8b, #6
        smull           v16.4s, v4.4h, v30.4h
        smull2          v17.4s, v4.8h, v30.8h
        smull           v18.4s, v5.4h, v30.4h
        smull2          v19.4s, v5.8h, v30.8h
        smull           v20.4s, v6.4h, v30.4h
        smull2          v21.4s, v6.8h, v30.8h
        sqrshl          v16.4s, v16.4s, v31.4s
        sqrshl          v17.4s, v17.4s, v31.4s
        sqrshl          v18.4s, v18.4s, v31.4s
        sqrshl          v19.4s, v19.4s, v31.4s
        sqrshl          v20.4s, v20.4s, v31.4s
        sqrshl          v21.4s, v21.4s, v31.4s
        sqadd           v16.4s, v16.4s, v29.4s
        sqadd           v17.4s, v17.4s, v29.4s
        sqadd           v18.4s, v18.4s, v29.4s
        sqadd           v19.4s, v19.4s, v29.4s
        sqadd           v20.4s, v20.4s, v29.4s
        sqadd           v21.4s, v21.4s, v29.4s
        sqxtn           v0.4h, v16.4s
        sqxtn2          v0.8h, v17.4s
        sqxtn           v1.4h, v18.4s
        sqxtn2          v1.8h, v19.4s
        sqxtn           v2.4h, v20.4s
        sqxtn2          v2.8h, v21.4s
        sqxtun          v0.8b, v0.8h
        sqxtun          v1.8b, v1.8h
        sqxtun          v2.8b, v2.8h
        st1             {v0.8b, v1.8b, v2.8b}, [x0], x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_pel_uni_w_pixels32_8_neon, export=1
        mov             w10, #-6
        sub             w10, w10, w5
        dup             v30.8h, w6
        dup             v31.4s, w10
        dup             v29.4s, w7
1:
        ld1             {v0.16b, v1.16b}, [x2], x3
        PEL_UNI_W_PIXEL_CALC v0, v4, v5, v16, v17, v18, v19
        PEL_UNI_W_PIXEL_CALC v1, v6, v7, v20, v21, v22, v23
        st1             {v0.16b, v1.16b}, [x0], x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_vvc_put_pel_uni_w_pixels32_8_neon, export=1
        b               X(ff_hevc_put_hevc_pel_uni_w_pixels32_8_neon)
endfunc

function ff_hevc_put_hevc_pel_uni_w_pixels48_8_neon, export=1
        mov             w10, #-6
        sub             w10, w10, w5
        dup             v30.8h, w6
        dup             v31.4s, w10
        dup             v29.4s, w7
1:
        ld1             {v0.16b, v1.16b, v2.16b}, [x2], x3
        PEL_UNI_W_PIXEL_CALC v0, v4, v5, v16, v17, v18, v19
        PEL_UNI_W_PIXEL_CALC v1, v6, v7, v20, v21, v22, v23
        PEL_UNI_W_PIXEL_CALC v2, v4, v5, v16, v17, v18, v19
        st1             {v0.16b, v1.16b, v2.16b}, [x0], x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_pel_uni_w_pixels64_8_neon, export=1
        mov             w10, #-6
        sub             w10, w10, w5
        dup             v30.8h, w6
        dup             v31.4s, w10
        dup             v29.4s, w7
1:
        ld1             {v0.16b, v1.16b, v2.16b, v3.16b}, [x2], x3
        PEL_UNI_W_PIXEL_CALC v0, v4, v5, v16, v17, v18, v19
        PEL_UNI_W_PIXEL_CALC v1, v6, v7, v20, v21, v22, v23
        PEL_UNI_W_PIXEL_CALC v2, v4, v5, v16, v17, v18, v19
        PEL_UNI_W_PIXEL_CALC v3, v6, v7, v20, v21, v22, v23
        st1             {v0.16b, v1.16b, v2.16b, v3.16b}, [x0], x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_vvc_put_pel_uni_w_pixels64_8_neon, export=1
        b               X(ff_hevc_put_hevc_pel_uni_w_pixels64_8_neon)
endfunc

function ff_vvc_put_pel_uni_w_pixels128_8_neon, export=1
        mov             w10, #-6
        sub             w10, w10, w5
        dup             v30.8h, w6
        dup             v31.4s, w10
        dup             v29.4s, w7
        sub             x1, x1, #64
        sub             x3, x3, #64
1:
        mov             x11, x2
        mov             x12, x0
        ld1             {v0.16b, v1.16b, v2.16b, v3.16b}, [x2], #64
        PEL_UNI_W_PIXEL_CALC v0, v4, v5, v16, v17, v18, v19
        PEL_UNI_W_PIXEL_CALC v1, v6, v7, v20, v21, v22, v23
        PEL_UNI_W_PIXEL_CALC v2, v4, v5, v16, v17, v18, v19
        PEL_UNI_W_PIXEL_CALC v3, v6, v7, v20, v21, v22, v23
        st1             {v0.16b, v1.16b, v2.16b, v3.16b}, [x0], #64

        ld1             {v0.16b, v1.16b, v2.16b, v3.16b}, [x2], x3
        subs            w4, w4, #1
        PEL_UNI_W_PIXEL_CALC v0, v4, v5, v16, v17, v18, v19
        PEL_UNI_W_PIXEL_CALC v1, v6, v7, v20, v21, v22, v23
        PEL_UNI_W_PIXEL_CALC v2, v4, v5, v16, v17, v18, v19
        PEL_UNI_W_PIXEL_CALC v3, v6, v7, v20, v21, v22, v23
        st1             {v0.16b, v1.16b, v2.16b, v3.16b}, [x0], x1
        b.ne            1b
        ret
endfunc

.macro QPEL_UNI_W_V_HEADER
        ldur            x12, [sp, #8]          // my
        sub             x2, x2, x3, lsl #1
        sub             x2, x2, x3
        movrel          x9, qpel_filters_abs
        add             x9, x9, x12, lsl #3
        ldr             d28, [x9]
        dup             v0.16b, v28.b[0]
        dup             v1.16b, v28.b[1]
        dup             v2.16b, v28.b[2]
        dup             v3.16b, v28.b[3]
        dup             v4.16b, v28.b[4]
        dup             v5.16b, v28.b[5]
        dup             v6.16b, v28.b[6]
        dup             v7.16b, v28.b[7]

        mov             w10, #-6
        sub             w10, w10, w5
        dup             v30.8h, w6              // wx
        dup             v31.4s, w10             // shift
        dup             v29.4s, w7              // ox
.endm

.macro QPEL_FILTER_B dst, src0, src1, src2, src3, src4, src5, src6, src7
        umull           \dst\().8h, \src1\().8b, v1.8b
        umlsl           \dst\().8h, \src0\().8b, v0.8b
        umlsl           \dst\().8h, \src2\().8b, v2.8b
        umlal           \dst\().8h, \src3\().8b, v3.8b
        umlal           \dst\().8h, \src4\().8b, v4.8b
        umlsl           \dst\().8h, \src5\().8b, v5.8b
        umlal           \dst\().8h, \src6\().8b, v6.8b
        umlsl           \dst\().8h, \src7\().8b, v7.8b
.endm

.macro QPEL_FILTER_B2 dst, src0, src1, src2, src3, src4, src5, src6, src7
        umull2          \dst\().8h, \src1\().16b, v1.16b
        umlsl2          \dst\().8h, \src0\().16b, v0.16b
        umlsl2          \dst\().8h, \src2\().16b, v2.16b
        umlal2          \dst\().8h, \src3\().16b, v3.16b
        umlal2          \dst\().8h, \src4\().16b, v4.16b
        umlsl2          \dst\().8h, \src5\().16b, v5.16b
        umlal2          \dst\().8h, \src6\().16b, v6.16b
        umlsl2          \dst\().8h, \src7\().16b, v7.16b
.endm

.macro  QPEL_UNI_W_V_4
        smull           v24.4s, v24.4h, v30.4h
        sqrshl          v24.4s, v24.4s, v31.4s
        sqadd           v24.4s, v24.4s, v29.4s
        sqxtn           v24.4h, v24.4s
        sqxtun          v24.8b, v24.8h
        st1             {v24.s}[0], [x0], x1
.endm

function ff_hevc_put_hevc_qpel_uni_w_v4_8_neon, export=1
        QPEL_UNI_W_V_HEADER
        ldr             s16, [x2]
        ldr             s17, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             s18, [x2]
        ldr             s19, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             s20, [x2]
        ldr             s21, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             s22, [x2]

1:      ldr             s23, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v24, v16, v17, v18, v19, v20, v21, v22, v23
        subs            w4, w4, #1
        QPEL_UNI_W_V_4
        b.eq            2f

        ldr             s16, [x2]
        QPEL_FILTER_B   v24, v17, v18, v19, v20, v21, v22, v23, v16
        subs            w4, w4, #1
        QPEL_UNI_W_V_4
        b.eq            2f

        ldr             s17, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v24, v18, v19, v20, v21, v22, v23, v16, v17
        subs            w4, w4, #1
        QPEL_UNI_W_V_4
        b.eq            2f

        ldr             s18, [x2]
        QPEL_FILTER_B   v24, v19, v20, v21, v22, v23, v16, v17, v18
        subs            w4, w4, #1
        QPEL_UNI_W_V_4
        b.eq            2f

        ldr             s19, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v24, v20, v21, v22, v23, v16, v17, v18, v19
        subs            w4, w4, #1
        QPEL_UNI_W_V_4
        b.eq            2f

        ldr             s20, [x2]
        QPEL_FILTER_B   v24, v21, v22, v23, v16, v17, v18, v19, v20
        subs            w4, w4, #1
        QPEL_UNI_W_V_4
        b.eq            2f

        ldr             s21, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v24, v22, v23, v16, v17, v18, v19, v20, v21
        subs            w4, w4, #1
        QPEL_UNI_W_V_4
        b.eq            2f

        ldr             s22, [x2]
        QPEL_FILTER_B   v24, v23, v16, v17, v18, v19, v20, v21, v22
        subs            w4, w4, #1
        QPEL_UNI_W_V_4
        b.ne            1b
2:
        ret
endfunc

.macro QPEL_UNI_W_V_8
        smull           v24.4s, v26.4h, v30.4h
        smull2          v25.4s, v26.8h, v30.8h
        sqrshl          v24.4s, v24.4s, v31.4s
        sqrshl          v25.4s, v25.4s, v31.4s
        sqadd           v24.4s, v24.4s, v29.4s
        sqadd           v25.4s, v25.4s, v29.4s
        sqxtn           v24.4h, v24.4s
        sqxtn2          v24.8h, v25.4s
        sqxtun          v24.8b, v24.8h
        st1             {v24.d}[0], [x0], x1
.endm

function ff_hevc_put_hevc_qpel_uni_w_v8_8_neon, export=1
        QPEL_UNI_W_V_HEADER
        ldr             d16, [x2]
        ldr             d17, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             d18, [x2]
        ldr             d19, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             d20, [x2]
        ldr             d21, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             d22, [x2]

1:      ldr             d23, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v26, v16, v17, v18, v19, v20, v21, v22, v23
        subs            w4, w4, #1
        QPEL_UNI_W_V_8
        b.eq            2f

        ldr             d16, [x2]
        QPEL_FILTER_B   v26, v17, v18, v19, v20, v21, v22, v23, v16
        subs            w4, w4, #1
        QPEL_UNI_W_V_8
        b.eq            2f

        ldr             d17, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v26, v18, v19, v20, v21, v22, v23, v16, v17
        subs            w4, w4, #1
        QPEL_UNI_W_V_8
        b.eq            2f

        ldr             d18, [x2]
        QPEL_FILTER_B   v26, v19, v20, v21, v22, v23, v16, v17, v18
        subs            w4, w4, #1
        QPEL_UNI_W_V_8
        b.eq            2f

        ldr             d19, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v26, v20, v21, v22, v23, v16, v17, v18, v19
        subs            w4, w4, #1
        QPEL_UNI_W_V_8
        b.eq            2f

        ldr             d20, [x2]
        QPEL_FILTER_B   v26, v21, v22, v23, v16, v17, v18, v19, v20
        subs            w4, w4, #1
        QPEL_UNI_W_V_8
        b.eq            2f

        ldr             d21, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v26, v22, v23, v16, v17, v18, v19, v20, v21
        subs            w4, w4, #1
        QPEL_UNI_W_V_8
        b.eq            2f

        ldr             d22, [x2]
        QPEL_FILTER_B   v26, v23, v16, v17, v18, v19, v20, v21, v22
        subs            w4, w4, #1
        QPEL_UNI_W_V_8
        b.ne            1b
2:
        ret
endfunc

// Store 6 bytes: 4 bytes + 2 bytes, then advance dst pointer by dststride
.macro QPEL_UNI_W_V_6
        smull           v24.4s, v26.4h, v30.4h
        smull2          v25.4s, v26.8h, v30.8h
        sqrshl          v24.4s, v24.4s, v31.4s
        sqrshl          v25.4s, v25.4s, v31.4s
        sqadd           v24.4s, v24.4s, v29.4s
        sqadd           v25.4s, v25.4s, v29.4s
        sqxtn           v24.4h, v24.4s
        sqxtn2          v24.8h, v25.4s
        sqxtun          v24.8b, v24.8h
        add             x15, x0, #4             // avoid st1 postincrement stall
        st1             {v24.s}[0], [x0], x1
        st1             {v24.h}[2], [x15]
.endm

function ff_hevc_put_hevc_qpel_uni_w_v6_8_neon, export=1
        QPEL_UNI_W_V_HEADER
        ldr             d16, [x2]
        ldr             d17, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             d18, [x2]
        ldr             d19, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             d20, [x2]
        ldr             d21, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             d22, [x2]

1:      ldr             d23, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v26, v16, v17, v18, v19, v20, v21, v22, v23
        subs            w4, w4, #1
        QPEL_UNI_W_V_6
        b.eq            2f

        ldr             d16, [x2]
        QPEL_FILTER_B   v26, v17, v18, v19, v20, v21, v22, v23, v16
        subs            w4, w4, #1
        QPEL_UNI_W_V_6
        b.eq            2f

        ldr             d17, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v26, v18, v19, v20, v21, v22, v23, v16, v17
        subs            w4, w4, #1
        QPEL_UNI_W_V_6
        b.eq            2f

        ldr             d18, [x2]
        QPEL_FILTER_B   v26, v19, v20, v21, v22, v23, v16, v17, v18
        subs            w4, w4, #1
        QPEL_UNI_W_V_6
        b.eq            2f

        ldr             d19, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v26, v20, v21, v22, v23, v16, v17, v18, v19
        subs            w4, w4, #1
        QPEL_UNI_W_V_6
        b.eq            2f

        ldr             d20, [x2]
        QPEL_FILTER_B   v26, v21, v22, v23, v16, v17, v18, v19, v20
        subs            w4, w4, #1
        QPEL_UNI_W_V_6
        b.eq            2f

        ldr             d21, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v26, v22, v23, v16, v17, v18, v19, v20, v21
        subs            w4, w4, #1
        QPEL_UNI_W_V_6
        b.eq            2f

        ldr             d22, [x2]
        QPEL_FILTER_B   v26, v23, v16, v17, v18, v19, v20, v21, v22
        subs            w4, w4, #1
        QPEL_UNI_W_V_6
        b.ne            1b
2:
        ret
endfunc

.macro QPEL_UNI_W_V_16
        smull           v24.4s, v26.4h, v30.4h
        smull2          v25.4s, v26.8h, v30.8h
        smull           v26.4s, v27.4h, v30.4h
        smull2          v27.4s, v27.8h, v30.8h
        sqrshl          v24.4s, v24.4s, v31.4s
        sqrshl          v25.4s, v25.4s, v31.4s
        sqrshl          v26.4s, v26.4s, v31.4s
        sqrshl          v27.4s, v27.4s, v31.4s
        sqadd           v24.4s, v24.4s, v29.4s
        sqadd           v25.4s, v25.4s, v29.4s
        sqadd           v26.4s, v26.4s, v29.4s
        sqadd           v27.4s, v27.4s, v29.4s
        sqxtn           v24.4h, v24.4s
        sqxtn2          v24.8h, v25.4s
        sqxtn           v26.4h, v26.4s
        sqxtn2          v26.8h, v27.4s
        sqxtun          v24.8b, v24.8h
        sqxtun2         v24.16b, v26.8h
        st1             {v24.16b}, [x0], x1
.endm

function ff_hevc_put_hevc_qpel_uni_w_v16_8_neon, export=1
        QPEL_UNI_W_V_HEADER
        ldr             q16, [x2]
        ldr             q17, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             q18, [x2]
        ldr             q19, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             q20, [x2]
        ldr             q21, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             q22, [x2]

1:      ldr             q23, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v26, v16, v17, v18, v19, v20, v21, v22, v23
        QPEL_FILTER_B2  v27, v16, v17, v18, v19, v20, v21, v22, v23
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.eq            2f

        ldr             q16, [x2]
        QPEL_FILTER_B   v26, v17, v18, v19, v20, v21, v22, v23, v16
        QPEL_FILTER_B2  v27, v17, v18, v19, v20, v21, v22, v23, v16
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.eq            2f

        ldr             q17, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v26, v18, v19, v20, v21, v22, v23, v16, v17
        QPEL_FILTER_B2  v27, v18, v19, v20, v21, v22, v23, v16, v17
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.eq            2f

        ldr             q18, [x2]
        QPEL_FILTER_B   v26, v19, v20, v21, v22, v23, v16, v17, v18
        QPEL_FILTER_B2  v27, v19, v20, v21, v22, v23, v16, v17, v18
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.eq            2f

        ldr             q19, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v26, v20, v21, v22, v23, v16, v17, v18, v19
        QPEL_FILTER_B2  v27, v20, v21, v22, v23, v16, v17, v18, v19
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.eq            2f

        ldr             q20, [x2]
        QPEL_FILTER_B   v26, v21, v22, v23, v16, v17, v18, v19, v20
        QPEL_FILTER_B2  v27, v21, v22, v23, v16, v17, v18, v19, v20
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.eq            2f

        ldr             q21, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v26, v22, v23, v16, v17, v18, v19, v20, v21
        QPEL_FILTER_B2  v27, v22, v23, v16, v17, v18, v19, v20, v21
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.eq            2f

        ldr             q22, [x2]
        QPEL_FILTER_B   v26, v23, v16, v17, v18, v19, v20, v21, v22
        QPEL_FILTER_B2  v27, v23, v16, v17, v18, v19, v20, v21, v22
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.ne            1b
2:
        ret
endfunc

// Store 12 bytes: 8 bytes + 4 bytes, then advance dst pointer by dststride
.macro QPEL_UNI_W_V_12
        smull           v24.4s, v26.4h, v30.4h
        smull2          v25.4s, v26.8h, v30.8h
        smull           v26.4s, v27.4h, v30.4h
        sqrshl          v24.4s, v24.4s, v31.4s
        sqrshl          v25.4s, v25.4s, v31.4s
        sqrshl          v26.4s, v26.4s, v31.4s
        sqadd           v24.4s, v24.4s, v29.4s
        sqadd           v25.4s, v25.4s, v29.4s
        sqadd           v26.4s, v26.4s, v29.4s
        sqxtn           v24.4h, v24.4s
        sqxtn2          v24.8h, v25.4s
        sqxtn           v26.4h, v26.4s
        sqxtun          v24.8b, v24.8h
        sqxtun          v26.8b, v26.8h
        add             x15, x0, #8             // avoid st1 postincrement stall
        st1             {v24.d}[0], [x0], x1
        st1             {v26.s}[0], [x15]
.endm

function ff_hevc_put_hevc_qpel_uni_w_v12_8_neon, export=1
        QPEL_UNI_W_V_HEADER
        ldr             q16, [x2]
        ldr             q17, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             q18, [x2]
        ldr             q19, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             q20, [x2]
        ldr             q21, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             q22, [x2]

1:      ldr             q23, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v26, v16, v17, v18, v19, v20, v21, v22, v23
        QPEL_FILTER_B2  v27, v16, v17, v18, v19, v20, v21, v22, v23
        subs            w4, w4, #1
        QPEL_UNI_W_V_12
        b.eq            2f

        ldr             q16, [x2]
        QPEL_FILTER_B   v26, v17, v18, v19, v20, v21, v22, v23, v16
        QPEL_FILTER_B2  v27, v17, v18, v19, v20, v21, v22, v23, v16
        subs            w4, w4, #1
        QPEL_UNI_W_V_12
        b.eq            2f

        ldr             q17, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v26, v18, v19, v20, v21, v22, v23, v16, v17
        QPEL_FILTER_B2  v27, v18, v19, v20, v21, v22, v23, v16, v17
        subs            w4, w4, #1
        QPEL_UNI_W_V_12
        b.eq            2f

        ldr             q18, [x2]
        QPEL_FILTER_B   v26, v19, v20, v21, v22, v23, v16, v17, v18
        QPEL_FILTER_B2  v27, v19, v20, v21, v22, v23, v16, v17, v18
        subs            w4, w4, #1
        QPEL_UNI_W_V_12
        b.eq            2f

        ldr             q19, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v26, v20, v21, v22, v23, v16, v17, v18, v19
        QPEL_FILTER_B2  v27, v20, v21, v22, v23, v16, v17, v18, v19
        subs            w4, w4, #1
        QPEL_UNI_W_V_12
        b.eq            2f

        ldr             q20, [x2]
        QPEL_FILTER_B   v26, v21, v22, v23, v16, v17, v18, v19, v20
        QPEL_FILTER_B2  v27, v21, v22, v23, v16, v17, v18, v19, v20
        subs            w4, w4, #1
        QPEL_UNI_W_V_12
        b.eq            2f

        ldr             q21, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v26, v22, v23, v16, v17, v18, v19, v20, v21
        QPEL_FILTER_B2  v27, v22, v23, v16, v17, v18, v19, v20, v21
        subs            w4, w4, #1
        QPEL_UNI_W_V_12
        b.eq            2f

        ldr             q22, [x2]
        QPEL_FILTER_B   v26, v23, v16, v17, v18, v19, v20, v21, v22
        QPEL_FILTER_B2  v27, v23, v16, v17, v18, v19, v20, v21, v22
        subs            w4, w4, #1
        QPEL_UNI_W_V_12
        b.ne            1b
2:
        ret
endfunc

function ff_hevc_put_hevc_qpel_uni_w_v64_8_neon, export=1
        QPEL_UNI_W_V_HEADER
        ldur            w13, [sp, #16]
        mov             x14, x0
        mov             x15, x2
        mov             w11, w4

3:
        ldr             q16, [x2]
        ldr             q17, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             q18, [x2]
        ldr             q19, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             q20, [x2]
        ldr             q21, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             q22, [x2]


1:      ldr             q23, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v26, v16, v17, v18, v19, v20, v21, v22, v23
        QPEL_FILTER_B2  v27, v16, v17, v18, v19, v20, v21, v22, v23
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.eq            2f

        ldr             q16, [x2]
        QPEL_FILTER_B   v26, v17, v18, v19, v20, v21, v22, v23, v16
        QPEL_FILTER_B2  v27, v17, v18, v19, v20, v21, v22, v23, v16
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.eq            2f

        ldr             q17, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v26, v18, v19, v20, v21, v22, v23, v16, v17
        QPEL_FILTER_B2  v27, v18, v19, v20, v21, v22, v23, v16, v17
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.eq            2f

        ldr             q18, [x2]
        QPEL_FILTER_B   v26, v19, v20, v21, v22, v23, v16, v17, v18
        QPEL_FILTER_B2  v27, v19, v20, v21, v22, v23, v16, v17, v18
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.eq            2f

        ldr             q19, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v26, v20, v21, v22, v23, v16, v17, v18, v19
        QPEL_FILTER_B2  v27, v20, v21, v22, v23, v16, v17, v18, v19
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.eq            2f

        ldr             q20, [x2]
        QPEL_FILTER_B   v26, v21, v22, v23, v16, v17, v18, v19, v20
        QPEL_FILTER_B2  v27, v21, v22, v23, v16, v17, v18, v19, v20
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.eq            2f

        ldr             q21, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v26, v22, v23, v16, v17, v18, v19, v20, v21
        QPEL_FILTER_B2  v27, v22, v23, v16, v17, v18, v19, v20, v21
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.eq            2f

        ldr             q22, [x2]
        QPEL_FILTER_B   v26, v23, v16, v17, v18, v19, v20, v21, v22
        QPEL_FILTER_B2  v27, v23, v16, v17, v18, v19, v20, v21, v22
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.ne            1b
2:
        subs            w13, w13, #16
        add             x14, x14, #16
        add             x15, x15, #16
        mov             x0, x14
        mov             x2, x15
        mov             w4, w11
        b.hi            3b
        ret
endfunc

// Store 24 bytes: process as 16 + 8 in a loop
function ff_hevc_put_hevc_qpel_uni_w_v24_8_neon, export=1
        QPEL_UNI_W_V_HEADER
        mov             w13, #24               // width
        mov             x14, x0
        mov             x15, x2
        mov             w11, w4

3:
        cmp             w13, #16
        b.le            4f
        // Process 16 bytes
        ldr             q16, [x2]
        ldr             q17, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             q18, [x2]
        ldr             q19, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             q20, [x2]
        ldr             q21, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             q22, [x2]

1:      ldr             q23, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v26, v16, v17, v18, v19, v20, v21, v22, v23
        QPEL_FILTER_B2  v27, v16, v17, v18, v19, v20, v21, v22, v23
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.eq            2f

        ldr             q16, [x2]
        QPEL_FILTER_B   v26, v17, v18, v19, v20, v21, v22, v23, v16
        QPEL_FILTER_B2  v27, v17, v18, v19, v20, v21, v22, v23, v16
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.eq            2f

        ldr             q17, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v26, v18, v19, v20, v21, v22, v23, v16, v17
        QPEL_FILTER_B2  v27, v18, v19, v20, v21, v22, v23, v16, v17
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.eq            2f

        ldr             q18, [x2]
        QPEL_FILTER_B   v26, v19, v20, v21, v22, v23, v16, v17, v18
        QPEL_FILTER_B2  v27, v19, v20, v21, v22, v23, v16, v17, v18
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.eq            2f

        ldr             q19, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v26, v20, v21, v22, v23, v16, v17, v18, v19
        QPEL_FILTER_B2  v27, v20, v21, v22, v23, v16, v17, v18, v19
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.eq            2f

        ldr             q20, [x2]
        QPEL_FILTER_B   v26, v21, v22, v23, v16, v17, v18, v19, v20
        QPEL_FILTER_B2  v27, v21, v22, v23, v16, v17, v18, v19, v20
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.eq            2f

        ldr             q21, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v26, v22, v23, v16, v17, v18, v19, v20, v21
        QPEL_FILTER_B2  v27, v22, v23, v16, v17, v18, v19, v20, v21
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.eq            2f

        ldr             q22, [x2]
        QPEL_FILTER_B   v26, v23, v16, v17, v18, v19, v20, v21, v22
        QPEL_FILTER_B2  v27, v23, v16, v17, v18, v19, v20, v21, v22
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.ne            1b
2:
        subs            w13, w13, #16
        add             x14, x14, #16
        add             x15, x15, #16
        mov             x0, x14
        mov             x2, x15
        mov             w4, w11
        b.hi            3b
        ret

4:      // Process remaining 8 bytes
        ldr             d16, [x2]
        ldr             d17, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             d18, [x2]
        ldr             d19, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             d20, [x2]
        ldr             d21, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             d22, [x2]

5:      ldr             d23, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v26, v16, v17, v18, v19, v20, v21, v22, v23
        subs            w4, w4, #1
        QPEL_UNI_W_V_8
        b.eq            6f

        ldr             d16, [x2]
        QPEL_FILTER_B   v26, v17, v18, v19, v20, v21, v22, v23, v16
        subs            w4, w4, #1
        QPEL_UNI_W_V_8
        b.eq            6f

        ldr             d17, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v26, v18, v19, v20, v21, v22, v23, v16, v17
        subs            w4, w4, #1
        QPEL_UNI_W_V_8
        b.eq            6f

        ldr             d18, [x2]
        QPEL_FILTER_B   v26, v19, v20, v21, v22, v23, v16, v17, v18
        subs            w4, w4, #1
        QPEL_UNI_W_V_8
        b.eq            6f

        ldr             d19, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v26, v20, v21, v22, v23, v16, v17, v18, v19
        subs            w4, w4, #1
        QPEL_UNI_W_V_8
        b.eq            6f

        ldr             d20, [x2]
        QPEL_FILTER_B   v26, v21, v22, v23, v16, v17, v18, v19, v20
        subs            w4, w4, #1
        QPEL_UNI_W_V_8
        b.eq            6f

        ldr             d21, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v26, v22, v23, v16, v17, v18, v19, v20, v21
        subs            w4, w4, #1
        QPEL_UNI_W_V_8
        b.eq            6f

        ldr             d22, [x2]
        QPEL_FILTER_B   v26, v23, v16, v17, v18, v19, v20, v21, v22
        subs            w4, w4, #1
        QPEL_UNI_W_V_8
        b.ne            5b
6:
        ret
endfunc

// v32: process as two 16-byte columns
function ff_hevc_put_hevc_qpel_uni_w_v32_8_neon, export=1
        QPEL_UNI_W_V_HEADER
        mov             w13, #32               // width
        mov             x14, x0
        mov             x15, x2
        mov             w11, w4

3:
        ldr             q16, [x2]
        ldr             q17, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             q18, [x2]
        ldr             q19, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             q20, [x2]
        ldr             q21, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             q22, [x2]

1:      ldr             q23, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v26, v16, v17, v18, v19, v20, v21, v22, v23
        QPEL_FILTER_B2  v27, v16, v17, v18, v19, v20, v21, v22, v23
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.eq            2f

        ldr             q16, [x2]
        QPEL_FILTER_B   v26, v17, v18, v19, v20, v21, v22, v23, v16
        QPEL_FILTER_B2  v27, v17, v18, v19, v20, v21, v22, v23, v16
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.eq            2f

        ldr             q17, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v26, v18, v19, v20, v21, v22, v23, v16, v17
        QPEL_FILTER_B2  v27, v18, v19, v20, v21, v22, v23, v16, v17
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.eq            2f

        ldr             q18, [x2]
        QPEL_FILTER_B   v26, v19, v20, v21, v22, v23, v16, v17, v18
        QPEL_FILTER_B2  v27, v19, v20, v21, v22, v23, v16, v17, v18
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.eq            2f

        ldr             q19, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v26, v20, v21, v22, v23, v16, v17, v18, v19
        QPEL_FILTER_B2  v27, v20, v21, v22, v23, v16, v17, v18, v19
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.eq            2f

        ldr             q20, [x2]
        QPEL_FILTER_B   v26, v21, v22, v23, v16, v17, v18, v19, v20
        QPEL_FILTER_B2  v27, v21, v22, v23, v16, v17, v18, v19, v20
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.eq            2f

        ldr             q21, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v26, v22, v23, v16, v17, v18, v19, v20, v21
        QPEL_FILTER_B2  v27, v22, v23, v16, v17, v18, v19, v20, v21
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.eq            2f

        ldr             q22, [x2]
        QPEL_FILTER_B   v26, v23, v16, v17, v18, v19, v20, v21, v22
        QPEL_FILTER_B2  v27, v23, v16, v17, v18, v19, v20, v21, v22
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.ne            1b
2:
        subs            w13, w13, #16
        add             x14, x14, #16
        add             x15, x15, #16
        mov             x0, x14
        mov             x2, x15
        mov             w4, w11
        b.hi            3b
        ret
endfunc

// v48: process as three 16-byte columns
function ff_hevc_put_hevc_qpel_uni_w_v48_8_neon, export=1
        QPEL_UNI_W_V_HEADER
        mov             w13, #48               // width
        mov             x14, x0
        mov             x15, x2
        mov             w11, w4

3:
        ldr             q16, [x2]
        ldr             q17, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             q18, [x2]
        ldr             q19, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             q20, [x2]
        ldr             q21, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             q22, [x2]

1:      ldr             q23, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v26, v16, v17, v18, v19, v20, v21, v22, v23
        QPEL_FILTER_B2  v27, v16, v17, v18, v19, v20, v21, v22, v23
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.eq            2f

        ldr             q16, [x2]
        QPEL_FILTER_B   v26, v17, v18, v19, v20, v21, v22, v23, v16
        QPEL_FILTER_B2  v27, v17, v18, v19, v20, v21, v22, v23, v16
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.eq            2f

        ldr             q17, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v26, v18, v19, v20, v21, v22, v23, v16, v17
        QPEL_FILTER_B2  v27, v18, v19, v20, v21, v22, v23, v16, v17
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.eq            2f

        ldr             q18, [x2]
        QPEL_FILTER_B   v26, v19, v20, v21, v22, v23, v16, v17, v18
        QPEL_FILTER_B2  v27, v19, v20, v21, v22, v23, v16, v17, v18
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.eq            2f

        ldr             q19, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v26, v20, v21, v22, v23, v16, v17, v18, v19
        QPEL_FILTER_B2  v27, v20, v21, v22, v23, v16, v17, v18, v19
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.eq            2f

        ldr             q20, [x2]
        QPEL_FILTER_B   v26, v21, v22, v23, v16, v17, v18, v19, v20
        QPEL_FILTER_B2  v27, v21, v22, v23, v16, v17, v18, v19, v20
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.eq            2f

        ldr             q21, [x2, x3]
        add             x2, x2, x3, lsl #1
        QPEL_FILTER_B   v26, v22, v23, v16, v17, v18, v19, v20, v21
        QPEL_FILTER_B2  v27, v22, v23, v16, v17, v18, v19, v20, v21
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.eq            2f

        ldr             q22, [x2]
        QPEL_FILTER_B   v26, v23, v16, v17, v18, v19, v20, v21, v22
        QPEL_FILTER_B2  v27, v23, v16, v17, v18, v19, v20, v21, v22
        subs            w4, w4, #1
        QPEL_UNI_W_V_16
        b.ne            1b
2:
        subs            w13, w13, #16
        add             x14, x14, #16
        add             x15, x15, #16
        mov             x0, x14
        mov             x2, x15
        mov             w4, w11
        b.hi            3b
        ret
endfunc

// =============================================================================
// 1. HEVC Byte-Domain NEON 1D qpel_uni_w_h{4..64}_8_neon (unrolled, 0 spills)
// =============================================================================
.macro QPEL_UNI_W_H_BSETUP
        ldr             x12, [sp]
        load_qpel_filterb x12, x9
        sub             x2, x2, #3
        mov             w10, #-6
        sub             w10, w10, w5
        dup             v30.8h, w6
        dup             v29.4s, w7
        dup             v31.4s, w10
.endm

.macro qpel_uni_w_post8 val
        smull           v27.4s, \val\().4h, v30.4h
        smull2          v28.4s, \val\().8h, v30.8h
        sqrshl          v27.4s, v27.4s, v31.4s
        sqrshl          v28.4s, v28.4s, v31.4s
        sqadd           v27.4s, v27.4s, v29.4s
        sqadd           v28.4s, v28.4s, v29.4s
        sqxtn           \val\().4h, v27.4s
        sqxtn2          \val\().8h, v28.4s
        sqxtun          \val\().8b, \val\().8h
.endm

.macro qpel_uni_w_post16 v_lo, v_hi, d_out
        smull           v27.4s, \v_lo\().4h, v30.4h
        smull2          v28.4s, \v_lo\().8h, v30.8h
        smull           v18.4s, \v_hi\().4h, v30.4h
        smull2          v19.4s, \v_hi\().8h, v30.8h
        sqrshl          v27.4s, v27.4s, v31.4s
        sqrshl          v28.4s, v28.4s, v31.4s
        sqrshl          v18.4s, v18.4s, v31.4s
        sqrshl          v19.4s, v19.4s, v31.4s
        sqadd           v27.4s, v27.4s, v29.4s
        sqadd           v28.4s, v28.4s, v29.4s
        sqadd           v18.4s, v18.4s, v29.4s
        sqadd           v19.4s, v19.4s, v29.4s
        sqxtn           v27.4h, v27.4s
        sqxtn2          v27.8h, v28.4s
        sqxtn           v18.4h, v18.4s
        sqxtn2          v18.8h, v19.4s
        sqxtun          \d_out\().8b,  v27.8h
        sqxtun2         \d_out\().16b, v18.8h
.endm

function ff_hevc_put_hevc_qpel_uni_w_h4_8_neon, export=1
        QPEL_UNI_W_H_BSETUP
1:      ldr             q16, [x2]
        add             x2, x2, x3
        qpel_b_chunk8   v25, v16, v16
        smull           v27.4s, v25.4h, v30.4h
        sqrshl          v27.4s, v27.4s, v31.4s
        sqadd           v27.4s, v27.4s, v29.4s
        sqxtn           v27.4h, v27.4s
        sqxtun          v27.8b, v27.8h
        str             s27, [x0]
        add             x0, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_qpel_uni_w_h6_8_neon, export=1
        QPEL_UNI_W_H_BSETUP
        sub             x1, x1, #4
1:      ldr             q16, [x2]
        add             x2, x2, x3
        qpel_b_chunk8   v25, v16, v16
        qpel_uni_w_post8 v25
        str             s25, [x0], #4
        st1             {v25.h}[2], [x0], x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_qpel_uni_w_h8_8_neon, export=1
        QPEL_UNI_W_H_BSETUP
1:      ldr             q16, [x2]
        add             x2, x2, x3
        qpel_b_chunk8   v25, v16, v16
        qpel_uni_w_post8 v25
        str             d25, [x0]
        add             x0, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_qpel_uni_w_h12_8_neon, export=1
        QPEL_UNI_W_H_BSETUP
1:      ldr             q16, [x2]
        ldr             s17, [x2, #16]
        add             x2, x2, x3
        qpel_b_chunk16  v25, v26, v16, v17
        smull           v27.4s, v25.4h, v30.4h
        smull2          v28.4s, v25.8h, v30.8h
        smull           v18.4s, v26.4h, v30.4h
        sqrshl          v27.4s, v27.4s, v31.4s
        sqrshl          v28.4s, v28.4s, v31.4s
        sqrshl          v18.4s, v18.4s, v31.4s
        sqadd           v27.4s, v27.4s, v29.4s
        sqadd           v28.4s, v28.4s, v29.4s
        sqadd           v18.4s, v18.4s, v29.4s
        sqxtn           v27.4h, v27.4s
        sqxtn2          v27.8h, v28.4s
        sqxtn           v18.4h, v18.4s
        sqxtun          v27.8b, v27.8h
        sqxtun          v18.8b, v18.8h
        str             d27, [x0]
        str             s18, [x0, #8]
        add             x0, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_qpel_uni_w_h16_8_neon, export=1
        QPEL_UNI_W_H_BSETUP
1:      ldr             q16, [x2]
        ldr             d17, [x2, #16]
        add             x2, x2, x3
        qpel_b_chunk16  v25, v26, v16, v17
        qpel_uni_w_post16 v25, v26, v25
        str             q25, [x0]
        add             x0, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_qpel_uni_w_h24_8_neon, export=1
        QPEL_UNI_W_H_BSETUP
1:      ldp             q16, q17, [x2]
        add             x2, x2, x3
        qpel_b_chunk16  v25, v26, v16, v17
        qpel_uni_w_post16 v25, v26, v25
        str             q25, [x0]
        qpel_b_chunk8   v25, v17, v17
        qpel_uni_w_post8 v25
        str             d25, [x0, #16]
        add             x0, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_qpel_uni_w_h32_8_neon, export=1
        QPEL_UNI_W_H_BSETUP
1:      ldp             q16, q17, [x2]
        qpel_b_chunk16  v25, v26, v16, v17
        qpel_uni_w_post16 v25, v26, v25
        str             q25, [x0]
        ldr             d16, [x2, #32]
        add             x2, x2, x3
        qpel_b_chunk16  v25, v26, v17, v16
        qpel_uni_w_post16 v25, v26, v25
        str             q25, [x0, #16]
        add             x0, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_qpel_uni_w_h48_8_neon, export=1
        QPEL_UNI_W_H_BSETUP
1:      ldp             q16, q17, [x2]
        qpel_b_chunk16  v25, v26, v16, v17
        qpel_uni_w_post16 v25, v26, v25
        str             q25, [x0]
        ldr             q16, [x2, #32]
        qpel_b_chunk16  v25, v26, v17, v16
        qpel_uni_w_post16 v25, v26, v25
        str             q25, [x0, #16]
        ldr             d17, [x2, #48]
        add             x2, x2, x3
        qpel_b_chunk16  v25, v26, v16, v17
        qpel_uni_w_post16 v25, v26, v25
        str             q25, [x0, #32]
        add             x0, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_qpel_uni_w_h64_8_neon, export=1
        QPEL_UNI_W_H_BSETUP
1:      ldp             q16, q17, [x2]
        qpel_b_chunk16  v25, v26, v16, v17
        qpel_uni_w_post16 v25, v26, v25
        str             q25, [x0]
        ldr             q16, [x2, #32]
        qpel_b_chunk16  v25, v26, v17, v16
        qpel_uni_w_post16 v25, v26, v25
        str             q25, [x0, #16]
        ldr             q17, [x2, #48]
        qpel_b_chunk16  v25, v26, v16, v17
        qpel_uni_w_post16 v25, v26, v25
        str             q25, [x0, #32]
        ldr             d16, [x2, #64]
        add             x2, x2, x3
        qpel_b_chunk16  v25, v26, v17, v16
        qpel_uni_w_post16 v25, v26, v25
        str             q25, [x0, #48]
        add             x0, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

// =============================================================================
// 2. NEW Scalar-C -> NEON: 8-bit QPEL bi_w_h & bi_w_v (4..64)
//    Note: ARM64 indexed smlal.h[i] requires Rm in v0..v15 -> save d9 (1 reg)
// =============================================================================
// Reads stack args BEFORE decrementing sp! Saves d9 on stack (16B).
// Outputs: v9.s[0]=wx1, v9.h[2]=wx0, v9.h[3]=wx1 (in v0..v15 for indexed smlal!)
//          v29.4s=(ox+1)<<(denom+6), v31.4s=-(denom+7), x16=mx, x17=my, x10=128
.macro qpel_load_bi_w_1d
        ldr             w8, [sp, #0]            // wx1
#if defined(__APPLE__)
        ldr             w9, [sp, #4]            // ox
        ldr             x16, [sp, #8]           // mx
        ldr             x17, [sp, #16]          // my
#else
        ldr             w9, [sp, #8]            // ox
        ldr             x16, [sp, #16]          // mx
        ldr             x17, [sp, #24]          // my
#endif
        str             d9, [sp, #-16]!
        mov             v9.s[0], w8
        mov             v9.h[2], w7
        mov             v9.h[3], w8
        add             w6, w6, #6              // log2Wd = denom + 6
        add             w9, w9, #1              // ox + 1
        lsl             w9, w9, w6              // (ox + 1) << log2Wd
        dup             v29.4s, w9
        add             w6, w6, #1              // log2Wd + 1
        neg             w6, w6
        dup             v31.4s, w6
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
.endm

.macro qpel_bi_w_1d_ret
        ldr             d9, [sp], #16
        ret
.endm

// Uses ONLY v26, v27, v28 temps (+ v9, v29, v31 params), outputs 8B into \val
.macro qpel_bi_w_post8 val, s2ptr, s2off=0
        ldr             q28, [\s2ptr, #\s2off]
        mov             v26.16b, v29.16b
        mov             v27.16b, v29.16b
        smlal           v26.4s, \val\().4h, v9.h[3]
        smlal2          v27.4s, \val\().8h, v9.h[3]
        smlal           v26.4s, v28.4h, v9.h[2]
        smlal2          v27.4s, v28.8h, v9.h[2]
        sshl            v26.4s, v26.4s, v31.4s
        sshl            v27.4s, v27.4s, v31.4s
        sqxtn           v26.4h, v26.4s
        sqxtn2          v26.8h, v27.4s
        sqxtun          \val\().8b, v26.8h
.endm

// Uses ONLY v26, v27, v28 temps (+ v9, v29, v31), inputs v24(lo), v25(hi) -> outputs 16B in v24
.macro qpel_bi_w_post16_tight s2ptr, s2off=0
        ldr             q28, [\s2ptr, #\s2off]
        mov             v26.16b, v29.16b
        mov             v27.16b, v29.16b
        smlal           v26.4s, v24.4h, v9.h[3]
        smlal2          v27.4s, v24.8h, v9.h[3]
        smlal           v26.4s, v28.4h, v9.h[2]
        smlal2          v27.4s, v28.8h, v9.h[2]
        sshl            v26.4s, v26.4s, v31.4s
        sshl            v27.4s, v27.4s, v31.4s
        sqxtn           v26.4h, v26.4s
        sqxtn2          v26.8h, v27.4s
        sqxtun          v24.8b, v26.8h
        ldr             q28, [\s2ptr, #(\s2off + 16)]
        mov             v26.16b, v29.16b
        mov             v27.16b, v29.16b
        smlal           v26.4s, v25.4h, v9.h[3]
        smlal2          v27.4s, v25.8h, v9.h[3]
        smlal           v26.4s, v28.4h, v9.h[2]
        smlal2          v27.4s, v28.8h, v9.h[2]
        sshl            v26.4s, v26.4s, v31.4s
        sshl            v27.4s, v27.4s, v31.4s
        sqxtn           v26.4h, v26.4s
        sqxtn2          v26.8h, v27.4s
        sqxtun2         v24.16b, v26.8h
.endm

function ff_hevc_put_hevc_qpel_bi_w_h4_8_neon, export=1
        qpel_load_bi_w_1d
        load_qpel_filterb x16, x9
        sub             x2, x2, #3
1:      ldr             q16, [x2]
        ldr             d28, [x4]
        add             x2, x2, x3
        add             x4, x4, x10
        qpel_b_chunk8   v25, v16, v16
        mov             v26.16b, v29.16b
        smlal           v26.4s, v25.4h, v9.h[3]
        smlal           v26.4s, v28.4h, v9.h[2]
        sshl            v26.4s, v26.4s, v31.4s
        sqxtn           v26.4h, v26.4s
        sqxtun          v26.8b, v26.8h
        str             s26, [x0]
        add             x0, x0, x1
        subs            w5, w5, #1
        b.ne            1b
        qpel_bi_w_1d_ret
endfunc

function ff_hevc_put_hevc_qpel_bi_w_h6_8_neon, export=1
        qpel_load_bi_w_1d
        load_qpel_filterb x16, x9
        sub             x2, x2, #3
        sub             x1, x1, #4
1:      ldr             q16, [x2]
        add             x2, x2, x3
        qpel_b_chunk8   v25, v16, v16
        qpel_bi_w_post8 v25, x4, 0
        add             x4, x4, x10
        str             s25, [x0], #4
        st1             {v25.h}[2], [x0], x1
        subs            w5, w5, #1
        b.ne            1b
        qpel_bi_w_1d_ret
endfunc

function ff_hevc_put_hevc_qpel_bi_w_h8_8_neon, export=1
        qpel_load_bi_w_1d
        load_qpel_filterb x16, x9
        sub             x2, x2, #3
1:      ldr             q16, [x2]
        add             x2, x2, x3
        qpel_b_chunk8   v25, v16, v16
        qpel_bi_w_post8 v25, x4, 0
        add             x4, x4, x10
        str             d25, [x0]
        add             x0, x0, x1
        subs            w5, w5, #1
        b.ne            1b
        qpel_bi_w_1d_ret
endfunc

function ff_hevc_put_hevc_qpel_bi_w_h12_8_neon, export=1
        qpel_load_bi_w_1d
        load_qpel_filterb x16, x9
        sub             x2, x2, #3
1:      ldr             q16, [x2]
        ldr             s17, [x2, #16]
        add             x2, x2, x3
        qpel_b_chunk16  v25, v26, v16, v17
        mov             v24.16b, v25.16b
        mov             v25.16b, v26.16b
        qpel_bi_w_post16_tight x4, 0
        add             x4, x4, x10
        str             d24, [x0]
        add             x9, x0, #8
        st1             {v24.s}[2], [x9]
        add             x0, x0, x1
        subs            w5, w5, #1
        b.ne            1b
        qpel_bi_w_1d_ret
endfunc

function ff_hevc_put_hevc_qpel_bi_w_h16_8_neon, export=1
        qpel_load_bi_w_1d
        load_qpel_filterb x16, x9
        sub             x2, x2, #3
1:      ldr             q16, [x2]
        ldr             d17, [x2, #16]
        add             x2, x2, x3
        qpel_b_chunk16  v25, v26, v16, v17
        mov             v24.16b, v25.16b
        mov             v25.16b, v26.16b
        qpel_bi_w_post16_tight x4, 0
        add             x4, x4, x10
        str             q24, [x0]
        add             x0, x0, x1
        subs            w5, w5, #1
        b.ne            1b
        qpel_bi_w_1d_ret
endfunc

function ff_hevc_put_hevc_qpel_bi_w_h24_8_neon, export=1
        qpel_load_bi_w_1d
        load_qpel_filterb x16, x9
        sub             x2, x2, #3
1:      ldp             q16, q17, [x2]
        add             x2, x2, x3
        qpel_b_chunk16  v25, v26, v16, v17
        mov             v24.16b, v25.16b
        mov             v25.16b, v26.16b
        qpel_bi_w_post16_tight x4, 0
        str             q24, [x0]
        qpel_b_chunk8   v25, v17, v17
        qpel_bi_w_post8 v25, x4, 32
        str             d25, [x0, #16]
        add             x4, x4, x10
        add             x0, x0, x1
        subs            w5, w5, #1
        b.ne            1b
        qpel_bi_w_1d_ret
endfunc

function ff_hevc_put_hevc_qpel_bi_w_h32_8_neon, export=1
        qpel_load_bi_w_1d
        load_qpel_filterb x16, x9
        sub             x2, x2, #3
1:      ldp             q16, q17, [x2]
        qpel_b_chunk16  v25, v26, v16, v17
        mov             v24.16b, v25.16b
        mov             v25.16b, v26.16b
        qpel_bi_w_post16_tight x4, 0
        str             q24, [x0]
        ldr             d16, [x2, #32]
        add             x2, x2, x3
        qpel_b_chunk16  v25, v26, v17, v16
        mov             v24.16b, v25.16b
        mov             v25.16b, v26.16b
        qpel_bi_w_post16_tight x4, 32
        str             q24, [x0, #16]
        add             x4, x4, x10
        add             x0, x0, x1
        subs            w5, w5, #1
        b.ne            1b
        qpel_bi_w_1d_ret
endfunc

function ff_hevc_put_hevc_qpel_bi_w_h48_8_neon, export=1
        qpel_load_bi_w_1d
        load_qpel_filterb x16, x9
        sub             x2, x2, #3
1:      ldp             q16, q17, [x2]
        qpel_b_chunk16  v25, v26, v16, v17
        mov             v24.16b, v25.16b
        mov             v25.16b, v26.16b
        qpel_bi_w_post16_tight x4, 0
        str             q24, [x0]
        ldr             q16, [x2, #32]
        qpel_b_chunk16  v25, v26, v17, v16
        mov             v24.16b, v25.16b
        mov             v25.16b, v26.16b
        qpel_bi_w_post16_tight x4, 32
        str             q24, [x0, #16]
        ldr             d17, [x2, #48]
        add             x2, x2, x3
        qpel_b_chunk16  v25, v26, v16, v17
        mov             v24.16b, v25.16b
        mov             v25.16b, v26.16b
        qpel_bi_w_post16_tight x4, 64
        str             q24, [x0, #32]
        add             x4, x4, x10
        add             x0, x0, x1
        subs            w5, w5, #1
        b.ne            1b
        qpel_bi_w_1d_ret
endfunc

function ff_hevc_put_hevc_qpel_bi_w_h64_8_neon, export=1
        qpel_load_bi_w_1d
        load_qpel_filterb x16, x9
        sub             x2, x2, #3
1:      ldp             q16, q17, [x2]
        qpel_b_chunk16  v25, v26, v16, v17
        mov             v24.16b, v25.16b
        mov             v25.16b, v26.16b
        qpel_bi_w_post16_tight x4, 0
        str             q24, [x0]
        ldr             q16, [x2, #32]
        qpel_b_chunk16  v25, v26, v17, v16
        mov             v24.16b, v25.16b
        mov             v25.16b, v26.16b
        qpel_bi_w_post16_tight x4, 32
        str             q24, [x0, #16]
        ldr             q17, [x2, #48]
        qpel_b_chunk16  v25, v26, v16, v17
        mov             v24.16b, v25.16b
        mov             v25.16b, v26.16b
        qpel_bi_w_post16_tight x4, 64
        str             q24, [x0, #32]
        ldr             d16, [x2, #64]
        add             x2, x2, x3
        qpel_b_chunk16  v25, v26, v17, v16
        mov             v24.16b, v25.16b
        mov             v25.16b, v26.16b
        qpel_bi_w_post16_tight x4, 96
        str             q24, [x0, #48]
        add             x4, x4, x10
        add             x0, x0, x1
        subs            w5, w5, #1
        b.ne            1b
        qpel_bi_w_1d_ret
endfunc

// --- qpel_bi_w_v{4..64}_8_neon (8-row rolling uint8 ring in v16..v23) ---
.macro qpel_bi_w_v_preload sz
        ldr             \sz\()16, [x2]
        add             x2, x2, x3
        ldr             \sz\()17, [x2]
        add             x2, x2, x3
        ldr             \sz\()18, [x2]
        add             x2, x2, x3
        ldr             \sz\()19, [x2]
        add             x2, x2, x3
        ldr             \sz\()20, [x2]
        add             x2, x2, x3
        ldr             \sz\()21, [x2]
        add             x2, x2, x3
        ldr             \sz\()22, [x2]
        add             x2, x2, x3
.endm

.macro qpel_bi_w_v4_step tmp, s0, s1, s2, s3, s4, s5, s6, s7
        ldr             s\tmp, [x2]
        ldr             d28, [x4]
        add             x2, x2, x3
        add             x4, x4, x10
        calc_qpelb      v24, \s0, \s1, \s2, \s3, \s4, \s5, \s6, \s7
        mov             v26.16b, v29.16b
        smlal           v26.4s, v24.4h, v9.h[3]
        smlal           v26.4s, v28.4h, v9.h[2]
        sshl            v26.4s, v26.4s, v31.4s
        sqxtn           v26.4h, v26.4s
        sqxtun          v26.8b, v26.8h
        str             s26, [x0]
        add             x0, x0, x1
        subs            w5, w5, #1
.endm

.macro qpel_bi_w_v8_step tmp, s0, s1, s2, s3, s4, s5, s6, s7, is6=0
        ldr             d\tmp, [x2]
        add             x2, x2, x3
        calc_qpelb      v24, \s0, \s1, \s2, \s3, \s4, \s5, \s6, \s7
        qpel_bi_w_post8 v24, x4, 0
        add             x4, x4, x10
  .if \is6
        str             s24, [x0], #4
        st1             {v24.h}[2], [x0], x1
  .else
        str             d24, [x0]
        add             x0, x0, x1
  .endif
        subs            w5, w5, #1
.endm

.macro qpel_bi_w_v16_step tmp, s0, s1, s2, s3, s4, s5, s6, s7, is12=0
        ldr             q\tmp, [x2]
        add             x2, x2, x3
        calc_qpelb      v24, \s0, \s1, \s2, \s3, \s4, \s5, \s6, \s7
        calc_qpelb2     v25, \s0, \s1, \s2, \s3, \s4, \s5, \s6, \s7
        qpel_bi_w_post16_tight x4, 0
        add             x4, x4, x10
  .if \is12
        str             d24, [x0]
        add             x9, x0, #8
        st1             {v24.s}[2], [x9]
  .else
        str             q24, [x0]
  .endif
        add             x0, x0, x1
        subs            w5, w5, #1
.endm

.macro qpel_bi_w_v_ring8 step_op, flag=0
1:      \step_op 23, v16, v17, v18, v19, v20, v21, v22, v23, \flag
        b.eq            2f
        \step_op 16, v17, v18, v19, v20, v21, v22, v23, v16, \flag
        b.eq            2f
        \step_op 17, v18, v19, v20, v21, v22, v23, v16, v17, \flag
        b.eq            2f
        \step_op 18, v19, v20, v21, v22, v23, v16, v17, v18, \flag
        b.eq            2f
        \step_op 19, v20, v21, v22, v23, v16, v17, v18, v19, \flag
        b.eq            2f
        \step_op 20, v21, v22, v23, v16, v17, v18, v19, v20, \flag
        b.eq            2f
        \step_op 21, v22, v23, v16, v17, v18, v19, v20, v21, \flag
        b.eq            2f
        \step_op 22, v23, v16, v17, v18, v19, v20, v21, v22, \flag
        b.ne            1b
2:
.endm

function ff_hevc_put_hevc_qpel_bi_w_v4_8_neon, export=1
        qpel_load_bi_w_1d
        load_qpel_filterb x17, x9
        sub             x2, x2, x3, lsl #1
        sub             x2, x2, x3
        qpel_bi_w_v_preload s
1:      qpel_bi_w_v4_step 23, v16, v17, v18, v19, v20, v21, v22, v23
        b.eq            2f
        qpel_bi_w_v4_step 16, v17, v18, v19, v20, v21, v22, v23, v16
        b.eq            2f
        qpel_bi_w_v4_step 17, v18, v19, v20, v21, v22, v23, v16, v17
        b.eq            2f
        qpel_bi_w_v4_step 18, v19, v20, v21, v22, v23, v16, v17, v18
        b.eq            2f
        qpel_bi_w_v4_step 19, v20, v21, v22, v23, v16, v17, v18, v19
        b.eq            2f
        qpel_bi_w_v4_step 20, v21, v22, v23, v16, v17, v18, v19, v20
        b.eq            2f
        qpel_bi_w_v4_step 21, v22, v23, v16, v17, v18, v19, v20, v21
        b.eq            2f
        qpel_bi_w_v4_step 22, v23, v16, v17, v18, v19, v20, v21, v22
        b.ne            1b
2:      qpel_bi_w_1d_ret
endfunc

function ff_hevc_put_hevc_qpel_bi_w_v6_8_neon, export=1
        qpel_load_bi_w_1d
        load_qpel_filterb x17, x9
        sub             x2, x2, x3, lsl #1
        sub             x2, x2, x3
        sub             x1, x1, #4
        qpel_bi_w_v_preload d
        qpel_bi_w_v_ring8 qpel_bi_w_v8_step, 1
        qpel_bi_w_1d_ret
endfunc

function ff_hevc_put_hevc_qpel_bi_w_v8_8_neon, export=1
        qpel_load_bi_w_1d
        load_qpel_filterb x17, x9
        sub             x2, x2, x3, lsl #1
        sub             x2, x2, x3
        qpel_bi_w_v_preload d
        qpel_bi_w_v_ring8 qpel_bi_w_v8_step, 0
        qpel_bi_w_1d_ret
endfunc

function ff_hevc_put_hevc_qpel_bi_w_v12_8_neon, export=1
        qpel_load_bi_w_1d
        load_qpel_filterb x17, x9
        sub             x2, x2, x3, lsl #1
        sub             x2, x2, x3
        qpel_bi_w_v_preload q
        qpel_bi_w_v_ring8 qpel_bi_w_v16_step, 1
        qpel_bi_w_1d_ret
endfunc

function ff_hevc_put_hevc_qpel_bi_w_v16_8_neon, export=1
        qpel_load_bi_w_1d
        load_qpel_filterb x17, x9
        sub             x2, x2, x3, lsl #1
        sub             x2, x2, x3
        qpel_bi_w_v_preload q
        qpel_bi_w_v_ring8 qpel_bi_w_v16_step, 0
        qpel_bi_w_1d_ret
endfunc

function ff_hevc_put_hevc_qpel_bi_w_v24_8_neon, export=1
        qpel_load_bi_w_1d
        load_qpel_filterb x17, x9
        sub             x2, x2, x3, lsl #1
        sub             x2, x2, x3
        mov             w12, w5
        mov             x13, x0
        mov             x14, x2
        mov             x15, x4
        qpel_bi_w_v_preload q
        qpel_bi_w_v_ring8 qpel_bi_w_v16_step, 0
        add             x0, x13, #16
        add             x2, x14, #16
        add             x4, x15, #32
        mov             w5, w12
        qpel_bi_w_v_preload d
        qpel_bi_w_v_ring8 qpel_bi_w_v8_step, 0
        qpel_bi_w_1d_ret
endfunc

.irp w, 32, 48, 64
function ff_hevc_put_hevc_qpel_bi_w_v\w\()_8_neon, export=1
        qpel_load_bi_w_1d
        load_qpel_filterb x17, x9
        sub             x2, x2, x3, lsl #1
        sub             x2, x2, x3
        mov             w12, w5
        mov             x13, x0
        mov             x14, x2
        mov             x15, x4
        mov             w11, #(\w / 16)
3:      mov             x0, x13
        mov             x2, x14
        mov             x4, x15
        mov             w5, w12
        qpel_bi_w_v_preload q
        qpel_bi_w_v_ring8 qpel_bi_w_v16_step, 0
        add             x13, x13, #16
        add             x14, x14, #16
        add             x15, x15, #32
        subs            w11, w11, #1
        b.ne            3b
        qpel_bi_w_1d_ret
endfunc
.endr

// =============================================================================
// 3. I8MM usmmla 1D Horizontal QPEL (HEVC put/uni/bi/uni_w/bi_w + VVC 4..128)
// =============================================================================
const qpel_usmmla_tables, align=4
        // +0:  idx0 (v1): px 0..3 from [src]       ([s0..s7 | s2..s9])
        .byte  0,  1,  2,  3,  4,  5,  6,  7,  2,  3,  4,  5,  6,  7,  8,  9
        // +16: idx1 (v2): px 4..7 from [src]       ([s4..s11 | s6..s13])
        .byte  4,  5,  6,  7,  8,  9, 10, 11,  6,  7,  8,  9, 10, 11, 12, 13
        // +32: idx2 (v4): px 8..11 from [src,#7]   ([s8..s15 | s10..s17])
        .byte  1,  2,  3,  4,  5,  6,  7,  8,  3,  4,  5,  6,  7,  8,  9, 10
        // +48: idx3 (v5): px 12..15 from [src,#7]  ([s12..s19 | s14..s21])
        .byte  5,  6,  7,  8,  9, 10, 11, 12,  7,  8,  9, 10, 11, 12, 13, 14
        // +64: flt_shuf: [f0..f7 | 0, f0..f6]
        .byte  0,  1,  2,  3,  4,  5,  6,  7, 16,  0,  1,  2,  3,  4,  5,  6
endconst

#if HAVE_I8MM
ENABLE_I8MM

.macro qpel_usmmla_setup freg, tmp, is_vvc=0
        movrel          \tmp, qpel_usmmla_tables
        ldp             q1, q2, [\tmp]
        ldp             q4, q5, [\tmp, #32]
        ldr             q6, [\tmp, #64]
  .if \is_vvc
        ldr             d0, [\freg]
        ldrsb           w8, [\freg, #7]
        lsl             w8, w8, #16
        dup             v3.4s, w8
  .else
        movrel          \tmp, qpel_filters
        add             \tmp, \tmp, \freg, lsl #3
        ldr             d0, [\tmp]
        ldrsb           w8, [\tmp, #7]
        neg             w8, w8
        lsl             w8, w8, #8
        dup             v3.8h, w8
  .endif
        tbl             v0.16b, {v0.16b}, v6.16b
.endm

// Parameterized temp regs (t0..t3, default 24..27 for 1D & narrow HV; 12..15 for wide HV!)
.macro qpel_usmmla_row4 d_lo, sptr, is_vvc=0, t0=24, t1=25, t2=26
        ldr             q\t0, [\sptr]
        tbl             v\t2\().16b, {v\t0\().16b}, v1.16b
        ext             v\t1\().16b, v\t0\().16b, v\t0\().16b, #7
        movi            \d_lo\().16b, #0
        usmmla          \d_lo\().4s, v\t2\().16b, v0.16b
        xtn             \d_lo\().4h, \d_lo\().4s
  .if \is_vvc
        uxtl            v6.8h, v\t1\().8b
        mla             \d_lo\().4h, v6.4h, v3.4h
  .else
        umlsl           \d_lo\().8h, v\t1\().8b, v3.8b
  .endif
.endm

.macro qpel_usmmla_row8 d_lo, sptr, is_vvc=0, t0=24, t1=25, t2=26, t3=27
        ldr             q\t0, [\sptr]
        tbl             v\t2\().16b, {v\t0\().16b}, v1.16b
        tbl             v\t3\().16b, {v\t0\().16b}, v2.16b
        ext             v\t1\().16b, v\t0\().16b, v\t0\().16b, #7
        movi            \d_lo\().16b, #0
        movi            v\t0\().16b, #0
        usmmla          \d_lo\().4s, v\t2\().16b, v0.16b
        usmmla          v\t0\().4s, v\t3\().16b, v0.16b
        xtn             \d_lo\().4h, \d_lo\().4s
        xtn2            \d_lo\().8h, v\t0\().4s
  .if \is_vvc
        uxtl            v6.8h, v\t1\().8b
        mla             \d_lo\().8h, v6.8h, v3.8h
  .else
        umlsl           \d_lo\().8h, v\t1\().8b, v3.8b
  .endif
.endm

.macro qpel_usmmla_row12 d_lo, d_hi, sptr, is_vvc=0, t0=24, t1=25, t2=26, t3=27
        ldr             q\t0, [\sptr]
        ldr             s\t1, [\sptr, #16]
        tbl             v\t2\().16b, {v\t0\().16b}, v1.16b
        tbl             v\t3\().16b, {v\t0\().16b}, v2.16b
        ext             v\t1\().16b, v\t0\().16b, v\t1\().16b, #7
        tbl             v6.16b,  {v\t1\().16b}, v4.16b
        movi            \d_lo\().16b, #0
        movi            v\t0\().16b, #0
        movi            \d_hi\().16b, #0
        usmmla          \d_lo\().4s, v\t2\().16b, v0.16b
        usmmla          v\t0\().4s, v\t3\().16b, v0.16b
        usmmla          \d_hi\().4s, v6.16b, v0.16b
        xtn             \d_lo\().4h, \d_lo\().4s
        xtn2            \d_lo\().8h, v\t0\().4s
        xtn             \d_hi\().4h, \d_hi\().4s
  .if \is_vvc
        uxtl            v6.8h, v\t1\().8b
        uxtl2           v7.8h, v\t1\().16b
        mla             \d_lo\().8h, v6.8h, v3.8h
        mla             \d_hi\().4h, v7.4h, v3.4h
  .else
        umlsl           \d_lo\().8h, v\t1\().8b,  v3.8b
        umlsl2          \d_hi\().8h, v\t1\().16b, v3.16b
  .endif
.endm

.macro qpel_usmmla_row16 d_lo, d_hi, sptr, off=0, is_vvc=0, t0=24, t1=25, t2=26, t3=27
        ldr             q\t0, [\sptr, #\off]
        ldr             q\t1, [\sptr, #(\off + 7)]
        tbl             v\t2\().16b, {v\t0\().16b}, v1.16b
        tbl             v\t3\().16b, {v\t0\().16b}, v2.16b
        tbl             v6.16b,  {v\t1\().16b}, v4.16b
        tbl             v7.16b,  {v\t1\().16b}, v5.16b
        movi            \d_lo\().16b, #0
        movi            v\t0\().16b, #0
        movi            \d_hi\().16b, #0
        usmmla          \d_lo\().4s, v\t2\().16b, v0.16b
        usmmla          v\t0\().4s, v\t3\().16b, v0.16b
        movi            v\t2\().16b, #0
        usmmla          \d_hi\().4s, v6.16b, v0.16b
        usmmla          v\t2\().4s, v7.16b, v0.16b
        xtn             \d_lo\().4h, \d_lo\().4s
        xtn2            \d_lo\().8h, v\t0\().4s
        xtn             \d_hi\().4h, \d_hi\().4s
        xtn2            \d_hi\().8h, v\t2\().4s
  .if \is_vvc
        uxtl            v6.8h, v\t1\().8b
        uxtl2           v7.8h, v\t1\().16b
        mla             \d_lo\().8h, v6.8h, v3.8h
        mla             \d_hi\().8h, v7.8h, v3.8h
  .else
        umlsl           \d_lo\().8h, v\t1\().8b,  v3.8b
        umlsl2          \d_hi\().8h, v\t1\().16b, v3.16b
  .endif
.endm

.macro qpel_i8mm_h_store16 mode, doff, s2off=0
  .ifc \mode, put
        stp             q16, q17, [x0, #\doff]
  .endif
  .ifc \mode, uni
        sqrshrun        v16.8b,  v16.8h, #6
        sqrshrun2       v16.16b, v17.8h, #6
        str             q16, [x0, #\doff]
  .endif
  .ifc \mode, bi
        ldp             q20, q21, [x4, #\s2off]
        sqadd           v16.8h, v16.8h, v20.8h
        sqadd           v17.8h, v17.8h, v21.8h
        sqrshrun        v16.8b,  v16.8h, #7
        sqrshrun2       v16.16b, v17.8h, #7
        str             q16, [x0, #\doff]
  .endif
  .ifc \mode, uni_w
        qpel_uni_w_post16 v16, v17, v16
        str             q16, [x0, #\doff]
  .endif
  .ifc \mode, bi_w
        mov             v24.16b, v16.16b
        mov             v25.16b, v17.16b
        qpel_bi_w_post16_tight x4, \s2off
        str             q24, [x0, #\doff]
  .endif
.endm

.macro qpel_i8mm_h_prologue mode, is_vvc=0
  .ifc \mode, put
        qpel_usmmla_setup x4, x9, is_vvc=\is_vvc
        mov             w5, w3
        mov             x3, x2
        sub             x2, x1, #3
    .if \is_vvc
        mov             x1, #(VVC_MAX_PB_SIZE * 2)
    .else
        mov             x1, #(HEVC_MAX_PB_SIZE * 2)
    .endif
  .endif
  .ifc \mode, uni
        qpel_usmmla_setup x5, x9, is_vvc=0
        mov             w5, w4
        sub             x2, x2, #3
  .endif
  .ifc \mode, bi
        qpel_usmmla_setup x6, x9, is_vvc=0
        sub             x2, x2, #3
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
  .endif
  .ifc \mode, uni_w
        ldr             x12, [sp]
        qpel_usmmla_setup x12, x9, is_vvc=0
        sub             x2, x2, #3
        mov             w10, #-6
        sub             w10, w10, w5
        dup             v30.8h, w6
        dup             v29.4s, w7
        dup             v31.4s, w10
        mov             w5, w4
  .endif
  .ifc \mode, bi_w
        qpel_load_bi_w_1d
        qpel_usmmla_setup x16, x9, is_vvc=0
        sub             x2, x2, #3
  .endif
.endm

.macro emit_qpel_h_i8mm mode, fn_prefix, w, is_vvc=0
function \fn_prefix\()\w\()_8_neon_i8mm, export=1
        qpel_i8mm_h_prologue \mode, \is_vvc
1:
  .if \w == 4
        qpel_usmmla_row4 v16, x2, \is_vvc
        add             x2, x2, x3
    .ifc \mode, put
        str             d16, [x0]
    .endif
    .ifc \mode, uni
        sqrshrun        v16.8b, v16.8h, #6
        str             s16, [x0]
    .endif
    .ifc \mode, bi
        ldr             d20, [x4]
        add             x4, x4, x10
        sqadd           v16.4h, v16.4h, v20.4h
        sqrshrun        v16.8b, v16.8h, #7
        str             s16, [x0]
    .endif
    .ifc \mode, uni_w
        smull           v27.4s, v16.4h, v30.4h
        sqrshl          v27.4s, v27.4s, v31.4s
        sqadd           v27.4s, v27.4s, v29.4s
        sqxtn           v27.4h, v27.4s
        sqxtun          v27.8b, v27.8h
        str             s27, [x0]
    .endif
    .ifc \mode, bi_w
        ldr             d28, [x4]
        add             x4, x4, x10
        mov             v26.16b, v29.16b
        smlal           v26.4s, v16.4h, v9.h[3]
        smlal           v26.4s, v28.4h, v9.h[2]
        sshl            v26.4s, v26.4s, v31.4s
        sqxtn           v26.4h, v26.4s
        sqxtun          v26.8b, v26.8h
        str             s26, [x0]
    .endif
  .elseif \w == 6
        qpel_usmmla_row8 v16, x2, \is_vvc
        add             x2, x2, x3
    .ifc \mode, put
        str             d16, [x0]
        add             x9, x0, #8
        st1             {v16.s}[2], [x9]
    .endif
    .ifc \mode, uni
        sqrshrun        v16.8b, v16.8h, #6
        str             s16, [x0]
        add             x9, x0, #4
        st1             {v16.h}[2], [x9]
    .endif
    .ifc \mode, bi
        ldr             q20, [x4]
        add             x4, x4, x10
        sqadd           v16.8h, v16.8h, v20.8h
        sqrshrun        v16.8b, v16.8h, #7
        str             s16, [x0]
        add             x9, x0, #4
        st1             {v16.h}[2], [x9]
    .endif
    .ifc \mode, uni_w
        qpel_uni_w_post8 v16
        str             s16, [x0]
        add             x9, x0, #4
        st1             {v16.h}[2], [x9]
    .endif
    .ifc \mode, bi_w
        qpel_bi_w_post8 v16, x4, 0
        add             x4, x4, x10
        str             s16, [x0]
        add             x9, x0, #4
        st1             {v16.h}[2], [x9]
    .endif
  .elseif \w == 8
        qpel_usmmla_row8 v16, x2, \is_vvc
        add             x2, x2, x3
    .ifc \mode, put
        str             q16, [x0]
    .endif
    .ifc \mode, uni
        sqrshrun        v16.8b, v16.8h, #6
        str             d16, [x0]
    .endif
    .ifc \mode, bi
        ldr             q20, [x4]
        add             x4, x4, x10
        sqadd           v16.8h, v16.8h, v20.8h
        sqrshrun        v16.8b, v16.8h, #7
        str             d16, [x0]
    .endif
    .ifc \mode, uni_w
        qpel_uni_w_post8 v16
        str             d16, [x0]
    .endif
    .ifc \mode, bi_w
        qpel_bi_w_post8 v16, x4, 0
        add             x4, x4, x10
        str             d16, [x0]
    .endif
  .elseif \w == 12
        qpel_usmmla_row12 v16, v17, x2, \is_vvc
        add             x2, x2, x3
    .ifc \mode, put
        str             q16, [x0]
        str             d17, [x0, #16]
    .endif
    .ifc \mode, uni
        sqrshrun        v16.8b, v16.8h, #6
        sqrshrun        v17.8b, v17.8h, #6
        str             d16, [x0]
        str             s17, [x0, #8]
    .endif
    .ifc \mode, bi
        ldr             q20, [x4]
        ldr             d21, [x4, #16]
        add             x4, x4, x10
        sqadd           v16.8h, v16.8h, v20.8h
        sqadd           v17.4h, v17.4h, v21.4h
        sqrshrun        v16.8b, v16.8h, #7
        sqrshrun        v17.8b, v17.8h, #7
        str             d16, [x0]
        str             s17, [x0, #8]
    .endif
    .ifc \mode, uni_w
        qpel_uni_w_post16 v16, v17, v16
        str             d16, [x0]
        add             x9, x0, #8
        st1             {v16.s}[2], [x9]
    .endif
    .ifc \mode, bi_w
        mov             v24.16b, v16.16b
        mov             v25.16b, v17.16b
        qpel_bi_w_post16_tight x4, 0
        add             x4, x4, x10
        str             d24, [x0]
        add             x9, x0, #8
        st1             {v24.s}[2], [x9]
    .endif
  .elseif \w == 16
        qpel_usmmla_row16 v16, v17, x2, 0, \is_vvc
        add             x2, x2, x3
        qpel_i8mm_h_store16 \mode, 0, 0
    .ifc \mode, bi
        add             x4, x4, x10
    .endif
    .ifc \mode, bi_w
        add             x4, x4, x10
    .endif
  .elseif \w == 24
        qpel_usmmla_row16 v16, v17, x2, 0, \is_vvc
        qpel_i8mm_h_store16 \mode, 0, 0
        add             x11, x2, #16
        qpel_usmmla_row8 v16, x11, \is_vvc
        add             x2, x2, x3
    .ifc \mode, put
        str             q16, [x0, #32]
    .endif
    .ifc \mode, uni
        sqrshrun        v16.8b, v16.8h, #6
        str             d16, [x0, #16]
    .endif
    .ifc \mode, bi
        ldr             q20, [x4, #32]
        add             x4, x4, x10
        sqadd           v16.8h, v16.8h, v20.8h
        sqrshrun        v16.8b, v16.8h, #7
        str             d16, [x0, #16]
    .endif
    .ifc \mode, uni_w
        qpel_uni_w_post8 v16
        str             d16, [x0, #16]
    .endif
    .ifc \mode, bi_w
        qpel_bi_w_post8 v16, x4, 32
        add             x4, x4, x10
        str             d16, [x0, #16]
    .endif
  .elseif \w == 32
        qpel_usmmla_row16 v16, v17, x2, 0, \is_vvc
        qpel_i8mm_h_store16 \mode, 0, 0
        qpel_usmmla_row16 v16, v17, x2, 16, \is_vvc
        add             x2, x2, x3
    .ifc \mode, put
        qpel_i8mm_h_store16 \mode, 32, 0
    .else
        qpel_i8mm_h_store16 \mode, 16, 32
    .endif
    .ifc \mode, bi
        add             x4, x4, x10
    .endif
    .ifc \mode, bi_w
        add             x4, x4, x10
    .endif
  .elseif \w == 48
        qpel_usmmla_row16 v16, v17, x2, 0, \is_vvc
        qpel_i8mm_h_store16 \mode, 0, 0
        qpel_usmmla_row16 v16, v17, x2, 16, \is_vvc
    .ifc \mode, put
        qpel_i8mm_h_store16 \mode, 32, 0
    .else
        qpel_i8mm_h_store16 \mode, 16, 32
    .endif
        qpel_usmmla_row16 v16, v17, x2, 32, \is_vvc
        add             x2, x2, x3
    .ifc \mode, put
        qpel_i8mm_h_store16 \mode, 64, 0
    .else
        qpel_i8mm_h_store16 \mode, 32, 64
    .endif
    .ifc \mode, bi
        add             x4, x4, x10
    .endif
    .ifc \mode, bi_w
        add             x4, x4, x10
    .endif
  .elseif \w == 64
        qpel_usmmla_row16 v16, v17, x2, 0, \is_vvc
        qpel_i8mm_h_store16 \mode, 0, 0
        qpel_usmmla_row16 v16, v17, x2, 16, \is_vvc
    .ifc \mode, put
        qpel_i8mm_h_store16 \mode, 32, 0
    .else
        qpel_i8mm_h_store16 \mode, 16, 32
    .endif
        qpel_usmmla_row16 v16, v17, x2, 32, \is_vvc
    .ifc \mode, put
        qpel_i8mm_h_store16 \mode, 64, 0
    .else
        qpel_i8mm_h_store16 \mode, 32, 64
    .endif
        qpel_usmmla_row16 v16, v17, x2, 48, \is_vvc
        add             x2, x2, x3
    .ifc \mode, put
        qpel_i8mm_h_store16 \mode, 96, 0
    .else
        qpel_i8mm_h_store16 \mode, 48, 96
    .endif
    .ifc \mode, bi
        add             x4, x4, x10
    .endif
    .ifc \mode, bi_w
        add             x4, x4, x10
    .endif
  .else
        qpel_usmmla_row16 v16, v17, x2, 0, 1
        stp             q16, q17, [x0, #0]
        qpel_usmmla_row16 v16, v17, x2, 16, 1
        stp             q16, q17, [x0, #32]
        qpel_usmmla_row16 v16, v17, x2, 32, 1
        stp             q16, q17, [x0, #64]
        qpel_usmmla_row16 v16, v17, x2, 48, 1
        stp             q16, q17, [x0, #96]
        qpel_usmmla_row16 v16, v17, x2, 64, 1
        stp             q16, q17, [x0, #128]
        qpel_usmmla_row16 v16, v17, x2, 80, 1
        stp             q16, q17, [x0, #160]
        qpel_usmmla_row16 v16, v17, x2, 96, 1
        stp             q16, q17, [x0, #192]
        qpel_usmmla_row16 v16, v17, x2, 112, 1
        add             x2, x2, x3
        stp             q16, q17, [x0, #224]
  .endif
        add             x0, x0, x1
        subs            w5, w5, #1
        b.ne            1b
  .ifc \mode, bi_w
        qpel_bi_w_1d_ret
  .else
        ret
  .endif
endfunc
.endm

.irp w, 4, 6, 8, 12, 16, 24, 32, 48, 64
emit_qpel_h_i8mm put,   ff_hevc_put_hevc_qpel_h,       \w, 0
emit_qpel_h_i8mm uni,   ff_hevc_put_hevc_qpel_uni_h,   \w, 0
emit_qpel_h_i8mm bi,    ff_hevc_put_hevc_qpel_bi_h,    \w, 0
emit_qpel_h_i8mm uni_w, ff_hevc_put_hevc_qpel_uni_w_h, \w, 0
emit_qpel_h_i8mm bi_w,  ff_hevc_put_hevc_qpel_bi_w_h,  \w, 0
.endr

.irp w, 4, 8, 16, 32, 64, 128
emit_qpel_h_i8mm put,   ff_vvc_put_qpel_h,             \w, 1
.endr

DISABLE_I8MM
#endif // HAVE_I8MM

// =============================================================================
// 4. Fused Single-Pass Rolling-Window 2D QPEL HV (NEON & I8MM, HEVC & VVC)
//    Register layout (100% legal ARM64 indexed smull/smlal Rm in v0..v15!):
//      v0..v7  : H filter / usmmla tables (v6,v7 temps in i8mm; v1..v7 temps in vvc neon)
//      v8      : V filter (int16x8, Rm <= v15!)
//      v9      : wx (v9.s[0]=wx1, v9.h[2]=wx0, v9.h[3]=wx1, Rm <= v15!)
//      v10     : ox / bi_w_offset (wide)  |  v29 (narrow)
//      v11     : -shift           (wide)  |  v31 (narrow)
//      v12..15 : 4 temps          (wide)  |  v24..27 (narrow)
//      v16..31 : 8-row x 2-reg ring (wide) | v16..23: 8-row ring (narrow)
//    Narrow (w<=8) saves ONLY d8..d9 (16B)! Wide (w>=12) saves d8..d15 (64B)!
// =============================================================================

.macro qpel_hv_h_row isa, codec, width, d_lo, d_hi=v15, t0=12, t1=13, t2=14, t3=15
  .ifc \isa, i8mm
    .ifc \codec, vvc
      .if \width == 4
        qpel_usmmla_row4  \d_lo, x2, 1, \t0, \t1, \t2
      .elseif \width == 8
        qpel_usmmla_row8  \d_lo, x2, 1, \t0, \t1, \t2, \t3
      .else
        qpel_usmmla_row16 \d_lo, \d_hi, x2, 0, 1, \t0, \t1, \t2, \t3
      .endif
    .else
      .if \width == 4
        qpel_usmmla_row4  \d_lo, x2, 0, \t0, \t1, \t2
      .elseif \width == 8
        qpel_usmmla_row8  \d_lo, x2, 0, \t0, \t1, \t2, \t3
      .elseif \width == 12
        qpel_usmmla_row12 \d_lo, \d_hi, x2, 0, \t0, \t1, \t2, \t3
      .else
        qpel_usmmla_row16 \d_lo, \d_hi, x2, 0, 0, \t0, \t1, \t2, \t3
      .endif
    .endif
        add             x2, x2, x3
  .else
    .ifc \codec, vvc
      .if \width == 4
        ldr             q\t0, [x2]
        add             x2, x2, x3
        uxtl            v1.8h, v\t0\().8b
        uxtl2           v2.8h, v\t0\().16b
        mul             \d_lo\().4h, v1.4h, v0.h[0]
        .irpc i, 1234567
        ext             v\t2\().16b, v1.16b, v2.16b, #(2*\i)
        mla             \d_lo\().4h, v\t2\().4h, v0.h[\i]
        .endr
      .elseif \width == 8
        ldr             q\t0, [x2]
        add             x2, x2, x3
        uxtl            v1.8h, v\t0\().8b
        uxtl2           v2.8h, v\t0\().16b
        mul             \d_lo\().8h, v1.8h, v0.h[0]
        .irpc i, 1234567
        ext             v\t2\().16b, v1.16b, v2.16b, #(2*\i)
        mla             \d_lo\().8h, v\t2\().8h, v0.h[\i]
        .endr
      .else
        ldr             q\t0, [x2]
        ldr             d\t1, [x2, #16]
        add             x2, x2, x3
        uxtl            v1.8h, v\t0\().8b
        uxtl2           v2.8h, v\t0\().16b
        uxtl            v3.8h, v\t1\().8b
        mul             \d_lo\().8h, v1.8h, v0.h[0]
        mul             \d_hi\().8h, v2.8h, v0.h[0]
        .irpc i, 1234567
        ext             v\t2\().16b, v1.16b, v2.16b, #(2*\i)
        ext             v\t3\().16b, v2.16b, v3.16b, #(2*\i)
        mla             \d_lo\().8h, v\t2\().8h, v0.h[\i]
        mla             \d_hi\().8h, v\t3\().8h, v0.h[\i]
        .endr
      .endif
    .else
      .if \width <= 8
        ldr             q\t0, [x2]
        add             x2, x2, x3
        ext             v\t2\().16b, v\t0\().16b, v\t0\().16b, #1
        ext             v\t3\().16b, v\t0\().16b, v\t0\().16b, #2
        umull           \d_lo\().8h, v\t2\().8b, v1.8b
        umlsl           \d_lo\().8h, v\t0\().8b, v0.8b
        umlsl           \d_lo\().8h, v\t3\().8b, v2.8b
        ext             v\t2\().16b, v\t0\().16b, v\t0\().16b, #3
        ext             v\t3\().16b, v\t0\().16b, v\t0\().16b, #4
        umlal           \d_lo\().8h, v\t2\().8b, v3.8b
        umlal           \d_lo\().8h, v\t3\().8b, v4.8b
        ext             v\t2\().16b, v\t0\().16b, v\t0\().16b, #5
        ext             v\t3\().16b, v\t0\().16b, v\t0\().16b, #6
        umlsl           \d_lo\().8h, v\t2\().8b, v5.8b
        umlal           \d_lo\().8h, v\t3\().8b, v6.8b
        ext             v\t2\().16b, v\t0\().16b, v\t0\().16b, #7
        umlsl           \d_lo\().8h, v\t2\().8b, v7.8b
      .else
        ldr             q\t0, [x2]
        .if \width == 12
        ldr             s\t1, [x2, #16]
        .else
        ldr             d\t1, [x2, #16]
        .endif
        add             x2, x2, x3
        ext             v\t2\().16b, v\t0\().16b, v\t1\().16b, #1
        ext             v\t3\().16b, v\t0\().16b, v\t1\().16b, #2
        umull           \d_lo\().8h, v\t2\().8b,  v1.8b
        umull2          \d_hi\().8h, v\t2\().16b, v1.16b
        umlsl           \d_lo\().8h, v\t0\().8b,  v0.8b
        umlsl2          \d_hi\().8h, v\t0\().16b, v0.16b
        umlsl           \d_lo\().8h, v\t3\().8b,  v2.8b
        umlsl2          \d_hi\().8h, v\t3\().16b, v2.16b
        ext             v\t2\().16b, v\t0\().16b, v\t1\().16b, #3
        ext             v\t3\().16b, v\t0\().16b, v\t1\().16b, #4
        umlal           \d_lo\().8h, v\t2\().8b,  v3.8b
        umlal2          \d_hi\().8h, v\t2\().16b, v3.16b
        umlal           \d_lo\().8h, v\t3\().8b,  v4.8b
        umlal2          \d_hi\().8h, v\t3\().16b, v4.16b
        ext             v\t2\().16b, v\t0\().16b, v\t1\().16b, #5
        ext             v\t3\().16b, v\t0\().16b, v\t1\().16b, #6
        umlsl           \d_lo\().8h, v\t2\().8b,  v5.8b
        umlsl2          \d_hi\().8h, v\t2\().16b, v5.16b
        umlal           \d_lo\().8h, v\t3\().8b,  v6.8b
        umlal2          \d_hi\().8h, v\t3\().16b, v6.16b
        ext             v\t2\().16b, v\t0\().16b, v\t1\().16b, #7
        umlsl           \d_lo\().8h, v\t2\().8b,  v7.8b
        umlsl2          \d_hi\().8h, v\t2\().16b, v7.16b
      .endif
    .endif
  .endif
.endm

// Vertical 8-tap filter on 4px -> v\a0.4s (using v8.h[0..7]!)
.macro qpel_v8tap_4s a0, r0, r1, r2, r3, r4, r5, r6, r7
        smull           v\a0\().4s, \r0\().4h, v8.h[0]
        smlal           v\a0\().4s, \r1\().4h, v8.h[1]
        smlal           v\a0\().4s, \r2\().4h, v8.h[2]
        smlal           v\a0\().4s, \r3\().4h, v8.h[3]
        smlal           v\a0\().4s, \r4\().4h, v8.h[4]
        smlal           v\a0\().4s, \r5\().4h, v8.h[5]
        smlal           v\a0\().4s, \r6\().4h, v8.h[6]
        smlal           v\a0\().4s, \r7\().4h, v8.h[7]
.endm

// Vertical 8-tap filter on 8px -> v\a0.4s (lo4), v\a1.4s (hi4) (using v8.h[0..7]!)
.macro qpel_v8tap_8s a0, a1, r0, r1, r2, r3, r4, r5, r6, r7
        smull           v\a0\().4s, \r0\().4h, v8.h[0]
        smull2          v\a1\().4s, \r0\().8h, v8.h[0]
        smlal           v\a0\().4s, \r1\().4h, v8.h[1]
        smlal2          v\a1\().4s, \r1\().8h, v8.h[1]
        smlal           v\a0\().4s, \r2\().4h, v8.h[2]
        smlal2          v\a1\().4s, \r2\().8h, v8.h[2]
        smlal           v\a0\().4s, \r3\().4h, v8.h[3]
        smlal2          v\a1\().4s, \r3\().8h, v8.h[3]
        smlal           v\a0\().4s, \r4\().4h, v8.h[4]
        smlal2          v\a1\().4s, \r4\().8h, v8.h[4]
        smlal           v\a0\().4s, \r5\().4h, v8.h[5]
        smlal2          v\a1\().4s, \r5\().8h, v8.h[5]
        smlal           v\a0\().4s, \r6\().4h, v8.h[6]
        smlal2          v\a1\().4s, \r6\().8h, v8.h[6]
        smlal           v\a0\().4s, \r7\().4h, v8.h[7]
        smlal2          v\a1\().4s, \r7\().8h, v8.h[7]
.endm

// Post-process 4px (v\a0.4s) -> store to [x0, #doff] (v9=wx, \vo=offset, \vs=-shift, \tm=temp)
.macro qpel_hv_post4 mode, a0, tm, vo, vs, doff=0, s2off=0
  .ifc \mode, put
        sqshrn          v\a0\().4h, v\a0\().4s, #6
        str             d\a0, [x0, #\doff]
  .endif
  .ifc \mode, uni
        sqrshrn         v\a0\().4h, v\a0\().4s, #12
        sqxtun          v\a0\().8b, v\a0\().8h
        str             s\a0, [x0, #\doff]
  .endif
  .ifc \mode, bi
        ldr             d\tm, [x4, #\s2off]
        sshr            v\a0\().4s, v\a0\().4s, #6
        saddw           v\a0\().4s, v\a0\().4s, v\tm\().4h
        rshrn           v\a0\().4h, v\a0\().4s, #7
        sqxtun          v\a0\().8b, v\a0\().8h
        str             s\a0, [x0, #\doff]
  .endif
  .ifc \mode, uni_w
        sshr            v\a0\().4s, v\a0\().4s, #6
        mul             v\a0\().4s, v\a0\().4s, v9.s[0]
        sqrshl          v\a0\().4s, v\a0\().4s, \vs\().4s
        sqadd           v\a0\().4s, v\a0\().4s, \vo\().4s
        sqxtn           v\a0\().4h, v\a0\().4s
        sqxtun          v\a0\().8b, v\a0\().8h
        str             s\a0, [x0, #\doff]
  .endif
  .ifc \mode, bi_w
        ldr             d\tm, [x4, #\s2off]
        sshr            v\a0\().4s, v\a0\().4s, #6
        mul             v\a0\().4s, v\a0\().4s, v9.s[0]
        add             v\a0\().4s, v\a0\().4s, \vo\().4s
        smlal           v\a0\().4s, v\tm\().4h, v9.h[2]
        sshl            v\a0\().4s, v\a0\().4s, \vs\().4s
        sqxtn           v\a0\().4h, v\a0\().4s
        sqxtun          v\a0\().8b, v\a0\().8h
        str             s\a0, [x0, #\doff]
  .endif
.endm

// Post-process 8px (v\a0.4s, v\a1.4s) -> output into \dstreg
.macro qpel_hv_post8_reg mode, a0, a1, dstreg, tm, vo, vs, s2off=0, is_hi=0
  .ifc \mode, put
        sqshrn          \dstreg\().4h, v\a0\().4s, #6
        sqshrn2         \dstreg\().8h, v\a1\().4s, #6
  .endif
  .ifc \mode, uni
        sqrshrn         v\a0\().4h, v\a0\().4s, #12
        sqrshrn2        v\a0\().8h, v\a1\().4s, #12
    .if \is_hi
        sqxtun2         \dstreg\().16b, v\a0\().8h
    .else
        sqxtun          \dstreg\().8b,  v\a0\().8h
    .endif
  .endif
  .ifc \mode, bi
        ldr             q\tm, [x4, #\s2off]
        sshr            v\a0\().4s, v\a0\().4s, #6
        sshr            v\a1\().4s, v\a1\().4s, #6
        saddw           v\a0\().4s, v\a0\().4s, v\tm\().4h
        saddw2          v\a1\().4s, v\a1\().4s, v\tm\().8h
        rshrn           v\a0\().4h, v\a0\().4s, #7
        rshrn2          v\a0\().8h, v\a1\().4s, #7
    .if \is_hi
        sqxtun2         \dstreg\().16b, v\a0\().8h
    .else
        sqxtun          \dstreg\().8b,  v\a0\().8h
    .endif
  .endif
  .ifc \mode, uni_w
        sshr            v\a0\().4s, v\a0\().4s, #6
        sshr            v\a1\().4s, v\a1\().4s, #6
        mul             v\a0\().4s, v\a0\().4s, v9.s[0]
        mul             v\a1\().4s, v\a1\().4s, v9.s[0]
        sqrshl          v\a0\().4s, v\a0\().4s, \vs\().4s
        sqrshl          v\a1\().4s, v\a1\().4s, \vs\().4s
        sqadd           v\a0\().4s, v\a0\().4s, \vo\().4s
        sqadd           v\a1\().4s, v\a1\().4s, \vo\().4s
        sqxtn           v\a0\().4h, v\a0\().4s
        sqxtn2          v\a0\().8h, v\a1\().4s
    .if \is_hi
        sqxtun2         \dstreg\().16b, v\a0\().8h
    .else
        sqxtun          \dstreg\().8b,  v\a0\().8h
    .endif
  .endif
  .ifc \mode, bi_w
        ldr             q\tm, [x4, #\s2off]
        sshr            v\a0\().4s, v\a0\().4s, #6
        sshr            v\a1\().4s, v\a1\().4s, #6
        mul             v\a0\().4s, v\a0\().4s, v9.s[0]
        mul             v\a1\().4s, v\a1\().4s, v9.s[0]
        add             v\a0\().4s, v\a0\().4s, \vo\().4s
        add             v\a1\().4s, v\a1\().4s, \vo\().4s
        smlal           v\a0\().4s, v\tm\().4h, v9.h[2]
        smlal2          v\a1\().4s, v\tm\().8h, v9.h[2]
        sshl            v\a0\().4s, v\a0\().4s, \vs\().4s
        sshl            v\a1\().4s, v\a1\().4s, \vs\().4s
        sqxtn           v\a0\().4h, v\a0\().4s
        sqxtn2          v\a0\().8h, v\a1\().4s
    .if \is_hi
        sqxtun2         \dstreg\().16b, v\a0\().8h
    .else
        sqxtun          \dstreg\().8b,  v\a0\().8h
    .endif
  .endif
.endm

// Vertical step + store for narrow (4/6/8 px): temps=24..27, vo=v29, vs=v31 (or vo=v10, vs=v11 for w=24 tail!)
.macro qpel_hv_v_out4 mode, r0, r1, r2, r3, r4, r5, r6, r7
        qpel_v8tap_4s   24, \r0, \r1, \r2, \r3, \r4, \r5, \r6, \r7
        qpel_hv_post4   \mode, 24, 27, v29, v31, 0, 0
  .ifc \mode, bi
        add             x4, x4, x10
  .endif
  .ifc \mode, bi_w
        add             x4, x4, x10
  .endif
        add             x0, x0, x1
        subs            w5, w5, #1
.endm

.macro qpel_hv_v_out8 mode, r0, r1, r2, r3, r4, r5, r6, r7, is6=0, vo=v29, vs=v31
        qpel_v8tap_8s   24, 25, \r0, \r1, \r2, \r3, \r4, \r5, \r6, \r7
        qpel_hv_post8_reg \mode, 24, 25, v26, 27, \vo, \vs, 0, 0
  .ifc \mode, put
    .if \is6
        str             d26, [x0]
        add             x9, x0, #8
        st1             {v26.s}[2], [x9]
    .else
        str             q26, [x0]
    .endif
  .else
    .if \is6
        str             s26, [x0]
        add             x9, x0, #4
        st1             {v26.h}[2], [x9]
    .else
        str             d26, [x0]
    .endif
  .endif
  .ifc \mode, bi
        add             x4, x4, x10
  .endif
  .ifc \mode, bi_w
        add             x4, x4, x10
  .endif
        add             x0, x0, x1
        subs            w5, w5, #1
.endm

// Vertical step + store for wide (12/16 px): 4-chain interleaved smull/smlal into v12..v15!
// Reuses dead oldest ring pair (\l0, \h0) to load src2 in bi/bi_w!
.macro qpel_hv_v_out16 mode, l0, h0, l1, h1, l2, h2, l3, h3, l4, h4, l5, h5, l6, h6, l7, h7, is12=0
        smull           v12.4s, \l0\().4h, v8.h[0]
        smull2          v13.4s, \l0\().8h, v8.h[0]
        smull           v14.4s, \h0\().4h, v8.h[0]
  .if \is12 == 0
        smull2          v15.4s, \h0\().8h, v8.h[0]
  .endif
        smlal           v12.4s, \l1\().4h, v8.h[1]
        smlal2          v13.4s, \l1\().8h, v8.h[1]
        smlal           v14.4s, \h1\().4h, v8.h[1]
  .if \is12 == 0
        smlal2          v15.4s, \h1\().8h, v8.h[1]
  .endif
        smlal           v12.4s, \l2\().4h, v8.h[2]
        smlal2          v13.4s, \l2\().8h, v8.h[2]
        smlal           v14.4s, \h2\().4h, v8.h[2]
  .if \is12 == 0
        smlal2          v15.4s, \h2\().8h, v8.h[2]
  .endif
        smlal           v12.4s, \l3\().4h, v8.h[3]
        smlal2          v13.4s, \l3\().8h, v8.h[3]
        smlal           v14.4s, \h3\().4h, v8.h[3]
  .if \is12 == 0
        smlal2          v15.4s, \h3\().8h, v8.h[3]
  .endif
        smlal           v12.4s, \l4\().4h, v8.h[4]
        smlal2          v13.4s, \l4\().8h, v8.h[4]
        smlal           v14.4s, \h4\().4h, v8.h[4]
  .if \is12 == 0
        smlal2          v15.4s, \h4\().8h, v8.h[4]
  .endif
        smlal           v12.4s, \l5\().4h, v8.h[5]
        smlal2          v13.4s, \l5\().8h, v8.h[5]
        smlal           v14.4s, \h5\().4h, v8.h[5]
  .if \is12 == 0
        smlal2          v15.4s, \h5\().8h, v8.h[5]
  .endif
        smlal           v12.4s, \l6\().4h, v8.h[6]
        smlal2          v13.4s, \l6\().8h, v8.h[6]
        smlal           v14.4s, \h6\().4h, v8.h[6]
  .if \is12 == 0
        smlal2          v15.4s, \h6\().8h, v8.h[6]
  .endif
        smlal           v12.4s, \l7\().4h, v8.h[7]
        smlal2          v13.4s, \l7\().8h, v8.h[7]
        smlal           v14.4s, \h7\().4h, v8.h[7]
  .if \is12 == 0
        smlal2          v15.4s, \h7\().8h, v8.h[7]
  .endif

  .ifc \mode, put
        sqshrn          v12.4h, v12.4s, #6
        sqshrn2         v12.8h, v13.4s, #6
        sqshrn          v14.4h, v14.4s, #6
    .if \is12
        str             q12, [x0]
        str             d14, [x0, #16]
    .else
        sqshrn2         v14.8h, v15.4s, #6
        stp             q12, q14, [x0]
    .endif
  .endif
  .ifc \mode, uni
        sqrshrn         v12.4h, v12.4s, #12
        sqrshrn2        v12.8h, v13.4s, #12
        sqrshrn         v14.4h, v14.4s, #12
    .if \is12
        sqxtun          v12.8b, v12.8h
        sqxtun          v14.8b, v14.8h
        str             d12, [x0]
        str             s14, [x0, #8]
    .else
        sqrshrn2        v14.8h, v15.4s, #12
        sqxtun          v12.8b,  v12.8h
        sqxtun2         v12.16b, v14.8h
        str             q12, [x0]
    .endif
  .endif
  .ifc \mode, bi
        ld1             {\l0\().8h, \h0\().8h}, [x4], x10
        sshr            v12.4s, v12.4s, #6
        sshr            v13.4s, v13.4s, #6
        sshr            v14.4s, v14.4s, #6
    .if \is12 == 0
        sshr            v15.4s, v15.4s, #6
    .endif
        saddw           v12.4s, v12.4s, \l0\().4h
        saddw2          v13.4s, v13.4s, \l0\().8h
        saddw           v14.4s, v14.4s, \h0\().4h
    .if \is12 == 0
        saddw2          v15.4s, v15.4s, \h0\().8h
    .endif
        rshrn           v12.4h, v12.4s, #7
        rshrn2          v12.8h, v13.4s, #7
        rshrn           v14.4h, v14.4s, #7
    .if \is12
        sqxtun          v12.8b, v12.8h
        sqxtun          v14.8b, v14.8h
        str             d12, [x0]
        str             s14, [x0, #8]
    .else
        rshrn2          v14.8h, v15.4s, #7
        sqxtun          v12.8b,  v12.8h
        sqxtun2         v12.16b, v14.8h
        str             q12, [x0]
    .endif
  .endif
  .ifc \mode, uni_w
        sshr            v12.4s, v12.4s, #6
        sshr            v13.4s, v13.4s, #6
        sshr            v14.4s, v14.4s, #6
    .if \is12 == 0
        sshr            v15.4s, v15.4s, #6
    .endif
        mul             v12.4s, v12.4s, v9.s[0]
        mul             v13.4s, v13.4s, v9.s[0]
        mul             v14.4s, v14.4s, v9.s[0]
    .if \is12 == 0
        mul             v15.4s, v15.4s, v9.s[0]
    .endif
        sqrshl          v12.4s, v12.4s, v11.4s
        sqrshl          v13.4s, v13.4s, v11.4s
        sqrshl          v14.4s, v14.4s, v11.4s
    .if \is12 == 0
        sqrshl          v15.4s, v15.4s, v11.4s
    .endif
        sqadd           v12.4s, v12.4s, v10.4s
        sqadd           v13.4s, v13.4s, v10.4s
        sqadd           v14.4s, v14.4s, v10.4s
    .if \is12 == 0
        sqadd           v15.4s, v15.4s, v10.4s
    .endif
        sqxtn           v12.4h, v12.4s
        sqxtn2          v12.8h, v13.4s
        sqxtn           v14.4h, v14.4s
    .if \is12
        sqxtun          v12.8b, v12.8h
        sqxtun          v14.8b, v14.8h
        str             d12, [x0]
        str             s14, [x0, #8]
    .else
        sqxtn2          v14.8h, v15.4s
        sqxtun          v12.8b,  v12.8h
        sqxtun2         v12.16b, v14.8h
        str             q12, [x0]
    .endif
  .endif
  .ifc \mode, bi_w
        ld1             {\l0\().8h, \h0\().8h}, [x4], x10
        sshr            v12.4s, v12.4s, #6
        sshr            v13.4s, v13.4s, #6
        sshr            v14.4s, v14.4s, #6
    .if \is12 == 0
        sshr            v15.4s, v15.4s, #6
    .endif
        mul             v12.4s, v12.4s, v9.s[0]
        mul             v13.4s, v13.4s, v9.s[0]
        mul             v14.4s, v14.4s, v9.s[0]
    .if \is12 == 0
        mul             v15.4s, v15.4s, v9.s[0]
    .endif
        add             v12.4s, v12.4s, v10.4s
        add             v13.4s, v13.4s, v10.4s
        add             v14.4s, v14.4s, v10.4s
    .if \is12 == 0
        add             v15.4s, v15.4s, v10.4s
    .endif
        smlal           v12.4s, \l0\().4h, v9.h[2]
        smlal2          v13.4s, \l0\().8h, v9.h[2]
        smlal           v14.4s, \h0\().4h, v9.h[2]
    .if \is12 == 0
        smlal2          v15.4s, \h0\().8h, v9.h[2]
    .endif
        sshl            v12.4s, v12.4s, v11.4s
        sshl            v13.4s, v13.4s, v11.4s
        sshl            v14.4s, v14.4s, v11.4s
    .if \is12 == 0
        sshl            v15.4s, v15.4s, v11.4s
    .endif
        sqxtn           v12.4h, v12.4s
        sqxtn2          v12.8h, v13.4s
        sqxtn           v14.4h, v14.4s
    .if \is12
        sqxtun          v12.8b, v12.8h
        sqxtun          v14.8b, v14.8h
        str             d12, [x0]
        str             s14, [x0, #8]
    .else
        sqxtn2          v14.8h, v15.4s
        sqxtun          v12.8b,  v12.8h
        sqxtun2         v12.16b, v14.8h
        str             q12, [x0]
    .endif
  .endif
        add             x0, x0, x1
        subs            w5, w5, #1
.endm

// Prologue for fused QPEL HV:
// 1. Reads ALL stack args FIRST (before modifying sp!)
// 2. Saves d8..d9 (narrow: is_wide=0) OR d8..d15 (wide: is_wide=1)
// 3. Sets up v0..v7 (H flt), v8 (V flt), v9 (wx), vo (v29/v10), vs (v31/v11), x2 -= 3*x3 + 3
.macro qpel_hv_prologue isa, codec, mode, is_wide=0
  .ifc \mode, put
        mov             x16, x4
        mov             x17, x5
        mov             w5, w3
        mov             x3, x2
        mov             x2, x1
    .ifc \codec, vvc
        mov             x1, #(VVC_MAX_PB_SIZE * 2)
    .else
        mov             x1, #(HEVC_MAX_PB_SIZE * 2)
    .endif
  .endif
  .ifc \mode, uni
        mov             x16, x5
        mov             x17, x6
        mov             w5, w4
  .endif
  .ifc \mode, bi
        mov             x16, x6
        mov             x17, x7
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
  .endif
  .ifc \mode, uni_w
        ldr             x16, [sp, #0]
        ldr             x17, [sp, #8]
        mov             w8, w6                  // wx
        mov             w9, w7                  // ox
        add             w10, w5, #6
        neg             w10, w10                // -(denom+6)
        mov             w5, w4
  .endif
  .ifc \mode, bi_w
        ldr             w8, [sp, #0]            // wx1
#if defined(__APPLE__)
        ldr             w9, [sp, #4]            // ox
        ldr             x16, [sp, #8]           // mx
        ldr             x17, [sp, #16]          // my
#else
        ldr             w9, [sp, #8]            // ox
        ldr             x16, [sp, #16]          // mx
        ldr             x17, [sp, #24]          // my
#endif
        add             w6, w6, #6              // log2Wd = denom + 6
        add             w9, w9, #1              // ox + 1
        lsl             w9, w9, w6              // (ox + 1) << log2Wd
        add             w10, w6, #1
        neg             w10, w10                // -(denom+7)
  .endif

  .if \is_wide
        stp             d8,  d9,  [sp, #-64]!
        stp             d10, d11, [sp, #16]
        stp             d12, d13, [sp, #32]
        stp             d14, d15, [sp, #48]
  .else
        stp             d8,  d9,  [sp, #-16]!
  .endif

  .ifc \mode, uni_w
        mov             v9.s[0], w8
    .if \is_wide
        dup             v10.4s, w9
        dup             v11.4s, w10
    .else
        dup             v29.4s, w9
        dup             v31.4s, w10
    .endif
  .endif
  .ifc \mode, bi_w
        mov             v9.s[0], w8             // wx1 (s32)
        mov             v9.h[2], w7             // wx0 (s16)
        mov             v9.h[3], w8             // wx1 (s16)
    .if \is_wide
        dup             v10.4s, w9
        dup             v11.4s, w10
    .else
        dup             v29.4s, w9
        dup             v31.4s, w10
    .endif
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
  .endif

        // Load H filter (v0..v7 or usmmla v0..v5) and V filter (v8.8h)
  .ifc \isa, i8mm
    .ifc \codec, vvc
        qpel_usmmla_setup x16, x9, is_vvc=1
        ldr             d8, [x17]
    .else
        qpel_usmmla_setup x16, x9, is_vvc=0
        movrel          x9, qpel_filters
        add             x9, x9, x17, lsl #3
        ldr             d8, [x9]
    .endif
        sxtl            v8.8h, v8.8b
  .else
    .ifc \codec, vvc
        ldr             d0, [x16]
        sxtl            v0.8h, v0.8b
        ldr             d8, [x17]
        sxtl            v8.8h, v8.8b
    .else
        load_qpel_filterb x16, x9
        movrel          x9, qpel_filters
        add             x9, x9, x17, lsl #3
        ldr             d8, [x9]
        sxtl            v8.8h, v8.8b
    .endif
  .endif
        sub             x2, x2, x3, lsl #1
        sub             x2, x2, x3
        sub             x2, x2, #3
.endm

.macro qpel_hv_epilogue is_wide=0
  .if \is_wide
        ldp             d14, d15, [sp, #48]
        ldp             d12, d13, [sp, #32]
        ldp             d10, d11, [sp, #16]
        ldp             d8,  d9,  [sp], #64
  .else
        ldp             d8,  d9,  [sp], #16
  .endif
        ret
.endm

// Run 1 strip of 4, 6, or 8 px using 8-row ring v16..v23 and temps v24..v27
.macro qpel_hv_run_narrow isa, codec, mode, w, vo=v29, vs=v31
  .if \w == 4
        qpel_hv_h_row   \isa, \codec, 4, v16, v27, 24, 25, 26, 27
        qpel_hv_h_row   \isa, \codec, 4, v17, v27, 24, 25, 26, 27
        qpel_hv_h_row   \isa, \codec, 4, v18, v27, 24, 25, 26, 27
        qpel_hv_h_row   \isa, \codec, 4, v19, v27, 24, 25, 26, 27
        qpel_hv_h_row   \isa, \codec, 4, v20, v27, 24, 25, 26, 27
        qpel_hv_h_row   \isa, \codec, 4, v21, v27, 24, 25, 26, 27
        qpel_hv_h_row   \isa, \codec, 4, v22, v27, 24, 25, 26, 27
1:      qpel_hv_h_row   \isa, \codec, 4, v23, v27, 24, 25, 26, 27
        qpel_hv_v_out4  \mode, v16, v17, v18, v19, v20, v21, v22, v23
        b.eq            2f
        qpel_hv_h_row   \isa, \codec, 4, v16, v27, 24, 25, 26, 27
        qpel_hv_v_out4  \mode, v17, v18, v19, v20, v21, v22, v23, v16
        b.eq            2f
        qpel_hv_h_row   \isa, \codec, 4, v17, v27, 24, 25, 26, 27
        qpel_hv_v_out4  \mode, v18, v19, v20, v21, v22, v23, v16, v17
        b.eq            2f
        qpel_hv_h_row   \isa, \codec, 4, v18, v27, 24, 25, 26, 27
        qpel_hv_v_out4  \mode, v19, v20, v21, v22, v23, v16, v17, v18
        b.eq            2f
        qpel_hv_h_row   \isa, \codec, 4, v19, v27, 24, 25, 26, 27
        qpel_hv_v_out4  \mode, v20, v21, v22, v23, v16, v17, v18, v19
        b.eq            2f
        qpel_hv_h_row   \isa, \codec, 4, v20, v27, 24, 25, 26, 27
        qpel_hv_v_out4  \mode, v21, v22, v23, v16, v17, v18, v19, v20
        b.eq            2f
        qpel_hv_h_row   \isa, \codec, 4, v21, v27, 24, 25, 26, 27
        qpel_hv_v_out4  \mode, v22, v23, v16, v17, v18, v19, v20, v21
        b.eq            2f
        qpel_hv_h_row   \isa, \codec, 4, v22, v27, 24, 25, 26, 27
        qpel_hv_v_out4  \mode, v23, v16, v17, v18, v19, v20, v21, v22
        b.ne            1b
2:
  .else
        qpel_hv_h_row   \isa, \codec, 8, v16, v27, 24, 25, 26, 27
        qpel_hv_h_row   \isa, \codec, 8, v17, v27, 24, 25, 26, 27
        qpel_hv_h_row   \isa, \codec, 8, v18, v27, 24, 25, 26, 27
        qpel_hv_h_row   \isa, \codec, 8, v19, v27, 24, 25, 26, 27
        qpel_hv_h_row   \isa, \codec, 8, v20, v27, 24, 25, 26, 27
        qpel_hv_h_row   \isa, \codec, 8, v21, v27, 24, 25, 26, 27
        qpel_hv_h_row   \isa, \codec, 8, v22, v27, 24, 25, 26, 27
1:      qpel_hv_h_row   \isa, \codec, 8, v23, v27, 24, 25, 26, 27
        qpel_hv_v_out8  \mode, v16, v17, v18, v19, v20, v21, v22, v23, (\w == 6), \vo, \vs
        b.eq            2f
        qpel_hv_h_row   \isa, \codec, 8, v16, v27, 24, 25, 26, 27
        qpel_hv_v_out8  \mode, v17, v18, v19, v20, v21, v22, v23, v16, (\w == 6), \vo, \vs
        b.eq            2f
        qpel_hv_h_row   \isa, \codec, 8, v17, v27, 24, 25, 26, 27
        qpel_hv_v_out8  \mode, v18, v19, v20, v21, v22, v23, v16, v17, (\w == 6), \vo, \vs
        b.eq            2f
        qpel_hv_h_row   \isa, \codec, 8, v18, v27, 24, 25, 26, 27
        qpel_hv_v_out8  \mode, v19, v20, v21, v22, v23, v16, v17, v18, (\w == 6), \vo, \vs
        b.eq            2f
        qpel_hv_h_row   \isa, \codec, 8, v19, v27, 24, 25, 26, 27
        qpel_hv_v_out8  \mode, v20, v21, v22, v23, v16, v17, v18, v19, (\w == 6), \vo, \vs
        b.eq            2f
        qpel_hv_h_row   \isa, \codec, 8, v20, v27, 24, 25, 26, 27
        qpel_hv_v_out8  \mode, v21, v22, v23, v16, v17, v18, v19, v20, (\w == 6), \vo, \vs
        b.eq            2f
        qpel_hv_h_row   \isa, \codec, 8, v21, v27, 24, 25, 26, 27
        qpel_hv_v_out8  \mode, v22, v23, v16, v17, v18, v19, v20, v21, (\w == 6), \vo, \vs
        b.eq            2f
        qpel_hv_h_row   \isa, \codec, 8, v22, v27, 24, 25, 26, 27
        qpel_hv_v_out8  \mode, v23, v16, v17, v18, v19, v20, v21, v22, (\w == 6), \vo, \vs
        b.ne            1b
2:
  .endif
.endm

// Run 1 strip of 12 or 16 px using 8-row x 2-reg ring in v16..v31 and temps v12..v15!
.macro qpel_hv_run_16 isa, codec, mode, hw=16, is12=0
        qpel_hv_h_row   \isa, \codec, \hw, v16, v17, 12, 13, 14, 15
        qpel_hv_h_row   \isa, \codec, \hw, v18, v19, 12, 13, 14, 15
        qpel_hv_h_row   \isa, \codec, \hw, v20, v21, 12, 13, 14, 15
        qpel_hv_h_row   \isa, \codec, \hw, v22, v23, 12, 13, 14, 15
        qpel_hv_h_row   \isa, \codec, \hw, v24, v25, 12, 13, 14, 15
        qpel_hv_h_row   \isa, \codec, \hw, v26, v27, 12, 13, 14, 15
        qpel_hv_h_row   \isa, \codec, \hw, v28, v29, 12, 13, 14, 15
1:      qpel_hv_h_row   \isa, \codec, \hw, v30, v31, 12, 13, 14, 15
        qpel_hv_v_out16 \mode, v16,v17, v18,v19, v20,v21, v22,v23, v24,v25, v26,v27, v28,v29, v30,v31, \is12
        b.eq            2f
        qpel_hv_h_row   \isa, \codec, \hw, v16, v17, 12, 13, 14, 15
        qpel_hv_v_out16 \mode, v18,v19, v20,v21, v22,v23, v24,v25, v26,v27, v28,v29, v30,v31, v16,v17, \is12
        b.eq            2f
        qpel_hv_h_row   \isa, \codec, \hw, v18, v19, 12, 13, 14, 15
        qpel_hv_v_out16 \mode, v20,v21, v22,v23, v24,v25, v26,v27, v28,v29, v30,v31, v16,v17, v18,v19, \is12
        b.eq            2f
        qpel_hv_h_row   \isa, \codec, \hw, v20, v21, 12, 13, 14, 15
        qpel_hv_v_out16 \mode, v22,v23, v24,v25, v26,v27, v28,v29, v30,v31, v16,v17, v18,v19, v20,v21, \is12
        b.eq            2f
        qpel_hv_h_row   \isa, \codec, \hw, v22, v23, 12, 13, 14, 15
        qpel_hv_v_out16 \mode, v24,v25, v26,v27, v28,v29, v30,v31, v16,v17, v18,v19, v20,v21, v22,v23, \is12
        b.eq            2f
        qpel_hv_h_row   \isa, \codec, \hw, v24, v25, 12, 13, 14, 15
        qpel_hv_v_out16 \mode, v26,v27, v28,v29, v30,v31, v16,v17, v18,v19, v20,v21, v22,v23, v24,v25, \is12
        b.eq            2f
        qpel_hv_h_row   \isa, \codec, \hw, v26, v27, 12, 13, 14, 15
        qpel_hv_v_out16 \mode, v28,v29, v30,v31, v16,v17, v18,v19, v20,v21, v22,v23, v24,v25, v26,v27, \is12
        b.eq            2f
        qpel_hv_h_row   \isa, \codec, \hw, v28, v29, 12, 13, 14, 15
        qpel_hv_v_out16 \mode, v30,v31, v16,v17, v18,v19, v20,v21, v22,v23, v24,v25, v26,v27, v28,v29, \is12
        b.ne            1b
2:
.endm

.macro emit_qpel_hv isa, codec, mode, fn_prefix, suffix, w
function \fn_prefix\()\w\()_8_\suffix, export=1
  .if \w <= 8
        qpel_hv_prologue \isa, \codec, \mode, is_wide=0
        qpel_hv_run_narrow \isa, \codec, \mode, \w, v29, v31
        qpel_hv_epilogue is_wide=0
  .elseif \w == 12
        qpel_hv_prologue \isa, \codec, \mode, is_wide=1
        qpel_hv_run_16  \isa, \codec, \mode, hw=12, is12=1
        qpel_hv_epilogue is_wide=1
  .elseif \w == 16
        qpel_hv_prologue \isa, \codec, \mode, is_wide=1
        qpel_hv_run_16  \isa, \codec, \mode, hw=16, is12=0
        qpel_hv_epilogue is_wide=1
  .elseif \w == 24
        qpel_hv_prologue \isa, \codec, \mode, is_wide=1
        mov             w12, w5
        mov             x13, x0
        mov             x14, x2
    .ifc \mode, bi
        mov             x15, x4
    .endif
    .ifc \mode, bi_w
        mov             x15, x4
    .endif
        qpel_hv_run_16  \isa, \codec, \mode, hw=16, is12=0
    .ifc \mode, put
        add             x0, x13, #32
    .else
        add             x0, x13, #16
    .endif
        add             x2, x14, #16
    .ifc \mode, bi
        add             x4, x15, #32
    .endif
    .ifc \mode, bi_w
        add             x4, x15, #32
    .endif
        mov             w5, w12
        // Tail 8px uses v10/v11 (already populated by is_wide=1 prologue!)
        qpel_hv_run_narrow \isa, \codec, \mode, 8, v10, v11
        qpel_hv_epilogue is_wide=1
  .else
        qpel_hv_prologue \isa, \codec, \mode, is_wide=1
        mov             w12, w5
        mov             x13, x0
        mov             x14, x2
    .ifc \mode, bi
        mov             x15, x4
    .endif
    .ifc \mode, bi_w
        mov             x15, x4
    .endif
        mov             w11, #(\w / 16)
3:      mov             x0, x13
        mov             x2, x14
    .ifc \mode, bi
        mov             x4, x15
    .endif
    .ifc \mode, bi_w
        mov             x4, x15
    .endif
        mov             w5, w12
        qpel_hv_run_16  \isa, \codec, \mode, hw=16, is12=0
    .ifc \mode, put
        add             x13, x13, #32
    .else
        add             x13, x13, #16
    .endif
        add             x14, x14, #16
    .ifc \mode, bi
        add             x15, x15, #32
    .endif
    .ifc \mode, bi_w
        add             x15, x15, #32
    .endif
        subs            w11, w11, #1
        b.ne            3b
        qpel_hv_epilogue is_wide=1
  .endif
endfunc
.endm

// Instantiate ALL Fused 2D QPEL HV functions (NEON)
.irp w, 4, 6, 8, 12, 16, 24, 32, 48, 64
emit_qpel_hv neon, hevc, put,   ff_hevc_put_hevc_qpel_hv,       neon, \w
emit_qpel_hv neon, hevc, uni,   ff_hevc_put_hevc_qpel_uni_hv,   neon, \w
emit_qpel_hv neon, hevc, bi,    ff_hevc_put_hevc_qpel_bi_hv,    neon, \w
emit_qpel_hv neon, hevc, uni_w, ff_hevc_put_hevc_qpel_uni_w_hv, neon, \w
emit_qpel_hv neon, hevc, bi_w,  ff_hevc_put_hevc_qpel_bi_w_hv,  neon, \w
.endr

.irp w, 4, 8, 16, 32, 64, 128
emit_qpel_hv neon, vvc,  put,   ff_vvc_put_qpel_hv,             neon, \w
.endr

#if HAVE_I8MM
ENABLE_I8MM
.irp w, 4, 6, 8, 12, 16, 24, 32, 48, 64
emit_qpel_hv i8mm, hevc, put,   ff_hevc_put_hevc_qpel_hv,       neon_i8mm, \w
emit_qpel_hv i8mm, hevc, uni,   ff_hevc_put_hevc_qpel_uni_hv,   neon_i8mm, \w
emit_qpel_hv i8mm, hevc, bi,    ff_hevc_put_hevc_qpel_bi_hv,    neon_i8mm, \w
emit_qpel_hv i8mm, hevc, uni_w, ff_hevc_put_hevc_qpel_uni_w_hv, neon_i8mm, \w
emit_qpel_hv i8mm, hevc, bi_w,  ff_hevc_put_hevc_qpel_bi_w_hv,  neon_i8mm, \w
.endr

.irp w, 4, 8, 16, 32, 64, 128
emit_qpel_hv i8mm, vvc,  put,   ff_vvc_put_qpel_hv,             neon_i8mm, \w
.endr
DISABLE_I8MM
#endif // HAVE_I8MM

