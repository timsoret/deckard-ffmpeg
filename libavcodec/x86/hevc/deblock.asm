;*****************************************************************************
;* SSE2-optimized HEVC deblocking code
;*****************************************************************************
;* Copyright (C) 2013 VTT
;*
;* Authors: Seppo Tomperi <seppo.tomperi@vtt.fi>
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

SECTION_RODATA 32

cextern pw_1
cextern pw_2
cextern pw_4
cextern pw_8
cextern pw_1023
cextern pw_4095
cextern pw_m1
%define pw_pixel_max_10 pw_1023
%define pw_pixel_max_12 pw_4095
pb_line0_shuf:   times 2 db 0,1, 0,1, 0,1, 0,1, 8,9, 8,9, 8,9, 8,9
pb_line3_shuf:   times 2 db 6,7, 6,7, 6,7, 6,7, 14,15, 14,15, 14,15, 14,15
pb_tc_shuf:      db 0,1, 0,1, 0,1, 0,1, 4,5, 4,5, 4,5, 4,5
pw_m2:           times 8 dw -2
pd_1:            times 4 dd  1

SECTION .text
INIT_XMM sse2

; in: 8 rows of 4 bytes in %4..%11
; out: 4 rows of 8 words in m0..m3
%macro TRANSPOSE4x8B_LOAD 8
    movd             m0, %1
    movd             m2, %2
    movd             m1, %3
    movd             m3, %4

    punpcklbw        m0, m2
    punpcklbw        m1, m3
    punpcklwd        m0, m1

    movd             m4, %5
    movd             m6, %6
    movd             m5, %7
    movd             m3, %8

    punpcklbw        m4, m6
    punpcklbw        m5, m3
    punpcklwd        m4, m5

    punpckhdq        m2, m0, m4
    punpckldq        m0, m4

    pxor             m5, m5
    punpckhbw        m1, m0, m5
    punpcklbw        m0, m5
    punpckhbw        m3, m2, m5
    punpcklbw        m2, m5
%endmacro

; in: 4 rows of 8 words in m0..m3
; out: 8 rows of 4 bytes in %1..%8
%macro TRANSPOSE8x4B_STORE 8
    packuswb         m0, m2
    packuswb         m1, m3
    SBUTTERFLY bw, 0, 1, 2
    SBUTTERFLY wd, 0, 1, 2

    movd             %1, m0
    pshufd           m0, m0, 0x39
    movd             %2, m0
    pshufd           m0, m0, 0x39
    movd             %3, m0
    pshufd           m0, m0, 0x39
    movd             %4, m0

    movd             %5, m1
    pshufd           m1, m1, 0x39
    movd             %6, m1
    pshufd           m1, m1, 0x39
    movd             %7, m1
    pshufd           m1, m1, 0x39
    movd             %8, m1
%endmacro

; in: 8 rows of 4 words in %4..%11
; out: 4 rows of 8 words in m0..m3
%macro TRANSPOSE4x8W_LOAD 8
    movq             m0, %1
    movq             m2, %2
    movq             m1, %3
    movq             m3, %4

    punpcklwd        m0, m2
    punpcklwd        m1, m3
    punpckhdq        m2, m0, m1
    punpckldq        m0, m1

    movq             m4, %5
    movq             m6, %6
    movq             m5, %7
    movq             m3, %8

    punpcklwd        m4, m6
    punpcklwd        m5, m3
    punpckhdq        m6, m4, m5
    punpckldq        m4, m5

    punpckhqdq       m1, m0, m4
    punpcklqdq       m0, m4
    punpckhqdq       m3, m2, m6
    punpcklqdq       m2, m6

%endmacro

; in: 4 rows of 8 words in m0..m3
; out: 8 rows of 4 words in %1..%8
%macro TRANSPOSE8x4W_STORE 9
    TRANSPOSE4x4W     0, 1, 2, 3, 4

    pxor             m5, m5; zeros reg
    CLIPW            m0, m5, %9
    CLIPW            m1, m5, %9
    CLIPW            m2, m5, %9
    CLIPW            m3, m5, %9

    movq             %1, m0
    movhps           %2, m0
    movq             %3, m1
    movhps           %4, m1
    movq             %5, m2
    movhps           %6, m2
    movq             %7, m3
    movhps           %8, m3
%endmacro

; in: 8 rows of 8 bytes in %1..%8
; out: 8 rows of 8 words in m0..m7
%macro TRANSPOSE8x8B_LOAD 8
    movq             m7, %1
    movq             m2, %2
    movq             m1, %3
    movq             m3, %4

    punpcklbw        m7, m2
    punpcklbw        m1, m3
    punpcklwd        m3, m7, m1
    punpckhwd        m7, m1

    movq             m4, %5
    movq             m6, %6
    movq             m5, %7
    movq            m15, %8

    punpcklbw        m4, m6
    punpcklbw        m5, m15
    punpcklwd        m9, m4, m5
    punpckhwd        m4, m5

    punpckldq        m1, m3, m9;  0, 1
    punpckhdq        m3, m9;  2, 3

    punpckldq        m5, m7, m4;  4, 5
    punpckhdq        m7, m4;  6, 7

    pxor            m13, m13

    punpcklbw        m0, m1, m13; 0 in 16 bit
    punpckhbw        m1, m13; 1 in 16 bit

    punpcklbw        m2, m3, m13; 2
    punpckhbw        m3, m13; 3

    punpcklbw        m4, m5, m13; 4
    punpckhbw        m5, m13; 5

    punpcklbw        m6, m7, m13; 6
    punpckhbw        m7, m13; 7
%endmacro


; in: 8 rows of 8 words in m0..m8
; out: 8 rows of 8 bytes in %1..%8
%macro TRANSPOSE8x8B_STORE 8
    packuswb         m0, m4
    packuswb         m1, m5
    packuswb         m2, m6
    packuswb         m3, m7
    TRANSPOSE2x4x4B   0, 1, 2, 3, 4

    movq             %1, m0
    movhps           %2, m0
    movq             %3, m1
    movhps           %4, m1
    movq             %5, m2
    movhps           %6, m2
    movq             %7, m3
    movhps           %8, m3
%endmacro

; in: 8 rows of 8 words in %1..%8
; out: 8 rows of 8 words in m0..m7
%macro TRANSPOSE8x8W_LOAD 8
    movdqu           m0, %1
    movdqu           m1, %2
    movdqu           m2, %3
    movdqu           m3, %4
    movdqu           m4, %5
    movdqu           m5, %6
    movdqu           m6, %7
    movdqu           m7, %8
    TRANSPOSE8x8W     0, 1, 2, 3, 4, 5, 6, 7, 8
%endmacro

; in: 8 rows of 8 words in m0..m8
; out: 8 rows of 8 words in %1..%8
%macro TRANSPOSE8x8W_STORE 9
    TRANSPOSE8x8W     0, 1, 2, 3, 4, 5, 6, 7, 8

    pxor             m8, m8
    CLIPW            m0, m8, %9
    CLIPW            m1, m8, %9
    CLIPW            m2, m8, %9
    CLIPW            m3, m8, %9
    CLIPW            m4, m8, %9
    CLIPW            m5, m8, %9
    CLIPW            m6, m8, %9
    CLIPW            m7, m8, %9

    movdqu           %1, m0
    movdqu           %2, m1
    movdqu           %3, m2
    movdqu           %4, m3
    movdqu           %5, m4
    movdqu           %6, m5
    movdqu           %7, m6
    movdqu           %8, m7
%endmacro


; in: %2 clobbered
; out: %1
; mask in m11
; clobbers m10
%macro MASKED_COPY 2
    pand             %2, m11 ; and mask
    pandn           m10, m11, %1; and -mask
    por              %1, %2, m10
%endmacro

; in: %2 clobbered
; out: %1
; mask in %3, will be clobbered
%macro MASKED_COPY2 3
    pand             %2, %3 ; and mask
    pandn            %3, %1; and -mask
    por              %1, %2, %3
%endmacro

ALIGN 16
; input in m0 ... m3 and tcs in r2. Output in m1 and m2
%macro CHROMA_DEBLOCK_BODY 1
    psubw            m4, m2, m1; q0 - p0
    psubw            m5, m0, m3; p1 - q1
    psllw            m4, 2; << 2
    paddw            m5, m4;

    ;tc calculations
    movq             m6, [tcq]; tc0
    punpcklwd        m6, m6
    pshufd           m6, m6, 0xA0; tc0, tc1
%if cpuflag(ssse3)
    psignw           m4, m6, [pw_m1]; -tc0, -tc1
%else
    pmullw           m4, m6, [pw_m1]; -tc0, -tc1
%endif
    ;end tc calculations

    paddw            m5, [pw_4]; +4
    psraw            m5, 3; >> 3

%if %1 > 8
    psllw            m4, %1-8; << (BIT_DEPTH - 8)
    psllw            m6, %1-8; << (BIT_DEPTH - 8)
%endif
    pmaxsw           m5, m4
    pminsw           m5, m6
    paddw            m1, m5; p0 + delta0
    psubw            m2, m5; q0 - delta0
%endmacro

; input in m0 ... m7, beta in r2 tcs in r3. Output in m1...m6
%macro LUMA_DEBLOCK_BODY 2
    psllw            m9, m2, 1; *2
    psubw           m10, m1, m9
    paddw           m10, m3
    ABS1            m10, m11 ; 0dp0, 0dp3 , 1dp0, 1dp3

    psllw            m9, m5, 1; *2
    psubw           m11, m6, m9
    paddw           m11, m4
    ABS1            m11, m13 ; 0dq0, 0dq3 , 1dq0, 1dq3

    ;beta calculations
%if %1 > 8
    shl             betaq, %1 - 8
%endif
    movd            m13, betad
    SPLATW          m13, m13, 0
    ;end beta calculations

    paddw            m9, m10, m11;   0d0, 0d3  ,  1d0, 1d3

    pshufhw         m14, m9, 0x0f ;0b00001111;  0d3 0d3 0d0 0d0 in high
    pshuflw         m14, m14, 0x0f ;0b00001111;  1d3 1d3 1d0 1d0 in low

    pshufhw          m9, m9, 0xf0 ;0b11110000; 0d0 0d0 0d3 0d3
    pshuflw          m9, m9, 0xf0 ;0b11110000; 1d0 1d0 1d3 1d3

    paddw           m14, m9; 0d0+0d3, 1d0+1d3

    ;compare
    pcmpgtw         m15, m13, m14
    movmskps        r10, m15 ;filtering mask 0d0 + 0d3 < beta0 (bit 2 or 3) , 1d0 + 1d3 < beta1 (bit 0 or 1)
    test           r10d, r10d
    je              .bypassluma

    ;weak / strong decision compare to beta_2
    psraw           m15, m13, 2;   beta >> 2
    psllw            m8, m9, 1;
    pcmpgtw         m15, m8; (d0 << 1) < beta_2, (d3 << 1) < beta_2
    movmskps        r6, m15;
    ;end weak / strong decision

    ; weak filter nd_p/q calculation
    psrlq            m8, m10, 48
    paddw            m8, m10
    pshufd           m8, m8, 0x8
    movq            r7q, m8

    psrlq            m8, m11, 48
    paddw            m8, m11
    pshufd           m8, m8, 0x8
    movq            r8q, m8
    ; end calc for weak filter

    ; filtering mask
    mov              r9, r10
    shr             r9d, 3
    movd            m15, r9d
    and            r10d, 1
    movd            m11, r10d
    shufps          m11, m15, 0
    shl             r9d, 1
    or             r10d, r9d

    pcmpeqd         m11, [pd_1]; filtering mask

    ;decide between strong and weak filtering
    ;tc25 calculations
    mov             r9d, [tcq];
%if %1 > 8
    shl             r9d, %1 - 8
%endif
    movd             m9, r9d; tc0
    mov             r3d, [tcq+4];
%if %1 > 8
    shl             r3d, %1 - 8
%endif
    add             r9d, r3d; tc0 + tc1
    jz             .bypassluma
    movd             m8, r3d; tc1
    punpcklwd        m9, m9
    punpcklwd        m8, m8
    shufps           m9, m8, 0; tc0, tc1
    psllw            m8, m9, 2; tc << 2
    pavgw            m8, m9; tc25 = ((tc * 5 + 1) >> 1)
    ;end tc25 calculations

    ;----beta_3 comparison-----
    psubw           m12, m0, m3;      p3 - p0
    ABS1            m12, m14; abs(p3 - p0)

    psubw           m15, m7, m4;      q3 - q0
    ABS1            m15, m14; abs(q3 - q0)

    paddw           m12, m15; abs(p3 - p0) + abs(q3 - q0)

    pshufhw         m12, m12, 0xf0 ;0b11110000;
    pshuflw         m12, m12, 0xf0 ;0b11110000;

    psraw           m13, 3; beta >> 3
    pcmpgtw         m13, m12;
    movmskps        r9d, m13;
    and             r6d, r9d; strong mask , beta_2 and beta_3 comparisons
    ;----beta_3 comparison end-----
    ;----tc25 comparison---
    psubw           m12, m3, m4;      p0 - q0
    ABS1            m12, m14; abs(p0 - q0)

    pshufhw         m12, m12, 0xf0 ;0b11110000;
    pshuflw         m12, m12, 0xf0 ;0b11110000;

    pcmpgtw          m8, m12; tc25 comparisons
    movmskps        r9d, m8;
    and             r6d, r9d; strong mask, beta_2, beta_3 and tc25 comparisons
    ;----tc25 comparison end---
    mov             r9d, r6d;
    shr             r9d, 1;
    and             r6d, r9d; strong mask, bits 2 and 0

    pmullw          m14, m9, [pw_m2]; -tc * 2
    paddw            m9, m9

    and             r6, 5; 0b101
    mov             r9d, r6d; strong mask
    shr             r6, 2;
    movd            m12, r6d; store to xmm for mask generation
    shl             r6, 1
    and             r9d, 1
    movd            m10, r9d; store to xmm for mask generation
    or              r6d, r9d; final strong mask, bits 1 and 0
    jz      .weakfilter

    shufps          m10, m12, 0
    pcmpeqd         m10, [pd_1]; strong mask

    mova            m13, [pw_4]; 4 in every cell
    pand            m11, m10; combine filtering mask and strong mask
    paddw           m12, m2, m3;          p1 +   p0
    paddw           m12, m4;          p1 +   p0 +   q0
    mova            m10, m12; copy
    paddw           m12, m12;       2*p1 + 2*p0 + 2*q0
    paddw           m12, m1;   p2 + 2*p1 + 2*p0 + 2*q0
    paddw           m12, m5;   p2 + 2*p1 + 2*p0 + 2*q0 + q1
    paddw           m12, m13;  p2 + 2*p1 + 2*p0 + 2*q0 + q1 + 4
    psraw           m12, 3;  ((p2 + 2*p1 + 2*p0 + 2*q0 + q1 + 4) >> 3)
    psubw           m12, m3; ((p2 + 2*p1 + 2*p0 + 2*q0 + q1 + 4) >> 3) - p0
    pmaxsw          m12, m14
    pminsw          m12, m9; av_clip( , -2 * tc, 2 * tc)
    paddw           m12, m3; p0'

    paddw           m15, m1, m10; p2 + p1 + p0 + q0
    psrlw           m13, 1; 2 in every cell
    paddw           m15, m13; p2 + p1 + p0 + q0 + 2
    psraw           m15, 2;  (p2 + p1 + p0 + q0 + 2) >> 2
    psubw           m15, m2;((p2 + p1 + p0 + q0 + 2) >> 2) - p1
    pmaxsw          m15, m14
    pminsw          m15, m9; av_clip( , -2 * tc, 2 * tc)
    paddw           m15, m2; p1'

    paddw            m8, m1, m0;     p3 +   p2
    paddw            m8, m8;   2*p3 + 2*p2
    paddw            m8, m1;   2*p3 + 3*p2
    paddw            m8, m10;  2*p3 + 3*p2 + p1 + p0 + q0
    paddw           m13, m13
    paddw            m8, m13;  2*p3 + 3*p2 + p1 + p0 + q0 + 4
    psraw            m8, 3;   (2*p3 + 3*p2 + p1 + p0 + q0 + 4) >> 3
    psubw            m8, m1; ((2*p3 + 3*p2 + p1 + p0 + q0 + 4) >> 3) - p2
    pmaxsw           m8, m14
    pminsw           m8, m9; av_clip( , -2 * tc, 2 * tc)
    paddw            m8, m1; p2'
    MASKED_COPY      m1, m8

    paddw            m8, m3, m4;         p0 +   q0
    paddw            m8, m5;         p0 +   q0 +   q1
    paddw            m8, m8;       2*p0 + 2*q0 + 2*q1
    paddw            m8, m2;  p1 + 2*p0 + 2*q0 + 2*q1
    paddw            m8, m6;  p1 + 2*p0 + 2*q0 + 2*q1 + q2
    paddw            m8, m13; p1 + 2*p0 + 2*q0 + 2*q1 + q2 + 4
    psraw            m8, 3;  (p1 + 2*p0 + 2*q0 + 2*q1 + q2 + 4) >>3
    psubw            m8, m4;
    pmaxsw           m8, m14
    pminsw           m8, m9; av_clip( , -2 * tc, 2 * tc)
    paddw            m8, m4; q0'
    MASKED_COPY      m2, m15

    paddw           m15, m3, m4;   p0 + q0
    paddw           m15, m5;   p0 + q0 + q1
    mova            m10, m15;
    paddw           m15, m6;   p0 + q0 + q1 + q2
    psrlw           m13, 1; 2 in every cell
    paddw           m15, m13;  p0 + q0 + q1 + q2 + 2
    psraw           m15, 2;   (p0 + q0 + q1 + q2 + 2) >> 2
    psubw           m15, m5; ((p0 + q0 + q1 + q2 + 2) >> 2) - q1
    pmaxsw          m15, m14
    pminsw          m15, m9; av_clip( , -2 * tc, 2 * tc)
    paddw           m15, m5; q1'

    paddw           m13, m7;      q3 + 2
    paddw           m13, m6;      q3 +  q2 + 2
    paddw           m13, m13;   2*q3 + 2*q2 + 4
    paddw           m13, m6;    2*q3 + 3*q2 + 4
    paddw           m13, m10;   2*q3 + 3*q2 + q1 + q0 + p0 + 4
    psraw           m13, 3;    (2*q3 + 3*q2 + q1 + q0 + p0 + 4) >> 3
    psubw           m13, m6;  ((2*q3 + 3*q2 + q1 + q0 + p0 + 4) >> 3) - q2
    pmaxsw          m13, m14
    pminsw          m13, m9; av_clip( , -2 * tc, 2 * tc)
    paddw           m13, m6; q2'

    MASKED_COPY      m6, m13
    MASKED_COPY      m5, m15
    MASKED_COPY      m4, m8
    MASKED_COPY      m3, m12

.weakfilter:
    not             r6; strong mask -> weak mask
    and             r6d, r10d; final weak filtering mask, bits 0 and 1
    jz             .store

    ; weak filtering mask
    mov              r9, r6
    shr             r9d, 1
    movd            m12, r9d
    and             r6, 1
    movd            m11, r6d
    shufps          m11, m12, 0
    pcmpeqd         m11, [pd_1]; filtering mask

    mov            r10d, betad
    shr            r10d, 1;
    add           betad, r10d
    shr             betaq, 3; ((beta + (beta >> 1)) >> 3))

    psubw           m12, m4, m3 ; q0 - p0
    paddw           m10, m12, m12
    paddw           m12, m10 ; 3 * (q0 - p0)
    psubw           m10, m5, m2 ; q1 - p1
    psubw           m12, m10 ; 3 * (q0 - p0) - (q1 - p1)
%if %1 < 12
    paddw           m10, m12, m12
    paddw           m12, [pw_8]; + 8
    paddw           m12, m10 ; 9 * (q0 - p0) - 3 * ( q1 - p1 )
    psraw           m12, 4; >> 4 , delta0
    PABSW           m13, m12; abs(delta0)
%elif cpuflag(ssse3)
    pabsw           m13, m12
    paddw           m10, m13, m13
    paddw           m13, [pw_8]
    paddw           m13, m10 ; abs(9 * (q0 - p0) - 3 * ( q1 - p1 ))
    pxor            m10, m10
    pcmpgtw         m10, m12
    paddw           m13, m10
    psrlw           m13, 4; >> 4, abs(delta0)
    psignw          m10, m13, m12
    SWAP             10, 12
%else
    pxor            m10, m10
    pcmpgtw         m10, m12
    pxor            m12, m10
    psubw           m12, m10 ; abs()
    paddw           m13, m12, m12
    paddw           m12, [pw_8]
    paddw           m13, m12 ; 3*abs(m12)
    paddw           m13, m10
    psrlw           m13, 4
    pxor            m12, m13, m10
    psubw           m12, m10
%endif

    psllw           m10, m9, 2; 8 * tc
    paddw           m10, m9; 10 * tc
    pcmpgtw         m10, m13
    pand            m11, m10

    psraw            m9, 1;   tc * 2 -> tc
    psraw           m14, 1; -tc * 2 -> -tc

    pmaxsw          m12, m14
    pminsw          m12, m9;  av_clip(delta0, -tc, tc)

    psraw            m9, 1;   tc -> tc / 2
%if cpuflag(ssse3)
    psignw          m14, m9, [pw_m1]; -tc / 2
%else
    pmullw          m14, m9, [pw_m1]; -tc / 2
%endif

    pavgw           m15, m1, m3;   (p2 + p0 + 1) >> 1
    psubw           m15, m2;  ((p2 + p0 + 1) >> 1) - p1
    paddw           m15, m12; ((p2 + p0 + 1) >> 1) - p1 + delta0
    psraw           m15, 1;   (((p2 + p0 + 1) >> 1) - p1 + delta0) >> 1
    pmaxsw          m15, m14
    pminsw          m15, m9; av_clip(deltap1, -tc/2, tc/2)
    paddw           m15, m2; p1'

    ;beta calculations
    movd            m10, betad
    SPLATW          m10, m10, 0

    movq            m13, r7q; 1dp0 + 1dp3, 0dp0 + 0dp3
    punpcklwd       m13, m13
    pshufd          m13, m13, 10100000b
    pcmpgtw          m8, m10, m13
    pand             m8, m11
    ;end beta calculations
    MASKED_COPY2     m2, m15, m8; write p1'

    pavgw            m8, m6, m4;   (q2 + q0 + 1) >> 1
    psubw            m8, m5;  ((q2 + q0 + 1) >> 1) - q1
    psubw            m8, m12; ((q2 + q0 + 1) >> 1) - q1 - delta0)
    psraw            m8, 1;   ((q2 + q0 + 1) >> 1) - q1 - delta0) >> 1
    pmaxsw           m8, m14
    pminsw           m8, m9; av_clip(deltaq1, -tc/2, tc/2)
    paddw            m8, m5; q1'

    movq            m13, r8q;
    punpcklwd       m13, m13
    movhlps         m15, m13
    pshufd          m13, m13, 10100000b

    pcmpgtw         m10, m13; compare to ((beta+(beta>>1))>>3)
    pand            m10, m11
    MASKED_COPY2     m5, m8, m10; write q1'

    paddw           m15, m3, m12 ; p0 + delta0
    MASKED_COPY      m3, m15

    psubw            m8, m4, m12 ; q0 - delta0
    MASKED_COPY      m4, m8
%endmacro

;-----------------------------------------------------------------------------
; void ff_hevc_v_loop_filter_chroma(uint8_t *_pix, ptrdiff_t _stride, int32_t *tc,
;                                   uint8_t *_no_p, uint8_t *_no_q);
;-----------------------------------------------------------------------------
%macro LOOP_FILTER_CHROMA 0
cglobal hevc_v_loop_filter_chroma_8, 3, 5, 7, pix, stride, tc, pix0, r3stride
    sub            pixq, 2
    lea       r3strideq, [3*strideq]
    mov           pix0q, pixq
    add            pixq, r3strideq
    TRANSPOSE4x8B_LOAD  PASS8ROWS(pix0q, pixq, strideq, r3strideq)
    CHROMA_DEBLOCK_BODY 8
    TRANSPOSE8x4B_STORE PASS8ROWS(pix0q, pixq, strideq, r3strideq)
    RET

cglobal hevc_v_loop_filter_chroma_10, 3, 5, 7, pix, stride, tc, pix0, r3stride
    sub            pixq, 4
    lea       r3strideq, [3*strideq]
    mov           pix0q, pixq
    add            pixq, r3strideq
    TRANSPOSE4x8W_LOAD  PASS8ROWS(pix0q, pixq, strideq, r3strideq)
    CHROMA_DEBLOCK_BODY 10
    TRANSPOSE8x4W_STORE PASS8ROWS(pix0q, pixq, strideq, r3strideq), [pw_pixel_max_10]
    RET

cglobal hevc_v_loop_filter_chroma_12, 3, 5, 7, pix, stride, tc, pix0, r3stride
    sub            pixq, 4
    lea       r3strideq, [3*strideq]
    mov           pix0q, pixq
    add            pixq, r3strideq
    TRANSPOSE4x8W_LOAD  PASS8ROWS(pix0q, pixq, strideq, r3strideq)
    CHROMA_DEBLOCK_BODY 12
    TRANSPOSE8x4W_STORE PASS8ROWS(pix0q, pixq, strideq, r3strideq), [pw_pixel_max_12]
    RET

;-----------------------------------------------------------------------------
; void ff_hevc_h_loop_filter_chroma(uint8_t *_pix, ptrdiff_t _stride, int32_t *tc,
;                                   uint8_t *_no_p, uint8_t *_no_q);
;-----------------------------------------------------------------------------
cglobal hevc_h_loop_filter_chroma_8, 3, 4, 7, pix, stride, tc, pix0
    mov           pix0q, pixq
    sub           pix0q, strideq
    sub           pix0q, strideq
    movq             m0, [pix0q];    p1
    movq             m1, [pix0q+strideq]; p0
    movq             m2, [pixq];    q0
    movq             m3, [pixq+strideq]; q1
    pxor             m5, m5; zeros reg
    punpcklbw        m0, m5
    punpcklbw        m1, m5
    punpcklbw        m2, m5
    punpcklbw        m3, m5
    CHROMA_DEBLOCK_BODY  8
    packuswb         m1, m2
    movh[pix0q+strideq], m1
    movhps       [pixq], m1
    RET

cglobal hevc_h_loop_filter_chroma_10, 3, 4, 7, pix, stride, tc, pix0
    mov          pix0q, pixq
    sub          pix0q, strideq
    sub          pix0q, strideq
    movu            m0, [pix0q];    p1
    movu            m1, [pix0q+strideq]; p0
    movu            m2, [pixq];    q0
    movu            m3, [pixq+strideq]; q1
    CHROMA_DEBLOCK_BODY 10
    pxor            m5, m5; zeros reg
    CLIPW           m1, m5, [pw_pixel_max_10]
    CLIPW           m2, m5, [pw_pixel_max_10]
    movu [pix0q+strideq], m1
    movu        [pixq], m2
    RET

cglobal hevc_h_loop_filter_chroma_12, 3, 4, 7, pix, stride, tc, pix0
    mov          pix0q, pixq
    sub          pix0q, strideq
    sub          pix0q, strideq
    movu            m0, [pix0q];    p1
    movu            m1, [pix0q+strideq]; p0
    movu            m2, [pixq];    q0
    movu            m3, [pixq+strideq]; q1
    CHROMA_DEBLOCK_BODY 12
    pxor            m5, m5; zeros reg
    CLIPW           m1, m5, [pw_pixel_max_12]
    CLIPW           m2, m5, [pw_pixel_max_12]
    movu [pix0q+strideq], m1
    movu        [pixq], m2
    RET
%endmacro

INIT_XMM sse2
LOOP_FILTER_CHROMA
INIT_XMM avx
LOOP_FILTER_CHROMA

%if ARCH_X86_64
%macro LOOP_FILTER_LUMA 0
;-----------------------------------------------------------------------------
; void ff_hevc_v_loop_filter_luma(uint8_t *_pix, ptrdiff_t _stride, int beta,
;                                 int32_t *tc, uint8_t *_no_p, uint8_t *_no_q);
;-----------------------------------------------------------------------------
cglobal hevc_v_loop_filter_luma_8, 4, 11, 16, pix, stride, beta, tc, pix0, src3stride
    sub            pixq, 4
    lea           pix0q, [3 * r1]
    mov     src3strideq, pixq
    add            pixq, pix0q
    TRANSPOSE8x8B_LOAD  PASS8ROWS(src3strideq, pixq, r1, pix0q)
    LUMA_DEBLOCK_BODY 8, v
.store:
    TRANSPOSE8x8B_STORE PASS8ROWS(src3strideq, pixq, r1, pix0q)
.bypassluma:
    RET

cglobal hevc_v_loop_filter_luma_10, 4, 11, 16, pix, stride, beta, tc, pix0, src3stride
    sub            pixq, 8
    lea           pix0q, [3 * strideq]
    mov     src3strideq, pixq
    add            pixq, pix0q
    TRANSPOSE8x8W_LOAD  PASS8ROWS(src3strideq, pixq, strideq, pix0q)
    LUMA_DEBLOCK_BODY 10, v
.store:
    TRANSPOSE8x8W_STORE PASS8ROWS(src3strideq, pixq, r1, pix0q), [pw_pixel_max_10]
.bypassluma:
    RET

cglobal hevc_v_loop_filter_luma_12, 4, 11, 16, pix, stride, beta, tc, pix0, src3stride
    sub            pixq, 8
    lea           pix0q, [3 * strideq]
    mov     src3strideq, pixq
    add            pixq, pix0q
    TRANSPOSE8x8W_LOAD  PASS8ROWS(src3strideq, pixq, strideq, pix0q)
    LUMA_DEBLOCK_BODY 12, v
.store:
    TRANSPOSE8x8W_STORE PASS8ROWS(src3strideq, pixq, r1, pix0q), [pw_pixel_max_12]
.bypassluma:
    RET

;-----------------------------------------------------------------------------
; void ff_hevc_h_loop_filter_luma(uint8_t *_pix, ptrdiff_t _stride, int beta,
;                                 int32_t *tc, uint8_t *_no_p, uint8_t *_no_q);
;-----------------------------------------------------------------------------
cglobal hevc_h_loop_filter_luma_8, 4, 11, 16, pix, stride, beta, tc, pix0, src3stride
    lea     src3strideq, [3 * strideq]
    mov           pix0q, pixq
    sub           pix0q, src3strideq
    sub           pix0q, strideq
    movq             m0, [pix0q];               p3
    movq             m1, [pix0q +     strideq]; p2
    movq             m2, [pix0q + 2 * strideq]; p1
    movq             m3, [pix0q + src3strideq]; p0
    movq             m4, [pixq];                q0
    movq             m5, [pixq +     strideq];  q1
    movq             m6, [pixq + 2 * strideq];  q2
    movq             m7, [pixq + src3strideq];  q3
    pxor             m8, m8
    punpcklbw        m0, m8
    punpcklbw        m1, m8
    punpcklbw        m2, m8
    punpcklbw        m3, m8
    punpcklbw        m4, m8
    punpcklbw        m5, m8
    punpcklbw        m6, m8
    punpcklbw        m7, m8
    LUMA_DEBLOCK_BODY 8, h
.store:
    packuswb          m1, m2
    packuswb          m3, m4
    packuswb          m5, m6
    movh   [pix0q +     strideq], m1
    movhps [pix0q + 2 * strideq], m1
    movh   [pix0q + src3strideq], m3
    movhps [pixq               ], m3
    movh   [pixq  +     strideq], m5
    movhps [pixq  + 2 * strideq], m5
.bypassluma:
    RET

cglobal hevc_h_loop_filter_luma_10, 4, 11, 16, pix, stride, beta, tc, pix0, src3stride
    lea                  src3strideq, [3 * strideq]
    mov                        pix0q, pixq
    sub                        pix0q, src3strideq
    sub                        pix0q, strideq
    movdqu                        m0, [pix0q];               p3
    movdqu                        m1, [pix0q +     strideq]; p2
    movdqu                        m2, [pix0q + 2 * strideq]; p1
    movdqu                        m3, [pix0q + src3strideq]; p0
    movdqu                        m4, [pixq];                q0
    movdqu                        m5, [pixq  +     strideq]; q1
    movdqu                        m6, [pixq  + 2 * strideq]; q2
    movdqu                        m7, [pixq  + src3strideq]; q3
    LUMA_DEBLOCK_BODY             10, h
.store:
    pxor                          m8, m8; zeros reg
    CLIPW                         m1, m8, [pw_pixel_max_10]
    CLIPW                         m2, m8, [pw_pixel_max_10]
    CLIPW                         m3, m8, [pw_pixel_max_10]
    CLIPW                         m4, m8, [pw_pixel_max_10]
    CLIPW                         m5, m8, [pw_pixel_max_10]
    CLIPW                         m6, m8, [pw_pixel_max_10]
    movdqu     [pix0q +     strideq], m1;  p2
    movdqu     [pix0q + 2 * strideq], m2;  p1
    movdqu     [pix0q + src3strideq], m3;  p0
    movdqu     [pixq               ], m4;  q0
    movdqu     [pixq  +     strideq], m5;  q1
    movdqu     [pixq  + 2 * strideq], m6;  q2
.bypassluma:
    RET

cglobal hevc_h_loop_filter_luma_12, 4, 11, 16, pix, stride, beta, tc, pix0, src3stride
    lea                  src3strideq, [3 * strideq]
    mov                        pix0q, pixq
    sub                        pix0q, src3strideq
    sub                        pix0q, strideq
    movdqu                        m0, [pix0q];               p3
    movdqu                        m1, [pix0q +     strideq]; p2
    movdqu                        m2, [pix0q + 2 * strideq]; p1
    movdqu                        m3, [pix0q + src3strideq]; p0
    movdqu                        m4, [pixq];                q0
    movdqu                        m5, [pixq  +     strideq]; q1
    movdqu                        m6, [pixq  + 2 * strideq]; q2
    movdqu                        m7, [pixq  + src3strideq]; q3
    LUMA_DEBLOCK_BODY             12, h
.store:
    pxor                          m8, m8; zeros reg
    CLIPW                         m1, m8, [pw_pixel_max_12]
    CLIPW                         m2, m8, [pw_pixel_max_12]
    CLIPW                         m3, m8, [pw_pixel_max_12]
    CLIPW                         m4, m8, [pw_pixel_max_12]
    CLIPW                         m5, m8, [pw_pixel_max_12]
    CLIPW                         m6, m8, [pw_pixel_max_12]
    movdqu     [pix0q +     strideq], m1;  p2
    movdqu     [pix0q + 2 * strideq], m2;  p1
    movdqu     [pix0q + src3strideq], m3;  p0
    movdqu     [pixq               ], m4;  q0
    movdqu     [pixq  +     strideq], m5;  q1
    movdqu     [pixq  + 2 * strideq], m6;  q2
.bypassluma:
    RET

%endmacro

INIT_XMM sse2
LOOP_FILTER_LUMA
INIT_XMM ssse3
LOOP_FILTER_LUMA
INIT_XMM avx
LOOP_FILTER_LUMA

%if HAVE_AVX2_EXTERNAL

;-----------------------------------------------------------------------------
; AVX2 HEVC Chroma Deblocking (128-bit VEX + hoisted tc early exit)
;-----------------------------------------------------------------------------
INIT_XMM avx2
cglobal hevc_h_loop_filter_chroma_8, 3, 4, 5, pix, stride, tc, pix0
    mov           pix0q, [tcq]
    test          pix0q, pix0q
    jz          .bypass
    vmovq            m4, pix0q
    mov           pix0q, pixq
    sub           pix0q, strideq
    sub           pix0q, strideq
    pmovzxbw         m0, [pix0q]
    pmovzxbw         m1, [pix0q + strideq]
    pmovzxbw         m2, [pixq]
    pmovzxbw         m3, [pixq  + strideq]
    pshufb           m4, [pb_tc_shuf]
    psubw            m0, m3                  ; p1 - q1
    psubw            m3, m2, m1              ; q0 - p0
    psllw            m3, 2
    paddw            m0, [pw_4]
    paddw            m0, m3
    psraw            m0, 3
    pxor             m3, m3
    psubw            m3, m4                  ; -tc
    pmaxsw           m0, m3
    pminsw           m0, m4
    paddw            m1, m0
    psubw            m2, m0
    packuswb         m1, m2
    movq [pix0q + strideq], m1
    movhps       [pixq], m1
.bypass:
    RET

%macro HEVC_H_CHROMA_HBD_AVX2 1
cglobal hevc_h_loop_filter_chroma_%1, 3, 4, 6, pix, stride, tc, pix0
    mov           pix0q, [tcq]
    test          pix0q, pix0q
    jz          .bypass
    vmovq            m4, pix0q
    mov           pix0q, pixq
    sub           pix0q, strideq
    sub           pix0q, strideq
    movu             m0, [pix0q]
    movu             m1, [pix0q + strideq]
    movu             m2, [pixq]
    movu             m3, [pixq  + strideq]
    pshufb           m4, [pb_tc_shuf]
    psllw            m4, %1 - 8
    psubw            m5, m2, m1
    psubw            m0, m3
    pxor             m3, m3
    psllw            m5, 2
    paddw            m0, [pw_4]
    paddw            m0, m5
    psraw            m0, 3
    psubw            m5, m3, m4
    pmaxsw           m0, m5
    pminsw           m0, m4
    paddw            m1, m0
    psubw            m2, m0
    mova             m4, [pw_pixel_max_%1]
    pmaxsw           m1, m3
    pminsw           m1, m4
    pmaxsw           m2, m3
    pminsw           m2, m4
    movu [pix0q + strideq], m1
    movu         [pixq], m2
.bypass:
    RET
%endmacro

HEVC_H_CHROMA_HBD_AVX2 10
HEVC_H_CHROMA_HBD_AVX2 12

cglobal hevc_v_loop_filter_chroma_8, 3, 5, 6, pix, stride, tc, pix0, r3stride
    mov             tcq, [tcq]
    test            tcq, tcq
    jz          .bypass
    sub            pixq, 2
    mov           pix0q, pixq
    lea       r3strideq, [3 * strideq]
    lea            pixq, [pix0q + 4 * strideq]
    movd             m0, [pix0q]
    movd             m2, [pix0q +     strideq]
    movd             m1, [pix0q + 2 * strideq]
    movd             m3, [pix0q + r3strideq  ]
    punpcklbw        m0, m2
    punpcklbw        m1, m3
    punpcklwd        m0, m1
    movd             m4, [pixq]
    movd             m5, [pixq  +     strideq]
    movd             m2, [pixq  + 2 * strideq]
    movd             m3, [pixq  + r3strideq  ]
    punpcklbw        m4, m5
    punpcklbw        m2, m3
    punpcklwd        m4, m2
    punpckhdq        m2, m0, m4
    punpckldq        m0, m4
    pxor             m5, m5
    punpckhbw        m1, m0, m5              ; p0
    punpcklbw        m0, m5                  ; p1
    punpckhbw        m3, m2, m5              ; q1
    punpcklbw        m2, m5                  ; q0
    psubw            m4, m2, m1              ; q0 - p0
    psubw            m5, m0, m3              ; p1 - q1
    packuswb         m0, m3                  ; [ p1(8B), q1(8B) ] — frees m3!
    psllw            m4, 2
    paddw            m5, [pw_4]
    paddw            m5, m4
    vmovq            m4, tcq
    pshufb           m4, [pb_tc_shuf]
    pxor             m3, m3
    psubw            m3, m4                  ; -tc (parallel with psraw!)
    psraw            m5, 3
    pmaxsw           m5, m3
    pminsw           m5, m4
    paddw            m1, m5                  ; p0'
    psubw            m2, m5                  ; q0'
    packuswb         m1, m2                  ; [ p0'(8B), q0'(8B) ]
    punpcklbw        m2, m0, m1              ; [ p1, p0' ]
    punpckhbw        m3, m1, m0              ; [ q0', q1 ]
    punpcklwd        m0, m2, m3              ; rows 0..3
    punpckhwd        m1, m2, m3              ; rows 4..7
    pshufd           m2, m0, 0x55
    pshufd           m3, m0, 0xAA
    pshufd           m4, m0, 0xFF
    movd        [pix0q], m0
    movd [pix0q +     strideq], m2
    movd [pix0q + 2 * strideq], m3
    movd [pix0q + r3strideq  ], m4
    pshufd           m2, m1, 0x55
    pshufd           m3, m1, 0xAA
    pshufd           m4, m1, 0xFF
    movd        [pixq ], m1
    movd [pixq  +     strideq], m2
    movd [pixq  + 2 * strideq], m3
    movd [pixq  + r3strideq  ], m4
.bypass:
    RET

%macro HEVC_V_CHROMA_HBD_AVX2 1
cglobal hevc_v_loop_filter_chroma_%1, 3, 5, 7, pix, stride, tc, pix0, r3stride
    mov           pix0q, [tcq]
    test          pix0q, pix0q
    jz          .bypass
    vmovq            m6, pix0q
    sub            pixq, 4
    mov           pix0q, pixq
    lea       r3strideq, [3 * strideq]
    lea            pixq, [pix0q + 4 * strideq]
    movq             m0, [pix0q]
    movq             m2, [pix0q +     strideq]
    movq             m1, [pix0q + 2 * strideq]
    movq             m3, [pix0q + r3strideq  ]
    punpcklwd        m0, m2
    punpcklwd        m1, m3
    punpckhdq        m2, m0, m1
    punpckldq        m0, m1
    movq             m4, [pixq]
    movq             m5, [pixq  +     strideq]
    movq             m1, [pixq  + 2 * strideq]
    movq             m3, [pixq  + r3strideq  ]
    punpcklwd        m4, m5
    punpcklwd        m1, m3
    punpckhdq        m5, m4, m1
    punpckldq        m4, m1
    punpckhqdq       m1, m0, m4
    punpcklqdq       m0, m4
    punpckhqdq       m3, m2, m5
    punpcklqdq       m2, m5
    pshufb           m6, [pb_tc_shuf]
    psllw            m6, %1 - 8
    psubw            m4, m2, m1
    psubw            m5, m0, m3
    psllw            m4, 2
    paddw            m5, [pw_4]
    paddw            m5, m4
    pxor             m4, m4
    psubw            m4, m6                  ; -tc (parallel with psraw!)
    psraw            m5, 3
    pmaxsw           m5, m4
    pminsw           m5, m6
    paddw            m1, m5
    psubw            m2, m5
    pxor             m4, m4
    mova             m5, [pw_pixel_max_%1]
    pmaxsw           m1, m4
    pminsw           m1, m5
    pmaxsw           m2, m4
    pminsw           m2, m5
    TRANSPOSE4x4W     0, 1, 2, 3, 4
    movq        [pix0q], m0
    movhps [pix0q +     strideq], m0
    movq   [pix0q + 2 * strideq], m1
    movhps [pix0q + r3strideq  ], m1
    movq        [pixq ], m2
    movhps [pixq  +     strideq], m2
    movq   [pixq  + 2 * strideq], m3
    movhps [pixq  + r3strideq  ], m3
.bypass:
    RET
%endmacro

HEVC_V_CHROMA_HBD_AVX2 10
HEVC_V_CHROMA_HBD_AVX2 12

INIT_YMM avx2
;-----------------------------------------------------------------------------
; AVX2 HEVC Luma Deblocking (Mirror-Lane 256-bit YMM, strictly 12 YMMs m0..m11!)
; Input:  m0=[p0|q0], m1=[p1|q1], m2=[p2|q2]
;         For V: m3=[p3|q3] already loaded; for H: m3 loaded only after bypass!
;         betad > 0, tcq = 64-bit packed {tc0, tc1} != 0
; Output: m0=[p0'|q0'], m1=[p1'|q1'], m2=[p2'|q2'], m3=[p3|q3]
;-----------------------------------------------------------------------------
%macro LUMA_DEBLOCK_BODY_AVX2 2 ; bitdepth, dir (h or v)
    ; dp = |p2 - 2*p1 + p0|, dq = |q2 - 2*q1 + q0| simultaneously in m4
    vpsllw           m4, m1, 1
    vpsubw           m4, m2, m4
    vpaddw           m4, m4, m0
    vpabsw           m4, m4                  ; [ dp[0..7] | dq[0..7] ]

    ; d[i] = dp[i] + dq[i]
    vextracti128    xm5, m4, 1
    vpaddw          xm5, xm5, xm4            ; d[0..7]
    vpshufb         xm7, xm5, [pb_line3_shuf]
    vpshufb         xm6, xm5, [pb_line0_shuf]
    vpaddw          xm7, xm7, xm6            ; [ (d0+d3)_b0x4, (d0+d3)_b1x4 ]

%if %1 > 8
    shl           betad, %1 - 8
%endif
    vmovd           xm8, betad
    vpbroadcastw    xm8, xm8                 ; [ beta x 8 ]
    vpcmpgtw        xm9, xm8, xm7            ; filter_mask: (d0+d3) < beta
    vptest          xm9, xm9
    jz      .bypassluma

%ifidn %2, h
%if %1 == 8
    vmovq           xm3, [pix0q]
    vmovhps         xm3, xm3, [pixq + r3strideq]
    vpmovzxbw        m3, xm3                 ; [ p3 | q3 ] (deferred past bypass!)
%else
    vmovdqu         xm3, [pix0q]
    vinserti128      m3, m3, [pixq + r3strideq], 1
%endif
%endif

    ; Strong condition 1 (per-line): (d[i] << 1) < (beta >> 2)
    vpsllw          xm5, xm5, 1
    vpsraw          xm6, xm8, 2              ; beta >> 2
    vpcmpgtw        xm6, xm6, xm5            ; beta_2 per-line mask

    ; Strong condition 2 (per-line): |p3-p0| + |q3-q0| < (beta >> 3)
    vpsubw           m5, m3, m0              ; [ p3-p0 | q3-q0 ]
    vpabsw           m5, m5                  ; [ |p3-p0| | |q3-q0| ]
    vextracti128    xm7, m5, 1
    vpaddw          xm5, xm5, xm7            ; |p3-p0| + |q3-q0|
    vpsraw          xm7, xm8, 3              ; beta >> 3
    vpcmpgtw        xm7, xm7, xm5            ; beta_3 per-line mask
    vpand           xm6, xm6, xm7

    ; Strong condition 3 (per-line): |p0-q0| < tc25 = ((tc*5 + 1) >> 1)
    vmovq          xm10, tcq
    vpshufb        xm10, xm10, [pb_tc_shuf]  ; [ tc0x4, tc1x4 ]
%if %1 > 8
    vpsllw         xm10, xm10, %1 - 8
%endif
    vpsllw          xm7, xm10, 2             ; 4*tc
    vpavgw          xm7, xm7, xm10           ; tc25
    vextracti128    xm5, m0, 1
    vpsubw          xm5, xm0, xm5            ; p0 - q0
    vpabsw          xm5, xm5                 ; |p0 - q0|
    vpcmpgtw        xm7, xm7, xm5            ; tc25 per-line mask
    vpand           xm6, xm6, xm7

    ; Combine line 0 & line 3 (and 4 & 7) across all 3 strong conditions in one step
    vpshufb         xm7, xm6, [pb_line3_shuf]
    vpshufb         xm6, xm6, [pb_line0_shuf]
    vpand           xm6, xm6, xm7
    vpand           xm6, xm6, xm9            ; xm6 = strong_mask
    vpandn          xm9, xm6, xm9            ; xm9 = weak_mask

    vptest          xm6, xm6
    jz      .weakfilter

    ; Mirror-lane strong filter: computes both p0'..p2' and q0'..q2' in parallel
    vinserti128      m6, m6, xm6, 1          ; [ strong_mask | strong_mask ]
    vinserti128      m8, m10, xm10, 1        ; [ tc | tc ]
    vpaddw           m8, m8, m8              ; [ 2*tc | 2*tc ]
    vpxor           m11, m11, m11
    vpsubw          m11, m11, m8             ; [ -2*tc | -2*tc ]
    vperm2i128       m5, m0, m0, 0x01        ; [ q0 | p0 ]
    vperm2i128       m7, m1, m1, 0x01        ; [ q1 | p1 ]
    vpaddw           m5, m5, m0              ; [ p0+q0 | q0+p0 ]
    vpaddw           m5, m5, m1              ; S = [ p1+p0+q0 | q1+q0+p0 ]

    ; [ p0' | q0' ]
    vpaddw           m7, m7, m2              ; [ p2+q1 | q2+p1 ]
    vpaddw           m7, m7, m5
    vpaddw           m7, m7, m5              ; [ p2+2*p1+2*p0+2*q0+q1 | ... ]
    vpaddw           m7, m7, [pw_4]
    vpsraw           m7, m7, 3
    vpsubw           m7, m7, m0
    vpmaxsw          m7, m7, m11
    vpminsw          m7, m7, m8
    vpaddw           m7, m7, m0
    vpblendvb        m0, m0, m7, m6

    ; [ p1' | q1' ]
    vpaddw           m7, m5, m2              ; [ p2+p1+p0+q0 | q2+q1+q0+p0 ]
    vpaddw           m7, m7, [pw_2]
    vpsraw           m7, m7, 2
    vpsubw           m7, m7, m1
    vpmaxsw          m7, m7, m11
    vpminsw          m7, m7, m8
    vpaddw           m7, m7, m1
    vpblendvb        m1, m1, m7, m6

    ; [ p2' | q2' ]
    vpaddw           m7, m3, m2              ; [ p3+p2 | q3+q2 ]
    vpaddw           m7, m7, m7              ; [ 2*p3+2*p2 | 2*q3+2*q2 ]
    vpaddw           m7, m7, m2              ; [ 2*p3+3*p2 | 2*q3+3*q2 ]
    vpaddw           m5, m5, m7              ; [ 2*p3+3*p2+p1+p0+q0 | ... ]
    vpaddw           m5, m5, [pw_4]
    vpsraw           m5, m5, 3
    vpsubw           m5, m5, m2
    vpmaxsw          m5, m5, m11
    vpminsw          m5, m5, m8
    vpaddw           m5, m5, m2
    vpblendvb        m2, m2, m5, m6

.weakfilter:
    vptest          xm9, xm9
    jz          .store

    ; Compute [ (dp0+dp3)x4, (dp4+dp7)x4 | (dq0+dq3)x4, (dq4+dq7)x4 ] only when weak runs
    vpshufb          m5, m4, [pb_line3_shuf]
    vpshufb          m6, m4, [pb_line0_shuf]
    vpaddw           m4, m5, m6

    ; delta0 = (9*(q0-p0) - 3*(q1-p1) + 8) >> 4
    vextracti128    xm5, m0, 1
    vpsubw          xm5, xm5, xm0            ; q0 - p0
    vpaddw          xm6, xm5, xm5
    vpaddw          xm5, xm5, xm6            ; 3*(q0 - p0)
    vextracti128    xm6, m1, 1
    vpsubw          xm6, xm6, xm1            ; q1 - p1
    vpsubw          xm5, xm5, xm6            ; 3*(q0 - p0) - (q1 - p1)
%if %1 < 12
    vpaddw          xm6, xm5, xm5
    vpaddw          xm5, xm5, [pw_8]
    vpaddw          xm5, xm5, xm6
    vpsraw          xm5, xm5, 4              ; delta0
    vpabsw          xm6, xm5                 ; |delta0|
%else
    vpabsw          xm6, xm5
    vpaddw          xm7, xm6, xm6
    vpaddw          xm6, xm6, [pw_8]
    vpaddw          xm6, xm6, xm7
    vpxor           xm7, xm7, xm7
    vpcmpgtw        xm7, xm7, xm5
    vpaddw          xm6, xm6, xm7
    vpsrlw          xm6, xm6, 4              ; |delta0|
    vpsignw         xm5, xm6, xm5            ; delta0
%endif

    ; |delta0| < 10 * tc
    vpsllw          xm7, xm10, 3             ; 8*tc
    vpaddw          xm8, xm10, xm10          ; 2*tc
    vpaddw          xm7, xm7, xm8            ; 10*tc
    vpcmpgtw        xm7, xm7, xm6
    vpand           xm9, xm9, xm7            ; final weak_mask

    ; clip(delta0, -tc, tc) -> build [ +delta0 | -delta0 ] in m5
    vpxor           xm8, xm8, xm8
    vpsubw          xm7, xm8, xm10           ; -tc
    vpmaxsw         xm5, xm5, xm7
    vpminsw         xm5, xm5, xm10
    vpsubw          xm7, xm8, xm5            ; -delta0
    vinserti128      m5, m5, xm7, 1          ; [ +delta0 | -delta0 ]

    ; Mirror-lane [ p1' | q1' ]
    vpavgw           m6, m2, m0              ; [ (p2+p0+1)>>1 | (q2+q0+1)>>1 ]
    vpsubw           m6, m6, m1
    vpaddw           m6, m6, m5              ; + [ +delta0 | -delta0 ]
    vpsraw           m6, m6, 1
    vpsraw         xm10, xm10, 1             ; tc / 2
    vinserti128     m10, m10, xm10, 1        ; [ tc/2 | tc/2 ]
    vpxor           m11, m11, m11
    vpsubw          m11, m11, m10            ; [ -tc/2 | -tc/2 ]
    vpmaxsw          m6, m6, m11
    vpminsw          m6, m6, m10
    vpaddw           m6, m6, m1              ; [ p1' | q1' ]

    ; Mirror-lane nd_p / nd_q mask from m4 = [ dp0+dp3 | dq0+dq3 ]
    mov             tcd, betad
    shr             tcd, 1
    add           betad, tcd
    shr           betad, 3                   ; (beta + (beta >> 1)) >> 3
    vmovd           xm7, betad
    vpbroadcastw     m7, xm7
    vpcmpgtw         m7, m7, m4              ; [ nd_p>1 | nd_q>1 ]
    vinserti128      m9, m9, xm9, 1          ; [ weak_mask | weak_mask ]
    vpand            m7, m7, m9
    vpblendvb        m1, m1, m6, m7          ; update [ p1 | q1 ]

    ; Update [ p0 | q0 ]
    vpaddw           m5, m0, m5              ; [ p0+delta0 | q0-delta0 ]
    vpblendvb        m0, m0, m5, m9
%endmacro

cglobal hevc_v_loop_filter_luma_8, 4, 6, 12, pix, stride, beta, tc, pix0, r3stride
    test          betad, betad
    jle     .bypassluma
    mov             tcq, [tcq]
    test            tcq, tcq
    jz      .bypassluma
    sub            pixq, 4
    mov           pix0q, pixq
    lea       r3strideq, [3 * strideq]
    lea            pixq, [pix0q + 4 * strideq]
    ; 128-bit in-lane 8x8B transpose -> vshufpd + vpmovzxbw (only 1 cross-lane op!)
    vmovq           xm7, [pix0q]
    vmovq           xm2, [pix0q +     strideq]
    vmovq           xm1, [pix0q + 2 * strideq]
    vmovq           xm3, [pix0q + r3strideq  ]
    vpunpcklbw      xm7, xm7, xm2
    vpunpcklbw      xm1, xm1, xm3
    vpunpcklwd      xm3, xm7, xm1            ; [p3..p0] rows 0..3
    vpunpckhwd      xm7, xm7, xm1            ; [q0..q3] rows 0..3
    vmovq           xm4, [pixq]
    vmovq           xm6, [pixq  +     strideq]
    vmovq           xm5, [pixq  + 2 * strideq]
    vmovq           xm8, [pixq  + r3strideq  ]
    vpunpcklbw      xm4, xm4, xm6
    vpunpcklbw      xm5, xm5, xm8
    vpunpcklwd      xm9, xm4, xm5            ; [p3..p0] rows 4..7
    vpunpckhwd      xm4, xm4, xm5            ; [q0..q3] rows 4..7
    vpunpckldq      xm1, xm3, xm9            ; [p3(8B), p2(8B)]
    vpunpckhdq      xm3, xm3, xm9            ; [p1(8B), p0(8B)]
    vpunpckldq      xm5, xm7, xm4            ; [q0(8B), q1(8B)]
    vpunpckhdq      xm7, xm7, xm4            ; [q2(8B), q3(8B)]
    vshufpd         xm0, xm3, xm5, 0x01      ; [p0(8B), q0(8B)]
    vshufpd         xm4, xm3, xm5, 0x02      ; [p1(8B), q1(8B)]
    vshufpd         xm2, xm1, xm7, 0x01      ; [p2(8B), q2(8B)]
    vshufpd         xm3, xm1, xm7, 0x02      ; [p3(8B), q3(8B)]
    vpmovzxbw        m0, xm0                 ; [ p0 | q0 ]
    vpmovzxbw        m1, xm4                 ; [ p1 | q1 ]
    vpmovzxbw        m2, xm2                 ; [ p2 | q2 ]
    vpmovzxbw        m3, xm3                 ; [ p3 | q3 ]
    LUMA_DEBLOCK_BODY_AVX2 8, v
.store:
    ; Fast 1-extract store transpose (q naturally forward-ordered, zero vpshufb/vperm2i128!)
    vpackuswb        m4, m3, m1              ; lane0: [p3, p1], lane1: [q3, q1]
    vpackuswb        m5, m2, m0              ; lane0: [p2, p0], lane1: [q2, q0]
    vextracti128    xm6, m4, 1               ; [q3, q1]
    vextracti128    xm7, m5, 1               ; [q2, q0]
    vpunpcklbw      xm0, xm4, xm5            ; [p3, p2]
    vpunpckhbw      xm1, xm4, xm5            ; [p1, p0]
    vpunpckhbw      xm2, xm7, xm6            ; [q0, q1]
    vpunpcklbw      xm3, xm7, xm6            ; [q2, q3]
    vpunpcklwd      xm4, xm0, xm1            ; p rows 0..3
    vpunpckhwd      xm5, xm0, xm1            ; p rows 4..7
    vpunpcklwd      xm6, xm2, xm3            ; q rows 0..3
    vpunpckhwd      xm7, xm2, xm3            ; q rows 4..7
    vpunpckldq      xm0, xm4, xm6            ; rows 0, 1
    vpunpckhdq      xm1, xm4, xm6            ; rows 2, 3
    vpunpckldq      xm2, xm5, xm7            ; rows 4, 5
    vpunpckhdq      xm3, xm5, xm7            ; rows 6, 7
    vmovq       [pix0q], xm0
    vmovhps     [pix0q +     strideq], xm0
    vmovq       [pix0q + 2 * strideq], xm1
    vmovhps     [pix0q + r3strideq  ], xm1
    vmovq       [pixq ], xm2
    vmovhps     [pixq  +     strideq], xm2
    vmovq       [pixq  + 2 * strideq], xm3
    vmovhps     [pixq  + r3strideq  ], xm3
.bypassluma:
    RET

%macro HEVC_V_LUMA_HBD_AVX2 1
cglobal hevc_v_loop_filter_luma_%1, 4, 6, 12, pix, stride, beta, tc, pix0, r3stride
    test          betad, betad
    jle     .bypassluma
    mov             tcq, [tcq]
    test            tcq, tcq
    jz      .bypassluma
    sub            pixq, 8
    mov           pix0q, pixq
    lea       r3strideq, [3 * strideq]
    lea            pixq, [pix0q + 4 * strideq]
    ; 256-bit YMM 8x8W transpose directly into Mirror-Lane [p_k | q_k] (32 total p5 uops vs 48!)
    vmovdqu         xm4, [pix0q]
    vinserti128      m4, m4, [pixq], 1
    vmovdqu         xm5, [pix0q +     strideq]
    vinserti128      m5, m5, [pixq  +     strideq], 1
    vmovdqu         xm6, [pix0q + 2 * strideq]
    vinserti128      m6, m6, [pixq  + 2 * strideq], 1
    vmovdqu         xm7, [pix0q + r3strideq  ]
    vinserti128      m7, m7, [pixq  + r3strideq  ], 1
    vpunpcklwd       m0, m4, m5
    vpunpcklwd       m1, m6, m7
    vpunpckhwd       m2, m4, m5
    vpunpckhwd       m3, m6, m7
    vpunpckldq       m4, m0, m1
    vpunpckhdq       m5, m0, m1
    vpunpckldq       m6, m2, m3
    vpunpckhdq       m7, m2, m3
    vpermq           m4, m4, 0xD8
    vpermq           m5, m5, 0xD8
    vpermq           m6, m6, 0xD8
    vpermq           m7, m7, 0xD8
    vperm2i128       m0, m5, m6, 0x21
    vperm2i128       m1, m5, m6, 0x30
    vperm2i128       m2, m4, m7, 0x21
    vperm2i128       m3, m4, m7, 0x30
    LUMA_DEBLOCK_BODY_AVX2 %1, v
.store:
    vpxor            m4, m4, m4
    vmovdqa          m5, [pw_pixel_max_%1]
    vpmaxsw          m0, m0, m4
    vpminsw          m0, m0, m5
    vpmaxsw          m1, m1, m4
    vpminsw          m1, m1, m5
    vpmaxsw          m2, m2, m4
    vpminsw          m2, m2, m5
    vperm2i128       m4, m3, m1, 0x20
    vperm2i128       m5, m2, m0, 0x20
    vperm2i128       m6, m0, m2, 0x31
    vperm2i128       m7, m1, m3, 0x31
    vpermq           m4, m4, 0xD8
    vpermq           m5, m5, 0xD8
    vpermq           m6, m6, 0xD8
    vpermq           m7, m7, 0xD8
    vpunpcklwd       m0, m4, m5
    vpunpckhwd       m1, m4, m5
    vpunpcklwd       m2, m6, m7
    vpunpckhwd       m3, m6, m7
    vpunpckldq       m4, m0, m1
    vpunpckhdq       m5, m0, m1
    vpunpckldq       m6, m2, m3
    vpunpckhdq       m7, m2, m3
    vpunpcklqdq      m0, m4, m6
    vpunpckhqdq      m1, m4, m6
    vpunpcklqdq      m2, m5, m7
    vpunpckhqdq      m3, m5, m7
    vmovdqu     [pix0q], xm0
    vextracti128 [pixq], m0, 1
    vmovdqu     [pix0q +     strideq], xm1
    vextracti128 [pixq  +     strideq], m1, 1
    vmovdqu     [pix0q + 2 * strideq], xm2
    vextracti128 [pixq  + 2 * strideq], m2, 1
    vmovdqu     [pix0q + r3strideq  ], xm3
    vextracti128 [pixq  + r3strideq  ], m3, 1
.bypassluma:
    RET
%endmacro

HEVC_V_LUMA_HBD_AVX2 10
HEVC_V_LUMA_HBD_AVX2 12

cglobal hevc_h_loop_filter_luma_8, 4, 6, 12, pix, stride, beta, tc, pix0, r3stride
    test          betad, betad
    jle     .bypassluma
    mov             tcq, [tcq]
    test            tcq, tcq
    jz      .bypassluma
    lea       r3strideq, [3 * strideq]
    mov           pix0q, pixq
    sub           pix0q, r3strideq
    sub           pix0q, strideq
    vmovq           xm0, [pix0q + r3strideq  ]
    vmovhps         xm0, xm0, [pixq]
    vpmovzxbw        m0, xm0
    vmovq           xm1, [pix0q + 2 * strideq]
    vmovhps         xm1, xm1, [pixq + strideq]
    vpmovzxbw        m1, xm1
    vmovq           xm2, [pix0q +     strideq]
    vmovhps         xm2, xm2, [pixq + 2 * strideq]
    vpmovzxbw        m2, xm2
    LUMA_DEBLOCK_BODY_AVX2 8, h
.store:
    vpackuswb        m2, m2, m1
    vextracti128    xm4, m0, 1
    vpackuswb       xm0, xm0, xm4
    vmovq       [pix0q +     strideq], xm2
    vmovhps     [pix0q + 2 * strideq], xm2
    vmovq       [pix0q + r3strideq  ], xm0
    vmovhps     [pixq               ], xm0
    vextracti128    xm2, m2, 1
    vmovhps     [pixq  +     strideq], xm2
    vmovq       [pixq  + 2 * strideq], xm2
.bypassluma:
    RET

%macro HEVC_H_LUMA_HBD_AVX2 1
cglobal hevc_h_loop_filter_luma_%1, 4, 6, 12, pix, stride, beta, tc, pix0, r3stride
    test          betad, betad
    jle     .bypassluma
    mov             tcq, [tcq]
    test            tcq, tcq
    jz      .bypassluma
    lea       r3strideq, [3 * strideq]
    mov           pix0q, pixq
    sub           pix0q, r3strideq
    sub           pix0q, strideq
    vmovdqu         xm0, [pix0q + r3strideq  ]
    vinserti128      m0, m0, [pixq], 1
    vmovdqu         xm1, [pix0q + 2 * strideq]
    vinserti128      m1, m1, [pixq + strideq], 1
    vmovdqu         xm2, [pix0q +     strideq]
    vinserti128      m2, m2, [pixq + 2 * strideq], 1
    LUMA_DEBLOCK_BODY_AVX2 %1, h
.store:
    vpxor            m4, m4, m4
    vmovdqa          m5, [pw_pixel_max_%1]
    vpmaxsw          m0, m0, m4
    vpminsw          m0, m0, m5
    vpmaxsw          m1, m1, m4
    vpminsw          m1, m1, m5
    vpmaxsw          m2, m2, m4
    vpminsw          m2, m2, m5
    vmovdqu     [pix0q +     strideq], xm2
    vmovdqu     [pix0q + 2 * strideq], xm1
    vmovdqu     [pix0q + r3strideq  ], xm0
    vextracti128 [pixq              ], m0, 1
    vextracti128 [pixq  +     strideq], m1, 1
    vextracti128 [pixq  + 2 * strideq], m2, 1
.bypassluma:
    RET
%endmacro

HEVC_H_LUMA_HBD_AVX2 10
HEVC_H_LUMA_HBD_AVX2 12

%endif ; HAVE_AVX2_EXTERNAL
%endif ; ARCH_X86_64
