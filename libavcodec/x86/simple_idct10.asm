;******************************************************************************
;* x86-SIMD-optimized IDCT for prores
;* this is identical to "simple" IDCT written by Michael Niedermayer
;* except for the clip range
;*
;* Copyright (c) 2011 Ronald S. Bultje <rsbultje@gmail.com>
;* Copyright (c) 2015 Christophe Gisquet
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
;* 51, Inc., Foundation Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA
;******************************************************************************

%include "libavutil/x86/x86util.asm"

%if ARCH_X86_64

SECTION_RODATA

cextern pw_2
cextern pw_16
cextern pw_32
cextern pw_1023
cextern pw_4095
pd_round_11: times 4 dd 1<<(11-1)
pd_round_12: times 4 dd 1<<(12-1)
pd_round_15: times 4 dd 1<<(15-1)
pd_round_19: times 4 dd 1<<(19-1)
pd_round_20: times 4 dd 1<<(20-1)

%macro CONST_DEC  3
const %1
times 4 dw %2, %3
%endmacro

%define W1sh2 22725 ; W1 = 90901 = 22725<<2 + 1
%define W2sh2 21407 ; W2 = 85627 = 21407<<2 - 1
%define W3sh2 19265 ; W3 = 77062 = 19265<<2 + 2
%define W4sh2 16384 ; W4 = 65535 = 16384<<2 - 1
%define W3sh2_lo 19266
%define W4sh2_lo 16383
%define W5sh2 12873 ; W5 = 51491 = 12873<<2 - 1
%define W6sh2  8867 ; W6 = 35468 =  8867<<2
%define W7sh2  4520 ; W7 = 18081 =  4520<<2 + 1

CONST_DEC  w4_plus_w2_hi,   W4sh2, +W2sh2
CONST_DEC  w4_min_w2_hi,    W4sh2, -W2sh2
CONST_DEC  w4_plus_w6_hi,   W4sh2, +W6sh2
CONST_DEC  w4_min_w6_hi,    W4sh2, -W6sh2
CONST_DEC  w1_plus_w3_hi,   W1sh2, +W3sh2
CONST_DEC  w3_min_w1_hi,    W3sh2, -W1sh2
CONST_DEC  w7_plus_w3_hi,   W7sh2, +W3sh2
CONST_DEC  w3_min_w7_hi,    W3sh2, -W7sh2
CONST_DEC  w1_plus_w5,   W1sh2, +W5sh2
CONST_DEC  w5_min_w1,    W5sh2, -W1sh2
CONST_DEC  w5_plus_w7,   W5sh2, +W7sh2
CONST_DEC  w7_min_w5,    W7sh2, -W5sh2
CONST_DEC  w4_plus_w2_lo,   W4sh2_lo, +W2sh2
CONST_DEC  w4_min_w2_lo,    W4sh2_lo, -W2sh2
CONST_DEC  w4_plus_w6_lo,   W4sh2_lo, +W6sh2
CONST_DEC  w4_min_w6_lo,    W4sh2_lo, -W6sh2
CONST_DEC  w1_plus_w3_lo,   W1sh2,    +W3sh2_lo
CONST_DEC  w3_min_w1_lo,    W3sh2_lo, -W1sh2
CONST_DEC  w7_plus_w3_lo,   W7sh2,    +W3sh2_lo
CONST_DEC  w3_min_w7_lo,    W3sh2_lo, -W7sh2

%include "libavcodec/x86/simple_idct10_template.asm"

SECTION .text

%macro STORE_HI_LO 12
    movq   %1, %9
    movq   %3, %10
    movq   %5, %11
    movq   %7, %12
    movhps %2, %9
    movhps %4, %10
    movhps %6, %11
    movhps %8, %12
%endmacro

%macro LOAD_ZXBW_8 16
    pmovzxbw %1, %9
    pmovzxbw %2, %10
    pmovzxbw %3, %11
    pmovzxbw %4, %12
    pmovzxbw %5, %13
    pmovzxbw %6, %14
    pmovzxbw %7, %15
    pmovzxbw %8, %16
%endmacro

%macro LOAD_ZXBW_4 9
    movh %1, %5
    movh %2, %6
    movh %3, %7
    movh %4, %8
    punpcklbw %1, %9
    punpcklbw %2, %9
    punpcklbw %3, %9
    punpcklbw %4, %9
%endmacro

%define PASS4ROWS(base, stride, stride3) \
    [base], [base + stride], [base + 2*stride], [base + stride3]

%macro idct_fn 0

define_constants _lo

cglobal simple_idct8, 1, 1, 16, block
    IDCT_FN    "", 11, pw_32, 20, "store"
RET

cglobal simple_idct8_put, 3, 4, 16, pixels, lsize, block
    IDCT_FN    "", 11, pw_32, 20
    lea       r3, [3*lsizeq]
    lea       r2, [pixelsq + r3]
    packuswb  m8, m0
    packuswb  m1, m2
    packuswb  m4, m11
    packuswb  m9, m10
    STORE_HI_LO PASS8ROWS(pixelsq, r2, lsizeq, r3), m8, m1, m4, m9
RET

cglobal simple_idct8_add, 3, 4, 16, pixels, lsize, block
    IDCT_FN    "", 11, pw_32, 20
    lea r2, [3*lsizeq]
    %if cpuflag(sse4)
        lea r3, [pixelsq + r2]
        LOAD_ZXBW_8 m3, m5, m6, m7, m12, m13, m14, m15, PASS8ROWS(pixelsq, r3, lsizeq, r2)
        paddsw m8, m3
        paddsw m0, m5
        paddsw m1, m6
        paddsw m2, m7
        paddsw m4, m12
        paddsw m11, m13
        paddsw m9, m14
        paddsw m10, m15
    %else
        pxor m12, m12
        LOAD_ZXBW_4 m3, m5, m6, m7, PASS4ROWS(pixelsq, lsizeq, r2), m12
        paddsw m8, m3
        paddsw m0, m5
        paddsw m1, m6
        paddsw m2, m7
        lea r3, [pixelsq + 4*lsizeq]
        LOAD_ZXBW_4 m3, m5, m6, m7, PASS4ROWS(r3, lsizeq, r2), m12
        paddsw m4, m3
        paddsw m11, m5
        paddsw m9, m6
        paddsw m10, m7
        lea r3, [pixelsq + r2]
    %endif
    packuswb  m8, m0
    packuswb  m1, m2
    packuswb  m4, m11
    packuswb  m9, m10
    STORE_HI_LO PASS8ROWS(pixelsq, r3, lsizeq, r2), m8, m1, m4, m9
RET

define_constants _hi

cglobal simple_idct10, 1, 1, 14, block
    IDCT_FN    "", 12, "", 19, "store"
    RET

cglobal simple_idct10_put, 3, 3, 14, pixels, lsize, block
    IDCT_FN    "", 12, "", 19, "put", 0, pw_1023
    RET

cglobal simple_idct12, 1, 1, 14, block
    ; coeffs are already 15bits, adding the offset would cause
    ; overflow in the input
    IDCT_FN    "", 15, pw_2, 16, "store"
    RET

cglobal simple_idct12_put, 3, 3, 14, pixels, lsize, block
    ; range isn't known, so the C simple_idct range is used
    ; Also, using a bias on input overflows, so use the bias
    ; on output of the first butterfly instead
    IDCT_FN    "", 15, pw_2, 16, "put", 0, pw_4095
    RET
%endmacro

INIT_XMM sse2
idct_fn
%if HAVE_AVX_EXTERNAL
INIT_XMM avx
idct_fn
%endif

%if HAVE_AVX2_EXTERNAL

SECTION_RODATA 32

align 32
pw_2_y:         times 16 dw 2
pw_1023_y:      times 16 dw 1023
pw_4095_y:      times 16 dw 4095
pd_round_11_y:  times 8 dd 1<<(11-1)
pd_round_12_y:  times 8 dd 1<<(12-1)
pd_round_15_y:  times 8 dd 1<<(15-1)
pd_round_19_y:  times 8 dd 1<<(19-1)
pw_32_0_y:      times 8 dw 32, 0
pm_not_dc0_y:   dw 0, -1, -1, -1, -1, -1, -1, -1
                times 8 dw -1
w4_plus_w4_y:   times 8 dw 16384,  16384
w4_min_w4_y:    times 8 dw 16384, -16384
w2_plus_w6_y:   times 8 dw 21407,   8867
w6_min_w2_y:    times 8 dw  8867, -21407
w1_plus_w3_y:   times 8 dw 22725,  19265
w3_min_w1_y:    times 8 dw 19265, -22725
w7_plus_w3_y:   times 8 dw  4520,  19265
w3_min_w7_y:    times 8 dw 19265,  -4520
w1_plus_w5_y:   times 8 dw 22725,  12873
w5_min_w1_y:    times 8 dw 12873, -22725
w5_plus_w7_y:   times 8 dw 12873,   4520
w7_min_w5_y:    times 8 dw  4520, -12873
w4_plus_w4_lo_y: times 8 dw W4sh2_lo, +W4sh2_lo
w4_min_w4_lo_y:  times 8 dw W4sh2_lo, -W4sh2_lo
w3_plus_w7_lo_y: times 8 dw W3sh2_lo, +W7sh2
w3_min_w1_lo_y:  times 8 dw W3sh2_lo, -W1sh2
w7_plus_w5_y:    times 8 dw W7sh2,    +W5sh2
nw1_plus_w3_lo_y: times 8 dw -W1sh2,  +W3sh2_lo
w7_plus_w3_lo_y: times 8 dw W7sh2,    +W3sh2_lo
w5_plus_w1_y:    times 8 dw W5sh2,    +W1sh2

SECTION .text

%macro LOAD_DUAL_BLK_YMM 2 ; reg_num, byte_off
    vmovdqa     xm%1, [blk0q + %2]
    vinserti128 m%1,  m%1, [blk1q + %2], 1
%endmacro

%macro SIDCT_EVEN_YMM 1 ; round_label (or "" for none)
    SBUTTERFLY3 wd,  0,  1, 10, 13
    SBUTTERFLY3 wd, 10, 13,  8, 12
    pmaddwd     m4,  m0, [w4_min_w4_y]
    pmaddwd     m5,  m1, [w4_min_w4_y]
    pmaddwd     m0, [w4_plus_w4_y]
    pmaddwd     m1, [w4_plus_w4_y]
%ifnstr %1
    vmovdqa     m14, [%1]
    paddd       m0,  m14
    paddd       m1,  m14
    paddd       m4,  m14
    paddd       m5,  m14
%endif
    pmaddwd     m2, m10, [w6_min_w2_y]
    pmaddwd     m3, m13, [w6_min_w2_y]
    pmaddwd     m8, m10, [w2_plus_w6_y]
    pmaddwd     m9, m13, [w2_plus_w6_y]
    psubd       m6,  m0,  m8
    psubd       m7,  m1,  m9
    paddd       m0,  m8
    paddd       m1,  m9
    paddd       m8,  m4,  m2
    paddd       m9,  m5,  m3
    psubd       m4,  m2
    psubd       m5,  m3

    mova [rsp+  0], m0
    mova [rsp+ 32], m1
    mova [rsp+ 64], m8
    mova [rsp+ 96], m9
    mova [rsp+128], m4
    mova [rsp+160], m5
    mova [rsp+192], m6
    mova [rsp+224], m7
%endmacro

%macro SIDCT_ODD_SHPK_YMM 1 ; shift
    SBUTTERFLY3 wd,  0,  1, 10,  8
    pmaddwd     m2,  m0, [w3_min_w7_y]
    pmaddwd     m3,  m1, [w3_min_w7_y]
    pmaddwd     m4,  m0, [w5_min_w1_y]
    pmaddwd     m5,  m1, [w5_min_w1_y]
    pmaddwd     m6,  m0, [w7_min_w5_y]
    pmaddwd     m7,  m1, [w7_min_w5_y]
    pmaddwd     m0, [w1_plus_w3_y]
    pmaddwd     m1, [w1_plus_w3_y]

    SBUTTERFLY3 wd,  8,  9, 13, 11
    pmaddwd     m10, m8, [w1_plus_w5_y]
    pmaddwd     m11, m9, [w1_plus_w5_y]
    pmaddwd     m12, m8, [w5_plus_w7_y]
    pmaddwd     m13, m9, [w5_plus_w7_y]
    psubd       m2,  m10
    psubd       m3,  m11
    paddd       m0,  m12
    paddd       m1,  m13
    pmaddwd     m12, m8, [w7_plus_w3_y]
    pmaddwd     m13, m9, [w7_plus_w3_y]
    pmaddwd     m8, [w3_min_w1_y]
    pmaddwd     m9, [w3_min_w1_y]
    paddd       m4,  m12
    paddd       m5,  m13
    paddd       m6,  m8
    paddd       m7,  m9

    mova        m8,  [rsp+  0]
    mova        m9,  [rsp+ 32]
    SUMSUB_SHPK m8,  m9,  m10, m11, m0,  m1,  %1
    mova        m0,  [rsp+ 64]
    mova        m1,  [rsp+ 96]
    SUMSUB_SHPK m0,  m1,  m9,  m11, m2,  m3,  %1
    mova        m1,  [rsp+128]
    mova        m2,  [rsp+160]
    SUMSUB_SHPK m1,  m2,  m11, m3,  m4,  m5,  %1
    mova        m2,  [rsp+192]
    mova        m3,  [rsp+224]
    SUMSUB_SHPK m2,  m3,  m4,  m5,  m6,  m7,  %1
%endmacro

; Dual-block 256-bit AVX2 simple IDCT put (zeros blk0 & blk1 on exit)
; %1=bitdepth, %2=row_round, %3=row_shift, %4=col_bias_w ("" or label),
; %5=col_round ("" or label), %6=col_shift, %7=max_pix_label
%macro SIMPLE_IDCT_PUT2_AVX2 7
cglobal simple_idct%1_put2, 5, 6, 15, 384, out0, out1, lsize, blk0, blk1, lsize3
    LOAD_DUAL_BLK_YMM 10,  0
    LOAD_DUAL_BLK_YMM  8, 32
    LOAD_DUAL_BLK_YMM 13, 64
    LOAD_DUAL_BLK_YMM 12, 96
    SIDCT_EVEN_YMM %2

    LOAD_DUAL_BLK_YMM 10,  16
    LOAD_DUAL_BLK_YMM  8,  48
    LOAD_DUAL_BLK_YMM 13,  80
    LOAD_DUAL_BLK_YMM 11, 112
    SIDCT_ODD_SHPK_YMM %3

    TRANSPOSE8x8W 8, 0, 1, 2, 4, 11, 9, 10, 3
    mova [rsp+256], m0
    mova [rsp+288], m2
    mova [rsp+320], m11
    mova [rsp+352], m10
    SWAP 8, 10
    SWAP 1, 8
    SWAP 4, 13
    SWAP 9, 12

%ifnstr %4
    paddw m10, [%4]
%endif
    SIDCT_EVEN_YMM %5

    mova m10, [rsp+256]
    mova m8,  [rsp+288]
    mova m13, [rsp+320]
    mova m11, [rsp+352]
    SIDCT_ODD_SHPK_YMM %6

    vpxor   m3, m3, m3
    vmovdqa m5, [%7]
    pmaxsw  m8,  m3
    pmaxsw  m0,  m3
    pmaxsw  m1,  m3
    pmaxsw  m2,  m3
    pmaxsw  m4,  m3
    pmaxsw  m11, m3
    pmaxsw  m9,  m3
    pmaxsw  m10, m3
    pminsw  m8,  m5
    pminsw  m0,  m5
    pminsw  m1,  m5
    pminsw  m2,  m5
    pminsw  m4,  m5
    pminsw  m11, m5
    pminsw  m9,  m5
    pminsw  m10, m5

    vpxor   m14, m14, m14
    vmovdqa [blk0q +  0], m14
    vmovdqa [blk0q + 32], m14
    vmovdqa [blk0q + 64], m14
    vmovdqa [blk0q + 96], m14
    vmovdqa [blk1q +  0], m14
    vmovdqa [blk1q + 32], m14
    vmovdqa [blk1q + 64], m14
    vmovdqa [blk1q + 96], m14

    lea          lsize3q, [lsizeq * 3]
    lea          blk0q,   [out0q + 16]
    cmp          blk0q,   out1q
    je           .horiz

    vmovdqu      [out0q],              xm8
    vmovdqu      [out0q + lsizeq],     xm0
    vmovdqu      [out0q + lsizeq * 2], xm1
    vmovdqu      [out0q + lsize3q],    xm2
    vextracti128 [out1q],              m8, 1
    vextracti128 [out1q + lsizeq],     m0, 1
    vextracti128 [out1q + lsizeq * 2], m1, 1
    vextracti128 [out1q + lsize3q],    m2, 1

    lea          out0q, [out0q + lsizeq * 4]
    lea          out1q, [out1q + lsizeq * 4]
    vmovdqu      [out0q],              xm4
    vmovdqu      [out0q + lsizeq],     xm11
    vmovdqu      [out0q + lsizeq * 2], xm9
    vmovdqu      [out0q + lsize3q],    xm10
    vextracti128 [out1q],              m4, 1
    vextracti128 [out1q + lsizeq],     m11, 1
    vextracti128 [out1q + lsizeq * 2], m9, 1
    vextracti128 [out1q + lsize3q],    m10, 1
    RET

.horiz:
    vmovdqu      [out0q],              m8
    vmovdqu      [out0q + lsizeq],     m0
    vmovdqu      [out0q + lsizeq * 2], m1
    vmovdqu      [out0q + lsize3q],    m2
    lea          out0q, [out0q + lsizeq * 4]
    vmovdqu      [out0q],              m4
    vmovdqu      [out0q + lsizeq],     m11
    vmovdqu      [out0q + lsizeq * 2], m9
    vmovdqu      [out0q + lsize3q],    m10
    RET
%endmacro

INIT_YMM avx2
SIMPLE_IDCT_PUT2_AVX2 10, pd_round_12_y, 12, "",     pd_round_19_y, 19, pw_1023_y
SIMPLE_IDCT_PUT2_AVX2 12, pd_round_15_y, 15, pw_2_y, "",            16, pw_4095_y

;-----------------------------------------------------------------------------
; 256-bit AVX2 simple_idct8 (pure, put, add) with true DC-only early exit.
; Packs all 8x32-bit pmaddwd intermediates per YMM with zero intermediate
; stack or block spills, bit-exact with simple_idct8_sse2/avx.
;-----------------------------------------------------------------------------
%macro SUMSUB_SHPK8_YMM 5 ; dst, a, b, tmp, shift
    vpsubd      %4, %2, %3
    vpaddd      %1, %2, %3
    vpsrad      %1, %1, %5
    vpsrad      %4, %4, %5
    vpackssdw   %1, %1, %4
%endmacro

; Runs full 2D 8-bit simple_idct into m0=[r0|r7], m1=[r1|r6], m2=[r2|r5], m3=[r3|r4].
; Expects m0..m3 = [blockq+0/32/64/96] and m4 = m1|m2|m3 already loaded. Uses 14 YMMs (m0..m13).
%macro SIMPLE_IDCT8_2D_FULL_AVX2 0
    ; Per-row DC-only mask & value (bit-exact with C idctRowCondDC shortcut)
    vextracti128 xm5, m4, 1
    vextracti128 xm6, m0, 1
    vpor        xm5, xm5, xm4
    vpor        xm5, xm5, xm6
    vpxor       xm6, xm6, xm6
    vpcmpeqw    xm12, xm5, xm6
    vpsllw      xm13, xm0, 3
    vpermq      m12, m12, 0x50          ; [mask[0..3] x2 | mask[4..7] x2]
    vpermq      m13, m13, 0x50          ; [dc[0..3]   x2 | dc[4..7]   x2]

    ; Interleave Pass 1: m0=e04={r0,r4}, m1=o15={r1,r5}, m2=e26={r2,r6}, m3=o37={r3,r7}
    vpunpcklwd  m4, m0, m2
    vpunpckhwd  m5, m0, m2
    vpunpcklwd  m6, m1, m3
    vpunpckhwd  m7, m1, m3
    vperm2i128  m0, m4, m5, 0x20        ; e04
    vperm2i128  m1, m4, m5, 0x31        ; o15
    vperm2i128  m2, m6, m7, 0x20        ; e26
    vperm2i128  m3, m6, m7, 0x31        ; o37

    ; Pass 1 Even (4 pmaddwd!) -> m4..m7 = a0..a3
    vpmaddwd    m4, m0, [w4_plus_w4_lo_y]
    vpmaddwd    m5, m0, [w4_min_w4_lo_y]
    vmovdqa     m10, [pd_round_11_y]
    vpmaddwd    m8, m2, [w2_plus_w6_y]
    vpmaddwd    m9, m2, [w6_min_w2_y]
    vpaddd      m4, m4, m10             ; t0 + round
    vpaddd      m5, m5, m10             ; t1 + round
    vpsubd      m7, m4, m8              ; a3 = t0 - u0
    vpaddd      m4, m4, m8              ; a0 = t0 + u0
    vpsubd      m6, m5, m9              ; a2 = t1 - u1
    vpaddd      m5, m5, m9              ; a1 = t1 + u1

    ; Pass 1 Odd -> m8..m11 = b0..b3
    vpmaddwd    m8,  m1, [w1_plus_w5_y]
    vpmaddwd    m0,  m3, [w3_plus_w7_lo_y]
    vpmaddwd    m9,  m1, [w3_min_w1_lo_y]
    vpmaddwd    m2,  m3, [w7_plus_w5_y]
    vpaddd      m8,  m8,  m0            ; b0
    vpsubd      m9,  m9,  m2            ; b1
    vpmaddwd    m10, m1, [w5_plus_w7_y]
    vpmaddwd    m0,  m3, [nw1_plus_w3_lo_y]
    vpmaddwd    m11, m1, [w7_plus_w3_lo_y]
    vpmaddwd    m2,  m3, [w5_plus_w1_y]
    vpaddd      m10, m10, m0            ; b2
    vpsubd      m11, m11, m2            ; b3

    ; Pass 1 Butterfly + Shift 11 + Pack + Per-row DC Shortcut Blend
    vpand       m13, m13, m12
    SUMSUB_SHPK8_YMM m0, m4, m8,  m1, 11
    SUMSUB_SHPK8_YMM m1, m5, m9,  m2, 11
    SUMSUB_SHPK8_YMM m2, m6, m10, m3, 11
    SUMSUB_SHPK8_YMM m3, m7, m11, m4, 11
    vpandn      m0, m12, m0
    vpandn      m1, m12, m1
    vpandn      m2, m12, m2
    vpandn      m3, m12, m3
    vpor        m0, m0, m13
    vpor        m1, m1, m13
    vpor        m2, m2, m13
    vpor        m3, m3, m13

    ; Fused 8x8 Transpose + Pass 2 Interleave -> {y0,y4}, {y1,y5}, {y2,y6}, {y3,y7}
    vpunpcklwd  m4,  m0, m1
    vpunpckhwd  m5,  m3, m2
    vpunpcklwd  m6,  m2, m3
    vpunpckhwd  m7,  m1, m0
    vpunpckldq  m8,  m4, m6             ; [y0[0..3],y1[0..3] | y4[0..3],y5[0..3]]
    vpunpckhdq  m9,  m4, m6             ; [y2[0..3],y3[0..3] | y6[0..3],y7[0..3]]
    vpunpckldq  m10, m5, m7             ; [y0[4..7],y1[4..7] | y4[4..7],y5[4..7]]
    vpunpckhdq  m11, m5, m7             ; [y2[4..7],y3[4..7] | y6[4..7],y7[4..7]]
    vperm2i128  m4,  m8, m10, 0x20      ; [y0[0..3],y1[0..3] | y0[4..7],y1[4..7]]
    vperm2i128  m5,  m8, m10, 0x31      ; [y4[0..3],y5[0..3] | y4[4..7],y5[4..7]]
    vperm2i128  m6,  m9, m11, 0x20      ; [y2[0..3],y3[0..3] | y2[4..7],y3[4..7]]
    vperm2i128  m7,  m9, m11, 0x31      ; [y6[0..3],y7[0..3] | y6[4..7],y7[4..7]]
    vpunpcklwd  m0,  m4, m5             ; e04 = {y0, y4}[0..7]
    vpunpckhwd  m1,  m4, m5             ; o15 = {y1, y5}[0..7]
    vpunpcklwd  m2,  m6, m7             ; e26 = {y2, y6}[0..7]
    vpunpckhwd  m3,  m6, m7             ; o37 = {y3, y7}[0..7]

    ; Add column rounding bias (+32 on y0)
    vpaddw      m0,  m0, [pw_32_0_y]

    ; Pass 2 Even (4 pmaddwd!) -> m4..m7 = a0..a3
    vpmaddwd    m4, m0, [w4_plus_w4_lo_y]
    vpmaddwd    m5, m0, [w4_min_w4_lo_y]
    vpmaddwd    m8, m2, [w2_plus_w6_y]
    vpmaddwd    m9, m2, [w6_min_w2_y]
    vpsubd      m7, m4, m8              ; a3
    vpaddd      m4, m4, m8              ; a0
    vpsubd      m6, m5, m9              ; a2
    vpaddd      m5, m5, m9              ; a1

    ; Pass 2 Odd -> m8..m11 = b0..b3
    vpmaddwd    m8,  m1, [w1_plus_w5_y]
    vpmaddwd    m0,  m3, [w3_plus_w7_lo_y]
    vpmaddwd    m9,  m1, [w3_min_w1_lo_y]
    vpmaddwd    m2,  m3, [w7_plus_w5_y]
    vpaddd      m8,  m8,  m0
    vpsubd      m9,  m9,  m2
    vpmaddwd    m10, m1, [w5_plus_w7_y]
    vpmaddwd    m0,  m3, [nw1_plus_w3_lo_y]
    vpmaddwd    m11, m1, [w7_plus_w3_lo_y]
    vpmaddwd    m2,  m3, [w5_plus_w1_y]
    vpaddd      m10, m10, m0
    vpsubd      m11, m11, m2

    ; Pass 2 Butterfly + Shift 20 + Pack + Row Order
    SUMSUB_SHPK8_YMM m0, m4, m8,  m12, 20
    SUMSUB_SHPK8_YMM m1, m5, m9,  m13, 20
    SUMSUB_SHPK8_YMM m2, m6, m10, m12, 20
    SUMSUB_SHPK8_YMM m3, m7, m11, m13, 20
    vpermq      m0, m0, 0xD8            ; [row0 | row7]
    vpermq      m1, m1, 0xD8            ; [row1 | row6]
    vpermq      m2, m2, 0xD8            ; [row2 | row5]
    vpermq      m3, m3, 0xD8            ; [row3 | row4]
%endmacro

%macro SIMPLE_IDCT8_ENTRY_DC_CHECK 1 ; full_target
    vmovdqu     m0, [blockq +  0]       ; [r0 | r1]
    vmovdqu     m1, [blockq + 32]       ; [r2 | r3]
    vmovdqu     m2, [blockq + 64]       ; [r4 | r5]
    vmovdqu     m3, [blockq + 96]       ; [r6 | r7]
    vpor        m4, m1, m2
    vpor        m4, m4, m3
    vpand       m5, m0, [pm_not_dc0_y]
    vpor        m5, m5, m4
    vptest      m5, m5
    jnz         %1
%endmacro

cglobal simple_idct8_full, 1, 2, 14, block
    SIMPLE_IDCT8_2D_FULL_AVX2
    vmovdqu      [blockq +   0], xm0
    vmovdqu      [blockq +  16], xm1
    vmovdqu      [blockq +  32], xm2
    vmovdqu      [blockq +  48], xm3
    vextracti128 [blockq +  64], m3, 1
    vextracti128 [blockq +  80], m2, 1
    vextracti128 [blockq +  96], m1, 1
    vextracti128 [blockq + 112], m0, 1
    RET

cglobal simple_idct8, 1, 2, 6, block
    SIMPLE_IDCT8_ENTRY_DC_CHECK mangle(private_prefix %+ _simple_idct8_full_avx2)
    movsx        r1d, word [blockq]
    shl          r1d, 3
    add          r1d, 32
    movsx        r1d, r1w
    imul         r1d, W4sh2_lo
    sar          r1d, 20
    vmovd        xm0, r1d
    vpbroadcastw m0,  xm0
    vmovdqu      [blockq +  0], m0
    vmovdqu      [blockq + 32], m0
    vmovdqu      [blockq + 64], m0
    vmovdqu      [blockq + 96], m0
    RET

cglobal simple_idct8_put_full, 3, 4, 14, pixels, lsize, block
    SIMPLE_IDCT8_2D_FULL_AVX2
    vpackuswb    m0,  m0, m1            ; lane0:[r0, r1], lane1:[r7, r6]
    vpackuswb    m2,  m2, m3            ; lane0:[r2, r3], lane1:[r5, r4]
    vextracti128 xm1, m0, 1             ; [r7, r6]
    vextracti128 xm3, m2, 1             ; [r5, r4]
    lea          r3,  [3 * lsizeq]
    lea          r2,  [pixelsq + 4 * lsizeq]
    movq         [pixelsq],              xm0
    movhps       [pixelsq + lsizeq],     xm0
    movq         [pixelsq + 2 * lsizeq], xm2
    movhps       [pixelsq + r3],         xm2
    movhps       [r2],                   xm3
    movq         [r2 + lsizeq],          xm3
    movhps       [r2 + 2 * lsizeq],      xm1
    movq         [r2 + r3],              xm1
    RET

cglobal simple_idct8_put, 3, 4, 6, pixels, lsize, block
    SIMPLE_IDCT8_ENTRY_DC_CHECK mangle(private_prefix %+ _simple_idct8_put_full_avx2)
    movsx        r3d, word [blockq]
    shl          r3d, 3
    add          r3d, 32
    movsx        r3d, r3w
    imul         r3d, W4sh2_lo
    sar          r3d, 20
    vmovd        xm0, r3d
    vpackuswb    xm0, xm0, xm0
    vpbroadcastb xm0, xm0
    lea          r3,  [3 * lsizeq]
    lea          r2,  [pixelsq + 4 * lsizeq]
    movq         [pixelsq],              xm0
    movq         [pixelsq + lsizeq],     xm0
    movq         [pixelsq + 2 * lsizeq], xm0
    movq         [pixelsq + r3],         xm0
    movq         [r2],                   xm0
    movq         [r2 + lsizeq],          xm0
    movq         [r2 + 2 * lsizeq],      xm0
    movq         [r2 + r3],              xm0
    RET

cglobal simple_idct8_add_full, 3, 4, 14, pixels, lsize, block
    SIMPLE_IDCT8_2D_FULL_AVX2
    lea          r3,  [3 * lsizeq]
    lea          r2,  [pixelsq + 4 * lsizeq]
    vmovq        xm4, [pixelsq]
    vmovhps      xm4, xm4, [r2 + r3]
    vmovq        xm5, [pixelsq + lsizeq]
    vmovhps      xm5, xm5, [r2 + 2 * lsizeq]
    vmovq        xm6, [pixelsq + 2 * lsizeq]
    vmovhps      xm6, xm6, [r2 + lsizeq]
    vmovq        xm7, [pixelsq + r3]
    vmovhps      xm7, xm7, [r2]
    vpmovzxbw    m4,  xm4
    vpmovzxbw    m5,  xm5
    vpmovzxbw    m6,  xm6
    vpmovzxbw    m7,  xm7
    vpaddsw      m0,  m0, m4
    vpaddsw      m1,  m1, m5
    vpaddsw      m2,  m2, m6
    vpaddsw      m3,  m3, m7
    vpackuswb    m0,  m0, m1
    vpackuswb    m2,  m2, m3
    vextracti128 xm1, m0, 1
    vextracti128 xm3, m2, 1
    movq         [pixelsq],              xm0
    movhps       [pixelsq + lsizeq],     xm0
    movq         [pixelsq + 2 * lsizeq], xm2
    movhps       [pixelsq + r3],         xm2
    movhps       [r2],                   xm3
    movq         [r2 + lsizeq],          xm3
    movhps       [r2 + 2 * lsizeq],      xm1
    movq         [r2 + r3],              xm1
    RET

cglobal simple_idct8_add, 3, 4, 6, pixels, lsize, block
    SIMPLE_IDCT8_ENTRY_DC_CHECK mangle(private_prefix %+ _simple_idct8_add_full_avx2)
    movsx        r3d, word [blockq]
    shl          r3d, 3
    add          r3d, 32
    movsx        r3d, r3w
    imul         r3d, W4sh2_lo
    sar          r3d, 20
    vmovd        xm0, r3d
    vpbroadcastw m0,  xm0
    lea          r3,  [3 * lsizeq]
    lea          r2,  [pixelsq + 4 * lsizeq]
    vmovq        xm1, [pixelsq]
    vmovhps      xm1, xm1, [pixelsq + lsizeq]
    vmovq        xm2, [pixelsq + 2 * lsizeq]
    vmovhps      xm2, xm2, [pixelsq + r3]
    vmovq        xm3, [r2]
    vmovhps      xm3, xm3, [r2 + lsizeq]
    vmovq        xm4, [r2 + 2 * lsizeq]
    vmovhps      xm4, xm4, [r2 + r3]
    vpmovzxbw    m1,  xm1
    vpmovzxbw    m2,  xm2
    vpmovzxbw    m3,  xm3
    vpmovzxbw    m4,  xm4
    vpaddsw      m1,  m1, m0
    vpaddsw      m2,  m2, m0
    vpaddsw      m3,  m3, m0
    vpaddsw      m4,  m4, m0
    vpackuswb    m1,  m1, m2            ; lane0:[r0, r2], lane1:[r1, r3]
    vpackuswb    m3,  m3, m4            ; lane0:[r4, r6], lane1:[r5, r7]
    vextracti128 xm2, m1, 1
    vextracti128 xm4, m3, 1
    movq         [pixelsq],              xm1
    movq         [pixelsq + lsizeq],     xm2
    movhps       [pixelsq + 2 * lsizeq], xm1
    movhps       [pixelsq + r3],         xm2
    movq         [r2],                   xm3
    movq         [r2 + lsizeq],          xm4
    movhps       [r2 + 2 * lsizeq],      xm3
    movhps       [r2 + r3],              xm4
    RET

%endif ; HAVE_AVX2_EXTERNAL

%endif
