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

SECTION_RODATA 32

pf_ict0: times 8 dd 1.402
pf_ict1: times 8 dd 0.34413
pf_ict2: times 8 dd 0.71414
pf_ict3: times 8 dd 1.772

%if ARCH_X86_64
pd_2:          times 8 dd 2
pd_32768:      times 8 dd 32768
pq_32768:      times 4 dq 32768
pd_ict_i0:     times 8 dd 26345
pd_ict_i1:     times 8 dd 22553
pd_ict_i2:     times 8 dd 46802
pd_ict_i3:     times 8 dd -14942
pd_i_delta:    times 8 dd 29066
pd_i_gamma:    times 8 dd 57862
pd_i_beta:     times 8 dd 3472
pd_i_alpha:    times 8 dd 38413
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
    vpaddd       %1, %1, m7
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

%endif ; ARCH_X86_64
%endif ; HAVE_AVX2_EXTERNAL
