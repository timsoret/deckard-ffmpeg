;******************************************************************************
;* x86-SIMD-optimized IDCT for prores
;* this is identical to "simple" IDCT written by Michael Niedermayer
;* except for the clip range
;*
;* Copyright (c) 2011 Ronald S. Bultje <rsbultje@gmail.com>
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

%if ARCH_X86_64

SECTION_RODATA

pw_88:      times 8 dw 0x2008
cextern pw_1
cextern pw_4
cextern pw_1019
; Below are defined in simple_idct10.asm built from selecting idctdsp
cextern w4_plus_w2_hi
cextern w4_min_w2_hi
cextern w4_plus_w6_hi
cextern w4_min_w6_hi
cextern w1_plus_w3_hi
cextern w3_min_w1_hi
cextern w7_plus_w3_hi
cextern w3_min_w7_hi
cextern w1_plus_w5
cextern w5_min_w1
cextern w5_plus_w7
cextern w7_min_w5

%include "libavcodec/x86/simple_idct10_template.asm"

%if HAVE_AVX2_EXTERNAL
align 32
pd_w1_12: times 8 dd 45451
align 32
pd_w2_12: times 8 dd 42813
align 32
pd_w3_12: times 8 dd 38531
align 32
pd_w4_12: times 8 dd 32767
align 32
pd_w5_12: times 8 dd 25746
align 32
pd_w6_12: times 8 dd 17734
align 32
pd_w7_12: times 8 dd  9041
align 32
pd_round_row12: times 8 dd 1<<(16-1)
pw_col_bias_12: times 8 dw 8192
pd_col_round12: times 8 dd 2
pw_4091:    times 8 dw 4091
align 32
pw_1_256:       times 16 dw 1
pw_88_256:      times 16 dw 0x2008
pw_4_256:       times 16 dw 4
pw_1019_256:    times 16 dw 1019
w4_plus_w4_10:  times 8 dw 16384,  16384
w4_min_w4_10:   times 8 dw 16384, -16384
w2_plus_w6_10:  times 8 dw 21407,   8867
w6_min_w2_10:   times 8 dw  8867, -21407
w1_plus_w3_256: times 8 dw 22725,  19265
w3_min_w1_256:  times 8 dw 19265, -22725
w7_plus_w3_256: times 8 dw  4520,  19265
w3_min_w7_256:  times 8 dw 19265,  -4520
w1_plus_w5_256: times 8 dw 22725,  12873
w5_min_w1_256:  times 8 dw 12873, -22725
w5_plus_w7_256: times 8 dw 12873,   4520
w7_min_w5_256:  times 8 dw  4520, -12873
pd_hi16_mask:       times 8 dd 0xFFFF0000
pd_col_round12_w4:  times 8 dd 65534
pw_col_bias_12_256: times 16 dw 8192
pw_4091_256:        times 16 dw 4091
w4_plus_w4_12:      times 8 dw  32767,  32767
w4_min_w4_12:       times 8 dw  32767, -32767
w2m_plus_w6_12:     times 8 dw -22723,  17734
w6_plus_w2m_12:     times 8 dw  17734,  22723
w1m_plus_w3m_12:    times 8 dw -20085, -27005
w3m_min_w7_12:      times 8 dw -27005,  -9041
w5_plus_w1m_12:     times 8 dw  25746,  20085
w7_min_w5_12:       times 8 dw   9041, -25746
w5_plus_w7_12:      times 8 dw  25746,   9041
w1m_min_w5_12:      times 8 dw  20085, -25746
w7_plus_w3m_12:     times 8 dw   9041, -27005
w3m_plus_w1m_12:    times 8 dw -27005,  20085
prores_run_cb_tbl:  dw 2<<9, 2<<9, 1<<9, 1<<9, 0<<9, 5<<9, 5<<9, 5<<9, 5<<9, 4<<9, 4<<9, 4<<9, 4<<9, 4<<9, 4<<9, 6<<9
prores_lev_cb_tbl:  dw 0<<10, 3<<10, 1<<10, 2<<10, 0<<10, 4<<10, 4<<10, 4<<10, 4<<10, 6<<10
prores_dc_cb_tbl:   dw 0<<8, 1<<8, 1<<8, 2<<8, 2<<8, 3<<8, 3<<8
align 16
prores_zero_pad:    times 64 db 0
align 32
pd_w1_16:           times 8 dd 22725
pd_w2_16:           times 8 dd 21407
pd_w3_16:           times 8 dd 19265
pd_w5_16:           times 8 dd 12873
pd_w6_16:           times 8 dd  8867
pd_w7_16:           times 8 dd  4520
pd_1_256:           times 8 dd 1
pd_4096:            times 8 dd 4096
pd_0x1fff:          times 8 dd 0x1FFF
pd_32768:           times 8 dd 32768
pd_65535:           times 8 dd 65535
pd_neg32768:        times 8 dd -32768
pd_32767:           times 8 dd 32767
prraw_ac_to_ln_tbl: dw 0<<9, 1<<9, 2<<9, 2<<9, 3<<9, 3<<9, 4<<9, 4<<9, 5<<9, 5<<9, 5<<9, 5<<9, 5<<9, 5<<9, 6<<9
prraw_rn_to_cb_tbl: dw 0<<8, 1<<8, 2<<8, 2<<8, 3<<8, 3<<8, 4<<8, 4<<8, 5<<8, 5<<8, 6<<8, 6<<8, 7<<8
                    times 12 dw 8<<8
                    dw 9<<8, 9<<8, 10<<8
prraw_ac_to_cb_tbl: dw 0<<9, 1<<9, 2<<9, 2<<9, 3<<9, 3<<9, 3<<9, 4<<9, 4<<9, 4<<9
                    times 8  dw 5<<9
                    dw 6<<9, 6<<9
                    times 22 dw 7<<9
                    times 52 dw 8<<9
                    dw 9<<9
%endif

SECTION .text

define_constants _hi

%macro idct_fn 0
cglobal prores_idct_put_10, 4, 4, 14, pixels, lsize, block, qmat
    IDCT_FN    pw_1, 15, pw_88, 18, "put", pw_4, pw_1019, r3
    RET
%endmacro

INIT_XMM sse2
idct_fn
%if HAVE_AVX_EXTERNAL
INIT_XMM avx
idct_fn
%endif

%if HAVE_AVX2_EXTERNAL
%macro IDCT10_EVEN_YMM 1 ; rsp_base
    SBUTTERFLY3 wd,  0,  1, 10, 13
    SBUTTERFLY3 wd, 10, 13,  8, 12
    pmaddwd     m4,  m0, [w4_min_w4_10]
    pmaddwd     m5,  m1, [w4_min_w4_10]
    pmaddwd     m0, [w4_plus_w4_10]
    pmaddwd     m1, [w4_plus_w4_10]
    pmaddwd     m2, m10, [w6_min_w2_10]
    pmaddwd     m3, m13, [w6_min_w2_10]
    pmaddwd     m8, m10, [w2_plus_w6_10]
    pmaddwd     m9, m13, [w2_plus_w6_10]
    psubd       m6,  m0,  m8
    psubd       m7,  m1,  m9
    paddd       m0,  m8
    paddd       m1,  m9
    paddd       m8,  m4,  m2
    paddd       m9,  m5,  m3
    psubd       m4,  m2
    psubd       m5,  m3

    mova [rsp+%1+  0], m0
    mova [rsp+%1+ 32], m1
    mova [rsp+%1+ 64], m8
    mova [rsp+%1+ 96], m9
    mova [rsp+%1+128], m4
    mova [rsp+%1+160], m5
    mova [rsp+%1+192], m6
    mova [rsp+%1+224], m7
%endmacro

%macro IDCT10_ODD_SHPK_YMM 2 ; rsp_base, shift
    SBUTTERFLY3 wd,  0,  1, 10,  8
    pmaddwd     m2,  m0, [w3_min_w7_256]
    pmaddwd     m3,  m1, [w3_min_w7_256]
    pmaddwd     m4,  m0, [w5_min_w1_256]
    pmaddwd     m5,  m1, [w5_min_w1_256]
    pmaddwd     m6,  m0, [w7_min_w5_256]
    pmaddwd     m7,  m1, [w7_min_w5_256]
    pmaddwd     m0, [w1_plus_w3_256]
    pmaddwd     m1, [w1_plus_w3_256]

    SBUTTERFLY3 wd,  8,  9, 13, 11
    pmaddwd     m10, m8, [w1_plus_w5_256]
    pmaddwd     m11, m9, [w1_plus_w5_256]
    pmaddwd     m12, m8, [w5_plus_w7_256]
    pmaddwd     m13, m9, [w5_plus_w7_256]
    psubd       m2,  m10
    psubd       m3,  m11
    paddd       m0,  m12
    paddd       m1,  m13
    pmaddwd     m12, m8, [w7_plus_w3_256]
    pmaddwd     m13, m9, [w7_plus_w3_256]
    pmaddwd     m8, [w3_min_w1_256]
    pmaddwd     m9, [w3_min_w1_256]
    paddd       m4,  m12
    paddd       m5,  m13
    paddd       m6,  m8
    paddd       m7,  m9

    mova        m8,  [rsp+%1+  0]
    mova        m9,  [rsp+%1+ 32]
    SUMSUB_SHPK m8,  m9,  m10, m11, m0,  m1,  %2
    mova        m0,  [rsp+%1+ 64]
    mova        m1,  [rsp+%1+ 96]
    SUMSUB_SHPK m0,  m1,  m9,  m11, m2,  m3,  %2
    mova        m1,  [rsp+%1+128]
    mova        m2,  [rsp+%1+160]
    SUMSUB_SHPK m1,  m2,  m11, m3,  m4,  m5,  %2
    mova        m2,  [rsp+%1+192]
    mova        m3,  [rsp+%1+224]
    SUMSUB_SHPK m2,  m3,  m4,  m5,  m6,  m7,  %2
%endmacro

%macro LOAD_DUAL_QMAT 2 ; reg_num, row_byte_off (for xm before SWAP!)
    mova           xm%1, [blockq + %2]
    vinserti128    m%1, m%1, [blockq + %2 + 128], 1
    vbroadcasti128 m14, [qmatq + %2]
    pmullw         m%1, m14
%endmacro

%macro LOAD_DUAL2_QMAT 2 ; reg_num, row_byte_off (separate blk0/blk1 pointers)
    mova           xm%1, [blk0q + %2]
    vinserti128    m%1, m%1, [blk1q + %2], 1
    vbroadcasti128 m14, [qmatq + %2]
    pmullw         m%1, m14
%endmacro

%macro ZERO_DUAL2_BLOCKS 0
    vpxor          m14, m14, m14
    vmovdqa [blk0q +  0], m14
    vmovdqa [blk0q + 32], m14
    vmovdqa [blk0q + 64], m14
    vmovdqa [blk0q + 96], m14
    vmovdqa [blk1q +  0], m14
    vmovdqa [blk1q + 32], m14
    vmovdqa [blk1q + 64], m14
    vmovdqa [blk1q + 96], m14
%endmacro

INIT_YMM avx2
cglobal prores_idct_put2_10, 5, 6, 15, 384, out0, out1, lsize, block, qmat, lsize3
    LOAD_DUAL_QMAT 10,  0
    LOAD_DUAL_QMAT  8, 32
    LOAD_DUAL_QMAT 13, 64
    LOAD_DUAL_QMAT 12, 96
    paddw          m10, [pw_1_256]

    IDCT10_EVEN_YMM 0

    LOAD_DUAL_QMAT 10,  16
    LOAD_DUAL_QMAT  8,  48
    LOAD_DUAL_QMAT 13,  80
    LOAD_DUAL_QMAT 11, 112

    IDCT10_ODD_SHPK_YMM 0, 15

    TRANSPOSE8x8W 8, 0, 1, 2, 4, 11, 9, 10, 3
    mova   [rsp +  0], m0
    mova   [rsp + 32], m2
    mova   [rsp + 64], m11
    mova   [rsp + 96], m10
    SWAP         8, 10
    SWAP         1,  8
    SWAP         4, 13
    SWAP         9, 12

    paddw  m10, [pw_88_256]
    IDCT10_EVEN_YMM 128

    mova   m10, [rsp +  0]
    mova   m8,  [rsp + 32]
    mova   m13, [rsp + 64]
    mova   m11, [rsp + 96]
    IDCT10_ODD_SHPK_YMM 128, 18

    mova   m3, [pw_4_256]
    mova   m5, [pw_1019_256]
    pmaxsw m8,  m3
    pmaxsw m0,  m3
    pmaxsw m1,  m3
    pmaxsw m2,  m3
    pmaxsw m4,  m3
    pmaxsw m11, m3
    pmaxsw m9,  m3
    pmaxsw m10, m3
    pminsw m8,  m5
    pminsw m0,  m5
    pminsw m1,  m5
    pminsw m2,  m5
    pminsw m4,  m5
    pminsw m11, m5
    pminsw m9,  m5
    pminsw m10, m5

    lea         lsize3q, [lsizeq * 3]
    lea         blockq,  [out0q + 16]
    cmp         blockq,  out1q
    je .horiz

    vextracti128 [out0q           ], m8,  0
    vextracti128 [out1q           ], m8,  1
    vextracti128 [out0q + lsizeq  ], m0,  0
    vextracti128 [out1q + lsizeq  ], m0,  1
    vextracti128 [out0q + lsizeq*2], m1,  0
    vextracti128 [out1q + lsizeq*2], m1,  1
    vextracti128 [out0q + lsize3q ], m2,  0
    vextracti128 [out1q + lsize3q ], m2,  1
    lea          out0q, [out0q + lsizeq * 4]
    lea          out1q, [out1q + lsizeq * 4]
    vextracti128 [out0q           ], m4,  0
    vextracti128 [out1q           ], m4,  1
    vextracti128 [out0q + lsizeq  ], m11, 0
    vextracti128 [out1q + lsizeq  ], m11, 1
    vextracti128 [out0q + lsizeq*2], m9,  0
    vextracti128 [out1q + lsizeq*2], m9,  1
    vextracti128 [out0q + lsize3q ], m10, 0
    vextracti128 [out1q + lsize3q ], m10, 1
    RET

.horiz:
    movu [out0q           ], m8
    movu [out0q + lsizeq  ], m0
    movu [out0q + lsizeq*2], m1
    movu [out0q + lsize3q ], m2
    lea  out0q, [out0q + lsizeq * 4]
    movu [out0q           ], m4
    movu [out0q + lsizeq  ], m11
    movu [out0q + lsizeq*2], m9
    movu [out0q + lsize3q ], m10
    RET

INIT_YMM avx2
cglobal prores_idct_put2h_10, 5, 6, 15, 384, out, lsize, blk0, blk1, qmat, lsize3
    LOAD_DUAL2_QMAT 10,  0
    LOAD_DUAL2_QMAT  8, 32
    LOAD_DUAL2_QMAT 13, 64
    LOAD_DUAL2_QMAT 12, 96
    paddw          m10, [pw_1_256]

    IDCT10_EVEN_YMM 0

    LOAD_DUAL2_QMAT 10,  16
    LOAD_DUAL2_QMAT  8,  48
    LOAD_DUAL2_QMAT 13,  80
    LOAD_DUAL2_QMAT 11, 112
    ZERO_DUAL2_BLOCKS

    IDCT10_ODD_SHPK_YMM 0, 15

    TRANSPOSE8x8W  8, 0, 1, 2, 4, 11, 9, 10, 3
    mova           [rsp + 256], m0
    mova           [rsp + 288], m2
    mova           [rsp + 320], m11
    mova           [rsp + 352], m10
    SWAP           8, 10
    SWAP           1,  8
    SWAP           4, 13
    SWAP           9, 12

    paddw          m10, [pw_88_256]
    IDCT10_EVEN_YMM 0

    mova           m10, [rsp + 256]
    mova           m8,  [rsp + 288]
    mova           m13, [rsp + 320]
    mova           m11, [rsp + 352]
    IDCT10_ODD_SHPK_YMM 0, 18

    mova   m3, [pw_4_256]
    mova   m5, [pw_1019_256]
    pmaxsw m8,  m3
    pmaxsw m0,  m3
    pmaxsw m1,  m3
    pmaxsw m2,  m3
    pmaxsw m4,  m3
    pmaxsw m11, m3
    pmaxsw m9,  m3
    pmaxsw m10, m3
    pminsw m8,  m5
    pminsw m0,  m5
    pminsw m1,  m5
    pminsw m2,  m5
    pminsw m4,  m5
    pminsw m11, m5
    pminsw m9,  m5
    pminsw m10, m5

    lea         lsize3q, [lsizeq * 3]
    movu [outq           ], m8
    movu [outq + lsizeq  ], m0
    movu [outq + lsizeq*2], m1
    movu [outq + lsize3q ], m2
    lea  outq, [outq + lsizeq * 4]
    movu [outq           ], m4
    movu [outq + lsizeq  ], m11
    movu [outq + lsizeq*2], m9
    movu [outq + lsize3q ], m10
    RET

%macro IDCT12_EVEN_YMM 2 ; rsp_base, round_const
    SBUTTERFLY3 wd,  0,  1, 10, 13
    SBUTTERFLY3 wd, 10, 13,  8, 12
    mova        m14, [%2]
    pmaddwd     m4,  m0, [w4_min_w4_12]
    pmaddwd     m5,  m1, [w4_min_w4_12]
    pmaddwd     m0, [w4_plus_w4_12]
    pmaddwd     m1, [w4_plus_w4_12]
    paddd       m4,  m14
    paddd       m5,  m14
    paddd       m0,  m14
    paddd       m1,  m14

    mova        m14, [pd_hi16_mask]
    pslld       m8,  m10, 16
    pslld       m9,  m13, 16
    pand        m12, m10, m14
    pand        m15, m13, m14
    pmaddwd     m2,  m10, [w6_plus_w2m_12]
    pmaddwd     m3,  m13, [w6_plus_w2m_12]
    pmaddwd     m10, [w2m_plus_w6_12]
    pmaddwd     m13, [w2m_plus_w6_12]
    paddd       m10, m8
    paddd       m13, m9
    psubd       m2,  m12
    psubd       m3,  m15

    psubd       m6,  m0,  m10
    psubd       m7,  m1,  m13
    paddd       m0,  m10
    paddd       m1,  m13
    paddd       m8,  m4,  m2
    paddd       m9,  m5,  m3
    psubd       m4,  m2
    psubd       m5,  m3

    mova [rsp+%1+  0], m0
    mova [rsp+%1+ 32], m1
    mova [rsp+%1+ 64], m8
    mova [rsp+%1+ 96], m9
    mova [rsp+%1+128], m4
    mova [rsp+%1+160], m5
    mova [rsp+%1+192], m6
    mova [rsp+%1+224], m7
%endmacro

%macro IDCT12_ODD_SHPK_YMM 2 ; rsp_base, shift
    SBUTTERFLY3 wd,  0,  1, 10,  8
    SBUTTERFLY3 wd,  8,  9, 13, 11

    mova        m14, [pd_hi16_mask]
    pslld       m10, m0, 16
    pslld       m11, m1, 16
    pand        m12, m0, m14
    pand        m13, m1, m14

    pmaddwd     m6,  m0, [w7_min_w5_12]
    pmaddwd     m7,  m1, [w7_min_w5_12]
    pmaddwd     m2,  m0, [w3m_min_w7_12]
    pmaddwd     m3,  m1, [w3m_min_w7_12]
    paddd       m2,  m10
    paddd       m3,  m11
    pmaddwd     m4,  m0, [w5_plus_w1m_12]
    pmaddwd     m5,  m1, [w5_plus_w1m_12]
    psubd       m4,  m12
    psubd       m5,  m13
    pmaddwd     m0, [w1m_plus_w3m_12]
    pmaddwd     m1, [w1m_plus_w3m_12]
    paddd       m10, m12
    paddd       m11, m13
    paddd       m0,  m10
    paddd       m1,  m11

    pmaddwd     m10, m8, [w5_plus_w7_12]
    pmaddwd     m11, m9, [w5_plus_w7_12]
    paddd       m0,  m10
    paddd       m1,  m11

    pslld       m10, m8, 16
    pslld       m11, m9, 16
    pand        m12, m8, m14
    pand        m13, m9, m14

    pmaddwd     m14, m8, [w1m_min_w5_12]
    pmaddwd     m15, m9, [w1m_min_w5_12]
    psubd       m14, m10
    psubd       m15, m11
    paddd       m2,  m14
    paddd       m3,  m15

    pmaddwd     m14, m8, [w7_plus_w3m_12]
    pmaddwd     m15, m9, [w7_plus_w3m_12]
    paddd       m14, m12
    paddd       m15, m13
    paddd       m4,  m14
    paddd       m5,  m15

    pmaddwd     m8,  [w3m_plus_w1m_12]
    pmaddwd     m9,  [w3m_plus_w1m_12]
    psubd       m10, m12
    psubd       m11, m13
    paddd       m8,  m10
    paddd       m9,  m11
    paddd       m6,  m8
    paddd       m7,  m9

    mova        m8,  [rsp+%1+  0]
    mova        m9,  [rsp+%1+ 32]
    SUMSUB_SHPK m8,  m9,  m10, m11, m0,  m1,  %2
    mova        m0,  [rsp+%1+ 64]
    mova        m1,  [rsp+%1+ 96]
    SUMSUB_SHPK m0,  m1,  m9,  m11, m2,  m3,  %2
    mova        m1,  [rsp+%1+128]
    mova        m2,  [rsp+%1+160]
    SUMSUB_SHPK m1,  m2,  m11, m3,  m4,  m5,  %2
    mova        m2,  [rsp+%1+192]
    mova        m3,  [rsp+%1+224]
    SUMSUB_SHPK m2,  m3,  m4,  m5,  m6,  m7,  %2
%endmacro

INIT_YMM avx2
cglobal prores_idct_put2_12, 5, 6, 16, 384, out0, out1, lsize, block, qmat, lsize3
    LOAD_DUAL_QMAT 10,  0
    LOAD_DUAL_QMAT  8, 32
    LOAD_DUAL_QMAT 13, 64
    LOAD_DUAL_QMAT 12, 96

    paddw          m15, m10, [pw_1_256]
    psraw          m15, 1
    mova           [rsp + 288], m15
    por            m15, m8, m13
    por            m15, m15, m12
    mova           [rsp + 256], m15

    IDCT12_EVEN_YMM 0, pd_round_row12

    LOAD_DUAL_QMAT 10,  16
    LOAD_DUAL_QMAT  8,  48
    LOAD_DUAL_QMAT 13,  80
    LOAD_DUAL_QMAT 11, 112

    por            m15, m10, m8
    por            m15, m15, m13
    por            m15, m15, m11
    por            m15, m15, [rsp + 256]
    pxor           m14, m14
    pcmpeqw        m15, m14
    mova           [rsp + 256], m15

    IDCT12_ODD_SHPK_YMM 0, 16

    mova           m14, [rsp + 256]
    mova           m15, [rsp + 288]
    pblendvb       m8,  m8,  m15, m14
    pblendvb       m0,  m0,  m15, m14
    pblendvb       m1,  m1,  m15, m14
    pblendvb       m2,  m2,  m15, m14
    pblendvb       m4,  m4,  m15, m14
    pblendvb       m11, m11, m15, m14
    pblendvb       m9,  m9,  m15, m14
    pblendvb       m10, m10, m15, m14

    TRANSPOSE8x8W  8, 0, 1, 2, 4, 11, 9, 10, 3
    mova           [rsp + 256], m0
    mova           [rsp + 288], m2
    mova           [rsp + 320], m11
    mova           [rsp + 352], m10
    SWAP           8, 10
    SWAP           1,  8
    SWAP           4, 13
    SWAP           9, 12

    paddw          m10, [pw_col_bias_12_256]
    IDCT12_EVEN_YMM 0, pd_col_round12_w4

    mova           m10, [rsp + 256]
    mova           m8,  [rsp + 288]
    mova           m13, [rsp + 320]
    mova           m11, [rsp + 352]
    IDCT12_ODD_SHPK_YMM 0, 17

    mova           m3, [pw_4_256]
    mova           m5, [pw_4091_256]
    pmaxsw         m8,  m3
    pmaxsw         m0,  m3
    pmaxsw         m1,  m3
    pmaxsw         m2,  m3
    pmaxsw         m4,  m3
    pmaxsw         m11, m3
    pmaxsw         m9,  m3
    pmaxsw         m10, m3
    pminsw         m8,  m5
    pminsw         m0,  m5
    pminsw         m1,  m5
    pminsw         m2,  m5
    pminsw         m4,  m5
    pminsw         m11, m5
    pminsw         m9,  m5
    pminsw         m10, m5

    lea            lsize3q, [lsizeq * 3]
    lea            blockq,  [out0q + 16]
    cmp            blockq,  out1q
    je .horiz

    vextracti128   [out0q           ], m8,  0
    vextracti128   [out1q           ], m8,  1
    vextracti128   [out0q + lsizeq  ], m0,  0
    vextracti128   [out1q + lsizeq  ], m0,  1
    vextracti128   [out0q + lsizeq*2], m1,  0
    vextracti128   [out1q + lsizeq*2], m1,  1
    vextracti128   [out0q + lsize3q ], m2,  0
    vextracti128   [out1q + lsize3q ], m2,  1
    lea            out0q, [out0q + lsizeq * 4]
    lea            out1q, [out1q + lsizeq * 4]
    vextracti128   [out0q           ], m4,  0
    vextracti128   [out1q           ], m4,  1
    vextracti128   [out0q + lsizeq  ], m11, 0
    vextracti128   [out1q + lsizeq  ], m11, 1
    vextracti128   [out0q + lsizeq*2], m9,  0
    vextracti128   [out1q + lsizeq*2], m9,  1
    vextracti128   [out0q + lsize3q ], m10, 0
    vextracti128   [out1q + lsize3q ], m10, 1
    RET

.horiz:
    movu           [out0q           ], m8
    movu           [out0q + lsizeq  ], m0
    movu           [out0q + lsizeq*2], m1
    movu           [out0q + lsize3q ], m2
    lea            out0q, [out0q + lsizeq * 4]
    movu           [out0q           ], m4
    movu           [out0q + lsizeq  ], m11
    movu           [out0q + lsizeq*2], m9
    movu           [out0q + lsize3q ], m10
    RET

INIT_YMM avx2
cglobal prores_idct_put2h_12, 5, 6, 16, 384, out, lsize, blk0, blk1, qmat, lsize3
    LOAD_DUAL2_QMAT 10,  0
    LOAD_DUAL2_QMAT  8, 32
    LOAD_DUAL2_QMAT 13, 64
    LOAD_DUAL2_QMAT 12, 96

    paddw          m15, m10, [pw_1_256]
    psraw          m15, 1
    mova           [rsp + 288], m15
    por            m15, m8, m13
    por            m15, m15, m12
    mova           [rsp + 256], m15

    IDCT12_EVEN_YMM 0, pd_round_row12

    LOAD_DUAL2_QMAT 10,  16
    LOAD_DUAL2_QMAT  8,  48
    LOAD_DUAL2_QMAT 13,  80
    LOAD_DUAL2_QMAT 11, 112
    ZERO_DUAL2_BLOCKS

    por            m15, m10, m8
    por            m15, m15, m13
    por            m15, m15, m11
    por            m15, m15, [rsp + 256]
    pxor           m14, m14
    pcmpeqw        m15, m14
    mova           [rsp + 256], m15

    IDCT12_ODD_SHPK_YMM 0, 16

    mova           m14, [rsp + 256]
    mova           m15, [rsp + 288]
    pblendvb       m8,  m8,  m15, m14
    pblendvb       m0,  m0,  m15, m14
    pblendvb       m1,  m1,  m15, m14
    pblendvb       m2,  m2,  m15, m14
    pblendvb       m4,  m4,  m15, m14
    pblendvb       m11, m11, m15, m14
    pblendvb       m9,  m9,  m15, m14
    pblendvb       m10, m10, m15, m14

    TRANSPOSE8x8W  8, 0, 1, 2, 4, 11, 9, 10, 3
    mova           [rsp + 256], m0
    mova           [rsp + 288], m2
    mova           [rsp + 320], m11
    mova           [rsp + 352], m10
    SWAP           8, 10
    SWAP           1,  8
    SWAP           4, 13
    SWAP           9, 12

    paddw          m10, [pw_col_bias_12_256]
    IDCT12_EVEN_YMM 0, pd_col_round12_w4

    mova           m10, [rsp + 256]
    mova           m8,  [rsp + 288]
    mova           m13, [rsp + 320]
    mova           m11, [rsp + 352]
    IDCT12_ODD_SHPK_YMM 0, 17

    mova           m3, [pw_4_256]
    mova           m5, [pw_4091_256]
    pmaxsw         m8,  m3
    pmaxsw         m0,  m3
    pmaxsw         m1,  m3
    pmaxsw         m2,  m3
    pmaxsw         m4,  m3
    pmaxsw         m11, m3
    pmaxsw         m9,  m3
    pmaxsw         m10, m3
    pminsw         m8,  m5
    pminsw         m0,  m5
    pminsw         m1,  m5
    pminsw         m2,  m5
    pminsw         m4,  m5
    pminsw         m11, m5
    pminsw         m9,  m5
    pminsw         m10, m5

    lea            lsize3q, [lsizeq * 3]
    movu           [outq           ], m8
    movu           [outq + lsizeq  ], m0
    movu           [outq + lsizeq*2], m1
    movu           [outq + lsize3q ], m2
    lea            outq, [outq + lsizeq * 4]
    movu           [outq           ], m4
    movu           [outq + lsizeq  ], m11
    movu           [outq + lsizeq*2], m9
    movu           [outq + lsize3q ], m10
    RET

;-----------------------------------------------------------------------------
; Bit-exact DC-only horizontal pair splat (zeros blk0[0] & blk1[0], 0 pushes)
;-----------------------------------------------------------------------------
INIT_YMM avx2
cglobal prores_dc_splat2h_10, 5, 6, 3, out, lsize, blk0, blk1, qmat, lsize3
    movzx        lsize3d, word [blk0q]
    vmovd        xm0, lsize3d
    movzx        lsize3d, word [blk1q]
    vpinsrw      xm0, xm0, lsize3d, 1
    mov          word [blk0q], 0
    mov          word [blk1q], 0
    vpbroadcastw xm1, [qmatq]
    vpmullw      xm0, xm0, xm1
    vpaddw       xm0, xm0, [pw_1]
    vpsraw       xm0, xm0, 1
    vpaddw       xm0, xm0, [pw_88]
    vpsraw       xm0, xm0, 4
    vpmaxsw      xm0, xm0, [pw_4]
    vpminsw      xm0, xm0, [pw_1019]
    vpsrldq      xm1, xm0, 2
    vpbroadcastw xm0, xm0
    vpbroadcastw xm1, xm1
    vinserti128  ymm0, ymm0, xm1, 1
    lea          lsize3q, [lsizeq * 3]
    vmovdqu      [outq           ], ymm0
    vmovdqu      [outq + lsizeq  ], ymm0
    vmovdqu      [outq + lsizeq*2], ymm0
    vmovdqu      [outq + lsize3q ], ymm0
    lea          outq, [outq + lsizeq * 4]
    vmovdqu      [outq           ], ymm0
    vmovdqu      [outq + lsizeq  ], ymm0
    vmovdqu      [outq + lsizeq*2], ymm0
    vmovdqu      [outq + lsize3q ], ymm0
    RET

INIT_YMM avx2
cglobal prores_dc_splat2h_12, 5, 6, 3, out, lsize, blk0, blk1, qmat, lsize3
    movzx        lsize3d, word [blk0q]
    vmovd        xm0, lsize3d
    movzx        lsize3d, word [blk1q]
    vpinsrw      xm0, xm0, lsize3d, 1
    mov          word [blk0q], 0
    mov          word [blk1q], 0
    vpbroadcastw xm1, [qmatq]
    vpmullw      xm0, xm0, xm1
    vpaddw       xm0, xm0, [pw_1]
    vpsraw       xm0, xm0, 1
    vpaddw       xm0, xm0, [pw_col_bias_12]
    vpmovsxwd    xm0, xm0
    vpmulld      xm0, xm0, [pd_w4_12]
    vpaddd       xm0, xm0, [pd_col_round12_w4]
    vpsrad       xm0, xm0, 17
    vpackssdw    xm0, xm0, xm0
    vpmaxsw      xm0, xm0, [pw_4]
    vpminsw      xm0, xm0, [pw_4091]
    vpsrldq      xm1, xm0, 2
    vpbroadcastw xm0, xm0
    vpbroadcastw xm1, xm1
    vinserti128  ymm0, ymm0, xm1, 1
    lea          lsize3q, [lsizeq * 3]
    vmovdqu      [outq           ], ymm0
    vmovdqu      [outq + lsizeq  ], ymm0
    vmovdqu      [outq + lsizeq*2], ymm0
    vmovdqu      [outq + lsize3q ], ymm0
    lea          outq, [outq + lsizeq * 4]
    vmovdqu      [outq           ], ymm0
    vmovdqu      [outq + lsizeq  ], ymm0
    vmovdqu      [outq + lsizeq*2], ymm0
    vmovdqu      [outq + lsize3q ], ymm0
    RET
%endif

%if HAVE_AVX2_EXTERNAL
%macro AB_TERMS_12_AVX2 1
    pmulld      m8, m0, [pd_w4_12]
%if %1
    paddd       m8, [pd_round_row12]
%endif
    pmulld      m9, m2, [pd_w2_12]
    paddd       m8, m9
    pmulld      m9, m4, [pd_w4_12]
    paddd       m8, m9
    pmulld      m9, m6, [pd_w6_12]
    paddd       m8, m9

    pmulld      m10, m0, [pd_w4_12]
%if %1
    paddd       m10, [pd_round_row12]
%endif
    pmulld      m9, m2, [pd_w6_12]
    paddd       m10, m9
    pmulld      m9, m4, [pd_w4_12]
    psubd       m10, m9
    pmulld      m9, m6, [pd_w2_12]
    psubd       m10, m9

    pmulld      m11, m0, [pd_w4_12]
%if %1
    paddd       m11, [pd_round_row12]
%endif
    pmulld      m9, m2, [pd_w6_12]
    psubd       m11, m9
    pmulld      m9, m4, [pd_w4_12]
    psubd       m11, m9
    pmulld      m9, m6, [pd_w2_12]
    paddd       m11, m9

    pmulld      m12, m0, [pd_w4_12]
%if %1
    paddd       m12, [pd_round_row12]
%endif
    pmulld      m9, m2, [pd_w2_12]
    psubd       m12, m9
    pmulld      m9, m4, [pd_w4_12]
    paddd       m12, m9
    pmulld      m9, m6, [pd_w6_12]
    psubd       m12, m9

    pmulld      m13, m1, [pd_w1_12]
    pmulld      m9,  m3, [pd_w3_12]
    paddd       m13, m9
    pmulld      m9,  m5, [pd_w5_12]
    paddd       m13, m9
    pmulld      m9,  m7, [pd_w7_12]
    paddd       m13, m9

    pmulld      m14, m1, [pd_w3_12]
    pmulld      m9,  m3, [pd_w7_12]
    psubd       m14, m9
    pmulld      m9,  m5, [pd_w1_12]
    psubd       m14, m9
    pmulld      m9,  m7, [pd_w5_12]
    psubd       m14, m9

    pmulld      m15, m1, [pd_w5_12]
    pmulld      m9,  m3, [pd_w1_12]
    psubd       m15, m9
    pmulld      m9,  m5, [pd_w7_12]
    paddd       m15, m9
    pmulld      m9,  m7, [pd_w3_12]
    paddd       m15, m9

    pmulld      m0, m1, [pd_w7_12]
    pmulld      m9, m3, [pd_w5_12]
    psubd       m0, m9
    pmulld      m9, m5, [pd_w3_12]
    paddd       m0, m9
    pmulld      m9, m7, [pd_w1_12]
    psubd       m0, m9
%endmacro

%macro COMBINE_PACK_ROW_REG_12 6
    paddd        m%4, %1, %2
    psrad        m%4, %3
    psubd        m%5, %1, %2
    psrad        m%5, %3
    vextracti128 xm%6, m%4, 1
    packssdw     xm%4, xm%6
    vextracti128 xm%6, m%5, 1
    packssdw     xm%5, xm%6
%endmacro

%macro COMBINE_PACK_CLIP_PUT_12 5
    paddd        m1, %1, %2
    psubd        m2, %1, %2
    psrad        m1, %3
    psrad        m2, %3
    vextracti128 xm3, m1, 0
    vextracti128 xm4, m1, 1
    packssdw     xm3, xm4
    pmaxsw       xm3, [pw_4]
    pminsw       xm3, [pw_4091]
    imul         r4, lsizeq, %4
    mova         [pixelsq+r4], xm3
    vextracti128 xm3, m2, 0
    vextracti128 xm4, m2, 1
    packssdw     xm3, xm4
    pmaxsw       xm3, [pw_4]
    pminsw       xm3, [pw_4091]
    imul         r4, lsizeq, %5
    mova         [pixelsq+r4], xm3
%endmacro

INIT_YMM avx2
cglobal prores_idct_put_12, 4, 5, 16, 32, pixels, lsize, block, qmat
    movu        xm0,[blockq+0*16]
    pmullw      xm0,[qmatq+0*16]
    movu        xm1,[blockq+1*16]
    pmullw      xm1,[qmatq+1*16]
    movu        xm2,[blockq+2*16]
    pmullw      xm2,[qmatq+2*16]
    movu        xm3,[blockq+3*16]
    pmullw      xm3,[qmatq+3*16]
    movu        xm4,[blockq+4*16]
    pmullw      xm4,[qmatq+4*16]
    movu        xm5,[blockq+5*16]
    pmullw      xm5,[qmatq+5*16]
    movu        xm6,[blockq+6*16]
    pmullw      xm6,[qmatq+6*16]
    movu        xm7,[blockq+7*16]
    pmullw      xm7,[qmatq+7*16]

    por         xm14, xm1, xm2
    por         xm14, xm14, xm3
    por         xm14, xm14, xm4
    por         xm14, xm14, xm5
    por         xm14, xm14, xm6
    por         xm14, xm14, xm7
    pxor        xm9, xm9
    pcmpeqw     xm14, xm9
    paddw       xm15, xm0, [pw_1]
    psraw       xm15, 1
    mova        [rsp+0], xm14
    mova        [rsp+16], xm15

    vpmovsxwd   m0, xm0
    vpmovsxwd   m1, xm1
    vpmovsxwd   m2, xm2
    vpmovsxwd   m3, xm3
    vpmovsxwd   m4, xm4
    vpmovsxwd   m5, xm5
    vpmovsxwd   m6, xm6
    vpmovsxwd   m7, xm7

    AB_TERMS_12_AVX2 1

    COMBINE_PACK_ROW_REG_12 m8, m13, 16, 9, 7, 3
    COMBINE_PACK_ROW_REG_12 m10,m14, 16, 1, 6, 3
    COMBINE_PACK_ROW_REG_12 m11,m15, 16, 2, 5, 3
    COMBINE_PACK_ROW_REG_12 m12,m0,  16, 3, 4, 0

    mova        xm8, [rsp+0]
    mova        xm10,[rsp+16]
    pand        xm10, xm8
    pandn       xm9, xm8, xm9
    por         xm9, xm10
    pandn       xm1, xm8, xm1
    por         xm1, xm10
    pandn       xm2, xm8, xm2
    por         xm2, xm10
    pandn       xm3, xm8, xm3
    por         xm3, xm10
    pandn       xm4, xm8, xm4
    por         xm4, xm10
    pandn       xm5, xm8, xm5
    por         xm5, xm10
    pandn       xm6, xm8, xm6
    por         xm6, xm10
    pandn       xm7, xm8, xm7
    por         xm7, xm10
    mova        xm0, xm9

    mova        [blockq+0*16], xm0
    mova        [blockq+1*16], xm1
    mova        [blockq+2*16], xm2
    mova        [blockq+3*16], xm3
    mova        [blockq+4*16], xm4
    mova        [blockq+5*16], xm5
    mova        [blockq+6*16], xm6
    mova        [blockq+7*16], xm7

    INIT_XMM avx
    mova        xm0,[blockq+0*16]
    mova        xm1,[blockq+1*16]
    mova        xm2,[blockq+2*16]
    mova        xm3,[blockq+3*16]
    mova        xm4,[blockq+4*16]
    mova        xm5,[blockq+5*16]
    mova        xm6,[blockq+6*16]
    mova        xm7,[blockq+7*16]
    TRANSPOSE8x8W 0,1,2,3,4,5,6,7,8
    mova        [blockq+0*16],xm0
    mova        [blockq+1*16],xm1
    mova        [blockq+2*16],xm2
    mova        [blockq+3*16],xm3
    mova        [blockq+4*16],xm4
    mova        [blockq+5*16],xm5
    mova        [blockq+6*16],xm6
    mova        [blockq+7*16],xm7
    INIT_YMM avx2

    movu        xm0,[blockq+0*16]
    paddw       xm0,[pw_col_bias_12]
    vpmovsxwd   m0, xm0
    paddd       m0, [pd_col_round12]
    movu        xm1,[blockq+1*16]
    vpmovsxwd   m1, xm1
    movu        xm2,[blockq+2*16]
    vpmovsxwd   m2, xm2
    movu        xm3,[blockq+3*16]
    vpmovsxwd   m3, xm3
    movu        xm4,[blockq+4*16]
    vpmovsxwd   m4, xm4
    movu        xm5,[blockq+5*16]
    vpmovsxwd   m5, xm5
    movu        xm6,[blockq+6*16]
    vpmovsxwd   m6, xm6
    movu        xm7,[blockq+7*16]
    vpmovsxwd   m7, xm7

    AB_TERMS_12_AVX2 0

    COMBINE_PACK_CLIP_PUT_12 m8, m13, 17, 0, 7
    COMBINE_PACK_CLIP_PUT_12 m10,m14, 17, 1, 6
    COMBINE_PACK_CLIP_PUT_12 m11,m15, 17, 2, 5
    COMBINE_PACK_CLIP_PUT_12 m12,m0,  17, 3, 4
    RET

;-----------------------------------------------------------------------------
; int ff_prores_decode_ac_dual{5,4}_avx2_bmi2(ProresAcDualState *st)
; Dual-stream interleaved AC decoder using 1-uop BMI2 shlx/shrx, L1d-resident
; 9-bit run + 10-bit level LUTs, XMM slev_a register, & per-block ac_mask.
;-----------------------------------------------------------------------------
%macro PRORES_AC_DUAL_FN 1 ; log2_blocks (4 or 5)
%assign BLOCK_MASK  (1 << %1) - 1
%assign MAX_COEFFS  64 << %1
INIT_XMM avx2, bmi2
cglobal prores_decode_ac_dual%1, 1, 15, 1, 96, t0, t1, t2, bba, bbb, ptra, ptrb, va, vb, posa, posb, rcba, lcba, rcbb, lcbb
    mov     [rsp + 0], t0q
    mov     t1q, [t0q + 8]
    mov     [rsp + 8], t1q             ; safe_a
    mov     t1q, [t0q + 24]
    mov     [rsp + 16], t1q            ; safe_b
    mov     t1q, [t0q + 72]
    mov     [rsp + 24], t1q            ; run_lut
    mov     t1q, [t0q + 80]
    mov     [rsp + 32], t1q            ; lev_lut
    mov     t1q, [t0q + 48]
    mov     [rsp + 40], t1q            ; out_a
    mov     t1q, [t0q + 56]
    mov     [rsp + 48], t1q            ; out_b
    mov     t1q, [t0q + 64]
    mov     [rsp + 56], t1q            ; scatter
    mov     t1q, [t0q + 88]
    mov     [rsp + 64], t1q            ; run_q_lut
    mov     t1q, [t0q + 96]
    mov     [rsp + 72], t1q            ; lev_q_lut
    mov     dword [rsp + 80], 0        ; ac_mask_a
    mov     dword [rsp + 84], 0        ; ac_mask_b

    mov     bbaq,  [t0q + 32]          ; bb_a
    mov     bbbq,  [t0q + 40]          ; bb_b
    mov     ptraq, [t0q + 0]           ; ptr_a
    mov     ptrbq, [t0q + 16]          ; ptr_b
    mov     vad,   [t0q + 104]         ; va
    mov     vbd,   [t0q + 108]         ; vb
    mov     posad, [t0q + 112]         ; pos_a
    mov     posbd, [t0q + 116]         ; pos_b
    mov     rcbad, [t0q + 120]         ; run_cb_a
    shl     rcbad, 9
    mov     lcbad, [t0q + 124]         ; lev_cb_a
    shl     lcbad, 10
    mov     rcbbd, [t0q + 128]         ; run_cb_b
    shl     rcbbd, 9
    mov     lcbbd, [t0q + 132]         ; lev_cb_b
    shl     lcbbd, 10

.loop:
    cmp     ptraq, [rsp + 8]
    jae     .done
    cmp     ptrbq, [rsp + 16]
    jae     .done

    cmp     vad, 19
    jb      .refill_a
.after_refill_a:
    cmp     vbd, 19
    jb      .refill_b
.after_refill_b:

    ; Parallel 9-bit run LUT lookups for stream A and B (L1d-resident 7 KB)
    mov     t0q, bbaq
    shr     t0q, 55
    mov     t2q, bbbq
    shr     t2q, 55
    mov     t1q, [rsp + 24]            ; run_lut
    add     t0q, rcbaq
    add     t2q, rcbbq
    movzx   t0d, word [t1q + t0q*2]
    movzx   t2d, word [t1q + t2q*2]

    test    t0d, t0d
    jz      .esc_run_a
    mov     t1d, t0d
    and     t1d, 0xF
    shlx    bbaq, bbaq, t1q
    sub     vad, t1d
    mov     rcbad, t0d
    and     rcbad, 0xF0
    shl     rcbad, 5                   ; next_run_cb_a << 9
    shr     t0d, 8
    add     posad, t0d
.after_run_a:

    test    t2d, t2d
    jz      .esc_run_b
    mov     t1d, t2d
    and     t1d, 0xF
    shlx    bbbq, bbbq, t1q
    sub     vbd, t1d
    mov     rcbbd, t2d
    and     rcbbd, 0xF0
    shl     rcbbd, 5                   ; next_run_cb_b << 9
    shr     t2d, 8
    add     posbd, t2d
.after_run_b:

    mov     t0d, posad
    or      t0d, posbd
    cmp     t0d, MAX_COEFFS
    jae     .error

    ; Parallel 10-bit fused level+sign LUT lookups for stream A and B
    mov     t0q, bbaq
    shr     t0q, 54
    mov     t2q, bbbq
    shr     t2q, 54
    mov     t1q, [rsp + 32]            ; lev_lut
    add     t0q, lcbaq
    add     t2q, lcbbq
    movzx   t0d, word [t1q + t0q*2]
    movzx   t2d, word [t1q + t2q*2]

    test    t0d, t0d
    jz      .esc_lev_a
    mov     t1d, t0d
    and     t1d, 0xF
    shlx    bbaq, bbaq, t1q
    sub     vad, t1d
    mov     lcbad, t0d
    and     lcbad, 0xF0
    shl     lcbad, 6                   ; next_lev_cb_a << 10
    shr     t0d, 8
    movsx   t0d, t0b
    vmovd   xm0, t0d                   ; slev_a (register, 0 STLF)
.after_lev_a:

    test    t2d, t2d
    jz      .esc_lev_b
    mov     t1d, t2d
    and     t1d, 0xF
    shlx    bbbq, bbbq, t1q
    sub     vbd, t1d
    mov     lcbbd, t2d
    and     lcbbd, 0xF0
    shl     lcbbd, 6                   ; next_lev_cb_b << 10
    shr     t2d, 8
    movsx   t2d, t2b                   ; slev_b in t2w
.do_stores:
    ; Store B & A via precomputed scatter table + track ac_mask_{a,b}
    mov     t1q, [rsp + 56]            ; scatter
    movzx   t0d, word [t1q + posbq*2]
    mov     t1q, [rsp + 48]            ; out_b
    mov     [t1q + t0q*2], t2w
    mov     t0d, 1
    shlx    t0d, t0d, posbd
    or      [rsp + 84], t0d

    mov     t1q, [rsp + 56]            ; scatter
    movzx   t0d, word [t1q + posaq*2]
    mov     t1q, [rsp + 40]            ; out_a
    vmovd   t2d, xm0                   ; slev_a
    mov     [t1q + t0q*2], t2w
    mov     t0d, 1
    shlx    t0d, t0d, posad
    or      [rsp + 80], t0d
    jmp     .loop

.refill_a:
    mov     t0q, [ptraq]
    bswap   t0q
    shr     t0q, 24
    mov     t1d, 24
    sub     t1d, vad
    shlx    t0q, t0q, t1q
    or      bbaq, t0q
    add     ptraq, 5
    add     vad, 40
    jmp     .after_refill_a

.refill_b:
    mov     t0q, [ptrbq]
    bswap   t0q
    shr     t0q, 24
    mov     t1d, 24
    sub     t1d, vbd
    shlx    t0q, t0q, t1q
    or      bbbq, t0q
    add     ptrbq, 5
    add     vbd, 40
    jmp     .after_refill_b

.esc_run_a:
    mov     [rsp + 88], t2d
    cmp     vad, 32
    jae     .esc_run_a_ok
    mov     t0d, [ptraq]
    bswap   t0d
    mov     t1d, 32
    sub     t1d, vad
    shlx    t0q, t0q, t1q
    or      bbaq, t0q
    add     ptraq, 4
    add     vad, 32
.esc_run_a_ok:
    mov     t0q, bbaq
    shr     t0q, 32
    or      t0d, 1
    bsr     t0d, t0d
    mov     t1d, rcbad
    shr     t1d, 4                     ; run_cb_a << 5
    add     t0d, t1d
    mov     t1q, [rsp + 64]            ; run_q_lut
    movzx   t0d, word [t1q + t0q*2]
    mov     t1d, t0d
    and     t1d, 0xFF
    test    t1d, t1d
    jz      .error
    mov     t2d, 64
    sub     t2d, t1d
    shrx    t2q, bbaq, t2q
    shlx    bbaq, bbaq, t1q
    sub     vad, t1d
    shr     t0d, 8
    movsx   t0d, t0b
    add     t0d, t2d                   ; run_val
    lea     posad, [posaq + t0q + 1]
    cmp     t0d, 15
    mov     t1d, 15
    cmova   t0d, t1d
    lea     t1q, [rel prores_run_cb_tbl]
    movzx   rcbad, word [t1q + t0q*2]
    cmp     vad, 10
    jae     .esc_run_a_ret
    mov     t0d, [ptraq]
    bswap   t0d
    mov     t1d, 32
    sub     t1d, vad
    shlx    t0q, t0q, t1q
    or      bbaq, t0q
    add     ptraq, 4
    add     vad, 32
.esc_run_a_ret:
    mov     t2d, [rsp + 88]
    jmp     .after_run_a

.esc_run_b:
    cmp     vbd, 32
    jae     .esc_run_b_ok
    mov     t0d, [ptrbq]
    bswap   t0d
    mov     t1d, 32
    sub     t1d, vbd
    shlx    t0q, t0q, t1q
    or      bbbq, t0q
    add     ptrbq, 4
    add     vbd, 32
.esc_run_b_ok:
    mov     t0q, bbbq
    shr     t0q, 32
    or      t0d, 1
    bsr     t0d, t0d
    mov     t1d, rcbbd
    shr     t1d, 4                     ; run_cb_b << 5
    add     t0d, t1d
    mov     t1q, [rsp + 64]            ; run_q_lut
    movzx   t0d, word [t1q + t0q*2]
    mov     t1d, t0d
    and     t1d, 0xFF
    test    t1d, t1d
    jz      .error
    mov     t2d, 64
    sub     t2d, t1d
    shrx    t2q, bbbq, t2q
    shlx    bbbq, bbbq, t1q
    sub     vbd, t1d
    shr     t0d, 8
    movsx   t0d, t0b
    add     t0d, t2d                   ; run_val
    lea     posbd, [posbq + t0q + 1]
    cmp     t0d, 15
    mov     t1d, 15
    cmova   t0d, t1d
    lea     t1q, [rel prores_run_cb_tbl]
    movzx   rcbbd, word [t1q + t0q*2]
    cmp     vbd, 10
    jae     .after_run_b
    mov     t0d, [ptrbq]
    bswap   t0d
    mov     t1d, 32
    sub     t1d, vbd
    shlx    t0q, t0q, t1q
    or      bbbq, t0q
    add     ptrbq, 4
    add     vbd, 32
    jmp     .after_run_b

.esc_lev_a:
    mov     [rsp + 88], t2d
    cmp     vad, 32
    jae     .esc_lev_a_ok
    mov     t0d, [ptraq]
    bswap   t0d
    mov     t1d, 32
    sub     t1d, vad
    shlx    t0q, t0q, t1q
    or      bbaq, t0q
    add     ptraq, 4
    add     vad, 32
.esc_lev_a_ok:
    mov     t0q, bbaq
    shr     t0q, 32
    or      t0d, 1
    bsr     t0d, t0d
    mov     t1d, lcbad
    shr     t1d, 5                     ; lev_cb_a << 5
    add     t0d, t1d
    mov     t1q, [rsp + 72]            ; lev_q_lut
    movzx   t0d, word [t1q + t0q*2]
    mov     t1d, t0d
    and     t1d, 0xFF
    test    t1d, t1d
    jz      .error
    mov     t2d, 63
    sub     t2d, t1d
    shrx    t2q, bbaq, t2q             ; raw = [cw | sign]
    inc     t1d
    shlx    bbaq, bbaq, t1q
    sub     vad, t1d
    shr     t0d, 8
    movsx   t0d, t0b                   ; bias + 1
    mov     t1d, t2d
    shr     t1d, 1
    add     t1d, t0d                   ; lev_val
    and     t2d, 1
    neg     t2d                        ; sign
    mov     t0d, t1d
    xor     t0d, t2d
    sub     t0d, t2d
    vmovd   xm0, t0d                   ; slev_a
    cmp     t1d, 9
    mov     t0d, 9
    cmova   t1d, t0d
    lea     t0q, [rel prores_lev_cb_tbl]
    movzx   lcbad, word [t0q + t1q*2]
    mov     t2d, [rsp + 88]
    jmp     .after_lev_a

.esc_lev_b:
    cmp     vbd, 32
    jae     .esc_lev_b_ok
    mov     t0d, [ptrbq]
    bswap   t0d
    mov     t1d, 32
    sub     t1d, vbd
    shlx    t0q, t0q, t1q
    or      bbbq, t0q
    add     ptrbq, 4
    add     vbd, 32
.esc_lev_b_ok:
    mov     t0q, bbbq
    shr     t0q, 32
    or      t0d, 1
    bsr     t0d, t0d
    mov     t1d, lcbbd
    shr     t1d, 5                     ; lev_cb_b << 5
    add     t0d, t1d
    mov     t1q, [rsp + 72]            ; lev_q_lut
    movzx   t0d, word [t1q + t0q*2]
    mov     t1d, t0d
    and     t1d, 0xFF
    test    t1d, t1d
    jz      .error
    mov     t2d, 63
    sub     t2d, t1d
    shrx    t2q, bbbq, t2q             ; raw = [cw | sign]
    inc     t1d
    shlx    bbbq, bbbq, t1q
    sub     vbd, t1d
    shr     t0d, 8
    movsx   t0d, t0b                   ; bias + 1
    mov     t1d, t2d
    shr     t1d, 1
    add     t1d, t0d                   ; lev_val
    and     t2d, 1
    neg     t2d                        ; sign
    mov     t0d, t1d
    xor     t0d, t2d
    sub     t0d, t2d                   ; slev_b
    cmp     t1d, 9
    mov     t2d, 9
    cmova   t1d, t2d
    lea     t2q, [rel prores_lev_cb_tbl]
    movzx   lcbbd, word [t2q + t1q*2]
    mov     t2d, t0d                   ; slev_b in t2w
    jmp     .do_stores

.done:
    mov     t0q, [rsp + 0]
    mov     [t0q + 0], ptraq
    mov     [t0q + 16], ptrbq
    mov     [t0q + 32], bbaq
    mov     [t0q + 40], bbbq
    mov     [t0q + 104], vad
    mov     [t0q + 108], vbd
    mov     [t0q + 112], posad
    mov     [t0q + 116], posbd
    shr     rcbad, 9
    shr     lcbad, 10
    shr     rcbbd, 9
    shr     lcbbd, 10
    mov     [t0q + 120], rcbad
    mov     [t0q + 124], lcbad
    mov     [t0q + 128], rcbbd
    mov     [t0q + 132], lcbbd
    mov     t1d, [rsp + 80]
    mov     t2d, [rsp + 84]
%if %1 == 4
    mov     posad, t1d
    shr     posad, 16
    or      t1d, posad
    and     t1d, 0xFFFF
    mov     posbd, t2d
    shr     posbd, 16
    or      t2d, posbd
    and     t2d, 0xFFFF
%endif
    mov     [t0q + 136], t1d
    mov     [t0q + 140], t2d
    xor     eax, eax
    RET

.error:
    mov     eax, -1
    RET
%endmacro

PRORES_AC_DUAL_FN 5
PRORES_AC_DUAL_FN 4

;-----------------------------------------------------------------------------
; int ff_prores_decode_dc_dual_avx2_bmi2(ProresDcDualState *st)
; Dual-stream interleaved BMI2 DC decoder (0 stack reloads, branchless delta)
;-----------------------------------------------------------------------------
INIT_XMM avx2, bmi2
cglobal prores_decode_dc_dual, 1, 15, 4, 48, t0, t1, t2, bba, bbb, ptra, ptrb, va, vb, dcba, dcbb, preva, prevb, signa, signb
    mov     [rsp + 0], t0q
    mov     t1q, [t0q + 8]
    mov     [rsp + 8], t1q             ; safe_a
    mov     t1q, [t0q + 24]
    mov     [rsp + 16], t1q            ; safe_b
    mov     t1d, [t0q + 112]
    mov     [rsp + 24], t1d            ; count
    vmovq   xm0, [t0q + 64]            ; dc_lut
    vmovq   xm1, [t0q + 72]            ; dc_q_lut
    vmovq   xm2, [t0q + 48]            ; out_a
    vmovq   xm3, [t0q + 56]            ; out_b

    mov     ptraq,  [t0q + 0]
    mov     ptrbq,  [t0q + 16]
    mov     bbaq,   [t0q + 32]
    mov     bbbq,   [t0q + 40]
    mov     vad,    [t0q + 80]
    mov     vbd,    [t0q + 84]
    mov     prevad, [t0q + 88]
    mov     prevbd, [t0q + 92]
    mov     signad, [t0q + 96]
    mov     signbd, [t0q + 100]
    mov     dcbad,  [t0q + 104]
    shl     dcbad,  8
    mov     dcbbd,  [t0q + 108]
    shl     dcbbd,  8

.loop:
    cmp     dword [rsp + 24], 0
    je      .done
    cmp     ptraq, [rsp + 8]
    jae     .done
    cmp     ptrbq, [rsp + 16]
    jae     .done

    cmp     vad, 8
    jb      .refill_a
.after_refill_a:
    cmp     vbd, 8
    jb      .refill_b
.after_refill_b:

    ; Parallel 8-bit DC LUT lookups for stream A and B
    mov     t0q, bbaq
    shr     t0q, 56
    mov     t2q, bbbq
    shr     t2q, 56
    vmovq   t1q, xm0                   ; dc_lut
    add     t0q, dcbaq
    add     t2q, dcbbq
    movzx   t0d, word [t1q + t0q*2]
    movzx   t2d, word [t1q + t2q*2]

    test    t0d, t0d
    jz      .esc_a
    mov     t1d, t0d
    and     t1d, 0xF
    shlx    bbaq, bbaq, t1q
    sub     vad, t1d
    mov     dcbad, t0d
    and     dcbad, 0xF0
    shl     dcbad, 4                   ; next_dc_cb_a << 8
    shr     t0d, 8                     ; code_a
.after_a:
    ; Branchless ProRes DC diff update for A
    mov     t1d, t0d
    and     t1d, 1
    neg     t1d
    xor     signad, t1d
    xor     t1d, t1d
    test    t0d, t0d
    cmovz   signad, t1d
    lea     t1d, [t0q + 1]
    shr     t1d, 1
    xor     t1d, signad
    sub     t1d, signad
    add     prevad, t1d
    vmovq   t1q, xm2
    mov     [t1q], prevaw
    add     t1q, 128
    vmovq   xm2, t1q

    test    t2d, t2d
    jz      .esc_b
    mov     t1d, t2d
    and     t1d, 0xF
    shlx    bbbq, bbbq, t1q
    sub     vbd, t1d
    mov     dcbbd, t2d
    and     dcbbd, 0xF0
    shl     dcbbd, 4                   ; next_dc_cb_b << 8
    shr     t2d, 8                     ; code_b
.after_b:
    ; Branchless ProRes DC diff update for B
    mov     t1d, t2d
    and     t1d, 1
    neg     t1d
    xor     signbd, t1d
    xor     t1d, t1d
    test    t2d, t2d
    cmovz   signbd, t1d
    lea     t1d, [t2q + 1]
    shr     t1d, 1
    xor     t1d, signbd
    sub     t1d, signbd
    add     prevbd, t1d
    vmovq   t1q, xm3
    mov     [t1q], prevbw
    add     t1q, 128
    vmovq   xm3, t1q

    dec     dword [rsp + 24]
    jmp     .loop

.refill_a:
    mov     t0q, [ptraq]
    bswap   t0q
    shr     t0q, 24
    mov     t1d, 24
    sub     t1d, vad
    shlx    t0q, t0q, t1q
    or      bbaq, t0q
    add     ptraq, 5
    add     vad, 40
    jmp     .after_refill_a

.refill_b:
    mov     t0q, [ptrbq]
    bswap   t0q
    shr     t0q, 24
    mov     t1d, 24
    sub     t1d, vbd
    shlx    t0q, t0q, t1q
    or      bbbq, t0q
    add     ptrbq, 5
    add     vbd, 40
    jmp     .after_refill_b

.esc_a:
    mov     [rsp + 32], t2d
    cmp     vad, 32
    jae     .esc_a_ok
    mov     t0d, [ptraq]
    bswap   t0d
    mov     t1d, 32
    sub     t1d, vad
    shlx    t0q, t0q, t1q
    or      bbaq, t0q
    add     ptraq, 4
    add     vad, 32
.esc_a_ok:
    mov     t0q, bbaq
    shr     t0q, 32
    or      t0d, 1
    bsr     t0d, t0d
    mov     t1d, dcbad
    shr     t1d, 3                     ; dc_cb_a << 5
    add     t0d, t1d
    vmovq   t1q, xm1                   ; dc_q_lut
    movzx   t0d, word [t1q + t0q*2]
    mov     t1d, t0d
    and     t1d, 0xFF
    test    t1d, t1d
    jz      .error
    mov     t2d, 64
    sub     t2d, t1d
    shrx    t2q, bbaq, t2q
    shlx    bbaq, bbaq, t1q
    sub     vad, t1d
    shr     t0d, 8
    movsx   t0d, t0b
    add     t0d, t2d                   ; code_a
    mov     t2d, t0d
    cmp     t2d, 6
    mov     t1d, 6
    cmova   t2d, t1d
    lea     t1q, [rel prores_dc_cb_tbl]
    movzx   dcbad, word [t1q + t2q*2]
    mov     t2d, [rsp + 32]
    jmp     .after_a

.esc_b:
    cmp     vbd, 32
    jae     .esc_b_ok
    mov     t0d, [ptrbq]
    bswap   t0d
    mov     t1d, 32
    sub     t1d, vbd
    shlx    t0q, t0q, t1q
    or      bbbq, t0q
    add     ptrbq, 4
    add     vbd, 32
.esc_b_ok:
    mov     t0q, bbbq
    shr     t0q, 32
    or      t0d, 1
    bsr     t0d, t0d
    mov     t1d, dcbbd
    shr     t1d, 3                     ; dc_cb_b << 5
    add     t0d, t1d
    vmovq   t1q, xm1                   ; dc_q_lut
    movzx   t0d, word [t1q + t0q*2]
    mov     t1d, t0d
    and     t1d, 0xFF
    test    t1d, t1d
    jz      .error
    mov     t2d, 64
    sub     t2d, t1d
    shrx    t2q, bbbq, t2q
    shlx    bbbq, bbbq, t1q
    sub     vbd, t1d
    shr     t0d, 8
    movsx   t0d, t0b
    add     t2d, t0d                   ; code_b
    mov     t0d, t2d
    cmp     t0d, 6
    mov     t1d, 6
    cmova   t0d, t1d
    lea     t1q, [rel prores_dc_cb_tbl]
    movzx   dcbbd, word [t1q + t0q*2]
    jmp     .after_b

.done:
    mov     t0q, [rsp + 0]
    mov     [t0q + 0], ptraq
    mov     [t0q + 16], ptrbq
    mov     [t0q + 32], bbaq
    mov     [t0q + 40], bbbq
    vmovq   [t0q + 48], xm2
    vmovq   [t0q + 56], xm3
    mov     [t0q + 80], vad
    mov     [t0q + 84], vbd
    mov     [t0q + 88], prevad
    mov     [t0q + 92], prevbd
    mov     [t0q + 96], signad
    mov     [t0q + 100], signbd
    shr     dcbad, 8
    shr     dcbbd, 8
    mov     [t0q + 104], dcbad
    mov     [t0q + 108], dcbbd
    mov     t1d, [rsp + 24]
    mov     [t0q + 112], t1d
    xor     eax, eax
    RET

.error:
    mov     eax, -1
    RET

;-----------------------------------------------------------------------------
; int ff_prores_decode_ac_single{5,4}_avx2_bmi2(ProresAcSingleState *st)
; Zero-spill 15-GPR BMI2 single-stream AC decoder with 64B zero-padded stack
; tail buffer so the final <=18 bytes run at full LUT + BMI2 speed (bit-exact).
;-----------------------------------------------------------------------------
%macro PRORES_AC_SINGLE_FN 1 ; log2_blocks (4 or 5)
%assign MAX_COEFFS  64 << %1
INIT_XMM avx2, bmi2
cglobal prores_decode_ac_single%1, 1, 15, 1, 112, t0, t1, t2, bb, ptr, safe, v, pos, rcb, lcb, acmask, runlut, levlut, out, scat
    mov     [rsp + 64], t0q            ; saved st
    mov     t1q, [t0q + 32]
    mov     [rsp + 72], t1q            ; run_q_lut
    mov     t1q, [t0q + 40]
    mov     [rsp + 80], t1q            ; lev_q_lut
    mov     ptrq, [t0q + 0]            ; buf
    mov     [rsp + 88], ptrq           ; saved buf
    mov     scatq,   [t0q + 8]         ; scatter
    mov     runlutq, [t0q + 16]        ; run_lut
    mov     levlutq, [t0q + 24]        ; lev_lut
    mov     outq,    [t0q + 48]        ; out
    mov     safed,   [t0q + 56]        ; buf_size
    mov     [rsp + 96], safed          ; saved buf_size
    mov     t1d,     [t0q + 60]        ; bit_idx
    mov     posd,    [t0q + 64]        ; pos
    mov     rcbd,    [t0q + 68]        ; run_cb
    shl     rcbd,    9
    mov     lcbd,    [t0q + 72]        ; lev_cb
    shl     lcbd,    10
    mov     acmaskd, [t0q + 76]        ; ac_mask

    mov     t0d, t1d                   ; bit_idx
    mov     t2d, t1d
    shr     t2d, 3                     ; byte_idx
    lea     vd, [t2q + 18]
    cmp     vd, safed
    jae     .enter_tail

    lea     safeq, [ptrq + safeq - 10] ; safe_ptr = buf + buf_size - 10
    add     ptrq, t2q                  ; pa = buf + byte_idx
    mov     bbq, [ptrq]
    bswap   bbq
    and     t1d, 7                     ; bit_off
    shlx    bbq, bbq, t1q
    add     ptrq, 8
    mov     vd, 64
    sub     vd, t1d

.fast_loop:
    cmp     ptrq, safeq
    jae     .fast_to_tail

    cmp     vd, 19
    jb      .fast_refill
.after_fast_refill:

    mov     t0q, bbq
    shr     t0q, 55
    add     t0q, rcbq
    movzx   t0d, word [runlutq + t0q*2]
    test    t0d, t0d
    jz      .fast_esc_run
    mov     t1d, t0d
    and     t1d, 0xF
    shlx    bbq, bbq, t1q
    sub     vd, t1d
    mov     rcbd, t0d
    and     rcbd, 0xF0
    shl     rcbd, 5
    shr     t0d, 8
    add     posd, t0d
.after_fast_run:
    cmp     posd, MAX_COEFFS
    jae     .error

    mov     t0q, bbq
    shr     t0q, 54
    add     t0q, lcbq
    movzx   t0d, word [levlutq + t0q*2]
    test    t0d, t0d
    jz      .fast_esc_lev
    mov     t1d, t0d
    and     t1d, 0xF
    shlx    bbq, bbq, t1q
    sub     vd, t1d
    mov     lcbd, t0d
    and     lcbd, 0xF0
    shl     lcbd, 6
    shr     t0d, 8
    movsx   t0d, t0b
.fast_store:
    movzx   t1d, word [scatq + posq*2]
    mov     [outq + t1q*2], t0w
    bts     acmaskd, posd
    jmp     .fast_loop

.fast_refill:
    mov     t0q, [ptrq]
    bswap   t0q
    shr     t0q, 24
    mov     t1d, 24
    sub     t1d, vd
    shlx    t0q, t0q, t1q
    or      bbq, t0q
    add     ptrq, 5
    add     vd, 40
    jmp     .after_fast_refill

.fast_esc_run:
    cmp     vd, 32
    jae     .fast_esc_run_ok
    mov     t0d, [ptrq]
    bswap   t0d
    mov     t1d, 32
    sub     t1d, vd
    shlx    t0q, t0q, t1q
    or      bbq, t0q
    add     ptrq, 4
    add     vd, 32
.fast_esc_run_ok:
    mov     t0q, bbq
    shr     t0q, 32
    or      t0d, 1
    bsr     t0d, t0d
    mov     t1d, rcbd
    shr     t1d, 4
    add     t0d, t1d
    mov     t1q, [rsp + 72]            ; run_q_lut
    movzx   t0d, word [t1q + t0q*2]
    mov     t1d, t0d
    and     t1d, 0xFF
    test    t1d, t1d
    jz      .error
    mov     t2d, 64
    sub     t2d, t1d
    shrx    t2q, bbq, t2q
    shlx    bbq, bbq, t1q
    sub     vd, t1d
    shr     t0d, 8
    movsx   t0d, t0b
    add     t0d, t2d
    lea     posd, [posq + t0q + 1]
    cmp     t0d, 15
    mov     t1d, 15
    cmova   t0d, t1d
    lea     t1q, [rel prores_run_cb_tbl]
    movzx   rcbd, word [t1q + t0q*2]
    cmp     vd, 10
    jae     .after_fast_run
    mov     t0d, [ptrq]
    bswap   t0d
    mov     t1d, 32
    sub     t1d, vd
    shlx    t0q, t0q, t1q
    or      bbq, t0q
    add     ptrq, 4
    add     vd, 32
    jmp     .after_fast_run

.fast_esc_lev:
    cmp     vd, 32
    jae     .fast_esc_lev_ok
    mov     t0d, [ptrq]
    bswap   t0d
    mov     t1d, 32
    sub     t1d, vd
    shlx    t0q, t0q, t1q
    or      bbq, t0q
    add     ptrq, 4
    add     vd, 32
.fast_esc_lev_ok:
    mov     t0q, bbq
    shr     t0q, 32
    or      t0d, 1
    bsr     t0d, t0d
    mov     t1d, lcbd
    shr     t1d, 5
    add     t0d, t1d
    mov     t1q, [rsp + 80]            ; lev_q_lut
    movzx   t0d, word [t1q + t0q*2]
    mov     t1d, t0d
    and     t1d, 0xFF
    test    t1d, t1d
    jz      .error
    mov     t2d, 63
    sub     t2d, t1d
    shrx    t2q, bbq, t2q
    inc     t1d
    shlx    bbq, bbq, t1q
    sub     vd, t1d
    shr     t0d, 8
    movsx   t0d, t0b
    mov     t1d, t2d
    shr     t1d, 1
    add     t1d, t0d
    and     t2d, 1
    neg     t2d
    mov     t0d, t1d
    xor     t0d, t2d
    sub     t0d, t2d
    cmp     t1d, 9
    mov     t2d, 9
    cmova   t1d, t2d
    lea     t2q, [rel prores_lev_cb_tbl]
    movzx   lcbd, word [t2q + t1q*2]
    jmp     .fast_store

.fast_to_tail:
    sub     ptrq, [rsp + 88]
    shl     ptrq, 3
    sub     ptrq, vq
    mov     t0d, ptrd

.enter_tail:
    mov     safed, [rsp + 96]          ; buf_size
    mov     t2d, safed
    shl     safed, 3                   ; total_bits
    sub     safed, t0d                 ; safed = left_bits (signed!)
    jle     .done

    mov     t1d, t0d
    shr     t1d, 3                     ; byte_idx
    sub     t2d, t1d                   ; rem_bytes (1..18)
    add     t1q, [rsp + 88]            ; src = buf + byte_idx
    and     t0d, 7                     ; bit_off (0..7)

    cmp     t2d, 8
    ja      .tail_gt8                  ; 9..18 bytes -> direct bbq + aligned tail_buf
    je      .tail_eq8

    ; Zero-stack fast path for rem_bytes = 1..7 (0 stack writes, 0 STLF)
    cmp     t2d, 4
    jae     .tail_4to7
    movzx   bbq, byte [t1q]
    shl     bbq, 56
    cmp     t2d, 1
    je      .tail_short_ready
    movzx   ptrq, byte [t1q + 1]
    shl     ptrq, 48
    or      bbq, ptrq
    cmp     t2d, 2
    je      .tail_short_ready
    movzx   ptrq, byte [t1q + 2]
    shl     ptrq, 40
    or      bbq, ptrq
    jmp     .tail_short_ready
.tail_4to7:
    mov     bbd, [t1q]
    bswap   bbd
    shl     bbq, 32
    mov     ptrd, [t1q + t2q - 4]
    bswap   ptrd
    mov     t1d, 8
    sub     t1d, t2d
    shl     t1d, 3                     ; (8 - rem_bytes) * 8
    shlx    ptrq, ptrq, t1q
    or      bbq, ptrq
    jmp     .tail_short_ready
.tail_eq8:
    mov     bbq, [t1q]
    bswap   bbq
.tail_short_ready:
    shlx    bbq, bbq, t0q
    mov     vd, 64
    sub     vd, t0d
    lea     ptrq, [rel prores_zero_pad]
    jmp     .tail_loop

.tail_gt8:
    ; Load first 8 bytes directly into bbq (never reloads from stack -> 0 STLF!)
    mov     bbq, [t1q]
    bswap   bbq
    shlx    bbq, bbq, t0q
    mov     vd, 64
    sub     vd, t0d

    ; Copy remaining 1..10 bytes from [t1q+8 ..] into zeroed [rsp+0..47]
    pxor    xm0, xm0
    movu    [rsp + 0],  xm0
    movu    [rsp + 16], xm0
    movu    [rsp + 32], xm0
    add     t1q, 8
    sub     t2d, 8                     ; rem_tail (1..10)
    cmp     t2d, 8
    jae     .copy_t_ge8
    cmp     t2d, 4
    jae     .copy_t_4to7
    ; 1..3 bytes: pack into one 32-bit store to [rsp] (0 STLF on 4B refill)
    movzx   ptrd, byte [t1q]
    cmp     t2d, 1
    je      .copy_t_st4
    movzx   t0d, byte [t1q + 1]
    shl     t0d, 8
    or      ptrd, t0d
    cmp     t2d, 2
    je      .copy_t_st4
    movzx   t0d, byte [t1q + 2]
    shl     t0d, 16
    or      ptrd, t0d
.copy_t_st4:
    mov     [rsp], ptrd
    lea     ptrq, [rsp]
    jmp     .tail_loop
.copy_t_4to7:
    mov     ptrd, [t1q]
    mov     [rsp], ptrd
    cmp     t2d, 4
    je      .copy_t_done
    movzx   ptrd, byte [t1q + 4]
    cmp     t2d, 5
    je      .copy_t_st4b
    movzx   t0d, byte [t1q + 5]
    shl     t0d, 8
    or      ptrd, t0d
    cmp     t2d, 6
    je      .copy_t_st4b
    movzx   t0d, byte [t1q + 6]
    shl     t0d, 16
    or      ptrd, t0d
.copy_t_st4b:
    mov     [rsp + 4], ptrd
    lea     ptrq, [rsp]
    jmp     .tail_loop
.copy_t_ge8:
    mov     ptrq, [t1q]
    mov     [rsp], ptrq
    cmp     t2d, 8
    je      .copy_t_done
    movzx   ptrd, byte [t1q + 8]
    cmp     t2d, 9
    je      .copy_t_st8b
    movzx   t0d, byte [t1q + 9]
    shl     t0d, 8
    or      ptrd, t0d
.copy_t_st8b:
    mov     [rsp + 8], ptrd
.copy_t_done:
    lea     ptrq, [rsp]

.tail_loop:
    test    safed, safed
    jle     .done

    cmp     vd, 32
    jae     .tail_v_ok
    mov     t0d, [ptrq]
    bswap   t0d
    mov     t1d, 32
    sub     t1d, vd
    shlx    t0q, t0q, t1q
    or      bbq, t0q
    add     ptrq, 4
    add     vd, 32
.tail_v_ok:
    cmp     safed, 32
    jge     .tail_run
    test    bbq, bbq
    jz      .done

.tail_run:
    mov     t0q, bbq
    shr     t0q, 55
    add     t0q, rcbq
    movzx   t0d, word [runlutq + t0q*2]
    test    t0d, t0d
    jz      .tail_esc_run
    mov     t1d, t0d
    and     t1d, 0xF
    shlx    bbq, bbq, t1q
    sub     vd, t1d
    sub     safed, t1d
    mov     rcbd, t0d
    and     rcbd, 0xF0
    shl     rcbd, 5
    shr     t0d, 8
    add     posd, t0d
.after_tail_run:
    cmp     posd, MAX_COEFFS
    jae     .error

    mov     t0q, bbq
    shr     t0q, 54
    add     t0q, lcbq
    movzx   t0d, word [levlutq + t0q*2]
    test    t0d, t0d
    jz      .tail_esc_lev
    mov     t1d, t0d
    and     t1d, 0xF
    shlx    bbq, bbq, t1q
    sub     vd, t1d
    sub     safed, t1d
    mov     lcbd, t0d
    and     lcbd, 0xF0
    shl     lcbd, 6
    shr     t0d, 8
    movsx   t0d, t0b
.tail_store:
    movzx   t1d, word [scatq + posq*2]
    mov     [outq + t1q*2], t0w
    bts     acmaskd, posd
    jmp     .tail_loop

.tail_esc_run:
    mov     t0q, bbq
    shr     t0q, 32
    or      t0d, 1
    bsr     t0d, t0d
    mov     t1d, rcbd
    shr     t1d, 4
    add     t0d, t1d
    mov     t1q, [rsp + 72]            ; run_q_lut
    movzx   t0d, word [t1q + t0q*2]
    mov     t1d, t0d
    and     t1d, 0xFF
    test    t1d, t1d
    jz      .error
    mov     t2d, 64
    sub     t2d, t1d
    shrx    t2q, bbq, t2q
    shlx    bbq, bbq, t1q
    sub     vd, t1d
    sub     safed, t1d
    shr     t0d, 8
    movsx   t0d, t0b
    add     t0d, t2d
    lea     posd, [posq + t0q + 1]
    cmp     t0d, 15
    mov     t1d, 15
    cmova   t0d, t1d
    lea     t1q, [rel prores_run_cb_tbl]
    movzx   rcbd, word [t1q + t0q*2]
    cmp     vd, 10
    jae     .after_tail_run
    mov     t0d, [ptrq]
    bswap   t0d
    mov     t1d, 32
    sub     t1d, vd
    shlx    t0q, t0q, t1q
    or      bbq, t0q
    add     ptrq, 4
    add     vd, 32
    jmp     .after_tail_run

.tail_esc_lev:
    cmp     vd, 32
    jae     .tail_esc_lev_ok
    mov     t0d, [ptrq]
    bswap   t0d
    mov     t1d, 32
    sub     t1d, vd
    shlx    t0q, t0q, t1q
    or      bbq, t0q
    add     ptrq, 4
    add     vd, 32
.tail_esc_lev_ok:
    mov     t0q, bbq
    shr     t0q, 32
    or      t0d, 1
    bsr     t0d, t0d
    mov     t1d, lcbd
    shr     t1d, 5
    add     t0d, t1d
    mov     t1q, [rsp + 80]            ; lev_q_lut
    movzx   t0d, word [t1q + t0q*2]
    mov     t1d, t0d
    and     t1d, 0xFF
    test    t1d, t1d
    jz      .error
    mov     t2d, 63
    sub     t2d, t1d
    shrx    t2q, bbq, t2q
    inc     t1d
    shlx    bbq, bbq, t1q
    sub     vd, t1d
    sub     safed, t1d
    shr     t0d, 8
    movsx   t0d, t0b
    mov     t1d, t2d
    shr     t1d, 1
    add     t1d, t0d
    and     t2d, 1
    neg     t2d
    mov     t0d, t1d
    xor     t0d, t2d
    sub     t0d, t2d
    cmp     t1d, 9
    mov     t2d, 9
    cmova   t1d, t2d
    lea     t2q, [rel prores_lev_cb_tbl]
    movzx   lcbd, word [t2q + t1q*2]
    jmp     .tail_store

.done:
    mov     t0q, [rsp + 64]
%if %1 == 4
    mov     t1d, acmaskd
    shr     t1d, 16
    or      acmaskd, t1d
    and     acmaskd, 0xFFFF
%endif
    mov     [t0q + 76], acmaskd
    xor     eax, eax
    RET

.error:
    mov     eax, -1
    RET
%endmacro

PRORES_AC_SINGLE_FN 5
PRORES_AC_SINGLE_FN 4

;-----------------------------------------------------------------------------
; ProRes RAW 16-bit Bayer IDCT + 8-point linearization curve (AVX2)
; Bit-exact to C prores_idct_put_bayer_12_c for all int32_t block inputs,
; int16_t qmat, and uint16_t lin_curve[8].
;-----------------------------------------------------------------------------
%macro TRANSPOSE8x8W_XMM 0
    vpunpcklwd  xm8,  xm0,  xm1
    vpunpckhwd  xm9,  xm0,  xm1
    vpunpcklwd  xm10, xm2,  xm3
    vpunpckhwd  xm11, xm2,  xm3
    vpunpcklwd  xm0,  xm4,  xm5
    vpunpckhwd  xm1,  xm4,  xm5
    vpunpcklwd  xm2,  xm6,  xm7
    vpunpckhwd  xm3,  xm6,  xm7

    vpunpckldq  xm4,  xm8,  xm10
    vpunpckhdq  xm5,  xm8,  xm10
    vpunpckldq  xm6,  xm9,  xm11
    vpunpckhdq  xm7,  xm9,  xm11
    vpunpckldq  xm8,  xm0,  xm2
    vpunpckhdq  xm9,  xm0,  xm2
    vpunpckldq  xm10, xm1,  xm3
    vpunpckhdq  xm11, xm1,  xm3

    vpunpcklqdq xm0,  xm4,  xm8
    vpunpckhqdq xm1,  xm4,  xm8
    vpunpcklqdq xm2,  xm5,  xm9
    vpunpckhqdq xm3,  xm5,  xm9
    vpunpcklqdq xm4,  xm6,  xm10
    vpunpckhqdq xm5,  xm6,  xm10
    vpunpcklqdq xm6,  xm7,  xm11
    vpunpckhqdq xm7,  xm7,  xm11
%endmacro

%macro TRANSPOSE8x8W_YMM2 0
    vpunpcklwd  m8,  m0,  m1
    vpunpckhwd  m9,  m0,  m1
    vpunpcklwd  m10, m2,  m3
    vpunpckhwd  m11, m2,  m3
    vpunpcklwd  m0,  m4,  m5
    vpunpckhwd  m1,  m4,  m5
    vpunpcklwd  m2,  m6,  m7
    vpunpckhwd  m3,  m6,  m7

    vpunpckldq  m4,  m8,  m10
    vpunpckhdq  m5,  m8,  m10
    vpunpckldq  m6,  m9,  m11
    vpunpckhdq  m7,  m9,  m11
    vpunpckldq  m8,  m0,  m2
    vpunpckhdq  m9,  m0,  m2
    vpunpckldq  m10, m1,  m3
    vpunpckhdq  m11, m1,  m3

    vpunpcklqdq m0,  m4,  m8
    vpunpckhqdq m1,  m4,  m8
    vpunpcklqdq m2,  m5,  m9
    vpunpckhqdq m3,  m5,  m9
    vpunpcklqdq m4,  m6,  m10
    vpunpckhqdq m5,  m6,  m10
    vpunpcklqdq m6,  m7,  m11
    vpunpckhqdq m7,  m7,  m11
%endmacro

; Row + int32 transpose + Column pass starting from transposed int16 cols xm0..xm7
%macro PRORES_BAYER_IDCT_FROM_XMM 0
    ; Pack column pairs (0,4), (2,6), (1,3), (5,7) into YMM for 8-row parallel pmaddwd
    vpunpcklwd   xm8,  xm0, xm4
    vpunpckhwd   xm12, xm0, xm4
    vinserti128  m8,   m8,  xm12, 1
    vpunpcklwd   xm9,  xm2, xm6
    vpunpckhwd   xm12, xm2, xm6
    vinserti128  m9,   m9,  xm12, 1
    vpunpcklwd   xm10, xm1, xm3
    vpunpckhwd   xm12, xm1, xm3
    vinserti128  m10,  m10, xm12, 1
    vpunpcklwd   xm11, xm5, xm7
    vpunpckhwd   xm12, xm5, xm7
    vinserti128  m11,  m11, xm12, 1

    ; Row pass even terms (a0..a3 in m0..m3)
    vpmaddwd     m12, m8,  [w4_plus_w4_10]
    vpmaddwd     m13, m8,  [w4_min_w4_10]
    vpaddd       m12, m12, [pd_4096]
    vpaddd       m13, m13, [pd_4096]
    vpmaddwd     m14, m9,  [w2_plus_w6_10]
    vpmaddwd     m15, m9,  [w6_min_w2_10]
    vpaddd       m0,  m12, m14
    vpsubd       m3,  m12, m14
    vpaddd       m1,  m13, m15
    vpsubd       m2,  m13, m15

    ; Row pass odd terms (b0..b3 in m4..m7)
    vpmaddwd     m4,  m10, [w1_plus_w3_256]
    vpmaddwd     m12, m11, [w5_plus_w7_256]
    vpaddd       m4,  m4,  m12
    vpmaddwd     m5,  m10, [w3_min_w7_256]
    vpmaddwd     m13, m11, [w1_plus_w5_256]
    vpsubd       m5,  m5,  m13
    vpmaddwd     m6,  m10, [w5_min_w1_256]
    vpmaddwd     m14, m11, [w7_plus_w3_256]
    vpaddd       m6,  m6,  m14
    vpmaddwd     m7,  m10, [w7_min_w5_256]
    vpmaddwd     m15, m11, [w3_min_w1_256]
    vpaddd       m7,  m7,  m15

    ; Row butterfly + >> 13 into m8..m15 (columns 0..7 across rows 0..7)
    vpaddd       m8,  m0,  m4
    vpsubd       m15, m0,  m4
    vpsrad       m8,  m8,  13
    vpsrad       m15, m15, 13
    vpaddd       m9,  m1,  m5
    vpsubd       m14, m1,  m5
    vpsrad       m9,  m9,  13
    vpsrad       m14, m14, 13
    vpaddd       m10, m2,  m6
    vpsubd       m13, m2,  m6
    vpsrad       m10, m10, 13
    vpsrad       m13, m13, 13
    vpaddd       m11, m3,  m7
    vpsubd       m12, m3,  m7
    vpsrad       m11, m11, 13
    vpsrad       m12, m12, 13

    ; 8x8 int32 transpose m8..m15 -> m0..m7 (rows 0..7 across cols 0..7)
    vpunpckldq   m0,  m8,  m9
    vpunpckhdq   m1,  m8,  m9
    vpunpckldq   m2,  m10, m11
    vpunpckhdq   m3,  m10, m11
    vpunpckldq   m4,  m12, m13
    vpunpckhdq   m5,  m12, m13
    vpunpckldq   m6,  m14, m15
    vpunpckhdq   m7,  m14, m15

    vpunpcklqdq  m8,  m0,  m2
    vpunpckhqdq  m9,  m0,  m2
    vpunpcklqdq  m10, m1,  m3
    vpunpckhqdq  m11, m1,  m3
    vpunpcklqdq  m12, m4,  m6
    vpunpckhqdq  m13, m4,  m6
    vpunpcklqdq  m14, m5,  m7
    vpunpckhqdq  m15, m5,  m7

    vperm2i128   m0,  m8,  m12, 0x20
    vperm2i128   m1,  m9,  m13, 0x20
    vperm2i128   m2,  m10, m14, 0x20
    vperm2i128   m3,  m11, m15, 0x20
    vperm2i128   m4,  m8,  m12, 0x31
    vperm2i128   m5,  m9,  m13, 0x31
    vperm2i128   m6,  m10, m14, 0x31
    vperm2i128   m7,  m11, m15, 0x31

    ; Column pass even terms (a0..a3 in m8..m11)
    vpaddd       m8,  m0,  [pd_1_256]
    vpslld       m8,  m8,  14
    vpslld       m9,  m4,  14
    vpaddd       m12, m8,  m9
    vpsubd       m13, m8,  m9
    vpmulld      m14, m2,  [pd_w2_16]
    vpmulld      m15, m6,  [pd_w6_16]
    vpaddd       m14, m14, m15
    vpmulld      m15, m2,  [pd_w6_16]
    vpmulld      m0,  m6,  [pd_w2_16]
    vpsubd       m15, m15, m0
    vpaddd       m8,  m12, m14
    vpsubd       m11, m12, m14
    vpaddd       m9,  m13, m15
    vpsubd       m10, m13, m15

    ; Column pass odd terms (b0..b3 in m12..m15, m0/m2/m4/m6 scratch)
    vpmulld      m12, m1,  [pd_w1_16]
    vpmulld      m13, m1,  [pd_w3_16]
    vpmulld      m14, m1,  [pd_w5_16]
    vpmulld      m15, m1,  [pd_w7_16]

    vpmulld      m0,  m3,  [pd_w3_16]
    vpmulld      m2,  m3,  [pd_w7_16]
    vpmulld      m4,  m3,  [pd_w1_16]
    vpmulld      m6,  m3,  [pd_w5_16]
    vpaddd       m12, m12, m0
    vpsubd       m13, m13, m2
    vpsubd       m14, m14, m4
    vpsubd       m15, m15, m6

    vpmulld      m0,  m5,  [pd_w5_16]
    vpmulld      m2,  m5,  [pd_w1_16]
    vpmulld      m4,  m5,  [pd_w7_16]
    vpmulld      m6,  m5,  [pd_w3_16]
    vpaddd       m12, m12, m0
    vpsubd       m13, m13, m2
    vpaddd       m14, m14, m4
    vpaddd       m15, m15, m6

    vpmulld      m0,  m7,  [pd_w7_16]
    vpmulld      m2,  m7,  [pd_w5_16]
    vpmulld      m4,  m7,  [pd_w3_16]
    vpmulld      m6,  m7,  [pd_w1_16]
    vpaddd       m12, m12, m0
    vpsubd       m13, m13, m2
    vpaddd       m14, m14, m4
    vpsubd       m15, m15, m6

    ; Final butterfly + >> 15 into m0..m7
    vpaddd       m0,  m8,  m12
    vpsubd       m7,  m8,  m12
    vpsrad       m0,  m0,  15
    vpsrad       m7,  m7,  15
    vpaddd       m1,  m9,  m13
    vpsubd       m6,  m9,  m13
    vpsrad       m1,  m1,  15
    vpsrad       m6,  m6,  15
    vpaddd       m2,  m10, m14
    vpsubd       m5,  m10, m14
    vpsrad       m2,  m2,  15
    vpsrad       m5,  m5,  15
    vpaddd       m3,  m11, m15
    vpsubd       m4,  m11, m15
    vpsrad       m3,  m3,  15
    vpsrad       m4,  m4,  15
%endmacro

; Single-vpermd packed linearization curve: m12[seg] = (delta[seg] << 16) | cp0[seg]
%macro PRORES_BAYER_LIN_SETUP 0
    vmovdqu      xm12, [linq]          ; cp0[0..7] uint16
    vpsrldq      xm13, xm12, 2         ; cp1[0..7] (cp1[7] = 0)
    vpsubw       xm13, xm13, xm12      ; delta[0..7] = (cp1 - cp0) & 0xFFFF
    vpunpcklwd   xm8,  xm12, xm13
    vpunpckhwd   xm9,  xm12, xm13
    vinserti128  m12,  m8,   xm9, 1    ; packed (delta << 16) | cp0
    vmovdqa      m13,  [pd_4096]
    vpxor        m10,  m10,  m10
    vmovdqa      m11,  [pd_0x1fff]
    vmovdqa      m14,  [pd_32768]
    vmovdqa      m15,  [pd_65535]
%endmacro

%macro PRORES_BAYER_LIN_ROW 1 ; reg (m0..m7)
    vpaddd       %1,  %1,  m14         ; in + 32768
    vpmaxsd      %1,  %1,  m10         ; max(0, ...)
    vpminsd      %1,  %1,  m15         ; u = av_clip_uint16(in + 32768)
    vpsrld       m8,  %1,  13          ; seg = u >> 13
    vpand        %1,  %1,  m11         ; frac = u & 0x1FFF
    vpermd       m8,  m8,  m12         ; ONE vpermd -> (delta << 16) | cp0
    vpand        m9,  m8,  m15         ; cp0 (m15 = 0xFFFF)
    vpsrld       m8,  m8,  16          ; delta
    vpslld       m9,  m9,  13          ; cp0 * 8192
    vpmulld      m8,  m8,  %1          ; delta * frac
    vpaddd       m9,  m9,  m13         ; cp0 * 8192 + 4096
    vpaddd       %1,  m9,  m8          ; base + delta * frac
    vpsrld       %1,  %1,  13          ; o = (...) >> 13
    vpminsd      %1,  %1,  m15         ; FFMIN(o, 0xFFFF)
%endmacro

%macro PRORES_BAYER_STORE_SINGLE_ROW 1 ; reg_num (0..7)
    vextracti128 xm8,  m%1,  1
    vpackusdw    xm%1, xm%1, xm8
    vmovq        t0q,  xm%1
    vpextrq      t1q,  xm%1, 1
    mov          [outq +  0], t0w
    shr          t0q,  16
    mov          [outq +  4], t0w
    shr          t0q,  16
    mov          [outq +  8], t0w
    shr          t0q,  16
    mov          [outq + 12], t0w
    mov          [outq + 16], t1w
    shr          t1q,  16
    mov          [outq + 20], t1w
    shr          t1q,  16
    mov          [outq + 24], t1w
    shr          t1q,  16
    mov          [outq + 28], t1w
%endmacro

INIT_YMM avx2
cglobal prores_idct_put_bayer, 5, 7, 16, 0, out, lsize, block, qmat, lin, t0, t1
    vpmovsxwd    m9,  [qmatq + 0*16]
    vpmulld      m8,  m9,  [blockq + 0*32]
    vpmovsxwd    m11, [qmatq + 1*16]
    vpmulld      m10, m11, [blockq + 1*32]
    vpackssdw    m0,  m8,  m10
    vpermq       m0,  m0,  0xD8
    vextracti128 xm1, m0,  1

    vpmovsxwd    m9,  [qmatq + 2*16]
    vpmulld      m8,  m9,  [blockq + 2*32]
    vpmovsxwd    m11, [qmatq + 3*16]
    vpmulld      m10, m11, [blockq + 3*32]
    vpackssdw    m2,  m8,  m10
    vpermq       m2,  m2,  0xD8
    vextracti128 xm3, m2,  1

    vpmovsxwd    m9,  [qmatq + 4*16]
    vpmulld      m8,  m9,  [blockq + 4*32]
    vpmovsxwd    m11, [qmatq + 5*16]
    vpmulld      m10, m11, [blockq + 5*32]
    vpackssdw    m4,  m8,  m10
    vpermq       m4,  m4,  0xD8
    vextracti128 xm5, m4,  1

    vpmovsxwd    m9,  [qmatq + 6*16]
    vpmulld      m8,  m9,  [blockq + 6*32]
    vpmovsxwd    m11, [qmatq + 7*16]
    vpmulld      m10, m11, [blockq + 7*32]
    vpackssdw    m6,  m8,  m10
    vpermq       m6,  m6,  0xD8
    vextracti128 xm7, m6,  1

    TRANSPOSE8x8W_XMM
    PRORES_BAYER_IDCT_FROM_XMM
    PRORES_BAYER_LIN_SETUP
    PRORES_BAYER_LIN_ROW m0
    PRORES_BAYER_LIN_ROW m1
    PRORES_BAYER_LIN_ROW m2
    PRORES_BAYER_LIN_ROW m3
    PRORES_BAYER_LIN_ROW m4
    PRORES_BAYER_LIN_ROW m5
    PRORES_BAYER_LIN_ROW m6
    PRORES_BAYER_LIN_ROW m7

    shl          lsizeq, 2             ; 2 * frame->linesize[0] bytes
    PRORES_BAYER_STORE_SINGLE_ROW 0
    add          outq, lsizeq
    PRORES_BAYER_STORE_SINGLE_ROW 1
    add          outq, lsizeq
    PRORES_BAYER_STORE_SINGLE_ROW 2
    add          outq, lsizeq
    PRORES_BAYER_STORE_SINGLE_ROW 3
    add          outq, lsizeq
    PRORES_BAYER_STORE_SINGLE_ROW 4
    add          outq, lsizeq
    PRORES_BAYER_STORE_SINGLE_ROW 5
    add          outq, lsizeq
    PRORES_BAYER_STORE_SINGLE_ROW 6
    add          outq, lsizeq
    PRORES_BAYER_STORE_SINGLE_ROW 7
    RET

%macro LOAD_DEQUANT_PAIR_ROW 2 ; dst_ymm_num, row_idx
    vpmovsxwd    m9,  [qmatq + %2*16]
    vpmulld      m8,  m9, [blk0q + %2*32]
    vpmulld      m10, m9, [blk1q + %2*32]
    vmovdqu      [blk0q + %2*32], m15
    vmovdqu      [blk1q + %2*32], m15
    vpackssdw    m%1, m8, m10
    vpermq       m%1, m%1, 0xD8
%endmacro

INIT_YMM avx2
cglobal prores_idct_put_bayer_pair, 6, 7, 16, 384, out, lsize, blk0, blk1, qmat, lin, lsize3
    ; Simultaneously dequantize, clip16, zero, and 8x8 transpose BOTH blk0 (lo128) & blk1 (hi128)
    vpxor        m15, m15, m15
    LOAD_DEQUANT_PAIR_ROW 0, 0
    LOAD_DEQUANT_PAIR_ROW 1, 1
    LOAD_DEQUANT_PAIR_ROW 2, 2
    LOAD_DEQUANT_PAIR_ROW 3, 3
    LOAD_DEQUANT_PAIR_ROW 4, 4
    LOAD_DEQUANT_PAIR_ROW 5, 5
    LOAD_DEQUANT_PAIR_ROW 6, 6
    LOAD_DEQUANT_PAIR_ROW 7, 7

    TRANSPOSE8x8W_YMM2

    ; Save blk1's 8 already-transposed int16 columns (hi128 -> [rsp + 256..368])
    vextracti128 [rsp + 256], m0, 1
    vextracti128 [rsp + 272], m1, 1
    vextracti128 [rsp + 288], m2, 1
    vextracti128 [rsp + 304], m3, 1
    vextracti128 [rsp + 320], m4, 1
    vextracti128 [rsp + 336], m5, 1
    vextracti128 [rsp + 352], m6, 1
    vextracti128 [rsp + 368], m7, 1

    ; Finish blk0 (already in xm0..xm7!) -> linearized uint32 in [rsp + 0..224]
    PRORES_BAYER_IDCT_FROM_XMM
    PRORES_BAYER_LIN_SETUP
    PRORES_BAYER_LIN_ROW m0
    PRORES_BAYER_LIN_ROW m1
    PRORES_BAYER_LIN_ROW m2
    PRORES_BAYER_LIN_ROW m3
    PRORES_BAYER_LIN_ROW m4
    PRORES_BAYER_LIN_ROW m5
    PRORES_BAYER_LIN_ROW m6
    PRORES_BAYER_LIN_ROW m7
    vmovdqa      [rsp +   0], m0
    vmovdqa      [rsp +  32], m1
    vmovdqa      [rsp +  64], m2
    vmovdqa      [rsp +  96], m3
    vmovdqa      [rsp + 128], m4
    vmovdqa      [rsp + 160], m5
    vmovdqa      [rsp + 192], m6
    vmovdqa      [rsp + 224], m7

    ; Reload blk1's already-transposed int16 columns -> IDCT + lin_curve
    vmovdqa      xm0, [rsp + 256]
    vmovdqa      xm1, [rsp + 272]
    vmovdqa      xm2, [rsp + 288]
    vmovdqa      xm3, [rsp + 304]
    vmovdqa      xm4, [rsp + 320]
    vmovdqa      xm5, [rsp + 336]
    vmovdqa      xm6, [rsp + 352]
    vmovdqa      xm7, [rsp + 368]
    PRORES_BAYER_IDCT_FROM_XMM
    PRORES_BAYER_LIN_SETUP
    PRORES_BAYER_LIN_ROW m0
    PRORES_BAYER_LIN_ROW m1
    PRORES_BAYER_LIN_ROW m2
    PRORES_BAYER_LIN_ROW m3
    PRORES_BAYER_LIN_ROW m4
    PRORES_BAYER_LIN_ROW m5
    PRORES_BAYER_LIN_ROW m6
    PRORES_BAYER_LIN_ROW m7

    ; Interleave [even, odd] into 16 uint16 pixels/row and write 32B contiguous
    shl          lsizeq, 2             ; 2 * frame->linesize[0] bytes
    lea          lsize3q, [lsizeq * 3]
    vpslld       m0, m0, 16
    vpslld       m1, m1, 16
    vpslld       m2, m2, 16
    vpslld       m3, m3, 16
    vpor         m0, m0, [rsp +   0]
    vpor         m1, m1, [rsp +  32]
    vpor         m2, m2, [rsp +  64]
    vpor         m3, m3, [rsp +  96]
    vmovdqu      [outq           ], m0
    vmovdqu      [outq + lsizeq  ], m1
    vmovdqu      [outq + lsizeq*2], m2
    vmovdqu      [outq + lsize3q ], m3
    lea          outq, [outq + lsizeq * 4]
    vpslld       m4, m4, 16
    vpslld       m5, m5, 16
    vpslld       m6, m6, 16
    vpslld       m7, m7, 16
    vpor         m4, m4, [rsp + 128]
    vpor         m5, m5, [rsp + 160]
    vpor         m6, m6, [rsp + 192]
    vpor         m7, m7, [rsp + 224]
    vmovdqu      [outq           ], m4
    vmovdqu      [outq + lsizeq  ], m5
    vmovdqu      [outq + lsizeq*2], m6
    vmovdqu      [outq + lsize3q ], m7
    RET

;-----------------------------------------------------------------------------
; Bit-exact DC-only paired Bayer splat (zeros blk0[0] & blk1[0], 0 XMM saves)
;-----------------------------------------------------------------------------
INIT_YMM avx2
cglobal prores_dc_splat_bayer_pair, 6, 7, 5, 0, out, lsize, blk0, blk1, qmat, lin, lsize3
    vmovd        xm0, [blk0q]
    vpinsrd      xm0, xm0, [blk1q], 1
    mov          dword [blk0q], 0
    mov          dword [blk1q], 0
    movsx        lsize3d, word [qmatq]
    vmovd        xm1, lsize3d
    vpbroadcastd xm1, xm1
    vpmulld      xm0, xm0, xm1         ; [dc0*q0, dc1*q0]
    vpmaxsd      xm0, xm0, [pd_neg32768]
    vpminsd      xm0, xm0, [pd_32767]  ; av_clip_int16
    vpaddd       xm0, xm0, [pd_32768]  ; u in [0, 65535]

    vmovdqu      xm2, [linq]
    vpsrldq      xm3, xm2, 2
    vpsubw       xm3, xm3, xm2
    vpmovzxwd    m2,  xm2
    vpmovzxwd    m3,  xm3
    vpslld       m2,  m2, 13
    vpaddd       m2,  m2, [pd_4096]    ; m2 = base[0..7], m3 = delta[0..7]

    vpsrld       m1,  m0, 13           ; seg
    vpand        m0,  m0, [pd_0x1fff]  ; frac
    vpermd       m4,  m1, m2           ; base[seg]
    vpermd       m1,  m1, m3           ; delta[seg]
    vpmulld      m1,  m1, m0
    vpaddd       m0,  m4, m1
    vpsrld       m0,  m0, 13
    vpminsd      m0,  m0, [pd_65535]   ; [px_even, px_odd] as uint32
    vpackusdw    xm0, xm0, xm0         ; dword 0 = (px_odd << 16) | px_even
    vpbroadcastd m0,  xm0

    shl          lsizeq, 2
    lea          lsize3q, [lsizeq * 3]
    vmovdqu      [outq           ], m0
    vmovdqu      [outq + lsizeq  ], m0
    vmovdqu      [outq + lsizeq*2], m0
    vmovdqu      [outq + lsize3q ], m0
    lea          outq, [outq + lsizeq * 4]
    vmovdqu      [outq           ], m0
    vmovdqu      [outq + lsizeq  ], m0
    vmovdqu      [outq + lsizeq*2], m0
    vmovdqu      [outq + lsize3q ], m0
    RET

;-----------------------------------------------------------------------------
; void ff_prores_raw_decode_ac_avx2_bmi2(ProresRawAcState *st)
; Zero-spill 15-GPR BMI2 ProRes RAW AC/RN/LN decoder using a single unified
; 9-bit AC + fused AC+LN lookup table (acln_lut, ~14 KB active L1d set),
; rn_lut in GPR, zero-AND shlx bit shifts, pre-shifted next_ac_cb<<9, and
; 56-bit/48-bit refills. Hands off final <= 10 bytes to C tail via st->phase.
;-----------------------------------------------------------------------------
INIT_XMM avx2, bmi2
cglobal prores_raw_decode_ac, 1, 15, 1, 64, t0, t1, t2, bb, ptr, v, n, accb, rncb, lnrem, acmask, acln, rnlut, out, scat
    mov     [rsp + 0], t0q             ; saved st
    mov     t1d, [t0q + 96]
    mov     [rsp + 8], t1d             ; nb_codes
    mov     t1d, [t0q + 108]
    shl     t1d, 9
    mov     [rsp + 12], t1d            ; ln_cb << 9
    mov     t1q, [t0q + 64]
    mov     [rsp + 16], t1q            ; ac_q_lut
    mov     t1q, [t0q + 72]
    mov     [rsp + 24], t1q            ; rn_q_lut
    mov     t1q, [t0q + 80]
    mov     [rsp + 32], t1q            ; ln_q_lut
    mov     t1q, [t0q + 8]
    mov     [rsp + 40], t1q            ; safe_end
    vmovq   xm0, [t0q + 56]            ; ln_lut (cold: only on component start / acln 1-sym)

    mov     ptrq,    [t0q + 0]
    mov     bbq,     [t0q + 16]
    mov     outq,    [t0q + 24]
    mov     scatq,   [t0q + 32]
    mov     aclnq,   [t0q + 40]        ; unified AC + fused AC+LN table
    mov     rnlutq,  [t0q + 48]        ; rn_lut in GPR
    mov     vd,      [t0q + 88]
    mov     nd,      [t0q + 92]
    mov     accbd,   [t0q + 100]
    shl     accbd,   9
    mov     rncbd,   [t0q + 104]
    shl     rncbd,   8
    mov     lnremd,  [t0q + 112]
    mov     t1d,     [t0q + 116]       ; resume phase (0..3)
    mov     acmaskd, [t0q + 120]

    cmp     t1d, 1
    je      .after_ln
    cmp     t1d, 2
    je      .decode_rn
    cmp     t1d, 3
    je      .decode_ac_after_rn

.outer_loop:
    cmp     nd, [rsp + 8]
    jae     .done_eof

    ; --- Decode LN standalone (9-bit LUT; cold: component start or acln 1-sym/esc) ---
    cmp     vd, 9
    jb      .refill_ln
.after_refill_ln:
    mov     t0q, bbq
    shr     t0q, 55
    mov     t1d, [rsp + 12]            ; ln_cb << 9
    add     t0q, t1q
    vmovq   t1q, xm0                   ; ln_lut
    movzx   t0d, word [t1q + t0q*2]
    test    t0d, t0d
    jz      .esc_ln
    mov     t1d, t0d
    and     t1d, 0xF
    shlx    bbq, bbq, t1q
    sub     vd, t1d
    mov     lnremd, t0d
    shr     lnremd, 4                  ; lnremd = ln
.after_ln:
    test    lnremd, lnremd
    jz      .decode_rn
.after_ln_nonzero:
    mov     t0d, [rsp + 8]             ; nb_codes
    sub     t0d, nd
    cmp     lnremd, t0d
    cmova   lnremd, t0d                ; cap lnremd to nb_codes - n

    ; --- Inner LN loop: unified acln_lut, zero-AND shlx, pre-shifted next_ac_cb<<9 ---
.ln_loop:
    cmp     vd, 9
    jb      .refill_in_ln
.after_refill_in_ln:
    mov     t0q, bbq
    shr     t0q, 55
    add     t0q, accbq
    mov     t0d, [aclnq + t0q*4]
    test    t0d, 0xF
    jz      .esc_ac_in_ln
    shlx    bbq, bbq, t0q              ; bits [5:4] == 0 -> shifts by bits1
    mov     accbd, t0d
    and     accbd, 0x1E00              ; next_ac_cb << 9
    mov     t1d, t0d
    and     t1d, 0xF
    sub     vd, t1d
    shl     t0d, 8
    sar     t0d, 24                    ; signed int32 slev
.store_in_ln:
    movzx   t1d, word [scatq + nq*2]
    mov     [outq + t1q*4], t0d
    bts     acmaskd, nd
    inc     nd
    dec     lnremd
    jnz     .ln_loop
    cmp     nd, [rsp + 8]
    jae     .done_eof

    ; --- Decode RN (8-bit LUT in GPR; vd >= 17 guarantees vd >= 9 for following acln) ---
.decode_rn:
    cmp     vd, 17
    jb      .refill_rn
.after_refill_rn:
    mov     t0q, bbq
    shr     t0q, 56
    add     t0q, rncbq
    movzx   t0d, word [rnlutq + t0q*2]
    test    t0d, t0d
    jz      .esc_rn
    mov     t1d, t0d
    and     t1d, 0xF
    shlx    bbq, bbq, t1q
    sub     vd, t1d
    mov     rncbd, t0d
    and     rncbd, 0xF0
    shl     rncbd, 4                   ; next_rn_cb << 8
    shr     t0d, 8
    add     nd, t0d                    ; n += rn + 1
    cmp     nd, [rsp + 8]
    jae     .done_eof

    ; --- Fused AC_after_rn + LN (unified acln_lut; vd >= 9 guaranteed from .decode_rn) ---
.after_refill_ac_after_rn:
    mov     t0q, bbq
    shr     t0q, 55
    add     t0q, accbq
    mov     t0d, [aclnq + t0q*4]
    mov     lnremd, t0d
    sar     lnremd, 24                 ; ln (>= 0) if fused, else < 0
    js      .acln_slow
    shlx    bbq, bbq, t0q              ; shift by bits1 (bits [5:4] == 0)
    mov     accbd, t0d
    and     accbd, 0x1E00              ; next_ac_cb << 9
    mov     t1d, t0d
    shr     t1d, 6
    and     t1d, 7                     ; bits_ln (1..7)
    shlx    bbq, bbq, t1q              ; shift by bits_ln
    mov     t2d, t0d
    and     t2d, 0xF                   ; bits1
    add     t1d, t2d                   ; total_bits = bits1 + bits_ln
    sub     vd, t1d
    shl     t0d, 8
    sar     t0d, 24                    ; signed int32 slev
    movzx   t1d, word [scatq + nq*2]
    mov     [outq + t1q*4], t0d
    bts     acmaskd, nd
    inc     nd
    cmp     nd, [rsp + 8]
    jae     .done_eof
    test    lnremd, lnremd
    jz      .decode_rn
    jmp     .after_ln_nonzero

.decode_ac_after_rn:
    cmp     nd, [rsp + 8]
    jae     .done_eof
    cmp     vd, 9
    jb      .refill_ac_after_rn
    jmp     .after_refill_ac_after_rn

; --- Cold 1-symbol fallback when acln LN exceeded remaining bits ---
.acln_slow:
    test    t0d, 0xF
    jz      .esc_ac_after_rn
    shlx    bbq, bbq, t0q
    mov     accbd, t0d
    and     accbd, 0x1E00              ; next_ac_cb << 9
    mov     t1d, t0d
    and     t1d, 0xE000
    shr     t1d, 4                     ; next_ln_cb << 9
    mov     [rsp + 12], t1d
    mov     t1d, t0d
    and     t1d, 0xF
    sub     vd, t1d
    shl     t0d, 8
    sar     t0d, 24                    ; slev
.store_after_rn_slow:
    movzx   t1d, word [scatq + nq*2]
    mov     [outq + t1q*4], t0d
    bts     acmaskd, nd
    inc     nd
    jmp     .outer_loop

; --- 56-bit (7-byte) & 48-bit (6-byte) refills (cold: ~1 per 15-17 symbols) ---
.refill_ln:
    cmp     ptrq, [rsp + 40]
    jae     .exit_phase0
    mov     t0q, [ptrq]
    bswap   t0q
    shr     t0q, 8
    mov     t1d, 8
    sub     t1d, vd
    shlx    t0q, t0q, t1q
    or      bbq, t0q
    add     ptrq, 7
    add     vd, 56
    jmp     .after_refill_ln

.refill_in_ln:
    cmp     ptrq, [rsp + 40]
    jae     .exit_phase1
    mov     t0q, [ptrq]
    bswap   t0q
    shr     t0q, 8
    mov     t1d, 8
    sub     t1d, vd
    shlx    t0q, t0q, t1q
    or      bbq, t0q
    add     ptrq, 7
    add     vd, 56
    jmp     .after_refill_in_ln

.refill_rn:
    cmp     ptrq, [rsp + 40]
    jae     .exit_phase2
    mov     t0q, [ptrq]
    bswap   t0q
    shr     t0q, 16
    mov     t1d, 16
    sub     t1d, vd
    shlx    t0q, t0q, t1q
    or      bbq, t0q
    add     ptrq, 6
    add     vd, 48
    jmp     .after_refill_rn

.refill_ac_after_rn:
    cmp     ptrq, [rsp + 40]
    jae     .exit_phase3
    mov     t0q, [ptrq]
    bswap   t0q
    shr     t0q, 8
    mov     t1d, 8
    sub     t1d, vd
    shlx    t0q, t0q, t1q
    or      bbq, t0q
    add     ptrq, 7
    add     vd, 56
    jmp     .after_refill_ac_after_rn

; --- Escape paths (cold: ~1% of symbols, exact up to 32+1 bits) ---
.esc_ln:
    cmp     vd, 32
    jae     .esc_ln_ok
    cmp     ptrq, [rsp + 40]
    jae     .exit_phase0
    mov     t0d, [ptrq]
    bswap   t0d
    mov     t1d, 32
    sub     t1d, vd
    shlx    t0q, t0q, t1q
    or      bbq, t0q
    add     ptrq, 4
    add     vd, 32
.esc_ln_ok:
    mov     t0q, bbq
    shr     t0q, 32
    test    t0d, t0d
    jz      .done_eof
    bsr     t0d, t0d
    mov     t1d, [rsp + 12]            ; ln_cb << 9
    shr     t1d, 4                     ; ln_cb << 5
    add     t0d, t1d
    mov     t1q, [rsp + 32]            ; ln_q_lut
    movzx   t0d, word [t1q + t0q*2]
    mov     t1d, t0d
    and     t1d, 0xFF
    test    t1d, t1d
    jz      .done_eof
    mov     t2d, 64
    sub     t2d, t1d
    shrx    lnremq, bbq, t2q
    shlx    bbq, bbq, t1q
    sub     vd, t1d
    shr     t0d, 8
    movsx   t0d, t0b
    add     lnremd, t0d                ; ln
    jmp     .after_ln

.esc_ac_in_ln:
    cmp     vd, 33
    jae     .esc_ac_in_ln_ok
    cmp     ptrq, [rsp + 40]
    jae     .exit_phase1
    mov     t0d, [ptrq]
    bswap   t0d
    mov     t1d, 32
    sub     t1d, vd
    shlx    t0q, t0q, t1q
    or      bbq, t0q
    add     ptrq, 4
    add     vd, 32
.esc_ac_in_ln_ok:
    mov     t0q, bbq
    shr     t0q, 32
    test    t0d, t0d
    jz      .done_eof
    bsr     t0d, t0d
    mov     t1d, accbd
    shr     t1d, 4                     ; ac_cb << 5
    add     t0d, t1d
    mov     t1q, [rsp + 16]            ; ac_q_lut
    movzx   t0d, word [t1q + t0q*2]
    mov     t1d, t0d
    and     t1d, 0xFF
    test    t1d, t1d
    jz      .done_eof
    mov     t2d, 63
    sub     t2d, t1d
    shrx    t2q, bbq, t2q              ; raw = [cw | sign]
    inc     t1d
    shlx    bbq, bbq, t1q
    sub     vd, t1d
    shr     t0d, 8
    movsx   t0d, t0b                   ; bias + 1
    mov     t1q, t2q
    shr     t1q, 1                     ; 64-bit shift (safe for eb == 32)
    add     t1d, t0d                   ; lev = ac + 1
    and     t2d, 1
    neg     t2d
    mov     t0d, t1d
    xor     t0d, t2d
    sub     t0d, t2d                   ; slev
    dec     t1d                        ; ac
    cmp     t1d, 94
    mov     t2d, 94
    cmova   t1d, t2d
    lea     t2q, [rel prraw_ac_to_cb_tbl]
    movzx   accbd, word [t2q + t1q*2]
    jmp     .store_in_ln

.esc_rn:
    cmp     vd, 32
    jae     .esc_rn_ok
    cmp     ptrq, [rsp + 40]
    jae     .exit_phase2
    mov     t0d, [ptrq]
    bswap   t0d
    mov     t1d, 32
    sub     t1d, vd
    shlx    t0q, t0q, t1q
    or      bbq, t0q
    add     ptrq, 4
    add     vd, 32
.esc_rn_ok:
    mov     t0q, bbq
    shr     t0q, 32
    test    t0d, t0d
    jz      .done_eof
    bsr     t0d, t0d
    mov     t1d, rncbd
    shr     t1d, 3                     ; rn_cb << 5
    add     t0d, t1d
    mov     t1q, [rsp + 24]            ; rn_q_lut
    movzx   t0d, word [t1q + t0q*2]
    mov     t1d, t0d
    and     t1d, 0xFF
    test    t1d, t1d
    jz      .done_eof
    mov     t2d, 64
    sub     t2d, t1d
    shrx    t2q, bbq, t2q
    shlx    bbq, bbq, t1q
    sub     vd, t1d
    shr     t0d, 8
    movsx   t0d, t0b
    add     t0d, t2d                   ; rn
    lea     nd, [nq + t0q + 1]         ; n += rn + 1
    cmp     t0d, 27
    mov     t1d, 27
    cmova   t0d, t1d
    lea     t1q, [rel prraw_rn_to_cb_tbl]
    movzx   rncbd, word [t1q + t0q*2]  ; next_rn_cb << 8
    jmp     .decode_ac_after_rn

.esc_ac_after_rn:
    cmp     vd, 33
    jae     .esc_ac_after_rn_ok
    cmp     ptrq, [rsp + 40]
    jae     .exit_phase3
    mov     t0d, [ptrq]
    bswap   t0d
    mov     t1d, 32
    sub     t1d, vd
    shlx    t0q, t0q, t1q
    or      bbq, t0q
    add     ptrq, 4
    add     vd, 32
.esc_ac_after_rn_ok:
    mov     t0q, bbq
    shr     t0q, 32
    test    t0d, t0d
    jz      .done_eof
    bsr     t0d, t0d
    mov     t1d, accbd
    shr     t1d, 4                     ; ac_cb << 5
    add     t0d, t1d
    mov     t1q, [rsp + 16]            ; ac_q_lut
    movzx   t0d, word [t1q + t0q*2]
    mov     t1d, t0d
    and     t1d, 0xFF
    test    t1d, t1d
    jz      .done_eof
    mov     t2d, 63
    sub     t2d, t1d
    shrx    t2q, bbq, t2q
    inc     t1d
    shlx    bbq, bbq, t1q
    sub     vd, t1d
    shr     t0d, 8
    movsx   t0d, t0b                   ; bias + 1
    mov     t1q, t2q
    shr     t1q, 1
    add     t1d, t0d                   ; lev = ac + 1
    and     t2d, 1
    neg     t2d
    mov     t0d, t1d
    xor     t0d, t2d
    sub     t0d, t2d                   ; slev
    dec     t1d                        ; ac
    mov     t2d, t1d
    cmp     t1d, 94
    mov     t1d, 94
    cmova   t2d, t1d
    lea     t1q, [rel prraw_ac_to_cb_tbl]
    movzx   accbd, word [t1q + t2q*2]
    cmp     t2d, 14
    mov     t1d, 14
    cmova   t2d, t1d
    lea     t1q, [rel prraw_ac_to_ln_tbl]
    movzx   t1d, word [t1q + t2q*2]
    mov     [rsp + 12], t1d            ; next_ln_cb << 9
    jmp     .store_after_rn_slow

.exit_phase0:
    mov     t1d, 0
    xor     lnremd, lnremd
    jmp     .save_state
.exit_phase1:
    mov     t1d, 1
    jmp     .save_state
.exit_phase2:
    mov     t1d, 2
    xor     lnremd, lnremd
    jmp     .save_state
.exit_phase3:
    mov     t1d, 3
    xor     lnremd, lnremd
    jmp     .save_state
.done_eof:
    mov     t1d, 4
    xor     lnremd, lnremd
.save_state:
    mov     t0q, [rsp + 0]
    mov     [t0q + 0],   ptrq
    mov     [t0q + 16],  bbq
    mov     [t0q + 88],  vd
    mov     [t0q + 92],  nd
    shr     accbd, 9
    shr     rncbd, 8
    mov     t2d, [rsp + 12]
    shr     t2d, 9
    mov     [t0q + 100], accbd
    mov     [t0q + 104], rncbd
    mov     [t0q + 108], t2d
    mov     [t0q + 112], lnremd
    mov     [t0q + 116], t1d
    mov     [t0q + 120], acmaskd
    RET
%endif

%endif
