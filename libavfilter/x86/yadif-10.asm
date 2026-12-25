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

pw_1: times 32 dw 1

SECTION .text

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
    mova      m4, m2
    psubusw   m2, m3
    psubusw   m3, m4
    PMAXUW    m2, m3
    mova      m3, m2
    mova      m4, m2
    psrldq    m3, 2
    psrldq    m4, 4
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

; %macro CHECK2 0
;     paddw   m6, [pw_1]
;     psllw   m6, 14
;     paddsw  m2, m6
;     mova    m3, m0
;     pcmpgtw m3, m2
;     pminsw  m0, m2
;     pand    m5, m3
;     pandn   m3, m1
;     por     m3, m5
;     mova    m1, m3
; %endmacro

; This version of CHECK2 is required for 14-bit samples.  The left-shift trick
; in the old code is not large enough to correctly select pixels or scores.

%macro CHECK2 0
    mova    m3, m0
    pcmpgtw m0, m2
    pand    m0, m6
    mova    m6, m0
    pand    m5, m6
    pand    m2, m0
    pandn   m6, m1
    pandn   m0, m3
    por     m6, m5
    por     m0, m2
    mova    m1, m6
%endmacro

%macro LOAD 2
    movu      %1, %2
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
    ABS2         m3, m4, m5, m6
    paddw        m3, m4
    psrlw        m2, 1
    psrlw        m3, 1
    pmaxsw       m2, m3
    LOAD         m3, [nextq+t1]
    LOAD         m4, [nextq+t0]
    psubw        m3, m0
    psubw        m4, m1
    ABS2         m3, m4, m5, m6
    paddw        m3, m4
    psrlw        m3, 1
    pmaxsw       m2, m3
    mova   [rsp+48], m2

    paddw        m1, m0
    paddw        m0, m0
    psubw        m0, m1
    psrlw        m1, 1
    ABS1         m0, m2

    movu         m2, [curq+t1-1*2]
    movu         m3, [curq+t0-1*2]
    mova         m4, m2
    psubusw      m2, m3
    psubusw      m3, m4
    PMAXUW       m2, m3
    mova         m3, m2
    psrldq       m3, 4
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

    movu     [dstq], m1
    add        dstq, mmsize-4
    add       prevq, mmsize-4
    add        curq, mmsize-4
    add       nextq, mmsize-4
    sub   DWORD r4m, mmsize/2-2
    jg .loop%1
%endmacro

%macro YADIF 0
%if ARCH_X86_32
cglobal yadif_filter_line_10bit, 4, 6, 8, 80, dst, prev, cur, next, w, \
                                              prefs, mrefs, parity, mode
%else
cglobal yadif_filter_line_10bit, 4, 7, 8, 80, dst, prev, cur, next, w, \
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

INIT_XMM ssse3
YADIF
INIT_XMM sse2
YADIF

%if ARCH_X86_64 && HAVE_AVX2_EXTERNAL

%macro LOAD10_AVX2 3
%if %3 == 16
    vmovdqu ym%1, %2
%elif %3 == 8
    vmovdqu xm%1, %2
%else
    movzx tmpd, word %2
    vmovd xm%1, tmpd
%endif
%endmacro

%macro STORE10_AVX2 1
%if %1 == 16
    vmovdqu [dstq], ym1
%elif %1 == 8
    vmovdqu [dstq], xm1
%else
    vmovd     tmpd, xm1
    mov     [dstq], tmpw
%endif
%endmacro

%macro FILTER10_AVX2_BODY 5
; %1: reg prefix (m or xm), %2: prev2, %3: next2, %4: label suffix, %5: width (16, 8, or 1)
    LOAD10_AVX2 8,  [curq + t1], %5
    LOAD10_AVX2 9,  [curq + t0], %5
    LOAD10_AVX2 2,  [%2], %5
    LOAD10_AVX2 3,  [%3], %5
    vpaddw    %1 %+ 10, %1 %+ 2, %1 %+ 3
    vpsrlw    %1 %+ 10, %1 %+ 10, 1
    vpsubw    %1 %+ 11, %1 %+ 2, %1 %+ 3
    vpabsw    %1 %+ 11, %1 %+ 11
    vpsrlw    %1 %+ 11, %1 %+ 11, 1

    LOAD10_AVX2 3,  [prevq + t1], %5
    LOAD10_AVX2 4,  [prevq + t0], %5
    vpsubw    %1 %+ 3, %1 %+ 3, %1 %+ 8
    vpsubw    %1 %+ 4, %1 %+ 4, %1 %+ 9
    vpabsw    %1 %+ 3, %1 %+ 3
    vpabsw    %1 %+ 4, %1 %+ 4
    vpaddw    %1 %+ 3, %1 %+ 3, %1 %+ 4
    vpsrlw    %1 %+ 3, %1 %+ 3, 1
    vpmaxsw   %1 %+ 11, %1 %+ 11, %1 %+ 3

    LOAD10_AVX2 3,  [nextq + t1], %5
    LOAD10_AVX2 4,  [nextq + t0], %5
    vpsubw    %1 %+ 3, %1 %+ 3, %1 %+ 8
    vpsubw    %1 %+ 4, %1 %+ 4, %1 %+ 9
    vpabsw    %1 %+ 3, %1 %+ 3
    vpabsw    %1 %+ 4, %1 %+ 4
    vpaddw    %1 %+ 3, %1 %+ 3, %1 %+ 4
    vpsrlw    %1 %+ 3, %1 %+ 3, 1
    vpmaxsw   %1 %+ 11, %1 %+ 11, %1 %+ 3

    ; Spatial j = 0 (keep score shifted by +1 -> unsigned [0, 49149], overflow-free up to 14-bit!)
    vpaddw    %1 %+ 1, %1 %+ 8, %1 %+ 9
    vpsrlw    %1 %+ 1, %1 %+ 1, 1
    vpsubw    %1 %+ 0, %1 %+ 8, %1 %+ 9
    vpabsw    %1 %+ 0, %1 %+ 0

    LOAD10_AVX2 12, [curq + t1 - 2], %5
    LOAD10_AVX2 15, [curq + t0 - 2], %5
    vpsubw    %1 %+ 2, %1 %+ 12, %1 %+ 15
    vpabsw    %1 %+ 2, %1 %+ 2
    vpaddw    %1 %+ 0, %1 %+ 0, %1 %+ 2

    LOAD10_AVX2 14, [curq + t1 + 2], %5
    LOAD10_AVX2 13, [curq + t0 + 2], %5
    vpsubw    %1 %+ 3, %1 %+ 14, %1 %+ 13
    vpabsw    %1 %+ 3, %1 %+ 3
    vpaddw    %1 %+ 0, %1 %+ 0, %1 %+ 3

    ; j = -1 (unsigned CHECK1: update iff score+1 < spatial_score+1)
    LOAD10_AVX2 4,  [curq + t1 - 4], %5
    LOAD10_AVX2 7,  [curq + t0 + 4], %5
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
    vpaddw    %1 %+ 2, %1 %+ 2, [pw_1]
    vpminuw   %1 %+ 3, %1 %+ 0, %1 %+ 2
    vpcmpeqw  %1 %+ 6, %1 %+ 3, %1 %+ 0
    vmovdqa   %1 %+ 0, %1 %+ 3
    vpblendvb %1 %+ 1, %1 %+ 5, %1 %+ 1, %1 %+ 6

    ; j = -2 (unsigned CHECK2: update iff j=-1 updated (m6==0) AND score+1 < best+1)
    LOAD10_AVX2 2,  [curq + t1 - 6], %5
    LOAD10_AVX2 3,  [curq + t0 + 6], %5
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
    vpaddw    %1 %+ 2, %1 %+ 2, [pw_1]
    vpminuw   %1 %+ 3, %1 %+ 0, %1 %+ 2
    vpcmpeqw  %1 %+ 2, %1 %+ 3, %1 %+ 0
    vpor      %1 %+ 2, %1 %+ 2, %1 %+ 6
    vpblendvb %1 %+ 0, %1 %+ 3, %1 %+ 0, %1 %+ 2
    vpblendvb %1 %+ 1, %1 %+ 5, %1 %+ 1, %1 %+ 2

    ; j = +1 (unsigned CHECK1)
    LOAD10_AVX2 4,  [curq + t0 - 4], %5
    LOAD10_AVX2 7,  [curq + t1 + 4], %5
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
    vpaddw    %1 %+ 2, %1 %+ 2, [pw_1]
    vpminuw   %1 %+ 3, %1 %+ 0, %1 %+ 2
    vpcmpeqw  %1 %+ 6, %1 %+ 3, %1 %+ 0
    vmovdqa   %1 %+ 0, %1 %+ 3
    vpblendvb %1 %+ 1, %1 %+ 5, %1 %+ 1, %1 %+ 6

    ; j = +2 (unsigned CHECK2)
    LOAD10_AVX2 2,  [curq + t0 - 6], %5
    LOAD10_AVX2 3,  [curq + t1 + 6], %5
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
    vpaddw    %1 %+ 2, %1 %+ 2, [pw_1]
    vpminuw   %1 %+ 3, %1 %+ 0, %1 %+ 2
    vpcmpeqw  %1 %+ 2, %1 %+ 3, %1 %+ 0
    vpor      %1 %+ 2, %1 %+ 2, %1 %+ 6
    vpblendvb %1 %+ 1, %1 %+ 5, %1 %+ 1, %1 %+ 2

    test      moded, 2
    jnz .end_%4
    LOAD10_AVX2 2,  [%2 + t1*2], %5
    LOAD10_AVX2 4,  [%3 + t1*2], %5
    LOAD10_AVX2 3,  [%2 + t0*2], %5
    LOAD10_AVX2 5,  [%3 + t0*2], %5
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
    STORE10_AVX2 %5
%endmacro

%macro FILTER10_AVX2 3
    cmp wq, 16
    jl .small_%1
.loop16_%1:
    FILTER10_AVX2_BODY ym, %2, %3, y%1, 16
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

.small_%1:
    cmp wq, 8
    jl .loop1_%1
.loop8_%1:
    FILTER10_AVX2_BODY xm, %2, %3, x%1, 8
    sub wq, 8
    jle .ret
    lea  dstq, [dstq  + wq*2]
    lea prevq, [prevq + wq*2]
    lea  curq, [curq  + wq*2]
    lea nextq, [nextq + wq*2]
    mov    wq, 8
    jmp .loop8_%1

.loop1_%1:
    FILTER10_AVX2_BODY xm, %2, %3, s%1, 1
    add  dstq, 2
    add prevq, 2
    add  curq, 2
    add nextq, 2
    dec    wq
    jg .loop1_%1
%endmacro

INIT_YMM avx2
cglobal yadif_filter_line_10bit, 4, 10, 16, 0, dst, prev, cur, next, w, \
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
    FILTER10_AVX2 1, prevq, curq
    jmp .ret

.parity0:
    FILTER10_AVX2 0, curq, nextq

.ret:
    RET

%if HAVE_AVX512_EXTERNAL
%macro LOAD10_AVX512 3
%if %3 == 32
    vmovdqu16 m%1, %2
%elif %3 == 16
    vmovdqu16 ym%1, %2
%elif %3 == 8
    vmovdqu16 xm%1, %2
%else
    movzx tmpd, word %2
    vmovd xm%1, tmpd
%endif
%endmacro

%macro STORE10_AVX512 1
%if %1 == 32
    vmovdqu16 [dstq], m1
%elif %1 == 16
    vmovdqu16 [dstq], ym1
%elif %1 == 8
    vmovdqu16 [dstq], xm1
%else
    vmovd       tmpd, xm1
    mov       [dstq], tmpw
%endif
%endmacro

%macro FILTER10_AVX512_BODY 5
; %1: reg prefix (m, ym, or xm), %2: prev2, %3: next2, %4: label suffix, %5: width (32, 16, 8, or 1)
    LOAD10_AVX512 8,  [curq + t1], %5
    LOAD10_AVX512 9,  [curq + t0], %5
    LOAD10_AVX512 2,  [%2], %5
    LOAD10_AVX512 3,  [%3], %5
    vpaddw    %1 %+ 10, %1 %+ 2, %1 %+ 3
    vpsrlw    %1 %+ 10, %1 %+ 10, 1
    vpsubw    %1 %+ 11, %1 %+ 2, %1 %+ 3
    vpabsw    %1 %+ 11, %1 %+ 11
    vpsrlw    %1 %+ 11, %1 %+ 11, 1

    LOAD10_AVX512 3,  [prevq + t1], %5
    LOAD10_AVX512 4,  [prevq + t0], %5
    vpsubw    %1 %+ 3,  %1 %+ 3, %1 %+ 8
    vpsubw    %1 %+ 4,  %1 %+ 4, %1 %+ 9
    vpabsw    %1 %+ 3,  %1 %+ 3
    vpabsw    %1 %+ 4,  %1 %+ 4
    vpaddw    %1 %+ 3,  %1 %+ 3, %1 %+ 4
    vpsrlw    %1 %+ 3,  %1 %+ 3, 1
    vpmaxsw   %1 %+ 11, %1 %+ 11, %1 %+ 3

    LOAD10_AVX512 3,  [nextq + t1], %5
    LOAD10_AVX512 4,  [nextq + t0], %5
    vpsubw    %1 %+ 3,  %1 %+ 3, %1 %+ 8
    vpsubw    %1 %+ 4,  %1 %+ 4, %1 %+ 9
    vpabsw    %1 %+ 3,  %1 %+ 3
    vpabsw    %1 %+ 4,  %1 %+ 4
    vpaddw    %1 %+ 3,  %1 %+ 3, %1 %+ 4
    vpsrlw    %1 %+ 3,  %1 %+ 3, 1
    vpmaxsw   %1 %+ 11, %1 %+ 11, %1 %+ 3

    ; Spatial j = 0 (unsigned score shifted by +1 -> overflow-free up to 14-bit)
    vpaddw    %1 %+ 1,  %1 %+ 8, %1 %+ 9
    vpsrlw    %1 %+ 1,  %1 %+ 1, 1
    vpsubw    %1 %+ 0,  %1 %+ 8, %1 %+ 9
    vpabsw    %1 %+ 0,  %1 %+ 0

    LOAD10_AVX512 12, [curq + t1 - 2], %5
    LOAD10_AVX512 15, [curq + t0 - 2], %5
    vpsubw    %1 %+ 2,  %1 %+ 12, %1 %+ 15
    vpabsw    %1 %+ 2,  %1 %+ 2
    vpaddw    %1 %+ 0,  %1 %+ 0, %1 %+ 2

    LOAD10_AVX512 14, [curq + t1 + 2], %5
    LOAD10_AVX512 13, [curq + t0 + 2], %5
    vpsubw    %1 %+ 3,  %1 %+ 14, %1 %+ 13
    vpabsw    %1 %+ 3,  %1 %+ 3
    vpaddw    %1 %+ 0,  %1 %+ 0, %1 %+ 3

    ; j = -1 (unsigned CHECK1: k1 = (m2 < m0))
    LOAD10_AVX512 4,  [curq + t1 - 4], %5
    LOAD10_AVX512 7,  [curq + t0 + 4], %5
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
    vpaddw    %1 %+ 2,  %1 %+ 2, [pw_1]
    vpcmpuw   k1,       %1 %+ 2, %1 %+ 0, 1
    vmovdqu16 %1 %+ 0{k1}, %1 %+ 2
    vmovdqu16 %1 %+ 1{k1}, %1 %+ 5

    ; j = -2 (unsigned CHECK2: k2 = k1 & (m2 < m0))
    LOAD10_AVX512 2,  [curq + t1 - 6], %5
    LOAD10_AVX512 3,  [curq + t0 + 6], %5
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
    vpaddw    %1 %+ 2,  %1 %+ 2, [pw_1]
    vpcmpuw   k2{k1},   %1 %+ 2, %1 %+ 0, 1
    vmovdqu16 %1 %+ 0{k2}, %1 %+ 2
    vmovdqu16 %1 %+ 1{k2}, %1 %+ 5

    ; j = +1 (unsigned CHECK1)
    LOAD10_AVX512 4,  [curq + t0 - 4], %5
    LOAD10_AVX512 7,  [curq + t1 + 4], %5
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
    vpaddw    %1 %+ 2,  %1 %+ 2, [pw_1]
    vpcmpuw   k1,       %1 %+ 2, %1 %+ 0, 1
    vmovdqu16 %1 %+ 0{k1}, %1 %+ 2
    vmovdqu16 %1 %+ 1{k1}, %1 %+ 5

    ; j = +2 (unsigned CHECK2)
    LOAD10_AVX512 2,  [curq + t0 - 6], %5
    LOAD10_AVX512 3,  [curq + t1 + 6], %5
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
    vpaddw    %1 %+ 2,  %1 %+ 2, [pw_1]
    vpcmpuw   k2{k1},   %1 %+ 2, %1 %+ 0, 1
    vmovdqu16 %1 %+ 1{k2}, %1 %+ 5

    test      moded, 2
    jnz .end_%4
    LOAD10_AVX512 2,  [%2 + t1*2], %5
    LOAD10_AVX512 4,  [%3 + t1*2], %5
    LOAD10_AVX512 3,  [%2 + t0*2], %5
    LOAD10_AVX512 5,  [%3 + t0*2], %5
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
    STORE10_AVX512 %5
%endmacro

%macro FILTER10_AVX512 3
    cmp wq, 32
    jl .lt32_%1
.loop32_%1:
    FILTER10_AVX512_BODY m, %2, %3, z%1, 32
    sub wq, 32
    jle .ret
    cmp wq, 32
    jge .adv32_%1
    lea  dstq, [dstq  + wq*2]
    lea prevq, [prevq + wq*2]
    lea  curq, [curq  + wq*2]
    lea nextq, [nextq + wq*2]
    mov    wq, 32
    jmp .loop32_%1
.adv32_%1:
    add  dstq, 64
    add prevq, 64
    add  curq, 64
    add nextq, 64
    jmp .loop32_%1

.lt32_%1:
    cmp wq, 16
    jl .lt16_%1
.loop16_%1:
    FILTER10_AVX512_BODY ym, %2, %3, y%1, 16
    sub wq, 16
    jle .ret
    lea  dstq, [dstq  + wq*2]
    lea prevq, [prevq + wq*2]
    lea  curq, [curq  + wq*2]
    lea nextq, [nextq + wq*2]
    mov    wq, 16
    jmp .loop16_%1

.lt16_%1:
    cmp wq, 8
    jl .loop1_%1
.loop8_%1:
    FILTER10_AVX512_BODY xm, %2, %3, x%1, 8
    sub wq, 8
    jle .ret
    lea  dstq, [dstq  + wq*2]
    lea prevq, [prevq + wq*2]
    lea  curq, [curq  + wq*2]
    lea nextq, [nextq + wq*2]
    mov    wq, 8
    jmp .loop8_%1

.loop1_%1:
    FILTER10_AVX512_BODY xm, %2, %3, s%1, 1
    add  dstq, 2
    add prevq, 2
    add  curq, 2
    add nextq, 2
    dec    wq
    jg .loop1_%1
%endmacro

INIT_ZMM avx512
cglobal yadif_filter_line_10bit, 4, 10, 16, 0, dst, prev, cur, next, w, \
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
    FILTER10_AVX512 1, prevq, curq
    jmp .ret

.parity0:
    FILTER10_AVX512 0, curq, nextq

.ret:
    RET
%endif
%endif
