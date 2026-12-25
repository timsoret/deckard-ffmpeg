;************************************************************************
;* SIMD-optimized lossless video encoding functions
;* Copyright (c) 2000, 2001 Fabrice Bellard
;* Copyright (c) 2002-2004 Michael Niedermayer <michaelni@gmx.at>
;*
;* MMX optimization by Nick Kurshev <nickols_k@mail.ru>
;* Conversion to NASM format by Tiancheng "Timothy" Gu <timothygu99@gmail.com>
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
;* 51, Inc., Foundation Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA
;******************************************************************************

%include "libavutil/x86/x86util.asm"

cextern pb_80

%if ARCH_X86_64 && HAVE_AVX512_EXTERNAL
SECTION_RODATA 64
pq_llvid_tail_mask:
%assign _mi 0
%rep 64
    dq (1 << _mi) - 1
%assign _mi _mi+1
%endrep
%endif

SECTION .text

; void ff_diff_bytes(uint8_t *dst, const uint8_t *src1, const uint8_t *src2,
;                    intptr_t w);
%macro DIFF_BYTES_PROLOGUE 0
%if ARCH_X86_32
cglobal diff_bytes, 3,5,2, dst, src1, src2
%define wq r4q
    DECLARE_REG_TMP 3
    mov               wq, r3mp
%else
cglobal diff_bytes, 4,5,2, dst, src1, src2, w
    DECLARE_REG_TMP 4
%endif ; ARCH_X86_32
%define i t0q
%endmacro

; labels to jump to if w < regsize and w < 0
%macro DIFF_BYTES_LOOP_PREP 2
    mov                i, wq
    and                i, -2 * regsize
        js            %2
        jz            %1
    add             dstq, i
    add            src1q, i
    add            src2q, i
    neg                i
%endmacro

; mov type used for src1q, dstq, first reg, second reg
%macro DIFF_BYTES_LOOP_CORE 4
%if mmsize != 16
    mov%1             %3, [src1q + i]
    mov%1             %4, [src1q + i + regsize]
    psubb             %3, [src2q + i]
    psubb             %4, [src2q + i + regsize]
    mov%2           [dstq + i], %3
    mov%2 [regsize + dstq + i], %4
%else
    ; SSE enforces alignment of psubb operand
    mov%1             %3, [src1q + i]
    movu              %4, [src2q + i]
    psubb             %3, %4
    mov%2     [dstq + i], %3
    mov%1             %3, [src1q + i + regsize]
    movu              %4, [src2q + i + regsize]
    psubb             %3, %4
    mov%2 [regsize + dstq + i], %3
%endif
%endmacro

%macro DIFF_BYTES_BODY 2 ; mov type used for src1q, for dstq
    %define regsize mmsize
.loop_%1%2:
    DIFF_BYTES_LOOP_CORE %1, %2, m0, m1
    add                i, 2 * regsize
        jl    .loop_%1%2
.skip_main_%1%2:
    and               wq, 2 * regsize - 1
        jz     .end_%1%2
%if mmsize > 16
    ; fall back to narrower xmm
    %define regsize (mmsize / 2)
    DIFF_BYTES_LOOP_PREP .setup_loop_gpr_aa, .end_aa
.loop2_%1%2:
    DIFF_BYTES_LOOP_CORE %1, %2, xm0, xm1
    add                i, 2 * regsize
        jl   .loop2_%1%2
.setup_loop_gpr_%1%2:
    and               wq, 2 * regsize - 1
        jz     .end_%1%2
%endif
    add             dstq, wq
    add            src1q, wq
    add            src2q, wq
    neg               wq
.loop_gpr_%1%2:
    mov              t0b, [src1q + wq]
    sub              t0b, [src2q + wq]
    mov      [dstq + wq], t0b
    inc               wq
        jl .loop_gpr_%1%2
.end_%1%2:
    RET
%endmacro

INIT_XMM sse2
DIFF_BYTES_PROLOGUE
    %define regsize mmsize
    DIFF_BYTES_LOOP_PREP .skip_main_aa, .end_aa
    test            dstq, regsize - 1
        jnz     .loop_uu
    test           src1q, regsize - 1
        jnz     .loop_ua
    DIFF_BYTES_BODY    a, a
    DIFF_BYTES_BODY    u, a
    DIFF_BYTES_BODY    u, u
%undef i

%if HAVE_AVX2_EXTERNAL
%if ARCH_X86_64
INIT_YMM avx2
cglobal diff_bytes, 4, 5, 4, dst, src1, src2, w, i
    mov                 iq, wq
    and                 iq, -128
    jle .lt128
    add               dstq, iq
    add              src1q, iq
    add              src2q, iq
    neg                 iq
ALIGN 32
.loop128:
    vmovdqu             m0, [src1q + iq]
    vmovdqu             m1, [src1q + iq + 32]
    vpsubb              m0, m0, [src2q + iq]
    vpsubb              m1, m1, [src2q + iq + 32]
    vmovdqu    [dstq + iq], m0
    vmovdqu [dstq + iq + 32], m1
    vmovdqu             m2, [src1q + iq + 64]
    vmovdqu             m3, [src1q + iq + 96]
    vpsubb              m2, m2, [src2q + iq + 64]
    vpsubb              m3, m3, [src2q + iq + 96]
    vmovdqu [dstq + iq + 64], m2
    vmovdqu [dstq + iq + 96], m3
    add                 iq, 128
    jl .loop128
    and                 wq, 127
    jz .done
.lt128:
    cmp                 wq, 32
    jl .check16
.loop32:
    vmovdqu             m0, [src1q]
    vpsubb              m0, m0, [src2q]
    vmovdqu         [dstq], m0
    add              src1q, 32
    add              src2q, 32
    add               dstq, 32
    sub                 wq, 32
    cmp                 wq, 32
    jge .loop32
.check16:
    cmp                 wq, 16
    jl .scalar
    vmovdqu            xm0, [src1q]
    vpsubb             xm0, xm0, [src2q]
    vmovdqu         [dstq], xm0
    add              src1q, 16
    add              src2q, 16
    add               dstq, 16
    sub                 wq, 16
.scalar:
    test                wq, wq
    jle .done
.loop_s:
    mov                 ib, [src1q]
    sub                 ib, [src2q]
    mov             [dstq], ib
    inc              src1q
    inc              src2q
    inc               dstq
    dec                 wq
    jnz .loop_s
.done:
    RET
%else
INIT_YMM avx2
DIFF_BYTES_PROLOGUE
    %define regsize mmsize
    DIFF_BYTES_LOOP_PREP .skip_main_uu, .end_uu
    test            dstq, regsize - 1
        jnz     .loop_uu
    test           src1q, regsize - 1
        jnz     .loop_ua
    DIFF_BYTES_BODY    a, a
    DIFF_BYTES_BODY    u, a
    DIFF_BYTES_BODY    u, u
%undef i
%endif
%endif

%if ARCH_X86_64 && HAVE_AVX512_EXTERNAL
INIT_ZMM avx512
cglobal diff_bytes, 4, 5, 4, dst, src1, src2, w, tmp0
    cmp                 wq, 256
    jl .check128
.loop256:
    vmovdqu8            m0, [src1q      ]
    vmovdqu8            m1, [src1q +  64]
    vmovdqu8            m2, [src1q + 128]
    vmovdqu8            m3, [src1q + 192]
    vpsubb              m0, m0, [src2q      ]
    vpsubb              m1, m1, [src2q +  64]
    vpsubb              m2, m2, [src2q + 128]
    vpsubb              m3, m3, [src2q + 192]
    vmovdqu8    [dstq      ], m0
    vmovdqu8    [dstq +  64], m1
    vmovdqu8    [dstq + 128], m2
    vmovdqu8    [dstq + 192], m3
    add              src1q, 256
    add              src2q, 256
    add               dstq, 256
    sub                 wq, 256
    cmp                 wq, 256
    jge .loop256
.check128:
    cmp                 wq, 128
    jl .check64
    vmovdqu8            m0, [src1q     ]
    vmovdqu8            m1, [src1q + 64]
    vpsubb              m0, m0, [src2q     ]
    vpsubb              m1, m1, [src2q + 64]
    vmovdqu8    [dstq     ], m0
    vmovdqu8    [dstq + 64], m1
    add              src1q, 128
    add              src2q, 128
    add               dstq, 128
    sub                 wq, 128
.check64:
    cmp                 wq, 64
    jl .tail
    vmovdqu8            m0, [src1q]
    vpsubb              m0, m0, [src2q]
    vmovdqu8        [dstq], m0
    add              src1q, 64
    add              src2q, 64
    add               dstq, 64
    sub                 wq, 64
.tail:
    test                wq, wq
    jle .done
    lea              tmp0q, [pq_llvid_tail_mask]
    kmovq               k1, [tmp0q + wq*8]
    vmovdqu8       m0{k1}{z}, [src1q]
    vmovdqu8       m1{k1}{z}, [src2q]
    vpsubb              m0, m0, m1
    vmovdqu8    [dstq]{k1}, m0
.done:
    RET
%endif

;--------------------------------------------------------------------------------------------------
;void sub_median_pred(uint8_t *dst, const uint8_t *src1, const uint8_t *src2,
;                     intptr_t w, int *left, int *left_top)
;--------------------------------------------------------------------------------------------------

INIT_XMM sse2
cglobal sub_median_pred, 6, 7, 6, dst, src1, src2, w, l, lt
    movu          m0, [src1q]       ; LT
    movu          m4, [src2q]       ; L
    movd          m1, [ltq]         ; LT
    movd          m3, [lq]          ; L
    xor          r6d, r6d
    pslldq        m0, 1
    pslldq        m4, 1
    por           m0, m1            ; LT
    por           m4, m3            ; L
    jmp .first_iteration
.loop:
    movu          m4, [src2q+r6q-1] ; L
    movu          m0, [src1q+r6q-1] ; LT
.first_iteration:
    movu          m1, [src1q+r6q]   ; T
    movu          m3, [src2q+r6q]   ; X
    psubb         m2, m4, m0        ; L - LT
    paddb         m2, m1            ; L + T - LT
    pmaxub        m5, m4, m1        ; max(T, L)
    pminub        m1, m4            ; min(T, L)
    pminub        m5, m2
    pmaxub        m5, m1
    psubb         m3, m5            ; dst - pred
    movu  [dstq+r6q], m3
    add          r6d, 16
    cmp          r6d, wd
    jb         .loop
    movzx      src1d, BYTE [src1q+wq-1]
    movzx      src2d, BYTE [src2q+wq-1]
    mov        [ltq], src1d
    mov         [lq], src2d
    RET

;--------------------------------------------------------------------------------------------------
;void sub_left_predict(uint8_t *dst, const uint8_t *src, ptrdiff_t stride, ptrdiff_t width, int height)
;--------------------------------------------------------------------------------------------------

INIT_XMM avx
cglobal sub_left_predict, 5,6,5, dst, src, stride, width, height, x
    mova             m1, [pb_80] ; prev initial
    add            dstq, widthq
    add            srcq, widthq
    lea              xd, [widthq-1]
    neg          widthq
    and              xd, 15
    pinsrb           m4, m1, xd, 15
    mov              xq, widthq

    .loop:
        movu                     m0, [srcq + widthq]
        palignr                  m2, m0, m1, 15
        movu                     m1, [srcq + widthq + 16]
        palignr                  m3, m1, m0, 15
        psubb                    m2, m0, m2
        psubb                    m3, m1, m3
        movu        [dstq + widthq], m2
        movu   [dstq + widthq + 16], m3
        add                  widthq, 2 * 16
        jl .loop

    add   srcq, strideq
    sub   dstq, xq ; dst + width
    test    xd, 16
    jz .mod32
    mova    m1, m0

.mod32:
    pshufb    m1, m4
    mov   widthq, xq
    dec  heightd
    jg .loop
    RET

%if ARCH_X86_64 && HAVE_AVX2_EXTERNAL
;--------------------------------------------------------------------------------------------------
; void ff_sub_median_pred_avx2(uint8_t *dst, const uint8_t *src1, const uint8_t *src2,
;                              intptr_t w, int *left, int *left_top)
;--------------------------------------------------------------------------------------------------
INIT_YMM avx2
cglobal sub_median_pred, 6, 12, 6, dst, src1, src2, w, l, lt, idx, tmp0, tmp1, tmp2, tmp3, tmp4
    xor               idxd, idxd
    cmp                 wq, 0
    jle .done
    cmp                 wq, 32
    jl .check16
    vmovdqu             m1, [src1q]         ; T
    vmovdqu             m3, [src2q]         ; X
    movzx            tmp0d, byte [ltq]
    vmovd              xm0, tmp0d
    vpslldq            xm0, xm0, 15
    vinserti128         m0, m0, xm1, 1
    vpalignr            m0, m1, m0, 15      ; LT = [lt, T0..T30]
    movzx            tmp0d, byte [lq]
    vmovd              xm4, tmp0d
    vpslldq            xm4, xm4, 15
    vinserti128         m4, m4, xm3, 1
    vpalignr            m4, m3, m4, 15      ; L  = [l,  X0..X30]
    jmp .body32
.loop32:
    vmovdqu             m0, [src1q + idxq - 1]
    vmovdqu             m4, [src2q + idxq - 1]
    vmovdqu             m1, [src1q + idxq]
    vmovdqu             m3, [src2q + idxq]
.body32:
    vpsubb              m2, m4, m0          ; L - LT
    vpaddb              m2, m2, m1          ; G = L + T - LT
    vpmaxub             m5, m4, m1          ; max(L, T)
    vpminub             m1, m4, m1          ; min(L, T)
    vpminub             m5, m5, m2          ; min(max, G)
    vpmaxub             m5, m5, m1          ; pred
    vpsubb              m3, m3, m5          ; X - pred
    vmovdqu   [dstq + idxq], m3
    add               idxq, 32
    lea              tmp0q, [idxq + 32]
    cmp              tmp0q, wq
    jle .loop32
.check16:
    lea              tmp0q, [idxq + 16]
    cmp              tmp0q, wq
    jg .scalar
    vmovdqu            xm1, [src1q + idxq]
    vmovdqu            xm3, [src2q + idxq]
    test              idxq, idxq
    jnz .load16_prev
    movzx            tmp0d, byte [ltq]
    vmovd              xm0, tmp0d
    vpslldq            xm2, xm1, 1
    vpor               xm0, xm0, xm2
    movzx            tmp0d, byte [lq]
    vmovd              xm4, tmp0d
    vpslldq            xm2, xm3, 1
    vpor               xm4, xm4, xm2
    jmp .body16
.load16_prev:
    vmovdqu            xm0, [src1q + idxq - 1]
    vmovdqu            xm4, [src2q + idxq - 1]
.body16:
    vpsubb             xm2, xm4, xm0
    vpaddb             xm2, xm2, xm1
    vpmaxub            xm5, xm4, xm1
    vpminub            xm1, xm4, xm1
    vpminub            xm5, xm5, xm2
    vpmaxub            xm5, xm5, xm1
    vpsubb             xm3, xm3, xm5
    vmovdqu   [dstq + idxq], xm3
    add               idxq, 16
.scalar:
    cmp               idxq, wq
    jge .store_tail
    test              idxq, idxq
    jnz .scalar_from_prev
    movzx            tmp0d, byte [lq]
    movzx            tmp1d, byte [ltq]
    jmp .loop_s
.scalar_from_prev:
    movzx            tmp0d, byte [src2q + idxq - 1]
    movzx            tmp1d, byte [src1q + idxq - 1]
.loop_s:
    movzx            tmp2d, byte [src1q + idxq] ; t
    movzx            tmp3d, byte [src2q + idxq] ; x
    lea              tmp4d, [tmp0d + tmp2d]
    sub              tmp4d, tmp1d
    and              tmp4d, 0xff                ; g
    mov              tmp1d, tmp0d
    cmp              tmp0d, tmp2d
    cmovb            tmp1d, tmp2d               ; max(l, t)
    cmova            tmp0d, tmp2d               ; min(l, t)
    cmp              tmp1d, tmp4d
    cmova            tmp1d, tmp4d               ; min(max, g)
    cmp              tmp1d, tmp0d
    cmovb            tmp1d, tmp0d               ; pred
    mov              tmp0d, tmp3d               ; new l = x
    sub              tmp3d, tmp1d               ; x - pred
    mov       [dstq + idxq], tmp3b
    mov              tmp1d, tmp2d               ; new lt = t
    inc               idxq
    cmp               idxq, wq
    jl .loop_s
.store_tail:
    movzx            tmp0d, byte [src2q + wq - 1]
    movzx            tmp1d, byte [src1q + wq - 1]
    mov               [lq], tmp0d
    mov              [ltq], tmp1d
.done:
    RET

;--------------------------------------------------------------------------------------------------
; void ff_sub_left_predict_avx2(uint8_t *dst, const uint8_t *src,
;                               ptrdiff_t stride, ptrdiff_t width, int height)
;--------------------------------------------------------------------------------------------------
INIT_YMM avx2
cglobal sub_left_predict, 5, 10, 5, dst, src, stride, width, height, row_src, rem, prev, tmp0, tmp1
    test           heightd, heightd
    jle .done
    test            widthq, widthq
    jle .done
    mov              prevd, 0x80
.row_loop:
    mov           row_srcq, srcq
    mov               remq, widthq
    cmp               remq, 64
    jl .check16_first
    vmovdqu             m0, [row_srcq]
    vmovdqu             m1, [row_srcq + 32]
    vmovd              xm4, prevd
    vpslldq            xm4, xm4, 15
    vinserti128         m4, m4, xm0, 1
    vpalignr            m2, m0, m4, 15
    vpsubb              m2, m0, m2
    vpsubb              m1, m1, [row_srcq + 31]
    vmovdqu         [dstq], m2
    vmovdqu    [dstq + 32], m1
    add           row_srcq, 64
    add               dstq, 64
    sub               remq, 64
    cmp               remq, 64
    jl .check16_cont
.loop64:
    vmovdqu             m0, [row_srcq]
    vmovdqu             m1, [row_srcq + 32]
    vpsubb              m0, m0, [row_srcq - 1]
    vpsubb              m1, m1, [row_srcq + 31]
    vmovdqu         [dstq], m0
    vmovdqu    [dstq + 32], m1
    add           row_srcq, 64
    add               dstq, 64
    sub               remq, 64
    cmp               remq, 64
    jge .loop64
.check16_cont:
    cmp               remq, 16
    jl .scalar_cont
.loop16_cont:
    vmovdqu            xm0, [row_srcq]
    vpsubb             xm0, xm0, [row_srcq - 1]
    vmovdqu         [dstq], xm0
    add           row_srcq, 16
    add               dstq, 16
    sub               remq, 16
    cmp               remq, 16
    jge .loop16_cont
.scalar_cont:
    movzx            prevd, byte [row_srcq - 1]
    test              remq, remq
    jz .next_row
    jmp .loop_s
.check16_first:
    cmp               remq, 16
    jl .loop_s
    vmovdqu            xm0, [row_srcq]
    vmovd              xm4, prevd
    vpslldq            xm4, xm4, 15
    vpalignr           xm2, xm0, xm4, 15
    vpsubb             xm2, xm0, xm2
    vmovdqu         [dstq], xm2
    add           row_srcq, 16
    add               dstq, 16
    sub               remq, 16
    jmp .check16_cont
.loop_s:
    movzx            tmp0d, byte [row_srcq]
    mov              tmp1d, tmp0d
    sub              tmp0d, prevd
    mov             [dstq], tmp0b
    mov              prevd, tmp1d
    inc           row_srcq
    inc               dstq
    dec               remq
    jnz .loop_s
.next_row:
    add               srcq, strideq
    dec            heightd
    jnz .row_loop
.done:
    RET
%endif
