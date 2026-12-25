;******************************************************************************
;* software YUV to RGB converter
;*
;* Copyright (C) 2001-2007 Michael Niedermayer
;*           (c) 2010 Konstantin Shishkov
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

; below variables are named like mask_dwXY, which means to preserve dword No.X & No.Y
mask_dw036 : db -1, -1,  0,  0,  0,  0, -1, -1,  0,  0,  0,  0, -1, -1,  0,  0
mask_dw147 : db  0,  0, -1, -1,  0,  0,  0,  0, -1, -1,  0,  0,  0,  0, -1, -1
mask_dw25  : db  0,  0,  0,  0, -1, -1,  0,  0,  0,  0, -1, -1,  0,  0,  0,  0
rgb24_shuf1: db  0,  1,  6,  7, 12, 13,  2,  3,  8,  9, 14, 15,  4,  5, 10, 11
rgb24_shuf2: db 10, 11,  0,  1,  6,  7, 12, 13,  2,  3,  8,  9, 14, 15,  4,  5
rgb24_shuf3: db  4,  5, 10, 11,  0,  1,  6,  7, 12, 13,  2,  3,  8,  9, 14, 15
ALIGN 64
gbrp_shuf  : times 4 db  0,  8,  1,  9,  2, 10,  3, 11,  4, 12,  5, 13,  6, 14,  7, 15
pw_00ff    : times 32 dw 255
pb_f8      : times 64 db 248
pb_e0      : times 64 db 224
pb_03      : times 64 db 3
pb_07      : times 64 db 7
; Direct scatter-shuffle masks for AVX2/AVX-512 RGB24/BGR24 from packuswb(even, odd)
rgb24_c0_0 : times 4 db  0, -1, -1,  8, -1, -1,  1, -1, -1,  9, -1, -1,  2, -1, -1, 10
rgb24_c1_0 : times 4 db -1,  0, -1, -1,  8, -1, -1,  1, -1, -1,  9, -1, -1,  2, -1, -1
rgb24_c2_0 : times 4 db -1, -1,  0, -1, -1,  8, -1, -1,  1, -1, -1,  9, -1, -1,  2, -1
rgb24_c0_1 : times 4 db -1, -1,  3, -1, -1, 11, -1, -1,  4, -1, -1, 12, -1, -1,  5, -1
rgb24_c1_1 : times 4 db 10, -1, -1,  3, -1, -1, 11, -1, -1,  4, -1, -1, 12, -1, -1,  5
rgb24_c2_1 : times 4 db -1, 10, -1, -1,  3, -1, -1, 11, -1, -1,  4, -1, -1, 12, -1, -1
rgb24_c0_2 : times 4 db -1, 13, -1, -1,  6, -1, -1, 14, -1, -1,  7, -1, -1, 15, -1, -1
rgb24_c1_2 : times 4 db -1, -1, 13, -1, -1,  6, -1, -1, 14, -1, -1,  7, -1, -1, 15, -1
rgb24_c2_2 : times 4 db  5, -1, -1, 13, -1, -1,  6, -1, -1, 14, -1, -1,  7, -1, -1, 15
perm_rgb32_zmm: dd 0, 4, 8, 12, 1, 5, 9, 13, 2, 6, 10, 14, 3, 7, 11, 15

SECTION .text

;-----------------------------------------------------------------------------
;
; YUV420/YUVA420 to RGB/BGR 15/16/24/32
; R = Y + ((vrCoff * (v - 128)) >> 8)
; G = Y - ((ugCoff * (u - 128) + vgCoff * (v - 128)) >> 8)
; B = Y + ((ubCoff * (u - 128)) >> 8)
;
;-----------------------------------------------------------------------------

%macro yuv2rgb_fn 3

%if %3 == 32
    %ifidn %1, yuva
    %define parameters index, image, pu_index, pv_index, pointer_c_dither, py_2index, pa_2index
    %define GPR_num 7
    %else
    %define parameters index, image, pu_index, pv_index, pointer_c_dither, py_2index
    %define GPR_num 6
    %endif
%else
    %ifidn %2, gbrp
    %define parameters index, image, dst_b, dst_r, pu_index, pv_index, pointer_c_dither, py_2index
    %define GPR_num 8
    %else
    %define parameters index, image, pu_index, pv_index, pointer_c_dither, py_2index
    %define GPR_num 6
    %endif
%endif

%define m_green m2
%define m_alpha m3
%define m_y m6
%define m_u m0
%define m_v m1
%ifidn %2, rgb
%define m_red m1
%define m_blue m0
%else
%define m_red m0
%define m_blue m1
%endif

%define time_num 2
%if ARCH_X86_32
%define reg_num 8
%define my_offset [pointer_c_ditherq + 8  * 8]
%define mu_offset [pointer_c_ditherq + 9  * 8]
%define mv_offset [pointer_c_ditherq + 10 * 8]
%define mug_coff  [pointer_c_ditherq + 7  * 8]
%define mvg_coff  [pointer_c_ditherq + 6  * 8]
%define my_coff   [pointer_c_ditherq + 3  * 8]
%define mub_coff  [pointer_c_ditherq + 5  * 8]
%define mvr_coff  [pointer_c_ditherq + 4  * 8]
%else ; ARCH_X86_64
%define reg_num 16
%define y_offset m8
%define u_offset m9
%define v_offset m10
%define ug_coff  m11
%define vg_coff  m12
%define y_coff   m13
%define ub_coff  m14
%define vr_coff  m15
%endif ; ARCH_X86_32/64

cglobal %1_420_%2%3, GPR_num, GPR_num, reg_num, parameters

%if ARCH_X86_64
    movsxd indexq, indexd
    VBROADCASTSD y_offset, [pointer_c_ditherq + 8  * 8]
    VBROADCASTSD u_offset, [pointer_c_ditherq + 9  * 8]
    VBROADCASTSD v_offset, [pointer_c_ditherq + 10 * 8]
    VBROADCASTSD ug_coff,  [pointer_c_ditherq + 7  * 8]
    VBROADCASTSD vg_coff,  [pointer_c_ditherq + 6  * 8]
    VBROADCASTSD y_coff,   [pointer_c_ditherq + 3  * 8]
    VBROADCASTSD ub_coff,  [pointer_c_ditherq + 5  * 8]
    VBROADCASTSD vr_coff,  [pointer_c_ditherq + 4  * 8]
%endif
.loop0:
    movu m_y, [py_2indexq + 2 * indexq]
    movh m_u, [pu_indexq  +     indexq]
    movh m_v, [pv_indexq  +     indexq]
    pxor m4, m4
    mova m7, m6
    punpcklbw m0, m4
    punpcklbw m1, m4
    mova m2, [pw_00ff]
    pand m6, m2
    psrlw m7, 8
    psllw m0, 3
    psllw m1, 3
    psllw m6, 3
    psllw m7, 3
%if ARCH_X86_32
    VBROADCASTSD m2, mu_offset
    VBROADCASTSD m3, mv_offset
    VBROADCASTSD m4, my_offset
    psubsw m0, m2 ; U = U - 128
    psubsw m1, m3 ; V = V - 128
    psubw  m6, m4
    psubw  m7, m4
    VBROADCASTSD m2, mug_coff
    VBROADCASTSD m3, mvg_coff
    VBROADCASTSD m4, my_coff
    VBROADCASTSD m5, mub_coff
    pmulhw m2, m0
    pmulhw m3, m1
    pmulhw m6, m4
    pmulhw m7, m4
    pmulhw m0, m5
    VBROADCASTSD m4, mvr_coff
    pmulhw m1, m4
%else ; ARCH_X86_64
    psubsw m0, u_offset ; U = U - 128
    psubsw m1, v_offset ; V = V - 128
    psubw  m6, y_offset
    psubw  m7, y_offset
    mova m2, m0
    mova m3, m1
    pmulhw m2, ug_coff
    pmulhw m3, vg_coff
    pmulhw m6, y_coff
    pmulhw m7, y_coff
    pmulhw m0, ub_coff
    pmulhw m1, vr_coff
%endif
    paddsw m2, m3
    mova m3, m7
    mova m5, m7
    paddsw m3, m0 ; B1 B3 B5 B7 ...
    paddsw m5, m1 ; R1 R3 R5 R7 ...
    paddsw m7, m2 ; G1 G3 G5 G7 ...
    paddsw m0, m6 ; B0 B2 B4 B6 ...
    paddsw m1, m6 ; R0 R2 R4 R6 ...
    paddsw m2, m6 ; G0 G2 G4 G6 ...

%if %3 == 24 ; PACK RGB24
    packuswb m0, m3 ; B0 B2 B4 B6 ... B1 B3 B5 B7 ...
    packuswb m1, m5 ; R0 R2 R4 R6 ... R1 R3 R5 R7 ...
    packuswb m2, m7 ; G0 G2 G4 G6 ... G1 G3 G5 G7 ...
%ifidn %2, gbrp ; PLANAR GBRP
%define depth 1
    mova   m4, [gbrp_shuf]
    pshufb m0, m4
    pshufb m1, m4
    pshufb m2, m4
    movu [imageq], m2
    movu [dst_bq], m0
    movu [dst_rq], m1
    add dst_bq, 8 * depth * time_num
    add dst_rq, 8 * depth * time_num
%else
%define depth 3
    mova m3, m_red
    mova m6, m_blue
    psrldq m_red, 8
    punpcklbw m3, m2     ; R0 G0 R2 G2 R4 G4 R6 G6 R8 G8 ...
    punpcklbw m6, m_red  ; B0 R1 B2 R3 B4 R5 B6 R7 B8 R9 ...
    punpckhbw m2, m_blue ; G1 B1 G3 B3 G5 B5 G7 B7 G9 B9 ...
    pshufb m3, [rgb24_shuf1] ; r0  g0  r6  g6  r12 g12 r2  g2  r8  g8  r14 g14 r4  g4  r10 g10
    pshufb m6, [rgb24_shuf2] ; b10 r11 b0  r1  b6  r7  b12 r13 b2  r3  b8  r9  b14 r15 b4  r5
    pshufb m2, [rgb24_shuf3] ; g5  b5  g11 b11 g1  b1  g7  b7  g13 b13 g3  b3  g9  b9  g15 b15
    mova   m7, [mask_dw036]
    mova   m4, [mask_dw147]
    mova   m5, [mask_dw25]
    pand   m0, m7, m3      ; r0  g0  --- --- --- --- r2  g2  --- --- --- --- r4  g4  --- ---
    pand   m1, m4, m6      ; --- --- b0  r1  --- --- --- --- b2  r3  --- --- --- --- b4  r5
    por    m0, m1
    pand   m1, m5, m2      ; --- --- --- --- g1  b1  --- --- --- --- g3  b3  --- --- --- ---
    por    m0, m1          ; r0  g0  b0  r1  g1  b1  r2  g2  b2  r3  g3  b3  r4  g4  b4  r5
    pand   m1, m7, m2      ; g5  b5  --- --- --- --- g7  b7  --- --- --- --- g9  b9  --- ---
    pand   m7, m6          ; b10 r11 --- --- --- --- b12 r13 --- --- --- --- b14 r15 --- ---
    pand   m6, m5          ; --- --- --- --- b6  r7  --- --- --- --- b8  r9  --- --- --- ---
    por    m1, m6
    pand   m6, m4, m3      ; --- --- r6  g6  --- --- --- --- r8  g8  --- --- --- --- r10 g10
    pand   m2, m4          ; --- --- g11 b11 --- --- --- --- g13 b13 --- --- --- --- g15 b15
    pand   m3, m5          ; --- --- --- --- r12 g12 --- --- --- --- r14 g14 --- --- --- ---
    por    m2, m7
    por    m1, m6          ; g5  b5  r6  g6  b6  r7  g7  b7  r8  g8  b8  r9  g9  b9  r10 g10
    por    m2, m3          ; b10 r11 g11 b11 r12 g12 b12 r13 g13 b13 r14 g14 b14 r15 g15 b15
    movu [imageq], m0
    movu [imageq + 16], m1
    movu [imageq + 32], m2
%endif ; PLANAR GBRP
%else ; PACK RGB15/16/32
    packuswb m0, m1
    packuswb m3, m5
    packuswb m2, m2
    mova m1, m0
    packuswb m7, m7
    punpcklbw m0, m3 ; B0 B1 B2 B3 ... B7
    punpckhbw m1, m3 ; R0 R1 R2 R3 ... R7
    punpcklbw m2, m7 ; G0 G1 G2 G3 ... G7
%if %3 == 32 ; PACK RGB32
%define depth 4
%ifidn %1, yuv
    pcmpeqd m3, m3 ; Set alpha empty
%else
    movu m3, [pa_2indexq + 2 * indexq] ; Load alpha
%endif
    mova m5, m_blue
    mova m6, m_red
    punpckhbw m5,     m_green
    punpcklbw m_blue, m_green
    punpckhbw m6,     m_alpha
    punpcklbw m_red,  m_alpha
    mova m_green, m_blue
    mova m_alpha, m5
    punpcklwd m_blue, m_red
    punpckhwd m_green, m_red
    punpcklwd m5, m6
    punpckhwd m_alpha, m6
    movu [imageq + 0], m_blue
    movu [imageq + 8  * time_num], m_green
    movu [imageq + 16 * time_num], m5
    movu [imageq + 24 * time_num], m_alpha
%else ; PACK RGB15/16
%define depth 2
    %define red_dither m3
    %define green_dither m4
    %define blue_dither m5
    VBROADCASTSD red_dither,   [pointer_c_ditherq + 0 * 8]
    VBROADCASTSD green_dither, [pointer_c_ditherq + 1 * 8]
    VBROADCASTSD blue_dither,  [pointer_c_ditherq + 2 * 8]
%if %3 == 15
%define gmask pb_03
%define isRGB15 1
%else
%define gmask pb_07
%define isRGB15 0
%endif
    paddusb m0, blue_dither
    paddusb m2, green_dither
    paddusb m1, red_dither
    pand m0, [pb_f8]
    pand m1, [pb_f8]
    mova m3, m2
    psllw m2, 3 - isRGB15
    psrlw m3, 5 + isRGB15
    psrlw m0, 3
    psrlw m1, isRGB15
    pand m2, [pb_e0]
    pand m3, [gmask]
    por m0, m2
    por m1, m3
    mova m2, m0
    punpcklbw m0, m1
    punpckhbw m2, m1
    movu [imageq], m0
    movu [imageq + 8 * time_num], m2
%endif ; PACK RGB15/16
%endif ; PACK RGB15/16/32

add imageq, 8 * depth * time_num
add indexq, 4 * time_num
jns .end
cmp indexq, -4 * time_num
jle .loop0
; less than a block is left, convert the last block of the row
add indexq, 4 * time_num
imul indexq, 2 * depth
sub imageq, indexq
%ifidn %2, gbrp
sub dst_bq, indexq
sub dst_rq, indexq
%endif
mov indexq, -4 * time_num
jmp .loop0

.end:
RET

%endmacro

INIT_XMM ssse3
yuv2rgb_fn yuv,  rgb, 24
yuv2rgb_fn yuv,  bgr, 24
yuv2rgb_fn yuv,  rgb, 32
yuv2rgb_fn yuv,  bgr, 32
yuv2rgb_fn yuva, rgb, 32
yuv2rgb_fn yuva, bgr, 32
yuv2rgb_fn yuv,  rgb, 15
yuv2rgb_fn yuv,  rgb, 16
%if ARCH_X86_64
yuv2rgb_fn yuv,  gbrp, 24

;-----------------------------------------------------------------------------
; 256-bit AVX2 (32 px/iter) and 512-bit AVX-512 (64 px/iter) YUV -> RGB/BGR
;-----------------------------------------------------------------------------
%macro yuv2rgb_fn_wide 3

%ifidn %1, nv12
    %ifidn %2, gbrp
    %define parameters index, image, dst_b, dst_r, puv_2index, pointer_c_dither, py_2index
    %define GPR_num 7
    %else
    %define parameters index, image, puv_2index, pointer_c_dither, py_2index
    %define GPR_num 5
    %endif
%elifidn %1, nv21
    %ifidn %2, gbrp
    %define parameters index, image, dst_b, dst_r, puv_2index, pointer_c_dither, py_2index
    %define GPR_num 7
    %else
    %define parameters index, image, puv_2index, pointer_c_dither, py_2index
    %define GPR_num 5
    %endif
%elif %3 == 32
    %ifidn %1, yuva
    %define parameters index, image, pu_index, pv_index, pointer_c_dither, py_2index, pa_2index
    %define GPR_num 7
    %else
    %define parameters index, image, pu_index, pv_index, pointer_c_dither, py_2index
    %define GPR_num 6
    %endif
%else
    %ifidn %2, gbrp
    %define parameters index, image, dst_b, dst_r, pu_index, pv_index, pointer_c_dither, py_2index
    %define GPR_num 8
    %else
    %define parameters index, image, pu_index, pv_index, pointer_c_dither, py_2index
    %define GPR_num 6
    %endif
%endif

%if mmsize == 64 && %3 == 32
    %define reg_num 17
%elif mmsize == 64 && (%3 == 15 || %3 == 16)
    %define reg_num 19
%else
    %define reg_num 16
%endif

%define y_offset m8
%define u_offset m9
%define v_offset m10
%define ug_coff  m11
%define vg_coff  m12
%define y_coff   m13
%define ub_coff  m14
%define vr_coff  m15

%ifidn %2, rgb
%define m_red  m1
%define m_blue m0
%else
%define m_red  m0
%define m_blue m1
%endif

cglobal %1_420_%2%3, GPR_num, GPR_num, reg_num, parameters
    movsxd       indexq, indexd
    vpbroadcastq y_offset, qword [pointer_c_ditherq + 8  * 8]
    vpbroadcastq u_offset, qword [pointer_c_ditherq + 9  * 8]
    vpbroadcastq v_offset, qword [pointer_c_ditherq + 10 * 8]
    vpbroadcastq ug_coff,  qword [pointer_c_ditherq + 7  * 8]
    vpbroadcastq vg_coff,  qword [pointer_c_ditherq + 6  * 8]
    vpbroadcastq y_coff,   qword [pointer_c_ditherq + 3  * 8]
    vpbroadcastq ub_coff,  qword [pointer_c_ditherq + 5  * 8]
    vpbroadcastq vr_coff,  qword [pointer_c_ditherq + 4  * 8]
%if mmsize == 64 && %3 == 32
    mova         m16, [perm_rgb32_zmm]
%elif mmsize == 64 && (%3 == 15 || %3 == 16)
    vpbroadcastq m16, qword [pointer_c_ditherq + 0 * 8] ; red_dither
    vpbroadcastq m17, qword [pointer_c_ditherq + 1 * 8] ; green_dither
    vpbroadcastq m18, qword [pointer_c_ditherq + 2 * 8] ; blue_dither
%endif

.loop0:
%ifidn %1, nv12
    movu         m0, [puv_2indexq + 2 * indexq]
    vpsrlw       m1, m0, 8
    vpsllw       m0, m0, 8
    vpsrlw       m0, m0, 5                  ; U      << 3
    vpsllw       m1, m1, 3                  ; V      << 3
%elifidn %1, nv21
    movu         m1, [puv_2indexq + 2 * indexq]
    vpsrlw       m0, m1, 8
    vpsllw       m1, m1, 8
    vpsrlw       m1, m1, 5                  ; V      << 3
    vpsllw       m0, m0, 3                  ; U      << 3
%else
%if mmsize == 64
    vpmovzxbw    m0, yword [pu_indexq + indexq]
    vpmovzxbw    m1, yword [pv_indexq + indexq]
%else
    vpmovzxbw    m0, oword [pu_indexq + indexq]
    vpmovzxbw    m1, oword [pv_indexq + indexq]
%endif
    vpsllw       m0, m0, 3                  ; U      << 3
    vpsllw       m1, m1, 3                  ; V      << 3
%endif
    movu         m6, [py_2indexq + 2 * indexq]
    vpsrlw       m7, m6, 8
    vpsllw       m6, m6, 8
    vpsrlw       m6, m6, 5                  ; Y_even << 3
    vpsllw       m7, m7, 3                  ; Y_odd  << 3

    vpsubsw      m0, m0, u_offset
    vpsubsw      m1, m1, v_offset
    vpsubw       m6, m6, y_offset
    vpsubw       m7, m7, y_offset

    vpmulhw      m2, m0, ug_coff
    vpmulhw      m3, m1, vg_coff
    vpmulhw      m6, m6, y_coff
    vpmulhw      m7, m7, y_coff
    vpmulhw      m0, m0, ub_coff
    vpmulhw      m1, m1, vr_coff

    vpaddsw      m2, m2, m3

    vpaddsw      m3, m7, m0                 ; B_odd
    vpaddsw      m5, m7, m1                 ; R_odd
    vpaddsw      m7, m7, m2                 ; G_odd
    vpaddsw      m0, m0, m6                 ; B_even
    vpaddsw      m1, m1, m6                 ; R_even
    vpaddsw      m2, m2, m6                 ; G_even

%if %3 == 24
    vpackuswb    m0, m0, m3                 ; B [even | odd] per lane
    vpackuswb    m1, m1, m5                 ; R [even | odd] per lane
    vpackuswb    m2, m2, m7                 ; G [even | odd] per lane
%ifidn %2, gbrp
%define depth 1
    vpshufb      m0, m0, [gbrp_shuf]
    vpshufb      m1, m1, [gbrp_shuf]
    vpshufb      m2, m2, [gbrp_shuf]
    movu         [imageq], m2
    movu         [dst_bq], m0
    movu         [dst_rq], m1
    add          dst_bq, mmsize
    add          dst_rq, mmsize
%else ; RGB24 / BGR24
%define depth 3
    vpshufb      m3, m_red,  [rgb24_c0_0]
    vpshufb      m4, m2,     [rgb24_c1_0]
    vpshufb      m5, m_blue, [rgb24_c2_0]
    por          m3, m3, m4
    por          m3, m3, m5                 ; chunk 0: [A0 | B0 (| C0 | D0)]

    vpshufb      m4, m_red,  [rgb24_c0_1]
    vpshufb      m5, m2,     [rgb24_c1_1]
    vpshufb      m6, m_blue, [rgb24_c2_1]
    por          m4, m4, m5
    por          m4, m4, m6                 ; chunk 1: [A1 | B1 (| C1 | D1)]

    vpshufb      m5, m_red,  [rgb24_c0_2]
    vpshufb      m6, m2,     [rgb24_c1_2]
    vpshufb      m7, m_blue, [rgb24_c2_2]
    por          m5, m5, m6
    por          m5, m5, m7                 ; chunk 2: [A2 | B2 (| C2 | D2)]

%if mmsize == 32
    vperm2i128   m0, m3, m4, 0x20           ; [A0 | A1]
    vperm2i128   m1, m5, m3, 0x30           ; [A2 | B0]
    vperm2i128   m2, m4, m5, 0x31           ; [B1 | B2]
    movu         [imageq +  0], m0
    movu         [imageq + 32], m1
    movu         [imageq + 64], m2
%else ; mmsize == 64
    vshufi64x2   m6, m3, m4, 0x44           ; [A0, B0, A1, B1]
    vshufi64x2   m7, m5, m3, 0x98           ; [A2, C2, B0, C0]
    vshufi64x2   m0, m6, m7, 0x88           ; [A0, A1, A2, B0]
    vshufi64x2   m6, m4, m5, 0xD9           ; [B1, C1, B2, D2]
    vshufi64x2   m7, m3, m4, 0xEE           ; [C0, D0, C1, D1]
    vshufi64x2   m1, m6, m7, 0x88           ; [B1, B2, C0, C1]
    vshufi64x2   m2, m5, m7, 0xDE           ; [C2, D2, D0, D1]
    vshufi64x2   m2, m2, m2, 0x78           ; [C2, D0, D1, D2]
    movu         [imageq +   0], m0
    movu         [imageq +  64], m1
    movu         [imageq + 128], m2
%endif
%endif ; gbrp / rgb24
%else ; RGB32 / BGR32 / ABGR32 / ARGB32 / RGB15 / RGB16 / BGR15 / BGR16
    vpackuswb    m0, m0, m1                 ; [Be | Re]
    vpackuswb    m3, m3, m5                 ; [Bo | Ro]
    vpackuswb    m2, m2, m7                 ; [Ge | Go]
    vpunpckhbw   m1, m0, m3                 ; R0..R15 | R16..R31 ...
    vpunpcklbw   m0, m0, m3                 ; B0..B15 | B16..B31 ...
    vpshufb      m2, m2, [gbrp_shuf]        ; G0..G15 | G16..G31 ...

%if %3 == 32
%define depth 4
%ifidn %1, yuva
    movu         m3, [pa_2indexq + 2 * indexq]
%else
%if mmsize == 64
    vpternlogd   m3, m3, m3, 0xFF
%else
    vpcmpeqd     m3, m3, m3
%endif
%endif

%if mmsize == 64
    vpermd       m0, m16, m0
    vpermd       m1, m16, m1
    vpermd       m2, m16, m2
%ifidn %1, yuva
    vpermd       m3, m16, m3
%endif
%endif

%ifidn %2, rgb                              ; BGRA: [B, G, R, A]
    vpunpcklbw   m4, m0, m2
    vpunpckhbw   m5, m0, m2
    vpunpcklbw   m6, m1, m3
    vpunpckhbw   m7, m1, m3
%elifidn %2, bgr                            ; RGBA: [R, G, B, A]
    vpunpcklbw   m4, m1, m2
    vpunpckhbw   m5, m1, m2
    vpunpcklbw   m6, m0, m3
    vpunpckhbw   m7, m0, m3
%elifidn %2, abgr                           ; ABGR: [A, B, G, R]
    vpunpcklbw   m4, m3, m0
    vpunpckhbw   m5, m3, m0
    vpunpcklbw   m6, m2, m1
    vpunpckhbw   m7, m2, m1
%else                                       ; ARGB: [A, R, G, B]
    vpunpcklbw   m4, m3, m1
    vpunpckhbw   m5, m3, m1
    vpunpcklbw   m6, m2, m0
    vpunpckhbw   m7, m2, m0
%endif
    vpunpcklwd   m0, m4, m6
    vpunpckhwd   m1, m4, m6
    vpunpcklwd   m2, m5, m7
    vpunpckhwd   m3, m5, m7

%if mmsize == 32
    vperm2i128   m4, m0, m1, 0x20
    vperm2i128   m5, m2, m3, 0x20
    vperm2i128   m6, m0, m1, 0x31
    vperm2i128   m7, m2, m3, 0x31
    movu         [imageq +  0], m4
    movu         [imageq + 32], m5
    movu         [imageq + 64], m6
    movu         [imageq + 96], m7
%else ; mmsize == 64 (already in linear order via vpermd!)
    movu         [imageq +   0], m0
    movu         [imageq +  64], m1
    movu         [imageq + 128], m2
    movu         [imageq + 192], m3
%endif
%else ; RGB15 / RGB16 / BGR15 / BGR16
%define depth 2
%if %3 == 15
%define gmask pb_03
%define isRGB15 1
%else
%define gmask pb_07
%define isRGB15 0
%endif
%if mmsize == 64
    vpaddusb     m0, m0, m18                ; B + blue_dither
    vpaddusb     m2, m2, m17                ; G + green_dither
    vpaddusb     m1, m1, m16                ; R + red_dither
%else
    vpbroadcastq m3, qword [pointer_c_ditherq + 0 * 8] ; red_dither
    vpbroadcastq m4, qword [pointer_c_ditherq + 1 * 8] ; green_dither
    vpbroadcastq m5, qword [pointer_c_ditherq + 2 * 8] ; blue_dither
    vpaddusb     m0, m0, m5                 ; B + blue_dither
    vpaddusb     m2, m2, m4                 ; G + green_dither
    vpaddusb     m1, m1, m3                 ; R + red_dither
%endif
    pand         m0, m0, [pb_f8]
    pand         m1, m1, [pb_f8]
    vpsrlw       m3, m2, 5 + isRGB15
    vpsllw       m2, m2, 3 - isRGB15
    vpsrlw       m_blue, m_blue, 3
%if isRGB15
    vpsrlw       m_red, m_red, 1
%endif
    pand         m2, m2, [pb_e0]
    pand         m3, m3, [gmask]
    por          m_blue, m_blue, m2
    por          m_red,  m_red,  m3
    vpunpcklbw   m2, m_blue, m_red
    vpunpckhbw   m3, m_blue, m_red
%if mmsize == 32
    vperm2i128   m0, m2, m3, 0x20
    vperm2i128   m1, m2, m3, 0x31
    movu         [imageq +  0], m0
    movu         [imageq + 32], m1
%else ; mmsize == 64
    vshufi64x2   m0, m2, m3, 0x44
    vshufi64x2   m1, m2, m3, 0xEE
    vshufi64x2   m0, m0, m0, 0xD8
    vshufi64x2   m1, m1, m1, 0xD8
    movu         [imageq +  0], m0
    movu         [imageq + 64], m1
%endif
%endif ; RGB32 / RGB15/16
%endif ; 24 / 15,16,32

    add          imageq, mmsize * depth
    add          indexq, mmsize / 2
    jns .end
    cmp          indexq, -(mmsize / 2)
    jle .loop0
    ; overlap-last-block tail (even pixel offset preserves dither phase)
    add          indexq, mmsize / 2
    imul         indexq, 2 * depth
    sub          imageq, indexq
%ifidn %2, gbrp
    sub          dst_bq, indexq
    sub          dst_rq, indexq
%endif
    mov          indexq, -(mmsize / 2)
    jmp .loop0

.end:
    RET
%endmacro

;-----------------------------------------------------------------------------
; 2-row fused 256-bit AVX2 (64 px/iter) and 512-bit AVX-512 (128 px/iter)
; NV12/NV21 -> RGB24/BGR24/RGB32/BGR32/ABGR32/ARGB32/GBRP
; Shares chroma deinterleave & 4x vpmulhw across 2 consecutive luma rows.
;-----------------------------------------------------------------------------
%macro NV12_ROW_LUMA_AND_PACK 3 ; %1=fmt(rgb/bgr/abgr/argb/gbrp), %2=24/32, %3=row(0/1)
    movu         m6, [py%3_2indexq + 2 * indexq]
    vpsrlw       m7, m6, 8
    vpsllw       m6, m6, 8
    vpsrlw       m6, m6, 5                  ; Y_even << 3
    vpsllw       m7, m7, 3                  ; Y_odd  << 3
    vpsubw       m6, m6, y_offset
    vpsubw       m7, m7, y_offset
    vpmulhw      m6, m6, y_coff
    vpmulhw      m7, m7, y_coff

    vpaddsw      m3, m7, m_ub_u             ; B_odd
    vpaddsw      m5, m7, m_vr_v             ; R_odd
    vpaddsw      m7, m7, m_uv_g             ; G_odd
    vpaddsw      m0, m6, m_ub_u             ; B_even
    vpaddsw      m1, m6, m_vr_v             ; R_even
    vpaddsw      m2, m6, m_uv_g             ; G_even

%if %2 == 24
    vpackuswb    m0, m0, m3                 ; B [even | odd] per lane
    vpackuswb    m1, m1, m5                 ; R [even | odd] per lane
    vpackuswb    m2, m2, m7                 ; G [even | odd] per lane
%ifidn %1, gbrp
%if mmsize == 64
    vpshufb      m0, m0, m19
    vpshufb      m1, m1, m19
    vpshufb      m2, m2, m19
%else
    vpshufb      m0, m0, [gbrp_shuf]
    vpshufb      m1, m1, [gbrp_shuf]
    vpshufb      m2, m2, [gbrp_shuf]
%endif
    movu         [dst_g%3q], m2
    movu         [dst_b%3q], m0
    movu         [dst_r%3q], m1
%else ; RGB24 / BGR24
    vpshufb      m3, m_red,  [rgb24_c0_0]
    vpshufb      m4, m2,     [rgb24_c1_0]
    vpshufb      m5, m_blue, [rgb24_c2_0]
    por          m3, m3, m4
    por          m3, m3, m5

    vpshufb      m4, m_red,  [rgb24_c0_1]
    vpshufb      m5, m2,     [rgb24_c1_1]
    vpshufb      m6, m_blue, [rgb24_c2_1]
    por          m4, m4, m5
    por          m4, m4, m6

    vpshufb      m5, m_red,  [rgb24_c0_2]
    vpshufb      m6, m2,     [rgb24_c1_2]
    vpshufb      m7, m_blue, [rgb24_c2_2]
    por          m5, m5, m6
    por          m5, m5, m7

%if mmsize == 32
    vperm2i128   m0, m3, m4, 0x20
    vperm2i128   m1, m5, m3, 0x30
    vperm2i128   m2, m4, m5, 0x31
    movu         [image%3q +  0], m0
    movu         [image%3q + 32], m1
    movu         [image%3q + 64], m2
%else ; mmsize == 64
    vshufi64x2   m6, m3, m4, 0x44
    vshufi64x2   m7, m5, m3, 0x98
    vshufi64x2   m0, m6, m7, 0x88
    vshufi64x2   m6, m4, m5, 0xD9
    vshufi64x2   m7, m3, m4, 0xEE
    vshufi64x2   m1, m6, m7, 0x88
    vshufi64x2   m2, m5, m7, 0xDE
    vshufi64x2   m2, m2, m2, 0x78
    movu         [image%3q +   0], m0
    movu         [image%3q +  64], m1
    movu         [image%3q + 128], m2
%endif
%endif ; gbrp / rgb24
%else ; 32-bit RGB32 / BGR32 / ABGR32 / ARGB32
    vpackuswb    m0, m0, m1                 ; [Be | Re]
    vpackuswb    m3, m3, m5                 ; [Bo | Ro]
    vpackuswb    m2, m2, m7                 ; [Ge | Go]
    vpunpckhbw   m1, m0, m3                 ; R
    vpunpcklbw   m0, m0, m3                 ; B
    vpshufb      m2, m2, [gbrp_shuf]        ; G
%if mmsize == 64
    vpternlogd   m3, m3, m3, 0xFF
    vpermd       m0, m19, m0
    vpermd       m1, m19, m1
    vpermd       m2, m19, m2
%else
    vpcmpeqd     m3, m3, m3
%endif

%ifidn %1, rgb                              ; BGRA: [B, G, R, A]
    vpunpcklbw   m4, m0, m2
    vpunpckhbw   m5, m0, m2
    vpunpcklbw   m6, m1, m3
    vpunpckhbw   m7, m1, m3
%elifidn %1, bgr                            ; RGBA: [R, G, B, A]
    vpunpcklbw   m4, m1, m2
    vpunpckhbw   m5, m1, m2
    vpunpcklbw   m6, m0, m3
    vpunpckhbw   m7, m0, m3
%elifidn %1, abgr                           ; ABGR: [A, B, G, R]
    vpunpcklbw   m4, m3, m0
    vpunpckhbw   m5, m3, m0
    vpunpcklbw   m6, m2, m1
    vpunpckhbw   m7, m2, m1
%else                                       ; ARGB: [A, R, G, B]
    vpunpcklbw   m4, m3, m1
    vpunpckhbw   m5, m3, m1
    vpunpcklbw   m6, m2, m0
    vpunpckhbw   m7, m2, m0
%endif
    vpunpcklwd   m0, m4, m6
    vpunpckhwd   m1, m4, m6
    vpunpcklwd   m2, m5, m7
    vpunpckhwd   m3, m5, m7

%if mmsize == 32
    vperm2i128   m4, m0, m1, 0x20
    vperm2i128   m5, m2, m3, 0x20
    vperm2i128   m6, m0, m1, 0x31
    vperm2i128   m7, m2, m3, 0x31
    movu         [image%3q +  0], m4
    movu         [image%3q + 32], m5
    movu         [image%3q + 64], m6
    movu         [image%3q + 96], m7
%else ; mmsize == 64
    movu         [image%3q +   0], m0
    movu         [image%3q +  64], m1
    movu         [image%3q + 128], m2
    movu         [image%3q + 192], m3
%endif
%endif
%endmacro

%macro nv12_2row_fn_wide 3 ; %1=nv12/nv21, %2=rgb/bgr/abgr/argb/gbrp, %3=24/32

%ifidn %2, gbrp
    %define parameters index, dst_g0, dst_b0, dst_r0, dst_g1, dst_b1, dst_r1, puv_2index, pointer_c_dither, py0_2index, py1_2index
    %define GPR_num 11
    %define depth 1
%else
    %define parameters index, image0, image1, puv_2index, pointer_c_dither, py0_2index, py1_2index
    %define GPR_num 7
    %if %3 == 32
        %define depth 4
    %else
        %define depth 3
    %endif
%endif

%if mmsize == 64
    %if %3 == 32
        %define reg_num 20
    %elifidn %2, gbrp
        %define reg_num 20
    %else
        %define reg_num 19
    %endif
    %define y_offset m8
    %define u_offset m9
    %define v_offset m10
    %define ug_coff  m11
    %define vg_coff  m12
    %define y_coff   m13
    %define ub_coff  m14
    %define vr_coff  m15
    %define m_ub_u   m16
    %define m_vr_v   m17
    %define m_uv_g   m18
%else
    %define reg_num 16
    %define y_offset m8
    %define y_coff   m9
    %define m_ub_u   m10
    %define m_vr_v   m11
    %define m_uv_g   m12
    %define ug_coff  m13
    %define vg_coff  m14
    %define ub_coff  m15
%endif

%ifidn %2, rgb
%define m_red  m1
%define m_blue m0
%else
%define m_red  m0
%define m_blue m1
%endif

cglobal %1_420_%2%3, GPR_num, GPR_num, reg_num, parameters
    movsxd       indexq, indexd
    vpbroadcastq y_offset, qword [pointer_c_ditherq + 8  * 8]
    vpbroadcastq y_coff,   qword [pointer_c_ditherq + 3  * 8]
    vpbroadcastq ug_coff,  qword [pointer_c_ditherq + 7  * 8]
    vpbroadcastq vg_coff,  qword [pointer_c_ditherq + 6  * 8]
    vpbroadcastq ub_coff,  qword [pointer_c_ditherq + 5  * 8]
%if mmsize == 64
    vpbroadcastq u_offset, qword [pointer_c_ditherq + 9  * 8]
    vpbroadcastq v_offset, qword [pointer_c_ditherq + 10 * 8]
    vpbroadcastq vr_coff,  qword [pointer_c_ditherq + 4  * 8]
%if %3 == 32
    mova         m19, [perm_rgb32_zmm]
%elifidn %2, gbrp
    mova         m19, [gbrp_shuf]
%endif
%endif

.loop0:
%ifidn %1, nv12
    movu         m0, [puv_2indexq + 2 * indexq]
    vpsrlw       m1, m0, 8
    vpsllw       m0, m0, 8
    vpsrlw       m0, m0, 5                  ; U << 3
    vpsllw       m1, m1, 3                  ; V << 3
%else ; nv21
    movu         m1, [puv_2indexq + 2 * indexq]
    vpsrlw       m0, m1, 8
    vpsllw       m1, m1, 8
    vpsrlw       m1, m1, 5                  ; V << 3
    vpsllw       m0, m0, 3                  ; U << 3
%endif

%if mmsize == 64
    vpsubsw      m0, m0, u_offset
    vpsubsw      m1, m1, v_offset
    vpmulhw      m2, m0, ug_coff
    vpmulhw      m3, m1, vg_coff
    vpmulhw      m_ub_u, m0, ub_coff
    vpmulhw      m_vr_v, m1, vr_coff
    vpaddsw      m_uv_g, m2, m3
%else
    vpbroadcastq m2, qword [pointer_c_ditherq + 9  * 8]
    vpbroadcastq m3, qword [pointer_c_ditherq + 10 * 8]
    vpbroadcastq m4, qword [pointer_c_ditherq + 4  * 8]
    vpsubsw      m0, m0, m2
    vpsubsw      m1, m1, m3
    vpmulhw      m2, m0, ug_coff
    vpmulhw      m3, m1, vg_coff
    vpmulhw      m_ub_u, m0, ub_coff
    vpmulhw      m_vr_v, m1, m4
    vpaddsw      m_uv_g, m2, m3
%endif

    NV12_ROW_LUMA_AND_PACK %2, %3, 0
    NV12_ROW_LUMA_AND_PACK %2, %3, 1

%ifidn %2, gbrp
    add          dst_g0q, mmsize
    add          dst_b0q, mmsize
    add          dst_r0q, mmsize
    add          dst_g1q, mmsize
    add          dst_b1q, mmsize
    add          dst_r1q, mmsize
%else
    add          image0q, mmsize * depth
    add          image1q, mmsize * depth
%endif
    add          indexq, mmsize / 2
    jns .end
    cmp          indexq, -(mmsize / 2)
    jle .loop0
    add          indexq, mmsize / 2
    imul         indexq, 2 * depth
%ifidn %2, gbrp
    sub          dst_g0q, indexq
    sub          dst_b0q, indexq
    sub          dst_r0q, indexq
    sub          dst_g1q, indexq
    sub          dst_b1q, indexq
    sub          dst_r1q, indexq
%else
    sub          image0q, indexq
    sub          image1q, indexq
%endif
    mov          indexq, -(mmsize / 2)
    jmp .loop0

.end:
    RET
%endmacro

%macro yuv2rgb_fn_wide_all 0
yuv2rgb_fn_wide yuv,  rgb,  24
yuv2rgb_fn_wide yuv,  bgr,  24
yuv2rgb_fn_wide yuv,  rgb,  32
yuv2rgb_fn_wide yuv,  bgr,  32
yuv2rgb_fn_wide yuv,  abgr, 32
yuv2rgb_fn_wide yuv,  argb, 32
yuv2rgb_fn_wide yuva, rgb,  32
yuv2rgb_fn_wide yuva, bgr,  32
yuv2rgb_fn_wide yuva, abgr, 32
yuv2rgb_fn_wide yuva, argb, 32
yuv2rgb_fn_wide yuv,  rgb,  15
yuv2rgb_fn_wide yuv,  rgb,  16
yuv2rgb_fn_wide yuv,  bgr,  15
yuv2rgb_fn_wide yuv,  bgr,  16
yuv2rgb_fn_wide yuv,  gbrp, 24
nv12_2row_fn_wide nv12, rgb,  24
nv12_2row_fn_wide nv12, bgr,  24
nv12_2row_fn_wide nv12, rgb,  32
nv12_2row_fn_wide nv12, bgr,  32
nv12_2row_fn_wide nv12, abgr, 32
nv12_2row_fn_wide nv12, argb, 32
nv12_2row_fn_wide nv21, rgb,  24
nv12_2row_fn_wide nv21, bgr,  24
nv12_2row_fn_wide nv21, rgb,  32
nv12_2row_fn_wide nv21, bgr,  32
nv12_2row_fn_wide nv21, abgr, 32
nv12_2row_fn_wide nv21, argb, 32
%if mmsize == 32
nv12_2row_fn_wide nv12, gbrp, 24
nv12_2row_fn_wide nv21, gbrp, 24
%else
yuv2rgb_fn_wide   nv12, gbrp, 24
yuv2rgb_fn_wide   nv21, gbrp, 24
%endif
yuv2rgb_fn_wide   nv12, rgb,  15
yuv2rgb_fn_wide   nv12, rgb,  16
yuv2rgb_fn_wide   nv12, bgr,  15
yuv2rgb_fn_wide   nv12, bgr,  16
yuv2rgb_fn_wide   nv21, rgb,  15
yuv2rgb_fn_wide   nv21, rgb,  16
yuv2rgb_fn_wide   nv21, bgr,  15
yuv2rgb_fn_wide   nv21, bgr,  16
%endmacro

%if HAVE_AVX2_EXTERNAL
INIT_YMM avx2
yuv2rgb_fn_wide_all
%endif

%if HAVE_AVX512_EXTERNAL
INIT_ZMM avx512
yuv2rgb_fn_wide_all
%endif
%endif ; ARCH_X86_64
