/*
 * Clean-room LGPL-2.1+ AArch64 NEON ALAC encoder DSP functions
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
 * Branchless SWAR-prefix-sum all-GPR AArch64 ALAC encoder adaptive LPC (orders 4..8)
 *
 * void ff_alac_enc_lpc_prediction_<order>_neon(const int32_t *samples,
 *                                              int32_t *residual,
 *                                              int nb_samples, int bps,
 *                                              const int32_t *lpc_coefs,
 *                                              int lpc_quant)
 *
 * Architectural breakthrough for Apple Silicon / wide OoO AArch64:
 * - Keeps all LPC coefficients in GPRs (zero SIMD<->GPR penalty).
 * - Computes SWAR 2x32-bit packed prefix sums (P_neg << 32 | P_pos) and packed
 *   signed deltas (+sign_only and -sign_only) entirely off the critical path
 *   while the 2-way parallel madd dot product runs.
 * - Precomputes (cur - d) off the critical path.
 * - Once res_val arrives, selects all signs & prefix sums in 1 cycle and
 *   updates ALL 4..8 coefficients in parallel (zero serial x27 chain!).
 */
.macro ALAC_TAP_PREP k, order, creg, acc, is_mul, pk, pprev
        ldr             w16, [x0, #(\k * 4)]
        sub             w16, w16, w30           // dk = samples[k] - d
.if \is_mul
        mul             \acc, w16, \creg
.else
        madd            \acc, w16, \creg, \acc
.endif
        cmp             w16, #0
        cneg            w17, w16, lt            // |dk|
        csetm           w16, lt
        csinc           w16, w16, wzr, le       // +sign_only(dk) in {-1, 0, +1}
.if \k == 1
        mov             w15, w16
        neg             w16, w16
        mov             w28, w16
.else
        bfi             x15, x16, #((\k - 1) * 8), #8
        neg             w16, w16
        bfi             x28, x16, #((\k - 1) * 8), #8
.endif
.if \k < \order
        lsr             w16, w17, w5            // step_pos = |dk| >> quant
        add             w17, w17, w6            // |dk| + qmask
        lsr             w17, w17, w5            // step_neg = (|dk| + qmask) >> quant
        orr             x16, x16, x17, lsl #32  // SWAR [step_neg | step_pos]
.if \k == 1
        mov             \pk, x16
.elseif \k == 2
        add             \pk, \pprev, x16, lsl #1
.elseif \k == 3
        add             x16, x16, x16, lsl #1
        add             \pk, \pprev, x16
.elseif \k == 4
        add             \pk, \pprev, x16, lsl #2
.elseif \k == 5
        add             x16, x16, x16, lsl #2
        add             \pk, \pprev, x16
.elseif \k == 6
        add             x16, x16, x16, lsl #1
        add             \pk, \pprev, x16, lsl #1
.elseif \k == 7
        lsl             x17, x16, #3
        sub             x16, x17, x16
        add             \pk, \pprev, x16
.endif
.endif
.endm

.macro ALAC_TAP_APPLY k, creg, pk
        lsr             x17, \pk, x30           // low 32b = P_neg if res<0 else P_pos
        sbfx            x16, x15, #((\k - 1) * 8), #8
        cmp             w27, w17
        csel            w16, w16, wzr, ge
        add             \creg, \creg, w16
.endm

.macro ALAC_ENC_LPC_GPR order
function ff_alac_enc_lpc_prediction_\order\()_neon, export=1
        cmp             w2,  #0
        b.le            9f
        ldr             w6,  [x0]
        str             w6,  [x1]
        cmp             w2,  #1
        b.le            9f

        mov             w7,  #32
        sub             w7,  w7,  w3            // sshift = 32 - bps
        mov             x8,  #1
1:
        cmp             w8,  w2
        b.ge            9f
        ldr             w9,  [x0, x8, lsl #2]
        sub             w10, w9,  w6
        lsl             w10, w10, w7
        asr             w10, w10, w7
        str             w10, [x1, x8, lsl #2]
        mov             w6,  w9
        add             x8,  x8,  #1
        cmp             w8,  #(\order + 1)
        b.lt            1b

        cmp             w2,  #(\order + 1)
        b.le            9f

        stp             x19, x20, [sp, #-96]!
        stp             x21, x22, [sp, #16]
        stp             x23, x24, [sp, #32]
        stp             x25, x26, [sp, #48]
        stp             x27, x28, [sp, #64]
        str             x30, [sp, #80]

        // Load reversed coefficients: w19=coefs[order-1] .. c_{order-1}=coefs[0]
.if \order == 4
        ldr             w19, [x4, #12]
        ldr             w20, [x4, #8]
        ldr             w21, [x4, #4]
        ldr             w22, [x4, #0]
.elseif \order == 5
        ldr             w19, [x4, #16]
        ldr             w20, [x4, #12]
        ldr             w21, [x4, #8]
        ldr             w22, [x4, #4]
        ldr             w23, [x4, #0]
.elseif \order == 6
        ldr             w19, [x4, #20]
        ldr             w20, [x4, #16]
        ldr             w21, [x4, #12]
        ldr             w22, [x4, #8]
        ldr             w23, [x4, #4]
        ldr             w24, [x4, #0]
.elseif \order == 7
        ldr             w19, [x4, #24]
        ldr             w20, [x4, #20]
        ldr             w21, [x4, #16]
        ldr             w22, [x4, #12]
        ldr             w23, [x4, #8]
        ldr             w24, [x4, #4]
        ldr             w25, [x4, #0]
.else
        ldr             w19, [x4, #28]
        ldr             w20, [x4, #24]
        ldr             w21, [x4, #20]
        ldr             w22, [x4, #16]
        ldr             w23, [x4, #12]
        ldr             w24, [x4, #8]
        ldr             w25, [x4, #4]
        ldr             w26, [x4, #0]
.endif

        // w3 = round = 1 << (quant - 1), w6 = qmask = (1 << quant) - 1, w7 = sshift
        sub             w8,  w5,  #1
        mov             w3,  #1
        lsl             w3,  w3,  w8
        mov             w6,  #1
        lsl             w6,  w6,  w5
        sub             w6,  w6,  #1

        add             x1,  x1,  #((\order + 1) * 4)
        sub             w2,  w2,  #(\order + 1)

2:
        ldr             w30, [x0]               // d = samples[0]
        mov             w4,  w3                 // acc0 = round

        ALAC_TAP_PREP   1, \order, w19, w4,  0, x8,  xzr
        ALAC_TAP_PREP   2, \order, w20, w27, 1, x9,  x8
        ALAC_TAP_PREP   3, \order, w21, w4,  0, x10, x9
        ALAC_TAP_PREP   4, \order, w22, w27, 0, x11, x10
.if \order >= 5
        ALAC_TAP_PREP   5, \order, w23, w4,  0, x12, x11
.endif
.if \order >= 6
        ALAC_TAP_PREP   6, \order, w24, w27, 0, x13, x12
.endif
.if \order >= 7
        ALAC_TAP_PREP   7, \order, w25, w4,  0, x14, x13
.endif
.if \order >= 8
        ALAC_TAP_PREP   8, \order, w26, w27, 0, x14, x14
.endif

        ldr             w16, [x0, #((\order + 1) * 4)]
        add             x0,  x0,  #4
        sub             w16, w16, w30           // cur - d (off critical path)

        add             w4,  w4,  w27
        asr             w4,  w4,  w5            // sum >> quant
        sub             w4,  w16, w4            // (cur - d) - (sum >> quant)
        lsl             w4,  w4,  w7
        asr             w4,  w4,  w7            // res_val = sign_extend(..., bps)
        str             w4,  [x1], #4

        // Parallel branchless adaptation across ALL taps simultaneously!
        cmp             w4,  #0
        sub             w16, w4,  #1
        mvn             w17, w4
        mov             w30, #32
        csel            w27, w17, w16, lt       // |res| - 1 (-1 iff res == 0)
        csel            x30, x30, xzr, lt       // 32 if res < 0 else 0
        csel            x15, x28, x15, lt       // pre-signed deltas for all taps

        // Tap 1 (always active iff res != 0)
        sbfx            x16, x15, #0, #8
        csel            w16, w16, wzr, ne
        add             w19, w19, w16

        // Taps 2..order (zero inter-tap dependency!)
        ALAC_TAP_APPLY  2, w20, x8
        ALAC_TAP_APPLY  3, w21, x9
        ALAC_TAP_APPLY  4, w22, x10
.if \order >= 5
        ALAC_TAP_APPLY  5, w23, x11
.endif
.if \order >= 6
        ALAC_TAP_APPLY  6, w24, x12
.endif
.if \order >= 7
        ALAC_TAP_APPLY  7, w25, x13
.endif
.if \order >= 8
        ALAC_TAP_APPLY  8, w26, x14
.endif

        subs            w2,  w2,  #1
        b.gt            2b

        ldr             x30, [sp, #80]
        ldp             x27, x28, [sp, #64]
        ldp             x25, x26, [sp, #48]
        ldp             x23, x24, [sp, #32]
        ldp             x21, x22, [sp, #16]
        ldp             x19, x20, [sp], #96
9:
        ret
endfunc
.endm

ALAC_ENC_LPC_GPR 4
ALAC_ENC_LPC_GPR 5
ALAC_ENC_LPC_GPR 6
ALAC_ENC_LPC_GPR 7
ALAC_ENC_LPC_GPR 8

/*
 * void ff_alac_enc_estimate_stereo_sums_neon(const int32_t *left,
 *                                            const int32_t *right,
 *                                            int n, uint64_t sum[4])
 */
function ff_alac_enc_estimate_stereo_sums_neon, export=1
        stp             xzr, xzr, [x3]
        stp             xzr, xzr, [x3, #16]
        sxtw            x2,  w2
        subs            x2,  x2,  #2
        b.le            9f

        movi            v0.2d, #0
        movi            v1.2d, #0
        movi            v2.2d, #0
        movi            v3.2d, #0

        cmp             x2,  #8
        b.lt            4f
1:
        ldr             q4,  [x0, #8]
        ldr             q5,  [x0, #24]
        ldr             q6,  [x0, #4]
        ldr             q7,  [x0, #20]
        ldp             q16, q17, [x0], #32
        add             v4.4s,  v4.4s,  v16.4s
        add             v5.4s,  v5.4s,  v17.4s
        shl             v6.4s,  v6.4s,  #1
        shl             v7.4s,  v7.4s,  #1
        sub             v4.4s,  v4.4s,  v6.4s
        sub             v5.4s,  v5.4s,  v7.4s

        ldr             q18, [x1, #8]
        ldr             q19, [x1, #24]
        ldr             q20, [x1, #4]
        ldr             q21, [x1, #20]
        ldp             q22, q23, [x1], #32
        add             v18.4s, v18.4s, v22.4s
        add             v19.4s, v19.4s, v23.4s
        shl             v20.4s, v20.4s, #1
        shl             v21.4s, v21.4s, #1
        sub             v18.4s, v18.4s, v20.4s
        sub             v19.4s, v19.4s, v21.4s

        add             v24.4s, v4.4s,  v18.4s
        add             v25.4s, v5.4s,  v19.4s
        sshr            v24.4s, v24.4s, #1
        sshr            v25.4s, v25.4s, #1
        sub             v26.4s, v4.4s,  v18.4s
        sub             v27.4s, v5.4s,  v19.4s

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
        sub             w8,  w8,  w9, lsl #1

        ldr             w11, [x1, #8]
        ldr             w12, [x1, #4]
        ldr             w13, [x1], #4
        add             w11, w11, w13
        sub             w11, w11, w12, lsl #1

        add             w14, w8,  w11
        asr             w14, w14, #1
        sub             w15, w8,  w11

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
 * void ff_alac_enc_stereo_decorrelate_neon(int32_t *left, int32_t *right,
 *                                          int n, int mode)
 */
function ff_alac_enc_stereo_decorrelate_neon, export=1
        sxtw            x2,  w2
        cmp             x2,  #0
        b.le            9f
        cmp             w3,  #3
        b.eq            .Lms
        cmp             w3,  #2
        b.eq            .Lrs
        cmp             w3,  #1
        b.ne            9f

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

        // RIGHT_SIDE (2): tmp = right; right = left - right; left = tmp + (right >> 31)
.Lrs:
4:
        cmp             x2,  #8
        b.lt            5f
        ldp             q0,  q1,  [x0]
        ldp             q2,  q3,  [x1]
        sub             v0.4s, v0.4s, v2.4s
        sub             v1.4s, v1.4s, v3.4s
        sshr            v4.4s, v0.4s, #31
        sshr            v5.4s, v1.4s, #31
        add             v2.4s, v2.4s, v4.4s
        add             v3.4s, v3.4s, v5.4s
        stp             q2,  q3,  [x0], #32
        stp             q0,  q1,  [x1], #32
        sub             x2,  x2,  #8
        b               4b
5:
        cbz             x2,  9f
6:
        ldr             w4,  [x0]
        ldr             w5,  [x1]
        sub             w4,  w4,  w5
        str             w4,  [x1], #4
        add             w5,  w5,  w4, asr #31
        str             w5,  [x0], #4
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
 * void ff_alac_enc_extract_s32_extra_bits_neon(int32_t *smp, int32_t *extra,
 *                                              const int32_t *src, int n)
 */
function ff_alac_enc_extract_s32_extra_bits_neon, export=1
        sxtw            x3,  w3
        cmp             x3,  #0
        b.le            9f
        movi            v4.4s, #0xFF
1:
        cmp             x3,  #8
        b.lt            2f
        ldp             q0,  q1,  [x2], #32
        sshr            v2.4s, v0.4s, #8
        sshr            v3.4s, v1.4s, #8
        sshr            v0.4s, v0.4s, #16
        sshr            v1.4s, v1.4s, #16
        and             v2.16b, v2.16b, v4.16b
        and             v3.16b, v3.16b, v4.16b
        stp             q0,  q1,  [x0], #32
        stp             q2,  q3,  [x1], #32
        sub             x3,  x3,  #8
        b               1b
2:
        cbz             x3,  9f
3:
        ldr             w4,  [x2], #4
        asr             w4,  w4,  #8
        and             w5,  w4,  #0xFF
        asr             w4,  w4,  #8
        str             w5,  [x1], #4
        str             w4,  [x0], #4
        subs            x3,  x3,  #1
        b.gt            3b
9:
        ret
endfunc
