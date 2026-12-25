;******************************************************************************
;* Copyright (c) 2012 Michael Niedermayer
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
dw1:      times 8  dd 1
w1:       times 16 dw 1
dw_16384: times 8  dd 16384
w_16384:  times 16 dw 16384

SECTION .text

%macro MIX2_FLT 1
cglobal mix_2_1_%1_float, 7, 7, 6, out, in1, in2, coeffp, index1, index2, len
%ifidn %1, a
    test in1q, mmsize-1
        jne mix_2_1_float_u_int %+ SUFFIX
    test in2q, mmsize-1
        jne mix_2_1_float_u_int %+ SUFFIX
    test outq, mmsize-1
        jne mix_2_1_float_u_int %+ SUFFIX
%else
mix_2_1_float_u_int %+ SUFFIX:
%endif
    VBROADCASTSS m4, [coeffpq + 4*index1q]
    VBROADCASTSS m5, [coeffpq + 4*index2q]
    shl lend    , 2
    add in1q    , lenq
    add in2q    , lenq
    add outq    , lenq
    neg lenq
%if cpuflag(fma3)
    align 16
.next:
    mulps        m0, m4, [in1q + lenq         ]
    mulps        m1, m4, [in1q + lenq + mmsize]
    fmaddps      m0, m5, [in2q + lenq         ], m0
    fmaddps      m1, m5, [in2q + lenq + mmsize], m1
    mov%1  [outq + lenq         ], m0
    mov%1  [outq + lenq + mmsize], m1
    add        lenq, mmsize*2
        jl .next
    RET
%else
.next:
%ifidn %1, a
    mulps        m0, m4, [in1q + lenq         ]
    mulps        m1, m5, [in2q + lenq         ]
    mulps        m2, m4, [in1q + lenq + mmsize]
    mulps        m3, m5, [in2q + lenq + mmsize]
%else
    movu         m0, [in1q + lenq         ]
    movu         m1, [in2q + lenq         ]
    movu         m2, [in1q + lenq + mmsize]
    movu         m3, [in2q + lenq + mmsize]
    mulps        m0, m0, m4
    mulps        m1, m1, m5
    mulps        m2, m2, m4
    mulps        m3, m3, m5
%endif
    addps        m0, m0, m1
    addps        m2, m2, m3
    mov%1  [outq + lenq         ], m0
    mov%1  [outq + lenq + mmsize], m2
    add        lenq, mmsize*2
        jl .next
    RET
%endif
%endmacro

%macro MIX1_FLT 1
cglobal mix_1_1_%1_float, 5, 5, 3, out, in, coeffp, index, len
%ifidn %1, a
    test inq, mmsize-1
        jne mix_1_1_float_u_int %+ SUFFIX
    test outq, mmsize-1
        jne mix_1_1_float_u_int %+ SUFFIX
%else
mix_1_1_float_u_int %+ SUFFIX:
%endif
    VBROADCASTSS m2, [coeffpq + 4*indexq]
    shl lenq    , 2
    add inq     , lenq
    add outq    , lenq
    neg lenq
.next:
%ifidn %1, a
    mulps        m0, m2, [inq + lenq         ]
    mulps        m1, m2, [inq + lenq + mmsize]
%else
    movu         m0, [inq + lenq         ]
    movu         m1, [inq + lenq + mmsize]
    mulps        m0, m0, m2
    mulps        m1, m1, m2
%endif
    mov%1  [outq + lenq         ], m0
    mov%1  [outq + lenq + mmsize], m1
    add        lenq, mmsize*2
        jl .next
    RET
%endmacro

%macro MIX1_INT16 1
cglobal mix_1_1_%1_int16, 5, 5, 6, out, in, coeffp, index, len
%ifidn %1, a
    test inq, mmsize-1
        jne mix_1_1_int16_u_int %+ SUFFIX
    test outq, mmsize-1
        jne mix_1_1_int16_u_int %+ SUFFIX
%else
mix_1_1_int16_u_int %+ SUFFIX:
%endif
    movd   xm4, [coeffpq + 4*indexq]
%if mmsize == 32
    vpbroadcastw m5, xm4
    vpsllq  xm4, xm4, 32
    vpsrlq  xm4, xm4, 48
    mova    m0, [w1]
    vpsllw  m0, m0, xm4
    vpsrlw  m0, m0, 1
    vpunpcklwd m5, m5, m0
%else
    SPLATW m5, m4
    psllq  m4, 32
    psrlq  m4, 48
    mova   m0, [w1]
    psllw  m0, m4
    psrlw  m0, 1
    punpcklwd m5, m0
%endif
    add lenq    , lenq
    add inq     , lenq
    add outq    , lenq
    neg lenq
%if mmsize == 32
    cmp lenq, -64
    jg .tail32
%endif
.next:
    mov%1        m0, [inq + lenq         ]
    mov%1        m2, [inq + lenq + mmsize]
%if mmsize == 32
    vpunpckhwd   m1, m0, [w1]
    vpunpcklwd   m0, m0, [w1]
    vpunpckhwd   m3, m2, [w1]
    vpunpcklwd   m2, m2, [w1]
    vpmaddwd     m0, m0, m5
    vpmaddwd     m1, m1, m5
    vpmaddwd     m2, m2, m5
    vpmaddwd     m3, m3, m5
    vpsrad       m0, m0, xm4
    vpsrad       m1, m1, xm4
    vpsrad       m2, m2, xm4
    vpsrad       m3, m3, xm4
    vpackssdw    m0, m0, m1
    vpackssdw    m2, m2, m3
%else
    mova         m1, m0
    mova         m3, m2
    punpcklwd    m0, [w1]
    punpckhwd    m1, [w1]
    punpcklwd    m2, [w1]
    punpckhwd    m3, [w1]
    pmaddwd      m0, m5
    pmaddwd      m1, m5
    pmaddwd      m2, m5
    pmaddwd      m3, m5
    psrad        m0, m4
    psrad        m1, m4
    psrad        m2, m4
    psrad        m3, m4
    packssdw     m0, m1
    packssdw     m2, m3
%endif
    mov%1  [outq + lenq         ], m0
    mov%1  [outq + lenq + mmsize], m2
    add        lenq, mmsize*2
%if mmsize == 32
    cmp        lenq, -64
    jle .next
.tail32:
    test       lenq, lenq
    jge .done
    mov%1        m0, [inq + lenq]
    vpunpckhwd   m1, m0, [w1]
    vpunpcklwd   m0, m0, [w1]
    vpmaddwd     m0, m0, m5
    vpmaddwd     m1, m1, m5
    vpsrad       m0, m0, xm4
    vpsrad       m1, m1, xm4
    vpackssdw    m0, m0, m1
    mov%1  [outq + lenq], m0
.done:
%else
        jl .next
%endif
    RET
%endmacro

%macro MIX2_INT16 1
cglobal mix_2_1_%1_int16, 7, 7, 8, out, in1, in2, coeffp, index1, index2, len
%ifidn %1, a
    test in1q, mmsize-1
        jne mix_2_1_int16_u_int %+ SUFFIX
    test in2q, mmsize-1
        jne mix_2_1_int16_u_int %+ SUFFIX
    test outq, mmsize-1
        jne mix_2_1_int16_u_int %+ SUFFIX
%else
mix_2_1_int16_u_int %+ SUFFIX:
%endif
    movd   xm4, [coeffpq + 4*index1q]
    movd   xm6, [coeffpq + 4*index2q]
%if mmsize == 32
    vpbroadcastw m5, xm4
    vpbroadcastw m6, xm6
    vpsllq  xm4, xm4, 32
    vpsrlq  xm4, xm4, 48
    mova    m7, [dw1]
    vpslld  m7, m7, xm4
    vpsrld  m7, m7, 1
    vpunpcklwd m5, m5, m6
%else
    SPLATW m5, m4
    SPLATW m6, m6
    psllq  m4, 32
    psrlq  m4, 48
    mova   m7, [dw1]
    pslld  m7, m4
    psrld  m7, 1
    punpcklwd m5, m6
%endif
    add lend    , lend
    add in1q    , lenq
    add in2q    , lenq
    add outq    , lenq
    neg lenq
%if mmsize == 32
    cmp lenq, -64
    jg .tail32
%endif
.next:
    mov%1        m0, [in1q + lenq         ]
    mov%1        m2, [in2q + lenq         ]
%if mmsize == 32
    vpunpckhwd   m1, m0, m2
    vpunpcklwd   m0, m0, m2
    mov%1        m2, [in1q + lenq + mmsize]
    mov%1        m6, [in2q + lenq + mmsize]
    vpunpckhwd   m3, m2, m6
    vpunpcklwd   m2, m2, m6
    vpmaddwd     m0, m0, m5
    vpmaddwd     m1, m1, m5
    vpmaddwd     m2, m2, m5
    vpmaddwd     m3, m3, m5
    vpaddd       m0, m0, m7
    vpaddd       m1, m1, m7
    vpaddd       m2, m2, m7
    vpaddd       m3, m3, m7
    vpsrad       m0, m0, xm4
    vpsrad       m1, m1, xm4
    vpsrad       m2, m2, xm4
    vpsrad       m3, m3, xm4
    vpackssdw    m0, m0, m1
    vpackssdw    m2, m2, m3
%else
    mova         m1, m0
    punpcklwd    m0, m2
    punpckhwd    m1, m2

    mov%1        m2, [in1q + lenq + mmsize]
    mov%1        m6, [in2q + lenq + mmsize]
    mova         m3, m2
    punpcklwd    m2, m6
    punpckhwd    m3, m6

    pmaddwd      m0, m5
    pmaddwd      m1, m5
    pmaddwd      m2, m5
    pmaddwd      m3, m5
    paddd        m0, m7
    paddd        m1, m7
    paddd        m2, m7
    paddd        m3, m7
    psrad        m0, m4
    psrad        m1, m4
    psrad        m2, m4
    psrad        m3, m4
    packssdw     m0, m1
    packssdw     m2, m3
%endif
    mov%1  [outq + lenq         ], m0
    mov%1  [outq + lenq + mmsize], m2
    add        lenq, mmsize*2
%if mmsize == 32
    cmp        lenq, -64
    jle .next
.tail32:
    test       lenq, lenq
    jge .done
    mov%1        m0, [in1q + lenq]
    mov%1        m2, [in2q + lenq]
    vpunpckhwd   m1, m0, m2
    vpunpcklwd   m0, m0, m2
    vpmaddwd     m0, m0, m5
    vpmaddwd     m1, m1, m5
    vpaddd       m0, m0, m7
    vpaddd       m1, m1, m7
    vpsrad       m0, m0, xm4
    vpsrad       m1, m1, xm4
    vpackssdw    m0, m0, m1
    mov%1  [outq + lenq], m0
.done:
%else
        jl .next
%endif
    RET
%endmacro


INIT_XMM sse
MIX2_FLT u
MIX2_FLT a
MIX1_FLT u
MIX1_FLT a

INIT_XMM sse2
MIX1_INT16 u
MIX1_INT16 a
MIX2_INT16 u
MIX2_INT16 a

%if HAVE_AVX_EXTERNAL
INIT_YMM avx
MIX2_FLT u
MIX2_FLT a
MIX1_FLT u
MIX1_FLT a
%endif

%if HAVE_FMA3_EXTERNAL
INIT_YMM fma3
MIX2_FLT u
MIX2_FLT a
%endif

%if ARCH_X86_64 && HAVE_AVX512_EXTERNAL
INIT_ZMM avx512
cglobal mix_2_1_a_float, 7, 7, 6, out, in1, in2, coeffp, index1, index2, len
    vbroadcastss m4, [coeffpq + 4*index1q]
    vbroadcastss m5, [coeffpq + 4*index2q]
    shl        lend, 2
    add        in1q, lenq
    add        in2q, lenq
    add        outq, lenq
    neg        lenq
    add        lenq, mmsize
    jge .tail1
    align 16
.next2:
    vmulps       m0, m4, [in1q + lenq - mmsize]
    vmulps       m1, m4, [in1q + lenq         ]
    vfmadd231ps  m0, m5, [in2q + lenq - mmsize]
    vfmadd231ps  m1, m5, [in2q + lenq         ]
    vmovups [outq + lenq - mmsize], m0
    vmovups [outq + lenq         ], m1
    add        lenq, mmsize*2
    jl .next2
.tail1:
    test       lenq, lenq
    jnz .done
    vmulps       m0, m4, [in1q - mmsize]
    vfmadd231ps  m0, m5, [in2q - mmsize]
    vmovups [outq - mmsize], m0
.done:
    RET
%endif

%if HAVE_AVX2_EXTERNAL
INIT_YMM avx2
MIX1_INT16 u
MIX1_INT16 a
MIX2_INT16 u
MIX2_INT16 a
%endif

%if ARCH_X86_64

%macro MIX6TO2_FLT_FN 0
cglobal mix6to2_float, 4, 10, 16, out0, in0, coeffp, len, out1, in1, in2, in3, in4, in5
    test         lenq, lenq
    jle .done
    vbroadcastss  m10, [coeffpq +  8]       ; c[0][2]
    vbroadcastss  m11, [coeffpq + 12]       ; c[0][3]
    vbroadcastss  m12, [coeffpq +  0]       ; c[0][0]
    vbroadcastss  m13, [coeffpq + 16]       ; c[0][4]
    vbroadcastss  m14, [coeffpq + 28]       ; c[1][1]
    vbroadcastss  m15, [coeffpq + 44]       ; c[1][5]

    mov         out1q, [out0q + 8]
    mov         out0q, [out0q + 0]
    mov          in1q, [in0q +  8]
    mov          in2q, [in0q + 16]
    mov          in3q, [in0q + 24]
    mov          in4q, [in0q + 32]
    mov          in5q, [in0q + 40]
    mov          in0q, [in0q +  0]

    DEFINE_ARGS out0, in0, i, len, out1, in1, in2, in3, in4, in5
    shl          lenq, 2
    xor            iq, iq
    sub          lenq, mmsize*2
    jl .tail1
    align 16
.loop2:
    vmulps         m0, m10, [in2q + iq]
    vmulps         m2, m10, [in2q + iq + mmsize]
    vfmadd231ps    m0, m11, [in3q + iq]
    vfmadd231ps    m2, m11, [in3q + iq + mmsize]
    vmovaps        m1, m0
    vmovaps        m3, m2
    vfmadd231ps    m0, m12, [in0q + iq]
    vfmadd231ps    m2, m12, [in0q + iq + mmsize]
    vfmadd231ps    m1, m14, [in1q + iq]
    vfmadd231ps    m3, m14, [in1q + iq + mmsize]
    vfmadd231ps    m0, m13, [in4q + iq]
    vfmadd231ps    m2, m13, [in4q + iq + mmsize]
    vfmadd231ps    m1, m15, [in5q + iq]
    vfmadd231ps    m3, m15, [in5q + iq + mmsize]
    vmovups [out0q + iq], m0
    vmovups [out0q + iq + mmsize], m2
    vmovups [out1q + iq], m1
    vmovups [out1q + iq + mmsize], m3
    add            iq, mmsize*2
    cmp            iq, lenq
    jle .loop2

.tail1:
    add          lenq, mmsize
    cmp            iq, lenq
    jg .tail_half
    vmulps         m0, m10, [in2q + iq]
    vfmadd231ps    m0, m11, [in3q + iq]
    vmovaps        m1, m0
    vfmadd231ps    m0, m12, [in0q + iq]
    vfmadd231ps    m1, m14, [in1q + iq]
    vfmadd231ps    m0, m13, [in4q + iq]
    vfmadd231ps    m1, m15, [in5q + iq]
    vmovups [out0q + iq], m0
    vmovups [out1q + iq], m1
    add            iq, mmsize

.tail_half:
%if mmsize == 64
    add          lenq, 32
    cmp            iq, lenq
    jg .tail4
    vmulps        ym0, ym10, [in2q + iq]
    vfmadd231ps   ym0, ym11, [in3q + iq]
    vmovaps       ym1, ym0
    vfmadd231ps   ym0, ym12, [in0q + iq]
    vfmadd231ps   ym1, ym14, [in1q + iq]
    vfmadd231ps   ym0, ym13, [in4q + iq]
    vfmadd231ps   ym1, ym15, [in5q + iq]
    vmovups [out0q + iq], ym0
    vmovups [out1q + iq], ym1
    add            iq, 32
.tail4:
    add          lenq, 16
%else
    add          lenq, 16
%endif
    cmp            iq, lenq
    jg .tail_scalar
    vmulps        xm0, xm10, [in2q + iq]
    vfmadd231ps   xm0, xm11, [in3q + iq]
    vmovaps       xm1, xm0
    vfmadd231ps   xm0, xm12, [in0q + iq]
    vfmadd231ps   xm1, xm14, [in1q + iq]
    vfmadd231ps   xm0, xm13, [in4q + iq]
    vfmadd231ps   xm1, xm15, [in5q + iq]
    vmovups [out0q + iq], xm0
    vmovups [out1q + iq], xm1
    add            iq, 16

.tail_scalar:
    add          lenq, 16
    cmp            iq, lenq
    jge .done
.scalar_loop:
    vmulss        xm0, xm10, [in2q + iq]
    vfmadd231ss   xm0, xm11, [in3q + iq]
    vmovaps       xm1, xm0
    vfmadd231ss   xm0, xm12, [in0q + iq]
    vfmadd231ss   xm1, xm14, [in1q + iq]
    vfmadd231ss   xm0, xm13, [in4q + iq]
    vfmadd231ss   xm1, xm15, [in5q + iq]
    vmovss [out0q + iq], xm0
    vmovss [out1q + iq], xm1
    add            iq, 4
    cmp            iq, lenq
    jl .scalar_loop
.done:
    RET
%endmacro

%macro MIX8TO2_FLT_FN 0
cglobal mix8to2_float, 4, 12, 16, out0, in0, coeffp, len, out1, in1, in2, in3, in4, in5, in6, in7
    test         lenq, lenq
    jle .done
    vbroadcastss   m8, [coeffpq +  8]       ; c[0][2]
    vbroadcastss   m9, [coeffpq + 12]       ; c[0][3]
    vbroadcastss  m10, [coeffpq +  0]       ; c[0][0]
    vbroadcastss  m11, [coeffpq + 16]       ; c[0][4]
    vbroadcastss  m12, [coeffpq + 24]       ; c[0][6]
    vbroadcastss  m13, [coeffpq + 36]       ; c[1][1]
    vbroadcastss  m14, [coeffpq + 52]       ; c[1][5]
    vbroadcastss  m15, [coeffpq + 60]       ; c[1][7]

    mov         out1q, [out0q + 8]
    mov         out0q, [out0q + 0]
    mov          in1q, [in0q +  8]
    mov          in2q, [in0q + 16]
    mov          in3q, [in0q + 24]
    mov          in4q, [in0q + 32]
    mov          in5q, [in0q + 40]
    mov          in6q, [in0q + 48]
    mov          in7q, [in0q + 56]
    mov          in0q, [in0q +  0]

    DEFINE_ARGS out0, in0, i, len, out1, in1, in2, in3, in4, in5, in6, in7
    shl          lenq, 2
    xor            iq, iq
    sub          lenq, mmsize*2
    jl .tail1
    align 16
.loop2:
    vmulps         m0, m8,  [in2q + iq]
    vmulps         m2, m8,  [in2q + iq + mmsize]
    vfmadd231ps    m0, m9,  [in3q + iq]
    vfmadd231ps    m2, m9,  [in3q + iq + mmsize]
    vmovaps        m1, m0
    vmovaps        m3, m2
    vfmadd231ps    m0, m10, [in0q + iq]
    vfmadd231ps    m2, m10, [in0q + iq + mmsize]
    vfmadd231ps    m1, m13, [in1q + iq]
    vfmadd231ps    m3, m13, [in1q + iq + mmsize]
    vfmadd231ps    m0, m11, [in4q + iq]
    vfmadd231ps    m2, m11, [in4q + iq + mmsize]
    vfmadd231ps    m1, m14, [in5q + iq]
    vfmadd231ps    m3, m14, [in5q + iq + mmsize]
    vfmadd231ps    m0, m12, [in6q + iq]
    vfmadd231ps    m2, m12, [in6q + iq + mmsize]
    vfmadd231ps    m1, m15, [in7q + iq]
    vfmadd231ps    m3, m15, [in7q + iq + mmsize]
    vmovups [out0q + iq], m0
    vmovups [out0q + iq + mmsize], m2
    vmovups [out1q + iq], m1
    vmovups [out1q + iq + mmsize], m3
    add            iq, mmsize*2
    cmp            iq, lenq
    jle .loop2

.tail1:
    add          lenq, mmsize
    cmp            iq, lenq
    jg .tail_half
    vmulps         m0, m8,  [in2q + iq]
    vfmadd231ps    m0, m9,  [in3q + iq]
    vmovaps        m1, m0
    vfmadd231ps    m0, m10, [in0q + iq]
    vfmadd231ps    m1, m13, [in1q + iq]
    vfmadd231ps    m0, m11, [in4q + iq]
    vfmadd231ps    m1, m14, [in5q + iq]
    vfmadd231ps    m0, m12, [in6q + iq]
    vfmadd231ps    m1, m15, [in7q + iq]
    vmovups [out0q + iq], m0
    vmovups [out1q + iq], m1
    add            iq, mmsize

.tail_half:
%if mmsize == 64
    add          lenq, 32
    cmp            iq, lenq
    jg .tail4
    vmulps        ym0, ym8,  [in2q + iq]
    vfmadd231ps   ym0, ym9,  [in3q + iq]
    vmovaps       ym1, ym0
    vfmadd231ps   ym0, ym10, [in0q + iq]
    vfmadd231ps   ym1, ym13, [in1q + iq]
    vfmadd231ps   ym0, ym11, [in4q + iq]
    vfmadd231ps   ym1, ym14, [in5q + iq]
    vfmadd231ps   ym0, ym12, [in6q + iq]
    vfmadd231ps   ym1, ym15, [in7q + iq]
    vmovups [out0q + iq], ym0
    vmovups [out1q + iq], ym1
    add            iq, 32
.tail4:
    add          lenq, 16
%else
    add          lenq, 16
%endif
    cmp            iq, lenq
    jg .tail_scalar
    vmulps        xm0, xm8,  [in2q + iq]
    vfmadd231ps   xm0, xm9,  [in3q + iq]
    vmovaps       xm1, xm0
    vfmadd231ps   xm0, xm10, [in0q + iq]
    vfmadd231ps   xm1, xm13, [in1q + iq]
    vfmadd231ps   xm0, xm11, [in4q + iq]
    vfmadd231ps   xm1, xm14, [in5q + iq]
    vfmadd231ps   xm0, xm12, [in6q + iq]
    vfmadd231ps   xm1, xm15, [in7q + iq]
    vmovups [out0q + iq], xm0
    vmovups [out1q + iq], xm1
    add            iq, 16

.tail_scalar:
    add          lenq, 16
    cmp            iq, lenq
    jge .done
.scalar_loop:
    vmulss        xm0, xm8,  [in2q + iq]
    vfmadd231ss   xm0, xm9,  [in3q + iq]
    vmovaps       xm1, xm0
    vfmadd231ss   xm0, xm10, [in0q + iq]
    vfmadd231ss   xm1, xm13, [in1q + iq]
    vfmadd231ss   xm0, xm11, [in4q + iq]
    vfmadd231ss   xm1, xm14, [in5q + iq]
    vfmadd231ss   xm0, xm12, [in6q + iq]
    vfmadd231ss   xm1, xm15, [in7q + iq]
    vmovss [out0q + iq], xm0
    vmovss [out1q + iq], xm1
    add            iq, 4
    cmp            iq, lenq
    jl .scalar_loop
.done:
    RET
%endmacro

%if HAVE_FMA3_EXTERNAL
INIT_YMM fma3
MIX6TO2_FLT_FN
MIX8TO2_FLT_FN
%endif

%if HAVE_AVX512_EXTERNAL
INIT_ZMM avx512
MIX6TO2_FLT_FN
MIX8TO2_FLT_FN
%endif

%if HAVE_AVX2_EXTERNAL
INIT_YMM avx2

; Fast vpmaddwd path for s16 when all active coeffs fit in [-32767, 32767]
cglobal mix6to2_s16, 4, 13, 14, out0, in0, coeffp, len, out1, in1, in2, in3, in4, in5, i, t0, t1
    test         lenq, lenq
    jle .done
    vpbroadcastw  m10, [coeffpq +  8]       ; c[0][2]
    vpbroadcastw   m0, [coeffpq + 12]       ; c[0][3]
    vpunpcklwd    m10, m10, m0
    vpbroadcastw  m11, [coeffpq +  0]       ; c[0][0]
    vpbroadcastw   m0, [coeffpq + 16]       ; c[0][4]
    vpunpcklwd    m11, m11, m0
    vpbroadcastw  m12, [coeffpq + 28]       ; c[1][1]
    vpbroadcastw   m0, [coeffpq + 44]       ; c[1][5]
    vpunpcklwd    m12, m12, m0
    mova          m13, [dw_16384]

    mov         out1q, [out0q + 8]
    mov         out0q, [out0q + 0]
    mov          in1q, [in0q +  8]
    mov          in2q, [in0q + 16]
    mov          in3q, [in0q + 24]
    mov          in4q, [in0q + 32]
    mov          in5q, [in0q + 40]
    mov          in0q, [in0q +  0]

    add          lenq, lenq
    xor            iq, iq
    sub          lenq, 32
    jl .tail8
    align 16
.loop16:
    movu           m0, [in2q + iq]
    movu           m1, [in3q + iq]
    vpunpcklwd     m2, m0, m1
    vpunpckhwd     m1, m0, m1
    vpmaddwd       m2, m2, m10
    vpmaddwd       m1, m1, m10
    vpaddd         m2, m2, m13
    vpaddd         m1, m1, m13

    movu           m0, [in0q + iq]
    movu           m3, [in4q + iq]
    vpunpcklwd     m4, m0, m3
    vpunpckhwd     m3, m0, m3
    vpmaddwd       m4, m4, m11
    vpmaddwd       m3, m3, m11
    vpaddd         m4, m4, m2
    vpaddd         m3, m3, m1
    vpsrad         m4, m4, 15
    vpsrad         m3, m3, 15
    vpackssdw      m4, m4, m3
    movu  [out0q + iq], m4

    movu           m0, [in1q + iq]
    movu           m3, [in5q + iq]
    vpunpcklwd     m4, m0, m3
    vpunpckhwd     m3, m0, m3
    vpmaddwd       m4, m4, m12
    vpmaddwd       m3, m3, m12
    vpaddd         m4, m4, m2
    vpaddd         m3, m3, m1
    vpsrad         m4, m4, 15
    vpsrad         m3, m3, 15
    vpackssdw      m4, m4, m3
    movu  [out1q + iq], m4

    add            iq, 32
    cmp            iq, lenq
    jle .loop16

.tail8:
    add          lenq, 16
    cmp            iq, lenq
    jg .tail_scalar
    vmovdqu       xm0, [in2q + iq]
    vmovdqu       xm1, [in3q + iq]
    vpunpcklwd    xm2, xm0, xm1
    vpunpckhwd    xm1, xm0, xm1
    vpmaddwd      xm2, xm2, xm10
    vpmaddwd      xm1, xm1, xm10
    vpaddd        xm2, xm2, xm13
    vpaddd        xm1, xm1, xm13

    vmovdqu       xm0, [in0q + iq]
    vmovdqu       xm3, [in4q + iq]
    vpunpcklwd    xm4, xm0, xm3
    vpunpckhwd    xm3, xm0, xm3
    vpmaddwd      xm4, xm4, xm11
    vpmaddwd      xm3, xm3, xm11
    vpaddd        xm4, xm4, xm2
    vpaddd        xm3, xm3, xm1
    vpsrad        xm4, xm4, 15
    vpsrad        xm3, xm3, 15
    vpackssdw     xm4, xm4, xm3
    vmovdqu [out0q + iq], xm4

    vmovdqu       xm0, [in1q + iq]
    vmovdqu       xm3, [in5q + iq]
    vpunpcklwd    xm4, xm0, xm3
    vpunpckhwd    xm3, xm0, xm3
    vpmaddwd      xm4, xm4, xm12
    vpmaddwd      xm3, xm3, xm12
    vpaddd        xm4, xm4, xm2
    vpaddd        xm3, xm3, xm1
    vpsrad        xm4, xm4, 15
    vpsrad        xm3, xm3, 15
    vpackssdw     xm4, xm4, xm3
    vmovdqu [out1q + iq], xm4
    add            iq, 16

.tail_scalar:
    add          lenq, 16
    cmp            iq, lenq
    jge .done
.scalar_loop:
    movsx         t0d, word [in2q + iq]
    imul          t0d, dword [coeffpq +  8]
    movsx         t1d, word [in3q + iq]
    imul          t1d, dword [coeffpq + 12]
    lea           t0d, [t0d + t1d + 16384]

    movsx         t1d, word [in0q + iq]
    imul          t1d, dword [coeffpq +  0]
    add           t1d, t0d
    vmovd         xm0, t1d
    movsx         t1d, word [in4q + iq]
    imul          t1d, dword [coeffpq + 16]
    vmovd         xm1, t1d
    vpaddd        xm0, xm0, xm1
    vpsrad        xm0, xm0, 15
    vpackssdw     xm0, xm0, xm0
    vmovd         t1d, xm0
    mov   [out0q + iq], t1w

    movsx         t1d, word [in1q + iq]
    imul          t1d, dword [coeffpq + 28]
    add           t0d, t1d
    movsx         t1d, word [in5q + iq]
    imul          t1d, dword [coeffpq + 44]
    add           t0d, t1d
    sar           t0d, 15
    vmovd         xm0, t0d
    vpackssdw     xm0, xm0, xm0
    vmovd         t0d, xm0
    mov   [out1q + iq], t0w

    add            iq, 2
    cmp            iq, lenq
    jl .scalar_loop
.done:
    RET

; Fast vpmaddwd path for 8to2 s16 when all active coeffs fit in [-32767, 32767]
cglobal mix8to2_s16, 4, 15, 16, out0, in0, coeffp, len, out1, in1, in2, in3, in4, in5, in6, in7, i, t0, t1
    test         lenq, lenq
    jle .done
    vpbroadcastw  m10, [coeffpq +  8]       ; c[0][2]
    vpbroadcastw   m0, [coeffpq + 12]       ; c[0][3]
    vpunpcklwd    m10, m10, m0
    vpbroadcastw  m11, [coeffpq +  0]       ; c[0][0]
    vpbroadcastw   m0, [coeffpq + 16]       ; c[0][4]
    vpunpcklwd    m11, m11, m0
    vpbroadcastw  m12, [coeffpq + 36]       ; c[1][1]
    vpbroadcastw   m0, [coeffpq + 52]       ; c[1][5]
    vpunpcklwd    m12, m12, m0
    mova          m13, [w1]
    vpbroadcastw  m14, [coeffpq + 24]       ; c[0][6]
    vpunpcklwd    m14, m14, [w_16384]       ; [c[0][6], 16384]
    vpbroadcastw  m15, [coeffpq + 60]       ; c[1][7]
    vpunpcklwd    m15, m15, [w_16384]       ; [c[1][7], 16384]

    mov         out1q, [out0q + 8]
    mov         out0q, [out0q + 0]
    mov          in1q, [in0q +  8]
    mov          in2q, [in0q + 16]
    mov          in3q, [in0q + 24]
    mov          in4q, [in0q + 32]
    mov          in5q, [in0q + 40]
    mov          in6q, [in0q + 48]
    mov          in7q, [in0q + 56]
    mov          in0q, [in0q +  0]

    add          lenq, lenq
    xor            iq, iq
    sub          lenq, 32
    jl .tail8
    align 16
.loop16:
    movu           m0, [in2q + iq]
    movu           m1, [in3q + iq]
    vpunpcklwd     m2, m0, m1
    vpunpckhwd     m1, m0, m1
    vpmaddwd       m2, m2, m10
    vpmaddwd       m1, m1, m10

    movu           m0, [in0q + iq]
    movu           m3, [in4q + iq]
    vpunpcklwd     m4, m0, m3
    vpunpckhwd     m3, m0, m3
    vpmaddwd       m4, m4, m11
    vpmaddwd       m3, m3, m11
    movu           m5, [in6q + iq]
    vpunpcklwd     m6, m5, m13
    vpunpckhwd     m5, m5, m13
    vpmaddwd       m6, m6, m14
    vpmaddwd       m5, m5, m14
    vpaddd         m4, m4, m2
    vpaddd         m3, m3, m1
    vpaddd         m4, m4, m6
    vpaddd         m3, m3, m5
    vpsrad         m4, m4, 15
    vpsrad         m3, m3, 15
    vpackssdw      m4, m4, m3
    movu  [out0q + iq], m4

    movu           m0, [in1q + iq]
    movu           m3, [in5q + iq]
    vpunpcklwd     m4, m0, m3
    vpunpckhwd     m3, m0, m3
    vpmaddwd       m4, m4, m12
    vpmaddwd       m3, m3, m12
    movu           m5, [in7q + iq]
    vpunpcklwd     m6, m5, m13
    vpunpckhwd     m5, m5, m13
    vpmaddwd       m6, m6, m15
    vpmaddwd       m5, m5, m15
    vpaddd         m4, m4, m2
    vpaddd         m3, m3, m1
    vpaddd         m4, m4, m6
    vpaddd         m3, m3, m5
    vpsrad         m4, m4, 15
    vpsrad         m3, m3, 15
    vpackssdw      m4, m4, m3
    movu  [out1q + iq], m4

    add            iq, 32
    cmp            iq, lenq
    jle .loop16

.tail8:
    add          lenq, 16
    cmp            iq, lenq
    jg .tail_scalar
    vmovdqu       xm0, [in2q + iq]
    vmovdqu       xm1, [in3q + iq]
    vpunpcklwd    xm2, xm0, xm1
    vpunpckhwd    xm1, xm0, xm1
    vpmaddwd      xm2, xm2, xm10
    vpmaddwd      xm1, xm1, xm10

    vmovdqu       xm0, [in0q + iq]
    vmovdqu       xm3, [in4q + iq]
    vpunpcklwd    xm4, xm0, xm3
    vpunpckhwd    xm3, xm0, xm3
    vpmaddwd      xm4, xm4, xm11
    vpmaddwd      xm3, xm3, xm11
    vmovdqu       xm5, [in6q + iq]
    vpunpcklwd    xm6, xm5, xm13
    vpunpckhwd    xm5, xm5, xm13
    vpmaddwd      xm6, xm6, xm14
    vpmaddwd      xm5, xm5, xm14
    vpaddd        xm4, xm4, xm2
    vpaddd        xm3, xm3, xm1
    vpaddd        xm4, xm4, xm6
    vpaddd        xm3, xm3, xm5
    vpsrad        xm4, xm4, 15
    vpsrad        xm3, xm3, 15
    vpackssdw     xm4, xm4, xm3
    vmovdqu [out0q + iq], xm4

    vmovdqu       xm0, [in1q + iq]
    vmovdqu       xm3, [in5q + iq]
    vpunpcklwd    xm4, xm0, xm3
    vpunpckhwd    xm3, xm0, xm3
    vpmaddwd      xm4, xm4, xm12
    vpmaddwd      xm3, xm3, xm12
    vmovdqu       xm5, [in7q + iq]
    vpunpcklwd    xm6, xm5, xm13
    vpunpckhwd    xm5, xm5, xm13
    vpmaddwd      xm6, xm6, xm15
    vpmaddwd      xm5, xm5, xm15
    vpaddd        xm4, xm4, xm2
    vpaddd        xm3, xm3, xm1
    vpaddd        xm4, xm4, xm6
    vpaddd        xm3, xm3, xm5
    vpsrad        xm4, xm4, 15
    vpsrad        xm3, xm3, 15
    vpackssdw     xm4, xm4, xm3
    vmovdqu [out1q + iq], xm4
    add            iq, 16

.tail_scalar:
    add          lenq, 16
    cmp            iq, lenq
    jge .done
.scalar_loop:
    movsx         t0d, word [in2q + iq]
    imul          t0d, dword [coeffpq +  8]
    movsx         t1d, word [in3q + iq]
    imul          t1d, dword [coeffpq + 12]
    lea           t0d, [t0d + t1d + 16384]

    movsx         t1d, word [in0q + iq]
    imul          t1d, dword [coeffpq +  0]
    add           t1d, t0d
    vmovd         xm0, t1d
    movsx         t1d, word [in4q + iq]
    imul          t1d, dword [coeffpq + 16]
    vmovd         xm1, t1d
    vpaddd        xm0, xm0, xm1
    movsx         t1d, word [in6q + iq]
    imul          t1d, dword [coeffpq + 24]
    vmovd         xm1, t1d
    vpaddd        xm0, xm0, xm1
    vpsrad        xm0, xm0, 15
    vpackssdw     xm0, xm0, xm0
    vmovd         t1d, xm0
    mov   [out0q + iq], t1w

    movsx         t1d, word [in1q + iq]
    imul          t1d, dword [coeffpq + 36]
    add           t0d, t1d
    movsx         t1d, word [in5q + iq]
    imul          t1d, dword [coeffpq + 52]
    add           t0d, t1d
    movsx         t1d, word [in7q + iq]
    imul          t1d, dword [coeffpq + 60]
    add           t0d, t1d
    sar           t0d, 15
    vmovd         xm0, t0d
    vpackssdw     xm0, xm0, xm0
    vmovd         t0d, xm0
    mov   [out1q + iq], t0w

    add            iq, 2
    cmp            iq, lenq
    jl .scalar_loop
.done:
    RET

; General 32-bit coeff vpmulld path for mix6to2_clip_s16 (handles coeffs >= 32768)
cglobal mix6to2_clip_s16, 4, 13, 15, out0, in0, coeffp, len, out1, in1, in2, in3, in4, in5, i, t0, t1
    test         lenq, lenq
    jle .done
    vpbroadcastd   m8, [coeffpq +  8]       ; c[0][2]
    vpbroadcastd   m9, [coeffpq + 12]       ; c[0][3]
    vpbroadcastd  m10, [coeffpq +  0]       ; c[0][0]
    vpbroadcastd  m11, [coeffpq + 16]       ; c[0][4]
    vpbroadcastd  m12, [coeffpq + 28]       ; c[1][1]
    vpbroadcastd  m13, [coeffpq + 44]       ; c[1][5]
    mova          m14, [dw_16384]

    mov         out1q, [out0q + 8]
    mov         out0q, [out0q + 0]
    mov          in1q, [in0q +  8]
    mov          in2q, [in0q + 16]
    mov          in3q, [in0q + 24]
    mov          in4q, [in0q + 32]
    mov          in5q, [in0q + 40]
    mov          in0q, [in0q +  0]

    add          lenq, lenq
    xor            iq, iq
    sub          lenq, 32
    jl .tail8
    align 16
.loop16:
    vpmovsxwd      m0, [in2q + iq]
    vpmovsxwd      m1, [in2q + iq + 16]
    vpmulld        m0, m0, m8
    vpmulld        m1, m1, m8
    vpmovsxwd      m2, [in3q + iq]
    vpmovsxwd      m3, [in3q + iq + 16]
    vpmulld        m2, m2, m9
    vpmulld        m3, m3, m9
    vpaddd         m0, m0, m2
    vpaddd         m1, m1, m3
    vpaddd         m0, m0, m14
    vpaddd         m1, m1, m14

    vpmovsxwd      m2, [in0q + iq]
    vpmovsxwd      m3, [in0q + iq + 16]
    vpmulld        m2, m2, m10
    vpmulld        m3, m3, m10
    vpmovsxwd      m4, [in4q + iq]
    vpmovsxwd      m5, [in4q + iq + 16]
    vpmulld        m4, m4, m11
    vpmulld        m5, m5, m11
    vpaddd         m2, m2, m0
    vpaddd         m3, m3, m1
    vpaddd         m2, m2, m4
    vpaddd         m3, m3, m5
    vpsrad         m2, m2, 15
    vpsrad         m3, m3, 15
    vpackssdw      m2, m2, m3
    vpermq         m2, m2, 0xD8
    movu  [out0q + iq], m2

    vpmovsxwd      m2, [in1q + iq]
    vpmovsxwd      m3, [in1q + iq + 16]
    vpmulld        m2, m2, m12
    vpmulld        m3, m3, m12
    vpmovsxwd      m4, [in5q + iq]
    vpmovsxwd      m5, [in5q + iq + 16]
    vpmulld        m4, m4, m13
    vpmulld        m5, m5, m13
    vpaddd         m2, m2, m0
    vpaddd         m3, m3, m1
    vpaddd         m2, m2, m4
    vpaddd         m3, m3, m5
    vpsrad         m2, m2, 15
    vpsrad         m3, m3, 15
    vpackssdw      m2, m2, m3
    vpermq         m2, m2, 0xD8
    movu  [out1q + iq], m2

    add            iq, 32
    cmp            iq, lenq
    jle .loop16

.tail8:
    add          lenq, 16
    cmp            iq, lenq
    jg .tail_scalar
    vpmovsxwd      m0, [in2q + iq]
    vpmulld        m0, m0, m8
    vpmovsxwd      m2, [in3q + iq]
    vpmulld        m2, m2, m9
    vpaddd         m0, m0, m2
    vpaddd         m0, m0, m14

    vpmovsxwd      m2, [in0q + iq]
    vpmulld        m2, m2, m10
    vpmovsxwd      m4, [in4q + iq]
    vpmulld        m4, m4, m11
    vpaddd         m2, m2, m0
    vpaddd         m2, m2, m4
    vpsrad         m2, m2, 15
    vextracti128  xm3, m2, 1
    vpackssdw     xm2, xm2, xm3
    vmovdqu [out0q + iq], xm2

    vpmovsxwd      m2, [in1q + iq]
    vpmulld        m2, m2, m12
    vpmovsxwd      m4, [in5q + iq]
    vpmulld        m4, m4, m13
    vpaddd         m2, m2, m0
    vpaddd         m2, m2, m4
    vpsrad         m2, m2, 15
    vextracti128  xm3, m2, 1
    vpackssdw     xm2, xm2, xm3
    vmovdqu [out1q + iq], xm2
    add            iq, 16

.tail_scalar:
    add          lenq, 16
    cmp            iq, lenq
    jge .done
.scalar_loop:
    movsx         t0d, word [in2q + iq]
    imul          t0d, dword [coeffpq +  8]
    movsx         t1d, word [in3q + iq]
    imul          t1d, dword [coeffpq + 12]
    lea           t0d, [t0d + t1d + 16384]

    movsx         t1d, word [in0q + iq]
    imul          t1d, dword [coeffpq +  0]
    add           t1d, t0d
    vmovd         xm0, t1d
    movsx         t1d, word [in4q + iq]
    imul          t1d, dword [coeffpq + 16]
    vmovd         xm1, t1d
    vpaddd        xm0, xm0, xm1
    vpsrad        xm0, xm0, 15
    vpackssdw     xm0, xm0, xm0
    vmovd         t1d, xm0
    mov   [out0q + iq], t1w

    movsx         t1d, word [in1q + iq]
    imul          t1d, dword [coeffpq + 28]
    add           t0d, t1d
    movsx         t1d, word [in5q + iq]
    imul          t1d, dword [coeffpq + 44]
    add           t0d, t1d
    sar           t0d, 15
    vmovd         xm0, t0d
    vpackssdw     xm0, xm0, xm0
    vmovd         t0d, xm0
    mov   [out1q + iq], t0w

    add            iq, 2
    cmp            iq, lenq
    jl .scalar_loop
.done:
    RET

; General 32-bit coeff vpmulld path for mix8to2_clip_s16 (handles coeffs >= 32768)
cglobal mix8to2_clip_s16, 4, 15, 16, out0, in0, coeffp, len, out1, in1, in2, in3, in4, in5, in6, in7, i, t0, t1
    test         lenq, lenq
    jle .done
    vpbroadcastd   m8, [coeffpq +  8]       ; c[0][2]
    vpbroadcastd   m9, [coeffpq + 12]       ; c[0][3]
    vpbroadcastd  m10, [coeffpq +  0]       ; c[0][0]
    vpbroadcastd  m11, [coeffpq + 16]       ; c[0][4]
    vpbroadcastd  m12, [coeffpq + 24]       ; c[0][6]
    vpbroadcastd  m13, [coeffpq + 36]       ; c[1][1]
    vpbroadcastd  m14, [coeffpq + 52]       ; c[1][5]
    vpbroadcastd  m15, [coeffpq + 60]       ; c[1][7]

    mov         out1q, [out0q + 8]
    mov         out0q, [out0q + 0]
    mov          in1q, [in0q +  8]
    mov          in2q, [in0q + 16]
    mov          in3q, [in0q + 24]
    mov          in4q, [in0q + 32]
    mov          in5q, [in0q + 40]
    mov          in6q, [in0q + 48]
    mov          in7q, [in0q + 56]
    mov          in0q, [in0q +  0]

    add          lenq, lenq
    xor            iq, iq
    sub          lenq, 32
    jl .tail8
    align 16
.loop16:
    vpmovsxwd      m0, [in2q + iq]
    vpmovsxwd      m1, [in2q + iq + 16]
    vpmulld        m0, m0, m8
    vpmulld        m1, m1, m8
    vpmovsxwd      m2, [in3q + iq]
    vpmovsxwd      m3, [in3q + iq + 16]
    vpmulld        m2, m2, m9
    vpmulld        m3, m3, m9
    vpaddd         m0, m0, m2
    vpaddd         m1, m1, m3
    vpaddd         m0, m0, [dw_16384]
    vpaddd         m1, m1, [dw_16384]

    vpmovsxwd      m2, [in0q + iq]
    vpmovsxwd      m3, [in0q + iq + 16]
    vpmulld        m2, m2, m10
    vpmulld        m3, m3, m10
    vpmovsxwd      m4, [in4q + iq]
    vpmovsxwd      m5, [in4q + iq + 16]
    vpmulld        m4, m4, m11
    vpmulld        m5, m5, m11
    vpaddd         m2, m2, m0
    vpaddd         m3, m3, m1
    vpaddd         m2, m2, m4
    vpaddd         m3, m3, m5
    vpmovsxwd      m4, [in6q + iq]
    vpmovsxwd      m5, [in6q + iq + 16]
    vpmulld        m4, m4, m12
    vpmulld        m5, m5, m12
    vpaddd         m2, m2, m4
    vpaddd         m3, m3, m5
    vpsrad         m2, m2, 15
    vpsrad         m3, m3, 15
    vpackssdw      m2, m2, m3
    vpermq         m2, m2, 0xD8
    movu  [out0q + iq], m2

    vpmovsxwd      m2, [in1q + iq]
    vpmovsxwd      m3, [in1q + iq + 16]
    vpmulld        m2, m2, m13
    vpmulld        m3, m3, m13
    vpmovsxwd      m4, [in5q + iq]
    vpmovsxwd      m5, [in5q + iq + 16]
    vpmulld        m4, m4, m14
    vpmulld        m5, m5, m14
    vpaddd         m2, m2, m0
    vpaddd         m3, m3, m1
    vpaddd         m2, m2, m4
    vpaddd         m3, m3, m5
    vpmovsxwd      m4, [in7q + iq]
    vpmovsxwd      m5, [in7q + iq + 16]
    vpmulld        m4, m4, m15
    vpmulld        m5, m5, m15
    vpaddd         m2, m2, m4
    vpaddd         m3, m3, m5
    vpsrad         m2, m2, 15
    vpsrad         m3, m3, 15
    vpackssdw      m2, m2, m3
    vpermq         m2, m2, 0xD8
    movu  [out1q + iq], m2

    add            iq, 32
    cmp            iq, lenq
    jle .loop16

.tail8:
    add          lenq, 16
    cmp            iq, lenq
    jg .tail_scalar
    vpmovsxwd      m0, [in2q + iq]
    vpmulld        m0, m0, m8
    vpmovsxwd      m2, [in3q + iq]
    vpmulld        m2, m2, m9
    vpaddd         m0, m0, m2
    vpaddd         m0, m0, [dw_16384]

    vpmovsxwd      m2, [in0q + iq]
    vpmulld        m2, m2, m10
    vpmovsxwd      m4, [in4q + iq]
    vpmulld        m4, m4, m11
    vpaddd         m2, m2, m0
    vpaddd         m2, m2, m4
    vpmovsxwd      m4, [in6q + iq]
    vpmulld        m4, m4, m12
    vpaddd         m2, m2, m4
    vpsrad         m2, m2, 15
    vextracti128  xm3, m2, 1
    vpackssdw     xm2, xm2, xm3
    vmovdqu [out0q + iq], xm2

    vpmovsxwd      m2, [in1q + iq]
    vpmulld        m2, m2, m13
    vpmovsxwd      m4, [in5q + iq]
    vpmulld        m4, m4, m14
    vpaddd         m2, m2, m0
    vpaddd         m2, m2, m4
    vpmovsxwd      m4, [in7q + iq]
    vpmulld        m4, m4, m15
    vpaddd         m2, m2, m4
    vpsrad         m2, m2, 15
    vextracti128  xm3, m2, 1
    vpackssdw     xm2, xm2, xm3
    vmovdqu [out1q + iq], xm2
    add            iq, 16

.tail_scalar:
    add          lenq, 16
    cmp            iq, lenq
    jge .done
.scalar_loop:
    movsx         t0d, word [in2q + iq]
    imul          t0d, dword [coeffpq +  8]
    movsx         t1d, word [in3q + iq]
    imul          t1d, dword [coeffpq + 12]
    lea           t0d, [t0d + t1d + 16384]

    movsx         t1d, word [in0q + iq]
    imul          t1d, dword [coeffpq +  0]
    add           t1d, t0d
    vmovd         xm0, t1d
    movsx         t1d, word [in4q + iq]
    imul          t1d, dword [coeffpq + 16]
    vmovd         xm1, t1d
    vpaddd        xm0, xm0, xm1
    movsx         t1d, word [in6q + iq]
    imul          t1d, dword [coeffpq + 24]
    vmovd         xm1, t1d
    vpaddd        xm0, xm0, xm1
    vpsrad        xm0, xm0, 15
    vpackssdw     xm0, xm0, xm0
    vmovd         t1d, xm0
    mov   [out0q + iq], t1w

    movsx         t1d, word [in1q + iq]
    imul          t1d, dword [coeffpq + 36]
    add           t0d, t1d
    movsx         t1d, word [in5q + iq]
    imul          t1d, dword [coeffpq + 52]
    add           t0d, t1d
    movsx         t1d, word [in7q + iq]
    imul          t1d, dword [coeffpq + 60]
    add           t0d, t1d
    sar           t0d, 15
    vmovd         xm0, t0d
    vpackssdw     xm0, xm0, xm0
    vmovd         t0d, xm0
    mov   [out1q + iq], t0w

    add            iq, 2
    cmp            iq, lenq
    jl .scalar_loop
.done:
    RET
%endif ; HAVE_AVX2_EXTERNAL

%endif ; ARCH_X86_64
