/*
 * Apple ProRes encoder AArch64 NEON DSP kernels
 *
 * Copyright (c) 2026 Deckard Player contributors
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

const prores_fdct10_consts, align=4
        .short  4433, 10703, 10704, 11363, 11362,  9633,  6436,  6437
        .short  2260,  2261,  2259,     0,     0,     0,     0,     0
endconst

const prores_nz_bits, align=4
        .byte   1, 2, 4, 8, 16, 32, 64, 128
        .byte   1, 2, 4, 8, 16, 32, 64, 128
endconst

/* Tree-reduced odd MACs for lower critical-path latency on Apple Silicon / AArch64 */
.macro PRORES_FDCT10_ODD shift
        /* v28=a(r3-r4), v29=b(r2-r5), v30=c(r1-r6), v31=d(r0-r7) */
        /* y7 = (9633*b - 11363*a) + (2260*d - 6436*c) */
        smull           v2.4s,  v29.4h, v0.h[5]
        smull2          v3.4s,  v29.8h, v0.h[5]
        smull           v4.4s,  v31.4h, v1.h[0]
        smull2          v5.4s,  v31.8h, v1.h[0]
        smlsl           v2.4s,  v28.4h, v0.h[3]
        smlsl2          v3.4s,  v28.8h, v0.h[3]
        smlsl           v4.4s,  v30.4h, v0.h[6]
        smlsl2          v5.4s,  v30.8h, v0.h[6]
        add             v2.4s,  v2.4s,  v4.4s
        add             v3.4s,  v3.4s,  v5.4s

        /* y5 = (9633*a + 2261*b) + (6437*d - 11362*c) */
        smull           v4.4s,  v28.4h, v0.h[5]
        smull2          v5.4s,  v28.8h, v0.h[5]
        smull           v6.4s,  v31.4h, v0.h[7]
        smull2          v7.4s,  v31.8h, v0.h[7]
        rshrn           v23.4h, v2.4s,  #\shift
        rshrn2          v23.8h, v3.4s,  #\shift
        smlal           v4.4s,  v29.4h, v1.h[1]
        smlal2          v5.4s,  v29.8h, v1.h[1]
        smlsl           v6.4s,  v30.4h, v0.h[4]
        smlsl2          v7.4s,  v30.8h, v0.h[4]
        add             v4.4s,  v4.4s,  v6.4s
        add             v5.4s,  v5.4s,  v7.4s

        /* y3 = (9633*d - 6436*a) + (-11362*b - 2259*c) */
        smull           v2.4s,  v31.4h, v0.h[5]
        smull2          v3.4s,  v31.8h, v0.h[5]
        smull           v6.4s,  v29.4h, v0.h[4]
        smull2          v7.4s,  v29.8h, v0.h[4]
        rshrn           v21.4h, v4.4s,  #\shift
        rshrn2          v21.8h, v5.4s,  #\shift
        smlsl           v2.4s,  v28.4h, v0.h[6]
        smlsl2          v3.4s,  v28.8h, v0.h[6]
        smlal           v6.4s,  v30.4h, v1.h[2]
        smlal2          v7.4s,  v30.8h, v1.h[2]
        sub             v2.4s,  v2.4s,  v6.4s
        sub             v3.4s,  v3.4s,  v7.4s

        /* y1 = (2260*a + 6437*b) + (9633*c + 11363*d) */
        smull           v4.4s,  v28.4h, v1.h[0]
        smull2          v5.4s,  v28.8h, v1.h[0]
        smull           v6.4s,  v30.4h, v0.h[5]
        smull2          v7.4s,  v30.8h, v0.h[5]
        rshrn           v19.4h, v2.4s,  #\shift
        rshrn2          v19.8h, v3.4s,  #\shift
        smlal           v4.4s,  v29.4h, v0.h[7]
        smlal2          v5.4s,  v29.8h, v0.h[7]
        smlal           v6.4s,  v31.4h, v0.h[3]
        smlal2          v7.4s,  v31.8h, v0.h[3]
        add             v4.4s,  v4.4s,  v6.4s
        add             v5.4s,  v5.4s,  v7.4s
        rshrn           v17.4h, v4.4s,  #\shift
        rshrn2          v17.8h, v5.4s,  #\shift
.endm

.macro PRORES_FDCT10_ONE src, stride, dst
        ld1             {v16.8h}, [\src], \stride
        ld1             {v17.8h}, [\src], \stride
        ld1             {v18.8h}, [\src], \stride
        ld1             {v19.8h}, [\src], \stride
        ld1             {v20.8h}, [\src], \stride
        ld1             {v21.8h}, [\src], \stride
        ld1             {v22.8h}, [\src], \stride
        ld1             {v23.8h}, [\src]

        transpose_8x8H  v16, v17, v18, v19, v20, v21, v22, v23, v31, v2

        /* Pass 1 */
        add             v24.8h, v16.8h, v23.8h
        sub             v31.8h, v16.8h, v23.8h
        add             v25.8h, v17.8h, v22.8h
        sub             v30.8h, v17.8h, v22.8h
        add             v26.8h, v18.8h, v21.8h
        sub             v29.8h, v18.8h, v21.8h
        add             v27.8h, v19.8h, v20.8h
        sub             v28.8h, v19.8h, v20.8h

        add             v4.8h,  v24.8h, v27.8h
        sub             v5.8h,  v24.8h, v27.8h
        add             v6.8h,  v25.8h, v26.8h
        sub             v7.8h,  v25.8h, v26.8h

        add             v16.8h, v4.8h,  v6.8h
        sub             v20.8h, v4.8h,  v6.8h
        shl             v16.8h, v16.8h, #1
        shl             v20.8h, v20.8h, #1

        smull           v2.4s,  v7.4h,  v0.h[0]
        smull2          v3.4s,  v7.8h,  v0.h[0]
        smull           v4.4s,  v5.4h,  v0.h[0]
        smull2          v6.4s,  v5.8h,  v0.h[0]
        smlal           v2.4s,  v5.4h,  v0.h[1]
        smlal2          v3.4s,  v5.8h,  v0.h[1]
        smlsl           v4.4s,  v7.4h,  v0.h[2]
        smlsl2          v6.4s,  v7.8h,  v0.h[2]
        rshrn           v18.4h, v2.4s,  #12
        rshrn2          v18.8h, v3.4s,  #12
        rshrn           v22.4h, v4.4s,  #12
        rshrn2          v22.8h, v6.4s,  #12

        PRORES_FDCT10_ODD 12

        transpose_8x8H  v16, v17, v18, v19, v20, v21, v22, v23, v31, v2

        /* Pass 2 */
        sub             v28.8h, v19.8h, v20.8h
        sub             v29.8h, v18.8h, v21.8h
        sub             v30.8h, v17.8h, v22.8h
        sub             v31.8h, v16.8h, v23.8h

        saddl           v2.4s,  v16.4h, v23.4h
        saddl2          v3.4s,  v16.8h, v23.8h
        saddl           v4.4s,  v19.4h, v20.4h
        saddl2          v5.4s,  v19.8h, v20.8h
        add             v2.4s,  v2.4s,  v4.4s
        add             v3.4s,  v3.4s,  v5.4s

        saddl           v4.4s,  v17.4h, v22.4h
        saddl2          v5.4s,  v17.8h, v22.8h
        saddl           v6.4s,  v18.4h, v21.4h
        saddl2          v7.4s,  v18.8h, v21.8h
        add             v4.4s,  v4.4s,  v6.4s
        add             v5.4s,  v5.4s,  v7.4s

        add             v6.4s,  v2.4s,  v4.4s
        add             v7.4s,  v3.4s,  v5.4s
        sub             v2.4s,  v2.4s,  v4.4s
        sub             v3.4s,  v3.4s,  v5.4s
        rshrn           v24.4h, v6.4s,  #2
        rshrn2          v24.8h, v7.4s,  #2
        rshrn           v25.4h, v2.4s,  #2
        rshrn2          v25.8h, v3.4s,  #2

        sub             v16.8h, v16.8h, v19.8h      /* d03 */
        sub             v23.8h, v23.8h, v20.8h      /* d74 */
        sub             v17.8h, v17.8h, v18.8h      /* d12 */
        sub             v22.8h, v22.8h, v21.8h      /* d65 */

        /* y2 = (d12*4433 + d03*10703) + (d65*4433 + d74*10703) */
        smull           v2.4s,  v17.4h, v0.h[0]
        smull2          v3.4s,  v17.8h, v0.h[0]
        smull           v4.4s,  v22.4h, v0.h[0]
        smull2          v5.4s,  v22.8h, v0.h[0]
        smlal           v2.4s,  v16.4h, v0.h[1]
        smlal2          v3.4s,  v16.8h, v0.h[1]
        smlal           v4.4s,  v23.4h, v0.h[1]
        smlal2          v5.4s,  v23.8h, v0.h[1]
        add             v2.4s,  v2.4s,  v4.4s
        add             v3.4s,  v3.4s,  v5.4s

        /* y6 = (d03*4433 - d12*10704) + (d74*4433 - d65*10704) */
        smull           v4.4s,  v16.4h, v0.h[0]
        smull2          v5.4s,  v16.8h, v0.h[0]
        smull           v6.4s,  v23.4h, v0.h[0]
        smull2          v7.4s,  v23.8h, v0.h[0]
        rshrn           v18.4h, v2.4s,  #15
        rshrn2          v18.8h, v3.4s,  #15
        smlsl           v4.4s,  v17.4h, v0.h[2]
        smlsl2          v5.4s,  v17.8h, v0.h[2]
        smlsl           v6.4s,  v22.4h, v0.h[2]
        smlsl2          v7.4s,  v22.8h, v0.h[2]
        add             v4.4s,  v4.4s,  v6.4s
        add             v5.4s,  v5.4s,  v7.4s
        rshrn           v22.4h, v4.4s,  #15
        rshrn2          v22.8h, v5.4s,  #15

        mov             v16.16b, v24.16b
        mov             v20.16b, v25.16b

        PRORES_FDCT10_ODD 15

        st1             {v16.8h, v17.8h, v18.8h, v19.8h}, [\dst], #64
        st1             {v20.8h, v21.8h, v22.8h, v23.8h}, [\dst]
.endm

/*
 * void ff_prores_fdct_get2_neon(const uint16_t *src0, const uint16_t *src1,
 *                               ptrdiff_t linesize, int16_t *blk0, int16_t *blk1)
 */
function ff_prores_fdct_get2_neon, export=1
        movrel          x9, prores_fdct10_consts
        ld1             {v0.8h, v1.8h}, [x9]

        PRORES_FDCT10_ONE x0, x2, x3
        PRORES_FDCT10_ONE x1, x2, x4
        ret
endfunc

/*
 * void ff_prores_transpose_scan_blocks_neon(int16_t *dst, const int16_t *src,
 *                                           const uint8_t *inv_scan,
 *                                           int blocks_per_slice)
 */
function ff_prores_transpose_scan_blocks_neon, export=1
        /* x0=dst, x1=src, x2=inv_scan, w3=bps */
        sxtw            x3, w3
        lsl             x4, x3, #1                  /* dst_row_stride = bps * 2 */
        cmp             x3, #8
        b.lt            3f

        mov             x5, #0                      /* b0 = 0 */
1:
        mov             x6, x1                      /* s0 = src */
        mov             x7, #0                      /* k = 0 */
2:
        ldr             q16, [x6, #0*128]
        ldr             q17, [x6, #1*128]
        ldr             q18, [x6, #2*128]
        ldr             q19, [x6, #3*128]
        ldr             q20, [x6, #4*128]
        ldr             q21, [x6, #5*128]
        ldr             q22, [x6, #6*128]
        ldr             q23, [x6, #7*128]

        transpose_8x8H  v16, v17, v18, v19, v20, v21, v22, v23, v24, v25

        ldrb            w9,  [x2, x7]
        mul             x9,  x9,  x4
        str             q16, [x0, x9]
        add             x10, x7,  #1
        ldrb            w9,  [x2, x10]
        mul             x9,  x9,  x4
        str             q17, [x0, x9]
        add             x10, x7,  #2
        ldrb            w9,  [x2, x10]
        mul             x9,  x9,  x4
        str             q18, [x0, x9]
        add             x10, x7,  #3
        ldrb            w9,  [x2, x10]
        mul             x9,  x9,  x4
        str             q19, [x0, x9]
        add             x10, x7,  #4
        ldrb            w9,  [x2, x10]
        mul             x9,  x9,  x4
        str             q20, [x0, x9]
        add             x10, x7,  #5
        ldrb            w9,  [x2, x10]
        mul             x9,  x9,  x4
        str             q21, [x0, x9]
        add             x10, x7,  #6
        ldrb            w9,  [x2, x10]
        mul             x9,  x9,  x4
        str             q22, [x0, x9]
        add             x10, x7,  #7
        ldrb            w9,  [x2, x10]
        mul             x9,  x9,  x4
        str             q23, [x0, x9]

        add             x6,  x6,  #16
        add             x7,  x7,  #8
        cmp             x7,  #64
        b.lt            2b

        add             x0,  x0,  #16
        add             x1,  x1,  #1024
        add             x5,  x5,  #8
        cmp             x5,  x3
        b.lt            1b
        ret

3:      /* scalar fallback for bps = 2 or 4 */
        mov             x5, #0                      /* b = 0 */
4:
        mov             x7, #0                      /* k = 0 */
5:
        ldrh            w8,  [x1, x7, lsl #1]
        ldrb            w9,  [x2, x7]
        mul             x9,  x9,  x4
        add             x9,  x9,  x5, lsl #1
        strh            w8,  [x0, x9]
        add             x7,  x7,  #1
        cmp             x7,  #64
        b.lt            5b
        add             x1,  x1,  #128
        add             x5,  x5,  #1
        cmp             x5,  x3
        b.lt            4b
        ret
endfunc

/*
 * int ff_prores_quant_est_acs_neon(const int16_t *scan_blocks,
 *                                  uint16_t *abs_levels,
 *                                  uint32_t *nz_masks,
 *                                  uint64_t *nz_rows_mask,
 *                                  const ProresQuantParam *qp,
 *                                  int blocks_per_slice)
 */
function ff_prores_quant_est_acs_neon, export=1
        /* x0=scan, x1=absl, x2=nzm, x3=nzrm, x4=qp, w5=bps */
        movrel          x9, prores_nz_bits
        ldr             q0, [x9]                    /* v0 = bit weights */
        movi            v1.4s, #0                   /* v1 = err_sum (4 x uint32) */

        add             x6, x4, #2                  /* qmat + 1 */
        add             x7, x4, #130                /* qmul + 1 */
        add             x8, x4, #514                /* neg_qshift + 1 */

        mov             x9,  #0                     /* row_mask = 0 */
        mov             x10, #1                     /* bit = 1 */
        mov             w11, #63                    /* row count */

        cmp             w5, #32
        b.eq            10f
        cmp             w5, #16
        b.eq            20f
        cmp             w5, #8
        b.eq            30f
        cmp             w5, #4
        b.eq            40f
        b               50f

10:     /* B == 32 */
        ld1             {v16.8h, v17.8h, v18.8h, v19.8h}, [x0], #64
        ldr             h2, [x6], #2                /* qmat[i] */
        ldr             h3, [x7], #2                /* qmul[i] */
        ld1r            {v4.8h}, [x8], #2           /* neg_qshift[i] */

        abs             v16.8h, v16.8h
        abs             v17.8h, v17.8h
        abs             v18.8h, v18.8h
        abs             v19.8h, v19.8h

        umull           v20.4s, v16.4h, v3.h[0]
        umull2          v21.4s, v16.8h, v3.h[0]
        umull           v22.4s, v17.4h, v3.h[0]
        umull2          v23.4s, v17.8h, v3.h[0]
        shrn            v20.4h, v20.4s, #16
        shrn2           v20.8h, v21.4s, #16
        shrn            v22.4h, v22.4s, #16
        shrn2           v22.8h, v23.4s, #16

        umull           v24.4s, v18.4h, v3.h[0]
        umull2          v25.4s, v18.8h, v3.h[0]
        umull           v26.4s, v19.4h, v3.h[0]
        umull2          v27.4s, v19.8h, v3.h[0]
        shrn            v24.4h, v24.4s, #16
        shrn2           v24.8h, v25.4s, #16
        shrn            v26.4h, v26.4s, #16
        shrn2           v26.8h, v27.4s, #16

        ushl            v20.8h, v20.8h, v4.8h
        ushl            v22.8h, v22.8h, v4.8h
        ushl            v24.8h, v24.8h, v4.8h
        ushl            v26.8h, v26.8h, v4.8h

        st1             {v20.8h}, [x1], #16
        st1             {v22.8h}, [x1], #16
        st1             {v24.8h}, [x1], #16
        st1             {v26.8h}, [x1], #16

        mls             v16.8h, v20.8h, v2.h[0]
        mls             v17.8h, v22.8h, v2.h[0]
        mls             v18.8h, v24.8h, v2.h[0]
        mls             v19.8h, v26.8h, v2.h[0]

        uadalp          v1.4s,  v16.8h
        uadalp          v1.4s,  v17.8h
        uadalp          v1.4s,  v18.8h
        uadalp          v1.4s,  v19.8h

        cmtst           v20.8h, v20.8h, v20.8h
        cmtst           v22.8h, v22.8h, v22.8h
        cmtst           v24.8h, v24.8h, v24.8h
        cmtst           v26.8h, v26.8h, v26.8h
        uzp1            v20.16b, v20.16b, v22.16b
        uzp1            v24.16b, v24.16b, v26.16b
        and             v20.16b, v20.16b, v0.16b
        and             v24.16b, v24.16b, v0.16b
        addp            v20.16b, v20.16b, v24.16b
        addp            v20.16b, v20.16b, v20.16b
        addp            v20.8b,  v20.8b,  v20.8b
        fmov            w12, s20
        str             w12, [x2], #4

        cmp             w12, #0
        csel            x13, x10, xzr, ne
        orr             x9,  x9,  x13
        lsl             x10, x10, #1
        subs            w11, w11, #1
        b.ne            10b
        b               90f

20:     /* B == 16 */
        ld1             {v16.8h, v17.8h}, [x0], #32
        ldr             h2, [x6], #2
        ldr             h3, [x7], #2
        ld1r            {v4.8h}, [x8], #2

        abs             v16.8h, v16.8h
        abs             v17.8h, v17.8h

        umull           v20.4s, v16.4h, v3.h[0]
        umull2          v21.4s, v16.8h, v3.h[0]
        umull           v22.4s, v17.4h, v3.h[0]
        umull2          v23.4s, v17.8h, v3.h[0]
        shrn            v20.4h, v20.4s, #16
        shrn2           v20.8h, v21.4s, #16
        shrn            v22.4h, v22.4s, #16
        shrn2           v22.8h, v23.4s, #16

        ushl            v20.8h, v20.8h, v4.8h
        ushl            v22.8h, v22.8h, v4.8h

        st1             {v20.8h}, [x1], #16
        st1             {v22.8h}, [x1], #16

        mls             v16.8h, v20.8h, v2.h[0]
        mls             v17.8h, v22.8h, v2.h[0]
        uadalp          v1.4s,  v16.8h
        uadalp          v1.4s,  v17.8h

        cmtst           v20.8h, v20.8h, v20.8h
        cmtst           v22.8h, v22.8h, v22.8h
        uzp1            v20.16b, v20.16b, v22.16b
        and             v20.16b, v20.16b, v0.16b
        addp            v20.16b, v20.16b, v20.16b
        addp            v20.8b,  v20.8b,  v20.8b
        addp            v20.8b,  v20.8b,  v20.8b
        umov            w12, v20.h[0]
        str             w12, [x2], #4

        cmp             w12, #0
        csel            x13, x10, xzr, ne
        orr             x9,  x9,  x13
        lsl             x10, x10, #1
        subs            w11, w11, #1
        b.ne            20b
        b               90f

30:     /* B == 8 */
        ldr             q16, [x0], #16
        ldr             h2, [x6], #2
        ldr             h3, [x7], #2
        ld1r            {v4.8h}, [x8], #2

        abs             v16.8h, v16.8h
        umull           v20.4s, v16.4h, v3.h[0]
        umull2          v21.4s, v16.8h, v3.h[0]
        shrn            v20.4h, v20.4s, #16
        shrn2           v20.8h, v21.4s, #16
        ushl            v20.8h, v20.8h, v4.8h
        str             q20, [x1], #16

        mls             v16.8h, v20.8h, v2.h[0]
        uadalp          v1.4s,  v16.8h

        cmtst           v20.8h, v20.8h, v20.8h
        xtn             v20.8b, v20.8h
        and             v20.8b, v20.8b, v0.8b
        addv            b20, v20.8b
        umov            w12, v20.b[0]
        str             w12, [x2], #4

        cmp             w12, #0
        csel            x13, x10, xzr, ne
        orr             x9,  x9,  x13
        lsl             x10, x10, #1
        subs            w11, w11, #1
        b.ne            30b
        b               90f

40:     /* B == 4 */
        ldr             d16, [x0], #8
        ldr             h2, [x6], #2
        ldr             h3, [x7], #2
        ld1r            {v4.4h}, [x8], #2

        abs             v16.4h, v16.4h
        umull           v20.4s, v16.4h, v3.h[0]
        shrn            v20.4h, v20.4s, #16
        ushl            v20.4h, v20.4h, v4.4h
        str             d20, [x1], #8

        mls             v16.4h, v20.4h, v2.h[0]
        uadalp          v1.4s,  v16.8h

        cmtst           v20.4h, v20.4h, v20.4h
        xtn             v20.8b, v20.8h
        and             v20.8b, v20.8b, v0.8b
        addv            b20, v20.8b
        umov            w12, v20.b[0]
        str             w12, [x2], #4

        cmp             w12, #0
        csel            x13, x10, xzr, ne
        orr             x9,  x9,  x13
        lsl             x10, x10, #1
        subs            w11, w11, #1
        b.ne            40b
        b               90f

50:     /* B == 2 */
        mov             w15, #0                     /* scalar err_sum */
        add             x8,  x4, #260               /* qshift + 1 (uint32_t) */
51:
        ldrsh           w12, [x0], #2
        ldrsh           w13, [x0], #2
        ldrh            w14, [x6], #2               /* qmat */
        ldrh            w16, [x7], #2               /* qmul */
        ldr             w17, [x8], #4               /* qshift */
        add             w17, w17, #16

        cmp             w12, #0
        cneg            w12, w12, lt
        cmp             w13, #0
        cneg            w13, w13, lt

        mul             w4,  w12, w16
        lsr             w4,  w4,  w17               /* q0 */
        mul             w5,  w13, w16
        lsr             w5,  w5,  w17               /* q1 */

        strh            w4,  [x1], #2
        strh            w5,  [x1], #2

        msub            w12, w4,  w14, w12
        msub            w13, w5,  w14, w13
        add             w15, w15, w12
        add             w15, w15, w13

        cmp             w4,  #0
        cset            w12, ne
        cmp             w5,  #0
        cset            w13, ne
        orr             w12, w12, w13, lsl #1
        str             w12, [x2], #4

        cmp             w12, #0
        csel            x13, x10, xzr, ne
        orr             x9,  x9,  x13
        lsl             x10, x10, #1
        subs            w11, w11, #1
        b.ne            51b

        str             x9, [x3]
        mov             w0, w15
        ret

90:
        str             x9, [x3]
        addv            s1, v1.4s
        fmov            w0, s1
        ret
endfunc

/*
 * uint64_t ff_prores_quant_enc_acs_neon(const int16_t *scan_blocks,
 *                                       int16_t *q_levels,
 *                                       uint32_t *nz_masks,
 *                                       const ProresQuantParam *qp,
 *                                       int blocks_per_slice)
 */
function ff_prores_quant_enc_acs_neon, export=1
        /* x0=scan, x1=ql, x2=nzm, x3=qp, w4=bps */
        movrel          x9, prores_nz_bits
        ldr             q0, [x9]

        add             x7, x3, #130                /* qmul + 1 */
        add             x8, x3, #514                /* neg_qshift + 1 */

        mov             x9,  #0                     /* row_mask */
        mov             x10, #1                     /* bit */
        mov             w11, #63

        cmp             w4, #32
        b.eq            10f
        cmp             w4, #16
        b.eq            20f
        cmp             w4, #8
        b.eq            30f
        cmp             w4, #4
        b.eq            40f
        b               50f

10:     /* B == 32 */
        ld1             {v16.8h, v17.8h, v18.8h, v19.8h}, [x0], #64
        ldr             h3, [x7], #2
        ld1r            {v4.8h}, [x8], #2

        abs             v28.8h, v16.8h
        abs             v29.8h, v17.8h
        abs             v30.8h, v18.8h
        abs             v31.8h, v19.8h

        umull           v20.4s, v28.4h, v3.h[0]
        umull2          v21.4s, v28.8h, v3.h[0]
        umull           v22.4s, v29.4h, v3.h[0]
        umull2          v23.4s, v29.8h, v3.h[0]
        shrn            v20.4h, v20.4s, #16
        shrn2           v20.8h, v21.4s, #16
        shrn            v22.4h, v22.4s, #16
        shrn2           v22.8h, v23.4s, #16

        umull           v24.4s, v30.4h, v3.h[0]
        umull2          v25.4s, v30.8h, v3.h[0]
        umull           v26.4s, v31.4h, v3.h[0]
        umull2          v27.4s, v31.8h, v3.h[0]
        shrn            v24.4h, v24.4s, #16
        shrn2           v24.8h, v25.4s, #16
        shrn            v26.4h, v26.4s, #16
        shrn2           v26.8h, v27.4s, #16

        ushl            v20.8h, v20.8h, v4.8h
        ushl            v22.8h, v22.8h, v4.8h
        ushl            v24.8h, v24.8h, v4.8h
        ushl            v26.8h, v26.8h, v4.8h

        cmlt            v16.8h, v16.8h, #0
        cmlt            v17.8h, v17.8h, #0
        cmlt            v18.8h, v18.8h, #0
        cmlt            v19.8h, v19.8h, #0

        eor             v28.16b, v20.16b, v16.16b
        eor             v29.16b, v22.16b, v17.16b
        eor             v30.16b, v24.16b, v18.16b
        eor             v31.16b, v26.16b, v19.16b
        sub             v28.8h,  v28.8h,  v16.8h
        sub             v29.8h,  v29.8h,  v17.8h
        sub             v30.8h,  v30.8h,  v18.8h
        sub             v31.8h,  v31.8h,  v19.8h
        st1             {v28.8h, v29.8h, v30.8h, v31.8h}, [x1], #64

        cmtst           v20.8h, v20.8h, v20.8h
        cmtst           v22.8h, v22.8h, v22.8h
        cmtst           v24.8h, v24.8h, v24.8h
        cmtst           v26.8h, v26.8h, v26.8h
        uzp1            v20.16b, v20.16b, v22.16b
        uzp1            v24.16b, v24.16b, v26.16b
        and             v20.16b, v20.16b, v0.16b
        and             v24.16b, v24.16b, v0.16b
        addp            v20.16b, v20.16b, v24.16b
        addp            v20.16b, v20.16b, v20.16b
        addp            v20.8b,  v20.8b,  v20.8b
        fmov            w12, s20
        str             w12, [x2], #4

        cmp             w12, #0
        csel            x13, x10, xzr, ne
        orr             x9,  x9,  x13
        lsl             x10, x10, #1
        subs            w11, w11, #1
        b.ne            10b
        mov             x0, x9
        ret

20:     /* B == 16 */
        ld1             {v16.8h, v17.8h}, [x0], #32
        ldr             h3, [x7], #2
        ld1r            {v4.8h}, [x8], #2

        abs             v28.8h, v16.8h
        abs             v29.8h, v17.8h
        umull           v20.4s, v28.4h, v3.h[0]
        umull2          v21.4s, v28.8h, v3.h[0]
        umull           v22.4s, v29.4h, v3.h[0]
        umull2          v23.4s, v29.8h, v3.h[0]
        shrn            v20.4h, v20.4s, #16
        shrn2           v20.8h, v21.4s, #16
        shrn            v22.4h, v22.4s, #16
        shrn2           v22.8h, v23.4s, #16

        ushl            v20.8h, v20.8h, v4.8h
        ushl            v22.8h, v22.8h, v4.8h

        cmlt            v16.8h, v16.8h, #0
        cmlt            v17.8h, v17.8h, #0
        eor             v28.16b, v20.16b, v16.16b
        eor             v29.16b, v22.16b, v17.16b
        sub             v28.8h,  v28.8h,  v16.8h
        sub             v29.8h,  v29.8h,  v17.8h
        st1             {v28.8h, v29.8h}, [x1], #32

        cmtst           v20.8h, v20.8h, v20.8h
        cmtst           v22.8h, v22.8h, v22.8h
        uzp1            v20.16b, v20.16b, v22.16b
        and             v20.16b, v20.16b, v0.16b
        addp            v20.16b, v20.16b, v20.16b
        addp            v20.8b,  v20.8b,  v20.8b
        addp            v20.8b,  v20.8b,  v20.8b
        umov            w12, v20.h[0]
        str             w12, [x2], #4

        cmp             w12, #0
        csel            x13, x10, xzr, ne
        orr             x9,  x9,  x13
        lsl             x10, x10, #1
        subs            w11, w11, #1
        b.ne            20b
        mov             x0, x9
        ret

30:     /* B == 8 */
        ldr             q16, [x0], #16
        ldr             h3, [x7], #2
        ld1r            {v4.8h}, [x8], #2

        abs             v28.8h, v16.8h
        umull           v20.4s, v28.4h, v3.h[0]
        umull2          v21.4s, v28.8h, v3.h[0]
        shrn            v20.4h, v20.4s, #16
        shrn2           v20.8h, v21.4s, #16
        ushl            v20.8h, v20.8h, v4.8h

        cmlt            v16.8h, v16.8h, #0
        eor             v28.16b, v20.16b, v16.16b
        sub             v28.8h,  v28.8h,  v16.8h
        str             q28, [x1], #16

        cmtst           v20.8h, v20.8h, v20.8h
        xtn             v20.8b, v20.8h
        and             v20.8b, v20.8b, v0.8b
        addv            b20, v20.8b
        umov            w12, v20.b[0]
        str             w12, [x2], #4

        cmp             w12, #0
        csel            x13, x10, xzr, ne
        orr             x9,  x9,  x13
        lsl             x10, x10, #1
        subs            w11, w11, #1
        b.ne            30b
        mov             x0, x9
        ret

40:     /* B == 4 */
        ldr             d16, [x0], #8
        ldr             h3, [x7], #2
        ld1r            {v4.4h}, [x8], #2

        abs             v28.4h, v16.4h
        umull           v20.4s, v28.4h, v3.h[0]
        shrn            v20.4h, v20.4s, #16
        ushl            v20.4h, v20.4h, v4.4h

        cmlt            v16.4h, v16.4h, #0
        eor             v28.8b, v20.8b, v16.8b
        sub             v28.4h, v28.4h, v16.4h
        str             d28, [x1], #8

        cmtst           v20.4h, v20.4h, v20.4h
        xtn             v20.8b, v20.8h
        and             v20.8b, v20.8b, v0.8b
        addv            b20, v20.8b
        umov            w12, v20.b[0]
        str             w12, [x2], #4

        cmp             w12, #0
        csel            x13, x10, xzr, ne
        orr             x9,  x9,  x13
        lsl             x10, x10, #1
        subs            w11, w11, #1
        b.ne            40b
        mov             x0, x9
        ret

50:     /* B == 2 */
        add             x8, x3, #260                /* qshift + 1 (uint32_t) */
51:
        ldrsh           w12, [x0], #2
        ldrsh           w13, [x0], #2
        ldrh            w16, [x7], #2
        ldr             w17, [x8], #4
        add             w17, w17, #16

        asr             w5,  w12, #31
        eor             w14, w12, w5
        sub             w14, w14, w5
        mul             w14, w14, w16
        lsr             w14, w14, w17
        eor             w12, w14, w5
        sub             w12, w12, w5
        strh            w12, [x1], #2

        asr             w6,  w13, #31
        eor             w15, w13, w6
        sub             w15, w15, w6
        mul             w15, w15, w16
        lsr             w15, w15, w17
        eor             w13, w15, w6
        sub             w13, w13, w6
        strh            w13, [x1], #2

        cmp             w14, #0
        cset            w12, ne
        cmp             w15, #0
        cset            w13, ne
        orr             w12, w12, w13, lsl #1
        str             w12, [x2], #4

        cmp             w12, #0
        csel            x13, x10, xzr, ne
        orr             x9,  x9,  x13
        lsl             x10, x10, #1
        subs            w11, w11, #1
        b.ne            51b
        mov             x0, x9
        ret
endfunc

/*
 * Alpha plane converters (NEON, 32 uint16_t/iter ldp/stp + 16 + 8 + scalar tail)
 */
function ff_prores_get_alpha_data_8_neon, export=1
        cmp             w2, #32
        b.lt            1f
0:
        ldp             q0, q1, [x1]
        ldp             q2, q3, [x1, #32]
        add             x1, x1, #64
        ushr            v0.8h, v0.8h, #2
        ushr            v1.8h, v1.8h, #2
        ushr            v2.8h, v2.8h, #2
        ushr            v3.8h, v3.8h, #2
        stp             q0, q1, [x0]
        stp             q2, q3, [x0, #32]
        add             x0, x0, #64
        sub             w2, w2, #32
        cmp             w2, #32
        b.ge            0b
1:
        cmp             w2, #16
        b.lt            2f
        ldp             q0, q1, [x1], #32
        ushr            v0.8h, v0.8h, #2
        ushr            v1.8h, v1.8h, #2
        stp             q0, q1, [x0], #32
        sub             w2, w2, #16
2:
        cmp             w2, #8
        b.lt            3f
        ldr             q0, [x1], #16
        ushr            v0.8h, v0.8h, #2
        str             q0, [x0], #16
        sub             w2, w2, #8
3:
        cbz             w2, 5f
4:
        ldrh            w3, [x1], #2
        lsr             w3, w3, #2
        strh            w3, [x0], #2
        subs            w2, w2, #1
        b.ne            4b
5:
        ret
endfunc

function ff_prores_get_alpha_data_16_neon, export=1
        cmp             w2, #32
        b.lt            1f
0:
        ldp             q0, q1, [x1]
        ldp             q2, q3, [x1, #32]
        add             x1, x1, #64
        shl             v4.8h, v0.8h, #6
        shl             v5.8h, v1.8h, #6
        shl             v6.8h, v2.8h, #6
        shl             v7.8h, v3.8h, #6
        ushr            v0.8h, v0.8h, #4
        ushr            v1.8h, v1.8h, #4
        ushr            v2.8h, v2.8h, #4
        ushr            v3.8h, v3.8h, #4
        orr             v0.16b, v0.16b, v4.16b
        orr             v1.16b, v1.16b, v5.16b
        orr             v2.16b, v2.16b, v6.16b
        orr             v3.16b, v3.16b, v7.16b
        stp             q0, q1, [x0]
        stp             q2, q3, [x0, #32]
        add             x0, x0, #64
        sub             w2, w2, #32
        cmp             w2, #32
        b.ge            0b
1:
        cmp             w2, #16
        b.lt            2f
        ldp             q0, q1, [x1], #32
        shl             v4.8h, v0.8h, #6
        shl             v5.8h, v1.8h, #6
        ushr            v0.8h, v0.8h, #4
        ushr            v1.8h, v1.8h, #4
        orr             v0.16b, v0.16b, v4.16b
        orr             v1.16b, v1.16b, v5.16b
        stp             q0, q1, [x0], #32
        sub             w2, w2, #16
2:
        cmp             w2, #8
        b.lt            3f
        ldr             q0, [x1], #16
        shl             v4.8h, v0.8h, #6
        ushr            v0.8h, v0.8h, #4
        orr             v0.16b, v0.16b, v4.16b
        str             q0, [x0], #16
        sub             w2, w2, #8
3:
        cbz             w2, 5f
4:
        ldrh            w3, [x1], #2
        lsl             w4, w3, #6
        orr             w3, w4, w3, lsr #4
        strh            w3, [x0], #2
        subs            w2, w2, #1
        b.ne            4b
5:
        ret
endfunc

function ff_prores_get_alpha_data_aw_neon, export=1
        cmp             w2, #32
        b.lt            1f
0:
        ldp             q0, q1, [x1]
        ldp             q2, q3, [x1, #32]
        add             x1, x1, #64
        shl             v0.8h, v0.8h, #6
        shl             v1.8h, v1.8h, #6
        shl             v2.8h, v2.8h, #6
        shl             v3.8h, v3.8h, #6
        stp             q0, q1, [x0]
        stp             q2, q3, [x0, #32]
        add             x0, x0, #64
        sub             w2, w2, #32
        cmp             w2, #32
        b.ge            0b
1:
        cmp             w2, #16
        b.lt            2f
        ldp             q0, q1, [x1], #32
        shl             v0.8h, v0.8h, #6
        shl             v1.8h, v1.8h, #6
        stp             q0, q1, [x0], #32
        sub             w2, w2, #16
2:
        cmp             w2, #8
        b.lt            3f
        ldr             q0, [x1], #16
        shl             v0.8h, v0.8h, #6
        str             q0, [x0], #16
        sub             w2, w2, #8
3:
        cbz             w2, 5f
4:
        ldrh            w3, [x1], #2
        lsl             w3, w3, #6
        strh            w3, [x0], #2
        subs            w2, w2, #1
        b.ne            4b
5:
        ret
endfunc

/*
 * int ff_prores_alpha_scan_run_neon(const uint16_t *blocks, int idx,
 *                                   int num_coeffs, uint16_t prev)
 */
function ff_prores_alpha_scan_run_neon, export=1
        /* x0=blocks, w1=idx, w2=num_coeffs, w3=prev */
        sxtw            x1, w1
        sxtw            x2, w2
        and             w3, w3, #0xFFFF
        dup             v0.8h, w3
        sub             x4, x2, #16
        add             x5, x0, x1, lsl #1
        cmp             x1, x4
        b.gt            2f
1:
        ld1             {v1.8h, v2.8h}, [x5], #32
        cmeq            v1.8h, v1.8h, v0.8h
        cmeq            v2.8h, v2.8h, v0.8h
        and             v3.16b, v1.16b, v2.16b
        uminv           h4, v3.8h
        fmov            w6, s4
        cbz             w6, 4f
        add             x1, x1, #16
        cmp             x1, x4
        b.le            1b
2:
        cmp             x1, x2
        b.ge            3f
        add             x5, x0, x1, lsl #1
21:
        ldrh            w6, [x5], #2
        cmp             w6, w3
        b.ne            3f
        add             x1, x1, #1
        cmp             x1, x2
        b.lt            21b
3:
        mov             w0, w1
        ret

4:
        uzp1            v1.16b, v1.16b, v2.16b
        mvn             v1.16b, v1.16b
        shrn            v1.8b,  v1.8h, #4
        fmov            x6, d1
        rbit            x6, x6
        clz             x6, x6
        add             w0, w1, w6, lsr #2
        ret
endfunc
