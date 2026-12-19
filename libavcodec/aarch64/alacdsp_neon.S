/*
 * AArch64 NEON ALAC DSP optimizations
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

const alac_idx_lo, align=4
        .word 1, 2, 3, 4
endconst

const alac_idx_hi, align=4
        .word 5, 6, 7, 8
endconst

const alac_mask_5, align=4
        .word -1,  0,  0,  0
endconst

const alac_mask_6, align=4
        .word -1, -1,  0,  0
endconst

const alac_mask_7, align=4
        .word -1, -1, -1,  0
endconst

/* void ff_alac_decorrelate_stereo_neon(int32_t *buf[2], int len, int shift, int weight) */
function ff_alac_decorrelate_stereo_neon, export=1
        ldp             x4,  x5,  [x0]          // buf0, buf1
        neg             w2,  w2                 // -shift for right shift via sshl
        dup             v6.4s, w2
        dup             v7.4s, w3               // weight
        cmp             w1,  #8
        b.lt            2f
1:
        ld1             {v0.4s, v1.4s}, [x4]    // a0, a1
        ld1             {v2.4s, v3.4s}, [x5]    // b0, b1
        mul             v4.4s, v2.4s, v7.4s
        mul             v5.4s, v3.4s, v7.4s
        sshl            v4.4s, v4.4s, v6.4s
        sshl            v5.4s, v5.4s, v6.4s
        sub             v0.4s, v0.4s, v4.4s
        sub             v1.4s, v1.4s, v5.4s
        add             v2.4s, v2.4s, v0.4s
        add             v3.4s, v3.4s, v1.4s
        st1             {v0.4s, v1.4s}, [x5], #32
        st1             {v2.4s, v3.4s}, [x4], #32
        subs            w1,  w1,  #8
        cmp             w1,  #8
        b.ge            1b
2:
        cmp             w1,  #0
        b.le            3f
        neg             w2,  w2                 // restore positive shift
20:
        ldr             w6,  [x4]
        ldr             w7,  [x5]
        mul             w8,  w7,  w3
        asr             w8,  w8,  w2
        sub             w6,  w6,  w8
        add             w7,  w7,  w6
        str             w6,  [x5], #4
        str             w7,  [x4], #4
        subs            w1,  w1,  #1
        b.gt            20b
3:
        ret
endfunc

/* void ff_alac_append_extra_bits_mono_neon(int32_t *buf[2], int32_t *ebb[2], int ebits, int ch, int len) */
function ff_alac_append_extra_bits_mono_neon, export=1
        ldr             x0,  [x0]
        ldr             x1,  [x1]
        dup             v4.4s, w2
        cmp             w4,  #8
        b.lt            2f
1:
        ld1             {v0.4s, v1.4s}, [x0]
        ld1             {v2.4s, v3.4s}, [x1], #32
        sshl            v0.4s, v0.4s, v4.4s
        sshl            v1.4s, v1.4s, v4.4s
        orr             v0.16b, v0.16b, v2.16b
        orr             v1.16b, v1.16b, v3.16b
        st1             {v0.4s, v1.4s}, [x0], #32
        subs            w4,  w4,  #8
        cmp             w4,  #8
        b.ge            1b
2:
        cmp             w4,  #0
        b.le            3f
        ldr             w5,  [x0]
        ldr             w6,  [x1], #4
        lsl             w5,  w5,  w2
        orr             w5,  w5,  w6
        str             w5,  [x0], #4
        subs            w4,  w4,  #1
        b.gt            2b
3:
        ret
endfunc

/* void ff_alac_append_extra_bits_stereo_neon(int32_t *buf[2], int32_t *ebb[2], int ebits, int ch, int len) */
function ff_alac_append_extra_bits_stereo_neon, export=1
        ldp             x5,  x6,  [x0]          // buf0, buf1
        ldp             x7,  x8,  [x1]          // ex0, ex1
        dup             v4.4s, w2
        cmp             w4,  #4
        b.lt            2f
1:
        ld1             {v0.4s}, [x5]
        ld1             {v1.4s}, [x6]
        ld1             {v2.4s}, [x7], #16
        ld1             {v3.4s}, [x8], #16
        sshl            v0.4s, v0.4s, v4.4s
        sshl            v1.4s, v1.4s, v4.4s
        orr             v0.16b, v0.16b, v2.16b
        orr             v1.16b, v1.16b, v3.16b
        st1             {v0.4s}, [x5], #16
        st1             {v1.4s}, [x6], #16
        subs            w4,  w4,  #4
        cmp             w4,  #4
        b.ge            1b
2:
        cmp             w4,  #0
        b.le            3f
        ldr             w9,  [x5]
        ldr             w10, [x7], #4
        lsl             w9,  w9,  w2
        orr             w9,  w9,  w10
        str             w9,  [x5], #4
        ldr             w9,  [x6]
        ldr             w10, [x8], #4
        lsl             w9,  w9,  w2
        orr             w9,  w9,  w10
        str             w9,  [x6], #4
        subs            w4,  w4,  #1
        b.gt            2b
3:
        ret
endfunc

/*
 * Branchless NEON ALAC adaptive LPC prediction for order 4
 * void ff_alac_lpc_prediction_4_neon(int32_t *err, uint32_t *out, int nb,
 *                                    int bps, int16_t *coefs, int quant)
 */
function ff_alac_lpc_prediction_4_neon, export=1
        ldr             w6,  [x0]
        str             w6,  [x1]
        cmp             w2,  #1
        b.le            9f

        mov             w7,  #32
        sub             w7,  w7,  w3            // sshift = 32 - bps
        mov             x8,  #1                 // i = 1
1:
        cmp             w8,  w2
        b.ge            9f
        ldr             w9,  [x0, x8, lsl #2]
        add             w6,  w6,  w9
        lsl             w6,  w6,  w7
        asr             w6,  w6,  w7
        str             w6,  [x1, x8, lsl #2]
        add             x8,  x8,  #1
        cmp             w8,  #5
        b.lt            1b

        cmp             w2,  #5
        b.le            9f

        // round = 1LL << (quant - 1)
        sub             w9,  w5,  #1
        mov             x10, #1
        lsl             x10, x10, x9            // round
        neg             w11, w5
        dup             v7.4s, w11              // -quant for sshl right shift
        movrel          x9,  alac_idx_lo
        ld1             {v6.4s}, [x9]           // [1, 2, 3, 4]
        movi            v5.4s, #0               // permanent zero
        ldr             d0,  [x4]               // v0.4h = lpc_coefs[0..3]

        ldr             w12, [x1], #4           // d = out[0], x1 -> &out[1]
        ld1             {v28.4s}, [x1]          // sliding window pred[0..3]
        add             x1,  x1,  #16           // x1 -> &out[5]
        add             x0,  x0,  #20           // &err[5]
        sub             w2,  w2,  #5            // remaining >= 1
2:
        dup             v2.4s, w12              // v_d
        sub             v1.4s, v28.4s, v2.4s    // v_diff = pred[j] - d (zero mem read!)
        sxtl            v2.4s, v0.4h            // v_c32
        mul             v3.4s, v1.4s, v2.4s     // v_prod
        addv            s3,  v3.4s              // horizontal sum (exact 32-bit)
        smov            x13, v3.s[0]            // sign-extend int32 -> int64
        add             x13, x13, x10           // + round
        asr             x13, x13, x5            // >> quant

        ldr             w14, [x0], #4           // error_val
        add             w13, w13, w12           // + d
        add             w13, w13, w14           // + error_val
        lsl             w13, w13, w7
        asr             w13, w13, w7            // sign_extend(val, bps)
        str             w13, [x1], #4           // write-only buffer_out[i] (zero STLF!)

        umov            w12, v28.s[0]           // next d = old pred[0]
        ext             v28.16b, v28.16b, v28.16b, #4
        ins             v28.s[3], w13           // slide [p1, p2, p3, new_y]

        cbz             w14, 3f

        // error_sign = (err > 0) ? +1 : -1
        asr             w15, w14, #31
        orr             w15, w15, #1
        dup             v3.4s, w14              // v_e
        dup             v4.4s, w15              // v_esign

        // signed_mag = (err > 0) ? |diff| : -|diff|
        abs             v2.4s, v1.4s
        mul             v2.4s, v2.4s, v4.4s     // ±|diff|
        sshl            v2.4s, v2.4s, v7.4s     // floor((±|diff|) / 2^q)
        mul             v2.4s, v2.4s, v6.4s     // v_step = [s0, s1, s2, s3]

        // 4-lane exclusive prefix sum: [0, s0, s0+s1, s0+s1+s2]
        ext             v16.16b, v5.16b, v2.16b, #12  // [0, s0, s1, s2]
        ext             v17.16b, v5.16b, v16.16b, #12 // [0, 0, s0, s1]
        add             v16.4s, v16.4s, v17.4s        // [0, s0, s0+s1, s1+s2]
        ext             v17.16b, v5.16b, v16.16b, #8  // [0, 0, 0, s0]
        add             v16.4s, v16.4s, v17.4s        // v_psum

        sub             v16.4s, v3.4s, v16.4s         // e - psum
        mul             v16.4s, v16.4s, v4.4s         // (e - psum) * esign
        cmgt            v16.4s, v16.4s, #0            // active mask

        // sign_j = sign_only(diff) * (-esign)
        cmgt            v17.4s, v1.4s, #0             // -1 if diff > 0 else 0
        cmlt            v18.4s, v1.4s, #0             // -1 if diff < 0 else 0
        sub             v17.4s, v18.4s, v17.4s        // +1 if diff>0, -1 if diff<0, 0 if 0
        neg             v18.4s, v4.4s                 // -esign
        mul             v17.4s, v17.4s, v18.4s        // sign_j
        and             v17.16b, v17.16b, v16.16b     // mask inactive lanes
        xtn             v17.4h, v17.4s
        sub             v0.4h, v0.4h, v17.4h          // lpc_coefs -= sign (16-bit wrap)
3:
        subs            w2,  w2,  #1
        b.gt            2b

        str             d0,  [x4]
9:
        ret
endfunc

/* Branchless NEON ALAC adaptive LPC prediction for orders 5, 6, 7, 8 */
.macro ALAC_LPC_NEON order
function ff_alac_lpc_prediction_\order\()_neon, export=1
        ldr             w6,  [x0]
        str             w6,  [x1]
        cmp             w2,  #1
        b.le            9f

        mov             w7,  #32
        sub             w7,  w7,  w3
        mov             x8,  #1
1:
        cmp             w8,  w2
        b.ge            9f
        ldr             w9,  [x0, x8, lsl #2]
        add             w6,  w6,  w9
        lsl             w6,  w6,  w7
        asr             w6,  w6,  w7
        str             w6,  [x1, x8, lsl #2]
        add             x8,  x8,  #1
        cmp             w8,  #(\order + 1)
        b.lt            1b

        cmp             w2,  #(\order + 1)
        b.le            9f

        sub             w9,  w5,  #1
        mov             x10, #1
        lsl             x10, x10, x9            // round
        neg             w11, w5
        dup             v7.4s, w11              // -quant
        movrel          x9,  alac_idx_lo
        ld1             {v6.4s}, [x9]           // [1, 2, 3, 4]
        movrel          x9,  alac_idx_hi
        ld1             {v20.4s}, [x9]          // [5, 6, 7, 8]
        movi            v5.4s, #0               // permanent zero

        // Load lpc_coefs[0..order-1] into v0.8h (zeroing lanes >= order)
        movi            v0.8h, #0
.if \order == 5
        ldr             d0,  [x4]
        ldrh            w9,  [x4, #8]
        ins             v0.h[4], w9
        movrel          x9,  alac_mask_5
        ld1             {v21.4s}, [x9]
.elseif \order == 6
        ldr             d0,  [x4]
        ldr             w9,  [x4, #8]
        ins             v0.s[2], w9
        movrel          x9,  alac_mask_6
        ld1             {v21.4s}, [x9]
.elseif \order == 7
        ldr             d0,  [x4]
        ldr             w9,  [x4, #8]
        ldrh            w11, [x4, #12]
        ins             v0.s[2], w9
        ins             v0.h[6], w11
        movrel          x9,  alac_mask_7
        ld1             {v21.4s}, [x9]
.else
        ldr             q0,  [x4]
.endif

        // Keep lpc_coefs sign-extended in 32-bit v0.4s / v27.4s (zero per-sample sxtl/xtn!)
        sxtl2           v27.4s, v0.8h
        sxtl            v0.4s,  v0.4h

        ldr             w12, [x1], #4           // d = out[0], x1 -> &out[1]
        ld1             {v28.4s}, [x1]          // sliding window lo = out[1..4]
        movi            v29.4s, #0
.if \order == 5
        ldr             w9,  [x1, #16]
        ins             v29.s[0], w9
.elseif \order == 6
        ldr             d29, [x1, #16]
.elseif \order == 7
        ldr             d29, [x1, #16]
        ldr             w9,  [x1, #24]
        ins             v29.s[2], w9
.else
        ldr             q29, [x1, #16]
.endif
        add             x1,  x1,  #(\order * 4) // x1 -> &out[order + 1]
        add             x0,  x0,  #((\order + 1) * 4)
        sub             w2,  w2,  #(\order + 1)
2:
        dup             v2.4s, w12
        sub             v1.4s,  v28.4s, v2.4s   // diff_lo (zero mem read!)
        sub             v22.4s, v29.4s, v2.4s   // diff_hi
        mul             v3.4s,  v1.4s,  v0.4s   // dot lo (zero sxtl!)
        mla             v3.4s,  v22.4s, v27.4s  // fused accumulate hi!
        addv            s3,  v3.4s
        smov            x13, v3.s[0]
        add             x13, x13, x10
        asr             x13, x13, x5

        ldr             w14, [x0], #4
        add             w13, w13, w12
        add             w13, w13, w14
        lsl             w13, w13, w7
        asr             w13, w13, w7
        str             w13, [x1], #4           // write-only buffer_out[i] (zero STLF!)

        umov            w12, v28.s[0]           // next d = old pred[0]
        ext             v28.16b, v28.16b, v29.16b, #4
        ext             v29.16b, v29.16b, v5.16b,  #4
        ins             v29.s[(\order - 5)], w13

        cbz             w14, 3f

        // Zero-mul branchless adaptation using sign mask v4 (0 if err>0, -1 if err<0)
        asr             w15, w14, #31
        dup             v3.4s, w14              // v_e
        dup             v4.4s, w15              // v_errneg (0 or -1)

        abs             v2.4s,  v1.4s
        abs             v23.4s, v22.4s
        eor             v2.16b,  v2.16b,  v4.16b
        eor             v23.16b, v23.16b, v4.16b
        sub             v2.4s,   v2.4s,   v4.4s   // +/-|diff_lo| (zero mul!)
        sub             v23.4s,  v23.4s,  v4.4s   // +/-|diff_hi|
        sshl            v2.4s,   v2.4s,   v7.4s
        sshl            v23.4s,  v23.4s,  v7.4s
        mul             v2.4s,   v2.4s,   v6.4s   // step_lo
        mul             v23.4s,  v23.4s,  v20.4s  // step_hi

        // 8-lane inclusive prefix sum -> exclusive = inc - step
        ext             v16.16b, v5.16b, v2.16b, #12
        add             v16.4s,  v2.4s,  v16.4s
        ext             v17.16b, v5.16b, v16.16b, #8
        add             v16.4s,  v16.4s, v17.4s   // inc_lo = [s0, s01, s012, s0123]

        ext             v24.16b, v5.16b, v23.16b, #12
        add             v24.4s,  v23.4s, v24.4s
        ext             v25.16b, v5.16b, v24.16b, #8
        add             v24.4s,  v24.4s, v25.4s   // inc_hi_local
        dup             v25.4s,  v16.s[3]         // broadcast s0123
        add             v24.4s,  v24.4s, v25.4s   // inc_hi

        sub             v16.4s,  v16.4s, v2.4s    // psum_lo
        sub             v24.4s,  v24.4s, v23.4s   // psum_hi

        // Active mask: (err > 0) ? (e > psum) : (psum > e) (zero mul!)
        cmgt            v17.4s,  v3.4s,  v16.4s
        cmgt            v18.4s,  v16.4s, v3.4s
        mov             v19.16b, v4.16b
        bsl             v19.16b, v18.16b, v17.16b // mask_lo

        cmgt            v17.4s,  v3.4s,  v24.4s
        cmgt            v18.4s,  v24.4s, v3.4s
        mov             v16.16b, v4.16b
        bsl             v16.16b, v18.16b, v17.16b // mask_hi
.if \order < 8
        and             v16.16b, v16.16b, v21.16b
.endif

        // sign_j = sign_only(diff) * (-esign) without mul!
        cmgt            v17.4s,  v1.4s,  #0
        cmlt            v18.4s,  v1.4s,  #0
        sub             v17.4s,  v17.4s, v18.4s
        eor             v17.16b, v17.16b, v4.16b
        sub             v17.4s,  v17.4s, v4.4s
        and             v17.16b, v17.16b, v19.16b
        sub             v0.4s,   v0.4s,  v17.4s
        shl             v0.4s,   v0.4s,  #16
        sshr            v0.4s,   v0.4s,  #16      // exact 16-bit wrap lo

        cmgt            v25.4s,  v22.4s, #0
        cmlt            v26.4s,  v22.4s, #0
        sub             v25.4s,  v25.4s, v26.4s
        eor             v25.16b, v25.16b, v4.16b
        sub             v25.4s,  v25.4s, v4.4s
        and             v25.16b, v25.16b, v16.16b
        sub             v27.4s,  v27.4s, v25.4s
        shl             v27.4s,  v27.4s, #16
        sshr            v27.4s,  v27.4s, #16      // exact 16-bit wrap hi
3:
        subs            w2,  w2,  #1
        b.gt            2b

        xtn             v0.4h,  v0.4s
        xtn2            v0.8h,  v27.4s
.if \order == 5
        str             d0,  [x4]
        umov            w9,  v0.h[4]
        strh            w9,  [x4, #8]
.elseif \order == 6
        str             d0,  [x4]
        umov            w9,  v0.s[2]
        str             w9,  [x4, #8]
.elseif \order == 7
        str             d0,  [x4]
        umov            w9,  v0.s[2]
        umov            w11, v0.h[6]
        str             w9,  [x4, #8]
        strh            w11, [x4, #12]
.else
        str             q0,  [x4]
.endif
9:
        ret
endfunc
.endm

ALAC_LPC_NEON 5
ALAC_LPC_NEON 6
ALAC_LPC_NEON 7
ALAC_LPC_NEON 8
