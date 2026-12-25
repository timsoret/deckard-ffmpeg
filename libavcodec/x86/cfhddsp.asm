;******************************************************************************
;* x86-optimized functions for the CFHD decoder
;* Copyright (c) 2020 Paul B Mahol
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

SECTION_RODATA 64

factor_p1_n1:   times 16 dw  1, -1
factor_p11_n4:  times 16 dw 11, -4
factor_p5_p4:   times 16 dw  5,  4
pd_4:           times 16 dd  4
pw_1:           times 32 dw  1
pw_0:           times 32 dw  0
pw_1023:        times 32 dw 1023
pw_4095:        times 32 dw 4095

%if ARCH_X86_64 && HAVE_AVX512_EXTERNAL
pw_interleave_lo:
    dw  0, 32,  1, 33,  2, 34,  3, 35,  4, 36,  5, 37,  6, 38,  7, 39
    dw  8, 40,  9, 41, 10, 42, 11, 43, 12, 44, 13, 45, 14, 46, 15, 47
pw_interleave_hi:
    dw 16, 48, 17, 49, 18, 50, 19, 51, 20, 52, 21, 53, 22, 54, 23, 55
    dw 24, 56, 25, 57, 26, 58, 27, 59, 28, 60, 29, 61, 30, 62, 31, 63
k1_mask_tab:
    dd 0x00000000, 0x00000001, 0x00000003, 0x00000007
    dd 0x0000000F, 0x0000001F, 0x0000003F, 0x0000007F
    dd 0x000000FF, 0x000001FF, 0x000003FF, 0x000007FF
    dd 0x00000FFF, 0x00001FFF, 0x00003FFF, 0x00007FFF
    dd 0x0000FFFF, 0x0001FFFF, 0x0003FFFF, 0x0007FFFF
    dd 0x000FFFFF, 0x001FFFFF, 0x003FFFFF, 0x007FFFFF
    dd 0x00FFFFFF, 0x01FFFFFF, 0x03FFFFFF, 0x07FFFFFF
    dd 0x0FFFFFFF, 0x1FFFFFFF, 0x3FFFFFFF, 0x7FFFFFFF
%endif

SECTION .text

%if ARCH_X86_64

; Scalar post-operation on 32-bit signed value in %1, using scratch %2
; %3 = mode: 0 (none), 2 (shl2), 1023 (clip10), 4095 (clip12)
%macro SCALAR_POSTOP 3
%if %3 == 2
    shl            %1, 2
%elif %3 == 1023 || %3 == 4095
    shl            %1, 16
    sar            %1, 16
    xor            %2, %2
    cmp            %1, %2
    cmovl          %1, %2
    mov            %2, %3
    cmp            %1, %2
    cmovg          %1, %2
%endif
%endmacro

; Vector horizontal interior core at byte offset xq (for i = xq/2 + 1 .. + mmsize/2)
; Uses m0..m7, constants m8=factor_p1_n1, m9=pw_1, m10=pd_4
; If mode == 1023/4095: m11=pw_0, m12=pw_clip
; If ZMM: m14=pw_interleave_lo, m15=pw_interleave_hi
%macro HORIZ_VEC_BODY 1
    movu           m4, [lowq + xq]
    movu           m1, [lowq + xq + 4]

    punpcklwd      m5, m4, m1
    punpckhwd      m4, m4, m1

    pmaddwd        m5, m8
    pmaddwd        m4, m8

    psubd          m6, m10, m5
    psubd          m7, m10, m4
    paddd          m5, m10
    paddd          m4, m10

    psrad          m5, 3
    psrad          m4, 3
    psrad          m6, 3
    psrad          m7, 3

    movu           m2, [lowq + xq + 2]
    movu           m3, [highq + xq + 2]

    punpcklwd      m0, m2, m3
    punpckhwd      m2, m2, m3

    pmaddwd        m1, m0, m9
    pmaddwd        m3, m2, m9
    pmaddwd        m0, m0, m8
    pmaddwd        m2, m2, m8

    paddd          m1, m5
    paddd          m3, m4
    paddd          m0, m6
    paddd          m2, m7

    psrad          m1, 1
    psrad          m3, 1
    psrad          m0, 1
    psrad          m2, 1

    packssdw       m1, m1, m3       ; m1 = even[0..N-1]
    packssdw       m0, m0, m2       ; m0 = odd [0..N-1]

%if %1 == 2
    psllw          m1, 2
    psllw          m0, 2
%elif %1 == 1023 || %1 == 4095
    pmaxsw         m1, m11
    pminsw         m1, m12
    pmaxsw         m0, m11
    pminsw         m0, m12
%endif

%if mmsize == 64
    vmovdqa64      m2, m1
    vpermt2w       m1, m14, m0
    vpermt2w       m2, m15, m0
    vmovdqu16      [outputq + xq * 2 + 4],      m1
    vmovdqu16      [outputq + xq * 2 + 64 + 4], m2
%elif mmsize == 32
    vpunpcklwd     m2, m1, m0
    vpunpckhwd     m3, m1, m0
    vperm2i128     m4, m2, m3, 0x20
    vperm2i128     m5, m2, m3, 0x31
    vmovdqu        [outputq + xq * 2 + 4],      m4
    vmovdqu        [outputq + xq * 2 + 32 + 4], m5
%else
    punpcklwd      m2, m1, m0
    punpckhwd      m1, m1, m0
    movu           [outputq + xq * 2 + 4],      m2
    movu           [outputq + xq * 2 + 16 + 4], m1
%endif
%endmacro

%macro CFHD_HORIZ_FILTER_64 1
%if %1 == 1023
cglobal cfhd_horiz_filter_clip10, 4, 9, 13 + 3 * (mmsize == 64), output, low, high, width, x, lim, t1, t2, endx
    movsxd     widthq, widthd
    add        widthq, widthq       ; width * 2 bytes
%elif %1 == 4095
cglobal cfhd_horiz_filter_clip12, 4, 9, 13 + 3 * (mmsize == 64), output, low, high, width, x, lim, t1, t2, endx
    movsxd     widthq, widthd
    add        widthq, widthq
%elif %1 == 2
cglobal cfhd_horiz_filter_shl2, 8, 13, 11 + 5 * (mmsize == 64), output, ostride, low, lstride, high, hstride, width, height, x, lim, t1, t2, endx
    shl      ostrideq, 2            ; ostride * 2 * sizeof(int16_t)
    add      lstrideq, lstrideq
    add      hstrideq, hstrideq
    movsxd     widthq, widthd
    add        widthq, widthq
%else
cglobal cfhd_horiz_filter, 8, 13, 11 + 5 * (mmsize == 64), output, ostride, low, lstride, high, hstride, width, height, x, lim, t1, t2, endx
    shl      ostrideq, 2
    add      lstrideq, lstrideq
    add      hstrideq, hstrideq
    movsxd     widthq, widthd
    add        widthq, widthq
%endif

    lea         endxq, [widthq - 4]
    lea          limq, [endxq - mmsize]

    mova           m8, [factor_p1_n1]
    mova           m9, [pw_1]
    mova          m10, [pd_4]
%if %1 == 1023 || %1 == 4095
    mova          m11, [pw_0]
    mova          m12, [pw_%1]
%endif
%if mmsize == 64
    vmovdqa64     m14, [pw_interleave_lo]
    vmovdqa64     m15, [pw_interleave_hi]
%endif

%if %1 == 0 || %1 == 2
.looph:
%endif
    ; Left edge i = 0
    movsx         t1d, word [lowq]
    movsx         t2d, word [lowq + 2]
    movsx          xd, word [lowq + 4]
    imul          t1d, 11
    shl           t2d, 2
    sub           t1d, t2d
    add           t1d, xd
    add           t1d, 4
    sar           t1d, 3
    movsx          xd, word [highq]
    add           t1d, xd
    sar           t1d, 1
    SCALAR_POSTOP t1d, t2d, %1
    mov  word [outputq], t1w

    movsx         t1d, word [lowq]
    movsx         t2d, word [lowq + 2]
    movsx          xd, word [lowq + 4]
    imul          t1d, 5
    shl           t2d, 2
    add           t1d, t2d
    sub           t1d, xd
    add           t1d, 4
    sar           t1d, 3
    movsx          xd, word [highq]
    sub           t1d, xd
    sar           t1d, 1
    SCALAR_POSTOP t1d, t2d, %1
    mov  word [outputq + 2], t1w

    xor            xq, xq
    cmp            xq, limq
    jg .tail
.loop:
    HORIZ_VEC_BODY %1
    add            xq, mmsize
    cmp            xq, limq
    jle .loop

.tail:
    cmp            xq, endxq
    jge .right_edge
    test         limq, limq
    js .scalar_loop
    mov            xq, limq
    HORIZ_VEC_BODY %1
    jmp .right_edge

.scalar_loop:
    ; Interior scalar fallback for tiny widths (< mmsize/2 + 2)
    movsx         t1d, word [lowq + xq]
    movsx         t2d, word [lowq + xq + 4]
    sub           t1d, t2d          ; d = low[i-1] - low[i+1]
    mov           t2d, 4
    sub           t2d, t1d          ; 4 - d
    add           t1d, 4            ; 4 + d
    sar           t1d, 3            ; tmp0
    sar           t2d, 3            ; tmp1
    movsx         t1d, t1w
    movsx         t2d, t2w
    push           xq
    movsx          xd, word [lowq + xq + 2]
    add           t1d, xd
    add           t2d, xd
    mov            xq, [rsp]
    movsx          xd, word [highq + xq + 2]
    add           t1d, xd
    sub           t2d, xd
    sar           t1d, 1
    sar           t2d, 1
    pop            xq
%if %1 == 2
    shl           t1d, 2
    shl           t2d, 2
%elif %1 == 1023 || %1 == 4095
    push           xq
    SCALAR_POSTOP t1d, xd, %1
    SCALAR_POSTOP t2d, xd, %1
    pop            xq
%endif
    mov  word [outputq + xq * 2 + 4], t1w
    mov  word [outputq + xq * 2 + 6], t2w
    add            xq, 2
    cmp            xq, endxq
    jl .scalar_loop

.right_edge:
    ; Right edge i = width - 1
    movsx         t1d, word [lowq + widthq - 2]
    movsx         t2d, word [lowq + widthq - 4]
    movsx          xd, word [lowq + widthq - 6]
    imul          t1d, 5
    shl           t2d, 2
    add           t1d, t2d
    sub           t1d, xd
    add           t1d, 4
    sar           t1d, 3
    movsx          xd, word [highq + widthq - 2]
    add           t1d, xd
    sar           t1d, 1
    SCALAR_POSTOP t1d, t2d, %1
    mov  word [outputq + widthq * 2 - 4], t1w

    movsx         t1d, word [lowq + widthq - 2]
    movsx         t2d, word [lowq + widthq - 4]
    movsx          xd, word [lowq + widthq - 6]
    imul          t1d, 11
    shl           t2d, 2
    sub           t1d, t2d
    add           t1d, xd
    add           t1d, 4
    sar           t1d, 3
    movsx          xd, word [highq + widthq - 2]
    sub           t1d, xd
    sar           t1d, 1
    SCALAR_POSTOP t1d, t2d, %1
    mov  word [outputq + widthq * 2 - 2], t1w

%if %1 == 0 || %1 == 2
    add          lowq, lstrideq
    add         highq, hstrideq
    add       outputq, ostrideq
    dec       heightd
    jg .looph
%endif
    RET
%endmacro

; Vector vertical edge row body (top: %1 == 0, bottom: %1 == 1)
; %2 = masked (0 = full, 1 = AVX-512 {k1})
; lowq = r_edge (row 0 or h-1), lprevq = r_adj1 (row 1 or h-2), lnextq = r_adj2 (row 2 or h-3)
; Constants: m10=pd_4, m11=factor_p11_n4, m12=factor_p5_p4, m13=pw_0
%macro VERT_EDGE_VEC 2
%if %2
    vmovdqu16  m0{k1}{z}, [lowq   + xq]
    vmovdqu16  m1{k1}{z}, [lprevq + xq]
    vmovdqu16  m2{k1}{z}, [lnextq + xq]
    vmovdqu16  m3{k1}{z}, [highq  + xq]
%else
    movu           m0, [lowq   + xq]
    movu           m1, [lprevq + xq]
    movu           m2, [lnextq + xq]
    movu           m3, [highq  + xq]
%endif
    punpcklwd      m4, m0, m1
    punpckhwd      m5, m0, m1

    pmaddwd        m6, m4, m11      ; (11*r0 - 4*r1)_lo
    pmaddwd        m7, m5, m11      ; (11*r0 - 4*r1)_hi
    pmaddwd        m4, m4, m12      ; ( 5*r0 + 4*r1)_lo
    pmaddwd        m5, m5, m12      ; ( 5*r0 + 4*r1)_hi

    punpcklwd      m0, m13, m2
    punpckhwd      m1, m13, m2
    psrad          m0, 16           ; r2_lo
    psrad          m1, 16           ; r2_hi

    paddd          m6, m0           ; 11*r0 - 4*r1 + r2
    paddd          m7, m1
    psubd          m4, m0           ;  5*r0 + 4*r1 - r2
    psubd          m5, m1

    paddd          m6, m10          ; + 4
    paddd          m7, m10
    paddd          m4, m10
    paddd          m5, m10

    psrad          m6, 3            ; tmp_11_lo
    psrad          m7, 3            ; tmp_11_hi
    psrad          m4, 3            ; tmp_5_lo
    psrad          m5, 3            ; tmp_5_hi

    punpcklwd      m0, m13, m3
    punpckhwd      m1, m13, m3
    psrad          m0, 16           ; high_lo
    psrad          m1, 16           ; high_hi

%if %1 == 0
    ; Top: out0 = (tmp_11 + high) >> 1, out1 = (tmp_5 - high) >> 1
    paddd          m6, m0
    paddd          m7, m1
    psubd          m4, m0
    psubd          m5, m1
    psrad          m6, 1
    psrad          m7, 1
    psrad          m4, 1
    psrad          m5, 1
    packssdw       m6, m6, m7
    packssdw       m4, m4, m5
%if %2
    vmovdqu16 [outputq + xq]{k1}, m6
    vmovdqu16 [out1q   + xq]{k1}, m4
%else
    movu      [outputq + xq],     m6
    movu      [out1q   + xq],     m4
%endif
%else
    ; Bottom: out0 = (tmp_5 + high) >> 1, out1 = (tmp_11 - high) >> 1
    paddd          m4, m0
    paddd          m5, m1
    psubd          m6, m0
    psubd          m7, m1
    psrad          m4, 1
    psrad          m5, 1
    psrad          m6, 1
    psrad          m7, 1
    packssdw       m4, m4, m5
    packssdw       m6, m6, m7
%if %2
    vmovdqu16 [outputq + xq]{k1}, m4
    vmovdqu16 [out1q   + xq]{k1}, m6
%else
    movu      [outputq + xq],     m4
    movu      [out1q   + xq],     m6
%endif
%endif
%endmacro

; Vector vertical interior row body
; %1 = masked (0 = full, 1 = AVX-512 {k1})
; lprevq = low[y-1], lowq = low[y], lnextq = low[y+1], highq = high[y]
; Constants: m8=factor_p1_n1, m9=pw_1, m10=pd_4
%macro VERT_MID_VEC 1
%if %1
    vmovdqu16  m0{k1}{z}, [lprevq + xq]
    vmovdqu16  m1{k1}{z}, [lnextq + xq]
    vmovdqu16  m2{k1}{z}, [lowq   + xq]
    vmovdqu16  m3{k1}{z}, [highq  + xq]
%else
    movu           m0, [lprevq + xq]
    movu           m1, [lnextq + xq]
    movu           m2, [lowq   + xq]
    movu           m3, [highq  + xq]
%endif
    punpcklwd      m4, m0, m1
    punpckhwd      m5, m0, m1

    pmaddwd        m4, m8
    pmaddwd        m5, m8

    psubd          m6, m10, m4
    psubd          m7, m10, m5
    paddd          m4, m10
    paddd          m5, m10

    psrad          m4, 3
    psrad          m5, 3
    psrad          m6, 3
    psrad          m7, 3

    punpcklwd      m0, m2, m3
    punpckhwd      m2, m2, m3

    pmaddwd        m1, m0, m9
    pmaddwd        m3, m2, m9
    pmaddwd        m0, m0, m8
    pmaddwd        m2, m2, m8

    paddd          m1, m4
    paddd          m3, m5
    paddd          m0, m6
    paddd          m2, m7

    psrad          m1, 1
    psrad          m3, 1
    psrad          m0, 1
    psrad          m2, 1

    packssdw       m1, m1, m3
    packssdw       m0, m0, m2

%if %1
    vmovdqu16 [outputq + xq]{k1}, m1
    vmovdqu16 [out1q   + xq]{k1}, m0
%else
    movu      [outputq + xq],     m1
    movu      [out1q   + xq],     m0
%endif
%endmacro

%macro VERT_EDGE_SCALAR_LOOP 2
; %1 = 0 (top), 1 (bottom), %2 = label suffix
.edge_scalar_%2:
    movsx        t1d, word [lowq   + xq]
    movsx        t2d, word [lprevq + xq]
    push          xq
    movsx         xd, word [lnextq + xq]
    ; tmp_11 = (11*r0 - 4*r1 + r2 + 4) >> 3
    imul         t1d, 11
    shl          t2d, 2
    sub          t1d, t2d
    add          t1d, xd
    add          t1d, 4
    sar          t1d, 3
    mov           xq, [rsp]
    movsx        t2d, word [highq + xq]
%if %1 == 0
    add          t1d, t2d
    sar          t1d, 1
    mov  word [outputq + xq], t1w
%else
    sub          t1d, t2d
    sar          t1d, 1
    mov  word [out1q + xq], t1w
%endif
    movsx        t1d, word [lowq   + xq]
    movsx        t2d, word [lprevq + xq]
    movsx         xd, word [lnextq + xq]
    ; tmp_5 = (5*r0 + 4*r1 - r2 + 4) >> 3
    imul         t1d, 5
    shl          t2d, 2
    add          t1d, t2d
    sub          t1d, xd
    add          t1d, 4
    sar          t1d, 3
    mov           xq, [rsp]
    movsx        t2d, word [highq + xq]
%if %1 == 0
    sub          t1d, t2d
    sar          t1d, 1
    mov  word [out1q + xq], t1w
%else
    add          t1d, t2d
    sar          t1d, 1
    mov  word [outputq + xq], t1w
%endif
    pop           xq
    add           xq, 2
    cmp           xq, widthq
    jl .edge_scalar_%2
%endmacro

%macro CFHD_VERT_FILTER_64 0
cglobal cfhd_vert_filter, 8, 15, 14, output, ostride, low, lstride, high, hstride, width, height, x, lprev, lnext, out1, lim, t1, t2
    add      ostrideq, ostrideq
    add      lstrideq, lstrideq
    add      hstrideq, hstrideq
    movsxd     widthq, widthd
    add        widthq, widthq       ; width * 2 bytes

    lea          limq, [widthq - mmsize]
%if mmsize == 64
    mov           t1d, widthd
    shr           t1d, 1
    and           t1d, 31
    lea           t2q, [k1_mask_tab]
    kmovd          k1, [t2q + t1q * 4]
%endif

    mova           m8, [factor_p1_n1]
    mova           m9, [pw_1]
    mova          m10, [pd_4]
    mova          m11, [factor_p11_n4]
    mova          m12, [factor_p5_p4]
    pxor          m13, m13

    ; Phase 1: Top edge row (y = 0)
    lea        lprevq, [lowq   + lstrideq]
    lea        lnextq, [lprevq + lstrideq]
    lea         out1q, [outputq + ostrideq]

    xor            xq, xq
    cmp            xq, limq
    jg .top_tail
.top_loop:
    VERT_EDGE_VEC 0, 0
    add            xq, mmsize
    cmp            xq, limq
    jle .top_loop
.top_tail:
    cmp            xq, widthq
    jge .top_done
%if mmsize == 64
    VERT_EDGE_VEC 0, 1
%else
    test         limq, limq
    js .top_scalar
    mov            xq, limq
    VERT_EDGE_VEC 0, 0
    jmp .top_done
.top_scalar:
    VERT_EDGE_SCALAR_LOOP 0, top
%endif
.top_done:

    ; Advance pointers for interior rows y = 1 .. height - 2
    mov        lprevq, lowq
    add          lowq, lstrideq
    lea        lnextq, [lowq + lstrideq]
    add         highq, hstrideq
    lea       outputq, [out1q + ostrideq]
    lea         out1q, [outputq + ostrideq]

    sub       heightd, 2
    jle .bottom_phase

.mid_row_loop:
    xor            xq, xq
    cmp            xq, limq
    jg .mid_tail
.mid_loop:
    VERT_MID_VEC 0
    add            xq, mmsize
    cmp            xq, limq
    jle .mid_loop
.mid_tail:
    cmp            xq, widthq
    jge .mid_row_next
%if mmsize == 64
    VERT_MID_VEC 1
%else
    test         limq, limq
    js .mid_scalar
    mov            xq, limq
    VERT_MID_VEC 0
    jmp .mid_row_next
.mid_scalar:
    movsx         t1d, word [lprevq + xq]
    movsx         t2d, word [lnextq + xq]
    sub           t1d, t2d
    mov           t2d, 4
    sub           t2d, t1d
    add           t1d, 4
    sar           t1d, 3
    sar           t2d, 3
    movsx         t1d, t1w
    movsx         t2d, t2w
    push           xq
    movsx          xd, word [lowq + xq]
    add           t1d, xd
    add           t2d, xd
    mov            xq, [rsp]
    movsx          xd, word [highq + xq]
    add           t1d, xd
    sub           t2d, xd
    sar           t1d, 1
    sar           t2d, 1
    pop            xq
    mov  word [outputq + xq], t1w
    mov  word [out1q   + xq], t2w
    add            xq, 2
    cmp            xq, widthq
    jl .mid_scalar
%endif
.mid_row_next:
    add        lprevq, lstrideq
    add          lowq, lstrideq
    add        lnextq, lstrideq
    add         highq, hstrideq
    lea       outputq, [out1q + ostrideq]
    lea         out1q, [outputq + ostrideq]
    dec       heightd
    jg .mid_row_loop

.bottom_phase:
    ; Phase 3: Bottom edge row (y = height - 1)
    ; lowq = row h-1, lprevq = row h-2, set lnextq = row h-3
    mov        lnextq, lprevq
    sub        lnextq, lstrideq

    xor            xq, xq
    cmp            xq, limq
    jg .bot_tail
.bot_loop:
    VERT_EDGE_VEC 1, 0
    add            xq, mmsize
    cmp            xq, limq
    jle .bot_loop
.bot_tail:
    cmp            xq, widthq
    jge .bot_done
%if mmsize == 64
    VERT_EDGE_VEC 1, 1
%else
    test         limq, limq
    js .bot_scalar
    mov            xq, limq
    VERT_EDGE_VEC 1, 0
    jmp .bot_done
.bot_scalar:
    VERT_EDGE_SCALAR_LOOP 1, bot
%endif
.bot_done:
    RET

cglobal cfhd_vert_filter_mid, 8, 15, 11, output, ostride, low, lstride, high, hstride, width, height, x, lprev, lnext, out1, lim, t1, t2
    add      ostrideq, ostrideq
    add      lstrideq, lstrideq
    add      hstrideq, hstrideq
    movsxd     widthq, widthd
    add        widthq, widthq

    lea          limq, [widthq - mmsize]
%if mmsize == 64
    mov           t1d, widthd
    shr           t1d, 1
    and           t1d, 31
    lea           t2q, [k1_mask_tab]
    kmovd          k1, [t2q + t1q * 4]
%endif

    mova           m8, [factor_p1_n1]
    mova           m9, [pw_1]
    mova          m10, [pd_4]

    mov        lprevq, lowq
    sub        lprevq, lstrideq
    lea        lnextq, [lowq + lstrideq]
    lea         out1q, [outputq + ostrideq]

.row_loop:
    xor            xq, xq
    cmp            xq, limq
    jg .tail
.loop:
    VERT_MID_VEC 0
    add            xq, mmsize
    cmp            xq, limq
    jle .loop
.tail:
    cmp            xq, widthq
    jge .row_next
%if mmsize == 64
    VERT_MID_VEC 1
%else
    test         limq, limq
    js .scalar
    mov            xq, limq
    VERT_MID_VEC 0
    jmp .row_next
.scalar:
    movsx         t1d, word [lprevq + xq]
    movsx         t2d, word [lnextq + xq]
    sub           t1d, t2d
    mov           t2d, 4
    sub           t2d, t1d
    add           t1d, 4
    sar           t1d, 3
    sar           t2d, 3
    movsx         t1d, t1w
    movsx         t2d, t2w
    push           xq
    movsx          xd, word [lowq + xq]
    add           t1d, xd
    add           t2d, xd
    mov            xq, [rsp]
    movsx          xd, word [highq + xq]
    add           t1d, xd
    sub           t2d, xd
    sar           t1d, 1
    sar           t2d, 1
    pop            xq
    mov  word [outputq + xq], t1w
    mov  word [out1q   + xq], t2w
    add            xq, 2
    cmp            xq, widthq
    jl .scalar
%endif
.row_next:
    add        lprevq, lstrideq
    add          lowq, lstrideq
    add        lnextq, lstrideq
    add         highq, hstrideq
    lea       outputq, [out1q + ostrideq]
    lea         out1q, [outputq + ostrideq]
    dec       heightd
    jg .row_loop
    RET
%endmacro

INIT_XMM sse2
CFHD_HORIZ_FILTER_64 0
CFHD_HORIZ_FILTER_64 2
CFHD_HORIZ_FILTER_64 1023
CFHD_HORIZ_FILTER_64 4095
CFHD_VERT_FILTER_64

%if HAVE_AVX2_EXTERNAL
INIT_YMM avx2
CFHD_HORIZ_FILTER_64 0
CFHD_HORIZ_FILTER_64 2
CFHD_HORIZ_FILTER_64 1023
CFHD_HORIZ_FILTER_64 4095
CFHD_VERT_FILTER_64
%endif

%if HAVE_AVX512_EXTERNAL
INIT_ZMM avx512
CFHD_HORIZ_FILTER_64 0
CFHD_HORIZ_FILTER_64 2
CFHD_HORIZ_FILTER_64 1023
CFHD_HORIZ_FILTER_64 4095
CFHD_VERT_FILTER_64
%endif

%else ; !ARCH_X86_64 (x86-32 SSE2 fallback)

%macro CFHD_HORIZ_FILTER_32 1
%if %1 == 1023
cglobal cfhd_horiz_filter_clip10, 5, 6, 8, output, low, high, width, x, temp
    shl        widthd, 1
%elif %1 == 4095
cglobal cfhd_horiz_filter_clip12, 5, 6, 8, output, low, high, width, x, temp
    shl        widthd, 1
%else
cglobal cfhd_horiz_filter, 7, 7, 8, output, x, low, y, high, temp, width, height
    shl        xd, 1
    shl        yd, 1
    shl     tempd, 1
    shl    widthd, 1

    mov       xmp, xq
    mov       ymp, yq
    mov    tempmp, tempq

    mov        yd, r7m
    neg        yq

%define ostrideq xm
%define lwidthq  ym
%define hwidthq  tempm
%endif

%if %1 == 0
.looph:
%endif
    movsx          xq, word [lowq]
    imul           xq, 11
    movsx       tempq, word [lowq + 2]
    imul        tempq, -4
    add         tempq, xq
    movsx          xq, word [lowq + 4]
    add         tempq, xq
    add         tempq, 4
    sar         tempq, 3
    movsx          xq, word [highq]
    add         tempq, xq
    sar         tempq, 1
%if %1
    movd          xm0, tempd
    CLIPW          m0, [pw_0], [pw_%1]
    pextrw      tempd, xm0, 0
%endif
    mov  word [outputq], tempw

    movsx          xq, word [lowq]
    imul           xq, 5
    movsx       tempq, word [lowq + 2]
    imul        tempq, 4
    add         tempq, xq
    movsx          xq, word [lowq + 4]
    sub         tempq, xq
    add         tempq, 4
    sar         tempq, 3
    movsx          xq, word [highq]
    sub         tempq, xq
    sar         tempq, 1
%if %1
    movd          xm0, tempd
    CLIPW          m0, [pw_0], [pw_%1]
    pextrw      tempd, xm0, 0
%endif
    mov  word [outputq + 2], tempw

    mov            xq, 0
.loop:
    movu           m4, [lowq + xq]
    movu           m1, [lowq + xq + 4]
    mova           m5, m4
    punpcklwd      m4, m1
    punpckhwd      m5, m1
    mova           m2, [pd_4]
    pmaddwd        m4, [factor_p1_n1]
    pmaddwd        m5, [factor_p1_n1]
    psubd          m6, m2, m4
    psubd          m7, m2, m5
    paddd          m4, m2
    paddd          m5, m2
    psrad          m4, 3
    psrad          m5, 3
    psrad          m6, 3
    psrad          m7, 3
    movu           m2, [lowq + xq + 2]
    movu           m3, [highq + xq + 2]
    mova           m0, m2
    punpcklwd      m2, m3
    punpckhwd      m0, m3
    mova           m1, m2
    mova           m3, m0
    pmaddwd        m2, [pw_1]
    pmaddwd        m0, [pw_1]
    pmaddwd        m1, [factor_p1_n1]
    pmaddwd        m3, [factor_p1_n1]
    paddd          m2, m4
    paddd          m0, m5
    paddd          m1, m6
    paddd          m3, m7
    psrad          m2, 1
    psrad          m0, 1
    psrad          m1, 1
    psrad          m3, 1
    packssdw       m2, m0
    packssdw       m1, m3
    mova           m0, m2
    punpcklwd      m2, m1
    punpckhwd      m0, m1
%if %1
    CLIPW          m2, [pw_0], [pw_%1]
    CLIPW          m0, [pw_0], [pw_%1]
%endif
    movu  [outputq + xq * 2 + 4], m2
    movu  [outputq + xq * 2 + mmsize + 4], m0
    add            xq, mmsize
    cmp            xq, widthq
    jl .loop

    add          lowq, widthq
    add         highq, widthq
    add       outputq, widthq
    add       outputq, widthq

    movsx          xq, word [lowq - 2]
    imul           xq, 5
    movsx       tempq, word [lowq - 4]
    imul        tempq, 4
    add         tempq, xq
    movsx          xq, word [lowq - 6]
    sub         tempq, xq
    add         tempq, 4
    sar         tempq, 3
    movsx          xq, word [highq - 2]
    add         tempq, xq
    sar         tempq, 1
%if %1
    movd          xm0, tempd
    CLIPW          m0, [pw_0], [pw_%1]
    pextrw      tempd, xm0, 0
%endif
    mov  word [outputq - 4], tempw

    movsx          xq, word [lowq - 2]
    imul           xq, 11
    movsx       tempq, word [lowq - 4]
    imul        tempq, -4
    add         tempq, xq
    movsx          xq, word [lowq - 6]
    add         tempq, xq
    add         tempq, 4
    sar         tempq, 3
    movsx          xq, word [highq - 2]
    sub         tempq, xq
    sar         tempq, 1
%if %1
    movd          xm0, tempd
    CLIPW          m0, [pw_0], [pw_%1]
    pextrw      tempd, xm0, 0
%endif
    mov  word [outputq - 2], tempw

%if %1 == 0
    sub          lowq, widthq
    sub         highq, widthq
    sub       outputq, widthq
    sub       outputq, widthq
    add          lowq, lwidthq
    add         highq, hwidthq
    add       outputq, ostrideq
    add       outputq, ostrideq
    add            yq, 1
    jl .looph
%endif
    RET
%endmacro

INIT_XMM sse2
CFHD_HORIZ_FILTER_32 0
CFHD_HORIZ_FILTER_32 1023
CFHD_HORIZ_FILTER_32 4095

INIT_XMM sse2
cglobal cfhd_vert_filter, 7, 7, 8, output, x, low, y, high, pos, width, height
    shl        xd, 1
    shl        yd, 1
    shl      posd, 1
    shl    widthd, 1
    mov       xmp, xq
    mov       ymp, yq
    mov     posmp, posq
    mov        xq, r7m
    dec        xq
    mov   widthmp, xq
%define ostrideq xm
%define lwidthq  ym
%define hwidthq  posm
%define heightq  widthm
    xor        xq, xq
.loopw:
    xor        yq, yq
    mov      posq, xq
    movu       m0, [lowq + posq]
    add      posq, lwidthq
    movu       m1, [lowq + posq]
    mova       m2, m0
    punpcklwd  m0, m1
    punpckhwd  m2, m1
    pmaddwd    m0, [factor_p11_n4]
    pmaddwd    m2, [factor_p11_n4]
    pxor       m4, m4
    add      posq, lwidthq
    movu       m1, [lowq + posq]
    mova       m3, m4
    punpcklwd  m4, m1
    punpckhwd  m3, m1
    psrad      m4, 16
    psrad      m3, 16
    paddd      m0, m4
    paddd      m2, m3
    paddd      m0, [pd_4]
    paddd      m2, [pd_4]
    psrad      m0, 3
    psrad      m2, 3
    mov      posq, xq
    pxor       m4, m4
    movu       m1, [highq + posq]
    mova       m3, m4
    punpcklwd  m4, m1
    punpckhwd  m3, m1
    psrad      m4, 16
    psrad      m3, 16
    paddd      m0, m4
    paddd      m2, m3
    psrad      m0, 1
    psrad      m2, 1
    packssdw   m0, m2
    movu    [outputq + posq], m0

    movu       m0, [lowq + posq]
    add      posq, lwidthq
    movu       m1, [lowq + posq]
    mova       m2, m0
    punpcklwd  m0, m1
    punpckhwd  m2, m1
    pmaddwd    m0, [factor_p5_p4]
    pmaddwd    m2, [factor_p5_p4]
    pxor       m4, m4
    add      posq, lwidthq
    movu       m1, [lowq + posq]
    mova       m3, m4
    punpcklwd  m4, m1
    punpckhwd  m3, m1
    psrad      m4, 16
    psrad      m3, 16
    psubd      m0, m4
    psubd      m2, m3
    paddd      m0, [pd_4]
    paddd      m2, [pd_4]
    psrad      m0, 3
    psrad      m2, 3
    mov      posq, xq
    pxor       m4, m4
    movu       m1, [highq + posq]
    mova       m3, m4
    punpcklwd  m4, m1
    punpckhwd  m3, m1
    psrad      m4, 16
    psrad      m3, 16
    psubd      m0, m4
    psubd      m2, m3
    psrad      m0, 1
    psrad      m2, 1
    packssdw   m0, m2
    add      posq, ostrideq
    movu    [outputq + posq], m0

    add        yq, 1
.looph:
    mov      posq, lwidthq
    imul     posq, yq
    sub      posq, lwidthq
    add      posq, xq
    movu       m4, [lowq + posq]
    add      posq, lwidthq
    add      posq, lwidthq
    movu       m1, [lowq + posq]
    mova       m5, m4
    punpcklwd  m4, m1
    punpckhwd  m5, m1
    mova       m2, [pd_4]
    pmaddwd    m4, [factor_p1_n1]
    pmaddwd    m5, [factor_p1_n1]
    psubd      m6, m2, m4
    psubd      m7, m2, m5
    paddd      m4, m2
    paddd      m5, m2
    psrad      m4, 3
    psrad      m5, 3
    psrad      m6, 3
    psrad      m7, 3
    sub      posq, lwidthq
    movu       m0, [lowq + posq]
    mov      posq, hwidthq
    imul     posq, yq
    add      posq, xq
    movu       m1, [highq + posq]
    mova       m2, m0
    punpcklwd  m0, m1
    punpckhwd  m2, m1
    mova       m1, m0
    mova       m3, m2
    pmaddwd    m0, [pw_1]
    pmaddwd    m2, [pw_1]
    pmaddwd    m1, [factor_p1_n1]
    pmaddwd    m3, [factor_p1_n1]
    paddd      m0, m4
    paddd      m2, m5
    paddd      m1, m6
    paddd      m3, m7
    psrad      m0, 1
    psrad      m2, 1
    psrad      m1, 1
    psrad      m3, 1
    packssdw   m0, m2
    packssdw   m1, m3
    mov      posq, ostrideq
    imul     posq, 2
    imul     posq, yq
    add      posq, xq
    movu    [outputq + posq], m0
    add      posq, ostrideq
    movu    [outputq + posq], m1
    add        yq, 1
    cmp        yq, heightq
    jl .looph

    mov      posq, lwidthq
    imul     posq, yq
    add      posq, xq
    movu       m0, [lowq + posq]
    sub      posq, lwidthq
    movu       m1, [lowq + posq]
    mova       m2, m0
    punpcklwd  m0, m1
    punpckhwd  m2, m1
    pmaddwd    m0, [factor_p5_p4]
    pmaddwd    m2, [factor_p5_p4]
    pxor       m4, m4
    sub      posq, lwidthq
    movu       m1, [lowq + posq]
    mova       m3, m4
    punpcklwd  m4, m1
    punpckhwd  m3, m1
    psrad      m4, 16
    psrad      m3, 16
    psubd      m0, m4
    psubd      m2, m3
    paddd      m0, [pd_4]
    paddd      m2, [pd_4]
    psrad      m0, 3
    psrad      m2, 3
    mov      posq, hwidthq
    imul     posq, yq
    add      posq, xq
    pxor       m4, m4
    movu       m1, [highq + posq]
    mova       m3, m4
    punpcklwd  m4, m1
    punpckhwd  m3, m1
    psrad      m4, 16
    psrad      m3, 16
    paddd      m0, m4
    paddd      m2, m3
    psrad      m0, 1
    psrad      m2, 1
    packssdw   m0, m2
    mov      posq, ostrideq
    imul     posq, 2
    imul     posq, yq
    add      posq, xq
    movu    [outputq + posq], m0

    mov      posq, lwidthq
    imul     posq, yq
    add      posq, xq
    movu       m0, [lowq + posq]
    sub      posq, lwidthq
    movu       m1, [lowq + posq]
    mova       m2, m0
    punpcklwd  m0, m1
    punpckhwd  m2, m1
    pmaddwd    m0, [factor_p11_n4]
    pmaddwd    m2, [factor_p11_n4]
    pxor       m4, m4
    sub      posq, lwidthq
    movu       m1, [lowq + posq]
    mova       m3, m4
    punpcklwd  m4, m1
    punpckhwd  m3, m1
    psrad      m4, 16
    psrad      m3, 16
    paddd      m0, m4
    paddd      m2, m3
    paddd      m0, [pd_4]
    paddd      m2, [pd_4]
    psrad      m0, 3
    psrad      m2, 3
    mov      posq, hwidthq
    imul     posq, yq
    add      posq, xq
    pxor       m4, m4
    movu       m1, [highq + posq]
    mova       m3, m4
    punpcklwd  m4, m1
    punpckhwd  m3, m1
    psrad      m4, 16
    psrad      m3, 16
    psubd      m0, m4
    psubd      m2, m3
    psrad      m0, 1
    psrad      m2, 1
    packssdw   m0, m2
    mov      posq, ostrideq
    imul     posq, 2
    imul     posq, yq
    add      posq, ostrideq
    add      posq, xq
    movu    [outputq + posq], m0
    add        xq, mmsize
    cmp        xq, widthq
    jl .loopw
    RET

%endif ; ARCH_X86_64
