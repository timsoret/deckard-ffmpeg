;******************************************************************************
;* Opus SIMD functions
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
%if HAVE_AVX512_EXTERNAL
pd_z_3_11:  dd 0, 0, 0, 0, 3, 3, 3, 3, 0, 0, 0, 0, 11, 11, 11, 11
pd_z_7:     times 16 dd 7
pd_z_15:    times 16 dd 15
%endif
pd_3:       times 8  dd 3
pd_7:       times 8  dd 7
pd_hi_mask: times 4  dd 0
            times 4  dd -1

SECTION .text

INIT_XMM fma3
%if UNIX64
cglobal opus_deemphasis, 4, 4, 8, out, in, weights, len
%else
cglobal opus_deemphasis, 5, 5, 8, out, in, coeff, weights, len
%endif
%if ARCH_X86_32
    VBROADCASTSS m0, coeffm
%elif WIN64
    shufps m0, m2, m2, 0
%else
    shufps m0, m0, 0
%endif

    movups m4, [weightsq]
    VBROADCASTSS m5, m4
    shufps m6, m4, m4, q1111
    shufps m7, m4, m4, q3333         ; c^4

.loop:
    movups  m1, [inq]                ; x0, x1, x2, x3
    pslldq  m2, m1, 4                ;  0, x0, x1, x2
    fmaddps m1, m2, m5, m1           ; x0, x1+c*x0, x2+c*x1, x3+c*x2
    pslldq  m2, m1, 8                ;  0,  0, x0, x1+c*x0
    fmaddps m1, m2, m6, m1           ; p0, p1, p2, p3
    shufps  m3, m1, m1, q3333        ; bcast(p3)
    fmaddps m1, m0, m4, m1           ; y0, y1, y2, y3
    fmaddps m0, m0, m7, m3           ; new state = s*c^4 + p3
    movups [outq], m1

    add inq,  mmsize
    add outq, mmsize
    sub lend, mmsize >> 2
    jg .loop

%if ARCH_X86_64 == 0
    movss r0m, m0
    fld dword r0m
%endif
    RET

%if ARCH_X86_64 && HAVE_AVX2_EXTERNAL
INIT_YMM avx2
%if UNIX64
cglobal opus_deemphasis, 4, 4, 10, out, in, weights, len
    vbroadcastss m0, xm0
%else
cglobal opus_deemphasis, 5, 5, 10, out, in, coeff, weights, len
    vbroadcastss m0, xm2
%endif
    vmovups      xm6, [weightsq]         ; c, c^2, c^3, c^4
    vbroadcastss m3,  [weightsq + 0]     ; c
    vbroadcastss m4,  [weightsq + 4]     ; c^2
    vbroadcastss xm7, [weightsq + 12]    ; c^4
    vmulps       xm5, xm6, xm7           ; c^5, c^6, c^7, c^8
    vinsertf128  m6,  m6, xm5, 1         ; w8 = [c..c^4 | c^5..c^8]
    vxorps       xm5, xm5, xm5
    vinsertf128  m5,  m5, xm6, 1         ; w_hi = [0,0,0,0 | c..c^4]
    vmulss       xm7, xm7, xm7           ; c^8
    vbroadcastss m7,  xm7                ; bcast(c^8)
    mova         m8,  [pd_3]
    mova         m9,  [pd_7]

    sub lend, 8
    jl .tail
    align 16
.loop:
    movu         m1, [inq]
    vpslldq      m2, m1, 4
    vfmadd231ps  m1, m2, m3
    vpslldq      m2, m1, 8
    vfmadd231ps  m1, m2, m4
    vpermps      m2, m8, m1
    vandps       m2, m2, [pd_hi_mask]
    vfmadd231ps  m1, m2, m5
    vpermps      m2, m9, m1
    vfmadd231ps  m1, m0, m6
    vfmadd213ps  m0, m7, m2
    movu     [outq], m1

    add inq,  32
    add outq, 32
    sub lend, 8
    jge .loop

.tail:
    add lend, 8
    jz .done
    vmovups      xm1, [inq]
    vpslldq      xm2, xm1, 4
    vfmadd231ps  xm1, xm2, xm3
    vpslldq      xm2, xm1, 8
    vfmadd231ps  xm1, xm2, xm4
    vfmadd231ps  xm1, xm0, xm6
    vmovups   [outq], xm1
    vshufps      xm0, xm1, xm1, q3333
.done:
    RET
%endif

%if ARCH_X86_64 && HAVE_AVX512_EXTERNAL
INIT_ZMM avx512
%if UNIX64
cglobal opus_deemphasis, 4, 5, 12, out, in, weights, len, tmp
    vbroadcastss m0, xmm0
%else
cglobal opus_deemphasis, 5, 6, 12, out, in, coeff, weights, len, tmp
    vbroadcastss m0, xmm2
%endif
    vmovups      xm6, [weightsq]         ; c..c^4
    vbroadcastss m3,  [weightsq + 0]     ; c
    vbroadcastss m4,  [weightsq + 4]     ; c^2
    vbroadcastss xm7, [weightsq + 12]    ; c^4
    vmulps       xm5, xm6, xm7           ; c^5..c^8
    vinsertf128  ym6, ym6, xm5, 1        ; c..c^8
    vmulps       xm8, xm7, xm7           ; c^8
    vbroadcastss ym8, xm8                ; bcast(c^8)
    vmulps       ym5, ym6, ym8           ; c^9..c^16
    vinsertf32x8 m6,  m6, ym5, 1         ; w16 = [c..c^16]
    vxorps       xm5, xm5, xm5
    vinsertf128  ym5, ym5, xm6, 1        ; [0..0, c..c^4]
    vinsertf32x8 m5,  m5, ym5, 1         ; w_4 = [0..0, c..c^4, 0..0, c..c^4]
    vxorps       ym7, ym7, ym7
    vinsertf32x8 m7,  m7, ym6, 1         ; w_8hi = [0..0 | c..c^8]
    vmulss       xm8, xm8, xm8           ; c^16
    vbroadcastss m8,  xm8                ; bcast(c^16)
    mova         m9,  [pd_z_3_11]
    mova         m10, [pd_z_7]
    mova         m11, [pd_z_15]
    mov          tmpd, 0xf0f0
    kmovw        k1,   tmpd
    mov          tmpd, 0xff00
    kmovw        k2,   tmpd

    sub lend, 16
    jl .tail
    align 16
.loop:
    movu         m1, [inq]
    vpslldq      m2, m1, 4
    vfmadd231ps  m1, m2, m3
    vpslldq      m2, m1, 8
    vfmadd231ps  m1, m2, m4
    vpermps      m2{k1}{z}, m9, m1
    vfmadd231ps  m1, m2, m5
    vpermps      m2{k2}{z}, m10, m1
    vfmadd231ps  m1, m2, m7
    vpermps      m2, m11, m1
    vfmadd231ps  m1, m0, m6
    vfmadd213ps  m0, m8, m2
    movu     [outq], m1

    add inq,  64
    add outq, 64
    sub lend, 16
    jge .loop

.tail:
    add lend, 16
    jz .done
.tail_loop:
    vmovups      xm1, [inq]
    vpslldq      xm2, xm1, 4
    vfmadd231ps  xm1, xm2, xm3
    vpslldq      xm2, xm1, 8
    vfmadd231ps  xm1, xm2, xm4
    vfmadd231ps  xm1, xm0, xm6
    vmovups   [outq], xm1
    vshufps      xm0, xm1, xm1, q3333
    add inq,  16
    add outq, 16
    sub lend, 4
    jg .tail_loop
.done:
    vmovss       xmm0, xm0, xm0
    RET
%endif

INIT_YMM fma3
%if ARCH_X86_64
cglobal opus_postfilter, 4, 4, 12, data, period, gains, len
%else
cglobal opus_postfilter, 4, 4, 7, data, period, gains, len
%endif
    VBROADCASTSS m0, [gainsq + 0]
    VBROADCASTSS m1, [gainsq + 4]
    VBROADCASTSS m2, [gainsq + 8]

%if ARCH_X86_64
    cmp periodd, 15
    je .period15
%endif
    cmp periodd, 18
    jl .small_period

    shl periodd, 2
    add periodq, 8
    neg periodq

    sub lend, 8
    jl .tail
    align 16
.loop:
    movu        m3, [dataq + periodq +  0]  ; x4
    movu        m5, [dataq + periodq +  8]  ; x2
    movu        m6, [dataq + periodq + 16]  ; x0
    vshufps     m4, m3, m5, 0x99            ; x3
    vaddps      m3, m3, m6                  ; x4 + x0
    vshufps     m6, m5, m6, 0x99            ; x1
    vaddps      m4, m4, m6                  ; x3 + x1
    vfmadd213ps m5, m0, [dataq]             ; data + g0 * x2
    vfmadd231ps m5, m4, m1                  ; + g1 * (x3 + x1)
    vfmadd231ps m5, m3, m2                  ; + g2 * (x4 + x0)
    movu   [dataq], m5

    add dataq, 32
    sub lend,  8
    jge .loop

.tail:
    add lend, 8
    jz .done
    movu        xm3, [dataq + periodq +  0]
    movu        xm5, [dataq + periodq +  8]
    movu        xm6, [dataq + periodq + 16]
    vshufps     xm4, xm3, xm5, 0x99
    vaddps      xm3, xm3, xm6
    vshufps     xm6, xm5, xm6, 0x99
    vaddps      xm4, xm4, xm6
    vfmadd213ps xm5, xm0, [dataq]
    vfmadd231ps xm5, xm4, xm1
    vfmadd231ps xm5, xm3, xm2
    movu    [dataq], xm5
.done:
    RET

%if ARCH_X86_64
.period15:
    vmovss      xm7,  [dataq - 68]
    vshufps     xm7,  xm7, xm7, 0           ; lane 3 = data[-17]
    movu        xm8,  [dataq - 64]          ; data[-16..-13]
    movu        xm9,  [dataq - 48]          ; data[-12..-9]
    movu        xm10, [dataq - 32]          ; data[-8..-5]
    movu        xm11, [dataq - 16]          ; data[-4..-1]
    align 16
.loop15:
    vpalignr    xm3,  xm8, xm7, 12          ; x4 = [-17..-14]
    vpalignr    xm5,  xm9, xm8,  4          ; x2 = [-15..-12]
    vpalignr    xm4,  xm9, xm8,  8          ; x1 = [-14..-11]
    vpalignr    xm6,  xm9, xm8, 12          ; x0 = [-13..-10]
    vaddps      xm3,  xm3, xm6              ; x4 + x0
    vaddps      xm4,  xm4, xm8              ; x1 + x3
    vfmadd213ps xm5,  xm0, [dataq]
    vfmadd231ps xm5,  xm4, xm1
    vfmadd231ps xm5,  xm3, xm2
    movu    [dataq],  xm5
    vmovaps     xm7,  xm8
    vmovaps     xm8,  xm9
    vmovaps     xm9,  xm10
    vmovaps     xm10, xm11
    vmovaps     xm11, xm5

    add dataq, 16
    sub lend,  4
    jg .loop15
    RET
%endif

.small_period:
    shl periodd, 2
    add periodq, 8
    neg periodq
    align 16
.loop_small:
    movu        xm3, [dataq + periodq +  0]
    movu        xm5, [dataq + periodq +  8]
    movu        xm6, [dataq + periodq + 16]
    vshufps     xm4, xm3, xm5, 0x99
    vaddps      xm3, xm3, xm6
    vshufps     xm6, xm5, xm6, 0x99
    vaddps      xm4, xm4, xm6
    vfmadd213ps xm5, xm0, [dataq]
    vfmadd231ps xm5, xm4, xm1
    vfmadd231ps xm5, xm3, xm2
    movu    [dataq], xm5

    add dataq, 16
    sub lend,  4
    jg .loop_small
    RET
