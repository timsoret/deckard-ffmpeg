;******************************************************************************
;* optimized bswap buffer functions
;* Copyright (c) 2008 Loren Merritt
;* Copyright (c) 2003-2013 Michael Niedermayer
;* Copyright (c) 2013 Daniel Kang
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

SECTION_RODATA
pb_bswap32: db 3, 2, 1, 0, 7, 6, 5, 4, 11, 10, 9, 8, 15, 14, 13, 12
pb_bswap16: db 1, 0, 3, 2, 5, 4, 7, 6, 9, 8, 11, 10, 13, 12, 15, 14

%if ARCH_X86_64 && HAVE_AVX512_EXTERNAL
pd_mask32:
    dd 0x00000000, 0x00000001, 0x00000003, 0x00000007
    dd 0x0000000f, 0x0000001f, 0x0000003f, 0x0000007f
    dd 0x000000ff, 0x000001ff, 0x000003ff, 0x000007ff
    dd 0x00000fff, 0x00001fff, 0x00003fff, 0x00007fff
    dd 0x0000ffff, 0x0001ffff, 0x0003ffff, 0x0007ffff
    dd 0x000fffff, 0x001fffff, 0x003fffff, 0x007fffff
    dd 0x00ffffff, 0x01ffffff, 0x03ffffff, 0x07ffffff
    dd 0x0fffffff, 0x1fffffff, 0x3fffffff, 0x7fffffff
%endif

cextern pb_80

SECTION .text

; %1 = aligned/unaligned
%macro BSWAP_LOOPS  1
    mov      r3d, r2d
%if cpuflag(avx2)
    sar      r3d, 4
    jz       .left8_%1
%else
    sar      r3d, 3
    jz       .left4_%1
%endif
.loop8_%1:
    mov%1    m0, [r1 +  0]
    mov%1    m1, [r1 + mmsize]
%if cpuflag(ssse3)||cpuflag(avx2)
    pshufb   m0, m2
    pshufb   m1, m2
    mov%1    [r0 +  0], m0
    mov%1    [r0 + mmsize], m1
%else
    pshuflw  m0, m0, 10110001b
    pshuflw  m1, m1, 10110001b
    pshufhw  m0, m0, 10110001b
    pshufhw  m1, m1, 10110001b
    mova     m2, m0
    mova     m3, m1
    psllw    m0, 8
    psllw    m1, 8
    psrlw    m2, 8
    psrlw    m3, 8
    por      m2, m0
    por      m3, m1
    mov%1    [r0 +  0], m2
    mov%1    [r0 + 16], m3
%endif
    add      r0, mmsize*2
    add      r1, mmsize*2
    dec      r3d
    jnz      .loop8_%1
%if cpuflag(avx2)
.left8_%1:
    test     r2d, 8
    jz       .left4_%1
    mov%1    m0, [r1]
    pshufb   m0, m2
    mov%1    [r0 +  0], m0
    add r1, mmsize
    add r0, mmsize
%endif
.left4_%1:
    test     r2d, 4
    jz       .left
    mov%1    xm0, [r1]
%if cpuflag(ssse3)
    pshufb   xm0, xm2
    mov%1    [r0], xm0
%else
    pshuflw  m0, m0, 10110001b
    pshufhw  m0, m0, 10110001b
    mova     m2, m0
    psllw    m0, 8
    psrlw    m2, 8
    por      m2, m0
    mov%1    [r0], m2
%endif
    add      r1, 16
    add      r0, 16
%endmacro

; void ff_bswap_buf(uint32_t *dst, const uint32_t *src, int w);
%macro BSWAP32_BUF 0
%if cpuflag(avx2)
cglobal bswap32_buf, 3,4,3
    vbroadcasti128  m2, [pb_bswap32]
    BSWAP_LOOPS  u
%else
%if cpuflag(ssse3)
cglobal bswap32_buf, 3,4,3
    mova     m2, [pb_bswap32]
    mov      r3, r1
%else
cglobal bswap32_buf, 3,4,5
    mov      r3, r1
%endif
    or       r3, r0
    test     r3, mmsize - 1
    jz       .start_align
    BSWAP_LOOPS  u
    jmp      .left
.start_align:
    BSWAP_LOOPS  a
%endif
.left:
%if cpuflag(ssse3)
    test     r2d, 2
    jz       .left1
    movq     xm0, [r1]
    pshufb   xm0, xm2
    movq     [r0], xm0
    add      r1, 8
    add      r0, 8
.left1:
    test     r2d, 1
    jz       .end
    mov      r2d, [r1]
    bswap    r2d
    mov      [r0], r2d
%else
    and      r2d, 3
    jz       .end
.loop2:
    mov      r3d, [r1]
    bswap    r3d
    mov      [r0], r3d
    add      r1, 4
    add      r0, 4
    dec      r2d
    jnz      .loop2
%endif
.end:
    RET
%endmacro

INIT_XMM sse2
BSWAP32_BUF

INIT_XMM ssse3
BSWAP32_BUF

; void ff_bswap16_buf_ssse3(uint16_t *dst, const uint16_t *src, int len);
cglobal bswap16_buf, 3,4,3
    test     r2d, r2d
    jle      .end
    mova     m2, [pb_bswap16]
    mov      r3d, r2d
    sar      r3d, 4
    jz       .left8
.loop16:
    movu     m0, [r1]
    movu     m1, [r1 + 16]
    pshufb   m0, m2
    pshufb   m1, m2
    movu     [r0], m0
    movu     [r0 + 16], m1
    add      r1, 32
    add      r0, 32
    dec      r3d
    jnz      .loop16
.left8:
    test     r2d, 8
    jz       .left4
    movu     m0, [r1]
    pshufb   m0, m2
    movu     [r0], m0
    add      r1, 16
    add      r0, 16
.left4:
    test     r2d, 4
    jz       .left2
    movq     m0, [r1]
    pshufb   m0, m2
    movq     [r0], m0
    add      r1, 8
    add      r0, 8
.left2:
    test     r2d, 2
    jz       .left1
    movd     m0, [r1]
    pshufb   m0, m2
    movd     [r0], m0
    add      r1, 4
    add      r0, 4
.left1:
    test     r2d, 1
    jz       .end
    movzx    r3d, word [r1]
    rol      r3w, 8
    mov      [r0], r3w
.end:
    RET

%if HAVE_AVX2_EXTERNAL
INIT_YMM avx2
BSWAP32_BUF

; void ff_bswap16_buf_avx2(uint16_t *dst, const uint16_t *src, int len);
cglobal bswap16_buf, 3,4,5
    test            r2d, r2d
    jle             .end
    vbroadcasti128  m2, [pb_bswap16]
    cmp             r2d, 64
    jl              .left32
.loop64:
    vmovdqu         m0, [r1]
    vmovdqu         m1, [r1 + 32]
    vmovdqu         m3, [r1 + 64]
    vmovdqu         m4, [r1 + 96]
    vpshufb         m0, m0, m2
    vpshufb         m1, m1, m2
    vpshufb         m3, m3, m2
    vpshufb         m4, m4, m2
    vmovdqu         [r0], m0
    vmovdqu         [r0 + 32], m1
    vmovdqu         [r0 + 64], m3
    vmovdqu         [r0 + 96], m4
    add             r1, 128
    add             r0, 128
    sub             r2d, 64
    cmp             r2d, 64
    jge             .loop64
.left32:
    test            r2d, 32
    jz              .left16
    vmovdqu         m0, [r1]
    vmovdqu         m1, [r1 + 32]
    vpshufb         m0, m0, m2
    vpshufb         m1, m1, m2
    vmovdqu         [r0], m0
    vmovdqu         [r0 + 32], m1
    add             r1, 64
    add             r0, 64
.left16:
    test            r2d, 16
    jz              .left8
    vmovdqu         m0, [r1]
    vpshufb         m0, m0, m2
    vmovdqu         [r0], m0
    add             r1, 32
    add             r0, 32
.left8:
    test            r2d, 8
    jz              .left4
    vmovdqu         xm0, [r1]
    vpshufb         xm0, xm0, xm2
    vmovdqu         [r0], xm0
    add             r1, 16
    add             r0, 16
.left4:
    test            r2d, 4
    jz              .left2
    vmovq           xm0, [r1]
    vpshufb         xm0, xm0, xm2
    vmovq           [r0], xm0
    add             r1, 8
    add             r0, 8
.left2:
    test            r2d, 2
    jz              .left1
    vmovd           xm0, [r1]
    vpshufb         xm0, xm0, xm2
    vmovd           [r0], xm0
    add             r1, 4
    add             r0, 4
.left1:
    test            r2d, 1
    jz              .end
    movzx           r3d, word [r1]
    rol             r3w, 8
    mov             [r0], r3w
.end:
    RET
%endif

%if ARCH_X86_64 && HAVE_AVX512_EXTERNAL
INIT_ZMM avx512
; void ff_bswap16_buf_avx512(uint16_t *dst, const uint16_t *src, int len);
cglobal bswap16_buf, 3,4,5
    test             r2d, r2d
    jle              .end
    vbroadcasti32x4  m2, [pb_bswap16]
    cmp              r2d, 128
    jl               .check32
.loop128:
    vmovdqu16        m0, [r1]
    vmovdqu16        m1, [r1 + 64]
    vmovdqu16        m3, [r1 + 128]
    vmovdqu16        m4, [r1 + 192]
    vpshufb          m0, m0, m2
    vpshufb          m1, m1, m2
    vpshufb          m3, m3, m2
    vpshufb          m4, m4, m2
    vmovdqu16        [r0], m0
    vmovdqu16        [r0 + 64], m1
    vmovdqu16        [r0 + 128], m3
    vmovdqu16        [r0 + 192], m4
    add              r1, 256
    add              r0, 256
    sub              r2d, 128
    cmp              r2d, 128
    jge              .loop128
.check32:
    cmp              r2d, 32
    jl               .tail
.loop32:
    vmovdqu16        m0, [r1]
    vpshufb          m0, m0, m2
    vmovdqu16        [r0], m0
    add              r1, 64
    add              r0, 64
    sub              r2d, 32
    cmp              r2d, 32
    jge              .loop32
.tail:
    test             r2d, r2d
    jz               .end
    lea              r3, [pd_mask32]
    mov              r2d, r2d
    kmovd            k1, [r3 + r2*4]
    vmovdqu16        m0{k1}{z}, [r1]
    vpshufb          m0, m0, m2
    vmovdqu16        [r0]{k1}, m0
.end:
    RET
%endif
