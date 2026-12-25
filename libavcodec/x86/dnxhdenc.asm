;************************************************************************
;* VC3/DNxHD SIMD functions
;* Copyright (c) 2007 Baptiste Coudurier <baptiste dot coudurier at smartjog dot com>
;* Copyright (c) 2014 Tiancheng "Timothy" Gu <timothygu99@gmail.com>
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
;******************************************************************************

%include "libavutil/x86/x86util.asm"

SECTION_RODATA 64

%if ARCH_X86_64
dnxhd_zz_idx_lo:
    dw  0,  1,  8, 16,  9,  2,  3, 10, 17, 24, 32, 25, 18, 11,  4,  5
    dw 12, 19, 26, 33, 40, 48, 41, 34, 27, 20, 13,  6,  7, 14, 21, 28
dnxhd_zz_idx_hi:
    dw 35, 42, 49, 56, 57, 50, 43, 36, 29, 22, 15, 23, 30, 37, 44, 51
    dw 58, 59, 52, 45, 38, 31, 39, 46, 53, 60, 61, 54, 47, 55, 62, 63

ALIGN 32
dnxhd_inv_zigzag16:
    dw  1,  2,  6,  7, 15, 16, 28, 29,  3,  5,  8, 14, 17, 27, 30, 43
    dw  4,  9, 13, 18, 26, 31, 42, 44, 10, 12, 19, 25, 32, 41, 45, 54
    dw 11, 20, 24, 33, 40, 46, 53, 55, 21, 23, 34, 39, 47, 52, 56, 61
    dw 22, 35, 38, 48, 51, 57, 60, 62, 36, 37, 49, 50, 58, 59, 63, 64

; 19 verified AVX2 vpshufb masks for 8x8 raster -> zigzag permute
ALIGN 32
shuf_A_0: db   0,  1,  2,  3, -1, -1, -1, -1, -1, -1,  4,  5,  6,  7, -1, -1, -1, -1, -1, -1, 10, 11, -1, -1, -1, -1, 12, 13, -1, -1, -1, -1
shuf_A_1: db  -1, -1, -1, -1, -1, -1,  0,  1, -1, -1, -1, -1, -1, -1, -1, -1,  6,  7, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1,  8,  9
shuf_A_2: db  -1, -1, -1, -1,  0,  1, -1, -1,  2,  3, -1, -1, -1, -1,  4,  5, -1, -1, -1, -1, -1, -1, 12, 13, 14, 15, -1, -1, -1, -1, -1, -1
shuf_A_3: db  -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1,  8,  9, -1, -1, -1, -1, -1, -1, -1, -1, 10, 11, -1, -1

shuf_D_0: db   6,  7, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1,  8,  9, -1, -1, -1, -1, -1, -1, -1, -1, 14, 15, -1, -1, -1, -1, -1, -1
shuf_D_1: db  -1, -1, -1, -1,  2,  3, -1, -1, -1, -1,  4,  5, -1, -1, -1, -1, -1, -1,  8,  9, 10, 11, -1, -1, -1, -1, -1, -1, 12, 13, 14, 15
shuf_D_2: db  -1, -1,  4,  5, -1, -1, -1, -1, -1, -1, -1, -1,  6,  7, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1
shuf_D_3: db  -1, -1, -1, -1, -1, -1,  0,  1,  2,  3, -1, -1, -1, -1, -1, -1, 10, 11, -1, -1, -1, -1, 12, 13, -1, -1, 14, 15, -1, -1, -1, -1

shuf_M_0: db  -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1,  8,  9, 10, 11, -1, -1, -1, -1, -1, -1, -1, -1, 12, 13, -1, -1, 14, 15, -1, -1
shuf_M_1: db  -1, -1, -1, -1, -1, -1, -1, -1, -1, -1,  6,  7, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, 10, 11, -1, -1, -1, -1, -1, -1, 12, 13
shuf_M_2: db   2,  3, -1, -1, -1, -1, -1, -1,  4,  5, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1,  8,  9, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1
shuf_M_3: db  -1, -1,  0,  1, -1, -1,  2,  3, -1, -1, -1, -1, -1, -1, -1, -1,  4,  5,  6,  7, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1
shuf_M_4: db  -1, -1, -1, -1,  0,  1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, 14, 15, -1, -1, -1, -1

shuf_N_0: db   8,  9, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1,  8,  9, -1, -1
shuf_N_1: db  -1, -1,  6,  7, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1,  6,  7
shuf_N_2: db  -1, -1, -1, -1, -1, -1,  2,  3, -1, -1, -1, -1, -1, -1,  4,  5, 10, 11, -1, -1, -1, -1, -1, -1, 12, 13, -1, -1, -1, -1, -1, -1
shuf_N_3: db  -1, -1, -1, -1, -1, -1, -1, -1,  0,  1, -1, -1,  2,  3, -1, -1, -1, -1, -1, -1, 14, 15, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1
shuf_N_4: db  -1, -1, -1, -1, -1, -1, -1, -1, -1, -1,  0,  1, -1, -1, -1, -1, -1, -1, 12, 13, -1, -1, 14, 15, -1, -1, -1, -1, -1, -1, -1, -1
shuf_N_5: db  -1, -1, -1, -1,  4,  5, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, 10, 11, -1, -1, -1, -1

mask_zero_dc: dw 0, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1
cextern pw_1
%endif

SECTION .text

; void get_pixels_8x4_sym_sse2(int16_t *block, const uint8_t *pixels,
;                              ptrdiff_t line_size)
INIT_XMM sse2
cglobal get_pixels_8x4_sym, 3,3,5, block, pixels, linesize
    pxor      m4,       m4
    movq      m0,       [pixelsq]
    add       pixelsq,  linesizeq
    movq      m1,       [pixelsq]
    movq      m2,       [pixelsq+linesizeq]
    movq      m3,       [pixelsq+linesizeq*2]
    punpcklbw m0,       m4
    punpcklbw m1,       m4
    punpcklbw m2,       m4
    punpcklbw m3,       m4
    mova  [blockq    ], m0
    mova  [blockq+16 ], m1
    mova  [blockq+32 ], m2
    mova  [blockq+48 ], m3
    mova  [blockq+64 ], m3
    mova  [blockq+80 ], m2
    mova  [blockq+96 ], m1
    mova  [blockq+112], m0
    RET

%if ARCH_X86_64

; ============================================================================
; AVX2 Helper Macros (ABI-safe: never hardcode eax/edx while named regs live!)
; Note: in x86inc x86-64, r6 == rax on both Win64 and SysV.
; ============================================================================

; Zigzag permute m0..m3 (raster) -> store to [%1], write DC word (%2),
; return 64-bit nz_mask in %3q (use r6 = rax) using %4 as scratch GPR.
; Uses m0..m13.
%macro AVX2_ZIGZAG_STORE_NZMASK 4 ; %1=dstq, %2=dcw, %3=ret_base(r6), %4=tmp_base(r1)
    ; Group A: [zz[0..7] | zz[24..31]]
    vperm2i128  m4, m0, m0, 0x01      ; y0s = [r1|r0]
    vperm2i128  m5, m1, m1, 0x01      ; y1s = [r3|r2]
    vpshufb     m8, m0, [shuf_A_0]
    vpshufb     m6, m1, [shuf_A_1]
    vpshufb     m7, m4, [shuf_A_2]
    vpshufb     m4, m5, [shuf_A_3]
    vpor        m8, m8, m6
    vpor        m7, m7, m4
    vpor        m8, m8, m7            ; m8 = A

    ; Group D: [zz[32..39] | zz[56..63]]
    vperm2i128  m4, m2, m2, 0x01      ; y2s = [r5|r4]
    vperm2i128  m5, m3, m3, 0x01      ; y3s = [r7|r6]
    vpshufb     m9, m2, [shuf_D_0]
    vpshufb     m6, m3, [shuf_D_1]
    vpshufb     m7, m4, [shuf_D_2]
    vpshufb     m4, m5, [shuf_D_3]
    vpor        m9, m9, m6
    vpor        m7, m7, m4
    vpor        m9, m9, m7            ; m9 = D

    ; Build cross-half pairs for Groups M & N
    vperm2i128  m4, m0, m2, 0x20      ; P0 = [r0|r4]
    vperm2i128  m5, m0, m2, 0x31      ; P1 = [r1|r5]
    vperm2i128  m6, m1, m3, 0x20      ; P2 = [r2|r6]
    vperm2i128  m7, m1, m3, 0x31      ; P3 = [r3|r7]
    vperm2i128 m12, m2, m1, 0x30      ; P43 = [r4|r3]

    ; Group M: [zz[8..15] | zz[48..55]]
    vpshufb    m10, m4, [shuf_M_0]
    vpshufb    m13, m5, [shuf_M_1]
    vpor       m10, m10, m13
    vpshufb    m13, m6, [shuf_M_2]
    vpor       m10, m10, m13
    vpshufb    m13, m7, [shuf_M_3]
    vpor       m10, m10, m13
    vpshufb    m13, m12, [shuf_M_4]
    vpor       m10, m10, m13          ; m10 = M

    ; Group N: [zz[16..23] | zz[40..47]]
    vpshufb    m11, m5, [shuf_N_0]    ; P1
    vpshufb    m13, m6, [shuf_N_1]    ; P2
    vpor       m11, m11, m13
    vpshufb    m13, m12, [shuf_N_2]   ; P43
    vpor       m11, m11, m13
    vperm2i128  m5, m5, m5, 0x01      ; P51
    vperm2i128  m6, m6, m6, 0x01      ; P62
    vperm2i128 m12, m12, m12, 0x01    ; P34
    vpshufb    m13, m5, [shuf_N_3]
    vpor       m11, m11, m13
    vpshufb    m13, m6, [shuf_N_4]
    vpor       m11, m11, m13
    vpshufb    m13, m12, [shuf_N_5]
    vpor       m11, m11, m13          ; m11 = N

    ; Pack sequential zigzag Z0..Z3
    vperm2i128  m0, m8, m10, 0x20     ; Z0 = [zz[0..7]   | zz[8..15]]
    vperm2i128  m1, m11, m8, 0x30     ; Z1 = [zz[16..23] | zz[24..31]]
    vperm2i128  m2, m9, m11, 0x30     ; Z2 = [zz[32..39] | zz[40..47]]
    vperm2i128  m3, m10, m9, 0x31     ; Z3 = [zz[48..55] | zz[56..63]]

    vmovdqu [%1     ], m0
    vmovdqu [%1 + 32], m1
    vmovdqu [%1 + 64], m2
    vmovdqu [%1 + 96], m3
    mov     [%1], %2

    ; Build 64-bit nz_mask (bit 0 cleared)
    vpxor       m4, m4, m4
    vpcmpeqw    m0, m0, m4
    vpcmpeqw    m1, m1, m4
    vpcmpeqw    m2, m2, m4
    vpcmpeqw    m3, m3, m4
    vpacksswb   m0, m0, m1
    vpacksswb   m2, m2, m3
    vpermq      m0, m0, 0xD8
    vpermq      m2, m2, 0xD8
    vpmovmskb   %3d, m0
    vpmovmskb   %4d, m2
    shl         %4q, 32
    or          %3q, %4q
    not         %3q
    and         %3q, -2
%endmacro

; In-register AVX2 8x8 16-bit transpose of m0..m3 -> m0..m3 (clobbers m4..m7)
%macro AVX2_TRANSPOSE_8X8 0
    vperm2i128  m4, m0, m2, 0x20      ; [r0|r4]
    vperm2i128  m5, m0, m2, 0x31      ; [r1|r5]
    vperm2i128  m6, m1, m3, 0x20      ; [r2|r6]
    vperm2i128  m7, m1, m3, 0x31      ; [r3|r7]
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
%endmacro

; Horizontal 16-bit bitwise OR of YMM m%1 -> %3d (zero-extended 16-bit),
; clobbers m%2 and %4d.
%macro HORIZ_OR_W_YMM 4 ; %1=ymm_idx, %2=tmp_ymm_idx, %3=out_gpr_base, %4=tmp_gpr_base
    vextracti128 xm%2, m%1, 1
    vpor        xm%1, xm%1, xm%2
    vpshufd     xm%2, xm%1, 0x4E
    vpor        xm%1, xm%1, xm%2
    vpshufd     xm%2, xm%1, 0xB1
    vpor        xm%1, xm%1, xm%2
    vmovd       %3d, xm%1
    mov         %4d, %3d
    shr         %4d, 16
    or          %3d, %4d
    and         %3d, 0xFFFF
%endmacro

; Quantize 16 coeffs (YMM) for 10-bit 444 with non-zero bias in m9 (8x int32),
; zero in m10, accumulating abs OR into m8. Clobbers m4..m7.
%macro QUANT10_444_YMM_BIAS 2
    vpabsw      m4, %1
    vmovdqu     m5, %2
    vpmovzxwd   m6, xm4
    vpmovzxwd   m7, xm5
    vpmulld     m6, m6, m7
    vpaddd      m6, m6, m9
    vpmaxsd     m6, m6, m10
    vpsrad      m6, m6, 16

    vextracti128 xm4, m4, 1
    vextracti128 xm5, m5, 1
    vpmovzxwd   m4, xm4
    vpmovzxwd   m5, xm5
    vpmulld     m4, m4, m5
    vpaddd      m4, m4, m9
    vpmaxsd     m4, m4, m10
    vpsrad      m4, m4, 16

    vpackssdw   m4, m6, m4
    vpermq      m4, m4, 0xD8
    vpor        m8, m8, m4
    vpsignw     %1, m4, %1
%endmacro

; Quantize 8 coeffs (XMM %1) using 32-bit qmat at %2, bias == 0 fast path
; Output: 8x int32 abs magnitudes in %3 (YMM). Clobbers m4..m6.
%macro QUANT8_8COEFF_AVX2_NOBIAS 3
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
%endmacro

; Quantize 8 coeffs (XMM %1) using 32-bit qmat at %2, int64 bias in m9, zero in m10
; Output: 8x int32 abs magnitudes in %3 (YMM). Clobbers m4..m7.
%macro QUANT8_8COEFF_AVX2 3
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
%endmacro

; Compute last_non_zero (0..63) across raster m0..m3 -> %1d, clobbers m4..m7 and %2d.
%macro AVX2_FIND_LAST_NONZERO 2
    vpxor       m4, m4, m4
    vpcmpeqw    m5, m0, m4
    vpandn      m5, m5, [dnxhd_inv_zigzag16     ]
    vpcmpeqw    m6, m1, m4
    vpandn      m6, m6, [dnxhd_inv_zigzag16 + 32]
    vpmaxsw     m5, m5, m6
    vpcmpeqw    m6, m2, m4
    vpandn      m6, m6, [dnxhd_inv_zigzag16 + 64]
    vpcmpeqw    m7, m3, m4
    vpandn      m7, m7, [dnxhd_inv_zigzag16 + 96]
    vpmaxsw     m6, m6, m7
    vpmaxsw     m5, m5, m6
    vextracti128 xm6, m5, 1
    vpmaxsw     xm5, xm5, xm6
    vpsrldq     xm6, xm5, 8
    vpmaxsw     xm5, xm5, xm6
    vpsrldq     xm6, xm5, 4
    vpmaxsw     xm5, xm5, xm6
    vpsrldq     xm6, xm5, 2
    vpmaxsw     xm5, xm5, xm6
    vmovd       %1d, xm5
    and         %1d, 0xFFFF
    sub         %1d, 1
    xor         %2d, %2d
    test        %1d, %1d
    cmovs       %1d, %2d
%endmacro

; ============================================================================
; AVX2 DNxHD/DNxHR Functions
; ============================================================================

INIT_YMM avx2

; uint64_t ff_dnxhd_quantize_10bit_444_zz_avx2(int16_t *dst_zz, const int16_t *src_dct,
;                                              const uint16_t *qmat16, int bias,
;                                              int max_qcoeff, int *overflow)
; r6 == rax, r7 == dc (preserved across HORIZ_OR and ZIGZAG)
cglobal dnxhd_quantize_10bit_444_zz, 6, 8, 14, dst, src, qmat, bias, maxq, ovf, tmp, dc
    movsx       dcd, word [srcq]
    add         dcd, 2
    sar         dcd, 2

    vmovdqu     m0, [srcq     ]
    vmovdqu     m1, [srcq + 32]
    vmovdqu     m2, [srcq + 64]
    vmovdqu     m3, [srcq + 96]
    vpand       m0, m0, [mask_zero_dc]

    test        biasd, biasd
    jnz         .general_bias

    vpabsw      m4, m0
    vpabsw      m5, m1
    vpabsw      m6, m2
    vpabsw      m7, m3
    vpmulhuw    m4, m4, [qmatq     ]
    vpmulhuw    m5, m5, [qmatq + 32]
    vpmulhuw    m6, m6, [qmatq + 64]
    vpmulhuw    m7, m7, [qmatq + 96]
    vpor        m8, m4, m5
    vpor        m9, m6, m7
    vpor        m8, m8, m9
    vpsignw     m0, m4, m0
    vpsignw     m1, m5, m1
    vpsignw     m2, m6, m2
    vpsignw     m3, m7, m3
    jmp         .finish

.general_bias:
    vmovd       xm9, biasd
    vpbroadcastd m9, xm9
    vpxor       m10, m10, m10
    vpxor       m8, m8, m8
    QUANT10_444_YMM_BIAS m0, [qmatq     ]
    QUANT10_444_YMM_BIAS m1, [qmatq + 32]
    QUANT10_444_YMM_BIAS m2, [qmatq + 64]
    QUANT10_444_YMM_BIAS m3, [qmatq + 96]

.finish:
    ; srcq (r1) is now dead -> use tmp (r6) and src (r1) as scratch GPRs
    HORIZ_OR_W_YMM 8, 4, tmp, src
    xor         srcd, srcd
    cmp         maxqd, tmpd
    setl        srcb
    mov         [ovfq], srcd

    ; Returns 64-bit nz_mask in tmpq == r6q == rax!
    AVX2_ZIGZAG_STORE_NZMASK dstq, dcw, tmp, src
    RET

; uint64_t ff_dnxhd_quantize_10bit_zz_avx2(int16_t *dst_zz, const int16_t *src_dct,
;                                          const uint16_t *qmat16)
cglobal dnxhd_quantize_10bit_zz, 3, 8, 14, dst, src, qmat, u3, u4, u5, retv, dc
    movsx       dcd, word [srcq]
    add         dcd, 2
    sar         dcd, 2

    vmovdqu     m0, [srcq     ]
    vmovdqu     m1, [srcq + 32]
    vmovdqu     m2, [srcq + 64]
    vmovdqu     m3, [srcq + 96]
    vpand       m0, m0, [mask_zero_dc]

    vpabsw      m4, m0
    vpabsw      m5, m1
    vpabsw      m6, m2
    vpabsw      m7, m3
    vpmulhuw    m4, m4, [qmatq     ]
    vpmulhuw    m5, m5, [qmatq + 32]
    vpmulhuw    m6, m6, [qmatq + 64]
    vpmulhuw    m7, m7, [qmatq + 96]
    vpsrlw      m4, m4, 2
    vpsrlw      m5, m5, 2
    vpsrlw      m6, m6, 2
    vpsrlw      m7, m7, 2
    vpsignw     m0, m4, m0
    vpsignw     m1, m5, m1
    vpsignw     m2, m6, m2
    vpsignw     m3, m7, m3

    AVX2_ZIGZAG_STORE_NZMASK dstq, dcw, retv, src
    RET

; uint64_t ff_dnxhd_quantize_8bit_zz_avx2(int16_t *dst_zz, const int16_t *src_dct,
;                                         const int *qmat, int bias)
cglobal dnxhd_quantize_8bit_zz, 4, 8, 14, dst, src, qmat, bias, u4, u5, retv, dc
    movsx       dcd, word [srcq]
    add         dcd, 4
    lea         retvd, [dcd + 7]
    test        dcd, dcd
    cmovs       dcd, retvd
    sar         dcd, 3

    test        biasd, biasd
    jnz         .general_bias

    vmovdqu     m0, [srcq     ]
    vpand       m0, m0, [mask_zero_dc]
    vextracti128 xm8, m0, 1
    QUANT8_8COEFF_AVX2_NOBIAS xm0, [qmatq      ], m11
    QUANT8_8COEFF_AVX2_NOBIAS xm8, [qmatq +  32], m12
    vpackssdw   m11, m11, m12
    vpermq      m11, m11, 0xD8
    vpsignw     m0, m11, m0

    vmovdqu     m1, [srcq + 32]
    vextracti128 xm8, m1, 1
    QUANT8_8COEFF_AVX2_NOBIAS xm1, [qmatq +  64], m11
    QUANT8_8COEFF_AVX2_NOBIAS xm8, [qmatq +  96], m12
    vpackssdw   m11, m11, m12
    vpermq      m11, m11, 0xD8
    vpsignw     m1, m11, m1

    vmovdqu     m2, [srcq + 64]
    vextracti128 xm8, m2, 1
    QUANT8_8COEFF_AVX2_NOBIAS xm2, [qmatq + 128], m11
    QUANT8_8COEFF_AVX2_NOBIAS xm8, [qmatq + 160], m12
    vpackssdw   m11, m11, m12
    vpermq      m11, m11, 0xD8
    vpsignw     m2, m11, m2

    vmovdqu     m3, [srcq + 96]
    vextracti128 xm8, m3, 1
    QUANT8_8COEFF_AVX2_NOBIAS xm3, [qmatq + 192], m11
    QUANT8_8COEFF_AVX2_NOBIAS xm8, [qmatq + 224], m12
    vpackssdw   m11, m11, m12
    vpermq      m11, m11, 0xD8
    vpsignw     m3, m11, m3

    AVX2_ZIGZAG_STORE_NZMASK dstq, dcw, retv, src
    RET

.general_bias:
    movsxd      biasq, biasd
    vmovq       xm9, biasq
    vpbroadcastq m9, xm9
    vpxor       m10, m10, m10

    vmovdqu     m0, [srcq     ]
    vpand       m0, m0, [mask_zero_dc]
    vextracti128 xm8, m0, 1
    QUANT8_8COEFF_AVX2 xm0, [qmatq      ], m11
    QUANT8_8COEFF_AVX2 xm8, [qmatq +  32], m12
    vpackssdw   m11, m11, m12
    vpermq      m11, m11, 0xD8
    vpsignw     m0, m11, m0

    vmovdqu     m1, [srcq + 32]
    vextracti128 xm8, m1, 1
    QUANT8_8COEFF_AVX2 xm1, [qmatq +  64], m11
    QUANT8_8COEFF_AVX2 xm8, [qmatq +  96], m12
    vpackssdw   m11, m11, m12
    vpermq      m11, m11, 0xD8
    vpsignw     m1, m11, m1

    vmovdqu     m2, [srcq + 64]
    vextracti128 xm8, m2, 1
    QUANT8_8COEFF_AVX2 xm2, [qmatq + 128], m11
    QUANT8_8COEFF_AVX2 xm8, [qmatq + 160], m12
    vpackssdw   m11, m11, m12
    vpermq      m11, m11, 0xD8
    vpsignw     m2, m11, m2

    vmovdqu     m3, [srcq + 96]
    vextracti128 xm8, m3, 1
    QUANT8_8COEFF_AVX2 xm3, [qmatq + 192], m11
    QUANT8_8COEFF_AVX2 xm8, [qmatq + 224], m12
    vpackssdw   m11, m11, m12
    vpermq      m11, m11, 0xD8
    vpsignw     m3, m11, m3

    AVX2_ZIGZAG_STORE_NZMASK dstq, dcw, retv, src
    RET

; int ff_dnxhd_quantize_10bit_444_perm_avx2(int16_t *block, const uint16_t *qmat16,
;                                           int bias, int max_qcoeff,
;                                           int *overflow, int perm_type)
cglobal dnxhd_quantize_10bit_444_perm, 6, 8, 11, blk, qmat, bias, maxq, ovf, perm, retv, dc
    movsx       dcd, word [blkq]
    add         dcd, 2
    sar         dcd, 2

    vmovdqu     m0, [blkq     ]
    vmovdqu     m1, [blkq + 32]
    vmovdqu     m2, [blkq + 64]
    vmovdqu     m3, [blkq + 96]
    vpand       m0, m0, [mask_zero_dc]

    test        biasd, biasd
    jnz         .general_bias

    vpabsw      m4, m0
    vpabsw      m5, m1
    vpabsw      m6, m2
    vpabsw      m7, m3
    vpmulhuw    m4, m4, [qmatq     ]
    vpmulhuw    m5, m5, [qmatq + 32]
    vpmulhuw    m6, m6, [qmatq + 64]
    vpmulhuw    m7, m7, [qmatq + 96]
    vpor        m8, m4, m5
    vpor        m9, m6, m7
    vpor        m8, m8, m9
    vpsignw     m0, m4, m0
    vpsignw     m1, m5, m1
    vpsignw     m2, m6, m2
    vpsignw     m3, m7, m3
    jmp         .done_quant

.general_bias:
    vmovd       xm9, biasd
    vpbroadcastd m9, xm9
    vpxor       m10, m10, m10
    vpxor       m8, m8, m8
    QUANT10_444_YMM_BIAS m0, [qmatq     ]
    QUANT10_444_YMM_BIAS m1, [qmatq + 32]
    QUANT10_444_YMM_BIAS m2, [qmatq + 64]
    QUANT10_444_YMM_BIAS m3, [qmatq + 96]

.done_quant:
    ; qmatq (r1) is dead -> use retv (r6) and qmat (r1) as scratch
    HORIZ_OR_W_YMM 8, 4, retv, qmat
    xor         qmatd, qmatd
    cmp         maxqd, retvd
    setl        qmatb
    mov         [ovfq], qmatd

    AVX2_FIND_LAST_NONZERO retv, qmat

    ; FF_IDCT_PERM_TRANSPOSE == 3
    cmp         permd, 3
    jne         .store_no_perm
    AVX2_TRANSPOSE_8X8
.store_no_perm:
    vmovdqu     [blkq     ], m0
    vmovdqu     [blkq + 32], m1
    vmovdqu     [blkq + 64], m2
    vmovdqu     [blkq + 96], m3
    mov         [blkq], dcw
    ; retv == r6 == eax already holds last_non_zero!
    RET

; int ff_dnxhd_quantize_10bit_perm_avx2(int16_t *block, const uint16_t *qmat16,
;                                       int perm_type)
cglobal dnxhd_quantize_10bit_perm, 3, 8, 8, blk, qmat, perm, u3, u4, u5, retv, dc
    movsx       dcd, word [blkq]
    add         dcd, 2
    sar         dcd, 2

    vmovdqu     m0, [blkq     ]
    vmovdqu     m1, [blkq + 32]
    vmovdqu     m2, [blkq + 64]
    vmovdqu     m3, [blkq + 96]
    vpand       m0, m0, [mask_zero_dc]

    vpabsw      m4, m0
    vpabsw      m5, m1
    vpabsw      m6, m2
    vpabsw      m7, m3
    vpmulhuw    m4, m4, [qmatq     ]
    vpmulhuw    m5, m5, [qmatq + 32]
    vpmulhuw    m6, m6, [qmatq + 64]
    vpmulhuw    m7, m7, [qmatq + 96]
    vpsrlw      m4, m4, 2
    vpsrlw      m5, m5, 2
    vpsrlw      m6, m6, 2
    vpsrlw      m7, m7, 2
    vpsignw     m0, m4, m0
    vpsignw     m1, m5, m1
    vpsignw     m2, m6, m2
    vpsignw     m3, m7, m3

    AVX2_FIND_LAST_NONZERO retv, qmat

    cmp         permd, 3
    jne         .store_no_perm
    AVX2_TRANSPOSE_8X8
.store_no_perm:
    vmovdqu     [blkq     ], m0
    vmovdqu     [blkq + 32], m1
    vmovdqu     [blkq + 64], m2
    vmovdqu     [blkq + 96], m3
    mov         [blkq], dcw
    RET

; int ff_dnxhd_mb_var_10_avx2(const uint16_t *pix, ptrdiff_t linesize)
cglobal dnxhd_mb_var_10, 2, 4, 11, pix, stride, cnt, stride3
    mov         cntd, 4
    lea         stride3q, [strideq * 3]
    vmovdqa     m10, [pw_1]
    vpxor       m6, m6, m6
    vpxor       m7, m7, m7
    vpxor       m8, m8, m8
    vpxor       m9, m9, m9
.loop:
    vmovdqu     m0, [pixq]
    vmovdqu     m1, [pixq + strideq]
    vmovdqu     m2, [pixq + strideq * 2]
    vmovdqu     m3, [pixq + stride3q]
    vpsrlw      m0, m0, 6
    vpsrlw      m1, m1, 6
    vpsrlw      m2, m2, 6
    vpsrlw      m3, m3, 6
    vpmaddwd    m4, m0, m10
    vpmaddwd    m5, m1, m10
    vpmaddwd    m0, m0, m0
    vpmaddwd    m1, m1, m1
    vpaddd      m4, m4, m5
    vpaddd      m0, m0, m1
    vpaddd      m6, m6, m4
    vpaddd      m8, m8, m0

    vpmaddwd    m4, m2, m10
    vpmaddwd    m5, m3, m10
    vpmaddwd    m2, m2, m2
    vpmaddwd    m3, m3, m3
    vpaddd      m4, m4, m5
    vpaddd      m2, m2, m3
    vpaddd      m7, m7, m4
    vpaddd      m9, m9, m2

    lea         pixq, [pixq + strideq * 4]
    dec         cntd
    jnz         .loop

    vpaddd      m6, m6, m7
    vpaddd      m8, m8, m9
    vextracti128 xm0, m6, 1
    vpaddd      xm6, xm6, xm0
    HADDD       xm6, xm0
    vmovd       eax, xm6

    vextracti128 xm1, m8, 1
    vpaddd      xm8, xm8, xm1
    HADDD       xm8, xm1
    vmovd       edx, xm8

    shr         eax, 8
    shr         edx, 8
    imul        eax, eax
    sub         edx, eax
    mov         eax, edx
    RET

; int ff_dnxhd_ssd_block_avx2(const int16_t *qblock, const int16_t *block)
cglobal dnxhd_ssd_block, 2, 2, 5, qblk, blk
    vmovdqu     m0, [blkq     ]
    vmovdqu     m1, [blkq + 32]
    vmovdqu     m2, [blkq + 64]
    vmovdqu     m3, [blkq + 96]
    vpsubw      m0, m0, [qblkq     ]
    vpsubw      m1, m1, [qblkq + 32]
    vpsubw      m2, m2, [qblkq + 64]
    vpsubw      m3, m3, [qblkq + 96]
    vpmaddwd    m0, m0, m0
    vpmaddwd    m1, m1, m1
    vpmaddwd    m2, m2, m2
    vpmaddwd    m3, m3, m3
    vpaddd      m0, m0, m1
    vpaddd      m2, m2, m3
    vpaddd      m0, m0, m2
    vextracti128 xm1, m0, 1
    vpaddd      xm0, xm0, xm1
    HADDD       xm0, xm1
    vmovd       eax, xm0
    RET

; ============================================================================
; AVX-512BW DNxHD/DNxHR Zigzag Quantization (2-ZMM vpermi2w + vptestmw!)
; ============================================================================

%if HAVE_AVX512_EXTERNAL
INIT_ZMM avx512

; uint64_t ff_dnxhd_quantize_10bit_444_zz_avx512(int16_t *dst_zz, const int16_t *src_dct,
;                                                const uint16_t *qmat16, int bias,
;                                                int max_qcoeff, int *overflow)
cglobal dnxhd_quantize_10bit_444_zz, 6, 8, 8, dst, src, qmat, bias, maxq, ovf, retv, dc
    movsx       dcd, word [srcq]
    add         dcd, 2
    sar         dcd, 2

    mov         retvd, -2
    kmovd       k1, retvd
    vmovdqu16   m0{k1}{z}, [srcq     ]
    vmovdqu16   m1,        [srcq + 64]
    vpxord      m6, m6, m6

    test        biasd, biasd
    jnz         .general_bias

    vpabsw      m2, m0
    vpabsw      m3, m1
    vpmulhuw    m2, m2, [qmatq     ]
    vpmulhuw    m3, m3, [qmatq + 64]
    vpord       m7, m2, m3
    vpcmpw      k2, m0, m6, 1         ; lt 0
    vpcmpw      k3, m1, m6, 1
    vpsubw      m2{k2}, m6, m2
    vpsubw      m3{k3}, m6, m3
    jmp         .finish

.general_bias:
    vpbroadcastd m5, biasd
    vpabsw      m2, m0
    vpabsw      m3, m1

    vpmovzxwd   m4, ym2
    vpmovzxwd   m7, [qmatq     ]
    vpmulld     m4, m4, m7
    vpaddd      m4, m4, m5
    vpmaxsd     m4, m4, m6
    vpsrad      m4, m4, 16
    vpmovdw     ym4, m4

    vextracti64x4 ym2, m2, 1
    vpmovzxwd   m2, ym2
    vpmovzxwd   m7, [qmatq + 32]
    vpmulld     m2, m2, m7
    vpaddd      m2, m2, m5
    vpmaxsd     m2, m2, m6
    vpsrad      m2, m2, 16
    vpmovdw     ym2, m2
    vinserti64x4 m2, m4, ym2, 1

    vpmovzxwd   m4, ym3
    vpmovzxwd   m7, [qmatq + 64]
    vpmulld     m4, m4, m7
    vpaddd      m4, m4, m5
    vpmaxsd     m4, m4, m6
    vpsrad      m4, m4, 16
    vpmovdw     ym4, m4

    vextracti64x4 ym3, m3, 1
    vpmovzxwd   m3, ym3
    vpmovzxwd   m7, [qmatq + 96]
    vpmulld     m3, m3, m7
    vpaddd      m3, m3, m5
    vpmaxsd     m3, m3, m6
    vpsrad      m3, m3, 16
    vpmovdw     ym3, m3
    vinserti64x4 m3, m4, ym3, 1

    vpord       m7, m2, m3
    vpcmpw      k2, m0, m6, 1
    vpcmpw      k3, m1, m6, 1
    vpsubw      m2{k2}, m6, m2
    vpsubw      m3{k3}, m6, m3

.finish:
    ; Horizontal 16-bit bitwise-OR of m7 -> *ovf (srcq dead -> scratch)
    vextracti64x4 ym4, m7, 1
    vpord       ym7, ym7, ym4
    vextracti128 xm4, ym7, 1
    vpord       xm7, xm7, xm4
    vpshufd     xm4, xm7, 0x4E
    vpord       xm7, xm7, xm4
    vpshufd     xm4, xm7, 0xB1
    vpord       xm7, xm7, xm4
    vmovd       retvd, xm7
    mov         srcd, retvd
    shr         srcd, 16
    or          retvd, srcd
    and         retvd, 0xFFFF
    xor         srcd, srcd
    cmp         maxqd, retvd
    setl        srcb
    mov         [ovfq], srcd

    ; 2-instruction full 64-element zigzag permute + 2-instruction nz_mask
    vmovdqu16   m4, [dnxhd_zz_idx_lo]
    vmovdqu16   m5, [dnxhd_zz_idx_hi]
    vpermi2w    m4, m2, m3
    vpermi2w    m5, m2, m3
    vptestmw    k2, m4, m4
    vptestmw    k3, m5, m5

    vmovdqu16   [dstq     ], m4
    vmovdqu16   [dstq + 64], m5
    mov         [dstq], dcw

    kmovd       retvd, k2
    kmovd       srcd, k3
    shl         srcq, 32
    or          retvq, srcq
    and         retvq, -2
    RET

; uint64_t ff_dnxhd_quantize_10bit_zz_avx512(int16_t *dst_zz, const int16_t *src_dct,
;                                            const uint16_t *qmat16)
cglobal dnxhd_quantize_10bit_zz, 3, 8, 7, dst, src, qmat, u3, u4, u5, retv, dc
    movsx       dcd, word [srcq]
    add         dcd, 2
    sar         dcd, 2

    mov         retvd, -2
    kmovd       k1, retvd
    vmovdqu16   m0{k1}{z}, [srcq     ]
    vmovdqu16   m1,        [srcq + 64]
    vpxord      m6, m6, m6

    vpabsw      m2, m0
    vpabsw      m3, m1
    vpmulhuw    m2, m2, [qmatq     ]
    vpmulhuw    m3, m3, [qmatq + 64]
    vpsrlw      m2, m2, 2
    vpsrlw      m3, m3, 2
    vpcmpw      k2, m0, m6, 1
    vpcmpw      k3, m1, m6, 1
    vpsubw      m2{k2}, m6, m2
    vpsubw      m3{k3}, m6, m3

    vmovdqu16   m4, [dnxhd_zz_idx_lo]
    vmovdqu16   m5, [dnxhd_zz_idx_hi]
    vpermi2w    m4, m2, m3
    vpermi2w    m5, m2, m3
    vptestmw    k2, m4, m4
    vptestmw    k3, m5, m5

    vmovdqu16   [dstq     ], m4
    vmovdqu16   [dstq + 64], m5
    mov         [dstq], dcw

    kmovd       retvd, k2
    kmovd       srcd, k3
    shl         srcq, 32
    or          retvq, srcq
    and         retvq, -2
    RET

; Quantize 16 coeffs (ym%1) using 32-bit qmat at %2, bias == 0 fast path
; Output: 16x uint16 abs magnitudes in ym%3. Clobbers m4, m5, m8, m9.
%macro QUANT8_16COEFF_AVX512_NOBIAS 3
    vpabsw      ym%3, ym%1
    vpmovzxwd   m4, ym%3
    vmovdqu32   m5, %2

    vpmuludq    m8, m4, m5
    vpsrlq      m4, m4, 32
    vpsrlq      m5, m5, 32
    vpmuludq    m9, m4, m5
    vpsrlq      m8, m8, 21
    vpsrlq      m9, m9, 21
    vpsllq      m9, m9, 32

    vpord       m8, m8, m9
    vpmovdw     ym%3, m8
%endmacro

; Quantize 16 coeffs (ym%1) using 32-bit qmat at %2, int64 bias in m6, zero in m7
; Output: 16x uint16 abs magnitudes in ym%3. Clobbers m4, m5, m8, m9.
%macro QUANT8_16COEFF_AVX512 3
    vpabsw      ym%3, ym%1
    vpmovzxwd   m4, ym%3
    vmovdqu32   m5, %2

    vpmuludq    m8, m4, m5
    vpaddq      m8, m8, m6
    vpmaxsq     m8, m8, m7
    vpsrlq      m8, m8, 21

    vpsrlq      m4, m4, 32
    vpsrlq      m5, m5, 32
    vpmuludq    m9, m4, m5
    vpaddq      m9, m9, m6
    vpmaxsq     m9, m9, m7
    vpsrlq      m9, m9, 21
    vpsllq      m9, m9, 32

    vpord       m8, m8, m9
    vpmovdw     ym%3, m8
%endmacro

; uint64_t ff_dnxhd_quantize_8bit_zz_avx512(int16_t *dst_zz, const int16_t *src_dct,
;                                           const int *qmat, int bias)
cglobal dnxhd_quantize_8bit_zz, 4, 8, 10, dst, src, qmat, bias, u4, u5, retv, dc
    movsx       dcd, word [srcq]
    add         dcd, 4
    lea         retvd, [dcd + 7]
    test        dcd, dcd
    cmovs       dcd, retvd
    sar         dcd, 3

    mov         retvd, -2
    kmovd       k1, retvd
    vmovdqu16   m0{k1}{z}, [srcq     ]
    vmovdqu16   m1,        [srcq + 64]
    vpxord      m7, m7, m7

    test        biasd, biasd
    jnz         .general_bias

    QUANT8_16COEFF_AVX512_NOBIAS 0, [qmatq      ], 2
    vextracti64x4 ym3, m0, 1
    QUANT8_16COEFF_AVX512_NOBIAS 3, [qmatq +  64], 3
    vinserti64x4 m2, m2, ym3, 1

    QUANT8_16COEFF_AVX512_NOBIAS 1, [qmatq + 128], 3
    vextracti64x4 ym4, m1, 1
    QUANT8_16COEFF_AVX512_NOBIAS 4, [qmatq + 192], 4
    vinserti64x4 m3, m3, ym4, 1
    jmp         .finish

.general_bias:
    movsxd      biasq, biasd
    vpbroadcastq m6, biasq

    ; First 32 coeffs -> m2
    QUANT8_16COEFF_AVX512 0, [qmatq      ], 2
    vextracti64x4 ym3, m0, 1
    QUANT8_16COEFF_AVX512 3, [qmatq +  64], 3
    vinserti64x4 m2, m2, ym3, 1

    ; Next 32 coeffs -> m3
    QUANT8_16COEFF_AVX512 1, [qmatq + 128], 3
    vextracti64x4 ym4, m1, 1
    QUANT8_16COEFF_AVX512 4, [qmatq + 192], 4
    vinserti64x4 m3, m3, ym4, 1

.finish:
    vpcmpw      k2, m0, m7, 1
    vpcmpw      k3, m1, m7, 1
    vpsubw      m2{k2}, m7, m2
    vpsubw      m3{k3}, m7, m3

    vmovdqu16   m4, [dnxhd_zz_idx_lo]
    vmovdqu16   m5, [dnxhd_zz_idx_hi]
    vpermi2w    m4, m2, m3
    vpermi2w    m5, m2, m3
    vptestmw    k2, m4, m4
    vptestmw    k3, m5, m5

    vmovdqu16   [dstq     ], m4
    vmovdqu16   [dstq + 64], m5
    mov         [dstq], dcw

    kmovd       retvd, k2
    kmovd       srcd, k3
    shl         srcq, 32
    or          retvq, srcq
    and         retvq, -2
    RET

%endif ; HAVE_AVX512_EXTERNAL
%endif ; ARCH_X86_64
