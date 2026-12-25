;******************************************************************************
;* x86-64 AVX2 / AVX-512 texture block compression (DXT1, DXT5, DXT5-YCoCg)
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

align 32
pb_deint_rgba:  times 2 db 0,4,8,12, 1,5,9,13, 2,6,10,14, 3,7,11,15
align 16
pb_c0c1_exp:    db 0,1,0,1,0,1,-1,-1, 2,3,2,3,2,3,-1,-1
pb_alpha_lut:   db 1,7,6,5,4,3,2,0, 0,0,0,0,0,0,0,0
pb_1_8:         times 8 db 1, 8
pw_1_64:        times 4 dw 1, 64

align 32
pw_1:           times 16 dw 1
pw_2:           times 16 dw 2
pw_4:           times 16 dw 4
pw_7:           times 16 dw 7
pw_128:         times 16 dw 128
align 16
pw_257:         times 8 dw 257
pw_aaab:        times 8 dw 0xAAAB
align 32
pw_8000:        times 16 dw 0x8000

align 16
pw_565_shl:     times 2 dw 1, 32, 2048, 0
pw_565_mask:    times 2 dw 0xF800, 0xFC00, 0xF800, 0
pw_565_enc_mul: times 2 dw 8, 4, 8, 0
pw_rgb565_mul:  times 2 dw 31, 63, 31, 0

; Mask (32-bit) -> 16 x uint16 2-bit step extraction
align 16
pb_mask_rep:    db 0,0,0,0, 1,1,1,1, 2,2,2,2, 3,3,3,3
align 32
pw_2bit_shl:    times 4 dw 0x4000, 0x1000, 0x0400, 0x0100
align 32
pb_w1tab:       times 2 db 3, 0, 2, 1, 0,0,0,0, 0,0,0,0, 0,0,0,0

; Float / double constants for exact IEEE-754 PCA & least-squares refine
align 32
pf_255_8:       times 8 dd 255.0
align 16
pf_255:         times 4 dd 255.0
align 4
pf_4:           dd 4.0
align 16
pf_half:        times 4 dd 0.5
pf_93_255:      dd 0.364705890417099     ; exact float(3.0f * 31.0f / 255.0f) = 0x3eba2e8c
pf_63:          dd 63.0
pf_31:          dd 31.0
align 16
pd_7fffffff:    times 4 dd 0x7FFFFFFF
align 16
pd_luma_dir:    dd 299, 587, 114, 0
align 16
pd_clip_max:    dd 31, 63, 31, 0
align 16
align 16
pd_512_0:       dq 512.0, 512.0

pb_match5:
    db  0,  0,  0,  0,  0,  1,  0,  1,  1,  0,  1,  0,  1,  0,  1,  1
    db  1,  1,  2,  0,  2,  0,  0,  4,  2,  1,  2,  1,  2,  1,  3,  0
    db  3,  0,  3,  0,  3,  1,  1,  5,  3,  2,  3,  2,  4,  0,  4,  0
    db  4,  1,  4,  1,  4,  2,  4,  2,  4,  2,  3,  5,  5,  1,  5,  1
    db  5,  2,  4,  4,  5,  3,  5,  3,  5,  3,  6,  2,  6,  2,  6,  2
    db  6,  3,  5,  5,  6,  4,  6,  4,  4,  8,  7,  3,  7,  3,  7,  3
    db  7,  4,  7,  4,  7,  4,  7,  5,  5,  9,  7,  6,  7,  6,  8,  4
    db  8,  4,  8,  5,  8,  5,  8,  6,  8,  6,  8,  6,  7,  9,  9,  5
    db  9,  5,  9,  6,  8,  8,  9,  7,  9,  7,  9,  7, 10,  6, 10,  6
    db 10,  6, 10,  7,  9,  9, 10,  8, 10,  8,  8, 12, 11,  7, 11,  7
    db 11,  7, 11,  8, 11,  8, 11,  8, 11,  9,  9, 13, 11, 10, 11, 10
    db 12,  8, 12,  8, 12,  9, 12,  9, 12, 10, 12, 10, 12, 10, 11, 13
    db 13,  9, 13,  9, 13, 10, 12, 12, 13, 11, 13, 11, 13, 11, 14, 10
    db 14, 10, 14, 10, 14, 11, 13, 13, 14, 12, 14, 12, 12, 16, 15, 11
    db 15, 11, 15, 11, 15, 12, 15, 12, 15, 12, 15, 13, 13, 17, 15, 14
    db 15, 14, 16, 12, 16, 12, 16, 13, 16, 13, 16, 14, 16, 14, 16, 14
    db 15, 17, 17, 13, 17, 13, 17, 14, 16, 16, 17, 15, 17, 15, 17, 15
    db 18, 14, 18, 14, 18, 14, 18, 15, 17, 17, 18, 16, 18, 16, 16, 20
    db 19, 15, 19, 15, 19, 15, 19, 16, 19, 16, 19, 16, 19, 17, 17, 21
    db 19, 18, 19, 18, 20, 16, 20, 16, 20, 17, 20, 17, 20, 18, 20, 18
    db 20, 18, 19, 21, 21, 17, 21, 17, 21, 18, 20, 20, 21, 19, 21, 19
    db 21, 19, 22, 18, 22, 18, 22, 18, 22, 19, 21, 21, 22, 20, 22, 20
    db 20, 24, 23, 19, 23, 19, 23, 19, 23, 20, 23, 20, 23, 20, 23, 21
    db 21, 25, 23, 22, 23, 22, 24, 20, 24, 20, 24, 21, 24, 21, 24, 22
    db 24, 22, 24, 22, 23, 25, 25, 21, 25, 21, 25, 22, 24, 24, 25, 23
    db 25, 23, 25, 23, 26, 22, 26, 22, 26, 22, 26, 23, 25, 25, 26, 24
    db 26, 24, 24, 28, 27, 23, 27, 23, 27, 23, 27, 24, 27, 24, 27, 24
    db 27, 25, 25, 29, 27, 26, 27, 26, 28, 24, 28, 24, 28, 25, 28, 25
    db 28, 26, 28, 26, 28, 26, 27, 29, 29, 25, 29, 25, 29, 26, 28, 28
    db 29, 27, 29, 27, 29, 27, 30, 26, 30, 26, 30, 26, 30, 27, 29, 29
    db 30, 28, 30, 28, 30, 28, 31, 27, 31, 27, 31, 27, 31, 28, 31, 28
    db 31, 28, 31, 29, 31, 29, 31, 30, 31, 30, 31, 30, 31, 31, 31, 31

pb_match6:
    db  0,  0,  0,  1,  1,  0,  1,  0,  1,  1,  2,  0,  2,  1,  3,  0
    db  3,  0,  3,  1,  4,  0,  4,  0,  4,  1,  5,  0,  5,  1,  6,  0
    db  6,  0,  6,  1,  7,  0,  7,  0,  7,  1,  8,  0,  8,  1,  8,  1
    db  8,  2,  9,  1,  9,  2,  9,  2,  9,  3, 10,  2, 10,  3, 10,  3
    db 10,  4, 11,  3, 11,  4, 11,  4, 11,  5, 12,  4, 12,  5, 12,  5
    db 12,  6, 13,  5, 13,  6,  8, 16, 13,  7, 14,  6, 14,  7,  9, 17
    db 14,  8, 15,  7, 15,  8, 11, 16, 15,  9, 15, 10, 16,  8, 16,  9
    db 16, 10, 15, 13, 17,  9, 17, 10, 17, 11, 15, 16, 18, 10, 18, 11
    db 18, 12, 16, 16, 19, 11, 19, 12, 19, 13, 17, 17, 20, 12, 20, 13
    db 20, 14, 19, 16, 21, 13, 21, 14, 21, 15, 20, 17, 22, 14, 22, 15
    db 25, 10, 22, 16, 23, 15, 23, 16, 26, 11, 23, 17, 24, 16, 24, 17
    db 27, 12, 24, 18, 25, 17, 25, 18, 28, 13, 25, 19, 26, 18, 26, 19
    db 29, 14, 26, 20, 27, 19, 27, 20, 30, 15, 27, 21, 28, 20, 28, 21
    db 28, 21, 28, 22, 29, 21, 29, 22, 24, 32, 29, 23, 30, 22, 30, 23
    db 25, 33, 30, 24, 31, 23, 31, 24, 27, 32, 31, 25, 31, 26, 32, 24
    db 32, 25, 32, 26, 31, 29, 33, 25, 33, 26, 33, 27, 31, 32, 34, 26
    db 34, 27, 34, 28, 32, 32, 35, 27, 35, 28, 35, 29, 33, 33, 36, 28
    db 36, 29, 36, 30, 35, 32, 37, 29, 37, 30, 37, 31, 36, 33, 38, 30
    db 38, 31, 41, 26, 38, 32, 39, 31, 39, 32, 42, 27, 39, 33, 40, 32
    db 40, 33, 43, 28, 40, 34, 41, 33, 41, 34, 44, 29, 41, 35, 42, 34
    db 42, 35, 45, 30, 42, 36, 43, 35, 43, 36, 46, 31, 43, 37, 44, 36
    db 44, 37, 44, 37, 44, 38, 45, 37, 45, 38, 40, 48, 45, 39, 46, 38
    db 46, 39, 41, 49, 46, 40, 47, 39, 47, 40, 43, 48, 47, 41, 47, 42
    db 48, 40, 48, 41, 48, 42, 47, 45, 49, 41, 49, 42, 49, 43, 47, 48
    db 50, 42, 50, 43, 50, 44, 48, 48, 51, 43, 51, 44, 51, 45, 49, 49
    db 52, 44, 52, 45, 52, 46, 51, 48, 53, 45, 53, 46, 53, 47, 52, 49
    db 54, 46, 54, 47, 57, 42, 54, 48, 55, 47, 55, 48, 58, 43, 55, 49
    db 56, 48, 56, 49, 59, 44, 56, 50, 57, 49, 57, 50, 60, 45, 57, 51
    db 58, 50, 58, 51, 61, 46, 58, 52, 59, 51, 59, 52, 62, 47, 59, 53
    db 60, 52, 60, 53, 60, 53, 60, 54, 61, 53, 61, 54, 61, 54, 61, 55
    db 62, 54, 62, 55, 62, 55, 62, 56, 63, 55, 63, 56, 63, 56, 63, 57
    db 63, 58, 63, 59, 63, 59, 63, 60, 63, 61, 63, 62, 63, 62, 63, 63


SECTION .text

;==============================================================================
; Common RGBA 4x4 block load & planar deinterleave -> xm0=R, xm1=G, xm2=B, xm3=A
; Input: blockq (r2), strideq (r1), stride3q (r4)
; Also outputs m6=[r0|r1], m7=[r2|r3] for instant constant_color check!
; Clobbers m0..m7.
;==============================================================================
%macro LOAD_RGBA_4x4 0
    vmovdqu     xm6, [blockq]
    vinserti128 m6, m6, [blockq + strideq], 1
    vmovdqu     xm7, [blockq + strideq*2]
    vinserti128 m7, m7, [blockq + stride3q], 1

    vmovdqa     m4, [pb_deint_rgba]
    vpshufb     m0, m6, m4              ; [R0..3 G0..3 B0..3 A0..3 | R4..7 G4..7 B4..7 A4..7]
    vpshufb     m1, m7, m4              ; [R8..11 G8..11 B8..11 A8..11 | R12..15 G12..15 B12..15 A12..15]
    vpunpckldq  m2, m0, m1              ; [R0..3 R8..11 G0..3 G8..11 | R4..7 R12..15 G4..7 G12..15]
    vpunpckhdq  m3, m0, m1              ; [B0..3 B8..11 A0..3 A8..11 | B4..7 B12..15 A4..7 A12..15]
    vextracti128 xm4, m2, 1
    vextracti128 xm5, m3, 1
    vpunpckldq  xm0, xm2, xm4           ; xm0 = R[0..15]
    vpunpckhdq  xm1, xm2, xm4           ; xm1 = G[0..15]
    vpunpckldq  xm2, xm3, xm5           ; xm2 = B[0..15]
    vpunpckhdq  xm3, xm3, xm5           ; xm3 = A[0..15]
%endmacro

;==============================================================================
; RGBA -> unscaled YCoCg (16 pixels in-register!)
; Input:  xm0=R, xm1=G, xm2=B
; Output: xm0=Co, xm1=Cg, xm2=0, xm3=Y
; Clobbers m4..m7.
;==============================================================================
%macro RGBA_TO_YCOCG_16 0
    vpmovzxbw   m4, xm0                 ; R (16 x int16)
    vpmovzxbw   m5, xm1                 ; G
    vpmovzxbw   m6, xm2                 ; B
    vpxor       m7, m7, m7
    vpavgw      m5, m5, m7              ; g = (G + 1) >> 1

    vpaddw      m0, m4, m6              ; R + B
    vpaddw      m0, m0, [pw_2]
    vpsrlw      m0, m0, 2               ; t = (2 + R + B) >> 2

    vpsubw      m1, m4, m6              ; R - B
    vpaddw      m1, m1, [pw_1]
    vpsraw      m1, m1, 1               ; (R - B + 1) >> 1
    vpaddw      m1, m1, [pw_128]        ; Co (0..256)

    vpsubw      m2, m5, m0              ; g - t
    vpaddw      m2, m2, [pw_128]        ; Cg (0..256)

    vpaddw      m3, m5, m0              ; Y = g + t (0..256)

    ; Pack to uint8 (packuswb clamps 256 -> 255!)
    vextracti128 xm4, m1, 1
    vpackuswb   xm0, xm1, xm4           ; xm0 = Co[0..15]
    vextracti128 xm4, m2, 1
    vpackuswb   xm1, xm2, xm4           ; xm1 = Cg[0..15]
    vextracti128 xm4, m3, 1
    vpackuswb   xm3, xm3, xm4           ; xm3 = Y[0..15]
    vpxor       xm2, xm2, xm2           ; xm2 = 0[0..15]
%endmacro

;==============================================================================
; Alpha block compression (16 alpha bytes in xm3 -> 8 bytes at [dstq])
; Preserves xm0, xm1, xm2, dstq, strideq, blockq, wd, stride3q, scratchq!
; Clobbers m4..m11, r6(eax), r7, r8, r9.
;==============================================================================
%macro COMPRESS_ALPHA_AVX2 0
    ; Horizontal min/max of 16 uint8 bytes in xm3
    vpsrldq     xm4, xm3, 8
    vpminub     xm5, xm3, xm4
    vpmaxub     xm6, xm3, xm4
    vpsrldq     xm4, xm5, 4
    vpminub     xm5, xm5, xm4
    vpsrldq     xm4, xm6, 4
    vpmaxub     xm6, xm6, xm4
    vpsrldq     xm4, xm5, 2
    vpminub     xm5, xm5, xm4
    vpsrldq     xm4, xm6, 2
    vpmaxub     xm6, xm6, xm4
    vpsrldq     xm4, xm5, 1
    vpminub     xm5, xm5, xm4
    vpsrldq     xm4, xm6, 1
    vpmaxub     xm6, xm6, xm4

    vmovd       r7d, xm5
    movzx       r7d, r7b                ; mn
    vmovd       r8d, xm6
    movzx       r8d, r8b                ; mx
    mov         r9d, r7d
    shl         r9d, 8
    or          r9d, r8d                ; r9d = mx | (mn << 8)
    cmp         r7d, r8d
    je %%alpha_const

    sub         r8d, r7d                ; dist
    imul        r7d, r7d, 7             ; mn * 7
    mov         r6d, r8d
    shr         r6d, 1
    add         r6d, 2
    vmovd       xm15, r9d               ; preserve mx|(mn<<8)
    lea         r9d, [r8d - 1]
    cmp         r8d, 8
    cmovl       r6d, r9d
    vmovd       r9d, xm15
    sub         r6d, r7d                ; bias (branchless!)

    vpmovzxbw   m4, xm3                 ; a[0..15] as int16
    vpmullw     m4, m4, [pw_7]
    vmovd       xm5, r6d
    vpbroadcastw m5, xm5                ; bias
    vpaddw      m4, m4, m5              ; alp = a * 7 + bias

    ; dist4, dist2, dist and their (-1) thresholds
    lea         r6d, [r8d * 4]          ; dist4
    vmovd       xm5, r6d
    vpbroadcastw m5, xm5                ; m5 = dist4
    dec         r6d
    vmovd       xm6, r6d
    vpbroadcastw m6, xm6                ; m6 = dist4 - 1

    vpcmpgtw    m7, m4, m6              ; m7 = (alp >= dist4)
    vpand       m8, m7, [pw_4]          ; ind = (alp >= dist4) ? 4 : 0
    vpand       m7, m7, m5
    vpsubw      m4, m4, m7              ; alp -= dist4 & mask

    lea         r6d, [r8d * 2]          ; dist2
    vmovd       xm5, r6d
    vpbroadcastw m5, xm5                ; m5 = dist2
    dec         r6d
    vmovd       xm6, r6d
    vpbroadcastw m6, xm6                ; m6 = dist2 - 1

    vpcmpgtw    m7, m4, m6              ; m7 = (alp >= dist2)
    vpand       m9, m7, [pw_2]
    vpaddw      m8, m8, m9
    vpand       m7, m7, m5
    vpsubw      m4, m4, m7              ; alp -= dist2 & mask

    lea         r6d, [r8d - 1]          ; dist - 1
    vmovd       xm6, r6d
    vpbroadcastw m6, xm6
    vpcmpgtw    m7, m4, m6              ; m7 = (alp >= dist) (-1 or 0)
    vpsubw      m8, m8, m7              ; ind += (alp >= dist)

    ; Pack 16 indices -> uint8 -> remap -> 48-bit pack
    vextracti128 xm5, m8, 1
    vpackuswb   xm4, xm8, xm5           ; 16 bytes in 0..7
    vmovdqa     xm5, [pb_alpha_lut]
    vpshufb     xm4, xm5, xm4           ; mapped DXT5 alpha indices

    vpmaddubsw  xm4, xm4, [pb_1_8]      ; 8 x 6-bit
    vpmaddwd    xm4, xm4, [pw_1_64]     ; 4 x 12-bit [d0, d1, d2, d3]
    vpshufd     xm5, xm4, 0xB1          ; [d1, d0, d3, d2]
    vpslld      xm5, xm5, 12
    vpor        xm4, xm4, xm5           ; dword 0 = lo24, dword 2 = hi24
    vmovd       r6d, xm4
    vpextrd     r7d, xm4, 2
    shl         r7q, 40
    shl         r6q, 16
    or          r6q, r7q
    or          r6q, r9q
    mov         [dstq], r6q
    jmp %%alpha_done
%%alpha_const:
    mov         [dstq], r9q             ; mx | (mn << 8), bytes 2..7 = 0!
%%alpha_done:
%endmacro

;==============================================================================
; AVX2 Implementations
;==============================================================================

%if HAVE_AVX2_EXTERNAL

INIT_YMM avx2

;------------------------------------------------------------------------------
; Internal helper: match_colors_avx2_core
; Inputs:
;   r7d = max16 (c0), r8d = min16 (c1)
;   m8  = m_rg0 ([R0,G0..R7,G7] int16), m9  = m_rg1 ([R8,G8..R15,G15])
;   m10 = m_b0  ([B0,0..B7,0] int16),   m11 = m_b1  ([B8,0..B15,0])
; Output:
;   eax (r6d) = 32-bit color index mask
; Preserves: r0..r5, r7..r10, m8..m15
; Clobbers:  m0..m7, eax
;------------------------------------------------------------------------------
ALIGN 16
match_colors_avx2_core:
    mov         eax, r8d
    shl         eax, 16
    or          eax, r7d
    vmovd       xm0, eax
    vpshufb     xm0, xm0, [pb_c0c1_exp] ; [c0,c0,c0,0, c1,c1,c1,0]

    ; Exact expand5/expand6 -> xm0 = [r0,g0,b0,0, r1,g1,b1,0]
    vpmullw     xm0, xm0, [pw_565_shl]
    vpand       xm0, xm0, [pw_565_mask]
    vpsrlw      xm1, xm0, 8
    vpmulhuw    xm2, xm0, [pw_565_enc_mul]
    vpor        xm0, xm1, xm2

    ; c2 = (2*c0+c1)/3, c3 = (2*c1+c0)/3 -> xm2
    vpshufd     xm1, xm0, 0x4E
    vpaddw      xm2, xm0, xm0
    vpaddw      xm2, xm2, xm1
    vpmulhuw    xm2, xm2, [pw_aaab]
    vpsrlw      xm2, xm2, 1

    ; dir = c0 - c1 -> xm3 low 64 bits = [dirr, dirg, dirb, 0]
    vpsubw      xm3, xm0, xm1
    vpshufd     xm4, xm3, 0x44
    vpmaddwd    xm5, xm0, xm4
    vpmaddwd    xm6, xm2, xm4
    vshufps     xm0, xm5, xm6, 0x88
    vshufps     xm1, xm5, xm6, 0xDD
    vpaddd      xm5, xm0, xm1           ; [stops[0], stops[1], stops[2], stops[3]]

    ; Thresholds: [c0_point, half_point, c3_point, s0]
    vpshufd     xm6, xm5, 0x2D          ; [s1, s3, s2, s0]
    vpshufd     xm7, xm5, 0x0B          ; [s3, s2, s0, s0]
    vpaddd      xm6, xm6, xm7
    vpsrad      xm6, xm6, 1

    ; Broadcast [dirr, dirg] and [dirb, 0]
    vpbroadcastd m4, xm3
    vpshufd     xm5, xm3, 0x55
    vpbroadcastd m5, xm5

    ; Compute 16 pixel dots
    vpmaddwd    m0, m8, m4
    vpmaddwd    m2, m10, m5
    vpaddd      m0, m0, m2              ; dots[0..7]
    vpmaddwd    m1, m9, m4
    vpmaddwd    m2, m11, m5
    vpaddd      m1, m1, m2              ; dots[8..15]

    ; Broadcast thresholds
    vpbroadcastd m2, xm6                ; c0_point
    vpshufd     xm7, xm6, 0x55
    vpbroadcastd m3, xm7                ; half_point
    vpshufd     xm7, xm6, 0xAA
    vpbroadcastd m4, xm7                ; c3_point

    ; Pixels 0..7 -> bit0 (m5), bit1 (m6)
    vpcmpgtd    m5, m3, m0              ; h0 = (dot < half_point)
    vpcmpgtd    m6, m2, m0              ; c0_0
    vpcmpgtd    m7, m4, m0              ; c3_0
    vpandn      m6, m6, m5              ; h0 & ~c0_0
    vpandn      m7, m5, m7              ; ~h0 & c3_0
    vpor        m6, m6, m7              ; bit1_0
    vpunpckldq  m0, m5, m6
    vpunpckhdq  m7, m5, m6
    vpackssdw   m0, m0, m7              ; lo16: lane0=0..3, lane1=4..7

    ; Pixels 8..15 -> bit0 (m5), bit1 (m6)
    vpcmpgtd    m5, m3, m1
    vpcmpgtd    m6, m2, m1
    vpcmpgtd    m7, m4, m1
    vpandn      m6, m6, m5
    vpandn      m7, m5, m7
    vpor        m6, m6, m7
    vpunpckldq  m1, m5, m6
    vpunpckhdq  m7, m5, m6
    vpackssdw   m1, m1, m7              ; hi16: lane0=8..11, lane1=12..15

    vperm2i128  m2, m0, m1, 0x20        ; lane0=0..3, lane1=8..11
    vperm2i128  m3, m0, m1, 0x31        ; lane0=4..7, lane1=12..15
    vpacksswb   m2, m2, m3              ; lane0=0..7, lane1=8..15
    vpmovmskb   eax, m2
    ret

;------------------------------------------------------------------------------
; Internal helper: compress_color_avx2_core (non-constant block)
; Inputs:
;   xm0 = R[0..15], xm1 = G[0..15], xm2 = B[0..15]
;   r5 (scratchq) = 64-byte stack scratch pointer
;   r10 (t4q)     = color block output pointer (8 bytes)
; Preserves: r0..r5, r10
; Clobbers:  m0..m15, r6(eax), r7, r8, r9
;------------------------------------------------------------------------------
ALIGN 16
compress_color_avx2_core:
    ; Save planar R, G, B bytes for O(1) indexed pixel lookup
    vmovdqu     [r5 +  0], xm0
    vmovdqu     [r5 + 16], xm1
    vmovdqu     [r5 + 32], xm2

    ; Prepare persistent 16-bit vectors:
    ; m12=R, m13=G, m14=B; m8=rg0, m9=rg1, m10=b0, m11=b1
    vpmovzxbw   m12, xm0
    vpmovzxbw   m13, xm1
    vpmovzxbw   m14, xm2
    vpxor       xm7, xm7, xm7

    vpunpcklbw  xm4, xm0, xm1
    vpunpckhbw  xm5, xm0, xm1
    vpmovzxbw   m8, xm4
    vpmovzxbw   m9, xm5
    vpunpcklbw  xm4, xm2, xm7
    vpunpckhbw  xm5, xm2, xm7
    vpmovzxbw   m10, xm4
    vpmovzxbw   m11, xm5

    ; Pack R and G into m0 = [R | G] for 2x parallel sums & min/max!
    vinserti128 m0, m0, xm1, 1
    vpxor       m7, m7, m7
    vpsadbw     m3, m0, m7              ; [sumR_lo, sumR_hi | sumG_lo, sumG_hi]
    vpshufd     m4, m3, 0x4E
    vpaddd      m3, m3, m4              ; lane0.d0 = sum_R, lane1.d0 = sum_G
    vmovd       r6d, xm3                ; sum_R
    vextracti128 xm4, m3, 1
    vmovd       r7d, xm4                ; sum_G

    vpsadbw     xm3, xm2, xm7
    vpshufd     xm4, xm3, 0x4E
    vpaddd      xm3, xm3, xm4
    vmovd       r8d, xm3                ; sum_B

    ; Single 16-byte store of [sum_R, sum_G, sum_B, 0] -> zero store-forwarding stall!
    vmovd       xm6, r6d
    vpinsrd     xm6, xm6, r7d, 1
    vpinsrd     xm6, xm6, r8d, 2
    vmovdqu     [r5 + 48], xm6

    ; Read pixel0[0..2] directly from xm0/xm1/xm2 -> zero store-forwarding stall!
    vmovd       r9d, xm0
    movzx       r9d, r9b
    add         r6d, r9d
    add         r6d, 8
    shr         r6d, 4
    vmovd       xm3, r6d
    vpbroadcastw m3, xm3

    vmovd       r9d, xm1
    movzx       r9d, r9b
    add         r7d, r9d
    add         r7d, 8
    shr         r7d, 4
    vmovd       xm4, r7d
    vpbroadcastw m4, xm4

    vmovd       r9d, xm2
    movzx       r9d, r9b
    add         r8d, r9d
    add         r8d, 8
    shr         r8d, 4
    vmovd       xm5, r8d
    vpbroadcastw m5, xm5

    ; Parallel YMM min/max for [R | G] (m0) + XMM min/max for B (xm2)
    vpsrldq     m6, m0, 8
    vpminub     m7, m0, m6
    vpmaxub     m0, m0, m6
    vpsrldq     m6, m7, 4
    vpminub     m7, m7, m6
    vpsrldq     m6, m0, 4
    vpmaxub     m0, m0, m6
    vpsrldq     m6, m7, 2
    vpminub     m7, m7, m6
    vpsrldq     m6, m0, 2
    vpmaxub     m0, m0, m6
    vpsrldq     m6, m7, 1
    vpminub     m7, m7, m6
    vpsrldq     m6, m0, 1
    vpmaxub     m0, m0, m6
    vmovd       r6d, xm0
    vmovd       r9d, xm7
    movzx       r6d, r6b
    movzx       r9d, r9b
    sub         r6d, r9d                ; maxR - minR
    vextracti128 xm0, m0, 1
    vextracti128 xm7, m7, 1
    vmovd       r7d, xm0
    vmovd       r9d, xm7
    movzx       r7d, r7b
    movzx       r9d, r9b
    sub         r7d, r9d                ; maxG - minG

    vpsrldq     xm6, xm2, 8
    vpminub     xm7, xm2, xm6
    vpmaxub     xm2, xm2, xm6
    vpsrldq     xm6, xm7, 4
    vpminub     xm7, xm7, xm6
    vpsrldq     xm6, xm2, 4
    vpmaxub     xm2, xm2, xm6
    vpsrldq     xm6, xm7, 2
    vpminub     xm7, xm7, xm6
    vpsrldq     xm6, xm2, 2
    vpmaxub     xm2, xm2, xm6
    vpsrldq     xm6, xm7, 1
    vpminub     xm7, xm7, xm6
    vpsrldq     xm6, xm2, 1
    vpmaxub     xm2, xm2, xm6
    vmovd       r8d, xm2
    vmovd       r9d, xm7
    movzx       r8d, r8b
    movzx       r9d, r9b
    sub         r8d, r9d                ; maxB - minB

    vmovd       xm15, r6d
    vpinsrd     xm15, xm15, r7d, 1
    vpinsrd     xm15, xm15, r8d, 2
    vcvtdq2ps   xm15, xm15

    ; Covariance via 6 x vpmaddwd + fast single-uop reduction (no vphaddd!)
    vpsubw      m3, m12, m3
    vpsubw      m4, m13, m4
    vpsubw      m5, m14, m5

    vpmaddwd    m0, m3, m3              ; rr
    vpmaddwd    m1, m3, m4              ; rg
    vpmaddwd    m2, m3, m5              ; rb
    vpmaddwd    m3, m4, m4              ; gg
    vpmaddwd    m6, m4, m5              ; gb
    vpmaddwd    m7, m5, m5              ; bb

    vpunpckldq  m4, m0, m1
    vpunpckhdq  m5, m0, m1
    vpaddd      m0, m4, m5
    vpunpckldq  m4, m2, m3
    vpunpckhdq  m5, m2, m3
    vpaddd      m2, m4, m5
    vpunpcklqdq m4, m0, m2
    vpunpckhqdq m5, m0, m2
    vpaddd      m0, m4, m5
    vextracti128 xm1, m0, 1
    vpaddd      xm0, xm0, xm1           ; [cov0, cov1, cov2, cov3]

    vpunpckldq  m4, m6, m7
    vpunpckhdq  m5, m6, m7
    vpaddd      m6, m4, m5
    vpunpcklqdq m4, m6, m6
    vpunpckhqdq m5, m6, m6
    vpaddd      m6, m4, m5
    vextracti128 xm7, m6, 1
    vpaddd      xm6, xm6, xm7           ; [cov4, cov5, cov4, cov5]

    ; SINGLE 256-bit vdivps for ALL 6 covariance floats (cuts 28 -> 14 cycles!)
    vinserti128 m0, m0, xm6, 1
    vcvtdq2ps   m0, m0
    vdivps      m0, m0, [pf_255_8]
    vextracti128 xm6, m0, 1             ; xm0=[c0,c1,c2,c3], xm6=[c4,c5,c4,c5]

    ; Build matrix columns:
    ; xm0 = [c0, c1, c2, c3] (col0 = lanes 0..2)
    ; xm4 = [c1, c3, c4, c5] (col1 = lanes 0..2)
    ; xm5 = [c2, c4, c5, c5] (col2 = lanes 0..2)
    vshufps     xm4, xm0, xm6, 0x4D     ; [c1, c3, c4, c5]
    vshufps     xm1, xm0, xm6, 0x02     ; [c2, c0, c4, c4]
    vshufps     xm5, xm1, xm6, 0x58     ; [c2, c4, c5, c5] -> check: xm1[0]=c2, xm1[2]=c4, xm6[1]=c5!

    ; 4 power iterations (exact left-to-right mul+add, NO FMA!)
%rep 4
    vshufps     xm1, xm15, xm15, 0x00   ; vfr
    vshufps     xm2, xm15, xm15, 0x55   ; vfg
    vshufps     xm3, xm15, xm15, 0xAA   ; vfb
    vmulps      xm1, xm1, xm0
    vmulps      xm2, xm2, xm4
    vmulps      xm3, xm3, xm5
    vaddps      xm1, xm1, xm2
    vaddps      xm15, xm1, xm3
%endrep

    ; magn = max(|vfr|, |vfg|, |vfb|)
    vandps      xm1, xm15, [pd_7fffffff]
    vshufps     xm2, xm1, xm1, 0x55
    vshufps     xm3, xm1, xm1, 0xAA
    vmaxss      xm1, xm1, xm2
    vmaxss      xm1, xm1, xm3
    vcomiss     xm1, [pf_4]
    jb .pca_luma

    vcvtss2sd   xm1, xm1, xm1
    vmovsd      xm2, [pd_512_0]
    vdivsd      xm1, xm2, xm1           ; double magn = 512.0 / magn
    vbroadcastsd m1, xm1
    vcvtps2pd   m2, xm15
    vmulpd      m2, m2, m1
    vcvttpd2dq  xm3, m2                 ; [v_r, v_g, v_b, ?] (int32)
    jmp .pca_project
.pca_luma:
    vmovdqa     xm3, [pd_luma_dir]      ; [299, 587, 114, 0]

.pca_project:
    ; Pack [v_r, v_g] and [v_b, 0] as int16 pairs for vpmaddwd!
    vpackssdw   xm3, xm3, xm3           ; [v_r, v_g, v_b, 0, ...] (int16!)
    vpbroadcastd m4, xm3                ; [v_r, v_g] x 8
    vpshufd     xm5, xm3, 0x55
    vpbroadcastd m5, xm5                ; [v_b, 0] x 8

    vpmaddwd    m0, m8, m4
    vpmaddwd    m2, m10, m5
    vpaddd      m0, m0, m2              ; dot[0..7]
    vpmaddwd    m1, m9, m4
    vpmaddwd    m2, m11, m5
    vpaddd      m1, m1, m2              ; dot[8..15]

    ; Global mind & maxd across all 16 lanes
    vpminsd     m2, m0, m1
    vpmaxsd     m3, m0, m1
    vextracti128 xm4, m2, 1
    vpminsd     xm2, xm2, xm4
    vpshufd     xm4, xm2, 0x4E
    vpminsd     xm2, xm2, xm4
    vpshufd     xm4, xm2, 0xB1
    vpminsd     xm2, xm2, xm4           ; mind
    vpbroadcastd m2, xm2

    vextracti128 xm4, m3, 1
    vpmaxsd     xm3, xm3, xm4
    vpshufd     xm4, xm3, 0x4E
    vpmaxsd     xm3, xm3, xm4
    vpshufd     xm4, xm3, 0xB1
    vpmaxsd     xm3, xm3, xm4           ; maxd
    vpbroadcastd m3, xm3

    ; Exact FIRST index achieving mind (r8d) and maxd (r7d)
    vpcmpeqd    m4, m0, m2
    vpcmpeqd    m5, m1, m2
    vmovmskps   r8d, m4
    vmovmskps   r9d, m5
    shl         r9d, 8
    or          r8d, r9d
    bsf         r8d, r8d                ; min_idx in 0..15

    vpcmpeqd    m4, m0, m3
    vpcmpeqd    m5, m1, m3
    vmovmskps   r7d, m4
    vmovmskps   r9d, m5
    shl         r9d, 8
    or          r7d, r9d
    bsf         r7d, r7d                ; max_idx in 0..15

    ; Load maxp (r7) and minp (r8) RGB -> rgb2rgb565 in 3 SIMD ops!
    movzx       r6d, byte [r5 + r7q + 0]
    vmovd       xm0, r6d
    movzx       r6d, byte [r5 + r7q + 16]
    vpinsrw     xm0, xm0, r6d, 1
    movzx       r6d, byte [r5 + r7q + 32]
    vpinsrw     xm0, xm0, r6d, 2

    movzx       r6d, byte [r5 + r8q + 0]
    vpinsrw     xm0, xm0, r6d, 4
    movzx       r6d, byte [r5 + r8q + 16]
    vpinsrw     xm0, xm0, r6d, 5
    movzx       r6d, byte [r5 + r8q + 32]
    vpinsrw     xm0, xm0, r6d, 6

    vpmullw     xm0, xm0, [pw_rgb565_mul]
    vpaddw      xm0, xm0, [pw_128]
    vpmulhuw    xm0, xm0, [pw_257]      ; [r5_max, g6_max, b5_max, 0, r5_min, g6_min, b5_min, 0]

    vpextrw     r7d, xm0, 0
    shl         r7d, 11
    vpextrw     r6d, xm0, 1
    shl         r6d, 5
    or          r7d, r6d
    vpextrw     r6d, xm0, 2
    or          r7d, r6d                ; r7d = max16

    vpextrw     r8d, xm0, 4
    shl         r8d, 11
    vpextrw     r6d, xm0, 5
    shl         r6d, 5
    or          r8d, r6d
    vpextrw     r6d, xm0, 6
    or          r8d, r6d                ; r8d = min16

    ; First match_colors if max16 != min16
    xor         r6d, r6d                ; mask = 0
    cmp         r7d, r8d
    je .do_refine
    call        match_colors_avx2_core  ; r6d (eax) = mask

.do_refine:
    ; Save oldMax (r7d), oldMin (r8d) packed in r9d: oldMax | (oldMin << 16)
    mov         r9d, r8d
    shl         r9d, 16
    or          r9d, r7d
    mov         [r5 + 60], r6d          ; save mask for both branches

    ; Singular check: (mask ^ (mask << 2)) < 4
    mov         r7d, r6d
    shl         r7d, 2
    xor         r7d, r6d
    cmp         r7d, 4
    jae .refine_general

    ; Singular: optimal single-color match on average color (sum + 8) >> 4
    vmovd       xm0, r6d                ; save mask in xm0
    mov         r6d, [r5 + 48]          ; sum_R
    add         r6d, 8
    shr         r6d, 4
    lea         r8q, [pb_match5]
    movzx       r6d, word [r8q + r6q*2] ; lo=r_max, hi=r_min
    mov         r7d, r6d
    and         r7d, 0xFF
    shl         r7d, 11                 ; r7d = max16 acc
    shr         r6d, 8
    shl         r6d, 11
    vmovd       xm1, r6d                ; xm1 = min16 acc

    mov         r6d, [r5 + 52]          ; sum_G
    add         r6d, 8
    shr         r6d, 4
    lea         r8q, [pb_match6]
    movzx       r8d, word [r8q + r6q*2] ; lo=g_max, hi=g_min
    mov         r6d, r8d
    and         r6d, 0xFF
    shl         r6d, 5
    or          r7d, r6d
    shr         r8d, 8
    shl         r8d, 5
    vmovd       r6d, xm1
    or          r6d, r8d
    vmovd       xm1, r6d

    mov         r6d, [r5 + 56]          ; sum_B
    add         r6d, 8
    shr         r6d, 4
    lea         r8q, [pb_match5]
    movzx       r8d, word [r8q + r6q*2] ; lo=b_max, hi=b_min
    mov         r6d, r8d
    and         r6d, 0xFF
    or          r7d, r6d                ; new max16
    shr         r8d, 8
    vmovd       r6d, xm1
    or          r8d, r6d                ; new min16
    vmovd       r6d, xm0                ; restore mask
    jmp .check_refined

.refine_general:
    ; Save mask at [r5 + 60]
    mov         [r5 + 60], r6d
    ; Extract 16 x 2-bit steps -> w1[0..15] in m0 (16 x int16)
    vmovd       xm0, r6d
    vpshufb     xm0, xm0, [pb_mask_rep]
    vpmovzxbw   m0, xm0
    vpmullw     m0, m0, [pw_2bit_shl]
    vpsrlw      m0, m0, 14
    vpor        m0, m0, [pw_8000]
    vmovdqa     m1, [pb_w1tab]
    vpshufb     m0, m1, m0              ; m0 = w1[0..15] (int16)

    ; Compute at1_r, at1_g, at1_b, xx, sum_w1
    vpmaddwd    m1, m0, m12             ; w1 * R
    vpmaddwd    m2, m0, m13             ; w1 * G
    vpmaddwd    m3, m0, m14             ; w1 * B
    vpmaddwd    m4, m0, m0              ; w1 * w1 (xx)
    vpmaddwd    m5, m0, [pw_1]          ; sum_w1

    vpunpckldq  m6, m1, m2
    vpunpckhdq  m7, m1, m2
    vpaddd      m1, m6, m7
    vpunpckldq  m6, m3, m4
    vpunpckhdq  m7, m3, m4
    vpaddd      m3, m6, m7
    vpunpcklqdq m6, m1, m3
    vpunpckhqdq m7, m1, m3
    vpaddd      m1, m6, m7
    vextracti128 xm2, m1, 1
    vpaddd      xm1, xm1, xm2           ; xm1 = [at1_r, at1_g, at1_b, xx]

    vextracti128 xm6, m5, 1
    vpaddd      xm5, xm5, xm6
    vpshufd     xm6, xm5, 0x4E
    vpaddd      xm5, xm5, xm6
    vpshufd     xm6, xm5, 0xB1
    vpaddd      xm5, xm5, xm6
    vmovd       r6d, xm5                ; sum_w1
    vpextrd     r7d, xm1, 3             ; xx

    ; xy = 3 * sum_w1 - xx
    ; yy = 144 - 6 * sum_w1 + xx
    lea         r8d, [r6d + r6d*2]      ; 3 * sum_w1
    sub         r8d, r7d                ; r8d = xy
    mov         r6d, r8d
    shl         r6d, 1                  ; 2 * xy = 6*sum_w1 - 2*xx
    ; Wait: yy = 144 - 2*(3*sum_w1 - xx) - xx = 144 - 2*xy - xx!
    ; Verify: 144 - 2*(3*s - xx) - xx = 144 - 6*s + 2*xx - xx = 144 - 6*s + xx! EXACT!
    mov         r6d, 144
    sub         r6d, r8d
    sub         r6d, r8d
    sub         r6d, r7d                ; r6d = yy

    ; det = xx * yy - xy * xy
    ; at2 = 3 * sum - at1 -> xm2 = [at2_r, at2_g, at2_b, ?]
    vmovdqu     xm2, [r5 + 48]          ; [sum_R, sum_G, sum_B, ?]
    vpaddd      xm3, xm2, xm2
    vpaddd      xm2, xm2, xm3           ; 3 * sum
    vpsubd      xm2, xm2, xm1           ; xm2 = [at2_r, at2_g, at2_b, ?]

    ; Compute fr = (3.0f * 31.0f / 255.0f) / (xx*yy - xy*xy), fg = fr * 63.0f / 31.0f
    ; Broadcast yy/xy/xx BEFORE clobbering eax (r6d)!
    vmovd       xm6, r6d
    vpshufd     xm6, xm6, 0x00          ; yy
    vmovd       xm7, r8d
    vpshufd     xm7, xm7, 0x00          ; xy
    vmovd       xm3, r7d
    vpshufd     xm3, xm3, 0x00          ; xx

    push        r9q
    mov         r9d, r7d
    imul        r9d, r6d                ; xx * yy
    mov         eax, r8d
    imul        eax, eax                ; xy * xy (clobbers r6d = eax!)
    sub         r9d, eax                ; det
    vcvtsi2ss   xm4, xm4, r9d
    vmovss      xm0, [pf_93_255]
    vdivss      xm0, xm0, xm4           ; fr
    vmulss      xm4, xm0, [pf_63]
    vdivss      xm4, xm4, [pf_31]       ; fg = (fr * 63.0f) / 31.0f
    ; Build xm5 = [fr, fg, fr, fr]
    vshufps     xm5, xm0, xm4, 0x00     ; [fr, fr, fg, fg]
    vshufps     xm5, xm5, xm0, 0x08     ; [fr, fg, fr, fr]

    ; max_num = at1 * yy - at2 * xy
    ; min_num = at2 * xx - at1 * xy
    vpmulld     xm4, xm1, xm6           ; at1 * yy
    vpmulld     xm6, xm2, xm7           ; at2 * xy
    vpsubd      xm4, xm4, xm6           ; max_num
    vcvtdq2ps   xm4, xm4
    vmulps      xm4, xm4, xm5
    vaddps      xm4, xm4, [pf_half]
    vcvttps2dq  xm4, xm4
    vpxor       xm6, xm6, xm6
    vpmaxsd     xm4, xm4, xm6
    vpminsd     xm4, xm4, [pd_clip_max]

    vpmulld     xm2, xm2, xm3           ; at2 * xx
    vpmulld     xm1, xm1, xm7           ; at1 * xy
    vpsubd      xm2, xm2, xm1           ; min_num
    vcvtdq2ps   xm2, xm2
    vmulps      xm2, xm2, xm5
    vaddps      xm2, xm2, [pf_half]
    vcvttps2dq  xm2, xm2
    vpmaxsd     xm2, xm2, xm6
    vpminsd     xm2, xm2, [pd_clip_max]

    vmovd       r7d, xm4
    shl         r7d, 11
    vpextrd     r6d, xm4, 1
    shl         r6d, 5
    or          r7d, r6d
    vpextrd     r6d, xm4, 2
    or          r7d, r6d                ; new max16

    vmovd       r8d, xm2
    shl         r8d, 11
    vpextrd     r6d, xm2, 1
    shl         r6d, 5
    or          r8d, r6d
    vpextrd     r6d, xm2, 2
    or          r8d, r6d                ; new min16

    pop         r9q
    mov         r6d, [r5 + 60]          ; restore mask

.check_refined:
    ; Check if oldMin != min16 || oldMax != max16
    mov         eax, r8d
    shl         eax, 16
    or          eax, r7d
    cmp         eax, r9d
    mov         r6d, [r5 + 60]          ; restore mask (does not modify flags)
    je .store_color

    xor         r6d, r6d
    cmp         r7d, r8d
    je .store_color
    call        match_colors_avx2_core  ; r6d (eax) = new mask

.store_color:
    ; Branchless swap when max16 < min16 (eliminates ~50% branch mispredictions!)
    mov         r9d, r6d
    xor         r9d, 0x55555555
    cmp         r7d, r8d
    cmovl       r6d, r9d
    mov         r9d, r7d
    cmovl       r7d, r8d
    cmovl       r8d, r9d
    shl         r8d, 16
    or          r7d, r8d                ; max16 | (min16 << 16)
    shl         r6q, 32
    or          r6q, r7q
    mov         [r10q], r6q
    ret

;------------------------------------------------------------------------------
; Internal helper: const_color_store (R0 in r6d, G0 in r7d, B0 in r8d, out in r10q)
; Clobbers r6..r9
;------------------------------------------------------------------------------
ALIGN 16
const_color_store:
    lea         r9q, [pb_match5]
    movzx       r6d, word [r9q + r6q*2] ; r: lo=max, hi=min
    movzx       r8d, word [r9q + r8q*2] ; b: lo=max, hi=min
    lea         r9q, [pb_match6]
    movzx       r7d, word [r9q + r7q*2] ; g: lo=max, hi=min

    mov         r9d, r6d
    and         r9d, 0xFF
    shl         r9d, 11                 ; max_r << 11
    shr         r6d, 8
    shl         r6d, 11
    vmovd       xm0, r6d                ; save min_r << 11

    mov         r6d, r7d
    and         r6d, 0xFF
    shl         r6d, 5
    or          r9d, r6d                ; max16 |= max_g << 5
    shr         r7d, 8
    shl         r7d, 5                  ; min_g << 5

    mov         r6d, r8d
    and         r6d, 0xFF
    or          r9d, r6d                ; r9d = max16
    shr         r8d, 8
    or          r8d, r7d
    vmovd       r6d, xm0
    or          r8d, r6d                ; r8d = min16

    mov         r6d, 0xAAAAAAAA
    cmp         r9d, r8d
    jge .cc_noswap
    xchg        r9d, r8d
    xor         r6d, 0x55555555
.cc_noswap:
    shl         r8d, 16
    or          r9d, r8d
    shl         r6q, 32
    or          r6q, r9q
    mov         [r10q], r6q
    ret

;------------------------------------------------------------------------------
; Public AVX2 Entry Points
;------------------------------------------------------------------------------

; void ff_dxt1_enc_row_avx2(uint8_t *dst, ptrdiff_t stride, const uint8_t *block, int w_blocks)
cglobal dxt1_enc_row, 4,11,16, 64, dst, stride, block, w, stride3, scratch, t0, t1, t2, t3, t4
    test        wd, wd
    jle .done
    mov         scratchq, rsp
    lea         stride3q, [strideq + strideq*2]
.loop:
    LOAD_RGBA_4x4
    mov         t4q, dstq
    ; Fast constant_color check on full 32-bit RGBA pixels
    vpbroadcastd m4, xm6
    vpcmpeqd    m5, m4, m6
    vpcmpeqd    m4, m4, m7
    vpand       m4, m4, m5
    vpmovmskb   t0d, m4
    cmp         t0d, -1
    je .is_const
    call        compress_color_avx2_core
    jmp .next
.is_const:
    movzx       t0d, byte [blockq + 0]
    movzx       t1d, byte [blockq + 1]
    movzx       t2d, byte [blockq + 2]
    call        const_color_store
.next:
    add         dstq, 8
    add         blockq, 16
    dec         wd
    jnz .loop
.done:
    RET

; int ff_dxt1_enc_block_avx2(uint8_t *dst, ptrdiff_t stride, const uint8_t *block)
cglobal dxt1_enc_block, 3,11,16, 64, dst, stride, block, w, stride3, scratch, t0, t1, t2, t3, t4
    mov         scratchq, rsp
    lea         stride3q, [strideq + strideq*2]
    LOAD_RGBA_4x4
    mov         t4q, dstq
    vpbroadcastd m4, xm6
    vpcmpeqd    m5, m4, m6
    vpcmpeqd    m4, m4, m7
    vpand       m4, m4, m5
    vpmovmskb   t0d, m4
    cmp         t0d, -1
    je .is_const
    call        compress_color_avx2_core
    mov         eax, 8
    RET
.is_const:
    movzx       t0d, byte [blockq + 0]
    movzx       t1d, byte [blockq + 1]
    movzx       t2d, byte [blockq + 2]
    call        const_color_store
    mov         eax, 8
    RET

; void ff_dxt5_enc_row_avx2(uint8_t *dst, ptrdiff_t stride, const uint8_t *block, int w_blocks)
cglobal dxt5_enc_row, 4,11,16, 64, dst, stride, block, w, stride3, scratch, t0, t1, t2, t3, t4
    test        wd, wd
    jle .done
    mov         scratchq, rsp
    lea         stride3q, [strideq + strideq*2]
.loop:
    LOAD_RGBA_4x4
    ; Check constant_color BEFORE compress_alpha clobbers m6/m7!
    vpbroadcastd m4, xm6
    vpcmpeqd    m5, m4, m6
    vpcmpeqd    m4, m4, m7
    vpand       m4, m4, m5
    vpmovmskb   t4d, m4
    mov         [scratchq + 60], t4d

    COMPRESS_ALPHA_AVX2

    lea         t4q, [dstq + 8]
    cmp         dword [scratchq + 60], -1
    je .is_const
    call        compress_color_avx2_core
    jmp .next
.is_const:
    movzx       t0d, byte [blockq + 0]
    movzx       t1d, byte [blockq + 1]
    movzx       t2d, byte [blockq + 2]
    call        const_color_store
.next:
    add         dstq, 16
    add         blockq, 16
    dec         wd
    jnz .loop
.done:
    RET

; int ff_dxt5_enc_block_avx2(uint8_t *dst, ptrdiff_t stride, const uint8_t *block)
cglobal dxt5_enc_block, 3,11,16, 64, dst, stride, block, w, stride3, scratch, t0, t1, t2, t3, t4
    mov         scratchq, rsp
    lea         stride3q, [strideq + strideq*2]
    LOAD_RGBA_4x4
    vpbroadcastd m4, xm6
    vpcmpeqd    m5, m4, m6
    vpcmpeqd    m4, m4, m7
    vpand       m4, m4, m5
    vpmovmskb   t4d, m4
    mov         [scratchq + 60], t4d

    COMPRESS_ALPHA_AVX2

    lea         t4q, [dstq + 8]
    cmp         dword [scratchq + 60], -1
    je .is_const
    call        compress_color_avx2_core
    mov         eax, 16
    RET
.is_const:
    movzx       t0d, byte [blockq + 0]
    movzx       t1d, byte [blockq + 1]
    movzx       t2d, byte [blockq + 2]
    call        const_color_store
    mov         eax, 16
    RET

; void ff_dxt5ys_enc_row_avx2(uint8_t *dst, ptrdiff_t stride, const uint8_t *block, int w_blocks)
cglobal dxt5ys_enc_row, 4,11,16, 64, dst, stride, block, w, stride3, scratch, t0, t1, t2, t3, t4
    test        wd, wd
    jle .done
    mov         scratchq, rsp
    lea         stride3q, [strideq + strideq*2]
.loop:
    LOAD_RGBA_4x4
    RGBA_TO_YCOCG_16                    ; xm0=Co, xm1=Cg, xm2=0, xm3=Y

    ; constant_color check on [Co, Cg, 0, Y]
    vpbroadcastb xm4, xm0
    vpcmpeqb    xm4, xm4, xm0
    vpbroadcastb xm5, xm1
    vpcmpeqb    xm5, xm5, xm1
    vpand       xm4, xm4, xm5
    vpbroadcastb xm5, xm3
    vpcmpeqb    xm5, xm5, xm3
    vpand       xm4, xm4, xm5
    vpmovmskb   t4d, xm4
    mov         [scratchq + 60], t4d

    COMPRESS_ALPHA_AVX2                 ; compresses Y (xm3) -> [dstq + 0..7]

    lea         t4q, [dstq + 8]
    cmp         dword [scratchq + 60], 0xFFFF
    je .is_const
    call        compress_color_avx2_core
    jmp .next
.is_const:
    vmovd       t0d, xm0
    movzx       t0d, t0b
    vmovd       t1d, xm1
    movzx       t1d, t1b
    xor         t2d, t2d
    call        const_color_store
.next:
    add         dstq, 16
    add         blockq, 16
    dec         wd
    jnz .loop
.done:
    RET

; int ff_dxt5ys_enc_block_avx2(uint8_t *dst, ptrdiff_t stride, const uint8_t *block)
cglobal dxt5ys_enc_block, 3,11,16, 64, dst, stride, block, w, stride3, scratch, t0, t1, t2, t3, t4
    mov         scratchq, rsp
    lea         stride3q, [strideq + strideq*2]
    LOAD_RGBA_4x4
    RGBA_TO_YCOCG_16

    vpbroadcastb xm4, xm0
    vpcmpeqb    xm4, xm4, xm0
    vpbroadcastb xm5, xm1
    vpcmpeqb    xm5, xm5, xm1
    vpand       xm4, xm4, xm5
    vpbroadcastb xm5, xm3
    vpcmpeqb    xm5, xm5, xm3
    vpand       xm4, xm4, xm5
    vpmovmskb   t4d, xm4
    mov         [scratchq + 60], t4d

    COMPRESS_ALPHA_AVX2

    lea         t4q, [dstq + 8]
    cmp         dword [scratchq + 60], 0xFFFF
    je .is_const
    call        compress_color_avx2_core
    mov         eax, 16
    RET
.is_const:
    vmovd       t0d, xm0
    movzx       t0d, t0b
    vmovd       t1d, xm1
    movzx       t1d, t1b
    xor         t2d, t2d
    call        const_color_store
    mov         eax, 16
    RET

%endif ; HAVE_AVX2_EXTERNAL

;==============================================================================
; AVX-512 Implementations (16-wide ZMM pixel projections + k-mask branching!)
;==============================================================================

%if HAVE_AVX512_EXTERNAL

; Pure 256-bit AVX-512VL/BW/DQ (INIT_YMM avx512): uses k-masking, vpmovuswb,
; vpmovwb, vpmovb2m, kunpckbw, and 32 YMM registers WITHOUT triggering
; 512-bit ZMM License-2 frequency downclocking on Skylake-X!
INIT_YMM avx512

%macro COMPRESS_ALPHA_AVX512 0
    vpsrldq     xm4, xm3, 8
    vpminub     xm5, xm3, xm4
    vpmaxub     xm6, xm3, xm4
    vpsrldq     xm4, xm5, 4
    vpminub     xm5, xm5, xm4
    vpsrldq     xm4, xm6, 4
    vpmaxub     xm6, xm6, xm4
    vpsrldq     xm4, xm5, 2
    vpminub     xm5, xm5, xm4
    vpsrldq     xm4, xm6, 2
    vpmaxub     xm6, xm6, xm4
    vpsrldq     xm4, xm5, 1
    vpminub     xm5, xm5, xm4
    vpsrldq     xm4, xm6, 1
    vpmaxub     xm6, xm6, xm4

    vmovd       r7d, xm5
    movzx       r7d, r7b
    vmovd       r8d, xm6
    movzx       r8d, r8b
    mov         r9d, r7d
    shl         r9d, 8
    or          r9d, r8d
    cmp         r7d, r8d
    je %%alpha_const

    sub         r8d, r7d
    imul        r7d, r7d, 7
    mov         r6d, r8d
    shr         r6d, 1
    add         r6d, 2
    vmovd       xm15, r9d
    lea         r9d, [r8d - 1]
    cmp         r8d, 8
    cmovl       r6d, r9d
    vmovd       r9d, xm15
    sub         r6d, r7d

    vpmovzxbw   m4, xm3
    vpmullw     m4, m4, [pw_7]
    vpbroadcastw m5, r6d
    vpaddw      m4, m4, m5              ; alp

    lea         r6d, [r8d * 4]
    vpbroadcastw m5, r6d                ; dist4
    vpcmpw      k1, m4, m5, 5           ; alp >= dist4
    vmovdqu16   m8{k1}{z}, [pw_4]       ; ind = (alp >= dist4) ? 4 : 0
    vpsubw      m4{k1}, m4, m5

    lea         r6d, [r8d * 2]
    vpbroadcastw m5, r6d                ; dist2
    vpcmpw      k1, m4, m5, 5
    vpaddw      m8{k1}, m8, [pw_2]
    vpsubw      m4{k1}, m4, m5

    vpbroadcastw m5, r8d                ; dist
    vpcmpw      k1, m4, m5, 5
    vpaddw      m8{k1}, m8, [pw_1]

    vpmovwb     xm4, m8
    vmovdqa     xm5, [pb_alpha_lut]
    vpshufb     xm4, xm5, xm4

    vpmaddubsw  xm4, xm4, [pb_1_8]
    vpmaddwd    xm4, xm4, [pw_1_64]
    vpshufd     xm5, xm4, 0xB1
    vpslld      xm5, xm5, 12
    vpor        xm4, xm4, xm5
    vmovd       r6d, xm4
    vpextrd     r7d, xm4, 2
    shl         r7q, 40
    shl         r6q, 16
    or          r6q, r7q
    or          r6q, r9q
    mov         [dstq], r6q
    jmp %%alpha_done
%%alpha_const:
    mov         [dstq], r9q
%%alpha_done:
%endmacro

ALIGN 16
match_colors_avx512_core:
    mov         eax, r8d
    shl         eax, 16
    or          eax, r7d
    vmovd       xm0, eax
    vpshufb     xm0, xm0, [pb_c0c1_exp]

    vpmullw     xm0, xm0, [pw_565_shl]
    vpand       xm0, xm0, [pw_565_mask]
    vpsrlw      xm1, xm0, 8
    vpmulhuw    xm2, xm0, [pw_565_enc_mul]
    vpor        xm0, xm1, xm2

    vpshufd     xm1, xm0, 0x4E
    vpaddw      xm2, xm0, xm0
    vpaddw      xm2, xm2, xm1
    vpmulhuw    xm2, xm2, [pw_aaab]
    vpsrlw      xm2, xm2, 1

    vpsubw      xm3, xm0, xm1           ; [dirr, dirg, dirb, 0]
    vpshufd     xm4, xm3, 0x44
    vpmaddwd    xm5, xm0, xm4
    vpmaddwd    xm6, xm2, xm4
    vshufps     xm0, xm5, xm6, 0x88
    vshufps     xm1, xm5, xm6, 0xDD
    vpaddd      xm5, xm0, xm1           ; [s0, s1, s2, s3]

    vpshufd     xm6, xm5, 0x2D
    vpshufd     xm7, xm5, 0x0B
    vpaddd      xm6, xm6, xm7
    vpsrad      xm6, xm6, 1             ; [c0_point, half_point, c3_point, s0]

    vpbroadcastd m4, xm3                ; [dirr, dirg] x 8
    vpshufd     xm5, xm3, 0x55
    vpbroadcastd m5, xm5                ; [dirb, 0] x 8

    vpmaddwd    m0, m8, m4
    vpmaddwd    m2, m10, m5
    vpaddd      m0, m0, m2              ; dots[0..7]
    vpmaddwd    m1, m9, m4
    vpmaddwd    m2, m11, m5
    vpaddd      m1, m1, m2              ; dots[8..15]

    vpbroadcastd m2, xm6                ; c0_point
    vpshufd     xm7, xm6, 0x55
    vpbroadcastd m3, xm7                ; half_point
    vpshufd     xm7, xm6, 0xAA
    vpbroadcastd m4, xm7                ; c3_point

    ; 8+8 k-mask comparisons -> zero vpackssdw/vperm2i128 chain!
    vpcmpgtd    k1, m3, m0              ; h0
    vpcmpgtd    k2, m2, m0              ; c0_0
    vpcmpgtd    k3, m4, m0              ; c3_0
    kandnw      k2, k2, k1              ; h0 & ~c0_0
    kandnw      k3, k1, k3              ; ~h0 & c3_0
    korw        k2, k2, k3              ; bit1_0

    vpcmpgtd    k4, m3, m1              ; h1
    vpcmpgtd    k5, m2, m1              ; c0_1
    vpcmpgtd    k6, m4, m1              ; c3_1
    kandnw      k5, k5, k4              ; h1 & ~c0_1
    kandnw      k6, k4, k6              ; ~h1 & c3_1
    korw        k5, k5, k6              ; bit1_1

    kunpckbw    k1, k4, k1              ; bit0[0..15]
    kunpckbw    k2, k5, k2              ; bit1[0..15]
    vpmovm2b    xm0, k1
    vpmovm2b    xm1, k2
    vpunpcklbw  xm2, xm0, xm1
    vpunpckhbw  xm3, xm0, xm1
    vinserti128 m2, m2, xm3, 1
    vpmovb2m    k1, m2
    kmovd       eax, k1
    ret

ALIGN 16
compress_color_avx512_core:
    vmovdqu     [r5 +  0], xm0
    vmovdqu     [r5 + 16], xm1
    vmovdqu     [r5 + 32], xm2

    vpmovzxbw   m12, xm0
    vpmovzxbw   m13, xm1
    vpmovzxbw   m14, xm2
    vpxor       xm7, xm7, xm7

    vpunpcklbw  xm4, xm0, xm1
    vpunpckhbw  xm5, xm0, xm1
    vpmovzxbw   m8, xm4
    vpmovzxbw   m9, xm5
    vpunpcklbw  xm4, xm2, xm7
    vpunpckhbw  xm5, xm2, xm7
    vpmovzxbw   m10, xm4
    vpmovzxbw   m11, xm5

    vinserti128 m0, m0, xm1, 1
    vpxor       m7, m7, m7
    vpsadbw     m3, m0, m7
    vpshufd     m4, m3, 0x4E
    vpaddd      m3, m3, m4
    vmovd       r6d, xm3
    vextracti128 xm4, m3, 1
    vmovd       r7d, xm4

    vpsadbw     xm3, xm2, xm7
    vpshufd     xm4, xm3, 0x4E
    vpaddd      xm3, xm3, xm4
    vmovd       r8d, xm3

    vmovd       xm6, r6d
    vpinsrd     xm6, xm6, r7d, 1
    vpinsrd     xm6, xm6, r8d, 2
    vmovdqu     [r5 + 48], xm6

    vmovd       r9d, xm0
    movzx       r9d, r9b
    add         r6d, r9d
    add         r6d, 8
    shr         r6d, 4
    vpbroadcastw m3, r6d

    vmovd       r9d, xm1
    movzx       r9d, r9b
    add         r7d, r9d
    add         r7d, 8
    shr         r7d, 4
    vpbroadcastw m4, r7d

    vmovd       r9d, xm2
    movzx       r9d, r9b
    add         r8d, r9d
    add         r8d, 8
    shr         r8d, 4
    vpbroadcastw m5, r8d

    vpsrldq     m6, m0, 8
    vpminub     m7, m0, m6
    vpmaxub     m0, m0, m6
    vpsrldq     m6, m7, 4
    vpminub     m7, m7, m6
    vpsrldq     m6, m0, 4
    vpmaxub     m0, m0, m6
    vpsrldq     m6, m7, 2
    vpminub     m7, m7, m6
    vpsrldq     m6, m0, 2
    vpmaxub     m0, m0, m6
    vpsrldq     m6, m7, 1
    vpminub     m7, m7, m6
    vpsrldq     m6, m0, 1
    vpmaxub     m0, m0, m6
    vmovd       r6d, xm0
    vmovd       r9d, xm7
    movzx       r6d, r6b
    movzx       r9d, r9b
    sub         r6d, r9d
    vextracti128 xm0, m0, 1
    vextracti128 xm7, m7, 1
    vmovd       r7d, xm0
    vmovd       r9d, xm7
    movzx       r7d, r7b
    movzx       r9d, r9b
    sub         r7d, r9d

    vpsrldq     xm6, xm2, 8
    vpminub     xm7, xm2, xm6
    vpmaxub     xm2, xm2, xm6
    vpsrldq     xm6, xm7, 4
    vpminub     xm7, xm7, xm6
    vpsrldq     xm6, xm2, 4
    vpmaxub     xm2, xm2, xm6
    vpsrldq     xm6, xm7, 2
    vpminub     xm7, xm7, xm6
    vpsrldq     xm6, xm2, 2
    vpmaxub     xm2, xm2, xm6
    vpsrldq     xm6, xm7, 1
    vpminub     xm7, xm7, xm6
    vpsrldq     xm6, xm2, 1
    vpmaxub     xm2, xm2, xm6
    vmovd       r8d, xm2
    vmovd       r9d, xm7
    movzx       r8d, r8b
    movzx       r9d, r9b
    sub         r8d, r9d

    vmovd       xm15, r6d
    vpinsrd     xm15, xm15, r7d, 1
    vpinsrd     xm15, xm15, r8d, 2
    vcvtdq2ps   xm15, xm15

    vpsubw      m3, m12, m3
    vpsubw      m4, m13, m4
    vpsubw      m5, m14, m5

    vpmaddwd    m0, m3, m3
    vpmaddwd    m1, m3, m4
    vpmaddwd    m2, m3, m5
    vpmaddwd    m3, m4, m4
    vpmaddwd    m6, m4, m5
    vpmaddwd    m7, m5, m5

    vpunpckldq  m4, m0, m1
    vpunpckhdq  m5, m0, m1
    vpaddd      m0, m4, m5
    vpunpckldq  m4, m2, m3
    vpunpckhdq  m5, m2, m3
    vpaddd      m2, m4, m5
    vpunpcklqdq m4, m0, m2
    vpunpckhqdq m5, m0, m2
    vpaddd      m0, m4, m5
    vextracti128 xm1, m0, 1
    vpaddd      xm0, xm0, xm1

    vpunpckldq  m4, m6, m7
    vpunpckhdq  m5, m6, m7
    vpaddd      m6, m4, m5
    vpunpcklqdq m4, m6, m6
    vpunpckhqdq m5, m6, m6
    vpaddd      m6, m4, m5
    vextracti128 xm7, m6, 1
    vpaddd      xm6, xm6, xm7

    vinserti128 m0, m0, xm6, 1
    vcvtdq2ps   m0, m0
    vdivps      m0, m0, [pf_255_8]
    vextracti128 xm6, m0, 1

    vshufps     xm4, xm0, xm6, 0x4D
    vshufps     xm1, xm0, xm6, 0x02
    vshufps     xm5, xm1, xm6, 0x58

%rep 4
    vshufps     xm1, xm15, xm15, 0x00
    vshufps     xm2, xm15, xm15, 0x55
    vshufps     xm3, xm15, xm15, 0xAA
    vmulps      xm1, xm1, xm0
    vmulps      xm2, xm2, xm4
    vmulps      xm3, xm3, xm5
    vaddps      xm1, xm1, xm2
    vaddps      xm15, xm1, xm3
%endrep

    vandps      xm1, xm15, [pd_7fffffff]
    vshufps     xm2, xm1, xm1, 0x55
    vshufps     xm3, xm1, xm1, 0xAA
    vmaxss      xm1, xm1, xm2
    vmaxss      xm1, xm1, xm3
    vcomiss     xm1, [pf_4]
    jb .pca_luma

    vcvtss2sd   xm1, xm1, xm1
    vmovsd      xm2, [pd_512_0]
    vdivsd      xm1, xm2, xm1
    vbroadcastsd m1, xm1
    vcvtps2pd   m2, xm15
    vmulpd      m2, m2, m1
    vcvttpd2dq  xm3, m2
    jmp .pca_project
.pca_luma:
    vmovdqa     xm3, [pd_luma_dir]

.pca_project:
    vpackssdw   xm3, xm3, xm3
    vpbroadcastd m4, xm3
    vpshufd     xm5, xm3, 0x55
    vpbroadcastd m5, xm5
    vpmaddwd    m0, m8, m4
    vpmaddwd    m2, m10, m5
    vpaddd      m0, m0, m2              ; dot[0..7]
    vpmaddwd    m1, m9, m4
    vpmaddwd    m2, m11, m5
    vpaddd      m1, m1, m2              ; dot[8..15]

    vpminsd     m2, m0, m1
    vpmaxsd     m3, m0, m1
    vextracti128 xm4, m2, 1
    vpminsd     xm2, xm2, xm4
    vpshufd     xm4, xm2, 0x4E
    vpminsd     xm2, xm2, xm4
    vpshufd     xm4, xm2, 0xB1
    vpminsd     xm2, xm2, xm4
    vpbroadcastd m2, xm2                ; mind

    vextracti128 xm4, m3, 1
    vpmaxsd     xm3, xm3, xm4
    vpshufd     xm4, xm3, 0x4E
    vpmaxsd     xm3, xm3, xm4
    vpshufd     xm4, xm3, 0xB1
    vpmaxsd     xm3, xm3, xm4
    vpbroadcastd m3, xm3                ; maxd

    ; Exact FIRST min/max index via k-masks + kunpckbw + bsf!
    vpcmpeqd    k1, m0, m2
    vpcmpeqd    k2, m1, m2
    kunpckbw    k1, k2, k1
    kmovw       r8d, k1
    bsf         r8d, r8d

    vpcmpeqd    k1, m0, m3
    vpcmpeqd    k2, m1, m3
    kunpckbw    k1, k2, k1
    kmovw       r7d, k1
    bsf         r7d, r7d

    movzx       r6d, byte [r5 + r7q + 0]
    vmovd       xm0, r6d
    movzx       r6d, byte [r5 + r7q + 16]
    vpinsrw     xm0, xm0, r6d, 1
    movzx       r6d, byte [r5 + r7q + 32]
    vpinsrw     xm0, xm0, r6d, 2

    movzx       r6d, byte [r5 + r8q + 0]
    vpinsrw     xm0, xm0, r6d, 4
    movzx       r6d, byte [r5 + r8q + 16]
    vpinsrw     xm0, xm0, r6d, 5
    movzx       r6d, byte [r5 + r8q + 32]
    vpinsrw     xm0, xm0, r6d, 6

    vpmullw     xm0, xm0, [pw_rgb565_mul]
    vpaddw      xm0, xm0, [pw_128]
    vpmulhuw    xm0, xm0, [pw_257]

    vpextrw     r7d, xm0, 0
    shl         r7d, 11
    vpextrw     r6d, xm0, 1
    shl         r6d, 5
    or          r7d, r6d
    vpextrw     r6d, xm0, 2
    or          r7d, r6d

    vpextrw     r8d, xm0, 4
    shl         r8d, 11
    vpextrw     r6d, xm0, 5
    shl         r6d, 5
    or          r8d, r6d
    vpextrw     r6d, xm0, 6
    or          r8d, r6d

    xor         r6d, r6d
    cmp         r7d, r8d
    je .do_refine
    call        match_colors_avx512_core

.do_refine:
    mov         r9d, r8d
    shl         r9d, 16
    or          r9d, r7d
    mov         [r5 + 60], r6d

    mov         r7d, r6d
    shl         r7d, 2
    xor         r7d, r6d
    cmp         r7d, 4
    jae .refine_general

    vmovd       xm0, r6d
    mov         r6d, [r5 + 48]
    add         r6d, 8
    shr         r6d, 4
    lea         r8q, [pb_match5]
    movzx       r6d, word [r8q + r6q*2]
    mov         r7d, r6d
    and         r7d, 0xFF
    shl         r7d, 11
    shr         r6d, 8
    shl         r6d, 11
    vmovd       xm1, r6d

    mov         r6d, [r5 + 52]
    add         r6d, 8
    shr         r6d, 4
    lea         r8q, [pb_match6]
    movzx       r8d, word [r8q + r6q*2]
    mov         r6d, r8d
    and         r6d, 0xFF
    shl         r6d, 5
    or          r7d, r6d
    shr         r8d, 8
    shl         r8d, 5
    vmovd       r6d, xm1
    or          r6d, r8d
    vmovd       xm1, r6d

    mov         r6d, [r5 + 56]
    add         r6d, 8
    shr         r6d, 4
    lea         r8q, [pb_match5]
    movzx       r8d, word [r8q + r6q*2]
    mov         r6d, r8d
    and         r6d, 0xFF
    or          r7d, r6d
    shr         r8d, 8
    vmovd       r6d, xm1
    or          r8d, r6d
    vmovd       r6d, xm0
    jmp .check_refined

.refine_general:
    vmovd       xm0, r6d
    vpshufb     xm0, xm0, [pb_mask_rep]
    vpmovzxbw   m0, xm0
    vpmullw     m0, m0, [pw_2bit_shl]
    vpsrlw      m0, m0, 14
    vpor        m0, m0, [pw_8000]
    vmovdqa     m1, [pb_w1tab]
    vpshufb     m0, m1, m0

    vpmaddwd    m1, m0, m12
    vpmaddwd    m2, m0, m13
    vpmaddwd    m3, m0, m14
    vpmaddwd    m4, m0, m0
    vpmaddwd    m5, m0, [pw_1]

    vpunpckldq  m6, m1, m2
    vpunpckhdq  m7, m1, m2
    vpaddd      m1, m6, m7
    vpunpckldq  m6, m3, m4
    vpunpckhdq  m7, m3, m4
    vpaddd      m3, m6, m7
    vpunpcklqdq m6, m1, m3
    vpunpckhqdq m7, m1, m3
    vpaddd      m1, m6, m7
    vextracti128 xm2, m1, 1
    vpaddd      xm1, xm1, xm2

    vextracti128 xm6, m5, 1
    vpaddd      xm5, xm5, xm6
    vpshufd     xm6, xm5, 0x4E
    vpaddd      xm5, xm5, xm6
    vpshufd     xm6, xm5, 0xB1
    vpaddd      xm5, xm5, xm6
    vmovd       r6d, xm5
    vpextrd     r7d, xm1, 3

    lea         r8d, [r6d + r6d*2]
    sub         r8d, r7d
    mov         r6d, 144
    sub         r6d, r8d
    sub         r6d, r8d
    sub         r6d, r7d

    vmovdqu     xm2, [r5 + 48]
    vpaddd      xm3, xm2, xm2
    vpaddd      xm2, xm2, xm3
    vpsubd      xm2, xm2, xm1

    vpbroadcastd xm6, r6d
    vpbroadcastd xm7, r8d
    vpbroadcastd xm3, r7d

    push        r9q
    mov         r9d, r7d
    imul        r9d, r6d
    mov         eax, r8d
    imul        eax, eax
    sub         r9d, eax
    vcvtsi2ss   xm4, xm4, r9d
    vmovss      xm0, [pf_93_255]
    vdivss      xm0, xm0, xm4
    vmulss      xm4, xm0, [pf_63]
    vdivss      xm4, xm4, [pf_31]
    vshufps     xm5, xm0, xm4, 0x00
    vshufps     xm5, xm5, xm0, 0x08

    vpmulld     xm4, xm1, xm6
    vpmulld     xm6, xm2, xm7
    vpsubd      xm4, xm4, xm6
    vcvtdq2ps   xm4, xm4
    vmulps      xm4, xm4, xm5
    vaddps      xm4, xm4, [pf_half]
    vcvttps2dq  xm4, xm4
    vpxor       xm6, xm6, xm6
    vpmaxsd     xm4, xm4, xm6
    vpminsd     xm4, xm4, [pd_clip_max]

    vpmulld     xm2, xm2, xm3
    vpmulld     xm1, xm1, xm7
    vpsubd      xm2, xm2, xm1
    vcvtdq2ps   xm2, xm2
    vmulps      xm2, xm2, xm5
    vaddps      xm2, xm2, [pf_half]
    vcvttps2dq  xm2, xm2
    vpmaxsd     xm2, xm2, xm6
    vpminsd     xm2, xm2, [pd_clip_max]

    vmovd       r7d, xm4
    shl         r7d, 11
    vpextrd     r6d, xm4, 1
    shl         r6d, 5
    or          r7d, r6d
    vpextrd     r6d, xm4, 2
    or          r7d, r6d

    vmovd       r8d, xm2
    shl         r8d, 11
    vpextrd     r6d, xm2, 1
    shl         r6d, 5
    or          r8d, r6d
    vpextrd     r6d, xm2, 2
    or          r8d, r6d

    pop         r9q

.check_refined:
    mov         eax, r8d
    shl         eax, 16
    or          eax, r7d
    cmp         eax, r9d
    mov         r6d, [r5 + 60]
    je .store_color

    xor         r6d, r6d
    cmp         r7d, r8d
    je .store_color
    call        match_colors_avx512_core

.store_color:
    mov         r9d, r6d
    xor         r9d, 0x55555555
    cmp         r7d, r8d
    cmovl       r6d, r9d
    mov         r9d, r7d
    cmovl       r7d, r8d
    cmovl       r8d, r9d
    shl         r8d, 16
    or          r7d, r8d
    shl         r6q, 32
    or          r6q, r7q
    mov         [r10q], r6q
    ret

; Public 256-bit AVX-512VL Entry Points (zero License-2 frequency throttle!)
cglobal dxt1_enc_row, 4,11,16, 64, dst, stride, block, w, stride3, scratch, t0, t1, t2, t3, t4
    test        wd, wd
    jle .done
    mov         scratchq, rsp
    lea         stride3q, [strideq + strideq*2]
.loop:
    LOAD_RGBA_4x4
    mov         t4q, dstq
    vpbroadcastd m4, xm6
    vpcmpeqd    k1, m4, m6
    vpcmpeqd    k2, m4, m7
    kandw       k1, k1, k2
    kmovw       t0d, k1
    cmp         t0d, 0xFF
    je .is_const
    call        compress_color_avx512_core
    jmp .next
.is_const:
    movzx       t0d, byte [blockq + 0]
    movzx       t1d, byte [blockq + 1]
    movzx       t2d, byte [blockq + 2]
    call        const_color_store
.next:
    add         dstq, 8
    add         blockq, 16
    dec         wd
    jnz .loop
.done:
    RET

cglobal dxt1_enc_block, 3,11,16, 64, dst, stride, block, w, stride3, scratch, t0, t1, t2, t3, t4
    mov         scratchq, rsp
    lea         stride3q, [strideq + strideq*2]
    LOAD_RGBA_4x4
    mov         t4q, dstq
    vpbroadcastd m4, xm6
    vpcmpeqd    k1, m4, m6
    vpcmpeqd    k2, m4, m7
    kandw       k1, k1, k2
    kmovw       t0d, k1
    cmp         t0d, 0xFF
    je .is_const
    call        compress_color_avx512_core
    mov         eax, 8
    RET
.is_const:
    movzx       t0d, byte [blockq + 0]
    movzx       t1d, byte [blockq + 1]
    movzx       t2d, byte [blockq + 2]
    call        const_color_store
    mov         eax, 8
    RET

cglobal dxt5_enc_row, 4,11,16, 64, dst, stride, block, w, stride3, scratch, t0, t1, t2, t3, t4
    test        wd, wd
    jle .done
    mov         scratchq, rsp
    lea         stride3q, [strideq + strideq*2]
.loop:
    LOAD_RGBA_4x4
    vpbroadcastd m4, xm6
    vpcmpeqd    k1, m4, m6
    vpcmpeqd    k2, m4, m7
    kandw       k1, k1, k2
    kmovw       t4d, k1
    mov         [scratchq + 60], t4d

    COMPRESS_ALPHA_AVX512

    lea         t4q, [dstq + 8]
    cmp         dword [scratchq + 60], 0xFF
    je .is_const
    call        compress_color_avx512_core
    jmp .next
.is_const:
    movzx       t0d, byte [blockq + 0]
    movzx       t1d, byte [blockq + 1]
    movzx       t2d, byte [blockq + 2]
    call        const_color_store
.next:
    add         dstq, 16
    add         blockq, 16
    dec         wd
    jnz .loop
.done:
    RET

cglobal dxt5_enc_block, 3,11,16, 64, dst, stride, block, w, stride3, scratch, t0, t1, t2, t3, t4
    mov         scratchq, rsp
    lea         stride3q, [strideq + strideq*2]
    LOAD_RGBA_4x4
    vpbroadcastd m4, xm6
    vpcmpeqd    k1, m4, m6
    vpcmpeqd    k2, m4, m7
    kandw       k1, k1, k2
    kmovw       t4d, k1
    mov         [scratchq + 60], t4d

    COMPRESS_ALPHA_AVX512

    lea         t4q, [dstq + 8]
    cmp         dword [scratchq + 60], 0xFF
    je .is_const
    call        compress_color_avx512_core
    mov         eax, 16
    RET
.is_const:
    movzx       t0d, byte [blockq + 0]
    movzx       t1d, byte [blockq + 1]
    movzx       t2d, byte [blockq + 2]
    call        const_color_store
    mov         eax, 16
    RET

cglobal dxt5ys_enc_row, 4,11,16, 64, dst, stride, block, w, stride3, scratch, t0, t1, t2, t3, t4
    test        wd, wd
    jle .done
    mov         scratchq, rsp
    lea         stride3q, [strideq + strideq*2]
.loop:
    LOAD_RGBA_4x4
    vpmovzxbw   m4, xm0
    vpmovzxbw   m5, xm1
    vpmovzxbw   m6, xm2
    vpxor       m7, m7, m7
    vpavgw      m5, m5, m7
    vpaddw      m0, m4, m6
    vpaddw      m0, m0, [pw_2]
    vpsrlw      m0, m0, 2
    vpsubw      m1, m4, m6
    vpaddw      m1, m1, [pw_1]
    vpsraw      m1, m1, 1
    vpaddw      m1, m1, [pw_128]
    vpsubw      m2, m5, m0
    vpaddw      m2, m2, [pw_128]
    vpaddw      m3, m5, m0
    vpmovuswb   xm0, m1
    vpmovuswb   xm1, m2
    vpmovuswb   xm3, m3
    vpxor       xm2, xm2, xm2

    vpbroadcastb xm4, xm0
    vpcmpeqb    k1, xm4, xm0
    vpbroadcastb xm5, xm1
    vpcmpeqb    k2, xm5, xm1
    kandw       k1, k1, k2
    vpbroadcastb xm5, xm3
    vpcmpeqb    k2, xm5, xm3
    kandw       k1, k1, k2
    kmovw       t4d, k1
    mov         [scratchq + 60], t4d

    COMPRESS_ALPHA_AVX512

    lea         t4q, [dstq + 8]
    cmp         dword [scratchq + 60], 0xFFFF
    je .is_const
    call        compress_color_avx512_core
    jmp .next
.is_const:
    vmovd       t0d, xm0
    movzx       t0d, t0b
    vmovd       t1d, xm1
    movzx       t1d, t1b
    xor         t2d, t2d
    call        const_color_store
.next:
    add         dstq, 16
    add         blockq, 16
    dec         wd
    jnz .loop
.done:
    RET

cglobal dxt5ys_enc_block, 3,11,16, 64, dst, stride, block, w, stride3, scratch, t0, t1, t2, t3, t4
    mov         scratchq, rsp
    lea         stride3q, [strideq + strideq*2]
    LOAD_RGBA_4x4
    vpmovzxbw   m4, xm0
    vpmovzxbw   m5, xm1
    vpmovzxbw   m6, xm2
    vpxor       m7, m7, m7
    vpavgw      m5, m5, m7
    vpaddw      m0, m4, m6
    vpaddw      m0, m0, [pw_2]
    vpsrlw      m0, m0, 2
    vpsubw      m1, m4, m6
    vpaddw      m1, m1, [pw_1]
    vpsraw      m1, m1, 1
    vpaddw      m1, m1, [pw_128]
    vpsubw      m2, m5, m0
    vpaddw      m2, m2, [pw_128]
    vpaddw      m3, m5, m0
    vpmovuswb   xm0, m1
    vpmovuswb   xm1, m2
    vpmovuswb   xm3, m3
    vpxor       xm2, xm2, xm2

    vpbroadcastb xm4, xm0
    vpcmpeqb    k1, xm4, xm0
    vpbroadcastb xm5, xm1
    vpcmpeqb    k2, xm5, xm1
    kandw       k1, k1, k2
    vpbroadcastb xm5, xm3
    vpcmpeqb    k2, xm5, xm3
    kandw       k1, k1, k2
    kmovw       t4d, k1
    mov         [scratchq + 60], t4d

    COMPRESS_ALPHA_AVX512

    lea         t4q, [dstq + 8]
    cmp         dword [scratchq + 60], 0xFFFF
    je .is_const
    call        compress_color_avx512_core
    mov         eax, 16
    RET
.is_const:
    vmovd       t0d, xm0
    movzx       t0d, t0b
    vmovd       t1d, xm1
    movzx       t1d, t1b
    xor         t2d, t2d
    call        const_color_store
    mov         eax, 16
    RET

%endif ; HAVE_AVX512_EXTERNAL
%endif ; ARCH_X86_64
