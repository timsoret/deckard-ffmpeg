/*
 * AArch64 NEON LPC functions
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

const welch_odd_seq, align=4
        .double -1.0, -2.0, -3.0, -4.0
endconst

/*
 * void ff_lpc_apply_welch_window_neon(const int32_t *data, ptrdiff_t len,
 *                                     double *w_data)
 * Unified inward-from-ends loop for both even and odd len:
 * u(k) = c - 1.0 - k for k = 0 .. n2 - 1 (exact identity for both parities!),
 * w_data[k] = data[k] * (1 - u^2), w_data[len-1-k] = data[len-1-k] * (1 - u^2),
 * plus w_data[n2] = 0.0 when len is odd.
 */
function ff_lpc_apply_welch_window_neon, export=1
        cmp             x1,  #0
        b.le            9f
        cmp             x1,  #1
        b.eq            .Lwelch_one
        cmp             x1,  #2
        b.eq            .Lwelch_two

        sub             x3,  x1,  #1
        scvtf           d0,  x3                 // len - 1.0
        fmov            d1,  #2.0
        fdiv            d0,  d1,  d0            // c = 2.0 / (len - 1.0)
        fmov            d1,  #1.0
        dup             v1.2d, v1.d[0]          // [1.0, 1.0]
        lsr             x3,  x1,  #1            // n2 = len >> 1

        dup             v0.2d, v0.d[0]
        movrel          x8,  welch_odd_seq
        ldp             q2,  q3,  [x8]          // [-1, -2], [-3, -4]
        fadd            v2.2d, v0.2d, v2.2d     // [c-1, c-2]
        fadd            v3.2d, v0.2d, v3.2d     // [c-3, c-4]
        fmov            d7,  #-4.0
        dup             v7.2d, v7.d[0]          // [-4.0, -4.0]

        mov             x4,  x0                 // p_lo = data
        add             x5,  x0,  x1, lsl #2    // p_hi = data + len
        mov             x6,  x2                 // o_lo = w_data
        add             x7,  x2,  x1, lsl #3    // o_hi = w_data + len

        cmp             x3,  #8
        b.lt            3f
        // 8-pair unrolled loop (16 samples / 128 bytes written per iter)
        fadd            v24.2d, v2.2d, v7.2d    // [c-5, c-6]
        fadd            v25.2d, v3.2d, v7.2d    // [c-7, c-8]
        fmov            d26, #-8.0
        dup             v26.2d, v26.d[0]
1:
        mov             v4.16b,  v1.16b
        mov             v5.16b,  v1.16b
        mov             v27.16b, v1.16b
        mov             v28.16b, v1.16b
        fmls            v4.2d,  v2.2d,  v2.2d
        fmls            v5.2d,  v3.2d,  v3.2d
        fmls            v27.2d, v24.2d, v24.2d
        fmls            v28.2d, v25.2d, v25.2d

        ldp             q16, q29, [x4], #32
        ldp             q30, q19, [x5, #-32]!

        ext             v20.16b, v5.16b,  v5.16b,  #8
        ext             v21.16b, v4.16b,  v4.16b,  #8
        ext             v31.16b, v28.16b, v28.16b, #8
        ext             v6.16b,  v27.16b, v27.16b, #8

        sxtl            v17.2d, v16.2s
        sxtl2           v18.2d, v16.4s
        sxtl            v22.2d, v19.2s
        sxtl2           v23.2d, v19.4s
        scvtf           v17.2d, v17.2d
        scvtf           v18.2d, v18.2d
        scvtf           v22.2d, v22.2d
        scvtf           v23.2d, v23.2d
        fmul            v17.2d, v17.2d, v4.2d
        fmul            v18.2d, v18.2d, v5.2d
        fmul            v22.2d, v22.2d, v20.2d
        fmul            v23.2d, v23.2d, v21.2d
        stp             q17, q18, [x6], #32
        stp             q22, q23, [x7, #-32]!

        sxtl            v17.2d, v29.2s
        sxtl2           v18.2d, v29.4s
        sxtl            v22.2d, v30.2s
        sxtl2           v23.2d, v30.4s
        scvtf           v17.2d, v17.2d
        scvtf           v18.2d, v18.2d
        scvtf           v22.2d, v22.2d
        scvtf           v23.2d, v23.2d
        fmul            v17.2d, v17.2d, v27.2d
        fmul            v18.2d, v18.2d, v28.2d
        fmul            v22.2d, v22.2d, v31.2d
        fmul            v23.2d, v23.2d, v6.2d
        stp             q17, q18, [x6], #32
        stp             q22, q23, [x7, #-32]!

        fadd            v2.2d,  v2.2d,  v26.2d
        fadd            v3.2d,  v3.2d,  v26.2d
        fadd            v24.2d, v24.2d, v26.2d
        fadd            v25.2d, v25.2d, v26.2d
        sub             x3,  x3,  #8
        cmp             x3,  #8
        b.ge            1b

3:
        cmp             x3,  #4
        b.lt            5f
4:
        mov             v4.16b, v1.16b
        mov             v5.16b, v1.16b
        fmls            v4.2d,  v2.2d,  v2.2d
        fmls            v5.2d,  v3.2d,  v3.2d

        ldr             q16, [x4], #16
        ldr             q19, [x5, #-16]!
        ext             v20.16b, v5.16b, v5.16b, #8
        ext             v21.16b, v4.16b, v4.16b, #8

        sxtl            v17.2d, v16.2s
        sxtl2           v18.2d, v16.4s
        sxtl            v22.2d, v19.2s
        sxtl2           v23.2d, v19.4s
        scvtf           v17.2d, v17.2d
        scvtf           v18.2d, v18.2d
        scvtf           v22.2d, v22.2d
        scvtf           v23.2d, v23.2d
        fmul            v17.2d, v17.2d, v4.2d
        fmul            v18.2d, v18.2d, v5.2d
        fmul            v22.2d, v22.2d, v20.2d
        fmul            v23.2d, v23.2d, v21.2d
        stp             q17, q18, [x6], #32
        stp             q22, q23, [x7, #-32]!

        fadd            v2.2d,  v2.2d,  v7.2d
        fadd            v3.2d,  v3.2d,  v7.2d
        sub             x3,  x3,  #4
5:
        cbz             x3,  7f
6:
        fmsub           d4,  d2,  d2,  d1
        ldrsw           x8,  [x4], #4
        ldrsw           x9,  [x5, #-4]!
        scvtf           d16, x8
        scvtf           d17, x9
        fmul            d16, d16, d4
        fmul            d17, d17, d4
        str             d16, [x6], #8
        str             d17, [x7, #-8]!
        fsub            d2,  d2,  d1
        subs            x3,  x3,  #1
        b.gt            6b
7:
        tbz             x1,  #0,  9f
        str             xzr, [x6]               // w_data[n2] = 0.0 for odd len
        ret

.Lwelch_two:
        str             xzr, [x2, #8]
.Lwelch_one:
        str             xzr, [x2]
9:
        ret
endfunc

/*
 * Single-pass sliding-window NEON autocorrelation macro for odd K (7, 9, 13).
 * Computes K consecutive lags starting at src_j = data - j*8:
 *   x0 = data, x1 = len, x3 = autoc_ptr (updated), x5 = src_j (updated)
 */
.macro AUTOCORR_SLIDE_PASS K
        // Init v0..v_{K-1} to [1.0, 0.0]
        fmov            d0,  #1.0
        fmov            d1,  #1.0
        fmov            d2,  #1.0
        fmov            d3,  #1.0
        fmov            d4,  #1.0
        fmov            d5,  #1.0
        fmov            d6,  #1.0
.if \K >= 9
        fmov            d7,  #1.0
        fmov            d8,  #1.0
.endif
.if \K >= 13
        fmov            d9,  #1.0
        fmov            d10, #1.0
        fmov            d11, #1.0
        fmov            d12, #1.0
.endif

        mov             x6,  x0                 // p_x = data
        mov             x7,  x5                 // p_s = src_j
        mov             x8,  x1                 // rem_n = len
        cmp             x8,  #4
        b.lt            .Lslide_tail_\@

        // Preload sliding window of past samples: exact [-(\K-1) .. -1]
.if \K == 13
        ldp             q20, q21, [x7, #-96]    // [-12,-11], [-10,-9]
        ldp             q22, q23, [x7, #-64]    // [-8,-7],   [-6,-5]
        ldp             q24, q25, [x7, #-32]    // [-4,-3],   [-2,-1]
.elseif \K == 9
        ldp             q22, q23, [x7, #-64]    // [-8,-7],   [-6,-5]
        ldp             q24, q25, [x7, #-32]    // [-4,-3],   [-2,-1]
.elseif \K == 7
        ldr             q23,      [x7, #-48]    // [-6,-5]
        ldp             q24, q25, [x7, #-32]    // [-4,-3],   [-2,-1]
.endif

.Lslide_loop_\@:
        ldp             q18, q19, [x6], #32     // x0=[i,i+1], x1=[i+2,i+3]
        ldp             q26, q27, [x7], #32     // s0=[i-j,i-j+1], s1=[i-j+2,i-j+3]

        // --- Half 0: samples i, i+1 ---
        ext             v28.16b, v25.16b, v26.16b, #8 // lag 1
        ext             v29.16b, v24.16b, v25.16b, #8 // lag 3
        ext             v30.16b, v23.16b, v24.16b, #8 // lag 5
        fmla            v0.2d,  v18.2d, v26.2d  // lag 0
        fmla            v1.2d,  v18.2d, v28.2d  // lag 1
        fmla            v2.2d,  v18.2d, v25.2d  // lag 2
        fmla            v3.2d,  v18.2d, v29.2d  // lag 3
        fmla            v4.2d,  v18.2d, v24.2d  // lag 4
        fmla            v5.2d,  v18.2d, v30.2d  // lag 5
        fmla            v6.2d,  v18.2d, v23.2d  // lag 6
.if \K >= 9
        ext             v31.16b, v22.16b, v23.16b, #8 // lag 7
        fmla            v7.2d,  v18.2d, v31.2d  // lag 7
        fmla            v8.2d,  v18.2d, v22.2d  // lag 8
.endif
.if \K >= 13
        ext             v16.16b, v21.16b, v22.16b, #8 // lag 9
        ext             v17.16b, v20.16b, v21.16b, #8 // lag 11
        fmla            v9.2d,  v18.2d, v16.2d  // lag 9
        fmla            v10.2d, v18.2d, v21.2d  // lag 10
        fmla            v11.2d, v18.2d, v17.2d  // lag 11
        fmla            v12.2d, v18.2d, v20.2d  // lag 12
.endif

        // --- Half 1: samples i+2, i+3 ---
        ext             v28.16b, v26.16b, v27.16b, #8 // lag 1
        ext             v29.16b, v25.16b, v26.16b, #8 // lag 3
        ext             v30.16b, v24.16b, v25.16b, #8 // lag 5
        fmla            v0.2d,  v19.2d, v27.2d  // lag 0
        fmla            v1.2d,  v19.2d, v28.2d  // lag 1
        fmla            v2.2d,  v19.2d, v26.2d  // lag 2
        fmla            v3.2d,  v19.2d, v29.2d  // lag 3
        fmla            v4.2d,  v19.2d, v25.2d  // lag 4
        fmla            v5.2d,  v19.2d, v30.2d  // lag 5
        fmla            v6.2d,  v19.2d, v24.2d  // lag 6
.if \K >= 9
        ext             v31.16b, v23.16b, v24.16b, #8 // lag 7
        fmla            v7.2d,  v19.2d, v31.2d  // lag 7
        fmla            v8.2d,  v19.2d, v23.2d  // lag 8
.endif
.if \K >= 13
        ext             v16.16b, v22.16b, v23.16b, #8 // lag 9
        ext             v17.16b, v21.16b, v22.16b, #8 // lag 11
        fmla            v9.2d,  v19.2d, v16.2d  // lag 9
        fmla            v10.2d, v19.2d, v22.2d  // lag 10
        fmla            v11.2d, v19.2d, v17.2d  // lag 11
        fmla            v12.2d, v19.2d, v21.2d  // lag 12
.endif

        // Advance sliding window by 4 doubles (zero-cost register renames on Apple Silicon)
.if \K == 13
        mov             v20.16b, v22.16b
        mov             v21.16b, v23.16b
.endif
.if \K >= 9
        mov             v22.16b, v24.16b
.endif
        mov             v23.16b, v25.16b
        mov             v24.16b, v26.16b
        mov             v25.16b, v27.16b

        sub             x8,  x8,  #4
        cmp             x8,  #4
        b.ge            .Lslide_loop_\@

        // Horizontal reduction of 2-lane accumulators
        faddp           d0,  v0.2d
        faddp           d1,  v1.2d
        faddp           d2,  v2.2d
        faddp           d3,  v3.2d
        faddp           d4,  v4.2d
        faddp           d5,  v5.2d
        faddp           d6,  v6.2d
.if \K >= 9
        faddp           d7,  v7.2d
        faddp           d8,  v8.2d
.endif
.if \K >= 13
        faddp           d9,  v9.2d
        faddp           d10, v10.2d
        faddp           d11, v11.2d
        faddp           d12, v12.2d
.endif

.Lslide_tail_\@:
        // Exact scalar tail for rem_n = len & 3 (never reads data[len]!)
        cmp             x8,  #0
        b.le            .Lslide_store_\@
.Lslide_tloop_\@:
        ldr             d18, [x6], #8
        ldr             d19, [x7]
        fmadd           d0,  d18, d19, d0
        ldr             d19, [x7, #-8]
        fmadd           d1,  d18, d19, d1
        ldr             d19, [x7, #-16]
        fmadd           d2,  d18, d19, d2
        ldr             d19, [x7, #-24]
        fmadd           d3,  d18, d19, d3
        ldr             d19, [x7, #-32]
        fmadd           d4,  d18, d19, d4
        ldr             d19, [x7, #-40]
        fmadd           d5,  d18, d19, d5
        ldr             d19, [x7, #-48]
        fmadd           d6,  d18, d19, d6
.if \K >= 9
        ldr             d19, [x7, #-56]
        fmadd           d7,  d18, d19, d7
        ldr             d19, [x7, #-64]
        fmadd           d8,  d18, d19, d8
.endif
.if \K >= 13
        ldr             d19, [x7, #-72]
        fmadd           d9,  d18, d19, d9
        ldr             d19, [x7, #-80]
        fmadd           d10, d18, d19, d10
        ldr             d19, [x7, #-88]
        fmadd           d11, d18, d19, d11
        ldr             d19, [x7, #-96]
        fmadd           d12, d18, d19, d12
.endif
        add             x7,  x7,  #8
        subs            x8,  x8,  #1
        b.gt            .Lslide_tloop_\@

.Lslide_store_\@:
        stp             d0,  d1,  [x3], #16
        stp             d2,  d3,  [x3], #16
        stp             d4,  d5,  [x3], #16
.if \K == 7
        str             d6,       [x3], #8
.elseif \K == 9
        stp             d6,  d7,  [x3], #16
        str             d8,       [x3], #8
.elseif \K == 13
        stp             d6,  d7,  [x3], #16
        stp             d8,  d9,  [x3], #16
        stp             d10, d11, [x3], #16
        str             d12,      [x3], #8
.endif
        sub             x5,  x5,  #(\K * 8)
.endm

/*
 * void ff_lpc_compute_autocorr_neon(const double *data, ptrdiff_t len,
 *                                   int lag, double *autoc)
 */
function ff_lpc_compute_autocorr_neon, export=1
        stp             d8,  d9,  [sp, #-64]!
        stp             d10, d11, [sp, #16]
        stp             d12, d13, [sp, #32]
        stp             d14, d15, [sp, #48]

        add             w4,  w2,  #1            // rem_out = lag + 1
        mov             x5,  x0                 // src_j = data

.Lloop13:
        cmp             w4,  #13
        b.lt            .Lcheck9
        AUTOCORR_SLIDE_PASS 13
        sub             w4,  w4,  #13
        b               .Lloop13

.Lcheck9:
        cmp             w4,  #9
        b.lt            .Lcheck7
        AUTOCORR_SLIDE_PASS 9
        sub             w4,  w4,  #9

.Lcheck7:
        cmp             w4,  #7
        b.lt            .Lcheck4
        AUTOCORR_SLIDE_PASS 7
        sub             w4,  w4,  #7

.Lcheck4:
        cmp             w4,  #4
        b.lt            .Lcheck2
        // 4-lag pass (2x unrolled, never reads before src_j[-3])
        fmov            d0,  #1.0
        fmov            d1,  #1.0
        fmov            d2,  #1.0
        fmov            d3,  #1.0
        mov             x6,  x0
        mov             x7,  x5
        mov             x8,  x1
        cmp             x8,  #4
        b.lt            42f
41:
        ldp             q18, q19, [x6], #32
        ldp             q26, q27, [x7]
        ldr             q20, [x7, #-8]
        ldr             q21, [x7, #-16]
        ldr             q22, [x7, #-24]
        fmla            v0.2d, v18.2d, v26.2d
        fmla            v1.2d, v18.2d, v20.2d
        fmla            v2.2d, v18.2d, v21.2d
        fmla            v3.2d, v18.2d, v22.2d
        ldr             q20, [x7, #8]
        ldr             q22, [x7, #-8]
        fmla            v0.2d, v19.2d, v27.2d
        fmla            v1.2d, v19.2d, v20.2d
        fmla            v2.2d, v19.2d, v26.2d
        fmla            v3.2d, v19.2d, v22.2d
        add             x7,  x7,  #32
        sub             x8,  x8,  #4
        cmp             x8,  #4
        b.ge            41b
        faddp           d0,  v0.2d
        faddp           d1,  v1.2d
        faddp           d2,  v2.2d
        faddp           d3,  v3.2d
42:
        cmp             x8,  #0
        b.le            44f
43:
        ldr             d18, [x6], #8
        ldr             d19, [x7]
        fmadd           d0,  d18, d19, d0
        ldr             d19, [x7, #-8]
        fmadd           d1,  d18, d19, d1
        ldr             d19, [x7, #-16]
        fmadd           d2,  d18, d19, d2
        ldr             d19, [x7, #-24]
        fmadd           d3,  d18, d19, d3
        add             x7,  x7,  #8
        subs            x8,  x8,  #1
        b.gt            43b
44:
        stp             d0,  d1,  [x3], #16
        stp             d2,  d3,  [x3], #16
        sub             x5,  x5,  #32
        sub             w4,  w4,  #4

.Lcheck2:
        cmp             w4,  #2
        b.lt            .Lcheck1
        fmov            d0,  #1.0
        fmov            d1,  #1.0
        mov             x6,  x0
        mov             x7,  x5
        mov             x8,  x1
        cmp             x8,  #4
        b.lt            52f
51:
        ldp             q18, q19, [x6], #32
        ldp             q26, q27, [x7]
        ldr             q20, [x7, #-8]
        ldr             q21, [x7, #8]
        fmla            v0.2d, v18.2d, v26.2d
        fmla            v1.2d, v18.2d, v20.2d
        fmla            v0.2d, v19.2d, v27.2d
        fmla            v1.2d, v19.2d, v21.2d
        add             x7,  x7,  #32
        sub             x8,  x8,  #4
        cmp             x8,  #4
        b.ge            51b
        faddp           d0,  v0.2d
        faddp           d1,  v1.2d
52:
        cmp             x8,  #0
        b.le            54f
53:
        ldr             d18, [x6], #8
        ldr             d19, [x7]
        fmadd           d0,  d18, d19, d0
        ldr             d19, [x7, #-8]
        fmadd           d1,  d18, d19, d1
        add             x7,  x7,  #8
        subs            x8,  x8,  #1
        b.gt            53b
54:
        stp             d0,  d1,  [x3], #16
        sub             x5,  x5,  #16
        sub             w4,  w4,  #2

.Lcheck1:
        cmp             w4,  #1
        b.lt            .Ldone
        fmov            d0,  #1.0
        mov             x6,  x0
        mov             x7,  x5
        mov             x8,  x1
        cmp             x8,  #4
        b.lt            62f
61:
        ldp             q18, q19, [x6], #32
        ldp             q26, q27, [x7], #32
        fmla            v0.2d, v18.2d, v26.2d
        fmla            v0.2d, v19.2d, v27.2d
        sub             x8,  x8,  #4
        cmp             x8,  #4
        b.ge            61b
        faddp           d0,  v0.2d
62:
        cmp             x8,  #0
        b.le            64f
63:
        ldr             d18, [x6], #8
        ldr             d19, [x7], #8
        fmadd           d0,  d18, d19, d0
        subs            x8,  x8,  #1
        b.gt            63b
64:
        str             d0,  [x3], #8

.Ldone:
        ldp             d14, d15, [sp, #48]
        ldp             d12, d13, [sp, #32]
        ldp             d10, d11, [sp, #16]
        ldp             d8,  d9,  [sp], #64
        ret
endfunc
