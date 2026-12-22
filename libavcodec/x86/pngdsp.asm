;******************************************************************************
;* x86 optimizations for PNG decoding
;*
;* Copyright (c) 2008 Loren Merritt <lorenm@u.washington.edu>
;* Copyright (c) 2012 Ronald S. Bultje <rsbultje@gmail.com>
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

pb_q0_to_q1:   db -1,-1,-1,-1,-1,-1,-1,-1, 7,7,7,7,7,7,7,7
               db -1,-1,-1,-1,-1,-1,-1,-1, 7,7,7,7,7,7,7,7
pb_w7_bcast:   db 14,15,14,15,14,15,14,15,14,15,14,15,14,15,14,15
               db 14,15,14,15,14,15,14,15,14,15,14,15,14,15,14,15
pb_sub3_bcast: db 9,10,11, 9,10,11, 9,10,11, 9,10,11, -1,-1,-1,-1
               db 9,10,11, 9,10,11, 9,10,11, 9,10,11, -1,-1,-1,-1
pb_sub6_bcast: db 6,7,8,9,10,11, 6,7,8,9,10,11, -1,-1,-1,-1
               db 6,7,8,9,10,11, 6,7,8,9,10,11, -1,-1,-1,-1
pb_pack_d2b:   db 0,4,8,12, -1,-1,-1,-1, -1,-1,-1,-1, -1,-1,-1,-1
               db 0,4,8,12, -1,-1,-1,-1, -1,-1,-1,-1, -1,-1,-1,-1
pd_255:        times 8 dd 255
pd_256:        times 8 dd 256
pd_512:        times 8 dd 512
pb_pack6_avg:  db 0,1,2,3,4,5, 8,9,10,11,12,13, -1,-1,-1,-1
pb_pack3_lo:   db 0,1,2, 8,9,10, -1,-1,-1,-1,-1,-1,-1,-1,-1,-1
pb_pack3_hi:   db -1,-1,-1,-1,-1,-1, 0,1,2, 8,9,10, -1,-1,-1,-1

cextern pb_1
cextern pb_15
cextern pw_255

SECTION .text

INIT_XMM sse2
cglobal add_bytes_l2, 4, 6, 2, dst, src1, src2, wa, w, i
    xor                 id, id

    ; vector loop
    mov                 wd, wad
    and                wad, ~(mmsize*2-1)
    jz               .tail

.loop_v:
    movu                m0, [src2q+iq]
    movu                m1, [src2q+iq+mmsize]
    paddb               m0, [src1q+iq]
    paddb               m1, [src1q+iq+mmsize]
    movu  [dstq+iq       ], m0
    movu  [dstq+iq+mmsize], m1
    add                 id, mmsize*2
    cmp                 id, wad
    jl .loop_v

    ; vector loop
.tail:
    mov                wad, wd
    and                wad, ~7
    jmp .end_l
.loop_l:
    movq                m0, [src2q+iq]
    movq                m1, [src1q+iq]
    paddb               m0, m1
    movq  [dstq+iq       ], m0
    add                 id, 8
.end_l:
    cmp                 id, wad
    jl .loop_l

    ; scalar loop for leftover
    jmp .end_s
.loop_s:
    mov                wab, [src1q+iq]
    add                wab, [src2q+iq]
    mov          [dstq+iq], wab
    inc                 id
.end_s:
    cmp                 id, wd
    jl .loop_s
    RET

INIT_XMM ssse3
cglobal png_add_paeth_prediction, 5, 7, 8, dst, src, top, w, bpp, end, cntr
%if ARCH_X86_64
    movsxd            bppq, bppd
    movsxd              wq, wd
%endif
    lea               endq, [dstq+wq-(mmsize/4-1)]
    sub               topq, dstq
    sub               srcq, dstq
    sub               dstq, bppq
    pxor                m7, m7

    PUSH              dstq
    lea              cntrq, [bppq-1]
    shr              cntrq, 2 + mmsize/32
.bpp_loop:
    lea               dstq, [dstq+cntrq*(mmsize/4)]
    movd                m0, [dstq]
    movd                m1, [topq+dstq]
    punpcklbw           m0, m7
    punpcklbw           m1, m7
    add               dstq, bppq
.loop:
    mova                m2, m1
    movd                m1, [topq+dstq]
    mova                m3, m2
    punpcklbw           m1, m7
    mova                m4, m2
    psubw               m3, m1
    psubw               m4, m0
    mova                m5, m3
    paddw               m5, m4
    pabsw               m3, m3
    pabsw               m4, m4
    pabsw               m5, m5
    mova                m6, m4
    pminsw              m6, m5
    pcmpgtw             m3, m6
    pcmpgtw             m4, m5
    mova                m6, m4
    pand                m4, m3
    pandn               m6, m3
    pandn               m3, m0
    movd                m0, [srcq+dstq]
    pand                m6, m1
    pand                m2, m4
    punpcklbw           m0, m7
    paddw               m0, m6
    paddw               m3, m2
    paddw               m0, m3
    pand                m0, [pw_255]
    mova                m3, m0
    packuswb            m3, m3
    movd            [dstq], m3
    add               dstq, bppq
    cmp               dstq, endq
    jl .loop

    mov               dstq, [rsp]
    dec              cntrq
    jge .bpp_loop
    POP               dstq
    RET

;------------------------------------------------------------------------------
; AVX2 x86-64 PNG unfiltering kernels
;------------------------------------------------------------------------------

%if ARCH_X86_64 && HAVE_AVX2_EXTERNAL

;------------------------------------------------------------------------------
; void ff_add_bytes_l2_avx2(uint8_t *dst, const uint8_t *src1,
;                           const uint8_t *src2, int w);
;------------------------------------------------------------------------------

INIT_YMM avx2
cglobal add_bytes_l2, 4, 5, 4, dst, src1, src2, w, tmp
    movsxd              wq, wd
    cmp                 wq, 128
    jl .check32
.loop128:
    vmovdqu             m0, [src2q     ]
    vmovdqu             m1, [src2q + 32]
    vmovdqu             m2, [src2q + 64]
    vmovdqu             m3, [src2q + 96]
    vpaddb              m0, m0, [src1q     ]
    vpaddb              m1, m1, [src1q + 32]
    vpaddb              m2, m2, [src1q + 64]
    vpaddb              m3, m3, [src1q + 96]
    vmovdqu    [dstq     ], m0
    vmovdqu    [dstq + 32], m1
    vmovdqu    [dstq + 64], m2
    vmovdqu    [dstq + 96], m3
    add               src1q, 128
    add               src2q, 128
    add                dstq, 128
    sub                  wq, 128
    cmp                  wq, 128
    jge .loop128
.check32:
    cmp                 wq, 32
    jl .check16
.loop32:
    vmovdqu             m0, [src2q]
    vpaddb              m0, m0, [src1q]
    vmovdqu         [dstq], m0
    add               src1q, 32
    add               src2q, 32
    add                dstq, 32
    sub                  wq, 32
    cmp                  wq, 32
    jge .loop32
.check16:
    cmp                 wq, 16
    jl .check8
    vmovdqu            xm0, [src2q]
    vpaddb             xm0, xm0, [src1q]
    vmovdqu         [dstq], xm0
    add               src1q, 16
    add               src2q, 16
    add                dstq, 16
    sub                  wq, 16
.check8:
    cmp                 wq, 8
    jl .scalar
    vmovq              xm0, [src2q]
    vmovq              xm1, [src1q]
    vpaddb             xm0, xm0, xm1
    vmovq           [dstq], xm0
    add               src1q, 8
    add               src2q, 8
    add                dstq, 8
    sub                  wq, 8
.scalar:
    test                wq, wq
    jle .done
.loop_s:
    mov               tmpb, [src1q]
    add               tmpb, [src2q]
    mov             [dstq], tmpb
    inc               src1q
    inc               src2q
    inc                dstq
    dec                  wq
    jnz .loop_s
.done:
    RET

;------------------------------------------------------------------------------
; void ff_png_add_sub_prediction_avx2(uint8_t *dst, const uint8_t *src,
;                                     int w, int bpp);
; AVX2 Kogge-Stone parallel prefix-sum for ALL bpp = 1, 2, 3, 4, 6, 8!
;------------------------------------------------------------------------------

INIT_YMM avx2
cglobal png_add_sub_prediction, 4, 7, 6, dst, src, w, bpp, orig_dst, tmp, nbpp
    movsxd              wq, wd
    movsxd            bppq, bppd
    mov          orig_dstq, dstq
    vpxor               m0, m0, m0

    cmp               bppd, 4
    je .bpp4
    cmp               bppd, 8
    je .bpp8
    cmp               bppd, 3
    je .bpp3
    cmp               bppd, 6
    je .bpp6
    cmp               bppd, 1
    je .bpp1
    cmp               bppd, 2
    je .bpp2
    jmp .tail_scalar

.bpp1:
    cmp                 wq, 32
    jl .tail_scalar
    vbroadcasti128      m4, [pb_15]
    vmovdqa             m5, [pb_q0_to_q1]
.loop1:
    vmovdqu             m1, [srcq]
    vpsllq              m2, m1, 8
    vpaddb              m1, m1, m2
    vpsllq              m2, m1, 16
    vpaddb              m1, m1, m2
    vpsllq              m2, m1, 32
    vpaddb              m1, m1, m2
    vpshufb             m2, m1, m5
    vpaddb              m1, m1, m2
    vpshufb             m2, m1, m4
    vperm2i128          m3, m2, m2, 0x08
    vpaddb              m1, m1, m3
    vpaddb              m1, m1, m0
    vmovdqu         [dstq], m1
    vperm2i128          m3, m2, m2, 0x01
    vpaddb              m3, m3, m2
    vpaddb              m0, m0, m3
    add               srcq, 32
    add               dstq, 32
    sub                 wq, 32
    cmp                 wq, 32
    jge .loop1
    jmp .tail_scalar

.bpp2:
    cmp                 wq, 32
    jl .tail_scalar
    vmovdqa             m4, [pb_w7_bcast]
.loop2:
    vmovdqu             m1, [srcq]
    vpslldq             m2, m1, 2
    vpaddb              m1, m1, m2
    vpslldq             m2, m1, 4
    vpaddb              m1, m1, m2
    vpslldq             m2, m1, 8
    vpaddb              m1, m1, m2
    vpshufb             m2, m1, m4
    vperm2i128          m3, m2, m2, 0x08
    vpaddb              m1, m1, m3
    vpaddb              m1, m1, m0
    vmovdqu         [dstq], m1
    vperm2i128          m3, m2, m2, 0x01
    vpaddb              m3, m3, m2
    vpaddb              m0, m0, m3
    add               srcq, 32
    add               dstq, 32
    sub                 wq, 32
    cmp                 wq, 32
    jge .loop2
    jmp .tail_scalar

.bpp4:
    cmp                 wq, 32
    jl .bpp4_tail4
.loop4:
    vmovdqu             m1, [srcq]
    vpslldq             m2, m1, 4
    vpaddb              m1, m1, m2
    vpslldq             m2, m1, 8
    vpaddb              m1, m1, m2
    vpshufd             m2, m1, 0xff
    vperm2i128          m3, m2, m2, 0x08
    vpaddb              m1, m1, m3
    vpaddb              m1, m1, m0
    vmovdqu         [dstq], m1
    vperm2i128          m3, m2, m2, 0x01
    vpaddb              m3, m3, m2
    vpaddb              m0, m0, m3
    add               srcq, 32
    add               dstq, 32
    sub                 wq, 32
    cmp                 wq, 32
    jge .loop4
.bpp4_tail4:
    cmp                 wq, 4
    jl .tail_scalar
.loop4_s:
    vmovd              xm1, [srcq]
    vpaddb             xm0, xm0, xm1
    vmovd           [dstq], xm0
    add               srcq, 4
    add               dstq, 4
    sub                 wq, 4
    cmp                 wq, 4
    jge .loop4_s
    jmp .tail_scalar

.bpp8:
    cmp                 wq, 32
    jl .bpp8_tail8
.loop8:
    vmovdqu             m1, [srcq]
    vpslldq             m2, m1, 8
    vpaddb              m1, m1, m2
    vpunpckhqdq         m2, m1, m1
    vperm2i128          m3, m2, m2, 0x08
    vpaddb              m1, m1, m3
    vpaddb              m1, m1, m0
    vmovdqu         [dstq], m1
    vperm2i128          m3, m2, m2, 0x01
    vpaddb              m3, m3, m2
    vpaddb              m0, m0, m3
    add               srcq, 32
    add               dstq, 32
    sub                 wq, 32
    cmp                 wq, 32
    jge .loop8
.bpp8_tail8:
    cmp                 wq, 8
    jl .tail_scalar
.loop8_s:
    vmovq              xm1, [srcq]
    vpaddb             xm0, xm0, xm1
    vmovq           [dstq], xm0
    add               srcq, 8
    add               dstq, 8
    sub                 wq, 8
    cmp                 wq, 8
    jge .loop8_s
    jmp .tail_scalar

.bpp3:
    cmp                 wq, 28
    jl .tail_scalar
    vmovdqa             m4, [pb_sub3_bcast]
.loop3:
    vmovdqu            xm1, [srcq]
    vinserti128         m1, m1, [srcq + 12], 1
    vpslldq             m2, m1, 3
    vpaddb              m1, m1, m2
    vpslldq             m2, m1, 6
    vpaddb              m1, m1, m2
    vpshufb             m2, m1, m4
    vperm2i128          m3, m2, m2, 0x08
    vpaddb              m1, m1, m3
    vpaddb              m1, m1, m0
    vmovq           [dstq], xm1
    vpextrd     [dstq + 8], xm1, 2
    vextracti128       xm3, m1, 1
    vmovq      [dstq + 12], xm3
    vpextrd    [dstq + 20], xm3, 2
    vperm2i128          m3, m2, m2, 0x01
    vpaddb              m3, m3, m2
    vpaddb              m0, m0, m3
    add               srcq, 24
    add               dstq, 24
    sub                 wq, 24
    cmp                 wq, 28
    jge .loop3
    jmp .tail_scalar

.bpp6:
    cmp                 wq, 28
    jl .tail_scalar
    vmovdqa             m4, [pb_sub6_bcast]
.loop6:
    vmovdqu            xm1, [srcq]
    vinserti128         m1, m1, [srcq + 12], 1
    vpslldq             m2, m1, 6
    vpaddb              m1, m1, m2
    vpshufb             m2, m1, m4
    vperm2i128          m3, m2, m2, 0x08
    vpaddb              m1, m1, m3
    vpaddb              m1, m1, m0
    vmovq           [dstq], xm1
    vpextrd     [dstq + 8], xm1, 2
    vextracti128       xm3, m1, 1
    vmovq      [dstq + 12], xm3
    vpextrd    [dstq + 20], xm3, 2
    vperm2i128          m3, m2, m2, 0x01
    vpaddb              m3, m3, m2
    vpaddb              m0, m0, m3
    add               srcq, 24
    add               dstq, 24
    sub                 wq, 24
    cmp                 wq, 28
    jge .loop6

.tail_scalar:
    test                wq, wq
    jle .done
    mov              nbppq, dstq
    sub              nbppq, orig_dstq
    cmp              nbppq, bppq
    jge .tail_add
    mov               tmpq, bppq
    sub               tmpq, nbppq
    cmp               tmpq, wq
    cmovg             tmpq, wq
    sub                 wq, tmpq
.init_copy:
    mov              nbppb, [srcq]
    mov             [dstq], nbppb
    inc               srcq
    inc               dstq
    dec               tmpq
    jnz .init_copy
    test                wq, wq
    jle .done
.tail_add:
    mov              nbppq, bppq
    neg              nbppq
.tail_loop:
    mov               tmpb, [srcq]
    add               tmpb, [dstq + nbppq]
    mov             [dstq], tmpb
    inc               srcq
    inc               dstq
    dec                 wq
    jnz .tail_loop
.done:
    RET

;------------------------------------------------------------------------------
; void ff_png_add_avg_prediction_avx2(uint8_t *dst, const uint8_t *src,
;                                     const uint8_t *top, int w, int bpp);
; Uses algebraic identity ((a + top) >> 1) + src == (a + top + 2*src) >> 1:
; K = top + 2*src is precomputed off the critical path in 16-bit AVX2 lanes,
; reducing the serial loop-carried dependency to 3 cycles/pixel (vpaddw ->
; vpsrlw -> vpand) for bpp=2,3,4,6,8 and 3 cycles/byte scalar for bpp=1.
; Pre-loads all 16 bytes before storing: zero 4K-aliasing & safe when dst==top.
;------------------------------------------------------------------------------

%macro AVG16_STEP 3 ; %1=dst_xm, %2=prev_xm, %3=K_xm (uses xm5=pw_255)
    vpaddw             %1, %2, %3
    vpsrlw             %1, %1, 1
    vpand              %1, %1, xm5
%endmacro

INIT_YMM avx2
cglobal png_add_avg_prediction, 5, 9, 9, dst, src, top, w, bpp, orig_dst, tmp, tmp2, tmp3
    movsxd              wq, wd
    movsxd            bppq, bppd
    mov          orig_dstq, dstq
    vpxor              xm0, xm0, xm0
    vmovdqa            xm5, [pw_255]

    cmp               bppd, 8
    je .bpp8
    cmp               bppd, 4
    je .bpp4
    cmp               bppd, 6
    je .bpp6
    cmp               bppd, 3
    je .bpp3
    cmp               bppd, 2
    je .bpp2
    cmp               bppd, 1
    je .bpp1
    jmp .tail_scalar

.bpp1:
    xor               tmpd, tmpd            ; a = 0 for first pixel
    cmp                 wq, 4
    jl .loop1_tail
.loop1_4:
    mov               bppd, [topq]          ; preload 4 bytes (zero 4K-alias, dst==top safe)
    mov          orig_dstd, [srcq]
    ; byte 0
    movzx            tmp2d, bppb
    movzx            tmp3d, orig_dstb
    lea              tmp2d, [tmp2q + tmp3q*2]
    shr               bppd, 8
    shr          orig_dstd, 8
    add               tmpd, tmp2d
    shr               tmpd, 1
    and               tmpd, 0xff
    mov         [dstq + 0], tmpb
    ; byte 1
    movzx            tmp2d, bppb
    movzx            tmp3d, orig_dstb
    lea              tmp2d, [tmp2q + tmp3q*2]
    shr               bppd, 8
    shr          orig_dstd, 8
    add               tmpd, tmp2d
    shr               tmpd, 1
    and               tmpd, 0xff
    mov         [dstq + 1], tmpb
    ; byte 2
    movzx            tmp2d, bppb
    movzx            tmp3d, orig_dstb
    lea              tmp2d, [tmp2q + tmp3q*2]
    shr               bppd, 8
    shr          orig_dstd, 8
    add               tmpd, tmp2d
    shr               tmpd, 1
    and               tmpd, 0xff
    mov         [dstq + 2], tmpb
    ; byte 3
    lea              tmp2d, [bppq + orig_dstq*2]
    add               tmpd, tmp2d
    shr               tmpd, 1
    and               tmpd, 0xff
    mov         [dstq + 3], tmpb
    add               topq, 4
    add               srcq, 4
    add               dstq, 4
    sub                 wq, 4
    cmp                 wq, 4
    jge .loop1_4
.loop1_tail:
    test                wq, wq
    jle .done
.loop1_s:
    movzx            tmp2d, byte [topq]
    movzx            tmp3d, byte [srcq]
    lea              tmp2d, [tmp2q + tmp3q*2]
    add               tmpd, tmp2d
    shr               tmpd, 1
    and               tmpd, 0xff
    mov             [dstq], tmpb
    inc               topq
    inc               srcq
    inc               dstq
    dec                 wq
    jnz .loop1_s
    RET

.bpp2:
    cmp                 wq, 16
    jl .tail_scalar
.loop2:
    vpmovzxbw           m1, [topq]
    vpmovzxbw           m2, [srcq]
    vpaddw              m2, m2, m2
    vpaddw              m1, m1, m2
    vextracti128       xm2, m1, 1
    AVG16_STEP         xm3, xm0, xm1
    vpsrldq            xm1, xm1, 4
    AVG16_STEP         xm4, xm3, xm1
    vpsrldq            xm1, xm1, 4
    AVG16_STEP         xm6, xm4, xm1
    vpsrldq            xm1, xm1, 4
    AVG16_STEP         xm7, xm6, xm1
    vpunpckldq         xm3, xm3, xm4
    vpunpckldq         xm6, xm6, xm7
    vpunpcklqdq        xm3, xm3, xm6
    AVG16_STEP         xm4, xm7, xm2
    vpsrldq            xm2, xm2, 4
    AVG16_STEP         xm6, xm4, xm2
    vpsrldq            xm2, xm2, 4
    AVG16_STEP         xm7, xm6, xm2
    vpsrldq            xm2, xm2, 4
    AVG16_STEP         xm0, xm7, xm2
    vpunpckldq         xm4, xm4, xm6
    vpunpckldq         xm7, xm7, xm0
    vpunpcklqdq        xm4, xm4, xm7
    vpackuswb          xm3, xm3, xm4
    vmovdqu         [dstq], xm3
    add               topq, 16
    add               srcq, 16
    add               dstq, 16
    sub                 wq, 16
    cmp                 wq, 16
    jge .loop2
    jmp .tail_scalar

.bpp8:
    cmp                 wq, 16
    jl .bpp8_tail8
.loop8:
    vpmovzxbw           m1, [topq]
    vpmovzxbw           m2, [srcq]
    vpaddw              m2, m2, m2
    vpaddw              m1, m1, m2
    vextracti128       xm2, m1, 1
    AVG16_STEP         xm4, xm0, xm1
    AVG16_STEP         xm0, xm4, xm2
    vpackuswb          xm3, xm4, xm0
    vmovdqu         [dstq], xm3
    add               topq, 16
    add               srcq, 16
    add               dstq, 16
    sub                 wq, 16
    cmp                 wq, 16
    jge .loop8
.bpp8_tail8:
    cmp                 wq, 8
    jl .tail_scalar
    vpmovzxbw          xm1, [topq]
    vpmovzxbw          xm2, [srcq]
    vpaddw             xm2, xm2, xm2
    vpaddw             xm1, xm1, xm2
    AVG16_STEP         xm0, xm0, xm1
    vpackuswb          xm3, xm0, xm0
    vmovq           [dstq], xm3
    add               topq, 8
    add               srcq, 8
    add               dstq, 8
    sub                 wq, 8
    jmp .tail_scalar

.bpp4:
    cmp                 wq, 16
    jl .bpp4_tail4
.loop4:
    vpmovzxbw           m1, [topq]
    vpmovzxbw           m2, [srcq]
    vpaddw              m2, m2, m2
    vpaddw              m1, m1, m2
    vextracti128       xm2, m1, 1
    vpsrldq            xm3, xm1, 8
    vpsrldq            xm4, xm2, 8
    AVG16_STEP         xm6, xm0, xm1
    AVG16_STEP         xm7, xm6, xm3
    AVG16_STEP         xm1, xm7, xm2
    AVG16_STEP         xm0, xm1, xm4
    vpunpcklqdq        xm6, xm6, xm7
    vpunpcklqdq        xm1, xm1, xm0
    vpackuswb          xm6, xm6, xm1
    vmovdqu         [dstq], xm6
    add               topq, 16
    add               srcq, 16
    add               dstq, 16
    sub                 wq, 16
    cmp                 wq, 16
    jge .loop4
.bpp4_tail4:
    cmp                 wq, 4
    jl .tail_scalar
.loop4_s:
    vmovd              xm1, [topq]
    vpmovzxbw          xm1, xm1
    vmovd              xm2, [srcq]
    vpmovzxbw          xm2, xm2
    vpaddw             xm2, xm2, xm2
    vpaddw             xm1, xm1, xm2
    AVG16_STEP         xm0, xm0, xm1
    vpackuswb          xm3, xm0, xm0
    vmovd           [dstq], xm3
    add               topq, 4
    add               srcq, 4
    add               dstq, 4
    sub                 wq, 4
    cmp                 wq, 4
    jge .loop4_s
    jmp .tail_scalar

.bpp6:
    cmp                 wq, 16
    jl .tail_scalar
    vmovdqa            xm6, [pb_pack6_avg]
.loop6:
    vpmovzxbw           m1, [topq]
    vpmovzxbw           m2, [srcq]
    vpaddw              m2, m2, m2
    vpaddw              m1, m1, m2
    vextracti128       xm2, m1, 1
    vpalignr           xm2, xm2, xm1, 12
    AVG16_STEP         xm4, xm0, xm1
    AVG16_STEP         xm0, xm4, xm2
    vpackuswb          xm3, xm4, xm0
    vpshufb            xm3, xm3, xm6
    vmovq           [dstq], xm3
    vpsrldq            xm3, xm3, 8
    vmovd       [dstq + 8], xm3
    add               topq, 12
    add               srcq, 12
    add               dstq, 12
    sub                 wq, 12
    cmp                 wq, 16
    jge .loop6
    jmp .tail_scalar

.bpp3:
    cmp                 wq, 16
    jl .tail_scalar
    vmovdqa            xm8, [pb_pack3_lo]
.loop3:
    vpmovzxbw           m1, [topq]
    vpmovzxbw           m2, [srcq]
    vpaddw              m2, m2, m2
    vpaddw              m1, m1, m2
    vextracti128       xm2, m1, 1
    vpsrldq            xm3, xm1, 6
    vpalignr           xm4, xm2, xm1, 12
    vpsrldq            xm2, xm2, 2
    AVG16_STEP         xm6, xm0, xm1
    AVG16_STEP         xm7, xm6, xm3
    AVG16_STEP         xm1, xm7, xm4
    AVG16_STEP         xm0, xm1, xm2
    vpackuswb          xm6, xm6, xm7
    vpackuswb          xm1, xm1, xm0
    vpshufb            xm6, xm6, xm8
    vpshufb            xm1, xm1, [pb_pack3_hi]
    vpor               xm6, xm6, xm1
    vmovq           [dstq], xm6
    vpsrldq            xm6, xm6, 8
    vmovd       [dstq + 8], xm6
    add               topq, 12
    add               srcq, 12
    add               dstq, 12
    sub                 wq, 12
    cmp                 wq, 16
    jge .loop3

.tail_scalar:
    test                wq, wq
    jle .done
    mov               tmpq, dstq
    sub               tmpq, orig_dstq
    cmp               tmpq, bppq
    jge .tail_avg
    mov          orig_dstq, bppq
    sub          orig_dstq, tmpq
    cmp          orig_dstq, wq
    cmovg        orig_dstq, wq
    sub                 wq, orig_dstq
.init_avg:
    movzx             tmpd, byte [topq]
    shr               tmpd, 1
    add               tmpb, [srcq]
    mov             [dstq], tmpb
    inc               topq
    inc               srcq
    inc               dstq
    dec          orig_dstq
    jnz .init_avg
    test                wq, wq
    jle .done
.tail_avg:
    neg               bppq
.tail_avg_loop:
    movzx             tmpd, byte [dstq + bppq]
    movzx        orig_dstd, byte [topq]
    add               tmpd, orig_dstd
    shr               tmpd, 1
    add               tmpb, [srcq]
    mov             [dstq], tmpb
    inc               topq
    inc               srcq
    inc               dstq
    dec                 wq
    jnz .tail_avg_loop
.done:
    RET

;------------------------------------------------------------------------------
; void ff_png_add_paeth_prediction_avx2(uint8_t *dst, const uint8_t *src,
;                                       const uint8_t *top, int w, int bpp);
; 16-byte pre-loaded (zero 4K-aliasing!) single-pass 32-bit vpminsd Paeth
; for bpp = 3, 4 (XMM) and bpp = 6, 8 (YMM).
;------------------------------------------------------------------------------

%macro PAETH_CORE 1 ; reg prefix: xm or m (uses 0..13; 14=top_buf, 15=src_buf)
    vpsubd          %1 %+ 4, %1 %+ 2, %1 %+ 1    ; dbc = b - c
    vpabsd          %1 %+ 5, %1 %+ 4             ; pa = |b - c|
    vpslld          %1 %+ 5, %1 %+ 5, 10         ; pa_hi = pa << 10
    vpor            %1 %+ 6, %1 %+ 2, %1 %+ 11   ; b_tag = b | 0x100
    vpor            %1 %+ 7, %1 %+ 1, %1 %+ 12   ; c_tag = c | 0x200

    ; Critical path from a (%1+0) to next a (%1+0): 8 cycles, 19 ALU uops!
    vpsubd          %1 %+ 8, %1 %+ 0, %1 %+ 1    ; [c0->1] dac = a - c
    vpor            %1 %+ 9, %1 %+ 5, %1 %+ 0    ; [c0->1] ka = pa_hi | a
    vpabsd          %1 %+ 1, %1 %+ 8             ; [c1->2] pb = |dac|
    vpaddd          %1 %+ 8, %1 %+ 8, %1 %+ 4    ; [c1->2] pc_raw = dac + dbc
    vpslld          %1 %+ 1, %1 %+ 1, 10         ; [c2->3] pb_hi = pb << 10
    vpabsd          %1 %+ 8, %1 %+ 8             ; [c2->3] pc = |pc_raw|
    vpor            %1 %+ 1, %1 %+ 1, %1 %+ 6    ; [c3->4] kb = pb_hi | b_tag
    vpslld          %1 %+ 8, %1 %+ 8, 10         ; [c3->4] pc_hi = pc << 10
    vpminsd         %1 %+ 9, %1 %+ 9, %1 %+ 1    ; [c4->5] mab = min(ka, kb)
    vpor            %1 %+ 8, %1 %+ 8, %1 %+ 7    ; [c4->5] kc = pc_hi | c_tag
    vpminsd         %1 %+ 8, %1 %+ 9, %1 %+ 8    ; [c5->6] best = min(mab, kc)
    vpaddd          %1 %+ 8, %1 %+ 8, %1 %+ 3    ; [c6->7] best + src
    vpand           %1 %+ 0, %1 %+ 8, %1 %+ 10   ; [c7->8] next a = (p + src) & 255

    vmovdqa         %1 %+ 1, %1 %+ 2             ; c = b
    vpshufb         %1 %+ 8, %1 %+ 0, %1 %+ 13   ; pack dwords -> bytes
%endmacro

INIT_YMM avx2
cglobal png_add_paeth_prediction, 5, 6, 16, dst, src, top, w, bpp, end
    movsxd              wq, wd

    cmp               bppd, 4
    je .bpp4
    cmp               bppd, 8
    je .bpp8
    cmp               bppd, 3
    je .bpp3
    cmp               bppd, 6
    je .bpp6
    RET

.bpp4:
    cmp                 wq, 4
    jl .done
    vmovdqa           xm10, [pd_255]
    vmovdqa           xm11, [pd_256]
    vmovdqa           xm12, [pd_512]
    vmovdqa           xm13, [pb_pack_d2b]
    vpmovzxbd          xm0, [dstq - 4]
    vpmovzxbd          xm1, [topq - 4]
    cmp                 wq, 16
    jl .bpp4_tail
.loop4:
    vmovdqu           xm14, [topq]
    vmovdqu           xm15, [srcq]
    vpmovzxbd          xm2, xm14
    vpmovzxbd          xm3, xm15
    PAETH_CORE          xm
    vmovd       [dstq + 0], xm8
    vpsrldq           xm14, xm14, 4
    vpsrldq           xm15, xm15, 4
    vpmovzxbd          xm2, xm14
    vpmovzxbd          xm3, xm15
    PAETH_CORE          xm
    vmovd       [dstq + 4], xm8
    vpsrldq           xm14, xm14, 4
    vpsrldq           xm15, xm15, 4
    vpmovzxbd          xm2, xm14
    vpmovzxbd          xm3, xm15
    PAETH_CORE          xm
    vmovd       [dstq + 8], xm8
    vpsrldq           xm14, xm14, 4
    vpsrldq           xm15, xm15, 4
    vpmovzxbd          xm2, xm14
    vpmovzxbd          xm3, xm15
    PAETH_CORE          xm
    vmovd      [dstq + 12], xm8
    add               topq, 16
    add               srcq, 16
    add               dstq, 16
    sub                 wq, 16
    cmp                 wq, 16
    jge .loop4
.bpp4_tail:
    cmp                 wq, 4
    jl .done
.loop4_t:
    vpmovzxbd          xm2, [topq]
    vpmovzxbd          xm3, [srcq]
    PAETH_CORE          xm
    vmovd           [dstq], xm8
    add               topq, 4
    add               srcq, 4
    add               dstq, 4
    sub                 wq, 4
    cmp                 wq, 4
    jge .loop4_t
    RET

.bpp3:
    cmp                 wq, 4
    jl .done
    vmovdqa           xm10, [pd_255]
    vmovdqa           xm11, [pd_256]
    vmovdqa           xm12, [pd_512]
    vmovdqa           xm13, [pb_pack_d2b]
    vpmovzxbd          xm0, [dstq - 3]
    vpmovzxbd          xm1, [topq - 3]
    cmp                 wq, 16
    jl .bpp3_tail
.loop3:
    vmovdqu           xm14, [topq]
    vmovdqu           xm15, [srcq]
    vpmovzxbd          xm2, xm14
    vpmovzxbd          xm3, xm15
    PAETH_CORE          xm
    vmovd       [dstq + 0], xm8
    vpsrldq           xm14, xm14, 3
    vpsrldq           xm15, xm15, 3
    vpmovzxbd          xm2, xm14
    vpmovzxbd          xm3, xm15
    PAETH_CORE          xm
    vmovd       [dstq + 3], xm8
    vpsrldq           xm14, xm14, 3
    vpsrldq           xm15, xm15, 3
    vpmovzxbd          xm2, xm14
    vpmovzxbd          xm3, xm15
    PAETH_CORE          xm
    vmovd       [dstq + 6], xm8
    vpsrldq           xm14, xm14, 3
    vpsrldq           xm15, xm15, 3
    vpmovzxbd          xm2, xm14
    vpmovzxbd          xm3, xm15
    PAETH_CORE          xm
    vmovd       [dstq + 9], xm8
    add               topq, 12
    add               srcq, 12
    add               dstq, 12
    sub                 wq, 12
    cmp                 wq, 16
    jge .loop3
.bpp3_tail:
    cmp                 wq, 4
    jl .done
.loop3_t:
    vpmovzxbd          xm2, [topq]
    vpmovzxbd          xm3, [srcq]
    PAETH_CORE          xm
    vmovd           [dstq], xm8
    add               topq, 3
    add               srcq, 3
    add               dstq, 3
    sub                 wq, 3
    cmp                 wq, 4
    jge .loop3_t
    RET

.bpp8:
    cmp                 wq, 8
    jl .done
    vmovdqa            m10, [pd_255]
    vmovdqa            m11, [pd_256]
    vmovdqa            m12, [pd_512]
    vmovdqa            m13, [pb_pack_d2b]
    vpmovzxbd           m0, [dstq - 8]
    vpmovzxbd           m1, [topq - 8]
    cmp                 wq, 16
    jl .bpp8_tail
.loop8:
    vmovdqu           xm14, [topq]
    vmovdqu           xm15, [srcq]
    vpmovzxbd           m2, xm14
    vpmovzxbd           m3, xm15
    PAETH_CORE           m
    vextracti128       xm9, m8, 1
    vmovd       [dstq + 0], xm8
    vmovd       [dstq + 4], xm9
    vpsrldq           xm14, xm14, 8
    vpsrldq           xm15, xm15, 8
    vpmovzxbd           m2, xm14
    vpmovzxbd           m3, xm15
    PAETH_CORE           m
    vextracti128       xm9, m8, 1
    vmovd       [dstq + 8], xm8
    vmovd      [dstq + 12], xm9
    add               topq, 16
    add               srcq, 16
    add               dstq, 16
    sub                 wq, 16
    cmp                 wq, 16
    jge .loop8
.bpp8_tail:
    cmp                 wq, 8
    jl .done
    vpmovzxbd           m2, [topq]
    vpmovzxbd           m3, [srcq]
    PAETH_CORE           m
    vextracti128       xm9, m8, 1
    vmovd           [dstq], xm8
    vmovd       [dstq + 4], xm9
    RET

.bpp6:
    cmp                 wq, 6
    jl .done
    vmovdqa            m10, [pd_255]
    vmovdqa            m11, [pd_256]
    vmovdqa            m12, [pd_512]
    vmovdqa            m13, [pb_pack_d2b]
    vmovd              xm0, [dstq - 6]
    vpinsrw            xm0, xm0, word [dstq - 2], 2
    vpmovzxbd           m0, xm0
    vmovd              xm1, [topq - 6]
    vpinsrw            xm1, xm1, word [topq - 2], 2
    vpmovzxbd           m1, xm1
    cmp                 wq, 16
    jl .bpp6_tail
.loop6:
    vmovdqu           xm14, [topq]
    vmovdqu           xm15, [srcq]
    vpmovzxbd           m2, xm14
    vpmovzxbd           m3, xm15
    PAETH_CORE           m
    vextracti128       xm9, m8, 1
    vmovd       [dstq + 0], xm8
    vpextrw     [dstq + 4], xm9, 0
    vpsrldq           xm14, xm14, 6
    vpsrldq           xm15, xm15, 6
    vpmovzxbd           m2, xm14
    vpmovzxbd           m3, xm15
    PAETH_CORE           m
    vextracti128       xm9, m8, 1
    vmovd       [dstq + 6], xm8
    vpextrw    [dstq + 10], xm9, 0
    add               topq, 12
    add               srcq, 12
    add               dstq, 12
    sub                 wq, 12
    cmp                 wq, 16
    jge .loop6
.bpp6_tail:
    cmp                 wq, 6
    jl .done
.loop6_t:
    vmovd              xm2, [topq]
    vpinsrw            xm2, xm2, word [topq + 4], 2
    vpmovzxbd           m2, xm2
    vmovd              xm3, [srcq]
    vpinsrw            xm3, xm3, word [srcq + 4], 2
    vpmovzxbd           m3, xm3
    PAETH_CORE           m
    vextracti128       xm9, m8, 1
    vmovd           [dstq], xm8
    vpextrw     [dstq + 4], xm9, 0
    add               topq, 6
    add               srcq, 6
    add               dstq, 6
    sub                 wq, 6
    cmp                 wq, 6
    jge .loop6_t
.done:
    RET

;------------------------------------------------------------------------------
; void ff_png_sub_avg_prediction_avx2(uint8_t *dst, const uint8_t *src,
;                                     const uint8_t *top, int w, int bpp);
;------------------------------------------------------------------------------

INIT_YMM avx2
cglobal png_sub_avg_prediction, 5, 7, 6, dst, src, top, w, bpp, t0, t1
    movsxd              wq, wd
    movsxd            bppq, bppd
    neg               bppq
    cmp                 wq, 32
    jl .scalar
    vmovdqa             m5, [pb_1]
.loop32:
    vmovdqu             m0, [srcq + bppq]
    vmovdqu             m1, [topq]
    vpxor               m2, m0, m1
    vpavgb              m3, m0, m1
    vpand               m2, m2, m5
    vpsubb              m3, m3, m2
    vmovdqu             m4, [srcq]
    vpsubb              m4, m4, m3
    vmovdqu         [dstq], m4
    add               srcq, 32
    add               topq, 32
    add               dstq, 32
    sub                 wq, 32
    cmp                 wq, 32
    jge .loop32
.scalar:
    test                wq, wq
    jle .done
.loop_s:
    movzx              t0d, byte [srcq + bppq]
    movzx              t1d, byte [topq]
    add                t0d, t1d
    shr                t0d, 1
    mov                t1b, [srcq]
    sub                t1b, t0b
    mov             [dstq], t1b
    inc               srcq
    inc               topq
    inc               dstq
    dec                 wq
    jnz .loop_s
.done:
    RET

;------------------------------------------------------------------------------
; void ff_png_sub_paeth_prediction_avx2(uint8_t *dst, const uint8_t *src,
;                                       const uint8_t *top, int w, int bpp);
;------------------------------------------------------------------------------

INIT_YMM avx2
cglobal png_sub_paeth_prediction, 5, 7, 7, dst, src, top, w, bpp, t0, t1
    movsxd              wq, wd
    movsxd            bppq, bppd
    neg               bppq
    cmp                 wq, 16
    jl .tail
.loop16:
    vpmovzxbw           m0, [srcq + bppq]   ; a
    vpmovzxbw           m1, [topq]          ; b
    vpmovzxbw           m2, [topq + bppq]   ; c
    vpsubw              m3, m1, m2          ; b - c
    vpsubw              m4, m0, m2          ; a - c
    vpaddw              m5, m3, m4          ; a + b - 2c
    vpabsw              m3, m3              ; pa
    vpabsw              m4, m4              ; pb
    vpabsw              m5, m5              ; pc
    vpminsw             m6, m4, m5          ; min(pb, pc)
    vpcmpgtw            m3, m3, m6          ; pa > min(pb, pc)
    vpcmpgtw            m4, m4, m5          ; pb > pc
    vpblendvb           m1, m1, m2, m4      ; (pb > pc) ? c : b
    vpblendvb           m0, m0, m1, m3      ; (pa > min) ? bc : a
    vextracti128       xm1, m0, 1
    vpackuswb          xm0, xm0, xm1
    vmovdqu            xm2, [srcq]
    vpsubb             xm2, xm2, xm0
    vmovdqu         [dstq], xm2
    add               srcq, 16
    add               topq, 16
    add               dstq, 16
    sub                 wq, 16
    cmp                 wq, 16
    jge .loop16
.tail:
    test                wq, wq
    jle .done
.loop_s:
    movzx              t0d, byte [srcq + bppq]
    vmovd              xm0, t0d
    movzx              t0d, byte [topq]
    vmovd              xm1, t0d
    movzx              t0d, byte [topq + bppq]
    vmovd              xm2, t0d
    vpsubw             xm3, xm1, xm2
    vpsubw             xm4, xm0, xm2
    vpaddw             xm5, xm3, xm4
    vpabsw             xm3, xm3
    vpabsw             xm4, xm4
    vpabsw             xm5, xm5
    vpminsw            xm6, xm4, xm5
    vpcmpgtw           xm3, xm3, xm6
    vpcmpgtw           xm4, xm4, xm5
    vpblendvb          xm1, xm1, xm2, xm4
    vpblendvb          xm0, xm0, xm1, xm3
    vmovd              t0d, xm0
    mov                t1b, [srcq]
    sub                t1b, t0b
    mov             [dstq], t1b
    inc               srcq
    inc               topq
    inc               dstq
    dec                 wq
    jnz .loop_s
.done:
    RET

;------------------------------------------------------------------------------
; int ff_png_filter_cost_avx2(const uint8_t *buf, int len);
; Exact sum of abs((int8_t)buf[i]) for i = 0 .. len-1
;------------------------------------------------------------------------------

INIT_YMM avx2
cglobal png_filter_cost, 2, 4, 5, buf, len, t0, t1
    movsxd            lenq, lend
    vpxor               m0, m0, m0
    vpxor               m1, m1, m1
    vpxor               m2, m2, m2
    cmp               lenq, 64
    jl .check32
.loop64:
    vpabsb              m3, [bufq     ]
    vpabsb              m4, [bufq + 32]
    vpsadbw             m3, m3, m0
    vpsadbw             m4, m4, m0
    vpaddq              m1, m1, m3
    vpaddq              m2, m2, m4
    add               bufq, 64
    sub               lenq, 64
    cmp               lenq, 64
    jge .loop64
.check32:
    cmp               lenq, 32
    jl .reduce
    vpabsb              m3, [bufq]
    vpsadbw             m3, m3, m0
    vpaddq              m1, m1, m3
    add               bufq, 32
    sub               lenq, 32
.reduce:
    vpaddq              m1, m1, m2
    vextracti128       xm2, m1, 1
    vpaddq             xm1, xm1, xm2
    vpsrldq            xm2, xm1, 8
    vpaddq             xm1, xm1, xm2
    vmovd              eax, xm1
    test              lenq, lenq
    jle .done
.scalar:
    movsx              t0d, byte [bufq]
    mov                t1d, t0d
    sar                t1d, 31
    xor                t0d, t1d
    sub                t0d, t1d
    add                eax, t0d
    inc               bufq
    dec               lenq
    jnz .scalar
.done:
    RET

%endif
