;******************************************************************************
;* VP9 loop filter SIMD optimizations
;*
;* Copyright (C) 2013-2014 Clément Bœsch <u pkh me>
;* Copyright (C) 2014 Ronald S. Bultje <rsbultje@gmail.com>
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

cextern pb_3
cextern pb_80

pb_4:   times 16 db 0x04
pb_10:  times 16 db 0x10
pb_40:  times 16 db 0x40
pb_82:  times 16 db 0x82
pb_f8:  times 16 db 0xf8
pb_fe:  times 16 db 0xfe
pb_ff:  times 16 db 0xff

cextern pw_4
cextern pw_8
pw_8_y: times 16 dw 8

; with mix functions, two 8-bit thresholds are stored in a 16-bit storage,
; the following mask is used to splat both in the same register
mask_mix: times 8 db 0
          times 8 db 1

mask_mix48: times 8 db 0x00
            times 8 db 0xff

SECTION .text

%macro SCRATCH 3
%ifdef m8
    SWAP                %1, %2
%else
    mova              [%3], m%1
%endif
%endmacro

%macro UNSCRATCH 3
%ifdef m8
    SWAP                %1, %2
%else
    mova               m%1, [%3]
%endif
%endmacro

; %1 = abs(%2-%3)
%macro ABSSUB 4 ; dst, src1 (RO), src2 (RO), tmp
%ifdef m8
    psubusb             %1, %3, %2
    psubusb             %4, %2, %3
%else
    mova                %1, %3
    mova                %4, %2
    psubusb             %1, %2
    psubusb             %4, %3
%endif
    por                 %1, %4
%endmacro

%macro MINMAX 3-5 ; maxdst, mindst, src, scratch reg, [initial value]
%if %0 == 5
    %ifnum sizeof%5 ; register
        %define %%srcmax %5
        %define %%srcmin %5
    %else
        mova            %2, %5
        %define %%srcmax %2
        %define %%srcmin %2
    %endif
%else
    %define %%srcmax %1
    %define %%srcmin %2
%endif

%ifnum sizeof%3  ; src is register
    %define %%src %3
%else            ; src is memory
    %ifnidn %4, ""
        %define %%src %4
        mova            %4, %3
    %else
        %define %%src %3
    %endif
%endif

    pmaxub              %1, %%srcmax, %%src
    pminub              %2, %%srcmin, %%src
%endmacro

%macro ABSDIFF_MAX 5-6 ; max [dst], min, common subtrahend, combine op, scratch reg, [dst]
%ifidn %5, ""
    ; no spare reg; must have separate dst reg
    %define %%sub
    psubusb             %1, %3
    %4                  %6, %1
    mova                %1, %3
    psubusb             %1, %2
    %4                  %6, %1
%else
%ifnum sizeof%3
    psubusb             %1, %3
    %define %%sub %3
%else
    mova                %5, %3
    psubusb             %1, %5
    %define %%sub %5
%endif
%if avx_enabled
    %define %%min       %2
    psubusb             %2, %%sub, %2
%else
    %define %%min       %5
    %ifnidn %%sub, %5
        mova            %5, %%sub
    %endif
    psubusb             %5, %2
%endif
%if %0 == 6
    %4                  %6, %1
    %4                  %6, %%min
%else
    %4                  %1, %%min
%endif
%endif
%endmacro

; %1 = %1>%2
%macro CMP_GT 2-3 ; src/dst, cmp, pb_80
%if %0 == 3
    pxor                %1, %3
%endif
    pcmpgtb             %1, %2
%endmacro

%macro MASK_APPLY 4 ; %1=new_data/dst %2=old_data %3=mask %4=tmp
    pand                %1, %3              ; new &= mask
    pandn               %4, %3, %2          ; tmp = ~mask & old
    por                 %1, %4              ; new&mask | old&~mask
%endmacro

%macro UNPACK 4
%ifdef m8
    punpck%1bw          %2, %3, %4
%else
    mova                %2, %3
    punpck%1bw          %2, %4
%endif
%endmacro

%macro FILTER_SUBx2_ADDx2 11 ; %1=dst %2=h/l %3=cache %4=stack_off %5=sub1 %6=sub2 %7=add1
                             ; %8=add2 %9=rshift, [unpack], [unpack_is_mem_on_x86_32]
    psubw               %3, [rsp+%4+%5*mmsize*2]
    psubw               %3, [rsp+%4+%6*mmsize*2]
    paddw               %3, [rsp+%4+%7*mmsize*2]
%ifnidn %10, ""
%if %11 == 0
    punpck%2bw          %1, %10, m0
%else
    UNPACK          %2, %1, %10, m0
%endif
    mova [rsp+%4+%8*mmsize*2], %1
    paddw               %3, %1
%else
    paddw               %3, [rsp+%4+%8*mmsize*2]
%endif
    psraw               %1, %3, %9
%endmacro

; FIXME interleave l/h better (for instruction pairing)
%macro FILTER_INIT 9 ; tmp1, tmp2, cacheL, cacheH, dstp, stack_off, filterid, mask, source
    FILTER%7_INIT       %1, l, %3, %6 +      0
    FILTER%7_INIT       %2, h, %4, %6 + mmsize
    packuswb            %1, %2
    MASK_APPLY          %1, %9, %8, %2
    mova                %5, %1
%endmacro


%macro FILTER_UPDATE 12-16 "", "", "", 0 ; tmp1, tmp2, cacheL, cacheH, dstp, stack_off, -, -, +, +, rshift,
                                         ; mask, [source], [unpack + src], [unpack_is_mem_on_x86_32]
; FIXME interleave this properly with the subx2/addx2
%ifnidn %15, ""
%if %16 == 0 || ARCH_X86_64
    mova               %14, %15
%endif
%endif
    FILTER_SUBx2_ADDx2  %1, l, %3, %6 +      0, %7, %8, %9, %10, %11, %14, %16
    FILTER_SUBx2_ADDx2  %2, h, %4, %6 + mmsize, %7, %8, %9, %10, %11, %14, %16
    packuswb            %1, %2
%ifnidn %13, ""
    MASK_APPLY          %1, %13, %12, %2
%else
    MASK_APPLY          %1, %5, %12, %2
%endif
    mova                %5, %1
%endmacro

%macro SRSHIFT3B_2X 3 ; reg1, reg2, tmp
    mova                %3, [pb_f8]
    pand                %1, %3
    pand                %2, %3
    mova                %3, [pb_10]
    psrlq               %1, 3
    psrlq               %2, 3
    pxor                %1, %3
    pxor                %2, %3
    psubb               %1, %3
    psubb               %2, %3
%endmacro

%macro ADD_SUB_CLIP 8; dst0, dst1, u8_0, u8_1, i8_0, i8_1, pb_80, tmp
    pxor                m%8, %7, %3
    paddsb              m%1, m%5, m%8
    pxor                m%8, %7, %4
%if avx_enabled
    psubsb              m%2, m%8, m%6
%else
    psubsb              m%8, m%6
    SWAP                %2, %8
%endif
    pxor                m%1, %7
    pxor                m%2, %7
%endmacro

%macro FILTER6_INIT 4 ; %1=dst %2=h/l %3=cache, %4=stack_off
    UNPACK          %2, %1, rp3, m0                     ; p3: B->W
    mova [rsp+%4+0*mmsize*2], %1
    paddw               %3, %1, %1                      ; p3*2
    paddw               %3, %1                          ; p3*3
    punpck%2bw          %1, m1,  m0                     ; p2: B->W
    mova [rsp+%4+1*mmsize*2], %1
    paddw               %3, %1                          ; p3*3 + p2
    paddw               %3, %1                          ; p3*3 + p2*2
    UNPACK          %2, %1, rp1, m0                     ; p1: B->W
    mova [rsp+%4+2*mmsize*2], %1
    paddw               %3, %1                          ; p3*3 + p2*2 + p1
    UNPACK          %2, %1, rp0, m0                     ; p0: B->W
    mova [rsp+%4+3*mmsize*2], %1
    paddw               %3, %1                          ; p3*3 + p2*2 + p1 + p0
    UNPACK          %2, %1, rq0, m0                     ; q0: B->W
    mova [rsp+%4+4*mmsize*2], %1
    paddw               %3, %1                          ; p3*3 + p2*2 + p1 + p0 + q0
    paddw               %3, [pw_4]                      ; p3*3 + p2*2 + p1 + p0 + q0 + 4
    psraw               %1, %3, 3                       ; (p3*3 + p2*2 + p1 + p0 + q0 + 4) >> 3
%endmacro

%macro FILTER14_INIT 4 ; %1=dst %2=h/l %3=cache, %4=stack_off
    punpck%2bw          %1, m2, m0                      ; p7: B->W
    mova [rsp+%4+ 8*mmsize*2], %1
    psllw               %3, %1, 3                       ; p7*8
    psubw               %3, %1                          ; p7*7
    punpck%2bw          %1, m3, m0                      ; p6: B->W
    mova [rsp+%4+ 9*mmsize*2], %1
    paddw               %3, %1                          ; p7*7 + p6
    paddw               %3, %1                          ; p7*7 + p6*2
    UNPACK          %2, %1, rp5, m0                     ; p5: B->W
    mova [rsp+%4+10*mmsize*2], %1
    paddw               %3, %1                          ; p7*7 + p6*2 + p5
    UNPACK          %2, %1, rp4, m0                     ; p4: B->W
    mova [rsp+%4+11*mmsize*2], %1
    paddw               %3, %1                          ; p7*7 + p6*2 + p5 + p4
    paddw               %3, [rsp+%4+ 0*mmsize*2]        ; p7*7 + p6*2 + p5 + p4 + p3
    paddw               %3, [rsp+%4+ 1*mmsize*2]        ; p7*7 + p6*2 + p5 + .. + p2
    paddw               %3, [rsp+%4+ 2*mmsize*2]        ; p7*7 + p6*2 + p5 + .. + p1
    paddw               %3, [rsp+%4+ 3*mmsize*2]        ; p7*7 + p6*2 + p5 + .. + p0
    paddw               %3, [rsp+%4+ 4*mmsize*2]        ; p7*7 + p6*2 + p5 + .. + p0 + q0
    paddw               %3, [pw_8]                      ; p7*7 + p6*2 + p5 + .. + p0 + q0 + 8
    psraw               %1, %3, 4                       ; (p7*7 + p6*2 + p5 + .. + p0 + q0 + 8) >> 4
%endmacro

%macro TRANSPOSE16x16B 17
    mova %17, m%16
    SBUTTERFLY bw,  %1,  %2,  %16
    SBUTTERFLY bw,  %3,  %4,  %16
    SBUTTERFLY bw,  %5,  %6,  %16
    SBUTTERFLY bw,  %7,  %8,  %16
    SBUTTERFLY bw,  %9,  %10, %16
    SBUTTERFLY bw,  %11, %12, %16
    SBUTTERFLY bw,  %13, %14, %16
    mova m%16,  %17
    mova  %17, m%14
    SBUTTERFLY bw,  %15, %16, %14
    SBUTTERFLY wd,  %1,  %3,  %14
    SBUTTERFLY wd,  %2,  %4,  %14
    SBUTTERFLY wd,  %5,  %7,  %14
    SBUTTERFLY wd,  %6,  %8,  %14
    SBUTTERFLY wd,  %9,  %11, %14
    SBUTTERFLY wd,  %10, %12, %14
    SBUTTERFLY wd,  %13, %15, %14
    mova m%14,  %17
    mova  %17, m%12
    SBUTTERFLY wd,  %14, %16, %12
    SBUTTERFLY dq,  %1,  %5,  %12
    SBUTTERFLY dq,  %2,  %6,  %12
    SBUTTERFLY dq,  %3,  %7,  %12
    SBUTTERFLY dq,  %4,  %8,  %12
    SBUTTERFLY dq,  %9,  %13, %12
    SBUTTERFLY dq,  %10, %14, %12
    SBUTTERFLY dq,  %11, %15, %12
    mova m%12, %17
    mova  %17, m%8
    SBUTTERFLY dq,  %12, %16, %8
    SBUTTERFLY qdq, %1,  %9,  %8
    SBUTTERFLY qdq, %2,  %10, %8
    SBUTTERFLY qdq, %3,  %11, %8
    SBUTTERFLY qdq, %4,  %12, %8
    SBUTTERFLY qdq, %5,  %13, %8
    SBUTTERFLY qdq, %6,  %14, %8
    SBUTTERFLY qdq, %7,  %15, %8
    mova m%8, %17
    mova %17, m%1
    SBUTTERFLY qdq, %8,  %16, %1
    mova m%1, %17
    SWAP %2,  %9
    SWAP %3,  %5
    SWAP %4,  %13
    SWAP %6,  %11
    SWAP %8,  %15
    SWAP %12, %14
%endmacro

%macro TRANSPOSE8x8B 13
    SBUTTERFLY bw,  %1, %2, %7
    movdq%10 m%7, %9
    movdqa %11, m%2
    SBUTTERFLY bw,  %3, %4, %2
    SBUTTERFLY bw,  %5, %6, %2
    SBUTTERFLY bw,  %7, %8, %2
    SBUTTERFLY wd,  %1, %3, %2
    movdqa m%2, %11
    movdqa %11, m%3
    SBUTTERFLY wd,  %2, %4, %3
    SBUTTERFLY wd,  %5, %7, %3
    SBUTTERFLY wd,  %6, %8, %3
    SBUTTERFLY dq, %1, %5, %3
    SBUTTERFLY dq, %2, %6, %3
    movdqa m%3, %11
    movh   %12, m%2
    movhps %13, m%2
    SBUTTERFLY dq, %3, %7, %2
    SBUTTERFLY dq, %4, %8, %2
    SWAP %2, %5
    SWAP %4, %7
%endmacro

%macro DEFINE_REAL_P7_TO_Q7 0-1 0
%define P7 dstq  + 4*mstrideq  + %1
%define P6 dstq  +   mstride3q + %1
%define P5 dstq  + 2*mstrideq  + %1
%define P4 dstq  +   mstrideq  + %1
%define P3 dstq                + %1
%define P2 dstq  +    strideq  + %1
%define P1 dstq  + 2* strideq  + %1
%define P0 dstq  +    stride3q + %1
%define Q0 dstq  + 4* strideq  + %1
%define Q1 dst2q +   mstride3q + %1
%define Q2 dst2q + 2*mstrideq  + %1
%define Q3 dst2q +   mstrideq  + %1
%define Q4 dst2q               + %1
%define Q5 dst2q +    strideq  + %1
%define Q6 dst2q + 2* strideq  + %1
%define Q7 dst2q +    stride3q + %1
%endmacro

%macro DEFINE_TRANSPOSED_P7_TO_Q7 0-1 0
%define P3 rsp +  0*mmsize + %1
%define P2 rsp +  1*mmsize + %1
%define P1 rsp +  2*mmsize + %1
%define P0 rsp +  3*mmsize + %1
%define Q0 rsp +  4*mmsize + %1
%define Q1 rsp +  5*mmsize + %1
%define Q2 rsp +  6*mmsize + %1
%define Q3 rsp +  7*mmsize + %1
%if mmsize == 16
%define P7 rsp +  8*mmsize + %1
%define P6 rsp +  9*mmsize + %1
%define P5 rsp + 10*mmsize + %1
%define P4 rsp + 11*mmsize + %1
%define Q4 rsp + 12*mmsize + %1
%define Q5 rsp + 13*mmsize + %1
%define Q6 rsp + 14*mmsize + %1
%define Q7 rsp + 15*mmsize + %1
%endif
%endmacro

; ..............AB -> AAAAAAAABBBBBBBB
%macro SPLATB_MIX 1-2 [mask_mix]
%if cpuflag(ssse3)
    pshufb     %1, %2
%else
    punpcklbw  %1, %1
    punpcklwd  %1, %1
    punpckldq  %1, %1
%endif
%endmacro

%macro LOOPFILTER 5 ; %1=v/h %2=size1 %3+%4=stack, %5=mmx/32bit stack only
%assign %%ext 0
%if ARCH_X86_32 || mmsize == 8
%assign %%ext %5
%endif

%if UNIX64
cglobal vp9_loop_filter_%1_%2_ %+ mmsize, 5, 9, 16, %3 + %4 + %%ext, dst, stride, E, I, H, mstride, dst2, stride3, mstride3
%else
%if WIN64
cglobal vp9_loop_filter_%1_%2_ %+ mmsize, 4, 8, 16, %3 + %4 + %%ext, dst, stride, E, I, mstride, dst2, stride3, mstride3
%else
cglobal vp9_loop_filter_%1_%2_ %+ mmsize, 2, 6, 16, %3 + %4 + %%ext, dst, stride, mstride, dst2, stride3, mstride3
%define Ed dword r2m
%define Id dword r3m
%endif
%define Hd dword r4m
%endif

    mov               mstrideq, strideq
    neg               mstrideq

    lea               stride3q, [strideq*3]
    lea              mstride3q, [mstrideq*3]

%ifidn %1, h
%if %2 != 16
%if mmsize == 16
%define movx movh
%else
%define movx mova
%endif
    lea                   dstq, [dstq + 4*strideq - 4]
%else
%define movx movu
    lea                   dstq, [dstq + 4*strideq - 8] ; go from top center (h pos) to center left (v pos)
%endif
%else
    lea                   dstq, [dstq + 4*mstrideq]
%endif
    ; FIXME we shouldn't need two dts registers if mmsize == 8
    lea                  dst2q, [dstq + 8*strideq]

    DEFINE_REAL_P7_TO_Q7

%ifidn %1, h
    movx                    m0, [P7]
    movx                    m1, [P6]
    movx                    m2, [P5]
    movx                    m3, [P4]
    movx                    m4, [P3]
    movx                    m5, [P2]
%if (ARCH_X86_64 && mmsize == 16) || %2 > 16
    movx                    m6, [P1]
%endif
    movx                    m7, [P0]
%ifdef m8
    movx                    m8, [Q0]
    movx                    m9, [Q1]
    movx                   m10, [Q2]
    movx                   m11, [Q3]
    movx                   m12, [Q4]
    movx                   m13, [Q5]
    movx                   m14, [Q6]
    movx                   m15, [Q7]
    DEFINE_TRANSPOSED_P7_TO_Q7
%if %2 == 16
    TRANSPOSE16x16B 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, [rsp]
    mova           [P7],  m0
    mova           [P6],  m1
    mova           [P5],  m2
    mova           [P4],  m3
%else ; %2 == 44/48/84/88
    ; 8x16 transpose
    punpcklbw        m0,  m1
    punpcklbw        m2,  m3
    punpcklbw        m4,  m5
    punpcklbw        m6,  m7
    punpcklbw        m8,  m9
    punpcklbw       m10, m11
    punpcklbw       m12, m13
    punpcklbw       m14, m15
    TRANSPOSE8x8W     0, 2, 4, 6, 8, 10, 12, 14, 15
    SWAP              0,  4
    SWAP              2,  5
    SWAP              0,  6
    SWAP              0,  7
    SWAP             10,  9
    SWAP             12, 10
    SWAP             14, 11
%endif ; %2
    mova           [P3],  m4
    mova           [P2],  m5
    mova           [Q2], m10
    mova           [Q3], m11
%if %2 == 16
    mova           [Q4], m12
    mova           [Q5], m13
    mova           [Q6], m14
    mova           [Q7], m15
%endif ; %2
%else ; x86-32
%if %2 == 16
    TRANSPOSE8x8B    0, 1, 2, 3, 4, 5, 6, 7, [P1], u, [rsp+%3+%4], [rsp+64], [rsp+80]
    DEFINE_TRANSPOSED_P7_TO_Q7
    movh          [P7], m0
    movh          [P5], m1
    movh          [P3], m2
    movh          [P1], m3
    movh          [Q2], m5
    movh          [Q4], m6
    movh          [Q6], m7
    movhps        [P6], m0
    movhps        [P4], m1
    movhps        [P2], m2
    movhps        [P0], m3
    movhps        [Q3], m5
    movhps        [Q5], m6
    movhps        [Q7], m7
    DEFINE_REAL_P7_TO_Q7
    movx                    m0, [Q0]
    movx                    m1, [Q1]
    movx                    m2, [Q2]
    movx                    m3, [Q3]
    movx                    m4, [Q4]
    movx                    m5, [Q5]
    movx                    m7, [Q7]
    TRANSPOSE8x8B 0, 1, 2, 3, 4, 5, 6, 7, [Q6], u, [rsp+%3+%4], [rsp+72], [rsp+88]
    DEFINE_TRANSPOSED_P7_TO_Q7 8
    movh          [P7], m0
    movh          [P5], m1
    movh          [P3], m2
    movh          [P1], m3
    movh          [Q2], m5
    movh          [Q4], m6
    movh          [Q6], m7
    movhps        [P6], m0
    movhps        [P4], m1
    movhps        [P2], m2
    movhps        [P0], m3
    movhps        [Q3], m5
    movhps        [Q5], m6
    movhps        [Q7], m7
    DEFINE_TRANSPOSED_P7_TO_Q7
%elif %2 > 16 ; %2 == 44/48/84/88
    punpcklbw        m0, m1
    punpcklbw        m2, m3
    punpcklbw        m4, m5
    punpcklbw        m6, m7
    movx             m1, [Q0]
    movx             m3, [Q1]
    movx             m5, [Q2]
    movx             m7, [Q3]
    punpcklbw        m1, m3
    punpcklbw        m5, m7
    movx             m3, [Q4]
    movx             m7, [Q5]
    punpcklbw        m3, m7
    mova          [rsp], m3
    movx             m3, [Q6]
    movx             m7, [Q7]
    punpcklbw        m3, m7
    DEFINE_TRANSPOSED_P7_TO_Q7
    TRANSPOSE8x8W     0, 2, 4, 6, 1, 5, 7, 3, [rsp], [Q0], 1
    mova           [P3],  m0
    mova           [P2],  m2
    mova           [P1],  m4
    mova           [P0],  m6
    mova           [Q1],  m5
    mova           [Q2],  m7
    mova           [Q3],  m3
%else ; %2 == 4 || %2 == 8
    SBUTTERFLY       bw, 0, 1, 6
    SBUTTERFLY       bw, 2, 3, 6
    SBUTTERFLY       bw, 4, 5, 6
    mova [rsp+4*mmsize], m5
    mova             m6, [P1]
    SBUTTERFLY       bw, 6, 7, 5
    DEFINE_TRANSPOSED_P7_TO_Q7
    TRANSPOSE4x4W     0, 2, 4, 6, 5
    mova           [P3], m0
    mova           [P2], m2
    mova           [P1], m4
    mova           [P0], m6
    mova             m5, [rsp+4*mmsize]
    TRANSPOSE4x4W     1, 3, 5, 7, 0
    mova           [Q0], m1
    mova           [Q1], m3
    mova           [Q2], m5
    mova           [Q3], m7
%endif ; %2
%endif ; x86-32/64
%endif ; %1 == h

    ; calc fm mask
%if %2 == 16 || mmsize == 8
%if cpuflag(ssse3)
    pxor                m0, m0
%endif
    SPLATB_REG          m2, I, m0                       ; I I I I ...
    SPLATB_REG          m3, E, m0                       ; E E E E ...
%else
%if cpuflag(ssse3)
    mova                m0, [mask_mix]
%endif
    movd                m2, Id
    movd                m3, Ed
    SPLATB_MIX          m2, m0
    SPLATB_MIX          m3, m0
%endif
    mova                m0, [pb_80]
    pxor                m2, m0
    pxor                m3, m0
%ifdef m8
%ifidn %1, v
    mova                m8, [P3]
    mova                m9, [P2]
    mova               m10, [P1]
    mova               m11, [P0]
    mova               m12, [Q0]
    mova               m13, [Q1]
    mova               m14, [Q2]
    mova               m15, [Q3]
%else
    ; In case of horizontal, P3..Q3 are already present in some registers due
    ; to the previous transpose, so we just swap registers.
    SWAP                 8,  4, 12
    SWAP                 9,  5, 13
    SWAP                10,  6, 14
    SWAP                11,  7, 15
%endif
%define rp3 m8
%define rp2 m9
%define rp1 m10
%define rp0 m11
%define rq0 m12
%define rq1 m13
%define rq2 m14
%define rq3 m15
%else
%define rp3 [P3]
%define rp2 [P2]
%define rp1 [P1]
%define rp0 [P0]
%define rq0 [Q0]
%define rq1 [Q1]
%define rq2 [Q2]
%define rq3 [Q3]
%endif
    MINMAX              m5, m1, rp1, m6, rp3            ; max(p1,p3), min(p1,p3)
    ABSDIFF_MAX         m5, m1, rp2, pmaxub, m6         ; max(abs(p3-p2),abs(p2-p1))
    ABSSUB              m1, rp1, rp0, m7                ; m1 = abs(p1-p0)
    ABSSUB              m4, rq0, rq1, m7                ; m1 = abs(q1-q0)
    pmaxub              m4, m1
    MINMAX              m1, m6, rq3, m7, rq1            ; max(q1,q3), min(q1,q3)
    pmaxub              m5, m4
    ABSDIFF_MAX         m1, m6, rq2, pmaxub, m7, m5
    CMP_GT              m5, m2, m0
    ABSSUB              m1, rp0, rq0, m7                ; abs(p0-q0)
    paddusb             m1, m1                          ; abs(p0-q0) * 2
    ABSSUB              m2, rp1, rq1, m7                ; abs(p1-q1)
    pand                m2, [pb_fe]                     ; drop lsb so shift can work
    psrlq               m2, 1                           ; abs(p1-q1)/2
    paddusb             m1, m2                          ; abs(p0-q0)*2 + abs(p1-q1)/2
    pxor                m1, m0
    pcmpgtb             m1, m3
    por                 m1, m5                          ; fm final value
    SWAP                 1, 3
    pxor                m3, [pb_ff]

    ; (m0: pb_80, m3: fm, m4: max(abs(q1 - q0), abs(p1 - p0))
    ;  m8..15: p3 p2 p1 p0 q0 q1 q2 q3)
    ; calc flat8in (if not 44_16) and hev masks
%if %2 != 44 && %2 != 4
    MINMAX              m2, m1, rp2, m5, rp3            ; max(p2,p3), min(p2,p3)
    mova                m6, [pb_82]                     ; [2 2 2 2 ...] ^ 0x80
%if %2 <= 16
%if cpuflag(ssse3)
    pxor                m5, m5
%endif
    SPLATB_REG          m7, H, m5                       ; H H H H ...
%else
    movd                m7, Hd
    SPLATB_MIX          m7
%endif
    ABSDIFF_MAX         m2, m1, rp0, por, m5            ; max(abs(p2-p0),abs(p3-p0))
    pxor                m7, m0
    por                 m2, m4
    pxor                m4, m0
    pcmpgtb             m4, m7                          ; hev: max(abs(q1 - q0), abs(p1 - p0)) > H

    MINMAX              m7, m1, rq3, m5, rq2            ; max(q2,q3), min(q2,q3)
    ABSDIFF_MAX         m7, m1, rq0, por, m5, m2
    pxor                m2, m0
%if %2 == 16
    ; preserve pb_82 in m6
    pcmpgtb             m5, m6, m2                      ; flat8in
    SWAP 2,5
%else
    pcmpgtb             m6, m2                          ; flat8in
    SWAP 2,6
%endif
%if %2 == 84
    movq                m2, m2
%elif %2 == 48
    pand                m2, [mask_mix48]
%endif
%else
%if %2 == 44
    movd                m7, Hd
    SPLATB_MIX          m7
%else
%if cpuflag(ssse3)
    pxor                m5, m5
%endif
    SPLATB_REG          m7, H, m5                       ; H H H H ...
%endif
    pxor                m4, m0
    pxor                m7, m0
    pcmpgtb             m4, m7                          ; max > H; hev final value
%endif
    SWAP                0, 4

%if %2 == 16
    ; (m0: hev, m2: flat8in, m3: fm, m4: pb_80, m6: pb_82, m9..15: p2 p1 p0 q0 q1 q2 q3)
    ; calc flat8out mask
    MINMAX              m1, m7, [P6], m5, [P7]           ; max(p6, p7), min(p6,p7)
    MINMAX              m1, m7, [P5], m5                 ; max(p5,p6,p7), min(p5,p6,p7)
    MINMAX              m1, m7, [P4], m5                 ; max(p4...p7), min(p4...p7)
    ABSDIFF_MAX         m1, m7, rp0, por, m5
%ifdef m8
    %define M8 m8
%else
    %define M8 ""
%endif
    MINMAX              m5, m7, [Q5], M8, [Q4]           ; max(q4,q5), min(q4,q5)
    MINMAX              m5, m7, [Q6], M8                 ; max(q4,q5,q6), min(q4,q5,q6)
    MINMAX              m5, m7, [Q7], M8                 ; max(q4...q7), min(q4...q7)
    ABSDIFF_MAX         m5, m7, rq0, por, M8, m1
    pxor                m1, m4
    pcmpgtb             m6, m1
    SWAP                1, 6
%endif

    ; if (fm) {
    ;     if (out && in) filter_14()
    ;     else if (in)   filter_6()
    ;     else           filter_2_4()
    ; }
    ;
    ; f14:                                                                            fm &  out &  in
    ; f6:  fm & ~f14 & in        => fm & ~(out & in) & in                          => fm & ~out &  in
    ; f2:  fm & ~f14 & ~f6 & hev => fm & ~(out & in) & ~(~out & in) & hev          => fm &  ~in &  hev
    ; f4:  fm & ~f14 & ~f6 & ~f2 => fm & ~(out & in) & ~(~out & in) & ~(~in & hev) => fm &  ~in & ~hev

    ; (m0: hev, [m1: flat8out], [m2: flat8in], m3: fm, m4: pb_80, m8..15: p5 p4 p1 p0 q0 q1 q6 q7)
    ; filter2_4()
%if %2 == 16
    SCRATCH              1,  8, rsp+%3+%4+16
%endif
    pxor                m5, m4, rp1                     ; p1 - 128
    pxor                m7, m4, rq1                     ; q1 - 128
    pxor                m6, m4, rq0                     ; q0 - 128
    psubsb              m5, m7                          ; clip_i8(p1 - q1)
    pxor                m7, m4, rp0                     ; p0 - 128
    ; mask so we can treat the !hev and hev cases in parallel
    pand                m5, m0                          ; hev ? clip_i8(p1 - q1) : 0
    psubsb              m6, m7                          ; clip_i8(q0 - p0)
    paddsb              m5, m6                          ;   (q0 - p0) + (p1 - q1)
    paddsb              m5, m6                          ; 2*(q0 - p0) + (p1 - q1)
    paddsb              m5, m6                          ; f = 3*(q0 - p0) + (p1 - q1)
    ; zero f unless we are in filter2_4 case to ensure that p0, p1, q0, q1
    ; are only changed if they should be
%if %2 != 44 && %2 != 4
    pandn               m7, m2, m3
    pand                m5, m7
%else
    pand                m5, m3
%endif
    paddsb              m6, m5, [pb_4]                  ; m6: f1 = clip(f + 4, 127)
    paddsb              m5, [pb_3]                      ; m5: f2 = clip(f + 3, 127)
    SRSHIFT3B_2X        m6, m5, m7                      ; f1 and f2 sign byte shift by 3
    pandn               m0, m6                          ; hev ? 0 : f1
    ADD_SUB_CLIP         5, 6, rp0, rq0, 5, 6, m4, 7    ; m5 = p0 + f2, m6 = q0 - f1
    mova              [Q0], m6
    mova              [P0], m5
    pxor                m0, m4                          ; f1 ^ 0x80
    pxor                m7, m7
    pavgb               m0, m7
    psubb               m0, [pb_40]                     ; (f1 + 1) >> 1
%if %2 == 44 || %2 == 4
    SWAP                 1, 5                           ; m1 = p0
    SWAP                 2, 6                           ; m2 = q0
%endif
    ADD_SUB_CLIP         6, 7, rp1, rq1, 0, 0, m4, 5    ; m6 = p1 + f, m7 = q1 - f
    mova              [P1], m6
    mova              [Q1], m7

    ; ([m1: flat8out], m2: flat8in, m3: fm, m10..13: p1 p0 q0 q1)
    ; filter6()
%if %2 != 44 && %2 != 4
    pxor                m0, m0
%if %2 != 16
    pand                m3, m2
%else
    pand                m2, m3                          ;               mask(fm) & mask(in)
%ifdef m8
    pandn               m3, m8, m2                      ; ~mask(out) & (mask(fm) & mask(in))
%else
    mova                m3, [rsp+%3+%4+16]
    pandn               m3, m2
%endif
%endif
%ifdef m8
    mova               m14, [P3]
    mova                m9, [Q3]
%define rp3 m14
%define rq3 m9
%else
%define rp3 [P3]
%define rq3 [Q3]
%endif
    mova                m1, [P2]
    FILTER_INIT         m4, m5, m6, m7, [P2], %4, 6,             m3,  m1             ; [p2]
    mova                m1, [Q2]
    FILTER_UPDATE       m4, m5, m6, m7, [P1], %4, 0, 1, 2, 5, 3, m3,  "", rq1, "", 1 ; [p1] -p3 -p2 +p1 +q1
    FILTER_UPDATE       m4, m5, m6, m7, [P0], %4, 0, 2, 3, 6, 3, m3,  "", m1         ; [p0] -p3 -p1 +p0 +q2
    FILTER_UPDATE       m4, m5, m6, m7, [Q0], %4, 0, 3, 4, 7, 3, m3,  "", rq3, "", 1 ; [q0] -p3 -p0 +q0 +q3
    FILTER_UPDATE       m4, m5, m6, m7, [Q1], %4, 1, 4, 5, 7, 3, m3,  ""             ; [q1] -p2 -q0 +q1 +q3
    FILTER_UPDATE       m4, m5, m6, m7, [Q2], %4, 2, 5, 6, 7, 3, m3,  m1             ; [q2] -p1 -q1 +q2 +q3
%endif

%if %2 == 16
    UNSCRATCH            1,  8, rsp+%3+%4+16
%endif

    ; (m0: 0, [m1: flat8out], m2: fm & flat8in, m8..15: q2 q3 p1 p0 q0 q1 p3 p2)
    ; filter14()
    ;
    ;                            m2  m3  m8  m9 m14 m15 m10 m11 m12 m13
    ;
    ;                                    q2  q3  p3  p2  p1  p0  q0  q1
    ; p6  -7                     p7  p6  p5  p4   .   .   .   .   .
    ; p5  -6  -p7 -p6 +p5 +q1     .   .   .                           .
    ; p4  -5  -p7 -p5 +p4 +q2     .       .   .                      q2
    ; p3  -4  -p7 -p4 +p3 +q3     .           .   .                  q3
    ; p2  -3  -p7 -p3 +p2 +q4     .               .   .              q4
    ; p1  -2  -p7 -p2 +p1 +q5     .                   .   .          q5
    ; p0  -1  -p7 -p1 +p0 +q6     .                       .   .      q6
    ; q0  +0  -p7 -p0 +q0 +q7     .                           .   .  q7
    ; q1  +1  -p6 -q0 +q1 +q7    q1   .                           .   .
    ; q2  +2  -p5 -q1 +q2 +q7     .  q2   .                           .
    ; q3  +3  -p4 -q2 +q3 +q7         .  q3   .                       .
    ; q4  +4  -p3 -q3 +q4 +q7             .  q4   .                   .
    ; q5  +5  -p2 -q4 +q5 +q7                 .  q5   .               .
    ; q6  +6  -p1 -q5 +q6 +q7                     .  q6   .           .

%if %2 == 16
    pand            m1, m2                                                              ; mask(out) & (mask(fm) & mask(in))
    mova            m2, [P7]
    mova            m3, [P6]
%ifdef m8
    mova            m8, [P5]
    mova            m9, [P4]
%define rp5 m8
%define rp4 m9
%define rp5s m8
%define rp4s m9
%define rp3s m14
%define rq4 m8
%define rq5 m9
%define rq6 m14
%define rq7 m15
%define rq4s m8
%define rq5s m9
%define rq6s m14
%else
%define rp5 [P5]
%define rp4 [P4]
%define rp5s ""
%define rp4s ""
%define rp3s ""
%define rq4 [Q4]
%define rq5 [Q5]
%define rq6 [Q6]
%define rq7 [Q7]
%define rq4s ""
%define rq5s ""
%define rq6s ""
%endif
    FILTER_INIT     m4, m5, m6, m7, [P6], %4, 14,                m1,  m3            ; [p6]
    FILTER_UPDATE   m4, m5, m6, m7, [P5], %4,  8,  9, 10,  5, 4, m1, rp5s           ; [p5] -p7 -p6 +p5 +q1
    FILTER_UPDATE   m4, m5, m6, m7, [P4], %4,  8, 10, 11,  6, 4, m1, rp4s           ; [p4] -p7 -p5 +p4 +q2
    FILTER_UPDATE   m4, m5, m6, m7, [P3], %4,  8, 11,  0,  7, 4, m1, rp3s           ; [p3] -p7 -p4 +p3 +q3
    FILTER_UPDATE   m4, m5, m6, m7, [P2], %4,  8,  0,  1, 12, 4, m1,  "", rq4, [Q4], 1 ; [p2] -p7 -p3 +p2 +q4
    FILTER_UPDATE   m4, m5, m6, m7, [P1], %4,  8,  1,  2, 13, 4, m1,  "", rq5, [Q5], 1 ; [p1] -p7 -p2 +p1 +q5
    FILTER_UPDATE   m4, m5, m6, m7, [P0], %4,  8,  2,  3, 14, 4, m1,  "", rq6, [Q6], 1 ; [p0] -p7 -p1 +p0 +q6
    FILTER_UPDATE   m4, m5, m6, m7, [Q0], %4,  8,  3,  4, 15, 4, m1,  "", rq7, [Q7], 1 ; [q0] -p7 -p0 +q0 +q7
    FILTER_UPDATE   m4, m5, m6, m7, [Q1], %4,  9,  4,  5, 15, 4, m1,  ""            ; [q1] -p6 -q0 +q1 +q7
    FILTER_UPDATE   m4, m5, m6, m7, [Q2], %4, 10,  5,  6, 15, 4, m1,  ""            ; [q2] -p5 -q1 +q2 +q7
    FILTER_UPDATE   m4, m5, m6, m7, [Q3], %4, 11,  6,  7, 15, 4, m1,  ""            ; [q3] -p4 -q2 +q3 +q7
    FILTER_UPDATE   m4, m5, m6, m7, [Q4], %4,  0,  7, 12, 15, 4, m1, rq4s           ; [q4] -p3 -q3 +q4 +q7
    FILTER_UPDATE   m4, m5, m6, m7, [Q5], %4,  1, 12, 13, 15, 4, m1, rq5s           ; [q5] -p2 -q4 +q5 +q7
    FILTER_UPDATE   m4, m5, m6, m7, [Q6], %4,  2, 13, 14, 15, 4, m1, rq6s           ; [q6] -p1 -q5 +q6 +q7
%endif

%ifidn %1, h
%if %2 == 16
    mova                    m0, [P7]
    mova                    m1, [P6]
    mova                    m2, [P5]
    mova                    m3, [P4]
    mova                    m4, [P3]
    mova                    m5, [P2]
%if ARCH_X86_64
    mova                    m6, [P1]
%endif
    mova                    m7, [P0]
%if ARCH_X86_64
    mova                    m8, [Q0]
    mova                    m9, [Q1]
    mova                   m10, [Q2]
    mova                   m11, [Q3]
    mova                   m12, [Q4]
    mova                   m13, [Q5]
    mova                   m14, [Q6]
    mova                   m15, [Q7]
    TRANSPOSE16x16B 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, [rsp]
    DEFINE_REAL_P7_TO_Q7
    movu  [P7],  m0
    movu  [P6],  m1
    movu  [P5],  m2
    movu  [P4],  m3
    movu  [P3],  m4
    movu  [P2],  m5
    movu  [P1],  m6
    movu  [P0],  m7
    movu  [Q0],  m8
    movu  [Q1],  m9
    movu  [Q2], m10
    movu  [Q3], m11
    movu  [Q4], m12
    movu  [Q5], m13
    movu  [Q6], m14
    movu  [Q7], m15
%else
    DEFINE_REAL_P7_TO_Q7
    TRANSPOSE8x8B 0, 1, 2, 3, 4, 5, 6, 7, [rsp+32], a, [rsp+%3+%4], [Q0], [Q1]
    movh   [P7],  m0
    movh   [P5],  m1
    movh   [P3],  m2
    movh   [P1],  m3
    movh   [Q2],  m5
    movh   [Q4],  m6
    movh   [Q6],  m7
    movhps [P6],  m0
    movhps [P4],  m1
    movhps [P2],  m2
    movhps [P0],  m3
    movhps [Q3],  m5
    movhps [Q5],  m6
    movhps [Q7],  m7
    DEFINE_TRANSPOSED_P7_TO_Q7
    mova                    m0, [Q0]
    mova                    m1, [Q1]
    mova                    m2, [Q2]
    mova                    m3, [Q3]
    mova                    m4, [Q4]
    mova                    m5, [Q5]
    mova                    m7, [Q7]
    DEFINE_REAL_P7_TO_Q7 8
    TRANSPOSE8x8B 0, 1, 2, 3, 4, 5, 6, 7, [rsp+224], a, [rsp+%3+%4], [Q0], [Q1]
    movh   [P7],  m0
    movh   [P5],  m1
    movh   [P3],  m2
    movh   [P1],  m3
    movh   [Q2],  m5
    movh   [Q4],  m6
    movh   [Q6],  m7
    movhps [P6],  m0
    movhps [P4],  m1
    movhps [P2],  m2
    movhps [P0],  m3
    movhps [Q3],  m5
    movhps [Q5],  m6
    movhps [Q7],  m7
%endif
%elif %2 == 44 || %2 == 4
    SWAP 0, 6   ; m0 = p1
    SWAP 3, 7   ; m3 = q1
    DEFINE_REAL_P7_TO_Q7 2
    SBUTTERFLY  bw, 0, 1, 4
    SBUTTERFLY  bw, 2, 3, 4
    SBUTTERFLY  wd, 0, 2, 4
    SBUTTERFLY  wd, 1, 3, 4
%if mmsize == 16
    movd  [P7], m0
    movd  [P3], m2
    movd  [Q0], m1
    movd  [Q4], m3
    psrldq  m0, 4
    psrldq  m1, 4
    psrldq  m2, 4
    psrldq  m3, 4
    movd  [P6], m0
    movd  [P2], m2
    movd  [Q1], m1
    movd  [Q5], m3
    psrldq  m0, 4
    psrldq  m1, 4
    psrldq  m2, 4
    psrldq  m3, 4
    movd  [P5], m0
    movd  [P1], m2
    movd  [Q2], m1
    movd  [Q6], m3
    psrldq  m0, 4
    psrldq  m1, 4
    psrldq  m2, 4
    psrldq  m3, 4
    movd  [P4], m0
    movd  [P0], m2
    movd  [Q3], m1
    movd  [Q7], m3
%else
    movd  [P7], m0
    movd  [P5], m2
    movd  [P3], m1
    movd  [P1], m3
    psrlq   m0, 32
    psrlq   m2, 32
    psrlq   m1, 32
    psrlq   m3, 32
    movd  [P6], m0
    movd  [P4], m2
    movd  [P2], m1
    movd  [P0], m3
%endif
%else
    ; the following code do a transpose of 8 full lines to 16 half
    ; lines (high part). It is inlined to avoid the need of a staging area
    mova                    m0, [P3]
    mova                    m1, [P2]
    mova                    m2, [P1]
    mova                    m3, [P0]
    mova                    m4, [Q0]
    mova                    m5, [Q1]
%ifdef m8
    mova                    m6, [Q2]
%endif
    mova                    m7, [Q3]
    DEFINE_REAL_P7_TO_Q7
%ifdef m8
    SBUTTERFLY  bw,  0,  1, 8
    SBUTTERFLY  bw,  2,  3, 8
    SBUTTERFLY  bw,  4,  5, 8
    SBUTTERFLY  bw,  6,  7, 8
    SBUTTERFLY  wd,  0,  2, 8
    SBUTTERFLY  wd,  1,  3, 8
    SBUTTERFLY  wd,  4,  6, 8
    SBUTTERFLY  wd,  5,  7, 8
    SBUTTERFLY  dq,  0,  4, 8
    SBUTTERFLY  dq,  1,  5, 8
    SBUTTERFLY  dq,  2,  6, 8
    SBUTTERFLY  dq,  3,  7, 8
%else
    SBUTTERFLY  bw,  0,  1, 6
    mova [rsp+mmsize*4], m1
    mova        m6, [rsp+mmsize*6]
    SBUTTERFLY  bw,  2,  3, 1
    SBUTTERFLY  bw,  4,  5, 1
    SBUTTERFLY  bw,  6,  7, 1
    SBUTTERFLY  wd,  0,  2, 1
    mova [rsp+mmsize*6], m2
    mova        m1, [rsp+mmsize*4]
    SBUTTERFLY  wd,  1,  3, 2
    SBUTTERFLY  wd,  4,  6, 2
    SBUTTERFLY  wd,  5,  7, 2
    SBUTTERFLY  dq,  0,  4, 2
    SBUTTERFLY  dq,  1,  5, 2
%if mmsize == 16
    movh      [Q0], m1
    movhps    [Q1], m1
%else
    mova      [P3], m1
%endif
    mova        m2, [rsp+mmsize*6]
    SBUTTERFLY  dq,  2,  6, 1
    SBUTTERFLY  dq,  3,  7, 1
%endif
    SWAP         3, 6
    SWAP         1, 4
%if mmsize == 16
    movh      [P7], m0
    movhps    [P6], m0
    movh      [P5], m1
    movhps    [P4], m1
    movh      [P3], m2
    movhps    [P2], m2
    movh      [P1], m3
    movhps    [P0], m3
%ifdef m8
    movh      [Q0], m4
    movhps    [Q1], m4
%endif
    movh      [Q2], m5
    movhps    [Q3], m5
    movh      [Q4], m6
    movhps    [Q5], m6
    movh      [Q6], m7
    movhps    [Q7], m7
%else
    mova      [P7], m0
    mova      [P6], m1
    mova      [P5], m2
    mova      [P4], m3
    mova      [P2], m5
    mova      [P1], m6
    mova      [P0], m7
%endif
%endif
%endif

    RET
%endmacro

%macro LPF_16_VH 5
INIT_XMM %5
LOOPFILTER v, %1, %2,  0, %4
LOOPFILTER h, %1, %2, %3, %4
%endmacro

%macro LPF_16_VH_ALL_OPTS 4
LPF_16_VH %1, %2, %3, %4, sse2
LPF_16_VH %1, %2, %3, %4, ssse3
LPF_16_VH %1, %2, %3, %4, avx
%endmacro

LPF_16_VH_ALL_OPTS 16, 512, 256, 32
LPF_16_VH_ALL_OPTS 44,   0, 128,  0
LPF_16_VH_ALL_OPTS 48, 256, 128, 16
LPF_16_VH_ALL_OPTS 84, 256, 128, 16
LPF_16_VH_ALL_OPTS 88, 256, 128, 16

INIT_MMX mmxext
LOOPFILTER v, 4,   0,  0, 0
LOOPFILTER h, 4,   0, 64, 0
LOOPFILTER v, 8, 128,  0, 8
LOOPFILTER h, 8, 128, 64, 8

%if ARCH_X86_64

;------------------------------------------------------------------------------
; 8-bit 16-pixel AVX2 loop filters (YMM 16-bit filter6/filter14 + YMM transpose)
;------------------------------------------------------------------------------
%if HAVE_AVX2_EXTERNAL

%macro TRANSPOSE16x16B_YMM 9 ; 0..7, tmp
    SBUTTERFLY bw, %1, %2, %9
    SBUTTERFLY bw, %3, %4, %9
    SBUTTERFLY bw, %5, %6, %9
    SBUTTERFLY bw, %7, %8, %9
    SBUTTERFLY wd, %1, %3, %9
    SBUTTERFLY wd, %2, %4, %9
    SBUTTERFLY wd, %5, %7, %9
    SBUTTERFLY wd, %6, %8, %9
    SBUTTERFLY dq, %1, %5, %9
    SBUTTERFLY dq, %2, %6, %9
    SBUTTERFLY dq, %3, %7, %9
    SBUTTERFLY dq, %4, %8, %9
    vpermq m%1, m%1, q3120
    vpermq m%2, m%2, q3120
    vpermq m%3, m%3, q3120
    vpermq m%4, m%4, q3120
    vpermq m%5, m%5, q3120
    vpermq m%6, m%6, q3120
    vpermq m%7, m%7, q3120
    vpermq m%8, m%8, q3120
%endmacro

%macro FILTER_YMM_PACK_STORE 7 ; sum_ym, shift, dst_mem, orig_xm, mask_xm, tmp1, tmp2
    psraw        m%6, m%1, %2
    vextracti128 xm%7, m%6, 1
    packuswb     xm%6, xm%6, xm%7
%ifidn %4, ""
    movu         xm%7, %3
    pblendvb     xm%6, xm%7, xm%6, xm%5
%else
    pblendvb     xm%6, %4, xm%6, xm%5
%endif
    movu           %3, xm%6
%endmacro

%macro FILTER_YMM_STEP 11 ; sum_ym, sub1, sub2, add1, add2, shift, dst_mem, orig_xm, mask_xm, tmp1, tmp2
    psubw        m%1, m%1, %2
    psubw        m%1, m%1, %3
    paddw        m%1, m%1, %4
    paddw        m%1, m%1, %5
    FILTER_YMM_PACK_STORE %1, %6, %7, %8, %9, %10, %11
%endmacro

%macro LOOPFILTER_16_AVX2 2 ; %1=v/h, %2=16/44/48/84/88
%if %2 == 16
    %ifidn %1, h
        %assign %%stk 256 + 256 ; P7..Q7 (256B) + 8 YMM unpacked p3..q3 (256B)
        %assign %%uoff 256
    %else
        %assign %%stk 256       ; 8 YMM unpacked p3..q3 (256B)
        %assign %%uoff 0
    %endif
%elif %2 == 44
    %assign %%stk 0             ; ZERO stack even for h_44_16!
    %assign %%uoff 0
%else ; 48 / 84 / 88
    %ifidn %1, h
        %assign %%stk 128       ; P3..Q3 (128B), ZERO filter6 stack!
    %else
        %assign %%stk 0         ; ZERO stack!
    %endif
    %assign %%uoff 0
%endif

%if %2 == 44
INIT_XMM avx2
%else
INIT_YMM avx2
%endif
%if UNIX64
cglobal vp9_loop_filter_%1_%2_16, 5, 9, 16, %%stk, dst, stride, E, I, H, mstride, dst2, stride3, mstride3
%else
cglobal vp9_loop_filter_%1_%2_16, 4, 8, 16, %%stk, dst, stride, E, I, mstride, dst2, stride3, mstride3
%define Hd dword r4m
%endif

    mov               mstrideq, strideq
    neg               mstrideq
    lea               stride3q, [strideq*3]
    lea              mstride3q, [mstrideq*3]

%ifidn %1, h
%if %2 != 16
    lea                   dstq, [dstq + 4*strideq - 4]
%else
    lea                   dstq, [dstq + 4*strideq - 8]
%endif
%else
    lea                   dstq, [dstq + 4*mstrideq]
%endif
    lea                  dst2q, [dstq + 8*strideq]

    DEFINE_REAL_P7_TO_Q7

%ifidn %1, h
%if %2 == 16
    ; YMM 16x16B transpose in 32 instructions, zero stack spills
    movu                   xm0, [P7]
    movu                   xm1, [P6]
    movu                   xm2, [P5]
    movu                   xm3, [P4]
    movu                   xm4, [P3]
    movu                   xm5, [P2]
    movu                   xm6, [P1]
    movu                   xm7, [P0]
    vinserti128             m0, m0, [Q0], 1
    vinserti128             m1, m1, [Q1], 1
    vinserti128             m2, m2, [Q2], 1
    vinserti128             m3, m3, [Q3], 1
    vinserti128             m4, m4, [Q4], 1
    vinserti128             m5, m5, [Q5], 1
    vinserti128             m6, m6, [Q6], 1
    vinserti128             m7, m7, [Q7], 1
    TRANSPOSE16x16B_YMM      0, 1, 2, 3, 4, 5, 6, 7, 8
    ; m0=[P7|P6], m4=[P5|P4], m2=[P3|P2], m6=[P1|P0]
    ; m1=[Q0|Q1], m5=[Q2|Q3], m3=[Q4|Q5], m7=[Q6|Q7]
%define P3 rsp +  0*16
%define P2 rsp +  1*16
%define P1 rsp +  2*16
%define P0 rsp +  3*16
%define Q0 rsp +  4*16
%define Q1 rsp +  5*16
%define Q2 rsp +  6*16
%define Q3 rsp +  7*16
%define P7 rsp +  8*16
%define P6 rsp +  9*16
%define P5 rsp + 10*16
%define P4 rsp + 11*16
%define Q4 rsp + 12*16
%define Q5 rsp + 13*16
%define Q6 rsp + 14*16
%define Q7 rsp + 15*16
    mova                 [P7], xm0
    vextracti128         [P6], m0, 1
    mova                 [P5], xm4
    vextracti128         [P4], m4, 1
    mova                 [Q4], xm3
    vextracti128         [Q5], m3, 1
    mova                 [Q6], xm7
    vextracti128         [Q7], m7, 1
    mova                 [P3], xm2
    vextracti128         [P2], m2, 1
    mova                 [Q2], xm5
    vextracti128         [Q3], m5, 1
    mova                  xm8, xm2       ; P3
    vextracti128          xm9, m2, 1     ; P2
    mova                 xm10, xm6       ; P1
    vextracti128         xm11, m6, 1     ; P0
    mova                 xm12, xm1       ; Q0
    vextracti128         xm13, m1, 1     ; Q1
    mova                 xm14, xm5       ; Q2
    vextracti128         xm15, m5, 1     ; Q3
%else ; %2 == 44/48/84/88
    movq                   xm0, [P7]
    movq                   xm1, [P6]
    movq                   xm2, [P5]
    movq                   xm3, [P4]
    movq                   xm4, [P3]
    movq                   xm5, [P2]
    movq                   xm6, [P1]
    movq                   xm7, [P0]
    movq                   xm8, [Q0]
    movq                   xm9, [Q1]
    movq                  xm10, [Q2]
    movq                  xm11, [Q3]
    movq                  xm12, [Q4]
    movq                  xm13, [Q5]
    movq                  xm14, [Q6]
    movq                  xm15, [Q7]
    punpcklbw              xm0, xm1
    punpcklbw              xm2, xm3
    punpcklbw              xm4, xm5
    punpcklbw              xm6, xm7
    punpcklbw              xm8, xm9
    punpcklbw             xm10, xm11
    punpcklbw             xm12, xm13
    punpcklbw             xm14, xm15
    TRANSPOSE8x8W            0, 2, 4, 6, 8, 10, 12, 14, 15
    ; Result (in lane 0 of m0,m2,m4,m6,m8,m10,m12,m14): P3,P2,P1,P0,Q0,Q1,Q2,Q3
    mova                   xm9, xm2      ; P2
    mova                  xm11, xm6      ; P0
    mova                  xm13, xm10     ; Q1
    mova                  xm15, xm14     ; Q3
    mova                  xm14, xm12     ; Q2
    mova                  xm12, xm8      ; Q0
    mova                  xm10, xm4      ; P1
    mova                   xm8, xm0      ; P3
%if %2 != 44
%define P3 rsp +  0*16
%define P2 rsp +  1*16
%define P1 rsp +  2*16
%define P0 rsp +  3*16
%define Q0 rsp +  4*16
%define Q1 rsp +  5*16
%define Q2 rsp +  6*16
%define Q3 rsp +  7*16
    mova                 [P3], xm8
    mova                 [P2], xm9
    mova                 [Q2], xm14
    mova                 [Q3], xm15
%endif
%endif ; %2 == 16
%else ; %1 == v
    movu                   xm8, [P3]
    movu                   xm9, [P2]
    movu                  xm10, [P1]
    movu                  xm11, [P0]
    movu                  xm12, [Q0]
    movu                  xm13, [Q1]
    movu                  xm14, [Q2]
    movu                  xm15, [Q3]
%endif

    ; calc fm mask (128-bit XMM ops)
%if %2 == 16
    movd                   xm2, Id
    movd                   xm3, Ed
    vpbroadcastb           xm2, xm2
    vpbroadcastb           xm3, xm3
%else
    mova                   xm0, [mask_mix]
    movd                   xm2, Id
    movd                   xm3, Ed
    pshufb                 xm2, xm0
    pshufb                 xm3, xm0
%endif
    mova                   xm0, [pb_80]
    pxor                   xm2, xm0
    pxor                   xm3, xm0

    pmaxub                 xm5, xm8, xm10               ; max(p3,p1)
    pminub                 xm1, xm8, xm10               ; min(p3,p1)
    psubusb                xm5, xm9
    psubusb                xm1, xm9, xm1
    pmaxub                 xm5, xm1                     ; max(|p3-p2|,|p2-p1|)
    ABSSUB                 xm1, xm10, xm11, xm7         ; |p1-p0|
    ABSSUB                 xm4, xm12, xm13, xm7         ; |q1-q0|
    pmaxub                 xm4, xm1
    pmaxub                 xm1, xm13, xm15              ; max(q1,q3)
    pminub                 xm6, xm13, xm15              ; min(q1,q3)
    pmaxub                 xm5, xm4
    psubusb                xm1, xm14
    psubusb                xm6, xm14, xm6
    pmaxub                 xm5, xm1
    pmaxub                 xm5, xm6
    pxor                   xm5, xm0
    pcmpgtb                xm5, xm2
    ABSSUB                 xm1, xm11, xm12, xm7         ; |p0-q0|
    paddusb                xm1, xm1                     ; |p0-q0|*2
    ABSSUB                 xm2, xm10, xm13, xm7         ; |p1-q1|
    pand                   xm2, [pb_fe]
    psrlq                  xm2, 1                       ; |p1-q1|/2
    paddusb                xm1, xm2
    pxor                   xm1, xm0
    pcmpgtb                xm1, xm3
    por                    xm1, xm5
    pxor                   xm3, xm1, [pb_ff]            ; xm3 = fm

    ; calc flat8in (if != 44) and hev
%if %2 != 44
    pmaxub                 xm2, xm8, xm9                ; max(p3,p2)
    pminub                 xm1, xm8, xm9                ; min(p3,p2)
    mova                   xm6, [pb_82]
%if %2 == 16
    movd                   xm7, Hd
    vpbroadcastb           xm7, xm7
%else
    movd                   xm7, Hd
    pshufb                 xm7, [mask_mix]
%endif
    psubusb                xm2, xm11
    psubusb                xm1, xm11, xm1
    por                    xm2, xm1
    pxor                   xm7, xm0
    por                    xm2, xm4
    pxor                   xm4, xm0
    pcmpgtb                xm4, xm7                     ; hev
    pmaxub                 xm7, xm14, xm15              ; max(q2,q3)
    pminub                 xm1, xm14, xm15              ; min(q2,q3)
    psubusb                xm7, xm12
    psubusb                xm1, xm12, xm1
    por                    xm2, xm7
    por                    xm2, xm1
    pxor                   xm2, xm0
    pcmpgtb                xm2, xm6, xm2                ; flat8in
%if %2 == 84
    movq                   xm2, xm2
%elif %2 == 48
    pand                   xm2, [mask_mix48]
%endif
%else ; %2 == 44
    movd                   xm7, Hd
    pshufb                 xm7, [mask_mix]
    pxor                   xm4, xm0
    pxor                   xm7, xm0
    pcmpgtb                xm4, xm7                     ; hev
%endif
    SWAP                     0, 4                       ; xm0=hev, xm4=pb_80

%if %2 == 16
    ; flat8out mask (xm0=hev, xm2=flat8in, xm3=fm, xm4=pb_80, xm6=pb_82)
    movu                   xm7, [P7]
    movu                   xm5, [P6]
    pmaxub                 xm1, xm7, xm5
    pminub                 xm7, xm7, xm5
    movu                   xm5, [P5]
    pmaxub                 xm1, xm5
    pminub                 xm7, xm5
    movu                   xm5, [P4]
    pmaxub                 xm1, xm5
    pminub                 xm7, xm5
    psubusb                xm1, xm11
    psubusb                xm7, xm11, xm7
    por                    xm1, xm7
    movu                   xm7, [Q4]
    movu                   xm8, [Q5]                    ; clobbers xm8 (P3 is in [P3])
    pmaxub                 xm5, xm7, xm8
    pminub                 xm7, xm7, xm8
    movu                   xm8, [Q6]
    pmaxub                 xm5, xm8
    pminub                 xm7, xm8
    movu                   xm8, [Q7]
    pmaxub                 xm5, xm8
    pminub                 xm7, xm8
    psubusb                xm5, xm12
    psubusb                xm7, xm12, xm7
    por                    xm1, xm5
    por                    xm1, xm7
    pxor                   xm1, xm4
    pcmpgtb                xm1, xm6, xm1                ; flat8out
    mova                   xm8, xm1                     ; save flat8out in xm8
%endif

    ; filter2_4
    pxor                   xm5, xm4, xm10               ; p1 - 128
    pxor                   xm7, xm4, xm13               ; q1 - 128
    pxor                   xm6, xm4, xm12               ; q0 - 128
    psubsb                 xm5, xm7                     ; clip_i8(p1 - q1)
    pxor                   xm7, xm4, xm11               ; p0 - 128
    pand                   xm5, xm0                     ; hev ? clip(p1-q1) : 0
    psubsb                 xm6, xm7                     ; clip_i8(q0 - p0)
    paddsb                 xm5, xm6
    paddsb                 xm5, xm6
    paddsb                 xm5, xm6                     ; f = 3*(q0-p0) + (hev ? p1-q1 : 0)
%if %2 != 44
    pandn                  xm7, xm2, xm3
    pand                   xm5, xm7
%else
    pand                   xm5, xm3
%endif
    paddsb                 xm6, xm5, [pb_4]
    paddsb                 xm5, [pb_3]
    SRSHIFT3B_2X           xm6, xm5, xm7                ; xm6=f1, xm5=f2
    pandn                  xm0, xm6                     ; !hev ? f1 : 0
    pxor                   xm7, xm4, xm11
    paddsb                 xm5, xm5, xm7
    pxor                   xm7, xm4, xm12
    psubsb                 xm6, xm7, xm6
    pxor                   xm5, xm4                     ; p0 + f2
    pxor                   xm6, xm4                     ; q0 - f1
%if %2 != 44
    movu                  [Q0], xm6
    movu                  [P0], xm5
%elifidn %1, v
    movu                  [Q0], xm6
    movu                  [P0], xm5
%endif
    pxor                   xm0, xm4
    pxor                   xm7, xm7
    pavgb                  xm0, xm7
    psubb                  xm0, [pb_40]                 ; (f1+1)>>1
%if %2 == 44
    SWAP                     1, 5                       ; xm1 = p0'
    SWAP                     2, 6                       ; xm2 = q0'
%endif
    pxor                   xm5, xm4, xm10
    paddsb                 xm6, xm0, xm5
    pxor                   xm5, xm4, xm13
    psubsb                 xm7, xm5, xm0
    pxor                   xm6, xm4                     ; p1 + f
    pxor                   xm7, xm4                     ; q1 - f
%if %2 != 44
    movu                  [P1], xm6
    movu                  [Q1], xm7
%elifidn %1, v
    movu                  [P1], xm6
    movu                  [Q1], xm7
%endif

    ; filter6 in 256-bit YMM! (all 16 words in ONE YMM register!)
%if %2 != 44
%if %2 == 16
    pand                   xm2, xm3                     ; fm & in
    pandn                  xm3, xm8, xm2                ; f6_mask = ~out & fm & in
    pand                   xm2, xm8, xm2                ; f14_mask = out & fm & in
    movu                   xm8, [P3]
    movu                   xm9, [P2]
    movu                  xm14, [Q2]
    movu                  xm15, [Q3]
%else
    pand                   xm3, xm2                     ; f6_mask = fm & in
%endif
    mova                   xm4, xm9                     ; orig P2 bytes
    mova                   xm5, xm14                    ; orig Q2 bytes
    pmovzxbw                m8, xm8                     ; p3
    pmovzxbw                m9, xm9                     ; p2
    pmovzxbw               m10, xm10                    ; p1
    pmovzxbw               m11, xm11                    ; p0
    pmovzxbw               m12, xm12                    ; q0
    pmovzxbw               m13, xm13                    ; q1
    pmovzxbw               m14, xm14                    ; q2
    pmovzxbw               m15, xm15                    ; q3
%if %2 == 16
    mova        [rsp+%%uoff+0*32], m8
    mova        [rsp+%%uoff+1*32], m9
    mova        [rsp+%%uoff+2*32], m10
    mova        [rsp+%%uoff+3*32], m11
    mova        [rsp+%%uoff+4*32], m12
    mova        [rsp+%%uoff+5*32], m13
    mova        [rsp+%%uoff+6*32], m14
    mova        [rsp+%%uoff+7*32], m15
%endif
    ; Init sum = 3*p3 + 2*p2 + p1 + p0 + q0 + 4 in m0
    psllw                   m0, m8, 2                   ; 4*p3
    paddw                   m1, m9, m9                  ; 2*p2
    psubw                   m0, m0, m8                  ; 3*p3
    paddw                   m0, m0, m1
    paddw                   m0, m0, m10
    paddw                   m0, m0, m11
    paddw                   m0, m0, m12
    paddw                   m0, m0, [pw_4]
    FILTER_YMM_PACK_STORE    0, 3, [P2], xm4, 3, 6, 7
    FILTER_YMM_STEP          0, m8,  m9,  m10, m13, 3, [P1], "",  3, 6, 7
    FILTER_YMM_STEP          0, m8,  m10, m11, m14, 3, [P0], "",  3, 6, 7
    FILTER_YMM_STEP          0, m8,  m11, m12, m15, 3, [Q0], "",  3, 6, 7
    FILTER_YMM_STEP          0, m9,  m12, m13, m15, 3, [Q1], "",  3, 6, 7
    FILTER_YMM_STEP          0, m10, m13, m14, m15, 3, [Q2], xm5, 3, 6, 7
%endif

    ; filter14 in 256-bit YMM! (all 16 words in ONE YMM register!)
%if %2 == 16
    ; xm2 = f14_mask
    ; [rsp+%%uoff+0..7*32] = unpacked p3, p2, p1, p0, q0, q1, q2, q3
    movu                   xm4, [P7]
    movu                   xm5, [P6]
    movu                   xm6, [P5]
    movu                   xm7, [P4]
    pmovzxbw                m4, xm4                     ; p7
    mova                   xm3, xm5                     ; orig P6 bytes
    pmovzxbw                m5, xm5                     ; p6
    pmovzxbw                m6, xm6                     ; p5
    pmovzxbw                m7, xm7                     ; p4
    ; sum = 7*p7 + 2*p6 + p5 + p4 + p3 + p2 + p1 + p0 + q0 + 8
    psllw                   m0, m4, 3                   ; 8*p7
    paddw                   m1, m5, m5                  ; 2*p6
    psubw                   m0, m0, m4                  ; 7*p7
    paddw                   m0, m0, m1
    paddw                   m0, m0, m6
    paddw                   m0, m0, m7
    paddw                   m0, m0, [rsp+%%uoff+0*32]   ; p3
    paddw                   m0, m0, [rsp+%%uoff+1*32]   ; p2
    paddw                   m0, m0, [rsp+%%uoff+2*32]   ; p1
    paddw                   m0, m0, [rsp+%%uoff+3*32]   ; p0
    paddw                   m0, m0, [rsp+%%uoff+4*32]   ; q0
    paddw                   m0, m0, [pw_8_y]
    FILTER_YMM_PACK_STORE    0, 4, [P6], xm3, 2, 12, 13
    FILTER_YMM_STEP          0, m4, m5, m6, [rsp+%%uoff+5*32], 4, [P5], "", 2, 12, 13
    FILTER_YMM_STEP          0, m4, m6, m7, [rsp+%%uoff+6*32], 4, [P4], "", 2, 12, 13
    FILTER_YMM_STEP          0, m4, m7, [rsp+%%uoff+0*32], [rsp+%%uoff+7*32], 4, [P3], "", 2, 12, 13
    pmovzxbw                m8, [Q4]
    FILTER_YMM_STEP          0, m4, [rsp+%%uoff+0*32], [rsp+%%uoff+1*32], m8,  4, [P2], "", 2, 12, 13
    pmovzxbw                m9, [Q5]
    FILTER_YMM_STEP          0, m4, [rsp+%%uoff+1*32], [rsp+%%uoff+2*32], m9,  4, [P1], "", 2, 12, 13
    pmovzxbw               m10, [Q6]
    FILTER_YMM_STEP          0, m4, [rsp+%%uoff+2*32], [rsp+%%uoff+3*32], m10, 4, [P0], "", 2, 12, 13
    pmovzxbw               m11, [Q7]
    FILTER_YMM_STEP          0, m4, [rsp+%%uoff+3*32], [rsp+%%uoff+4*32], m11, 4, [Q0], "", 2, 12, 13
    FILTER_YMM_STEP          0, m5, [rsp+%%uoff+4*32], [rsp+%%uoff+5*32], m11, 4, [Q1], "", 2, 12, 13
    FILTER_YMM_STEP          0, m6, [rsp+%%uoff+5*32], [rsp+%%uoff+6*32], m11, 4, [Q2], "", 2, 12, 13
    FILTER_YMM_STEP          0, m7, [rsp+%%uoff+6*32], [rsp+%%uoff+7*32], m11, 4, [Q3], "", 2, 12, 13
    FILTER_YMM_STEP          0, [rsp+%%uoff+0*32], [rsp+%%uoff+7*32], m8,  m11, 4, [Q4], "", 2, 12, 13
    FILTER_YMM_STEP          0, [rsp+%%uoff+1*32], m8,                m9,  m11, 4, [Q5], "", 2, 12, 13
    FILTER_YMM_STEP          0, [rsp+%%uoff+2*32], m9,                m10, m11, 4, [Q6], "", 2, 12, 13
%endif

    ; Horizontal store-back transpose
%ifidn %1, h
%if %2 == 16
    mova                   xm0, [P7]
    mova                   xm1, [P6]
    mova                   xm2, [P5]
    mova                   xm3, [P4]
    mova                   xm4, [P3]
    mova                   xm5, [P2]
    mova                   xm6, [P1]
    mova                   xm7, [P0]
    vinserti128             m0, m0, [Q0], 1
    vinserti128             m1, m1, [Q1], 1
    vinserti128             m2, m2, [Q2], 1
    vinserti128             m3, m3, [Q3], 1
    vinserti128             m4, m4, [Q4], 1
    vinserti128             m5, m5, [Q5], 1
    vinserti128             m6, m6, [Q6], 1
    vinserti128             m7, m7, [Q7], 1
    TRANSPOSE16x16B_YMM      0, 1, 2, 3, 4, 5, 6, 7, 8
    ; m0=[row0|row1], m4=[row2|row3], m2=[row4|row5], m6=[row6|row7]
    ; m1=[row8|row9], m5=[row10|row11], m3=[row12|row13], m7=[row14|row15]
    DEFINE_REAL_P7_TO_Q7
    movu                  [P7], xm0
    vextracti128          [P6], m0, 1
    movu                  [P5], xm4
    vextracti128          [P4], m4, 1
    movu                  [P3], xm2
    vextracti128          [P2], m2, 1
    movu                  [P1], xm6
    vextracti128          [P0], m6, 1
    movu                  [Q0], xm1
    vextracti128          [Q1], m1, 1
    movu                  [Q2], xm5
    vextracti128          [Q3], m5, 1
    movu                  [Q4], xm3
    vextracti128          [Q5], m3, 1
    movu                  [Q6], xm7
    vextracti128          [Q7], m7, 1
%elif %2 == 44
    SWAP                     0, 6                       ; xm0 = p1'
    SWAP                     3, 7                       ; xm3 = q1'
    DEFINE_REAL_P7_TO_Q7     2
    SBUTTERFLY              bw, 0, 1, 4
    SBUTTERFLY              bw, 2, 3, 4
    SBUTTERFLY              wd, 0, 2, 4
    SBUTTERFLY              wd, 1, 3, 4
    movd                  [P7], xm0
    pextrd                [P6], xm0, 1
    pextrd                [P5], xm0, 2
    pextrd                [P4], xm0, 3
    movd                  [P3], xm2
    pextrd                [P2], xm2, 1
    pextrd                [P1], xm2, 2
    pextrd                [P0], xm2, 3
    movd                  [Q0], xm1
    pextrd                [Q1], xm1, 1
    pextrd                [Q2], xm1, 2
    pextrd                [Q3], xm1, 3
    movd                  [Q4], xm3
    pextrd                [Q5], xm3, 1
    pextrd                [Q6], xm3, 2
    pextrd                [Q7], xm3, 3
%else ; 48 / 84 / 88
    mova                   xm0, [P3]
    mova                   xm1, [P2]
    mova                   xm2, [P1]
    mova                   xm3, [P0]
    mova                   xm4, [Q0]
    mova                   xm5, [Q1]
    mova                   xm6, [Q2]
    mova                   xm7, [Q3]
    DEFINE_REAL_P7_TO_Q7
    SBUTTERFLY              bw, 0, 1, 8
    SBUTTERFLY              bw, 2, 3, 8
    SBUTTERFLY              bw, 4, 5, 8
    SBUTTERFLY              bw, 6, 7, 8
    SBUTTERFLY              wd, 0, 2, 8
    SBUTTERFLY              wd, 1, 3, 8
    SBUTTERFLY              wd, 4, 6, 8
    SBUTTERFLY              wd, 5, 7, 8
    SBUTTERFLY              dq, 0, 4, 8
    SBUTTERFLY              dq, 1, 5, 8
    SBUTTERFLY              dq, 2, 6, 8
    SBUTTERFLY              dq, 3, 7, 8
    SWAP                     3, 6
    SWAP                     1, 4
    movq                  [P7], xm0
    movhps                [P6], xm0
    movq                  [P5], xm1
    movhps                [P4], xm1
    movq                  [P3], xm2
    movhps                [P2], xm2
    movq                  [P1], xm3
    movhps                [P0], xm3
    movq                  [Q0], xm4
    movhps                [Q1], xm4
    movq                  [Q2], xm5
    movhps                [Q3], xm5
    movq                  [Q4], xm6
    movhps                [Q5], xm6
    movq                  [Q6], xm7
    movhps                [Q7], xm7
%endif ; %2
%endif ; %1 == h
    RET
%endmacro

LOOPFILTER_16_AVX2 v, 16
LOOPFILTER_16_AVX2 h, 16
LOOPFILTER_16_AVX2 v, 44
LOOPFILTER_16_AVX2 h, 44
LOOPFILTER_16_AVX2 v, 48
LOOPFILTER_16_AVX2 h, 48
LOOPFILTER_16_AVX2 v, 84
LOOPFILTER_16_AVX2 h, 84
LOOPFILTER_16_AVX2 v, 88
LOOPFILTER_16_AVX2 h, 88

%endif ; HAVE_AVX2_EXTERNAL

;------------------------------------------------------------------------------
; 8-bit 8-pixel clean XMM loop filters (replaces legacy mmxext + adds 16_8!)
;------------------------------------------------------------------------------
%macro UNPACK_8B_TO_W 3 ; dst, src, zero_reg
%if cpuflag(avx)
    pmovzxbw %1, %2
%else
    mova      %1, %2
    punpcklbw %1, %3
%endif
%endmacro

%macro FILTER_8PX_PACK_STORE 7 ; sum, shift, dst_mem, orig_reg, mask_reg, tmp1, tmp2
    psraw    m%6, m%1, %2
    packuswb m%6, m%6
%if cpuflag(avx)
%ifidn %4, ""
    movq     m%7, %3
    pblendvb m%6, m%7, m%6, m%5
%else
    pblendvb m%6, %4, m%6, m%5
%endif
%else
%ifidn %4, ""
    movq     m1, %3
    MASK_APPLY m%6, m1, m%5, m%7
%else
    MASK_APPLY m%6, %4, m%5, m%7
%endif
%endif
    movq      %3, m%6
%endmacro

%macro FILTER_8PX_STEP 11 ; sum, sub1, sub2, add1, add2, shift, dst_mem, orig_reg, mask_reg, tmp1, tmp2
    psubw m%1, %2
    psubw m%1, %3
    paddw m%1, %4
    paddw m%1, %5
    FILTER_8PX_PACK_STORE %1, %6, %7, %8, %9, %10, %11
%endmacro

%macro DEFINE_8PX_STACK 0
%define SP3 rsp +  0*8
%define SP2 rsp +  1*8
%define SP1 rsp +  2*8
%define SP0 rsp +  3*8
%define SQ0 rsp +  4*8
%define SQ1 rsp +  5*8
%define SQ2 rsp +  6*8
%define SQ3 rsp +  7*8
%define SP7 rsp +  8*8
%define SP6 rsp +  9*8
%define SP5 rsp + 10*8
%define SP4 rsp + 11*8
%define SQ4 rsp + 12*8
%define SQ5 rsp + 13*8
%define SQ6 rsp + 14*8
%define SQ7 rsp + 15*8
%endmacro

%macro LOOPFILTER_8_XMM 2 ; %1=v/h, %2=4/8/16
%if %2 == 16
    %ifidn %1, h
        %assign %%stk 128 + 128 ; SP7..SQ7 (128B) + 8 XMM unpacked p3..q3 (128B)
        %assign %%uoff 128
    %else
        %assign %%stk 128       ; 8 XMM unpacked p3..q3 (128B)
        %assign %%uoff 0
    %endif
%elif %2 == 8
    %ifidn %1, h
        %assign %%stk 64        ; SP3..SQ3 (64B)
    %else
        %assign %%stk 0
    %endif
    %assign %%uoff 0
%else ; %2 == 4
    %assign %%stk 0             ; ZERO stack for both v_4_8 and h_4_8!
    %assign %%uoff 0
%endif

%if UNIX64
cglobal vp9_loop_filter_%1_%2_8, 5, 9, 16, %%stk, dst, stride, E, I, H, mstride, dst2, stride3, mstride3
%else
cglobal vp9_loop_filter_%1_%2_8, 4, 8, 16, %%stk, dst, stride, E, I, mstride, dst2, stride3, mstride3
%define Hd dword r4m
%endif

    mov               mstrideq, strideq
    neg               mstrideq
    lea               stride3q, [strideq*3]
    lea              mstride3q, [mstrideq*3]

%ifidn %1, h
%if %2 == 16
    lea                   dstq, [dstq + 4*strideq - 8]
%else
    lea                   dstq, [dstq + 4*strideq - 4]
%endif
%else
    lea                   dstq, [dstq + 4*mstrideq]
%endif
    lea                  dst2q, [dstq + 8*strideq]

    DEFINE_REAL_P7_TO_Q7

%ifidn %1, h
%if %2 == 16
    ; Load 8 rows x 16 bytes (P7..P0 in DEFINE_REAL_P7_TO_Q7 are rows 0..7!)
    movu                    m0, [P7]
    movu                    m1, [P6]
    movu                    m2, [P5]
    movu                    m3, [P4]
    movu                    m4, [P3]
    movu                    m5, [P2]
    movu                    m6, [P1]
    movu                    m7, [P0]
    SBUTTERFLY              bw, 0, 1, 8
    SBUTTERFLY              bw, 2, 3, 8
    SBUTTERFLY              bw, 4, 5, 8
    SBUTTERFLY              bw, 6, 7, 8
    SBUTTERFLY              wd, 0, 2, 8
    SBUTTERFLY              wd, 1, 3, 8
    SBUTTERFLY              wd, 4, 6, 8
    SBUTTERFLY              wd, 5, 7, 8
    SBUTTERFLY              dq, 0, 4, 8
    SBUTTERFLY              dq, 1, 5, 8
    SBUTTERFLY              dq, 2, 6, 8
    SBUTTERFLY              dq, 3, 7, 8
    ; m0=[P7|P6], m4=[P5|P4], m2=[P3|P2], m6=[P1|P0]
    ; m1=[Q0|Q1], m5=[Q2|Q3], m3=[Q4|Q5], m7=[Q6|Q7]
    DEFINE_8PX_STACK
    movq                 [SP7], m0
    movhps               [SP6], m0
    movq                 [SP5], m4
    movhps               [SP4], m4
    movq                 [SP3], m2
    movhps               [SP2], m2
    movq                 [SQ2], m5
    movhps               [SQ3], m5
    movq                 [SQ4], m3
    movhps               [SQ5], m3
    movq                 [SQ6], m7
    movhps               [SQ7], m7
    mova                    m8, m2          ; P3
    movhlps                 m9, m2          ; P2
    mova                   m10, m6          ; P1
    movhlps                m11, m6          ; P0
    mova                   m12, m1          ; Q0
    movhlps                m13, m1          ; Q1
    mova                   m14, m5          ; Q2
    movhlps                m15, m5          ; Q3
%else ; %2 == 4 || %2 == 8
    ; Load 8 rows x 8 bytes (P7..P0 are rows 0..7)
    movq                    m0, [P7]
    movq                    m1, [P6]
    movq                    m2, [P5]
    movq                    m3, [P4]
    movq                    m4, [P3]
    movq                    m5, [P2]
    movq                    m6, [P1]
    movq                    m7, [P0]
    punpcklbw               m0, m1
    punpcklbw               m2, m3
    punpcklbw               m4, m5
    punpcklbw               m6, m7
    SBUTTERFLY              wd, 0, 2, 8
    SBUTTERFLY              wd, 4, 6, 8
    SBUTTERFLY              dq, 0, 4, 8
    SBUTTERFLY              dq, 2, 6, 8
    ; m0=[P3|P2], m4=[P1|P0], m2=[Q0|Q1], m6=[Q2|Q3]
    mova                    m8, m0          ; P3
    movhlps                 m9, m0          ; P2
    mova                   m10, m4          ; P1
    movhlps                m11, m4          ; P0
    mova                   m12, m2          ; Q0
    movhlps                m13, m2          ; Q1
    mova                   m14, m6          ; Q2
    movhlps                m15, m6          ; Q3
%if %2 == 8
    DEFINE_8PX_STACK
    movq                 [SP3], m8
    movq                 [SP2], m9
    movq                 [SQ2], m14
    movq                 [SQ3], m15
%endif
%endif
%else ; %1 == v
    movq                    m8, [P3]
    movq                    m9, [P2]
    movq                   m10, [P1]
    movq                   m11, [P0]
    movq                   m12, [Q0]
    movq                   m13, [Q1]
    movq                   m14, [Q2]
    movq                   m15, [Q3]
%endif

%ifidn %1, h
    %define LP7 SP7
    %define LP6 SP6
    %define LP5 SP5
    %define LP4 SP4
    %define LP3 SP3
    %define LP2 SP2
    %define LP1 SP1
    %define LP0 SP0
    %define LQ0 SQ0
    %define LQ1 SQ1
    %define LQ2 SQ2
    %define LQ3 SQ3
    %define LQ4 SQ4
    %define LQ5 SQ5
    %define LQ6 SQ6
    %define LQ7 SQ7
%else
    %define LP7 P7
    %define LP6 P6
    %define LP5 P5
    %define LP4 P4
    %define LP3 P3
    %define LP2 P2
    %define LP1 P1
    %define LP0 P0
    %define LQ0 Q0
    %define LQ1 Q1
    %define LQ2 Q2
    %define LQ3 Q3
    %define LQ4 Q4
    %define LQ5 Q5
    %define LQ6 Q6
    %define LQ7 Q7
%endif

    ; calc fm mask
%if cpuflag(avx2)
    movd                    m2, Id
    movd                    m3, Ed
    vpbroadcastb            m2, m2
    vpbroadcastb            m3, m3
%elif cpuflag(ssse3)
    pxor                    m0, m0
    SPLATB_REG              m2, I, m0
    SPLATB_REG              m3, E, m0
%else
    SPLATB_REG              m2, I, m0
    SPLATB_REG              m3, E, m0
%endif
    mova                    m0, [pb_80]
    pxor                    m2, m0
    pxor                    m3, m0

    MINMAX                  m5, m1, m10, m6, m8         ; max/min(p3,p1)
    ABSDIFF_MAX             m5, m1, m9,  pmaxub, m6     ; max(|p3-p2|,|p2-p1|)
    ABSSUB                  m1, m10, m11, m7            ; |p1-p0|
    ABSSUB                  m4, m12, m13, m7            ; |q1-q0|
    pmaxub                  m4, m1
    MINMAX                  m1, m6, m15, m7, m13        ; max/min(q1,q3)
    pmaxub                  m5, m4
    ABSDIFF_MAX             m1, m6, m14, pmaxub, m7, m5
    pxor                    m5, m0
    pcmpgtb                 m5, m2
    ABSSUB                  m1, m11, m12, m7            ; |p0-q0|
    paddusb                 m1, m1                      ; |p0-q0|*2
    ABSSUB                  m2, m10, m13, m7            ; |p1-q1|
    pand                    m2, [pb_fe]
    psrlq                   m2, 1                       ; |p1-q1|/2
    paddusb                 m1, m2
    pxor                    m1, m0
    pcmpgtb                 m1, m3
    por                     m1, m5
    SWAP                     1, 3
    pxor                    m3, [pb_ff]                 ; m3 = fm

    ; calc flat8in (if > 4) and hev
%if %2 > 4
    MINMAX                  m2, m1, m9, m5, m8          ; max/min(p2,p3)
    mova                    m6, [pb_82]
%if cpuflag(avx2)
    movd                    m7, Hd
    vpbroadcastb            m7, m7
%else
%if cpuflag(ssse3)
    pxor                    m5, m5
%endif
    movd                    m7, Hd
    %if cpuflag(ssse3)
    pshufb                  m7, m5
    %else
    punpcklbw               m7, m7
    SPLATW                  m7, m7, 0
    %endif
%endif
    ABSDIFF_MAX             m2, m1, m11, por, m5
    pxor                    m7, m0
    por                     m2, m4
    pxor                    m4, m0
    pcmpgtb                 m4, m7                      ; hev
    MINMAX                  m7, m1, m15, m5, m14
    ABSDIFF_MAX             m7, m1, m12, por, m5, m2
    pxor                    m2, m0
%if %2 == 16
%if avx_enabled
    pcmpgtb                 m5, m6, m2
    SWAP                     2, 5
%else
    mova                    m5, m6
    pcmpgtb                 m5, m2
    SWAP                     2, 5
%endif
%else
    pcmpgtb                 m6, m2
    SWAP                     2, 6
%endif
%else ; %2 == 4
%if cpuflag(avx2)
    movd                    m7, Hd
    vpbroadcastb            m7, m7
%else
    movd                    m7, Hd
    %if cpuflag(ssse3)
    pxor                    m5, m5
    pshufb                  m7, m5
    %else
    punpcklbw               m7, m7
    SPLATW                  m7, m7, 0
    %endif
%endif
    pxor                    m4, m0
    pxor                    m7, m0
    pcmpgtb                 m4, m7                      ; hev
%endif
    SWAP                     0, 4                       ; m0=hev, m4=pb_80

%if %2 == 16
    ; flat8out mask
    movq                    m7, [LP7]
    movq                    m5, [LP6]
    MINMAX                  m1, m7, m5, "", m7
    movq                    m5, [LP5]
    MINMAX                  m1, m7, m5, ""
    movq                    m5, [LP4]
    MINMAX                  m1, m7, m5, ""
    ABSDIFF_MAX             m1, m7, m11, por, m5
    movq                    m7, [LQ4]
    movq                    m5, [LQ5]
    MINMAX                  m5, m7, m5, "", m7
    movq                    m8, [LQ6]                   ; clobbers m8 (LP3 has P3)
    MINMAX                  m5, m7, m8, ""
    movq                    m8, [LQ7]
    MINMAX                  m5, m7, m8, ""
    ABSDIFF_MAX             m5, m7, m12, por, m8, m1
    pxor                    m1, m4
    pcmpgtb                 m6, m1                      ; flat8out
    mova                    m8, m6                      ; save flat8out in m8
%endif

    ; filter2_4
    pxor                    m5, m4, m10
    pxor                    m7, m4, m13
    pxor                    m6, m4, m12
    psubsb                  m5, m7
    pxor                    m7, m4, m11
    pand                    m5, m0
    psubsb                  m6, m7
    paddsb                  m5, m6
    paddsb                  m5, m6
    paddsb                  m5, m6
%if %2 > 4
    pandn                   m7, m2, m3
    pand                    m5, m7
%else
    pand                    m5, m3
%endif
    paddsb                  m6, m5, [pb_4]
    paddsb                  m5, [pb_3]
    SRSHIFT3B_2X            m6, m5, m7
    pandn                   m0, m6
    ADD_SUB_CLIP             5, 6, m11, m12, 5, 6, m4, 7
%if %2 != 4
    movq                 [LQ0], m6
    movq                 [LP0], m5
%elifidn %1, v
    movq                 [LQ0], m6
    movq                 [LP0], m5
%endif
    pxor                    m0, m4
    pxor                    m7, m7
    pavgb                   m0, m7
    psubb                   m0, [pb_40]
%if %2 == 4
    SWAP                     1, 5                       ; m1 = p0'
    SWAP                     2, 6                       ; m2 = q0'
%endif
    ADD_SUB_CLIP             6, 7, m10, m13, 0, 0, m4, 5
%if %2 != 4
    movq                 [LP1], m6
    movq                 [LQ1], m7
%elifidn %1, v
    movq                 [LP1], m6
    movq                 [LQ1], m7
%endif

    ; filter6 (8 pixels = 8 words = ONE XMM register!)
%if %2 > 4
%if %2 == 16
    pand                    m2, m3                      ; fm & in
    pandn                   m3, m8, m2                  ; f6_mask
    pand                    m2, m8                      ; f14_mask
    movq                    m8, [LP3]
    movq                    m9, [LP2]
    movq                   m14, [LQ2]
    movq                   m15, [LQ3]
%else
    pand                    m3, m2                      ; f6_mask
%endif
    pxor                    m0, m0                      ; zero for sse2 unpack
    mova                    m4, m9                      ; orig P2
    mova                    m5, m14                     ; orig Q2
    UNPACK_8B_TO_W          m8, m8,  m0                 ; p3
    UNPACK_8B_TO_W          m9, m9,  m0                 ; p2
    UNPACK_8B_TO_W         m10, m10, m0                 ; p1
    UNPACK_8B_TO_W         m11, m11, m0                 ; p0
    UNPACK_8B_TO_W         m12, m12, m0                 ; q0
    UNPACK_8B_TO_W         m13, m13, m0                 ; q1
    UNPACK_8B_TO_W         m14, m14, m0                 ; q2
    UNPACK_8B_TO_W         m15, m15, m0                 ; q3
%if %2 == 16
    mova      [rsp+%%uoff+0*16], m8
    mova      [rsp+%%uoff+1*16], m9
    mova      [rsp+%%uoff+2*16], m10
    mova      [rsp+%%uoff+3*16], m11
    mova      [rsp+%%uoff+4*16], m12
    mova      [rsp+%%uoff+5*16], m13
    mova      [rsp+%%uoff+6*16], m14
    mova      [rsp+%%uoff+7*16], m15
%endif
    psllw                   m0, m8, 2                   ; 4*p3
    paddw                   m1, m9, m9                  ; 2*p2
    psubw                   m0, m8                      ; 3*p3
    paddw                   m0, m1
    paddw                   m0, m10
    paddw                   m0, m11
    paddw                   m0, m12
    paddw                   m0, [pw_4]
    FILTER_8PX_PACK_STORE    0, 3, [LP2], m4, 3, 6, 7
    FILTER_8PX_STEP          0, m8,  m9,  m10, m13, 3, [LP1], "", 3, 6, 7
    FILTER_8PX_STEP          0, m8,  m10, m11, m14, 3, [LP0], "", 3, 6, 7
    FILTER_8PX_STEP          0, m8,  m11, m12, m15, 3, [LQ0], "", 3, 6, 7
    FILTER_8PX_STEP          0, m9,  m12, m13, m15, 3, [LQ1], "", 3, 6, 7
    FILTER_8PX_STEP          0, m10, m13, m14, m15, 3, [LQ2], m5, 3, 6, 7
%endif

    ; filter14 (8 pixels = 8 words = ONE XMM register!)
%if %2 == 16
    pxor                   m14, m14                     ; zero for sse2 unpack
    movq                    m4, [LP7]
    movq                    m5, [LP6]
    movq                    m6, [LP5]
    movq                    m7, [LP4]
    mova                    m3, m5                      ; orig P6
    UNPACK_8B_TO_W          m4, m4, m14                 ; p7
    UNPACK_8B_TO_W          m5, m5, m14                 ; p6
    UNPACK_8B_TO_W          m6, m6, m14                 ; p5
    UNPACK_8B_TO_W          m7, m7, m14                 ; p4
    psllw                   m0, m4, 3                   ; 8*p7
    paddw                   m1, m5, m5                  ; 2*p6
    psubw                   m0, m4                      ; 7*p7
    paddw                   m0, m1
    paddw                   m0, m6
    paddw                   m0, m7
    paddw                   m0, [rsp+%%uoff+0*16]
    paddw                   m0, [rsp+%%uoff+1*16]
    paddw                   m0, [rsp+%%uoff+2*16]
    paddw                   m0, [rsp+%%uoff+3*16]
    paddw                   m0, [rsp+%%uoff+4*16]
    paddw                   m0, [pw_8]
    FILTER_8PX_PACK_STORE    0, 4, [LP6], m3, 2, 12, 13
    FILTER_8PX_STEP          0, m4, m5, m6, [rsp+%%uoff+5*16], 4, [LP5], "", 2, 12, 13
    FILTER_8PX_STEP          0, m4, m6, m7, [rsp+%%uoff+6*16], 4, [LP4], "", 2, 12, 13
    FILTER_8PX_STEP          0, m4, m7, [rsp+%%uoff+0*16], [rsp+%%uoff+7*16], 4, [LP3], "", 2, 12, 13
    movq                    m8, [LQ4]
    UNPACK_8B_TO_W          m8, m8, m14
    FILTER_8PX_STEP          0, m4, [rsp+%%uoff+0*16], [rsp+%%uoff+1*16], m8,  4, [LP2], "", 2, 12, 13
    movq                    m9, [LQ5]
    UNPACK_8B_TO_W          m9, m9, m14
    FILTER_8PX_STEP          0, m4, [rsp+%%uoff+1*16], [rsp+%%uoff+2*16], m9,  4, [LP1], "", 2, 12, 13
    movq                   m10, [LQ6]
    UNPACK_8B_TO_W         m10, m10, m14
    FILTER_8PX_STEP          0, m4, [rsp+%%uoff+2*16], [rsp+%%uoff+3*16], m10, 4, [LP0], "", 2, 12, 13
    movq                   m11, [LQ7]
    UNPACK_8B_TO_W         m11, m11, m14
    FILTER_8PX_STEP          0, m4, [rsp+%%uoff+3*16], [rsp+%%uoff+4*16], m11, 4, [LQ0], "", 2, 12, 13
    FILTER_8PX_STEP          0, m5, [rsp+%%uoff+4*16], [rsp+%%uoff+5*16], m11, 4, [LQ1], "", 2, 12, 13
    FILTER_8PX_STEP          0, m6, [rsp+%%uoff+5*16], [rsp+%%uoff+6*16], m11, 4, [LQ2], "", 2, 12, 13
    FILTER_8PX_STEP          0, m7, [rsp+%%uoff+6*16], [rsp+%%uoff+7*16], m11, 4, [LQ3], "", 2, 12, 13
    FILTER_8PX_STEP          0, [rsp+%%uoff+0*16], [rsp+%%uoff+7*16], m8,  m11, 4, [LQ4], "", 2, 12, 13
    FILTER_8PX_STEP          0, [rsp+%%uoff+1*16], m8,                m9,  m11, 4, [LQ5], "", 2, 12, 13
    FILTER_8PX_STEP          0, [rsp+%%uoff+2*16], m9,                m10, m11, 4, [LQ6], "", 2, 12, 13
%endif

    ; Horizontal store-back transpose
%ifidn %1, h
%if %2 == 16
    movq                    m0, [SP7]
    movq                    m1, [SP6]
    movq                    m2, [SP5]
    movq                    m3, [SP4]
    movq                    m4, [SP3]
    movq                    m5, [SP2]
    movq                    m6, [SP1]
    movq                    m7, [SP0]
    movhps                  m0, [SQ0]
    movhps                  m1, [SQ1]
    movhps                  m2, [SQ2]
    movhps                  m3, [SQ3]
    movhps                  m4, [SQ4]
    movhps                  m5, [SQ5]
    movhps                  m6, [SQ6]
    movhps                  m7, [SQ7]
    SBUTTERFLY              bw, 0, 1, 8
    SBUTTERFLY              bw, 2, 3, 8
    SBUTTERFLY              bw, 4, 5, 8
    SBUTTERFLY              bw, 6, 7, 8
    SBUTTERFLY              wd, 0, 2, 8
    SBUTTERFLY              wd, 1, 3, 8
    SBUTTERFLY              wd, 4, 6, 8
    SBUTTERFLY              wd, 5, 7, 8
    SBUTTERFLY              dq, 0, 4, 8
    SBUTTERFLY              dq, 1, 5, 8
    SBUTTERFLY              dq, 2, 6, 8
    SBUTTERFLY              dq, 3, 7, 8
    SBUTTERFLY             qdq, 0, 1, 8
    SBUTTERFLY             qdq, 4, 5, 8
    SBUTTERFLY             qdq, 2, 3, 8
    SBUTTERFLY             qdq, 6, 7, 8
    DEFINE_REAL_P7_TO_Q7
    movu                  [P7], m0
    movu                  [P6], m1
    movu                  [P5], m4
    movu                  [P4], m5
    movu                  [P3], m2
    movu                  [P2], m3
    movu                  [P1], m6
    movu                  [P0], m7
%elif %2 == 4
    SWAP                     0, 6                       ; m0 = p1'
    SWAP                     3, 7                       ; m3 = q1'
    DEFINE_REAL_P7_TO_Q7     2
    punpcklbw               m0, m1                      ; p1_0 p0_0 ... p1_7 p0_7
    punpcklbw               m2, m3                      ; q0_0 q1_0 ... q0_7 q1_7
    SBUTTERFLY              wd, 0, 2, 4                 ; m0=rows 0..3, m2=rows 4..7
%if cpuflag(avx)
    movd                  [P7], m0
    pextrd                [P6], m0, 1
    pextrd                [P5], m0, 2
    pextrd                [P4], m0, 3
    movd                  [P3], m2
    pextrd                [P2], m2, 1
    pextrd                [P1], m2, 2
    pextrd                [P0], m2, 3
%else
    movd                  [P7], m0
    movd                  [P3], m2
    psrldq                  m0, 4
    psrldq                  m2, 4
    movd                  [P6], m0
    movd                  [P2], m2
    psrldq                  m0, 4
    psrldq                  m2, 4
    movd                  [P5], m0
    movd                  [P1], m2
    psrldq                  m0, 4
    psrldq                  m2, 4
    movd                  [P4], m0
    movd                  [P0], m2
%endif
%else ; %2 == 8
    movq                    m0, [SP3]
    movq                    m1, [SP2]
    movq                    m2, [SP1]
    movq                    m3, [SP0]
    movq                    m4, [SQ0]
    movq                    m5, [SQ1]
    movq                    m6, [SQ2]
    movq                    m7, [SQ3]
    punpcklbw               m0, m1
    punpcklbw               m2, m3
    punpcklbw               m4, m5
    punpcklbw               m6, m7
    SBUTTERFLY              wd, 0, 2, 8
    SBUTTERFLY              wd, 4, 6, 8
    SBUTTERFLY              dq, 0, 4, 8
    SBUTTERFLY              dq, 2, 6, 8
    DEFINE_REAL_P7_TO_Q7
    movq                  [P7], m0
    movhps                [P6], m0
    movq                  [P5], m4
    movhps                [P4], m4
    movq                  [P3], m2
    movhps                [P2], m2
    movq                  [P1], m6
    movhps                [P0], m6
%endif
%endif
    RET
%endmacro

%macro LPF_8_XMM_SET 1 ; opt
INIT_XMM %1
LOOPFILTER_8_XMM v,  4
LOOPFILTER_8_XMM h,  4
LOOPFILTER_8_XMM v,  8
LOOPFILTER_8_XMM h,  8
LOOPFILTER_8_XMM v, 16
LOOPFILTER_8_XMM h, 16
%endmacro

LPF_8_XMM_SET sse2
LPF_8_XMM_SET avx
%if HAVE_AVX2_EXTERNAL
LPF_8_XMM_SET avx2
%endif

%endif ; ARCH_X86_64
