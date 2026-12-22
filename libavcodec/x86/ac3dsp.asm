;*****************************************************************************
;* x86-optimized AC-3 DSP functions
;* Copyright (c) 2011 Justin Ruggles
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

; 32-byte aligned constants first!
pd_151:    times 8 dd 151
pd_0x1fe0: times 8 dd 0x1FE0
pd_63:     times 8 dd 63

; 16777216.0f - used in ff_float_to_fixed24()
pf_1_24: times 4 dd 0x4B800000

; used in ff_ac3_compute_mantissa_size()
cextern ac3_bap_bits
cextern ac3_band_start_tab
cextern ac3_bin_to_band_tab
pw_bap_mul1: dw 21846, 21846, 0, 32768, 21846, 21846, 0, 32768
pw_bap_mul2: dw 5, 7, 0, 7, 5, 7, 0, 7

; used in ff_ac3_extract_exponents()
cextern pd_1

SECTION .text

;-----------------------------------------------------------------------------
; void ff_ac3_exponent_min(uint8_t *exp, int num_reuse_blocks, int nb_coefs)
;-----------------------------------------------------------------------------

%macro AC3_EXPONENT_MIN 0
cglobal ac3_exponent_min, 3, 4, 1, exp, reuse_blks, expn, offset
    shl  reuse_blksd, 8
    jz .end
    LOOP_ALIGN
.nextexp:
    mov      offsetq, reuse_blksq
    mova          m0, [expq+offsetq]
    sub      offsetq, 256
    LOOP_ALIGN
.nextblk:
    pminub        m0, [expq+offsetq]
    sub      offsetq, 256
    jae .nextblk
    mova      [expq], m0
    add         expq, mmsize
    sub        expnd, mmsize
    jg .nextexp
.end:
    RET
%endmacro

%define LOOP_ALIGN ALIGN 16
%if HAVE_SSE2_EXTERNAL
INIT_XMM sse2
AC3_EXPONENT_MIN
%endif
%if ARCH_X86_64 && HAVE_AVX2_EXTERNAL
INIT_YMM avx2
cglobal ac3_exponent_min, 3, 4, 1, exp, reuse_blks, expn, offset
    shl  reuse_blksd, 8
    jz .end
    test       expnd, expnd
    jle .end
    cmp        expnd, 32
    jl .tail16
    LOOP_ALIGN
.nextexp32:
    mov      offsetq, reuse_blksq
    vmovdqu       m0, [expq+offsetq]
    sub      offsetq, 256
    LOOP_ALIGN
.nextblk32:
    vpminub       m0, m0, [expq+offsetq]
    sub      offsetq, 256
    jae .nextblk32
    vmovdqu   [expq], m0
    add         expq, 32
    sub        expnd, 32
    cmp        expnd, 32
    jge .nextexp32
    test       expnd, expnd
    jle .end
.tail16:
    mov      offsetq, reuse_blksq
    vmovdqu      xm0, [expq+offsetq]
    sub      offsetq, 256
.nextblk16:
    vpminub      xm0, xm0, [expq+offsetq]
    sub      offsetq, 256
    jae .nextblk16
    vmovdqu   [expq], xm0
    add         expq, 16
    sub        expnd, 16
    jg .tail16
.end:
    RET
%endif
%undef LOOP_ALIGN

;-----------------------------------------------------------------------------
; void ff_float_to_fixed24(int32_t *dst, const float *src, size_t len)
;-----------------------------------------------------------------------------

INIT_XMM sse2
cglobal float_to_fixed24, 3, 3, 9, dst, src, len
    movaps     m0, [pf_1_24]
    shl      lenq, 2
    add      srcq, lenq
    add      dstq, lenq
    neg      lenq
.loop:
    movaps     m1, [srcq+lenq    ]
    movaps     m2, [srcq+lenq+16 ]
    movaps     m3, [srcq+lenq+32 ]
    movaps     m4, [srcq+lenq+48 ]
%ifdef m8
    movaps     m5, [srcq+lenq+64 ]
    movaps     m6, [srcq+lenq+80 ]
    movaps     m7, [srcq+lenq+96 ]
    movaps     m8, [srcq+lenq+112]
%endif
    mulps      m1, m0
    mulps      m2, m0
    mulps      m3, m0
    mulps      m4, m0
%ifdef m8
    mulps      m5, m0
    mulps      m6, m0
    mulps      m7, m0
    mulps      m8, m0
%endif
    cvtps2dq   m1, m1
    cvtps2dq   m2, m2
    cvtps2dq   m3, m3
    cvtps2dq   m4, m4
%ifdef m8
    cvtps2dq   m5, m5
    cvtps2dq   m6, m6
    cvtps2dq   m7, m7
    cvtps2dq   m8, m8
%endif
    movdqa  [dstq+lenq    ], m1
    movdqa  [dstq+lenq+16 ], m2
    movdqa  [dstq+lenq+32 ], m3
    movdqa  [dstq+lenq+48 ], m4
%ifdef m8
    movdqa  [dstq+lenq+64 ], m5
    movdqa  [dstq+lenq+80 ], m6
    movdqa  [dstq+lenq+96 ], m7
    movdqa  [dstq+lenq+112], m8
    add      lenq, 128
%else
    add      lenq, 64
%endif
    jl .loop
    RET

INIT_YMM avx
cglobal float_to_fixed24, 3, 3, 5, dst, src, len
    vbroadcastf128 m0, [pf_1_24]
    shl      lenq, 2
    add      srcq, lenq
    add      dstq, lenq
    neg      lenq
.loop:
    mulps      m1, m0, [srcq+lenq+mmsize*0]
    mulps      m2, m0, [srcq+lenq+mmsize*1]
    mulps      m3, m0, [srcq+lenq+mmsize*2]
    mulps      m4, m0, [srcq+lenq+mmsize*3]
    cvtps2dq   m1, m1
    cvtps2dq   m2, m2
    cvtps2dq   m3, m3
    cvtps2dq   m4, m4
    mova  [dstq+lenq+mmsize*0], m1
    mova  [dstq+lenq+mmsize*1], m2
    mova  [dstq+lenq+mmsize*2], m3
    mova  [dstq+lenq+mmsize*3], m4
    add      lenq, mmsize*4
    jl .loop
    RET

;------------------------------------------------------------------------------
; int ff_ac3_compute_mantissa_size(const uint16_t mant_cnt[6][16])
;------------------------------------------------------------------------------

INIT_XMM sse2
cglobal ac3_compute_mantissa_size, 1, 1, 5, mant_cnt
    movdqa      m0, [mant_cntq      ]
    movdqa      m1, [mant_cntq+ 1*16]
    movdqa      m4, [pw_bap_mul1]
    paddw       m0, [mant_cntq+ 2*16]
    paddw       m1, [mant_cntq+ 3*16]
    movq        m2, [mant_cntq     +2]
    paddw       m0, [mant_cntq+ 4*16]
    paddw       m1, [mant_cntq+ 5*16]
    movhps      m2, [mant_cntq+1*32+2]
    paddw       m0, [mant_cntq+ 6*16]
    paddw       m1, [mant_cntq+ 7*16]
    paddw       m0, [mant_cntq+ 8*16]
    pmulhuw     m2, m4
    paddw       m1, [mant_cntq+ 9*16]
    paddw       m0, [mant_cntq+10*16]
    paddw       m1, [mant_cntq+11*16]
    pmaddwd     m0, [ac3_bap_bits   ]
    pmaddwd     m1, [ac3_bap_bits+16]
    paddd       m0, m1
    movq        m1, [mant_cntq+2*32+2]
    movhps      m1, [mant_cntq+3*32+2]
    movq        m3, [mant_cntq+4*32+2]
    movhps      m3, [mant_cntq+5*32+2]
    pmulhuw     m1, m4
    pmulhuw     m3, m4
    paddw       m1, m2
    paddw       m1, m3
    pmaddwd     m1, [pw_bap_mul2]
    paddd       m0, m1
    HADDD       m0, m1
    movd       eax, m0
    RET

;------------------------------------------------------------------------------
; void ff_ac3_extract_exponents(uint8_t *exp, const int32_t *coef, int nb_coefs)
;------------------------------------------------------------------------------

%macro PABSD 1-2 ; src/dst, unused
%if cpuflag(ssse3)
    pabsd    %1, %1
%else ; src/dst, tmp
    pxor     %2, %2
    pcmpgtd  %2, %1
    pxor     %1, %2
    psubd    %1, %2
%endif
%endmacro

%macro AC3_EXTRACT_EXPONENTS 0
cglobal ac3_extract_exponents, 3, 3, 4, exp, coef, len
    movsxdifnidn lenq, lend
    add     expq, lenq
    lea    coefq, [coefq+4*lenq]
    neg     lenq
    mova      m2, [pd_1]
    mova      m3, [pd_151]
.loop:
%if cpuflag(ssse3)
    pabsd     m0, [coefq+4*lenq]
%else
    ; move 4 32-bit coefs to xmm0
    mova      m0, [coefq+4*lenq]
    ; absolute value
    PABSD     m0, m1
%endif
    ; convert to float and extract exponents
    pslld     m0, 1
    por       m0, m2
    cvtdq2ps  m1, m0
    psrld     m1, 23
    psubd     m0, m3, m1
    ; move the lowest byte in each of 4 dwords to the low dword
    ; NOTE: We cannot just extract the low bytes with pshufb because the dword
    ;       result for 16777215 is -1 due to float inaccuracy. Using packuswb
    ;       clips this to 0, which is the correct exponent.
    packssdw  m0, m0
    packuswb  m0, m0
    movd  [expq+lenq], m0

    add     lenq, 4
    jl .loop
    RET
%endmacro

%if HAVE_SSE2_EXTERNAL
INIT_XMM sse2
AC3_EXTRACT_EXPONENTS
%endif
%if HAVE_SSSE3_EXTERNAL
INIT_XMM ssse3
AC3_EXTRACT_EXPONENTS
%endif

%if ARCH_X86_64 && HAVE_AVX2_EXTERNAL
INIT_YMM avx2
cglobal ac3_extract_exponents, 3, 4, 6, exp, coef, len, rem
    movsxdifnidn lenq, lend
    test         lenq, lenq
    jle .done
    vpbroadcastd   m4, [pd_1]
    vmovdqa        m5, [pd_151]
    mov          remq, lenq
    and          lenq, ~15
    jz .tail_init
    add          expq, lenq
    lea         coefq, [coefq + 4*lenq]
    neg          lenq
align 16
.loop16:
    vmovdqu        m0, [coefq + 4*lenq]
    vmovdqu        m1, [coefq + 4*lenq + 32]
    vpabsd         m0, m0
    vpabsd         m1, m1
    vpslld         m0, m0, 1
    vpslld         m1, m1, 1
    vpor           m0, m0, m4
    vpor           m1, m1, m4
    vcvtdq2ps      m2, m0
    vcvtdq2ps      m3, m1
    vpsrld         m2, m2, 23
    vpsrld         m3, m3, 23
    vpsubd         m0, m5, m2
    vpsubd         m1, m5, m3
    vpackssdw      m0, m0, m1
    vpermq         m0, m0, q3120
    vextracti128  xm1, m0, 1
    vpackuswb     xm0, xm0, xm1
    vmovdqu [expq + lenq], xm0
    add          lenq, 16
    jl .loop16
.tail_init:
    and          remq, 15
    jz .done
    add          expq, remq
    lea         coefq, [coefq + 4*remq]
    neg          remq
.loop4:
    vmovdqu       xm0, [coefq + 4*remq]
    vpabsd        xm0, xm0
    vpslld        xm0, xm0, 1
    vpor          xm0, xm0, xm4
    vcvtdq2ps     xm1, xm0
    vpsrld        xm1, xm1, 23
    vpsubd        xm0, xm5, xm1
    vpackssdw     xm0, xm0, xm0
    vpackuswb     xm0, xm0, xm0
    vmovd [expq + remq], xm0
    add          remq, 4
    jl .loop4
.done:
    RET

;------------------------------------------------------------------------------
; void ff_ac3_bit_alloc_calc_bap_avx2(int16_t *mask, int16_t *psd,
;                                     int start, int end,
;                                     int snr_offset, int floor,
;                                     const uint8_t *bap_tab, uint8_t *bap)
;------------------------------------------------------------------------------
%macro BAP_LUT16 0
    ; Input: xm2 = 16 bytes of address (0..63); xm8..xm11 = bap_tab[0..63]
    ; Output: xm0 = 16 bytes of bap_tab[address]
    vpshufb      xm0, xm8,  xm2
    vpshufb      xm1, xm9,  xm2
    vpshufb      xm3, xm10, xm2
    vpshufb      xm4, xm11, xm2
    vpsllw       xm5, xm2,  3
    vpblendvb    xm0, xm0,  xm1, xm5
    vpblendvb    xm3, xm3,  xm4, xm5
    vpsllw       xm5, xm2,  2
    vpblendvb    xm0, xm0,  xm3, xm5
%endmacro

INIT_YMM avx2
cglobal ac3_bit_alloc_calc_bap, 8, 13, 16, mask, psd, bin, end, snr, floor, bap_tab, \
                                           bap, band, bend, tmp, cnt, tab
    cmp         snrd, -960
    je .zero_bap
    cmp         bind, endd
    jge .done

    movsxd      binq, bind
    movsxd      endq, endd
    vmovdqu      xm8, [bap_tabq +  0]
    vmovdqu      xm9, [bap_tabq + 16]
    vmovdqu     xm10, [bap_tabq + 32]
    vmovdqu     xm11, [bap_tabq + 48]

    lea         tmpd, [snrd + floord]
    vmovd       xm12, tmpd
    vpbroadcastd m12, xm12              ; snr_offset + floor
    vmovd       xm13, floord
    vpbroadcastd m13, xm13              ; floor
    vmovdqa      m14, [pd_0x1fe0]
    vmovdqa      m15, [pd_63]
    vpxor         m7, m7, m7            ; zero

    ; Stage 1: bins [start .. min(end, 28))
    mov        bendq, 28
    cmp        bendq, endq
    cmovg      bendq, endq
    cmp         binq, bendq
    jge .stage2

    mov         cntq, bendq
    sub         cntq, binq
    cmp         cntq, 16
    jl .s1_check8

    ; Process 16 bins (e.g. bins 0..15)
    vpmovsxwd     m0, [maskq + binq*2]
    vpmovsxwd     m1, [maskq + binq*2 + 16]
    vpsubd        m0, m0, m12
    vpsubd        m1, m1, m12
    vpmaxsd       m0, m0, m7
    vpmaxsd       m1, m1, m7
    vpand         m0, m0, m14
    vpand         m1, m1, m14
    vpaddd        m0, m0, m13
    vpaddd        m1, m1, m13

    vpmovsxwd     m2, [psdq + binq*2]
    vpmovsxwd     m3, [psdq + binq*2 + 16]
    vpsubd        m2, m2, m0
    vpsubd        m3, m3, m1
    vpsrad        m2, m2, 5
    vpsrad        m3, m3, 5
    vpmaxsd       m2, m2, m7
    vpmaxsd       m3, m3, m7
    vpminsd       m2, m2, m15
    vpminsd       m3, m3, m15
    vpackusdw     m2, m2, m3
    vpermq        m2, m2, q3120
    vextracti128 xm3, m2, 1
    vpackuswb    xm2, xm2, xm3
    BAP_LUT16
    vmovdqu [bapq + binq], xm0
    add         binq, 16
    sub         cntq, 16

.s1_check8:
    cmp         cntq, 8
    jl .s1_scalar_check
    vpmovsxwd     m0, [maskq + binq*2]
    vpsubd        m0, m0, m12
    vpmaxsd       m0, m0, m7
    vpand         m0, m0, m14
    vpaddd        m0, m0, m13

    vpmovsxwd     m2, [psdq + binq*2]
    vpsubd        m2, m2, m0
    vpsrad        m2, m2, 5
    vpmaxsd       m2, m2, m7
    vpminsd       m2, m2, m15
    vpackusdw     m2, m2, m2
    vpermq        m2, m2, q3120
    vpackuswb    xm2, xm2, xm2
    BAP_LUT16
    vmovq [bapq + binq], xm0
    add         binq, 8

.s1_scalar_check:
    cmp         binq, bendq
    jge .s1_done
    lea         cntd, [snrd + floord]
.s1_scalar:
    movsx       tmpd, word [maskq + binq*2]
    sub         tmpd, cntd
    xor        bandd, bandd
    cmp         tmpd, 0
    cmovl       tmpd, bandd
    and         tmpd, 0x1FE0
    add         tmpd, floord
    movsx      bandd, word [psdq + binq*2]
    sub        bandd, tmpd
    sar        bandd, 5
    xor         tmpd, tmpd
    cmp        bandd, 0
    cmovl      bandd, tmpd
    mov         tmpd, 63
    cmp        bandd, 63
    cmovg      bandd, tmpd
    movzx       tmpd, byte [bap_tabq + bandq]
    mov [bapq + binq], tmpb
    inc         binq
    cmp         binq, bendq
    jl .s1_scalar

.s1_done:
    cmp         binq, endq
    jge .done

.stage2:
    lea         tabq, [ac3_bin_to_band_tab]
    movzx      bandd, byte [tabq + binq]
    lea         tabq, [ac3_band_start_tab]
    add         snrd, floord            ; snrd now holds snr_offset + floor

align 16
.band_loop:
    movsx       tmpd, word [maskq + bandq*2]
    sub         tmpd, snrd
    xor         cntd, cntd
    cmp         tmpd, 0
    cmovl       tmpd, cntd
    and         tmpd, 0x1FE0
    add         tmpd, floord            ; tmpd = m

    inc        bandq
    movzx      bendd, byte [tabq + bandq]
    cmp        bendq, endq
    cmovg      bendq, endq
    mov         cntq, bendq
    sub         cntq, binq
    cmp         cntq, 4
    jl .b_scalar

    vmovd        xm6, tmpd
    vpbroadcastd  m6, xm6               ; m6 = broadcast32(m)

    cmp         cntq, 16
    jl .b_check8
    vpmovsxwd     m2, [psdq + binq*2]
    vpmovsxwd     m3, [psdq + binq*2 + 16]
    vpsubd        m2, m2, m6
    vpsubd        m3, m3, m6
    vpsrad        m2, m2, 5
    vpsrad        m3, m3, 5
    vpmaxsd       m2, m2, m7
    vpmaxsd       m3, m3, m7
    vpminsd       m2, m2, m15
    vpminsd       m3, m3, m15
    vpackusdw     m2, m2, m3
    vpermq        m2, m2, q3120
    vextracti128 xm3, m2, 1
    vpackuswb    xm2, xm2, xm3
    BAP_LUT16
    vmovdqu [bapq + binq], xm0
    add         binq, 16
    sub         cntq, 16

.b_check8:
    cmp         cntq, 8
    jl .b_check4
    vpmovsxwd     m2, [psdq + binq*2]
    vpsubd        m2, m2, m6
    vpsrad        m2, m2, 5
    vpmaxsd       m2, m2, m7
    vpminsd       m2, m2, m15
    vpackusdw     m2, m2, m2
    vpermq        m2, m2, q3120
    vpackuswb    xm2, xm2, xm2
    BAP_LUT16
    vmovq [bapq + binq], xm0
    add         binq, 8
    sub         cntq, 8

.b_check4:
    cmp         cntq, 4
    jl .b_tail_check
    vpmovsxwd    xm2, [psdq + binq*2]
    vpsubd       xm2, xm2, xm6
    vpsrad       xm2, xm2, 5
    vpmaxsd      xm2, xm2, xm7
    vpminsd      xm2, xm2, xm15
    vpackusdw    xm2, xm2, xm2
    vpackuswb    xm2, xm2, xm2
    BAP_LUT16
    vmovd [bapq + binq], xm0
    add         binq, 4
    sub         cntq, 4

.b_tail_check:
    test        cntq, cntq
    jz .band_next

.b_scalar:
    movsx       cntd, word [psdq + binq*2]
    sub         cntd, tmpd
    sar         cntd, 5
    test        cntd, cntd
    jge .b_sc_ge0
    xor         cntd, cntd
.b_sc_ge0:
    cmp         cntd, 63
    jle .b_sc_le63
    mov         cntd, 63
.b_sc_le63:
    movzx       cntd, byte [bap_tabq + cntq]
    mov [bapq + binq], cntb
    inc         binq
    cmp         binq, bendq
    jl .b_scalar

.band_next:
    cmp         endq, bendq
    jg .band_loop
.done:
    RET

.zero_bap:
    vpxor         m0, m0, m0
    vmovdqu [bapq +   0], m0
    vmovdqu [bapq +  32], m0
    vmovdqu [bapq +  64], m0
    vmovdqu [bapq +  96], m0
    vmovdqu [bapq + 128], m0
    vmovdqu [bapq + 160], m0
    vmovdqu [bapq + 192], m0
    vmovdqu [bapq + 224], m0
    RET

;------------------------------------------------------------------------------
; int ff_ac3_decode_mantissas_float_avx_bmi2(float *coeffs, const uint8_t *baps,
;                                            const int8_t *exps, int start_freq,
;                                            int end_freq, AC3MantDecodeState *st)
;------------------------------------------------------------------------------
; AC3MantDecodeState offsets:
;   +0  : const AC3MantFloatTables *tabs
;   +8  : const uint8_t *buf
;   +16 : uint32_t *dith_state
;   +24 : int *dith_index
;   +32 : float b1_mant[0]
;   +36 : float b1_mant[1]
;   +40 : float b2_mant[0]
;   +44 : float b2_mant[1]
;   +48 : float b4_mant
;   +52 : int b1
;   +56 : int b2
;   +60 : int b4
;   +64 : unsigned int bitpos
;   +68 : unsigned int safe_limit
;   +72 : int dither
; AC3MantFloatTables offsets:
;   +0    : float scale_factors[25]
;   +128  : float bap1[32][4]
;   +640  : float bap2[128][4]
;   +2688 : float bap3[8]
;   +2720 : float bap4[128][2]
;   +3744 : float bap5[16]
;   +3808 : uint8_t qbits[16]
;   +3824 : uint32_t qmask[16]
;------------------------------------------------------------------------------
INIT_XMM avx, bmi2
cglobal ac3_decode_mantissas_float, 6, 15, 6, coeffs, baps, exps, freq, end, st, \
                                              buf, bitpos, bitbuf, bits_left, \
                                              tabs, jtab, cnt, t0, t1
    movsxd       freqq, freqd
    movsxd        endq, endd
    cmp          freqq, endq
    jge     .ret_early

    mov          tabsq, [stq +  0]
    mov           bufq, [stq +  8]
    mov        bitposd, [stq + 64]
    xor        bitbufq, bitbufq
    xor     bits_leftd, bits_leftd

    ; Pack cntd = b1 | (b2 << 8) | (b4 << 16) | (dither << 24)
    mov           cntd, [stq + 72]
    shl           cntd, 8
    or            cntd, [stq + 60]
    shl           cntd, 8
    or            cntd, [stq + 56]
    shl           cntd, 8
    or            cntd, [stq + 52]

    vmovss         xm2, [stq + 32]      ; b1_last = b1_mant[0]
    cmp    dword [stq + 52], 2
    jne         .b1_n2
    vmovss         xm1, [stq + 36]      ; b1_next = b1_mant[1]
    jmp         .b1_ok
.b1_n2:
    vmovaps        xm1, xm2
.b1_ok:
    vmovss         xm4, [stq + 40]      ; b2_last = b2_mant[0]
    cmp    dword [stq + 56], 2
    jne         .b2_n2
    vmovss         xm3, [stq + 44]      ; b2_next = b2_mant[1]
    jmp         .b2_ok
.b2_n2:
    vmovaps        xm3, xm4
.b2_ok:
    vmovss         xm5, [stq + 48]      ; b4_next = b4_mant

    lea          jtabq, [rel .jtab]

ALIGN 16
.loop:
    cmp     bits_leftd, 16
    jl         .refill
.after_refill:
    movzx          t0d, byte [bapsq + freqq]
    cmp            t0d, 5
    ja   .case_default
    movsxd         t1q, dword [jtabq + t0q*4]
    add            t1q, jtabq
    jmp            t1q

.refill:
    cmp        bitposd, [stq + 68]
    jae          .done
    mov            t0d, bitposd
    shr            t0d, 3
    mov        bitbufq, [bufq + t0q]
    bswap      bitbufq
    mov            t0d, bitposd
    and            t0d, 7
    shlx       bitbufq, bitbufq, t0q
    mov     bits_leftd, 64
    sub     bits_leftd, t0d
    jmp  .after_refill

ALIGN 16
.case0:
    test          cntd, 0x01000000
    jz     .case0_zero
    mov            t0q, [stq + 24]      ; &dith_index
    mov            t1d, [t0q]           ; idx
    lea          jtabd, [t1d + 1]
    mov          [t0q], jtabd           ; index += 1
    mov            t0q, [stq + 16]      ; state[64]
    lea          jtabd, [t1d - 24]
    and          jtabd, 63
    mov          jtabd, [t0q + jtabq*4] ; state[(idx - 24) & 63]
    add            t1d, 9               ; -55 == +9 (mod 64)
    and            t1d, 63
    add          jtabd, [t0q + t1q*4]
    sub            t1d, 9
    and            t1d, 63
    mov  [t0q + t1q*4], jtabd
    shr          jtabd, 8
    imul         jtabd, jtabd, 181
    shr          jtabd, 8
    sub          jtabd, 5931008
    vcvtsi2ss      xm0, xm0, jtabd
    lea          jtabq, [rel .jtab]
    jmp   .scale_store

.case0_zero:
    mov dword [coeffsq + freqq*4], 0
    inc          freqq
    cmp          freqq, endq
    jl           .loop
    jmp          .done

ALIGN 16
.case1:
    test          cntd, 0xff
    jz     .case1_read
    dec           cntd
    vmovaps        xm0, xm1
    vmovaps        xm1, xm2
    jmp   .scale_store
.case1_read:
    mov            t0q, bitbufq
    shr            t0q, 59
    shl        bitbufq, 5
    add        bitposd, 5
    sub     bits_leftd, 5
    shl            t0d, 4
    vmovss         xm0, [tabsq + 128 + t0q]
    vmovss         xm1, [tabsq + 132 + t0q]
    vmovss         xm2, [tabsq + 136 + t0q]
    or            cntd, 2
    jmp   .scale_store

ALIGN 16
.case2:
    test          cntd, 0xff00
    jz     .case2_read
    sub           cntd, 0x0100
    vmovaps        xm0, xm3
    vmovaps        xm3, xm4
    jmp   .scale_store
.case2_read:
    mov            t0q, bitbufq
    shr            t0q, 57
    shl        bitbufq, 7
    add        bitposd, 7
    sub     bits_leftd, 7
    shl            t0d, 4
    vmovss         xm0, [tabsq + 640 + t0q]
    vmovss         xm3, [tabsq + 644 + t0q]
    vmovss         xm4, [tabsq + 648 + t0q]
    or            cntd, 0x0200
    jmp   .scale_store

ALIGN 16
.case3:
    mov            t0q, bitbufq
    shr            t0q, 61
    shl        bitbufq, 3
    add        bitposd, 3
    sub     bits_leftd, 3
    vmovss         xm0, [tabsq + 2688 + t0q*4]
    jmp   .scale_store

ALIGN 16
.case4:
    test          cntd, 0xff0000
    jz     .case4_read
    sub           cntd, 0x010000
    vmovaps        xm0, xm5
    jmp   .scale_store
.case4_read:
    mov            t0q, bitbufq
    shr            t0q, 57
    shl        bitbufq, 7
    add        bitposd, 7
    sub     bits_leftd, 7
    vmovss         xm0, [tabsq + 2720 + t0q*8]
    vmovss         xm5, [tabsq + 2724 + t0q*8]
    or            cntd, 0x010000
    jmp   .scale_store

ALIGN 16
.case5:
    mov            t0q, bitbufq
    shr            t0q, 60
    shl        bitbufq, 4
    add        bitposd, 4
    sub     bits_leftd, 4
    vmovss         xm0, [tabsq + 3744 + t0q*4]
    jmp   .scale_store

ALIGN 16
.case_default:
    cmp            t0d, 15
    ja           .done
    movzx          t1d, byte [tabsq + 3808 + t0q] ; qbits
    mov            t0d, [tabsq + 3824 + t0q*4]    ; qmask
    mov          jtabq, bitbufq
    sar          jtabq, 40
    and            t0d, jtabd
    shlx       bitbufq, bitbufq, t1q
    add        bitposd, t1d
    sub     bits_leftd, t1d
    vcvtsi2ss      xm0, xm0, t0d
    lea          jtabq, [rel .jtab]

.scale_store:
    movzx          t0d, byte [expsq + freqq]
    vmulss         xm0, xm0, [tabsq + t0q*4]
    vmovss [coeffsq + freqq*4], xm0
    inc          freqq
    cmp          freqq, endq
    jl           .loop

.done:
    mov     [stq + 64], bitposd
    mov            t0d, cntd
    and            t0d, 0xff
    mov     [stq + 52], t0d
    mov            t0d, cntd
    shr            t0d, 8
    and            t0d, 0xff
    mov     [stq + 56], t0d
    mov            t0d, cntd
    shr            t0d, 16
    and            t0d, 0xff
    mov     [stq + 60], t0d
    vmovss  [stq + 32], xm2
    vmovss  [stq + 36], xm1
    vmovss  [stq + 40], xm4
    vmovss  [stq + 44], xm3
    vmovss  [stq + 48], xm5

.ret_early:
    mov            eax, freqd
    RET

ALIGN 4
.jtab:
    dd .case0 - .jtab
    dd .case1 - .jtab
    dd .case2 - .jtab
    dd .case3 - .jtab
    dd .case4 - .jtab
    dd .case5 - .jtab

%endif ; ARCH_X86_64 && HAVE_AVX2_EXTERNAL
