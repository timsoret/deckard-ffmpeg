/*
 * Opus encoder AArch64 NEON PVQ search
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

const pvq_idx_0_7, align=4
        .word   0, 1, 2, 3
        .word   4, 5, 6, 7
endconst

const pvq_mask_tbl, align=4
        .word   0xffffffff, 0x00000000, 0x00000000, 0x00000000  // rem == 1
        .word   0xffffffff, 0xffffffff, 0x00000000, 0x00000000  // rem == 2
        .word   0xffffffff, 0xffffffff, 0xffffffff, 0x00000000  // rem == 3
        .word   0xffffffff, 0xffffffff, 0xffffffff, 0xffffffff  // rem == 4
endconst

/* Safe load of 1..4 floats from [ptr] into vreg (upper lanes zeroed).
 * Clobbers vtmp and flags. cnt must be in 1..4. */
.macro LOAD_TAIL_4F vreg, vtmp, ptr, cnt
        cmp             \cnt, #4
        b.eq            104f
        cmp             \cnt, #2
        b.eq            102f
        b.lt            101f
        ldr             d\vreg, [\ptr]
        ldr             s\vtmp, [\ptr, #8]
        ins             v\vreg\().s[2], v\vtmp\().s[0]
        b               109f
101:
        ldr             s\vreg, [\ptr]
        b               109f
102:
        ldr             d\vreg, [\ptr]
        b               109f
104:
        ldr             q\vreg, [\ptr]
109:
.endm

/* Safe store of 1..4 ints/floats from vreg to [ptr]. cnt must be in 1..4. */
.macro STORE_TAIL_4F vreg, ptr, cnt
        cmp             \cnt, #4
        b.eq            204f
        cmp             \cnt, #2
        b.eq            202f
        b.lt            201f
        str             d\vreg, [\ptr]
        mov             w15, v\vreg\().s[2]
        str             w15, [\ptr, #8]
        b               209f
201:
        str             s\vreg, [\ptr]
        b               209f
202:
        str             d\vreg, [\ptr]
        b               209f
204:
        str             q\vreg, [\ptr]
209:
.endm

/*
 * float ff_pvq_search_neon(float *X, int *y, int K, int N)
 *
 * Uses only caller-saved GPRs (x0-x15) and SIMD registers (v0-v7, v16-v31).
 *   - N <= 4: register-resident 1-vector fast path (zero stack/mem in loop)
 *   - 4 < N <= 8: register-resident 2-vector fast path (covers 8/21 CELT bands)
 *   - N > 8: 2x unrolled 8 floats/iter NEON with aligned 16B writeback
 */
function ff_pvq_search_neon, export=1
        cmp             w3, #8
        b.gt            .Lgeneral
        cmp             w3, #4
        b.le            .Ln4

// ============================================================================
// Register-resident 5 <= N <= 8 fast path (2 NEON vectors, zero stack/mem)
// ============================================================================
.Ln8:
        sub             w4, w3, #5                  // (N - 5) in 0..3
        movrel          x5, pvq_mask_tbl
        add             x5, x5, w4, uxtw #4
        ldr             q28, [x5]                   // active lane mask for hi vector

        ldr             q16, [x0]                   // origX[0..3]
        add             x6, x0, #16
        sub             w4, w3, #4                  // hi count in 1..4
        LOAD_TAIL_4F    17, 0, x6, w4               // origX[4..N-1], padded with 0

        fabs            v18.4s, v16.4s              // absX[0..3]
        fabs            v19.4s, v17.4s              // absX[4..7]

        fadd            v0.4s, v18.4s, v19.4s
        faddp           v0.4s, v0.4s, v0.4s
        faddp           s0, v0.2s                   // Sx
        fcmp            s0, #0.0
        b.eq            .Lzero_n8

        scvtf           s1, w2                      // (float)K
        fdiv            s0, s1, s0                  // res = K / Sx
        dup             v0.4s, v0.s[0]

        fmul            v20.4s, v18.4s, v0.4s
        fmul            v21.4s, v19.4s, v0.4s
        fcvtns          v2.4s, v20.4s               // int y0
        fcvtns          v3.4s, v21.4s               // int y1
        add             v4.4s, v2.4s, v3.4s
        addv            s4, v4.4s
        fmov            w5, s4                      // Sy
        scvtf           v20.4s, v2.4s               // float Y0
        scvtf           v21.4s, v3.4s               // float Y1

        fmul            v22.4s, v20.4s, v20.4s
        fmla            v22.4s, v21.4s, v21.4s
        faddp           v22.4s, v22.4s, v22.4s
        faddp           s22, v22.2s                 // Syy

        subs            w2, w2, w5                  // K -= Sy
        b.eq            .Ln8_finish

        fmul            v23.4s, v18.4s, v20.4s
        fmla            v23.4s, v19.4s, v21.4s
        faddp           v23.4s, v23.4s, v23.4s
        faddp           s23, v23.2s                 // Sxy

        fmov            v24.4s, #0.5
        fmov            v25.4s, #1.0
        dup             v22.4s, v22.s[0]
        fmul            v22.4s, v22.4s, v24.4s      // Syy_half
        dup             v23.4s, v23.s[0]            // Sxy
        movrel          x5, pvq_idx_0_7
        ldp             q26, q27, [x5]              // [0..3], [4..7]

        tbnz            w2, #31, .Ln8_sub_loop

.Ln8_add_loop:
        fadd            v22.4s, v22.4s, v24.4s      // Syy_half += 0.5
        fadd            v0.4s,  v22.4s, v20.4s      // Syy_new0
        fadd            v1.4s,  v22.4s, v21.4s      // Syy_new1
        fadd            v2.4s,  v23.4s, v18.4s      // Sxy_new0
        fadd            v3.4s,  v23.4s, v19.4s      // Sxy_new1
        fmul            v2.4s,  v2.4s,  v2.4s
        fmul            v3.4s,  v3.4s,  v3.4s
        fdiv            v2.4s,  v2.4s,  v0.4s       // p0
        fdiv            v3.4s,  v3.4s,  v1.4s       // p1
        and             v3.16b, v3.16b, v28.16b     // mask out lanes >= N

        fmax            v4.4s,  v2.4s,  v3.4s
        fmaxv           s4,     v4.4s
        dup             v4.4s,  v4.s[0]
        fcmeq           v5.4s,  v2.4s,  v4.4s
        fcmeq           v6.4s,  v3.4s,  v4.4s
        orn             v5.16b, v26.16b, v5.16b
        orn             v6.16b, v27.16b, v6.16b
        umin            v5.4s,  v5.4s,  v6.4s
        uminv           s5,     v5.4s
        dup             v5.4s,  v5.s[0]             // min winning idx 0..7

        cmeq            v6.4s,  v5.4s,  v26.4s      // 1-hot lo
        cmeq            v7.4s,  v5.4s,  v27.4s      // 1-hot hi

        and             v0.16b, v6.16b, v18.16b
        and             v1.16b, v7.16b, v19.16b
        orr             v0.16b, v0.16b, v1.16b      // absX[max_idx]
        and             v2.16b, v6.16b, v20.16b
        and             v3.16b, v7.16b, v21.16b
        orr             v2.16b, v2.16b, v3.16b      // Y[max_idx]
        faddp           v0.4s,  v0.4s,  v2.4s
        faddp           v0.4s,  v0.4s,  v0.4s       // [absX[k], Y[k], ...]
        dup             v2.4s,  v0.s[1]
        dup             v0.4s,  v0.s[0]
        fadd            v23.4s, v23.4s, v0.4s
        fadd            v22.4s, v22.4s, v2.4s

        and             v6.16b, v6.16b, v25.16b
        and             v7.16b, v7.16b, v25.16b
        fadd            v20.4s, v20.4s, v6.4s
        fadd            v21.4s, v21.4s, v7.4s

        subs            w2, w2, #1
        b.ne            .Ln8_add_loop
        fadd            s22, s22, s22
        b               .Ln8_finish

.Ln8_sub_loop:
        fadd            v22.4s, v22.4s, v24.4s
        fsub            v0.4s,  v22.4s, v20.4s
        fsub            v1.4s,  v22.4s, v21.4s
        fsub            v2.4s,  v23.4s, v18.4s
        fsub            v3.4s,  v23.4s, v19.4s
        fcmgt           v4.4s,  v20.4s, #0.0        // Y0 > 0
        fcmgt           v5.4s,  v21.4s, #0.0        // Y1 > 0
        and             v2.16b, v2.16b, v4.16b
        and             v3.16b, v3.16b, v5.16b
        fmul            v2.4s,  v2.4s,  v2.4s
        fmul            v3.4s,  v3.4s,  v3.4s
        fdiv            v2.4s,  v2.4s,  v0.4s
        fdiv            v3.4s,  v3.4s,  v1.4s

        fmax            v4.4s,  v2.4s,  v3.4s
        fmaxv           s4,     v4.4s
        dup             v4.4s,  v4.s[0]
        fcmeq           v5.4s,  v2.4s,  v4.4s
        fcmeq           v6.4s,  v3.4s,  v4.4s
        orn             v5.16b, v26.16b, v5.16b
        orn             v6.16b, v27.16b, v6.16b
        umin            v5.4s,  v5.4s,  v6.4s
        uminv           s5,     v5.4s
        dup             v5.4s,  v5.s[0]

        cmeq            v6.4s,  v5.4s,  v26.4s
        cmeq            v7.4s,  v5.4s,  v27.4s

        and             v0.16b, v6.16b, v18.16b
        and             v1.16b, v7.16b, v19.16b
        orr             v0.16b, v0.16b, v1.16b
        and             v2.16b, v6.16b, v20.16b
        and             v3.16b, v7.16b, v21.16b
        orr             v2.16b, v2.16b, v3.16b
        faddp           v0.4s,  v0.4s,  v2.4s
        faddp           v0.4s,  v0.4s,  v0.4s
        dup             v2.4s,  v0.s[1]
        dup             v0.4s,  v0.s[0]
        fsub            v23.4s, v23.4s, v0.4s
        fsub            v22.4s, v22.4s, v2.4s

        and             v6.16b, v6.16b, v25.16b
        and             v7.16b, v7.16b, v25.16b
        fsub            v20.4s, v20.4s, v6.4s
        fsub            v21.4s, v21.4s, v7.4s

        adds            w2, w2, #1
        b.ne            .Ln8_sub_loop
        fadd            s22, s22, s22

.Ln8_finish:
        movi            v0.4s, #0x80, lsl #24       // sign mask 0x80000000
        and             v1.16b, v16.16b, v0.16b
        and             v2.16b, v17.16b, v0.16b
        orr             v20.16b, v20.16b, v1.16b
        orr             v21.16b, v21.16b, v2.16b
        fcvtns          v20.4s, v20.4s
        fcvtns          v21.4s, v21.4s
        str             q20, [x1]
        add             x6, x1, #16
        sub             w4, w3, #4
        STORE_TAIL_4F   21, x6, w4
        fmov            s0, s22
        ret

.Lzero_n8:
        movi            v20.4s, #0
        str             q20, [x1]
        add             x6, x1, #16
        sub             w4, w3, #4
        STORE_TAIL_4F   20, x6, w4
        fmov            s0, #1.0
        ret

// ============================================================================
// Register-resident 1 <= N <= 4 fast path (1 NEON vector, zero stack/mem)
// ============================================================================
.Ln4:
        sub             w4, w3, #1                  // (N - 1) in 0..3
        movrel          x5, pvq_mask_tbl
        add             x5, x5, w4, uxtw #4
        ldr             q28, [x5]

        LOAD_TAIL_4F    16, 0, x0, w3               // origX[0..N-1], padded with 0
        fabs            v18.4s, v16.4s

        faddp           v0.4s, v18.4s, v18.4s
        faddp           s0, v0.2s
        fcmp            s0, #0.0
        b.eq            .Lzero_n4

        scvtf           s1, w2
        fdiv            s0, s1, s0
        dup             v0.4s, v0.s[0]

        fmul            v20.4s, v18.4s, v0.4s
        fcvtns          v2.4s, v20.4s
        addv            s4, v2.4s
        fmov            w5, s4
        scvtf           v20.4s, v2.4s

        fmul            v22.4s, v20.4s, v20.4s
        faddp           v22.4s, v22.4s, v22.4s
        faddp           s22, v22.2s

        subs            w2, w2, w5
        b.eq            .Ln4_finish

        fmul            v23.4s, v18.4s, v20.4s
        faddp           v23.4s, v23.4s, v23.4s
        faddp           s23, v23.2s

        fmov            v24.4s, #0.5
        fmov            v25.4s, #1.0
        dup             v22.4s, v22.s[0]
        fmul            v22.4s, v22.4s, v24.4s
        dup             v23.4s, v23.s[0]
        movrel          x5, pvq_idx_0_7
        ldr             q26, [x5]

        tbnz            w2, #31, .Ln4_sub_loop

.Ln4_add_loop:
        fadd            v22.4s, v22.4s, v24.4s
        fadd            v0.4s,  v22.4s, v20.4s
        fadd            v1.4s,  v23.4s, v18.4s
        fmul            v1.4s,  v1.4s,  v1.4s
        fdiv            v1.4s,  v1.4s,  v0.4s
        and             v1.16b, v1.16b, v28.16b
        fmaxv           s2,     v1.4s
        dup             v2.4s,  v2.s[0]
        fcmeq           v3.4s,  v1.4s,  v2.4s
        orn             v3.16b, v26.16b, v3.16b
        uminv           s3,     v3.4s
        dup             v3.4s,  v3.s[0]
        cmeq            v4.4s,  v3.4s,  v26.4s
        and             v5.16b, v4.16b, v25.16b
        and             v6.16b, v4.16b, v18.16b
        and             v7.16b, v4.16b, v20.16b
        faddp           v6.4s,  v6.4s,  v7.4s
        faddp           v6.4s,  v6.4s,  v6.4s
        dup             v7.4s,  v6.s[1]
        dup             v6.4s,  v6.s[0]
        fadd            v23.4s, v23.4s, v6.4s
        fadd            v22.4s, v22.4s, v7.4s
        fadd            v20.4s, v20.4s, v5.4s
        subs            w2, w2, #1
        b.ne            .Ln4_add_loop
        fadd            s22, s22, s22
        b               .Ln4_finish

.Ln4_sub_loop:
        fadd            v22.4s, v22.4s, v24.4s
        fsub            v0.4s,  v22.4s, v20.4s
        fsub            v1.4s,  v23.4s, v18.4s
        fcmgt           v3.4s,  v20.4s, #0.0
        and             v1.16b, v1.16b, v3.16b
        fmul            v1.4s,  v1.4s,  v1.4s
        fdiv            v1.4s,  v1.4s,  v0.4s
        fmaxv           s2,     v1.4s
        dup             v2.4s,  v2.s[0]
        fcmeq           v3.4s,  v1.4s,  v2.4s
        orn             v3.16b, v26.16b, v3.16b
        uminv           s3,     v3.4s
        dup             v3.4s,  v3.s[0]
        cmeq            v4.4s,  v3.4s,  v26.4s
        and             v5.16b, v4.16b, v25.16b
        and             v6.16b, v4.16b, v18.16b
        and             v7.16b, v4.16b, v20.16b
        faddp           v6.4s,  v6.4s,  v7.4s
        faddp           v6.4s,  v6.4s,  v6.4s
        dup             v7.4s,  v6.s[1]
        dup             v6.4s,  v6.s[0]
        fsub            v23.4s, v23.4s, v6.4s
        fsub            v22.4s, v22.4s, v7.4s
        fsub            v20.4s, v20.4s, v5.4s
        adds            w2, w2, #1
        b.ne            .Ln4_sub_loop
        fadd            s22, s22, s22

.Ln4_finish:
        movi            v0.4s, #0x80, lsl #24
        and             v1.16b, v16.16b, v0.16b
        orr             v20.16b, v20.16b, v1.16b
        fcvtns          v20.4s, v20.4s
        STORE_TAIL_4F   20, x1, w3
        fmov            s0, s22
        ret

.Lzero_n4:
        movi            v20.4s, #0
        STORE_TAIL_4F   20, x1, w3
        fmov            s0, #1.0
        ret

// ============================================================================
// General path: N > 8 (2x unrolled 8 floats/iter)
// Stack: tmpX[256] at [sp], tmpY = x1 (outY, padded to >= 256 ints in CeltPVQ)
// ============================================================================
.Lgeneral:
        sub             sp, sp, #1024

        // Compute tail mask v28 for the last 4-float chunk of aligned length w6
        sub             w4, w3, #1
        and             w4, w4, #3                  // (N-1) & 3 in 0..3
        movrel          x5, pvq_mask_tbl
        add             x5, x5, w4, uxtw #4
        ldr             q28, [x5]                   // active lane mask for final 4f

        add             w6, w3, #3
        and             w6, w6, #~3                 // w6 = N_aligned4 (multiple of 4, >= 12)

        // Step 1: tmpX[i] = |X[i]|, Sx = sum(tmpX[i]), 8f/iter + tail
        movi            v2.4s, #0                   // Sx acc0
        movi            v3.4s, #0                   // Sx acc1
        mov             x7, x0                      // src ptr
        mov             x8, sp                      // tmpX ptr
        mov             w9, w3                      // remaining elements
.Lgen_abs_8:
        cmp             w9, #8
        b.lt            .Lgen_abs_tail
        ldp             q0, q1, [x7], #32
        fabs            v0.4s, v0.4s
        fabs            v1.4s, v1.4s
        stp             q0, q1, [x8], #32
        fadd            v2.4s, v2.4s, v0.4s
        fadd            v3.4s, v3.4s, v1.4s
        sub             w9, w9, #8
        b               .Lgen_abs_8
.Lgen_abs_tail:
        cbz             w9, .Lgen_abs_done
        cmp             w9, #4
        b.le            .Lgen_abs_tail4
        ldr             q0, [x7], #16
        fabs            v0.4s, v0.4s
        str             q0, [x8], #16
        fadd            v2.4s, v2.4s, v0.4s
        sub             w9, w9, #4
.Lgen_abs_tail4:
        LOAD_TAIL_4F    0, 1, x7, w9
        fabs            v0.4s, v0.4s
        str             q0, [x8]                    // upper padding lanes are 0.0
        fadd            v2.4s, v2.4s, v0.4s
.Lgen_abs_done:
        fadd            v2.4s, v2.4s, v3.4s
        faddp           v2.4s, v2.4s, v2.4s
        faddp           s0, v2.2s                   // Sx
        fcmp            s0, #0.0
        b.eq            .Lgen_zero

        // Step 2: Initial guess y[i] = rintf((K/Sx) * tmpX[i]), 8f/iter + optional 4f
        scvtf           s1, w2
        fdiv            s0, s1, s0
        dup             v0.4s, v0.s[0]              // res

        movi            v2.4s, #0                   // Sy0
        movi            v3.4s, #0                   // Sy1
        movi            v4.4s, #0                   // Syy0
        movi            v5.4s, #0                   // Syy1
        movi            v6.4s, #0                   // Sxy0
        movi            v7.4s, #0                   // Sxy1
        mov             x7, sp                      // tmpX ptr
        mov             x8, x1                      // tmpY ptr
        mov             w9, w6                      // N_aligned4 (>= 12)
.Lgen_guess_8:
        cmp             w9, #8
        b.lt            .Lgen_guess_4
        ldp             q16, q17, [x7], #32
        fmul            v18.4s, v16.4s, v0.4s
        fmul            v19.4s, v17.4s, v0.4s
        fcvtns          v20.4s, v18.4s
        fcvtns          v21.4s, v19.4s
        add             v2.4s,  v2.4s,  v20.4s
        add             v3.4s,  v3.4s,  v21.4s
        scvtf           v18.4s, v20.4s
        scvtf           v19.4s, v21.4s
        stp             q18, q19, [x8], #32
        fmla            v6.4s,  v16.4s, v18.4s
        fmla            v7.4s,  v17.4s, v19.4s
        fmla            v4.4s,  v18.4s, v18.4s
        fmla            v5.4s,  v19.4s, v19.4s
        sub             w9, w9, #8
        b               .Lgen_guess_8
.Lgen_guess_4:
        cbz             w9, .Lgen_guess_done
        ldr             q16, [x7]
        fmul            v18.4s, v16.4s, v0.4s
        fcvtns          v20.4s, v18.4s
        add             v2.4s,  v2.4s,  v20.4s
        scvtf           v18.4s, v20.4s
        str             q18, [x8]
        fmla            v6.4s,  v16.4s, v18.4s
        fmla            v4.4s,  v18.4s, v18.4s
.Lgen_guess_done:
        add             v2.4s,  v2.4s,  v3.4s
        addv            s2,     v2.4s
        fmov            w5,     s2                  // Sy
        fadd            v4.4s,  v4.4s,  v5.4s
        faddp           v4.4s,  v4.4s,  v4.4s
        faddp           s22,    v4.2s               // Syy

        subs            w2, w2, w5                  // K -= Sy
        b.eq            .Lgen_finish

        fadd            v6.4s,  v6.4s,  v7.4s
        faddp           v6.4s,  v6.4s,  v6.4s
        faddp           s23,    v6.2s               // Sxy

        fmov            v24.4s, #0.5
        fmov            v25.4s, #1.0
        dup             v22.4s, v22.s[0]
        fmul            v22.4s, v22.4s, v24.4s      // Syy_half
        dup             v23.4s, v23.s[0]            // Sxy
        movrel          x5, pvq_idx_0_7
        ldp             q26, q27, [x5]              // [0..3], [4..7]
        movi            v29.4s, #8                  // step 8
        sub             w10, w6, #4                 // last 4f chunk offset (elements)

        tbnz            w2, #31, .Lgen_sub_loop

// Step 3a: Add pulses loop (K > 0), 8 floats/iter + peeled last 4f (masked)
.Lgen_add_loop:
        fadd            v22.4s, v22.4s, v24.4s      // Syy_half += 0.5
        movi            v2.4s,  #0                  // p_max0
        movi            v3.4s,  #0                  // idx0
        movi            v4.4s,  #0                  // p_max1
        movi            v5.4s,  #0                  // idx1
        mov             v20.16b, v26.16b            // cur_idx0 = [0,1,2,3]
        mov             v21.16b, v27.16b            // cur_idx1 = [4,5,6,7]
        mov             x7, sp                      // tmpX
        mov             x8, x1                      // tmpY
        mov             w9, #0
.Lgen_add_8:
        add             w11, w9, #8
        cmp             w11, w10                    // while (i + 8 <= N_aligned4 - 4)
        b.gt            .Lgen_add_rem
        ldp             q0,  q1,  [x7], #32         // tmpX0, tmpX1
        ldp             q16, q17, [x8], #32         // tmpY0, tmpY1
        fadd            v16.4s, v22.4s, v16.4s      // Syy_new0
        fadd            v17.4s, v22.4s, v17.4s      // Syy_new1
        fadd            v0.4s,  v23.4s, v0.4s       // Sxy_new0
        fadd            v1.4s,  v23.4s, v1.4s       // Sxy_new1
        fmul            v0.4s,  v0.4s,  v0.4s
        fmul            v1.4s,  v1.4s,  v1.4s
        fdiv            v0.4s,  v0.4s,  v16.4s      // p0
        fdiv            v1.4s,  v1.4s,  v17.4s      // p1
        fcmgt           v6.4s,  v0.4s,  v2.4s
        fcmgt           v7.4s,  v1.4s,  v4.4s
        fmax            v2.4s,  v2.4s,  v0.4s
        fmax            v4.4s,  v4.4s,  v1.4s
        bit             v3.16b, v20.16b, v6.16b
        bit             v5.16b, v21.16b, v7.16b
        add             v20.4s, v20.4s, v29.4s
        add             v21.4s, v21.4s, v29.4s
        mov             w9, w11
        b               .Lgen_add_8
.Lgen_add_rem:
        cmp             w9, w10                     // one full 4f chunk before last?
        b.eq            .Lgen_add_last4
        // Full 4f at [x7], then masked last 4f at [x7 + 16] together
        ldp             q0,  q1,  [x7]
        ldp             q16, q17, [x8]
        fadd            v16.4s, v22.4s, v16.4s
        fadd            v17.4s, v22.4s, v17.4s
        fadd            v0.4s,  v23.4s, v0.4s
        fadd            v1.4s,  v23.4s, v1.4s
        fmul            v0.4s,  v0.4s,  v0.4s
        fmul            v1.4s,  v1.4s,  v1.4s
        fdiv            v0.4s,  v0.4s,  v16.4s
        fdiv            v1.4s,  v1.4s,  v17.4s
        and             v1.16b, v1.16b, v28.16b     // mask padding lanes in last 4f
        fcmgt           v6.4s,  v0.4s,  v2.4s
        fcmgt           v7.4s,  v1.4s,  v4.4s
        fmax            v2.4s,  v2.4s,  v0.4s
        fmax            v4.4s,  v4.4s,  v1.4s
        bit             v3.16b, v20.16b, v6.16b
        bit             v5.16b, v21.16b, v7.16b
        b               .Lgen_add_reduce
.Lgen_add_last4:
        ldr             q0,  [x7]
        ldr             q16, [x8]
        fadd            v16.4s, v22.4s, v16.4s
        fadd            v0.4s,  v23.4s, v0.4s
        fmul            v0.4s,  v0.4s,  v0.4s
        fdiv            v0.4s,  v0.4s,  v16.4s
        and             v0.16b, v0.16b, v28.16b
        fcmgt           v6.4s,  v0.4s,  v2.4s
        fmax            v2.4s,  v2.4s,  v0.4s
        bit             v3.16b, v20.16b, v6.16b
.Lgen_add_reduce:
        fcmgt           v6.4s,  v4.4s,  v2.4s
        fmax            v2.4s,  v2.4s,  v4.4s
        bit             v3.16b, v5.16b, v6.16b
        fmaxv           s0,     v2.4s
        dup             v0.4s,  v0.s[0]
        fcmeq           v6.4s,  v2.4s,  v0.4s
        orn             v6.16b, v3.16b, v6.16b
        uminv           s6,     v6.4s
        fmov            w4,     s6                  // winning index 0..N-1

        ldr             s0, [sp, w4, uxtw #2]       // tmpX[max_idx]
        ldr             s1, [x1, w4, uxtw #2]       // tmpY[max_idx]
        dup             v0.4s, v0.s[0]
        dup             v1.4s, v1.s[0]
        fadd            v23.4s, v23.4s, v0.4s       // Sxy += tmpX[max_idx]
        fadd            v22.4s, v22.4s, v1.4s       // Syy_half += tmpY[max_idx]

        // 16B aligned read-modify-write of tmpY to avoid store-forwarding stall
        and             w11, w4, #~3
        and             w12, w4, #3
        add             x8, x1, w11, uxtw #2
        ldr             q0, [x8]
        dup             v1.4s, w12
        cmeq            v1.4s, v1.4s, v26.4s
        and             v1.16b, v1.16b, v25.16b
        fadd            v0.4s, v0.4s, v1.4s
        str             q0, [x8]

        subs            w2, w2, #1
        b.ne            .Lgen_add_loop
        fadd            s22, s22, s22
        b               .Lgen_finish

// Step 3b: Remove pulses loop (K < 0), 8 floats/iter + optional 4f
.Lgen_sub_loop:
        fadd            v22.4s, v22.4s, v24.4s
        movi            v2.4s,  #0
        movi            v3.4s,  #0
        movi            v4.4s,  #0
        movi            v5.4s,  #0
        mov             v20.16b, v26.16b
        mov             v21.16b, v27.16b
        mov             x7, sp
        mov             x8, x1
        mov             w9, w6
.Lgen_sub_8:
        cmp             w9, #8
        b.lt            .Lgen_sub_4
        ldp             q0,  q1,  [x7], #32
        ldp             q16, q17, [x8], #32
        fcmgt           v18.4s, v16.4s, #0.0        // Y0 > 0
        fcmgt           v19.4s, v17.4s, #0.0        // Y1 > 0
        fsub            v16.4s, v22.4s, v16.4s      // Syy_new0
        fsub            v17.4s, v22.4s, v17.4s      // Syy_new1
        fsub            v0.4s,  v23.4s, v0.4s       // Sxy_new0
        fsub            v1.4s,  v23.4s, v1.4s       // Sxy_new1
        and             v0.16b, v0.16b, v18.16b
        and             v1.16b, v1.16b, v19.16b
        fmul            v0.4s,  v0.4s,  v0.4s
        fmul            v1.4s,  v1.4s,  v1.4s
        fdiv            v0.4s,  v0.4s,  v16.4s
        fdiv            v1.4s,  v1.4s,  v17.4s
        fcmgt           v6.4s,  v0.4s,  v2.4s
        fcmgt           v7.4s,  v1.4s,  v4.4s
        fmax            v2.4s,  v2.4s,  v0.4s
        fmax            v4.4s,  v4.4s,  v1.4s
        bit             v3.16b, v20.16b, v6.16b
        bit             v5.16b, v21.16b, v7.16b
        add             v20.4s, v20.4s, v29.4s
        add             v21.4s, v21.4s, v29.4s
        sub             w9, w9, #8
        b               .Lgen_sub_8
.Lgen_sub_4:
        cbz             w9, .Lgen_sub_reduce
        ldr             q0,  [x7]
        ldr             q16, [x8]
        fcmgt           v18.4s, v16.4s, #0.0
        fsub            v16.4s, v22.4s, v16.4s
        fsub            v0.4s,  v23.4s, v0.4s
        and             v0.16b, v0.16b, v18.16b
        fmul            v0.4s,  v0.4s,  v0.4s
        fdiv            v0.4s,  v0.4s,  v16.4s
        fcmgt           v6.4s,  v0.4s,  v2.4s
        fmax            v2.4s,  v2.4s,  v0.4s
        bit             v3.16b, v20.16b, v6.16b
.Lgen_sub_reduce:
        fcmgt           v6.4s,  v4.4s,  v2.4s
        fmax            v2.4s,  v2.4s,  v4.4s
        bit             v3.16b, v5.16b, v6.16b
        fmaxv           s0,     v2.4s
        dup             v0.4s,  v0.s[0]
        fcmeq           v6.4s,  v2.4s,  v0.4s
        orn             v6.16b, v3.16b, v6.16b
        uminv           s6,     v6.4s
        fmov            w4,     s6

        ldr             s0, [sp, w4, uxtw #2]
        ldr             s1, [x1, w4, uxtw #2]
        dup             v0.4s, v0.s[0]
        dup             v1.4s, v1.s[0]
        fsub            v23.4s, v23.4s, v0.4s
        fsub            v22.4s, v22.4s, v1.4s

        and             w11, w4, #~3
        and             w12, w4, #3
        add             x8, x1, w11, uxtw #2
        ldr             q0, [x8]
        dup             v1.4s, w12
        cmeq            v1.4s, v1.4s, v26.4s
        and             v1.16b, v1.16b, v25.16b
        fsub            v0.4s, v0.4s, v1.4s
        str             q0, [x8]

        adds            w2, w2, #1
        b.ne            .Lgen_sub_loop
        fadd            s22, s22, s22

// Step 4: Restore signs and convert float Y -> int32 outY (exact N elements)
.Lgen_finish:
        movi            v2.4s, #0x80, lsl #24
        mov             x7, x0                      // origX
        mov             x8, x1                      // tmpY / outY
        mov             w9, w3
.Lgen_fin_8:
        cmp             w9, #8
        b.lt            .Lgen_fin_tail
        ldp             q0, q1, [x8]
        ldp             q3, q4, [x7], #32
        and             v3.16b, v3.16b, v2.16b
        and             v4.16b, v4.16b, v2.16b
        orr             v0.16b, v0.16b, v3.16b
        orr             v1.16b, v1.16b, v4.16b
        fcvtns          v0.4s, v0.4s
        fcvtns          v1.4s, v1.4s
        stp             q0, q1, [x8], #32
        sub             w9, w9, #8
        b               .Lgen_fin_8
.Lgen_fin_tail:
        cbz             w9, .Lgen_ret
        cmp             w9, #4
        b.le            .Lgen_fin_tail4
        ldr             q0, [x8]
        ldr             q3, [x7], #16
        and             v3.16b, v3.16b, v2.16b
        orr             v0.16b, v0.16b, v3.16b
        fcvtns          v0.4s, v0.4s
        str             q0, [x8], #16
        sub             w9, w9, #4
.Lgen_fin_tail4:
        ldr             q0, [x8]
        LOAD_TAIL_4F    3, 4, x7, w9
        and             v3.16b, v3.16b, v2.16b
        orr             v0.16b, v0.16b, v3.16b
        fcvtns          v0.4s, v0.4s
        STORE_TAIL_4F   0, x8, w9
.Lgen_ret:
        add             sp, sp, #1024
        fmov            s0, s22
        ret

.Lgen_zero:
        movi            v0.4s, #0
        mov             x8, x1
        mov             w9, w3
.Lgen_zero_4:
        cmp             w9, #4
        b.lt            .Lgen_zero_tail
        str             q0, [x8], #16
        sub             w9, w9, #4
        b               .Lgen_zero_4
.Lgen_zero_tail:
        cbz             w9, .Lgen_zero_done
        STORE_TAIL_4F   0, x8, w9
.Lgen_zero_done:
        add             sp, sp, #1024
        fmov            s0, #1.0
        ret
endfunc
