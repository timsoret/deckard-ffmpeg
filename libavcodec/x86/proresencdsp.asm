;******************************************************************************
;* Apple ProRes encoder x86-64 AVX2 DSP kernels
;*
;* Copyright (c) 2026 Deckard Player contributors
;*
;* This file is part of FFmpeg.
;*
;* FFmpeg is free software; you can redistribute it and/or
;* modify it under the terms of the GNU Lesser General Public
;* License as published by the Free Software Foundation; either
;* version 2.1 of the License, or (at your option) any later version.
;*
;* FFmpeg is distributed in the hope that it will be useful,
;* but WITHOUT ANY WARRANTY; without even the implied warranty of
;* MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
;* Lesser General Public License for more details.
;*
;* You should have received a copy of the GNU Lesser General Public
;* License along with FFmpeg; if not, write to the Free Software
;* Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA
;******************************************************************************

%include "libavutil/x86/x86util.asm"

%if ARCH_X86_64 && HAVE_AVX2_EXTERNAL

SECTION_RODATA 32

pr_pw_1:       times 16 dw 1
pr_c_y2:       times 8 dw    4433,  10703
pr_c_y6:       times 8 dw  -10704,   4433
pr_c_y7_ab:    times 8 dw  -11363,   9633
pr_c_y7_cd:    times 8 dw   -6436,   2260
pr_c_y5_ab:    times 8 dw    9633,   2261
pr_c_y5_cd:    times 8 dw  -11362,   6437
pr_c_y3_ab:    times 8 dw   -6436, -11362
pr_c_y3_cd:    times 8 dw   -2259,   9633
pr_c_y1_ab:    times 8 dw    2260,   6437
pr_c_y1_cd:    times 8 dw    9633,  11363
pr_pd_rnd2:    times 8 dd 2
pr_pd_rnd12:   times 8 dd 2048
pr_pd_rnd15:   times 8 dd 16384

SECTION .text

%macro TRANSPOSE8x8W_REG 12
    vpunpcklwd   %9,  %1,  %2
    vpunpckhwd   %10, %1,  %2
    vpunpcklwd   %11, %3,  %4
    vpunpckhwd   %12, %3,  %4
    vpunpcklwd   %1,  %5,  %6
    vpunpckhwd   %2,  %5,  %6
    vpunpcklwd   %3,  %7,  %8
    vpunpckhwd   %4,  %7,  %8

    vpunpckldq   %5,  %9,  %11
    vpunpckhdq   %6,  %9,  %11
    vpunpckldq   %7,  %10, %12
    vpunpckhdq   %8,  %10, %12
    vpunpckldq   %9,  %1,  %3
    vpunpckhdq   %10, %1,  %3
    vpunpckldq   %11, %2,  %4
    vpunpckhdq   %12, %2,  %4

    vpunpcklqdq  %1,  %5,  %9
    vpunpckhqdq  %2,  %5,  %9
    vpunpcklqdq  %3,  %6,  %10
    vpunpckhqdq  %4,  %6,  %10
    vpunpcklqdq  %5,  %7,  %11
    vpunpckhqdq  %6,  %7,  %11
    vpunpcklqdq  %7,  %8,  %12
    vpunpckhqdq  %8,  %8,  %12
%endmacro

%macro STORE_PAIR_ROW 2 ; reg_idx, row_offset_bytes
    vmovdqu      [blk0q + %2], xm%1
    vextracti128 [blk1q + %2], m%1, 1
%endmacro

;------------------------------------------------------------------------------
; void ff_prores_fdct_get2_avx2(const uint16_t *src0, const uint16_t *src1,
;                               ptrdiff_t linesize, int16_t *blk0, int16_t *blk1)
;------------------------------------------------------------------------------
INIT_YMM avx2
cglobal prores_fdct_get2, 5, 6, 16, src0, src1, linesize, blk0, blk1, l3
    lea          l3q, [linesizeq * 3]

    vmovdqu      xm0, [src0q]
    vinserti128  m0,  m0, [src1q], 1
    vmovdqu      xm1, [src0q + linesizeq]
    vinserti128  m1,  m1, [src1q + linesizeq], 1
    vmovdqu      xm2, [src0q + linesizeq * 2]
    vinserti128  m2,  m2, [src1q + linesizeq * 2], 1
    vmovdqu      xm3, [src0q + l3q]
    vinserti128  m3,  m3, [src1q + l3q], 1

    lea          src0q, [src0q + linesizeq * 4]
    lea          src1q, [src1q + linesizeq * 4]

    vmovdqu      xm4, [src0q]
    vinserti128  m4,  m4, [src1q], 1
    vmovdqu      xm5, [src0q + linesizeq]
    vinserti128  m5,  m5, [src1q + linesizeq], 1
    vmovdqu      xm6, [src0q + linesizeq * 2]
    vinserti128  m6,  m6, [src1q + linesizeq * 2], 1
    vmovdqu      xm7, [src0q + l3q]
    vinserti128  m7,  m7, [src1q + l3q], 1

    ; In-lane 8x8 transpose of both blocks simultaneously
    TRANSPOSE8x8W_REG m0, m1, m2, m3, m4, m5, m6, m7, m8, m9, m10, m11

    ; -------- Pass 1 (2 blocks in parallel, zero spills) --------
    vpsubw       m8,  m3, m4             ; a
    vpsubw       m9,  m2, m5             ; b
    vpsubw       m10, m1, m6             ; c
    vpsubw       m11, m0, m7             ; d

    vpaddw       m0,  m0, m7             ; t0
    vpaddw       m1,  m1, m6             ; t1
    vpaddw       m2,  m2, m5             ; t2
    vpaddw       m3,  m3, m4             ; t3

    vpaddw       m4,  m0, m3             ; t10
    vpsubw       m0,  m0, m3             ; t13
    vpaddw       m5,  m1, m2             ; t11
    vpsubw       m1,  m1, m2             ; t12

    vpunpcklwd   m2,  m1, m0             ; t12_13_lo
    vpunpckhwd   m3,  m1, m0             ; t12_13_hi

    vpaddw       m0,  m4, m5
    vpsubw       m4,  m4, m5
    vpsllw       m0,  m0, 1              ; y0
    vpsllw       m4,  m4, 1              ; y4

    vmovdqa      m15, [pr_pd_rnd12]

    ; y6 -> m6
    vpmaddwd     m1,  m2, [pr_c_y6]
    vpmaddwd     m5,  m3, [pr_c_y6]
    vpaddd       m1,  m1, m15
    vpaddd       m5,  m5, m15
    vpsrad       m1,  m1, 12
    vpsrad       m5,  m5, 12
    vpackssdw    m6,  m1, m5             ; y6

    ; y2 -> m2
    vpmaddwd     m1,  m2, [pr_c_y2]
    vpmaddwd     m5,  m3, [pr_c_y2]
    vpaddd       m1,  m1, m15
    vpaddd       m5,  m5, m15
    vpsrad       m1,  m1, 12
    vpsrad       m5,  m5, 12
    vpackssdw    m2,  m1, m5             ; y2

    ; Pack odd pairs: m12=ab_lo, m13=ab_hi, m14=cd_lo, m11=cd_hi
    vpunpcklwd   m12, m8,  m9
    vpunpckhwd   m13, m8,  m9
    vpunpcklwd   m14, m10, m11
    vpunpckhwd   m11, m10, m11

    ; y7 -> m7
    vpmaddwd     m8,  m12, [pr_c_y7_ab]
    vpmaddwd     m9,  m14, [pr_c_y7_cd]
    vpaddd       m8,  m8,  m9
    vpaddd       m8,  m8,  m15
    vpsrad       m8,  m8,  12
    vpmaddwd     m9,  m13, [pr_c_y7_ab]
    vpmaddwd     m10, m11, [pr_c_y7_cd]
    vpaddd       m9,  m9,  m10
    vpaddd       m9,  m9,  m15
    vpsrad       m9,  m9,  12
    vpackssdw    m7,  m8,  m9

    ; y5 -> m5
    vpmaddwd     m8,  m12, [pr_c_y5_ab]
    vpmaddwd     m9,  m14, [pr_c_y5_cd]
    vpaddd       m8,  m8,  m9
    vpaddd       m8,  m8,  m15
    vpsrad       m8,  m8,  12
    vpmaddwd     m9,  m13, [pr_c_y5_ab]
    vpmaddwd     m10, m11, [pr_c_y5_cd]
    vpaddd       m9,  m9,  m10
    vpaddd       m9,  m9,  m15
    vpsrad       m9,  m9,  12
    vpackssdw    m5,  m8,  m9

    ; y3 -> m3
    vpmaddwd     m8,  m12, [pr_c_y3_ab]
    vpmaddwd     m9,  m14, [pr_c_y3_cd]
    vpaddd       m8,  m8,  m9
    vpaddd       m8,  m8,  m15
    vpsrad       m8,  m8,  12
    vpmaddwd     m9,  m13, [pr_c_y3_ab]
    vpmaddwd     m10, m11, [pr_c_y3_cd]
    vpaddd       m9,  m9,  m10
    vpaddd       m9,  m9,  m15
    vpsrad       m9,  m9,  12
    vpackssdw    m3,  m8,  m9

    ; y1 -> m1
    vpmaddwd     m8,  m12, [pr_c_y1_ab]
    vpmaddwd     m9,  m14, [pr_c_y1_cd]
    vpaddd       m8,  m8,  m9
    vpaddd       m8,  m8,  m15
    vpsrad       m8,  m8,  12
    vpmaddwd     m9,  m13, [pr_c_y1_ab]
    vpmaddwd     m10, m11, [pr_c_y1_cd]
    vpaddd       m9,  m9,  m10
    vpaddd       m9,  m9,  m15
    vpsrad       m9,  m9,  12
    vpackssdw    m1,  m8,  m9

    ; -------- Transpose between passes --------
    TRANSPOSE8x8W_REG m0, m1, m2, m3, m4, m5, m6, m7, m8, m9, m10, m11

    ; -------- Pass 2: Even DC/Nyquist FIRST (m8..m15 all free, store y0/y4 directly) --------
    vmovdqa      m15, [pr_pw_1]
    vpunpcklwd   m8,  m0, m7
    vpunpckhwd   m9,  m0, m7
    vpmaddwd     m8,  m8, m15            ; (r0+r7)_lo
    vpmaddwd     m9,  m9, m15            ; (r0+r7)_hi

    vpunpcklwd   m10, m3, m4
    vpunpckhwd   m11, m3, m4
    vpmaddwd     m10, m10, m15           ; (r3+r4)_lo
    vpmaddwd     m11, m11, m15           ; (r3+r4)_hi
    vpaddd       m8,  m8,  m10           ; tmp10_lo
    vpaddd       m9,  m9,  m11           ; tmp10_hi

    vpunpcklwd   m10, m1, m6
    vpunpckhwd   m11, m1, m6
    vpmaddwd     m10, m10, m15           ; (r1+r6)_lo
    vpmaddwd     m11, m11, m15           ; (r1+r6)_hi

    vpunpcklwd   m12, m2, m5
    vpunpckhwd   m13, m2, m5
    vpmaddwd     m12, m12, m15           ; (r2+r5)_lo
    vpmaddwd     m13, m13, m15           ; (r2+r5)_hi
    vpaddd       m10, m10, m12           ; tmp11_lo
    vpaddd       m11, m11, m13           ; tmp11_hi

    vmovdqa      m15, [pr_pd_rnd2]
    vpaddd       m12, m8,  m10
    vpaddd       m13, m9,  m11
    vpaddd       m12, m12, m15
    vpaddd       m13, m13, m15
    vpsrad       m12, m12, 2
    vpsrad       m13, m13, 2
    vpackssdw    m12, m12, m13           ; y0
    STORE_PAIR_ROW 12, 0

    vpsubd       m8,  m8,  m10
    vpsubd       m9,  m9,  m11
    vpaddd       m8,  m8,  m15
    vpaddd       m9,  m9,  m15
    vpsrad       m8,  m8,  2
    vpsrad       m9,  m9,  2
    vpackssdw    m8,  m8,  m9            ; y4
    STORE_PAIR_ROW 8, 64

    ; Odd diffs into m8..m11
    vpsubw       m8,  m3, m4             ; a
    vpsubw       m9,  m2, m5             ; b
    vpsubw       m10, m1, m6             ; c
    vpsubw       m11, m0, m7             ; d

    ; Even AC diffs (overwrite m0,m1,m6,m7 — no longer needed!)
    vpsubw       m1,  m1, m2             ; d12
    vpsubw       m0,  m0, m3             ; d03
    vpsubw       m6,  m6, m5             ; d65
    vpsubw       m7,  m7, m4             ; d74

    vpunpcklwd   m2,  m1, m0             ; d12_03_lo
    vpunpckhwd   m3,  m1, m0             ; d12_03_hi
    vpunpcklwd   m4,  m6, m7             ; d65_74_lo
    vpunpckhwd   m5,  m6, m7             ; d65_74_hi

    vmovdqa      m15, [pr_pd_rnd15]

    ; y2 -> store row 2 (offset 32)
    vpmaddwd     m0,  m2, [pr_c_y2]
    vpmaddwd     m1,  m4, [pr_c_y2]
    vpaddd       m0,  m0, m1
    vpaddd       m0,  m0, m15
    vpsrad       m0,  m0, 15
    vpmaddwd     m6,  m3, [pr_c_y2]
    vpmaddwd     m7,  m5, [pr_c_y2]
    vpaddd       m6,  m6, m7
    vpaddd       m6,  m6, m15
    vpsrad       m6,  m6, 15
    vpackssdw    m0,  m0, m6
    STORE_PAIR_ROW 0, 32

    ; y6 -> store row 6 (offset 96)
    vpmaddwd     m0,  m2, [pr_c_y6]
    vpmaddwd     m1,  m4, [pr_c_y6]
    vpaddd       m0,  m0, m1
    vpaddd       m0,  m0, m15
    vpsrad       m0,  m0, 15
    vpmaddwd     m6,  m3, [pr_c_y6]
    vpmaddwd     m7,  m5, [pr_c_y6]
    vpaddd       m6,  m6, m7
    vpaddd       m6,  m6, m15
    vpsrad       m6,  m6, 15
    vpackssdw    m0,  m0, m6
    STORE_PAIR_ROW 0, 96

    ; Pack odd pairs: m12=ab_lo, m13=ab_hi, m14=cd_lo, m11=cd_hi
    vpunpcklwd   m12, m8,  m9
    vpunpckhwd   m13, m8,  m9
    vpunpcklwd   m14, m10, m11
    vpunpckhwd   m11, m10, m11

    ; y7 -> store row 7 (offset 112)
    vpmaddwd     m0,  m12, [pr_c_y7_ab]
    vpmaddwd     m1,  m14, [pr_c_y7_cd]
    vpaddd       m0,  m0,  m1
    vpaddd       m0,  m0,  m15
    vpsrad       m0,  m0,  15
    vpmaddwd     m2,  m13, [pr_c_y7_ab]
    vpmaddwd     m3,  m11, [pr_c_y7_cd]
    vpaddd       m2,  m2,  m3
    vpaddd       m2,  m2,  m15
    vpsrad       m2,  m2,  15
    vpackssdw    m0,  m0,  m2
    STORE_PAIR_ROW 0, 112

    ; y5 -> store row 5 (offset 80)
    vpmaddwd     m0,  m12, [pr_c_y5_ab]
    vpmaddwd     m1,  m14, [pr_c_y5_cd]
    vpaddd       m0,  m0,  m1
    vpaddd       m0,  m0,  m15
    vpsrad       m0,  m0,  15
    vpmaddwd     m2,  m13, [pr_c_y5_ab]
    vpmaddwd     m3,  m11, [pr_c_y5_cd]
    vpaddd       m2,  m2,  m3
    vpaddd       m2,  m2,  m15
    vpsrad       m2,  m2,  15
    vpackssdw    m0,  m0,  m2
    STORE_PAIR_ROW 0, 80

    ; y3 -> store row 3 (offset 48)
    vpmaddwd     m0,  m12, [pr_c_y3_ab]
    vpmaddwd     m1,  m14, [pr_c_y3_cd]
    vpaddd       m0,  m0,  m1
    vpaddd       m0,  m0,  m15
    vpsrad       m0,  m0,  15
    vpmaddwd     m2,  m13, [pr_c_y3_ab]
    vpmaddwd     m3,  m11, [pr_c_y3_cd]
    vpaddd       m2,  m2,  m3
    vpaddd       m2,  m2,  m15
    vpsrad       m2,  m2,  15
    vpackssdw    m0,  m0,  m2
    STORE_PAIR_ROW 0, 48

    ; y1 -> store row 1 (offset 16)
    vpmaddwd     m0,  m12, [pr_c_y1_ab]
    vpmaddwd     m1,  m14, [pr_c_y1_cd]
    vpaddd       m0,  m0,  m1
    vpaddd       m0,  m0,  m15
    vpsrad       m0,  m0,  15
    vpmaddwd     m2,  m13, [pr_c_y1_ab]
    vpmaddwd     m3,  m11, [pr_c_y1_cd]
    vpaddd       m2,  m2,  m3
    vpaddd       m2,  m2,  m15
    vpsrad       m2,  m2,  15
    vpackssdw    m0,  m0,  m2
    STORE_PAIR_ROW 0, 16

    RET

;------------------------------------------------------------------------------
; void ff_prores_transpose_scan_blocks_avx2(int16_t *dst, const int16_t *src,
;                                           const uint8_t *inv_scan,
;                                           int blocks_per_slice)
;------------------------------------------------------------------------------
INIT_YMM avx2
cglobal prores_transpose_scan_blocks, 4, 10, 12, dst, src, inv_scan, bps, stride, b0, k, s0, s1, idx
    mov          bpsd, bpsd
    lea          strideq, [bpsq * 2]
    cmp          bpsd, 16
    jl           .small

    xor          b0q, b0q
.outer16:
    mov          s0q, srcq
    lea          s1q, [srcq + 1024]
    xor          kq, kq
.inner16:
    vmovdqu      xm0, [s0q + 0*128]
    vinserti128  m0,  m0, [s1q + 0*128], 1
    vmovdqu      xm1, [s0q + 1*128]
    vinserti128  m1,  m1, [s1q + 1*128], 1
    vmovdqu      xm2, [s0q + 2*128]
    vinserti128  m2,  m2, [s1q + 2*128], 1
    vmovdqu      xm3, [s0q + 3*128]
    vinserti128  m3,  m3, [s1q + 3*128], 1
    vmovdqu      xm4, [s0q + 4*128]
    vinserti128  m4,  m4, [s1q + 4*128], 1
    vmovdqu      xm5, [s0q + 5*128]
    vinserti128  m5,  m5, [s1q + 5*128], 1
    vmovdqu      xm6, [s0q + 6*128]
    vinserti128  m6,  m6, [s1q + 6*128], 1
    vmovdqu      xm7, [s0q + 7*128]
    vinserti128  m7,  m7, [s1q + 7*128], 1

    TRANSPOSE8x8W_REG m0, m1, m2, m3, m4, m5, m6, m7, m8, m9, m10, m11

%assign j 0
%rep 8
    movzx        idxq, byte [inv_scanq + kq + j]
    imul         idxq, strideq
    vmovdqu      [dstq + idxq], m%+j
%assign j j+1
%endrep

    add          s0q, 16
    add          s1q, 16
    add          kq, 8
    cmp          kq, 64
    jl           .inner16

    add          dstq, 32
    add          srcq, 2048
    add          b0q, 16
    cmp          b0q, bpsq
    jl           .outer16
    RET

.small:
    cmp          bpsd, 8
    jne          .scalar
    xor          kq, kq
    mov          s0q, srcq
.inner8:
    vmovdqu      xm0, [s0q + 0*128]
    vmovdqu      xm1, [s0q + 1*128]
    vmovdqu      xm2, [s0q + 2*128]
    vmovdqu      xm3, [s0q + 3*128]
    vmovdqu      xm4, [s0q + 4*128]
    vmovdqu      xm5, [s0q + 5*128]
    vmovdqu      xm6, [s0q + 6*128]
    vmovdqu      xm7, [s0q + 7*128]

    TRANSPOSE8x8W_REG xm0, xm1, xm2, xm3, xm4, xm5, xm6, xm7, xm8, xm9, xm10, xm11

%assign j 0
%rep 8
    movzx        idxq, byte [inv_scanq + kq + j]
    shl          idxq, 4
    vmovdqu      [dstq + idxq], xm%+j
%assign j j+1
%endrep

    add          s0q, 16
    add          kq, 8
    cmp          kq, 64
    jl           .inner8
    RET

.scalar:
    xor          b0q, b0q
.sc_blk:
    xor          kq, kq
.sc_k:
    movzx        s0d, word [srcq + kq * 2]
    movzx        idxq, byte [inv_scanq + kq]
    imul         idxq, strideq
    add          idxq, dstq
    mov          [idxq + b0q * 2], s0w
    inc          kq
    cmp          kq, 64
    jl           .sc_k
    add          srcq, 128
    inc          b0q
    cmp          b0q, bpsq
    jl           .sc_blk
    RET

;------------------------------------------------------------------------------
; int ff_prores_quant_est_acs_avx2(const int16_t *scan_blocks,
;                                  uint16_t *abs_levels,
;                                  uint32_t *nz_masks,
;                                  uint64_t *nz_rows_mask,
;                                  const ProresQuantParam *qp,
;                                  int blocks_per_slice)
;------------------------------------------------------------------------------
INIT_YMM avx2
cglobal prores_quant_est_acs, 6, 11, 16, scan, absl, nzmask, nzrmask, qp, bps, row, rowmask, bit, nz, tmp
    vpxor        m14, m14, m14           ; err_sum accumulator (8 x int32)
    vpxor        m15, m15, m15           ; zero
    vmovdqa      m13, [pr_pw_1]

    xor          rowmaskq, rowmaskq
    mov          bitq, 1
    mov          rowq, 1

    cmp          bpsd, 32
    je           .loop32
    cmp          bpsd, 16
    je           .loop16
    cmp          bpsd, 8
    je           .loop8
    cmp          bpsd, 4
    je           .loop4
    jmp          .loop2

.loop32:
    vmovdqu      m0, [scanq +  0]
    vmovdqu      m1, [scanq + 32]
    vpabsw       m0, m0
    vpabsw       m1, m1
    vpbroadcastw m2, [qpq + 128 + rowq * 2]
    vmovd        xm3, [qpq + 256 + rowq * 4]
    vpmulhuw     m4, m0, m2
    vpmulhuw     m5, m1, m2
    vpsrlw       m4, m4, xm3
    vpsrlw       m5, m5, xm3
    vmovdqu      [abslq +  0], m4
    vmovdqu      [abslq + 32], m5

    vpbroadcastw m6, [qpq + rowq * 2]
    vpmullw      m7, m4, m6
    vpmullw      m8, m5, m6
    vpsubw       m0, m0, m7
    vpsubw       m1, m1, m8
    vpmaddwd     m0, m0, m13
    vpmaddwd     m1, m1, m13
    vpaddd       m14, m14, m0
    vpaddd       m14, m14, m1

    vpcmpeqw     m4, m4, m15
    vpcmpeqw     m5, m5, m15
    vpacksswb    m4, m4, m5
    vpermq       m4, m4, 0xD8
    vpmovmskb    nzd, m4
    not          nzd
    mov          [nzmaskq + rowq * 4 - 4], nzd

    xor          tmpd, tmpd
    test         nzd, nzd
    cmovnz       tmpq, bitq
    or           rowmaskq, tmpq
    add          bitq, bitq

    add          scanq, 64
    add          abslq, 64
    inc          rowq
    cmp          rowq, 64
    jl           .loop32
    jmp          .hsum

.loop16:
    vmovdqu      m0, [scanq]
    vpabsw       m0, m0
    vpbroadcastw m2, [qpq + 128 + rowq * 2]
    vmovd        xm3, [qpq + 256 + rowq * 4]
    vpmulhuw     m4, m0, m2
    vpsrlw       m4, m4, xm3
    vmovdqu      [abslq], m4

    vpbroadcastw m6, [qpq + rowq * 2]
    vpmullw      m7, m4, m6
    vpsubw       m0, m0, m7
    vpmaddwd     m0, m0, m13
    vpaddd       m14, m14, m0

    vpcmpeqw     m4, m4, m15
    vextracti128 xm5, m4, 1
    vpacksswb    xm4, xm4, xm5
    vpmovmskb    nzd, xm4
    xor          nzd, 0xFFFF
    mov          [nzmaskq + rowq * 4 - 4], nzd

    xor          tmpd, tmpd
    test         nzd, nzd
    cmovnz       tmpq, bitq
    or           rowmaskq, tmpq
    add          bitq, bitq

    add          scanq, 32
    add          abslq, 32
    inc          rowq
    cmp          rowq, 64
    jl           .loop16
    jmp          .hsum

.loop8:
    vmovdqu      xm0, [scanq]
    vpabsw       xm0, xm0
    vpbroadcastw xm2, [qpq + 128 + rowq * 2]
    vmovd        xm3, [qpq + 256 + rowq * 4]
    vpmulhuw     xm4, xm0, xm2
    vpsrlw       xm4, xm4, xm3
    vmovdqu      [abslq], xm4

    vpbroadcastw xm6, [qpq + rowq * 2]
    vpmullw      xm7, xm4, xm6
    vpsubw       xm0, xm0, xm7
    vpmaddwd     xm0, xm0, xm13
    vpaddd       xm14, xm14, xm0

    vpcmpeqw     xm4, xm4, xm15
    vpacksswb    xm4, xm4, xm15
    vpmovmskb    nzd, xm4
    xor          nzd, 0xFF
    mov          [nzmaskq + rowq * 4 - 4], nzd

    xor          tmpd, tmpd
    test         nzd, nzd
    cmovnz       tmpq, bitq
    or           rowmaskq, tmpq
    add          bitq, bitq

    add          scanq, 16
    add          abslq, 16
    inc          rowq
    cmp          rowq, 64
    jl           .loop8
    jmp          .hsum

.loop4:
    vmovq        xm0, [scanq]
    vpabsw       xm0, xm0
    vpbroadcastw xm2, [qpq + 128 + rowq * 2]
    vmovd        xm3, [qpq + 256 + rowq * 4]
    vpmulhuw     xm4, xm0, xm2
    vpsrlw       xm4, xm4, xm3
    vmovq        [abslq], xm4

    vpbroadcastw xm6, [qpq + rowq * 2]
    vpmullw      xm7, xm4, xm6
    vpsubw       xm0, xm0, xm7
    vpmaddwd     xm0, xm0, xm13
    vpaddd       xm14, xm14, xm0

    vpcmpeqw     xm4, xm4, xm15
    vpacksswb    xm4, xm4, xm15
    vpmovmskb    nzd, xm4
    not          nzd
    and          nzd, 0x0F
    mov          [nzmaskq + rowq * 4 - 4], nzd

    xor          tmpd, tmpd
    test         nzd, nzd
    cmovnz       tmpq, bitq
    or           rowmaskq, tmpq
    add          bitq, bitq

    add          scanq, 8
    add          abslq, 8
    inc          rowq
    cmp          rowq, 64
    jl           .loop4
    jmp          .hsum

.loop2:
    vmovd        xm0, [scanq]
    vpabsw       xm0, xm0
    vpbroadcastw xm2, [qpq + 128 + rowq * 2]
    vmovd        xm3, [qpq + 256 + rowq * 4]
    vpmulhuw     xm4, xm0, xm2
    vpsrlw       xm4, xm4, xm3
    vmovd        [abslq], xm4

    vpbroadcastw xm6, [qpq + rowq * 2]
    vpmullw      xm7, xm4, xm6
    vpsubw       xm0, xm0, xm7
    vpmaddwd     xm0, xm0, xm13
    vpaddd       xm14, xm14, xm0

    vpcmpeqw     xm4, xm4, xm15
    vpacksswb    xm4, xm4, xm15
    vpmovmskb    nzd, xm4
    not          nzd
    and          nzd, 0x03
    mov          [nzmaskq + rowq * 4 - 4], nzd

    xor          tmpd, tmpd
    test         nzd, nzd
    cmovnz       tmpq, bitq
    or           rowmaskq, tmpq
    add          bitq, bitq

    add          scanq, 4
    add          abslq, 4
    inc          rowq
    cmp          rowq, 64
    jl           .loop2

.hsum:
    mov          [nzrmaskq], rowmaskq
    vextracti128 xm0, m14, 1
    vpaddd       xm14, xm14, xm0
    vpshufd      xm0, xm14, 0xEE
    vpaddd       xm14, xm14, xm0
    vpshufd      xm0, xm14, 0x55
    vpaddd       xm14, xm14, xm0
    vmovd        eax, xm14
    RET

;------------------------------------------------------------------------------
; uint64_t ff_prores_quant_enc_acs_avx2(const int16_t *scan_blocks,
;                                       int16_t *q_levels,
;                                       uint32_t *nz_masks,
;                                       const ProresQuantParam *qp,
;                                       int blocks_per_slice)
;------------------------------------------------------------------------------
INIT_YMM avx2
cglobal prores_quant_enc_acs, 5, 10, 10, scan, ql, nzmask, qp, bps, row, rowmask, bit, nz, tmp
    vpxor        m9, m9, m9              ; zero
    xor          rowmaskq, rowmaskq
    mov          bitq, 1
    mov          rowq, 1

    cmp          bpsd, 32
    je           .loop32
    cmp          bpsd, 16
    je           .loop16
    cmp          bpsd, 8
    je           .loop8
    cmp          bpsd, 4
    je           .loop4
    jmp          .loop2

.loop32:
    vmovdqu      m0, [scanq +  0]
    vmovdqu      m1, [scanq + 32]
    vpabsw       m2, m0
    vpabsw       m3, m1
    vpbroadcastw m4, [qpq + 128 + rowq * 2]
    vmovd        xm5, [qpq + 256 + rowq * 4]
    vpmulhuw     m2, m2, m4
    vpmulhuw     m3, m3, m4
    vpsrlw       m2, m2, xm5
    vpsrlw       m3, m3, xm5
    vpsignw      m6, m2, m0
    vpsignw      m7, m3, m1
    vmovdqu      [qlq +  0], m6
    vmovdqu      [qlq + 32], m7

    vpcmpeqw     m2, m2, m9
    vpcmpeqw     m3, m3, m9
    vpacksswb    m2, m2, m3
    vpermq       m2, m2, 0xD8
    vpmovmskb    nzd, m2
    not          nzd
    mov          [nzmaskq + rowq * 4 - 4], nzd

    xor          tmpd, tmpd
    test         nzd, nzd
    cmovnz       tmpq, bitq
    or           rowmaskq, tmpq
    add          bitq, bitq

    add          scanq, 64
    add          qlq, 64
    inc          rowq
    cmp          rowq, 64
    jl           .loop32
    jmp          .done

.loop16:
    vmovdqu      m0, [scanq]
    vpabsw       m2, m0
    vpbroadcastw m4, [qpq + 128 + rowq * 2]
    vmovd        xm5, [qpq + 256 + rowq * 4]
    vpmulhuw     m2, m2, m4
    vpsrlw       m2, m2, xm5
    vpsignw      m6, m2, m0
    vmovdqu      [qlq], m6

    vpcmpeqw     m2, m2, m9
    vextracti128 xm3, m2, 1
    vpacksswb    xm2, xm2, xm3
    vpmovmskb    nzd, xm2
    xor          nzd, 0xFFFF
    mov          [nzmaskq + rowq * 4 - 4], nzd

    xor          tmpd, tmpd
    test         nzd, nzd
    cmovnz       tmpq, bitq
    or           rowmaskq, tmpq
    add          bitq, bitq

    add          scanq, 32
    add          qlq, 32
    inc          rowq
    cmp          rowq, 64
    jl           .loop16
    jmp          .done

.loop8:
    vmovdqu      xm0, [scanq]
    vpabsw       xm2, xm0
    vpbroadcastw xm4, [qpq + 128 + rowq * 2]
    vmovd        xm5, [qpq + 256 + rowq * 4]
    vpmulhuw     xm2, xm2, xm4
    vpsrlw       xm2, xm2, xm5
    vpsignw      xm6, xm2, xm0
    vmovdqu      [qlq], xm6

    vpcmpeqw     xm2, xm2, xm9
    vpacksswb    xm2, xm2, xm9
    vpmovmskb    nzd, xm2
    xor          nzd, 0xFF
    mov          [nzmaskq + rowq * 4 - 4], nzd

    xor          tmpd, tmpd
    test         nzd, nzd
    cmovnz       tmpq, bitq
    or           rowmaskq, tmpq
    add          bitq, bitq

    add          scanq, 16
    add          qlq, 16
    inc          rowq
    cmp          rowq, 64
    jl           .loop8
    jmp          .done

.loop4:
    vmovq        xm0, [scanq]
    vpabsw       xm2, xm0
    vpbroadcastw xm4, [qpq + 128 + rowq * 2]
    vmovd        xm5, [qpq + 256 + rowq * 4]
    vpmulhuw     xm2, xm2, xm4
    vpsrlw       xm2, xm2, xm5
    vpsignw      xm6, xm2, xm0
    vmovq        [qlq], xm6

    vpcmpeqw     xm2, xm2, xm9
    vpacksswb    xm2, xm2, xm9
    vpmovmskb    nzd, xm2
    not          nzd
    and          nzd, 0x0F
    mov          [nzmaskq + rowq * 4 - 4], nzd

    xor          tmpd, tmpd
    test         nzd, nzd
    cmovnz       tmpq, bitq
    or           rowmaskq, tmpq
    add          bitq, bitq

    add          scanq, 8
    add          qlq, 8
    inc          rowq
    cmp          rowq, 64
    jl           .loop4
    jmp          .done

.loop2:
    vmovd        xm0, [scanq]
    vpabsw       xm2, xm0
    vpbroadcastw xm4, [qpq + 128 + rowq * 2]
    vmovd        xm5, [qpq + 256 + rowq * 4]
    vpmulhuw     xm2, xm2, xm4
    vpsrlw       xm2, xm2, xm5
    vpsignw      xm6, xm2, xm0
    vmovd        [qlq], xm6

    vpcmpeqw     xm2, xm2, xm9
    vpacksswb    xm2, xm2, xm9
    vpmovmskb    nzd, xm2
    not          nzd
    and          nzd, 0x03
    mov          [nzmaskq + rowq * 4 - 4], nzd

    xor          tmpd, tmpd
    test         nzd, nzd
    cmovnz       tmpq, bitq
    or           rowmaskq, tmpq
    add          bitq, bitq

    add          scanq, 4
    add          qlq, 4
    inc          rowq
    cmp          rowq, 64
    jl           .loop2

.done:
    mov          rax, rowmaskq
    RET

;------------------------------------------------------------------------------
; Alpha plane converters (AVX2, 64 uint16_t/iter + 16 + scalar tail)
;------------------------------------------------------------------------------
INIT_YMM avx2
cglobal prores_get_alpha_data_8, 3, 4, 4, dst, src, w, tmp
    mov          wd, wd
    cmp          wd, 64
    jl           .chk16
.loop64:
    vmovdqu      m0, [srcq +  0]
    vmovdqu      m1, [srcq + 32]
    vmovdqu      m2, [srcq + 64]
    vmovdqu      m3, [srcq + 96]
    vpsrlw       m0, m0, 2
    vpsrlw       m1, m1, 2
    vpsrlw       m2, m2, 2
    vpsrlw       m3, m3, 2
    vmovdqu      [dstq +  0], m0
    vmovdqu      [dstq + 32], m1
    vmovdqu      [dstq + 64], m2
    vmovdqu      [dstq + 96], m3
    add          srcq, 128
    add          dstq, 128
    sub          wd, 64
    cmp          wd, 64
    jge          .loop64
.chk16:
    cmp          wd, 16
    jl           .tail
.loop16:
    vmovdqu      m0, [srcq]
    vpsrlw       m0, m0, 2
    vmovdqu      [dstq], m0
    add          srcq, 32
    add          dstq, 32
    sub          wd, 16
    cmp          wd, 16
    jge          .loop16
.tail:
    test         wd, wd
    jle          .done
.loop1:
    movzx        tmpd, word [srcq]
    shr          tmpd, 2
    mov          [dstq], tmpw
    add          srcq, 2
    add          dstq, 2
    dec          wd
    jnz          .loop1
.done:
    RET

INIT_YMM avx2
cglobal prores_get_alpha_data_16, 3, 5, 6, dst, src, w, tmp, tmp2
    mov          wd, wd
    cmp          wd, 32
    jl           .chk16
.loop32:
    vmovdqu      m0, [srcq +  0]
    vmovdqu      m2, [srcq + 32]
    vpsllw       m1, m0, 6
    vpsllw       m3, m2, 6
    vpsrlw       m0, m0, 4
    vpsrlw       m2, m2, 4
    vpor         m0, m0, m1
    vpor         m2, m2, m3
    vmovdqu      [dstq +  0], m0
    vmovdqu      [dstq + 32], m2
    add          srcq, 64
    add          dstq, 64
    sub          wd, 32
    cmp          wd, 32
    jge          .loop32
.chk16:
    cmp          wd, 16
    jl           .tail
.loop16:
    vmovdqu      m0, [srcq]
    vpsllw       m1, m0, 6
    vpsrlw       m0, m0, 4
    vpor         m0, m0, m1
    vmovdqu      [dstq], m0
    add          srcq, 32
    add          dstq, 32
    sub          wd, 16
    cmp          wd, 16
    jge          .loop16
.tail:
    test         wd, wd
    jle          .done
.loop1:
    movzx        tmpd, word [srcq]
    mov          tmp2d, tmpd
    shl          tmp2d, 6
    shr          tmpd, 4
    or           tmpd, tmp2d
    mov          [dstq], tmpw
    add          srcq, 2
    add          dstq, 2
    dec          wd
    jnz          .loop1
.done:
    RET

INIT_YMM avx2
cglobal prores_get_alpha_data_aw, 3, 4, 4, dst, src, w, tmp
    mov          wd, wd
    cmp          wd, 64
    jl           .chk16
.loop64:
    vmovdqu      m0, [srcq +  0]
    vmovdqu      m1, [srcq + 32]
    vmovdqu      m2, [srcq + 64]
    vmovdqu      m3, [srcq + 96]
    vpsllw       m0, m0, 6
    vpsllw       m1, m1, 6
    vpsllw       m2, m2, 6
    vpsllw       m3, m3, 6
    vmovdqu      [dstq +  0], m0
    vmovdqu      [dstq + 32], m1
    vmovdqu      [dstq + 64], m2
    vmovdqu      [dstq + 96], m3
    add          srcq, 128
    add          dstq, 128
    sub          wd, 64
    cmp          wd, 64
    jge          .loop64
.chk16:
    cmp          wd, 16
    jl           .tail
.loop16:
    vmovdqu      m0, [srcq]
    vpsllw       m0, m0, 6
    vmovdqu      [dstq], m0
    add          srcq, 32
    add          dstq, 32
    sub          wd, 16
    cmp          wd, 16
    jge          .loop16
.tail:
    test         wd, wd
    jle          .done
.loop1:
    movzx        tmpd, word [srcq]
    shl          tmpd, 6
    mov          [dstq], tmpw
    add          srcq, 2
    add          dstq, 2
    dec          wd
    jnz          .loop1
.done:
    RET

;------------------------------------------------------------------------------
; int ff_prores_alpha_scan_run_avx2(const uint16_t *blocks, int idx,
;                                   int num_coeffs, uint16_t prev)
;------------------------------------------------------------------------------
INIT_YMM avx2
cglobal prores_alpha_scan_run, 4, 6, 2, blocks, idx, num, prev, lim, mask
    movsxd       idxq, idxd
    movsxd       numq, numd
    vmovd        xm0, prevd
    vpbroadcastw m0, xm0
    lea          limq, [numq - 16]
    cmp          idxq, limq
    jg           .tail

.loop16:
    vpcmpeqw     m1, m0, [blocksq + idxq * 2]
    vpmovmskb    maskd, m1
    not          maskd
    test         maskd, maskd
    jnz          .found16
    add          idxq, 16
    cmp          idxq, limq
    jle          .loop16

.tail:
    cmp          idxq, numq
    jge          .done
.loop1:
    cmp          word [blocksq + idxq * 2], prevw
    jne          .done
    inc          idxq
    cmp          idxq, numq
    jl           .loop1
.done:
    mov          eax, idxd
    RET

.found16:
    bsf          maskd, maskd
    shr          maskd, 1
    add          idxd, maskd
    mov          eax, idxd
    RET

%endif
