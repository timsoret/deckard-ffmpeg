;*****************************************************************************
;* MMX/SSE2/AVX-optimized H.264 deblocking code
;*****************************************************************************
;* Copyright (C) 2005-2011 x264 project
;*
;* Authors: Loren Merritt <lorenm@u.washington.edu>
;*          Fiona Glaser <fiona@x264.com>
;*          Oskar Arvidsson <oskar@irock.se>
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

pb_A1:        times 32 db 0xA1
pb_3_1:       times 16 db 3, 1
pb_tc_shuf:   db 0,0,0,0, 1,1,1,1, 2,2,2,2, 3,3,3,3
pb_tc2_shuf:  db 0,0, 1,1, 2,2, 3,3, 0,0, 1,1, 2,2, 3,3
pb_trans4x4:  db 0,4,8,12, 1,5,9,13, 2,6,10,14, 3,7,11,15
              db 0,4,8,12, 1,5,9,13, 2,6,10,14, 3,7,11,15

SECTION .text

cextern pb_0
cextern pb_1
cextern pb_3

; in: 2 rows of 8 words in %1, %2
; out: 8 rows of 4 bytes in %3..%10
%macro TRANSPOSE8x4B_STORE 10
    punpcklwd   m6, %1, %2
    movd        %3, m6
    pshufd      m7, m6, 00110001b
    punpckhqdq  m6, m6
    movd        %4, m7
    punpckhqdq  m7, m7
    punpckhwd   %1, %2
    movd        %5, m6
    movd        %6, m7
    pshufd      m6, %1, 00110001b
    movd        %7, %1
    punpckhqdq  %1, %1
    movd        %8, m6
    punpckhqdq  m6, m6
    movd        %9, %1
    movd       %10, m6
%endmacro

; Transpose 16 rows of six or eight pixels.
; %1: 6 or 8; for 6 only the middle 6 pels are used
; %2: center of the output buffer
; %3-%7: base, base3, stride, stride3, reg for base+8*stride
; clobbers base3
%macro TRANSPOSE6OR8x16_MEM 7
    movq              m0, [%3]
    movq              m1, [%3+%5]
    movq              m2, [%3+2*%5]
    movq              m3, [%4]
    movq              m4, [%4+%5]
    lea               %7, [%3 +%5*8]
    movq              m5, [%4+2*%5]
    punpcklbw         m0, m1
    movq              m6, [%4+%6]
    punpcklbw         m2, m3
    movq              m7, [%4+4*%5]
    punpcklbw         m4, m5
    lea               %4, [%4+8*%5]
    movq              m1, [%7]
    SBUTTERFLY        wd, 0, 2, 5
    movq              m3, [%7+%5]
    punpcklbw         m6, m7
    movq              m5, [%7+2*%5]
    SBUTTERFLY        wd, 4, 6, 7
    movq              m7, [%4]
    punpcklbw         m1, m3
    SBUTTERFLY        dq, 0, 4, 3
%if ARCH_X86_32 && %1 == 8
    movq         [%2-64], m0
%endif
    movq              m3, [%4+%5]
    punpcklbw         m5, m7
%if ARCH_X86_32
    movhps       [%2-48], m0
%endif
    SBUTTERFLY        dq, 2, 6, 7
    movq              m7, [%4+2*%5]
%if ARCH_X86_64
    SWAP               0, 8
%endif
    SBUTTERFLY        wd, 1, 5, 0
    movq              m0, [%4+%6]
    punpcklbw         m3, m7
    movq              m7, [%4+4*%5]
    punpcklbw         m0, m7
    SBUTTERFLY        wd, 3, 0, 7
    SBUTTERFLY        dq, 1, 3, 7
%if ARCH_X86_32
%if %1 == 8
    movq         [%2-56], m1
%endif
    movhps       [%2-40], m1
%endif
    SBUTTERFLY       qdq, 4, 3, 7
    mova         [%2-32], m4
    mova         [%2-16], m3
    SBUTTERFLY        dq, 5, 0, 7
    SBUTTERFLY       qdq, 2, 5, 7
    mova            [%2], m2
    mova         [%2+16], m5
%if ARCH_X86_64
%if %1 == 8
    SBUTTERFLY       qdq, 8, 1, 7
    mova         [%2-48], m1
    mova         [%2-64], m8
%else
    punpckhqdq        m8, m1
    mova         [%2-48], m8
%endif
%endif
%if %1 == 8
    SBUTTERFLY       qdq, 6, 0, 7
    mova         [%2+32], m6
    mova         [%2+48], m0
%else
    punpcklqdq        m6, m0
    mova         [%2+32], m6
%endif
%endmacro

; out: %4 = |%1-%2|>%3
; clobbers: %5
%macro DIFF_GT 5
%if avx_enabled == 0
    mova    %5, %2
    mova    %4, %1
    psubusb %5, %1
    psubusb %4, %2
%else
    psubusb %5, %2, %1
    psubusb %4, %1, %2
%endif
    por     %4, %5
    psubusb %4, %3
%endmacro

; out: %4 = |%1-%2|>%3
; clobbers: %5
%macro DIFF_GT2 5
%if ARCH_X86_64
    psubusb %5, %2, %1
    psubusb %4, %1, %2
%else
    mova    %5, %2
    mova    %4, %1
    psubusb %5, %1
    psubusb %4, %2
%endif
    psubusb %5, %3
    psubusb %4, %3
    pcmpeqb %4, %5
%endmacro

; in: m0=p1 m1=p0 m2=q0 m3=q1 %1=alpha-1 %2=beta-1, %4=zero reg
; out: m5=beta-1, m7=mask, %3=alpha-1
; clobbers: m4,m6
%macro LOAD_MASK 2-4
    movd     m4, %1
    movd     m5, %2
%if cpuflag(ssse3) && %0 == 4
    pshufb   m4, %4
    pshufb   m5, %4
%elif cpuflag(ssse3)
    pxor     m6, m6
    pshufb   m4, m6
    pshufb   m5, m6
%else
    SPLATW   m4, m4
    SPLATW   m5, m5
    packuswb m4, m4  ; 16x alpha-1
    packuswb m5, m5  ; 16x beta-1
%endif
%if %0>2
    mova     %3, m4
%endif
    DIFF_GT  m1, m2, m4, m7, m6 ; |p0-q0| > alpha-1
    DIFF_GT  m0, m1, m5, m4, m6 ; |p1-p0| > beta-1
    por      m7, m4
    DIFF_GT  m3, m2, m5, m4, m6 ; |q1-q0| > beta-1
    por      m7, m4
%if %0 == 4
    pcmpeqb  m7, %4
%else
    pxor     m6, m6
    pcmpeqb  m7, m6
%endif
%endmacro

; in: m0=p1 m1=p0 m2=q0 m3=q1 m7=(tc&mask)
; out: m1=p0' m2=q0'
; clobbers: m0,3-6
%macro DEBLOCK_P0_Q0 0
    pcmpeqb m4, m4
    pxor    m5, m1, m2   ; p0^q0
    pxor    m3, m4
    pand    m5, [pb_1]   ; (p0^q0)&1
    pavgb   m3, m0       ; (p1 - q1 + 256)>>1
    pxor    m4, m1
    pavgb   m3, [pb_3]   ; (((p1 - q1 + 256)>>1)+4)>>1 = 64+2+(p1-q1)>>2
    pavgb   m4, m2       ; (q0 - p0 + 256)>>1
    pavgb   m3, m5
    mova    m6, [pb_A1]
    paddusb m3, m4       ; d+128+33
    psubusb m4, m6, m3
    psubusb m3, m6
    pminub  m4, m7
    pminub  m3, m7
    psubusb m1, m4
    psubusb m2, m3
    paddusb m1, m3
    paddusb m2, m4
%endmacro

; in: m1=p0 m2=q0
;     %1=p1 %2=q2 %3=[q2] %4=[q1] %5=tc0 %6=tmp
; out: [q1] = clip( (q2+((p0+q0+1)>>1))>>1, q1-tc0, q1+tc0 )
; clobbers: q2, tmp, tc0
%macro LUMA_Q1 6
    pavgb   %6, m1, m2
    pavgb   %2, %6       ; avg(p2,avg(p0,q0))
    pxor    %6, %3
    pand    %6, [pb_1]   ; (p2^avg(p0,q0))&1
    psubusb %2, %6       ; (p2+((p0+q0+1)>>1))>>1
    psubusb %6, %1, %5
    paddusb %5, %1
    pmaxub  %2, %6
    pminub  %2, %5
    mova    %4, %2
%endmacro

;-----------------------------------------------------------------------------
; void ff_deblock_v_luma(uint8_t *pix, ptrdiff_t stride, int alpha, int beta,
;                        int8_t *tc0)
;-----------------------------------------------------------------------------
%macro DEBLOCK_LUMA 0
cglobal deblock_v_luma_8, 5,5,10, 32*ARCH_X86_32, pix_, stride_, alpha_, beta_, base3_
%if ARCH_X86_64
    movd    m8, [r4] ; tc0
%endif
    lea     r4, [stride_q*3]
    dec     alpha_d        ; alpha-1
    neg     r4
    dec     beta_d        ; beta-1
    add     base3_q, pix_q     ; pix-3*stride

    mova    m0, [base3_q + stride_q]   ; p1
    mova    m1, [base3_q + 2*stride_q] ; p0
    mova    m2, [pix_q]      ; q0
    mova    m3, [pix_q + stride_q]   ; q1
    LOAD_MASK r2d, r3d

%if ARCH_X86_64
    punpcklbw m8, m8
    movdqa  m3, [base3_q] ; p2
    punpcklbw m8, m8 ; tc = 4x tc0[3], 4x tc0[2], 4x tc0[1], 4x tc0[0]
    pcmpeqb m9, m9
    pcmpeqb m9, m8
    pandn   m9, m7
    pand    m8, m9
%else
    mov     r3, r4mp
    pcmpeqb m3, m3
    movd    m4, [r3] ; tc0
    punpcklbw m4, m4
    punpcklbw m4, m4 ; tc = 4x tc0[3], 4x tc0[2], 4x tc0[1], 4x tc0[0]
    mova   [esp+16], m4 ; tc
    pcmpgtb m4, m3  ; tc >= 0
    mova    m3, [base3_q] ; p2
    pand    m4, m7  ; tc >= 0 && m7
    mova   [esp], m4 ; mask, i.e. m9
%endif

    DIFF_GT2 m1, m3, m5, m6, m7 ; |p2-p0| > beta-1
%if ARCH_X86_64
    pand    m6, m9
    psubb   m7, m8, m6
    pand    m6, m8
%else
    pand    m6, m4
    pand    m4, [esp+16] ; tc
    psubb   m7, m4, m6
    pand    m6, m4
%endif
    LUMA_Q1 m0, m3, [base3_q], [base3_q + stride_q], m6, m4

    movdqa  m4, [pix_q + 2*stride_q] ; q2
    DIFF_GT2 m2, m4, m5, m6, m3 ; |q2-q0| > beta-1
%if ARCH_X86_64
    pand    m6, m9
    psubb   m7, m6
    pand    m6, m8
%else
    pand    m6, [esp] ; mask
    mova    m5, [esp+16] ; tc
    psubb   m7, m6
    pand    m6, m5
%endif
    mova    m3, [pix_q + stride_q]
    LUMA_Q1 m3, m4, [pix_q + 2*stride_q], [pix_q + stride_q], m6, m5

    DEBLOCK_P0_Q0
    mova    [base3_q + 2*stride_q], m1
    mova    [pix_q], m2
    RET

;-----------------------------------------------------------------------------
; void ff_deblock_h_luma(uint8_t *pix, ptrdiff_t stride, int alpha, int beta,
;                        int8_t *tc0)
;-----------------------------------------------------------------------------
%if ARCH_X86_64
cglobal deblock_h_luma_8, 5,9,9,0x60+16*WIN64, pix0, stride0, alpha, beta, tc0, pix3, pix, stride, stride3
    lea         stride3q,  [stride0q*3]
    lea             pixq,  [pix0q-4]
    mov          strideq,  stride0q
    lea            pix3q,  [pix0q-4+stride3q]
%if WIN64
    %define pix_tmp rsp+0x30 ; shadow space + r4
%else
    %define pix_tmp rsp
%endif
%else
cglobal deblock_h_luma_8, 2,4,8,0x60+12, pix, stride, pix3, stride3
    lea         stride3q, [strideq*3]
    sub             pixq, 4
    lea            pix3q, [pixq+stride3q]
%define pix_tmp esp+12
%define stride0q strideq
%define pix0q pixq
%endif

    TRANSPOSE6OR8x16_MEM 6, pix_tmp+0x30, pixq, pix3q, stride0q, stride3q, pix0q

    ; vertical filter
    lea            pix0q, [pix_tmp+0x30]
%if ARCH_X86_64
    ; alpha, beta, tc0 are still in r2d, r3d, r4
    ; don't backup r6, r5, r7, r8 because deblock_v_luma_sse2 doesn't use them
    mov         stride0d, 0x10
%if WIN64
    mov       [rsp+0x20], tc0q
%endif
%else
    PUSH       dword r4m
    PUSH       dword r3m
    PUSH       dword r2m
    PUSH       dword 16
    PUSH       dword r0
%endif
    call   deblock_v_luma_8

    RESET_MM_PERMUTATION

%if ARCH_X86_64
    add             pixq, 2
%else
    mov             pixq, pixm
    mov          strideq, stridem
    sub             pixq, 2
    ADD              esp, 20
%endif
    lea            pix3q, [pixq+stride3q]

    ; transpose 16x4 (only the middle 4 rows were changed by the filter)
    mova       m0, [pix_tmp+0x10]
    ; the two middle rows are still in the proper registers
    mova       m3, [pix_tmp+0x40]

    punpcklbw         m4, m0, m1
    punpcklbw         m5, m2, m3

    TRANSPOSE8x4B_STORE m4, m5, PASS8ROWS(pixq, pix3q, strideq, stride3q)

    lea             pixq, [pixq+strideq*8]
    punpckhbw         m0, m1
    lea            pix3q, [pix3q+strideq*8]
    punpckhbw         m2, m3

    TRANSPOSE8x4B_STORE m0, m2, PASS8ROWS(pixq, pix3q, strideq, stride3q)
    RET
%endmacro

%macro DEBLOCK_H_LUMA_MBAFF 0
%if ARCH_X86_64
cglobal deblock_h_luma_mbaff_8, 5, 9, 10, 8*16, pix_, stride_, alpha_, beta_, tc0_, base3_, stride3_
    dec    alpha_d
    dec    beta_d
    mov    base3_q,    pix_q
    lea    stride3_q, [3*stride_q]
    add    base3_q,    stride3_q

    movq m0, [pix_q - 4]
    movq m1, [pix_q + stride_q - 4]
    movq m2, [pix_q + 2*stride_q - 4]
    movq m3, [base3_q - 4]
    movq m4, [base3_q + stride_q - 4]
    movq m5, [base3_q + 2*stride_q - 4]
    movq m6, [base3_q + stride3_q - 4]
    movq m7, [base3_q + 4*stride_q - 4]

    TRANSPOSE_8X8B 0,1,2,3,4,5,6,7

    %assign i 0
    %rep 8
        movq [rsp + 16*i], m %+ i
        %assign i i+1
    %endrep

    ; p2 = m1 [rsp + 16]
    ; p1 = m2 [rsp + 32]
    ; p0 = m3 [rsp + 48]
    ; q0 = m4 [rsp + 64]
    ; q1 = m5 [rsp + 80]
    ; q2 = m6 [rsp + 96]

    SWAP 0, 2
    SWAP 1, 3
    SWAP 2, 4
    SWAP 3, 5

    LOAD_MASK alpha_d, beta_d
    movd m8, [tc0_q]
    punpcklbw m8, m8
    pcmpeqb m9, m9
    pcmpeqb m9, m8
    pandn   m9, m7
    pand    m8, m9

    movdqa  m3, [rsp + 16] ; p2
    DIFF_GT2 m1, m3, m5, m6, m7 ; |p2-p0| > beta-1
    pand    m6, m9
    psubb   m7, m8, m6
    pand    m6, m8
    LUMA_Q1 m0, m3, [rsp + 16], [rsp + 32], m6, m4

    movdqa  m4, [rsp + 96] ; q2
    DIFF_GT2 m2, m4, m5, m6, m3 ; |q2-q0| > beta-1
    pand    m6, m9
    pand    m8, m6
    psubb   m7, m6
    mova    m3, [rsp + 80]
    LUMA_Q1 m3, m4, [rsp + 96], [rsp + 80], m8, m6

    DEBLOCK_P0_Q0
    SWAP 1, 3
    SWAP 2, 4
    movq m0, [rsp]
    movq m1, [rsp + 16]
    movq m2, [rsp + 32]
    movq m5, [rsp + 80]
    movq m6, [rsp + 96]
    movq m7, [rsp + 112]

    TRANSPOSE_8X8B 0,1,2,3,4,5,6,7
    movq [pix_q - 4], m0
    movq [pix_q + stride_q - 4], m1
    movq [pix_q + 2*stride_q - 4], m2
    movq [base3_q - 4], m3
    movq [base3_q + stride_q - 4], m4
    movq [base3_q + 2*stride_q - 4], m5
    movq [base3_q + stride3_q - 4], m6
    movq [base3_q + 4*stride_q - 4], m7

RET
%endif ; ARCH_X86_64
%endmacro

INIT_XMM sse2
DEBLOCK_H_LUMA_MBAFF
DEBLOCK_LUMA

%if HAVE_AVX_EXTERNAL
INIT_XMM avx
DEBLOCK_H_LUMA_MBAFF
DEBLOCK_LUMA
%endif

%if ARCH_X86_64 && HAVE_AVX2_EXTERNAL

; YMM [P|Q] inter deblock core (used by both v_luma_8_avx2 and h_luma_8_avx2)
; In:  m0=[p1|q1], m1=[p0|q0], m2=[p2|q2], r2d=alpha-1, r3d=beta-1, xm3=[tc0 raw dword]
; Out: m6=[p1'|q1'], xm1=p0', xm2=q0' (m0=[p1|q1], m2=[p2|q2] preserved if caller needs p2/q2 -> note xm2 clobbered!)
; Clobbers: m0, m1, m3, m4, m5, m6, m7 (ONLY 8 YMM REGS TOTAL!)
%macro DEBLOCK_LUMA_INTER_8_AVX2_CORE 1 ; 1=keep m2(p2|q2) in m8? 0=no
    vmovd          xm6, r2d
    vpbroadcastb   xm6, xm6               ; alpha-1
    vmovd          xm4, r3d
    vpbroadcastb    m4, xm4               ; [beta-1 | beta-1]

    ; |p1-p0| > beta-1 and |q1-q0| > beta-1 simultaneously in YMM!
    psubusb         m7, m1, m0
    psubusb         m5, m0, m1
    por             m5, m7
    psubusb         m5, m4                ; lane0=|p1-p0|-(b-1), lane1=|q1-q0|-(b-1)

    ; |p0-q0| > alpha-1 in XMM
    vextracti128   xm7, m1, 1             ; q0
    vpsubusb       xm4, xm1, xm7
    vpsubusb       xm7, xm7, xm1
    vpor           xm7, xm7, xm4
    vpsubusb       xm7, xm7, xm6          ; |p0-q0|-(a-1)

    vextracti128   xm6, m5, 1             ; |q1-q0|-(b-1)
    vpor           xm5, xm5, xm6
    vpor           xm5, xm5, xm7
    vpxor          xm6, xm6, xm6
    vpcmpeqb       xm5, xm5, xm6          ; xm5 = mask0

    ; tc0 splat & tc >= 0 mask
    vpshufb        xm3, xm3, [pb_tc_shuf] ; 4x tc0[0..3]
    vpcmpeqb       xm6, xm6, xm6
    vpcmpeqb       xm6, xm6, xm3          ; tc == -1
    vpandn         xm5, xm6, xm5          ; xm5 = mask_valid = mask0 & (tc != -1)
    vpand          xm3, xm3, xm5          ; xm3 = tc & mask_valid
    vinserti128     m5, m5, xm5, 1        ; [mask_valid | mask_valid]
    vinserti128     m3, m3, xm3, 1        ; [tc_masked | tc_masked]

    ; Reload [beta-1 | beta-1] into m4 (vmovd + vpbroadcastb is 2 cycles, keeps total regs == 8!)
    vmovd          xm4, r3d
    vpbroadcastb    m4, xm4

    ; DIFF_GT2(p0, p2) & DIFF_GT2(q0, q2) simultaneously in YMM!
    psubusb         m7, m2, m1
    psubusb         m6, m1, m2
    psubusb         m7, m4
    psubusb         m6, m4
    pcmpeqb         m6, m7                ; [mp2 | mq2]
    pand            m6, m5                ; [mp2 & mask_valid | mq2 & mask_valid]
    pand            m4, m6, m3            ; [tc & mp2 | tc & mq2]

    ; tc_eff = tc + mp2 + mq2 (in XMM xm5)
    vextracti128   xm7, m6, 1             ; mq2
    vpsubb         xm5, xm3, xm6          ; tc - (-1) = tc + 1 where mp2
    vpsubb         xm5, xm5, xm7          ; + 1 where mq2 -> xm5 = tc_eff!

    ; LUMA_Q1 for BOTH p1' and q1' simultaneously in YMM!
    vperm2i128      m7, m1, m1, 0x01      ; [q0 | p0]
    pavgb           m7, m1, m7            ; [avg(p0,q0) | avg(p0,q0)]
    pavgb           m6, m2, m7            ; avg(x2, avg(p0,q0))
    pxor            m7, m2                ; x2 ^ avg(p0,q0)
    pand            m7, [pb_1]
    psubusb         m6, m7                ; (x2 + avg(p0,q0)) >> 1
    psubusb         m7, m0, m4            ; x1 - tc
    paddusb         m4, m0, m4            ; x1 + tc
    pmaxub          m6, m7
    pminub          m6, m4                ; m6 = [p1' | q1']!

    ; DEBLOCK_P0_Q0 in XMM: xm0=p1, xm1=p0, xm2=q0, xm3=q1, xm7=tc_eff
%if %1
    vmovdqa         m8, m2                ; preserve [p2 | q2]
%endif
    vextracti128   xm2, m1, 1             ; q0
    vextracti128   xm3, m0, 1             ; q1
    vpcmpeqb       xm4, xm4, xm4
    vpxor          xm7, xm1, xm2          ; p0 ^ q0
    vpxor          xm3, xm3, xm4          ; ~q1
    vpand          xm7, xm7, [pb_1]       ; (p0 ^ q0) & 1
    vpavgb         xm3, xm3, xm0          ; (p1 - q1 + 256) >> 1
    vpxor          xm4, xm4, xm1          ; ~p0
    vpavgb         xm3, xm3, [pb_3]
    vpavgb         xm4, xm4, xm2          ; (q0 - p0 + 256) >> 1
    vpavgb         xm3, xm3, xm7
    vmovdqa        xm0, [pb_A1]
    vpaddusb       xm3, xm3, xm4          ; d + 128 + 33
    vpsubusb       xm4, xm0, xm3
    vpsubusb       xm3, xm3, xm0
    vpminub        xm4, xm4, xm5          ; clip to tc_eff
    vpminub        xm3, xm3, xm5
    vpsubusb       xm1, xm1, xm4
    vpsubusb       xm2, xm2, xm3
    vpaddusb       xm1, xm1, xm3          ; xm1 = p0'
    vpaddusb       xm2, xm2, xm4          ; xm2 = q0'
%endmacro

INIT_YMM avx2
cglobal deblock_v_luma_8, 5,5,8, pix_, stride_, alpha_, beta_, base3_
    vmovd          xm3, [r4]              ; load tc0 before overwriting r4
    lea             r4, [stride_q*3]
    dec        alpha_d
    neg             r4
    dec         beta_d
    add        base3_q, pix_q             ; pix - 3*stride

    movu           xm0, [base3_q + stride_q]
    vinserti128     m0, m0, [pix_q + stride_q], 1      ; [p1 | q1]
    movu           xm1, [base3_q + 2*stride_q]
    vinserti128     m1, m1, [pix_q], 1                 ; [p0 | q0]
    movu           xm2, [base3_q]
    vinserti128     m2, m2, [pix_q + 2*stride_q], 1    ; [p2 | q2]

    DEBLOCK_LUMA_INTER_8_AVX2_CORE 0

    movu  [base3_q + stride_q], xm6       ; p1'
    vextracti128 [pix_q + stride_q], m6, 1 ; q1'
    movu  [base3_q + 2*stride_q], xm1     ; p0'
    movu  [pix_q], xm2                    ; q0'
    RET

; In-register 16x8B YMM transpose (0 stack, 0 STLF)
; In:  %1=pix0-4, %2=pix3-4, %3=pix8-4, %4=pix11-4, stride=r1, stride3=r5
; Out: m0=[p1|q1], m1=[p0|q0], m2=[p2|q2], m9=[p3|q3] (if %5 == 1)
%macro TRANSPOSE_16x8B_LOAD_YMM 5
    movq           xm0, [%1]
    movhps         xm0, [%2+r1]
    movq           xm4, [%3]
    movhps         xm4, [%4+r1]
    vinserti128     m0, m0, xm4, 1

    movq           xm1, [%1+r1]
    movhps         xm1, [%2+2*r1]
    movq           xm5, [%3+r1]
    movhps         xm5, [%4+2*r1]
    vinserti128     m1, m1, xm5, 1

    movq           xm2, [%1+2*r1]
    movhps         xm2, [%2+r5]
    movq           xm6, [%3+2*r1]
    movhps         xm6, [%4+r5]
    vinserti128     m2, m2, xm6, 1

    movq           xm3, [%2]
    movhps         xm3, [%2+4*r1]
    movq           xm7, [%4]
    movhps         xm7, [%4+4*r1]
    vinserti128     m3, m3, xm7, 1

    SBUTTERFLY      bw, 0, 1, 4
    SBUTTERFLY      bw, 2, 3, 4
    SBUTTERFLY      wd, 0, 2, 4
    SBUTTERFLY      wd, 1, 3, 4
    SBUTTERFLY      dq, 0, 1, 4
    SBUTTERFLY      dq, 2, 3, 4

    vpermq          m0, m0, 0xD8          ; [p3 | p2]
    vpermq          m1, m1, 0xD8          ; [p1 | p0]
    vpermq          m2, m2, 0x8D          ; [q1 | q0]
    vpermq          m3, m3, 0x8D          ; [q3 | q2]
    vperm2i128      m4, m1, m2, 0x20      ; [p1 | q1]
    vperm2i128      m5, m1, m2, 0x31      ; [p0 | q0]
    vperm2i128      m6, m0, m3, 0x31      ; [p2 | q2]
%if %5
    vperm2i128      m9, m0, m3, 0x20      ; [p3 | q3]
%endif
    mova            m0, m4
    mova            m1, m5
    mova            m2, m6
%endmacro

; Store 4 rows x 8B from YMM %1 ([p3,p2,p1,p0 x4 | q0,q1,q2,q3 x4]) to [%2], [%2+r1], [%2+2*r1], [%3]
%macro STORE_4x8B_FROM_YMM 5 ; ym_in, row0_ptr, row3_ptr, tmp_xm1, tmp_xm2
    vextracti128    %4, %1, 1
    vpunpckldq      %5, x %+ %1, %4
    vpunpckhdq      %4, x %+ %1, %4
    movq          [%2], %5
    movhps     [%2+r1], %5
    movq     [%2+2*r1], %4
    movhps        [%3], %4
%endmacro

; In-register 16x8B inverse transpose + store at [row-4] (matching 8B loads -> zero STLF!)
; In:  %1=[p3|q3], %2=[p2|q2], %3=[p1'|q1'], %4=[p0'|q0'] (all YMM)
;      %5=pix0-4, %6=pix3-4, %7=pix8-4, %8=pix11-4, r1=stride, r5=3*stride
; Clobbers: m0..m7
%macro TRANSPOSE_16x8B_STORE_YMM 8
    vperm2i128      m0, %1, %4, 0x30      ; [p3 | q0']
    vperm2i128      m1, %2, %3, 0x30      ; [p2 | q1']
    vperm2i128      m2, %3, %2, 0x30      ; [p1'| q2 ]
    vperm2i128      m3, %4, %1, 0x30      ; [p0'| q3 ]
    SBUTTERFLY      bw, 0, 1, 4
    SBUTTERFLY      bw, 2, 3, 4
    SBUTTERFLY      wd, 0, 2, 4
    SBUTTERFLY      wd, 1, 3, 4
    ; m0=rows 0..3, m2=rows 4..7, m1=rows 8..11, m3=rows 12..15
    vextracti128   xm4, m0, 1
    vpunpckldq     xm5, xm0, xm4
    vpunpckhdq     xm4, xm0, xm4
    movq          [%5], xm5
    movhps     [%5+r1], xm5
    movq     [%5+2*r1], xm4
    movhps        [%6], xm4

    vextracti128   xm4, m2, 1
    vpunpckldq     xm5, xm2, xm4
    vpunpckhdq     xm4, xm2, xm4
    movq       [%6+r1], xm5
    movhps   [%6+2*r1], xm5
    movq       [%6+r5], xm4
    movhps   [%6+4*r1], xm4

    vextracti128   xm4, m1, 1
    vpunpckldq     xm5, xm1, xm4
    vpunpckhdq     xm4, xm1, xm4
    movq          [%7], xm5
    movhps     [%7+r1], xm5
    movq     [%7+2*r1], xm4
    movhps        [%8], xm4

    vextracti128   xm4, m3, 1
    vpunpckldq     xm5, xm3, xm4
    vpunpckhdq     xm4, xm3, xm4
    movq       [%8+r1], xm5
    movhps   [%8+2*r1], xm5
    movq       [%8+r5], xm4
    movhps   [%8+4*r1], xm4
%endmacro

; Pack 8 bytes (one per row) from 8 addresses into 64-bit GPR %1q (zero Port-5 uops!)
%macro PACK8B_GPR 10 ; dst_base, tmp_base, a0..a7
    movzx        %1d, byte [%10]
    movzx        %2d, byte [%9]
    shl          %1q, 8
    or           %1q, %2q
    movzx        %2d, byte [%8]
    shl          %1q, 8
    or           %1q, %2q
    movzx        %2d, byte [%7]
    shl          %1q, 8
    or           %1q, %2q
    movzx        %2d, byte [%6]
    shl          %1q, 8
    or           %1q, %2q
    movzx        %2d, byte [%5]
    shl          %1q, 8
    or           %1q, %2q
    movzx        %2d, byte [%4]
    shl          %1q, 8
    or           %1q, %2q
    movzx        %2d, byte [%3]
    shl          %1q, 8
    or           %1q, %2q
%endmacro

; Unpack 64-bit GPR %1q into 2 32-bit stores [%2], [%3] (zero Port-5 uops!)
%macro STORE2D_GPR 3 ; src_base, addr0, addr1
    mov         [%2], %1d
    shr          %1q, 32
    mov         [%3], %1d
%endmacro

cglobal deblock_h_luma_8, 5,11,8, pix_, stride_, alpha_, beta_, tc0_, stride3_, pix3_, pix8_, pix11_, t0_, t1_
    lea       stride3_q, [stride_q*3]
    sub           pix_q, 2
    lea          pix3_q, [pix_q + stride3_q]
    lea          pix8_q, [pix_q + 8*stride_q]
    lea         pix11_q, [pix8_q + stride3_q]
    dec         alpha_d
    dec          beta_d

    ; Load 16 rows x 4B ([row-2]: p1,p0,q0,q1) via integer GPRs -> ZERO STLF with 4B stores & minimal Port-5!
    mov          t0_d, [pix_q + stride_q]
    mov          t1_d, [pix_q]
    shl          t0_q, 32
    or           t0_q, t1_q
    vmovq         xm0, t0_q
    mov          t0_d, [pix3_q]
    mov          t1_d, [pix_q + 2*stride_q]
    shl          t0_q, 32
    or           t0_q, t1_q
    vpinsrq       xm0, xm0, t0_q, 1

    mov          t0_d, [pix8_q + stride_q]
    mov          t1_d, [pix8_q]
    shl          t0_q, 32
    or           t0_q, t1_q
    vmovq         xm4, t0_q
    mov          t0_d, [pix11_q]
    mov          t1_d, [pix8_q + 2*stride_q]
    shl          t0_q, 32
    or           t0_q, t1_q
    vpinsrq       xm4, xm4, t0_q, 1
    vinserti128    m0, m0, xm4, 1

    mov          t0_d, [pix3_q + 2*stride_q]
    mov          t1_d, [pix3_q + stride_q]
    shl          t0_q, 32
    or           t0_q, t1_q
    vmovq         xm1, t0_q
    mov          t0_d, [pix3_q + 4*stride_q]
    mov          t1_d, [pix3_q + stride3_q]
    shl          t0_q, 32
    or           t0_q, t1_q
    vpinsrq       xm1, xm1, t0_q, 1

    mov          t0_d, [pix11_q + 2*stride_q]
    mov          t1_d, [pix11_q + stride_q]
    shl          t0_q, 32
    or           t0_q, t1_q
    vmovq         xm5, t0_q
    mov          t0_d, [pix11_q + 4*stride_q]
    mov          t1_d, [pix11_q + stride3_q]
    shl          t0_q, 32
    or           t0_q, t1_q
    vpinsrq       xm5, xm5, t0_q, 1
    vinserti128    m1, m1, xm5, 1

    ; Transpose 16x4B in YMM straight into m0=[p1|q1], m1=[p0|q0]
    vpshufb        m0, m0, [pb_trans4x4]
    vpshufb        m1, m1, [pb_trans4x4]
    vpunpckhdq     m2, m0, m1             ; [q0(0..7),q1(0..7) | q0(8..15),q1(8..15)]
    vpunpckldq     m0, m0, m1             ; [p1(0..7),p0(0..7) | p1(8..15),p0(8..15)]
    vpermq         m0, m0, 0xD8           ; [p1(0..15) | p0(0..15)]
    vpermq         m2, m2, 0x8D           ; [q1(0..15) | q0(0..15)]
    vperm2i128     m1, m0, m2, 0x31       ; m1 = [p0 | q0]
    vperm2i128     m0, m0, m2, 0x20       ; m0 = [p1 | q1]

    ; Load p2 ([row-3] = [pix-1]) and q2 ([row+2] = [pix+4]) via integer GPRs (completely disjoint from [row-2..row+1]!)
    PACK8B_GPR t0_, t1_, pix_q-1, pix_q+stride_q-1, pix_q+2*stride_q-1, pix3_q-1, pix3_q+stride_q-1, pix3_q+2*stride_q-1, pix3_q+stride3_q-1, pix3_q+4*stride_q-1
    vmovq         xm2, t0_q
    PACK8B_GPR t0_, t1_, pix8_q-1, pix8_q+stride_q-1, pix8_q+2*stride_q-1, pix11_q-1, pix11_q+stride_q-1, pix11_q+2*stride_q-1, pix11_q+stride3_q-1, pix11_q+4*stride_q-1
    vpinsrq       xm2, xm2, t0_q, 1
    PACK8B_GPR t0_, t1_, pix_q+4, pix_q+stride_q+4, pix_q+2*stride_q+4, pix3_q+4, pix3_q+stride_q+4, pix3_q+2*stride_q+4, pix3_q+stride3_q+4, pix3_q+4*stride_q+4
    vmovq         xm4, t0_q
    PACK8B_GPR t0_, t1_, pix8_q+4, pix8_q+stride_q+4, pix8_q+2*stride_q+4, pix11_q+4, pix11_q+stride_q+4, pix11_q+2*stride_q+4, pix11_q+stride3_q+4, pix11_q+4*stride_q+4
    vpinsrq       xm4, xm4, t0_q, 1
    vinserti128    m2, m2, xm4, 1         ; m2 = [p2 | q2]

    vmovd         xm3, [tc0_q]
    DEBLOCK_LUMA_INTER_8_AVX2_CORE 0
    ; Output: m6=[p1'|q1'], xm1=p0', xm2=q0' -> transpose 16x4B and store at [row-2] via GPRs!
    vextracti128  xm3, m6, 1              ; q1'
    vpunpcklbw    xm0, xm6, xm1           ; (p1',p0')[0..7]
    vpunpcklbw    xm4, xm2, xm3           ; (q0',q1')[0..7]
    vpunpckhbw    xm6, xm6, xm1           ; (p1',p0')[8..15]
    vpunpckhbw    xm2, xm2, xm3           ; (q0',q1')[8..15]
    vpunpcklwd    xm1, xm0, xm4           ; rows 0..3
    vpunpckhwd    xm0, xm0, xm4           ; rows 4..7
    vpunpcklwd    xm3, xm6, xm2           ; rows 8..11
    vpunpckhwd    xm6, xm6, xm2           ; rows 12..15

    vmovq        t0_q, xm1
    STORE2D_GPR  t0_, pix_q, pix_q+stride_q
    vpextrq      t0_q, xm1, 1
    STORE2D_GPR  t0_, pix_q+2*stride_q, pix3_q
    vmovq        t0_q, xm0
    STORE2D_GPR  t0_, pix3_q+stride_q, pix3_q+2*stride_q
    vpextrq      t0_q, xm0, 1
    STORE2D_GPR  t0_, pix3_q+stride3_q, pix3_q+4*stride_q

    vmovq        t0_q, xm3
    STORE2D_GPR  t0_, pix8_q, pix8_q+stride_q
    vpextrq      t0_q, xm3, 1
    STORE2D_GPR  t0_, pix8_q+2*stride_q, pix11_q
    vmovq        t0_q, xm6
    STORE2D_GPR  t0_, pix11_q+stride_q, pix11_q+2*stride_q
    vpextrq      t0_q, xm6, 1
    STORE2D_GPR  t0_, pix11_q+stride3_q, pix11_q+4*stride_q
    RET

INIT_XMM avx2
cglobal deblock_h_luma_mbaff_8, 5,9,8, pix_, stride_, alpha_, beta_, tc0_, base3_, stride3_, t0_, t1_
    dec         alpha_d
    dec          beta_d
    lea       stride3_q, [3*stride_q]
    sub           pix_q, 2
    lea         base3_q, [pix_q + stride3_q]

    ; Load 8 rows x 4B ([row-2]: p1,p0,q0,q1) via GPRs -> ZERO STLF!
    mov          t0_d, [pix_q + stride_q]
    mov          t1_d, [pix_q]
    shl          t0_q, 32
    or           t0_q, t1_q
    vmovq          m0, t0_q
    mov          t0_d, [base3_q]
    mov          t1_d, [pix_q + 2*stride_q]
    shl          t0_q, 32
    or           t0_q, t1_q
    vpinsrq        m0, m0, t0_q, 1

    mov          t0_d, [base3_q + 2*stride_q]
    mov          t1_d, [base3_q + stride_q]
    shl          t0_q, 32
    or           t0_q, t1_q
    vmovq          m1, t0_q
    mov          t0_d, [base3_q + 4*stride_q]
    mov          t1_d, [base3_q + stride3_q]
    shl          t0_q, 32
    or           t0_q, t1_q
    vpinsrq        m1, m1, t0_q, 1

    vpshufb        m0, m0, [pb_trans4x4]
    vpshufb        m1, m1, [pb_trans4x4]
    vpunpckhdq     m2, m0, m1             ; [q0(8B) | q1(8B)]
    vpunpckldq     m0, m0, m1             ; [p1(8B) | p0(8B)]
    vshufpd        m1, m0, m2, 0x1        ; [p0 | q0]
    vshufpd        m0, m0, m2, 0x2        ; [p1 | q1]

    ; Load p2 ([row-3]) & q2 ([row+2]) via GPRs -> m2=[p2(8B) | q2(8B)]
    PACK8B_GPR t0_, t1_, pix_q-1, pix_q+stride_q-1, pix_q+2*stride_q-1, base3_q-1, base3_q+stride_q-1, base3_q+2*stride_q-1, base3_q+stride3_q-1, base3_q+4*stride_q-1
    vmovq          m2, t0_q
    PACK8B_GPR t0_, t1_, pix_q+4, pix_q+stride_q+4, pix_q+2*stride_q+4, base3_q+4, base3_q+stride_q+4, base3_q+2*stride_q+4, base3_q+stride3_q+4, base3_q+4*stride_q+4
    vpinsrq        m2, m2, t0_q, 1

    ; Parallel [P|Q] mask + DIFF_GT2 + LUMA_Q1 in ONE XMM (ONLY 8 XMM REGS -> saves 2 Win64 saves!)
    vpxor          m7, m7, m7
    vmovd          m6, alpha_d
    vmovd          m4, beta_d
    vpshufb        m6, m6, m7
    vpshufb        m4, m4, m7

    vpsubusb       m3, m1, m0
    vpsubusb       m5, m0, m1
    vpor           m5, m5, m3
    vpsubusb       m5, m5, m4             ; [|p1-p0|-(b-1) | |q1-q0|-(b-1)]

    vpshufd        m3, m1, 0x4E           ; [q0 | p0]
    vpsubusb       m7, m1, m3
    vpsubusb       m3, m3, m1
    vpor           m7, m7, m3
    vpsubusb       m7, m7, m6             ; |p0-q0|-(a-1)

    vpshufd        m6, m5, 0x4E
    vpor           m5, m5, m6
    vpor           m5, m5, m7
    vpxor          m6, m6, m6
    vpcmpeqb       m5, m5, m6             ; [mask0 | mask0]

    vmovd          m3, [tc0_q]
    vpunpcklbw     m3, m3, m3
    vpunpcklqdq    m3, m3, m3             ; [2x tc0[0..3] | 2x tc0[0..3]]
    vpcmpeqb       m6, m6, m6
    vpcmpeqb       m6, m6, m3
    vpandn         m5, m6, m5             ; [mask_valid | mask_valid]
    vpand          m3, m3, m5             ; [tc_masked | tc_masked]

    vpsubusb       m7, m2, m1
    vpsubusb       m6, m1, m2
    vpsubusb       m7, m7, m4
    vpsubusb       m6, m6, m4
    vpcmpeqb       m6, m6, m7             ; [mp2 | mq2]
    vpand          m6, m6, m5
    vpand          m4, m6, m3             ; [tc & mp2 | tc & mq2]

    vpshufd        m7, m6, 0x4E
    vpsubb         m5, m3, m6
    vpsubb         m5, m5, m7             ; m5 = tc_eff

    vpshufd        m7, m1, 0x4E
    vpavgb         m7, m1, m7
    vpavgb         m6, m2, m7
    vpxor          m7, m7, m2
    vpand          m7, m7, [pb_1]
    vpsubusb       m6, m6, m7
    vpsubusb       m7, m0, m4
    vpaddusb       m4, m0, m4
    vpmaxub        m6, m6, m7
    vpminub        m6, m6, m4             ; m6 = [p1' | q1']

    ; DEBLOCK_P0_Q0 on low 8B
    vpsrldq        m2, m1, 8              ; q0
    vpsrldq        m3, m0, 8              ; q1
    vpcmpeqb       m4, m4, m4
    vpxor          m7, m1, m2
    vpxor          m3, m3, m4
    vpand          m7, m7, [pb_1]
    vpavgb         m3, m3, m0
    vpxor          m4, m4, m1
    vpavgb         m3, m3, [pb_3]
    vpavgb         m4, m4, m2
    vpavgb         m3, m3, m7
    vmovdqa        m0, [pb_A1]
    vpaddusb       m3, m3, m4
    vpsubusb       m4, m0, m3
    vpsubusb       m3, m3, m0
    vpminub        m4, m4, m5
    vpminub        m3, m3, m5
    vpsubusb       m1, m1, m4
    vpsubusb       m2, m2, m3
    vpaddusb       m1, m1, m3             ; p0'
    vpaddusb       m2, m2, m4             ; q0'

    ; Transpose 8x4B (p1', p0', q0', q1') and store at [row-2] via GPRs!
    vpsrldq        m3, m6, 8              ; q1'
    vpunpcklbw     m0, m6, m1             ; (p1', p0')[0..7]
    vpunpcklbw     m2, m2, m3             ; (q0', q1')[0..7]
    vpunpckhwd     m4, m0, m2             ; rows 4..7
    vpunpcklwd     m0, m0, m2             ; rows 0..3

    vmovq        t0_q, m0
    STORE2D_GPR  t0_, pix_q, pix_q+stride_q
    vpextrq      t0_q, m0, 1
    STORE2D_GPR  t0_, pix_q+2*stride_q, base3_q
    vmovq        t0_q, m4
    STORE2D_GPR  t0_, base3_q+stride_q, base3_q+2*stride_q
    vpextrq      t0_q, m4, 1
    STORE2D_GPR  t0_, base3_q+stride3_q, base3_q+4*stride_q
    RET
%endif ; ARCH_X86_64 && HAVE_AVX2_EXTERNAL


%macro LUMA_INTRA_P012 4 ; p0..p3 in memory
%if ARCH_X86_64
    pavgb t0, p2, p1
    pavgb t1, p0, q0
%else
    mova  t0, p2
    mova  t1, p0
    pavgb t0, p1
    pavgb t1, q0
%endif
    pavgb t0, t1 ; ((p2+p1+1)/2 + (p0+q0+1)/2 + 1)/2
    mova  t5, t1
%if ARCH_X86_64
    paddb t2, p2, p1
    paddb t3, p0, q0
%else
    mova  t2, p2
    mova  t3, p0
    paddb t2, p1
    paddb t3, q0
%endif
    paddb t2, t3
    mova  t3, t2
    mova  t4, t2
    psrlw t2, 1
    pavgb t2, mpb_0
    pxor  t2, t0
    pand  t2, mpb_1
    psubb t0, t2 ; p1' = (p2+p1+p0+q0+2)/4;

%if ARCH_X86_64
    pavgb t1, p2, q1
    psubb t2, p2, q1
%else
    mova  t1, p2
    mova  t2, p2
    pavgb t1, q1
    psubb t2, q1
%endif
    paddb t3, t3
    psubb t3, t2 ; p2+2*p1+2*p0+2*q0+q1
    pand  t2, mpb_1
    psubb t1, t2
    pavgb t1, p1
    pavgb t1, t5 ; (((p2+q1)/2 + p1+1)/2 + (p0+q0+1)/2 + 1)/2
    psrlw t3, 2
    pavgb t3, mpb_0
    pxor  t3, t1
    pand  t3, mpb_1
    psubb t1, t3 ; p0'a = (p2+2*p1+2*p0+2*q0+q1+4)/8

    pxor  t3, p0, q1
    pavgb t2, p0, q1
    pand  t3, mpb_1
    psubb t2, t3
    pavgb t2, p1 ; p0'b = (2*p1+p0+q0+2)/4

    pxor  t1, t2
    pxor  t2, p0
    pand  t1, mask1p
    pand  t2, mask0
    pxor  t1, t2
    pxor  t1, p0
    mova  %1, t1 ; store p0

    mova  t1, %4 ; p3
    paddb t2, t1, p2
    pavgb t1, p2
    pavgb t1, t0 ; (p3+p2+1)/2 + (p2+p1+p0+q0+2)/4
    paddb t2, t2
    paddb t2, t4 ; 2*p3+3*p2+p1+p0+q0
    psrlw t2, 2
    pavgb t2, mpb_0
    pxor  t2, t1
    pand  t2, mpb_1
    psubb t1, t2 ; p2' = (2*p3+3*p2+p1+p0+q0+4)/8

    pxor  t0, p1
    pxor  t1, p2
    pand  t0, mask1p
    pand  t1, mask1p
    pxor  t0, p1
    pxor  t1, p2
    mova  %2, t0 ; store p1
    mova  %3, t1 ; store p2
%endmacro

%macro LUMA_INTRA_SWAP_PQ 0
    %define q1 m0
    %define q0 m1
    %define p0 m2
    %define p1 m3
    %define p2 q2
    %define mask1p mask1q
%endmacro

%macro DEBLOCK_LUMA_INTRA 0
    %define p1 m0
    %define p0 m1
    %define q0 m2
    %define q1 m3
    %define t0 m4
    %define t1 m5
    %define t2 m6
    %define t3 m7
%if ARCH_X86_64
    %define p2 m8
    %define q2 m9
    %define t4 m10
    %define t5 m11
    %define mask0 m12
    %define mask1p m13
%if WIN64
    %define mask1q [rsp]
%else
    %define mask1q [rsp-24]
%endif
    %define mpb_0 m14
    %define mpb_1 m15
%else
    %define spill(x) [esp+16*x]
    %define p2 [r4+r1]
    %define q2 [r0+2*r1]
    %define t4 spill(0)
    %define t5 spill(1)
    %define mask0 spill(2)
    %define mask1p spill(3)
    %define mask1q spill(4)
    %define mpb_0 [pb_0]
    %define mpb_1 [pb_1]
%endif

;-----------------------------------------------------------------------------
; void ff_deblock_v_luma_intra(uint8_t *pix, ptrdiff_t stride, int alpha, int beta)
;-----------------------------------------------------------------------------
%if WIN64
cglobal deblock_v_luma_intra_8, 4,6,16,0x10
%else
cglobal deblock_v_luma_intra_8, 4,6,16,ARCH_X86_64*0x50-0x50
%endif
    lea     r4, [r1*4]
    lea     r5, [r1*3] ; 3*stride
    dec     r2d        ; alpha-1
    neg     r4
    dec     r3d        ; beta-1
    add     r4, r0     ; pix-4*stride
    mova    p1, [r4+2*r1]
    mova    p0, [r4+r5]
    mova    q0, [r0]
    mova    q1, [r0+r1]
%if ARCH_X86_64
    pxor    mpb_0, mpb_0
    mova    mpb_1, [pb_1]
    LOAD_MASK r2d, r3d, t5, mpb_0 ; m5=beta-1, t5=alpha-1, m7=mask0
    SWAP    7, 12 ; m12=mask0
    pavgb   t5, mpb_0
    pavgb   t5, mpb_1 ; alpha/4+1
    movdqa  p2, [r4+r1]
    movdqa  q2, [r0+2*r1]
    DIFF_GT2 p0, q0, t5, t0, t3 ; t0 = |p0-q0| > alpha/4+1
    DIFF_GT2 p0, p2, m5, t2, t5 ; mask1 = |p2-p0| > beta-1
    DIFF_GT2 q0, q2, m5, t4, t5 ; t4 = |q2-q0| > beta-1
    pand    t0, mask0
    pand    t4, t0
    pand    t2, t0
    mova    mask1q, t4
    mova    mask1p, t2
%else
    LOAD_MASK r2d, r3d, t5 ; m5=beta-1, t5=alpha-1, m7=mask0
    mova    m4, t5
    mova    mask0, m7
    pavgb   m4, [pb_0]
    pavgb   m4, [pb_1] ; alpha/4+1
    DIFF_GT2 p0, q0, m4, m6, m7 ; m6 = |p0-q0| > alpha/4+1
    pand    m6, mask0
    DIFF_GT2 p0, p2, m5, m4, m7 ; m4 = |p2-p0| > beta-1
    pand    m4, m6
    mova    mask1p, m4
    DIFF_GT2 q0, q2, m5, m4, m7 ; m4 = |q2-q0| > beta-1
    pand    m4, m6
    mova    mask1q, m4
%endif
    LUMA_INTRA_P012 [r4+r5], [r4+2*r1], [r4+r1], [r4]
    LUMA_INTRA_SWAP_PQ
    LUMA_INTRA_P012 [r0], [r0+r1], [r0+2*r1], [r0+r5]
    RET

;-----------------------------------------------------------------------------
; void ff_deblock_h_luma_intra(uint8_t *pix, ptrdiff_t stride, int alpha, int beta)
;-----------------------------------------------------------------------------
%if ARCH_X86_64
cglobal deblock_h_luma_intra_8, 4,9,9,0x80, pix0, stride0, alpha, beta, unused, pix3, pix, stride, stride3
    lea         stride3q,  [stride0q*3]
    lea             pixq,  [pix0q-4]
    mov          strideq,  stride0q
    lea            pix3q,  [pix0q-4+stride3q]
%else
cglobal deblock_h_luma_intra_8, 2,4,8,0x80, pix, stride, pix3, stride3
%define stride0q strideq
%define pix0q pixq
    lea         stride3q,  [strideq*3]
    sub             pixq,  4
    lea            pix3q,  [pixq+stride3q]
%endif
%if WIN64
    %define pix_tmp rsp+0x20 ; shadow space
%else
    %define pix_tmp rsp
%endif

    TRANSPOSE6OR8x16_MEM 8, pix_tmp+0x40, pixq, pix3q, stride0q, stride3q, pix0q

    lea            pix0q,  [pix_tmp+0x40]
%if ARCH_X86_64
    mov         stride0d,  0x10
%else
    PUSH       dword r3m
    PUSH       dword r2m
    PUSH       dword 16
    PUSH       pixd
%endif
    call   deblock_v_luma_intra_8
%if ARCH_X86_64
    lea            pix3q, [pixq+stride3q]
%else
    mov          strided,  stridem
    mov             pixd,  pixm

    ADD              esp, 16
    sub             pixd,  4
    lea            pix3d,  [pixd+stride3d]
%endif
    RESET_MM_PERMUTATION
    mova              m0, [pix_tmp]
    mova              m1, [pix_tmp+16]
    mova              m2, [pix_tmp+32]
    mova              m3, [pix_tmp+48]
    SBUTTERFLY        bw, 0, 1, 7
    mova              m4, [pix_tmp+64]
    mova              m5, [pix_tmp+80]
    SBUTTERFLY        bw, 2, 3, 7
    mova              m6, [pix_tmp+96]
    SBUTTERFLY        wd, 0, 2, 7
%if ARCH_X86_64
    mova              m8, [pix_tmp+112]
%endif
    SBUTTERFLY        wd, 1, 3, 7
    SBUTTERFLY        bw, 4, 5, 7
%if ARCH_X86_64
    SBUTTERFLY        bw, 6, 8, 7
%else
    punpcklbw         m6, [pix_tmp+112]
%endif
    SBUTTERFLY        wd, 4, 6, 7
    SBUTTERFLY        dq, 0, 4, 7
    movq          [pixq], m0
    movhps [pixq+strideq], m0
%if ARCH_X86_64
    SWAP               0, 8
%else
    mova              m0, [pix_tmp+96]
    punpckhbw         m0, [pix_tmp+112]
%endif
    SBUTTERFLY        dq, 2, 6, 7
    movq [pixq+2*strideq], m4
    movhps       [pix3q], m4
    SBUTTERFLY        wd, 5, 0, 7
    movq [pix3q+strideq], m2
    movhps [pix3q+2*strideq], m2
    lea             pixq, [pixq+8*strideq]
    SBUTTERFLY        dq, 1, 5, 7
    movq [pix3q+stride3q], m6
    movhps [pix3q+4*strideq], m6
    lea            pix3q, [pix3q+8*strideq]
    SBUTTERFLY        dq, 3, 0, 7
    movq          [pixq], m1
    movhps [pixq+strideq], m1
    movq [pixq+2*strideq], m5
    movhps       [pix3q], m5
    movq [pix3q+strideq], m3
    movhps [pix3q+2*strideq], m3
    movq [pix3q+stride3q], m0
    movhps [pix3q+4*strideq], m0
    RET
%endmacro ; DEBLOCK_LUMA_INTRA

INIT_XMM sse2
DEBLOCK_LUMA_INTRA
%if HAVE_AVX_EXTERNAL
INIT_XMM avx
DEBLOCK_LUMA_INTRA
%endif

%if ARCH_X86_64 && HAVE_AVX2_EXTERNAL

; YMM [P|Q] simultaneous intra luma deblock core (runs ONCE instead of TWICE + vpblendvb!)
; In:  m0=[p1|q1], m1=[p0|q0], m2=[p2|q2], m9=[p3|q3], r2d=alpha-1, r3d=beta-1
; Out: m1=[p0'|q0'], m4=[p1'|q1'], m7=[p2'|q2'], m9=[p3|q3] (untouched)
; Clobbers: m0..m8, m10..m13 (14 YMM REGS TOTAL, ZERO STACK SPILLS!)
%macro DEBLOCK_LUMA_INTRA_8_AVX2_CORE 0
    vmovd          xm6, r2d
    vpbroadcastb   xm6, xm6               ; alpha-1 (XMM)
    vmovd          xm5, r3d
    vpbroadcastb    m5, xm5               ; [beta-1 | beta-1] (YMM)
    vpxor          m13, m13, m13          ; zero

    ; |p1-p0| > beta-1 & |q1-q0| > beta-1 in YMM
    psubusb         m7, m1, m0
    psubusb         m4, m0, m1
    por             m4, m7
    psubusb         m4, m5

    ; |p0-q0| > alpha-1 in XMM
    vextracti128   xm7, m1, 1             ; q0
    vpsubusb       xm8, xm1, xm7
    vpsubusb       xm3, xm7, xm1
    vpor           xm3, xm3, xm8
    vpsubusb       xm8, xm3, xm6          ; |p0-q0| - (alpha-1)

    vextracti128   xm10, m4, 1            ; |q1-q0| - (beta-1)
    vpor           xm4, xm4, xm10
    vpor           xm4, xm4, xm8
    vpcmpeqb       xm12, xm4, xm13        ; xm12 = mask0

    ; |p0-q0| <= alpha/4 + 1 (in XMM, reusing |p0-q0| in xm3!)
    vpavgb         xm6, xm6, xm13
    vpavgb         xm6, xm6, [pb_1]       ; alpha/4 + 1
    vpsubusb       xm3, xm3, xm6          ; 0 iff |p0-q0| <= alpha/4 + 1
    vpcmpeqb       xm3, xm3, xm13
    vpand          xm3, xm3, xm12         ; xm3 = mask0 & (|p0-q0| < alpha/4 + 2)
    vinserti128    m12, m12, xm12, 1      ; m12 = [mask0 | mask0]
    vinserti128     m3, m3, xm3, 1        ; m3  = [mask_strong | mask_strong]

    ; DIFF_GT2([p0|q0], [p2|q2], beta-1) simultaneously in YMM!
    psubusb         m7, m2, m1
    psubusb         m6, m1, m2
    psubusb         m7, m5
    psubusb         m6, m5
    pcmpeqb         m6, m7                ; [|p2-p0|<b | |q2-q0|<b]
    pand           m11, m6, m3            ; m11 = [mask1p | mask1q]

    ; Setup swapped views: m3=[q0|p0], m8=[q1|p1]
    vperm2i128      m3, m1, m1, 0x01      ; Y_q0 = [q0 | p0]
    vperm2i128      m8, m0, m0, 0x01      ; Y_q1 = [q1 | p1]
    ; Now: m0=Y_p1, m1=Y_p0, m2=Y_p2, m9=Y_p3, m3=Y_q0, m8=Y_q1, m11=Y_mask1, m12=Y_mask0, m13=0
    ; Scratch: m4, m5, m6, m7, m10

    pavgb           m4, m2, m0            ; t0 = avg(p2, p1)
    pavgb           m5, m1, m3            ; t1 = avg(p0, q0)
    pavgb           m4, m5
    paddb           m6, m2, m0            ; p2 + p1
    paddb           m7, m1, m3            ; p0 + q0
    paddb           m6, m7                ; s = p2 + p1 + p0 + q0
    mova            m7, m6                ; copy s for p0'a
    mova           m10, m6                ; copy s for p2'
    psrlw           m6, 1
    pavgb           m6, m13
    pxor            m6, m4
    pand            m6, [pb_1]
    psubb           m4, m6                ; m4 = p1'_raw = (p2+p1+p0+q0+2)/4

    ; p0'a (uses m5=avg(p0,q0), m7=s, m8=Y_q1 -> free m3!)
    pavgb           m3, m2, m8            ; avg(p2, q1)
    psubb           m6, m2, m8            ; p2 - q1
    paddb           m7, m7                ; 2*(p2+p1+p0+q0)
    psubb           m7, m6                ; p2+2*p1+2*p0+2*q0+q1
    pand            m6, [pb_1]
    psubb           m3, m6
    pavgb           m3, m0                ; avg(floor((p2+q1)/2), p1)
    pavgb           m3, m5                ; avg(..., avg(p0,q0))
    psrlw           m7, 2
    pavgb           m7, m13
    pxor            m7, m3
    pand            m7, [pb_1]
    psubb           m3, m7                ; m3 = p0'a

    ; p0'b = (2*p1 + p0 + q1 + 2)/4
    pxor            m7, m1, m8
    pavgb           m6, m1, m8
    pand            m7, [pb_1]
    psubb           m6, m7
    pavgb           m6, m0                ; m6 = p0'b

    vpblendvb       m3, m6, m3, m11       ; mask1 ? p0'a : p0'b
    vpblendvb       m1, m1, m3, m12       ; m1 = final [p0' | q0']!

    ; p2' = (2*p3 + 3*p2 + p1 + p0 + q0 + 4)/8
    paddb           m6, m9, m2            ; p3 + p2
    pavgb           m7, m9, m2
    pavgb           m7, m4                ; avg(avg(p3,p2), p1'_raw)
    paddb           m6, m6
    paddb           m6, m10               ; 2*p3+3*p2+p1+p0+q0
    psrlw           m6, 2
    pavgb           m6, m13
    pxor            m6, m7
    pand            m6, [pb_1]
    psubb           m7, m6                ; m7 = p2'_raw

    vpblendvb       m4, m0, m4, m11       ; m4 = final [p1' | q1']!
    vpblendvb       m7, m2, m7, m11       ; m7 = final [p2' | q2']!
%endmacro

INIT_YMM avx2
cglobal deblock_v_luma_intra_8, 4,6,14
    lea             r4, [r1*4]
    lea             r5, [r1*3]
    dec            r2d
    neg             r4
    dec            r3d
    add             r4, r0                ; pix - 4*stride

    movu           xm0, [r4+2*r1]
    vinserti128     m0, m0, [r0+r1], 1    ; [p1 | q1]
    movu           xm1, [r4+r5]
    vinserti128     m1, m1, [r0], 1       ; [p0 | q0]
    movu           xm2, [r4+r1]
    vinserti128     m2, m2, [r0+2*r1], 1  ; [p2 | q2]
    movu           xm9, [r4]
    vinserti128     m9, m9, [r0+r5], 1    ; [p3 | q3]

    DEBLOCK_LUMA_INTRA_8_AVX2_CORE

    movu       [r4+r5], xm1               ; p0'
    vextracti128  [r0], m1, 1             ; q0'
    movu     [r4+2*r1], xm4               ; p1'
    vextracti128 [r0+r1], m4, 1           ; q1'
    movu       [r4+r1], xm7               ; p2'
    vextracti128 [r0+2*r1], m7, 1         ; q2'
    RET

cglobal deblock_h_luma_intra_8, 4,9,14, pix_, stride_, alpha_, beta_, unused_, stride3_, pix3_, pix8_, pix11_
    lea       stride3_q, [stride_q*3]
    sub           pix_q, 4
    lea          pix3_q, [pix_q + stride3_q]
    lea          pix8_q, [pix_q + 8*stride_q]
    lea         pix11_q, [pix8_q + stride3_q]
    dec         alpha_d
    dec          beta_d

    TRANSPOSE_16x8B_LOAD_YMM pix_q, pix3_q, pix8_q, pix11_q, 1
    DEBLOCK_LUMA_INTRA_8_AVX2_CORE
    ; m9=[p3|q3], m7=[p2'|q2'], m4=[p1'|q1'], m1=[p0'|q0']
    mova             m8, m7
    mova             m6, m4
    mova             m7, m1
    TRANSPOSE_16x8B_STORE_YMM m9, m8, m6, m7, pix_q, pix3_q, pix8_q, pix11_q
    RET
%endif ; ARCH_X86_64 && HAVE_AVX2_EXTERNAL

%macro LOAD_8_ROWS 8
    movd m0, %1
    movd m1, %2
    movd m2, %3
    movd m3, %4
    movd m4, %5
    movd m5, %6
    movd m6, %7
    movd m7, %8
%endmacro

%macro STORE_8_ROWS 8
    movd %1, m0
    movd %2, m1
    movd %3, m2
    movd %4, m3
    movd %5, m4
    movd %6, m5
    movd %7, m6
    movd %8, m7
%endmacro

%macro TRANSPOSE_8x4B_XMM 0
    punpcklbw m0, m1
    punpcklbw m2, m3
    punpcklbw m4, m5
    punpcklbw m6, m7
    punpcklwd m0, m2
    punpcklwd m4, m6
    punpckhdq m2, m0, m4
    punpckldq m0, m4
    MOVHL m1, m0
    MOVHL m3, m2
%endmacro

%macro TRANSPOSE_4x8B_XMM 0
    punpcklbw m0, m1
    punpcklbw m2, m3
    punpckhwd m4, m0, m2
    punpcklwd m0, m2
    MOVHL m6, m4
    MOVHL m2, m0
    pshufd m1, m0, 1
    pshufd m3, m2, 1
    pshufd m5, m4, 1
    pshufd m7, m6, 1
%endmacro

%macro CHROMA_INTER_BODY_XMM 1
    LOAD_MASK alpha_d, beta_d
    movd m6, [tc0_q]
    %rep %1
        punpcklbw m6, m6
    %endrep
    pand m7, m6
    DEBLOCK_P0_Q0
%endmacro

%macro CHROMA_INTRA_BODY_XMM 0
    LOAD_MASK alpha_d, beta_d
    mova    m5,  m1
    mova    m6,  m2
    pxor    m4,  m1, m3
    pand    m4, [pb_1]
    pavgb   m1,  m3
    psubusb m1,  m4
    pavgb   m1,  m0
    pxor    m4,  m2, m0
    pand    m4, [pb_1]
    pavgb   m2,  m0
    psubusb m2,  m4
    pavgb   m2,  m3
    psubb   m1,  m5
    psubb   m2,  m6
    pand    m1,  m7
    pand    m2,  m7
    paddb   m1,  m5
    paddb   m2,  m6
%endmacro

%macro CHROMA_V_START_XMM 1
    dec alpha_d
    dec beta_d
    mov %1, pix_q
    sub %1, stride_q
    sub %1, stride_q
%endmacro

%macro CHROMA_H_START_XMM 2
    dec alpha_d
    dec beta_d
    lea %2, [3*stride_q]
    mov %1,  pix_q
    add %1,  %2
%endmacro

%macro DEBLOCK_CHROMA_XMM 1

INIT_XMM %1

cglobal deblock_v_chroma_8, 5, 6, 8, pix_, stride_, alpha_, beta_, tc0_
    CHROMA_V_START_XMM r5
    movq m0, [r5]
    movq m1, [r5 + stride_q]
    movq m2, [pix_q]
    movq m3, [pix_q + stride_q]
    CHROMA_INTER_BODY_XMM 1
    movq [r5 + stride_q], m1
    movq [pix_q], m2
RET

cglobal deblock_h_chroma_8, 5, 7, 8, 0-16, pix_, stride_, alpha_, beta_, tc0_
    CHROMA_H_START_XMM r5, r6
    LOAD_8_ROWS PASS8ROWS(pix_q - 2, r5 - 2, stride_q, r6)
    TRANSPOSE_8x4B_XMM
    movq [rsp], m3
    CHROMA_INTER_BODY_XMM 1
    movq m3, [rsp]
    TRANSPOSE_4x8B_XMM
    STORE_8_ROWS PASS8ROWS(pix_q - 2, r5 - 2, stride_q, r6)
RET

cglobal deblock_h_chroma422_8, 5, 7, 8, 0-16, pix_, stride_, alpha_, beta_, tc0_
    CHROMA_H_START_XMM r5, r6
    LOAD_8_ROWS PASS8ROWS(pix_q - 2, r5 - 2, stride_q, r6)
    TRANSPOSE_8x4B_XMM
    movq [rsp], m3
    CHROMA_INTER_BODY_XMM 2
    movq m3, [rsp]
    TRANSPOSE_4x8B_XMM
    STORE_8_ROWS PASS8ROWS(pix_q - 2, r5 - 2, stride_q, r6)

    lea pix_q, [pix_q + 8*stride_q]
    lea r5,    [r5    + 8*stride_q]
    add tc0_q,  2

    LOAD_8_ROWS PASS8ROWS(pix_q - 2, r5 - 2, stride_q, r6)
    TRANSPOSE_8x4B_XMM
    movq [rsp], m3
    CHROMA_INTER_BODY_XMM 2
    movq m3, [rsp]
    TRANSPOSE_4x8B_XMM
    STORE_8_ROWS PASS8ROWS(pix_q - 2, r5 - 2, stride_q, r6)
RET

cglobal deblock_v_chroma_intra_8, 4, 5, 8, pix_, stride_, alpha_, beta_
    CHROMA_V_START_XMM r4
    movq m0, [r4]
    movq m1, [r4 + stride_q]
    movq m2, [pix_q]
    movq m3, [pix_q + stride_q]
    CHROMA_INTRA_BODY_XMM
    movq [r4 + stride_q], m1
    movq [pix_q], m2
RET

cglobal deblock_h_chroma_intra_8, 4, 6, 8, pix_, stride_, alpha_, beta_
    CHROMA_H_START_XMM r4, r5
    LOAD_8_ROWS PASS8ROWS(pix_q - 2, r4 - 2, stride_q, r5)
    TRANSPOSE_8x4B_XMM
    CHROMA_INTRA_BODY_XMM
    TRANSPOSE_4x8B_XMM
    STORE_8_ROWS PASS8ROWS(pix_q - 2, r4 - 2, stride_q, r5)
RET

cglobal deblock_h_chroma422_intra_8, 4, 6, 8, pix_, stride_, alpha_, beta_
    CHROMA_H_START_XMM r4, r5
    LOAD_8_ROWS PASS8ROWS(pix_q - 2, r4 - 2, stride_q, r5)
    TRANSPOSE_8x4B_XMM
    CHROMA_INTRA_BODY_XMM
    TRANSPOSE_4x8B_XMM
    STORE_8_ROWS PASS8ROWS(pix_q - 2, r4 - 2, stride_q, r5)

    lea pix_q, [pix_q + 8*stride_q]
    lea r4,    [r4    + 8*stride_q]

    LOAD_8_ROWS PASS8ROWS(pix_q - 2, r4 - 2, stride_q, r5)
    TRANSPOSE_8x4B_XMM
    CHROMA_INTRA_BODY_XMM
    TRANSPOSE_4x8B_XMM
    STORE_8_ROWS PASS8ROWS(pix_q - 2, r4 - 2, stride_q, r5)
RET

%endmacro ; DEBLOCK_CHROMA_XMM

DEBLOCK_CHROMA_XMM sse2
DEBLOCK_CHROMA_XMM avx

%if ARCH_X86_64 && HAVE_AVX2_EXTERNAL
; 1-pass 16-row chroma422 8-bit AVX2 using pure movd loads/stores (0 vpinsrd/vpextrd p5 uops, 0 extra Win64 GPR pushes!)
%macro LOAD_16x4B_MOVD_YMM 4 ; base0, base3, base8, base11 (stride_q, r6=3*stride) -> xm0=p1, xm1=p0, xm2=q0, xm3=q1
    movd            xm0, [%1]
    movd            xm1, [%1+stride_q]
    movd            xm2, [%1+2*stride_q]
    movd            xm3, [%2]
    movd            xm4, [%2+stride_q]
    movd            xm5, [%2+2*stride_q]
    movd            xm6, [%2+r6]
    movd            xm7, [%2+4*stride_q]
    vpunpcklbw      xm0, xm0, xm1
    vpunpcklbw      xm2, xm2, xm3
    vpunpcklbw      xm4, xm4, xm5
    vpunpcklbw      xm6, xm6, xm7
    vpunpcklwd      xm0, xm0, xm2
    vpunpcklwd      xm4, xm4, xm6         ; xm0=r0..3 trans, xm4=r4..7 trans

    movd            xm1, [%3]
    movd            xm2, [%3+stride_q]
    movd            xm3, [%3+2*stride_q]
    movd            xm5, [%4]
    movd            xm6, [%4+stride_q]
    movd            xm7, [%4+2*stride_q]
    vpunpcklbw      xm1, xm1, xm2
    vpunpcklbw      xm3, xm3, xm5
    vpunpcklbw      xm6, xm6, xm7
    movd            xm5, [%4+r6]
    movd            xm7, [%4+4*stride_q]
    vpunpcklbw      xm5, xm5, xm7
    vpunpcklwd      xm1, xm1, xm3
    vpunpcklwd      xm6, xm6, xm5         ; xm1=r8..11 trans, xm6=r12..15 trans

    vinserti128      m0, m0, xm1, 1
    vinserti128      m4, m4, xm6, 1
    vpunpckhdq       m2, m0, m4           ; [q0(0..7),q1(0..7) | q0(8..15),q1(8..15)]
    vpunpckldq       m0, m0, m4           ; [p1(0..7),p0(0..7) | p1(8..15),p0(8..15)]
    vpermq           m0, m0, 0xD8         ; [p1(0..15) | p0(0..15)]
    vpermq           m2, m2, 0xD8         ; [q0(0..15) | q1(0..15)]
    vextracti128    xm1, m0, 1
    vextracti128    xm3, m2, 1
%endmacro

%macro STORE_16x4B_MOVD_XMM 4 ; base0, base3, base8, base11 (xm0=p1, xm1=p0', xm2=q0', xm3=q1)
    vpunpcklbw      xm4, xm0, xm1
    vpunpcklbw      xm5, xm2, xm3
    vpunpckhbw      xm0, xm0, xm1
    vpunpckhbw      xm2, xm2, xm3
    vpunpcklwd      xm6, xm4, xm5         ; rows 0..3
    vpunpckhwd      xm4, xm4, xm5         ; rows 4..7
    vpunpcklwd      xm7, xm0, xm2         ; rows 8..11
    vpunpckhwd      xm0, xm0, xm2         ; rows 12..15

    movd           [%1], xm6
    vpshufd         xm1, xm6, 1
    vpsrldq         xm5, xm6, 8
    vpshufd         xm2, xm6, 3
    movd  [%1+stride_q], xm1
    movd [%1+2*stride_q], xm5
    movd           [%2], xm2

    movd  [%2+stride_q], xm4
    vpshufd         xm1, xm4, 1
    vpsrldq         xm5, xm4, 8
    vpshufd         xm2, xm4, 3
    movd [%2+2*stride_q], xm1
    movd        [%2+r6], xm5
    movd [%2+4*stride_q], xm2

    movd           [%3], xm7
    vpshufd         xm1, xm7, 1
    vpsrldq         xm5, xm7, 8
    vpshufd         xm2, xm7, 3
    movd  [%3+stride_q], xm1
    movd [%3+2*stride_q], xm5
    movd           [%4], xm2

    movd  [%4+stride_q], xm0
    vpshufd         xm1, xm0, 1
    vpsrldq         xm5, xm0, 8
    vpshufd         xm2, xm0, 3
    movd [%4+2*stride_q], xm1
    movd        [%4+r6], xm5
    movd [%4+4*stride_q], xm2
%endmacro

INIT_YMM avx2
cglobal deblock_h_chroma422_8, 5, 9, 10, pix_, stride_, alpha_, beta_, tc0_
    dec         alpha_d
    dec          beta_d
    lea              r6, [3*stride_q]
    lea              r5, [pix_q + r6]
    lea              r7, [pix_q + 8*stride_q]
    lea              r8, [r7 + r6]
    LOAD_16x4B_MOVD_YMM pix_q-2, r5-2, r7-2, r8-2
    vmovdqa         xm8, xm0
    vmovdqa         xm9, xm3
    vpxor           xm6, xm6, xm6
    vmovd           xm4, alpha_d
    vmovd           xm5, beta_d
    vpshufb         xm4, xm4, xm6
    vpshufb         xm5, xm5, xm6
    vpsubusb        xm6, xm2, xm1
    vpsubusb        xm7, xm1, xm2
    vpor            xm7, xm7, xm6
    vpsubusb        xm7, xm7, xm4
    vpsubusb        xm6, xm1, xm0
    vpsubusb        xm4, xm0, xm1
    vpor            xm4, xm4, xm6
    vpsubusb        xm4, xm4, xm5
    vpor            xm7, xm7, xm4
    vpsubusb        xm6, xm2, xm3
    vpsubusb        xm4, xm3, xm2
    vpor            xm4, xm4, xm6
    vpsubusb        xm4, xm4, xm5
    vpor            xm7, xm7, xm4
    vpxor           xm6, xm6, xm6
    vpcmpeqb        xm7, xm7, xm6
    vmovd           xm6, [tc0_q]
    vpshufb         xm6, xm6, [pb_tc_shuf]
    vpand           xm7, xm7, xm6
    vpcmpeqb        xm4, xm4, xm4
    vpxor           xm5, xm1, xm2
    vpxor           xm3, xm3, xm4
    vpand           xm5, xm5, [pb_1]
    vpavgb          xm3, xm3, xm0
    vpxor           xm4, xm4, xm1
    vpavgb          xm3, xm3, [pb_3]
    vpavgb          xm4, xm4, xm2
    vpavgb          xm3, xm3, xm5
    vmovdqa         xm6, [pb_A1]
    vpaddusb        xm3, xm3, xm4
    vpsubusb        xm4, xm6, xm3
    vpsubusb        xm3, xm3, xm6
    vpminub         xm4, xm4, xm7
    vpminub         xm3, xm3, xm7
    vpsubusb        xm1, xm1, xm4
    vpsubusb        xm2, xm2, xm3
    vpaddusb        xm1, xm1, xm3
    vpaddusb        xm2, xm2, xm4
    vmovdqa         xm0, xm8
    vmovdqa         xm3, xm9
    STORE_16x4B_MOVD_XMM pix_q-2, r5-2, r7-2, r8-2
    RET

cglobal deblock_h_chroma422_intra_8, 4, 8, 8, pix_, stride_, alpha_, beta_
    dec         alpha_d
    dec          beta_d
    lea              r6, [3*stride_q]
    lea              r4, [pix_q + r6]
    lea              r5, [pix_q + 8*stride_q]
    lea              r7, [r5 + r6]
    LOAD_16x4B_MOVD_YMM pix_q-2, r4-2, r5-2, r7-2
    vpxor           xm6, xm6, xm6
    vmovd           xm4, alpha_d
    vmovd           xm5, beta_d
    vpshufb         xm4, xm4, xm6
    vpshufb         xm5, xm5, xm6
    vpsubusb        xm6, xm2, xm1
    vpsubusb        xm7, xm1, xm2
    vpor            xm7, xm7, xm6
    vpsubusb        xm7, xm7, xm4
    vpsubusb        xm6, xm1, xm0
    vpsubusb        xm4, xm0, xm1
    vpor            xm4, xm4, xm6
    vpsubusb        xm4, xm4, xm5
    vpor            xm7, xm7, xm4
    vpsubusb        xm6, xm2, xm3
    vpsubusb        xm4, xm3, xm2
    vpor            xm4, xm4, xm6
    vpsubusb        xm4, xm4, xm5
    vpor            xm7, xm7, xm4
    vpxor           xm6, xm6, xm6
    vpcmpeqb        xm7, xm7, xm6
    vpxor           xm4, xm1, xm3
    vpand           xm4, xm4, [pb_1]
    vpavgb          xm5, xm1, xm3
    vpsubusb        xm5, xm5, xm4
    vpavgb          xm5, xm5, xm0
    vpxor           xm4, xm2, xm0
    vpand           xm4, xm4, [pb_1]
    vpavgb          xm6, xm2, xm0
    vpsubusb        xm6, xm6, xm4
    vpavgb          xm6, xm6, xm3
    vpblendvb       xm1, xm1, xm5, xm7
    vpblendvb       xm2, xm2, xm6, xm7
    STORE_16x4B_MOVD_XMM pix_q-2, r4-2, r5-2, r7-2
    RET
%endif ; ARCH_X86_64 && HAVE_AVX2_EXTERNAL

;-----------------------------------------------------------------------------
; void ff_h264_loop_filter_strength(int16_t bs[2][4][4], uint8_t nnz[40],
;                                   int8_t ref[2][40], int16_t mv[2][40][2],
;                                   int bidir,    int edges,    int step,
;                                   int mask_mv0, int mask_mv1, int field);
;
; bidir    is 0 or 1
; edges    is 1 or 4
; step     is 1 or 2
; mask_mv0 is 0 or 3
; mask_mv1 is 0 or 1
; field    is 0 or 1
;-----------------------------------------------------------------------------
%macro loop_filter_strength_iteration 7 ; edges, step, mask_mv,
                                        ; dir, d_idx, mask_dir, bidir
%define mask_mvd  %3
%define dir       %4
%define d_idx     %5
%define mask_dir  %6
%define bidir     %7
    xor          b_idxd, b_idxd ; for (b_idx = 0; b_idx < edges; b_idx += step)
%%.b_idx_loop:
%if mask_dir == 0
    pxor             m0, m0
%endif
    test         b_idxd, dword mask_mvd
    jnz %%.skip_loop_iter                       ; if (!(b_idx & mask_mv))
%if bidir == 1
    movd             m2, [refq+b_idxq+d_idx+12] ; { ref0[bn] }
    punpckldq        m2, [refq+b_idxq+d_idx+52] ; { ref0[bn], ref1[bn] }
    pshufw           m0, [refq+b_idxq+12], 0x44 ; { ref0[b],  ref0[b]  }
    pshufw           m1, [refq+b_idxq+52], 0x44 ; { ref1[b],  ref1[b]  }
    pshufw           m3, m2, 0x4E               ; { ref1[bn], ref0[bn] }
    psubb            m0, m2                     ; { ref0[b] != ref0[bn],
                                                ;   ref0[b] != ref1[bn] }
    psubb            m1, m3                     ; { ref1[b] != ref1[bn],
                                                ;   ref1[b] != ref0[bn] }

    por              m0, m1
    mova             m1, [mvq+b_idxq*4+(d_idx+12)*4]
    mova             m2, [mvq+b_idxq*4+(d_idx+12)*4+mmsize]
    mova             m3, m1
    mova             m4, m2
    psubw            m1, [mvq+b_idxq*4+12*4]
    psubw            m2, [mvq+b_idxq*4+12*4+mmsize]
    psubw            m3, [mvq+b_idxq*4+52*4]
    psubw            m4, [mvq+b_idxq*4+52*4+mmsize]
    packsswb         m1, m2
    packsswb         m3, m4
    paddb            m1, m6
    paddb            m3, m6
    psubusb          m1, m5 ; abs(mv[b] - mv[bn]) >= limit
    psubusb          m3, m5
    packsswb         m1, m3

    por              m0, m1
    mova             m1, [mvq+b_idxq*4+(d_idx+52)*4]
    mova             m2, [mvq+b_idxq*4+(d_idx+52)*4+mmsize]
    mova             m3, m1
    mova             m4, m2
    psubw            m1, [mvq+b_idxq*4+12*4]
    psubw            m2, [mvq+b_idxq*4+12*4+mmsize]
    psubw            m3, [mvq+b_idxq*4+52*4]
    psubw            m4, [mvq+b_idxq*4+52*4+mmsize]
    packsswb         m1, m2
    packsswb         m3, m4
    paddb            m1, m6
    paddb            m3, m6
    psubusb          m1, m5 ; abs(mv[b] - mv[bn]) >= limit
    psubusb          m3, m5
    packsswb         m1, m3

    pshufw           m1, m1, 0x4E
    por              m0, m1
    pshufw           m1, m0, 0x4E
    pminub           m0, m1
%else ; bidir == 0
    movd             m0, [refq+b_idxq+12]
    psubb            m0, [refq+b_idxq+d_idx+12] ; ref[b] != ref[bn]

    mova             m1, [mvq+b_idxq*4+12*4]
    mova             m2, [mvq+b_idxq*4+12*4+mmsize]
    psubw            m1, [mvq+b_idxq*4+(d_idx+12)*4]
    psubw            m2, [mvq+b_idxq*4+(d_idx+12)*4+mmsize]
    packsswb         m1, m2
    paddb            m1, m6
    psubusb          m1, m5 ; abs(mv[b] - mv[bn]) >= limit
    packsswb         m1, m1
    por              m0, m1
%endif ; bidir == 1/0

%%.skip_loop_iter:
    movd             m1, [nnzq+b_idxq+12]
    por              m1, [nnzq+b_idxq+d_idx+12] ; nnz[b] || nnz[bn]

    pminub           m1, m7
    pminub           m0, m7
    psllw            m1, 1
    pxor             m2, m2
    pmaxub           m1, m0
    punpcklbw        m1, m2
    movq [bsq+b_idxq+32*dir], m1

    add          b_idxd, dword %2
    cmp          b_idxd, dword %1
    jl %%.b_idx_loop
%undef mask_mvd
%undef dir
%undef d_idx
%undef mask_dir
%undef bidir
%endmacro

INIT_MMX mmxext
cglobal h264_loop_filter_strength, 9, 9, 0, bs, nnz, ref, mv, bidir, edges, \
                                            step, mask_mv0, mask_mv1, field
%define b_idxq bidirq
%define b_idxd bidird
    cmp    dword fieldm, 0
    mova             m7, [pb_1]
    mova             m5, [pb_3]
    je .nofield
    mova             m5, [pb_3_1]
.nofield:
    mova             m6, m5
    paddb            m5, m5

    shl     dword stepd, 3
    shl    dword edgesd, 3
%if ARCH_X86_32
%define mask_mv0d mask_mv0m
%define mask_mv1d mask_mv1m
%endif
    shl dword mask_mv1d, 3
    shl dword mask_mv0d, 3

    cmp    dword bidird, 0
    jne .bidir
    loop_filter_strength_iteration edgesd, stepd, mask_mv1d, 1, -8,  0, 0
    loop_filter_strength_iteration     32,     8, mask_mv0d, 0, -1, -1, 0

    mova             m0, [bsq+mmsize*0]
    mova             m1, [bsq+mmsize*1]
    mova             m2, [bsq+mmsize*2]
    mova             m3, [bsq+mmsize*3]
    TRANSPOSE4x4W 0, 1, 2, 3, 4
    mova  [bsq+mmsize*0], m0
    mova  [bsq+mmsize*1], m1
    mova  [bsq+mmsize*2], m2
    mova  [bsq+mmsize*3], m3
    RET

.bidir:
    loop_filter_strength_iteration edgesd, stepd, mask_mv1d, 1, -8,  0, 1
    loop_filter_strength_iteration     32,     8, mask_mv0d, 0, -1, -1, 1

    mova             m0, [bsq+mmsize*0]
    mova             m1, [bsq+mmsize*1]
    mova             m2, [bsq+mmsize*2]
    mova             m3, [bsq+mmsize*3]
    TRANSPOSE4x4W 0, 1, 2, 3, 4
    mova  [bsq+mmsize*0], m0
    mova  [bsq+mmsize*1], m1
    mova  [bsq+mmsize*2], m2
    mova  [bsq+mmsize*3], m3
    RET

;-----------------------------------------------------------------------------
; Zero-MMX SSE2 & AVX2 loop_filter_strength (uses only m0..m5 -> 0 Win64 callee-save XMMs!)
;-----------------------------------------------------------------------------
%macro LFS_ITER_SSE2 7 ; edges, step, mask_mv, dir, d_idx, mask_dir, bidir
%define mask_mvd  %3
%define dir       %4
%define d_idx     %5
%define mask_dir  %6
%define bidir     %7
    xor          b_idxd, b_idxd
%%.b_idx_loop:
%if mask_dir == 0
    pxor             m0, m0
%endif
    test         b_idxd, dword mask_mvd
    jnz %%.skip_loop_iter
%if bidir == 1
    movd             m2, [refq+b_idxq+d_idx+12]
    movd             m3, [refq+b_idxq+d_idx+52]
    punpckldq        m2, m3                     ; { ref0[bn], ref1[bn] }
    movd             m0, [refq+b_idxq+12]
    movd             m1, [refq+b_idxq+52]
    punpckldq        m0, m0                     ; { ref0[b],  ref0[b]  }
    punpckldq        m1, m1                     ; { ref1[b],  ref1[b]  }
    pshufd           m3, m2, 0x01               ; { ref1[bn], ref0[bn] }
    psubb            m0, m2
    psubb            m1, m3
    por              m0, m1

    movu             m1, [mvq+b_idxq*4+(d_idx+12)*4]
    mova             m3, m1
    movu             m2, [mvq+b_idxq*4+12*4]
    psubw            m1, m2                     ; d00
    movu             m2, [mvq+b_idxq*4+52*4]
    psubw            m3, m2                     ; d01
    packsswb         m1, m3
    paddb            m1, m4
    psubusb          m1, m5
    packsswb         m1, m1
    por              m0, m1

    movu             m1, [mvq+b_idxq*4+(d_idx+52)*4]
    mova             m3, m1
    movu             m2, [mvq+b_idxq*4+52*4]
    psubw            m1, m2                     ; d11 (direct first -> no pshufd!)
    movu             m2, [mvq+b_idxq*4+12*4]
    psubw            m3, m2                     ; d10 (cross second)
    packsswb         m1, m3
    paddb            m1, m4
    psubusb          m1, m5
    packsswb         m1, m1
    por              m0, m1
    pshufd           m1, m0, 0x01
    pminub           m0, m1
%else
    movd             m0, [refq+b_idxq+12]
    movd             m2, [refq+b_idxq+d_idx+12]
    psubb            m0, m2
    movu             m1, [mvq+b_idxq*4+12*4]
    movu             m2, [mvq+b_idxq*4+(d_idx+12)*4]
    psubw            m1, m2
    packsswb         m1, m1
    paddb            m1, m4
    psubusb          m1, m5
    packsswb         m1, m1
    por              m0, m1
%endif
%%.skip_loop_iter:
    movd             m1, [nnzq+b_idxq+12]
    movd             m2, [nnzq+b_idxq+d_idx+12]
    por              m1, m2
    mova             m3, [pb_1]
    pminub           m1, m3
    pminub           m0, m3
    paddb            m1, m1
    pxor             m2, m2
    pmaxub           m1, m0
    punpcklbw        m1, m2
    movq [bsq+b_idxq+32*dir], m1

    add          b_idxd, dword %2
    cmp          b_idxd, dword %1
    jl %%.b_idx_loop
%undef mask_mvd
%undef dir
%undef d_idx
%undef mask_dir
%undef bidir
%endmacro

INIT_XMM sse2
cglobal h264_loop_filter_strength, 9, 9, 6, bs, nnz, ref, mv, bidir, edges, \
                                            step, mask_mv0, mask_mv1, field
%define b_idxq bidirq
%define b_idxd bidird
    cmp    dword fieldm, 0
    mova             m4, [pb_3]
    je .nofield
    mova             m4, [pb_3_1]
.nofield:
    mova             m5, m4
    paddb            m5, m5

    shl     dword stepd, 3
    shl    dword edgesd, 3
%if ARCH_X86_32
%define mask_mv0d mask_mv0m
%define mask_mv1d mask_mv1m
%endif
    shl dword mask_mv1d, 3
    shl dword mask_mv0d, 3

    cmp    dword bidird, 0
    jne .bidir
    LFS_ITER_SSE2 edgesd, stepd, mask_mv1d, 1, -8,  0, 0
    LFS_ITER_SSE2     32,     8, mask_mv0d, 0, -1, -1, 0
    jmp .transpose
.bidir:
    LFS_ITER_SSE2 edgesd, stepd, mask_mv1d, 1, -8,  0, 1
    LFS_ITER_SSE2     32,     8, mask_mv0d, 0, -1, -1, 1
.transpose:
    movq             m0, [bsq+0]
    movq             m1, [bsq+8]
    movq             m2, [bsq+16]
    movq             m3, [bsq+24]
    punpcklwd        m0, m1
    punpcklwd        m2, m3
    punpckhdq        m3, m0, m2
    punpckldq        m0, m2
    movu       [bsq+0], m0
    movu      [bsq+16], m3
    RET

%if ARCH_X86_64 && HAVE_AVX2_EXTERNAL
%macro LFS_ITER_AVX2 7 ; edges, step, mask_mv, dir, d_idx, mask_dir, bidir
%define mask_mvd  %3
%define dir       %4
%define d_idx     %5
%define mask_dir  %6
%define bidir     %7
    xor          b_idxd, b_idxd
%%.b_idx_loop:
%if mask_dir == 0
    vpxor            m0, m0, m0
%endif
    test         b_idxd, dword mask_mvd
    jnz %%.skip_loop_iter
%if bidir == 1
    vmovd            m2, [refq+b_idxq+d_idx+12]
    vpinsrd          m2, m2, [refq+b_idxq+d_idx+52], 1
    vmovd            m0, [refq+b_idxq+12]
    vmovd            m1, [refq+b_idxq+52]
    vpshufd          m0, m0, 0x00
    vpshufd          m1, m1, 0x00
    vpshufd          m3, m2, 0x01
    vpsubb           m0, m0, m2
    vpsubb           m1, m1, m3
    vpor             m0, m0, m1

    vmovdqu          m1, [mvq+b_idxq*4+(d_idx+12)*4]
    vpsubw           m2, m1, [mvq+b_idxq*4+12*4]
    vpsubw           m3, m1, [mvq+b_idxq*4+52*4]
    vpacksswb        m2, m2, m3
    vpaddb           m2, m2, m4
    vpsubusb         m2, m2, m5
    vpacksswb        m2, m2, m2
    vpor             m0, m0, m2

    vmovdqu          m1, [mvq+b_idxq*4+(d_idx+52)*4]
    vpsubw           m2, m1, [mvq+b_idxq*4+52*4]
    vpsubw           m3, m1, [mvq+b_idxq*4+12*4]
    vpacksswb        m2, m2, m3
    vpaddb           m2, m2, m4
    vpsubusb         m2, m2, m5
    vpacksswb        m2, m2, m2
    vpor             m0, m0, m2
    vpshufd          m1, m0, 0x01
    vpminub          m0, m0, m1
%else
    vmovd            m0, [refq+b_idxq+12]
    vmovd            m2, [refq+b_idxq+d_idx+12]
    vpsubb           m0, m0, m2
    vmovdqu          m1, [mvq+b_idxq*4+12*4]
    vpsubw           m1, m1, [mvq+b_idxq*4+(d_idx+12)*4]
    vpacksswb        m1, m1, m1
    vpaddb           m1, m1, m4
    vpsubusb         m1, m1, m5
    vpacksswb        m1, m1, m1
    vpor             m0, m0, m1
%endif
%%.skip_loop_iter:
    vmovd            m1, [nnzq+b_idxq+12]
    vmovd            m2, [nnzq+b_idxq+d_idx+12]
    vpor             m1, m1, m2
    vpminub          m1, m1, [pb_1]
    vpminub          m0, m0, [pb_1]
    vpaddb           m1, m1, m1
    vpmaxub          m1, m1, m0
    vpmovzxbw        m1, m1
    vmovq [bsq+b_idxq+32*dir], m1

    add          b_idxd, dword %2
    cmp          b_idxd, dword %1
    jl %%.b_idx_loop
%undef mask_mvd
%undef dir
%undef d_idx
%undef mask_dir
%undef bidir
%endmacro

INIT_XMM avx2
cglobal h264_loop_filter_strength, 9, 9, 6, bs, nnz, ref, mv, bidir, edges, \
                                            step, mask_mv0, mask_mv1, field
%define b_idxq bidirq
%define b_idxd bidird
    cmp    dword fieldm, 0
    vmovdqa          m4, [pb_3]
    je .nofield
    vmovdqa          m4, [pb_3_1]
.nofield:
    vpaddb           m5, m4, m4

    shl     dword stepd, 3
    shl    dword edgesd, 3
    shl dword mask_mv1d, 3
    shl dword mask_mv0d, 3

    cmp    dword bidird, 0
    jne .bidir
    LFS_ITER_AVX2 edgesd, stepd, mask_mv1d, 1, -8,  0, 0
    LFS_ITER_AVX2     32,     8, mask_mv0d, 0, -1, -1, 0
    jmp .transpose
.bidir:
    LFS_ITER_AVX2 edgesd, stepd, mask_mv1d, 1, -8,  0, 1
    LFS_ITER_AVX2     32,     8, mask_mv0d, 0, -1, -1, 1
.transpose:
    vmovq            m0, [bsq+0]
    vmovq            m1, [bsq+8]
    vmovq            m2, [bsq+16]
    vmovq            m3, [bsq+24]
    vpunpcklwd       m0, m0, m1
    vpunpcklwd       m2, m2, m3
    vpunpckhdq       m3, m0, m2
    vpunpckldq       m0, m0, m2
    vmovdqu     [bsq+0], m0
    vmovdqu    [bsq+16], m3
    RET
%endif ; ARCH_X86_64 && HAVE_AVX2_EXTERNAL
