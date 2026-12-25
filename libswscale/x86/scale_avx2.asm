;******************************************************************************
;* x86-optimized horizontal line scaling functions
;* Copyright 2020 Google LLC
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
;* Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA
;******************************************************************************

%include "libavutil/x86/x86util.asm"

SECTION_RODATA 32

swizzle:        dd 0, 4, 1, 5, 2, 6, 3, 7
pw_4_12:        times 8 dw 4, 12
pw_12_4:        times 8 dw 12, 4
pb_16_48:       times 16 db 16, 48
pb_48_16:       times 16 db 48, 16
pb_interleave_w4: times 2 db 0,1, 8,9, 2,3, 10,11, 4,5, 12,13, 6,7, 14,15
shuf_3to2_p01:    times 2 db 0,1,2,3, 6,7,8,9, -1,-1,-1,-1, -1,-1,-1,-1
shuf_3to2_p12:    times 2 db 2,3,4,5, 8,9,10,11, -1,-1,-1,-1, -1,-1,-1,-1
shuf_3to2_p20:    times 2 db 4,5,6,7, 10,11,12,13, -1,-1,-1,-1, -1,-1,-1,-1

SECTION .text

;-----------------------------------------------------------------------------
; horizontal line scaling
;
; void hscale8to15_<filterSize>_<opt>
;                   (SwsInternal *c, int16_t *dst,
;                    int dstW, const uint8_t *src,
;                    const int16_t *filter,
;                    const int32_t *filterPos, int filterSize);
;
; Scale one horizontal line. Input is 8-bit width. Filter is 14 bits. Output is
; 15 bits (in int16_t). Each output pixel is generated from $filterSize input
; pixels, the position of the first pixel is given in filterPos[nOutputPixel].
; Uses standard unshuffled filter/filterPos layout (gather-free, zero
; SLOW_GATHER penalty on all Intel & AMD AVX2 CPUs).
;-----------------------------------------------------------------------------

%if ARCH_X86_64
%if HAVE_AVX2_EXTERNAL
INIT_YMM avx2

;-----------------------------------------------------------------------------
; 8-bit 4-tap horizontal scaler (gather-free AVX2, 16 px/iter + .tail8/.tail4/.tail1)
; Uses only 7 GP regs & 6 YMM regs (zero extra Win64 GP/XMM callee saves).
;-----------------------------------------------------------------------------
cglobal hscale8to15_4, 6, 7, 6, pos0, dst, w, src, filter, fltpos, pos1
    movsxd          wq, wd
    test            wq, wq
    jle .end
    cmp             wq, 16
    jl .tail8

.loop16:
    movsxd       pos0q, dword [fltposq +  0]
    movsxd       pos1q, dword [fltposq +  4]
    vmovd          xm0, [srcq + pos0q]
    vpinsrd        xm0, xm0, [srcq + pos1q], 1
    movsxd       pos0q, dword [fltposq +  8]
    movsxd       pos1q, dword [fltposq + 12]
    vpinsrd        xm0, xm0, [srcq + pos0q], 2
    vpinsrd        xm0, xm0, [srcq + pos1q], 3
    vpmovzxbw       m0, xm0

    movsxd       pos0q, dword [fltposq + 16]
    movsxd       pos1q, dword [fltposq + 20]
    vmovd          xm1, [srcq + pos0q]
    vpinsrd        xm1, xm1, [srcq + pos1q], 1
    movsxd       pos0q, dword [fltposq + 24]
    movsxd       pos1q, dword [fltposq + 28]
    vpinsrd        xm1, xm1, [srcq + pos0q], 2
    vpinsrd        xm1, xm1, [srcq + pos1q], 3
    vpmovzxbw       m1, xm1

    vpmaddwd        m0, m0, [filterq +  0]
    vpmaddwd        m1, m1, [filterq + 32]
    vphaddd         m0, m0, m1

    movsxd       pos0q, dword [fltposq + 32]
    movsxd       pos1q, dword [fltposq + 36]
    vmovd          xm2, [srcq + pos0q]
    vpinsrd        xm2, xm2, [srcq + pos1q], 1
    movsxd       pos0q, dword [fltposq + 40]
    movsxd       pos1q, dword [fltposq + 44]
    vpinsrd        xm2, xm2, [srcq + pos0q], 2
    vpinsrd        xm2, xm2, [srcq + pos1q], 3
    vpmovzxbw       m2, xm2

    movsxd       pos0q, dword [fltposq + 48]
    movsxd       pos1q, dword [fltposq + 52]
    vmovd          xm3, [srcq + pos0q]
    vpinsrd        xm3, xm3, [srcq + pos1q], 1
    movsxd       pos0q, dword [fltposq + 56]
    movsxd       pos1q, dword [fltposq + 60]
    vpinsrd        xm3, xm3, [srcq + pos0q], 2
    vpinsrd        xm3, xm3, [srcq + pos1q], 3
    vpmovzxbw       m3, xm3

    vpmaddwd        m2, m2, [filterq + 64]
    vpmaddwd        m3, m3, [filterq + 96]
    vphaddd         m2, m2, m3

    vpsrad          m0, m0, 7
    vpsrad          m2, m2, 7
    vpackssdw       m0, m0, m2
    vmovdqa         m5, [swizzle]
    vpermd          m0, m5, m0
    vmovdqu     [dstq], m0

    add        filterq, 128
    add        fltposq, 64
    add           dstq, 32
    sub             wq, 16
    cmp             wq, 16
    jge .loop16

.tail8:
    cmp             wq, 8
    jl .tail4
    movsxd       pos0q, dword [fltposq +  0]
    movsxd       pos1q, dword [fltposq +  4]
    vmovd          xm0, [srcq + pos0q]
    vpinsrd        xm0, xm0, [srcq + pos1q], 1
    movsxd       pos0q, dword [fltposq +  8]
    movsxd       pos1q, dword [fltposq + 12]
    vpinsrd        xm0, xm0, [srcq + pos0q], 2
    vpinsrd        xm0, xm0, [srcq + pos1q], 3
    vpmovzxbw       m0, xm0

    movsxd       pos0q, dword [fltposq + 16]
    movsxd       pos1q, dword [fltposq + 20]
    vmovd          xm1, [srcq + pos0q]
    vpinsrd        xm1, xm1, [srcq + pos1q], 1
    movsxd       pos0q, dword [fltposq + 24]
    movsxd       pos1q, dword [fltposq + 28]
    vpinsrd        xm1, xm1, [srcq + pos0q], 2
    vpinsrd        xm1, xm1, [srcq + pos1q], 3
    vpmovzxbw       m1, xm1

    vpmaddwd        m0, m0, [filterq +  0]
    vpmaddwd        m1, m1, [filterq + 32]
    vphaddd         m0, m0, m1              ; L0=[p0,p1,p4,p5], L1=[p2,p3,p6,p7]
    vpsrad          m0, m0, 7
    vpackssdw       m0, m0, m0              ; L0=[p0,p1,p4,p5|...], L1=[p2,p3,p6,p7|...]
    vextracti128   xm1, m0, 1
    vpunpckldq     xm0, xm0, xm1            ; [p0,p1,p2,p3, p4,p5,p6,p7]
    vmovdqu     [dstq], xm0
    add        filterq, 64
    add        fltposq, 32
    add           dstq, 16
    sub             wq, 8

.tail4:
    cmp             wq, 4
    jl .tail1
    movsxd       pos0q, dword [fltposq +  0]
    movsxd       pos1q, dword [fltposq +  4]
    vmovd          xm0, [srcq + pos0q]
    vpinsrd        xm0, xm0, [srcq + pos1q], 1
    movsxd       pos0q, dword [fltposq +  8]
    movsxd       pos1q, dword [fltposq + 12]
    vpinsrd        xm0, xm0, [srcq + pos0q], 2
    vpinsrd        xm0, xm0, [srcq + pos1q], 3
    vpmovzxbw       m0, xm0
    vpmaddwd        m0, m0, [filterq]
    vextracti128   xm1, m0, 1
    vphaddd        xm0, xm0, xm1
    vpsrad         xm0, xm0, 7
    vpackssdw      xm0, xm0, xm0
    vmovq       [dstq], xm0
    add        filterq, 32
    add        fltposq, 16
    add           dstq, 8
    sub             wq, 4

.tail1:
    test            wq, wq
    jle .end
.tail1_loop:
    movsxd       pos0q, dword [fltposq]
    vmovd          xm0, [srcq + pos0q]
    vpmovzxbw      xm0, xm0
    vmovq          xm1, [filterq]
    vpmaddwd       xm0, xm0, xm1
    vphaddd        xm0, xm0, xm0
    vpsrad         xm0, xm0, 7
    vpackssdw      xm0, xm0, xm0
    vpextrw     [dstq], xm0, 0
    add        filterq, 8
    add        fltposq, 4
    add           dstq, 2
    dec             wq
    jg .tail1_loop
.end:
    RET

;-----------------------------------------------------------------------------
; 8-bit 8-tap horizontal scaler (gather-free AVX2, pure-INT domain, 16 px/iter)
; Uses only 7 GP regs (zero extra Win64 GP callee saves).
;-----------------------------------------------------------------------------
cglobal hscale8to15_8, 6, 7, 7, pos0, dst, w, src, filter, fltpos, pos1
    movsxd          wq, wd
    test            wq, wq
    jle .end
    cmp             wq, 16
    jl .tail8

.loop16:
    ; First 8 pixels -> m6 (L0=[p0,p2,p4,p6], L1=[p1,p3,p5,p7])
    movsxd       pos0q, dword [fltposq +  0]
    movsxd       pos1q, dword [fltposq +  4]
    vmovq          xm0, [srcq + pos0q]
    vmovq          xm4, [srcq + pos1q]
    vpunpcklqdq    xm0, xm0, xm4
    vpmovzxbw       m0, xm0
    movsxd       pos0q, dword [fltposq +  8]
    movsxd       pos1q, dword [fltposq + 12]
    vmovq          xm1, [srcq + pos0q]
    vmovq          xm5, [srcq + pos1q]
    vpunpcklqdq    xm1, xm1, xm5
    vpmovzxbw       m1, xm1

    movsxd       pos0q, dword [fltposq + 16]
    movsxd       pos1q, dword [fltposq + 20]
    vmovq          xm2, [srcq + pos0q]
    vmovq          xm4, [srcq + pos1q]
    vpunpcklqdq    xm2, xm2, xm4
    vpmovzxbw       m2, xm2
    movsxd       pos0q, dword [fltposq + 24]
    movsxd       pos1q, dword [fltposq + 28]
    vmovq          xm3, [srcq + pos0q]
    vmovq          xm5, [srcq + pos1q]
    vpunpcklqdq    xm3, xm3, xm5
    vpmovzxbw       m3, xm3

    vpmaddwd        m0, m0, [filterq +  0]
    vpmaddwd        m1, m1, [filterq + 32]
    vpmaddwd        m2, m2, [filterq + 64]
    vpmaddwd        m3, m3, [filterq + 96]
    vphaddd         m0, m0, m1
    vphaddd         m2, m2, m3
    vphaddd         m6, m0, m2
    vpsrad          m6, m6, 7

    ; Next 8 pixels -> m0 (L0=[p8,p10,p12,p14], L1=[p9,p11,p13,p15])
    movsxd       pos0q, dword [fltposq + 32]
    movsxd       pos1q, dword [fltposq + 36]
    vmovq          xm0, [srcq + pos0q]
    vmovq          xm4, [srcq + pos1q]
    vpunpcklqdq    xm0, xm0, xm4
    vpmovzxbw       m0, xm0
    movsxd       pos0q, dword [fltposq + 40]
    movsxd       pos1q, dword [fltposq + 44]
    vmovq          xm1, [srcq + pos0q]
    vmovq          xm5, [srcq + pos1q]
    vpunpcklqdq    xm1, xm1, xm5
    vpmovzxbw       m1, xm1

    movsxd       pos0q, dword [fltposq + 48]
    movsxd       pos1q, dword [fltposq + 52]
    vmovq          xm2, [srcq + pos0q]
    vmovq          xm4, [srcq + pos1q]
    vpunpcklqdq    xm2, xm2, xm4
    vpmovzxbw       m2, xm2
    movsxd       pos0q, dword [fltposq + 56]
    movsxd       pos1q, dword [fltposq + 60]
    vmovq          xm3, [srcq + pos0q]
    vmovq          xm5, [srcq + pos1q]
    vpunpcklqdq    xm3, xm3, xm5
    vpmovzxbw       m3, xm3

    vpmaddwd        m0, m0, [filterq + 128]
    vpmaddwd        m1, m1, [filterq + 160]
    vpmaddwd        m2, m2, [filterq + 192]
    vpmaddwd        m3, m3, [filterq + 224]
    vphaddd         m0, m0, m1
    vphaddd         m2, m2, m3
    vphaddd         m0, m0, m2
    vpsrad          m0, m0, 7

    ; Pack & interleave even (L0) with odd (L1) directly without swizzle register
    vpackssdw       m0, m6, m0              ; L0=[p0,p2,p4,p6,p8,p10,p12,p14], L1=[p1,p3,p5,p7,p9,p11,p13,p15]
    vextracti128   xm1, m0, 1
    vpunpcklwd     xm2, xm0, xm1            ; [p0..p7]
    vpunpckhwd     xm3, xm0, xm1            ; [p8..p15]
    vmovdqu [dstq +  0], xm2
    vmovdqu [dstq + 16], xm3

    add        filterq, 256
    add        fltposq, 64
    add           dstq, 32
    sub             wq, 16
    cmp             wq, 16
    jge .loop16

.tail8:
    cmp             wq, 8
    jl .tail4
    movsxd       pos0q, dword [fltposq +  0]
    movsxd       pos1q, dword [fltposq +  4]
    vmovq          xm0, [srcq + pos0q]
    vmovq          xm4, [srcq + pos1q]
    vpunpcklqdq    xm0, xm0, xm4
    vpmovzxbw       m0, xm0
    movsxd       pos0q, dword [fltposq +  8]
    movsxd       pos1q, dword [fltposq + 12]
    vmovq          xm1, [srcq + pos0q]
    vmovq          xm5, [srcq + pos1q]
    vpunpcklqdq    xm1, xm1, xm5
    vpmovzxbw       m1, xm1

    movsxd       pos0q, dword [fltposq + 16]
    movsxd       pos1q, dword [fltposq + 20]
    vmovq          xm2, [srcq + pos0q]
    vmovq          xm4, [srcq + pos1q]
    vpunpcklqdq    xm2, xm2, xm4
    vpmovzxbw       m2, xm2
    movsxd       pos0q, dword [fltposq + 24]
    movsxd       pos1q, dword [fltposq + 28]
    vmovq          xm3, [srcq + pos0q]
    vmovq          xm5, [srcq + pos1q]
    vpunpcklqdq    xm3, xm3, xm5
    vpmovzxbw       m3, xm3

    vpmaddwd        m0, m0, [filterq +  0]
    vpmaddwd        m1, m1, [filterq + 32]
    vpmaddwd        m2, m2, [filterq + 64]
    vpmaddwd        m3, m3, [filterq + 96]
    vphaddd         m0, m0, m1
    vphaddd         m2, m2, m3
    vphaddd         m0, m0, m2
    vpsrad          m0, m0, 7
    vpackssdw       m0, m0, m0
    vextracti128   xm1, m0, 1
    vpunpcklwd     xm0, xm0, xm1
    vmovdqu     [dstq], xm0
    add        filterq, 128
    add        fltposq, 32
    add           dstq, 16
    sub             wq, 8

.tail4:
    cmp             wq, 4
    jl .tail1
    movsxd       pos0q, dword [fltposq +  0]
    movsxd       pos1q, dword [fltposq +  4]
    vmovq          xm0, [srcq + pos0q]
    vmovq          xm4, [srcq + pos1q]
    vpunpcklqdq    xm0, xm0, xm4
    vpmovzxbw       m0, xm0
    movsxd       pos0q, dword [fltposq +  8]
    movsxd       pos1q, dword [fltposq + 12]
    vmovq          xm1, [srcq + pos0q]
    vmovq          xm5, [srcq + pos1q]
    vpunpcklqdq    xm1, xm1, xm5
    vpmovzxbw       m1, xm1
    vpmaddwd        m0, m0, [filterq +  0]
    vpmaddwd        m1, m1, [filterq + 32]
    vphaddd         m0, m0, m1
    vextracti128   xm1, m0, 1
    vphaddd        xm0, xm0, xm1            ; [p0, p2, p1, p3]
    vpshufd        xm0, xm0, 0xD8           ; [p0, p1, p2, p3]
    vpsrad         xm0, xm0, 7
    vpackssdw      xm0, xm0, xm0
    vmovq       [dstq], xm0
    add        filterq, 64
    add        fltposq, 16
    add           dstq, 8
    sub             wq, 4

.tail1:
    test            wq, wq
    jle .end
.tail1_loop:
    movsxd       pos0q, dword [fltposq]
    vpmovzxbw      xm0, qword [srcq + pos0q]
    vpmaddwd       xm0, xm0, [filterq]
    vphaddd        xm0, xm0, xm0
    vphaddd        xm0, xm0, xm0
    vpsrad         xm0, xm0, 7
    vpackssdw      xm0, xm0, xm0
    vpextrw     [dstq], xm0, 0
    add        filterq, 16
    add        fltposq, 4
    add           dstq, 2
    dec             wq
    jg .tail1_loop
.end:
    RET

;-----------------------------------------------------------------------------
; 8-bit general horizontal scaler for any filterSize % 4 == 0 (gather-free AVX2)
; - Dedicated split-pair 4 px/iter fast path for filterSize == 12
; - 16-contiguous-tap x 4 px/iter (= 64 taps/inner iter, ZERO vinserti128,
;   ZERO vmovhps, only 4 Port-5 uops per 64 taps!) for filterSize >= 16
; - Exact OOB-safe .tail1 for any dstW.
;-----------------------------------------------------------------------------
cglobal hscale8to15_X4, 7, 15, 8, pos0, dst, w, src, filter, fltpos, fltsize16, pos1, pos2, pos3, fltstep, k, fltp1, fltp2, fltp3
    movsxd          wq, wd
    test            wq, wq
    jle .end
    movsxd  fltsize16q, fltsize16d
    lea       fltstepq, [fltsize16q*2]      ; bytes per pixel's filter
    cmp     fltsize16q, 12
    je .fs12_entry
    and     fltsize16q, ~15

.loop4:
    cmp             wq, 4
    jl .tail1
    movsxd       pos0q, dword [fltposq +  0]
    movsxd       pos1q, dword [fltposq +  4]
    movsxd       pos2q, dword [fltposq +  8]
    movsxd       pos3q, dword [fltposq + 12]
    add          pos0q, srcq
    add          pos1q, srcq
    add          pos2q, srcq
    add          pos3q, srcq
    lea         fltp1q, [filterq + fltstepq]
    lea         fltp2q, [fltp1q  + fltstepq]
    lea         fltp3q, [fltp2q  + fltstepq]
    vpxor           m4, m4, m4
    vpxor           m5, m5, m5
    vpxor           m6, m6, m6
    vpxor           m7, m7, m7
    xor             kq, kq
    test    fltsize16q, fltsize16q
    jz .rem8

.inner16:
    vpmovzxbw       m0, [pos0q + kq]
    vpmaddwd        m0, m0, [filterq + kq*2]
    vpaddd          m4, m4, m0
    vpmovzxbw       m1, [pos1q + kq]
    vpmaddwd        m1, m1, [fltp1q + kq*2]
    vpaddd          m5, m5, m1
    vpmovzxbw       m2, [pos2q + kq]
    vpmaddwd        m2, m2, [fltp2q + kq*2]
    vpaddd          m6, m6, m2
    vpmovzxbw       m3, [pos3q + kq]
    vpmaddwd        m3, m3, [fltp3q + kq*2]
    vpaddd          m7, m7, m3
    add             kq, 16
    cmp             kq, fltsize16q
    jl .inner16

.rem8:
    test      fltstepd, 16                  ; fltsize & 8 ?
    jz .rem4
    vpmovzxbw      xm0, qword [pos0q + kq]
    vpmaddwd       xm0, xm0, [filterq + kq*2]
    vpaddd          m4, m4, m0
    vpmovzxbw      xm1, qword [pos1q + kq]
    vpmaddwd       xm1, xm1, [fltp1q + kq*2]
    vpaddd          m5, m5, m1
    vpmovzxbw      xm2, qword [pos2q + kq]
    vpmaddwd       xm2, xm2, [fltp2q + kq*2]
    vpaddd          m6, m6, m2
    vpmovzxbw      xm3, qword [pos3q + kq]
    vpmaddwd       xm3, xm3, [fltp3q + kq*2]
    vpaddd          m7, m7, m3
    add             kq, 8

.rem4:
    test      fltstepd, 8                   ; fltsize & 4 ?
    jz .reduce4
    vmovd          xm0, [pos0q + kq]
    vpmovzxbw      xm0, xm0
    vmovq          xm1, [filterq + kq*2]
    vpmaddwd       xm0, xm0, xm1
    vpaddd          m4, m4, m0
    vmovd          xm0, [pos1q + kq]
    vpmovzxbw      xm0, xm0
    vmovq          xm1, [fltp1q + kq*2]
    vpmaddwd       xm0, xm0, xm1
    vpaddd          m5, m5, m0
    vmovd          xm0, [pos2q + kq]
    vpmovzxbw      xm0, xm0
    vmovq          xm1, [fltp2q + kq*2]
    vpmaddwd       xm0, xm0, xm1
    vpaddd          m6, m6, m0
    vmovd          xm0, [pos3q + kq]
    vpmovzxbw      xm0, xm0
    vmovq          xm1, [fltp3q + kq*2]
    vpmaddwd       xm0, xm0, xm1
    vpaddd          m7, m7, m0

.reduce4:
    vphaddd         m4, m4, m5
    vphaddd         m6, m6, m7
    vphaddd         m4, m4, m6
    vextracti128   xm5, m4, 1
    vpaddd         xm4, xm4, xm5            ; [p0, p1, p2, p3]
    vpsrad         xm4, xm4, 7
    vpackssdw      xm4, xm4, xm4
    vmovq       [dstq], xm4

    lea        filterq, [fltp3q + fltstepq]
    add        fltposq, 16
    add           dstq, 8
    sub             wq, 4
    jmp .loop4

; Fast split-pair 4 px/iter path for filterSize == 12 (contiguous filter layout)
.fs12_entry:
    cmp             wq, 4
    jl .fs12_tail1
.fs12_loop4:
    movsxd       pos0q, dword [fltposq +  0]
    movsxd       pos1q, dword [fltposq +  4]
    movsxd       pos2q, dword [fltposq +  8]
    movsxd       pos3q, dword [fltposq + 12]
    vpmovzxbw      xm0, qword [srcq + pos0q + 0]
    vpmovzxbw      xm1, qword [srcq + pos1q + 4]
    vmovd          xm2, [srcq + pos0q + 8]
    vpinsrd        xm2, xm2, [srcq + pos1q + 0], 1
    vpmovzxbw      xm2, xm2
    vpmaddwd       xm0, xm0, [filterq +  0]
    vpmaddwd       xm1, xm1, [filterq + 32]
    vpmaddwd       xm2, xm2, [filterq + 16]
    vphaddd        xm0, xm0, xm1
    vpaddd         xm0, xm0, xm2

    vpmovzxbw      xm3, qword [srcq + pos2q + 0]
    vpmovzxbw      xm4, qword [srcq + pos3q + 4]
    vmovd          xm5, [srcq + pos2q + 8]
    vpinsrd        xm5, xm5, [srcq + pos3q + 0], 1
    vpmovzxbw      xm5, xm5
    vpmaddwd       xm3, xm3, [filterq + 48]
    vpmaddwd       xm4, xm4, [filterq + 80]
    vpmaddwd       xm5, xm5, [filterq + 64]
    vphaddd        xm3, xm3, xm4
    vpaddd         xm3, xm3, xm5

    vphaddd        xm0, xm0, xm3
    vpsrad         xm0, xm0, 7
    vpackssdw      xm0, xm0, xm0
    vmovq       [dstq], xm0

    add        filterq, 96
    add        fltposq, 16
    add           dstq, 8
    sub             wq, 4
    cmp             wq, 4
    jge .fs12_loop4

.fs12_tail1:
    test            wq, wq
    jle .end
.fs12_tail1_loop:
    movsxd       pos0q, dword [fltposq]
    vpmovzxbw      xm0, qword [srcq + pos0q + 0]
    vpmaddwd       xm0, xm0, [filterq + 0]
    vmovd          xm1, [srcq + pos0q + 8]
    vpmovzxbw      xm1, xm1
    vmovq          xm2, [filterq + 16]
    vpmaddwd       xm1, xm1, xm2
    vpaddd         xm0, xm0, xm1
    vphaddd        xm0, xm0, xm0
    vphaddd        xm0, xm0, xm0
    vpsrad         xm0, xm0, 7
    vpackssdw      xm0, xm0, xm0
    vpextrw     [dstq], xm0, 0
    add        filterq, 24
    add        fltposq, 4
    add           dstq, 2
    dec             wq
    jg .fs12_tail1_loop
    RET

.tail1:
    test            wq, wq
    jle .end
.tail1_loop:
    movsxd       pos0q, dword [fltposq]
    add          pos0q, srcq
    vpxor           m4, m4, m4
    xor             kq, kq
    test    fltsize16q, fltsize16q
    jz .tail1_rem8
.tail1_inner16:
    vpmovzxbw       m0, [pos0q + kq]
    vpmaddwd        m0, m0, [filterq + kq*2]
    vpaddd          m4, m4, m0
    add             kq, 16
    cmp             kq, fltsize16q
    jl .tail1_inner16
.tail1_rem8:
    test      fltstepd, 16
    jz .tail1_rem4
    vpmovzxbw      xm0, qword [pos0q + kq]
    vpmaddwd       xm0, xm0, [filterq + kq*2]
    vpaddd          m4, m4, m0
    add             kq, 8
.tail1_rem4:
    test      fltstepd, 8
    jz .tail1_reduce
    vmovd          xm0, [pos0q + kq]
    vpmovzxbw      xm0, xm0
    vmovq          xm2, [filterq + kq*2]
    vpmaddwd       xm0, xm0, xm2
    vpaddd          m4, m4, m0
.tail1_reduce:
    vextracti128   xm5, m4, 1
    vpaddd         xm4, xm4, xm5
    vphaddd        xm4, xm4, xm4
    vphaddd        xm4, xm4, xm4
    vpsrad         xm4, xm4, 7
    vpackssdw      xm4, xm4, xm4
    vpextrw     [dstq], xm4, 0
    add        filterq, fltstepq
    add        fltposq, 4
    add           dstq, 2
    dec             wq
    jg .tail1_loop
.end:
    RET

;-----------------------------------------------------------------------------
; 1:1 Identity 8-bit horizontal pass (AVX2 streaming: 32 px/iter).
; Exact: (src[x] * 16384) >> 7 == src[x] << 7.
;-----------------------------------------------------------------------------
cglobal hscale8to15_1_id, 4, 5, 2, tmp0, dst, w, src, x
    movsxd          wq, wd
    xor             xq, xq
    lea          tmp0q, [wq - 32]
    cmp             xq, tmp0q
    jg .tail16
.loop32:
    vpmovzxbw       m0, [srcq + xq]
    vpmovzxbw       m1, [srcq + xq + 16]
    vpsllw          m0, m0, 7
    vpsllw          m1, m1, 7
    vmovdqu [dstq + xq*2],      m0
    vmovdqu [dstq + xq*2 + 32], m1
    add             xq, 32
    cmp             xq, tmp0q
    jle .loop32
.tail16:
    lea          tmp0q, [xq + 16]
    cmp          tmp0q, wq
    jg .tail8
    vpmovzxbw       m0, [srcq + xq]
    vpsllw          m0, m0, 7
    vmovdqu [dstq + xq*2], m0
    add             xq, 16
.tail8:
    lea          tmp0q, [xq + 8]
    cmp          tmp0q, wq
    jg .tail1
    vpmovzxbw      xm0, qword [srcq + xq]
    vpsllw         xm0, xm0, 7
    vmovdqu [dstq + xq*2], xm0
    add             xq, 8
.tail1:
    cmp             xq, wq
    jge .end
.tail1_loop:
    movzx        tmp0d, byte [srcq + xq]
    shl          tmp0d, 7
    mov  [dstq + xq*2], tmp0w
    inc             xq
    cmp             xq, wq
    jl .tail1_loop
.end:
    RET

;-----------------------------------------------------------------------------
; Specialized 2:1 bilinear 8-bit horizontal downscaler (AVX2 vpmaddubsw, 32 px/iter).
; Exact: (a*2048 + b*6144 + c*6144 + d*2048) >> 7 == 16*a + 48*b + 48*c + 16*d.
;-----------------------------------------------------------------------------
cglobal hscale8to15_4_half, 6, 9, 6, pos0, dst, w, src, filter, fltpos, cnt, end, tmp
    movsxd          wq, wd
    test            wq, wq
    jle .end

    ; Border pixel x = 0 (exact via filterPos[0] & filter[0..3])
    movsxd       pos0q, dword [fltposq]
    vmovd          xm0, [srcq + pos0q]
    vpmovzxbw      xm0, xm0
    vmovq          xm1, [filterq]
    vpmaddwd       xm0, xm0, xm1
    vphaddd        xm0, xm0, xm0
    vpsrad         xm0, xm0, 7
    vpackssdw      xm0, xm0, xm0
    vpextrw     [dstq], xm0, 0

    mov           cntq, 1
    lea           tmpq, [srcq + 1]          ; &src[2*1 - 1] = &src[1]
    vmovdqa         m4, [pb_16_48]
    vmovdqa         m5, [pb_48_16]

    lea           endq, [wq - 33]
    cmp           cntq, endq
    jg .try16

.loop32:
    vmovdqu         m0, [tmpq]
    vmovdqu         m1, [tmpq + 2]
    vpmaddubsw      m0, m0, m4
    vpmaddubsw      m1, m1, m5
    vpaddw          m0, m0, m1

    vmovdqu         m2, [tmpq + 32]
    vmovdqu         m3, [tmpq + 34]
    vpmaddubsw      m2, m2, m4
    vpmaddubsw      m3, m3, m5
    vpaddw          m2, m2, m3

    vmovdqu [dstq + cntq*2],      m0
    vmovdqu [dstq + cntq*2 + 32], m2

    add           tmpq, 64
    add           cntq, 32
    cmp           cntq, endq
    jle .loop32

.try16:
    lea           endq, [wq - 17]
    cmp           cntq, endq
    jg .tail
    vmovdqu         m0, [tmpq]
    vmovdqu         m1, [tmpq + 2]
    vpmaddubsw      m0, m0, m4
    vpmaddubsw      m1, m1, m5
    vpaddw          m0, m0, m1
    vmovdqu [dstq + cntq*2], m0
    add           cntq, 16

.tail:
    cmp           cntq, wq
    jge .end
.tail_loop:
    movsxd       pos0q, dword [fltposq + cntq*4]
    vmovd          xm0, [srcq + pos0q]
    vpmovzxbw      xm0, xm0
    vmovq          xm1, [filterq + cntq*8]
    vpmaddwd       xm0, xm0, xm1
    vphaddd        xm0, xm0, xm0
    vpsrad         xm0, xm0, 7
    vpackssdw      xm0, xm0, xm0
    vpextrw [dstq + cntq*2], xm0, 0
    inc           cntq
    cmp           cntq, wq
    jl .tail_loop
.end:
    RET

;-----------------------------------------------------------------------------
; Shift-invariant 2:1 streaming 8-tap (bicubic) & 12-tap (Lanczos) 8-bit
; AVX2 horizontal downscalers (16 px/iter, exact 14-bit filter arithmetic).
;-----------------------------------------------------------------------------
%macro HSCALE8_BORDER_DOT 2 ; %1 = fsize (8 or 12), %2 = fltptr_reg
    movsxd       pos0q, dword [fltposq + cntq*4]
%if %1 == 8
    vpmovzxbw      xm0, qword [srcq + pos0q]
    vpmaddwd       xm0, xm0, [%2]
    vphaddd        xm0, xm0, xm0
    vphaddd        xm0, xm0, xm0
%else
    vpmovzxbw      xm0, qword [srcq + pos0q]
    vpmaddwd       xm0, xm0, [%2]
    vmovd          xm1, [srcq + pos0q + 8]
    vpmovzxbw      xm1, xm1
    vmovq          xm2, [%2 + 16]
    vpmaddwd       xm1, xm1, xm2
    vphaddd        xm0, xm0, xm1
    vphaddd        xm0, xm0, xm0
    vphaddd        xm0, xm0, xm0
%endif
    vpsrad         xm0, xm0, 7
    vpackssdw      xm0, xm0, xm0
    vpextrw [dstq + cntq*2], xm0, 0
%endmacro

%macro HSCALE8_HALF_CONST 1 ; %1 = fsize (8 or 12)
%assign HALF_LEFT (%1 / 2)
%assign HALF_FBYTES (%1 * 2)
cglobal hscale8to15_%1_half, 6, 10, 12, pos0, dst, w, src, filter, fltpos, cnt, end, ptr, tmp
    movsxd          wq, wd
    test            wq, wq
    jle .end

    xor           cntq, cntq
    mov           tmpq, filterq
.left_loop:
    HSCALE8_BORDER_DOT %1, tmpq
    add           tmpq, HALF_FBYTES
    inc           cntq
    cmp           cntq, HALF_LEFT
    jl .left_loop

    lea           endq, [wq - HALF_LEFT - 16]
    cmp           cntq, endq
    jg .right_prep

    vpbroadcastd    m6, [tmpq +  0]
    vpbroadcastd    m7, [tmpq +  4]
    vpbroadcastd    m8, [tmpq +  8]
    vpbroadcastd    m9, [tmpq + 12]
%if %1 == 12
    vpbroadcastd   m10, [tmpq + 16]
    vpbroadcastd   m11, [tmpq + 20]
%endif
    movsxd       pos0q, dword [fltposq + HALF_LEFT*4]
    lea           ptrq, [srcq + pos0q]

.loop16:
    vpmovzxbw       m2, [ptrq +  0]
    vpmaddwd        m0, m2, m6
    vpmovzxbw       m2, [ptrq +  2]
    vpmaddwd        m2, m2, m7
    vpaddd          m0, m0, m2
    vpmovzxbw       m2, [ptrq +  4]
    vpmaddwd        m2, m2, m8
    vpaddd          m0, m0, m2
    vpmovzxbw       m2, [ptrq +  6]
    vpmaddwd        m2, m2, m9
    vpaddd          m0, m0, m2
%if %1 == 12
    vpmovzxbw       m2, [ptrq +  8]
    vpmaddwd        m2, m2, m10
    vpaddd          m0, m0, m2
    vpmovzxbw       m2, [ptrq + 10]
    vpmaddwd        m2, m2, m11
    vpaddd          m0, m0, m2
%endif

    vpmovzxbw       m2, [ptrq + 16]
    vpmaddwd        m1, m2, m6
    vpmovzxbw       m2, [ptrq + 18]
    vpmaddwd        m2, m2, m7
    vpaddd          m1, m1, m2
    vpmovzxbw       m2, [ptrq + 20]
    vpmaddwd        m2, m2, m8
    vpaddd          m1, m1, m2
    vpmovzxbw       m2, [ptrq + 22]
    vpmaddwd        m2, m2, m9
    vpaddd          m1, m1, m2
%if %1 == 12
    vpmovzxbw       m2, [ptrq + 24]
    vpmaddwd        m2, m2, m10
    vpaddd          m1, m1, m2
    vpmovzxbw       m2, [ptrq + 26]
    vpmaddwd        m2, m2, m11
    vpaddd          m1, m1, m2
%endif

    vpsrad          m0, m0, 7
    vpsrad          m1, m1, 7
    vpackssdw       m0, m0, m1
    vpermq          m0, m0, 0xD8
    vmovdqu [dstq + cntq*2], m0

    add           ptrq, 32
    add           cntq, 16
    cmp           cntq, endq
    jle .loop16

.right_prep:
    cmp           cntq, wq
    jge .end
    imul          tmpq, cntq, HALF_FBYTES
    add           tmpq, filterq
.right_loop:
    HSCALE8_BORDER_DOT %1, tmpq
    add           tmpq, HALF_FBYTES
    inc           cntq
    cmp           cntq, wq
    jl .right_loop
.end:
    RET
%endmacro

HSCALE8_HALF_CONST 8
HSCALE8_HALF_CONST 12

;-----------------------------------------------------------------------------
; Shift-invariant 1:2 period-2 streaming 4-tap 8-bit AVX2 upsampler
; (16 output px/iter from 8 input steps; zero filterPos/filter loads in loop).
;-----------------------------------------------------------------------------
cglobal hscale8to15_4_up2, 6, 10, 12, pos0, dst, w, src, filter, fltpos, cnt, end, ptre, ptro
    movsxd          wq, wd
    test            wq, wq
    jle .end

    xor           cntq, cntq
.left_loop:
    movsxd       pos0q, dword [fltposq + cntq*4]
    vmovd          xm0, [srcq + pos0q]
    vpmovzxbw      xm0, xm0
    vmovq          xm1, [filterq + cntq*8]
    vpmaddwd       xm0, xm0, xm1
    vphaddd        xm0, xm0, xm0
    vpsrad         xm0, xm0, 7
    vpackssdw      xm0, xm0, xm0
    vpextrw [dstq + cntq*2], xm0, 0
    inc           cntq
    cmp           cntq, 4
    jl .left_loop

    lea           endq, [wq - 4 - 16]
    cmp           cntq, endq
    jg .right_loop

    vpbroadcastd    m7, [filterq + 32]      ; we01
    vpbroadcastd    m8, [filterq + 36]      ; we23
    vpbroadcastd    m9, [filterq + 40]      ; wo01
    vpbroadcastd   m10, [filterq + 44]      ; wo23
    vmovdqa        m11, [pb_interleave_w4]
    movsxd       pos0q, dword [fltposq + 16]
    lea          ptreq, [srcq + pos0q]
    movsxd       pos0q, dword [fltposq + 20]
    lea          ptroq, [srcq + pos0q]

.loop16:
    ; 8 even outputs from ptre[0..10]
    vmovq          xm0, [ptreq + 0]
    vmovq          xm1, [ptreq + 1]
    vpunpcklbw     xm0, xm0, xm1
    vpmovzxbw       m2, xm0
    vpmaddwd        m2, m2, m7

    vmovq          xm0, [ptreq + 2]
    vmovq          xm1, [ptreq + 3]
    vpunpcklbw     xm0, xm0, xm1
    vpmovzxbw       m3, xm0
    vpmaddwd        m3, m3, m8
    vpaddd          m2, m2, m3
    vpsrad          m2, m2, 7

    ; 8 odd outputs from ptro[0..10]
    vmovq          xm0, [ptroq + 0]
    vmovq          xm1, [ptroq + 1]
    vpunpcklbw     xm0, xm0, xm1
    vpmovzxbw       m5, xm0
    vpmaddwd        m5, m5, m9

    vmovq          xm0, [ptroq + 2]
    vmovq          xm1, [ptroq + 3]
    vpunpcklbw     xm0, xm0, xm1
    vpmovzxbw       m3, xm0
    vpmaddwd        m3, m3, m10
    vpaddd          m5, m5, m3
    vpsrad          m5, m5, 7

    ; Saturate & interleave [e0,o0, e1,o1, ..., e7,o7]
    vpackssdw       m2, m2, m5
    vpshufb         m2, m2, m11
    vmovdqu [dstq + cntq*2], m2

    add          ptreq, 8
    add          ptroq, 8
    add           cntq, 16
    cmp           cntq, endq
    jle .loop16

.right_loop:
    cmp           cntq, wq
    jge .end
    movsxd       pos0q, dword [fltposq + cntq*4]
    vmovd          xm0, [srcq + pos0q]
    vpmovzxbw      xm0, xm0
    vmovq          xm1, [filterq + cntq*8]
    vpmaddwd       xm0, xm0, xm1
    vphaddd        xm0, xm0, xm0
    vpsrad         xm0, xm0, 7
    vpackssdw      xm0, xm0, xm0
    vpextrw [dstq + cntq*2], xm0, 0
    inc           cntq
    jmp .right_loop
.end:
    RET

;-----------------------------------------------------------------------------
; High-bit-depth (10/12-bit) horizontal line scaling (AVX2, gather-free)
; Uses the standard unshuffled filter/filterPos layout so zero filter-init
; overhead or SLOW_GATHER penalty is incurred.
;-----------------------------------------------------------------------------
%macro HSCALE_HIGH_4 2 ; %1 = srcBpc (10 or 12), %2 = shift (9 or 11)
cglobal hscale%1to15_4, 6, 9, 8, pos0, dst, w, src, filter, fltpos, pos1, pos2, pos3
    movsxd          wq, wd
    test            wq, wq
    jle .end
    vmovdqa         m7, [swizzle]
    cmp             wq, 16
    jl .tail4

.loop16:
    movsxd       pos0q, dword [fltposq +  0]
    movsxd       pos1q, dword [fltposq +  4]
    movsxd       pos2q, dword [fltposq +  8]
    movsxd       pos3q, dword [fltposq + 12]
    vmovq          xm0, [srcq + pos0q*2]
    vmovhps        xm0, xm0, [srcq + pos1q*2]
    vmovq          xm4, [srcq + pos2q*2]
    vmovhps        xm4, xm4, [srcq + pos3q*2]
    vinserti128     m0, m0, xm4, 1

    movsxd       pos0q, dword [fltposq + 16]
    movsxd       pos1q, dword [fltposq + 20]
    movsxd       pos2q, dword [fltposq + 24]
    movsxd       pos3q, dword [fltposq + 28]
    vmovq          xm1, [srcq + pos0q*2]
    vmovhps        xm1, xm1, [srcq + pos1q*2]
    vmovq          xm5, [srcq + pos2q*2]
    vmovhps        xm5, xm5, [srcq + pos3q*2]
    vinserti128     m1, m1, xm5, 1

    vpmaddwd        m0, m0, [filterq +  0]
    vpmaddwd        m1, m1, [filterq + 32]
    vphaddd         m0, m0, m1

    movsxd       pos0q, dword [fltposq + 32]
    movsxd       pos1q, dword [fltposq + 36]
    movsxd       pos2q, dword [fltposq + 40]
    movsxd       pos3q, dword [fltposq + 44]
    vmovq          xm2, [srcq + pos0q*2]
    vmovhps        xm2, xm2, [srcq + pos1q*2]
    vmovq          xm4, [srcq + pos2q*2]
    vmovhps        xm4, xm4, [srcq + pos3q*2]
    vinserti128     m2, m2, xm4, 1

    movsxd       pos0q, dword [fltposq + 48]
    movsxd       pos1q, dword [fltposq + 52]
    movsxd       pos2q, dword [fltposq + 56]
    movsxd       pos3q, dword [fltposq + 60]
    vmovq          xm3, [srcq + pos0q*2]
    vmovhps        xm3, xm3, [srcq + pos1q*2]
    vmovq          xm5, [srcq + pos2q*2]
    vmovhps        xm5, xm5, [srcq + pos3q*2]
    vinserti128     m3, m3, xm5, 1

    vpmaddwd        m2, m2, [filterq + 64]
    vpmaddwd        m3, m3, [filterq + 96]
    vphaddd         m2, m2, m3

    vpsrad          m0, m0, %2
    vpsrad          m2, m2, %2
    vpackssdw       m0, m0, m2
    vpermd          m0, m7, m0
    vmovdqu     [dstq], m0

    add        filterq, 128
    add        fltposq, 64
    add           dstq, 32
    sub             wq, 16
    cmp             wq, 16
    jge .loop16

.tail4:
    test            wq, wq
    jle .end
.tail4_loop:
    movsxd       pos0q, dword [fltposq +  0]
    movsxd       pos1q, dword [fltposq +  4]
    movsxd       pos2q, dword [fltposq +  8]
    movsxd       pos3q, dword [fltposq + 12]
    vmovq          xm0, [srcq + pos0q*2]
    vmovhps        xm0, xm0, [srcq + pos1q*2]
    vmovq          xm1, [srcq + pos2q*2]
    vmovhps        xm1, xm1, [srcq + pos3q*2]
    vpmaddwd       xm0, xm0, [filterq +  0]
    vpmaddwd       xm1, xm1, [filterq + 16]
    vphaddd        xm0, xm0, xm1
    vpsrad         xm0, xm0, %2
    vpackssdw      xm0, xm0, xm0
    vmovq       [dstq], xm0
    add        filterq, 32
    add        fltposq, 16
    add           dstq, 8
    sub             wq, 4
    jg .tail4_loop
.end:
    RET
%endmacro

%macro HSCALE_HIGH_8 2 ; %1 = srcBpc (10 or 12), %2 = shift (9 or 11)
cglobal hscale%1to15_8, 6, 9, 8, pos0, dst, w, src, filter, fltpos, pos1, pos2, pos3
    movsxd          wq, wd
    test            wq, wq
    jle .end
    vmovdqa         m7, [swizzle]
    cmp             wq, 8
    jl .tail4

.loop8:
    movsxd       pos0q, dword [fltposq +  0]
    movsxd       pos1q, dword [fltposq +  4]
    movsxd       pos2q, dword [fltposq +  8]
    movsxd       pos3q, dword [fltposq + 12]
    vmovdqu        xm0, [srcq + pos0q*2]
    vinserti128     m0, m0, [srcq + pos1q*2], 1
    vmovdqu        xm1, [srcq + pos2q*2]
    vinserti128     m1, m1, [srcq + pos3q*2], 1

    movsxd       pos0q, dword [fltposq + 16]
    movsxd       pos1q, dword [fltposq + 20]
    movsxd       pos2q, dword [fltposq + 24]
    movsxd       pos3q, dword [fltposq + 28]
    vmovdqu        xm2, [srcq + pos0q*2]
    vinserti128     m2, m2, [srcq + pos1q*2], 1
    vmovdqu        xm3, [srcq + pos2q*2]
    vinserti128     m3, m3, [srcq + pos3q*2], 1

    vpmaddwd        m0, m0, [filterq +  0]
    vpmaddwd        m1, m1, [filterq + 32]
    vpmaddwd        m2, m2, [filterq + 64]
    vpmaddwd        m3, m3, [filterq + 96]
    vphaddd         m0, m0, m1
    vphaddd         m2, m2, m3
    vphaddd         m0, m0, m2
    vpsrad          m0, m0, %2
    vpermd          m0, m7, m0
    vpackssdw       m0, m0, m0
    vpermq          m0, m0, 0xD8
    vmovdqu     [dstq], xm0

    add        filterq, 128
    add        fltposq, 32
    add           dstq, 16
    sub             wq, 8
    cmp             wq, 8
    jge .loop8

.tail4:
    test            wq, wq
    jle .end
.tail4_loop:
    movsxd       pos0q, dword [fltposq +  0]
    movsxd       pos1q, dword [fltposq +  4]
    movsxd       pos2q, dword [fltposq +  8]
    movsxd       pos3q, dword [fltposq + 12]
    vmovdqu        xm0, [srcq + pos0q*2]
    vmovdqu        xm1, [srcq + pos1q*2]
    vmovdqu        xm2, [srcq + pos2q*2]
    vmovdqu        xm3, [srcq + pos3q*2]
    vpmaddwd       xm0, xm0, [filterq +  0]
    vpmaddwd       xm1, xm1, [filterq + 16]
    vpmaddwd       xm2, xm2, [filterq + 32]
    vpmaddwd       xm3, xm3, [filterq + 48]
    vphaddd        xm0, xm0, xm1
    vphaddd        xm2, xm2, xm3
    vphaddd        xm0, xm0, xm2
    vpsrad         xm0, xm0, %2
    vpackssdw      xm0, xm0, xm0
    vmovq       [dstq], xm0
    add        filterq, 64
    add        fltposq, 16
    add           dstq, 8
    sub             wq, 4
    jg .tail4_loop
.end:
    RET
%endmacro

HSCALE_HIGH_4 10, 9
HSCALE_HIGH_4 12, 11
HSCALE_HIGH_8 10, 9
HSCALE_HIGH_8 12, 11

;-----------------------------------------------------------------------------
; Specialized 2:1 bilinear 10-bit horizontal downscaler (AVX2 streaming).
; Dispatched only after init verifies filterPos[x] == 2*x - 1 and
; filter[4*x..4*x+3] == {2048, 6144, 6144, 2048} for all interior x in [1, w-2].
; Exact identity: (a*2048 + b*6144 + c*6144 + d*2048) >> 9 == 4*a + 12*b + 12*c + 4*d.
; Border pixels x=0 and trailing pixels [cnt..w-1] use exact filter/filterPos.
;-----------------------------------------------------------------------------
cglobal hscale10to15_4_half, 6, 9, 6, pos0, dst, w, src, filter, fltpos, cnt, end, tmp
    movsxd          wq, wd
    test            wq, wq
    jle .end

    ; Border pixel x = 0 (exact via filterPos[0] & filter[0..3])
    movsxd       pos0q, dword [fltposq]
    vmovq          xm0, [srcq + pos0q*2]
    vmovq          xm1, [filterq]
    vpmaddwd       xm0, xm0, xm1
    vphaddd        xm0, xm0, xm0
    vpsrad         xm0, xm0, 9
    vpackssdw      xm0, xm0, xm0
    vpextrw     [dstq], xm0, 0

    mov           cntq, 1
    lea           endq, [wq - 17]
    cmp           cntq, endq
    jg .tail

    vmovdqa         m4, [pw_4_12]
    vmovdqa         m5, [pw_12_4]
    lea           tmpq, [srcq + 2]       ; &src[2*1 - 1] = &src[1]

.loop16:
    vmovdqu         m0, [tmpq]
    vmovdqu         m1, [tmpq + 4]
    vpmaddwd        m0, m0, m4
    vpmaddwd        m1, m1, m5
    vpaddd          m0, m0, m1

    vmovdqu         m2, [tmpq + 32]
    vmovdqu         m3, [tmpq + 36]
    vpmaddwd        m2, m2, m4
    vpmaddwd        m3, m3, m5
    vpaddd          m2, m2, m3

    vpackssdw       m0, m0, m2
    vpermq          m0, m0, 0xD8
    vmovdqu [dstq + cntq*2], m0

    add           tmpq, 64
    add           cntq, 16
    cmp           cntq, endq
    jle .loop16

.tail:
    cmp           cntq, wq
    jge .end
.tail_loop:
    movsxd       pos0q, dword [fltposq + cntq*4]
    vmovq          xm0, [srcq + pos0q*2]
    vmovq          xm1, [filterq + cntq*8]
    vpmaddwd       xm0, xm0, xm1
    vphaddd        xm0, xm0, xm0
    vpsrad         xm0, xm0, 9
    vpackssdw      xm0, xm0, xm0
    vpextrw [dstq + cntq*2], xm0, 0
    inc           cntq
    cmp           cntq, wq
    jl .tail_loop
.end:
    RET

;-----------------------------------------------------------------------------
; 1:1 Identity 10/12-bit horizontal pass (AVX2 streaming: 32 px/iter).
; Exact: (src[x] * 16384) >> (9|11) == src[x] << (5|3).
;-----------------------------------------------------------------------------
%macro HSCALE_HIGH_ID 2 ; %1 = srcBpc (10 or 12), %2 = lshift (5 or 3)
cglobal hscale%1to15_1_id, 4, 5, 2, tmp0, dst, w, src, x
    movsxd          wq, wd
    xor             xq, xq
    lea          tmp0q, [wq - 32]
    cmp             xq, tmp0q
    jg .tail16
.loop32:
    vmovdqu         m0, [srcq + xq*2]
    vmovdqu         m1, [srcq + xq*2 + 32]
    vpsllw          m0, m0, %2
    vpsllw          m1, m1, %2
    vmovdqu [dstq + xq*2], m0
    vmovdqu [dstq + xq*2 + 32], m1
    add             xq, 32
    cmp             xq, tmp0q
    jle .loop32
.tail16:
    lea          tmp0q, [xq + 16]
    cmp          tmp0q, wq
    jg .tail8
    vmovdqu         m0, [srcq + xq*2]
    vpsllw          m0, m0, %2
    vmovdqu [dstq + xq*2], m0
    add             xq, 16
.tail8:
    lea          tmp0q, [xq + 8]
    cmp          tmp0q, wq
    jg .tail1
    vmovdqu        xm0, [srcq + xq*2]
    vpsllw         xm0, xm0, %2
    vmovdqu [dstq + xq*2], xm0
    add             xq, 8
.tail1:
    cmp             xq, wq
    jge .end
.tail1_loop:
    movzx        tmp0d, word [srcq + xq*2]
    shl          tmp0d, %2
    mov  [dstq + xq*2], tmp0w
    inc             xq
    cmp             xq, wq
    jl .tail1_loop
.end:
    RET
%endmacro

HSCALE_HIGH_ID 10, 5
HSCALE_HIGH_ID 12, 3

;-----------------------------------------------------------------------------
; Shift-invariant 2:1 streaming 8-tap (bicubic) & 12-tap (Lanczos) 10/12-bit
; AVX2 horizontal downscalers (16 px/iter, zero filterPos/filter loads in loop).
;-----------------------------------------------------------------------------
%macro HSCALE_BORDER_DOT 3 ; %1 = shift, %2 = fsize (8 or 12), %3 = fltptr_reg
    movsxd       pos0q, dword [fltposq + cntq*4]
%if %2 == 8
    vmovdqu        xm0, [srcq + pos0q*2]
    vpmaddwd       xm0, xm0, [%3]
    vphaddd        xm0, xm0, xm0
    vphaddd        xm0, xm0, xm0
%else
    vmovdqu        xm0, [srcq + pos0q*2]
    vpmaddwd       xm0, xm0, [%3]
    vmovq          xm1, [srcq + pos0q*2 + 16]
    vpmaddwd       xm1, xm1, [%3 + 16]
    vphaddd        xm0, xm0, xm1
    vphaddd        xm0, xm0, xm0
    vphaddd        xm0, xm0, xm0
%endif
    vpsrad         xm0, xm0, %1
    vpackssdw      xm0, xm0, xm0
    vpextrw [dstq + cntq*2], xm0, 0
%endmacro

%macro HSCALE_HIGH_HALF_CONST 3 ; %1 = srcBpc (10/12), %2 = shift (9/11), %3 = fsize (8/12)
%assign HALF_LEFT (%3 / 2)
%assign HALF_FBYTES (%3 * 2)
cglobal hscale%1to15_%3_half, 6, 10, 12, pos0, dst, w, src, filter, fltpos, cnt, end, ptr, tmp
    movsxd          wq, wd
    test            wq, wq
    jle .end

    xor           cntq, cntq
    mov           tmpq, filterq
.left_loop:
    HSCALE_BORDER_DOT %2, %3, tmpq
    add           tmpq, HALF_FBYTES
    inc           cntq
    cmp           cntq, HALF_LEFT
    jl .left_loop

    lea           endq, [wq - HALF_LEFT - 16]
    cmp           cntq, endq
    jg .right_prep

    ; Broadcast constant filter weight pairs from interior filter[HALF_LEFT * fsize]
    vpbroadcastd    m6, [tmpq +  0]
    vpbroadcastd    m7, [tmpq +  4]
    vpbroadcastd    m8, [tmpq +  8]
    vpbroadcastd    m9, [tmpq + 12]
%if %3 == 12
    vpbroadcastd   m10, [tmpq + 16]
    vpbroadcastd   m11, [tmpq + 20]
%endif
    movsxd       pos0q, dword [fltposq + HALF_LEFT*4]
    lea           ptrq, [srcq + pos0q*2]

.loop16:
    vpmaddwd        m0, m6,  [ptrq +  0]
    vpmaddwd        m1, m6,  [ptrq + 32]
    vpmaddwd        m2, m7,  [ptrq +  4]
    vpmaddwd        m3, m7,  [ptrq + 36]
    vpaddd          m0, m0,  m2
    vpaddd          m1, m1,  m3
    vpmaddwd        m2, m8,  [ptrq +  8]
    vpmaddwd        m3, m8,  [ptrq + 40]
    vpaddd          m0, m0,  m2
    vpaddd          m1, m1,  m3
    vpmaddwd        m2, m9,  [ptrq + 12]
    vpmaddwd        m3, m9,  [ptrq + 44]
    vpaddd          m0, m0,  m2
    vpaddd          m1, m1,  m3
%if %3 == 12
    vpmaddwd        m2, m10, [ptrq + 16]
    vpmaddwd        m3, m10, [ptrq + 48]
    vpaddd          m0, m0,  m2
    vpaddd          m1, m1,  m3
    vpmaddwd        m2, m11, [ptrq + 20]
    vpmaddwd        m3, m11, [ptrq + 52]
    vpaddd          m0, m0,  m2
    vpaddd          m1, m1,  m3
%endif

    vpsrad          m0, m0, %2
    vpsrad          m1, m1, %2
    vpackssdw       m0, m0, m1
    vpermq          m0, m0, 0xD8
    vmovdqu [dstq + cntq*2], m0

    add           ptrq, 64
    add           cntq, 16
    cmp           cntq, endq
    jle .loop16

.right_prep:
    cmp           cntq, wq
    jge .end
    imul          tmpq, cntq, HALF_FBYTES
    add           tmpq, filterq
.right_loop:
    HSCALE_BORDER_DOT %2, %3, tmpq
    add           tmpq, HALF_FBYTES
    inc           cntq
    cmp           cntq, wq
    jl .right_loop
.end:
    RET
%endmacro

HSCALE_HIGH_HALF_CONST 10, 9,  8
HSCALE_HIGH_HALF_CONST 12, 11, 8
HSCALE_HIGH_HALF_CONST 10, 9,  12
HSCALE_HIGH_HALF_CONST 12, 11, 12

;-----------------------------------------------------------------------------
; Shift-invariant 1:2 period-2 streaming 4-tap 10-bit AVX2 upsampler
; (16 output px/iter from 8 input steps; zero filterPos/filter loads in loop).
;-----------------------------------------------------------------------------
cglobal hscale10to15_4_up2, 6, 11, 11, pos0, dst, w, src, filter, fltpos, cnt, end, ptre, ptro, tmp
    movsxd          wq, wd
    test            wq, wq
    jle .end

    xor           cntq, cntq
.left_loop:
    movsxd       pos0q, dword [fltposq + cntq*4]
    vmovq          xm0, [srcq + pos0q*2]
    vmovq          xm1, [filterq + cntq*8]
    vpmaddwd       xm0, xm0, xm1
    vphaddd        xm0, xm0, xm0
    vpsrad         xm0, xm0, 9
    vpackssdw      xm0, xm0, xm0
    vpextrw [dstq + cntq*2], xm0, 0
    inc           cntq
    cmp           cntq, 4
    jl .left_loop

    lea           endq, [wq - 4 - 16]
    cmp           cntq, endq
    jg .right_loop

    ; Constant period-2 weights: even at filter[4*4], odd at filter[5*4]
    vpbroadcastd    m7, [filterq + 32]   ; we01
    vpbroadcastd    m8, [filterq + 36]   ; we23
    vpbroadcastd    m9, [filterq + 40]   ; wo01
    vpbroadcastd   m10, [filterq + 44]   ; wo23
    movsxd       pos0q, dword [fltposq + 16]
    lea          ptreq, [srcq + pos0q*2]
    movsxd       pos0q, dword [fltposq + 20]
    lea          ptroq, [srcq + pos0q*2]

.loop16:
    ; 8 even outputs from ptre[0..10]
    vmovdqu        xm0, [ptreq + 0]
    vmovdqu        xm1, [ptreq + 2]
    vpunpcklwd     xm2, xm0, xm1
    vpunpckhwd     xm3, xm0, xm1
    vinserti128     m2, m2, xm3, 1
    vpmaddwd        m2, m2, m7

    vmovdqu        xm0, [ptreq + 4]
    vmovdqu        xm1, [ptreq + 6]
    vpunpcklwd     xm3, xm0, xm1
    vpunpckhwd     xm4, xm0, xm1
    vinserti128     m3, m3, xm4, 1
    vpmaddwd        m3, m3, m8
    vpaddd          m2, m2, m3
    vpsrad          m2, m2, 9
    vpackssdw       m2, m2, m2
    vpermq          m2, m2, 0xD8         ; xm2 = [e0..e7]

    ; 8 odd outputs from ptro[0..10]
    vmovdqu        xm0, [ptroq + 0]
    vmovdqu        xm1, [ptroq + 2]
    vpunpcklwd     xm5, xm0, xm1
    vpunpckhwd     xm3, xm0, xm1
    vinserti128     m5, m5, xm3, 1
    vpmaddwd        m5, m5, m9

    vmovdqu        xm0, [ptroq + 4]
    vmovdqu        xm1, [ptroq + 6]
    vpunpcklwd     xm3, xm0, xm1
    vpunpckhwd     xm4, xm0, xm1
    vinserti128     m3, m3, xm4, 1
    vpmaddwd        m3, m3, m10
    vpaddd          m5, m5, m3
    vpsrad          m5, m5, 9
    vpackssdw       m5, m5, m5
    vpermq          m5, m5, 0xD8         ; xm5 = [o0..o7]

    ; Interleave [e0,o0, e1,o1, ..., e7,o7]
    vpunpcklwd     xm0, xm2, xm5
    vpunpckhwd     xm1, xm2, xm5
    vinserti128     m0, m0, xm1, 1
    vmovdqu [dstq + cntq*2], m0

    add          ptreq, 16
    add          ptroq, 16
    add           cntq, 16
    cmp           cntq, endq
    jle .loop16

.right_loop:
    cmp           cntq, wq
    jge .end
    movsxd       pos0q, dword [fltposq + cntq*4]
    vmovq          xm0, [srcq + pos0q*2]
    vmovq          xm1, [filterq + cntq*8]
    vpmaddwd       xm0, xm0, xm1
    vphaddd        xm0, xm0, xm0
    vpsrad         xm0, xm0, 9
    vpackssdw      xm0, xm0, xm0
    vpextrw [dstq + cntq*2], xm0, 0
    inc           cntq
    jmp .right_loop
.end:
    RET

;-----------------------------------------------------------------------------
; Shift-invariant 3:2 period-2 streaming 12-tap (Lanczos) 10/12-bit AVX2
; horizontal downscaler (16 output px / 24 input px per iter, zero filterPos
; loads in main loop, 3-stream deinterleaved sliding window).
;-----------------------------------------------------------------------------
%macro HSCALE_HIGH_12_3TO2 2 ; %1 = srcBpc (10/12), %2 = shift (9/11)
cglobal hscale%1to15_12_3to2, 6, 10, 16, pos0, dst, w, src, filter, fltpos, cnt, end, ptr, tmp
    movsxd          wq, wd
    test            wq, wq
    jle .end

    ; Pick left = 6 if filterPos[7] - filterPos[6] == 1, else left = 7
    mov           tmpd, dword [fltposq + 28]
    sub           tmpd, dword [fltposq + 24]
    mov           endq, 6
    cmp           tmpd, 1
    je .left_start
    mov           endq, 7
.left_start:
    xor           cntq, cntq
    mov           tmpq, filterq
.left_loop:
    HSCALE_BORDER_DOT %2, 12, tmpq
    add           tmpq, 24
    inc           cntq
    cmp           cntq, endq
    jl .left_loop

    ; Safe upper bound: requires pos[cnt] + 50 <= srcW (verified by init when cnt <= w - 40)
    lea           endq, [wq - 40]
    cmp           cntq, endq
    jg .right_prep

    movsxd       pos0q, dword [fltposq + cntq*4]
    lea           ptrq, [srcq + pos0q*2]

    vmovdqa        m12, [pb_interleave_w4]
    vmovdqa        m13, [shuf_3to2_p01]
    vmovdqa        m14, [shuf_3to2_p12]
    vmovdqa        m15, [shuf_3to2_p20]

    ; Preload initial 8 triples into prev_P01 (m2), prev_P12 (m3), prev_P20 (m4)
    vmovdqu        xm5, [ptrq +  0]
    vinserti128     m5, m5, [ptrq + 24], 1
    vmovdqu        xm6, [ptrq + 12]
    vinserti128     m6, m6, [ptrq + 36], 1

    vpshufb         m7, m5, m13
    vpshufb         m8, m6, m13
    vpunpcklqdq     m2, m7, m8

    vpshufb         m7, m5, m14
    vpshufb         m8, m6, m14
    vpunpcklqdq     m3, m7, m8

    vpshufb         m7, m5, m15
    vpshufb         m8, m6, m15
    vpunpcklqdq     m4, m7, m8

    add           ptrq, 48

.loop16:
    ; Load next 8 triples (24 words + 2 words lookahead = 52 bytes via 4x 16B loads)
    vmovdqu        xm5, [ptrq +  0]
    vinserti128     m5, m5, [ptrq + 24], 1
    vmovdqu        xm6, [ptrq + 12]
    vinserti128     m6, m6, [ptrq + 36], 1

    ; Stream 1: P01 -> e(0,1), o(2,3), e(6,7), o(8,9)
    vpshufb         m7, m5, m13
    vpshufb         m8, m6, m13
    vpunpcklqdq     m7, m7, m8                  ; new_P01
    vperm2i128      m8, m2, m7, 0x21            ; mid_P01

    vpbroadcastd   m10, [tmpq +  0]             ; fe(0,1)
    vpmaddwd        m0, m2, m10

    vpalignr        m9, m8, m2, 4               ; P01[1..8]
    vpbroadcastd   m11, [tmpq + 28]             ; fo(2,3)
    vpmaddwd        m1, m9, m11

    vpalignr        m9, m8, m2, 8               ; P01[2..9]
    vpbroadcastd   m10, [tmpq + 12]             ; fe(6,7)
    vpmaddwd        m9, m9, m10
    vpaddd          m0, m0, m9

    vpalignr        m9, m8, m2, 12              ; P01[3..10]
    vpbroadcastd   m11, [tmpq + 40]             ; fo(8,9)
    vpmaddwd        m9, m9, m11
    vpaddd          m1, m1, m9
    vmovdqa         m2, m7                      ; prev_P01 = new_P01

    ; Stream 2: P12 -> o(0,1), e(4,5), o(6,7), e(10,11)
    vpshufb         m7, m5, m14
    vpshufb         m8, m6, m14
    vpunpcklqdq     m7, m7, m8                  ; new_P12
    vperm2i128      m8, m3, m7, 0x21            ; mid_P12

    vpbroadcastd   m11, [tmpq + 24]             ; fo(0,1)
    vpmaddwd        m9, m3, m11
    vpaddd          m1, m1, m9

    vpalignr        m9, m8, m3, 4               ; P12[1..8]
    vpbroadcastd   m10, [tmpq +  8]             ; fe(4,5)
    vpmaddwd        m9, m9, m10
    vpaddd          m0, m0, m9

    vpalignr        m9, m8, m3, 8               ; P12[2..9]
    vpbroadcastd   m11, [tmpq + 36]             ; fo(6,7)
    vpmaddwd        m9, m9, m11
    vpaddd          m1, m1, m9

    vpalignr        m9, m8, m3, 12              ; P12[3..10]
    vpbroadcastd   m10, [tmpq + 20]             ; fe(10,11)
    vpmaddwd        m9, m9, m10
    vpaddd          m0, m0, m9
    vmovdqa         m3, m7                      ; prev_P12 = new_P12

    ; Stream 3: P20 -> e(2,3), o(4,5), e(8,9), o(10,11)
    vpshufb         m7, m5, m15
    vpshufb         m8, m6, m15
    vpunpcklqdq     m7, m7, m8                  ; new_P20
    vperm2i128      m8, m4, m7, 0x21            ; mid_P20

    vpbroadcastd   m10, [tmpq +  4]             ; fe(2,3)
    vpmaddwd        m9, m4, m10
    vpaddd          m0, m0, m9

    vpalignr        m9, m8, m4, 4               ; P20[1..8]
    vpbroadcastd   m11, [tmpq + 32]             ; fo(4,5)
    vpmaddwd        m9, m9, m11
    vpaddd          m1, m1, m9

    vpalignr        m9, m8, m4, 8               ; P20[2..9]
    vpbroadcastd   m10, [tmpq + 16]             ; fe(8,9)
    vpmaddwd        m9, m9, m10
    vpaddd          m0, m0, m9

    vpalignr        m9, m8, m4, 12              ; P20[3..10]
    vpbroadcastd   m11, [tmpq + 44]             ; fo(10,11)
    vpmaddwd        m9, m9, m11
    vpaddd          m1, m1, m9
    vmovdqa         m4, m7                      ; prev_P20 = new_P20

    ; Shift, saturate & interleave [e0,o0, e1,o1, ..., e7,o7]
    vpsrad          m0, m0, %2
    vpsrad          m1, m1, %2
    vpackssdw       m0, m0, m1
    vpshufb         m0, m0, m12
    vmovdqu [dstq + cntq*2], m0

    add           ptrq, 48
    add           cntq, 16
    cmp           cntq, endq
    jle .loop16

.right_prep:
    cmp           cntq, wq
    jge .end
    imul          tmpq, cntq, 24
    add           tmpq, filterq
.right_loop:
    HSCALE_BORDER_DOT %2, 12, tmpq
    add           tmpq, 24
    inc           cntq
    cmp           cntq, wq
    jl .right_loop
.end:
    RET
%endmacro

HSCALE_HIGH_12_3TO2 10, 9
HSCALE_HIGH_12_3TO2 12, 11

;-----------------------------------------------------------------------------
; General AVX2 high-bit-depth horizontal scaler for any filterSize % 4 == 0
; - Dedicated split-pair 4 px/iter fast path for filterSize == 12
; - 16-contiguous-tap x 4 px/iter (= 64 taps/inner iter, ZERO shuffles!) for >= 16
; - Exact OOB-safe .tail1 for any dstW.
;-----------------------------------------------------------------------------
%macro HSCALE_HIGH_X4 2 ; %1 = srcBpc (10 or 12), %2 = shift (9 or 11)
cglobal hscale%1to15_X4, 7, 15, 8, pos0, dst, w, src, filter, fltpos, fltsize16, pos1, pos2, pos3, fltstep, k, fltp1, fltp2, fltp3
    movsxd          wq, wd
    test            wq, wq
    jle .end
    movsxd  fltsize16q, fltsize16d
    lea       fltstepq, [fltsize16q*2]      ; bytes per output pixel's filter
    cmp     fltsize16q, 12
    je .fs12_entry
    and     fltsize16q, ~15

.loop4:
    cmp             wq, 4
    jl .tail1
    movsxd       pos0q, dword [fltposq +  0]
    movsxd       pos1q, dword [fltposq +  4]
    movsxd       pos2q, dword [fltposq +  8]
    movsxd       pos3q, dword [fltposq + 12]
    lea          pos0q, [srcq + pos0q*2]
    lea          pos1q, [srcq + pos1q*2]
    lea          pos2q, [srcq + pos2q*2]
    lea          pos3q, [srcq + pos3q*2]
    lea         fltp1q, [filterq + fltstepq]
    lea         fltp2q, [fltp1q  + fltstepq]
    lea         fltp3q, [fltp2q  + fltstepq]
    vpxor           m4, m4, m4
    vpxor           m5, m5, m5
    vpxor           m6, m6, m6
    vpxor           m7, m7, m7
    xor             kq, kq
    test    fltsize16q, fltsize16q
    jz .rem8

.inner16:
    vmovdqu         m0, [pos0q + kq*2]
    vpmaddwd        m0, m0, [filterq + kq*2]
    vpaddd          m4, m4, m0
    vmovdqu         m1, [pos1q + kq*2]
    vpmaddwd        m1, m1, [fltp1q + kq*2]
    vpaddd          m5, m5, m1
    vmovdqu         m2, [pos2q + kq*2]
    vpmaddwd        m2, m2, [fltp2q + kq*2]
    vpaddd          m6, m6, m2
    vmovdqu         m3, [pos3q + kq*2]
    vpmaddwd        m3, m3, [fltp3q + kq*2]
    vpaddd          m7, m7, m3
    add             kq, 16
    cmp             kq, fltsize16q
    jl .inner16

.rem8:
    test      fltstepd, 16                  ; fltsize & 8 ?
    jz .rem4
    vmovdqu        xm0, [pos0q + kq*2]
    vpmaddwd       xm0, xm0, [filterq + kq*2]
    vpaddd          m4, m4, m0
    vmovdqu        xm1, [pos1q + kq*2]
    vpmaddwd       xm1, xm1, [fltp1q + kq*2]
    vpaddd          m5, m5, m1
    vmovdqu        xm2, [pos2q + kq*2]
    vpmaddwd       xm2, xm2, [fltp2q + kq*2]
    vpaddd          m6, m6, m2
    vmovdqu        xm3, [pos3q + kq*2]
    vpmaddwd       xm3, xm3, [fltp3q + kq*2]
    vpaddd          m7, m7, m3
    add             kq, 8

.rem4:
    test      fltstepd, 8                   ; fltsize & 4 ?
    jz .reduce4
    vmovq          xm0, [pos0q + kq*2]
    vmovq          xm1, [filterq + kq*2]
    vpmaddwd       xm0, xm0, xm1
    vpaddd          m4, m4, m0
    vmovq          xm0, [pos1q + kq*2]
    vmovq          xm1, [fltp1q + kq*2]
    vpmaddwd       xm0, xm0, xm1
    vpaddd          m5, m5, m0
    vmovq          xm0, [pos2q + kq*2]
    vmovq          xm1, [fltp2q + kq*2]
    vpmaddwd       xm0, xm0, xm1
    vpaddd          m6, m6, m0
    vmovq          xm0, [pos3q + kq*2]
    vmovq          xm1, [fltp3q + kq*2]
    vpmaddwd       xm0, xm0, xm1
    vpaddd          m7, m7, m0

.reduce4:
    vphaddd         m4, m4, m5
    vphaddd         m6, m6, m7
    vphaddd         m4, m4, m6
    vextracti128   xm5, m4, 1
    vpaddd         xm4, xm4, xm5            ; [p0, p1, p2, p3]
    vpsrad         xm4, xm4, %2
    vpackssdw      xm4, xm4, xm4
    vmovq       [dstq], xm4

    lea        filterq, [fltp3q + fltstepq]
    add        fltposq, 16
    add           dstq, 8
    sub             wq, 4
    jmp .loop4

; Fast split-pair 4 px/iter path for filterSize == 12 (contiguous filter layout)
.fs12_entry:
    cmp             wq, 4
    jl .fs12_tail1
.fs12_loop4:
    movsxd       pos0q, dword [fltposq +  0]
    movsxd       pos1q, dword [fltposq +  4]
    movsxd       pos2q, dword [fltposq +  8]
    movsxd       pos3q, dword [fltposq + 12]
    vmovdqu        xm0, [srcq + pos0q*2 +  0]
    vmovdqu        xm1, [srcq + pos1q*2 +  8]
    vmovq          xm2, [srcq + pos0q*2 + 16]
    vmovhps        xm2, xm2, [srcq + pos1q*2 + 0]
    vpmaddwd       xm0, xm0, [filterq +  0]
    vpmaddwd       xm1, xm1, [filterq + 32]
    vpmaddwd       xm2, xm2, [filterq + 16]
    vphaddd        xm0, xm0, xm1
    vpaddd         xm0, xm0, xm2

    vmovdqu        xm3, [srcq + pos2q*2 +  0]
    vmovdqu        xm4, [srcq + pos3q*2 +  8]
    vmovq          xm5, [srcq + pos2q*2 + 16]
    vmovhps        xm5, xm5, [srcq + pos3q*2 + 0]
    vpmaddwd       xm3, xm3, [filterq + 48]
    vpmaddwd       xm4, xm4, [filterq + 80]
    vpmaddwd       xm5, xm5, [filterq + 64]
    vphaddd        xm3, xm3, xm4
    vpaddd         xm3, xm3, xm5

    vphaddd        xm0, xm0, xm3
    vpsrad         xm0, xm0, %2
    vpackssdw      xm0, xm0, xm0
    vmovq       [dstq], xm0

    add        filterq, 96
    add        fltposq, 16
    add           dstq, 8
    sub             wq, 4
    cmp             wq, 4
    jge .fs12_loop4

.fs12_tail1:
    test            wq, wq
    jle .end
.fs12_tail1_loop:
    movsxd       pos0q, dword [fltposq]
    vmovdqu        xm0, [srcq + pos0q*2 + 0]
    vpmaddwd       xm0, xm0, [filterq + 0]
    vmovq          xm1, [srcq + pos0q*2 + 16]
    vmovq          xm2, [filterq + 16]
    vpmaddwd       xm1, xm1, xm2
    vpaddd         xm0, xm0, xm1
    vphaddd        xm0, xm0, xm0
    vphaddd        xm0, xm0, xm0
    vpsrad         xm0, xm0, %2
    vpackssdw      xm0, xm0, xm0
    vpextrw     [dstq], xm0, 0
    add        filterq, 24
    add        fltposq, 4
    add           dstq, 2
    dec             wq
    jg .fs12_tail1_loop
    RET

.tail1:
    test            wq, wq
    jle .end
.tail1_loop:
    movsxd       pos0q, dword [fltposq]
    lea          pos0q, [srcq + pos0q*2]
    vpxor           m4, m4, m4
    xor             kq, kq
    test    fltsize16q, fltsize16q
    jz .tail1_rem8
.tail1_inner16:
    vmovdqu         m0, [pos0q + kq*2]
    vpmaddwd        m0, m0, [filterq + kq*2]
    vpaddd          m4, m4, m0
    add             kq, 16
    cmp             kq, fltsize16q
    jl .tail1_inner16
.tail1_rem8:
    test      fltstepd, 16
    jz .tail1_rem4
    vmovdqu        xm0, [pos0q + kq*2]
    vpmaddwd       xm0, xm0, [filterq + kq*2]
    vpaddd          m4, m4, m0
    add             kq, 8
.tail1_rem4:
    test      fltstepd, 8
    jz .tail1_reduce
    vmovq          xm0, [pos0q + kq*2]
    vmovq          xm2, [filterq + kq*2]
    vpmaddwd       xm0, xm0, xm2
    vpaddd          m4, m4, m0
.tail1_reduce:
    vextracti128   xm5, m4, 1
    vpaddd         xm4, xm4, xm5
    vphaddd        xm4, xm4, xm4
    vphaddd        xm4, xm4, xm4
    vpsrad         xm4, xm4, %2
    vpackssdw      xm4, xm4, xm4
    vpextrw     [dstq], xm4, 0
    add        filterq, fltstepq
    add        fltposq, 4
    add           dstq, 2
    dec             wq
    jg .tail1_loop
.end:
    RET
%endmacro

HSCALE_HIGH_X4 10, 9
HSCALE_HIGH_X4 12, 11
%endif
%endif
