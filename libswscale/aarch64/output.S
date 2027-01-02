/*
 * Copyright (c) 2016 Clément Bœsch <clement stupeflix.com>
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

function ff_yuv2planeX_10_neon, export=1
// x0 = filter (int16_t*)
// w1 = filterSize
// x2 = src (int16_t**)
// x3 = dest (uint16_t*)
// w4 = dstW
// w5 = big_endian
// w6 = output_bits

        cmp             w4, #0
        b.le            12f

        mov             w8, #27
        sub             w8, w8, w6                      // shift = 11 + 16 - output_bits

        sub             w9, w8, #1
        mov             w10, #1
        lsl             w9, w10, w9                     // val = 1 << (shift - 1)
        dup             v28.4s, w9

        neg             w16, w8
        dup             v29.4s, w16                     // (-shift) vector for right shift

        mov             w10, #1
        lsl             w10, w10, w6
        sub             w10, w10, #1                    // (1U << output_bits) - 1
        dup             v30.8h, w10

        mov             x7, #0                          // i = 0

        cmp             w4, #32                         // Process 32 pixels/iter (8 independent accumulators)
        b.lt            3f
1:
        mov             v16.16b, v28.16b
        mov             v17.16b, v28.16b
        mov             v18.16b, v28.16b
        mov             v19.16b, v28.16b
        mov             v20.16b, v28.16b
        mov             v21.16b, v28.16b
        mov             v22.16b, v28.16b
        mov             v23.16b, v28.16b

        mov             w11, w1                         // tmpfilterSize = filterSize
        mov             x12, x2                         // srcp = src
        mov             x13, x0                         // filterp = filter
        cmp             w11, #2
        b.lt            21f
2:
        ldp             x14, x15, [x12], #16            // src[j], src[j+1]
        ldr             s7, [x13], #4                   // filter[j], filter[j+1]
        add             x14, x14, x7, lsl #1
        add             x15, x15, x7, lsl #1
        ldp             q0, q1, [x14]                   // row j: px 0..15
        ldp             q2, q3, [x14, #32]              // row j: px 16..31
        smlal           v16.4s, v0.4h, v7.h[0]
        smlal2          v17.4s, v0.8h, v7.h[0]
        smlal           v18.4s, v1.4h, v7.h[0]
        smlal2          v19.4s, v1.8h, v7.h[0]
        ldp             q4, q5, [x15]                   // row j+1: px 0..15
        ldp             q6, q24, [x15, #32]             // row j+1: px 16..31
        smlal           v20.4s, v2.4h, v7.h[0]
        smlal2          v21.4s, v2.8h, v7.h[0]
        smlal           v22.4s, v3.4h, v7.h[0]
        smlal2          v23.4s, v3.8h, v7.h[0]
        sub             w11, w11, #2
        smlal           v16.4s, v4.4h, v7.h[1]
        smlal2          v17.4s, v4.8h, v7.h[1]
        smlal           v18.4s, v5.4h, v7.h[1]
        smlal2          v19.4s, v5.8h, v7.h[1]
        cmp             w11, #2
        smlal           v20.4s, v6.4h, v7.h[1]
        smlal2          v21.4s, v6.8h, v7.h[1]
        smlal           v22.4s, v24.4h, v7.h[1]
        smlal2          v23.4s, v24.8h, v7.h[1]
        b.ge            2b
21:
        cbz             w11, 22f
        ldr             x14, [x12]
        ldr             h7, [x13]
        add             x14, x14, x7, lsl #1
        ldp             q0, q1, [x14]
        ldp             q2, q3, [x14, #32]
        smlal           v16.4s, v0.4h, v7.h[0]
        smlal2          v17.4s, v0.8h, v7.h[0]
        smlal           v18.4s, v1.4h, v7.h[0]
        smlal2          v19.4s, v1.8h, v7.h[0]
        smlal           v20.4s, v2.4h, v7.h[0]
        smlal2          v21.4s, v2.8h, v7.h[0]
        smlal           v22.4s, v3.4h, v7.h[0]
        smlal2          v23.4s, v3.8h, v7.h[0]
22:
        sshl            v16.4s, v16.4s, v29.4s
        sshl            v17.4s, v17.4s, v29.4s
        sshl            v18.4s, v18.4s, v29.4s
        sshl            v19.4s, v19.4s, v29.4s
        sshl            v20.4s, v20.4s, v29.4s
        sshl            v21.4s, v21.4s, v29.4s
        sshl            v22.4s, v22.4s, v29.4s
        sshl            v23.4s, v23.4s, v29.4s

        sqxtun          v0.4h,  v16.4s
        sqxtun2         v0.8h,  v17.4s
        sqxtun          v1.4h,  v18.4s
        sqxtun2         v1.8h,  v19.4s
        sqxtun          v2.4h,  v20.4s
        sqxtun2         v2.8h,  v21.4s
        sqxtun          v3.4h,  v22.4s
        sqxtun2         v3.8h,  v23.4s

        umin            v0.8h,  v0.8h,  v30.8h
        umin            v1.8h,  v1.8h,  v30.8h
        umin            v2.8h,  v2.8h,  v30.8h
        umin            v3.8h,  v3.8h,  v30.8h

        cbz             w5, 23f
        rev16           v0.16b, v0.16b
        rev16           v1.16b, v1.16b
        rev16           v2.16b, v2.16b
        rev16           v3.16b, v3.16b
23:
        stp             q0, q1, [x3], #32
        stp             q2, q3, [x3], #32
        sub             w4, w4, #32
        add             x7, x7, #32
        cmp             w4, #32
        b.ge            1b

3:
        cmp             w4, #16                         // 16-pixel tail
        b.lt            5f

        mov             v16.16b, v28.16b
        mov             v17.16b, v28.16b
        mov             v18.16b, v28.16b
        mov             v19.16b, v28.16b

        mov             w11, w1
        mov             x12, x2
        mov             x13, x0
        cmp             w11, #2
        b.lt            31f
30:
        ldp             x14, x15, [x12], #16
        ldr             s7, [x13], #4
        add             x14, x14, x7, lsl #1
        add             x15, x15, x7, lsl #1
        ldp             q0, q1, [x14]
        ldp             q2, q3, [x15]
        sub             w11, w11, #2
        smlal           v16.4s, v0.4h, v7.h[0]
        smlal2          v17.4s, v0.8h, v7.h[0]
        smlal           v18.4s, v1.4h, v7.h[0]
        smlal2          v19.4s, v1.8h, v7.h[0]
        cmp             w11, #2
        smlal           v16.4s, v2.4h, v7.h[1]
        smlal2          v17.4s, v2.8h, v7.h[1]
        smlal           v18.4s, v3.4h, v7.h[1]
        smlal2          v19.4s, v3.8h, v7.h[1]
        b.ge            30b
31:
        cbz             w11, 32f
        ldr             x14, [x12]
        ldr             h7, [x13]
        add             x14, x14, x7, lsl #1
        ldp             q0, q1, [x14]
        smlal           v16.4s, v0.4h, v7.h[0]
        smlal2          v17.4s, v0.8h, v7.h[0]
        smlal           v18.4s, v1.4h, v7.h[0]
        smlal2          v19.4s, v1.8h, v7.h[0]
32:
        sshl            v16.4s, v16.4s, v29.4s
        sshl            v17.4s, v17.4s, v29.4s
        sshl            v18.4s, v18.4s, v29.4s
        sshl            v19.4s, v19.4s, v29.4s
        sqxtun          v0.4h,  v16.4s
        sqxtun2         v0.8h,  v17.4s
        sqxtun          v1.4h,  v18.4s
        sqxtun2         v1.8h,  v19.4s
        umin            v0.8h,  v0.8h,  v30.8h
        umin            v1.8h,  v1.8h,  v30.8h
        cbz             w5, 33f
        rev16           v0.16b, v0.16b
        rev16           v1.16b, v1.16b
33:
        stp             q0, q1, [x3], #32
        sub             w4, w4, #16
        add             x7, x7, #16

5:
        cmp             w4, #8                          // 8-pixel tail
        b.lt            8f

        mov             v16.16b, v28.16b
        mov             v17.16b, v28.16b

        mov             w11, w1
        mov             x12, x2
        mov             x13, x0
        cmp             w11, #2
        b.lt            61f
6:
        ldp             x14, x15, [x12], #16
        ldr             s7, [x13], #4
        add             x14, x14, x7, lsl #1
        add             x15, x15, x7, lsl #1
        ldr             q0, [x14]
        ldr             q1, [x15]
        sub             w11, w11, #2
        smlal           v16.4s, v0.4h, v7.h[0]
        smlal2          v17.4s, v0.8h, v7.h[0]
        cmp             w11, #2
        smlal           v16.4s, v1.4h, v7.h[1]
        smlal2          v17.4s, v1.8h, v7.h[1]
        b.ge            6b
61:
        cbz             w11, 62f
        ldr             x14, [x12]
        ldr             h7, [x13]
        add             x14, x14, x7, lsl #1
        ldr             q0, [x14]
        smlal           v16.4s, v0.4h, v7.h[0]
        smlal2          v17.4s, v0.8h, v7.h[0]
62:
        sshl            v16.4s, v16.4s, v29.4s
        sshl            v17.4s, v17.4s, v29.4s
        sqxtun          v0.4h,  v16.4s
        sqxtun2         v0.8h,  v17.4s
        umin            v0.8h,  v0.8h,  v30.8h
        cbz             w5, 7f
        rev16           v0.16b, v0.16b
7:
        str             q0, [x3], #16
        sub             w4, w4, #8
        add             x7, x7, #8

8:
        cbz             w4, 12f                         // Scalar loop for remaining pixels
9:
        mov             w11, w1
        mov             x12, x2
        mov             x13, x0
        mov             w17, w9
10:
        ldr             x14, [x12], #8
        ldrsh           w15, [x13], #2
        add             x14, x14, x7, lsl #1
        ldrsh           w16, [x14]
        madd            w17, w16, w15, w17
        subs            w11, w11, #1
        b.gt            10b

        asr             w17, w17, w8
        cmp             w17, #0
        csel            w17, w17, wzr, ge
        cmp             w17, w10
        csel            w17, w10, w17, gt
        cbz             w5, 11f
        rev16           w17, w17
11:
        strh            w17, [x3], #2
        subs            w4, w4, #1
        add             x7, x7, #1
        b.gt            9b
12:
        ret
endfunc

function ff_yuv2planeX_8_neon, export=1
// x0 - const int16_t *filter,
// x1 - int filterSize,
// x2 - const int16_t **src,
// x3 - uint8_t *dest,
// w4 - int dstW,
// x5 - const uint8_t *dither,
// w6 - int offset

        ld1             {v0.8b}, [x5]                   // load 8x8-bit dither
        and             w6, w6, #7
        cbz             w6, 1f                          // check if offsetting present
        ext             v0.8b, v0.8b, v0.8b, #3         // honor offsetting which can be 0 or 3 only
1:      uxtl            v0.8h, v0.8b                    // extend dither to 16-bit
        ushll           v1.4s, v0.4h, #12               // extend dither to 32-bit with left shift by 12 (part 1)
        ushll2          v2.4s, v0.8h, #12               // extend dither to 32-bit with left shift by 12 (part 2)
        cmp             w1, #8                          // if filterSize == 8, branch to specialized version
        b.eq            6f
        cmp             w1, #4                          // if filterSize == 4, branch to specialized version
        b.eq            8f
        cmp             w1, #2                          // if filterSize == 2, branch to specialized version
        b.eq            10f

// The filter size does not match of the of specialized implementations. It is either even or odd. If it is even
// then use the first section below.
        mov             x7, #0                          // i = 0
        tbnz            w1, #0, 4f                      // if filterSize % 2 != 0 branch to specialized version
// fs % 2 == 0
2:      mov             v3.16b, v1.16b                  // initialize accumulator part 1 with dithering value
        mov             v4.16b, v2.16b                  // initialize accumulator part 2 with dithering value
        mov             w8, w1                          // tmpfilterSize = filterSize
        mov             x9, x2                          // srcp    = src
        mov             x10, x0                         // filterp = filter
3:      ldp             x11, x12, [x9], #16             // get 2 pointers: src[j] and src[j+1]
        ldr             s7, [x10], #4                   // read 2x16-bit coeff X and Y at filter[j] and filter[j+1]
        add             x11, x11, x7, lsl #1            // &src[j  ][i]
        add             x12, x12, x7, lsl #1            // &src[j+1][i]
        ld1             {v5.8h}, [x11]                  // read 8x16-bit @ src[j  ][i + {0..7}]: A,B,C,D,E,F,G,H
        ld1             {v6.8h}, [x12]                  // read 8x16-bit @ src[j+1][i + {0..7}]: I,J,K,L,M,N,O,P
        smlal           v3.4s, v5.4h, v7.h[0]           // val0 += {A,B,C,D} * X
        smlal2          v4.4s, v5.8h, v7.h[0]           // val1 += {E,F,G,H} * X
        smlal           v3.4s, v6.4h, v7.h[1]           // val0 += {I,J,K,L} * Y
        smlal2          v4.4s, v6.8h, v7.h[1]           // val1 += {M,N,O,P} * Y
        subs            w8, w8, #2                      // tmpfilterSize -= 2
        b.gt            3b                              // loop until filterSize consumed

        sqshrun         v3.4h, v3.4s, #16               // clip16(val0>>16)
        sqshrun2        v3.8h, v4.4s, #16               // clip16(val1>>16)
        uqshrn          v3.8b, v3.8h, #3                // clip8(val>>19)
        st1             {v3.8b}, [x3], #8               // write to destination
        subs            w4, w4, #8                      // dstW -= 8
        add             x7, x7, #8                      // i += 8
        b.gt            2b                              // loop until width consumed
        ret

// If filter size is odd (most likely == 1), then use this section.
// fs % 2 != 0
4:      mov             v3.16b, v1.16b                  // initialize accumulator part 1 with dithering value
        mov             v4.16b, v2.16b                  // initialize accumulator part 2 with dithering value
        mov             w8, w1                          // tmpfilterSize = filterSize
        mov             x9, x2                          // srcp    = src
        mov             x10, x0                         // filterp = filter
5:      ldr             x11, [x9], #8                   // get 1 pointer: src[j]
        ldr             h6, [x10], #2                   // read 1 16 bit coeff X at filter[j]
        add             x11, x11, x7, lsl #1            // &src[j  ][i]
        ld1             {v5.8h}, [x11]                  // read 8x16-bit @ src[j  ][i + {0..7}]: A,B,C,D,E,F,G,H
        smlal           v3.4s, v5.4h, v6.h[0]           // val0 += {A,B,C,D} * X
        smlal2          v4.4s, v5.8h, v6.h[0]           // val1 += {E,F,G,H} * X
        subs            w8, w8, #1                      // tmpfilterSize -= 2
        b.gt            5b                              // loop until filterSize consumed

        sqshrun         v3.4h, v3.4s, #16               // clip16(val0>>16)
        sqshrun2        v3.8h, v4.4s, #16               // clip16(val1>>16)
        uqshrn          v3.8b, v3.8h, #3                // clip8(val>>19)
        st1             {v3.8b}, [x3], #8               // write to destination
        subs            w4, w4, #8                      // dstW -= 8
        add             x7, x7, #8                      // i += 8
        b.gt            4b                              // loop until width consumed
        ret

6:      // fs=8
        ldp             x5, x6, [x2]                    // load 2 pointers: src[j  ] and src[j+1]
        ldp             x7, x9, [x2, #16]               // load 2 pointers: src[j+2] and src[j+3]
        ldp             x10, x11, [x2, #32]             // load 2 pointers: src[j+4] and src[j+5]
        ldp             x12, x13, [x2, #48]             // load 2 pointers: src[j+6] and src[j+7]

        // load 8x16-bit values for filter[j], where j=0..7
        ld1             {v6.8h}, [x0]
7:
        mov             v3.16b, v1.16b                  // initialize accumulator part 1 with dithering value
        mov             v4.16b, v2.16b                  // initialize accumulator part 2 with dithering value

        ld1             {v24.8h}, [x5], #16             // load 8x16-bit values for src[j + 0][i + {0..7}]
        ld1             {v25.8h}, [x6], #16             // load 8x16-bit values for src[j + 1][i + {0..7}]
        ld1             {v26.8h}, [x7], #16             // load 8x16-bit values for src[j + 2][i + {0..7}]
        ld1             {v27.8h}, [x9], #16             // load 8x16-bit values for src[j + 3][i + {0..7}]
        ld1             {v28.8h}, [x10], #16            // load 8x16-bit values for src[j + 4][i + {0..7}]
        ld1             {v29.8h}, [x11], #16            // load 8x16-bit values for src[j + 5][i + {0..7}]
        ld1             {v30.8h}, [x12], #16            // load 8x16-bit values for src[j + 6][i + {0..7}]
        ld1             {v31.8h}, [x13], #16            // load 8x16-bit values for src[j + 7][i + {0..7}]

        smlal           v3.4s, v24.4h, v6.h[0]          // val0 += src[0][i + {0..3}] * filter[0]
        smlal2          v4.4s, v24.8h, v6.h[0]          // val1 += src[0][i + {4..7}] * filter[0]
        smlal           v3.4s, v25.4h, v6.h[1]          // val0 += src[1][i + {0..3}] * filter[1]
        smlal2          v4.4s, v25.8h, v6.h[1]          // val1 += src[1][i + {4..7}] * filter[1]
        smlal           v3.4s, v26.4h, v6.h[2]          // val0 += src[2][i + {0..3}] * filter[2]
        smlal2          v4.4s, v26.8h, v6.h[2]          // val1 += src[2][i + {4..7}] * filter[2]
        smlal           v3.4s, v27.4h, v6.h[3]          // val0 += src[3][i + {0..3}] * filter[3]
        smlal2          v4.4s, v27.8h, v6.h[3]          // val1 += src[3][i + {4..7}] * filter[3]
        smlal           v3.4s, v28.4h, v6.h[4]          // val0 += src[4][i + {0..3}] * filter[4]
        smlal2          v4.4s, v28.8h, v6.h[4]          // val1 += src[4][i + {4..7}] * filter[4]
        smlal           v3.4s, v29.4h, v6.h[5]          // val0 += src[5][i + {0..3}] * filter[5]
        smlal2          v4.4s, v29.8h, v6.h[5]          // val1 += src[5][i + {4..7}] * filter[5]
        smlal           v3.4s, v30.4h, v6.h[6]          // val0 += src[6][i + {0..3}] * filter[6]
        smlal2          v4.4s, v30.8h, v6.h[6]          // val1 += src[6][i + {4..7}] * filter[6]
        smlal           v3.4s, v31.4h, v6.h[7]          // val0 += src[7][i + {0..3}] * filter[7]
        smlal2          v4.4s, v31.8h, v6.h[7]          // val1 += src[7][i + {4..7}] * filter[7]

        sqshrun         v3.4h, v3.4s, #16               // clip16(val0>>16)
        sqshrun2        v3.8h, v4.4s, #16               // clip16(val1>>16)
        uqshrn          v3.8b, v3.8h, #3                // clip8(val>>19)
        subs            w4, w4, #8                      // dstW -= 8
        st1             {v3.8b}, [x3], #8               // write to destination
        b.gt            7b                              // loop until width consumed
        ret

8:      // fs=4
        ldp             x5, x6, [x2]                    // load 2 pointers: src[j  ] and src[j+1]
        ldp             x7, x9, [x2, #16]               // load 2 pointers: src[j+2] and src[j+3]

        // load 4x16-bit values for filter[j], where j=0..3 and replicated across lanes
        ld1             {v6.4h}, [x0]
9:
        mov             v3.16b, v1.16b                  // initialize accumulator part 1 with dithering value
        mov             v4.16b, v2.16b                  // initialize accumulator part 2 with dithering value

        ld1             {v24.8h}, [x5], #16             // load 8x16-bit values for src[j + 0][i + {0..7}]
        ld1             {v25.8h}, [x6], #16             // load 8x16-bit values for src[j + 1][i + {0..7}]
        ld1             {v26.8h}, [x7], #16             // load 8x16-bit values for src[j + 2][i + {0..7}]
        ld1             {v27.8h}, [x9], #16             // load 8x16-bit values for src[j + 3][i + {0..7}]

        smlal           v3.4s, v24.4h, v6.h[0]          // val0 += src[0][i + {0..3}] * filter[0]
        smlal2          v4.4s, v24.8h, v6.h[0]          // val1 += src[0][i + {4..7}] * filter[0]
        smlal           v3.4s, v25.4h, v6.h[1]          // val0 += src[1][i + {0..3}] * filter[1]
        smlal2          v4.4s, v25.8h, v6.h[1]          // val1 += src[1][i + {4..7}] * filter[1]
        smlal           v3.4s, v26.4h, v6.h[2]          // val0 += src[2][i + {0..3}] * filter[2]
        smlal2          v4.4s, v26.8h, v6.h[2]          // val1 += src[2][i + {4..7}] * filter[2]
        smlal           v3.4s, v27.4h, v6.h[3]          // val0 += src[3][i + {0..3}] * filter[3]
        smlal2          v4.4s, v27.8h, v6.h[3]          // val1 += src[3][i + {4..7}] * filter[3]

        sqshrun         v3.4h, v3.4s, #16               // clip16(val0>>16)
        sqshrun2        v3.8h, v4.4s, #16               // clip16(val1>>16)
        uqshrn          v3.8b, v3.8h, #3                // clip8(val>>19)
        st1             {v3.8b}, [x3], #8               // write to destination
        subs            w4, w4, #8                      // dstW -= 8
        b.gt            9b                              // loop until width consumed
        ret

10:     // fs=2
        ldp             x5, x6, [x2]                    // load 2 pointers: src[j  ] and src[j+1]

        // load 2x16-bit values for filter[j], where j=0..1 and replicated across lanes
        ldr             s6, [x0]
11:
        mov             v3.16b, v1.16b                  // initialize accumulator part 1 with dithering value
        mov             v4.16b, v2.16b                  // initialize accumulator part 2 with dithering value

        ld1             {v24.8h}, [x5], #16             // load 8x16-bit values for src[j + 0][i + {0..7}]
        ld1             {v25.8h}, [x6], #16             // load 8x16-bit values for src[j + 1][i + {0..7}]

        smlal           v3.4s, v24.4h, v6.h[0]          // val0 += src[0][i + {0..3}] * filter[0]
        smlal2          v4.4s, v24.8h, v6.h[0]          // val1 += src[0][i + {4..7}] * filter[0]
        smlal           v3.4s, v25.4h, v6.h[1]          // val0 += src[1][i + {0..3}] * filter[1]
        smlal2          v4.4s, v25.8h, v6.h[1]          // val1 += src[1][i + {4..7}] * filter[1]

        sqshrun         v3.4h, v3.4s, #16               // clip16(val0>>16)
        sqshrun2        v3.8h, v4.4s, #16               // clip16(val1>>16)
        uqshrn          v3.8b, v3.8h, #3                // clip8(val>>19)
        st1             {v3.8b}, [x3], #8               // write to destination
        subs            w4, w4, #8                      // dstW -= 8
        b.gt            11b                             // loop until width consumed
        ret
endfunc

function ff_yuv2plane1_8_neon, export=1
// x0 - const int16_t *src,
// x1 - uint8_t *dest,
// w2 - int dstW,
// x3 - const uint8_t *dither,
// w4 - int offset
        ld1             {v0.8b}, [x3]                   // load 8x8-bit dither
        and             w4, w4, #7
        cbz             w4, 1f                          // check if offsetting present
        ext             v0.8b, v0.8b, v0.8b, #3         // honor offsetting which can be 0 or 3 only
1:
        uxtl            v0.8h, v0.8b                    // extend dither to 32-bit
2:
        ld1             {v3.8h}, [x0], #16              // read 8x16-bit @ src[j  ][i + {0..7}]: A,B,C,D,E,F,G,H
        subs            w2, w2, #8                      // dstW -= 8
        shadd           v1.8h, v0.8h, v3.8h             // v1 = (v0 + v3) >> 1
        sqshrun         v2.8b, v1.8h, #6                // clip_uint8(v1 >> 6)

        st1             {v2.8b}, [x1], #8               // write to destination
        b.gt            2b                              // loop until width consumed
        ret
endfunc

function ff_yuv2nv12cX_neon_asm, export=1
// w0 - isSwapped
// x1 - uint8_t *chrDither
// x2 - int16_t *chrFilter
// x3 - int chrFilterSize
// x4 - int16_t **chrUSrc
// x5 - int16_t **chrVSrc
// x6 - uint8_t *dest
// x7 - int chrDstW

        stp             x19, x20, [sp, #-32]!
        stp             x21, x22, [sp, #16]

        ld1             {v0.8b}, [x1]                   // chrDither[0..7]
        ext             v1.8b, v0.8b, v0.8b, #3         // Rotate for V: (i+3)&7

        uxtl            v0.8h, v0.8b
        uxtl            v1.8h, v1.8b

        ushll           v2.4s, v0.4h, #12               // U dither low
        ushll2          v3.4s, v0.8h, #12               // U dither high
        ushll           v4.4s, v1.4h, #12               // V dither low
        ushll2          v5.4s, v1.8h, #12               // V dither high

        mov             x8, #0                          // i = 0
1:
        cmp             w7, #16
        blt             5f

        mov             v16.16b, v2.16b                 // U acc low
        mov             v17.16b, v3.16b                 // U acc high
        mov             v18.16b, v4.16b                 // V acc low
        mov             v19.16b, v5.16b                 // V acc high

        mov             v20.16b, v2.16b
        mov             v21.16b, v3.16b
        mov             v22.16b, v4.16b
        mov             v23.16b, v5.16b

        mov             w9, w3                          // chrFilterSize counter
        mov             x10, x2                         // chrFilter pointer
        mov             x11, x4                         // chrUSrc base
        mov             x12, x5                         // chrVSrc base

2:
        ldr             h6, [x10], #2                   // Load filter coefficient

        ldr             x13, [x11], #8                  // chrUSrc[j]
        ldr             x14, [x12], #8                  // chrVSrc[j]
        add             x13, x13, x8, lsl #1            // &chrUSrc[j][i]
        add             x14, x14, x8, lsl #1            // &chrVSrc[j][i]
        add             x15, x13, #16
        add             x16, x14, #16

        ld1             {v24.8h}, [x13]                 // U samples 0-7
        ld1             {v25.8h}, [x14]                 // V samples 0-7

        ld1             {v26.8h}, [x15]                 // U samples 8-15
        ld1             {v27.8h}, [x16]                 // V samples 8-15
        subs            w9, w9, #1

        smlal           v16.4s, v24.4h, v6.h[0]
        smlal2          v17.4s, v24.8h, v6.h[0]
        smlal           v18.4s, v25.4h, v6.h[0]
        smlal2          v19.4s, v25.8h, v6.h[0]

        smlal           v20.4s, v26.4h, v6.h[0]
        smlal2          v21.4s, v26.8h, v6.h[0]
        smlal           v22.4s, v27.4h, v6.h[0]
        smlal2          v23.4s, v27.8h, v6.h[0]

        b.gt            2b

        sqshrun         v24.4h, v16.4s, #16             // Process and store first 8 pixels
        sqshrun2        v24.8h, v17.4s, #16
        sqshrun         v25.4h, v18.4s, #16
        sqshrun2        v25.8h, v19.4s, #16

        sqshrun         v26.4h, v20.4s, #16             // Process and store next 8 pixels
        sqshrun2        v26.8h, v21.4s, #16
        sqshrun         v27.4h, v22.4s, #16
        sqshrun2        v27.8h, v23.4s, #16

        cbz             w0, 3f

        uqshrn          v28.8b, v24.8h, #3              // Storing U
        uqshrn2         v28.16b, v26.8h, #3
        uqshrn          v29.8b, v25.8h, #3              // Storing V
        uqshrn2         v29.16b, v27.8h, #3

        st2             {v28.16b, v29.16b}, [x6], #32
        b               4f
3:
        uqshrn          v28.8b, v25.8h, #3              // Storing V
        uqshrn2         v28.16b, v27.8h, #3
        uqshrn          v29.8b, v24.8h, #3              // Storing U
        uqshrn2         v29.16b, v26.8h, #3

        st2             {v28.16b, v29.16b}, [x6], #32
4:
        subs            w7, w7, #16
        add             x8, x8, #16
        b.gt            1b

5:
        cmp             w7, #8
        blt             10f
6:
        mov             v16.16b, v2.16b                 // U acc low
        mov             v17.16b, v3.16b                 // U acc high
        mov             v18.16b, v4.16b                 // V acc low
        mov             v19.16b, v5.16b                 // V acc high

        mov             w9, w3                          // chrFilterSize counter
        mov             x10, x2                         // chrFilter pointer
        mov             x11, x4                         // chrUSrc base
        mov             x12, x5                         // chrVSrc base

7:
        ldr             h6, [x10], #2                   // Load filter coefficient

        ldr             x13, [x11], #8                  // chrUSrc[j]
        ldr             x14, [x12], #8                  // chrVSrc[j]
        add             x13, x13, x8, lsl #1            // &chrUSrc[j][i]
        add             x14, x14, x8, lsl #1            // &chrVSrc[j][i]

        ld1             {v20.8h}, [x13]                 // U samples
        ld1             {v21.8h}, [x14]                 // V samples
        subs            w9, w9, #1

        smlal           v16.4s, v20.4h, v6.h[0]
        smlal2          v17.4s, v20.8h, v6.h[0]
        smlal           v18.4s, v21.4h, v6.h[0]
        smlal2          v19.4s, v21.8h, v6.h[0]

        b.gt            7b

        sqshrun         v26.4h, v16.4s, #16             // Final processing and store
        sqshrun2        v26.8h, v17.4s, #16
        sqshrun         v27.4h, v18.4s, #16
        sqshrun2        v27.8h, v19.4s, #16

        cbz             w0, 8f
        uqshrn          v28.8b, v26.8h, #3              // Storing U
        uqshrn          v29.8b, v27.8h, #3              // Storing V
        st2             {v28.8b, v29.8b}, [x6], #16
        b               9f
8:
        uqshrn          v28.8b, v27.8h, #3              // Storing V
        uqshrn          v29.8b, v26.8h, #3              // Storing U
        st2             {v28.8b, v29.8b}, [x6], #16
9:
        subs            w7, w7, #8
        add             x8, x8, #8

10:
        cbz             w7, 15f                         // Scalar loop

11:
        and             x15, x8, #7
        ldrb            w9, [x1, x15]
        sxtw            x9, w9
        lsl             x9, x9, #12                     // u = chrDither[i & 7] << 12;

        add             x15, x8, #3
        and             x15, x15, #7
        ldrb            w10, [x1, x15]
        sxtw            x10, w10
        lsl             x10, x10, #12                   // v = chrDither[(i + 3) & 7] << 12;

        mov             w11, w3                         // chrFilterSize counter
        mov             x12, x2                         // chrFilter pointer
        mov             x13, x4                         // chrUSrc base
        mov             x14, x5                         // chrVSrc base

12:
        ldrsh           x16, [x12], #2

        ldr             x17, [x13], #8                  // chrUSrc[j]
        ldr             x19, [x14], #8                  // chrVSrc[j]
        add             x17, x17, x8, lsl #1            // &chrUSrc[j][i]
        add             x19, x19, x8, lsl #1            // &chrVSrc[j][i]

        ldrsh           x20, [x17]
        ldrsh           x21, [x19]

        madd            x9, x16, x20, x9
        madd            x10, x16, x21, x10

        subs            w11, w11, #1
        b.gt            12b

        asr             x9, x9, #19                     // Process and store U and V
        asr             x10, x10, #19

        cmp             x9, #0
        csel            x9, x9, xzr, ge
        cmp             x10, #0
        csel            x10, x10, xzr, ge

        mov             x22, #1
        lsl             x22, x22, #8
        sub             x22, x22, #1

        cmp             x9, x22
        csel            x9, x22, x9, gt
        cmp             x10, x22
        csel            x10, x22, x10, gt

        cbz             w0, 13f
        strb            w9, [x6], #1                    // Storing U
        strb            w10, [x6], #1                   // Storing V
        b               14f
13:
        strb            w10, [x6], #1                   // Storing V
        strb            w9, [x6], #1                    // Storing U

14:
        subs            w7, w7, #1
        add             x8, x8, #1
        b.gt            11b
15:
        ldp             x21, x22, [sp, #16]
        ldp             x19, x20, [sp], #32
        ret
endfunc

//-----------------------------------------------------------------------------
// AArch64 NEON yuv2plane1 for 9/10/12/14-bit (LE & BE), 16-bit (LE & BE),
// yuv2planeX for 16-bit (LE & BE), and yuv2nv12cX for 16-bit (LE & BE).
// Bit-exact against libswscale/output.c C templates for all widths & flags.
//-----------------------------------------------------------------------------

// void ff_yuv2plane1_10_neon(const int16_t *src, uint16_t *dest, int dstW,
//                            int big_endian, int output_bits)
function ff_yuv2plane1_10_neon, export=1
        cmp             w2, #0
        b.le            99f

        mov             w5, #15
        sub             w5, w5, w4                      // shift = 15 - output_bits
        neg             w6, w5
        dup             v16.8h, w6                      // (-shift) for srshl
        movi            v17.8h, #0                      // lower bound = 0
        mov             w7, #1
        lsl             w7, w7, w4
        sub             w7, w7, #1                      // upper bound = (1 << output_bits) - 1
        dup             v18.8h, w7
        cbnz            w3, 50f                         // big_endian != 0 -> BE path

        cmp             w2, #640                        // >= 1280B row: 128B streaming stnp avoids write-allocate
        b.lt            10f
100:
        ldp             q0, q1, [x0]
        ldp             q2, q3, [x0, #32]
        ldp             q4, q5, [x0, #64]
        ldp             q6, q7, [x0, #96]
        add             x0, x0, #128
        srshl           v0.8h, v0.8h, v16.8h
        srshl           v1.8h, v1.8h, v16.8h
        srshl           v2.8h, v2.8h, v16.8h
        srshl           v3.8h, v3.8h, v16.8h
        srshl           v4.8h, v4.8h, v16.8h
        srshl           v5.8h, v5.8h, v16.8h
        srshl           v6.8h, v6.8h, v16.8h
        srshl           v7.8h, v7.8h, v16.8h
        smax            v0.8h, v0.8h, v17.8h
        smax            v1.8h, v1.8h, v17.8h
        smax            v2.8h, v2.8h, v17.8h
        smax            v3.8h, v3.8h, v17.8h
        smax            v4.8h, v4.8h, v17.8h
        smax            v5.8h, v5.8h, v17.8h
        smax            v6.8h, v6.8h, v17.8h
        smax            v7.8h, v7.8h, v17.8h
        smin            v0.8h, v0.8h, v18.8h
        smin            v1.8h, v1.8h, v18.8h
        smin            v2.8h, v2.8h, v18.8h
        smin            v3.8h, v3.8h, v18.8h
        smin            v4.8h, v4.8h, v18.8h
        smin            v5.8h, v5.8h, v18.8h
        smin            v6.8h, v6.8h, v18.8h
        smin            v7.8h, v7.8h, v18.8h
        sub             w2, w2, #64
        stnp            q0, q1, [x1]
        stnp            q2, q3, [x1, #32]
        stnp            q4, q5, [x1, #64]
        stnp            q6, q7, [x1, #96]
        add             x1, x1, #128
        cmp             w2, #64
        b.ge            100b
10:
        cmp             w2, #32
        b.lt            2f
1:
        ldp             q0, q1, [x0]
        ldp             q2, q3, [x0, #32]
        add             x0, x0, #64
        srshl           v0.8h, v0.8h, v16.8h
        srshl           v1.8h, v1.8h, v16.8h
        srshl           v2.8h, v2.8h, v16.8h
        srshl           v3.8h, v3.8h, v16.8h
        smax            v0.8h, v0.8h, v17.8h
        smax            v1.8h, v1.8h, v17.8h
        smax            v2.8h, v2.8h, v17.8h
        smax            v3.8h, v3.8h, v17.8h
        smin            v0.8h, v0.8h, v18.8h
        smin            v1.8h, v1.8h, v18.8h
        smin            v2.8h, v2.8h, v18.8h
        smin            v3.8h, v3.8h, v18.8h
        sub             w2, w2, #32
        stp             q0, q1, [x1]
        stp             q2, q3, [x1, #32]
        add             x1, x1, #64
        cmp             w2, #32
        b.ge            1b
2:
        cmp             w2, #16
        b.lt            3f
        ldp             q0, q1, [x0], #32
        srshl           v0.8h, v0.8h, v16.8h
        srshl           v1.8h, v1.8h, v16.8h
        smax            v0.8h, v0.8h, v17.8h
        smax            v1.8h, v1.8h, v17.8h
        smin            v0.8h, v0.8h, v18.8h
        smin            v1.8h, v1.8h, v18.8h
        stp             q0, q1, [x1], #32
        sub             w2, w2, #16
3:
        cmp             w2, #8
        b.lt            4f
        ldr             q0, [x0], #16
        srshl           v0.8h, v0.8h, v16.8h
        smax            v0.8h, v0.8h, v17.8h
        smin            v0.8h, v0.8h, v18.8h
        str             q0, [x1], #16
        sub             w2, w2, #8
4:
        cbz             w2, 99f
        sub             w9, w5, #1
        mov             w8, #1
        lsl             w8, w8, w9                      // 1 << (shift - 1)
40:
        ldrsh           w9, [x0], #2
        add             w9, w9, w8
        asr             w9, w9, w5
        cmp             w9, #0
        csel            w9, w9, wzr, ge
        cmp             w9, w7
        csel            w9, w7, w9, gt
        strh            w9, [x1], #2
        subs            w2, w2, #1
        b.gt            40b
        ret

50:                                                     // Big-endian path
        cmp             w2, #640
        b.lt            500f
510:
        ldp             q0, q1, [x0]
        ldp             q2, q3, [x0, #32]
        ldp             q4, q5, [x0, #64]
        ldp             q6, q7, [x0, #96]
        add             x0, x0, #128
        srshl           v0.8h, v0.8h, v16.8h
        srshl           v1.8h, v1.8h, v16.8h
        srshl           v2.8h, v2.8h, v16.8h
        srshl           v3.8h, v3.8h, v16.8h
        srshl           v4.8h, v4.8h, v16.8h
        srshl           v5.8h, v5.8h, v16.8h
        srshl           v6.8h, v6.8h, v16.8h
        srshl           v7.8h, v7.8h, v16.8h
        smax            v0.8h, v0.8h, v17.8h
        smax            v1.8h, v1.8h, v17.8h
        smax            v2.8h, v2.8h, v17.8h
        smax            v3.8h, v3.8h, v17.8h
        smax            v4.8h, v4.8h, v17.8h
        smax            v5.8h, v5.8h, v17.8h
        smax            v6.8h, v6.8h, v17.8h
        smax            v7.8h, v7.8h, v17.8h
        smin            v0.8h, v0.8h, v18.8h
        smin            v1.8h, v1.8h, v18.8h
        smin            v2.8h, v2.8h, v18.8h
        smin            v3.8h, v3.8h, v18.8h
        smin            v4.8h, v4.8h, v18.8h
        smin            v5.8h, v5.8h, v18.8h
        smin            v6.8h, v6.8h, v18.8h
        smin            v7.8h, v7.8h, v18.8h
        rev16           v0.16b, v0.16b
        rev16           v1.16b, v1.16b
        rev16           v2.16b, v2.16b
        rev16           v3.16b, v3.16b
        rev16           v4.16b, v4.16b
        rev16           v5.16b, v5.16b
        rev16           v6.16b, v6.16b
        rev16           v7.16b, v7.16b
        sub             w2, w2, #64
        stnp            q0, q1, [x1]
        stnp            q2, q3, [x1, #32]
        stnp            q4, q5, [x1, #64]
        stnp            q6, q7, [x1, #96]
        add             x1, x1, #128
        cmp             w2, #64
        b.ge            510b
500:
        cmp             w2, #32
        b.lt            52f
51:
        ldp             q0, q1, [x0], #32
        ldp             q2, q3, [x0], #32
        srshl           v0.8h, v0.8h, v16.8h
        srshl           v1.8h, v1.8h, v16.8h
        srshl           v2.8h, v2.8h, v16.8h
        srshl           v3.8h, v3.8h, v16.8h
        smax            v0.8h, v0.8h, v17.8h
        smax            v1.8h, v1.8h, v17.8h
        smax            v2.8h, v2.8h, v17.8h
        smax            v3.8h, v3.8h, v17.8h
        smin            v0.8h, v0.8h, v18.8h
        smin            v1.8h, v1.8h, v18.8h
        smin            v2.8h, v2.8h, v18.8h
        smin            v3.8h, v3.8h, v18.8h
        rev16           v0.16b, v0.16b
        rev16           v1.16b, v1.16b
        rev16           v2.16b, v2.16b
        rev16           v3.16b, v3.16b
        sub             w2, w2, #32
        stp             q0, q1, [x1], #32
        stp             q2, q3, [x1], #32
        cmp             w2, #32
        b.ge            51b
52:
        cmp             w2, #16
        b.lt            53f
        ldp             q0, q1, [x0], #32
        srshl           v0.8h, v0.8h, v16.8h
        srshl           v1.8h, v1.8h, v16.8h
        smax            v0.8h, v0.8h, v17.8h
        smax            v1.8h, v1.8h, v17.8h
        smin            v0.8h, v0.8h, v18.8h
        smin            v1.8h, v1.8h, v18.8h
        rev16           v0.16b, v0.16b
        rev16           v1.16b, v1.16b
        stp             q0, q1, [x1], #32
        sub             w2, w2, #16
53:
        cmp             w2, #8
        b.lt            54f
        ldr             q0, [x0], #16
        srshl           v0.8h, v0.8h, v16.8h
        smax            v0.8h, v0.8h, v17.8h
        smin            v0.8h, v0.8h, v18.8h
        rev16           v0.16b, v0.16b
        str             q0, [x1], #16
        sub             w2, w2, #8
54:
        cbz             w2, 99f
        sub             w9, w5, #1
        mov             w8, #1
        lsl             w8, w8, w9
55:
        ldrsh           w9, [x0], #2
        add             w9, w9, w8
        asr             w9, w9, w5
        cmp             w9, #0
        csel            w9, w9, wzr, ge
        cmp             w9, w7
        csel            w9, w7, w9, gt
        rev16           w9, w9
        strh            w9, [x1], #2
        subs            w2, w2, #1
        b.gt            55b
99:
        ret
endfunc

// void ff_yuv2plane1_16_neon(const int32_t *src, uint16_t *dest, int dstW,
//                            int big_endian)
function ff_yuv2plane1_16_neon, export=1
        cmp             w2, #0
        b.le            99f
        cbnz            w3, 50f

        cmp             w2, #640                        // >= 1280B row: 128B streaming stnp avoids write-allocate
        b.lt            10f
100:
        ldp             q0, q1, [x0]
        ldp             q2, q3, [x0, #32]
        ldp             q4, q5, [x0, #64]
        ldp             q6, q7, [x0, #96]
        sqrshrun        v0.4h, v0.4s, #3
        sqrshrun2       v0.8h, v1.4s, #3
        sqrshrun        v2.4h, v2.4s, #3
        sqrshrun2       v2.8h, v3.4s, #3
        sqrshrun        v4.4h, v4.4s, #3
        sqrshrun2       v4.8h, v5.4s, #3
        sqrshrun        v6.4h, v6.4s, #3
        sqrshrun2       v6.8h, v7.4s, #3
        stnp            q0, q2, [x1]
        stnp            q4, q6, [x1, #32]
        ldp             q16, q17, [x0, #128]
        ldp             q18, q19, [x0, #160]
        ldp             q20, q21, [x0, #192]
        ldp             q22, q23, [x0, #224]
        add             x0, x0, #256
        sqrshrun        v16.4h, v16.4s, #3
        sqrshrun2       v16.8h, v17.4s, #3
        sqrshrun        v18.4h, v18.4s, #3
        sqrshrun2       v18.8h, v19.4s, #3
        sqrshrun        v20.4h, v20.4s, #3
        sqrshrun2       v20.8h, v21.4s, #3
        sqrshrun        v22.4h, v22.4s, #3
        sqrshrun2       v22.8h, v23.4s, #3
        sub             w2, w2, #64
        stnp            q16, q18, [x1, #64]
        stnp            q20, q22, [x1, #96]
        add             x1, x1, #128
        cmp             w2, #64
        b.ge            100b
10:
        cmp             w2, #16
        b.lt            2f
1:
        ldp             q0, q1, [x0]
        ldp             q2, q3, [x0, #32]
        add             x0, x0, #64
        sqrshrun        v0.4h, v0.4s, #3
        sqrshrun2       v0.8h, v1.4s, #3
        sqrshrun        v2.4h, v2.4s, #3
        sqrshrun2       v2.8h, v3.4s, #3
        sub             w2, w2, #16
        stp             q0, q2, [x1], #32
        cmp             w2, #16
        b.ge            1b
2:
        cmp             w2, #8
        b.lt            3f
        ldp             q0, q1, [x0], #32
        sqrshrun        v0.4h, v0.4s, #3
        sqrshrun2       v0.8h, v1.4s, #3
        str             q0, [x1], #16
        sub             w2, w2, #8
3:
        cmp             w2, #4
        b.lt            4f
        ldr             q0, [x0], #16
        sqrshrun        v0.4h, v0.4s, #3
        str             d0, [x1], #8
        sub             w2, w2, #4
4:
        cbz             w2, 99f
        mov             w5, #65535
40:
        ldr             w4, [x0], #4
        add             w4, w4, #4
        asr             w4, w4, #3
        cmp             w4, #0
        csel            w4, w4, wzr, ge
        cmp             w4, w5
        csel            w4, w5, w4, gt
        strh            w4, [x1], #2
        subs            w2, w2, #1
        b.gt            40b
        ret

50:                                                     // Big-endian path
        cmp             w2, #640
        b.lt            500f
510:
        ldp             q0, q1, [x0]
        ldp             q2, q3, [x0, #32]
        ldp             q4, q5, [x0, #64]
        ldp             q6, q7, [x0, #96]
        sqrshrun        v0.4h, v0.4s, #3
        sqrshrun2       v0.8h, v1.4s, #3
        sqrshrun        v2.4h, v2.4s, #3
        sqrshrun2       v2.8h, v3.4s, #3
        sqrshrun        v4.4h, v4.4s, #3
        sqrshrun2       v4.8h, v5.4s, #3
        sqrshrun        v6.4h, v6.4s, #3
        sqrshrun2       v6.8h, v7.4s, #3
        rev16           v0.16b, v0.16b
        rev16           v2.16b, v2.16b
        rev16           v4.16b, v4.16b
        rev16           v6.16b, v6.16b
        stnp            q0, q2, [x1]
        stnp            q4, q6, [x1, #32]
        ldp             q16, q17, [x0, #128]
        ldp             q18, q19, [x0, #160]
        ldp             q20, q21, [x0, #192]
        ldp             q22, q23, [x0, #224]
        add             x0, x0, #256
        sqrshrun        v16.4h, v16.4s, #3
        sqrshrun2       v16.8h, v17.4s, #3
        sqrshrun        v18.4h, v18.4s, #3
        sqrshrun2       v18.8h, v19.4s, #3
        sqrshrun        v20.4h, v20.4s, #3
        sqrshrun2       v20.8h, v21.4s, #3
        sqrshrun        v22.4h, v22.4s, #3
        sqrshrun2       v22.8h, v23.4s, #3
        rev16           v16.16b, v16.16b
        rev16           v18.16b, v18.16b
        rev16           v20.16b, v20.16b
        rev16           v22.16b, v22.16b
        sub             w2, w2, #64
        stnp            q16, q18, [x1, #64]
        stnp            q20, q22, [x1, #96]
        add             x1, x1, #128
        cmp             w2, #64
        b.ge            510b
500:
        cmp             w2, #16
        b.lt            52f
51:
        ldp             q0, q1, [x0], #32
        ldp             q2, q3, [x0], #32
        sqrshrun        v0.4h, v0.4s, #3
        sqrshrun2       v0.8h, v1.4s, #3
        sqrshrun        v2.4h, v2.4s, #3
        sqrshrun2       v2.8h, v3.4s, #3
        rev16           v0.16b, v0.16b
        rev16           v2.16b, v2.16b
        sub             w2, w2, #16
        stp             q0, q2, [x1], #32
        cmp             w2, #16
        b.ge            51b
52:
        cmp             w2, #8
        b.lt            53f
        ldp             q0, q1, [x0], #32
        sqrshrun        v0.4h, v0.4s, #3
        sqrshrun2       v0.8h, v1.4s, #3
        rev16           v0.16b, v0.16b
        str             q0, [x1], #16
        sub             w2, w2, #8
53:
        cmp             w2, #4
        b.lt            54f
        ldr             q0, [x0], #16
        sqrshrun        v0.4h, v0.4s, #3
        rev16           v0.8b, v0.8b
        str             d0, [x1], #8
        sub             w2, w2, #4
54:
        cbz             w2, 99f
        mov             w5, #65535
55:
        ldr             w4, [x0], #4
        add             w4, w4, #4
        asr             w4, w4, #3
        cmp             w4, #0
        csel            w4, w4, wzr, ge
        cmp             w4, w5
        csel            w4, w5, w4, gt
        rev16           w4, w4
        strh            w4, [x1], #2
        subs            w2, w2, #1
        b.gt            55b
99:
        ret
endfunc

// void ff_yuv2planeX_16_neon(const int16_t *filter, int filterSize,
//                            const int32_t **src, uint16_t *dest, int dstW,
//                            int big_endian)
function ff_yuv2planeX_16_neon, export=1
        cmp             w4, #0
        b.le            12f

        mov             w8, #0x4000
        movk            w8, #0xc000, lsl #16            // (1 << 14) - 0x40000000
        dup             v25.4s, w8
        movi            v26.8h, #0x80, lsl #8           // 0x8000 bias
        mov             x7, #0                          // i = 0

        cmp             w4, #32                         // 32 pixels/iter (128B/row, 8 accs)
        b.lt            3f
1:
        mov             v16.16b, v25.16b
        mov             v17.16b, v25.16b
        mov             v18.16b, v25.16b
        mov             v19.16b, v25.16b
        mov             v20.16b, v25.16b
        mov             v21.16b, v25.16b
        mov             v22.16b, v25.16b
        mov             v23.16b, v25.16b

        mov             w11, w1
        mov             x12, x2
        mov             x13, x0
        cmp             w11, #2
        b.lt            21f
2:
        ldp             x14, x15, [x12], #16
        ldr             s0, [x13], #4
        add             x14, x14, x7, lsl #2
        add             x15, x15, x7, lsl #2
        sxtl            v0.4s, v0.4h
        ldp             q1, q2, [x14]
        ldp             q3, q4, [x14, #32]
        mla             v16.4s, v1.4s, v0.s[0]
        mla             v17.4s, v2.4s, v0.s[0]
        mla             v18.4s, v3.4s, v0.s[0]
        mla             v19.4s, v4.4s, v0.s[0]
        ldp             q5, q6, [x14, #64]
        ldp             q7, q24, [x14, #96]
        mla             v20.4s, v5.4s, v0.s[0]
        mla             v21.4s, v6.4s, v0.s[0]
        mla             v22.4s, v7.4s, v0.s[0]
        mla             v23.4s, v24.4s, v0.s[0]
        ldp             q1, q2, [x15]
        ldp             q3, q4, [x15, #32]
        sub             w11, w11, #2
        mla             v16.4s, v1.4s, v0.s[1]
        mla             v17.4s, v2.4s, v0.s[1]
        mla             v18.4s, v3.4s, v0.s[1]
        mla             v19.4s, v4.4s, v0.s[1]
        ldp             q5, q6, [x15, #64]
        ldp             q7, q24, [x15, #96]
        cmp             w11, #2
        mla             v20.4s, v5.4s, v0.s[1]
        mla             v21.4s, v6.4s, v0.s[1]
        mla             v22.4s, v7.4s, v0.s[1]
        mla             v23.4s, v24.4s, v0.s[1]
        b.ge            2b
21:
        cbz             w11, 22f
        ldr             x14, [x12]
        ldr             h0, [x13]
        add             x14, x14, x7, lsl #2
        sxtl            v0.4s, v0.4h
        ldp             q1, q2, [x14]
        ldp             q3, q4, [x14, #32]
        mla             v16.4s, v1.4s, v0.s[0]
        mla             v17.4s, v2.4s, v0.s[0]
        mla             v18.4s, v3.4s, v0.s[0]
        mla             v19.4s, v4.4s, v0.s[0]
        ldp             q5, q6, [x14, #64]
        ldp             q7, q24, [x14, #96]
        mla             v20.4s, v5.4s, v0.s[0]
        mla             v21.4s, v6.4s, v0.s[0]
        mla             v22.4s, v7.4s, v0.s[0]
        mla             v23.4s, v24.4s, v0.s[0]
22:
        sqshrn          v0.4h,  v16.4s, #15
        sqshrn2         v0.8h,  v17.4s, #15
        sqshrn          v1.4h,  v18.4s, #15
        sqshrn2         v1.8h,  v19.4s, #15
        sqshrn          v2.4h,  v20.4s, #15
        sqshrn2         v2.8h,  v21.4s, #15
        sqshrn          v3.4h,  v22.4s, #15
        sqshrn2         v3.8h,  v23.4s, #15
        eor             v0.16b, v0.16b, v26.16b
        eor             v1.16b, v1.16b, v26.16b
        eor             v2.16b, v2.16b, v26.16b
        eor             v3.16b, v3.16b, v26.16b
        cbz             w5, 23f
        rev16           v0.16b, v0.16b
        rev16           v1.16b, v1.16b
        rev16           v2.16b, v2.16b
        rev16           v3.16b, v3.16b
23:
        stp             q0, q1, [x3], #32
        stp             q2, q3, [x3], #32
        sub             w4, w4, #32
        add             x7, x7, #32
        cmp             w4, #32
        b.ge            1b

3:
        cmp             w4, #16
        b.lt            5f
        mov             v16.16b, v25.16b
        mov             v17.16b, v25.16b
        mov             v18.16b, v25.16b
        mov             v19.16b, v25.16b
        mov             w11, w1
        mov             x12, x2
        mov             x13, x0
        cmp             w11, #2
        b.lt            31f
30:
        ldp             x14, x15, [x12], #16
        ldr             s0, [x13], #4
        add             x14, x14, x7, lsl #2
        add             x15, x15, x7, lsl #2
        sxtl            v0.4s, v0.4h
        ldp             q1, q2, [x14]
        ldp             q3, q4, [x14, #32]
        mla             v16.4s, v1.4s, v0.s[0]
        mla             v17.4s, v2.4s, v0.s[0]
        mla             v18.4s, v3.4s, v0.s[0]
        mla             v19.4s, v4.4s, v0.s[0]
        ldp             q5, q6, [x15]
        ldp             q7, q24, [x15, #32]
        sub             w11, w11, #2
        mla             v16.4s, v5.4s, v0.s[1]
        mla             v17.4s, v6.4s, v0.s[1]
        mla             v18.4s, v7.4s, v0.s[1]
        mla             v19.4s, v24.4s, v0.s[1]
        cmp             w11, #2
        b.ge            30b
31:
        cbz             w11, 32f
        ldr             x14, [x12]
        ldr             h0, [x13]
        add             x14, x14, x7, lsl #2
        sxtl            v0.4s, v0.4h
        ldp             q1, q2, [x14]
        ldp             q3, q4, [x14, #32]
        mla             v16.4s, v1.4s, v0.s[0]
        mla             v17.4s, v2.4s, v0.s[0]
        mla             v18.4s, v3.4s, v0.s[0]
        mla             v19.4s, v4.4s, v0.s[0]
32:
        sqshrn          v0.4h,  v16.4s, #15
        sqshrn2         v0.8h,  v17.4s, #15
        sqshrn          v1.4h,  v18.4s, #15
        sqshrn2         v1.8h,  v19.4s, #15
        eor             v0.16b, v0.16b, v26.16b
        eor             v1.16b, v1.16b, v26.16b
        cbz             w5, 33f
        rev16           v0.16b, v0.16b
        rev16           v1.16b, v1.16b
33:
        stp             q0, q1, [x3], #32
        sub             w4, w4, #16
        add             x7, x7, #16

5:
        cmp             w4, #8
        b.lt            7f
        mov             v16.16b, v25.16b
        mov             v17.16b, v25.16b
        mov             w11, w1
        mov             x12, x2
        mov             x13, x0
        cmp             w11, #2
        b.lt            51f
50:
        ldp             x14, x15, [x12], #16
        ldr             s0, [x13], #4
        add             x14, x14, x7, lsl #2
        add             x15, x15, x7, lsl #2
        sxtl            v0.4s, v0.4h
        ldp             q1, q2, [x14]
        ldp             q3, q4, [x15]
        sub             w11, w11, #2
        mla             v16.4s, v1.4s, v0.s[0]
        mla             v17.4s, v2.4s, v0.s[0]
        cmp             w11, #2
        mla             v16.4s, v3.4s, v0.s[1]
        mla             v17.4s, v4.4s, v0.s[1]
        b.ge            50b
51:
        cbz             w11, 52f
        ldr             x14, [x12]
        ldr             h0, [x13]
        add             x14, x14, x7, lsl #2
        sxtl            v0.4s, v0.4h
        ldp             q1, q2, [x14]
        mla             v16.4s, v1.4s, v0.s[0]
        mla             v17.4s, v2.4s, v0.s[0]
52:
        sqshrn          v0.4h,  v16.4s, #15
        sqshrn2         v0.8h,  v17.4s, #15
        eor             v0.16b, v0.16b, v26.16b
        cbz             w5, 53f
        rev16           v0.16b, v0.16b
53:
        str             q0, [x3], #16
        sub             w4, w4, #8
        add             x7, x7, #8

7:
        cmp             w4, #4
        b.lt            8f
        mov             v16.16b, v25.16b
        mov             w11, w1
        mov             x12, x2
        mov             x13, x0
70:
        ldr             x14, [x12], #8
        ldr             h0, [x13], #2
        add             x14, x14, x7, lsl #2
        sxtl            v0.4s, v0.4h
        ldr             q1, [x14]
        mla             v16.4s, v1.4s, v0.s[0]
        subs            w11, w11, #1
        b.gt            70b
        sqshrn          v0.4h,  v16.4s, #15
        eor             v0.8b,  v0.8b,  v26.8b
        cbz             w5, 71f
        rev16           v0.8b,  v0.8b
71:
        str             d0, [x3], #8
        sub             w4, w4, #4
        add             x7, x7, #4

8:
        cbz             w4, 12f
        mov             w9, #-32768
        mov             w10, #32767
9:
        mov             w11, w1
        mov             x12, x2
        mov             x13, x0
        mov             w17, w8
10:
        ldr             x14, [x12], #8
        ldrsh           w15, [x13], #2
        add             x14, x14, x7, lsl #2
        ldr             w16, [x14]
        madd            w17, w16, w15, w17
        subs            w11, w11, #1
        b.gt            10b

        asr             w17, w17, #15
        cmp             w17, w9
        csel            w17, w9, w17, lt
        cmp             w17, w10
        csel            w17, w10, w17, gt
        add             w17, w17, #0x8000
        cbz             w5, 11f
        rev16           w17, w17
11:
        strh            w17, [x3], #2
        subs            w4, w4, #1
        add             x7, x7, #1
        b.gt            9b
12:
        ret
endfunc

// void ff_yuv2nv12cX_16_neon(int big_endian, const int16_t *chrFilter,
//                            int chrFilterSize, const int32_t **chrUSrc,
//                            const int32_t **chrVSrc, uint16_t *dest,
//                            int chrDstW)
function ff_yuv2nv12cX_16_neon, export=1
        cmp             w6, #0
        b.le            12f

        mov             w8, #0x4000
        movk            w8, #0xc000, lsl #16            // (1 << 14) - 0x40000000
        dup             v28.4s, w8
        movi            v29.8h, #0x80, lsl #8           // 0x8000 bias
        mov             x7, #0                          // i = 0

        cmp             w6, #16
        b.lt            4f
1:
        mov             v16.16b, v28.16b                // U[0..3]
        mov             v17.16b, v28.16b                // U[4..7]
        mov             v18.16b, v28.16b                // U[8..11]
        mov             v19.16b, v28.16b                // U[12..15]
        mov             v20.16b, v28.16b                // V[0..3]
        mov             v21.16b, v28.16b                // V[4..7]
        mov             v22.16b, v28.16b                // V[8..11]
        mov             v23.16b, v28.16b                // V[12..15]

        mov             w9,  w2
        mov             x10, x1
        mov             x11, x3
        mov             x12, x4
        cmp             w9, #2
        b.lt            3f
2:
        ldr             s0, [x10], #4
        sxtl            v0.4s, v0.4h
        ldp             x13, x14, [x11], #16            // chrUSrc[j], chrUSrc[j+1]
        add             x13, x13, x7, lsl #2
        add             x14, x14, x7, lsl #2
        ldp             q1, q2, [x13]
        ldp             q3, q4, [x13, #32]
        mla             v16.4s, v1.4s, v0.s[0]
        mla             v17.4s, v2.4s, v0.s[0]
        mla             v18.4s, v3.4s, v0.s[0]
        mla             v19.4s, v4.4s, v0.s[0]
        ldp             q1, q2, [x14]
        ldp             q3, q4, [x14, #32]
        mla             v16.4s, v1.4s, v0.s[1]
        mla             v17.4s, v2.4s, v0.s[1]
        mla             v18.4s, v3.4s, v0.s[1]
        mla             v19.4s, v4.4s, v0.s[1]

        ldp             x15, x16, [x12], #16            // chrVSrc[j], chrVSrc[j+1]
        add             x15, x15, x7, lsl #2
        add             x16, x16, x7, lsl #2
        ldp             q1, q2, [x15]
        ldp             q3, q4, [x15, #32]
        mla             v20.4s, v1.4s, v0.s[0]
        mla             v21.4s, v2.4s, v0.s[0]
        mla             v22.4s, v3.4s, v0.s[0]
        mla             v23.4s, v4.4s, v0.s[0]
        ldp             q1, q2, [x16]
        ldp             q3, q4, [x16, #32]
        sub             w9, w9, #2
        mla             v20.4s, v1.4s, v0.s[1]
        mla             v21.4s, v2.4s, v0.s[1]
        mla             v22.4s, v3.4s, v0.s[1]
        mla             v23.4s, v4.4s, v0.s[1]
        cmp             w9, #2
        b.ge            2b
3:
        cbz             w9, 31f
        ldr             h0, [x10]
        sxtl            v0.4s, v0.4h
        ldr             x13, [x11]
        ldr             x15, [x12]
        add             x13, x13, x7, lsl #2
        add             x15, x15, x7, lsl #2
        ldp             q1, q2, [x13]
        ldp             q3, q4, [x13, #32]
        mla             v16.4s, v1.4s, v0.s[0]
        mla             v17.4s, v2.4s, v0.s[0]
        mla             v18.4s, v3.4s, v0.s[0]
        mla             v19.4s, v4.4s, v0.s[0]
        ldp             q1, q2, [x15]
        ldp             q3, q4, [x15, #32]
        mla             v20.4s, v1.4s, v0.s[0]
        mla             v21.4s, v2.4s, v0.s[0]
        mla             v22.4s, v3.4s, v0.s[0]
        mla             v23.4s, v4.4s, v0.s[0]
31:
        sqshrn          v24.4h, v16.4s, #15
        sqshrn2         v24.8h, v17.4s, #15
        sqshrn          v25.4h, v20.4s, #15
        sqshrn2         v25.8h, v21.4s, #15
        sqshrn          v26.4h, v18.4s, #15
        sqshrn2         v26.8h, v19.4s, #15
        sqshrn          v27.4h, v22.4s, #15
        sqshrn2         v27.8h, v23.4s, #15
        eor             v24.16b, v24.16b, v29.16b
        eor             v25.16b, v25.16b, v29.16b
        eor             v26.16b, v26.16b, v29.16b
        eor             v27.16b, v27.16b, v29.16b
        cbz             w0, 32f
        rev16           v24.16b, v24.16b
        rev16           v25.16b, v25.16b
        rev16           v26.16b, v26.16b
        rev16           v27.16b, v27.16b
32:
        st2             {v24.8h, v25.8h}, [x5], #32
        st2             {v26.8h, v27.8h}, [x5], #32
        sub             w6, w6, #16
        add             x7, x7, #16
        cmp             w6, #16
        b.ge            1b

4:
        cmp             w6, #8
        b.lt            8f
        mov             v16.16b, v28.16b
        mov             v17.16b, v28.16b
        mov             v20.16b, v28.16b
        mov             v21.16b, v28.16b
        mov             w9,  w2
        mov             x10, x1
        mov             x11, x3
        mov             x12, x4
5:
        ldr             h0, [x10], #2
        sxtl            v0.4s, v0.4h
        ldr             x13, [x11], #8
        ldr             x15, [x12], #8
        add             x13, x13, x7, lsl #2
        add             x15, x15, x7, lsl #2
        ldp             q1, q2, [x13]
        ldp             q3, q4, [x15]
        mla             v16.4s, v1.4s, v0.s[0]
        mla             v17.4s, v2.4s, v0.s[0]
        mla             v20.4s, v3.4s, v0.s[0]
        mla             v21.4s, v4.4s, v0.s[0]
        subs            w9, w9, #1
        b.gt            5b

        sqshrn          v24.4h, v16.4s, #15
        sqshrn2         v24.8h, v17.4s, #15
        sqshrn          v25.4h, v20.4s, #15
        sqshrn2         v25.8h, v21.4s, #15
        eor             v24.16b, v24.16b, v29.16b
        eor             v25.16b, v25.16b, v29.16b
        cbz             w0, 7f
        rev16           v24.16b, v24.16b
        rev16           v25.16b, v25.16b
7:
        st2             {v24.8h, v25.8h}, [x5], #32
        sub             w6, w6, #8
        add             x7, x7, #8

8:
        cbz             w6, 12f
9:
        mov             w9,  w2
        mov             x10, x1
        mov             x11, x3
        mov             x12, x4
        mov             w13, w8
        mov             w14, w8
10:
        ldrsh           w17, [x10], #2
        ldr             x15, [x11], #8
        ldr             x16, [x12], #8
        add             x15, x15, x7, lsl #2
        add             x16, x16, x7, lsl #2
        ldr             w15, [x15]
        ldr             w16, [x16]
        madd            w13, w15, w17, w13
        madd            w14, w16, w17, w14
        subs            w9, w9, #1
        b.gt            10b

        mov             w15, #-32768
        mov             w16, #32767
        asr             w13, w13, #15
        asr             w14, w14, #15
        cmp             w13, w15
        csel            w13, w15, w13, lt
        cmp             w13, w16
        csel            w13, w16, w13, gt
        cmp             w14, w15
        csel            w14, w15, w14, lt
        cmp             w14, w16
        csel            w14, w16, w14, gt
        add             w13, w13, #0x8000
        add             w14, w14, #0x8000
        cbz             w0, 11f
        rev16           w13, w13
        rev16           w14, w14
11:
        strh            w13, [x5], #2
        strh            w14, [x5], #2
        add             x7, x7, #1
        subs            w6, w6, #1
        b.gt            9b
12:
        ret
endfunc

//-----------------------------------------------------------------------------
// Deckard AArch64 NEON P010LE / P012LE / NV20LE vertical scalers (l1, lX, cX)
// Bit-exact against libswscale/output.c yuv2{p010,p012,nv20}{l1,lX,cX}_LE_c.
//-----------------------------------------------------------------------------

.macro YUV2P01X_L1_LE_NEON fmt, rshift, round1, maxval, lshift
// void ff_yuv2\fmt\()l1_le_neon(const int16_t *src, uint8_t *dest, int dstW,
//                               const uint8_t *dither, int offset)
function ff_yuv2\fmt\()l1_le_neon, export=1
        cmp             w2, #0
        b.le            4f
        mov             w6, #-\rshift
        dup             v16.8h, w6
        movi            v17.8h, #0
        mov             w5, #\maxval
        dup             v18.8h, w5

        cmp             w2, #640
        b.lt            10f
100:
        ldp             q0, q1, [x0]
        ldp             q2, q3, [x0, #32]
        ldp             q4, q5, [x0, #64]
        ldp             q6, q7, [x0, #96]
        add             x0, x0, #128
        srshl           v0.8h, v0.8h, v16.8h
        srshl           v1.8h, v1.8h, v16.8h
        srshl           v2.8h, v2.8h, v16.8h
        srshl           v3.8h, v3.8h, v16.8h
        srshl           v4.8h, v4.8h, v16.8h
        srshl           v5.8h, v5.8h, v16.8h
        srshl           v6.8h, v6.8h, v16.8h
        srshl           v7.8h, v7.8h, v16.8h
        smax            v0.8h, v0.8h, v17.8h
        smax            v1.8h, v1.8h, v17.8h
        smax            v2.8h, v2.8h, v17.8h
        smax            v3.8h, v3.8h, v17.8h
        smax            v4.8h, v4.8h, v17.8h
        smax            v5.8h, v5.8h, v17.8h
        smax            v6.8h, v6.8h, v17.8h
        smax            v7.8h, v7.8h, v17.8h
        smin            v0.8h, v0.8h, v18.8h
        smin            v1.8h, v1.8h, v18.8h
        smin            v2.8h, v2.8h, v18.8h
        smin            v3.8h, v3.8h, v18.8h
        smin            v4.8h, v4.8h, v18.8h
        smin            v5.8h, v5.8h, v18.8h
        smin            v6.8h, v6.8h, v18.8h
        smin            v7.8h, v7.8h, v18.8h
        shl             v0.8h, v0.8h, #\lshift
        shl             v1.8h, v1.8h, #\lshift
        shl             v2.8h, v2.8h, #\lshift
        shl             v3.8h, v3.8h, #\lshift
        shl             v4.8h, v4.8h, #\lshift
        shl             v5.8h, v5.8h, #\lshift
        shl             v6.8h, v6.8h, #\lshift
        shl             v7.8h, v7.8h, #\lshift
        sub             w2, w2, #64
        stnp            q0, q1, [x1]
        stnp            q2, q3, [x1, #32]
        stnp            q4, q5, [x1, #64]
        stnp            q6, q7, [x1, #96]
        add             x1, x1, #128
        cmp             w2, #64
        b.ge            100b
10:
        cmp             w2, #32
        b.lt            15f
1:
        ldp             q0, q1, [x0]
        ldp             q2, q3, [x0, #32]
        add             x0, x0, #64
        srshl           v0.8h, v0.8h, v16.8h
        srshl           v1.8h, v1.8h, v16.8h
        srshl           v2.8h, v2.8h, v16.8h
        srshl           v3.8h, v3.8h, v16.8h
        smax            v0.8h, v0.8h, v17.8h
        smax            v1.8h, v1.8h, v17.8h
        smax            v2.8h, v2.8h, v17.8h
        smax            v3.8h, v3.8h, v17.8h
        smin            v0.8h, v0.8h, v18.8h
        smin            v1.8h, v1.8h, v18.8h
        smin            v2.8h, v2.8h, v18.8h
        smin            v3.8h, v3.8h, v18.8h
        shl             v0.8h, v0.8h, #\lshift
        shl             v1.8h, v1.8h, #\lshift
        shl             v2.8h, v2.8h, #\lshift
        shl             v3.8h, v3.8h, #\lshift
        sub             w2, w2, #32
        stp             q0, q1, [x1]
        stp             q2, q3, [x1, #32]
        add             x1, x1, #64
        cmp             w2, #32
        b.ge            1b
15:
        cmp             w2, #16
        b.lt            2f
        ldp             q0, q1, [x0], #32
        srshl           v0.8h, v0.8h, v16.8h
        srshl           v1.8h, v1.8h, v16.8h
        smax            v0.8h, v0.8h, v17.8h
        smax            v1.8h, v1.8h, v17.8h
        smin            v0.8h, v0.8h, v18.8h
        smin            v1.8h, v1.8h, v18.8h
        shl             v0.8h, v0.8h, #\lshift
        shl             v1.8h, v1.8h, #\lshift
        stp             q0, q1, [x1], #32
        sub             w2, w2, #16
2:
        cmp             w2, #8
        b.lt            3f
        ldr             q0, [x0], #16
        srshl           v0.8h, v0.8h, v16.8h
        smax            v0.8h, v0.8h, v17.8h
        smin            v0.8h, v0.8h, v18.8h
        shl             v0.8h, v0.8h, #\lshift
        str             q0, [x1], #16
        sub             w2, w2, #8
3:
        cmp             w2, #0
        b.le            4f
30:
        ldrsh           w6, [x0], #2
        add             w6, w6, #\round1
        asr             w6, w6, #\rshift
        cmp             w6, #0
        csel            w6, w6, wzr, ge
        cmp             w6, w5
        csel            w6, w5, w6, gt
        lsl             w6, w6, #\lshift
        strh            w6, [x1], #2
        subs            w2, w2, #1
        b.gt            30b
4:
        ret
endfunc
.endm

.macro YUV2P01X_LX_LE_NEON fmt, rshift, roundX, maxval, lshift
// void ff_yuv2\fmt\()lX_le_neon(const int16_t *filter, int filterSize,
//                               const int16_t **src, uint8_t *dest, int dstW,
//                               const uint8_t *dither, int offset)
function ff_yuv2\fmt\()lX_le_neon, export=1
        cmp             w4, #0
        b.le            12f

        mov             w9, #\roundX
        dup             v28.4s, w9
        mov             w10, #\maxval
        dup             v29.8h, w10
        mov             x7, #0                          // i = 0

        cmp             w4, #32
        b.lt            15f
100:
        mov             v16.16b, v28.16b
        mov             v17.16b, v28.16b
        mov             v18.16b, v28.16b
        mov             v19.16b, v28.16b
        mov             v20.16b, v28.16b
        mov             v21.16b, v28.16b
        mov             v22.16b, v28.16b
        mov             v23.16b, v28.16b
        mov             w11, w1
        mov             x12, x2
        mov             x13, x0
        cmp             w11, #2
        b.lt            102f
101:
        ldp             x14, x15, [x12], #16
        ldr             s7, [x13], #4
        add             x14, x14, x7, lsl #1
        add             x15, x15, x7, lsl #1
        ldp             q0, q1, [x14]
        ldp             q2, q3, [x14, #32]
        smlal           v16.4s, v0.4h,  v7.h[0]
        smlal2          v17.4s, v0.8h,  v7.h[0]
        smlal           v18.4s, v1.4h,  v7.h[0]
        smlal2          v19.4s, v1.8h,  v7.h[0]
        ldp             q4, q5, [x15]
        ldp             q6, q24, [x15, #32]
        smlal           v20.4s, v2.4h,  v7.h[0]
        smlal2          v21.4s, v2.8h,  v7.h[0]
        smlal           v22.4s, v3.4h,  v7.h[0]
        smlal2          v23.4s, v3.8h,  v7.h[0]
        sub             w11, w11, #2
        smlal           v16.4s, v4.4h,  v7.h[1]
        smlal2          v17.4s, v4.8h,  v7.h[1]
        smlal           v18.4s, v5.4h,  v7.h[1]
        smlal2          v19.4s, v5.8h,  v7.h[1]
        cmp             w11, #2
        smlal           v20.4s, v6.4h,  v7.h[1]
        smlal2          v21.4s, v6.8h,  v7.h[1]
        smlal           v22.4s, v24.4h, v7.h[1]
        smlal2          v23.4s, v24.8h, v7.h[1]
        b.ge            101b
102:
        cbz             w11, 103f
        ldr             x14, [x12]
        ldr             h7, [x13]
        add             x14, x14, x7, lsl #1
        ldp             q0, q1, [x14]
        ldp             q2, q3, [x14, #32]
        smlal           v16.4s, v0.4h,  v7.h[0]
        smlal2          v17.4s, v0.8h,  v7.h[0]
        smlal           v18.4s, v1.4h,  v7.h[0]
        smlal2          v19.4s, v1.8h,  v7.h[0]
        smlal           v20.4s, v2.4h,  v7.h[0]
        smlal2          v21.4s, v2.8h,  v7.h[0]
        smlal           v22.4s, v3.4h,  v7.h[0]
        smlal2          v23.4s, v3.8h,  v7.h[0]
103:
        sshr            v16.4s, v16.4s, #\rshift
        sshr            v17.4s, v17.4s, #\rshift
        sshr            v18.4s, v18.4s, #\rshift
        sshr            v19.4s, v19.4s, #\rshift
        sshr            v20.4s, v20.4s, #\rshift
        sshr            v21.4s, v21.4s, #\rshift
        sshr            v22.4s, v22.4s, #\rshift
        sshr            v23.4s, v23.4s, #\rshift
        sqxtun          v0.4h,  v16.4s
        sqxtun2         v0.8h,  v17.4s
        sqxtun          v1.4h,  v18.4s
        sqxtun2         v1.8h,  v19.4s
        sqxtun          v2.4h,  v20.4s
        sqxtun2         v2.8h,  v21.4s
        sqxtun          v3.4h,  v22.4s
        sqxtun2         v3.8h,  v23.4s
        umin            v0.8h,  v0.8h,  v29.8h
        umin            v1.8h,  v1.8h,  v29.8h
        umin            v2.8h,  v2.8h,  v29.8h
        umin            v3.8h,  v3.8h,  v29.8h
        shl             v0.8h,  v0.8h,  #\lshift
        shl             v1.8h,  v1.8h,  #\lshift
        shl             v2.8h,  v2.8h,  #\lshift
        shl             v3.8h,  v3.8h,  #\lshift
        stp             q0, q1, [x3], #32
        stp             q2, q3, [x3], #32
        sub             w4, w4, #32
        add             x7, x7, #32
        cmp             w4, #32
        b.ge            100b

15:
        cmp             w4, #16
        b.lt            4f
        mov             v16.16b, v28.16b
        mov             v17.16b, v28.16b
        mov             v18.16b, v28.16b
        mov             v19.16b, v28.16b
        mov             w11, w1
        mov             x12, x2
        mov             x13, x0
        cmp             w11, #2
        b.lt            3f
2:
        ldp             x14, x15, [x12], #16
        ldr             s0, [x13], #4
        add             x14, x14, x7, lsl #1
        add             x15, x15, x7, lsl #1
        ldp             q1, q2, [x14]
        ldp             q3, q4, [x15]
        sub             w11, w11, #2
        smlal           v16.4s, v1.4h,  v0.h[0]
        smlal2          v17.4s, v1.8h,  v0.h[0]
        smlal           v18.4s, v2.4h,  v0.h[0]
        smlal2          v19.4s, v2.8h,  v0.h[0]
        cmp             w11, #2
        smlal           v16.4s, v3.4h,  v0.h[1]
        smlal2          v17.4s, v3.8h,  v0.h[1]
        smlal           v18.4s, v4.4h,  v0.h[1]
        smlal2          v19.4s, v4.8h,  v0.h[1]
        b.ge            2b
3:
        cbz             w11, 31f
        ldr             x14, [x12]
        ldr             h0, [x13]
        add             x14, x14, x7, lsl #1
        ldp             q1, q2, [x14]
        smlal           v16.4s, v1.4h,  v0.h[0]
        smlal2          v17.4s, v1.8h,  v0.h[0]
        smlal           v18.4s, v2.4h,  v0.h[0]
        smlal2          v19.4s, v2.8h,  v0.h[0]
31:
        sshr            v16.4s, v16.4s, #\rshift
        sshr            v17.4s, v17.4s, #\rshift
        sshr            v18.4s, v18.4s, #\rshift
        sshr            v19.4s, v19.4s, #\rshift
        sqxtun          v22.4h, v16.4s
        sqxtun2         v22.8h, v17.4s
        sqxtun          v23.4h, v18.4s
        sqxtun2         v23.8h, v19.4s
        umin            v22.8h, v22.8h, v29.8h
        umin            v23.8h, v23.8h, v29.8h
        shl             v22.8h, v22.8h, #\lshift
        shl             v23.8h, v23.8h, #\lshift
        stp             q22, q23, [x3], #32
        sub             w4, w4, #16
        add             x7, x7, #16

4:
        cmp             w4, #8
        b.lt            8f
        mov             v16.16b, v28.16b
        mov             v17.16b, v28.16b
        mov             w11, w1
        mov             x12, x2
        mov             x13, x0
        cmp             w11, #2
        b.lt            6f
5:
        ldp             x14, x15, [x12], #16
        ldr             s0, [x13], #4
        add             x14, x14, x7, lsl #1
        add             x15, x15, x7, lsl #1
        ldr             q1, [x14]
        ldr             q2, [x15]
        sub             w11, w11, #2
        smlal           v16.4s, v1.4h,  v0.h[0]
        smlal2          v17.4s, v1.8h,  v0.h[0]
        cmp             w11, #2
        smlal           v16.4s, v2.4h,  v0.h[1]
        smlal2          v17.4s, v2.8h,  v0.h[1]
        b.ge            5b
6:
        cbz             w11, 7f
        ldr             x14, [x12]
        ldr             h0, [x13]
        add             x14, x14, x7, lsl #1
        ldr             q1, [x14]
        smlal           v16.4s, v1.4h,  v0.h[0]
        smlal2          v17.4s, v1.8h,  v0.h[0]
7:
        sshr            v16.4s, v16.4s, #\rshift
        sshr            v17.4s, v17.4s, #\rshift
        sqxtun          v22.4h, v16.4s
        sqxtun2         v22.8h, v17.4s
        umin            v22.8h, v22.8h, v29.8h
        shl             v22.8h, v22.8h, #\lshift
        str             q22, [x3], #16
        sub             w4, w4, #8
        add             x7, x7, #8

8:
        cmp             w4, #0
        b.le            12f
9:
        mov             w11, w1
        mov             x12, x2
        mov             x13, x0
        mov             w17, w9
10:
        ldr             x14, [x12], #8
        ldrsh           w15, [x13], #2
        add             x14, x14, x7, lsl #1
        ldrsh           w16, [x14]
        madd            w17, w16, w15, w17
        subs            w11, w11, #1
        b.gt            10b
        asr             w17, w17, #\rshift
        cmp             w17, #0
        csel            w17, w17, wzr, ge
        cmp             w17, w10
        csel            w17, w10, w17, gt
        lsl             w17, w17, #\lshift
        strh            w17, [x3], #2
        add             x7, x7, #1
        subs            w4, w4, #1
        b.gt            9b
12:
        ret
endfunc
.endm

.macro YUV2P01X_CX_LE_NEON fmt, rshift, roundX, maxval, lshift
// void ff_yuv2\fmt\()cX_le_neon(enum AVPixelFormat dstFormat, const uint8_t *chrDither,
//                               const int16_t *chrFilter, int chrFilterSize,
//                               const int16_t **chrUSrc, const int16_t **chrVSrc,
//                               uint8_t *dest, int chrDstW)
function ff_yuv2\fmt\()cX_le_neon, export=1
        cmp             w7, #0
        b.le            12f

        mov             w0, #\roundX
        dup             v28.4s, w0
        mov             w1, #\maxval
        dup             v29.8h, w1
        mov             x8, #0                          // i = 0

1:
        cmp             w7, #16
        b.lt            4f

        mov             v16.16b, v28.16b                // U[0..3]
        mov             v17.16b, v28.16b                // U[4..7]
        mov             v18.16b, v28.16b                // U[8..11]
        mov             v19.16b, v28.16b                // U[12..15]
        mov             v20.16b, v28.16b                // V[0..3]
        mov             v21.16b, v28.16b                // V[4..7]
        mov             v22.16b, v28.16b                // V[8..11]
        mov             v23.16b, v28.16b                // V[12..15]
        mov             w9,  w3
        mov             x10, x2
        mov             x11, x4
        mov             x12, x5
        cmp             w9, #2
        b.lt            3f
2:
        ldr             s0, [x10], #4
        ldp             x13, x14, [x11], #16            // chrUSrc[j], chrUSrc[j+1]
        add             x13, x13, x8, lsl #1
        add             x14, x14, x8, lsl #1
        ldp             q1, q2, [x13]
        ldp             q3, q4, [x14]
        smlal           v16.4s, v1.4h,  v0.h[0]
        smlal2          v17.4s, v1.8h,  v0.h[0]
        smlal           v18.4s, v2.4h,  v0.h[0]
        smlal2          v19.4s, v2.8h,  v0.h[0]
        ldp             x15, x16, [x12], #16            // chrVSrc[j], chrVSrc[j+1]
        add             x15, x15, x8, lsl #1
        add             x16, x16, x8, lsl #1
        smlal           v16.4s, v3.4h,  v0.h[1]
        smlal2          v17.4s, v3.8h,  v0.h[1]
        smlal           v18.4s, v4.4h,  v0.h[1]
        smlal2          v19.4s, v4.8h,  v0.h[1]
        ldp             q1, q2, [x15]
        ldp             q3, q4, [x16]
        sub             w9, w9, #2
        smlal           v20.4s, v1.4h,  v0.h[0]
        smlal2          v21.4s, v1.8h,  v0.h[0]
        smlal           v22.4s, v2.4h,  v0.h[0]
        smlal2          v23.4s, v2.8h,  v0.h[0]
        cmp             w9, #2
        smlal           v20.4s, v3.4h,  v0.h[1]
        smlal2          v21.4s, v3.8h,  v0.h[1]
        smlal           v22.4s, v4.4h,  v0.h[1]
        smlal2          v23.4s, v4.8h,  v0.h[1]
        b.ge            2b
3:
        cbz             w9, 31f
        ldr             h0, [x10]
        ldr             x13, [x11]
        ldr             x15, [x12]
        add             x13, x13, x8, lsl #1
        add             x15, x15, x8, lsl #1
        ldp             q1, q2, [x13]
        ldp             q3, q4, [x15]
        smlal           v16.4s, v1.4h,  v0.h[0]
        smlal2          v17.4s, v1.8h,  v0.h[0]
        smlal           v18.4s, v2.4h,  v0.h[0]
        smlal2          v19.4s, v2.8h,  v0.h[0]
        smlal           v20.4s, v3.4h,  v0.h[0]
        smlal2          v21.4s, v3.8h,  v0.h[0]
        smlal           v22.4s, v4.4h,  v0.h[0]
        smlal2          v23.4s, v4.8h,  v0.h[0]
31:
        sshr            v16.4s, v16.4s, #\rshift
        sshr            v17.4s, v17.4s, #\rshift
        sshr            v18.4s, v18.4s, #\rshift
        sshr            v19.4s, v19.4s, #\rshift
        sshr            v20.4s, v20.4s, #\rshift
        sshr            v21.4s, v21.4s, #\rshift
        sshr            v22.4s, v22.4s, #\rshift
        sshr            v23.4s, v23.4s, #\rshift

        sqxtun          v24.4h, v16.4s
        sqxtun2         v24.8h, v17.4s
        sqxtun          v25.4h, v20.4s
        sqxtun2         v25.8h, v21.4s
        sqxtun          v26.4h, v18.4s
        sqxtun2         v26.8h, v19.4s
        sqxtun          v27.4h, v22.4s
        sqxtun2         v27.8h, v23.4s

        umin            v24.8h, v24.8h, v29.8h
        umin            v25.8h, v25.8h, v29.8h
        umin            v26.8h, v26.8h, v29.8h
        umin            v27.8h, v27.8h, v29.8h
.if \lshift > 0
        shl             v24.8h, v24.8h, #\lshift
        shl             v25.8h, v25.8h, #\lshift
        shl             v26.8h, v26.8h, #\lshift
        shl             v27.8h, v27.8h, #\lshift
.endif

        st2             {v24.8h, v25.8h}, [x6], #32
        st2             {v26.8h, v27.8h}, [x6], #32
        sub             w7, w7, #16
        add             x8, x8, #16
        b               1b

4:
        cmp             w7, #8
        b.lt            8f
        mov             v16.16b, v28.16b
        mov             v17.16b, v28.16b
        mov             v20.16b, v28.16b
        mov             v21.16b, v28.16b
        mov             w9,  w3
        mov             x10, x2
        mov             x11, x4
        mov             x12, x5
        cmp             w9, #2
        b.lt            6f
5:
        ldr             s0, [x10], #4
        ldp             x13, x14, [x11], #16
        ldp             x15, x16, [x12], #16
        add             x13, x13, x8, lsl #1
        add             x14, x14, x8, lsl #1
        add             x15, x15, x8, lsl #1
        add             x16, x16, x8, lsl #1
        ldr             q1, [x13]
        ldr             q2, [x14]
        ldr             q3, [x15]
        ldr             q4, [x16]
        sub             w9, w9, #2
        smlal           v16.4s, v1.4h,  v0.h[0]
        smlal2          v17.4s, v1.8h,  v0.h[0]
        smlal           v16.4s, v2.4h,  v0.h[1]
        smlal2          v17.4s, v2.8h,  v0.h[1]
        cmp             w9, #2
        smlal           v20.4s, v3.4h,  v0.h[0]
        smlal2          v21.4s, v3.8h,  v0.h[0]
        smlal           v20.4s, v4.4h,  v0.h[1]
        smlal2          v21.4s, v4.8h,  v0.h[1]
        b.ge            5b
6:
        cbz             w9, 7f
        ldr             h0, [x10]
        ldr             x13, [x11]
        ldr             x15, [x12]
        add             x13, x13, x8, lsl #1
        add             x15, x15, x8, lsl #1
        ldr             q1, [x13]
        ldr             q3, [x15]
        smlal           v16.4s, v1.4h,  v0.h[0]
        smlal2          v17.4s, v1.8h,  v0.h[0]
        smlal           v20.4s, v3.4h,  v0.h[0]
        smlal2          v21.4s, v3.8h,  v0.h[0]
7:
        sshr            v16.4s, v16.4s, #\rshift
        sshr            v17.4s, v17.4s, #\rshift
        sshr            v20.4s, v20.4s, #\rshift
        sshr            v21.4s, v21.4s, #\rshift
        sqxtun          v24.4h, v16.4s
        sqxtun2         v24.8h, v17.4s
        sqxtun          v25.4h, v20.4s
        sqxtun2         v25.8h, v21.4s
        umin            v24.8h, v24.8h, v29.8h
        umin            v25.8h, v25.8h, v29.8h
.if \lshift > 0
        shl             v24.8h, v24.8h, #\lshift
        shl             v25.8h, v25.8h, #\lshift
.endif
        st2             {v24.8h, v25.8h}, [x6], #32
        sub             w7, w7, #8
        add             x8, x8, #8

8:
        cmp             w7, #0
        b.le            12f
9:
        mov             w9,  w3
        mov             x10, x2
        mov             x11, x4
        mov             x12, x5
        mov             w13, w0
        mov             w14, w0
10:
        ldrsh           w15, [x10], #2
        ldr             x16, [x11], #8
        ldr             x17, [x12], #8
        add             x16, x16, x8, lsl #1
        add             x17, x17, x8, lsl #1
        ldrsh           w16, [x16]
        ldrsh           w17, [x17]
        madd            w13, w16, w15, w13
        madd            w14, w17, w15, w14
        subs            w9, w9, #1
        b.gt            10b

        asr             w13, w13, #\rshift
        asr             w14, w14, #\rshift
        cmp             w13, #0
        csel            w13, w13, wzr, ge
        cmp             w13, w1
        csel            w13, w1, w13, gt
        cmp             w14, #0
        csel            w14, w14, wzr, ge
        cmp             w14, w1
        csel            w14, w1, w14, gt
.if \lshift > 0
        lsl             w13, w13, #\lshift
        lsl             w14, w14, #\lshift
.endif
        strh            w13, [x6], #2
        strh            w14, [x6], #2
        add             x8, x8, #1
        subs            w7, w7, #1
        b.gt            9b
12:
        ret
endfunc
.endm

YUV2P01X_L1_LE_NEON p010, 5, 16, 1023, 6
YUV2P01X_L1_LE_NEON p012, 3,  4, 4095, 4
YUV2P01X_LX_LE_NEON p010, 17, 65536, 1023, 6
YUV2P01X_LX_LE_NEON p012, 15, 16384, 4095, 4
YUV2P01X_CX_LE_NEON p010, 17, 65536, 1023, 6
YUV2P01X_CX_LE_NEON p012, 15, 16384, 4095, 4
YUV2P01X_CX_LE_NEON nv20, 17, 65536, 1023, 0

//-----------------------------------------------------------------------------
// Deckard AArch64 NEON Full-Chroma yuv2packedX (BGRA/RGBA/ABGR/ARGB)
// Bit-exact against libswscale/output.c yuv2rgb_full_X_c_template + yuv2rgb_write_full.
// All args passed in x0..w4 (zero stack args -> identical Linux/Darwin ABI).
//-----------------------------------------------------------------------------
.macro STORE_PACKED32_ORDER fmt, dst_reg, post_inc
.ifc \fmt,rgbx
        mov             v4.8b, v0.8b
        mov             v0.8b, v2.8b
        mov             v2.8b, v4.8b
.endif
.ifc \fmt,xbgr
        mov             v4.8b, v3.8b
        mov             v3.8b, v2.8b
        mov             v2.8b, v1.8b
        mov             v1.8b, v0.8b
        mov             v0.8b, v4.8b
.endif
.ifc \fmt,xrgb
        mov             v4.8b, v3.8b
        mov             v3.8b, v0.8b
        mov             v0.8b, v4.8b
        mov             v4.8b, v1.8b
        mov             v1.8b, v2.8b
        mov             v2.8b, v4.8b
.endif
.if \post_inc
        st4             {v0.8b, v1.8b, v2.8b, v3.8b}, [\dst_reg], #32
.else
        st4             {v0.8b, v1.8b, v2.8b, v3.8b}, [\dst_reg]
.endif
.endm

.macro YUV2PACKED32_FULL_X_NEON fmt
// void ff_yuv2<fmt>32_full_X_neon_asm(const SwsNeonFullXArgs *args,
//                                     int lumFilterSize, int chrFilterSize,
//                                     uint8_t *dest, int dstW)
function ff_yuv2\fmt\()32_full_X_neon_asm, export=1
        cmp             w4, #0
        b.le            9f

        ldr             x5,  [x0, #0]                   // lumFilter
        ldr             x6,  [x0, #8]                   // lumSrc
        ldr             x7,  [x0, #16]                  // chrFilter
        ldr             x8,  [x0, #24]                  // chrUSrc
        ldr             x9,  [x0, #32]                  // chrVSrc
        ldr             x10, [x0, #40]                  // &c->yuv2rgb_y_offset

        ld1r            {v24.4s}, [x10], #4             // y_offset
        ld1r            {v25.4s}, [x10], #4             // y_coeff
        ld1r            {v26.4s}, [x10], #4             // v2r_coeff
        ld1r            {v27.4s}, [x10], #4             // v2g_coeff
        ld1r            {v28.4s}, [x10], #4             // u2g_coeff
        ld1r            {v29.4s}, [x10]                 // u2b_coeff

        mov             w11, #512
        dup             v22.4s, w11                     // Y_init = 1 << 9
        movk            w11, #0xfc00, lsl #16           // UV_init = (1<<9) - (128<<19)
        dup             v23.4s, w11
        mov             w11, #0
        movk            w11, #0x0020, lsl #16           // 1 << 21
        dup             v30.4s, w11
        movi            v31.8b, #0xff                   // alpha = 255

        mov             x11, #0                         // x = 0
0:
        mov             v16.16b, v22.16b                // Y0
        mov             v17.16b, v22.16b                // Y1
        mov             v18.16b, v23.16b                // U0
        mov             v19.16b, v23.16b                // U1
        mov             v20.16b, v23.16b                // V0
        mov             v21.16b, v23.16b                // V1

        // Luma vertical filter (2 taps/iter + odd tap)
        mov             x12, x5
        mov             x13, x6
        mov             w0,  w1
        cmp             w0, #2
        b.lt            2f
1:
        ldp             x15, x16, [x13], #16
        ldr             s0, [x12], #4
        add             x15, x15, x11, lsl #1
        add             x16, x16, x11, lsl #1
        ld1             {v1.8h}, [x15]
        ld1             {v2.8h}, [x16]
        smlal           v16.4s, v1.4h, v0.h[0]
        smlal2          v17.4s, v1.8h, v0.h[0]
        smlal           v16.4s, v2.4h, v0.h[1]
        smlal2          v17.4s, v2.8h, v0.h[1]
        sub             w0, w0, #2
        cmp             w0, #2
        b.ge            1b
2:
        cbz             w0, 3f
        ldr             x15, [x13]
        ldr             h0, [x12]
        add             x15, x15, x11, lsl #1
        ld1             {v1.8h}, [x15]
        smlal           v16.4s, v1.4h, v0.h[0]
        smlal2          v17.4s, v1.8h, v0.h[0]

3:
        // Chroma vertical filter (2 taps/iter + odd tap)
        mov             x12, x7
        mov             x13, x8
        mov             x14, x9
        mov             w0,  w2
        cmp             w0, #2
        b.lt            5f
4:
        ldr             s0, [x12], #4
        ldp             x15, x16, [x13], #16
        add             x15, x15, x11, lsl #1
        add             x16, x16, x11, lsl #1
        ld1             {v1.8h}, [x15]
        ld1             {v2.8h}, [x16]
        ldp             x15, x16, [x14], #16
        add             x15, x15, x11, lsl #1
        add             x16, x16, x11, lsl #1
        ld1             {v3.8h}, [x15]
        ld1             {v4.8h}, [x16]
        smlal           v18.4s, v1.4h, v0.h[0]
        smlal2          v19.4s, v1.8h, v0.h[0]
        smlal           v18.4s, v2.4h, v0.h[1]
        smlal2          v19.4s, v2.8h, v0.h[1]
        smlal           v20.4s, v3.4h, v0.h[0]
        smlal2          v21.4s, v3.8h, v0.h[0]
        smlal           v20.4s, v4.4h, v0.h[1]
        smlal2          v21.4s, v4.8h, v0.h[1]
        sub             w0, w0, #2
        cmp             w0, #2
        b.ge            4b
5:
        cbz             w0, 6f
        ldr             h0, [x12]
        ldr             x15, [x13]
        ldr             x16, [x14]
        add             x15, x15, x11, lsl #1
        add             x16, x16, x11, lsl #1
        ld1             {v1.8h}, [x15]
        ld1             {v3.8h}, [x16]
        smlal           v18.4s, v1.4h, v0.h[0]
        smlal2          v19.4s, v1.8h, v0.h[0]
        smlal           v20.4s, v3.4h, v0.h[0]
        smlal2          v21.4s, v3.8h, v0.h[0]

6:
        // Y, U, V >>= 10; Y -= y_offset; Y = Y * y_coeff + (1 << 21)
        sshr            v16.4s, v16.4s, #10
        sshr            v17.4s, v17.4s, #10
        sshr            v18.4s, v18.4s, #10
        sshr            v19.4s, v19.4s, #10
        sshr            v20.4s, v20.4s, #10
        sshr            v21.4s, v21.4s, #10

        sub             v16.4s, v16.4s, v24.4s
        sub             v17.4s, v17.4s, v24.4s
        mov             v0.16b, v30.16b
        mov             v1.16b, v30.16b
        mla             v0.4s,  v16.4s, v25.4s
        mla             v1.4s,  v17.4s, v25.4s

        mov             v2.16b, v0.16b                  // R0
        mov             v3.16b, v1.16b                  // R1
        mla             v2.4s,  v20.4s, v26.4s
        mla             v3.4s,  v21.4s, v26.4s

        mov             v4.16b, v0.16b                  // G0
        mov             v5.16b, v1.16b                  // G1
        mla             v4.4s,  v20.4s, v27.4s
        mla             v5.4s,  v21.4s, v27.4s
        mla             v4.4s,  v18.4s, v28.4s
        mla             v5.4s,  v19.4s, v28.4s

        mla             v0.4s,  v18.4s, v29.4s          // B0
        mla             v1.4s,  v19.4s, v29.4s          // B1

        // Exact av_clip_uintp2(X, 30) >> 22 via sqshrun #14 + uqshrn #8!
        sqshrun         v0.4h,  v0.4s,  #14
        sqshrun2        v0.8h,  v1.4s,  #14
        uqshrn          v0.8b,  v0.8h,  #8              // B

        sqshrun         v4.4h,  v4.4s,  #14
        sqshrun2        v4.8h,  v5.4s,  #14
        uqshrn          v1.8b,  v4.8h,  #8              // G

        sqshrun         v2.4h,  v2.4s,  #14
        sqshrun2        v2.8h,  v3.4s,  #14
        uqshrn          v2.8b,  v2.8h,  #8              // R

        mov             v3.8b,  v31.8b                  // A = 255

        cmp             w4, #8
        b.lt            7f
        STORE_PACKED32_ORDER \fmt, x3, 1
        add             x11, x11, #8
        subs            w4,  w4,  #8
        b.gt            0b
        ret

7:
        // Bounded tail for 1..7 trailing pixels (zero dest overrun)
        sub             sp, sp, #32
        mov             x12, sp
        STORE_PACKED32_ORDER \fmt, x12, 0
8:
        ldr             w15, [x12], #4
        str             w15, [x3], #4
        subs            w4, w4, #1
        b.gt            8b
        add             sp, sp, #32
9:
        ret
endfunc
.endm

YUV2PACKED32_FULL_X_NEON bgrx
YUV2PACKED32_FULL_X_NEON rgbx
YUV2PACKED32_FULL_X_NEON xbgr
YUV2PACKED32_FULL_X_NEON xrgb

//-----------------------------------------------------------------------------
// Deckard AArch64 NEON Full-Chroma yuv2packedX (RGB24/BGR24)
// Bit-exact against libswscale/output.c yuv2rgb_full_X_c_template + yuv2rgb_write_full.
// Processes 8 pixels per iteration (dstW must be a multiple of 8; scalar tail in swscale.c).
//-----------------------------------------------------------------------------
.macro YUV2PACKED24_FULL_X_NEON fmt
// void ff_yuv2<fmt>24_full_X_neon_asm(const SwsNeonFullXArgs *args,
//                                     int lumFilterSize, int chrFilterSize,
//                                     uint8_t *dest, int dstW)
function ff_yuv2\fmt\()24_full_X_neon_asm, export=1
        cmp             w4, #8
        b.lt            9f

        ldr             x5,  [x0, #0]                   // lumFilter
        ldr             x6,  [x0, #8]                   // lumSrc
        ldr             x7,  [x0, #16]                  // chrFilter
        ldr             x8,  [x0, #24]                  // chrUSrc
        ldr             x9,  [x0, #32]                  // chrVSrc
        ldr             x10, [x0, #40]                  // &c->yuv2rgb_y_offset

        ld1r            {v24.4s}, [x10], #4             // y_offset
        ld1r            {v25.4s}, [x10], #4             // y_coeff
        ld1r            {v26.4s}, [x10], #4             // v2r_coeff
        ld1r            {v27.4s}, [x10], #4             // v2g_coeff
        ld1r            {v28.4s}, [x10], #4             // u2g_coeff
        ld1r            {v29.4s}, [x10]                 // u2b_coeff

        mov             w11, #512
        dup             v22.4s, w11                     // Y_init = 1 << 9
        movk            w11, #0xfc00, lsl #16           // UV_init = (1<<9) - (128<<19)
        dup             v23.4s, w11
        mov             w11, #0
        movk            w11, #0x0020, lsl #16           // 1 << 21
        dup             v30.4s, w11

        mov             x11, #0                         // x = 0
0:
        mov             v16.16b, v22.16b                // Y0
        mov             v17.16b, v22.16b                // Y1
        mov             v18.16b, v23.16b                // U0
        mov             v19.16b, v23.16b                // U1
        mov             v20.16b, v23.16b                // V0
        mov             v21.16b, v23.16b                // V1

        // Luma vertical filter (2 taps/iter + odd tap)
        mov             x12, x5
        mov             x13, x6
        mov             w0,  w1
        cmp             w0, #2
        b.lt            2f
1:
        ldp             x15, x16, [x13], #16
        ldr             s0, [x12], #4
        add             x15, x15, x11, lsl #1
        add             x16, x16, x11, lsl #1
        ld1             {v1.8h}, [x15]
        ld1             {v2.8h}, [x16]
        smlal           v16.4s, v1.4h, v0.h[0]
        smlal2          v17.4s, v1.8h, v0.h[0]
        smlal           v16.4s, v2.4h, v0.h[1]
        smlal2          v17.4s, v2.8h, v0.h[1]
        sub             w0, w0, #2
        cmp             w0, #2
        b.ge            1b
2:
        cbz             w0, 3f
        ldr             x15, [x13]
        ldr             h0, [x12]
        add             x15, x15, x11, lsl #1
        ld1             {v1.8h}, [x15]
        smlal           v16.4s, v1.4h, v0.h[0]
        smlal2          v17.4s, v1.8h, v0.h[0]

3:
        // Chroma vertical filter (2 taps/iter + odd tap)
        mov             x12, x7
        mov             x13, x8
        mov             x14, x9
        mov             w0,  w2
        cmp             w0, #2
        b.lt            5f
4:
        ldr             s0, [x12], #4
        ldp             x15, x16, [x13], #16
        add             x15, x15, x11, lsl #1
        add             x16, x16, x11, lsl #1
        ld1             {v1.8h}, [x15]
        ld1             {v2.8h}, [x16]
        ldp             x15, x16, [x14], #16
        add             x15, x15, x11, lsl #1
        add             x16, x16, x11, lsl #1
        ld1             {v3.8h}, [x15]
        ld1             {v4.8h}, [x16]
        smlal           v18.4s, v1.4h, v0.h[0]
        smlal2          v19.4s, v1.8h, v0.h[0]
        smlal           v18.4s, v2.4h, v0.h[1]
        smlal2          v19.4s, v2.8h, v0.h[1]
        smlal           v20.4s, v3.4h, v0.h[0]
        smlal2          v21.4s, v3.8h, v0.h[0]
        smlal           v20.4s, v4.4h, v0.h[1]
        smlal2          v21.4s, v4.8h, v0.h[1]
        sub             w0, w0, #2
        cmp             w0, #2
        b.ge            4b
5:
        cbz             w0, 6f
        ldr             h0, [x12]
        ldr             x15, [x13]
        ldr             x16, [x14]
        add             x15, x15, x11, lsl #1
        add             x16, x16, x11, lsl #1
        ld1             {v1.8h}, [x15]
        ld1             {v3.8h}, [x16]
        smlal           v18.4s, v1.4h, v0.h[0]
        smlal2          v19.4s, v1.8h, v0.h[0]
        smlal           v20.4s, v3.4h, v0.h[0]
        smlal2          v21.4s, v3.8h, v0.h[0]

6:
        // Y, U, V >>= 10; Y -= y_offset; Y = Y * y_coeff + (1 << 21)
        sshr            v16.4s, v16.4s, #10
        sshr            v17.4s, v17.4s, #10
        sshr            v18.4s, v18.4s, #10
        sshr            v19.4s, v19.4s, #10
        sshr            v20.4s, v20.4s, #10
        sshr            v21.4s, v21.4s, #10

        sub             v16.4s, v16.4s, v24.4s
        sub             v17.4s, v17.4s, v24.4s
        mov             v0.16b, v30.16b
        mov             v1.16b, v30.16b
        mla             v0.4s,  v16.4s, v25.4s
        mla             v1.4s,  v17.4s, v25.4s

        mov             v2.16b, v0.16b                  // R0
        mov             v3.16b, v1.16b                  // R1
        mla             v2.4s,  v20.4s, v26.4s
        mla             v3.4s,  v21.4s, v26.4s

        mov             v4.16b, v0.16b                  // G0
        mov             v5.16b, v1.16b                  // G1
        mla             v4.4s,  v20.4s, v27.4s
        mla             v5.4s,  v21.4s, v27.4s
        mla             v4.4s,  v18.4s, v28.4s
        mla             v5.4s,  v19.4s, v28.4s

        mla             v0.4s,  v18.4s, v29.4s          // B0
        mla             v1.4s,  v19.4s, v29.4s          // B1

        // Exact av_clip_uintp2(X, 30) >> 22 via sqshrun #14 + uqshrn #8,
        // landing directly in st3 channel order with zero extra movs.
.ifc \fmt,rgb
        sqshrun         v6.4h,  v0.4s,  #14
        sqshrun2        v6.8h,  v1.4s,  #14             // B16

        sqshrun         v0.4h,  v2.4s,  #14
        sqshrun2        v0.8h,  v3.4s,  #14
        uqshrn          v0.8b,  v0.8h,  #8              // R -> v0

        sqshrun         v4.4h,  v4.4s,  #14
        sqshrun2        v4.8h,  v5.4s,  #14
        uqshrn          v1.8b,  v4.8h,  #8              // G -> v1

        uqshrn          v2.8b,  v6.8h,  #8              // B -> v2
.else
        sqshrun         v0.4h,  v0.4s,  #14
        sqshrun2        v0.8h,  v1.4s,  #14
        uqshrn          v0.8b,  v0.8h,  #8              // B -> v0

        sqshrun         v4.4h,  v4.4s,  #14
        sqshrun2        v4.8h,  v5.4s,  #14
        uqshrn          v1.8b,  v4.8h,  #8              // G -> v1

        sqshrun         v2.4h,  v2.4s,  #14
        sqshrun2        v2.8h,  v3.4s,  #14
        uqshrn          v2.8b,  v2.8h,  #8              // R -> v2
.endif

        st3             {v0.8b, v1.8b, v2.8b}, [x3], #24
        add             x11, x11, #8
        sub             w4,  w4,  #8
        cmp             w4,  #8
        b.ge            0b
9:
        ret
endfunc
.endm

YUV2PACKED24_FULL_X_NEON rgb
YUV2PACKED24_FULL_X_NEON bgr

.macro YUV2PACKED_HALF_X_NEON fmt, bpp
function ff_yuv2\fmt\()\bpp\()_half_X_neon_asm, export=1
        cmp             w4, #0
        b.le            9f

        ldr             x5,  [x0, #0]                   // lumFilter
        ldr             x6,  [x0, #8]                   // lumSrc
        ldr             x7,  [x0, #16]                  // chrFilter
        ldr             x8,  [x0, #24]                  // chrUSrc
        ldr             x9,  [x0, #32]                  // chrVSrc
        ldr             x10, [x0, #40]                  // yuv2rgb_half_params

        add             x10, x10, #4
        ld1r            {v24.4s}, [x10], #4             // cy
        ld1r            {v25.4s}, [x10], #4             // baseY
        ld1r            {v26.4s}, [x10], #4             // crv
        ld1r            {v27.4s}, [x10], #4             // crv_off
        ld1r            {v28.4s}, [x10], #4             // cbu
        ld1r            {v29.4s}, [x10], #4             // cbu_off
        // Save pointer to [cgu, cgv, cg_off] in x10
        mov             w11, #0
        movk            w11, #4, lsl #16                // 1 << 18 = 0x40000
        dup             v30.4s, w11
.if \bpp == 32
        movi            v31.8b, #0xff
.endif

        mov             x11, #0                         // pair index i = 0 (steps by 4 -> 8 luma px)
0:
        mov             v16.16b, v30.16b                // Y[0..3]
        mov             v17.16b, v30.16b                // Y[4..7]
        mov             v18.16b, v30.16b                // U[0..3]
        mov             v19.16b, v30.16b                // V[0..3]

        // Luma filter (8 pixels = x11 * 2 -> byte offset x11 << 2)
        mov             x12, x5
        mov             x13, x6
        mov             w0,  w1
        cmp             w0, #2
        b.lt            2f
1:
        ldp             x15, x16, [x13], #16
        ldr             s0, [x12], #4
        add             x15, x15, x11, lsl #2
        add             x16, x16, x11, lsl #2
        ld1             {v1.8h}, [x15]
        ld1             {v2.8h}, [x16]
        smlal           v16.4s, v1.4h, v0.h[0]
        smlal2          v17.4s, v1.8h, v0.h[0]
        smlal           v16.4s, v2.4h, v0.h[1]
        smlal2          v17.4s, v2.8h, v0.h[1]
        sub             w0, w0, #2
        cmp             w0, #2
        b.ge            1b
2:
        cbz             w0, 3f
        ldr             x15, [x13]
        ldr             h0, [x12]
        add             x15, x15, x11, lsl #2
        ld1             {v1.8h}, [x15]
        smlal           v16.4s, v1.4h, v0.h[0]
        smlal2          v17.4s, v1.8h, v0.h[0]

3:
        // Chroma filter (4 pairs -> byte offset x11 << 1)
        mov             x12, x7
        mov             x13, x8
        mov             x14, x9
        mov             w0,  w2
        cmp             w0, #2
        b.lt            5f
4:
        ldr             s0, [x12], #4
        ldp             x15, x16, [x13], #16
        add             x15, x15, x11, lsl #1
        add             x16, x16, x11, lsl #1
        ldr             d1, [x15]
        ldr             d2, [x16]
        ldp             x15, x16, [x14], #16
        add             x15, x15, x11, lsl #1
        add             x16, x16, x11, lsl #1
        ldr             d3, [x15]
        ldr             d4, [x16]
        smlal           v18.4s, v1.4h, v0.h[0]
        smlal           v18.4s, v2.4h, v0.h[1]
        smlal           v19.4s, v3.4h, v0.h[0]
        smlal           v19.4s, v4.4h, v0.h[1]
        sub             w0, w0, #2
        cmp             w0, #2
        b.ge            4b
5:
        cbz             w0, 6f
        ldr             h0, [x12]
        ldr             x15, [x13]
        ldr             x16, [x14]
        add             x15, x15, x11, lsl #1
        add             x16, x16, x11, lsl #1
        ldr             d1, [x15]
        ldr             d3, [x16]
        smlal           v18.4s, v1.4h, v0.h[0]
        smlal           v19.4s, v3.4h, v0.h[0]

6:
        // Y >>= 19; U, V = clip_uint8(>> 19)
        sshr            v16.4s, v16.4s, #19
        sshr            v17.4s, v17.4s, #19
        sshr            v18.4s, v18.4s, #19
        sshr            v19.4s, v19.4s, #19
        movi            v0.4s,  #0
        movi            v1.4s,  #255
        smax            v18.4s, v18.4s, v0.4s
        smin            v18.4s, v18.4s, v1.4s
        smax            v19.4s, v19.4s, v0.4s
        smin            v19.4s, v19.4s, v1.4s

        // dR = ((V * crv) >> 16) + crv_off; dB = ((U * cbu) >> 16) + cbu_off
        mul             v20.4s, v19.4s, v26.4s
        sshr            v20.4s, v20.4s, #16
        add             v20.4s, v20.4s, v27.4s

        mul             v22.4s, v18.4s, v28.4s
        sshr            v22.4s, v22.4s, #16
        add             v22.4s, v22.4s, v29.4s

        // dG = ((U * cgu) >> 16) + ((V * cgv) >> 16) + cg_off
        mov             x12, x10
        ld1r            {v2.4s}, [x12], #4              // cgu
        ld1r            {v3.4s}, [x12], #4              // cgv
        ld1r            {v4.4s}, [x12]                  // cg_off
        mul             v21.4s, v18.4s, v2.4s
        sshr            v21.4s, v21.4s, #16
        mul             v3.4s,  v19.4s, v3.4s
        sshr            v3.4s,  v3.4s,  #16
        add             v21.4s, v21.4s, v3.4s
        add             v21.4s, v21.4s, v4.4s

        // Pre-scale dR/dG/dB and Y[0..7] by cy
        mul             v20.4s, v20.4s, v24.4s          // dR*cy
        mul             v21.4s, v21.4s, v24.4s          // dG*cy
        mul             v22.4s, v22.4s, v24.4s          // dB*cy
        mov             v6.16b, v25.16b
        mov             v7.16b, v25.16b
        mla             v6.4s,  v16.4s, v24.4s          // Y[0..3]*cy + baseY
        mla             v7.4s,  v17.4s, v24.4s          // Y[4..7]*cy + baseY

        // Duplicate 4 chroma pairs -> 8 pixels via zip1/zip2 and add Y
        zip1            v0.4s,  v22.4s, v22.4s
        zip2            v1.4s,  v22.4s, v22.4s
        add             v0.4s,  v0.4s,  v6.4s
        add             v1.4s,  v1.4s,  v7.4s
        sqshrun         v0.4h,  v0.4s,  #16
        sqshrun2        v0.8h,  v1.4s,  #16
        uqxtn           v0.8b,  v0.8h                   // B

        zip1            v4.4s,  v21.4s, v21.4s
        zip2            v5.4s,  v21.4s, v21.4s
        add             v4.4s,  v4.4s,  v6.4s
        add             v5.4s,  v5.4s,  v7.4s
        sqshrun         v4.4h,  v4.4s,  #16
        sqshrun2        v4.8h,  v5.4s,  #16
        uqxtn           v1.8b,  v4.8h                   // G

        zip1            v2.4s,  v20.4s, v20.4s
        zip2            v3.4s,  v20.4s, v20.4s
        add             v2.4s,  v2.4s,  v6.4s
        add             v3.4s,  v3.4s,  v7.4s
        sqshrun         v2.4h,  v2.4s,  #16
        sqshrun2        v2.8h,  v3.4s,  #16
        uqxtn           v2.8b,  v2.8h                   // R

.if \bpp == 24
.ifc \fmt,rgb
        mov             v3.8b,  v1.8b
        mov             v4.8b,  v0.8b
        st3             {v2.8b, v3.8b, v4.8b}, [x3], #24
.else
        st3             {v0.8b, v1.8b, v2.8b}, [x3], #24
.endif
.else
        mov             v3.8b,  v31.8b                  // A = 255
        STORE_PACKED32_ORDER \fmt, x3, 1
.endif

        add             x11, x11, #4
        subs            w4,  w4,  #4
        b.gt            0b
9:
        ret
endfunc
.endm

YUV2PACKED_HALF_X_NEON bgrx, 32
YUV2PACKED_HALF_X_NEON rgbx, 32
YUV2PACKED_HALF_X_NEON xbgr, 32
YUV2PACKED_HALF_X_NEON xrgb, 32
YUV2PACKED_HALF_X_NEON bgr,  24
YUV2PACKED_HALF_X_NEON rgb,  24

//-----------------------------------------------------------------------------
// Deckard AArch64 NEON Planar GBRP / GBRAP Output Kernels
//   - ff_yuv2gbrp_full_X_neon_asm    (8/9/10/12/14-bit LE/BE + MSB, with/without alpha)
//   - ff_yuv2gbrp16_full_X_neon_asm  (16-bit LE/BE, with/without alpha)
//   - ff_yuv2gbrpf32_full_X_neon_asm (float32 LE/BE, with/without alpha)
// Bit-exact against libswscale/output.c yuv2gbrp{,msb,16,f32}_full_X_c.
//-----------------------------------------------------------------------------

// void ff_yuv2gbrp_full_X_neon_asm(const SwsNeonGbrpArgs *args,
//                                  int lumFilterSize, int chrFilterSize,
//                                  int dstW, int depth, int flags)
// flags: bit0 = is_be, bit1 = is_msb
function ff_yuv2gbrp_full_X_neon_asm, export=1
        cmp             w3, #0
        b.le            99f
        stp             x19, x20, [sp, #-48]!
        stp             x21, x22, [sp, #16]
        stp             x23, x24, [sp, #32]

        mov             x19, x0                         // args
        ldr             x20, [x19, #56]                 // dest**
        ldr             x21, [x20, #0]                  // dest[0] (G)
        ldr             x22, [x20, #8]                  // dest[1] (B)
        ldr             x23, [x20, #16]                 // dest[2] (R)
        ldr             x24, [x20, #24]                 // dest[3] (A)
        mov             w20, w5                         // flags (bit0=is_be, bit1=is_msb)

        ldr             x5,  [x19, #0]                  // lumFilter
        ldr             x6,  [x19, #8]                  // lumSrc
        ldr             x7,  [x19, #16]                 // chrFilter
        ldr             x8,  [x19, #24]                 // chrUSrc
        ldr             x9,  [x19, #32]                 // chrVSrc
        ldr             x10, [x19, #48]                 // &c->yuv2rgb_y_offset

        ld1r            {v24.4s}, [x10], #4             // y_offset
        ld1r            {v25.4s}, [x10], #4             // y_coeff
        ld1r            {v26.4s}, [x10], #4             // v2r_coeff
        ld1r            {v27.4s}, [x10], #4             // v2g_coeff
        ld1r            {v28.4s}, [x10], #4             // u2g_coeff
        ld1r            {v29.4s}, [x10]                 // u2b_coeff

        mov             w11, #512
        dup             v22.4s, w11                     // Y_init = 1 << 9
        movk            w11, #0xfc00, lsl #16           // UV_init = (1<<9) - (128<<19)
        dup             v23.4s, w11

        mov             w14, #29
        sub             w14, w14, w4                    // SH - 1 = 29 - depth
        mov             w15, #1
        lsl             w15, w15, w14                   // 1 << (SH - 1)
        dup             v30.4s, w15

        sub             w14, w4, #16                    // -(16 - depth)
        dup             v31.8h, w14

        ldr             x10, [x19, #40]                 // alpSrc (or NULL)
        mov             x11, #0                         // i = 0
        cmp             w3, #8
        b.lt            70f
0:
        mov             v16.16b, v22.16b                // Y0
        mov             v17.16b, v22.16b                // Y1
        mov             v18.16b, v23.16b                // U0
        mov             v19.16b, v23.16b                // U1
        mov             v20.16b, v23.16b                // V0
        mov             v21.16b, v23.16b                // V1

        // Luma filter (2 taps/iter + odd tap)
        mov             x12, x5
        mov             x13, x6
        mov             w0,  w1
        cmp             w0, #2
        b.lt            2f
1:
        ldp             x15, x16, [x13], #16
        ldr             s0, [x12], #4
        add             x15, x15, x11, lsl #1
        add             x16, x16, x11, lsl #1
        ldr             q1, [x15]
        ldr             q2, [x16]
        smlal           v16.4s, v1.4h, v0.h[0]
        smlal2          v17.4s, v1.8h, v0.h[0]
        smlal           v16.4s, v2.4h, v0.h[1]
        smlal2          v17.4s, v2.8h, v0.h[1]
        sub             w0, w0, #2
        cmp             w0, #2
        b.ge            1b
2:
        cbz             w0, 3f
        ldr             x15, [x13]
        ldr             h0, [x12]
        add             x15, x15, x11, lsl #1
        ldr             q1, [x15]
        smlal           v16.4s, v1.4h, v0.h[0]
        smlal2          v17.4s, v1.8h, v0.h[0]
3:
        // Chroma filter (2 taps/iter + odd tap)
        mov             x12, x7
        mov             x13, x8
        mov             x14, x9
        mov             w0,  w2
        cmp             w0, #2
        b.lt            5f
4:
        ldr             s0, [x12], #4
        ldp             x15, x16, [x13], #16
        add             x15, x15, x11, lsl #1
        add             x16, x16, x11, lsl #1
        ldr             q1, [x15]
        ldr             q2, [x16]
        ldp             x15, x16, [x14], #16
        add             x15, x15, x11, lsl #1
        add             x16, x16, x11, lsl #1
        ldr             q3, [x15]
        ldr             q4, [x16]
        smlal           v18.4s, v1.4h, v0.h[0]
        smlal2          v19.4s, v1.8h, v0.h[0]
        smlal           v18.4s, v2.4h, v0.h[1]
        smlal2          v19.4s, v2.8h, v0.h[1]
        smlal           v20.4s, v3.4h, v0.h[0]
        smlal2          v21.4s, v3.8h, v0.h[0]
        smlal           v20.4s, v4.4h, v0.h[1]
        smlal2          v21.4s, v4.8h, v0.h[1]
        sub             w0, w0, #2
        cmp             w0, #2
        b.ge            4b
5:
        cbz             w0, 6f
        ldr             h0, [x12]
        ldr             x15, [x13]
        ldr             x16, [x14]
        add             x15, x15, x11, lsl #1
        add             x16, x16, x11, lsl #1
        ldr             q1, [x15]
        ldr             q3, [x16]
        smlal           v18.4s, v1.4h, v0.h[0]
        smlal2          v19.4s, v1.8h, v0.h[0]
        smlal           v20.4s, v3.4h, v0.h[0]
        smlal2          v21.4s, v3.8h, v0.h[0]
6:
        sshr            v16.4s, v16.4s, #10
        sshr            v17.4s, v17.4s, #10
        sshr            v18.4s, v18.4s, #10
        sshr            v19.4s, v19.4s, #10
        sshr            v20.4s, v20.4s, #10
        sshr            v21.4s, v21.4s, #10

        sub             v16.4s, v16.4s, v24.4s
        sub             v17.4s, v17.4s, v24.4s
        mov             v0.16b, v30.16b
        mov             v1.16b, v30.16b
        mla             v0.4s,  v16.4s, v25.4s          // Y0
        mla             v1.4s,  v17.4s, v25.4s          // Y1

        mov             v2.16b, v0.16b                  // R0
        mov             v3.16b, v1.16b                  // R1
        mla             v2.4s,  v20.4s, v26.4s
        mla             v3.4s,  v21.4s, v26.4s

        mov             v4.16b, v0.16b                  // G0
        mov             v5.16b, v1.16b                  // G1
        mla             v4.4s,  v20.4s, v27.4s
        mla             v5.4s,  v21.4s, v27.4s
        mla             v4.4s,  v18.4s, v28.4s
        mla             v5.4s,  v19.4s, v28.4s

        mla             v0.4s,  v18.4s, v29.4s          // B0
        mla             v1.4s,  v19.4s, v29.4s          // B1

        // Exact av_clip_uintp2(X, 30) >> 14 -> [0..65535]
        sqshrun         v4.4h,  v4.4s,  #14
        sqshrun2        v4.8h,  v5.4s,  #14             // G
        sqshrun         v0.4h,  v0.4s,  #14
        sqshrun2        v0.8h,  v1.4s,  #14             // B
        sqshrun         v2.4h,  v2.4s,  #14
        sqshrun2        v2.8h,  v3.4s,  #14             // R

        cmp             w4, #8
        b.ne            10f
        // 8-bit GBRP/GBRAP
        shrn            v4.8b,  v4.8h,  #8
        shrn            v0.8b,  v0.8h,  #8
        shrn            v2.8b,  v2.8h,  #8
        str             d4, [x21], #8
        str             d0, [x22], #8
        str             d2, [x23], #8
        b               20f
10:
        // 9..14-bit GBRP/GBRAP (LE/BE/MSB)
        ushl            v4.8h,  v4.8h,  v31.8h
        ushl            v0.8h,  v0.8h,  v31.8h
        ushl            v2.8h,  v2.8h,  v31.8h
        tbz             w20, #1, 11f                    // is_msb?
        neg             v5.8h,  v31.8h
        ushl            v4.8h,  v4.8h,  v5.8h
        ushl            v0.8h,  v0.8h,  v5.8h
        ushl            v2.8h,  v2.8h,  v5.8h
11:
        tbz             w20, #0, 12f                    // is_be?
        rev16           v4.16b, v4.16b
        rev16           v0.16b, v0.16b
        rev16           v2.16b, v2.16b
12:
        str             q4, [x21], #16
        str             q0, [x22], #16
        str             q2, [x23], #16
20:
        cbz             x10, 30f                        // hasAlpha?
        mov             w15, #0
        movk            w15, #4, lsl #16                // 1 << 18
        dup             v16.4s, w15
        mov             v17.16b, v16.16b
        mov             x12, x5
        mov             x13, x10
        mov             w0,  w1
        cmp             w0, #2
        b.lt            22f
21:
        ldp             x15, x16, [x13], #16
        ldr             s0, [x12], #4
        add             x15, x15, x11, lsl #1
        add             x16, x16, x11, lsl #1
        ldr             q1, [x15]
        ldr             q2, [x16]
        smlal           v16.4s, v1.4h, v0.h[0]
        smlal2          v17.4s, v1.8h, v0.h[0]
        smlal           v16.4s, v2.4h, v0.h[1]
        smlal2          v17.4s, v2.8h, v0.h[1]
        sub             w0, w0, #2
        cmp             w0, #2
        b.ge            21b
22:
        cbz             w0, 23f
        ldr             x15, [x13]
        ldr             h0, [x12]
        add             x15, x15, x11, lsl #1
        ldr             q1, [x15]
        smlal           v16.4s, v1.4h, v0.h[0]
        smlal2          v17.4s, v1.8h, v0.h[0]
23:
        // Exact av_clip_uintp2(A, 27) >> 11 -> [0..65535]
        sqshrun         v16.4h, v16.4s, #11
        sqshrun2        v16.8h, v17.4s, #11
        cmp             w4, #8
        b.ne            24f
        shrn            v16.8b, v16.8h, #8
        str             d16, [x24], #8
        b               30f
24:
        ushl            v16.8h, v16.8h, v31.8h
        tbz             w20, #1, 25f
        neg             v5.8h,  v31.8h
        ushl            v16.8h, v16.8h, v5.8h
25:
        tbz             w20, #0, 26f
        rev16           v16.16b, v16.16b
26:
        str             q16, [x24], #16
30:
        add             x11, x11, #8
        sub             w3,  w3,  #8
        cmp             w3, #8
        b.ge            0b

70:
        ldp             x23, x24, [sp, #32]
        ldp             x21, x22, [sp, #16]
        ldp             x19, x20, [sp], #48
99:
        ret
endfunc

// Shared macro for 16-bit (is_f32=0) and float32 (is_f32=1) GBRP/GBRAP output.
// Processes dstW & ~7 pixels (8 pixels/iter); caller handles 0..7 tail.
// void ff_yuv2gbrp{16,f32}_full_X_neon_asm(const SwsNeonGbrpArgs *args,
//                                          int lumFilterSize, int chrFilterSize,
//                                          int dstW, int is_be)
.macro YUV2GBRP32_FULL_X_NEON name, is_f32
function ff_yuv2\name\()_full_X_neon_asm, export=1
        cmp             w3, #8
        b.lt            99f
        stp             x19, x20, [sp, #-48]!
        stp             x21, x22, [sp, #16]
        stp             x23, x24, [sp, #32]

        mov             x19, x0                         // args
        ldr             x20, [x19, #56]                 // dest**
        ldr             x21, [x20, #0]                  // dest[0] (G)
        ldr             x22, [x20, #8]                  // dest[1] (B)
        ldr             x23, [x20, #16]                 // dest[2] (R)
        ldr             x24, [x20, #24]                 // dest[3] (A)

        ldr             x5,  [x19, #0]                  // lumFilter
        ldr             x6,  [x19, #8]                  // lumSrc (int32_t**)
        ldr             x7,  [x19, #16]                 // chrFilter
        ldr             x8,  [x19, #24]                 // chrUSrc (int32_t**)
        ldr             x9,  [x19, #32]                 // chrVSrc (int32_t**)
        ldr             x10, [x19, #48]                 // &c->yuv2rgb_y_offset

        ld1r            {v24.4s}, [x10], #4             // y_offset
        ld1r            {v25.4s}, [x10], #4             // y_coeff
        ld1r            {v26.4s}, [x10], #4             // v2r_coeff
        ld1r            {v27.4s}, [x10], #4             // v2g_coeff
        ld1r            {v28.4s}, [x10], #4             // u2g_coeff
        ld1r            {v29.4s}, [x10]                 // u2b_coeff

        mov             w14, #0
        movk            w14, #0x0001, lsl #16           // 0x10000
        dup             v22.4s, w14
        mov             w14, #0x2000
        movk            w14, #0xe000, lsl #16           // (1<<13) - (1<<29)
        dup             v23.4s, w14
        mov             w14, #0x8000                    // 1 << 15 = 32768
        dup             v30.4s, w14
    .if \is_f32
        mov             w14, #0x0080
        movk            w14, #0x3780, lsl #16           // 1.0f / 65535.0f
        dup             v31.4s, w14
    .endif
        mov             w20, #0
        movk            w20, #0xc000, lsl #16           // -0x40000000 = -(128<<23)

        ldr             x10, [x19, #40]                 // alpSrc (or NULL)
        mov             x11, #0                         // i = 0
0:
        dup             v16.4s, w20                     // Y0
        mov             v17.16b, v16.16b                // Y1
        mov             v18.16b, v16.16b                // U0
        mov             v19.16b, v16.16b                // U1
        mov             v20.16b, v16.16b                // V0
        mov             v21.16b, v16.16b                // V1

        // Luma filter (2 taps/iter + odd tap, 8x int32_t pixels)
        mov             x12, x5
        mov             x13, x6
        mov             w0,  w1
        cmp             w0, #2
        b.lt            2f
1:
        ldp             x15, x16, [x13], #16
        ldr             s0, [x12], #4
        sxtl            v0.4s, v0.4h
        add             x15, x15, x11, lsl #2
        add             x16, x16, x11, lsl #2
        ldp             q1, q2, [x15]
        ldp             q3, q4, [x16]
        mla             v16.4s, v1.4s, v0.s[0]
        mla             v17.4s, v2.4s, v0.s[0]
        mla             v16.4s, v3.4s, v0.s[1]
        mla             v17.4s, v4.4s, v0.s[1]
        sub             w0, w0, #2
        cmp             w0, #2
        b.ge            1b
2:
        cbz             w0, 3f
        ldr             x15, [x13]
        ldrsh           w14, [x12]
        dup             v0.4s, w14
        add             x15, x15, x11, lsl #2
        ldp             q1, q2, [x15]
        mla             v16.4s, v1.4s, v0.4s
        mla             v17.4s, v2.4s, v0.4s
3:
        // Chroma filter (2 taps/iter + odd tap, 8x int32_t pixels)
        mov             x12, x7
        mov             x13, x8
        mov             x14, x9
        mov             w0,  w2
        cmp             w0, #2
        b.lt            5f
4:
        ldr             s0, [x12], #4
        sxtl            v0.4s, v0.4h
        ldp             x15, x16, [x13], #16
        add             x15, x15, x11, lsl #2
        add             x16, x16, x11, lsl #2
        ldp             q1, q2, [x15]
        ldp             q3, q4, [x16]
        mla             v18.4s, v1.4s, v0.s[0]
        mla             v19.4s, v2.4s, v0.s[0]
        mla             v18.4s, v3.4s, v0.s[1]
        mla             v19.4s, v4.4s, v0.s[1]
        ldp             x15, x16, [x14], #16
        add             x15, x15, x11, lsl #2
        add             x16, x16, x11, lsl #2
        ldp             q1, q2, [x15]
        ldp             q3, q4, [x16]
        mla             v20.4s, v1.4s, v0.s[0]
        mla             v21.4s, v2.4s, v0.s[0]
        mla             v20.4s, v3.4s, v0.s[1]
        mla             v21.4s, v4.4s, v0.s[1]
        sub             w0, w0, #2
        cmp             w0, #2
        b.ge            4b
5:
        cbz             w0, 6f
        ldrsh           w15, [x12]
        dup             v0.4s, w15
        ldr             x15, [x13]
        ldr             x16, [x14]
        add             x15, x15, x11, lsl #2
        add             x16, x16, x11, lsl #2
        ldp             q1, q2, [x15]
        ldp             q3, q4, [x16]
        mla             v18.4s, v1.4s, v0.4s
        mla             v19.4s, v2.4s, v0.4s
        mla             v20.4s, v3.4s, v0.4s
        mla             v21.4s, v4.4s, v0.4s
6:
        sshr            v16.4s, v16.4s, #14
        sshr            v17.4s, v17.4s, #14
        add             v16.4s, v16.4s, v22.4s          // Y += 0x10000
        add             v17.4s, v17.4s, v22.4s
        sshr            v18.4s, v18.4s, #14             // U
        sshr            v19.4s, v19.4s, #14
        sshr            v20.4s, v20.4s, #14             // V
        sshr            v21.4s, v21.4s, #14

        sub             v16.4s, v16.4s, v24.4s
        sub             v17.4s, v17.4s, v24.4s
        mov             v0.16b, v23.16b
        mov             v1.16b, v23.16b
        mla             v0.4s,  v16.4s, v25.4s          // Y0_scaled
        mla             v1.4s,  v17.4s, v25.4s          // Y1_scaled

        mul             v2.4s,  v20.4s, v26.4s          // R0
        mul             v3.4s,  v21.4s, v26.4s          // R1
        mul             v4.4s,  v20.4s, v27.4s          // G0
        mul             v5.4s,  v21.4s, v27.4s          // G1
        mla             v4.4s,  v18.4s, v28.4s
        mla             v5.4s,  v19.4s, v28.4s
        mul             v6.4s,  v18.4s, v29.4s          // B0
        mul             v7.4s,  v19.4s, v29.4s          // B1

        // Exact 64-bit ((Y + (int64_t)C) >> 14) + 32768 -> clip_u16
        // G -> dest[0]
        saddl           v16.2d, v0.2s,  v4.2s
        saddl2          v17.2d, v0.4s,  v4.4s
        shrn            v16.2s, v16.2d, #14
        shrn2           v16.4s, v17.2d, #14
        add             v16.4s, v16.4s, v30.4s
        saddl           v18.2d, v1.2s,  v5.2s
        saddl2          v19.2d, v1.4s,  v5.4s
        shrn            v18.2s, v18.2d, #14
        shrn2           v18.4s, v19.2d, #14
        add             v18.4s, v18.4s, v30.4s
        sqxtun          v16.4h, v16.4s
        sqxtun2         v16.8h, v18.4s

        // B -> dest[1]
        saddl           v17.2d, v0.2s,  v6.2s
        saddl2          v18.2d, v0.4s,  v6.4s
        shrn            v17.2s, v17.2d, #14
        shrn2           v17.4s, v18.2d, #14
        add             v17.4s, v17.4s, v30.4s
        saddl           v19.2d, v1.2s,  v7.2s
        saddl2          v20.2d, v1.4s,  v7.4s
        shrn            v19.2s, v19.2d, #14
        shrn2           v19.4s, v20.2d, #14
        add             v19.4s, v19.4s, v30.4s
        sqxtun          v17.4h, v17.4s
        sqxtun2         v17.8h, v19.4s

        // R -> dest[2]
        saddl           v18.2d, v0.2s,  v2.2s
        saddl2          v19.2d, v0.4s,  v2.4s
        shrn            v18.2s, v18.2d, #14
        shrn2           v18.4s, v19.2d, #14
        add             v18.4s, v18.4s, v30.4s
        saddl           v20.2d, v1.2s,  v3.2s
        saddl2          v21.2d, v1.4s,  v3.4s
        shrn            v20.2s, v20.2d, #14
        shrn2           v20.4s, v21.2d, #14
        add             v20.4s, v20.4s, v30.4s
        sqxtun          v18.4h, v18.4s
        sqxtun2         v18.8h, v20.4s

    .if \is_f32
        uxtl            v0.4s, v16.4h
        uxtl2           v1.4s, v16.8h
        uxtl            v2.4s, v17.4h
        uxtl2           v3.4s, v17.8h
        uxtl            v4.4s, v18.4h
        uxtl2           v5.4s, v18.8h
        ucvtf           v0.4s, v0.4s
        ucvtf           v1.4s, v1.4s
        ucvtf           v2.4s, v2.4s
        ucvtf           v3.4s, v3.4s
        ucvtf           v4.4s, v4.4s
        ucvtf           v5.4s, v5.4s
        fmul            v0.4s, v0.4s, v31.4s
        fmul            v1.4s, v1.4s, v31.4s
        fmul            v2.4s, v2.4s, v31.4s
        fmul            v3.4s, v3.4s, v31.4s
        fmul            v4.4s, v4.4s, v31.4s
        fmul            v5.4s, v5.4s, v31.4s
        cbz             w4, 12f
        rev32           v0.16b, v0.16b
        rev32           v1.16b, v1.16b
        rev32           v2.16b, v2.16b
        rev32           v3.16b, v3.16b
        rev32           v4.16b, v4.16b
        rev32           v5.16b, v5.16b
12:
        stp             q0, q1, [x21], #32
        stp             q2, q3, [x22], #32
        stp             q4, q5, [x23], #32
    .else
        cbz             w4, 12f
        rev16           v16.16b, v16.16b
        rev16           v17.16b, v17.16b
        rev16           v18.16b, v18.16b
12:
        str             q16, [x21], #16
        str             q17, [x22], #16
        str             q18, [x23], #16
    .endif

        cbz             x10, 30f
        dup             v16.4s, w20                     // A0 = -0x40000000
        mov             v17.16b, v16.16b                // A1
        mov             x12, x5
        mov             x13, x10
        mov             w0,  w1
        cmp             w0, #2
        b.lt            22f
21:
        ldp             x15, x16, [x13], #16
        ldr             s0, [x12], #4
        sxtl            v0.4s, v0.4h
        add             x15, x15, x11, lsl #2
        add             x16, x16, x11, lsl #2
        ldp             q1, q2, [x15]
        ldp             q3, q4, [x16]
        mla             v16.4s, v1.4s, v0.s[0]
        mla             v17.4s, v2.4s, v0.s[0]
        mla             v16.4s, v3.4s, v0.s[1]
        mla             v17.4s, v4.4s, v0.s[1]
        sub             w0, w0, #2
        cmp             w0, #2
        b.ge            21b
22:
        cbz             w0, 23f
        ldr             x15, [x13]
        ldrsh           w14, [x12]
        dup             v0.4s, w14
        add             x15, x15, x11, lsl #2
        ldp             q1, q2, [x15]
        mla             v16.4s, v1.4s, v0.4s
        mla             v17.4s, v2.4s, v0.4s
23:
        sshr            v16.4s, v16.4s, #1
        sshr            v17.4s, v17.4s, #1
        mov             w14, #0x2000
        movk            w14, #0x2000, lsl #16           // 0x20002000
        dup             v0.4s, w14
        add             v16.4s, v16.4s, v0.4s
        add             v17.4s, v17.4s, v0.4s
        sqshrun         v16.4h, v16.4s, #14
        sqshrun2        v16.8h, v17.4s, #14
    .if \is_f32
        uxtl            v0.4s, v16.4h
        uxtl2           v1.4s, v16.8h
        ucvtf           v0.4s, v0.4s
        ucvtf           v1.4s, v1.4s
        fmul            v0.4s, v0.4s, v31.4s
        fmul            v1.4s, v1.4s, v31.4s
        cbz             w4, 24f
        rev32           v0.16b, v0.16b
        rev32           v1.16b, v1.16b
24:
        stp             q0, q1, [x24], #32
    .else
        cbz             w4, 24f
        rev16           v16.16b, v16.16b
24:
        str             q16, [x24], #16
    .endif
30:
        add             x11, x11, #8
        sub             w3,  w3,  #8
        cmp             w3, #8
        b.ge            0b

        ldp             x23, x24, [sp, #32]
        ldp             x21, x22, [sp, #16]
        ldp             x19, x20, [sp], #48
99:
        ret
endfunc
.endm

YUV2GBRP32_FULL_X_NEON gbrp16,  0
YUV2GBRP32_FULL_X_NEON gbrpf32, 1

//-----------------------------------------------------------------------------
// Deckard AArch64 NEON planarToP01xWrapper fast-path kernels (YUV420P10 -> P010LE)
// 128-byte (Apple Silicon cache-line) streaming with stnp for wide frames (>= 640px)
// and immediate shl #6 fast-path for P010LE.
//-----------------------------------------------------------------------------

// void ff_p010_shift_y_neon(uint16_t *dst, const uint16_t *src, int w, int shift)
function ff_p010_shift_y_neon, export=1
        cmp             w2, #0
        b.le            4f
        cmp             w3, #6
        b.ne            50f

        // Fast immediate shl #6 path (P010LE)
        cmp             w2, #640
        b.lt            10f
        subs            w2, w2, #64
100:
        ldp             q0, q1, [x1, #0]
        ldp             q2, q3, [x1, #32]
        ldp             q4, q5, [x1, #64]
        ldp             q6, q7, [x1, #96]
        add             x1, x1, #128
        shl             v0.8h, v0.8h, #6
        shl             v1.8h, v1.8h, #6
        shl             v2.8h, v2.8h, #6
        shl             v3.8h, v3.8h, #6
        shl             v4.8h, v4.8h, #6
        shl             v5.8h, v5.8h, #6
        shl             v6.8h, v6.8h, #6
        shl             v7.8h, v7.8h, #6
        stnp            q0, q1, [x0, #0]
        stnp            q2, q3, [x0, #32]
        stnp            q4, q5, [x0, #64]
        stnp            q6, q7, [x0, #96]
        add             x0, x0, #128
        subs            w2, w2, #64
        b.ge            100b
        adds            w2, w2, #64
10:
        subs            w2, w2, #32
        b.lt            12f
11:
        ldp             q0, q1, [x1, #0]
        ldp             q2, q3, [x1, #32]
        add             x1, x1, #64
        shl             v0.8h, v0.8h, #6
        shl             v1.8h, v1.8h, #6
        shl             v2.8h, v2.8h, #6
        shl             v3.8h, v3.8h, #6
        stp             q0, q1, [x0, #0]
        stp             q2, q3, [x0, #32]
        add             x0, x0, #64
        subs            w2, w2, #32
        b.ge            11b
12:
        adds            w2, w2, #32
        cmp             w2, #8
        b.lt            3f
13:
        ldr             q0, [x1], #16
        shl             v0.8h, v0.8h, #6
        sub             w2, w2, #8
        str             q0, [x0], #16
        cmp             w2, #8
        b.ge            13b
        b               3f

        // Generic shift path (P012 / P016 / other bit depths)
50:
        dup             v16.8h, w3
        cmp             w2, #640
        b.lt            51f
        subs            w2, w2, #64
500:
        ldp             q0, q1, [x1, #0]
        ldp             q2, q3, [x1, #32]
        ldp             q4, q5, [x1, #64]
        ldp             q6, q7, [x1, #96]
        add             x1, x1, #128
        ushl            v0.8h, v0.8h, v16.8h
        ushl            v1.8h, v1.8h, v16.8h
        ushl            v2.8h, v2.8h, v16.8h
        ushl            v3.8h, v3.8h, v16.8h
        ushl            v4.8h, v4.8h, v16.8h
        ushl            v5.8h, v5.8h, v16.8h
        ushl            v6.8h, v6.8h, v16.8h
        ushl            v7.8h, v7.8h, v16.8h
        stnp            q0, q1, [x0, #0]
        stnp            q2, q3, [x0, #32]
        stnp            q4, q5, [x0, #64]
        stnp            q6, q7, [x0, #96]
        add             x0, x0, #128
        subs            w2, w2, #64
        b.ge            500b
        adds            w2, w2, #64
51:
        subs            w2, w2, #32
        b.lt            2f
1:
        ldp             q0, q1, [x1, #0]
        ldp             q2, q3, [x1, #32]
        add             x1, x1, #64
        ushl            v0.8h, v0.8h, v16.8h
        ushl            v1.8h, v1.8h, v16.8h
        ushl            v2.8h, v2.8h, v16.8h
        ushl            v3.8h, v3.8h, v16.8h
        stp             q0, q1, [x0, #0]
        stp             q2, q3, [x0, #32]
        add             x0, x0, #64
        subs            w2, w2, #32
        b.ge            1b
2:
        adds            w2, w2, #32
        cmp             w2, #8
        b.lt            3f
20:
        ldr             q0, [x1], #16
        ushl            v0.8h, v0.8h, v16.8h
        sub             w2, w2, #8
        str             q0, [x0], #16
        cmp             w2, #8
        b.ge            20b
3:
        cbz             w2, 4f
30:
        ldrh            w4, [x1], #2
        lsl             w4, w4, w3
        strh            w4, [x0], #2
        subs            w2, w2, #1
        b.gt            30b
4:
        ret
endfunc

// void ff_p010_interleave_uv_neon(uint16_t *dst, const uint16_t *srcU,
//                                 const uint16_t *srcV, int cw, int shiftU, int shiftV)
function ff_p010_interleave_uv_neon, export=1
        cmp             w3, #0
        b.le            4f
        cmp             w4, #6
        b.ne            50f
        cmp             w5, #6
        b.ne            50f

        // Fast immediate shl #6 path (P010LE): 32 UV pairs = 128B cache line/iter
        cmp             w3, #320
        b.lt            10f
        subs            w3, w3, #32
100:
        ldp             q0, q2,   [x1, #0]
        ldp             q16, q18, [x1, #32]
        ldp             q1, q3,   [x2, #0]
        ldp             q17, q19, [x2, #32]
        add             x1, x1, #64
        add             x2, x2, #64
        shl             v0.8h,  v0.8h,  #6
        shl             v1.8h,  v1.8h,  #6
        shl             v2.8h,  v2.8h,  #6
        shl             v3.8h,  v3.8h,  #6
        shl             v16.8h, v16.8h, #6
        shl             v17.8h, v17.8h, #6
        shl             v18.8h, v18.8h, #6
        shl             v19.8h, v19.8h, #6
        zip1            v4.8h,  v0.8h,  v1.8h
        zip2            v5.8h,  v0.8h,  v1.8h
        zip1            v6.8h,  v2.8h,  v3.8h
        zip2            v7.8h,  v2.8h,  v3.8h
        zip1            v20.8h, v16.8h, v17.8h
        zip2            v21.8h, v16.8h, v17.8h
        zip1            v22.8h, v18.8h, v19.8h
        zip2            v23.8h, v18.8h, v19.8h
        stnp            q4,  q5,  [x0, #0]
        stnp            q6,  q7,  [x0, #32]
        stnp            q20, q21, [x0, #64]
        stnp            q22, q23, [x0, #96]
        add             x0, x0, #128
        subs            w3, w3, #32
        b.ge            100b
        adds            w3, w3, #32
10:
        subs            w3, w3, #16
        b.lt            12f
11:
        ldp             q0, q2, [x1], #32
        ldp             q1, q3, [x2], #32
        shl             v0.8h, v0.8h, #6
        shl             v1.8h, v1.8h, #6
        shl             v2.8h, v2.8h, #6
        shl             v3.8h, v3.8h, #6
        zip1            v4.8h, v0.8h, v1.8h
        zip2            v5.8h, v0.8h, v1.8h
        zip1            v6.8h, v2.8h, v3.8h
        zip2            v7.8h, v2.8h, v3.8h
        stp             q4, q5, [x0, #0]
        stp             q6, q7, [x0, #32]
        add             x0, x0, #64
        subs            w3, w3, #16
        b.ge            11b
12:
        adds            w3, w3, #16
        cmp             w3, #8
        b.lt            3f
        ldr             q0, [x1], #16
        ldr             q1, [x2], #16
        shl             v0.8h, v0.8h, #6
        shl             v1.8h, v1.8h, #6
        zip1            v4.8h, v0.8h, v1.8h
        zip2            v5.8h, v0.8h, v1.8h
        sub             w3, w3, #8
        stp             q4, q5, [x0], #32
        b               3f

        // Generic shiftU/shiftV path
50:
        dup             v16.8h, w4
        dup             v17.8h, w5
        cmp             w3, #320
        b.lt            51f
        subs            w3, w3, #32
500:
        ldp             q0, q2,   [x1, #0]
        ldp             q18, q20, [x1, #32]
        ldp             q1, q3,   [x2, #0]
        ldp             q19, q21, [x2, #32]
        add             x1, x1, #64
        add             x2, x2, #64
        ushl            v0.8h,  v0.8h,  v16.8h
        ushl            v1.8h,  v1.8h,  v17.8h
        ushl            v2.8h,  v2.8h,  v16.8h
        ushl            v3.8h,  v3.8h,  v17.8h
        ushl            v18.8h, v18.8h, v16.8h
        ushl            v19.8h, v19.8h, v17.8h
        ushl            v20.8h, v20.8h, v16.8h
        ushl            v21.8h, v21.8h, v17.8h
        zip1            v4.8h,  v0.8h,  v1.8h
        zip2            v5.8h,  v0.8h,  v1.8h
        zip1            v6.8h,  v2.8h,  v3.8h
        zip2            v7.8h,  v2.8h,  v3.8h
        zip1            v22.8h, v18.8h, v19.8h
        zip2            v23.8h, v18.8h, v19.8h
        zip1            v24.8h, v20.8h, v21.8h
        zip2            v25.8h, v20.8h, v21.8h
        stnp            q4,  q5,  [x0, #0]
        stnp            q6,  q7,  [x0, #32]
        stnp            q22, q23, [x0, #64]
        stnp            q24, q25, [x0, #96]
        add             x0, x0, #128
        subs            w3, w3, #32
        b.ge            500b
        adds            w3, w3, #32
51:
        subs            w3, w3, #16
        b.lt            2f
1:
        ldp             q0, q2, [x1], #32
        ldp             q1, q3, [x2], #32
        ushl            v0.8h, v0.8h, v16.8h
        ushl            v1.8h, v1.8h, v17.8h
        ushl            v2.8h, v2.8h, v16.8h
        ushl            v3.8h, v3.8h, v17.8h
        zip1            v4.8h, v0.8h, v1.8h
        zip2            v5.8h, v0.8h, v1.8h
        zip1            v6.8h, v2.8h, v3.8h
        zip2            v7.8h, v2.8h, v3.8h
        stp             q4, q5, [x0, #0]
        stp             q6, q7, [x0, #32]
        add             x0, x0, #64
        subs            w3, w3, #16
        b.ge            1b
2:
        adds            w3, w3, #16
        cmp             w3, #8
        b.lt            3f
        ldr             q0, [x1], #16
        ldr             q1, [x2], #16
        ushl            v0.8h, v0.8h, v16.8h
        ushl            v1.8h, v1.8h, v17.8h
        zip1            v4.8h, v0.8h, v1.8h
        zip2            v5.8h, v0.8h, v1.8h
        sub             w3, w3, #8
        stp             q4, q5, [x0], #32
3:
        cbz             w3, 4f
30:
        ldrh            w6, [x1], #2
        ldrh            w7, [x2], #2
        lsl             w6, w6, w4
        lsl             w7, w7, w5
        strh            w6, [x0], #2
        strh            w7, [x0], #2
        subs            w3, w3, #1
        b.gt            30b
4:
        ret
endfunc
