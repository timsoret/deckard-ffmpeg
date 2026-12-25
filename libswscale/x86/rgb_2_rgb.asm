;******************************************************************************
;* Copyright Nick Kurshev
;* Copyright Michael (michaelni@gmx.at)
;* Copyright 2018 Jokyo Images
;* Copyright Ivo van Poorten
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

pb_shuffle2103: db 2, 1, 0, 3, 6, 5, 4, 7, 10, 9, 8, 11, 14, 13, 12, 15
pb_shuffle0321: db 0, 3, 2, 1, 4, 7, 6, 5, 8, 11, 10, 9, 12, 15, 14, 13
pb_shuffle1230: db 1, 2, 3, 0, 5, 6, 7, 4, 9, 10, 11, 8, 13, 14, 15, 12
pb_shuffle3012: db 3, 0, 1, 2, 7, 4, 5, 6, 11, 8, 9, 10, 15, 12, 13, 14
pb_shuffle3210: db 3, 2, 1, 0, 7, 6, 5, 4, 11, 10, 9, 8, 15, 14, 13, 12
pb_shuffle3102: db 3, 1, 0, 2, 7, 5, 4, 6, 11, 9, 8, 10, 15, 13, 12, 14
pb_shuffle2013: db 2, 0, 1, 3, 6, 4, 5, 7, 10, 8, 9, 11, 14, 12, 13, 15
pb_shuffle2130: db 2, 1, 3, 0, 6, 5, 7, 4, 10, 9, 11, 8, 14, 13, 15, 12
pb_shuffle1203: db 1, 2, 0, 3, 5, 6, 4, 7, 9, 10, 8, 11, 13, 14, 12, 15

%if HAVE_AVX512ICL_EXTERNAL
; shuffle vector to rearrange packuswb result to be linear
shuf_packus: db  0,  1,  2,  3, 16, 17, 18, 19, 32, 33, 34, 35, 48, 49, 50, 51,\
                 4,  5,  6,  7, 20, 21, 22, 23, 36, 37, 38, 39, 52, 53, 54, 55,\
                 8,  9, 10, 11, 24, 25, 26, 27, 40, 41, 42, 43, 56, 57, 58, 59,\
                12, 13, 14, 15, 28, 29, 30, 31, 44, 45, 46, 47, 60, 61, 62, 63

; shuffle vector to combine odd elements from two vectors to extract Y
shuf_perm2b: db  1,  3,   5,   7,   9,  11,  13,  15,  17,  19,  21,  23,  25,  27,  29,  31,\
                33, 35,  37,  39,  41,  43,  45,  47,  49,  51,  53,  55,  57,  59,  61,  63,\
                65, 67,  69,  71,  73,  75,  77,  79,  81,  83,  85,  87,  89,  91,  93,  95,\
                97, 99, 101, 103, 105, 107, 109, 111, 113, 115, 117, 119, 121, 123, 125, 127
%endif

%if HAVE_AVX2_EXTERNAL
; shuffle vector to rearrange packuswb result to be linear
shuf_packus_avx2: db  0, 0, 0, 0, 4, 0, 0, 0, 1, 0, 0, 0, 5, 0, 0, 0,\
                      2, 0, 0, 0, 6, 0, 0, 0, 3, 0, 0, 0, 7, 0, 0, 0,
%endif

%if HAVE_AVX512_EXTERNAL
ALIGN 64
perm_deint_zmm: dq 0, 2, 4, 6, 1, 3, 5, 7
%endif

SECTION .text

;------------------------------------------------------------------------------
; shuffle_bytes_## (const uint8_t *src, uint8_t *dst, int src_size)
;------------------------------------------------------------------------------
; %1-4 index shuffle
%macro SHUFFLE_BYTES 4
cglobal shuffle_bytes_%1%2%3%4, 3, 5, 2, src, dst, w, tmp, x
    VBROADCASTI128    m0, [pb_shuffle%1%2%3%4]
    movsxdifnidn      wq, wd
    mov               xq, wq

    add             srcq, wq
    add             dstq, wq
    neg               wq

%if mmsize == 64
    and                    xq, mmsize - 4
    shr                    xq, 2
    mov                  tmpd, -1
    shlx                 tmpd, tmpd, xd
    not                  tmpd
    kmovw                  k7, tmpd
    vmovdqu32       m1{k7}{z}, [srcq + wq]
    pshufb                 m1, m0
    vmovdqu32 [dstq + wq]{k7}, m1
    lea                    wq, [wq + 4 * xq]
%else
    ;calc scalar loop
    and xq, mmsize-4
    je .loop_simd

    .loop_scalar:
        mov          tmpb, [srcq + wq + %1]
        mov [dstq+wq + 0], tmpb
        mov          tmpb, [srcq + wq + %2]
        mov [dstq+wq + 1], tmpb
        mov          tmpb, [srcq + wq + %3]
        mov [dstq+wq + 2], tmpb
        mov          tmpb, [srcq + wq + %4]
        mov [dstq+wq + 3], tmpb
        add            wq, 4
        sub            xq, 4
        jg .loop_scalar
%endif

    ;check if src_size < mmsize
    cmp wq, 0
    jge .end

    .loop_simd:
        movu            m1, [srcq + wq]
        pshufb          m1, m0
        movu   [dstq + wq], m1
        add             wq, mmsize
        jl .loop_simd

.end:
    RET
%endmacro

INIT_XMM ssse3
SHUFFLE_BYTES 2, 1, 0, 3
SHUFFLE_BYTES 0, 3, 2, 1
SHUFFLE_BYTES 1, 2, 3, 0
SHUFFLE_BYTES 3, 0, 1, 2
SHUFFLE_BYTES 3, 2, 1, 0
SHUFFLE_BYTES 3, 1, 0, 2
SHUFFLE_BYTES 2, 0, 1, 3
SHUFFLE_BYTES 2, 1, 3, 0
SHUFFLE_BYTES 1, 2, 0, 3

%if ARCH_X86_64
%if HAVE_AVX2_EXTERNAL
INIT_YMM avx2
SHUFFLE_BYTES 2, 1, 0, 3
SHUFFLE_BYTES 0, 3, 2, 1
SHUFFLE_BYTES 1, 2, 3, 0
SHUFFLE_BYTES 3, 0, 1, 2
SHUFFLE_BYTES 3, 2, 1, 0
SHUFFLE_BYTES 3, 1, 0, 2
SHUFFLE_BYTES 2, 0, 1, 3
SHUFFLE_BYTES 2, 1, 3, 0
SHUFFLE_BYTES 1, 2, 0, 3
%endif
%endif

%if ARCH_X86_64
%if HAVE_AVX512ICL_EXTERNAL
INIT_ZMM avx512icl
SHUFFLE_BYTES 2, 1, 0, 3
SHUFFLE_BYTES 0, 3, 2, 1
SHUFFLE_BYTES 1, 2, 3, 0
SHUFFLE_BYTES 3, 0, 1, 2
SHUFFLE_BYTES 3, 2, 1, 0
SHUFFLE_BYTES 3, 1, 0, 2
SHUFFLE_BYTES 2, 0, 1, 3
SHUFFLE_BYTES 2, 1, 3, 0
SHUFFLE_BYTES 1, 2, 0, 3
%endif
%endif

;-----------------------------------------------------------------------------------------------
; uyvytoyuv422(uint8_t *ydst, uint8_t *udst, uint8_t *vdst,
;              const uint8_t *src, int width, int height,
;              int lumStride, int chromStride, int srcStride)
;-----------------------------------------------------------------------------------------------
%macro UYVY_TO_YUV422 0
cglobal uyvytoyuv422, 9, 14, 8 + cpuflag(avx2) + cpuflag(avx512icl), ydst, udst, vdst, src, w, h, lum_stride, chrom_stride, src_stride, wtwo, whalf, tmp, x, back_w
    pxor         m0, m0
%if mmsize == 64
    vpternlogd   m1, m1, m1, 0xff  ; m1 = _mm512_set1_epi8(0xff)
    movu         m8, [shuf_packus]
    movu         m9, [shuf_perm2b]
%else
    %if cpuflag(avx2)
        movu     m8, [shuf_packus_avx2]
    %endif
    pcmpeqw      m1, m1
%endif
    psrlw        m1, 8

    movsxdifnidn            wq, wd
    movsxdifnidn   lum_strideq, lum_strided
    movsxdifnidn chrom_strideq, chrom_strided
    movsxdifnidn   src_strideq, src_strided

    mov     back_wq, wq
    and          wq, -2     ; process whole UYVY pairs; trailing odd column via epilogue
    mov      whalfq, wq
    shr      whalfq, 1     ; whalf = width / 2

    lea srcq, [srcq + wq * 2]
    add    ydstq, wq
    add    udstq, whalfq
    add    vdstq, whalfq

.loop_line:
    mov          xq, wq
    mov       wtwoq, wq
    add       wtwoq, wtwoq ; wtwo = width * 2

    neg       wq
    neg    wtwoq
    neg   whalfq

    ;calc scalar loop count
    and       xq, mmsize * 2 - 1
    je .skip_tail

%if mmsize == 64
    shr     xq, 1
    mov   tmpq, -1
    shlx  tmpq, tmpq, xq
    not   tmpq
    kmovq   k7, tmpq ; write mask for U/V
    kmovd   k1, tmpd ; write mask for 1st half of Y
    kmovw   k3, tmpd ; read mask for 1st vector
    shr   tmpq, 16
    kmovw   k4, tmpd ; read mask for 2nd vector
    shr   tmpq, 16
    kmovd   k2, tmpd ; write mask for 2nd half of Y
    kmovw   k5, tmpd ; read mask for 3rd vector
    shr   tmpd, 16
    kmovw   k6, tmpd ; read mask for 4th vector

    vmovdqu32  m2{k3}{z}, [srcq + wtwoq             ]
    vmovdqu32  m3{k4}{z}, [srcq + wtwoq + mmsize    ]
    vmovdqu32  m4{k5}{z}, [srcq + wtwoq + mmsize * 2]
    vmovdqu32  m5{k6}{z}, [srcq + wtwoq + mmsize * 3]

    ; extract y part 1
    mova                             m6, m9
    vpermi2b                         m6, m2, m3 ; UYVY UYVY -> YYYY using permute
    vmovdqu16          [ydstq + wq]{k1}, m6

    ; extract y part 2
    mova                             m7, m9
    vpermi2b                         m7, m4, m5 ; UYVY UYVY -> YYYY using permute
    vmovdqu16 [ydstq + wq + mmsize]{k2}, m7

    ; extract uv
    pand                         m2, m1     ; UxVx...
    pand                         m3, m1     ; UxVx...
    pand                         m4, m1     ; UxVx...
    pand                         m5, m1     ; UxVx...
    packuswb                     m2, m3     ; UVUV...
    packuswb                     m4, m5     ; UVUV...

    ; U
    pand                         m6, m2, m1 ; UxUx...
    pand                         m7, m4, m1 ; UxUx...
    packuswb                     m6, m7     ; UUUU
    vpermb                       m6, m8, m6
    vmovdqu8   [udstq + whalfq]{k7}, m6

    ; V
    psrlw                        m2, 8      ; VxVx...
    psrlw                        m4, 8      ; VxVx...
    packuswb                     m2, m4     ; VVVV
    vpermb                       m2, m8, m2
    vmovdqu8   [vdstq + whalfq]{k7}, m2

    lea      wq, [   wq + 2 * xq]
    lea   wtwoq, [wtwoq + 4 * xq]
    add  whalfq, xq
%else
    .loop_scalar:
        mov             tmpb, [srcq + wtwoq + 0]
        mov [udstq + whalfq], tmpb

        mov             tmpb, [srcq + wtwoq + 1]
        mov     [ydstq + wq], tmpb

        mov             tmpb, [srcq + wtwoq + 2]
        mov [vdstq + whalfq], tmpb

        mov             tmpb, [srcq + wtwoq + 3]
        mov [ydstq + wq + 1], tmpb

        add      wq, 2
        add   wtwoq, 4
        add  whalfq, 1
        sub      xq, 2
        jg .loop_scalar
%endif

    ; check if simd loop is need
.skip_tail:
    cmp      wq, 0
    jge .end_line

    .loop_simd:
        movu    m2, [srcq + wtwoq             ]
        movu    m3, [srcq + wtwoq + mmsize    ]
        movu    m4, [srcq + wtwoq + mmsize * 2]
        movu    m5, [srcq + wtwoq + mmsize * 3]

%if mmsize == 64
        ; extract y part 1
        mova                    m6, m9
        vpermi2b                m6, m2, m3 ; UYVY UYVY -> YYYY using permute
        movu          [ydstq + wq], m6

        ; extract y part 2
        mova                    m7, m9
        vpermi2b                m7, m4, m5 ; UYVY UYVY -> YYYY using permute
        movu [ydstq + wq + mmsize], m7
%else
        ; extract y part 1
        psrldq         m6, m2, 1 ; UYVY UYVY -> YVYU YVY...
        pand           m6, m1    ; YxYx YxYx...

        psrldq         m7, m3, 1 ; UYVY UYVY -> YVYU YVY...
        pand           m7, m1    ; YxYx YxYx...

        packuswb       m6, m7    ; YYYY YYYY...
%if mmsize == 32
        vpermq         m6, m6, 0xd8
%endif
        movu [ydstq + wq], m6

        ; extract y part 2
        psrldq         m6, m4, 1 ; UYVY UYVY -> YVYU YVY...
        pand           m6, m1    ; YxYx YxYx...

        psrldq         m7, m5, 1 ; UYVY UYVY -> YVYU YVY...
        pand           m7, m1    ; YxYx YxYx...

        packuswb       m6, m7    ; YYYY YYYY...
%if mmsize == 32
        vpermq         m6, m6, 0xd8
%endif
        movu [ydstq + wq + mmsize], m6
%endif

        ; extract uv
        pand       m2, m1   ; UxVx...
        pand       m3, m1   ; UxVx...
        pand       m4, m1   ; UxVx...
        pand       m5, m1   ; UxVx...

        packuswb   m2, m3   ; UVUV...
        packuswb   m4, m5   ; UVUV...

        ; U
        pand       m6, m2, m1 ; UxUx...
        pand       m7, m4, m1 ; UxUx...

        packuswb m6, m7 ; UUUU
%if mmsize == 64
        vpermb   m6, m8, m6
%elif mmsize == 32
        vpermd   m6, m8, m6
%endif
        movu   [udstq + whalfq], m6


        ; V
        psrlw      m2, 8  ; VxVx...
        psrlw      m4, 8  ; VxVx...
        packuswb   m2, m4 ; VVVV
%if mmsize == 64
        vpermb     m2, m8, m2
%elif mmsize == 32
        vpermd     m2, m8, m2
%endif
        movu   [vdstq + whalfq], m2

        add   whalfq, mmsize
        add    wtwoq, mmsize * 4
        add       wq, mmsize * 2
        jl .loop_simd

    .end_line:
        test    back_wq, 1
        jz .skip_last
        mov       tmpb, [srcq + 1]
        mov     [ydstq], tmpb
        mov       tmpb, [srcq + 0]
        mov     [udstq], tmpb
        mov       tmpb, [srcq + 2]
        mov     [vdstq], tmpb
    .skip_last:
        add        srcq, src_strideq
        add        ydstq, lum_strideq
        add        udstq, chrom_strideq
        add        vdstq, chrom_strideq

        ;restore initial state of line variable
        mov           wq, back_wq
        and           wq, -2
        mov          xq, wq
        mov      whalfq, wq
        shr      whalfq, 1     ; whalf = width / 2
        sub          hd, 1
        jg .loop_line

    RET
%endmacro

%if ARCH_X86_64
INIT_XMM sse2
UYVY_TO_YUV422

INIT_XMM avx
UYVY_TO_YUV422
%if HAVE_AVX2_EXTERNAL
INIT_YMM avx2
UYVY_TO_YUV422
%endif
%if HAVE_AVX512ICL_EXTERNAL
INIT_ZMM avx512icl
UYVY_TO_YUV422
%endif
%endif

;------------------------------------------------------------------------------
; interleave_bytes(const uint8_t *src1, const uint8_t *src2, uint8_t *dest,
;                  int width, int height, int src1Stride,
;                  int src2Stride, int dstStride)
;------------------------------------------------------------------------------
%if ARCH_X86_64
%macro INTERLEAVE_BYTES 0
cglobal interleave_bytes, 8, 11, 4, src1, src2, dst, w, h, src1_stride, \
                                    src2_stride, dst_stride, x, wlimit, tmp
    test                 wd, wd
    jle .ret
    test                 hd, hd
    jle .ret

    movsxdifnidn         wq, wd
    movsxdifnidn src1_strideq, src1_strided
    movsxdifnidn src2_strideq, src2_strided
    movsxdifnidn dst_strideq, dst_strided

%if mmsize == 32
    cmp                  wq, 64
    jge .row_ge64
    cmp                  wq, 32
    jge .row_ge32
%endif
    cmp                  wq, 16
    jge .row_ge16
    cmp                  wq, 8
    jge .row_ge8
    cmp                  wq, 4
    jge .row_ge4

.row_lt4:
    xor                  xq, xq
.loop_scalar:
    mov                tmpb, [src1q + xq]
    mov       [dstq + 2*xq], tmpb
    mov                tmpb, [src2q + xq]
    mov   [dstq + 2*xq + 1], tmpb
    inc                  xq
    cmp                  xq, wq
    jl .loop_scalar
    add               src1q, src1_strideq
    add               src2q, src2_strideq
    add                dstq, dst_strideq
    dec                  hd
    jg .row_lt4
    RET

.row_ge4:
    lea             wlimitq, [wq - 4]
.loop_ge4:
    movd                xm0, [src1q]
    movd                xm1, [src2q]
    punpcklbw           xm0, xm1
    movq             [dstq], xm0
    test            wlimitq, wlimitq
    jz .next_ge4
    movd                xm0, [src1q + wlimitq]
    movd                xm1, [src2q + wlimitq]
    punpcklbw           xm0, xm1
    movq [dstq + 2*wlimitq], xm0
.next_ge4:
    add               src1q, src1_strideq
    add               src2q, src2_strideq
    add                dstq, dst_strideq
    dec                  hd
    jg .loop_ge4
    RET

.row_ge8:
    lea             wlimitq, [wq - 8]
.loop_ge8:
    movq                xm0, [src1q]
    movq                xm1, [src2q]
    punpcklbw           xm0, xm1
    movu             [dstq], xm0
    test            wlimitq, wlimitq
    jz .next_ge8
    movq                xm0, [src1q + wlimitq]
    movq                xm1, [src2q + wlimitq]
    punpcklbw           xm0, xm1
    movu [dstq + 2*wlimitq], xm0
.next_ge8:
    add               src1q, src1_strideq
    add               src2q, src2_strideq
    add                dstq, dst_strideq
    dec                  hd
    jg .loop_ge8
    RET

.row_ge16:
    lea             wlimitq, [wq - 16]
.loop_ge16_row:
    xor                  xq, xq
.loop_ge16:
    movu                xm0, [src1q + xq]
    movu                xm1, [src2q + xq]
    punpcklbw           xm2, xm0, xm1
    punpckhbw           xm3, xm0, xm1
    movu      [dstq + 2*xq], xm2
    movu [dstq + 2*xq + 16], xm3
    add                  xq, 16
    cmp                  xq, wlimitq
    jle .loop_ge16
    cmp                  xq, wq
    jge .next_ge16
    movu                xm0, [src1q + wlimitq]
    movu                xm1, [src2q + wlimitq]
    punpcklbw           xm2, xm0, xm1
    punpckhbw           xm3, xm0, xm1
    movu [dstq + 2*wlimitq],      xm2
    movu [dstq + 2*wlimitq + 16], xm3
.next_ge16:
    add               src1q, src1_strideq
    add               src2q, src2_strideq
    add                dstq, dst_strideq
    dec                  hd
    jg .loop_ge16_row
    RET

%if mmsize == 32
.row_ge32:
    lea             wlimitq, [wq - 32]
.loop_ge32:
    movu                 m0, [src1q]
    movu                 m1, [src2q]
    punpcklbw            m2, m0, m1
    punpckhbw            m3, m0, m1
    vperm2i128           m0, m2, m3, 0x20
    vperm2i128           m1, m2, m3, 0x31
    movu             [dstq], m0
    movu        [dstq + 32], m1
    test            wlimitq, wlimitq
    jz .next_ge32
    movu                 m0, [src1q + wlimitq]
    movu                 m1, [src2q + wlimitq]
    punpcklbw            m2, m0, m1
    punpckhbw            m3, m0, m1
    vperm2i128           m0, m2, m3, 0x20
    vperm2i128           m1, m2, m3, 0x31
    movu [dstq + 2*wlimitq],      m0
    movu [dstq + 2*wlimitq + 32], m1
.next_ge32:
    add               src1q, src1_strideq
    add               src2q, src2_strideq
    add                dstq, dst_strideq
    dec                  hd
    jg .loop_ge32
    RET

.row_ge64:
    lea             wlimitq, [wq - 64]
.loop_ge64_row:
    xor                  xq, xq
.loop_ge64:
    movu                 m0, [src1q + xq]
    movu                 m1, [src2q + xq]
    punpcklbw            m2, m0, m1
    punpckhbw            m3, m0, m1
    vperm2i128           m0, m2, m3, 0x20
    vperm2i128           m1, m2, m3, 0x31
    movu       [dstq + 2*xq],      m0
    movu       [dstq + 2*xq + 32], m1
    movu                 m0, [src1q + xq + 32]
    movu                 m1, [src2q + xq + 32]
    punpcklbw            m2, m0, m1
    punpckhbw            m3, m0, m1
    movu       [dstq + 2*xq + 64], xm2
    movu       [dstq + 2*xq + 80], xm3
    vextracti128 [dstq + 2*xq + 96],  m2, 1
    vextracti128 [dstq + 2*xq + 112], m3, 1
    add                  xq, 64
    cmp                  xq, wlimitq
    jle .loop_ge64
    lea                tmpq, [wq - 32]
    cmp                  xq, tmpq
    jg .tail_ge64_check
    movu                 m0, [src1q + xq]
    movu                 m1, [src2q + xq]
    punpcklbw            m2, m0, m1
    punpckhbw            m3, m0, m1
    vperm2i128           m0, m2, m3, 0x20
    vperm2i128           m1, m2, m3, 0x31
    movu       [dstq + 2*xq],      m0
    movu       [dstq + 2*xq + 32], m1
    add                  xq, 32
.tail_ge64_check:
    cmp                  xq, wq
    jge .next_ge64
    movu                 m0, [src1q + tmpq]
    movu                 m1, [src2q + tmpq]
    punpcklbw            m2, m0, m1
    punpckhbw            m3, m0, m1
    vperm2i128           m0, m2, m3, 0x20
    vperm2i128           m1, m2, m3, 0x31
    movu       [dstq + 2*tmpq],      m0
    movu       [dstq + 2*tmpq + 32], m1
.next_ge64:
    add               src1q, src1_strideq
    add               src2q, src2_strideq
    add                dstq, dst_strideq
    dec                  hd
    jg .loop_ge64_row
%endif
.ret:
    RET
%endmacro

INIT_XMM sse2
INTERLEAVE_BYTES
%if HAVE_AVX2_EXTERNAL
INIT_YMM avx2
INTERLEAVE_BYTES
%endif

;------------------------------------------------------------------------------
; deinterleave_bytes(const uint8_t *src, uint8_t *dst1, uint8_t *dst2,
;                    int width, int height, int srcStride,
;                    int dst1Stride, int dst2Stride)
;------------------------------------------------------------------------------
%if HAVE_AVX2_EXTERNAL
INIT_YMM avx2
cglobal deinterleave_bytes, 8, 12, 9, src, dst1, dst2, w, h, src_stride, \
                                      dst1_stride, dst2_stride, cnt, n64, rem, tmp
    test                 wd, wd
    jle .ret
    test                 hd, hd
    jle .ret

    movsxdifnidn         wq, wd
    movsxdifnidn src_strideq, src_strided
    movsxdifnidn dst1_strideq, dst1_strided
    movsxdifnidn dst2_strideq, dst2_strided

    vpcmpeqb             m4, m4, m4
    vpsrlw               m4, m4, 8

    cmp                  wq, 64
    jge .row_ge64
    cmp                  wq, 32
    jge .row_ge32
    cmp                  wq, 16
    jge .row_ge16
    cmp                  wq, 8
    jge .row_ge8
    cmp                  wq, 4
    jge .row_ge4

.row_lt4:
    xor                cntq, cntq
.loop_scalar:
    mov                tmpb, [srcq + 2*cntq]
    mov       [dst1q + cntq], tmpb
    mov                tmpb, [srcq + 2*cntq + 1]
    mov       [dst2q + cntq], tmpb
    inc                cntq
    cmp                cntq, wq
    jl .loop_scalar
    add                srcq, src_strideq
    add               dst1q, dst1_strideq
    add               dst2q, dst2_strideq
    dec                  hd
    jg .row_lt4
    RET

.row_ge4:
    lea                remq, [wq - 4]
.loop_ge4:
    vmovq               xm0, [srcq]
    vpand               xm1, xm0, xm4
    vpsrlw              xm0, xm0, 8
    vpackuswb           xm1, xm1, xm0
    vmovd           [dst1q], xm1
    vpextrd         [dst2q], xm1, 2
    test               remq, remq
    jz .next_ge4
    vmovq               xm0, [srcq + 2*remq]
    vpand               xm1, xm0, xm4
    vpsrlw              xm0, xm0, 8
    vpackuswb           xm1, xm1, xm0
    vmovd    [dst1q + remq], xm1
    vpextrd  [dst2q + remq], xm1, 2
.next_ge4:
    add                srcq, src_strideq
    add               dst1q, dst1_strideq
    add               dst2q, dst2_strideq
    dec                  hd
    jg .loop_ge4
    RET

.row_ge8:
    lea                remq, [wq - 8]
.loop_ge8:
    vmovdqu             xm0, [srcq]
    vpand               xm1, xm0, xm4
    vpsrlw              xm0, xm0, 8
    vpackuswb           xm1, xm1, xm0
    vmovq           [dst1q], xm1
    vmovhps         [dst2q], xm1
    test               remq, remq
    jz .next_ge8
    vmovdqu             xm0, [srcq + 2*remq]
    vpand               xm1, xm0, xm4
    vpsrlw              xm0, xm0, 8
    vpackuswb           xm1, xm1, xm0
    vmovq    [dst1q + remq], xm1
    vmovhps  [dst2q + remq], xm1
.next_ge8:
    add                srcq, src_strideq
    add               dst1q, dst1_strideq
    add               dst2q, dst2_strideq
    dec                  hd
    jg .loop_ge8
    RET

.row_ge16:
    lea                remq, [wq - 16]
.loop_ge16:
    vmovdqu              m0, [srcq]
    vpand                m1, m0, m4
    vpsrlw               m0, m0, 8
    vpackuswb            m1, m1, m0
    vpermq               m1, m1, 0xD8
    vmovdqu         [dst1q], xm1
    vextracti128    [dst2q], m1, 1
    test               remq, remq
    jz .next_ge16
    vmovdqu              m0, [srcq + 2*remq]
    vpand                m1, m0, m4
    vpsrlw               m0, m0, 8
    vpackuswb            m1, m1, m0
    vpermq               m1, m1, 0xD8
    vmovdqu  [dst1q + remq], xm1
    vextracti128 [dst2q + remq], m1, 1
.next_ge16:
    add                srcq, src_strideq
    add               dst1q, dst1_strideq
    add               dst2q, dst2_strideq
    dec                  hd
    jg .loop_ge16
    RET

.row_ge32:
    lea                remq, [wq - 32]
.loop_ge32:
    vmovdqu              m0, [srcq]
    vmovdqu              m1, [srcq + 32]
    vpand                m2, m0, m4
    vpand                m3, m1, m4
    vpsrlw               m0, m0, 8
    vpsrlw               m1, m1, 8
    vpackuswb            m2, m2, m3
    vpackuswb            m0, m0, m1
    vpermq               m2, m2, 0xD8
    vpermq               m0, m0, 0xD8
    vmovdqu         [dst1q], m2
    vmovdqu         [dst2q], m0
    test               remq, remq
    jz .next_ge32
    vmovdqu              m0, [srcq + 2*remq]
    vmovdqu              m1, [srcq + 2*remq + 32]
    vpand                m2, m0, m4
    vpand                m3, m1, m4
    vpsrlw               m0, m0, 8
    vpsrlw               m1, m1, 8
    vpackuswb            m2, m2, m3
    vpackuswb            m0, m0, m1
    vpermq               m2, m2, 0xD8
    vpermq               m0, m0, 0xD8
    vmovdqu  [dst1q + remq], m2
    vmovdqu  [dst2q + remq], m0
.next_ge32:
    add                srcq, src_strideq
    add               dst1q, dst1_strideq
    add               dst2q, dst2_strideq
    dec                  hd
    jg .loop_ge32
    RET

.row_ge64:
    mov                n64q, wq
    and                n64q, -64
    mov                remq, wq
    and                remq, 63
    sub         src_strideq, n64q
    sub         src_strideq, n64q
    sub        dst1_strideq, n64q
    sub        dst2_strideq, n64q
    lea                tmpq, [remq - 32]
.loop_ge64_row:
    mov                cntq, n64q
.loop_ge64:
    vmovdqu              m0, [srcq]
    vmovdqu              m1, [srcq + 32]
    vmovdqu              m5, [srcq + 64]
    vmovdqu              m6, [srcq + 96]
    vpand                m2, m0, m4
    vpand                m3, m1, m4
    vpsrlw               m0, m0, 8
    vpsrlw               m1, m1, 8
    vpand                m7, m5, m4
    vpand                m8, m6, m4
    vpsrlw               m5, m5, 8
    vpsrlw               m6, m6, 8
    vpackuswb            m2, m2, m3
    vpackuswb            m0, m0, m1
    vpackuswb            m7, m7, m8
    vpackuswb            m5, m5, m6
    vpermq               m2, m2, 0xD8
    vpermq               m0, m0, 0xD8
    vpermq               m7, m7, 0xD8
    vpermq               m5, m5, 0xD8
    vmovdqu         [dst1q], m2
    vmovdqu         [dst2q], m0
    vmovdqu    [dst1q + 32], m7
    vmovdqu    [dst2q + 32], m5
    add                srcq, 128
    add               dst1q, 64
    add               dst2q, 64
    sub                cntq, 64
    jg .loop_ge64
    test               remq, remq
    jz .next_ge64
    cmp                remq, 32
    jl .tail_overlap_ge64
    vmovdqu              m0, [srcq]
    vmovdqu              m1, [srcq + 32]
    vpand                m2, m0, m4
    vpand                m3, m1, m4
    vpsrlw               m0, m0, 8
    vpsrlw               m1, m1, 8
    vpackuswb            m2, m2, m3
    vpackuswb            m0, m0, m1
    vpermq               m2, m2, 0xD8
    vpermq               m0, m0, 0xD8
    vmovdqu         [dst1q], m2
    vmovdqu         [dst2q], m0
    test               tmpq, tmpq
    jz .next_ge64
.tail_overlap_ge64:
    vmovdqu              m0, [srcq + 2*tmpq]
    vmovdqu              m1, [srcq + 2*tmpq + 32]
    vpand                m2, m0, m4
    vpand                m3, m1, m4
    vpsrlw               m0, m0, 8
    vpsrlw               m1, m1, 8
    vpackuswb            m2, m2, m3
    vpackuswb            m0, m0, m1
    vpermq               m2, m2, 0xD8
    vpermq               m0, m0, 0xD8
    vmovdqu  [dst1q + tmpq], m2
    vmovdqu  [dst2q + tmpq], m0
.next_ge64:
    add                srcq, src_strideq
    add               dst1q, dst1_strideq
    add               dst2q, dst2_strideq
    dec                  hd
    jg .loop_ge64_row
.ret:
    RET
%endif

%if HAVE_AVX512_EXTERNAL
INIT_ZMM avx512
cglobal deinterleave_bytes, 8, 12, 10, src, dst1, dst2, w, h, src_stride, \
                                       dst1_stride, dst2_stride, cnt, n128, rem, tmp
    test                 wd, wd
    jle .ret
    test                 hd, hd
    jle .ret

    movsxdifnidn         wq, wd
    movsxdifnidn src_strideq, src_strided
    movsxdifnidn dst1_strideq, dst1_strided
    movsxdifnidn dst2_strideq, dst2_strided

    vpternlogd           m4, m4, m4, 0xff
    vpsrlw               m4, m4, 8
    vmovdqa64            m5, [perm_deint_zmm]

    cmp                  wq, 128
    jge .row_ge128
    cmp                  wq, 64
    jge .row_ge64

    mov                tmpq, -1
    shlx               tmpq, tmpq, wq
    not                tmpq
    kmovq                k1, tmpq
    kmovd                k2, tmpd
    shr                tmpq, 32
    kmovd                k3, tmpd
.row_lt64:
    vmovdqu16     m0{k2}{z}, [srcq]
    vmovdqu16     m1{k3}{z}, [srcq + 64]
    vpandq               m2, m0, m4
    vpandq               m3, m1, m4
    vpsrlw               m0, m0, 8
    vpsrlw               m1, m1, 8
    vpackuswb            m2, m2, m3
    vpackuswb            m0, m0, m1
    vpermq               m2, m5, m2
    vpermq               m0, m5, m0
    vmovdqu8    [dst1q]{k1}, m2
    vmovdqu8    [dst2q]{k1}, m0
    add                srcq, src_strideq
    add               dst1q, dst1_strideq
    add               dst2q, dst2_strideq
    dec                  hd
    jg .row_lt64
    RET

.row_ge64:
    lea                remq, [wq - 64]
.loop_ge64:
    vmovdqu8             m0, [srcq]
    vmovdqu8             m1, [srcq + 64]
    vpandq               m2, m0, m4
    vpandq               m3, m1, m4
    vpsrlw               m0, m0, 8
    vpsrlw               m1, m1, 8
    vpackuswb            m2, m2, m3
    vpackuswb            m0, m0, m1
    vpermq               m2, m5, m2
    vpermq               m0, m5, m0
    vmovdqu8        [dst1q], m2
    vmovdqu8        [dst2q], m0
    test               remq, remq
    jz .next_ge64
    vmovdqu8             m0, [srcq + 2*remq]
    vmovdqu8             m1, [srcq + 2*remq + 64]
    vpandq               m2, m0, m4
    vpandq               m3, m1, m4
    vpsrlw               m0, m0, 8
    vpsrlw               m1, m1, 8
    vpackuswb            m2, m2, m3
    vpackuswb            m0, m0, m1
    vpermq               m2, m5, m2
    vpermq               m0, m5, m0
    vmovdqu8 [dst1q + remq], m2
    vmovdqu8 [dst2q + remq], m0
.next_ge64:
    add                srcq, src_strideq
    add               dst1q, dst1_strideq
    add               dst2q, dst2_strideq
    dec                  hd
    jg .loop_ge64
    RET

.row_ge128:
    mov               n128q, wq
    and               n128q, -128
    mov                remq, wq
    and                remq, 127
    sub         src_strideq, n128q
    sub         src_strideq, n128q
    sub        dst1_strideq, n128q
    sub        dst2_strideq, n128q
    lea                tmpq, [remq - 64]
.loop_ge128_row:
    mov                cntq, n128q
.loop_ge128:
    vmovdqu8             m0, [srcq]
    vmovdqu8             m1, [srcq + 64]
    vmovdqu8             m6, [srcq + 128]
    vmovdqu8             m7, [srcq + 192]
    vpandq               m2, m0, m4
    vpandq               m3, m1, m4
    vpsrlw               m0, m0, 8
    vpsrlw               m1, m1, 8
    vpandq               m8, m6, m4
    vpandq               m9, m7, m4
    vpsrlw               m6, m6, 8
    vpsrlw               m7, m7, 8
    vpackuswb            m2, m2, m3
    vpackuswb            m0, m0, m1
    vpackuswb            m8, m8, m9
    vpackuswb            m6, m6, m7
    vpermq               m2, m5, m2
    vpermq               m0, m5, m0
    vpermq               m8, m5, m8
    vpermq               m6, m5, m6
    vmovdqu8        [dst1q], m2
    vmovdqu8        [dst2q], m0
    vmovdqu8   [dst1q + 64], m8
    vmovdqu8   [dst2q + 64], m6
    add                srcq, 256
    add               dst1q, 128
    add               dst2q, 128
    sub                cntq, 128
    jg .loop_ge128
    test               remq, remq
    jz .next_ge128
    cmp                remq, 64
    jl .tail_overlap_ge128
    vmovdqu8             m0, [srcq]
    vmovdqu8             m1, [srcq + 64]
    vpandq               m2, m0, m4
    vpandq               m3, m1, m4
    vpsrlw               m0, m0, 8
    vpsrlw               m1, m1, 8
    vpackuswb            m2, m2, m3
    vpackuswb            m0, m0, m1
    vpermq               m2, m5, m2
    vpermq               m0, m5, m0
    vmovdqu8        [dst1q], m2
    vmovdqu8        [dst2q], m0
    test               tmpq, tmpq
    jz .next_ge128
.tail_overlap_ge128:
    vmovdqu8             m0, [srcq + 2*tmpq]
    vmovdqu8             m1, [srcq + 2*tmpq + 64]
    vpandq               m2, m0, m4
    vpandq               m3, m1, m4
    vpsrlw               m0, m0, 8
    vpsrlw               m1, m1, 8
    vpackuswb            m2, m2, m3
    vpackuswb            m0, m0, m1
    vpermq               m2, m5, m2
    vpermq               m0, m5, m0
    vmovdqu8 [dst1q + tmpq], m2
    vmovdqu8 [dst2q + tmpq], m0
.next_ge128:
    add                srcq, src_strideq
    add               dst1q, dst1_strideq
    add               dst2q, dst2_strideq
    dec                  hd
    jg .loop_ge128_row
.ret:
    RET
%endif
%endif
