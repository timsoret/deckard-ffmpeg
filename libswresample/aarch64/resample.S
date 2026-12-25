/*
 * Copyright (c) 2017 Matthieu Bouron <matthieu.bouron gmail.com>
 * Copyright (c) 2026 Deckard Player Contributors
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

/* Branchless 0-or-1-step phase advance with slow fallback for >= 2x downsampling. */
.macro phase_advance elem_sz, slow_lbl, cont_lbl
        add             w13, w13, w8                // frac += dst_incr_mod
        add             w12, w12, w7                // index += dst_incr_div
        subs            w17, w13, w9                // frac - src_incr
        csel            w13, w17, w13, ge
        cinc            w12, w12, ge

        subs            w17, w12, w10               // index - phase_count
        csel            w12, w17, w12, ge
        cinc            w11, w11, ge
        add             x17, x1,  #\elem_sz
        csel            x1,  x17, x1,  ge
        cmp             w12, w10
        b.ge            \slow_lbl\()f
\cont_lbl:
.endm

/*
 * void ff_resample_common_float_loop_neon(float *dst, const float *src,
 *                                         const float *filter_bank, int n,
 *                                         int state[3], const int params[6])
 *
 * state  = { sample_index, index, frac }  (read & updated in place)
 * params = { filter_length, filter_alloc_bytes, dst_incr_div,
 *            dst_incr_mod, src_incr, phase_count }
 * src is already advanced by state[0] (sample_index).
 */
function ff_resample_common_float_loop_neon, export=1
        cmp             w3, #0
        b.le            99f
        stp             x19, x20, [sp, #-16]!
        ldp             w9,  w10, [x5, #16]         // src_incr, phase_count
        ldp             w7,  w8,  [x5, #8]          // dst_incr_div, dst_incr_mod
        ldp             w5,  w6,  [x5, #0]          // filter_length, filter_alloc_bytes
        ldp             w11, w12, [x4, #0]          // sample_index, index
        ldr             w13,      [x4, #8]          // frac

        cmp             w5, #16
        b.lt            10f                         // < 16 taps: 1-sample loop
        subs            w3, w3, #2
        b.lt            19f                         // n < 2: 1-sample loop

        /* 2-output-samples-at-a-time loop (8 accumulators v0..v3, v20..v23) */
100:
        mov             x14, x1
        smaddl          x15, w12, w6, x2            // filter0
        phase_advance   4, 181, 182
        mov             x19, x1
        smaddl          x20, w12, w6, x2            // filter1
        phase_advance   4, 183, 184

        subs            w16, w5, #16
        /* First 16 taps for both output samples */
        ldp             q4,  q5,  [x14], #32
        ldp             q6,  q7,  [x15], #32
        fmul            v0.4s,  v4.4s,  v6.4s
        fmul            v1.4s,  v5.4s,  v7.4s
        ldp             q16, q17, [x14], #32
        ldp             q18, q19, [x15], #32
        fmul            v2.4s,  v16.4s, v18.4s
        fmul            v3.4s,  v17.4s, v19.4s
        ldp             q4,  q5,  [x19], #32
        ldp             q6,  q7,  [x20], #32
        fmul            v20.4s, v4.4s,  v6.4s
        fmul            v21.4s, v5.4s,  v7.4s
        ldp             q16, q17, [x19], #32
        ldp             q18, q19, [x20], #32
        fmul            v22.4s, v16.4s, v18.4s
        fmul            v23.4s, v17.4s, v19.4s
        subs            w16, w16, #16
        b.lt            103f
102:
        ldp             q4,  q5,  [x14], #32
        ldp             q6,  q7,  [x15], #32
        fmla            v0.4s,  v4.4s,  v6.4s
        fmla            v1.4s,  v5.4s,  v7.4s
        ldp             q16, q17, [x14], #32
        ldp             q18, q19, [x15], #32
        fmla            v2.4s,  v16.4s, v18.4s
        fmla            v3.4s,  v17.4s, v19.4s
        ldp             q4,  q5,  [x19], #32
        ldp             q6,  q7,  [x20], #32
        fmla            v20.4s, v4.4s,  v6.4s
        fmla            v21.4s, v5.4s,  v7.4s
        ldp             q16, q17, [x19], #32
        ldp             q18, q19, [x20], #32
        fmla            v22.4s, v16.4s, v18.4s
        fmla            v23.4s, v17.4s, v19.4s
        subs            w16, w16, #16
        b.ge            102b
103:
        tbz             w5, #3, 104f
        ldp             q4,  q5,  [x14], #32
        ldp             q6,  q7,  [x15], #32
        fmla            v0.4s,  v4.4s,  v6.4s
        fmla            v1.4s,  v5.4s,  v7.4s
        ldp             q16, q17, [x19], #32
        ldp             q18, q19, [x20], #32
        fmla            v20.4s, v16.4s, v18.4s
        fmla            v21.4s, v17.4s, v19.4s
104:
        tbz             w5, #2, 105f
        ldr             q4,  [x14], #16
        ldr             q6,  [x15], #16
        ldr             q16, [x19], #16
        ldr             q18, [x20], #16
        fmla            v0.4s,  v4.4s,  v6.4s
        fmla            v20.4s, v16.4s, v18.4s
105:
        fadd            v0.4s,  v0.4s,  v1.4s
        fadd            v2.4s,  v2.4s,  v3.4s
        fadd            v20.4s, v20.4s, v21.4s
        fadd            v22.4s, v22.4s, v23.4s
        fadd            v0.4s,  v0.4s,  v2.4s
        fadd            v20.4s, v20.4s, v22.4s
        faddp           v0.4s,  v0.4s,  v20.4s
        faddp           v0.4s,  v0.4s,  v0.4s
        ands            w16, w5, #3
        b.eq            107f
106:
        ldr             s4, [x14], #4
        ldr             s6, [x15], #4
        ld1             {v4.s}[1], [x19], #4
        ld1             {v6.s}[1], [x20], #4
        fmla            v0.2s, v4.2s, v6.2s
        subs            w16, w16, #1
        b.ne            106b
107:
        str             d0, [x0], #8
        subs            w3, w3, #2
        b.ge            100b
19:
        adds            w3, w3, #2
        b.eq            90f

        /* 1-sample loop (odd final sample or filter_length < 16) */
10:
        mov             x14, x1
        smaddl          x15, w12, w6, x2
        subs            w16, w5, #16
        b.lt            5f

        ldp             q4,  q5,  [x14], #32
        ldp             q6,  q7,  [x15], #32
        fmul            v0.4s, v4.4s,  v6.4s
        fmul            v1.4s, v5.4s,  v7.4s
        ldp             q16, q17, [x14], #32
        ldp             q18, q19, [x15], #32
        fmul            v2.4s, v16.4s, v18.4s
        fmul            v3.4s, v17.4s, v19.4s
        subs            w16, w16, #16
        b.lt            3f
2:
        ldp             q4,  q5,  [x14], #32
        ldp             q6,  q7,  [x15], #32
        fmla            v0.4s, v4.4s,  v6.4s
        fmla            v1.4s, v5.4s,  v7.4s
        ldp             q16, q17, [x14], #32
        ldp             q18, q19, [x15], #32
        fmla            v2.4s, v16.4s, v18.4s
        fmla            v3.4s, v17.4s, v19.4s
        subs            w16, w16, #16
        b.ge            2b
3:
        tbz             w5, #3, 4f
        ldp             q4, q5, [x14], #32
        ldp             q6, q7, [x15], #32
        fmla            v0.4s, v4.4s, v6.4s
        fmla            v1.4s, v5.4s, v7.4s
4:
        tbz             w5, #2, 41f
        ldr             q4, [x14], #16
        ldr             q6, [x15], #16
        fmla            v0.4s, v4.4s, v6.4s
41:
        fadd            v0.4s, v0.4s, v1.4s
        fadd            v2.4s, v2.4s, v3.4s
        fadd            v0.4s, v0.4s, v2.4s
        b               6f
5:
        movi            v0.4s, #0
        movi            v1.4s, #0
        tbz             w5, #3, 51f
        ldp             q4, q5, [x14], #32
        ldp             q6, q7, [x15], #32
        fmla            v0.4s, v4.4s, v6.4s
        fmla            v1.4s, v5.4s, v7.4s
51:
        tbz             w5, #2, 52f
        ldr             q4, [x14], #16
        ldr             q6, [x15], #16
        fmla            v0.4s, v4.4s, v6.4s
52:
        fadd            v0.4s, v0.4s, v1.4s
6:
        faddp           v0.4s, v0.4s, v0.4s
        faddp           s0,    v0.2s
        ands            w16, w5, #3
        b.eq            7f
61:
        ldr             s4, [x14], #4
        ldr             s6, [x15], #4
        fmadd           s0, s4, s6, s0
        subs            w16, w16, #1
        b.ne            61b
7:
        str             s0, [x0], #4
        phase_advance   4, 8, 80
        subs            w3, w3, #1
        b.ne            10b
90:
        stp             w11, w12, [x4, #0]
        str             w13,      [x4, #8]
        ldp             x19, x20, [sp], #16
99:
        ret

181:
        sub             w12, w12, w10
        add             w11, w11, #1
        add             x1,  x1,  #4
        cmp             w12, w10
        b.ge            181b
        b               182b
183:
        sub             w12, w12, w10
        add             w11, w11, #1
        add             x1,  x1,  #4
        cmp             w12, w10
        b.ge            183b
        b               184b
8:
        sub             w12, w12, w10
        add             w11, w11, #1
        add             x1,  x1,  #4
        cmp             w12, w10
        b.ge            8b
        b               80b
endfunc

/*
 * void ff_resample_common_s16_loop_neon(int16_t *dst, const int16_t *src,
 *                                       const int16_t *filter_bank, int n,
 *                                       int state[3], const int params[6])
 */
function ff_resample_common_s16_loop_neon, export=1
        cmp             w3, #0
        b.le            99f
        stp             x19, x20, [sp, #-16]!
        ldp             w9,  w10, [x5, #16]         // src_incr, phase_count
        ldp             w7,  w8,  [x5, #8]          // dst_incr_div, dst_incr_mod
        ldp             w5,  w6,  [x5, #0]          // filter_length, filter_alloc_bytes
        ldp             w11, w12, [x4, #0]          // sample_index, index
        ldr             w13,      [x4, #8]          // frac

        cmp             w5, #16
        b.lt            10f
        subs            w3, w3, #2
        b.lt            19f

        /* 2-output-samples-at-a-time loop (8 accumulators, zero addv!) */
100:
        mov             x14, x1
        smaddl          x15, w12, w6, x2            // filter0
        phase_advance   2, 181, 182
        mov             x19, x1
        smaddl          x20, w12, w6, x2            // filter1
        phase_advance   2, 183, 184

        subs            w16, w5, #16
        ldp             q4,  q5,  [x14], #32
        ldp             q6,  q7,  [x15], #32
        smull           v0.4s,  v4.4h,  v6.4h
        smull2          v1.4s,  v4.8h,  v6.8h
        smull           v2.4s,  v5.4h,  v7.4h
        smull2          v3.4s,  v5.8h,  v7.8h
        ldp             q16, q17, [x19], #32
        ldp             q18, q19, [x20], #32
        smull           v20.4s, v16.4h, v18.4h
        smull2          v21.4s, v16.8h, v18.8h
        smull           v22.4s, v17.4h, v19.4h
        smull2          v23.4s, v17.8h, v19.8h
        subs            w16, w16, #16
        b.lt            103f
102:
        ldp             q4,  q5,  [x14], #32
        ldp             q6,  q7,  [x15], #32
        smlal           v0.4s,  v4.4h,  v6.4h
        smlal2          v1.4s,  v4.8h,  v6.8h
        smlal           v2.4s,  v5.4h,  v7.4h
        smlal2          v3.4s,  v5.8h,  v7.8h
        ldp             q16, q17, [x19], #32
        ldp             q18, q19, [x20], #32
        smlal           v20.4s, v16.4h, v18.4h
        smlal2          v21.4s, v16.8h, v18.8h
        smlal           v22.4s, v17.4h, v19.4h
        smlal2          v23.4s, v17.8h, v19.8h
        subs            w16, w16, #16
        b.ge            102b
103:
        tbz             w5, #3, 104f
        ldr             q4,  [x14], #16
        ldr             q6,  [x15], #16
        ldr             q16, [x19], #16
        ldr             q18, [x20], #16
        smlal           v0.4s,  v4.4h,  v6.4h
        smlal2          v1.4s,  v4.8h,  v6.8h
        smlal           v20.4s, v16.4h, v18.4h
        smlal2          v21.4s, v16.8h, v18.8h
104:
        tbz             w5, #2, 105f
        ldr             d4,  [x14], #8
        ldr             d6,  [x15], #8
        ldr             d16, [x19], #8
        ldr             d18, [x20], #8
        smlal           v0.4s,  v4.4h,  v6.4h
        smlal           v20.4s, v16.4h, v18.4h
105:
        add             v0.4s,  v0.4s,  v1.4s
        add             v2.4s,  v2.4s,  v3.4s
        add             v20.4s, v20.4s, v21.4s
        add             v22.4s, v22.4s, v23.4s
        add             v0.4s,  v0.4s,  v2.4s
        add             v20.4s, v20.4s, v22.4s
        addp            v0.4s,  v0.4s,  v20.4s
        addp            v0.4s,  v0.4s,  v0.4s       // [sample0, sample1, ...]
        ands            w16, w5, #3
        b.eq            107f
106:
        ldr             h4, [x14], #2               // lanes 1..3 zeroed
        ldr             h6, [x15], #2
        ld1             {v4.h}[1], [x19], #2
        ld1             {v6.h}[1], [x20], #2
        smlal           v0.4s, v4.4h, v6.4h
        subs            w16, w16, #1
        b.ne            106b
107:
        sqrshrn         v0.4h, v0.4s, #15
        str             s0, [x0], #4
        subs            w3, w3, #2
        b.ge            100b
19:
        adds            w3, w3, #2
        b.eq            90f

        /* 1-sample loop */
10:
        mov             x14, x1
        smaddl          x15, w12, w6, x2
        subs            w16, w5, #16
        b.lt            5f

        ldp             q4, q5, [x14], #32
        ldp             q6, q7, [x15], #32
        smull           v0.4s, v4.4h, v6.4h
        smull2          v1.4s, v4.8h, v6.8h
        smull           v2.4s, v5.4h, v7.4h
        smull2          v3.4s, v5.8h, v7.8h
        subs            w16, w16, #16
        b.lt            3f
2:
        ldp             q4, q5, [x14], #32
        ldp             q6, q7, [x15], #32
        smlal           v0.4s, v4.4h, v6.4h
        smlal2          v1.4s, v4.8h, v6.8h
        smlal           v2.4s, v5.4h, v7.4h
        smlal2          v3.4s, v5.8h, v7.8h
        subs            w16, w16, #16
        b.ge            2b
3:
        tbz             w5, #3, 4f
        ldr             q4, [x14], #16
        ldr             q6, [x15], #16
        smlal           v0.4s, v4.4h, v6.4h
        smlal2          v1.4s, v4.8h, v6.8h
4:
        tbz             w5, #2, 41f
        ldr             d4, [x14], #8
        ldr             d6, [x15], #8
        smlal           v0.4s, v4.4h, v6.4h
41:
        add             v0.4s, v0.4s, v1.4s
        add             v2.4s, v2.4s, v3.4s
        add             v0.4s, v0.4s, v2.4s
        b               6f
5:
        movi            v0.4s, #0
        movi            v1.4s, #0
        tbz             w5, #3, 51f
        ldr             q4, [x14], #16
        ldr             q6, [x15], #16
        smlal           v0.4s, v4.4h, v6.4h
        smlal2          v1.4s, v4.8h, v6.8h
51:
        tbz             w5, #2, 52f
        ldr             d4, [x14], #8
        ldr             d6, [x15], #8
        smlal           v0.4s, v4.4h, v6.4h
52:
        add             v0.4s, v0.4s, v1.4s
6:
        ands            w16, w5, #3
        b.eq            7f
61:
        ldr             h4, [x14], #2
        ldr             h6, [x15], #2
        smlal           v0.4s, v4.4h, v6.4h
        subs            w16, w16, #1
        b.ne            61b
7:
        addv            s0, v0.4s
        sqrshrn         h0, s0, #15
        str             h0, [x0], #2
        phase_advance   2, 8, 80
        subs            w3, w3, #1
        b.ne            10b
90:
        stp             w11, w12, [x4, #0]
        str             w13,      [x4, #8]
        ldp             x19, x20, [sp], #16
99:
        ret

181:
        sub             w12, w12, w10
        add             w11, w11, #1
        add             x1,  x1,  #2
        cmp             w12, w10
        b.ge            181b
        b               182b
183:
        sub             w12, w12, w10
        add             w11, w11, #1
        add             x1,  x1,  #2
        cmp             w12, w10
        b.ge            183b
        b               184b
8:
        sub             w12, w12, w10
        add             w11, w11, #1
        add             x1,  x1,  #2
        cmp             w12, w10
        b.ge            8b
        b               80b
endfunc

/*
 * void ff_resample_linear_float_loop_neon(float *dst, const float *src,
 *                                         const float *filter_bank, int n,
 *                                         int state[3], const int params[6])
 *
 * Loads src once per tap block and accumulates both adjacent filter phases
 * simultaneously (8 FP accumulators v0..v3, v20..v23), then interpolates
 * in double precision matching resample_template.c exactly.
 */
function ff_resample_linear_float_loop_neon, export=1
        cmp             w3, #0
        b.le            99f
        stp             x19, x20, [sp, #-16]!
        ldp             w9,  w10, [x5, #16]         // src_incr, phase_count
        ldp             w7,  w8,  [x5, #8]          // dst_incr_div, dst_incr_mod
        ldp             w5,  w6,  [x5, #0]          // filter_length, filter_alloc_bytes
        ldp             w11, w12, [x4, #0]          // sample_index, index
        ldr             w13,      [x4, #8]          // frac

        fmov            d30, #1.0
        scvtf           d31, w9
        fdiv            d31, d30, d31               // d31 = 1.0 / src_incr

10:
        mov             x14, x1
        smaddl          x15, w12, w6, x2            // filter0
        add             x19, x15, x6                // filter1 = filter0 + filter_alloc_bytes
        subs            w16, w5, #16
        b.lt            5f

        ldp             q4,  q5,  [x14], #32
        ldp             q6,  q7,  [x15], #32
        ldp             q16, q17, [x19], #32
        fmul            v0.4s,  v4.4s, v6.4s
        fmul            v1.4s,  v5.4s, v7.4s
        fmul            v20.4s, v4.4s, v16.4s
        fmul            v21.4s, v5.4s, v17.4s

        ldp             q4,  q5,  [x14], #32
        ldp             q6,  q7,  [x15], #32
        ldp             q16, q17, [x19], #32
        fmul            v2.4s,  v4.4s, v6.4s
        fmul            v3.4s,  v5.4s, v7.4s
        fmul            v22.4s, v4.4s, v16.4s
        fmul            v23.4s, v5.4s, v17.4s

        subs            w16, w16, #16
        b.lt            3f
2:
        ldp             q4,  q5,  [x14], #32
        ldp             q6,  q7,  [x15], #32
        ldp             q16, q17, [x19], #32
        fmla            v0.4s,  v4.4s, v6.4s
        fmla            v1.4s,  v5.4s, v7.4s
        fmla            v20.4s, v4.4s, v16.4s
        fmla            v21.4s, v5.4s, v17.4s

        ldp             q4,  q5,  [x14], #32
        ldp             q6,  q7,  [x15], #32
        ldp             q16, q17, [x19], #32
        fmla            v2.4s,  v4.4s, v6.4s
        fmla            v3.4s,  v5.4s, v7.4s
        fmla            v22.4s, v4.4s, v16.4s
        fmla            v23.4s, v5.4s, v17.4s

        subs            w16, w16, #16
        b.ge            2b
3:
        tbz             w5, #3, 4f
        ldp             q4,  q5,  [x14], #32
        ldp             q6,  q7,  [x15], #32
        ldp             q16, q17, [x19], #32
        fmla            v0.4s,  v4.4s, v6.4s
        fmla            v1.4s,  v5.4s, v7.4s
        fmla            v20.4s, v4.4s, v16.4s
        fmla            v21.4s, v5.4s, v17.4s
4:
        tbz             w5, #2, 41f
        ldr             q4,  [x14], #16
        ldr             q6,  [x15], #16
        ldr             q16, [x19], #16
        fmla            v0.4s,  v4.4s, v6.4s
        fmla            v20.4s, v4.4s, v16.4s
41:
        fadd            v0.4s,  v0.4s,  v1.4s
        fadd            v2.4s,  v2.4s,  v3.4s
        fadd            v20.4s, v20.4s, v21.4s
        fadd            v22.4s, v22.4s, v23.4s
        fadd            v0.4s,  v0.4s,  v2.4s
        fadd            v20.4s, v20.4s, v22.4s
        b               6f
5:
        movi            v0.4s,  #0
        movi            v1.4s,  #0
        movi            v20.4s, #0
        movi            v21.4s, #0
        tbz             w5, #3, 51f
        ldp             q4,  q5,  [x14], #32
        ldp             q6,  q7,  [x15], #32
        ldp             q16, q17, [x19], #32
        fmla            v0.4s,  v4.4s, v6.4s
        fmla            v1.4s,  v5.4s, v7.4s
        fmla            v20.4s, v4.4s, v16.4s
        fmla            v21.4s, v5.4s, v17.4s
51:
        tbz             w5, #2, 52f
        ldr             q4,  [x14], #16
        ldr             q6,  [x15], #16
        ldr             q16, [x19], #16
        fmla            v0.4s,  v4.4s, v6.4s
        fmla            v20.4s, v4.4s, v16.4s
52:
        fadd            v0.4s,  v0.4s,  v1.4s
        fadd            v20.4s, v20.4s, v21.4s
6:
        faddp           v0.4s,  v0.4s,  v20.4s
        faddp           v0.4s,  v0.4s,  v0.4s       // [val, v2, val, v2]
        ands            w16, w5, #3
        b.eq            7f
61:
        ldr             s4, [x14], #4
        ldr             s6, [x15], #4
        ld1             {v6.s}[1], [x19], #4
        dup             v4.2s, v4.s[0]
        fmla            v0.2s, v4.2s, v6.2s
        subs            w16, w16, #1
        b.ne            61b
7:
        dup             s1,  v0.s[1]                // v2
        fsub            s1,  s1,  s0                // (float)(v2 - val)
        fcvt            d1,  s1
        fcvt            d0,  s0
        scvtf           d2,  w13                    // (double)frac
        fmul            d1,  d1,  d31               // (v2 - val) * inv_src_incr
        fmul            d1,  d1,  d2                // * frac
        fadd            d0,  d0,  d1
        fcvt            s0,  d0
        str             s0,  [x0], #4
        phase_advance   4, 8, 80
        subs            w3, w3, #1
        b.ne            10b

        stp             w11, w12, [x4, #0]
        str             w13,      [x4, #8]
        ldp             x19, x20, [sp], #16
99:
        ret
8:
        sub             w12, w12, w10
        add             w11, w11, #1
        add             x1,  x1,  #4
        cmp             w12, w10
        b.ge            8b
        b               80b
endfunc

/*
 * void ff_resample_linear_s16_loop_neon(int16_t *dst, const int16_t *src,
 *                                       const int16_t *filter_bank, int n,
 *                                       int state[3], const int params[6])
 *
 * Bit-exact 16-bit linear-interpolated polyphase resampler:
 * loads src once per 16 taps, accumulates phase0 & phase1 in 32-bit via
 * smull/smlal, then computes exact (sum1 - sum0) * (int64_t)frac / src_incr
 * + 16384 and narrows via sqshrn #15.
 */
function ff_resample_linear_s16_loop_neon, export=1
        cmp             w3, #0
        b.le            99f
        stp             x19, x20, [sp, #-16]!
        ldp             w9,  w10, [x5, #16]         // src_incr, phase_count
        ldp             w7,  w8,  [x5, #8]          // dst_incr_div, dst_incr_mod
        ldp             w5,  w6,  [x5, #0]          // filter_length, filter_alloc_bytes
        ldp             w11, w12, [x4, #0]          // sample_index, index
        ldr             w13,      [x4, #8]          // frac
        sxtw            x20, w9                     // (int64_t)src_incr

10:
        mov             x14, x1
        smaddl          x15, w12, w6, x2            // filter0
        add             x19, x15, x6                // filter1 = filter0 + filter_alloc_bytes
        subs            w16, w5, #16
        b.lt            5f

        ldp             q4,  q5,  [x14], #32
        ldp             q6,  q7,  [x15], #32
        ldp             q16, q17, [x19], #32
        smull           v0.4s,  v4.4h, v6.4h
        smull2          v1.4s,  v4.8h, v6.8h
        smull           v2.4s,  v5.4h, v7.4h
        smull2          v3.4s,  v5.8h, v7.8h
        smull           v20.4s, v4.4h, v16.4h
        smull2          v21.4s, v4.8h, v16.8h
        smull           v22.4s, v5.4h, v17.4h
        smull2          v23.4s, v5.8h, v17.8h

        subs            w16, w16, #16
        b.lt            3f
2:
        ldp             q4,  q5,  [x14], #32
        ldp             q6,  q7,  [x15], #32
        ldp             q16, q17, [x19], #32
        smlal           v0.4s,  v4.4h, v6.4h
        smlal2          v1.4s,  v4.8h, v6.8h
        smlal           v2.4s,  v5.4h, v7.4h
        smlal2          v3.4s,  v5.8h, v7.8h
        smlal           v20.4s, v4.4h, v16.4h
        smlal2          v21.4s, v4.8h, v16.8h
        smlal           v22.4s, v5.4h, v17.4h
        smlal2          v23.4s, v5.8h, v17.8h

        subs            w16, w16, #16
        b.ge            2b
3:
        tbz             w5, #3, 4f
        ldr             q4,  [x14], #16
        ldr             q6,  [x15], #16
        ldr             q16, [x19], #16
        smlal           v0.4s,  v4.4h, v6.4h
        smlal2          v1.4s,  v4.8h, v6.8h
        smlal           v20.4s, v4.4h, v16.4h
        smlal2          v21.4s, v4.8h, v16.8h
4:
        tbz             w5, #2, 41f
        ldr             d4,  [x14], #8
        ldr             d6,  [x15], #8
        ldr             d16, [x19], #8
        smlal           v0.4s,  v4.4h, v6.4h
        smlal           v20.4s, v4.4h, v16.4h
41:
        add             v0.4s,  v0.4s,  v1.4s
        add             v2.4s,  v2.4s,  v3.4s
        add             v20.4s, v20.4s, v21.4s
        add             v22.4s, v22.4s, v23.4s
        add             v0.4s,  v0.4s,  v2.4s
        add             v20.4s, v20.4s, v22.4s
        b               6f
5:
        movi            v0.4s,  #0
        movi            v1.4s,  #0
        movi            v20.4s, #0
        movi            v21.4s, #0
        tbz             w5, #3, 51f
        ldr             q4,  [x14], #16
        ldr             q6,  [x15], #16
        ldr             q16, [x19], #16
        smlal           v0.4s,  v4.4h, v6.4h
        smlal2          v1.4s,  v4.8h, v6.8h
        smlal           v20.4s, v4.4h, v16.4h
        smlal2          v21.4s, v4.8h, v16.8h
51:
        tbz             w5, #2, 52f
        ldr             d4,  [x14], #8
        ldr             d6,  [x15], #8
        ldr             d16, [x19], #8
        smlal           v0.4s,  v4.4h, v6.4h
        smlal           v20.4s, v4.4h, v16.4h
52:
        add             v0.4s,  v0.4s,  v1.4s
        add             v20.4s, v20.4s, v21.4s
6:
        addp            v0.4s,  v0.4s,  v20.4s
        addp            v0.4s,  v0.4s,  v0.4s       // [sum0, sum1, sum0, sum1]
        ands            w16, w5, #3
        b.eq            7f
61:
        ldr             h4, [x14], #2
        ldr             h6, [x15], #2
        ld1             {v6.h}[1], [x19], #2
        dup             v4.4h, v4.h[0]
        smlal           v0.4s, v4.4h, v6.4h
        subs            w16, w16, #1
        b.ne            61b
7:
        umov            w16, v0.s[0]                // sum0
        umov            w17, v0.s[1]                // sum1
        sub             w17, w17, w16               // (int32_t)(v2 - val)
        smull           x17, w17, w13               // * (int64_t)frac
        sdiv            x17, x17, x20               // / (int64_t)src_incr
        add             w16, w16, #16384            // + FOFFSET (1 << 14)
        add             w16, w16, w17
        fmov            s0,  w16
        sqshrn          h0,  s0,  #15
        str             h0,  [x0], #2
        phase_advance   2, 8, 80
        subs            w3, w3, #1
        b.ne            10b

        stp             w11, w12, [x4, #0]
        str             w13,      [x4, #8]
        ldp             x19, x20, [sp], #16
99:
        ret
8:
        sub             w12, w12, w10
        add             w11, w11, #1
        add             x1,  x1,  #2
        cmp             w12, w10
        b.ge            8b
        b               80b
endfunc
