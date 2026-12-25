/* -*-arm64-*-
 * vim: syntax=arm64asm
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

const epel_filters, align=4
        .byte  0,  0,  0,  0
        .byte -2, 58, 10, -2
        .byte -4, 54, 16, -2
        .byte -6, 46, 28, -4
        .byte -4, 36, 36, -4
        .byte -4, 28, 46, -6
        .byte -2, 16, 54, -4
        .byte -2, 10, 58, -2
endconst

const epel_filters_abs, align=4
        .byte  0,  0,  0,  0
        .byte  2, 58, 10,  2
        .byte  4, 54, 16,  2
        .byte  6, 46, 28,  4
        .byte  4, 36, 36,  4
        .byte  4, 28, 46,  6
        .byte  2, 16, 54,  4
        .byte  2, 10, 58,  2
endconst


.macro load_epel_filterb freg, xreg
        movrel          \xreg, epel_filters_abs
        add             \xreg, \xreg, \freg, lsl #2
        ld4r            {v0.16b, v1.16b, v2.16b, v3.16b}, [\xreg] // filter
.endm

.macro calc_epelb dst, src0, src1, src2, src3
        umull           \dst\().8h, \src1\().8b, v1.8b
        umlsl           \dst\().8h, \src0\().8b, v0.8b
        umlal           \dst\().8h, \src2\().8b, v2.8b
        umlsl           \dst\().8h, \src3\().8b, v3.8b
.endm

.macro calc_epelb2 dst, src0, src1, src2, src3
        umull2          \dst\().8h, \src1\().16b, v1.16b
        umlsl2          \dst\().8h, \src0\().16b, v0.16b
        umlal2          \dst\().8h, \src2\().16b, v2.16b
        umlsl2          \dst\().8h, \src3\().16b, v3.16b
.endm

.macro load_epel_filterh freg, xreg
        movrel          \xreg, epel_filters
        add             \xreg, \xreg, \freg, lsl #2
        ld1             {v0.8b}, [\xreg]
        sxtl            v0.8h, v0.8b
.endm

.macro vvc_load_epel_filterh freg
        ld1             {v0.8b}, [\freg]
        sxtl            v0.8h, v0.8b
.endm

.macro calc_epelh dst, src0, src1, src2, src3
        smull           \dst\().4s, \src0\().4h, v0.h[0]
        smlal           \dst\().4s, \src1\().4h, v0.h[1]
        smlal           \dst\().4s, \src2\().4h, v0.h[2]
        smlal           \dst\().4s, \src3\().4h, v0.h[3]
        sqshrn          \dst\().4h, \dst\().4s, #6
.endm

.macro calc_epelh2 dst, tmp, src0, src1, src2, src3
        smull2          \tmp\().4s, \src0\().8h, v0.h[0]
        smlal2          \tmp\().4s, \src1\().8h, v0.h[1]
        smlal2          \tmp\().4s, \src2\().8h, v0.h[2]
        smlal2          \tmp\().4s, \src3\().8h, v0.h[3]
        sqshrn2         \dst\().8h, \tmp\().4s, #6
.endm

.macro calc_all4 op=calc
        \op             v16, v17, v18, v19
        b.eq            2f
        \op             v17, v18, v19, v16
        b.eq            2f
        \op             v18, v19, v16, v17
        b.eq            2f
        \op             v19, v16, v17, v18
        b.ne            1b
.endm

.macro calc_all8 op=calc
        \op             v16, v17, v18, v19, v20, v21, v22, v23
        b.eq            2f
        \op             v18, v19, v20, v21, v22, v23, v16, v17
        b.eq            2f
        \op             v20, v21, v22, v23, v16, v17, v18, v19
        b.eq            2f
        \op             v22, v23, v16, v17, v18, v19, v20, v21
        b.ne            1b
.endm

.macro calc_all12 op=calc
        \op             v16, v17, v18, v19, v20, v21, v22, v23, v24, v25, v26, v27
        b.eq            2f
        \op             v19, v20, v21, v22, v23, v24, v25, v26, v27, v16, v17, v18
        b.eq            2f
        \op             v22, v23, v24, v25, v26, v27, v16, v17, v18, v19, v20, v21
        b.eq            2f
        \op             v25, v26, v27, v16, v17, v18, v19, v20, v21, v22, v23, v24
        b.ne            1b
.endm

.macro calc_all16 op=calc
        \op             v16, v17, v18, v19, v20, v21, v22, v23, v24, v25, v26, v27, v28, v29, v30, v31
        b.eq            2f
        \op             v20, v21, v22, v23, v24, v25, v26, v27, v28, v29, v30, v31, v16, v17, v18, v19
        b.eq            2f
        \op             v24, v25, v26, v27, v28, v29, v30, v31, v16, v17, v18, v19, v20, v21, v22, v23
        b.eq            2f
        \op             v28, v29, v30, v31, v16, v17, v18, v19, v20, v21, v22, v23, v24, v25, v26, v27
        b.ne            1b
.endm

function ff_vvc_put_pel_pixels4_8_neon, export=1
        mov             x7, #(VVC_MAX_PB_SIZE * 2)
        b               1f
endfunc

function ff_hevc_put_hevc_pel_pixels4_8_neon, export=1
        mov             x7, #(HEVC_MAX_PB_SIZE * 2)
1:      ld1             {v0.s}[0], [x1], x2
        ushll           v4.8h, v0.8b, #6
        subs            w3, w3, #1
        st1             {v4.d}[0], [x0], x7
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_pel_pixels6_8_neon, export=1
        mov             x7, #(HEVC_MAX_PB_SIZE * 2 - 8)
1:      ld1             {v0.8b}, [x1], x2
        ushll           v4.8h, v0.8b, #6
        st1             {v4.d}[0], [x0], #8
        subs            w3, w3, #1
        st1             {v4.s}[2], [x0], x7
        b.ne            1b
        ret
endfunc

function ff_vvc_put_pel_pixels8_8_neon, export=1
        mov             x7, #(VVC_MAX_PB_SIZE * 2)
        b               1f
endfunc

function ff_hevc_put_hevc_pel_pixels8_8_neon, export=1
        mov             x7, #(HEVC_MAX_PB_SIZE * 2)
1:      ld1             {v0.8b}, [x1], x2
        ushll           v4.8h, v0.8b, #6
        subs            w3, w3, #1
        st1             {v4.8h}, [x0], x7
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_pel_pixels12_8_neon, export=1
        mov             x7, #(HEVC_MAX_PB_SIZE * 2 - 16)
1:      ld1             {v0.8b, v1.8b}, [x1], x2
        ushll           v4.8h, v0.8b, #6
        st1             {v4.8h}, [x0], #16
        ushll           v5.8h, v1.8b, #6
        subs            w3, w3, #1
        st1             {v5.d}[0], [x0], x7
        b.ne            1b
        ret
endfunc

function ff_vvc_put_pel_pixels16_8_neon, export=1
        mov             x7, #(VVC_MAX_PB_SIZE * 2)
        b               1f
endfunc

function ff_hevc_put_hevc_pel_pixels16_8_neon, export=1
        mov             x7, #(HEVC_MAX_PB_SIZE * 2)
1:      ld1             {v0.8b, v1.8b}, [x1], x2
        ushll           v4.8h, v0.8b, #6
        ushll           v5.8h, v1.8b, #6
        subs            w3, w3, #1
        st1             {v4.8h, v5.8h}, [x0], x7
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_pel_pixels24_8_neon, export=1
        mov             x7, #(HEVC_MAX_PB_SIZE * 2)
1:      ld1             {v0.8b-v2.8b}, [x1], x2
        ushll           v4.8h, v0.8b, #6
        ushll           v5.8h, v1.8b, #6
        ushll           v6.8h, v2.8b, #6
        subs            w3, w3, #1
        st1             {v4.8h-v6.8h}, [x0], x7
        b.ne            1b
        ret
endfunc

function ff_vvc_put_pel_pixels32_8_neon, export=1
        mov             x7, #(VVC_MAX_PB_SIZE * 2)
        b               1f
endfunc

function ff_hevc_put_hevc_pel_pixels32_8_neon, export=1
        mov             x7, #(HEVC_MAX_PB_SIZE * 2)
1:      ld1             {v0.8b-v3.8b}, [x1], x2
        ushll           v4.8h, v0.8b, #6
        ushll           v5.8h, v1.8b, #6
        ushll           v6.8h, v2.8b, #6
        ushll           v7.8h, v3.8b, #6
        subs            w3, w3, #1
        st1             {v4.8h-v7.8h}, [x0], x7
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_pel_pixels48_8_neon, export=1
        mov             x7, #(HEVC_MAX_PB_SIZE)
1:      ld1             {v0.16b-v2.16b}, [x1], x2
        ushll           v4.8h, v0.8b, #6
        ushll2          v5.8h, v0.16b, #6
        ushll           v6.8h, v1.8b, #6
        ushll2          v7.8h, v1.16b, #6
        st1             {v4.8h-v7.8h}, [x0], #64
        ushll           v16.8h, v2.8b, #6
        ushll2          v17.8h, v2.16b, #6
        subs            w3, w3, #1
        st1             {v16.8h-v17.8h}, [x0], x7
        b.ne            1b
        ret
endfunc

.macro put_pel_pixels64_8_neon
        ushll           v4.8h, v0.8b, #6
        ushll2          v5.8h, v0.16b, #6
        ushll           v6.8h, v1.8b, #6
        ushll2          v7.8h, v1.16b, #6
        st1             {v4.8h-v7.8h}, [x0], #64
        ushll           v16.8h, v2.8b, #6
        ushll2          v17.8h, v2.16b, #6
        ushll           v18.8h, v3.8b, #6
        ushll2          v19.8h, v3.16b, #6
        st1             {v16.8h-v19.8h}, [x0], x7
.endm

function ff_vvc_put_pel_pixels64_8_neon, export=1
        mov             x7, #(2 * VVC_MAX_PB_SIZE - 64)
        b               1f
endfunc

function ff_hevc_put_hevc_pel_pixels64_8_neon, export=1
        mov             x7, #(HEVC_MAX_PB_SIZE)
1:
        ld1             {v0.16b-v3.16b}, [x1], x2
        subs            w3, w3, #1
        put_pel_pixels64_8_neon
        b.ne            1b
        ret
endfunc

function ff_vvc_put_pel_pixels128_8_neon, export=1
        mov             x7, #64
1:
        mov             x6, x1
        ld1             {v0.16b-v3.16b}, [x6], #64
        add             x1, x1, x2
        subs            w3, w3, #1
        put_pel_pixels64_8_neon
        ld1             {v0.16b-v3.16b}, [x6], #64
        put_pel_pixels64_8_neon
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_pel_bi_pixels4_8_neon, export=1
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
1:      ld1             {v0.s}[0], [x2], x3 // src
        ushll           v16.8h, v0.8b, #6
        ld1             {v20.4h}, [x4], x10 // src2
        sqadd           v16.8h, v16.8h, v20.8h
        sqrshrun        v0.8b,  v16.8h, #7
        st1             {v0.s}[0], [x0], x1
        subs            w5, w5, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_pel_bi_pixels6_8_neon, export=1
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
        sub             x1, x1, #4
1:      ld1             {v0.8b}, [x2], x3
        ushll           v16.8h, v0.8b, #6
        ld1             {v20.8h}, [x4], x10
        sqadd           v16.8h, v16.8h, v20.8h
        sqrshrun        v0.8b,  v16.8h, #7
        st1             {v0.s}[0], [x0], #4
        st1             {v0.h}[2], [x0], x1
        subs            w5, w5, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_pel_bi_pixels8_8_neon, export=1
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
1:      ld1             {v0.8b}, [x2], x3    // src
        ushll           v16.8h, v0.8b, #6
        ld1             {v20.8h}, [x4], x10  // src2
        sqadd           v16.8h, v16.8h, v20.8h
        sqrshrun        v0.8b,  v16.8h, #7
        subs            w5, w5, #1
        st1             {v0.8b}, [x0], x1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_pel_bi_pixels12_8_neon, export=1
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
        sub             x1, x1, #8
1:      ld1             {v0.16b}, [x2], x3
        ushll           v16.8h, v0.8b, #6
        ushll2          v17.8h, v0.16b, #6
        ld1             {v20.8h, v21.8h}, [x4], x10
        sqadd           v16.8h, v16.8h, v20.8h
        sqadd           v17.8h, v17.8h, v21.8h
        sqrshrun        v0.8b,  v16.8h, #7
        sqrshrun2       v0.16b, v17.8h, #7
        st1             {v0.8b}, [x0], #8
        subs            w5, w5, #1
        st1             {v0.s}[2], [x0], x1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_pel_bi_pixels16_8_neon, export=1
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
1:      ld1             {v0.16b}, [x2], x3 // src
        ushll           v16.8h, v0.8b, #6
        ushll2          v17.8h, v0.16b, #6
        ld1             {v20.8h, v21.8h}, [x4], x10  // src2
        sqadd           v16.8h, v16.8h, v20.8h
        sqadd           v17.8h, v17.8h, v21.8h
        sqrshrun        v0.8b,  v16.8h, #7
        sqrshrun2       v0.16b, v17.8h, #7
        subs            w5, w5, #1
        st1             {v0.16b}, [x0], x1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_pel_bi_pixels24_8_neon, export=1
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
1:      ld1             {v0.8b-v2.8b}, [x2], x3 // src
        ushll           v16.8h, v0.8b, #6
        ushll           v17.8h, v1.8b, #6
        ushll           v18.8h, v2.8b, #6
        ld1             {v20.8h-v22.8h}, [x4], x10  // src2
        sqadd           v16.8h, v16.8h, v20.8h
        sqadd           v17.8h, v17.8h, v21.8h
        sqadd           v18.8h, v18.8h, v22.8h
        sqrshrun        v0.8b, v16.8h, #7
        sqrshrun        v1.8b, v17.8h, #7
        sqrshrun        v2.8b, v18.8h, #7
        subs            w5, w5, #1
        st1             {v0.8b-v2.8b}, [x0], x1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_pel_bi_pixels32_8_neon, export=1
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
1:      ld1             {v0.16b-v1.16b}, [x2], x3 // src
        ushll           v16.8h, v0.8b, #6
        ushll2          v17.8h, v0.16b, #6
        ushll           v18.8h, v1.8b, #6
        ushll2          v19.8h, v1.16b, #6
        ld1             {v20.8h-v23.8h}, [x4], x10  // src2
        sqadd           v16.8h, v16.8h, v20.8h
        sqadd           v17.8h, v17.8h, v21.8h
        sqadd           v18.8h, v18.8h, v22.8h
        sqadd           v19.8h, v19.8h, v23.8h
        sqrshrun        v0.8b,  v16.8h, #7
        sqrshrun2       v0.16b, v17.8h, #7
        sqrshrun        v1.8b,  v18.8h, #7
        sqrshrun2       v1.16b, v19.8h, #7
        st1             {v0.16b-v1.16b}, [x0], x1
        subs            w5, w5, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_pel_bi_pixels48_8_neon, export=1
        mov             x10, #(HEVC_MAX_PB_SIZE)
1:      ld1             {v0.16b-v2.16b}, [x2], x3 // src
        ushll           v16.8h, v0.8b, #6
        ushll2          v17.8h, v0.16b, #6
        ushll           v18.8h, v1.8b, #6
        ushll2          v19.8h, v1.16b, #6
        ushll           v20.8h, v2.8b, #6
        ushll2          v21.8h, v2.16b, #6
        ld1             {v24.8h-v27.8h}, [x4], #(HEVC_MAX_PB_SIZE) // src2
        sqadd           v16.8h, v16.8h, v24.8h
        sqadd           v17.8h, v17.8h, v25.8h
        sqadd           v18.8h, v18.8h, v26.8h
        sqadd           v19.8h, v19.8h, v27.8h
        ld1             {v24.8h-v25.8h}, [x4], x10
        sqadd           v20.8h, v20.8h, v24.8h
        sqadd           v21.8h, v21.8h, v25.8h
        sqrshrun        v0.8b, v16.8h, #7
        sqrshrun2       v0.16b, v17.8h, #7
        sqrshrun        v1.8b, v18.8h, #7
        sqrshrun2       v1.16b, v19.8h, #7
        sqrshrun        v2.8b, v20.8h, #7
        sqrshrun2       v2.16b, v21.8h, #7
        subs            w5, w5, #1
        st1             {v0.16b-v2.16b}, [x0], x1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_pel_bi_pixels64_8_neon, export=1
1:      ld1             {v0.16b, v1.16b, v2.16b, v3.16b}, [x2], x3 // src
        ushll           v16.8h, v0.8b, #6
        ushll2          v17.8h, v0.16b, #6
        ushll           v18.8h, v1.8b, #6
        ushll2          v19.8h, v1.16b, #6
        ushll           v20.8h, v2.8b, #6
        ushll2          v21.8h, v2.16b, #6
        ushll           v22.8h, v3.8b, #6
        ushll2          v23.8h, v3.16b, #6
        ld1             {v24.8h, v25.8h, v26.8h, v27.8h}, [x4], #(HEVC_MAX_PB_SIZE) // src2
        sqadd           v16.8h, v16.8h, v24.8h
        sqadd           v17.8h, v17.8h, v25.8h
        sqadd           v18.8h, v18.8h, v26.8h
        sqadd           v19.8h, v19.8h, v27.8h
        ld1             {v24.8h, v25.8h, v26.8h, v27.8h}, [x4], #(HEVC_MAX_PB_SIZE)
        sqadd           v20.8h, v20.8h, v24.8h
        sqadd           v21.8h, v21.8h, v25.8h
        sqadd           v22.8h, v22.8h, v26.8h
        sqadd           v23.8h, v23.8h, v27.8h
        sqrshrun        v0.8b, v16.8h, #7
        sqrshrun2       v0.16b, v17.8h, #7
        sqrshrun        v1.8b, v18.8h, #7
        sqrshrun2       v1.16b, v19.8h, #7
        sqrshrun        v2.8b, v20.8h, #7
        sqrshrun2       v2.16b, v21.8h, #7
        sqrshrun        v3.8b, v22.8h, #7
        sqrshrun2       v3.16b, v23.8h, #7
        st1             {v0.16b, v1.16b, v2.16b, v3.16b}, [x0], x1
        subs            w5, w5, #1
        b.ne            1b
        ret
endfunc

.macro load_bi_w_pixels_param
        ldrsw           x8, [sp]            // wx1
#if defined(__APPLE__)
        ldrsw           x9, [sp, #4]        // ox
        ldrsw           x11, [sp, #24]      // width
#else
        ldrsw           x9, [sp, #8]        // ox
        ldrsw           x11, [sp, #32]      // width
#endif
.endm

function ff_hevc_put_hevc_pel_bi_w_pixels4_8_neon, export=1
        load_bi_w_pixels_param
        add             w6, w6, #6              // log2Wd
        dup             v0.8h, w7               // wx0
        dup             v1.8h, w8               // wx1
        add             w9, w9, #1              // ox + 1
        lsl             w9, w9, w6
        add             w7, w6, #1              // (log2Wd + 1)
        mov             x8, #(2 * HEVC_MAX_PB_SIZE)
        neg             w7, w7
        dup             v2.4s, w9               // (ox + 1) << logwWd
        dup             v6.4s, w7               // -(log2Wd + 1)
1:
        ld1             {v4.8b}, [x2], x3       // load src
        ld1             {v5.8b}, [x4], x8       // load src2
        subs            w5, w5, #1
        mov             v3.16b, v2.16b
        ushll           v4.8h, v4.8b, #6
        smlal           v3.4s, v4.4h, v1.4h
        smlal           v3.4s, v5.4h, v0.4h
        sshl            v3.4s, v3.4s, v6.4s
        sqxtn           v3.4h, v3.4s
        sqxtun          v3.8b, v3.8h
        st1             {v3.s}[0], [x0], x1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_pel_bi_w_pixels6_8_neon, export=1
        load_bi_w_pixels_param
        add             w6, w6, #6              // log2Wd
        dup             v0.8h, w7               // wx0
        dup             v1.8h, w8               // wx1
        add             w9, w9, #1              // ox + 1
        lsl             w9, w9, w6
        add             w7, w6, #1              // (log2Wd + 1)
        mov             x8, #(2 * HEVC_MAX_PB_SIZE)
        neg             w7, w7
        dup             v2.4s, w9               // (ox + 1) << logwWd
        dup             v6.4s, w7               // -(log2Wd + 1)
        sub             x1, x1, #4
1:
        ld1             {v4.8b}, [x2], x3       // load src
        ld1             {v5.8h}, [x4], x8       // load src2
        subs            w5, w5, #1
        mov             v3.16b, v2.16b
        mov             v7.16b, v2.16b
        ushll           v4.8h, v4.8b, #6
        smlal           v3.4s, v4.4h, v1.4h
        smlal           v3.4s, v5.4h, v0.4h
        smlal2          v7.4s, v4.8h, v1.8h
        smlal2          v7.4s, v5.8h, v0.8h
        sshl            v3.4s, v3.4s, v6.4s
        sshl            v7.4s, v7.4s, v6.4s
        sqxtn           v3.4h, v3.4s
        sqxtn2          v3.8h, v7.4s
        sqxtun          v3.8b, v3.8h
        str             s3, [x0], #4
        st1             {v3.h}[2], [x0], x1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_pel_bi_w_pixels8_8_neon, export=1
        load_bi_w_pixels_param
        add             w6, w6, #6              // log2Wd
        dup             v0.8h, w7               // wx0
        dup             v1.8h, w8               // wx1
        add             w9, w9, #1              // ox + 1
        lsl             w9, w9, w6
        add             w7, w6, #1              // (log2Wd + 1)
        mov             x8, #(2 * HEVC_MAX_PB_SIZE)
        neg             w7, w7
        dup             v2.4s, w9               // (ox + 1) << logwWd
        dup             v6.4s, w7               // -(log2Wd + 1)
1:
        ld1             {v4.8b}, [x2], x3       // load src
        ld1             {v5.8h}, [x4], x8       // load src2
        subs            w5, w5, #1
        mov             v3.16b, v2.16b
        mov             v7.16b, v2.16b
        ushll           v4.8h, v4.8b, #6
        smlal           v3.4s, v4.4h, v1.4h
        smlal           v3.4s, v5.4h, v0.4h
        smlal2          v7.4s, v4.8h, v1.8h
        smlal2          v7.4s, v5.8h, v0.8h
        sshl            v3.4s, v3.4s, v6.4s
        sshl            v7.4s, v7.4s, v6.4s
        sqxtn           v3.4h, v3.4s
        sqxtn2          v3.8h, v7.4s
        sqxtun          v3.8b, v3.8h
        st1             {v3.8b}, [x0], x1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_pel_bi_w_pixels12_8_neon, export=1
        load_bi_w_pixels_param
        add             w6, w6, #6              // log2Wd
        dup             v0.8h, w7               // wx0
        dup             v1.8h, w8               // wx1
        add             w9, w9, #1              // ox + 1
        lsl             w9, w9, w6
        add             w7, w6, #1              // (log2Wd + 1)
        mov             x8, #(2 * HEVC_MAX_PB_SIZE)
        neg             w7, w7
        dup             v2.4s, w9               // (ox + 1) << logwWd
        dup             v6.4s, w7               // -(log2Wd + 1)
        sub             x1, x1, #8
1:
        ld1             {v24.16b}, [x2], x3          // load src
        ld1             {v20.16b, v21.16b}, [x4], x8   // load src2
        subs            w5, w5, #1

        mov             v16.16b, v2.16b
        mov             v17.16b, v2.16b
        mov             v18.16b, v2.16b

        ushll           v4.8h, v24.8b, #6
        ushll2          v24.8h, v24.16b, #6

        smlal           v16.4s, v4.4h, v1.4h
        smlal           v16.4s, v20.4h, v0.4h
        smlal2          v17.4s, v4.8h, v1.8h
        smlal2          v17.4s, v20.8h, v0.8h
        smlal           v18.4s, v24.4h, v1.4h
        smlal           v18.4s, v21.4h, v0.4h

        sshl            v16.4s, v16.4s, v6.4s
        sshl            v17.4s, v17.4s, v6.4s
        sshl            v18.4s, v18.4s, v6.4s

        sqxtn           v16.4h, v16.4s
        sqxtn2          v16.8h, v17.4s
        sqxtn           v18.4h, v18.4s
        sqxtun          v3.8b, v16.8h
        sqxtun2         v3.16b, v18.8h
        str             d3, [x0], #8
        st1             {v3.s}[2], [x0], x1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_pel_bi_w_pixels16_8_neon, export=1
        load_bi_w_pixels_param
        add             w6, w6, #6              // log2Wd
        dup             v0.8h, w7               // wx0
        dup             v1.8h, w8               // wx1
        add             w9, w9, #1              // ox + 1
        lsl             w9, w9, w6
        add             w7, w6, #1              // (log2Wd + 1)
        mov             x8, #(2 * HEVC_MAX_PB_SIZE)
        neg             w7, w7
        dup             v2.4s, w9               // (ox + 1) << logwWd
        dup             v6.4s, w7               // -(log2Wd + 1)
1:
        ld1             {v24.16b}, [x2], x3          // load src
        ld1             {v20.16b, v21.16b}, [x4], x8   // load src2
        subs            w5, w5, #1

        mov             v16.16b, v2.16b
        mov             v17.16b, v2.16b
        mov             v18.16b, v2.16b
        mov             v19.16b, v2.16b

        ushll           v4.8h, v24.8b, #6
        ushll2          v24.8h, v24.16b, #6

        smlal           v16.4s, v4.4h, v1.4h
        smlal           v16.4s, v20.4h, v0.4h
        smlal2          v17.4s, v4.8h, v1.8h
        smlal2          v17.4s, v20.8h, v0.8h
        smlal           v18.4s, v24.4h, v1.4h
        smlal           v18.4s, v21.4h, v0.4h
        smlal2          v19.4s, v24.8h, v1.8h
        smlal2          v19.4s, v21.8h, v0.8h

        sshl            v16.4s, v16.4s, v6.4s
        sshl            v17.4s, v17.4s, v6.4s
        sshl            v18.4s, v18.4s, v6.4s
        sshl            v19.4s, v19.4s, v6.4s

        sqxtn           v16.4h, v16.4s
        sqxtn2          v16.8h, v17.4s
        sqxtn           v18.4h, v18.4s
        sqxtn2          v18.8h, v19.4s
        sqxtun          v3.8b, v16.8h
        sqxtun2         v3.16b, v18.8h
        st1             {v3.16b}, [x0], x1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_pel_bi_w_pixels24_8_neon, export=1
        load_bi_w_pixels_param
        add             w6, w6, #6              // log2Wd
        dup             v0.8h, w7               // wx0
        dup             v1.8h, w8               // wx1
        add             w9, w9, #1              // ox + 1
        lsl             w9, w9, w6
        add             w7, w6, #1              // (log2Wd + 1)
        mov             x8, #(2 * HEVC_MAX_PB_SIZE)
        neg             w7, w7
        dup             v2.4s, w9               // (ox + 1) << logwWd
        dup             v6.4s, w7               // -(log2Wd + 1)
        mov             x7, #24
        sub             x3, x3, x11
        sub             x8, x8, x11, lsl #1
        sub             x1, x1, x11
1:
        mov             w6, w11
2:
        ld1             {v24.16b, v25.16b}, [x2], x7
        ld1             {v20.8h, v21.8h, v22.8h}, [x4], #48

        subs            w6, w6, #24

        mov             v16.16b, v2.16b
        mov             v17.16b, v2.16b
        mov             v18.16b, v2.16b
        mov             v19.16b, v2.16b
        mov             v26.16b, v2.16b
        mov             v27.16b, v2.16b

        ushll           v4.8h, v24.8b, #6
        ushll2          v24.8h, v24.16b, #6
        ushll           v5.8h, v25.8b, #6

        smlal           v16.4s, v4.4h, v1.4h
        smlal           v16.4s, v20.4h, v0.4h
        smlal2          v17.4s, v4.8h, v1.8h
        smlal2          v17.4s, v20.8h, v0.8h
        smlal           v18.4s, v24.4h, v1.4h
        smlal           v18.4s, v21.4h, v0.4h
        smlal2          v19.4s, v24.8h, v1.8h
        smlal2          v19.4s, v21.8h, v0.8h
        smlal           v26.4s, v5.4h, v1.4h
        smlal           v26.4s, v22.4h, v0.4h
        smlal2          v27.4s, v5.8h, v1.8h
        smlal2          v27.4s, v22.8h, v0.8h

        sshl            v16.4s, v16.4s, v6.4s
        sshl            v17.4s, v17.4s, v6.4s
        sshl            v18.4s, v18.4s, v6.4s
        sshl            v19.4s, v19.4s, v6.4s
        sshl            v26.4s, v26.4s, v6.4s
        sshl            v27.4s, v27.4s, v6.4s

        sqxtn           v16.4h, v16.4s
        sqxtn2          v16.8h, v17.4s
        sqxtn           v18.4h, v18.4s
        sqxtn2          v18.8h, v19.4s
        sqxtn           v26.4h, v26.4s
        sqxtn2          v26.8h, v27.4s
        sqxtun          v3.8b, v16.8h
        sqxtun2         v3.16b, v18.8h
        sqxtun          v4.8b, v26.8h
        str             q3, [x0], #16
        str             d4, [x0], #8
        b.ne            2b

        subs            w5, w5, #1
        add             x0, x0, x1
        add             x2, x2, x3
        add             x4, x4, x8
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_pel_bi_w_pixels32_8_neon, export=1
        load_bi_w_pixels_param
        add             w6, w6, #6              // log2Wd
        dup             v0.8h, w7               // wx0
        dup             v1.8h, w8               // wx1
        add             w9, w9, #1              // ox + 1
        lsl             w9, w9, w6
        add             w7, w6, #1              // (log2Wd + 1)
        mov             x8, #(2 * HEVC_MAX_PB_SIZE)
        neg             w7, w7
        dup             v2.4s, w9               // (ox + 1) << logwWd
        dup             v6.4s, w7               // -(log2Wd + 1)
        sub             x3, x3, x11
        sub             x8, x8, x11, lsl #1
        sub             x1, x1, x11
1:
        mov             w6, w11
2:
        ld1             {v24.16b, v25.16b}, [x2], #32                   // load src
        ld1             {v20.8h, v21.8h, v22.8h, v23.8h}, [x4], #64     // load src2

        subs            w6, w6, #32

        mov             v16.16b, v2.16b
        mov             v17.16b, v2.16b
        mov             v18.16b, v2.16b
        mov             v19.16b, v2.16b
        mov             v26.16b, v2.16b
        mov             v27.16b, v2.16b
        mov             v28.16b, v2.16b
        mov             v29.16b, v2.16b

        ushll           v4.8h, v24.8b, #6
        ushll2          v24.8h, v24.16b, #6
        ushll           v5.8h, v25.8b, #6
        ushll2          v25.8h, v25.16b, #6

        smlal           v16.4s, v4.4h, v1.4h
        smlal           v16.4s, v20.4h, v0.4h
        smlal2          v17.4s, v4.8h, v1.8h
        smlal2          v17.4s, v20.8h, v0.8h
        smlal           v18.4s, v24.4h, v1.4h
        smlal           v18.4s, v21.4h, v0.4h
        smlal2          v19.4s, v24.8h, v1.8h
        smlal2          v19.4s, v21.8h, v0.8h
        smlal           v26.4s, v5.4h, v1.4h
        smlal           v26.4s, v22.4h, v0.4h
        smlal2          v27.4s, v5.8h, v1.8h
        smlal2          v27.4s, v22.8h, v0.8h
        smlal           v28.4s, v25.4h, v1.4h
        smlal           v28.4s, v23.4h, v0.4h
        smlal2          v29.4s, v25.8h, v1.8h
        smlal2          v29.4s, v23.8h, v0.8h

        sshl            v16.4s, v16.4s, v6.4s
        sshl            v17.4s, v17.4s, v6.4s
        sshl            v18.4s, v18.4s, v6.4s
        sshl            v19.4s, v19.4s, v6.4s
        sshl            v26.4s, v26.4s, v6.4s
        sshl            v27.4s, v27.4s, v6.4s
        sshl            v28.4s, v28.4s, v6.4s
        sshl            v29.4s, v29.4s, v6.4s

        sqxtn           v16.4h, v16.4s
        sqxtn2          v16.8h, v17.4s
        sqxtn           v18.4h, v18.4s
        sqxtn2          v18.8h, v19.4s
        sqxtn           v26.4h, v26.4s
        sqxtn2          v26.8h, v27.4s
        sqxtn           v28.4h, v28.4s
        sqxtn2          v28.8h, v29.4s
        sqxtun          v3.8b, v16.8h
        sqxtun2         v3.16b, v18.8h
        sqxtun          v4.8b, v26.8h
        sqxtun2         v4.16b, v28.8h
        st1             {v3.16b, v4.16b}, [x0], #32
        b.ne            2b

        subs            w5, w5, #1
        add             x0, x0, x1
        add             x2, x2, x3
        add             x4, x4, x8
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_bi_h4_8_neon, export=1
        load_epel_filterb x6, x7
        sub             x2, x2, #1
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
1:      ld1             {v4.8b}, [x2], x3
        ext             v5.8b, v4.8b, v4.8b, #1
        ext             v6.8b, v4.8b, v4.8b, #2
        ext             v7.8b, v4.8b, v4.8b, #3
        calc_epelb      v16, v4, v5, v6, v7
        ld1             {v20.4h}, [x4], x10
        sqadd           v16.8h, v16.8h, v20.8h
        sqrshrun        v4.8b, v16.8h, #7
        st1             {v4.s}[0], [x0], x1
        subs            w5, w5, #1   // height
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_bi_h6_8_neon, export=1
        load_epel_filterb x6, x7
        sub             w1, w1, #4
        sub             x2, x2, #1
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
1:      ld1             {v24.16b}, [x2], x3
        ext             v26.16b, v24.16b, v24.16b, #1
        ext             v27.16b, v24.16b, v24.16b, #2
        ext             v28.16b, v24.16b, v24.16b, #3
        calc_epelb      v16, v24, v26, v27, v28
        ld1             {v20.8h}, [x4], x10
        sqadd           v16.8h, v16.8h, v20.8h
        sqrshrun        v16.8b, v16.8h, #7
        st1             {v16.s}[0], [x0], #4
        st1             {v16.h}[2], [x0], x1
        subs            w5, w5, #1   // height
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_bi_h8_8_neon, export=1
        load_epel_filterb x6, x7
        sub             x2, x2, #1
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
1:      ld1             {v24.16b}, [x2], x3
        ext             v26.16b, v24.16b, v24.16b, #1
        ext             v27.16b, v24.16b, v24.16b, #2
        ext             v28.16b, v24.16b, v24.16b, #3
        calc_epelb      v16, v24, v26, v27, v28
        ld1             {v20.8h}, [x4], x10
        sqadd           v16.8h, v16.8h, v20.8h
        sqrshrun        v16.8b, v16.8h, #7
        st1             {v16.8b}, [x0], x1
        subs            w5, w5, #1   // height
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_bi_h12_8_neon, export=1
        load_epel_filterb x6, x7
        sub             x1, x1, #8
        sub             x2, x2, #1
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
1:      ld1             {v24.16b}, [x2], x3
        ext             v26.16b, v24.16b, v24.16b, #1
        ext             v27.16b, v24.16b, v24.16b, #2
        ext             v28.16b, v24.16b, v24.16b, #3
        calc_epelb      v16, v24, v26, v27, v28
        calc_epelb2     v17, v24, v26, v27, v28
        ld1             {v20.8h, v21.8h}, [x4], x10
        sqadd           v18.8h, v16.8h, v20.8h
        sqadd           v19.8h, v17.8h, v21.8h
        sqrshrun        v20.8b, v18.8h, #7
        sqrshrun        v21.8b, v19.8h, #7
        st1             {v20.8b}, [x0], #8
        st1             {v21.s}[0], [x0], x1
        subs            w5, w5, #1   // height
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_bi_h16_8_neon, export=1
        load_epel_filterb x6, x7
        sub             x2, x2, #1
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
1:      ldr             q24, [x2]
        ldr             s25, [x2, #16]
        add             x2, x2, x3
        ext             v26.16b, v24.16b, v25.16b, #1
        ext             v27.16b, v24.16b, v25.16b, #2
        ext             v28.16b, v24.16b, v25.16b, #3
        calc_epelb      v16, v24, v26, v27, v28
        calc_epelb2     v17, v24, v26, v27, v28
        ld1             {v24.8h, v25.8h}, [x4], x10
        sqadd           v16.8h, v16.8h, v24.8h
        sqadd           v17.8h, v17.8h, v25.8h
        sqrshrun        v4.8b, v16.8h, #7
        sqrshrun2       v4.16b, v17.8h, #7
        st1             {v4.16b}, [x0], x1
        subs            w5, w5, #1   // height
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_bi_h24_8_neon, export=1
        load_epel_filterb x6, x7
        sub             x2, x2, #1
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
1:      ld1             {v24.16b, v25.16b}, [x2], x3
        ext             v26.16b, v24.16b, v25.16b, #1
        ext             v27.16b, v24.16b, v25.16b, #2
        ext             v28.16b, v24.16b, v25.16b, #3
        calc_epelb      v16, v24, v26, v27, v28
        calc_epelb2     v17, v24, v26, v27, v28
        ext             v26.16b, v25.16b, v25.16b, #1
        ext             v27.16b, v25.16b, v25.16b, #2
        ext             v28.16b, v25.16b, v25.16b, #3
        calc_epelb      v18, v25, v26, v27, v28
        ld1             {v20.8h, v21.8h, v22.8h}, [x4], x10
        sqadd           v16.8h, v16.8h, v20.8h
        sqadd           v17.8h, v17.8h, v21.8h
        sqadd           v18.8h, v18.8h, v22.8h
        sqrshrun        v4.8b, v16.8h, #7
        sqrshrun        v5.8b, v17.8h, #7
        sqrshrun        v6.8b, v18.8h, #7
        st1             {v4.8b, v5.8b, v6.8b}, [x0], x1
        subs            w5, w5, #1   // height
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_bi_h32_8_neon, export=1
        load_epel_filterb x6, x7
        sub             x2, x2, #1
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
1:      ldp             q24, q25, [x2]
        ldr             s26, [x2, #32]
        add             x2, x2, x3
        ext             v27.16b, v24.16b, v25.16b, #1
        ext             v28.16b, v24.16b, v25.16b, #2
        ext             v29.16b, v24.16b, v25.16b, #3
        calc_epelb      v16, v24, v27, v28, v29
        calc_epelb2     v17, v24, v27, v28, v29
        ext             v27.16b, v25.16b, v26.16b, #1
        ext             v28.16b, v25.16b, v26.16b, #2
        ext             v29.16b, v25.16b, v26.16b, #3
        calc_epelb      v18, v25, v27, v28, v29
        calc_epelb2     v19, v25, v27, v28, v29
        ld1             {v24.8h, v25.8h, v26.8h, v27.8h}, [x4], x10
        sqadd           v16.8h, v16.8h, v24.8h
        sqadd           v17.8h, v17.8h, v25.8h
        sqadd           v18.8h, v18.8h, v26.8h
        sqadd           v19.8h, v19.8h, v27.8h
        sqrshrun        v4.8b, v16.8h, #7
        sqrshrun2       v4.16b, v17.8h, #7
        sqrshrun        v5.8b, v18.8h, #7
        sqrshrun2       v5.16b, v19.8h, #7
        st1             {v4.16b, v5.16b}, [x0], x1
        subs            w5, w5, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_bi_h48_8_neon, export=1
        load_epel_filterb x6, x7
        sub             x2, x2, #1
        mov             x7, #24
        mov             x10, #(HEVC_MAX_PB_SIZE * 2 - 48)
1:      ld1             {v24.16b, v25.16b, v26.16b}, [x2]
        ldr             s27, [x2, #48]
        add             x2, x2, x3
        ext             v28.16b, v24.16b, v25.16b, #1
        ext             v29.16b, v24.16b, v25.16b, #2
        ext             v30.16b, v24.16b, v25.16b, #3
        calc_epelb      v16, v24, v28, v29, v30
        calc_epelb2     v17, v24, v28, v29, v30
        ext             v28.16b, v25.16b, v26.16b, #1
        ext             v29.16b, v25.16b, v26.16b, #2
        ext             v30.16b, v25.16b, v26.16b, #3
        calc_epelb      v18, v25, v28, v29, v30
        calc_epelb2     v19, v25, v28, v29, v30
        ext             v28.16b, v26.16b, v27.16b, #1
        ext             v29.16b, v26.16b, v27.16b, #2
        ext             v30.16b, v26.16b, v27.16b, #3
        calc_epelb      v20, v26, v28, v29, v30
        calc_epelb2     v21, v26, v28, v29, v30

        ld1             {v24.8h, v25.8h, v26.8h}, [x4], #48
        sqadd           v16.8h, v16.8h, v24.8h
        sqadd           v17.8h, v17.8h, v25.8h
        sqadd           v18.8h, v18.8h, v26.8h
        ld1             {v27.8h, v28.8h, v29.8h}, [x4], x10
        sqadd           v19.8h, v19.8h, v27.8h
        sqadd           v20.8h, v20.8h, v28.8h
        sqadd           v21.8h, v21.8h, v29.8h
        sqrshrun        v4.8b, v16.8h, #7
        sqrshrun2       v4.16b, v17.8h, #7
        sqrshrun        v5.8b, v18.8h, #7
        sqrshrun2       v5.16b, v19.8h, #7
        sqrshrun        v6.8b, v20.8h, #7
        sqrshrun2       v6.16b, v21.8h, #7
        st1             {v4.16b, v5.16b, v6.16b}, [x0], x1
        subs            w5, w5, #1   // height
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_bi_h64_8_neon, export=1
        load_epel_filterb x6, x7
        sub             x2, x2, #1
1:      ld1             {v24.16b, v25.16b, v26.16b, v27.16b}, [x2]
        ldr             s28, [x2, #64]
        add             x2, x2, x3
        ext             v29.16b, v24.16b, v25.16b, #1
        ext             v30.16b, v24.16b, v25.16b, #2
        ext             v31.16b, v24.16b, v25.16b, #3
        calc_epelb      v16, v24, v29, v30, v31
        calc_epelb2     v17, v24, v29, v30, v31
        ext             v29.16b, v25.16b, v26.16b, #1
        ext             v30.16b, v25.16b, v26.16b, #2
        ext             v31.16b, v25.16b, v26.16b, #3
        calc_epelb      v18, v25, v29, v30, v31
        calc_epelb2     v19, v25, v29, v30, v31
        ld1             {v4.8h, v5.8h, v6.8h, v7.8h}, [x4], #64
        sqadd           v16.8h, v16.8h, v4.8h
        sqadd           v17.8h, v17.8h, v5.8h
        sqadd           v18.8h, v18.8h, v6.8h
        sqadd           v19.8h, v19.8h, v7.8h
        sqrshrun        v16.8b, v16.8h, #7
        sqrshrun2       v16.16b, v17.8h, #7
        sqrshrun        v17.8b, v18.8h, #7
        sqrshrun2       v17.16b, v19.8h, #7

        ext             v29.16b, v26.16b, v27.16b, #1
        ext             v30.16b, v26.16b, v27.16b, #2
        ext             v31.16b, v26.16b, v27.16b, #3
        calc_epelb      v20, v26, v29, v30, v31
        calc_epelb2     v21, v26, v29, v30, v31
        ext             v29.16b, v27.16b, v28.16b, #1
        ext             v30.16b, v27.16b, v28.16b, #2
        ext             v31.16b, v27.16b, v28.16b, #3
        calc_epelb      v22, v27, v29, v30, v31
        calc_epelb2     v23, v27, v29, v30, v31
        ld1             {v4.8h, v5.8h, v6.8h, v7.8h}, [x4], #64
        sqadd           v20.8h, v20.8h, v4.8h
        sqadd           v21.8h, v21.8h, v5.8h
        sqadd           v22.8h, v22.8h, v6.8h
        sqadd           v23.8h, v23.8h, v7.8h
        sqrshrun        v18.8b, v20.8h, #7
        sqrshrun2       v18.16b, v21.8h, #7
        sqrshrun        v19.8b, v22.8h, #7
        sqrshrun2       v19.16b, v23.8h, #7
        st1             {v16.16b, v17.16b, v18.16b, v19.16b}, [x0], x1
        subs            w5, w5, #1
        b.ne            1b
        ret
endfunc

.macro epel_bi_v4_step src0, src1, src2, src3
        ld1             {\src3\().s}[0], [x2], x3
        calc_epelb      v4, \src0, \src1, \src2, \src3
        ld1             {v24.4h}, [x4], x10
        sqadd           v4.8h, v4.8h, v24.8h
        sqrshrun        v4.8b, v4.8h, #7
        subs            w5, w5, #1
        st1             {v4.s}[0], [x0], x1
.endm

function ff_hevc_put_hevc_epel_bi_v4_8_neon, export=1
        load_epel_filterb x7, x6
        sub             x2, x2, x3
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
        ld1             {v16.s}[0], [x2], x3
        ld1             {v17.s}[0], [x2], x3
        ld1             {v18.s}[0], [x2], x3
1:      calc_all4 epel_bi_v4_step
2:      ret
endfunc

.macro epel_bi_v6_step src0, src1, src2, src3
        ld1             {\src3\().8b}, [x2], x3
        calc_epelb      v4, \src0, \src1, \src2, \src3
        ld1             {v24.8h}, [x4], x10
        sqadd           v4.8h, v4.8h, v24.8h
        sqrshrun        v4.8b, v4.8h, #7
        st1             {v4.s}[0], [x0], #4
        subs            w5, w5, #1
        st1             {v4.h}[2], [x0], x1
.endm

function ff_hevc_put_hevc_epel_bi_v6_8_neon, export=1
        load_epel_filterb x7, x6
        sub             x2, x2, x3
        sub             x1, x1, #4
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
        ld1             {v16.8b}, [x2], x3
        ld1             {v17.8b}, [x2], x3
        ld1             {v18.8b}, [x2], x3
1:      calc_all4 epel_bi_v6_step
2:      ret
endfunc

.macro epel_bi_v8_step src0, src1, src2, src3
        ld1             {\src3\().8b}, [x2], x3
        calc_epelb      v4, \src0, \src1, \src2, \src3
        ld1             {v24.8h}, [x4], x10
        sqadd           v4.8h, v4.8h, v24.8h
        sqrshrun        v4.8b, v4.8h, #7
        subs            w5, w5, #1
        st1             {v4.8b}, [x0], x1
.endm

function ff_hevc_put_hevc_epel_bi_v8_8_neon, export=1
        load_epel_filterb x7, x6
        sub             x2, x2, x3
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
        ld1             {v16.8b}, [x2], x3
        ld1             {v17.8b}, [x2], x3
        ld1             {v18.8b}, [x2], x3
1:      calc_all4 epel_bi_v8_step
2:      ret
endfunc

.macro epel_bi_v12_step src0, src1, src2, src3
        ld1             {\src3\().16b}, [x2], x3
        calc_epelb      v4, \src0, \src1, \src2, \src3
        calc_epelb2     v5, \src0, \src1, \src2, \src3
        ld1             {v24.8h, v25.8h}, [x4], x10
        sqadd           v4.8h, v4.8h, v24.8h
        sqadd           v5.8h, v5.8h, v25.8h
        sqrshrun        v4.8b, v4.8h, #7
        sqrshrun2       v4.16b, v5.8h, #7
        st1             {v4.8b}, [x0], #8
        subs            w5, w5, #1
        st1             {v4.s}[2], [x0], x1
.endm

function ff_hevc_put_hevc_epel_bi_v12_8_neon, export=1
        load_epel_filterb x7, x6
        sub             x1, x1, #8
        sub             x2, x2, x3
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
        ld1             {v16.16b}, [x2], x3
        ld1             {v17.16b}, [x2], x3
        ld1             {v18.16b}, [x2], x3
1:      calc_all4 epel_bi_v12_step
2:      ret
endfunc

.macro epel_bi_v16_step src0, src1, src2, src3
        ld1             {\src3\().16b}, [x2], x3
        calc_epelb      v4, \src0, \src1, \src2, \src3
        calc_epelb2     v5, \src0, \src1, \src2, \src3
        ld1             {v24.8h, v25.8h}, [x4], x10
        sqadd           v4.8h, v4.8h, v24.8h
        sqadd           v5.8h, v5.8h, v25.8h
        sqrshrun        v4.8b, v4.8h, #7
        sqrshrun2       v4.16b, v5.8h, #7
        st1             {v4.16b}, [x0], x1
        subs            w5, w5, #1
.endm

function ff_hevc_put_hevc_epel_bi_v16_8_neon, export=1
        load_epel_filterb x7, x6
        sub             x2, x2, x3
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
        ld1             {v16.16b}, [x2], x3
        ld1             {v17.16b}, [x2], x3
        ld1             {v18.16b}, [x2], x3
1:      calc_all4 epel_bi_v16_step
2:      ret
endfunc

.macro epel_bi_v24_step src0, src1, src2, src3, src4, src5, src6, src7, src8, src9, src10, src11
        ld1             {\src9\().8b, \src10\().8b, \src11\().8b}, [x2], x3
        calc_epelb      v4, \src0, \src3, \src6, \src9
        calc_epelb      v5, \src1, \src4, \src7, \src10
        calc_epelb      v6, \src2, \src5, \src8, \src11
        ld1             {v28.8h, v29.8h, v30.8h}, [x4], x10
        sqadd           v4.8h, v4.8h, v28.8h
        sqadd           v5.8h, v5.8h, v29.8h
        sqadd           v6.8h, v6.8h, v30.8h
        sqrshrun        v4.8b, v4.8h, #7
        sqrshrun        v5.8b, v5.8h, #7
        sqrshrun        v6.8b, v6.8h, #7
        subs            w5, w5, #1
        st1             {v4.8b, v5.8b, v6.8b}, [x0], x1
.endm

function ff_hevc_put_hevc_epel_bi_v24_8_neon, export=1
        load_epel_filterb x7, x6
        sub             x2, x2, x3
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
        ld1             {v16.8b, v17.8b, v18.8b}, [x2], x3
        ld1             {v19.8b, v20.8b, v21.8b}, [x2], x3
        ld1             {v22.8b, v23.8b, v24.8b}, [x2], x3
1:      calc_all12 epel_bi_v24_step
2:      ret
endfunc

.macro epel_bi_v32_step src0, src1, src2, src3, src4, src5, src6, src7
        ld1             {\src6\().16b, \src7\().16b}, [x2], x3
        calc_epelb      v4, \src0, \src2, \src4, \src6
        calc_epelb2     v5, \src0, \src2, \src4, \src6
        calc_epelb      v6, \src1, \src3, \src5, \src7
        calc_epelb2     v7, \src1, \src3, \src5, \src7
        ld1             {v24.8h-v27.8h}, [x4], x10
        sqadd           v4.8h, v4.8h, v24.8h
        sqadd           v5.8h, v5.8h, v25.8h
        sqadd           v6.8h, v6.8h, v26.8h
        sqadd           v7.8h, v7.8h, v27.8h
        sqrshrun        v4.8b, v4.8h, #7
        sqrshrun2       v4.16b, v5.8h, #7
        sqrshrun        v5.8b, v6.8h, #7
        sqrshrun2       v5.16b, v7.8h, #7
        st1             {v4.16b, v5.16b}, [x0], x1
        subs            w5, w5, #1
.endm

function ff_hevc_put_hevc_epel_bi_v32_8_neon, export=1
        load_epel_filterb x7, x6
        sub             x2, x2, x3
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
        ld1             {v16.16b, v17.16b}, [x2], x3
        ld1             {v18.16b, v19.16b}, [x2], x3
        ld1             {v20.16b, v21.16b}, [x2], x3
1:      calc_all8 epel_bi_v32_step
2:      ret
endfunc

function ff_hevc_put_hevc_epel_bi_v48_8_neon, export=1
        AARCH64_SIGN_LINK_REGISTER
        stp             x4, x5, [sp, #-64]!
        stp             x2, x3, [sp, #16]
        stp             x0, x1, [sp, #32]
        stp             x7, x30, [sp, #48]
        bl              X(ff_hevc_put_hevc_epel_bi_v24_8_neon)
        ldp             x4, x5, [sp]
        ldp             x2, x3, [sp, #16]
        ldp             x0, x1, [sp, #32]
        ldr             x7, [sp, #48]
        add             sp, sp, #48
        add             x0, x0, #24
        add             x2, x2, #24
        add             x4, x4, #48
        bl              X(ff_hevc_put_hevc_epel_bi_v24_8_neon)
        ldr             x30, [sp, #8]
        add             sp, sp, #16
        AARCH64_VALIDATE_LINK_REGISTER
        ret
endfunc

function ff_hevc_put_hevc_epel_bi_v64_8_neon, export=1
        AARCH64_SIGN_LINK_REGISTER
        stp             x4, x5, [sp, #-64]!
        stp             x2, x3, [sp, #16]
        stp             x0, x1, [sp, #32]
        stp             x7, x30, [sp, #48]
        bl              X(ff_hevc_put_hevc_epel_bi_v32_8_neon)
        ldp             x4, x5, [sp]
        ldp             x2, x3, [sp, #16]
        ldp             x0, x1, [sp, #32]
        ldr             x7, [sp, #48]
        add             sp, sp, #48
        add             x0, x0, #32
        add             x2, x2, #32
        add             x4, x4, #64
        bl              X(ff_hevc_put_hevc_epel_bi_v32_8_neon)
        ldr             x30, [sp, #8]
        add             sp, sp, #16
        AARCH64_VALIDATE_LINK_REGISTER
        ret
endfunc

.macro epel_v4_step src0, src1, src2, src3
        ld1             {\src3\().s}[0], [x1], x2
        calc_epelb      v4, \src0, \src1, \src2, \src3
        subs            w3, w3, #1
        st1             {v4.4h}, [x0], x10
.endm

function ff_hevc_put_hevc_epel_v4_8_neon, export=1
        load_epel_filterb x5, x4
        sub             x1, x1, x2
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
        ldr             s16, [x1]
        ldr             s17, [x1, x2]
        add             x1, x1, x2, lsl #1
        ld1             {v18.s}[0], [x1], x2
1:      calc_all4 epel_v4_step
2:      ret
endfunc

.macro epel_v6_step src0, src1, src2, src3
        ld1             {\src3\().8b}, [x1], x2
        calc_epelb      v4, \src0, \src1, \src2, \src3
        st1             {v4.d}[0], [x0], #8
        subs            w3, w3, #1
        st1             {v4.s}[2], [x0], x10
.endm

function ff_hevc_put_hevc_epel_v6_8_neon, export=1
        load_epel_filterb x5, x4
        sub             x1, x1, x2
        mov             x10, #(HEVC_MAX_PB_SIZE * 2 - 8)
        ldr             d16, [x1]
        ldr             d17, [x1, x2]
        add             x1, x1, x2, lsl #1
        ld1             {v18.8b}, [x1], x2
1:      calc_all4 epel_v6_step
2:      ret
endfunc

.macro epel_v8_step src0, src1, src2, src3
        ld1             {\src3\().8b}, [x1], x2
        calc_epelb      v4, \src0, \src1, \src2, \src3
        subs            w3, w3, #1
        st1             {v4.8h}, [x0], x10
.endm

function ff_hevc_put_hevc_epel_v8_8_neon, export=1
        load_epel_filterb x5, x4
        sub             x1, x1, x2
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
        ldr             d16, [x1]
        ldr             d17, [x1, x2]
        add             x1, x1, x2, lsl #1
        ld1             {v18.8b}, [x1], x2
1:      calc_all4 epel_v8_step
2:      ret
endfunc

.macro epel_v12_step src0, src1, src2, src3
        ld1             {\src3\().16b}, [x1], x2
        calc_epelb      v4, \src0, \src1, \src2, \src3
        calc_epelb2     v5, \src0, \src1, \src2, \src3
        str             q4, [x0]
        subs            w3, w3, #1
        str             d5, [x0, #16]
        add             x0, x0, x10
.endm

function ff_hevc_put_hevc_epel_v12_8_neon, export=1
        load_epel_filterb x5, x4
        sub             x1, x1, x2
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
        ldr             q16, [x1]
        ldr             q17, [x1, x2]
        add             x1, x1, x2, lsl #1
        ld1             {v18.16b}, [x1], x2
1:      calc_all4 epel_v12_step
2:      ret
endfunc

.macro epel_v16_step src0, src1, src2, src3
        ld1             {\src3\().16b}, [x1], x2
        calc_epelb      v4, \src0, \src1, \src2, \src3
        calc_epelb2     v5, \src0, \src1, \src2, \src3
        subs            w3, w3, #1
        st1             {v4.8h, v5.8h}, [x0], x10
.endm

function ff_hevc_put_hevc_epel_v16_8_neon, export=1
        load_epel_filterb x5, x4
        sub             x1, x1, x2
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
        ldr             q16, [x1]
        ldr             q17, [x1, x2]
        add             x1, x1, x2, lsl #1
        ld1             {v18.16b}, [x1], x2
1:      calc_all4 epel_v16_step
2:      ret
endfunc

.macro epel_v24_step src0, src1, src2, src3, src4, src5, src6, src7, src8, src9, src10, src11
        ld1             {\src9\().8b, \src10\().8b, \src11\().8b}, [x1], x2
        calc_epelb      v4, \src0, \src3, \src6, \src9
        calc_epelb      v5, \src1, \src4, \src7, \src10
        calc_epelb      v6, \src2, \src5, \src8, \src11
        subs            w3, w3, #1
        st1             {v4.8h-v6.8h}, [x0], x10
.endm

function ff_hevc_put_hevc_epel_v24_8_neon, export=1
        load_epel_filterb x5, x4
        sub             x1, x1, x2
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
        ld1             {v16.8b, v17.8b, v18.8b}, [x1], x2
        ld1             {v19.8b, v20.8b, v21.8b}, [x1], x2
        ld1             {v22.8b, v23.8b, v24.8b}, [x1], x2
1:      calc_all12 epel_v24_step
2:      ret
endfunc

.macro epel_v32_step src0, src1, src2, src3, src4, src5, src6, src7
        ld1             {\src6\().16b, \src7\().16b}, [x1], x2
        calc_epelb      v4, \src0, \src2, \src4, \src6
        calc_epelb2     v5, \src0, \src2, \src4, \src6
        calc_epelb      v6, \src1, \src3, \src5, \src7
        calc_epelb2     v7, \src1, \src3, \src5, \src7
        subs            w3, w3, #1
        st1             {v4.8h-v7.8h}, [x0], x10
.endm

function ff_hevc_put_hevc_epel_v32_8_neon, export=1
        load_epel_filterb x5, x4
        sub             x1, x1, x2
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
        ld1             {v16.16b, v17.16b}, [x1], x2
        ld1             {v18.16b, v19.16b}, [x1], x2
        ld1             {v20.16b, v21.16b}, [x1], x2
1:      calc_all8 epel_v32_step
2:      ret
endfunc

.macro epel_v48_step src0, src1, src2, src3, src4, src5, src6, src7, src8, src9, src10, src11
        ld1             {\src9\().16b, \src10\().16b, \src11\().16b}, [x1], x2
        calc_epelb      v4,  \src0, \src3, \src6, \src9
        calc_epelb2     v5,  \src0, \src3, \src6, \src9
        calc_epelb      v6,  \src1, \src4, \src7, \src10
        calc_epelb2     v7,  \src1, \src4, \src7, \src10
        calc_epelb      v28, \src2, \src5, \src8, \src11
        calc_epelb2     v29, \src2, \src5, \src8, \src11
        st1             {v4.8h-v7.8h}, [x0], #64
        subs            w3, w3, #1
        st1             {v28.8h-v29.8h}, [x0], x10
.endm

function ff_hevc_put_hevc_epel_v48_8_neon, export=1
        load_epel_filterb x5, x4
        sub             x1, x1, x2
        mov             x10, #64
        ld1             {v16.16b, v17.16b, v18.16b}, [x1], x2
        ld1             {v19.16b, v20.16b, v21.16b}, [x1], x2
        ld1             {v22.16b, v23.16b, v24.16b}, [x1], x2
1:      calc_all12 epel_v48_step
2:      ret
endfunc

.macro epel_v64_step src0, src1, src2, src3, src4, src5, src6, src7, src8, src9, src10, src11, src12, src13, src14, src15
        ld1             {\src12\().16b-\src15\().16b}, [x1], x2
        calc_epelb      v4,  \src0, \src4, \src8,  \src12
        calc_epelb2     v5,  \src0, \src4, \src8,  \src12
        calc_epelb      v6,  \src1, \src5, \src9,  \src13
        calc_epelb2     v7,  \src1, \src5, \src9,  \src13
        calc_epelb      v8,  \src2, \src6, \src10, \src14
        calc_epelb2     v9,  \src2, \src6, \src10, \src14
        calc_epelb      v10, \src3, \src7, \src11, \src15
        calc_epelb2     v11, \src3, \src7, \src11, \src15
        st1             {v4.8h-v7.8h}, [x0], #64
        subs            w3, w3, #1
        st1             {v8.8h-v11.8h}, [x0], #64
.endm

function ff_hevc_put_hevc_epel_v64_8_neon, export=1
        load_epel_filterb x5, x4
        sub             sp, sp, #32
        st1             {v8.8b-v11.8b}, [sp]
        sub             x1, x1, x2
        ld1             {v16.16b, v17.16b, v18.16b, v19.16b}, [x1], x2
        ld1             {v20.16b, v21.16b, v22.16b, v23.16b}, [x1], x2
        ld1             {v24.16b, v25.16b, v26.16b, v27.16b}, [x1], x2
1:      calc_all16 epel_v64_step
2:      ld1             {v8.8b-v11.8b}, [sp]
        add             sp, sp, #32
        ret
endfunc

.macro epel_uni_v4_step src0, src1, src2, src3
        ld1             {\src3\().s}[0], [x2], x3
        calc_epelb      v4, \src0, \src1, \src2, \src3
        sqrshrun        v4.8b, v4.8h, #6
        subs            w4, w4, #1
        st1             {v4.s}[0], [x0], x1
.endm

function ff_hevc_put_hevc_epel_uni_v4_8_neon, export=1
        load_epel_filterb x6, x5
        sub             x2, x2, x3
        ld1             {v16.s}[0], [x2], x3
        ld1             {v17.s}[0], [x2], x3
        ld1             {v18.s}[0], [x2], x3
1:      calc_all4 epel_uni_v4_step
2:      ret
endfunc

.macro epel_uni_v6_step src0, src1, src2, src3
        ld1             {\src3\().8b}, [x2], x3
        calc_epelb      v4, \src0, \src1, \src2, \src3
        sqrshrun        v4.8b, v4.8h, #6
        st1             {v4.s}[0], [x0], #4
        subs            w4, w4, #1
        st1             {v4.h}[2], [x0], x1
.endm

function ff_hevc_put_hevc_epel_uni_v6_8_neon, export=1
        load_epel_filterb x6, x5
        sub             x2, x2, x3
        sub             x1, x1, #4
        ld1             {v16.8b}, [x2], x3
        ld1             {v17.8b}, [x2], x3
        ld1             {v18.8b}, [x2], x3
1:      calc_all4 epel_uni_v6_step
2:      ret
endfunc

.macro epel_uni_v8_step src0, src1, src2, src3
        ld1             {\src3\().8b}, [x2], x3
        calc_epelb      v4, \src0, \src1, \src2, \src3
        sqrshrun        v4.8b,  v4.8h, #6
        subs            w4, w4, #1
        st1             {v4.8b}, [x0], x1
.endm

function ff_hevc_put_hevc_epel_uni_v8_8_neon, export=1
        load_epel_filterb x6, x5
        sub             x2, x2, x3
        ld1             {v16.8b}, [x2], x3
        ld1             {v17.8b}, [x2], x3
        ld1             {v18.8b}, [x2], x3
1:      calc_all4 epel_uni_v8_step
2:      ret
endfunc

.macro epel_uni_v12_step src0, src1, src2, src3
        ld1             {\src3\().16b}, [x2], x3
        calc_epelb      v4, \src0, \src1, \src2, \src3
        calc_epelb2     v5, \src0, \src1, \src2, \src3
        sqrshrun        v4.8b,  v4.8h, #6
        sqrshrun2       v4.16b,  v5.8h, #6
        subs            w4, w4, #1
        st1             {v4.8b}, [x0], #8
        st1             {v4.s}[2], [x0], x1
.endm

function ff_hevc_put_hevc_epel_uni_v12_8_neon, export=1
        load_epel_filterb x6, x5
        sub             x2, x2, x3
        sub             x1, x1, #8
        ld1             {v16.16b}, [x2], x3
        ld1             {v17.16b}, [x2], x3
        ld1             {v18.16b}, [x2], x3
1:      calc_all4 epel_uni_v12_step
2:      ret
endfunc

.macro epel_uni_v16_step src0, src1, src2, src3
        ld1             {\src3\().16b}, [x2], x3
        calc_epelb      v4, \src0, \src1, \src2, \src3
        calc_epelb2     v5, \src0, \src1, \src2, \src3
        sqrshrun        v4.8b,  v4.8h, #6
        sqrshrun2       v4.16b,  v5.8h, #6
        subs            w4, w4, #1
        st1             {v4.16b}, [x0], x1
.endm

function ff_hevc_put_hevc_epel_uni_v16_8_neon, export=1
        load_epel_filterb x6, x5
        sub             x2, x2, x3
        ld1             {v16.16b}, [x2], x3
        ld1             {v17.16b}, [x2], x3
        ld1             {v18.16b}, [x2], x3
1:      calc_all4 epel_uni_v16_step
2:      ret
endfunc

.macro epel_uni_v24_step src0, src1, src2, src3, src4, src5, src6, src7, src8, src9, src10, src11
        ld1             {\src9\().8b, \src10\().8b, \src11\().8b}, [x2], x3
        calc_epelb      v4, \src0, \src3, \src6, \src9
        calc_epelb      v5, \src1, \src4, \src7, \src10
        calc_epelb      v6, \src2, \src5, \src8, \src11
        sqrshrun        v4.8b,  v4.8h, #6
        sqrshrun        v5.8b,  v5.8h, #6
        sqrshrun        v6.8b,  v6.8h, #6
        subs            w4, w4, #1
        st1             {v4.8b-v6.8b}, [x0], x1
.endm

function ff_hevc_put_hevc_epel_uni_v24_8_neon, export=1
        load_epel_filterb x6, x5
        sub             x2, x2, x3
        ld1             {v16.8b, v17.8b, v18.8b}, [x2], x3
        ld1             {v19.8b, v20.8b, v21.8b}, [x2], x3
        ld1             {v22.8b, v23.8b, v24.8b}, [x2], x3
1:      calc_all12 epel_uni_v24_step
2:      ret
endfunc

.macro epel_uni_v32_step src0, src1, src2, src3, src4, src5, src6, src7
        ld1             {\src6\().16b, \src7\().16b}, [x2], x3
        calc_epelb      v4, \src0, \src2, \src4, \src6
        calc_epelb2     v5, \src0, \src2, \src4, \src6
        calc_epelb      v6, \src1, \src3, \src5, \src7
        calc_epelb2     v7, \src1, \src3, \src5, \src7
        sqrshrun        v4.8b,  v4.8h, #6
        sqrshrun2       v4.16b, v5.8h, #6
        sqrshrun        v5.8b,  v6.8h, #6
        sqrshrun2       v5.16b, v7.8h, #6
        subs            w4, w4, #1
        st1             {v4.16b, v5.16b}, [x0], x1
.endm

function ff_hevc_put_hevc_epel_uni_v32_8_neon, export=1
        load_epel_filterb x6, x5
        sub             x2, x2, x3
        ld1             {v16.16b, v17.16b}, [x2], x3
        ld1             {v18.16b, v19.16b}, [x2], x3
        ld1             {v20.16b, v21.16b}, [x2], x3
1:      calc_all8 epel_uni_v32_step
2:      ret
endfunc

.macro epel_uni_v48_step src0, src1, src2, src3, src4, src5, src6, src7, src8, src9, src10, src11
        ld1             {\src9\().16b, \src10\().16b, \src11\().16b}, [x2], x3
        calc_epelb      v4,  \src0, \src3, \src6, \src9
        calc_epelb2     v5,  \src0, \src3, \src6, \src9
        calc_epelb      v6,  \src1, \src4, \src7, \src10
        calc_epelb2     v7,  \src1, \src4, \src7, \src10
        calc_epelb      v28, \src2, \src5, \src8, \src11
        calc_epelb2     v29, \src2, \src5, \src8, \src11
        sqrshrun        v4.8b,  v4.8h, #6
        sqrshrun2       v4.16b, v5.8h, #6
        sqrshrun        v5.8b,  v6.8h, #6
        sqrshrun2       v5.16b, v7.8h, #6
        sqrshrun        v6.8b,  v28.8h, #6
        sqrshrun2       v6.16b, v29.8h, #6
        subs            w4, w4, #1
        st1             {v4.16b, v5.16b, v6.16b}, [x0], x1
.endm

function ff_hevc_put_hevc_epel_uni_v48_8_neon, export=1
        load_epel_filterb x6, x5
        sub             x2, x2, x3
        ld1             {v16.16b, v17.16b, v18.16b}, [x2], x3
        ld1             {v19.16b, v20.16b, v21.16b}, [x2], x3
        ld1             {v22.16b, v23.16b, v24.16b}, [x2], x3
1:      calc_all12 epel_uni_v48_step
2:      ret
endfunc

.macro epel_uni_v64_step src0, src1, src2, src3, src4, src5, src6, src7, src8, src9, src10, src11, src12, src13, src14, src15
        ld1             {\src12\().16b, \src13\().16b, \src14\().16b, \src15\().16b}, [x2], x3
        calc_epelb      v10, \src3, \src7, \src11, \src15
        calc_epelb2     v11, \src3, \src7, \src11, \src15
        calc_epelb      v4,  \src0, \src4, \src8,  \src12
        calc_epelb2     v5,  \src0, \src4, \src8,  \src12
        calc_epelb      v6,  \src1, \src5, \src9,  \src13
        calc_epelb2     v7,  \src1, \src5, \src9,  \src13
        calc_epelb      v8,  \src2, \src6, \src10, \src14
        calc_epelb2     v9,  \src2, \src6, \src10, \src14
        sqrshrun        v4.8b,  v4.8h, #6
        sqrshrun2       v4.16b, v5.8h, #6
        sqrshrun        v5.8b,  v6.8h, #6
        sqrshrun2       v5.16b, v7.8h, #6
        sqrshrun        v6.8b,  v8.8h, #6
        sqrshrun2       v6.16b, v9.8h, #6
        sqrshrun        v7.8b,  v10.8h, #6
        sqrshrun2       v7.16b, v11.8h, #6
        subs            w4, w4, #1
        st1             {v4.16b, v5.16b, v6.16b, v7.16b}, [x0], x1
.endm

function ff_hevc_put_hevc_epel_uni_v64_8_neon, export=1
        load_epel_filterb x6, x5
        sub             sp, sp, #32
        st1             {v8.8b-v11.8b}, [sp]
        sub             x2, x2, x3
        ld1             {v16.16b, v17.16b, v18.16b, v19.16b}, [x2], x3
        ld1             {v20.16b, v21.16b, v22.16b, v23.16b}, [x2], x3
        ld1             {v24.16b, v25.16b, v26.16b, v27.16b}, [x2], x3
1:      calc_all16 epel_uni_v64_step
2:      ld1             {v8.8b-v11.8b}, [sp], #32
        ret
endfunc

// =============================================================================
// Byte-domain NEON 1D Horizontal EPEL (HEVC: epel_h, epel_uni_h, epel_uni_w_h,
// epel_bi_w_h) + VVC 16-bit NEON + I8MM usmmla/usdot + Fused 2D EPEL HV
// =============================================================================

// --- HEVC Byte-Domain NEON epel_uni_h{4..64}_8_neon ---
// x0: dst, x1: dststride, x2: src, x3: srcstride, w4: height, x5: mx
function ff_hevc_put_hevc_epel_uni_h4_8_neon, export=1
        load_epel_filterb x5, x7
        sub             x2, x2, #1
1:      ldr             d16, [x2]
        add             x2, x2, x3
        ext             v17.8b, v16.8b, v16.8b, #1
        ext             v18.8b, v16.8b, v16.8b, #2
        ext             v19.8b, v16.8b, v16.8b, #3
        calc_epelb      v24, v16, v17, v18, v19
        sqrshrun        v24.8b, v24.8h, #6
        str             s24, [x0]
        add             x0, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_uni_h6_8_neon, export=1
        load_epel_filterb x5, x7
        sub             x2, x2, #1
        sub             x1, x1, #4
1:      ldr             q16, [x2]
        add             x2, x2, x3
        ext             v17.16b, v16.16b, v16.16b, #1
        ext             v18.16b, v16.16b, v16.16b, #2
        ext             v19.16b, v16.16b, v16.16b, #3
        calc_epelb      v24, v16, v17, v18, v19
        sqrshrun        v24.8b, v24.8h, #6
        str             s24, [x0], #4
        st1             {v24.h}[2], [x0], x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_uni_h8_8_neon, export=1
        load_epel_filterb x5, x7
        sub             x2, x2, #1
1:      ldr             q16, [x2]
        add             x2, x2, x3
        ext             v17.16b, v16.16b, v16.16b, #1
        ext             v18.16b, v16.16b, v16.16b, #2
        ext             v19.16b, v16.16b, v16.16b, #3
        calc_epelb      v24, v16, v17, v18, v19
        sqrshrun        v24.8b, v24.8h, #6
        str             d24, [x0]
        add             x0, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_uni_h12_8_neon, export=1
        load_epel_filterb x5, x7
        sub             x2, x2, #1
1:      ldr             q16, [x2]
        add             x2, x2, x3
        ext             v17.16b, v16.16b, v16.16b, #1
        ext             v18.16b, v16.16b, v16.16b, #2
        ext             v19.16b, v16.16b, v16.16b, #3
        calc_epelb      v24, v16, v17, v18, v19
        calc_epelb2     v25, v16, v17, v18, v19
        sqrshrun        v24.8b, v24.8h, #6
        sqrshrun        v25.8b, v25.8h, #6
        str             d24, [x0]
        str             s25, [x0, #8]
        add             x0, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_uni_h16_8_neon, export=1
        load_epel_filterb x5, x7
        sub             x2, x2, #1
1:      ldr             q16, [x2]
        ldr             s20, [x2, #16]
        add             x2, x2, x3
        ext             v17.16b, v16.16b, v20.16b, #1
        ext             v18.16b, v16.16b, v20.16b, #2
        ext             v19.16b, v16.16b, v20.16b, #3
        calc_epelb      v24, v16, v17, v18, v19
        calc_epelb2     v25, v16, v17, v18, v19
        sqrshrun        v24.8b,  v24.8h, #6
        sqrshrun2       v24.16b, v25.8h, #6
        str             q24, [x0]
        add             x0, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_uni_h24_8_neon, export=1
        load_epel_filterb x5, x7
        sub             x2, x2, #1
1:      ldp             q16, q20, [x2]
        add             x2, x2, x3
        ext             v17.16b, v16.16b, v20.16b, #1
        ext             v18.16b, v16.16b, v20.16b, #2
        ext             v19.16b, v16.16b, v20.16b, #3
        calc_epelb      v24, v16, v17, v18, v19
        calc_epelb2     v25, v16, v17, v18, v19
        ext             v17.16b, v20.16b, v20.16b, #1
        ext             v18.16b, v20.16b, v20.16b, #2
        ext             v19.16b, v20.16b, v20.16b, #3
        calc_epelb      v26, v20, v17, v18, v19
        sqrshrun        v24.8b,  v24.8h, #6
        sqrshrun2       v24.16b, v25.8h, #6
        sqrshrun        v26.8b,  v26.8h, #6
        str             q24, [x0]
        str             d26, [x0, #16]
        add             x0, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_uni_h32_8_neon, export=1
        load_epel_filterb x5, x7
        sub             x2, x2, #1
1:      ldp             q16, q17, [x2]
        ldr             s18, [x2, #32]
        add             x2, x2, x3
        ext             v19.16b, v16.16b, v17.16b, #1
        ext             v20.16b, v16.16b, v17.16b, #2
        ext             v21.16b, v16.16b, v17.16b, #3
        calc_epelb      v24, v16, v19, v20, v21
        calc_epelb2     v25, v16, v19, v20, v21
        ext             v19.16b, v17.16b, v18.16b, #1
        ext             v20.16b, v17.16b, v18.16b, #2
        ext             v21.16b, v17.16b, v18.16b, #3
        calc_epelb      v26, v17, v19, v20, v21
        calc_epelb2     v27, v17, v19, v20, v21
        sqrshrun        v24.8b,  v24.8h, #6
        sqrshrun2       v24.16b, v25.8h, #6
        sqrshrun        v26.8b,  v26.8h, #6
        sqrshrun2       v26.16b, v27.8h, #6
        stp             q24, q26, [x0]
        add             x0, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_uni_h48_8_neon, export=1
        load_epel_filterb x5, x7
        sub             x2, x2, #1
1:      ld1             {v16.16b, v17.16b, v18.16b}, [x2]
        ldr             s19, [x2, #48]
        add             x2, x2, x3
        ext             v20.16b, v16.16b, v17.16b, #1
        ext             v21.16b, v16.16b, v17.16b, #2
        ext             v22.16b, v16.16b, v17.16b, #3
        calc_epelb      v24, v16, v20, v21, v22
        calc_epelb2     v25, v16, v20, v21, v22
        ext             v20.16b, v17.16b, v18.16b, #1
        ext             v21.16b, v17.16b, v18.16b, #2
        ext             v22.16b, v17.16b, v18.16b, #3
        calc_epelb      v26, v17, v20, v21, v22
        calc_epelb2     v27, v17, v20, v21, v22
        ext             v20.16b, v18.16b, v19.16b, #1
        ext             v21.16b, v18.16b, v19.16b, #2
        ext             v22.16b, v18.16b, v19.16b, #3
        calc_epelb      v28, v18, v20, v21, v22
        calc_epelb2     v29, v18, v20, v21, v22
        sqrshrun        v24.8b,  v24.8h, #6
        sqrshrun2       v24.16b, v25.8h, #6
        sqrshrun        v25.8b,  v26.8h, #6
        sqrshrun2       v25.16b, v27.8h, #6
        sqrshrun        v26.8b,  v28.8h, #6
        sqrshrun2       v26.16b, v29.8h, #6
        st1             {v24.16b, v25.16b, v26.16b}, [x0], x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_uni_h64_8_neon, export=1
        load_epel_filterb x5, x7
        sub             x2, x2, #1
1:      ld1             {v16.16b, v17.16b, v18.16b, v19.16b}, [x2]
        ldr             s20, [x2, #64]
        add             x2, x2, x3
        ext             v21.16b, v16.16b, v17.16b, #1
        ext             v22.16b, v16.16b, v17.16b, #2
        ext             v23.16b, v16.16b, v17.16b, #3
        calc_epelb      v24, v16, v21, v22, v23
        calc_epelb2     v25, v16, v21, v22, v23
        ext             v21.16b, v17.16b, v18.16b, #1
        ext             v22.16b, v17.16b, v18.16b, #2
        ext             v23.16b, v17.16b, v18.16b, #3
        calc_epelb      v26, v17, v21, v22, v23
        calc_epelb2     v27, v17, v21, v22, v23
        sqrshrun        v28.8b,  v24.8h, #6
        sqrshrun2       v28.16b, v25.8h, #6
        sqrshrun        v29.8b,  v26.8h, #6
        sqrshrun2       v29.16b, v27.8h, #6
        ext             v21.16b, v18.16b, v19.16b, #1
        ext             v22.16b, v18.16b, v19.16b, #2
        ext             v23.16b, v18.16b, v19.16b, #3
        calc_epelb      v24, v18, v21, v22, v23
        calc_epelb2     v25, v18, v21, v22, v23
        ext             v21.16b, v19.16b, v20.16b, #1
        ext             v22.16b, v19.16b, v20.16b, #2
        ext             v23.16b, v19.16b, v20.16b, #3
        calc_epelb      v26, v19, v21, v22, v23
        calc_epelb2     v27, v19, v21, v22, v23
        sqrshrun        v30.8b,  v24.8h, #6
        sqrshrun2       v30.16b, v25.8h, #6
        sqrshrun        v31.8b,  v26.8h, #6
        sqrshrun2       v31.16b, v27.8h, #6
        st1             {v28.16b, v29.16b, v30.16b, v31.16b}, [x0], x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

// --- VVC 16-bit NEON epel_h{4,8,16,32}_8_neon (signed filter support) ---
.macro EPEL_H_HEADER
        movrel          x5, epel_filters
        add             x5, x5, x4, lsl #2
        ld1r            {v30.4s}, [x5]
        sub             x1, x1, #1
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
.endm

.macro VVC_EPEL_H_HEADER
        ld1r            {v30.4s}, [x4]
        sub             x1, x1, #1
        mov             x10, #(VVC_MAX_PB_SIZE * 2)
.endm

function ff_vvc_put_epel_h4_8_neon, export=1
        VVC_EPEL_H_HEADER
        sxtl            v0.8h,   v30.8b
1:      ld1             {v4.8b}, [x1], x2
        subs            w3,  w3,  #1
        uxtl            v4.8h,   v4.8b
        ext             v5.16b,  v4.16b,  v4.16b,  #2
        ext             v6.16b,  v4.16b,  v4.16b,  #4
        ext             v7.16b,  v4.16b,  v4.16b,  #6
        mul             v16.4h,  v4.4h,   v0.h[0]
        mla             v16.4h,  v5.4h,   v0.h[1]
        mla             v16.4h,  v6.4h,   v0.h[2]
        mla             v16.4h,  v7.4h,   v0.h[3]
        st1             {v16.4h}, [x0], x10
        b.ne            1b
        ret
endfunc

function ff_vvc_put_epel_h8_8_neon, export=1
        VVC_EPEL_H_HEADER
        sxtl            v0.8h,   v30.8b
1:      ld1             {v3.16b},  [x1], x2
        subs            w3,  w3,  #1
        uxtl2           v4.8h,   v3.16b
        uxtl            v3.8h,   v3.8b
        ext             v5.16b,  v3.16b,  v4.16b,  #2
        ext             v6.16b,  v3.16b,  v4.16b,  #4
        ext             v7.16b,  v3.16b,  v4.16b,  #6
        mul             v16.8h,  v3.8h,   v0.h[0]
        mla             v16.8h,  v5.8h,   v0.h[1]
        mla             v16.8h,  v6.8h,   v0.h[2]
        mla             v16.8h,  v7.8h,   v0.h[3]
        st1             {v16.8h},   [x0], x10
        b.ne            1b
        ret
endfunc

function ff_vvc_put_epel_h16_8_neon, export=1
        VVC_EPEL_H_HEADER
        sxtl            v0.8h,   v30.8b
1:      ld1             {v1.8b, v2.8b, v3.8b}, [x1], x2
        subs            w3,  w3,  #1
        uxtl            v1.8h,   v1.8b
        uxtl            v2.8h,   v2.8b
        uxtl            v3.8h,   v3.8b
        ext             v5.16b,  v1.16b,  v2.16b,  #2
        ext             v6.16b,  v1.16b,  v2.16b,  #4
        ext             v7.16b,  v1.16b,  v2.16b,  #6
        ext             v20.16b, v2.16b,  v3.16b,  #2
        ext             v21.16b, v2.16b,  v3.16b,  #4
        ext             v22.16b, v2.16b,  v3.16b,  #6
        mul             v16.8h,  v1.8h,   v0.h[0]
        mla             v16.8h,  v5.8h,   v0.h[1]
        mla             v16.8h,  v6.8h,   v0.h[2]
        mla             v16.8h,  v7.8h,   v0.h[3]
        mul             v17.8h,  v2.8h,   v0.h[0]
        mla             v17.8h,  v20.8h,  v0.h[1]
        mla             v17.8h,  v21.8h,  v0.h[2]
        mla             v17.8h,  v22.8h,  v0.h[3]
        st1             {v16.8h, v17.8h}, [x0], x10
        b.ne            1b
        ret
endfunc

function ff_vvc_put_epel_h32_8_neon, export=1
        VVC_EPEL_H_HEADER
        ld1             {v1.8b}, [x1], #8
        sub             x2,  x2,  w6, uxtw
        mov             w7,  w6
        sub             x2,  x2,  #8
        sub             x10, x10, w6, uxtw #1
        sxtl            v0.8h,   v30.8b
        uxtl            v1.8h,   v1.8b
1:      ld1             {v2.8b, v3.8b}, [x1], #16
        subs            w6,  w6,  #16
        uxtl            v2.8h,   v2.8b
        uxtl            v3.8h,   v3.8b
        ext             v5.16b,  v1.16b,  v2.16b,  #2
        ext             v6.16b,  v1.16b,  v2.16b,  #4
        ext             v7.16b,  v1.16b,  v2.16b,  #6
        ext             v20.16b, v2.16b,  v3.16b,  #2
        ext             v21.16b, v2.16b,  v3.16b,  #4
        ext             v22.16b, v2.16b,  v3.16b,  #6
        mul             v16.8h,  v1.8h,   v0.h[0]
        mla             v16.8h,  v5.8h,   v0.h[1]
        mla             v16.8h,  v6.8h,   v0.h[2]
        mla             v16.8h,  v7.8h,   v0.h[3]
        mul             v17.8h,  v2.8h,   v0.h[0]
        mla             v17.8h,  v20.8h,  v0.h[1]
        mla             v17.8h,  v21.8h,  v0.h[2]
        mla             v17.8h,  v22.8h,  v0.h[3]
        st1             {v16.8h, v17.8h}, [x0], #32
        mov             v1.16b,  v3.16b
        b.gt            1b
        subs            w3,  w3,  #1
        add             x1,  x1,  x2
        b.le            9f
        ld1             {v1.8b}, [x1], #8
        mov             w6,  w7
        add             x0,  x0,  x10
        uxtl            v1.8h,   v1.8b
        b               1b
9:      ret
endfunc

// --- HEVC Byte-Domain NEON epel_h{4..64}_8_neon ---
// x0: dst(int16_t*), x1: src, x2: srcstride, w3: height, x4: mx
function ff_hevc_put_hevc_epel_h4_8_neon, export=1
        load_epel_filterb x4, x5
        sub             x1, x1, #1
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
1:      ldr             d16, [x1]
        add             x1, x1, x2
        ext             v17.8b, v16.8b, v16.8b, #1
        ext             v18.8b, v16.8b, v16.8b, #2
        ext             v19.8b, v16.8b, v16.8b, #3
        calc_epelb      v24, v16, v17, v18, v19
        str             d24, [x0]
        add             x0, x0, x10
        subs            w3, w3, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_h6_8_neon, export=1
        load_epel_filterb x4, x5
        sub             x1, x1, #1
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
1:      ldr             q16, [x1]
        add             x1, x1, x2
        ext             v17.16b, v16.16b, v16.16b, #1
        ext             v18.16b, v16.16b, v16.16b, #2
        ext             v19.16b, v16.16b, v16.16b, #3
        calc_epelb      v24, v16, v17, v18, v19
        str             d24, [x0]
        add             x6, x0, #8
        st1             {v24.s}[2], [x6]
        add             x0, x0, x10
        subs            w3, w3, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_h8_8_neon, export=1
        load_epel_filterb x4, x5
        sub             x1, x1, #1
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
1:      ldr             q16, [x1]
        add             x1, x1, x2
        ext             v17.16b, v16.16b, v16.16b, #1
        ext             v18.16b, v16.16b, v16.16b, #2
        ext             v19.16b, v16.16b, v16.16b, #3
        calc_epelb      v24, v16, v17, v18, v19
        str             q24, [x0]
        add             x0, x0, x10
        subs            w3, w3, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_h12_8_neon, export=1
        load_epel_filterb x4, x5
        sub             x1, x1, #1
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
1:      ldr             q16, [x1]
        add             x1, x1, x2
        ext             v17.16b, v16.16b, v16.16b, #1
        ext             v18.16b, v16.16b, v16.16b, #2
        ext             v19.16b, v16.16b, v16.16b, #3
        calc_epelb      v24, v16, v17, v18, v19
        calc_epelb2     v25, v16, v17, v18, v19
        str             q24, [x0]
        str             d25, [x0, #16]
        add             x0, x0, x10
        subs            w3, w3, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_h16_8_neon, export=1
        load_epel_filterb x4, x5
        sub             x1, x1, #1
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
1:      ldr             q16, [x1]
        ldr             s20, [x1, #16]
        add             x1, x1, x2
        ext             v17.16b, v16.16b, v20.16b, #1
        ext             v18.16b, v16.16b, v20.16b, #2
        ext             v19.16b, v16.16b, v20.16b, #3
        calc_epelb      v24, v16, v17, v18, v19
        calc_epelb2     v25, v16, v17, v18, v19
        stp             q24, q25, [x0]
        add             x0, x0, x10
        subs            w3, w3, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_h24_8_neon, export=1
        load_epel_filterb x4, x5
        sub             x1, x1, #1
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
1:      ldp             q16, q20, [x1]
        add             x1, x1, x2
        ext             v17.16b, v16.16b, v20.16b, #1
        ext             v18.16b, v16.16b, v20.16b, #2
        ext             v19.16b, v16.16b, v20.16b, #3
        calc_epelb      v24, v16, v17, v18, v19
        calc_epelb2     v25, v16, v17, v18, v19
        ext             v17.16b, v20.16b, v20.16b, #1
        ext             v18.16b, v20.16b, v20.16b, #2
        ext             v19.16b, v20.16b, v20.16b, #3
        calc_epelb      v26, v20, v17, v18, v19
        stp             q24, q25, [x0]
        str             q26, [x0, #32]
        add             x0, x0, x10
        subs            w3, w3, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_h32_8_neon, export=1
        load_epel_filterb x4, x5
        sub             x1, x1, #1
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
1:      ldp             q16, q17, [x1]
        ldr             s18, [x1, #32]
        add             x1, x1, x2
        ext             v19.16b, v16.16b, v17.16b, #1
        ext             v20.16b, v16.16b, v17.16b, #2
        ext             v21.16b, v16.16b, v17.16b, #3
        calc_epelb      v24, v16, v19, v20, v21
        calc_epelb2     v25, v16, v19, v20, v21
        ext             v19.16b, v17.16b, v18.16b, #1
        ext             v20.16b, v17.16b, v18.16b, #2
        ext             v21.16b, v17.16b, v18.16b, #3
        calc_epelb      v26, v17, v19, v20, v21
        calc_epelb2     v27, v17, v19, v20, v21
        stp             q24, q25, [x0]
        stp             q26, q27, [x0, #32]
        add             x0, x0, x10
        subs            w3, w3, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_h48_8_neon, export=1
        load_epel_filterb x4, x5
        sub             x1, x1, #1
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
1:      ld1             {v16.16b, v17.16b, v18.16b}, [x1]
        ldr             s19, [x1, #48]
        add             x1, x1, x2
        ext             v20.16b, v16.16b, v17.16b, #1
        ext             v21.16b, v16.16b, v17.16b, #2
        ext             v22.16b, v16.16b, v17.16b, #3
        calc_epelb      v24, v16, v20, v21, v22
        calc_epelb2     v25, v16, v20, v21, v22
        ext             v20.16b, v17.16b, v18.16b, #1
        ext             v21.16b, v17.16b, v18.16b, #2
        ext             v22.16b, v17.16b, v18.16b, #3
        calc_epelb      v26, v17, v20, v21, v22
        calc_epelb2     v27, v17, v20, v21, v22
        ext             v20.16b, v18.16b, v19.16b, #1
        ext             v21.16b, v18.16b, v19.16b, #2
        ext             v22.16b, v18.16b, v19.16b, #3
        calc_epelb      v28, v18, v20, v21, v22
        calc_epelb2     v29, v18, v20, v21, v22
        stp             q24, q25, [x0]
        stp             q26, q27, [x0, #32]
        stp             q28, q29, [x0, #64]
        add             x0, x0, x10
        subs            w3, w3, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_h64_8_neon, export=1
        load_epel_filterb x4, x5
        sub             x1, x1, #1
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
1:      ld1             {v16.16b, v17.16b, v18.16b, v19.16b}, [x1]
        ldr             s20, [x1, #64]
        add             x1, x1, x2
        ext             v21.16b, v16.16b, v17.16b, #1
        ext             v22.16b, v16.16b, v17.16b, #2
        ext             v23.16b, v16.16b, v17.16b, #3
        calc_epelb      v24, v16, v21, v22, v23
        calc_epelb2     v25, v16, v21, v22, v23
        ext             v21.16b, v17.16b, v18.16b, #1
        ext             v22.16b, v17.16b, v18.16b, #2
        ext             v23.16b, v17.16b, v18.16b, #3
        calc_epelb      v26, v17, v21, v22, v23
        calc_epelb2     v27, v17, v21, v22, v23
        stp             q24, q25, [x0]
        stp             q26, q27, [x0, #32]
        ext             v21.16b, v18.16b, v19.16b, #1
        ext             v22.16b, v18.16b, v19.16b, #2
        ext             v23.16b, v18.16b, v19.16b, #3
        calc_epelb      v28, v18, v21, v22, v23
        calc_epelb2     v29, v18, v21, v22, v23
        ext             v21.16b, v19.16b, v20.16b, #1
        ext             v22.16b, v19.16b, v20.16b, #2
        ext             v23.16b, v19.16b, v20.16b, #3
        calc_epelb      v30, v19, v21, v22, v23
        calc_epelb2     v31, v19, v21, v22, v23
        stp             q28, q29, [x0, #64]
        stp             q30, q31, [x0, #96]
        add             x0, x0, x10
        subs            w3, w3, #1
        b.ne            1b
        ret
endfunc

// --- HEVC Byte-Domain NEON epel_uni_w_h{4..64}_8_neon ---
// x0=dst, x1=dststride, x2=src, x3=srcstride, w4=height, w5=denom, w6=wx, w7=ox, [sp]=mx
.macro EPEL_UNI_W_H_BSETUP
        ldr             x12, [sp]
        load_epel_filterb x12, x9
        sub             x2, x2, #1
        mov             w10, #-6
        sub             w10, w10, w5
        mov             v5.h[0], w6
        dup             v6.4s, w7
        dup             v7.4s, w10
.endm

.macro epel_uni_w_post8 val
        smull           v26.4s, \val\().4h, v5.h[0]
        smull2          v27.4s, \val\().8h, v5.h[0]
        sqrshl          v26.4s, v26.4s, v7.4s
        sqrshl          v27.4s, v27.4s, v7.4s
        sqadd           v26.4s, v26.4s, v6.4s
        sqadd           v27.4s, v27.4s, v6.4s
        sqxtn           \val\().4h, v26.4s
        sqxtn2          \val\().8h, v27.4s
        sqxtun          \val\().8b, \val\().8h
.endm

.macro epel_uni_w_post16 v_lo, v_hi, d_out
        smull           v26.4s, \v_lo\().4h, v5.h[0]
        smull2          v27.4s, \v_lo\().8h, v5.h[0]
        smull           v28.4s, \v_hi\().4h, v5.h[0]
        smull2          v29.4s, \v_hi\().8h, v5.h[0]
        sqrshl          v26.4s, v26.4s, v7.4s
        sqrshl          v27.4s, v27.4s, v7.4s
        sqrshl          v28.4s, v28.4s, v7.4s
        sqrshl          v29.4s, v29.4s, v7.4s
        sqadd           v26.4s, v26.4s, v6.4s
        sqadd           v27.4s, v27.4s, v6.4s
        sqadd           v28.4s, v28.4s, v6.4s
        sqadd           v29.4s, v29.4s, v6.4s
        sqxtn           v26.4h, v26.4s
        sqxtn2          v26.8h, v27.4s
        sqxtn           v28.4h, v28.4s
        sqxtn2          v28.8h, v29.4s
        sqxtun          \d_out\().8b,  v26.8h
        sqxtun2         \d_out\().16b, v28.8h
.endm

function ff_hevc_put_hevc_epel_uni_w_h4_8_neon, export=1
        EPEL_UNI_W_H_BSETUP
1:      ldr             d16, [x2]
        add             x2, x2, x3
        ext             v17.8b, v16.8b, v16.8b, #1
        ext             v18.8b, v16.8b, v16.8b, #2
        ext             v19.8b, v16.8b, v16.8b, #3
        calc_epelb      v24, v16, v17, v18, v19
        smull           v26.4s, v24.4h, v5.h[0]
        sqrshl          v26.4s, v26.4s, v7.4s
        sqadd           v26.4s, v26.4s, v6.4s
        sqxtn           v26.4h, v26.4s
        sqxtun          v26.8b, v26.8h
        str             s26, [x0]
        add             x0, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_uni_w_h6_8_neon, export=1
        EPEL_UNI_W_H_BSETUP
        sub             x1, x1, #4
1:      ldr             q16, [x2]
        add             x2, x2, x3
        ext             v17.16b, v16.16b, v16.16b, #1
        ext             v18.16b, v16.16b, v16.16b, #2
        ext             v19.16b, v16.16b, v16.16b, #3
        calc_epelb      v24, v16, v17, v18, v19
        epel_uni_w_post8 v24
        str             s24, [x0], #4
        st1             {v24.h}[2], [x0], x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_uni_w_h8_8_neon, export=1
        EPEL_UNI_W_H_BSETUP
1:      ldr             q16, [x2]
        add             x2, x2, x3
        ext             v17.16b, v16.16b, v16.16b, #1
        ext             v18.16b, v16.16b, v16.16b, #2
        ext             v19.16b, v16.16b, v16.16b, #3
        calc_epelb      v24, v16, v17, v18, v19
        epel_uni_w_post8 v24
        str             d24, [x0]
        add             x0, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_uni_w_h12_8_neon, export=1
        EPEL_UNI_W_H_BSETUP
1:      ldr             q16, [x2]
        add             x2, x2, x3
        ext             v17.16b, v16.16b, v16.16b, #1
        ext             v18.16b, v16.16b, v16.16b, #2
        ext             v19.16b, v16.16b, v16.16b, #3
        calc_epelb      v24, v16, v17, v18, v19
        calc_epelb2     v25, v16, v17, v18, v19
        smull           v26.4s, v24.4h, v5.h[0]
        smull2          v27.4s, v24.8h, v5.h[0]
        smull           v28.4s, v25.4h, v5.h[0]
        sqrshl          v26.4s, v26.4s, v7.4s
        sqrshl          v27.4s, v27.4s, v7.4s
        sqrshl          v28.4s, v28.4s, v7.4s
        sqadd           v26.4s, v26.4s, v6.4s
        sqadd           v27.4s, v27.4s, v6.4s
        sqadd           v28.4s, v28.4s, v6.4s
        sqxtn           v24.4h, v26.4s
        sqxtn2          v24.8h, v27.4s
        sqxtn           v25.4h, v28.4s
        sqxtun          v24.8b, v24.8h
        sqxtun          v25.8b, v25.8h
        str             d24, [x0]
        str             s25, [x0, #8]
        add             x0, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_uni_w_h16_8_neon, export=1
        EPEL_UNI_W_H_BSETUP
1:      ldr             q16, [x2]
        ldr             s20, [x2, #16]
        add             x2, x2, x3
        ext             v17.16b, v16.16b, v20.16b, #1
        ext             v18.16b, v16.16b, v20.16b, #2
        ext             v19.16b, v16.16b, v20.16b, #3
        calc_epelb      v24, v16, v17, v18, v19
        calc_epelb2     v25, v16, v17, v18, v19
        epel_uni_w_post16 v24, v25, v24
        str             q24, [x0]
        add             x0, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_uni_w_h24_8_neon, export=1
        EPEL_UNI_W_H_BSETUP
1:      ldp             q16, q20, [x2]
        add             x2, x2, x3
        ext             v17.16b, v16.16b, v20.16b, #1
        ext             v18.16b, v16.16b, v20.16b, #2
        ext             v19.16b, v16.16b, v20.16b, #3
        calc_epelb      v24, v16, v17, v18, v19
        calc_epelb2     v25, v16, v17, v18, v19
        epel_uni_w_post16 v24, v25, v30
        ext             v17.16b, v20.16b, v20.16b, #1
        ext             v18.16b, v20.16b, v20.16b, #2
        ext             v19.16b, v20.16b, v20.16b, #3
        calc_epelb      v24, v20, v17, v18, v19
        epel_uni_w_post8 v24
        str             q30, [x0]
        str             d24, [x0, #16]
        add             x0, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_uni_w_h32_8_neon, export=1
        EPEL_UNI_W_H_BSETUP
1:      ldp             q16, q17, [x2]
        ldr             s18, [x2, #32]
        add             x2, x2, x3
        ext             v19.16b, v16.16b, v17.16b, #1
        ext             v20.16b, v16.16b, v17.16b, #2
        ext             v21.16b, v16.16b, v17.16b, #3
        calc_epelb      v24, v16, v19, v20, v21
        calc_epelb2     v25, v16, v19, v20, v21
        epel_uni_w_post16 v24, v25, v30
        ext             v19.16b, v17.16b, v18.16b, #1
        ext             v20.16b, v17.16b, v18.16b, #2
        ext             v21.16b, v17.16b, v18.16b, #3
        calc_epelb      v24, v17, v19, v20, v21
        calc_epelb2     v25, v17, v19, v20, v21
        epel_uni_w_post16 v24, v25, v31
        stp             q30, q31, [x0]
        add             x0, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_uni_w_h48_8_neon, export=1
        EPEL_UNI_W_H_BSETUP
1:      ld1             {v16.16b, v17.16b, v18.16b}, [x2]
        ldr             s19, [x2, #48]
        add             x2, x2, x3
        ext             v20.16b, v16.16b, v17.16b, #1
        ext             v21.16b, v16.16b, v17.16b, #2
        ext             v22.16b, v16.16b, v17.16b, #3
        calc_epelb      v24, v16, v20, v21, v22
        calc_epelb2     v25, v16, v20, v21, v22
        epel_uni_w_post16 v24, v25, v16
        ext             v20.16b, v17.16b, v18.16b, #1
        ext             v21.16b, v17.16b, v18.16b, #2
        ext             v22.16b, v17.16b, v18.16b, #3
        calc_epelb      v24, v17, v20, v21, v22
        calc_epelb2     v25, v17, v20, v21, v22
        epel_uni_w_post16 v24, v25, v17
        ext             v20.16b, v18.16b, v19.16b, #1
        ext             v21.16b, v18.16b, v19.16b, #2
        ext             v22.16b, v18.16b, v19.16b, #3
        calc_epelb      v24, v18, v20, v21, v22
        calc_epelb2     v25, v18, v20, v21, v22
        epel_uni_w_post16 v24, v25, v18
        st1             {v16.16b, v17.16b, v18.16b}, [x0], x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_uni_w_h64_8_neon, export=1
        EPEL_UNI_W_H_BSETUP
1:      ld1             {v16.16b, v17.16b, v18.16b, v19.16b}, [x2]
        ldr             s20, [x2, #64]
        add             x2, x2, x3
        ext             v21.16b, v16.16b, v17.16b, #1
        ext             v22.16b, v16.16b, v17.16b, #2
        ext             v23.16b, v16.16b, v17.16b, #3
        calc_epelb      v24, v16, v21, v22, v23
        calc_epelb2     v25, v16, v21, v22, v23
        epel_uni_w_post16 v24, v25, v16
        ext             v21.16b, v17.16b, v18.16b, #1
        ext             v22.16b, v17.16b, v18.16b, #2
        ext             v23.16b, v17.16b, v18.16b, #3
        calc_epelb      v24, v17, v21, v22, v23
        calc_epelb2     v25, v17, v21, v22, v23
        epel_uni_w_post16 v24, v25, v17
        ext             v21.16b, v18.16b, v19.16b, #1
        ext             v22.16b, v18.16b, v19.16b, #2
        ext             v23.16b, v18.16b, v19.16b, #3
        calc_epelb      v24, v18, v21, v22, v23
        calc_epelb2     v25, v18, v21, v22, v23
        epel_uni_w_post16 v24, v25, v18
        ext             v21.16b, v19.16b, v20.16b, #1
        ext             v22.16b, v19.16b, v20.16b, #2
        ext             v23.16b, v19.16b, v20.16b, #3
        calc_epelb      v24, v19, v21, v22, v23
        calc_epelb2     v25, v19, v21, v22, v23
        epel_uni_w_post16 v24, v25, v19
        st1             {v16.16b, v17.16b, v18.16b, v19.16b}, [x0], x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc


// =============================================================================
// EPEL I8MM usmmla (narrow widths) + usdot+st4 (wide VVC) + Fused Rolling HV
// + 8-bit EPEL bi_w (h, v, hv) — LGPL-2.1+
// =============================================================================

const epel_usmmla_tables, align=4
        // +0: idx0 for pixels 0..3 ([s0..s7 | s2..s9])
        .byte  0,  1,  2,  3,  4,  5,  6,  7,  2,  3,  4,  5,  6,  7,  8,  9
        // +16: idx1 for pixels 4..7 ([s4..s11 | s6..s13])
        .byte  4,  5,  6,  7,  8,  9, 10, 11,  6,  7,  8,  9, 10, 11, 12, 13
        // +32: idx2 for pixels 8..11 within single 16B load ([s8..s15 | s10..s15,0,0])
        .byte  8,  9, 10, 11, 12, 13, 14, 15, 10, 11, 12, 13, 14, 15, 16, 16
        // +48: filter shuffle -> [f0,f1,f2,f3,0,0,0,0 | 0,f0,f1,f2,f3,0,0,0]
        .byte  0,  1,  2,  3, 16, 16, 16, 16, 16,  0,  1,  2,  3, 16, 16, 16
endconst

// Load epel usmmla filter matrix into v0 and idx0/idx1/idx2 into v1/v2/v3
.macro epel_usmmla_setup freg, tmp, is_vvc=0, need_idx2=0
        movrel          \tmp, epel_usmmla_tables
        ldp             q1, q2, [\tmp]
  .if \need_idx2
        ldr             q3, [\tmp, #32]
  .endif
        ldr             q30, [\tmp, #48]
  .if \is_vvc
        ldr             s0, [\freg]
  .else
        movrel          \tmp, epel_filters
        add             \tmp, \tmp, \freg, lsl #2
        ldr             s0, [\tmp]
  .endif
        tbl             v0.16b, {v0.16b}, v30.16b
.endm

// Load bi_w parameters: dst=x0, dststride=x1, src=x2, srcstride=x3, src2=x4,
// height=w5, denom=w6, wx0=w7. Outputs: x16=mx, x17=my, x10=128,
// v5.s[0]=wx1, v5.h[2]=wx0, v5.h[3]=wx1, v6.4s=(ox+1)<<(denom+6), v7.4s=-(denom+7)
.macro epel_load_bi_w_params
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
        mov             v5.s[0], w8
        mov             v5.h[2], w7
        mov             v5.h[3], w8
        add             w6, w6, #6              // log2Wd = denom + 6
        add             w9, w9, #1              // ox + 1
        lsl             w9, w9, w6              // (ox + 1) << log2Wd
        dup             v6.4s, w9
        add             w6, w6, #1              // log2Wd + 1
        neg             w6, w6
        dup             v7.4s, w6
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
.endm

// =============================================================================
// 1. I8MM 1D Horizontal EPEL (usmmla for narrow + usdot+st4 for wide VVC)
// =============================================================================
#if HAVE_I8MM
ENABLE_I8MM

.macro epel_usmmla_row16 d_lo, d_hi, sptr
        ldr             q24, [\sptr]
        ldr             q25, [\sptr, #8]
        tbl             v26.16b, {v24.16b}, v1.16b
        tbl             v27.16b, {v24.16b}, v2.16b
        tbl             v28.16b, {v25.16b}, v1.16b
        tbl             v29.16b, {v25.16b}, v2.16b
        movi            \d_lo\().16b, #0
        movi            v24.16b, #0
        movi            \d_hi\().16b, #0
        movi            v25.16b, #0
        usmmla          \d_lo\().4s, v26.16b, v0.16b
        usmmla          v24.4s, v27.16b, v0.16b
        usmmla          \d_hi\().4s, v28.16b, v0.16b
        usmmla          v25.4s, v29.16b, v0.16b
        xtn             \d_lo\().4h, \d_lo\().4s
        xtn2            \d_lo\().8h, v24.4s
        xtn             \d_hi\().4h, \d_hi\().4s
        xtn2            \d_hi\().8h, v25.4s
.endm

// --- epel_h*_8_neon_i8mm (HEVC + VVC) ---
function ff_vvc_put_epel_h4_8_neon_i8mm, export=1
        epel_usmmla_setup x4, x9, is_vvc=1
        sub             x1, x1, #1
        mov             x10, #(VVC_MAX_PB_SIZE * 2)
        b               1f
endfunc

function ff_hevc_put_hevc_epel_h4_8_neon_i8mm, export=1
        epel_usmmla_setup x4, x9, is_vvc=0
        sub             x1, x1, #1
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
1:
        ldr             d24, [x1]
        add             x1, x1, x2
        tbl             v26.16b, {v24.16b}, v1.16b
        movi            v16.16b, #0
        usmmla          v16.4s, v26.16b, v0.16b
        xtn             v16.4h, v16.4s
        str             d16, [x0]
        add             x0, x0, x10
        subs            w3, w3, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_h6_8_neon_i8mm, export=1
        epel_usmmla_setup x4, x9, is_vvc=0
        sub             x1, x1, #1
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
1:
        ldr             q24, [x1]
        add             x1, x1, x2
        tbl             v26.16b, {v24.16b}, v1.16b
        tbl             v27.16b, {v24.16b}, v2.16b
        movi            v16.16b, #0
        movi            v17.16b, #0
        usmmla          v16.4s, v26.16b, v0.16b
        usmmla          v17.4s, v27.16b, v0.16b
        xtn             v16.4h, v16.4s
        xtn             v17.4h, v17.4s
        str             d16, [x0]
        str             s17, [x0, #8]
        add             x0, x0, x10
        subs            w3, w3, #1
        b.ne            1b
        ret
endfunc

function ff_vvc_put_epel_h8_8_neon_i8mm, export=1
        epel_usmmla_setup x4, x9, is_vvc=1
        sub             x1, x1, #1
        mov             x10, #(VVC_MAX_PB_SIZE * 2)
        b               1f
endfunc

function ff_hevc_put_hevc_epel_h8_8_neon_i8mm, export=1
        epel_usmmla_setup x4, x9, is_vvc=0
        sub             x1, x1, #1
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
1:
        ldr             q24, [x1]
        add             x1, x1, x2
        tbl             v26.16b, {v24.16b}, v1.16b
        tbl             v27.16b, {v24.16b}, v2.16b
        movi            v16.16b, #0
        movi            v17.16b, #0
        usmmla          v16.4s, v26.16b, v0.16b
        usmmla          v17.4s, v27.16b, v0.16b
        xtn             v16.4h, v16.4s
        xtn2            v16.8h, v17.4s
        str             q16, [x0]
        add             x0, x0, x10
        subs            w3, w3, #1
        b.ne            1b
        ret
endfunc

function ff_vvc_put_epel_h16_8_neon_i8mm, export=1
        VVC_EPEL_H_HEADER
1:      ld1             {v0.16b, v1.16b}, [x1], x2
        subs            w3, w3, #1
        ext             v5.16b, v0.16b, v1.16b, #1
        ext             v6.16b, v0.16b, v1.16b, #2
        ext             v7.16b, v0.16b, v1.16b, #3
        movi            v16.16b, #0
        movi            v17.16b, #0
        movi            v18.16b, #0
        movi            v19.16b, #0
        usdot           v16.4s, v0.16b, v30.16b
        usdot           v17.4s, v5.16b, v30.16b
        usdot           v18.4s, v6.16b, v30.16b
        usdot           v19.4s, v7.16b, v30.16b
        xtn             v16.4h, v16.4s
        xtn2            v16.8h, v18.4s
        xtn             v17.4h, v17.4s
        xtn2            v17.8h, v19.4s
        zip1            v20.8h, v16.8h, v17.8h
        zip2            v21.8h, v16.8h, v17.8h
        st2             {v20.4s, v21.4s}, [x0], x10
        b.ne            1b
        ret
endfunc

// VVC wide epel_h{32,64,128}_8_neon_i8mm: unrolled usdot + st4 (optimal on Apple M4)
function ff_vvc_put_epel_h32_8_neon_i8mm, export=1
        VVC_EPEL_H_HEADER
1:      ld1             {v0.16b, v1.16b, v2.16b}, [x1], x2
        subs            w3, w3, #1
        ext             v5.16b, v0.16b, v1.16b, #1
        ext             v6.16b, v0.16b, v1.16b, #2
        ext             v7.16b, v0.16b, v1.16b, #3
        ext             v26.16b, v1.16b, v2.16b, #1
        ext             v27.16b, v1.16b, v2.16b, #2
        ext             v28.16b, v1.16b, v2.16b, #3
        movi            v16.16b, #0
        movi            v17.16b, #0
        movi            v18.16b, #0
        movi            v19.16b, #0
        movi            v20.16b, #0
        movi            v21.16b, #0
        movi            v22.16b, #0
        movi            v23.16b, #0
        usdot           v16.4s, v0.16b, v30.16b
        usdot           v17.4s, v5.16b, v30.16b
        usdot           v18.4s, v6.16b, v30.16b
        usdot           v19.4s, v7.16b, v30.16b
        usdot           v20.4s, v1.16b, v30.16b
        usdot           v21.4s, v26.16b, v30.16b
        usdot           v22.4s, v27.16b, v30.16b
        usdot           v23.4s, v28.16b, v30.16b
        xtn             v16.4h, v16.4s
        xtn2            v16.8h, v20.4s
        xtn             v17.4h, v17.4s
        xtn2            v17.8h, v21.4s
        xtn             v18.4h, v18.4s
        xtn2            v18.8h, v22.4s
        xtn             v19.4h, v19.4s
        xtn2            v19.8h, v23.4s
        st4             {v16.8h, v17.8h, v18.8h, v19.8h}, [x0], x10
        b.ne            1b
        ret
endfunc

.macro put_epel_h64_usdot_i8mm
        ld1             {v0.16b, v1.16b, v2.16b, v3.16b}, [x1], #64
        ext             v4.16b, v0.16b, v1.16b, #1
        ext             v5.16b, v0.16b, v1.16b, #2
        ext             v6.16b, v0.16b, v1.16b, #3
        ext             v16.16b, v1.16b, v2.16b, #1
        ext             v17.16b, v1.16b, v2.16b, #2
        ext             v18.16b, v1.16b, v2.16b, #3
        movi            v20.16b, #0
        movi            v21.16b, #0
        movi            v22.16b, #0
        movi            v23.16b, #0
        usdot           v20.4s, v0.16b, v30.16b
        usdot           v21.4s, v4.16b, v30.16b
        usdot           v22.4s, v5.16b, v30.16b
        usdot           v23.4s, v6.16b, v30.16b
        movi            v24.16b, #0
        movi            v25.16b, #0
        movi            v26.16b, #0
        movi            v27.16b, #0
        usdot           v24.4s, v1.16b, v30.16b
        usdot           v25.4s, v16.16b, v30.16b
        usdot           v26.4s, v17.16b, v30.16b
        usdot           v27.4s, v18.16b, v30.16b
        xtn             v20.4h, v20.4s
        xtn2            v20.8h, v24.4s
        xtn             v21.4h, v21.4s
        xtn2            v21.8h, v25.4s
        xtn             v22.4h, v22.4s
        xtn2            v22.8h, v26.4s
        xtn             v23.4h, v23.4s
        xtn2            v23.8h, v27.4s
        st4             {v20.8h, v21.8h, v22.8h, v23.8h}, [x0], #64
        ld1             {v7.8b}, [x1], x2
        ext             v4.16b, v2.16b, v3.16b, #1
        ext             v5.16b, v2.16b, v3.16b, #2
        ext             v6.16b, v2.16b, v3.16b, #3
        ext             v16.16b, v3.16b, v7.16b, #1
        ext             v17.16b, v3.16b, v7.16b, #2
        ext             v18.16b, v3.16b, v7.16b, #3
        movi            v20.16b, #0
        movi            v21.16b, #0
        movi            v22.16b, #0
        movi            v23.16b, #0
        usdot           v20.4s, v2.16b, v30.16b
        usdot           v21.4s, v4.16b, v30.16b
        usdot           v22.4s, v5.16b, v30.16b
        usdot           v23.4s, v6.16b, v30.16b
        movi            v24.16b, #0
        movi            v25.16b, #0
        movi            v26.16b, #0
        movi            v27.16b, #0
        usdot           v24.4s, v3.16b, v30.16b
        usdot           v25.4s, v16.16b, v30.16b
        usdot           v26.4s, v17.16b, v30.16b
        usdot           v27.4s, v18.16b, v30.16b
        xtn             v20.4h, v20.4s
        xtn2            v20.8h, v24.4s
        xtn             v21.4h, v21.4s
        xtn2            v21.8h, v25.4s
        xtn             v22.4h, v22.4s
        xtn2            v22.8h, v26.4s
        xtn             v23.4h, v23.4s
        xtn2            v23.8h, v27.4s
        st4             {v20.8h, v21.8h, v22.8h, v23.8h}, [x0], x10
.endm

function ff_vvc_put_epel_h64_8_neon_i8mm, export=1
        VVC_EPEL_H_HEADER
        mov             x10, #(VVC_MAX_PB_SIZE * 2 - 64)
        sub             x2, x2, #64
1:      subs            w3, w3, #1
        put_epel_h64_usdot_i8mm
        b.ne            1b
        ret
endfunc

function ff_vvc_put_epel_h128_8_neon_i8mm, export=1
        VVC_EPEL_H_HEADER
        sub             x11, x2, #128
        mov             x10, #64
        mov             x2, #0
1:      put_epel_h64_usdot_i8mm
        subs            w3, w3, #1
        put_epel_h64_usdot_i8mm
        add             x1, x1, x11
        b.ne            1b
        ret
endfunc

// --- NEW HEVC narrow (w=4) usmmla I8MM epel_{uni,bi,uni_w,bi_w}_h4 ---
.macro epel_uni_bi_h4_i8mm type
function ff_hevc_put_hevc_epel_\type\()_h4_8_neon_i8mm, export=1
  .ifc \type, bi
        epel_usmmla_setup x6, x9
        mov             x10, #(HEVC_MAX_PB_SIZE * 2)
  .else
        epel_usmmla_setup x5, x9
        mov             w5, w4
  .endif
        sub             x2, x2, #1
1:
        ldr             d24, [x2]
        add             x2, x2, x3
        tbl             v26.16b, {v24.16b}, v1.16b
        movi            v16.16b, #0
        usmmla          v16.4s, v26.16b, v0.16b
        xtn             v16.4h, v16.4s
  .ifc \type, bi
        ldr             d20, [x4]
        add             x4, x4, x10
        sqadd           v16.4h, v16.4h, v20.4h
        sqrshrun        v16.8b, v16.8h, #7
  .else
        sqrshrun        v16.8b, v16.8h, #6
  .endif
        str             s16, [x0]
        add             x0, x0, x1
        subs            w5, w5, #1
        b.ne            1b
        ret
endfunc
.endm

epel_uni_bi_h4_i8mm uni
epel_uni_bi_h4_i8mm bi

function ff_hevc_put_hevc_epel_uni_w_h4_8_neon_i8mm, export=1
        ldr             x12, [sp]
        sub             x2, x2, #1
        mov             w10, #-6
        sub             w10, w10, w5
        mov             v5.s[0], w6
        dup             v6.4s, w7
        dup             v7.4s, w10
        epel_usmmla_setup x12, x9
1:
        ldr             d24, [x2]
        add             x2, x2, x3
        tbl             v16.16b, {v24.16b}, v1.16b
        movi            v26.16b, #0
        usmmla          v26.4s, v16.16b, v0.16b
        mul             v26.4s, v26.4s, v5.s[0]
        sqrshl          v26.4s, v26.4s, v7.4s
        sqadd           v26.4s, v26.4s, v6.4s
        sqxtn           v26.4h, v26.4s
        sqxtun          v26.8b, v26.8h
        str             s26, [x0]
        add             x0, x0, x1
        subs            w4, w4, #1
        b.ne            1b
        ret
endfunc

.macro EPEL_UNI_W_H_USDOT_HEADER
        ldr             x12, [sp]
        sub             x2, x2, #1
        movrel          x9, epel_filters
        add             x9, x9, x12, lsl #2
        ld1r            {v28.4s}, [x9]
        mov             w10, #-6
        sub             w10, w10, w5
        dup             v30.4s, w6
        dup             v31.4s, w10
        dup             v29.4s, w7
.endm

.macro EPEL_UNI_W_H_USDOT_CALC s0, s1, d0, d1
        movi            \d0\().16b, #0
        movi            \d1\().16b, #0
        usdot           \d0\().4s, \s0\().16b, v28.16b
        usdot           \d1\().4s, \s1\().16b, v28.16b
        mul             \d0\().4s, \d0\().4s, v30.4s
        mul             \d1\().4s, \d1\().4s, v30.4s
        sqrshl          \d0\().4s, \d0\().4s, v31.4s
        sqrshl          \d1\().4s, \d1\().4s, v31.4s
        sqadd           \d0\().4s, \d0\().4s, v29.4s
        sqadd           \d1\().4s, \d1\().4s, v29.4s
.endm

function ff_hevc_put_hevc_epel_uni_w_h32_8_neon_i8mm, export=1
        EPEL_UNI_W_H_USDOT_HEADER
1:
        ld1             {v0.16b, v1.16b, v2.16b}, [x2], x3
        subs            w4, w4, #1
        ext             v3.16b, v0.16b, v1.16b, #1
        ext             v4.16b, v0.16b, v1.16b, #2
        ext             v5.16b, v0.16b, v1.16b, #3
        ext             v16.16b, v1.16b, v2.16b, #1
        ext             v17.16b, v1.16b, v2.16b, #2
        ext             v18.16b, v1.16b, v2.16b, #3
        EPEL_UNI_W_H_USDOT_CALC v0, v3, v6, v7
        EPEL_UNI_W_H_USDOT_CALC v4, v5, v19, v20
        EPEL_UNI_W_H_USDOT_CALC v1, v16, v21, v22
        EPEL_UNI_W_H_USDOT_CALC v17, v18, v23, v24
        sqxtn           v6.4h, v6.4s
        sqxtn2          v6.8h, v21.4s
        sqxtn           v7.4h, v7.4s
        sqxtn2          v7.8h, v22.4s
        sqxtn           v19.4h, v19.4s
        sqxtn2          v19.8h, v23.4s
        sqxtn           v20.4h, v20.4s
        sqxtn2          v20.8h, v24.4s
        sqxtun          v0.8b, v6.8h
        sqxtun          v1.8b, v7.8h
        sqxtun          v2.8b, v19.8h
        sqxtun          v3.8b, v20.8h
        st4             {v0.8b, v1.8b, v2.8b, v3.8b}, [x0], x1
        b.hi            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_uni_w_h48_8_neon_i8mm, export=1
        EPEL_UNI_W_H_USDOT_HEADER
        sub             x1, x1, #32
1:
        ld1             {v0.16b, v1.16b, v2.16b, v3.16b}, [x2], x3
        subs            w4, w4, #1
        ext             v4.16b, v0.16b, v1.16b, #1
        ext             v5.16b, v0.16b, v1.16b, #2
        ext             v6.16b, v0.16b, v1.16b, #3
        ext             v16.16b, v1.16b, v2.16b, #1
        ext             v17.16b, v1.16b, v2.16b, #2
        ext             v18.16b, v1.16b, v2.16b, #3
        EPEL_UNI_W_H_USDOT_CALC v0, v4, v19, v20
        EPEL_UNI_W_H_USDOT_CALC v5, v6, v21, v22
        EPEL_UNI_W_H_USDOT_CALC v1, v16, v23, v24
        EPEL_UNI_W_H_USDOT_CALC v17, v18, v25, v26
        sqxtn           v19.4h, v19.4s
        sqxtn2          v19.8h, v23.4s
        sqxtn           v20.4h, v20.4s
        sqxtn2          v20.8h, v24.4s
        sqxtn           v21.4h, v21.4s
        sqxtn2          v21.8h, v25.4s
        sqxtn           v22.4h, v22.4s
        sqxtn2          v22.8h, v26.4s
        sqxtun          v19.8b, v19.8h
        sqxtun          v20.8b, v20.8h
        sqxtun          v21.8b, v21.8h
        sqxtun          v22.8b, v22.8h
        st4             {v19.8b, v20.8b, v21.8b, v22.8b}, [x0], #32
        ext             v5.16b, v2.16b, v3.16b, #1
        ext             v6.16b, v2.16b, v3.16b, #2
        ext             v7.16b, v2.16b, v3.16b, #3
        EPEL_UNI_W_H_USDOT_CALC v2, v5, v19, v20
        EPEL_UNI_W_H_USDOT_CALC v6, v7, v21, v22
        sqxtn           v19.4h, v19.4s
        sqxtn           v20.4h, v20.4s
        sqxtn           v21.4h, v21.4s
        sqxtn           v22.4h, v22.4s
        zip1            v4.8h, v19.8h, v21.8h
        zip1            v5.8h, v20.8h, v22.8h
        sqxtun          v4.8b, v4.8h
        sqxtun          v5.8b, v5.8h
        st2             {v4.8b, v5.8b}, [x0], x1
        b.hi            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_uni_w_h64_8_neon_i8mm, export=1
        EPEL_UNI_W_H_USDOT_HEADER
        sub             x1, x1, #32
        sub             x3, x3, #64
1:
        ld1             {v0.16b, v1.16b, v2.16b, v3.16b}, [x2], #64
        subs            w4, w4, #1
        ext             v4.16b, v0.16b, v1.16b, #1
        ext             v5.16b, v0.16b, v1.16b, #2
        ext             v6.16b, v0.16b, v1.16b, #3
        ext             v16.16b, v1.16b, v2.16b, #1
        ext             v17.16b, v1.16b, v2.16b, #2
        ext             v18.16b, v1.16b, v2.16b, #3
        EPEL_UNI_W_H_USDOT_CALC v0, v4, v19, v20
        EPEL_UNI_W_H_USDOT_CALC v5, v6, v21, v22
        EPEL_UNI_W_H_USDOT_CALC v1, v16, v23, v24
        EPEL_UNI_W_H_USDOT_CALC v17, v18, v25, v26
        sqxtn           v19.4h, v19.4s
        sqxtn2          v19.8h, v23.4s
        sqxtn           v20.4h, v20.4s
        sqxtn2          v20.8h, v24.4s
        sqxtn           v21.4h, v21.4s
        sqxtn2          v21.8h, v25.4s
        sqxtn           v22.4h, v22.4s
        sqxtn2          v22.8h, v26.4s
        sqxtun          v19.8b, v19.8h
        sqxtun          v20.8b, v20.8h
        sqxtun          v21.8b, v21.8h
        sqxtun          v22.8b, v22.8h
        st4             {v19.8b, v20.8b, v21.8b, v22.8b}, [x0], #32
        ld1             {v7.8b}, [x2], x3
        ext             v4.16b, v2.16b, v3.16b, #1
        ext             v5.16b, v2.16b, v3.16b, #2
        ext             v6.16b, v2.16b, v3.16b, #3
        ext             v16.16b, v3.16b, v7.16b, #1
        ext             v17.16b, v3.16b, v7.16b, #2
        ext             v18.16b, v3.16b, v7.16b, #3
        EPEL_UNI_W_H_USDOT_CALC v2, v4, v19, v20
        EPEL_UNI_W_H_USDOT_CALC v5, v6, v21, v22
        EPEL_UNI_W_H_USDOT_CALC v3, v16, v23, v24
        EPEL_UNI_W_H_USDOT_CALC v17, v18, v25, v26
        sqxtn           v19.4h, v19.4s
        sqxtn2          v19.8h, v23.4s
        sqxtn           v20.4h, v20.4s
        sqxtn2          v20.8h, v24.4s
        sqxtn           v21.4h, v21.4s
        sqxtn2          v21.8h, v25.4s
        sqxtn           v22.4h, v22.4s
        sqxtn2          v22.8h, v26.4s
        sqxtun          v19.8b, v19.8h
        sqxtun          v20.8b, v20.8h
        sqxtun          v21.8b, v21.8h
        sqxtun          v22.8b, v22.8h
        st4             {v19.8b, v20.8b, v21.8b, v22.8b}, [x0], x1
        b.hi            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_bi_w_h4_8_neon_i8mm, export=1
        epel_load_bi_w_params
        epel_usmmla_setup x16, x9
        sub             x2, x2, #1
1:
        ldr             d24, [x2]
        ldr             d30, [x4]
        add             x2, x2, x3
        add             x4, x4, x10
        tbl             v16.16b, {v24.16b}, v1.16b
        movi            v26.16b, #0
        usmmla          v26.4s, v16.16b, v0.16b
        mul             v26.4s, v26.4s, v5.s[0]
        add             v26.4s, v26.4s, v6.4s
        smlal           v26.4s, v30.4h, v5.h[2]
        sshl            v26.4s, v26.4s, v7.4s
        sqxtn           v26.4h, v26.4s
        sqxtun          v26.8b, v26.8h
        str             s26, [x0]
        add             x0, x0, x1
        subs            w5, w5, #1
        b.ne            1b
        ret
endfunc

DISABLE_I8MM
#endif // HAVE_I8MM

// =============================================================================
// 2. NEW Scalar-C -> NEON: 8-bit EPEL bi_w_h & bi_w_v (4..64, unrolled)
// =============================================================================

.macro epel_bi_w_post8 val, s2ptr
        ldr             q28, [\s2ptr]
        mov             v26.16b, v6.16b
        mov             v27.16b, v6.16b
        smlal           v26.4s, \val\().4h, v5.h[3]
        smlal2          v27.4s, \val\().8h, v5.h[3]
        smlal           v26.4s, v28.4h, v5.h[2]
        smlal2          v27.4s, v28.8h, v5.h[2]
        sshl            v26.4s, v26.4s, v7.4s
        sshl            v27.4s, v27.4s, v7.4s
        sqxtn           v26.4h, v26.4s
        sqxtn2          v26.8h, v27.4s
        sqxtun          \val\().8b, v26.8h
.endm

.macro epel_bi_w_post16 v_lo, v_hi, s2ptr, d_out=v24
        ldp             q28, q29, [\s2ptr]
        mov             v26.16b, v6.16b
        mov             v27.16b, v6.16b
        mov             v30.16b, v6.16b
        mov             v31.16b, v6.16b
        smlal           v26.4s, \v_lo\().4h, v5.h[3]
        smlal2          v27.4s, \v_lo\().8h, v5.h[3]
        smlal           v30.4s, \v_hi\().4h, v5.h[3]
        smlal2          v31.4s, \v_hi\().8h, v5.h[3]
        smlal           v26.4s, v28.4h, v5.h[2]
        smlal2          v27.4s, v28.8h, v5.h[2]
        smlal           v30.4s, v29.4h, v5.h[2]
        smlal2          v31.4s, v29.8h, v5.h[2]
        sshl            v26.4s, v26.4s, v7.4s
        sshl            v27.4s, v27.4s, v7.4s
        sshl            v30.4s, v30.4s, v7.4s
        sshl            v31.4s, v31.4s, v7.4s
        sqxtn           v26.4h, v26.4s
        sqxtn2          v26.8h, v27.4s
        sqxtn           v30.4h, v30.4s
        sqxtn2          v30.8h, v31.4s
        sqxtun          \d_out\().8b,  v26.8h
        sqxtun2         \d_out\().16b, v30.8h
.endm

function ff_hevc_put_hevc_epel_bi_w_h4_8_neon, export=1
        epel_load_bi_w_params
        load_epel_filterb x16, x9
        sub             x2, x2, #1
1:      ldr             d16, [x2]
        ldr             d28, [x4]
        add             x2, x2, x3
        add             x4, x4, x10
        ext             v17.8b, v16.8b, v16.8b, #1
        ext             v18.8b, v16.8b, v16.8b, #2
        ext             v19.8b, v16.8b, v16.8b, #3
        calc_epelb      v24, v16, v17, v18, v19
        mov             v26.16b, v6.16b
        smlal           v26.4s, v24.4h, v5.h[3]
        smlal           v26.4s, v28.4h, v5.h[2]
        sshl            v26.4s, v26.4s, v7.4s
        sqxtn           v26.4h, v26.4s
        sqxtun          v26.8b, v26.8h
        str             s26, [x0]
        add             x0, x0, x1
        subs            w5, w5, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_bi_w_h6_8_neon, export=1
        epel_load_bi_w_params
        load_epel_filterb x16, x9
        sub             x2, x2, #1
        sub             x1, x1, #4
1:      ldr             q16, [x2]
        add             x2, x2, x3
        ext             v17.16b, v16.16b, v16.16b, #1
        ext             v18.16b, v16.16b, v16.16b, #2
        ext             v19.16b, v16.16b, v16.16b, #3
        calc_epelb      v24, v16, v17, v18, v19
        epel_bi_w_post8 v24, x4
        add             x4, x4, x10
        str             s24, [x0], #4
        st1             {v24.h}[2], [x0], x1
        subs            w5, w5, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_bi_w_h8_8_neon, export=1
        epel_load_bi_w_params
        load_epel_filterb x16, x9
        sub             x2, x2, #1
1:      ldr             q16, [x2]
        add             x2, x2, x3
        ext             v17.16b, v16.16b, v16.16b, #1
        ext             v18.16b, v16.16b, v16.16b, #2
        ext             v19.16b, v16.16b, v16.16b, #3
        calc_epelb      v24, v16, v17, v18, v19
        epel_bi_w_post8 v24, x4
        add             x4, x4, x10
        str             d24, [x0]
        add             x0, x0, x1
        subs            w5, w5, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_bi_w_h12_8_neon, export=1
        epel_load_bi_w_params
        load_epel_filterb x16, x9
        sub             x2, x2, #1
1:      ldr             q16, [x2]
        add             x2, x2, x3
        ext             v17.16b, v16.16b, v16.16b, #1
        ext             v18.16b, v16.16b, v16.16b, #2
        ext             v19.16b, v16.16b, v16.16b, #3
        calc_epelb      v24, v16, v17, v18, v19
        calc_epelb2     v25, v16, v17, v18, v19
        epel_bi_w_post16 v24, v25, x4
        add             x4, x4, x10
        str             d24, [x0]
        add             x9, x0, #8
        st1             {v24.s}[2], [x9]
        add             x0, x0, x1
        subs            w5, w5, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_bi_w_h16_8_neon, export=1
        epel_load_bi_w_params
        load_epel_filterb x16, x9
        sub             x2, x2, #1
1:      ldr             q16, [x2]
        ldr             s20, [x2, #16]
        add             x2, x2, x3
        ext             v17.16b, v16.16b, v20.16b, #1
        ext             v18.16b, v16.16b, v20.16b, #2
        ext             v19.16b, v16.16b, v20.16b, #3
        calc_epelb      v24, v16, v17, v18, v19
        calc_epelb2     v25, v16, v17, v18, v19
        epel_bi_w_post16 v24, v25, x4
        add             x4, x4, x10
        str             q24, [x0]
        add             x0, x0, x1
        subs            w5, w5, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_bi_w_h24_8_neon, export=1
        epel_load_bi_w_params
        load_epel_filterb x16, x9
        sub             x2, x2, #1
1:      ldp             q16, q20, [x2]
        add             x2, x2, x3
        ext             v17.16b, v16.16b, v20.16b, #1
        ext             v18.16b, v16.16b, v20.16b, #2
        ext             v19.16b, v16.16b, v20.16b, #3
        calc_epelb      v24, v16, v17, v18, v19
        calc_epelb2     v25, v16, v17, v18, v19
        epel_bi_w_post16 v24, v25, x4
        str             q24, [x0]
        ext             v17.16b, v20.16b, v20.16b, #1
        ext             v18.16b, v20.16b, v20.16b, #2
        ext             v19.16b, v20.16b, v20.16b, #3
        calc_epelb      v24, v20, v17, v18, v19
        add             x11, x4, #32
        epel_bi_w_post8 v24, x11
        str             d24, [x0, #16]
        add             x4, x4, x10
        add             x0, x0, x1
        subs            w5, w5, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_bi_w_h32_8_neon, export=1
        epel_load_bi_w_params
        load_epel_filterb x16, x9
        sub             x2, x2, #1
1:      ldp             q16, q17, [x2]
        ldr             s18, [x2, #32]
        add             x2, x2, x3
        ext             v19.16b, v16.16b, v17.16b, #1
        ext             v20.16b, v16.16b, v17.16b, #2
        ext             v21.16b, v16.16b, v17.16b, #3
        calc_epelb      v24, v16, v19, v20, v21
        calc_epelb2     v25, v16, v19, v20, v21
        epel_bi_w_post16 v24, v25, x4, v16
        add             x11, x4, #32
        ext             v19.16b, v17.16b, v18.16b, #1
        ext             v20.16b, v17.16b, v18.16b, #2
        ext             v21.16b, v17.16b, v18.16b, #3
        calc_epelb      v24, v17, v19, v20, v21
        calc_epelb2     v25, v17, v19, v20, v21
        epel_bi_w_post16 v24, v25, x11, v17
        stp             q16, q17, [x0]
        add             x4, x4, x10
        add             x0, x0, x1
        subs            w5, w5, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_bi_w_h48_8_neon, export=1
        epel_load_bi_w_params
        load_epel_filterb x16, x9
        sub             x2, x2, #1
1:      ld1             {v16.16b, v17.16b, v18.16b}, [x2]
        ldr             s19, [x2, #48]
        add             x2, x2, x3
        ext             v20.16b, v16.16b, v17.16b, #1
        ext             v21.16b, v16.16b, v17.16b, #2
        ext             v22.16b, v16.16b, v17.16b, #3
        calc_epelb      v24, v16, v20, v21, v22
        calc_epelb2     v25, v16, v20, v21, v22
        epel_bi_w_post16 v24, v25, x4, v16
        add             x11, x4, #32
        ext             v20.16b, v17.16b, v18.16b, #1
        ext             v21.16b, v17.16b, v18.16b, #2
        ext             v22.16b, v17.16b, v18.16b, #3
        calc_epelb      v24, v17, v20, v21, v22
        calc_epelb2     v25, v17, v20, v21, v22
        epel_bi_w_post16 v24, v25, x11, v17
        add             x11, x4, #64
        ext             v20.16b, v18.16b, v19.16b, #1
        ext             v21.16b, v18.16b, v19.16b, #2
        ext             v22.16b, v18.16b, v19.16b, #3
        calc_epelb      v24, v18, v20, v21, v22
        calc_epelb2     v25, v18, v20, v21, v22
        epel_bi_w_post16 v24, v25, x11, v18
        st1             {v16.16b, v17.16b, v18.16b}, [x0], x1
        add             x4, x4, x10
        subs            w5, w5, #1
        b.ne            1b
        ret
endfunc

function ff_hevc_put_hevc_epel_bi_w_h64_8_neon, export=1
        epel_load_bi_w_params
        load_epel_filterb x16, x9
        sub             x2, x2, #1
1:      ld1             {v16.16b, v17.16b, v18.16b, v19.16b}, [x2]
        ldr             s20, [x2, #64]
        add             x2, x2, x3
        ext             v21.16b, v16.16b, v17.16b, #1
        ext             v22.16b, v16.16b, v17.16b, #2
        ext             v23.16b, v16.16b, v17.16b, #3
        calc_epelb      v24, v16, v21, v22, v23
        calc_epelb2     v25, v16, v21, v22, v23
        epel_bi_w_post16 v24, v25, x4, v16
        add             x11, x4, #32
        ext             v21.16b, v17.16b, v18.16b, #1
        ext             v22.16b, v17.16b, v18.16b, #2
        ext             v23.16b, v17.16b, v18.16b, #3
        calc_epelb      v24, v17, v21, v22, v23
        calc_epelb2     v25, v17, v21, v22, v23
        epel_bi_w_post16 v24, v25, x11, v17
        add             x11, x4, #64
        ext             v21.16b, v18.16b, v19.16b, #1
        ext             v22.16b, v18.16b, v19.16b, #2
        ext             v23.16b, v18.16b, v19.16b, #3
        calc_epelb      v24, v18, v21, v22, v23
        calc_epelb2     v25, v18, v21, v22, v23
        epel_bi_w_post16 v24, v25, x11, v18
        add             x11, x4, #96
        ext             v21.16b, v19.16b, v20.16b, #1
        ext             v22.16b, v19.16b, v20.16b, #2
        ext             v23.16b, v19.16b, v20.16b, #3
        calc_epelb      v24, v19, v21, v22, v23
        calc_epelb2     v25, v19, v21, v22, v23
        epel_bi_w_post16 v24, v25, x11, v19
        st1             {v16.16b, v17.16b, v18.16b, v19.16b}, [x0], x1
        add             x4, x4, x10
        subs            w5, w5, #1
        b.ne            1b
        ret
endfunc

// --- epel_bi_w_v*_8_neon (4..64, rolling 4-row uint8 ring!) ---
.macro epel_bi_w_v4_step r0, r1, r2, r3
        ldr             s\r3, [x2]
        ldr             d28, [x4]
        add             x2, x2, x3
        add             x4, x4, x10
        calc_epelb      v24, v\r0, v\r1, v\r2, v\r3
        mov             v26.16b, v6.16b
        smlal           v26.4s, v24.4h, v5.h[3]
        smlal           v26.4s, v28.4h, v5.h[2]
        sshl            v26.4s, v26.4s, v7.4s
        sqxtn           v26.4h, v26.4s
        sqxtun          v26.8b, v26.8h
        str             s26, [x0]
        add             x0, x0, x1
        subs            w5, w5, #1
.endm

function ff_hevc_put_hevc_epel_bi_w_v4_8_neon, export=1
        epel_load_bi_w_params
        load_epel_filterb x17, x9
        sub             x2, x2, x3
        ldr             s16, [x2]
        add             x2, x2, x3
        ldr             s17, [x2]
        add             x2, x2, x3
        ldr             s18, [x2]
        add             x2, x2, x3
1:      epel_bi_w_v4_step 16, 17, 18, 19
        b.eq            2f
        epel_bi_w_v4_step 17, 18, 19, 16
        b.eq            2f
        epel_bi_w_v4_step 18, 19, 16, 17
        b.eq            2f
        epel_bi_w_v4_step 19, 16, 17, 18
        b.ne            1b
2:      ret
endfunc

.macro epel_bi_w_v8_step r0, r1, r2, r3, is6=0
        ldr             d\r3, [x2]
        add             x2, x2, x3
        calc_epelb      v24, v\r0, v\r1, v\r2, v\r3
        epel_bi_w_post8 v24, x4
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

function ff_hevc_put_hevc_epel_bi_w_v6_8_neon, export=1
        epel_load_bi_w_params
        load_epel_filterb x17, x9
        sub             x2, x2, x3
        sub             x1, x1, #4
        ldr             d16, [x2]
        add             x2, x2, x3
        ldr             d17, [x2]
        add             x2, x2, x3
        ldr             d18, [x2]
        add             x2, x2, x3
1:      epel_bi_w_v8_step 16, 17, 18, 19, 1
        b.eq            2f
        epel_bi_w_v8_step 17, 18, 19, 16, 1
        b.eq            2f
        epel_bi_w_v8_step 18, 19, 16, 17, 1
        b.eq            2f
        epel_bi_w_v8_step 19, 16, 17, 18, 1
        b.ne            1b
2:      ret
endfunc

function ff_hevc_put_hevc_epel_bi_w_v8_8_neon, export=1
        epel_load_bi_w_params
        load_epel_filterb x17, x9
        sub             x2, x2, x3
        ldr             d16, [x2]
        add             x2, x2, x3
        ldr             d17, [x2]
        add             x2, x2, x3
        ldr             d18, [x2]
        add             x2, x2, x3
1:      epel_bi_w_v8_step 16, 17, 18, 19, 0
        b.eq            2f
        epel_bi_w_v8_step 17, 18, 19, 16, 0
        b.eq            2f
        epel_bi_w_v8_step 18, 19, 16, 17, 0
        b.eq            2f
        epel_bi_w_v8_step 19, 16, 17, 18, 0
        b.ne            1b
2:      ret
endfunc

.macro epel_bi_w_v16_step r0, r1, r2, r3, is12=0
        ldr             q\r3, [x2]
        add             x2, x2, x3
        calc_epelb      v24, v\r0, v\r1, v\r2, v\r3
        calc_epelb2     v25, v\r0, v\r1, v\r2, v\r3
        epel_bi_w_post16 v24, v25, x4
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

function ff_hevc_put_hevc_epel_bi_w_v12_8_neon, export=1
        epel_load_bi_w_params
        load_epel_filterb x17, x9
        sub             x2, x2, x3
        ldr             q16, [x2]
        add             x2, x2, x3
        ldr             q17, [x2]
        add             x2, x2, x3
        ldr             q18, [x2]
        add             x2, x2, x3
1:      epel_bi_w_v16_step 16, 17, 18, 19, 1
        b.eq            2f
        epel_bi_w_v16_step 17, 18, 19, 16, 1
        b.eq            2f
        epel_bi_w_v16_step 18, 19, 16, 17, 1
        b.eq            2f
        epel_bi_w_v16_step 19, 16, 17, 18, 1
        b.ne            1b
2:      ret
endfunc

function ff_hevc_put_hevc_epel_bi_w_v16_8_neon, export=1
        epel_load_bi_w_params
        load_epel_filterb x17, x9
        sub             x2, x2, x3
        ldr             q16, [x2]
        add             x2, x2, x3
        ldr             q17, [x2]
        add             x2, x2, x3
        ldr             q18, [x2]
        add             x2, x2, x3
1:      epel_bi_w_v16_step 16, 17, 18, 19, 0
        b.eq            2f
        epel_bi_w_v16_step 17, 18, 19, 16, 0
        b.eq            2f
        epel_bi_w_v16_step 18, 19, 16, 17, 0
        b.eq            2f
        epel_bi_w_v16_step 19, 16, 17, 18, 0
        b.ne            1b
2:      ret
endfunc

function ff_hevc_put_hevc_epel_bi_w_v24_8_neon, export=1
        epel_load_bi_w_params
        load_epel_filterb x17, x9
        sub             x2, x2, x3
        mov             w12, w5
        mov             x13, x0
        mov             x14, x2
        mov             x15, x4
        ldr             q16, [x2]
        add             x2, x2, x3
        ldr             q17, [x2]
        add             x2, x2, x3
        ldr             q18, [x2]
        add             x2, x2, x3
1:      epel_bi_w_v16_step 16, 17, 18, 19, 0
        b.eq            2f
        epel_bi_w_v16_step 17, 18, 19, 16, 0
        b.eq            2f
        epel_bi_w_v16_step 18, 19, 16, 17, 0
        b.eq            2f
        epel_bi_w_v16_step 19, 16, 17, 18, 0
        b.ne            1b
2:      add             x0, x13, #16
        add             x2, x14, #16
        add             x4, x15, #32
        mov             w5, w12
        ldr             d16, [x2]
        add             x2, x2, x3
        ldr             d17, [x2]
        add             x2, x2, x3
        ldr             d18, [x2]
        add             x2, x2, x3
1:      epel_bi_w_v8_step 16, 17, 18, 19, 0
        b.eq            2f
        epel_bi_w_v8_step 17, 18, 19, 16, 0
        b.eq            2f
        epel_bi_w_v8_step 18, 19, 16, 17, 0
        b.eq            2f
        epel_bi_w_v8_step 19, 16, 17, 18, 0
        b.ne            1b
2:      ret
endfunc

.irp w, 32, 48, 64
function ff_hevc_put_hevc_epel_bi_w_v\w\()_8_neon, export=1
        epel_load_bi_w_params
        load_epel_filterb x17, x9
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
        ldr             q16, [x2]
        add             x2, x2, x3
        ldr             q17, [x2]
        add             x2, x2, x3
        ldr             q18, [x2]
        add             x2, x2, x3
1:      epel_bi_w_v16_step 16, 17, 18, 19, 0
        b.eq            2f
        epel_bi_w_v16_step 17, 18, 19, 16, 0
        b.eq            2f
        epel_bi_w_v16_step 18, 19, 16, 17, 0
        b.eq            2f
        epel_bi_w_v16_step 19, 16, 17, 18, 0
        b.ne            1b
2:      add             x13, x13, #16
        add             x14, x14, #16
        add             x15, x15, #32
        subs            w11, w11, #1
        b.ne            3b
        ret
endfunc
.endr

// =============================================================================
// 3. Fused Single-Pass Rolling-Window 2D EPEL HV (NEON & I8MM, HEVC & VVC)
//    - HEVC NEON: byte-domain calc_epelb/calc_epelb2
//    - HEVC/VVC narrow (w=4, VVC w=8) I8MM: usmmla
//    - VVC wide (w>=16) I8MM: fused usdot + st4 (zero transpose, zero VLA!)
// =============================================================================

.macro epel_hv_h_row isa, codec, width, d_lo, d_hi=v31
  .ifc \isa, i8mm
    .if \width == 4
        ldr             d24, [x2]
        add             x2, x2, x3
        tbl             v26.16b, {v24.16b}, v1.16b
        movi            \d_lo\().16b, #0
        usmmla          \d_lo\().4s, v26.16b, v0.16b
        xtn             \d_lo\().4h, \d_lo\().4s
    .elseif \width == 8
        ldr             q24, [x2]
        add             x2, x2, x3
        tbl             v26.16b, {v24.16b}, v1.16b
        tbl             v27.16b, {v24.16b}, v2.16b
        movi            \d_lo\().16b, #0
        movi            v24.16b, #0
        usmmla          \d_lo\().4s, v26.16b, v0.16b
        usmmla          v24.4s, v27.16b, v0.16b
        xtn             \d_lo\().4h, \d_lo\().4s
        xtn2            \d_lo\().8h, v24.4s
    .else
        // usdot layout: d_lo=[p0,4,8,12 | p1,5,9,13], d_hi=[p2,6,10,14 | p3,7,11,15]
        ldr             q24, [x2]
        ldr             s25, [x2, #16]
        add             x2, x2, x3
        ext             v26.16b, v24.16b, v25.16b, #1
        ext             v27.16b, v24.16b, v25.16b, #2
        ext             v28.16b, v24.16b, v25.16b, #3
        movi            \d_lo\().16b, #0
        movi            v29.16b, #0
        movi            \d_hi\().16b, #0
        movi            v30.16b, #0
        usdot           \d_lo\().4s, v24.16b, v0.16b
        usdot           v29.4s,      v26.16b, v0.16b
        usdot           \d_hi\().4s, v27.16b, v0.16b
        usdot           v30.4s,      v28.16b, v0.16b
        xtn             \d_lo\().4h, \d_lo\().4s
        xtn2            \d_lo\().8h, v29.4s
        xtn             \d_hi\().4h, \d_hi\().4s
        xtn2            \d_hi\().8h, v30.4s
    .endif
  .else
    .ifc \codec, vvc
      .if \width == 4
        ldr             d24, [x2]
        add             x2, x2, x3
        uxtl            v24.8h, v24.8b
        ext             v25.16b, v24.16b, v24.16b, #2
        ext             v26.16b, v24.16b, v24.16b, #4
        ext             v27.16b, v24.16b, v24.16b, #6
        mul             \d_lo\().4h, v24.4h, v0.h[0]
        mla             \d_lo\().4h, v25.4h, v0.h[1]
        mla             \d_lo\().4h, v26.4h, v0.h[2]
        mla             \d_lo\().4h, v27.4h, v0.h[3]
      .elseif \width == 8
        ldr             q24, [x2]
        add             x2, x2, x3
        uxtl2           v25.8h, v24.16b
        uxtl            v24.8h, v24.8b
        ext             v26.16b, v24.16b, v25.16b, #2
        ext             v27.16b, v24.16b, v25.16b, #4
        ext             v28.16b, v24.16b, v25.16b, #6
        mul             \d_lo\().8h, v24.8h, v0.h[0]
        mla             \d_lo\().8h, v26.8h, v0.h[1]
        mla             \d_lo\().8h, v27.8h, v0.h[2]
        mla             \d_lo\().8h, v28.8h, v0.h[3]
      .else
        ldr             q24, [x2]
        ldr             s25, [x2, #16]
        add             x2, x2, x3
        uxtl2           v26.8h, v24.16b
        uxtl            v24.8h, v24.8b
        uxtl            v25.8h, v25.8b
        ext             v27.16b, v24.16b, v26.16b, #2
        ext             v28.16b, v24.16b, v26.16b, #4
        ext             v29.16b, v24.16b, v26.16b, #6
        mul             \d_lo\().8h, v24.8h, v0.h[0]
        mla             \d_lo\().8h, v27.8h, v0.h[1]
        mla             \d_lo\().8h, v28.8h, v0.h[2]
        mla             \d_lo\().8h, v29.8h, v0.h[3]
        ext             v27.16b, v26.16b, v25.16b, #2
        ext             v28.16b, v26.16b, v25.16b, #4
        ext             v29.16b, v26.16b, v25.16b, #6
        mul             \d_hi\().8h, v26.8h, v0.h[0]
        mla             \d_hi\().8h, v27.8h, v0.h[1]
        mla             \d_hi\().8h, v28.8h, v0.h[2]
        mla             \d_hi\().8h, v29.8h, v0.h[3]
      .endif
    .else
      .if \width == 4
        ldr             d24, [x2]
        add             x2, x2, x3
        ext             v25.8b, v24.8b, v24.8b, #1
        ext             v26.8b, v24.8b, v24.8b, #2
        ext             v27.8b, v24.8b, v24.8b, #3
        calc_epelb      \d_lo, v24, v25, v26, v27
      .elseif \width == 8
        ldr             q24, [x2]
        add             x2, x2, x3
        ext             v25.16b, v24.16b, v24.16b, #1
        ext             v26.16b, v24.16b, v24.16b, #2
        ext             v27.16b, v24.16b, v24.16b, #3
        calc_epelb      \d_lo, v24, v25, v26, v27
      .elseif \width == 12
        ldr             q24, [x2]
        add             x2, x2, x3
        ext             v25.16b, v24.16b, v24.16b, #1
        ext             v26.16b, v24.16b, v24.16b, #2
        ext             v27.16b, v24.16b, v24.16b, #3
        calc_epelb      \d_lo, v24, v25, v26, v27
        calc_epelb2     \d_hi, v24, v25, v26, v27
      .else
        ldr             q24, [x2]
        ldr             s25, [x2, #16]
        add             x2, x2, x3
        ext             v26.16b, v24.16b, v25.16b, #1
        ext             v27.16b, v24.16b, v25.16b, #2
        ext             v28.16b, v24.16b, v25.16b, #3
        calc_epelb      \d_lo, v24, v26, v27, v28
        calc_epelb2     \d_hi, v24, v26, v27, v28
      .endif
    .endif
  .endif
.endm

.macro epel_hv_v_out4 mode, r0, r1, r2, r3
        smull           v24.4s, \r0\().4h, v4.h[0]
        smlal           v24.4s, \r1\().4h, v4.h[1]
        smlal           v24.4s, \r2\().4h, v4.h[2]
        smlal           v24.4s, \r3\().4h, v4.h[3]
  .ifc \mode, put
        sqshrn          v24.4h, v24.4s, #6
        str             d24, [x0]
  .endif
  .ifc \mode, uni
        sqrshrn         v24.4h, v24.4s, #12
        sqxtun          v24.8b, v24.8h
        str             s24, [x0]
  .endif
  .ifc \mode, bi
        ldr             d28, [x4]
        add             x4, x4, x10
        sqshrn          v24.4h, v24.4s, #6
        sqadd           v24.4h, v24.4h, v28.4h
        sqrshrun        v24.8b, v24.8h, #7
        str             s24, [x0]
  .endif
  .ifc \mode, uni_w
        sqshrn          v24.4h, v24.4s, #6
        smull           v24.4s, v24.4h, v5.h[0]
        sqrshl          v24.4s, v24.4s, v7.4s
        sqadd           v24.4s, v24.4s, v6.4s
        sqxtn           v24.4h, v24.4s
        sqxtun          v24.8b, v24.8h
        str             s24, [x0]
  .endif
  .ifc \mode, bi_w
        ldr             d28, [x4]
        add             x4, x4, x10
        sqshrn          v24.4h, v24.4s, #6
        mov             v26.16b, v6.16b
        smlal           v26.4s, v24.4h, v5.h[3]
        smlal           v26.4s, v28.4h, v5.h[2]
        sshl            v26.4s, v26.4s, v7.4s
        sqxtn           v26.4h, v26.4s
        sqxtun          v26.8b, v26.8h
        str             s26, [x0]
  .endif
        add             x0, x0, x1
        subs            w5, w5, #1
.endm

.macro epel_hv_v_out8 mode, r0, r1, r2, r3, is6=0
        smull           v24.4s, \r0\().4h, v4.h[0]
        smull2          v25.4s, \r0\().8h, v4.h[0]
        smlal           v24.4s, \r1\().4h, v4.h[1]
        smlal2          v25.4s, \r1\().8h, v4.h[1]
        smlal           v24.4s, \r2\().4h, v4.h[2]
        smlal2          v25.4s, \r2\().8h, v4.h[2]
        smlal           v24.4s, \r3\().4h, v4.h[3]
        smlal2          v25.4s, \r3\().8h, v4.h[3]
  .ifc \mode, put
        sqshrn          v24.4h, v24.4s, #6
        sqshrn2         v24.8h, v25.4s, #6
    .if \is6
        str             d24, [x0]
        add             x9, x0, #8
        st1             {v24.s}[2], [x9]
    .else
        str             q24, [x0]
    .endif
  .endif
  .ifc \mode, uni
        sqrshrn         v24.4h, v24.4s, #12
        sqrshrn2        v24.8h, v25.4s, #12
        sqxtun          v24.8b, v24.8h
    .if \is6
        str             s24, [x0]
        add             x9, x0, #4
        st1             {v24.h}[2], [x9]
    .else
        str             d24, [x0]
    .endif
  .endif
  .ifc \mode, bi
        ldr             q28, [x4]
        add             x4, x4, x10
        sqshrn          v24.4h, v24.4s, #6
        sqshrn2         v24.8h, v25.4s, #6
        sqadd           v24.8h, v24.8h, v28.8h
        sqrshrun        v24.8b, v24.8h, #7
    .if \is6
        str             s24, [x0]
        add             x9, x0, #4
        st1             {v24.h}[2], [x9]
    .else
        str             d24, [x0]
    .endif
  .endif
  .ifc \mode, uni_w
        sqshrn          v24.4h, v24.4s, #6
        sqshrn2         v24.8h, v25.4s, #6
        smull           v26.4s, v24.4h, v5.h[0]
        smull2          v27.4s, v24.8h, v5.h[0]
        sqrshl          v26.4s, v26.4s, v7.4s
        sqrshl          v27.4s, v27.4s, v7.4s
        sqadd           v26.4s, v26.4s, v6.4s
        sqadd           v27.4s, v27.4s, v6.4s
        sqxtn           v24.4h, v26.4s
        sqxtn2          v24.8h, v27.4s
        sqxtun          v24.8b, v24.8h
    .if \is6
        str             s24, [x0]
        add             x9, x0, #4
        st1             {v24.h}[2], [x9]
    .else
        str             d24, [x0]
    .endif
  .endif
  .ifc \mode, bi_w
        sqshrn          v24.4h, v24.4s, #6
        sqshrn2         v24.8h, v25.4s, #6
        epel_bi_w_post8 v24, x4
        add             x4, x4, x10
    .if \is6
        str             s24, [x0]
        add             x9, x0, #4
        st1             {v24.h}[2], [x9]
    .else
        str             d24, [x0]
    .endif
  .endif
        add             x0, x0, x1
        subs            w5, w5, #1
.endm

.macro epel_hv_v_out16 mode, r0l, r0h, r1l, r1h, r2l, r2h, r3l, r3h, is12=0, is_usdot=0
        smull           v24.4s, \r0l\().4h, v4.h[0]
        smull2          v25.4s, \r0l\().8h, v4.h[0]
        smull           v26.4s, \r0h\().4h, v4.h[0]
  .if \is12 == 0
        smull2          v27.4s, \r0h\().8h, v4.h[0]
  .endif
        smlal           v24.4s, \r1l\().4h, v4.h[1]
        smlal2          v25.4s, \r1l\().8h, v4.h[1]
        smlal           v26.4s, \r1h\().4h, v4.h[1]
  .if \is12 == 0
        smlal2          v27.4s, \r1h\().8h, v4.h[1]
  .endif
        smlal           v24.4s, \r2l\().4h, v4.h[2]
        smlal2          v25.4s, \r2l\().8h, v4.h[2]
        smlal           v26.4s, \r2h\().4h, v4.h[2]
  .if \is12 == 0
        smlal2          v27.4s, \r2h\().8h, v4.h[2]
  .endif
        smlal           v24.4s, \r3l\().4h, v4.h[3]
        smlal2          v25.4s, \r3l\().8h, v4.h[3]
        smlal           v26.4s, \r3h\().4h, v4.h[3]
  .if \is12 == 0
        smlal2          v27.4s, \r3h\().8h, v4.h[3]
  .endif

  .ifc \mode, put
    .if \is_usdot
        sqshrn          v24.4h, v24.4s, #6
        sqshrn          v25.4h, v25.4s, #6
        sqshrn          v26.4h, v26.4s, #6
        sqshrn          v27.4h, v27.4s, #6
        st4             {v24.4h, v25.4h, v26.4h, v27.4h}, [x0]
    .else
        sqshrn          v24.4h, v24.4s, #6
        sqshrn2         v24.8h, v25.4s, #6
        sqshrn          v26.4h, v26.4s, #6
      .if \is12
        str             q24, [x0]
        str             d26, [x0, #16]
      .else
        sqshrn2         v26.8h, v27.4s, #6
        stp             q24, q26, [x0]
      .endif
    .endif
  .endif
  .ifc \mode, uni
        sqrshrn         v24.4h, v24.4s, #12
        sqrshrn2        v24.8h, v25.4s, #12
        sqrshrn         v26.4h, v26.4s, #12
    .if \is12
        sqxtun          v24.8b, v24.8h
        sqxtun          v26.8b, v26.8h
        str             d24, [x0]
        str             s26, [x0, #8]
    .else
        sqrshrn2        v26.8h, v27.4s, #12
        sqxtun          v24.8b,  v24.8h
        sqxtun2         v24.16b, v26.8h
        str             q24, [x0]
    .endif
  .endif
  .ifc \mode, bi
        ldp             q28, q29, [x4]
        add             x4, x4, x10
        sqshrn          v24.4h, v24.4s, #6
        sqshrn2         v24.8h, v25.4s, #6
        sqshrn          v26.4h, v26.4s, #6
    .if \is12 == 0
        sqshrn2         v26.8h, v27.4s, #6
    .endif
        sqadd           v24.8h, v24.8h, v28.8h
        sqadd           v26.8h, v26.8h, v29.8h
        sqrshrun        v24.8b, v24.8h, #7
    .if \is12
        sqrshrun        v26.8b, v26.8h, #7
        str             d24, [x0]
        str             s26, [x0, #8]
    .else
        sqrshrun2       v24.16b, v26.8h, #7
        str             q24, [x0]
    .endif
  .endif
  .ifc \mode, uni_w
        sqshrn          v24.4h, v24.4s, #6
        sqshrn2         v24.8h, v25.4s, #6
        sqshrn          v25.4h, v26.4s, #6
    .if \is12 == 0
        sqshrn2         v25.8h, v27.4s, #6
    .endif
        smull           v28.4s, v24.4h, v5.h[0]
        smull2          v29.4s, v24.8h, v5.h[0]
        smull           v30.4s, v25.4h, v5.h[0]
    .if \is12 == 0
        smull2          v31.4s, v25.8h, v5.h[0]
    .endif
        sqrshl          v28.4s, v28.4s, v7.4s
        sqrshl          v29.4s, v29.4s, v7.4s
        sqrshl          v30.4s, v30.4s, v7.4s
    .if \is12 == 0
        sqrshl          v31.4s, v31.4s, v7.4s
    .endif
        sqadd           v28.4s, v28.4s, v6.4s
        sqadd           v29.4s, v29.4s, v6.4s
        sqadd           v30.4s, v30.4s, v6.4s
    .if \is12 == 0
        sqadd           v31.4s, v31.4s, v6.4s
    .endif
        sqxtn           v24.4h, v28.4s
        sqxtn2          v24.8h, v29.4s
        sqxtn           v25.4h, v30.4s
    .if \is12
        sqxtun          v24.8b, v24.8h
        sqxtun          v25.8b, v25.8h
        str             d24, [x0]
        str             s25, [x0, #8]
    .else
        sqxtn2          v25.8h, v31.4s
        sqxtun          v24.8b,  v24.8h
        sqxtun2         v24.16b, v25.8h
        str             q24, [x0]
    .endif
  .endif
  .ifc \mode, bi_w
        sqshrn          v24.4h, v24.4s, #6
        sqshrn2         v24.8h, v25.4s, #6
        sqshrn          v25.4h, v26.4s, #6
    .if \is12 == 0
        sqshrn2         v25.8h, v27.4s, #6
    .endif
        epel_bi_w_post16 v24, v25, x4
        add             x4, x4, x10
    .if \is12
        str             d24, [x0]
        add             x9, x0, #8
        st1             {v24.s}[2], [x9]
    .else
        str             q24, [x0]
    .endif
  .endif
        add             x0, x0, x1
        subs            w5, w5, #1
.endm

.macro epel_hv_prologue isa, codec, mode, use_usdot=0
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
        mov             v5.h[0], w6
        dup             v6.4s, w7
        add             w8, w5, #6
        neg             w8, w8
        dup             v7.4s, w8
        mov             w5, w4
  .endif
  .ifc \mode, bi_w
        epel_load_bi_w_params
  .endif

  .ifc \isa, i8mm
    .if \use_usdot
        ld1r            {v0.4s}, [x16]
        ldr             s4, [x17]
    .else
      .ifc \codec, vvc
        epel_usmmla_setup x16, x9, is_vvc=1
        ldr             s4, [x17]
      .else
        epel_usmmla_setup x16, x9, is_vvc=0
        movrel          x9, epel_filters
        add             x9, x9, x17, lsl #2
        ldr             s4, [x9]
      .endif
    .endif
        sxtl            v4.8h, v4.8b
  .else
    .ifc \codec, vvc
        ldr             s0, [x16]
        sxtl            v0.8h, v0.8b
        ldr             s4, [x17]
        sxtl            v4.8h, v4.8b
    .else
        load_epel_filterb x16, x9
        movrel          x9, epel_filters
        add             x9, x9, x17, lsl #2
        ldr             s4, [x9]
        sxtl            v4.8h, v4.8b
    .endif
  .endif
        sub             x2, x2, x3
        sub             x2, x2, #1
.endm

.macro epel_hv_run_narrow isa, codec, mode, w
  .if \w == 4
        epel_hv_h_row   \isa, \codec, 4, v16
        epel_hv_h_row   \isa, \codec, 4, v17
        epel_hv_h_row   \isa, \codec, 4, v18
1:      epel_hv_h_row   \isa, \codec, 4, v19
        epel_hv_v_out4  \mode, v16, v17, v18, v19
        b.eq            2f
        epel_hv_h_row   \isa, \codec, 4, v16
        epel_hv_v_out4  \mode, v17, v18, v19, v16
        b.eq            2f
        epel_hv_h_row   \isa, \codec, 4, v17
        epel_hv_v_out4  \mode, v18, v19, v16, v17
        b.eq            2f
        epel_hv_h_row   \isa, \codec, 4, v18
        epel_hv_v_out4  \mode, v19, v16, v17, v18
        b.ne            1b
2:
  .else
        epel_hv_h_row   \isa, \codec, 8, v16
        epel_hv_h_row   \isa, \codec, 8, v17
        epel_hv_h_row   \isa, \codec, 8, v18
1:      epel_hv_h_row   \isa, \codec, 8, v19
        epel_hv_v_out8  \mode, v16, v17, v18, v19, (\w == 6)
        b.eq            2f
        epel_hv_h_row   \isa, \codec, 8, v16
        epel_hv_v_out8  \mode, v17, v18, v19, v16, (\w == 6)
        b.eq            2f
        epel_hv_h_row   \isa, \codec, 8, v17
        epel_hv_v_out8  \mode, v18, v19, v16, v17, (\w == 6)
        b.eq            2f
        epel_hv_h_row   \isa, \codec, 8, v18
        epel_hv_v_out8  \mode, v19, v16, v17, v18, (\w == 6)
        b.ne            1b
2:
  .endif
.endm

.macro epel_hv_run_16 isa, codec, mode, hw=16, is12=0, is_usdot=0
        epel_hv_h_row   \isa, \codec, \hw, v16, v17
        epel_hv_h_row   \isa, \codec, \hw, v18, v19
        epel_hv_h_row   \isa, \codec, \hw, v20, v21
1:      epel_hv_h_row   \isa, \codec, \hw, v22, v23
        epel_hv_v_out16 \mode, v16, v17, v18, v19, v20, v21, v22, v23, \is12, \is_usdot
        b.eq            2f
        epel_hv_h_row   \isa, \codec, \hw, v16, v17
        epel_hv_v_out16 \mode, v18, v19, v20, v21, v22, v23, v16, v17, \is12, \is_usdot
        b.eq            2f
        epel_hv_h_row   \isa, \codec, \hw, v18, v19
        epel_hv_v_out16 \mode, v20, v21, v22, v23, v16, v17, v18, v19, \is12, \is_usdot
        b.eq            2f
        epel_hv_h_row   \isa, \codec, \hw, v20, v21
        epel_hv_v_out16 \mode, v22, v23, v16, v17, v18, v19, v20, v21, \is12, \is_usdot
        b.ne            1b
2:
.endm

.macro emit_epel_hv isa, codec, mode, fn_prefix, suffix, w, is_usdot=0
function \fn_prefix\()\w\()_8_\suffix, export=1
  .if \w == 12
        epel_hv_prologue \isa, \codec, \mode
        epel_hv_run_16  \isa, \codec, \mode, hw=12, is12=1
        ret
  .elseif \w <= 8
        epel_hv_prologue \isa, \codec, \mode
        epel_hv_run_narrow \isa, \codec, \mode, \w
        ret
  .elseif \w == 16
        epel_hv_prologue \isa, \codec, \mode, use_usdot=\is_usdot
        epel_hv_run_16  \isa, \codec, \mode, is12=0, is_usdot=\is_usdot
        ret
  .elseif \w == 24
        epel_hv_prologue \isa, \codec, \mode
        mov             w12, w5
        mov             x13, x0
        mov             x14, x2
    .ifc \mode, bi
        mov             x15, x4
    .endif
    .ifc \mode, bi_w
        mov             x15, x4
    .endif
        epel_hv_run_16  \isa, \codec, \mode, is12=0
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
        epel_hv_run_narrow \isa, \codec, \mode, 8
        ret
  .else
        epel_hv_prologue \isa, \codec, \mode, use_usdot=\is_usdot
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
        epel_hv_run_16  \isa, \codec, \mode, is12=0, is_usdot=\is_usdot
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
        ret
  .endif
endfunc
.endm

// Instantiate ALL HEVC & VVC Fused EPEL HV functions (NEON)
.irp w, 4, 6, 8, 12, 16, 24, 32, 48, 64
emit_epel_hv neon, hevc, put,   ff_hevc_put_hevc_epel_hv,       neon, \w
emit_epel_hv neon, hevc, uni,   ff_hevc_put_hevc_epel_uni_hv,   neon, \w
emit_epel_hv neon, hevc, bi,    ff_hevc_put_hevc_epel_bi_hv,    neon, \w
emit_epel_hv neon, hevc, uni_w, ff_hevc_put_hevc_epel_uni_w_hv, neon, \w
emit_epel_hv neon, hevc, bi_w,  ff_hevc_put_hevc_epel_bi_w_hv,  neon, \w
.endr

.irp w, 4, 8, 16, 32, 64, 128
emit_epel_hv neon, vvc,  put,   ff_vvc_put_epel_hv,             neon, \w
.endr

#if HAVE_I8MM
ENABLE_I8MM
// HEVC narrow (w=4) usmmla fused HV (strictly faster than byte-domain NEON!)
emit_epel_hv i8mm, hevc, put,   ff_hevc_put_hevc_epel_hv,       neon_i8mm, 4
emit_epel_hv i8mm, hevc, uni,   ff_hevc_put_hevc_epel_uni_hv,   neon_i8mm, 4
emit_epel_hv i8mm, hevc, bi,    ff_hevc_put_hevc_epel_bi_hv,    neon_i8mm, 4
emit_epel_hv i8mm, hevc, uni_w, ff_hevc_put_hevc_epel_uni_w_hv, neon_i8mm, 4
emit_epel_hv i8mm, hevc, bi_w,  ff_hevc_put_hevc_epel_bi_w_hv,  neon_i8mm, 4

// VVC fused HV I8MM: usmmla for w=4,8; fused usdot+st4 for w=16,32,64,128!
emit_epel_hv i8mm, vvc,  put,   ff_vvc_put_epel_hv,             neon_i8mm, 4,   is_usdot=0
emit_epel_hv i8mm, vvc,  put,   ff_vvc_put_epel_hv,             neon_i8mm, 8,   is_usdot=0
.irp w, 16, 32, 64, 128
emit_epel_hv i8mm, vvc,  put,   ff_vvc_put_epel_hv,             neon_i8mm, \w,  is_usdot=1
.endr
DISABLE_I8MM
#endif // HAVE_I8MM

.macro EPEL_UNI_W_V_HEADER
        ldr             x12, [sp, #8]
        movrel          x9, epel_filters
        add             x9, x9, x12, lsl #2
        ld4r            {v0.16b, v1.16b, v2.16b, v3.16b}, [x9] // filter
        neg             v0.16b, v0.16b
        neg             v3.16b, v3.16b
        mov             w10, #-6
        sub             w10, w10, w5
        dup             v30.8h, w6
        dup             v31.4s, w10
        dup             v29.4s, w7
        sub             x2, x2, x3
.endm

.macro EPEL_UNI_W_V4_CALC d0, s0, s1, s2, s3
        movi            \d0\().16b, #0
        umlsl           \d0\().8h, \s0\().8b, v0.8b
        umlal           \d0\().8h, \s1\().8b, v1.8b
        umlal           \d0\().8h, \s2\().8b, v2.8b
        umlsl           \d0\().8h, \s3\().8b, v3.8b
        smull           \d0\().4s, \d0\().4h, v30.4h
        sqrshl          \d0\().4s, \d0\().4s, v31.4s
        sqadd           \d0\().4s, \d0\().4s, v29.4s
        sqxtn           \d0\().4h, \d0\().4s
        sqxtun          \d0\().8b, \d0\().8h
.endm

function ff_hevc_put_hevc_epel_uni_w_v4_8_neon, export=1
        EPEL_UNI_W_V_HEADER

        ldr             s4, [x2]
        ldr             s5, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             s6, [x2]
1:
        ldr             s7, [x2, x3]
        subs            w4, w4, #1
        add             x2, x2, x3, lsl #1
        EPEL_UNI_W_V4_CALC v16, v4, v5, v6, v7
        str             s16, [x0]
        b.eq            2f
        add             x0, x0, x1
        ldr             s4, [x2]
        subs            w4, w4, #1
        EPEL_UNI_W_V4_CALC v17, v5, v6, v7, v4
        str             s17, [x0]
        add             x0, x0, x1
        b.eq            2f
        ldr             s5, [x2, x3]
        subs            w4, w4, #1
        add             x2, x2, x3, lsl #1
        EPEL_UNI_W_V4_CALC v18, v6, v7, v4, v5
        str             s18, [x0]
        add             x0, x0, x1
        b.eq            2f
        ldr             s6, [x2]
        subs            w4, w4, #1
        EPEL_UNI_W_V4_CALC v19, v7, v4, v5, v6
        str             s19, [x0]
        add             x0, x0, x1
        b.hi            1b
2:
        ret
endfunc

.macro EPEL_UNI_W_V8_CALC d0, s0, s1, s2, s3, t0, t1
        movi            \d0\().16b, #0
        umlsl           \d0\().8h, \s0\().8b, v0.8b
        umlal           \d0\().8h, \s1\().8b, v1.8b
        umlal           \d0\().8h, \s2\().8b, v2.8b
        umlsl           \d0\().8h, \s3\().8b, v3.8b
        smull           \t0\().4s, \d0\().4h, v30.4h
        smull2          \t1\().4s, \d0\().8h, v30.8h
        sqrshl          \t0\().4s, \t0\().4s, v31.4s
        sqrshl          \t1\().4s, \t1\().4s, v31.4s
        sqadd           \t0\().4s, \t0\().4s, v29.4s
        sqadd           \t1\().4s, \t1\().4s, v29.4s
        sqxtn           \d0\().4h, \t0\().4s
        sqxtn2          \d0\().8h, \t1\().4s
        sqxtun          \d0\().8b, \d0\().8h
.endm

function ff_hevc_put_hevc_epel_uni_w_v6_8_neon, export=1
        EPEL_UNI_W_V_HEADER

        sub             x1, x1, #4
        ldr             d4, [x2]
        ldr             d5, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             d6, [x2]
1:
        ldr             d7, [x2, x3]
        subs            w4, w4, #1
        add             x2, x2, x3, lsl #1
        EPEL_UNI_W_V8_CALC v16, v4, v5, v6, v7, v20, v21
        str             s16, [x0], #4
        st1             {v16.h}[2], [x0], x1
        b.eq            2f
        ldr             d4, [x2]
        subs            w4, w4, #1
        EPEL_UNI_W_V8_CALC v17, v5, v6, v7, v4, v20, v21
        str             s17, [x0], #4
        st1             {v17.h}[2], [x0], x1
        b.eq            2f
        ldr             d5, [x2, x3]
        subs            w4, w4, #1
        add             x2, x2, x3, lsl #1
        EPEL_UNI_W_V8_CALC v18, v6, v7, v4, v5, v20, v21
        str             s18, [x0], #4
        st1             {v18.h}[2], [x0], x1
        b.eq            2f
        ldr             d6, [x2]
        subs            w4, w4, #1
        EPEL_UNI_W_V8_CALC v19, v7, v4, v5, v6, v20, v21
        str             s19, [x0], #4
        st1             {v19.h}[2], [x0], x1
        b.hi            1b
2:
        ret
endfunc

function ff_hevc_put_hevc_epel_uni_w_v8_8_neon, export=1
        EPEL_UNI_W_V_HEADER

        ldr             d4, [x2]
        ldr             d5, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             d6, [x2]
1:
        ldr             d7, [x2, x3]
        subs            w4, w4, #1
        add             x2, x2, x3, lsl #1
        EPEL_UNI_W_V8_CALC v16, v4, v5, v6, v7, v20, v21
        str             d16, [x0]
        add             x0, x0, x1
        b.eq            2f
        ldr             d4, [x2]
        subs            w4, w4, #1
        EPEL_UNI_W_V8_CALC v17, v5, v6, v7, v4, v20, v21
        str             d17, [x0]
        add             x0, x0, x1
        b.eq            2f
        ldr             d5, [x2, x3]
        subs            w4, w4, #1
        add             x2, x2, x3, lsl #1
        EPEL_UNI_W_V8_CALC v18, v6, v7, v4, v5, v20, v21
        str             d18, [x0]
        add             x0, x0, x1
        b.eq            2f
        ldr             d6, [x2]
        subs            w4, w4, #1
        EPEL_UNI_W_V8_CALC v19, v7, v4, v5, v6, v20, v21
        str             d19, [x0]
        add             x0, x0, x1
        b.hi            1b
2:
        ret
endfunc

.macro EPEL_UNI_W_V12_CALC d0, d1, s0, s1, s2, s3, t0, t1, t2, t3
        movi            \d0\().16b, #0
        movi            \d1\().16b, #0
        umlsl           \d0\().8h, \s0\().8b, v0.8b
        umlsl2          \d1\().8h, \s0\().16b, v0.16b
        umlal           \d0\().8h, \s1\().8b, v1.8b
        umlal2          \d1\().8h, \s1\().16b, v1.16b
        umlal           \d0\().8h, \s2\().8b, v2.8b
        umlal2          \d1\().8h, \s2\().16b, v2.16b
        umlsl           \d0\().8h, \s3\().8b, v3.8b
        umlsl2          \d1\().8h, \s3\().16b, v3.16b

        smull           \t0\().4s, \d0\().4h, v30.4h
        smull2          \t1\().4s, \d0\().8h, v30.8h
        smull           \t2\().4s, \d1\().4h, v30.4h

        sqrshl          \t0\().4s, \t0\().4s, v31.4s
        sqrshl          \t1\().4s, \t1\().4s, v31.4s
        sqrshl          \t2\().4s, \t2\().4s, v31.4s
        sqadd           \t0\().4s, \t0\().4s, v29.4s
        sqadd           \t1\().4s, \t1\().4s, v29.4s
        sqadd           \t2\().4s, \t2\().4s, v29.4s

        sqxtn           \d0\().4h, \t0\().4s
        sqxtn2          \d0\().8h, \t1\().4s
        sqxtn           \d1\().4h, \t2\().4s
        sqxtun          \d0\().8b,  \d0\().8h
        sqxtun2         \d0\().16b, \d1\().8h
.endm

function ff_hevc_put_hevc_epel_uni_w_v12_8_neon, export=1
        EPEL_UNI_W_V_HEADER

        ldr             q4, [x2]
        ldr             q5, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             q6, [x2]
        sub             x1, x1, #8
1:
        ldr             q7, [x2, x3]
        subs            w4, w4, #1
        add             x2, x2, x3, lsl #1
        EPEL_UNI_W_V12_CALC v16, v17, v4, v5, v6, v7, v24, v25, v26, v27
        str             d16, [x0], #8
        st1             {v16.s}[2], [x0]
        add             x0, x0, x1
        b.eq            2f
        ldr             q4, [x2]
        subs            w4, w4, #1
        EPEL_UNI_W_V12_CALC v18, v19, v5, v6, v7, v4, v24, v25, v26, v27
        str             d18, [x0], #8
        st1             {v18.s}[2], [x0]
        add             x0, x0, x1
        b.eq            2f
        ldr             q5, [x2, x3]
        subs            w4, w4, #1
        add             x2, x2, x3, lsl #1
        EPEL_UNI_W_V12_CALC v20, v21, v6, v7, v4, v5, v24, v25, v26, v27
        str             d20, [x0], #8
        st1             {v20.s}[2], [x0]
        add             x0, x0, x1
        b.eq            2f
        ldr             q6, [x2]
        subs            w4, w4, #1
        EPEL_UNI_W_V12_CALC v22, v23, v7, v4, v5, v6, v24, v25, v26, v27
        str             d22, [x0], #8
        st1             {v22.s}[2], [x0]
        add             x0, x0, x1
        b.hi            1b
2:
        ret
endfunc

.macro EPEL_UNI_W_V16_CALC d0, d1, s0, s1, s2, s3, t0, t1, t2, t3
        movi            \d0\().16b, #0
        movi            \d1\().16b, #0
        umlsl           \d0\().8h, \s0\().8b, v0.8b
        umlsl2          \d1\().8h, \s0\().16b, v0.16b
        umlal           \d0\().8h, \s1\().8b, v1.8b
        umlal2          \d1\().8h, \s1\().16b, v1.16b
        umlal           \d0\().8h, \s2\().8b, v2.8b
        umlal2          \d1\().8h, \s2\().16b, v2.16b
        umlsl           \d0\().8h, \s3\().8b, v3.8b
        umlsl2          \d1\().8h, \s3\().16b, v3.16b

        smull           \t0\().4s, \d0\().4h, v30.4h
        smull2          \t1\().4s, \d0\().8h, v30.8h
        smull           \t2\().4s, \d1\().4h, v30.4h
        smull2          \t3\().4s, \d1\().8h, v30.8h

        sqrshl          \t0\().4s, \t0\().4s, v31.4s
        sqrshl          \t1\().4s, \t1\().4s, v31.4s
        sqrshl          \t2\().4s, \t2\().4s, v31.4s
        sqrshl          \t3\().4s, \t3\().4s, v31.4s
        sqadd           \t0\().4s, \t0\().4s, v29.4s
        sqadd           \t1\().4s, \t1\().4s, v29.4s
        sqadd           \t2\().4s, \t2\().4s, v29.4s
        sqadd           \t3\().4s, \t3\().4s, v29.4s

        sqxtn           \d0\().4h, \t0\().4s
        sqxtn2          \d0\().8h, \t1\().4s
        sqxtn           \d1\().4h, \t2\().4s
        sqxtn2          \d1\().8h, \t3\().4s
        sqxtun          \d0\().8b,  \d0\().8h
        sqxtun2         \d0\().16b, \d1\().8h
.endm


function ff_hevc_put_hevc_epel_uni_w_v16_8_neon, export=1
        EPEL_UNI_W_V_HEADER

        ldr             q4, [x2]
        ldr             q5, [x2, x3]
        add             x2, x2, x3, lsl #1
        ldr             q6, [x2]
1:
        ldr             q7, [x2, x3]
        subs            w4, w4, #1
        add             x2, x2, x3, lsl #1
        EPEL_UNI_W_V16_CALC v16, v17, v4, v5, v6, v7, v24, v25, v26, v27
        str             q16, [x0]
        add             x0, x0, x1
        b.eq            2f
        ldr             q4, [x2]
        subs            w4, w4, #1
        EPEL_UNI_W_V16_CALC v18, v19, v5, v6, v7, v4, v24, v25, v26, v27
        str             q18, [x0]
        add             x0, x0, x1
        b.eq            2f
        ldr             q5, [x2, x3]
        subs            w4, w4, #1
        add             x2, x2, x3, lsl #1
        EPEL_UNI_W_V16_CALC v20, v21, v6, v7, v4, v5, v24, v25, v26, v27
        str             q20, [x0]
        add             x0, x0, x1
        b.eq            2f
        ldr             q6, [x2]
        subs            w4, w4, #1
        EPEL_UNI_W_V16_CALC v22, v23, v7, v4, v5, v6, v24, v25, v26, v27
        str             q22, [x0]
        add             x0, x0, x1
        b.hi            1b
2:
        ret
endfunc



function ff_hevc_put_hevc_epel_uni_w_v24_8_neon, export=1
        EPEL_UNI_W_V_HEADER

        ldp             q16, q17, [x2]
        add             x2, x2, x3
        ldp             q18, q19, [x2]
        add             x2, x2, x3
        ldp             q20, q21, [x2]
        add             x2, x2, x3
1:
        ldp             q22, q23, [x2]
        subs            w4, w4, #1
        add             x2, x2, x3
        EPEL_UNI_W_V16_CALC v4, v5, v16, v18, v20, v22, v24, v25, v26, v27
        EPEL_UNI_W_V8_CALC  v6, v17, v19, v21, v23, v24, v25
        str             q4, [x0]
        str             d6, [x0, #16]
        add             x0, x0, x1
        b.eq            2f
        ldp             q16, q17, [x2]
        subs            w4, w4, #1
        add             x2, x2, x3
        EPEL_UNI_W_V16_CALC v4, v5, v18, v20, v22, v16, v24, v25, v26, v27
        EPEL_UNI_W_V8_CALC  v6, v19, v21, v23, v17, v24, v25
        str             q4, [x0]
        str             d6, [x0, #16]
        add             x0, x0, x1
        b.eq            2f
        ldp             q18, q19, [x2]
        subs            w4, w4, #1
        add             x2, x2, x3
        EPEL_UNI_W_V16_CALC v4, v5, v20, v22, v16, v18,  v24, v25, v26, v27
        EPEL_UNI_W_V8_CALC  v6, v21, v23, v17, v19, v24, v25
        str             q4, [x0]
        str             d6, [x0, #16]
        add             x0, x0, x1
        b.eq            2f
        ldp             q20, q21, [x2]
        subs            w4, w4, #1
        add             x2, x2, x3
        EPEL_UNI_W_V16_CALC v4, v5, v22, v16, v18, v20, v24, v25, v26, v27
        EPEL_UNI_W_V8_CALC  v6, v23, v17, v19, v21, v24, v25
        str             q4, [x0]
        str             d6, [x0, #16]
        add             x0, x0, x1
        b.hi            1b
2:
        ret
endfunc

function ff_hevc_put_hevc_epel_uni_w_v32_8_neon, export=1
        EPEL_UNI_W_V_HEADER

        ldp             q16, q17, [x2]
        add             x2, x2, x3
        ldp             q18, q19, [x2]
        add             x2, x2, x3
        ldp             q20, q21, [x2]
        add             x2, x2, x3
1:
        ldp             q22, q23, [x2]
        subs            w4, w4, #1
        add             x2, x2, x3
        EPEL_UNI_W_V16_CALC v4, v5, v16, v18, v20, v22, v24, v25, v26, v27
        EPEL_UNI_W_V16_CALC v6, v7, v17, v19, v21, v23, v24, v25, v26, v27
        str             q4, [x0]
        str             q6, [x0, #16]
        add             x0, x0, x1
        b.eq            2f
        ldp             q16, q17, [x2]
        subs            w4, w4, #1
        add             x2, x2, x3
        EPEL_UNI_W_V16_CALC v4, v5, v18, v20, v22, v16, v24, v25, v26, v27
        EPEL_UNI_W_V16_CALC v6, v7, v19, v21, v23, v17, v24, v25, v26, v27
        str             q4, [x0]
        str             q6, [x0, #16]
        add             x0, x0, x1
        b.eq            2f
        ldp             q18, q19, [x2]
        subs            w4, w4, #1
        add             x2, x2, x3
        EPEL_UNI_W_V16_CALC v4, v5, v20, v22, v16, v18,  v24, v25, v26, v27
        EPEL_UNI_W_V16_CALC v6, v7, v21, v23, v17, v19, v24, v25, v26, v27
        str             q4, [x0]
        str             q6, [x0, #16]
        add             x0, x0, x1
        b.eq            2f
        ldp             q20, q21, [x2]
        subs            w4, w4, #1
        add             x2, x2, x3
        EPEL_UNI_W_V16_CALC v4, v5, v22, v16, v18, v20, v24, v25, v26, v27
        EPEL_UNI_W_V16_CALC v6, v7, v23, v17, v19, v21, v24, v25, v26, v27
        str             q4, [x0]
        str             q6, [x0, #16]
        add             x0, x0, x1
        b.hi            1b
2:
        ret
endfunc

function ff_hevc_put_hevc_epel_uni_w_v48_8_neon, export=1
        EPEL_UNI_W_V_HEADER
        stp             d8, d9, [sp, #-32]!
        stp             d10, d11, [sp, #16]

        ld1             {v16.16b, v17.16b, v18.16b}, [x2], x3
        ld1             {v19.16b, v20.16b, v21.16b}, [x2], x3
        ld1             {v22.16b, v23.16b, v24.16b}, [x2], x3
1:
        ld1             {v25.16b, v26.16b, v27.16b}, [x2], x3
        subs            w4, w4, #1
        EPEL_UNI_W_V16_CALC v4, v6, v16, v19, v22, v25, v8, v9, v10, v11
        EPEL_UNI_W_V16_CALC v5, v7, v17, v20, v23, v26, v8, v9, v10, v11
        EPEL_UNI_W_V16_CALC v6, v7, v18, v21, v24, v27, v8, v9, v10, v11
        st1             {v4.16b, v5.16b, v6.16b}, [x0], x1
        b.eq            2f
        ld1             {v16.16b, v17.16b, v18.16b}, [x2], x3
        subs            w4, w4, #1
        EPEL_UNI_W_V16_CALC v4, v6, v19, v22, v25, v16, v8, v9, v10, v11
        EPEL_UNI_W_V16_CALC v5, v7, v20, v23, v26, v17, v8, v9, v10, v11
        EPEL_UNI_W_V16_CALC v6, v7, v21, v24, v27, v18, v8, v9, v10, v11
        st1             {v4.16b, v5.16b, v6.16b}, [x0], x1
        b.eq            2f
        ld1             {v19.16b, v20.16b, v21.16b}, [x2], x3
        subs            w4, w4, #1
        EPEL_UNI_W_V16_CALC v4, v6,  v22, v25, v16, v19, v8, v9, v10, v11
        EPEL_UNI_W_V16_CALC v5, v7,  v23, v26, v17, v20, v8, v9, v10, v11
        EPEL_UNI_W_V16_CALC v6, v7,  v24, v27, v18, v21, v8, v9, v10, v11
        st1             {v4.16b, v5.16b, v6.16b}, [x0], x1
        b.eq            2f
        ld1             {v22.16b, v23.16b, v24.16b}, [x2], x3
        subs            w4, w4, #1
        EPEL_UNI_W_V16_CALC v4, v6,  v25, v16, v19, v22, v8, v9, v10, v11
        EPEL_UNI_W_V16_CALC v5, v7,  v26, v17, v20, v23, v8, v9, v10, v11
        EPEL_UNI_W_V16_CALC v6, v7,  v27, v18, v21, v24, v8, v9, v10, v11
        st1             {v4.16b, v5.16b, v6.16b}, [x0], x1
        b.hi            1b
2:
        ldp             d10, d11, [sp, #16]
        ldp             d8, d9, [sp], #32
        ret
endfunc

function ff_hevc_put_hevc_epel_uni_w_v64_8_neon, export=1
        EPEL_UNI_W_V_HEADER
        stp             d8, d9, [sp, #-64]!
        stp             d10, d11, [sp, #16]
        stp             d12, d13, [sp, #32]
        stp             d14, d15, [sp, #48]

        ld1             {v16.16b, v17.16b, v18.16b, v19.16b}, [x2], x3
        ld1             {v20.16b, v21.16b, v22.16b, v23.16b}, [x2], x3
        ld1             {v24.16b, v25.16b, v26.16b, v27.16b}, [x2], x3
1:
        ld1             {v12.16b, v13.16b, v14.16b, v15.16b}, [x2], x3
        subs            w4, w4, #1
        EPEL_UNI_W_V16_CALC v4, v6, v16, v20, v24, v12, v8, v9, v10, v11
        EPEL_UNI_W_V16_CALC v5, v7, v17, v21, v25, v13, v8, v9, v10, v11
        EPEL_UNI_W_V16_CALC v6, v7, v18, v22, v26, v14, v8, v9, v10, v11
        EPEL_UNI_W_V16_CALC v7,v28, v19, v23, v27, v15, v8, v9, v10, v11
        st1             {v4.16b, v5.16b, v6.16b, v7.16b}, [x0], x1
        b.eq            2f
        ld1             {v16.16b, v17.16b, v18.16b, v19.16b}, [x2], x3
        subs            w4, w4, #1
        EPEL_UNI_W_V16_CALC v4, v6, v20, v24, v12, v16, v8, v9, v10, v11
        EPEL_UNI_W_V16_CALC v5, v7, v21, v25, v13, v17, v8, v9, v10, v11
        EPEL_UNI_W_V16_CALC v6, v7, v22, v26, v14, v18, v8, v9, v10, v11
        EPEL_UNI_W_V16_CALC v7,v28, v23, v27, v15, v19, v8, v9, v10, v11
        st1             {v4.16b, v5.16b, v6.16b, v7.16b}, [x0], x1
        b.eq            2f
        ld1             {v20.16b, v21.16b, v22.16b, v23.16b}, [x2], x3
        subs            w4, w4, #1
        EPEL_UNI_W_V16_CALC v4, v6, v24, v12, v16, v20, v8, v9, v10, v11
        EPEL_UNI_W_V16_CALC v5, v7, v25, v13, v17, v21, v8, v9, v10, v11
        EPEL_UNI_W_V16_CALC v6, v7, v26, v14, v18, v22, v8, v9, v10, v11
        EPEL_UNI_W_V16_CALC v7,v28, v27, v15, v19, v23, v8, v9, v10, v11
        st1             {v4.16b, v5.16b, v6.16b, v7.16b}, [x0], x1
        b.eq            2f
        ld1             {v24.16b, v25.16b, v26.16b, v27.16b}, [x2], x3
        subs            w4, w4, #1
        EPEL_UNI_W_V16_CALC v4, v6, v12, v16, v20, v24, v8, v9, v10, v11
        EPEL_UNI_W_V16_CALC v5, v7, v13, v17, v21, v25, v8, v9, v10, v11
        EPEL_UNI_W_V16_CALC v6, v7, v14, v18, v22, v26, v8, v9, v10, v11
        EPEL_UNI_W_V16_CALC v7,v28, v15, v19, v23, v27, v8, v9, v10, v11
        st1             {v4.16b, v5.16b, v6.16b, v7.16b}, [x0], x1
        b.hi            1b
2:
        ldp             d10, d11, [sp, #16]
        ldp             d12, d13, [sp, #32]
        ldp             d14, d15, [sp, #48]
        ldp             d8, d9, [sp], #64
        ret
endfunc
