; /*
; * Provide SSE luma and chroma mc functions for HEVC/VVC decoding
; * Copyright (c) 2013 Pierre-Edouard LEPERE
; * Copyright (c) 2023-2024 Nuo Mi
; * Copyright (c) 2023-2024 Wu Jianhua
; *
; * This file is part of FFmpeg.
; *
; * FFmpeg is free software; you can redistribute it and/or
; * modify it under the terms of the GNU Lesser General Public
; * License as published by the Free Software Foundation; either
; * version 2.1 of the License, or (at your option) any later version.
; *
; * FFmpeg is distributed in the hope that it will be useful,
; * but WITHOUT ANY WARRANTY; without even the implied warranty of
; * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
; * Lesser General Public License for more details.
; *
; * You should have received a copy of the GNU Lesser General Public
; * License along with FFmpeg; if not, write to the Free Software
; * Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA
; */
%include "libavutil/x86/x86util.asm"

SECTION_RODATA 32
cextern pw_255
cextern pw_512
cextern pw_2048
cextern pw_1023
cextern pw_1024
cextern pw_4096
cextern pw_8192
%define scale_8 pw_512
%define scale_10 pw_2048
%define scale_12 pw_8192
%define max_pixels_8 pw_255
%define max_pixels_10 pw_1023
max_pixels_12:          times 16 dw ((1 << 12)-1)
pb_interleave_eo8:      times 2 db 0, 8, 1, 9, 2, 10, 3, 11, 4, 12, 5, 13, 6, 14, 7, 15
pb_interleave_eo16:     times 2 db 0, 1, 8, 9, 2, 3, 10, 11, 4, 5, 12, 13, 6, 7, 14, 15
cextern pb_0

SECTION .text
%macro SIMPLE_LOAD 4    ;width, bitd, tab, r1
%if %1 == 2 || (%2 == 8 && %1 <= 4)
    movd              %4, [%3]                                               ; load data from source
%elif %1 == 4 || (%2 == 8 && %1 <= 8)
    movq              %4, [%3]                                               ; load data from source
%elif notcpuflag(avx)
    movu              %4, [%3]                                               ; load data from source
%elif %1 <= 8 || (%2 == 8 && %1 <= 16)
    movdqu           %4, [%3]
%else
    movu              %4, [%3]
%endif
%endmacro

%macro VPBROADCASTW 2
%if notcpuflag(avx2)
    movd           %1, %2
    pshuflw        %1, %1, 0
    punpcklwd      %1, %1
%else
    vpbroadcastw   %1, %2
%endif
%endmacro

%macro MC_4TAP_FILTER 4 ; bitdepth, filter, a, b,
%if cpuflag(avx2)
    VPBROADCASTW   %3, [%2q + 0 * 2]  ; coeff 0, 1
    VPBROADCASTW   %4, [%2q + 1 * 2]  ; coeff 2, 3
%if %1 != 8
    pmovsxbw       %3, xmm%3
    pmovsxbw       %4, xmm%4
%endif
%else
    movd           %3, [%2q]          ; coeff 0, 1, 2, 3
%if %1 != 8
    pmovsxbw       %3, %3             ; coeff 0, 1, 2, 3 (words)
%else
    punpcklwd      %3, %3             ; coeff 0,1,0,1,2,3,2,3
%endif
    pshufd         %4, %3, q1111
    pshufd         %3, %3, q0000
%endif
%endmacro

%macro MC_4TAP_HV_FILTER 1
%if cpuflag(avx2)
    VPBROADCASTW  m12, [vfq + 0 * 2]  ; vf 0, 1
    VPBROADCASTW  m13, [vfq + 1 * 2]  ; vf 2, 3
    VPBROADCASTW  m14, [hfq + 0 * 2]  ; hf 0, 1
    VPBROADCASTW  m15, [hfq + 1 * 2]  ; hf 2, 3

    pmovsxbw      m12, xm12
    pmovsxbw      m13, xm13
%if %1 != 8
    pmovsxbw      m14, xm14
    pmovsxbw      m15, xm15
%endif
%else
    movd          m12, [vfq]          ; vf 0,1,2,3
    movd          m14, [hfq]          ; hf 0,1,2,3

    pmovsxbw      m12, m12            ; vf 0,1,2,3 (words)
%if %1 != 8
    pmovsxbw      m14, m14            ; hf 0,1,2,3 (words)
%else
    punpcklwd     m14, m14            ; hf 0,1,0,1,2,3,2,3
%endif
    pshufd        m13, m12, q1111
    pshufd        m12, m12, q0000
    pshufd        m15, m14, q1111
    pshufd        m14, m14, q0000
%endif
    lea           r3srcq, [srcstrideq*3]
%endmacro

%macro MC_8TAP_SAVE_FILTER 5    ;offset, mm registers
    mova [rsp + %1 + 0*mmsize], %2
    mova [rsp + %1 + 1*mmsize], %3
    mova [rsp + %1 + 2*mmsize], %4
    mova [rsp + %1 + 3*mmsize], %5
%endmacro

%macro MC_8TAP_FILTER 2-3 ;bitdepth, filter, offset
%if cpuflag(avx2)
    VPBROADCASTW                      m12, [%2q + 0 * 2]  ; coeff 0, 1
    VPBROADCASTW                      m13, [%2q + 1 * 2]  ; coeff 2, 3
    VPBROADCASTW                      m14, [%2q + 2 * 2]  ; coeff 4, 5
    VPBROADCASTW                      m15, [%2q + 3 * 2]  ; coeff 6, 7

%if %1 != 8
    pmovsxbw                          m12, xm12
    pmovsxbw                          m13, xm13
    pmovsxbw                          m14, xm14
    pmovsxbw                          m15, xm15
%endif
%else
%if %1 != 8
    pmovsxbw                          m15, [%2q]          ; coeffs 0-7 (words)
%else
    movq                              m15, [%2q]          ; coeffs 0-7
    punpcklwd                         m15, m15
%endif
    pshufd                            m12, m15, q0000
    pshufd                            m13, m15, q1111
    pshufd                            m14, m15, q2222
    pshufd                            m15, m15, q3333
%endif
%if %0 == 3
    MC_8TAP_SAVE_FILTER     %3, m12, m13, m14, m15
%endif
%endmacro

%macro MC_4TAP_LOAD 4
%if (%1 == 8 && %4 <= 4)
%define %%load movd
%elif (%1 == 8 && %4 <= 8) || (%1 > 8 && %4 <= 4)
%define %%load movq
%else
%define %%load movdqu
%endif

    %%load            m0, [%2q ]
%ifnum %3
    %%load            m1, [%2q+  %3]
    %%load            m2, [%2q+2*%3]
    %%load            m3, [%2q+3*%3]
%else
    %%load            m1, [%2q+  %3q]
    %%load            m2, [%2q+2*%3q]
    %%load            m3, [%2q+r3srcq]
%endif
%if %1 == 8
%if %4 > 8
    SBUTTERFLY        bw, 0, 1, 7
    SBUTTERFLY        bw, 2, 3, 7
%else
    punpcklbw         m0, m1
    punpcklbw         m2, m3
%endif
%else
%if %4 > 4
    SBUTTERFLY        wd, 0, 1, 7
    SBUTTERFLY        wd, 2, 3, 7
%else
    punpcklwd         m0, m1
    punpcklwd         m2, m3
%endif
%endif
%endmacro

%macro MC_8TAP_H_LOAD 4
%assign %%stride (%1+7)/8
%if %1 == 8
%if %3 <= 4
%define %%load movd
%elif %3 == 8
%define %%load movq
%else
%define %%load movu
%endif
%else
%if %3 == 2
%define %%load movd
%elif %3 == 4
%define %%load movq
%else
%define %%load movu
%endif
%endif
    %%load            m0, [%2-3*%%stride]        ;load data from source
    %%load            m1, [%2-2*%%stride]
    %%load            m2, [%2-%%stride  ]
    %%load            m3, [%2           ]
    %%load            m4, [%2+%%stride  ]
    %%load            m5, [%2+2*%%stride]
    %%load            m6, [%2+3*%%stride]
    %%load            m7, [%2+4*%%stride]

%if %1 == 8
%if %3 > 8
    SBUTTERFLY        wd, 0, 1, %4
    SBUTTERFLY        wd, 2, 3, %4
    SBUTTERFLY        wd, 4, 5, %4
    SBUTTERFLY        wd, 6, 7, %4
%else
    punpcklbw         m0, m1
    punpcklbw         m2, m3
    punpcklbw         m4, m5
    punpcklbw         m6, m7
%endif
%else
%if %3 > 4
    SBUTTERFLY        dq, 0, 1, %4
    SBUTTERFLY        dq, 2, 3, %4
    SBUTTERFLY        dq, 4, 5, %4
    SBUTTERFLY        dq, 6, 7, %4
%else
    punpcklwd         m0, m1
    punpcklwd         m2, m3
    punpcklwd         m4, m5
    punpcklwd         m6, m7
%endif
%endif
%endmacro

%macro MC_8TAP_V_LOAD 5
    lea              %5q, [%2]
    sub              %5q, r3srcq
    movu              m0, [%5q            ]      ;load x- 3*srcstride
    movu              m1, [%5q+   %3q     ]      ;load x- 2*srcstride
    movu              m2, [%5q+ 2*%3q     ]      ;load x-srcstride
    movu              m3, [%2       ]      ;load x
    movu              m4, [%2+   %3q]      ;load x+stride
    movu              m5, [%2+ 2*%3q]      ;load x+2*stride
    movu              m6, [%2+r3srcq]      ;load x+3*stride
    movu              m7, [%2+ 4*%3q]      ;load x+4*stride
%if %1 == 8
%if %4 > 8
    SBUTTERFLY        bw, 0, 1, 8
    SBUTTERFLY        bw, 2, 3, 8
    SBUTTERFLY        bw, 4, 5, 8
    SBUTTERFLY        bw, 6, 7, 8
%else
    punpcklbw         m0, m1
    punpcklbw         m2, m3
    punpcklbw         m4, m5
    punpcklbw         m6, m7
%endif
%else
%if %4 > 4
    SBUTTERFLY        wd, 0, 1, 8
    SBUTTERFLY        wd, 2, 3, 8
    SBUTTERFLY        wd, 4, 5, 8
    SBUTTERFLY        wd, 6, 7, 8
%else
    punpcklwd         m0, m1
    punpcklwd         m2, m3
    punpcklwd         m4, m5
    punpcklwd         m6, m7
%endif
%endif
%endmacro

%macro PEL_12STORE2 3
    movd           [%1], %2
%endmacro
%macro PEL_12STORE4 3
    movq           [%1], %2
%endmacro
%macro PEL_12STORE6 3
    movq           [%1], %2
    psrldq            %2, 8
    movd         [%1+8], %2
%endmacro
%macro PEL_12STORE8 3
    movdqu         [%1], %2
%endmacro
%macro PEL_12STORE12 3
    PEL_12STORE8     %1, %2, %3
    movq        [%1+16], %3
%endmacro
%macro PEL_12STORE16 3
%if cpuflag(avx2)
    movu            [%1], %2
%else
    PEL_12STORE8      %1, %2, %3
    movdqu       [%1+16], %3
%endif
%endmacro

%macro PEL_10STORE2 3
    movd           [%1], %2
%endmacro
%macro PEL_10STORE4 3
    movq           [%1], %2
%endmacro
%macro PEL_10STORE6 3
    movq           [%1], %2
    psrldq            %2, 8
    movd         [%1+8], %2
%endmacro
%macro PEL_10STORE8 3
    movdqu         [%1], %2
%endmacro
%macro PEL_10STORE12 3
    PEL_10STORE8     %1, %2, %3
    movq        [%1+16], %3
%endmacro
%macro PEL_10STORE16 3
%if cpuflag(avx2)
    movu            [%1], %2
%else
    PEL_10STORE8      %1, %2, %3
    movdqu       [%1+16], %3
%endif
%endmacro
%macro PEL_10STORE32 3
    PEL_10STORE16     %1, %2, %3
    movu         [%1+32], %3
%endmacro

%macro PEL_8STORE2 3
    pextrw          [%1], %2, 0
%endmacro
%macro PEL_8STORE4 3
    movd            [%1], %2
%endmacro
%macro PEL_8STORE6 3
    movd            [%1], %2
    pextrw        [%1+4], %2, 2
%endmacro
%macro PEL_8STORE8 3
    movq           [%1], %2
%endmacro
%macro PEL_8STORE12 3
    movq            [%1], %2
    psrldq            %2, 8
    movd          [%1+8], %2
%endmacro
%macro PEL_8STORE16 3
%if cpuflag(avx2)
    movdqu        [%1], %2
%else
    movu          [%1], %2
%endif ; avx
%endmacro
%macro PEL_8STORE32 3
    movu          [%1], %2
%endmacro

%macro LOOP_END 3
    add              %1q, dststrideq             ; dst += dststride
    add              %2q, %3q                    ; src += srcstride
    dec          heightd                         ; cmp height
    jnz               .loop                      ; height loop
%endmacro


%macro MC_PIXEL_COMPUTE 2-3 ;width, bitdepth
%if %2 == 8
%if cpuflag(avx2) && %0 ==3
%if %1 > 16
    vextracti128 xm1, m0, 1
    pmovzxbw      m1, xm1
    psllw         m1, 14-%2
%endif
    pmovzxbw      m0, xm0
%else ; not avx
%if %1 > 8
    punpckhbw     m1, m0, m2
    psllw         m1, 14-%2
%endif
    punpcklbw     m0, m2
%endif
%endif ;avx
    psllw         m0, 14-%2
%endmacro

%macro MC_4TAP_COMPUTE 4-8 ; bitdepth, width, filter1, filter2, HV/m0, m2, m1, m3
%if %0 == 8
%define %%reg0 %5
%define %%reg2 %6
%define %%reg1 %7
%define %%reg3 %8
%else
%define %%reg0 m0
%define %%reg2 m2
%define %%reg1 m1
%define %%reg3 m3
%endif
%if %1 == 8
    pmaddubsw      %%reg0, %3   ;x1*c1+x2*c2
    pmaddubsw      %%reg2, %4   ;x3*c3+x4*c4
    paddw          %%reg0, %%reg2
%if %2 > 8
    pmaddubsw      %%reg1, %3
    pmaddubsw      %%reg3, %4
    paddw          %%reg1, %%reg3
%endif
%if cpuflag(avx2) && (%0 == 5)
    vperm2i128    m10, %%reg0, %%reg1, q0301
    vinserti128 %%reg0, %%reg0, xm1, 1
    mova        %%reg1, m10
%endif
%else
    pmaddwd        %%reg0, %3
    pmaddwd        %%reg2, %4
    paddd          %%reg0, %%reg2
%if %2 > 4
    pmaddwd        %%reg1, %3
    pmaddwd        %%reg3, %4
    paddd          %%reg1, %%reg3
    psrad          %%reg1, %1-8
%endif
    psrad          %%reg0, %1-8
    packssdw       %%reg0, %%reg1
%endif
%endmacro

%macro MC_8TAP_HV_COMPUTE 4     ; width, bitdepth, filter

%if %2 == 8
    pmaddubsw         m0, [%3q+0*mmsize]    ;x1*c1+x2*c2
    pmaddubsw         m2, [%3q+1*mmsize]    ;x3*c3+x4*c4
    pmaddubsw         m4, [%3q+2*mmsize]    ;x5*c5+x6*c6
    pmaddubsw         m6, [%3q+3*mmsize]    ;x7*c7+x8*c8
    paddw             m0, m2
    paddw             m4, m6
    paddw             m0, m4
%else
    pmaddwd           m0, [%3q+0*mmsize]
    pmaddwd           m2, [%3q+1*mmsize]
    pmaddwd           m4, [%3q+2*mmsize]
    pmaddwd           m6, [%3q+3*mmsize]
    paddd             m0, m2
    paddd             m4, m6
    paddd             m0, m4
    psrad             m0, %2-8
%if %1 > 4
    pmaddwd           m1, [%3q+0*mmsize]
    pmaddwd           m3, [%3q+1*mmsize]
    pmaddwd           m5, [%3q+2*mmsize]
    pmaddwd           m7, [%3q+3*mmsize]
    paddd             m1, m3
    paddd             m5, m7
    paddd             m1, m5
    psrad             m1, %2-8
%endif
    p%4               m0, m1
%endif
%endmacro


%macro MC_8TAP_COMPUTE 2-3     ; width, bitdepth
%if %2 == 8
    pmaddubsw         m0, m12   ;x1*c1+x2*c2
    pmaddubsw         m2, m13   ;x3*c3+x4*c4
    pmaddubsw         m4, m14   ;x5*c5+x6*c6
    pmaddubsw         m6, m15   ;x7*c7+x8*c8
    paddw             m0, m2
    paddw             m4, m6
    paddw             m0, m4
%if %1 > 8
    pmaddubsw         m1, m12
    pmaddubsw         m3, m13
    pmaddubsw         m5, m14
    pmaddubsw         m7, m15
    paddw             m1, m3
    paddw             m5, m7
    paddw             m1, m5
%endif
%if cpuflag(avx2) && (%0 == 3)
    vperm2i128       m10, m0, m1, q0301
    vinserti128       m0, m0, xm1, 1
    mova              m1, m10
%endif
%else
    pmaddwd           m0, m12
    pmaddwd           m2, m13
    pmaddwd           m4, m14
    pmaddwd           m6, m15
    paddd             m0, m2
    paddd             m4, m6
    paddd             m0, m4
    psrad             m0, %2-8
%if %1 > 4
    pmaddwd           m1, m12
    pmaddwd           m3, m13
    pmaddwd           m5, m14
    pmaddwd           m7, m15
    paddd             m1, m3
    paddd             m5, m7
    paddd             m1, m5
    psrad             m1, %2-8
%endif
%endif
%endmacro
%macro UNI_COMPUTE 5
    pmulhrsw          %3, %5
%if %1 > 8 || (%2 > 8 && %1 > 4)
    pmulhrsw          %4, %5
%endif
%if %2 == 8
    packuswb          %3, %4
%else
    CLIPW             %3, [pb_0], [max_pixels_%2]
%if (%1 > 8 && notcpuflag(avx)) || %1 > 16
    CLIPW             %4, [pb_0], [max_pixels_%2]
%endif
%endif
%endmacro


; ******************************
; void %1_put_pixels(int16_t *dst, ptrdiff_t dststride, const uint8_t *_src, ptrdiff_t srcstride,
;                         int height, const int8_t *hf, const int8_t *vf, int width)
; ******************************

%macro PUT_PIXELS 3
    MC_PIXELS       %1, %2, %3
    MC_UNI_PIXELS   %1, %2, %3
%endmacro

%macro MC_PIXELS 3
cglobal %1_put_pixels%2_%3, 5, 5, 3, dst, dststride, src, srcstride, height
    pxor              m2, m2
.loop:
    SIMPLE_LOAD       %2, %3, srcq, m0
    MC_PIXEL_COMPUTE  %2, %3, 1
    PEL_10STORE%2     dstq, m0, m1
    LOOP_END         dst, src, srcstride
    RET
%endmacro

%macro MC_UNI_PIXELS 3
cglobal %1_put_uni_pixels%2_%3, 5, 5, 2, dst, dststride, src, srcstride, height
.loop:
    SIMPLE_LOAD       %2, %3, srcq, m0
    PEL_%3STORE%2   dstq, m0, m1
    add             dstq, dststrideq             ; dst += dststride
    add             srcq, srcstrideq             ; src += srcstride
    dec          heightd                         ; cmp height
    jnz               .loop                      ; height loop
    RET
%endmacro

; Even/odd zero-SBUTTERFLY horizontal 4-tap AVX2 helper
%macro MC_4TAP_H_EO_AVX2 3 ; bitdepth, f01, f23 -> outputs m0 (even), m1 (odd) [8b] or m0 (packed eo words) [>8b]
%if %1 == 8
    movu              m0, [srcq - 1]
    movu              m1, [srcq + 0]
    movu              m2, [srcq + 1]
    movu              m3, [srcq + 2]
    pmaddubsw         m0, %2
    pmaddubsw         m1, %2
    pmaddubsw         m2, %3
    pmaddubsw         m3, %3
    paddw             m0, m2
    paddw             m1, m3
%else
    pmaddwd           m0, %2, [srcq - 2]
    pmaddwd           m1, %2, [srcq + 0]
    pmaddwd           m2, %3, [srcq + 2]
    pmaddwd           m3, %3, [srcq + 4]
    paddd             m0, m2
    paddd             m1, m3
    psrad             m0, %1 - 8
    psrad             m1, %1 - 8
    packssdw          m0, m1
%endif
%endmacro

; Even/odd zero-SBUTTERFLY horizontal 8-tap AVX2 helper (filters in m12..m15)
%macro MC_8TAP_H_EO_AVX2 1 ; bitdepth -> outputs m0 (even), m1 (odd) [8b] or m0 (packed eo words) [>8b]
%if %1 == 8
    movu              m0, [srcq - 3]
    movu              m1, [srcq - 2]
    movu              m2, [srcq - 1]
    movu              m3, [srcq + 0]
    pmaddubsw         m0, m12
    pmaddubsw         m1, m12
    pmaddubsw         m2, m13
    pmaddubsw         m3, m13
    paddw             m0, m2
    paddw             m1, m3
    movu              m4, [srcq + 1]
    movu              m5, [srcq + 2]
    movu              m6, [srcq + 3]
    movu              m7, [srcq + 4]
    pmaddubsw         m4, m14
    pmaddubsw         m5, m14
    pmaddubsw         m6, m15
    pmaddubsw         m7, m15
    paddw             m4, m6
    paddw             m5, m7
    paddw             m0, m4
    paddw             m1, m5
%else
    pmaddwd           m0, m12, [srcq - 6]
    pmaddwd           m1, m12, [srcq - 4]
    pmaddwd           m2, m13, [srcq - 2]
    pmaddwd           m3, m13, [srcq + 0]
    paddd             m0, m2
    paddd             m1, m3
    pmaddwd           m4, m14, [srcq + 2]
    pmaddwd           m5, m14, [srcq + 4]
    pmaddwd           m6, m15, [srcq + 6]
    pmaddwd           m7, m15, [srcq + 8]
    paddd             m4, m6
    paddd             m5, m7
    paddd             m0, m4
    paddd             m1, m5
    psrad             m0, %1 - 8
    psrad             m1, %1 - 8
    packssdw          m0, m1
%endif
%endmacro

; Even/odd 8-bit 8-tap horizontal AVX2 helper for HV (16px: low lane=even, high lane=odd)
; Reads exact [srcq - 3 .. srcq + 19] (zero overread). Clobbers m0, m1, %1.
%macro MC_8TAP_HV_H_EO8_AVX2 2 ; dst_reg_idx, h_filter_ptr
    vmovdqu          xm%1, [srcq - 3]
    vinserti128       m%1, m%1, [srcq - 2], 1
    vpmaddubsw        m%1, m%1, [%2 + 0*32]
    vmovdqu           xm0, [srcq - 1]
    vinserti128        m0, m0, [srcq + 0], 1
    vpmaddubsw         m0, m0, [%2 + 1*32]
    vmovdqu           xm1, [srcq + 1]
    vinserti128        m1, m1, [srcq + 2], 1
    vpmaddubsw         m1, m1, [%2 + 2*32]
    vpaddw            m%1, m%1, m0
    vmovdqu           xm0, [srcq + 3]
    vinserti128        m0, m0, [srcq + 4], 1
    vpmaddubsw         m0, m0, [%2 + 3*32]
    vpaddw             m1, m1, m0
    vpaddw            m%1, m%1, m1
%endmacro

; 2-row sliding-window pair-interleaved vertical 8-tap 8-bit HV row helper
%macro MC_8TAP_HV_V_ROW_8_AVX2 8 ; p0l, p0h, p1l, p1h, p2l, p2h, is_uni, dst_off
    MC_8TAP_HV_H_EO8_AVX2 2, hfq
    vpmaddwd           m0, %1, [vfq + 0*32]
    vpmaddwd           m1, %2, [vfq + 0*32]
    vpunpcklwd         %1, m3, m2
    vpunpckhwd         %2, m3, m2
    vmovdqa            m3, m2
    vpmaddwd           m2, %3, [vfq + 1*32]
    vpaddd             m0, m0, m2
    vpmaddwd           m2, %4, [vfq + 1*32]
    vpaddd             m1, m1, m2
    vpmaddwd           m2, %5, [vfq + 2*32]
    vpaddd             m0, m0, m2
    vpmaddwd           m2, %6, [vfq + 2*32]
    vpaddd             m1, m1, m2
    vpmaddwd           m2, %1, [vfq + 3*32]
    vpaddd             m0, m0, m2
    vpmaddwd           m2, %2, [vfq + 3*32]
    vpaddd             m1, m1, m2
    vpsrad             m0, m0, 6
    vpsrad             m1, m1, 6
    vpackssdw          m0, m0, m1
%if %7 == 0
    vpermq             m0, m0, 0xD8
    vpshufb            m0, m0, [pb_interleave_eo16]
    vmovdqu   [dstq + %8], m0
%else
    vpmulhrsw          m0, m0, [scale_8]
    vextracti128      xm1, m0, 1
    vpackuswb         xm0, xm0, xm1
    vpshufb           xm0, xm0, [pb_interleave_eo8]
    vmovdqu   [dstq + %8], xm0
%endif
    vmovdqa            m0, %1
    vmovdqa            m1, %2
    vmovdqa            %1, %3
    vmovdqa            %2, %4
    vmovdqa            %3, %5
    vmovdqa            %4, %6
    vmovdqa            %5, m0
    vmovdqa            %6, m1
%endmacro

%macro PUT_8TAP_HV_8_AVX2_FUNC 3 ; prefix, width (16/32/64/128), is_uni (0 or 1)
%if %3 == 0
%define %%fn %1_put_8tap_hv%2_8
%assign %%dst_step 32
%else
%define %%fn %1_put_uni_8tap_hv%2_8
%assign %%dst_step 16
%endif
%if %2 > 16
cglobal %%fn, 7, 8, 16, 0 - (mmsize*8 + 32), dst, dststride, src, srcstride, height, hf, vf, r3src
%else
cglobal %%fn, 7, 8, 16, 0 - mmsize*8, dst, dststride, src, srcstride, height, hf, vf, r3src
%endif
    MC_8TAP_FILTER            8, hf, 0
    lea                     hfq, [rsp]
    MC_8TAP_FILTER           14, vf, 4*mmsize
    lea                     vfq, [rsp + 4*mmsize]
    lea                  r3srcq, [srcstrideq*3]
    sub                    srcq, r3srcq
%if %2 > 16
    mov      [rsp + 8*32 +  0], dstq
    mov      [rsp + 8*32 +  8], srcq
    mov      [rsp + 8*32 + 16], heightd
    mov dword [rsp + 8*32 + 24], %2 / 16
.strip_loop:
%endif
    MC_8TAP_HV_H_EO8_AVX2     3, hfq
    add                    srcq, srcstrideq
    MC_8TAP_HV_H_EO8_AVX2     2, hfq
    add                    srcq, srcstrideq
    vpunpcklwd               m4, m3, m2
    vpunpckhwd               m5, m3, m2
    vmovdqa                  m3, m2
    MC_8TAP_HV_H_EO8_AVX2     2, hfq
    add                    srcq, srcstrideq
    vpunpcklwd              m10, m3, m2
    vpunpckhwd              m11, m3, m2
    vmovdqa                  m3, m2
    MC_8TAP_HV_H_EO8_AVX2     2, hfq
    add                    srcq, srcstrideq
    vpunpcklwd               m6, m3, m2
    vpunpckhwd               m7, m3, m2
    vmovdqa                  m3, m2
    MC_8TAP_HV_H_EO8_AVX2     2, hfq
    add                    srcq, srcstrideq
    vpunpcklwd              m12, m3, m2
    vpunpckhwd              m13, m3, m2
    vmovdqa                  m3, m2
    MC_8TAP_HV_H_EO8_AVX2     2, hfq
    add                    srcq, srcstrideq
    vpunpcklwd               m8, m3, m2
    vpunpckhwd               m9, m3, m2
    vmovdqa                  m3, m2
    MC_8TAP_HV_H_EO8_AVX2     2, hfq
    add                    srcq, srcstrideq
    vpunpcklwd              m14, m3, m2
    vpunpckhwd              m15, m3, m2
    vmovdqa                  m3, m2
    sub                 heightd, 2
    jl .tail
ALIGN 32
.loop:
    MC_8TAP_HV_V_ROW_8_AVX2  m4, m5, m6, m7, m8, m9, %3, 0
    add                    srcq, srcstrideq
    MC_8TAP_HV_V_ROW_8_AVX2 m10, m11, m12, m13, m14, m15, %3, dststrideq
    add                    srcq, srcstrideq
    lea                    dstq, [dstq + dststrideq*2]
    sub                 heightd, 2
    jge .loop
.tail:
    test                heightd, 1
    jz .strip_done
    MC_8TAP_HV_V_ROW_8_AVX2  m4, m5, m6, m7, m8, m9, %3, 0
.strip_done:
%if %2 > 16
    dec dword [rsp + 8*32 + 24]
    jz .done
    mov                    dstq, [rsp + 8*32 +  0]
    add                    dstq, %%dst_step
    mov       [rsp + 8*32 +  0], dstq
    mov                    srcq, [rsp + 8*32 +  8]
    add                    srcq, 16
    mov       [rsp + 8*32 +  8], srcq
    mov                 heightd, [rsp + 8*32 + 16]
    jmp .strip_loop
.done:
%endif
    RET
%endmacro

%macro H2656PUT_8TAP_HV_8_AVX2 1
    PUT_8TAP_HV_8_AVX2_FUNC h2656, %1, 0
    PUT_8TAP_HV_8_AVX2_FUNC h2656, %1, 1
%endmacro

; Even/odd folded-load horizontal 8-tap AVX2 helper for HV (filters on stack at [hfq])
%macro MC_8TAP_HV_H_EO_AVX2 1 ; bitdepth (>8) -> outputs m0 (packed eo words), clobbers m0..m7
    mova              m4, [hfq + 0*32]
    mova              m5, [hfq + 1*32]
    mova              m6, [hfq + 2*32]
    mova              m7, [hfq + 3*32]
    pmaddwd           m0, m4, [srcq - 6]
    pmaddwd           m1, m4, [srcq - 4]
    pmaddwd           m2, m5, [srcq - 2]
    pmaddwd           m3, m5, [srcq + 0]
    paddd             m0, m2
    paddd             m1, m3
    pmaddwd           m2, m6, [srcq + 2]
    pmaddwd           m3, m6, [srcq + 4]
    paddd             m0, m2
    paddd             m1, m3
    pmaddwd           m2, m7, [srcq + 6]
    pmaddwd           m3, m7, [srcq + 8]
    paddd             m0, m2
    paddd             m1, m3
    psrad             m0, %1 - 8
    psrad             m1, %1 - 8
    packssdw          m0, m1
%endmacro

; 6-row zero-move 1-load/row sliding-window vertical 8-tap AVX2 helpers
%macro MC_8TAP_V_ROW_AVX2 10 ; width, bitdepth, p0l, p0h, p1l, p1h, p2l, p2h, src_off, dst_off
%if %2 == 8
    pmaddubsw         m0, %3, [rsp +  0]
    pmaddubsw         m1, %4, [rsp +  0]
    movu              m2, [srcq + %9]
    punpcklbw         %3, m3, m2
    punpckhbw         %4, m3, m2
    mova              m3, m2
    pmaddubsw         m2, %5, [rsp + 32]
    paddw             m0, m2
    pmaddubsw         m2, %6, [rsp + 32]
    paddw             m1, m2
    pmaddubsw         m2, %7, [rsp + 64]
    paddw             m0, m2
    pmaddubsw         m2, %8, [rsp + 64]
    paddw             m1, m2
    pmaddubsw         m2, %3, [rsp + 96]
    paddw             m0, m2
    pmaddubsw         m2, %4, [rsp + 96]
    paddw             m1, m2
    vperm2i128        m2, m0, m1, q0301
    vinserti128       m0, m0, xm1, 1
    movu     [dstq + %10],      m0
    movu     [dstq + %10 + 32], m2
%else
    pmaddwd           m0, %3, [rsp +  0]
    pmaddwd           m1, %4, [rsp +  0]
    movu              m2, [srcq + %9]
    punpcklwd         %3, m3, m2
    punpckhwd         %4, m3, m2
    mova              m3, m2
    pmaddwd           m2, %5, [rsp + 32]
    paddd             m0, m2
    pmaddwd           m2, %6, [rsp + 32]
    paddd             m1, m2
    pmaddwd           m2, %7, [rsp + 64]
    paddd             m0, m2
    pmaddwd           m2, %8, [rsp + 64]
    paddd             m1, m2
    pmaddwd           m2, %3, [rsp + 96]
    paddd             m0, m2
    pmaddwd           m2, %4, [rsp + 96]
    paddd             m1, m2
    psrad             m0, %2 - 8
    psrad             m1, %2 - 8
    packssdw          m0, m1
    movu     [dstq + %10],      m0
%endif
%endmacro

%macro MC_UNI_8TAP_V_ROW_AVX2 10 ; width, bitdepth, p0l, p0h, p1l, p1h, p2l, p2h, src_off, dst_off
%if %2 == 8
    pmaddubsw         m0, %3, [rsp +  0]
    pmaddubsw         m1, %4, [rsp +  0]
    movu              m2, [srcq + %9]
    punpcklbw         %3, m3, m2
    punpckhbw         %4, m3, m2
    mova              m3, m2
    pmaddubsw         m2, %5, [rsp + 32]
    paddw             m0, m2
    pmaddubsw         m2, %6, [rsp + 32]
    paddw             m1, m2
    pmaddubsw         m2, %7, [rsp + 64]
    paddw             m0, m2
    pmaddubsw         m2, %8, [rsp + 64]
    paddw             m1, m2
    pmaddubsw         m2, %3, [rsp + 96]
    paddw             m0, m2
    pmaddubsw         m2, %4, [rsp + 96]
    paddw             m1, m2
    pmulhrsw          m0, [scale_8]
    pmulhrsw          m1, [scale_8]
    packuswb          m0, m1
    movu     [dstq + %10],      m0
%else
    pmaddwd           m0, %3, [rsp +  0]
    pmaddwd           m1, %4, [rsp +  0]
    movu              m2, [srcq + %9]
    punpcklwd         %3, m3, m2
    punpckhwd         %4, m3, m2
    mova              m3, m2
    pmaddwd           m2, %5, [rsp + 32]
    paddd             m0, m2
    pmaddwd           m2, %6, [rsp + 32]
    paddd             m1, m2
    pmaddwd           m2, %7, [rsp + 64]
    paddd             m0, m2
    pmaddwd           m2, %8, [rsp + 64]
    paddd             m1, m2
    pmaddwd           m2, %3, [rsp + 96]
    paddd             m0, m2
    pmaddwd           m2, %4, [rsp + 96]
    paddd             m1, m2
    psrad             m0, %2 - 8
    psrad             m1, %2 - 8
    packssdw          m0, m1
    pmulhrsw          m0, [scale_%2]
    pxor              m2, m2
    pmaxsw            m0, m2
    pminsw            m0, [max_pixels_%2]
    movu     [dstq + %10],      m0
%endif
%endmacro

%macro MC_8TAP_V_BODY_AVX2 3 ; row_macro, width, bitdepth
    MC_8TAP_FILTER        %3, vf, 0
    lea               r3srcq, [srcstrideq*3]
    lea                  vfq, [dststrideq*3]
    sub                 srcq, r3srcq
    movu                  m0, [srcq]
    movu                  m1, [srcq + srcstrideq]
    movu                  m2, [srcq + srcstrideq*2]
    movu                  m3, [srcq + r3srcq]
%if %3 == 8
    punpcklbw             m4, m0, m1
    punpckhbw             m5, m0, m1
    punpcklbw            m10, m1, m2
    punpckhbw            m11, m1, m2
    punpcklbw             m6, m2, m3
    punpckhbw             m7, m2, m3
%else
    punpcklwd             m4, m0, m1
    punpckhwd             m5, m0, m1
    punpcklwd            m10, m1, m2
    punpckhwd            m11, m1, m2
    punpcklwd             m6, m2, m3
    punpckhwd             m7, m2, m3
%endif
    lea                 srcq, [srcq + srcstrideq*4]
    movu                  m0, [srcq]
    movu                  m1, [srcq + srcstrideq]
    movu                  m2, [srcq + srcstrideq*2]
%if %3 == 8
    punpcklbw            m12, m3, m0
    punpckhbw            m13, m3, m0
    punpcklbw             m8, m0, m1
    punpckhbw             m9, m0, m1
    punpcklbw            m14, m1, m2
    punpckhbw            m15, m1, m2
%else
    punpcklwd            m12, m3, m0
    punpckhwd            m13, m3, m0
    punpcklwd             m8, m0, m1
    punpckhwd             m9, m0, m1
    punpcklwd            m14, m1, m2
    punpckhwd            m15, m1, m2
%endif
    mova                  m3, m2
    add                 srcq, r3srcq
    sub              heightd, 6
    jl .tail
ALIGN 32
.loop:
    %1 %2, %3,  m4,  m5,  m6,  m7,  m8,  m9, 0,            0
    %1 %2, %3, m10, m11, m12, m13, m14, m15, srcstrideq,   dststrideq
    %1 %2, %3,  m6,  m7,  m8,  m9,  m4,  m5, 2*srcstrideq, 2*dststrideq
    add                 srcq, r3srcq
    add                 dstq, vfq
    %1 %2, %3, m12, m13, m14, m15, m10, m11, 0,            0
    %1 %2, %3,  m8,  m9,  m4,  m5,  m6,  m7, srcstrideq,   dststrideq
    %1 %2, %3, m14, m15, m10, m11, m12, m13, 2*srcstrideq, 2*dststrideq
    add                 srcq, r3srcq
    add                 dstq, vfq
    sub              heightd, 6
    jge .loop
.tail:
    add              heightd, 6
    jz .done
    %1 %2, %3,  m4,  m5,  m6,  m7,  m8,  m9, 0,            0
    dec              heightd
    jz .done
    %1 %2, %3, m10, m11, m12, m13, m14, m15, srcstrideq,   dststrideq
    dec              heightd
    jz .done
    %1 %2, %3,  m6,  m7,  m8,  m9,  m4,  m5, 2*srcstrideq, 2*dststrideq
    dec              heightd
    jz .done
    add                 srcq, r3srcq
    add                 dstq, vfq
    %1 %2, %3, m12, m13, m14, m15, m10, m11, 0,            0
    dec              heightd
    jz .done
    %1 %2, %3,  m8,  m9,  m4,  m5,  m6,  m7, srcstrideq,   dststrideq
.done:
    RET
%endmacro

; 2-row sliding-window vertical 4-tap AVX2 helpers (1 load & 2 punpcks/row instead of 4 loads & 4 punpcks)
%macro MC_4TAP_V_ROW_AVX2 6 ; width, bitdepth, p_lo, p_hi, src_off, dst_off
%if %2 == 8
    pmaddubsw         m0, %3, m9
    pmaddubsw         m1, %4, m9
    movu              m2, [srcq + %5]
    punpcklbw         %3, m8, m2
    punpckhbw         %4, m8, m2
    mova              m8, m2
    pmaddubsw         m2, %3, m10
    pmaddubsw         m3, %4, m10
    paddw             m0, m2
    paddw             m1, m3
    vperm2i128       m11, m0, m1, q0301
    vinserti128       m0, m0, xm1, 1
    movu     [dstq + %6], m0
    movu [dstq + %6 + 32], m11
%else
    pmaddwd           m0, %3, m9
    pmaddwd           m1, %4, m9
    movu              m2, [srcq + %5]
    punpcklwd         %3, m8, m2
    punpckhwd         %4, m8, m2
    mova              m8, m2
    pmaddwd           m2, %3, m10
    pmaddwd           m3, %4, m10
    paddd             m0, m2
    paddd             m1, m3
    psrad             m0, %2 - 8
    psrad             m1, %2 - 8
    packssdw          m0, m1
    movu     [dstq + %6], m0
%endif
%endmacro

%macro MC_UNI_4TAP_V_ROW_AVX2 6 ; width, bitdepth, p_lo, p_hi, src_off, dst_off
%if %2 == 8
    pmaddubsw         m0, %3, m9
    pmaddubsw         m1, %4, m9
    movu              m2, [srcq + %5]
    punpcklbw         %3, m8, m2
    punpckhbw         %4, m8, m2
    mova              m8, m2
    pmaddubsw         m2, %3, m10
    pmaddubsw         m3, %4, m10
    paddw             m0, m2
    paddw             m1, m3
    pmulhrsw          m0, m11
    pmulhrsw          m1, m11
    packuswb          m0, m1
    movu     [dstq + %6], m0
%else
    pmaddwd           m0, %3, m9
    pmaddwd           m1, %4, m9
    movu              m2, [srcq + %5]
    punpcklwd         %3, m8, m2
    punpckhwd         %4, m8, m2
    mova              m8, m2
    pmaddwd           m2, %3, m10
    pmaddwd           m3, %4, m10
    paddd             m0, m2
    paddd             m1, m3
    psrad             m0, %2 - 8
    psrad             m1, %2 - 8
    packssdw          m0, m1
    pmulhrsw          m0, m11
    CLIPW             m0, m12, m13
    movu     [dstq + %6], m0
%endif
%endmacro

%macro PUT_4TAP 3
%if cpuflag(avx2)
%define XMM_REGS  11
%else
%define XMM_REGS  8
%endif

; ******************************
; void %1_put_4tap_hX(int16_t *dst, ptrdiff_t dststride,
;      const uint8_t *_src, ptrdiff_t _srcstride, int height, int8_t *hf, int8_t *vf, int width);
; ******************************
cglobal %1_put_4tap_h%2_%3, 6, 6, XMM_REGS, dst, dststride, src, srcstride, height, hf
%assign %%stride ((%3 + 7)/8)
    MC_4TAP_FILTER       %3, hf, m4, m5
%if cpuflag(avx2) && %3 > 8
    mova                 m7, [pb_interleave_eo16]
%endif
.loop:
%if cpuflag(avx2)
    MC_4TAP_H_EO_AVX2    %3, m4, m5
%if %3 == 8
    SBUTTERFLY           wd, 0, 1, 2
    vperm2i128           m2, m0, m1, q0301
    vinserti128          m0, m0, xm1, 1
    PEL_10STORE%2      dstq, m0, m2
%else
    pshufb               m0, m7
    PEL_10STORE%2      dstq, m0, m1
%endif
%else
    MC_4TAP_LOAD         %3, srcq-%%stride, %%stride, %2
    MC_4TAP_COMPUTE      %3, %2, m4, m5, 1
    PEL_10STORE%2      dstq, m0, m1
%endif
    LOOP_END            dst, src, srcstride
    RET

; ******************************
; void %1_put_uni_4tap_hX(uint8_t *dst, ptrdiff_t dststride,
;      const uint8_t *_src, ptrdiff_t _srcstride, int height, int8_t *hf, int8_t *vf, int width);
; ******************************
cglobal %1_put_uni_4tap_h%2_%3, 6, 7, XMM_REGS, dst, dststride, src, srcstride, height, hf
%assign %%stride ((%3 + 7)/8)
    movdqa            m6, [scale_%3]
    MC_4TAP_FILTER    %3, hf, m4, m5
%if cpuflag(avx2)
%if %3 == 8
    mova              m7, [pb_interleave_eo8]
%else
    mova              m7, [pb_interleave_eo16]
    pxor              m8, m8
    mova              m9, [max_pixels_%3]
%endif
%endif
.loop:
%if cpuflag(avx2)
    MC_4TAP_H_EO_AVX2 %3, m4, m5
%if %3 == 8
    pmulhrsw          m0, m6
    pmulhrsw          m1, m6
    packuswb          m0, m1
    pshufb            m0, m7
%else
    pshufb            m0, m7
    pmulhrsw          m0, m6
    CLIPW             m0, m8, m9
%endif
%else
    MC_4TAP_LOAD      %3, srcq-%%stride, %%stride, %2
    MC_4TAP_COMPUTE   %3, %2, m4, m5
    UNI_COMPUTE       %2, %3, m0, m1, m6
%endif
    PEL_%3STORE%2   dstq, m0, m1
    add             dstq, dststrideq             ; dst += dststride
    add             srcq, srcstrideq             ; src += srcstride
    dec          heightd                         ; cmp height
    jnz               .loop                      ; height loop
    RET

; ******************************
; void %1_put_4tap_v(int16_t *dst, ptrdiff_t dststride,
;      const uint8_t *_src, ptrdiff_t _srcstride, int height, int8_t *hf, int8_t *vf, int width)
; ******************************
%if cpuflag(avx2)
cglobal %1_put_4tap_v%2_%3, 7, 7, 12, dst, dststride, src, srcstride, height, r3src, vf
    sub             srcq, srcstrideq
    MC_4TAP_FILTER    %3, vf, m9, m10
    movu              m0, [srcq]
    movu              m1, [srcq + srcstrideq]
    movu              m8, [srcq + srcstrideq*2]
    lea           r3srcq, [srcstrideq*3]
    add             srcq, r3srcq
%if %3 == 8
    punpcklbw         m4, m0, m1
    punpckhbw         m5, m0, m1
    punpcklbw         m6, m1, m8
    punpckhbw         m7, m1, m8
%else
    punpcklwd         m4, m0, m1
    punpckhwd         m5, m0, m1
    punpcklwd         m6, m1, m8
    punpckhwd         m7, m1, m8
%endif
    sub          heightd, 2
    jl .tail
ALIGN 32
.loop:
    MC_4TAP_V_ROW_AVX2 %2, %3, m4, m5, 0, 0
    MC_4TAP_V_ROW_AVX2 %2, %3, m6, m7, srcstrideq, dststrideq
    lea             dstq, [dstq + dststrideq*2]
    lea             srcq, [srcq + srcstrideq*2]
    sub          heightd, 2
    jge .loop
.tail:
    test         heightd, 1
    jz .done
    MC_4TAP_V_ROW_AVX2 %2, %3, m4, m5, 0, 0
.done:
    RET
%else
cglobal %1_put_4tap_v%2_%3, 7, 7, XMM_REGS, dst, dststride, src, srcstride, height, r3src, vf
    sub             srcq, srcstrideq
    MC_4TAP_FILTER    %3, vf, m4, m5
    lea           r3srcq, [srcstrideq*3]
.loop:
    MC_4TAP_LOAD      %3, srcq, srcstride, %2
    MC_4TAP_COMPUTE   %3, %2, m4, m5, 1
    PEL_10STORE%2     dstq, m0, m1
    LOOP_END          dst, src, srcstride
    RET
%endif

; ******************************
; void %1_put_uni_4tap_vX(uint8_t *dst, ptrdiff_t dststride,
;      const uint8_t *_src, ptrdiff_t _srcstride, int height, int8_t *hf, int8_t *vf, int width);
; ******************************
%if cpuflag(avx2)
cglobal %1_put_uni_4tap_v%2_%3, 7, 7, 14, dst, dststride, src, srcstride, height, r3src, vf
    mova             m11, [scale_%3]
    sub             srcq, srcstrideq
    MC_4TAP_FILTER    %3, vf, m9, m10
    movu              m0, [srcq]
    movu              m1, [srcq + srcstrideq]
    movu              m8, [srcq + srcstrideq*2]
    lea           r3srcq, [srcstrideq*3]
    add             srcq, r3srcq
%if %3 == 8
    punpcklbw         m4, m0, m1
    punpckhbw         m5, m0, m1
    punpcklbw         m6, m1, m8
    punpckhbw         m7, m1, m8
%else
    pxor             m12, m12
    mova             m13, [max_pixels_%3]
    punpcklwd         m4, m0, m1
    punpckhwd         m5, m0, m1
    punpcklwd         m6, m1, m8
    punpckhwd         m7, m1, m8
%endif
    sub          heightd, 2
    jl .tail
ALIGN 32
.loop:
    MC_UNI_4TAP_V_ROW_AVX2 %2, %3, m4, m5, 0, 0
    MC_UNI_4TAP_V_ROW_AVX2 %2, %3, m6, m7, srcstrideq, dststrideq
    lea             dstq, [dstq + dststrideq*2]
    lea             srcq, [srcq + srcstrideq*2]
    sub          heightd, 2
    jge .loop
.tail:
    test         heightd, 1
    jz .done
    MC_UNI_4TAP_V_ROW_AVX2 %2, %3, m4, m5, 0, 0
.done:
    RET
%else
cglobal %1_put_uni_4tap_v%2_%3, 7, 7, XMM_REGS, dst, dststride, src, srcstride, height, r3src, vf
    movdqa            m6, [scale_%3]
    sub             srcq, srcstrideq
    MC_4TAP_FILTER       %3, vf, m4, m5
    lea           r3srcq, [srcstrideq*3]
.loop:
    MC_4TAP_LOAD      %3, srcq, srcstride, %2
    MC_4TAP_COMPUTE   %3, %2, m4, m5
    UNI_COMPUTE       %2, %3, m0, m1, m6
    PEL_%3STORE%2   dstq, m0, m1
    add             dstq, dststrideq             ; dst += dststride
    add             srcq, srcstrideq             ; src += srcstride
    dec          heightd                         ; cmp height
    jnz               .loop                      ; height loop
    RET
%endif
%endmacro

%macro PUT_4TAP_HV 3
; ******************************
; void put_4tap_hv(int16_t *dst, ptrdiff_t dststride,
;      const uint8_t *_src, ptrdiff_t _srcstride, int height, int8_t *hf, int8_t *vf, int width)
; ******************************
cglobal %1_put_4tap_hv%2_%3, 7, 8, 16 , dst, dststride, src, srcstride, height, hf, vf, r3src
%assign %%stride ((%3 + 7)/8)
    sub                 srcq, srcstrideq
    MC_4TAP_HV_FILTER    %3
%if cpuflag(avx2)
    MC_4TAP_H_EO_AVX2    %3, m14, m15
%if %3 == 8
    mova                 m8, m1
%endif
    mova                 m4, m0
    add                srcq, srcstrideq
    MC_4TAP_H_EO_AVX2    %3, m14, m15
%if %3 == 8
    mova                 m9, m1
%endif
    mova                 m5, m0
    add                srcq, srcstrideq
    MC_4TAP_H_EO_AVX2    %3, m14, m15
%if %3 == 8
    mova                m10, m1
%endif
    mova                 m6, m0
    add                srcq, srcstrideq
.loop:
    MC_4TAP_H_EO_AVX2    %3, m14, m15
%if %3 == 8
    mova                m11, m1
%endif
    mova                 m7, m0
    punpcklwd            m0, m4, m5
    punpcklwd            m2, m6, m7
    punpckhwd            m1, m4, m5
    punpckhwd            m3, m6, m7
    MC_4TAP_COMPUTE      14, %2, m12, m13
%if %3 == 8
    punpcklwd            m4, m8, m9
    punpcklwd            m2, m10, m11
    punpckhwd            m8, m8, m9
    punpckhwd            m3, m10, m11
    MC_4TAP_COMPUTE      14, %2, m12, m13, m4, m2, m8, m3
    punpcklwd            m2, m0, m4
    punpckhwd            m4, m0, m4
    vperm2i128           m3, m2, m4, q0301
    vinserti128          m2, m2, xm4, 1
    PEL_10STORE%2      dstq, m2, m3
%else
    pshufb               m0, [pb_interleave_eo16]
    PEL_10STORE%2      dstq, m0, m1
%endif
    mova                 m4, m5
    mova                 m5, m6
    mova                 m6, m7
%if %3 == 8
    mova                 m8, m9
    mova                 m9, m10
    mova                m10, m11
%endif
    LOOP_END            dst, src, srcstride
    RET
%else
    MC_4TAP_LOAD         %3, srcq-%%stride, %%stride, %2
    MC_4TAP_COMPUTE      %3, %2, m14, m15
%if (%2 > 8 && (%3 == 8))
    SWAP              m8, m1
%endif
    SWAP              m4, m0
    add             srcq, srcstrideq
    MC_4TAP_LOAD         %3, srcq-%%stride, %%stride, %2
    MC_4TAP_COMPUTE      %3, %2, m14, m15
%if (%2 > 8 && (%3 == 8))
    SWAP              m9, m1
%endif
    SWAP              m5, m0
    add             srcq, srcstrideq
    MC_4TAP_LOAD         %3, srcq-%%stride, %%stride, %2
    MC_4TAP_COMPUTE      %3, %2, m14, m15
%if (%2 > 8 && (%3 == 8))
    SWAP             m10, m1
%endif
    SWAP              m6, m0
    add             srcq, srcstrideq
.loop:
    MC_4TAP_LOAD         %3, srcq-%%stride, %%stride, %2
    MC_4TAP_COMPUTE      %3, %2, m14, m15
%if (%2 > 8 && (%3 == 8))
    SWAP             m11, m1
%endif
    SWAP              m7, m0
    punpcklwd         m0, m4, m5
    punpcklwd         m2, m6, m7
%if %2 > 4
    punpckhwd         m1, m4, m5
    punpckhwd         m3, m6, m7
%endif
    MC_4TAP_COMPUTE      14, %2, m12, m13
%if (%2 > 8 && (%3 == 8))
    punpcklwd         m4, m8, m9
    punpcklwd         m2, m10, m11
    punpckhwd         m8, m8, m9
    punpckhwd         m3, m10, m11
    MC_4TAP_COMPUTE      14, %2, m12, m13, m4, m2, m8, m3
    PEL_10STORE%2     dstq, m0, m4
%else
    PEL_10STORE%2     dstq, m0, m1
%endif
    movdqa            m4, m5
    movdqa            m5, m6
    movdqa            m6, m7
%if (%2 > 8 && (%3 == 8))
    mova              m8, m9
    mova              m9, m10
    mova             m10, m11
%endif
    LOOP_END         dst, src, srcstride
    RET
%endif

cglobal %1_put_uni_4tap_hv%2_%3, 7, 8, 16 , dst, dststride, src, srcstride, height, hf, vf, r3src
%assign %%stride ((%3 + 7)/8)
    sub                srcq, srcstrideq
    MC_4TAP_HV_FILTER    %3
%if cpuflag(avx2)
    MC_4TAP_H_EO_AVX2    %3, m14, m15
%if %3 == 8
    mova                 m8, m1
%endif
    mova                 m4, m0
    add                srcq, srcstrideq
    MC_4TAP_H_EO_AVX2    %3, m14, m15
%if %3 == 8
    mova                 m9, m1
%endif
    mova                 m5, m0
    add                srcq, srcstrideq
    MC_4TAP_H_EO_AVX2    %3, m14, m15
%if %3 == 8
    mova                m10, m1
%endif
    mova                 m6, m0
    add                srcq, srcstrideq
.loop:
    MC_4TAP_H_EO_AVX2    %3, m14, m15
%if %3 == 8
    mova                m11, m1
%endif
    mova                 m7, m0
    punpcklwd            m0, m4, m5
    punpcklwd            m2, m6, m7
    punpckhwd            m1, m4, m5
    punpckhwd            m3, m6, m7
    MC_4TAP_COMPUTE      14, %2, m12, m13
%if %3 == 8
    punpcklwd            m4, m8, m9
    punpcklwd            m2, m10, m11
    punpckhwd            m8, m8, m9
    punpckhwd            m3, m10, m11
    MC_4TAP_COMPUTE      14, %2, m12, m13, m4, m2, m8, m3
    UNI_COMPUTE          %2, %3, m0, m4, [scale_%3]
    pshufb               m0, [pb_interleave_eo8]
%else
    pshufb               m0, [pb_interleave_eo16]
    UNI_COMPUTE          %2, %3, m0, m1, [scale_%3]
%endif
    PEL_%3STORE%2      dstq, m0, m1
    mova                 m4, m5
    mova                 m5, m6
    mova                 m6, m7
%if %3 == 8
    mova                 m8, m9
    mova                 m9, m10
    mova                m10, m11
%endif
    add                dstq, dststrideq
    add                srcq, srcstrideq
    dec             heightd
    jnz               .loop
    RET
%else
    MC_4TAP_LOAD         %3, srcq-%%stride, %%stride, %2
    MC_4TAP_COMPUTE      %3, %2, m14, m15
%if (%2 > 8 && (%3 == 8))
    SWAP                 m8, m1
%endif
    SWAP                 m4, m0
    add                srcq, srcstrideq
    MC_4TAP_LOAD         %3, srcq-%%stride, %%stride, %2
    MC_4TAP_COMPUTE      %3, %2, m14, m15
%if (%2 > 8 && (%3 == 8))
    SWAP                 m9, m1
%endif
    SWAP                 m5, m0
    add                srcq, srcstrideq
    MC_4TAP_LOAD         %3, srcq-%%stride, %%stride, %2
    MC_4TAP_COMPUTE      %3, %2, m14, m15
%if (%2 > 8 && (%3 == 8))
    SWAP                m10, m1
%endif
    SWAP                 m6, m0
    add                srcq, srcstrideq
.loop:
    MC_4TAP_LOAD         %3, srcq-%%stride, %%stride, %2
    MC_4TAP_COMPUTE      %3, %2, m14, m15
%if (%2 > 8 && (%3 == 8))
    SWAP                m11, m1
%endif
    mova                 m7, m0
    punpcklwd            m0, m4, m5
    punpcklwd            m2, m6, m7
%if %2 > 4
    punpckhwd            m1, m4, m5
    punpckhwd            m3, m6, m7
%endif
    MC_4TAP_COMPUTE      14, %2, m12, m13
%if (%2 > 8 && (%3 == 8))
    punpcklwd            m4, m8, m9
    punpcklwd            m2, m10, m11
    punpckhwd            m8, m8, m9
    punpckhwd            m3, m10, m11
    MC_4TAP_COMPUTE      14, %2, m12, m13, m4, m2, m8, m3
    UNI_COMPUTE          %2, %3, m0, m4, [scale_%3]
%else
    UNI_COMPUTE          %2, %3, m0, m1, [scale_%3]
%endif
    PEL_%3STORE%2      dstq, m0, m1
    mova                 m4, m5
    mova                 m5, m6
    mova                 m6, m7
%if (%2 > 8 && (%3 == 8))
    mova                 m8, m9
    mova                 m9, m10
    mova                m10, m11
%endif
    add                dstq, dststrideq             ; dst += dststride
    add                srcq, srcstrideq             ; src += srcstride
    dec             heightd                         ; cmp height
    jnz               .loop                         ; height loop
    RET
%endif
%endmacro

; ******************************
; void put_8tap_hX_X_X(int16_t *dst, ptrdiff_t dststride, const uint8_t *_src, ptrdiff_t srcstride,
;                       int height, const int8_t *hf, const int8_t *vf, int width)
; ******************************

%macro PUT_8TAP 3
cglobal %1_put_8tap_h%2_%3, 6, 6, 16, dst, dststride, src, srcstride, height, hf
    MC_8TAP_FILTER          %3, hf
%if cpuflag(avx2) && %3 > 8
    mova                   m10, [pb_interleave_eo16]
%endif
.loop:
%if cpuflag(avx2)
    MC_8TAP_H_EO_AVX2       %3
%if %3 == 8
    SBUTTERFLY              wd, 0, 1, 2
    vperm2i128              m2, m0, m1, q0301
    vinserti128             m0, m0, xm1, 1
    PEL_10STORE%2         dstq, m0, m2
%else
    pshufb                  m0, m10
    PEL_10STORE%2         dstq, m0, m1
%endif
%else
    MC_8TAP_H_LOAD          %3, srcq, %2, 10
    MC_8TAP_COMPUTE         %2, %3, 1
%if %3 > 8
    packssdw                m0, m1
%endif
    PEL_10STORE%2         dstq, m0, m1
%endif
    LOOP_END               dst, src, srcstride
    RET

; ******************************
; void put_uni_8tap_hX_X_X(int16_t *dst, ptrdiff_t dststride, const uint8_t *_src, ptrdiff_t srcstride,
;                       int height, const int8_t *hf, const int8_t *vf, int width)
; ******************************
cglobal %1_put_uni_8tap_h%2_%3, 6, 7, 16 , dst, dststride, src, srcstride, height, hf
    mova                 m9, [scale_%3]
    MC_8TAP_FILTER       %3, hf
%if cpuflag(avx2)
%if %3 == 8
    mova                m10, [pb_interleave_eo8]
%else
    mova                m10, [pb_interleave_eo16]
    pxor                 m8, m8
    mova                m11, [max_pixels_%3]
%endif
%endif
.loop:
%if cpuflag(avx2)
    MC_8TAP_H_EO_AVX2    %3
%if %3 == 8
    pmulhrsw             m0, m9
    pmulhrsw             m1, m9
    packuswb             m0, m1
    pshufb               m0, m10
%else
    pshufb               m0, m10
    pmulhrsw             m0, m9
    CLIPW                m0, m8, m11
%endif
%else
    MC_8TAP_H_LOAD       %3, srcq, %2, 10
    MC_8TAP_COMPUTE      %2, %3
%if %3 > 8
    packssdw             m0, m1
%endif
    UNI_COMPUTE          %2, %3, m0, m1, m9
%endif
    PEL_%3STORE%2      dstq, m0, m1
    add                dstq, dststrideq             ; dst += dststride
    add                srcq, srcstrideq             ; src += srcstride
    dec             heightd                         ; cmp height
    jnz               .loop                         ; height loop
    RET


; ******************************
; void put_8tap_vX_X_X(int16_t *dst, ptrdiff_t dststride, const uint8_t *_src, ptrdiff_t srcstride,
;                      int height, const int8_t *hf, const int8_t *vf, int width)
; ******************************
%if cpuflag(avx2)
cglobal %1_put_8tap_v%2_%3, 7, 7, 16, 0 - 4*mmsize, dst, dststride, src, srcstride, height, r3src, vf
    MC_8TAP_V_BODY_AVX2 MC_8TAP_V_ROW_AVX2, %2, %3
%else
cglobal %1_put_8tap_v%2_%3, 7, 8, 16, dst, dststride, src, srcstride, height, r3src, vf
    MC_8TAP_FILTER        %3, vf
    lea               r3srcq, [srcstrideq*3]
ALIGN 16
.loop:
    MC_8TAP_V_LOAD        %3, srcq, srcstride, %2, r7
    MC_8TAP_COMPUTE       %2, %3, 1
%if %3 > 8
    packssdw              m0, m1
%endif
    PEL_10STORE%2       dstq, m0, m1
    LOOP_END             dst, src, srcstride
    RET
%endif

; ******************************
; void put_uni_8tap_vX_X_X(int16_t *dst, ptrdiff_t dststride, const uint8_t *_src, ptrdiff_t srcstride,
;                       int height, const int8_t *hf, const int8_t *vf, int width)
; ******************************
%if cpuflag(avx2)
cglobal %1_put_uni_8tap_v%2_%3, 7, 7, 16, 0 - 4*mmsize, dst, dststride, src, srcstride, height, r3src, vf
    MC_8TAP_V_BODY_AVX2 MC_UNI_8TAP_V_ROW_AVX2, %2, %3
%else
cglobal %1_put_uni_8tap_v%2_%3, 7, 9, 16, dst, dststride, src, srcstride, height, r3src, vf
    MC_8TAP_FILTER    %3, vf
    movdqa            m9, [scale_%3]
    lea           r3srcq, [srcstrideq*3]
ALIGN 16
.loop:
    MC_8TAP_V_LOAD    %3, srcq, srcstride, %2, r8
    MC_8TAP_COMPUTE   %2, %3
%if %3 > 8
    packssdw          m0, m1
%endif
    UNI_COMPUTE       %2, %3, m0, m1, m9
    PEL_%3STORE%2   dstq, m0, m1
    add             dstq, dststrideq             ; dst += dststride
    add             srcq, srcstrideq             ; src += srcstride
    dec          heightd                         ; cmp height
    jnz               .loop                      ; height loop
    RET
%endif

%endmacro


; ******************************
; void put_8tap_hvX_X(int16_t *dst, ptrdiff_t dststride, const uint8_t *_src, ptrdiff_t srcstride,
;                     int height, const int8_t *hf, const int8_t *vf, int width)
; ******************************
%macro PUT_8TAP_HV 3
cglobal %1_put_8tap_hv%2_%3, 7, 8, 16, 0 - mmsize*8, dst, dststride, src, srcstride, height, hf, vf, r3src
    MC_8TAP_FILTER           %3, hf, 0
    lea                     hfq, [rsp]
    MC_8TAP_FILTER           14, vf, 4*mmsize
    lea                     vfq, [rsp + 4*mmsize]

    lea                  r3srcq, [srcstrideq*3]
    sub                    srcq, r3srcq

%if cpuflag(avx2)
    MC_8TAP_HV_H_EO_AVX2     %3
    mova                     m8, m0
    add                    srcq, srcstrideq
    MC_8TAP_HV_H_EO_AVX2     %3
    mova                     m9, m0
    add                    srcq, srcstrideq
    MC_8TAP_HV_H_EO_AVX2     %3
    mova                    m10, m0
    add                    srcq, srcstrideq
    MC_8TAP_HV_H_EO_AVX2     %3
    mova                    m11, m0
    add                    srcq, srcstrideq
    MC_8TAP_HV_H_EO_AVX2     %3
    mova                    m12, m0
    add                    srcq, srcstrideq
    MC_8TAP_HV_H_EO_AVX2     %3
    mova                    m13, m0
    add                    srcq, srcstrideq
    MC_8TAP_HV_H_EO_AVX2     %3
    mova                    m14, m0
    add                    srcq, srcstrideq
.loop:
    MC_8TAP_HV_H_EO_AVX2     %3
    mova                    m15, m0
    punpcklwd                m0, m8, m9
    punpcklwd                m2, m10, m11
    punpcklwd                m4, m12, m13
    punpcklwd                m6, m14, m15
    punpckhwd                m1, m8, m9
    punpckhwd                m3, m10, m11
    punpckhwd                m5, m12, m13
    punpckhwd                m7, m14, m15
    mova                     m8, m9
    mova                     m9, m10
    mova                    m10, m11
    mova                    m11, m12
    mova                    m12, m13
    mova                    m13, m14
    mova                    m14, m15
    MC_8TAP_HV_COMPUTE       %2, 14, vf, ackssdw
    pshufb                   m0, [pb_interleave_eo16]
    PEL_10STORE%2          dstq, m0, m1

    LOOP_END                dst, src, srcstride
    RET
%else
    MC_8TAP_H_LOAD           %3, srcq, %2, 15
    MC_8TAP_HV_COMPUTE       %2, %3, hf, ackssdw
    SWAP                     m8, m0
    add                    srcq, srcstrideq
    MC_8TAP_H_LOAD           %3, srcq, %2, 15
    MC_8TAP_HV_COMPUTE       %2, %3, hf, ackssdw
    SWAP                     m9, m0
    add                    srcq, srcstrideq
    MC_8TAP_H_LOAD           %3, srcq, %2, 15
    MC_8TAP_HV_COMPUTE       %2, %3, hf, ackssdw
    SWAP                    m10, m0
    add                    srcq, srcstrideq
    MC_8TAP_H_LOAD           %3, srcq, %2, 15
    MC_8TAP_HV_COMPUTE       %2, %3, hf, ackssdw
    SWAP                    m11, m0
    add                    srcq, srcstrideq
    MC_8TAP_H_LOAD           %3, srcq, %2, 15
    MC_8TAP_HV_COMPUTE       %2, %3, hf, ackssdw
    SWAP                    m12, m0
    add                    srcq, srcstrideq
    MC_8TAP_H_LOAD           %3, srcq, %2, 15
    MC_8TAP_HV_COMPUTE       %2, %3, hf, ackssdw
    SWAP                    m13, m0
    add                    srcq, srcstrideq
    MC_8TAP_H_LOAD           %3, srcq, %2, 15
    MC_8TAP_HV_COMPUTE       %2, %3, hf, ackssdw
    SWAP                    m14, m0
    add                    srcq, srcstrideq
.loop:
    MC_8TAP_H_LOAD           %3, srcq, %2, 15
    MC_8TAP_HV_COMPUTE       %2, %3, hf, ackssdw
    SWAP                    m15, m0
    punpcklwd                m0, m8, m9
    punpcklwd                m2, m10, m11
    punpcklwd                m4, m12, m13
    punpcklwd                m6, m14, m15
%if %2 > 4
    punpckhwd                m1, m8, m9
    punpckhwd                m3, m10, m11
    punpckhwd                m5, m12, m13
    punpckhwd                m7, m14, m15
%endif
%if %2 <= 4
    movq                     m8, m9
    movq                     m9, m10
    movq                    m10, m11
    movq                    m11, m12
    movq                    m12, m13
    movq                    m13, m14
    movq                    m14, m15
%else
    movdqa                   m8, m9
    movdqa                   m9, m10
    movdqa                  m10, m11
    movdqa                  m11, m12
    movdqa                  m12, m13
    movdqa                  m13, m14
    movdqa                  m14, m15
%endif
    MC_8TAP_HV_COMPUTE       %2, 14, vf, ackssdw
    PEL_10STORE%2          dstq, m0, m1

    LOOP_END                dst, src, srcstride
    RET
%endif


cglobal %1_put_uni_8tap_hv%2_%3, 7, 9, 16, 0 - 8*mmsize, dst, dststride, src, srcstride, height, hf, vf, r3src
    MC_8TAP_FILTER           %3, hf, 0
    lea                     hfq, [rsp]
    MC_8TAP_FILTER           14, vf, 4*mmsize
    lea                     vfq, [rsp + 4*mmsize]
    lea           r3srcq, [srcstrideq*3]
    sub             srcq, r3srcq
%if cpuflag(avx2)
    MC_8TAP_HV_H_EO_AVX2     %3
    mova                     m8, m0
    add                    srcq, srcstrideq
    MC_8TAP_HV_H_EO_AVX2     %3
    mova                     m9, m0
    add                    srcq, srcstrideq
    MC_8TAP_HV_H_EO_AVX2     %3
    mova                    m10, m0
    add                    srcq, srcstrideq
    MC_8TAP_HV_H_EO_AVX2     %3
    mova                    m11, m0
    add                    srcq, srcstrideq
    MC_8TAP_HV_H_EO_AVX2     %3
    mova                    m12, m0
    add                    srcq, srcstrideq
    MC_8TAP_HV_H_EO_AVX2     %3
    mova                    m13, m0
    add                    srcq, srcstrideq
    MC_8TAP_HV_H_EO_AVX2     %3
    mova                    m14, m0
    add                    srcq, srcstrideq
.loop:
    MC_8TAP_HV_H_EO_AVX2     %3
    mova                    m15, m0
    punpcklwd                m0, m8, m9
    punpcklwd                m2, m10, m11
    punpcklwd                m4, m12, m13
    punpcklwd                m6, m14, m15
    punpckhwd                m1, m8, m9
    punpckhwd                m3, m10, m11
    punpckhwd                m5, m12, m13
    punpckhwd                m7, m14, m15
    MC_8TAP_HV_COMPUTE       %2, 14, vf, ackusdw
    pshufb                   m0, [pb_interleave_eo16]
    UNI_COMPUTE              %2, %3, m0, m1, [scale_%3]
    PEL_%3STORE%2          dstq, m0, m1

    mova                     m8, m9
    mova                     m9, m10
    mova                    m10, m11
    mova                    m11, m12
    mova                    m12, m13
    mova                    m13, m14
    mova                    m14, m15
    add                    dstq, dststrideq
    add                    srcq, srcstrideq
    dec                 heightd
    jnz                   .loop
    RET
%else
    MC_8TAP_H_LOAD       %3, srcq, %2, 15
    MC_8TAP_HV_COMPUTE   %2, %3, hf, ackssdw
    SWAP              m8, m0
    add             srcq, srcstrideq
    MC_8TAP_H_LOAD       %3, srcq, %2, 15
    MC_8TAP_HV_COMPUTE   %2, %3, hf, ackssdw
    SWAP              m9, m0
    add             srcq, srcstrideq
    MC_8TAP_H_LOAD       %3, srcq, %2, 15
    MC_8TAP_HV_COMPUTE   %2, %3, hf, ackssdw
    SWAP             m10, m0
    add             srcq, srcstrideq
    MC_8TAP_H_LOAD       %3, srcq, %2, 15
    MC_8TAP_HV_COMPUTE   %2, %3, hf, ackssdw
    SWAP             m11, m0
    add             srcq, srcstrideq
    MC_8TAP_H_LOAD       %3, srcq, %2, 15
    MC_8TAP_HV_COMPUTE   %2, %3, hf, ackssdw
    SWAP             m12, m0
    add             srcq, srcstrideq
    MC_8TAP_H_LOAD       %3, srcq, %2, 15
    MC_8TAP_HV_COMPUTE   %2, %3, hf, ackssdw
    SWAP             m13, m0
    add             srcq, srcstrideq
    MC_8TAP_H_LOAD       %3, srcq, %2, 15
    MC_8TAP_HV_COMPUTE   %2, %3, hf, ackssdw
    SWAP             m14, m0
    add             srcq, srcstrideq
.loop:
    MC_8TAP_H_LOAD       %3, srcq, %2, 15
    MC_8TAP_HV_COMPUTE   %2, %3, hf, ackssdw
    SWAP             m15, m0
    punpcklwd         m0, m8, m9
    punpcklwd         m2, m10, m11
    punpcklwd         m4, m12, m13
    punpcklwd         m6, m14, m15
%if %2 > 4
    punpckhwd         m1, m8, m9
    punpckhwd         m3, m10, m11
    punpckhwd         m5, m12, m13
    punpckhwd         m7, m14, m15
%endif
    MC_8TAP_HV_COMPUTE   %2, 14, vf, ackusdw
    UNI_COMPUTE       %2, %3, m0, m1, [scale_%3]
    PEL_%3STORE%2   dstq, m0, m1

%if %2 <= 4
    movq              m8, m9
    movq              m9, m10
    movq             m10, m11
    movq             m11, m12
    movq             m12, m13
    movq             m13, m14
    movq             m14, m15
%else
    mova            m8, m9
    mova            m9, m10
    mova           m10, m11
    mova           m11, m12
    mova           m12, m13
    mova           m13, m14
    mova           m14, m15
%endif
    add             dstq, dststrideq             ; dst += dststride
    add             srcq, srcstrideq             ; src += srcstride
    dec          heightd                         ; cmp height
    jnz               .loop                      ; height loop
    RET
%endif

%endmacro

%macro H2656PUT_PIXELS 2
    PUT_PIXELS h2656, %1, %2
%endmacro

%macro H2656PUT_4TAP 2
    PUT_4TAP h2656, %1, %2
%endmacro

%macro H2656PUT_4TAP_HV 2
    PUT_4TAP_HV h2656, %1, %2
%endmacro

%macro H2656PUT_8TAP 2
    PUT_8TAP h2656, %1, %2
%endmacro

%macro H2656PUT_8TAP_HV 2
    PUT_8TAP_HV h2656, %1, %2
%endmacro

%if ARCH_X86_64

INIT_XMM sse4
H2656PUT_PIXELS  2, 8
H2656PUT_PIXELS  4, 8
H2656PUT_PIXELS  6, 8
H2656PUT_PIXELS  8, 8
H2656PUT_PIXELS 12, 8
H2656PUT_PIXELS 16, 8

H2656PUT_PIXELS 2, 10
H2656PUT_PIXELS 4, 10
H2656PUT_PIXELS 6, 10
H2656PUT_PIXELS 8, 10

H2656PUT_PIXELS 2, 12
H2656PUT_PIXELS 4, 12
H2656PUT_PIXELS 6, 12
H2656PUT_PIXELS 8, 12

H2656PUT_4TAP 2,  8
H2656PUT_4TAP 4,  8
H2656PUT_4TAP 6,  8
H2656PUT_4TAP 8,  8

H2656PUT_4TAP 12,  8
H2656PUT_4TAP 16, 8

H2656PUT_4TAP 2, 10
H2656PUT_4TAP 4, 10
H2656PUT_4TAP 6, 10
H2656PUT_4TAP 8, 10

H2656PUT_4TAP 2, 12
H2656PUT_4TAP 4, 12
H2656PUT_4TAP 6, 12
H2656PUT_4TAP 8, 12

H2656PUT_4TAP_HV 2,  8
H2656PUT_4TAP_HV 4,  8
H2656PUT_4TAP_HV 6,  8
H2656PUT_4TAP_HV 8,  8
H2656PUT_4TAP_HV 16, 8

H2656PUT_4TAP_HV 2, 10
H2656PUT_4TAP_HV 4, 10
H2656PUT_4TAP_HV 6, 10
H2656PUT_4TAP_HV 8, 10

H2656PUT_4TAP_HV 2, 12
H2656PUT_4TAP_HV 4, 12
H2656PUT_4TAP_HV 6, 12
H2656PUT_4TAP_HV 8, 12

H2656PUT_8TAP  4,  8
H2656PUT_8TAP  8,  8
H2656PUT_8TAP 12, 8
H2656PUT_8TAP 16, 8

H2656PUT_8TAP 4, 10
H2656PUT_8TAP 8, 10

H2656PUT_8TAP 4, 12
H2656PUT_8TAP 8, 12

H2656PUT_8TAP_HV 4, 8
H2656PUT_8TAP_HV 8, 8

H2656PUT_8TAP_HV 4, 10
H2656PUT_8TAP_HV 8, 10

H2656PUT_8TAP_HV 4, 12
H2656PUT_8TAP_HV 8, 12

; 8-bit w=16 1-YMM AVX2 MC kernels (shared by HEVC and VVC)
%macro MC_4TAP_H16_EO8_AVX2 2 ; f01, f23 -> m0 = [8 even words | 8 odd words]
    vmovdqu          xm0, [srcq - 1]
    vinserti128       m0, m0, [srcq + 0], 1
    vmovdqu          xm1, [srcq + 1]
    vinserti128       m1, m1, [srcq + 2], 1
    vpmaddubsw        m0, m0, %1
    vpmaddubsw        m1, m1, %2
    vpaddw            m0, m0, m1
%endmacro

%macro MC_8TAP_H16_EO8_AVX2 4 ; f01, f23, f45, f67 -> m0 = [8 even words | 8 odd words]
    vmovdqu          xm0, [srcq - 3]
    vinserti128       m0, m0, [srcq - 2], 1
    vpmaddubsw        m0, m0, %1
    vmovdqu          xm1, [srcq - 1]
    vinserti128       m1, m1, [srcq + 0], 1
    vpmaddubsw        m1, m1, %2
    vpaddw            m0, m0, m1
    vmovdqu          xm2, [srcq + 1]
    vinserti128       m2, m2, [srcq + 2], 1
    vpmaddubsw        m2, m2, %3
    vmovdqu          xm3, [srcq + 3]
    vinserti128       m3, m3, [srcq + 4], 1
    vpmaddubsw        m3, m3, %4
    vpaddw            m2, m2, m3
    vpaddw            m0, m0, m2
%endmacro

%macro MC_8TAP_V16_2ROWS_AVX2 7 ; p0l, p0h, p1l, p1h, p2l, p2h, is_uni
    vpmaddubsw        m0, m%1, m12
    vpmaddubsw        m1, m%2, m12
    vmovdqu          xm2, [srcq]
    vinserti128       m3, m10, xm2, 1
    vmovdqu         xm10, [srcq + srcstrideq]
    vinserti128       m2, m2, xm10, 1
    vpunpcklbw       m%1, m3, m2
    vpunpckhbw       m%2, m3, m2
    vpmaddubsw        m2, m%3, m13
    vpmaddubsw        m3, m%4, m13
    vpaddw            m0, m0, m2
    vpaddw            m1, m1, m3
    vpmaddubsw        m2, m%5, m14
    vpmaddubsw        m3, m%6, m14
    vpaddw            m0, m0, m2
    vpaddw            m1, m1, m3
    vpmaddubsw        m2, m%1, m15
    vpmaddubsw        m3, m%2, m15
    vpaddw            m0, m0, m2
    vpaddw            m1, m1, m3
%if %7 == 0
    vperm2i128        m2, m0, m1, q0301
    vinserti128       m0, m0, xm1, 1
    vmovdqu       [dstq], m0
    vmovdqu [dstq + dststrideq], m2
%else
    vpmulhrsw         m0, m0, m11
    vpmulhrsw         m1, m1, m11
    vpackuswb         m0, m0, m1
    vmovdqu       [dstq], xm0
    vextracti128 [dstq + dststrideq], m0, 1
%endif
%endmacro

%macro MC_8TAP_V16_1ROW_AVX2 7 ; p0l, p0h, p1l, p1h, p2l, p2h, is_uni
    vpmaddubsw       xm0, xm%1, xm12
    vpmaddubsw       xm1, xm%2, xm12
    vmovdqu          xm2, [srcq]
    vpunpcklbw       xm3, xm10, xm2
    vpunpckhbw       xm2, xm10, xm2
    vpmaddubsw       xm3, xm3, xm15
    vpmaddubsw       xm2, xm2, xm15
    vpaddw           xm0, xm0, xm3
    vpaddw           xm1, xm1, xm2
    vpmaddubsw       xm2, xm%3, xm13
    vpmaddubsw       xm3, xm%4, xm13
    vpaddw           xm0, xm0, xm2
    vpaddw           xm1, xm1, xm3
    vpmaddubsw       xm2, xm%5, xm14
    vpmaddubsw       xm3, xm%6, xm14
    vpaddw           xm0, xm0, xm2
    vpaddw           xm1, xm1, xm3
%if %7 == 0
    vmovdqu       [dstq], xm0
    vmovdqu    [dstq+16], xm1
%else
    vpmulhrsw        xm0, xm0, xm11
    vpmulhrsw        xm1, xm1, xm11
    vpackuswb        xm0, xm0, xm1
    vmovdqu       [dstq], xm0
%endif
%endmacro

%macro H2656PUT_W16_8_AVX2 0
cglobal h2656_put_pixels16_8, 5, 5, 2, dst, dststride, src, srcstride, height
    sub          heightd, 2
    jl .tail
ALIGN 16
.loop:
    pmovzxbw          m0, [srcq]
    pmovzxbw          m1, [srcq + srcstrideq]
    psllw             m0, 6
    psllw             m1, 6
    movu          [dstq], m0
    movu [dstq + dststrideq], m1
    lea             srcq, [srcq + srcstrideq*2]
    lea             dstq, [dstq + dststrideq*2]
    sub          heightd, 2
    jge .loop
.tail:
    test         heightd, 1
    jz .done
    pmovzxbw          m0, [srcq]
    psllw             m0, 6
    movu          [dstq], m0
.done:
    RET

cglobal h2656_put_uni_pixels16_8, 5, 5, 2, dst, dststride, src, srcstride, height
    sub          heightd, 2
    jl .tail
ALIGN 16
.loop:
    movu             xm0, [srcq]
    movu             xm1, [srcq + srcstrideq]
    movu          [dstq], xm0
    movu [dstq + dststrideq], xm1
    lea             srcq, [srcq + srcstrideq*2]
    lea             dstq, [dstq + dststrideq*2]
    sub          heightd, 2
    jge .loop
.tail:
    test         heightd, 1
    jz .done
    movu             xm0, [srcq]
    movu          [dstq], xm0
.done:
    RET

cglobal h2656_put_4tap_h16_8, 6, 6, 6, dst, dststride, src, srcstride, height, hf
    MC_4TAP_FILTER     8, hf, m4, m5
    mova              m3, [pb_interleave_eo16]
ALIGN 16
.loop:
    MC_4TAP_H16_EO8_AVX2 m4, m5
    vpermq            m0, m0, 0xD8
    vpshufb           m0, m0, m3
    movu          [dstq], m0
    LOOP_END         dst, src, srcstride
    RET

cglobal h2656_put_uni_4tap_h16_8, 6, 6, 6, dst, dststride, src, srcstride, height, hf
    MC_4TAP_FILTER     8, hf, m4, m5
    mova              m2, [scale_8]
    mova             xm3, [pb_interleave_eo8]
ALIGN 16
.loop:
    MC_4TAP_H16_EO8_AVX2 m4, m5
    vpmulhrsw         m0, m0, m2
    vextracti128     xm1, m0, 1
    vpackuswb        xm0, xm0, xm1
    vpshufb          xm0, xm0, xm3
    movu          [dstq], xm0
    add             dstq, dststrideq
    add             srcq, srcstrideq
    dec          heightd
    jnz .loop
    RET

cglobal h2656_put_4tap_v16_8, 7, 7, 9, dst, dststride, src, srcstride, height, r3src, vf
    sub             srcq, srcstrideq
    MC_4TAP_FILTER     8, vf, m7, m8
    movu             xm0, [srcq]
    movu             xm1, [srcq + srcstrideq]
    movu             xm6, [srcq + srcstrideq*2]
    vinserti128       m2, m0, xm1, 1
    vinserti128       m3, m1, xm6, 1
    vpunpcklbw        m4, m2, m3
    vpunpckhbw        m5, m2, m3
    lea           r3srcq, [srcstrideq*3]
    add             srcq, r3srcq
    sub          heightd, 2
    jl .tail
ALIGN 32
.loop:
    vpmaddubsw        m0, m4, m7
    vpmaddubsw        m1, m5, m7
    vmovdqu          xm2, [srcq]
    vinserti128       m3, m6, xm2, 1
    vmovdqu          xm6, [srcq + srcstrideq]
    vinserti128       m2, m2, xm6, 1
    vpunpcklbw        m4, m3, m2
    vpunpckhbw        m5, m3, m2
    vpmaddubsw        m2, m4, m8
    vpmaddubsw        m3, m5, m8
    vpaddw            m0, m0, m2
    vpaddw            m1, m1, m3
    vperm2i128        m2, m0, m1, q0301
    vinserti128       m0, m0, xm1, 1
    vmovdqu       [dstq], m0
    vmovdqu [dstq + dststrideq], m2
    lea             dstq, [dstq + dststrideq*2]
    lea             srcq, [srcq + srcstrideq*2]
    sub          heightd, 2
    jge .loop
.tail:
    test         heightd, 1
    jz .done
    vmovdqu          xm2, [srcq]
    vpunpcklbw       xm3, xm6, xm2
    vpunpckhbw       xm2, xm6, xm2
    vpmaddubsw       xm0, xm4, xm7
    vpmaddubsw       xm1, xm5, xm7
    vpmaddubsw       xm3, xm3, xm8
    vpmaddubsw       xm2, xm2, xm8
    vpaddw           xm0, xm0, xm3
    vpaddw           xm1, xm1, xm2
    vmovdqu       [dstq], xm0
    vmovdqu    [dstq+16], xm1
.done:
    RET

cglobal h2656_put_uni_4tap_v16_8, 7, 7, 10, dst, dststride, src, srcstride, height, r3src, vf
    mova              m9, [scale_8]
    sub             srcq, srcstrideq
    MC_4TAP_FILTER     8, vf, m7, m8
    movu             xm0, [srcq]
    movu             xm1, [srcq + srcstrideq]
    movu             xm6, [srcq + srcstrideq*2]
    vinserti128       m2, m0, xm1, 1
    vinserti128       m3, m1, xm6, 1
    vpunpcklbw        m4, m2, m3
    vpunpckhbw        m5, m2, m3
    lea           r3srcq, [srcstrideq*3]
    add             srcq, r3srcq
    sub          heightd, 2
    jl .tail
ALIGN 32
.loop:
    vpmaddubsw        m0, m4, m7
    vpmaddubsw        m1, m5, m7
    vmovdqu          xm2, [srcq]
    vinserti128       m3, m6, xm2, 1
    vmovdqu          xm6, [srcq + srcstrideq]
    vinserti128       m2, m2, xm6, 1
    vpunpcklbw        m4, m3, m2
    vpunpckhbw        m5, m3, m2
    vpmaddubsw        m2, m4, m8
    vpmaddubsw        m3, m5, m8
    vpaddw            m0, m0, m2
    vpaddw            m1, m1, m3
    vpmulhrsw         m0, m0, m9
    vpmulhrsw         m1, m1, m9
    vpackuswb         m0, m0, m1
    vmovdqu       [dstq], xm0
    vextracti128 [dstq + dststrideq], m0, 1
    lea             dstq, [dstq + dststrideq*2]
    lea             srcq, [srcq + srcstrideq*2]
    sub          heightd, 2
    jge .loop
.tail:
    test         heightd, 1
    jz .done
    vmovdqu          xm2, [srcq]
    vpunpcklbw       xm3, xm6, xm2
    vpunpckhbw       xm2, xm6, xm2
    vpmaddubsw       xm0, xm4, xm7
    vpmaddubsw       xm1, xm5, xm7
    vpmaddubsw       xm3, xm3, xm8
    vpmaddubsw       xm2, xm2, xm8
    vpaddw           xm0, xm0, xm3
    vpaddw           xm1, xm1, xm2
    vpmulhrsw        xm0, xm0, xm9
    vpmulhrsw        xm1, xm1, xm9
    vpackuswb        xm0, xm0, xm1
    vmovdqu       [dstq], xm0
.done:
    RET

cglobal h2656_put_4tap_hv16_8, 7, 8, 16, dst, dststride, src, srcstride, height, hf, vf, r3src
    sub             srcq, srcstrideq
    MC_4TAP_HV_FILTER  8
    mova              m8, [pb_interleave_eo16]
    MC_4TAP_H16_EO8_AVX2 m14, m15
    mova              m4, m0
    add             srcq, srcstrideq
    MC_4TAP_H16_EO8_AVX2 m14, m15
    mova              m5, m0
    add             srcq, srcstrideq
    MC_4TAP_H16_EO8_AVX2 m14, m15
    mova              m6, m0
    add             srcq, srcstrideq
ALIGN 32
.loop:
    MC_4TAP_H16_EO8_AVX2 m14, m15
    mova              m7, m0
    punpcklwd         m0, m4, m5
    punpcklwd         m2, m6, m7
    punpckhwd         m1, m4, m5
    punpckhwd         m3, m6, m7
    pmaddwd           m0, m12
    pmaddwd           m2, m13
    paddd             m0, m2
    psrad             m0, 6
    pmaddwd           m1, m12
    pmaddwd           m3, m13
    paddd             m1, m3
    psrad             m1, 6
    packssdw          m0, m1
    vpermq            m0, m0, 0xD8
    vpshufb           m0, m0, m8
    movu          [dstq], m0
    mova              m4, m5
    mova              m5, m6
    mova              m6, m7
    LOOP_END         dst, src, srcstride
    RET

cglobal h2656_put_uni_4tap_hv16_8, 7, 8, 16, dst, dststride, src, srcstride, height, hf, vf, r3src
    sub             srcq, srcstrideq
    MC_4TAP_HV_FILTER  8
    mova              m8, [scale_8]
    mova             xm9, [pb_interleave_eo8]
    MC_4TAP_H16_EO8_AVX2 m14, m15
    mova              m4, m0
    add             srcq, srcstrideq
    MC_4TAP_H16_EO8_AVX2 m14, m15
    mova              m5, m0
    add             srcq, srcstrideq
    MC_4TAP_H16_EO8_AVX2 m14, m15
    mova              m6, m0
    add             srcq, srcstrideq
ALIGN 32
.loop:
    MC_4TAP_H16_EO8_AVX2 m14, m15
    mova              m7, m0
    punpcklwd         m0, m4, m5
    punpcklwd         m2, m6, m7
    punpckhwd         m1, m4, m5
    punpckhwd         m3, m6, m7
    pmaddwd           m0, m12
    pmaddwd           m2, m13
    paddd             m0, m2
    psrad             m0, 6
    pmaddwd           m1, m12
    pmaddwd           m3, m13
    paddd             m1, m3
    psrad             m1, 6
    packssdw          m0, m1
    pmulhrsw          m0, m8
    vextracti128     xm1, m0, 1
    packuswb         xm0, xm1
    pshufb           xm0, xm9
    movu          [dstq], xm0
    mova              m4, m5
    mova              m5, m6
    mova              m6, m7
    add             dstq, dststrideq
    add             srcq, srcstrideq
    dec          heightd
    jnz .loop
    RET

cglobal h2656_put_8tap_h16_8, 6, 6, 9, dst, dststride, src, srcstride, height, hf
    VPBROADCASTW      m4, [hfq + 0 * 2]
    VPBROADCASTW      m5, [hfq + 1 * 2]
    VPBROADCASTW      m6, [hfq + 2 * 2]
    VPBROADCASTW      m7, [hfq + 3 * 2]
    mova              m8, [pb_interleave_eo16]
ALIGN 16
.loop:
    MC_8TAP_H16_EO8_AVX2 m4, m5, m6, m7
    vpermq            m0, m0, 0xD8
    vpshufb           m0, m0, m8
    movu          [dstq], m0
    LOOP_END         dst, src, srcstride
    RET

cglobal h2656_put_uni_8tap_h16_8, 6, 6, 10, dst, dststride, src, srcstride, height, hf
    VPBROADCASTW      m4, [hfq + 0 * 2]
    VPBROADCASTW      m5, [hfq + 1 * 2]
    VPBROADCASTW      m6, [hfq + 2 * 2]
    VPBROADCASTW      m7, [hfq + 3 * 2]
    mova              m8, [scale_8]
    mova             xm9, [pb_interleave_eo8]
ALIGN 16
.loop:
    MC_8TAP_H16_EO8_AVX2 m4, m5, m6, m7
    vpmulhrsw         m0, m0, m8
    vextracti128     xm1, m0, 1
    vpackuswb        xm0, xm0, xm1
    vpshufb          xm0, xm0, xm9
    movu          [dstq], xm0
    add             dstq, dststrideq
    add             srcq, srcstrideq
    dec          heightd
    jnz .loop
    RET

%macro MC_8TAP_V16_8_BODY_AVX2 1 ; is_uni
    MC_8TAP_FILTER     8, vf
%if %1 != 0
    mova             m11, [scale_8]
%endif
    lea           r3srcq, [srcstrideq*3]
    sub             srcq, r3srcq
    vmovdqu          xm0, [srcq]
    vmovdqu          xm1, [srcq + srcstrideq]
    vmovdqu          xm2, [srcq + srcstrideq*2]
    vmovdqu          xm3, [srcq + r3srcq]
    vinserti128       m0, m0, xm1, 1
    vinserti128       m1, m1, xm2, 1
    vpunpcklbw        m4, m0, m1
    vpunpckhbw        m5, m0, m1
    lea             srcq, [srcq + srcstrideq*4]
    vmovdqu          xm0, [srcq]
    vinserti128       m2, m2, xm3, 1
    vinserti128       m3, m3, xm0, 1
    vpunpcklbw        m6, m2, m3
    vpunpckhbw        m7, m2, m3
    vmovdqu          xm1, [srcq + srcstrideq]
    vmovdqu         xm10, [srcq + srcstrideq*2]
    vinserti128       m0, m0, xm1, 1
    vinserti128       m1, m1, xm10, 1
    vpunpcklbw        m8, m0, m1
    vpunpckhbw        m9, m0, m1
    add             srcq, r3srcq
    sub          heightd, 6
    jl .tail
ALIGN 32
.loop:
    MC_8TAP_V16_2ROWS_AVX2 4, 5, 6, 7, 8, 9, %1
    lea             srcq, [srcq + srcstrideq*2]
    lea             dstq, [dstq + dststrideq*2]
    MC_8TAP_V16_2ROWS_AVX2 6, 7, 8, 9, 4, 5, %1
    lea             srcq, [srcq + srcstrideq*2]
    lea             dstq, [dstq + dststrideq*2]
    MC_8TAP_V16_2ROWS_AVX2 8, 9, 4, 5, 6, 7, %1
    lea             srcq, [srcq + srcstrideq*2]
    lea             dstq, [dstq + dststrideq*2]
    sub          heightd, 6
    jge .loop
.tail:
    add          heightd, 6
    jz .done
    cmp          heightd, 2
    jl .tail1_0
    MC_8TAP_V16_2ROWS_AVX2 4, 5, 6, 7, 8, 9, %1
    lea             srcq, [srcq + srcstrideq*2]
    lea             dstq, [dstq + dststrideq*2]
    sub          heightd, 2
    jz .done
    cmp          heightd, 2
    jl .tail1_1
    MC_8TAP_V16_2ROWS_AVX2 6, 7, 8, 9, 4, 5, %1
    lea             srcq, [srcq + srcstrideq*2]
    lea             dstq, [dstq + dststrideq*2]
    sub          heightd, 2
    jz .done
    MC_8TAP_V16_1ROW_AVX2  8, 9, 4, 5, 6, 7, %1
    RET
.tail1_0:
    MC_8TAP_V16_1ROW_AVX2  4, 5, 6, 7, 8, 9, %1
    RET
.tail1_1:
    MC_8TAP_V16_1ROW_AVX2  6, 7, 8, 9, 4, 5, %1
.done:
    RET
%endmacro

cglobal h2656_put_8tap_v16_8, 7, 7, 16, dst, dststride, src, srcstride, height, r3src, vf
    MC_8TAP_V16_8_BODY_AVX2 0

cglobal h2656_put_uni_8tap_v16_8, 7, 7, 16, dst, dststride, src, srcstride, height, r3src, vf
    MC_8TAP_V16_8_BODY_AVX2 1
%endmacro

%if HAVE_AVX2_EXTERNAL
INIT_YMM avx2

H2656PUT_W16_8_AVX2

H2656PUT_PIXELS  32, 8
H2656PUT_PIXELS  16, 10
H2656PUT_PIXELS  16, 12

H2656PUT_8TAP 32,  8
H2656PUT_8TAP 16, 10
H2656PUT_8TAP 16, 12

H2656PUT_8TAP_HV_8_AVX2  16
H2656PUT_8TAP_HV_8_AVX2  32
H2656PUT_8TAP_HV_8_AVX2  64
H2656PUT_8TAP_HV_8_AVX2 128
H2656PUT_8TAP_HV 16, 10
H2656PUT_8TAP_HV 16, 12

H2656PUT_4TAP 32,  8
H2656PUT_4TAP 16, 10
H2656PUT_4TAP 16, 12

H2656PUT_4TAP_HV 32, 8
H2656PUT_4TAP_HV 16, 10
H2656PUT_4TAP_HV 16, 12

%endif

%endif
