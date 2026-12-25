;******************************************************************************
;* SIMD-optimized JPEG2000 DSP functions
;* Copyright (c) 2014 Nicolas Bertrand
;* Copyright (c) 2015 James Almer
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

pf_ict0: times 8 dd 1.402
pf_ict1: times 8 dd 0.34413
pf_ict2: times 8 dd 0.71414
pf_ict3: times 8 dd 1.772

%if ARCH_X86_64
pd_2:          times 16 dd 2
pd_128:        times 16 dd 128
pq_32768:      times 8 dq 32768
pd_i_delta:    times 16 dd 29066
pd_i_gamma:    times 16 dd 57862
pd_i_beta:     times 16 dd 3472
pd_i_alpha:    times 16 dd 38413
pd_deint_even: dd 0, 2, 4, 6, 8, 10, 12, 14, 16, 18, 20, 22, 24, 26, 28, 30
pd_deint_odd:  dd 1, 3, 5, 7, 9, 11, 13, 15, 17, 19, 21, 23, 25, 27, 29, 31
pw_sgn:        times 16 dw 0x8000
pd_32768:      times 8 dd 32768
pd_ict_i0:     times 8 dd 26345
pd_ict_i1:     times 8 dd 22553
pd_ict_i2:     times 8 dd 46802
pd_ict_i3:     times 8 dd -14942
pf_dwt_delta:  times 8 dd 0x3ee31355
pf_dwt_gamma:  times 8 dd 0x3f620676
pf_dwt_beta:   times 8 dd 0x3d5901ae
pf_dwt_alpha:  times 8 dd 0x3fcb0673
pf_dwt_khalf:  dd 0x3f1d7658
pf_dwt_x:      dd 0x3f5019c3
%endif

SECTION .text

;***********************************************************************
; ff_ict_float_<opt>(float *src0, float *src1, float *src2, int csize)
;***********************************************************************
%macro ICT_FLOAT 1
cglobal ict_float, 4, 4, %1, src0, src1, src2, csize
    shl  csized, 2
    add   src0q, csizeq
    add   src1q, csizeq
    add   src2q, csizeq
    neg  csizeq
    movaps   m6, [pf_ict0]
    movaps   m7, [pf_ict1]
    %define ICT0 m6
    %define ICT1 m7

%if ARCH_X86_64
    movaps   m8, [pf_ict2]
    %define ICT2 m8
%if cpuflag(avx)
    movaps   m3, [pf_ict3]
    %define ICT3 m3
%else
    movaps   m9, [pf_ict3]
    %define ICT3 m9
%endif

%else ; ARCH_X86_32
    %define ICT2 [pf_ict2]
%if cpuflag(avx)
    movaps   m3, [pf_ict3]
    %define ICT3 m3
%else
    %define ICT3 [pf_ict3]
%endif

%endif ; ARCH

align 16
.loop:
    movaps   m0, [src0q+csizeq]
    movaps   m1, [src1q+csizeq]
    movaps   m2, [src2q+csizeq]

%if cpuflag(fma4) || cpuflag(fma3)
%if cpuflag(fma4)
    fnmaddps  m5, m1, ICT1, m0
    fmaddps   m4, m2, ICT0, m0
%else ; fma3
    movaps    m5, m1
    movaps    m4, m2
    fnmaddps  m5, m5, ICT1, m0
    fmaddps   m4, m4, ICT0, m0
%endif
    fmaddps   m0, m1, ICT3, m0
    fnmaddps  m5, m2, ICT2, m5
%else ; non FMA
%if cpuflag(avx)
    mulps    m5, m1, ICT1
    mulps    m4, m2, ICT0
    mulps    m1, m1, ICT3
    mulps    m2, m2, ICT2
    subps    m5, m0, m5
%else ; sse
    movaps   m3, m1
    movaps   m4, m2
    movaps   m5, m0
    mulps    m3, ICT1
    mulps    m4, ICT0
    mulps    m1, ICT3
    mulps    m2, ICT2
    subps    m5, m3
%endif
    addps    m4, m4, m0
    addps    m0, m0, m1
    subps    m5, m5, m2
%endif

    movaps   [src0q+csizeq], m4
    movaps   [src2q+csizeq], m0
    movaps   [src1q+csizeq], m5
    add  csizeq, mmsize
    jl .loop
    RET
%endmacro

INIT_XMM sse
ICT_FLOAT 10
INIT_YMM avx
ICT_FLOAT 9
%if HAVE_FMA4_EXTERNAL
INIT_XMM fma4
ICT_FLOAT 9
%endif
INIT_YMM fma3
ICT_FLOAT 9

;***************************************************************************
; ff_rct_int_<opt>(int32_t *src0, int32_t *src1, int32_t *src2, int csize)
;***************************************************************************
%macro RCT_INT 0
cglobal rct_int, 4, 4, 4, src0, src1, src2, csize
    shl  csized, 2
    add   src0q, csizeq
    add   src1q, csizeq
    add   src2q, csizeq
    neg  csizeq

align 16
.loop:
    mova   m1, [src1q+csizeq]
    mova   m2, [src2q+csizeq]
    mova   m0, [src0q+csizeq]
    paddd  m3, m1, m2
    psrad  m3, 2
    psubd  m0, m3
    paddd  m1, m0
    paddd  m2, m0
    mova   [src1q+csizeq], m0
    mova   [src2q+csizeq], m1
    mova   [src0q+csizeq], m2
    add  csizeq, mmsize
    jl .loop
    RET
%endmacro

INIT_XMM sse2
RCT_INT
%if HAVE_AVX2_EXTERNAL
INIT_YMM avx2
RCT_INT

%if ARCH_X86_64

;***************************************************************************
; ff_ict_int_avx2(int32_t *src0, int32_t *src1, int32_t *src2, int csize)
;***************************************************************************
cglobal ict_int, 4, 10, 10, src0, src1, src2, csize, off, t0, t1, t2, t3, t4
    test     csized, csized
    jle      .ret
    mov      csized, csized
    xor        offq, offq
    cmp      csizeq, 8
    jl       .scalar_loop
    vmovdqa      m5, [pd_32768]
    vmovdqa      m6, [pd_ict_i0]
    vmovdqa      m7, [pd_ict_i1]
    vmovdqa      m8, [pd_ict_i2]
    vmovdqa      m9, [pd_ict_i3]

align 16
.loop:
    vmovdqu      m0, [src0q + offq]
    vmovdqu      m1, [src1q + offq]
    vmovdqu      m2, [src2q + offq]
    vpmulld      m3, m2, m6
    vpmulld      m4, m1, m7
    vpaddd       m3, m3, m5
    vpaddd       m4, m4, m5
    vpsrad       m3, m3, 16
    vpsrad       m4, m4, 16
    vpaddd       m3, m3, m2
    vpaddd       m3, m3, m0
    vpsubd       m4, m0, m4
    vmovdqu [src0q + offq], m3
    vpmulld      m3, m2, m8
    vpmulld      m2, m1, m9
    vpaddd       m3, m3, m5
    vpaddd       m2, m2, m5
    vpsrad       m3, m3, 16
    vpsrad       m2, m2, 16
    vpsubd       m4, m4, m3
    vpaddd       m1, m1, m1
    vpaddd       m2, m2, m1
    vpaddd       m2, m2, m0
    vmovdqu [src1q + offq], m4
    vmovdqu [src2q + offq], m2
    add        offq, 32
    sub      csizeq, 8
    cmp      csizeq, 8
    jge      .loop
    test     csizeq, csizeq
    jz       .ret

.scalar_loop:
    mov         t0d, [src0q + offq]
    mov         t1d, [src1q + offq]
    mov         t2d, [src2q + offq]
    ; i0 = s0 + s2 + ((26345 * s2 + 32768) >> 16)
    imul        t3d, t2d, 26345
    add         t3d, 32768
    sar         t3d, 16
    add         t3d, t2d
    add         t3d, t0d
    mov [src0q + offq], t3d
    ; i1 = s0 - ((22553 * s1 + 32768) >> 16) - ((46802 * s2 + 32768) >> 16)
    imul        t3d, t1d, 22553
    add         t3d, 32768
    sar         t3d, 16
    mov         t4d, t0d
    sub         t4d, t3d
    imul        t3d, t2d, 46802
    add         t3d, 32768
    sar         t3d, 16
    sub         t4d, t3d
    mov [src1q + offq], t4d
    ; i2 = s0 + 2 * s1 + ((-14942 * s1 + 32768) >> 16)
    imul        t3d, t1d, -14942
    add         t3d, 32768
    sar         t3d, 16
    lea         t3d, [t3q + t1q*2]
    add         t3d, t0d
    mov [src2q + offq], t3d
    add        offq, 4
    dec      csizeq
    jnz      .scalar_loop
.ret:
    RET

; Helper macro for exact 64-bit fixed-point 9/7 lifting on 8x int32 lanes.
; LIFT97_INT_VEC dst, a, b, coeff, op (psubd/paddd), add_sum (0/1)
; Uses m11 = pq_32768; clobbers m6, m7, m8, m9; preserves a, b, coeff, m11.
%macro LIFT97_INT_VEC 6
    vpmuldq      m6, %2, %4
    vpmuldq      m7, %3, %4
    vpsrlq       m8, %2, 32
    vpsrlq       m9, %3, 32
    vpaddq       m6, m6, m7
    vpaddq       m6, m6, m11
    vpsrlq       m6, m6, 16
    vpmuldq      m7, m8, %4
    vpmuldq      m8, m9, %4
    vpaddq       m7, m7, m8
    vpaddq       m7, m7, m11
    vpsllq       m7, m7, 16
    vpblendd     m6, m6, m7, 0xAA
%if %6
    vpaddd       m7, %2, %3
    v%5          %1, %1, m7
%endif
    v%5          %1, %1, m6
%endmacro

;***************************************************************************
; ff_dwt_hor_53_avx2(int32_t *data, int32_t *tmp, int len, int cas)
;***************************************************************************
cglobal dwt_hor_53, 4, 14, 8, data, tmp, len, cas, neven, nodd, ebuf, obuf, oleft, eleft, off, rem, t0, t1
    cmp        lend, 1
    jl       .ret
    jg       .len_ge2
    test       casd, casd
    jz       .ret
    sar  dword [dataq], 1
    RET

.len_ge2:
    mov        lend, lend
    mov        casd, casd
    lea      nevend, [lenq + 1]
    sub      nevend, casd
    shr      nevend, 1
    lea       noddd, [lenq + casq]
    shr       noddd, 1
    lea       ebufq, [tmpq + 32]
    lea       obufq, [nevenq + 15]
    and       obufq, ~7
    lea       obufq, [ebufq + obufq*4]

    ; Copy O = data[n_even .. len - 1] -> obuf[0 .. n_odd - 1]
    lea         t0q, [dataq + nevenq*4]
    xor        offq, offq
    mov        remq, noddq
    cmp        remq, 8
    jl       .copy_o_tail
.copy_o_vec:
    vmovdqu      m0, [t0q + offq]
    vmovdqa [obufq + offq], m0
    add        offq, 32
    sub        remq, 8
    cmp        remq, 8
    jge      .copy_o_vec
.copy_o_tail:
    test       remq, remq
    jz       .copy_o_done
.copy_o_sc:
    mov         t1d, [t0q + offq]
    mov [obufq + offq], t1d
    add        offq, 4
    dec        remq
    jnz      .copy_o_sc
.copy_o_done:
    vpxor        m0, m0, m0
    vmovdqu [obufq + noddq*4], m0
    mov         t0d, [obufq]
    mov   [obufq - 4], t0d
    mov         t0d, [obufq + noddq*4 - 4]
    mov [obufq + noddq*4], t0d

    lea      oleftq, [obufq - 4]
    test       casd, casd
    cmovnz   oleftq, obufq

    ; Step 1: ebuf[k] = data[k] - ((oleft[k] + oleft[k+1] + 2) >> 2)
    vmovdqa      m6, [pd_2]
    xor        offq, offq
    mov        remq, nevenq
    cmp        remq, 8
    jl       .step1_tail
align 16
.step1_vec:
    vmovdqu      m0, [dataq + offq]
    vmovdqu      m1, [oleftq + offq]
    vmovdqu      m2, [oleftq + offq + 4]
    vpaddd       m1, m1, m2
    vpaddd       m1, m1, m6
    vpsrad       m1, m1, 2
    vpsubd       m0, m0, m1
    vmovdqa [ebufq + offq], m0
    add        offq, 32
    sub        remq, 8
    cmp        remq, 8
    jge      .step1_vec
.step1_tail:
    test       remq, remq
    jz       .step1_done
.step1_sc:
    mov         t0d, [oleftq + offq]
    add         t0d, [oleftq + offq + 4]
    add         t0d, 2
    sar         t0d, 2
    mov         t1d, [dataq + offq]
    sub         t1d, t0d
    mov [ebufq + offq], t1d
    add        offq, 4
    dec        remq
    jnz      .step1_sc
.step1_done:
    vpxor        m0, m0, m0
    vmovdqu [ebufq + nevenq*4], m0
    mov         t0d, [ebufq]
    mov   [ebufq - 4], t0d
    mov         t0d, [ebufq + nevenq*4 - 4]
    mov [ebufq + nevenq*4], t0d

    lea      eleftq, [ebufq - 4]
    test       casd, casd
    cmovz    eleftq, ebufq

    ; Step 2: fused lift O + interleave (E, O) -> data[0 .. len - 1]
    xor        offq, offq
    mov        remq, lenq
    shr        remq, 1
    test       casd, casd
    jnz      .step2_cas1

    cmp        remq, 8
    jl       .step2_c0_tail
align 16
.step2_c0_vec:
    vmovdqa      m0, [obufq + offq]
    vmovdqu      m1, [eleftq + offq]
    vmovdqu      m2, [eleftq + offq + 4]
    vpaddd       m1, m1, m2
    vpsrad       m1, m1, 1
    vpaddd       m0, m0, m1
    vmovdqa      m3, [ebufq + offq]
    vpunpckldq   m1, m3, m0
    vpunpckhdq   m2, m3, m0
    vperm2i128   m4, m1, m2, 0x20
    vperm2i128   m5, m1, m2, 0x31
    vmovdqu [dataq],      m4
    vmovdqu [dataq + 32], m5
    add        offq, 32
    add       dataq, 64
    sub        remq, 8
    cmp        remq, 8
    jge      .step2_c0_vec
.step2_c0_tail:
    test       remq, remq
    jz       .step2_c0_odd
.step2_c0_sc:
    mov         t0d, [eleftq + offq]
    add         t0d, [eleftq + offq + 4]
    sar         t0d, 1
    add         t0d, [obufq + offq]
    mov         t1d, [ebufq + offq]
    mov     [dataq], t1d
    mov [dataq + 4], t0d
    add        offq, 4
    add       dataq, 8
    dec        remq
    jnz      .step2_c0_sc
.step2_c0_odd:
    test       lend, 1
    jz       .ret
    mov         t0d, [ebufq + offq]
    mov     [dataq], t0d
    RET

.step2_cas1:
    cmp        remq, 8
    jl       .step2_c1_tail
align 16
.step2_c1_vec:
    vmovdqa      m0, [obufq + offq]
    vmovdqu      m1, [eleftq + offq]
    vmovdqu      m2, [eleftq + offq + 4]
    vpaddd       m1, m1, m2
    vpsrad       m1, m1, 1
    vpaddd       m0, m0, m1
    vmovdqa      m3, [ebufq + offq]
    vpunpckldq   m1, m0, m3
    vpunpckhdq   m2, m0, m3
    vperm2i128   m4, m1, m2, 0x20
    vperm2i128   m5, m1, m2, 0x31
    vmovdqu [dataq],      m4
    vmovdqu [dataq + 32], m5
    add        offq, 32
    add       dataq, 64
    sub        remq, 8
    cmp        remq, 8
    jge      .step2_c1_vec
.step2_c1_tail:
    test       remq, remq
    jz       .step2_c1_odd
.step2_c1_sc:
    mov         t0d, [eleftq + offq]
    add         t0d, [eleftq + offq + 4]
    sar         t0d, 1
    add         t0d, [obufq + offq]
    mov         t1d, [ebufq + offq]
    mov     [dataq], t0d
    mov [dataq + 4], t1d
    add        offq, 4
    add       dataq, 8
    dec        remq
    jnz      .step2_c1_sc
.step2_c1_odd:
    test       lend, 1
    jz       .ret
    mov         t0d, [eleftq + offq]
    add         t0d, [eleftq + offq + 4]
    sar         t0d, 1
    add         t0d, [obufq + offq]
    mov     [dataq], t0d
.ret:
    RET

;***************************************************************************
; ff_dwt_hor_97_float_avx2(float *data, float *tmp, int len, int cas)
; Strictly IEEE-754 non-FMA (matches MSVC C baseline 0-ULP).
;***************************************************************************
cglobal dwt_hor_97_float, 4, 14, 10, data, tmp, len, cas, neven, nodd, ebuf, obuf, oleft, eleft, off, rem, t0, t1
    cmp        lend, 1
    jl       .ret
    jg       .len_ge2
    vmovss      xm0, [dataq]
    test       casd, casd
    jnz      .len1_c1
    vmulss      xm0, xm0, [pf_dwt_x]
    vmovss  [dataq], xm0
    RET
.len1_c1:
    vmulss      xm0, xm0, [pf_dwt_khalf]
    vmovss  [dataq], xm0
    RET

.len_ge2:
    mov        lend, lend
    mov        casd, casd
    lea      nevend, [lenq + 1]
    sub      nevend, casd
    shr      nevend, 1
    lea       noddd, [lenq + casq]
    shr       noddd, 1
    lea       ebufq, [tmpq + 32]
    lea       obufq, [nevenq + 15]
    and       obufq, ~7
    lea       obufq, [ebufq + obufq*4]

    ; Copy O -> obuf
    lea         t0q, [dataq + nevenq*4]
    xor        offq, offq
    mov        remq, noddq
    cmp        remq, 8
    jl       .copy_o_tail
.copy_o_vec:
    vmovups      m0, [t0q + offq]
    vmovaps [obufq + offq], m0
    add        offq, 32
    sub        remq, 8
    cmp        remq, 8
    jge      .copy_o_vec
.copy_o_tail:
    test       remq, remq
    jz       .copy_o_done
.copy_o_sc:
    mov         t1d, [t0q + offq]
    mov [obufq + offq], t1d
    add        offq, 4
    dec        remq
    jnz      .copy_o_sc
.copy_o_done:
    vxorps       m0, m0, m0
    vmovups [obufq + noddq*4], m0
    mov         t0d, [obufq]
    mov   [obufq - 4], t0d
    mov         t0d, [obufq + noddq*4 - 4]
    mov [obufq + noddq*4], t0d

    lea      oleftq, [obufq - 4]
    test       casd, casd
    cmovnz   oleftq, obufq

    ; Step 3: ebuf[k] = data[k] - DELTA * (oleft[k] + oleft[k+1])
    vmovaps      m6, [pf_dwt_delta]
    xor        offq, offq
    mov        remq, nevenq
    cmp        remq, 8
    jl       .s3_tail
align 16
.s3_vec:
    vmovups      m0, [dataq + offq]
    vmovups      m1, [oleftq + offq]
    vmovups      m2, [oleftq + offq + 4]
    vaddps       m1, m1, m2
    vmulps       m1, m1, m6
    vsubps       m0, m0, m1
    vmovaps [ebufq + offq], m0
    add        offq, 32
    sub        remq, 8
    cmp        remq, 8
    jge      .s3_vec
.s3_tail:
    test       remq, remq
    jz       .s3_done
.s3_sc:
    vmovss      xm0, [dataq + offq]
    vmovss      xm1, [oleftq + offq]
    vaddss      xm1, xm1, [oleftq + offq + 4]
    vmulss      xm1, xm1, xm6
    vsubss      xm0, xm0, xm1
    vmovss [ebufq + offq], xm0
    add        offq, 4
    dec        remq
    jnz      .s3_sc
.s3_done:
    vxorps       m0, m0, m0
    vmovups [ebufq + nevenq*4], m0
    mov         t0d, [ebufq]
    mov   [ebufq - 4], t0d
    mov         t0d, [ebufq + nevenq*4 - 4]
    mov [ebufq + nevenq*4], t0d

    lea      eleftq, [ebufq - 4]
    test       casd, casd
    cmovz    eleftq, ebufq

    ; Step 4: obuf[k] -= GAMMA * (eleft[k] + eleft[k+1])  (padded, 8-wide)
    vmovaps      m7, [pf_dwt_gamma]
    xor        offq, offq
    lea         t0q, [noddq*4]
align 16
.s4_vec:
    vmovaps      m0, [obufq + offq]
    vmovups      m1, [eleftq + offq]
    vmovups      m2, [eleftq + offq + 4]
    vaddps       m1, m1, m2
    vmulps       m1, m1, m7
    vsubps       m0, m0, m1
    vmovaps [obufq + offq], m0
    add        offq, 32
    cmp        offq, t0q
    jl       .s4_vec
    mov         t0d, [obufq]
    mov   [obufq - 4], t0d
    mov         t0d, [obufq + noddq*4 - 4]
    mov [obufq + noddq*4], t0d

    ; Step 5: ebuf[k] += BETA * (oleft[k] + oleft[k+1])  (padded, 8-wide)
    vmovaps      m8, [pf_dwt_beta]
    xor        offq, offq
    lea         t0q, [nevenq*4]
align 16
.s5_vec:
    vmovaps      m0, [ebufq + offq]
    vmovups      m1, [oleftq + offq]
    vmovups      m2, [oleftq + offq + 4]
    vaddps       m1, m1, m2
    vmulps       m1, m1, m8
    vaddps       m0, m0, m1
    vmovaps [ebufq + offq], m0
    add        offq, 32
    cmp        offq, t0q
    jl       .s5_vec
    mov         t0d, [ebufq]
    mov   [ebufq - 4], t0d
    mov         t0d, [ebufq + nevenq*4 - 4]
    mov [ebufq + nevenq*4], t0d

    ; Step 6: fused lift O (+ALPHA) + interleave -> data
    vmovaps      m9, [pf_dwt_alpha]
    xor        offq, offq
    mov        remq, lenq
    shr        remq, 1
    test       casd, casd
    jnz      .s6_cas1

    cmp        remq, 8
    jl       .s6_c0_tail
align 16
.s6_c0_vec:
    vmovaps      m0, [obufq + offq]
    vmovups      m1, [eleftq + offq]
    vmovups      m2, [eleftq + offq + 4]
    vaddps       m1, m1, m2
    vmulps       m1, m1, m9
    vaddps       m0, m0, m1
    vmovaps      m3, [ebufq + offq]
    vunpcklps    m1, m3, m0
    vunpckhps    m2, m3, m0
    vperm2f128   m4, m1, m2, 0x20
    vperm2f128   m5, m1, m2, 0x31
    vmovups [dataq],      m4
    vmovups [dataq + 32], m5
    add        offq, 32
    add       dataq, 64
    sub        remq, 8
    cmp        remq, 8
    jge      .s6_c0_vec
.s6_c0_tail:
    test       remq, remq
    jz       .s6_c0_odd
.s6_c0_sc:
    vmovss      xm0, [obufq + offq]
    vmovss      xm1, [eleftq + offq]
    vaddss      xm1, xm1, [eleftq + offq + 4]
    vmulss      xm1, xm1, xm9
    vaddss      xm0, xm0, xm1
    mov         t0d, [ebufq + offq]
    mov     [dataq], t0d
    vmovss [dataq + 4], xm0
    add        offq, 4
    add       dataq, 8
    dec        remq
    jnz      .s6_c0_sc
.s6_c0_odd:
    test       lend, 1
    jz       .ret
    mov         t0d, [ebufq + offq]
    mov     [dataq], t0d
    RET

.s6_cas1:
    cmp        remq, 8
    jl       .s6_c1_tail
align 16
.s6_c1_vec:
    vmovaps      m0, [obufq + offq]
    vmovups      m1, [eleftq + offq]
    vmovups      m2, [eleftq + offq + 4]
    vaddps       m1, m1, m2
    vmulps       m1, m1, m9
    vaddps       m0, m0, m1
    vmovaps      m3, [ebufq + offq]
    vunpcklps    m1, m0, m3
    vunpckhps    m2, m0, m3
    vperm2f128   m4, m1, m2, 0x20
    vperm2f128   m5, m1, m2, 0x31
    vmovups [dataq],      m4
    vmovups [dataq + 32], m5
    add        offq, 32
    add       dataq, 64
    sub        remq, 8
    cmp        remq, 8
    jge      .s6_c1_vec
.s6_c1_tail:
    test       remq, remq
    jz       .s6_c1_odd
.s6_c1_sc:
    vmovss      xm0, [obufq + offq]
    vmovss      xm1, [eleftq + offq]
    vaddss      xm1, xm1, [eleftq + offq + 4]
    vmulss      xm1, xm1, xm9
    vaddss      xm0, xm0, xm1
    mov         t0d, [ebufq + offq]
    vmovss  [dataq], xm0
    mov [dataq + 4], t0d
    add        offq, 4
    add       dataq, 8
    dec        remq
    jnz      .s6_c1_sc
.s6_c1_odd:
    test       lend, 1
    jz       .ret
    vmovss      xm0, [obufq + offq]
    vmovss      xm1, [eleftq + offq]
    vaddss      xm1, xm1, [eleftq + offq + 4]
    vmulss      xm1, xm1, xm9
    vaddss      xm0, xm0, xm1
    vmovss  [dataq], xm0
.ret:
    RET

;***************************************************************************
; ff_dwt_hor_97_int_avx2(int32_t *data, int32_t *tmp, int len, int cas)
; Exact 64-bit intermediate fixed-point lifting (0-diff bit-exact).
;***************************************************************************
cglobal dwt_hor_97_int, 4, 14, 13, data, tmp, len, cas, neven, nodd, ebuf, obuf, oleft, eleft, off, rem, t0, t1
    cmp        lend, 1
    jl       .ret
    jg       .len_ge2
    movsxd      t0q, dword [dataq]
    test       casd, casd
    jnz      .len1_c1
    imul        t0q, 53274
    add         t0q, 32768
    sar         t0q, 16
    mov     [dataq], t0d
    RET
.len1_c1:
    imul        t0q, 80621
    add         t0q, 65536
    sar         t0q, 17
    mov     [dataq], t0d
    RET

.len_ge2:
    mov        lend, lend
    mov        casd, casd
    lea      nevend, [lenq + 1]
    sub      nevend, casd
    shr      nevend, 1
    lea       noddd, [lenq + casq]
    shr       noddd, 1
    lea       ebufq, [tmpq + 32]
    lea       obufq, [nevenq + 15]
    and       obufq, ~7
    lea       obufq, [ebufq + obufq*4]

    ; Copy O -> obuf
    lea         t0q, [dataq + nevenq*4]
    xor        offq, offq
    mov        remq, noddq
    cmp        remq, 8
    jl       .copy_o_tail
.copy_o_vec:
    vmovdqu      m0, [t0q + offq]
    vmovdqa [obufq + offq], m0
    add        offq, 32
    sub        remq, 8
    cmp        remq, 8
    jge      .copy_o_vec
.copy_o_tail:
    test       remq, remq
    jz       .copy_o_done
.copy_o_sc:
    mov         t1d, [t0q + offq]
    mov [obufq + offq], t1d
    add        offq, 4
    dec        remq
    jnz      .copy_o_sc
.copy_o_done:
    vpxor        m0, m0, m0
    vmovdqu [obufq + noddq*4], m0
    mov         t0d, [obufq]
    mov   [obufq - 4], t0d
    mov         t0d, [obufq + noddq*4 - 4]
    mov [obufq + noddq*4], t0d

    lea      oleftq, [obufq - 4]
    test       casd, casd
    cmovnz   oleftq, obufq

    vmovdqa     m11, [pq_32768]

    ; Step 3: DELTA
    vmovdqa     m12, [pd_i_delta]
    xor        offq, offq
    mov        remq, nevenq
    cmp        remq, 8
    jl       .s3_tail
align 16
.s3_vec:
    vmovdqu      m0, [dataq + offq]
    vmovdqu      m1, [oleftq + offq]
    vmovdqu      m2, [oleftq + offq + 4]
    LIFT97_INT_VEC m0, m1, m2, m12, psubd, 0
    vmovdqa [ebufq + offq], m0
    add        offq, 32
    sub        remq, 8
    cmp        remq, 8
    jge      .s3_vec
.s3_tail:
    test       remq, remq
    jz       .s3_done
.s3_sc:
    movsxd      t0q, dword [oleftq + offq]
    movsxd      t1q, dword [oleftq + offq + 4]
    add         t0q, t1q
    imul        t0q, 29066
    add         t0q, 32768
    sar         t0q, 16
    mov         t1d, [dataq + offq]
    sub         t1d, t0d
    mov [ebufq + offq], t1d
    add        offq, 4
    dec        remq
    jnz      .s3_sc
.s3_done:
    vpxor        m0, m0, m0
    vmovdqu [ebufq + nevenq*4], m0
    mov         t0d, [ebufq]
    mov   [ebufq - 4], t0d
    mov         t0d, [ebufq + nevenq*4 - 4]
    mov [ebufq + nevenq*4], t0d

    lea      eleftq, [ebufq - 4]
    test       casd, casd
    cmovz    eleftq, ebufq

    ; Step 4: GAMMA (padded, 8-wide)
    vmovdqa     m12, [pd_i_gamma]
    xor        offq, offq
    lea         t0q, [noddq*4]
align 16
.s4_vec:
    vmovdqa      m0, [obufq + offq]
    vmovdqu      m1, [eleftq + offq]
    vmovdqu      m2, [eleftq + offq + 4]
    LIFT97_INT_VEC m0, m1, m2, m12, psubd, 0
    vmovdqa [obufq + offq], m0
    add        offq, 32
    cmp        offq, t0q
    jl       .s4_vec
    mov         t0d, [obufq]
    mov   [obufq - 4], t0d
    mov         t0d, [obufq + noddq*4 - 4]
    mov [obufq + noddq*4], t0d

    ; Step 5: BETA (padded, 8-wide)
    vmovdqa     m12, [pd_i_beta]
    xor        offq, offq
    lea         t0q, [nevenq*4]
align 16
.s5_vec:
    vmovdqa      m0, [ebufq + offq]
    vmovdqu      m1, [oleftq + offq]
    vmovdqu      m2, [oleftq + offq + 4]
    LIFT97_INT_VEC m0, m1, m2, m12, paddd, 0
    vmovdqa [ebufq + offq], m0
    add        offq, 32
    cmp        offq, t0q
    jl       .s5_vec
    mov         t0d, [ebufq]
    mov   [ebufq - 4], t0d
    mov         t0d, [ebufq + nevenq*4 - 4]
    mov [ebufq + nevenq*4], t0d

    ; Step 6: ALPHA_PRIME + sum + interleave -> data
    vmovdqa     m12, [pd_i_alpha]
    xor        offq, offq
    mov        remq, lenq
    shr        remq, 1
    test       casd, casd
    jnz      .s6_cas1

    cmp        remq, 8
    jl       .s6_c0_tail
align 16
.s6_c0_vec:
    vmovdqa      m0, [obufq + offq]
    vmovdqu      m1, [eleftq + offq]
    vmovdqu      m2, [eleftq + offq + 4]
    LIFT97_INT_VEC m0, m1, m2, m12, paddd, 1
    vmovdqa      m3, [ebufq + offq]
    vpunpckldq   m1, m3, m0
    vpunpckhdq   m2, m3, m0
    vperm2i128   m4, m1, m2, 0x20
    vperm2i128   m5, m1, m2, 0x31
    vmovdqu [dataq],      m4
    vmovdqu [dataq + 32], m5
    add        offq, 32
    add       dataq, 64
    sub        remq, 8
    cmp        remq, 8
    jge      .s6_c0_vec
.s6_c0_tail:
    test       remq, remq
    jz       .s6_c0_odd
.s6_c0_sc:
    movsxd      t0q, dword [eleftq + offq]
    movsxd      t1q, dword [eleftq + offq + 4]
    add         t0q, t1q
    mov         t1q, t0q
    imul        t0q, 38413
    add         t0q, 32768
    sar         t0q, 16
    add         t0d, t1d
    add         t0d, [obufq + offq]
    mov         t1d, [ebufq + offq]
    mov     [dataq], t1d
    mov [dataq + 4], t0d
    add        offq, 4
    add       dataq, 8
    dec        remq
    jnz      .s6_c0_sc
.s6_c0_odd:
    test       lend, 1
    jz       .ret
    mov         t0d, [ebufq + offq]
    mov     [dataq], t0d
    RET

.s6_cas1:
    cmp        remq, 8
    jl       .s6_c1_tail
align 16
.s6_c1_vec:
    vmovdqa      m0, [obufq + offq]
    vmovdqu      m1, [eleftq + offq]
    vmovdqu      m2, [eleftq + offq + 4]
    LIFT97_INT_VEC m0, m1, m2, m12, paddd, 1
    vmovdqa      m3, [ebufq + offq]
    vpunpckldq   m1, m0, m3
    vpunpckhdq   m2, m0, m3
    vperm2i128   m4, m1, m2, 0x20
    vperm2i128   m5, m1, m2, 0x31
    vmovdqu [dataq],      m4
    vmovdqu [dataq + 32], m5
    add        offq, 32
    add       dataq, 64
    sub        remq, 8
    cmp        remq, 8
    jge      .s6_c1_vec
.s6_c1_tail:
    test       remq, remq
    jz       .s6_c1_odd
.s6_c1_sc:
    movsxd      t0q, dword [eleftq + offq]
    movsxd      t1q, dword [eleftq + offq + 4]
    add         t0q, t1q
    mov         t1q, t0q
    imul        t0q, 38413
    add         t0q, 32768
    sar         t0q, 16
    add         t0d, t1d
    add         t0d, [obufq + offq]
    mov         t1d, [ebufq + offq]
    mov     [dataq], t0d
    mov [dataq + 4], t1d
    add        offq, 4
    add       dataq, 8
    dec        remq
    jnz      .s6_c1_sc
.s6_c1_odd:
    test       lend, 1
    jz       .ret
    movsxd      t0q, dword [eleftq + offq]
    movsxd      t1q, dword [eleftq + offq + 4]
    add         t0q, t1q
    mov         t1q, t0q
    imul        t0q, 38413
    add         t0q, 32768
    sar         t0q, 16
    add         t0d, t1d
    add         t0d, [obufq + offq]
    mov     [dataq], t0d
.ret:
    RET

;***************************************************************************
; Helper macros for 4-row register-blocked vertical DWT loops (AVX2)
;***************************************************************************
%macro VER53_ROW_AVX2 8 ; st0, st1, le, lo, pe, po, pd, dstride
    vmovdqu      %3, [%5]
    vmovdqu      %4, [%6]
    vpaddd       m4, %1, %4
    vpaddd       m4, m4, m6
    vpsrad       m4, m4, 2
    vpsubd       %3, %3, m4              ; e1_cur in %3
    vpaddd       m5, %2, %3
    vpsrad       m5, m5, 1
    vpaddd       %1, %1, m5              ; o1_prev in %1
    vmovdqu    [%7], %1
    vmovdqu [%7 + %8], %3
%endmacro

%macro VER97F_ROW_AVX2 10 ; st0, st1, st2, st3, le, lo, pe, po, pd, dstride
    vmovups      %5, [%7]
    vmovups      %6, [%8]
    vaddps       m6, %1, %6
    vmulps       m6, m6, m12
    vsubps       %5, %5, m6              ; e1_cur in %5
    vaddps       m7, %2, %5
    vmulps       m7, m7, m13
    vsubps       %1, %1, m7              ; o1_cur in %1
    vaddps       m6, %3, %1
    vmulps       m6, m6, m14
    vaddps       %2, %2, m6              ; e2_cur in %2
    vaddps       m7, %4, %2
    vmulps       m7, m7, m15
    vaddps       %3, %3, m7              ; o2_prev in %3
    vmovups    [%9], %3
    vmovups [%9 + %10], %2
%endmacro

%macro VER97I_ROW_AVX2 10 ; st0, st1, st2, st3, le, lo, pe, po, pd, dstride
    vmovdqu      %5, [%7]
    vmovdqu      %6, [%8]
    LIFT97_INT_VEC %5, %1, %6, m12, psubd, 0 ; e1_cur in %5
    LIFT97_INT_VEC %1, %2, %5, m13, psubd, 0 ; o1_cur in %1
    LIFT97_INT_VEC %2, %3, %1, m14, paddd, 0 ; e2_cur in %2
    LIFT97_INT_VEC %3, %4, %2, m15, paddd, 1 ; o2_prev in %3
    vmovdqu    [%9], %3
    vmovdqu [%9 + %10], %2
%endmacro

;***************************************************************************
; ff_dwt_ver_53_loop_avx2(src_e, src_o, src_stride, dst, dst_stride, state, width, n_iters)
; 4-row register-blocked (loads/stores state once per 4 rows!)
;***************************************************************************
cglobal dwt_ver_53_loop, 8, 14, 7, src_e, src_o, src_stride, dst, dst_stride, state, width, n_iters, dst2, off, rem, t0, t1, t2
    test    n_itersd, n_itersd
    jle      .ret
    test      widthd, widthd
    jle      .ret
    mov       widthd, widthd
    vmovdqa       m6, [pd_2]

    cmp       widthq, 8
    jl       .setup_1row
    cmp     n_itersd, 4
    jl       .setup_1row

align 16
.row4_loop:
    xor         offq, offq
    mov         remq, widthq
align 16
.vec4_loop:
    lea          t0q, [src_eq + offq]
    lea          t1q, [src_oq + offq]
    lea          t2q, [dstq   + offq]
    vmovdqa       m2, [stateq + offq]
    vmovdqa       m3, [stateq + offq + 256]

    VER53_ROW_AVX2 m2, m3, m0, m1, t0q, t1q, t2q, dst_strideq
    add          t0q, src_strideq
    add          t1q, src_strideq
    lea          t2q, [t2q + dst_strideq*2]

    VER53_ROW_AVX2 m1, m0, m2, m3, t0q, t1q, t2q, dst_strideq
    add          t0q, src_strideq
    add          t1q, src_strideq
    lea          t2q, [t2q + dst_strideq*2]

    VER53_ROW_AVX2 m3, m2, m1, m0, t0q, t1q, t2q, dst_strideq
    add          t0q, src_strideq
    add          t1q, src_strideq
    lea          t2q, [t2q + dst_strideq*2]

    VER53_ROW_AVX2 m0, m1, m3, m2, t0q, t1q, t2q, dst_strideq

    vmovdqa [stateq + offq],       m2
    vmovdqa [stateq + offq + 256], m3
    add         offq, 32
    sub         remq, 8
    cmp         remq, 8
    jge      .vec4_loop

    test        remq, remq
    jz       .row4_next

    ; Handle width % 8 scalar tail for these 4 rows
    mov         dst2q, 4
.row4_sc_rows:
    push        offq
    push        remq
.row4_sc_cols:
    mov          t0d, [stateq + offq]
    mov          t1d, [src_oq + offq]
    mov [stateq + offq], t1d
    add          t1d, t0d
    add          t1d, 2
    sar          t1d, 2
    mov          t2d, [src_eq + offq]
    sub          t2d, t1d
    mov          t1d, [stateq + offq + 256]
    mov [stateq + offq + 256], t2d
    add          t1d, t2d
    sar          t1d, 1
    add          t0d, t1d
    mov  [dstq + offq], t0d
    lea          t1q, [dstq + dst_strideq]
    mov  [t1q  + offq], t2d
    add         offq, 4
    dec         remq
    jnz      .row4_sc_cols
    pop         remq
    pop         offq
    add       src_eq, src_strideq
    add       src_oq, src_strideq
    lea         dstq, [dstq + dst_strideq*2]
    dec        dst2q
    jnz      .row4_sc_rows
    sub     n_itersd, 4
    cmp     n_itersd, 4
    jge      .row4_loop
    jmp      .setup_1row_check

.row4_next:
    lea       src_eq, [src_eq + src_strideq*4]
    lea       src_oq, [src_oq + src_strideq*4]
    lea         dstq, [dstq   + dst_strideq*8]
    sub     n_itersd, 4
    cmp     n_itersd, 4
    jge      .row4_loop

.setup_1row_check:
    test    n_itersd, n_itersd
    jle      .ret
.setup_1row:
    lea        dst2q, [dstq + dst_strideq]

align 16
.row_loop:
    xor         offq, offq
    mov         remq, widthq
    cmp         remq, 8
    jl       .tail_check
.vec_loop:
    vmovdqu       m0, [src_eq + offq]
    vmovdqu       m1, [src_oq + offq]
    vmovdqa       m2, [stateq + offq]
    vmovdqa       m3, [stateq + offq + 256]
    vpaddd        m4, m2, m1
    vpaddd        m4, m4, m6
    vpsrad        m4, m4, 2
    vpsubd        m0, m0, m4
    vpaddd        m5, m3, m0
    vpsrad        m5, m5, 1
    vpaddd        m2, m2, m5
    vmovdqu [dstq + offq],  m2
    vmovdqu [dst2q + offq], m0
    vmovdqa [stateq + offq],       m1
    vmovdqa [stateq + offq + 256], m0
    add         offq, 32
    sub         remq, 8
    cmp         remq, 8
    jge      .vec_loop
.tail_check:
    test        remq, remq
    jz       .next_row
.sc_loop:
    mov          t0d, [stateq + offq]
    mov          t1d, [src_oq + offq]
    mov [stateq + offq], t1d
    add          t1d, t0d
    add          t1d, 2
    sar          t1d, 2
    mov          t2d, [src_eq + offq]
    sub          t2d, t1d
    mov          t1d, [stateq + offq + 256]
    mov [stateq + offq + 256], t2d
    add          t1d, t2d
    sar          t1d, 1
    add          t0d, t1d
    mov  [dstq + offq], t0d
    mov [dst2q + offq], t2d
    add         offq, 4
    dec         remq
    jnz      .sc_loop
.next_row:
    add       src_eq, src_strideq
    add       src_oq, src_strideq
    lea         dstq, [dstq + dst_strideq*2]
    lea        dst2q, [dst2q + dst_strideq*2]
    dec     n_itersd
    jnz      .row_loop
.ret:
    RET

;***************************************************************************
; ff_dwt_ver_97_float_loop_avx2(src_e, src_o, src_stride, dst, dst_stride, state, width, n_iters)
; 4-row register-blocked, strictly IEEE-754 non-FMA (matches MSVC C 0-ULP).
;***************************************************************************
cglobal dwt_ver_97_float_loop, 8, 14, 16, src_e, src_o, src_stride, dst, dst_stride, state, width, n_iters, dst2, off, rem, t0, t1, t2
    test    n_itersd, n_itersd
    jle      .ret
    test      widthd, widthd
    jle      .ret
    mov       widthd, widthd
    vmovaps      m12, [pf_dwt_delta]
    vmovaps      m13, [pf_dwt_gamma]
    vmovaps      m14, [pf_dwt_beta]
    vmovaps      m15, [pf_dwt_alpha]

    cmp       widthq, 8
    jl       .setup_1row
    cmp     n_itersd, 4
    jl       .setup_1row

align 16
.row4_loop:
    xor         offq, offq
    mov         remq, widthq
align 16
.vec4_loop:
    lea          t0q, [src_eq + offq]
    lea          t1q, [src_oq + offq]
    lea          t2q, [dstq   + offq]
    vmovaps       m2, [stateq + offq]
    vmovaps       m3, [stateq + offq + 256]
    vmovaps       m4, [stateq + offq + 512]
    vmovaps       m5, [stateq + offq + 768]

    VER97F_ROW_AVX2 m2, m3, m4, m5, m0, m1, t0q, t1q, t2q, dst_strideq
    add          t0q, src_strideq
    add          t1q, src_strideq
    lea          t2q, [t2q + dst_strideq*2]

    VER97F_ROW_AVX2 m1, m0, m2, m3, m4, m5, t0q, t1q, t2q, dst_strideq
    add          t0q, src_strideq
    add          t1q, src_strideq
    lea          t2q, [t2q + dst_strideq*2]

    VER97F_ROW_AVX2 m5, m4, m1, m0, m2, m3, t0q, t1q, t2q, dst_strideq
    add          t0q, src_strideq
    add          t1q, src_strideq
    lea          t2q, [t2q + dst_strideq*2]

    VER97F_ROW_AVX2 m3, m2, m5, m4, m1, m0, t0q, t1q, t2q, dst_strideq

    vmovaps [stateq + offq],       m0
    vmovaps [stateq + offq + 256], m1
    vmovaps [stateq + offq + 512], m3
    vmovaps [stateq + offq + 768], m2
    add         offq, 32
    sub         remq, 8
    cmp         remq, 8
    jge      .vec4_loop

    test        remq, remq
    jz       .row4_next

    mov        dst2q, 4
.row4_sc_rows:
    push        offq
    push        remq
.row4_sc_cols:
    vmovss       xm0, [src_eq + offq]
    vmovss       xm1, [src_oq + offq]
    vmovss       xm2, [stateq + offq]
    vmovss       xm3, [stateq + offq + 256]
    vmovss       xm4, [stateq + offq + 512]
    vmovss       xm5, [stateq + offq + 768]
    vaddss       xm6, xm2, xm1
    vmulss       xm6, xm6, xm12
    vsubss       xm0, xm0, xm6
    vaddss       xm7, xm3, xm0
    vmulss       xm7, xm7, xm13
    vsubss       xm2, xm2, xm7
    vaddss       xm6, xm4, xm2
    vmulss       xm6, xm6, xm14
    vaddss       xm3, xm3, xm6
    vaddss       xm7, xm5, xm3
    vmulss       xm7, xm7, xm15
    vaddss       xm4, xm4, xm7
    vmovss [dstq + offq],  xm4
    lea          t0q, [dstq + dst_strideq]
    vmovss [t0q  + offq],  xm3
    vmovss [stateq + offq],       xm1
    vmovss [stateq + offq + 256], xm0
    vmovss [stateq + offq + 512], xm2
    vmovss [stateq + offq + 768], xm3
    add         offq, 4
    dec         remq
    jnz      .row4_sc_cols
    pop         remq
    pop         offq
    add       src_eq, src_strideq
    add       src_oq, src_strideq
    lea         dstq, [dstq + dst_strideq*2]
    dec        dst2q
    jnz      .row4_sc_rows
    sub     n_itersd, 4
    cmp     n_itersd, 4
    jge      .row4_loop
    jmp      .setup_1row_check

.row4_next:
    lea       src_eq, [src_eq + src_strideq*4]
    lea       src_oq, [src_oq + src_strideq*4]
    lea         dstq, [dstq   + dst_strideq*8]
    sub     n_itersd, 4
    cmp     n_itersd, 4
    jge      .row4_loop

.setup_1row_check:
    test    n_itersd, n_itersd
    jle      .ret
.setup_1row:
    lea        dst2q, [dstq + dst_strideq]

align 16
.row_loop:
    xor         offq, offq
    mov         remq, widthq
    cmp         remq, 8
    jl       .tail_check
.vec_loop:
    vmovups       m0, [src_eq + offq]
    vmovups       m1, [src_oq + offq]
    vmovaps       m2, [stateq + offq]
    vmovaps       m3, [stateq + offq + 256]
    vmovaps       m4, [stateq + offq + 512]
    vmovaps       m5, [stateq + offq + 768]
    vaddps        m6, m2, m1
    vmulps        m6, m6, m12
    vsubps        m0, m0, m6
    vaddps        m7, m3, m0
    vmulps        m7, m7, m13
    vsubps        m2, m2, m7
    vaddps        m6, m4, m2
    vmulps        m6, m6, m14
    vaddps        m3, m3, m6
    vaddps        m7, m5, m3
    vmulps        m7, m7, m15
    vaddps        m4, m4, m7
    vmovups [dstq + offq],  m4
    vmovups [dst2q + offq], m3
    vmovaps [stateq + offq],       m1
    vmovaps [stateq + offq + 256], m0
    vmovaps [stateq + offq + 512], m2
    vmovaps [stateq + offq + 768], m3
    add         offq, 32
    sub         remq, 8
    cmp         remq, 8
    jge      .vec_loop
.tail_check:
    test        remq, remq
    jz       .next_row
.sc_loop:
    vmovss       xm0, [src_eq + offq]
    vmovss       xm1, [src_oq + offq]
    vmovss       xm2, [stateq + offq]
    vmovss       xm3, [stateq + offq + 256]
    vmovss       xm4, [stateq + offq + 512]
    vmovss       xm5, [stateq + offq + 768]
    vaddss       xm6, xm2, xm1
    vmulss       xm6, xm6, xm12
    vsubss       xm0, xm0, xm6
    vaddss       xm7, xm3, xm0
    vmulss       xm7, xm7, xm13
    vsubss       xm2, xm2, xm7
    vaddss       xm6, xm4, xm2
    vmulss       xm6, xm6, xm14
    vaddss       xm3, xm3, xm6
    vaddss       xm7, xm5, xm3
    vmulss       xm7, xm7, xm15
    vaddss       xm4, xm4, xm7
    vmovss [dstq + offq],  xm4
    vmovss [dst2q + offq], xm3
    vmovss [stateq + offq],       xm1
    vmovss [stateq + offq + 256], xm0
    vmovss [stateq + offq + 512], xm2
    vmovss [stateq + offq + 768], xm3
    add         offq, 4
    dec         remq
    jnz      .sc_loop
.next_row:
    add       src_eq, src_strideq
    add       src_oq, src_strideq
    lea         dstq, [dstq + dst_strideq*2]
    lea        dst2q, [dst2q + dst_strideq*2]
    dec     n_itersd
    jnz      .row_loop
.ret:
    RET

;***************************************************************************
; ff_dwt_ver_97_int_loop_avx2(src_e, src_o, src_stride, dst, dst_stride, state, width, n_iters)
; 4-row register-blocked, exact 64-bit intermediate fixed-point lifting (0-diff).
;***************************************************************************
cglobal dwt_ver_97_int_loop, 8, 14, 16, src_e, src_o, src_stride, dst, dst_stride, state, width, n_iters, dst2, off, rem, t0, t1, t2
    test    n_itersd, n_itersd
    jle      .ret
    test      widthd, widthd
    jle      .ret
    mov       widthd, widthd
    vmovdqa      m11, [pq_32768]
    vmovdqa      m12, [pd_i_delta]
    vmovdqa      m13, [pd_i_gamma]
    vmovdqa      m14, [pd_i_beta]
    vmovdqa      m15, [pd_i_alpha]

    cmp       widthq, 8
    jl       .setup_1row
    cmp     n_itersd, 4
    jl       .setup_1row

align 16
.row4_loop:
    xor         offq, offq
    mov         remq, widthq
align 16
.vec4_loop:
    lea          t0q, [src_eq + offq]
    lea          t1q, [src_oq + offq]
    lea          t2q, [dstq   + offq]
    vmovdqa       m2, [stateq + offq]
    vmovdqa       m3, [stateq + offq + 256]
    vmovdqa       m4, [stateq + offq + 512]
    vmovdqa       m5, [stateq + offq + 768]

    VER97I_ROW_AVX2 m2, m3, m4, m5, m0, m1, t0q, t1q, t2q, dst_strideq
    add          t0q, src_strideq
    add          t1q, src_strideq
    lea          t2q, [t2q + dst_strideq*2]

    VER97I_ROW_AVX2 m1, m0, m2, m3, m4, m5, t0q, t1q, t2q, dst_strideq
    add          t0q, src_strideq
    add          t1q, src_strideq
    lea          t2q, [t2q + dst_strideq*2]

    VER97I_ROW_AVX2 m5, m4, m1, m0, m2, m3, t0q, t1q, t2q, dst_strideq
    add          t0q, src_strideq
    add          t1q, src_strideq
    lea          t2q, [t2q + dst_strideq*2]

    VER97I_ROW_AVX2 m3, m2, m5, m4, m1, m0, t0q, t1q, t2q, dst_strideq

    vmovdqa [stateq + offq],       m0
    vmovdqa [stateq + offq + 256], m1
    vmovdqa [stateq + offq + 512], m3
    vmovdqa [stateq + offq + 768], m2
    add         offq, 32
    sub         remq, 8
    cmp         remq, 8
    jge      .vec4_loop

    test        remq, remq
    jz       .row4_next

    mov        dst2q, 4
.row4_sc_rows:
    push        offq
    push        remq
    lea          t2q, [dstq + dst_strideq]
.row4_sc_cols:
    movsxd       t0q, dword [stateq + offq]
    movsxd       t1q, dword [src_oq + offq]
    mov [stateq + offq], t1d
    vmovd        xm0, t0d
    add          t0q, t1q
    imul         t0q, 29066
    add          t0q, 32768
    sar          t0q, 16
    mov          t1d, [src_eq + offq]
    sub          t1d, t0d
    movsxd       t0q, dword [stateq + offq + 256]
    mov [stateq + offq + 256], t1d
    vmovd        xm1, t0d
    movsxd       t1q, t1d
    add          t0q, t1q
    imul         t0q, 57862
    add          t0q, 32768
    sar          t0q, 16
    vmovd        t1d, xm0
    sub          t1d, t0d
    movsxd       t0q, dword [stateq + offq + 512]
    mov [stateq + offq + 512], t1d
    vmovd        xm0, t0d
    movsxd       t1q, t1d
    add          t0q, t1q
    imul         t0q, 3472
    add          t0q, 32768
    sar          t0q, 16
    vmovd        t1d, xm1
    add          t1d, t0d
    mov  [t2q  + offq], t1d
    movsxd       t0q, dword [stateq + offq + 768]
    mov [stateq + offq + 768], t1d
    movsxd       t1q, t1d
    add          t0q, t1q
    mov          t1q, t0q
    imul         t0q, 38413
    add          t0q, 32768
    sar          t0q, 16
    add          t0d, t1d
    vmovd        t1d, xm0
    add          t0d, t1d
    mov  [dstq + offq], t0d
    add         offq, 4
    dec         remq
    jnz      .row4_sc_cols
    pop         remq
    pop         offq
    add       src_eq, src_strideq
    add       src_oq, src_strideq
    lea         dstq, [dstq + dst_strideq*2]
    dec        dst2q
    jnz      .row4_sc_rows
    sub     n_itersd, 4
    cmp     n_itersd, 4
    jge      .row4_loop
    jmp      .setup_1row_check

.row4_next:
    lea       src_eq, [src_eq + src_strideq*4]
    lea       src_oq, [src_oq + src_strideq*4]
    lea         dstq, [dstq   + dst_strideq*8]
    sub     n_itersd, 4
    cmp     n_itersd, 4
    jge      .row4_loop

.setup_1row_check:
    test    n_itersd, n_itersd
    jle      .ret
.setup_1row:
    lea        dst2q, [dstq + dst_strideq]

align 16
.row_loop:
    xor         offq, offq
    mov         remq, widthq
    cmp         remq, 8
    jl       .tail_check
.vec_loop:
    vmovdqu       m0, [src_eq + offq]
    vmovdqu       m1, [src_oq + offq]
    vmovdqa       m2, [stateq + offq]
    vmovdqa       m3, [stateq + offq + 256]
    vmovdqa       m4, [stateq + offq + 512]
    vmovdqa       m5, [stateq + offq + 768]
    LIFT97_INT_VEC m0, m2, m1, m12, psubd, 0
    LIFT97_INT_VEC m2, m3, m0, m13, psubd, 0
    LIFT97_INT_VEC m3, m4, m2, m14, paddd, 0
    LIFT97_INT_VEC m4, m5, m3, m15, paddd, 1
    vmovdqu [dstq + offq],  m4
    vmovdqu [dst2q + offq], m3
    vmovdqa [stateq + offq],       m1
    vmovdqa [stateq + offq + 256], m0
    vmovdqa [stateq + offq + 512], m2
    vmovdqa [stateq + offq + 768], m3
    add         offq, 32
    sub         remq, 8
    cmp         remq, 8
    jge      .vec_loop
.tail_check:
    test        remq, remq
    jz       .next_row
.sc_loop:
    movsxd       t0q, dword [stateq + offq]
    movsxd       t1q, dword [src_oq + offq]
    mov [stateq + offq], t1d
    vmovd        xm0, t0d
    add          t0q, t1q
    imul         t0q, 29066
    add          t0q, 32768
    sar          t0q, 16
    mov          t1d, [src_eq + offq]
    sub          t1d, t0d
    movsxd       t0q, dword [stateq + offq + 256]
    mov [stateq + offq + 256], t1d
    vmovd        xm1, t0d
    movsxd       t1q, t1d
    add          t0q, t1q
    imul         t0q, 57862
    add          t0q, 32768
    sar          t0q, 16
    vmovd        t1d, xm0
    sub          t1d, t0d
    movsxd       t0q, dword [stateq + offq + 512]
    mov [stateq + offq + 512], t1d
    vmovd        xm0, t0d
    movsxd       t1q, t1d
    add          t0q, t1q
    imul         t0q, 3472
    add          t0q, 32768
    sar          t0q, 16
    vmovd        t1d, xm1
    add          t1d, t0d
    mov [dst2q + offq], t1d
    movsxd       t0q, dword [stateq + offq + 768]
    mov [stateq + offq + 768], t1d
    movsxd       t1q, t1d
    add          t0q, t1q
    mov          t1q, t0q
    imul         t0q, 38413
    add          t0q, 32768
    sar          t0q, 16
    add          t0d, t1d
    vmovd        t1d, xm0
    add          t0d, t1d
    mov [dstq + offq], t0d
    add         offq, 4
    dec         remq
    jnz      .sc_loop
.next_row:
    add       src_eq, src_strideq
    add       src_oq, src_strideq
    lea         dstq, [dstq + dst_strideq*2]
    lea        dst2q, [dst2q + dst_strideq*2]
    dec     n_itersd
    jnz      .row_loop
.ret:
    RET

;***************************************************************************
; Forward DWT & Encoder DSP Kernels (AVX2)
;***************************************************************************

;***************************************************************************
; ff_dwt_hor_fwd_53_avx2(int32_t *data, int32_t *tmp, int len, int cas)
;***************************************************************************
cglobal dwt_hor_fwd_53, 4, 14, 7, data, tmp, len, cas, neven, nodd, ebuf, obuf, left, off, rem, t0, t1, datao
    cmp        lend, 1
    jl       .ret
    jg       .len_ge2
    test       casd, casd
    jz       .ret
    shl  dword [dataq], 1
    RET

.len_ge2:
    mov        lend, lend
    mov        casd, casd
    lea      nevend, [lenq + 1]
    sub      nevend, casd
    shr      nevend, 1
    lea       noddd, [lenq + casq]
    shr       noddd, 1
    lea       ebufq, [tmpq + 32]
    lea       obufq, [nevenq + 15]
    and       obufq, ~7
    lea       obufq, [ebufq + obufq*4]

    ; Pass 1: deinterleave data[0..len-1] -> ebuf, obuf
    mov         t0q, dataq
    xor        offq, offq
    mov        remq, lenq
    shr        remq, 1
    test       casd, casd
    jnz      .deint_cas1

    cmp        remq, 8
    jl       .deint_c0_tail
align 16
.deint_c0_vec:
    vmovdqu      m0, [t0q]
    vmovdqu      m1, [t0q + 32]
    vshufps      m2, m0, m1, 0x88
    vshufps      m3, m0, m1, 0xDD
    vpermq       m2, m2, 0xD8
    vpermq       m3, m3, 0xD8
    vmovdqa [ebufq + offq], m2
    vmovdqa [obufq + offq], m3
    add         t0q, 64
    add        offq, 32
    sub        remq, 8
    cmp        remq, 8
    jge      .deint_c0_vec
.deint_c0_tail:
    test       remq, remq
    jz       .deint_c0_odd
.deint_c0_sc:
    mov         t1d, [t0q]
    mov [ebufq + offq], t1d
    mov         t1d, [t0q + 4]
    mov [obufq + offq], t1d
    add         t0q, 8
    add        offq, 4
    dec        remq
    jnz      .deint_c0_sc
.deint_c0_odd:
    test       lend, 1
    jz       .deint_done
    mov         t1d, [t0q]
    mov [ebufq + offq], t1d
    jmp      .deint_done

.deint_cas1:
    cmp        remq, 8
    jl       .deint_c1_tail
align 16
.deint_c1_vec:
    vmovdqu      m0, [t0q]
    vmovdqu      m1, [t0q + 32]
    vshufps      m2, m0, m1, 0x88
    vshufps      m3, m0, m1, 0xDD
    vpermq       m2, m2, 0xD8
    vpermq       m3, m3, 0xD8
    vmovdqa [obufq + offq], m2
    vmovdqa [ebufq + offq], m3
    add         t0q, 64
    add        offq, 32
    sub        remq, 8
    cmp        remq, 8
    jge      .deint_c1_vec
.deint_c1_tail:
    test       remq, remq
    jz       .deint_c1_odd
.deint_c1_sc:
    mov         t1d, [t0q]
    mov [obufq + offq], t1d
    mov         t1d, [t0q + 4]
    mov [ebufq + offq], t1d
    add         t0q, 8
    add        offq, 4
    dec        remq
    jnz      .deint_c1_sc
.deint_c1_odd:
    test       lend, 1
    jz       .deint_done
    mov         t1d, [t0q]
    mov [obufq + offq], t1d

.deint_done:
    mov         t0d, [ebufq]
    mov   [ebufq - 4], t0d
    mov         t0d, [ebufq + nevenq*4 - 4]
    mov [ebufq + nevenq*4], t0d

    lea       leftq, [ebufq - 4]
    test       casd, casd
    cmovz     leftq, ebufq
    lea      dataoq, [dataq + nevenq*4]

    ; Pass 2: obuf[k] -= (eleft[k] + eleft[k+1]) >> 1, write to obuf & data + n_even
    xor        offq, offq
    mov        remq, noddq
    cmp        remq, 8
    jl       .s1_tail
align 16
.s1_vec:
    vmovdqa      m0, [obufq + offq]
    vmovdqu      m1, [leftq + offq]
    vmovdqu      m2, [leftq + offq + 4]
    vpaddd       m1, m1, m2
    vpsrad       m1, m1, 1
    vpsubd       m0, m0, m1
    vmovdqa [obufq  + offq], m0
    vmovdqu [dataoq + offq], m0
    add        offq, 32
    sub        remq, 8
    cmp        remq, 8
    jge      .s1_vec
.s1_tail:
    test       remq, remq
    jz       .s1_done
.s1_sc:
    mov         t0d, [leftq + offq]
    add         t0d, [leftq + offq + 4]
    sar         t0d, 1
    mov         t1d, [obufq + offq]
    sub         t1d, t0d
    mov [obufq  + offq], t1d
    mov [dataoq + offq], t1d
    add        offq, 4
    dec        remq
    jnz      .s1_sc
.s1_done:
    mov         t0d, [obufq]
    mov   [obufq - 4], t0d
    mov         t0d, [obufq + noddq*4 - 4]
    mov [obufq + noddq*4], t0d

    lea       leftq, [obufq - 4]
    test       casd, casd
    cmovnz    leftq, obufq

    ; Pass 3: data[k] = ebuf[k] + ((oleft[k] + oleft[k+1] + 2) >> 2)
    vmovdqa      m6, [pd_2]
    xor        offq, offq
    mov        remq, nevenq
    cmp        remq, 8
    jl       .s2_tail
align 16
.s2_vec:
    vmovdqa      m0, [ebufq + offq]
    vmovdqu      m1, [leftq + offq]
    vmovdqu      m2, [leftq + offq + 4]
    vpaddd       m1, m1, m2
    vpaddd       m1, m1, m6
    vpsrad       m1, m1, 2
    vpaddd       m0, m0, m1
    vmovdqu [dataq + offq], m0
    add        offq, 32
    sub        remq, 8
    cmp        remq, 8
    jge      .s2_vec
.s2_tail:
    test       remq, remq
    jz       .ret
.s2_sc:
    mov         t0d, [leftq + offq]
    add         t0d, [leftq + offq + 4]
    add         t0d, 2
    sar         t0d, 2
    add         t0d, [ebufq + offq]
    mov [dataq + offq], t0d
    add        offq, 4
    dec        remq
    jnz      .s2_sc
.ret:
    RET

;***************************************************************************
; ff_dwt_hor_fwd_97_int_avx2(int32_t *data, int32_t *tmp, int len, int cas)
;***************************************************************************
cglobal dwt_hor_fwd_97_int, 4, 14, 13, data, tmp, len, cas, neven, nodd, ebuf, obuf, eleft, oleft, off, rem, t0, t1
    cmp        lend, 1
    jl       .ret
    jg       .len_ge2
    movsxd      t0q, dword [dataq]
    test       casd, casd
    jnz      .len1_c1
    imul        t0q, 80621
    add         t0q, 32768
    sar         t0q, 16
    mov     [dataq], t0d
    RET
.len1_c1:
    imul        t0q, 53274
    add         t0q, 16384
    sar         t0q, 15
    mov     [dataq], t0d
    RET

.len_ge2:
    mov        lend, lend
    mov        casd, casd
    lea      nevend, [lenq + 1]
    sub      nevend, casd
    shr      nevend, 1
    lea       noddd, [lenq + casq]
    shr       noddd, 1
    lea       ebufq, [tmpq + 32]
    lea       obufq, [nevenq + 15]
    and       obufq, ~7
    lea       obufq, [ebufq + obufq*4]

    ; Deinterleave data -> ebuf, obuf
    mov         t0q, dataq
    xor        offq, offq
    mov        remq, lenq
    shr        remq, 1
    test       casd, casd
    jnz      .deint_cas1

    cmp        remq, 8
    jl       .deint_c0_tail
align 16
.deint_c0_vec:
    vmovdqu      m0, [t0q]
    vmovdqu      m1, [t0q + 32]
    vshufps      m2, m0, m1, 0x88
    vshufps      m3, m0, m1, 0xDD
    vpermq       m2, m2, 0xD8
    vpermq       m3, m3, 0xD8
    vmovdqa [ebufq + offq], m2
    vmovdqa [obufq + offq], m3
    add         t0q, 64
    add        offq, 32
    sub        remq, 8
    cmp        remq, 8
    jge      .deint_c0_vec
.deint_c0_tail:
    test       remq, remq
    jz       .deint_c0_odd
.deint_c0_sc:
    mov         t1d, [t0q]
    mov [ebufq + offq], t1d
    mov         t1d, [t0q + 4]
    mov [obufq + offq], t1d
    add         t0q, 8
    add        offq, 4
    dec        remq
    jnz      .deint_c0_sc
.deint_c0_odd:
    test       lend, 1
    jz       .deint_done
    mov         t1d, [t0q]
    mov [ebufq + offq], t1d
    jmp      .deint_done

.deint_cas1:
    cmp        remq, 8
    jl       .deint_c1_tail
align 16
.deint_c1_vec:
    vmovdqu      m0, [t0q]
    vmovdqu      m1, [t0q + 32]
    vshufps      m2, m0, m1, 0x88
    vshufps      m3, m0, m1, 0xDD
    vpermq       m2, m2, 0xD8
    vpermq       m3, m3, 0xD8
    vmovdqa [obufq + offq], m2
    vmovdqa [ebufq + offq], m3
    add         t0q, 64
    add        offq, 32
    sub        remq, 8
    cmp        remq, 8
    jge      .deint_c1_vec
.deint_c1_tail:
    test       remq, remq
    jz       .deint_c1_odd
.deint_c1_sc:
    mov         t1d, [t0q]
    mov [obufq + offq], t1d
    mov         t1d, [t0q + 4]
    mov [ebufq + offq], t1d
    add         t0q, 8
    add        offq, 4
    dec        remq
    jnz      .deint_c1_sc
.deint_c1_odd:
    test       lend, 1
    jz       .deint_done
    mov         t1d, [t0q]
    mov [obufq + offq], t1d

.deint_done:
    lea      eleftq, [ebufq - 4]
    test       casd, casd
    cmovz    eleftq, ebufq
    lea      oleftq, [obufq - 4]
    test       casd, casd
    cmovnz   oleftq, obufq

    vmovdqa     m11, [pq_32768]

    ; Step 1: ALPHA (-sum - ((38413*sum + 32768) >> 16))
    mov         t0d, [ebufq]
    mov   [ebufq - 4], t0d
    mov         t0d, [ebufq + nevenq*4 - 4]
    mov [ebufq + nevenq*4], t0d
    vmovdqa     m12, [pd_i_alpha]
    xor        offq, offq
    mov        remq, noddq
    cmp        remq, 8
    jl       .s1_tail
align 16
.s1_vec:
    vmovdqa      m0, [obufq  + offq]
    vmovdqu      m1, [eleftq + offq]
    vmovdqu      m2, [eleftq + offq + 4]
    LIFT97_INT_VEC m0, m1, m2, m12, psubd, 1
    vmovdqa [obufq + offq], m0
    add        offq, 32
    sub        remq, 8
    cmp        remq, 8
    jge      .s1_vec
.s1_tail:
    test       remq, remq
    jz       .s1_done
.s1_sc:
    movsxd      t0q, dword [eleftq + offq]
    movsxd      t1q, dword [eleftq + offq + 4]
    add         t0q, t1q
    mov         t1q, t0q
    imul        t0q, 38413
    add         t0q, 32768
    sar         t0q, 16
    add         t0d, t1d
    mov         t1d, [obufq + offq]
    sub         t1d, t0d
    mov [obufq + offq], t1d
    add        offq, 4
    dec        remq
    jnz      .s1_sc
.s1_done:

    ; Step 2: BETA (-((3472*sum + 32768) >> 16))
    mov         t0d, [obufq]
    mov   [obufq - 4], t0d
    mov         t0d, [obufq + noddq*4 - 4]
    mov [obufq + noddq*4], t0d
    vmovdqa     m12, [pd_i_beta]
    xor        offq, offq
    mov        remq, nevenq
    cmp        remq, 8
    jl       .s2_tail
align 16
.s2_vec:
    vmovdqa      m0, [ebufq  + offq]
    vmovdqu      m1, [oleftq + offq]
    vmovdqu      m2, [oleftq + offq + 4]
    LIFT97_INT_VEC m0, m1, m2, m12, psubd, 0
    vmovdqa [ebufq + offq], m0
    add        offq, 32
    sub        remq, 8
    cmp        remq, 8
    jge      .s2_vec
.s2_tail:
    test       remq, remq
    jz       .s2_done
.s2_sc:
    movsxd      t0q, dword [oleftq + offq]
    movsxd      t1q, dword [oleftq + offq + 4]
    add         t0q, t1q
    imul        t0q, 3472
    add         t0q, 32768
    sar         t0q, 16
    mov         t1d, [ebufq + offq]
    sub         t1d, t0d
    mov [ebufq + offq], t1d
    add        offq, 4
    dec        remq
    jnz      .s2_sc
.s2_done:

    ; Step 3: GAMMA (+((57862*sum + 32768) >> 16)), write to obuf & data + n_even
    mov         t0d, [ebufq]
    mov   [ebufq - 4], t0d
    mov         t0d, [ebufq + nevenq*4 - 4]
    mov [ebufq + nevenq*4], t0d
    vmovdqa     m12, [pd_i_gamma]
    lea         tmpq, [dataq + nevenq*4]
    xor        offq, offq
    mov        remq, noddq
    cmp        remq, 8
    jl       .s3_tail
align 16
.s3_vec:
    vmovdqa      m0, [obufq  + offq]
    vmovdqu      m1, [eleftq + offq]
    vmovdqu      m2, [eleftq + offq + 4]
    LIFT97_INT_VEC m0, m1, m2, m12, paddd, 0
    vmovdqa [obufq + offq], m0
    vmovdqu [tmpq  + offq], m0
    add        offq, 32
    sub        remq, 8
    cmp        remq, 8
    jge      .s3_vec
.s3_tail:
    test       remq, remq
    jz       .s3_done
.s3_sc:
    movsxd      t0q, dword [eleftq + offq]
    movsxd      t1q, dword [eleftq + offq + 4]
    add         t0q, t1q
    imul        t0q, 57862
    add         t0q, 32768
    sar         t0q, 16
    add         t0d, [obufq + offq]
    mov [obufq + offq], t0d
    mov [tmpq  + offq], t0d
    add        offq, 4
    dec        remq
    jnz      .s3_sc
.s3_done:

    ; Step 4: DELTA (+((29066*sum + 32768) >> 16)) -> data[0..n_even-1]
    mov         t0d, [obufq]
    mov   [obufq - 4], t0d
    mov         t0d, [obufq + noddq*4 - 4]
    mov [obufq + noddq*4], t0d
    vmovdqa     m12, [pd_i_delta]
    xor        offq, offq
    mov        remq, nevenq
    cmp        remq, 8
    jl       .s4_tail
align 16
.s4_vec:
    vmovdqa      m0, [ebufq  + offq]
    vmovdqu      m1, [oleftq + offq]
    vmovdqu      m2, [oleftq + offq + 4]
    LIFT97_INT_VEC m0, m1, m2, m12, paddd, 0
    vmovdqu [dataq + offq], m0
    add        offq, 32
    sub        remq, 8
    cmp        remq, 8
    jge      .s4_vec
.s4_tail:
    test       remq, remq
    jz       .ret
.s4_sc:
    movsxd      t0q, dword [oleftq + offq]
    movsxd      t1q, dword [oleftq + offq + 4]
    add         t0q, t1q
    imul        t0q, 29066
    add         t0q, 32768
    sar         t0q, 16
    add         t0d, [ebufq + offq]
    mov [dataq + offq], t0d
    add        offq, 4
    dec        remq
    jnz      .s4_sc
.ret:
    RET

;***************************************************************************
; Helper macros for 4-row register-blocked forward vertical DWT loops (AVX2)
;***************************************************************************
%macro VER_FWD53_ROW_AVX2 8 ; st0(E_prev), st1(O1_prev), lo(O_cur), le(E_cur), psrc, sstride, pdste, pdsto
    vmovdqu      %3, [%5]
    vmovdqu      %4, [%5 + %6]
    vpaddd       m4, %1, %4
    vpsrad       m4, m4, 1
    vpsubd       %3, %3, m4              ; O1_cur in %3
    vpaddd       m5, %2, %3
    vpaddd       m5, m5, m6
    vpsrad       m5, m5, 2
    vpaddd       %1, %1, m5              ; E1_prev in %1
    vmovdqu    [%7], %1
    vmovdqu    [%8], %3
%endmacro

%macro VER_FWD97I_ROW_AVX2 10 ; st0, st1, st2, st3, lo, le, psrc, sstride, pdste, pdsto
    vmovdqu      %5, [%7]
    vmovdqu      %6, [%7 + %8]
    LIFT97_INT_VEC %5, %1, %6, m12, psubd, 1 ; O1_cur  in %5
    LIFT97_INT_VEC %1, %2, %5, m13, psubd, 0 ; E1_cur  in %1
    LIFT97_INT_VEC %2, %3, %1, m14, paddd, 0 ; O2_cur  in %2
    LIFT97_INT_VEC %3, %4, %2, m15, paddd, 0 ; E2_prev in %3
    vmovdqu    [%9], %3
    vmovdqu   [%10], %2
%endmacro

;***************************************************************************
; ff_dwt_ver_fwd_53_loop_avx2(src, src_stride, dst_e, dst_o, dst_stride, state, width, n_iters)
;***************************************************************************
cglobal dwt_ver_fwd_53_loop, 8, 14, 7, src, src_stride, dst_e, dst_o, dst_stride, state, width, n_iters, src2, off, rem, t0, t1, t2
    test    n_itersd, n_itersd
    jle      .ret
    test      widthd, widthd
    jle      .ret
    mov       widthd, widthd
    vmovdqa       m6, [pd_2]
    lea        src2q, [src_strideq*2]

    cmp       widthq, 8
    jl       .row_loop
    cmp     n_itersd, 4
    jl       .row_loop

align 16
.row4_loop:
    xor         offq, offq
    mov         remq, widthq
align 16
.vec4_loop:
    lea          t0q, [srcq   + offq]
    lea          t1q, [dst_eq + offq]
    lea          t2q, [dst_oq + offq]
    vmovdqa       m2, [stateq + offq]
    vmovdqa       m3, [stateq + offq + 256]

    VER_FWD53_ROW_AVX2 m2, m3, m0, m1, t0q, src_strideq, t1q, t2q
    add          t0q, src2q
    add          t1q, dst_strideq
    add          t2q, dst_strideq

    VER_FWD53_ROW_AVX2 m1, m0, m2, m3, t0q, src_strideq, t1q, t2q
    add          t0q, src2q
    add          t1q, dst_strideq
    add          t2q, dst_strideq

    VER_FWD53_ROW_AVX2 m3, m2, m1, m0, t0q, src_strideq, t1q, t2q
    add          t0q, src2q
    add          t1q, dst_strideq
    add          t2q, dst_strideq

    VER_FWD53_ROW_AVX2 m0, m1, m3, m2, t0q, src_strideq, t1q, t2q

    vmovdqa [stateq + offq],       m2
    vmovdqa [stateq + offq + 256], m3
    add         offq, 32
    sub         remq, 8
    cmp         remq, 8
    jge      .vec4_loop

    test        remq, remq
    jz       .row4_next

    push       src2q
    mov        src2q, 4
.row4_sc_rows:
    push        offq
    push        remq
.row4_sc_cols:
    mov          t0d, [stateq + offq]          ; e_prev
    lea          t1q, [srcq + src_strideq]
    mov          t1d, [t1q + offq]             ; e_cur
    mov [stateq + offq], t1d
    add          t1d, t0d
    sar          t1d, 1
    mov          t2d, [srcq + offq]            ; o_cur
    sub          t2d, t1d                      ; o1_cur
    mov          t1d, [stateq + offq + 256]    ; o1_prev
    mov [stateq + offq + 256], t2d
    add          t1d, t2d
    add          t1d, 2
    sar          t1d, 2
    add          t0d, t1d                      ; e1_prev
    mov [dst_eq + offq], t0d
    mov [dst_oq + offq], t2d
    add         offq, 4
    dec         remq
    jnz      .row4_sc_cols
    pop         remq
    pop         offq
    lea         srcq, [srcq + src_strideq*2]
    add       dst_eq, dst_strideq
    add       dst_oq, dst_strideq
    dec        src2q
    jnz      .row4_sc_rows
    pop        src2q
    sub     n_itersd, 4
    cmp     n_itersd, 4
    jge      .row4_loop
    jmp      .check_1row

.row4_next:
    lea         srcq, [srcq   + src2q*4]
    lea       dst_eq, [dst_eq + dst_strideq*4]
    lea       dst_oq, [dst_oq + dst_strideq*4]
    sub     n_itersd, 4
    cmp     n_itersd, 4
    jge      .row4_loop

.check_1row:
    test    n_itersd, n_itersd
    jle      .ret

align 16
.row_loop:
    xor         offq, offq
    mov         remq, widthq
    cmp         remq, 8
    jl       .tail_check
.vec_loop:
    lea          t0q, [srcq + src_strideq]
    vmovdqu       m0, [srcq + offq]
    vmovdqu       m1, [t0q  + offq]
    vmovdqa       m2, [stateq + offq]
    vmovdqa       m3, [stateq + offq + 256]
    vpaddd        m4, m2, m1
    vpsrad        m4, m4, 1
    vpsubd        m0, m0, m4
    vpaddd        m5, m3, m0
    vpaddd        m5, m5, m6
    vpsrad        m5, m5, 2
    vpaddd        m2, m2, m5
    vmovdqu [dst_eq + offq], m2
    vmovdqu [dst_oq + offq], m0
    vmovdqa [stateq + offq],       m1
    vmovdqa [stateq + offq + 256], m0
    add         offq, 32
    sub         remq, 8
    cmp         remq, 8
    jge      .vec_loop
.tail_check:
    test        remq, remq
    jz       .next_row
.sc_loop:
    mov          t0d, [stateq + offq]
    lea          t1q, [srcq + src_strideq]
    mov          t1d, [t1q + offq]
    mov [stateq + offq], t1d
    add          t1d, t0d
    sar          t1d, 1
    mov          t2d, [srcq + offq]
    sub          t2d, t1d
    mov          t1d, [stateq + offq + 256]
    mov [stateq + offq + 256], t2d
    add          t1d, t2d
    add          t1d, 2
    sar          t1d, 2
    add          t0d, t1d
    mov [dst_eq + offq], t0d
    mov [dst_oq + offq], t2d
    add         offq, 4
    dec         remq
    jnz      .sc_loop
.next_row:
    add         srcq, src2q
    add       dst_eq, dst_strideq
    add       dst_oq, dst_strideq
    dec     n_itersd
    jnz      .row_loop
.ret:
    RET

;***************************************************************************
; ff_dwt_ver_fwd_97_int_loop_avx2(src, src_stride, dst_e, dst_o, dst_stride, state, width, n_iters)
;***************************************************************************
cglobal dwt_ver_fwd_97_int_loop, 8, 14, 16, src, src_stride, dst_e, dst_o, dst_stride, state, width, n_iters, src2, off, rem, t0, t1, t2
    test    n_itersd, n_itersd
    jle      .ret
    test      widthd, widthd
    jle      .ret
    mov       widthd, widthd
    vmovdqa      m11, [pq_32768]
    vmovdqa      m12, [pd_i_alpha]
    vmovdqa      m13, [pd_i_beta]
    vmovdqa      m14, [pd_i_gamma]
    vmovdqa      m15, [pd_i_delta]
    lea        src2q, [src_strideq*2]

    cmp       widthq, 8
    jl       .row_loop
    cmp     n_itersd, 4
    jl       .row_loop

align 16
.row4_loop:
    xor         offq, offq
    mov         remq, widthq
align 16
.vec4_loop:
    lea          t0q, [srcq   + offq]
    lea          t1q, [dst_eq + offq]
    lea          t2q, [dst_oq + offq]
    vmovdqa       m2, [stateq + offq]
    vmovdqa       m3, [stateq + offq + 256]
    vmovdqa       m4, [stateq + offq + 512]
    vmovdqa       m5, [stateq + offq + 768]

    VER_FWD97I_ROW_AVX2 m2, m3, m4, m5, m0, m1, t0q, src_strideq, t1q, t2q
    add          t0q, src2q
    add          t1q, dst_strideq
    add          t2q, dst_strideq

    VER_FWD97I_ROW_AVX2 m1, m0, m2, m3, m4, m5, t0q, src_strideq, t1q, t2q
    add          t0q, src2q
    add          t1q, dst_strideq
    add          t2q, dst_strideq

    VER_FWD97I_ROW_AVX2 m5, m4, m1, m0, m2, m3, t0q, src_strideq, t1q, t2q
    add          t0q, src2q
    add          t1q, dst_strideq
    add          t2q, dst_strideq

    VER_FWD97I_ROW_AVX2 m3, m2, m5, m4, m1, m0, t0q, src_strideq, t1q, t2q

    vmovdqa [stateq + offq],       m0
    vmovdqa [stateq + offq + 256], m1
    vmovdqa [stateq + offq + 512], m3
    vmovdqa [stateq + offq + 768], m2
    add         offq, 32
    sub         remq, 8
    cmp         remq, 8
    jge      .vec4_loop

    test        remq, remq
    jz       .row4_next

    push       src2q
    mov        src2q, 4
.row4_sc_rows:
    push        offq
    push        remq
    lea          t2q, [srcq + src_strideq]
.row4_sc_cols:
    movsxd       t0q, dword [stateq + offq]       ; e0_prev
    movsxd       t1q, dword [t2q + offq]          ; e0_cur
    mov [stateq + offq], t1d
    vmovd        xm0, t0d
    add          t0q, t1q
    mov          t1q, t0q
    imul         t0q, 38413
    add          t0q, 32768
    sar          t0q, 16
    add          t0d, t1d
    mov          t1d, [srcq + offq]
    sub          t1d, t0d                         ; o1_cur
    movsxd       t0q, dword [stateq + offq + 256] ; o1_prev
    mov [stateq + offq + 256], t1d
    vmovd        xm1, t0d
    movsxd       t1q, t1d
    add          t0q, t1q
    imul         t0q, 3472
    add          t0q, 32768
    sar          t0q, 16
    vmovd        t1d, xm0
    sub          t1d, t0d                         ; e1_cur
    movsxd       t0q, dword [stateq + offq + 512] ; e1_prev
    mov [stateq + offq + 512], t1d
    vmovd        xm0, t0d
    movsxd       t1q, t1d
    add          t0q, t1q
    imul         t0q, 57862
    add          t0q, 32768
    sar          t0q, 16
    vmovd        t1d, xm1
    add          t1d, t0d                         ; o2_cur
    mov [dst_oq + offq], t1d
    movsxd       t0q, dword [stateq + offq + 768] ; o2_prev
    mov [stateq + offq + 768], t1d
    movsxd       t1q, t1d
    add          t0q, t1q
    imul         t0q, 29066
    add          t0q, 32768
    sar          t0q, 16
    vmovd        t1d, xm0
    add          t1d, t0d                         ; e2_prev
    mov [dst_eq + offq], t1d
    add         offq, 4
    dec         remq
    jnz      .row4_sc_cols
    pop         remq
    pop         offq
    lea         srcq, [srcq + src_strideq*2]
    add       dst_eq, dst_strideq
    add       dst_oq, dst_strideq
    dec        src2q
    jnz      .row4_sc_rows
    pop        src2q
    sub     n_itersd, 4
    cmp     n_itersd, 4
    jge      .row4_loop
    jmp      .check_1row

.row4_next:
    lea         srcq, [srcq   + src2q*4]
    lea       dst_eq, [dst_eq + dst_strideq*4]
    lea       dst_oq, [dst_oq + dst_strideq*4]
    sub     n_itersd, 4
    cmp     n_itersd, 4
    jge      .row4_loop

.check_1row:
    test    n_itersd, n_itersd
    jle      .ret

align 16
.row_loop:
    xor         offq, offq
    mov         remq, widthq
    lea          t2q, [srcq + src_strideq]
    cmp         remq, 8
    jl       .tail_check
.vec_loop:
    vmovdqu       m0, [srcq + offq]
    vmovdqu       m1, [t2q  + offq]
    vmovdqa       m2, [stateq + offq]
    vmovdqa       m3, [stateq + offq + 256]
    vmovdqa       m4, [stateq + offq + 512]
    vmovdqa       m5, [stateq + offq + 768]
    LIFT97_INT_VEC m0, m2, m1, m12, psubd, 1
    LIFT97_INT_VEC m2, m3, m0, m13, psubd, 0
    LIFT97_INT_VEC m3, m4, m2, m14, paddd, 0
    LIFT97_INT_VEC m4, m5, m3, m15, paddd, 0
    vmovdqu [dst_eq + offq], m4
    vmovdqu [dst_oq + offq], m3
    vmovdqa [stateq + offq],       m1
    vmovdqa [stateq + offq + 256], m0
    vmovdqa [stateq + offq + 512], m2
    vmovdqa [stateq + offq + 768], m3
    add         offq, 32
    sub         remq, 8
    cmp         remq, 8
    jge      .vec_loop
.tail_check:
    test        remq, remq
    jz       .next_row
.sc_loop:
    movsxd       t0q, dword [stateq + offq]
    movsxd       t1q, dword [t2q + offq]
    mov [stateq + offq], t1d
    vmovd        xm0, t0d
    add          t0q, t1q
    mov          t1q, t0q
    imul         t0q, 38413
    add          t0q, 32768
    sar          t0q, 16
    add          t0d, t1d
    mov          t1d, [srcq + offq]
    sub          t1d, t0d
    movsxd       t0q, dword [stateq + offq + 256]
    mov [stateq + offq + 256], t1d
    vmovd        xm1, t0d
    movsxd       t1q, t1d
    add          t0q, t1q
    imul         t0q, 3472
    add          t0q, 32768
    sar          t0q, 16
    vmovd        t1d, xm0
    sub          t1d, t0d
    movsxd       t0q, dword [stateq + offq + 512]
    mov [stateq + offq + 512], t1d
    vmovd        xm0, t0d
    movsxd       t1q, t1d
    add          t0q, t1q
    imul         t0q, 57862
    add          t0q, 32768
    sar          t0q, 16
    vmovd        t1d, xm1
    add          t1d, t0d
    mov [dst_oq + offq], t1d
    movsxd       t0q, dword [stateq + offq + 768]
    mov [stateq + offq + 768], t1d
    movsxd       t1q, t1d
    add          t0q, t1q
    imul         t0q, 29066
    add          t0q, 32768
    sar          t0q, 16
    vmovd        t1d, xm0
    add          t1d, t0d
    mov [dst_eq + offq], t1d
    add         offq, 4
    dec         remq
    jnz      .sc_loop
.next_row:
    add         srcq, src2q
    add       dst_eq, dst_strideq
    add       dst_oq, dst_strideq
    dec     n_itersd
    jnz      .row_loop
.ret:
    RET

;***************************************************************************
; ff_dwt_preshift_97_avx2(int32_t *data, ptrdiff_t stride, int width, int height)
;***************************************************************************
cglobal dwt_preshift_97, 4, 7, 2, data, stride, w, h, off, rem, tmp
    test          hd, hd
    jle      .ret
    test          wd, wd
    jle      .ret
    mov           wd, wd
align 16
.row_loop:
    xor         offq, offq
    mov         remq, wq
    cmp         remq, 16
    jl       .chk8
.vec16:
    vmovdqu       m0, [dataq + offq]
    vmovdqu       m1, [dataq + offq + 32]
    vpslld        m0, m0, 8
    vpslld        m1, m1, 8
    vmovdqu [dataq + offq],      m0
    vmovdqu [dataq + offq + 32], m1
    add         offq, 64
    sub         remq, 16
    cmp         remq, 16
    jge      .vec16
.chk8:
    cmp         remq, 8
    jl       .tail
    vmovdqu       m0, [dataq + offq]
    vpslld        m0, m0, 8
    vmovdqu [dataq + offq], m0
    add         offq, 32
    sub         remq, 8
.tail:
    test        remq, remq
    jz       .next_row
.sc:
    shl  dword [dataq + offq], 8
    add         offq, 4
    dec         remq
    jnz      .sc
.next_row:
    add        dataq, strideq
    dec           hd
    jnz      .row_loop
.ret:
    RET

;***************************************************************************
; ff_dwt_unshift_97_avx2(int32_t *data, int len)
;***************************************************************************
cglobal dwt_unshift_97, 2, 4, 3, data, len, off, tmp
    test        lend, lend
    jle      .ret
    mov         lend, lend
    xor         offq, offq
    cmp         lenq, 8
    jl       .tail
    vmovdqa       m2, [pd_128]
    cmp         lenq, 16
    jl       .chk8
align 16
.vec16:
    vmovdqu       m0, [dataq + offq]
    vmovdqu       m1, [dataq + offq + 32]
    vpaddd        m0, m0, m2
    vpaddd        m1, m1, m2
    vpsrad        m0, m0, 8
    vpsrad        m1, m1, 8
    vmovdqu [dataq + offq],      m0
    vmovdqu [dataq + offq + 32], m1
    add         offq, 64
    sub         lenq, 16
    cmp         lenq, 16
    jge      .vec16
.chk8:
    cmp         lenq, 8
    jl       .tail
    vmovdqu       m0, [dataq + offq]
    vpaddd        m0, m0, m2
    vpsrad        m0, m0, 8
    vmovdqu [dataq + offq], m0
    add         offq, 32
    sub         lenq, 8
.tail:
    test        lenq, lenq
    jz       .ret
.sc:
    mov         tmpd, [dataq + offq]
    add         tmpd, 128
    sar         tmpd, 8
    mov [dataq + offq], tmpd
    add         offq, 4
    dec         lenq
    jnz      .sc
.ret:
    RET

;***************************************************************************
; ff_cblk_quant_prep_53_avx2(dst_data, dst_flags, col_or, t1_stride,
;                            src, src_stride, width, height)
;***************************************************************************
cglobal cblk_quant_prep_53, 8, 14, 11, ddata, dflags, color, t1s, src, srcs, w, h, t1sb, ycnt, off, rem, t0, t1
    test          wd, wd
    jle      .ret_zero
    test          hd, hd
    jle      .ret_zero
    mov           wd, wd
    mov           hd, hd
    shl        srcsq, 2
    lea        t1sbq, [t1sq*2]           ; flags row stride in bytes
    shl         t1sq, 2                  ; data  row stride in bytes

    ; Zero top guard row (w + 2 uint16s) and bottom guard row at row (h + 1)
    lea          t0q, [hq + 1]
    imul         t0q, t1sbq
    add          t0q, dflagsq            ; bottom guard row ptr
    vpxor         m9, m9, m9             ; m9 = 0
    vpxor         m8, m8, m8             ; m8 = max_val accumulator
    vpxor        m10, m10, m10           ; xm10 = scalar max_val accumulator

    cmp           wd, 16
    jne      .gen_zero_guards

    ; Fast path: width == 16 (36 bytes = 32 + 4 for top/bottom guards)
    vmovdqu [dflagsq],      m9
    mov   dword [dflagsq + 32], 0
    vmovdqu [t0q],          m9
    mov   dword [t0q + 32], 0
    add      dflagsq, t1sbq              ; row 1

.w16_stripe_loop:
    mov        ycntd, 4
    cmp           hd, 4
    cmovl      ycntd, hd
    sub           hd, ycntd
    vpxor         m6, m6, m6             ; col_or[0..7]
    vpxor         m7, m7, m7             ; col_or[8..15]
align 16
.w16_row_loop:
    vmovdqu       m0, [srcq]
    vmovdqu       m1, [srcq + 32]
    vpslld        m0, m0, 6
    vpslld        m1, m1, 6
    vpcmpgtd      m2, m9, m0             ; 0 > q0
    vpcmpgtd      m3, m9, m1             ; 0 > q1
    vpackssdw     m2, m2, m3
    vpermq        m2, m2, 0xD8
    vpsllw        m2, m2, 15             ; 0x8000 where q < 0
    mov word [dflagsq], 0
    vmovdqu [dflagsq + 2], m2
    mov word [dflagsq + 34], 0
    vpabsd        m0, m0
    vpabsd        m1, m1
    vmovdqu [ddataq],      m0
    vmovdqu [ddataq + 32], m1
    vpord         m6, m6, m0
    vpord         m7, m7, m1
    vpmaxsd       m8, m8, m0
    vpmaxsd       m8, m8, m1
    add         srcq, srcsq
    add       ddataq, t1sq
    add      dflagsq, t1sbq
    dec        ycntd
    jnz      .w16_row_loop
    vmovdqu [colorq],      m6
    vmovdqu [colorq + 32], m7
    add       colorq, 256
    test          hd, hd
    jnz      .w16_stripe_loop
    jmp      .reduce_max

.gen_zero_guards:
    lea         remq, [wq + 2]
    xor         offq, offq
    cmp         remq, 16
    jl       .zg_sc
.zg_vec:
    vmovdqu [dflagsq + offq], m9
    vmovdqu [t0q     + offq], m9
    add         offq, 32
    sub         remq, 16
    cmp         remq, 16
    jge      .zg_vec
.zg_sc:
    test        remq, remq
    jz       .zg_done
.zg_sc_loop:
    mov word [dflagsq + offq], 0
    mov word [t0q     + offq], 0
    add         offq, 2
    dec         remq
    jnz      .zg_sc_loop
.zg_done:
    add      dflagsq, t1sbq

.gen_stripe_loop:
    mov        ycntd, 4
    cmp           hd, 4
    cmovl      ycntd, hd
    sub           hd, ycntd
    ; Zero col_or[0..w-1]
    xor         offq, offq
    mov         remq, wq
    cmp         remq, 8
    jl       .zco_sc
.zco_vec:
    vmovdqu [colorq + offq], m9
    add         offq, 32
    sub         remq, 8
    cmp         remq, 8
    jge      .zco_vec
.zco_sc:
    test        remq, remq
    jz       .gen_row_loop
.zco_sc_loop:
    mov dword [colorq + offq], 0
    add         offq, 4
    dec         remq
    jnz      .zco_sc_loop

.gen_row_loop:
    mov word [dflagsq], 0
    mov word [dflagsq + wq*2 + 2], 0
    xor         offq, offq
    mov         remq, wq
    cmp         remq, 8
    jl       .gen_col_tail
.gen_col_vec:
    vmovdqu       m0, [srcq + offq*4]
    vpslld        m0, m0, 6
    vpcmpgtd      m2, m9, m0
    vextracti128 xm3, m2, 1
    vpackssdw    xm2, xm2, xm3
    vpsllw       xm2, xm2, 15
    vmovdqu [dflagsq + offq*2 + 2], xm2
    vpabsd        m0, m0
    vmovdqu [ddataq + offq*4], m0
    vpord         m1, m0, [colorq + offq*4]
    vmovdqu [colorq + offq*4], m1
    vpmaxsd       m8, m8, m0
    add         offq, 8
    sub         remq, 8
    cmp         remq, 8
    jge      .gen_col_vec
.gen_col_tail:
    test        remq, remq
    jz       .gen_row_next
.gen_col_sc:
    mov          t0d, [srcq + offq*4]
    shl          t0d, 6
    mov          t1d, t0d
    sar          t1d, 31
    and          t1d, 0x8000
    mov [dflagsq + offq*2 + 2], t1w
    mov          t1d, t0d
    neg          t1d
    cmovl        t1d, t0d                ; abs(q) (wrapping on INT32_MIN)
    mov [ddataq + offq*4], t1d
    or  [colorq + offq*4], t1d
    vmovd        xm0, t1d
    vpmaxsd     xm10, xm10, xm0
    add         offq, 1
    dec         remq
    jnz      .gen_col_sc
.gen_row_next:
    add         srcq, srcsq
    add       ddataq, t1sq
    add      dflagsq, t1sbq
    dec        ycntd
    jnz      .gen_row_loop
    add       colorq, 256
    test          hd, hd
    jnz      .gen_stripe_loop

.reduce_max:
    vextracti128 xm0, m8, 1
    vpmaxsd      xm8, xm8, xm0
    vpshufd      xm0, xm8, 0x4E
    vpmaxsd      xm8, xm8, xm0
    vpshufd      xm0, xm8, 0xB1
    vpmaxsd      xm8, xm8, xm0
    vpmaxsd      xm8, xm8, xm10
    vmovd        eax, xm8
    RET
.ret_zero:
    xor          eax, eax
    RET

;***************************************************************************
; ff_cblk_quant_prep_97_avx2(dst_data, dst_flags, col_or, t1_stride,
;                            src, src_stride, width, height, multiplier)
;***************************************************************************
cglobal cblk_quant_prep_97, 9, 14, 12, ddata, dflags, color, t1s, src, srcs, w, h, mult, ycnt, off, rem, t0, t1
    test          wd, wd
    jle      .ret_zero
    test          hd, hd
    jle      .ret_zero
    mov           wd, wd
    mov           hd, hd
    movsxd     multq, multd
    vmovd       xm10, multd
    vpbroadcastd m10, xm10               ; m10 = multiplier
    shl        srcsq, 2
    shl         t1sq, 1                  ; t1sq = flags stride in bytes (2*t1s); data stride = 2*t1sq

    lea          t0q, [hq + 1]
    imul         t0q, t1sq
    add          t0q, dflagsq
    vpxor         m9, m9, m9             ; zero
    vpxor         m8, m8, m8             ; max_val vec
    vpxor        m11, m11, m11           ; scalar max_val in xm11

    cmp           wd, 16
    jne      .gen_zero_guards

    ; Fast path: width == 16
    vmovdqu [dflagsq],      m9
    mov   dword [dflagsq + 32], 0
    vmovdqu [t0q],          m9
    mov   dword [t0q + 32], 0
    add      dflagsq, t1sq

.w16_stripe_loop:
    mov        ycntd, 4
    cmp           hd, 4
    cmovl      ycntd, hd
    sub           hd, ycntd
    vpxor         m6, m6, m6             ; col_or[0..7]
    vpxor         m7, m7, m7             ; col_or[8..15]
align 16
.w16_row_loop:
    ; Quantize cols 0..7 -> m0
    vmovdqu       m0, [srcq]
    vpmuldq       m4, m0, m10
    vpsrlq        m5, m0, 32
    vpmuldq       m5, m5, m10
    vpsrlq        m4, m4, 9
    vpsllq        m5, m5, 23
    vpblendd      m0, m4, m5, 0xAA
    ; Quantize cols 8..15 -> m1
    vmovdqu       m1, [srcq + 32]
    vpmuldq       m4, m1, m10
    vpsrlq        m5, m1, 32
    vpmuldq       m5, m5, m10
    vpsrlq        m4, m4, 9
    vpsllq        m5, m5, 23
    vpblendd      m1, m4, m5, 0xAA

    vpcmpgtd      m2, m9, m0
    vpcmpgtd      m3, m9, m1
    vpackssdw     m2, m2, m3
    vpermq        m2, m2, 0xD8
    vpsllw        m2, m2, 15
    mov word [dflagsq], 0
    vmovdqu [dflagsq + 2], m2
    mov word [dflagsq + 34], 0

    vpabsd        m0, m0
    vpabsd        m1, m1
    vmovdqu [ddataq],      m0
    vmovdqu [ddataq + 32], m1
    vpord         m6, m6, m0
    vpord         m7, m7, m1
    vpmaxsd       m8, m8, m0
    vpmaxsd       m8, m8, m1

    add         srcq, srcsq
    lea       ddataq, [ddataq + t1sq*2]
    add      dflagsq, t1sq
    dec        ycntd
    jnz      .w16_row_loop
    vmovdqu [colorq],      m6
    vmovdqu [colorq + 32], m7
    add       colorq, 256
    test          hd, hd
    jnz      .w16_stripe_loop
    jmp      .reduce_max

.gen_zero_guards:
    lea         remq, [wq + 2]
    xor         offq, offq
    cmp         remq, 16
    jl       .zg_sc
.zg_vec:
    vmovdqu [dflagsq + offq], m9
    vmovdqu [t0q     + offq], m9
    add         offq, 32
    sub         remq, 16
    cmp         remq, 16
    jge      .zg_vec
.zg_sc:
    test        remq, remq
    jz       .zg_done
.zg_sc_loop:
    mov word [dflagsq + offq], 0
    mov word [t0q     + offq], 0
    add         offq, 2
    dec         remq
    jnz      .zg_sc_loop
.zg_done:
    add      dflagsq, t1sq

.gen_stripe_loop:
    mov        ycntd, 4
    cmp           hd, 4
    cmovl      ycntd, hd
    sub           hd, ycntd
    xor         offq, offq
    mov         remq, wq
    cmp         remq, 8
    jl       .zco_sc
.zco_vec:
    vmovdqu [colorq + offq], m9
    add         offq, 32
    sub         remq, 8
    cmp         remq, 8
    jge      .zco_vec
.zco_sc:
    test        remq, remq
    jz       .gen_row_loop
.zco_sc_loop:
    mov dword [colorq + offq], 0
    add         offq, 4
    dec         remq
    jnz      .zco_sc_loop

.gen_row_loop:
    mov word [dflagsq], 0
    mov word [dflagsq + wq*2 + 2], 0
    xor         offq, offq
    mov         remq, wq
    cmp         remq, 8
    jl       .gen_col_tail
.gen_col_vec:
    vmovdqu       m0, [srcq + offq*4]
    vpmuldq       m4, m0, m10
    vpsrlq        m5, m0, 32
    vpmuldq       m5, m5, m10
    vpsrlq        m4, m4, 9
    vpsllq        m5, m5, 23
    vpblendd      m0, m4, m5, 0xAA
    vpcmpgtd      m2, m9, m0
    vextracti128 xm3, m2, 1
    vpackssdw    xm2, xm2, xm3
    vpsllw       xm2, xm2, 15
    vmovdqu [dflagsq + offq*2 + 2], xm2
    vpabsd        m0, m0
    vmovdqu [ddataq + offq*4], m0
    vpord         m1, m0, [colorq + offq*4]
    vmovdqu [colorq + offq*4], m1
    vpmaxsd       m8, m8, m0
    add         offq, 8
    sub         remq, 8
    cmp         remq, 8
    jge      .gen_col_vec
.gen_col_tail:
    test        remq, remq
    jz       .gen_row_next
.gen_col_sc:
    movsxd       t0q, dword [srcq + offq*4]
    imul         t0q, multq
    sar          t0q, 9
    mov          t1d, t0d
    sar          t1d, 31
    and          t1d, 0x8000
    mov [dflagsq + offq*2 + 2], t1w
    mov          t1d, t0d
    neg          t1d
    cmovl        t1d, t0d
    mov [ddataq + offq*4], t1d
    or  [colorq + offq*4], t1d
    vmovd        xm0, t1d
    vpmaxsd     xm11, xm11, xm0
    add         offq, 1
    dec         remq
    jnz      .gen_col_sc
.gen_row_next:
    add         srcq, srcsq
    lea       ddataq, [ddataq + t1sq*2]
    add      dflagsq, t1sq
    dec        ycntd
    jnz      .gen_row_loop
    add       colorq, 256
    test          hd, hd
    jnz      .gen_stripe_loop

.reduce_max:
    vextracti128 xm0, m8, 1
    vpmaxsd      xm8, xm8, xm0
    vpshufd      xm0, xm8, 0x4E
    vpmaxsd      xm8, xm8, xm0
    vpshufd      xm0, xm8, 0xB1
    vpmaxsd      xm8, xm8, xm0
    vpmaxsd      xm8, xm8, xm11
    vmovd        eax, xm8
    RET
.ret_zero:
    xor          eax, eax
    RET

;***************************************************************************
; ff_copy_plane_8_avx2(int32_t *dst, const uint8_t *src,
;                      ptrdiff_t src_linesize, int width, int height, int bias)
;***************************************************************************
cglobal copy_plane_8, 6, 9, 3, dst, src, ls, w, h, bias, off, rem, tmp
    test          wd, wd
    jle      .ret
    test          hd, hd
    jle      .ret
    mov           wd, wd
    vmovd        xm2, biasd
    vpbroadcastd  m2, xm2
align 16
.row_loop:
    xor         offq, offq
    mov         remq, wq
    cmp         remq, 16
    jl       .chk8
.vec16:
    vpmovzxbd     m0, [srcq + offq]
    vpmovzxbd     m1, [srcq + offq + 8]
    vpsubd        m0, m0, m2
    vpsubd        m1, m1, m2
    vmovdqu [dstq],      m0
    vmovdqu [dstq + 32], m1
    add         offq, 16
    add         dstq, 64
    sub         remq, 16
    cmp         remq, 16
    jge      .vec16
.chk8:
    cmp         remq, 8
    jl       .tail
    vpmovzxbd     m0, [srcq + offq]
    vpsubd        m0, m0, m2
    vmovdqu [dstq], m0
    add         offq, 8
    add         dstq, 32
    sub         remq, 8
.tail:
    test        remq, remq
    jz       .next_row
.sc:
    movzx       tmpd, byte [srcq + offq]
    sub         tmpd, biasd
    mov       [dstq], tmpd
    add         offq, 1
    add         dstq, 4
    dec         remq
    jnz      .sc
.next_row:
    add         srcq, lsq
    dec           hd
    jnz      .row_loop
.ret:
    RET

;***************************************************************************
; ff_copy_plane_16_avx2(int32_t *dst, const uint16_t *src,
;                       ptrdiff_t src_linesize, int width, int height, int bias)
;***************************************************************************
cglobal copy_plane_16, 6, 9, 3, dst, src, ls, w, h, bias, off, rem, tmp
    test          wd, wd
    jle      .ret
    test          hd, hd
    jle      .ret
    mov           wd, wd
    vmovd        xm2, biasd
    vpbroadcastd  m2, xm2
align 16
.row_loop:
    xor         offq, offq
    mov         remq, wq
    cmp         remq, 16
    jl       .chk8
.vec16:
    vpmovzxwd     m0, [srcq + offq*2]
    vpmovzxwd     m1, [srcq + offq*2 + 16]
    vpsubd        m0, m0, m2
    vpsubd        m1, m1, m2
    vmovdqu [dstq],      m0
    vmovdqu [dstq + 32], m1
    add         offq, 16
    add         dstq, 64
    sub         remq, 16
    cmp         remq, 16
    jge      .vec16
.chk8:
    cmp         remq, 8
    jl       .tail
    vpmovzxwd     m0, [srcq + offq*2]
    vpsubd        m0, m0, m2
    vmovdqu [dstq], m0
    add         offq, 8
    add         dstq, 32
    sub         remq, 8
.tail:
    test        remq, remq
    jz       .next_row
.sc:
    movzx       tmpd, word [srcq + offq*2]
    sub         tmpd, biasd
    mov       [dstq], tmpd
    add         offq, 1
    add         dstq, 4
    dec         remq
    jnz      .sc
.next_row:
    add         srcq, lsq
    dec           hd
    jnz      .row_loop
.ret:
    RET

%if HAVE_AVX512_EXTERNAL
INIT_ZMM avx512

;***************************************************************************
; Helper macro for exact 64-bit fixed-point 9/7 lifting on 16x int32 lanes (ZMM).
; LIFT97_INT_ZMM dst, a, b, coeff, op (psubd/paddd), use_sum (0/1)
; Uses m11 = pq_32768, k1 = 0xAAAA; clobbers m6, m7, m8, m9.
;***************************************************************************
%macro LIFT97_INT_ZMM 6
    vpmuldq      m6, %2, %4
    vpmuldq      m7, %3, %4
    vpsrlq       m8, %2, 32
    vpsrlq       m9, %3, 32
    vpaddq       m6, m6, m7
    vpaddq       m6, m6, m11
    vpsrlq       m6, m6, 16
    vpmuldq      m7, m8, %4
    vpmuldq      m8, m9, %4
    vpaddq       m7, m7, m8
    vpaddq       m7, m7, m11
    vpsllq       m7, m7, 16
    vmovdqa32    m6{k1}, m7
%if %6
    vpaddd       m7, %2, %3
    v%5          %1, %1, m7
%endif
    v%5          %1, %1, m6
%endmacro

;***************************************************************************
; ff_dwt_hor_fwd_53_avx512(int32_t *data, int32_t *tmp, int len, int cas)
;***************************************************************************
cglobal dwt_hor_fwd_53, 4, 14, 7, data, tmp, len, cas, neven, nodd, ebuf, obuf, left, off, rem, t0, t1, datao
    cmp        lend, 1
    jl       .ret
    jg       .len_ge2
    test       casd, casd
    jz       .ret
    shl  dword [dataq], 1
    RET

.len_ge2:
    mov        lend, lend
    mov        casd, casd
    lea      nevend, [lenq + 1]
    sub      nevend, casd
    shr      nevend, 1
    lea       noddd, [lenq + casq]
    shr       noddd, 1
    lea       ebufq, [tmpq + 32]
    lea       obufq, [nevenq + 15]
    and       obufq, ~7
    lea       obufq, [ebufq + obufq*4]

    ; Pass 1: deinterleave data -> ebuf, obuf (16 pairs/iter via vpermt2d)
    vmovdqa32    m4, [pd_deint_even]
    vmovdqa32    m5, [pd_deint_odd]
    mov         t0q, dataq
    xor        offq, offq
    mov        remq, lenq
    shr        remq, 1
    test       casd, casd
    jnz      .deint_cas1

    cmp        remq, 16
    jl       .deint_c0_tail
align 16
.deint_c0_vec:
    vmovdqu32    m0, [t0q]
    vmovdqu32    m1, [t0q + 64]
    vmovdqa32    m2, m0
    vpermt2d     m2, m4, m1
    vpermt2d     m0, m5, m1
    vmovdqu32 [ebufq + offq], m2
    vmovdqu32 [obufq + offq], m0
    add         t0q, 128
    add        offq, 64
    sub        remq, 16
    cmp        remq, 16
    jge      .deint_c0_vec
.deint_c0_tail:
    test       remq, remq
    jz       .deint_c0_odd
.deint_c0_sc:
    mov         t1d, [t0q]
    mov [ebufq + offq], t1d
    mov         t1d, [t0q + 4]
    mov [obufq + offq], t1d
    add         t0q, 8
    add        offq, 4
    dec        remq
    jnz      .deint_c0_sc
.deint_c0_odd:
    test       lend, 1
    jz       .deint_done
    mov         t1d, [t0q]
    mov [ebufq + offq], t1d
    jmp      .deint_done

.deint_cas1:
    cmp        remq, 16
    jl       .deint_c1_tail
align 16
.deint_c1_vec:
    vmovdqu32    m0, [t0q]
    vmovdqu32    m1, [t0q + 64]
    vmovdqa32    m2, m0
    vpermt2d     m2, m4, m1
    vpermt2d     m0, m5, m1
    vmovdqu32 [obufq + offq], m2
    vmovdqu32 [ebufq + offq], m0
    add         t0q, 128
    add        offq, 64
    sub        remq, 16
    cmp        remq, 16
    jge      .deint_c1_vec
.deint_c1_tail:
    test       remq, remq
    jz       .deint_c1_odd
.deint_c1_sc:
    mov         t1d, [t0q]
    mov [obufq + offq], t1d
    mov         t1d, [t0q + 4]
    mov [ebufq + offq], t1d
    add         t0q, 8
    add        offq, 4
    dec        remq
    jnz      .deint_c1_sc
.deint_c1_odd:
    test       lend, 1
    jz       .deint_done
    mov         t1d, [t0q]
    mov [obufq + offq], t1d

.deint_done:
    mov         t0d, [ebufq]
    mov   [ebufq - 4], t0d
    mov         t0d, [ebufq + nevenq*4 - 4]
    mov [ebufq + nevenq*4], t0d

    lea       leftq, [ebufq - 4]
    test       casd, casd
    cmovz     leftq, ebufq
    lea      dataoq, [dataq + nevenq*4]

    ; Pass 2: obuf[k] -= (eleft[k] + eleft[k+1]) >> 1 -> obuf & data + n_even
    xor        offq, offq
    mov        remq, noddq
    cmp        remq, 16
    jl       .s1_chk8
align 16
.s1_vec:
    vmovdqu32    m0, [obufq + offq]
    vmovdqu32    m1, [leftq + offq]
    vmovdqu32    m2, [leftq + offq + 4]
    vpaddd       m1, m1, m2
    vpsrad       m1, m1, 1
    vpsubd       m0, m0, m1
    vmovdqu32 [obufq  + offq], m0
    vmovdqu32 [dataoq + offq], m0
    add        offq, 64
    sub        remq, 16
    cmp        remq, 16
    jge      .s1_vec
.s1_chk8:
    cmp        remq, 8
    jl       .s1_tail
    vmovdqu     ym0, [obufq + offq]
    vmovdqu     ym1, [leftq + offq]
    vmovdqu     ym2, [leftq + offq + 4]
    vpaddd      ym1, ym1, ym2
    vpsrad      ym1, ym1, 1
    vpsubd      ym0, ym0, ym1
    vmovdqu [obufq  + offq], ym0
    vmovdqu [dataoq + offq], ym0
    add        offq, 32
    sub        remq, 8
.s1_tail:
    test       remq, remq
    jz       .s1_done
.s1_sc:
    mov         t0d, [leftq + offq]
    add         t0d, [leftq + offq + 4]
    sar         t0d, 1
    mov         t1d, [obufq + offq]
    sub         t1d, t0d
    mov [obufq  + offq], t1d
    mov [dataoq + offq], t1d
    add        offq, 4
    dec        remq
    jnz      .s1_sc
.s1_done:
    mov         t0d, [obufq]
    mov   [obufq - 4], t0d
    mov         t0d, [obufq + noddq*4 - 4]
    mov [obufq + noddq*4], t0d

    lea       leftq, [obufq - 4]
    test       casd, casd
    cmovnz    leftq, obufq

    ; Pass 3: data[k] = ebuf[k] + ((oleft[k] + oleft[k+1] + 2) >> 2)
    vmovdqa32    m6, [pd_2]
    xor        offq, offq
    mov        remq, nevenq
    cmp        remq, 16
    jl       .s2_chk8
align 16
.s2_vec:
    vmovdqu32    m0, [ebufq + offq]
    vmovdqu32    m1, [leftq + offq]
    vmovdqu32    m2, [leftq + offq + 4]
    vpaddd       m1, m1, m2
    vpaddd       m1, m1, m6
    vpsrad       m1, m1, 2
    vpaddd       m0, m0, m1
    vmovdqu32 [dataq + offq], m0
    add        offq, 64
    sub        remq, 16
    cmp        remq, 16
    jge      .s2_vec
.s2_chk8:
    cmp        remq, 8
    jl       .s2_tail
    vmovdqu     ym0, [ebufq + offq]
    vmovdqu     ym1, [leftq + offq]
    vmovdqu     ym2, [leftq + offq + 4]
    vpaddd      ym1, ym1, ym2
    vpaddd      ym1, ym1, ym6
    vpsrad      ym1, ym1, 2
    vpaddd      ym0, ym0, ym1
    vmovdqu [dataq + offq], ym0
    add        offq, 32
    sub        remq, 8
.s2_tail:
    test       remq, remq
    jz       .ret
.s2_sc:
    mov         t0d, [leftq + offq]
    add         t0d, [leftq + offq + 4]
    add         t0d, 2
    sar         t0d, 2
    add         t0d, [ebufq + offq]
    mov [dataq + offq], t0d
    add        offq, 4
    dec        remq
    jnz      .s2_sc
.ret:
    RET

;***************************************************************************
; ff_dwt_hor_fwd_97_int_avx512(int32_t *data, int32_t *tmp, int len, int cas)
;***************************************************************************
cglobal dwt_hor_fwd_97_int, 4, 14, 13, data, tmp, len, cas, neven, nodd, ebuf, obuf, eleft, oleft, off, rem, t0, t1
    cmp        lend, 1
    jl       .ret
    jg       .len_ge2
    movsxd      t0q, dword [dataq]
    test       casd, casd
    jnz      .len1_c1
    imul        t0q, 80621
    add         t0q, 32768
    sar         t0q, 16
    mov     [dataq], t0d
    RET
.len1_c1:
    imul        t0q, 53274
    add         t0q, 16384
    sar         t0q, 15
    mov     [dataq], t0d
    RET

.len_ge2:
    mov        lend, lend
    mov        casd, casd
    lea      nevend, [lenq + 1]
    sub      nevend, casd
    shr      nevend, 1
    lea       noddd, [lenq + casq]
    shr       noddd, 1
    lea       ebufq, [tmpq + 32]
    lea       obufq, [nevenq + 15]
    and       obufq, ~7
    lea       obufq, [ebufq + obufq*4]

    vmovdqa32    m4, [pd_deint_even]
    vmovdqa32    m5, [pd_deint_odd]
    mov         t0q, dataq
    xor        offq, offq
    mov        remq, lenq
    shr        remq, 1
    test       casd, casd
    jnz      .deint_cas1

    cmp        remq, 16
    jl       .deint_c0_tail
align 16
.deint_c0_vec:
    vmovdqu32    m0, [t0q]
    vmovdqu32    m1, [t0q + 64]
    vmovdqa32    m2, m0
    vpermt2d     m2, m4, m1
    vpermt2d     m0, m5, m1
    vmovdqu32 [ebufq + offq], m2
    vmovdqu32 [obufq + offq], m0
    add         t0q, 128
    add        offq, 64
    sub        remq, 16
    cmp        remq, 16
    jge      .deint_c0_vec
.deint_c0_tail:
    test       remq, remq
    jz       .deint_c0_odd
.deint_c0_sc:
    mov         t1d, [t0q]
    mov [ebufq + offq], t1d
    mov         t1d, [t0q + 4]
    mov [obufq + offq], t1d
    add         t0q, 8
    add        offq, 4
    dec        remq
    jnz      .deint_c0_sc
.deint_c0_odd:
    test       lend, 1
    jz       .deint_done
    mov         t1d, [t0q]
    mov [ebufq + offq], t1d
    jmp      .deint_done

.deint_cas1:
    cmp        remq, 16
    jl       .deint_c1_tail
align 16
.deint_c1_vec:
    vmovdqu32    m0, [t0q]
    vmovdqu32    m1, [t0q + 64]
    vmovdqa32    m2, m0
    vpermt2d     m2, m4, m1
    vpermt2d     m0, m5, m1
    vmovdqu32 [obufq + offq], m2
    vmovdqu32 [ebufq + offq], m0
    add         t0q, 128
    add        offq, 64
    sub        remq, 16
    cmp        remq, 16
    jge      .deint_c1_vec
.deint_c1_tail:
    test       remq, remq
    jz       .deint_c1_odd
.deint_c1_sc:
    mov         t1d, [t0q]
    mov [obufq + offq], t1d
    mov         t1d, [t0q + 4]
    mov [ebufq + offq], t1d
    add         t0q, 8
    add        offq, 4
    dec        remq
    jnz      .deint_c1_sc
.deint_c1_odd:
    test       lend, 1
    jz       .deint_done
    mov         t1d, [t0q]
    mov [obufq + offq], t1d

.deint_done:
    lea      eleftq, [ebufq - 4]
    test       casd, casd
    cmovz    eleftq, ebufq
    lea      oleftq, [obufq - 4]
    test       casd, casd
    cmovnz   oleftq, obufq

    mov         t0d, 0xAAAA
    kmovw        k1, t0d
    vmovdqa64   m11, [pq_32768]

    ; Step 1: ALPHA
    mov         t0d, [ebufq]
    mov   [ebufq - 4], t0d
    mov         t0d, [ebufq + nevenq*4 - 4]
    mov [ebufq + nevenq*4], t0d
    vmovdqa32   m12, [pd_i_alpha]
    xor        offq, offq
    mov        remq, noddq
    cmp        remq, 16
    jl       .s1_tail
align 16
.s1_vec:
    vmovdqu32    m0, [obufq  + offq]
    vmovdqu32    m1, [eleftq + offq]
    vmovdqu32    m2, [eleftq + offq + 4]
    LIFT97_INT_ZMM m0, m1, m2, m12, psubd, 1
    vmovdqu32 [obufq + offq], m0
    add        offq, 64
    sub        remq, 16
    cmp        remq, 16
    jge      .s1_vec
.s1_tail:
    test       remq, remq
    jz       .s1_done
.s1_sc:
    movsxd      t0q, dword [eleftq + offq]
    movsxd      t1q, dword [eleftq + offq + 4]
    add         t0q, t1q
    mov         t1q, t0q
    imul        t0q, 38413
    add         t0q, 32768
    sar         t0q, 16
    add         t0d, t1d
    mov         t1d, [obufq + offq]
    sub         t1d, t0d
    mov [obufq + offq], t1d
    add        offq, 4
    dec        remq
    jnz      .s1_sc
.s1_done:

    ; Step 2: BETA
    mov         t0d, [obufq]
    mov   [obufq - 4], t0d
    mov         t0d, [obufq + noddq*4 - 4]
    mov [obufq + noddq*4], t0d
    vmovdqa32   m12, [pd_i_beta]
    xor        offq, offq
    mov        remq, nevenq
    cmp        remq, 16
    jl       .s2_tail
align 16
.s2_vec:
    vmovdqu32    m0, [ebufq  + offq]
    vmovdqu32    m1, [oleftq + offq]
    vmovdqu32    m2, [oleftq + offq + 4]
    LIFT97_INT_ZMM m0, m1, m2, m12, psubd, 0
    vmovdqu32 [ebufq + offq], m0
    add        offq, 64
    sub        remq, 16
    cmp        remq, 16
    jge      .s2_vec
.s2_tail:
    test       remq, remq
    jz       .s2_done
.s2_sc:
    movsxd      t0q, dword [oleftq + offq]
    movsxd      t1q, dword [oleftq + offq + 4]
    add         t0q, t1q
    imul        t0q, 3472
    add         t0q, 32768
    sar         t0q, 16
    mov         t1d, [ebufq + offq]
    sub         t1d, t0d
    mov [ebufq + offq], t1d
    add        offq, 4
    dec        remq
    jnz      .s2_sc
.s2_done:

    ; Step 3: GAMMA -> obuf & data + n_even
    mov         t0d, [ebufq]
    mov   [ebufq - 4], t0d
    mov         t0d, [ebufq + nevenq*4 - 4]
    mov [ebufq + nevenq*4], t0d
    vmovdqa32   m12, [pd_i_gamma]
    lea        tmpq, [dataq + nevenq*4]
    xor        offq, offq
    mov        remq, noddq
    cmp        remq, 16
    jl       .s3_tail
align 16
.s3_vec:
    vmovdqu32    m0, [obufq  + offq]
    vmovdqu32    m1, [eleftq + offq]
    vmovdqu32    m2, [eleftq + offq + 4]
    LIFT97_INT_ZMM m0, m1, m2, m12, paddd, 0
    vmovdqu32 [obufq + offq], m0
    vmovdqu32 [tmpq  + offq], m0
    add        offq, 64
    sub        remq, 16
    cmp        remq, 16
    jge      .s3_vec
.s3_tail:
    test       remq, remq
    jz       .s3_done
.s3_sc:
    movsxd      t0q, dword [eleftq + offq]
    movsxd      t1q, dword [eleftq + offq + 4]
    add         t0q, t1q
    imul        t0q, 57862
    add         t0q, 32768
    sar         t0q, 16
    add         t0d, [obufq + offq]
    mov [obufq + offq], t0d
    mov [tmpq  + offq], t0d
    add        offq, 4
    dec        remq
    jnz      .s3_sc
.s3_done:

    ; Step 4: DELTA -> data[0..n_even-1]
    mov         t0d, [obufq]
    mov   [obufq - 4], t0d
    mov         t0d, [obufq + noddq*4 - 4]
    mov [obufq + noddq*4], t0d
    vmovdqa32   m12, [pd_i_delta]
    xor        offq, offq
    mov        remq, nevenq
    cmp        remq, 16
    jl       .s4_tail
align 16
.s4_vec:
    vmovdqu32    m0, [ebufq  + offq]
    vmovdqu32    m1, [oleftq + offq]
    vmovdqu32    m2, [oleftq + offq + 4]
    LIFT97_INT_ZMM m0, m1, m2, m12, paddd, 0
    vmovdqu32 [dataq + offq], m0
    add        offq, 64
    sub        remq, 16
    cmp        remq, 16
    jge      .s4_vec
.s4_tail:
    test       remq, remq
    jz       .ret
.s4_sc:
    movsxd      t0q, dword [oleftq + offq]
    movsxd      t1q, dword [oleftq + offq + 4]
    add         t0q, t1q
    imul        t0q, 29066
    add         t0q, 32768
    sar         t0q, 16
    add         t0d, [ebufq + offq]
    mov [dataq + offq], t0d
    add        offq, 4
    dec        remq
    jnz      .s4_sc
.ret:
    RET

;***************************************************************************
; 4-row register-blocked forward vertical DWT macros (AVX-512, 16 cols/iter)
;***************************************************************************
%macro VER_FWD53_ROW_ZMM 8
    vmovdqu32    %3, [%5]
    vmovdqu32    %4, [%5 + %6]
    vpaddd       m4, %1, %4
    vpsrad       m4, m4, 1
    vpsubd       %3, %3, m4
    vpaddd       m5, %2, %3
    vpaddd       m5, m5, m6
    vpsrad       m5, m5, 2
    vpaddd       %1, %1, m5
    vmovdqu32  [%7], %1
    vmovdqu32  [%8], %3
%endmacro

%macro VER_FWD97I_ROW_ZMM 10
    vmovdqu32    %5, [%7]
    vmovdqu32    %6, [%7 + %8]
    LIFT97_INT_ZMM %5, %1, %6, m12, psubd, 1
    LIFT97_INT_ZMM %1, %2, %5, m13, psubd, 0
    LIFT97_INT_ZMM %2, %3, %1, m14, paddd, 0
    LIFT97_INT_ZMM %3, %4, %2, m15, paddd, 0
    vmovdqu32  [%9], %3
    vmovdqu32 [%10], %2
%endmacro

;***************************************************************************
; ff_dwt_ver_fwd_53_loop_avx512(src, src_stride, dst_e, dst_o, dst_stride, state, width, n_iters)
;***************************************************************************
cglobal dwt_ver_fwd_53_loop, 8, 14, 7, src, src_stride, dst_e, dst_o, dst_stride, state, width, n_iters, src2, off, rem, t0, t1, t2
    test    n_itersd, n_itersd
    jle      .ret
    test      widthd, widthd
    jle      .ret
    mov       widthd, widthd
    vmovdqa32     m6, [pd_2]
    lea        src2q, [src_strideq*2]

    cmp       widthq, 16
    jl       .row_loop
    cmp     n_itersd, 4
    jl       .row_loop

align 16
.row4_loop:
    xor         offq, offq
    mov         remq, widthq
align 16
.vec4_loop:
    lea          t0q, [srcq   + offq]
    lea          t1q, [dst_eq + offq]
    lea          t2q, [dst_oq + offq]
    vmovdqu32     m2, [stateq + offq]
    vmovdqu32     m3, [stateq + offq + 256]

    VER_FWD53_ROW_ZMM m2, m3, m0, m1, t0q, src_strideq, t1q, t2q
    add          t0q, src2q
    add          t1q, dst_strideq
    add          t2q, dst_strideq

    VER_FWD53_ROW_ZMM m1, m0, m2, m3, t0q, src_strideq, t1q, t2q
    add          t0q, src2q
    add          t1q, dst_strideq
    add          t2q, dst_strideq

    VER_FWD53_ROW_ZMM m3, m2, m1, m0, t0q, src_strideq, t1q, t2q
    add          t0q, src2q
    add          t1q, dst_strideq
    add          t2q, dst_strideq

    VER_FWD53_ROW_ZMM m0, m1, m3, m2, t0q, src_strideq, t1q, t2q

    vmovdqu32 [stateq + offq],       m2
    vmovdqu32 [stateq + offq + 256], m3
    add         offq, 64
    sub         remq, 16
    cmp         remq, 16
    jge      .vec4_loop

    test        remq, remq
    jz       .row4_next

    push       src2q
    mov        src2q, 4
.row4_sc_rows:
    push        offq
    push        remq
.row4_sc_cols:
    mov          t0d, [stateq + offq]
    lea          t1q, [srcq + src_strideq]
    mov          t1d, [t1q + offq]
    mov [stateq + offq], t1d
    add          t1d, t0d
    sar          t1d, 1
    mov          t2d, [srcq + offq]
    sub          t2d, t1d
    mov          t1d, [stateq + offq + 256]
    mov [stateq + offq + 256], t2d
    add          t1d, t2d
    add          t1d, 2
    sar          t1d, 2
    add          t0d, t1d
    mov [dst_eq + offq], t0d
    mov [dst_oq + offq], t2d
    add         offq, 4
    dec         remq
    jnz      .row4_sc_cols
    pop         remq
    pop         offq
    lea         srcq, [srcq + src_strideq*2]
    add       dst_eq, dst_strideq
    add       dst_oq, dst_strideq
    dec        src2q
    jnz      .row4_sc_rows
    pop        src2q
    sub     n_itersd, 4
    cmp     n_itersd, 4
    jge      .row4_loop
    jmp      .check_1row

.row4_next:
    lea         srcq, [srcq   + src2q*4]
    lea       dst_eq, [dst_eq + dst_strideq*4]
    lea       dst_oq, [dst_oq + dst_strideq*4]
    sub     n_itersd, 4
    cmp     n_itersd, 4
    jge      .row4_loop

.check_1row:
    test    n_itersd, n_itersd
    jle      .ret

align 16
.row_loop:
    xor         offq, offq
    mov         remq, widthq
    lea          t0q, [srcq + src_strideq]
    cmp         remq, 16
    jl       .chk8
.vec_loop:
    vmovdqu32     m0, [srcq + offq]
    vmovdqu32     m1, [t0q  + offq]
    vmovdqu32     m2, [stateq + offq]
    vmovdqu32     m3, [stateq + offq + 256]
    vpaddd        m4, m2, m1
    vpsrad        m4, m4, 1
    vpsubd        m0, m0, m4
    vpaddd        m5, m3, m0
    vpaddd        m5, m5, m6
    vpsrad        m5, m5, 2
    vpaddd        m2, m2, m5
    vmovdqu32 [dst_eq + offq], m2
    vmovdqu32 [dst_oq + offq], m0
    vmovdqu32 [stateq + offq],       m1
    vmovdqu32 [stateq + offq + 256], m0
    add         offq, 64
    sub         remq, 16
    cmp         remq, 16
    jge      .vec_loop
.chk8:
    cmp         remq, 8
    jl       .tail_check
    vmovdqu      ym0, [srcq + offq]
    vmovdqu      ym1, [t0q  + offq]
    vmovdqu      ym2, [stateq + offq]
    vmovdqu      ym3, [stateq + offq + 256]
    vpaddd       ym4, ym2, ym1
    vpsrad       ym4, ym4, 1
    vpsubd       ym0, ym0, ym4
    vpaddd       ym5, ym3, ym0
    vpaddd       ym5, ym5, ym6
    vpsrad       ym5, ym5, 2
    vpaddd       ym2, ym2, ym5
    vmovdqu [dst_eq + offq], ym2
    vmovdqu [dst_oq + offq], ym0
    vmovdqu [stateq + offq],       ym1
    vmovdqu [stateq + offq + 256], ym0
    add         offq, 32
    sub         remq, 8
.tail_check:
    test        remq, remq
    jz       .next_row
.sc_loop:
    mov          t1d, [stateq + offq]
    mov          t2d, [t0q + offq]
    mov [stateq + offq], t2d
    add          t2d, t1d
    sar          t2d, 1
    mov          t0d, [srcq + offq]
    sub          t0d, t2d
    mov          t2d, [stateq + offq + 256]
    mov [stateq + offq + 256], t0d
    add          t2d, t0d
    add          t2d, 2
    sar          t2d, 2
    add          t1d, t2d
    mov [dst_eq + offq], t1d
    mov [dst_oq + offq], t0d
    lea          t0q, [srcq + src_strideq]
    add         offq, 4
    dec         remq
    jnz      .sc_loop
.next_row:
    add         srcq, src2q
    add       dst_eq, dst_strideq
    add       dst_oq, dst_strideq
    dec     n_itersd
    jnz      .row_loop
.ret:
    RET

;***************************************************************************
; ff_dwt_ver_fwd_97_int_loop_avx512(src, src_stride, dst_e, dst_o, dst_stride, state, width, n_iters)
;***************************************************************************
cglobal dwt_ver_fwd_97_int_loop, 8, 14, 16, src, src_stride, dst_e, dst_o, dst_stride, state, width, n_iters, src2, off, rem, t0, t1, t2
    test    n_itersd, n_itersd
    jle      .ret
    test      widthd, widthd
    jle      .ret
    mov       widthd, widthd
    mov          t0d, 0xAAAA
    kmovw         k1, t0d
    vmovdqa64    m11, [pq_32768]
    vmovdqa32    m12, [pd_i_alpha]
    vmovdqa32    m13, [pd_i_beta]
    vmovdqa32    m14, [pd_i_gamma]
    vmovdqa32    m15, [pd_i_delta]
    lea        src2q, [src_strideq*2]

    cmp       widthq, 16
    jl       .row_loop
    cmp     n_itersd, 4
    jl       .row_loop

align 16
.row4_loop:
    xor         offq, offq
    mov         remq, widthq
align 16
.vec4_loop:
    lea          t0q, [srcq   + offq]
    lea          t1q, [dst_eq + offq]
    lea          t2q, [dst_oq + offq]
    vmovdqu32     m2, [stateq + offq]
    vmovdqu32     m3, [stateq + offq + 256]
    vmovdqu32     m4, [stateq + offq + 512]
    vmovdqu32     m5, [stateq + offq + 768]

    VER_FWD97I_ROW_ZMM m2, m3, m4, m5, m0, m1, t0q, src_strideq, t1q, t2q
    add          t0q, src2q
    add          t1q, dst_strideq
    add          t2q, dst_strideq

    VER_FWD97I_ROW_ZMM m1, m0, m2, m3, m4, m5, t0q, src_strideq, t1q, t2q
    add          t0q, src2q
    add          t1q, dst_strideq
    add          t2q, dst_strideq

    VER_FWD97I_ROW_ZMM m5, m4, m1, m0, m2, m3, t0q, src_strideq, t1q, t2q
    add          t0q, src2q
    add          t1q, dst_strideq
    add          t2q, dst_strideq

    VER_FWD97I_ROW_ZMM m3, m2, m5, m4, m1, m0, t0q, src_strideq, t1q, t2q

    vmovdqu32 [stateq + offq],       m0
    vmovdqu32 [stateq + offq + 256], m1
    vmovdqu32 [stateq + offq + 512], m3
    vmovdqu32 [stateq + offq + 768], m2
    add         offq, 64
    sub         remq, 16
    cmp         remq, 16
    jge      .vec4_loop

    test        remq, remq
    jz       .row4_next

    push       src2q
    mov        src2q, 4
.row4_sc_rows:
    push        offq
    push        remq
    lea          t2q, [srcq + src_strideq]
.row4_sc_cols:
    movsxd       t0q, dword [stateq + offq]
    movsxd       t1q, dword [t2q + offq]
    mov [stateq + offq], t1d
    vmovd        xm0, t0d
    add          t0q, t1q
    mov          t1q, t0q
    imul         t0q, 38413
    add          t0q, 32768
    sar          t0q, 16
    add          t0d, t1d
    mov          t1d, [srcq + offq]
    sub          t1d, t0d
    movsxd       t0q, dword [stateq + offq + 256]
    mov [stateq + offq + 256], t1d
    vmovd        xm1, t0d
    movsxd       t1q, t1d
    add          t0q, t1q
    imul         t0q, 3472
    add          t0q, 32768
    sar          t0q, 16
    vmovd        t1d, xm0
    sub          t1d, t0d
    movsxd       t0q, dword [stateq + offq + 512]
    mov [stateq + offq + 512], t1d
    vmovd        xm0, t0d
    movsxd       t1q, t1d
    add          t0q, t1q
    imul         t0q, 57862
    add          t0q, 32768
    sar          t0q, 16
    vmovd        t1d, xm1
    add          t1d, t0d
    mov [dst_oq + offq], t1d
    movsxd       t0q, dword [stateq + offq + 768]
    mov [stateq + offq + 768], t1d
    movsxd       t1q, t1d
    add          t0q, t1q
    imul         t0q, 29066
    add          t0q, 32768
    sar          t0q, 16
    vmovd        t1d, xm0
    add          t1d, t0d
    mov [dst_eq + offq], t1d
    add         offq, 4
    dec         remq
    jnz      .row4_sc_cols
    pop         remq
    pop         offq
    lea         srcq, [srcq + src_strideq*2]
    add       dst_eq, dst_strideq
    add       dst_oq, dst_strideq
    dec        src2q
    jnz      .row4_sc_rows
    pop        src2q
    sub     n_itersd, 4
    cmp     n_itersd, 4
    jge      .row4_loop
    jmp      .check_1row

.row4_next:
    lea         srcq, [srcq   + src2q*4]
    lea       dst_eq, [dst_eq + dst_strideq*4]
    lea       dst_oq, [dst_oq + dst_strideq*4]
    sub     n_itersd, 4
    cmp     n_itersd, 4
    jge      .row4_loop

.check_1row:
    test    n_itersd, n_itersd
    jle      .ret

align 16
.row_loop:
    xor         offq, offq
    mov         remq, widthq
    lea          t2q, [srcq + src_strideq]
    cmp         remq, 16
    jl       .tail_check
.vec_loop:
    vmovdqu32     m0, [srcq + offq]
    vmovdqu32     m1, [t2q  + offq]
    vmovdqu32     m2, [stateq + offq]
    vmovdqu32     m3, [stateq + offq + 256]
    vmovdqu32     m4, [stateq + offq + 512]
    vmovdqu32     m5, [stateq + offq + 768]
    LIFT97_INT_ZMM m0, m2, m1, m12, psubd, 1
    LIFT97_INT_ZMM m2, m3, m0, m13, psubd, 0
    LIFT97_INT_ZMM m3, m4, m2, m14, paddd, 0
    LIFT97_INT_ZMM m4, m5, m3, m15, paddd, 0
    vmovdqu32 [dst_eq + offq], m4
    vmovdqu32 [dst_oq + offq], m3
    vmovdqu32 [stateq + offq],       m1
    vmovdqu32 [stateq + offq + 256], m0
    vmovdqu32 [stateq + offq + 512], m2
    vmovdqu32 [stateq + offq + 768], m3
    add         offq, 64
    sub         remq, 16
    cmp         remq, 16
    jge      .vec_loop
.tail_check:
    test        remq, remq
    jz       .next_row
.sc_loop:
    movsxd       t0q, dword [stateq + offq]
    movsxd       t1q, dword [t2q + offq]
    mov [stateq + offq], t1d
    vmovd        xm0, t0d
    add          t0q, t1q
    mov          t1q, t0q
    imul         t0q, 38413
    add          t0q, 32768
    sar          t0q, 16
    add          t0d, t1d
    mov          t1d, [srcq + offq]
    sub          t1d, t0d
    movsxd       t0q, dword [stateq + offq + 256]
    mov [stateq + offq + 256], t1d
    vmovd        xm1, t0d
    movsxd       t1q, t1d
    add          t0q, t1q
    imul         t0q, 3472
    add          t0q, 32768
    sar          t0q, 16
    vmovd        t1d, xm0
    sub          t1d, t0d
    movsxd       t0q, dword [stateq + offq + 512]
    mov [stateq + offq + 512], t1d
    vmovd        xm0, t0d
    movsxd       t1q, t1d
    add          t0q, t1q
    imul         t0q, 57862
    add          t0q, 32768
    sar          t0q, 16
    vmovd        t1d, xm1
    add          t1d, t0d
    mov [dst_oq + offq], t1d
    movsxd       t0q, dword [stateq + offq + 768]
    mov [stateq + offq + 768], t1d
    movsxd       t1q, t1d
    add          t0q, t1q
    imul         t0q, 29066
    add          t0q, 32768
    sar          t0q, 16
    vmovd        t1d, xm0
    add          t1d, t0d
    mov [dst_eq + offq], t1d
    add         offq, 4
    dec         remq
    jnz      .sc_loop
.next_row:
    add         srcq, src2q
    add       dst_eq, dst_strideq
    add       dst_oq, dst_strideq
    dec     n_itersd
    jnz      .row_loop
.ret:
    RET

;***************************************************************************
; ff_dwt_preshift_97_avx512(int32_t *data, ptrdiff_t stride, int width, int height)
;***************************************************************************
cglobal dwt_preshift_97, 4, 7, 2, data, stride, w, h, off, rem, tmp
    test          hd, hd
    jle      .ret
    test          wd, wd
    jle      .ret
    mov           wd, wd
align 16
.row_loop:
    xor         offq, offq
    mov         remq, wq
    cmp         remq, 32
    jl       .chk16
.vec32:
    vmovdqu32     m0, [dataq + offq]
    vmovdqu32     m1, [dataq + offq + 64]
    vpslld        m0, m0, 8
    vpslld        m1, m1, 8
    vmovdqu32 [dataq + offq],      m0
    vmovdqu32 [dataq + offq + 64], m1
    add         offq, 128
    sub         remq, 32
    cmp         remq, 32
    jge      .vec32
.chk16:
    cmp         remq, 16
    jl       .chk8
    vmovdqu32     m0, [dataq + offq]
    vpslld        m0, m0, 8
    vmovdqu32 [dataq + offq], m0
    add         offq, 64
    sub         remq, 16
.chk8:
    cmp         remq, 8
    jl       .tail
    vmovdqu      ym0, [dataq + offq]
    vpslld       ym0, ym0, 8
    vmovdqu [dataq + offq], ym0
    add         offq, 32
    sub         remq, 8
.tail:
    test        remq, remq
    jz       .next_row
.sc:
    shl  dword [dataq + offq], 8
    add         offq, 4
    dec         remq
    jnz      .sc
.next_row:
    add        dataq, strideq
    dec           hd
    jnz      .row_loop
.ret:
    RET

;***************************************************************************
; ff_dwt_unshift_97_avx512(int32_t *data, int len)
;***************************************************************************
cglobal dwt_unshift_97, 2, 4, 3, data, len, off, tmp
    test        lend, lend
    jle      .ret
    mov         lend, lend
    xor         offq, offq
    cmp         lenq, 8
    jl       .tail
    vmovdqa32     m2, [pd_128]
    cmp         lenq, 32
    jl       .chk16
align 16
.vec32:
    vmovdqu32     m0, [dataq + offq]
    vmovdqu32     m1, [dataq + offq + 64]
    vpaddd        m0, m0, m2
    vpaddd        m1, m1, m2
    vpsrad        m0, m0, 8
    vpsrad        m1, m1, 8
    vmovdqu32 [dataq + offq],      m0
    vmovdqu32 [dataq + offq + 64], m1
    add         offq, 128
    sub         lenq, 32
    cmp         lenq, 32
    jge      .vec32
.chk16:
    cmp         lenq, 16
    jl       .chk8
    vmovdqu32     m0, [dataq + offq]
    vpaddd        m0, m0, m2
    vpsrad        m0, m0, 8
    vmovdqu32 [dataq + offq], m0
    add         offq, 64
    sub         lenq, 16
.chk8:
    cmp         lenq, 8
    jl       .tail
    vmovdqu      ym0, [dataq + offq]
    vpaddd       ym0, ym0, ym2
    vpsrad       ym0, ym0, 8
    vmovdqu [dataq + offq], ym0
    add         offq, 32
    sub         lenq, 8
.tail:
    test        lenq, lenq
    jz       .ret
.sc:
    mov         tmpd, [dataq + offq]
    add         tmpd, 128
    sar         tmpd, 8
    mov [dataq + offq], tmpd
    add         offq, 4
    dec         lenq
    jnz      .sc
.ret:
    RET

;***************************************************************************
; ff_cblk_quant_prep_53_avx512(dst_data, dst_flags, col_or, t1_stride,
;                              src, src_stride, width, height)
; 1 full 16-wide codeblock row = 1 ZMM!
;***************************************************************************
cglobal cblk_quant_prep_53, 8, 14, 12, ddata, dflags, color, t1s, src, srcs, w, h, t1sb, ycnt, off, rem, t0, t1
    test          wd, wd
    jle      .ret_zero
    test          hd, hd
    jle      .ret_zero
    mov           wd, wd
    mov           hd, hd
    shl        srcsq, 2
    lea        t1sbq, [t1sq*2]
    shl         t1sq, 2

    lea          t0q, [hq + 1]
    imul         t0q, t1sbq
    add          t0q, dflagsq
    vpxord        m9, m9, m9             ; zero
    vpxord        m8, m8, m8             ; max_val ZMM
    vpxord       m10, m10, m10           ; scalar max_val XMM
    vmovdqa     ym11, [pw_sgn]           ; 16x 0x8000

    cmp           wd, 16
    jne      .gen_zero_guards

    ; Fast path: width == 16 (1 ZMM = 1 full row!)
    vmovdqu [dflagsq],     ym9
    mov   dword [dflagsq + 32], 0
    vmovdqu [t0q],         ym9
    mov   dword [t0q + 32], 0
    add      dflagsq, t1sbq

.w16_stripe_loop:
    mov        ycntd, 4
    cmp           hd, 4
    cmovl      ycntd, hd
    sub           hd, ycntd
    vpxord        m6, m6, m6             ; col_or[0..15]
align 16
.w16_row_loop:
    vmovdqu32     m0, [srcq]
    vpslld        m0, m0, 6
    vpmovd2m      k2, m0
    vmovdqu16 ym2{k2}{z}, ym11
    mov word [dflagsq], 0
    vmovdqu [dflagsq + 2], ym2
    mov word [dflagsq + 34], 0
    vpabsd        m0, m0
    vmovdqu32 [ddataq], m0
    vpord         m6, m6, m0
    vpmaxsd       m8, m8, m0
    add         srcq, srcsq
    add       ddataq, t1sq
    add      dflagsq, t1sbq
    dec        ycntd
    jnz      .w16_row_loop
    vmovdqu32 [colorq], m6
    add       colorq, 256
    test          hd, hd
    jnz      .w16_stripe_loop
    jmp      .reduce_max

.gen_zero_guards:
    lea         remq, [wq + 2]
    xor         offq, offq
    cmp         remq, 16
    jl       .zg_sc
.zg_vec:
    vmovdqu [dflagsq + offq], ym9
    vmovdqu [t0q     + offq], ym9
    add         offq, 32
    sub         remq, 16
    cmp         remq, 16
    jge      .zg_vec
.zg_sc:
    test        remq, remq
    jz       .zg_done
.zg_sc_loop:
    mov word [dflagsq + offq], 0
    mov word [t0q     + offq], 0
    add         offq, 2
    dec         remq
    jnz      .zg_sc_loop
.zg_done:
    add      dflagsq, t1sbq

.gen_stripe_loop:
    mov        ycntd, 4
    cmp           hd, 4
    cmovl      ycntd, hd
    sub           hd, ycntd
    xor         offq, offq
    mov         remq, wq
    cmp         remq, 16
    jl       .zco_sc
.zco_vec:
    vmovdqu32 [colorq + offq], m9
    add         offq, 64
    sub         remq, 16
    cmp         remq, 16
    jge      .zco_vec
.zco_sc:
    test        remq, remq
    jz       .gen_row_loop
.zco_sc_loop:
    mov dword [colorq + offq], 0
    add         offq, 4
    dec         remq
    jnz      .zco_sc_loop

.gen_row_loop:
    mov word [dflagsq], 0
    mov word [dflagsq + wq*2 + 2], 0
    xor         offq, offq
    mov         remq, wq
    cmp         remq, 16
    jl       .gen_col_tail
.gen_col_vec:
    vmovdqu32     m0, [srcq + offq*4]
    vpslld        m0, m0, 6
    vpmovd2m      k2, m0
    vmovdqu16 ym2{k2}{z}, ym11
    vmovdqu [dflagsq + offq*2 + 2], ym2
    vpabsd        m0, m0
    vmovdqu32 [ddataq + offq*4], m0
    vpord         m1, m0, [colorq + offq*4]
    vmovdqu32 [colorq + offq*4], m1
    vpmaxsd       m8, m8, m0
    add         offq, 16
    sub         remq, 16
    cmp         remq, 16
    jge      .gen_col_vec
.gen_col_tail:
    test        remq, remq
    jz       .gen_row_next
.gen_col_sc:
    mov          t0d, [srcq + offq*4]
    shl          t0d, 6
    mov          t1d, t0d
    sar          t1d, 31
    and          t1d, 0x8000
    mov [dflagsq + offq*2 + 2], t1w
    mov          t1d, t0d
    neg          t1d
    cmovl        t1d, t0d
    mov [ddataq + offq*4], t1d
    or  [colorq + offq*4], t1d
    vmovd        xm0, t1d
    vpmaxsd     xm10, xm10, xm0
    add         offq, 1
    dec         remq
    jnz      .gen_col_sc
.gen_row_next:
    add         srcq, srcsq
    add       ddataq, t1sq
    add      dflagsq, t1sbq
    dec        ycntd
    jnz      .gen_row_loop
    add       colorq, 256
    test          hd, hd
    jnz      .gen_stripe_loop

.reduce_max:
    vextracti32x8 ym0, m8, 1
    vpmaxsd      ym8, ym8, ym0
    vextracti128 xm0, ym8, 1
    vpmaxsd      xm8, xm8, xm0
    vpshufd      xm0, xm8, 0x4E
    vpmaxsd      xm8, xm8, xm0
    vpshufd      xm0, xm8, 0xB1
    vpmaxsd      xm8, xm8, xm0
    vpmaxsd      xm8, xm8, xm10
    vmovd        eax, xm8
    RET
.ret_zero:
    xor          eax, eax
    RET

;***************************************************************************
; ff_cblk_quant_prep_97_avx512(dst_data, dst_flags, col_or, t1_stride,
;                              src, src_stride, width, height, multiplier)
;***************************************************************************
cglobal cblk_quant_prep_97, 9, 14, 13, ddata, dflags, color, t1s, src, srcs, w, h, mult, ycnt, off, rem, t0, t1
    test          wd, wd
    jle      .ret_zero
    test          hd, hd
    jle      .ret_zero
    mov           wd, wd
    mov           hd, hd
    movsxd     multq, multd
    vpbroadcastd m10, multd
    mov          t0d, 0xAAAA
    kmovw         k1, t0d
    shl        srcsq, 2
    shl         t1sq, 1

    lea          t0q, [hq + 1]
    imul         t0q, t1sq
    add          t0q, dflagsq
    vpxord        m9, m9, m9
    vpxord        m8, m8, m8
    vpxord       m11, m11, m11
    vmovdqa     ym12, [pw_sgn]

    cmp           wd, 16
    jne      .gen_zero_guards

    ; Fast path: width == 16 (1 ZMM = 1 full row!)
    vmovdqu [dflagsq],     ym9
    mov   dword [dflagsq + 32], 0
    vmovdqu [t0q],         ym9
    mov   dword [t0q + 32], 0
    add      dflagsq, t1sq

.w16_stripe_loop:
    mov        ycntd, 4
    cmp           hd, 4
    cmovl      ycntd, hd
    sub           hd, ycntd
    vpxord        m6, m6, m6
align 16
.w16_row_loop:
    vmovdqu32     m0, [srcq]
    vpmuldq       m4, m0, m10
    vpsrlq        m5, m0, 32
    vpmuldq       m5, m5, m10
    vpsrlq        m4, m4, 9
    vpsllq        m5, m5, 23
    vmovdqa32 m4{k1}, m5
    vpmovd2m      k2, m4
    vmovdqu16 ym2{k2}{z}, ym12
    mov word [dflagsq], 0
    vmovdqu [dflagsq + 2], ym2
    mov word [dflagsq + 34], 0
    vpabsd        m4, m4
    vmovdqu32 [ddataq], m4
    vpord         m6, m6, m4
    vpmaxsd       m8, m8, m4
    add         srcq, srcsq
    lea       ddataq, [ddataq + t1sq*2]
    add      dflagsq, t1sq
    dec        ycntd
    jnz      .w16_row_loop
    vmovdqu32 [colorq], m6
    add       colorq, 256
    test          hd, hd
    jnz      .w16_stripe_loop
    jmp      .reduce_max

.gen_zero_guards:
    lea         remq, [wq + 2]
    xor         offq, offq
    cmp         remq, 16
    jl       .zg_sc
.zg_vec:
    vmovdqu [dflagsq + offq], ym9
    vmovdqu [t0q     + offq], ym9
    add         offq, 32
    sub         remq, 16
    cmp         remq, 16
    jge      .zg_vec
.zg_sc:
    test        remq, remq
    jz       .zg_done
.zg_sc_loop:
    mov word [dflagsq + offq], 0
    mov word [t0q     + offq], 0
    add         offq, 2
    dec         remq
    jnz      .zg_sc_loop
.zg_done:
    add      dflagsq, t1sq

.gen_stripe_loop:
    mov        ycntd, 4
    cmp           hd, 4
    cmovl      ycntd, hd
    sub           hd, ycntd
    xor         offq, offq
    mov         remq, wq
    cmp         remq, 16
    jl       .zco_sc
.zco_vec:
    vmovdqu32 [colorq + offq], m9
    add         offq, 64
    sub         remq, 16
    cmp         remq, 16
    jge      .zco_vec
.zco_sc:
    test        remq, remq
    jz       .gen_row_loop
.zco_sc_loop:
    mov dword [colorq + offq], 0
    add         offq, 4
    dec         remq
    jnz      .zco_sc_loop

.gen_row_loop:
    mov word [dflagsq], 0
    mov word [dflagsq + wq*2 + 2], 0
    xor         offq, offq
    mov         remq, wq
    cmp         remq, 16
    jl       .gen_col_tail
.gen_col_vec:
    vmovdqu32     m0, [srcq + offq*4]
    vpmuldq       m4, m0, m10
    vpsrlq        m5, m0, 32
    vpmuldq       m5, m5, m10
    vpsrlq        m4, m4, 9
    vpsllq        m5, m5, 23
    vmovdqa32 m4{k1}, m5
    vpmovd2m      k2, m4
    vmovdqu16 ym2{k2}{z}, ym12
    vmovdqu [dflagsq + offq*2 + 2], ym2
    vpabsd        m4, m4
    vmovdqu32 [ddataq + offq*4], m4
    vpord         m1, m4, [colorq + offq*4]
    vmovdqu32 [colorq + offq*4], m1
    vpmaxsd       m8, m8, m4
    add         offq, 16
    sub         remq, 16
    cmp         remq, 16
    jge      .gen_col_vec
.gen_col_tail:
    test        remq, remq
    jz       .gen_row_next
.gen_col_sc:
    movsxd       t0q, dword [srcq + offq*4]
    imul         t0q, multq
    sar          t0q, 9
    mov          t1d, t0d
    sar          t1d, 31
    and          t1d, 0x8000
    mov [dflagsq + offq*2 + 2], t1w
    mov          t1d, t0d
    neg          t1d
    cmovl        t1d, t0d
    mov [ddataq + offq*4], t1d
    or  [colorq + offq*4], t1d
    vmovd        xm0, t1d
    vpmaxsd     xm11, xm11, xm0
    add         offq, 1
    dec         remq
    jnz      .gen_col_sc
.gen_row_next:
    add         srcq, srcsq
    lea       ddataq, [ddataq + t1sq*2]
    add      dflagsq, t1sq
    dec        ycntd
    jnz      .gen_row_loop
    add       colorq, 256
    test          hd, hd
    jnz      .gen_stripe_loop

.reduce_max:
    vextracti32x8 ym0, m8, 1
    vpmaxsd      ym8, ym8, ym0
    vextracti128 xm0, ym8, 1
    vpmaxsd      xm8, xm8, xm0
    vpshufd      xm0, xm8, 0x4E
    vpmaxsd      xm8, xm8, xm0
    vpshufd      xm0, xm8, 0xB1
    vpmaxsd      xm8, xm8, xm0
    vpmaxsd      xm8, xm8, xm11
    vmovd        eax, xm8
    RET
.ret_zero:
    xor          eax, eax
    RET

;***************************************************************************
; ff_copy_plane_8_avx512(int32_t *dst, const uint8_t *src,
;                        ptrdiff_t src_linesize, int width, int height, int bias)
;***************************************************************************
cglobal copy_plane_8, 6, 9, 3, dst, src, ls, w, h, bias, off, rem, tmp
    test          wd, wd
    jle      .ret
    test          hd, hd
    jle      .ret
    mov           wd, wd
    vpbroadcastd  m2, biasd
align 16
.row_loop:
    xor         offq, offq
    mov         remq, wq
    cmp         remq, 32
    jl       .chk16
.vec32:
    vpmovzxbd     m0, [srcq + offq]
    vpmovzxbd     m1, [srcq + offq + 16]
    vpsubd        m0, m0, m2
    vpsubd        m1, m1, m2
    vmovdqu32 [dstq],      m0
    vmovdqu32 [dstq + 64], m1
    add         offq, 32
    add         dstq, 128
    sub         remq, 32
    cmp         remq, 32
    jge      .vec32
.chk16:
    cmp         remq, 16
    jl       .chk8
    vpmovzxbd     m0, [srcq + offq]
    vpsubd        m0, m0, m2
    vmovdqu32 [dstq], m0
    add         offq, 16
    add         dstq, 64
    sub         remq, 16
.chk8:
    cmp         remq, 8
    jl       .tail
    vpmovzxbd    ym0, [srcq + offq]
    vpsubd       ym0, ym0, ym2
    vmovdqu [dstq], ym0
    add         offq, 8
    add         dstq, 32
    sub         remq, 8
.tail:
    test        remq, remq
    jz       .next_row
.sc:
    movzx       tmpd, byte [srcq + offq]
    sub         tmpd, biasd
    mov       [dstq], tmpd
    add         offq, 1
    add         dstq, 4
    dec         remq
    jnz      .sc
.next_row:
    add         srcq, lsq
    dec           hd
    jnz      .row_loop
.ret:
    RET

;***************************************************************************
; ff_copy_plane_16_avx512(int32_t *dst, const uint16_t *src,
;                         ptrdiff_t src_linesize, int width, int height, int bias)
;***************************************************************************
cglobal copy_plane_16, 6, 9, 3, dst, src, ls, w, h, bias, off, rem, tmp
    test          wd, wd
    jle      .ret
    test          hd, hd
    jle      .ret
    mov           wd, wd
    vpbroadcastd  m2, biasd
align 16
.row_loop:
    xor         offq, offq
    mov         remq, wq
    cmp         remq, 32
    jl       .chk16
.vec32:
    vpmovzxwd     m0, [srcq + offq*2]
    vpmovzxwd     m1, [srcq + offq*2 + 32]
    vpsubd        m0, m0, m2
    vpsubd        m1, m1, m2
    vmovdqu32 [dstq],      m0
    vmovdqu32 [dstq + 64], m1
    add         offq, 32
    add         dstq, 128
    sub         remq, 32
    cmp         remq, 32
    jge      .vec32
.chk16:
    cmp         remq, 16
    jl       .chk8
    vpmovzxwd     m0, [srcq + offq*2]
    vpsubd        m0, m0, m2
    vmovdqu32 [dstq], m0
    add         offq, 16
    add         dstq, 64
    sub         remq, 16
.chk8:
    cmp         remq, 8
    jl       .tail
    vpmovzxwd    ym0, [srcq + offq*2]
    vpsubd       ym0, ym0, ym2
    vmovdqu [dstq], ym0
    add         offq, 8
    add         dstq, 32
    sub         remq, 8
.tail:
    test        remq, remq
    jz       .next_row
.sc:
    movzx       tmpd, word [srcq + offq*2]
    sub         tmpd, biasd
    mov       [dstq], tmpd
    add         offq, 1
    add         dstq, 4
    dec         remq
    jnz      .sc
.next_row:
    add         srcq, lsq
    dec           hd
    jnz      .row_loop
.ret:
    RET

%endif ; HAVE_AVX512_EXTERNAL
%endif ; ARCH_X86_64
%endif ; HAVE_AVX2_EXTERNAL
