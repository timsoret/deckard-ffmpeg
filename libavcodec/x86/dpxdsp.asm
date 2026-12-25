;******************************************************************************
;* x86 AVX2 / AVX-512 SIMD optimizations for DPX DSP functions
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

; 64-byte aligned tables
%if HAVE_AVX512_EXTERNAL
ALIGN 64
pw_deint16_rg:
    dw  0, 3, 6, 9,12,15,18,21,24,27,30,33,36,39,42,45
    dw  1, 4, 7,10,13,16,19,22,25,28,31,34,37,40,43,46
pw_deint16_b:
    dw  2, 5, 8,11,14,17,20,23,26,29,32,35,38,41,44,47
    times 16 dw 0

pw_interleave16_0:
    dw  0,16,32,  1,17,33,  2,18,34,  3,19,35,  4,20,36,  5,21,37
    dw  6,22,38,  7,23,39,  8,24,40,  9,25,41, 10,26
pw_interleave16_1:
    dw 42, 11,27,43, 12,28,44, 13,29,45, 14,30,46, 15,31,47
    times 16 dw 0

pw_rgba12_rg:
    dw  0,17,34,  4,21,38,  8,25,42, 12,29,46,  0, 0, 0, 0
    dw 16,33, 3, 20,37, 7, 24,41,11, 28,45,15,  0, 0, 0, 0
pw_rgba12_ba:
    dw 32, 2,19, 36, 6,23, 40,10,27, 44,14,31,  0, 0, 0, 0
    dw  1,18,35,  5,22,39,  9,26,43, 13,30,47,  0, 0, 0, 0
%endif

; 32-byte aligned tables
ALIGN 32
pd_3ff:         times 8 dd 0x000003ff
pw_fff:         times 16 dw 0x0fff

%if HAVE_AVX512_EXTERNAL
pw_mask16:
    dw 0x0000, 0x0001, 0x0003, 0x0007, 0x000f, 0x001f, 0x003f, 0x007f
    dw 0x00ff, 0x01ff, 0x03ff, 0x07ff, 0x0fff, 0x1fff, 0x3fff, 0x7fff

shuf_12to16_pair_le:
    db 0,1, 1,2, 3,4, 4,5, 6,7, 7,8, 9,10, 10,11
    db 4,5, 5,6, 7,8, 8,9, 10,11, 11,12, 13,14, 14,15
shuf_12to16_pair_be:
    db 3,2, 2,1, 0,7, 7,6, 5,4, 4,11, 10,9, 9,8
    db 7,6, 6,5, 4,11, 11,10, 9,8, 8,15, 14,13, 13,12
%endif

; 3-channel 16-bit deinterleave 32-byte masks
shuf_deint_r_01_le:
    db  0, 1,  6, 7, 12,13, -1,-1, -1,-1, -1,-1, -1,-1, -1,-1
    db -1,-1, -1,-1, -1,-1,  2, 3,  8, 9, 14,15, -1,-1, -1,-1
shuf_deint_r_01_be:
    db  1, 0,  7, 6, 13,12, -1,-1, -1,-1, -1,-1, -1,-1, -1,-1
    db -1,-1, -1,-1, -1,-1,  3, 2,  9, 8, 15,14, -1,-1, -1,-1
shuf_deint_g_01_le:
    db  2, 3,  8, 9, 14,15, -1,-1, -1,-1, -1,-1, -1,-1, -1,-1
    db -1,-1, -1,-1, -1,-1,  4, 5, 10,11, -1,-1, -1,-1, -1,-1
shuf_deint_g_01_be:
    db  3, 2,  9, 8, 15,14, -1,-1, -1,-1, -1,-1, -1,-1, -1,-1
    db -1,-1, -1,-1, -1,-1,  5, 4, 11,10, -1,-1, -1,-1, -1,-1
shuf_deint_b_01_le:
    db  4, 5, 10,11, -1,-1, -1,-1, -1,-1, -1,-1, -1,-1, -1,-1
    db -1,-1, -1,-1,  0, 1,  6, 7, 12,13, -1,-1, -1,-1, -1,-1
shuf_deint_b_01_be:
    db  5, 4, 11,10, -1,-1, -1,-1, -1,-1, -1,-1, -1,-1, -1,-1
    db -1,-1, -1,-1,  1, 0,  7, 6, 13,12, -1,-1, -1,-1, -1,-1

; 3-channel 16-bit interleave 32-byte masks
shuf_int_r_01_le:
    db  0, 1, -1,-1, -1,-1,  2, 3, -1,-1, -1,-1,  4, 5, -1,-1
    db -1,-1,  6, 7, -1,-1, -1,-1,  8, 9, -1,-1, -1,-1, 10,11
shuf_int_r_01_be:
    db  1, 0, -1,-1, -1,-1,  3, 2, -1,-1, -1,-1,  5, 4, -1,-1
    db -1,-1,  7, 6, -1,-1, -1,-1,  9, 8, -1,-1, -1,-1, 11,10
shuf_int_g_01_le:
    db -1,-1,  0, 1, -1,-1, -1,-1,  2, 3, -1,-1, -1,-1,  4, 5
    db -1,-1, -1,-1,  6, 7, -1,-1, -1,-1,  8, 9, -1,-1, -1,-1
shuf_int_g_01_be:
    db -1,-1,  1, 0, -1,-1, -1,-1,  3, 2, -1,-1, -1,-1,  5, 4
    db -1,-1, -1,-1,  7, 6, -1,-1, -1,-1,  9, 8, -1,-1, -1,-1
shuf_int_b_01_le:
    db -1,-1, -1,-1,  0, 1, -1,-1, -1,-1,  2, 3, -1,-1, -1,-1
    db  4, 5, -1,-1, -1,-1,  6, 7, -1,-1, -1,-1,  8, 9, -1,-1
shuf_int_b_01_be:
    db -1,-1, -1,-1,  1, 0, -1,-1, -1,-1,  3, 2, -1,-1, -1,-1
    db  5, 4, -1,-1, -1,-1,  7, 6, -1,-1, -1,-1,  9, 8, -1,-1

; 16-byte aligned tables
ALIGN 16
pb_bswap32:     db 3,2,1,0, 7,6,5,4, 11,10,9,8, 15,14,13,12
pb_bswap16:     db 1,0, 3,2, 5,4, 7,6, 9,8, 11,10, 13,12, 15,14

shuf_12to16_le:      db 0,1, 1,2, 3,4, 4,5, 6,7, 7,8, 9,10, 10,11
shuf_12to16_off4_le: db 4,5, 5,6, 7,8, 8,9, 10,11, 11,12, 13,14, 14,15
shuf_12to16_be:      db 3,2, 2,1, 0,7, 7,6, 5,4, 4,11, 10,9, 9,8
shuf_12to16_off4_be: db 7,6, 6,5, 4,11, 11,10, 9,8, 8,15, 14,13, 13,12

shuf_deint_r_2_le: db -1,-1, -1,-1, -1,-1, -1,-1, -1,-1, -1,-1,  4, 5, 10,11
shuf_deint_r_2_be: db -1,-1, -1,-1, -1,-1, -1,-1, -1,-1, -1,-1,  5, 4, 11,10
shuf_deint_g_2_le: db -1,-1, -1,-1, -1,-1, -1,-1, -1,-1,  0, 1,  6, 7, 12,13
shuf_deint_g_2_be: db -1,-1, -1,-1, -1,-1, -1,-1, -1,-1,  1, 0,  7, 6, 13,12
shuf_deint_b_2_le: db -1,-1, -1,-1, -1,-1, -1,-1, -1,-1,  2, 3,  8, 9, 14,15
shuf_deint_b_2_be: db -1,-1, -1,-1, -1,-1, -1,-1, -1,-1,  3, 2,  9, 8, 15,14

shuf_int_r_2_le:   db -1,-1, -1,-1, 12,13, -1,-1, -1,-1, 14,15, -1,-1, -1,-1
shuf_int_r_2_be:   db -1,-1, -1,-1, 13,12, -1,-1, -1,-1, 15,14, -1,-1, -1,-1
shuf_int_g_2_le:   db 10,11, -1,-1, -1,-1, 12,13, -1,-1, -1,-1, 14,15, -1,-1
shuf_int_g_2_be:   db 11,10, -1,-1, -1,-1, 13,12, -1,-1, -1,-1, 15,14, -1,-1
shuf_int_b_2_le:   db -1,-1, 10,11, -1,-1, -1,-1, 12,13, -1,-1, -1,-1, 14,15
shuf_int_b_2_be:   db -1,-1, 11,10, -1,-1, -1,-1, 13,12, -1,-1, -1,-1, 15,14

; AVX2 6-pixel 10-bit RGBA shuffle masks (from s0[0..7], s1[0..7], s2[0..7])
shuf_rgba_r_s0: db  0, 1, -1,-1, -1,-1,  8, 9, -1,-1, -1,-1, -1,-1, -1,-1
shuf_rgba_r_s1: db -1,-1,  2, 3, -1,-1, -1,-1, 10,11, -1,-1, -1,-1, -1,-1
shuf_rgba_r_s2: db -1,-1, -1,-1,  4, 5, -1,-1, -1,-1, 12,13, -1,-1, -1,-1

shuf_rgba_g_s0: db -1,-1, -1,-1,  6, 7, -1,-1, -1,-1, 14,15, -1,-1, -1,-1
shuf_rgba_g_s1: db  0, 1, -1,-1, -1,-1,  8, 9, -1,-1, -1,-1, -1,-1, -1,-1
shuf_rgba_g_s2: db -1,-1,  2, 3, -1,-1, -1,-1, 10,11, -1,-1, -1,-1, -1,-1

shuf_rgba_b_s0: db -1,-1,  4, 5, -1,-1, -1,-1, 12,13, -1,-1, -1,-1, -1,-1
shuf_rgba_b_s1: db -1,-1, -1,-1,  6, 7, -1,-1, -1,-1, 14,15, -1,-1, -1,-1
shuf_rgba_b_s2: db  0, 1, -1,-1, -1,-1,  8, 9, -1,-1, -1,-1, -1,-1, -1,-1

shuf_rgba_a_s0: db  2, 3, -1,-1, -1,-1, 10,11, -1,-1, -1,-1, -1,-1, -1,-1
shuf_rgba_a_s1: db -1,-1,  4, 5, -1,-1, -1,-1, 12,13, -1,-1, -1,-1, -1,-1
shuf_rgba_a_s2: db -1,-1, -1,-1,  6, 7, -1,-1, -1,-1, 14,15, -1,-1, -1,-1

; 4-byte scalar constants (last!)
ALIGN 4
pd_fff_pair:    dd 0x0fff0fff

SECTION .text

%if HAVE_AVX2_EXTERNAL

;==============================================================================
; AVX2: unpack_10bit_rgb_{be,le}
; void (uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
;       const uint8_t *src, int width, int packing)
;==============================================================================
%macro UNPACK_10BIT_RGB_AVX2 2 ; %1 = suffix (be/le), %2 = is_be (1/0)
INIT_YMM avx2
cglobal dpx_unpack_10bit_rgb_%1, 6, 7, 8, dstg, dst_b, dstr, src, w, pack, t0
    test            wd, wd
    jle             .end
    vmovdqa         m6, [pd_3ff]
%if %2
    vbroadcasti128  m7, [pb_bswap32]
%endif
    cmp             packd, 1
    jne             .method_b

    cmp             wd, 16
    jl              .tail_a
.loop_a16:
    vmovdqu         m0, [srcq]
    vmovdqu         m1, [srcq + 32]
%if %2
    vpshufb         m0, m0, m7
    vpshufb         m1, m1, m7
%endif
    vpsrld          m2, m0, 22
    vpsrld          m3, m1, 22
    vpackusdw       m2, m2, m3
    vpermq          m2, m2, 0xd8
    vmovdqu         [dstrq], m2

    vpsrld          m2, m0, 12
    vpsrld          m3, m1, 12
    vpand           m2, m2, m6
    vpand           m3, m3, m6
    vpackusdw       m2, m2, m3
    vpermq          m2, m2, 0xd8
    vmovdqu         [dstgq], m2

    vpsrld          m2, m0, 2
    vpsrld          m3, m1, 2
    vpand           m2, m2, m6
    vpand           m3, m3, m6
    vpackusdw       m2, m2, m3
    vpermq          m2, m2, 0xd8
    vmovdqu         [dst_bq], m2

    add             srcq, 64
    add             dstrq, 32
    add             dstgq, 32
    add             dst_bq, 32
    sub             wd, 16
    cmp             wd, 16
    jge             .loop_a16
.tail_a:
    test            wd, wd
    jz              .end
.scalar_a:
    mov             t0d, [srcq]
%if %2
    bswap           t0d
%endif
    mov             packd, t0d
    shr             packd, 22
    mov             [dstrq], packw
    mov             packd, t0d
    shr             packd, 12
    and             packd, 0x3ff
    mov             [dstgq], packw
    shr             t0d, 2
    and             t0d, 0x3ff
    mov             [dst_bq], t0w
    add             srcq, 4
    add             dstrq, 2
    add             dstgq, 2
    add             dst_bq, 2
    dec             wd
    jnz             .scalar_a
    RET

.method_b:
    cmp             wd, 16
    jl              .tail_b
.loop_b16:
    vmovdqu         m0, [srcq]
    vmovdqu         m1, [srcq + 32]
%if %2
    vpshufb         m0, m0, m7
    vpshufb         m1, m1, m7
%endif
    vpsrld          m2, m0, 20
    vpsrld          m3, m1, 20
    vpand           m2, m2, m6
    vpand           m3, m3, m6
    vpackusdw       m2, m2, m3
    vpermq          m2, m2, 0xd8
    vmovdqu         [dstrq], m2

    vpsrld          m2, m0, 10
    vpsrld          m3, m1, 10
    vpand           m2, m2, m6
    vpand           m3, m3, m6
    vpackusdw       m2, m2, m3
    vpermq          m2, m2, 0xd8
    vmovdqu         [dstgq], m2

    vpsrld          m4, m0, 30
    vpsrld          m5, m1, 30
    vpand           m2, m0, m6
    vpand           m3, m1, m6
    vpor            m2, m2, m4
    vpor            m3, m3, m5
    vpackusdw       m2, m2, m3
    vpermq          m2, m2, 0xd8
    vmovdqu         [dst_bq], m2

    add             srcq, 64
    add             dstrq, 32
    add             dstgq, 32
    add             dst_bq, 32
    sub             wd, 16
    cmp             wd, 16
    jge             .loop_b16
.tail_b:
    test            wd, wd
    jz              .end
.scalar_b:
    mov             t0d, [srcq]
%if %2
    bswap           t0d
%endif
    mov             packd, t0d
    shr             packd, 20
    and             packd, 0x3ff
    mov             [dstrq], packw
    mov             packd, t0d
    shr             packd, 10
    and             packd, 0x3ff
    mov             [dstgq], packw
    mov             packd, t0d
    shr             packd, 30
    and             t0d, 0x3ff
    or              t0d, packd
    mov             [dst_bq], t0w
    add             srcq, 4
    add             dstrq, 2
    add             dstgq, 2
    add             dst_bq, 2
    dec             wd
    jnz             .scalar_b
.end:
    RET
%endmacro

UNPACK_10BIT_RGB_AVX2 be, 1
UNPACK_10BIT_RGB_AVX2 le, 0

;==============================================================================
; AVX2: unpack_10bit_gray_{be,le}
; void (uint16_t *dst, const uint8_t *src, int width, int packing)
;==============================================================================
%macro UNPACK_10BIT_GRAY_AVX2 2
INIT_YMM avx2
cglobal dpx_unpack_10bit_gray_%1, 4, 6, 8, dst, src, w, pack, t0, t1
    test            wd, wd
    jle             .end
    xor             t0d, t0d
    cmp             packd, 1
    sete            t0b
    add             t0d, t0d                ; shift = (packing == 1) ? 2 : 0
    vmovd           xm5, t0d
    vmovdqa         xm6, [pd_3ff]
%if %2
    vmovdqa         xm7, [pb_bswap32]
%endif
    cmp             wd, 12
    jl              .tail3
.loop12:
    vmovdqu         xm0, [srcq]
%if %2
    vpshufb         xm0, xm0, xm7
%endif
    vpsrld          xm0, xm0, xm5
    vpand           xm1, xm0, xm6
    vpsrld          xm2, xm0, 10
    vpand           xm2, xm2, xm6
    vpsrld          xm3, xm0, 20
    vpand           xm3, xm3, xm6
    vpackusdw       xm1, xm1, xm1
    vpackusdw       xm2, xm2, xm2
    vpackusdw       xm3, xm3, xm3

    vpshufb         xm4, xm1, [shuf_int_r_01_le]
    vpshufb         xm0, xm2, [shuf_int_g_01_le]
    vpor            xm4, xm4, xm0
    vpshufb         xm0, xm3, [shuf_int_b_01_le]
    vpor            xm4, xm4, xm0
    vmovdqu         [dstq], xm4

    vpshufb         xm4, xm1, [shuf_int_r_01_le + 16]
    vpshufb         xm0, xm2, [shuf_int_g_01_le + 16]
    vpor            xm4, xm4, xm0
    vpshufb         xm0, xm3, [shuf_int_b_01_le + 16]
    vpor            xm4, xm4, xm0
    vmovq           [dstq + 16], xm4

    add             srcq, 16
    add             dstq, 24
    sub             wd, 12
    cmp             wd, 12
    jge             .loop12
.tail3:
    cmp             wd, 3
    jl              .tail12
.loop3:
    mov             t1d, [srcq]
%if %2
    bswap           t1d
%endif
    cmp             packd, 1
    jne             .no_sh3
    shr             t1d, 2
.no_sh3:
    mov             t0d, t1d
    and             t0d, 0x3ff
    mov             [dstq], t0w
    mov             t0d, t1d
    shr             t0d, 10
    and             t0d, 0x3ff
    mov             [dstq + 2], t0w
    shr             t1d, 20
    and             t1d, 0x3ff
    mov             [dstq + 4], t1w
    add             srcq, 4
    add             dstq, 6
    sub             wd, 3
    cmp             wd, 3
    jge             .loop3
.tail12:
    test            wd, wd
    jz              .end
    mov             t1d, [srcq]
%if %2
    bswap           t1d
%endif
    cmp             packd, 1
    jne             .no_sh1
    shr             t1d, 2
.no_sh1:
    mov             t0d, t1d
    and             t0d, 0x3ff
    mov             [dstq], t0w
    cmp             wd, 1
    je              .end
    shr             t1d, 10
    and             t1d, 0x3ff
    mov             [dstq + 2], t1w
.end:
    RET
%endmacro

UNPACK_10BIT_GRAY_AVX2 be, 1
UNPACK_10BIT_GRAY_AVX2 le, 0

;==============================================================================
; AVX2: unpack_10bit_rgba_{be,le}
; void (uint16_t *const dst[4], const uint8_t *src, int width, int packing)
;==============================================================================
%macro UNPACK_10BIT_RGBA_AVX2 2
INIT_YMM avx2
cglobal dpx_unpack_10bit_rgba_%1, 4, 9, 8, dstarr, src, w, pack, dstg, dst_b, dstr, dsta, t0
    test            wd, wd
    jle             .end
    mov             dstgq, [dstarrq + 0]
    mov             dst_bq, [dstarrq + 8]
    mov             dstrq, [dstarrq + 16]
    mov             dstaq, [dstarrq + 24]
    vmovdqa         m6, [pd_3ff]
%if %2
    vbroadcasti128  m7, [pb_bswap32]
%endif
    cmp             wd, 6
    jl              .tail_scalar
    cmp             packd, 1
    jne             .loop6_b

.loop6_a:
    vmovdqu         m0, [srcq]
%if %2
    vpshufb         m0, m0, m7
%endif
    vpsrld          m1, m0, 22
    vpsrld          m2, m0, 12
    vpand           m2, m2, m6
    vpsrld          m3, m0, 2
    vpand           m3, m3, m6
    vpackusdw       m1, m1, m1
    vpermq          m1, m1, 0xd8            ; xm1 = s0[0..7]
    vpackusdw       m2, m2, m2
    vpermq          m2, m2, 0xd8            ; xm2 = s1[0..7]
    vpackusdw       m3, m3, m3
    vpermq          m3, m3, 0xd8            ; xm3 = s2[0..7]

    vpshufb         xm4, xm1, [shuf_rgba_r_s0]
    vpshufb         xm5, xm2, [shuf_rgba_r_s1]
    vpor            xm4, xm4, xm5
    vpshufb         xm5, xm3, [shuf_rgba_r_s2]
    vpor            xm4, xm4, xm5
    vmovq           [dstrq], xm4
    vpextrd         [dstrq + 8], xm4, 2

    vpshufb         xm4, xm1, [shuf_rgba_g_s0]
    vpshufb         xm5, xm2, [shuf_rgba_g_s1]
    vpor            xm4, xm4, xm5
    vpshufb         xm5, xm3, [shuf_rgba_g_s2]
    vpor            xm4, xm4, xm5
    vmovq           [dstgq], xm4
    vpextrd         [dstgq + 8], xm4, 2

    vpshufb         xm4, xm1, [shuf_rgba_b_s0]
    vpshufb         xm5, xm2, [shuf_rgba_b_s1]
    vpor            xm4, xm4, xm5
    vpshufb         xm5, xm3, [shuf_rgba_b_s2]
    vpor            xm4, xm4, xm5
    vmovq           [dst_bq], xm4
    vpextrd         [dst_bq + 8], xm4, 2

    vpshufb         xm4, xm1, [shuf_rgba_a_s0]
    vpshufb         xm5, xm2, [shuf_rgba_a_s1]
    vpor            xm4, xm4, xm5
    vpshufb         xm5, xm3, [shuf_rgba_a_s2]
    vpor            xm4, xm4, xm5
    vmovq           [dstaq], xm4
    vpextrd         [dstaq + 8], xm4, 2

    add             srcq, 32
    add             dstrq, 12
    add             dstgq, 12
    add             dst_bq, 12
    add             dstaq, 12
    sub             wd, 6
    cmp             wd, 6
    jge             .loop6_a
    jmp             .tail_scalar

.loop6_b:
    vmovdqu         m0, [srcq]
%if %2
    vpshufb         m0, m0, m7
%endif
    vpsrld          m1, m0, 20
    vpand           m1, m1, m6
    vpsrld          m2, m0, 10
    vpand           m2, m2, m6
    vpsrld          m4, m0, 30
    vpand           m3, m0, m6
    vpor            m3, m3, m4
    vpackusdw       m1, m1, m1
    vpermq          m1, m1, 0xd8
    vpackusdw       m2, m2, m2
    vpermq          m2, m2, 0xd8
    vpackusdw       m3, m3, m3
    vpermq          m3, m3, 0xd8

    vpshufb         xm4, xm1, [shuf_rgba_r_s0]
    vpshufb         xm5, xm2, [shuf_rgba_r_s1]
    vpor            xm4, xm4, xm5
    vpshufb         xm5, xm3, [shuf_rgba_r_s2]
    vpor            xm4, xm4, xm5
    vmovq           [dstrq], xm4
    vpextrd         [dstrq + 8], xm4, 2

    vpshufb         xm4, xm1, [shuf_rgba_g_s0]
    vpshufb         xm5, xm2, [shuf_rgba_g_s1]
    vpor            xm4, xm4, xm5
    vpshufb         xm5, xm3, [shuf_rgba_g_s2]
    vpor            xm4, xm4, xm5
    vmovq           [dstgq], xm4
    vpextrd         [dstgq + 8], xm4, 2

    vpshufb         xm4, xm1, [shuf_rgba_b_s0]
    vpshufb         xm5, xm2, [shuf_rgba_b_s1]
    vpor            xm4, xm4, xm5
    vpshufb         xm5, xm3, [shuf_rgba_b_s2]
    vpor            xm4, xm4, xm5
    vmovq           [dst_bq], xm4
    vpextrd         [dst_bq + 8], xm4, 2

    vpshufb         xm4, xm1, [shuf_rgba_a_s0]
    vpshufb         xm5, xm2, [shuf_rgba_a_s1]
    vpor            xm4, xm4, xm5
    vpshufb         xm5, xm3, [shuf_rgba_a_s2]
    vpor            xm4, xm4, xm5
    vmovq           [dstaq], xm4
    vpextrd         [dstaq + 8], xm4, 2

    add             srcq, 32
    add             dstrq, 12
    add             dstgq, 12
    add             dst_bq, 12
    add             dstaq, 12
    sub             wd, 6
    cmp             wd, 6
    jge             .loop6_b

.tail_scalar:
    test            wd, wd
    jz              .end
    cmp             packd, 1
    jne             .tail_b
.tail_a_loop:
    ; handle 3 pixels if wd >= 3, else 1 or 2
    mov             t0d, [srcq]
%if %2
    bswap           t0d
%endif
    mov             dstarrd, t0d
    shr             dstarrd, 22
    mov             [dstrq], dstarrw
    mov             dstarrd, t0d
    shr             dstarrd, 12
    and             dstarrd, 0x3ff
    mov             [dstgq], dstarrw
    shr             t0d, 2
    and             t0d, 0x3ff
    mov             [dst_bq], t0w

    mov             t0d, [srcq + 4]
%if %2
    bswap           t0d
%endif
    mov             dstarrd, t0d
    shr             dstarrd, 22
    mov             [dstaq], dstarrw
    cmp             wd, 1
    je              .end
    mov             dstarrd, t0d
    shr             dstarrd, 12
    and             dstarrd, 0x3ff
    mov             [dstrq + 2], dstarrw
    shr             t0d, 2
    and             t0d, 0x3ff
    mov             [dstgq + 2], t0w

    mov             t0d, [srcq + 8]
%if %2
    bswap           t0d
%endif
    mov             dstarrd, t0d
    shr             dstarrd, 22
    mov             [dst_bq + 2], dstarrw
    mov             dstarrd, t0d
    shr             dstarrd, 12
    and             dstarrd, 0x3ff
    mov             [dstaq + 2], dstarrw
    cmp             wd, 2
    je              .end
    shr             t0d, 2
    and             t0d, 0x3ff
    mov             [dstrq + 4], t0w

    mov             t0d, [srcq + 12]
%if %2
    bswap           t0d
%endif
    mov             dstarrd, t0d
    shr             dstarrd, 22
    mov             [dstgq + 4], dstarrw
    mov             dstarrd, t0d
    shr             dstarrd, 12
    and             dstarrd, 0x3ff
    mov             [dst_bq + 4], dstarrw
    shr             t0d, 2
    and             t0d, 0x3ff
    mov             [dstaq + 4], t0w

    add             srcq, 16
    add             dstrq, 6
    add             dstgq, 6
    add             dst_bq, 6
    add             dstaq, 6
    sub             wd, 3
    jnz             .tail_a_loop
    RET

.tail_b:
    mov             t0d, [srcq]
%if %2
    bswap           t0d
%endif
    mov             dstarrd, t0d
    shr             dstarrd, 20
    and             dstarrd, 0x3ff
    mov             [dstrq], dstarrw
    mov             dstarrd, t0d
    shr             dstarrd, 10
    and             dstarrd, 0x3ff
    mov             [dstgq], dstarrw
    mov             dstarrd, t0d
    shr             dstarrd, 30
    and             t0d, 0x3ff
    or              t0d, dstarrd
    mov             [dst_bq], t0w

    mov             t0d, [srcq + 4]
%if %2
    bswap           t0d
%endif
    mov             dstarrd, t0d
    shr             dstarrd, 20
    and             dstarrd, 0x3ff
    mov             [dstaq], dstarrw
    cmp             wd, 1
    je              .end
    mov             dstarrd, t0d
    shr             dstarrd, 10
    and             dstarrd, 0x3ff
    mov             [dstrq + 2], dstarrw
    mov             dstarrd, t0d
    shr             dstarrd, 30
    and             t0d, 0x3ff
    or              t0d, dstarrd
    mov             [dstgq + 2], t0w

    mov             t0d, [srcq + 8]
%if %2
    bswap           t0d
%endif
    mov             dstarrd, t0d
    shr             dstarrd, 20
    and             dstarrd, 0x3ff
    mov             [dst_bq + 2], dstarrw
    mov             dstarrd, t0d
    shr             dstarrd, 10
    and             dstarrd, 0x3ff
    mov             [dstaq + 2], dstarrw
    cmp             wd, 2
    je              .end
    mov             dstarrd, t0d
    shr             dstarrd, 30
    and             t0d, 0x3ff
    or              t0d, dstarrd
    mov             [dstrq + 4], t0w

    mov             t0d, [srcq + 12]
%if %2
    bswap           t0d
%endif
    mov             dstarrd, t0d
    shr             dstarrd, 20
    and             dstarrd, 0x3ff
    mov             [dstgq + 4], dstarrw
    mov             dstarrd, t0d
    shr             dstarrd, 10
    and             dstarrd, 0x3ff
    mov             [dst_bq + 4], dstarrw
    mov             dstarrd, t0d
    shr             dstarrd, 30
    and             t0d, 0x3ff
    or              t0d, dstarrd
    mov             [dstaq + 4], t0w

    add             srcq, 16
    add             dstrq, 6
    add             dstgq, 6
    add             dst_bq, 6
    add             dstaq, 6
    sub             wd, 3
    jnz             .tail_b
.end:
    RET
%endmacro

UNPACK_10BIT_RGBA_AVX2 be, 1
UNPACK_10BIT_RGBA_AVX2 le, 0

;==============================================================================
; AVX2: unpack_12bit_rgb_padded_{be,le}
; void (uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
;       const uint8_t *src, int width, int packing)
;==============================================================================
%macro UNPACK_12BIT_RGB_PADDED_AVX2 2
INIT_YMM avx2
cglobal dpx_unpack_12bit_rgb_padded_%1, 6, 7, 10, dstg, dst_b, dstr, src, w, pack, t0
    test            wd, wd
    jle             .end
    cmp             wd, 8
    jl              .tail
    vmovdqa         m6, [shuf_deint_r_01_%1]
    vmovdqa         m7, [shuf_deint_g_01_%1]
    vmovdqa         m8, [shuf_deint_b_01_%1]
    vmovdqa         xm9, [pw_fff]
    cmp             packd, 1
    jne             .loop8_p2
.loop8_p1:
    vmovdqu         m0, [srcq]
    vmovdqu         xm1, [srcq + 32]

    vpshufb         m2, m0, m6
    vextracti128    xm3, m2, 1
    vpshufb         xm4, xm1, [shuf_deint_r_2_%1]
    vpor            xm2, xm2, xm3
    vpor            xm2, xm2, xm4
    vpsrlw          xm2, xm2, 4
    vmovdqu         [dstrq], xm2

    vpshufb         m2, m0, m7
    vextracti128    xm3, m2, 1
    vpshufb         xm4, xm1, [shuf_deint_g_2_%1]
    vpor            xm2, xm2, xm3
    vpor            xm2, xm2, xm4
    vpsrlw          xm2, xm2, 4
    vmovdqu         [dstgq], xm2

    vpshufb         m2, m0, m8
    vextracti128    xm3, m2, 1
    vpshufb         xm4, xm1, [shuf_deint_b_2_%1]
    vpor            xm2, xm2, xm3
    vpor            xm2, xm2, xm4
    vpsrlw          xm2, xm2, 4
    vmovdqu         [dst_bq], xm2

    add             srcq, 48
    add             dstrq, 16
    add             dstgq, 16
    add             dst_bq, 16
    sub             wd, 8
    cmp             wd, 8
    jge             .loop8_p1
    jmp             .tail

.loop8_p2:
    vmovdqu         m0, [srcq]
    vmovdqu         xm1, [srcq + 32]

    vpshufb         m2, m0, m6
    vextracti128    xm3, m2, 1
    vpshufb         xm4, xm1, [shuf_deint_r_2_%1]
    vpor            xm2, xm2, xm3
    vpor            xm2, xm2, xm4
    vpand           xm2, xm2, xm9
    vmovdqu         [dstrq], xm2

    vpshufb         m2, m0, m7
    vextracti128    xm3, m2, 1
    vpshufb         xm4, xm1, [shuf_deint_g_2_%1]
    vpor            xm2, xm2, xm3
    vpor            xm2, xm2, xm4
    vpand           xm2, xm2, xm9
    vmovdqu         [dstgq], xm2

    vpshufb         m2, m0, m8
    vextracti128    xm3, m2, 1
    vpshufb         xm4, xm1, [shuf_deint_b_2_%1]
    vpor            xm2, xm2, xm3
    vpor            xm2, xm2, xm4
    vpand           xm2, xm2, xm9
    vmovdqu         [dst_bq], xm2

    add             srcq, 48
    add             dstrq, 16
    add             dstgq, 16
    add             dst_bq, 16
    sub             wd, 8
    cmp             wd, 8
    jge             .loop8_p2

.tail:
    test            wd, wd
    jz              .end
    cmp             packd, 1
    jne             .tail_p2
.tail_p1:
    movzx           t0d, word [srcq]
%if %2
    rol             t0w, 8
%endif
    shr             t0d, 4
    mov             [dstrq], t0w
    movzx           t0d, word [srcq + 2]
%if %2
    rol             t0w, 8
%endif
    shr             t0d, 4
    mov             [dstgq], t0w
    movzx           t0d, word [srcq + 4]
%if %2
    rol             t0w, 8
%endif
    shr             t0d, 4
    mov             [dst_bq], t0w
    add             srcq, 6
    add             dstrq, 2
    add             dstgq, 2
    add             dst_bq, 2
    dec             wd
    jnz             .tail_p1
    RET

.tail_p2:
    movzx           t0d, word [srcq]
%if %2
    rol             t0w, 8
%endif
    and             t0d, 0xfff
    mov             [dstrq], t0w
    movzx           t0d, word [srcq + 2]
%if %2
    rol             t0w, 8
%endif
    and             t0d, 0xfff
    mov             [dstgq], t0w
    movzx           t0d, word [srcq + 4]
%if %2
    rol             t0w, 8
%endif
    and             t0d, 0xfff
    mov             [dst_bq], t0w
    add             srcq, 6
    add             dstrq, 2
    add             dstgq, 2
    add             dst_bq, 2
    dec             wd
    jnz             .tail_p2
.end:
    RET
%endmacro

UNPACK_12BIT_RGB_PADDED_AVX2 be, 1
UNPACK_12BIT_RGB_PADDED_AVX2 le, 0

;==============================================================================
; AVX2: unpack_12bit_rgb_packed_{be,le}
; void (uint16_t *dst_g, uint16_t *dst_b, uint16_t *dst_r,
;       const uint8_t *src, int width)
;==============================================================================
%macro UNPACK_12BIT_RGB_PACKED_AVX2 2
INIT_YMM avx2
cglobal dpx_unpack_12bit_rgb_packed_%1, 5, 8, 10, dstg, dst_b, dstr, src, w, t0, t1, t2
    test            wd, wd
    jle             .end
    cmp             wd, 8
    jl              .tail
    vbroadcasti128  m6, [shuf_12to16_%1]
    vmovdqa         xm7, [shuf_12to16_off4_%1]
    vmovdqa         m8, [pw_fff]
.loop8:
    vmovdqu         xm0, [srcq]
    vinserti128     m0, m0, [srcq + 12], 1
    vmovdqu         xm1, [srcq + 20]        ; bytes 20..35 (chunk2 starts at +4)

    vpshufb         m0, m0, m6
    vpsrlw          m2, m0, 4
    vpblendw        m0, m0, m2, 0xaa
    vpand           m0, m0, m8              ; m0 = [s0..s7 | s8..s15]

    vpshufb         xm1, xm1, xm7
    vpsrlw          xm2, xm1, 4
    vpblendw        xm1, xm1, xm2, 0xaa
    vpand           xm1, xm1, xm8           ; xm1 = [s16..s23]

    vpshufb         m2, m0, [shuf_deint_r_01_le]
    vextracti128    xm3, m2, 1
    vpshufb         xm4, xm1, [shuf_deint_r_2_le]
    vpor            xm2, xm2, xm3
    vpor            xm2, xm2, xm4
    vmovdqu         [dstrq], xm2

    vpshufb         m2, m0, [shuf_deint_g_01_le]
    vextracti128    xm3, m2, 1
    vpshufb         xm4, xm1, [shuf_deint_g_2_le]
    vpor            xm2, xm2, xm3
    vpor            xm2, xm2, xm4
    vmovdqu         [dstgq], xm2

    vpshufb         m2, m0, [shuf_deint_b_01_le]
    vextracti128    xm3, m2, 1
    vpshufb         xm4, xm1, [shuf_deint_b_2_le]
    vpor            xm2, xm2, xm3
    vpor            xm2, xm2, xm4
    vmovdqu         [dst_bq], xm2

    add             srcq, 36
    add             dstrq, 16
    add             dstgq, 16
    add             dst_bq, 16
    sub             wd, 8
    cmp             wd, 8
    jge             .loop8

.tail:
    test            wd, wd
    jz              .end
    ; Scalar tail for 1..7 remaining pixels (reads exact number of 32-bit words)
    ; Pixel 0: R=w0&FFF, G=(w0>>12)&FFF, B=((w0>>24)|(w1<<8))&FFF
    mov             t0d, [srcq]
    mov             t1d, [srcq + 4]
%if %2
    bswap           t0d
    bswap           t1d
%endif
    mov             t2d, t0d
    and             t2d, 0xfff
    mov             [dstrq], t2w
    mov             t2d, t0d
    shr             t2d, 12
    and             t2d, 0xfff
    mov             [dstgq], t2w
    shr             t0d, 24
    mov             t2d, t1d
    shl             t2d, 8
    or              t0d, t2d
    and             t0d, 0xfff
    mov             [dst_bq], t0w
    cmp             wd, 1
    je              .end

    ; Pixel 1: R=(w1>>4)&FFF, G=(w1>>16)&FFF, B=((w1>>28)|(w2<<4))&FFF
    mov             t2d, t1d
    shr             t2d, 4
    and             t2d, 0xfff
    mov             [dstrq + 2], t2w
    mov             t2d, t1d
    shr             t2d, 16
    and             t2d, 0xfff
    mov             [dstgq + 2], t2w
    mov             t0d, [srcq + 8]
%if %2
    bswap           t0d
%endif
    shr             t1d, 28
    mov             t2d, t0d
    shl             t2d, 4
    or              t1d, t2d
    and             t1d, 0xfff
    mov             [dst_bq + 2], t1w
    cmp             wd, 2
    je              .end

    ; Pixel 2: R=(w2>>8)&FFF, G=w2>>20, B=w3&FFF
    mov             t2d, t0d
    shr             t2d, 8
    and             t2d, 0xfff
    mov             [dstrq + 4], t2w
    shr             t0d, 20
    mov             [dstgq + 4], t0w
    mov             t0d, [srcq + 12]
%if %2
    bswap           t0d
%endif
    mov             t2d, t0d
    and             t2d, 0xfff
    mov             [dst_bq + 4], t2w
    cmp             wd, 3
    je              .end

    ; Pixel 3: R=(w3>>12)&FFF, G=((w3>>24)|(w4<<8))&FFF, B=(w4>>4)&FFF
    mov             t2d, t0d
    shr             t2d, 12
    and             t2d, 0xfff
    mov             [dstrq + 6], t2w
    mov             t1d, [srcq + 16]
%if %2
    bswap           t1d
%endif
    shr             t0d, 24
    mov             t2d, t1d
    shl             t2d, 8
    or              t0d, t2d
    and             t0d, 0xfff
    mov             [dstgq + 6], t0w
    mov             t2d, t1d
    shr             t2d, 4
    and             t2d, 0xfff
    mov             [dst_bq + 6], t2w
    cmp             wd, 4
    je              .end

    ; Pixel 4: R=(w4>>16)&FFF, G=((w4>>28)|(w5<<4))&FFF, B=(w5>>8)&FFF
    mov             t2d, t1d
    shr             t2d, 16
    and             t2d, 0xfff
    mov             [dstrq + 8], t2w
    mov             t0d, [srcq + 20]
%if %2
    bswap           t0d
%endif
    shr             t1d, 28
    mov             t2d, t0d
    shl             t2d, 4
    or              t1d, t2d
    and             t1d, 0xfff
    mov             [dstgq + 8], t1w
    mov             t2d, t0d
    shr             t2d, 8
    and             t2d, 0xfff
    mov             [dst_bq + 8], t2w
    cmp             wd, 5
    je              .end

    ; Pixel 5: R=w5>>20, G=w6&FFF, B=(w6>>12)&FFF
    shr             t0d, 20
    mov             [dstrq + 10], t0w
    mov             t0d, [srcq + 24]
%if %2
    bswap           t0d
%endif
    mov             t2d, t0d
    and             t2d, 0xfff
    mov             [dstgq + 10], t2w
    mov             t2d, t0d
    shr             t2d, 12
    and             t2d, 0xfff
    mov             [dst_bq + 10], t2w
    cmp             wd, 6
    je              .end

    ; Pixel 6: R=((w6>>24)|(w7<<8))&FFF, G=(w7>>4)&FFF, B=(w7>>16)&FFF
    mov             t1d, [srcq + 28]
%if %2
    bswap           t1d
%endif
    shr             t0d, 24
    mov             t2d, t1d
    shl             t2d, 8
    or              t0d, t2d
    and             t0d, 0xfff
    mov             [dstrq + 12], t0w
    mov             t2d, t1d
    shr             t2d, 4
    and             t2d, 0xfff
    mov             [dstgq + 12], t2w
    shr             t1d, 16
    and             t1d, 0xfff
    mov             [dst_bq + 12], t1w
.end:
    RET
%endmacro

UNPACK_12BIT_RGB_PACKED_AVX2 be, 1
UNPACK_12BIT_RGB_PACKED_AVX2 le, 0

;==============================================================================
; AVX2: pack_gbrp10_{be,le}
; void (uint8_t *dst, const uint16_t *src_g, const uint16_t *src_b,
;       const uint16_t *src_r, int width)
;==============================================================================
%macro PACK_GBRP10_AVX2 2
INIT_YMM avx2
cglobal dpx_pack_gbrp10_%1, 5, 7, 5, dst, srcg, src_b, srcr, w, t0, t1
    test            wd, wd
    jle             .end
%if %2
    vmovdqa         xm3, [pb_bswap16]
    vbroadcasti128  m4, [pb_bswap32]
%endif
    cmp             wd, 8
    jl              .tail
.loop8:
    vmovdqu         xm0, [srcrq]
    vmovdqu         xm1, [srcgq]
    vmovdqu         xm2, [src_bq]
%if %2
    vpshufb         xm0, xm0, xm3
    vpshufb         xm1, xm1, xm3
    vpshufb         xm2, xm2, xm3
%endif
    vpmovzxwd       m0, xm0
    vpmovzxwd       m1, xm1
    vpmovzxwd       m2, xm2
    vpslld          m0, m0, 22
    vpslld          m1, m1, 12
    vpslld          m2, m2, 2
    vpor            m0, m0, m1
    vpor            m0, m0, m2
%if %2
    vpshufb         m0, m0, m4
%endif
    vmovdqu         [dstq], m0
    add             srcrq, 16
    add             srcgq, 16
    add             src_bq, 16
    add             dstq, 32
    sub             wd, 8
    cmp             wd, 8
    jge             .loop8
.tail:
    test            wd, wd
    jz              .end
.scalar:
    movzx           t0d, word [srcrq]
    movzx           t1d, word [srcgq]
%if %2
    rol             t0w, 8
    rol             t1w, 8
%endif
    shl             t0d, 22
    shl             t1d, 12
    or              t0d, t1d
    movzx           t1d, word [src_bq]
%if %2
    rol             t1w, 8
%endif
    shl             t1d, 2
    or              t0d, t1d
%if %2
    bswap           t0d
%endif
    mov             [dstq], t0d
    add             srcrq, 2
    add             srcgq, 2
    add             src_bq, 2
    add             dstq, 4
    dec             wd
    jnz             .scalar
.end:
    RET
%endmacro

PACK_GBRP10_AVX2 be, 1
PACK_GBRP10_AVX2 le, 0

;==============================================================================
; AVX2: pack_rgb48_10bit_{be,le}
; void (uint8_t *dst, const uint8_t *src, int width)
;==============================================================================
%macro PACK_RGB48_10BIT_AVX2 2
INIT_YMM avx2
cglobal dpx_pack_rgb48_10bit_%1, 3, 5, 10, dst, src, w, t0, t1
    test            wd, wd
    jle             .end
    cmp             wd, 8
    jl              .tail
    vmovdqa         m6, [shuf_deint_r_01_%1]
    vmovdqa         m7, [shuf_deint_g_01_%1]
    vmovdqa         m8, [shuf_deint_b_01_%1]
%if %2
    vbroadcasti128  m9, [pb_bswap32]
%endif
.loop8:
    vmovdqu         m0, [srcq]
    vmovdqu         xm1, [srcq + 32]

    vpshufb         m2, m0, m6
    vextracti128    xm3, m2, 1
    vpshufb         xm4, xm1, [shuf_deint_r_2_%1]
    vpor            xm2, xm2, xm3
    vpor            xm2, xm2, xm4
    vpsrlw          xm2, xm2, 6
    vpmovzxwd       m2, xm2
    vpslld          m2, m2, 22

    vpshufb         m3, m0, m7
    vextracti128    xm4, m3, 1
    vpshufb         xm5, xm1, [shuf_deint_g_2_%1]
    vpor            xm3, xm3, xm4
    vpor            xm3, xm3, xm5
    vpsrlw          xm3, xm3, 6
    vpmovzxwd       m3, xm3
    vpslld          m3, m3, 12
    vpor            m2, m2, m3

    vpshufb         m3, m0, m8
    vextracti128    xm4, m3, 1
    vpshufb         xm5, xm1, [shuf_deint_b_2_%1]
    vpor            xm3, xm3, xm4
    vpor            xm3, xm3, xm5
    vpsrlw          xm3, xm3, 6
    vpmovzxwd       m3, xm3
    vpslld          m3, m3, 2
    vpor            m2, m2, m3
%if %2
    vpshufb         m2, m2, m9
%endif
    vmovdqu         [dstq], m2
    add             srcq, 48
    add             dstq, 32
    sub             wd, 8
    cmp             wd, 8
    jge             .loop8
.tail:
    test            wd, wd
    jz              .end
.scalar:
    movzx           t0d, word [srcq]
    movzx           t1d, word [srcq + 2]
%if %2
    rol             t0w, 8
    rol             t1w, 8
%endif
    and             t0d, 0xffc0
    and             t1d, 0xffc0
    shl             t0d, 16
    shl             t1d, 6
    or              t0d, t1d
    movzx           t1d, word [srcq + 4]
%if %2
    rol             t1w, 8
%endif
    and             t1d, 0xffc0
    shr             t1d, 4
    or              t0d, t1d
%if %2
    bswap           t0d
%endif
    mov             [dstq], t0d
    add             srcq, 6
    add             dstq, 4
    dec             wd
    jnz             .scalar
.end:
    RET
%endmacro

PACK_RGB48_10BIT_AVX2 be, 1
PACK_RGB48_10BIT_AVX2 le, 0

;==============================================================================
; AVX2: pack_gbrp12_{be,le}
; void (uint8_t *dst, const uint16_t *src_g, const uint16_t *src_b,
;       const uint16_t *src_r, int width)
;==============================================================================
%macro PACK_GBRP12_AVX2 2
INIT_YMM avx2
cglobal dpx_pack_gbrp12_%1, 5, 6, 10, dst, srcg, src_b, srcr, w, t0
    test            wd, wd
    jle             .end
    cmp             wd, 8
    jl              .tail
    vmovdqa         m6, [shuf_int_r_01_%1]
    vmovdqa         m7, [shuf_int_g_01_%1]
    vmovdqa         m8, [shuf_int_b_01_%1]
%if %2
    vmovdqa         xm9, [pb_bswap16]
%endif
.loop8:
    vmovdqu         xm0, [srcrq]
    vmovdqu         xm1, [srcgq]
    vmovdqu         xm2, [src_bq]
%if %2
    vpshufb         xm0, xm0, xm9
    vpshufb         xm1, xm1, xm9
    vpshufb         xm2, xm2, xm9
%endif
    vpsllw          xm0, xm0, 4
    vpsllw          xm1, xm1, 4
    vpsllw          xm2, xm2, 4

    vinserti128     m3, m0, xm0, 1
    vinserti128     m4, m1, xm1, 1
    vinserti128     m5, m2, xm2, 1
    vpshufb         m3, m3, m6
    vpshufb         m4, m4, m7
    vpshufb         m5, m5, m8
    vpor            m3, m3, m4
    vpor            m3, m3, m5
    vmovdqu         [dstq], m3

    vpshufb         xm0, xm0, [shuf_int_r_2_%1]
    vpshufb         xm1, xm1, [shuf_int_g_2_%1]
    vpshufb         xm2, xm2, [shuf_int_b_2_%1]
    vpor            xm0, xm0, xm1
    vpor            xm0, xm0, xm2
    vmovdqu         [dstq + 32], xm0

    add             srcrq, 16
    add             srcgq, 16
    add             src_bq, 16
    add             dstq, 48
    sub             wd, 8
    cmp             wd, 8
    jge             .loop8
.tail:
    test            wd, wd
    jz              .end
.scalar:
    movzx           t0d, word [srcrq]
%if %2
    rol             t0w, 8
%endif
    shl             t0d, 4
%if %2
    rol             t0w, 8
%endif
    mov             [dstq], t0w
    movzx           t0d, word [srcgq]
%if %2
    rol             t0w, 8
%endif
    shl             t0d, 4
%if %2
    rol             t0w, 8
%endif
    mov             [dstq + 2], t0w
    movzx           t0d, word [src_bq]
%if %2
    rol             t0w, 8
%endif
    shl             t0d, 4
%if %2
    rol             t0w, 8
%endif
    mov             [dstq + 4], t0w
    add             srcrq, 2
    add             srcgq, 2
    add             src_bq, 2
    add             dstq, 6
    dec             wd
    jnz             .scalar
.end:
    RET
%endmacro

PACK_GBRP12_AVX2 be, 1
PACK_GBRP12_AVX2 le, 0

%endif ; HAVE_AVX2_EXTERNAL

;==============================================================================
; AVX-512 (Skylake-X: AVX-512F + BW + DQ + VL)
;==============================================================================
%if HAVE_AVX512_EXTERNAL

;------------------------------------------------------------------------------
; AVX-512: unpack_10bit_rgb_{be,le}
;------------------------------------------------------------------------------
%macro UNPACK_10BIT_RGB_AVX512 2
INIT_ZMM avx512
cglobal dpx_unpack_10bit_rgb_%1, 6, 7, 5, dstg, dst_b, dstr, src, w, pack, t0
    test             wd, wd
    jle              .end
    vpbroadcastd     m3, [pd_3ff]
%if %2
    vbroadcasti32x4  m4, [pb_bswap32]
%endif
    cmp              packd, 1
    jne              .method_b

    cmp              wd, 16
    jl               .tail_a
.loop_a16:
    vmovdqu32        m0, [srcq]
%if %2
    vpshufb          m0, m0, m4
%endif
    vpsrld           m1, m0, 22
    vpmovdw          [dstrq], m1
    vpsrld           m1, m0, 12
    vpandd           m1, m1, m3
    vpmovdw          [dstgq], m1
    vpsrld           m1, m0, 2
    vpandd           m1, m1, m3
    vpmovdw          [dst_bq], m1
    add              srcq, 64
    add              dstrq, 32
    add              dstgq, 32
    add              dst_bq, 32
    sub              wd, 16
    cmp              wd, 16
    jge              .loop_a16
.tail_a:
    test             wd, wd
    jz               .end
    lea              t0q, [pw_mask16]
    mov              wd, wd
    kmovw            k1, [t0q + wq*2]
    vmovdqu32        m0{k1}{z}, [srcq]
%if %2
    vpshufb          m0, m0, m4
%endif
    vpsrld           m1, m0, 22
    vpmovdw          [dstrq]{k1}, m1
    vpsrld           m1, m0, 12
    vpandd           m1, m1, m3
    vpmovdw          [dstgq]{k1}, m1
    vpsrld           m1, m0, 2
    vpandd           m1, m1, m3
    vpmovdw          [dst_bq]{k1}, m1
    RET

.method_b:
    cmp              wd, 16
    jl               .tail_b
.loop_b16:
    vmovdqu32        m0, [srcq]
%if %2
    vpshufb          m0, m0, m4
%endif
    vpsrld           m1, m0, 20
    vpandd           m1, m1, m3
    vpmovdw          [dstrq], m1
    vpsrld           m1, m0, 10
    vpandd           m1, m1, m3
    vpmovdw          [dstgq], m1
    vpsrld           m1, m0, 30
    vpandd           m2, m0, m3
    vpord            m1, m1, m2
    vpmovdw          [dst_bq], m1
    add              srcq, 64
    add              dstrq, 32
    add              dstgq, 32
    add              dst_bq, 32
    sub              wd, 16
    cmp              wd, 16
    jge              .loop_b16
.tail_b:
    test             wd, wd
    jz               .end
    lea              t0q, [pw_mask16]
    mov              wd, wd
    kmovw            k1, [t0q + wq*2]
    vmovdqu32        m0{k1}{z}, [srcq]
%if %2
    vpshufb          m0, m0, m4
%endif
    vpsrld           m1, m0, 20
    vpandd           m1, m1, m3
    vpmovdw          [dstrq]{k1}, m1
    vpsrld           m1, m0, 10
    vpandd           m1, m1, m3
    vpmovdw          [dstgq]{k1}, m1
    vpsrld           m1, m0, 30
    vpandd           m2, m0, m3
    vpord            m1, m1, m2
    vpmovdw          [dst_bq]{k1}, m1
.end:
    RET
%endmacro

UNPACK_10BIT_RGB_AVX512 be, 1
UNPACK_10BIT_RGB_AVX512 le, 0

;------------------------------------------------------------------------------
; AVX-512: unpack_10bit_gray_{be,le}
;------------------------------------------------------------------------------
%macro UNPACK_10BIT_GRAY_AVX512 2
INIT_ZMM avx512
cglobal dpx_unpack_10bit_gray_%1, 4, 6, 9, dst, src, w, pack, t0, t1
    test             wd, wd
    jle              .end
    xor              t0d, t0d
    cmp              packd, 1
    sete             t0b
    add              t0d, t0d
    vmovd            xm5, t0d
    vpbroadcastd     m6, [pd_3ff]
%if %2
    vbroadcasti32x4  m7, [pb_bswap32]
%endif
    cmp              wd, 48
    jl               .tail3
    vmovdqa64        m8, [pw_interleave16_0]
.loop48:
    vmovdqu32        m0, [srcq]
%if %2
    vpshufb          m0, m0, m7
%endif
    vpsrld           m0, m0, xm5
    vpandd           m1, m0, m6
    vpmovdw          ym1, m1
    vpsrld           m2, m0, 10
    vpandd           m2, m2, m6
    vpmovdw          ym2, m2
    vpsrld           m3, m0, 20
    vpandd           m3, m3, m6
    vpmovdw          ym3, m3
    vinserti64x4     m1, m1, ym2, 1         ; [s0_0..15 | s1_0..15]

    vmovdqa64        m4, m8
    vpermi2w         m4, m1, m3
    vmovdqu16        [dstq], m4
    vmovdqa64        m4, [pw_interleave16_1]
    vpermi2w         m4, m1, m3
    vmovdqu16        [dstq + 64], ym4

    add              srcq, 64
    add              dstq, 96
    sub              wd, 48
    cmp              wd, 48
    jge              .loop48
.tail3:
    cmp              wd, 3
    jl               .tail12
.loop3:
    mov              t1d, [srcq]
%if %2
    bswap            t1d
%endif
    cmp              packd, 1
    jne              .no_sh3
    shr              t1d, 2
.no_sh3:
    mov              t0d, t1d
    and              t0d, 0x3ff
    mov              [dstq], t0w
    mov              t0d, t1d
    shr              t0d, 10
    and              t0d, 0x3ff
    mov              [dstq + 2], t0w
    shr              t1d, 20
    and              t1d, 0x3ff
    mov              [dstq + 4], t1w
    add              srcq, 4
    add              dstq, 6
    sub              wd, 3
    cmp              wd, 3
    jge              .loop3
.tail12:
    test             wd, wd
    jz               .end
    mov              t1d, [srcq]
%if %2
    bswap            t1d
%endif
    cmp              packd, 1
    jne              .no_sh1
    shr              t1d, 2
.no_sh1:
    mov              t0d, t1d
    and              t0d, 0x3ff
    mov              [dstq], t0w
    cmp              wd, 1
    je               .end
    shr              t1d, 10
    and              t1d, 0x3ff
    mov              [dstq + 2], t1w
.end:
    RET
%endmacro

UNPACK_10BIT_GRAY_AVX512 be, 1
UNPACK_10BIT_GRAY_AVX512 le, 0

;------------------------------------------------------------------------------
; AVX-512: unpack_10bit_rgba_{be,le}
;------------------------------------------------------------------------------
%macro UNPACK_10BIT_RGBA_AVX512 2
INIT_ZMM avx512
cglobal dpx_unpack_10bit_rgba_%1, 4, 9, 9, dstarr, src, w, pack, dstg, dst_b, dstr, dsta, t0
    test             wd, wd
    jle              .end
    mov              dstgq, [dstarrq + 0]
    mov              dst_bq, [dstarrq + 8]
    mov              dstrq, [dstarrq + 16]
    mov              dstaq, [dstarrq + 24]
    cmp              wd, 12
    jl               .tail_scalar
    vpbroadcastd     m5, [pd_3ff]
%if %2
    vbroadcasti32x4  m6, [pb_bswap32]
%endif
    vmovdqa64        m7, [pw_rgba12_rg]
    vmovdqa64        m8, [pw_rgba12_ba]
    mov              t0d, 0x0fff
    kmovw            k1, t0d
    cmp              packd, 1
    jne              .loop12_b
.loop12_a:
    vmovdqu32        m0, [srcq]
%if %2
    vpshufb          m0, m0, m6
%endif
    vpsrld           m1, m0, 22
    vpmovdw          ym1, m1
    vpsrld           m2, m0, 12
    vpandd           m2, m2, m5
    vpmovdw          ym2, m2
    vpsrld           m3, m0, 2
    vpandd           m3, m3, m5
    vpmovdw          ym3, m3
    vinserti64x4     m1, m1, ym2, 1

    vmovdqa64        m4, m7
    vpermi2w         m4, m1, m3
    vmovdqu16        [dstrq]{k1}, ym4
    vextracti64x4    ym2, m4, 1
    vmovdqu16        [dstgq]{k1}, ym2

    vmovdqa64        m4, m8
    vpermi2w         m4, m1, m3
    vmovdqu16        [dst_bq]{k1}, ym4
    vextracti64x4    ym2, m4, 1
    vmovdqu16        [dstaq]{k1}, ym2

    add              srcq, 64
    add              dstrq, 24
    add              dstgq, 24
    add              dst_bq, 24
    add              dstaq, 24
    sub              wd, 12
    cmp              wd, 12
    jge              .loop12_a
    jmp              .tail_scalar

.loop12_b:
    vmovdqu32        m0, [srcq]
%if %2
    vpshufb          m0, m0, m6
%endif
    vpsrld           m1, m0, 20
    vpandd           m1, m1, m5
    vpmovdw          ym1, m1
    vpsrld           m2, m0, 10
    vpandd           m2, m2, m5
    vpmovdw          ym2, m2
    vpsrld           m4, m0, 30
    vpandd           m3, m0, m5
    vpord            m3, m3, m4
    vpmovdw          ym3, m3
    vinserti64x4     m1, m1, ym2, 1

    vmovdqa64        m4, m7
    vpermi2w         m4, m1, m3
    vmovdqu16        [dstrq]{k1}, ym4
    vextracti64x4    ym2, m4, 1
    vmovdqu16        [dstgq]{k1}, ym2

    vmovdqa64        m4, m8
    vpermi2w         m4, m1, m3
    vmovdqu16        [dst_bq]{k1}, ym4
    vextracti64x4    ym2, m4, 1
    vmovdqu16        [dstaq]{k1}, ym2

    add              srcq, 64
    add              dstrq, 24
    add              dstgq, 24
    add              dst_bq, 24
    add              dstaq, 24
    sub              wd, 12
    cmp              wd, 12
    jge              .loop12_b

.tail_scalar:
    test             wd, wd
    jz               .end
    cmp              packd, 1
    jne              .tail_b
.tail_a:
    mov              t0d, [srcq]
%if %2
    bswap            t0d
%endif
    mov              dstarrd, t0d
    shr              dstarrd, 22
    mov              [dstrq], dstarrw
    mov              dstarrd, t0d
    shr              dstarrd, 12
    and              dstarrd, 0x3ff
    mov              [dstgq], dstarrw
    shr              t0d, 2
    and              t0d, 0x3ff
    mov              [dst_bq], t0w
    mov              t0d, [srcq + 4]
%if %2
    bswap            t0d
%endif
    mov              dstarrd, t0d
    shr              dstarrd, 22
    mov              [dstaq], dstarrw
    cmp              wd, 1
    je               .end
    mov              dstarrd, t0d
    shr              dstarrd, 12
    and              dstarrd, 0x3ff
    mov              [dstrq + 2], dstarrw
    shr              t0d, 2
    and              t0d, 0x3ff
    mov              [dstgq + 2], t0w
    mov              t0d, [srcq + 8]
%if %2
    bswap            t0d
%endif
    mov              dstarrd, t0d
    shr              dstarrd, 22
    mov              [dst_bq + 2], dstarrw
    mov              dstarrd, t0d
    shr              dstarrd, 12
    and              dstarrd, 0x3ff
    mov              [dstaq + 2], dstarrw
    cmp              wd, 2
    je               .end
    shr              t0d, 2
    and              t0d, 0x3ff
    mov              [dstrq + 4], t0w
    mov              t0d, [srcq + 12]
%if %2
    bswap            t0d
%endif
    mov              dstarrd, t0d
    shr              dstarrd, 22
    mov              [dstgq + 4], dstarrw
    mov              dstarrd, t0d
    shr              dstarrd, 12
    and              dstarrd, 0x3ff
    mov              [dst_bq + 4], dstarrw
    shr              t0d, 2
    and              t0d, 0x3ff
    mov              [dstaq + 4], t0w
    add              srcq, 16
    add              dstrq, 6
    add              dstgq, 6
    add              dst_bq, 6
    add              dstaq, 6
    sub              wd, 3
    jnz              .tail_a
    RET

.tail_b:
    mov              t0d, [srcq]
%if %2
    bswap            t0d
%endif
    mov              dstarrd, t0d
    shr              dstarrd, 20
    and              dstarrd, 0x3ff
    mov              [dstrq], dstarrw
    mov              dstarrd, t0d
    shr              dstarrd, 10
    and              dstarrd, 0x3ff
    mov              [dstgq], dstarrw
    mov              dstarrd, t0d
    shr              dstarrd, 30
    and              t0d, 0x3ff
    or               t0d, dstarrd
    mov              [dst_bq], t0w
    mov              t0d, [srcq + 4]
%if %2
    bswap            t0d
%endif
    mov              dstarrd, t0d
    shr              dstarrd, 20
    and              dstarrd, 0x3ff
    mov              [dstaq], dstarrw
    cmp              wd, 1
    je               .end
    mov              dstarrd, t0d
    shr              dstarrd, 10
    and              dstarrd, 0x3ff
    mov              [dstrq + 2], dstarrw
    mov              dstarrd, t0d
    shr              dstarrd, 30
    and              t0d, 0x3ff
    or               t0d, dstarrd
    mov              [dstgq + 2], t0w
    mov              t0d, [srcq + 8]
%if %2
    bswap            t0d
%endif
    mov              dstarrd, t0d
    shr              dstarrd, 20
    and              dstarrd, 0x3ff
    mov              [dst_bq + 2], dstarrw
    mov              dstarrd, t0d
    shr              dstarrd, 10
    and              dstarrd, 0x3ff
    mov              [dstaq + 2], dstarrw
    cmp              wd, 2
    je               .end
    mov              dstarrd, t0d
    shr              dstarrd, 30
    and              t0d, 0x3ff
    or               t0d, dstarrd
    mov              [dstrq + 4], t0w
    mov              t0d, [srcq + 12]
%if %2
    bswap            t0d
%endif
    mov              dstarrd, t0d
    shr              dstarrd, 20
    and              dstarrd, 0x3ff
    mov              [dstgq + 4], dstarrw
    mov              dstarrd, t0d
    shr              dstarrd, 10
    and              dstarrd, 0x3ff
    mov              [dst_bq + 4], dstarrw
    mov              dstarrd, t0d
    shr              dstarrd, 30
    and              t0d, 0x3ff
    or               t0d, dstarrd
    mov              [dstaq + 4], t0w
    add              srcq, 16
    add              dstrq, 6
    add              dstgq, 6
    add              dst_bq, 6
    add              dstaq, 6
    sub              wd, 3
    jnz              .tail_b
.end:
    RET
%endmacro

UNPACK_10BIT_RGBA_AVX512 be, 1
UNPACK_10BIT_RGBA_AVX512 le, 0

;------------------------------------------------------------------------------
; AVX-512: unpack_12bit_rgb_padded_{be,le}
;------------------------------------------------------------------------------
%macro UNPACK_12BIT_RGB_PADDED_AVX512 2
INIT_ZMM avx512
cglobal dpx_unpack_12bit_rgb_padded_%1, 6, 7, 8, dstg, dst_b, dstr, src, w, pack, t0
    test             wd, wd
    jle              .end
    cmp              wd, 16
    jl               .tail
    vmovdqa64        m4, [pw_deint16_rg]
    vmovdqa64        m5, [pw_deint16_b]
    vpbroadcastd     m6, [pd_fff_pair]
%if %2
    vbroadcasti32x4  m7, [pb_bswap16]
%endif
    cmp              packd, 1
    jne              .loop16_p2
.loop16_p1:
    vmovdqu16        m0, [srcq]
    vmovdqu16        ym1, [srcq + 64]
    vmovdqa64        m2, m4
    vmovdqa64        m3, m5
    vpermi2w         m2, m0, m1
    vpermi2w         m3, m0, m1
%if %2
    vpshufb          m2, m2, m7
    vpshufb          ym3, ym3, ym7
%endif
    vpsrlw           m2, m2, 4
    vpsrlw           ym3, ym3, 4
    vmovdqu16        [dstrq], ym2
    vextracti64x4    [dstgq], m2, 1
    vmovdqu16        [dst_bq], ym3
    add              srcq, 96
    add              dstrq, 32
    add              dstgq, 32
    add              dst_bq, 32
    sub              wd, 16
    cmp              wd, 16
    jge              .loop16_p1
    jmp              .tail

.loop16_p2:
    vmovdqu16        m0, [srcq]
    vmovdqu16        ym1, [srcq + 64]
    vmovdqa64        m2, m4
    vmovdqa64        m3, m5
    vpermi2w         m2, m0, m1
    vpermi2w         m3, m0, m1
%if %2
    vpshufb          m2, m2, m7
    vpshufb          ym3, ym3, ym7
%endif
    vpandd           m2, m2, m6
    vpandd           ym3, ym3, ym6
    vmovdqu16        [dstrq], ym2
    vextracti64x4    [dstgq], m2, 1
    vmovdqu16        [dst_bq], ym3
    add              srcq, 96
    add              dstrq, 32
    add              dstgq, 32
    add              dst_bq, 32
    sub              wd, 16
    cmp              wd, 16
    jge              .loop16_p2

.tail:
    test             wd, wd
    jz               .end
    cmp              packd, 1
    jne              .tail_p2
.tail_p1:
    movzx            t0d, word [srcq]
%if %2
    rol              t0w, 8
%endif
    shr              t0d, 4
    mov              [dstrq], t0w
    movzx            t0d, word [srcq + 2]
%if %2
    rol              t0w, 8
%endif
    shr              t0d, 4
    mov              [dstgq], t0w
    movzx            t0d, word [srcq + 4]
%if %2
    rol              t0w, 8
%endif
    shr              t0d, 4
    mov              [dst_bq], t0w
    add              srcq, 6
    add              dstrq, 2
    add              dstgq, 2
    add              dst_bq, 2
    dec              wd
    jnz              .tail_p1
    RET
.tail_p2:
    movzx            t0d, word [srcq]
%if %2
    rol              t0w, 8
%endif
    and              t0d, 0xfff
    mov              [dstrq], t0w
    movzx            t0d, word [srcq + 2]
%if %2
    rol              t0w, 8
%endif
    and              t0d, 0xfff
    mov              [dstgq], t0w
    movzx            t0d, word [srcq + 4]
%if %2
    rol              t0w, 8
%endif
    and              t0d, 0xfff
    mov              [dst_bq], t0w
    add              srcq, 6
    add              dstrq, 2
    add              dstgq, 2
    add              dst_bq, 2
    dec              wd
    jnz              .tail_p2
.end:
    RET
%endmacro

UNPACK_12BIT_RGB_PADDED_AVX512 be, 1
UNPACK_12BIT_RGB_PADDED_AVX512 le, 0

;------------------------------------------------------------------------------
; AVX-512: unpack_12bit_rgb_packed_{be,le}
;------------------------------------------------------------------------------
%macro UNPACK_12BIT_RGB_PACKED_AVX512 2
INIT_ZMM avx512
cglobal dpx_unpack_12bit_rgb_packed_%1, 5, 8, 9, dstg, dst_b, dstr, src, w, t0, t1, t2
    test             wd, wd
    jle              .end
    cmp              wd, 16
    jl               .tail_check8
    vbroadcasti32x4  m4, [shuf_12to16_%1]
    vmovdqa          ym5, [shuf_12to16_pair_%1]
    vpbroadcastd     m6, [pd_fff_pair]
    vmovdqa64        m7, [pw_deint16_rg]
    vmovdqa64        m8, [pw_deint16_b]
    mov              t0d, 0xaaaaaaaa
    kmovd            k1, t0d
.loop16:
    vmovdqu          xm0, [srcq]
    vinserti128      ym0, ym0, [srcq + 12], 1
    vmovdqu          xm1, [srcq + 24]
    vinserti128      ym1, ym1, [srcq + 36], 1
    vinserti64x4     m0, m0, ym1, 1         ; 4 chunks (bytes 0..47)

    vmovdqu          xm1, [srcq + 48]
    vinserti128      ym1, ym1, [srcq + 56], 1 ; chunk4 (+0), chunk5 (+4, bytes 56..71)

    vpshufb          m0, m0, m4
    vpsrlw           m0{k1}, m0, 4
    vpandd           m0, m0, m6

    vpshufb          ym1, ym1, ym5
    vpsrlw           ym1{k1}, ym1, 4
    vpandd           ym1, ym1, ym6

    vmovdqa64        m2, m7
    vmovdqa64        m3, m8
    vpermi2w         m2, m0, m1
    vpermi2w         m3, m0, m1
    vmovdqu16        [dstrq], ym2
    vextracti64x4    [dstgq], m2, 1
    vmovdqu16        [dst_bq], ym3

    add              srcq, 72
    add              dstrq, 32
    add              dstgq, 32
    add              dst_bq, 32
    sub              wd, 16
    cmp              wd, 16
    jge              .loop16

.tail_check8:
    cmp              wd, 8
    jl               .tail_scalar
    ; 1 more 8-pixel block (36 bytes) using AVX2 YMM
    vbroadcasti128   ym4, [shuf_12to16_%1]
    vmovdqa          xm5, [shuf_12to16_off4_%1]
    vpbroadcastd     ym6, [pd_fff_pair]
    vmovdqu          xm0, [srcq]
    vinserti128      ym0, ym0, [srcq + 12], 1
    vmovdqu          xm1, [srcq + 20]
    vpshufb          ym0, ym0, ym4
    mov              t0d, 0xaaaaaaaa
    kmovd            k1, t0d
    vpsrlw           ym0{k1}, ym0, 4
    vpandd           ym0, ym0, ym6
    vpshufb          xm1, xm1, xm5
    vpsrlw           xm1{k1}, xm1, 4
    vpandd           xm1, xm1, xm6

    vpshufb          ym2, ym0, [shuf_deint_r_01_le]
    vextracti128     xm3, ym2, 1
    vpshufb          xm4, xm1, [shuf_deint_r_2_le]
    vpor             xm2, xm2, xm3
    vpor             xm2, xm2, xm4
    vmovdqu          [dstrq], xm2

    vpshufb          ym2, ym0, [shuf_deint_g_01_le]
    vextracti128     xm3, ym2, 1
    vpshufb          xm4, xm1, [shuf_deint_g_2_le]
    vpor             xm2, xm2, xm3
    vpor             xm2, xm2, xm4
    vmovdqu          [dstgq], xm2

    vpshufb          ym2, ym0, [shuf_deint_b_01_le]
    vextracti128     xm3, ym2, 1
    vpshufb          xm4, xm1, [shuf_deint_b_2_le]
    vpor             xm2, xm2, xm3
    vpor             xm2, xm2, xm4
    vmovdqu          [dst_bq], xm2

    add              srcq, 36
    add              dstrq, 16
    add              dstgq, 16
    add              dst_bq, 16
    sub              wd, 8

.tail_scalar:
    test             wd, wd
    jz               .end
    mov              t0d, [srcq]
    mov              t1d, [srcq + 4]
%if %2
    bswap            t0d
    bswap            t1d
%endif
    mov              t2d, t0d
    and              t2d, 0xfff
    mov              [dstrq], t2w
    mov              t2d, t0d
    shr              t2d, 12
    and              t2d, 0xfff
    mov              [dstgq], t2w
    shr              t0d, 24
    mov              t2d, t1d
    shl              t2d, 8
    or               t0d, t2d
    and              t0d, 0xfff
    mov              [dst_bq], t0w
    cmp              wd, 1
    je               .end
    mov              t2d, t1d
    shr              t2d, 4
    and              t2d, 0xfff
    mov              [dstrq + 2], t2w
    mov              t2d, t1d
    shr              t2d, 16
    and              t2d, 0xfff
    mov              [dstgq + 2], t2w
    mov              t0d, [srcq + 8]
%if %2
    bswap            t0d
%endif
    shr              t1d, 28
    mov              t2d, t0d
    shl              t2d, 4
    or               t1d, t2d
    and              t1d, 0xfff
    mov              [dst_bq + 2], t1w
    cmp              wd, 2
    je               .end
    mov              t2d, t0d
    shr              t2d, 8
    and              t2d, 0xfff
    mov              [dstrq + 4], t2w
    shr              t0d, 20
    mov              [dstgq + 4], t0w
    mov              t0d, [srcq + 12]
%if %2
    bswap            t0d
%endif
    mov              t2d, t0d
    and              t2d, 0xfff
    mov              [dst_bq + 4], t2w
    cmp              wd, 3
    je               .end
    mov              t2d, t0d
    shr              t2d, 12
    and              t2d, 0xfff
    mov              [dstrq + 6], t2w
    mov              t1d, [srcq + 16]
%if %2
    bswap            t1d
%endif
    shr              t0d, 24
    mov              t2d, t1d
    shl              t2d, 8
    or               t0d, t2d
    and              t0d, 0xfff
    mov              [dstgq + 6], t0w
    mov              t2d, t1d
    shr              t2d, 4
    and              t2d, 0xfff
    mov              [dst_bq + 6], t2w
    cmp              wd, 4
    je               .end
    mov              t2d, t1d
    shr              t2d, 16
    and              t2d, 0xfff
    mov              [dstrq + 8], t2w
    mov              t0d, [srcq + 20]
%if %2
    bswap            t0d
%endif
    shr              t1d, 28
    mov              t2d, t0d
    shl              t2d, 4
    or               t1d, t2d
    and              t1d, 0xfff
    mov              [dstgq + 8], t1w
    mov              t2d, t0d
    shr              t2d, 8
    and              t2d, 0xfff
    mov              [dst_bq + 8], t2w
    cmp              wd, 5
    je               .end
    shr              t0d, 20
    mov              [dstrq + 10], t0w
    mov              t0d, [srcq + 24]
%if %2
    bswap            t0d
%endif
    mov              t2d, t0d
    and              t2d, 0xfff
    mov              [dstgq + 10], t2w
    mov              t2d, t0d
    shr              t2d, 12
    and              t2d, 0xfff
    mov              [dst_bq + 10], t2w
    cmp              wd, 6
    je               .end
    mov              t1d, [srcq + 28]
%if %2
    bswap            t1d
%endif
    shr              t0d, 24
    mov              t2d, t1d
    shl              t2d, 8
    or               t0d, t2d
    and              t0d, 0xfff
    mov              [dstrq + 12], t0w
    mov              t2d, t1d
    shr              t2d, 4
    and              t2d, 0xfff
    mov              [dstgq + 12], t2w
    shr              t1d, 16
    and              t1d, 0xfff
    mov              [dst_bq + 12], t1w
.end:
    RET
%endmacro

UNPACK_12BIT_RGB_PACKED_AVX512 be, 1
UNPACK_12BIT_RGB_PACKED_AVX512 le, 0

;------------------------------------------------------------------------------
; AVX-512: pack_gbrp10_{be,le}
;------------------------------------------------------------------------------
%macro PACK_GBRP10_AVX512 2
INIT_ZMM avx512
cglobal dpx_pack_gbrp10_%1, 5, 6, 5, dst, srcg, src_b, srcr, w, t0
    test             wd, wd
    jle              .end
%if %2
    vbroadcasti128   ym3, [pb_bswap16]
    vbroadcasti32x4  m4, [pb_bswap32]
%endif
    cmp              wd, 16
    jl               .tail
.loop16:
    vmovdqu16        ym0, [srcrq]
    vmovdqu16        ym1, [srcgq]
    vmovdqu16        ym2, [src_bq]
%if %2
    vpshufb          ym0, ym0, ym3
    vpshufb          ym1, ym1, ym3
    vpshufb          ym2, ym2, ym3
%endif
    vpmovzxwd        m0, ym0
    vpmovzxwd        m1, ym1
    vpmovzxwd        m2, ym2
    vpslld           m0, m0, 22
    vpslld           m1, m1, 12
    vpslld           m2, m2, 2
    vpternlogd       m0, m1, m2, 0xfe
%if %2
    vpshufb          m0, m0, m4
%endif
    vmovdqu32        [dstq], m0
    add              srcrq, 32
    add              srcgq, 32
    add              src_bq, 32
    add              dstq, 64
    sub              wd, 16
    cmp              wd, 16
    jge              .loop16
.tail:
    test             wd, wd
    jz               .end
    lea              t0q, [pw_mask16]
    mov              wd, wd
    kmovw            k1, [t0q + wq*2]
    vmovdqu16        ym0{k1}{z}, [srcrq]
    vmovdqu16        ym1{k1}{z}, [srcgq]
    vmovdqu16        ym2{k1}{z}, [src_bq]
%if %2
    vpshufb          ym0, ym0, ym3
    vpshufb          ym1, ym1, ym3
    vpshufb          ym2, ym2, ym3
%endif
    vpmovzxwd        m0, ym0
    vpmovzxwd        m1, ym1
    vpmovzxwd        m2, ym2
    vpslld           m0, m0, 22
    vpslld           m1, m1, 12
    vpslld           m2, m2, 2
    vpternlogd       m0, m1, m2, 0xfe
%if %2
    vpshufb          m0, m0, m4
%endif
    vmovdqu32        [dstq]{k1}, m0
.end:
    RET
%endmacro

PACK_GBRP10_AVX512 be, 1
PACK_GBRP10_AVX512 le, 0

;------------------------------------------------------------------------------
; AVX-512: pack_rgb48_10bit_{be,le}
;------------------------------------------------------------------------------
%macro PACK_RGB48_10BIT_AVX512 2
INIT_ZMM avx512
cglobal dpx_pack_rgb48_10bit_%1, 3, 5, 9, dst, src, w, t0, t1
    test             wd, wd
    jle              .end
    cmp              wd, 16
    jl               .tail
    vmovdqa64        m5, [pw_deint16_rg]
    vmovdqa64        m6, [pw_deint16_b]
%if %2
    vbroadcasti32x4  m7, [pb_bswap16]
    vbroadcasti32x4  m8, [pb_bswap32]
%endif
.loop16:
    vmovdqu16        m0, [srcq]
    vmovdqu16        ym1, [srcq + 64]
    vmovdqa64        m2, m5
    vmovdqa64        m3, m6
    vpermi2w         m2, m0, m1
    vpermi2w         m3, m0, m1
%if %2
    vpshufb          m2, m2, m7
    vpshufb          ym3, ym3, ym7
%endif
    vpsrlw           m2, m2, 6
    vpsrlw           ym3, ym3, 6
    vpmovzxwd        m4, ym2                ; R
    vextracti64x4    ym2, m2, 1
    vpmovzxwd        m2, ym2                ; G
    vpmovzxwd        m3, ym3                ; B
    vpslld           m4, m4, 22
    vpslld           m2, m2, 12
    vpslld           m3, m3, 2
    vpternlogd       m4, m2, m3, 0xfe
%if %2
    vpshufb          m4, m4, m8
%endif
    vmovdqu32        [dstq], m4
    add              srcq, 96
    add              dstq, 64
    sub              wd, 16
    cmp              wd, 16
    jge              .loop16
.tail:
    test             wd, wd
    jz               .end
.scalar:
    movzx            t0d, word [srcq]
    movzx            t1d, word [srcq + 2]
%if %2
    rol              t0w, 8
    rol              t1w, 8
%endif
    and              t0d, 0xffc0
    and              t1d, 0xffc0
    shl              t0d, 16
    shl              t1d, 6
    or               t0d, t1d
    movzx            t1d, word [srcq + 4]
%if %2
    rol              t1w, 8
%endif
    and              t1d, 0xffc0
    shr              t1d, 4
    or               t0d, t1d
%if %2
    bswap            t0d
%endif
    mov              [dstq], t0d
    add              srcq, 6
    add              dstq, 4
    dec              wd
    jnz              .scalar
.end:
    RET
%endmacro

PACK_RGB48_10BIT_AVX512 be, 1
PACK_RGB48_10BIT_AVX512 le, 0

;------------------------------------------------------------------------------
; AVX-512: pack_gbrp12_{be,le}
;------------------------------------------------------------------------------
%macro PACK_GBRP12_AVX512 2
INIT_ZMM avx512
cglobal dpx_pack_gbrp12_%1, 5, 6, 8, dst, srcg, src_b, srcr, w, t0
    test             wd, wd
    jle              .end
    cmp              wd, 16
    jl               .tail
    vmovdqa64        m5, [pw_interleave16_0]
    vmovdqa64        m6, [pw_interleave16_1]
%if %2
    vbroadcasti32x4  m7, [pb_bswap16]
%endif
.loop16:
    vmovdqu16        ym0, [srcrq]
    vmovdqu16        ym1, [srcgq]
    vmovdqu16        ym2, [src_bq]
    vinserti64x4     m0, m0, ym1, 1         ; [R0..15 | G0..15]
%if %2
    vpshufb          m0, m0, m7
    vpshufb          ym2, ym2, ym7
%endif
    vpsllw           m0, m0, 4
    vpsllw           ym2, ym2, 4
%if %2
    vpshufb          m0, m0, m7
    vpshufb          ym2, ym2, ym7
%endif
    vmovdqa64        m3, m5
    vmovdqa64        m4, m6
    vpermi2w         m3, m0, m2
    vpermi2w         m4, m0, m2
    vmovdqu16        [dstq], m3
    vmovdqu16        [dstq + 64], ym4
    add              srcrq, 32
    add              srcgq, 32
    add              src_bq, 32
    add              dstq, 96
    sub              wd, 16
    cmp              wd, 16
    jge              .loop16
.tail:
    test             wd, wd
    jz               .end
.scalar:
    movzx            t0d, word [srcrq]
%if %2
    rol              t0w, 8
%endif
    shl              t0d, 4
%if %2
    rol              t0w, 8
%endif
    mov              [dstq], t0w
    movzx            t0d, word [srcgq]
%if %2
    rol              t0w, 8
%endif
    shl              t0d, 4
%if %2
    rol              t0w, 8
%endif
    mov              [dstq + 2], t0w
    movzx            t0d, word [src_bq]
%if %2
    rol              t0w, 8
%endif
    shl              t0d, 4
%if %2
    rol              t0w, 8
%endif
    mov              [dstq + 4], t0w
    add              srcrq, 2
    add              srcgq, 2
    add              src_bq, 2
    add              dstq, 6
    dec              wd
    jnz              .scalar
.end:
    RET
%endmacro

PACK_GBRP12_AVX512 be, 1
PACK_GBRP12_AVX512 le, 0

%endif ; HAVE_AVX512_EXTERNAL
%endif ; ARCH_X86_64
