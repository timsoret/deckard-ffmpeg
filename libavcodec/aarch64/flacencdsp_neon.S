/*
 * Clean-room LGPL-2.1+ AArch64 NEON FLAC encoder DSP functions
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
 * void ff_flac_enc_lpc_16_neon(int32_t *res, const int32_t *smp, int len,
 *                              int order, const int32_t *coefs, int shift)
 * Pure 32-bit int32 FIR, 32 samples/iter (8x int32x4 accs hiding 3-cyc mla latency!),
 * 4-tap unrolled indexed mla (v0 holds coefs in legal v0..v15 range).
 */
function ff_flac_enc_lpc_16_neon, export=1
        cmp             w2,  #0
        b.le            9f
        sxtw            x2,  w2
        sxtw            x3,  w3

        // Warm-up copy: res[0 .. min(order, len) - 1]
        cmp             x3,  x2
        csel            x6,  x2,  x3,  gt
        mov             x7,  #0
1:
        cmp             x7,  x6
        b.ge            2f
        ldr             w8,  [x1, x7, lsl #2]
        str             w8,  [x0, x7, lsl #2]
        add             x7,  x7,  #1
        b               1b
2:
        subs            x2,  x2,  x3
        b.le            9f

        add             x0,  x0,  x3, lsl #2    // res += order
        add             x1,  x1,  x3, lsl #2    // smp += order
        neg             w6,  w5
        dup             v1.4s, w6               // -shift for sshl

        // Main 32-sample outer loop (8 accumulators v16..v23)
3:
        cmp             x2,  #32
        b.lt            35f
        movi            v16.4s, #0
        movi            v17.4s, #0
        movi            v18.4s, #0
        movi            v19.4s, #0
        movi            v20.4s, #0
        movi            v21.4s, #0
        movi            v22.4s, #0
        movi            v23.4s, #0
        mov             x7,  x3                 // rem_taps = order
        mov             x8,  x4                 // coefs_ptr
        sub             x9,  x1,  #4            // tap 0 ptr
        sub             x10, x1,  #8            // tap 1 ptr
        sub             x11, x1,  #12           // tap 2 ptr
        sub             x12, x1,  #16           // tap 3 ptr

        cmp             x7,  #4
        b.lt            5f
4:
        ldr             q0,  [x8], #16          // [c0, c1, c2, c3] in legal v0..v15

        ldp             q2,  q3,  [x9]
        ldp             q4,  q5,  [x9, #32]
        ldp             q6,  q7,  [x9, #64]
        ldp             q24, q25, [x9, #96]
        sub             x9,  x9,  #16
        mla             v16.4s, v2.4s,  v0.s[0]
        mla             v17.4s, v3.4s,  v0.s[0]
        mla             v18.4s, v4.4s,  v0.s[0]
        mla             v19.4s, v5.4s,  v0.s[0]
        mla             v20.4s, v6.4s,  v0.s[0]
        mla             v21.4s, v7.4s,  v0.s[0]
        mla             v22.4s, v24.4s, v0.s[0]
        mla             v23.4s, v25.4s, v0.s[0]

        ldp             q2,  q3,  [x10]
        ldp             q4,  q5,  [x10, #32]
        ldp             q6,  q7,  [x10, #64]
        ldp             q24, q25, [x10, #96]
        sub             x10, x10, #16
        mla             v16.4s, v2.4s,  v0.s[1]
        mla             v17.4s, v3.4s,  v0.s[1]
        mla             v18.4s, v4.4s,  v0.s[1]
        mla             v19.4s, v5.4s,  v0.s[1]
        mla             v20.4s, v6.4s,  v0.s[1]
        mla             v21.4s, v7.4s,  v0.s[1]
        mla             v22.4s, v24.4s, v0.s[1]
        mla             v23.4s, v25.4s, v0.s[1]

        ldp             q2,  q3,  [x11]
        ldp             q4,  q5,  [x11, #32]
        ldp             q6,  q7,  [x11, #64]
        ldp             q24, q25, [x11, #96]
        sub             x11, x11, #16
        mla             v16.4s, v2.4s,  v0.s[2]
        mla             v17.4s, v3.4s,  v0.s[2]
        mla             v18.4s, v4.4s,  v0.s[2]
        mla             v19.4s, v5.4s,  v0.s[2]
        mla             v20.4s, v6.4s,  v0.s[2]
        mla             v21.4s, v7.4s,  v0.s[2]
        mla             v22.4s, v24.4s, v0.s[2]
        mla             v23.4s, v25.4s, v0.s[2]

        ldp             q2,  q3,  [x12]
        ldp             q4,  q5,  [x12, #32]
        ldp             q6,  q7,  [x12, #64]
        ldp             q24, q25, [x12, #96]
        sub             x12, x12, #16
        mla             v16.4s, v2.4s,  v0.s[3]
        mla             v17.4s, v3.4s,  v0.s[3]
        mla             v18.4s, v4.4s,  v0.s[3]
        mla             v19.4s, v5.4s,  v0.s[3]
        mla             v20.4s, v6.4s,  v0.s[3]
        mla             v21.4s, v7.4s,  v0.s[3]
        mla             v22.4s, v24.4s, v0.s[3]
        mla             v23.4s, v25.4s, v0.s[3]

        sub             x7,  x7,  #4
        cmp             x7,  #4
        b.ge            4b
5:
        cbz             x7,  55f
51:
        ldr             w13, [x8], #4
        dup             v0.4s, w13
        ldp             q2,  q3,  [x9]
        ldp             q4,  q5,  [x9, #32]
        ldp             q6,  q7,  [x9, #64]
        ldp             q24, q25, [x9, #96]
        sub             x9,  x9,  #4
        mla             v16.4s, v2.4s,  v0.4s
        mla             v17.4s, v3.4s,  v0.4s
        mla             v18.4s, v4.4s,  v0.4s
        mla             v19.4s, v5.4s,  v0.4s
        mla             v20.4s, v6.4s,  v0.4s
        mla             v21.4s, v7.4s,  v0.4s
        mla             v22.4s, v24.4s, v0.4s
        mla             v23.4s, v25.4s, v0.4s
        subs            x7,  x7,  #1
        b.gt            51b
55:
        sshl            v16.4s, v16.4s, v1.4s
        sshl            v17.4s, v17.4s, v1.4s
        sshl            v18.4s, v18.4s, v1.4s
        sshl            v19.4s, v19.4s, v1.4s
        sshl            v20.4s, v20.4s, v1.4s
        sshl            v21.4s, v21.4s, v1.4s
        sshl            v22.4s, v22.4s, v1.4s
        sshl            v23.4s, v23.4s, v1.4s
        ldp             q2,  q3,  [x1], #32
        ldp             q4,  q5,  [x1], #32
        ldp             q6,  q7,  [x1], #32
        ldp             q24, q25, [x1], #32
        sub             v2.4s,  v2.4s,  v16.4s
        sub             v3.4s,  v3.4s,  v17.4s
        sub             v4.4s,  v4.4s,  v18.4s
        sub             v5.4s,  v5.4s,  v19.4s
        sub             v6.4s,  v6.4s,  v20.4s
        sub             v7.4s,  v7.4s,  v21.4s
        sub             v24.4s, v24.4s, v22.4s
        sub             v25.4s, v25.4s, v23.4s
        stp             q2,  q3,  [x0], #32
        stp             q4,  q5,  [x0], #32
        stp             q6,  q7,  [x0], #32
        stp             q24, q25, [x0], #32
        sub             x2,  x2,  #32
        b               3b

        // 4-sample tail
35:
6:
        cmp             x2,  #4
        b.lt            7f
        movi            v16.4s, #0
        mov             x7,  x3
        mov             x8,  x4
        sub             x9,  x1,  #4
61:
        ldr             w10, [x8], #4
        dup             v0.4s, w10
        ldr             q2,  [x9]
        mla             v16.4s, v2.4s, v0.4s
        sub             x9,  x9,  #4
        subs            x7,  x7,  #1
        b.gt            61b
        sshl            v16.4s, v16.4s, v1.4s
        ldr             q2,  [x1], #16
        sub             v2.4s, v2.4s, v16.4s
        str             q2,  [x0], #16
        sub             x2,  x2,  #4
        b               6b

        // Exact scalar tail (0..3 samples, zero overwrite past len)
7:
        cbz             x2,  9f
8:
        mov             w11, #0
        mov             x7,  x3
        mov             x8,  x4
        sub             x9,  x1,  #4
81:
        ldr             w10, [x8], #4
        ldr             w12, [x9], #-4
        madd            w11, w10, w12, w11
        subs            x7,  x7,  #1
        b.gt            81b
        asr             w11, w11, w5
        ldr             w12, [x1], #4
        sub             w12, w12, w11
        str             w12, [x0], #4
        subs            x2,  x2,  #1
        b.gt            8b
9:
        ret
endfunc

/*
 * void ff_flac_enc_lpc_32_neon(int32_t *res, const int32_t *smp, int len,
 *                              int order, const int32_t *coefs, int shift)
 * Exact 64-bit FIR + sshl + sqxtn/sqxtn2, 16 samples/iter (8x int64x2 accs
 * hiding 3-cycle smlal latency completely!), 4 independent tap pointers!
 */
function ff_flac_enc_lpc_32_neon, export=1
        cmp             w2,  #0
        b.le            9f
        sxtw            x2,  w2
        sxtw            x3,  w3

        // Warm-up copy
        cmp             x3,  x2
        csel            x6,  x2,  x3,  gt
        mov             x7,  #0
1:
        cmp             x7,  x6
        b.ge            2f
        ldr             w8,  [x1, x7, lsl #2]
        str             w8,  [x0, x7, lsl #2]
        add             x7,  x7,  #1
        b               1b
2:
        subs            x2,  x2,  x3
        b.le            9f

        add             x0,  x0,  x3, lsl #2    // res += order
        add             x1,  x1,  x3, lsl #2    // smp += order
        sxtw            x6,  w5
        neg             x6,  x6
        dup             v1.2d, x6               // -shift for 64-bit sshl

        // Main 16-sample outer loop (8x int64x2 accumulators v16..v23)
3:
        cmp             x2,  #16
        b.lt            6f
        movi            v16.2d, #0
        movi            v17.2d, #0
        movi            v18.2d, #0
        movi            v19.2d, #0
        movi            v20.2d, #0
        movi            v21.2d, #0
        movi            v22.2d, #0
        movi            v23.2d, #0
        mov             x7,  x3                 // rem_taps
        mov             x8,  x4                 // coefs_ptr
        sub             x9,  x1,  #4
        sub             x10, x1,  #8
        sub             x11, x1,  #12
        sub             x12, x1,  #16

        cmp             x7,  #4
        b.lt            5f
4:
        ldr             q0,  [x8], #16          // [c0, c1, c2, c3] in legal v0..v15

        ldp             q2,  q3,  [x9]
        ldp             q4,  q5,  [x9, #32]
        sub             x9,  x9,  #16
        smlal           v16.2d, v2.2s, v0.s[0]
        smlal2          v17.2d, v2.4s, v0.s[0]
        smlal           v18.2d, v3.2s, v0.s[0]
        smlal2          v19.2d, v3.4s, v0.s[0]
        smlal           v20.2d, v4.2s, v0.s[0]
        smlal2          v21.2d, v4.4s, v0.s[0]
        smlal           v22.2d, v5.2s, v0.s[0]
        smlal2          v23.2d, v5.4s, v0.s[0]

        ldp             q6,  q7,  [x10]
        ldp             q24, q25, [x10, #32]
        sub             x10, x10, #16
        smlal           v16.2d, v6.2s,  v0.s[1]
        smlal2          v17.2d, v6.4s,  v0.s[1]
        smlal           v18.2d, v7.2s,  v0.s[1]
        smlal2          v19.2d, v7.4s,  v0.s[1]
        smlal           v20.2d, v24.2s, v0.s[1]
        smlal2          v21.2d, v24.4s, v0.s[1]
        smlal           v22.2d, v25.2s, v0.s[1]
        smlal2          v23.2d, v25.4s, v0.s[1]

        ldp             q2,  q3,  [x11]
        ldp             q4,  q5,  [x11, #32]
        sub             x11, x11, #16
        smlal           v16.2d, v2.2s, v0.s[2]
        smlal2          v17.2d, v2.4s, v0.s[2]
        smlal           v18.2d, v3.2s, v0.s[2]
        smlal2          v19.2d, v3.4s, v0.s[2]
        smlal           v20.2d, v4.2s, v0.s[2]
        smlal2          v21.2d, v4.4s, v0.s[2]
        smlal           v22.2d, v5.2s, v0.s[2]
        smlal2          v23.2d, v5.4s, v0.s[2]

        ldp             q6,  q7,  [x12]
        ldp             q24, q25, [x12, #32]
        sub             x12, x12, #16
        smlal           v16.2d, v6.2s,  v0.s[3]
        smlal2          v17.2d, v6.4s,  v0.s[3]
        smlal           v18.2d, v7.2s,  v0.s[3]
        smlal2          v19.2d, v7.4s,  v0.s[3]
        smlal           v20.2d, v24.2s, v0.s[3]
        smlal2          v21.2d, v24.4s, v0.s[3]
        smlal           v22.2d, v25.2s, v0.s[3]
        smlal2          v23.2d, v25.4s, v0.s[3]

        sub             x7,  x7,  #4
        cmp             x7,  #4
        b.ge            4b
5:
        cbz             x7,  55f
51:
        ldr             w13, [x8], #4
        dup             v0.2s, w13
        ldp             q2,  q3,  [x9]
        ldp             q4,  q5,  [x9, #32]
        sub             x9,  x9,  #4
        smlal           v16.2d, v2.2s, v0.s[0]
        smlal2          v17.2d, v2.4s, v0.s[0]
        smlal           v18.2d, v3.2s, v0.s[0]
        smlal2          v19.2d, v3.4s, v0.s[0]
        smlal           v20.2d, v4.2s, v0.s[0]
        smlal2          v21.2d, v4.4s, v0.s[0]
        smlal           v22.2d, v5.2s, v0.s[0]
        smlal2          v23.2d, v5.4s, v0.s[0]
        subs            x7,  x7,  #1
        b.gt            51b
55:
        sshl            v16.2d, v16.2d, v1.2d
        sshl            v17.2d, v17.2d, v1.2d
        sshl            v18.2d, v18.2d, v1.2d
        sshl            v19.2d, v19.2d, v1.2d
        sshl            v20.2d, v20.2d, v1.2d
        sshl            v21.2d, v21.2d, v1.2d
        sshl            v22.2d, v22.2d, v1.2d
        sshl            v23.2d, v23.2d, v1.2d
        sqxtn           v16.2s, v16.2d
        sqxtn2          v16.4s, v17.2d
        sqxtn           v18.2s, v18.2d
        sqxtn2          v18.4s, v19.2d
        sqxtn           v20.2s, v20.2d
        sqxtn2          v20.4s, v21.2d
        sqxtn           v22.2s, v22.2d
        sqxtn2          v22.4s, v23.2d
        ldp             q2,  q3,  [x1], #32
        ldp             q4,  q5,  [x1], #32
        sub             v2.4s,  v2.4s,  v16.4s
        sub             v3.4s,  v3.4s,  v18.4s
        sub             v4.4s,  v4.4s,  v20.4s
        sub             v5.4s,  v5.4s,  v22.4s
        stp             q2,  q3,  [x0], #32
        stp             q4,  q5,  [x0], #32
        sub             x2,  x2,  #16
        b               3b

        // 8-sample tail
6:
        cmp             x2,  #8
        b.lt            7f
        movi            v16.2d, #0
        movi            v17.2d, #0
        movi            v18.2d, #0
        movi            v19.2d, #0
        mov             x7,  x3
        mov             x8,  x4
        sub             x9,  x1,  #4
61:
        ldr             w10, [x8], #4
        dup             v0.2s, w10
        ldp             q2,  q3,  [x9]
        sub             x9,  x9,  #4
        smlal           v16.2d, v2.2s, v0.s[0]
        smlal2          v17.2d, v2.4s, v0.s[0]
        smlal           v18.2d, v3.2s, v0.s[0]
        smlal2          v19.2d, v3.4s, v0.s[0]
        subs            x7,  x7,  #1
        b.gt            61b
        sshl            v16.2d, v16.2d, v1.2d
        sshl            v17.2d, v17.2d, v1.2d
        sshl            v18.2d, v18.2d, v1.2d
        sshl            v19.2d, v19.2d, v1.2d
        sqxtn           v16.2s, v16.2d
        sqxtn2          v16.4s, v17.2d
        sqxtn           v18.2s, v18.2d
        sqxtn2          v18.4s, v19.2d
        ldp             q2,  q3,  [x1], #32
        sub             v2.4s, v2.4s, v16.4s
        sub             v3.4s, v3.4s, v18.4s
        stp             q2,  q3,  [x0], #32
        sub             x2,  x2,  #8

        // Exact scalar tail (0..7 samples, zero overwrite past len)
7:
        cbz             x2,  9f
8:
        mov             x11, #0
        mov             x7,  x3
        mov             x8,  x4
        sub             x9,  x1,  #4
81:
        ldr             w10, [x8], #4
        ldr             w12, [x9], #-4
        smaddl          x11, w10, w12, x11
        subs            x7,  x7,  #1
        b.gt            81b
        asr             x11, x11, x5
        fmov            d0,  x11
        sqxtn           s0,  d0                 // exact av_clipl_int32(x11)
        fmov            w11, s0
        ldr             w12, [x1], #4
        sub             w12, w12, w11
        str             w12, [x0], #4
        subs            x2,  x2,  #1
        b.gt            8b
9:
        ret
endfunc

/*
 * void ff_flac_rice_sum_top_neon(uint64_t *sums, const int32_t *res, int n,
 *                                int pred_order, int pmax)
 * Fused zigzag fold + uadalp 64-bit partition sum directly from residual[].
 */
function ff_flac_rice_sum_top_neon, export=1
        mov             w5,  #1
        lsl             w5,  w5,  w4            // parts = 1 << pmax
        lsr             w6,  w2,  w4            // psize = n >> pmax
        sxtw            x3,  w3
        sxtw            x5,  w5
        sxtw            x6,  w6
        add             x1,  x1,  x3, lsl #2    // res += pred_order
        sub             x7,  x6,  x3            // cnt = psize - pred_order

1:
        mov             x8,  #0                 // scalar sum
        cmp             x7,  #8
        b.lt            3f
        movi            v0.2d, #0
        movi            v1.2d, #0
2:
        ldp             q2,  q3,  [x1], #32
        shl             v4.4s, v2.4s, #1
        sshr            v2.4s, v2.4s, #31
        shl             v5.4s, v3.4s, #1
        sshr            v3.4s, v3.4s, #31
        eor             v2.16b, v4.16b, v2.16b
        eor             v3.16b, v5.16b, v3.16b
        uadalp          v0.2d, v2.4s
        uadalp          v1.2d, v3.4s
        sub             x7,  x7,  #8
        cmp             x7,  #8
        b.ge            2b
        add             v0.2d, v0.2d, v1.2d
        addp            d0,  v0.2d
        fmov            x8,  d0

3:
        cmp             x7,  #4
        b.lt            4f
        ldr             q2,  [x1], #16
        shl             v4.4s, v2.4s, #1
        sshr            v2.4s, v2.4s, #31
        eor             v2.16b, v4.16b, v2.16b
        uaddlp          v2.2d, v2.4s
        addp            d2,  v2.2d
        fmov            x9,  d2
        add             x8,  x8,  x9
        sub             x7,  x7,  #4

4:
        cmp             x7,  #0
        b.le            6f
5:
        ldr             w9,  [x1], #4
        asr             w10, w9,  #31
        eor             w9,  w10, w9, lsl #1    // zero-extended 32-bit -> x9
        add             x8,  x8,  x9
        subs            x7,  x7,  #1
        b.gt            5b

6:
        str             x8,  [x0], #8
        mov             x7,  x6                 // next partition count = psize
        subs            x5,  x5,  #1
        b.gt            1b
        ret
endfunc

/*
 * uint64_t ff_flac_rice_count_exact_neon(const int32_t *res, int n, int k)
 */
function ff_flac_rice_count_exact_neon, export=1
        cmp             w1,  #0
        b.le            9f
        sxtw            x1,  w1
        add             w3,  w2,  #1
        uxtw            x3,  w3
        mul             x4,  x1,  x3            // base = n * (1 + k)

        neg             w5,  w2
        dup             v7.4s, w5               // -k for ushl

        cmp             x1,  #8
        b.lt            3f
        movi            v0.2d, #0
        movi            v1.2d, #0
2:
        ldp             q2,  q3,  [x0], #32
        shl             v4.4s, v2.4s, #1
        sshr            v2.4s, v2.4s, #31
        shl             v5.4s, v3.4s, #1
        sshr            v3.4s, v3.4s, #31
        eor             v2.16b, v4.16b, v2.16b
        eor             v3.16b, v5.16b, v3.16b
        ushl            v2.4s, v2.4s, v7.4s
        ushl            v3.4s, v3.4s, v7.4s
        uadalp          v0.2d, v2.4s
        uadalp          v1.2d, v3.4s
        sub             x1,  x1,  #8
        cmp             x1,  #8
        b.ge            2b
        add             v0.2d, v0.2d, v1.2d
        addp            d0,  v0.2d
        fmov            x5,  d0
        add             x4,  x4,  x5

3:
        cmp             x1,  #4
        b.lt            4f
        ldr             q2,  [x0], #16
        shl             v4.4s, v2.4s, #1
        sshr            v2.4s, v2.4s, #31
        eor             v2.16b, v4.16b, v2.16b
        ushl            v2.4s, v2.4s, v7.4s
        uaddlp          v2.2d, v2.4s
        addp            d2,  v2.2d
        fmov            x5,  d2
        add             x4,  x4,  x5
        sub             x1,  x1,  #4

4:
        cbz             x1,  8f
5:
        ldr             w5,  [x0], #4
        asr             w6,  w5,  #31
        eor             w5,  w6,  w5, lsl #1
        lsr             w5,  w5,  w2
        add             x4,  x4,  x5
        subs            x1,  x1,  #1
        b.gt            5b
8:
        mov             x0,  x4
        ret
9:
        mov             x0,  #0
        ret
endfunc

/*
 * void ff_flac_estimate_stereo_sums_neon(const int32_t *left, const int32_t *right,
 *                                        int n, uint64_t sum[4])
 */
function ff_flac_estimate_stereo_sums_neon, export=1
        stp             xzr, xzr, [x3]
        stp             xzr, xzr, [x3, #16]
        sxtw            x2,  w2
        subs            x2,  x2,  #2
        b.le            9f

        movi            v0.2d, #0               // sum[0]
        movi            v1.2d, #0               // sum[1]
        movi            v2.2d, #0               // sum[2]
        movi            v3.2d, #0               // sum[3]

        cmp             x2,  #8
        b.lt            4f
1:
        // Samples i..i+7 (offset +8, +4, +0 from left/right)
        ldr             q4,  [x0, #8]
        ldr             q5,  [x0, #24]
        ldr             q6,  [x0, #4]
        ldr             q7,  [x0, #20]
        ldp             q16, q17, [x0], #32     // L[i..i+7]
        add             v4.4s,  v4.4s,  v16.4s
        add             v5.4s,  v5.4s,  v17.4s
        shl             v6.4s,  v6.4s,  #1
        shl             v7.4s,  v7.4s,  #1
        sub             v4.4s,  v4.4s,  v6.4s   // lt_lo
        sub             v5.4s,  v5.4s,  v7.4s   // lt_hi

        ldr             q18, [x1, #8]
        ldr             q19, [x1, #24]
        ldr             q20, [x1, #4]
        ldr             q21, [x1, #20]
        ldp             q22, q23, [x1], #32     // R[i..i+7]
        add             v18.4s, v18.4s, v22.4s
        add             v19.4s, v19.4s, v23.4s
        shl             v20.4s, v20.4s, #1
        shl             v21.4s, v21.4s, #1
        sub             v18.4s, v18.4s, v20.4s  // rt_lo
        sub             v19.4s, v19.4s, v21.4s  // rt_hi

        add             v24.4s, v4.4s,  v18.4s
        add             v25.4s, v5.4s,  v19.4s
        sshr            v24.4s, v24.4s, #1      // (lt+rt)>>1 lo
        sshr            v25.4s, v25.4s, #1      // (lt+rt)>>1 hi
        sub             v26.4s, v4.4s,  v18.4s  // lt-rt lo
        sub             v27.4s, v5.4s,  v19.4s  // lt-rt hi

        abs             v4.4s,  v4.4s
        abs             v5.4s,  v5.4s
        abs             v18.4s, v18.4s
        abs             v19.4s, v19.4s
        abs             v24.4s, v24.4s
        abs             v25.4s, v25.4s
        abs             v26.4s, v26.4s
        abs             v27.4s, v27.4s

        uadalp          v0.2d,  v4.4s
        uadalp          v0.2d,  v5.4s
        uadalp          v1.2d,  v18.4s
        uadalp          v1.2d,  v19.4s
        uadalp          v2.2d,  v24.4s
        uadalp          v2.2d,  v25.4s
        uadalp          v3.2d,  v26.4s
        uadalp          v3.2d,  v27.4s

        sub             x2,  x2,  #8
        cmp             x2,  #8
        b.ge            1b

        addp            d0,  v0.2d
        addp            d1,  v1.2d
        addp            d2,  v2.2d
        addp            d3,  v3.2d
        stp             d0,  d1,  [x3]
        stp             d2,  d3,  [x3, #16]

4:
        cbz             x2,  9f
        ldp             x4,  x5,  [x3]
        ldp             x6,  x7,  [x3, #16]
5:
        ldr             w8,  [x0, #8]
        ldr             w9,  [x0, #4]
        ldr             w10, [x0], #4
        add             w8,  w8,  w10
        sub             w8,  w8,  w9, lsl #1    // lt

        ldr             w11, [x1, #8]
        ldr             w12, [x1, #4]
        ldr             w13, [x1], #4
        add             w11, w11, w13
        sub             w11, w11, w12, lsl #1   // rt

        add             w14, w8,  w11
        asr             w14, w14, #1            // (lt+rt)>>1
        sub             w15, w8,  w11           // lt-rt

        cmp             w8,  #0
        cneg            w8,  w8,  lt
        cmp             w11, #0
        cneg            w11, w11, lt
        cmp             w14, #0
        cneg            w14, w14, lt
        cmp             w15, #0
        cneg            w15, w15, lt

        add             x4,  x4,  w8,  uxtw
        add             x5,  x5,  w11, uxtw
        add             x6,  x6,  w14, uxtw
        add             x7,  x7,  w15, uxtw
        subs            x2,  x2,  #1
        b.gt            5b

        stp             x4,  x5,  [x3]
        stp             x6,  x7,  [x3, #16]
9:
        ret
endfunc

/*
 * void ff_flac_decorrelate_stereo_neon(int32_t *left, int32_t *right,
 *                                      int n, int ch_mode)
 */
function ff_flac_decorrelate_stereo_neon, export=1
        sxtw            x2,  w2
        cmp             x2,  #0
        b.le            9f
        cmp             w3,  #3
        b.eq            .Lms
        cmp             w3,  #2
        b.eq            .Lrs

        // LEFT_SIDE (1): right[i] = left[i] - right[i]
1:
        cmp             x2,  #8
        b.lt            2f
        ldp             q0,  q1,  [x0], #32
        ldp             q2,  q3,  [x1]
        sub             v2.4s, v0.4s, v2.4s
        sub             v3.4s, v1.4s, v3.4s
        stp             q2,  q3,  [x1], #32
        sub             x2,  x2,  #8
        b               1b
2:
        cbz             x2,  9f
3:
        ldr             w4,  [x0], #4
        ldr             w5,  [x1]
        sub             w5,  w4,  w5
        str             w5,  [x1], #4
        subs            x2,  x2,  #1
        b.gt            3b
        ret

        // RIGHT_SIDE (2): left[i] = left[i] - right[i]
.Lrs:
4:
        cmp             x2,  #8
        b.lt            5f
        ldp             q0,  q1,  [x0]
        ldp             q2,  q3,  [x1], #32
        sub             v0.4s, v0.4s, v2.4s
        sub             v1.4s, v1.4s, v3.4s
        stp             q0,  q1,  [x0], #32
        sub             x2,  x2,  #8
        b               4b
5:
        cbz             x2,  9f
6:
        ldr             w4,  [x0]
        ldr             w5,  [x1], #4
        sub             w4,  w4,  w5
        str             w4,  [x0], #4
        subs            x2,  x2,  #1
        b.gt            6b
        ret

        // MID_SIDE (3): tmp = left; left = (tmp + right) >> 1; right = tmp - right
.Lms:
7:
        cmp             x2,  #8
        b.lt            8f
        ldp             q0,  q1,  [x0]
        ldp             q2,  q3,  [x1]
        add             v4.4s, v0.4s, v2.4s
        add             v5.4s, v1.4s, v3.4s
        sshr            v4.4s, v4.4s, #1
        sshr            v5.4s, v5.4s, #1
        sub             v2.4s, v0.4s, v2.4s
        sub             v3.4s, v1.4s, v3.4s
        stp             q4,  q5,  [x0], #32
        stp             q2,  q3,  [x1], #32
        sub             x2,  x2,  #8
        b               7b
8:
        cbz             x2,  9f
81:
        ldr             w4,  [x0]
        ldr             w5,  [x1]
        add             w6,  w4,  w5
        asr             w6,  w6,  #1
        sub             w5,  w4,  w5
        str             w6,  [x0], #4
        str             w5,  [x1], #4
        subs            x2,  x2,  #1
        b.gt            81b
9:
        ret
endfunc

/*
 * void ff_flac_encode_residual_fixed_neon(int32_t *res, const int32_t *smp,
 *                                         int n, int order)
 */
function ff_flac_encode_residual_fixed_neon, export=1
        sxtw            x2,  w2
        sxtw            x3,  w3
        cmp             x2,  #0
        b.le            9f

        // Warm-up copy
        cmp             x3,  x2
        csel            x4,  x2,  x3,  gt
        mov             x5,  #0
1:
        cmp             x5,  x4
        b.ge            2f
        ldr             w6,  [x1, x5, lsl #2]
        str             w6,  [x0, x5, lsl #2]
        add             x5,  x5,  #1
        b               1b
2:
        subs            x2,  x2,  x3
        b.le            9f
        add             x0,  x0,  x3, lsl #2
        add             x1,  x1,  x3, lsl #2

        cmp             w3,  #1
        b.eq            .Lord1
        cmp             w3,  #2
        b.eq            .Lord2
        cmp             w3,  #3
        b.eq            .Lord3
        cmp             w3,  #4
        b.eq            .Lord4

        // order 0: copy
10:
        cmp             x2,  #8
        b.lt            11f
        ldp             q0,  q1,  [x1], #32
        stp             q0,  q1,  [x0], #32
        sub             x2,  x2,  #8
        b               10b
11:
        cbz             x2,  9f
12:
        ldr             w6,  [x1], #4
        str             w6,  [x0], #4
        subs            x2,  x2,  #1
        b.gt            12b
        ret

        // order 1: smp[i] - smp[i-1]
.Lord1:
        sub             x8,  x1,  #4
20:
        cmp             x2,  #8
        b.lt            21f
        ldp             q0,  q1,  [x1], #32
        ldp             q2,  q3,  [x8], #32
        sub             v0.4s, v0.4s, v2.4s
        sub             v1.4s, v1.4s, v3.4s
        stp             q0,  q1,  [x0], #32
        sub             x2,  x2,  #8
        b               20b
21:
        cbz             x2,  9f
22:
        ldr             w6,  [x1], #4
        ldr             w7,  [x8], #4
        sub             w6,  w6,  w7
        str             w6,  [x0], #4
        subs            x2,  x2,  #1
        b.gt            22b
        ret

        // order 2: smp[i] - 2*smp[i-1] + smp[i-2]
.Lord2:
        sub             x8,  x1,  #4
        sub             x9,  x1,  #8
30:
        cmp             x2,  #8
        b.lt            31f
        ldp             q0,  q1,  [x1], #32
        ldp             q2,  q3,  [x8], #32
        ldp             q4,  q5,  [x9], #32
        add             v0.4s, v0.4s, v4.4s
        add             v1.4s, v1.4s, v5.4s
        shl             v2.4s, v2.4s, #1
        shl             v3.4s, v3.4s, #1
        sub             v0.4s, v0.4s, v2.4s
        sub             v1.4s, v1.4s, v3.4s
        stp             q0,  q1,  [x0], #32
        sub             x2,  x2,  #8
        b               30b
31:
        cbz             x2,  9f
32:
        ldr             w6,  [x1], #4
        ldr             w7,  [x8], #4
        ldr             w10, [x9], #4
        add             w6,  w6,  w10
        sub             w6,  w6,  w7, lsl #1
        str             w6,  [x0], #4
        subs            x2,  x2,  #1
        b.gt            32b
        ret

        // order 3: (smp[i] - smp[i-3]) + 3*(smp[i-2] - smp[i-1])
.Lord3:
        sub             x8,  x1,  #4
        sub             x9,  x1,  #8
        sub             x10, x1,  #12
40:
        cmp             x2,  #8
        b.lt            41f
        ldp             q0,  q1,  [x1], #32
        ldp             q2,  q3,  [x10], #32
        ldp             q4,  q5,  [x9], #32
        ldp             q6,  q7,  [x8], #32
        sub             v0.4s, v0.4s, v2.4s
        sub             v1.4s, v1.4s, v3.4s
        sub             v4.4s, v4.4s, v6.4s
        sub             v5.4s, v5.4s, v7.4s
        shl             v6.4s, v4.4s, #1
        shl             v7.4s, v5.4s, #1
        add             v4.4s, v4.4s, v6.4s
        add             v5.4s, v5.4s, v7.4s
        add             v0.4s, v0.4s, v4.4s
        add             v1.4s, v1.4s, v5.4s
        stp             q0,  q1,  [x0], #32
        sub             x2,  x2,  #8
        b               40b
41:
        cbz             x2,  9f
42:
        ldr             w6,  [x1], #4
        ldr             w7,  [x10], #4
        ldr             w11, [x9], #4
        ldr             w12, [x8], #4
        sub             w6,  w6,  w7
        sub             w11, w11, w12
        add             w11, w11, w11, lsl #1
        add             w6,  w6,  w11
        str             w6,  [x0], #4
        subs            x2,  x2,  #1
        b.gt            42b
        ret

        // order 4: (smp[i] + smp[i-4]) - 4*(smp[i-1] + smp[i-3]) + 6*smp[i-2]
.Lord4:
        sub             x8,  x1,  #4
        sub             x9,  x1,  #8
        sub             x10, x1,  #12
50:
        cmp             x2,  #8
        b.lt            51f
        ldp             q0,  q1,  [x1]
        ldp             q2,  q3,  [x1, #-16]
        ldp             q4,  q5,  [x8], #32
        ldp             q6,  q7,  [x10], #32
        ldp             q16, q17, [x9], #32
        add             v0.4s,  v0.4s,  v2.4s
        add             v1.4s,  v1.4s,  v3.4s
        add             v4.4s,  v4.4s,  v6.4s
        add             v5.4s,  v5.4s,  v7.4s
        shl             v4.4s,  v4.4s,  #2
        shl             v5.4s,  v5.4s,  #2
        sub             v0.4s,  v0.4s,  v4.4s
        sub             v1.4s,  v1.4s,  v5.4s
        shl             v18.4s, v16.4s, #1
        shl             v19.4s, v17.4s, #1
        shl             v16.4s, v16.4s, #2
        shl             v17.4s, v17.4s, #2
        add             v16.4s, v16.4s, v18.4s
        add             v17.4s, v17.4s, v19.4s
        add             v0.4s,  v0.4s,  v16.4s
        add             v1.4s,  v1.4s,  v17.4s
        stp             q0,  q1,  [x0], #32
        add             x1,  x1,  #32
        sub             x2,  x2,  #8
        b               50b
51:
        cbz             x2,  9f
52:
        ldr             w6,  [x1]
        ldr             w7,  [x1, #-16]
        ldr             w11, [x8], #4
        ldr             w12, [x10], #4
        ldr             w13, [x9], #4
        add             w6,  w6,  w7
        add             w11, w11, w12
        sub             w6,  w6,  w11, lsl #2
        add             w14, w13, w13, lsl #1
        add             w6,  w6,  w14, lsl #1
        str             w6,  [x0], #4
        add             x1,  x1,  #4
        subs            x2,  x2,  #1
        b.gt            52b
9:
        ret
endfunc

/*
 * void ff_flac_pack_s32_to_s24le_neon(uint8_t *dst, const int32_t *src, int n)
 * 2-instruction NEON ld4 + st3: 16 samples (64B) -> exact 48B per iter!
 */
function ff_flac_pack_s32_to_s24le_neon, export=1
        sxtw            x2,  w2
        cmp             x2,  #0
        b.le            9f
1:
        cmp             x2,  #16
        b.lt            2f
        ld4             {v0.16b, v1.16b, v2.16b, v3.16b}, [x1], #64
        st3             {v1.16b, v2.16b, v3.16b}, [x0], #48
        sub             x2,  x2,  #16
        b               1b
2:
        cmp             x2,  #8
        b.lt            3f
        ld4             {v0.8b, v1.8b, v2.8b, v3.8b}, [x1], #32
        st3             {v1.8b, v2.8b, v3.8b}, [x0], #24
        sub             x2,  x2,  #8
3:
        cbz             x2,  9f
4:
        ldr             w3,  [x1], #4
        lsr             w3,  w3,  #8
        strh            w3,  [x0], #2
        lsr             w3,  w3,  #16
        strb            w3,  [x0], #1
        subs            x2,  x2,  #1
        b.gt            4b
9:
        ret
endfunc
