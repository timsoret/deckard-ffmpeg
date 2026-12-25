;*****************************************************************************
;* MMX/SSE2/SSSE3-optimized H.264 QPEL code
;*****************************************************************************
;* Copyright (c) 2004-2005 Michael Niedermayer, Loren Merritt
;* Copyright (C) 2012 Daniel Kang
;*
;* Authors: Daniel Kang <daniel.d.kang@gmail.com>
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

cextern pw_16
cextern pw_5
cextern pb_0

SECTION .text

; void ff_avg_pixels4_mmxext(uint8_t *block, const uint8_t *pixels,
;                            ptrdiff_t line_size)
INIT_MMX mmxext
cglobal avg_pixels4, 3,4
    lea          r3, [r2*3]
    movh         m0, [r1]
    movh         m1, [r1+r2]
    movh         m2, [r1+r2*2]
    movh         m3, [r1+r3]
    pavgb        m0, [r0]
    pavgb        m1, [r0+r2]
    pavgb        m2, [r0+r2*2]
    pavgb        m3, [r0+r3]
    movh       [r0], m0
    movh    [r0+r2], m1
    movh  [r0+r2*2], m2
    movh    [r0+r3], m3
    RET

; Zero-MMX SSE2 4x4 fullpel avg (replaces 1997 mmxext -> zero emms!)
INIT_XMM sse2
cglobal avg_pixels4, 3,4,4
    lea          r3, [r2*3]
    movd         m0, [r1]
    movd         m1, [r1+r2]
    movd         m2, [r1+r2*2]
    movd         m3, [r1+r3]
    punpckldq    m0, m1
    punpckldq    m2, m3
    punpcklqdq   m0, m2
    movd         m1, [r0]
    movd         m2, [r0+r2]
    movd         m3, [r0+r2*2]
    punpckldq    m1, m2
    movd         m2, [r0+r3]
    punpckldq    m3, m2
    punpcklqdq   m1, m3
    pavgb        m0, m1
    movd       [r0], m0
    pshufd       m1, m0, 1
    pshufd       m2, m0, 2
    pshufd       m3, m0, 3
    movd    [r0+r2], m1
    movd  [r0+r2*2], m2
    movd    [r0+r3], m3
    RET

%macro op_avgh 3
    movh   %3, %2
    pavgb  %1, %3
    movh   %2, %1
%endmacro

%macro op_avg 2-3
    pavgb  %1, %2
    mova   %2, %1
%endmacro

%macro op_puth 2-3
    movh   %2, %1
%endmacro

%macro op_put 2-3
    mova   %2, %1
%endmacro

; void ff_put/avg_pixels4x4_l2_mmxext(uint8_t *dst, const uint8_t *src1, const uint8_t *src2,
;                                     ptrdiff_t stride)
%macro PIXELS4_L2 1
%define OP op_%1h
cglobal %1_pixels4x4_l2, 4,4
    mova         m0, [r1]
    mova         m1, [r1+r3]
    lea          r1, [r1+2*r3]
    pavgb        m0, [r2]
    pavgb        m1, [r2+4]
    OP           m0, [r0], m3
    OP           m1, [r0+r3], m3
    lea          r0, [r0+2*r3]
    mova         m0, [r1]
    mova         m1, [r1+r3]
    pavgb        m0, [r2+8]
    pavgb        m1, [r2+12]
    OP           m0, [r0], m3
    OP           m1, [r0+r3], m3
    RET
%endmacro

INIT_MMX mmxext
PIXELS4_L2 put
PIXELS4_L2 avg

%macro QPEL4_H_LOWPASS_OP 1
cglobal %1_h264_qpel4_h_lowpass, 4,5 ; dst, src, dstStride, srcStride
    pxor          m7, m7
    mova          m4, [pw_5]
    mova          m5, [pw_16]
    mov          r4d, 4
.loop:
    movh          m1, [r1-1]
    movh          m2, [r1+0]
    movh          m3, [r1+1]
    movh          m0, [r1+2]
    punpcklbw     m1, m7
    punpcklbw     m2, m7
    punpcklbw     m3, m7
    punpcklbw     m0, m7
    paddw         m1, m0
    paddw         m2, m3
    movh          m0, [r1-2]
    movh          m3, [r1+3]
    punpcklbw     m0, m7
    punpcklbw     m3, m7
    paddw         m0, m3
    psllw         m2, 2
    psubw         m2, m1
    pmullw        m2, m4
    paddw         m0, m5
    paddw         m0, m2
    psraw         m0, 5
    packuswb      m0, m0
    op_%1h        m0, [r0], m6
    add           r0, r2
    add           r1, r3
    dec          r4d
    jg         .loop
    RET
%endmacro

INIT_MMX mmxext
QPEL4_H_LOWPASS_OP put
QPEL4_H_LOWPASS_OP avg

%macro QPEL8_H_LOWPASS_OP_XMM 1
cglobal %1_h264_qpel8_h_lowpass, 4,5,8 ; dst, src, dstStride, srcStride
    mov          r4d, 8
    pxor          m7, m7
    mova          m6, [pw_5]
.loop:
    movu          m1, [r1-2]
    mova          m0, m1
    punpckhbw     m1, m7
    punpcklbw     m0, m7
    mova          m2, m1
    mova          m3, m1
    mova          m4, m1
    mova          m5, m1
    palignr       m4, m0, 2
    palignr       m3, m0, 4
    palignr       m2, m0, 6
    palignr       m1, m0, 8
    palignr       m5, m0, 10
    paddw         m0, m5
    paddw         m2, m3
    paddw         m1, m4
    psllw         m2, 2
    psubw         m2, m1
    paddw         m0, [pw_16]
    pmullw        m2, m6
    paddw         m2, m0
    psraw         m2, 5
    packuswb      m2, m2
    op_%1h        m2, [r0], m4
    add           r1, r3
    add           r0, r2
    dec          r4d
    jne        .loop
    RET
%endmacro

INIT_XMM ssse3
QPEL8_H_LOWPASS_OP_XMM put
QPEL8_H_LOWPASS_OP_XMM avg


%macro QPEL4_H_LOWPASS_L2_OP 1
cglobal %1_h264_qpel4_h_lowpass_l2, 5,6 ; dst, src, src2, dstStride, srcStride
    pxor          m7, m7
    mova          m4, [pw_5]
    mova          m5, [pw_16]
    mov          r5d, 4
.loop:
    movh          m1, [r1-1]
    movh          m2, [r1+0]
    movh          m3, [r1+1]
    movh          m0, [r1+2]
    punpcklbw     m1, m7
    punpcklbw     m2, m7
    punpcklbw     m3, m7
    punpcklbw     m0, m7
    paddw         m1, m0
    paddw         m2, m3
    movh          m0, [r1-2]
    movh          m3, [r1+3]
    punpcklbw     m0, m7
    punpcklbw     m3, m7
    paddw         m0, m3
    psllw         m2, 2
    psubw         m2, m1
    pmullw        m2, m4
    paddw         m0, m5
    paddw         m0, m2
    movh          m3, [r2]
    psraw         m0, 5
    packuswb      m0, m0
    pavgb         m0, m3
    op_%1h        m0, [r0], m6
    add           r0, r3
    add           r1, r3
    add           r2, r4
    dec          r5d
    jg         .loop
    RET
%endmacro

INIT_MMX mmxext
QPEL4_H_LOWPASS_L2_OP put
QPEL4_H_LOWPASS_L2_OP avg


%macro QPEL8_H_LOWPASS_L2_OP 1
cglobal %1_h264_qpel8_h_lowpass_l2, 5,6,6 ; dst, src, src2, dstStride, srcStride
    mova          m3, [pw_16]
    mov          r5d, 8
    pxor          m5, m5
    mova          m4, [pw_5]
.loop:
    movh          m0, [r1]
    movh          m1, [r1+1]
    punpcklbw     m0, m5
    punpcklbw     m1, m5
    paddw         m0, m1
    psllw         m0, 2
    movh          m1, [r1-1]
    movh          m2, [r1+2]
    punpcklbw     m1, m5
    punpcklbw     m2, m5
    paddw         m1, m2
    psubw         m0, m1
    pmullw        m0, m4
    movh          m1, [r1-2]
    movh          m2, [r1+3]
    punpcklbw     m1, m5
    punpcklbw     m2, m5
    paddw         m0, m1
    paddw         m0, m2
    paddw         m0, m3
    psraw         m0, 5
    packuswb      m0, m5
    movh          m2, [r2]
    pavgb         m0, m2
    op_%1h        m0, [r0], m2
    add           r0, r3
    add           r1, r3
    add           r2, r4
    dec          r5d
    jg         .loop
    RET
%endmacro

INIT_XMM sse2
QPEL8_H_LOWPASS_L2_OP put
QPEL8_H_LOWPASS_L2_OP avg


%macro QPEL16_H_LOWPASS_L2 1
%if ARCH_X86_64
cglobal %1_h264_qpel16_h_lowpass_l2, 5,6,9 ; dst, src, src2, dstStride, srcStride
    mova          m8, [pw_16]
%define PW_16 m8
%else
cglobal %1_h264_qpel16_h_lowpass_l2, 5,6,8 ; dst, src, src2, dstStride, srcStride
%define PW_16 [pw_16]
%endif
    mov          r5d, 16
    pxor          m7, m7
    mova          m6, [pw_5]
.loop:
    movu          m0, [r1]
    movu          m2, [r1+1]
    mova          m1, m0
    mova          m3, m2
    punpcklbw     m0, m7
    punpcklbw     m2, m7
    punpckhbw     m1, m7
    punpckhbw     m3, m7
    paddw         m0, m2
    paddw         m1, m3
    psllw         m0, 2
    psllw         m1, 2
    movu          m2, [r1-1]
    movu          m4, [r1+2]
    mova          m3, m2
    mova          m5, m4
    punpcklbw     m2, m7
    punpcklbw     m4, m7
    punpckhbw     m3, m7
    punpckhbw     m5, m7
    paddw         m2, m4
    paddw         m3, m5
    psubw         m0, m2
    psubw         m1, m3
    pmullw        m0, m6
    pmullw        m1, m6
    movu          m2, [r1-2]
    movu          m4, [r1+3]
    mova          m3, m2
    mova          m5, m4
    punpcklbw     m2, m7
    punpcklbw     m4, m7
    punpckhbw     m3, m7
    punpckhbw     m5, m7
    paddw         m2, m4
    paddw         m3, m5
    paddw         m0, m2
    paddw         m1, m3
    paddw         m0, PW_16
    paddw         m1, PW_16
    psraw         m0, 5
    psraw         m1, 5
    packuswb      m0, m1
    movu          m4, [r2]
    pavgb         m0, m4
    op_%1         m0, [r0], m4
    add           r0, r3
    add           r1, r3
    add           r2, r4
    dec          r5d
    jg         .loop
    RET
%endmacro

INIT_XMM sse2
QPEL16_H_LOWPASS_L2 put
QPEL16_H_LOWPASS_L2 avg


%macro QPEL8_H_LOWPASS_L2_OP_XMM 1
cglobal %1_h264_qpel8_h_lowpass_l2, 5,6,8 ; dst, src, src2, dstStride, src2Stride
    mov          r5d, 8
    pxor          m7, m7
    mova          m6, [pw_5]
.loop:
    lddqu         m1, [r1-2]
    mova          m0, m1
    punpckhbw     m1, m7
    punpcklbw     m0, m7
    mova          m2, m1
    mova          m3, m1
    mova          m4, m1
    mova          m5, m1
    palignr       m4, m0, 2
    palignr       m3, m0, 4
    palignr       m2, m0, 6
    palignr       m1, m0, 8
    palignr       m5, m0, 10
    paddw         m0, m5
    paddw         m2, m3
    paddw         m1, m4
    psllw         m2, 2
    movh          m3, [r2]
    psubw         m2, m1
    paddw         m0, [pw_16]
    pmullw        m2, m6
    paddw         m2, m0
    psraw         m2, 5
    packuswb      m2, m2
    pavgb         m2, m3
    op_%1h        m2, [r0], m4
    add           r1, r3
    add           r0, r3
    add           r2, r4
    dec          r5d
    jg         .loop
    RET
%endmacro

INIT_XMM ssse3
QPEL8_H_LOWPASS_L2_OP_XMM put
QPEL8_H_LOWPASS_L2_OP_XMM avg


; All functions that call this are required to have function arguments of
; dst, src, dstStride, srcStride
%macro FILT_V 1-2
%ifnidn %2, last
    mova      m6, m2
%else
    SWAP       6, 2
%endif
    movh      m5, [r1]
    paddw     m6, m3
    psllw     m6, 2
    psubw     m6, m1
    psubw     m6, m4
    punpcklbw m5, m7
    pmullw    m6, [pw_5]
    paddw     m0, [pw_16]
    add       r1, r3
    paddw     m0, m5
    paddw     m6, m0
    psraw     m6, 5
    packuswb  m6, m6
    op_%1h    m6, [r0], m0 ; 1
%ifnidn %2, last
    add       r0, r2
%endif
    SWAP       0, 1, 2, 3, 4, 5
%endmacro

%macro QPEL4_V_LOWPASS_OP 1
cglobal %1_h264_qpel4_v_lowpass, 4,4 ; dst, src, dstStride, srcStride
    sub           r1, r3
    sub           r1, r3
    pxor          m7, m7
    movh          m0, [r1]
    movh          m1, [r1+r3]
    lea           r1, [r1+2*r3]
    movh          m2, [r1]
    movh          m3, [r1+r3]
    lea           r1, [r1+2*r3]
    movh          m4, [r1]
    add           r1, r3
    punpcklbw     m0, m7
    punpcklbw     m1, m7
    punpcklbw     m2, m7
    punpcklbw     m3, m7
    punpcklbw     m4, m7
    FILT_V        %1
    FILT_V        %1
    FILT_V        %1
    FILT_V        %1, last
    RET
%endmacro

INIT_MMX mmxext
QPEL4_V_LOWPASS_OP put
QPEL4_V_LOWPASS_OP avg



%macro QPEL8OR16_V_LOWPASS_OP 1
cglobal %1_h264_qpel8or16_v_lowpass, 5,5,8 ; dst, src, dstStride, srcStride, h
    sub           r1, r3
    sub           r1, r3
    pxor          m7, m7
    movh          m0, [r1]
    movh          m1, [r1+r3]
    lea           r1, [r1+2*r3]
    movh          m2, [r1]
    movh          m3, [r1+r3]
    lea           r1, [r1+2*r3]
    movh          m4, [r1]
    add           r1, r3
    punpcklbw     m0, m7
    punpcklbw     m1, m7
    punpcklbw     m2, m7
    punpcklbw     m3, m7
    punpcklbw     m4, m7
    FILT_V        %1
    FILT_V        %1
    FILT_V        %1
    FILT_V        %1
    FILT_V        %1
    FILT_V        %1
    FILT_V        %1
    FILT_V        %1
    cmp          r4d, 16
    jne         .end
    FILT_V        %1
    FILT_V        %1
    FILT_V        %1
    FILT_V        %1
    FILT_V        %1
    FILT_V        %1
    FILT_V        %1
    FILT_V        %1, last
.end:
    RET
%endmacro

INIT_XMM sse2
QPEL8OR16_V_LOWPASS_OP put
QPEL8OR16_V_LOWPASS_OP avg


; All functions that use this are required to have args:
; src, tmp, srcSize
%macro FILT_HV 1-2 ; offset, last
%ifnidn %2, last
    mova           m6, m2
%else
    SWAP            2, 6
%endif
    movh           m5, [r0]
    paddw          m6, m3
    psllw          m6, 2
    paddw          m0, [pw_16]
    psubw          m6, m1
    psubw          m6, m4
    punpcklbw      m5, m7
    pmullw         m6, [pw_5]
    paddw          m0, m5
%ifnidn %2, last
    add            r0, r2
%endif
    paddw          m6, m0
    mova      [r1+%1], m6
    SWAP            0, 1, 2, 3, 4, 5
%endmacro

INIT_MMX mmxext
cglobal put_h264_qpel4_hv_lowpass_v, 3,5 ; src, tmp, srcStride
    mov          r4d, 3
    mov           r3, r0
    pxor          m7, m7
.loop:
    movh          m0, [r0]
    movh          m1, [r0+r2]
    lea           r0, [r0+2*r2]
    movh          m2, [r0]
    movh          m3, [r0+r2]
    lea           r0, [r0+2*r2]
    movh          m4, [r0]
    add           r0, r2
    punpcklbw     m0, m7
    punpcklbw     m1, m7
    punpcklbw     m2, m7
    punpcklbw     m3, m7
    punpcklbw     m4, m7
    FILT_HV       0*24
    FILT_HV       1*24
    FILT_HV       2*24
    FILT_HV       3*24, last
    add           r3, 4
    add           r1, 8
    mov           r0, r3
    dec          r4d
    jnz        .loop
    RET

%macro QPEL4_HV1_LOWPASS_OP 1
cglobal %1_h264_qpel4_hv_lowpass_h, 3,4 ; tmp, dst, dstStride
    mov          r3d, 4
.loop:
    mova          m0, [r0]
    paddw         m0, [r0+10]
    mova          m1, [r0+2]
    paddw         m1, [r0+8]
    mova          m2, [r0+4]
    paddw         m2, [r0+6]
    psubw         m0, m1
    psraw         m0, 2
    psubw         m0, m1
    paddsw        m0, m2
    psraw         m0, 2
    paddw         m0, m2
    psraw         m0, 6
    packuswb      m0, m0
    op_%1h        m0, [r1], m7
    add           r0, 24
    add           r1, r2
    dec          r3d
    jnz        .loop
    RET
%endmacro

INIT_MMX mmxext
QPEL4_HV1_LOWPASS_OP put
QPEL4_HV1_LOWPASS_OP avg

INIT_XMM sse2
cglobal put_h264_qpel8or16_hv1_lowpass_op, 4,4,8 ; src, tmp, srcStride, size
    pxor          m7, m7
    movh          m0, [r0]
    movh          m1, [r0+r2]
    lea           r0, [r0+2*r2]
    movh          m2, [r0]
    movh          m3, [r0+r2]
    lea           r0, [r0+2*r2]
    movh          m4, [r0]
    add           r0, r2
    punpcklbw     m0, m7
    punpcklbw     m1, m7
    punpcklbw     m2, m7
    punpcklbw     m3, m7
    punpcklbw     m4, m7
    FILT_HV     0*48
    FILT_HV     1*48
    FILT_HV     2*48
    FILT_HV     3*48
    FILT_HV     4*48
    FILT_HV     5*48
    FILT_HV     6*48
    FILT_HV     7*48
    cmp          r3d, 16
    jne         .end
    FILT_HV     8*48
    FILT_HV     9*48
    FILT_HV    10*48
    FILT_HV    11*48
    FILT_HV    12*48
    FILT_HV    13*48
    FILT_HV    14*48
    FILT_HV    15*48, last
.end:
    RET

%macro HV2_LOWPASS 2
    mova          %1, [r1+%2]
    movu          m1, [r1+2+%2]
    movu          m3, [r1+10+%2]
    movu          m4, [r1+8+%2]
    movu          m2, [r1+4+%2]
    paddw         %1, m3
    movu          m3, [r1+6+%2]
    paddw         m1, m4
    psubw         %1, m1
    psraw         %1, 2
    paddw         m2, m3
    psubw         %1, m1
    paddsw        %1, m2
    psraw         %1, 2
    paddw         %1, m2
    psraw         %1, 6
%endmacro

%macro QPEL8AND16_HV2_LOWPASS_OP 1
cglobal %1_h264_qpel8_hv2_lowpass, 3,4,6 ; dst, tmp, dstStride
    mov          r3d, 8
.loop:
    HV2_LOWPASS   m0, 0
    packuswb      m0, m0
    op_%1h        m0, [r0], m3
    add           r1, 48
    add           r0, r2
    dec          r3d
    jne        .loop
    RET

cglobal %1_h264_qpel16_hv2_lowpass, 3,4,6 ; dst, tmp, dstStride
    mov          r3d, 16
.loop:
    HV2_LOWPASS   m0, 0
    HV2_LOWPASS   m5, 16
    packuswb      m0, m5
    op_%1         m0, [r0], m3
    add           r1, 48
    add           r0, r2
    dec          r3d
    jne        .loop
    RET
%endmacro

INIT_XMM sse2
QPEL8AND16_HV2_LOWPASS_OP put
QPEL8AND16_HV2_LOWPASS_OP avg

%macro QPEL8OR16_HV2_LOWPASS_OP_XMM 1
cglobal %1_h264_qpel8_hv2_lowpass, 3,4,6 ; dst, tmp, dstStride
    mov          r3d, 8
.loop:
    mova          m1, [r1+16]
    mova          m0, [r1]
    mova          m2, m1
    mova          m3, m1
    mova          m4, m1
    mova          m5, m1
    palignr       m5, m0, 10
    palignr       m4, m0, 8
    palignr       m3, m0, 6
    palignr       m2, m0, 4
    palignr       m1, m0, 2
    paddw         m0, m5
    paddw         m1, m4
    paddw         m2, m3
    psubw         m0, m1
    psraw         m0, 2
    psubw         m0, m1
    paddsw        m0, m2
    psraw         m0, 2
    paddw         m0, m2
    psraw         m0, 6
    packuswb      m0, m0
    op_%1h        m0, [r0], m5
    add           r1, 48
    add           r0, r2
    dec          r3d
    jne        .loop
    RET

cglobal %1_h264_qpel16_hv2_lowpass, 3,4,8 ; dst, tmp, dstStride
    mov          r3d, 16
.loop:
    mova          m4, [r1+32]
    mova          m5, [r1+16]
    mova          m7, [r1]
    mova          m3, m4
    mova          m2, m4
    mova          m1, m4
    mova          m0, m4
    palignr       m0, m5, 10
    palignr       m1, m5, 8
    palignr       m2, m5, 6
    palignr       m3, m5, 4
    palignr       m4, m5, 2
    paddw         m0, m5
    paddw         m1, m4
    paddw         m2, m3
    mova          m6, m5
    mova          m4, m5
    mova          m3, m5
    palignr       m4, m7, 8
    palignr       m6, m7, 2
    palignr       m3, m7, 10
    paddw         m4, m6
    mova          m6, m5
    palignr       m5, m7, 6
    palignr       m6, m7, 4
    paddw         m3, m7
    paddw         m5, m6
    psubw         m0, m1
    psubw         m3, m4
    psraw         m0, 2
    psraw         m3, 2
    psubw         m0, m1
    psubw         m3, m4
    paddsw        m0, m2
    paddsw        m3, m5
    psraw         m0, 2
    psraw         m3, 2
    paddw         m0, m2
    paddw         m3, m5
    psraw         m0, 6
    psraw         m3, 6
    packuswb      m3, m0
    op_%1         m3, [r0], m7
    add           r1, 48
    add           r0, r2
    dec          r3d
    jne        .loop
    RET
%endmacro

INIT_XMM ssse3
QPEL8OR16_HV2_LOWPASS_OP_XMM put
QPEL8OR16_HV2_LOWPASS_OP_XMM avg


%macro PIXELS4_L2_SHIFT5 1
cglobal %1_pixels4_l2_shift5,4,4 ; dst, src16, src8, dstStride
    mova          m0, [r1]
    mova          m1, [r1+24]
    psraw         m0, 5
    psraw         m1, 5
    packuswb      m0, m0
    packuswb      m1, m1
    pavgb         m0, [r2]
    pavgb         m1, [r2+4]
    op_%1h        m0, [r0], m4
    op_%1h        m1, [r0+r3], m5
    lea           r0, [r0+r3*2]
    mova          m0, [r1+48]
    mova          m1, [r1+72]
    psraw         m0, 5
    psraw         m1, 5
    packuswb      m0, m0
    packuswb      m1, m1
    pavgb         m0, [r2+2*4]
    pavgb         m1, [r2+3*4]
    op_%1h        m0, [r0], m4
    op_%1h        m1, [r0+r3], m5
    RET
%endmacro

INIT_MMX mmxext
PIXELS4_L2_SHIFT5 put
PIXELS4_L2_SHIFT5 avg

%macro PIXELS8_L2_SHIFT5 1
cglobal %1_pixels8_l2_shift5, 5, 5, 3 ; dst, src16, src8, dstStride
    mov          r4d, 8
.loop:
    movu          m0, [r1]
    movu          m1, [r1+48]
    psraw         m0, 5
    psraw         m1, 5
    packuswb      m0, m1
    pavgb         m0, [r2]
    pshufd        m1, m0, 0xee ; low half of m1 is high half of m0
    op_%1h        m0, [r0], m2
    op_%1h        m1, [r0+r3], m2
    add           r1, 48*2
    add           r2, 8*2
    lea           r0, [r0+2*r3]
    sub          r4d, 2
    jne        .loop
    RET
%endmacro

%macro PIXELS16_L2_SHIFT5 2
cglobal %1_pixels%2_l2_shift5, 5, 5, 4 ; dst, src16, src8, dstStride
    mov          r4d, %2
.loop:
    movu          m0, [r1]
    movu          m1, [r1+%2]
    movu          m2, [r1+48]
    movu          m3, [r1+48+%2]
    psraw         m0, 5
    psraw         m1, 5
    psraw         m2, 5
    psraw         m3, 5
    packuswb      m0, m1
    packuswb      m2, m3
    pavgb         m0, [r2]
    pavgb         m2, [r2+%2]
    op_%1         m0, [r0], m1
    op_%1         m2, [r0+r3], m1
    lea           r2, [r2+2*%2]
    add           r1, 48*2
    lea           r0, [r0+2*r3]
    sub          r4d, 2
    jne        .loop
    RET
%endmacro

INIT_XMM sse2
PIXELS8_L2_SHIFT5 put
PIXELS8_L2_SHIFT5 avg

PIXELS16_L2_SHIFT5 put, 16
PIXELS16_L2_SHIFT5 avg, 16

%if ARCH_X86_64
%macro QPEL16_H_LOWPASS_L2_OP 1
cglobal %1_h264_qpel16_h_lowpass_l2, 5, 6, 16 ; dst, src, src2, dstStride, src2Stride
    mov          r5d, 16
    pxor         m15, m15
    mova         m14, [pw_5]
    mova         m13, [pw_16]
.loop:
    lddqu         m1, [r1+6]
    lddqu         m7, [r1-2]
    mova          m0, m1
    punpckhbw     m1, m15
    punpcklbw     m0, m15
    punpcklbw     m7, m15
    mova          m2, m1
    mova          m6, m0
    mova          m3, m1
    mova          m8, m0
    mova          m4, m1
    mova          m9, m0
    mova         m12, m0
    mova         m11, m1
    palignr      m11, m0, 10
    palignr      m12, m7, 10
    palignr       m4, m0, 2
    palignr       m9, m7, 2
    palignr       m3, m0, 4
    palignr       m8, m7, 4
    palignr       m2, m0, 6
    palignr       m6, m7, 6
    paddw        m11, m0
    palignr       m1, m0, 8
    palignr       m0, m7, 8
    paddw         m7, m12
    paddw         m2, m3
    paddw         m6, m8
    paddw         m1, m4
    paddw         m0, m9
    psllw         m2, 2
    psllw         m6, 2
    psubw         m2, m1
    psubw         m6, m0
    paddw        m11, m13
    paddw         m7, m13
    pmullw        m2, m14
    pmullw        m6, m14
    lddqu         m3, [r2]
    paddw         m2, m11
    paddw         m6, m7
    psraw         m2, 5
    psraw         m6, 5
    packuswb      m6, m2
    pavgb         m6, m3
    op_%1         m6, [r0], m11
    add           r1, r3
    add           r0, r3
    add           r2, r4
    dec          r5d
    jg         .loop
    RET
%endmacro

INIT_XMM ssse3
QPEL16_H_LOWPASS_L2_OP put
QPEL16_H_LOWPASS_L2_OP avg

%if HAVE_AVX2_EXTERNAL

SECTION_RODATA 32
pw_5_y:    times 16 dw 5
pw_16_y:   times 16 dw 16
pb_1_m5:   times 16 db  1, -5
pb_20_20:  times 16 db 20, 20
pb_m5_1:   times 16 db -5,  1
; In-lane shuffles for [lane(-2..13)] (used by qpel8 and qpel16 overlapped-lane HV/mc21/mc23)
shuf_h_a:  times 2 db 0,1, 1,2, 2,3, 3,4, 4,5, 5,6, 6,7, 7,8
shuf_h_b:  times 2 db 2,3, 3,4, 4,5, 5,6, 6,7, 7,8, 8,9, 9,10
shuf_h_c:  times 2 db 4,5, 5,6, 6,7, 7,8, 8,9, 9,10, 10,11, 11,12
; Exact 21-byte footprint shuffles for qpel16 H: lane0=src[-2..13], lane1=src[+3..+18]
shuf_h16_a: db 0,1, 1,2, 2,3, 3,4, 4,5, 5,6, 6,7, 7,8
            db 3,4, 4,5, 5,6, 6,7, 7,8, 8,9, 9,10, 10,11
shuf_h16_b: db 2,3, 3,4, 4,5, 5,6, 6,7, 7,8, 8,9, 9,10
            db 5,6, 6,7, 7,8, 8,9, 9,10, 10,11, 11,12, 12,13
shuf_h16_c: db 4,5, 5,6, 6,7, 7,8, 8,9, 9,10, 10,11, 11,12
            db 7,8, 8,9, 9,10, 10,11, 11,12, 12,13, 13,14, 14,15
; Exact 9-byte footprint shuffles for qpel4 H (2 rows/lane: [r0(-2..5)|r1(-2..5)] & [r0(-1..6)|r1(-1..6)])
shuf_4_a:  times 2 db 0,1, 1,2, 2,3, 3,4, 8,9, 9,10, 10,11, 11,12
shuf_4_b:  times 2 db 2,3, 3,4, 4,5, 5,6, 10,11, 11,12, 12,13, 13,14
shuf_4_c:  times 2 db 3,4, 4,5, 5,6, 6,7, 11,12, 12,13, 13,14, 14,15

SECTION .text

; ============================================================================
; 8-BIT QPEL16 COMPLETE FUSED AVX2 (vpmaddubsw, ZERO stack, ZERO STLF!)
; ============================================================================

; Compute 16 horizontal 6-tap halfpel int16_t words from [%1] (exact 21B footprint [-2..+18]) -> m%2
%macro H16_FILT_W_AVX2 5 ; src_expr, dst_idx, t1_idx, t2_idx, t3_idx
    vmovdqu     xm%3, [%1-2]
    vinserti128  m%3, m%3, [%1+3], 1
    vpshufb      m%2, m%3, [shuf_h16_a]
    vpshufb      m%4, m%3, [shuf_h16_b]
    vpshufb      m%5, m%3, [shuf_h16_c]
    vpmaddubsw   m%2, m%2, [pb_1_m5]
    vpmaddubsw   m%4, m%4, [pb_20_20]
    vpmaddubsw   m%5, m%5, [pb_m5_1]
    vpaddw       m%2, m%2, m%5
    vpaddw       m%4, m%4, [pw_16_y]
    vpaddw       m%2, m%2, m%4
    vpsraw       m%2, m%2, 5
%endmacro

%macro STORE_2ROWS16_AVX2 4 ; op, dst, stride, tmp_xm (in: m0 = [row0(16B) | row1(16B)])
    vextracti128  %4, m0, 1
%ifidn %1, avg
    vpavgb       xm0, xm0, [%2]
    vpavgb        %4, %4, [%2+%3]
%endif
    vmovdqu     [%2], xm0
    vmovdqu  [%2+%3], %4
%endmacro

%macro QPEL16_MC20_AVX2 1
cglobal %1_h264_qpel16_mc20, 3,4,8 ; dst, src, stride
    mov          r3d, 8
ALIGN 16
.loop:
    H16_FILT_W_AVX2 r1,    0, 1, 2, 3
    H16_FILT_W_AVX2 r1+r2, 4, 5, 6, 7
    vpackuswb     m0, m0, m4
    vpermq        m0, m0, 0xD8
    STORE_2ROWS16_AVX2 %1, r0, r2, xm1
    lea           r0, [r0+2*r2]
    lea           r1, [r1+2*r2]
    dec          r3d
    jg         .loop
    RET
%endmacro

%macro QPEL16_MC10_30_AVX2 1
cglobal %1_h264_qpel16_mc30, 3,5,8
    lea           r4, [r1+1]
    jmp %1_h264_qpel16_mc10_avx2_body

cglobal %1_h264_qpel16_mc10, 3,5,8
    mov           r4, r1
%1_h264_qpel16_mc10_avx2_body:
    mov          r3d, 8
ALIGN 16
.loop:
    H16_FILT_W_AVX2 r1,    0, 1, 2, 3
    H16_FILT_W_AVX2 r1+r2, 4, 5, 6, 7
    vpackuswb     m0, m0, m4
    vpermq        m0, m0, 0xD8
    vextracti128 xm1, m0, 1
    vpavgb       xm0, xm0, [r4]
    vpavgb       xm1, xm1, [r4+r2]
%ifidn %1, avg
    vpavgb       xm0, xm0, [r0]
    vpavgb       xm1, xm1, [r0+r2]
%endif
    vmovdqu     [r0], xm0
    vmovdqu  [r0+r2], xm1
    lea           r0, [r0+2*r2]
    lea           r1, [r1+2*r2]
    lea           r4, [r4+2*r2]
    dec          r3d
    jg         .loop
    RET
%endmacro

; Preload 5 rows (src-2*s .. src+2*s) into pair-YMMs m0..m3 and raw row+2 in m4
; Each raw row m_k has [cols 0..7, X | cols 8..15, X] via vmovdqu + vpermq 0x10
%macro PRELOAD_V16_PAIRS_AVX2 0 ; in: r1=src, r2=stride; out: r1=src+3*s, m0=P0, m1=P1, m2=P2, m3=P3, m4=r4
    sub           r1, r2
    sub           r1, r2
    vmovdqu      xm0, [r1]
    vmovdqu      xm1, [r1+r2]
    lea           r1, [r1+2*r2]
    vmovdqu      xm2, [r1]
    vmovdqu      xm3, [r1+r2]
    lea           r1, [r1+2*r2]
    vmovdqu      xm4, [r1]
    add           r1, r2
    vpermq        m0, m0, 0x10
    vpermq        m1, m1, 0x10
    vpermq        m2, m2, 0x10
    vpermq        m3, m3, 0x10
    vpermq        m4, m4, 0x10
    vpunpcklbw    m0, m0, m1              ; P0 = (r0, r1)
    vpunpcklbw    m1, m1, m2              ; P1 = (r1, r2)
    vpunpcklbw    m2, m2, m3              ; P2 = (r2, r3)
    vpunpcklbw    m3, m3, m4              ; P3 = (r3, r4)
%endmacro

; Compute 2 vertical 16-pixel rows into m7=[row0(16B) | row1(16B)], advancing P0..P3, r4
; Uses: m0..m4 (live), m5, m6, m7, m8, m9 (scratch)
%macro V16_2ROWS_STEP_AVX2 0
    vmovdqu      xm5, [r1]
    vpermq        m5, m5, 0x10
    vpunpcklbw    m6, m4, m5              ; P4 = (r4, r5)
    vpmaddubsw    m7, m0, [pb_1_m5]
    vpmaddubsw    m8, m2, [pb_20_20]
    vpmaddubsw    m9, m6, [pb_m5_1]
    vpaddw        m7, m7, m9
    vpaddw        m8, m8, [pw_16_y]
    vpaddw        m7, m7, m8
    vpsraw        m7, m7, 5               ; row 0 (16 words)

    vmovdqu      xm4, [r1+r2]
    vpermq        m4, m4, 0x10            ; r6 -> becomes new r4
    vpunpcklbw    m5, m5, m4              ; P5 = (r5, r6)
    vpmaddubsw    m8, m1, [pb_1_m5]
    vpmaddubsw    m9, m3, [pb_20_20]
    vpmaddubsw    m0, m5, [pb_m5_1]
    vpaddw        m8, m8, m0
    vpaddw        m9, m9, [pw_16_y]
    vpaddw        m8, m8, m9
    vpsraw        m8, m8, 5               ; row 1 (16 words)

    vpackuswb     m7, m7, m8
    vpermq        m7, m7, 0xD8            ; [v_row0(16B) | v_row1(16B)]

    vmovdqa       m0, m2
    vmovdqa       m1, m3
    vmovdqa       m2, m6
    vmovdqa       m3, m5
%endmacro

%macro QPEL16_MC02_AVX2 1
cglobal %1_h264_qpel16_mc02, 3,4,10 ; dst, src, stride
    PRELOAD_V16_PAIRS_AVX2
    mov          r3d, 8
ALIGN 16
.loop:
    V16_2ROWS_STEP_AVX2
    vextracti128 xm8, m7, 1
%ifidn %1, avg
    vpavgb       xm7, xm7, [r0]
    vpavgb       xm8, xm8, [r0+r2]
%endif
    vmovdqu     [r0], xm7
    vmovdqu  [r0+r2], xm8
    lea           r1, [r1+2*r2]
    lea           r0, [r0+2*r2]
    dec          r3d
    jg         .loop
    RET
%endmacro

%macro QPEL16_MC01_03_AVX2 1
cglobal %1_h264_qpel16_mc03, 3,5,10
    lea           r4, [r1+r2]
    jmp %1_h264_qpel16_mc01_avx2_body

cglobal %1_h264_qpel16_mc01, 3,5,10
    mov           r4, r1
%1_h264_qpel16_mc01_avx2_body:
    PRELOAD_V16_PAIRS_AVX2
    mov          r3d, 8
ALIGN 16
.loop:
    V16_2ROWS_STEP_AVX2
    vextracti128 xm8, m7, 1
    vpavgb       xm7, xm7, [r4]
    vpavgb       xm8, xm8, [r4+r2]
%ifidn %1, avg
    vpavgb       xm7, xm7, [r0]
    vpavgb       xm8, xm8, [r0+r2]
%endif
    vmovdqu     [r0], xm7
    vmovdqu  [r0+r2], xm8
    lea           r1, [r1+2*r2]
    lea           r4, [r4+2*r2]
    lea           r0, [r0+2*r2]
    dec          r3d
    jg         .loop
    RET
%endmacro

; Fused 2D diagonal mc11/31/13/33 (ZERO stack temp[256], ZERO second call!)
%macro QPEL16_MC11_31_13_33_AVX2 1
cglobal %1_h264_qpel16_mc31, 3,5,13
    mov           r4, r1
    inc           r1
    jmp %1_h264_qpel16_mc11_avx2_body

cglobal %1_h264_qpel16_mc13, 3,5,13
    lea           r4, [r1+r2]
    jmp %1_h264_qpel16_mc11_avx2_body

cglobal %1_h264_qpel16_mc33, 3,5,13
    lea           r4, [r1+r2]
    inc           r1
    jmp %1_h264_qpel16_mc11_avx2_body

cglobal %1_h264_qpel16_mc11, 3,5,13
    mov           r4, r1
%1_h264_qpel16_mc11_avx2_body:
    PRELOAD_V16_PAIRS_AVX2
    mov          r3d, 8
ALIGN 16
.loop:
    V16_2ROWS_STEP_AVX2                   ; m7 = [v_row0 | v_row1]
    H16_FILT_W_AVX2 r4,    8, 9, 10, 11
    H16_FILT_W_AVX2 r4+r2, 9, 10, 11, 12
    vpackuswb     m8, m8, m9
    vpermq        m8, m8, 0xD8            ; m8 = [h_row0 | h_row1]
    vpavgb        m7, m7, m8
    vextracti128 xm8, m7, 1
%ifidn %1, avg
    vpavgb       xm7, xm7, [r0]
    vpavgb       xm8, xm8, [r0+r2]
%endif
    vmovdqu     [r0], xm7
    vmovdqu  [r0+r2], xm8
    lea           r1, [r1+2*r2]
    lea           r4, [r4+2*r2]
    lea           r0, [r0+2*r2]
    dec          r3d
    jg         .loop
    RET
%endmacro

; ============================================================================
; 8-BIT QPEL16 FUSED HV ENGINE (mc22/12/32/21/23)
; Single prologue/epilogue (0 extra vzeroupper / Win64 saves), 768B L1 tmp
; (0 halfHV[256] round-trip!), 0 Port-5 uops in HV2 (load-port shifts!),
; fused vpmaddubsw H16 for mc21/23!
; ============================================================================

; Internal helper: 16x24 int16_t vertical intermediates (+16 rounded, stride 48B/row)
; In: r1=src (clobbered), r2=stride (preserved), r4=tmp (32B aligned, preserved)
; Preserves: r0, r2, r4, r7. Clobbers: r1, r3, r5, r6, m0..m10.
INIT_YMM avx2
put_hv16_8_avx2:
    lea           r3, [r1-2]
    sub           r3, r2
    sub           r3, r2                  ; r3 = src - 2*stride - 2
    mov           r6, r3                  ; save base src for Pass 2
    mov           r5, r4                  ; cur tmp row
    mova          m8, [pw_5_y]
    mova          m9, [pw_16_y]

    ; Pass 1: cols 0..15 in YMM
    pmovzxbw      m0, [r3]
    pmovzxbw      m1, [r3+r2]
    lea           r3, [r3+2*r2]
    pmovzxbw      m2, [r3]
    pmovzxbw      m3, [r3+r2]
    lea           r3, [r3+2*r2]
    pmovzxbw      m4, [r3]
    add           r3, r2
    mov          r1d, 8
ALIGN 16
.loop_y:
    pmovzxbw      m5, [r3]
    paddw         m6, m2, m3
    paddw         m7, m1, m4
    paddw         m0, m0, m5
    psllw         m6, 2
    psubw         m6, m7
    pmullw        m6, m8
    paddw         m0, m9
    paddw         m0, m6
    movu        [r5], m0

    pmovzxbw      m6, [r3+r2]
    paddw         m7, m3, m4
    paddw        m10, m2, m5
    paddw         m1, m1, m6
    psllw         m7, 2
    psubw         m7, m10
    pmullw        m7, m8
    paddw         m1, m9
    paddw         m1, m7
    movu     [r5+48], m1

    mova          m0, m2
    mova          m1, m3
    mova          m2, m4
    mova          m3, m5
    mova          m4, m6
    lea           r3, [r3+2*r2]
    add           r5, 96
    dec          r1d
    jg       .loop_y

    ; Pass 2: cols 16..23 in XMM (exact 24-byte footprint!)
    lea           r3, [r6+16]
    lea           r5, [r4+32]
    vpmovzxbw    xm0, [r3]
    vpmovzxbw    xm1, [r3+r2]
    lea           r3, [r3+2*r2]
    vpmovzxbw    xm2, [r3]
    vpmovzxbw    xm3, [r3+r2]
    lea           r3, [r3+2*r2]
    vpmovzxbw    xm4, [r3]
    add           r3, r2
    mov          r1d, 8
ALIGN 16
.loop_x:
    vpmovzxbw    xm5, [r3]
    vpaddw       xm6, xm2, xm3
    vpaddw       xm7, xm1, xm4
    vpaddw       xm0, xm0, xm5
    vpsllw       xm6, xm6, 2
    vpsubw       xm6, xm6, xm7
    vpmullw      xm6, xm6, xm8
    vpaddw       xm0, xm0, xm9
    vpaddw       xm0, xm0, xm6
    movu        [r5], xm0

    vpmovzxbw    xm6, [r3+r2]
    vpaddw       xm7, xm3, xm4
    vpaddw      xm10, xm2, xm5
    vpaddw       xm1, xm1, xm6
    vpsllw       xm7, xm7, 2
    vpsubw       xm7, xm7, xm10
    vpmullw      xm7, xm7, xm8
    vpaddw       xm1, xm1, xm9
    vpaddw       xm1, xm1, xm7
    movu     [r5+48], xm1

    vmovdqa      xm0, xm2
    vmovdqa      xm1, xm3
    vmovdqa      xm2, xm4
    vmovdqa      xm3, xm5
    vmovdqa      xm4, xm6
    lea           r3, [r3+2*r2]
    add           r5, 96
    dec          r1d
    jg       .loop_x
    ret

%macro HV2_16_ROW_AVX2 4 ; tmp_expr, dst_ym, t1, t2
    movu          %2, [%1]
    paddw         %2, [%1+10]
    movu          %3, [%1+2]
    paddw         %3, [%1+8]
    movu          %4, [%1+4]
    paddw         %4, [%1+6]
    psubw         %2, %3
    psraw         %2, 2
    psubw         %2, %3
    paddsw        %2, %4
    psraw         %2, 2
    paddw         %2, %4
    psraw         %2, 6
%endmacro

%macro QPEL16_MC22_AVX2 1
cglobal %1_h264_qpel16_mc22, 3,7,11, 768
    mov           r4, rsp
    call put_hv16_8_avx2
    mov          r3d, 8
ALIGN 16
.loop:
    HV2_16_ROW_AVX2 r4,    m0, m1, m2
    HV2_16_ROW_AVX2 r4+48, m3, m4, m5
    vpackuswb     m0, m0, m3
    vpermq        m0, m0, 0xD8
    STORE_2ROWS16_AVX2 %1, r0, r2, xm1
    add           r4, 96
    lea           r0, [r0+2*r2]
    dec          r3d
    jg         .loop
    RET
%endmacro

%macro QPEL16_MC12_32_AVX2 1
cglobal %1_h264_qpel16_mc32, 3,7,11, 768
    mov           r4, rsp
    call put_hv16_8_avx2
    mov          r5d, 6
    jmp %1_h264_qpel16_mc12_avx2_body

cglobal %1_h264_qpel16_mc12, 3,7,11, 768
    mov           r4, rsp
    call put_hv16_8_avx2
    mov          r5d, 4
%1_h264_qpel16_mc12_avx2_body:
    mov          r3d, 8
ALIGN 16
.loop:
    HV2_16_ROW_AVX2 r4,    m0, m1, m2
    HV2_16_ROW_AVX2 r4+48, m3, m4, m5
    vpackuswb     m0, m0, m3
    vpermq        m0, m0, 0xD8            ; [HV_row0 | HV_row1]
    movu          m1, [r4+r5]
    movu          m4, [r4+r5+48]
    vpsraw        m1, m1, 5
    vpsraw        m4, m4, 5
    vpackuswb     m1, m1, m4
    vpermq        m1, m1, 0xD8            ; [V_row0 | V_row1]
    vpavgb        m0, m0, m1
    STORE_2ROWS16_AVX2 %1, r0, r2, xm1
    add           r4, 96
    lea           r0, [r0+2*r2]
    dec          r3d
    jg         .loop
    RET
%endmacro

%macro QPEL16_MC21_23_AVX2 1
cglobal %1_h264_qpel16_mc23, 3,8,11, 768
    lea           r7, [r1+r2]
    jmp %1_h264_qpel16_mc21_avx2_body

cglobal %1_h264_qpel16_mc21, 3,8,11, 768
    mov           r7, r1
%1_h264_qpel16_mc21_avx2_body:
    mov           r4, rsp
    call put_hv16_8_avx2
    mov          r3d, 8
ALIGN 16
.loop:
    HV2_16_ROW_AVX2 r4,    m0, m1, m2
    HV2_16_ROW_AVX2 r4+48, m3, m4, m5
    vpackuswb     m0, m0, m3
    vpermq        m0, m0, 0xD8            ; [HV_row0 | HV_row1]
    H16_FILT_W_AVX2 r7,    1, 2, 3, 4
    H16_FILT_W_AVX2 r7+r2, 5, 6, 7, 8
    vpackuswb     m1, m1, m5
    vpermq        m1, m1, 0xD8            ; [H_row0 | H_row1]
    vpavgb        m0, m0, m1
    STORE_2ROWS16_AVX2 %1, r0, r2, xm1
    add           r4, 96
    lea           r7, [r7+2*r2]
    lea           r0, [r0+2*r2]
    dec          r3d
    jg         .loop
    RET
%endmacro

; ============================================================================
; 8-BIT QPEL8 COMPLETE FUSED AVX2 (2 rows per YMM = 16 words, ZERO stack!)
; ============================================================================

; Compute 2 rows of 8-pixel H halfpel from m0=[r0(-2..13) | r1(-2..13)] -> %2=[out0(8B),X | out1(8B),X]
%macro H8_2ROWS_PACKED_AVX2 4 ; src_ym, dst_ym, t1, t2
    vpshufb       %2, %1, [shuf_h_a]
    vpshufb       %3, %1, [shuf_h_b]
    vpshufb       %4, %1, [shuf_h_c]
    vpmaddubsw    %2, %2, [pb_1_m5]
    vpmaddubsw    %3, %3, [pb_20_20]
    vpmaddubsw    %4, %4, [pb_m5_1]
    vpaddw        %2, %2, %4
    vpaddw        %3, %3, [pw_16_y]
    vpaddw        %2, %2, %3
    vpsraw        %2, %2, 5
    vpackuswb     %2, %2, %2
%endmacro

; Store 2 rows of 8 bytes from m%2 (extract first to avoid vinserti128 P5 uop on avg!)
%macro STORE_2ROWS8_AVX2 4 ; op, in_idx, t1_idx, t2_idx (r0=dst, r2=stride)
    vextracti128 xm%3, m%2, 1
%ifidn %1, avg
    vmovq       xm%4, [r0]
    vpavgb      xm%2, xm%2, xm%4
    vmovq       xm%4, [r0+r2]
    vpavgb      xm%3, xm%3, xm%4
%endif
    vmovq       [r0], xm%2
    vmovq    [r0+r2], xm%3
%endmacro

; Preload 5 rows (r0..r4 = src-2*s-2 .. src+2*s-2) as 16 int16 words each into m0..m4
; Advances r1 to src+3*s-2 (pointing at r5)
%macro PRELOAD_HV8_VPMOV_AVX2 0
    lea           r1, [r1-2]
    sub           r1, r2
    sub           r1, r2
    vpmovzxbw     m0, [r1]                ; r0 (-2..+13)
    vpmovzxbw     m1, [r1+r2]             ; r1
    lea           r1, [r1+2*r2]
    vpmovzxbw     m2, [r1]                ; r2
    vpmovzxbw     m3, [r1+r2]             ; r3
    lea           r1, [r1+2*r2]
    vpmovzxbw     m4, [r1]                ; r4
    add           r1, r2                  ; r1 = src + 3*s - 2 (points to r5)
%endmacro

; Compute 2 rows of 8-pixel HV (m8) + V[0..7]+16 (m10) + V[1..8]+16 (m11),
; rotate sliding window m0..m4 forward by 2 rows, and advance r1 += 2*r2.
; Exact 16-byte row footprint [row-2..row+13], ZERO over-read on final iteration!
%macro HV8_VPMOV_2ROWS_STEP_AVX2 0
    vpmovzxbw     m5, [r1]                ; r5
    vpaddw        m6, m2, m3              ; r2 + r3
    vpaddw        m7, m1, m4              ; r1 + r4
    vpsllw        m6, m6, 2
    vpsubw        m6, m6, m7
    vpmullw       m6, m6, [pw_5_y]
    vpaddw        m0, m0, m5
    vpaddw        m0, m0, [pw_16_y]
    vpaddw        m6, m6, m0              ; m6 = V_y(-2..+13) + 16

    vpmovzxbw     m0, [r1+r2]             ; r6 (reuses dead m0)
    vpaddw        m7, m3, m4              ; r3 + r4
    vpaddw        m8, m2, m5              ; r2 + r5
    vpsllw        m7, m7, 2
    vpsubw        m7, m7, m8
    vpmullw       m7, m7, [pw_5_y]
    vpaddw        m1, m1, m0
    vpaddw        m1, m1, [pw_16_y]
    vpaddw        m7, m7, m1              ; m7 = V_{y+1}(-2..+13) + 16

    ; Rotate window forward by 2 rows (0-cycle mov-elimination!)
    vmovdqa       m8, m0                  ; save r6
    vmovdqa       m0, m2
    vmovdqa       m1, m3
    vmovdqa       m2, m4
    vmovdqa       m3, m5
    vmovdqa       m4, m8
    lea           r1, [r1+2*r2]

    ; Pack V_lo=[V_y(-2..5)|V_{y+1}(-2..5)], V_hi=[V_y(6..13)|V_{y+1}(6..13)]
    vperm2i128    m5, m6, m7, 0x20
    vperm2i128    m7, m6, m7, 0x31

    ; In-lane 2-row HV2
    vpalignr      m8, m7, m5, 10          ; V[x+3]
    vpaddw        m8, m8, m5              ; t0
    vpalignr      m9, m7, m5, 2           ; V[x-1]
    vpalignr     m10, m7, m5, 8           ; V[x+2]
    vpaddw        m9, m9, m10             ; t1
    vpalignr     m10, m7, m5, 4           ; V[x+0]+16 (mc12)
    vpalignr     m11, m7, m5, 6           ; V[x+1]+16 (mc32)
    vpaddw       m12, m10, m11            ; t2
    vpsubw        m8, m8, m9
    vpsraw        m8, m8, 2
    vpsubw        m8, m8, m9
    vpaddsw       m8, m8, m12
    vpsraw        m8, m8, 2
    vpaddw        m8, m8, m12
    vpsraw        m8, m8, 6               ; m8 = [HV_y(8w) | HV_{y+1}(8w)]
%endmacro

%macro QPEL8_MC20_AVX2 1
cglobal %1_h264_qpel8_mc20, 3,4,4 ; ONLY 4 YMM regs -> 0 Win64 callee-saves!
    mov          r3d, 4
.loop:
    vmovdqu      xm0, [r1-2]
    vinserti128   m0, m0, [r1+r2-2], 1
    H8_2ROWS_PACKED_AVX2 m0, m1, m2, m3
    STORE_2ROWS8_AVX2 %1, 1, 2, 3
    lea           r0, [r0+2*r2]
    lea           r1, [r1+2*r2]
    dec          r3d
    jg         .loop
    RET
%endmacro

%macro QPEL8_MC10_30_AVX2 1
cglobal %1_h264_qpel8_mc30, 3,5,4
    lea           r4, [r1+1]
    jmp %1_h264_qpel8_mc10_avx2_body

cglobal %1_h264_qpel8_mc10, 3,5,4 ; ONLY 4 YMM regs -> 0 Win64 callee-saves!
    mov           r4, r1
%1_h264_qpel8_mc10_avx2_body:
    mov          r3d, 4
.loop:
    vmovdqu      xm0, [r1-2]
    vinserti128   m0, m0, [r1+r2-2], 1
    H8_2ROWS_PACKED_AVX2 m0, m1, m2, m3
    vmovq        xm2, [r4]
    vmovq        xm3, [r4+r2]
    vinserti128   m2, m2, xm3, 1
    vpavgb        m1, m1, m2
    STORE_2ROWS8_AVX2 %1, 1, 2, 3
    lea           r0, [r0+2*r2]
    lea           r1, [r1+2*r2]
    lea           r4, [r4+2*r2]
    dec          r3d
    jg         .loop
    RET
%endmacro

; Preload 7 rows (r0..r6 = src-2*s .. src+4*s) into sliding pair YMMs:
; m0=[P0|P1], m1=[P2|P3], m2=[P4|P5], xm3=r6, r1=src+5*s (ONLY 6 YMM REGS TOTAL!)
%macro PRELOAD_V8_PAIRS_AVX2 0
    sub           r1, r2
    sub           r1, r2
    vmovq        xm0, [r1]                ; r0
    vmovq        xm1, [r1+r2]             ; r1
    lea           r1, [r1+2*r2]
    vmovq        xm2, [r1]                ; r2
    vmovq        xm3, [r1+r2]             ; r3
    lea           r1, [r1+2*r2]
    vmovq        xm4, [r1]                ; r4
    vmovq        xm5, [r1+r2]             ; r5
    lea           r1, [r1+2*r2]
    vpunpcklbw   xm0, xm0, xm1            ; P0
    vpunpcklbw   xm1, xm1, xm2            ; P1
    vinserti128   m0, m0, xm1, 1          ; m0 = [P0 | P1]
    vpunpcklbw   xm1, xm2, xm3            ; P2
    vpunpcklbw   xm2, xm3, xm4            ; P3
    vinserti128   m1, m1, xm2, 1          ; m1 = [P2 | P3]
    vmovq        xm3, [r1]                ; r6
    add           r1, r2                  ; r1 = src + 5*s (next load is r7!)
    vpunpcklbw   xm2, xm4, xm5            ; P4
    vpunpcklbw   xm4, xm5, xm3            ; P5
    vinserti128   m2, m2, xm4, 1          ; m2 = [P4 | P5]
%endmacro

%macro V8_2ROWS_BODY_AVX2 0 ; produces m4=[v0(8B),X | v1(8B),X], clobbers m0, m4, m5
    vpmaddubsw    m4, m0, [pb_1_m5]
    vpmaddubsw    m5, m1, [pb_20_20]
    vpmaddubsw    m0, m2, [pb_m5_1]
    vpaddw        m4, m4, m0
    vpaddw        m5, m5, [pw_16_y]
    vpaddw        m4, m4, m5
    vpsraw        m4, m4, 5
    vpackuswb     m4, m4, m4
%endmacro

%macro V8_2ROWS_ADVANCE_AVX2 0 ; shifts m0<-m1<-m2, loads r7, r8, updates xm3=r8
    vmovdqa       m0, m1
    vmovdqa       m1, m2
    vmovq        xm4, [r1]
    vmovq        xm5, [r1+r2]
    vpunpcklbw   xm2, xm3, xm4
    vpunpcklbw   xm4, xm4, xm5
    vinserti128   m2, m2, xm4, 1
    vmovdqa      xm3, xm5
    lea           r1, [r1+2*r2]
%endmacro

%macro QPEL8_MC02_AVX2 1
cglobal %1_h264_qpel8_mc02, 3,4,6 ; ONLY 6 YMM regs -> 0 Win64 callee-saves!
    PRELOAD_V8_PAIRS_AVX2
    mov          r3d, 4
ALIGN 16
.loop:
    V8_2ROWS_BODY_AVX2
    STORE_2ROWS8_AVX2 %1, 4, 5, 0
    dec          r3d
    jz         .done
    V8_2ROWS_ADVANCE_AVX2
    lea           r0, [r0+2*r2]
    jmp        .loop
.done:
    RET
%endmacro

%macro QPEL8_MC01_03_AVX2 1
cglobal %1_h264_qpel8_mc03, 3,5,6
    lea           r4, [r1+r2]
    jmp %1_h264_qpel8_mc01_avx2_body

cglobal %1_h264_qpel8_mc01, 3,5,6 ; ONLY 6 YMM regs -> 0 Win64 callee-saves!
    mov           r4, r1
%1_h264_qpel8_mc01_avx2_body:
    PRELOAD_V8_PAIRS_AVX2
    mov          r3d, 4
ALIGN 16
.loop:
    V8_2ROWS_BODY_AVX2
    vmovq        xm5, [r4]
    vmovq        xm0, [r4+r2]
    vinserti128   m5, m5, xm0, 1
    vpavgb        m4, m4, m5
    STORE_2ROWS8_AVX2 %1, 4, 5, 0
    dec          r3d
    jz         .done
    V8_2ROWS_ADVANCE_AVX2
    lea           r0, [r0+2*r2]
    lea           r4, [r4+2*r2]
    jmp        .loop
.done:
    RET
%endmacro

%macro QPEL8_MC11_31_13_33_AVX2 1
cglobal %1_h264_qpel8_mc31, 3,5,8
    mov           r4, r1
    inc           r1
    jmp %1_h264_qpel8_mc11_avx2_body

cglobal %1_h264_qpel8_mc13, 3,5,8
    lea           r4, [r1+r2]
    jmp %1_h264_qpel8_mc11_avx2_body

cglobal %1_h264_qpel8_mc33, 3,5,8
    lea           r4, [r1+r2]
    inc           r1
    jmp %1_h264_qpel8_mc11_avx2_body

cglobal %1_h264_qpel8_mc11, 3,5,8
    mov           r4, r1
%1_h264_qpel8_mc11_avx2_body:
    PRELOAD_V8_PAIRS_AVX2
    mov          r3d, 4
ALIGN 16
.loop:
    V8_2ROWS_BODY_AVX2                    ; m4 = [v0 | v1]
    vmovdqu      xm5, [r4-2]
    vinserti128   m5, m5, [r4+r2-2], 1
    H8_2ROWS_PACKED_AVX2 m5, m6, m7, m0
    vpavgb        m4, m4, m6
    STORE_2ROWS8_AVX2 %1, 4, 5, 0
    dec          r3d
    jz         .done
    V8_2ROWS_ADVANCE_AVX2
    lea           r0, [r0+2*r2]
    lea           r4, [r4+2*r2]
    jmp        .loop
.done:
    RET
%endmacro

; Fused 2D 8x8 mc22/12/32/21/23 using fast vpmovzxbw 2-row engine (ZERO stack!)
%macro QPEL8_MC22_AVX2 1
cglobal %1_h264_qpel8_mc22, 3,4,13
    PRELOAD_HV8_VPMOV_AVX2
    mov          r3d, 4
ALIGN 16
.loop:
    HV8_VPMOV_2ROWS_STEP_AVX2
    vpackuswb     m8, m8, m8
    STORE_2ROWS8_AVX2 %1, 8, 6, 7
    lea           r0, [r0+2*r2]
    dec          r3d
    jg         .loop
    RET
%endmacro

%macro QPEL8_MC12_32_AVX2 2
cglobal %1_h264_qpel8_%2, 3,4,13
    PRELOAD_HV8_VPMOV_AVX2
    mov          r3d, 4
ALIGN 16
.loop:
    HV8_VPMOV_2ROWS_STEP_AVX2
%ifidn %2, mc12
    vpsraw       m10, m10, 5
    vpackuswb     m8, m8, m8
    vpackuswb    m10, m10, m10
    vpavgb        m8, m8, m10
%else
    vpsraw       m11, m11, 5
    vpackuswb     m8, m8, m8
    vpackuswb    m11, m11, m11
    vpavgb        m8, m8, m11
%endif
    STORE_2ROWS8_AVX2 %1, 8, 6, 7
    lea           r0, [r0+2*r2]
    dec          r3d
    jg         .loop
    RET
%endmacro

%macro QPEL8_MC21_23_AVX2 1
cglobal %1_h264_qpel8_mc23, 3,5,13
    lea           r4, [r1+r2-2]
    jmp %1_h264_qpel8_mc21_avx2_body

cglobal %1_h264_qpel8_mc21, 3,5,13
    lea           r4, [r1-2]
%1_h264_qpel8_mc21_avx2_body:
    PRELOAD_HV8_VPMOV_AVX2
    mov          r3d, 4
ALIGN 16
.loop:
    HV8_VPMOV_2ROWS_STEP_AVX2
    vmovdqu      xm9, [r4]
    vinserti128   m9, m9, [r4+r2], 1
    H8_2ROWS_PACKED_AVX2 m9, m10, m11, m12
    vpackuswb     m8, m8, m8
    vpavgb        m8, m8, m10
    STORE_2ROWS8_AVX2 %1, 8, 6, 7
    lea           r0, [r0+2*r2]
    lea           r4, [r4+2*r2]
    dec          r3d
    jg         .loop
    RET
%endmacro

; ============================================================================
; 8-BIT QPEL4 COMPLETE ZERO-MMX AVX2 (ALL 4 ROWS IN 1 SHOT, ZERO STACK!)
; Exact 9-byte footprint [src-2 .. src+6]!
; ============================================================================

; Compute all 4 rows of 4-pixel H halfpel from [%1] (stride r2, r3=3*r2) -> m%2=[r0,r1,X | r2,r3,X]
%macro H4_4ROWS_AVX2 5 ; src_reg, dst_idx, t1_idx, t2_idx, t3_idx (r2=stride, r3=3*stride)
    vmovq       xm%2, [%1-2]
    vmovhps     xm%2, xm%2, [%1+r2-2]
    vmovq       xm%3, [%1+2*r2-2]
    vmovhps     xm%3, xm%3, [%1+r3-2]
    vinserti128  m%2, m%2, xm%3, 1        ; [r0(-2..5),r1(-2..5) | r2(-2..5),r3(-2..5)]

    vmovq       xm%3, [%1-1]
    vmovhps     xm%3, xm%3, [%1+r2-1]
    vmovq       xm%4, [%1+2*r2-1]
    vmovhps     xm%4, xm%4, [%1+r3-1]
    vinserti128  m%3, m%3, xm%4, 1        ; [r0(-1..6),r1(-1..6) | r2(-1..6),r3(-1..6)]

    vpshufb      m%4, m%2, [shuf_4_a]
    vpshufb      m%5, m%2, [shuf_4_b]
    vpshufb      m%3, m%3, [shuf_4_c]
    vpmaddubsw   m%4, m%4, [pb_1_m5]
    vpmaddubsw   m%5, m%5, [pb_20_20]
    vpmaddubsw   m%3, m%3, [pb_m5_1]
    vpaddw       m%4, m%4, m%3
    vpaddw       m%5, m%5, [pw_16_y]
    vpaddw       m%2, m%4, m%5
    vpsraw       m%2, m%2, 5
    vpackuswb    m%2, m%2, m%2            ; lane0_lo8=[r0(4B),r1(4B)], lane1_lo8=[r2(4B),r3(4B)]
%endmacro

; Load 4 rows of 4 bytes from [%1] into YMM m%2 ([r0,r1,X | r2,r3,X])
; %2, %3, %4 MUST be distinct register indices!
%macro LOAD_4x4B_YMM 4 ; ptr, dst_idx, t1_idx, t2_idx (r2=stride, r3=3*stride)
    vmovd       xm%2, [%1]
    vmovd       xm%3, [%1+r2]
    vpunpckldq  xm%2, xm%2, xm%3
    vmovd       xm%3, [%1+2*r2]
    vmovd       xm%4, [%1+r3]
    vpunpckldq  xm%3, xm%3, xm%4
    vinserti128  m%2, m%2, xm%3, 1
%endmacro

%macro STORE_4x4B_YMM 5 ; op, in_idx, t1_idx, t2_idx, t3_idx (r0=dst, r2=stride, r3=3*stride)
%ifidn %1, avg
    LOAD_4x4B_YMM r0, %3, %4, %5
    vpavgb       m%2, m%2, m%3
%endif
    vmovd       [r0], xm%2
    vpextrd  [r0+r2], xm%2, 1
    vextracti128 xm%3, m%2, 1
    vmovd  [r0+2*r2], xm%3
    vpextrd  [r0+r3], xm%3, 1
%endmacro

%macro QPEL4_MC20_AVX2 1
cglobal %1_h264_qpel4_mc20, 3,4,4 ; ONLY 4 YMM regs -> 0 Win64 callee-saves!
    lea           r3, [r2*3]
    H4_4ROWS_AVX2 r1, 0, 1, 2, 3
    STORE_4x4B_YMM %1, 0, 1, 2, 3
    RET
%endmacro

%macro QPEL4_MC10_30_AVX2 1
cglobal %1_h264_qpel4_mc30, 3,5,4
    lea           r4, [r1+1]
    jmp %1_h264_qpel4_mc10_avx2_body

cglobal %1_h264_qpel4_mc10, 3,5,4
    mov           r4, r1
%1_h264_qpel4_mc10_avx2_body:
    lea           r3, [r2*3]
    H4_4ROWS_AVX2 r1, 0, 1, 2, 3
    LOAD_4x4B_YMM r4, 1, 2, 3
    vpavgb        m0, m0, m1
    STORE_4x4B_YMM %1, 0, 1, 2, 3
    RET
%endmacro

; Compute all 4 rows of 4-pixel V halfpel from src(r1, stride r2, r3=3*r2) -> %1=[r0,r1,X | r2,r3,X]
; Uses m0..m5 (ONLY 6 YMM REGS -> 0 Win64 callee-saves!)
%macro V4_4ROWS_AVX2 1 ; dst_ym (note: clobbers r1 -> saves r1 only if caller doesn't need it!)
    sub           r1, r2
    sub           r1, r2
    ; Load 9 rows of 4 bytes: r0..r8
    vmovd        xm0, [r1]                ; r0
    vmovd        xm1, [r1+r2]             ; r1
    vmovd        xm2, [r1+2*r2]           ; r2
    vmovd        xm3, [r1+r3]             ; r3
    lea           r1, [r1+4*r2]
    vmovd        xm4, [r1]                ; r4
    vmovd        xm5, [r1+r2]             ; r5
    ; Build row-pair vectors:
    ; lane0 = [(r0,r1) | (r1,r2)], lane1 = [(r2,r3) | (r3,r4)] -> Y_0
    vpunpckldq   xm0, xm0, xm1            ; [r0, r1]
    vpunpckldq   xm1, xm1, xm2            ; [r1, r2]
    vpunpcklbw   xm0, xm0, xm1            ; [P0(8B) | P1(8B)]
    vpunpckldq   xm2, xm2, xm3            ; [r2, r3]
    vpunpckldq   xm3, xm3, xm4            ; [r3, r4]
    vpunpcklbw   xm1, xm2, xm3            ; [P2(8B) | P3(8B)]
    vinserti128   m0, m0, xm1, 1          ; Y_0 = [P0, P1 | P2, P3]

    vmovd        xm2, [r1+2*r2]           ; r6
    vpunpckldq   xm4, xm4, xm5            ; [r4, r5]
    vpunpckldq   xm5, xm5, xm2            ; [r5, r6]
    vpunpcklbw   xm3, xm4, xm5            ; [P4(8B) | P5(8B)]
    vinserti128   m1, m1, xm3, 1          ; Y_2 = [P2, P3 | P4, P5]

    vmovd        xm4, [r1+r3]             ; r7
    vmovd        xm5, [r1+4*r2]           ; r8
    vpunpckldq   xm2, xm2, xm4            ; [r6, r7]
    vpunpckldq   xm4, xm4, xm5            ; [r7, r8]
    vpunpcklbw   xm2, xm2, xm4            ; [P6(8B) | P7(8B)]
    vinserti128   m2, m3, xm2, 1          ; Y_4 = [P4, P5 | P6, P7] -- wait: m3 lo is [P4|P5]!

    vpmaddubsw    m0, m0, [pb_1_m5]
    vpmaddubsw    m1, m1, [pb_20_20]
    vpmaddubsw    m2, m2, [pb_m5_1]
    vpaddw        m0, m0, m2
    vpaddw        m1, m1, [pw_16_y]
    vpaddw        %1, m0, m1
    vpsraw        %1, %1, 5
    vpackuswb     %1, %1, %1              ; [r0,r1,X | r2,r3,X]
%endmacro

%macro QPEL4_MC02_AVX2 1
cglobal %1_h264_qpel4_mc02, 3,4,6
    lea           r3, [r2*3]
    V4_4ROWS_AVX2 m0
    STORE_4x4B_YMM %1, 0, 1, 2, 3
    RET
%endmacro

%macro QPEL4_MC01_03_AVX2 1
cglobal %1_h264_qpel4_mc03, 3,5,6
    lea           r4, [r1+r2]
    jmp %1_h264_qpel4_mc01_avx2_body

cglobal %1_h264_qpel4_mc01, 3,5,6
    mov           r4, r1
%1_h264_qpel4_mc01_avx2_body:
    lea           r3, [r2*3]
    V4_4ROWS_AVX2 m0
    LOAD_4x4B_YMM r4, 1, 2, 3
    vpavgb        m0, m0, m1
    STORE_4x4B_YMM %1, 0, 1, 2, 3
    RET
%endmacro

%macro QPEL4_MC11_31_13_33_AVX2 1
cglobal %1_h264_qpel4_mc31, 3,5,6
    mov           r4, r1
    inc           r1
    jmp %1_h264_qpel4_mc11_avx2_body

cglobal %1_h264_qpel4_mc13, 3,5,6
    lea           r4, [r1+r2]
    jmp %1_h264_qpel4_mc11_avx2_body

cglobal %1_h264_qpel4_mc33, 3,5,6
    lea           r4, [r1+r2]
    inc           r1
    jmp %1_h264_qpel4_mc11_avx2_body

cglobal %1_h264_qpel4_mc11, 3,5,6
    mov           r4, r1
%1_h264_qpel4_mc11_avx2_body:
    lea           r3, [r2*3]
    V4_4ROWS_AVX2 m0                      ; m0 = V (uses m0..m5)
    H4_4ROWS_AVX2 r4, 1, 2, 3, 4          ; m1 = H (uses m1..m4, preserves m0!)
    vpavgb        m0, m0, m1
    STORE_4x4B_YMM %1, 0, 1, 2, 3
    RET
%endmacro

; Load 1 row of 9 bytes ([ptr-2 .. ptr+6]) safely into XMM %1 = [p(-2..5) | p(+6), 0..0]
%macro LOAD_ROW9_XMM 3 ; dst_xm, tmp_xm, addr (pointing at row-2)
    vmovq         %1, [%3]
    vmovq         %2, [%3+1]
    vpsrldq       %2, %2, 7
    vpunpcklqdq   %1, %1, %2
%endmacro

; Preload 6 rows (r0..r5 = src-2*s .. src+3*s) with exact 9B footprint into m0..m4
%macro PRELOAD_HV4_2ROWS_AVX2 0
    lea           r1, [r1-2]
    sub           r1, r2
    sub           r1, r2
    LOAD_ROW9_XMM xm0, xm6, r1            ; r0
    LOAD_ROW9_XMM xm1, xm6, r1+r2         ; r1
    lea           r1, [r1+2*r2]
    LOAD_ROW9_XMM xm2, xm6, r1            ; r2
    LOAD_ROW9_XMM xm3, xm6, r1+r2         ; r3
    lea           r1, [r1+2*r2]
    LOAD_ROW9_XMM xm4, xm6, r1            ; r4
    LOAD_ROW9_XMM xm5, xm6, r1+r2         ; r5
    lea           r1, [r1+2*r2]           ; r1 = src + 4*s - 2 (points to r6!)
    vinserti128   m0, m0, xm1, 1          ; [r0 | r1]
    vinserti128   m1, m1, xm2, 1          ; [r1 | r2]
    vinserti128   m2, m2, xm3, 1          ; [r2 | r3]
    vinserti128   m3, m3, xm4, 1          ; [r3 | r4]
    vinserti128   m4, m4, xm5, 1          ; [r4 | r5]
%endmacro

%macro HV4_2ROWS_STEP_AVX2 0
    LOAD_ROW9_XMM xm6, xm7, r1            ; r6
    vextracti128 xm5, m4, 1               ; r5
    vinserti128   m5, m5, xm6, 1          ; m5 = [r5 | r6]
    vpunpcklbw    m6, m0, m1
    vpunpcklbw    m7, m2, m3
    vpunpcklbw    m8, m4, m5
    vpmaddubsw    m6, m6, [pb_1_m5]
    vpmaddubsw    m7, m7, [pb_20_20]
    vpmaddubsw    m8, m8, [pb_m5_1]
    vpaddw        m6, m6, m8
    vpaddw        m7, m7, [pw_16_y]
    vpaddw        m6, m6, m7              ; V_lo = [V(-2..5)+16]

    vpunpckhbw    m7, m0, m1
    vpunpckhbw    m8, m2, m3
    vpunpckhbw    m9, m4, m5
    vpmaddubsw    m7, m7, [pb_1_m5]
    vpmaddubsw    m8, m8, [pb_20_20]
    vpmaddubsw    m9, m9, [pb_m5_1]
    vpaddw        m7, m7, m9
    vpaddw        m8, m8, [pw_16_y]
    vpaddw        m7, m7, m8              ; V_hi = [V(+6)+16, ...]

    vpalignr      m8, m7, m6, 10
    vpaddw        m8, m8, m6
    vpalignr      m9, m7, m6, 2
    vpalignr     m10, m7, m6, 8
    vpaddw        m9, m9, m10
    vpalignr     m10, m7, m6, 4           ; V[0..3]+16 (mc12)
    vpalignr     m11, m7, m6, 6           ; V[1..4]+16 (mc32)
    vpaddw       m12, m10, m11
    vpsubw        m8, m8, m9
    vpsraw        m8, m8, 2
    vpsubw        m8, m8, m9
    vpaddsw       m8, m8, m12
    vpsraw        m8, m8, 2
    vpaddw        m8, m8, m12
    vpsraw        m8, m8, 6
%endmacro

%macro STORE_2ROWS4_AVX2 4 ; op, in_idx, t1_idx, t2_idx
%ifidn %1, avg
    vmovd       xm%3, [r0]
    vmovd       xm%4, [r0+r2]
    vinserti128  m%3, m%3, xm%4, 1
    vpavgb       m%2, m%2, m%3
%endif
    vmovd       [r0], xm%2
    vextracti128 xm%3, m%2, 1
    vmovd    [r0+r2], xm%3
%endmacro

%macro HV4_ADVANCE_AVX2 0
    vmovdqa       m0, m2
    vmovdqa       m1, m3
    vmovdqa       m2, m4
    vmovdqa       m3, m5
    LOAD_ROW9_XMM xm6, xm7, r1+r2         ; r7
    vextracti128 xm4, m5, 1               ; r6
    vinserti128   m4, m4, xm6, 1          ; [r6 | r7]
    lea           r1, [r1+2*r2]
    lea           r0, [r0+2*r2]
%endmacro

%macro QPEL4_MC22_AVX2 1
cglobal %1_h264_qpel4_mc22, 3,4,13
    PRELOAD_HV4_2ROWS_AVX2
    mov          r3d, 2
ALIGN 16
.loop:
    HV4_2ROWS_STEP_AVX2
    vpackuswb     m8, m8, m8
    STORE_2ROWS4_AVX2 %1, 8, 6, 7
    dec          r3d
    jz         .done
    HV4_ADVANCE_AVX2
    jmp        .loop
.done:
    RET
%endmacro

%macro QPEL4_MC12_32_AVX2 2
cglobal %1_h264_qpel4_%2, 3,4,13
    PRELOAD_HV4_2ROWS_AVX2
    mov          r3d, 2
ALIGN 16
.loop:
    HV4_2ROWS_STEP_AVX2
%ifidn %2, mc12
    vpsraw       m10, m10, 5
    vpackuswb     m8, m8, m8
    vpackuswb    m10, m10, m10
    vpavgb        m8, m8, m10
%else
    vpsraw       m11, m11, 5
    vpackuswb     m8, m8, m8
    vpackuswb    m11, m11, m11
    vpavgb        m8, m8, m11
%endif
    STORE_2ROWS4_AVX2 %1, 8, 6, 7
    dec          r3d
    jz         .done
    HV4_ADVANCE_AVX2
    jmp        .loop
.done:
    RET
%endmacro

%macro QPEL4_MC21_23_AVX2 2
cglobal %1_h264_qpel4_%2, 3,4,13
    PRELOAD_HV4_2ROWS_AVX2
    mov          r3d, 2
ALIGN 16
.loop:
    HV4_2ROWS_STEP_AVX2
%ifidn %2, mc21
    H8_2ROWS_PACKED_AVX2 m2, m10, m11, m12
%else
    H8_2ROWS_PACKED_AVX2 m3, m10, m11, m12
%endif
    vpackuswb     m8, m8, m8
    vpavgb        m8, m8, m10
    STORE_2ROWS4_AVX2 %1, 8, 6, 7
    dec          r3d
    jz         .done
    HV4_ADVANCE_AVX2
    jmp        .loop
.done:
    RET
%endmacro

%macro ALL_8BIT_QPEL_AVX2 1
QPEL16_MC20_AVX2         %1
QPEL16_MC10_30_AVX2      %1
QPEL16_MC02_AVX2         %1
QPEL16_MC01_03_AVX2      %1
QPEL16_MC11_31_13_33_AVX2 %1
QPEL16_MC22_AVX2         %1
QPEL16_MC12_32_AVX2      %1
QPEL16_MC21_23_AVX2      %1

QPEL8_MC20_AVX2          %1
QPEL8_MC10_30_AVX2       %1
QPEL8_MC02_AVX2          %1
QPEL8_MC01_03_AVX2       %1
QPEL8_MC11_31_13_33_AVX2 %1
QPEL8_MC22_AVX2          %1
QPEL8_MC12_32_AVX2       %1, mc12
QPEL8_MC12_32_AVX2       %1, mc32
QPEL8_MC21_23_AVX2       %1

QPEL4_MC20_AVX2          %1
QPEL4_MC10_30_AVX2       %1
QPEL4_MC02_AVX2          %1
QPEL4_MC01_03_AVX2       %1
QPEL4_MC11_31_13_33_AVX2 %1
QPEL4_MC22_AVX2          %1
QPEL4_MC12_32_AVX2       %1, mc12
QPEL4_MC12_32_AVX2       %1, mc32
QPEL4_MC21_23_AVX2       %1, mc21
QPEL4_MC21_23_AVX2       %1, mc23
%endmacro

INIT_YMM avx2
ALL_8BIT_QPEL_AVX2 put
ALL_8BIT_QPEL_AVX2 avg

%endif ; HAVE_AVX2_EXTERNAL
%endif
