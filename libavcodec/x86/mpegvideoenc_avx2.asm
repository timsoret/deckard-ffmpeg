;*****************************************************************************
;* AVX2 MPEG video encoder 8-bit quantization (QMAT_SHIFT = 21)
;* Copyright (c) 2026 Deckard FFmpeg contributors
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
;*****************************************************************************

%include "libavutil/x86/x86util.asm"

%if ARCH_X86_64

SECTION_RODATA 32

mpv_inv_zigzag16_avx2:
    dw  1,  2,  6,  7, 15, 16, 28, 29,  3,  5,  8, 14, 17, 27, 30, 43
    dw  4,  9, 13, 18, 26, 31, 42, 44, 10, 12, 19, 25, 32, 41, 45, 54
    dw 11, 20, 24, 33, 40, 46, 53, 55, 21, 23, 34, 39, 47, 52, 56, 61
    dw 22, 35, 38, 48, 51, 57, 60, 62, 36, 37, 49, 50, 58, 59, 63, 64

SECTION .text

; Quantize 8 coeffs (XMM %1) using 32-bit qmat at %2, bias == 0 fast path,
; accumulate 32-bit bitwise-OR into m13, output 8x int32 abs magnitudes in %3 (YMM).
%macro MPV_QUANT8_AVX2_NOBIAS 3
    vpabsw      xm4, %1
    vpmovzxwd   m4, xm4
    vmovdqu     m5, %2

    vpmuludq    m6, m4, m5
    vpsrlq      m4, m4, 32
    vpsrlq      m5, m5, 32
    vpmuludq    m4, m4, m5
    vpsrlq      m6, m6, 21
    vpsllq      m4, m4, 11
    vpblendd    %3, m6, m4, 0xAA
    vpor        m13, m13, %3
%endmacro

; Quantize 8 coeffs (XMM %1) using 32-bit qmat at %2, int64 bias in m9, zero in m10,
; accumulate 32-bit bitwise-OR into m13, output 8x int32 abs magnitudes in %3 (YMM).
; Clobbers m4..m7.
%macro MPV_QUANT8_AVX2 3
    vpabsw      xm4, %1
    vpmovzxwd   m4, xm4
    vmovdqu     m5, %2

    vpmuludq    m6, m4, m5
    vpaddq      m6, m6, m9
    vpcmpgtq    m7, m6, m10
    vpand       m6, m6, m7
    vpsrlq      m6, m6, 21

    vpsrlq      m4, m4, 32
    vpsrlq      m5, m5, 32
    vpmuludq    m4, m4, m5
    vpaddq      m4, m4, m9
    vpcmpgtq    m7, m4, m10
    vpand       m4, m4, m7
    vpsrlq      m4, m4, 21
    vpsllq      m4, m4, 32

    vpor        %3, m6, m4
    vpor        m13, m13, %3
%endmacro

INIT_YMM avx2

; int ff_mpv_quantize_q21_avx2(int16_t *block, const int *qmat, int bias,
;                              int start_last_p1, int perm_type, int *max_out)
; Note: r6 == rax on Win64 & SysV.
cglobal mpv_quantize_q21, 6, 7, 14, blk, qmat, bias, start, perm, maxp, retv
    vpxor       m10, m10, m10
    vpxor       m13, m13, m13         ; 32-bit max bitwise-OR accumulator

    test        biasd, biasd
    jnz         .general_bias

    vmovdqu     m0, [blkq     ]
    vextracti128 xm8, m0, 1
    MPV_QUANT8_AVX2_NOBIAS xm0, [qmatq      ], m11
    MPV_QUANT8_AVX2_NOBIAS xm8, [qmatq +  32], m12
    vpackssdw   m11, m11, m12
    vpermq      m11, m11, 0xD8
    vpsignw     m0, m11, m0

    vmovdqu     m1, [blkq + 32]
    vextracti128 xm8, m1, 1
    MPV_QUANT8_AVX2_NOBIAS xm1, [qmatq +  64], m11
    MPV_QUANT8_AVX2_NOBIAS xm8, [qmatq +  96], m12
    vpackssdw   m11, m11, m12
    vpermq      m11, m11, 0xD8
    vpsignw     m1, m11, m1

    vmovdqu     m2, [blkq + 64]
    vextracti128 xm8, m2, 1
    MPV_QUANT8_AVX2_NOBIAS xm2, [qmatq + 128], m11
    MPV_QUANT8_AVX2_NOBIAS xm8, [qmatq + 160], m12
    vpackssdw   m11, m11, m12
    vpermq      m11, m11, 0xD8
    vpsignw     m2, m11, m2

    vmovdqu     m3, [blkq + 96]
    vextracti128 xm8, m3, 1
    MPV_QUANT8_AVX2_NOBIAS xm3, [qmatq + 192], m11
    MPV_QUANT8_AVX2_NOBIAS xm8, [qmatq + 224], m12
    vpackssdw   m11, m11, m12
    vpermq      m11, m11, 0xD8
    vpsignw     m3, m11, m3
    jmp         .done_quant

.general_bias:
    movsxd      biasq, biasd
    vmovq       xm9, biasq
    vpbroadcastq m9, xm9

    ; Row 0..1 -> m0
    vmovdqu     m0, [blkq     ]
    vextracti128 xm8, m0, 1
    MPV_QUANT8_AVX2 xm0, [qmatq      ], m11
    MPV_QUANT8_AVX2 xm8, [qmatq +  32], m12
    vpackssdw   m11, m11, m12
    vpermq      m11, m11, 0xD8
    vpsignw     m0, m11, m0

    ; Row 2..3 -> m1
    vmovdqu     m1, [blkq + 32]
    vextracti128 xm8, m1, 1
    MPV_QUANT8_AVX2 xm1, [qmatq +  64], m11
    MPV_QUANT8_AVX2 xm8, [qmatq +  96], m12
    vpackssdw   m11, m11, m12
    vpermq      m11, m11, 0xD8
    vpsignw     m1, m11, m1

    ; Row 4..5 -> m2
    vmovdqu     m2, [blkq + 64]
    vextracti128 xm8, m2, 1
    MPV_QUANT8_AVX2 xm2, [qmatq + 128], m11
    MPV_QUANT8_AVX2 xm8, [qmatq + 160], m12
    vpackssdw   m11, m11, m12
    vpermq      m11, m11, 0xD8
    vpsignw     m2, m11, m2

    ; Row 6..7 -> m3
    vmovdqu     m3, [blkq + 96]
    vextracti128 xm8, m3, 1
    MPV_QUANT8_AVX2 xm3, [qmatq + 192], m11
    MPV_QUANT8_AVX2 xm8, [qmatq + 224], m12
    vpackssdw   m11, m11, m12
    vpermq      m11, m11, 0xD8
    vpsignw     m3, m11, m3

.done_quant:
    ; Horizontal 32-bit bitwise-OR of m13 -> *maxp
    vextracti128 xm4, m13, 1
    vpor        xm13, xm13, xm4
    vpshufd     xm4, xm13, 0x4E
    vpor        xm13, xm13, xm4
    vpshufd     xm4, xm13, 0xB1
    vpor        xm13, xm13, xm4
    vmovd       [maxpq], xm13

    ; Compute last_non_zero_p1 (initialized to startd: 1 for intra, 0 for inter)
    vmovd       xm4, startd
    vpbroadcastw m4, xm4
    vpcmpeqw    m5, m0, m10
    vpandn      m5, m5, [mpv_inv_zigzag16_avx2     ]
    vpmaxsw     m4, m4, m5
    vpcmpeqw    m5, m1, m10
    vpandn      m5, m5, [mpv_inv_zigzag16_avx2 + 32]
    vpmaxsw     m4, m4, m5
    vpcmpeqw    m5, m2, m10
    vpandn      m5, m5, [mpv_inv_zigzag16_avx2 + 64]
    vpmaxsw     m4, m4, m5
    vpcmpeqw    m5, m3, m10
    vpandn      m5, m5, [mpv_inv_zigzag16_avx2 + 96]
    vpmaxsw     m4, m4, m5

    vextracti128 xm5, m4, 1
    vpmaxsw     xm4, xm4, xm5
    vpsrldq     xm5, xm4, 8
    vpmaxsw     xm4, xm4, xm5
    vpsrldq     xm5, xm4, 4
    vpmaxsw     xm4, xm4, xm5
    vpsrldq     xm5, xm4, 2
    vpmaxsw     xm4, xm4, xm5
    vmovd       retvd, xm4
    and         retvd, 0xFFFF

    ; In-register 8x8 transpose if FF_IDCT_PERM_TRANSPOSE (3)
    cmp         permd, 3
    jne         .store_done
    vperm2i128  m4, m0, m2, 0x20
    vperm2i128  m5, m0, m2, 0x31
    vperm2i128  m6, m1, m3, 0x20
    vperm2i128  m7, m1, m3, 0x31
    vpunpcklwd  m0, m4, m5
    vpunpckhwd  m1, m4, m5
    vpunpcklwd  m2, m6, m7
    vpunpckhwd  m3, m6, m7
    vpunpckldq  m4, m0, m2
    vpunpckhdq  m5, m0, m2
    vpunpckldq  m6, m1, m3
    vpunpckhdq  m7, m1, m3
    vpermq      m0, m4, 0xD8
    vpermq      m1, m5, 0xD8
    vpermq      m2, m6, 0xD8
    vpermq      m3, m7, 0xD8

.store_done:
    vmovdqu     [blkq     ], m0
    vmovdqu     [blkq + 32], m1
    vmovdqu     [blkq + 64], m2
    vmovdqu     [blkq + 96], m3
    RET

%endif ; ARCH_X86_64
