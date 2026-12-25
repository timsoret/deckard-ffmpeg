/*
 * Copyright (c) 2016 Clément Bœsch <clement stupeflix.com>
 * Copyright (c) 2019-2021 Sebastian Pop <spop@amazon.com>
 * Copyright (c) 2022 Jonathan Swinney <jswinney@amazon.com>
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

/*
;-----------------------------------------------------------------------------
; horizontal line scaling
;
; void hscale<source_width>to<intermediate_nbits>_<filterSize>_<opt>
;                               (SwsInternal *c, int{16,32}_t *dst,
;                                int dstW, const uint{8,16}_t *src,
;                                const int16_t *filter,
;                                const int32_t *filterPos, int filterSize);
;
; Scale one horizontal line. Input is either 8-bit width or 16-bit width
; ($source_width can be either 8, 9, 10 or 16, difference is whether we have to
; downscale before multiplying). Filter is 14 bits. Output is either 15 bits
; (in int16_t) or 19 bits (in int32_t), as given in $intermediate_nbits. Each
; output pixel is generated from $filterSize input pixels, the position of
; the first pixel is given in filterPos[nOutputPixel].
;----------------------------------------------------------------------------- */

function ff_hscale8to15_X8_neon, export=1
        sbfiz           x7, x6, #1, #32             // filterSize*2 (*2 because int16)
1:      ldr             w8, [x5], #4                // filterPos[idx]
        ldr             w0, [x5], #4                // filterPos[idx + 1]
        ldr             w11, [x5], #4               // filterPos[idx + 2]
        ldr             w9, [x5], #4                // filterPos[idx + 3]
        mov             x16, x4                     // filter0 = filter
        add             x12, x16, x7                // filter1 = filter0 + filterSize*2
        add             x13, x12, x7                // filter2 = filter1 + filterSize*2
        add             x4, x13, x7                 // filter3 = filter2 + filterSize*2
        movi            v0.16b, #0                  // val sum part 1 (for dst[0])
        movi            v1.16b, #0                  // val sum part 2 (for dst[1])
        movi            v2.16b, #0                  // val sum part 3 (for dst[2])
        movi            v3.16b, #0                  // val sum part 4 (for dst[3])
        add             x17, x3, w8, uxtw           // srcp + filterPos[0]
        add             x8,  x3, w0, uxtw           // srcp + filterPos[1]
        add             x0, x3, w11, uxtw           // srcp + filterPos[2]
        add             x11, x3, w9, uxtw           // srcp + filterPos[3]
        mov             w15, w6                     // filterSize counter
2:      ld1             {v4.8b}, [x17], #8          // srcp[filterPos[0] + {0..7}]
        ld1             {v5.8h}, [x16], #16         // load 8x16-bit filter values, part 1
        ld1             {v6.8b}, [x8], #8           // srcp[filterPos[1] + {0..7}]
        ld1             {v7.8h}, [x12], #16         // load 8x16-bit at filter+filterSize
        uxtl            v4.8h, v4.8b                // unpack part 1 to 16-bit
        smlal           v0.4s, v4.4h, v5.4h         // v0 accumulates srcp[filterPos[0] + {0..3}] * filter[{0..3}]
        smlal2          v0.4s, v4.8h, v5.8h         // v0 accumulates srcp[filterPos[0] + {4..7}] * filter[{4..7}]
        ld1             {v16.8b}, [x0], #8          // srcp[filterPos[2] + {0..7}]
        ld1             {v17.8h}, [x13], #16        // load 8x16-bit at filter+2*filterSize
        uxtl            v6.8h, v6.8b                // unpack part 2 to 16-bit
        smlal           v1.4s, v6.4h, v7.4h         // v1 accumulates srcp[filterPos[1] + {0..3}] * filter[{0..3}]
        uxtl            v16.8h, v16.8b              // unpack part 3 to 16-bit
        smlal           v2.4s, v16.4h, v17.4h       // v2 accumulates srcp[filterPos[2] + {0..3}] * filter[{0..3}]
        smlal2          v2.4s, v16.8h, v17.8h       // v2 accumulates srcp[filterPos[2] + {4..7}] * filter[{4..7}]
        ld1             {v18.8b}, [x11], #8         // srcp[filterPos[3] + {0..7}]
        smlal2          v1.4s, v6.8h, v7.8h         // v1 accumulates srcp[filterPos[1] + {4..7}] * filter[{4..7}]
        ld1             {v19.8h}, [x4], #16         // load 8x16-bit at filter+3*filterSize
        subs            w15, w15, #8                // j -= 8: processed 8/filterSize
        uxtl            v18.8h, v18.8b              // unpack part 4 to 16-bit
        smlal           v3.4s, v18.4h, v19.4h       // v3 accumulates srcp[filterPos[3] + {0..3}] * filter[{0..3}]
        smlal2          v3.4s, v18.8h, v19.8h       // v3 accumulates srcp[filterPos[3] + {4..7}] * filter[{4..7}]
        b.gt            2b                          // inner loop if filterSize not consumed completely
        addp            v0.4s, v0.4s, v1.4s         // part01 horizontal pair adding
        addp            v2.4s, v2.4s, v3.4s         // part23 horizontal pair adding
        addp            v0.4s, v0.4s, v2.4s         // part0123 horizontal pair adding
        subs            w2, w2, #4                  // dstW -= 4
        sqshrn          v0.4h, v0.4s, #7            // shift and clip the 2x16-bit final values
        st1             {v0.4h}, [x1], #8           // write to destination part0123
        b.gt            1b                          // loop until end of line
        ret
endfunc

function ff_hscale8to15_X4_neon, export=1
// x0  SwsInternal *c (not used)
// x1  int16_t *dst
// w2  int dstW
// x3  const uint8_t *src
// x4  const int16_t *filter
// x5  const int32_t *filterPos
// w6  int filterSize

// This function for filter sizes that are 4 mod 8. In other words, anything that's 0 mod 4 but not
// 0 mod 8. It also assumes that dstW is 0 mod 4.

        lsl             w7, w6, #1                  // w7 = filterSize * 2
1:
        ldp             w8, w9,  [x5]               // filterPos[idx + 0], [idx + 1]
        ldp             w10, w11, [x5, #8]          // filterPos[idx + 2], [idx + 3]

        movi            v16.16b, #0                 // initialize accumulator for idx + 0
        movi            v17.16b, #0                 // initialize accumulator for idx + 1
        movi            v18.16b, #0                 // initialize accumulator for idx + 2
        movi            v19.16b, #0                 // initialize accumulator for idx + 3

        mov             x12, x4                     // filter pointer for idx + 0
        add             x13, x4, x7                 // filter pointer for idx + 1
        add             x8, x3, w8, uxtw            // srcp + filterPos[idx + 0]
        add             x9, x3, w9, uxtw            // srcp + filterPos[idx + 1]

        add             x14, x13, x7                // filter pointer for idx + 2
        add             x10, x3, w10, uxtw          // srcp + filterPos[idx + 2]
        add             x11, x3, w11, uxtw          // srcp + filterPos[idx + 3]

        mov             w0, w6                      // copy filterSize to a temp register, w0
        add             x5, x5, #16                 // advance the filterPos pointer
        add             x15, x14, x7                // filter pointer for idx + 3
        mov             x16, xzr                    // temp register for offsetting filter pointers

2:
        // This section loops over 8-wide chunks of filter size
        ldr             d4, [x8], #8                // load 8 bytes from srcp for idx + 0
        ldr             q0, [x12, x16]              // load 8 values, 16 bytes from filter for idx + 0

        ldr             d5, [x9], #8                // load 8 bytes from srcp for idx + 1
        ldr             q1, [x13, x16]              // load 8 values, 16 bytes from filter for idx + 1

        uxtl            v4.8h, v4.8b                // unsigned extend long for idx + 0
        uxtl            v5.8h, v5.8b                // unsigned extend long for idx + 1

        ldr             d6, [x10], #8               // load 8 bytes from srcp for idx + 2
        ldr             q2, [x14, x16]              // load 8 values, 16 bytes from filter for idx + 2

        smlal           v16.4s, v0.4h, v4.4h        // val += src[srcPos + j + 0..3] * filter[fs * i + j + 0..3], idx + 0
        smlal           v17.4s, v1.4h, v5.4h        // val += src[srcPos + j + 0..3] * filter[fs * i + j + 0..3], idx + 1

        ldr             d7, [x11], #8               // load 8 bytes from srcp for idx + 3
        ldr             q3, [x15, x16]              // load 8 values, 16 bytes from filter for idx + 3

        sub             w0, w0, #8                  // decrement the remaining filterSize counter
        smlal2          v16.4s, v0.8h, v4.8h        // val += src[srcPos + j + 4..7] * filter[fs * i + j + 4..7], idx + 0
        smlal2          v17.4s, v1.8h, v5.8h        // val += src[srcPos + j + 4..7] * filter[fs * i + j + 4..7], idx + 1
        uxtl            v6.8h, v6.8b                // unsigned extend long for idx + 2
        uxtl            v7.8h, v7.8b                // unsigned extend long for idx + 3
        smlal           v18.4s, v2.4h, v6.4h        // val += src[srcPos + j + 0..3] * filter[fs * i + j + 0..3], idx + 2
        smlal           v19.4s, v3.4h, v7.4h        // val += src[srcPos + j + 0..3] * filter[fs * i + j + 0..3], idx + 3

        cmp             w0, #8                      // are there at least 8 more elements in filter to consume?
        add             x16, x16, #16               // advance the offsetting register for filter values

        smlal2          v18.4s, v2.8h, v6.8h        // val += src[srcPos + j + 4..7] * filter[fs * i + j + 4..7], idx + 2
        smlal2          v19.4s, v3.8h, v7.8h        // val += src[srcPos + j + 4..7] * filter[fs * i + j + 4..7], idx + 3

        b.ge            2b                          // branch back to inner loop

        // complete the remaining 4 filter elements
        sub             x17, x7, #8                 // calculate the offset of the filter pointer for the remaining 4 elements

        ldr             s4, [x8]                    // load 4 bytes from srcp for idx + 0
        ldr             d0, [x12, x17]              // load 4 values, 8 bytes from filter for idx + 0
        ldr             s5, [x9]                    // load 4 bytes from srcp for idx + 1
        ldr             d1, [x13, x17]              // load 4 values, 8 bytes from filter for idx + 1

        uxtl            v4.8h, v4.8b                // unsigned extend long for idx + 0
        uxtl            v5.8h, v5.8b                // unsigned extend long for idx + 1

        ldr             s6, [x10]                   // load 4 bytes from srcp for idx + 2
        ldr             d2, [x14, x17]              // load 4 values, 8 bytes from filter for idx + 2
        smlal           v16.4s, v0.4h, v4.4h        // val += src[srcPos + j + 0..3] * filter[fs * i + j + 0..3], idx + 0
        smlal           v17.4s, v1.4h, v5.4h        // val += src[srcPos + j + 0..3] * filter[fs * i + j + 0..3], idx + 1
        ldr             s7, [x11]                   // load 4 bytes from srcp for idx + 3
        ldr             d3, [x15, x17]              // load 4 values, 8 bytes from filter for idx + 3

        uxtl            v6.8h, v6.8b                // unsigned extend long for idx + 2
        uxtl            v7.8h, v7.8b                // unsigned extend long for idx + 3
        addp            v16.4s, v16.4s, v17.4s      // horizontal pair adding for idx 0,1
        smlal           v18.4s, v2.4h, v6.4h        // val += src[srcPos + j + 0..3] * filter[fs * i + j + 0..3], idx + 2
        smlal           v19.4s, v3.4h, v7.4h        // val += src[srcPos + j + 0..3] * filter[fs * i + j + 0..3], idx + 3

        addp            v18.4s, v18.4s, v19.4s      // horizontal pair adding for idx 2,3
        addp            v16.4s, v16.4s, v18.4s      // final horizontal pair adding producing one vector with results for idx = 0..3

        subs            w2, w2, #4                  // dstW -= 4
        sqshrn          v0.4h, v16.4s, #7           // shift and clip the 2x16-bit final values
        st1             {v0.4h}, [x1], #8           // write to destination idx 0..3
        add             x4, x4, x7, lsl #2          // filter += (filterSize*2) * 4
        b.gt            1b                          // loop until end of line
        ret
endfunc

function ff_hscale8to15_4_neon, export=1
// x0  SwsInternal *c (not used)
// x1  int16_t *dst
// w2  int dstW
// x3  const uint8_t *src
// x4  const int16_t *filter
// x5  const int32_t *filterPos
// w6  int filterSize

        cmp             w2, #16
        b.lt            2f

        ldp             w8,  w9,  [x5]
        ldp             w10, w11, [x5, #8]
        ldp             w12, w13, [x5, #16]
        ldp             w14, w15, [x5, #24]
        add             x5, x5, #32
        ldp             q28, q29, [x4], #32
        ldp             q30, q31, [x4], #32

        ldr             s0, [x3, w8,  uxtw]
        ldr             s1, [x3, w9,  uxtw]
        ldr             s2, [x3, w10, uxtw]
        ldr             s3, [x3, w11, uxtw]
        ldr             s4, [x3, w12, uxtw]
        ldr             s5, [x3, w13, uxtw]
        ldr             s6, [x3, w14, uxtw]
        ldr             s7, [x3, w15, uxtw]
1:
        ins             v0.s[1], v1.s[0]
        ins             v2.s[1], v3.s[0]
        ins             v4.s[1], v5.s[0]
        ins             v6.s[1], v7.s[0]
        uxtl            v0.8h, v0.8b
        uxtl            v2.8h, v2.8b
        uxtl            v4.8h, v4.8b
        uxtl            v6.8h, v6.8b

        smull           v20.4s, v0.4h, v28.4h
        smull2          v21.4s, v0.8h, v28.8h
        ldp             w8,  w9,  [x5]
        smull           v22.4s, v2.4h, v29.4h
        smull2          v23.4s, v2.8h, v29.8h
        ldp             w10, w11, [x5, #8]
        smull           v24.4s, v4.4h, v30.4h
        smull2          v25.4s, v4.8h, v30.8h
        ldp             w12, w13, [x5, #16]
        smull           v26.4s, v6.4h, v31.4h
        smull2          v27.4s, v6.8h, v31.8h
        ldp             w14, w15, [x5, #24]
        sub             w2, w2, #8
        add             x5, x5, #32

        ldp             q28, q29, [x4], #32
        ldp             q30, q31, [x4], #32

        addp            v20.4s, v20.4s, v21.4s
        ldr             s0, [x3, w8,  uxtw]
        addp            v22.4s, v22.4s, v23.4s
        ldr             s1, [x3, w9,  uxtw]
        addp            v24.4s, v24.4s, v25.4s
        ldr             s2, [x3, w10, uxtw]
        addp            v26.4s, v26.4s, v27.4s
        ldr             s3, [x3, w11, uxtw]
        addp            v20.4s, v20.4s, v22.4s
        ldr             s4, [x3, w12, uxtw]
        addp            v21.4s, v24.4s, v26.4s
        ldr             s5, [x3, w13, uxtw]
        cmp             w2, #16
        sqshrn          v20.4h, v20.4s, #7
        ldr             s6, [x3, w14, uxtw]
        sqshrn2         v20.8h, v21.4s, #7
        ldr             s7, [x3, w15, uxtw]
        str             q20, [x1], #16
        b.ge            1b

        ins             v0.s[1], v1.s[0]
        ins             v2.s[1], v3.s[0]
        ins             v4.s[1], v5.s[0]
        ins             v6.s[1], v7.s[0]
        uxtl            v0.8h, v0.8b
        uxtl            v2.8h, v2.8b
        uxtl            v4.8h, v4.8b
        uxtl            v6.8h, v6.8b
        smull           v20.4s, v0.4h, v28.4h
        smull2          v21.4s, v0.8h, v28.8h
        smull           v22.4s, v2.4h, v29.4h
        smull2          v23.4s, v2.8h, v29.8h
        smull           v24.4s, v4.4h, v30.4h
        smull2          v25.4s, v4.8h, v30.8h
        smull           v26.4s, v6.4h, v31.4h
        smull2          v27.4s, v6.8h, v31.8h
        subs            w2, w2, #8
        addp            v20.4s, v20.4s, v21.4s
        addp            v22.4s, v22.4s, v23.4s
        addp            v24.4s, v24.4s, v25.4s
        addp            v26.4s, v26.4s, v27.4s
        addp            v0.4s,  v20.4s, v22.4s
        addp            v1.4s,  v24.4s, v26.4s
        sqshrn          v0.4h,  v0.4s,  #7
        sqshrn2         v0.8h,  v1.4s,  #7
        str             q0, [x1], #16
        cbnz            w2, 2f
        ret

2:
        cbz             w2, 3f
20:
        ldr             w8, [x5], #4
        ldr             s5, [x3, w8, uxtw]
        ldr             d6, [x4], #8
        uxtl            v5.8h, v5.8b
        smull           v0.4s, v5.4h, v6.4h
        addv            s0, v0.4s
        sqshrn          h0, s0, #7
        str             h0, [x1], #2
        subs            w2, w2, #1
        b.gt            20b
3:
        ret
endfunc

function ff_hscale8to19_4_neon, export=1
        mov             w7, #0xffff
        movk            w7, #7, lsl #16             // (1 << 19) - 1
        dup             v18.4s, w7

        cmp             w2, #16
        b.lt            2f

        ldp             w8,  w9,  [x5]
        ldp             w10, w11, [x5, #8]
        ldp             w12, w13, [x5, #16]
        ldp             w14, w15, [x5, #24]
        add             x5, x5, #32
        ldp             q28, q29, [x4], #32
        ldp             q30, q31, [x4], #32

        ldr             s0, [x3, w8,  uxtw]
        ldr             s1, [x3, w9,  uxtw]
        ldr             s2, [x3, w10, uxtw]
        ldr             s3, [x3, w11, uxtw]
        ldr             s4, [x3, w12, uxtw]
        ldr             s5, [x3, w13, uxtw]
        ldr             s6, [x3, w14, uxtw]
        ldr             s7, [x3, w15, uxtw]
1:
        ins             v0.s[1], v1.s[0]
        ins             v2.s[1], v3.s[0]
        ins             v4.s[1], v5.s[0]
        ins             v6.s[1], v7.s[0]
        uxtl            v0.8h, v0.8b
        uxtl            v2.8h, v2.8b
        uxtl            v4.8h, v4.8b
        uxtl            v6.8h, v6.8b

        smull           v20.4s, v0.4h, v28.4h
        smull2          v21.4s, v0.8h, v28.8h
        ldp             w8,  w9,  [x5]
        smull           v22.4s, v2.4h, v29.4h
        smull2          v23.4s, v2.8h, v29.8h
        ldp             w10, w11, [x5, #8]
        smull           v24.4s, v4.4h, v30.4h
        smull2          v25.4s, v4.8h, v30.8h
        ldp             w12, w13, [x5, #16]
        smull           v26.4s, v6.4h, v31.4h
        smull2          v27.4s, v6.8h, v31.8h
        ldp             w14, w15, [x5, #24]
        sub             w2, w2, #8
        add             x5, x5, #32

        ldp             q28, q29, [x4], #32
        ldp             q30, q31, [x4], #32

        addp            v20.4s, v20.4s, v21.4s
        ldr             s0, [x3, w8,  uxtw]
        addp            v22.4s, v22.4s, v23.4s
        ldr             s1, [x3, w9,  uxtw]
        addp            v24.4s, v24.4s, v25.4s
        ldr             s2, [x3, w10, uxtw]
        addp            v26.4s, v26.4s, v27.4s
        ldr             s3, [x3, w11, uxtw]
        addp            v20.4s, v20.4s, v22.4s
        ldr             s4, [x3, w12, uxtw]
        addp            v21.4s, v24.4s, v26.4s
        ldr             s5, [x3, w13, uxtw]
        cmp             w2, #16
        sshr            v20.4s, v20.4s, #3
        ldr             s6, [x3, w14, uxtw]
        sshr            v21.4s, v21.4s, #3
        ldr             s7, [x3, w15, uxtw]
        smin            v20.4s, v20.4s, v18.4s
        smin            v21.4s, v21.4s, v18.4s
        stp             q20, q21, [x1], #32
        b.ge            1b

        ins             v0.s[1], v1.s[0]
        ins             v2.s[1], v3.s[0]
        ins             v4.s[1], v5.s[0]
        ins             v6.s[1], v7.s[0]
        uxtl            v0.8h, v0.8b
        uxtl            v2.8h, v2.8b
        uxtl            v4.8h, v4.8b
        uxtl            v6.8h, v6.8b
        smull           v20.4s, v0.4h, v28.4h
        smull2          v21.4s, v0.8h, v28.8h
        smull           v22.4s, v2.4h, v29.4h
        smull2          v23.4s, v2.8h, v29.8h
        smull           v24.4s, v4.4h, v30.4h
        smull2          v25.4s, v4.8h, v30.8h
        smull           v26.4s, v6.4h, v31.4h
        smull2          v27.4s, v6.8h, v31.8h
        subs            w2, w2, #8
        addp            v20.4s, v20.4s, v21.4s
        addp            v22.4s, v22.4s, v23.4s
        addp            v24.4s, v24.4s, v25.4s
        addp            v26.4s, v26.4s, v27.4s
        addp            v0.4s,  v20.4s, v22.4s
        addp            v1.4s,  v24.4s, v26.4s
        sshr            v0.4s,  v0.4s,  #3
        sshr            v1.4s,  v1.4s,  #3
        smin            v0.4s,  v0.4s,  v18.4s
        smin            v1.4s,  v1.4s,  v18.4s
        stp             q0, q1, [x1], #32
        cbnz            w2, 2f
        ret

2:
        cbz             w2, 3f
20:
        ldr             w8, [x5], #4
        ldr             s0, [x3, w8, uxtw]
        ldr             d31, [x4], #8
        uxtl            v0.8h, v0.8b
        smull           v5.4s, v0.4h, v31.4h
        addv            s0, v5.4s
        sshr            v0.4s, v0.4s, #3
        smin            v0.4s, v0.4s, v18.4s
        str             s0, [x1], #4
        subs            w2, w2, #1
        b.gt            20b
3:
        ret
endfunc

function ff_hscale8to19_X8_neon, export=1
        movi            v20.4s, #1
        movi            v17.4s, #1
        shl             v20.4s, v20.4s, #19
        sub             v20.4s, v20.4s, v17.4s

        sbfiz           x7, x6, #1, #32             // filterSize*2 (*2 because int16)
1:
        mov             x16, x4                     // filter0 = filter
        ldr             w8, [x5], #4                // filterPos[idx]
        add             x12, x16, x7                // filter1 = filter0 + filterSize*2
        ldr             w0, [x5], #4                // filterPos[idx + 1]
        add             x13, x12, x7                // filter2 = filter1 + filterSize*2
        ldr             w11, [x5], #4               // filterPos[idx + 2]
        add             x4, x13, x7                 // filter3 = filter2 + filterSize*2
        ldr             w9, [x5], #4                // filterPos[idx + 3]
        movi            v0.16b, #0                  // val sum part 1 (for dst[0])
        movi            v1.16b, #0                  // val sum part 2 (for dst[1])
        movi            v2.16b, #0                  // val sum part 3 (for dst[2])
        movi            v3.16b, #0                  // val sum part 4 (for dst[3])
        add             x17, x3, w8, uxtw           // srcp + filterPos[0]
        add             x8,  x3, w0, uxtw           // srcp + filterPos[1]
        add             x0, x3, w11, uxtw           // srcp + filterPos[2]
        add             x11, x3, w9, uxtw           // srcp + filterPos[3]
        mov             w15, w6                     // filterSize counter
2:      ld1             {v4.8b}, [x17], #8          // srcp[filterPos[0] + {0..7}]
        ld1             {v5.8h}, [x16], #16         // load 8x16-bit filter values, part 1
        uxtl            v4.8h, v4.8b                // unpack part 1 to 16-bit
        smlal           v0.4s, v4.4h, v5.4h         // v0 accumulates srcp[filterPos[0] + {0..3}] * filter[{0..3}]
        ld1             {v6.8b}, [x8], #8           // srcp[filterPos[1] + {0..7}]
        smlal2          v0.4s, v4.8h, v5.8h         // v0 accumulates srcp[filterPos[0] + {4..7}] * filter[{4..7}]
        ld1             {v7.8h}, [x12], #16         // load 8x16-bit at filter+filterSize
        ld1             {v16.8b}, [x0], #8          // srcp[filterPos[2] + {0..7}]
        uxtl            v6.8h, v6.8b                // unpack part 2 to 16-bit
        ld1             {v17.8h}, [x13], #16        // load 8x16-bit at filter+2*filterSize
        uxtl            v16.8h, v16.8b              // unpack part 3 to 16-bit
        smlal           v1.4s, v6.4h, v7.4h         // v1 accumulates srcp[filterPos[1] + {0..3}] * filter[{0..3}]
        ld1             {v18.8b}, [x11], #8         // srcp[filterPos[3] + {0..7}]
        smlal           v2.4s, v16.4h, v17.4h       // v2 accumulates srcp[filterPos[2] + {0..3}] * filter[{0..3}]
        ld1             {v19.8h}, [x4], #16         // load 8x16-bit at filter+3*filterSize
        smlal2          v2.4s, v16.8h, v17.8h       // v2 accumulates srcp[filterPos[2] + {4..7}] * filter[{4..7}]
        uxtl            v18.8h, v18.8b              // unpack part 4 to 16-bit
        smlal2          v1.4s, v6.8h, v7.8h         // v1 accumulates srcp[filterPos[1] + {4..7}] * filter[{4..7}]
        smlal           v3.4s, v18.4h, v19.4h       // v3 accumulates srcp[filterPos[3] + {0..3}] * filter[{0..3}]
        subs            w15, w15, #8                // j -= 8: processed 8/filterSize
        smlal2          v3.4s, v18.8h, v19.8h       // v3 accumulates srcp[filterPos[3] + {4..7}] * filter[{4..7}]
        b.gt            2b                          // inner loop if filterSize not consumed completely
        addp            v0.4s, v0.4s, v1.4s         // part01 horizontal pair adding
        addp            v2.4s, v2.4s, v3.4s         // part23 horizontal pair adding
        addp            v0.4s, v0.4s, v2.4s         // part0123 horizontal pair adding
        subs            w2, w2, #4                  // dstW -= 4
        sshr            v0.4s, v0.4s, #3            // shift and clip the 2x16-bit final values
        smin            v0.4s, v0.4s, v20.4s
        st1             {v0.4s}, [x1], #16           // write to destination part0123
        b.gt            1b                          // loop until end of line
        ret
endfunc

function ff_hscale8to19_X4_neon, export=1
        // x0  SwsInternal *c (not used)
        // x1  int16_t *dst
        // w2  int dstW
        // x3  const uint8_t *src
        // x4  const int16_t *filter
        // x5  const int32_t *filterPos
        // w6  int filterSize

        movi            v20.4s, #1
        movi            v17.4s, #1
        shl             v20.4s, v20.4s, #19
        sub             v20.4s, v20.4s, v17.4s

        lsl             w7, w6, #1
1:
        ldp             w8, w9, [x5]
        ldp             w10, w11, [x5, #8]

        movi            v16.16b, #0                 // initialize accumulator for idx + 0
        movi            v17.16b, #0                 // initialize accumulator for idx + 1
        movi            v18.16b, #0                 // initialize accumulator for idx + 2
        movi            v19.16b, #0                 // initialize accumulator for idx + 3

        mov             x12, x4                     // filter + 0
        add             x13, x4, x7                 // filter + 1
        add             x8, x3, w8, uxtw            // srcp + filterPos 0
        add             x14, x13, x7                // filter + 2
        add             x9, x3, w9, uxtw            // srcp + filterPos 1
        add             x15, x14, x7                // filter + 3
        add             x10, x3, w10, uxtw          // srcp + filterPos 2
        mov             w0, w6                      // save the filterSize to temporary variable
        add             x11, x3, w11, uxtw          // srcp + filterPos 3
        add             x5, x5, #16                 // advance filter position
        mov             x16, xzr                    // clear the register x16 used for offsetting the filter values

2:
        ldr             d4, [x8], #8                // load src values for idx 0
        ldr             q31, [x12, x16]             // load filter values for idx 0
        uxtl            v4.8h, v4.8b                // extend type to match the filter' size
        ldr             d5, [x9], #8                // load src values for idx 1
        smlal           v16.4s, v4.4h, v31.4h       // multiplication of lower half for idx 0
        uxtl            v5.8h, v5.8b                // extend type to match the filter' size
        ldr             q30, [x13, x16]             // load filter values for idx 1
        smlal2          v16.4s, v4.8h, v31.8h       // multiplication of upper half for idx 0
        ldr             d6, [x10], #8               // load src values for idx 2
        ldr             q29, [x14, x16]             // load filter values for idx 2
        smlal           v17.4s, v5.4h, v30.4h       // multiplication of lower half for idx 1
        ldr             d7, [x11], #8               // load src values for idx 3
        smlal2          v17.4s, v5.8h, v30.8h       // multiplication of upper half for idx 1
        uxtl            v6.8h, v6.8b                // extend tpye to matchi the filter's size
        ldr             q28, [x15, x16]             // load filter values for idx 3
        smlal           v18.4s, v6.4h, v29.4h       // multiplication of lower half for idx 2
        uxtl            v7.8h, v7.8b
        smlal2          v18.4s, v6.8h, v29.8h       // multiplication of upper half for idx 2
        sub             w0, w0, #8
        smlal           v19.4s, v7.4h, v28.4h       // multiplication of lower half for idx 3
        cmp             w0, #8
        smlal2          v19.4s, v7.8h, v28.8h       // multiplication of upper half for idx 3
        add             x16, x16, #16                // advance filter values indexing

        b.ge            2b


        // 4 iterations left

        sub             x17, x7, #8                 // step back to wrap up the filter pos for last 4 elements

        ldr             s4, [x8]                    // load src values for idx 0
        ldr             d31, [x12, x17]             // load filter values for idx 0
        uxtl            v4.8h, v4.8b                // extend type to match the filter' size
        ldr             s5, [x9]                    // load src values for idx 1
        smlal           v16.4s, v4.4h, v31.4h
        ldr             d30, [x13, x17]             // load filter values for idx 1
        uxtl            v5.8h, v5.8b                // extend type to match the filter' size
        ldr             s6, [x10]                   // load src values for idx 2
        smlal           v17.4s, v5.4h, v30.4h
        uxtl            v6.8h, v6.8b                // extend type to match the filter's size
        ldr             d29, [x14, x17]             // load filter values for idx 2
        ldr             s7, [x11]                   // load src values for idx 3
        addp            v16.4s, v16.4s, v17.4s
        uxtl            v7.8h, v7.8b
        ldr             d28, [x15, x17]             // load filter values for idx 3
        smlal           v18.4s, v6.4h, v29.4h
        smlal           v19.4s, v7.4h, v28.4h
        subs            w2, w2, #4
        addp            v18.4s, v18.4s, v19.4s
        addp            v16.4s, v16.4s, v18.4s
        sshr            v16.4s, v16.4s, #3
        smin            v16.4s, v16.4s, v20.4s

        st1             {v16.4s}, [x1], #16
        add             x4, x4, x7, lsl #2
        b.gt            1b
        ret
endfunc


.macro hscale_iter src, src2, filter, dst1, dst2
        uxtl            \src\().4s, \src\().4h
        sxtl            v19.4s, \filter\().4h
        mul             \dst1\().4s, \src\().4s, v19.4s
        uxtl            \src2\().4s, \src2\().4h
        sxtl2           \filter\().4s, \filter\().8h
        mul             \dst2\().4s, \src2\().4s, \filter\().4s
.endm

function ff_hscale16to15_4_neon_asm, export=1
        // w0               int shift
        // x1               int32_t *dst
        // w2               int dstW
        // x3               const uint8_t *src // treat it as uint16_t *src
        // x4               const uint16_t *filter
        // x5               const int32_t *filterPos
        // w6               int filterSize

        movi            v18.4s, #1
        movi            v17.4s, #1
        shl             v18.4s, v18.4s, #15
        sub             v18.4s, v18.4s, v17.4s      // max allowed value
        dup             v17.4s, w0                  // read shift
        neg             v17.4s, v17.4s              // negate it, so it can be used in sshl (effectively shift right)

        cmp             w2, #16
        b.lt            2f // move to last block

        ldp             w8, w9, [x5]                // filterPos[0], filterPos[1]
        ldp             w10, w11, [x5, #8]          // filterPos[2], filterPos[3]
        ldp             w12, w13, [x5, #16]         // filterPos[4], filterPos[5]
        ldp             w14, w15, [x5, #24]         // filterPos[6], filterPos[7]
        add             x5, x5, #32

        // shift all filterPos left by one, as uint16_t will be read
        ld1             {v28.8h, v29.8h, v30.8h, v31.8h}, [x4], #64 // filter[0..7]
        lsl             x8, x8, #1
        lsl             x9, x9, #1
        lsl             x10, x10, #1
        lsl             x11, x11, #1
        lsl             x12, x12, #1
        lsl             x13, x13, #1
        lsl             x14, x14, #1
        lsl             x15, x15, #1

        // load src with given offset
        ldr             d0, [x3, w8,  uxtw]
        ldr             d1, [x3, w9,  uxtw]
        ldr             d2, [x3, w10, uxtw]
        ldr             d3, [x3, w11, uxtw]
        ldr             d4, [x3, w12, uxtw]
        ldr             d5, [x3, w13, uxtw]
        ldr             d6, [x3, w14, uxtw]
        ldr             d7, [x3, w15, uxtw]

1:

        // load filterPositions into registers for next iteration

        hscale_iter     v0, v1, v28, v20, v21
        ldp             w8, w9, [x5]                // filterPos[0], filterPos[1]
        hscale_iter     v2, v3, v29, v22, v23
        ldp             w10, w11, [x5, #8]          // filterPos[2], filterPos[3]
        hscale_iter     v4, v5, v30, v24, v25
        ldp             w12, w13, [x5, #16]         // filterPos[4], filterPos[5]
        hscale_iter     v6, v7, v31, v26, v27
        ldp             w14, w15, [x5, #24]         // filterPos[6], filterPos[7]
        subs            w2, w2, #8
        add             x5, x5, #32

        ldp             q28, q29, [x4], #32 // filter[0..7]
        lsl             x8, x8, #1
        lsl             x9, x9, #1
        lsl             x10, x10, #1
        lsl             x11, x11, #1
        ldp             q30, q31, [x4], #32 // filter[0..7]
        lsl             x12, x12, #1
        lsl             x13, x13, #1
        lsl             x14, x14, #1
        lsl             x15, x15, #1

        addp            v20.4s, v20.4s, v21.4s
        ldr             d0, [x3, w8,  uxtw]
        addp            v22.4s, v22.4s, v23.4s
        ldr             d1, [x3, w9,  uxtw]
        addp            v24.4s, v24.4s, v25.4s
        ldr             d2, [x3, w10, uxtw]
        addp            v26.4s, v26.4s, v27.4s
        ldr             d3, [x3, w11, uxtw]
        addp            v20.4s, v20.4s, v22.4s
        ldr             d4, [x3, w12, uxtw]
        addp            v21.4s, v24.4s, v26.4s
        ldr             d5, [x3, w13, uxtw]
        cmp             w2, #16

        sshl            v20.4s, v20.4s, v17.4s
        ldr             d6, [x3, w14, uxtw]
        sshl            v21.4s, v21.4s, v17.4s
        ldr             d7, [x3, w15, uxtw]
        smin            v20.4s, v20.4s, v18.4s
        smin            v21.4s, v21.4s, v18.4s
        xtn             v20.4h, v20.4s
        xtn2            v20.8h, v21.4s

        st1             {v20.8h}, [x1], #16

        b.ge            1b

        // here we make last iteration, without updating the registers

        hscale_iter     v0, v1, v28, v20, v21
        hscale_iter     v2, v3, v29, v22, v23
        hscale_iter     v4, v5, v30, v24, v25
        hscale_iter     v6, v7, v31, v26, v27
        subs            w2, w2, #8

        addp            v20.4s, v20.4s, v21.4s
        addp            v22.4s, v22.4s, v23.4s
        addp            v24.4s, v24.4s, v25.4s
        addp            v26.4s, v26.4s, v27.4s
        addp            v0.4s, v20.4s, v22.4s
        addp            v1.4s, v24.4s, v26.4s

        sshl            v0.4s, v0.4s, v17.4s
        sshl            v1.4s, v1.4s, v17.4s
        smin            v0.4s, v0.4s, v18.4s
        smin            v1.4s, v1.4s, v18.4s
        xtn             v0.4h, v0.4s
        xtn2            v0.8h, v1.4s

        st1             {v0.8h}, [x1], #16
        cbnz            w2, 2f

        ret

2:
        ldr             w8, [x5], #4                // load filterPos
        add             x9, x3, w8, uxtw #1         // src + filterPos
        ld1             {v0.4h}, [x9]               // load 4 * uint16_t
        ld1             {v31.4h}, [x4], #8
        sub             w2, w2, #1

        uxtl            v0.4s, v0.4h
        sxtl            v31.4s, v31.4h
        mul             v5.4s, v0.4s, v31.4s
        addv            s0, v5.4s
        sshl            v0.4s, v0.4s, v17.4s
        smin            v0.4s, v0.4s, v18.4s
        st1             {v0.h}[0], [x1], #2
        cbnz            w2, 2b                      // if iterations remain jump to beginning

        ret
endfunc

function ff_hscale16to15_X8_neon_asm, export=1
        // w0               int shift
        // x1               int32_t *dst
        // w2               int dstW
        // x3               const uint8_t *src // treat it as uint16_t *src
        // x4               const uint16_t *filter
        // x5               const int32_t *filterPos
        // w6               int filterSize

        movi            v20.4s, #1
        movi            v21.4s, #1
        shl             v20.4s, v20.4s, #15
        sub             v20.4s, v20.4s, v21.4s
        dup             v21.4s, w0
        neg             v21.4s, v21.4s

        sbfiz           x7, x6, #1, #32             // filterSize*2 (*2 because int16)
1:      ldr             w8, [x5], #4                // filterPos[idx]
        lsl             w8, w8, #1
        ldr             w10, [x5], #4               // filterPos[idx + 1]
        lsl             w10, w10, #1
        ldr             w11, [x5], #4               // filterPos[idx + 2]
        lsl             w11, w11, #1
        ldr             w9, [x5], #4                // filterPos[idx + 3]
        lsl             w9, w9, #1
        mov             x16, x4                     // filter0 = filter
        add             x12, x16, x7                // filter1 = filter0 + filterSize*2
        add             x13, x12, x7                // filter2 = filter1 + filterSize*2
        add             x4, x13, x7                 // filter3 = filter2 + filterSize*2
        movi            v0.16b, #0                  // val sum part 1 (for dst[0])
        movi            v1.16b, #0                  // val sum part 2 (for dst[1])
        movi            v2.16b, #0                  // val sum part 3 (for dst[2])
        movi            v3.16b, #0                  // val sum part 4 (for dst[3])
        add             x17, x3, w8, uxtw           // srcp + filterPos[0]
        add             x8,  x3, w10, uxtw          // srcp + filterPos[1]
        add             x10, x3, w11, uxtw          // srcp + filterPos[2]
        add             x11, x3, w9, uxtw           // srcp + filterPos[3]
        mov             w15, w6                     // filterSize counter
2:      ld1             {v4.8h}, [x17], #16         // srcp[filterPos[0] + {0..7}]
        ld1             {v5.8h}, [x16], #16         // load 8x16-bit filter values, part 1
        ld1             {v6.8h}, [x8], #16          // srcp[filterPos[1] + {0..7}]
        ld1             {v7.8h}, [x12], #16         // load 8x16-bit at filter+filterSize
        uxtl            v24.4s, v4.4h               // extend srcp lower half to 32 bits to preserve sign
        sxtl            v25.4s, v5.4h               // extend filter lower half to 32 bits to match srcp size
        uxtl2           v4.4s, v4.8h                // extend srcp upper half to 32 bits
        mla             v0.4s, v24.4s, v25.4s       // multiply accumulate lower half of v4 * v5
        sxtl2           v5.4s, v5.8h                // extend filter upper half to 32 bits
        uxtl            v26.4s, v6.4h               // extend srcp lower half to 32 bits
        mla             v0.4s, v4.4s, v5.4s         // multiply accumulate upper half of v4 * v5
        sxtl            v27.4s, v7.4h               // extend filter lower half
        uxtl2           v6.4s, v6.8h                // extend srcp upper half
        sxtl2           v7.4s, v7.8h                // extend filter upper half
        ld1             {v16.8h}, [x10], #16        // srcp[filterPos[2] + {0..7}]
        mla             v1.4s, v26.4s, v27.4s       // v1 accumulates srcp[filterPos[1] + {0..3}] * filter[{0..3}]
        ld1             {v17.8h}, [x13], #16        // load 8x16-bit at filter+2*filterSize
        uxtl            v22.4s, v16.4h              // extend srcp lower half
        sxtl            v23.4s, v17.4h              // extend filter lower half
        uxtl2           v16.4s, v16.8h              // extend srcp upper half
        sxtl2           v17.4s, v17.8h              // extend filter upper half
        mla             v2.4s, v22.4s, v23.4s       // v2 accumulates srcp[filterPos[2] + {0..3}] * filter[{0..3}]
        mla             v2.4s, v16.4s, v17.4s       // v2 accumulates srcp[filterPos[2] + {4..7}] * filter[{4..7}]
        ld1             {v18.8h}, [x11], #16        // srcp[filterPos[3] + {0..7}]
        mla             v1.4s, v6.4s, v7.4s         // v1 accumulates srcp[filterPos[1] + {4..7}] * filter[{4..7}]
        ld1             {v19.8h}, [x4], #16         // load 8x16-bit at filter+3*filterSize
        subs            w15, w15, #8                // j -= 8: processed 8/filterSize
        uxtl            v28.4s, v18.4h              // extend srcp lower half
        sxtl            v29.4s, v19.4h              // extend filter lower half
        uxtl2           v18.4s, v18.8h              // extend srcp upper half
        sxtl2           v19.4s, v19.8h              // extend filter upper half
        mla             v3.4s, v28.4s, v29.4s       // v3 accumulates srcp[filterPos[3] + {0..3}] * filter[{0..3}]
        mla             v3.4s, v18.4s, v19.4s       // v3 accumulates srcp[filterPos[3] + {4..7}] * filter[{4..7}]
        b.gt            2b                          // inner loop if filterSize not consumed completely
        addp            v0.4s, v0.4s, v1.4s         // part01 horizontal pair adding
        addp            v2.4s, v2.4s, v3.4s         // part23 horizontal pair adding
        addp            v0.4s, v0.4s, v2.4s         // part0123 horizontal pair adding
        subs            w2, w2, #4                  // dstW -= 4
        sshl            v0.4s, v0.4s, v21.4s        // shift right (effectively right, as shift is negative); overflow expected
        smin            v0.4s, v0.4s, v20.4s        // apply min (do not use sqshl)
        xtn             v0.4h, v0.4s                // narrow down to 16 bits

        st1             {v0.4h}, [x1], #8           // write to destination part0123
        b.gt            1b                          // loop until end of line
        ret
endfunc

function ff_hscale16to15_X4_neon_asm, export=1
        // w0  int shift
        // x1  int16_t *dst
        // w2  int dstW
        // x3  const uint8_t *src
        // x4  const int16_t *filter
        // x5  const int32_t *filterPos
        // w6  int filterSize

        stp             d8, d9, [sp, #-0x20]!
        stp             d10, d11, [sp, #0x10]

        movi            v18.4s, #1
        movi            v17.4s, #1
        shl             v18.4s, v18.4s, #15
        sub             v21.4s, v18.4s, v17.4s      // max allowed value
        dup             v17.4s, w0                  // read shift
        neg             v20.4s, v17.4s              // negate it, so it can be used in sshl (effectively shift right)

        lsl             w7, w6, #1
1:
        ldp             w8, w9, [x5]
        ldp             w10, w11, [x5, #8]

        movi            v16.16b, #0                 // initialize accumulator for idx + 0
        movi            v17.16b, #0                 // initialize accumulator for idx + 1
        movi            v18.16b, #0                 // initialize accumulator for idx + 2
        movi            v19.16b, #0                 // initialize accumulator for idx + 3

        mov             x12, x4                     // filter + 0
        add             x13, x4, x7                 // filter + 1
        add             x8, x3, x8, lsl #1          // srcp + filterPos 0
        add             x14, x13, x7                // filter + 2
        add             x9, x3, x9, lsl #1          // srcp + filterPos 1
        add             x15, x14, x7                // filter + 3
        add             x10, x3, x10, lsl #1        // srcp + filterPos 2
        mov             w0, w6                      // save the filterSize to temporary variable
        add             x11, x3, x11, lsl #1        // srcp + filterPos 3
        add             x5, x5, #16                 // advance filter position
        mov             x16, xzr                    // clear the register x16 used for offsetting the filter values

2:
        ldr             q4, [x8], #16               // load src values for idx 0
        ldr             q5, [x9], #16               // load src values for idx 1
        uxtl            v26.4s, v4.4h
        uxtl2           v4.4s, v4.8h
        ldr             q31, [x12, x16]             // load filter values for idx 0
        ldr             q6, [x10], #16              // load src values for idx 2
        sxtl            v22.4s, v31.4h
        sxtl2           v31.4s, v31.8h
        mla             v16.4s, v26.4s, v22.4s      // multiplication of lower half for idx 0
        uxtl            v25.4s, v5.4h
        uxtl2           v5.4s, v5.8h
        ldr             q30, [x13, x16]             // load filter values for idx 1
        ldr             q7, [x11], #16              // load src values for idx 3
        mla             v16.4s, v4.4s, v31.4s       // multiplication of upper half for idx 0
        uxtl            v24.4s, v6.4h
        sxtl            v8.4s, v30.4h
        sxtl2           v30.4s, v30.8h
        mla             v17.4s, v25.4s, v8.4s       // multiplication of lower half for idx 1
        ldr             q29, [x14, x16]             // load filter values for idx 2
        uxtl2           v6.4s, v6.8h
        sxtl            v9.4s, v29.4h
        sxtl2           v29.4s, v29.8h
        mla             v17.4s, v5.4s, v30.4s       // multiplication of upper half for idx 1
        mla             v18.4s, v24.4s, v9.4s       // multiplication of lower half for idx 2
        ldr             q28, [x15, x16]             // load filter values for idx 3
        uxtl            v23.4s, v7.4h
        sxtl            v10.4s, v28.4h
        mla             v18.4s, v6.4s, v29.4s       // multiplication of upper half for idx 2
        uxtl2           v7.4s, v7.8h
        sxtl2           v28.4s, v28.8h
        mla             v19.4s, v23.4s, v10.4s      // multiplication of lower half for idx 3
        sub             w0, w0, #8
        cmp             w0, #8
        mla             v19.4s, v7.4s, v28.4s       // multiplication of upper half for idx 3

        add             x16, x16, #16               // advance filter values indexing

        b.ge            2b

        // 4 iterations left

        sub             x17, x7, #8                 // step back to wrap up the filter pos for last 4 elements

        ldr             d4, [x8]                    // load src values for idx 0
        ldr             d31, [x12, x17]             // load filter values for idx 0
        uxtl            v4.4s, v4.4h
        sxtl            v31.4s, v31.4h
        ldr             d5, [x9]                    // load src values for idx 1
        mla             v16.4s, v4.4s, v31.4s       // multiplication of upper half for idx 0
        ldr             d30, [x13, x17]             // load filter values for idx 1
        uxtl            v5.4s, v5.4h
        sxtl            v30.4s, v30.4h
        ldr             d6, [x10]                   // load src values for idx 2
        mla             v17.4s, v5.4s, v30.4s       // multiplication of upper half for idx 1
        ldr             d29, [x14, x17]             // load filter values for idx 2
        uxtl            v6.4s, v6.4h
        sxtl            v29.4s, v29.4h
        ldr             d7, [x11]                   // load src values for idx 3
        ldr             d28, [x15, x17]             // load filter values for idx 3
        mla             v18.4s, v6.4s, v29.4s       // multiplication of upper half for idx 2
        uxtl            v7.4s, v7.4h
        sxtl            v28.4s, v28.4h
        addp            v16.4s, v16.4s, v17.4s
        mla             v19.4s, v7.4s, v28.4s       // multiplication of upper half for idx 3
        subs            w2, w2, #4
        addp            v18.4s, v18.4s, v19.4s
        addp            v16.4s, v16.4s, v18.4s
        sshl            v16.4s, v16.4s, v20.4s
        smin            v16.4s, v16.4s, v21.4s
        xtn             v16.4h, v16.4s

        st1             {v16.4h}, [x1], #8
        add             x4, x4, x7, lsl #2
        b.gt            1b

        ldp             d8, d9, [sp]
        ldp             d10, d11, [sp, #0x10]

        add             sp, sp, #0x20

        ret
endfunc

function ff_hscale16to19_4_neon_asm, export=1
        // w0               int shift
        // x1               int32_t *dst
        // w2               int dstW
        // x3               const uint8_t *src // treat it as uint16_t *src
        // x4               const uint16_t *filter
        // x5               const int32_t *filterPos
        // w6               int filterSize

        movi            v18.4s, #1
        movi            v17.4s, #1
        shl             v18.4s, v18.4s, #19
        sub             v18.4s, v18.4s, v17.4s      // max allowed value
        dup             v17.4s, w0                  // read shift
        neg             v17.4s, v17.4s              // negate it, so it can be used in sshl (effectively shift right)

        cmp             w2, #16
        b.lt            2f // move to last block

        ldp             w8, w9, [x5]                // filterPos[0], filterPos[1]
        ldp             w10, w11, [x5, #8]          // filterPos[2], filterPos[3]
        ldp             w12, w13, [x5, #16]         // filterPos[4], filterPos[5]
        ldp             w14, w15, [x5, #24]         // filterPos[6], filterPos[7]
        add             x5, x5, #32

        // shift all filterPos left by one, as uint16_t will be read
        lsl             x8, x8, #1
        lsl             x9, x9, #1
        lsl             x10, x10, #1
        lsl             x11, x11, #1
        lsl             x12, x12, #1
        lsl             x13, x13, #1
        lsl             x14, x14, #1
        lsl             x15, x15, #1

        // load src with given offset
        ldr             x8,  [x3, w8,  uxtw]
        ldr             x9,  [x3, w9,  uxtw]
        ldr             x10, [x3, w10, uxtw]
        ldr             x11, [x3, w11, uxtw]
        ldr             x12, [x3, w12, uxtw]
        ldr             x13, [x3, w13, uxtw]
        ldr             x14, [x3, w14, uxtw]
        ldr             x15, [x3, w15, uxtw]

        sub             sp, sp, #64
        // push src on stack so it can be loaded into vectors later
        stp             x8, x9, [sp]
        stp             x10, x11, [sp, #16]
        stp             x12, x13, [sp, #32]
        stp             x14, x15, [sp, #48]

1:
        ld4             {v0.8h, v1.8h, v2.8h, v3.8h}, [sp]
        ld4             {v28.8h, v29.8h, v30.8h, v31.8h}, [x4], #64 // filter[0..7]

        // Each of blocks does the following:
        // Extend src and filter to 32 bits with uxtl and sxtl
        // multiply or multiply and accumulate results
        // Extending to 32 bits is necessary, as unit16_t values can't
        // be represented as int16_t without type promotion.
        uxtl            v26.4s, v0.4h
        sxtl            v27.4s, v28.4h
        uxtl2           v0.4s, v0.8h
        mul             v5.4s, v26.4s, v27.4s
        sxtl2           v28.4s, v28.8h
        uxtl            v26.4s, v1.4h
        mul             v6.4s, v0.4s, v28.4s

        sxtl            v27.4s, v29.4h
        uxtl2           v0.4s, v1.8h
        mla             v5.4s, v27.4s, v26.4s
        sxtl2           v28.4s, v29.8h
        uxtl            v26.4s, v2.4h
        mla             v6.4s, v28.4s, v0.4s

        sxtl            v27.4s, v30.4h
        uxtl2           v0.4s, v2.8h
        mla             v5.4s, v27.4s, v26.4s
        sxtl2           v28.4s, v30.8h
        uxtl            v26.4s, v3.4h
        mla             v6.4s, v28.4s, v0.4s

        sxtl            v27.4s, v31.4h
        uxtl2           v0.4s, v3.8h
        mla             v5.4s, v27.4s, v26.4s
        sxtl2           v28.4s, v31.8h
        sub             w2, w2, #8
        mla             v6.4s, v28.4s, v0.4s

        sshl            v5.4s, v5.4s, v17.4s
        sshl            v6.4s, v6.4s, v17.4s
        smin            v5.4s, v5.4s, v18.4s
        smin            v6.4s, v6.4s, v18.4s

        st1             {v5.4s, v6.4s}, [x1], #32
        cmp             w2, #16

        // load filterPositions into registers for next iteration
        ldp             w8, w9, [x5]                // filterPos[0], filterPos[1]
        ldp             w10, w11, [x5, #8]          // filterPos[2], filterPos[3]
        ldp             w12, w13, [x5, #16]         // filterPos[4], filterPos[5]
        ldp             w14, w15, [x5, #24]         // filterPos[6], filterPos[7]
        add             x5, x5, #32

        lsl             x8, x8, #1
        lsl             x9, x9, #1
        lsl             x10, x10, #1
        lsl             x11, x11, #1
        lsl             x12, x12, #1
        lsl             x13, x13, #1
        lsl             x14, x14, #1
        lsl             x15, x15, #1

        ldr             x8,  [x3, w8,  uxtw]
        ldr             x9,  [x3, w9,  uxtw]
        ldr             x10, [x3, w10, uxtw]
        ldr             x11, [x3, w11, uxtw]
        ldr             x12, [x3, w12, uxtw]
        ldr             x13, [x3, w13, uxtw]
        ldr             x14, [x3, w14, uxtw]
        ldr             x15, [x3, w15, uxtw]

        stp             x8, x9, [sp]
        stp             x10, x11, [sp, #16]
        stp             x12, x13, [sp, #32]
        stp             x14, x15, [sp, #48]

        b.ge            1b

        // here we make last iteration, without updating the registers
        ld4             {v0.8h, v1.8h, v2.8h, v3.8h}, [sp]
        ld4             {v28.8h, v29.8h, v30.8h, v31.8h}, [x4], #64

        uxtl            v26.4s, v0.4h
        sxtl            v27.4s, v28.4h
        uxtl2           v0.4s, v0.8h
        mul             v5.4s, v26.4s, v27.4s
        sxtl2           v28.4s, v28.8h
        uxtl            v26.4s, v1.4h
        mul             v6.4s, v0.4s, v28.4s

        sxtl            v27.4s, v29.4h
        uxtl2           v0.4s, v1.8h
        mla             v5.4s, v26.4s, v27.4s
        sxtl2           v28.4s, v29.8h
        uxtl            v26.4s, v2.4h
        mla             v6.4s, v0.4s, v28.4s

        sxtl            v27.4s, v30.4h
        uxtl2           v0.4s, v2.8h
        mla             v5.4s, v26.4s, v27.4s
        sxtl2           v28.4s, v30.8h
        uxtl            v26.4s, v3.4h
        mla             v6.4s, v0.4s, v28.4s

        sxtl            v27.4s, v31.4h
        uxtl2           v0.4s, v3.8h
        mla             v5.4s, v26.4s, v27.4s
        sxtl2           v28.4s, v31.8h
        subs            w2, w2, #8
        mla             v6.4s, v0.4s, v28.4s

        sshl            v5.4s, v5.4s, v17.4s
        sshl            v6.4s, v6.4s, v17.4s

        smin            v5.4s, v5.4s, v18.4s
        smin            v6.4s, v6.4s, v18.4s

        st1             {v5.4s, v6.4s}, [x1], #32
        add             sp, sp, #64                 // restore stack
        cbnz            w2, 2f

        ret

2:
        ldr             w8, [x5], #4                // load filterPos
        lsl             w8, w8, #1
        add             x9, x3, w8, uxtw            // src + filterPos
        ld1             {v0.4h}, [x9]               // load 4 * uint16_t
        ld1             {v31.4h}, [x4], #8

        uxtl            v0.4s, v0.4h
        sxtl            v31.4s, v31.4h
        subs            w2, w2, #1
        mul             v5.4s, v0.4s, v31.4s
        addv            s0, v5.4s
        sshl            v0.4s, v0.4s, v17.4s
        smin            v0.4s, v0.4s, v18.4s
        st1             {v0.s}[0], [x1], #4
        cbnz            w2, 2b                      // if iterations remain jump to beginning

        ret
endfunc

function ff_hscale16to19_X8_neon_asm, export=1
        // w0               int shift
        // x1               int32_t *dst
        // w2               int dstW
        // x3               const uint8_t *src // treat it as uint16_t *src
        // x4               const uint16_t *filter
        // x5               const int32_t *filterPos
        // w6               int filterSize

        movi            v20.4s, #1
        movi            v21.4s, #1
        shl             v20.4s, v20.4s, #19
        sub             v20.4s, v20.4s, v21.4s
        dup             v21.4s, w0
        neg             v21.4s, v21.4s

        sbfiz           x7, x6, #1, #32             // filterSize*2 (*2 because int16)
1:      ldr             w8, [x5], #4                // filterPos[idx]
        ldr             w10, [x5], #4               // filterPos[idx + 1]
        lsl             w8, w8, #1
        ldr             w11, [x5], #4               // filterPos[idx + 2]
        ldr             w9, [x5], #4                // filterPos[idx + 3]
        mov             x16, x4                     // filter0 = filter
        lsl             w11, w11, #1
        add             x12, x16, x7                // filter1 = filter0 + filterSize*2
        lsl             w9, w9, #1
        add             x13, x12, x7                // filter2 = filter1 + filterSize*2
        lsl             w10, w10, #1
        add             x4, x13, x7                 // filter3 = filter2 + filterSize*2
        movi            v0.16b, #0                  // val sum part 1 (for dst[0])
        movi            v1.16b, #0                  // val sum part 2 (for dst[1])
        movi            v2.16b, #0                  // val sum part 3 (for dst[2])
        movi            v3.16b, #0                  // val sum part 4 (for dst[3])
        add             x17, x3, w8, uxtw           // srcp + filterPos[0]
        add             x8,  x3, w10, uxtw          // srcp + filterPos[1]
        add             x10, x3, w11, uxtw          // srcp + filterPos[2]
        add             x11, x3, w9, uxtw           // srcp + filterPos[3]
        mov             w15, w6                     // filterSize counter
2:      ld1             {v4.8h}, [x17], #16         // srcp[filterPos[0] + {0..7}]
        ld1             {v5.8h}, [x16], #16         // load 8x16-bit filter values, part 1
        ld1             {v6.8h}, [x8], #16          // srcp[filterPos[1] + {0..7}]
        ld1             {v7.8h}, [x12], #16         // load 8x16-bit at filter+filterSize
        uxtl            v24.4s, v4.4h               // extend srcp lower half to 32 bits to preserve sign
        sxtl            v25.4s, v5.4h               // extend filter lower half to 32 bits to match srcp size
        uxtl2           v4.4s, v4.8h                // extend srcp upper half to 32 bits
        mla             v0.4s, v24.4s, v25.4s       // multiply accumulate lower half of v4 * v5
        sxtl2           v5.4s, v5.8h                // extend filter upper half to 32 bits
        uxtl            v26.4s, v6.4h               // extend srcp lower half to 32 bits
        mla             v0.4s, v4.4s, v5.4s         // multiply accumulate upper half of v4 * v5
        sxtl            v27.4s, v7.4h               // extend filter lower half
        uxtl2           v6.4s, v6.8h                // extend srcp upper half
        sxtl2           v7.4s, v7.8h                // extend filter upper half
        ld1             {v16.8h}, [x10], #16        // srcp[filterPos[2] + {0..7}]
        mla             v1.4s, v26.4s, v27.4s       // v1 accumulates srcp[filterPos[1] + {0..3}] * filter[{0..3}]
        ld1             {v17.8h}, [x13], #16        // load 8x16-bit at filter+2*filterSize
        uxtl            v22.4s, v16.4h              // extend srcp lower half
        sxtl            v23.4s, v17.4h              // extend filter lower half
        uxtl2           v16.4s, v16.8h              // extend srcp upper half
        sxtl2           v17.4s, v17.8h              // extend filter upper half
        mla             v2.4s, v22.4s, v23.4s       // v2 accumulates srcp[filterPos[2] + {0..3}] * filter[{0..3}]
        mla             v2.4s, v16.4s, v17.4s       // v2 accumulates srcp[filterPos[2] + {4..7}] * filter[{4..7}]
        ld1             {v18.8h}, [x11], #16        // srcp[filterPos[3] + {0..7}]
        mla             v1.4s, v6.4s, v7.4s         // v1 accumulates srcp[filterPos[1] + {4..7}] * filter[{4..7}]
        ld1             {v19.8h}, [x4], #16         // load 8x16-bit at filter+3*filterSize
        subs            w15, w15, #8                // j -= 8: processed 8/filterSize
        uxtl            v28.4s, v18.4h              // extend srcp lower half
        sxtl            v29.4s, v19.4h              // extend filter lower half
        uxtl2           v18.4s, v18.8h              // extend srcp upper half
        sxtl2           v19.4s, v19.8h              // extend filter upper half
        mla             v3.4s, v28.4s, v29.4s       // v3 accumulates srcp[filterPos[3] + {0..3}] * filter[{0..3}]
        mla             v3.4s, v18.4s, v19.4s       // v3 accumulates srcp[filterPos[3] + {4..7}] * filter[{4..7}]
        b.gt            2b                          // inner loop if filterSize not consumed completely
        addp            v0.4s, v0.4s, v1.4s         // part01 horizontal pair adding
        addp            v2.4s, v2.4s, v3.4s         // part23 horizontal pair adding
        addp            v0.4s, v0.4s, v2.4s         // part0123 horizontal pair adding
        subs            w2, w2, #4                  // dstW -= 4
        sshl            v0.4s, v0.4s, v21.4s        // shift right (effectively right, as shift is negative); overflow expected
        smin            v0.4s, v0.4s, v20.4s        // apply min (do not use sqshl)
        st1             {v0.4s}, [x1], #16          // write to destination part0123
        b.gt            1b                          // loop until end of line
        ret
endfunc

function ff_hscale16to19_X4_neon_asm, export=1
        // w0  int shift
        // x1  int16_t *dst
        // w2  int dstW
        // x3  const uint8_t *src
        // x4  const int16_t *filter
        // x5  const int32_t *filterPos
        // w6  int filterSize

        stp             d8, d9, [sp, #-0x20]!
        stp             d10, d11, [sp, #0x10]

        movi            v18.4s, #1
        movi            v17.4s, #1
        shl             v18.4s, v18.4s, #19
        sub             v21.4s, v18.4s, v17.4s      // max allowed value
        dup             v17.4s, w0                  // read shift
        neg             v20.4s, v17.4s              // negate it, so it can be used in sshl (effectively shift right)

        lsl             w7, w6, #1
1:
        ldp             w8, w9, [x5]
        ldp             w10, w11, [x5, #8]

        movi            v16.16b, #0                 // initialize accumulator for idx + 0
        movi            v17.16b, #0                 // initialize accumulator for idx + 1
        movi            v18.16b, #0                 // initialize accumulator for idx + 2
        movi            v19.16b, #0                 // initialize accumulator for idx + 3

        mov             x12, x4                     // filter + 0
        add             x13, x4, x7                 // filter + 1
        add             x8, x3, x8, lsl #1          // srcp + filterPos 0
        add             x14, x13, x7                // filter + 2
        add             x9, x3, x9, lsl #1          // srcp + filterPos 1
        add             x15, x14, x7                // filter + 3
        add             x10, x3, x10, lsl #1        // srcp + filterPos 2
        mov             w0, w6                      // save the filterSize to temporary variable
        add             x11, x3, x11, lsl #1        // srcp + filterPos 3
        add             x5, x5, #16                 // advance filter position
        mov             x16, xzr                    // clear the register x16 used for offsetting the filter values

2:
        ldr             q4, [x8], #16               // load src values for idx 0
        ldr             q5, [x9], #16               // load src values for idx 1
        uxtl            v26.4s, v4.4h
        uxtl2           v4.4s, v4.8h
        ldr             q31, [x12, x16]             // load filter values for idx 0
        ldr             q6, [x10], #16              // load src values for idx 2
        sxtl            v22.4s, v31.4h
        sxtl2           v31.4s, v31.8h
        mla             v16.4s, v26.4s, v22.4s      // multiplication of lower half for idx 0
        uxtl            v25.4s, v5.4h
        uxtl2           v5.4s, v5.8h
        ldr             q30, [x13, x16]             // load filter values for idx 1
        ldr             q7, [x11], #16              // load src values for idx 3
        mla             v16.4s, v4.4s, v31.4s       // multiplication of upper half for idx 0
        uxtl            v24.4s, v6.4h
        sxtl            v8.4s, v30.4h
        sxtl2           v30.4s, v30.8h
        mla             v17.4s, v25.4s, v8.4s       // multiplication of lower half for idx 1
        ldr             q29, [x14, x16]             // load filter values for idx 2
        uxtl2           v6.4s, v6.8h
        sxtl            v9.4s, v29.4h
        sxtl2           v29.4s, v29.8h
        mla             v17.4s, v5.4s, v30.4s       // multiplication of upper half for idx 1
        ldr             q28, [x15, x16]             // load filter values for idx 3
        mla             v18.4s, v24.4s, v9.4s       // multiplication of lower half for idx 2
        uxtl            v23.4s, v7.4h
        sxtl            v10.4s, v28.4h
        mla             v18.4s, v6.4s, v29.4s       // multiplication of upper half for idx 2
        uxtl2           v7.4s, v7.8h
        sxtl2           v28.4s, v28.8h
        mla             v19.4s, v23.4s, v10.4s      // multiplication of lower half for idx 3
        sub             w0, w0, #8
        cmp             w0, #8
        mla             v19.4s, v7.4s, v28.4s       // multiplication of upper half for idx 3

        add             x16, x16, #16               // advance filter values indexing

        b.ge            2b

        // 4 iterations left

        sub             x17, x7, #8                 // step back to wrap up the filter pos for last 4 elements

        ldr             d4, [x8]                    // load src values for idx 0
        ldr             d31, [x12, x17]             // load filter values for idx 0
        uxtl            v4.4s, v4.4h
        sxtl            v31.4s, v31.4h
        ldr             d5, [x9]                    // load src values for idx 1
        mla             v16.4s, v4.4s, v31.4s       // multiplication of upper half for idx 0
        ldr             d30, [x13, x17]             // load filter values for idx 1
        uxtl            v5.4s, v5.4h
        sxtl            v30.4s, v30.4h
        ldr             d6, [x10]                   // load src values for idx 2
        mla             v17.4s, v5.4s, v30.4s       // multiplication of upper half for idx 1
        ldr             d29, [x14, x17]             // load filter values for idx 2
        uxtl            v6.4s, v6.4h
        sxtl            v29.4s, v29.4h
        ldr             d7, [x11]                   // load src values for idx 3
        ldr             d28, [x15, x17]             // load filter values for idx 3
        mla             v18.4s, v6.4s, v29.4s       // multiplication of upper half for idx 2
        uxtl            v7.4s, v7.4h
        sxtl            v28.4s, v28.4h
        addp            v16.4s, v16.4s, v17.4s
        mla             v19.4s, v7.4s, v28.4s       // multiplication of upper half for idx 3
        subs            w2, w2, #4
        addp            v18.4s, v18.4s, v19.4s
        addp            v16.4s, v16.4s, v18.4s
        sshl            v16.4s, v16.4s, v20.4s
        smin            v16.4s, v16.4s, v21.4s

        st1             {v16.4s}, [x1], #16
        add             x4, x4, x7, lsl #2
        b.gt            1b

        ldp             d8, d9, [sp]
        ldp             d10, d11, [sp, #0x10]

        add             sp, sp, #0x20

        ret
endfunc

// Deckard AArch64 NEON 10/12/16-bit horizontal scaling fast-paths:
//   1. ff_hscale10to15_1_id_neon_asm: exact 1:1 identity scale (uqshl + umin, 32px/iter)
//   2. ff_hscale10to15_{4,8,12}_half_neon_asm: exact 2:1 constant filter (Bilinear/Bicubic/Lanczos3)
//   3. ff_hscale10to15_3to2_{e3_o3_d2,e6_o6_d1,e9_o9_d2,gen14}_neon_asm: streaming ld3+st2 3:2 downscale
//   4. ff_hscale14to15_{4,X8,X4}_neon_asm: signed 16x16->32 smlal generic scalers for <=14-bit src
//   5. ff_hscale16to19_{1_id,4_half,8_half,12_half,3to2_*}_neon_asm: streaming 16-bit fast-paths

// void ff_hscale10to15_1_id_neon_asm(int shift_left, int16_t *dst, int dstW, const uint8_t *src)
function ff_hscale10to15_1_id_neon_asm, export=1
        cmp             w2, #0
        b.le            4f
        dup             v16.8h, w0              // shift_left (0..6)
        mov             w4, #32767
        dup             v17.8h, w4              // max15 = 32767

        cmp             w2, #32
        b.lt            2f
1:
        ldp             q0, q1, [x3], #32
        ldp             q2, q3, [x3], #32
        uqshl           v0.8h, v0.8h, v16.8h
        uqshl           v1.8h, v1.8h, v16.8h
        uqshl           v2.8h, v2.8h, v16.8h
        uqshl           v3.8h, v3.8h, v16.8h
        umin            v0.8h, v0.8h, v17.8h
        umin            v1.8h, v1.8h, v17.8h
        umin            v2.8h, v2.8h, v17.8h
        umin            v3.8h, v3.8h, v17.8h
        sub             w2, w2, #32
        stp             q0, q1, [x1], #32
        stp             q2, q3, [x1], #32
        cmp             w2, #32
        b.ge            1b

2:
        cmp             w2, #16
        b.lt            25f
        ldp             q0, q1, [x3], #32
        uqshl           v0.8h, v0.8h, v16.8h
        uqshl           v1.8h, v1.8h, v16.8h
        umin            v0.8h, v0.8h, v17.8h
        umin            v1.8h, v1.8h, v17.8h
        stp             q0, q1, [x1], #32
        sub             w2, w2, #16

25:
        cmp             w2, #8
        b.lt            3f
        ldr             q0, [x3], #16
        uqshl           v0.8h, v0.8h, v16.8h
        umin            v0.8h, v0.8h, v17.8h
        str             q0, [x1], #16
        sub             w2, w2, #8

3:
        cbz             w2, 4f
30:
        ldrh            w5, [x3], #2
        lsl             w5, w5, w0
        cmp             w5, w4
        csel            w5, w4, w5, gt
        strh            w5, [x1], #2
        subs            w2, w2, #1
        b.gt            30b
4:
        ret
endfunc

// void ff_hscale10to15_4_half_neon_asm(int sh, int16_t *dst, int n8,
//                                      const uint16_t *src, const int16_t *filter)
// Exact 2:1 4-tap constant filter (e.g. Bilinear 4K10->1080p), 2x unrolled (16px/iter).
function ff_hscale10to15_4_half_neon_asm, export=1
        cmp             w2, #0
        b.le            3f

        neg             w5, w0
        dup             v20.4s, w5              // -sh
        mov             w5, #32767
        dup             v21.4s, w5              // max15 = 32767
        ldr             d6, [x4]                // f[0..3]
        ld2             {v0.8h, v1.8h}, [x3], #32

        cmp             w2, #2
        b.lt            2f
1:
        ld2             {v2.8h, v3.8h}, [x3], #32
        ld2             {v22.8h, v23.8h}, [x3], #32

        smull           v16.4s, v0.4h,  v6.h[0]
        smull2          v17.4s, v0.8h,  v6.h[0]
        smull           v18.4s, v2.4h,  v6.h[0]
        smull2          v19.4s, v2.8h,  v6.h[0]

        smlal           v16.4s, v1.4h,  v6.h[1]
        smlal2          v17.4s, v1.8h,  v6.h[1]
        smlal           v18.4s, v3.4h,  v6.h[1]
        smlal2          v19.4s, v3.8h,  v6.h[1]

        ext             v4.16b, v0.16b, v2.16b, #2
        ext             v5.16b, v1.16b, v3.16b, #2
        ext             v24.16b, v2.16b, v22.16b, #2
        ext             v25.16b, v3.16b, v23.16b, #2

        smlal           v16.4s, v4.4h,  v6.h[2]
        smlal2          v17.4s, v4.8h,  v6.h[2]
        smlal           v18.4s, v24.4h, v6.h[2]
        smlal2          v19.4s, v24.8h, v6.h[2]

        smlal           v16.4s, v5.4h,  v6.h[3]
        smlal2          v17.4s, v5.8h,  v6.h[3]
        smlal           v18.4s, v25.4h, v6.h[3]
        smlal2          v19.4s, v25.8h, v6.h[3]

        mov             v0.16b, v22.16b
        mov             v1.16b, v23.16b

        sshl            v16.4s, v16.4s, v20.4s
        sshl            v17.4s, v17.4s, v20.4s
        sshl            v18.4s, v18.4s, v20.4s
        sshl            v19.4s, v19.4s, v20.4s
        smin            v16.4s, v16.4s, v21.4s
        smin            v17.4s, v17.4s, v21.4s
        smin            v18.4s, v18.4s, v21.4s
        smin            v19.4s, v19.4s, v21.4s
        xtn             v26.4h, v16.4s
        xtn2            v26.8h, v17.4s
        xtn             v27.4h, v18.4s
        xtn2            v27.8h, v19.4s
        sub             w2, w2, #2
        stp             q26, q27, [x1], #32
        cmp             w2, #2
        b.ge            1b

2:
        cbz             w2, 3f
        ld2             {v2.8h, v3.8h}, [x3], #32
        smull           v16.4s, v0.4h,  v6.h[0]
        smull2          v17.4s, v0.8h,  v6.h[0]
        smlal           v16.4s, v1.4h,  v6.h[1]
        smlal2          v17.4s, v1.8h,  v6.h[1]
        ext             v4.16b, v0.16b, v2.16b, #2
        ext             v5.16b, v1.16b, v3.16b, #2
        smlal           v16.4s, v4.4h,  v6.h[2]
        smlal2          v17.4s, v4.8h,  v6.h[2]
        smlal           v16.4s, v5.4h,  v6.h[3]
        smlal2          v17.4s, v5.8h,  v6.h[3]
        sshl            v16.4s, v16.4s, v20.4s
        sshl            v17.4s, v17.4s, v20.4s
        smin            v16.4s, v16.4s, v21.4s
        smin            v17.4s, v17.4s, v21.4s
        xtn             v26.4h, v16.4s
        xtn2            v26.8h, v17.4s
        str             q26, [x1], #16
3:
        ret
endfunc

// void ff_hscale10to15_8_half_neon_asm(int sh, int16_t *dst, int n8,
//                                      const uint16_t *src, const int16_t *filter)
// Uses ld2 sliding window + signed 16x16->32 smlal (safe for <=14-bit src).
// Filter coeffs live in v6 (must be v0..v15 for .h[idx] encoding).
function ff_hscale10to15_8_half_neon_asm, export=1
        cmp             w2, #0
        b.le            2f

        neg             w5, w0
        dup             v20.4s, w5              // -sh
        mov             w5, #32767
        dup             v21.4s, w5              // max15 = 32767
        ld1             {v6.8h}, [x4]           // f[0..7]
        ld2             {v0.8h, v1.8h}, [x3], #32
1:
        ld2             {v2.8h, v3.8h}, [x3], #32
        smull           v16.4s, v0.4h,  v6.h[0]
        smull2          v17.4s, v0.8h,  v6.h[0]
        smlal           v16.4s, v1.4h,  v6.h[1]
        smlal2          v17.4s, v1.8h,  v6.h[1]

        ext             v4.16b, v0.16b, v2.16b, #2
        ext             v5.16b, v1.16b, v3.16b, #2
        smlal           v16.4s, v4.4h,  v6.h[2]
        smlal2          v17.4s, v4.8h,  v6.h[2]
        smlal           v16.4s, v5.4h,  v6.h[3]
        smlal2          v17.4s, v5.8h,  v6.h[3]

        ext             v4.16b, v0.16b, v2.16b, #4
        ext             v5.16b, v1.16b, v3.16b, #4
        smlal           v16.4s, v4.4h,  v6.h[4]
        smlal2          v17.4s, v4.8h,  v6.h[4]
        smlal           v16.4s, v5.4h,  v6.h[5]
        smlal2          v17.4s, v5.8h,  v6.h[5]

        ext             v4.16b, v0.16b, v2.16b, #6
        ext             v5.16b, v1.16b, v3.16b, #6
        smlal           v16.4s, v4.4h,  v6.h[6]
        smlal2          v17.4s, v4.8h,  v6.h[6]
        smlal           v16.4s, v5.4h,  v6.h[7]
        smlal2          v17.4s, v5.8h,  v6.h[7]

        mov             v0.16b, v2.16b
        mov             v1.16b, v3.16b

        sshl            v16.4s, v16.4s, v20.4s
        sshl            v17.4s, v17.4s, v20.4s
        smin            v16.4s, v16.4s, v21.4s
        smin            v17.4s, v17.4s, v21.4s
        xtn             v18.4h, v16.4s
        xtn2            v18.8h, v17.4s
        st1             {v18.8h}, [x1], #16
        subs            w2, w2, #1
        b.gt            1b
2:
        ret
endfunc

// void ff_hscale10to15_12_half_neon_asm(int sh, int16_t *dst, int n8,
//                                       const uint16_t *src, const int16_t *filter)
// Exact 2:1 12-tap Lanczos3 downscale; 2x width-unrolled (16 dst px/iter, 4 accs).
function ff_hscale10to15_12_half_neon_asm, export=1
        cmp             w2, #0
        b.le            3f

        neg             w5, w0
        dup             v20.4s, w5
        mov             w5, #32767
        dup             v21.4s, w5
        ld1             {v6.8h}, [x4]           // f[0..7]
        ldr             d7, [x4, #16]           // f[8..11]
        ld2             {v0.8h, v1.8h}, [x3], #32

        cmp             w2, #2
        b.lt            2f
1:
        ld2             {v2.8h, v3.8h}, [x3], #32
        ld2             {v22.8h, v23.8h}, [x3], #32

        smull           v16.4s, v0.4h,  v6.h[0]
        smull2          v17.4s, v0.8h,  v6.h[0]
        smull           v18.4s, v2.4h,  v6.h[0]
        smull2          v19.4s, v2.8h,  v6.h[0]
        smlal           v16.4s, v1.4h,  v6.h[1]
        smlal2          v17.4s, v1.8h,  v6.h[1]
        smlal           v18.4s, v3.4h,  v6.h[1]
        smlal2          v19.4s, v3.8h,  v6.h[1]

        ext             v4.16b,  v0.16b, v2.16b,  #2
        ext             v5.16b,  v1.16b, v3.16b,  #2
        ext             v24.16b, v2.16b, v22.16b, #2
        ext             v25.16b, v3.16b, v23.16b, #2
        smlal           v16.4s, v4.4h,  v6.h[2]
        smlal2          v17.4s, v4.8h,  v6.h[2]
        smlal           v18.4s, v24.4h, v6.h[2]
        smlal2          v19.4s, v24.8h, v6.h[2]
        smlal           v16.4s, v5.4h,  v6.h[3]
        smlal2          v17.4s, v5.8h,  v6.h[3]
        smlal           v18.4s, v25.4h, v6.h[3]
        smlal2          v19.4s, v25.8h, v6.h[3]

        ext             v4.16b,  v0.16b, v2.16b,  #4
        ext             v5.16b,  v1.16b, v3.16b,  #4
        ext             v24.16b, v2.16b, v22.16b, #4
        ext             v25.16b, v3.16b, v23.16b, #4
        smlal           v16.4s, v4.4h,  v6.h[4]
        smlal2          v17.4s, v4.8h,  v6.h[4]
        smlal           v18.4s, v24.4h, v6.h[4]
        smlal2          v19.4s, v24.8h, v6.h[4]
        smlal           v16.4s, v5.4h,  v6.h[5]
        smlal2          v17.4s, v5.8h,  v6.h[5]
        smlal           v18.4s, v25.4h, v6.h[5]
        smlal2          v19.4s, v25.8h, v6.h[5]

        ext             v4.16b,  v0.16b, v2.16b,  #6
        ext             v5.16b,  v1.16b, v3.16b,  #6
        ext             v24.16b, v2.16b, v22.16b, #6
        ext             v25.16b, v3.16b, v23.16b, #6
        smlal           v16.4s, v4.4h,  v6.h[6]
        smlal2          v17.4s, v4.8h,  v6.h[6]
        smlal           v18.4s, v24.4h, v6.h[6]
        smlal2          v19.4s, v24.8h, v6.h[6]
        smlal           v16.4s, v5.4h,  v6.h[7]
        smlal2          v17.4s, v5.8h,  v6.h[7]
        smlal           v18.4s, v25.4h, v6.h[7]
        smlal2          v19.4s, v25.8h, v6.h[7]

        ext             v4.16b,  v0.16b, v2.16b,  #8
        ext             v5.16b,  v1.16b, v3.16b,  #8
        ext             v24.16b, v2.16b, v22.16b, #8
        ext             v25.16b, v3.16b, v23.16b, #8
        smlal           v16.4s, v4.4h,  v7.h[0]
        smlal2          v17.4s, v4.8h,  v7.h[0]
        smlal           v18.4s, v24.4h, v7.h[0]
        smlal2          v19.4s, v24.8h, v7.h[0]
        smlal           v16.4s, v5.4h,  v7.h[1]
        smlal2          v17.4s, v5.8h,  v7.h[1]
        smlal           v18.4s, v25.4h, v7.h[1]
        smlal2          v19.4s, v25.8h, v7.h[1]

        ext             v4.16b,  v0.16b, v2.16b,  #10
        ext             v5.16b,  v1.16b, v3.16b,  #10
        ext             v24.16b, v2.16b, v22.16b, #10
        ext             v25.16b, v3.16b, v23.16b, #10
        smlal           v16.4s, v4.4h,  v7.h[2]
        smlal2          v17.4s, v4.8h,  v7.h[2]
        smlal           v18.4s, v24.4h, v7.h[2]
        smlal2          v19.4s, v24.8h, v7.h[2]
        smlal           v16.4s, v5.4h,  v7.h[3]
        smlal2          v17.4s, v5.8h,  v7.h[3]
        smlal           v18.4s, v25.4h, v7.h[3]
        smlal2          v19.4s, v25.8h, v7.h[3]

        mov             v0.16b, v22.16b
        mov             v1.16b, v23.16b

        sshl            v16.4s, v16.4s, v20.4s
        sshl            v17.4s, v17.4s, v20.4s
        sshl            v18.4s, v18.4s, v20.4s
        sshl            v19.4s, v19.4s, v20.4s
        smin            v16.4s, v16.4s, v21.4s
        smin            v17.4s, v17.4s, v21.4s
        smin            v18.4s, v18.4s, v21.4s
        smin            v19.4s, v19.4s, v21.4s
        xtn             v26.4h, v16.4s
        xtn2            v26.8h, v17.4s
        xtn             v27.4h, v18.4s
        xtn2            v27.8h, v19.4s
        sub             w2, w2, #2
        stp             q26, q27, [x1], #32
        cmp             w2, #2
        b.ge            1b

2:
        cbz             w2, 3f
        ld2             {v2.8h, v3.8h}, [x3], #32
        smull           v16.4s, v0.4h,  v6.h[0]
        smull2          v17.4s, v0.8h,  v6.h[0]
        smlal           v16.4s, v1.4h,  v6.h[1]
        smlal2          v17.4s, v1.8h,  v6.h[1]
        ext             v4.16b, v0.16b, v2.16b, #2
        ext             v5.16b, v1.16b, v3.16b, #2
        smlal           v16.4s, v4.4h,  v6.h[2]
        smlal2          v17.4s, v4.8h,  v6.h[2]
        smlal           v16.4s, v5.4h,  v6.h[3]
        smlal2          v17.4s, v5.8h,  v6.h[3]
        ext             v4.16b, v0.16b, v2.16b, #4
        ext             v5.16b, v1.16b, v3.16b, #4
        smlal           v16.4s, v4.4h,  v6.h[4]
        smlal2          v17.4s, v4.8h,  v6.h[4]
        smlal           v16.4s, v5.4h,  v6.h[5]
        smlal2          v17.4s, v5.8h,  v6.h[5]
        ext             v4.16b, v0.16b, v2.16b, #6
        ext             v5.16b, v1.16b, v3.16b, #6
        smlal           v16.4s, v4.4h,  v6.h[6]
        smlal2          v17.4s, v4.8h,  v6.h[6]
        smlal           v16.4s, v5.4h,  v6.h[7]
        smlal2          v17.4s, v5.8h,  v6.h[7]
        ext             v4.16b, v0.16b, v2.16b, #8
        ext             v5.16b, v1.16b, v3.16b, #8
        smlal           v16.4s, v4.4h,  v7.h[0]
        smlal2          v17.4s, v4.8h,  v7.h[0]
        smlal           v16.4s, v5.4h,  v7.h[1]
        smlal2          v17.4s, v5.8h,  v7.h[1]
        ext             v4.16b, v0.16b, v2.16b, #10
        ext             v5.16b, v1.16b, v3.16b, #10
        smlal           v16.4s, v4.4h,  v7.h[2]
        smlal2          v17.4s, v4.8h,  v7.h[2]
        smlal           v16.4s, v5.4h,  v7.h[3]
        smlal2          v17.4s, v5.8h,  v7.h[3]
        sshl            v16.4s, v16.4s, v20.4s
        sshl            v17.4s, v17.4s, v20.4s
        smin            v16.4s, v16.4s, v21.4s
        smin            v17.4s, v17.4s, v21.4s
        xtn             v18.4h, v16.4s
        xtn2            v18.8h, v17.4s
        str             q18, [x1], #16
3:
        ret
endfunc

//-----------------------------------------------------------------------------
// Streaming 2-phase 3:2 (3 src px -> 2 dst px) 10/12-bit NEON downscalers
// Uses hardware ld3 {v0,v1,v2} (24 contiguous src px -> 3 stride-3 lanes)
// and st2 {v28,v29} (16 interleaved dst px = 8 even + 8 odd) with zero
// scatter/gather and zero callee-saved registers.
//-----------------------------------------------------------------------------

// Common epilogue for 10to15 3:2 kernels: shift, clamp to 32767, narrow, st2
.macro HSCALE10_3TO2_EPILOGUE
        mov             v0.16b, v24.16b
        mov             v1.16b, v25.16b
        mov             v2.16b, v26.16b

        sshl            v16.4s, v16.4s, v20.4s
        sshl            v17.4s, v17.4s, v20.4s
        sshl            v18.4s, v18.4s, v20.4s
        sshl            v19.4s, v19.4s, v20.4s
        smin            v16.4s, v16.4s, v21.4s
        smin            v17.4s, v17.4s, v21.4s
        smin            v18.4s, v18.4s, v21.4s
        smin            v19.4s, v19.4s, v21.4s
        xtn             v28.4h, v16.4s
        xtn2            v28.8h, v17.4s
        xtn             v29.4h, v18.4s
        xtn2            v29.8h, v19.4s
        st2             {v28.8h, v29.8h}, [x1], #32
.endm

// Bilinear 3:2 (eff_e=3, eff_o=3, d=2, span=5)
// void ff_hscale10to15_3to2_e3_o3_d2_neon_asm(int sh, int16_t *dst, int n16,
//                                             const uint16_t *src,
//                                             const int16_t *fe, const int16_t *fo)
function ff_hscale10to15_3to2_e3_o3_d2_neon_asm, export=1
        cmp             w2, #0
        b.le            2f
        neg             w6, w0
        dup             v20.4s, w6
        mov             w6, #32767
        dup             v21.4s, w6
        ldr             d4, [x4]                // fe[0..2]
        ldr             d5, [x5]                // fo[0..2]
        ld3             {v0.8h, v1.8h, v2.8h}, [x3], #48
1:
        ld3             {v24.8h, v25.8h, v26.8h}, [x3], #48
        smull           v16.4s, v0.4h,  v4.h[0]
        smull2          v17.4s, v0.8h,  v4.h[0]
        smull           v18.4s, v2.4h,  v5.h[0]
        smull2          v19.4s, v2.8h,  v5.h[0]
        smlal           v16.4s, v1.4h,  v4.h[1]
        smlal2          v17.4s, v1.8h,  v4.h[1]
        ext             v22.16b, v0.16b, v24.16b, #2
        ext             v23.16b, v1.16b, v25.16b, #2
        smlal           v16.4s, v2.4h,  v4.h[2]
        smlal2          v17.4s, v2.8h,  v4.h[2]
        smlal           v18.4s, v22.4h, v5.h[1]
        smlal2          v19.4s, v22.8h, v5.h[1]
        smlal           v18.4s, v23.4h, v5.h[2]
        smlal2          v19.4s, v23.8h, v5.h[2]
        HSCALE10_3TO2_EPILOGUE
        subs            w2, w2, #1
        b.gt            1b
2:
        ret
endfunc

// Bicubic 3:2 (eff_e=6, eff_o=6, d=1, span=7)
// void ff_hscale10to15_3to2_e6_o6_d1_neon_asm(int sh, int16_t *dst, int n16,
//                                             const uint16_t *src,
//                                             const int16_t *fe, const int16_t *fo)
function ff_hscale10to15_3to2_e6_o6_d1_neon_asm, export=1
        cmp             w2, #0
        b.le            2f
        neg             w6, w0
        dup             v20.4s, w6
        mov             w6, #32767
        dup             v21.4s, w6
        ldr             q4, [x4]                // fe[0..5]
        ldr             q5, [x5]                // fo[0..5]
        ld3             {v0.8h, v1.8h, v2.8h}, [x3], #48
1:
        ld3             {v24.8h, v25.8h, v26.8h}, [x3], #48
        smull           v16.4s, v0.4h,  v4.h[0] // p=0: E
        smull2          v17.4s, v0.8h,  v4.h[0]
        smull           v18.4s, v1.4h,  v5.h[0] // p=1: O
        smull2          v19.4s, v1.8h,  v5.h[0]
        smlal           v16.4s, v1.4h,  v4.h[1] // p=1: E
        smlal2          v17.4s, v1.8h,  v4.h[1]
        smlal           v18.4s, v2.4h,  v5.h[1] // p=2: O
        smlal2          v19.4s, v2.8h,  v5.h[1]
        smlal           v16.4s, v2.4h,  v4.h[2] // p=2: E
        smlal2          v17.4s, v2.8h,  v4.h[2]

        ext             v22.16b, v0.16b, v24.16b, #2
        ext             v23.16b, v1.16b, v25.16b, #2
        ext             v27.16b, v2.16b, v26.16b, #2
        smlal           v16.4s, v22.4h, v4.h[3] // p=3: E, O
        smlal2          v17.4s, v22.8h, v4.h[3]
        smlal           v18.4s, v22.4h, v5.h[2]
        smlal2          v19.4s, v22.8h, v5.h[2]
        smlal           v16.4s, v23.4h, v4.h[4] // p=4: E, O
        smlal2          v17.4s, v23.8h, v4.h[4]
        smlal           v18.4s, v23.4h, v5.h[3]
        smlal2          v19.4s, v23.8h, v5.h[3]
        ext             v22.16b, v0.16b, v24.16b, #4
        smlal           v16.4s, v27.4h, v4.h[5] // p=5: E, O
        smlal2          v17.4s, v27.8h, v4.h[5]
        smlal           v18.4s, v27.4h, v5.h[4]
        smlal2          v19.4s, v27.8h, v5.h[4]
        smlal           v18.4s, v22.4h, v5.h[5] // p=6: O
        smlal2          v19.4s, v22.8h, v5.h[5]

        HSCALE10_3TO2_EPILOGUE
        subs            w2, w2, #1
        b.gt            1b
2:
        ret
endfunc

// Lanczos3 3:2 (eff_e=9, eff_o=9, d=2, span=11) — 4K->1440p, 1080p->720p, 6K->4K!
// void ff_hscale10to15_3to2_e9_o9_d2_neon_asm(int sh, int16_t *dst, int n16,
//                                             const uint16_t *src,
//                                             const int16_t *fe, const int16_t *fo)
function ff_hscale10to15_3to2_e9_o9_d2_neon_asm, export=1
        cmp             w2, #0
        b.le            2f
        neg             w6, w0
        dup             v20.4s, w6
        mov             w6, #32767
        dup             v21.4s, w6
        ldr             q4, [x4]                // fe[0..7]
        ldr             h6, [x4, #16]           // fe[8]
        ldr             q5, [x5]                // fo[0..7]
        ldr             h7, [x5, #16]           // fo[8]
        ld3             {v0.8h, v1.8h, v2.8h}, [x3], #48
1:
        ld3             {v24.8h, v25.8h, v26.8h}, [x3], #48
        smull           v16.4s, v0.4h,  v4.h[0] // p=0: E
        smull2          v17.4s, v0.8h,  v4.h[0]
        smull           v18.4s, v2.4h,  v5.h[0] // p=2: O
        smull2          v19.4s, v2.8h,  v5.h[0]
        smlal           v16.4s, v1.4h,  v4.h[1] // p=1: E
        smlal2          v17.4s, v1.8h,  v4.h[1]
        ext             v22.16b, v0.16b, v24.16b, #2
        ext             v23.16b, v1.16b, v25.16b, #2
        ext             v27.16b, v2.16b, v26.16b, #2
        smlal           v16.4s, v2.4h,  v4.h[2] // p=2: E
        smlal2          v17.4s, v2.8h,  v4.h[2]

        smlal           v18.4s, v22.4h, v5.h[1] // p=3: O, E
        smlal2          v19.4s, v22.8h, v5.h[1]
        smlal           v16.4s, v22.4h, v4.h[3]
        smlal2          v17.4s, v22.8h, v4.h[3]

        smlal           v18.4s, v23.4h, v5.h[2] // p=4: O, E
        smlal2          v19.4s, v23.8h, v5.h[2]
        smlal           v16.4s, v23.4h, v4.h[4]
        smlal2          v17.4s, v23.8h, v4.h[4]

        ext             v22.16b, v0.16b, v24.16b, #4
        ext             v23.16b, v1.16b, v25.16b, #4
        smlal           v18.4s, v27.4h, v5.h[3] // p=5: O, E
        smlal2          v19.4s, v27.8h, v5.h[3]
        smlal           v16.4s, v27.4h, v4.h[5]
        smlal2          v17.4s, v27.8h, v4.h[5]

        ext             v27.16b, v2.16b, v26.16b, #4
        smlal           v18.4s, v22.4h, v5.h[4] // p=6: O, E
        smlal2          v19.4s, v22.8h, v5.h[4]
        smlal           v16.4s, v22.4h, v4.h[6]
        smlal2          v17.4s, v22.8h, v4.h[6]

        ext             v22.16b, v0.16b, v24.16b, #6
        smlal           v18.4s, v23.4h, v5.h[5] // p=7: O, E
        smlal2          v19.4s, v23.8h, v5.h[5]
        smlal           v16.4s, v23.4h, v4.h[7]
        smlal2          v17.4s, v23.8h, v4.h[7]

        ext             v23.16b, v1.16b, v25.16b, #6
        smlal           v18.4s, v27.4h, v5.h[6] // p=8: O, E
        smlal2          v19.4s, v27.8h, v5.h[6]
        smlal           v16.4s, v27.4h, v6.h[0]
        smlal2          v17.4s, v27.8h, v6.h[0]

        smlal           v18.4s, v22.4h, v5.h[7] // p=9: O
        smlal2          v19.4s, v22.8h, v5.h[7]
        smlal           v18.4s, v23.4h, v7.h[0] // p=10: O
        smlal2          v19.4s, v23.8h, v7.h[0]

        HSCALE10_3TO2_EPILOGUE
        subs            w2, w2, #1
        b.gt            1b
2:
        ret
endfunc

// General 3:2 for any fs <= 12, d in {1, 2} using pre-padded 16-elem fe_pad, fo_pad
// void ff_hscale10to15_3to2_gen14_neon_asm(int sh, int16_t *dst, int n16,
//                                          const uint16_t *src,
//                                          const int16_t *fe_pad, const int16_t *fo_pad)
function ff_hscale10to15_3to2_gen14_neon_asm, export=1
        cmp             w2, #0
        b.le            2f
        neg             w6, w0
        dup             v20.4s, w6
        mov             w6, #32767
        dup             v21.4s, w6
        ldp             q4, q5, [x4]            // fe_pad[0..7], fe_pad[8..13]
        ldp             q6, q7, [x5]            // fo_pad[0..7], fo_pad[8..13]
        ld3             {v0.8h, v1.8h, v2.8h}, [x3], #48
1:
        ld3             {v24.8h, v25.8h, v26.8h}, [x3], #48
        smull           v16.4s, v0.4h,  v4.h[0] // p=0
        smull2          v17.4s, v0.8h,  v4.h[0]
        smull           v18.4s, v0.4h,  v6.h[0]
        smull2          v19.4s, v0.8h,  v6.h[0]

        smlal           v16.4s, v1.4h,  v4.h[1] // p=1
        smlal2          v17.4s, v1.8h,  v4.h[1]
        smlal           v18.4s, v1.4h,  v6.h[1]
        smlal2          v19.4s, v1.8h,  v6.h[1]

        ext             v22.16b, v0.16b, v24.16b, #2
        ext             v23.16b, v1.16b, v25.16b, #2
        ext             v27.16b, v2.16b, v26.16b, #2
        smlal           v16.4s, v2.4h,  v4.h[2] // p=2
        smlal2          v17.4s, v2.8h,  v4.h[2]
        smlal           v18.4s, v2.4h,  v6.h[2]
        smlal2          v19.4s, v2.8h,  v6.h[2]

        smlal           v16.4s, v22.4h, v4.h[3] // p=3
        smlal2          v17.4s, v22.8h, v4.h[3]
        smlal           v18.4s, v22.4h, v6.h[3]
        smlal2          v19.4s, v22.8h, v6.h[3]

        smlal           v16.4s, v23.4h, v4.h[4] // p=4
        smlal2          v17.4s, v23.8h, v4.h[4]
        smlal           v18.4s, v23.4h, v6.h[4]
        smlal2          v19.4s, v23.8h, v6.h[4]

        ext             v22.16b, v0.16b, v24.16b, #4
        ext             v23.16b, v1.16b, v25.16b, #4
        smlal           v16.4s, v27.4h, v4.h[5] // p=5
        smlal2          v17.4s, v27.8h, v4.h[5]
        smlal           v18.4s, v27.4h, v6.h[5]
        smlal2          v19.4s, v27.8h, v6.h[5]

        ext             v27.16b, v2.16b, v26.16b, #4
        smlal           v16.4s, v22.4h, v4.h[6] // p=6
        smlal2          v17.4s, v22.8h, v4.h[6]
        smlal           v18.4s, v22.4h, v6.h[6]
        smlal2          v19.4s, v22.8h, v6.h[6]

        ext             v22.16b, v0.16b, v24.16b, #6
        smlal           v16.4s, v23.4h, v4.h[7] // p=7
        smlal2          v17.4s, v23.8h, v4.h[7]
        smlal           v18.4s, v23.4h, v6.h[7]
        smlal2          v19.4s, v23.8h, v6.h[7]

        ext             v23.16b, v1.16b, v25.16b, #6
        smlal           v16.4s, v27.4h, v5.h[0] // p=8
        smlal2          v17.4s, v27.8h, v5.h[0]
        smlal           v18.4s, v27.4h, v7.h[0]
        smlal2          v19.4s, v27.8h, v7.h[0]

        ext             v27.16b, v2.16b, v26.16b, #6
        smlal           v16.4s, v22.4h, v5.h[1] // p=9
        smlal2          v17.4s, v22.8h, v5.h[1]
        smlal           v18.4s, v22.4h, v7.h[1]
        smlal2          v19.4s, v22.8h, v7.h[1]

        ext             v22.16b, v0.16b, v24.16b, #8
        smlal           v16.4s, v23.4h, v5.h[2] // p=10
        smlal2          v17.4s, v23.8h, v5.h[2]
        smlal           v18.4s, v23.4h, v7.h[2]
        smlal2          v19.4s, v23.8h, v7.h[2]

        ext             v23.16b, v1.16b, v25.16b, #8
        smlal           v16.4s, v27.4h, v5.h[3] // p=11
        smlal2          v17.4s, v27.8h, v5.h[3]
        smlal           v18.4s, v27.4h, v7.h[3]
        smlal2          v19.4s, v27.8h, v7.h[3]

        smlal           v16.4s, v22.4h, v5.h[4] // p=12
        smlal2          v17.4s, v22.8h, v5.h[4]
        smlal           v18.4s, v22.4h, v7.h[4]
        smlal2          v19.4s, v22.8h, v7.h[4]

        smlal           v16.4s, v23.4h, v5.h[5] // p=13
        smlal2          v17.4s, v23.8h, v5.h[5]
        smlal           v18.4s, v23.4h, v7.h[5]
        smlal2          v19.4s, v23.8h, v7.h[5]

        HSCALE10_3TO2_EPILOGUE
        subs            w2, w2, #1
        b.gt            1b
2:
        ret
endfunc

//-----------------------------------------------------------------------------
// Signed 16x16->32 smlal generic hscale kernels for <=14-bit src (arbitrary ratios)
// Replaces 32-bit uxtl+sxtl+mla (6 ops/8 taps) with smlal+smlal2 (2 ops/8 taps)
// and eliminates callee-saved d8..d11 spills in X4.
//-----------------------------------------------------------------------------

function ff_hscale14to15_4_neon_asm, export=1
        // w0 = shift, x1 = dst, w2 = dstW, x3 = src, x4 = filter, x5 = filterPos, w6 = filterSize
        mov             w7, #32767
        dup             v18.4s, w7
        neg             w7, w0
        dup             v17.4s, w7

        cmp             w2, #16
        b.lt            2f

        ldp             w8,  w9,  [x5]
        ldp             w10, w11, [x5, #8]
        ldp             w12, w13, [x5, #16]
        ldp             w14, w15, [x5, #24]
        add             x5, x5, #32
        ldp             q28, q29, [x4], #32
        ldp             q30, q31, [x4], #32
        lsl             x8,  x8,  #1
        lsl             x9,  x9,  #1
        lsl             x10, x10, #1
        lsl             x11, x11, #1
        lsl             x12, x12, #1
        lsl             x13, x13, #1
        lsl             x14, x14, #1
        lsl             x15, x15, #1

        ldr             d0, [x3, x8]
        ldr             d1, [x3, x9]
        ldr             d2, [x3, x10]
        ldr             d3, [x3, x11]
        ldr             d4, [x3, x12]
        ldr             d5, [x3, x13]
        ldr             d6, [x3, x14]
        ldr             d7, [x3, x15]
1:
        ins             v0.d[1], v1.d[0]
        ins             v2.d[1], v3.d[0]
        ins             v4.d[1], v5.d[0]
        ins             v6.d[1], v7.d[0]

        smull           v20.4s, v0.4h, v28.4h
        smull2          v21.4s, v0.8h, v28.8h
        ldp             w8,  w9,  [x5]
        smull           v22.4s, v2.4h, v29.4h
        smull2          v23.4s, v2.8h, v29.8h
        ldp             w10, w11, [x5, #8]
        smull           v24.4s, v4.4h, v30.4h
        smull2          v25.4s, v4.8h, v30.8h
        ldp             w12, w13, [x5, #16]
        smull           v26.4s, v6.4h, v31.4h
        smull2          v27.4s, v6.8h, v31.8h
        ldp             w14, w15, [x5, #24]
        sub             w2, w2, #8
        add             x5, x5, #32

        ldp             q28, q29, [x4], #32
        lsl             x8,  x8,  #1
        lsl             x9,  x9,  #1
        lsl             x10, x10, #1
        lsl             x11, x11, #1
        ldp             q30, q31, [x4], #32
        lsl             x12, x12, #1
        lsl             x13, x13, #1
        lsl             x14, x14, #1
        lsl             x15, x15, #1

        addp            v20.4s, v20.4s, v21.4s
        ldr             d0, [x3, x8]
        addp            v22.4s, v22.4s, v23.4s
        ldr             d1, [x3, x9]
        addp            v24.4s, v24.4s, v25.4s
        ldr             d2, [x3, x10]
        addp            v26.4s, v26.4s, v27.4s
        ldr             d3, [x3, x11]
        addp            v20.4s, v20.4s, v22.4s
        ldr             d4, [x3, x12]
        addp            v21.4s, v24.4s, v26.4s
        ldr             d5, [x3, x13]
        cmp             w2, #16
        sshl            v20.4s, v20.4s, v17.4s
        ldr             d6, [x3, x14]
        sshl            v21.4s, v21.4s, v17.4s
        ldr             d7, [x3, x15]
        smin            v20.4s, v20.4s, v18.4s
        smin            v21.4s, v21.4s, v18.4s
        xtn             v20.4h, v20.4s
        xtn2            v20.8h, v21.4s
        str             q20, [x1], #16
        b.ge            1b

        ins             v0.d[1], v1.d[0]
        ins             v2.d[1], v3.d[0]
        ins             v4.d[1], v5.d[0]
        ins             v6.d[1], v7.d[0]
        smull           v20.4s, v0.4h, v28.4h
        smull2          v21.4s, v0.8h, v28.8h
        smull           v22.4s, v2.4h, v29.4h
        smull2          v23.4s, v2.8h, v29.8h
        smull           v24.4s, v4.4h, v30.4h
        smull2          v25.4s, v4.8h, v30.8h
        smull           v26.4s, v6.4h, v31.4h
        smull2          v27.4s, v6.8h, v31.8h
        subs            w2, w2, #8
        addp            v20.4s, v20.4s, v21.4s
        addp            v22.4s, v22.4s, v23.4s
        addp            v24.4s, v24.4s, v25.4s
        addp            v26.4s, v26.4s, v27.4s
        addp            v0.4s,  v20.4s, v22.4s
        addp            v1.4s,  v24.4s, v26.4s
        sshl            v0.4s,  v0.4s,  v17.4s
        sshl            v1.4s,  v1.4s,  v17.4s
        smin            v0.4s,  v0.4s,  v18.4s
        smin            v1.4s,  v1.4s,  v18.4s
        xtn             v0.4h,  v0.4s
        xtn2            v0.8h,  v1.4s
        str             q0, [x1], #16
        cbnz            w2, 2f
        ret
2:
        cbz             w2, 3f
20:
        ldr             w8, [x5], #4
        add             x9, x3, x8, lsl #1
        ldr             d0, [x9]
        ldr             d31, [x4], #8
        smull           v5.4s, v0.4h, v31.4h
        addv            s0, v5.4s
        sshl            v0.4s, v0.4s, v17.4s
        smin            v0.4s, v0.4s, v18.4s
        st1             {v0.h}[0], [x1], #2
        subs            w2, w2, #1
        b.gt            20b
3:
        ret
endfunc

function ff_hscale14to15_X8_neon_asm, export=1
        // w0 = shift, x1 = dst, w2 = dstW, x3 = src, x4 = filter, x5 = filterPos, w6 = filterSize
        mov             w7, #32767
        dup             v20.4s, w7
        neg             w7, w0
        dup             v21.4s, w7
        sbfiz           x7, x6, #1, #32         // filterSize * 2
1:
        ldp             w8,  w10, [x5]
        ldp             w11, w9,  [x5, #8]
        add             x5, x5, #16
        mov             x16, x4
        add             x12, x16, x7
        add             x13, x12, x7
        add             x4,  x13, x7
        movi            v0.16b, #0
        movi            v1.16b, #0
        movi            v2.16b, #0
        movi            v3.16b, #0
        add             x17, x3, x8,  lsl #1
        add             x8,  x3, x10, lsl #1
        add             x10, x3, x11, lsl #1
        add             x11, x3, x9,  lsl #1
        mov             w15, w6
2:
        ldr             q4,  [x17], #16
        ldr             q5,  [x16], #16
        ldr             q6,  [x8],  #16
        ldr             q7,  [x12], #16
        smlal           v0.4s, v4.4h,  v5.4h
        smlal2          v0.4s, v4.8h,  v5.8h
        ldr             q16, [x10], #16
        ldr             q17, [x13], #16
        smlal           v1.4s, v6.4h,  v7.4h
        smlal2          v1.4s, v6.8h,  v7.8h
        ldr             q18, [x11], #16
        ldr             q19, [x4],  #16
        subs            w15, w15, #8
        smlal           v2.4s, v16.4h, v17.4h
        smlal2          v2.4s, v16.8h, v17.8h
        smlal           v3.4s, v18.4h, v19.4h
        smlal2          v3.4s, v18.8h, v19.8h
        b.gt            2b

        addp            v0.4s, v0.4s, v1.4s
        addp            v2.4s, v2.4s, v3.4s
        addp            v0.4s, v0.4s, v2.4s
        subs            w2, w2, #4
        sshl            v0.4s, v0.4s, v21.4s
        smin            v0.4s, v0.4s, v20.4s
        xtn             v0.4h, v0.4s
        str             d0, [x1], #8
        b.gt            1b
        ret
endfunc

function ff_hscale14to15_X4_neon_asm, export=1
        // w0 = shift, x1 = dst, w2 = dstW, x3 = src, x4 = filter, x5 = filterPos, w6 = filterSize
        mov             w7, #32767
        dup             v21.4s, w7
        neg             w7, w0
        dup             v20.4s, w7
        sbfiz           x7, x6, #1, #32         // filterSize * 2
1:
        ldp             w8,  w9,  [x5]
        ldp             w10, w11, [x5, #8]
        add             x5, x5, #16
        movi            v16.16b, #0
        movi            v17.16b, #0
        movi            v18.16b, #0
        movi            v19.16b, #0
        mov             x12, x4
        add             x13, x4,  x7
        add             x14, x13, x7
        add             x15, x14, x7
        add             x8,  x3, x8,  lsl #1
        add             x9,  x3, x9,  lsl #1
        add             x10, x3, x10, lsl #1
        add             x11, x3, x11, lsl #1
        mov             w0, w6
        mov             x16, xzr
2:
        ldr             q4,  [x8],  #16
        ldr             q31, [x12, x16]
        ldr             q5,  [x9],  #16
        ldr             q30, [x13, x16]
        smlal           v16.4s, v4.4h, v31.4h
        smlal2          v16.4s, v4.8h, v31.8h
        ldr             q6,  [x10], #16
        ldr             q29, [x14, x16]
        smlal           v17.4s, v5.4h, v30.4h
        smlal2          v17.4s, v5.8h, v30.8h
        ldr             q7,  [x11], #16
        ldr             q28, [x15, x16]
        sub             w0, w0, #8
        smlal           v18.4s, v6.4h, v29.4h
        smlal2          v18.4s, v6.8h, v29.8h
        cmp             w0, #8
        add             x16, x16, #16
        smlal           v19.4s, v7.4h, v28.4h
        smlal2          v19.4s, v7.8h, v28.8h
        b.ge            2b

        sub             x17, x7, #8
        ldr             d4,  [x8]
        ldr             d31, [x12, x17]
        ldr             d5,  [x9]
        ldr             d30, [x13, x17]
        smlal           v16.4s, v4.4h, v31.4h
        smlal           v17.4s, v5.4h, v30.4h
        ldr             d6,  [x10]
        ldr             d29, [x14, x17]
        ldr             d7,  [x11]
        ldr             d28, [x15, x17]
        smlal           v18.4s, v6.4h, v29.4h
        smlal           v19.4s, v7.4h, v28.4h

        addp            v16.4s, v16.4s, v17.4s
        addp            v18.4s, v18.4s, v19.4s
        addp            v16.4s, v16.4s, v18.4s
        subs            w2, w2, #4
        sshl            v16.4s, v16.4s, v20.4s
        smin            v16.4s, v16.4s, v21.4s
        xtn             v16.4h, v16.4s
        str             d16, [x1], #8
        add             x4, x4, x7, lsl #2
        b.gt            1b
        ret
endfunc

//-----------------------------------------------------------------------------
// Streaming 16-bit (16to19) NEON horizontal scaling fast-paths:
//   1. ff_hscale16to19_1_id_neon_asm: exact 1:1 identity scale
//   2. ff_hscale16to19_{4,8,12}_half_neon_asm: exact 2:1 constant filter (ld2 + hoisted sxtl + mla)
//   3. ff_hscale16to19_3to2_{e3_o3_d2,e6_o6_d1,e9_o9_d2}_neon_asm: streaming ld3 + shared uxtl + st2
//-----------------------------------------------------------------------------

// void ff_hscale16to19_1_id_neon_asm(int shift_left, int32_t *dst, int dstW, const uint8_t *src)
function ff_hscale16to19_1_id_neon_asm, export=1
        cmp             w2, #0
        b.le            4f
        dup             v16.4s, w0
        mov             w4, #0xffff
        movk            w4, #7, lsl #16         // (1 << 19) - 1 = 524287
        dup             v17.4s, w4

        cmp             w2, #16
        b.lt            2f
1:
        ldp             q0, q1, [x3], #32
        uxtl            v2.4s,  v0.4h
        uxtl2           v3.4s,  v0.8h
        uxtl            v4.4s,  v1.4h
        uxtl2           v5.4s,  v1.8h
        ushl            v2.4s,  v2.4s, v16.4s
        ushl            v3.4s,  v3.4s, v16.4s
        ushl            v4.4s,  v4.4s, v16.4s
        ushl            v5.4s,  v5.4s, v16.4s
        umin            v2.4s,  v2.4s, v17.4s
        umin            v3.4s,  v3.4s, v17.4s
        umin            v4.4s,  v4.4s, v17.4s
        umin            v5.4s,  v5.4s, v17.4s
        sub             w2, w2, #16
        stp             q2, q3, [x1], #32
        stp             q4, q5, [x1], #32
        cmp             w2, #16
        b.ge            1b
2:
        cmp             w2, #8
        b.lt            3f
        ldr             q0, [x3], #16
        uxtl            v2.4s,  v0.4h
        uxtl2           v3.4s,  v0.8h
        ushl            v2.4s,  v2.4s, v16.4s
        ushl            v3.4s,  v3.4s, v16.4s
        umin            v2.4s,  v2.4s, v17.4s
        umin            v3.4s,  v3.4s, v17.4s
        stp             q2, q3, [x1], #32
        sub             w2, w2, #8
3:
        cbz             w2, 4f
30:
        ldrh            w5, [x3], #2
        lsl             w5, w5, w0
        cmp             w5, w4
        csel            w5, w4, w5, gt
        str             w5, [x1], #4
        subs            w2, w2, #1
        b.gt            30b
4:
        ret
endfunc

.macro HSCALE16TO19_HALF_TAP src_v, filt_v, lane, is_first=0
        uxtl            v22.4s, \src_v\().4h
        uxtl2           v23.4s, \src_v\().8h
    .if \is_first
        mul             v16.4s, v22.4s, \filt_v\().s[\lane]
        mul             v17.4s, v23.4s, \filt_v\().s[\lane]
    .else
        mla             v16.4s, v22.4s, \filt_v\().s[\lane]
        mla             v17.4s, v23.4s, \filt_v\().s[\lane]
    .endif
.endm

// void ff_hscale16to19_4_half_neon_asm(int sh, int32_t *dst, int n8,
//                                      const uint16_t *src, const int16_t *filter)
function ff_hscale16to19_4_half_neon_asm, export=1
        cmp             w2, #0
        b.le            2f
        neg             w5, w0
        dup             v20.4s, w5
        mov             w5, #0xffff
        movk            w5, #7, lsl #16
        dup             v21.4s, w5
        ldr             d4, [x4]
        sxtl            v4.4s, v4.4h            // f[0..3]
        ld2             {v0.8h, v1.8h}, [x3], #32
1:
        ld2             {v2.8h, v3.8h}, [x3], #32
        HSCALE16TO19_HALF_TAP v0, v4, 0, 1
        HSCALE16TO19_HALF_TAP v1, v4, 1
        ext             v24.16b, v0.16b, v2.16b, #2
        ext             v25.16b, v1.16b, v3.16b, #2
        HSCALE16TO19_HALF_TAP v24, v4, 2
        HSCALE16TO19_HALF_TAP v25, v4, 3
        mov             v0.16b, v2.16b
        mov             v1.16b, v3.16b
        sshl            v16.4s, v16.4s, v20.4s
        sshl            v17.4s, v17.4s, v20.4s
        smin            v16.4s, v16.4s, v21.4s
        smin            v17.4s, v17.4s, v21.4s
        stp             q16, q17, [x1], #32
        subs            w2, w2, #1
        b.gt            1b
2:
        ret
endfunc

// void ff_hscale16to19_8_half_neon_asm(int sh, int32_t *dst, int n8,
//                                      const uint16_t *src, const int16_t *filter)
function ff_hscale16to19_8_half_neon_asm, export=1
        cmp             w2, #0
        b.le            2f
        neg             w5, w0
        dup             v20.4s, w5
        mov             w5, #0xffff
        movk            w5, #7, lsl #16
        dup             v21.4s, w5
        ldr             q4, [x4]
        sxtl2           v5.4s, v4.8h            // f[4..7]
        sxtl            v4.4s, v4.4h            // f[0..3]
        ld2             {v0.8h, v1.8h}, [x3], #32
1:
        ld2             {v2.8h, v3.8h}, [x3], #32
        HSCALE16TO19_HALF_TAP v0, v4, 0, 1
        HSCALE16TO19_HALF_TAP v1, v4, 1
        ext             v24.16b, v0.16b, v2.16b, #2
        ext             v25.16b, v1.16b, v3.16b, #2
        HSCALE16TO19_HALF_TAP v24, v4, 2
        HSCALE16TO19_HALF_TAP v25, v4, 3
        ext             v24.16b, v0.16b, v2.16b, #4
        ext             v25.16b, v1.16b, v3.16b, #4
        HSCALE16TO19_HALF_TAP v24, v5, 0
        HSCALE16TO19_HALF_TAP v25, v5, 1
        ext             v24.16b, v0.16b, v2.16b, #6
        ext             v25.16b, v1.16b, v3.16b, #6
        HSCALE16TO19_HALF_TAP v24, v5, 2
        HSCALE16TO19_HALF_TAP v25, v5, 3
        mov             v0.16b, v2.16b
        mov             v1.16b, v3.16b
        sshl            v16.4s, v16.4s, v20.4s
        sshl            v17.4s, v17.4s, v20.4s
        smin            v16.4s, v16.4s, v21.4s
        smin            v17.4s, v17.4s, v21.4s
        stp             q16, q17, [x1], #32
        subs            w2, w2, #1
        b.gt            1b
2:
        ret
endfunc

// void ff_hscale16to19_12_half_neon_asm(int sh, int32_t *dst, int n8,
//                                       const uint16_t *src, const int16_t *filter)
function ff_hscale16to19_12_half_neon_asm, export=1
        cmp             w2, #0
        b.le            2f
        neg             w5, w0
        dup             v20.4s, w5
        mov             w5, #0xffff
        movk            w5, #7, lsl #16
        dup             v21.4s, w5
        ldr             q4, [x4]
        ldr             d6, [x4, #16]
        sxtl2           v5.4s, v4.8h            // f[4..7]
        sxtl            v4.4s, v4.4h            // f[0..3]
        sxtl            v6.4s, v6.4h            // f[8..11]
        ld2             {v0.8h, v1.8h}, [x3], #32
1:
        ld2             {v2.8h, v3.8h}, [x3], #32
        HSCALE16TO19_HALF_TAP v0, v4, 0, 1
        HSCALE16TO19_HALF_TAP v1, v4, 1
        ext             v24.16b, v0.16b, v2.16b, #2
        ext             v25.16b, v1.16b, v3.16b, #2
        HSCALE16TO19_HALF_TAP v24, v4, 2
        HSCALE16TO19_HALF_TAP v25, v4, 3
        ext             v24.16b, v0.16b, v2.16b, #4
        ext             v25.16b, v1.16b, v3.16b, #4
        HSCALE16TO19_HALF_TAP v24, v5, 0
        HSCALE16TO19_HALF_TAP v25, v5, 1
        ext             v24.16b, v0.16b, v2.16b, #6
        ext             v25.16b, v1.16b, v3.16b, #6
        HSCALE16TO19_HALF_TAP v24, v5, 2
        HSCALE16TO19_HALF_TAP v25, v5, 3
        ext             v24.16b, v0.16b, v2.16b, #8
        ext             v25.16b, v1.16b, v3.16b, #8
        HSCALE16TO19_HALF_TAP v24, v6, 0
        HSCALE16TO19_HALF_TAP v25, v6, 1
        ext             v24.16b, v0.16b, v2.16b, #10
        ext             v25.16b, v1.16b, v3.16b, #10
        HSCALE16TO19_HALF_TAP v24, v6, 2
        HSCALE16TO19_HALF_TAP v25, v6, 3
        mov             v0.16b, v2.16b
        mov             v1.16b, v3.16b
        sshl            v16.4s, v16.4s, v20.4s
        sshl            v17.4s, v17.4s, v20.4s
        smin            v16.4s, v16.4s, v21.4s
        smin            v17.4s, v17.4s, v21.4s
        stp             q16, q17, [x1], #32
        subs            w2, w2, #1
        b.gt            1b
2:
        ret
endfunc

.macro HSCALE16TO19_3TO2_EPILOGUE
        mov             v0.16b, v24.16b
        mov             v1.16b, v25.16b
        mov             v2.16b, v26.16b
        sshl            v16.4s, v16.4s, v20.4s
        sshl            v17.4s, v17.4s, v20.4s
        sshl            v18.4s, v18.4s, v20.4s
        sshl            v19.4s, v19.4s, v20.4s
        smin            v16.4s, v16.4s, v21.4s
        smin            v17.4s, v17.4s, v21.4s
        smin            v18.4s, v18.4s, v21.4s
        smin            v19.4s, v19.4s, v21.4s
        zip1            v28.4s, v16.4s, v18.4s
        zip2            v29.4s, v16.4s, v18.4s
        zip1            v30.4s, v17.4s, v19.4s
        zip2            v31.4s, v17.4s, v19.4s
        stp             q28, q29, [x1], #32
        stp             q30, q31, [x1], #32
.endm

.macro HSCALE16TO19_3TO2_BOTH src_v, fe_v, fe_l, fo_v, fo_l, first_o=0
        uxtl            v22.4s, \src_v\().4h
        uxtl2           v23.4s, \src_v\().8h
        mla             v16.4s, v22.4s, \fe_v\().s[\fe_l]
        mla             v17.4s, v23.4s, \fe_v\().s[\fe_l]
    .if \first_o
        mul             v18.4s, v22.4s, \fo_v\().s[\fo_l]
        mul             v19.4s, v23.4s, \fo_v\().s[\fo_l]
    .else
        mla             v18.4s, v22.4s, \fo_v\().s[\fo_l]
        mla             v19.4s, v23.4s, \fo_v\().s[\fo_l]
    .endif
.endm

// Bilinear 3:2 16to19 (eff_e=3, eff_o=3, d=2)
function ff_hscale16to19_3to2_e3_o3_d2_neon_asm, export=1
        cmp             w2, #0
        b.le            2f
        neg             w6, w0
        dup             v20.4s, w6
        mov             w6, #0xffff
        movk            w6, #7, lsl #16
        dup             v21.4s, w6
        ldr             d4, [x4]
        ldr             d6, [x5]
        sxtl            v4.4s, v4.4h
        sxtl            v6.4s, v6.4h
        ld3             {v0.8h, v1.8h, v2.8h}, [x3], #48
1:
        ld3             {v24.8h, v25.8h, v26.8h}, [x3], #48
        uxtl            v22.4s, v0.4h
        uxtl2           v23.4s, v0.8h
        mul             v16.4s, v22.4s, v4.s[0]
        mul             v17.4s, v23.4s, v4.s[0]
        uxtl            v22.4s, v1.4h
        uxtl2           v23.4s, v1.8h
        mla             v16.4s, v22.4s, v4.s[1]
        mla             v17.4s, v23.4s, v4.s[1]
        HSCALE16TO19_3TO2_BOTH v2, v4, 2, v6, 0, 1
        ext             v27.16b, v0.16b, v24.16b, #2
        uxtl            v22.4s, v27.4h
        uxtl2           v23.4s, v27.8h
        mla             v18.4s, v22.4s, v6.s[1]
        mla             v19.4s, v23.4s, v6.s[1]
        ext             v27.16b, v1.16b, v25.16b, #2
        uxtl            v22.4s, v27.4h
        uxtl2           v23.4s, v27.8h
        mla             v18.4s, v22.4s, v6.s[2]
        mla             v19.4s, v23.4s, v6.s[2]
        HSCALE16TO19_3TO2_EPILOGUE
        subs            w2, w2, #1
        b.gt            1b
2:
        ret
endfunc

// Bicubic 3:2 16to19 (eff_e=6, eff_o=6, d=1)
function ff_hscale16to19_3to2_e6_o6_d1_neon_asm, export=1
        cmp             w2, #0
        b.le            2f
        neg             w6, w0
        dup             v20.4s, w6
        mov             w6, #0xffff
        movk            w6, #7, lsl #16
        dup             v21.4s, w6
        ldr             q4, [x4]
        ldr             q6, [x5]
        sxtl2           v5.4s, v4.8h            // fe[4..5]
        sxtl            v4.4s, v4.4h            // fe[0..3]
        sxtl2           v7.4s, v6.8h            // fo[4..5]
        sxtl            v6.4s, v6.4h            // fo[0..3]
        ld3             {v0.8h, v1.8h, v2.8h}, [x3], #48
1:
        ld3             {v24.8h, v25.8h, v26.8h}, [x3], #48
        uxtl            v22.4s, v0.4h
        uxtl2           v23.4s, v0.8h
        mul             v16.4s, v22.4s, v4.s[0] // p=0: E
        mul             v17.4s, v23.4s, v4.s[0]
        HSCALE16TO19_3TO2_BOTH v1, v4, 1, v6, 0, 1 // p=1
        HSCALE16TO19_3TO2_BOTH v2, v4, 2, v6, 1    // p=2
        ext             v27.16b, v0.16b, v24.16b, #2
        HSCALE16TO19_3TO2_BOTH v27, v4, 3, v6, 2   // p=3
        ext             v27.16b, v1.16b, v25.16b, #2
        HSCALE16TO19_3TO2_BOTH v27, v5, 0, v6, 3   // p=4
        ext             v27.16b, v2.16b, v26.16b, #2
        HSCALE16TO19_3TO2_BOTH v27, v5, 1, v7, 0   // p=5
        ext             v27.16b, v0.16b, v24.16b, #4
        uxtl            v22.4s, v27.4h
        uxtl2           v23.4s, v27.8h
        mla             v18.4s, v22.4s, v7.s[1] // p=6: O
        mla             v19.4s, v23.4s, v7.s[1]
        HSCALE16TO19_3TO2_EPILOGUE
        subs            w2, w2, #1
        b.gt            1b
2:
        ret
endfunc

// Lanczos3 3:2 16to19 (eff_e=9, eff_o=9, d=2) — 4K16->1440p!
function ff_hscale16to19_3to2_e9_o9_d2_neon_asm, export=1
        cmp             w2, #0
        b.le            2f
        neg             w6, w0
        dup             v20.4s, w6
        mov             w6, #0xffff
        movk            w6, #7, lsl #16
        dup             v21.4s, w6
        ldr             q4, [x4]
        ldr             q6, [x5]
        ldrsh           w7, [x4, #16]           // fe[8]
        ldrsh           w8, [x5, #16]           // fo[8]
        sxtl2           v5.4s, v4.8h            // fe[4..7]
        sxtl            v4.4s, v4.4h            // fe[0..3]
        sxtl2           v7.4s, v6.8h            // fo[4..7]
        sxtl            v6.4s, v6.4h            // fo[0..3]
        ins             v3.s[0], w7             // v3.s[0] = fe[8]
        ins             v3.s[1], w8             // v3.s[1] = fo[8]
        ld3             {v0.8h, v1.8h, v2.8h}, [x3], #48
1:
        ld3             {v24.8h, v25.8h, v26.8h}, [x3], #48
        uxtl            v22.4s, v0.4h
        uxtl2           v23.4s, v0.8h
        mul             v16.4s, v22.4s, v4.s[0] // p=0: E
        mul             v17.4s, v23.4s, v4.s[0]
        uxtl            v22.4s, v1.4h
        uxtl2           v23.4s, v1.8h
        mla             v16.4s, v22.4s, v4.s[1] // p=1: E
        mla             v17.4s, v23.4s, v4.s[1]
        HSCALE16TO19_3TO2_BOTH v2, v4, 2, v6, 0, 1 // p=2
        ext             v27.16b, v0.16b, v24.16b, #2
        HSCALE16TO19_3TO2_BOTH v27, v4, 3, v6, 1   // p=3
        ext             v27.16b, v1.16b, v25.16b, #2
        HSCALE16TO19_3TO2_BOTH v27, v5, 0, v6, 2   // p=4
        ext             v27.16b, v2.16b, v26.16b, #2
        HSCALE16TO19_3TO2_BOTH v27, v5, 1, v6, 3   // p=5
        ext             v27.16b, v0.16b, v24.16b, #4
        HSCALE16TO19_3TO2_BOTH v27, v5, 2, v7, 0   // p=6
        ext             v27.16b, v1.16b, v25.16b, #4
        HSCALE16TO19_3TO2_BOTH v27, v5, 3, v7, 1   // p=7
        ext             v27.16b, v2.16b, v26.16b, #4
        HSCALE16TO19_3TO2_BOTH v27, v3, 0, v7, 2   // p=8
        ext             v27.16b, v0.16b, v24.16b, #6
        uxtl            v22.4s, v27.4h
        uxtl2           v23.4s, v27.8h
        mla             v18.4s, v22.4s, v7.s[3] // p=9: O
        mla             v19.4s, v23.4s, v7.s[3]
        ext             v27.16b, v1.16b, v25.16b, #6
        uxtl            v22.4s, v27.4h
        uxtl2           v23.4s, v27.8h
        mla             v18.4s, v22.4s, v3.s[1] // p=10: O
        mla             v19.4s, v23.4s, v3.s[1]
        HSCALE16TO19_3TO2_EPILOGUE
        subs            w2, w2, #1
        b.gt            1b
2:
        ret
endfunc

//-----------------------------------------------------------------------------
// Deckard AArch64 NEON 8-bit Gather-Free Streaming Horizontal Scalers
//   1. ff_hscale8to{15,19}_1_id_neon_asm: exact 1:1 identity scale
//   2. ff_hscale8to{15,19}_{4,8,12}_half_neon_asm: exact 2:1 constant filter (ld2, 16px/iter)
//   3. ff_hscale8to{15,19}_3to2_{e3_o3_d2,e6_o6_d1,e9_o9_d2,gen14}_neon_asm: streaming ld3 3:2
//-----------------------------------------------------------------------------

// void ff_hscale8to15_1_id_neon_asm(int16_t *dst, int dstW, const uint8_t *src)
function ff_hscale8to15_1_id_neon_asm, export=1
        cmp             w1, #0
        b.le            4f
        cmp             w1, #32
        b.lt            2f
1:
        ldp             q0, q1, [x2], #32
        ushll           v2.8h,  v0.8b,  #7
        ushll2          v3.8h,  v0.16b, #7
        ushll           v4.8h,  v1.8b,  #7
        ushll2          v5.8h,  v1.16b, #7
        sub             w1, w1, #32
        stp             q2, q3, [x0], #32
        stp             q4, q5, [x0], #32
        cmp             w1, #32
        b.ge            1b
2:
        cmp             w1, #16
        b.lt            25f
        ldr             q0, [x2], #16
        ushll           v2.8h,  v0.8b,  #7
        ushll2          v3.8h,  v0.16b, #7
        stp             q2, q3, [x0], #32
        sub             w1, w1, #16
25:
        cmp             w1, #8
        b.lt            3f
        ldr             d0, [x2], #8
        ushll           v2.8h,  v0.8b,  #7
        str             q2, [x0], #16
        sub             w1, w1, #8
3:
        cbz             w1, 4f
30:
        ldrb            w3, [x2], #1
        lsl             w3, w3, #7
        strh            w3, [x0], #2
        subs            w1, w1, #1
        b.gt            30b
4:
        ret
endfunc

// void ff_hscale8to19_1_id_neon_asm(int32_t *dst, int dstW, const uint8_t *src)
function ff_hscale8to19_1_id_neon_asm, export=1
        cmp             w1, #0
        b.le            4f
        cmp             w1, #16
        b.lt            2f
1:
        ldr             q0, [x2], #16
        ushll           v2.8h,  v0.8b,  #7
        ushll2          v3.8h,  v0.16b, #7
        ushll           v4.4s,  v2.4h,  #4
        ushll2          v5.4s,  v2.8h,  #4
        ushll           v6.4s,  v3.4h,  #4
        ushll2          v7.4s,  v3.8h,  #4
        sub             w1, w1, #16
        stp             q4, q5, [x0], #32
        stp             q6, q7, [x0], #32
        cmp             w1, #16
        b.ge            1b
2:
        cmp             w1, #8
        b.lt            3f
        ldr             d0, [x2], #8
        ushll           v2.8h,  v0.8b,  #7
        ushll           v4.4s,  v2.4h,  #4
        ushll2          v5.4s,  v2.8h,  #4
        stp             q4, q5, [x0], #32
        sub             w1, w1, #8
3:
        cbz             w1, 4f
30:
        ldrb            w3, [x2], #1
        lsl             w3, w3, #11
        str             w3, [x0], #4
        subs            w1, w1, #1
        b.gt            30b
4:
        ret
endfunc

.macro HSCALE8_HALF_BODY taps
        ld2             {v22.16b, v23.16b}, [x2], #32
        uxtl2           v28.8h, v22.16b
        uxtl            v22.8h, v22.8b
        uxtl2           v29.8h, v23.16b
        uxtl            v23.8h, v23.8b

        smull           v16.4s, v0.4h,  v6.h[0]
        smull2          v17.4s, v0.8h,  v6.h[0]
        smull           v18.4s, v2.4h,  v6.h[0]
        smull2          v19.4s, v2.8h,  v6.h[0]
        smlal           v16.4s, v1.4h,  v6.h[1]
        smlal2          v17.4s, v1.8h,  v6.h[1]
        smlal           v18.4s, v3.4h,  v6.h[1]
        smlal2          v19.4s, v3.8h,  v6.h[1]

        ext             v4.16b,  v0.16b, v2.16b,  #2
        ext             v5.16b,  v1.16b, v3.16b,  #2
        ext             v24.16b, v2.16b, v22.16b, #2
        ext             v25.16b, v3.16b, v23.16b, #2
        smlal           v16.4s, v4.4h,  v6.h[2]
        smlal2          v17.4s, v4.8h,  v6.h[2]
        smlal           v18.4s, v24.4h, v6.h[2]
        smlal2          v19.4s, v24.8h, v6.h[2]
        smlal           v16.4s, v5.4h,  v6.h[3]
        smlal2          v17.4s, v5.8h,  v6.h[3]
        smlal           v18.4s, v25.4h, v6.h[3]
        smlal2          v19.4s, v25.8h, v6.h[3]

    .if \taps >= 8
        ext             v4.16b,  v0.16b, v2.16b,  #4
        ext             v5.16b,  v1.16b, v3.16b,  #4
        ext             v24.16b, v2.16b, v22.16b, #4
        ext             v25.16b, v3.16b, v23.16b, #4
        smlal           v16.4s, v4.4h,  v6.h[4]
        smlal2          v17.4s, v4.8h,  v6.h[4]
        smlal           v18.4s, v24.4h, v6.h[4]
        smlal2          v19.4s, v24.8h, v6.h[4]
        smlal           v16.4s, v5.4h,  v6.h[5]
        smlal2          v17.4s, v5.8h,  v6.h[5]
        smlal           v18.4s, v25.4h, v6.h[5]
        smlal2          v19.4s, v25.8h, v6.h[5]

        ext             v4.16b,  v0.16b, v2.16b,  #6
        ext             v5.16b,  v1.16b, v3.16b,  #6
        ext             v24.16b, v2.16b, v22.16b, #6
        ext             v25.16b, v3.16b, v23.16b, #6
        smlal           v16.4s, v4.4h,  v6.h[6]
        smlal2          v17.4s, v4.8h,  v6.h[6]
        smlal           v18.4s, v24.4h, v6.h[6]
        smlal2          v19.4s, v24.8h, v6.h[6]
        smlal           v16.4s, v5.4h,  v6.h[7]
        smlal2          v17.4s, v5.8h,  v6.h[7]
        smlal           v18.4s, v25.4h, v6.h[7]
        smlal2          v19.4s, v25.8h, v6.h[7]
    .endif

    .if \taps >= 12
        ext             v4.16b,  v0.16b, v2.16b,  #8
        ext             v5.16b,  v1.16b, v3.16b,  #8
        ext             v24.16b, v2.16b, v22.16b, #8
        ext             v25.16b, v3.16b, v23.16b, #8
        smlal           v16.4s, v4.4h,  v7.h[0]
        smlal2          v17.4s, v4.8h,  v7.h[0]
        smlal           v18.4s, v24.4h, v7.h[0]
        smlal2          v19.4s, v24.8h, v7.h[0]
        smlal           v16.4s, v5.4h,  v7.h[1]
        smlal2          v17.4s, v5.8h,  v7.h[1]
        smlal           v18.4s, v25.4h, v7.h[1]
        smlal2          v19.4s, v25.8h, v7.h[1]

        ext             v4.16b,  v0.16b, v2.16b,  #10
        ext             v5.16b,  v1.16b, v3.16b,  #10
        ext             v24.16b, v2.16b, v22.16b, #10
        ext             v25.16b, v3.16b, v23.16b, #10
        smlal           v16.4s, v4.4h,  v7.h[2]
        smlal2          v17.4s, v4.8h,  v7.h[2]
        smlal           v18.4s, v24.4h, v7.h[2]
        smlal2          v19.4s, v24.8h, v7.h[2]
        smlal           v16.4s, v5.4h,  v7.h[3]
        smlal2          v17.4s, v5.8h,  v7.h[3]
        smlal           v18.4s, v25.4h, v7.h[3]
        smlal2          v19.4s, v25.8h, v7.h[3]
    .endif

        mov             v0.16b, v22.16b
        mov             v1.16b, v23.16b
        mov             v2.16b, v28.16b
        mov             v3.16b, v29.16b
.endm

.macro DEFINE_HSCALE8_HALF taps
// void ff_hscale8to15_<taps>_half_neon_asm(int16_t *dst, int n16, const uint8_t *src, const int16_t *filter)
function ff_hscale8to15_\taps\()_half_neon_asm, export=1
        cmp             w1, #0
        b.le            2f
    .if \taps == 4
        ldr             d6, [x3]
    .elseif \taps == 8
        ldr             q6, [x3]
    .else
        ldr             q6, [x3]
        ldr             d7, [x3, #16]
    .endif
        ld2             {v0.16b, v1.16b}, [x2], #32
        uxtl2           v2.8h, v0.16b
        uxtl            v0.8h, v0.8b
        uxtl2           v3.8h, v1.16b
        uxtl            v1.8h, v1.8b
1:
        HSCALE8_HALF_BODY \taps
        sqshrn          v26.4h, v16.4s, #7
        sqshrn2         v26.8h, v17.4s, #7
        sqshrn          v27.4h, v18.4s, #7
        sqshrn2         v27.8h, v19.4s, #7
        stp             q26, q27, [x0], #32
        subs            w1, w1, #1
        b.gt            1b
2:
        ret
endfunc

// void ff_hscale8to19_<taps>_half_neon_asm(int32_t *dst, int n16, const uint8_t *src, const int16_t *filter)
function ff_hscale8to19_\taps\()_half_neon_asm, export=1
        cmp             w1, #0
        b.le            2f
        mov             w4, #0xffff
        movk            w4, #7, lsl #16
        dup             v20.4s, w4
    .if \taps == 4
        ldr             d6, [x3]
    .elseif \taps == 8
        ldr             q6, [x3]
    .else
        ldr             q6, [x3]
        ldr             d7, [x3, #16]
    .endif
        ld2             {v0.16b, v1.16b}, [x2], #32
        uxtl2           v2.8h, v0.16b
        uxtl            v0.8h, v0.8b
        uxtl2           v3.8h, v1.16b
        uxtl            v1.8h, v1.8b
1:
        HSCALE8_HALF_BODY \taps
        sshr            v16.4s, v16.4s, #3
        sshr            v17.4s, v17.4s, #3
        sshr            v18.4s, v18.4s, #3
        sshr            v19.4s, v19.4s, #3
        smin            v16.4s, v16.4s, v20.4s
        smin            v17.4s, v17.4s, v20.4s
        smin            v18.4s, v18.4s, v20.4s
        smin            v19.4s, v19.4s, v20.4s
        stp             q16, q17, [x0], #32
        stp             q18, q19, [x0], #32
        subs            w1, w1, #1
        b.gt            1b
2:
        ret
endfunc
.endm

DEFINE_HSCALE8_HALF 4
DEFINE_HSCALE8_HALF 8
DEFINE_HSCALE8_HALF 12

.macro HSCALE8_3TO2_EPILOGUE outbits
        mov             v0.16b, v24.16b
        mov             v1.16b, v25.16b
        mov             v2.16b, v26.16b
    .if \outbits == 15
        sqshrn          v28.4h, v16.4s, #7
        sqshrn2         v28.8h, v17.4s, #7
        sqshrn          v29.4h, v18.4s, #7
        sqshrn2         v29.8h, v19.4s, #7
        st2             {v28.8h, v29.8h}, [x0], #32
    .else
        sshr            v16.4s, v16.4s, #3
        sshr            v17.4s, v17.4s, #3
        sshr            v18.4s, v18.4s, #3
        sshr            v19.4s, v19.4s, #3
        smin            v16.4s, v16.4s, v21.4s
        smin            v17.4s, v17.4s, v21.4s
        smin            v18.4s, v18.4s, v21.4s
        smin            v19.4s, v19.4s, v21.4s
        zip1            v28.4s, v16.4s, v18.4s
        zip2            v29.4s, v16.4s, v18.4s
        zip1            v30.4s, v17.4s, v19.4s
        zip2            v31.4s, v17.4s, v19.4s
        stp             q28, q29, [x0], #32
        stp             q30, q31, [x0], #32
    .endif
.endm

.macro DEFINE_HSCALE8_3TO2 outbits
// Bilinear 3:2 (eff_e<=3, eff_o<=3, d=2)
function ff_hscale8to\outbits\()_3to2_e3_o3_d2_neon_asm, export=1
        cmp             w1, #0
        b.le            2f
    .if \outbits == 19
        mov             w5, #0xffff
        movk            w5, #7, lsl #16
        dup             v21.4s, w5
    .endif
        ldr             d4, [x3]
        ldr             d5, [x4]
        ld3             {v0.8b, v1.8b, v2.8b}, [x2], #24
        uxtl            v0.8h, v0.8b
        uxtl            v1.8h, v1.8b
        uxtl            v2.8h, v2.8b
1:
        ld3             {v24.8b, v25.8b, v26.8b}, [x2], #24
        uxtl            v24.8h, v24.8b
        uxtl            v25.8h, v25.8b
        uxtl            v26.8h, v26.8b
        smull           v16.4s, v0.4h,  v4.h[0]
        smull2          v17.4s, v0.8h,  v4.h[0]
        smull           v18.4s, v2.4h,  v5.h[0]
        smull2          v19.4s, v2.8h,  v5.h[0]
        smlal           v16.4s, v1.4h,  v4.h[1]
        smlal2          v17.4s, v1.8h,  v4.h[1]
        ext             v22.16b, v0.16b, v24.16b, #2
        ext             v23.16b, v1.16b, v25.16b, #2
        smlal           v16.4s, v2.4h,  v4.h[2]
        smlal2          v17.4s, v2.8h,  v4.h[2]
        smlal           v18.4s, v22.4h, v5.h[1]
        smlal2          v19.4s, v22.8h, v5.h[1]
        smlal           v18.4s, v23.4h, v5.h[2]
        smlal2          v19.4s, v23.8h, v5.h[2]
        HSCALE8_3TO2_EPILOGUE \outbits
        subs            w1, w1, #1
        b.gt            1b
2:
        ret
endfunc

// Bicubic 3:2 (eff_e<=6, eff_o<=6, d=1)
function ff_hscale8to\outbits\()_3to2_e6_o6_d1_neon_asm, export=1
        cmp             w1, #0
        b.le            2f
    .if \outbits == 19
        mov             w5, #0xffff
        movk            w5, #7, lsl #16
        dup             v21.4s, w5
    .endif
        ldr             q4, [x3]
        ldr             q5, [x4]
        ld3             {v0.8b, v1.8b, v2.8b}, [x2], #24
        uxtl            v0.8h, v0.8b
        uxtl            v1.8h, v1.8b
        uxtl            v2.8h, v2.8b
1:
        ld3             {v24.8b, v25.8b, v26.8b}, [x2], #24
        uxtl            v24.8h, v24.8b
        uxtl            v25.8h, v25.8b
        uxtl            v26.8h, v26.8b
        smull           v16.4s, v0.4h,  v4.h[0]
        smull2          v17.4s, v0.8h,  v4.h[0]
        smull           v18.4s, v1.4h,  v5.h[0]
        smull2          v19.4s, v1.8h,  v5.h[0]
        smlal           v16.4s, v1.4h,  v4.h[1]
        smlal2          v17.4s, v1.8h,  v4.h[1]
        smlal           v18.4s, v2.4h,  v5.h[1]
        smlal2          v19.4s, v2.8h,  v5.h[1]
        smlal           v16.4s, v2.4h,  v4.h[2]
        smlal2          v17.4s, v2.8h,  v4.h[2]
        ext             v22.16b, v0.16b, v24.16b, #2
        ext             v23.16b, v1.16b, v25.16b, #2
        ext             v27.16b, v2.16b, v26.16b, #2
        smlal           v16.4s, v22.4h, v4.h[3]
        smlal2          v17.4s, v22.8h, v4.h[3]
        smlal           v18.4s, v22.4h, v5.h[2]
        smlal2          v19.4s, v22.8h, v5.h[2]
        smlal           v16.4s, v23.4h, v4.h[4]
        smlal2          v17.4s, v23.8h, v4.h[4]
        smlal           v18.4s, v23.4h, v5.h[3]
        smlal2          v19.4s, v23.8h, v5.h[3]
        ext             v22.16b, v0.16b, v24.16b, #4
        smlal           v16.4s, v27.4h, v4.h[5]
        smlal2          v17.4s, v27.8h, v4.h[5]
        smlal           v18.4s, v27.4h, v5.h[4]
        smlal2          v19.4s, v27.8h, v5.h[4]
        smlal           v18.4s, v22.4h, v5.h[5]
        smlal2          v19.4s, v22.8h, v5.h[5]
        HSCALE8_3TO2_EPILOGUE \outbits
        subs            w1, w1, #1
        b.gt            1b
2:
        ret
endfunc

// Lanczos3 3:2 (eff_e<=9, eff_o<=9, d=2)
function ff_hscale8to\outbits\()_3to2_e9_o9_d2_neon_asm, export=1
        cmp             w1, #0
        b.le            2f
    .if \outbits == 19
        mov             w5, #0xffff
        movk            w5, #7, lsl #16
        dup             v21.4s, w5
    .endif
        ldr             q4, [x3]
        ldr             h6, [x3, #16]
        ldr             q5, [x4]
        ldr             h7, [x4, #16]
        ld3             {v0.8b, v1.8b, v2.8b}, [x2], #24
        uxtl            v0.8h, v0.8b
        uxtl            v1.8h, v1.8b
        uxtl            v2.8h, v2.8b
1:
        ld3             {v24.8b, v25.8b, v26.8b}, [x2], #24
        uxtl            v24.8h, v24.8b
        uxtl            v25.8h, v25.8b
        uxtl            v26.8h, v26.8b
        smull           v16.4s, v0.4h,  v4.h[0]
        smull2          v17.4s, v0.8h,  v4.h[0]
        smull           v18.4s, v2.4h,  v5.h[0]
        smull2          v19.4s, v2.8h,  v5.h[0]
        smlal           v16.4s, v1.4h,  v4.h[1]
        smlal2          v17.4s, v1.8h,  v4.h[1]
        ext             v22.16b, v0.16b, v24.16b, #2
        ext             v23.16b, v1.16b, v25.16b, #2
        ext             v27.16b, v2.16b, v26.16b, #2
        smlal           v16.4s, v2.4h,  v4.h[2]
        smlal2          v17.4s, v2.8h,  v4.h[2]
        smlal           v18.4s, v22.4h, v5.h[1]
        smlal2          v19.4s, v22.8h, v5.h[1]
        smlal           v16.4s, v22.4h, v4.h[3]
        smlal2          v17.4s, v22.8h, v4.h[3]
        smlal           v18.4s, v23.4h, v5.h[2]
        smlal2          v19.4s, v23.8h, v5.h[2]
        smlal           v16.4s, v23.4h, v4.h[4]
        smlal2          v17.4s, v23.8h, v4.h[4]
        ext             v22.16b, v0.16b, v24.16b, #4
        ext             v23.16b, v1.16b, v25.16b, #4
        smlal           v18.4s, v27.4h, v5.h[3]
        smlal2          v19.4s, v27.8h, v5.h[3]
        smlal           v16.4s, v27.4h, v4.h[5]
        smlal2          v17.4s, v27.8h, v4.h[5]
        ext             v27.16b, v2.16b, v26.16b, #4
        smlal           v18.4s, v22.4h, v5.h[4]
        smlal2          v19.4s, v22.8h, v5.h[4]
        smlal           v16.4s, v22.4h, v4.h[6]
        smlal2          v17.4s, v22.8h, v4.h[6]
        ext             v22.16b, v0.16b, v24.16b, #6
        smlal           v18.4s, v23.4h, v5.h[5]
        smlal2          v19.4s, v23.8h, v5.h[5]
        smlal           v16.4s, v23.4h, v4.h[7]
        smlal2          v17.4s, v23.8h, v4.h[7]
        ext             v23.16b, v1.16b, v25.16b, #6
        smlal           v18.4s, v27.4h, v5.h[6]
        smlal2          v19.4s, v27.8h, v5.h[6]
        smlal           v16.4s, v27.4h, v6.h[0]
        smlal2          v17.4s, v27.8h, v6.h[0]
        smlal           v18.4s, v22.4h, v5.h[7]
        smlal2          v19.4s, v22.8h, v5.h[7]
        smlal           v18.4s, v23.4h, v7.h[0]
        smlal2          v19.4s, v23.8h, v7.h[0]
        HSCALE8_3TO2_EPILOGUE \outbits
        subs            w1, w1, #1
        b.gt            1b
2:
        ret
endfunc

// General 3:2 (any fs<=12, d in {1,2})
function ff_hscale8to\outbits\()_3to2_gen14_neon_asm, export=1
        cmp             w1, #0
        b.le            2f
    .if \outbits == 19
        mov             w5, #0xffff
        movk            w5, #7, lsl #16
        dup             v21.4s, w5
    .endif
        ldp             q4, q5, [x3]
        ldp             q6, q7, [x4]
        ld3             {v0.8b, v1.8b, v2.8b}, [x2], #24
        uxtl            v0.8h, v0.8b
        uxtl            v1.8h, v1.8b
        uxtl            v2.8h, v2.8b
1:
        ld3             {v24.8b, v25.8b, v26.8b}, [x2], #24
        uxtl            v24.8h, v24.8b
        uxtl            v25.8h, v25.8b
        uxtl            v26.8h, v26.8b
        smull           v16.4s, v0.4h,  v4.h[0]
        smull2          v17.4s, v0.8h,  v4.h[0]
        smull           v18.4s, v0.4h,  v6.h[0]
        smull2          v19.4s, v0.8h,  v6.h[0]
        smlal           v16.4s, v1.4h,  v4.h[1]
        smlal2          v17.4s, v1.8h,  v4.h[1]
        smlal           v18.4s, v1.4h,  v6.h[1]
        smlal2          v19.4s, v1.8h,  v6.h[1]
        ext             v22.16b, v0.16b, v24.16b, #2
        ext             v23.16b, v1.16b, v25.16b, #2
        ext             v27.16b, v2.16b, v26.16b, #2
        smlal           v16.4s, v2.4h,  v4.h[2]
        smlal2          v17.4s, v2.8h,  v4.h[2]
        smlal           v18.4s, v2.4h,  v6.h[2]
        smlal2          v19.4s, v2.8h,  v6.h[2]
        smlal           v16.4s, v22.4h, v4.h[3]
        smlal2          v17.4s, v22.8h, v4.h[3]
        smlal           v18.4s, v22.4h, v6.h[3]
        smlal2          v19.4s, v22.8h, v6.h[3]
        smlal           v16.4s, v23.4h, v4.h[4]
        smlal2          v17.4s, v23.8h, v4.h[4]
        smlal           v18.4s, v23.4h, v6.h[4]
        smlal2          v19.4s, v23.8h, v6.h[4]
        ext             v22.16b, v0.16b, v24.16b, #4
        ext             v23.16b, v1.16b, v25.16b, #4
        smlal           v16.4s, v27.4h, v4.h[5]
        smlal2          v17.4s, v27.8h, v4.h[5]
        smlal           v18.4s, v27.4h, v6.h[5]
        smlal2          v19.4s, v27.8h, v6.h[5]
        ext             v27.16b, v2.16b, v26.16b, #4
        smlal           v16.4s, v22.4h, v4.h[6]
        smlal2          v17.4s, v22.8h, v4.h[6]
        smlal           v18.4s, v22.4h, v6.h[6]
        smlal2          v19.4s, v22.8h, v6.h[6]
        ext             v22.16b, v0.16b, v24.16b, #6
        smlal           v16.4s, v23.4h, v4.h[7]
        smlal2          v17.4s, v23.8h, v4.h[7]
        smlal           v18.4s, v23.4h, v6.h[7]
        smlal2          v19.4s, v23.8h, v6.h[7]
        ext             v23.16b, v1.16b, v25.16b, #6
        smlal           v16.4s, v27.4h, v5.h[0]
        smlal2          v17.4s, v27.8h, v5.h[0]
        smlal           v18.4s, v27.4h, v7.h[0]
        smlal2          v19.4s, v27.8h, v7.h[0]
        ext             v27.16b, v2.16b, v26.16b, #6
        smlal           v16.4s, v22.4h, v5.h[1]
        smlal2          v17.4s, v22.8h, v5.h[1]
        smlal           v18.4s, v22.4h, v7.h[1]
        smlal2          v19.4s, v22.8h, v7.h[1]
        ext             v22.16b, v0.16b, v24.16b, #8
        smlal           v16.4s, v23.4h, v5.h[2]
        smlal2          v17.4s, v23.8h, v5.h[2]
        smlal           v18.4s, v23.4h, v7.h[2]
        smlal2          v19.4s, v23.8h, v7.h[2]
        ext             v23.16b, v1.16b, v25.16b, #8
        smlal           v16.4s, v27.4h, v5.h[3]
        smlal2          v17.4s, v27.8h, v5.h[3]
        smlal           v18.4s, v27.4h, v7.h[3]
        smlal2          v19.4s, v27.8h, v7.h[3]
        smlal           v16.4s, v22.4h, v5.h[4]
        smlal2          v17.4s, v22.8h, v5.h[4]
        smlal           v18.4s, v22.4h, v7.h[4]
        smlal2          v19.4s, v22.8h, v7.h[4]
        smlal           v16.4s, v23.4h, v5.h[5]
        smlal2          v17.4s, v23.8h, v5.h[5]
        smlal           v18.4s, v23.4h, v7.h[5]
        smlal2          v19.4s, v23.8h, v7.h[5]
        HSCALE8_3TO2_EPILOGUE \outbits
        subs            w1, w1, #1
        b.gt            1b
2:
        ret
endfunc
.endm

DEFINE_HSCALE8_3TO2 15
DEFINE_HSCALE8_3TO2 19
