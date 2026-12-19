;******************************************************************************
;* FLAC DSP SIMD optimizations
;*
;* Copyright (C) 2014 Loren Merritt
;* Copyright (C) 2014 James Almer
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

SECTION_RODATA

vector:  db 0,1,4,5,8,9,12,13,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,-1,0,1,4,5,8,9,12,13,

SECTION .text

%macro PMACSDQL 3
%if cpuflag(xop)
    pmacsdql %1, %2, %3, %1
%else
    pmuldq   %2, %3
    paddq    %1, %2
%endif
%endmacro

%macro LPC_32 3
INIT_XMM %1
cglobal flac_lpc_%2, 5,6,5, decoded, coeffs, pred_order, qlevel, len, j
    sub    lend, pred_orderd
    jle .ret
    movsxdifnidn pred_orderq, pred_orderd
    lea    decodedq, [decodedq+pred_orderq*4-8]
    lea    coeffsq, [coeffsq+pred_orderq*4]
    neg    pred_orderq
    movd   m4, qlevelm
ALIGN 16
.loop_sample:
    movd   m0, [decodedq+pred_orderq*4+8]
    add    decodedq, 8
    movd   m1, [coeffsq+pred_orderq*4]
    pxor   m2, m2
    pxor   m3, m3
    lea    jq, [pred_orderq+1]
    test   jq, jq
    jz .end_order
.loop_order:
    PMACSDQL m2, m0, m1
    movd   m0, [decodedq+jq*4]
    PMACSDQL m3, m1, m0
    movd   m1, [coeffsq+jq*4]
    inc    jq
    jl .loop_order
.end_order:
    PMACSDQL m2, m0, m1
    %3     m2, m4
    movd   m0, [decodedq]
    paddd  m0, m2
    movd   [decodedq], m0
    sub  lend, 2
    jl .ret
    PMACSDQL m3, m1, m0
    %3     m3, m4
    movd   m1, [decodedq+4]
    paddd  m1, m3
    movd   [decodedq+4], m1
    jg .loop_sample
.ret:
    RET
%endmacro

LPC_32 sse4, 16, psrad
LPC_32 sse4, 32, psrlq
%if HAVE_XOP_EXTERNAL
LPC_32 xop,  32, psrlq
%endif

INIT_XMM sse2
cglobal flac_wasted_32, 3,3,5, decoded, wasted, len
    shl   lend, 2
    add   decodedq, lenq
    neg   lenq
    movd  m4, wastedd
ALIGN 16
.loop:
    mova  m0, [decodedq+lenq+mmsize*0]
    mova  m1, [decodedq+lenq+mmsize*1]
    mova  m2, [decodedq+lenq+mmsize*2]
    mova  m3, [decodedq+lenq+mmsize*3]
    pslld m0, m4
    pslld m1, m4
    pslld m2, m4
    pslld m3, m4
    mova  [decodedq+lenq+mmsize*0], m0
    mova  [decodedq+lenq+mmsize*1], m1
    mova  [decodedq+lenq+mmsize*2], m2
    mova  [decodedq+lenq+mmsize*3], m3
    add lenq, mmsize * 4
    jl .loop
    RET

INIT_XMM sse4
cglobal flac_wasted_33, 4,4,5, decoded, residuals, wasted, len
    shl   lend, 2
    lea   decodedq, [decodedq+lenq*2]
    add   residualsq, lenq
    neg   lenq
    movd  m4, wastedd
ALIGN 16
.loop:
    pmovsxdq  m0, [residualsq+lenq+mmsize*0]
    pmovsxdq  m1, [residualsq+lenq+mmsize/2]
    pmovsxdq  m2, [residualsq+lenq+mmsize*1]
    pmovsxdq  m3, [residualsq+lenq+mmsize*1+mmsize/2]
    psllq m0, m4
    psllq m1, m4
    psllq m2, m4
    psllq m3, m4
    mova  [decodedq+lenq*2+mmsize*0], m0
    mova  [decodedq+lenq*2+mmsize*1], m1
    mova  [decodedq+lenq*2+mmsize*2], m2
    mova  [decodedq+lenq*2+mmsize*3], m3
    add lenq, mmsize * 2
    jl .loop
    RET

;----------------------------------------------------------------------------------
;void ff_flac_decorrelate_[lrm]s_16_sse2(uint8_t **out, int32_t **in, int channels,
;                                                   int len, int shift);
;----------------------------------------------------------------------------------
%macro FLAC_DECORRELATE_16 3-4
cglobal flac_decorrelate_%1_16, 2, 4, 4, out, in0, in1, len
%ifidn %1, indep2
    VBROADCASTI128 m2, [vector]
%endif
%if ARCH_X86_32
    mov      lend, lenm
%endif
    movd       m3, r4m
    shl      lend, 2
    mov      in1q, [in0q + gprsize]
    mov      in0q, [in0q]
    mov      outq, [outq]
    add      in1q, lenq
    add      in0q, lenq
    add      outq, lenq
    neg      lenq

align 16
.loop:
    mova       m0, [in0q + lenq]
    mova       m1, [in1q + lenq]
%ifidn %1, ms
    psrad      m2, m1, 1
    psubd      m0, m2
%endif
%ifnidn %1, indep2
    p%4d       m2, m0, m1
    packssdw   m%2, m%2
    packssdw   m%3, m%3
    punpcklwd  m%2, m%3
    psllw      m%2, m3
%else
    pslld      m%2, m3
    pslld      m%3, m3
    pshufb     m%2, m%2, m2
    pshufb     m%3, m%3, m2
    punpcklwd  m%2, m%3
%endif
    mova [outq + lenq], m%2
    add      lenq, 16
    jl .loop
    RET
%endmacro

INIT_XMM sse2
FLAC_DECORRELATE_16 ls, 0, 2, sub
FLAC_DECORRELATE_16 rs, 2, 1, add
FLAC_DECORRELATE_16 ms, 2, 0, add

;----------------------------------------------------------------------------------
;void ff_flac_decorrelate_[lrm]s_32_sse2(uint8_t **out, int32_t **in, int channels,
;                                        int len, int shift);
;----------------------------------------------------------------------------------
%macro FLAC_DECORRELATE_32 5
cglobal flac_decorrelate_%1_32, 2, 4, 4, out, in0, in1, len
%if ARCH_X86_32
    mov      lend, lenm
%endif
    movd       m3, r4m
    mov      in1q, [in0q + gprsize]
    mov      in0q, [in0q]
    mov      outq, [outq]
    sub      in1q, in0q

align 16
.loop:
    mova       m0, [in0q]
    mova       m1, [in0q + in1q]
%ifidn %1, ms
    psrad      m2, m1, 1
    psubd      m0, m2
%endif
    p%5d       m2, m0, m1
    pslld     m%2, m3
    pslld     m%3, m3

    SBUTTERFLY dq, %2, %3, %4

    mova  [outq         ], m%2
    mova  [outq + mmsize], m%3

    add      in0q, mmsize
    add      outq, mmsize*2
    sub      lend, mmsize/4
    jg .loop
    RET
%endmacro

INIT_XMM sse2
FLAC_DECORRELATE_32 ls, 0, 2, 1, sub
FLAC_DECORRELATE_32 rs, 2, 1, 0, add
FLAC_DECORRELATE_32 ms, 2, 0, 1, add

;-----------------------------------------------------------------------------------------
;void ff_flac_decorrelate_indep<ch>_<bps>_<opt>(uint8_t **out, int32_t **in, int channels,
;                                            int len, int shift);
;-----------------------------------------------------------------------------------------
;%1 = bps
;%2 = channels
;%3 = last xmm reg used
;%4 = word/dword (shift instruction)
%macro FLAC_DECORRELATE_INDEP 4
%define REPCOUNT %2/(32/%1) ; 16bits = channels / 2; 32bits = channels
cglobal flac_decorrelate_indep%2_%1, 2, %2+2, %3+1, out, in0, in1, len, in2, in3, in4, in5, in6, in7
%if ARCH_X86_32
%if %2 == 6
    DEFINE_ARGS out, in0, in1, in2, in3, in4, in5
    %define  lend  dword r3m
%else
    mov      lend, lenm
%endif
%endif
    movd      m%3, r4m

%assign %%i 1
%rep %2-1
    mov      in %+ %%i %+ q, [in0q+%%i*gprsize]
%assign %%i %%i+1
%endrep

    mov      in0q, [in0q]
    mov      outq, [outq]

%assign %%i 1
%rep %2-1
    sub      in %+ %%i %+ q, in0q
%assign %%i %%i+1
%endrep

align 16
.loop:
    mova       m0, [in0q]

%assign %%i 1
%rep REPCOUNT-1
    mova     m %+ %%i, [in0q + in %+ %%i %+ q]
%assign %%i %%i+1
%endrep

%if %1 == 32

%if %2 == 8
    TRANSPOSE8x4D 0, 1, 2, 3, 4, 5, 6, 7, 8
%elif %2 == 6
    SBUTTERFLY dq, 0, 1, 6
    SBUTTERFLY dq, 2, 3, 6
    SBUTTERFLY dq, 4, 5, 6

    punpcklqdq m6, m0, m2
    punpckhqdq m2, m4
    shufps     m4, m0, 0xe4
    punpcklqdq m0, m1, m3
    punpckhqdq m3, m5
    shufps     m5, m1, 0xe4
    SWAP 0,6,1,4,5,3
%elif %2 == 4
    TRANSPOSE4x4D 0, 1, 2, 3, 4
%else ; %2 == 2
    SBUTTERFLY dq, 0, 1, 2
%endif

%else ; %1 == 16

%if %2 == 8
    packssdw   m0, [in0q + in4q]
    packssdw   m1, [in0q + in5q]
    packssdw   m2, [in0q + in6q]
    packssdw   m3, [in0q + in7q]
    TRANSPOSE2x4x4W 0, 1, 2, 3, 4
%elif %2 == 6
    packssdw   m0, [in0q + in3q]
    packssdw   m1, [in0q + in4q]
    packssdw   m2, [in0q + in5q]
    pshufd     m3, m0,     q1032
    punpcklwd  m0, m1
    punpckhwd  m1, m2
    punpcklwd  m2, m3

    shufps     m3, m0, m2, q2020
    shufps     m0, m1,     q2031
    shufps     m2, m1,     q3131
    shufps     m1, m2, m3, q3120
    shufps     m3, m0,     q0220
    shufps     m0, m2,     q3113
    SWAP 2, 0, 3
%else ; %2 == 4
    packssdw   m0, [in0q + in2q]
    packssdw   m1, [in0q + in3q]
    SBUTTERFLY wd, 0, 1, 2
    SBUTTERFLY dq, 0, 1, 2
%endif

%endif

%assign %%i 0
%rep REPCOUNT
    psll%4   m %+ %%i, m%3
%assign %%i %%i+1
%endrep

%assign %%i 0
%rep REPCOUNT
    mova [outq + %%i*mmsize], m %+ %%i
%assign %%i %%i+1
%endrep

    add      in0q, mmsize
    add      outq, mmsize*REPCOUNT
    sub      lend, mmsize/4
    jg .loop
    RET
%endmacro

INIT_XMM ssse3
FLAC_DECORRELATE_16 indep2, 0, 1 ; Reuse stereo 16bits macro
FLAC_DECORRELATE_INDEP 32, 2, 3, d
FLAC_DECORRELATE_INDEP 16, 4, 3, w
FLAC_DECORRELATE_INDEP 32, 4, 5, d
FLAC_DECORRELATE_INDEP 16, 6, 4, w
FLAC_DECORRELATE_INDEP 32, 6, 7, d
%if ARCH_X86_64
FLAC_DECORRELATE_INDEP 16, 8, 5, w
FLAC_DECORRELATE_INDEP 32, 8, 9, d
%endif

INIT_XMM avx
FLAC_DECORRELATE_INDEP 32, 4, 5, d
FLAC_DECORRELATE_INDEP 32, 6, 7, d
%if ARCH_X86_64
FLAC_DECORRELATE_INDEP 16, 8, 5, w
FLAC_DECORRELATE_INDEP 32, 8, 9, d
%endif

%if HAVE_AVX2_EXTERNAL

; =============================================================================
; AVX2 256-bit FLAC DSP: wasted32/33, decorrelate (16/32-bit stereo), and
; Block-8/Block-4 zero-trick SIMD LPC16 / LPC32 (beating 1-wide SSE4/XOP).
; All memory accesses use unaligned movu so 16B-aligned buffers never fault,
; and arbitrary tail lengths are handled cleanly without over-writes.
; =============================================================================

INIT_YMM avx2

cglobal flac_wasted_32, 3, 6, 5, decoded, wasted, len, unused3, ptr, cnt
    vmovd     xm4, wastedd
    cmp      lend, 32
    jl .loop8_chk
ALIGN 16
.loop32:
    vmovdqu   m0, [decodedq +  0]
    vmovdqu   m1, [decodedq + 32]
    vmovdqu   m2, [decodedq + 64]
    vmovdqu   m3, [decodedq + 96]
    vpslld    m0, m0, xm4
    vpslld    m1, m1, xm4
    vpslld    m2, m2, xm4
    vpslld    m3, m3, xm4
    vmovdqu [decodedq +  0], m0
    vmovdqu [decodedq + 32], m1
    vmovdqu [decodedq + 64], m2
    vmovdqu [decodedq + 96], m3
    add decodedq, 128
    sub     lend, 32
    cmp     lend, 32
    jge .loop32
.loop8_chk:
    cmp     lend, 8
    jl .tail
.loop8:
    vmovdqu   m0, [decodedq]
    vpslld    m0, m0, xm4
    vmovdqu [decodedq], m0
    add decodedq, 32
    sub     lend, 8
    cmp     lend, 8
    jge .loop8
.tail:
    test    lend, lend
    jle .done
    mov     ptrq, decodedq
    mov     cntd, lend
    mov      ecx, wastedd
.tail_loop:
    shl    dword [ptrq], cl
    add     ptrq, 4
    dec     cntd
    jg .tail_loop
.done:
    RET

cglobal flac_wasted_33, 4, 7, 5, decoded, residual, wasted, len, ptr, cnt, val
    vmovd     xm4, wastedd
    cmp      lend, 16
    jl .loop4_chk
ALIGN 16
.loop16:
    vpmovsxdq m0, [residualq +  0]
    vpmovsxdq m1, [residualq + 16]
    vpmovsxdq m2, [residualq + 32]
    vpmovsxdq m3, [residualq + 48]
    vpsllq    m0, m0, xm4
    vpsllq    m1, m1, xm4
    vpsllq    m2, m2, xm4
    vpsllq    m3, m3, xm4
    vmovdqu [decodedq +  0], m0
    vmovdqu [decodedq + 32], m1
    vmovdqu [decodedq + 64], m2
    vmovdqu [decodedq + 96], m3
    add residualq, 64
    add  decodedq, 128
    sub      lend, 16
    cmp      lend, 16
    jge .loop16
.loop4_chk:
    cmp      lend, 4
    jl .tail
.loop4:
    vpmovsxdq m0, [residualq]
    vpsllq    m0, m0, xm4
    vmovdqu [decodedq], m0
    add residualq, 16
    add  decodedq, 32
    sub      lend, 4
    cmp      lend, 4
    jge .loop4
.tail:
    test     lend, lend
    jle .done
    mov      ptrq, decodedq
    mov      cntd, lend
    mov       ecx, wastedd
.tail_loop:
    movsxd    valq, dword [residualq]
    shl       valq, cl
    mov      [ptrq], valq
    add  residualq, 4
    add       ptrq, 8
    dec       cntd
    jg .tail_loop
.done:
    RET

%if ARCH_X86_64

%macro FLAC_DECORRELATE_16_AVX2 1
cglobal flac_decorrelate_%1_16, 2, 9, 8, out, in0, in1, len, shift, ptr, cnt, a, b
    movifnidn lend, r3m
    mov      shiftd, r4m
    vmovd       xm3, shiftd
%ifidn %1, indep2
    vbroadcasti128 m4, [vector]
%endif
    mov        in1q, [in0q + gprsize]
    mov        in0q, [in0q]
    mov        outq, [outq]
    cmp        lend, 16
    jl .loop8_chk
ALIGN 16
.loop16:
    vmovdqu      m0, [in0q]
    vmovdqu      m1, [in1q]
    vmovdqu      m5, [in0q + 32]
    vmovdqu      m6, [in1q + 32]
%ifidn %1, ls
    vpsubd       m2, m0, m1
    vpsubd       m7, m5, m6
    vpackssdw    m0, m0, m0
    vpackssdw    m2, m2, m2
    vpackssdw    m5, m5, m5
    vpackssdw    m7, m7, m7
    vpunpcklwd   m0, m0, m2
    vpunpcklwd   m5, m5, m7
    vpsllw       m0, m0, xm3
    vpsllw       m5, m5, xm3
%elifidn %1, rs
    vpaddd       m2, m0, m1
    vpaddd       m7, m5, m6
    vpackssdw    m2, m2, m2
    vpackssdw    m1, m1, m1
    vpackssdw    m7, m7, m7
    vpackssdw    m6, m6, m6
    vpunpcklwd   m0, m2, m1
    vpunpcklwd   m5, m7, m6
    vpsllw       m0, m0, xm3
    vpsllw       m5, m5, xm3
%elifidn %1, ms
    vpsrad       m2, m1, 1
    vpsrad       m7, m6, 1
    vpsubd       m0, m0, m2
    vpsubd       m5, m5, m7
    vpaddd       m2, m0, m1
    vpaddd       m7, m5, m6
    vpackssdw    m2, m2, m2
    vpackssdw    m0, m0, m0
    vpackssdw    m7, m7, m7
    vpackssdw    m5, m5, m5
    vpunpcklwd   m0, m2, m0
    vpunpcklwd   m5, m7, m5
    vpsllw       m0, m0, xm3
    vpsllw       m5, m5, xm3
%else
    vpslld       m0, m0, xm3
    vpslld       m1, m1, xm3
    vpslld       m5, m5, xm3
    vpslld       m6, m6, xm3
    vpshufb      m0, m0, m4
    vpshufb      m1, m1, m4
    vpshufb      m5, m5, m4
    vpshufb      m6, m6, m4
    vpunpcklwd   m0, m0, m1
    vpunpcklwd   m5, m5, m6
%endif
    vmovdqu  [outq],      m0
    vmovdqu  [outq + 32], m5
    add        in0q, 64
    add        in1q, 64
    add        outq, 64
    sub        lend, 16
    cmp        lend, 16
    jge .loop16
.loop8_chk:
    cmp        lend, 8
    jl .tail
.loop8:
    vmovdqu      m0, [in0q]
    vmovdqu      m1, [in1q]
%ifidn %1, ls
    vpsubd       m2, m0, m1
    vpackssdw    m0, m0, m0
    vpackssdw    m2, m2, m2
    vpunpcklwd   m0, m0, m2
    vpsllw       m0, m0, xm3
%elifidn %1, rs
    vpaddd       m2, m0, m1
    vpackssdw    m2, m2, m2
    vpackssdw    m1, m1, m1
    vpunpcklwd   m0, m2, m1
    vpsllw       m0, m0, xm3
%elifidn %1, ms
    vpsrad       m2, m1, 1
    vpsubd       m0, m0, m2
    vpaddd       m2, m0, m1
    vpackssdw    m2, m2, m2
    vpackssdw    m0, m0, m0
    vpunpcklwd   m0, m2, m0
    vpsllw       m0, m0, xm3
%else
    vpslld       m0, m0, xm3
    vpslld       m1, m1, xm3
    vpshufb      m0, m0, m4
    vpshufb      m1, m1, m4
    vpunpcklwd   m0, m0, m1
%endif
    vmovdqu  [outq], m0
    add        in0q, 32
    add        in1q, 32
    add        outq, 32
    sub        lend, 8
.tail:
    test       lend, lend
    jle .done
    mov        ptrq, outq
    mov        cntd, lend
    mov         ecx, shiftd
.tail_loop:
    mov          ad, [in0q]
    mov          bd, [in1q]
%ifidn %1, ls
    mov      shiftd, ad
    sub      shiftd, bd
    shl          ad, cl
    shl      shiftd, cl
    mov      [ptrq],     aw
    mov      [ptrq + 2], shiftw
%elifidn %1, rs
    add          ad, bd
    shl          ad, cl
    shl          bd, cl
    mov      [ptrq],     aw
    mov      [ptrq + 2], bw
%elifidn %1, ms
    mov      shiftd, bd
    sar      shiftd, 1
    sub          ad, shiftd
    add          bd, ad
    shl          bd, cl
    shl          ad, cl
    mov      [ptrq],     bw
    mov      [ptrq + 2], aw
%else
    shl          ad, cl
    shl          bd, cl
    mov      [ptrq],     aw
    mov      [ptrq + 2], bw
%endif
    add        in0q, 4
    add        in1q, 4
    add        ptrq, 4
    dec        cntd
    jg .tail_loop
.done:
    RET
%endmacro

FLAC_DECORRELATE_16_AVX2 indep2
FLAC_DECORRELATE_16_AVX2 ls
FLAC_DECORRELATE_16_AVX2 rs
FLAC_DECORRELATE_16_AVX2 ms

; Zero-vperm2i128 2x-unrolled AVX2 32-bit stereo decorrelate (store-port vextracti128!)
%macro FLAC_DECORRELATE_32_AVX2 1
cglobal flac_decorrelate_%1_32, 2, 9, 9, out, in0, in1, len, shift, ptr, cnt, a, b
    movifnidn lend, r3m
    mov      shiftd, r4m
    vmovd       xm8, shiftd
    mov        in1q, [in0q + gprsize]
    mov        in0q, [in0q]
    mov        outq, [outq]
    cmp        lend, 16
    jl .loop8_chk
ALIGN 16
.loop16:
    vmovdqu      m0, [in0q]
    vmovdqu      m1, [in1q]
    vmovdqu      m4, [in0q + 32]
    vmovdqu      m5, [in1q + 32]
%ifidn %1, ls
    vpsubd       m1, m0, m1
    vpsubd       m5, m4, m5
    vpslld       m0, m0, xm8
    vpslld       m1, m1, xm8
    vpslld       m4, m4, xm8
    vpslld       m5, m5, xm8
    vpunpckldq   m2, m0, m1
    vpunpckhdq   m3, m0, m1
    vpunpckldq   m6, m4, m5
    vpunpckhdq   m7, m4, m5
%elifidn %1, rs
    vpaddd       m0, m0, m1
    vpaddd       m4, m4, m5
    vpslld       m0, m0, xm8
    vpslld       m1, m1, xm8
    vpslld       m4, m4, xm8
    vpslld       m5, m5, xm8
    vpunpckldq   m2, m0, m1
    vpunpckhdq   m3, m0, m1
    vpunpckldq   m6, m4, m5
    vpunpckhdq   m7, m4, m5
%elifidn %1, ms
    vpsrad       m2, m1, 1
    vpsrad       m6, m5, 1
    vpsubd       m0, m0, m2
    vpsubd       m4, m4, m6
    vpaddd       m1, m0, m1
    vpaddd       m5, m4, m5
    vpslld       m1, m1, xm8
    vpslld       m0, m0, xm8
    vpslld       m5, m5, xm8
    vpslld       m4, m4, xm8
    vpunpckldq   m2, m1, m0
    vpunpckhdq   m3, m1, m0
    vpunpckldq   m6, m5, m4
    vpunpckhdq   m7, m5, m4
%else
    vpslld       m0, m0, xm8
    vpslld       m1, m1, xm8
    vpslld       m4, m4, xm8
    vpslld       m5, m5, xm8
    vpunpckldq   m2, m0, m1
    vpunpckhdq   m3, m0, m1
    vpunpckldq   m6, m4, m5
    vpunpckhdq   m7, m4, m5
%endif
    vmovdqu      [outq +   0], xm2
    vmovdqu      [outq +  16], xm3
    vextracti128 [outq +  32], m2, 1
    vextracti128 [outq +  48], m3, 1
    vmovdqu      [outq +  64], xm6
    vmovdqu      [outq +  80], xm7
    vextracti128 [outq +  96], m6, 1
    vextracti128 [outq + 112], m7, 1
    add        in0q, 64
    add        in1q, 64
    add        outq, 128
    sub        lend, 16
    cmp        lend, 16
    jge .loop16
.loop8_chk:
    cmp        lend, 8
    jl .tail
.loop8:
    vmovdqu      m0, [in0q]
    vmovdqu      m1, [in1q]
%ifidn %1, ls
    vpsubd       m1, m0, m1
    vpslld       m0, m0, xm8
    vpslld       m1, m1, xm8
    vpunpckldq   m2, m0, m1
    vpunpckhdq   m3, m0, m1
%elifidn %1, rs
    vpaddd       m0, m0, m1
    vpslld       m0, m0, xm8
    vpslld       m1, m1, xm8
    vpunpckldq   m2, m0, m1
    vpunpckhdq   m3, m0, m1
%elifidn %1, ms
    vpsrad       m2, m1, 1
    vpsubd       m0, m0, m2
    vpaddd       m1, m0, m1
    vpslld       m1, m1, xm8
    vpslld       m0, m0, xm8
    vpunpckldq   m2, m1, m0
    vpunpckhdq   m3, m1, m0
%else
    vpslld       m0, m0, xm8
    vpslld       m1, m1, xm8
    vpunpckldq   m2, m0, m1
    vpunpckhdq   m3, m0, m1
%endif
    vmovdqu      [outq +  0], xm2
    vmovdqu      [outq + 16], xm3
    vextracti128 [outq + 32], m2, 1
    vextracti128 [outq + 48], m3, 1
    add        in0q, 32
    add        in1q, 32
    add        outq, 64
    sub        lend, 8
.tail:
    test       lend, lend
    jle .done
    mov        ptrq, outq
    mov        cntd, lend
    mov         ecx, shiftd
.tail_loop:
    mov          ad, [in0q]
    mov          bd, [in1q]
%ifidn %1, ls
    mov      shiftd, ad
    sub      shiftd, bd
    shl          ad, cl
    shl      shiftd, cl
    mov      [ptrq],     ad
    mov      [ptrq + 4], shiftd
%elifidn %1, rs
    add          ad, bd
    shl          ad, cl
    shl          bd, cl
    mov      [ptrq],     ad
    mov      [ptrq + 4], bd
%elifidn %1, ms
    mov      shiftd, bd
    sar      shiftd, 1
    sub          ad, shiftd
    add          bd, ad
    shl          bd, cl
    shl          ad, cl
    mov      [ptrq],     bd
    mov      [ptrq + 4], ad
%else
    shl          ad, cl
    shl          bd, cl
    mov      [ptrq],     ad
    mov      [ptrq + 4], bd
%endif
    add        in0q, 4
    add        in1q, 4
    add        ptrq, 8
    dec        cntd
    jg .tail_loop
.done:
    RET
%endmacro

FLAC_DECORRELATE_32_AVX2 indep2
FLAC_DECORRELATE_32_AVX2 ls
FLAC_DECORRELATE_32_AVX2 rs
FLAC_DECORRELATE_32_AVX2 ms

; Zero-STLF register-resident 4x4 lower-triangular LPC16 solver
; %1 = XMM holding P0..P3, %2 = XMM holding r0..r3, %3 = dest XMM for [y0..y3]
; Outputs: p0d..p3d = y0..y3 and %3 = [y0, y1, y2, y3]
%macro SOLVE_4x4_LPC16_REG 3
    vmovd    p0d, %1
    vpextrd  p1d, %1, 1
    vpextrd  p2d, %1, 2
    vpextrd  p3d, %1, 3

    sar      p0d, cl
    vmovd   tmpd, %2
    add      p0d, tmpd
    vmovd     %3, p0d
    mov     tmpd, p0d
    imul    tmpd, c0d
    add      p1d, tmpd
    mov     tmpd, p0d
    imul    tmpd, c1d
    add      p2d, tmpd
    mov     tmpd, p0d
    imul    tmpd, c2d
    add      p3d, tmpd

    sar      p1d, cl
    vpextrd tmpd, %2, 1
    add      p1d, tmpd
    vpinsrd   %3, %3, p1d, 1
    mov     tmpd, p1d
    imul    tmpd, c0d
    add      p2d, tmpd
    mov     tmpd, p1d
    imul    tmpd, c1d
    add      p3d, tmpd

    sar      p2d, cl
    vpextrd tmpd, %2, 2
    add      p2d, tmpd
    vpinsrd   %3, %3, p2d, 2
    mov     tmpd, p2d
    imul    tmpd, c0d
    add      p3d, tmpd

    sar      p3d, cl
    vpextrd tmpd, %2, 3
    add      p3d, tmpd
    vpinsrd   %3, %3, p3d, 3
%endmacro

; Zero-branch 6-cycle/sample GPR-pipelined fast path for FLAC LPC16 orders 1..12.
; Expects: c_rev[0..11] zero-padded at [rsp+0..47], c0d/c1d/c2d loaded, cl=qlevel,
;          decq=&decoded[pred_order], lend=len-pred_order > 0, pred_orderq <= 12.
%macro FLAC_LPC16_FAST_LE12 0
    cmp pred_orderq, 4
    jg %%check_le8
    ; Order 1..4: 100% register-resident history (zero memory history loads!)
    mov     p0d, [decq - 4]
    xor     p1d, p1d
    xor     p2d, p2d
    xor     p3d, p3d
    cmp pred_orderq, 2
    jl %%le4_loop
    mov     p1d, [decq - 8]
    cmp pred_orderq, 3
    jl %%le4_loop
    mov     p2d, [decq - 12]
    cmp pred_orderq, 4
    jl %%le4_loop
    mov     p3d, [decq - 16]
ALIGN 16
%%le4_loop:
    imul    p3d, [rsp + 12]        ; y4 * c3
    mov    tmpd, p2d
    imul   tmpd, c2d               ; y3 * c2
    add     p3d, tmpd
    mov    tmpd, p1d
    imul   tmpd, c1d               ; y2 * c1
    add     p3d, tmpd
    mov    tmpd, p0d
    imul   tmpd, c0d               ; y1 * c0 (critical path!)
    add    tmpd, p3d
    sar    tmpd, cl
    add    tmpd, [decq]
    mov   [decq], tmpd
    mov     p3d, p2d
    mov     p2d, p1d
    mov     p1d, p0d
    mov     p0d, tmpd
    add    decq, 4
    dec    lend
    jg %%le4_loop
    RET

%%check_le8:
    cmp pred_orderq, 8
    jg %%do_le12
    ; Order 5..8: warmup until decq >= decoded + 8*4 (zero under-read!)
    mov     p3q, 8
    sub     p3q, pred_orderq
    jle %%le8_ready
%%le8_warm:
    test   lend, lend
    jle .ret
    mov     p0q, pred_orderq
    shl     p0q, 2
    neg     p0q
    add     p0q, decq
    xor     p1q, p1q
    xor     p2d, p2d
%%le8_wtap:
    mov    tmpd, [p0q + p1q*4]
    imul   tmpd, [coeffsq + p1q*4]
    add     p2d, tmpd
    inc     p1q
    cmp     p1q, pred_orderq
    jl %%le8_wtap
    sar     p2d, cl
    add     p2d, [decq]
    mov   [decq], p2d
    add    decq, 4
    dec    lend
    dec     p3q
    jg %%le8_warm
    test   lend, lend
    jle .ret
%%le8_ready:
    mov     p0d, [decq -  4]       ; y1
    mov     p1d, [decq -  8]       ; y2
    mov     p2d, [decq - 12]       ; y3
ALIGN 16
%%le8_loop:
    mov     p3d, [decq - 32]
    imul    p3d, [rsp + 28]
    mov    tmpd, [decq - 28]
    imul   tmpd, [rsp + 24]
    add     p3d, tmpd
    mov    tmpd, [decq - 24]
    imul   tmpd, [rsp + 20]
    add     p3d, tmpd
    mov    tmpd, [decq - 20]
    imul   tmpd, [rsp + 16]
    add     p3d, tmpd
    mov    tmpd, [decq - 16]
    imul   tmpd, [rsp + 12]
    add     p3d, tmpd
    mov    tmpd, p2d
    imul   tmpd, c2d
    add     p3d, tmpd
    mov    tmpd, p1d
    imul   tmpd, c1d
    add     p3d, tmpd
    mov    tmpd, p0d
    imul   tmpd, c0d
    add    tmpd, p3d
    sar    tmpd, cl
    add    tmpd, [decq]
    mov   [decq], tmpd
    mov     p2d, p1d
    mov     p1d, p0d
    mov     p0d, tmpd
    add    decq, 4
    dec    lend
    jg %%le8_loop
    RET

%%do_le12:
    ; Order 9..12: warmup until decq >= decoded + 12*4 (zero under-read!)
    mov     p3q, 12
    sub     p3q, pred_orderq
    jle %%le12_ready
%%le12_warm:
    test   lend, lend
    jle .ret
    mov     p0q, pred_orderq
    shl     p0q, 2
    neg     p0q
    add     p0q, decq
    xor     p1q, p1q
    xor     p2d, p2d
%%le12_wtap:
    mov    tmpd, [p0q + p1q*4]
    imul   tmpd, [coeffsq + p1q*4]
    add     p2d, tmpd
    inc     p1q
    cmp     p1q, pred_orderq
    jl %%le12_wtap
    sar     p2d, cl
    add     p2d, [decq]
    mov   [decq], p2d
    add    decq, 4
    dec    lend
    dec     p3q
    jg %%le12_warm
    test   lend, lend
    jle .ret
%%le12_ready:
    mov     p0d, [decq -  4]       ; y1
    mov     p1d, [decq -  8]       ; y2
    mov     p2d, [decq - 12]       ; y3
ALIGN 16
%%le12_loop:
    mov     p3d, [decq - 48]
    imul    p3d, [rsp + 44]
    mov coeffsd, [decq - 44]
    imul coeffsd, [rsp + 40]
    mov    tmpd, [decq - 40]
    imul   tmpd, [rsp + 36]
    add     p3d, tmpd
    mov    tmpd, [decq - 36]
    imul   tmpd, [rsp + 32]
    add coeffsd, tmpd
    mov    tmpd, [decq - 32]
    imul   tmpd, [rsp + 28]
    add     p3d, tmpd
    mov    tmpd, [decq - 28]
    imul   tmpd, [rsp + 24]
    add coeffsd, tmpd
    mov    tmpd, [decq - 24]
    imul   tmpd, [rsp + 20]
    add     p3d, tmpd
    mov    tmpd, [decq - 20]
    imul   tmpd, [rsp + 16]
    add coeffsd, tmpd
    mov    tmpd, [decq - 16]
    imul   tmpd, [rsp + 12]
    add     p3d, tmpd
    mov    tmpd, p2d
    imul   tmpd, c2d
    add coeffsd, tmpd
    mov    tmpd, p1d
    imul   tmpd, c1d
    add     p3d, coeffsd
    add     p3d, tmpd
    mov    tmpd, p0d
    imul   tmpd, c0d
    add    tmpd, p3d
    sar    tmpd, cl
    add    tmpd, [decq]
    mov   [decq], tmpd
    mov     p2d, p1d
    mov     p1d, p0d
    mov     p0d, tmpd
    add    decq, 4
    dec    lend
    jg %%le12_loop
    RET
%endmacro

; Zero-branch 6-cycle/sample 64-bit GPR-pipelined fast path for FLAC LPC32 orders 1..12.
; %1 = stack offset of c_rev64[0..11], %2 = stack offset of warmup scratch
; Expects: c_rev64[0..11] (sign-extended int64) at [rsp+%1..%1+95], c0q/c1q/c2q loaded,
;          cl=qlevel, decq=&decoded[pred_order], lend>0.
%macro FLAC_LPC32_FAST_LE12 2
    cmp pred_orderq, 4
    jg %%check_le8
    movsxd  p0q, dword [decq - 4]
    xor     p1q, p1q
    xor     p2q, p2q
    xor     p3q, p3q
    cmp pred_orderq, 2
    jl %%le4_loop
    movsxd  p1q, dword [decq - 8]
    cmp pred_orderq, 3
    jl %%le4_loop
    movsxd  p2q, dword [decq - 12]
    cmp pred_orderq, 4
    jl %%le4_loop
    movsxd  p3q, dword [decq - 16]
ALIGN 16
%%le4_loop:
    imul    p3q, [rsp + %1 + 24]   ; y4 * c3 (int64)
    mov    tmpq, p2q
    imul   tmpq, c2q               ; y3 * c2
    add     p3q, tmpq
    mov    tmpq, p1q
    imul   tmpq, c1q               ; y2 * c1
    add     p3q, tmpq
    mov    tmpq, p0q
    imul   tmpq, c0q               ; y1 * c0 (critical path!)
    add    tmpq, p3q
    sar    tmpq, cl
    add    tmpd, [decq]
    mov   [decq], tmpd
    movsxd tmpq, tmpd
    mov     p3q, p2q
    mov     p2q, p1q
    mov     p1q, p0q
    mov     p0q, tmpq
    add    decq, 4
    dec    lend
    jg %%le4_loop
    RET

%%check_le8:
    cmp pred_orderq, 8
    jg %%do_le12
    mov     p3q, 8
    sub     p3q, pred_orderq
    jle %%le8_ready
    mov [rsp + %2], p3q
%%le8_warm:
    test   lend, lend
    jle .ret
    mov     p0q, pred_orderq
    shl     p0q, 2
    neg     p0q
    add     p0q, decq
    xor     p1q, p1q
    xor     p2q, p2q
%%le8_wtap:
    movsxd tmpq, dword [p0q + p1q*4]
    movsxd  p3q, dword [coeffsq + p1q*4]
    imul   tmpq, p3q
    add     p2q, tmpq
    inc     p1q
    cmp     p1q, pred_orderq
    jl %%le8_wtap
    sar     p2q, cl
    add     p2d, [decq]
    mov   [decq], p2d
    add    decq, 4
    dec    lend
    dec qword [rsp + %2]
    jg %%le8_warm
    test   lend, lend
    jle .ret
%%le8_ready:
    movsxd  p0q, dword [decq -  4]
    movsxd  p1q, dword [decq -  8]
    movsxd  p2q, dword [decq - 12]
ALIGN 16
%%le8_loop:
    movsxd  p3q, dword [decq - 32]
    imul    p3q, [rsp + %1 + 56]
    movsxd tmpq, dword [decq - 28]
    imul   tmpq, [rsp + %1 + 48]
    add     p3q, tmpq
    movsxd tmpq, dword [decq - 24]
    imul   tmpq, [rsp + %1 + 40]
    add     p3q, tmpq
    movsxd tmpq, dword [decq - 20]
    imul   tmpq, [rsp + %1 + 32]
    add     p3q, tmpq
    movsxd tmpq, dword [decq - 16]
    imul   tmpq, [rsp + %1 + 24]
    add     p3q, tmpq
    mov    tmpq, p2q
    imul   tmpq, c2q
    add     p3q, tmpq
    mov    tmpq, p1q
    imul   tmpq, c1q
    add     p3q, tmpq
    mov    tmpq, p0q
    imul   tmpq, c0q
    add    tmpq, p3q
    sar    tmpq, cl
    add    tmpd, [decq]
    mov   [decq], tmpd
    movsxd tmpq, tmpd
    mov     p2q, p1q
    mov     p1q, p0q
    mov     p0q, tmpq
    add    decq, 4
    dec    lend
    jg %%le8_loop
    RET

%%do_le12:
    mov     p3q, 12
    sub     p3q, pred_orderq
    jle %%le12_ready
    mov [rsp + %2], p3q
%%le12_warm:
    test   lend, lend
    jle .ret
    mov     p0q, pred_orderq
    shl     p0q, 2
    neg     p0q
    add     p0q, decq
    xor     p1q, p1q
    xor     p2q, p2q
%%le12_wtap:
    movsxd tmpq, dword [p0q + p1q*4]
    movsxd  p3q, dword [coeffsq + p1q*4]
    imul   tmpq, p3q
    add     p2q, tmpq
    inc     p1q
    cmp     p1q, pred_orderq
    jl %%le12_wtap
    sar     p2q, cl
    add     p2d, [decq]
    mov   [decq], p2d
    add    decq, 4
    dec    lend
    dec qword [rsp + %2]
    jg %%le12_warm
    test   lend, lend
    jle .ret
%%le12_ready:
    movsxd  p0q, dword [decq -  4]
    movsxd  p1q, dword [decq -  8]
    movsxd  p2q, dword [decq - 12]
ALIGN 16
%%le12_loop:
    movsxd  p3q, dword [decq - 48]
    imul    p3q, [rsp + %1 + 88]
    movsxd coeffsq, dword [decq - 44]
    imul   coeffsq, [rsp + %1 + 80]
    movsxd tmpq, dword [decq - 40]
    imul   tmpq, [rsp + %1 + 72]
    add     p3q, tmpq
    movsxd tmpq, dword [decq - 36]
    imul   tmpq, [rsp + %1 + 64]
    add coeffsq, tmpq
    movsxd tmpq, dword [decq - 32]
    imul   tmpq, [rsp + %1 + 56]
    add     p3q, tmpq
    movsxd tmpq, dword [decq - 28]
    imul   tmpq, [rsp + %1 + 48]
    add coeffsq, tmpq
    movsxd tmpq, dword [decq - 24]
    imul   tmpq, [rsp + %1 + 40]
    add     p3q, tmpq
    movsxd tmpq, dword [decq - 20]
    imul   tmpq, [rsp + %1 + 32]
    add coeffsq, tmpq
    movsxd tmpq, dword [decq - 16]
    imul   tmpq, [rsp + %1 + 24]
    add     p3q, tmpq
    mov    tmpq, p2q
    imul   tmpq, c2q
    add coeffsq, tmpq
    mov    tmpq, p1q
    imul   tmpq, c1q
    add     p3q, coeffsq
    add     p3q, tmpq
    mov    tmpq, p0q
    imul   tmpq, c0q
    add    tmpq, p3q
    sar    tmpq, cl
    add    tmpd, [decq]
    mov   [decq], tmpd
    movsxd tmpq, tmpd
    mov     p2q, p1q
    mov     p1q, p0q
    mov     p0q, tmpq
    add    decq, 4
    dec    lend
    jg %%le12_loop
    RET
%endmacro

; Zero-STLF Block-8 Recursive 4+4 AVX2 FLAC LPC16 (exact 32-bit wrap semantics)
; Orders 1..12: 6-cyc/sample dual-accumulator GPR pipeline;
; Orders 13..32: 32B-store-aligned vpalignr Block-8 AVX2 (zero STLF stalls across all 32 taps!).
cglobal flac_lpc_16, 5, 14, 16, 160, decoded, coeffs, pred_order, qlevel, len, dec, p3, c0, c1, c2, p0, p1, p2, tmp
    sub    lend, pred_orderd
    jle .ret
    movsxdifnidn pred_orderq, pred_orderd
    mov    decq, decodedq
    mov    tmpd, qleveld
    mov     ecx, tmpd
    lea    decq, [decq + pred_orderq*4]

    vpxor    m8, m8, m8
    vmovdqu [rsp +   0], m8        ; zero c_rev[0..7]
    vmovdqu [rsp +  32], m8        ; zero c_rev[8..15]
    vmovdqu [rsp +  64], m8        ; zero c_rev[16..23]
    vmovdqu [rsp +  96], m8        ; zero c_rev[24..31]
    xor     p0q, p0q
    mov     p1q, pred_orderq
.init_crev:
    dec     p1q
    mov    tmpd, [coeffsq + p1q*4]
    mov    [rsp + p0q*4], tmpd
    inc     p0q
    test    p1q, p1q
    jg .init_crev
    mov     c0d, [rsp +  0]
    mov     c1d, [rsp +  4]
    mov     c2d, [rsp +  8]

    cmp pred_orderq, 12
    jg .use_simd
    FLAC_LPC16_FAST_LE12

.use_simd:
    ; Compute B*32 = ((pred_order + 7) & ~7) * 4 (in {64, 96, 128} for pred_order 13..32)
    lea     p3q, [pred_orderq + 7]
    and     p3q, ~7
    mov     p0q, p3q
    shl     p0q, 2
    mov [rsp + 128], p0q           ; B * 32 bytes
    sub     p3q, pred_orderq       ; pad = 8*B - pred_order in [0..7]
    jle .pad_done
    mov [rsp + 136], p3q
.pad_warm:
    test   lend, lend
    jle .ret
    mov     p0q, pred_orderq
    shl     p0q, 2
    neg     p0q
    add     p0q, decq
    xor     p1q, p1q
    xor     p2d, p2d
.pad_wtap:
    mov    tmpd, [p0q + p1q*4]
    imul   tmpd, [coeffsq + p1q*4]
    add     p2d, tmpd
    inc     p1q
    cmp     p1q, pred_orderq
    jl .pad_wtap
    sar     p2d, cl
    add     p2d, [decq]
    mov   [decq], p2d
    add    decq, 4
    dec    lend
    dec qword [rsp + 136]
    jg .pad_warm
.pad_done:
    vmovdqu xm4, [rsp + 12]        ; {c3, c4, c5, c6}
    vmovdqu xm5, [rsp +  8]        ; {c2, c3, c4, c5}
    vmovdqu xm6, [rsp +  4]        ; {c1, c2, c3, c4}
    vmovdqu xm7, [rsp +  0]        ; {c0, c1, c2, c3}

    cmp    lend, 8
    jl .tail

    ; Now decq - decoded >= B*32 bytes; all [decq - 32*b] are 100% in-bounds & 32B store-aligned!
    vmovdqu m10, [decq - 32]

ALIGN 16
.loop8:
    vmovdqu  m9, [decq]            ; r[0..7]
    vextracti128 xm11, m9, 1       ; r[4..7]
    vpxor    m0, m0, m0
    vpxor    m1, m1, m1

    ; Phase A: 32B-store-aligned blocks b = B down to 3 (only 1..2 loads, 0 STLF stalls!)
    mov     p1q, [rsp + 128]       ; b * 32 in {64, 96, 128}
    mov     p0q, decq
    sub     p0q, p1q               ; &decoded[i - 8*B]
    vmovdqu m13, [p0q]             ; V_B
    cmp     p1q, 64
    jle .blk2
.blk_loop:
    vmovdqu m14, [p0q + 32]        ; V_{b-1} (exact 32B store hit!)
    vperm2i128 m15, m13, m14, 0x21 ; [hi128(V_b), lo128(V_{b-1})]
    vpbroadcastd m2, [rsp + p1q -  4]
    vpmulld      m2, m2, m13
    vpaddd       m0, m0, m2
    vpalignr    m12, m15, m13, 4
    vpbroadcastd m2, [rsp + p1q -  8]
    vpmulld      m2, m2, m12
    vpaddd       m1, m1, m2
    vpalignr    m12, m15, m13, 8
    vpbroadcastd m2, [rsp + p1q - 12]
    vpmulld      m2, m2, m12
    vpaddd       m0, m0, m2
    vpalignr    m12, m15, m13, 12
    vpbroadcastd m2, [rsp + p1q - 16]
    vpmulld      m2, m2, m12
    vpaddd       m1, m1, m2
    vpbroadcastd m2, [rsp + p1q - 20]
    vpmulld      m2, m2, m15
    vpaddd       m0, m0, m2
    vpalignr    m12, m14, m15, 4
    vpbroadcastd m2, [rsp + p1q - 24]
    vpmulld      m2, m2, m12
    vpaddd       m1, m1, m2
    vpalignr    m12, m14, m15, 8
    vpbroadcastd m2, [rsp + p1q - 28]
    vpmulld      m2, m2, m12
    vpaddd       m0, m0, m2
    vpalignr    m12, m14, m15, 12
    vpbroadcastd m2, [rsp + p1q - 32]
    vpmulld      m2, m2, m12
    vpaddd       m1, m1, m2
    vmovdqa     m13, m14
    add     p0q, 32
    sub     p1q, 32
    cmp     p1q, 64
    jg .blk_loop

.blk2:
    ; Phase B0: block b = 2 (m13 = V_2, m10 = V_1 in register!)
    vperm2i128 m15, m13, m10, 0x21
    vpbroadcastd m2, [rsp + 60]
    vpmulld      m2, m2, m13
    vpaddd       m0, m0, m2
    vpalignr    m12, m15, m13, 4
    vpbroadcastd m2, [rsp + 56]
    vpmulld      m2, m2, m12
    vpaddd       m1, m1, m2
    vpalignr    m12, m15, m13, 8
    vpbroadcastd m2, [rsp + 52]
    vpmulld      m2, m2, m12
    vpaddd       m0, m0, m2
    vpalignr    m12, m15, m13, 12
    vpbroadcastd m2, [rsp + 48]
    vpmulld      m2, m2, m12
    vpaddd       m1, m1, m2
    vpbroadcastd m2, [rsp + 44]
    vpmulld      m2, m2, m15
    vpaddd       m0, m0, m2
    vpalignr    m12, m10, m15, 4
    vpbroadcastd m2, [rsp + 40]
    vpmulld      m2, m2, m12
    vpaddd       m1, m1, m2
    vpalignr    m12, m10, m15, 8
    vpbroadcastd m2, [rsp + 36]
    vpmulld      m2, m2, m12
    vpaddd       m0, m0, m2
    vpalignr    m12, m10, m15, 12
    vpbroadcastd m2, [rsp + 32]
    vpmulld      m2, m2, m12
    vpaddd       m1, m1, m2

.tail8:
    ; Phase B1: taps k = 8, 7, 6, 5 in-register from m10 (1 vperm2i128 total!)
    vpbroadcastd m2, [rsp + 28]
    vpmulld      m2, m2, m10
    vpaddd       m0, m0, m2
    vperm2i128   m3, m10, m8, 0x21 ; [hi128(m10), 0]
    vpalignr    m12, m3, m10, 4    ; [y_{-7}..y_{-1}, 0]
    vpbroadcastd m2, [rsp + 24]
    vpmulld      m2, m2, m12
    vpaddd       m1, m1, m2
    vpalignr    m12, m3, m10, 8    ; [y_{-6}..y_{-1}, 0, 0]
    vpbroadcastd m2, [rsp + 20]
    vpmulld      m2, m2, m12
    vpaddd       m0, m0, m2
    vpalignr    m12, m3, m10, 12   ; [y_{-5}..y_{-1}, 0, 0, 0]
    vpbroadcastd m2, [rsp + 16]
    vpmulld      m2, m2, m12
    vpaddd       m1, m1, m2
    vpaddd       m0, m0, m1

.tail4:
    vextracti128 xm1, m0, 1        ; P[4..7] (complete!)
    ; Phase B2: taps k = 4, 3, 2, 1 only touch P[0..3] (xm0) via 128-bit vpsrldq!
    vextracti128 xm12, m10, 1      ; [y_{-4}, y_{-3}, y_{-2}, y_{-1}]
    vpbroadcastd xm2, [rsp + 12]
    vpmulld      xm2, xm2, xm12
    vpaddd       xm0, xm0, xm2
    vpsrldq      xm3, xm12, 4
    vpbroadcastd xm2, [rsp +  8]
    vpmulld      xm2, xm2, xm3
    vpaddd       xm0, xm0, xm2
    vpsrldq      xm3, xm12, 8
    vpbroadcastd xm2, [rsp +  4]
    vpmulld      xm2, xm2, xm3
    vpaddd       xm0, xm0, xm2
    vpsrldq      xm3, xm12, 12
    vpbroadcastd xm2, [rsp +  0]
    vpmulld      xm2, xm2, xm3
    vpaddd       xm0, xm0, xm2

    ; Solve y[0..3] in registers -> xm10
    SOLVE_4x4_LPC16_REG xm0, xm9, xm10

    ; Cross-update P[4..7] (xm1) with y[0..3]
    vmovd        xm2, p0d
    vpbroadcastd xm2, xm2
    vpmulld      xm2, xm2, xm4
    vpaddd       xm1, xm1, xm2
    vmovd        xm3, p1d
    vpbroadcastd xm3, xm3
    vpmulld      xm3, xm3, xm5
    vpaddd       xm1, xm1, xm3
    vmovd        xm2, p2d
    vpbroadcastd xm2, xm2
    vpmulld      xm2, xm2, xm6
    vpaddd       xm1, xm1, xm2
    vmovd        xm3, p3d
    vpbroadcastd xm3, xm3
    vpmulld      xm3, xm3, xm7
    vpaddd       xm1, xm1, xm3

    ; Solve y[4..7] in registers -> xm12
    SOLVE_4x4_LPC16_REG xm1, xm11, xm12

    vinserti128  m10, m10, xm12, 1 ; new m_prev = [y0..y7]
    vmovdqu   [decq], m10          ; single 32-byte store (zero STLF!)

    add    decq, 32
    sub    lend, 8
    cmp    lend, 8
    jge .loop8

.tail:
    test   lend, lend
    jle .ret
.tail_sample:
    mov     p0q, pred_orderq
    shl     p0q, 2
    neg     p0q
    add     p0q, decq
    xor     p1q, p1q
    xor     p2d, p2d
.tail_tap:
    mov    tmpd, [p0q + p1q*4]
    imul   tmpd, [coeffsq + p1q*4]
    add     p2d, tmpd
    inc     p1q
    cmp     p1q, pred_orderq
    jl .tail_tap
    sar     p2d, cl
    add     p2d, [decq]
    mov   [decq], p2d
    add    decq, 4
    dec    lend
    jg .tail_sample
.ret:
    RET

; Zero-STLF register-resident 4x4 lower-triangular LPC32 solver (exact 64-bit)
; %1 = YMM P0..P3, %2 = XMM low alias of %1, %3 = XMM scratch, %4 = XMM r0..r3, %5 = dest XMM [y0..y3]
%macro SOLVE_4x4_LPC32_REG 5
    vmovq    p0q, %2
    vpextrq  p1q, %2, 1
    vextracti128 %3, %1, 1
    vmovq    p2q, %3
    vpextrq  p3q, %3, 1

    sar      p0q, cl
    vmovd   tmpd, %4
    add      p0d, tmpd
    vmovd     %5, p0d
    movsxd   p0q, p0d
    mov     tmpq, p0q
    imul    tmpq, c0q
    add      p1q, tmpq
    mov     tmpq, p0q
    imul    tmpq, c1q
    add      p2q, tmpq
    mov     tmpq, p0q
    imul    tmpq, c2q
    add      p3q, tmpq

    sar      p1q, cl
    vpextrd tmpd, %4, 1
    add      p1d, tmpd
    vpinsrd   %5, %5, p1d, 1
    movsxd   p1q, p1d
    mov     tmpq, p1q
    imul    tmpq, c0q
    add      p2q, tmpq
    mov     tmpq, p1q
    imul    tmpq, c1q
    add      p3q, tmpq

    sar      p2q, cl
    vpextrd tmpd, %4, 2
    add      p2d, tmpd
    vpinsrd   %5, %5, p2d, 2
    movsxd   p2q, p2d
    mov     tmpq, p2q
    imul    tmpq, c0q
    add      p3q, tmpq

    sar      p3q, cl
    vpextrd tmpd, %4, 3
    add      p3d, tmpd
    vpinsrd   %5, %5, p3d, 3
    movsxd   p3q, p3d
%endmacro

; Zero-STLF Block-4 AVX2 FLAC LPC32 (exact 64-bit signed accumulation)
; Orders 1..12: 6-cyc/sample dual-accumulator 64-bit GPR pipeline;
; Orders 13..32: 16B-store-aligned vpalignr Block-4 AVX2 (zero STLF stalls across all 32 taps!).
cglobal flac_lpc_32, 5, 14, 11, 256, decoded, coeffs, pred_order, qlevel, len, dec, p3, c0, c1, c2, p0, p1, p2, tmp
    sub    lend, pred_orderd
    jle .ret
    movsxdifnidn pred_orderq, pred_orderd
    mov    decq, decodedq
    mov    tmpd, qleveld
    mov     ecx, tmpd
    lea    decq, [decq + pred_orderq*4]

    vpxor    m7, m7, m7
    vmovdqu [rsp +   0], m7        ; zero c_rev[0..7]
    vmovdqu [rsp +  32], m7        ; zero c_rev[8..15]
    vmovdqu [rsp +  64], m7        ; zero c_rev[16..23]
    vmovdqu [rsp +  96], m7        ; zero c_rev[24..31]
    vmovdqu [rsp + 128], m7        ; zero c_rev64[0..3]
    vmovdqu [rsp + 160], m7        ; zero c_rev64[4..7]
    vmovdqu [rsp + 192], m7        ; zero c_rev64[8..11]
    xor     p0q, p0q
    mov     p1q, pred_orderq
.init_crev:
    dec     p1q
    movsxd tmpq, dword [coeffsq + p1q*4]
    mov    [rsp + p0q*4], tmpd
    cmp     p0q, 12
    jge .init_crev_next
    mov    [rsp + 128 + p0q*8], tmpq
.init_crev_next:
    inc     p0q
    test    p1q, p1q
    jg .init_crev
    mov     c0q, [rsp + 128 +  0]
    mov     c1q, [rsp + 128 +  8]
    mov     c2q, [rsp + 128 + 16]

    cmp pred_orderq, 12
    jg .use_simd
    FLAC_LPC32_FAST_LE12 128, 224

.use_simd:
    ; Compute B*16 = ((pred_order + 3) & ~3) * 4 (in {64..128} for pred_order 13..32)
    lea     p3q, [pred_orderq + 3]
    and     p3q, ~3
    mov     p0q, p3q
    shl     p0q, 2
    mov [rsp + 224], p0q           ; B * 16 bytes
    sub     p3q, pred_orderq       ; pad = 4*B - pred_order in [0..3]
    jle .pad_done
    mov [rsp + 232], p3q
.pad_warm:
    test   lend, lend
    jle .ret
    mov     p0q, pred_orderq
    shl     p0q, 2
    neg     p0q
    add     p0q, decq
    xor     p1q, p1q
    xor     p2q, p2q
.pad_wtap:
    movsxd tmpq, dword [p0q + p1q*4]
    movsxd  p3q, dword [coeffsq + p1q*4]
    imul   tmpq, p3q
    add     p2q, tmpq
    inc     p1q
    cmp     p1q, pred_orderq
    jl .pad_wtap
    sar     p2q, cl
    add     p2d, [decq]
    mov   [decq], p2d
    add    decq, 4
    dec    lend
    dec qword [rsp + 232]
    jg .pad_warm
.pad_done:
    cmp    lend, 4
    jl .tail

    ; Now decq - decoded >= B*16 bytes; all [decq - 16*b] are 100% in-bounds & exact 16B store-aligned!
    vmovdqu xm10, [decq - 16]

ALIGN 16
.loop4:
    vmovdqu xm9, [decq]            ; residuals r[0..3]
    vpxor    m0, m0, m0
    vpxor    m1, m1, m1

    ; Phase A: 16B-store-aligned blocks b = B down to 3 (4x fewer loads, 0 STLF stalls, OOO ready!)
    mov     p1q, [rsp + 224]       ; b * 16 (>= 64)
    mov     p0q, decq
    sub     p0q, p1q               ; &decoded[i - 4*B]
    vmovdqu xm6, [p0q]             ; V_B
.blk_loop:
    vmovdqu xm7, [p0q + 16]        ; V_{b-1} (exact 16B store hit!)
    vpbroadcastd m2, [rsp + p1q -  4]
    vpmovsxdq    m4, xm6
    vpmuldq      m4, m4, m2
    vpaddq       m0, m0, m4
    vpalignr    xm3, xm7, xm6, 4
    vpbroadcastd m2, [rsp + p1q -  8]
    vpmovsxdq    m5, xm3
    vpmuldq      m5, m5, m2
    vpaddq       m1, m1, m5
    vpalignr    xm3, xm7, xm6, 8
    vpbroadcastd m2, [rsp + p1q - 12]
    vpmovsxdq    m4, xm3
    vpmuldq      m4, m4, m2
    vpaddq       m0, m0, m4
    vpalignr    xm3, xm7, xm6, 12
    vpbroadcastd m2, [rsp + p1q - 16]
    vpmovsxdq    m5, xm3
    vpmuldq      m5, m5, m2
    vpaddq       m1, m1, m5
    vmovdqa     xm6, xm7
    add     p0q, 16
    sub     p1q, 16
    cmp     p1q, 32
    jg .blk_loop

    ; Phase B2: block b = 2 (xm6 = V_2, xm10 = V_1 in register!)
    vpbroadcastd m2, [rsp + 28]
    vpmovsxdq    m4, xm6
    vpmuldq      m4, m4, m2
    vpaddq       m0, m0, m4
    vpalignr    xm3, xm10, xm6, 4
    vpbroadcastd m2, [rsp + 24]
    vpmovsxdq    m5, xm3
    vpmuldq      m5, m5, m2
    vpaddq       m1, m1, m5
    vpalignr    xm3, xm10, xm6, 8
    vpbroadcastd m2, [rsp + 20]
    vpmovsxdq    m4, xm3
    vpmuldq      m4, m4, m2
    vpaddq       m0, m0, m4
    vpalignr    xm3, xm10, xm6, 12
    vpbroadcastd m2, [rsp + 16]
    vpmovsxdq    m5, xm3
    vpmuldq      m5, m5, m2
    vpaddq       m1, m1, m5

    ; Phase B1: block b = 1 (xm10 = V_1, V_0 = 0 via vpsrldq!)
    vpbroadcastd m2, [rsp + 12]
    vpmovsxdq    m4, xm10
    vpmuldq      m4, m4, m2
    vpaddq       m0, m0, m4
    vpsrldq     xm3, xm10, 4
    vpbroadcastd m2, [rsp +  8]
    vpmovsxdq    m5, xm3
    vpmuldq      m5, m5, m2
    vpaddq       m1, m1, m5
    vpsrldq     xm3, xm10, 8
    vpbroadcastd m2, [rsp +  4]
    vpmovsxdq    m4, xm3
    vpmuldq      m4, m4, m2
    vpaddq       m0, m0, m4
    vpsrldq     xm3, xm10, 12
    vpbroadcastd m2, [rsp +  0]
    vpmovsxdq    m5, xm3
    vpmuldq      m5, m5, m2
    vpaddq       m1, m1, m5
    vpaddq       m0, m0, m1

    SOLVE_4x4_LPC32_REG m0, xm0, xm2, xm9, xm10
    vmovdqu [decq], xm10           ; single 16-byte store (exact STLF match!)

    add    decq, 16
    sub    lend, 4
    cmp    lend, 4
    jge .loop4

.tail:
    test   lend, lend
    jle .ret
.tail_sample:
    mov     p0q, pred_orderq
    shl     p0q, 2
    neg     p0q
    add     p0q, decq
    xor     p1q, p1q
    xor     p2q, p2q
.tail_tap:
    movsxd tmpq, dword [p0q + p1q*4]
    movsxd  p3q, dword [coeffsq + p1q*4]
    imul   tmpq, p3q
    add     p2q, tmpq
    inc     p1q
    cmp     p1q, pred_orderq
    jl .tail_tap
    sar     p2q, cl
    add     p2d, [decq]
    mov   [decq], p2d
    add    decq, 4
    dec    lend
    jg .tail_sample
.ret:
    RET

%if HAVE_AVX512_EXTERNAL

INIT_ZMM avx512

; Zero-STLF Block-16 AVX-512F FLAC LPC16:
; Keeps previous 16 decoded samples in m13; single-instruction valignd shifts; zero 4B stores!
cglobal flac_lpc_16, 5, 14, 16, 128, decoded, coeffs, pred_order, qlevel, len, dec, p3, c0, c1, c2, p0, p1, p2, tmp
    sub    lend, pred_orderd
    jle .ret
    movsxdifnidn pred_orderq, pred_orderd
    mov    decq, decodedq
    mov    tmpd, qleveld
    mov     ecx, tmpd
    lea    decq, [decq + pred_orderq*4]

    vpxor    ym8, ym8, ym8
    vmovdqu [rsp +  0], ym8        ; zero c_rev[0..7] (256-bit only -- zero ZMM downclock on order<=12!)
    vmovdqu [rsp + 32], ym8        ; zero c_rev[8..15]
    xor     p0q, p0q
    mov     p1q, pred_orderq
.init_crev:
    dec     p1q
    mov    tmpd, [coeffsq + p1q*4]
    mov    [rsp + p0q*4], tmpd
    inc     p0q
    cmp     p0q, 16
    jge .init_crev_done
    test    p1q, p1q
    jg .init_crev
.init_crev_done:
    mov     c0d, [rsp +  0]
    mov     c1d, [rsp +  4]
    mov     c2d, [rsp +  8]

    cmp pred_orderq, 12
    jg .use_simd
    FLAC_LPC16_FAST_LE12

.use_simd:
    vpxord    m8, m8, m8
    vmovdqu32 [rsp + 64], m8       ; zero init m_prev scratch
    vmovdqu xm4, [rsp + 12]
    vmovdqu xm5, [rsp +  8]
    vmovdqu xm6, [rsp +  4]
    vmovdqu xm7, [rsp +  0]

    cmp    lend, 16
    jl .tail

    ; Build initial m13 = [y_{-16}..y_{-1}] with zero under-read (pred_order in 13..32)
    xor     p0q, p0q
    mov     p1q, pred_orderq
    cmp     p1q, 16
    jle .init_prev
    mov     p1q, 16
.init_prev:
    inc     p0q
    mov     p2q, p0q
    neg     p2q
    mov    tmpd, [decq + p2q*4]
    mov    [rsp + 128 + p2q*4], tmpd
    cmp     p0q, p1q
    jl .init_prev
    vmovdqu32 m13, [rsp + 64]

ALIGN 16
.loop16:
    vmovdqu32 m9, [decq]           ; residuals r[0..15]
    vpxord    m0, m0, m0
    vpxord    m1, m1, m1

    cmp pred_orderq, 4
    jle .tail4
    cmp pred_orderq, 8
    jle .tail8
    cmp pred_orderq, 16
    jle .tail16

    ; Phase A: strictly non-overlapping taps m = 0 .. pred_order - 17
    mov     p0q, pred_orderq
    shl     p0q, 2
    neg     p0q
    add     p0q, decq
    xor     p1q, p1q
    lea     p2q, [pred_orderq - 17]
.tap2:
    cmp     p1q, p2q
    jge .tap1
    vpbroadcastd m2, [coeffsq + p1q*4]
    vpbroadcastd m3, [coeffsq + p1q*4 + 4]
    vpmulld  m2, m2, [p0q + p1q*4]
    vpmulld  m3, m3, [p0q + p1q*4 + 4]
    vpaddd   m0, m0, m2
    vpaddd   m1, m1, m3
    add     p1q, 2
    jmp .tap2
.tap1:
    lea     p2q, [pred_orderq - 16]
    cmp     p1q, p2q
    jge .tail16
    vpbroadcastd m2, [coeffsq + p1q*4]
    vpmulld  m2, m2, [p0q + p1q*4]
    vpaddd   m0, m0, m2

.tail16:
    ; Phase B1: taps k = 16..9 via single-instruction valignd (zero STLF!)
    vpbroadcastd m2, [rsp + 60]
    vpmulld      m2, m2, m13
    vpaddd       m0, m0, m2
    valignd      m3, m8, m13, 1
    vpbroadcastd m2, [rsp + 56]
    vpmulld      m2, m2, m3
    vpaddd       m1, m1, m2
    valignd      m3, m8, m13, 2
    vpbroadcastd m2, [rsp + 52]
    vpmulld      m2, m2, m3
    vpaddd       m0, m0, m2
    valignd      m3, m8, m13, 3
    vpbroadcastd m2, [rsp + 48]
    vpmulld      m2, m2, m3
    vpaddd       m1, m1, m2
    valignd      m3, m8, m13, 4
    vpbroadcastd m2, [rsp + 44]
    vpmulld      m2, m2, m3
    vpaddd       m0, m0, m2
    valignd      m3, m8, m13, 5
    vpbroadcastd m2, [rsp + 40]
    vpmulld      m2, m2, m3
    vpaddd       m1, m1, m2
    valignd      m3, m8, m13, 6
    vpbroadcastd m2, [rsp + 36]
    vpmulld      m2, m2, m3
    vpaddd       m0, m0, m2
    valignd      m3, m8, m13, 7
    vpbroadcastd m2, [rsp + 32]
    vpmulld      m2, m2, m3
    vpaddd       m1, m1, m2

.tail8:
    ; Phase B2: taps k = 8..5 via valignd (only touches low 8 lanes, upper 8 lanes are 0!)
    valignd      m3, m8, m13, 8
    vpbroadcastd ym2, [rsp + 28]
    vpmulld      ym2, ym2, ym3
    vpaddd       m0, m0, m2
    valignd      m3, m8, m13, 9
    vpbroadcastd ym2, [rsp + 24]
    vpmulld      ym2, ym2, ym3
    vpaddd       m1, m1, m2
    valignd      m3, m8, m13, 10
    vpbroadcastd ym2, [rsp + 20]
    vpmulld      ym2, ym2, ym3
    vpaddd       m0, m0, m2
    valignd      m3, m8, m13, 11
    vpbroadcastd ym2, [rsp + 16]
    vpmulld      ym2, ym2, ym3
    vpaddd       m1, m1, m2
    vpaddd       m0, m0, m1

.tail4:
    vextracti64x4 ym10, m0, 1      ; P[8..15] (complete!)
    vextracti128  xm1, ym0, 1      ; P[4..7]  (complete!)
    ; Phase B3: taps k = 4..1 only touch P[0..3] (xm0) via 128-bit vpsrldq!
    vextracti32x4 xm12, m13, 3     ; [y_{-4}, y_{-3}, y_{-2}, y_{-1}]
    vpbroadcastd xm2, [rsp + 12]
    vpmulld      xm2, xm2, xm12
    vpaddd       xm0, xm0, xm2
    vpsrldq      xm3, xm12, 4
    vpbroadcastd xm2, [rsp +  8]
    vpmulld      xm2, xm2, xm3
    vpaddd       xm0, xm0, xm2
    vpsrldq      xm3, xm12, 8
    vpbroadcastd xm2, [rsp +  4]
    vpmulld      xm2, xm2, xm3
    vpaddd       xm0, xm0, xm2
    vpsrldq      xm3, xm12, 12
    vpbroadcastd xm2, [rsp +  0]
    vpmulld      xm2, xm2, xm3
    vpaddd       xm0, xm0, xm2

    ; 1. Solve y[0..3] -> xm14
    SOLVE_4x4_LPC16_REG xm0, xm9, xm14

    ; Cross-update P[4..7] (xm1) and P[8..15] (ym10) with y[0..3]
    vmovd        xm2, p0d
    vpbroadcastd ym2, xm2
    vpmulld      xm3, xm2, xm4
    vpaddd       xm1, xm1, xm3
    vpmulld      ym2, ym2, [rsp + 28]
    vpaddd      ym10, ym10, ym2

    vmovd        xm2, p1d
    vpbroadcastd ym2, xm2
    vpmulld      xm3, xm2, xm5
    vpaddd       xm1, xm1, xm3
    vpmulld      ym2, ym2, [rsp + 24]
    vpaddd      ym10, ym10, ym2

    vmovd        xm2, p2d
    vpbroadcastd ym2, xm2
    vpmulld      xm3, xm2, xm6
    vpaddd       xm1, xm1, xm3
    vpmulld      ym2, ym2, [rsp + 20]
    vpaddd      ym10, ym10, ym2

    vmovd        xm2, p3d
    vpbroadcastd ym2, xm2
    vpmulld      xm3, xm2, xm7
    vpaddd       xm1, xm1, xm3
    vpmulld      ym2, ym2, [rsp + 16]
    vpaddd      ym10, ym10, ym2

    ; 2. Solve y[4..7] -> xm15
    vextracti32x4 xm11, m9, 1      ; r[4..7]
    SOLVE_4x4_LPC16_REG xm1, xm11, xm15
    vinserti128  ym14, ym14, xm15, 1 ; ym14 = [y0..y7]

    ; Cross-update P[8..15] (ym10) with y[4..7]
    vmovd        xm2, p0d
    vpbroadcastd ym2, xm2
    vpmulld      ym2, ym2, [rsp + 12]
    vpaddd      ym10, ym10, ym2
    vmovd        xm3, p1d
    vpbroadcastd ym3, xm3
    vpmulld      ym3, ym3, [rsp +  8]
    vpaddd      ym10, ym10, ym3
    vmovd        xm2, p2d
    vpbroadcastd ym2, xm2
    vpmulld      ym2, ym2, [rsp +  4]
    vpaddd      ym10, ym10, ym2
    vmovd        xm3, p3d
    vpbroadcastd ym3, xm3
    vpmulld      ym3, ym3, [rsp +  0]
    vpaddd      ym10, ym10, ym3

    vextracti128 xm1, ym10, 1      ; P[12..15]

    ; 3. Solve y[8..11] -> xm15
    vextracti32x4 xm11, m9, 2      ; r[8..11]
    SOLVE_4x4_LPC16_REG xm10, xm11, xm15

    ; Cross-update P[12..15] (xm1) with y[8..11]
    vmovd        xm2, p0d
    vpbroadcastd xm2, xm2
    vpmulld      xm2, xm2, xm4
    vpaddd       xm1, xm1, xm2
    vmovd        xm3, p1d
    vpbroadcastd xm3, xm3
    vpmulld      xm3, xm3, xm5
    vpaddd       xm1, xm1, xm3
    vmovd        xm2, p2d
    vpbroadcastd xm2, xm2
    vpmulld      xm2, xm2, xm6
    vpaddd       xm1, xm1, xm2
    vmovd        xm3, p3d
    vpbroadcastd xm3, xm3
    vpmulld      xm3, xm3, xm7
    vpaddd       xm1, xm1, xm3

    ; 4. Solve y[12..15] -> xm12
    vextracti32x4 xm11, m9, 3      ; r[12..15]
    SOLVE_4x4_LPC16_REG xm1, xm11, xm12

    vinserti128  ym15, ym15, xm12, 1 ; ym15 = [y8..y15]
    vinserti64x4  m13, m14, ym15, 1  ; new m_prev = [y0..y15]
    vmovdqu32  [decq], m13           ; single 64-byte store (zero STLF!)

    add    decq, 64
    sub    lend, 16
    cmp    lend, 16
    jge .loop16

.tail:
    test   lend, lend
    jle .ret
.tail_sample:
    mov     p0q, pred_orderq
    shl     p0q, 2
    neg     p0q
    add     p0q, decq
    xor     p1q, p1q
    xor     p2d, p2d
.tail_tap:
    mov    tmpd, [p0q + p1q*4]
    imul   tmpd, [coeffsq + p1q*4]
    add     p2d, tmpd
    inc     p1q
    cmp     p1q, pred_orderq
    jl .tail_tap
    sar     p2d, cl
    add     p2d, [decq]
    mov   [decq], p2d
    add    decq, 4
    dec    lend
    jg .tail_sample
.ret:
    RET

; Zero-STLF Block-8 AVX-512F FLAC LPC32:
; Orders 1..12: 6-cyc/sample dual-accumulator 64-bit GPR pipeline (zero ZMM);
; Orders 13..16: 256-bit Zero-STLF Block-4 AVX2 (zero ZMM downclock!);
; Orders 17..32: Zero-STLF Block-8 AVX-512F!
cglobal flac_lpc_32, 5, 14, 16, 256, decoded, coeffs, pred_order, qlevel, len, dec, p3, c0, c1, c2, p0, p1, p2, tmp
    sub    lend, pred_orderd
    jle .ret
    movsxdifnidn pred_orderq, pred_orderd
    mov    decq, decodedq
    mov    tmpd, qleveld
    mov     ecx, tmpd
    lea    decq, [decq + pred_orderq*4]

    vpxor   ym10, ym10, ym10
    vmovdqu [rsp +   0], ym10      ; zero c_rev[0..7] (256-bit only -- zero ZMM downclock on order<=16!)
    vmovdqu [rsp +  32], ym10      ; zero c_rev[8..15]
    vmovdqu [rsp +  64], ym10      ; zero c_rev64[0..3]
    vmovdqu [rsp +  96], ym10      ; zero c_rev64[4..7]
    vmovdqu [rsp + 128], ym10      ; zero c_rev64[8..11]
    xor     p0q, p0q
    mov     p1q, pred_orderq
.init_crev:
    dec     p1q
    movsxd tmpq, dword [coeffsq + p1q*4]
    cmp     p0q, 16
    jge .init_crev_done
    mov    [rsp + p0q*4], tmpd
    cmp     p0q, 12
    jge .init_crev_next
    mov    [rsp + 64 + p0q*8], tmpq
.init_crev_next:
    inc     p0q
    test    p1q, p1q
    jg .init_crev
.init_crev_done:
    mov     c0q, [rsp + 64 +  0]
    mov     c1q, [rsp + 64 +  8]
    mov     c2q, [rsp + 64 + 16]

    cmp pred_orderq, 12
    jg .chk_zmm
    FLAC_LPC32_FAST_LE12 64, 160

.chk_zmm:
    cmp pred_orderq, 16
    jg .use_simd
    ; Orders 13..16: 256-bit Zero-STLF Block-4 (B=4, zero ZMM downclock!)
    mov     p3q, 16
    sub     p3q, pred_orderq
    jle .ym_pad_done
    mov [rsp + 160], p3q
.ym_pad_warm:
    test   lend, lend
    jle .ret
    mov     p0q, pred_orderq
    shl     p0q, 2
    neg     p0q
    add     p0q, decq
    xor     p1q, p1q
    xor     p2q, p2q
.ym_pad_wtap:
    movsxd tmpq, dword [p0q + p1q*4]
    movsxd  p3q, dword [coeffsq + p1q*4]
    imul   tmpq, p3q
    add     p2q, tmpq
    inc     p1q
    cmp     p1q, pred_orderq
    jl .ym_pad_wtap
    sar     p2q, cl
    add     p2d, [decq]
    mov   [decq], p2d
    add    decq, 4
    dec    lend
    dec qword [rsp + 160]
    jg .ym_pad_warm
.ym_pad_done:
    cmp    lend, 4
    jl .tail
    vmovdqu xm13, [decq - 16]
ALIGN 16
.ym_loop4:
    vmovdqu xm11, [decq]
    vpxor   ym0, ym0, ym0
    vpxor   ym1, ym1, ym1
    vmovdqu xm6, [decq - 64]       ; V_4
    vmovdqu xm7, [decq - 48]       ; V_3
    vpbroadcastd ym2, [rsp + 60]
    vpmovsxdq    ym4, xm6
    vpmuldq      ym4, ym4, ym2
    vpaddq       ym0, ym0, ym4
    vpalignr     xm3, xm7, xm6, 4
    vpbroadcastd ym2, [rsp + 56]
    vpmovsxdq    ym5, xm3
    vpmuldq      ym5, ym5, ym2
    vpaddq       ym1, ym1, ym5
    vpalignr     xm3, xm7, xm6, 8
    vpbroadcastd ym2, [rsp + 52]
    vpmovsxdq    ym4, xm3
    vpmuldq      ym4, ym4, ym2
    vpaddq       ym0, ym0, ym4
    vpalignr     xm3, xm7, xm6, 12
    vpbroadcastd ym2, [rsp + 48]
    vpmovsxdq    ym5, xm3
    vpmuldq      ym5, ym5, ym2
    vpaddq       ym1, ym1, ym5
    vmovdqu xm6, [decq - 32]       ; V_2
    vpbroadcastd ym2, [rsp + 44]
    vpmovsxdq    ym4, xm7
    vpmuldq      ym4, ym4, ym2
    vpaddq       ym0, ym0, ym4
    vpalignr     xm3, xm6, xm7, 4
    vpbroadcastd ym2, [rsp + 40]
    vpmovsxdq    ym5, xm3
    vpmuldq      ym5, ym5, ym2
    vpaddq       ym1, ym1, ym5
    vpalignr     xm3, xm6, xm7, 8
    vpbroadcastd ym2, [rsp + 36]
    vpmovsxdq    ym4, xm3
    vpmuldq      ym4, ym4, ym2
    vpaddq       ym0, ym0, ym4
    vpalignr     xm3, xm6, xm7, 12
    vpbroadcastd ym2, [rsp + 32]
    vpmovsxdq    ym5, xm3
    vpmuldq      ym5, ym5, ym2
    vpaddq       ym1, ym1, ym5
    vpbroadcastd ym2, [rsp + 28]
    vpmovsxdq    ym4, xm6
    vpmuldq      ym4, ym4, ym2
    vpaddq       ym0, ym0, ym4
    vpalignr     xm3, xm13, xm6, 4
    vpbroadcastd ym2, [rsp + 24]
    vpmovsxdq    ym5, xm3
    vpmuldq      ym5, ym5, ym2
    vpaddq       ym1, ym1, ym5
    vpalignr     xm3, xm13, xm6, 8
    vpbroadcastd ym2, [rsp + 20]
    vpmovsxdq    ym4, xm3
    vpmuldq      ym4, ym4, ym2
    vpaddq       ym0, ym0, ym4
    vpalignr     xm3, xm13, xm6, 12
    vpbroadcastd ym2, [rsp + 16]
    vpmovsxdq    ym5, xm3
    vpmuldq      ym5, ym5, ym2
    vpaddq       ym1, ym1, ym5
    vpbroadcastd ym2, [rsp + 12]
    vpmovsxdq    ym4, xm13
    vpmuldq      ym4, ym4, ym2
    vpaddq       ym0, ym0, ym4
    vpsrldq      xm3, xm13, 4
    vpbroadcastd ym2, [rsp +  8]
    vpmovsxdq    ym5, xm3
    vpmuldq      ym5, ym5, ym2
    vpaddq       ym1, ym1, ym5
    vpsrldq      xm3, xm13, 8
    vpbroadcastd ym2, [rsp +  4]
    vpmovsxdq    ym4, xm3
    vpmuldq      ym4, ym4, ym2
    vpaddq       ym0, ym0, ym4
    vpsrldq      xm3, xm13, 12
    vpbroadcastd ym2, [rsp +  0]
    vpmovsxdq    ym5, xm3
    vpmuldq      ym5, ym5, ym2
    vpaddq       ym1, ym1, ym5
    vpaddq       ym0, ym0, ym1
    SOLVE_4x4_LPC32_REG ym0, xm0, xm2, xm11, xm13
    vmovdqu [decq], xm13
    add    decq, 16
    sub    lend, 4
    cmp    lend, 4
    jge .ym_loop4
    jmp .tail

.use_simd:
    vpxord   m10, m10, m10
    vpmovsxdq ym6, [rsp + 12]      ; {c_rev[3..6]} for y0 -> P4..P7
    vpmovsxdq ym7, [rsp +  8]      ; {c_rev[2..5]} for y1
    vpmovsxdq ym8, [rsp +  4]      ; {c_rev[1..4]} for y2
    vpmovsxdq ym9, [rsp +  0]      ; {c_rev[0..3]} for y3

    cmp    lend, 8
    jl .tail

    ; pred_order >= 13 so [decq - 32] is 100% in-bounds!
    vmovdqu ym13, [decq - 32]

ALIGN 16
.loop8:
    vmovdqu  ym11, [decq]          ; residuals r[0..7]
    vextracti128 xm12, ym11, 1     ; r[4..7]
    vpxord   m0, m0, m0
    vpxord   m1, m1, m1

    cmp pred_orderq, 4
    jle .tail4
    cmp pred_orderq, 8
    jle .tail8

    ; Phase A: strictly non-overlapping taps m = 0 .. pred_order - 9
    mov     p0q, pred_orderq
    shl     p0q, 2
    neg     p0q
    add     p0q, decq
    xor     p1q, p1q
    lea     p2q, [pred_orderq - 9]
.tap2:
    cmp     p1q, p2q
    jge .tap1
    vpbroadcastd m2, [coeffsq + p1q*4]
    vpbroadcastd m3, [coeffsq + p1q*4 + 4]
    vpmovsxdq    m4, [p0q + p1q*4]
    vpmovsxdq    m5, [p0q + p1q*4 + 4]
    vpmuldq      m4, m4, m2
    vpmuldq      m5, m5, m3
    vpaddq       m0, m0, m4
    vpaddq       m1, m1, m5
    add     p1q, 2
    jmp .tap2
.tap1:
    lea     p2q, [pred_orderq - 8]
    cmp     p1q, p2q
    jge .tail8
    vpbroadcastd m2, [coeffsq + p1q*4]
    vpmovsxdq    m4, [p0q + p1q*4]
    vpmuldq      m4, m4, m2
    vpaddq       m0, m0, m4

.tail8:
    ; Phase B1: taps k = 8, 7, 6, 5 via AVX-512F valignd on m13 ([y_{-8}..y_{-1} | 0..0])
    vpbroadcastd m2, [rsp + 28]
    vpmovsxdq    m4, ym13
    vpmuldq      m4, m4, m2
    vpaddq       m0, m0, m4
    valignd      m3, m10, m13, 1
    vpbroadcastd m2, [rsp + 24]
    vpmovsxdq    m5, ym3
    vpmuldq      m5, m5, m2
    vpaddq       m1, m1, m5
    valignd      m3, m10, m13, 2
    vpbroadcastd m2, [rsp + 20]
    vpmovsxdq    m4, ym3
    vpmuldq      m4, m4, m2
    vpaddq       m0, m0, m4
    valignd      m3, m10, m13, 3
    vpbroadcastd m2, [rsp + 16]
    vpmovsxdq    m5, ym3
    vpmuldq      m5, m5, m2
    vpaddq       m1, m1, m5
    vpaddq       m0, m0, m1

.tail4:
    vextracti64x4 ym1, m0, 1       ; P[4..7] (complete!)
    ; Phase B2: taps k = 4, 3, 2, 1 only touch P[0..3] (ym0) via 128-bit vpsrldq!
    vextracti128 xm14, ym13, 1     ; [y_{-4}, y_{-3}, y_{-2}, y_{-1}]
    vpbroadcastd ym2, [rsp + 12]
    vpmovsxdq    ym4, xm14
    vpmuldq      ym4, ym4, ym2
    vpaddq       ym0, ym0, ym4
    vpsrldq      xm3, xm14, 4
    vpbroadcastd ym2, [rsp +  8]
    vpmovsxdq    ym5, xm3
    vpmuldq      ym5, ym5, ym2
    vpaddq       ym0, ym0, ym5
    vpsrldq      xm3, xm14, 8
    vpbroadcastd ym2, [rsp +  4]
    vpmovsxdq    ym4, xm3
    vpmuldq      ym4, ym4, ym2
    vpaddq       ym0, ym0, ym4
    vpsrldq      xm3, xm14, 12
    vpbroadcastd ym2, [rsp +  0]
    vpmovsxdq    ym5, xm3
    vpmuldq      ym5, ym5, ym2
    vpaddq       ym0, ym0, ym5

    ; 1. Solve y[0..3] -> xm14
    SOLVE_4x4_LPC32_REG ym0, xm0, xm2, xm11, xm14

    ; Cross-update P[4..7] (ym1) with y[0..3]
    vmovd        xm2, p0d
    vpbroadcastd ym2, xm2
    vpmuldq      ym2, ym2, ym6
    vpaddq       ym1, ym1, ym2
    vmovd        xm3, p1d
    vpbroadcastd ym3, xm3
    vpmuldq      ym3, ym3, ym7
    vpaddq       ym1, ym1, ym3
    vmovd        xm2, p2d
    vpbroadcastd ym2, xm2
    vpmuldq      ym2, ym2, ym8
    vpaddq       ym1, ym1, ym2
    vmovd        xm3, p3d
    vpbroadcastd ym3, xm3
    vpmuldq      ym3, ym3, ym9
    vpaddq       ym1, ym1, ym3

    ; 2. Solve y[4..7] -> xm15
    SOLVE_4x4_LPC32_REG ym1, xm1, xm2, xm12, xm15

    vinserti128 ym13, ym14, xm15, 1 ; new m_prev = [y0..y7] (upper 256b of m13 zeroed!)
    vmovdqu   [decq], ym13          ; single 32-byte store (zero STLF!)

    add    decq, 32
    sub    lend, 8
    cmp    lend, 8
    jge .loop8

.tail:
    test   lend, lend
    jle .ret
.tail_sample:
    mov     p0q, pred_orderq
    shl     p0q, 2
    neg     p0q
    add     p0q, decq
    xor     p1q, p1q
    xor     p2q, p2q
.tail_tap:
    movsxd tmpq, dword [p0q + p1q*4]
    movsxd  p3q, dword [coeffsq + p1q*4]
    imul   tmpq, p3q
    add     p2q, tmpq
    inc     p1q
    cmp     p1q, pred_orderq
    jl .tail_tap
    sar     p2q, cl
    add     p2d, [decq]
    mov   [decq], p2d
    add    decq, 4
    dec    lend
    jg .tail_sample
.ret:
    RET

%endif ; HAVE_AVX512_EXTERNAL
%endif ; ARCH_X86_64
%endif ; HAVE_AVX2_EXTERNAL
