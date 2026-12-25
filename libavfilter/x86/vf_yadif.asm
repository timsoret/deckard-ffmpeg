;*****************************************************************************
;* x86-optimized functions for yadif filter
;*
;* Copyright (C) 2006 Michael Niedermayer <michaelni@gmx.at>
;* Copyright (c) 2013 Daniel Kang <daniel.d.kang@gmail.com>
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

pb_1: times 16 db 1
pw_1: times 32 dw 1

SECTION .text

%macro CHECK 2
    movu      m2, [curq+t1+%1]
    movu      m3, [curq+t0+%2]
    mova      m4, m2
    mova      m5, m2
    pxor      m4, m3
    pavgb     m5, m3
    pand      m4, [pb_1]
    psubusb   m5, m4
    psrldq    m5, 1
    punpcklbw m5, m7
    mova      m4, m2
    psubusb   m2, m3
    psubusb   m3, m4
    pmaxub    m2, m3
    mova      m3, m2
    mova      m4, m2
    psrldq    m3, 1
    psrldq    m4, 2
    punpcklbw m2, m7
    punpcklbw m3, m7
    punpcklbw m4, m7
    paddw     m2, m3
    paddw     m2, m4
%endmacro

%macro CHECK1 0
    mova    m3, m0
    pcmpgtw m3, m2
    pminsw  m0, m2
    mova    m6, m3
    pand    m5, m3
    pandn   m3, m1
    por     m3, m5
    mova    m1, m3
%endmacro

%macro CHECK2 0
    paddw   m6, [pw_1]
    psllw   m6, 14
    paddsw  m2, m6
    mova    m3, m0
    pcmpgtw m3, m2
    pminsw  m0, m2
    pand    m5, m3
    pandn   m3, m1
    por     m3, m5
    mova    m1, m3
%endmacro

%macro LOAD 2
    movh      %1, %2
    punpcklbw %1, m7
%endmacro

%macro FILTER 3
.loop%1:
    pxor         m7, m7
    LOAD         m0, [curq+t1]
    LOAD         m1, [curq+t0]
    LOAD         m2, [%2]
    LOAD         m3, [%3]
    mova         m4, m3
    paddw        m3, m2
    psraw        m3, 1
    mova   [rsp+ 0], m0
    mova   [rsp+16], m3
    mova   [rsp+32], m1
    psubw        m2, m4
    ABS1         m2, m4
    LOAD         m3, [prevq+t1]
    LOAD         m4, [prevq+t0]
    psubw        m3, m0
    psubw        m4, m1
    ABS1         m3, m5
    ABS1         m4, m5
    paddw        m3, m4
    psrlw        m2, 1
    psrlw        m3, 1
    pmaxsw       m2, m3
    LOAD         m3, [nextq+t1]
    LOAD         m4, [nextq+t0]
    psubw        m3, m0
    psubw        m4, m1
    ABS1         m3, m5
    ABS1         m4, m5
    paddw        m3, m4
    psrlw        m3, 1
    pmaxsw       m2, m3
    mova   [rsp+48], m2

    paddw        m1, m0
    paddw        m0, m0
    psubw        m0, m1
    psrlw        m1, 1
    ABS1         m0, m2

    movu         m2, [curq+t1-1]
    movu         m3, [curq+t0-1]
    mova         m4, m2
    psubusb      m2, m3
    psubusb      m3, m4
    pmaxub       m2, m3
    mova         m3, m2
    psrldq       m3, 2
    punpcklbw    m2, m7
    punpcklbw    m3, m7
    paddw        m0, m2
    paddw        m0, m3
    psubw        m0, [pw_1]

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
    paddw        m2, m4
    paddw        m3, m5
    psrlw        m2, 1
    psrlw        m3, 1
    mova         m4, [rsp+ 0]
    mova         m5, [rsp+16]
    mova         m7, [rsp+32]
    psubw        m2, m4
    psubw        m3, m7
    mova         m0, m5
    psubw        m5, m4
    psubw        m0, m7
    mova         m4, m2
    pminsw       m2, m3
    pmaxsw       m3, m4
    pmaxsw       m2, m5
    pminsw       m3, m5
    pmaxsw       m2, m0
    pminsw       m3, m0
    pxor         m4, m4
    pmaxsw       m6, m3
    psubw        m4, m2
    pmaxsw       m6, m4

.end%1:
    mova         m2, [rsp+16]
    mova         m3, m2
    psubw        m2, m6
    paddw        m3, m6
    pmaxsw       m1, m2
    pminsw       m1, m3
    packuswb     m1, m1

    movh     [dstq], m1
    add        dstq, mmsize/2
    add       prevq, mmsize/2
    add        curq, mmsize/2
    add       nextq, mmsize/2
    sub   DWORD r4m, mmsize/2
    jg .loop%1
%endmacro

%macro YADIF 0
%if ARCH_X86_32
cglobal yadif_filter_line, 4, 6, 8, 80, dst, prev, cur, next, w, prefs, \
                                        mrefs, parity, mode
%else
cglobal yadif_filter_line, 4, 7, 8, 80, dst, prev, cur, next, w, prefs, \
                                        mrefs, parity, mode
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

INIT_XMM ssse3
YADIF
INIT_XMM sse2
YADIF

%if ARCH_X86_64 && HAVE_AVX2_EXTERNAL

%macro LOAD8_AVX2 3
%if %3 == 16
    vpmovzxbw ym%1, %2
%elif %3 == 8
    vpmovzxbw xm%1, %2
%else
    movzx tmpd, byte %2
    vmovd xm%1, tmpd
%endif
%endmacro

%macro STORE8_AVX2 1
%if %1 == 16
    vextracti128 xm2, ym1, 1
    vpackuswb    xm1, xm1, xm2
    vmovdqu   [dstq], xm1
%elif %1 == 8
    vpackuswb    xm1, xm1, xm1
    vmovq     [dstq], xm1
%else
    vmovd       tmpd, xm1
    mov       [dstq], tmpb
%endif
%endmacro

%macro FILTER_AVX2_BODY 5
; %1: reg prefix (m or xm), %2: prev2, %3: next2, %4: label suffix, %5: width (16, 8, or 1)
    LOAD8_AVX2 8,  [curq + t1], %5
    LOAD8_AVX2 9,  [curq + t0], %5
    LOAD8_AVX2 2,  [%2], %5
    LOAD8_AVX2 3,  [%3], %5
    vpaddw    %1 %+ 10, %1 %+ 2, %1 %+ 3
    vpsrlw    %1 %+ 10, %1 %+ 10, 1
    vpsubw    %1 %+ 11, %1 %+ 2, %1 %+ 3
    vpabsw    %1 %+ 11, %1 %+ 11
    vpsrlw    %1 %+ 11, %1 %+ 11, 1

    LOAD8_AVX2 3,  [prevq + t1], %5
    LOAD8_AVX2 4,  [prevq + t0], %5
    vpsubw    %1 %+ 3, %1 %+ 3, %1 %+ 8
    vpsubw    %1 %+ 4, %1 %+ 4, %1 %+ 9
    vpabsw    %1 %+ 3, %1 %+ 3
    vpabsw    %1 %+ 4, %1 %+ 4
    vpaddw    %1 %+ 3, %1 %+ 3, %1 %+ 4
    vpsrlw    %1 %+ 3, %1 %+ 3, 1
    vpmaxsw   %1 %+ 11, %1 %+ 11, %1 %+ 3

    LOAD8_AVX2 3,  [nextq + t1], %5
    LOAD8_AVX2 4,  [nextq + t0], %5
    vpsubw    %1 %+ 3, %1 %+ 3, %1 %+ 8
    vpsubw    %1 %+ 4, %1 %+ 4, %1 %+ 9
    vpabsw    %1 %+ 3, %1 %+ 3
    vpabsw    %1 %+ 4, %1 %+ 4
    vpaddw    %1 %+ 3, %1 %+ 3, %1 %+ 4
    vpsrlw    %1 %+ 3, %1 %+ 3, 1
    vpmaxsw   %1 %+ 11, %1 %+ 11, %1 %+ 3

    ; Spatial j = 0
    vpaddw    %1 %+ 1, %1 %+ 8, %1 %+ 9
    vpsrlw    %1 %+ 1, %1 %+ 1, 1
    vpsubw    %1 %+ 0, %1 %+ 8, %1 %+ 9
    vpabsw    %1 %+ 0, %1 %+ 0

    LOAD8_AVX2 12, [curq + t1 - 1], %5
    LOAD8_AVX2 15, [curq + t0 - 1], %5
    vpsubw    %1 %+ 2, %1 %+ 12, %1 %+ 15
    vpabsw    %1 %+ 2, %1 %+ 2
    vpaddw    %1 %+ 0, %1 %+ 0, %1 %+ 2

    LOAD8_AVX2 14, [curq + t1 + 1], %5
    LOAD8_AVX2 13, [curq + t0 + 1], %5
    vpsubw    %1 %+ 3, %1 %+ 14, %1 %+ 13
    vpabsw    %1 %+ 3, %1 %+ 3
    vpaddw    %1 %+ 0, %1 %+ 0, %1 %+ 3
    vpsubw    %1 %+ 0, %1 %+ 0, [pw_1]

    ; j = -1 (CHECK1)
    LOAD8_AVX2 4,  [curq + t1 - 2], %5
    LOAD8_AVX2 7,  [curq + t0 + 2], %5
    vpsubw    %1 %+ 2, %1 %+ 4, %1 %+ 9
    vpabsw    %1 %+ 2, %1 %+ 2
    vpsubw    %1 %+ 3, %1 %+ 12, %1 %+ 13
    vpabsw    %1 %+ 3, %1 %+ 3
    vpaddw    %1 %+ 5, %1 %+ 12, %1 %+ 13
    vpsrlw    %1 %+ 5, %1 %+ 5, 1
    vpaddw    %1 %+ 2, %1 %+ 2, %1 %+ 3
    vpsubw    %1 %+ 3, %1 %+ 8, %1 %+ 7
    vpabsw    %1 %+ 3, %1 %+ 3
    vpaddw    %1 %+ 2, %1 %+ 2, %1 %+ 3
    vpcmpgtw  %1 %+ 6, %1 %+ 0, %1 %+ 2
    vpminsw   %1 %+ 0, %1 %+ 0, %1 %+ 2
    vpblendvb %1 %+ 1, %1 %+ 1, %1 %+ 5, %1 %+ 6

    ; j = -2 (CHECK2)
    LOAD8_AVX2 2,  [curq + t1 - 3], %5
    LOAD8_AVX2 3,  [curq + t0 + 3], %5
    vpsubw    %1 %+ 2, %1 %+ 2, %1 %+ 13
    vpabsw    %1 %+ 2, %1 %+ 2
    vpsubw    %1 %+ 3, %1 %+ 12, %1 %+ 3
    vpabsw    %1 %+ 3, %1 %+ 3
    vpaddw    %1 %+ 2, %1 %+ 2, %1 %+ 3
    vpsubw    %1 %+ 3, %1 %+ 4, %1 %+ 7
    vpabsw    %1 %+ 3, %1 %+ 3
    vpaddw    %1 %+ 5, %1 %+ 4, %1 %+ 7
    vpsrlw    %1 %+ 5, %1 %+ 5, 1
    vpaddw    %1 %+ 2, %1 %+ 2, %1 %+ 3
    vpcmpgtw  %1 %+ 3, %1 %+ 0, %1 %+ 2
    vpand     %1 %+ 3, %1 %+ 3, %1 %+ 6
    vpblendvb %1 %+ 0, %1 %+ 0, %1 %+ 2, %1 %+ 3
    vpblendvb %1 %+ 1, %1 %+ 1, %1 %+ 5, %1 %+ 3

    ; j = +1 (CHECK1)
    LOAD8_AVX2 4,  [curq + t0 - 2], %5
    LOAD8_AVX2 7,  [curq + t1 + 2], %5
    vpsubw    %1 %+ 2, %1 %+ 8, %1 %+ 4
    vpabsw    %1 %+ 2, %1 %+ 2
    vpsubw    %1 %+ 3, %1 %+ 14, %1 %+ 15
    vpabsw    %1 %+ 3, %1 %+ 3
    vpaddw    %1 %+ 5, %1 %+ 14, %1 %+ 15
    vpsrlw    %1 %+ 5, %1 %+ 5, 1
    vpaddw    %1 %+ 2, %1 %+ 2, %1 %+ 3
    vpsubw    %1 %+ 3, %1 %+ 7, %1 %+ 9
    vpabsw    %1 %+ 3, %1 %+ 3
    vpaddw    %1 %+ 2, %1 %+ 2, %1 %+ 3
    vpcmpgtw  %1 %+ 6, %1 %+ 0, %1 %+ 2
    vpminsw   %1 %+ 0, %1 %+ 0, %1 %+ 2
    vpblendvb %1 %+ 1, %1 %+ 1, %1 %+ 5, %1 %+ 6

    ; j = +2 (CHECK2)
    LOAD8_AVX2 2,  [curq + t0 - 3], %5
    LOAD8_AVX2 3,  [curq + t1 + 3], %5
    vpsubw    %1 %+ 2, %1 %+ 14, %1 %+ 2
    vpabsw    %1 %+ 2, %1 %+ 2
    vpsubw    %1 %+ 3, %1 %+ 3, %1 %+ 15
    vpabsw    %1 %+ 3, %1 %+ 3
    vpaddw    %1 %+ 2, %1 %+ 2, %1 %+ 3
    vpsubw    %1 %+ 3, %1 %+ 7, %1 %+ 4
    vpabsw    %1 %+ 3, %1 %+ 3
    vpaddw    %1 %+ 5, %1 %+ 7, %1 %+ 4
    vpsrlw    %1 %+ 5, %1 %+ 5, 1
    vpaddw    %1 %+ 2, %1 %+ 2, %1 %+ 3
    vpcmpgtw  %1 %+ 3, %1 %+ 0, %1 %+ 2
    vpand     %1 %+ 3, %1 %+ 3, %1 %+ 6
    vpblendvb %1 %+ 1, %1 %+ 1, %1 %+ 5, %1 %+ 3

    test      moded, 2
    jnz .end_%4
    LOAD8_AVX2 2,  [%2 + t1*2], %5
    LOAD8_AVX2 4,  [%3 + t1*2], %5
    LOAD8_AVX2 3,  [%2 + t0*2], %5
    LOAD8_AVX2 5,  [%3 + t0*2], %5
    vpaddw    %1 %+ 2, %1 %+ 2, %1 %+ 4
    vpaddw    %1 %+ 3, %1 %+ 3, %1 %+ 5
    vpsrlw    %1 %+ 2, %1 %+ 2, 1
    vpsrlw    %1 %+ 3, %1 %+ 3, 1
    vpsubw    %1 %+ 2, %1 %+ 2, %1 %+ 8
    vpsubw    %1 %+ 3, %1 %+ 3, %1 %+ 9
    vpsubw    %1 %+ 4, %1 %+ 10, %1 %+ 8
    vpsubw    %1 %+ 5, %1 %+ 10, %1 %+ 9
    vpminsw   %1 %+ 6, %1 %+ 2, %1 %+ 3
    vpmaxsw   %1 %+ 2, %1 %+ 2, %1 %+ 3
    vpmaxsw   %1 %+ 6, %1 %+ 6, %1 %+ 4
    vpminsw   %1 %+ 2, %1 %+ 2, %1 %+ 4
    vpmaxsw   %1 %+ 6, %1 %+ 6, %1 %+ 5
    vpminsw   %1 %+ 2, %1 %+ 2, %1 %+ 5
    vpxor     %1 %+ 4, %1 %+ 4, %1 %+ 4
    vpmaxsw   %1 %+ 11, %1 %+ 11, %1 %+ 2
    vpsubw    %1 %+ 4, %1 %+ 4, %1 %+ 6
    vpmaxsw   %1 %+ 11, %1 %+ 11, %1 %+ 4

.end_%4:
    vpsubw    %1 %+ 2, %1 %+ 10, %1 %+ 11
    vpaddw    %1 %+ 3, %1 %+ 10, %1 %+ 11
    vpmaxsw   %1 %+ 1, %1 %+ 1, %1 %+ 2
    vpminsw   %1 %+ 1, %1 %+ 1, %1 %+ 3
    STORE8_AVX2 %5
%endmacro

%macro FILTER_AVX2 3
    cmp wq, 16
    jl .small_%1
.loop16_%1:
    FILTER_AVX2_BODY ym, %2, %3, y%1, 16
    sub wq, 16
    jle .ret
    cmp wq, 16
    jge .adv16_%1
    add  dstq, wq
    add prevq, wq
    add  curq, wq
    add nextq, wq
    mov    wq, 16
    jmp .loop16_%1
.adv16_%1:
    add  dstq, 16
    add prevq, 16
    add  curq, 16
    add nextq, 16
    jmp .loop16_%1

.small_%1:
    cmp wq, 8
    jl .loop1_%1
.loop8_%1:
    FILTER_AVX2_BODY xm, %2, %3, x%1, 8
    sub wq, 8
    jle .ret
    add  dstq, wq
    add prevq, wq
    add  curq, wq
    add nextq, wq
    mov    wq, 8
    jmp .loop8_%1

.loop1_%1:
    FILTER_AVX2_BODY xm, %2, %3, s%1, 1
    inc  dstq
    inc prevq
    inc  curq
    inc nextq
    dec    wq
    jg .loop1_%1
%endmacro

INIT_YMM avx2
cglobal yadif_filter_line, 4, 10, 16, 0, dst, prev, cur, next, w, prefs, \
                                         mrefs, parity, mode, tmp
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
    FILTER_AVX2 1, prevq, curq
    jmp .ret

.parity0:
    FILTER_AVX2 0, curq, nextq

.ret:
    RET

%if HAVE_AVX512_EXTERNAL
%macro LOAD8_AVX512 3
%if %3 == 32
    vpmovzxbw m%1, %2
%elif %3 == 16
    vpmovzxbw ym%1, %2
%elif %3 == 8
    vpmovzxbw xm%1, %2
%else
    movzx tmpd, byte %2
    vmovd xm%1, tmpd
%endif
%endmacro

%macro STORE8_AVX512 1
%if %1 == 32
    vpmovwb   [dstq], m1
%elif %1 == 16
    vpmovwb   [dstq], ym1
%elif %1 == 8
    vpmovwb   [dstq], xm1
%else
    vmovd       tmpd, xm1
    mov       [dstq], tmpb
%endif
%endmacro

%macro FILTER8_AVX512_BODY 5
; %1: reg prefix (m, ym, or xm), %2: prev2, %3: next2, %4: label suffix, %5: width (32, 16, 8, or 1)
    LOAD8_AVX512 8,  [curq + t1], %5
    LOAD8_AVX512 9,  [curq + t0], %5
    LOAD8_AVX512 2,  [%2], %5
    LOAD8_AVX512 3,  [%3], %5
    vpaddw    %1 %+ 10, %1 %+ 2, %1 %+ 3
    vpsrlw    %1 %+ 10, %1 %+ 10, 1
    vpsubw    %1 %+ 11, %1 %+ 2, %1 %+ 3
    vpabsw    %1 %+ 11, %1 %+ 11
    vpsrlw    %1 %+ 11, %1 %+ 11, 1

    LOAD8_AVX512 3,  [prevq + t1], %5
    LOAD8_AVX512 4,  [prevq + t0], %5
    vpsubw    %1 %+ 3,  %1 %+ 3, %1 %+ 8
    vpsubw    %1 %+ 4,  %1 %+ 4, %1 %+ 9
    vpabsw    %1 %+ 3,  %1 %+ 3
    vpabsw    %1 %+ 4,  %1 %+ 4
    vpaddw    %1 %+ 3,  %1 %+ 3, %1 %+ 4
    vpsrlw    %1 %+ 3,  %1 %+ 3, 1
    vpmaxsw   %1 %+ 11, %1 %+ 11, %1 %+ 3

    LOAD8_AVX512 3,  [nextq + t1], %5
    LOAD8_AVX512 4,  [nextq + t0], %5
    vpsubw    %1 %+ 3,  %1 %+ 3, %1 %+ 8
    vpsubw    %1 %+ 4,  %1 %+ 4, %1 %+ 9
    vpabsw    %1 %+ 3,  %1 %+ 3
    vpabsw    %1 %+ 4,  %1 %+ 4
    vpaddw    %1 %+ 3,  %1 %+ 3, %1 %+ 4
    vpsrlw    %1 %+ 3,  %1 %+ 3, 1
    vpmaxsw   %1 %+ 11, %1 %+ 11, %1 %+ 3

    ; Spatial j = 0
    vpaddw    %1 %+ 1,  %1 %+ 8, %1 %+ 9
    vpsrlw    %1 %+ 1,  %1 %+ 1, 1
    vpsubw    %1 %+ 0,  %1 %+ 8, %1 %+ 9
    vpabsw    %1 %+ 0,  %1 %+ 0

    LOAD8_AVX512 12, [curq + t1 - 1], %5
    LOAD8_AVX512 15, [curq + t0 - 1], %5
    vpsubw    %1 %+ 2,  %1 %+ 12, %1 %+ 15
    vpabsw    %1 %+ 2,  %1 %+ 2
    vpaddw    %1 %+ 0,  %1 %+ 0, %1 %+ 2

    LOAD8_AVX512 14, [curq + t1 + 1], %5
    LOAD8_AVX512 13, [curq + t0 + 1], %5
    vpsubw    %1 %+ 3,  %1 %+ 14, %1 %+ 13
    vpabsw    %1 %+ 3,  %1 %+ 3
    vpaddw    %1 %+ 0,  %1 %+ 0, %1 %+ 3
    vpsubw    %1 %+ 0,  %1 %+ 0, [pw_1]

    ; j = -1 (CHECK1)
    LOAD8_AVX512 4,  [curq + t1 - 2], %5
    LOAD8_AVX512 7,  [curq + t0 + 2], %5
    vpsubw    %1 %+ 2,  %1 %+ 4, %1 %+ 9
    vpabsw    %1 %+ 2,  %1 %+ 2
    vpsubw    %1 %+ 3,  %1 %+ 12, %1 %+ 13
    vpabsw    %1 %+ 3,  %1 %+ 3
    vpaddw    %1 %+ 5,  %1 %+ 12, %1 %+ 13
    vpsrlw    %1 %+ 5,  %1 %+ 5, 1
    vpaddw    %1 %+ 2,  %1 %+ 2, %1 %+ 3
    vpsubw    %1 %+ 3,  %1 %+ 8, %1 %+ 7
    vpabsw    %1 %+ 3,  %1 %+ 3
    vpaddw    %1 %+ 2,  %1 %+ 2, %1 %+ 3
    vpcmpgtw  k1,       %1 %+ 0, %1 %+ 2
    vmovdqu16 %1 %+ 0{k1}, %1 %+ 2
    vmovdqu16 %1 %+ 1{k1}, %1 %+ 5

    ; j = -2 (CHECK2)
    LOAD8_AVX512 2,  [curq + t1 - 3], %5
    LOAD8_AVX512 3,  [curq + t0 + 3], %5
    vpsubw    %1 %+ 2,  %1 %+ 2, %1 %+ 13
    vpabsw    %1 %+ 2,  %1 %+ 2
    vpsubw    %1 %+ 3,  %1 %+ 12, %1 %+ 3
    vpabsw    %1 %+ 3,  %1 %+ 3
    vpaddw    %1 %+ 2,  %1 %+ 2, %1 %+ 3
    vpsubw    %1 %+ 3,  %1 %+ 4, %1 %+ 7
    vpabsw    %1 %+ 3,  %1 %+ 3
    vpaddw    %1 %+ 5,  %1 %+ 4, %1 %+ 7
    vpsrlw    %1 %+ 5,  %1 %+ 5, 1
    vpaddw    %1 %+ 2,  %1 %+ 2, %1 %+ 3
    vpcmpgtw  k2{k1},   %1 %+ 0, %1 %+ 2
    vmovdqu16 %1 %+ 0{k2}, %1 %+ 2
    vmovdqu16 %1 %+ 1{k2}, %1 %+ 5

    ; j = +1 (CHECK1)
    LOAD8_AVX512 4,  [curq + t0 - 2], %5
    LOAD8_AVX512 7,  [curq + t1 + 2], %5
    vpsubw    %1 %+ 2,  %1 %+ 8, %1 %+ 4
    vpabsw    %1 %+ 2,  %1 %+ 2
    vpsubw    %1 %+ 3,  %1 %+ 14, %1 %+ 15
    vpabsw    %1 %+ 3,  %1 %+ 3
    vpaddw    %1 %+ 5,  %1 %+ 14, %1 %+ 15
    vpsrlw    %1 %+ 5,  %1 %+ 5, 1
    vpaddw    %1 %+ 2,  %1 %+ 2, %1 %+ 3
    vpsubw    %1 %+ 3,  %1 %+ 7, %1 %+ 9
    vpabsw    %1 %+ 3,  %1 %+ 3
    vpaddw    %1 %+ 2,  %1 %+ 2, %1 %+ 3
    vpcmpgtw  k1,       %1 %+ 0, %1 %+ 2
    vmovdqu16 %1 %+ 0{k1}, %1 %+ 2
    vmovdqu16 %1 %+ 1{k1}, %1 %+ 5

    ; j = +2 (CHECK2)
    LOAD8_AVX512 2,  [curq + t0 - 3], %5
    LOAD8_AVX512 3,  [curq + t1 + 3], %5
    vpsubw    %1 %+ 2,  %1 %+ 14, %1 %+ 2
    vpabsw    %1 %+ 2,  %1 %+ 2
    vpsubw    %1 %+ 3,  %1 %+ 3, %1 %+ 15
    vpabsw    %1 %+ 3,  %1 %+ 3
    vpaddw    %1 %+ 2,  %1 %+ 2, %1 %+ 3
    vpsubw    %1 %+ 3,  %1 %+ 7, %1 %+ 4
    vpabsw    %1 %+ 3,  %1 %+ 3
    vpaddw    %1 %+ 5,  %1 %+ 7, %1 %+ 4
    vpsrlw    %1 %+ 5,  %1 %+ 5, 1
    vpaddw    %1 %+ 2,  %1 %+ 2, %1 %+ 3
    vpcmpgtw  k2{k1},   %1 %+ 0, %1 %+ 2
    vmovdqu16 %1 %+ 1{k2}, %1 %+ 5

    test      moded, 2
    jnz .end_%4
    LOAD8_AVX512 2,  [%2 + t1*2], %5
    LOAD8_AVX512 4,  [%3 + t1*2], %5
    LOAD8_AVX512 3,  [%2 + t0*2], %5
    LOAD8_AVX512 5,  [%3 + t0*2], %5
    vpaddw    %1 %+ 2,  %1 %+ 2, %1 %+ 4
    vpaddw    %1 %+ 3,  %1 %+ 3, %1 %+ 5
    vpsrlw    %1 %+ 2,  %1 %+ 2, 1
    vpsrlw    %1 %+ 3,  %1 %+ 3, 1
    vpsubw    %1 %+ 2,  %1 %+ 2, %1 %+ 8
    vpsubw    %1 %+ 3,  %1 %+ 3, %1 %+ 9
    vpsubw    %1 %+ 4,  %1 %+ 10, %1 %+ 8
    vpsubw    %1 %+ 5,  %1 %+ 10, %1 %+ 9
    vpminsw   %1 %+ 6,  %1 %+ 2, %1 %+ 3
    vpmaxsw   %1 %+ 2,  %1 %+ 2, %1 %+ 3
    vpmaxsw   %1 %+ 6,  %1 %+ 6, %1 %+ 4
    vpminsw   %1 %+ 2,  %1 %+ 2, %1 %+ 4
    vpmaxsw   %1 %+ 6,  %1 %+ 6, %1 %+ 5
    vpminsw   %1 %+ 2,  %1 %+ 2, %1 %+ 5
    vpxord    %1 %+ 4,  %1 %+ 4, %1 %+ 4
    vpmaxsw   %1 %+ 11, %1 %+ 11, %1 %+ 2
    vpsubw    %1 %+ 4,  %1 %+ 4, %1 %+ 6
    vpmaxsw   %1 %+ 11, %1 %+ 11, %1 %+ 4

.end_%4:
    vpsubw    %1 %+ 2,  %1 %+ 10, %1 %+ 11
    vpaddw    %1 %+ 3,  %1 %+ 10, %1 %+ 11
    vpmaxsw   %1 %+ 1,  %1 %+ 1, %1 %+ 2
    vpminsw   %1 %+ 1,  %1 %+ 1, %1 %+ 3
    STORE8_AVX512 %5
%endmacro

%macro FILTER8_AVX512 3
    cmp wq, 32
    jl .lt32_%1
.loop32_%1:
    FILTER8_AVX512_BODY m, %2, %3, z%1, 32
    sub wq, 32
    jle .ret
    cmp wq, 32
    jge .adv32_%1
    add  dstq, wq
    add prevq, wq
    add  curq, wq
    add nextq, wq
    mov    wq, 32
    jmp .loop32_%1
.adv32_%1:
    add  dstq, 32
    add prevq, 32
    add  curq, 32
    add nextq, 32
    jmp .loop32_%1

.lt32_%1:
    cmp wq, 16
    jl .lt16_%1
.loop16_%1:
    FILTER8_AVX512_BODY ym, %2, %3, y%1, 16
    sub wq, 16
    jle .ret
    add  dstq, wq
    add prevq, wq
    add  curq, wq
    add nextq, wq
    mov    wq, 16
    jmp .loop16_%1

.lt16_%1:
    cmp wq, 8
    jl .loop1_%1
.loop8_%1:
    FILTER8_AVX512_BODY xm, %2, %3, x%1, 8
    sub wq, 8
    jle .ret
    add  dstq, wq
    add prevq, wq
    add  curq, wq
    add nextq, wq
    mov    wq, 8
    jmp .loop8_%1

.loop1_%1:
    FILTER8_AVX512_BODY xm, %2, %3, s%1, 1
    inc  dstq
    inc prevq
    inc  curq
    inc nextq
    dec    wq
    jg .loop1_%1
%endmacro

INIT_ZMM avx512
cglobal yadif_filter_line, 4, 10, 16, 0, dst, prev, cur, next, w, prefs, \
                                         mrefs, parity, mode, tmp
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
    FILTER8_AVX512 1, prevq, curq
    jmp .ret

.parity0:
    FILTER8_AVX512 0, curq, nextq

.ret:
    RET
%endif
%endif
