/*
 * Copyright (c) 2024 Zhao Zhili <quinkblack@foxmail.com>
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

.macro alf_luma_filter_pixel index, pix_size, addr1, addr2, offset1, offset2
    .if \pix_size == 1
        ldur            d3, [\addr1, #\offset1]
        ldur            d4, [\addr2, #\offset2]
        uxtl            v6.8h, v3.8b
        uxtl            v7.8h, v4.8b
    .else
        ldur            q6, [\addr1, #(2*\offset1)]
        ldur            q7, [\addr2, #(2*\offset2)]
    .endif
    .if \index < 8
        dup             v17.4h, v0.h[\index]        // clip_L
        dup             v26.4h, v22.h[\index]       // clip_R
    .else
        dup             v17.4h, v0.h[\index - 8]
        dup             v26.4h, v22.h[\index - 8]
    .endif
        ins             v17.d[1], v26.d[0]
        neg             v18.8h, v17.8h              // -clip

        sub             v6.8h, v6.8h, v5.8h
        sub             v7.8h, v7.8h, v5.8h
        smin            v6.8h, v6.8h, v17.8h
        smin            v7.8h, v7.8h, v17.8h
        smax            v6.8h, v6.8h, v18.8h
        smax            v7.8h, v7.8h, v18.8h
        add             v6.8h, v6.8h, v7.8h
    .if \index < 8
        smlal           v20.4s, v6.4h, v1.h[\index]
        smlal2          v21.4s, v6.8h, v2.h[\index]
    .else
        smlal           v20.4s, v6.4h, v1.h[\index - 8]
        smlal2          v21.4s, v6.8h, v2.h[\index - 8]
    .endif
.endm

/* x0: dst
 * x1: pp
 * x2: filter
 * x3: clip
 * w4: is_near_vb
 * w5: pix_max
 */
.macro alf_filter_luma_kernel, pix_size
        dst             .req x0
        pp              .req x1
        filter          .req x2
        clip            .req x3
        is_near_vb      .req w4
        pix_max         .req w5
    .if \pix_size > 1
        dup             v25.8h, pix_max             // pix_max
    .endif
        ldr             q0, [clip]                  // clip_L[0..7]
        ldr             q1, [filter]                // filter_L[0..7]
        ldur            q22, [clip, #24]            // clip_R[0..7]
        ldur            q2, [filter, #24]           // filter_R[0..7]

        ldr             x5, [pp]                    // x5: p0
        ldr             x6, [pp, #(5*8)]            // x6: p5
        ldr             x7, [pp, #(6*8)]            // x7: p6

    .if \pix_size == 1
        ldr             d3, [x5]                    // curr
    .else
        ldr             q5, [x5]                    // curr
    .endif
        movi            v20.4s, #64
        cbz             is_near_vb, 1f
        movi            v20.4s, #2, lsl #8          // 512
1:
    .if \pix_size == 1
        uxtl            v5.8h, v3.8b
    .endif
        mov             v21.16b, v20.16b
        ldr             x8, [pp, #(3*8)]            // p3
        ldr             x9, [pp, #(4*8)]            // p4
        alf_luma_filter_pixel 0, \pix_size, x6, x7, 0, 0

        ldr             x6, [pp, #(1*8)]            // p1
        ldr             x7, [pp, #(2*8)]            // p2
        alf_luma_filter_pixel 1, \pix_size, x8, x9, 1, -1
        alf_luma_filter_pixel 2, \pix_size, x8, x9, 0, 0
        alf_luma_filter_pixel 3, \pix_size, x8, x9, -1, 1

        alf_luma_filter_pixel 4, \pix_size, x6, x7, 2, -2
        alf_luma_filter_pixel 5, \pix_size, x6, x7, 1, -1
        alf_luma_filter_pixel 6, \pix_size, x6, x7, 0, 0
        alf_luma_filter_pixel 7, \pix_size, x6, x7, -1, 1

        ldr             d0, [clip, #16]             // clip_L[8..11]
        ldr             d1, [filter, #16]           // filter_L[8..11]
        ldr             d22, [clip, #40]            // clip_R[8..11]
        ldr             d2, [filter, #40]           // filter_R[8..11]

        alf_luma_filter_pixel 8, \pix_size, x6, x7, -2, 2
        alf_luma_filter_pixel 9, \pix_size, x5, x5, 3, -3
        alf_luma_filter_pixel 10, \pix_size, x5, x5, 2, -2
        alf_luma_filter_pixel 11, \pix_size, x5, x5, 1, -1

        cbz             is_near_vb, 2f
        sshr            v20.4s, v20.4s, #10
        sshr            v21.4s, v21.4s, #10
        b               3f
2:
        sshr            v20.4s, v20.4s, #7
        sshr            v21.4s, v21.4s, #7
3:
        uxtl            v22.4s, v5.4h
        uxtl2           v23.4s, v5.8h
        add             v20.4s, v20.4s, v22.4s
        add             v21.4s, v21.4s, v23.4s
        sqxtun          v20.4h, v20.4s
        sqxtun2         v20.8h, v21.4s
    .if \pix_size == 1
        sqxtun          v20.8b, v20.8h
        str             d20, [dst]
    .else
        umin            v20.8h, v20.8h, v25.8h
        str             q20, [dst]
    .endif
        ret

        .unreq          dst
        .unreq          pp
        .unreq          filter
        .unreq          clip
        .unreq          is_near_vb
        .unreq          pix_max
.endm

// Single row update inside 4-row concurrent 8x4 luma block filter
.macro luma4_row_tap pix_size, fL, fR, idx, curr, slo, shi, pa, pb, off1, off2, ta, tb
    .if \pix_size == 1
        ldur            d\ta, [\pa, #\off1]
        ldur            d\tb, [\pb, #\off2]
        uxtl            v\ta\().8h, v\ta\().8b
        uxtl            v\tb\().8h, v\tb\().8b
    .else
        ldur            q\ta, [\pa, #(2*\off1)]
        ldur            q\tb, [\pb, #(2*\off2)]
    .endif
        sub             v\ta\().8h, v\ta\().8h, v\curr\().8h
        sub             v\tb\().8h, v\tb\().8h, v\curr\().8h
        smin            v\ta\().8h, v\ta\().8h, v6.8h
        smin            v\tb\().8h, v\tb\().8h, v6.8h
        smax            v\ta\().8h, v\ta\().8h, v7.8h
        smax            v\tb\().8h, v\tb\().8h, v7.8h
        add             v\ta\().8h, v\ta\().8h, v\tb\().8h
        smlal           v\slo\().4s, v\ta\().4h, \fL\().h[\idx]
        smlal2          v\shi\().4s, v\ta\().8h, \fR\().h[\idx]
.endm

// All 4 rows of an 8x4 block for one ALF tap: builds clip/-clip ONCE, indexed filter smlal/smlal2
.macro luma4_tap pix_size, fL, fR, idx, r0a, r0b, r1a, r1b, r2a, r2b, r3a, r3b, off1, off2
        dup             v6.4h, v4.h[\idx]
        dup             v7.4h, v5.h[\idx]
        ins             v6.d[1], v7.d[0]            // [clip_L[idx] x4, clip_R[idx] x4]
        neg             v7.8h, v6.8h                // [-clip_L[idx] x4, -clip_R[idx] x4]
        luma4_row_tap   \pix_size, \fL, \fR, \idx, 16, 20, 21, \r0a, \r0b, \off1, \off2, 28, 29
        luma4_row_tap   \pix_size, \fL, \fR, \idx, 17, 22, 23, \r1a, \r1b, \off1, \off2, 30, 31
        luma4_row_tap   \pix_size, \fL, \fR, \idx, 18, 24, 25, \r2a, \r2b, \off1, \off2, 28, 29
        luma4_row_tap   \pix_size, \fL, \fR, \idx, 19, 26, 27, \r3a, \r3b, \off1, \off2, 30, 31
.endm

/* void ff_vvc_alf_filter_luma_far_band_{8,10,12}_neon(
 *     uint8_t *dst, ptrdiff_t dst_stride, const uint8_t *src, ptrdiff_t src_stride,
 *     int width, const int16_t *filter, const int16_t *clip)
 * Zero callee-saved registers, zero stack frame!
 */
.macro alf_filter_luma_far_band bit_depth, pix_size
        // x7..x9 = r[-3..-1], x2 = r[0], x10..x15 = r[1..6]
        sub             x9,  x2,  x3
        sub             x8,  x9,  x3
        sub             x7,  x8,  x3
        add             x10, x2,  x3
        add             x11, x10, x3
        add             x12, x11, x3
        add             x13, x12, x3
        add             x14, x13, x3
        add             x15, x14, x3
1:
        ldr             q0,  [x5]                   // filter_L[0..7]
        ldr             d2,  [x5, #16]              // filter_L[8..11]
        ldur            q1,  [x5, #24]              // filter_R[0..7]
        ldr             d3,  [x5, #40]              // filter_R[8..11]
        add             x5,  x5,  #48
        ldr             q4,  [x6]                   // clip_L[0..7]
        ldur            q5,  [x6, #24]              // clip_R[0..7]

    .if \pix_size == 1
        ldr             d28, [x2]
        ldr             d29, [x10]
        ldr             d30, [x11]
        ldr             d31, [x12]
        uxtl            v16.8h, v28.8b              // curr0
        uxtl            v17.8h, v29.8b              // curr1
        uxtl            v18.8h, v30.8b              // curr2
        uxtl            v19.8h, v31.8b              // curr3
    .else
        ldr             q16, [x2]                   // curr0
        ldr             q17, [x10]                  // curr1
        ldr             q18, [x11]                  // curr2
        ldr             q19, [x12]                  // curr3
    .endif

        movi            v20.4s, #64
        movi            v21.4s, #64
        movi            v22.4s, #64
        movi            v23.4s, #64
        movi            v24.4s, #64
        movi            v25.4s, #64
        movi            v26.4s, #64
        movi            v27.4s, #64

        // Tap 0: (p5, 0), (p6, 0) -> (r[i+3], r[i-3])
        luma4_tap \pix_size, v0, v1, 0, x12, x7,  x13, x8,  x14, x9,  x15, x2,   0,  0
        // Taps 1..3: (p3, +1/0/-1), (p4, -1/0/+1) -> (r[i+2], r[i-2])
        luma4_tap \pix_size, v0, v1, 1, x11, x8,  x12, x9,  x13, x2,  x14, x10,  1, -1
        luma4_tap \pix_size, v0, v1, 2, x11, x8,  x12, x9,  x13, x2,  x14, x10,  0,  0
        luma4_tap \pix_size, v0, v1, 3, x11, x8,  x12, x9,  x13, x2,  x14, x10, -1,  1
        // Taps 4..7: (p1, +2/+1/0/-1), (p2, -2/-1/0/+1) -> (r[i+1], r[i-1])
        luma4_tap \pix_size, v0, v1, 4, x10, x9,  x11, x2,  x12, x10, x13, x11,  2, -2
        luma4_tap \pix_size, v0, v1, 5, x10, x9,  x11, x2,  x12, x10, x13, x11,  1, -1
        luma4_tap \pix_size, v0, v1, 6, x10, x9,  x11, x2,  x12, x10, x13, x11,  0,  0
        luma4_tap \pix_size, v0, v1, 7, x10, x9,  x11, x2,  x12, x10, x13, x11, -1,  1

        ldr             d4,  [x6, #16]              // clip_L[8..11]
        ldr             d5,  [x6, #40]              // clip_R[8..11]
        add             x6,  x6,  #48

        // Tap 8: (p1, -2), (p2, +2)
        luma4_tap \pix_size, v2, v3, 0, x10, x9,  x11, x2,  x12, x10, x13, x11, -2,  2
        // Taps 9..11: (p0, +3/+2/+1), (p0, -3/-2/-1)
        luma4_tap \pix_size, v2, v3, 1, x2,  x2,  x10, x10, x11, x11, x12, x12,  3, -3
        luma4_tap \pix_size, v2, v3, 2, x2,  x2,  x10, x10, x11, x11, x12, x12,  2, -2
        luma4_tap \pix_size, v2, v3, 3, x2,  x2,  x10, x10, x11, x11, x12, x12,  1, -1

        // Finish all 4 rows in parallel
        sshr            v20.4s, v20.4s, #7
        sshr            v21.4s, v21.4s, #7
        sshr            v22.4s, v22.4s, #7
        sshr            v23.4s, v23.4s, #7
        sshr            v24.4s, v24.4s, #7
        sshr            v25.4s, v25.4s, #7
        sshr            v26.4s, v26.4s, #7
        sshr            v27.4s, v27.4s, #7

        uxtl            v0.4s,  v16.4h
        uxtl2           v1.4s,  v16.8h
        uxtl            v2.4s,  v17.4h
        uxtl2           v3.4s,  v17.8h
        uxtl            v4.4s,  v18.4h
        uxtl2           v5.4s,  v18.8h
        uxtl            v6.4s,  v19.4h
        uxtl2           v7.4s,  v19.8h

        add             v20.4s, v20.4s, v0.4s
        add             v21.4s, v21.4s, v1.4s
        add             v22.4s, v22.4s, v2.4s
        add             v23.4s, v23.4s, v3.4s
        add             v24.4s, v24.4s, v4.4s
        add             v25.4s, v25.4s, v5.4s
        add             v26.4s, v26.4s, v6.4s
        add             v27.4s, v27.4s, v7.4s

        sqxtun          v20.4h, v20.4s
        sqxtun2         v20.8h, v21.4s
        sqxtun          v22.4h, v22.4s
        sqxtun2         v22.8h, v23.4s
        sqxtun          v24.4h, v24.4s
        sqxtun2         v24.8h, v25.4s
        sqxtun          v26.4h, v26.4s
        sqxtun2         v26.8h, v27.4s

        add             x16, x0,  x1
        add             x17, x16, x1
    .if \pix_size == 1
        sqxtun          v20.8b, v20.8h
        sqxtun          v22.8b, v22.8h
        sqxtun          v24.8b, v24.8h
        sqxtun          v26.8b, v26.8h
        str             d20, [x0]
        str             d22, [x16]
        str             d24, [x17]
        add             x17, x17, x1
        str             d26, [x17]
    .else
        .if \bit_depth == 10
        mvni            v28.8h, #0xfc, lsl #8       // 1023
        .else
        mvni            v28.8h, #0xf0, lsl #8       // 4095
        .endif
        umin            v20.8h, v20.8h, v28.8h
        umin            v22.8h, v22.8h, v28.8h
        umin            v24.8h, v24.8h, v28.8h
        umin            v26.8h, v26.8h, v28.8h
        str             q20, [x0]
        str             q22, [x16]
        str             q24, [x17]
        add             x17, x17, x1
        str             q26, [x17]
    .endif

        add             x0,  x0,  #(8*\pix_size)
        add             x2,  x2,  #(8*\pix_size)
        add             x7,  x7,  #(8*\pix_size)
        add             x8,  x8,  #(8*\pix_size)
        add             x9,  x9,  #(8*\pix_size)
        add             x10, x10, #(8*\pix_size)
        add             x11, x11, #(8*\pix_size)
        add             x12, x12, #(8*\pix_size)
        add             x13, x13, #(8*\pix_size)
        add             x14, x14, #(8*\pix_size)
        add             x15, x15, #(8*\pix_size)
        subs            w4,  w4,  #8
        b.gt            1b
        ret
.endm

// Full-block VVC ALF Chroma helpers: filter[0..5] in v0.8h, clip[0..5] in v16..v21, -clip in v22..v27
.macro alf_chroma_tap16_8 k, clip_v, nclip_v, pa, pb, off1, off2
        ldur            q28, [\pa, #\off1]
        ldur            q29, [\pb, #\off2]
        uxtl            v4.8h, v28.8b
        uxtl2           v5.8h, v28.16b
        uxtl            v6.8h, v29.8b
        uxtl2           v7.8h, v29.16b
        sub             v4.8h, v4.8h, v8.8h
        sub             v6.8h, v6.8h, v8.8h
        sub             v5.8h, v5.8h, v9.8h
        sub             v7.8h, v7.8h, v9.8h
        smin            v4.8h, v4.8h, \clip_v\().8h
        smin            v6.8h, v6.8h, \clip_v\().8h
        smin            v5.8h, v5.8h, \clip_v\().8h
        smin            v7.8h, v7.8h, \clip_v\().8h
        smax            v4.8h, v4.8h, \nclip_v\().8h
        smax            v6.8h, v6.8h, \nclip_v\().8h
        smax            v5.8h, v5.8h, \nclip_v\().8h
        smax            v7.8h, v7.8h, \nclip_v\().8h
        add             v4.8h, v4.8h, v6.8h
        add             v5.8h, v5.8h, v7.8h
        smlal           v10.4s, v4.4h, v0.h[\k]
        smlal2          v11.4s, v4.8h, v0.h[\k]
        smlal           v12.4s, v5.4h, v0.h[\k]
        smlal2          v13.4s, v5.8h, v0.h[\k]
.endm

.macro alf_chroma_tap8_8 k, clip_v, nclip_v, pa, pb, off1, off2
        ldur            d28, [\pa, #\off1]
        ldur            d29, [\pb, #\off2]
        uxtl            v4.8h, v28.8b
        uxtl            v6.8h, v29.8b
        sub             v4.8h, v4.8h, v8.8h
        sub             v6.8h, v6.8h, v8.8h
        smin            v4.8h, v4.8h, \clip_v\().8h
        smin            v6.8h, v6.8h, \clip_v\().8h
        smax            v4.8h, v4.8h, \nclip_v\().8h
        smax            v6.8h, v6.8h, \nclip_v\().8h
        add             v4.8h, v4.8h, v6.8h
        smlal           v10.4s, v4.4h, v0.h[\k]
        smlal2          v11.4s, v4.8h, v0.h[\k]
.endm

.macro alf_chroma_tap4_8 k, clip_v, nclip_v, pa, pb, off1, off2
        ldur            s28, [\pa, #\off1]
        ldur            s29, [\pb, #\off2]
        uxtl            v4.8h, v28.8b
        uxtl            v6.8h, v29.8b
        sub             v4.4h, v4.4h, v8.4h
        sub             v6.4h, v6.4h, v8.4h
        smin            v4.4h, v4.4h, \clip_v\().4h
        smin            v6.4h, v6.4h, \clip_v\().4h
        smax            v4.4h, v4.4h, \nclip_v\().4h
        smax            v6.4h, v6.4h, \nclip_v\().4h
        add             v4.4h, v4.4h, v6.4h
        smlal           v10.4s, v4.4h, v0.h[\k]
.endm

.macro alf_chroma_row_8 shift
        mov             x15, x0
        mov             w16, w8
        cmp             w16, #16
        b.lt            5f
4:
        ldr             q28, [x10]
    .if \shift == 7
        movi            v10.4s, #64
        movi            v11.4s, #64
        movi            v12.4s, #64
        movi            v13.4s, #64
    .else
        movi            v10.4s, #2, lsl #8
        movi            v11.4s, #2, lsl #8
        movi            v12.4s, #2, lsl #8
        movi            v13.4s, #2, lsl #8
    .endif
        uxtl            v8.8h,  v28.8b
        uxtl2           v9.8h,  v28.16b
        alf_chroma_tap16_8 0, v16, v22, x13, x14,  0,  0
        alf_chroma_tap16_8 1, v17, v23, x11, x12,  1, -1
        alf_chroma_tap16_8 2, v18, v24, x11, x12,  0,  0
        alf_chroma_tap16_8 3, v19, v25, x11, x12, -1,  1
        alf_chroma_tap16_8 4, v20, v26, x10, x10,  2, -2
        alf_chroma_tap16_8 5, v21, v27, x10, x10,  1, -1
        sshr            v10.4s, v10.4s, #\shift
        sshr            v11.4s, v11.4s, #\shift
        sshr            v12.4s, v12.4s, #\shift
        sshr            v13.4s, v13.4s, #\shift
        uxtl            v4.4s,  v8.4h
        uxtl2           v5.4s,  v8.8h
        uxtl            v6.4s,  v9.4h
        uxtl2           v7.4s,  v9.8h
        add             v10.4s, v10.4s, v4.4s
        add             v11.4s, v11.4s, v5.4s
        add             v12.4s, v12.4s, v6.4s
        add             v13.4s, v13.4s, v7.4s
        sqxtun          v10.4h, v10.4s
        sqxtun2         v10.8h, v11.4s
        sqxtun          v12.4h, v12.4s
        sqxtun2         v12.8h, v13.4s
        sqxtun          v10.8b, v10.8h
        sqxtun2         v10.16b, v12.8h
        str             q10, [x15], #16
        add             x10, x10, #16
        add             x11, x11, #16
        add             x12, x12, #16
        add             x13, x13, #16
        add             x14, x14, #16
        subs            w16, w16, #16
        cmp             w16, #16
        b.ge            4b
5:
        cmp             w16, #8
        b.lt            6f
        ldr             d28, [x10]
    .if \shift == 7
        movi            v10.4s, #64
        movi            v11.4s, #64
    .else
        movi            v10.4s, #2, lsl #8
        movi            v11.4s, #2, lsl #8
    .endif
        uxtl            v8.8h, v28.8b
        alf_chroma_tap8_8 0, v16, v22, x13, x14,  0,  0
        alf_chroma_tap8_8 1, v17, v23, x11, x12,  1, -1
        alf_chroma_tap8_8 2, v18, v24, x11, x12,  0,  0
        alf_chroma_tap8_8 3, v19, v25, x11, x12, -1,  1
        alf_chroma_tap8_8 4, v20, v26, x10, x10,  2, -2
        alf_chroma_tap8_8 5, v21, v27, x10, x10,  1, -1
        sshr            v10.4s, v10.4s, #\shift
        sshr            v11.4s, v11.4s, #\shift
        uxtl            v4.4s,  v8.4h
        uxtl2           v5.4s,  v8.8h
        add             v10.4s, v10.4s, v4.4s
        add             v11.4s, v11.4s, v5.4s
        sqxtun          v10.4h, v10.4s
        sqxtun2         v10.8h, v11.4s
        sqxtun          v10.8b, v10.8h
        str             d10, [x15], #8
        add             x10, x10, #8
        add             x11, x11, #8
        add             x12, x12, #8
        add             x13, x13, #8
        add             x14, x14, #8
        sub             w16, w16, #8
6:
        cbz             w16, 7f
        ldr             s28, [x10]
    .if \shift == 7
        movi            v10.4s, #64
    .else
        movi            v10.4s, #2, lsl #8
    .endif
        uxtl            v8.8h, v28.8b
        alf_chroma_tap4_8 0, v16, v22, x13, x14,  0,  0
        alf_chroma_tap4_8 1, v17, v23, x11, x12,  1, -1
        alf_chroma_tap4_8 2, v18, v24, x11, x12,  0,  0
        alf_chroma_tap4_8 3, v19, v25, x11, x12, -1,  1
        alf_chroma_tap4_8 4, v20, v26, x10, x10,  2, -2
        alf_chroma_tap4_8 5, v21, v27, x10, x10,  1, -1
        sshr            v10.4s, v10.4s, #\shift
        uxtl            v4.4s,  v8.4h
        add             v10.4s, v10.4s, v4.4s
        sqxtun          v10.4h, v10.4s
        sqxtun          v10.8b, v10.8h
        str             s10, [x15], #4
7:
.endm

.macro alf_chroma_tap8_16 k, clip_v, nclip_v, pa, pb, off1, off2
        ldur            q4, [\pa, #(2*\off1)]
        ldur            q5, [\pb, #(2*\off2)]
        sub             v4.8h, v4.8h, v1.8h
        sub             v5.8h, v5.8h, v1.8h
        smin            v4.8h, v4.8h, \clip_v\().8h
        smin            v5.8h, v5.8h, \clip_v\().8h
        smax            v4.8h, v4.8h, \nclip_v\().8h
        smax            v5.8h, v5.8h, \nclip_v\().8h
        add             v4.8h, v4.8h, v5.8h
        smlal           v2.4s, v4.4h, v0.h[\k]
        smlal2          v3.4s, v4.8h, v0.h[\k]
.endm

.macro alf_chroma_tap4_16 k, clip_v, nclip_v, pa, pb, off1, off2
        ldur            d4, [\pa, #(2*\off1)]
        ldur            d5, [\pb, #(2*\off2)]
        sub             v4.4h, v4.4h, v1.4h
        sub             v5.4h, v5.4h, v1.4h
        smin            v4.4h, v4.4h, \clip_v\().4h
        smin            v5.4h, v5.4h, \clip_v\().4h
        smax            v4.4h, v4.4h, \nclip_v\().4h
        smax            v5.4h, v5.4h, \nclip_v\().4h
        add             v4.4h, v4.4h, v5.4h
        smlal           v2.4s, v4.4h, v0.h[\k]
.endm

.macro alf_chroma_row_16 shift
        mov             x15, x0
        mov             w16, w8
        cmp             w16, #8
        b.lt            5f
4:
        ldr             q1, [x10]
    .if \shift == 7
        movi            v2.4s, #64
        movi            v3.4s, #64
    .else
        movi            v2.4s, #2, lsl #8
        movi            v3.4s, #2, lsl #8
    .endif
        alf_chroma_tap8_16 0, v16, v22, x13, x14,  0,  0
        alf_chroma_tap8_16 1, v17, v23, x11, x12,  1, -1
        alf_chroma_tap8_16 2, v18, v24, x11, x12,  0,  0
        alf_chroma_tap8_16 3, v19, v25, x11, x12, -1,  1
        alf_chroma_tap8_16 4, v20, v26, x10, x10,  2, -2
        alf_chroma_tap8_16 5, v21, v27, x10, x10,  1, -1
        sshr            v2.4s, v2.4s, #\shift
        sshr            v3.4s, v3.4s, #\shift
        uxtl            v4.4s, v1.4h
        uxtl2           v5.4s, v1.8h
        add             v2.4s, v2.4s, v4.4s
        add             v3.4s, v3.4s, v5.4s
        sqxtun          v2.4h, v2.4s
        sqxtun2         v2.8h, v3.4s
        umin            v2.8h, v2.8h, v28.8h
        str             q2, [x15], #16
        add             x10, x10, #16
        add             x11, x11, #16
        add             x12, x12, #16
        add             x13, x13, #16
        add             x14, x14, #16
        subs            w16, w16, #8
        cmp             w16, #8
        b.ge            4b
5:
        cbz             w16, 6f
        ldr             d1, [x10]
    .if \shift == 7
        movi            v2.4s, #64
    .else
        movi            v2.4s, #2, lsl #8
    .endif
        alf_chroma_tap4_16 0, v16, v22, x13, x14,  0,  0
        alf_chroma_tap4_16 1, v17, v23, x11, x12,  1, -1
        alf_chroma_tap4_16 2, v18, v24, x11, x12,  0,  0
        alf_chroma_tap4_16 3, v19, v25, x11, x12, -1,  1
        alf_chroma_tap4_16 4, v20, v26, x10, x10,  2, -2
        alf_chroma_tap4_16 5, v21, v27, x10, x10,  1, -1
        sshr            v2.4s, v2.4s, #\shift
        uxtl            v4.4s, v1.4h
        add             v2.4s, v2.4s, v4.4s
        sqxtun          v2.4h, v2.4s
        umin            v2.4h, v2.4h, v28.4h
        str             d2, [x15], #8
6:
.endm

/* void ff_vvc_alf_filter_chroma_{8,10,12}_neon(
 *     uint8_t *dst, ptrdiff_t dst_stride, const uint8_t *src, ptrdiff_t src_stride,
 *     uint64_t dims, const int16_t *filter, const int16_t *clip, int vb_pos)
 */
.macro alf_filter_chroma_full pix_size
    .if \pix_size == 1
        stp             d8,  d9,  [sp, #-48]!
        stp             d10, d11, [sp, #16]
        stp             d12, d13, [sp, #32]
    .endif
        mov             w8,  w4                     // width
        lsr             x9,  x4,  #32               // height
        ldr             q0,  [x5]                   // filter[0..5]
        ldr             q1,  [x6]                   // clip[0..5]
        neg             v2.8h, v1.8h                // -clip[0..5]
        dup             v16.8h, v1.h[0]
        dup             v17.8h, v1.h[1]
        dup             v18.8h, v1.h[2]
        dup             v19.8h, v1.h[3]
        dup             v20.8h, v1.h[4]
        dup             v21.8h, v1.h[5]
        dup             v22.8h, v2.h[0]
        dup             v23.8h, v2.h[1]
        dup             v24.8h, v2.h[2]
        dup             v25.8h, v2.h[3]
        dup             v26.8h, v2.h[4]
        dup             v27.8h, v2.h[5]
        mov             w17, #0                     // y = 0
1:
        mov             x10, x2                     // p0
        add             x11, x10, x3                // p1 = p0 + src_stride
        sub             x12, x10, x3                // p2 = p0 - src_stride
        add             x13, x11, x3                // p3 = p1 + src_stride
        sub             x14, x12, x3                // p4 = p2 - src_stride
        sub             w15, w17, w7                // dy = y - vb_pos
        add             w16, w15, #2
        cmp             w16, #3
        b.hi            2f                          // far row (dy < -2 || dy > 1)
        add             w16, w15, #1
        cmp             w16, #1
        b.ls            8f                          // near_vb row (dy == -1 || dy == 0)
        // Outer vb boundary (dy == -2 || dy == 1): p3 = p1, p4 = p2, shift = 7
        mov             x13, x11
        mov             x14, x12
2:
    .if \pix_size == 1
        alf_chroma_row_8 7
    .else
        alf_chroma_row_16 7
    .endif
        b               3f
8:
        // Inner vb boundary (dy == -1 || dy == 0): p1 = p2 = p3 = p4 = p0, shift = 10
        mov             x11, x10
        mov             x12, x10
        mov             x13, x10
        mov             x14, x10
    .if \pix_size == 1
        alf_chroma_row_8 10
    .else
        alf_chroma_row_16 10
    .endif
3:
        add             x0,  x0,  x1                // dst += dst_stride
        add             x2,  x2,  x3                // src += src_stride
        add             w17, w17, #1
        cmp             w17, w9
        b.lt            1b
    .if \pix_size == 1
        ldp             d12, d13, [sp, #32]
        ldp             d10, d11, [sp, #16]
        ldp             d8,  d9,  [sp], #48
    .endif
        ret
.endm

function ff_alf_filter_luma_kernel_8_neon, export=1
        alf_filter_luma_kernel 1
endfunc

function ff_alf_filter_luma_kernel_12_neon, export=1
        mov             w5, #4095
        b               1f
endfunc

function ff_alf_filter_luma_kernel_10_neon, export=1
        mov             w5, #1023
1:
        alf_filter_luma_kernel 2
endfunc

function ff_vvc_alf_filter_luma_far_band_8_neon, export=1
        alf_filter_luma_far_band 8, 1
endfunc

function ff_vvc_alf_filter_luma_far_band_10_neon, export=1
        alf_filter_luma_far_band 10, 2
endfunc

function ff_vvc_alf_filter_luma_far_band_12_neon, export=1
        alf_filter_luma_far_band 12, 2
endfunc

function ff_vvc_alf_filter_chroma_8_neon, export=1
        alf_filter_chroma_full 1
endfunc

function ff_vvc_alf_filter_chroma_12_neon, export=1
        mvni            v28.8h, #0xf0, lsl #8       // 4095
        b               1f
endfunc

function ff_vvc_alf_filter_chroma_10_neon, export=1
        mvni            v28.8h, #0xfc, lsl #8       // 1023
1:
        alf_filter_chroma_full 2
endfunc

const alf_arg_var_tbl, align=4
        .byte           0, 1, 2, 2, 2, 2, 2, 3, 3, 3, 3, 3, 3, 3, 3, 4
endconst

/* Core 4-direction gradient math on 8 gradient groups (16 pixels) in 8-bit.
 * Low-half (p="") or high-half (p="2") of 16-byte inputs!
 * Outputs: outV, outH, outD0, outD1 (.8h)
 */
.macro alf_grad_math_8_half p, arr, s0om, s0e, s0o, s1om, s1e, s1o, s1ep, s2om, s2e, s2o, s2ep, s3e, s3o, s3ep, outV, outH, outD0, outD1
        ushll\p         v0.8h,  \s1e\().\arr, #1    // 2 * s1_e
        ushll\p         v1.8h,  \s2o\().\arr, #1    // 2 * s2_o

        uaddl\p         v6.8h,  \s0e\().\arr,  \s2e\().\arr
        uaddl\p         v7.8h,  \s1o\().\arr,  \s3o\().\arr
        uabd            \outV\().8h,  v0.8h, v6.8h
        uaba            \outV\().8h,  v1.8h, v7.8h

        uaddl\p         v6.8h,  \s1om\().\arr, \s1o\().\arr
        uaddl\p         v7.8h,  \s2e\().\arr,  \s2ep\().\arr
        uabd            \outH\().8h,  v0.8h, v6.8h
        uaba            \outH\().8h,  v1.8h, v7.8h

        uaddl\p         v6.8h,  \s0om\().\arr, \s2o\().\arr
        uaddl\p         v7.8h,  \s1e\().\arr,  \s3ep\().\arr
        uabd            \outD0\().8h, v0.8h, v6.8h
        uaba            \outD0\().8h, v1.8h, v7.8h

        uaddl\p         v6.8h,  \s0o\().\arr,  \s2om\().\arr
        uaddl\p         v7.8h,  \s1ep\().\arr, \s3e\().\arr
        uabd            \outD1\().8h, v0.8h, v6.8h
        uaba            \outD1\().8h, v1.8h, v7.8h
.endm

/* Compute 32 pixels (16 x_g groups -> 8 pairs P[0..7]) for one row in 8-bit.
 * Accumulates (mode=1) or stores (mode=0) into v8=V, v9=H, v10=D0, v11=D1.
 * Clobbers v0..v7.
 */
.macro alf_grad32_8 mode, s0om, s0e, s0o, s1om, s1e, s1o, s1ep, s2om, s2e, s2o, s2ep, s3e, s3o, s3ep
        // Low 8 groups -> v2, v3, v4, v5
        alf_grad_math_8_half , 8b, \s0om, \s0e, \s0o, \s1om, \s1e, \s1o, \s1ep, \s2om, \s2e, \s2o, \s2ep, \s3e, \s3o, \s3ep, v2, v3, v4, v5
        // High 8 groups -> pair-sum directly with low 8 groups!
        ushll2          v0.8h,  \s1e\().16b, #1
        ushll2          v1.8h,  \s2o\().16b, #1

        uaddl2          v6.8h,  \s0e\().16b,  \s2e\().16b
        uaddl2          v7.8h,  \s1o\().16b,  \s3o\().16b
        uabd            v6.8h,  v0.8h, v6.8h
        uaba            v6.8h,  v1.8h, v7.8h
        addp            v2.8h,  v2.8h, v6.8h        // P_V[0..7]

        uaddl2          v6.8h,  \s1om\().16b, \s1o\().16b
        uaddl2          v7.8h,  \s2e\().16b,  \s2ep\().16b
        uabd            v6.8h,  v0.8h, v6.8h
        uaba            v6.8h,  v1.8h, v7.8h
        addp            v3.8h,  v3.8h, v6.8h        // P_H[0..7]

        uaddl2          v6.8h,  \s0om\().16b, \s2o\().16b
        uaddl2          v7.8h,  \s1e\().16b,  \s3ep\().16b
        uabd            v6.8h,  v0.8h, v6.8h
        uaba            v6.8h,  v1.8h, v7.8h
        addp            v4.8h,  v4.8h, v6.8h        // P_D0[0..7]

        uaddl2          v6.8h,  \s0o\().16b,  \s2om\().16b
        uaddl2          v7.8h,  \s1ep\().16b, \s3e\().16b
        uabd            v6.8h,  v0.8h, v6.8h
        uaba            v6.8h,  v1.8h, v7.8h
        addp            v5.8h,  v5.8h, v6.8h        // P_D1[0..7]

    .if \mode == 0
        mov             v8.16b,  v2.16b
        mov             v9.16b,  v3.16b
        mov             v10.16b, v4.16b
        mov             v11.16b, v5.16b
    .else
        add             v8.8h,   v8.8h,  v2.8h
        add             v9.8h,   v9.8h,  v3.8h
        add             v10.8h,  v10.8h, v4.8h
        add             v11.8h,  v11.8h, v5.8h
    .endif
.endm

/* Unpack 32 pixels of 8-bit row from [ptr] (which is row-1, 34 bytes [-1..32]):
 * Outputs om, e, o, ep (.16b) using only ldp + ldr h + 2 uzp + 2 ext!
 */
.macro alf_unpack32_8_4 ptr, om, e, o, ep
        ldp             q0, q1, [\ptr]              // [-1..30]
        ldr             h2, [\ptr, #32]             // [31, 32]
        uzp1            \om\().16b, v0.16b, v1.16b  // [-1, 1, ..., 29]
        uzp2            \e\().16b,  v0.16b, v1.16b  // [ 0, 2, ..., 30]
        ext             v3.8b,      v2.8b,  v2.8b, #1 // [32, ...]
        ext             \o\().16b,  \om\().16b, v2.16b, #1 // [1, 3, ..., 31]
        ext             \ep\().16b, \e\().16b,  v3.16b, #1 // [2, 4, ..., 32]
.endm

.macro alf_unpack32_8_3 ptr, om, e, o
        ldp             q0, q1, [\ptr]              // [-1..30]
        ldr             b2, [\ptr, #32]             // [31]
        uzp1            \om\().16b, v0.16b, v1.16b
        uzp2            \e\().16b,  v0.16b, v1.16b
        ext             \o\().16b,  \om\().16b, v2.16b, #1
.endm

.macro alf_unpack32_8_s5 ptr, e, o, ep
        ldp             q0, q1, [\ptr]              // [0..31]
        ldr             b2, [\ptr, #32]             // [32]
        uzp1            \e\().16b,  v0.16b, v1.16b
        uzp2            \o\().16b,  v0.16b, v1.16b
        ext             \ep\().16b, \e\().16b, v2.16b, #1
.endm

/* Unpack 16 pixels of 8-bit row from [ptr] (row-1, 18 bytes [-1..16]) into .8b */
.macro alf_unpack16_8_4 ptr, om, e, o, ep
        ldr             q0, [\ptr]                  // [-1..14]
        ldr             h2, [\ptr, #16]             // [15, 16]
        uzp1            \om\().16b, v0.16b, v0.16b
        uzp2            \e\().16b,  v0.16b, v0.16b
        ext             v3.8b,      v2.8b,  v2.8b, #1
        ext             \o\().8b,   \om\().8b, v2.8b, #1
        ext             \ep\().8b,  \e\().8b,  v3.8b, #1
.endm

.macro alf_unpack16_8_3 ptr, om, e, o
        ldr             q0, [\ptr]
        ldr             b2, [\ptr, #16]
        uzp1            \om\().16b, v0.16b, v0.16b
        uzp2            \e\().16b,  v0.16b, v0.16b
        ext             \o\().8b,   \om\().8b, v2.8b, #1
.endm

.macro alf_unpack16_8_s5 ptr, e, o, ep
        ldr             q0, [\ptr]                  // [0..15]
        ldr             b2, [\ptr, #16]             // [16]
        uzp1            \e\().16b,  v0.16b, v0.16b
        uzp2            \o\().16b,  v0.16b, v0.16b
        ext             \ep\().8b,  \e\().8b, v2.8b, #1
.endm

/* Compute 16 pixels (8 x_g -> 4 pairs in low 64b of v8..v11) for one row in 8-bit */
.macro alf_grad16_8_pairs mode, s0om, s0e, s0o, s1om, s1e, s1o, s1ep, s2om, s2e, s2o, s2ep, s3e, s3o, s3ep
        alf_grad_math_8_half , 8b, \s0om, \s0e, \s0o, \s1om, \s1e, \s1o, \s1ep, \s2om, \s2e, \s2o, \s2ep, \s3e, \s3o, \s3ep, v2, v3, v4, v5
        addp            v2.8h, v2.8h, v2.8h         // d2 = P_V[0..3]
        addp            v3.8h, v3.8h, v3.8h         // d3 = P_H[0..3]
        addp            v4.8h, v4.8h, v4.8h         // d4 = P_D0[0..3]
        addp            v5.8h, v5.8h, v5.8h         // d5 = P_D1[0..3]
    .if \mode == 0
        mov             v8.8b,  v2.8b
        mov             v9.8b,  v3.8b
        mov             v10.8b, v4.8b
        mov             v11.8b, v5.8b
    .else
        add             v8.4h,  v8.4h,  v2.4h
        add             v9.4h,  v9.4h,  v3.4h
        add             v10.4h, v10.4h, v4.4h
        add             v11.4h, v11.4h, v5.4h
    .endif
.endm

/* Flush 8 blocks (v12..v15 prev + v8..v11 cur -> 4x 16B str q!) */
.macro alf_flush8_q
        ext             v0.16b, v12.16b, v8.16b,  #2
        ext             v1.16b, v13.16b, v9.16b,  #2
        ext             v2.16b, v14.16b, v10.16b, #2
        ext             v3.16b, v15.16b, v11.16b, #2
        add             v0.8h,  v12.8h,  v0.8h
        add             v1.8h,  v13.8h,  v1.8h
        add             v2.8h,  v14.8h,  v2.8h
        add             v3.8h,  v15.8h,  v3.8h
        str             q0,     [x6], #16
        str             q1,     [x7], #16
        str             q2,     [x8], #16
        str             q3,     [x9], #16
.endm

/* Flush 4 blocks (d12..d15 prev + d8..d11 cur -> 4x 8B str d!) */
.macro alf_flush4_d
        ext             v0.8b,  v12.8b,  v8.8b,  #2
        ext             v1.8b,  v13.8b,  v9.8b,  #2
        ext             v2.8b,  v14.8b,  v10.8b, #2
        ext             v3.8b,  v15.8b,  v11.8b, #2
        add             v0.4h,  v12.4h,  v0.4h
        add             v1.4h,  v13.4h,  v1.4h
        add             v2.4h,  v14.4h,  v2.4h
        add             v3.4h,  v15.4h,  v3.4h
        str             d0,     [x6], #8
        str             d1,     [x7], #8
        str             d2,     [x8], #8
        str             d3,     [x9], #8
.endm

/* Flush 2 blocks (s12..s15 prev + h8..h11 cur -> 4x 4B str s!) */
.macro alf_flush2_s
        ins             v12.h[2], v8.h[0]
        ins             v13.h[2], v9.h[0]
        ins             v14.h[2], v10.h[0]
        ins             v15.h[2], v11.h[0]
        ext             v0.8b,  v12.8b, v12.8b, #2
        ext             v1.8b,  v13.8b, v13.8b, #2
        ext             v2.8b,  v14.8b, v14.8b, #2
        ext             v3.8b,  v15.8b, v15.8b, #2
        add             v0.4h,  v12.4h, v0.4h
        add             v1.4h,  v13.4h, v1.4h
        add             v2.4h,  v14.4h, v2.4h
        add             v3.4h,  v15.4h, v3.4h
        str             s0,     [x6], #4
        str             s1,     [x7], #4
        str             s2,     [x8], #4
        str             s3,     [x9], #4
.endm

/* Fused 2-row 8-bit band gradient kernel (NO VB inside the pair!).
 * Shares R2 and R3 100% in registers between Row A (R0..R3) and Row B (R2..R5),
 * processes 32px/iter (16B str q!), 16px tail (8B str d!), 8px tail (4B str s!).
 * Inputs: x0 = dst_band (256B: V@0, H@64, D0@128, D1@192), x21 = src_cur (advances += 4*x22),
 *         x22 = src_stride, w28 = width (>= 16).
 * Preserves: x15..x28 (except x21 += 4*x22), v31.
 */
function alf_grad_2rows_8, export=0
        sub             x2,  x21, #1                // R0 - 1
        add             x3,  x2,  x22               // R1 - 1
        add             x4,  x3,  x22               // R2 - 1
        add             x5,  x4,  x22               // R3 - 1
        add             x11, x5,  x22               // R4 - 1
        add             x12, x11, x22               // R5 - 1
        add             x21, x11, #1                // src_cur += 4 * src_stride
        add             x12, x12, #1                // R5 + 0

        mov             x6,  x0                     // V
        add             x7,  x0,  #64               // H
        add             x8,  x0,  #128              // D0
        add             x9,  x0,  #192              // D1
        mov             w10, w28                    // remaining width
        mov             w14, #0                     // prev_type: 0=none, 8=q, 4=d, 2=s

        cmp             w10, #32
        b.lt            20f
10:     // 32px/iter fused 2-row sweep!
        alf_unpack32_8_4  x4,  v20, v21, v22, v23   // R2 (shared!)
        alf_unpack32_8_4  x5,  v24, v25, v26, v27   // R3 (shared!)
        alf_unpack32_8_3  x2,  v16, v17, v18        // R0
        alf_unpack32_8_4  x3,  v28, v29, v30, v19   // R1
        alf_grad32_8      0,   v16, v17, v18, v28, v29, v30, v19, v20, v21, v22, v23, v25, v26, v27

        alf_unpack32_8_4  x11, v16, v17, v18, v19   // R4
        alf_unpack32_8_s5 x12, v28, v29, v30        // R5
        add             x2,  x2,  #32
        add             x3,  x3,  #32
        add             x4,  x4,  #32
        add             x5,  x5,  #32
        add             x11, x11, #32
        add             x12, x12, #32
        alf_grad32_8      1,   v20, v21, v22, v24, v25, v26, v27, v16, v17, v18, v19, v28, v29, v30

        cbz             w14, 11f
        alf_flush8_q
11:
        mov             v12.16b, v8.16b
        mov             v13.16b, v9.16b
        mov             v14.16b, v10.16b
        mov             v15.16b, v11.16b
        mov             w14, #8
        sub             w10, w10, #32
        cmp             w10, #32
        b.ge            10b

20:     // Optional 16px chunk (when width % 32 >= 16)
        cmp             w10, #16
        b.lt            30f
        alf_unpack16_8_4  x4,  v20, v21, v22, v23
        alf_unpack16_8_4  x5,  v24, v25, v26, v27
        alf_unpack16_8_3  x2,  v16, v17, v18
        alf_unpack16_8_4  x3,  v28, v29, v30, v19
        alf_grad16_8_pairs 0,  v16, v17, v18, v28, v29, v30, v19, v20, v21, v22, v23, v25, v26, v27
        alf_unpack16_8_4  x11, v16, v17, v18, v19
        alf_unpack16_8_s5 x12, v28, v29, v30
        add             x2,  x2,  #16
        add             x3,  x3,  #16
        add             x4,  x4,  #16
        add             x5,  x5,  #16
        add             x11, x11, #16
        add             x12, x12, #16
        alf_grad16_8_pairs 1,  v20, v21, v22, v24, v25, v26, v27, v16, v17, v18, v19, v28, v29, v30
        cbz             w14, 21f
        alf_flush8_q
21:
        mov             v12.8b, v8.8b
        mov             v13.8b, v9.8b
        mov             v14.8b, v10.8b
        mov             v15.8b, v11.8b
        mov             w14, #4
        sub             w10, w10, #16

30:     // Optional 8px chunk (when width % 16 == 8)
        cbz             w10, 40f
        // Unpack 8px (10 bytes [-1..8]) for R2, R3, R0, R1
        ldr             d0,  [x4]
        ldur            h2,  [x4, #8]
        uzp1            v20.8b, v0.8b, v0.8b
        uzp2            v21.8b, v0.8b, v0.8b
        ext             v3.8b,  v2.8b, v2.8b, #1
        ext             v22.8b, v20.8b, v2.8b, #1
        ins             v22.b[3], v2.b[0]
        ext             v23.8b, v21.8b, v3.8b, #1
        ins             v23.b[3], v3.b[0]
        ldr             d0,  [x5]
        ldur            h2,  [x5, #8]
        uzp1            v24.8b, v0.8b, v0.8b
        uzp2            v25.8b, v0.8b, v0.8b
        ext             v3.8b,  v2.8b, v2.8b, #1
        ext             v26.8b, v24.8b, v2.8b, #1
        ins             v26.b[3], v2.b[0]
        ext             v27.8b, v25.8b, v3.8b, #1
        ins             v27.b[3], v3.b[0]
        ldr             d0,  [x2]
        ldur            b2,  [x2, #8]
        uzp1            v16.8b, v0.8b, v0.8b
        uzp2            v17.8b, v0.8b, v0.8b
        ext             v18.8b, v16.8b, v2.8b, #1
        ins             v18.b[3], v2.b[0]
        ldr             d0,  [x3]
        ldur            h2,  [x3, #8]
        uzp1            v28.8b, v0.8b, v0.8b
        uzp2            v29.8b, v0.8b, v0.8b
        ext             v3.8b,  v2.8b, v2.8b, #1
        ext             v30.8b, v28.8b, v2.8b, #1
        ins             v30.b[3], v2.b[0]
        ext             v19.8b, v29.8b, v3.8b, #1
        ins             v19.b[3], v3.b[0]
        alf_grad16_8_pairs 0, v16, v17, v18, v28, v29, v30, v19, v20, v21, v22, v23, v25, v26, v27
        ldr             d0,  [x11]
        ldur            h2,  [x11, #8]
        uzp1            v16.8b, v0.8b, v0.8b
        uzp2            v17.8b, v0.8b, v0.8b
        ext             v3.8b,  v2.8b, v2.8b, #1
        ext             v18.8b, v16.8b, v2.8b, #1
        ins             v18.b[3], v2.b[0]
        ext             v19.8b, v17.8b, v3.8b, #1
        ins             v19.b[3], v3.b[0]
        ldr             d0,  [x12]
        ldur            b2,  [x12, #8]
        uzp1            v28.8b, v0.8b, v0.8b
        uzp2            v29.8b, v0.8b, v0.8b
        ext             v30.8b, v28.8b, v2.8b, #1
        ins             v30.b[3], v2.b[0]
        add             x2,  x2,  #8
        add             x3,  x3,  #8
        add             x4,  x4,  #8
        add             x5,  x5,  #8
        add             x11, x11, #8
        add             x12, x12, #8
        alf_grad16_8_pairs 1, v20, v21, v22, v24, v25, v26, v27, v16, v17, v18, v19, v28, v29, v30
        cmp             w14, #8
        b.eq            31f
        alf_flush4_d
        b               32f
31:
        alf_flush8_q
32:
        mov             v12.8b, v8.8b
        mov             v13.8b, v9.8b
        mov             v14.8b, v10.8b
        mov             v15.8b, v11.8b
        mov             w14, #2

40:     // Final 4-pixel border tail (2 gradient groups -> 1 pair P[nb])
        ldr             s0,  [x4]
        ldur            s1,  [x4, #2]
        uzp1            v20.8b, v0.8b, v0.8b
        uzp2            v21.8b, v0.8b, v0.8b
        uzp1            v22.8b, v1.8b, v1.8b
        uzp2            v23.8b, v1.8b, v1.8b
        ldr             s0,  [x5]
        ldur            s1,  [x5, #2]
        uzp1            v24.8b, v0.8b, v0.8b
        uzp2            v25.8b, v0.8b, v0.8b
        uzp1            v26.8b, v1.8b, v1.8b
        uzp2            v27.8b, v1.8b, v1.8b
        ldr             s0,  [x2]
        ldur            s1,  [x2, #1]
        uzp1            v16.8b, v0.8b, v0.8b
        uzp2            v17.8b, v0.8b, v0.8b
        uzp2            v18.8b, v1.8b, v1.8b
        ldr             s0,  [x3]
        ldur            s1,  [x3, #2]
        uzp1            v28.8b, v0.8b, v0.8b
        uzp2            v29.8b, v0.8b, v0.8b
        uzp1            v30.8b, v1.8b, v1.8b
        uzp2            v19.8b, v1.8b, v1.8b
        alf_grad16_8_pairs 0, v16, v17, v18, v28, v29, v30, v19, v20, v21, v22, v23, v25, v26, v27
        ldr             s0,  [x11]
        ldur            s1,  [x11, #2]
        uzp1            v16.8b, v0.8b, v0.8b
        uzp2            v17.8b, v0.8b, v0.8b
        uzp1            v18.8b, v1.8b, v1.8b
        uzp2            v19.8b, v1.8b, v1.8b
        ldr             s0,  [x12]
        ldur            s1,  [x12, #1]
        uzp1            v28.8b, v0.8b, v0.8b
        uzp2            v29.8b, v0.8b, v0.8b
        uzp2            v30.8b, v1.8b, v1.8b
        alf_grad16_8_pairs 1, v20, v21, v22, v24, v25, v26, v27, v16, v17, v18, v19, v28, v29, v30
        cmp             w14, #8
        b.eq            41f
        cmp             w14, #4
        b.eq            42f
        alf_flush2_s
        ret
41:
        alf_flush8_q
        ret
42:
        alf_flush4_d
        ret
endfunc

/* Single-row 8-bit gradient kernel (used ONLY for the 2 VB-split rows per CTU!).
 * Writes exact same 16B/8B/4B widths as alf_grad_2rows_8 (zero STLF stalls!).
 */
function alf_grad_1row_8, export=0
        mov             x2,  x21
        add             x3,  x2,  x22
        add             x4,  x3,  x22
        add             x5,  x4,  x22
        mov             x21, x4                     // advance src_cur += 2 * src_stride

        add             w11, w27, #2
        cmp             w1,  w27
        csel            x5,  x4,  x5,  eq
        cmp             w1,  w11
        csel            x2,  x3,  x2,  eq

        sub             x2,  x2,  #1
        sub             x3,  x3,  #1
        sub             x4,  x4,  #1

        mov             x6,  x0
        add             x7,  x0,  #64
        add             x8,  x0,  #128
        add             x9,  x0,  #192
        mov             w10, w28
        mov             w14, #0

        cmp             w10, #32
        b.lt            20f
10:
        alf_unpack32_8_3  x2, v16, v17, v18
        alf_unpack32_8_4  x3, v28, v29, v30, v19
        alf_unpack32_8_4  x4, v20, v21, v22, v23
        alf_unpack32_8_s5 x5, v25, v26, v27
        add             x2, x2, #32
        add             x3, x3, #32
        add             x4, x4, #32
        add             x5, x5, #32
        alf_grad32_8      0,  v16, v17, v18, v28, v29, v30, v19, v20, v21, v22, v23, v25, v26, v27
        cbz             w14, 11f
        alf_flush8_q
11:
        mov             v12.16b, v8.16b
        mov             v13.16b, v9.16b
        mov             v14.16b, v10.16b
        mov             v15.16b, v11.16b
        mov             w14, #8
        sub             w10, w10, #32
        cmp             w10, #32
        b.ge            10b
20:
        cmp             w10, #16
        b.lt            30f
        alf_unpack16_8_3  x2, v16, v17, v18
        alf_unpack16_8_4  x3, v28, v29, v30, v19
        alf_unpack16_8_4  x4, v20, v21, v22, v23
        alf_unpack16_8_s5 x5, v25, v26, v27
        add             x2, x2, #16
        add             x3, x3, #16
        add             x4, x4, #16
        add             x5, x5, #16
        alf_grad16_8_pairs 0, v16, v17, v18, v28, v29, v30, v19, v20, v21, v22, v23, v25, v26, v27
        cbz             w14, 21f
        alf_flush8_q
21:
        mov             v12.8b, v8.8b
        mov             v13.8b, v9.8b
        mov             v14.8b, v10.8b
        mov             v15.8b, v11.8b
        mov             w14, #4
        sub             w10, w10, #16
30:
        cbz             w10, 40f
        ldr             d0, [x2]
        ldur            b2, [x2, #8]
        uzp1            v16.8b, v0.8b, v0.8b
        uzp2            v17.8b, v0.8b, v0.8b
        ext             v18.8b, v16.8b, v2.8b, #1
        ins             v18.b[3], v2.b[0]
        ldr             d0, [x3]
        ldur            h2, [x3, #8]
        uzp1            v28.8b, v0.8b, v0.8b
        uzp2            v29.8b, v0.8b, v0.8b
        ext             v3.8b,  v2.8b, v2.8b, #1
        ext             v30.8b, v28.8b, v2.8b, #1
        ins             v30.b[3], v2.b[0]
        ext             v19.8b, v29.8b, v3.8b, #1
        ins             v19.b[3], v3.b[0]
        ldr             d0, [x4]
        ldur            h2, [x4, #8]
        uzp1            v20.8b, v0.8b, v0.8b
        uzp2            v21.8b, v0.8b, v0.8b
        ext             v3.8b,  v2.8b, v2.8b, #1
        ext             v22.8b, v20.8b, v2.8b, #1
        ins             v22.b[3], v2.b[0]
        ext             v23.8b, v21.8b, v3.8b, #1
        ins             v23.b[3], v3.b[0]
        ldr             d0, [x5]
        ldur            b2, [x5, #8]
        uzp1            v25.8b, v0.8b, v0.8b
        uzp2            v26.8b, v0.8b, v0.8b
        ext             v27.8b, v25.8b, v2.8b, #1
        ins             v27.b[3], v2.b[0]
        add             x2, x2, #8
        add             x3, x3, #8
        add             x4, x4, #8
        add             x5, x5, #8
        alf_grad16_8_pairs 0, v16, v17, v18, v28, v29, v30, v19, v20, v21, v22, v23, v25, v26, v27
        cmp             w14, #8
        b.eq            31f
        alf_flush4_d
        b               32f
31:
        alf_flush8_q
32:
        mov             v12.8b, v8.8b
        mov             v13.8b, v9.8b
        mov             v14.8b, v10.8b
        mov             v15.8b, v11.8b
        mov             w14, #2
40:
        ldr             s0,  [x2]
        ldur            s1,  [x2, #1]
        uzp1            v16.8b, v0.8b, v0.8b
        uzp2            v17.8b, v0.8b, v0.8b
        uzp2            v18.8b, v1.8b, v1.8b
        ldr             s0,  [x3]
        ldur            s1,  [x3, #2]
        uzp1            v28.8b, v0.8b, v0.8b
        uzp2            v29.8b, v0.8b, v0.8b
        uzp1            v30.8b, v1.8b, v1.8b
        uzp2            v19.8b, v1.8b, v1.8b
        ldr             s0,  [x4]
        ldur            s1,  [x4, #2]
        uzp1            v20.8b, v0.8b, v0.8b
        uzp2            v21.8b, v0.8b, v0.8b
        uzp1            v22.8b, v1.8b, v1.8b
        uzp2            v23.8b, v1.8b, v1.8b
        ldr             s0,  [x5]
        ldur            s1,  [x5, #1]
        uzp1            v25.8b, v0.8b, v0.8b
        uzp2            v26.8b, v0.8b, v0.8b
        uzp2            v27.8b, v1.8b, v1.8b
        alf_grad16_8_pairs 0, v16, v17, v18, v28, v29, v30, v19, v20, v21, v22, v23, v25, v26, v27
        cmp             w14, #8
        b.eq            41f
        cmp             w14, #4
        b.eq            42f
        alf_flush2_s
        ret
41:
        alf_flush8_q
        ret
42:
        alf_flush4_d
        ret
endfunc

/* ==================== 10/12-bit Fused 2-Row Gradient ==================== */
.macro alf_grad_math_16_named arr, s0om, s0e, s0o, s1om, s1e, s1o, s1ep, s2om, s2e, s2o, s2ep, s3e, s3o, s3ep, outV, outH, outD0, outD1
        shl             v0.\arr, \s1e\().\arr, #1
        shl             v1.\arr, \s2o\().\arr, #1

        add             v6.\arr, \s0e\().\arr,  \s2e\().\arr
        add             v7.\arr, \s1o\().\arr,  \s3o\().\arr
        uabd            \outV\().\arr,  v0.\arr, v6.\arr
        uaba            \outV\().\arr,  v1.\arr, v7.\arr

        add             v6.\arr, \s1om\().\arr, \s1o\().\arr
        add             v7.\arr, \s2e\().\arr,  \s2ep\().\arr
        uabd            \outH\().\arr,  v0.\arr, v6.\arr
        uaba            \outH\().\arr,  v1.\arr, v7.\arr

        add             v6.\arr, \s0om\().\arr, \s2o\().\arr
        add             v7.\arr, \s1e\().\arr,  \s3ep\().\arr
        uabd            \outD0\().\arr, v0.\arr, v6.\arr
        uaba            \outD0\().\arr, v1.\arr, v7.\arr

        add             v6.\arr, \s0o\().\arr,  \s2om\().\arr
        add             v7.\arr, \s1ep\().\arr, \s3e\().\arr
        uabd            \outD1\().\arr, v0.\arr, v6.\arr
        uaba            \outD1\().\arr, v1.\arr, v7.\arr
.endm

.macro alf_unpack16_16_4 ptr, om, e, o, ep
        ldp             q0, q1, [\ptr]              // [-1..14]
        ldr             h2, [\ptr, #32]             // [15]
        ldr             h3, [\ptr, #34]             // [16]
        uzp1            \om\().8h,  v0.8h,  v1.8h
        uzp2            \e\().8h,   v0.8h,  v1.8h
        ext             \o\().16b,  \om\().16b, v2.16b, #2
        ext             \ep\().16b, \e\().16b,  v3.16b, #2
.endm

.macro alf_unpack16_16_3 ptr, om, e, o
        ldp             q0, q1, [\ptr]
        ldr             h2, [\ptr, #32]
        uzp1            \om\().8h, v0.8h, v1.8h
        uzp2            \e\().8h,  v0.8h, v1.8h
        ext             \o\().16b, \om\().16b, v2.16b, #2
.endm

.macro alf_unpack16_16_s5 ptr, e, o, ep
        ldp             q0, q1, [\ptr]
        ldr             h2, [\ptr, #32]
        uzp1            \e\().8h,   v0.8h, v1.8h
        uzp2            \o\().8h,   v0.8h, v1.8h
        ext             \ep\().16b, \e\().16b, v2.16b, #2
.endm

/* Compute 16 pixels (8 x_g -> 4 pairs) in 10-bit (uint16_t) or 12-bit (uint32_t) */
.macro alf_grad16_16_pairs bd, mode, arr, s0om, s0e, s0o, s1om, s1e, s1o, s1ep, s2om, s2e, s2o, s2ep, s3e, s3o, s3ep
        alf_grad_math_16_named \arr, \s0om, \s0e, \s0o, \s1om, \s1e, \s1o, \s1ep, \s2om, \s2e, \s2o, \s2ep, \s3e, \s3o, \s3ep, v2, v3, v4, v5
    .if \bd == 10
        addp            v2.\arr, v2.\arr, v2.\arr
        addp            v3.\arr, v3.\arr, v3.\arr
        addp            v4.\arr, v4.\arr, v4.\arr
        addp            v5.\arr, v5.\arr, v5.\arr
      .if \mode == 0
        mov             v8.8b,  v2.8b
        mov             v9.8b,  v3.8b
        mov             v10.8b, v4.8b
        mov             v11.8b, v5.8b
      .else
        add             v8.4h,  v8.4h,  v2.4h
        add             v9.4h,  v9.4h,  v3.4h
        add             v10.4h, v10.4h, v4.4h
        add             v11.4h, v11.4h, v5.4h
      .endif
    .else
      .if \mode == 0
        uaddlp          v8.4s,  v2.8h               // 4x uint32 pair sums!
        uaddlp          v9.4s,  v3.8h
        uaddlp          v10.4s, v4.8h
        uaddlp          v11.4s, v5.8h
      .else
        uadalp          v8.4s,  v2.8h
        uadalp          v9.4s,  v3.8h
        uadalp          v10.4s, v4.8h
        uadalp          v11.4s, v5.8h
      .endif
    .endif
.endm

/* Flush 4 blocks of uint32_t (12-bit: 16B str q!) */
.macro alf_flush4_12_q
        ext             v0.16b, v12.16b, v8.16b,  #4
        ext             v1.16b, v13.16b, v9.16b,  #4
        ext             v2.16b, v14.16b, v10.16b, #4
        ext             v3.16b, v15.16b, v11.16b, #4
        add             v0.4s,  v12.4s,  v0.4s
        add             v1.4s,  v13.4s,  v1.4s
        add             v2.4s,  v14.4s,  v2.4s
        add             v3.4s,  v15.4s,  v3.4s
        str             q0,     [x6], #16
        str             q1,     [x7], #16
        str             q2,     [x8], #16
        str             q3,     [x9], #16
.endm

/* Flush 2 blocks of uint32_t (12-bit: 8B str d!) */
.macro alf_flush2_12_d
        ins             v12.s[2], v8.s[0]
        ins             v13.s[2], v9.s[0]
        ins             v14.s[2], v10.s[0]
        ins             v15.s[2], v11.s[0]
        ext             v0.16b, v12.16b, v12.16b, #4
        ext             v1.16b, v13.16b, v13.16b, #4
        ext             v2.16b, v14.16b, v14.16b, #4
        ext             v3.16b, v15.16b, v15.16b, #4
        add             v0.2s,  v12.2s,  v0.2s
        add             v1.2s,  v13.2s,  v1.2s
        add             v2.2s,  v14.2s,  v2.2s
        add             v3.2s,  v15.2s,  v3.2s
        str             d0,     [x6], #8
        str             d1,     [x7], #8
        str             d2,     [x8], #8
        str             d3,     [x9], #8
.endm

.macro def_grad_2rows_16 bd, dir_stride
function alf_grad_2rows_\bd, export=0
        sub             x2,  x21, #2                // R0 - 1
        add             x3,  x2,  x22               // R1 - 1
        add             x4,  x3,  x22               // R2 - 1
        add             x5,  x4,  x22               // R3 - 1
        add             x11, x5,  x22               // R4 - 1
        add             x12, x11, x22               // R5 - 1
        add             x21, x11, #2                // src_cur += 4 * stride
        add             x12, x12, #2                // R5 + 0

        mov             x6,  x0
        add             x7,  x0,  #\dir_stride
        add             x8,  x7,  #\dir_stride
        add             x9,  x8,  #\dir_stride
        mov             w10, w28
        mov             w14, #0                     // prev_type: 0=none, 4=4blk, 2=2blk

10:     // 16px/iter fused 2-row sweep (always runs >= 1 time since width >= 16)
        alf_unpack16_16_4  x4,  v20, v21, v22, v23  // R2 (shared!)
        alf_unpack16_16_4  x5,  v24, v25, v26, v27  // R3 (shared!)
        alf_unpack16_16_3  x2,  v16, v17, v18       // R0
        alf_unpack16_16_4  x3,  v28, v29, v30, v19  // R1
        alf_grad16_16_pairs \bd, 0, 8h, v16, v17, v18, v28, v29, v30, v19, v20, v21, v22, v23, v25, v26, v27

        alf_unpack16_16_4  x11, v16, v17, v18, v19  // R4
        alf_unpack16_16_s5 x12, v28, v29, v30       // R5
        add             x2,  x2,  #32
        add             x3,  x3,  #32
        add             x4,  x4,  #32
        add             x5,  x5,  #32
        add             x11, x11, #32
        add             x12, x12, #32
        alf_grad16_16_pairs \bd, 1, 8h, v20, v21, v22, v24, v25, v26, v27, v16, v17, v18, v19, v28, v29, v30

        cbz             w14, 11f
    .if \bd == 10
        alf_flush4_d
    .else
        alf_flush4_12_q
    .endif
11:
        mov             v12.16b, v8.16b
        mov             v13.16b, v9.16b
        mov             v14.16b, v10.16b
        mov             v15.16b, v11.16b
        mov             w14, #4
        sub             w10, w10, #16
        cmp             w10, #16
        b.ge            10b

        cbz             w10, 40f
        // Optional 8px chunk (width % 16 == 8)
        ldr             q0, [x4]
        ldr             h2, [x4, #16]
        ldr             h3, [x4, #18]
        uzp1            v20.8h, v0.8h, v0.8h
        uzp2            v21.8h, v0.8h, v0.8h
        ext             v22.8b, v20.8b, v2.8b, #2
        ext             v23.8b, v21.8b, v3.8b, #2
        ldr             q0, [x5]
        ldr             h2, [x5, #16]
        ldr             h3, [x5, #18]
        uzp1            v24.8h, v0.8h, v0.8h
        uzp2            v25.8h, v0.8h, v0.8h
        ext             v26.8b, v24.8b, v2.8b, #2
        ext             v27.8b, v25.8b, v3.8b, #2
        ldr             q0, [x2]
        ldr             h2, [x2, #16]
        uzp1            v16.8h, v0.8h, v0.8h
        uzp2            v17.8h, v0.8h, v0.8h
        ext             v18.8b, v16.8b, v2.8b, #2
        ldr             q0, [x3]
        ldr             h2, [x3, #16]
        ldr             h3, [x3, #18]
        uzp1            v28.8h, v0.8h, v0.8h
        uzp2            v29.8h, v0.8h, v0.8h
        ext             v30.8b, v28.8b, v2.8b, #2
        ext             v19.8b, v29.8b, v3.8b, #2
        alf_grad16_16_pairs \bd, 0, 4h, v16, v17, v18, v28, v29, v30, v19, v20, v21, v22, v23, v25, v26, v27
        ldr             q0, [x11]
        ldr             h2, [x11, #16]
        ldr             h3, [x11, #18]
        uzp1            v16.8h, v0.8h, v0.8h
        uzp2            v17.8h, v0.8h, v0.8h
        ext             v18.8b, v16.8b, v2.8b, #2
        ext             v19.8b, v17.8b, v3.8b, #2
        ldr             q0, [x12]
        ldr             h2, [x12, #16]
        uzp1            v28.8h, v0.8h, v0.8h
        uzp2            v29.8h, v0.8h, v0.8h
        ext             v30.8b, v28.8b, v2.8b, #2
        add             x2,  x2,  #16
        add             x3,  x3,  #16
        add             x4,  x4,  #16
        add             x5,  x5,  #16
        add             x11, x11, #16
        add             x12, x12, #16
        alf_grad16_16_pairs \bd, 1, 4h, v20, v21, v22, v24, v25, v26, v27, v16, v17, v18, v19, v28, v29, v30
    .if \bd == 10
        alf_flush4_d
    .else
        alf_flush4_12_q
    .endif
        mov             v12.16b, v8.16b
        mov             v13.16b, v9.16b
        mov             v14.16b, v10.16b
        mov             v15.16b, v11.16b
        mov             w14, #2
40:     // Final 4px border tail
        ldr             d0, [x4]
        ldr             h2, [x4, #8]
        ldr             h3, [x4, #10]
        uzp1            v20.4h, v0.4h, v0.4h
        uzp2            v21.4h, v0.4h, v0.4h
        mov             v22.8b, v20.8b
        ins             v22.h[0], v20.h[1]
        ins             v22.h[1], v2.h[0]
        mov             v23.8b, v21.8b
        ins             v23.h[0], v21.h[1]
        ins             v23.h[1], v3.h[0]
        ldr             d0, [x5]
        ldr             h2, [x5, #8]
        ldr             h3, [x5, #10]
        uzp1            v24.4h, v0.4h, v0.4h
        uzp2            v25.4h, v0.4h, v0.4h
        mov             v26.8b, v24.8b
        ins             v26.h[0], v24.h[1]
        ins             v26.h[1], v2.h[0]
        mov             v27.8b, v25.8b
        ins             v27.h[0], v25.h[1]
        ins             v27.h[1], v3.h[0]
        ldr             d0, [x2]
        ldr             h2, [x2, #8]
        uzp1            v16.4h, v0.4h, v0.4h
        uzp2            v17.4h, v0.4h, v0.4h
        mov             v18.8b, v16.8b
        ins             v18.h[0], v16.h[1]
        ins             v18.h[1], v2.h[0]
        ldr             d0, [x3]
        ldr             h2, [x3, #8]
        ldr             h3, [x3, #10]
        uzp1            v28.4h, v0.4h, v0.4h
        uzp2            v29.4h, v0.4h, v0.4h
        mov             v30.8b, v28.8b
        ins             v30.h[0], v28.h[1]
        ins             v30.h[1], v2.h[0]
        mov             v19.8b, v29.8b
        ins             v19.h[0], v29.h[1]
        ins             v19.h[1], v3.h[0]
        alf_grad16_16_pairs \bd, 0, 4h, v16, v17, v18, v28, v29, v30, v19, v20, v21, v22, v23, v25, v26, v27
        ldr             d0, [x11]
        ldr             h2, [x11, #8]
        ldr             h3, [x11, #10]
        uzp1            v16.4h, v0.4h, v0.4h
        uzp2            v17.4h, v0.4h, v0.4h
        mov             v18.8b, v16.8b
        ins             v18.h[0], v16.h[1]
        ins             v18.h[1], v2.h[0]
        mov             v19.8b, v17.8b
        ins             v19.h[0], v17.h[1]
        ins             v19.h[1], v3.h[0]
        ldr             d0, [x12]
        ldr             h2, [x12, #8]
        uzp1            v28.4h, v0.4h, v0.4h
        uzp2            v29.4h, v0.4h, v0.4h
        mov             v30.8b, v28.8b
        ins             v30.h[0], v28.h[1]
        ins             v30.h[1], v2.h[0]
        alf_grad16_16_pairs \bd, 1, 4h, v20, v21, v22, v24, v25, v26, v27, v16, v17, v18, v19, v28, v29, v30
        cmp             w14, #4
        b.ne            41f
    .if \bd == 10
        alf_flush4_d
        ret
41:
        alf_flush2_s
        ret
    .else
        alf_flush4_12_q
        ret
41:
        alf_flush2_12_d
        ret
    .endif
endfunc

function alf_grad_1row_\bd, export=0
        mov             x2,  x21
        add             x3,  x2,  x22
        add             x4,  x3,  x22
        add             x5,  x4,  x22
        mov             x21, x4

        add             w11, w27, #2
        cmp             w1,  w27
        csel            x5,  x4,  x5,  eq
        cmp             w1,  w11
        csel            x2,  x3,  x2,  eq

        sub             x2,  x2,  #2
        sub             x3,  x3,  #2
        sub             x4,  x4,  #2

        mov             x6,  x0
        add             x7,  x0,  #\dir_stride
        add             x8,  x7,  #\dir_stride
        add             x9,  x8,  #\dir_stride
        mov             w10, w28
        mov             w14, #0

10:
        alf_unpack16_16_3  x2, v16, v17, v18
        alf_unpack16_16_4  x3, v28, v29, v30, v19
        alf_unpack16_16_4  x4, v20, v21, v22, v23
        alf_unpack16_16_s5 x5, v25, v26, v27
        add             x2, x2, #32
        add             x3, x3, #32
        add             x4, x4, #32
        add             x5, x5, #32
        alf_grad16_16_pairs \bd, 0, 8h, v16, v17, v18, v28, v29, v30, v19, v20, v21, v22, v23, v25, v26, v27
        cbz             w14, 11f
    .if \bd == 10
        alf_flush4_d
    .else
        alf_flush4_12_q
    .endif
11:
        mov             v12.16b, v8.16b
        mov             v13.16b, v9.16b
        mov             v14.16b, v10.16b
        mov             v15.16b, v11.16b
        mov             w14, #4
        sub             w10, w10, #16
        cmp             w10, #16
        b.ge            10b

        cbz             w10, 40f
        ldr             q0, [x2]
        ldr             h2, [x2, #16]
        uzp1            v16.8h, v0.8h, v0.8h
        uzp2            v17.8h, v0.8h, v0.8h
        ext             v18.8b, v16.8b, v2.8b, #2
        ldr             q0, [x3]
        ldr             h2, [x3, #16]
        ldr             h3, [x3, #18]
        uzp1            v28.8h, v0.8h, v0.8h
        uzp2            v29.8h, v0.8h, v0.8h
        ext             v30.8b, v28.8b, v2.8b, #2
        ext             v19.8b, v29.8b, v3.8b, #2
        ldr             q0, [x4]
        ldr             h2, [x4, #16]
        ldr             h3, [x4, #18]
        uzp1            v20.8h, v0.8h, v0.8h
        uzp2            v21.8h, v0.8h, v0.8h
        ext             v22.8b, v20.8b, v2.8b, #2
        ext             v23.8b, v21.8b, v3.8b, #2
        ldr             q0, [x5]
        ldr             h2, [x5, #16]
        uzp1            v25.8h, v0.8h, v0.8h
        uzp2            v26.8h, v0.8h, v0.8h
        ext             v27.8b, v25.8b, v2.8b, #2
        add             x2, x2, #16
        add             x3, x3, #16
        add             x4, x4, #16
        add             x5, x5, #16
        alf_grad16_16_pairs \bd, 0, 4h, v16, v17, v18, v28, v29, v30, v19, v20, v21, v22, v23, v25, v26, v27
    .if \bd == 10
        alf_flush4_d
    .else
        alf_flush4_12_q
    .endif
        mov             v12.16b, v8.16b
        mov             v13.16b, v9.16b
        mov             v14.16b, v10.16b
        mov             v15.16b, v11.16b
        mov             w14, #2
40:
        ldr             d0, [x2]
        ldr             h2, [x2, #8]
        uzp1            v16.4h, v0.4h, v0.4h
        uzp2            v17.4h, v0.4h, v0.4h
        mov             v18.8b, v16.8b
        ins             v18.h[0], v16.h[1]
        ins             v18.h[1], v2.h[0]
        ldr             d0, [x3]
        ldr             h2, [x3, #8]
        ldr             h3, [x3, #10]
        uzp1            v28.4h, v0.4h, v0.4h
        uzp2            v29.4h, v0.4h, v0.4h
        mov             v30.8b, v28.8b
        ins             v30.h[0], v28.h[1]
        ins             v30.h[1], v2.h[0]
        mov             v19.8b, v29.8b
        ins             v19.h[0], v29.h[1]
        ins             v19.h[1], v3.h[0]
        ldr             d0, [x4]
        ldr             h2, [x4, #8]
        ldr             h3, [x4, #10]
        uzp1            v20.4h, v0.4h, v0.4h
        uzp2            v21.4h, v0.4h, v0.4h
        mov             v22.8b, v20.8b
        ins             v22.h[0], v20.h[1]
        ins             v22.h[1], v2.h[0]
        mov             v23.8b, v21.8b
        ins             v23.h[0], v21.h[1]
        ins             v23.h[1], v3.h[0]
        ldr             d0, [x5]
        ldr             h2, [x5, #8]
        uzp1            v25.4h, v0.4h, v0.4h
        uzp2            v26.4h, v0.4h, v0.4h
        mov             v27.8b, v25.8b
        ins             v27.h[0], v25.h[1]
        ins             v27.h[1], v2.h[0]
        alf_grad16_16_pairs \bd, 0, 4h, v16, v17, v18, v28, v29, v30, v19, v20, v21, v22, v23, v25, v26, v27
        cmp             w14, #4
        b.ne            41f
    .if \bd == 10
        alf_flush4_d
        ret
41:
        alf_flush2_s
        ret
    .else
        alf_flush4_12_q
        ret
41:
        alf_flush2_12_d
        ret
    .endif
endfunc
.endm

def_grad_2rows_16 10, 64
def_grad_2rows_16 12, 128

/* ==================== 8-Block .8h alf_get_idx (8-bit & 10-bit!) ====================
 * Bit-exact for ALL 8-bit (max sum = 16320) AND 10-bit (max sum = 65472, 65472^2 < 2^32)!
 * Inputs: v0=V.8h, v1=H.8h, v2=D0.8h, v3=D1.8h, v31=alf_arg_var_tbl.
 * Outputs: v18.8h = class_idx, v16.8h = transpose_idx.
 */
.macro alf_get_idx_8x bit_depth, ac
        cmhs            v16.8h, v1.8h, v0.8h        // dir_hv = (V <= H)
        umax            v17.8h, v0.8h, v1.8h        // hv1
        umin            v18.8h, v0.8h, v1.8h        // hv0

        cmhs            v19.8h, v3.8h, v2.8h        // dir_d  = (D0 <= D1)
        umax            v20.8h, v2.8h, v3.8h        // d1
        umin            v21.8h, v2.8h, v3.8h        // d0

        add             v16.8h, v16.8h, v19.8h
        add             v16.8h, v16.8h, v19.8h
        neg             v16.8h, v16.8h              // transpose_idx (8 blocks!)

        // Exact 32-bit unsigned cross-multiply (max 65472^2 < 2^32!)
        umull           v22.4s, v20.4h, v18.4h
        umull2          v23.4s, v20.8h, v18.8h
        umull           v24.4s, v17.4h, v21.4h
        umull2          v25.4s, v17.8h, v21.8h
        cmhs            v22.4s, v24.4s, v22.4s
        cmhs            v23.4s, v25.4s, v23.4s
        uzp1            v22.8h, v22.8h, v23.8h      // dir1 mask (8x 16-bit)

        mov             v23.16b, v22.16b
        bsl             v23.16b, v17.16b, v20.16b   // hvd1
        mov             v24.16b, v22.16b
        bsl             v24.16b, v18.16b, v21.16b   // hvd0

        // Activity index: arg_var[min((sum_hv * ac) >> (BD - 1), 15)]
        uqadd           v25.8h, v0.8h,  v1.8h       // sat16(V + H): saturating >=65535 still >>(BD-2) >= 15!
    .if \ac == 2
        ushr            v25.8h, v25.8h, #(\bit_depth - 2)
    .else
        uqadd           v26.8h, v25.8h, v25.8h
        uqadd           v25.8h, v26.8h, v25.8h
        ushr            v25.8h, v25.8h, #(\bit_depth - 1)
    .endif
        movi            v26.8h, #15
        umin            v25.8h, v25.8h, v26.8h
        tbl             v18.16b, {v31.16b}, v25.16b // 8x uint16 arg_var lookup (arg_var[0]==0!)

        // Directionality strength:
        //   2*hvd1 > 9*hvd0  <==>  hvd1 > (9*hvd0) >> 1  <==>  hvd1 > 4*hvd0 + (hvd0 >> 1)
        //   hvd1 > 2*hvd0    <==>  hvd1 > sat16(2*hvd0)  (exact since hvd1 <= 65472 < 65535!)
        uqshl           v27.8h, v24.8h, #2          // sat16(4 * hvd0)
        ushr            v29.8h, v24.8h, #1          // hvd0 >> 1
        uqadd           v27.8h, v27.8h, v29.8h      // sat16((9 * hvd0) >> 1)
        uqadd           v28.8h, v24.8h, v24.8h      // sat16(2 * hvd0)
        cmhi            v26.8h, v23.8h, v27.8h      // strong
        cmhi            v27.8h, v23.8h, v28.8h      // weak

        and             v28.16b, v27.16b, v22.16b
        add             v26.8h, v27.8h, v26.8h
        add             v26.8h, v26.8h, v28.8h
        add             v26.8h, v26.8h, v28.8h
        sub             v18.8h, v18.8h, v26.8h
        shl             v26.8h, v26.8h, #2
        sub             v18.8h, v18.8h, v26.8h
.endm

/* ==================== 4-Block .4s alf_get_idx (12-bit!) ==================== */
.macro alf_get_idx_4x_12 ac
        cmhs            v16.4s, v1.4s, v0.4s
        umax            v17.4s, v0.4s, v1.4s
        umin            v18.4s, v0.4s, v1.4s
        cmhs            v19.4s, v3.4s, v2.4s
        umax            v20.4s, v2.4s, v3.4s
        umin            v21.4s, v2.4s, v3.4s
        add             v16.4s, v16.4s, v19.4s
        add             v16.4s, v16.4s, v19.4s
        neg             v16.4s, v16.4s
        umull           v22.2d, v20.2s, v18.2s
        umull2          v23.2d, v20.4s, v18.4s
        umull           v24.2d, v17.2s, v21.2s
        umull2          v25.2d, v17.4s, v21.4s
        cmhs            v22.2d, v24.2d, v22.2d
        cmhs            v23.2d, v25.2d, v23.2d
        uzp1            v22.4s, v22.4s, v23.4s
        mov             v23.16b, v22.16b
        bsl             v23.16b, v17.16b, v20.16b
        mov             v24.16b, v22.16b
        bsl             v24.16b, v18.16b, v21.16b
        add             v25.4s, v0.4s,  v1.4s
    .if \ac == 2
        ushr            v25.4s, v25.4s, #10
    .else
        add             v26.4s, v25.4s, v25.4s
        add             v25.4s, v26.4s, v25.4s
        ushr            v25.4s, v25.4s, #11
    .endif
        movi            v26.4s, #15
        umin            v25.4s, v25.4s, v26.4s
        tbl             v18.16b, {v31.16b}, v25.16b
        add             v26.4s, v23.4s, v23.4s
        shl             v27.4s, v24.4s, #3
        add             v27.4s, v27.4s, v24.4s
        add             v28.4s, v24.4s, v24.4s
        cmhi            v26.4s, v26.4s, v27.4s
        cmhi            v27.4s, v23.4s, v28.4s
        and             v28.16b, v27.16b, v22.16b
        add             v26.4s, v27.4s, v26.4s
        add             v26.4s, v26.4s, v28.4s
        add             v26.4s, v26.4s, v28.4s
        sub             v18.4s, v18.4s, v26.4s
        shl             v26.4s, v26.4s, #2
        sub             v18.4s, v18.4s, v26.4s
.endm

/* Process one full block row from 2 bands (x23 = bandA, x24 = bandB) */
.macro alf_block_row_2band_8 ac
        mov             x10, x23
        mov             x11, x24
        lsr             w14, w28, #2                // nb = width / 4 (>= 4)
        cmp             w14, #8
        b.lt            110f
100:    // 8 blocks/iter: exact 16B ldr q matches 16B str q from alf_grad_2rows_8!
        ldr             q0,  [x10, #0]
        ldr             q4,  [x11, #0]
        ldr             q1,  [x10, #64]
        ldr             q5,  [x11, #64]
        ldr             q2,  [x10, #128]
        ldr             q6,  [x11, #128]
        ldr             q3,  [x10, #192]
        ldr             q7,  [x11, #192]
        add             x10, x10, #16
        add             x11, x11, #16
        add             v0.8h, v0.8h, v4.8h
        add             v1.8h, v1.8h, v5.8h
        add             v2.8h, v2.8h, v6.8h
        add             v3.8h, v3.8h, v7.8h
        alf_get_idx_8x  8, \ac
        uxtl            v20.4s, v18.4h
        uxtl2           v21.4s, v18.8h
        uxtl            v22.4s, v16.4h
        uxtl2           v23.4s, v16.8h
        stp             q20, q21, [x19], #32
        stp             q22, q23, [x20], #32
        sub             w14, w14, #8
        cmp             w14, #8
        b.ge            100b
110:
        cmp             w14, #4
        b.lt            120f
        // 4-block tail: exact 8B ldr d matches 8B str d!
        ldr             d0,  [x10, #0]
        ldr             d4,  [x11, #0]
        ldr             d1,  [x10, #64]
        ldr             d5,  [x11, #64]
        ldr             d2,  [x10, #128]
        ldr             d6,  [x11, #128]
        ldr             d3,  [x10, #192]
        ldr             d7,  [x11, #192]
        add             x10, x10, #8
        add             x11, x11, #8
        add             v0.4h, v0.4h, v4.4h
        add             v1.4h, v1.4h, v5.4h
        add             v2.4h, v2.4h, v6.4h
        add             v3.4h, v3.4h, v7.4h
        alf_get_idx_8x  8, \ac
        uxtl            v20.4s, v18.4h
        uxtl            v22.4s, v16.4h
        str             q20, [x19], #16
        str             q22, [x20], #16
        sub             w14, w14, #4
120:
        cbz             w14, 130f
        // 2-block tail: exact 4B ldr s matches 4B str s!
        ldr             s0,  [x10, #0]
        ldr             s4,  [x11, #0]
        ldr             s1,  [x10, #64]
        ldr             s5,  [x11, #64]
        ldr             s2,  [x10, #128]
        ldr             s6,  [x11, #128]
        ldr             s3,  [x10, #192]
        ldr             s7,  [x11, #192]
        add             v0.4h, v0.4h, v4.4h
        add             v1.4h, v1.4h, v5.4h
        add             v2.4h, v2.4h, v6.4h
        add             v3.4h, v3.4h, v7.4h
        alf_get_idx_8x  8, \ac
        uxtl            v20.4s, v18.4h
        uxtl            v22.4s, v16.4h
        str             d20, [x19], #8
        str             d22, [x20], #8
130:
.endm

/* 10-bit block row: alf_grad_*_10 writes 8B str d per 4 blocks (4B str s for 2-block tail).
 * Load 2x 8B (ldp d, d? No: ldr d + ld1 {v.d}[1] or pair ldr d -> ZERO STLF stalls!) -> 8-block .8h get_idx!
 */
.macro alf_block_row_2band_10 ac
        mov             x10, x23
        mov             x11, x24
        lsr             w14, w28, #2
        cmp             w14, #8
        b.lt            110f
100:    // 8 blocks/iter: exact 8B loads matching 8B str d -> ZERO STLF stalls!
        ldr             d0,  [x10, #0]
        ldr             d8,  [x10, #8]
        ldr             d4,  [x11, #0]
        ldr             d9,  [x11, #8]
        ins             v0.d[1], v8.d[0]
        ins             v4.d[1], v9.d[0]
        ldr             d1,  [x10, #64]
        ldr             d8,  [x10, #72]
        ldr             d5,  [x11, #64]
        ldr             d9,  [x11, #72]
        ins             v1.d[1], v8.d[0]
        ins             v5.d[1], v9.d[0]
        ldr             d2,  [x10, #128]
        ldr             d8,  [x10, #136]
        ldr             d6,  [x11, #128]
        ldr             d9,  [x11, #136]
        ins             v2.d[1], v8.d[0]
        ins             v6.d[1], v9.d[0]
        ldr             d3,  [x10, #192]
        ldr             d8,  [x10, #200]
        ldr             d7,  [x11, #192]
        ldr             d9,  [x11, #200]
        ins             v3.d[1], v8.d[0]
        ins             v7.d[1], v9.d[0]
        add             x10, x10, #16
        add             x11, x11, #16
        add             v0.8h, v0.8h, v4.8h
        add             v1.8h, v1.8h, v5.8h
        add             v2.8h, v2.8h, v6.8h
        add             v3.8h, v3.8h, v7.8h
        alf_get_idx_8x  10, \ac
        uxtl            v20.4s, v18.4h
        uxtl2           v21.4s, v18.8h
        uxtl            v22.4s, v16.4h
        uxtl2           v23.4s, v16.8h
        stp             q20, q21, [x19], #32
        stp             q22, q23, [x20], #32
        sub             w14, w14, #8
        cmp             w14, #8
        b.ge            100b
110:
        cmp             w14, #4
        b.lt            120f
        ldr             d0,  [x10, #0]
        ldr             d4,  [x11, #0]
        ldr             d1,  [x10, #64]
        ldr             d5,  [x11, #64]
        ldr             d2,  [x10, #128]
        ldr             d6,  [x11, #128]
        ldr             d3,  [x10, #192]
        ldr             d7,  [x11, #192]
        add             x10, x10, #8
        add             x11, x11, #8
        add             v0.4h, v0.4h, v4.4h
        add             v1.4h, v1.4h, v5.4h
        add             v2.4h, v2.4h, v6.4h
        add             v3.4h, v3.4h, v7.4h
        alf_get_idx_8x  10, \ac
        uxtl            v20.4s, v18.4h
        uxtl            v22.4s, v16.4h
        str             q20, [x19], #16
        str             q22, [x20], #16
        sub             w14, w14, #4
120:
        cbz             w14, 130f
        ldr             s0,  [x10, #0]
        ldr             s4,  [x11, #0]
        ldr             s1,  [x10, #64]
        ldr             s5,  [x11, #64]
        ldr             s2,  [x10, #128]
        ldr             s6,  [x11, #128]
        ldr             s3,  [x10, #192]
        ldr             s7,  [x11, #192]
        add             v0.4h, v0.4h, v4.4h
        add             v1.4h, v1.4h, v5.4h
        add             v2.4h, v2.4h, v6.4h
        add             v3.4h, v3.4h, v7.4h
        alf_get_idx_8x  10, \ac
        uxtl            v20.4s, v18.4h
        uxtl            v22.4s, v16.4h
        str             d20, [x19], #8
        str             d22, [x20], #8
130:
.endm

/* 12-bit block row: exact 16B ldr q (4 blocks) + 8B ldr d (2-block tail) -> ZERO STLF! */
.macro alf_block_row_2band_12 ac
        mov             x10, x23
        mov             x11, x24
        lsr             w14, w28, #2
100:
        ldr             q0,  [x10, #0]
        ldr             q4,  [x11, #0]
        ldr             q1,  [x10, #128]
        ldr             q5,  [x11, #128]
        ldr             q2,  [x10, #256]
        ldr             q6,  [x11, #256]
        ldr             q3,  [x10, #384]
        ldr             q7,  [x11, #384]
        add             x10, x10, #16
        add             x11, x11, #16
        add             v0.4s, v0.4s, v4.4s
        add             v1.4s, v1.4s, v5.4s
        add             v2.4s, v2.4s, v6.4s
        add             v3.4s, v3.4s, v7.4s
        alf_get_idx_4x_12 \ac
        str             q18, [x19], #16
        str             q16, [x20], #16
        sub             w14, w14, #4
        cmp             w14, #4
        b.ge            100b
        cbz             w14, 130f
        ldr             d0,  [x10, #0]
        ldr             d4,  [x11, #0]
        ldr             d1,  [x10, #128]
        ldr             d5,  [x11, #128]
        ldr             d2,  [x10, #256]
        ldr             d6,  [x11, #256]
        ldr             d3,  [x10, #384]
        ldr             d7,  [x11, #384]
        add             v0.2s, v0.2s, v4.2s
        add             v1.2s, v1.2s, v5.2s
        add             v2.2s, v2.2s, v6.2s
        add             v3.2s, v3.2s, v7.2s
        alf_get_idx_4x_12 \ac
        str             d18, [x19], #8
        str             d16, [x20], #8
130:
.endm

/* ==================== Zero-stack register-only width == 8 fast path ==================== */
.macro alf_w8_grad_row pix_size, dst_q, yreg
        mov             x9,  x7
        add             x10, x9,  x3
        add             x11, x10, x3
        add             x12, x11, x3
        mov             x7,  x11
        add             w13, w6,  #2
        cmp             \yreg, w6
        csel            x12, x11, x12, eq
        cmp             \yreg, w13
        csel            x9,  x10, x9,  eq

    .if \pix_size == 1
        ldur            d0,  [x9,  #-1]
        ldur            d1,  [x9,  #5]
        ldur            d2,  [x10, #-1]
        ldur            d3,  [x10, #5]
        ldur            d4,  [x11, #-1]
        ldur            d5,  [x11, #5]
        ldr             d6,  [x12]
        ldur            d7,  [x12, #5]
        ext             v1.8b, v1.8b, v1.8b, #2
        ext             v3.8b, v3.8b, v3.8b, #2
        ext             v5.8b, v5.8b, v5.8b, #2
        ext             v7.8b, v7.8b, v7.8b, #3
        ins             v0.d[1], v1.d[0]
        ins             v2.d[1], v3.d[0]
        ins             v4.d[1], v5.d[0]
        ins             v6.d[1], v7.d[0]
        uzp1            v16.16b, v0.16b, v0.16b
        uzp2            v17.16b, v0.16b, v0.16b
        ext             v18.8b,  v16.8b, v16.8b, #1
        uzp1            v19.16b, v2.16b, v2.16b
        uzp2            v20.16b, v2.16b, v2.16b
        ext             v21.8b,  v19.8b, v19.8b, #1
        ext             v22.8b,  v20.8b, v20.8b, #1
        uzp1            v23.16b, v4.16b, v4.16b
        uzp2            v24.16b, v4.16b, v4.16b
        ext             v25.8b,  v23.8b, v23.8b, #1
        ext             v26.8b,  v24.8b, v24.8b, #1
        uzp1            v27.16b, v6.16b, v6.16b
        uzp2            v28.16b, v6.16b, v6.16b
        ext             v29.8b,  v27.8b, v27.8b, #1
        alf_grad_math_8_half , 8b, v16, v17, v18, v19, v20, v21, v22, v23, v24, v25, v26, v27, v28, v29, v2, v3, v4, v5
    .else
        ldur            q0,  [x9,  #-2]
        ldur            q1,  [x9,  #10]
        ldur            q2,  [x10, #-2]
        ldur            q3,  [x10, #10]
        ldur            q4,  [x11, #-2]
        ldur            q5,  [x11, #10]
        ldr             q6,  [x12]
        ldur            q7,  [x12, #10]
        ext             v1.16b, v1.16b, v1.16b, #4
        ext             v3.16b, v3.16b, v3.16b, #4
        ext             v5.16b, v5.16b, v5.16b, #4
        ext             v7.16b, v7.16b, v7.16b, #6
        uzp1            v16.8h, v0.8h, v1.8h
        uzp2            v17.8h, v0.8h, v1.8h
        ext             v18.16b, v16.16b, v16.16b, #2
        uzp1            v19.8h, v2.8h, v3.8h
        uzp2            v20.8h, v2.8h, v3.8h
        ext             v21.16b, v19.16b, v19.16b, #2
        ext             v22.16b, v20.16b, v20.16b, #2
        uzp1            v23.8h, v4.8h, v5.8h
        uzp2            v24.8h, v4.8h, v5.8h
        ext             v25.16b, v23.16b, v23.16b, #2
        ext             v26.16b, v24.16b, v24.16b, #2
        uzp1            v27.8h, v6.8h, v7.8h
        uzp2            v28.8h, v6.8h, v7.8h
        ext             v29.16b, v27.16b, v27.16b, #2
        alf_grad_math_16_named 8h, v16, v17, v18, v19, v20, v21, v22, v23, v24, v25, v26, v27, v28, v29, v2, v3, v4, v5
    .endif
        addp            v2.8h,  v2.8h,  v3.8h
        addp            v4.8h,  v4.8h,  v5.8h
        ext             v3.16b, v2.16b, v2.16b, #8
        ext             v5.16b, v4.16b, v4.16b, #8
        ext             v0.8b,  v2.8b,  v2.8b,  #2
        ext             v1.8b,  v3.8b,  v3.8b,  #2
        ext             v6.8b,  v4.8b,  v4.8b,  #2
        ext             v7.8b,  v5.8b,  v5.8b,  #2
        add             v2.4h,  v2.4h,  v0.4h
        add             v3.4h,  v3.4h,  v1.4h
        add             v4.4h,  v4.4h,  v6.4h
        add             v5.4h,  v5.4h,  v7.4h
        trn1            v2.2s,  v2.2s,  v3.2s
        trn1            v4.2s,  v4.2s,  v5.2s
        trn1            \dst_q\().2d, v2.2d, v4.2d
.endm

.macro alf_w8_finish bit_depth, rows, ac, qA, qB, qC, qD
    .if \rows == 4
        uaddl           v0.4s, \qA\().4h, \qB\().4h
        uaddl           v4.4s, \qC\().4h, \qD\().4h
        uaddl2          v2.4s, \qA\().8h, \qB\().8h
        uaddl2          v5.4s, \qC\().8h, \qD\().8h
        add             v0.4s, v0.4s, v4.4s
        add             v2.4s, v2.4s, v5.4s
    .else
        uaddl           v0.4s, \qA\().4h, \qB\().4h
        uaddl2          v2.4s, \qA\().8h, \qB\().8h
        uaddw           v0.4s, v0.4s, \qC\().4h
        uaddw2          v2.4s, v2.4s, \qC\().8h
    .endif
        ext             v1.16b, v0.16b, v0.16b, #8
        ext             v3.16b, v2.16b, v2.16b, #8
        cmhs            v16.2s, v1.2s, v0.2s
        umax            v17.2s, v0.2s, v1.2s
        umin            v18.2s, v0.2s, v1.2s
        cmhs            v19.2s, v3.2s, v2.2s
        umax            v20.2s, v2.2s, v3.2s
        umin            v21.2s, v2.2s, v3.2s
        add             v16.2s, v16.2s, v19.2s
        add             v16.2s, v16.2s, v19.2s
        neg             v16.2s, v16.2s
        umull           v22.2d, v20.2s, v18.2s
        umull           v24.2d, v17.2s, v21.2s
        cmhs            v22.2d, v24.2d, v22.2d
        uzp1            v22.2s, v22.2s, v22.2s
        mov             v23.8b, v22.8b
        bsl             v23.8b, v17.8b, v20.8b
        mov             v24.8b, v22.8b
        bsl             v24.8b, v18.8b, v21.8b
        add             v25.2s, v0.2s,  v1.2s
    .if \ac == 2
        ushr            v25.2s, v25.2s, #(\bit_depth - 2)
    .else
        add             v26.2s, v25.2s, v25.2s
        add             v25.2s, v26.2s, v25.2s
        ushr            v25.2s, v25.2s, #(\bit_depth - 1)
    .endif
        movi            v26.2s, #15
        umin            v25.2s, v25.2s, v26.2s
        tbl             v18.8b, {v31.16b}, v25.8b
        add             v26.2s, v23.2s, v23.2s
        shl             v27.2s, v24.2s, #3
        add             v27.2s, v27.2s, v24.2s
        add             v28.2s, v24.2s, v24.2s
        cmhi            v26.2s, v26.2s, v27.2s
        cmhi            v27.2s, v23.2s, v28.2s
        and             v28.8b, v27.8b, v22.8b
        add             v26.2s, v27.2s, v26.2s
        add             v26.2s, v26.2s, v28.2s
        add             v26.2s, v26.2s, v28.2s
        sub             v18.2s, v18.2s, v26.2s
        shl             v26.2s, v26.2s, #2
        sub             v18.2s, v18.2s, v26.2s
        str             d18, [x0], #8
        str             d16, [x1], #8
.endm

/* Helper: add two single-row bands [x0] += [x25] (256B for 8/10-bit, 512B for 12-bit) */
.macro alf_add_band_16 dst, src
        .irp off, 0, 32, 64, 96, 128, 160, 192, 224
        ldp             q0, q1, [\dst, #\off]
        ldp             q2, q3, [\src, #\off]
        add             v0.8h, v0.8h, v2.8h
        add             v1.8h, v1.8h, v3.8h
        stp             q0, q1, [\dst, #\off]
        .endr
.endm

.macro alf_add_band_32 dst, src
        .irp off, 0, 32, 64, 96, 128, 160, 192, 224, 256, 288, 320, 352, 384, 416, 448, 480
        ldp             q0, q1, [\dst, #\off]
        ldp             q2, q3, [\src, #\off]
        add             v0.4s, v0.4s, v2.4s
        add             v1.4s, v1.4s, v3.4s
        stp             q0, q1, [\dst, #\off]
        .endr
.endm

/* void ff_vvc_alf_classify_{8,10,12}_neon(int *class_idx, int *transpose_idx,
 *     const uint8_t *src, ptrdiff_t src_stride, int width, int height, int vb_pos)
 */
.macro alf_classify_full bit_depth, pix_size, band_bytes, fn_2r, fn_1r
function ff_vvc_alf_classify_\bit_depth\()_neon, export=1
        cmp             w4, #8
        b.ne            10f

        stp             d8,  d9,  [sp, #-32]!
        stp             d10, d11, [sp, #16]
        movrel          x17, alf_arg_var_tbl
        ldr             q31, [x17]
        add             x8,  x3,  x3, lsl #1
        sub             x7,  x2,  x8
        sub             x7,  x7,  #(2 * \pix_size)
        mov             w8,  #0
        alf_w8_grad_row \pix_size, v8,  w8
        mov             w8,  #2
        alf_w8_grad_row \pix_size, v9,  w8
        mov             w14, #0
50:
        add             w8,  w14, #4
        alf_w8_grad_row \pix_size, v10, w8
        add             w8,  w14, #6
        alf_w8_grad_row \pix_size, v11, w8
        add             w8,  w14, #4
        cmp             w8,  w6
        b.eq            51f
        cmp             w14, w6
        b.eq            52f
        alf_w8_finish   \bit_depth, 4, 2, v8, v9, v10, v11
        b               53f
51:
        alf_w8_finish   \bit_depth, 3, 3, v8, v9, v10, v11
        b               53f
52:
        alf_w8_finish   \bit_depth, 3, 3, v9, v10, v11, v8
53:
        mov             v8.16b,  v10.16b
        mov             v9.16b,  v11.16b
        add             w14, w14, #4
        cmp             w14, w5
        b.lt            50b
        ldp             d10, d11, [sp, #16]
        ldp             d8,  d9,  [sp], #32
        ret

10:     // General width >= 16: 3 x band_bytes L1-hot ring buffer (2 active bands + 1 VB scratch)
        stp             x29, x30, [sp, #-160]!
        stp             x19, x20, [sp, #16]
        stp             x21, x22, [sp, #32]
        stp             x23, x24, [sp, #48]
        stp             x25, x26, [sp, #64]
        stp             x27, x28, [sp, #80]
        stp             d8,  d9,  [sp, #96]
        stp             d10, d11, [sp, #112]
        stp             d12, d13, [sp, #128]
        stp             d14, d15, [sp, #144]
        sub             sp,  sp,  #(3 * \band_bytes)

        mov             x19, x0                     // class_idx
        mov             x20, x1                     // transpose_idx
        mov             x22, x3                     // src_stride
        add             x8,  x3,  x3,  lsl #1
        sub             x21, x2,  x8
        sub             x21, x21, #(2 * \pix_size)
        mov             w28, w4                     // width
        mov             w16, w5                     // height
        mov             w27, w6                     // vb_pos

        mov             x23, sp                     // band_prev
        add             x24, sp,  #\band_bytes      // band_cur
        add             x25, sp,  #(2 * \band_bytes)// band_tmp (for VB split)

        movrel          x17, alf_arg_var_tbl
        ldr             q31, [x17]

        // Precompute initial band_prev (y = 0, y = 2).
        // If vb_pos == 0 (below VB at y_block=0), row(0) is skipped so band_prev = row(2) only!
        cbz             w27, 11f
        cmp             w27, #2
        b.eq            12f
        mov             x0,  x23
        bl              \fn_2r
        b               15f
11:     // vb_pos == 0: advance past y=0 and compute only y=2 into band_prev
        add             x21, x21, x22, lsl #1
        mov             x0,  x23
        mov             w1,  #2
        bl              \fn_1r
        b               15f
12:     // Exotic vb_pos == 2: compute y=0 and y=2 with VB clamp and sum
        mov             x0,  x23
        mov             w1,  #0
        bl              \fn_1r
        mov             x0,  x25
        mov             w1,  #2
        bl              \fn_1r
    .if \bit_depth <= 10
        alf_add_band_16 x23, x25
    .else
        alf_add_band_32 x23, x25
    .endif

15:
        mov             w15, #0                     // y_block = 0
1:
        add             w8,  w15, #4
        cmp             w8,  w27
        b.eq            2f                          // above VB: split y+4 and y+6!

        // Normal OR below-VB row: compute band_cur = row(y+4) + row(y+6) via fused 2-row kernel!
        // (Guard exotic non-multiple-of-4 vb_pos hitting y+4, y+6, y+2)
        sub             w9,  w8,  w27               // (y+4) - vb_pos
        cmp             w9,  #2
        b.ls            18f                         // fall back to 1row+1row only if (y+4) in [vb_pos..vb_pos+2]
        cmn             w9,  #2
        b.eq            18f                         // or (y+6) == vb_pos
        mov             x0,  x24
        bl              \fn_2r
        b               19f
18:
        mov             x0,  x24
        add             w1,  w15, #4
        bl              \fn_1r
        mov             x0,  x25
        add             w1,  w15, #6
        bl              \fn_1r
    .if \bit_depth <= 10
        alf_add_band_16 x24, x25
    .else
        alf_add_band_32 x24, x25
    .endif
19:
        cmp             w15, w27
        b.eq            3f                          // below VB: ac = 3!
        // Normal block row: band_prev + band_cur, ac = 2
        alf_block_row_2band_\bit_depth 2
        // Swap band_prev <-> band_cur
        mov             x8,  x23
        mov             x23, x24
        mov             x24, x8
        b               4f

2:      // Above VB (y_block + 4 == vb_pos): compute row(y+4) into x24, row(y+6) into x25!
        mov             x0,  x24
        add             w1,  w15, #4
        bl              \fn_1r
        mov             x0,  x25
        add             w1,  w15, #6
        bl              \fn_1r
        // Classify using band_prev (x23) + row(y+4) (x24), ac = 3!
        alf_block_row_2band_\bit_depth 3
        // Next row (y_block == vb_pos) needs ONLY row(y+6) (x25) as its band_prev!
        mov             x8,  x23
        mov             x23, x25
        mov             x25, x8
        b               4f

3:      // Below VB (y_block == vb_pos): band_prev (x23=row(vb+2)) + band_cur (x24), ac = 3!
        alf_block_row_2band_\bit_depth 3
        mov             x8,  x23
        mov             x23, x24
        mov             x24, x8

4:
        add             w15, w15, #4
        cmp             w15, w16
        b.lt            1b

        add             sp,  sp,  #(3 * \band_bytes)
        ldp             d14, d15, [sp, #144]
        ldp             d12, d13, [sp, #128]
        ldp             d10, d11, [sp, #112]
        ldp             d8,  d9,  [sp, #96]
        ldp             x27, x28, [sp, #80]
        ldp             x25, x26, [sp, #64]
        ldp             x23, x24, [sp, #48]
        ldp             x21, x22, [sp, #32]
        ldp             x19, x20, [sp, #16]
        ldp             x29, x30, [sp], #160
        ret
endfunc
.endm

alf_classify_full 8,  1, 256, alf_grad_2rows_8,  alf_grad_1row_8
alf_classify_full 10, 2, 256, alf_grad_2rows_10, alf_grad_1row_10
alf_classify_full 12, 2, 512, alf_grad_2rows_12, alf_grad_1row_12
