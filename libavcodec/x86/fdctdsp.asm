;******************************************************************************
;* x86-64 AVX2 10-bit (bit-exact) and 8-bit forward DCT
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

fdct_pw_1:       times 16 dw 1
fdct_c_y2:       times 8 dw    4433,  10703
fdct_c_y6:       times 8 dw  -10704,   4433
fdct_c_y7_ab:    times 8 dw  -11363,   9633
fdct_c_y7_cd:    times 8 dw   -6436,   2260
fdct_c_y5_ab:    times 8 dw    9633,   2261
fdct_c_y5_cd:    times 8 dw  -11362,   6437
fdct_c_y3_ab:    times 8 dw   -6436, -11362
fdct_c_y3_cd:    times 8 dw   -2259,   9633
fdct_c_y1_ab:    times 8 dw    2260,   6437
fdct_c_y1_cd:    times 8 dw    9633,  11363
fdct_pd_rnd2:    times 8 dd 2
fdct_pd_rnd11:   times 8 dd 1024
fdct_pd_rnd12:   times 8 dd 2048
fdct_pd_rnd15:   times 8 dd 16384

SECTION .text

%macro TRANSPOSE8x8W_XMM 12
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

; %1 = pass1_bits (1 for 10-bit, 2 for 8-bit)
; %2 = pass1_shift (12 for 10-bit, 11 for 8-bit)
%macro FDCT_AVX2_IMPL 2
    vmovdqu      xm0, [blockq +  0]
    vmovdqu      xm1, [blockq + 16]
    vmovdqu      xm2, [blockq + 32]
    vmovdqu      xm3, [blockq + 48]
    vmovdqu      xm4, [blockq + 64]
    vmovdqu      xm5, [blockq + 80]
    vmovdqu      xm6, [blockq + 96]
    vmovdqu      xm7, [blockq + 112]

    TRANSPOSE8x8W_XMM xm0, xm1, xm2, xm3, xm4, xm5, xm6, xm7, xm8, xm9, xm10, xm11

    ; -------- Pass 1 (rows, now in xm0..xm7) --------
    vpsubw       xm8,  xm3, xm4
    vpsubw       xm9,  xm2, xm5
    vpsubw       xm10, xm1, xm6
    vpsubw       xm11, xm0, xm7

    vpunpcklwd   xm12, xm8,  xm9
    vpunpckhwd   xm13, xm8,  xm9
    vinserti128  m8,   m12,  xm13, 1     ; ym_ab
    vpunpcklwd   xm12, xm10, xm11
    vpunpckhwd   xm13, xm10, xm11
    vinserti128  m9,   m12,  xm13, 1     ; ym_cd

    vpaddw       xm0,  xm0, xm7          ; t0
    vpaddw       xm1,  xm1, xm6          ; t1
    vpaddw       xm2,  xm2, xm5          ; t2
    vpaddw       xm3,  xm3, xm4          ; t3

    vpaddw       xm4,  xm0, xm3          ; t10
    vpsubw       xm0,  xm0, xm3          ; t13
    vpaddw       xm5,  xm1, xm2          ; t11
    vpsubw       xm1,  xm1, xm2          ; t12

    vpunpcklwd   xm12, xm1, xm0
    vpunpckhwd   xm13, xm1, xm0
    vinserti128  m10,  m12, xm13, 1      ; ym_t12_13

    vpaddw       xm0,  xm4, xm5
    vpsubw       xm4,  xm4, xm5
    vpsllw       xm0,  xm0, %1           ; y0
    vpsllw       xm4,  xm4, %1           ; y4

    vmovdqa      m13,  [fdct_pd_rnd%2]

    vpmaddwd     m11,  m10, [fdct_c_y2]
    vpaddd       m11,  m11, m13
    vpsrad       m11,  m11, %2
    vextracti128 xm12, m11, 1
    vpackssdw    xm2,  xm11, xm12        ; y2

    vpmaddwd     m11,  m10, [fdct_c_y6]
    vpaddd       m11,  m11, m13
    vpsrad       m11,  m11, %2
    vextracti128 xm12, m11, 1
    vpackssdw    xm6,  xm11, xm12        ; y6

    vpmaddwd     m10,  m8,  [fdct_c_y7_ab]
    vpmaddwd     m11,  m9,  [fdct_c_y7_cd]
    vpaddd       m10,  m10, m11
    vpaddd       m10,  m10, m13
    vpsrad       m10,  m10, %2
    vextracti128 xm12, m10, 1
    vpackssdw    xm7,  xm10, xm12        ; y7

    vpmaddwd     m10,  m8,  [fdct_c_y5_ab]
    vpmaddwd     m11,  m9,  [fdct_c_y5_cd]
    vpaddd       m10,  m10, m11
    vpaddd       m10,  m10, m13
    vpsrad       m10,  m10, %2
    vextracti128 xm12, m10, 1
    vpackssdw    xm5,  xm10, xm12        ; y5

    vpmaddwd     m10,  m8,  [fdct_c_y3_ab]
    vpmaddwd     m11,  m9,  [fdct_c_y3_cd]
    vpaddd       m10,  m10, m11
    vpaddd       m10,  m10, m13
    vpsrad       m10,  m10, %2
    vextracti128 xm12, m10, 1
    vpackssdw    xm3,  xm10, xm12        ; y3

    vpmaddwd     m10,  m8,  [fdct_c_y1_ab]
    vpmaddwd     m11,  m9,  [fdct_c_y1_cd]
    vpaddd       m10,  m10, m11
    vpaddd       m10,  m10, m13
    vpsrad       m10,  m10, %2
    vextracti128 xm12, m10, 1
    vpackssdw    xm1,  xm10, xm12        ; y1

    ; -------- Transpose between passes --------
    TRANSPOSE8x8W_XMM xm0, xm1, xm2, xm3, xm4, xm5, xm6, xm7, xm8, xm9, xm10, xm11

    ; -------- Pass 2 (columns, overflow-free exact integer factorization) --------
    vpsubw       xm8,  xm3, xm4          ; a
    vpsubw       xm9,  xm2, xm5          ; b
    vpsubw       xm10, xm1, xm6          ; c
    vpsubw       xm11, xm0, xm7          ; d

    vpunpcklwd   xm12, xm8,  xm9
    vpunpckhwd   xm13, xm8,  xm9
    vinserti128  m8,   m12,  xm13, 1     ; ym_ab
    vpunpcklwd   xm12, xm10, xm11
    vpunpckhwd   xm13, xm10, xm11
    vinserti128  m9,   m12,  xm13, 1     ; ym_cd

    ; Even AC differences: d12=r1-r2, d03=r0-r3, d65=r6-r5, d74=r7-r4
    vpsubw       xm10, xm1, xm2
    vpsubw       xm11, xm0, xm3
    vpunpcklwd   xm12, xm10, xm11
    vpunpckhwd   xm13, xm10, xm11
    vinserti128  m10,  m12,  xm13, 1     ; ym_d12_03

    vpsubw       xm11, xm6, xm5
    vpsubw       xm12, xm7, xm4
    vpunpcklwd   xm13, xm11, xm12
    vpunpckhwd   xm11, xm11, xm12
    vinserti128  m11,  m13,  xm11, 1     ; ym_d65_74

    ; Even DC/Nyquist in exact 32-bit via vpmaddwd(..., pw_1)
    vmovdqa      m13,  [fdct_pw_1]
    vpunpcklwd   xm12, xm0, xm7
    vpunpckhwd   xm0,  xm0, xm7
    vinserti128  m12,  m12, xm0, 1
    vpmaddwd     m12,  m12, m13          ; r0 + r7

    vpunpcklwd   xm0,  xm3, xm4
    vpunpckhwd   xm3,  xm3, xm4
    vinserti128  m0,   m0,  xm3, 1
    vpmaddwd     m0,   m0,  m13          ; r3 + r4
    vpaddd       m12,  m12, m0           ; tmp10

    vpunpcklwd   xm0,  xm1, xm6
    vpunpckhwd   xm1,  xm1, xm6
    vinserti128  m0,   m0,  xm1, 1
    vpmaddwd     m0,   m0,  m13          ; r1 + r6

    vpunpcklwd   xm3,  xm2, xm5
    vpunpckhwd   xm2,  xm2, xm5
    vinserti128  m3,   m3,  xm2, 1
    vpmaddwd     m3,   m3,  m13          ; r2 + r5
    vpaddd       m0,   m0,  m3           ; tmp11

    vmovdqa      m13,  [fdct_pd_rnd2]
    vpaddd       m1,   m12, m0
    vpsubd       m3,   m12, m0
    vpaddd       m1,   m1,  m13
    vpsrad       m1,   m1,  2
    vextracti128 xm2,  m1,  1
    vpackssdw    xm0,  xm1, xm2          ; y0

    vpaddd       m3,   m3,  m13
    vpsrad       m3,   m3,  2
    vextracti128 xm2,  m3,  1
    vpackssdw    xm4,  xm3, xm2          ; y4

    vmovdqa      m13,  [fdct_pd_rnd15]

    ; y2 = (d12*4433 + d03*10703) + (d65*4433 + d74*10703)
    vpmaddwd     m1,   m10, [fdct_c_y2]
    vpmaddwd     m2,   m11, [fdct_c_y2]
    vpaddd       m1,   m1,  m2
    vpaddd       m1,   m1,  m13
    vpsrad       m1,   m1,  15
    vextracti128 xm2,  m1,  1
    vpackssdw    xm2,  xm1, xm2          ; y2

    ; y6 = (d12*(-10704) + d03*4433) + (d65*(-10704) + d74*4433)
    vpmaddwd     m1,   m10, [fdct_c_y6]
    vpmaddwd     m3,   m11, [fdct_c_y6]
    vpaddd       m1,   m1,  m3
    vpaddd       m1,   m1,  m13
    vpsrad       m1,   m1,  15
    vextracti128 xm3,  m1,  1
    vpackssdw    xm6,  xm1, xm3          ; y6

    ; Odd outputs
    vpmaddwd     m10,  m8,  [fdct_c_y7_ab]
    vpmaddwd     m11,  m9,  [fdct_c_y7_cd]
    vpaddd       m10,  m10, m11
    vpaddd       m10,  m10, m13
    vpsrad       m10,  m10, 15
    vextracti128 xm12, m10, 1
    vpackssdw    xm7,  xm10, xm12        ; y7

    vpmaddwd     m10,  m8,  [fdct_c_y5_ab]
    vpmaddwd     m11,  m9,  [fdct_c_y5_cd]
    vpaddd       m10,  m10, m11
    vpaddd       m10,  m10, m13
    vpsrad       m10,  m10, 15
    vextracti128 xm12, m10, 1
    vpackssdw    xm5,  xm10, xm12        ; y5

    vpmaddwd     m10,  m8,  [fdct_c_y3_ab]
    vpmaddwd     m11,  m9,  [fdct_c_y3_cd]
    vpaddd       m10,  m10, m11
    vpaddd       m10,  m10, m13
    vpsrad       m10,  m10, 15
    vextracti128 xm12, m10, 1
    vpackssdw    xm3,  xm10, xm12        ; y3

    vpmaddwd     m10,  m8,  [fdct_c_y1_ab]
    vpmaddwd     m11,  m9,  [fdct_c_y1_cd]
    vpaddd       m10,  m10, m11
    vpaddd       m10,  m10, m13
    vpsrad       m10,  m10, 15
    vextracti128 xm12, m10, 1
    vpackssdw    xm1,  xm10, xm12        ; y1

    vmovdqu      [blockq +  0], xm0
    vmovdqu      [blockq + 16], xm1
    vmovdqu      [blockq + 32], xm2
    vmovdqu      [blockq + 48], xm3
    vmovdqu      [blockq + 64], xm4
    vmovdqu      [blockq + 80], xm5
    vmovdqu      [blockq + 96], xm6
    vmovdqu      [blockq + 112], xm7
%endmacro

INIT_YMM avx2
cglobal fdct_10, 1, 1, 14, block
    FDCT_AVX2_IMPL 1, 12
    RET

INIT_YMM avx2
cglobal fdct_8, 1, 1, 14, block
    FDCT_AVX2_IMPL 2, 11
    RET

%endif
