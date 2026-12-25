;******************************************************************************
;* x86-optimized functions for the CFHD encoder
;* Copyright (c) 2021 Paul B Mahol
;* Copyright (c) 2026 Deckard Player contributors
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

%if ARCH_X86_64

SECTION_RODATA 64

pw_p1_n1:   times 16 dw  1, -1
pw_p5_n11:  times 16 dw  5, -11
pw_p11_n5:  times 16 dw 11, -5
pd_4:       times 16 dd  4
pw_1_enc:   times 32 dw  1
pw_4_enc:   times 32 dw  4
pw_n4:      times 32 dw -4
pw_n1:      times 32 dw -1
pw_n32767:  times 32 dw -32767
pw_n1024:   times 32 dw -1024
pw_p1023:   times 32 dw  1023

%if HAVE_AVX512_EXTERNAL
k1_mask_tab:
    dd 0x00000000, 0x00000001, 0x00000003, 0x00000007
    dd 0x0000000F, 0x0000001F, 0x0000003F, 0x0000007F
    dd 0x000000FF, 0x000001FF, 0x000003FF, 0x000007FF
    dd 0x00000FFF, 0x00001FFF, 0x00003FFF, 0x00007FFF
    dd 0x0000FFFF, 0x0001FFFF, 0x0003FFFF, 0x0007FFFF
    dd 0x000FFFFF, 0x001FFFFF, 0x003FFFFF, 0x007FFFFF
    dd 0x00FFFFFF, 0x01FFFFFF, 0x03FFFFFF, 0x07FFFFFF
    dd 0x0FFFFFFF, 0x1FFFFFFF, 0x3FFFFFFF, 0x7FFFFFFF
    dd 0xFFFFFFFF
%endif

SECTION .text

; Scalar clip signed 32-bit %1 to int16_t [-32768, 32767] using scratch %2
%macro SCALAR_CLIP16 2
    mov            %2, 32767
    cmp            %1, %2
    cmovg          %1, %2
    mov            %2, -32768
    cmp            %1, %2
    cmovl          %1, %2
%endmacro

; Exact C truncating / 4 on signed int16_t register %1 using scratch %2
%macro DIV4_VEC 2
    mova           %2, %1
    psraw          %2, 15
    psrlw          %2, 14
    paddw          %1, %2
    psraw          %1, 2
%endmacro

; Scalar exact C truncating / 4 on 32-bit signed %1 (containing int16_t) using scratch %2
%macro DIV4_SCALAR 2
    mov            %2, %1
    sar            %2, 31
    and            %2, 3
    add            %1, %2
    sar            %1, 2
%endmacro

;==============================================================================
; Horizontal encode filter (SSE2 / AVX2 / AVX-512)
; void ff_cfhdenc_horiz_filter(const int16_t *input, int16_t *low, int16_t *high,
;                              ptrdiff_t in_stride, ptrdiff_t low_stride,
;                              ptrdiff_t high_stride, int width, int height)
;==============================================================================

%macro HORIZ_ENC_VEC_SSE2_AVX2 0
    movu           m0, [inputq + xq * 2]
    movu           m1, [inputq + xq * 2 + mmsize]

    pmaddwd        m4, m0, m8       ; S_curr lo
    pmaddwd        m5, m1, m8       ; S_curr hi
    packssdw       m4, m4, m5
%if mmsize == 32
    vpermq         m4, m4, 0xD8
%endif
    movu   [lowq + xq], m4

    movu           m2, [inputq + xq * 2 - 4]
    movu           m3, [inputq + xq * 2 - 4 + mmsize]
    pmaddwd        m2, m9           ; -S_prev lo
    pmaddwd        m3, m9           ; -S_prev hi

    movu           m4, [inputq + xq * 2 + 4]
    movu           m5, [inputq + xq * 2 + 4 + mmsize]
    pmaddwd        m4, m8           ; +S_next lo
    pmaddwd        m5, m8           ; +S_next hi

    paddd          m2, m4
    paddd          m3, m5
    paddd          m2, m7           ; +4
    paddd          m3, m7
    psrad          m2, 3
    psrad          m3, 3

    pmaddwd        m0, m10          ; D_curr lo
    pmaddwd        m1, m10          ; D_curr hi
    paddd          m2, m0
    paddd          m3, m1
    packssdw       m2, m2, m3
%if mmsize == 32
    vpermq         m2, m2, 0xD8
%endif
    movu  [highq + xq], m2
%endmacro

%macro HORIZ_ENC_VEC_ZMM16 2
; %1 = byte offset in low/high, %2 = byte offset in input (= 2 * %1)
    vmovdqu16      m0, [inputq + xq * 2 + %2]
    vpmaddwd       m1, m0, m8
    vpmovsdw  [lowq + xq + %1], m1

    vmovdqu16      m2, [inputq + xq * 2 + %2 - 4]
    vmovdqu16      m3, [inputq + xq * 2 + %2 + 4]
    vpmaddwd       m2, m2, m9
    vpmaddwd       m3, m3, m8
    vpaddd         m2, m2, m3
    vpaddd         m2, m2, m7
    vpsrad         m2, m2, 3
    vpmaddwd       m0, m0, m10
    vpaddd         m2, m2, m0
    vpmovsdw [highq + xq + %1], m2
%endmacro

%macro CFHDENC_HORIZ_FILTER 0
cglobal cfhdenc_horiz_filter, 8, 14, 11, input, low, high, istride, lstride, hstride, width, height, x, endx, lim, t1, t2, t3
    add      istrideq, istrideq
    add      lstrideq, lstrideq
    add      hstrideq, hstrideq
    movsxd     widthq, widthd       ; low/high width in bytes = width; input bytes = width*2

    lea         endxq, [widthq - 2]
%if mmsize == 64
    lea          limq, [endxq - 32] ; 16 outputs = 32 bytes per ZMM
%else
    lea          limq, [endxq - mmsize]
%endif

    mova           m7, [pd_4]
    mova           m8, [pw_1_enc]
    mova           m9, [pw_n1]
    mova          m10, [pw_p1_n1]

.looph:
    ; Left edge k = 0
    movsx         t1d, word [inputq]
    movsx         t2d, word [inputq + 2]
    lea           t3d, [t1d + t2d]
    SCALAR_CLIP16 t3d, xd
    mov   word [lowq], t3w

    imul          t1d, 5
    imul          t2d, -11
    add           t1d, t2d
    movsx         t2d, word [inputq + 4]
    movsx         t3d, word [inputq + 6]
    add           t2d, t3d
    shl           t2d, 2
    add           t1d, t2d
    movsx         t2d, word [inputq + 8]
    movsx         t3d, word [inputq + 10]
    sub           t1d, t2d
    sub           t1d, t3d
    add           t1d, 4
    sar           t1d, 3
    SCALAR_CLIP16 t1d, xd
    mov  word [highq], t1w

    mov            xq, 2
%if mmsize == 64
    lea           t1q, [endxq - 64]
    cmp            xq, t1q
    jg .chk16
.loop32:
    HORIZ_ENC_VEC_ZMM16  0,  0
    HORIZ_ENC_VEC_ZMM16 32, 64
    add            xq, 64
    cmp            xq, t1q
    jle .loop32
.chk16:
    cmp            xq, limq
    jg .tail
    HORIZ_ENC_VEC_ZMM16  0,  0
    add            xq, 32
%else
    cmp            xq, limq
    jg .tail
.loopw:
    HORIZ_ENC_VEC_SSE2_AVX2
    add            xq, mmsize
    cmp            xq, limq
    jle .loopw
%endif

.tail:
    cmp            xq, endxq
    jge .right_edge
    cmp          limq, 2
    jl .scalar_loop
    mov            xq, limq
%if mmsize == 64
    HORIZ_ENC_VEC_ZMM16  0,  0
%else
    HORIZ_ENC_VEC_SSE2_AVX2
%endif
    jmp .right_edge

.scalar_loop:
    movsx         t1d, word [inputq + xq * 2]
    movsx         t2d, word [inputq + xq * 2 + 2]
    lea           t3d, [t1d + t2d]
    sub           t1d, t2d          ; D = in[i] - in[i+1]
    SCALAR_CLIP16 t3d, t2d
    mov  word [lowq + xq], t3w

    movsx         t2d, word [inputq + xq * 2 + 4]
    movsx         t3d, word [inputq + xq * 2 + 6]
    add           t2d, t3d
    movsx         t3d, word [inputq + xq * 2 - 4]
    sub           t2d, t3d
    movsx         t3d, word [inputq + xq * 2 - 2]
    sub           t2d, t3d
    add           t2d, 4
    sar           t2d, 3
    add           t1d, t2d
    SCALAR_CLIP16 t1d, t2d
    mov word [highq + xq], t1w

    add            xq, 2
    cmp            xq, endxq
    jl .scalar_loop

.right_edge:
    movsx         t1d, word [inputq + widthq * 2 - 4]
    movsx         t2d, word [inputq + widthq * 2 - 2]
    lea           t3d, [t1d + t2d]
    SCALAR_CLIP16 t3d, xd
    mov word [lowq + widthq - 2], t3w

    imul          t1d, 11
    imul          t2d, -5
    add           t1d, t2d
    movsx         t2d, word [inputq + widthq * 2 - 6]
    movsx         t3d, word [inputq + widthq * 2 - 8]
    add           t2d, t3d
    shl           t2d, 2
    sub           t1d, t2d
    movsx         t2d, word [inputq + widthq * 2 - 10]
    movsx         t3d, word [inputq + widthq * 2 - 12]
    add           t1d, t2d
    add           t1d, t3d
    add           t1d, 4
    sar           t1d, 3
    SCALAR_CLIP16 t1d, xd
    mov word [highq + widthq - 2], t1w

    add        inputq, istrideq
    add          lowq, lstrideq
    add         highq, hstrideq
    dec       heightd
    jg .looph
    RET
%endmacro

;==============================================================================
; Row-band 2-row sliding-window vertical encode filter (plain & fused div4)
;==============================================================================

; Edge row vector kernel (%1 = 0 top, 1 bottom; %2 = div4; %3 = masked ZMM)
%macro VERT_ENC_EDGE_VEC 3
    mov          inpq, inputq
    add          inpq, xq
%if %3
    vmovdqu16 m0{k1}{z}, [inpq]
    add          inpq, istrideq
    vmovdqu16 m1{k1}{z}, [inpq]
    add          inpq, istrideq
    vmovdqu16 m2{k1}{z}, [inpq]
    add          inpq, istrideq
    vmovdqu16 m3{k1}{z}, [inpq]
    add          inpq, istrideq
    vmovdqu16 m4{k1}{z}, [inpq]
    add          inpq, istrideq
    vmovdqu16 m5{k1}{z}, [inpq]
%else
    movu           m0, [inpq]
    add          inpq, istrideq
    movu           m1, [inpq]
    add          inpq, istrideq
    movu           m2, [inpq]
    add          inpq, istrideq
    movu           m3, [inpq]
    add          inpq, istrideq
    movu           m4, [inpq]
    add          inpq, istrideq
    movu           m5, [inpq]
%endif

%if %1 == 0
    ; low = clip16(r0 + r1)
    paddsw        m10, m0, m1
%else
    ; low = clip16(r4 + r5)
    paddsw        m10, m4, m5
%endif
%if %2
    DIV4_VEC      m10, m11
%endif
%if %3
    vmovdqu16 [lowq + xq]{k1}, m10
%else
    movu      [lowq + xq],     m10
%endif

    punpcklwd      m6, m0, m1
    punpckhwd      m7, m0, m1
    punpcklwd      m8, m2, m3
    punpckhwd      m9, m2, m3
    punpcklwd     m10, m4, m5
    punpckhwd     m11, m4, m5

%if %1 == 0
    pmaddwd        m6, [pw_p5_n11]
    pmaddwd        m7, [pw_p5_n11]
    pmaddwd        m8, [pw_4_enc]
    pmaddwd        m9, [pw_4_enc]
    pmaddwd       m10, [pw_n1]
    pmaddwd       m11, [pw_n1]
%else
    pmaddwd        m6, m13          ; pw_1_enc
    pmaddwd        m7, m13
    pmaddwd        m8, [pw_n4]
    pmaddwd        m9, [pw_n4]
    pmaddwd       m10, [pw_p11_n5]
    pmaddwd       m11, [pw_p11_n5]
%endif
    paddd          m6, m8
    paddd          m7, m9
    paddd          m6, m10
    paddd          m7, m11
    paddd          m6, m12          ; pd_4
    paddd          m7, m12
    psrad          m6, 3
    psrad          m7, 3
    packssdw       m6, m6, m7
%if %3
    vmovdqu16 [highq + xq]{k1}, m6
%else
    movu      [highq + xq],     m6
%endif
%endmacro

; 2-row sliding-window strip down `bandhq` interior rows at column offset `xq`
; %1 = div4 (0/1), %2 = masked ZMM (0/1), %3 = unique label suffix
%macro VERT_ENC_SLIDE_COL 3
    ; Prime S_prev (rows -2, -1) and S_curr, D_curr (rows 0, 1)
    mov          inpq, inputq
    add          inpq, xq
    sub          inpq, istrideq
    sub          inpq, istrideq
%if %2
    vmovdqu16 m10{k1}{z}, [inpq]
    add          inpq, istrideq
    vmovdqu16 m11{k1}{z}, [inpq]
%else
    movu          m10, [inpq]
    add          inpq, istrideq
    movu          m11, [inpq]
%endif
    punpcklwd      m0, m10, m11
    punpckhwd      m1, m10, m11
    pmaddwd        m0, m13          ; S_prev_lo
    pmaddwd        m1, m13          ; S_prev_hi

    add          inpq, istrideq
%if %2
    vmovdqu16 m10{k1}{z}, [inpq]
    add          inpq, istrideq
    vmovdqu16 m11{k1}{z}, [inpq]
%else
    movu          m10, [inpq]
    add          inpq, istrideq
    movu          m11, [inpq]
%endif
    punpcklwd      m6, m10, m11
    punpckhwd      m7, m10, m11
    pmaddwd        m2, m6, m13      ; S_curr_lo
    pmaddwd        m3, m7, m13      ; S_curr_hi
    pmaddwd        m4, m6, m14      ; D_curr_lo
    pmaddwd        m5, m7, m14      ; D_curr_hi

    add          inpq, istrideq     ; inpq now points to row +2 (r_next0)
    lea         lowpq, [lowq  + xq]
    lea        highpq, [highq + xq]
    mov          cntd, bandhd

.slide_%3:
    ; Emit low = clip16(S_curr) [/ 4]
    packssdw      m10, m2, m3
%if %1
    DIV4_VEC      m10, m11
%endif
%if %2
    vmovdqu16 [lowpq]{k1}, m10
%else
    movu      [lowpq],     m10
%endif

    ; Load ONLY 2 new rows (r_next0, r_next1)
%if %2
    vmovdqu16 m10{k1}{z}, [inpq]
    vmovdqu16 m11{k1}{z}, [inpq + istrideq]
%else
    movu          m10, [inpq]
    movu          m11, [inpq + istrideq]
%endif
    punpcklwd      m6, m10, m11
    punpckhwd      m7, m10, m11
    pmaddwd        m8, m6, m13      ; S_next_lo
    pmaddwd        m9, m7, m13      ; S_next_hi

    ; high = clip16(((S_next - S_prev + 4) >> 3) + D_curr)
    psubd         m10, m8, m0
    psubd         m11, m9, m1
    paddd         m10, m12
    paddd         m11, m12
    psrad         m10, 3
    psrad         m11, 3
    paddd         m10, m4
    paddd         m11, m5
    packssdw      m10, m10, m11
%if %2
    vmovdqu16 [highpq]{k1}, m10
%else
    movu      [highpq],     m10
%endif

    ; Rotate window: S_prev = S_curr, S_curr = S_next, D_curr = D_next
    mova           m0, m2
    mova           m1, m3
    mova           m2, m8
    mova           m3, m9
    pmaddwd        m4, m6, m14
    pmaddwd        m5, m7, m14

    lea          inpq, [inpq + istrideq * 2]
    add         lowpq, lstrideq
    add        highpq, hstrideq
    dec          cntd
    jg .slide_%3
%endmacro

; Scalar edge fallback for tiny widths (< mmsize/2)
; %1 = 0 top, 1 bottom; %2 = div4; %3 = label suffix
%macro VERT_ENC_EDGE_SCALAR 3
.es_%3:
    mov          inpq, inputq
    add          inpq, xq
    movsx       lowpd, word [inpq]                  ; r0
    add          inpq, istrideq
    movsx      highpd, word [inpq]                  ; r1
    add          inpq, istrideq
    movsx        cntd, word [inpq]                  ; r2
    add          inpq, istrideq
    movsx      bandhd, word [inpq]                  ; r3
    add          inpq, istrideq
    push           xq
    movsx          xd, word [inpq]                  ; r4
    add          inpq, istrideq
    movsx        inpd, word [inpq]                  ; r5
%if %1 == 0
    ; low = clip16(r0 + r1)
    push           xq                               ; save r4
    push         cntq                               ; save r2
    lea          cntd, [lowpd + highpd]
    SCALAR_CLIP16 cntd, limd
%if %2
    DIV4_SCALAR  cntd, limd
%endif
    mov            xq, [rsp + 16]                   ; original xq
    mov  word [lowq + xq], cntw
    pop          cntq                               ; restore r2
    pop            xq                               ; restore r4
    ; high = clip16((5*r0 - 11*r1 + 4*(r2+r3) - r4 - r5 + 4) >> 3)
    imul        lowpd, 5
    imul       highpd, -11
    add         lowpd, highpd
    add          cntd, bandhd
    shl          cntd, 2
    add         lowpd, cntd
    sub         lowpd, xd
    sub         lowpd, inpd
    add         lowpd, 4
    sar         lowpd, 3
    SCALAR_CLIP16 lowpd, limd
    pop            xq
    mov word [highq + xq], lowpw
%else
    ; low = clip16(r4 + r5)
    push           xq                               ; save r4
    push         cntq                               ; save r2
    lea          cntd, [xd + inpd]
    SCALAR_CLIP16 cntd, limd
%if %2
    DIV4_SCALAR  cntd, limd
%endif
    mov            xq, [rsp + 16]                   ; original xq
    mov  word [lowq + xq], cntw
    pop          cntq                               ; restore r2
    pop            xq                               ; restore r4
    ; high = clip16((11*r4 - 5*r5 - 4*(r2+r3) + r0 + r1 + 4) >> 3)
    imul           xd, 11
    imul         inpd, -5
    add            xd, inpd
    add          cntd, bandhd
    shl          cntd, 2
    sub            xd, cntd
    add            xd, lowpd
    add            xd, highpd
    add            xd, 4
    sar            xd, 3
    SCALAR_CLIP16  xd, limd
    mov         lowpd, xd
    pop            xq
    mov word [highq + xq], lowpw
%endif
    lea          limq, [widthq - mmsize]
    add            xq, 2
    cmp            xq, widthq
    jl .es_%3
%endmacro

%macro CFHDENC_VERT_FILTER 1
; %1 = 0 (plain), 1 (div4)
%if %1
cglobal cfhdenc_vert_filter_div4, 8, 15, 15, input, low, high, istride, lstride, hstride, width, height, x, inp, lowp, highp, cnt, lim, bandh
%else
cglobal cfhdenc_vert_filter,      8, 15, 15, input, low, high, istride, lstride, hstride, width, height, x, inp, lowp, highp, cnt, lim, bandh
%endif
    add      istrideq, istrideq
    add      lstrideq, lstrideq
    add      hstrideq, hstrideq
    movsxd     widthq, widthd
    add        widthq, widthq       ; width * 2 bytes

    lea          limq, [widthq - mmsize]
%if mmsize == 64
    mov          cntd, widthd
    shr          cntd, 1
    and          cntd, 31
    lea          inpq, [k1_mask_tab]
    kmovd          k1, [inpq + cntq * 4]
%endif

    mova          m12, [pd_4]
    mova          m13, [pw_1_enc]
    mova          m14, [pw_p1_n1]

    ; Phase 1: Top row (k = 0)
    xor            xq, xq
    cmp            xq, limq
    jg .top_tail
.top_loop:
    VERT_ENC_EDGE_VEC 0, %1, 0
    add            xq, mmsize
    cmp            xq, limq
    jle .top_loop
.top_tail:
    cmp            xq, widthq
    jge .top_done
%if mmsize == 64
    VERT_ENC_EDGE_VEC 0, %1, 1
%else
    test         limq, limq
    js .top_scalar
    mov            xq, limq
    VERT_ENC_EDGE_VEC 0, %1, 0
    jmp .top_done
.top_scalar:
    VERT_ENC_EDGE_SCALAR 0, %1, top
%endif
.top_done:

    ; Phase 2: Interior rows (k = 1 .. out_h - 2) in row-bands of 16 output rows
    lea        inputq, [inputq + istrideq * 2]
    add          lowq, lstrideq
    add         highq, hstrideq
    shr       heightd, 1
    sub       heightd, 2
    jle .bottom_phase

.band_loop:
    mov        bandhd, 16
    cmp       heightd, bandhd
    cmovl      bandhd, heightd

    xor            xq, xq
    cmp            xq, limq
    jg .band_tail
.band_x_loop:
    VERT_ENC_SLIDE_COL %1, 0, main
    add            xq, mmsize
    cmp            xq, limq
    jle .band_x_loop

.band_tail:
    cmp            xq, widthq
    jge .band_next
%if mmsize == 64
    VERT_ENC_SLIDE_COL %1, 1, mask
%else
    test         limq, limq
    js .band_scalar
    mov            xq, limq
    VERT_ENC_SLIDE_COL %1, 0, ovlp
    jmp .band_next
.band_scalar:
    ; Tiny-width (< mmsize/2) scalar column slide for `bandhd` rows
    mov          inpq, inputq
    add          inpq, xq
    lea         lowpq, [lowq  + xq]
    lea        highpq, [highq + xq]
    mov          cntd, bandhd
    push           xq
.bs_row:
    ; S_prev = in[-2] + in[-1], S_curr = in[0] + in[1], D_curr = in[0] - in[1], S_next = in[2] + in[3]
    mov           xq, inpq
    sub           xq, istrideq
    sub           xq, istrideq
    movsx       limd, word [xq]
    movsx        xd,  word [xq + istrideq]
    add         limd, xd            ; S_prev
    ; S_next
    lea           xq, [inpq + istrideq * 2]
    push        limq
    movsx       limd, word [xq]
    movsx        xd,  word [xq + istrideq]
    add         limd, xd            ; S_next
    pop           xq                ; S_prev
    sub         limd, xd            ; S_next - S_prev
    add         limd, 4
    sar         limd, 3             ; pred = (S_next - S_prev + 4) >> 3
    ; in[0], in[1]
    movsx         xd, word [inpq]
    push        limq
    movsx       limd, word [inpq + istrideq]
    ; low = clip16(in[0] + in[1])
    push          xq
    add           xd, limd
    SCALAR_CLIP16 xd, limd
%if %1
    DIV4_SCALAR   xd, limd
%endif
    mov  word [lowpq], xw
    pop           xq                ; in[0]
    movsx       limd, word [inpq + istrideq] ; in[1]
    sub           xd, limd          ; D_curr = in[0] - in[1]
    pop         limq                ; pred
    add           xd, limd          ; high = pred + D_curr
    SCALAR_CLIP16 xd, limd
    mov word [highpq], xw

    lea          inpq, [inpq + istrideq * 2]
    add         lowpq, lstrideq
    add        highpq, hstrideq
    dec          cntd
    jg .bs_row
    pop            xq
    lea          limq, [widthq - mmsize]
    add            xq, 2
    cmp            xq, widthq
    jl .band_scalar
%endif

.band_next:
    ; Advance band base pointers by bandhq rows
    mov          inpq, istrideq
    imul         inpq, bandhq
    lea        inputq, [inputq + inpq * 2]
    mov         lowpq, lstrideq
    imul        lowpq, bandhq
    add          lowq, lowpq
    mov        highpq, hstrideq
    imul       highpq, bandhq
    add         highq, highpq
    sub       heightd, bandhd
    jg .band_loop

.bottom_phase:
    ; Phase 3: Bottom row (k = out_h - 1); inputq currently at height - 2 -> rewind 4 rows to height - 6
    lea          inpq, [istrideq * 4]
    sub        inputq, inpq

    xor            xq, xq
    cmp            xq, limq
    jg .bot_tail
.bot_loop:
    VERT_ENC_EDGE_VEC 1, %1, 0
    add            xq, mmsize
    cmp            xq, limq
    jle .bot_loop
.bot_tail:
    cmp            xq, widthq
    jge .bot_done
%if mmsize == 64
    VERT_ENC_EDGE_VEC 1, %1, 1
%else
    test         limq, limq
    js .bot_scalar
    mov            xq, limq
    VERT_ENC_EDGE_VEC 1, %1, 0
    jmp .bot_done
.bot_scalar:
    VERT_ENC_EDGE_SCALAR 1, %1, bot
%endif
.bot_done:
    RET
%endmacro

;==============================================================================
; Fused SIMD quantize_band (SSSE3 / AVX2 / AVX-512)
; void ff_cfhdenc_quantize_band(int16_t *input, int width, ptrdiff_t a_width,
;                               int height, unsigned quantization)
; Exact match to: av_clip_intp2((x * factor + 16384 * FFSIGN(x)) / 32768, 10)
;==============================================================================

%macro QUANTIZE_VEC 1
; %1 = 0 (full), 1 (AVX-512 {k1} masked)
%if %1
    vmovdqu16 m0{k1}{z}, [inputq + xq]
%else
    movu           m0, [inputq + xq]
%endif
    pmaxsw         m0, m3           ; clamp -32768 -> -32767
    pabsw          m1, m0           ; |x| in [0..32767]
    pmulhrsw       m1, m2           ; (|x| * factor + 16384) >> 15
%if mmsize == 64
    vpcmpw         k2, m0, m6, 1    ; k2 = (x < 0)
    vpsubw     m1{k2}, m6, m1       ; negate where x < 0
%else
    psignw         m1, m0           ; restore sign
%endif
    pmaxsw         m1, m4           ; clip >= -1024
    pminsw         m1, m5           ; clip <= +1023
%if %1
    vmovdqu16 [inputq + xq]{k1}, m1
%else
    movu      [inputq + xq],     m1
%endif
%endmacro

%macro CFHDENC_QUANTIZE_BAND 0
cglobal cfhdenc_quantize_band, 5, 10, 7, input, width, stride, height, quant, x, lim, t1, t2, t3
    ; Safe 32768 / quant preserving width/stride on BOTH Win64 and Unix64!
    ; r7(t1), r8(t2), r9(t3) are NEVER rax or rdx on either ABI.
    mov           t1q, strideq
    mov           t2d, quantd
    mov           t3d, widthd
    mov           eax, 32768
    xor           edx, edx
    div           t2d               ; eax = factor
    mov           t2d, eax          ; t2d = factor
    movsxd     widthq, t3d
    mov       strideq, t1q

    movd          xm2, t2d
%if mmsize == 64
    vpbroadcastw   m2, xm2
%elif mmsize == 32
    vpbroadcastw   m2, xm2
%else
    pshuflw       xm2, xm2, 0
    punpcklqdq    xm2, xm2
%endif

    add        widthq, widthq       ; width * 2 bytes
    add       strideq, strideq      ; stride * 2 bytes
    lea          limq, [widthq - mmsize]

%if mmsize == 64
    mov           t1d, t3d
    and           t1d, 31
    lea           t3q, [k1_mask_tab]
    kmovd          k1, [t3q + t1q * 4]
    vpxord         m6, m6, m6
%endif

    mova           m3, [pw_n32767]
    mova           m4, [pw_n1024]
    mova           m5, [pw_p1023]

.row_loop:
    xor            xq, xq
    cmp            xq, limq
    jg .tail
.loop:
    QUANTIZE_VEC 0
    add            xq, mmsize
    cmp            xq, limq
    jle .loop

.tail:
    cmp            xq, widthq
    jge .row_next
%if mmsize == 64
    QUANTIZE_VEC 1
%else
%if mmsize == 32
    ; Optional non-overlapping 8-pixel XMM step
    lea           t1q, [xq + 16]
    cmp           t1q, widthq
    jg .scalar_tail
    vmovdqu       xm0, [inputq + xq]
    vpmaxsw       xm0, xm0, xm3
    vpabsw        xm1, xm0
    vpmulhrsw     xm1, xm1, xm2
    vpsignw       xm1, xm1, xm0
    vpmaxsw       xm1, xm1, xm4
    vpminsw       xm1, xm1, xm5
    vmovdqu [inputq + xq], xm1
    add            xq, 16
    cmp            xq, widthq
    jge .row_next
%endif
.scalar_tail:
    ; Exact scalar fallback for remaining 1..7 elements (in-place, NO overlap!)
    movsx         t1d, word [inputq + xq]
    mov           t3d, t1d
    sar           t3d, 31           ; -1 if x < 0, 0 if x >= 0
    xor           t1d, t3d
    sub           t1d, t3d          ; |x| (works even for -32768 -> +32768!)
    imul          t1d, t2d          ; |x| * factor
    add           t1d, 16384
    sar           t1d, 15           ; q = (|x| * factor + 16384) >> 15
    xor           t1d, t3d
    sub           t1d, t3d          ; restore sign
    mov           t3d, -1024
    cmp           t1d, t3d
    cmovl         t1d, t3d
    mov           t3d, 1023
    cmp           t1d, t3d
    cmovg         t1d, t3d
    mov  word [inputq + xq], t1w
    add            xq, 2
    cmp            xq, widthq
    jl .scalar_tail
%endif

.row_next:
    add        inputq, strideq
    dec       heightd
    jg .row_loop
    RET
%endmacro

;==============================================================================
; SIMD nonzero_mask (SSE2 / AVX2 / AVX-512)
; void ff_cfhdenc_nonzero_mask(const int16_t *src, uint64_t *mask, int width)
; Sets bit j of mask[j>>6] iff src[j] != 0 for 0 <= j < width, 0 for >= width
;==============================================================================

INIT_XMM sse2
cglobal cfhdenc_nonzero_mask, 3, 6, 5, src, mask, width, t1, t2, bit
    pxor           m4, m4
    cmp        widthd, 64
    jl .tail
.loop64:
    movu           m0, [srcq +  0]
    movu           m1, [srcq + 16]
    movu           m2, [srcq + 32]
    movu           m3, [srcq + 48]
    pcmpeqw        m0, m4
    pcmpeqw        m1, m4
    pcmpeqw        m2, m4
    pcmpeqw        m3, m4
    packsswb       m0, m1
    packsswb       m2, m3
    pmovmskb      t1d, m0
    pmovmskb      t2d, m2
    shl           t2d, 16
    or            t1d, t2d
    not           t1d
    mov  dword [maskq], t1d

    movu           m0, [srcq +  64]
    movu           m1, [srcq +  80]
    movu           m2, [srcq +  96]
    movu           m3, [srcq + 112]
    pcmpeqw        m0, m4
    pcmpeqw        m1, m4
    pcmpeqw        m2, m4
    pcmpeqw        m3, m4
    packsswb       m0, m1
    packsswb       m2, m3
    pmovmskb      t1d, m0
    pmovmskb      t2d, m2
    shl           t2d, 16
    or            t1d, t2d
    not           t1d
    mov  dword [maskq + 4], t1d

    add          srcq, 128
    add         maskq, 8
    sub        widthd, 64
    cmp        widthd, 64
    jge .loop64

.tail:
    test       widthd, widthd
    jle .done
    xor           t1q, t1q          ; accumulated 64-bit mask
    mov          bitq, 1
.tail_loop:
    cmp   word [srcq], 0
    je .tail_zero
    or            t1q, bitq
.tail_zero:
    add          bitq, bitq
    add          srcq, 2
    dec        widthd
    jg .tail_loop
    mov       [maskq], t1q
.done:
    RET

INIT_XMM sse2
CFHDENC_HORIZ_FILTER
CFHDENC_VERT_FILTER 0
CFHDENC_VERT_FILTER 1

INIT_XMM ssse3
CFHDENC_QUANTIZE_BAND

%if HAVE_AVX2_EXTERNAL
INIT_YMM avx2
cglobal cfhdenc_nonzero_mask, 3, 6, 5, src, mask, width, t1, t2, bit
    vpxor          m4, m4, m4
    cmp        widthd, 64
    jl .tail
.loop64:
    vmovdqu        m0, [srcq +  0]
    vmovdqu        m1, [srcq + 32]
    vmovdqu        m2, [srcq + 64]
    vmovdqu        m3, [srcq + 96]
    vpcmpeqw       m0, m0, m4
    vpcmpeqw       m1, m1, m4
    vpcmpeqw       m2, m2, m4
    vpcmpeqw       m3, m3, m4
    vpacksswb      m0, m0, m1
    vpacksswb      m2, m2, m3
    vpermq         m0, m0, 0xD8
    vpermq         m2, m2, 0xD8
    vpmovmskb     t1d, m0
    vpmovmskb     t2d, m2
    not           t1d
    not           t2d
    mov  dword [maskq + 0], t1d
    mov  dword [maskq + 4], t2d

    add          srcq, 128
    add         maskq, 8
    sub        widthd, 64
    cmp        widthd, 64
    jge .loop64

.tail:
    test       widthd, widthd
    jle .done
    xor           t1q, t1q
    mov          bitq, 1
.tail_loop:
    cmp   word [srcq], 0
    je .tail_zero
    or            t1q, bitq
.tail_zero:
    add          bitq, bitq
    add          srcq, 2
    dec        widthd
    jg .tail_loop
    mov       [maskq], t1q
.done:
    RET

CFHDENC_HORIZ_FILTER
CFHDENC_VERT_FILTER 0
CFHDENC_VERT_FILTER 1
CFHDENC_QUANTIZE_BAND
%endif

%if HAVE_AVX512_EXTERNAL
INIT_ZMM avx512
cglobal cfhdenc_nonzero_mask, 3, 5, 3, src, mask, width, t1, t2
    vpxord         m2, m2, m2
    cmp        widthd, 64
    jl .tail
.loop64:
    vmovdqu16      m0, [srcq +  0]
    vmovdqu16      m1, [srcq + 64]
    vpcmpw         k1, m0, m2, 4    ; NEQ
    vpcmpw         k2, m1, m2, 4
    kmovd  [maskq + 0], k1
    kmovd  [maskq + 4], k2
    add          srcq, 128
    add         maskq, 8
    sub        widthd, 64
    cmp        widthd, 64
    jge .loop64

.tail:
    test       widthd, widthd
    jle .done
    lea           t2q, [k1_mask_tab]
    cmp        widthd, 32
    jg .tail_hi
    movsxd        t1q, widthd
    kmovd          k3, [t2q + t1q * 4]
    vmovdqu16 m0{k3}{z}, [srcq]
    vpcmpw         k1, m0, m2, 4
    kmovd         t1d, k1           ; zero-extended to 64-bit t1q
    mov       [maskq], t1q
    RET
.tail_hi:
    vmovdqu16      m0, [srcq]
    vpcmpw         k1, m0, m2, 4
    kmovd  [maskq + 0], k1
    sub        widthd, 32
    movsxd        t1q, widthd
    kmovd          k3, [t2q + t1q * 4]
    vmovdqu16 m1{k3}{z}, [srcq + 64]
    vpcmpw         k2, m1, m2, 4
    kmovd  [maskq + 4], k2
.done:
    RET

CFHDENC_HORIZ_FILTER
CFHDENC_VERT_FILTER 0
CFHDENC_VERT_FILTER 1
CFHDENC_QUANTIZE_BAND
%endif

%endif ; ARCH_X86_64
