;******************************************************************************
;* x86-64 AVX2 WebP decoder DSP functions
;* Copyright (c) 2026 Deckard Player / Tim Soret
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

%if ARCH_X86_64 && HAVE_AVX2_EXTERNAL

SECTION_RODATA 32

pb_shuf_add_green: times 2 db -1, 2, -1, 2,  -1, 6, -1, 6,  -1, 10, -1, 10,  -1, 14, -1, 14
pb_shuf_ct_r:      times 2 db -1, -1, -1, 1,  -1, -1, -1, 5,  -1, -1, -1, 9,  -1, -1, -1, 13
pb_shuf_g4:        times 2 db  2,  6, 10, 14,  -1, -1, -1, -1,  -1, -1, -1, -1,  -1, -1, -1, -1
pd_000000FF:       times 8 dd 0x000000FF
pb_1_y:            times 32 db 1
pb_0F_x:           times 16 db 0x0F
pb_15_x:           times 16 db 15

SECTION .text

; Floor average of unsigned bytes: dst = (a + b) >> 1 = pavgb(a, b) - ((a ^ b) & 1)
%macro FLOOR_AVG 5 ; dst, a, b, tmp, ones
    pxor          %4, %2, %3
    pavgb         %1, %2, %3
    pand          %4, %4, %5
    psubb         %1, %1, %4
%endmacro

;-----------------------------------------------------------------------------
; void ff_webp_add_green_avx2(uint8_t *dst, int width)
;-----------------------------------------------------------------------------
INIT_YMM avx2
cglobal webp_add_green, 2, 2, 4, dst, w
    mova          m3, [pb_shuf_add_green]
    cmp           wd, 16
    jl            .check8
.loop16:
    movu          m0, [dstq]
    movu          m1, [dstq + 32]
    pshufb        m2, m0, m3
    paddb         m0, m0, m2
    movu          [dstq], m0
    pshufb        m2, m1, m3
    paddb         m1, m1, m2
    movu          [dstq + 32], m1
    add           dstq, 64
    sub           wd, 16
    cmp           wd, 16
    jge           .loop16
.check8:
    cmp           wd, 8
    jl            .check4
    movu          m0, [dstq]
    pshufb        m2, m0, m3
    paddb         m0, m0, m2
    movu          [dstq], m0
    add           dstq, 32
    sub           wd, 8
.check4:
    cmp           wd, 4
    jl            .check1
    movu          xm0, [dstq]
    pshufb        xm2, xm0, xm3
    paddb         xm0, xm0, xm2
    movu          [dstq], xm0
    add           dstq, 16
    sub           wd, 4
.check1:
    test          wd, wd
    jle           .done
.loop1:
    movd          xm0, [dstq]
    pshufb        xm2, xm0, xm3
    paddb         xm0, xm0, xm2
    movd          [dstq], xm0
    add           dstq, 4
    dec           wd
    jg            .loop1
.done:
    RET

;-----------------------------------------------------------------------------
; void ff_webp_color_transform_span_avx2(uint8_t *dst, int width,
;                                        int g2r, int g2b, int r2b)
; Exact:
;   p[1] += (s8(g2r) * s8(p[2])) >> 5
;   p[3] += ((s8(g2b) * s8(p[2])) >> 5) + ((s8(r2b) * s8(p[1])) >> 5)
; Uses pmulhw(s8(val)<<8, s8(coeff)<<3) == (s8(val) * s8(coeff)) >> 5.
;-----------------------------------------------------------------------------
INIT_YMM avx2
cglobal webp_color_transform_span, 5, 5, 6, dst, w, cg2r, cg2b, cr2b
    shl           cg2rd, 24
    sar           cg2rd, 21             ; s16(s8(g2r) << 3)
    shl           cg2bd, 24
    sar           cg2bd, 5              ; (s16(s8(g2b) << 3)) << 16 (low 16 bits = 0)
    and           cg2rd, 0xFFFF
    or            cg2rd, cg2bd
    movd          xm2, cg2rd
    vpbroadcastd  m2, xm2               ; [g2r<<3, g2b<<3] x 8

    shl           cr2bd, 24
    sar           cr2bd, 5              ; [0, r2b<<3]
    movd          xm3, cr2bd
    vpbroadcastd  m3, xm3               ; [0, r2b<<3] x 8

    mova          m4, [pb_shuf_add_green]
    mova          m5, [pb_shuf_ct_r]

    cmp           wd, 8
    jl            .check4
.loop8:
    movu          m0, [dstq]
    pshufb        m1, m0, m4            ; [0, G, 0, G]
    pmulhw        m1, m1, m2            ; [(g2r*G)>>5, (g2b*G)>>5]
    psllw         m1, m1, 8             ; [0, dg2r, 0, dg2b]
    paddb         m0, m0, m1            ; [A, R_new, G, B + dg2b]
    pshufb        m1, m0, m5            ; [0, 0, 0, R_new]
    pmulhw        m1, m1, m3            ; [0, (r2b*R_new)>>5]
    psllw         m1, m1, 8             ; [0, 0, 0, dr2b]
    paddb         m0, m0, m1            ; [A, R_new, G, B_new]
    movu          [dstq], m0
    add           dstq, 32
    sub           wd, 8
    cmp           wd, 8
    jge           .loop8
.check4:
    cmp           wd, 4
    jl            .check1
    movu          xm0, [dstq]
    pshufb        xm1, xm0, xm4
    pmulhw        xm1, xm1, xm2
    psllw         xm1, xm1, 8
    paddb         xm0, xm0, xm1
    pshufb        xm1, xm0, xm5
    pmulhw        xm1, xm1, xm3
    psllw         xm1, xm1, 8
    paddb         xm0, xm0, xm1
    movu          [dstq], xm0
    add           dstq, 16
    sub           wd, 4
.check1:
    test          wd, wd
    jle           .done
.loop1:
    movd          xm0, [dstq]
    pshufb        xm1, xm0, xm4
    pmulhw        xm1, xm1, xm2
    psllw         xm1, xm1, 8
    paddb         xm0, xm0, xm1
    pshufb        xm1, xm0, xm5
    pmulhw        xm1, xm1, xm3
    psllw         xm1, xm1, 8
    paddb         xm0, xm0, xm1
    movd          [dstq], xm0
    add           dstq, 4
    dec           wd
    jg            .loop1
.done:
    RET

;-----------------------------------------------------------------------------
; Predictor 0 (BLACK): dst[i].A += 0xFF
;-----------------------------------------------------------------------------
INIT_YMM avx2
cglobal webp_pred0, 3, 3, 2, dst, top, w
    mova          m1, [pd_000000FF]
    cmp           wd, 8
    jl            .check4
.loop8:
    movu          m0, [dstq]
    paddb         m0, m0, m1
    movu          [dstq], m0
    add           dstq, 32
    sub           wd, 8
    cmp           wd, 8
    jge           .loop8
.check4:
    cmp           wd, 4
    jl            .check1
    movu          xm0, [dstq]
    paddb         xm0, xm0, xm1
    movu          [dstq], xm0
    add           dstq, 16
    sub           wd, 4
.check1:
    test          wd, wd
    jle           .done
.loop1:
    movd          xm0, [dstq]
    paddb         xm0, xm0, xm1
    movd          [dstq], xm0
    add           dstq, 4
    dec           wd
    jg            .loop1
.done:
    RET

;-----------------------------------------------------------------------------
; Predictor 1 (L): 8 px/iter AVX2 parallel prefix sum (2-cycle carry chain!)
;-----------------------------------------------------------------------------
INIT_YMM avx2
cglobal webp_pred1, 3, 3, 6, dst, top, w
    vpbroadcastd  xm0, [dstq - 4]       ; carry = [c, c, c, c]
    cmp           wd, 8
    jl            .check4
.loop8:
    movu          m1, [dstq]            ; [d0..d3 | d4..d7]
    pslldq        m2, m1, 4
    paddb         m1, m1, m2
    pslldq        m2, m1, 8
    paddb         m1, m1, m2            ; [d0, d01, d012, d0123 | d4, d45, d456, d4567]
    pshufd        xm3, xm1, q3333       ; [d0123 x 4]
    vextracti128  xm4, m1, 1
    pshufd        xm4, xm4, q3333       ; [d4567 x 4]
    paddb         xm5, xm0, xm3         ; carry1 = c + d0123
    vinserti128   m2, m0, xm5, 1        ; [c | c + d0123]
    paddb         m1, m1, m2
    movu          [dstq], m1
    paddb         xm0, xm5, xm4         ; next carry = c + d0123 + d4567
    add           dstq, 32
    sub           wd, 8
    cmp           wd, 8
    jge           .loop8
.check4:
    cmp           wd, 4
    jl            .check1
    movu          xm1, [dstq]
    pslldq        xm2, xm1, 4
    paddb         xm1, xm1, xm2
    pslldq        xm2, xm1, 8
    paddb         xm1, xm1, xm2
    paddb         xm1, xm1, xm0
    movu          [dstq], xm1
    pshufd        xm0, xm1, q3333
    add           dstq, 16
    sub           wd, 4
.check1:
    test          wd, wd
    jle           .done
.loop1:
    movd          xm1, [dstq]
    paddb         xm0, xm0, xm1
    movd          [dstq], xm0
    add           dstq, 4
    dec           wd
    jg            .loop1
.done:
    RET

;-----------------------------------------------------------------------------
; Predictors 2 (T), 3 (TR), 4 (TL): dst[i] += top_adj[i]
;-----------------------------------------------------------------------------
%macro WEBP_PRED_ADD_TOP 2 ; name, offset
INIT_YMM avx2
cglobal webp_pred%1, 3, 3, 2, dst, top, w
%if %2 != 0
    add           topq, %2
%endif
    cmp           wd, 8
    jl            .check4
.loop8:
    movu          m0, [dstq]
    paddb         m0, m0, [topq]
    movu          [dstq], m0
    add           dstq, 32
    add           topq, 32
    sub           wd, 8
    cmp           wd, 8
    jge           .loop8
.check4:
    cmp           wd, 4
    jl            .check1
    movu          xm0, [dstq]
    paddb         xm0, xm0, [topq]
    movu          [dstq], xm0
    add           dstq, 16
    add           topq, 16
    sub           wd, 4
.check1:
    test          wd, wd
    jle           .done
.loop1:
    movd          xm0, [dstq]
    movd          xm1, [topq]
    paddb         xm0, xm0, xm1
    movd          [dstq], xm0
    add           dstq, 4
    add           topq, 4
    dec           wd
    jg            .loop1
.done:
    RET
%endmacro

WEBP_PRED_ADD_TOP 2,  0
WEBP_PRED_ADD_TOP 3,  4
WEBP_PRED_ADD_TOP 4, -4

;-----------------------------------------------------------------------------
; Predictors 8 (AVG_TL_T) and 9 (AVG_T_TR): dst[i] += floor_avg(a[i], b[i])
;-----------------------------------------------------------------------------
%macro WEBP_PRED_AVG_TOP 2 ; name, offset_of_second
INIT_YMM avx2
cglobal webp_pred%1, 3, 3, 4, dst, top, w
%if %2 != 0
    add           topq, %2
%endif
    mova          m3, [pb_1_y]
    cmp           wd, 8
    jl            .check4
.loop8:
    movu          m0, [topq - 4]
    movu          m1, [topq]
    FLOOR_AVG     m0, m0, m1, m2, m3
    paddb         m0, m0, [dstq]
    movu          [dstq], m0
    add           dstq, 32
    add           topq, 32
    sub           wd, 8
    cmp           wd, 8
    jge           .loop8
.check4:
    cmp           wd, 4
    jl            .check1
    movu          xm0, [topq - 4]
    movu          xm1, [topq]
    FLOOR_AVG     xm0, xm0, xm1, xm2, xm3
    paddb         xm0, xm0, [dstq]
    movu          [dstq], xm0
    add           dstq, 16
    add           topq, 16
    sub           wd, 4
.check1:
    test          wd, wd
    jle           .done
.loop1:
    movd          xm0, [topq - 4]
    movd          xm1, [topq]
    FLOOR_AVG     xm0, xm0, xm1, xm2, xm3
    movd          xm1, [dstq]
    paddb         xm0, xm0, xm1
    movd          [dstq], xm0
    add           dstq, 4
    add           topq, 4
    dec           wd
    jg            .loop1
.done:
    RET
%endmacro

WEBP_PRED_AVG_TOP 8, 0
WEBP_PRED_AVG_TOP 9, 4

;-----------------------------------------------------------------------------
; Left-dependent predictors 5, 6, 7, 10, 11, 12, 13
; Pure XMM (INIT_XMM avx2, <= 6 regs: ZERO Win64 spills, ZERO vzeroupper!)
;-----------------------------------------------------------------------------

; Predictor 5: dst += avg(T, avg(L, TR))
INIT_XMM avx2
cglobal webp_pred5, 3, 3, 5, dst, top, w
    test          wd, wd
    jle           .done
    movd          m0, [dstq - 4]        ; L
    mova          m4, [pb_1_y]
.loop:
    movd          m1, [topq + 4]        ; TR
    movd          m2, [topq]            ; T
    FLOOR_AVG     m1, m0, m1, m3, m4    ; avg(L, TR)
    FLOOR_AVG     m1, m2, m1, m3, m4    ; avg(T, avg(L, TR))
    movd          m0, [dstq]
    paddb         m0, m0, m1
    movd          [dstq], m0
    add           dstq, 4
    add           topq, 4
    dec           wd
    jg            .loop
.done:
    RET

; Predictors 6 (avg(L, TL)) and 7 (avg(L, T))
%macro WEBP_PRED_AVG_L_TOP 2 ; name, top_offset
INIT_XMM avx2
cglobal webp_pred%1, 3, 3, 4, dst, top, w
    test          wd, wd
    jle           .done
%if %2 != 0
    add           topq, %2
%endif
    movd          m0, [dstq - 4]        ; L
    mova          m3, [pb_1_y]
.loop:
    movd          m1, [topq]
    FLOOR_AVG     m1, m0, m1, m2, m3
    movd          m0, [dstq]
    paddb         m0, m0, m1
    movd          [dstq], m0
    add           dstq, 4
    add           topq, 4
    dec           wd
    jg            .loop
.done:
    RET
%endmacro

WEBP_PRED_AVG_L_TOP 6, -4
WEBP_PRED_AVG_L_TOP 7,  0

; Predictor 10: dst += avg(avg(L, TL), avg(T, TR))
INIT_XMM avx2
cglobal webp_pred10, 3, 3, 6, dst, top, w
    test          wd, wd
    jle           .done
    movd          m0, [dstq - 4]        ; L
    mova          m5, [pb_1_y]
.loop:
    movd          m2, [topq]            ; T
    movd          m3, [topq + 4]        ; TR
    movd          m1, [topq - 4]        ; TL
    FLOOR_AVG     m2, m2, m3, m4, m5    ; avg(T, TR)
    FLOOR_AVG     m1, m0, m1, m4, m5    ; avg(L, TL)
    FLOOR_AVG     m1, m1, m2, m4, m5
    movd          m0, [dstq]
    paddb         m0, m0, m1
    movd          [dstq], m0
    add           dstq, 4
    add           topq, 4
    dec           wd
    jg            .loop
.done:
    RET

; Predictor 11 (SELECT): branchless psadbw Manhattan distance
INIT_XMM avx2
cglobal webp_pred11, 3, 3, 5, dst, top, w
    test          wd, wd
    jle           .done
    movd          m0, [dstq - 4]        ; L
    movd          m1, [topq - 4]        ; TL
.loop:
    movd          m2, [topq]            ; T
    psadbw        m3, m0, m1            ; sum |L - TL|
    psadbw        m4, m2, m1            ; sum |T - TL|
    pcmpgtw       m3, m3, m4            ; 0xFFFF if sad_L > sad_T else 0
    pmovsxwd      m3, m3                ; 0xFFFFFFFF if sad_L > sad_T else 0
    pxor          m4, m0, m2
    pand          m4, m4, m3
    pxor          m4, m4, m2            ; (sad_L > sad_T) ? L : T
    movd          m0, [dstq]
    paddb         m0, m0, m4
    movd          [dstq], m0
    mova          m1, m2                ; next TL = T
    add           dstq, 4
    add           topq, 4
    dec           wd
    jg            .loop
.done:
    RET

; Predictor 12 (CLAMP_ADD_SUBTRACT_FULL): clip_u8(L + T - TL)
INIT_XMM avx2
cglobal webp_pred12, 3, 3, 5, dst, top, w
    test          wd, wd
    jle           .done
    movd          m0, [dstq - 4]        ; L (u8)
    movd          m1, [topq - 4]        ; TL (u8)
    pmovzxbw      m1, m1                ; TL (i16)
.loop:
    movd          m2, [topq]            ; T (u8)
    pmovzxbw      m2, m2                ; T (i16)
    psubw         m3, m2, m1            ; T - TL (independent of L!)
    pmovzxbw      m4, m0                ; L (i16)
    paddw         m3, m3, m4            ; L + T - TL
    packuswb      m3, m3, m3            ; clip_u8
    movd          m0, [dstq]
    paddb         m0, m0, m3
    movd          [dstq], m0
    mova          m1, m2                ; next TL = T
    add           dstq, 4
    add           topq, 4
    dec           wd
    jg            .loop
.done:
    RET

; Predictor 13 (CLAMP_ADD_SUBTRACT_HALF): d=(L+T)>>1; clip_u8(d + trunc((d-TL)/2))
INIT_XMM avx2
cglobal webp_pred13, 3, 3, 6, dst, top, w
    test          wd, wd
    jle           .done
    movd          m0, [dstq - 4]        ; L (u8)
    movd          m1, [topq - 4]        ; TL (u8)
    pmovzxbw      m1, m1                ; TL (i16)
.loop:
    movd          m2, [topq]            ; T (u8)
    pmovzxbw      m2, m2                ; T (i16)
    pmovzxbw      m3, m0                ; L (i16)
    paddw         m3, m3, m2            ; L + T
    psrlw         m3, m3, 1             ; d = (L + T) >> 1
    psubw         m4, m3, m1            ; diff = d - TL
    psrlw         m5, m4, 15            ; sign = (diff < 0) ? 1 : 0
    paddw         m4, m4, m5            ; diff + sign
    psraw         m4, m4, 1             ; trunc(diff / 2)
    paddw         m3, m3, m4            ; d + trunc(diff / 2)
    packuswb      m3, m3, m3            ; clip_u8
    movd          m0, [dstq]
    paddb         m0, m0, m3
    movd          [dstq], m0
    mova          m1, m2                ; next TL = T
    add           dstq, 4
    add           topq, 4
    dec           wd
    jg            .loop
.done:
    RET

;-----------------------------------------------------------------------------
; void ff_webp_expand_pal8_avx2(uint8_t *dst, const uint32_t *palette, int width)
; Downfall-immune 4-px unrolled L1D gather + 64-bit packed stores (0 spills!)
;-----------------------------------------------------------------------------
INIT_XMM avx2
cglobal webp_expand_pal8, 3, 7, 0, dst, pal, w, t0, t1, t2, t3
    cmp           wd, 4
    jl            .tail1
.loop4:
    movzx         t0d, byte [dstq +  2]
    movzx         t1d, byte [dstq +  6]
    movzx         t2d, byte [dstq + 10]
    movzx         t3d, byte [dstq + 14]
    mov           t0d, [palq + t0q*4]
    mov           t1d, [palq + t1q*4]
    mov           t2d, [palq + t2q*4]
    mov           t3d, [palq + t3q*4]
    shl           t1q, 32
    shl           t3q, 32
    or            t0q, t1q
    or            t2q, t3q
    mov           [dstq + 0], t0q
    mov           [dstq + 8], t2q
    add           dstq, 16
    sub           wd, 4
    cmp           wd, 4
    jge           .loop4
.tail1:
    test          wd, wd
    jle           .done
.loop1:
    movzx         t0d, byte [dstq + 2]
    mov           t0d, [palq + t0q*4]
    mov           [dstq], t0d
    add           dstq, 4
    dec           wd
    jg            .loop1
.done:
    RET

;-----------------------------------------------------------------------------
; void ff_webp_unpack_pal4_rev_avx2(uint8_t *row, const uint32_t *palette,
;                                   const uint8_t *pal_planar, int width)
; Fused 1-pass right-to-left 4-bit unpack + vpshufb planar palette expand!
;-----------------------------------------------------------------------------
INIT_YMM avx2
cglobal webp_unpack_pal4_rev, 4, 7, 10, row, pal, planar, w, rx, t0, t1
    test          wd, 1
    jz            .even
    mov           rxd, wd
    shr           rxd, 1
    movzx         t0d, byte [rowq + rxq*4 + 2]
    and           t0d, 15
    mov           t0d, [palq + t0q*4]
    lea           t1d, [wd - 1]
    mov           [rowq + t1q*4], t0d
.even:
    shr           wd, 1                 ; n_pairs = width >> 1
    cmp           wd, 8
    jl            .tail2

    movu          xm6, [planarq +  0]   ; palA[16]
    movu          xm7, [planarq + 16]   ; palR[16]
    movu          xm8, [planarq + 32]   ; palG[16]
    movu          xm9, [planarq + 48]   ; palB[16]
    mova          m5,  [pb_shuf_g4]
.loop16:
    sub           wd, 8
    movu          m0, [rowq + wq*4]
    pshufb        m0, m0, m5            ; lane0 d0=[g0..g3], lane1 d0=[g4..g7]
    vextracti128  xm1, m0, 1
    punpckldq     xm0, xm0, xm1         ; xm0[0..7] = [g0..g7]
    psrlw         xm1, xm0, 4
    pand          xm0, xm0, [pb_0F_x]   ; lo nibbles
    pand          xm1, xm1, [pb_0F_x]   ; hi nibbles
    punpcklbw     xm0, xm0, xm1         ; 16 4-bit pixel indices

    pshufb        xm1, xm6, xm0         ; A0..A15
    pshufb        xm2, xm7, xm0         ; R0..R15
    pshufb        xm3, xm8, xm0         ; G0..G15
    pshufb        xm4, xm9, xm0         ; B0..B15

    punpcklbw     xm0, xm1, xm2         ; A0R0..A7R7
    punpckhbw     xm1, xm1, xm2         ; A8R8..A15R15
    punpcklbw     xm2, xm3, xm4         ; G0B0..G7B7
    punpckhbw     xm3, xm3, xm4         ; G8B8..G15B15

    punpcklwd     xm4, xm0, xm2         ; px 0..3
    punpckhwd     xm0, xm0, xm2         ; px 4..7
    movu          [rowq + wq*8 +  0], xm4
    movu          [rowq + wq*8 + 16], xm0

    punpcklwd     xm4, xm1, xm3         ; px 8..11
    punpckhwd     xm1, xm1, xm3         ; px 12..15
    movu          [rowq + wq*8 + 32], xm4
    movu          [rowq + wq*8 + 48], xm1

    cmp           wd, 8
    jge           .loop16
.tail2:
    test          wd, wd
    jle           .done
.loop2:
    dec           wd
    movzx         t0d, byte [rowq + wq*4 + 2]
    mov           t1d, t0d
    and           t0d, 15
    shr           t1d, 4
    mov           t0d, [palq + t0q*4]
    mov           t1d, [palq + t1q*4]
    shl           t1q, 32
    or            t0q, t1q
    mov           [rowq + wq*8], t0q
    test          wd, wd
    jg            .loop2
.done:
    RET

;-----------------------------------------------------------------------------
; void ff_webp_extract_green_avx2(uint8_t *dst, const uint8_t *src_argb, int width)
;-----------------------------------------------------------------------------
INIT_YMM avx2
cglobal webp_extract_green, 3, 4, 4, dst, src, w, t0
    mova          m3, [pb_shuf_g4]
    cmp           wd, 16
    jl            .check8
.loop16:
    movu          m0, [srcq]
    movu          m1, [srcq + 32]
    pshufb        m0, m0, m3
    pshufb        m1, m1, m3
    punpckldq     m0, m0, m1
    vextracti128  xm1, m0, 1
    punpckldq     xm0, xm0, xm1
    movu          [dstq], xm0
    add           srcq, 64
    add           dstq, 16
    sub           wd, 16
    cmp           wd, 16
    jge           .loop16
.check8:
    cmp           wd, 8
    jl            .check4
    movu          m0, [srcq]
    pshufb        m0, m0, m3
    vextracti128  xm1, m0, 1
    punpckldq     xm0, xm0, xm1
    movq          [dstq], xm0
    add           srcq, 32
    add           dstq, 8
    sub           wd, 8
.check4:
    cmp           wd, 4
    jl            .check1
    movu          xm0, [srcq]
    pshufb        xm0, xm0, xm3
    movd          [dstq], xm0
    add           srcq, 16
    add           dstq, 4
    sub           wd, 4
.check1:
    test          wd, wd
    jle           .done
.loop1:
    mov           t0b, [srcq + 2]
    mov           [dstq], t0b
    add           srcq, 4
    inc           dstq
    dec           wd
    jg            .loop1
.done:
    RET

;-----------------------------------------------------------------------------
; void ff_webp_alpha_filter_vert_avx2(uint8_t *dst, const uint8_t *top, int width)
;-----------------------------------------------------------------------------
INIT_YMM avx2
cglobal webp_alpha_filter_vert, 3, 4, 2, dst, top, w, t0
    cmp           wd, 32
    jl            .check16
.loop32:
    movu          m0, [dstq]
    paddb         m0, m0, [topq]
    movu          [dstq], m0
    add           dstq, 32
    add           topq, 32
    sub           wd, 32
    cmp           wd, 32
    jge           .loop32
.check16:
    cmp           wd, 16
    jl            .check1
    movu          xm0, [dstq]
    paddb         xm0, xm0, [topq]
    movu          [dstq], xm0
    add           dstq, 16
    add           topq, 16
    sub           wd, 16
.check1:
    test          wd, wd
    jle           .done
.loop1:
    mov           t0b, [topq]
    add           [dstq], t0b
    inc           dstq
    inc           topq
    dec           wd
    jg            .loop1
.done:
    RET

;-----------------------------------------------------------------------------
; void ff_webp_alpha_filter_horiz_avx2(uint8_t *dst, int width)
; Pure XMM Hillis-Steele 16-byte prefix sum (4 regs = 0 spills, 0 vzeroupper!)
;-----------------------------------------------------------------------------
INIT_XMM avx2
cglobal webp_alpha_filter_horiz, 2, 3, 4, dst, w, t0
    test          wd, wd
    jle           .done
    cmp           wd, 16
    jl            .tail1
    vpbroadcastb  m0, [dstq - 1]
    mova          m3, [pb_15_x]
.loop16:
    movu          m1, [dstq]
    pslldq        m2, m1, 1
    paddb         m1, m1, m2
    pslldq        m2, m1, 2
    paddb         m1, m1, m2
    pslldq        m2, m1, 4
    paddb         m1, m1, m2
    pslldq        m2, m1, 8
    paddb         m1, m1, m2
    paddb         m1, m1, m0
    movu          [dstq], m1
    pshufb        m0, m1, m3
    add           dstq, 16
    sub           wd, 16
    cmp           wd, 16
    jge           .loop16
.tail1:
    test          wd, wd
    jle           .done
    movzx         t0d, byte [dstq - 1]
.loop1:
    add           t0b, [dstq]
    mov           [dstq], t0b
    inc           dstq
    dec           wd
    jg            .loop1
.done:
    RET

%endif ; ARCH_X86_64 && HAVE_AVX2_EXTERNAL
