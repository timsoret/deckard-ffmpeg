;*****************************************************************************
;* MMX/SSE2/AVX-optimized 10-bit H.264 qpel code
;*****************************************************************************
;* Copyright (C) 2011 x264 project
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

SECTION_RODATA 32

cextern pd_65535
cextern pw_1023
%define pw_pixel_max pw_1023
cextern pw_16
cextern pw_1
cextern pb_0

pad10:   times 16 dw 10*1023
pad20:   times 16 dw 20*1023
pad30:   times 16 dw 30*1023
depad:   times 8  dd 32*20*1023 + 512
depad2:  times 16 dw 20*1023 + 16*1022 + 16
unpad:   times 16 dw 16*1022/32 ; needs to be mod 16
pw_16_y: times 16 dw 16

tap1:    times 8  dw  1, -5
tap2:    times 8  dw 20, 20
tap3:    times 8  dw -5,  1

SECTION .text


%macro AVG_MOV 2
    pavgw %2, %1
    mova  %1, %2
%endmacro

%macro ADDW 3
%if mmsize == 8
    paddw %1, %2
%else
    movu  %3, %2
    paddw %1, %3
%endif
%endmacro

%macro FILT_H 4
    paddw  %1, %4
    psubw  %1, %2  ; a-b
    psraw  %1, 2   ; (a-b)/4
    psubw  %1, %2  ; (a-b)/4-b
    paddw  %1, %3  ; (a-b)/4-b+c
    psraw  %1, 2   ; ((a-b)/4-b+c)/4
    paddw  %1, %3  ; ((a-b)/4-b+c)/4+c = (a-5*b+20*c)/16
%endmacro

%macro PRELOAD_V 0
    lea      r3, [r2*3]
    sub      r1, r3
    movu     m0, [r1+r2]
    movu     m1, [r1+r2*2]
    add      r1, r3
    movu     m2, [r1]
    movu     m3, [r1+r2]
    movu     m4, [r1+r2*2]
    add      r1, r3
%endmacro

%macro FILT_V 8
    movu     %6, [r1]
    paddw    %1, %6
    mova     %7, %2
    paddw    %7, %5
    mova     %8, %3
    paddw    %8, %4
    FILT_H   %1, %7, %8, [pw_16]
    psraw    %1, 1
    CLIPW    %1, [pb_0], [pw_pixel_max]
%endmacro

%macro MC 1
%define OP_MOV mova
INIT_MMX mmxext
%1 put, 4
INIT_XMM sse2
%1 put, 8

%define OP_MOV AVG_MOV
INIT_MMX mmxext
%1 avg, 4
INIT_XMM sse2
%1 avg, 8
%endmacro

%macro MCAxA_OP 7
%if ARCH_X86_32
cglobal %1_h264_qpel%4_%2_10, %5,%6,%7
    call stub_%1_h264_qpel%3_%2_10 %+ SUFFIX
    mov  r0, r0m
    mov  r1, r1m
    add  r0, %3*2
    add  r1, %3*2
    call stub_%1_h264_qpel%3_%2_10 %+ SUFFIX
    mov  r0, r0m
    mov  r1, r1m
    lea  r0, [r0+r2*%3]
    lea  r1, [r1+r2*%3]
    call stub_%1_h264_qpel%3_%2_10 %+ SUFFIX
    mov  r0, r0m
    mov  r1, r1m
    lea  r0, [r0+r2*%3+%3*2]
    lea  r1, [r1+r2*%3+%3*2]
    call stub_%1_h264_qpel%3_%2_10 %+ SUFFIX
    RET
%else ; ARCH_X86_64
cglobal %1_h264_qpel%4_%2_10, %5,%6 + 2,%7
    mov r%6, r0
%assign p1 %6+1
    mov r %+ p1, r1
    call stub_%1_h264_qpel%3_%2_10 %+ SUFFIX
    lea  r0, [r%6+%3*2]
    lea  r1, [r %+ p1+%3*2]
    call stub_%1_h264_qpel%3_%2_10 %+ SUFFIX
    lea  r0, [r%6+r2*%3]
    lea  r1, [r %+ p1+r2*%3]
    call stub_%1_h264_qpel%3_%2_10 %+ SUFFIX
    lea  r0, [r%6+r2*%3+%3*2]
    lea  r1, [r %+ p1+r2*%3+%3*2]
%if UNIX64 == 0 ; fall through to function
    call stub_%1_h264_qpel%3_%2_10 %+ SUFFIX
    RET
%endif
%endif
%endmacro

;cpu, put/avg, mc, 4/8, ...
%macro cglobal_mc 6
%assign i %3*2
%if cpuflag(sse2)
MCAxA_OP %1, %2, %3, i, %4,%5,%6
%endif

cglobal %1_h264_qpel%3_%2_10, %4,%5,%6
%if UNIX64 == 0 ; no prologue or epilogue for UNIX64
    call stub_%1_h264_qpel%3_%2_10 %+ SUFFIX
    RET
%endif

stub_%1_h264_qpel%3_%2_10 %+ SUFFIX:
%endmacro

;-----------------------------------------------------------------------------
; void ff_h264_qpel_mc00(uint8_t *dst, uint8_t *src, int stride)
;-----------------------------------------------------------------------------
%macro COPY4 0
    movu          m0, [r1     ]
    OP_MOV [r0     ], m0
    movu          m0, [r1+r2  ]
    OP_MOV [r0+r2  ], m0
    movu          m0, [r1+r2*2]
    OP_MOV [r0+r2*2], m0
    movu          m0, [r1+r3  ]
    OP_MOV [r0+r3  ], m0
%endmacro

%macro MC00 1
INIT_MMX mmxext
cglobal_mc %1, mc00, 4, 3,4,0
    lea           r3, [r2*3]
    COPY4
    ret

INIT_XMM sse2
cglobal %1_h264_qpel4_mc00_10, 3,4,5
    lea  r3, [r2*3]
    movq   m0, [r1]
    movq   m1, [r1+r2]
    movq   m2, [r1+2*r2]
    movq   m3, [r1+r3]
%ifidn %1, avg
    movq   m4, [r0]
    pavgw  m0, m4
    movq   m4, [r0+r2]
    pavgw  m1, m4
    movq   m4, [r0+2*r2]
    pavgw  m2, m4
    movq   m4, [r0+r3]
    pavgw  m3, m4
%endif
    movq      [r0], m0
    movq   [r0+r2], m1
    movq [r0+2*r2], m2
    movq   [r0+r3], m3
    RET

cglobal %1_h264_qpel8_mc00_10, 3,4
    lea  r3, [r2*3]
    COPY4
    lea  r0, [r0+r2*4]
    lea  r1, [r1+r2*4]
    COPY4
    RET

cglobal %1_h264_qpel16_mc00_10, 3,4
    mov r3d, 8
.loop:
    movu           m0, [r1      ]
    movu           m1, [r1   +16]
    OP_MOV [r0      ], m0
    OP_MOV [r0   +16], m1
    movu           m0, [r1+r2   ]
    movu           m1, [r1+r2+16]
    OP_MOV [r0+r2   ], m0
    OP_MOV [r0+r2+16], m1
    lea            r0, [r0+r2*2]
    lea            r1, [r1+r2*2]
    dec r3d
    jg .loop
    RET
%endmacro

%define OP_MOV mova
MC00 put

%define OP_MOV AVG_MOV
MC00 avg

;-----------------------------------------------------------------------------
; void ff_h264_qpel_mc20(uint8_t *dst, uint8_t *src, int stride)
;-----------------------------------------------------------------------------
%macro MC_CACHE 1
%define OP_MOV mova
INIT_MMX mmxext
%1 put, 4
INIT_XMM ssse3, cache64
%1 put, 8
INIT_XMM sse2
%1 put, 8

%define OP_MOV AVG_MOV
INIT_MMX mmxext
%1 avg, 4
INIT_XMM ssse3, cache64
%1 avg, 8
INIT_XMM sse2
%1 avg, 8
%endmacro

%macro MC20 2
cglobal_mc %1, mc20, %2, 3,4,9
    mov     r3d, %2
    mova     m1, [pw_pixel_max]
%if num_mmregs > 8
    mova     m8, [pw_16]
    %define p16 m8
%else
    %define p16 [pw_16]
%endif
.nextrow:
%if %0 == 4
    movu     m2, [r1-4]
    movu     m3, [r1-2]
    movu     m4, [r1+0]
    ADDW     m2, [r1+6], m5
    ADDW     m3, [r1+4], m5
    ADDW     m4, [r1+2], m5
%else ; movu is slow on these processors
%if mmsize==16
    movu     m2, [r1-4]
    movu     m0, [r1+6]
    mova     m6, m0
    psrldq   m0, 6

    paddw    m6, m2
    PALIGNR  m3, m0, m2, 2, m5
    PALIGNR  m7, m0, m2, 8, m5
    paddw    m3, m7
    PALIGNR  m4, m0, m2, 4, m5
    PALIGNR  m7, m0, m2, 6, m5
    paddw    m4, m7
    SWAP      2, 6
%else
    movu     m2, [r1-4]
    movu     m6, [r1+4]
    PALIGNR  m3, m6, m2, 2, m5
    paddw    m3, m6
    PALIGNR  m4, m6, m2, 4, m5
    PALIGNR  m7, m6, m2, 6, m5
    paddw    m4, m7
    paddw    m2, [r1+6]
%endif
%endif

    FILT_H   m2, m3, m4, p16
    psraw    m2, 1
    pxor     m0, m0
    CLIPW    m2, m0, m1
    OP_MOV [r0], m2
    add      r0, r2
    add      r1, r2
    dec     r3d
    jg .nextrow
    rep ret
%endmacro

MC_CACHE MC20

;-----------------------------------------------------------------------------
; void ff_h264_qpel_mc30(uint8_t *dst, uint8_t *src, int stride)
;-----------------------------------------------------------------------------
%macro MC30 2
cglobal_mc %1, mc30, %2, 3,5,9
    lea r4, [r1+2]
    jmp stub_%1_h264_qpel%2_mc10_10 %+ SUFFIX %+ .body
%endmacro

MC_CACHE MC30

;-----------------------------------------------------------------------------
; void ff_h264_qpel_mc10(uint8_t *dst, uint8_t *src, int stride)
;-----------------------------------------------------------------------------
%macro MC10 2
cglobal_mc %1, mc10, %2, 3,5,9
    mov      r4, r1
.body:
    mov     r3d, %2
    mova     m1, [pw_pixel_max]
%if num_mmregs > 8
    mova     m8, [pw_16]
    %define p16 m8
%else
    %define p16 [pw_16]
%endif
.nextrow:
%if %0 == 4
    movu     m2, [r1-4]
    movu     m3, [r1-2]
    movu     m4, [r1+0]
    ADDW     m2, [r1+6], m5
    ADDW     m3, [r1+4], m5
    ADDW     m4, [r1+2], m5
%else ; movu is slow on these processors
%if mmsize==16
    movu     m2, [r1-4]
    movu     m0, [r1+6]
    mova     m6, m0
    psrldq   m0, 6

    paddw    m6, m2
    PALIGNR  m3, m0, m2, 2, m5
    PALIGNR  m7, m0, m2, 8, m5
    paddw    m3, m7
    PALIGNR  m4, m0, m2, 4, m5
    PALIGNR  m7, m0, m2, 6, m5
    paddw    m4, m7
    SWAP      2, 6
%else
    movu     m2, [r1-4]
    movu     m6, [r1+4]
    PALIGNR  m3, m6, m2, 2, m5
    paddw    m3, m6
    PALIGNR  m4, m6, m2, 4, m5
    PALIGNR  m7, m6, m2, 6, m5
    paddw    m4, m7
    paddw    m2, [r1+6]
%endif
%endif

    FILT_H   m2, m3, m4, p16
    psraw    m2, 1
    pxor     m0, m0
    CLIPW    m2, m0, m1
    movu     m3, [r4]
    pavgw    m2, m3
    OP_MOV [r0], m2
    add      r0, r2
    add      r1, r2
    add      r4, r2
    dec     r3d
    jg .nextrow
    rep ret
%endmacro

MC_CACHE MC10

;-----------------------------------------------------------------------------
; void ff_h264_qpel_mc02(uint8_t *dst, uint8_t *src, int stride)
;-----------------------------------------------------------------------------
%macro V_FILT 10
v_filt%9_%10_10:
    add    r4, r2
.no_addr4:
    FILT_V m0, m1, m2, m3, m4, m5, m6, m7
    add    r1, r2
    add    r0, r2
    ret
%endmacro

INIT_MMX mmxext
RESET_MM_PERMUTATION
%assign i 0
%rep 4
V_FILT m0, m1, m2, m3, m4, m5, m6, m7, 4, i
SWAP 0,1,2,3,4,5
%assign i i+1
%endrep

INIT_XMM sse2
RESET_MM_PERMUTATION
%assign i 0
%rep 6
V_FILT m0, m1, m2, m3, m4, m5, m6, m7, 8, i
SWAP 0,1,2,3,4,5
%assign i i+1
%endrep

%macro MC02 2
cglobal_mc %1, mc02, %2, 3,4,8
    PRELOAD_V

    sub      r0, r2
%assign j 0
%rep %2
    %assign i (j % 6)
    call v_filt%2_ %+ i %+ _10.no_addr4
    OP_MOV [r0], m0
    SWAP 0,1,2,3,4,5
    %assign j j+1
%endrep
    ret
%endmacro

MC MC02

;-----------------------------------------------------------------------------
; void ff_h264_qpel_mc01(uint8_t *dst, uint8_t *src, int stride)
;-----------------------------------------------------------------------------
%macro MC01 2
cglobal_mc %1, mc01, %2, 3,5,8
    mov      r4, r1
.body:
    PRELOAD_V

    sub      r4, r2
    sub      r0, r2
%assign j 0
%rep %2
    %assign i (j % 6)
    call v_filt%2_ %+ i %+ _10
    movu     m7, [r4]
    pavgw    m0, m7
    OP_MOV [r0], m0
    SWAP 0,1,2,3,4,5
    %assign j j+1
%endrep
    ret
%endmacro

MC MC01

;-----------------------------------------------------------------------------
; void ff_h264_qpel_mc03(uint8_t *dst, uint8_t *src, int stride)
;-----------------------------------------------------------------------------
%macro MC03 2
cglobal_mc %1, mc03, %2, 3,5,8
    lea r4, [r1+r2]
    jmp stub_%1_h264_qpel%2_mc01_10 %+ SUFFIX %+ .body
%endmacro

MC MC03

;-----------------------------------------------------------------------------
; void ff_h264_qpel_mc11(uint8_t *dst, uint8_t *src, int stride)
;-----------------------------------------------------------------------------
%macro H_FILT_AVG 2-3
h_filt%1_%2_10:
;FILT_H with fewer registers and averaged with the FILT_V result
;m6,m7 are tmp registers, m0 is the FILT_V result, the rest are to be used next in the next iteration
;unfortunately I need three registers, so m5 will have to be re-read from memory
    movu     m5, [r4-4]
    ADDW     m5, [r4+6], m7
    movu     m6, [r4-2]
    ADDW     m6, [r4+4], m7
    paddw    m5, [pw_16]
    psubw    m5, m6  ; a-b
    psraw    m5, 2   ; (a-b)/4
    psubw    m5, m6  ; (a-b)/4-b
    movu     m6, [r4+0]
    ADDW     m6, [r4+2], m7
    paddw    m5, m6  ; (a-b)/4-b+c
    psraw    m5, 2   ; ((a-b)/4-b+c)/4
    paddw    m5, m6  ; ((a-b)/4-b+c)/4+c = (a-5*b+20*c)/16
    psraw    m5, 1
    CLIPW    m5, [pb_0], [pw_pixel_max]
;avg FILT_V, FILT_H
    pavgw    m0, m5
%if %0!=4
    movu     m5, [r1+r5]
%endif
    ret
%endmacro

INIT_MMX mmxext
RESET_MM_PERMUTATION
%assign i 0
%rep 3
H_FILT_AVG 4, i
SWAP 0,1,2,3,4,5
%assign i i+1
%endrep
H_FILT_AVG 4, i, 0

INIT_XMM sse2
RESET_MM_PERMUTATION
%assign i 0
%rep 6
%if i==1
H_FILT_AVG 8, i, 0
%else
H_FILT_AVG 8, i
%endif
SWAP 0,1,2,3,4,5
%assign i i+1
%endrep

%macro MC11 2
; this REALLY needs x86_64
cglobal_mc %1, mc11, %2, 3,6,8
    mov      r4, r1
.body:
    PRELOAD_V

    sub      r0, r2
    sub      r4, r2
    mov      r5, r2
    neg      r5
%assign j 0
%rep %2
    %assign i (j % 6)
    call v_filt%2_ %+ i %+ _10
    call h_filt%2_ %+ i %+ _10
%if %2==8 && i==1
    movu     m5, [r1+r5]
%endif
    OP_MOV [r0], m0
    SWAP 0,1,2,3,4,5
    %assign j j+1
%endrep
    ret
%endmacro

MC MC11

;-----------------------------------------------------------------------------
; void ff_h264_qpel_mc31(uint8_t *dst, uint8_t *src, int stride)
;-----------------------------------------------------------------------------
%macro MC31 2
cglobal_mc %1, mc31, %2, 3,6,8
    mov r4, r1
    add r1, 2
    jmp stub_%1_h264_qpel%2_mc11_10 %+ SUFFIX %+ .body
%endmacro

MC MC31

;-----------------------------------------------------------------------------
; void ff_h264_qpel_mc13(uint8_t *dst, uint8_t *src, int stride)
;-----------------------------------------------------------------------------
%macro MC13 2
cglobal_mc %1, mc13, %2, 3,7,12
    lea r4, [r1+r2]
    jmp stub_%1_h264_qpel%2_mc11_10 %+ SUFFIX %+ .body
%endmacro

MC MC13

;-----------------------------------------------------------------------------
; void ff_h264_qpel_mc33(uint8_t *dst, uint8_t *src, int stride)
;-----------------------------------------------------------------------------
%macro MC33 2
cglobal_mc %1, mc33, %2, 3,6,8
    lea r4, [r1+r2]
    add r1, 2
    jmp stub_%1_h264_qpel%2_mc11_10 %+ SUFFIX %+ .body
%endmacro

MC MC33

;-----------------------------------------------------------------------------
; void ff_h264_qpel_mc22(uint8_t *dst, uint8_t *src, int stride)
;-----------------------------------------------------------------------------
%macro FILT_H2 3
    psubw  %1, %2  ; a-b
    psubw  %2, %3  ; b-c
    psllw  %2, 2
    psubw  %1, %2  ; a-5*b+4*c
    psllw  %3, 4
    paddw  %1, %3  ; a-5*b+20*c
%endmacro

%macro FILT_VNRD 8
    movu     %6, [r1]
    paddw    %1, %6
    mova     %7, %2
    paddw    %7, %5
    mova     %8, %3
    paddw    %8, %4
    FILT_H2  %1, %7, %8
%endmacro

%macro HV 1
%if mmsize==16
%define PAD 12
%define COUNT 2
%else
%define PAD 4
%define COUNT 3
%endif
put_hv%1_10:
    neg      r2           ; This actually saves instructions
    lea      r1, [r1+r2*2-mmsize+PAD]
    lea      r4, [rsp+PAD+gprsize]
    mov     r3d, COUNT
.v_loop:
    movu     m0, [r1]
    sub      r1, r2
    movu     m1, [r1]
    sub      r1, r2
    movu     m2, [r1]
    sub      r1, r2
    movu     m3, [r1]
    sub      r1, r2
    movu     m4, [r1]
    sub      r1, r2
%assign i 0
%rep %1-1
    FILT_VNRD m0, m1, m2, m3, m4, m5, m6, m7
    psubw    m0, [pad20]
    movu     [r4+i*mmsize*3], m0
    sub      r1, r2
    SWAP 0,1,2,3,4,5
%assign i i+1
%endrep
    FILT_VNRD m0, m1, m2, m3, m4, m5, m6, m7
    psubw    m0, [pad20]
    movu     [r4+i*mmsize*3], m0
    add      r4, mmsize
    lea      r1, [r1+r2*8+mmsize]
%if %1==8
    lea      r1, [r1+r2*4]
%endif
    dec      r3d
    jg .v_loop
    neg      r2
    ret
%endmacro

INIT_MMX mmxext
HV 4
INIT_XMM sse2
HV 8

%macro H_LOOP 1
%if num_mmregs > 8
    %define s1 m8
    %define s2 m9
    %define s3 m10
    %define d1 m11
%else
    %define s1 [tap1]
    %define s2 [tap2]
    %define s3 [tap3]
    %define d1 [depad]
%endif
h%1_loop_op:
    movu       m1, [r1+mmsize-4]
    movu       m2, [r1+mmsize-2]
    mova       m3, [r1+mmsize+0]
    movu       m4, [r1+mmsize+2]
    movu       m5, [r1+mmsize+4]
    movu       m6, [r1+mmsize+6]
%if num_mmregs > 8
    pmaddwd    m1, s1
    pmaddwd    m2, s1
    pmaddwd    m3, s2
    pmaddwd    m4, s2
    pmaddwd    m5, s3
    pmaddwd    m6, s3
    paddd      m1, d1
    paddd      m2, d1
%else
    mova       m0, s1
    pmaddwd    m1, m0
    pmaddwd    m2, m0
    mova       m0, s2
    pmaddwd    m3, m0
    pmaddwd    m4, m0
    mova       m0, s3
    pmaddwd    m5, m0
    pmaddwd    m6, m0
    mova       m0, d1
    paddd      m1, m0
    paddd      m2, m0
%endif
    paddd      m3, m5
    paddd      m4, m6
    paddd      m1, m3
    paddd      m2, m4
    psrad      m1, 10
    psrad      m2, 10
    pslld      m2, 16
    pand       m1, [pd_65535]
    por        m1, m2
%if num_mmregs <= 8
    pxor       m0, m0
%endif
    CLIPW      m1, m0, m7
    add        r1, mmsize*3
    ret
%endmacro

INIT_MMX mmxext
H_LOOP 4
INIT_XMM sse2
H_LOOP 8

%macro MC22 2
cglobal_mc %1, mc22, %2, 3,7,12
%define PAD mmsize*8*4*2      ; SIZE*16*4*sizeof(pixel)
    mov      r6, rsp          ; backup stack pointer
    and     rsp, ~(mmsize-1)  ; align stack
    sub     rsp, PAD

    call put_hv%2_10

    mov       r3d, %2
    mova       m7, [pw_pixel_max]
%if num_mmregs > 8
    pxor       m0, m0
    mova       m8, [tap1]
    mova       m9, [tap2]
    mova      m10, [tap3]
    mova      m11, [depad]
%endif
    mov        r1, rsp
.h_loop:
    call h%2_loop_op

    OP_MOV   [r0], m1
    add        r0, r2
    dec       r3d
    jg .h_loop

    mov     rsp, r6          ; restore stack pointer
    ret
%endmacro

MC MC22

;-----------------------------------------------------------------------------
; void ff_h264_qpel_mc12(uint8_t *dst, uint8_t *src, int stride)
;-----------------------------------------------------------------------------
%macro MC12 2
cglobal_mc %1, mc12, %2, 3,7,12
%define PAD mmsize*8*4*2        ; SIZE*16*4*sizeof(pixel)
    mov        r6, rsp          ; backup stack pointer
    and       rsp, ~(mmsize-1)  ; align stack
    sub       rsp, PAD

    call put_hv%2_10

    xor       r4d, r4d
.body:
    mov       r3d, %2
    pxor       m0, m0
    mova       m7, [pw_pixel_max]
%if num_mmregs > 8
    mova       m8, [tap1]
    mova       m9, [tap2]
    mova      m10, [tap3]
    mova      m11, [depad]
%endif
    mov        r1, rsp
.h_loop:
    call h%2_loop_op

    movu       m3, [r1+r4-2*mmsize] ; movu needed for mc32, etc
    paddw      m3, [depad2]
    psrlw      m3, 5
    psubw      m3, [unpad]
    CLIPW      m3, m0, m7
    pavgw      m1, m3

    OP_MOV   [r0], m1
    add        r0, r2
    dec       r3d
    jg .h_loop

    mov     rsp, r6          ; restore stack pointer
    ret
%endmacro

MC MC12

;-----------------------------------------------------------------------------
; void ff_h264_qpel_mc32(uint8_t *dst, uint8_t *src, int stride)
;-----------------------------------------------------------------------------
%macro MC32 2
cglobal_mc %1, mc32, %2, 3,7,12
%define PAD mmsize*8*3*2  ; SIZE*16*4*sizeof(pixel)
    mov  r6, rsp          ; backup stack pointer
    and rsp, ~(mmsize-1)  ; align stack
    sub rsp, PAD

    call put_hv%2_10

    mov r4d, 2            ; sizeof(pixel)
    jmp stub_%1_h264_qpel%2_mc12_10 %+ SUFFIX %+ .body
%endmacro

MC MC32

;-----------------------------------------------------------------------------
; void ff_h264_qpel_mc21(uint8_t *dst, uint8_t *src, int stride)
;-----------------------------------------------------------------------------
%macro H_NRD 1
put_h%1_10:
    add       rsp, gprsize
    mov       r3d, %1
    xor       r4d, r4d
    mova       m6, [pad20]
.nextrow:
    movu       m2, [r5-4]
    movu       m3, [r5-2]
    movu       m4, [r5+0]
    ADDW       m2, [r5+6], m5
    ADDW       m3, [r5+4], m5
    ADDW       m4, [r5+2], m5

    FILT_H2    m2, m3, m4
    psubw      m2, m6
    mova [rsp+r4], m2
    add       r4d, mmsize*3
    add        r5, r2
    dec       r3d
    jg .nextrow
    sub       rsp, gprsize
    ret
%endmacro

INIT_MMX mmxext
H_NRD 4
INIT_XMM sse2
H_NRD 8

%macro MC21 2
cglobal_mc %1, mc21, %2, 3,7,12
    mov   r5, r1
.body:
%define PAD mmsize*8*3*2   ; SIZE*16*4*sizeof(pixel)
    mov   r6, rsp          ; backup stack pointer
    and  rsp, ~(mmsize-1)  ; align stack

    sub  rsp, PAD
    call put_h%2_10

    sub  rsp, PAD
    call put_hv%2_10

    mov r4d, PAD-mmsize    ; H buffer
    jmp stub_%1_h264_qpel%2_mc12_10 %+ SUFFIX %+ .body
%endmacro

MC MC21

;-----------------------------------------------------------------------------
; void ff_h264_qpel_mc23(uint8_t *dst, uint8_t *src, int stride)
;-----------------------------------------------------------------------------
%macro MC23 2
cglobal_mc %1, mc23, %2, 3,7,12
    lea   r5, [r1+r2]
    jmp stub_%1_h264_qpel%2_mc21_10 %+ SUFFIX %+ .body
%endmacro

MC MC23

%if ARCH_X86_64 && HAVE_AVX2_EXTERNAL

%macro AVG_MOV_U 2
    pavgw %2, %1
    movu  %1, %2
%endmacro

%macro MC00_16_AVX2 1
cglobal %1_h264_qpel16_mc00_10, 3,5,4
    lea      r3, [r2*3]
    mov     r4d, 4
.loop:
    movu     m0, [r1]
    movu     m1, [r1+r2]
    movu     m2, [r1+r2*2]
    movu     m3, [r1+r3]
    OP_YMM  [r0],      m0
    OP_YMM  [r0+r2],   m1
    OP_YMM  [r0+r2*2], m2
    OP_YMM  [r0+r3],   m3
    lea      r0, [r0+r2*4]
    lea      r1, [r1+r2*4]
    dec     r4d
    jg     .loop
    RET
%endmacro

%macro MC20_16_AVX2 1
cglobal %1_h264_qpel16_mc20_10, 3,4,10
    mov     r3d, 16
    mova     m1, [pw_pixel_max]
    mova     m8, [pw_16_y]
    pxor     m9, m9
.nextrow:
    movu     m2, [r1-4]
    paddw    m2, [r1+6]
    movu     m3, [r1-2]
    paddw    m3, [r1+4]
    movu     m4, [r1]
    paddw    m4, [r1+2]
    FILT_H   m2, m3, m4, m8
    psraw    m2, 1
    CLIPW    m2, m9, m1
    OP_YMM  [r0], m2
    add      r0, r2
    add      r1, r2
    dec     r3d
    jg .nextrow
    RET
%endmacro

%macro MC10_30_16_AVX2 1
cglobal %1_h264_qpel16_mc30_10, 3,5,10
    lea      r4, [r1+2]
    jmp %1_h264_qpel16_mc10_10_avx2_body

cglobal %1_h264_qpel16_mc10_10, 3,5,10
    mov      r4, r1
%1_h264_qpel16_mc10_10_avx2_body:
    mov     r3d, 16
    mova     m1, [pw_pixel_max]
    mova     m8, [pw_16_y]
    pxor     m9, m9
.nextrow:
    movu     m2, [r1-4]
    paddw    m2, [r1+6]
    movu     m3, [r1-2]
    paddw    m3, [r1+4]
    movu     m4, [r1]
    paddw    m4, [r1+2]
    FILT_H   m2, m3, m4, m8
    psraw    m2, 1
    CLIPW    m2, m9, m1
    pavgw    m2, [r4]
    OP_YMM  [r0], m2
    add      r0, r2
    add      r1, r2
    add      r4, r2
    dec     r3d
    jg .nextrow
    RET
%endmacro

%macro FILT_V_AVX2 8 ; m0..m4, new_m5, t1, t2 (m8=pw_16_y, m9=0, m10=pw_pixel_max)
    movu     %6, [r1]
    paddw    %1, %6
    paddw    %7, %2, %5
    paddw    %8, %3, %4
    FILT_H   %1, %7, %8, m8
    psraw    %1, 1
    CLIPW    %1, m9, m10
%endmacro

%macro MC02_16_AVX2 1
cglobal %1_h264_qpel16_mc02_10, 3,5,11
    PRELOAD_V
    mova     m8, [pw_16_y]
    pxor     m9, m9
    mova    m10, [pw_pixel_max]
    mov     r4d, 8
.loop:
    FILT_V_AVX2 m0, m1, m2, m3, m4, m5, m6, m7
    OP_YMM  [r0], m0
    add      r1, r2

    FILT_V_AVX2 m1, m2, m3, m4, m5, m6, m7, m0
    OP_YMM  [r0+r2], m1
    add      r1, r2

    mova     m0, m2
    mova     m1, m3
    mova     m2, m4
    mova     m3, m5
    mova     m4, m6
    lea      r0, [r0+2*r2]
    dec     r4d
    jg     .loop
    RET
%endmacro

%macro MC01_03_16_AVX2 1
cglobal %1_h264_qpel16_mc03_10, 3,6,11
    lea      r4, [r1+r2]
    jmp %1_h264_qpel16_mc01_10_avx2_body

cglobal %1_h264_qpel16_mc01_10, 3,6,11
    mov      r4, r1
%1_h264_qpel16_mc01_10_avx2_body:
    PRELOAD_V
    mova     m8, [pw_16_y]
    pxor     m9, m9
    mova    m10, [pw_pixel_max]
    mov     r5d, 8
.loop:
    FILT_V_AVX2 m0, m1, m2, m3, m4, m5, m6, m7
    pavgw    m0, [r4]
    OP_YMM  [r0], m0
    add      r1, r2

    FILT_V_AVX2 m1, m2, m3, m4, m5, m6, m7, m0
    pavgw    m1, [r4+r2]
    OP_YMM  [r0+r2], m1
    add      r1, r2

    mova     m0, m2
    mova     m1, m3
    mova     m2, m4
    mova     m3, m5
    mova     m4, m6
    lea      r0, [r0+2*r2]
    lea      r4, [r4+2*r2]
    dec     r5d
    jg     .loop
    RET
%endmacro

%macro H_FILT_INLINE_AVX2 4 ; src_expr, dst_ym, t1, t2 (m8=pw_16_y, m9=0, m10=pw_pixel_max)
    movu     %2, [%1-4]
    paddw    %2, [%1+6]
    movu     %3, [%1-2]
    paddw    %3, [%1+4]
    movu     %4, [%1]
    paddw    %4, [%1+2]
    FILT_H   %2, %3, %4, m8
    psraw    %2, 1
    CLIPW    %2, m9, m10
%endmacro

%macro MC11_31_13_33_16_AVX2 1
cglobal %1_h264_qpel16_mc31_10, 3,6,14
    mov      r4, r1
    add      r1, 2
    jmp %1_h264_qpel16_mc11_10_avx2_body

cglobal %1_h264_qpel16_mc13_10, 3,6,14
    lea      r4, [r1+r2]
    jmp %1_h264_qpel16_mc11_10_avx2_body

cglobal %1_h264_qpel16_mc33_10, 3,6,14
    lea      r4, [r1+r2]
    add      r1, 2
    jmp %1_h264_qpel16_mc11_10_avx2_body

cglobal %1_h264_qpel16_mc11_10, 3,6,14
    mov      r4, r1
%1_h264_qpel16_mc11_10_avx2_body:
    PRELOAD_V
    mova     m8, [pw_16_y]
    pxor     m9, m9
    mova    m10, [pw_pixel_max]
    mov     r5d, 8
.loop:
    FILT_V_AVX2 m0, m1, m2, m3, m4, m5, m6, m7
    H_FILT_INLINE_AVX2 r4, m11, m12, m13
    pavgw    m0, m11
    OP_YMM  [r0], m0
    add      r1, r2

    FILT_V_AVX2 m1, m2, m3, m4, m5, m6, m7, m0
    H_FILT_INLINE_AVX2 r4+r2, m11, m12, m13
    pavgw    m1, m11
    OP_YMM  [r0+r2], m1
    add      r1, r2

    mova     m0, m2
    mova     m1, m3
    mova     m2, m4
    mova     m3, m5
    mova     m4, m6
    lea      r0, [r0+2*r2]
    lea      r4, [r4+2*r2]
    dec     r5d
    jg     .loop
    RET
%endmacro

; Shared internal helper: vertical unrounded filter for 16x16 10-bit (cols -2..21)
; In: r1=src, r2=stride, r5=buf (16 rows x 64 bytes, 32B aligned)
; Clobbers: r3, r4, r6, m0..m9
INIT_YMM avx2
put_hv16_10_avx2:
    lea      r3, [r1-4]
    sub      r3, r2
    sub      r3, r2            ; r3 = src - 2*stride - 4
    mov      r6, r3            ; save base src for Pass 2
    mov      r4, r5            ; cur buf row
    mova     m9, [pad20]

    ; Pass 1: cols -2..13 (16 pixels in YMM -> [buf + y*64 + 0])
    movu     m0, [r3]
    movu     m1, [r3+r2]
    lea      r3, [r3+2*r2]
    movu     m2, [r3]
    movu     m3, [r3+r2]
    lea      r3, [r3+2*r2]
    movu     m4, [r3]
    add      r3, r2
    mov     r1d, 8             ; note: caller does not need r1 after put_hv16_10_avx2
ALIGN 16
.loop_y:
    movu     m5, [r3]
    paddw    m0, m5
    paddw    m6, m1, m4
    paddw    m7, m2, m3
    FILT_H2  m0, m6, m7
    psubw    m0, m9
    movu    [r4], m0

    movu     m6, [r3+r2]
    paddw    m1, m6
    paddw    m7, m2, m5
    paddw    m8, m3, m4
    FILT_H2  m1, m7, m8
    psubw    m1, m9
    movu    [r4+64], m1

    mova     m0, m2
    mova     m1, m3
    mova     m2, m4
    mova     m3, m5
    mova     m4, m6
    lea      r3, [r3+2*r2]
    add      r4, 128
    dec     r1d
    jg     .loop_y

    ; Pass 2: cols 14..21 (8 pixels in XMM -> [buf + y*64 + 32])
    lea      r3, [r6+32]
    lea      r4, [r5+32]
    movu    xm0, [r3]
    movu    xm1, [r3+r2]
    lea      r3, [r3+2*r2]
    movu    xm2, [r3]
    movu    xm3, [r3+r2]
    lea      r3, [r3+2*r2]
    movu    xm4, [r3]
    add      r3, r2
    mov     r1d, 8
ALIGN 16
.loop_x:
    movu    xm5, [r3]
    vpaddw  xm0, xm0, xm5
    vpaddw  xm6, xm1, xm4
    vpaddw  xm7, xm2, xm3
    vpsubw  xm0, xm0, xm6
    vpsubw  xm6, xm6, xm7
    vpsllw  xm6, xm6, 2
    vpsubw  xm0, xm0, xm6
    vpsllw  xm7, xm7, 4
    vpaddw  xm0, xm0, xm7
    vpsubw  xm0, xm0, xm9
    mova   [r4], xm0

    movu    xm6, [r3+r2]
    vpaddw  xm1, xm1, xm6
    vpaddw  xm7, xm2, xm5
    vpaddw  xm8, xm3, xm4
    vpsubw  xm1, xm1, xm7
    vpsubw  xm7, xm7, xm8
    vpsllw  xm7, xm7, 2
    vpsubw  xm1, xm1, xm7
    vpsllw  xm8, xm8, 4
    vpaddw  xm1, xm1, xm8
    vpsubw  xm1, xm1, xm9
    mova   [r4+64], xm1

    vmovdqa xm0, xm2
    vmovdqa xm1, xm3
    vmovdqa xm2, xm4
    vmovdqa xm3, xm5
    vmovdqa xm4, xm6
    lea      r3, [r3+2*r2]
    add      r4, 128
    dec     r1d
    jg     .loop_x
    ret

; Shared internal helper: horizontal unrounded filter for 16x16 10-bit (for mc21/mc23)
; In: r4=src_h, r2=stride, r5=buf_h (16 rows x 64 bytes, 32B aligned)
put_h16_10_avx2:
    mov     r3d, 16
    mov      r6, r5
    mova     m6, [pad20]
ALIGN 16
.nextrow:
    movu     m2, [r4-4]
    paddw    m2, [r4+6]
    movu     m3, [r4-2]
    paddw    m3, [r4+4]
    movu     m4, [r4]
    paddw    m4, [r4+2]
    FILT_H2  m2, m3, m4
    psubw    m2, m6
    movu    [r6], m2
    add      r6, 64
    add      r4, r2
    dec     r3d
    jg .nextrow
    ret

%macro H16_HV2_STEP_AVX2 0 ; r1=row_ptr, m0=0, m7=pw_pixel_max, m8=tap1, m9=tap2, m10=tap3, m11=depad, m12=pd_65535 -> m1
    movu     m1, [r1]
    movu     m2, [r1+2]
    movu     m3, [r1+4]
    movu     m4, [r1+6]
    movu     m5, [r1+8]
    movu     m6, [r1+10]
    pmaddwd  m1, m8
    pmaddwd  m2, m8
    pmaddwd  m3, m9
    pmaddwd  m4, m9
    pmaddwd  m5, m10
    pmaddwd  m6, m10
    paddd    m1, m11
    paddd    m2, m11
    paddd    m3, m5
    paddd    m4, m6
    paddd    m1, m3
    paddd    m2, m4
    psrad    m1, 10
    psrad    m2, 10
    pslld    m2, 16
    pand     m1, m12
    por      m1, m2
    CLIPW    m1, m0, m7
%endmacro

%macro MC22_16_AVX2 1
cglobal %1_h264_qpel16_mc22_10, 3,7,13, 1024
    mov      r5, rsp
    call put_hv16_10_avx2

    mov     r3d, 16
    pxor     m0, m0
    mova     m7, [pw_pixel_max]
    mova     m8, [tap1]
    mova     m9, [tap2]
    mova    m10, [tap3]
    mova    m11, [depad]
    mova    m12, [pd_65535]
    mov      r1, rsp
ALIGN 16
.h_loop:
    H16_HV2_STEP_AVX2
    OP_YMM  [r0], m1
    add      r1, 64
    add      r0, r2
    dec     r3d
    jg .h_loop
    RET
%endmacro

%macro MC12_32_21_23_16_AVX2 1
cglobal %1_h264_qpel16_mc32_10, 3,7,15, 2048
    mov      r5, rsp
    call put_hv16_10_avx2
    mov     r4d, 6
    jmp %1_h264_qpel16_mc12_10_avx2_body

cglobal %1_h264_qpel16_mc21_10, 3,7,15, 2048
    mov      r4, r1
    lea      r5, [rsp+1024]
    call put_h16_10_avx2
    mov      r5, rsp
    call put_hv16_10_avx2
    mov     r4d, 1024
    jmp %1_h264_qpel16_mc12_10_avx2_body

cglobal %1_h264_qpel16_mc23_10, 3,7,15, 2048
    lea      r4, [r1+r2]
    lea      r5, [rsp+1024]
    call put_h16_10_avx2
    mov      r5, rsp
    call put_hv16_10_avx2
    mov     r4d, 1024
    jmp %1_h264_qpel16_mc12_10_avx2_body

cglobal %1_h264_qpel16_mc12_10, 3,7,15, 2048
    mov      r5, rsp
    call put_hv16_10_avx2
    mov     r4d, 4
%1_h264_qpel16_mc12_10_avx2_body:
    mov     r3d, 16
    pxor     m0, m0
    mova     m7, [pw_pixel_max]
    mova     m8, [tap1]
    mova     m9, [tap2]
    mova    m10, [tap3]
    mova    m11, [depad]
    mova    m12, [pd_65535]
    mova    m13, [depad2]
    mova    m14, [unpad]
    mov      r1, rsp
ALIGN 16
.h_loop:
    H16_HV2_STEP_AVX2
    movu     m3, [r1+r4]
    paddw    m3, m13
    psrlw    m3, 5
    psubw    m3, m14
    CLIPW    m3, m0, m7
    pavgw    m1, m3
    OP_YMM  [r0], m1
    add      r1, 64
    add      r0, r2
    dec     r3d
    jg .h_loop
    RET
%endmacro

; ============================================================================
; 10-BIT QPEL8 COMPLETE AVX2 (2 rows per YMM, ZERO stack!)
; Exact 32-byte row footprint [src-4 .. src+27] (cols -2..+13).
; ============================================================================

%macro STORE_2ROWS8_10_AVX2 3 ; op, in_idx, tmp_idx (r0=dst, r2=stride)
    vextracti128 xm%3, m%2, 1
%ifidn %1, avg
    vpavgw       xm%2, xm%2, [r0]
    vpavgw       xm%3, xm%3, [r0+r2]
%endif
    vmovdqu      [r0], xm%2
    vmovdqu   [r0+r2], xm%3
%endmacro

; Compute 2 rows of 8-pixel 10-bit H halfpel from [%1] and [%1+r2] -> m%2
; Clobbers m%2..m%5 (4 YMM regs). Exact 26B footprint [-4..+21].
%macro H8_10_2ROWS_INLINE_AVX2 5 ; src_reg, dst_idx, t1_idx, t2_idx, t3_idx
    vmovdqu     xm%2, [%1-4]
    vinserti128  m%2, m%2, [%1+r2-4], 1
    vmovdqu     xm%3, [%1+6]
    vinserti128  m%3, m%3, [%1+r2+6], 1
    vpaddw       m%2, m%2, m%3            ; a = s[-2] + s[+3]

    vmovdqu     xm%3, [%1-2]
    vinserti128  m%3, m%3, [%1+r2-2], 1
    vmovdqu     xm%4, [%1+4]
    vinserti128  m%4, m%4, [%1+r2+4], 1
    vpaddw       m%3, m%3, m%4            ; b = s[-1] + s[+2]

    vmovdqu     xm%4, [%1]
    vinserti128  m%4, m%4, [%1+r2], 1
    vmovdqu     xm%5, [%1+2]
    vinserti128  m%5, m%5, [%1+r2+2], 1
    vpaddw       m%4, m%4, m%5            ; c = s[0] + s[+1]

    FILT_H       m%2, m%3, m%4, [pw_16_y]
    vpsraw       m%2, m%2, 1
    vpxor        m%5, m%5, m%5
    CLIPW        m%2, m%5, [pw_pixel_max]
%endmacro

%macro PRELOAD_HV8_10_AVX2 0 ; r1=src, r2=stride -> r1=src+3*s-4, m0..m4 = rows -2..+2
    lea           r1, [r1-4]
    sub           r1, r2
    sub           r1, r2
    vmovdqu       m0, [r1]                ; r0 (-2..+13)
    vmovdqu       m1, [r1+r2]             ; r1
    lea           r1, [r1+2*r2]
    vmovdqu       m2, [r1]                ; r2
    vmovdqu       m3, [r1+r2]             ; r3
    lea           r1, [r1+2*r2]
    vmovdqu       m4, [r1]                ; r4
    add           r1, r2                  ; r1 = src + 3*s - 4 (points to r5)
%endmacro

; Compute 2 rows of 8-pixel 10-bit HV -> m8, keeping V[0..7]-pad20 in m10 & V[1..8]-pad20 in m11
; Rotates m0..m4 forward by 2 rows, advances r1 += 2*r2. Zero over-read on final iter!
%macro HV8_10_2ROWS_STEP_AVX2 0
    vmovdqu       m5, [r1]                ; r5
    vpaddw        m0, m0, m5
    vpaddw        m6, m1, m4
    vpaddw        m7, m2, m3
    FILT_H2       m0, m6, m7
    vpsubw        m6, m0, [pad20]         ; m6 = V_y(-2..+13) - pad20

    vmovdqu       m0, [r1+r2]             ; r6
    vpaddw        m1, m1, m0
    vpaddw        m7, m2, m5
    vpaddw        m8, m3, m4
    FILT_H2       m1, m7, m8
    vpsubw        m7, m1, [pad20]         ; m7 = V_{y+1}(-2..+13) - pad20

    vmovdqa       m8, m0                  ; rotate window forward by 2 rows
    vmovdqa       m0, m2
    vmovdqa       m1, m3
    vmovdqa       m2, m4
    vmovdqa       m3, m5
    vmovdqa       m4, m8
    lea           r1, [r1+2*r2]

    vperm2i128    m5, m6, m7, 0x20        ; V_lo = [V_y(-2..5) | V_{y+1}(-2..5)]
    vperm2i128    m7, m6, m7, 0x31        ; V_hi = [V_y(6..13) | V_{y+1}(6..13)]

    vpmaddwd      m8, m5, [tap1]          ; even: tap1
    vpalignr      m9, m7, m5, 2
    vpmaddwd      m9, m9, [tap1]          ; odd:  tap1
    vpalignr     m10, m7, m5, 4           ; V[0..7] - pad20 (mc12)
    vpmaddwd     m12, m10, [tap2]         ; even: tap2
    vpaddd        m8, m8, m12
    vpalignr     m11, m7, m5, 6           ; V[1..8] - pad20 (mc32)
    vpmaddwd     m12, m11, [tap2]         ; odd:  tap2
    vpaddd        m9, m9, m12
    vpalignr     m12, m7, m5, 8
    vpmaddwd     m12, m12, [tap3]         ; even: tap3
    vpaddd        m8, m8, m12
    vpalignr     m12, m7, m5, 10
    vpmaddwd     m12, m12, [tap3]         ; odd:  tap3
    vpaddd        m9, m9, m12
    vpaddd        m8, m8, [depad]
    vpaddd        m9, m9, [depad]
    vpsrad        m8, m8, 10
    vpsrad        m9, m9, 10
    vpslld        m9, m9, 16
    vpand         m8, m8, [pd_65535]
    vpor          m8, m8, m9
    vpxor        m12, m12, m12
    CLIPW         m8, m12, [pw_pixel_max]
%endmacro

%macro MC20_8_10_AVX2 1
cglobal %1_h264_qpel8_mc20_10, 3,4,6 ; ONLY 6 YMM regs -> 0 Win64 callee-saves!
    mov          r3d, 4
ALIGN 16
.loop:
    H8_10_2ROWS_INLINE_AVX2 r1, 0, 1, 2, 3
    STORE_2ROWS8_10_AVX2 %1, 0, 1
    lea           r0, [r0+2*r2]
    lea           r1, [r1+2*r2]
    dec          r3d
    jg         .loop
    RET
%endmacro

%macro MC10_30_8_10_AVX2 2 ; op, mc10 vs mc30
cglobal %1_h264_qpel8_%2_10, 3,4,6 ; ONLY 6 YMM regs -> 0 Win64 callee-saves!
    mov          r3d, 4
ALIGN 16
.loop:
    vmovdqu      xm0, [r1-4]
    vinserti128   m0, m0, [r1+r2-4], 1
    vmovdqu      xm1, [r1+6]
    vinserti128   m1, m1, [r1+r2+6], 1
    vpaddw        m0, m0, m1
    vmovdqu      xm1, [r1-2]
    vinserti128   m1, m1, [r1+r2-2], 1
    vmovdqu      xm2, [r1+4]
    vinserti128   m2, m2, [r1+r2+4], 1
    vpaddw        m1, m1, m2
    vmovdqu      xm2, [r1]                ; s[0] (free for mc10!)
    vinserti128   m2, m2, [r1+r2], 1
    vmovdqu      xm3, [r1+2]              ; s[+1] (free for mc30!)
    vinserti128   m3, m3, [r1+r2+2], 1
    vpaddw        m4, m2, m3
    FILT_H        m0, m1, m4, [pw_16_y]
    vpsraw        m0, m0, 1
    vpxor         m5, m5, m5
    CLIPW         m0, m5, [pw_pixel_max]
%ifidn %2, mc10
    vpavgw        m0, m0, m2
%else
    vpavgw        m0, m0, m3
%endif
    STORE_2ROWS8_10_AVX2 %1, 0, 1
    lea           r0, [r0+2*r2]
    lea           r1, [r1+2*r2]
    dec          r3d
    jg         .loop
    RET
%endmacro

%macro PRELOAD_V8_10_AVX2 0 ; r1=src, r2=stride -> r1=src+4*s, m0..m4=[r0|r1]..[r4|r5]
    sub           r1, r2
    sub           r1, r2
    vmovdqu      xm0, [r1]                ; r0
    vmovdqu      xm1, [r1+r2]             ; r1
    lea           r1, [r1+2*r2]
    vmovdqu      xm2, [r1]                ; r2 (src+0)
    vmovdqu      xm3, [r1+r2]             ; r3 (src+1)
    lea           r1, [r1+2*r2]
    vmovdqu      xm4, [r1]                ; r4 (src+2)
    vmovdqu      xm5, [r1+r2]             ; r5 (src+3)
    lea           r1, [r1+2*r2]           ; r1 = src+4*s (points to r6)
    vinserti128   m0, m0, xm1, 1
    vinserti128   m1, m1, xm2, 1
    vinserti128   m2, m2, xm3, 1
    vinserti128   m3, m3, xm4, 1
    vinserti128   m4, m4, xm5, 1
%endmacro

; Compute 2 rows of 8-pixel 10-bit V -> m6; loads r6 into m5=[r5|r6]; clobbers m0, m5, m6, m7 (preserves m1..m4!)
%macro V8_10_2ROWS_STEP_AVX2 0
    vextracti128 xm5, m4, 1
    vinserti128   m5, m5, [r1], 1         ; [r5 | r6]
    vpaddw        m6, m0, m5              ; a
    vpaddw        m7, m1, m4              ; b
    vpaddw        m0, m2, m3              ; c (m0 dead!)
    FILT_H        m6, m7, m0, [pw_16_y]
    vpsraw        m6, m6, 1
    vpxor         m7, m7, m7
    CLIPW         m6, m7, [pw_pixel_max]
%endmacro

%macro V8_10_2ROWS_ADVANCE_AVX2 0
    vmovdqa       m0, m2
    vmovdqa       m1, m3
    vmovdqa       m2, m4
    vmovdqa       m3, m5
    vextracti128 xm4, m5, 1
    vinserti128   m4, m4, [r1+r2], 1      ; [r6 | r7]
    lea           r1, [r1+2*r2]
    lea           r0, [r0+2*r2]
%endmacro

%macro MC02_8_10_AVX2 1
cglobal %1_h264_qpel8_mc02_10, 3,4,8
    PRELOAD_V8_10_AVX2
    mov          r3d, 3
ALIGN 16
.loop:
    V8_10_2ROWS_STEP_AVX2
    STORE_2ROWS8_10_AVX2 %1, 6, 7
    V8_10_2ROWS_ADVANCE_AVX2
    dec          r3d
    jg         .loop
    V8_10_2ROWS_STEP_AVX2
    STORE_2ROWS8_10_AVX2 %1, 6, 7
    RET
%endmacro

%macro MC01_03_8_10_AVX2 2 ; op, mc01 vs mc03
cglobal %1_h264_qpel8_%2_10, 3,4,8
    PRELOAD_V8_10_AVX2
    mov          r3d, 3
ALIGN 16
.loop:
    V8_10_2ROWS_STEP_AVX2
%ifidn %2, mc01
    vpavgw        m6, m6, m2
%else
    vpavgw        m6, m6, m3
%endif
    STORE_2ROWS8_10_AVX2 %1, 6, 7
    V8_10_2ROWS_ADVANCE_AVX2
    dec          r3d
    jg         .loop
    V8_10_2ROWS_STEP_AVX2
%ifidn %2, mc01
    vpavgw        m6, m6, m2
%else
    vpavgw        m6, m6, m3
%endif
    STORE_2ROWS8_10_AVX2 %1, 6, 7
    RET
%endmacro

%macro MC11_31_13_33_8_10_AVX2 1
cglobal %1_h264_qpel8_mc31_10, 3,5,11
    mov           r4, r1
    add           r1, 2
    jmp %1_h264_qpel8_mc11_10_avx2_body

cglobal %1_h264_qpel8_mc13_10, 3,5,11
    lea           r4, [r1+r2]
    jmp %1_h264_qpel8_mc11_10_avx2_body

cglobal %1_h264_qpel8_mc33_10, 3,5,11
    lea           r4, [r1+r2]
    add           r1, 2
    jmp %1_h264_qpel8_mc11_10_avx2_body

cglobal %1_h264_qpel8_mc11_10, 3,5,11
    mov           r4, r1
%1_h264_qpel8_mc11_10_avx2_body:
    PRELOAD_V8_10_AVX2
    mov          r3d, 3
ALIGN 16
.loop:
    V8_10_2ROWS_STEP_AVX2                 ; m6 = V (preserves m1..m5!)
    H8_10_2ROWS_INLINE_AVX2 r4, 7, 8, 9, 10
    vpavgw        m6, m6, m7
    STORE_2ROWS8_10_AVX2 %1, 6, 7
    V8_10_2ROWS_ADVANCE_AVX2
    lea           r4, [r4+2*r2]
    dec          r3d
    jg         .loop
    V8_10_2ROWS_STEP_AVX2
    H8_10_2ROWS_INLINE_AVX2 r4, 7, 8, 9, 10
    vpavgw        m6, m6, m7
    STORE_2ROWS8_10_AVX2 %1, 6, 7
    RET
%endmacro

%macro MC22_8_10_AVX2 1
cglobal %1_h264_qpel8_mc22_10, 3,4,13
    PRELOAD_HV8_10_AVX2
    mov          r3d, 4
ALIGN 16
.loop:
    HV8_10_2ROWS_STEP_AVX2
    STORE_2ROWS8_10_AVX2 %1, 8, 6
    lea           r0, [r0+2*r2]
    dec          r3d
    jg         .loop
    RET
%endmacro

%macro MC12_32_8_10_AVX2 2
cglobal %1_h264_qpel8_%2_10, 3,4,13
    PRELOAD_HV8_10_AVX2
    mov          r3d, 4
ALIGN 16
.loop:
    HV8_10_2ROWS_STEP_AVX2
%ifidn %2, mc12
    vpaddw       m10, m10, [depad2]
    vpsrlw       m10, m10, 5
    vpsubw       m10, m10, [unpad]
    CLIPW        m10, m12, [pw_pixel_max]
    vpavgw        m8, m8, m10
%else
    vpaddw       m11, m11, [depad2]
    vpsrlw       m11, m11, 5
    vpsubw       m11, m11, [unpad]
    CLIPW        m11, m12, [pw_pixel_max]
    vpavgw        m8, m8, m11
%endif
    STORE_2ROWS8_10_AVX2 %1, 8, 6
    lea           r0, [r0+2*r2]
    dec          r3d
    jg         .loop
    RET
%endmacro

%macro MC21_23_8_10_AVX2 2
cglobal %1_h264_qpel8_%2_10, 3,5,13
%ifidn %2, mc21
    mov           r4, r1
%else
    lea           r4, [r1+r2]
%endif
    PRELOAD_HV8_10_AVX2
    mov          r3d, 4
ALIGN 16
.loop:
    HV8_10_2ROWS_STEP_AVX2
    H8_10_2ROWS_INLINE_AVX2 r4, 9, 10, 11, 12
    vpavgw        m8, m8, m9
    STORE_2ROWS8_10_AVX2 %1, 8, 6
    lea           r0, [r0+2*r2]
    lea           r4, [r4+2*r2]
    dec          r3d
    jg         .loop
    RET
%endmacro

; ============================================================================
; 10-BIT QPEL4 COMPLETE ZERO-MMX AVX2 (ALL 4 ROWS IN 1 SHOT, ZERO STACK!)
; ============================================================================

; Load 4 rows of 4 uint16 pixels (8B each) from [%1] (stride r2, r3=3*r2) into m%2
%macro LOAD_4x8B_YMM 3 ; ptr_expr, dst_idx, tmp_idx
    vmovq       xm%2, [%1]
    vmovhps     xm%2, xm%2, [%1+r2]
    vmovq       xm%3, [%1+2*r2]
    vmovhps     xm%3, xm%3, [%1+r3]
    vinserti128  m%2, m%2, xm%3, 1
%endmacro

%macro STORE_4x8B_YMM 4 ; op, in_idx, t1_idx, t2_idx
    vextracti128 xm%3, m%2, 1
%ifidn %1, avg
    vmovq       xm%4, [r0]
    vmovhps     xm%4, xm%4, [r0+r2]
    vpavgw      xm%2, xm%2, xm%4
    vmovq       xm%4, [r0+2*r2]
    vmovhps     xm%4, xm%4, [r0+r3]
    vpavgw      xm%3, xm%3, xm%4
%endif
    vmovq       [r0], xm%2
    vmovhps  [r0+r2], xm%2
    vmovq  [r0+2*r2], xm%3
    vmovhps  [r0+r3], xm%3
%endmacro

; Compute all 4 rows of 4-pixel 10-bit H halfpel from [%1] -> m%2 (uses m%2..m%6, 5 regs!)
; Keeps m%4 = s[0], m%5 = s[+1] when %7==1? Simpler: standalone macro for mc20/mc11..33!
%macro H4_10_4ROWS_AVX2 6 ; src_reg, dst_idx, t1_idx, t2_idx, t3_idx, t4_idx
    LOAD_4x8B_YMM %1-4, %2, %6
    LOAD_4x8B_YMM %1+6, %3, %6
    vpaddw       m%2, m%2, m%3
    LOAD_4x8B_YMM %1-2, %3, %6
    LOAD_4x8B_YMM %1+4, %4, %6
    vpaddw       m%3, m%3, m%4
    LOAD_4x8B_YMM %1,   %4, %6
    LOAD_4x8B_YMM %1+2, %5, %6
    vpaddw       m%4, m%4, m%5
    FILT_H       m%2, m%3, m%4, [pw_16_y]
    vpsraw       m%2, m%2, 1
    vpxor        m%6, m%6, m%6
    CLIPW        m%2, m%6, [pw_pixel_max]
%endmacro

%macro MC20_4_10_AVX2 1
cglobal %1_h264_qpel4_mc20_10, 3,4,6 ; ONLY 6 YMM regs -> 0 Win64 callee-saves!
    lea           r3, [r2*3]
    H4_10_4ROWS_AVX2 r1, 0, 1, 2, 3, 4
    STORE_4x8B_YMM %1, 0, 1, 2
    RET
%endmacro

%macro MC10_30_4_10_AVX2 2 ; op, mc10 vs mc30
cglobal %1_h264_qpel4_%2_10, 3,4,6 ; ONLY 6 YMM regs -> 0 Win64 callee-saves!
    lea           r3, [r2*3]
    LOAD_4x8B_YMM r1-4, 0, 5
    LOAD_4x8B_YMM r1+6, 1, 5
    vpaddw        m0, m0, m1
    LOAD_4x8B_YMM r1-2, 1, 5
    LOAD_4x8B_YMM r1+4, 2, 5
    vpaddw        m1, m1, m2
    LOAD_4x8B_YMM r1,   2, 5              ; s[0] (free for mc10!)
    LOAD_4x8B_YMM r1+2, 3, 5              ; s[+1] (free for mc30!)
    vpaddw        m4, m2, m3
    FILT_H        m0, m1, m4, [pw_16_y]
    vpsraw        m0, m0, 1
    vpxor         m5, m5, m5
    CLIPW         m0, m5, [pw_pixel_max]
%ifidn %2, mc10
    vpavgw        m0, m0, m2
%else
    vpavgw        m0, m0, m3
%endif
    STORE_4x8B_YMM %1, 0, 1, 2
    RET
%endmacro

; Compute all 4 rows of 4-pixel 10-bit V halfpel -> m0 (ONLY m0..m5 = 6 YMM regs!)
; Preserves m2 = [src+0..+3] (mc01) and m3 = [src+1..+4] (mc03)!
%macro V4_10_4ROWS_AVX2 0
    sub           r1, r2
    sub           r1, r2
    vmovq        xm0, [r1]                ; r0
    vmovq        xm1, [r1+r2]             ; r1
    vmovq        xm2, [r1+2*r2]           ; r2 (src+0)
    vmovq        xm3, [r1+r3]             ; r3 (src+1)
    lea           r1, [r1+4*r2]           ; r1 = src+2*s (r4)
    vmovq        xm4, [r1]                ; r4
    vmovq        xm5, [r1+r2]             ; r5

    vpunpcklqdq  xm0, xm0, xm1            ; [r0, r1]
    vpunpcklqdq  xm1, xm1, xm2            ; [r1, r2]
    vpunpcklqdq  xm2, xm2, xm3            ; [r2, r3]
    vpunpcklqdq  xm3, xm3, xm4            ; [r3, r4]
    vpunpcklqdq  xm4, xm4, xm5            ; [r4, r5]
    vinserti128   m0, m0, xm2, 1          ; Y0 = [r0,r1 | r2,r3]
    vinserti128   m1, m1, xm3, 1          ; Y1 = [r1,r2 | r3,r4]
    vinserti128   m2, m2, xm4, 1          ; Y2 = [r2,r3 | r4,r5]

    vmovhps      xm5, xm5, [r1+2*r2]      ; [r5, r6]
    vinserti128   m3, m3, xm5, 1          ; Y3 = [r3,r4 | r5,r6]
    vmovq        xm5, [r1+2*r2]           ; r6
    vmovhps      xm5, xm5, [r1+r3]        ; [r6, r7]
    vinserti128   m4, m4, xm5, 1          ; Y4 = [r4,r5 | r6,r7]

    vpaddw        m1, m1, m4              ; b = Y1 + Y4 (m4 now free!)
    vmovq        xm4, [r1+r2]             ; r5
    vmovhps      xm4, xm4, [r1+2*r2]      ; [r5, r6]
    vmovq        xm5, [r1+r3]             ; r7
    vmovhps      xm5, xm5, [r1+4*r2]      ; [r7, r8]
    vinserti128   m4, m4, xm5, 1          ; Y5 = [r5,r6 | r7,r8]
    vpaddw        m0, m0, m4              ; a = Y0 + Y5
    vpaddw        m4, m2, m3              ; c = Y2 + Y3
    FILT_H        m0, m1, m4, [pw_16_y]
    vpsraw        m0, m0, 1
    vpxor         m5, m5, m5
    CLIPW         m0, m5, [pw_pixel_max]
%endmacro

%macro MC02_4_10_AVX2 1
cglobal %1_h264_qpel4_mc02_10, 3,4,6
    lea           r3, [r2*3]
    V4_10_4ROWS_AVX2
    STORE_4x8B_YMM %1, 0, 1, 2
    RET
%endmacro

%macro MC01_03_4_10_AVX2 2
cglobal %1_h264_qpel4_%2_10, 3,4,6
    lea           r3, [r2*3]
    V4_10_4ROWS_AVX2
%ifidn %2, mc01
    vpavgw        m0, m0, m2
%else
    vpavgw        m0, m0, m3
%endif
    STORE_4x8B_YMM %1, 0, 1, 2
    RET
%endmacro

%macro MC11_31_13_33_4_10_AVX2 1
cglobal %1_h264_qpel4_mc31_10, 3,5,6
    mov           r4, r1
    add           r1, 2
    jmp %1_h264_qpel4_mc11_10_avx2_body

cglobal %1_h264_qpel4_mc13_10, 3,5,6
    lea           r4, [r1+r2]
    jmp %1_h264_qpel4_mc11_10_avx2_body

cglobal %1_h264_qpel4_mc33_10, 3,5,6
    lea           r4, [r1+r2]
    add           r1, 2
    jmp %1_h264_qpel4_mc11_10_avx2_body

cglobal %1_h264_qpel4_mc11_10, 3,5,6 ; ONLY 6 YMM regs -> 0 Win64 callee-saves!
    mov           r4, r1
%1_h264_qpel4_mc11_10_avx2_body:
    lea           r3, [r2*3]
    V4_10_4ROWS_AVX2                      ; m0 = V (uses m0..m5)
    H4_10_4ROWS_AVX2 r4, 1, 2, 3, 4, 5    ; m1 = H (uses m1..m5, preserves m0!)
    vpavgw        m0, m0, m1
    STORE_4x8B_YMM %1, 0, 1, 2
    RET
%endmacro

; Exact 18-byte row load ([ptr .. ptr+17] = cols -2..+6 of 10-bit row) -> m%1 = [cols -2..+5 | col +6, 0..0]
%macro LOAD_ROW18_10_YMM 3 ; dst_idx, tmp_idx, addr (clobbers r3d)
    vmovdqu     xm%1, [%3]
    movzx        r3d, word [%3+16]
    vmovd       xm%2, r3d
    vinserti128  m%1, m%1, xm%2, 1
%endmacro

%macro PRELOAD_HV4_10_AVX2 0 ; r1=src, r2=stride -> r1=src+3*s-4, m0..m4=rows -2..+2
    lea           r1, [r1-4]
    sub           r1, r2
    sub           r1, r2
    LOAD_ROW18_10_YMM 0, 6, r1
    LOAD_ROW18_10_YMM 1, 6, r1+r2
    lea           r1, [r1+2*r2]
    LOAD_ROW18_10_YMM 2, 6, r1
    LOAD_ROW18_10_YMM 3, 6, r1+r2
    lea           r1, [r1+2*r2]
    LOAD_ROW18_10_YMM 4, 6, r1
    add           r1, r2
%endmacro

%macro HV4_10_2ROWS_STEP_AVX2 0
    LOAD_ROW18_10_YMM 5, 6, r1            ; r5
    vpaddw        m0, m0, m5
    vpaddw        m6, m1, m4
    vpaddw        m7, m2, m3
    FILT_H2       m0, m6, m7
    vpsubw        m6, m0, [pad20]

    LOAD_ROW18_10_YMM 0, 7, r1+r2         ; r6
    vpaddw        m1, m1, m0
    vpaddw        m7, m2, m5
    vpaddw        m8, m3, m4
    FILT_H2       m1, m7, m8
    vpsubw        m7, m1, [pad20]

    vmovdqa       m8, m0
    vmovdqa       m0, m2
    vmovdqa       m1, m3
    vmovdqa       m2, m4
    vmovdqa       m3, m5
    vmovdqa       m4, m8
    lea           r1, [r1+2*r2]

    vperm2i128    m5, m6, m7, 0x20
    vperm2i128    m7, m6, m7, 0x31

    vpmaddwd      m8, m5, [tap1]
    vpalignr      m9, m7, m5, 2
    vpmaddwd      m9, m9, [tap1]
    vpalignr     m10, m7, m5, 4
    vpmaddwd     m12, m10, [tap2]
    vpaddd        m8, m8, m12
    vpalignr     m11, m7, m5, 6
    vpmaddwd     m12, m11, [tap2]
    vpaddd        m9, m9, m12
    vpalignr     m12, m7, m5, 8
    vpmaddwd     m12, m12, [tap3]
    vpaddd        m8, m8, m12
    vpalignr     m12, m7, m5, 10
    vpmaddwd     m12, m12, [tap3]
    vpaddd        m9, m9, m12
    vpaddd        m8, m8, [depad]
    vpaddd        m9, m9, [depad]
    vpsrad        m8, m8, 10
    vpsrad        m9, m9, 10
    vpslld        m9, m9, 16
    vpand         m8, m8, [pd_65535]
    vpor          m8, m8, m9
    vpxor        m12, m12, m12
    CLIPW         m8, m12, [pw_pixel_max]
%endmacro

%macro STORE_2ROWS4_10_AVX2 4 ; op, in_idx, t1_idx, t2_idx
    vextracti128 xm%3, m%2, 1
%ifidn %1, avg
    vmovq       xm%4, [r0]
    vpavgw      xm%2, xm%2, xm%4
    vmovq       xm%4, [r0+r2]
    vpavgw      xm%3, xm%3, xm%4
%endif
    vmovq       [r0], xm%2
    vmovq    [r0+r2], xm%3
%endmacro

; Safe 8B-per-row 2-row 10-bit H filter for mc21/23_4_10 (exact 18B footprint!)
%macro H4_10_2ROWS_INLINE_AVX2 5 ; src_reg, dst_idx, t1_idx, t2_idx, t3_idx
    vmovq       xm%2, [%1-4]
    vmovq       xm%3, [%1+r2-4]
    vinserti128  m%2, m%2, xm%3, 1
    vmovq       xm%3, [%1+6]
    vmovq       xm%4, [%1+r2+6]
    vinserti128  m%3, m%3, xm%4, 1
    vpaddw       m%2, m%2, m%3

    vmovq       xm%3, [%1-2]
    vmovq       xm%4, [%1+r2-2]
    vinserti128  m%3, m%3, xm%4, 1
    vmovq       xm%4, [%1+4]
    vmovq       xm%5, [%1+r2+4]
    vinserti128  m%4, m%4, xm%5, 1
    vpaddw       m%3, m%3, m%4

    vmovq       xm%4, [%1]
    vmovq       xm%5, [%1+r2]
    vinserti128  m%4, m%4, xm%5, 1
    vmovq       xm%5, [%1+2]
    vmovq       xm6,  [%1+r2+2]
    vinserti128  m%5, m%5, xm6, 1
    vpaddw       m%4, m%4, m%5

    FILT_H       m%2, m%3, m%4, [pw_16_y]
    vpsraw       m%2, m%2, 1
    vpxor        m%5, m%5, m%5
    CLIPW        m%2, m%5, [pw_pixel_max]
%endmacro

%macro MC22_4_10_AVX2 1
cglobal %1_h264_qpel4_mc22_10, 3,5,13
    PRELOAD_HV4_10_AVX2
    mov          r4d, 2
ALIGN 16
.loop:
    HV4_10_2ROWS_STEP_AVX2
    STORE_2ROWS4_10_AVX2 %1, 8, 6, 7
    lea           r0, [r0+2*r2]
    dec          r4d
    jg         .loop
    RET
%endmacro

%macro MC12_32_4_10_AVX2 2
cglobal %1_h264_qpel4_%2_10, 3,5,13
    PRELOAD_HV4_10_AVX2
    mov          r4d, 2
ALIGN 16
.loop:
    HV4_10_2ROWS_STEP_AVX2
%ifidn %2, mc12
    vpaddw       m10, m10, [depad2]
    vpsrlw       m10, m10, 5
    vpsubw       m10, m10, [unpad]
    CLIPW        m10, m12, [pw_pixel_max]
    vpavgw        m8, m8, m10
%else
    vpaddw       m11, m11, [depad2]
    vpsrlw       m11, m11, 5
    vpsubw       m11, m11, [unpad]
    CLIPW        m11, m12, [pw_pixel_max]
    vpavgw        m8, m8, m11
%endif
    STORE_2ROWS4_10_AVX2 %1, 8, 6, 7
    lea           r0, [r0+2*r2]
    dec          r4d
    jg         .loop
    RET
%endmacro

%macro MC21_23_4_10_AVX2 1
cglobal %1_h264_qpel4_mc23_10, 3,6,13
    lea           r4, [r1+r2]
    jmp %1_h264_qpel4_mc21_10_avx2_body

cglobal %1_h264_qpel4_mc21_10, 3,6,13
    mov           r4, r1
%1_h264_qpel4_mc21_10_avx2_body:
    PRELOAD_HV4_10_AVX2
    mov          r5d, 2
ALIGN 16
.loop:
    HV4_10_2ROWS_STEP_AVX2
    H4_10_2ROWS_INLINE_AVX2 r4, 9, 10, 11, 12
    vpavgw        m8, m8, m9
    STORE_2ROWS4_10_AVX2 %1, 8, 6, 7
    lea           r0, [r0+2*r2]
    lea           r4, [r4+2*r2]
    dec          r5d
    jg         .loop
    RET
%endmacro

%macro ALL_10BIT_AVX2 1
MC00_16_AVX2           %1
MC20_16_AVX2           %1
MC10_30_16_AVX2        %1
MC02_16_AVX2           %1
MC01_03_16_AVX2        %1
MC11_31_13_33_16_AVX2  %1
MC22_16_AVX2           %1
MC12_32_21_23_16_AVX2  %1

MC20_8_10_AVX2         %1
MC10_30_8_10_AVX2      %1, mc10
MC10_30_8_10_AVX2      %1, mc30
MC02_8_10_AVX2         %1
MC01_03_8_10_AVX2      %1, mc01
MC01_03_8_10_AVX2      %1, mc03
MC11_31_13_33_8_10_AVX2 %1
MC22_8_10_AVX2         %1
MC12_32_8_10_AVX2      %1, mc12
MC12_32_8_10_AVX2      %1, mc32
MC21_23_8_10_AVX2      %1, mc21
MC21_23_8_10_AVX2      %1, mc23

MC20_4_10_AVX2         %1
MC10_30_4_10_AVX2      %1, mc10
MC10_30_4_10_AVX2      %1, mc30
MC02_4_10_AVX2         %1
MC01_03_4_10_AVX2      %1, mc01
MC01_03_4_10_AVX2      %1, mc03
MC11_31_13_33_4_10_AVX2 %1
MC22_4_10_AVX2         %1
MC12_32_4_10_AVX2      %1, mc12
MC12_32_4_10_AVX2      %1, mc32
MC21_23_4_10_AVX2      %1
%endmacro

INIT_YMM avx2
%define OP_YMM movu
ALL_10BIT_AVX2 put

%define OP_YMM AVG_MOV_U
ALL_10BIT_AVX2 avg

%endif ; ARCH_X86_64 && HAVE_AVX2_EXTERNAL
