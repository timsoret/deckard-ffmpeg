;******************************************************************************
;* VP9 10/12-bit inverse transform x86-64 AVX2 optimizations
;*
;* Copyright (C) 2026 Deckard Media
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

pd_table:
pd_804:      dd 804
pd_1606:     dd 1606
pd_2404:     dd 2404
pd_3196:     dd 3196
pd_3981:     dd 3981
pd_4756:     dd 4756
pd_5283:     dd 5283
pd_5520:     dd 5520
pd_6270:     dd 6270
pd_7005:     dd 7005
pd_7723:     dd 7723
pd_8423:     dd 8423
pd_9102:     dd 9102
pd_9760:     dd 9760
pd_9929:     dd 9929
pd_10394:    dd 10394
pd_11003:    dd 11003
pd_11585:    dd 11585
pd_12140:    dd 12140
pd_12665:    dd 12665
pd_13160:    dd 13160
pd_13377:    dd 13377
pd_13623:    dd 13623
pd_14053:    dd 14053
pd_14449:    dd 14449
pd_14811:    dd 14811
pd_15137:    dd 15137
pd_15212:    dd 15212
pd_15426:    dd 15426
pd_15679:    dd 15679
pd_15893:    dd 15893
pd_16069:    dd 16069
pd_16207:    dd 16207
pd_16305:    dd 16305
pd_16364:    dd 16364
pd_8192:     dd 8192
pd_3fff:     dd 0x3fff
pd_8:        dd 8
pd_16:       dd 16
pd_32:       dd 32
pw_clip10:   times 2 dw 0x7c00
pw_clip12:   times 2 dw 0x7000
pd_clip10_4: dd (0x7c00 << 4) + 8
pd_clip10_5: dd (0x7c00 << 5) + 16
pd_clip10_6: dd (0x7c00 << 6) + 32
pd_139264:   dd (8 << 14) + 8192
pd_270336:   dd (16 << 14) + 8192
pd_532480:   dd (32 << 14) + 8192
pw_1023_d:   times 2 dw 1023
pw_4095_d:   times 2 dw 4095

ALIGN 32
pw_4095_x:     times 8 dw  4095
pw_m4095_x:    times 8 dw -4095
; Constants for 32x32 sub2
pd_sub2_s1:    dd 16364,   804, 16364,   804, 16364,   804, 16364,   804
pd_rev8:       dd 7, 6, 5, 4, 3, 2, 1, 0
; Constants for 10-bit 4x4 2-YMM transforms
pd4_idct_c1:     times 4 dd  11585
                 times 4 dd   6270
pd4_idct_c2:     times 4 dd  11585
                 times 4 dd  15137
pd4_adst_01_c0:  times 4 dd   5283
                 times 4 dd   9929
pd4_adst_01_c1:  times 4 dd  13377
                 times 4 dd  13377
pd4_adst_01_c2:  times 4 dd  15212
                 times 4 dd  -5283
pd4_adst_01_c3:  times 4 dd   9929
                 times 4 dd -15212
pd4_adst_23_c0:  times 4 dd  13377
                 times 4 dd  15212
pd4_adst_23_c1:  times 4 dd      0
                 times 4 dd -13377
pd4_adst_23_c2:  times 4 dd -13377
                 times 4 dd   9929
pd4_adst_23_c3:  times 4 dd  13377
                 times 4 dd  -5283
; Constants for 12-bit 4x4 2-YMM transforms
pw4_idct_a:    times 4 dw 11585, -11585
               times 4 dw  6270, -15137
pw4_idct_b:    times 4 dw 11585,  11585
               times 4 dw 15137,   6270
pw4_adst_01a:  times 4 dw  5283,  13377
               times 4 dw  9929,  13377
pw4_adst_01b:  times 4 dw 15212,   9929
               times 4 dw -5283, -15212
pw4_adst_23a:  times 4 dw 13377,      0
               times 4 dw 15212, -13377
pw4_adst_23b:  times 4 dw -13377, 13377
               times 4 dw  9929,  -5283

; 12-bit packed int16 coefficient pairs for 256-bit vpmaddwd split
pw12_table:
pw_804_m16364:    dw   804, -16364
pw_16364_804:     dw 16364,    804
pw_1606_m16305:   dw  1606, -16305
pw_16305_1606:    dw 16305,   1606
pw_3196_m16069:   dw  3196, -16069
pw_16069_3196:    dw 16069,   3196
pw_m16069_m3196:  dw -16069, -3196
pw_16069_m3196:   dw 16069,  -3196
pw_3196_16069:    dw  3196,  16069
pw_3981_m15893:   dw  3981, -15893
pw_15893_3981:    dw 15893,   3981
pw_6270_m15137:   dw  6270, -15137
pw_15137_6270:    dw 15137,   6270
pw_m15137_m6270:  dw -15137, -6270
pw_15137_m6270:   dw 15137,  -6270
pw_6270_15137:    dw  6270,  15137
pw_7005_m14811:   dw  7005, -14811
pw_14811_7005:    dw 14811,   7005
pw_7723_m14449:   dw  7723, -14449
pw_14449_7723:    dw 14449,   7723
pw_9760_m13160:   dw  9760, -13160
pw_13160_9760:    dw 13160,   9760
pw_12140_m11003:  dw 12140, -11003
pw_11003_12140:   dw 11003,  12140
pw_12665_m10394:  dw 12665, -10394
pw_10394_12665:   dw 10394,  12665
pw_13623_m9102:   dw 13623,  -9102
pw_9102_13623:    dw  9102,  13623
pw_m9102_m13623:  dw -9102, -13623
pw_9102_m13623:   dw  9102, -13623
pw_13623_9102:    dw 13623,   9102
pw_14053_m8423:   dw 14053,  -8423
pw_8423_14053:    dw  8423,  14053
pw_15426_m5520:   dw 15426,  -5520
pw_5520_15426:    dw  5520,  15426
pw_15679_m4756:   dw 15679,  -4756
pw_4756_15679:    dw  4756,  15679
pw_16207_m2404:   dw 16207,  -2404
pw_2404_16207:    dw  2404,  16207

SECTION .text

%define o_base (pd_table + 128)
%define o(x) (r5 - o_base + (x))
%define m(x) mangle(private_prefix %+ _ %+ x %+ SUFFIX)

;==============================================================================
; Common helper macros (10-bit 32-bit exact via vpmulld)
;==============================================================================

; dst1 = (src1 * c1 - src2 * c2 + rnd) >> 14
; dst2 = (src1 * c2 + src2 * c1 + rnd) >> 14
; If %6 is '_', skip rounding & shift.
; If %9 == 1: dst2 = (rnd - src1 * c2 - src2 * c1) >> 14
%macro ITX_MULSUB_2D 8-9 0 ; s1, s2, tmp1, tmp2, tmp3, rnd, c1, c2, inv_dst2
%if %8 < 32
    pmulld       m%4, m%1, m%8
    pmulld       m%3, m%2, m%8
%else
    vpbroadcastd m%3, [o(pd_%8)]
    pmulld       m%4, m%1, m%3
    pmulld       m%3, m%2, m%3
%endif
%if %7 < 32
    pmulld       m%1, m%1, m%7
    pmulld       m%2, m%2, m%7
%else
    vpbroadcastd m%5, [o(pd_%7)]
    pmulld       m%1, m%1, m%5
    pmulld       m%2, m%2, m%5
%endif
%if %9
    psubd        m%4, m%6, m%4
    psubd        m%2, m%4, m%2
%else
%ifnum %6
    paddd        m%4, m%6
%endif
    paddd        m%2, m%4
%endif
%ifnum %6
    paddd        m%1, m%6
%endif
    psubd        m%1, m%3
%ifnum %6
    psrad        m%2, 14
    psrad        m%1, 14
%endif
%endmacro

; 8x8 dword transpose in-register without SWAP aliasing (m%1..m%8 = c0..c7)
%macro TRANSPOSE8x8D_NS 9 ; r0..r7, tmp
    punpckhdq    m%9, m%1, m%2
    punpckldq    m%1, m%1, m%2
    punpckhdq    m%2, m%3, m%4
    punpckldq    m%3, m%3, m%4
    punpckhdq    m%4, m%5, m%6
    punpckldq    m%5, m%5, m%6
    punpckhdq    m%6, m%7, m%8
    punpckldq    m%7, m%7, m%8
    punpckhqdq   m%8, m%1, m%3
    punpcklqdq   m%1, m%1, m%3
    punpcklqdq   m%3, m%9, m%2
    punpckhqdq   m%9, m%9, m%2
    punpckhqdq   m%2, m%5, m%7
    punpcklqdq   m%5, m%5, m%7
    punpcklqdq   m%7, m%4, m%6
    punpckhqdq   m%4, m%4, m%6
    vperm2i128   m%6, m%8, m%2, 0x31 ; c5
    vinserti128  m%2, m%8, xm%2, 1   ; c1
    vperm2i128   m%8, m%9, m%4, 0x31 ; c7
    vinserti128  m%4, m%9, xm%4, 1   ; c3
    vperm2i128   m%9, m%1, m%5, 0x31 ; c4
    vinserti128  m%1, m%1, xm%5, 1   ; c0
    mova         m%5, m%9            ; c4
    vperm2i128   m%9, m%3, m%7, 0x31 ; c6
    vinserti128  m%3, m%3, xm%7, 1   ; c2
    mova         m%7, m%9            ; c6
%endmacro

; Write 2 rows of 8 10-bit pixels (each row = 8 dwords in rA, rB already biased with clip10_shift)
%macro WRITE_2x8_10 7 ; rA, rB, shift, clip_reg, tmp1, dst_off0, dst_off1
    psrad        m%1, %3
    psrad        m%2, %3
    packssdw     m%1, m%1, m%2
    vpermq       m%1, m%1, q3120
    movu        xm%5, [%6]
    vinserti128  m%5, m%5, [%7], 1
    paddsw       m%5, m%1
    psubusw      m%5, m%4
    movu        [%6], xm%5
    vextracti128 [%7], m%5, 1
%endmacro

;==============================================================================
; 10-bit 4x4 IWHT / IDCT / IADST (INIT_XMM avx2 — zero emms, 100% bitexact!)
;==============================================================================

%macro IWHT4_AVX2 2 ; bpp, max_pixel
INIT_XMM avx2
cglobal vp9_iwht_iwht_4x4_add_%1, 3, 4, 8, dst, stride, coef, stride3
    mova          m0, [coefq+16*0]
    mova          m1, [coefq+16*1]
    mova          m2, [coefq+16*2]
    mova          m3, [coefq+16*3]
    pxor          m6, m6
    mova   [coefq+16*0], m6
    mova   [coefq+16*1], m6
    mova   [coefq+16*2], m6
    mova   [coefq+16*3], m6
    psrad         m0, 2
    psrad         m1, 2
    psrad         m2, 2
    psrad         m3, 2
    ; IWHT 1D pass 1 (in0=m0, in1=m1, in2=m2, in3=m3 -> t0=m0, t1=m3, t2=m1, t3=m2)
    paddd         m0, m1            ; t0 += t2
    psubd         m2, m3            ; t3 -= t1
    psubd         m4, m0, m2
    psrad         m4, 1             ; t4 = (t0 - t3) >> 1
    psubd         m3, m4, m3        ; out1 = t4 - t1
    psubd         m1, m4, m1        ; out2 = t4 - t2
    psubd         m0, m3            ; out0 = t0 - out1
    paddd         m2, m1            ; out3 = t3 + out2
    ; Transpose 4x4D (m0=out0, m3=out1, m1=out2, m2=out3)
    TRANSPOSE4x4D  0, 3, 1, 2, 4
    ; Now m0=r0, m3=r1, m1=r2, m2=r3 -> pass 2 (t0=m0, t1=m2, t2=m3, t3=m1)
    paddd         m0, m3
    psubd         m1, m2
    psubd         m4, m0, m1
    psrad         m4, 1
    psubd         m2, m4, m2        ; out1
    psubd         m3, m4, m3        ; out2
    psubd         m0, m2            ; out0
    paddd         m1, m3            ; out3
    packssdw      m0, m2            ; row0 | row1
    packssdw      m3, m1            ; row2 | row3
    lea     stride3q, [strideq*3]
    movq          m4, [dstq+strideq*0]
    movhps        m4, [dstq+strideq*1]
    movq          m5, [dstq+strideq*2]
    movhps        m5, [dstq+stride3q ]
    vpbroadcastd  m7, [pw_%2_d]
    paddsw        m4, m0
    paddsw        m5, m3
    pmaxsw        m4, m6
    pmaxsw        m5, m6
    pminsw        m4, m7
    pminsw        m5, m7
    movq   [dstq+strideq*0], m4
    movhps [dstq+strideq*1], m4
    movq   [dstq+strideq*2], m5
    movhps [dstq+stride3q ], m5
    RET
%endmacro

IWHT4_AVX2 10, 1023
IWHT4_AVX2 12, 4095

; 6-instruction 4x4D transpose on 2 YMMs (m0=[r0|r1], m1=[r2|r3] -> m0=[c0|c1], m1=[c2|c3])
%macro TRANSPOSE4x4D_2YMM 0
    punpckldq     m2, m0, m1
    punpckhdq     m3, m0, m1
    vpermq        m0, m2, q3120
    vpermq        m1, m3, q3120
    pshufd        m0, m0, q3120
    pshufd        m1, m1, q3120
%endmacro

; 10-bit 4x4 2-YMM IDCT / IADST (ONLY 6 YMMs m0..m5 -> ZERO Win64 GP/XMM saves!)
%macro IDCT4_1D_10_YMM 0
    mova          m4, [pd4_idct_c1]
    mova          m5, [pd4_idct_c2]
    pmulld        m2, m0, m4            ; [r0*11585 | r1*6270]
    pmulld        m3, m1, m5            ; [r2*11585 | r3*15137]
    pmulld        m0, m0, m5            ; [r0*11585 | r1*15137]
    pmulld        m1, m1, m4            ; [r2*11585 | r3*6270]
    vpbroadcastd  m4, [pd_8192]
    psubd         m2, m2, m3
    paddd         m0, m0, m1
    paddd         m2, m4
    paddd         m0, m4
    psrad         m2, 14                ; [t1 | t2]
    psrad         m0, 14                ; [t0 | t3]
    vperm2i128    m3, m0, m2, 0x20      ; [t0 | t1]
    vperm2i128    m1, m0, m2, 0x31      ; [t3 | t2]
    paddd         m0, m3, m1            ; [out0 | out1]
    psubd         m1, m3, m1            ; [out3 | out2]
    vperm2i128    m1, m1, m1, 0x01      ; [out2 | out3]
%endmacro

%macro IADST4_1D_10_YMM 0
    vperm2i128    m2, m0, m0, 0x00      ; [in0 | in0]
    vperm2i128    m3, m0, m0, 0x11      ; [in1 | in1]
    vperm2i128    m4, m1, m1, 0x00      ; [in2 | in2]
    vperm2i128    m5, m1, m1, 0x11      ; [in3 | in3]
    pmulld        m0, m2, [pd4_adst_01_c0]
    pmulld        m1, m3, [pd4_adst_01_c1]
    paddd         m0, m1
    pmulld        m1, m4, [pd4_adst_01_c2]
    paddd         m0, m1
    pmulld        m1, m5, [pd4_adst_01_c3]
    paddd         m0, m1
    pmulld        m2, m2, [pd4_adst_23_c0]
    pmulld        m3, m3, [pd4_adst_23_c1]
    paddd         m1, m2, m3
    pmulld        m4, m4, [pd4_adst_23_c2]
    paddd         m1, m4
    pmulld        m5, m5, [pd4_adst_23_c3]
    paddd         m1, m5
    vpbroadcastd  m2, [pd_8192]
    paddd         m0, m2
    paddd         m1, m2
    psrad         m0, 14                ; [out0 | out1]
    psrad         m1, 14                ; [out2 | out3]
%endmacro

%macro STORE_4x4_10_YMM 0
    vpbroadcastd  m4, [pd_clip10_4]
    paddd         m0, m4
    paddd         m1, m4
    psrad         m0, 4
    psrad         m1, 4
    packssdw      m0, m0, m1            ; [r0_w, r2_w | r1_w, r3_w]
    vpermq        m0, m0, q3120         ; [r0_w, r1_w | r2_w, r3_w]
    lea           r3, [strideq*3]
    vpbroadcastd  m4, [pw_clip10]
    movq         xm2, [dstq+strideq*0]
    movhps       xm2, [dstq+strideq*1]
    movq         xm3, [dstq+strideq*2]
    movhps       xm3, [dstq+r3       ]
    vinserti128   m2, m2, xm3, 1
    paddsw        m2, m0
    psubusw       m2, m4
    vextracti128 xm3, m2, 1
    movq   [dstq+strideq*0], xm2
    movhps [dstq+strideq*1], xm2
    movq   [dstq+strideq*2], xm3
    movhps [dstq+r3       ], xm3
%endmacro

INIT_YMM avx2
cglobal vp9_idct_idct_4x4_add_10, 4, 4, 6, dst, stride, coef, eob
    cmp         eobd, 1
    jg .full
    imul         r3d, [coefq], 11585
    mov   dword [coefq], 0
    vpbroadcastd xm3, [pw_clip10]
    add          r3d, 8192
    sar          r3d, 14
    imul         r3d, 11585
    lea        coefq, [strideq*3]
    add          r3d, 139264            ; (8 << 14) + 8192
    sar          r3d, 18
    movd         xm2, r3d
    vpbroadcastw xm2, xm2
    paddsw       xm2, xm3
    movq         xm0, [dstq+strideq*0]
    movhps       xm0, [dstq+strideq*1]
    movq         xm1, [dstq+strideq*2]
    movhps       xm1, [dstq+coefq    ]
    paddsw       xm0, xm2
    paddsw       xm1, xm2
    psubusw      xm0, xm3
    psubusw      xm1, xm3
    movq   [dstq+strideq*0], xm0
    movhps [dstq+strideq*1], xm0
    movq   [dstq+strideq*2], xm1
    movhps [dstq+coefq    ], xm1
    RET
.full:
    mova          m0, [coefq+32*0]
    mova          m1, [coefq+32*1]
    pxor          m2, m2
    mova   [coefq+32*0], m2
    mova   [coefq+32*1], m2
    IDCT4_1D_10_YMM
    TRANSPOSE4x4D_2YMM
    IDCT4_1D_10_YMM
    STORE_4x4_10_YMM
    RET

%macro IADST4_10_FN 4 ; n1, m1, n2, m2
INIT_YMM avx2
cglobal vp9_%1_%3_4x4_add_10, 3, 4, 6, dst, stride, coef
    mova          m0, [coefq+32*0]
    mova          m1, [coefq+32*1]
    pxor          m2, m2
    mova   [coefq+32*0], m2
    mova   [coefq+32*1], m2
    %2_1D_10_YMM
    TRANSPOSE4x4D_2YMM
    %4_1D_10_YMM
    STORE_4x4_10_YMM
    RET
%endmacro

IADST4_10_FN idct,  IDCT4,  iadst, IADST4
IADST4_10_FN iadst, IADST4, idct,  IDCT4
IADST4_10_FN iadst, IADST4, iadst, IADST4

;==============================================================================
; 10-bit 8x8 IDCT / IADST (INIT_YMM avx2 — 100% IN-REGISTER, ZERO STACK!)
;==============================================================================

; In/out: m0..m7, m14=pd_8192, m15=pd_11585, temps: m8..m13
%macro IDCT8_1D_10 0
    psubd         m8, m0, m4
    paddd         m0, m4
    pmulld        m0, m15
    pmulld        m8, m15
    paddd         m0, m14
    paddd         m8, m14
    psrad         m0, 14            ; t0a
    psrad         m8, 14            ; t1a
    ITX_MULSUB_2D  2, 6, 4, 9, 10, 14, 6270, 15137  ; m2=t2a, m6=t3a
    ITX_MULSUB_2D  1, 7, 4, 9, 10, 14, 3196, 16069  ; m1=t4a, m7=t7a
    ITX_MULSUB_2D  5, 3, 4, 9, 10, 14, 13623, 9102  ; m5=t5a, m3=t6a
    psubd         m9, m0, m6        ; t3
    paddd         m0, m6            ; t0
    psubd        m10, m8, m2        ; t2
    paddd         m8, m2            ; t1
    psubd         m6, m1, m5        ; t5a'
    paddd         m1, m5            ; t4
    psubd         m2, m7, m3        ; t6a'
    paddd         m7, m3            ; t7
    psubd         m3, m2, m6        ; t6a' - t5a'
    paddd         m2, m6            ; t6a' + t5a'
    pmulld        m3, m15
    pmulld        m2, m15
    paddd         m3, m14
    paddd         m2, m14
    psrad         m3, 14            ; t5
    psrad         m2, 14            ; t6
    psubd        m11, m0, m7        ; out7
    paddd         m0, m7            ; out0
    psubd         m6, m8, m2        ; out6
    paddd         m2, m8, m2        ; out1
    psubd         m5, m10, m3       ; out5
    paddd         m3, m10, m3       ; out2
    psubd         m4, m9, m1        ; out4
    paddd         m9, m1            ; out3
    mova          m1, m2            ; out1
    mova          m2, m3            ; out2
    mova          m3, m9            ; out3
    mova          m7, m11           ; out7
%endmacro

; Fast 4-input IDCT8_1D_10 (in0..3 in m0..m3, in4..7 == 0; works for both XMM and YMM!)
; Output: m0..m7; m14=pd_8192, m15=pd_11585; temps: m8..m13
%macro IDCT8_1D_10_FAST 0
    pmulld        m0, m15
    vpbroadcastd  m8, [o(pd_6270)]
    vpbroadcastd  m9, [o(pd_15137)]
    pmulld        m6, m2, m9        ; in2 * 15137
    pmulld        m2, m8            ; in2 * 6270
    vpbroadcastd  m8, [o(pd_3196)]
    vpbroadcastd  m9, [o(pd_16069)]
    pmulld        m7, m1, m9        ; in1 * 16069
    pmulld        m1, m8            ; in1 * 3196
    vpbroadcastd  m8, [o(pd_9102)]
    vpbroadcastd  m9, [o(pd_13623)]
    pmulld        m5, m3, m8        ; in3 * 9102
    pmulld        m3, m9            ; in3 * 13623
    paddd         m0, m14
    paddd         m6, m14
    paddd         m2, m14
    paddd         m7, m14
    paddd         m1, m14
    psubd         m5, m14, m5       ; 8192 - in3 * 9102
    paddd         m3, m14
    psrad         m0, 14            ; t0a = t1a
    psrad         m6, 14            ; t3a
    psrad         m2, 14            ; t2a
    psrad         m7, 14            ; t7a
    psrad         m1, 14            ; t4a
    psrad         m5, 14            ; t5a
    psrad         m3, 14            ; t6a
    psubd         m9, m0, m6        ; t3
    paddd         m8, m0, m6        ; t0
    psubd        m10, m0, m2        ; t2
    paddd         m0, m2            ; t1
    psubd         m6, m1, m5        ; t5a'
    paddd         m1, m5            ; t4
    psubd         m2, m7, m3        ; t6a'
    paddd         m7, m3            ; t7
    psubd         m3, m2, m6
    paddd         m2, m6
    pmulld        m3, m15
    pmulld        m2, m15
    paddd         m3, m14
    paddd         m2, m14
    psrad         m3, 14            ; t5
    psrad         m2, 14            ; t6
    psubd        m11, m8, m7        ; out7
    paddd         m8, m7            ; out0
    psubd         m6, m0, m2        ; out6
    paddd         m2, m0, m2        ; out1
    psubd         m5, m10, m3       ; out5
    paddd         m3, m10, m3       ; out2
    psubd         m4, m9, m1        ; out4
    paddd         m9, m1            ; out3
    mova          m0, m8            ; out0
    mova          m1, m2            ; out1
    mova          m2, m3            ; out2
    mova          m3, m9            ; out3
    mova          m7, m11           ; out7
%endmacro

; In/out: m0..m7, m14=pd_8192, m15=pd_11585, temps: m8..m13
%macro IADST8_1D_10 0
    ITX_MULSUB_2D  7, 0, 8, 9, 10, _,  1606, 16305  ; m7=t1a, m0=t0a
    ITX_MULSUB_2D  3, 4, 8, 9, 10, _, 12665, 10394  ; m3=t5a, m4=t4a
    ITX_MULSUB_2D  5, 2, 8, 9, 10, _,  7723, 14449  ; m5=t3a, m2=t2a
    ITX_MULSUB_2D  1, 6, 8, 9, 10, _, 15679,  4756  ; m1=t7a, m6=t6a
    paddd         m0, m14
    paddd         m7, m14
    paddd         m2, m14
    paddd         m5, m14
    psubd         m8, m0, m4        ; t0a - t4a + 8192
    paddd         m0, m4            ; t0a + t4a + 8192
    psubd         m9, m7, m3        ; t1a - t5a + 8192
    paddd         m7, m3            ; t1a + t5a + 8192
    psubd        m10, m2, m6        ; t2a - t6a + 8192
    paddd         m2, m6            ; t2a + t6a + 8192
    psubd        m11, m5, m1        ; t3a - t7a + 8192
    paddd         m5, m1            ; t3a + t7a + 8192
    psrad         m0, 14            ; t0
    psrad         m8, 14            ; t4
    psrad         m7, 14            ; t1
    psrad         m9, 14            ; t5
    psrad         m2, 14            ; t2
    psrad        m10, 14            ; t6
    psrad         m5, 14            ; t3
    psrad        m11, 14            ; t7
    vpbroadcastd m12, [o(pd_6270)]
    vpbroadcastd m13, [o(pd_15137)]
    ITX_MULSUB_2D  8,  9, 1, 3, _, _, 12, 13        ; m8=t5a, m9=t4a
    ITX_MULSUB_2D 11, 10, 1, 3, _, _, 13, 12        ; m11=t6a, m10=t7a
    ; m0=t0, m7=t1, m2=t2, m5=t3
    ; m9=t4a, m8=t5a, m11=t6a, m10=t7a
    psubd         m3, m0, m2        ; t2'
    paddd         m0, m2            ; out0
    psubd         m4, m7, m5        ; t3'
    paddd         m7, m5            ; -out7
    paddd         m9, m14
    paddd         m8, m14
    psubd         m6, m9, m11       ; t4a - t6a + 8192
    paddd         m9, m11           ; t4a + t6a + 8192
    psubd         m1, m8, m10       ; t5a - t7a + 8192
    paddd         m8, m10           ; t5a + t7a + 8192
    psrad         m6, 14            ; t6'
    psrad         m9, 14            ; -out1
    psrad         m1, 14            ; t7'
    psrad         m8, 14            ; out6
    ; Final 11585 stage
    paddd        m10, m3, m4        ; t2'+t3'
    psubd         m4, m3, m4        ; t2'-t3'
    paddd         m2, m6, m1        ; t6'+t7'
    psubd         m5, m6, m1        ; t6'-t7'
    pmulld       m10, m15
    pmulld        m4, m15
    pmulld        m2, m15
    pmulld        m5, m15
    paddd        m10, m14
    paddd         m4, m14
    paddd         m2, m14
    paddd         m5, m14
    psrad        m10, 14            ; -out3
    psrad         m4, 14            ; out4
    psrad         m2, 14            ; out2
    psrad         m5, 14            ; -out5
    pxor         m11, m11
    psubd         m1, m11, m9       ; out1
    psubd         m3, m11, m10      ; out3
    psubd         m5, m11, m5       ; out5
    mova          m6, m8            ; out6
    psubd         m7, m11, m7       ; out7
%endmacro

%macro WRITE_8x8_10 0 ; m0..m7 = rows 0..7 (dwords)
    vpbroadcastd  m8, [o(pd_clip10_5)]
    vpbroadcastd  m9, [o(pw_clip10)]
    paddd         m0, m8
    paddd         m1, m8
    paddd         m2, m8
    paddd         m3, m8
    paddd         m4, m8
    paddd         m5, m8
    paddd         m6, m8
    paddd         m7, m8
    lea           r4, [strideq*3]
    lea           r6, [dstq+strideq*4]
    WRITE_2x8_10   0, 1, 5, 9, 10, dstq+strideq*0, dstq+strideq*1
    WRITE_2x8_10   2, 3, 5, 9, 10, dstq+strideq*2, dstq+r4
    WRITE_2x8_10   4, 5, 5, 9, 10, r6  +strideq*0, r6  +strideq*1
    WRITE_2x8_10   6, 7, 5, 9, 10, r6  +strideq*2, r6  +r4
%endmacro

INIT_YMM avx2
cglobal vp9_idct_idct_8x8_add_10, 4, 4, 4, dst, stride, coef, eob
    cmp         eobd, 1
    jg m(vp9_idct_idct_8x8_full_10)
    ; Zero GP pushes, zero XMM saves!
    imul         r3d, [coefq], 11585
    mov   dword [coefq], 0
    vpbroadcastd  m3, [pw_clip10]
    add          r3d, 8192
    sar          r3d, 14
    imul         r3d, 11585
    lea        coefq, [strideq*3]
    add          r3d, 270336            ; (16 << 14) + 8192
    sar          r3d, 19
    movd         xm2, r3d
    vpbroadcastw  m2, xm2
    paddsw        m2, m3
    lea           r3, [dstq+strideq*4]
    movu         xm0, [dstq+strideq*0]
    movu         xm1, [dstq+strideq*2]
    vinserti128   m0, m0, [dstq+strideq*1], 1
    vinserti128   m1, m1, [dstq+coefq    ], 1
    paddsw        m0, m2
    paddsw        m1, m2
    psubusw       m0, m3
    psubusw       m1, m3
    movu   [dstq+strideq*0], xm0
    vextracti128 [dstq+strideq*1], m0, 1
    movu   [dstq+strideq*2], xm1
    vextracti128 [dstq+coefq    ], m1, 1
    movu         xm0, [r3  +strideq*0]
    movu         xm1, [r3  +strideq*2]
    vinserti128   m0, m0, [r3  +strideq*1], 1
    vinserti128   m1, m1, [r3  +coefq    ], 1
    paddsw        m0, m2
    paddsw        m1, m2
    psubusw       m0, m3
    psubusw       m1, m3
    movu   [r3  +strideq*0], xm0
    vextracti128 [r3  +strideq*1], m0, 1
    movu   [r3  +strideq*2], xm1
    vextracti128 [r3  +coefq    ], m1, 1
    RET

cglobal vp9_idct_idct_8x8_full_10, 4, 7, 16, dst, stride, coef, eob
    lea           r5, [o_base]
    cmp         eobd, 12
    jg .full
.sub4:
    ; Top-left 4x4 only! Pass 1 in XMM (cols 0..3), Pass 2 in YMM (all 8 cols)
    vpbroadcastd m14, [o(pd_8192)]
    vpbroadcastd m15, [o(pd_11585)]
INIT_XMM avx2
    mova          m0, [coefq+32*0]
    mova          m1, [coefq+32*1]
    mova          m2, [coefq+32*2]
    mova          m3, [coefq+32*3]
    pxor          m8, m8
    mova   [coefq+32*0], m8
    mova   [coefq+32*1], m8
    mova   [coefq+32*2], m8
    mova   [coefq+32*3], m8
    IDCT8_1D_10_FAST
    ; Transpose 8x4D (xm0..xm7 -> 4 YMM rows m0..m3 = cols 0..3 x 8 rows)
    punpckhdq     m8, m0, m1
    punpckldq     m0, m0, m1
    punpckhdq     m1, m2, m3
    punpckldq     m2, m2, m3
    punpckhdq     m3, m4, m5
    punpckldq     m4, m4, m5
    punpckhdq     m5, m6, m7
    punpckldq     m6, m6, m7
    punpckhqdq    m7, m0, m2        ; row1 lo (0..3)
    punpcklqdq    m0, m0, m2        ; row0 lo (0..3)
    punpcklqdq    m2, m8, m1        ; row2 lo (0..3)
    punpckhqdq    m8, m8, m1        ; row3 lo (0..3)
    punpckhqdq    m1, m4, m6        ; row1 hi (4..7)
    punpcklqdq    m4, m4, m6        ; row0 hi (4..7)
    punpcklqdq    m6, m3, m5        ; row2 hi (4..7)
    punpckhqdq    m3, m3, m5        ; row3 hi (4..7)
INIT_YMM avx2
    vinserti128   m0, m0, xm4, 1    ; in0 (x0..x7)
    vinserti128   m1, m7, xm1, 1    ; in1 (x0..x7)
    vinserti128   m2, m2, xm6, 1    ; in2 (x0..x7)
    vinserti128   m3, m8, xm3, 1    ; in3 (x0..x7)
    IDCT8_1D_10_FAST
    WRITE_8x8_10
    RET

.full:
    mova          m0, [coefq+32*0]
    mova          m1, [coefq+32*1]
    mova          m2, [coefq+32*2]
    mova          m3, [coefq+32*3]
    mova          m4, [coefq+32*4]
    mova          m5, [coefq+32*5]
    mova          m6, [coefq+32*6]
    mova          m7, [coefq+32*7]
    pxor          m8, m8
    REPX {mova [coefq+32*x], m8}, 0, 1, 2, 3, 4, 5, 6, 7
    vpbroadcastd m14, [o(pd_8192)]
    vpbroadcastd m15, [o(pd_11585)]
    IDCT8_1D_10
    TRANSPOSE8x8D_NS 0, 1, 2, 3, 4, 5, 6, 7, 8
    IDCT8_1D_10
    WRITE_8x8_10
    RET

%macro IADST8_10_FN 4 ; n1, m1, n2, m2
INIT_YMM avx2
cglobal vp9_%1_%3_8x8_add_10, 4, 7, 16, dst, stride, coef, eob
    lea           r5, [o_base]
    mova          m0, [coefq+32*0]
    mova          m1, [coefq+32*1]
    mova          m2, [coefq+32*2]
    mova          m3, [coefq+32*3]
    mova          m4, [coefq+32*4]
    mova          m5, [coefq+32*5]
    mova          m6, [coefq+32*6]
    mova          m7, [coefq+32*7]
    pxor          m8, m8
    REPX {mova [coefq+32*x], m8}, 0, 1, 2, 3, 4, 5, 6, 7
    vpbroadcastd m14, [o(pd_8192)]
    vpbroadcastd m15, [o(pd_11585)]
    %2_1D_10
    TRANSPOSE8x8D_NS 0, 1, 2, 3, 4, 5, 6, 7, 8
    %4_1D_10
    WRITE_8x8_10
    RET
%endmacro

IADST8_10_FN idct,  IDCT8,  iadst, IADST8
IADST8_10_FN iadst, IADST8, idct,  IDCT8
IADST8_10_FN iadst, IADST8, iadst, IADST8

;==============================================================================
; 10-bit 16x16 IDCT / IADST (INIT_YMM avx2 — 2 YMM strips + sparse fast paths!)
;==============================================================================

; Odd half of IDCT16_1D (inputs in1,3,5,7,9,11,13,15 -> outputs m0..m7 = t8a,t9,t10a,t11,t12,t13a,t14,t15a)
; Wait: outputs are ordered so out[k] = even[k] + odd[7-k], out[15-k] = even[k] - odd[7-k]!
; Specifically: m0=t8a (for out7/out8), m1=t9 (out6/out9), m2=t10a (out5/out10),
;               m3=t11 (out4/out11), m4=t12 (out3/out12), m5=t13a (out2/out13),
;               m6=t14 (out1/out14), m7=t15a (out0/out15)!
; Inputs on entry: m0=in1, m1=in3, m2=in5, m3=in7, [m4=in9, m5=in11, m6=in13, m7=in15]
%macro IDCT16_ODD_10_TAIL 0 ; m0=t8a, m7=t15a, m4=t9a, m3=t14a, m2=t10a, m5=t13a, m6=t11a, m1=t12a
    psubd         m8, m0, m4        ; t9
    paddd         m0, m4            ; t8
    psubd         m9, m7, m3        ; t14
    paddd         m7, m3            ; t15
    psubd        m10, m6, m2        ; t10
    paddd         m2, m6            ; t11
    psubd        m11, m1, m5        ; t13
    paddd         m1, m5            ; t12
    vpbroadcastd m12, [o(pd_6270)]
    vpbroadcastd m13, [o(pd_15137)]
    ITX_MULSUB_2D  9,  8, 3, 4, _, 14, 12, 13        ; m9=t9a,  m8=t14a
    ITX_MULSUB_2D 11, 10, 3, 4, _, 14, 12, 13, 1     ; m11=t13a, m10=t10a (inv_dst2: -(t13*15137 + t10*6270))
    psubd         m3, m0, m2        ; t11a
    paddd         m0, m2            ; t8a  -> OUT m0!
    psubd         m4, m7, m1        ; t12a
    paddd         m7, m1            ; t15a -> OUT m7!
    psubd         m2, m9, m10       ; t10
    paddd         m1, m9, m10       ; t9   -> OUT m1!
    psubd         m5, m8, m11       ; t13
    paddd         m6, m8, m11       ; t14  -> OUT m6!
    ; 11585 stage
    psubd         m8, m5, m2        ; t13 - t10
    paddd         m5, m2            ; t13 + t10
    psubd         m9, m4, m3        ; t12a - t11a
    paddd         m4, m3            ; t12a + t11a
    pmulld        m8, m15
    pmulld        m5, m15
    pmulld        m9, m15
    pmulld        m4, m15
    paddd         m8, m14
    paddd         m5, m14
    paddd         m9, m14
    paddd         m4, m14
    psrad         m2, m8, 14        ; t10a -> OUT m2!
    psrad         m5, 14            ; t13a -> OUT m5!
    psrad         m3, m9, 14        ; t11  -> OUT m3!
    psrad         m4, 14            ; t12  -> OUT m4!
%endmacro

%macro IDCT16_ODD_10_FULL 0 ; m0=in1, m1=in3, m2=in5, m3=in7, m4=in9, m5=in11, m6=in13, m7=in15
    ITX_MULSUB_2D  0, 7, 8, 9, 10, 14,  1606, 16305 ; m0=t8a,  m7=t15a
    ITX_MULSUB_2D  4, 3, 8, 9, 10, 14, 12665, 10394 ; m4=t9a,  m3=t14a
    ITX_MULSUB_2D  2, 5, 8, 9, 10, 14,  7723, 14449 ; m2=t10a, m5=t13a
    ITX_MULSUB_2D  6, 1, 8, 9, 10, 14, 15679,  4756 ; m6=t11a, m1=t12a
    IDCT16_ODD_10_TAIL
%endmacro

%macro IDCT16_ODD_10_FAST 0 ; m0=in1, m1=in3, m2=in5, m3=in7 (in9,11,13,15 == 0)
    vpbroadcastd  m8, [o(pd_1606)]
    vpbroadcastd  m9, [o(pd_16305)]
    pmulld        m7, m0, m9        ; in1 * 16305
    pmulld        m0, m8            ; in1 * 1606
    vpbroadcastd  m8, [o(pd_10394)]
    vpbroadcastd  m9, [o(pd_12665)]
    pmulld        m4, m3, m8        ; in7 * 10394 (negated!)
    pmulld        m3, m9            ; in7 * 12665
    vpbroadcastd  m8, [o(pd_7723)]
    vpbroadcastd  m9, [o(pd_14449)]
    pmulld        m5, m2, m9        ; in5 * 14449
    pmulld        m2, m8            ; in5 * 7723
    vpbroadcastd  m8, [o(pd_4756)]
    vpbroadcastd  m9, [o(pd_15679)]
    pmulld        m6, m1, m8        ; in3 * 4756 (negated!)
    pmulld        m1, m9            ; in3 * 15679
    paddd         m7, m14
    paddd         m0, m14
    psubd         m4, m14, m4       ; 8192 - in7*10394
    paddd         m3, m14
    paddd         m5, m14
    paddd         m2, m14
    psubd         m6, m14, m6       ; 8192 - in3*4756
    paddd         m1, m14
    psrad         m7, 14            ; t15a
    psrad         m0, 14            ; t8a
    psrad         m4, 14            ; t9a
    psrad         m3, 14            ; t14a
    psrad         m5, 14            ; t13a
    psrad         m2, 14            ; t10a
    psrad         m6, 14            ; t11a
    psrad         m1, 14            ; t12a
    IDCT16_ODD_10_TAIL
%endmacro

; 1D IDCT16 on 8 columns (src in %1, row stride in %2, scratch buffer in %3 [8*32B], mode %4 [0=full, 1=fast8, 2=sub4])
; Outputs: [scratch+0..7*32] = even[0..7], m0..m7 = odd[0..7] (t8a..t15a)
%macro IDCT16_1D_10_PARTS 4 ; src_ptr, row_stride, scratch_ptr, mode
%if %4 == 2
    ; Sub-4 mode: ONLY in0, in1, in2, in3 are nonzero (in4..15 == 0)!
    ; Even 8-point has ONLY in0 (0*%2) and in2 (2*%2):
    mova          m0, [%1 + 0*%2]
    mova          m1, [%1 + 2*%2]
    pmulld        m0, m15
    vpbroadcastd  m8, [o(pd_3196)]
    vpbroadcastd  m9, [o(pd_16069)]
    pmulld        m7, m1, m9        ; in2 * 16069
    pmulld        m1, m8            ; in2 * 3196
    paddd         m0, m14
    paddd         m7, m14
    paddd         m1, m14
    psrad         m0, 14            ; t0a
    psrad         m7, 14            ; t7a
    psrad         m1, 14            ; t4a
    psubd         m2, m7, m1        ; t7a - t4a
    paddd         m3, m7, m1        ; t7a + t4a
    pmulld        m2, m15
    pmulld        m3, m15
    paddd         m2, m14
    paddd         m3, m14
    psrad         m2, 14            ; t5
    psrad         m3, 14            ; t6
    paddd         m4, m0, m7        ; even0
    psubd         m5, m0, m7        ; even7
    mova   [%3+32*0], m4
    mova   [%3+32*7], m5
    paddd         m4, m0, m3        ; even1
    psubd         m5, m0, m3        ; even6
    mova   [%3+32*1], m4
    mova   [%3+32*6], m5
    paddd         m4, m0, m2        ; even2
    psubd         m5, m0, m2        ; even5
    mova   [%3+32*2], m4
    mova   [%3+32*5], m5
    paddd         m4, m0, m1        ; even3
    psubd         m5, m0, m1        ; even4
    mova   [%3+32*3], m4
    mova   [%3+32*4], m5
    ; Odd 8-point has ONLY in1 (1*%2) and in3 (3*%2):
    mova          m0, [%1 + 1*%2]
    mova          m1, [%1 + 3*%2]
    vpbroadcastd  m8, [o(pd_1606)]
    vpbroadcastd  m9, [o(pd_16305)]
    pmulld        m7, m0, m9        ; in1 * 16305
    pmulld        m0, m8            ; in1 * 1606
    vpbroadcastd  m8, [o(pd_4756)]
    vpbroadcastd  m9, [o(pd_15679)]
    pmulld        m6, m1, m8        ; in3 * 4756 (negated)
    pmulld        m1, m9            ; in3 * 15679
    paddd         m7, m14
    paddd         m0, m14
    psubd         m6, m14, m6       ; 8192 - in3*4756
    paddd         m1, m14
    psrad         m7, 14            ; t15a = t14 = t15
    psrad         m0, 14            ; t8a  = t9  = t8
    psrad         m6, 14            ; t11a = t10 = t11
    psrad         m1, 14            ; t12a = t13 = t12
    mova          m8, m0
    mova          m9, m7
    mova         m10, m6
    mova         m11, m1
    vpbroadcastd m12, [o(pd_6270)]
    vpbroadcastd m13, [o(pd_15137)]
    ITX_MULSUB_2D  9,  8, 3, 4, _, 14, 12, 13        ; m9=t9a,  m8=t14a
    ITX_MULSUB_2D 11, 10, 3, 4, _, 14, 12, 13, 1     ; m11=t13a, m10=t10a
    psubd         m3, m0, m6        ; t11a
    paddd         m0, m6            ; t8a  -> OUT m0
    psubd         m4, m7, m1        ; t12a
    paddd         m7, m1            ; t15a -> OUT m7
    psubd         m2, m9, m10       ; t10
    paddd         m1, m9, m10       ; t9   -> OUT m1
    psubd         m5, m8, m11       ; t13
    paddd         m6, m8, m11       ; t14  -> OUT m6
    psubd         m8, m5, m2
    paddd         m5, m2
    psubd         m9, m4, m3
    paddd         m4, m3
    pmulld        m8, m15
    pmulld        m5, m15
    pmulld        m9, m15
    pmulld        m4, m15
    paddd         m8, m14
    paddd         m5, m14
    paddd         m9, m14
    paddd         m4, m14
    psrad         m2, m8, 14        ; t10a -> OUT m2
    psrad         m5, 14            ; t13a -> OUT m5
    psrad         m3, m9, 14        ; t11  -> OUT m3
    psrad         m4, 14            ; t12  -> OUT m4
%else
    mova          m0, [%1 + 0*%2]
    mova          m1, [%1 + 2*%2]
    mova          m2, [%1 + 4*%2]
    mova          m3, [%1 + 6*%2]
%if %4 == 0
    mova          m4, [%1 + 8*%2]
    mova          m5, [%1 + 10*%2]
    mova          m6, [%1 + 12*%2]
    mova          m7, [%1 + 14*%2]
    IDCT8_1D_10
%else
    IDCT8_1D_10_FAST
%endif
    mova   [%3+32*0], m0
    mova   [%3+32*1], m1
    mova   [%3+32*2], m2
    mova   [%3+32*3], m3
    mova   [%3+32*4], m4
    mova   [%3+32*5], m5
    mova   [%3+32*6], m6
    mova   [%3+32*7], m7
    mova          m0, [%1 + 1*%2]
    mova          m1, [%1 + 3*%2]
    mova          m2, [%1 + 5*%2]
    mova          m3, [%1 + 7*%2]
%if %4 == 0
    mova          m4, [%1 + 9*%2]
    mova          m5, [%1 + 11*%2]
    mova          m6, [%1 + 13*%2]
    mova          m7, [%1 + 15*%2]
    IDCT16_ODD_10_FULL
%else
    IDCT16_ODD_10_FAST
%endif
%endif
%endmacro

; Combine even ([%1+0..7*32]) and odd (m0..m7 = t8a..t15a), transpose 2x 8x8D, store to [%2]
; [%2] layout: 16 rows x 2 YMMs (stride 64 bytes per row). First strip writes cols 0..7 ([%2+r*64]),
; second strip writes cols 8..15 ([%2+r*64+32]). Wait: Pass 1 writes rows 0..15 of transpose,
; so for strip s (s=0: rows 0..7 of tmp, s=1: rows 8..15 of tmp):
;   out0..7  transposed -> [tmp + s*8*64 + k*64 + 0]  (k=0..7)
;   out8..15 transposed -> [tmp + s*8*64 + k*64 + 32] (k=0..7)
%macro IDCT16_PASS1_STORE 2 ; scratch_ptr, tmp_strip_ptr
    ; Save odd m0..m3 (for out4..7 / out8..11) to m8..m11
    mova          m8, m0            ; t8a  (out7/8)
    mova          m9, m1            ; t9   (out6/9)
    mova         m10, m2            ; t10a (out5/10)
    mova         m11, m3            ; t11  (out4/11)
    ; Compute out0..7 in m0..m7? Need out0..3 from even0..3 + m7..m4, out4..7 from even4..7 + m11..m8
    ; Store out8..15 into scratch+8..15*32 (never clobbering even0..7 at scratch+0..7*32!)
    mova         m12, [%1+32*0]     ; even0
    psubd        m13, m12, m7       ; out15
    paddd         m0, m12, m7       ; out0
    mova  [%1+32*15], m13
    mova         m12, [%1+32*1]     ; even1
    psubd        m13, m12, m6       ; out14
    paddd         m1, m12, m6       ; out1
    mova  [%1+32*14], m13
    mova         m12, [%1+32*2]     ; even2
    psubd        m13, m12, m5       ; out13
    paddd         m2, m12, m5       ; out2
    mova  [%1+32*13], m13
    mova         m12, [%1+32*3]     ; even3
    psubd        m13, m12, m4       ; out12
    paddd         m3, m12, m4       ; out3
    mova  [%1+32*12], m13
    mova         m12, [%1+32*4]     ; even4
    psubd        m13, m12, m11      ; out11
    paddd         m4, m12, m11      ; out4
    mova  [%1+32*11], m13
    mova         m12, [%1+32*5]     ; even5
    psubd        m13, m12, m10      ; out10
    paddd         m5, m12, m10      ; out5
    mova  [%1+32*10], m13
    mova         m12, [%1+32*6]     ; even6
    psubd        m13, m12, m9       ; out9
    paddd         m6, m12, m9       ; out6
    mova  [%1+32*9],  m13
    mova         m12, [%1+32*7]     ; even7
    psubd        m13, m12, m8       ; out8
    paddd         m7, m12, m8       ; out7
    mova  [%1+32*8],  m13
    TRANSPOSE8x8D_NS 0, 1, 2, 3, 4, 5, 6, 7, 8
    mova [%2+64*0+0], m0
    mova [%2+64*1+0], m1
    mova [%2+64*2+0], m2
    mova [%2+64*3+0], m3
    mova [%2+64*4+0], m4
    mova [%2+64*5+0], m5
    mova [%2+64*6+0], m6
    mova [%2+64*7+0], m7
    mova          m0, [%1+32*8]     ; out8
    mova          m1, [%1+32*9]     ; out9
    mova          m2, [%1+32*10]    ; out10
    mova          m3, [%1+32*11]    ; out11
    mova          m4, [%1+32*12]    ; out12
    mova          m5, [%1+32*13]    ; out13
    mova          m6, [%1+32*14]    ; out14
    mova          m7, [%1+32*15]    ; out15
    TRANSPOSE8x8D_NS 0, 1, 2, 3, 4, 5, 6, 7, 8
    mova [%2+64*0+32], m0
    mova [%2+64*1+32], m1
    mova [%2+64*2+32], m2
    mova [%2+64*3+32], m3
    mova [%2+64*4+32], m4
    mova [%2+64*5+32], m5
    mova [%2+64*6+32], m6
    mova [%2+64*7+32], m7
%endmacro

; Combine even ([%1+0..7*32]) and odd (m0..m7 = t8a..t15a) and write 16x8 10-bit pixels to %2!
%macro IDCT16_PASS2_WRITE 2 ; scratch_ptr, dst_ptr (clobbers m0..m13, r4, r6)
    vpbroadcastd m12, [o(pd_clip10_6)]
    vpbroadcastd m13, [o(pw_clip10)]
    lea           r4, [strideq*3]
    ; Save odd m0..m3 to m8..m11? Wait: compute pair (out0,out15), (out1,out14)...
    ; Write top 8 rows (0..7) directly and bottom 8 rows (8..15) directly!
    ; Even cleaner: pair (out0, out1) and (out14, out15) at the same time!
    ; Pair 0/1 & 14/15:
    mova          m8, [%1+32*0]     ; even0
    mova          m9, [%1+32*1]     ; even1
    paddd         m8, m12
    paddd         m9, m12
    psubd        m10, m8, m7        ; out15
    paddd         m7, m8, m7        ; out0
    psubd        m11, m9, m6        ; out14
    paddd         m6, m9, m6        ; out1
    lea           r6, [%2 + strideq*8]
    WRITE_2x8_10   7,  6, 6, 13, 8, %2+strideq*0, %2+strideq*1
    lea           r6, [r6 + strideq*4] ; dst + 12*stride
    WRITE_2x8_10  11, 10, 6, 13, 8, r6+strideq*2, r6+r4
    ; Pair 2/3 & 12/13:
    mova          m8, [%1+32*2]
    mova          m9, [%1+32*3]
    paddd         m8, m12
    paddd         m9, m12
    psubd        m10, m8, m5        ; out13
    paddd         m5, m8, m5        ; out2
    psubd        m11, m9, m4        ; out12
    paddd         m4, m9, m4        ; out3
    WRITE_2x8_10   5,  4, 6, 13, 8, %2+strideq*2, %2+r4
    WRITE_2x8_10  11, 10, 6, 13, 8, r6+strideq*0, r6+strideq*1
    ; Pair 4/5 & 10/11:
    lea           r6, [%2 + strideq*4] ; dst + 4*stride
    mova          m8, [%1+32*4]
    mova          m9, [%1+32*5]
    paddd         m8, m12
    paddd         m9, m12
    psubd        m10, m8, m3        ; out11
    paddd         m3, m8, m3        ; out4
    psubd        m11, m9, m2        ; out10
    paddd         m2, m9, m2        ; out5
    WRITE_2x8_10   3,  2, 6, 13, 8, r6+strideq*0, r6+strideq*1
    lea           r6, [r6 + strideq*4] ; dst + 8*stride
    WRITE_2x8_10  11, 10, 6, 13, 8, r6+strideq*2, r6+r4
    ; Pair 6/7 & 8/9:
    mova          m8, [%1+32*6]
    mova          m9, [%1+32*7]
    paddd         m8, m12
    paddd         m9, m12
    psubd        m10, m8, m1        ; out9
    paddd         m1, m8, m1        ; out6
    psubd        m11, m9, m0        ; out8
    paddd         m0, m9, m0        ; out7
    WRITE_2x8_10  11, 10, 6, 13, 8, r6+strideq*0, r6+strideq*1
    lea           r6, [%2 + strideq*4]
    WRITE_2x8_10   1,  0, 6, 13, 8, r6+strideq*2, r6+r4
%endmacro

; 1D IADST16 on 8 columns (src_ptr, row_stride, scratch_ptr [16*32B], is_fast [0=full, 1=fast8])
; Outputs: [scratch+0..15*32] = out0..out15 (32-bit dwords)
%macro IADST16_1D_10 4 ; src_ptr, row_stride, scratch_ptr, is_fast
    ; --- Group A: in0, 7, 8, 15 and in3, 4, 11, 12 ---
    mova          m0, [%1 + 0*%2]   ; in0
    mova          m1, [%1 + 7*%2]   ; in7
%if %4 == 0
    mova          m2, [%1 + 8*%2]   ; in8
    mova          m3, [%1 + 15*%2]  ; in15
    ITX_MULSUB_2D  3, 0, 8, 9, 10, _,   804, 16364  ; m3=t1, m0=t0
    ITX_MULSUB_2D  1, 2, 8, 9, 10, _, 12140, 11003  ; m1=t9, m2=t8
%else
    vpbroadcastd  m8, [o(pd_16364)]
    vpbroadcastd  m9, [o(pd_804)]
    pmulld        m3, m0, m8        ; in0*16364
    pxor         m10, m10
    psubd         m3, m10, m3       ; t1 = -in0*16364
    pmulld        m0, m9            ; t0 =  in0*804
    vpbroadcastd  m8, [o(pd_11003)]
    vpbroadcastd  m9, [o(pd_12140)]
    pmulld        m2, m1, m8        ; t8 = in7*11003
    pmulld        m1, m9            ; t9 = in7*12140
%endif
    paddd         m0, m14
    paddd         m3, m14
    psubd         m4, m0, m2        ; t8a'
    paddd         m0, m2            ; t0a'
    psubd         m5, m3, m1        ; t9a'
    paddd         m3, m1            ; t1a'
    psrad         m0, 14            ; t0a
    psrad         m3, 14            ; t1a
    psrad         m4, 14            ; t8a
    psrad         m5, 14            ; t9a
    mova   [%3+32*0], m0            ; t0a
    mova   [%3+32*1], m3            ; t1a

    mova          m0, [%1 + 3*%2]   ; in3
    mova          m1, [%1 + 4*%2]   ; in4
%if %4 == 0
    mova          m2, [%1 + 11*%2]  ; in11
    mova          m3, [%1 + 12*%2]  ; in12
    ITX_MULSUB_2D  2, 1, 8, 9, 10, _,  7005, 14811  ; m2=t5,  m1=t4
    ITX_MULSUB_2D  0, 3, 8, 9, 10, _, 15426,  5520  ; m0=t13, m3=t12
%else
    vpbroadcastd  m8, [o(pd_14811)]
    vpbroadcastd  m9, [o(pd_7005)]
    pmulld        m2, m1, m8
    pxor         m10, m10
    psubd         m2, m10, m2       ; t5 = -in4*14811
    pmulld        m1, m9            ; t4 =  in4*7005
    vpbroadcastd  m8, [o(pd_5520)]
    vpbroadcastd  m9, [o(pd_15426)]
    pmulld        m3, m0, m8        ; t12 = in3*5520
    pmulld        m0, m9            ; t13 = in3*15426
%endif
    paddd         m1, m14
    paddd         m2, m14
    psubd         m6, m1, m3        ; t12a'
    paddd         m1, m3            ; t4a'
    psubd         m7, m2, m0        ; t13a'
    paddd         m2, m0            ; t5a'
    psrad         m1, 14            ; t4a
    psrad         m2, 14            ; t5a
    psrad         m6, 14            ; t12a
    psrad         m7, 14            ; t13a
    ; Combine t0a/t4a and t1a/t5a immediately!
    mova          m0, [%3+32*0]     ; t0a
    mova          m3, [%3+32*1]     ; t1a
    psubd         m8, m0, m1        ; t4
    paddd         m0, m1            ; t0
    psubd         m9, m3, m2        ; t5
    paddd         m3, m2            ; t1
    mova   [%3+32*0], m0            ; t0
    mova   [%3+32*1], m3            ; t1
    mova   [%3+32*4], m8            ; t4
    mova   [%3+32*5], m9            ; t5
    ; Stage 2 on (t8a=m4, t9a=m5) and (t12a=m6, t13a=m7)
    vpbroadcastd m12, [o(pd_3196)]
    vpbroadcastd m13, [o(pd_16069)]
    ITX_MULSUB_2D  4, 5, 8, 9, _, _, 12, 13         ; m4=t9,  m5=t8
    ITX_MULSUB_2D  7, 6, 8, 9, _, _, 13, 12         ; m7=t12, m6=t13
    paddd         m5, m14
    paddd         m4, m14
    psubd         m0, m5, m7        ; t12a'
    paddd         m5, m7            ; t8a'
    psubd         m1, m4, m6        ; t13a'
    paddd         m4, m6            ; t9a'
    psrad         m5, 14            ; t8a
    psrad         m4, 14            ; t9a
    psrad         m0, 14            ; t12a
    psrad         m1, 14            ; t13a
    mova   [%3+32*8], m5            ; t8a
    mova   [%3+32*9], m4            ; t9a
    mova   [%3+32*12], m0           ; t12a
    mova   [%3+32*13], m1           ; t13a

    ; --- Group B: in2, 5, 10, 13 and in1, 6, 9, 14 ---
    mova          m0, [%1 + 2*%2]   ; in2
    mova          m1, [%1 + 5*%2]   ; in5
%if %4 == 0
    mova          m2, [%1 + 10*%2]  ; in10
    mova          m3, [%1 + 13*%2]  ; in13
    ITX_MULSUB_2D  3, 0, 8, 9, 10, _,  3981, 15893  ; m3=t3,  m0=t2
    ITX_MULSUB_2D  1, 2, 8, 9, 10, _, 14053,  8423  ; m1=t11, m2=t10
%else
    vpbroadcastd  m8, [o(pd_15893)]
    vpbroadcastd  m9, [o(pd_3981)]
    pmulld        m3, m0, m8
    pxor         m10, m10
    psubd         m3, m10, m3       ; t3 = -in2*15893
    pmulld        m0, m9            ; t2 =  in2*3981
    vpbroadcastd  m8, [o(pd_8423)]
    vpbroadcastd  m9, [o(pd_14053)]
    pmulld        m2, m1, m8        ; t10 = in5*8423
    pmulld        m1, m9            ; t11 = in5*14053
%endif
    paddd         m0, m14
    paddd         m3, m14
    psubd         m4, m0, m2        ; t10a'
    paddd         m0, m2            ; t2a'
    psubd         m5, m3, m1        ; t11a'
    paddd         m3, m1            ; t3a'
    psrad         m0, 14            ; t2a
    psrad         m3, 14            ; t3a
    psrad         m4, 14            ; t10a
    psrad         m5, 14            ; t11a
    mova   [%3+32*2], m0            ; t2a
    mova   [%3+32*3], m3            ; t3a

    mova          m0, [%1 + 1*%2]   ; in1
    mova          m1, [%1 + 6*%2]   ; in6
%if %4 == 0
    mova          m2, [%1 + 9*%2]   ; in9
    mova          m3, [%1 + 14*%2]  ; in14
    ITX_MULSUB_2D  2, 1, 8, 9, 10, _,  9760, 13160  ; m2=t7,  m1=t6
    ITX_MULSUB_2D  0, 3, 8, 9, 10, _, 16207,  2404  ; m0=t15, m3=t14
%else
    vpbroadcastd  m8, [o(pd_13160)]
    vpbroadcastd  m9, [o(pd_9760)]
    pmulld        m2, m1, m8
    pxor         m10, m10
    psubd         m2, m10, m2       ; t7 = -in6*13160
    pmulld        m1, m9            ; t6 =  in6*9760
    vpbroadcastd  m8, [o(pd_2404)]
    vpbroadcastd  m9, [o(pd_16207)]
    pmulld        m3, m0, m8        ; t14 = in1*2404
    pmulld        m0, m9            ; t15 = in1*16207
%endif
    paddd         m1, m14
    paddd         m2, m14
    psubd         m6, m1, m3        ; t14a'
    paddd         m1, m3            ; t6a'
    psubd         m7, m2, m0        ; t15a'
    paddd         m2, m0            ; t7a'
    psrad         m1, 14            ; t6a
    psrad         m2, 14            ; t7a
    psrad         m6, 14            ; t14a
    psrad         m7, 14            ; t15a
    ; Combine t2a/t6a and t3a/t7a
    mova          m0, [%3+32*2]     ; t2a
    mova          m3, [%3+32*3]     ; t3a
    psubd         m8, m0, m1        ; t6
    paddd         m0, m1            ; t2
    psubd         m9, m3, m2        ; t7
    paddd         m3, m2            ; t3
    mova   [%3+32*2], m0            ; t2
    mova   [%3+32*3], m3            ; t3
    mova   [%3+32*6], m8            ; t6
    mova   [%3+32*7], m9            ; t7
    ; Stage 2 on (t10a=m4, t11a=m5) and (t14a=m6, t15a=m7)
    vpbroadcastd m12, [o(pd_13623)]
    vpbroadcastd m13, [o(pd_9102)]
    ITX_MULSUB_2D  4, 5, 8, 9, _, _, 12, 13         ; m4=t11, m5=t10
    ITX_MULSUB_2D  7, 6, 8, 9, _, _, 13, 12         ; m7=t14, m6=t15
    paddd         m5, m14
    paddd         m4, m14
    psubd         m0, m5, m7        ; t14a'
    paddd         m5, m7            ; t10a'
    psubd         m1, m4, m6        ; t15a'
    paddd         m4, m6            ; t11a'
    psrad         m5, 14            ; t10a
    psrad         m4, 14            ; t11a
    psrad         m0, 14            ; t14a
    psrad         m1, 14            ; t15a

    ; --- Stage 3: (t12a,t13a)/(t14a,t15a) and (t4,t5)/(t6,t7) ---
    vpbroadcastd m12, [o(pd_6270)]
    vpbroadcastd m13, [o(pd_15137)]
    ; First: t12a, t13a (scratch 12, 13) and t14a=m0, t15a=m1 -> out2, out13, out5, out10!
    mova          m2, [%3+32*12]    ; t12a
    mova          m3, [%3+32*13]    ; t13a
    ITX_MULSUB_2D  2, 3, 8, 9, _, _, 12, 13         ; m2=t13, m3=t12
    ITX_MULSUB_2D  1, 0, 8, 9, _, _, 13, 12         ; m1=t14, m0=t15
    paddd         m3, m14
    paddd         m2, m14
    psubd         m6, m3, m1        ; t14a'
    paddd         m3, m1            ; out2'
    psubd         m7, m2, m0        ; t15a'
    paddd         m2, m0            ; -out13'
    psrad         m6, 14            ; t14a
    psrad         m3, 14            ; out2
    psrad         m7, 14            ; t15a
    psrad         m2, 14            ; -out13
    pxor         m11, m11
    psubd         m2, m11, m2       ; out13
    mova   [%3+32*13], m2           ; STORE out13!
    ; out5 = -((t14a+t15a)*11585+8192)>>14, out10 = ((t14a-t15a)*11585+8192)>>14
    paddd         m8, m6, m7
    psubd         m9, m6, m7
    pmulld        m8, m15
    pmulld        m9, m15
    paddd         m8, m14
    paddd         m9, m14
    psrad         m8, 14
    psrad         m9, 14
    psubd         m8, m11, m8       ; out5
    mova   [%3+32*10], m9           ; STORE out10!
    ; Note: scratch 8=t8a, 9=t9a, m5=t10a, m4=t11a -> compute out1, out14, out6, out9!
    mova          m6, [%3+32*8]     ; t8a
    mova          m7, [%3+32*9]     ; t9a
    psubd         m0, m6, m5        ; t10
    paddd         m6, m5            ; -out1
    psubd         m1, m7, m4        ; t11
    paddd         m7, m4            ; out14
    psubd         m6, m11, m6       ; out1
    mova   [%3+32*14], m7           ; STORE out14!
    paddd         m4, m1, m0        ; t11+t10
    psubd         m5, m1, m0        ; t11-t10
    pmulld        m4, m15
    pmulld        m5, m15
    paddd         m4, m14
    paddd         m5, m14
    psrad         m4, 14            ; out6
    psrad         m5, 14            ; out9
    mova   [%3+32*9], m5            ; STORE out9!
    mova   [%3+32*8], m6            ; temp save out1
    mova   [%3+32*11], m3           ; temp save out2
    mova   [%3+32*12], m8           ; temp save out5
    mova   [%3+32*15], m4           ; temp save out6

    ; Second: t4,t5 (scratch 4,5) and t6,t7 (scratch 6,7) -> out3, out12, out4, out11!
    mova          m0, [%3+32*4]     ; t4
    mova          m1, [%3+32*5]     ; t5
    mova          m2, [%3+32*6]     ; t6
    mova          m3, [%3+32*7]     ; t7
    ITX_MULSUB_2D  0, 1, 8, 9, _, _, 12, 13         ; m0=t5a, m1=t4a
    ITX_MULSUB_2D  3, 2, 8, 9, _, _, 13, 12         ; m3=t6a, m2=t7a
    paddd         m1, m14
    paddd         m0, m14
    psubd         m4, m1, m3        ; t6'
    paddd         m1, m3            ; -out3'
    psubd         m5, m0, m2        ; t7'
    paddd         m0, m2            ; out12'
    psrad         m4, 14            ; t6
    psrad         m1, 14            ; -out3
    psrad         m5, 14            ; t7
    psrad         m0, 14            ; out12
    psubd         m1, m11, m1       ; out3
    mova          m2, [%3+32*12]    ; reload out5
    mova   [%3+32*12], m0           ; STORE out12!
    mova   [%3+32*5], m2            ; STORE out5!
    paddd         m6, m5, m4        ; t7+t6
    psubd         m7, m5, m4        ; t7-t6
    pmulld        m6, m15
    pmulld        m7, m15
    paddd         m6, m14
    paddd         m7, m14
    psrad         m6, 14            ; out4
    psrad         m7, 14            ; out11
    mova          m3, [%3+32*11]    ; reload out2
    mova   [%3+32*11], m7           ; STORE out11!
    mova   [%3+32*4], m6            ; STORE out4!
    mova          m6, [%3+32*15]    ; reload out6
    mova   [%3+32*6], m6            ; STORE out6!

    ; Third: t0,t1,t2,t3 (scratch 0,1,2,3) -> out0, out15, out7, out8!
    mova          m0, [%3+32*0]     ; t0
    mova          m2, [%3+32*2]     ; t2
    mova          m4, [%3+32*1]     ; t1
    mova          m5, [%3+32*3]     ; t3
    mova          m6, [%3+32*8]     ; reload out1
    mova   [%3+32*1], m6            ; STORE out1!
    mova   [%3+32*2], m3            ; STORE out2!
    mova   [%3+32*3], m1            ; STORE out3!
    psubd         m6, m0, m2        ; t2a
    paddd         m0, m2            ; out0
    psubd         m7, m4, m5        ; t3a
    paddd         m4, m5            ; -out15
    psubd         m4, m11, m4       ; out15
    mova   [%3+32*0], m0            ; STORE out0!
    mova   [%3+32*15], m4           ; STORE out15!
    paddd         m8, m6, m7        ; t2a+t3a
    psubd         m9, m6, m7        ; t2a-t3a
    pmulld        m8, m15
    pmulld        m9, m15
    paddd         m8, m14
    paddd         m9, m14
    psrad         m8, 14
    psrad         m9, 14
    psubd         m8, m11, m8       ; out7 = -((t2a+t3a)*11585+8192)>>14
    mova   [%3+32*7], m8            ; STORE out7!
    mova   [%3+32*8], m9            ; STORE out8!
%endmacro

%macro TRANSPOSE_16x8_FROM_SCRATCH 2 ; scratch_ptr (16 YMMs), tmp_strip_ptr
    mova          m0, [%1+32*0]
    mova          m1, [%1+32*1]
    mova          m2, [%1+32*2]
    mova          m3, [%1+32*3]
    mova          m4, [%1+32*4]
    mova          m5, [%1+32*5]
    mova          m6, [%1+32*6]
    mova          m7, [%1+32*7]
    TRANSPOSE8x8D_NS 0, 1, 2, 3, 4, 5, 6, 7, 8
    mova [%2+64*0+0], m0
    mova [%2+64*1+0], m1
    mova [%2+64*2+0], m2
    mova [%2+64*3+0], m3
    mova [%2+64*4+0], m4
    mova [%2+64*5+0], m5
    mova [%2+64*6+0], m6
    mova [%2+64*7+0], m7
    mova          m0, [%1+32*8]
    mova          m1, [%1+32*9]
    mova          m2, [%1+32*10]
    mova          m3, [%1+32*11]
    mova          m4, [%1+32*12]
    mova          m5, [%1+32*13]
    mova          m6, [%1+32*14]
    mova          m7, [%1+32*15]
    TRANSPOSE8x8D_NS 0, 1, 2, 3, 4, 5, 6, 7, 8
    mova [%2+64*0+32], m0
    mova [%2+64*1+32], m1
    mova [%2+64*2+32], m2
    mova [%2+64*3+32], m3
    mova [%2+64*4+32], m4
    mova [%2+64*5+32], m5
    mova [%2+64*6+32], m6
    mova [%2+64*7+32], m7
%endmacro

%macro WRITE_16x8_FROM_SCRATCH 2 ; scratch_ptr (16 YMMs), dst_ptr
    vpbroadcastd m12, [o(pd_clip10_6)]
    vpbroadcastd m13, [o(pw_clip10)]
    lea           r4, [strideq*3]
    mov           r6, %2
%assign %%k 0
%rep 4
    mova          m0, [%1+32*(%%k+0)]
    mova          m1, [%1+32*(%%k+1)]
    mova          m2, [%1+32*(%%k+2)]
    mova          m3, [%1+32*(%%k+3)]
    paddd         m0, m12
    paddd         m1, m12
    paddd         m2, m12
    paddd         m3, m12
    WRITE_2x8_10   0, 1, 6, 13, 8, r6+strideq*0, r6+strideq*1
    WRITE_2x8_10   2, 3, 6, 13, 8, r6+strideq*2, r6+r4
%if %%k < 12
    lea           r6, [r6+strideq*4]
%endif
%assign %%k %%k+4
%endrep
%endmacro

; Zero 16x16 block (all 32 YMMs, or top-left 8x8 = 8 YMMs if fast)
%macro ZERO_16x16_BLOCK 1 ; is_fast
    pxor          m0, m0
%if %1
%assign %%r 0
%rep 8
    mova [coefq + %%r*64], m0
%assign %%r %%r+1
%endrep
%else
    mov          r4d, 32*28
.zloop_%1:
    mova [coefq+r4+32*0], m0
    mova [coefq+r4+32*1], m0
    mova [coefq+r4+32*2], m0
    mova [coefq+r4+32*3], m0
    sub          r4d, 32*4
    jge .zloop_%1
%endif
%endmacro

%macro INV_TXFM_16X16_10_FN 5 ; n1, is_adst1, n2, is_adst2, eob_fast_max
INIT_YMM avx2
%if %2 == 0 && %4 == 0
cglobal vp9_idct_idct_16x16_add_10, 4, 4, 6, dst, stride, coef, eob
    cmp         eobd, 1
    jg m(vp9_idct_idct_16x16_full_10)
    imul         r3d, [coefq], 11585
    mov   dword [coefq], 0
    vpbroadcastd  m3, [pw_clip10]
    add          r3d, 8192
    sar          r3d, 14
    imul         r3d, 11585
    lea        coefq, [strideq*3]
    add          r3d, 532480            ; (32 << 14) + 8192
    sar          r3d, 20
    movd         xm2, r3d
    vpbroadcastw  m2, xm2
    paddsw        m2, m3
    mov          r3d, 4
.dc_loop:
    movu          m0, [dstq+strideq*0]
    movu          m1, [dstq+strideq*1]
    movu          m4, [dstq+strideq*2]
    movu          m5, [dstq+coefq    ]
    paddsw        m0, m2
    paddsw        m1, m2
    paddsw        m4, m2
    paddsw        m5, m2
    psubusw       m0, m3
    psubusw       m1, m3
    psubusw       m4, m3
    psubusw       m5, m3
    movu [dstq+strideq*0], m0
    movu [dstq+strideq*1], m1
    movu [dstq+strideq*2], m4
    movu [dstq+coefq    ], m5
    lea         dstq, [dstq+strideq*4]
    dec          r3d
    jg .dc_loop
    RET

; Stack: [rsp + 0..1023] = tmp (16 rows x 64 bytes = 32 YMMs), [rsp + 1024..1535] = scratch (16 YMMs)
cglobal vp9_idct_idct_16x16_full_10, 4, 8, 16, 48*32, dst, stride, coef, eob
%else
; Stack: [rsp + 0..1023] = tmp (16 rows x 64 bytes = 32 YMMs), [rsp + 1024..1535] = scratch (16 YMMs)
cglobal vp9_%1_%3_16x16_add_10, 4, 8, 16, 48*32, dst, stride, coef, eob
%endif
    lea           r5, [o_base]
    vpbroadcastd m14, [o(pd_8192)]
    vpbroadcastd m15, [o(pd_11585)]
    cmp         eobd, %5
    jle .fast

    ; --- FULL 16x16 (2-strip loops for compact L1i/DSB footprint) ---
    mov           r3, rsp
    mov          r7d, 2
.p1_full_loop:
%if %2 == 0
    IDCT16_1D_10_PARTS coefq, 64, rsp+32*32, 0
    IDCT16_PASS1_STORE rsp+32*32, r3
%else
    IADST16_1D_10 coefq, 64, rsp+32*32, 0
    TRANSPOSE_16x8_FROM_SCRATCH rsp+32*32, r3
%endif
    add        coefq, 32
    add           r3, 8*64
    dec          r7d
    jg .p1_full_loop
    sub        coefq, 64
    ZERO_16x16_BLOCK 0
    mov           r3, rsp
    mov          r7d, 2
.p2_full_loop:
%if %4 == 0
    IDCT16_1D_10_PARTS r3, 64, rsp+32*32, 0
    IDCT16_PASS2_WRITE rsp+32*32, dstq
%else
    IADST16_1D_10 r3, 64, rsp+32*32, 0
    WRITE_16x8_FROM_SCRATCH rsp+32*32, dstq
%endif
    add           r3, 32
    add         dstq, 16
    dec          r7d
    jg .p2_full_loop
    RET

.fast:
    ; --- SPARSE TOP-LEFT 8x8 ONLY (r < 8 && c < 8) ---
%if %2 == 0
    IDCT16_1D_10_PARTS coefq, 64, rsp+32*32, 1
    IDCT16_PASS1_STORE rsp+32*32, rsp+0
%else
    IADST16_1D_10 coefq, 64, rsp+32*32, 1
    TRANSPOSE_16x8_FROM_SCRATCH rsp+32*32, rsp+0
%endif
    ZERO_16x16_BLOCK 1
    mov           r3, rsp
    mov          r7d, 2
.p2_fast_loop:
%if %4 == 0
    IDCT16_1D_10_PARTS r3, 64, rsp+32*32, 1
    IDCT16_PASS2_WRITE rsp+32*32, dstq
%else
    IADST16_1D_10 r3, 64, rsp+32*32, 1
    WRITE_16x8_FROM_SCRATCH rsp+32*32, dstq
%endif
    add           r3, 32
    add         dstq, 16
    dec          r7d
    jg .p2_fast_loop
    RET
%endmacro

INV_TXFM_16X16_10_FN idct,  0, idct,  0, 38
INV_TXFM_16X16_10_FN idct,  0, iadst, 1, 22
INV_TXFM_16X16_10_FN iadst, 1, idct,  0, 17
INV_TXFM_16X16_10_FN iadst, 1, iadst, 1, 38

;==============================================================================
; 10-bit 32x32 IDCT (INIT_YMM avx2 — 4 YMM strips + DC / sub2 / sub8 / sub16 / no_br!)
;==============================================================================

; Compute odd 16-point part of IDCT32_1D on 8 columns (1 YMM/row)
; src_ptr=%1, row_stride=%2, odd_out=%3 (16 YMMs: t16..t31), halfA_scr=%4 (8 YMMs)
; mode %5: 0 = full (all 16 odd inputs 1..31), 1 = fast16 (in17..31 == 0), 2 = sub8 (in9..31 == 0)
; Output layout at %3:
;   [0]=t16, [1]=t17a, [2]=t18, [3]=t19a, [4]=t20, [5]=t21a, [6]=t22, [7]=t23a,
;   [8]=t24a, [9]=t25, [10]=t26a, [11]=t27, [12]=t28a, [13]=t29, [14]=t30a, [15]=t31
;   so out[k] = even[k] + odd[15-k], out[31-k] = even[k] - odd[15-k]!
%macro IDCT32_ODD_10 5 ; src_ptr, row_stride, odd_out, halfA_scr, mode
    ; === HALF A: quart 1 (1, 15, 17, 31) and quart 2 (7, 9, 23, 25) ===
%if %5 == 0
    mova          m0, [%1 +  1*%2]
    mova          m1, [%1 + 15*%2]
    mova          m2, [%1 + 17*%2]
    mova          m3, [%1 + 31*%2]
    ITX_MULSUB_2D  0, 3, 8, 9, 10, 14,   804, 16364 ; m0=t16a, m3=t31a
    ITX_MULSUB_2D  2, 1, 8, 9, 10, 14, 12140, 11003 ; m2=t17a, m1=t30a
    mova          m4, [%1 +  7*%2]
    mova          m5, [%1 +  9*%2]
    mova          m6, [%1 + 23*%2]
    mova          m7, [%1 + 25*%2]
    ITX_MULSUB_2D  5, 6, 8, 9, 10, 14,  7005, 14811 ; m5=t18a, m6=t29a
    ITX_MULSUB_2D  7, 4, 8, 9, 10, 14, 15426,  5520 ; m7=t19a, m4=t28a
%elif %5 == 1
    ; in17..31 == 0: only load 1, 15, 7, 9
    mova          m0, [%1 +  1*%2]
    mova          m1, [%1 + 15*%2]
    vpbroadcastd  m8, [o(pd_804)]
    vpbroadcastd  m9, [o(pd_16364)]
    pmulld        m3, m0, m9
    pmulld        m0, m8
    vpbroadcastd  m8, [o(pd_11003)]
    vpbroadcastd  m9, [o(pd_12140)]
    pmulld        m2, m1, m8
    pmulld        m1, m9
    paddd         m3, m14
    paddd         m0, m14
    psubd         m2, m14, m2       ; 8192 - in15*11003
    paddd         m1, m14
    psrad         m3, 14            ; t31a
    psrad         m0, 14            ; t16a
    psrad         m2, 14            ; t17a
    psrad         m1, 14            ; t30a
    mova          m4, [%1 +  7*%2]
    mova          m5, [%1 +  9*%2]
    vpbroadcastd  m8, [o(pd_7005)]
    vpbroadcastd  m9, [o(pd_14811)]
    pmulld        m6, m5, m9
    pmulld        m5, m8
    vpbroadcastd  m8, [o(pd_5520)]
    vpbroadcastd  m9, [o(pd_15426)]
    pmulld        m7, m4, m8
    pmulld        m4, m9
    paddd         m6, m14
    paddd         m5, m14
    psubd         m7, m14, m7       ; 8192 - in7*5520
    paddd         m4, m14
    psrad         m6, 14            ; t29a
    psrad         m5, 14            ; t18a
    psrad         m7, 14            ; t19a
    psrad         m4, 14            ; t28a
%else ; %5 == 2 (sub8: only load in1, in7!)
    mova          m0, [%1 +  1*%2]
    mova          m4, [%1 +  7*%2]
    vpbroadcastd  m8, [o(pd_804)]
    vpbroadcastd  m9, [o(pd_16364)]
    pmulld        m3, m0, m9
    pmulld        m0, m8
    vpbroadcastd  m8, [o(pd_5520)]
    vpbroadcastd  m9, [o(pd_15426)]
    pmulld        m7, m4, m8
    pmulld        m4, m9
    paddd         m3, m14
    paddd         m0, m14
    psubd         m7, m14, m7       ; t19a'
    paddd         m4, m14           ; t28a'
    psrad         m3, 14            ; t31a
    psrad         m0, 14            ; t16a
    psrad         m7, 14            ; t19a
    psrad         m4, 14            ; t28a
    pxor          m1, m1            ; t30a = 0
    pxor          m2, m2            ; t17a = 0
    pxor          m5, m5            ; t18a = 0
    pxor          m6, m6            ; t29a = 0
%endif
    ; Stage 2 (Half A)
    psubd         m8, m0, m2        ; t17
    paddd         m0, m2            ; t16
    psubd         m9, m3, m1        ; t30
    paddd         m3, m1            ; t31
    psubd        m10, m7, m5        ; t18
    paddd         m7, m5            ; t19
    psubd        m11, m4, m6        ; t29
    paddd         m4, m6            ; t28
    ; Stage 3 (Half A): (t30=m9, t17=m8) and (t29=m11, t18=m10) with (3196, 16069)
    vpbroadcastd m12, [o(pd_3196)]
    vpbroadcastd m13, [o(pd_16069)]
    ITX_MULSUB_2D  9,  8, 1, 2, _, 14, 12, 13        ; m9=t17a, m8=t30a
    ITX_MULSUB_2D 11, 10, 1, 2, _, 14, 12, 13, 1     ; m11=t29a, m10=t18a (inv_dst2: -(t29*16069+t18*3196))
    ; Stage 4 (Half A)
    psubd         m1, m0, m7        ; t19a
    paddd         m0, m7            ; t16a
    psubd         m2, m9, m10       ; t18
    paddd         m9, m10           ; t17
    psubd         m5, m3, m4        ; t28a
    paddd         m3, m4            ; t31a
    psubd         m6, m8, m11       ; t29
    paddd         m8, m11           ; t30
    ; Stage 5 (Half A): (t29=m6, t18=m2) and (t28a=m5, t19a=m1) with (6270, 15137)
    vpbroadcastd m12, [o(pd_6270)]
    vpbroadcastd m13, [o(pd_15137)]
    ITX_MULSUB_2D  6, 2, 4, 7, _, 14, 12, 13         ; m6=t18a, m2=t29a
    ITX_MULSUB_2D  5, 1, 4, 7, _, 14, 12, 13         ; m5=t19,  m1=t28
    ; Spill Half A results to %4[0..7]:
    ; [0]=t16a(m0), [1]=t17(m9), [2]=t18a(m6), [3]=t19(m5),
    ; [4]=t28(m1), [5]=t29a(m2), [6]=t30(m8), [7]=t31a(m3)
    mova   [%4+32*0], m0
    mova   [%4+32*1], m9
    mova   [%4+32*2], m6
    mova   [%4+32*3], m5
    mova   [%4+32*4], m1
    mova   [%4+32*5], m2
    mova   [%4+32*6], m8
    mova   [%4+32*7], m3

    ; === HALF B: quart 3 (5, 11, 21, 27) and quart 4 (3, 13, 19, 29) ===
%if %5 == 0
    mova          m0, [%1 +  5*%2]
    mova          m1, [%1 + 11*%2]
    mova          m2, [%1 + 21*%2]
    mova          m3, [%1 + 27*%2]
    ITX_MULSUB_2D  0, 3, 8, 9, 10, 14,  3981, 15893 ; m0=t20a, m3=t27a
    ITX_MULSUB_2D  2, 1, 8, 9, 10, 14, 14053,  8423 ; m2=t21a, m1=t26a
    mova          m4, [%1 +  3*%2]
    mova          m5, [%1 + 13*%2]
    mova          m6, [%1 + 19*%2]
    mova          m7, [%1 + 29*%2]
    ITX_MULSUB_2D  5, 6, 8, 9, 10, 14,  9760, 13160 ; m5=t22a, m6=t25a
    ITX_MULSUB_2D  7, 4, 8, 9, 10, 14, 16207,  2404 ; m7=t23a, m4=t24a
%elif %5 == 1
    ; in17..31 == 0: only load 5, 11, 3, 13
    mova          m0, [%1 +  5*%2]
    mova          m1, [%1 + 11*%2]
    vpbroadcastd  m8, [o(pd_3981)]
    vpbroadcastd  m9, [o(pd_15893)]
    pmulld        m3, m0, m9
    pmulld        m0, m8
    vpbroadcastd  m8, [o(pd_8423)]
    vpbroadcastd  m9, [o(pd_14053)]
    pmulld        m2, m1, m8
    pmulld        m1, m9
    paddd         m3, m14
    paddd         m0, m14
    psubd         m2, m14, m2       ; 8192 - in11*8423
    paddd         m1, m14
    psrad         m3, 14            ; t27a
    psrad         m0, 14            ; t20a
    psrad         m2, 14            ; t21a
    psrad         m1, 14            ; t26a
    mova          m4, [%1 +  3*%2]
    mova          m5, [%1 + 13*%2]
    vpbroadcastd  m8, [o(pd_9760)]
    vpbroadcastd  m9, [o(pd_13160)]
    pmulld        m6, m5, m9
    pmulld        m5, m8
    vpbroadcastd  m8, [o(pd_2404)]
    vpbroadcastd  m9, [o(pd_16207)]
    pmulld        m7, m4, m8
    pmulld        m4, m9
    paddd         m6, m14
    paddd         m5, m14
    psubd         m7, m14, m7       ; 8192 - in3*2404
    paddd         m4, m14
    psrad         m6, 14            ; t25a
    psrad         m5, 14            ; t22a
    psrad         m7, 14            ; t23a
    psrad         m4, 14            ; t24a
%else ; %5 == 2 (sub8: only load in5, in3!)
    mova          m0, [%1 +  5*%2]
    mova          m4, [%1 +  3*%2]
    vpbroadcastd  m8, [o(pd_3981)]
    vpbroadcastd  m9, [o(pd_15893)]
    pmulld        m3, m0, m9
    pmulld        m0, m8
    vpbroadcastd  m8, [o(pd_2404)]
    vpbroadcastd  m9, [o(pd_16207)]
    pmulld        m7, m4, m8
    pmulld        m4, m9
    paddd         m3, m14
    paddd         m0, m14
    psubd         m7, m14, m7
    paddd         m4, m14
    psrad         m3, 14            ; t27a
    psrad         m0, 14            ; t20a
    psrad         m7, 14            ; t23a
    psrad         m4, 14            ; t24a
    pxor          m1, m1
    pxor          m2, m2
    pxor          m5, m5
    pxor          m6, m6
%endif
    ; Stage 2 (Half B)
    psubd         m8, m0, m2        ; t21
    paddd         m0, m2            ; t20
    psubd         m9, m3, m1        ; t26
    paddd         m3, m1            ; t27
    psubd        m10, m7, m5        ; t22
    paddd         m7, m5            ; t23
    psubd        m11, m4, m6        ; t25
    paddd         m4, m6            ; t24
    ; Stage 3 (Half B): (t26=m9, t21=m8) and (t25=m11, t22=m10) with (13623, 9102)
    vpbroadcastd m12, [o(pd_13623)]
    vpbroadcastd m13, [o(pd_9102)]
    ITX_MULSUB_2D  9,  8, 1, 2, _, 14, 12, 13        ; m9=t21a, m8=t26a
    ITX_MULSUB_2D 11, 10, 1, 2, _, 14, 12, 13, 1     ; m11=t25a, m10=t22a (inv_dst2: -(t25*9102+t22*13623))
    ; Stage 4 (Half B)
    psubd         m1, m7, m0        ; t20a
    paddd         m0, m7            ; t23a
    psubd         m2, m10, m9       ; t21
    paddd         m9, m10           ; t22
    psubd         m5, m4, m3        ; t27a
    paddd         m3, m4            ; t24a
    psubd         m6, m11, m8       ; t26
    paddd         m8, m11           ; t25
    ; Stage 5 (Half B): (t27a=m5, t20a=m1) and (t26=m6, t21=m2) with (6270, 15137), inv_dst2!
    vpbroadcastd m12, [o(pd_6270)]
    vpbroadcastd m13, [o(pd_15137)]
    ITX_MULSUB_2D  5, 1, 4, 7, _, 14, 12, 13, 1      ; m5=t27,  m1=t20
    ITX_MULSUB_2D  6, 2, 4, 7, _, 14, 12, 13, 1      ; m6=t26a, m2=t21a

    ; === STAGE 6 & 7: combine Half A (%4[0..7]) + Half B (m0,m9,m2,m1,m5,m6,m8,m3) ===
    ; Half B regs: m0=t23a, m9=t22, m2=t21a, m1=t20, m5=t27, m6=t26a, m8=t25, m3=t24a
    ; Pair (t16a, t23a) -> t16 (out[0]), t23 (to stage 7 with t24)
    mova         m10, [%4+32*0]     ; t16a
    paddd        m11, m10, m0       ; t16
    psubd         m0, m10, m0       ; t23
    mova   [%3+32*0], m11           ; STORE t16!
    ; Pair (t31a, t24a) -> t31 (out[15]), t24 (to stage 7 with t23)
    mova         m10, [%4+32*7]     ; t31a
    paddd        m11, m10, m3       ; t31
    psubd         m3, m10, m3       ; t24
    mova  [%3+32*15], m11           ; STORE t31!
    ; Stage 7 on (t24=m3, t23=m0) -> t23a (out[7]), t24a (out[8])
    psubd        m10, m3, m0
    paddd        m11, m3, m0
    pmulld       m10, m15
    pmulld       m11, m15
    paddd        m10, m14
    paddd        m11, m14
    psrad        m10, 14            ; t23a
    psrad        m11, 14            ; t24a
    mova   [%3+32*7], m10           ; STORE t23a!
    mova   [%3+32*8], m11           ; STORE t24a!

    ; Pair (t17, t22=m9) -> t17a (out[1]), t22a
    mova         m10, [%4+32*1]     ; t17
    paddd        m11, m10, m9       ; t17a
    psubd         m9, m10, m9       ; t22a
    mova   [%3+32*1], m11           ; STORE t17a!
    ; Pair (t30, t25=m8) -> t30a (out[14]), t25a
    mova         m10, [%4+32*6]     ; t30
    paddd        m11, m10, m8       ; t30a
    psubd         m8, m10, m8       ; t25a
    mova  [%3+32*14], m11           ; STORE t30a!
    ; Stage 7 on (t25a=m8, t22a=m9) -> t22 (out[6]), t25 (out[9])
    psubd        m10, m8, m9
    paddd        m11, m8, m9
    pmulld       m10, m15
    pmulld       m11, m15
    paddd        m10, m14
    paddd        m11, m14
    psrad        m10, 14            ; t22
    psrad        m11, 14            ; t25
    mova   [%3+32*6], m10           ; STORE t22!
    mova   [%3+32*9], m11           ; STORE t25!

    ; Pair (t18a, t21a=m2) -> t18 (out[2]), t21
    mova         m10, [%4+32*2]     ; t18a
    paddd        m11, m10, m2       ; t18
    psubd         m2, m10, m2       ; t21
    mova   [%3+32*2], m11           ; STORE t18!
    ; Pair (t29a, t26a=m6) -> t29 (out[13]), t26
    mova         m10, [%4+32*5]     ; t29a
    paddd        m11, m10, m6       ; t29
    psubd         m6, m10, m6       ; t26
    mova  [%3+32*13], m11           ; STORE t29!
    ; Stage 7 on (t26=m6, t21=m2) -> t21a (out[5]), t26a (out[10])
    psubd        m10, m6, m2
    paddd        m11, m6, m2
    pmulld       m10, m15
    pmulld       m11, m15
    paddd        m10, m14
    paddd        m11, m14
    psrad        m10, 14            ; t21a
    psrad        m11, 14            ; t26a
    mova   [%3+32*5], m10           ; STORE t21a!
    mova  [%3+32*10], m11           ; STORE t26a!

    ; Pair (t19, t20=m1) -> t19a (out[3]), t20a
    mova         m10, [%4+32*3]     ; t19
    paddd        m11, m10, m1       ; t19a
    psubd         m1, m10, m1       ; t20a
    mova   [%3+32*3], m11           ; STORE t19a!
    ; Pair (t28, t27=m5) -> t28a (out[12]), t27a
    mova         m10, [%4+32*4]     ; t28
    paddd        m11, m10, m5       ; t28a
    psubd         m5, m10, m5       ; t27a
    mova  [%3+32*12], m11           ; STORE t28a!
    ; Stage 7 on (t27a=m5, t20a=m1) -> t20 (out[4]), t27 (out[11])
    psubd        m10, m5, m1
    paddd        m11, m5, m1
    pmulld       m10, m15
    pmulld       m11, m15
    paddd        m10, m14
    paddd        m11, m14
    psrad        m10, 14            ; t20
    psrad        m11, 14            ; t27
    mova   [%3+32*4], m10           ; STORE t20!
    mova  [%3+32*11], m11           ; STORE t27!
%endmacro

; Full 1D IDCT32 Pass 1 on 1 strip (8 cols), transposing 4x 8x8D blocks into tmp!
; src_ptr=%1 (cq + strip*32), tmp_ptr=%2 (rsp + strip*8*128), mode=%3 (0=full, 1=fast16, 2=sub8)
; Stack scratch layout: [rsp + 4096..4607] = odd_out (16 YMMs), [rsp + 4608..4863] = scratch8 (8 YMMs)
%macro IDCT32_PASS1_STRIP_10 3 ; src_ptr, tmp_strip_ptr, mode
    ; Step 1: Odd 16-point -> [rsp + 128*32 .. 143*32]
    IDCT32_ODD_10 %1, 128, rsp+128*32, rsp+144*32, %3
    ; Step 2: Even 16-point (stride 256!)
    ; mode 0=full, 1=fast16 (even8..15 zero), 2=sub8 (even4..15 zero -> only rows 0,2,4,6 read!)
    IDCT16_1D_10_PARTS %1, 256, rsp+144*32, %3
    ; Now [rsp+144*32..151*32] = even_even[0..7], m0..m7 = even_odd[0..7] (t8a..t15a)
    ; Combine to get e0..e15, then combine with odd[0..15] at [rsp+128*32..143*32]:
    ;   out[0..7]   = e[0..7]   + odd[15..8]
    ;   out[24..31] = e[7..0]   - odd[8..15]
    ;   out[8..15]  = e[8..15]  + odd[7..0]
    ;   out[16..23] = e[15..8]  - odd[0..7]
    ; First: compute e0..7 in m8..m15? No, m14/m15 hold pd_8192/pd_11585 -> preserve or reload!
    ; Even cleaner: save m0..m3 (even_odd[0..3]) to [rsp+152*32..155*32], compute in 2 halves!
    mova [rsp+152*32], m0
    mova [rsp+153*32], m1
    mova [rsp+154*32], m2
    mova [rsp+155*32], m3
    ; Compute e0..e3 and e12..e15 using even_even[0..3] and m7..m4:
    ; Wait: compute ALL 8 of e[0..7] first, combine with odd[15..8] -> transpose out[0..7] and out[24..31]!
    mova          m8, [rsp+144*32]  ; ee0
    paddd         m0, m8, m7        ; e0
    psubd         m8, m8, m7        ; e15
    mova [rsp+144*32], m8           ; save e15
    mova          m8, [rsp+145*32]  ; ee1
    paddd         m1, m8, m6        ; e1
    psubd         m8, m8, m6        ; e14
    mova [rsp+145*32], m8           ; save e14
    mova          m8, [rsp+146*32]  ; ee2
    paddd         m2, m8, m5        ; e2
    psubd         m8, m8, m5        ; e13
    mova [rsp+146*32], m8           ; save e13
    mova          m8, [rsp+147*32]  ; ee3
    paddd         m3, m8, m4        ; e3
    psubd         m8, m8, m4        ; e12
    mova [rsp+147*32], m8           ; save e12
    mova          m9, [rsp+155*32]  ; eo3
    mova          m8, [rsp+148*32]  ; ee4
    paddd         m4, m8, m9        ; e4
    psubd         m8, m8, m9        ; e11
    mova [rsp+148*32], m8           ; save e11
    mova          m9, [rsp+154*32]  ; eo2
    mova          m8, [rsp+149*32]  ; ee5
    paddd         m5, m8, m9        ; e5
    psubd         m8, m8, m9        ; e10
    mova [rsp+149*32], m8           ; save e10
    mova          m9, [rsp+153*32]  ; eo1
    mova          m8, [rsp+150*32]  ; ee6
    paddd         m6, m8, m9        ; e6
    psubd         m8, m8, m9        ; e9
    mova [rsp+150*32], m8           ; save e9
    mova          m9, [rsp+152*32]  ; eo0
    mova          m8, [rsp+151*32]  ; ee7
    paddd         m7, m8, m9        ; e7
    psubd         m8, m8, m9        ; e8
    mova [rsp+151*32], m8           ; save e8
    ; Now m0..m7 = e0..e7! Combine with odd[15..8] at [rsp+143*32..136*32]:
    ; Store out24..31 to [rsp+152*32..159*32], keep out0..7 in m0..m7!
%assign %%k 0
%rep 8
    mova          m8, [rsp+(143-%%k)*32] ; odd[15-k]
    psubd         m9, m%+%%k, m8         ; out[31-k]
    paddd    m%+%%k, m%+%%k, m8          ; out[k]
    mova [rsp+(159-%%k)*32], m9
%assign %%k %%k+1
%endrep
    TRANSPOSE8x8D_NS 0, 1, 2, 3, 4, 5, 6, 7, 8
%assign %%k 0
%rep 8
    mova [%2 + %%k*128 + 0], m%+%%k
%assign %%k %%k+1
%endrep
    ; out24..31 from [rsp+152*32..159*32]
%assign %%k 0
%rep 8
    mova m%+%%k, [rsp+(152+%%k)*32]
%assign %%k %%k+1
%endrep
    TRANSPOSE8x8D_NS 0, 1, 2, 3, 4, 5, 6, 7, 8
%assign %%k 0
%rep 8
    mova [%2 + %%k*128 + 96], m%+%%k
%assign %%k %%k+1
%endrep
    ; Now load e8..e15 from [rsp+151*32..144*32] (note reversed storage order!):
    ; [151]=e8, [150]=e9, [149]=e10, [148]=e11, [147]=e12, [146]=e13, [145]=e14, [144]=e15
    ; Combine with odd[7..0] at [rsp+135*32..128*32]:
    ; out[8+k] = e[8+k] + odd[7-k], out[23-k] = e[8+k] - odd[7-k]
%assign %%k 0
%rep 8
    mova      m%+%%k, [rsp+(151-%%k)*32] ; e[8+k]
    mova          m8, [rsp+(135-%%k)*32] ; odd[7-k]
    psubd         m9, m%+%%k, m8         ; out[23-k]
    paddd    m%+%%k, m%+%%k, m8          ; out[8+k]
    mova [rsp+(159-%%k)*32], m9
%assign %%k %%k+1
%endrep
    TRANSPOSE8x8D_NS 0, 1, 2, 3, 4, 5, 6, 7, 8
%assign %%k 0
%rep 8
    mova [%2 + %%k*128 + 32], m%+%%k
%assign %%k %%k+1
%endrep
%assign %%k 0
%rep 8
    mova m%+%%k, [rsp+(152+%%k)*32]
%assign %%k %%k+1
%endrep
    TRANSPOSE8x8D_NS 0, 1, 2, 3, 4, 5, 6, 7, 8
%assign %%k 0
%rep 8
    mova [%2 + %%k*128 + 64], m%+%%k
%assign %%k %%k+1
%endrep
%endmacro

; Pass 2 on 1 strip (8 cols -> 32x8 pixels at dst_ptr)
%macro IDCT32_PASS2_STRIP_10 3 ; tmp_col_ptr, dst_ptr, mode
    IDCT32_ODD_10 %1, 128, rsp+128*32, rsp+144*32, %3
    IDCT16_1D_10_PARTS %1, 256, rsp+144*32, %3
    ; Compute e0..e7 in [rsp+152..159] and e8..e15 in [rsp+144..151]
    ; Save m0..m3 first
    mova [rsp+152*32], m0
    mova [rsp+153*32], m1
    mova [rsp+154*32], m2
    mova [rsp+155*32], m3
    vpbroadcastd m12, [o(pd_clip10_6)]
    vpbroadcastd m13, [o(pw_clip10)]
    lea           r4, [strideq*3]
    ; Write rows 0..7 & 24..31 in pairs, and save e8..15 biased with clip10_6!
    ; Pairs (0,1)/(30,31), (2,3)/(28,29), (4,5)/(26,27), (6,7)/(24,25)
    ; Pair 0,1 & 30,31:
    mova          m8, [rsp+144*32]
    mova          m9, [rsp+145*32]
    paddd         m8, m12
    paddd         m9, m12
    psubd        m10, m8, m7        ; e15 + bias
    paddd         m7, m8, m7        ; e0  + bias
    psubd        m11, m9, m6        ; e14 + bias
    paddd         m6, m9, m6        ; e1  + bias
    mova [rsp+144*32], m10
    mova [rsp+145*32], m11
    mova          m8, [rsp+143*32]  ; odd15
    mova          m9, [rsp+142*32]  ; odd14
    psubd        m10, m7, m8        ; out31
    paddd         m7, m7, m8        ; out0
    psubd        m11, m6, m9        ; out30
    paddd         m6, m6, m9        ; out1
    WRITE_2x8_10   7,  6, 6, 13, 8, %2+strideq*0, %2+strideq*1
    imul          r6, strideq, 28
    add           r6, %2            ; dst + 28*stride
    WRITE_2x8_10  11, 10, 6, 13, 8, r6+strideq*2, r6+r4
    ; Pair 2,3 & 28,29:
    mova          m8, [rsp+146*32]
    mova          m9, [rsp+147*32]
    paddd         m8, m12
    paddd         m9, m12
    psubd        m10, m8, m5        ; e13 + bias
    paddd         m5, m8, m5        ; e2  + bias
    psubd        m11, m9, m4        ; e12 + bias
    paddd         m4, m9, m4        ; e3  + bias
    mova [rsp+146*32], m10
    mova [rsp+147*32], m11
    mova          m8, [rsp+141*32]  ; odd13
    mova          m9, [rsp+140*32]  ; odd12
    psubd        m10, m5, m8        ; out29
    paddd         m5, m5, m8        ; out2
    psubd        m11, m4, m9        ; out28
    paddd         m4, m4, m9        ; out3
    WRITE_2x8_10   5,  4, 6, 13, 8, %2+strideq*2, %2+r4
    WRITE_2x8_10  11, 10, 6, 13, 8, r6+strideq*0, r6+strideq*1
    ; Pair 4,5 & 26,27:
    mova          m3, [rsp+155*32]  ; eo3
    mova          m2, [rsp+154*32]  ; eo2
    mova          m8, [rsp+148*32]
    mova          m9, [rsp+149*32]
    paddd         m8, m12
    paddd         m9, m12
    psubd        m10, m8, m3        ; e11 + bias
    paddd         m3, m8, m3        ; e4  + bias
    psubd        m11, m9, m2        ; e10 + bias
    paddd         m2, m9, m2        ; e5  + bias
    mova [rsp+148*32], m10
    mova [rsp+149*32], m11
    mova          m8, [rsp+139*32]  ; odd11
    mova          m9, [rsp+138*32]  ; odd10
    psubd        m10, m3, m8        ; out27
    paddd         m3, m3, m8        ; out4
    psubd        m11, m2, m9        ; out26
    paddd         m2, m2, m9        ; out5
    sub           r6, strideq       ; 27*s
    sub           r6, r4            ; 24*s
    WRITE_2x8_10  11, 10, 6, 13, 8, r6+strideq*2, r6+r4
    lea           r6, [%2+strideq*4] ; 4*s
    WRITE_2x8_10   3,  2, 6, 13, 8, r6+strideq*0, r6+strideq*1
    ; Pair 6,7 & 24,25:
    mova          m1, [rsp+153*32]  ; eo1
    mova          m0, [rsp+152*32]  ; eo0
    mova          m8, [rsp+150*32]
    mova          m9, [rsp+151*32]
    paddd         m8, m12
    paddd         m9, m12
    psubd        m10, m8, m1        ; e9 + bias
    paddd         m1, m8, m1        ; e6 + bias
    psubd        m11, m9, m0        ; e8 + bias
    paddd         m0, m9, m0        ; e7 + bias
    mova [rsp+150*32], m10
    mova [rsp+151*32], m11
    mova          m8, [rsp+137*32]  ; odd9
    mova          m9, [rsp+136*32]  ; odd8
    psubd        m10, m1, m8        ; out25
    paddd         m1, m1, m8        ; out6
    psubd        m11, m0, m9        ; out24
    paddd         m0, m0, m9        ; out7
    WRITE_2x8_10   1,  0, 6, 13, 8, r6+strideq*2, r6+r4
    imul          r6, strideq, 24
    add           r6, %2            ; 24*s
    WRITE_2x8_10  11, 10, 6, 13, 8, r6+strideq*0, r6+strideq*1

    ; Now write middle 16 rows: (8,9)/(22,23), (10,11)/(20,21), (12,13)/(18,19), (14,15)/(16,17)
    ; e[8..15] + bias are at [rsp+151..144*32], odd[7..0] at [rsp+135..128*32]
    ; Pair 8,9 & 22,23:
    mova          m0, [rsp+151*32]  ; e8
    mova          m1, [rsp+150*32]  ; e9
    mova          m8, [rsp+135*32]  ; odd7
    mova          m9, [rsp+134*32]  ; odd6
    psubd        m10, m0, m8        ; out23
    paddd         m0, m0, m8        ; out8
    psubd        m11, m1, m9        ; out22
    paddd         m1, m1, m9        ; out9
    lea           r6, [%2+strideq*8] ; 8*s
    WRITE_2x8_10   0,  1, 6, 13, 8, r6+strideq*0, r6+strideq*1
    imul          r6, strideq, 20
    add           r6, %2            ; 20*s
    WRITE_2x8_10  11, 10, 6, 13, 8, r6+strideq*2, r6+r4
    ; Pair 10,11 & 20,21:
    mova          m0, [rsp+149*32]  ; e10
    mova          m1, [rsp+148*32]  ; e11
    mova          m8, [rsp+133*32]  ; odd5
    mova          m9, [rsp+132*32]  ; odd4
    psubd        m10, m0, m8        ; out21
    paddd         m0, m0, m8        ; out10
    psubd        m11, m1, m9        ; out20
    paddd         m1, m1, m9        ; out11
    WRITE_2x8_10  11, 10, 6, 13, 8, r6+strideq*0, r6+strideq*1
    lea           r6, [%2+strideq*8] ; 8*s
    WRITE_2x8_10   0,  1, 6, 13, 8, r6+strideq*2, r6+r4
    ; Pair 12,13 & 18,19:
    mova          m0, [rsp+147*32]  ; e12
    mova          m1, [rsp+146*32]  ; e13
    mova          m8, [rsp+131*32]  ; odd3
    mova          m9, [rsp+130*32]  ; odd2
    psubd        m10, m0, m8        ; out19
    paddd         m0, m0, m8        ; out12
    psubd        m11, m1, m9        ; out18
    paddd         m1, m1, m9        ; out13
    lea           r6, [r6+strideq*4] ; 12*s
    WRITE_2x8_10   0,  1, 6, 13, 8, r6+strideq*0, r6+strideq*1
    lea           r6, [r6+strideq*4] ; 16*s
    WRITE_2x8_10  11, 10, 6, 13, 8, r6+strideq*2, r6+r4
    ; Pair 14,15 & 16,17:
    mova          m0, [rsp+145*32]  ; e14
    mova          m1, [rsp+144*32]  ; e15
    mova          m8, [rsp+129*32]  ; odd1
    mova          m9, [rsp+128*32]  ; odd0
    psubd        m10, m0, m8        ; out17
    paddd         m0, m0, m8        ; out14
    psubd        m11, m1, m9        ; out16
    paddd         m1, m1, m9        ; out15
    WRITE_2x8_10  11, 10, 6, 13, 8, r6+strideq*0, r6+strideq*1
    lea           r6, [%2+r4*4]     ; 12*s
    WRITE_2x8_10   0,  1, 6, 13, 8, r6+strideq*2, r6+r4
%endmacro

INIT_YMM avx2
cglobal vp9_idct_idct_32x32_add_10, 4, 4, 6, dst, stride, coef, eob
    cmp         eobd, 1
    jg m(vp9_idct_idct_32x32_full_10)
    ; --- DC-ONLY (zero GP pushes, zero XMM saves, zero stack!) ---
    imul         r3d, [coefq], 11585
    mov   dword [coefq], 0
    vpbroadcastd  m3, [pw_clip10]
    add          r3d, 8192
    sar          r3d, 14
    imul         r3d, 11585
    add          r3d, 532480
    sar          r3d, 20
    movd         xm2, r3d
    vpbroadcastw  m2, xm2
    paddsw        m2, m3
    mov          r3d, 16
.dc_loop:
    movu          m0, [dstq+0]
    movu          m1, [dstq+32]
    movu          m4, [dstq+strideq+0]
    movu          m5, [dstq+strideq+32]
    paddsw        m0, m2
    paddsw        m1, m2
    paddsw        m4, m2
    paddsw        m5, m2
    psubusw       m0, m3
    psubusw       m1, m3
    psubusw       m4, m3
    psubusw       m5, m3
    movu   [dstq+0], m0
    movu   [dstq+32], m1
    movu   [dstq+strideq+0], m4
    movu   [dstq+strideq+32], m5
    lea         dstq, [dstq+strideq*2]
    dec          r3d
    jg .dc_loop
    RET

; Stack: 128 YMMs tmp (4096B) + 32 YMMs scratch (1024B) = 160 * 32 = 5120 bytes
cglobal vp9_idct_idct_32x32_full_10, 4, 8, 16, 160*32, dst, stride, coef, eob
    lea           r5, [o_base]
    cmp         eobd, 3
    jle .sub2
    vpbroadcastd m14, [o(pd_8192)]
    vpbroadcastd m15, [o(pd_11585)]
    mov          r6d, eobd          ; preserve eob across Pass 1 (r3 = tmp_ptr)
    mov           r3, rsp
    cmp          r6d, 34
    jle .sub8
    cmp          r6d, 135
    jle .p1_f16_enter

    ; --- FULL / NO_BOTRIGHT Pass 1 (mode 0: 4 strips if full, 2 strips if no_botright) ---
    mov          r7d, 4
    cmp          r6d, 579
    jg .p1_full_loop
    mov          r7d, 2
.p1_full_loop:
    IDCT32_PASS1_STRIP_10 coefq, r3, 0
    add        coefq, 32
    add           r3, 8*128
    dec          r7d
    jg .p1_full_loop
    cmp          r6d, 579
    jle .p1_f16_enter
    sub        coefq, 128
    pxor          m0, m0
    mov          r4d, 128*31
.zloop_full:
    mova [coefq+r4+0],  m0
    mova [coefq+r4+32], m0
    mova [coefq+r4+64], m0
    mova [coefq+r4+96], m0
    sub          r4d, 128
    jge .zloop_full
.pass2_full:
    mov           r3, rsp
    mov          r7d, 4
.p2_full_loop:
    IDCT32_PASS2_STRIP_10 r3, dstq, 0
    add           r3, 32
    add         dstq, 16
    dec          r7d
    jg .p2_full_loop
    RET

.p1_f16_enter:
    ; Shared mode-1 Pass 1: 2 strips (cols 0..15 for sub16, OR cols 16..31 for no_botright)
    mov          r7d, 2
.p1_f16_loop:
    IDCT32_PASS1_STRIP_10 coefq, r3, 1
    add        coefq, 32
    add           r3, 8*128
    dec          r7d
    jg .p1_f16_loop
    cmp          r6d, 135
    jle .sub16_tail
    ; no_botright zeroing (coefq is orig+128 -> rewind 128)
    sub        coefq, 128
    pxor          m0, m0
    mov          r4d, 128*15
.zloop_nbr1:
    mova [coefq+r4+0],  m0
    mova [coefq+r4+32], m0
    mova [coefq+r4+64], m0
    mova [coefq+r4+96], m0
    sub          r4d, 128
    jge .zloop_nbr1
    mov          r4d, 128*31
.zloop_nbr2:
    mova [coefq+r4+0],  m0
    mova [coefq+r4+32], m0
    sub          r4d, 128
    cmp          r4d, 128*16
    jge .zloop_nbr2
    jmp .pass2_full

.sub16_tail:
    ; sub16 zeroing (coefq is orig+64 -> rewind 64) + mode-1 Pass 2 (4 strips)
    sub        coefq, 64
    pxor          m0, m0
    mov          r4d, 128*15
.zloop_s16:
    mova [coefq+r4+0],  m0
    mova [coefq+r4+32], m0
    sub          r4d, 128
    jge .zloop_s16
    mov           r3, rsp
    mov          r7d, 4
.p2_f16_loop:
    IDCT32_PASS2_STRIP_10 r3, dstq, 1
    add           r3, 32
    add         dstq, 16
    dec          r7d
    jg .p2_f16_loop
    RET

.sub8:
    ; Top-left 8x8 only!
    IDCT32_PASS1_STRIP_10 coefq, rsp+0*128, 2
    pxor          m0, m0
    REPX {mova [coefq + 128*x], m0}, 0, 1, 2, 3, 4, 5, 6, 7
    mov           r3, rsp
    mov          r7d, 4
.p2_sub8_loop:
    IDCT32_PASS2_STRIP_10 r3, dstq, 2
    add           r3, 32
    add         dstq, 16
    dec          r7d
    jg .p2_sub8_loop
    RET

.sub2:
    ; Rank-1 + Rank-1 fast path (eob <= 3: only c[0], c[1], c[32] nonzero!)
    mov          r4d, [coefq+0]     ; c[0]
    mov          r6d, [coefq+4]     ; c[1]
    vpbroadcastd xm0, [coefq+128]   ; lane 0: c[32] (for odd_x)
    mov   dword [coefq+0], 0
    mov   dword [coefq+4], 0
    mov   dword [coefq+128], 0
    imul         r4d, 11585
    imul         r6d, 11585
    add          r4d, 8192
    add          r6d, 8192
    sar          r4d, 14            ; e0
    sar          r6d, 14            ; e1 (for odd_y)
    movd         xm1, r6d
    vpbroadcastd xm1, xm1
    vinserti128   m0, m0, xm1, 1    ; m0 = [c[32] x4 | e1 x4]
    vpbroadcastd m14, [o(pd_8192)]
    vpbroadcastd m15, [o(pd_11585)]
    ; Stage 1: [b, a, b, a] in each lane
    pmulld        m0, [pd_sub2_s1]
    paddd         m0, m14
    psrad         m0, 14            ; [b, a, b, a]
    ; Stage 3: [d, c, d, c]
    pshufd        m1, m0, q2301     ; [a, b, a, b]
    vpbroadcastd  m3, [o(pd_16069)]
    vpbroadcastd  m4, [o(pd_3196)]
    pmulld        m2, m0, m3        ; [b*16069, a*16069]
    pmulld        m3, m1, m4        ; [a*3196,  b*3196 ]
    paddd         m4, m2, m3        ; dword 0 = d' = b*16069 + a*3196
    psubd         m3, m3, m2        ; dword 1 = c' = b*3196  - a*16069
    vpblendd      m2, m4, m3, 0xAA  ; [d', c', d', c']
    paddd         m2, m14
    psrad         m2, 14            ; m2 = [d, c, d, c]
    ; Combine m0=[b,a,b,a] and m2=[d,c,d,c] -> m3 = [b, a, d, c]
    punpcklqdq    m3, m0, m2        ; [b, a, d, c] in both lanes!
    ; Stage 5: h = b*15137+a*6270, g = b*6270-a*15137, f = d*15137+c*6270, e = d*6270-c*15137
    pshufd        m1, m3, q2301     ; [a, b, c, d]
    vpbroadcastd  m4, [o(pd_15137)]
    vpbroadcastd  m5, [o(pd_6270)]
    pmulld        m6, m3, m4        ; [b*15137, a*15137, d*15137, c*15137]
    pmulld        m4, m1, m5        ; [a*6270,  b*6270,  c*6270,  d*6270 ]
    paddd         m5, m6, m4        ; evens: h', f'
    psubd         m4, m4, m6        ; odds:  g', e'
    vpblendd      m4, m5, m4, 0xAA  ; [h', g', f', e']
    paddd         m4, m14
    psrad         m4, 14            ; m4 = [h, g, f, e]
    ; Stage 7: sums (b+a, d+c, h+g, f+e)*11585 and diffs (b-a, d-c, h-g, f-e)*11585
    ; First gather evens=[b, d, h, f] and odds=[a, c, g, e]
    shufps        m5, m3, m4, q2020 ; [b, d, h, f]
    shufps        m6, m3, m4, q3131 ; [a, c, g, e]
    paddd         m7, m5, m6        ; [b+a, d+c, h+g, f+e]
    psubd         m8, m5, m6        ; [b-a, d-c, h-g, f-e]
    pmulld        m7, m15
    pmulld        m8, m15
    paddd         m7, m14
    paddd         m8, m14
    psrad         m7, 14            ; [t24a, t25, t27, t26a]
    psrad         m8, 14            ; [t23a, t22, t20, t21a]
    ; Reorder to odd[0..15] = [b, d, f, h,  t27, t26a, t25, t24a,  t23a, t22, t21a, t20,  g, e, c, a]
    pshufd        m5, m5, q2310     ; [b, d, f, h]
    pshufd        m7, m7, q0132     ; [t27, t26a, t25, t24a]
    pshufd        m8, m8, q2310     ; [t23a, t22, t21a, t20]
    pshufd        m6, m6, q0132     ; [g, e, c, a]
    ; Split lane 0 (odd_x) and lane 1 (odd_y):
    ; odd_x[0..7]  = [lane0(m5) | lane0(m7)]
    ; odd_x[8..15] = [lane0(m8) | lane0(m6)]
    ; odd_y[0..7]  = [lane1(m5) | lane1(m7)]
    ; odd_y[8..15] = [lane1(m8) | lane1(m6)]
    vinserti128   m0, m5, xm7, 1    ; odd_x[0..7]
    vinserti128   m1, m8, xm6, 1    ; odd_x[8..15]
    vperm2i128    m2, m5, m7, 0x31  ; odd_y[0..7]
    vperm2i128    m3, m8, m6, 0x31  ; odd_y[8..15]
    ; Store full odd_y[0..31] = [+odd_y[0..15], -odd_y[15..0]] into [rsp+0..127]
    mova          m9, [pd_rev8]
    pxor         m10, m10
    vpermd        m4, m9, m3        ; odd_y[15..8]
    vpermd        m5, m9, m2        ; odd_y[7..0]
    psubd         m4, m10, m4       ; -odd_y[15..8]
    psubd         m5, m10, m5       ; -odd_y[7..0]
    mova    [rsp+0 ], m2
    mova    [rsp+32], m3
    mova    [rsp+64], m4
    mova    [rsp+96], m5
    ; Compute even_x[0..31] = ((e0 ± odd_x) * 11585 + 8192) >> 14 + clip10_6!
    movd         xm6, r4d
    vpbroadcastd  m6, xm6           ; e0
    vpermd        m2, m9, m1        ; odd_x[15..8]
    vpermd        m3, m9, m0        ; odd_x[7..0]
    paddd         m0, m6, m0        ; col0[0..7]
    paddd         m1, m6, m1        ; col0[8..15]
    psubd         m2, m6, m2        ; col0[16..23]
    psubd         m3, m6, m3        ; col0[24..31]
    pmulld        m0, m15
    pmulld        m1, m15
    pmulld        m2, m15
    pmulld        m3, m15
    paddd         m0, m14
    paddd         m1, m14
    paddd         m2, m14
    paddd         m3, m14
    psrad         m0, 14
    psrad         m1, 14
    psrad         m2, 14
    psrad         m3, 14
    vpbroadcastd m12, [o(pd_clip10_6)]
    vpbroadcastd m13, [o(pw_clip10)]
    paddd         m0, m12           ; even_x[0..7]  + clip10_6
    paddd         m1, m12           ; even_x[8..15] + clip10_6
    paddd         m2, m12           ; even_x[16..23]+ clip10_6
    paddd         m3, m12           ; even_x[24..31]+ clip10_6
    ; Loop 32 rows (1 row per iter = 2 YMM stores, super tight!)
    xor          r4d, r4d
.sub2_loop:
    vpbroadcastd  m4, [rsp+r4*4]
    paddd         m5, m0, m4
    paddd         m6, m1, m4
    paddd         m7, m2, m4
    paddd         m8, m3, m4
    psrad         m5, 6
    psrad         m6, 6
    psrad         m7, 6
    psrad         m8, 6
    packssdw      m5, m5, m6
    packssdw      m7, m7, m8
    vpermq        m5, m5, q3120
    vpermq        m7, m7, q3120
    movu          m9, [dstq+0]
    movu         m10, [dstq+32]
    paddsw        m9, m5
    paddsw       m10, m7
    psubusw       m9, m13
    psubusw      m10, m13
    movu    [dstq+0], m9
    movu   [dstq+32], m10
    add         dstq, strideq
    inc          r4d
    cmp          r4d, 32
    jl .sub2_loop
    RET

;==============================================================================
; 12-bit exact helpers (256-bit vpmaddwd lo/hi split — ZERO 32-bit overflow!)
;==============================================================================

; Exact 12-bit 2D rotation:
;   dst1 (in m%1) = (m%1 * c1 - m%2 * c2 + 8192) >> 14
;   dst2 (in m%2) = (m%1 * c2 + m%2 * c1 + 8192) >> 14
; (or negated dst2 by passing pw_mc2_mc1 as %9!)
%macro ITX_MULSUB_2D_12_RM 9 ; s1, s2, t1, t2, t3, rnd, mask, c1_mc2, c2_c1
    pand         m%3, m%1, m%7          ; lo_a
    pand         m%4, m%2, m%7          ; lo_b
    pslld        m%4, 16
    por          m%3, m%3, m%4          ; t1 = [lo_a, lo_b]
    psrad        m%1, 14                ; hi_a
    psrad        m%2, 14                ; hi_b
    pslld        m%2, 16
    vpblendw     m%1, m%1, m%2, 0xAA    ; m1 = [hi_a, hi_b]
%ifidn %5, _
    pmaddwd      m%4, m%3, m%8          ; t2 = lo1
    pmaddwd      m%3, m%3, m%9          ; t1 = lo2
    pmaddwd      m%2, m%1, m%9          ; m2 = hi2
    pmaddwd      m%1, m%1, m%8          ; m1 = hi1
    paddd        m%4, m%6
    paddd        m%3, m%6
    psrad        m%4, 14
    psrad        m%3, 14
    paddd        m%1, m%4
    paddd        m%2, m%3
%else
    vpbroadcastd m%5, [o(pw_%8)]
    pmaddwd      m%4, m%3, m%5          ; t2 = lo1
    pmaddwd      m%5, m%1, m%5          ; t3 = hi1
    vpbroadcastd m%2, [o(pw_%9)]
    pmaddwd      m%3, m%3, m%2          ; t1 = lo2
    pmaddwd      m%2, m%1, m%2          ; m2 = hi2
    paddd        m%4, m%6
    paddd        m%3, m%6
    psrad        m%4, 14
    psrad        m%3, 14
    paddd        m%1, m%5, m%4
    paddd        m%2, m%2, m%3
%endif
%endmacro

; Convenience wrapper with m14 = pd_8192, m15 = pd_3fff
%macro ITX_MULSUB_2D_12 7 ; s1, s2, t1, t2, t3, c1_mc2, c2_c1
    ITX_MULSUB_2D_12_RM %1, %2, %3, %4, %5, 14, 15, %6, %7
%endmacro

; Unshifted lo/hi split rotation for IADST8/IADST16 (m15 = pd_3fff):
; Out: m%1=hi1, m%2=hi2, m%3=lo1, m%4=lo2; clobbers m%5 if memory labels
%macro ITX_MULSUB_2D_12_SPLIT 7 ; s1_hi1, s2_hi2, lo1, lo2, tmp, c1_mc2, c2_c1
    pand         m%3, m%1, m15
    pand         m%4, m%2, m15
    pslld        m%4, 16
    por          m%4, m%3, m%4          ; [lo_a, lo_b]
    psrad        m%1, 14
    psrad        m%2, 14
    pslld        m%2, 16
    vpblendw     m%1, m%1, m%2, 0xAA    ; [hi_a, hi_b]
%ifidn %5, _
    pmaddwd      m%3, m%4, m%6          ; lo1
    pmaddwd      m%4, m%4, m%7          ; lo2
    pmaddwd      m%2, m%1, m%7          ; hi2
    pmaddwd      m%1, m%1, m%6          ; hi1
%else
    vpbroadcastd m%5, [o(pw_%6)]
    pmaddwd      m%3, m%4, m%5          ; lo1
    pmaddwd      m%5, m%1, m%5          ; hi1
    vpbroadcastd m%2, [o(pw_%7)]
    pmaddwd      m%4, m%4, m%2          ; lo2
    pmaddwd      m%2, m%1, m%2          ; hi2
    mova         m%1, m%5               ; hi1
%endif
%endmacro

; Combine unshifted lo/hi split pairs (m14 = pd_8192):
;   m%1 = (hiA + hiB) + ((loA + loB + 8192) >> 14)
;   m%5 = (hiA - hiB) + ((loA - loB + 8192) >> 14)
; Safe when %5 == %2; clobbers m%3, m%4, m%6.
%macro COMBINE_SPLIT_12 6 ; hiA_sum, hiB, loA, loB, dst_diff, tmp
    paddd        m%3, m14
    psubd        m%6, m%3, m%4
    paddd        m%3, m%4
    psrad        m%6, 14
    psrad        m%3, 14
    paddd        m%4, m%1, m%2
    psubd        m%5, m%1, m%2
    paddd        m%1, m%4, m%3
    paddd        m%5, m%6
%endmacro

; Single-input exact 12-bit multiply: dst = (src * coef_reg + 8192) >> 14
; dst may equal src; m14 = pd_8192, m15 = pd_3fff (or explicit rnd/mask in _RM)
%macro MUL1_12_RM 6 ; dst, src, coef_reg, tmp, rnd, mask
    pand         m%4, m%2, m%6
    psrad        m%1, m%2, 14
    pmulld       m%4, m%4, m%3
    pmulld       m%1, m%1, m%3
    paddd        m%4, m%5
    psrad        m%4, 14
    paddd        m%1, m%4
%endmacro

%macro MUL1_12 4 ; dst, src, coef_reg, tmp
    MUL1_12_RM %1, %2, %3, %4, 14, 15
%endmacro

; Single-input pair multiply (splits src ONCE!):
;   m%1 (in-place) = (src * c1 + 8192) >> 14
;   m%2            = (src * c2 + 8192) >> 14  (or (8192 - src * c2) >> 14 if %7 == 1)
%macro MUL1_PAIR_12 6-7 0 ; src_dst1, dst2, tmp1, tmp2, c1, c2, neg_dst2
    pand         m%3, m%1, m15
    psrad        m%1, m%1, 14
    vpbroadcastd m%4, [o(pd_%6)]
    pmulld       m%2, m%3, m%4
    pmulld       m%4, m%1, m%4
%if %7
    psubd        m%2, m14, m%2
    psrad        m%2, 14
    psubd        m%2, m%2, m%4
%else
    paddd        m%2, m14
    psrad        m%2, 14
    paddd        m%2, m%4
%endif
    vpbroadcastd m%4, [o(pd_%5)]
    pmulld       m%3, m%3, m%4
    pmulld       m%1, m%1, m%4
    paddd        m%3, m14
    psrad        m%3, 14
    paddd        m%1, m%3
%endmacro

; Unshifted single-input split (for IADST16 fast path):
;   In: m%1=src; Out: m%1=hi1 (negated if %8), m%2=hi2, m%3=lo1 (negated if %8), m%4=lo2
%macro MUL1_SPLIT_12 8 ; src_hi1, hi2, lo1, lo2, tmp, c1, c2, neg1
    pand         m%3, m%1, m15
    psrad        m%1, m%1, 14
    vpbroadcastd m%5, [o(pd_%7)]
    pmulld       m%4, m%3, m%5
    pmulld       m%2, m%1, m%5
    vpbroadcastd m%5, [o(pd_%6)]
    pmulld       m%3, m%3, m%5
    pmulld       m%1, m%1, m%5
%if %8
    pxor         m%5, m%5
    psubd        m%3, m%5, m%3
    psubd        m%1, m%5, m%1
%endif
%endmacro

; Write 2 rows of 8 12-bit pixels (each row = 8 dwords in rA, rB already rounded with pd_16/pd_32)
%macro WRITE_2x8_12 8 ; rA, rB, shift, zero_reg, clip4095_reg, tmp1, dst_off0, dst_off1
    psrad        m%1, %3
    psrad        m%2, %3
    packssdw     m%1, m%1, m%2
    vpermq       m%1, m%1, q3120
    movu        xm%6, [%7]
    vinserti128  m%6, m%6, [%8], 1
    paddsw       m%6, m%1
    pmaxsw       m%6, m%4
    pminsw       m%6, m%5
    movu        [%7], xm%6
    vextracti128 [%8], m%6, 1
%endmacro

;==============================================================================
; 12-bit 4x4 IDCT / IADST (INIT_YMM avx2 — 2-YMM lane-paired, 0-1 XMM saves!)
;==============================================================================

; In/out: m0=[r0|r1], m1=[r2|r3]; temps: m2..m5 (6 YMMs total!)
%macro IDCT4_1D_12_YMM 0
    vpbroadcastd  m4, [pd_3fff]
    pand          m2, m0, m4            ; [lo0 | lo1]
    pand          m3, m1, m4            ; [lo2 | lo3]
    pslld         m3, 16
    por           m2, m2, m3            ; [lo0,lo2 | lo1,lo3]
    psrad         m0, 14
    psrad         m1, 14
    pslld         m1, 16
    vpblendw      m0, m0, m1, 0xAA      ; [hi0,hi2 | hi1,hi3]
    mova          m4, [pw4_idct_a]
    mova          m5, [pw4_idct_b]
    pmaddwd       m3, m2, m4            ; [lo_t1 | lo_t2]
    pmaddwd       m2, m2, m5            ; [lo_t0 | lo_t3]
    pmaddwd       m1, m0, m5            ; [hi_t0 | hi_t3]
    pmaddwd       m0, m0, m4            ; [hi_t1 | hi_t2]
    vpbroadcastd  m4, [pd_8192]
    paddd         m3, m4
    paddd         m2, m4
    psrad         m3, 14
    psrad         m2, 14
    paddd         m0, m3                ; [t1 | t2]
    paddd         m1, m2                ; [t0 | t3]
    vperm2i128    m2, m1, m0, 0x20      ; [t0 | t1]
    vperm2i128    m3, m1, m0, 0x31      ; [t3 | t2]
    paddd         m0, m2, m3            ; [out0 | out1]
    psubd         m1, m2, m3            ; [out3 | out2]
    vperm2i128    m1, m1, m1, 0x01      ; [out2 | out3]
%endmacro

; In/out: m0=[r0|r1], m1=[r2|r3]; temps: m2..m6 (7 YMMs total!)
%macro IADST4_1D_12_YMM 0
    vpbroadcastd  m6, [pd_3fff]
    pand          m2, m0, m6            ; [lo0 | lo1]
    pand          m3, m1, m6            ; [lo2 | lo3]
    psrad         m0, 14                ; [hi0 | hi1]
    psrad         m1, 14                ; [hi2 | hi3]
    vextracti128 xm4, m2, 1
    pslld        xm4, 16
    por          xm2, xm2, xm4          ; [lo0, lo1]
    vinserti128   m2, m2, xm2, 1        ; [[lo0,lo1] | [lo0,lo1]]
    vextracti128 xm4, m3, 1
    pslld        xm4, 16
    por          xm3, xm3, xm4          ; [lo2, lo3]
    vinserti128   m3, m3, xm3, 1        ; [[lo2,lo3] | [lo2,lo3]]
    vextracti128 xm4, m0, 1
    pslld        xm4, 16
    vpblendw     xm0, xm0, xm4, 0xAA    ; [hi0, hi1]
    vinserti128   m0, m0, xm0, 1        ; [[hi0,hi1] | [hi0,hi1]]
    vextracti128 xm4, m1, 1
    pslld        xm4, 16
    vpblendw     xm1, xm1, xm4, 0xAA    ; [hi2, hi3]
    vinserti128   m1, m1, xm1, 1        ; [[hi2,hi3] | [hi2,hi3]]
    ; Compute [out0 | out1] and [out2 | out3] via 8 YMM vpmaddwds
    pmaddwd       m4, m2, [pw4_adst_01a]
    pmaddwd       m5, m3, [pw4_adst_01b]
    paddd         m4, m5                ; lo_01
    pmaddwd       m5, m0, [pw4_adst_01a]
    pmaddwd       m6, m1, [pw4_adst_01b]
    paddd         m5, m6                ; hi_01
    pmaddwd       m2, m2, [pw4_adst_23a]
    pmaddwd       m3, m3, [pw4_adst_23b]
    paddd         m2, m3                ; lo_23
    pmaddwd       m0, m0, [pw4_adst_23a]
    pmaddwd       m1, m1, [pw4_adst_23b]
    paddd         m1, m0                ; hi_23
    vpbroadcastd  m6, [pd_8192]
    paddd         m4, m6
    paddd         m2, m6
    psrad         m4, 14
    psrad         m2, 14
    paddd         m0, m5, m4            ; [out0 | out1]
    paddd         m1, m1, m2            ; [out2 | out3]
%endmacro

; Store 4x4 12-bit pixels from m0=[r0|r1], m1=[r2|r3] (uses m2..m4, r3 as stride3)
%macro STORE_4x4_12_YMM 0
    vpbroadcastd  m4, [pd_8]
    paddd         m0, m4
    paddd         m1, m4
    psrad         m0, 4
    psrad         m1, 4
    packssdw      m0, m0, m1            ; [r0_w, r2_w | r1_w, r3_w]
    vpermq        m0, m0, q3120         ; [r0_w, r1_w | r2_w, r3_w]
    lea           r3, [strideq*3]
    movq         xm2, [dstq+strideq*0]
    movhps       xm2, [dstq+strideq*1]
    movq         xm3, [dstq+strideq*2]
    movhps       xm3, [dstq+r3       ]
    vinserti128   m2, m2, xm3, 1
    pxor          m3, m3
    vpbroadcastd  m4, [pw_4095_d]
    paddsw        m2, m0
    pmaxsw        m2, m3
    pminsw        m2, m4
    vextracti128 xm3, m2, 1
    movq   [dstq+strideq*0], xm2
    movhps [dstq+strideq*1], xm2
    movq   [dstq+strideq*2], xm3
    movhps [dstq+r3       ], xm3
%endmacro

INIT_YMM avx2
cglobal vp9_idct_idct_4x4_add_12, 4, 4, 6, dst, stride, coef, eob
    cmp         eobd, 1
    jg .full
    ; Zero GP pushes, zero XMM saves!
    movsxd        r3, dword [coefq]
    mov   dword [coefq], 0
    imul          r3, 11585
    add           r3, 8192
    sar           r3, 14
    imul          r3, 11585
    lea        coefq, [strideq*3]
    add           r3, 139264
    sar           r3, 18
    movd         xm2, r3d
    packssdw     xm2, xm2
    pmaxsw       xm2, [pw_m4095_x]
    pminsw       xm2, [pw_4095_x]
    vpbroadcastw xm2, xm2
    vpbroadcastd xm3, [pw_clip12]
    paddsw       xm2, xm3
    movq         xm0, [dstq+strideq*0]
    movhps       xm0, [dstq+strideq*1]
    movq         xm1, [dstq+strideq*2]
    movhps       xm1, [dstq+coefq    ]
    paddsw       xm0, xm2
    paddsw       xm1, xm2
    psubusw      xm0, xm3
    psubusw      xm1, xm3
    movq   [dstq+strideq*0], xm0
    movhps [dstq+strideq*1], xm0
    movq   [dstq+strideq*2], xm1
    movhps [dstq+coefq    ], xm1
    RET
.full:
    mova          m0, [coefq+32*0]
    mova          m1, [coefq+32*1]
    pxor          m2, m2
    mova   [coefq+32*0], m2
    mova   [coefq+32*1], m2
    IDCT4_1D_12_YMM
    TRANSPOSE4x4D_2YMM
    IDCT4_1D_12_YMM
    STORE_4x4_12_YMM
    RET

%macro IADST4_12_FN 4 ; n1, m1, n2, m2
INIT_YMM avx2
cglobal vp9_%1_%3_4x4_add_12, 3, 4, 7, dst, stride, coef
    mova          m0, [coefq+32*0]
    mova          m1, [coefq+32*1]
    pxor          m2, m2
    mova   [coefq+32*0], m2
    mova   [coefq+32*1], m2
    %2_1D_12_YMM
    TRANSPOSE4x4D_2YMM
    %4_1D_12_YMM
    STORE_4x4_12_YMM
    RET
%endmacro

IADST4_12_FN idct,  IDCT4,  iadst, IADST4
IADST4_12_FN iadst, IADST4, idct,  IDCT4
IADST4_12_FN iadst, IADST4, iadst, IADST4

;==============================================================================
; 12-bit 8x8 IDCT / IADST (INIT_YMM avx2 — 100% IN-REGISTER, ZERO STACK!)
;==============================================================================

; In/out: m0..m7, m14=pd_8192, m15=pd_3fff, temps: m8..m13
%macro IDCT8_1D_12 0
    psubd         m8, m0, m4
    paddd         m0, m4
    vpbroadcastd m11, [o(pd_11585)]
    MUL1_12        0, 0, 11, 9          ; t0a
    MUL1_12        8, 8, 11, 9          ; t1a
    ITX_MULSUB_2D_12  2, 6, 4, 9, 10,  6270_m15137, 15137_6270  ; m2=t2a, m6=t3a
    ITX_MULSUB_2D_12  1, 7, 4, 9, 10,  3196_m16069, 16069_3196  ; m1=t4a, m7=t7a
    ITX_MULSUB_2D_12  5, 3, 4, 9, 10, 13623_m9102,   9102_13623 ; m5=t5a, m3=t6a
    psubd         m9, m0, m6            ; t3
    paddd         m0, m6                ; t0
    psubd        m10, m8, m2            ; t2
    paddd         m8, m2                ; t1
    psubd         m6, m1, m5            ; t5a'
    paddd         m1, m5                ; t4
    psubd         m2, m7, m3            ; t6a'
    paddd         m7, m3                ; t7
    psubd         m3, m2, m6            ; t6a' - t5a'
    paddd         m2, m6                ; t6a' + t5a'
    MUL1_12        3, 3, 11, 12         ; t5
    MUL1_12        2, 2, 11, 12         ; t6
    psubd        m11, m0, m7            ; out7
    paddd         m0, m7                ; out0
    psubd         m6, m8, m2            ; out6
    paddd         m2, m8, m2            ; out1
    psubd         m5, m10, m3           ; out5
    paddd         m3, m10, m3           ; out2
    psubd         m4, m9, m1            ; out4
    paddd         m9, m1                ; out3
    mova          m1, m2
    mova          m2, m3
    mova          m3, m9
    mova          m7, m11
%endmacro

; Fast 4-input IDCT8_1D_12 (in0..3 in m0..m3, in4..7 == 0; works for both XMM and YMM!)
%macro IDCT8_1D_12_FAST 0
    vpbroadcastd m11, [o(pd_11585)]
    MUL1_12        0, 0, 11, 8          ; t0a = t1a
    MUL1_PAIR_12   2, 6, 8, 9,  6270, 15137, 0 ; m2=t2a, m6=t3a
    MUL1_PAIR_12   1, 7, 8, 9,  3196, 16069, 0 ; m1=t4a, m7=t7a
    MUL1_PAIR_12   3, 5, 8, 9, 13623,  9102, 1 ; m3=t6a, m5=t5a = (8192-in3*9102)>>14
    psubd         m9, m0, m6            ; t3
    paddd         m8, m0, m6            ; t0
    psubd        m10, m0, m2            ; t2
    paddd         m0, m2                ; t1
    psubd         m6, m1, m5            ; t5a'
    paddd         m1, m5                ; t4
    psubd         m2, m7, m3            ; t6a'
    paddd         m7, m3                ; t7
    psubd         m3, m2, m6
    paddd         m2, m6
    MUL1_12        3, 3, 11, 12         ; t5
    MUL1_12        2, 2, 11, 12         ; t6
    psubd        m11, m8, m7            ; out7
    paddd         m8, m7                ; out0
    psubd         m6, m0, m2            ; out6
    paddd         m2, m0, m2            ; out1
    psubd         m5, m10, m3           ; out5
    paddd         m3, m10, m3           ; out2
    psubd         m4, m9, m1            ; out4
    paddd         m9, m1                ; out3
    mova          m0, m8
    mova          m1, m2
    mova          m2, m3
    mova          m3, m9
    mova          m7, m11
%endmacro

; 12-bit 1D IADST8: 100% in-register, zero stack!
; In/out: m0..m7, m14=pd_8192, m15=pd_3fff, temps: m8..m13
%macro IADST8_1D_12 0
    ; Quad A: (in7, in0) and (in3, in4) -> m0=t0, m7=t1, m4=t4, m3=t5 (untouched: m1, m2, m5, m6)
    ITX_MULSUB_2D_12_SPLIT 7, 0,  8,  9, 10,  1606_m16305, 16305_1606 ; m7=t1a_hi, m0=t0a_hi, m8=t1a_lo, m9=t0a_lo
    ITX_MULSUB_2D_12_SPLIT 3, 4, 10, 11, 12, 12665_m10394, 10394_12665 ; m3=t5a_hi, m4=t4a_hi, m10=t5a_lo, m11=t4a_lo
    COMBINE_SPLIT_12 0, 4, 9, 11, 4, 12 ; m0=t0, m4=t4
    COMBINE_SPLIT_12 7, 3, 8, 10, 3, 12 ; m7=t1, m3=t5
    ; Quad B: (in5, in2) and (in1, in6) -> m2=t2, m5=t3, m6=t6, m1=t7 (untouched: m0, m3, m4, m7)
    ITX_MULSUB_2D_12_SPLIT 5, 2,  8,  9, 10,  7723_m14449, 14449_7723 ; m5=t3a_hi, m2=t2a_hi, m8=t3a_lo, m9=t2a_lo
    ITX_MULSUB_2D_12_SPLIT 1, 6, 10, 11, 12, 15679_m4756,   4756_15679 ; m1=t7a_hi, m6=t6a_hi, m10=t7a_lo, m11=t6a_lo
    COMBINE_SPLIT_12 2, 6, 9, 11, 6, 12 ; m2=t2, m6=t6
    COMBINE_SPLIT_12 5, 1, 8, 10, 1, 12 ; m5=t3, m1=t7
    ; Stage 2: (t4=m4, t5=m3) and (t7=m1, t6=m6) with (6270, 15137)
    ; First save t0+t2, t0-t2, t1+t3, t1-t3 in m0, m2, m7, m5 (untouched: m4, m3, m1, m6!)
    ; Even better: run Stage 2 on m4, m3, m1, m6 using m8..m13!
    ITX_MULSUB_2D_12_SPLIT 4, 3,  8,  9, 10,  6270_m15137, 15137_6270 ; m4=t5a_hi, m3=t4a_hi, m8=t5a_lo, m9=t4a_lo
    ITX_MULSUB_2D_12_SPLIT 1, 6, 10, 11, 12, 15137_m6270,   6270_15137 ; m1=t6a_hi, m6=t7a_hi, m10=t6a_lo, m11=t7a_lo
    COMBINE_SPLIT_12 3, 1, 9, 10, 1, 12 ; m3=-out1, m1=t6'
    COMBINE_SPLIT_12 4, 6, 8, 11, 6, 12 ; m4=out6,  m6=t7'
    ; Now m0=t0, m2=t2, m7=t1, m5=t3, m3=-out1, m4=out6, m1=t6', m6=t7'
    psubd         m8, m0, m2            ; t2'
    paddd         m0, m2                ; out0 -> OUT m0!
    psubd         m9, m7, m5            ; t3'
    paddd         m7, m5                ; -out7
    ; Final 11585 stage
    paddd        m10, m8, m9            ; t2'+t3'
    psubd         m9, m8, m9            ; t2'-t3'
    paddd         m2, m1, m6            ; t6'+t7'
    psubd         m5, m1, m6            ; t6'-t7'
    vpbroadcastd m11, [o(pd_11585)]
    MUL1_12       10, 10, 11, 12        ; -out3
    MUL1_12        9,  9, 11, 12        ; out4
    MUL1_12        2,  2, 11, 12        ; out2 -> OUT m2!
    MUL1_12        5,  5, 11, 12        ; -out5
    pxor         m12, m12
    psubd         m1, m12, m3           ; out1 -> OUT m1!
    psubd         m3, m12, m10          ; out3 -> OUT m3!
    psubd         m5, m12, m5           ; out5 -> OUT m5!
    mova          m6, m4                ; out6 -> OUT m6!
    mova          m4, m9                ; out4 -> OUT m4!
    psubd         m7, m12, m7           ; out7 -> OUT m7!
%endmacro

%macro WRITE_8x8_12 0 ; m0..m7 = rows 0..7 (dwords)
    vpbroadcastd  m8, [o(pd_16)]
    pxor          m9, m9
    vpbroadcastd m10, [o(pw_4095_d)]
    paddd         m0, m8
    paddd         m1, m8
    paddd         m2, m8
    paddd         m3, m8
    paddd         m4, m8
    paddd         m5, m8
    paddd         m6, m8
    paddd         m7, m8
    lea           r4, [strideq*3]
    lea           r6, [dstq+strideq*4]
    WRITE_2x8_12   0, 1, 5, 9, 10, 11, dstq+strideq*0, dstq+strideq*1
    WRITE_2x8_12   2, 3, 5, 9, 10, 11, dstq+strideq*2, dstq+r4
    WRITE_2x8_12   4, 5, 5, 9, 10, 11, r6  +strideq*0, r6  +strideq*1
    WRITE_2x8_12   6, 7, 5, 9, 10, 11, r6  +strideq*2, r6  +r4
%endmacro

INIT_YMM avx2
cglobal vp9_idct_idct_8x8_add_12, 4, 4, 5, dst, stride, coef, eob
    cmp         eobd, 1
    jg m(vp9_idct_idct_8x8_full_12)
    ; DC-only (64-bit exact, zero GP pushes, zero XMM saves!)
    movsxd        r3, dword [coefq]
    mov   dword [coefq], 0
    imul          r3, 11585
    add           r3, 8192
    sar           r3, 14
    imul          r3, 11585
    lea        coefq, [strideq*3]
    add           r3, 270336            ; (16 << 14) + 8192
    sar           r3, 19
    movd         xm2, r3d
    packssdw     xm2, xm2
    pmaxsw       xm2, [pw_m4095_x]
    pminsw       xm2, [pw_4095_x]
    vpbroadcastw  m2, xm2
    vpbroadcastd  m3, [pw_clip12]
    paddsw        m2, m3
    lea           r3, [dstq+strideq*4]
    movu         xm0, [dstq+strideq*0]
    movu         xm1, [dstq+strideq*2]
    vinserti128   m0, m0, [dstq+strideq*1], 1
    vinserti128   m1, m1, [dstq+coefq    ], 1
    paddsw        m0, m2
    paddsw        m1, m2
    psubusw       m0, m3
    psubusw       m1, m3
    movu   [dstq+strideq*0], xm0
    vextracti128 [dstq+strideq*1], m0, 1
    movu   [dstq+strideq*2], xm1
    vextracti128 [dstq+coefq    ], m1, 1
    movu         xm0, [r3  +strideq*0]
    movu         xm1, [r3  +strideq*2]
    vinserti128   m0, m0, [r3  +strideq*1], 1
    vinserti128   m1, m1, [r3  +coefq    ], 1
    paddsw        m0, m2
    paddsw        m1, m2
    psubusw       m0, m3
    psubusw       m1, m3
    movu   [r3  +strideq*0], xm0
    vextracti128 [r3  +strideq*1], m0, 1
    movu   [r3  +strideq*2], xm1
    vextracti128 [r3  +coefq    ], m1, 1
    RET

cglobal vp9_idct_idct_8x8_full_12, 4, 7, 16, dst, stride, coef, eob
    lea           r5, [o_base]
    cmp         eobd, 12
    jg .full
.sub4:
    vpbroadcastd m14, [o(pd_8192)]
    vpbroadcastd m15, [o(pd_3fff)]
INIT_XMM avx2
    mova          m0, [coefq+32*0]
    mova          m1, [coefq+32*1]
    mova          m2, [coefq+32*2]
    mova          m3, [coefq+32*3]
    pxor          m8, m8
    mova   [coefq+32*0], m8
    mova   [coefq+32*1], m8
    mova   [coefq+32*2], m8
    mova   [coefq+32*3], m8
    IDCT8_1D_12_FAST
    punpckhdq     m8, m0, m1
    punpckldq     m0, m0, m1
    punpckhdq     m1, m2, m3
    punpckldq     m2, m2, m3
    punpckhdq     m3, m4, m5
    punpckldq     m4, m4, m5
    punpckhdq     m5, m6, m7
    punpckldq     m6, m6, m7
    punpckhqdq    m7, m0, m2
    punpcklqdq    m0, m0, m2
    punpcklqdq    m2, m8, m1
    punpckhqdq    m8, m8, m1
    punpckhqdq    m1, m4, m6
    punpcklqdq    m4, m4, m6
    punpcklqdq    m6, m3, m5
    punpckhqdq    m3, m3, m5
INIT_YMM avx2
    vinserti128   m0, m0, xm4, 1
    vinserti128   m1, m7, xm1, 1
    vinserti128   m2, m2, xm6, 1
    vinserti128   m3, m8, xm3, 1
    IDCT8_1D_12_FAST
    WRITE_8x8_12
    RET

.full:
    mova          m0, [coefq+32*0]
    mova          m1, [coefq+32*1]
    mova          m2, [coefq+32*2]
    mova          m3, [coefq+32*3]
    mova          m4, [coefq+32*4]
    mova          m5, [coefq+32*5]
    mova          m6, [coefq+32*6]
    mova          m7, [coefq+32*7]
    pxor          m8, m8
    REPX {mova [coefq+32*x], m8}, 0, 1, 2, 3, 4, 5, 6, 7
    vpbroadcastd m14, [o(pd_8192)]
    vpbroadcastd m15, [o(pd_3fff)]
    IDCT8_1D_12
    TRANSPOSE8x8D_NS 0, 1, 2, 3, 4, 5, 6, 7, 8
    IDCT8_1D_12
    WRITE_8x8_12
    RET

%macro IADST8_12_FN 4 ; n1, m1, n2, m2
INIT_YMM avx2
cglobal vp9_%1_%3_8x8_add_12, 4, 7, 16, dst, stride, coef, eob
    lea           r5, [o_base]
    mova          m0, [coefq+32*0]
    mova          m1, [coefq+32*1]
    mova          m2, [coefq+32*2]
    mova          m3, [coefq+32*3]
    mova          m4, [coefq+32*4]
    mova          m5, [coefq+32*5]
    mova          m6, [coefq+32*6]
    mova          m7, [coefq+32*7]
    pxor          m8, m8
    REPX {mova [coefq+32*x], m8}, 0, 1, 2, 3, 4, 5, 6, 7
    vpbroadcastd m14, [o(pd_8192)]
    vpbroadcastd m15, [o(pd_3fff)]
    %2_1D_12
    TRANSPOSE8x8D_NS 0, 1, 2, 3, 4, 5, 6, 7, 8
    %4_1D_12
    WRITE_8x8_12
    RET
%endmacro

IADST8_12_FN idct,  IDCT8,  iadst, IADST8
IADST8_12_FN iadst, IADST8, idct,  IDCT8
IADST8_12_FN iadst, IADST8, iadst, IADST8

;==============================================================================
; 12-bit 16x16 IDCT / IADST (INIT_YMM avx2 — compact 2-strip loops + sparse!)
;==============================================================================

%macro IDCT16_ODD_12_TAIL 0 ; m0=t8a, m7=t15a, m4=t9a, m3=t14a, m2=t10a, m5=t13a, m6=t11a, m1=t12a
    psubd         m8, m0, m4            ; t9
    paddd         m0, m4                ; t8
    psubd         m9, m7, m3            ; t14
    paddd         m7, m3                ; t15
    psubd        m10, m6, m2            ; t10
    paddd         m2, m6                ; t11
    psubd        m11, m1, m5            ; t13
    paddd         m1, m5                ; t12
    vpbroadcastd m12, [o(pw_6270_m15137)]
    vpbroadcastd m13, [o(pw_15137_6270)]
    ITX_MULSUB_2D_12  9,  8, 3, 4, _, 12, 13 ; m9=t9a, m8=t14a
    vpbroadcastd m13, [o(pw_m15137_m6270)]
    ITX_MULSUB_2D_12 11, 10, 3, 4, _, 12, 13 ; m11=t13a, m10=t10a
    psubd         m3, m0, m2            ; t11a
    paddd         m0, m2                ; t8a  -> OUT m0
    psubd         m4, m7, m1            ; t12a
    paddd         m7, m1                ; t15a -> OUT m7
    psubd         m2, m9, m10           ; t10
    paddd         m1, m9, m10           ; t9   -> OUT m1
    psubd         m5, m8, m11           ; t13
    paddd         m6, m8, m11           ; t14  -> OUT m6
    psubd         m8, m5, m2            ; t13 - t10
    paddd         m5, m2                ; t13 + t10
    psubd         m9, m4, m3            ; t12a - t11a
    paddd         m4, m3                ; t12a + t11a
    vpbroadcastd m12, [o(pd_11585)]
    MUL1_12        2, 8, 12, 13         ; t10a -> OUT m2
    MUL1_12        5, 5, 12, 13         ; t13a -> OUT m5
    MUL1_12        3, 9, 12, 13         ; t11  -> OUT m3
    MUL1_12        4, 4, 12, 13         ; t12  -> OUT m4
%endmacro

%macro IDCT16_ODD_12_FULL 0
    ITX_MULSUB_2D_12  0, 7, 8, 9, 10,  1606_m16305, 16305_1606
    ITX_MULSUB_2D_12  4, 3, 8, 9, 10, 12665_m10394, 10394_12665
    ITX_MULSUB_2D_12  2, 5, 8, 9, 10,  7723_m14449, 14449_7723
    ITX_MULSUB_2D_12  6, 1, 8, 9, 10, 15679_m4756,   4756_15679
    IDCT16_ODD_12_TAIL
%endmacro

%macro IDCT16_ODD_12_FAST 0 ; m0=in1, m1=in3, m2=in5, m3=in7
    MUL1_PAIR_12  0, 7, 8, 9,  1606, 16305, 0 ; m0=t8a,  m7=t15a
    MUL1_PAIR_12  3, 4, 8, 9, 12665, 10394, 1 ; m3=t14a, m4=t9a
    MUL1_PAIR_12  2, 5, 8, 9,  7723, 14449, 0 ; m2=t10a, m5=t13a
    MUL1_PAIR_12  1, 6, 8, 9, 15679,  4756, 1 ; m1=t12a, m6=t11a
    IDCT16_ODD_12_TAIL
%endmacro

%macro IDCT16_1D_12_PARTS 4 ; src_ptr, row_stride, scratch_ptr, mode (0=full, 1=fast8, 2=sub4)
%if %4 == 2
    ; Sub-4 mode: ONLY in0, in1, in2, in3 nonzero!
    mova          m0, [%1 + 0*%2]
    mova          m1, [%1 + 2*%2]
    vpbroadcastd m11, [o(pd_11585)]
    MUL1_12        0, 0, 11, 8          ; t0a
    MUL1_PAIR_12   1, 7, 8, 9,  3196, 16069, 0 ; m1=t4a, m7=t7a
    psubd         m2, m7, m1
    paddd         m3, m7, m1
    MUL1_12        2, 2, 11, 8          ; t5
    MUL1_12        3, 3, 11, 8          ; t6
    paddd         m4, m0, m7
    psubd         m5, m0, m7
    mova   [%3+32*0], m4
    mova   [%3+32*7], m5
    paddd         m4, m0, m3
    psubd         m5, m0, m3
    mova   [%3+32*1], m4
    mova   [%3+32*6], m5
    paddd         m4, m0, m2
    psubd         m5, m0, m2
    mova   [%3+32*2], m4
    mova   [%3+32*5], m5
    paddd         m4, m0, m1
    psubd         m5, m0, m1
    mova   [%3+32*3], m4
    mova   [%3+32*4], m5
    ; Odd part: only in1, in3
    mova          m0, [%1 + 1*%2]
    mova          m1, [%1 + 3*%2]
    MUL1_PAIR_12   0, 7, 8, 9,  1606, 16305, 0 ; m0=t8a, m7=t15a
    MUL1_PAIR_12   1, 6, 8, 9, 15679,  4756, 1 ; m1=t12a, m6=t11a
    mova          m8, m0
    mova          m9, m7
    mova         m10, m6
    mova         m11, m1
    vpbroadcastd m12, [o(pw_6270_m15137)]
    vpbroadcastd m13, [o(pw_15137_6270)]
    ITX_MULSUB_2D_12  9,  8, 3, 4, _, 12, 13
    vpbroadcastd m13, [o(pw_m15137_m6270)]
    ITX_MULSUB_2D_12 11, 10, 3, 4, _, 12, 13
    psubd         m3, m0, m6            ; t11a
    paddd         m0, m6                ; t8a -> OUT m0
    psubd         m4, m7, m1            ; t12a
    paddd         m7, m1                ; t15a -> OUT m7
    psubd         m2, m9, m10           ; t10
    paddd         m1, m9, m10           ; t9 -> OUT m1
    psubd         m5, m8, m11           ; t13
    paddd         m6, m8, m11           ; t14 -> OUT m6
    psubd         m8, m5, m2
    paddd         m5, m2
    psubd         m9, m4, m3
    paddd         m4, m3
    vpbroadcastd m12, [o(pd_11585)]
    MUL1_12        2, 8, 12, 13
    MUL1_12        5, 5, 12, 13
    MUL1_12        3, 9, 12, 13
    MUL1_12        4, 4, 12, 13
%else
    mova          m0, [%1 + 0*%2]
    mova          m1, [%1 + 2*%2]
    mova          m2, [%1 + 4*%2]
    mova          m3, [%1 + 6*%2]
%if %4 == 0
    mova          m4, [%1 + 8*%2]
    mova          m5, [%1 + 10*%2]
    mova          m6, [%1 + 12*%2]
    mova          m7, [%1 + 14*%2]
    IDCT8_1D_12
%else
    IDCT8_1D_12_FAST
%endif
    mova   [%3+32*0], m0
    mova   [%3+32*1], m1
    mova   [%3+32*2], m2
    mova   [%3+32*3], m3
    mova   [%3+32*4], m4
    mova   [%3+32*5], m5
    mova   [%3+32*6], m6
    mova   [%3+32*7], m7
    mova          m0, [%1 + 1*%2]
    mova          m1, [%1 + 3*%2]
    mova          m2, [%1 + 5*%2]
    mova          m3, [%1 + 7*%2]
%if %4 == 0
    mova          m4, [%1 + 9*%2]
    mova          m5, [%1 + 11*%2]
    mova          m6, [%1 + 13*%2]
    mova          m7, [%1 + 15*%2]
    IDCT16_ODD_12_FULL
%else
    IDCT16_ODD_12_FAST
%endif
%endif
%endmacro

; Combine even ([%1+0..7*32]) and odd (m0..m7) and write 16x8 12-bit pixels to %2!
; Note: uses m14=zero during write, then restores m14=pd_8192 at end (safe for strip loop!)
%macro IDCT16_PASS2_WRITE_12 2 ; scratch_ptr, dst_ptr
    vpbroadcastd m12, [o(pd_32)]
    vpbroadcastd m13, [o(pw_4095_d)]
    pxor         m14, m14
    lea           r4, [strideq*3]
    ; Pair 0/1 & 14/15:
    mova          m8, [%1+32*0]
    mova          m9, [%1+32*1]
    paddd         m8, m12
    paddd         m9, m12
    psubd        m10, m8, m7            ; out15
    paddd         m7, m8, m7            ; out0
    psubd        m11, m9, m6            ; out14
    paddd         m6, m9, m6            ; out1
    lea           r6, [%2 + strideq*8]
    WRITE_2x8_12   7,  6, 6, 14, 13, 8, %2+strideq*0, %2+strideq*1
    lea           r6, [r6 + strideq*4]
    WRITE_2x8_12  11, 10, 6, 14, 13, 8, r6+strideq*2, r6+r4
    ; Pair 2/3 & 12/13:
    mova          m8, [%1+32*2]
    mova          m9, [%1+32*3]
    paddd         m8, m12
    paddd         m9, m12
    psubd        m10, m8, m5            ; out13
    paddd         m5, m8, m5            ; out2
    psubd        m11, m9, m4            ; out12
    paddd         m4, m9, m4            ; out3
    WRITE_2x8_12   5,  4, 6, 14, 13, 8, %2+strideq*2, %2+r4
    WRITE_2x8_12  11, 10, 6, 14, 13, 8, r6+strideq*0, r6+strideq*1
    ; Pair 4/5 & 10/11:
    lea           r6, [%2 + strideq*4]
    mova          m8, [%1+32*4]
    mova          m9, [%1+32*5]
    paddd         m8, m12
    paddd         m9, m12
    psubd        m10, m8, m3            ; out11
    paddd         m3, m8, m3            ; out4
    psubd        m11, m9, m2            ; out10
    paddd         m2, m9, m2            ; out5
    WRITE_2x8_12   3,  2, 6, 14, 13, 8, r6+strideq*0, r6+strideq*1
    lea           r6, [r6 + strideq*4]
    WRITE_2x8_12  11, 10, 6, 14, 13, 8, r6+strideq*2, r6+r4
    ; Pair 6/7 & 8/9:
    mova          m8, [%1+32*6]
    mova          m9, [%1+32*7]
    paddd         m8, m12
    paddd         m9, m12
    psubd        m10, m8, m1            ; out9
    paddd         m1, m8, m1            ; out6
    psubd        m11, m9, m0            ; out8
    paddd         m0, m9, m0            ; out7
    WRITE_2x8_12  11, 10, 6, 14, 13, 8, r6+strideq*0, r6+strideq*1
    lea           r6, [%2 + strideq*4]
    WRITE_2x8_12   1,  0, 6, 14, 13, 8, r6+strideq*2, r6+r4
    vpbroadcastd m14, [o(pd_8192)]
%endmacro

; 12-bit 1D IADST16 (src_ptr, row_stride, scratch_ptr [16*32B], is_fast)
%macro IADST16_1D_12 4 ; src_ptr, row_stride, scratch_ptr, is_fast
    ; --- Group A1: in0, 7, 8, 15 -> t0a, t1a, t8a, t9a ---
    mova          m0, [%1 + 0*%2]
    mova          m1, [%1 + 7*%2]
%if %4 == 0
    mova          m2, [%1 + 8*%2]
    mova          m3, [%1 + 15*%2]
    ITX_MULSUB_2D_12_SPLIT 3, 0,  8,  9, 10,   804_m16364, 16364_804   ; m3=t1_hi, m0=t0_hi, m8=t1_lo, m9=t0_lo
    ITX_MULSUB_2D_12_SPLIT 1, 2, 10, 11, 12, 12140_m11003, 11003_12140 ; m1=t9_hi, m2=t8_hi, m10=t9_lo, m11=t8_lo
%else
    mova          m3, m0
    MUL1_SPLIT_12 3, 0,  8,  9, 10, 16364,   804, 1 ; m3=t1_hi, m0=t0_hi, m8=t1_lo, m9=t0_lo
    MUL1_SPLIT_12 1, 2, 10, 11, 12, 12140, 11003, 0 ; m1=t9_hi, m2=t8_hi, m10=t9_lo, m11=t8_lo
%endif
    COMBINE_SPLIT_12 0, 2, 9, 11, 4, 12 ; m0=t0a, m4=t8a
    COMBINE_SPLIT_12 3, 1, 8, 10, 5, 12 ; m3=t1a, m5=t9a
    mova   [%3+32*0], m0                ; t0a
    mova   [%3+32*1], m3                ; t1a

    ; --- Group A2: in3, 4, 11, 12 -> t4a, t5a, t12a, t13a ---
    mova          m0, [%1 + 3*%2]
    mova          m1, [%1 + 4*%2]
%if %4 == 0
    mova          m2, [%1 + 11*%2]
    mova          m3, [%1 + 12*%2]
    ITX_MULSUB_2D_12_SPLIT 2, 1,  8,  9, 10,  7005_m14811, 14811_7005  ; m2=t5_hi,  m1=t4_hi
    ITX_MULSUB_2D_12_SPLIT 0, 3, 10, 11, 12, 15426_m5520,   5520_15426 ; m0=t13_hi, m3=t12_hi
%else
    mova          m2, m1
    MUL1_SPLIT_12 2, 1,  8,  9, 10, 14811,  7005, 1 ; m2=t5_hi, m1=t4_hi
    MUL1_SPLIT_12 0, 3, 10, 11, 12, 15426,  5520, 0 ; m0=t13_hi, m3=t12_hi
%endif
    COMBINE_SPLIT_12 1, 3, 9, 11, 6, 12 ; m1=t4a, m6=t12a
    COMBINE_SPLIT_12 2, 0, 8, 10, 7, 12 ; m2=t5a, m7=t13a
    ; Combine t0a/t4a, t1a/t5a
    mova          m0, [%3+32*0]
    mova          m3, [%3+32*1]
    psubd         m8, m0, m1            ; t4
    paddd         m0, m1                ; t0
    psubd         m9, m3, m2            ; t5
    paddd         m3, m2                ; t1
    mova   [%3+32*0], m0
    mova   [%3+32*1], m3
    mova   [%3+32*4], m8
    mova   [%3+32*5], m9
    ; Stage 2 on (t8a=m4, t9a=m5) and (t12a=m6, t13a=m7) with (3196, 16069)
    ITX_MULSUB_2D_12_SPLIT 4, 5,  8,  9, 10,  3196_m16069, 16069_3196 ; m4=t9_hi, m5=t8_hi
    ITX_MULSUB_2D_12_SPLIT 7, 6, 10, 11, 12, 16069_m3196,   3196_16069 ; m7=t12_hi, m6=t13_hi
    COMBINE_SPLIT_12 5, 7, 9, 10, 0, 12 ; m5=t8a, m0=t12a
    COMBINE_SPLIT_12 4, 6, 8, 11, 1, 12 ; m4=t9a, m1=t13a
    mova   [%3+32*8], m5
    mova   [%3+32*9], m4
    mova  [%3+32*12], m0
    mova  [%3+32*13], m1

    ; --- Group B1: in2, 5, 10, 13 -> t2a, t3a, t10a, t11a ---
    mova          m0, [%1 + 2*%2]
    mova          m1, [%1 + 5*%2]
%if %4 == 0
    mova          m2, [%1 + 10*%2]
    mova          m3, [%1 + 13*%2]
    ITX_MULSUB_2D_12_SPLIT 3, 0,  8,  9, 10,  3981_m15893, 15893_3981
    ITX_MULSUB_2D_12_SPLIT 1, 2, 10, 11, 12, 14053_m8423,   8423_14053
%else
    mova          m3, m0
    MUL1_SPLIT_12 3, 0,  8,  9, 10, 15893,  3981, 1
    MUL1_SPLIT_12 1, 2, 10, 11, 12, 14053,  8423, 0
%endif
    COMBINE_SPLIT_12 0, 2, 9, 11, 4, 12 ; m0=t2a, m4=t10a
    COMBINE_SPLIT_12 3, 1, 8, 10, 5, 12 ; m3=t3a, m5=t11a
    mova   [%3+32*2], m0
    mova   [%3+32*3], m3

    ; --- Group B2: in1, 6, 9, 14 -> t6a, t7a, t14a, t15a ---
    mova          m0, [%1 + 1*%2]
    mova          m1, [%1 + 6*%2]
%if %4 == 0
    mova          m2, [%1 + 9*%2]
    mova          m3, [%1 + 14*%2]
    ITX_MULSUB_2D_12_SPLIT 2, 1,  8,  9, 10,  9760_m13160, 13160_9760
    ITX_MULSUB_2D_12_SPLIT 0, 3, 10, 11, 12, 16207_m2404,   2404_16207
%else
    mova          m2, m1
    MUL1_SPLIT_12 2, 1,  8,  9, 10, 13160,  9760, 1
    MUL1_SPLIT_12 0, 3, 10, 11, 12, 16207,  2404, 0
%endif
    COMBINE_SPLIT_12 1, 3, 9, 11, 6, 12 ; m1=t6a, m6=t14a
    COMBINE_SPLIT_12 2, 0, 8, 10, 7, 12 ; m2=t7a, m7=t15a
    mova          m0, [%3+32*2]
    mova          m3, [%3+32*3]
    psubd         m8, m0, m1            ; t6
    paddd         m0, m1                ; t2
    psubd         m9, m3, m2            ; t7
    paddd         m3, m2                ; t3
    mova   [%3+32*2], m0
    mova   [%3+32*3], m3
    mova   [%3+32*6], m8
    mova   [%3+32*7], m9
    ; Stage 2 on (t10a=m4, t11a=m5) and (t14a=m6, t15a=m7) with (13623, 9102)
    ITX_MULSUB_2D_12_SPLIT 4, 5,  8,  9, 10, 13623_m9102,   9102_13623
    ITX_MULSUB_2D_12_SPLIT 7, 6, 10, 11, 12,  9102_m13623, 13623_9102
    COMBINE_SPLIT_12 5, 7, 9, 10, 0, 12 ; m5=t10a, m0=t14a
    COMBINE_SPLIT_12 4, 6, 8, 11, 1, 12 ; m4=t11a, m1=t15a

    ; --- Stage 3: (t12a,t13a)/(t14a,t15a) ---
    mova          m2, [%3+32*12]
    mova          m3, [%3+32*13]
    ITX_MULSUB_2D_12_SPLIT 2, 3,  8,  9, 10,  6270_m15137, 15137_6270 ; m2=t13_hi, m3=t12_hi
    ITX_MULSUB_2D_12_SPLIT 1, 0, 10, 11, 12, 15137_m6270,   6270_15137 ; m1=t14_hi, m0=t15_hi
    COMBINE_SPLIT_12 3, 1, 9, 10, 6, 12 ; m3=out2,  m6=t14a
    COMBINE_SPLIT_12 2, 0, 8, 11, 7, 12 ; m2=-out13, m7=t15a
    pxor         m11, m11
    psubd         m2, m11, m2           ; out13
    mova  [%3+32*13], m2
    paddd         m8, m6, m7
    psubd         m9, m6, m7
    vpbroadcastd m12, [o(pd_11585)]
    MUL1_12        8, 8, 12, 13
    MUL1_12        9, 9, 12, 13         ; out10
    psubd         m8, m11, m8           ; out5
    mova  [%3+32*10], m9
    ; t8a, t9a, m5=t10a, m4=t11a -> out1, out14, out6, out9
    mova          m6, [%3+32*8]
    mova          m7, [%3+32*9]
    psubd         m0, m6, m5            ; t10
    paddd         m6, m5                ; -out1
    psubd         m1, m7, m4            ; t11
    paddd         m7, m4                ; out14
    psubd         m6, m11, m6           ; out1
    mova  [%3+32*14], m7
    paddd         m4, m1, m0
    psubd         m5, m1, m0
    MUL1_12        4, 4, 12, 13         ; out6
    MUL1_12        5, 5, 12, 13         ; out9
    mova   [%3+32*9], m5
    mova   [%3+32*8], m6                ; temp out1
    mova  [%3+32*11], m3                ; temp out2
    mova  [%3+32*12], m8                ; temp out5
    mova  [%3+32*15], m4                ; temp out6

    ; Second: t4,t5,t6,t7 -> out3, out12, out4, out11
    mova          m0, [%3+32*4]
    mova          m1, [%3+32*5]
    mova          m2, [%3+32*6]
    mova          m3, [%3+32*7]
    ITX_MULSUB_2D_12_SPLIT 0, 1,  8,  9, 10,  6270_m15137, 15137_6270
    ITX_MULSUB_2D_12_SPLIT 3, 2, 10, 11, 12, 15137_m6270,   6270_15137
    COMBINE_SPLIT_12 1, 3, 9, 10, 4, 12 ; m1=-out3, m4=t6
    COMBINE_SPLIT_12 0, 2, 8, 11, 5, 12 ; m0=out12, m5=t7
    pxor         m11, m11
    psubd         m1, m11, m1           ; out3
    mova          m2, [%3+32*12]        ; reload out5
    mova  [%3+32*12], m0                ; STORE out12
    mova   [%3+32*5], m2                ; STORE out5
    paddd         m6, m5, m4
    psubd         m7, m5, m4
    vpbroadcastd m12, [o(pd_11585)]
    MUL1_12        6, 6, 12, 13         ; out4
    MUL1_12        7, 7, 12, 13         ; out11
    mova          m3, [%3+32*11]        ; reload out2
    mova  [%3+32*11], m7                ; STORE out11
    mova   [%3+32*4], m6                ; STORE out4
    mova          m6, [%3+32*15]        ; reload out6
    mova   [%3+32*6], m6                ; STORE out6

    ; Third: t0,t1,t2,t3 -> out0, out15, out7, out8
    mova          m0, [%3+32*0]
    mova          m2, [%3+32*2]
    mova          m4, [%3+32*1]
    mova          m5, [%3+32*3]
    mova          m6, [%3+32*8]         ; reload out1
    mova   [%3+32*1], m6                ; STORE out1
    mova   [%3+32*2], m3                ; STORE out2
    mova   [%3+32*3], m1                ; STORE out3
    psubd         m6, m0, m2            ; t2a
    paddd         m0, m2                ; out0
    psubd         m7, m4, m5            ; t3a
    paddd         m4, m5                ; -out15
    psubd         m4, m11, m4           ; out15
    mova   [%3+32*0], m0
    mova  [%3+32*15], m4
    paddd         m8, m6, m7
    psubd         m9, m6, m7
    MUL1_12        8, 8, 12, 13
    MUL1_12        9, 9, 12, 13         ; out8
    psubd         m8, m11, m8           ; out7
    mova   [%3+32*7], m8
    mova   [%3+32*8], m9
%endmacro

%macro WRITE_16x8_FROM_SCRATCH_12 2 ; scratch_ptr, dst_ptr
    vpbroadcastd m12, [o(pd_32)]
    vpbroadcastd m13, [o(pw_4095_d)]
    pxor         m14, m14
    lea           r4, [strideq*3]
    mov           r6, %2
%assign %%k 0
%rep 4
    mova          m0, [%1+32*(%%k+0)]
    mova          m1, [%1+32*(%%k+1)]
    mova          m2, [%1+32*(%%k+2)]
    mova          m3, [%1+32*(%%k+3)]
    paddd         m0, m12
    paddd         m1, m12
    paddd         m2, m12
    paddd         m3, m12
    WRITE_2x8_12   0, 1, 6, 14, 13, 8, r6+strideq*0, r6+strideq*1
    WRITE_2x8_12   2, 3, 6, 14, 13, 8, r6+strideq*2, r6+r4
%if %%k < 12
    lea           r6, [r6+strideq*4]
%endif
%assign %%k %%k+4
%endrep
    vpbroadcastd m14, [o(pd_8192)]
%endmacro

%macro INV_TXFM_16X16_12_FN 5 ; n1, is_adst1, n2, is_adst2, eob_fast_max
INIT_YMM avx2
%if %2 == 0 && %4 == 0
cglobal vp9_idct_idct_16x16_add_12, 4, 4, 6, dst, stride, coef, eob
    cmp         eobd, 1
    jg m(vp9_idct_idct_16x16_full_12)
    movsxd        r3, dword [coefq]
    mov   dword [coefq], 0
    imul          r3, 11585
    add           r3, 8192
    sar           r3, 14
    imul          r3, 11585
    add           r3, 532480
    sar           r3, 20
    movd         xm2, r3d
    packssdw     xm2, xm2
    pmaxsw       xm2, [pw_m4095_x]
    pminsw       xm2, [pw_4095_x]
    vpbroadcastw  m2, xm2
    vpbroadcastd  m3, [pw_clip12]
    paddsw        m2, m3
    lea        coefq, [strideq*3]
    mov          r3d, 4
.dc_loop:
    movu          m0, [dstq+strideq*0]
    movu          m1, [dstq+strideq*1]
    movu          m4, [dstq+strideq*2]
    movu          m5, [dstq+coefq    ]
    paddsw        m0, m2
    paddsw        m1, m2
    paddsw        m4, m2
    paddsw        m5, m2
    psubusw       m0, m3
    psubusw       m1, m3
    psubusw       m4, m3
    psubusw       m5, m3
    movu [dstq+strideq*0], m0
    movu [dstq+strideq*1], m1
    movu [dstq+strideq*2], m4
    movu [dstq+coefq    ], m5
    lea         dstq, [dstq+strideq*4]
    dec          r3d
    jg .dc_loop
    RET

cglobal vp9_idct_idct_16x16_full_12, 4, 8, 16, 48*32, dst, stride, coef, eob
%else
cglobal vp9_%1_%3_16x16_add_12, 4, 8, 16, 48*32, dst, stride, coef, eob
%endif
    lea           r5, [o_base]
    vpbroadcastd m14, [o(pd_8192)]
    vpbroadcastd m15, [o(pd_3fff)]
    cmp         eobd, %5
    jle .fast

    mov           r3, rsp
    mov          r7d, 2
.p1_full_loop:
%if %2 == 0
    IDCT16_1D_12_PARTS coefq, 64, rsp+32*32, 0
    IDCT16_PASS1_STORE rsp+32*32, r3
%else
    IADST16_1D_12 coefq, 64, rsp+32*32, 0
    TRANSPOSE_16x8_FROM_SCRATCH rsp+32*32, r3
%endif
    add        coefq, 32
    add           r3, 8*64
    dec          r7d
    jg .p1_full_loop
    sub        coefq, 64
    ZERO_16x16_BLOCK 0
    mov           r3, rsp
    mov          r7d, 2
.p2_full_loop:
%if %4 == 0
    IDCT16_1D_12_PARTS r3, 64, rsp+32*32, 0
    IDCT16_PASS2_WRITE_12 rsp+32*32, dstq
%else
    IADST16_1D_12 r3, 64, rsp+32*32, 0
    WRITE_16x8_FROM_SCRATCH_12 rsp+32*32, dstq
%endif
    add           r3, 32
    add         dstq, 16
    dec          r7d
    jg .p2_full_loop
    RET

.fast:
%if %2 == 0
    IDCT16_1D_12_PARTS coefq, 64, rsp+32*32, 1
    IDCT16_PASS1_STORE rsp+32*32, rsp+0
%else
    IADST16_1D_12 coefq, 64, rsp+32*32, 1
    TRANSPOSE_16x8_FROM_SCRATCH rsp+32*32, rsp+0
%endif
    ZERO_16x16_BLOCK 1
    mov           r3, rsp
    mov          r7d, 2
.p2_fast_loop:
%if %4 == 0
    IDCT16_1D_12_PARTS r3, 64, rsp+32*32, 1
    IDCT16_PASS2_WRITE_12 rsp+32*32, dstq
%else
    IADST16_1D_12 r3, 64, rsp+32*32, 1
    WRITE_16x8_FROM_SCRATCH_12 rsp+32*32, dstq
%endif
    add           r3, 32
    add         dstq, 16
    dec          r7d
    jg .p2_fast_loop
    RET
%endmacro

INV_TXFM_16X16_12_FN idct,  0, idct,  0, 38
INV_TXFM_16X16_12_FN idct,  0, iadst, 1, 22
INV_TXFM_16X16_12_FN iadst, 1, idct,  0, 17
INV_TXFM_16X16_12_FN iadst, 1, iadst, 1, 38

;==============================================================================
; 12-bit 32x32 IDCT (INIT_YMM avx2 — compact strip loops + DC/sub2/sub8/sub16/nbr!)
;==============================================================================

%macro IDCT32_ODD_12 5 ; src_ptr, row_stride, odd_out, halfA_scr, mode
    ; === HALF A ===
%if %5 == 0
    mova          m0, [%1 +  1*%2]
    mova          m1, [%1 + 15*%2]
    mova          m2, [%1 + 17*%2]
    mova          m3, [%1 + 31*%2]
    ITX_MULSUB_2D_12  0, 3, 8, 9, 10,   804_m16364, 16364_804
    ITX_MULSUB_2D_12  2, 1, 8, 9, 10, 12140_m11003, 11003_12140
    mova          m4, [%1 +  7*%2]
    mova          m5, [%1 +  9*%2]
    mova          m6, [%1 + 23*%2]
    mova          m7, [%1 + 25*%2]
    ITX_MULSUB_2D_12  5, 6, 8, 9, 10,  7005_m14811, 14811_7005
    ITX_MULSUB_2D_12  7, 4, 8, 9, 10, 15426_m5520,   5520_15426
%elif %5 == 1
    mova          m0, [%1 +  1*%2]
    mova          m1, [%1 + 15*%2]
    MUL1_PAIR_12  0, 3, 8, 9,   804, 16364, 0 ; m0=t16a, m3=t31a
    MUL1_PAIR_12  1, 2, 8, 9, 12140, 11003, 1 ; m1=t30a, m2=t17a
    mova          m4, [%1 +  7*%2]
    mova          m5, [%1 +  9*%2]
    MUL1_PAIR_12  5, 6, 8, 9,  7005, 14811, 0 ; m5=t18a, m6=t29a
    MUL1_PAIR_12  4, 7, 8, 9, 15426,  5520, 1 ; m4=t28a, m7=t19a
%else ; sub8
    mova          m0, [%1 +  1*%2]
    mova          m4, [%1 +  7*%2]
    MUL1_PAIR_12  0, 3, 8, 9,   804, 16364, 0
    MUL1_PAIR_12  4, 7, 8, 9, 15426,  5520, 1
    pxor          m1, m1
    pxor          m2, m2
    pxor          m5, m5
    pxor          m6, m6
%endif
    psubd         m8, m0, m2
    paddd         m0, m2
    psubd         m9, m3, m1
    paddd         m3, m1
    psubd        m10, m7, m5
    paddd         m7, m5
    psubd        m11, m4, m6
    paddd         m4, m6
    vpbroadcastd m12, [o(pw_3196_m16069)]
    vpbroadcastd m13, [o(pw_16069_3196)]
    ITX_MULSUB_2D_12  9,  8, 1, 2, _, 12, 13
    vpbroadcastd m13, [o(pw_m16069_m3196)]
    ITX_MULSUB_2D_12 11, 10, 1, 2, _, 12, 13
    psubd         m1, m0, m7
    paddd         m0, m7
    psubd         m2, m9, m10
    paddd         m9, m10
    psubd         m5, m3, m4
    paddd         m3, m4
    psubd         m6, m8, m11
    paddd         m8, m11
    vpbroadcastd m12, [o(pw_6270_m15137)]
    vpbroadcastd m13, [o(pw_15137_6270)]
    ITX_MULSUB_2D_12  6, 2, 4, 7, _, 12, 13
    ITX_MULSUB_2D_12  5, 1, 4, 7, _, 12, 13
    mova   [%4+32*0], m0
    mova   [%4+32*1], m9
    mova   [%4+32*2], m6
    mova   [%4+32*3], m5
    mova   [%4+32*4], m1
    mova   [%4+32*5], m2
    mova   [%4+32*6], m8
    mova   [%4+32*7], m3

    ; === HALF B ===
%if %5 == 0
    mova          m0, [%1 +  5*%2]
    mova          m1, [%1 + 11*%2]
    mova          m2, [%1 + 21*%2]
    mova          m3, [%1 + 27*%2]
    ITX_MULSUB_2D_12  0, 3, 8, 9, 10,  3981_m15893, 15893_3981
    ITX_MULSUB_2D_12  2, 1, 8, 9, 10, 14053_m8423,   8423_14053
    mova          m4, [%1 +  3*%2]
    mova          m5, [%1 + 13*%2]
    mova          m6, [%1 + 19*%2]
    mova          m7, [%1 + 29*%2]
    ITX_MULSUB_2D_12  5, 6, 8, 9, 10,  9760_m13160, 13160_9760
    ITX_MULSUB_2D_12  7, 4, 8, 9, 10, 16207_m2404,   2404_16207
%elif %5 == 1
    mova          m0, [%1 +  5*%2]
    mova          m1, [%1 + 11*%2]
    MUL1_PAIR_12  0, 3, 8, 9,  3981, 15893, 0
    MUL1_PAIR_12  1, 2, 8, 9, 14053,  8423, 1
    mova          m4, [%1 +  3*%2]
    mova          m5, [%1 + 13*%2]
    MUL1_PAIR_12  5, 6, 8, 9,  9760, 13160, 0
    MUL1_PAIR_12  4, 7, 8, 9, 16207,  2404, 1
%else ; sub8
    mova          m0, [%1 +  5*%2]
    mova          m4, [%1 +  3*%2]
    MUL1_PAIR_12  0, 3, 8, 9,  3981, 15893, 0
    MUL1_PAIR_12  4, 7, 8, 9, 16207,  2404, 1
    pxor          m1, m1
    pxor          m2, m2
    pxor          m5, m5
    pxor          m6, m6
%endif
    psubd         m8, m0, m2
    paddd         m0, m2
    psubd         m9, m3, m1
    paddd         m3, m1
    psubd        m10, m7, m5
    paddd         m7, m5
    psubd        m11, m4, m6
    paddd         m4, m6
    vpbroadcastd m12, [o(pw_13623_m9102)]
    vpbroadcastd m13, [o(pw_9102_13623)]
    ITX_MULSUB_2D_12  9,  8, 1, 2, _, 12, 13
    vpbroadcastd m13, [o(pw_m9102_m13623)]
    ITX_MULSUB_2D_12 11, 10, 1, 2, _, 12, 13
    psubd         m1, m7, m0
    paddd         m0, m7
    psubd         m2, m10, m9
    paddd         m9, m10
    psubd         m5, m4, m3
    paddd         m3, m4
    psubd         m6, m11, m8
    paddd         m8, m11
    vpbroadcastd m12, [o(pw_6270_m15137)]
    vpbroadcastd m13, [o(pw_m15137_m6270)]
    ITX_MULSUB_2D_12  5, 1, 4, 7, _, 12, 13
    ITX_MULSUB_2D_12  6, 2, 4, 7, _, 12, 13

    ; === STAGE 6 & 7 ===
    vpbroadcastd m12, [o(pd_11585)]
    ; Pair (t16a, t23a) & (t31a, t24a)
    mova         m10, [%4+32*0]
    paddd        m11, m10, m0
    psubd         m0, m10, m0
    mova   [%3+32*0], m11
    mova         m10, [%4+32*7]
    paddd        m11, m10, m3
    psubd         m3, m10, m3
    mova  [%3+32*15], m11
    psubd        m10, m3, m0
    paddd        m11, m3, m0
    MUL1_12       10, 10, 12, 13
    MUL1_12       11, 11, 12, 13
    mova   [%3+32*7], m10
    mova   [%3+32*8], m11
    ; Pair (t17, t22) & (t30, t25)
    mova         m10, [%4+32*1]
    paddd        m11, m10, m9
    psubd         m9, m10, m9
    mova   [%3+32*1], m11
    mova         m10, [%4+32*6]
    paddd        m11, m10, m8
    psubd         m8, m10, m8
    mova  [%3+32*14], m11
    psubd        m10, m8, m9
    paddd        m11, m8, m9
    MUL1_12       10, 10, 12, 13
    MUL1_12       11, 11, 12, 13
    mova   [%3+32*6], m10
    mova   [%3+32*9], m11
    ; Pair (t18a, t21a) & (t29a, t26a)
    mova         m10, [%4+32*2]
    paddd        m11, m10, m2
    psubd         m2, m10, m2
    mova   [%3+32*2], m11
    mova         m10, [%4+32*5]
    paddd        m11, m10, m6
    psubd         m6, m10, m6
    mova  [%3+32*13], m11
    psubd        m10, m6, m2
    paddd        m11, m6, m2
    MUL1_12       10, 10, 12, 13
    MUL1_12       11, 11, 12, 13
    mova   [%3+32*5], m10
    mova  [%3+32*10], m11
    ; Pair (t19, t20) & (t28, t27)
    mova         m10, [%4+32*3]
    paddd        m11, m10, m1
    psubd         m1, m10, m1
    mova   [%3+32*3], m11
    mova         m10, [%4+32*4]
    paddd        m11, m10, m5
    psubd         m5, m10, m5
    mova  [%3+32*12], m11
    psubd        m10, m5, m1
    paddd        m11, m5, m1
    MUL1_12       10, 10, 12, 13
    MUL1_12       11, 11, 12, 13
    mova   [%3+32*4], m10
    mova  [%3+32*11], m11
%endmacro

%macro IDCT32_PASS1_STRIP_12 3 ; src_ptr, tmp_strip_ptr, mode
    IDCT32_ODD_12 %1, 128, rsp+128*32, rsp+144*32, %3
    IDCT16_1D_12_PARTS %1, 256, rsp+144*32, %3
    mova [rsp+152*32], m0
    mova [rsp+153*32], m1
    mova [rsp+154*32], m2
    mova [rsp+155*32], m3
    mova          m8, [rsp+144*32]
    paddd         m0, m8, m7
    psubd         m8, m8, m7
    mova [rsp+144*32], m8
    mova          m8, [rsp+145*32]
    paddd         m1, m8, m6
    psubd         m8, m8, m6
    mova [rsp+145*32], m8
    mova          m8, [rsp+146*32]
    paddd         m2, m8, m5
    psubd         m8, m8, m5
    mova [rsp+146*32], m8
    mova          m8, [rsp+147*32]
    paddd         m3, m8, m4
    psubd         m8, m8, m4
    mova [rsp+147*32], m8
    mova          m9, [rsp+155*32]
    mova          m8, [rsp+148*32]
    paddd         m4, m8, m9
    psubd         m8, m8, m9
    mova [rsp+148*32], m8
    mova          m9, [rsp+154*32]
    mova          m8, [rsp+149*32]
    paddd         m5, m8, m9
    psubd         m8, m8, m9
    mova [rsp+149*32], m8
    mova          m9, [rsp+153*32]
    mova          m8, [rsp+150*32]
    paddd         m6, m8, m9
    psubd         m8, m8, m9
    mova [rsp+150*32], m8
    mova          m9, [rsp+152*32]
    mova          m8, [rsp+151*32]
    paddd         m7, m8, m9
    psubd         m8, m8, m9
    mova [rsp+151*32], m8
%assign %%k 0
%rep 8
    mova          m8, [rsp+(143-%%k)*32]
    psubd         m9, m%+%%k, m8
    paddd    m%+%%k, m%+%%k, m8
    mova [rsp+(159-%%k)*32], m9
%assign %%k %%k+1
%endrep
    TRANSPOSE8x8D_NS 0, 1, 2, 3, 4, 5, 6, 7, 8
%assign %%k 0
%rep 8
    mova [%2 + %%k*128 + 0], m%+%%k
%assign %%k %%k+1
%endrep
%assign %%k 0
%rep 8
    mova m%+%%k, [rsp+(152+%%k)*32]
%assign %%k %%k+1
%endrep
    TRANSPOSE8x8D_NS 0, 1, 2, 3, 4, 5, 6, 7, 8
%assign %%k 0
%rep 8
    mova [%2 + %%k*128 + 96], m%+%%k
%assign %%k %%k+1
%endrep
%assign %%k 0
%rep 8
    mova      m%+%%k, [rsp+(151-%%k)*32]
    mova          m8, [rsp+(135-%%k)*32]
    psubd         m9, m%+%%k, m8
    paddd    m%+%%k, m%+%%k, m8
    mova [rsp+(159-%%k)*32], m9
%assign %%k %%k+1
%endrep
    TRANSPOSE8x8D_NS 0, 1, 2, 3, 4, 5, 6, 7, 8
%assign %%k 0
%rep 8
    mova [%2 + %%k*128 + 32], m%+%%k
%assign %%k %%k+1
%endrep
%assign %%k 0
%rep 8
    mova m%+%%k, [rsp+(152+%%k)*32]
%assign %%k %%k+1
%endrep
    TRANSPOSE8x8D_NS 0, 1, 2, 3, 4, 5, 6, 7, 8
%assign %%k 0
%rep 8
    mova [%2 + %%k*128 + 64], m%+%%k
%assign %%k %%k+1
%endrep
%endmacro

%macro IDCT32_PASS2_STRIP_12 3 ; tmp_col_ptr, dst_ptr, mode
    IDCT32_ODD_12 %1, 128, rsp+128*32, rsp+144*32, %3
    IDCT16_1D_12_PARTS %1, 256, rsp+144*32, %3
    mova [rsp+152*32], m0
    mova [rsp+153*32], m1
    mova [rsp+154*32], m2
    mova [rsp+155*32], m3
    vpbroadcastd m12, [o(pd_32)]
    vpbroadcastd m13, [o(pw_4095_d)]
    pxor         m14, m14
    lea           r4, [strideq*3]
    ; Pair 0,1 & 30,31:
    mova          m8, [rsp+144*32]
    mova          m9, [rsp+145*32]
    paddd         m8, m12
    paddd         m9, m12
    psubd        m10, m8, m7
    paddd         m7, m8, m7
    psubd        m11, m9, m6
    paddd         m6, m9, m6
    mova [rsp+144*32], m10
    mova [rsp+145*32], m11
    mova          m8, [rsp+143*32]
    mova          m9, [rsp+142*32]
    psubd        m10, m7, m8
    paddd         m7, m7, m8
    psubd        m11, m6, m9
    paddd         m6, m6, m9
    WRITE_2x8_12   7,  6, 6, 14, 13, 8, %2+strideq*0, %2+strideq*1
    imul          r6, strideq, 28
    add           r6, %2
    WRITE_2x8_12  11, 10, 6, 14, 13, 8, r6+strideq*2, r6+r4
    ; Pair 2,3 & 28,29:
    mova          m8, [rsp+146*32]
    mova          m9, [rsp+147*32]
    paddd         m8, m12
    paddd         m9, m12
    psubd        m10, m8, m5
    paddd         m5, m8, m5
    psubd        m11, m9, m4
    paddd         m4, m9, m4
    mova [rsp+146*32], m10
    mova [rsp+147*32], m11
    mova          m8, [rsp+141*32]
    mova          m9, [rsp+140*32]
    psubd        m10, m5, m8
    paddd         m5, m5, m8
    psubd        m11, m4, m9
    paddd         m4, m4, m9
    WRITE_2x8_12   5,  4, 6, 14, 13, 8, %2+strideq*2, %2+r4
    WRITE_2x8_12  11, 10, 6, 14, 13, 8, r6+strideq*0, r6+strideq*1
    ; Pair 4,5 & 26,27:
    mova          m3, [rsp+155*32]
    mova          m2, [rsp+154*32]
    mova          m8, [rsp+148*32]
    mova          m9, [rsp+149*32]
    paddd         m8, m12
    paddd         m9, m12
    psubd        m10, m8, m3
    paddd         m3, m8, m3
    psubd        m11, m9, m2
    paddd         m2, m9, m2
    mova [rsp+148*32], m10
    mova [rsp+149*32], m11
    mova          m8, [rsp+139*32]
    mova          m9, [rsp+138*32]
    psubd        m10, m3, m8
    paddd         m3, m3, m8
    psubd        m11, m2, m9
    paddd         m2, m2, m9
    sub           r6, strideq
    sub           r6, r4
    WRITE_2x8_12  11, 10, 6, 14, 13, 8, r6+strideq*2, r6+r4
    lea           r6, [%2+strideq*4]
    WRITE_2x8_12   3,  2, 6, 14, 13, 8, r6+strideq*0, r6+strideq*1
    ; Pair 6,7 & 24,25:
    mova          m1, [rsp+153*32]
    mova          m0, [rsp+152*32]
    mova          m8, [rsp+150*32]
    mova          m9, [rsp+151*32]
    paddd         m8, m12
    paddd         m9, m12
    psubd        m10, m8, m1
    paddd         m1, m8, m1
    psubd        m11, m9, m0
    paddd         m0, m9, m0
    mova [rsp+150*32], m10
    mova [rsp+151*32], m11
    mova          m8, [rsp+137*32]
    mova          m9, [rsp+136*32]
    psubd        m10, m1, m8
    paddd         m1, m1, m8
    psubd        m11, m0, m9
    paddd         m0, m0, m9
    WRITE_2x8_12   1,  0, 6, 14, 13, 8, r6+strideq*2, r6+r4
    imul          r6, strideq, 24
    add           r6, %2
    WRITE_2x8_12  11, 10, 6, 14, 13, 8, r6+strideq*0, r6+strideq*1
    ; Pair 8,9 & 22,23:
    mova          m0, [rsp+151*32]
    mova          m1, [rsp+150*32]
    mova          m8, [rsp+135*32]
    mova          m9, [rsp+134*32]
    psubd        m10, m0, m8
    paddd         m0, m0, m8
    psubd        m11, m1, m9
    paddd         m1, m1, m9
    lea           r6, [%2+strideq*8]
    WRITE_2x8_12   0,  1, 6, 14, 13, 8, r6+strideq*0, r6+strideq*1
    imul          r6, strideq, 20
    add           r6, %2
    WRITE_2x8_12  11, 10, 6, 14, 13, 8, r6+strideq*2, r6+r4
    ; Pair 10,11 & 20,21:
    mova          m0, [rsp+149*32]
    mova          m1, [rsp+148*32]
    mova          m8, [rsp+133*32]
    mova          m9, [rsp+132*32]
    psubd        m10, m0, m8
    paddd         m0, m0, m8
    psubd        m11, m1, m9
    paddd         m1, m1, m9
    WRITE_2x8_12  11, 10, 6, 14, 13, 8, r6+strideq*0, r6+strideq*1
    lea           r6, [%2+strideq*8]
    WRITE_2x8_12   0,  1, 6, 14, 13, 8, r6+strideq*2, r6+r4
    ; Pair 12,13 & 18,19:
    mova          m0, [rsp+147*32]
    mova          m1, [rsp+146*32]
    mova          m8, [rsp+131*32]
    mova          m9, [rsp+130*32]
    psubd        m10, m0, m8
    paddd         m0, m0, m8
    psubd        m11, m1, m9
    paddd         m1, m1, m9
    lea           r6, [r6+strideq*4]
    WRITE_2x8_12   0,  1, 6, 14, 13, 8, r6+strideq*0, r6+strideq*1
    lea           r6, [r6+strideq*4]
    WRITE_2x8_12  11, 10, 6, 14, 13, 8, r6+strideq*2, r6+r4
    ; Pair 14,15 & 16,17:
    mova          m0, [rsp+145*32]
    mova          m1, [rsp+144*32]
    mova          m8, [rsp+129*32]
    mova          m9, [rsp+128*32]
    psubd        m10, m0, m8
    paddd         m0, m0, m8
    psubd        m11, m1, m9
    paddd         m1, m1, m9
    WRITE_2x8_12  11, 10, 6, 14, 13, 8, r6+strideq*0, r6+strideq*1
    lea           r6, [%2+r4*4]
    WRITE_2x8_12   0,  1, 6, 14, 13, 8, r6+strideq*2, r6+r4
    vpbroadcastd m14, [o(pd_8192)]
%endmacro

INIT_YMM avx2
cglobal vp9_idct_idct_32x32_add_12, 4, 4, 6, dst, stride, coef, eob
    cmp         eobd, 1
    jg m(vp9_idct_idct_32x32_full_12)
    ; --- DC-ONLY (64-bit exact, zero GP pushes, zero XMM saves, zero stack!) ---
    movsxd        r3, dword [coefq]
    mov   dword [coefq], 0
    imul          r3, 11585
    add           r3, 8192
    sar           r3, 14
    imul          r3, 11585
    add           r3, 532480
    sar           r3, 20
    movd         xm2, r3d
    packssdw     xm2, xm2
    pmaxsw       xm2, [pw_m4095_x]
    pminsw       xm2, [pw_4095_x]
    vpbroadcastw  m2, xm2
    vpbroadcastd  m3, [pw_clip12]
    paddsw        m2, m3
    mov          r3d, 16
.dc_loop:
    movu          m0, [dstq+0]
    movu          m1, [dstq+32]
    movu          m4, [dstq+strideq+0]
    movu          m5, [dstq+strideq+32]
    paddsw        m0, m2
    paddsw        m1, m2
    paddsw        m4, m2
    paddsw        m5, m2
    psubusw       m0, m3
    psubusw       m1, m3
    psubusw       m4, m3
    psubusw       m5, m3
    movu   [dstq+0], m0
    movu   [dstq+32], m1
    movu   [dstq+strideq+0], m4
    movu   [dstq+strideq+32], m5
    lea         dstq, [dstq+strideq*2]
    dec          r3d
    jg .dc_loop
    RET

cglobal vp9_idct_idct_32x32_full_12, 4, 8, 16, 160*32, dst, stride, coef, eob
    lea           r5, [o_base]
    cmp         eobd, 3
    jle .sub2
    vpbroadcastd m14, [o(pd_8192)]
    vpbroadcastd m15, [o(pd_3fff)]
    mov          r6d, eobd
    mov           r3, rsp
    cmp          r6d, 34
    jle .sub8
    cmp          r6d, 135
    jle .p1_f16_enter

    mov          r7d, 4
    cmp          r6d, 579
    jg .p1_full_loop
    mov          r7d, 2
.p1_full_loop:
    IDCT32_PASS1_STRIP_12 coefq, r3, 0
    add        coefq, 32
    add           r3, 8*128
    dec          r7d
    jg .p1_full_loop
    cmp          r6d, 579
    jle .p1_f16_enter
    sub        coefq, 128
    pxor          m0, m0
    mov          r4d, 128*31
.zloop_full:
    mova [coefq+r4+0],  m0
    mova [coefq+r4+32], m0
    mova [coefq+r4+64], m0
    mova [coefq+r4+96], m0
    sub          r4d, 128
    jge .zloop_full
.pass2_full:
    mov           r3, rsp
    mov          r7d, 4
.p2_full_loop:
    IDCT32_PASS2_STRIP_12 r3, dstq, 0
    add           r3, 32
    add         dstq, 16
    dec          r7d
    jg .p2_full_loop
    RET

.p1_f16_enter:
    mov          r7d, 2
.p1_f16_loop:
    IDCT32_PASS1_STRIP_12 coefq, r3, 1
    add        coefq, 32
    add           r3, 8*128
    dec          r7d
    jg .p1_f16_loop
    cmp          r6d, 135
    jle .sub16_tail
    sub        coefq, 128
    pxor          m0, m0
    mov          r4d, 128*15
.zloop_nbr1:
    mova [coefq+r4+0],  m0
    mova [coefq+r4+32], m0
    mova [coefq+r4+64], m0
    mova [coefq+r4+96], m0
    sub          r4d, 128
    jge .zloop_nbr1
    mov          r4d, 128*31
.zloop_nbr2:
    mova [coefq+r4+0],  m0
    mova [coefq+r4+32], m0
    sub          r4d, 128
    cmp          r4d, 128*16
    jge .zloop_nbr2
    jmp .pass2_full

.sub16_tail:
    sub        coefq, 64
    pxor          m0, m0
    mov          r4d, 128*15
.zloop_s16:
    mova [coefq+r4+0],  m0
    mova [coefq+r4+32], m0
    sub          r4d, 128
    jge .zloop_s16
    mov           r3, rsp
    mov          r7d, 4
.p2_f16_loop:
    IDCT32_PASS2_STRIP_12 r3, dstq, 1
    add           r3, 32
    add         dstq, 16
    dec          r7d
    jg .p2_f16_loop
    RET

.sub8:
    IDCT32_PASS1_STRIP_12 coefq, rsp+0*128, 2
    pxor          m0, m0
    REPX {mova [coefq + 128*x], m0}, 0, 1, 2, 3, 4, 5, 6, 7
    mov           r3, rsp
    mov          r7d, 4
.p2_sub8_loop:
    IDCT32_PASS2_STRIP_12 r3, dstq, 2
    add           r3, 32
    add         dstq, 16
    dec          r7d
    jg .p2_sub8_loop
    RET

.sub2:
    ; Exact 64-bit-safe Rank-1 + Rank-1 fast path (eob <= 3: only c[0], c[1], c[32]!)
    movsxd        r4, dword [coefq+0]
    movsxd        r6, dword [coefq+4]
    vpbroadcastd xm0, [coefq+128]       ; lane 0: c[32]
    mov   dword [coefq+0], 0
    mov   dword [coefq+4], 0
    mov   dword [coefq+128], 0
    imul          r4, 11585
    imul          r6, 11585
    add           r4, 8192
    add           r6, 8192
    sar           r4, 14                ; e0
    sar           r6, 14                ; e1
    movd         xm1, r6d
    vpbroadcastd xm1, xm1
    vinserti128   m0, m0, xm1, 1        ; m0 = [c[32] x4 | e1 x4]
    vpbroadcastd m14, [o(pd_8192)]
    vpbroadcastd m15, [o(pd_3fff)]
    ; Stage 1: exact lo/hi multiply by pd_sub2_s1 = [16364, 804, ...] -> [b, a, b, a]
    mova          m2, [pd_sub2_s1]
    MUL1_12        0, 0, 2, 1           ; m0 = [b, a, b, a]
    ; Stage 3: b=m0 (lanes 0,2), a=m1 (lanes 0,2) -> d=(b*16069+a*3196+8192)>>14, c=(b*3196-a*16069+8192)>>14
    ; Using ITX_MULSUB_2D_12 on (m2=b, m1=a) with (3196, 16069): m2=c, m1=d!
    pshufd        m2, m0, q2200         ; [b, b, b, b]
    pshufd        m1, m0, q3311         ; [a, a, a, a]
    ITX_MULSUB_2D_12 2, 1, 3, 4, 5, 3196_m16069, 16069_3196 ; m2=c, m1=d
    punpckldq     m2, m1, m2            ; [d, c, d, c]
    punpcklqdq    m3, m0, m2            ; [b, a, d, c] in both lanes!
    ; Stage 5: evens=[b, d], odds=[a, c] -> (b,a) & (d,c) with (6270, 15137) -> [g, e] & [h, f]
    pshufd        m4, m3, q2020         ; [b, d, b, d]
    pshufd        m5, m3, q3131         ; [a, c, a, c]
    ITX_MULSUB_2D_12 4, 5, 6, 7, 8, 6270_m15137, 15137_6270 ; m4=[g, e], m5=[h, f]
    punpckldq     m4, m5, m4            ; [h, g, f, e]
    ; Stage 7: gather evens=[b, d, h, f], odds=[a, c, g, e]
    shufps        m5, m3, m4, q2020     ; [b, d, h, f]
    shufps        m6, m3, m4, q3131     ; [a, c, g, e]
    paddd         m7, m5, m6            ; [b+a, d+c, h+g, f+e]
    psubd         m8, m5, m6            ; [b-a, d-c, h-g, f-e]
    vpbroadcastd m11, [o(pd_11585)]
    MUL1_12        7, 7, 11, 12         ; [t24a, t25, t27, t26a]
    MUL1_12        8, 8, 11, 12         ; [t23a, t22, t20, t21a]
    pshufd        m5, m5, q2310         ; [b, d, f, h]
    pshufd        m7, m7, q0132         ; [t27, t26a, t25, t24a]
    pshufd        m8, m8, q2310         ; [t23a, t22, t21a, t20]
    pshufd        m6, m6, q0132         ; [g, e, c, a]
    vinserti128   m0, m5, xm7, 1        ; odd_x[0..7]
    vinserti128   m1, m8, xm6, 1        ; odd_x[8..15]
    vperm2i128    m2, m5, m7, 0x31      ; odd_y[0..7]
    vperm2i128    m3, m8, m6, 0x31      ; odd_y[8..15]
    mova          m9, [pd_rev8]
    pxor         m10, m10
    vpermd        m4, m9, m3
    vpermd        m5, m9, m2
    psubd         m4, m10, m4           ; -odd_y[15..8]
    psubd         m5, m10, m5           ; -odd_y[7..0]
    mova    [rsp+0 ], m2
    mova    [rsp+32], m3
    mova    [rsp+64], m4
    mova    [rsp+96], m5
    ; Compute even_x[0..31] = ((e0 +- odd_x)*11585 + 8192) >> 14 + 32
    movd         xm6, r4d
    vpbroadcastd  m6, xm6
    vpermd        m2, m9, m1
    vpermd        m3, m9, m0
    paddd         m0, m6, m0
    paddd         m1, m6, m1
    psubd         m2, m6, m2
    psubd         m3, m6, m3
    MUL1_12        0, 0, 11, 12
    MUL1_12        1, 1, 11, 12
    MUL1_12        2, 2, 11, 12
    MUL1_12        3, 3, 11, 12
    vpbroadcastd m12, [o(pd_32)]
    vpbroadcastd m13, [o(pw_4095_d)]
    pxor         m14, m14
    paddd         m0, m12
    paddd         m1, m12
    paddd         m2, m12
    paddd         m3, m12
    xor          r4d, r4d
.sub2_loop:
    vpbroadcastd  m4, [rsp+r4*4]
    paddd         m5, m0, m4
    paddd         m6, m1, m4
    paddd         m7, m2, m4
    paddd         m8, m3, m4
    psrad         m5, 6
    psrad         m6, 6
    psrad         m7, 6
    psrad         m8, 6
    packssdw      m5, m5, m6
    packssdw      m7, m7, m8
    vpermq        m5, m5, q3120
    vpermq        m7, m7, q3120
    movu          m9, [dstq+0]
    movu         m10, [dstq+32]
    paddsw        m9, m5
    paddsw       m10, m7
    pmaxsw        m9, m14
    pmaxsw       m10, m14
    pminsw        m9, m13
    pminsw       m10, m13
    movu    [dstq+0], m9
    movu   [dstq+32], m10
    add         dstq, strideq
    inc          r4d
    cmp          r4d, 32
    jl .sub2_loop
    RET

%endif ; ARCH_X86_64 && HAVE_AVX2_EXTERNAL
