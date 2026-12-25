;*****************************************************************************
;* x86-optimized functions for yadif filter
;*
;* Copyright (C) 2006 Michael Niedermayer <michaelni@gmx.at>
;* Copyright (c) 2013 Daniel Kang <daniel.d.kang@gmail.com>
;* Copyright (c) 2011-2013 James Darnley <james.darnley@gmail.com>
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

SECTION_RODATA 64

pw_1:    times 8 dw 1
pw_8000: times 8 dw 0x8000
pd_1:    times 16 dd 1
pd_8000: times 4 dd 0x8000

SECTION .text

%macro PABS 2
%if cpuflag(ssse3)
    pabsd %1, %1
%else
    pxor    %2, %2
    pcmpgtd %2, %1
    pxor    %1, %2
    psubd   %1, %2
%endif
%endmacro

%macro PACK 1
%if cpuflag(sse4)
    packusdw %1, %1
%else
    psubd    %1, [pd_8000]
    packssdw %1, %1
    paddw    %1, [pw_8000]
%endif
%endmacro

%macro PMAXUW 2
%if cpuflag(sse4)
    pmaxuw %1, %2
%else
    psubusw %1, %2
    paddusw %1, %2
%endif
%endmacro

%macro CHECK 2
    movu      m2, [curq+t1+%1*2]
    movu      m3, [curq+t0+%2*2]
    mova      m4, m2
    mova      m5, m2
    pxor      m4, m3
    pavgw     m5, m3
    pand      m4, [pw_1]
    psubusw   m5, m4
    psrldq    m5, 2
    punpcklwd m5, m7
    mova      m4, m2
    psubusw   m2, m3
    psubusw   m3, m4
    PMAXUW    m2, m3
    mova      m3, m2
    mova      m4, m2
    psrldq    m3, 2
    psrldq    m4, 4
    punpcklwd m2, m7
    punpcklwd m3, m7
    punpcklwd m4, m7
    paddd     m2, m3
    paddd     m2, m4
%endmacro

%macro CHECK1 0
    mova    m3, m0
    pcmpgtd m3, m2
    PMINSD  m0, m2, m6
    mova    m6, m3
    pand    m5, m3
    pandn   m3, m1
    por     m3, m5
    mova    m1, m3
%endmacro

%macro CHECK2 0
    paddd   m6, [pd_1]
    pslld   m6, 30
    paddd   m2, m6
    mova    m3, m0
    pcmpgtd m3, m2
    PMINSD  m0, m2, m4
    pand    m5, m3
    pandn   m3, m1
    por     m3, m5
    mova    m1, m3
%endmacro

; This version of CHECK2 has 3 fewer instructions on sets older than SSE4 but I
; am not sure whether it is any faster.  A rewrite or refactor of the filter
; code should make it possible to eliminate the move instruction at the end.  It
; exists to satisfy the expectation that the "score" values are in m1.

; %macro CHECK2 0
;     mova    m3, m0
;     pcmpgtd m0, m2
;     pand    m0, m6
;     mova    m6, m0
;     pand    m5, m6
;     pand    m2, m0
;     pandn   m6, m1
;     pandn   m0, m3
;     por     m6, m5
;     por     m0, m2
;     mova    m1, m6
; %endmacro

%macro LOAD 2
    movh      %1, %2
    punpcklwd %1, m7
%endmacro

%macro FILTER 3
.loop%1:
    pxor         m7, m7
    LOAD         m0, [curq+t1]
    LOAD         m1, [curq+t0]
    LOAD         m2, [%2]
    LOAD         m3, [%3]
    mova         m4, m3
    paddd        m3, m2
    psrad        m3, 1
    mova   [rsp+ 0], m0
    mova   [rsp+16], m3
    mova   [rsp+32], m1
    psubd        m2, m4
    PABS         m2, m4
    LOAD         m3, [prevq+t1]
    LOAD         m4, [prevq+t0]
    psubd        m3, m0
    psubd        m4, m1
    PABS         m3, m5
    PABS         m4, m5
    paddd        m3, m4
    psrld        m2, 1
    psrld        m3, 1
    PMAXSD       m2, m3, m6
    LOAD         m3, [nextq+t1]
    LOAD         m4, [nextq+t0]
    psubd        m3, m0
    psubd        m4, m1
    PABS         m3, m5
    PABS         m4, m5
    paddd        m3, m4
    psrld        m3, 1
    PMAXSD       m2, m3, m6
    mova   [rsp+48], m2

    paddd        m1, m0
    paddd        m0, m0
    psubd        m0, m1
    psrld        m1, 1
    PABS         m0, m2

    movu         m2, [curq+t1-1*2]
    movu         m3, [curq+t0-1*2]
    mova         m4, m2
    psubusw      m2, m3
    psubusw      m3, m4
    PMAXUW       m2, m3
    mova         m3, m2
    psrldq       m3, 4
    punpcklwd    m2, m7
    punpcklwd    m3, m7
    paddd        m0, m2
    paddd        m0, m3
    psubd        m0, [pd_1]

    CHECK -2, 0
    CHECK1
    CHECK -3, 1
    CHECK2
    CHECK 0, -2
    CHECK1
    CHECK 1, -3
    CHECK2

    mova         m6, [rsp+48]
    cmp   DWORD r8m, 2
    jge .end%1
    LOAD         m2, [%2+t1*2]
    LOAD         m4, [%3+t1*2]
    LOAD         m3, [%2+t0*2]
    LOAD         m5, [%3+t0*2]
    paddd        m2, m4
    paddd        m3, m5
    psrld        m2, 1
    psrld        m3, 1
    mova         m4, [rsp+ 0]
    mova         m5, [rsp+16]
    mova         m7, [rsp+32]
    psubd        m2, m4
    psubd        m3, m7
    mova         m0, m5
    psubd        m5, m4
    psubd        m0, m7
    mova         m4, m2
    PMINSD       m2, m3, m7
    PMAXSD       m3, m4, m7
    PMAXSD       m2, m5, m7
    PMINSD       m3, m5, m7
    PMAXSD       m2, m0, m7
    PMINSD       m3, m0, m7
    pxor         m4, m4
    PMAXSD       m6, m3, m7
    psubd        m4, m2
    PMAXSD       m6, m4, m7

.end%1:
    mova         m2, [rsp+16]
    mova         m3, m2
    psubd        m2, m6
    paddd        m3, m6
    PMAXSD       m1, m2, m7
    PMINSD       m1, m3, m7
    PACK         m1

    movh     [dstq], m1
    add        dstq, mmsize/2
    add       prevq, mmsize/2
    add        curq, mmsize/2
    add       nextq, mmsize/2
    sub   DWORD r4m, mmsize/4
    jg .loop%1
%endmacro

%macro YADIF 0
%if ARCH_X86_32
cglobal yadif_filter_line_16bit, 4, 6, 8, 80, dst, prev, cur, next, w, \
                                              prefs, mrefs, parity, mode
%else
cglobal yadif_filter_line_16bit, 4, 7, 8, 80, dst, prev, cur, next, w, \
                                              prefs, mrefs, parity, mode
%endif
%if ARCH_X86_32
    mov            r4, r5mp
    mov            r5, r6mp
    DECLARE_REG_TMP 4,5
%else
    movsxd         r5, DWORD r5m
    movsxd         r6, DWORD r6m
    DECLARE_REG_TMP 5,6
%endif

    cmp DWORD paritym, 0
    je .parity0
    FILTER 1, prevq, curq
    jmp .ret

.parity0:
    FILTER 0, curq, nextq

.ret:
    RET
%endmacro

INIT_XMM sse4
YADIF
INIT_XMM ssse3
YADIF
INIT_XMM sse2
YADIF

%if ARCH_X86_64 && HAVE_AVX2_EXTERNAL

%macro LOAD16_AVX2 3
%if %3 == 8
    vpmovzxwd ym%1, %2
%elif %3 == 4
    vpmovzxwd xm%1, %2
%else
    movzx tmpd, word %2
    vmovd xm%1, tmpd
%endif
%endmacro

%macro STORE16_AVX2 1
%if %1 == 8
    vextracti128 xm2, ym1, 1
    vpackusdw    xm1, xm1, xm2
    vmovdqu   [dstq], xm1
%elif %1 == 4
    vpackusdw    xm1, xm1, xm1
    vmovq     [dstq], xm1
%else
    vmovd       tmpd, xm1
    mov       [dstq], tmpw
%endif
%endmacro

%macro FILTER16_AVX2_BODY 5
; %1: reg prefix (m or xm), %2: prev2, %3: next2, %4: label suffix, %5: width (8, 4, or 1)
    LOAD16_AVX2 8,  [curq + t1], %5
    LOAD16_AVX2 9,  [curq + t0], %5
    LOAD16_AVX2 2,  [%2], %5
    LOAD16_AVX2 3,  [%3], %5
    vpaddd    %1 %+ 10, %1 %+ 2, %1 %+ 3
    vpsrld    %1 %+ 10, %1 %+ 10, 1
    vpsubd    %1 %+ 11, %1 %+ 2, %1 %+ 3
    vpabsd    %1 %+ 11, %1 %+ 11
    vpsrld    %1 %+ 11, %1 %+ 11, 1

    LOAD16_AVX2 3,  [prevq + t1], %5
    LOAD16_AVX2 4,  [prevq + t0], %5
    vpsubd    %1 %+ 3, %1 %+ 3, %1 %+ 8
    vpsubd    %1 %+ 4, %1 %+ 4, %1 %+ 9
    vpabsd    %1 %+ 3, %1 %+ 3
    vpabsd    %1 %+ 4, %1 %+ 4
    vpaddd    %1 %+ 3, %1 %+ 3, %1 %+ 4
    vpsrld    %1 %+ 3, %1 %+ 3, 1
    vpmaxsd   %1 %+ 11, %1 %+ 11, %1 %+ 3

    LOAD16_AVX2 3,  [nextq + t1], %5
    LOAD16_AVX2 4,  [nextq + t0], %5
    vpsubd    %1 %+ 3, %1 %+ 3, %1 %+ 8
    vpsubd    %1 %+ 4, %1 %+ 4, %1 %+ 9
    vpabsd    %1 %+ 3, %1 %+ 3
    vpabsd    %1 %+ 4, %1 %+ 4
    vpaddd    %1 %+ 3, %1 %+ 3, %1 %+ 4
    vpsrld    %1 %+ 3, %1 %+ 3, 1
    vpmaxsd   %1 %+ 11, %1 %+ 11, %1 %+ 3

    ; Spatial j = 0
    vpaddd    %1 %+ 1, %1 %+ 8, %1 %+ 9
    vpsrld    %1 %+ 1, %1 %+ 1, 1
    vpsubd    %1 %+ 0, %1 %+ 8, %1 %+ 9
    vpabsd    %1 %+ 0, %1 %+ 0

    LOAD16_AVX2 12, [curq + t1 - 2], %5
    LOAD16_AVX2 15, [curq + t0 - 2], %5
    vpsubd    %1 %+ 2, %1 %+ 12, %1 %+ 15
    vpabsd    %1 %+ 2, %1 %+ 2
    vpaddd    %1 %+ 0, %1 %+ 0, %1 %+ 2

    LOAD16_AVX2 14, [curq + t1 + 2], %5
    LOAD16_AVX2 13, [curq + t0 + 2], %5
    vpsubd    %1 %+ 3, %1 %+ 14, %1 %+ 13
    vpabsd    %1 %+ 3, %1 %+ 3
    vpaddd    %1 %+ 0, %1 %+ 0, %1 %+ 3
    vpsubd    %1 %+ 0, %1 %+ 0, [pd_1]

    ; j = -1 (CHECK1)
    LOAD16_AVX2 4,  [curq + t1 - 4], %5
    LOAD16_AVX2 7,  [curq + t0 + 4], %5
    vpsubd    %1 %+ 2, %1 %+ 4, %1 %+ 9
    vpabsd    %1 %+ 2, %1 %+ 2
    vpsubd    %1 %+ 3, %1 %+ 12, %1 %+ 13
    vpabsd    %1 %+ 3, %1 %+ 3
    vpaddd    %1 %+ 5, %1 %+ 12, %1 %+ 13
    vpsrld    %1 %+ 5, %1 %+ 5, 1
    vpaddd    %1 %+ 2, %1 %+ 2, %1 %+ 3
    vpsubd    %1 %+ 3, %1 %+ 8, %1 %+ 7
    vpabsd    %1 %+ 3, %1 %+ 3
    vpaddd    %1 %+ 2, %1 %+ 2, %1 %+ 3
    vpcmpgtd  %1 %+ 6, %1 %+ 0, %1 %+ 2
    vpminsd   %1 %+ 0, %1 %+ 0, %1 %+ 2
    vpblendvb %1 %+ 1, %1 %+ 1, %1 %+ 5, %1 %+ 6

    ; j = -2 (CHECK2)
    LOAD16_AVX2 2,  [curq + t1 - 6], %5
    LOAD16_AVX2 3,  [curq + t0 + 6], %5
    vpsubd    %1 %+ 2, %1 %+ 2, %1 %+ 13
    vpabsd    %1 %+ 2, %1 %+ 2
    vpsubd    %1 %+ 3, %1 %+ 12, %1 %+ 3
    vpabsd    %1 %+ 3, %1 %+ 3
    vpaddd    %1 %+ 2, %1 %+ 2, %1 %+ 3
    vpsubd    %1 %+ 3, %1 %+ 4, %1 %+ 7
    vpabsd    %1 %+ 3, %1 %+ 3
    vpaddd    %1 %+ 5, %1 %+ 4, %1 %+ 7
    vpsrld    %1 %+ 5, %1 %+ 5, 1
    vpaddd    %1 %+ 2, %1 %+ 2, %1 %+ 3
    vpcmpgtd  %1 %+ 3, %1 %+ 0, %1 %+ 2
    vpand     %1 %+ 3, %1 %+ 3, %1 %+ 6
    vpblendvb %1 %+ 0, %1 %+ 0, %1 %+ 2, %1 %+ 3
    vpblendvb %1 %+ 1, %1 %+ 1, %1 %+ 5, %1 %+ 3

    ; j = +1 (CHECK1)
    LOAD16_AVX2 4,  [curq + t0 - 4], %5
    LOAD16_AVX2 7,  [curq + t1 + 4], %5
    vpsubd    %1 %+ 2, %1 %+ 8, %1 %+ 4
    vpabsd    %1 %+ 2, %1 %+ 2
    vpsubd    %1 %+ 3, %1 %+ 14, %1 %+ 15
    vpabsd    %1 %+ 3, %1 %+ 3
    vpaddd    %1 %+ 5, %1 %+ 14, %1 %+ 15
    vpsrld    %1 %+ 5, %1 %+ 5, 1
    vpaddd    %1 %+ 2, %1 %+ 2, %1 %+ 3
    vpsubd    %1 %+ 3, %1 %+ 7, %1 %+ 9
    vpabsd    %1 %+ 3, %1 %+ 3
    vpaddd    %1 %+ 2, %1 %+ 2, %1 %+ 3
    vpcmpgtd  %1 %+ 6, %1 %+ 0, %1 %+ 2
    vpminsd   %1 %+ 0, %1 %+ 0, %1 %+ 2
    vpblendvb %1 %+ 1, %1 %+ 1, %1 %+ 5, %1 %+ 6

    ; j = +2 (CHECK2)
    LOAD16_AVX2 2,  [curq + t0 - 6], %5
    LOAD16_AVX2 3,  [curq + t1 + 6], %5
    vpsubd    %1 %+ 2, %1 %+ 14, %1 %+ 2
    vpabsd    %1 %+ 2, %1 %+ 2
    vpsubd    %1 %+ 3, %1 %+ 3, %1 %+ 15
    vpabsd    %1 %+ 3, %1 %+ 3
    vpaddd    %1 %+ 2, %1 %+ 2, %1 %+ 3
    vpsubd    %1 %+ 3, %1 %+ 7, %1 %+ 4
    vpabsd    %1 %+ 3, %1 %+ 3
    vpaddd    %1 %+ 5, %1 %+ 7, %1 %+ 4
    vpsrld    %1 %+ 5, %1 %+ 5, 1
    vpaddd    %1 %+ 2, %1 %+ 2, %1 %+ 3
    vpcmpgtd  %1 %+ 3, %1 %+ 0, %1 %+ 2
    vpand     %1 %+ 3, %1 %+ 3, %1 %+ 6
    vpblendvb %1 %+ 1, %1 %+ 1, %1 %+ 5, %1 %+ 3

    test      moded, 2
    jnz .end_%4
    LOAD16_AVX2 2,  [%2 + t1*2], %5
    LOAD16_AVX2 4,  [%3 + t1*2], %5
    LOAD16_AVX2 3,  [%2 + t0*2], %5
    LOAD16_AVX2 5,  [%3 + t0*2], %5
    vpaddd    %1 %+ 2, %1 %+ 2, %1 %+ 4
    vpaddd    %1 %+ 3, %1 %+ 3, %1 %+ 5
    vpsrld    %1 %+ 2, %1 %+ 2, 1
    vpsrld    %1 %+ 3, %1 %+ 3, 1
    vpsubd    %1 %+ 2, %1 %+ 2, %1 %+ 8
    vpsubd    %1 %+ 3, %1 %+ 3, %1 %+ 9
    vpsubd    %1 %+ 4, %1 %+ 10, %1 %+ 8
    vpsubd    %1 %+ 5, %1 %+ 10, %1 %+ 9
    vpminsd   %1 %+ 6, %1 %+ 2, %1 %+ 3
    vpmaxsd   %1 %+ 2, %1 %+ 2, %1 %+ 3
    vpmaxsd   %1 %+ 6, %1 %+ 6, %1 %+ 4
    vpminsd   %1 %+ 2, %1 %+ 2, %1 %+ 4
    vpmaxsd   %1 %+ 6, %1 %+ 6, %1 %+ 5
    vpminsd   %1 %+ 2, %1 %+ 2, %1 %+ 5
    vpxor     %1 %+ 4, %1 %+ 4, %1 %+ 4
    vpmaxsd   %1 %+ 11, %1 %+ 11, %1 %+ 2
    vpsubd    %1 %+ 4, %1 %+ 4, %1 %+ 6
    vpmaxsd   %1 %+ 11, %1 %+ 11, %1 %+ 4

.end_%4:
    vpsubd    %1 %+ 2, %1 %+ 10, %1 %+ 11
    vpaddd    %1 %+ 3, %1 %+ 10, %1 %+ 11
    vpmaxsd   %1 %+ 1, %1 %+ 1, %1 %+ 2
    vpminsd   %1 %+ 1, %1 %+ 1, %1 %+ 3
    STORE16_AVX2 %5
%endmacro

%macro FILTER16_AVX2 3
    cmp wq, 8
    jl .small_%1
.loop8_%1:
    FILTER16_AVX2_BODY ym, %2, %3, y%1, 8
    sub wq, 8
    jle .ret
    cmp wq, 8
    jge .adv8_%1
    lea  dstq, [dstq  + wq*2]
    lea prevq, [prevq + wq*2]
    lea  curq, [curq  + wq*2]
    lea nextq, [nextq + wq*2]
    mov    wq, 8
    jmp .loop8_%1
.adv8_%1:
    add  dstq, 16
    add prevq, 16
    add  curq, 16
    add nextq, 16
    jmp .loop8_%1

.small_%1:
    cmp wq, 4
    jl .loop1_%1
.loop4_%1:
    FILTER16_AVX2_BODY xm, %2, %3, x%1, 4
    sub wq, 4
    jle .ret
    lea  dstq, [dstq  + wq*2]
    lea prevq, [prevq + wq*2]
    lea  curq, [curq  + wq*2]
    lea nextq, [nextq + wq*2]
    mov    wq, 4
    jmp .loop4_%1

.loop1_%1:
    FILTER16_AVX2_BODY xm, %2, %3, s%1, 1
    add  dstq, 2
    add prevq, 2
    add  curq, 2
    add nextq, 2
    dec    wq
    jg .loop1_%1
%endmacro

INIT_YMM avx2
cglobal yadif_filter_line_16bit, 4, 10, 16, 0, dst, prev, cur, next, w, \
                                               prefs, mrefs, parity, mode, tmp
    movsxd       wq, DWORD r4m
    test         wq, wq
    jle .ret
    movsxd       r5, DWORD r5m
    movsxd       r6, DWORD r6m
    mov     parityd, DWORD paritym
    mov       moded, DWORD r8m
    DECLARE_REG_TMP 5, 6

    test    parityd, parityd
    jz .parity0
    FILTER16_AVX2 1, prevq, curq
    jmp .ret

.parity0:
    FILTER16_AVX2 0, curq, nextq

.ret:
    RET

%if HAVE_AVX512_EXTERNAL
%macro LOAD16_AVX512 3
%if %3 == 16
    vpmovzxwd m%1, %2
%elif %3 == 8
    vpmovzxwd ym%1, %2
%elif %3 == 4
    vpmovzxwd xm%1, %2
%else
    movzx tmpd, word %2
    vmovd xm%1, tmpd
%endif
%endmacro

%macro STORE16_AVX512 1
%if %1 == 16
    vpmovdw   [dstq], m1
%elif %1 == 8
    vpmovdw   [dstq], ym1
%elif %1 == 4
    vpmovdw   [dstq], xm1
%else
    vmovd       tmpd, xm1
    mov       [dstq], tmpw
%endif
%endmacro

%macro FILTER16_AVX512_BODY 5
; %1: reg prefix (m, ym, or xm), %2: prev2, %3: next2, %4: label suffix, %5: width (16, 8, 4, or 1)
    LOAD16_AVX512 8,  [curq + t1], %5
    LOAD16_AVX512 9,  [curq + t0], %5
    LOAD16_AVX512 2,  [%2], %5
    LOAD16_AVX512 3,  [%3], %5
    vpaddd    %1 %+ 10, %1 %+ 2, %1 %+ 3
    vpsrld    %1 %+ 10, %1 %+ 10, 1
    vpsubd    %1 %+ 11, %1 %+ 2, %1 %+ 3
    vpabsd    %1 %+ 11, %1 %+ 11
    vpsrld    %1 %+ 11, %1 %+ 11, 1

    LOAD16_AVX512 3,  [prevq + t1], %5
    LOAD16_AVX512 4,  [prevq + t0], %5
    vpsubd    %1 %+ 3,  %1 %+ 3, %1 %+ 8
    vpsubd    %1 %+ 4,  %1 %+ 4, %1 %+ 9
    vpabsd    %1 %+ 3,  %1 %+ 3
    vpabsd    %1 %+ 4,  %1 %+ 4
    vpaddd    %1 %+ 3,  %1 %+ 3, %1 %+ 4
    vpsrld    %1 %+ 3,  %1 %+ 3, 1
    vpmaxsd   %1 %+ 11, %1 %+ 11, %1 %+ 3

    LOAD16_AVX512 3,  [nextq + t1], %5
    LOAD16_AVX512 4,  [nextq + t0], %5
    vpsubd    %1 %+ 3,  %1 %+ 3, %1 %+ 8
    vpsubd    %1 %+ 4,  %1 %+ 4, %1 %+ 9
    vpabsd    %1 %+ 3,  %1 %+ 3
    vpabsd    %1 %+ 4,  %1 %+ 4
    vpaddd    %1 %+ 3,  %1 %+ 3, %1 %+ 4
    vpsrld    %1 %+ 3,  %1 %+ 3, 1
    vpmaxsd   %1 %+ 11, %1 %+ 11, %1 %+ 3

    ; Spatial j = 0
    vpaddd    %1 %+ 1,  %1 %+ 8, %1 %+ 9
    vpsrld    %1 %+ 1,  %1 %+ 1, 1
    vpsubd    %1 %+ 0,  %1 %+ 8, %1 %+ 9
    vpabsd    %1 %+ 0,  %1 %+ 0

    LOAD16_AVX512 12, [curq + t1 - 2], %5
    LOAD16_AVX512 15, [curq + t0 - 2], %5
    vpsubd    %1 %+ 2,  %1 %+ 12, %1 %+ 15
    vpabsd    %1 %+ 2,  %1 %+ 2
    vpaddd    %1 %+ 0,  %1 %+ 0, %1 %+ 2

    LOAD16_AVX512 14, [curq + t1 + 2], %5
    LOAD16_AVX512 13, [curq + t0 + 2], %5
    vpsubd    %1 %+ 3,  %1 %+ 14, %1 %+ 13
    vpabsd    %1 %+ 3,  %1 %+ 3
    vpaddd    %1 %+ 0,  %1 %+ 0, %1 %+ 3
    vpsubd    %1 %+ 0,  %1 %+ 0, [pd_1]

    ; j = -1 (CHECK1)
    LOAD16_AVX512 4,  [curq + t1 - 4], %5
    LOAD16_AVX512 7,  [curq + t0 + 4], %5
    vpsubd    %1 %+ 2,  %1 %+ 4, %1 %+ 9
    vpabsd    %1 %+ 2,  %1 %+ 2
    vpsubd    %1 %+ 3,  %1 %+ 12, %1 %+ 13
    vpabsd    %1 %+ 3,  %1 %+ 3
    vpaddd    %1 %+ 5,  %1 %+ 12, %1 %+ 13
    vpsrld    %1 %+ 5,  %1 %+ 5, 1
    vpaddd    %1 %+ 2,  %1 %+ 2, %1 %+ 3
    vpsubd    %1 %+ 3,  %1 %+ 8, %1 %+ 7
    vpabsd    %1 %+ 3,  %1 %+ 3
    vpaddd    %1 %+ 2,  %1 %+ 2, %1 %+ 3
    vpcmpgtd  k1,       %1 %+ 0, %1 %+ 2
    vmovdqu32 %1 %+ 0{k1}, %1 %+ 2
    vmovdqu32 %1 %+ 1{k1}, %1 %+ 5

    ; j = -2 (CHECK2)
    LOAD16_AVX512 2,  [curq + t1 - 6], %5
    LOAD16_AVX512 3,  [curq + t0 + 6], %5
    vpsubd    %1 %+ 2,  %1 %+ 2, %1 %+ 13
    vpabsd    %1 %+ 2,  %1 %+ 2
    vpsubd    %1 %+ 3,  %1 %+ 12, %1 %+ 3
    vpabsd    %1 %+ 3,  %1 %+ 3
    vpaddd    %1 %+ 2,  %1 %+ 2, %1 %+ 3
    vpsubd    %1 %+ 3,  %1 %+ 4, %1 %+ 7
    vpabsd    %1 %+ 3,  %1 %+ 3
    vpaddd    %1 %+ 5,  %1 %+ 4, %1 %+ 7
    vpsrld    %1 %+ 5,  %1 %+ 5, 1
    vpaddd    %1 %+ 2,  %1 %+ 2, %1 %+ 3
    vpcmpgtd  k2{k1},   %1 %+ 0, %1 %+ 2
    vmovdqu32 %1 %+ 0{k2}, %1 %+ 2
    vmovdqu32 %1 %+ 1{k2}, %1 %+ 5

    ; j = +1 (CHECK1)
    LOAD16_AVX512 4,  [curq + t0 - 4], %5
    LOAD16_AVX512 7,  [curq + t1 + 4], %5
    vpsubd    %1 %+ 2,  %1 %+ 8, %1 %+ 4
    vpabsd    %1 %+ 2,  %1 %+ 2
    vpsubd    %1 %+ 3,  %1 %+ 14, %1 %+ 15
    vpabsd    %1 %+ 3,  %1 %+ 3
    vpaddd    %1 %+ 5,  %1 %+ 14, %1 %+ 15
    vpsrld    %1 %+ 5,  %1 %+ 5, 1
    vpaddd    %1 %+ 2,  %1 %+ 2, %1 %+ 3
    vpsubd    %1 %+ 3,  %1 %+ 7, %1 %+ 9
    vpabsd    %1 %+ 3,  %1 %+ 3
    vpaddd    %1 %+ 2,  %1 %+ 2, %1 %+ 3
    vpcmpgtd  k1,       %1 %+ 0, %1 %+ 2
    vmovdqu32 %1 %+ 0{k1}, %1 %+ 2
    vmovdqu32 %1 %+ 1{k1}, %1 %+ 5

    ; j = +2 (CHECK2)
    LOAD16_AVX512 2,  [curq + t0 - 6], %5
    LOAD16_AVX512 3,  [curq + t1 + 6], %5
    vpsubd    %1 %+ 2,  %1 %+ 14, %1 %+ 2
    vpabsd    %1 %+ 2,  %1 %+ 2
    vpsubd    %1 %+ 3,  %1 %+ 3, %1 %+ 15
    vpabsd    %1 %+ 3,  %1 %+ 3
    vpaddd    %1 %+ 2,  %1 %+ 2, %1 %+ 3
    vpsubd    %1 %+ 3,  %1 %+ 7, %1 %+ 4
    vpabsd    %1 %+ 3,  %1 %+ 3
    vpaddd    %1 %+ 5,  %1 %+ 7, %1 %+ 4
    vpsrld    %1 %+ 5,  %1 %+ 5, 1
    vpaddd    %1 %+ 2,  %1 %+ 2, %1 %+ 3
    vpcmpgtd  k2{k1},   %1 %+ 0, %1 %+ 2
    vmovdqu32 %1 %+ 1{k2}, %1 %+ 5

    test      moded, 2
    jnz .end_%4
    LOAD16_AVX512 2,  [%2 + t1*2], %5
    LOAD16_AVX512 4,  [%3 + t1*2], %5
    LOAD16_AVX512 3,  [%2 + t0*2], %5
    LOAD16_AVX512 5,  [%3 + t0*2], %5
    vpaddd    %1 %+ 2,  %1 %+ 2, %1 %+ 4
    vpaddd    %1 %+ 3,  %1 %+ 3, %1 %+ 5
    vpsrld    %1 %+ 2,  %1 %+ 2, 1
    vpsrld    %1 %+ 3,  %1 %+ 3, 1
    vpsubd    %1 %+ 2,  %1 %+ 2, %1 %+ 8
    vpsubd    %1 %+ 3,  %1 %+ 3, %1 %+ 9
    vpsubd    %1 %+ 4,  %1 %+ 10, %1 %+ 8
    vpsubd    %1 %+ 5,  %1 %+ 10, %1 %+ 9
    vpminsd   %1 %+ 6,  %1 %+ 2, %1 %+ 3
    vpmaxsd   %1 %+ 2,  %1 %+ 2, %1 %+ 3
    vpmaxsd   %1 %+ 6,  %1 %+ 6, %1 %+ 4
    vpminsd   %1 %+ 2,  %1 %+ 2, %1 %+ 4
    vpmaxsd   %1 %+ 6,  %1 %+ 6, %1 %+ 5
    vpminsd   %1 %+ 2,  %1 %+ 2, %1 %+ 5
    vpxord    %1 %+ 4,  %1 %+ 4, %1 %+ 4
    vpmaxsd   %1 %+ 11, %1 %+ 11, %1 %+ 2
    vpsubd    %1 %+ 4,  %1 %+ 4, %1 %+ 6
    vpmaxsd   %1 %+ 11, %1 %+ 11, %1 %+ 4

.end_%4:
    vpsubd    %1 %+ 2,  %1 %+ 10, %1 %+ 11
    vpaddd    %1 %+ 3,  %1 %+ 10, %1 %+ 11
    vpmaxsd   %1 %+ 1,  %1 %+ 1, %1 %+ 2
    vpminsd   %1 %+ 1,  %1 %+ 1, %1 %+ 3
    STORE16_AVX512 %5
%endmacro

%macro FILTER16_AVX512 3
    cmp wq, 16
    jl .lt16_%1
.loop16_%1:
    FILTER16_AVX512_BODY m, %2, %3, z%1, 16
    sub wq, 16
    jle .ret
    cmp wq, 16
    jge .adv16_%1
    lea  dstq, [dstq  + wq*2]
    lea prevq, [prevq + wq*2]
    lea  curq, [curq  + wq*2]
    lea nextq, [nextq + wq*2]
    mov    wq, 16
    jmp .loop16_%1
.adv16_%1:
    add  dstq, 32
    add prevq, 32
    add  curq, 32
    add nextq, 32
    jmp .loop16_%1

.lt16_%1:
    cmp wq, 8
    jl .lt8_%1
.loop8_%1:
    FILTER16_AVX512_BODY ym, %2, %3, y%1, 8
    sub wq, 8
    jle .ret
    lea  dstq, [dstq  + wq*2]
    lea prevq, [prevq + wq*2]
    lea  curq, [curq  + wq*2]
    lea nextq, [nextq + wq*2]
    mov    wq, 8
    jmp .loop8_%1

.lt8_%1:
    cmp wq, 4
    jl .loop1_%1
.loop4_%1:
    FILTER16_AVX512_BODY xm, %2, %3, x%1, 4
    sub wq, 4
    jle .ret
    lea  dstq, [dstq  + wq*2]
    lea prevq, [prevq + wq*2]
    lea  curq, [curq  + wq*2]
    lea nextq, [nextq + wq*2]
    mov    wq, 4
    jmp .loop4_%1

.loop1_%1:
    FILTER16_AVX512_BODY xm, %2, %3, s%1, 1
    add  dstq, 2
    add prevq, 2
    add  curq, 2
    add nextq, 2
    dec    wq
    jg .loop1_%1
%endmacro

INIT_ZMM avx512
cglobal yadif_filter_line_16bit, 4, 10, 16, 0, dst, prev, cur, next, w, \
                                               prefs, mrefs, parity, mode, tmp
    movsxd       wq, DWORD r4m
    test         wq, wq
    jle .ret
    movsxd       r5, DWORD r5m
    movsxd       r6, DWORD r6m
    mov     parityd, DWORD paritym
    mov       moded, DWORD r8m
    DECLARE_REG_TMP 5, 6

    test    parityd, parityd
    jz .parity0
    FILTER16_AVX512 1, prevq, curq
    jmp .ret

.parity0:
    FILTER16_AVX512 0, curq, nextq

.ret:
    RET
%endif
%endif
