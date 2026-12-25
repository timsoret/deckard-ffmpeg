/*
 * AArch64 NEON MLP / TrueHD DSP optimizations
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

const mlp_lane_idx, align=4
        .word   0, 1, 2, 3, 4, 5, 6, 7, 8
endconst

const mlp_pack_consts, align=4
        // +0: expand indices for out_ch 0..3
        .byte   0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3
        // +16: expand indices for out_ch 4..7
        .byte   4, 4, 4, 4, 5, 5, 5, 5, 6, 6, 6, 6, 7, 7, 7, 7
        // +32: intra-lane byte offsets
        .byte   0, 1, 2, 3, 0, 1, 2, 3, 0, 1, 2, 3, 0, 1, 2, 3
endconst

//-----------------------------------------------------------------------------
// Helper macros for ff_mlp_filter_channels_neon
//-----------------------------------------------------------------------------

.macro UNPACK_COEFF vlo, vhi, off_e, off_o
        ldp     q\vlo, q\vhi, [x2, #\off_e]
        ldp     q0,    q1,    [x2, #\off_o]
        trn1    v\vlo\().4s, v\vlo\().4s, v0.4s
        trn1    v\vhi\().4s, v\vhi\().4s, v1.4s
.endm

.macro NARROW_ACC
#if !HAVE_BIGENDIAN
        uzp1    v0.4s, v0.4s, v1.4s
        uzp1    v2.4s, v2.4s, v3.4s
#else
        xtn     v0.2s, v0.2d
        xtn2    v0.4s, v1.2d
        xtn     v2.2s, v2.2d
        xtn2    v2.4s, v3.2d
#endif
.endm

.macro FILTER_CH8_FIR_TAP_FIRST off, vlo, vhi
        ldp     q6, q7, [x0, #\off]
        smull   v0.2d,  v6.2s,  v\vlo\().2s
        smull2  v1.2d,  v6.4s,  v\vlo\().4s
        smull   v2.2d,  v7.2s,  v\vhi\().2s
        smull2  v3.2d,  v7.4s,  v\vhi\().4s
.endm

.macro FILTER_CH8_FIR_TAP off, vlo, vhi
        ldp     q6, q7, [x0, #\off]
        smlal   v0.2d,  v6.2s,  v\vlo\().2s
        smlal2  v1.2d,  v6.4s,  v\vlo\().4s
        smlal   v2.2d,  v7.2s,  v\vhi\().2s
        smlal2  v3.2d,  v7.4s,  v\vhi\().4s
.endm

.macro FILTER_CH8_IIR_TAP off, vlo, vhi
        ldp     q6, q7, [x1, #\off]
        smlal   v0.2d,  v6.2s,  v\vlo\().2s
        smlal2  v1.2d,  v6.4s,  v\vlo\().4s
        smlal   v2.2d,  v7.2s,  v\vhi\().2s
        smlal2  v3.2d,  v7.4s,  v\vhi\().4s
.endm

.macro FILTER_CH8_FIR_TAIL label, nomask=0
        ldp     q6, q7, [x6]
        smlal   v0.2d,  v4.2s,  v14.2s
        smlal2  v1.2d,  v4.4s,  v14.4s
        smlal   v2.2d,  v5.2s,  v15.2s
        smlal2  v3.2d,  v5.4s,  v15.4s
        sshl    v0.2d,  v0.2d,  v10.2d
        sshl    v1.2d,  v1.2d,  v11.2d
        sshl    v2.2d,  v2.2d,  v12.2d
        sshl    v3.2d,  v3.2d,  v13.2d
        NARROW_ACC
        add     v4.4s,  v0.4s,  v6.4s
        add     v5.4s,  v2.4s,  v7.4s
    .if \nomask
        stp     q4, q5, [x0, #-32]!
        stp     q6, q7, [x1, #-32]!
    .else
        and     v4.16b, v4.16b, v8.16b
        and     v5.16b, v5.16b, v9.16b
        sub     v0.4s,  v4.4s,  v0.4s
        sub     v2.4s,  v5.4s,  v2.4s
        stp     q4, q5, [x0, #-32]!
        stp     q0, q2, [x1, #-32]!
    .endif
        stp     q4, q5, [x6], #32
        subs    w5, w5, #1
        b.gt    \label
        b       .Lfc_epilogue
.endm

.macro FILTER_CH8_IIR_TAIL label, exit_label, nomask=0
    .if \nomask
        // When mask == -1, iir[0] == previous residual -> completely off critical path!
        smlal   v0.2d,  v30.2s, v22.2s
        smlal2  v1.2d,  v30.4s, v22.4s
        smlal   v2.2d,  v31.2s, v23.2s
        smlal2  v3.2d,  v31.4s, v23.4s
        ldp     q30, q31, [x6]              // residual becomes next cur_iir
        smlal   v0.2d,  v4.2s,  v14.2s
        smlal2  v1.2d,  v4.4s,  v14.4s
        smlal   v2.2d,  v5.2s,  v15.2s
        smlal2  v3.2d,  v5.4s,  v15.4s
        sshl    v0.2d,  v0.2d,  v10.2d
        sshl    v1.2d,  v1.2d,  v11.2d
        sshl    v2.2d,  v2.2d,  v12.2d
        sshl    v3.2d,  v3.2d,  v13.2d
        NARROW_ACC
        add     v4.4s,  v0.4s,  v30.4s
        add     v5.4s,  v2.4s,  v31.4s
        stp     q4,  q5,  [x0, #-32]!
        stp     q30, q31, [x1, #-32]!
        stp     q4,  q5,  [x6], #32
    .else
        ldp     q6, q7, [x6]
        smlal   v0.2d,  v4.2s,  v14.2s
        smlal2  v1.2d,  v4.4s,  v14.4s
        smlal   v2.2d,  v5.2s,  v15.2s
        smlal2  v3.2d,  v5.4s,  v15.4s
        smlal   v0.2d,  v30.2s, v22.2s
        smlal2  v1.2d,  v30.4s, v22.4s
        smlal   v2.2d,  v31.2s, v23.2s
        smlal2  v3.2d,  v31.4s, v23.4s
        sshl    v0.2d,  v0.2d,  v10.2d
        sshl    v1.2d,  v1.2d,  v11.2d
        sshl    v2.2d,  v2.2d,  v12.2d
        sshl    v3.2d,  v3.2d,  v13.2d
        NARROW_ACC
        add     v4.4s,  v0.4s,  v6.4s
        add     v5.4s,  v2.4s,  v7.4s
        and     v4.16b, v4.16b, v8.16b
        and     v5.16b, v5.16b, v9.16b
        sub     v30.4s, v4.4s,  v0.4s
        sub     v31.4s, v5.4s,  v2.4s
        stp     q4,  q5,  [x0, #-32]!
        stp     q30, q31, [x1, #-32]!
        stp     q4,  q5,  [x6], #32
    .endif
        subs    w5, w5, #1
        b.gt    \label
        b       \exit_label
.endm

.macro FILTER_CH8_IIR4_LOOP prefix, ni, nomask
        .balign 16
\prefix\()_f4_i\ni:
        FILTER_CH8_FIR_TAP_FIRST  32, 16, 17
        FILTER_CH8_FIR_TAP        64, 18, 19
        FILTER_CH8_FIR_TAP        96, 20, 21
    .if \ni >= 2
        FILTER_CH8_IIR_TAP        32, 24, 25
    .endif
    .if \ni >= 3
        FILTER_CH8_IIR_TAP        64, 26, 27
    .endif
    .if \ni >= 4
        FILTER_CH8_IIR_TAP        96, 28, 29
    .endif
        FILTER_CH8_IIR_TAIL \prefix\()_f4_i\ni, .Lfc_epilogue, \nomask
.endm

// All 7 FIR taps (0..6) + 2 IIR taps (0..1) in registers when mask == -1!
// Regs: fir_c[0..3]=v14..v21, iir_c[0..1]=v22..v25, fir_c[4..5]=v26..v29, fir_c[6]=v8..v9
.macro FILTER_CH8_NM_F6_I2_LOOP nf, ni
        .balign 16
.Lfc_nm_f\nf\()_i\ni:
        FILTER_CH8_FIR_TAP_FIRST  32, 16, 17
        FILTER_CH8_FIR_TAP        64, 18, 19
        FILTER_CH8_FIR_TAP        96, 20, 21
        FILTER_CH8_FIR_TAP       128, 26, 27
    .if \nf >= 6
        FILTER_CH8_FIR_TAP       160, 28, 29
    .endif
    .if \nf >= 7
        FILTER_CH8_FIR_TAP       192,  8,  9
    .endif
    .if \ni >= 2
        FILTER_CH8_IIR_TAP        32, 24, 25
    .endif
        FILTER_CH8_IIR_TAIL .Lfc_nm_f\nf\()_i\ni, .Lfc_epilogue, 1
.endm

// 8 FIR taps + 1..2 IIR taps when mask == -1: fir_c[0..5] & iir_c[0..1] in regs,
// spilling only fir_c[6..7] (64 bytes, 2 ldp/sample) using v8..v9 as temp coeff pair.
.macro FILTER_CH8_NM_F8_I12_LOOP ni
        .balign 16
.Lfc_nm_f8_i\ni\()_fast:
        FILTER_CH8_FIR_TAP_FIRST  32, 16, 17
        FILTER_CH8_FIR_TAP        64, 18, 19
        FILTER_CH8_FIR_TAP        96, 20, 21
        FILTER_CH8_FIR_TAP       128, 26, 27
        FILTER_CH8_FIR_TAP       160, 28, 29
        ldp     q6, q7, [x0, #192]
        ldp     q8, q9, [sp, #0]
        smlal   v0.2d,  v6.2s,  v8.2s
        smlal2  v1.2d,  v6.4s,  v8.4s
        smlal   v2.2d,  v7.2s,  v9.2s
        smlal2  v3.2d,  v7.4s,  v9.4s
        ldp     q6, q7, [x0, #224]
        ldp     q8, q9, [sp, #32]
        smlal   v0.2d,  v6.2s,  v8.2s
        smlal2  v1.2d,  v6.4s,  v8.4s
        smlal   v2.2d,  v7.2s,  v9.2s
        smlal2  v3.2d,  v7.4s,  v9.4s
    .if \ni >= 2
        FILTER_CH8_IIR_TAP        32, 24, 25
    .endif
        FILTER_CH8_IIR_TAIL .Lfc_nm_f8_i\ni\()_fast, .Lfc_epilogue_f8_64, 1
.endm

.macro FILTER_CH8_IIR8_LOOP prefix, ni, nomask
        .balign 16
\prefix\()_f8_i\ni:
        FILTER_CH8_FIR_TAP_FIRST  32, 16, 17
        FILTER_CH8_FIR_TAP        64, 18, 19
        ldp     q6,  q7,  [x0, #96]
        ldp     q20, q21, [sp, #0]
        smlal   v0.2d,  v6.2s,  v20.2s
        smlal2  v1.2d,  v6.4s,  v20.4s
        smlal   v2.2d,  v7.2s,  v21.2s
        smlal2  v3.2d,  v7.4s,  v21.4s
        ldp     q6,  q7,  [x0, #128]
        ldp     q20, q21, [sp, #32]
        smlal   v0.2d,  v6.2s,  v20.2s
        smlal2  v1.2d,  v6.4s,  v20.4s
        smlal   v2.2d,  v7.2s,  v21.2s
        smlal2  v3.2d,  v7.4s,  v21.4s
        ldp     q6,  q7,  [x0, #160]
        ldp     q20, q21, [sp, #64]
        smlal   v0.2d,  v6.2s,  v20.2s
        smlal2  v1.2d,  v6.4s,  v20.4s
        smlal   v2.2d,  v7.2s,  v21.2s
        smlal2  v3.2d,  v7.4s,  v21.4s
        ldp     q6,  q7,  [x0, #192]
        ldp     q20, q21, [sp, #96]
        smlal   v0.2d,  v6.2s,  v20.2s
        smlal2  v1.2d,  v6.4s,  v20.4s
        smlal   v2.2d,  v7.2s,  v21.2s
        smlal2  v3.2d,  v7.4s,  v21.4s
        ldp     q6,  q7,  [x0, #224]
        ldp     q20, q21, [sp, #128]
        smlal   v0.2d,  v6.2s,  v20.2s
        smlal2  v1.2d,  v6.4s,  v20.4s
        smlal   v2.2d,  v7.2s,  v21.2s
        smlal2  v3.2d,  v7.4s,  v21.4s
    .if \ni >= 2
        FILTER_CH8_IIR_TAP        32, 24, 25
    .endif
    .if \ni >= 3
        FILTER_CH8_IIR_TAP        64, 26, 27
    .endif
    .if \ni >= 4
        FILTER_CH8_IIR_TAP        96, 28, 29
    .endif
        FILTER_CH8_IIR_TAIL \prefix\()_f8_i\ni, .Lfc_epilogue_f8, \nomask
.endm

//-----------------------------------------------------------------------------
// void ff_mlp_filter_channels_neon(int32_t (*fir_buf)[8],
//                                  int32_t (*iir_buf)[8],
//                                  const MLPFilterChannelsParams *params,
//                                  int max_fir, int max_iir,
//                                  int blocksize,
//                                  int32_t (*sample_buffer)[8])
//-----------------------------------------------------------------------------
function ff_mlp_filter_channels_neon, export=1
        cmp     w5, #0
        b.le    .Lfc_ret

        orr     w7, w3, w4
        cbnz    w7, .Lfc_active

        // Fast path: max_fir == 0 && max_iir == 0 (no callee-saved spills)
        ldp     q2, q3, [x2, #832]
        .balign 16
.Lfc_f0_i0:
        ldp     q0, q1, [x6]
        and     v0.16b, v0.16b, v2.16b
        and     v1.16b, v1.16b, v3.16b
        stp     q0, q1, [x0, #-32]!
        stp     q0, q1, [x1, #-32]!
        stp     q0, q1, [x6], #32
        subs    w5, w5, #1
        b.gt    .Lfc_f0_i0
.Lfc_ret:
        ret

.Lfc_active:
        stp     d8,  d9,  [sp, #-64]!
        stp     d10, d11, [sp, #16]
        stp     d12, d13, [sp, #32]
        stp     d14, d15, [sp, #48]

        ldp     q8, q9, [x2, #832]          // mask
        and     v0.16b, v8.16b, v9.16b
        uminv   s0,     v0.4s
        fmov    w7,     s0                  // w7 == -1 iff all 8 masks == -1

        ldp     q0, q1, [x2, #768]          // shift_e: [s0, s2], [s4, s6]
        ldp     q2, q3, [x2, #800]          // shift_o: [s1, s3], [s5, s7]
        zip1    v10.2d, v0.2d, v2.2d
        zip2    v11.2d, v0.2d, v2.2d
        zip1    v12.2d, v1.2d, v3.2d
        zip2    v13.2d, v1.2d, v3.2d
        neg     v10.2d, v10.2d
        neg     v11.2d, v11.2d
        neg     v12.2d, v12.2d
        neg     v13.2d, v13.2d

        ldp     q4, q5, [x0]                // cur_fir = fir_buf[0]
        UNPACK_COEFF 14, 15, 0, 256         // fir_c[0]

        cbnz    w4, .Lfc_has_iir

        // FIR-only dispatch: check all_mask_neg1 for critical-path elimination
        cmn     w7, #1
        b.eq    .Lfc_fir_nm_dispatch

        // General-mask FIR-only: max_fir in 1..8
        cmp     w3, #4
        b.gt    .Lfc_fir_5_8
        b.eq    .Lfc_prep_f4
        cmp     w3, #2
        b.gt    .Lfc_prep_f3
        b.eq    .Lfc_prep_f2

        .balign 16
.Lfc_f1_i0:
        ldp     q6, q7, [x6]
        smull   v0.2d,  v4.2s,  v14.2s
        smull2  v1.2d,  v4.4s,  v14.4s
        smull   v2.2d,  v5.2s,  v15.2s
        smull2  v3.2d,  v5.4s,  v15.4s
        sshl    v0.2d,  v0.2d,  v10.2d
        sshl    v1.2d,  v1.2d,  v11.2d
        sshl    v2.2d,  v2.2d,  v12.2d
        sshl    v3.2d,  v3.2d,  v13.2d
        NARROW_ACC
        add     v4.4s,  v0.4s,  v6.4s
        add     v5.4s,  v2.4s,  v7.4s
        and     v4.16b, v4.16b, v8.16b
        and     v5.16b, v5.16b, v9.16b
        sub     v0.4s,  v4.4s,  v0.4s
        sub     v2.4s,  v5.4s,  v2.4s
        stp     q4, q5, [x0, #-32]!
        stp     q0, q2, [x1, #-32]!
        stp     q4, q5, [x6], #32
        subs    w5, w5, #1
        b.gt    .Lfc_f1_i0
        b       .Lfc_epilogue

.Lfc_prep_f2:
        UNPACK_COEFF 16, 17, 32, 288
        .balign 16
.Lfc_f2_i0:
        FILTER_CH8_FIR_TAP_FIRST  32, 16, 17
        FILTER_CH8_FIR_TAIL .Lfc_f2_i0, 0

.Lfc_prep_f3:
        UNPACK_COEFF 16, 17, 32, 288
        UNPACK_COEFF 18, 19, 64, 320
        .balign 16
.Lfc_f3_i0:
        FILTER_CH8_FIR_TAP_FIRST  32, 16, 17
        FILTER_CH8_FIR_TAP        64, 18, 19
        FILTER_CH8_FIR_TAIL .Lfc_f3_i0, 0

.Lfc_prep_f4:
        UNPACK_COEFF 16, 17, 32, 288
        UNPACK_COEFF 18, 19, 64, 320
        UNPACK_COEFF 20, 21, 96, 352
        .balign 16
.Lfc_f4_i0:
        FILTER_CH8_FIR_TAP_FIRST  32, 16, 17
        FILTER_CH8_FIR_TAP        64, 18, 19
        FILTER_CH8_FIR_TAP        96, 20, 21
        FILTER_CH8_FIR_TAIL .Lfc_f4_i0, 0

.Lfc_fir_5_8:
        UNPACK_COEFF 16, 17,  32, 288
        UNPACK_COEFF 18, 19,  64, 320
        UNPACK_COEFF 20, 21,  96, 352
        UNPACK_COEFF 22, 23, 128, 384
        cmp     w3, #6
        b.gt    .Lfc_fir_7_8
        b.eq    .Lfc_prep_f6

        .balign 16
.Lfc_f5_i0:
        FILTER_CH8_FIR_TAP_FIRST  32, 16, 17
        FILTER_CH8_FIR_TAP        64, 18, 19
        FILTER_CH8_FIR_TAP        96, 20, 21
        FILTER_CH8_FIR_TAP       128, 22, 23
        FILTER_CH8_FIR_TAIL .Lfc_f5_i0, 0

.Lfc_prep_f6:
        UNPACK_COEFF 24, 25, 160, 416
        .balign 16
.Lfc_f6_i0:
        FILTER_CH8_FIR_TAP_FIRST  32, 16, 17
        FILTER_CH8_FIR_TAP        64, 18, 19
        FILTER_CH8_FIR_TAP        96, 20, 21
        FILTER_CH8_FIR_TAP       128, 22, 23
        FILTER_CH8_FIR_TAP       160, 24, 25
        FILTER_CH8_FIR_TAIL .Lfc_f6_i0, 0

.Lfc_fir_7_8:
        UNPACK_COEFF 24, 25, 160, 416
        UNPACK_COEFF 26, 27, 192, 448
        cmp     w3, #7
        b.gt    .Lfc_prep_f8

        .balign 16
.Lfc_f7_i0:
        FILTER_CH8_FIR_TAP_FIRST  32, 16, 17
        FILTER_CH8_FIR_TAP        64, 18, 19
        FILTER_CH8_FIR_TAP        96, 20, 21
        FILTER_CH8_FIR_TAP       128, 22, 23
        FILTER_CH8_FIR_TAP       160, 24, 25
        FILTER_CH8_FIR_TAP       192, 26, 27
        FILTER_CH8_FIR_TAIL .Lfc_f7_i0, 0

.Lfc_prep_f8:
        UNPACK_COEFF 28, 29, 224, 480
        .balign 16
.Lfc_f8_i0:
        FILTER_CH8_FIR_TAP_FIRST  32, 16, 17
        FILTER_CH8_FIR_TAP        64, 18, 19
        FILTER_CH8_FIR_TAP        96, 20, 21
        FILTER_CH8_FIR_TAP       128, 22, 23
        FILTER_CH8_FIR_TAP       160, 24, 25
        FILTER_CH8_FIR_TAP       192, 26, 27
        FILTER_CH8_FIR_TAP       224, 28, 29
        FILTER_CH8_FIR_TAIL .Lfc_f8_i0, 0

        // No-mask (all masks == -1) FIR-only dispatch: 9-cycle critical path
.Lfc_fir_nm_dispatch:
        cmp     w3, #4
        b.gt    .Lfc_nm_fir_5_8
        b.eq    .Lfc_nm_prep_f4
        cmp     w3, #2
        b.gt    .Lfc_nm_prep_f3
        b.eq    .Lfc_nm_prep_f2

        .balign 16
.Lfc_nm_f1_i0:
        ldp     q6, q7, [x6]
        smull   v0.2d,  v4.2s,  v14.2s
        smull2  v1.2d,  v4.4s,  v14.4s
        smull   v2.2d,  v5.2s,  v15.2s
        smull2  v3.2d,  v5.4s,  v15.4s
        sshl    v0.2d,  v0.2d,  v10.2d
        sshl    v1.2d,  v1.2d,  v11.2d
        sshl    v2.2d,  v2.2d,  v12.2d
        sshl    v3.2d,  v3.2d,  v13.2d
        NARROW_ACC
        add     v4.4s,  v0.4s,  v6.4s
        add     v5.4s,  v2.4s,  v7.4s
        stp     q4, q5, [x0, #-32]!
        stp     q6, q7, [x1, #-32]!
        stp     q4, q5, [x6], #32
        subs    w5, w5, #1
        b.gt    .Lfc_nm_f1_i0
        b       .Lfc_epilogue

.Lfc_nm_prep_f2:
        UNPACK_COEFF 16, 17, 32, 288
        .balign 16
.Lfc_nm_f2_i0:
        FILTER_CH8_FIR_TAP_FIRST  32, 16, 17
        FILTER_CH8_FIR_TAIL .Lfc_nm_f2_i0, 1

.Lfc_nm_prep_f3:
        UNPACK_COEFF 16, 17, 32, 288
        UNPACK_COEFF 18, 19, 64, 320
        .balign 16
.Lfc_nm_f3_i0:
        FILTER_CH8_FIR_TAP_FIRST  32, 16, 17
        FILTER_CH8_FIR_TAP        64, 18, 19
        FILTER_CH8_FIR_TAIL .Lfc_nm_f3_i0, 1

.Lfc_nm_prep_f4:
        UNPACK_COEFF 16, 17, 32, 288
        UNPACK_COEFF 18, 19, 64, 320
        UNPACK_COEFF 20, 21, 96, 352
        .balign 16
.Lfc_nm_f4_i0:
        FILTER_CH8_FIR_TAP_FIRST  32, 16, 17
        FILTER_CH8_FIR_TAP        64, 18, 19
        FILTER_CH8_FIR_TAP        96, 20, 21
        FILTER_CH8_FIR_TAIL .Lfc_nm_f4_i0, 1

.Lfc_nm_fir_5_8:
        UNPACK_COEFF 16, 17,  32, 288
        UNPACK_COEFF 18, 19,  64, 320
        UNPACK_COEFF 20, 21,  96, 352
        UNPACK_COEFF 22, 23, 128, 384
        cmp     w3, #6
        b.gt    .Lfc_nm_fir_7_8
        b.eq    .Lfc_nm_prep_f6

        .balign 16
.Lfc_nm_f5_i0:
        FILTER_CH8_FIR_TAP_FIRST  32, 16, 17
        FILTER_CH8_FIR_TAP        64, 18, 19
        FILTER_CH8_FIR_TAP        96, 20, 21
        FILTER_CH8_FIR_TAP       128, 22, 23
        FILTER_CH8_FIR_TAIL .Lfc_nm_f5_i0, 1

.Lfc_nm_prep_f6:
        UNPACK_COEFF 24, 25, 160, 416
        .balign 16
.Lfc_nm_f6_i0:
        FILTER_CH8_FIR_TAP_FIRST  32, 16, 17
        FILTER_CH8_FIR_TAP        64, 18, 19
        FILTER_CH8_FIR_TAP        96, 20, 21
        FILTER_CH8_FIR_TAP       128, 22, 23
        FILTER_CH8_FIR_TAP       160, 24, 25
        FILTER_CH8_FIR_TAIL .Lfc_nm_f6_i0, 1

.Lfc_nm_fir_7_8:
        UNPACK_COEFF 24, 25, 160, 416
        UNPACK_COEFF 26, 27, 192, 448
        cmp     w3, #7
        b.gt    .Lfc_nm_prep_f8

        .balign 16
.Lfc_nm_f7_i0:
        FILTER_CH8_FIR_TAP_FIRST  32, 16, 17
        FILTER_CH8_FIR_TAP        64, 18, 19
        FILTER_CH8_FIR_TAP        96, 20, 21
        FILTER_CH8_FIR_TAP       128, 22, 23
        FILTER_CH8_FIR_TAP       160, 24, 25
        FILTER_CH8_FIR_TAP       192, 26, 27
        FILTER_CH8_FIR_TAIL .Lfc_nm_f7_i0, 1

.Lfc_nm_prep_f8:
        UNPACK_COEFF 28, 29, 224, 480
        .balign 16
.Lfc_nm_f8_i0:
        FILTER_CH8_FIR_TAP_FIRST  32, 16, 17
        FILTER_CH8_FIR_TAP        64, 18, 19
        FILTER_CH8_FIR_TAP        96, 20, 21
        FILTER_CH8_FIR_TAP       128, 22, 23
        FILTER_CH8_FIR_TAP       160, 24, 25
        FILTER_CH8_FIR_TAP       192, 26, 27
        FILTER_CH8_FIR_TAP       224, 28, 29
        FILTER_CH8_FIR_TAIL .Lfc_nm_f8_i0, 1

        // FIR + IIR paths
.Lfc_has_iir:
        ldp     q30, q31, [x1]              // cur_iir = iir_buf[0]
        UNPACK_COEFF 22, 23, 512, 640       // iir_c[0]
        UNPACK_COEFF 16, 17,  32, 288       // fir_c[1]
        UNPACK_COEFF 18, 19,  64, 320       // fir_c[2]

        cmn     w7, #1
        b.eq    .Lfc_nm_has_iir

        // General-mask FIR+IIR
        UNPACK_COEFF 24, 25, 544, 672       // iir_c[1]
        UNPACK_COEFF 26, 27, 576, 704       // iir_c[2]
        UNPACK_COEFF 28, 29, 608, 736       // iir_c[3]

        cmp     w3, #4
        b.gt    .Lfc_iir_f8

        UNPACK_COEFF 20, 21,  96, 352       // fir_c[3]
        cmp     w4, #2
        b.gt    .Lfc_iir_f4_34
        b.eq    .Lfc_f4_i2
        b       .Lfc_f4_i1
.Lfc_iir_f4_34:
        cmp     w4, #3
        b.eq    .Lfc_f4_i3
        b       .Lfc_f4_i4

        FILTER_CH8_IIR4_LOOP .Lfc, 1, 0
        FILTER_CH8_IIR4_LOOP .Lfc, 2, 0
        FILTER_CH8_IIR4_LOOP .Lfc, 3, 0
        FILTER_CH8_IIR4_LOOP .Lfc, 4, 0

.Lfc_iir_f8:
        sub     sp, sp, #160
        UNPACK_COEFF 20, 21,  96, 352
        stp     q20, q21, [sp, #0]
        UNPACK_COEFF 20, 21, 128, 384
        stp     q20, q21, [sp, #32]
        UNPACK_COEFF 20, 21, 160, 416
        stp     q20, q21, [sp, #64]
        UNPACK_COEFF 20, 21, 192, 448
        stp     q20, q21, [sp, #96]
        UNPACK_COEFF 20, 21, 224, 480
        stp     q20, q21, [sp, #128]

        cmp     w4, #2
        b.gt    .Lfc_iir_f8_34
        b.eq    .Lfc_f8_i2
        b       .Lfc_f8_i1
.Lfc_iir_f8_34:
        cmp     w4, #3
        b.eq    .Lfc_f8_i3
        b       .Lfc_f8_i4

        FILTER_CH8_IIR8_LOOP .Lfc, 1, 0
        FILTER_CH8_IIR8_LOOP .Lfc, 2, 0
        FILTER_CH8_IIR8_LOOP .Lfc, 3, 0
        FILTER_CH8_IIR8_LOOP .Lfc, 4, 0

        // No-mask (all masks == -1) FIR+IIR: 9-cycle critical path + minimal-spill f5..f8 i1..i2!
.Lfc_nm_has_iir:
        UNPACK_COEFF 24, 25, 544, 672       // iir_c[1]
        cmp     w3, #4
        b.le    .Lfc_nm_iir_f4
        cmp     w4, #2
        b.gt    .Lfc_nm_iir_f8

        // fir_c[3..4] common to f5..f8 i1..i2
        UNPACK_COEFF 20, 21,  96, 352       // fir_c[3]
        UNPACK_COEFF 26, 27, 128, 384       // fir_c[4]
        cmp     w3, #6
        b.eq    .Lfc_nm_prep_f6i
        b.gt    .Lfc_nm_prep_f78i
        cmp     w4, #2
        b.eq    .Lfc_nm_f5_i2
        b       .Lfc_nm_f5_i1

.Lfc_nm_prep_f6i:
        UNPACK_COEFF 28, 29, 160, 416       // fir_c[5]
        cmp     w4, #2
        b.eq    .Lfc_nm_f6_i2
        b       .Lfc_nm_f6_i1

.Lfc_nm_prep_f78i:
        UNPACK_COEFF 28, 29, 160, 416       // fir_c[5]
        cmp     w3, #7
        b.gt    .Lfc_nm_prep_f8i12
        UNPACK_COEFF  8,  9, 192, 448       // fir_c[6]
        cmp     w4, #2
        b.eq    .Lfc_nm_f7_i2
        b       .Lfc_nm_f7_i1

.Lfc_nm_prep_f8i12:
        sub     sp, sp, #64
        UNPACK_COEFF  8,  9, 192, 448       // fir_c[6]
        stp     q8, q9, [sp, #0]
        UNPACK_COEFF  8,  9, 224, 480       // fir_c[7]
        stp     q8, q9, [sp, #32]
        cmp     w4, #2
        b.eq    .Lfc_nm_f8_i2_fast
        b       .Lfc_nm_f8_i1_fast

        FILTER_CH8_NM_F6_I2_LOOP 5, 1
        FILTER_CH8_NM_F6_I2_LOOP 5, 2
        FILTER_CH8_NM_F6_I2_LOOP 6, 1
        FILTER_CH8_NM_F6_I2_LOOP 6, 2
        FILTER_CH8_NM_F6_I2_LOOP 7, 1
        FILTER_CH8_NM_F6_I2_LOOP 7, 2
        FILTER_CH8_NM_F8_I12_LOOP 1
        FILTER_CH8_NM_F8_I12_LOOP 2

.Lfc_nm_iir_f4:
        UNPACK_COEFF 20, 21,  96, 352       // fir_c[3]
        UNPACK_COEFF 26, 27, 576, 704       // iir_c[2]
        UNPACK_COEFF 28, 29, 608, 736       // iir_c[3]
        cmp     w4, #2
        b.gt    .Lfc_nm_iir_f4_34
        b.eq    .Lfc_nm_f4_i2
        b       .Lfc_nm_f4_i1
.Lfc_nm_iir_f4_34:
        cmp     w4, #3
        b.eq    .Lfc_nm_f4_i3
        b       .Lfc_nm_f4_i4

        FILTER_CH8_IIR4_LOOP .Lfc_nm, 1, 1
        FILTER_CH8_IIR4_LOOP .Lfc_nm, 2, 1
        FILTER_CH8_IIR4_LOOP .Lfc_nm, 3, 1
        FILTER_CH8_IIR4_LOOP .Lfc_nm, 4, 1

.Lfc_nm_iir_f8:
        UNPACK_COEFF 26, 27, 576, 704       // iir_c[2]
        UNPACK_COEFF 28, 29, 608, 736       // iir_c[3]
        sub     sp, sp, #160
        UNPACK_COEFF 20, 21,  96, 352
        stp     q20, q21, [sp, #0]
        UNPACK_COEFF 20, 21, 128, 384
        stp     q20, q21, [sp, #32]
        UNPACK_COEFF 20, 21, 160, 416
        stp     q20, q21, [sp, #64]
        UNPACK_COEFF 20, 21, 192, 448
        stp     q20, q21, [sp, #96]
        UNPACK_COEFF 20, 21, 224, 480
        stp     q20, q21, [sp, #128]

        cmp     w4, #2
        b.gt    .Lfc_nm_iir_f8_34
        b.eq    .Lfc_nm_f8_i2
        b       .Lfc_nm_f8_i1
.Lfc_nm_iir_f8_34:
        cmp     w4, #3
        b.eq    .Lfc_nm_f8_i3
        b       .Lfc_nm_f8_i4

        FILTER_CH8_IIR8_LOOP .Lfc_nm, 1, 1
        FILTER_CH8_IIR8_LOOP .Lfc_nm, 2, 1
        FILTER_CH8_IIR8_LOOP .Lfc_nm, 3, 1
        FILTER_CH8_IIR8_LOOP .Lfc_nm, 4, 1

.Lfc_epilogue_f8_64:
        add     sp, sp, #64
        b       .Lfc_epilogue
.Lfc_epilogue_f8:
        add     sp, sp, #160
.Lfc_epilogue:
        ldp     d14, d15, [sp, #48]
        ldp     d12, d13, [sp, #32]
        ldp     d10, d11, [sp, #16]
        ldp     d8,  d9,  [sp], #64
        ret
endfunc

//-----------------------------------------------------------------------------
// void ff_mlp_filter_channel_aarch64(int32_t *state, const int32_t *coeff,
//                                    int firorder, int iirorder,
//                                    unsigned int filter_shift, int32_t mask,
//                                    int blocksize, int32_t *sample_buffer)
//
// 100% pure-GPR (zero GPR<->NEON domain crossings!), register-held history,
// parallel accumulators, and mask == -1 (quant_step_size == 0) fast paths.
//-----------------------------------------------------------------------------
.macro FCH_LOAD_MASKED_COEFF dst_w, ptr_x, off, idx, ord_w
        mov     \dst_w, #0
        cmp     \ord_w, #\idx
        b.le    1f
        ldr     \dst_w, [\ptr_x, #\off]
1:
.endm

function ff_mlp_filter_channel_aarch64, export=1
        cmp     w6, #0
        b.le    .Lfch_done
        cbnz    w3, .Lfch_has_iir
        cbz     w2, .Lfch_f0

        cmp     w2, #4
        b.gt    .Lfch_5_8
        b.eq    .Lfch_f4
        cmp     w2, #2
        b.gt    .Lfch_f3
        b.eq    .Lfch_f2

        // firorder == 1
        ldr     w9, [x1]
        ldr     w8, [x0]
        cmn     w5, #1
        b.eq    .Lfch_f1_nm
        .balign 16
.Lfch_f1_loop:
        smull   x17, w8, w9
        ldr     w2,  [x7]
        asr     x17, x17, x4
        add     w3,  w17, w2
        and     w8,  w3,  w5
        sub     w2,  w8,  w17
        str     w8,  [x0, #-4]!
        str     w2,  [x0, #672]
        str     w8,  [x7], #32
        subs    w6,  w6,  #1
        b.gt    .Lfch_f1_loop
        ret
        .balign 16
.Lfch_f1_nm:
        smull   x17, w8, w9
        ldr     w2,  [x7]
        asr     x17, x17, x4
        add     w8,  w17, w2
        str     w8,  [x0, #-4]!
        str     w2,  [x0, #672]
        str     w8,  [x7], #32
        subs    w6,  w6,  #1
        b.gt    .Lfch_f1_nm
        ret

.Lfch_f2:
        ldp     w9,  w10, [x1]
        ldp     w8,  w13, [x0]
        cmn     w5,  #1
        b.eq    .Lfch_f2_nm
        .balign 16
.Lfch_f2_loop:
        smull   x17, w13, w10
        ldr     w2,  [x7]
        smaddl  x17, w8,  w9,  x17
        asr     x17, x17, x4
        add     w3,  w17, w2
        and     w3,  w3,  w5
        sub     w2,  w3,  w17
        mov     w13, w8
        mov     w8,  w3
        str     w3,  [x0, #-4]!
        str     w2,  [x0, #672]
        str     w3,  [x7], #32
        subs    w6,  w6,  #1
        b.gt    .Lfch_f2_loop
        ret
        .balign 16
.Lfch_f2_nm:
        smull   x17, w13, w10
        ldr     w2,  [x7]
        smaddl  x17, w8,  w9,  x17
        asr     x17, x17, x4
        add     w3,  w17, w2
        mov     w13, w8
        mov     w8,  w3
        str     w3,  [x0, #-4]!
        str     w2,  [x0, #672]
        str     w3,  [x7], #32
        subs    w6,  w6,  #1
        b.gt    .Lfch_f2_nm
        ret

.Lfch_f3:
        ldp     w9,  w10, [x1]
        ldr     w11, [x1, #8]
        ldp     w8,  w13, [x0]
        ldr     w14, [x0, #8]
        cmn     w5,  #1
        b.eq    .Lfch_f3_nm
        .balign 16
.Lfch_f3_loop:
        smull   x17, w14, w11
        smaddl  x17, w13, w10, x17
        ldr     w2,  [x7]
        smaddl  x17, w8,  w9,  x17
        asr     x17, x17, x4
        add     w3,  w17, w2
        and     w3,  w3,  w5
        sub     w2,  w3,  w17
        mov     w14, w13
        mov     w13, w8
        mov     w8,  w3
        str     w3,  [x0, #-4]!
        str     w2,  [x0, #672]
        str     w3,  [x7], #32
        subs    w6,  w6,  #1
        b.gt    .Lfch_f3_loop
        ret
        .balign 16
.Lfch_f3_nm:
        smull   x17, w14, w11
        smaddl  x17, w13, w10, x17
        ldr     w2,  [x7]
        smaddl  x17, w8,  w9,  x17
        asr     x17, x17, x4
        add     w3,  w17, w2
        mov     w14, w13
        mov     w13, w8
        mov     w8,  w3
        str     w3,  [x0, #-4]!
        str     w2,  [x0, #672]
        str     w3,  [x7], #32
        subs    w6,  w6,  #1
        b.gt    .Lfch_f3_nm
        ret

.Lfch_f4:
        ldp     w9,  w10, [x1]
        ldp     w11, w12, [x1, #8]
        ldp     w8,  w13, [x0]
        ldp     w14, w15, [x0, #8]
        cmn     w5,  #1
        b.eq    .Lfch_f4_nm
        .balign 16
.Lfch_f4_loop:
        smull   x17, w15, w12
        smull   x16, w14, w11
        smaddl  x17, w13, w10, x17
        add     x17, x17, x16
        ldr     w2,  [x7]
        smaddl  x17, w8,  w9,  x17
        asr     x17, x17, x4
        add     w3,  w17, w2
        and     w3,  w3,  w5
        sub     w2,  w3,  w17
        mov     w15, w14
        mov     w14, w13
        mov     w13, w8
        mov     w8,  w3
        str     w3,  [x0, #-4]!
        str     w2,  [x0, #672]
        str     w3,  [x7], #32
        subs    w6,  w6,  #1
        b.gt    .Lfch_f4_loop
        ret
        .balign 16
.Lfch_f4_nm:
        smull   x17, w15, w12
        smull   x16, w14, w11
        smaddl  x17, w13, w10, x17
        add     x17, x17, x16
        ldr     w2,  [x7]
        smaddl  x17, w8,  w9,  x17
        asr     x17, x17, x4
        add     w3,  w17, w2
        mov     w15, w14
        mov     w14, w13
        mov     w13, w8
        mov     w8,  w3
        str     w3,  [x0, #-4]!
        str     w2,  [x0, #672]
        str     w3,  [x7], #32
        subs    w6,  w6,  #1
        b.gt    .Lfch_f4_nm
        ret

        // firorder in 5..8, iirorder == 0: 100% pure-GPR, all 8 coeffs + all 8
        // history samples in GPRs with 3 parallel accumulators!
.Lfch_5_8:
        stp     x19, x20, [sp, #-64]!
        stp     x21, x22, [sp, #16]
        stp     x23, x24, [sp, #32]
        stp     x25, x26, [sp, #48]

        ldp     w9,  w10, [x1, #0]          // c0, c1
        ldp     w11, w12, [x1, #8]          // c2, c3
        ldr     w13, [x1, #16]              // c4
        FCH_LOAD_MASKED_COEFF w14, x1, 20, 5, w2  // c5
        FCH_LOAD_MASKED_COEFF w15, x1, 24, 6, w2  // c6
        FCH_LOAD_MASKED_COEFF w16, x1, 28, 7, w2  // c7

        ldp     w8,  w19, [x0, #0]          // s0, s1
        ldp     w20, w21, [x0, #8]          // s2, s3
        ldp     w22, w23, [x0, #16]         // s4, s5
        ldp     w24, w25, [x0, #24]         // s6, s7

        cmn     w5,  #1
        b.eq    .Lfch_f58_nomask

        .balign 16
.Lfch_f58_mask:
        smull   x17, w21, w12               // s3 * c3
        smull   x26, w22, w13               // s4 * c4
        smull   x1,  w23, w14               // s5 * c5
        smaddl  x17, w24, w15, x17          // + s6 * c6
        smaddl  x26, w25, w16, x26          // + s7 * c7
        smaddl  x1,  w20, w11, x1           // + s2 * c2
        add     x17, x17, x26
        smaddl  x1,  w19, w10, x1           // + s1 * c1 (1 iter old, added last)
        add     x17, x17, x1
        ldr     w2,  [x7]
        smaddl  x17, w8,  w9,  x17          // critical path: s0 * c0
        asr     x17, x17, x4
        add     w3,  w17, w2
        and     w3,  w3,  w5
        sub     w2,  w3,  w17
        mov     w25, w24
        mov     w24, w23
        mov     w23, w22
        mov     w22, w21
        mov     w21, w20
        mov     w20, w19
        mov     w19, w8
        mov     w8,  w3
        str     w3,  [x0, #-4]!
        str     w2,  [x0, #672]
        str     w3,  [x7], #32
        subs    w6,  w6,  #1
        b.gt    .Lfch_f58_mask
        b       .Lfch_58_ret

        .balign 16
.Lfch_f58_nomask:
        smull   x17, w21, w12
        smull   x26, w22, w13
        smull   x1,  w23, w14
        smaddl  x17, w24, w15, x17
        smaddl  x26, w25, w16, x26
        smaddl  x1,  w20, w11, x1
        add     x17, x17, x26
        smaddl  x1,  w19, w10, x1
        add     x17, x17, x1
        ldr     w2,  [x7]
        smaddl  x17, w8,  w9,  x17
        asr     x17, x17, x4
        add     w3,  w17, w2
        mov     w25, w24
        mov     w24, w23
        mov     w23, w22
        mov     w22, w21
        mov     w21, w20
        mov     w20, w19
        mov     w19, w8
        mov     w8,  w3
        str     w3,  [x0, #-4]!
        str     w2,  [x0, #672]
        str     w3,  [x7], #32
        subs    w6,  w6,  #1
        b.gt    .Lfch_f58_nomask
.Lfch_58_ret:
        ldp     x25, x26, [sp, #48]
        ldp     x23, x24, [sp, #32]
        ldp     x21, x22, [sp, #16]
        ldp     x19, x20, [sp], #64
        ret

        .balign 16
.Lfch_f0:
        ldr     w8,  [x7]
        and     w8,  w8,  w5
        str     w8,  [x0, #-4]!
        str     w8,  [x0, #672]
        str     w8,  [x7], #32
        subs    w6,  w6,  #1
        b.gt    .Lfch_f0
.Lfch_done:
        ret

        // iirorder in 1..4, firorder in 0..8: 100% pure-GPR!
.Lfch_has_iir:
        add     x15, x0, #672               // iirbuf
        add     x16, x1, #32                // iircoeff

        cmp     w3,  #2
        b.gt    .Lfch_iir_gen
        cmp     w2,  #4
        b.le    .Lfch_f4i2
        cmp     w2,  #6
        b.gt    .Lfch_iir_gen

        // Fast path: firorder in 5..6 && iirorder in 1..2 (all 8 taps + all 8
        // history values 100% in GPRs, 3 parallel accumulators, zero state loads!)
        stp     x19, x20, [sp, #-80]!
        stp     x21, x22, [sp, #16]
        stp     x23, x24, [sp, #32]
        stp     x25, x26, [sp, #48]
        stp     x27, x28, [sp, #64]

        ldp     w9,  w10, [x1,  #0]         // cf0, cf1
        ldp     w11, w12, [x1,  #8]         // cf2, cf3
        ldr     w13, [x1, #16]              // cf4
        FCH_LOAD_MASKED_COEFF w14, x1,  20, 5, w2  // cf5
        ldr     w26, [x16, #0]              // ci0
        FCH_LOAD_MASKED_COEFF w27, x16,  4, 1, w3  // ci1

        ldp     w8,  w19, [x0,  #0]         // fir0, fir1
        ldp     w20, w21, [x0,  #8]         // fir2, fir3
        ldp     w22, w23, [x0,  #16]        // fir4, fir5
        ldp     w24, w25, [x15, #0]         // iir0, iir1

        cmn     w5,  #1
        b.eq    .Lfch_f6i2_nomask

        .balign 16
.Lfch_f6i2_mask:
        smull   x17, w20, w11               // fir2 * cf2
        smull   x28, w21, w12               // fir3 * cf3
        smull   x1,  w22, w13               // fir4 * cf4
        smaddl  x17, w23, w14, x17          // + fir5 * cf5
        smaddl  x28, w25, w27, x28          // + iir1 * ci1
        smaddl  x1,  w19, w10, x1           // + fir1 * cf1
        add     x17, x17, x28
        add     x17, x17, x1
        ldr     w2,  [x7]
        smaddl  x17, w8,  w9,  x17          // + fir0 * cf0
        smaddl  x17, w24, w26, x17          // + iir0 * ci0
        asr     x17, x17, x4
        add     w3,  w17, w2
        and     w3,  w3,  w5
        mov     w25, w24
        sub     w24, w3,  w17               // new iir0
        mov     w23, w22
        mov     w22, w21
        mov     w21, w20
        mov     w20, w19
        mov     w19, w8
        mov     w8,  w3                     // new fir0
        str     w3,  [x0,  #-4]!
        str     w24, [x15, #-4]!
        str     w3,  [x7], #32
        subs    w6,  w6,  #1
        b.gt    .Lfch_f6i2_mask
        b       .Lfch_iir_gen_ret

        .balign 16
.Lfch_f6i2_nomask:
        smull   x17, w20, w11
        smull   x28, w21, w12
        smull   x1,  w22, w13
        smaddl  x17, w23, w14, x17
        smaddl  x28, w25, w27, x28
        smaddl  x1,  w19, w10, x1
        add     x17, x17, x28
        add     x17, x17, x1
        smaddl  x17, w24, w26, x17          // iir0 = prev residual, off critical path!
        mov     w25, w24
        ldr     w24, [x7]                   // new iir0 = residual
        smaddl  x17, w8,  w9,  x17          // critical path: fir0 * cf0
        asr     x17, x17, x4
        add     w3,  w17, w24
        mov     w23, w22
        mov     w22, w21
        mov     w21, w20
        mov     w20, w19
        mov     w19, w8
        mov     w8,  w3
        str     w3,  [x0,  #-4]!
        str     w24, [x15, #-4]!
        str     w3,  [x7], #32
        subs    w6,  w6,  #1
        b.gt    .Lfch_f6i2_nomask
        b       .Lfch_iir_gen_ret

        // Fast path: firorder <= 4 && iirorder <= 2 (all 6 taps + history in GPRs!)
.Lfch_f4i2:
        stp     x19, x20, [sp, #-48]!
        stp     x21, x22, [sp, #16]
        stp     x23, x24, [sp, #32]

        FCH_LOAD_MASKED_COEFF w9,  x1,   0, 0, w2
        FCH_LOAD_MASKED_COEFF w10, x1,   4, 1, w2
        FCH_LOAD_MASKED_COEFF w11, x1,   8, 2, w2
        FCH_LOAD_MASKED_COEFF w12, x1,  12, 3, w2
        ldr     w14, [x16, #0]              // ci0 (iirorder >= 1)
        FCH_LOAD_MASKED_COEFF w23, x16,  4, 1, w3

        ldp     w8,  w19, [x0,  #0]         // fir0, fir1
        ldp     w20, w21, [x0,  #8]         // fir2, fir3
        ldp     w13, w22, [x15, #0]         // iir0, iir1

        cmn     w5,  #1
        b.eq    .Lfch_f4i2_nomask

        .balign 16
.Lfch_f4i2_mask:
        smull   x17, w20, w11               // fir2 * cf2
        smull   x24, w21, w12               // fir3 * cf3
        smaddl  x17, w22, w23, x17          // + iir1 * ci1
        smaddl  x24, w19, w10, x24          // + fir1 * cf1
        add     x17, x17, x24
        ldr     w2,  [x7]
        smaddl  x17, w8,  w9,  x17          // + fir0 * cf0
        smaddl  x17, w13, w14, x17          // + iir0 * ci0
        asr     x17, x17, x4
        add     w3,  w17, w2
        and     w3,  w3,  w5
        mov     w22, w13
        sub     w13, w3,  w17               // new iir0
        mov     w21, w20
        mov     w20, w19
        mov     w19, w8
        mov     w8,  w3                     // new fir0
        str     w3,  [x0,  #-4]!
        str     w13, [x15, #-4]!
        str     w3,  [x7], #32
        subs    w6,  w6,  #1
        b.gt    .Lfch_f4i2_mask
        b       .Lfch_f4i2_ret

        .balign 16
.Lfch_f4i2_nomask:
        smull   x17, w20, w11
        smull   x24, w21, w12
        smaddl  x17, w22, w23, x17
        smaddl  x24, w19, w10, x24
        add     x17, x17, x24
        smaddl  x17, w13, w14, x17          // iir0 = prev residual, off critical path!
        mov     w22, w13
        ldr     w13, [x7]                   // new iir0 = residual
        smaddl  x17, w8,  w9,  x17          // critical path: fir0 * cf0
        asr     x17, x17, x4
        add     w3,  w17, w13
        mov     w21, w20
        mov     w20, w19
        mov     w19, w8
        mov     w8,  w3
        str     w3,  [x0,  #-4]!
        str     w13, [x15, #-4]!
        str     w3,  [x7], #32
        subs    w6,  w6,  #1
        b.gt    .Lfch_f4i2_nomask
.Lfch_f4i2_ret:
        ldp     x23, x24, [sp, #32]
        ldp     x21, x22, [sp, #16]
        ldp     x19, x20, [sp], #48
        ret

        // General pure-GPR FIR(0..8) + IIR(1..4): all 12 coeffs in GPRs,
        // fir0/fir1/iir0/iir1 in GPRs (zero STLF on ldp of taps >= 2!), 2 parallel accums
.Lfch_iir_gen:
        stp     x19, x20, [sp, #-80]!
        stp     x21, x22, [sp, #16]
        stp     x23, x24, [sp, #32]
        stp     x25, x26, [sp, #48]
        stp     x27, x28, [sp, #64]

        // Load all 8 FIR coeffs (masked to firorder) into w9..w14, w25, w26
        FCH_LOAD_MASKED_COEFF w9,  x1,   0, 0, w2
        FCH_LOAD_MASKED_COEFF w10, x1,   4, 1, w2
        FCH_LOAD_MASKED_COEFF w11, x1,   8, 2, w2
        FCH_LOAD_MASKED_COEFF w12, x1,  12, 3, w2
        FCH_LOAD_MASKED_COEFF w13, x1,  16, 4, w2
        FCH_LOAD_MASKED_COEFF w14, x1,  20, 5, w2
        FCH_LOAD_MASKED_COEFF w25, x1,  24, 6, w2
        FCH_LOAD_MASKED_COEFF w26, x1,  28, 7, w2

        // Load all 4 IIR coeffs (masked to iirorder) into w21..w24
        ldr     w21, [x16, #0]              // ci0
        FCH_LOAD_MASKED_COEFF w22, x16,  4, 1, w3
        FCH_LOAD_MASKED_COEFF w23, x16,  8, 2, w3
        FCH_LOAD_MASKED_COEFF w24, x16, 12, 3, w3

        ldp     w8,  w19, [x0,  #0]         // fir0, fir1
        ldp     w20, w27, [x15, #0]         // iir0, iir1

        cmn     w5,  #1
        b.eq    .Lfch_iir_gen_nomask

        .balign 16
.Lfch_iir_gen_mask:
        ldp     w2,  w3,  [x0,  #8]         // fir2, fir3 (2+ iters old -> zero STLF!)
        smull   x17, w2,  w11
        smull   x28, w3,  w12
        ldp     w2,  w3,  [x0,  #16]        // fir4, fir5
        smaddl  x17, w2,  w13, x17
        smaddl  x28, w3,  w14, x28
        ldp     w2,  w3,  [x0,  #24]        // fir6, fir7
        smaddl  x17, w2,  w25, x17
        smaddl  x28, w3,  w26, x28
        ldp     w2,  w3,  [x15, #8]         // iir2, iir3
        smaddl  x17, w2,  w23, x17
        smaddl  x28, w3,  w24, x28
        smaddl  x17, w19, w10, x17          // + fir1 * cf1
        smaddl  x28, w27, w22, x28          // + iir1 * ci1
        add     x17, x17, x28
        ldr     w2,  [x7]
        smaddl  x17, w8,  w9,  x17          // + fir0 * cf0
        smaddl  x17, w20, w21, x17          // + iir0 * ci0
        asr     x17, x17, x4
        add     w3,  w17, w2
        and     w3,  w3,  w5
        mov     w27, w20
        sub     w20, w3,  w17               // new iir0
        mov     w19, w8
        mov     w8,  w3                     // new fir0
        str     w3,  [x0,  #-4]!
        str     w20, [x15, #-4]!
        str     w3,  [x7], #32
        subs    w6,  w6,  #1
        b.gt    .Lfch_iir_gen_mask
        b       .Lfch_iir_gen_ret

        .balign 16
.Lfch_iir_gen_nomask:
        ldp     w2,  w3,  [x0,  #8]
        smull   x17, w2,  w11
        smull   x28, w3,  w12
        ldp     w2,  w3,  [x0,  #16]
        smaddl  x17, w2,  w13, x17
        smaddl  x28, w3,  w14, x28
        ldp     w2,  w3,  [x0,  #24]
        smaddl  x17, w2,  w25, x17
        smaddl  x28, w3,  w26, x28
        ldp     w2,  w3,  [x15, #8]
        smaddl  x17, w2,  w23, x17
        smaddl  x28, w3,  w24, x28
        smaddl  x17, w19, w10, x17
        smaddl  x28, w27, w22, x28
        add     x17, x17, x28
        smaddl  x17, w20, w21, x17          // iir0 = prev residual, off critical path!
        mov     w27, w20
        ldr     w20, [x7]                   // new iir0 = residual
        smaddl  x17, w8,  w9,  x17          // critical path: fir0 * cf0
        asr     x17, x17, x4
        add     w3,  w17, w20
        mov     w19, w8
        mov     w8,  w3
        str     w3,  [x0,  #-4]!
        str     w20, [x15, #-4]!
        str     w3,  [x7], #32
        subs    w6,  w6,  #1
        b.gt    .Lfch_iir_gen_nomask
.Lfch_iir_gen_ret:
        ldp     x27, x28, [sp, #64]
        ldp     x25, x26, [sp, #48]
        ldp     x23, x24, [sp, #32]
        ldp     x21, x22, [sp, #16]
        ldp     x19, x20, [sp], #80
        ret
endfunc

//-----------------------------------------------------------------------------
// void ff_mlp_rematrix_channel_neon(int32_t *samples,
//                                   const int32_t *coeffs,
//                                   const uint8_t *bypassed_lsbs,
//                                   const int8_t *noise_buffer,
//                                   int index,
//                                   unsigned int dest_ch,
//                                   uint16_t blockpos,
//                                   unsigned int maxchan,
//                                   int matrix_noise_shift,
//                                   int access_unit_size_pow2,
//                                   int32_t mask)
//-----------------------------------------------------------------------------
.macro REMATRIX_NOISE_STEP vreg, lane, blsbs_off, dst_off
    .if \lane == 0
        fmov    x13, d\vreg
    .else
        mov     x13, v\vreg\().d[1]
    .endif
        and     w4,  w4,  w9
        ldrsb   x14, [x3, x4]
        add     w4,  w4,  w12
        lsl     x14, x14, x8
        add     x13, x13, x14
        asr     x13, x13, #14
        and     w13, w13, w10
        ldrb    w14, [x2, #\blsbs_off]
        add     w13, w13, w14
        str     w13, [x11, #\dst_off]
.endm

function ff_mlp_rematrix_channel_neon, export=1
        uxth    w6,  w6
        cbz     w6,  .Lrm_done

        ldr     w8,  [sp]                   // matrix_noise_shift
#if defined(__APPLE__)
        ldr     w9,  [sp, #4]               // access_unit_size_pow2
        ldr     w10, [sp, #8]               // mask
#else
        ldr     w9,  [sp, #8]               // access_unit_size_pow2
        ldr     w10, [sp, #16]              // mask
#endif

        uxtw    x5,  w5
        add     x11, x0, x5, lsl #2         // &samples[0][dest_ch]

        // Load and mask coeffs[0..maxchan] so lanes > maxchan are strictly zero
        movrel  x12, mlp_lane_idx
        ldp     q20, q21, [x12]
        dup     v22.4s, w7                  // maxchan
        ldr     q16, [x1]
        cmhs    v20.4s, v22.4s, v20.4s
        and     v16.16b, v16.16b, v20.16b

        cbnz    w8,  .Lrm_shift

        dup     v18.4s, w10                 // mask
        cmp     w7,  #4
        b.lo    .Lrm_4_entry

        ldr     q17, [x1, #16]
        cmhs    v21.4s, v22.4s, v21.4s
        and     v17.16b, v17.16b, v21.16b

        cmp     w6,  #4
        b.lo    .Lrm_8_tail

        .balign 16
.Lrm_8_x4:
        ldp     q0, q1, [x0, #0]
        smull   v4.2d,  v0.2s, v16.2s
        smlal2  v4.2d,  v0.4s, v16.4s
        smlal   v4.2d,  v1.2s, v17.2s
        smlal2  v4.2d,  v1.4s, v17.4s

        ldp     q2, q3, [x0, #32]
        smull   v5.2d,  v2.2s, v16.2s
        smlal2  v5.2d,  v2.4s, v16.4s
        smlal   v5.2d,  v3.2s, v17.2s
        smlal2  v5.2d,  v3.4s, v17.4s

        ldp     q0, q1, [x0, #64]
        smull   v6.2d,  v0.2s, v16.2s
        smlal2  v6.2d,  v0.4s, v16.4s
        smlal   v6.2d,  v1.2s, v17.2s
        smlal2  v6.2d,  v1.4s, v17.4s

        ldp     q2, q3, [x0, #96]
        smull   v7.2d,  v2.2s, v16.2s
        smlal2  v7.2d,  v2.4s, v16.4s
        smlal   v7.2d,  v3.2s, v17.2s
        smlal2  v7.2d,  v3.4s, v17.4s

        addp    v4.2d,  v4.2d, v5.2d
        addp    v6.2d,  v6.2d, v7.2d
        shrn    v4.2s,  v4.2d, #14
        shrn2   v4.4s,  v6.2d, #14
        and     v4.16b, v4.16b, v18.16b

        ldrb    w14, [x2, #0]
        ldrb    w15, [x2, #8]
        ldrb    w16, [x2, #16]
        ldrb    w17, [x2, #24]
#if !HAVE_BIGENDIAN
        fmov    x12, d4
        mov     x13, v4.d[1]
        add     w14, w14, w12
        lsr     x12, x12, #32
        add     w15, w15, w12
        add     w16, w16, w13
        lsr     x13, x13, #32
        add     w17, w17, w13
#else
        umov    w12, v4.s[0]
        umov    w13, v4.s[1]
        add     w14, w14, w12
        add     w15, w15, w13
        umov    w12, v4.s[2]
        umov    w13, v4.s[3]
        add     w16, w16, w12
        add     w17, w17, w13
#endif
        str     w14, [x11, #0]
        str     w15, [x11, #32]
        str     w16, [x11, #64]
        str     w17, [x11, #96]

        add     x0,  x0,  #128
        add     x11, x11, #128
        add     x2,  x2,  #32
        subs    w6,  w6,  #4
        cmp     w6,  #4
        b.hs    .Lrm_8_x4
        cbz     w6,  .Lrm_done

        .balign 16
.Lrm_8_tail:
        ldp     q0, q1, [x0], #32
        smull   v4.2d,  v0.2s, v16.2s
        smlal2  v4.2d,  v0.4s, v16.4s
        smlal   v4.2d,  v1.2s, v17.2s
        smlal2  v4.2d,  v1.4s, v17.4s
        addp    d4,     v4.2d
        fmov    x12,    d4
        ldrb    w13,    [x2], #8
        asr     x12,    x12, #14
        and     w12,    w12, w10
        add     w12,    w12, w13
        str     w12,    [x11], #32
        subs    w6,     w6,  #1
        b.ne    .Lrm_8_tail
.Lrm_done:
        ret

.Lrm_4_entry:
        cmp     w6,  #4
        b.lo    .Lrm_4_tail

        .balign 16
.Lrm_4_x4:
        ldr     q0, [x0, #0]
        ldr     q1, [x0, #32]
        ldr     q2, [x0, #64]
        ldr     q3, [x0, #96]
        smull   v4.2d,  v0.2s, v16.2s
        smlal2  v4.2d,  v0.4s, v16.4s
        smull   v5.2d,  v1.2s, v16.2s
        smlal2  v5.2d,  v1.4s, v16.4s
        smull   v6.2d,  v2.2s, v16.2s
        smlal2  v6.2d,  v2.4s, v16.4s
        smull   v7.2d,  v3.2s, v16.2s
        smlal2  v7.2d,  v3.4s, v16.4s

        addp    v4.2d,  v4.2d, v5.2d
        addp    v6.2d,  v6.2d, v7.2d
        shrn    v4.2s,  v4.2d, #14
        shrn2   v4.4s,  v6.2d, #14
        and     v4.16b, v4.16b, v18.16b

        ldrb    w14, [x2, #0]
        ldrb    w15, [x2, #8]
        ldrb    w16, [x2, #16]
        ldrb    w17, [x2, #24]
#if !HAVE_BIGENDIAN
        fmov    x12, d4
        mov     x13, v4.d[1]
        add     w14, w14, w12
        lsr     x12, x12, #32
        add     w15, w15, w12
        add     w16, w16, w13
        lsr     x13, x13, #32
        add     w17, w17, w13
#else
        umov    w12, v4.s[0]
        umov    w13, v4.s[1]
        add     w14, w14, w12
        add     w15, w15, w13
        umov    w12, v4.s[2]
        umov    w13, v4.s[3]
        add     w16, w16, w12
        add     w17, w17, w13
#endif
        str     w14, [x11, #0]
        str     w15, [x11, #32]
        str     w16, [x11, #64]
        str     w17, [x11, #96]

        add     x0,  x0,  #128
        add     x11, x11, #128
        add     x2,  x2,  #32
        subs    w6,  w6,  #4
        cmp     w6,  #4
        b.hs    .Lrm_4_x4
        cbz     w6,  .Lrm_done

        .balign 16
.Lrm_4_tail:
        ldr     q0, [x0], #32
        smull   v4.2d,  v0.2s, v16.2s
        smlal2  v4.2d,  v0.4s, v16.4s
        addp    d4,     v4.2d
        fmov    x12,    d4
        ldrb    w13,    [x2], #8
        asr     x12,    x12, #14
        and     w12,    w12, w10
        add     w12,    w12, w13
        str     w12,    [x11], #32
        subs    w6,     w6,  #1
        b.ne    .Lrm_4_tail
        ret

.Lrm_shift:
        add     w8,  w8,  #7                // shift = matrix_noise_shift + 7
        sub     w9,  w9,  #1                // ausp_mask = access_unit_size_pow2 - 1
        add     w12, w4,  w4
        add     w12, w12, #1                // index2 = 2 * index + 1

        cmp     w7,  #4
        b.lo    .Lrm_s4_entry

        ldr     q17, [x1, #16]
        cmhs    v21.4s, v22.4s, v21.4s
        and     v17.16b, v17.16b, v21.16b

        cmp     w6,  #4
        b.lo    .Lrm_s8_tail

        .balign 16
.Lrm_s8_x4:
        ldp     q0, q1, [x0, #0]
        smull   v4.2d,  v0.2s, v16.2s
        smlal2  v4.2d,  v0.4s, v16.4s
        smlal   v4.2d,  v1.2s, v17.2s
        smlal2  v4.2d,  v1.4s, v17.4s

        ldp     q2, q3, [x0, #32]
        smull   v5.2d,  v2.2s, v16.2s
        smlal2  v5.2d,  v2.4s, v16.4s
        smlal   v5.2d,  v3.2s, v17.2s
        smlal2  v5.2d,  v3.4s, v17.4s

        ldp     q0, q1, [x0, #64]
        smull   v6.2d,  v0.2s, v16.2s
        smlal2  v6.2d,  v0.4s, v16.4s
        smlal   v6.2d,  v1.2s, v17.2s
        smlal2  v6.2d,  v1.4s, v17.4s

        ldp     q2, q3, [x0, #96]
        smull   v7.2d,  v2.2s, v16.2s
        smlal2  v7.2d,  v2.4s, v16.4s
        smlal   v7.2d,  v3.2s, v17.2s
        smlal2  v7.2d,  v3.4s, v17.4s

        addp    v4.2d,  v4.2d, v5.2d
        addp    v6.2d,  v6.2d, v7.2d

        REMATRIX_NOISE_STEP 4, 0,  0,  0
        REMATRIX_NOISE_STEP 4, 1,  8, 32
        REMATRIX_NOISE_STEP 6, 0, 16, 64
        REMATRIX_NOISE_STEP 6, 1, 24, 96

        add     x0,  x0,  #128
        add     x11, x11, #128
        add     x2,  x2,  #32
        subs    w6,  w6,  #4
        cmp     w6,  #4
        b.hs    .Lrm_s8_x4
        cbz     w6,  .Lrm_done

        .balign 16
.Lrm_s8_tail:
        ldp     q0, q1, [x0], #32
        smull   v4.2d,  v0.2s, v16.2s
        smlal2  v4.2d,  v0.4s, v16.4s
        smlal   v4.2d,  v1.2s, v17.2s
        smlal2  v4.2d,  v1.4s, v17.4s
        addp    d4,     v4.2d
        REMATRIX_NOISE_STEP 4, 0, 0, 0
        add     x2,  x2,  #8
        add     x11, x11, #32
        subs    w6,  w6,  #1
        b.ne    .Lrm_s8_tail
        ret

.Lrm_s4_entry:
        cmp     w6,  #4
        b.lo    .Lrm_s4_tail

        .balign 16
.Lrm_s4_x4:
        ldr     q0, [x0, #0]
        ldr     q1, [x0, #32]
        ldr     q2, [x0, #64]
        ldr     q3, [x0, #96]
        smull   v4.2d,  v0.2s, v16.2s
        smlal2  v4.2d,  v0.4s, v16.4s
        smull   v5.2d,  v1.2s, v16.2s
        smlal2  v5.2d,  v1.4s, v16.4s
        smull   v6.2d,  v2.2s, v16.2s
        smlal2  v6.2d,  v2.4s, v16.4s
        smull   v7.2d,  v3.2s, v16.2s
        smlal2  v7.2d,  v3.4s, v16.4s

        addp    v4.2d,  v4.2d, v5.2d
        addp    v6.2d,  v6.2d, v7.2d

        REMATRIX_NOISE_STEP 4, 0,  0,  0
        REMATRIX_NOISE_STEP 4, 1,  8, 32
        REMATRIX_NOISE_STEP 6, 0, 16, 64
        REMATRIX_NOISE_STEP 6, 1, 24, 96

        add     x0,  x0,  #128
        add     x11, x11, #128
        add     x2,  x2,  #32
        subs    w6,  w6,  #4
        cmp     w6,  #4
        b.hs    .Lrm_s4_x4
        cbz     w6,  .Lrm_done

        .balign 16
.Lrm_s4_tail:
        ldr     q0, [x0], #32
        smull   v4.2d,  v0.2s, v16.2s
        smlal2  v4.2d,  v0.4s, v16.4s
        addp    d4,     v4.2d
        REMATRIX_NOISE_STEP 4, 0, 0, 0
        add     x2,  x2,  #8
        add     x11, x11, #32
        subs    w6,  w6,  #1
        b.ne    .Lrm_s4_tail
        ret
endfunc

//-----------------------------------------------------------------------------
// int32_t ff_mlp_pack_output_<ch>ch_<fmt>_neon(
//     int32_t lossless_check_data, uint16_t blockpos,
//     int32_t (*sample_buffer)[8], void *data,
//     uint8_t *ch_assign, int8_t *output_shift,
//     uint8_t max_matrix_channel, int is32)
//-----------------------------------------------------------------------------
.macro MLP_PACK_OUTPUT_NEON ch, is32, fmt
function ff_mlp_pack_output_\ch\()ch_\fmt\()_neon, export=1
        uxth    w1,  w1
        cbz     w1,  99f

        movrel  x8,  mlp_pack_consts
        ldp     q16, q17, [x8]
        ldr     q18, [x8, #32]

        ldr     d20, [x4]                   // ch_assign[0..7]
        shl     v21.8b, v20.8b, #2          // ch_assign[k] * 4
        tbl     v24.16b, {v21.16b}, v16.16b
        add     v24.16b, v24.16b, v18.16b   // perm byte indices ch 0..3
    .if \ch > 2
        tbl     v25.16b, {v21.16b}, v17.16b
        add     v25.16b, v25.16b, v18.16b   // perm byte indices ch 4..7
    .endif

        ldr     d22, [x5]                   // output_shift[0..7]
        tbl     v22.8b, {v22.16b}, v20.8b   // output_shift[ch_assign[0..7]]
        sxtl    v22.8h, v22.8b
        sxtl    v26.4s, v22.4h
    .if \ch > 2
        sxtl2   v27.4s, v22.8h
    .endif
    .if \is32
        movi    v23.4s, #8
        add     v26.4s, v26.4s, v23.4s
      .if \ch > 2
        add     v27.4s, v27.4s, v23.4s
      .endif
    .endif

        uxtl    v20.8h, v20.8b
        uxtl    v28.4s, v20.4h              // mat_ch[0..3]
    .if \ch > 2
        uxtl2   v29.4s, v20.8h              // mat_ch[4..7]
    .endif

        movi    v30.16b, #0                 // v_check_lo = 0
    .if \ch > 2
        movi    v31.16b, #0                 // v_check_hi = 0
    .endif

        cmp     w1,  #2
        b.lt    2f

        .balign 16
1:
        ldp     q0, q1, [x2], #32
        ldp     q2, q3, [x2], #32
        tbl     v4.16b, {v0.16b, v1.16b}, v24.16b
        tbl     v6.16b, {v2.16b, v3.16b}, v24.16b
        sshl    v4.4s,  v4.4s,  v26.4s
        sshl    v6.4s,  v6.4s,  v26.4s
        eor     v30.16b, v30.16b, v4.16b
        eor     v30.16b, v30.16b, v6.16b
    .if \ch > 2
        tbl     v5.16b, {v0.16b, v1.16b}, v25.16b
        tbl     v7.16b, {v2.16b, v3.16b}, v25.16b
        sshl    v5.4s,  v5.4s,  v27.4s
        sshl    v7.4s,  v7.4s,  v27.4s
        eor     v31.16b, v31.16b, v5.16b
        eor     v31.16b, v31.16b, v7.16b
    .endif

    .if \ch == 8
      .if \is32
        stp     q4, q5, [x3], #32
        stp     q6, q7, [x3], #32
      .else
        shrn    v4.4h,  v4.4s,  #8
        shrn2   v4.8h,  v5.4s,  #8
        shrn    v6.4h,  v6.4s,  #8
        shrn2   v6.8h,  v7.4s,  #8
        stp     q4, q6, [x3], #32
      .endif
    .elseif \ch == 6
      .if \is32
        str     q4, [x3, #0]
        str     d5, [x3, #16]
        str     q6, [x3, #24]
        str     d7, [x3, #40]
        add     x3, x3, #48
      .else
        shrn    v4.4h,  v4.4s,  #8
        shrn2   v4.8h,  v5.4s,  #8
        shrn    v6.4h,  v6.4s,  #8
        shrn2   v6.8h,  v7.4s,  #8
        str     d4, [x3, #0]
        umov    w9, v4.s[2]
        str     w9, [x3, #8]
        str     d6, [x3, #12]
        umov    w10, v6.s[2]
        str     w10, [x3, #20]
        add     x3, x3, #24
      .endif
    .else // \ch == 2
      .if \is32
        zip1    v4.2d,  v4.2d,  v6.2d
        str     q4, [x3], #16
      .else
        shrn    v4.4h,  v4.4s,  #8
        shrn    v6.4h,  v6.4s,  #8
        trn1    v4.2s,  v4.2s,  v6.2s
        str     d4, [x3], #8
      .endif
    .endif
        subs    w1, w1, #2
        cmp     w1, #2
        b.ge    1b
        cbz     w1, 3f

2:
        ldp     q0, q1, [x2], #32
        tbl     v4.16b, {v0.16b, v1.16b}, v24.16b
        sshl    v4.4s,  v4.4s,  v26.4s
        eor     v30.16b, v30.16b, v4.16b
    .if \ch > 2
        tbl     v5.16b, {v0.16b, v1.16b}, v25.16b
        sshl    v5.4s,  v5.4s,  v27.4s
        eor     v31.16b, v31.16b, v5.16b
    .endif
    .if \ch == 8
      .if \is32
        stp     q4, q5, [x3], #32
      .else
        shrn    v4.4h,  v4.4s,  #8
        shrn2   v4.8h,  v5.4s,  #8
        str     q4, [x3], #16
      .endif
    .elseif \ch == 6
      .if \is32
        str     q4, [x3, #0]
        str     d5, [x3, #16]
      .else
        shrn    v4.4h,  v4.4s,  #8
        shrn2   v4.8h,  v5.4s,  #8
        str     d4, [x3, #0]
        umov    w9, v4.s[2]
        str     w9, [x3, #8]
      .endif
    .else // \ch == 2
      .if \is32
        str     d4, [x3]
      .else
        shrn    v4.4h,  v4.4s,  #8
        str     s4, [x3]
      .endif
    .endif

3:
    .if \is32
        ushr    v30.4s, v30.4s, #8
      .if \ch > 2
        ushr    v31.4s, v31.4s, #8
      .endif
    .else
        movi    v0.4s,  #0xff, lsl #24
        bic     v30.16b, v30.16b, v0.16b
      .if \ch > 2
        bic     v31.16b, v31.16b, v0.16b
      .endif
    .endif
    .if \ch == 6
        mov     v31.d[1], xzr
    .elseif \ch == 2
        mov     v30.d[1], xzr
    .endif
        ushl    v30.4s, v30.4s, v28.4s
    .if \ch > 2
        ushl    v31.4s, v31.4s, v29.4s
        eor     v30.16b, v30.16b, v31.16b
        ext     v0.16b, v30.16b, v30.16b, #8
        eor     v30.16b, v30.16b, v0.16b
    .endif
        umov    w9,  v30.s[0]
        umov    w10, v30.s[1]
        eor     w9,  w9,  w10
        eor     w0,  w0,  w9
99:
        ret
endfunc
.endm

MLP_PACK_OUTPUT_NEON 8, 1, s32
MLP_PACK_OUTPUT_NEON 6, 1, s32
MLP_PACK_OUTPUT_NEON 2, 1, s32
MLP_PACK_OUTPUT_NEON 8, 0, s16
MLP_PACK_OUTPUT_NEON 6, 0, s16
MLP_PACK_OUTPUT_NEON 2, 0, s16

//-----------------------------------------------------------------------------
// 64-bit cached AArch64 Huffman + LSB block decoder (zero-bypass fast path)
// int ff_mlp_read_huff_channels_aarch64(const uint8_t *buf,
//                                       int *bitpos_ptr,
//                                       int safe_bit_limit,
//                                       const MLPHuffChParam *ch_params,
//                                       int nch,
//                                       int blocksize,
//                                       int32_t *dst_row)
//
// Specialized register-resident fast paths for nch == 4, 2, 1 (covering >99%
// of TrueHD 7.1/5.1/1.0 and MLP 2.0 blocks) plus generic 1..8 channel path.
// Uses parallel ldrb(len)/ldrsb(sym) for 7-cycle bitbuf critical path and
// per-channel (9 + lsb_bits) refill threshold to minimize refill frequency.
//-----------------------------------------------------------------------------
#if !HAVE_BIGENDIAN
.macro HUFF_DEC_CH_FAST vlc_x, pack_x, pack_w, res_w, invalid_lbl
        ubfx    x16, \pack_x, #32, #8       // lsb_bits (0..24)
        add     x17, x16, #9                // need = 9 + lsb_bits (<= 33)
        cmp     x9,  x17
        b.hs    1f
        lsr     x15, x10, #3
        ldr     x8,  [x0, x15]
        rev     x8,  x8
        and     x15, x10, #7
        lsl     x8,  x8,  x15
        sub     x9,  x7,  x15
1:
        lsr     x15, x8,  #55               // top 9 bits (0..511)
        ldrb    w17, [\vlc_x, x15]          // len (1..9) from [0..511], zero-extended directly
        add     x15, \vlc_x, x15
        ldrsb   \res_w, [x15, #512]         // sym (0..17 or -1) from [512..1023], off critical path
        lsl     x15, x8,  x17               // bitbuf << len -> LSBs at MSB
        add     x17, x17, x16               // tot = len + lsb_bits
        lsl     x8,  x8,  x17               // advance bitbuf (7-cycle critical path!)
        tbnz    \res_w, #31, \invalid_lbl   // before advancing bitpos for exact rollback
        add     x10, x10, x17               // advance bitpos
        sub     x9,  x9,  x17               // advance bits_left
        ubfx    x17, \pack_x, #40, #8       // rshift = 63 - lsb_bits
        lsr     x15, x15, #1
        lsr     x15, x15, x17               // lsb
        lsl     \res_w, \res_w, w16         // sym << lsb_bits
        add     \res_w, \res_w, w15         // + lsb
        add     \res_w, \res_w, \pack_w     // + sign_huff_offset
        ubfx    x17, \pack_x, #48, #8       // qstep
        lsl     \res_w, \res_w, w17         // << qstep
.endm
#endif

function ff_mlp_read_huff_channels_aarch64, export=1
        cmp     w5, #0
        b.le    .Lrh_ret_zero
        cmp     w4, #0
        b.le    .Lrh_ret_all

#if !HAVE_BIGENDIAN
        cmp     w4, #2
        b.eq    .Lrh2_check
        cmp     w4, #4
        b.eq    .Lrh4_check
        cmp     w4, #1
        b.eq    .Lrh1_check
        b       .Lrh_generic

        // ---- Fast path: nch == 1 (all params in caller-saved regs) ----
.Lrh1_check:
        ldp     x13, x14, [x3]              // vlc0, packed0
        cbz     x13, .Lrh_generic
        mov     w4,  w5                     // orig_blocksize
        ldr     w10, [x1]                   // bitpos
        mov     x8,  #0                     // bitbuf
        mov     x9,  #0                     // bits_left
        mov     x7,  #64
        .balign 16
.Lrh1_loop:
        cmp     w10, w2
        b.ge    .Lrh1_done
        mov     w3,  w10                    // saved_bitpos
        HUFF_DEC_CH_FAST x13, x14, w14, w11, .Lrh1_invalid
        cmp     w10, w2
        b.gt    .Lrh1_rollback
        str     w11, [x6], #32
        subs    w5,  w5,  #1
        b.gt    .Lrh1_loop
.Lrh1_done:
        str     w10, [x1]
        sub     w0,  w4,  w5
        ret
.Lrh1_invalid:
        add     w15, w10, #9
        cmp     w15, w2
        b.gt    .Lrh1_rollback
        mov     w0,  #-1
        ret
.Lrh1_rollback:
        mov     w10, w3
        b       .Lrh1_done

        // ---- Fast path: nch == 2 (zero ch_params loads, per-ch refill) ----
.Lrh2_check:
        ldp     x13, x14, [x3, #0]          // ch0: vlc0, packed0
        ldp     x15, x16, [x3, #16]         // ch1: vlc1, packed1
        cbz     x13, .Lrh_generic
        cbz     x15, .Lrh_generic

        stp     x19, x20, [sp, #-32]!
        stp     x21, x22, [sp, #16]
        mov     x19, x13                    // vlc0
        mov     x20, x14                    // packed0
        mov     x21, x15                    // vlc1
        mov     x22, x16                    // packed1
        mov     w4,  w5                     // orig_blocksize
        ldr     w10, [x1]                   // bitpos
        mov     x8,  #0
        mov     x9,  #0
        mov     x7,  #64
        .balign 16
.Lrh2_loop:
        cmp     w10, w2
        b.ge    .Lrh2_done
        mov     w3,  w10                    // saved_bitpos
        HUFF_DEC_CH_FAST x19, x20, w20, w11, .Lrh2_invalid
        HUFF_DEC_CH_FAST x21, x22, w22, w12, .Lrh2_invalid
        cmp     w10, w2
        b.gt    .Lrh2_rollback
        stp     w11, w12, [x6], #32
        subs    w5,  w5,  #1
        b.gt    .Lrh2_loop
.Lrh2_done:
        str     w10, [x1]
        sub     w0,  w4,  w5
        ldp     x21, x22, [sp, #16]
        ldp     x19, x20, [sp], #32
        ret
.Lrh2_invalid:
        add     w15, w10, #9
        cmp     w15, w2
        b.gt    .Lrh2_rollback
        mov     w0,  #-1
        ldp     x21, x22, [sp, #16]
        ldp     x19, x20, [sp], #32
        ret
.Lrh2_rollback:
        mov     w10, w3
        b       .Lrh2_done

        // ---- Fast path: nch == 4 (all 4 ch params in regs, per-ch refill) ----
.Lrh4_check:
        ldp     x11, x12, [x3, #0]
        ldp     x13, x14, [x3, #16]
        cbz     x11, .Lrh_generic
        cbz     x13, .Lrh_generic
        ldp     x15, x16, [x3, #32]
        ldr     x17, [x3, #48]
        cbz     x15, .Lrh_generic
        cbz     x17, .Lrh_generic

        stp     x19, x20, [sp, #-64]!
        stp     x21, x22, [sp, #16]
        stp     x23, x24, [sp, #32]
        stp     x25, x26, [sp, #48]

        mov     x19, x11                    // vlc0
        mov     x20, x12                    // packed0
        mov     x21, x13                    // vlc1
        mov     x22, x14                    // packed1
        mov     x23, x15                    // vlc2
        mov     x24, x16                    // packed2
        mov     x25, x17                    // vlc3
        ldr     x26, [x3, #56]              // packed3

        mov     w4,  w5                     // orig_blocksize
        ldr     w10, [x1]                   // bitpos
        mov     x8,  #0
        mov     x9,  #0
        mov     x7,  #64
        .balign 16
.Lrh4_loop:
        cmp     w10, w2
        b.ge    .Lrh4_done
        mov     w3,  w10                    // saved_bitpos
        HUFF_DEC_CH_FAST x19, x20, w20, w11, .Lrh4_invalid
        HUFF_DEC_CH_FAST x21, x22, w22, w12, .Lrh4_invalid
        HUFF_DEC_CH_FAST x23, x24, w24, w13, .Lrh4_invalid
        HUFF_DEC_CH_FAST x25, x26, w26, w14, .Lrh4_invalid
        cmp     w10, w2
        b.gt    .Lrh4_rollback
        stp     w11, w12, [x6]
        stp     w13, w14, [x6, #8]
        add     x6,  x6,  #32
        subs    w5,  w5,  #1
        b.gt    .Lrh4_loop
.Lrh4_done:
        str     w10, [x1]
        sub     w0,  w4,  w5
        ldp     x25, x26, [sp, #48]
        ldp     x23, x24, [sp, #32]
        ldp     x21, x22, [sp, #16]
        ldp     x19, x20, [sp], #64
        ret
.Lrh4_invalid:
        add     w15, w10, #9
        cmp     w15, w2
        b.gt    .Lrh4_rollback
        mov     w0,  #-1
        ldp     x25, x26, [sp, #48]
        ldp     x23, x24, [sp, #32]
        ldp     x21, x22, [sp, #16]
        ldp     x19, x20, [sp], #64
        ret
.Lrh4_rollback:
        mov     w10, w3
        b       .Lrh4_done
#endif // !HAVE_BIGENDIAN

        // ---- Generic path: arbitrary nch (1..8), codebook 0..3, any lsb_bits ----
.Lrh_generic:
        stp     x19, x20, [sp, #-32]!
        str     x21, [sp, #16]

        uxtw    x7,  w4
        add     x7,  x3, x7, lsl #4         // ch_end = ch_params + nch * 16
        mov     w4,  w5                     // orig_blocksize

        // Compute max_ch_bits = max_c((vlc_tab ? 9 : 0) + lsb_bits) <= 33
        mov     x19, #0
        mov     x11, x3
.Lrh_scan_ch:
        ldr     x13, [x11]
        ldrb    w15, [x11, #12]
        mov     w16, #0
        cbz     x13, 1f
        mov     w16, #9
1:
        add     x16, x16, x15
        cmp     x16, x19
        csel    x19, x16, x19, hi
        add     x11, x11, #16
        cmp     x11, x7
        b.lo    .Lrh_scan_ch

        ldr     w10, [x1]                   // bitpos
        mov     x8,  #0                     // bitbuf
        mov     x9,  #0                     // bits_left
        mov     x20, #64

        .balign 16
.Lrh_sample_loop:
        cmp     w10, w2
        b.ge    .Lrh_done
        mov     w21, w10                    // saved_bitpos for rollback
        mov     x11, x3
        mov     x12, x6

        .balign 16
.Lrh_ch_loop:
        cmp     x9,  x19
        b.hs    .Lrh_have_bits
        lsr     x16, x10, #3
        ldr     x8,  [x0, x16]
#if !HAVE_BIGENDIAN
        rev     x8,  x8
#endif
        and     x16, x10, #7
        lsl     x8,  x8,  x16
        sub     x9,  x20, x16

.Lrh_have_bits:
#if !HAVE_BIGENDIAN
        ldp     x13, x14, [x11], #16
        ubfx    x15, x14, #32, #8
        cbz     x13, .Lrh_no_vlc

        lsr     x16, x8,  #55
        ldrb    w17, [x13, x16]             // len (1..9) from [0..511]
        add     x16, x13, x16
        ldrsb   w13, [x16, #512]            // sym (0..17 or -1) from [512..1023]
        lsl     x16, x8,  x17               // bitbuf << len
        add     x17, x17, x15               // total_bits = len + lsb_bits
        lsl     x8,  x8,  x17               // advance bitbuf (7-cycle critical path!)
        tbnz    w13, #31, .Lrh_invalid
        add     x10, x10, x17
        sub     x9,  x9,  x17

        ubfx    x17, x14, #40, #8
        lsr     x16, x16, #1
        lsr     x16, x16, x17
        lsl     w13, w13, w15
        add     w13, w13, w16
        add     w13, w13, w14
        ubfx    x17, x14, #48, #8
        lsl     w13, w13, w17
        str     w13, [x12], #4
#else
        ldr     x13, [x11, #0]
        ldrb    w15, [x11, #12]
        cbz     x13, .Lrh_no_vlc

        lsr     x16, x8,  #55
        ldrb    w17, [x13, x16]
        add     x16, x13, x16
        ldrsb   w13, [x16, #512]
        lsl     x16, x8,  x17
        add     x17, x17, x15
        lsl     x8,  x8,  x17
        tbnz    w13, #31, .Lrh_invalid
        add     x10, x10, x17
        sub     x9,  x9,  x17

        ldrb    w17, [x11, #13]
        lsr     x16, x16, #1
        lsr     x16, x16, x17
        lsl     w13, w13, w15
        add     w13, w13, w16
        ldr     w14, [x11, #8]
        add     w13, w13, w14
        ldrb    w17, [x11, #14]
        lsl     w13, w13, w17
        str     w13, [x12], #4
        add     x11, x11, #16
#endif

        cmp     x11, x7
        b.lo    .Lrh_ch_loop

        cmp     w10, w2
        b.gt    .Lrh_rollback
        add     x6,  x6,  #32
        subs    w5,  w5,  #1
        b.gt    .Lrh_sample_loop
        b       .Lrh_done

.Lrh_no_vlc:
        mov     x16, x8
        lsl     x8,  x8,  x15
        add     x10, x10, x15
        sub     x9,  x9,  x15

#if !HAVE_BIGENDIAN
        ubfx    x17, x14, #40, #8
        lsr     x16, x16, #1
        lsr     x16, x16, x17
        add     w16, w16, w14
        ubfx    x17, x14, #48, #8
        lsl     w16, w16, w17
        str     w16, [x12], #4
#else
        ldrb    w17, [x11, #13]
        lsr     x16, x16, #1
        lsr     x16, x16, x17
        ldr     w14, [x11, #8]
        add     w16, w16, w14
        ldrb    w17, [x11, #14]
        lsl     w16, w16, w17
        str     w16, [x12], #4
        add     x11, x11, #16
#endif

        cmp     x11, x7
        b.lo    .Lrh_ch_loop

        cmp     w10, w2
        b.gt    .Lrh_rollback
        add     x6,  x6,  #32
        subs    w5,  w5,  #1
        b.gt    .Lrh_sample_loop

.Lrh_done:
        str     w10, [x1]
        sub     w0,  w4,  w5
        ldr     x21, [sp, #16]
        ldp     x19, x20, [sp], #32
        ret

.Lrh_invalid:
        add     w16, w10, #9
        cmp     w16, w2
        b.gt    .Lrh_rollback
        mov     w0,  #-1
        ldr     x21, [sp, #16]
        ldp     x19, x20, [sp], #32
        ret

.Lrh_rollback:
        mov     w10, w21
        b       .Lrh_done

.Lrh_ret_all:
        mov     w0,  w5
        ret

.Lrh_ret_zero:
        mov     w0,  #0
        ret
endfunc
