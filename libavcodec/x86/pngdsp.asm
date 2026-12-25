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

SECTION_RODATA 64

%if ARCH_X86_64 && HAVE_AVX512_EXTERNAL
pq_png_tail_mask:
%assign _pmi 0
%rep 64
    dq (1 << _pmi) - 1
%assign _pmi _pmi+1
%endrep
%endif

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
; 64B/iter 2x unrolled + 32B + 16B XMM + scalar tail.
;------------------------------------------------------------------------------

INIT_YMM avx2
cglobal png_sub_avg_prediction, 5, 7, 10, dst, src, top, w, bpp, t0, t1
    movsxd              wq, wd
    movsxd            bppq, bppd
    neg               bppq
    vmovdqa             m9, [pb_1]
    cmp                 wq, 64
    jl .check32
.loop64:
    vmovdqu             m0, [srcq + bppq     ]
    vmovdqu             m4, [srcq + bppq + 32]
    vmovdqu             m1, [topq            ]
    vmovdqu             m5, [topq + 32       ]
    vpxor               m2, m0, m1
    vpxor               m6, m4, m5
    vpavgb              m3, m0, m1
    vpavgb              m7, m4, m5
    vpand               m2, m2, m9
    vpand               m6, m6, m9
    vpsubb              m3, m3, m2
    vpsubb              m7, m7, m6
    vmovdqu             m0, [srcq            ]
    vmovdqu             m4, [srcq + 32       ]
    vpsubb              m0, m0, m3
    vpsubb              m4, m4, m7
    vmovdqu     [dstq     ], m0
    vmovdqu     [dstq + 32], m4
    add               srcq, 64
    add               topq, 64
    add               dstq, 64
    sub                 wq, 64
    cmp                 wq, 64
    jge .loop64
.check32:
    cmp                 wq, 32
    jl .check16
    vmovdqu             m0, [srcq + bppq]
    vmovdqu             m1, [topq]
    vpxor               m2, m0, m1
    vpavgb              m3, m0, m1
    vpand               m2, m2, m9
    vpsubb              m3, m3, m2
    vmovdqu             m0, [srcq]
    vpsubb              m0, m0, m3
    vmovdqu         [dstq], m0
    add               srcq, 32
    add               topq, 32
    add               dstq, 32
    sub                 wq, 32
.check16:
    cmp                 wq, 16
    jl .scalar
    vmovdqu            xm0, [srcq + bppq]
    vmovdqu            xm1, [topq]
    vpxor              xm2, xm0, xm1
    vpavgb             xm3, xm0, xm1
    vpand              xm2, xm2, xm9
    vpsubb             xm3, xm3, xm2
    vmovdqu            xm0, [srcq]
    vpsubb             xm0, xm0, xm3
    vmovdqu         [dstq], xm0
    add               srcq, 16
    add               topq, 16
    add               dstq, 16
    sub                 wq, 16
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
; 32B/iter 8-bit pa/pb + saturated-uint8 pc + 16B XMM + branchless GPR tail.
;------------------------------------------------------------------------------

%macro SUB_PAETH_8BIT_AVX2 1 ; prefix (m or xm)
    vpmaxub            %1 %+ 3, %1 %+ 1, %1 %+ 2      ; max(b, c)
    vpminub            %1 %+ 4, %1 %+ 1, %1 %+ 2      ; min(b, c)
    vpsubb             %1 %+ 3, %1 %+ 3, %1 %+ 4      ; pa = |b - c|
    vpmaxub            %1 %+ 4, %1 %+ 0, %1 %+ 2      ; max(a, c)
    vpminub            %1 %+ 5, %1 %+ 0, %1 %+ 2      ; min(a, c)
    vpsubb             %1 %+ 4, %1 %+ 4, %1 %+ 5      ; pb = |a - c|
    vpunpcklbw         %1 %+ 5, %1 %+ 0, %1 %+ 8      ; a_lo
    vpunpcklbw         %1 %+ 6, %1 %+ 1, %1 %+ 8      ; b_lo
    vpaddw             %1 %+ 5, %1 %+ 5, %1 %+ 6      ; a_lo + b_lo
    vpunpcklbw         %1 %+ 6, %1 %+ 2, %1 %+ 8      ; c_lo
    vpaddw             %1 %+ 6, %1 %+ 6, %1 %+ 6      ; 2*c_lo
    vpsubw             %1 %+ 5, %1 %+ 5, %1 %+ 6
    vpabsw             %1 %+ 5, %1 %+ 5             ; pc_lo
    vpunpckhbw         %1 %+ 6, %1 %+ 0, %1 %+ 8      ; a_hi
    vpunpckhbw         %1 %+ 7, %1 %+ 1, %1 %+ 8      ; b_hi
    vpaddw             %1 %+ 6, %1 %+ 6, %1 %+ 7      ; a_hi + b_hi
    vpunpckhbw         %1 %+ 7, %1 %+ 2, %1 %+ 8      ; c_hi
    vpaddw             %1 %+ 7, %1 %+ 7, %1 %+ 7      ; 2*c_hi
    vpsubw             %1 %+ 6, %1 %+ 6, %1 %+ 7
    vpabsw             %1 %+ 6, %1 %+ 6             ; pc_hi
    vpackuswb          %1 %+ 5, %1 %+ 5, %1 %+ 6      ; sat8(pc) in exact byte order!
    vpminub            %1 %+ 6, %1 %+ 3, %1 %+ 4      ; min(pa, pb)
    vpcmpeqb           %1 %+ 3, %1 %+ 3, %1 %+ 6      ; pa <= pb
    vpblendvb          %1 %+ 0, %1 %+ 1, %1 %+ 0, %1 %+ 3 ; ab = (pa <= pb) ? a : b
    vpminub            %1 %+ 7, %1 %+ 6, %1 %+ 5      ; min(pa, pb, pc)
    vpcmpeqb           %1 %+ 6, %1 %+ 6, %1 %+ 7      ; min(pa, pb) <= pc
    vpblendvb          %1 %+ 0, %1 %+ 2, %1 %+ 0, %1 %+ 6 ; p = (min <= pc) ? ab : c
%endmacro

INIT_YMM avx2
cglobal png_sub_paeth_prediction, 5, 12, 9, dst, src, top, w, bpp, t0, t1, t2, t3, t4, t5, t6
    movsxd              wq, wd
    movsxd            bppq, bppd
    neg               bppq
    vpxor               m8, m8, m8
    cmp                 wq, 32
    jl .check16
.loop32:
    vmovdqu             m0, [srcq + bppq]       ; a
    vmovdqu             m1, [topq]              ; b
    vmovdqu             m2, [topq + bppq]       ; c
    SUB_PAETH_8BIT_AVX2 m
    vmovdqu             m1, [srcq]
    vpsubb              m1, m1, m0
    vmovdqu         [dstq], m1
    add               srcq, 32
    add               topq, 32
    add               dstq, 32
    sub                 wq, 32
    cmp                 wq, 32
    jge .loop32
.check16:
    cmp                 wq, 16
    jl .tail
    vmovdqu            xm0, [srcq + bppq]
    vmovdqu            xm1, [topq]
    vmovdqu            xm2, [topq + bppq]
    SUB_PAETH_8BIT_AVX2 xm
    vmovdqu            xm1, [srcq]
    vpsubb             xm1, xm1, xm0
    vmovdqu         [dstq], xm1
    add               srcq, 16
    add               topq, 16
    add               dstq, 16
    sub                 wq, 16
.tail:
    test                wq, wq
    jle .done
.loop_s:
    movzx              t0d, byte [srcq + bppq]  ; a
    movzx              t1d, byte [topq]         ; b
    movzx              t2d, byte [topq + bppq]  ; c
    mov                t3d, t1d
    sub                t3d, t2d                 ; b - c
    mov                t4d, t0d
    sub                t4d, t2d                 ; a - c
    lea                t5d, [t3d + t4d]         ; a + b - 2c
    mov                t6d, t3d
    neg                t3d
    cmovl              t3d, t6d                 ; pa
    mov                t6d, t4d
    neg                t4d
    cmovl              t4d, t6d                 ; pb
    mov                t6d, t5d
    neg                t5d
    cmovl              t5d, t6d                 ; pc
    mov                t6d, t2d                 ; c
    cmp                t4d, t5d
    cmovle             t6d, t1d                 ; (pb <= pc) ? b : c
    cmp                t5d, t4d
    cmovl              t4d, t5d                 ; min(pb, pc)
    cmp                t3d, t4d
    cmovle             t6d, t0d                 ; (pa <= min) ? a : bc
    mov                t0b, [srcq]
    sub                t0b, t6b
    mov             [dstq], t0b
    inc               srcq
    inc               topq
    inc               dstq
    dec                 wq
    jnz .loop_s
.done:
    RET

;------------------------------------------------------------------------------
; int ff_png_filter_cost_avx2(const uint8_t *buf, int len);
; 128B/iter 4x unrolled + 32B + 16B XMM + scalar tail (zero Win64 XMM spills).
;------------------------------------------------------------------------------

INIT_YMM avx2
cglobal png_filter_cost, 2, 4, 6, buf, len, t0, t1
    movsxd            lenq, lend
    vpxor               m0, m0, m0
    vpxor               m1, m1, m1
    vpxor               m2, m2, m2
    cmp               lenq, 128
    jl .check32
.loop128:
    vpabsb              m3, [bufq     ]
    vpabsb              m4, [bufq + 32]
    vpabsb              m5, [bufq + 64]
    vpsadbw             m3, m3, m0
    vpsadbw             m4, m4, m0
    vpsadbw             m5, m5, m0
    vpaddq              m1, m1, m3
    vpaddq              m2, m2, m4
    vpaddq              m1, m1, m5
    vpabsb              m3, [bufq + 96]
    vpsadbw             m3, m3, m0
    vpaddq              m2, m2, m3
    add               bufq, 128
    sub               lenq, 128
    cmp               lenq, 128
    jge .loop128
.check32:
    cmp               lenq, 32
    jl .fold_ymm
.loop32:
    vpabsb              m3, [bufq]
    vpsadbw             m3, m3, m0
    vpaddq              m1, m1, m3
    add               bufq, 32
    sub               lenq, 32
    cmp               lenq, 32
    jge .loop32
.fold_ymm:
    vpaddq              m1, m1, m2
    vextracti128       xm2, m1, 1
    vpaddq             xm1, xm1, xm2
    cmp               lenq, 16
    jl .reduce
    vpabsb             xm3, [bufq]
    vpsadbw            xm3, xm3, xm0
    vpaddq             xm1, xm1, xm3
    add               bufq, 16
    sub               lenq, 16
.reduce:
    vpsrldq            xm2, xm1, 8
    vpaddq             xm1, xm1, xm2
    vmovd              eax, xm1
    test              lenq, lenq
    jle .done
.scalar:
    movsx              t0d, byte [bufq]
    mov                t1d, t0d
    neg                t0d
    cmovl              t0d, t1d
    add                eax, t0d
    inc               bufq
    dec               lenq
    jnz .scalar
.done:
    RET

;------------------------------------------------------------------------------
; void ff_png_eval_mixed_costs_avx2(const uint8_t *src, const uint8_t *top,
;                                   int w, int bpp, int costs[5]);
; Single-pass 32B/iter fused evaluator for all 5 PNG filters (zero temp stores).
;------------------------------------------------------------------------------

%macro EVAL_MIXED_PROLOGUE_X86 0
    mov     dword [costsq +  0], 0
    mov     dword [costsq +  4], 1
    mov     dword [costsq +  8], 2
    mov     dword [costsq + 12], 3
    mov     dword [costsq + 16], 4
    movsxd              wq, wd
    movsxd            bppq, bppd
    test                wq, wq
    jle .done
    mov                t0q, bppq
    cmp                 wq, bppq
    cmovl              t0q, wq                  ; first = min(w, bpp)
    sub                 wq, t0q
    mov              nbppq, bppq
    neg              nbppq
    test               t0q, t0q
    jle .simd_start
.first_loop:
    movsx              t1d, byte [srcq]
    mov                t2d, t1d
    neg                t1d
    cmovl              t1d, t2d                 ; abs((int8_t)s)
    add     [costsq +  0], t1d
    add     [costsq +  4], t1d
    movzx              t1d, byte [srcq]
    movzx              t2d, byte [topq]
    mov                t3d, t1d
    sub                t3d, t2d
    movsx              t3d, t3b
    mov                t4d, t3d
    neg                t3d
    cmovl              t3d, t4d                 ; abs((int8_t)(s - t))
    add     [costsq +  8], t3d
    add     [costsq + 16], t3d
    shr                t2d, 1
    sub                t1d, t2d
    movsx              t1d, t1b
    mov                t4d, t1d
    neg                t1d
    cmovl              t1d, t4d                 ; abs((int8_t)(s - (t>>1)))
    add     [costsq + 12], t1d
    inc               srcq
    inc               topq
    dec                t0q
    jnz .first_loop
.simd_start:
%endmacro

%macro EVAL_MIXED_CORE_AVX2 1 ; prefix (m or xm)
    ; Inputs: %1+0=s, %1+1=a, %1+2=b, %1+3=c, %1+14=pb_1, %1+15=zero
    ; Accs:   %1+9..%1+13 (NONE, SUB, UP, AVG, PAETH)
    ; NONE
    vpabsb             %1 %+ 4, %1 %+ 0
    vpsadbw            %1 %+ 4, %1 %+ 4, %1 %+ 15
    vpaddq             %1 %+ 9, %1 %+ 9, %1 %+ 4
    ; SUB
    vpsubb             %1 %+ 4, %1 %+ 0, %1 %+ 1
    vpabsb             %1 %+ 4, %1 %+ 4
    vpsadbw            %1 %+ 4, %1 %+ 4, %1 %+ 15
    vpaddq            %1 %+ 10, %1 %+ 10, %1 %+ 4
    ; UP
    vpsubb             %1 %+ 4, %1 %+ 0, %1 %+ 2
    vpabsb             %1 %+ 4, %1 %+ 4
    vpsadbw            %1 %+ 4, %1 %+ 4, %1 %+ 15
    vpaddq            %1 %+ 11, %1 %+ 11, %1 %+ 4
    ; AVG
    vpxor              %1 %+ 4, %1 %+ 1, %1 %+ 2
    vpavgb             %1 %+ 5, %1 %+ 1, %1 %+ 2
    vpand              %1 %+ 4, %1 %+ 4, %1 %+ 14
    vpsubb             %1 %+ 5, %1 %+ 5, %1 %+ 4
    vpsubb             %1 %+ 4, %1 %+ 0, %1 %+ 5
    vpabsb             %1 %+ 4, %1 %+ 4
    vpsadbw            %1 %+ 4, %1 %+ 4, %1 %+ 15
    vpaddq            %1 %+ 12, %1 %+ 12, %1 %+ 4
    ; PAETH (8-bit pa/pb + sat8 pc)
    vpmaxub            %1 %+ 4, %1 %+ 2, %1 %+ 3
    vpminub            %1 %+ 6, %1 %+ 2, %1 %+ 3
    vpsubb             %1 %+ 4, %1 %+ 4, %1 %+ 6      ; pa
    vpmaxub            %1 %+ 5, %1 %+ 1, %1 %+ 3
    vpminub            %1 %+ 6, %1 %+ 1, %1 %+ 3
    vpsubb             %1 %+ 5, %1 %+ 5, %1 %+ 6      ; pb
    vpunpcklbw         %1 %+ 6, %1 %+ 1, %1 %+ 15
    vpunpcklbw         %1 %+ 7, %1 %+ 2, %1 %+ 15
    vpaddw             %1 %+ 6, %1 %+ 6, %1 %+ 7
    vpunpcklbw         %1 %+ 7, %1 %+ 3, %1 %+ 15
    vpaddw             %1 %+ 7, %1 %+ 7, %1 %+ 7
    vpsubw             %1 %+ 6, %1 %+ 6, %1 %+ 7
    vpabsw             %1 %+ 6, %1 %+ 6             ; pc_lo
    vpunpckhbw         %1 %+ 7, %1 %+ 1, %1 %+ 15
    vpunpckhbw         %1 %+ 8, %1 %+ 2, %1 %+ 15
    vpaddw             %1 %+ 7, %1 %+ 7, %1 %+ 8
    vpunpckhbw         %1 %+ 8, %1 %+ 3, %1 %+ 15
    vpaddw             %1 %+ 8, %1 %+ 8, %1 %+ 8
    vpsubw             %1 %+ 7, %1 %+ 7, %1 %+ 8
    vpabsw             %1 %+ 7, %1 %+ 7             ; pc_hi
    vpackuswb          %1 %+ 6, %1 %+ 6, %1 %+ 7      ; sat8(pc)
    vpminub            %1 %+ 7, %1 %+ 4, %1 %+ 5      ; min(pa, pb)
    vpcmpeqb           %1 %+ 4, %1 %+ 4, %1 %+ 7      ; pa <= pb
    vpblendvb          %1 %+ 1, %1 %+ 2, %1 %+ 1, %1 %+ 4 ; ab
    vpminub            %1 %+ 8, %1 %+ 7, %1 %+ 6      ; min(pa, pb, pc)
    vpcmpeqb           %1 %+ 7, %1 %+ 7, %1 %+ 8      ; min <= pc
    vpblendvb          %1 %+ 3, %1 %+ 3, %1 %+ 1, %1 %+ 7 ; p
    vpsubb             %1 %+ 0, %1 %+ 0, %1 %+ 3
    vpabsb             %1 %+ 0, %1 %+ 0
    vpsadbw            %1 %+ 0, %1 %+ 0, %1 %+ 15
    vpaddq            %1 %+ 13, %1 %+ 13, %1 %+ 0
%endmacro

INIT_YMM avx2
cglobal png_eval_mixed_costs, 5, 13, 16, src, top, w, bpp, costs, nbpp, t0, t1, t2, t3, t4, t5, t6
    EVAL_MIXED_PROLOGUE_X86
    vpxor              m15, m15, m15
    vmovdqa            m14, [pb_1]
    vpxor               m9,  m9,  m9
    vpxor              m10, m10, m10
    vpxor              m11, m11, m11
    vpxor              m12, m12, m12
    vpxor              m13, m13, m13
    cmp                 wq, 32
    jl .fold_ymm
.loop32:
    vmovdqu             m0, [srcq        ]      ; s
    vmovdqu             m1, [srcq + nbppq]      ; a
    vmovdqu             m2, [topq        ]      ; b
    vmovdqu             m3, [topq + nbppq]      ; c
    EVAL_MIXED_CORE_AVX2 m
    add               srcq, 32
    add               topq, 32
    sub                 wq, 32
    cmp                 wq, 32
    jge .loop32
.fold_ymm:
    vextracti128       xm0,  m9, 1
    vextracti128       xm1, m10, 1
    vextracti128       xm2, m11, 1
    vextracti128       xm3, m12, 1
    vextracti128       xm4, m13, 1
    vpaddq             xm9, xm9, xm0
    vpaddq            xm10, xm10, xm1
    vpaddq            xm11, xm11, xm2
    vpaddq            xm12, xm12, xm3
    vpaddq            xm13, xm13, xm4
    cmp                 wq, 16
    jl .reduce
    vmovdqu            xm0, [srcq        ]
    vmovdqu            xm1, [srcq + nbppq]
    vmovdqu            xm2, [topq        ]
    vmovdqu            xm3, [topq + nbppq]
    EVAL_MIXED_CORE_AVX2 xm
    add               srcq, 16
    add               topq, 16
    sub                 wq, 16
.reduce:
    vpsrldq            xm0,  xm9, 8
    vpsrldq            xm1, xm10, 8
    vpsrldq            xm2, xm11, 8
    vpsrldq            xm3, xm12, 8
    vpsrldq            xm4, xm13, 8
    vpaddq             xm9,  xm9, xm0
    vpaddq            xm10, xm10, xm1
    vpaddq            xm11, xm11, xm2
    vpaddq            xm12, xm12, xm3
    vpaddq            xm13, xm13, xm4
    vmovd              t0d,  xm9
    vmovd              t1d, xm10
    vmovd              t2d, xm11
    vmovd              t3d, xm12
    vmovd              t4d, xm13
    add     [costsq +  0], t0d
    add     [costsq +  4], t1d
    add     [costsq +  8], t2d
    add     [costsq + 12], t3d
    add     [costsq + 16], t4d
    test                wq, wq
    jle .done
.scalar_loop:
    movzx              t0d, byte [srcq        ] ; s
    movzx              t1d, byte [srcq + nbppq] ; a
    movzx              t2d, byte [topq        ] ; b
    movzx              t3d, byte [topq + nbppq] ; c
    ; NONE
    movsx              t4d, t0b
    mov                t5d, t4d
    neg                t4d
    cmovl              t4d, t5d
    add     [costsq +  0], t4d
    ; SUB
    mov                t4d, t0d
    sub                t4d, t1d
    movsx              t4d, t4b
    mov                t5d, t4d
    neg                t4d
    cmovl              t4d, t5d
    add     [costsq +  4], t4d
    ; UP
    mov                t4d, t0d
    sub                t4d, t2d
    movsx              t4d, t4b
    mov                t5d, t4d
    neg                t4d
    cmovl              t4d, t5d
    add     [costsq +  8], t4d
    ; AVG
    lea                t4d, [t1d + t2d]
    shr                t4d, 1
    mov                t5d, t0d
    sub                t5d, t4d
    movsx              t5d, t5b
    mov                t4d, t5d
    neg                t5d
    cmovl              t5d, t4d
    add     [costsq + 12], t5d
    ; PAETH
    mov                t4d, t2d
    sub                t4d, t3d                 ; b - c
    mov                t5d, t1d
    sub                t5d, t3d                 ; a - c
    lea                t6d, [t4d + t5d]         ; a + b - 2c
    mov               bppd, t4d
    neg                t4d
    cmovl              t4d, bppd                ; pa
    mov               bppd, t5d
    neg                t5d
    cmovl              t5d, bppd                ; pb
    mov               bppd, t6d
    neg                t6d
    cmovl              t6d, bppd                ; pc
    mov               bppd, t3d
    cmp                t5d, t6d
    cmovle            bppd, t2d                 ; (pb <= pc) ? b : c
    cmp                t6d, t5d
    cmovl              t5d, t6d                 ; min(pb, pc)
    cmp                t4d, t5d
    cmovle            bppd, t1d                 ; p
    sub                t0d, bppd
    movsx              t0d, t0b
    mov                t4d, t0d
    neg                t0d
    cmovl              t0d, t4d
    add     [costsq + 16], t0d
    inc               srcq
    inc               topq
    dec                 wq
    jnz .scalar_loop
.done:
    RET

%if HAVE_AVX512_EXTERNAL
;------------------------------------------------------------------------------
; void ff_png_sub_avg_prediction_avx512(uint8_t *dst, const uint8_t *src,
;                                       const uint8_t *top, int w, int bpp);
; 128B/iter 2x ZMM + 64B ZMM + masked 1..63B tail.
;------------------------------------------------------------------------------

INIT_ZMM avx512
cglobal png_sub_avg_prediction, 5, 6, 10, dst, src, top, w, bpp, t0
    movsxd              wq, wd
    movsxd            bppq, bppd
    neg               bppq
    vpbroadcastb        m9, [pb_1]
    cmp                 wq, 128
    jl .check64
.loop128:
    vmovdqu8            m0, [srcq + bppq     ]
    vmovdqu8            m4, [srcq + bppq + 64]
    vmovdqu8            m1, [topq            ]
    vmovdqu8            m5, [topq + 64       ]
    vpxord              m2, m0, m1
    vpxord              m6, m4, m5
    vpavgb              m3, m0, m1
    vpavgb              m7, m4, m5
    vpandd              m2, m2, m9
    vpandd              m6, m6, m9
    vpsubb              m3, m3, m2
    vpsubb              m7, m7, m6
    vmovdqu8            m0, [srcq            ]
    vmovdqu8            m4, [srcq + 64       ]
    vpsubb              m0, m0, m3
    vpsubb              m4, m4, m7
    vmovdqu8    [dstq     ], m0
    vmovdqu8    [dstq + 64], m4
    add               srcq, 128
    add               topq, 128
    add               dstq, 128
    sub                 wq, 128
    cmp                 wq, 128
    jge .loop128
.check64:
    cmp                 wq, 64
    jl .tail
    vmovdqu8            m0, [srcq + bppq]
    vmovdqu8            m1, [topq]
    vpxord              m2, m0, m1
    vpavgb              m3, m0, m1
    vpandd              m2, m2, m9
    vpsubb              m3, m3, m2
    vmovdqu8            m0, [srcq]
    vpsubb              m0, m0, m3
    vmovdqu8        [dstq], m0
    add               srcq, 64
    add               topq, 64
    add               dstq, 64
    sub                 wq, 64
.tail:
    test                wq, wq
    jle .done
    lea                t0q, [pq_png_tail_mask]
    kmovq               k1, [t0q + wq*8]
    vmovdqu8      m0{k1}{z}, [srcq + bppq]
    vmovdqu8      m1{k1}{z}, [topq]
    vpxord              m2, m0, m1
    vpavgb              m3, m0, m1
    vpandd              m2, m2, m9
    vpsubb              m3, m3, m2
    vmovdqu8      m0{k1}{z}, [srcq]
    vpsubb              m0, m0, m3
    vmovdqu8    [dstq]{k1}, m0
.done:
    RET

;------------------------------------------------------------------------------
; void ff_png_sub_paeth_prediction_avx512(uint8_t *dst, const uint8_t *src,
;                                         const uint8_t *top, int w, int bpp);
; 64B/iter ZMM with vpcmpub/vpblendmb + masked 1..63B tail.
;------------------------------------------------------------------------------

%macro SUB_PAETH_8BIT_AVX512 0
    ; m0=a, m1=b, m2=c, m8=zero -> result predictor in m0
    vpmaxub             m3, m1, m2              ; max(b, c)
    vpminub             m4, m1, m2              ; min(b, c)
    vpsubb              m3, m3, m4              ; pa = |b - c|
    vpmaxub             m4, m0, m2              ; max(a, c)
    vpminub             m5, m0, m2              ; min(a, c)
    vpsubb              m4, m4, m5              ; pb = |a - c|
    vpunpcklbw          m5, m0, m8
    vpunpcklbw          m6, m1, m8
    vpaddw              m5, m5, m6
    vpunpcklbw          m6, m2, m8
    vpaddw              m6, m6, m6
    vpsubw              m5, m5, m6
    vpabsw              m5, m5                  ; pc_lo
    vpunpckhbw          m6, m0, m8
    vpunpckhbw          m7, m1, m8
    vpaddw              m6, m6, m7
    vpunpckhbw          m7, m2, m8
    vpaddw              m7, m7, m7
    vpsubw              m6, m6, m7
    vpabsw              m6, m6                  ; pc_hi
    vpackuswb           m5, m5, m6              ; sat8(pc)
    vpcmpub             k1, m3, m4, 2           ; pa <= pb
    vpminub             m6, m3, m4              ; min(pa, pb)
    vpblendmb       m0{k1}, m1, m0              ; ab = (pa <= pb) ? a : b
    vpcmpub             k2, m6, m5, 2           ; min(pa, pb) <= pc
    vpblendmb       m0{k2}, m2, m0              ; p = (min <= pc) ? ab : c
%endmacro

INIT_ZMM avx512
cglobal png_sub_paeth_prediction, 5, 6, 9, dst, src, top, w, bpp, t0
    movsxd              wq, wd
    movsxd            bppq, bppd
    neg               bppq
    vpxord              m8, m8, m8
    cmp                 wq, 64
    jl .tail
.loop64:
    vmovdqu8            m0, [srcq + bppq]       ; a
    vmovdqu8            m1, [topq]              ; b
    vmovdqu8            m2, [topq + bppq]       ; c
    SUB_PAETH_8BIT_AVX512
    vmovdqu8            m1, [srcq]
    vpsubb              m1, m1, m0
    vmovdqu8        [dstq], m1
    add               srcq, 64
    add               topq, 64
    add               dstq, 64
    sub                 wq, 64
    cmp                 wq, 64
    jge .loop64
.tail:
    test                wq, wq
    jle .done
    lea                t0q, [pq_png_tail_mask]
    kmovq               k3, [t0q + wq*8]
    vmovdqu8      m0{k3}{z}, [srcq + bppq]
    vmovdqu8      m1{k3}{z}, [topq]
    vmovdqu8      m2{k3}{z}, [topq + bppq]
    SUB_PAETH_8BIT_AVX512
    vmovdqu8      m1{k3}{z}, [srcq]
    vpsubb              m1, m1, m0
    vmovdqu8    [dstq]{k3}, m1
.done:
    RET

;------------------------------------------------------------------------------
; int ff_png_filter_cost_avx512(const uint8_t *buf, int len);
; 256B/iter 4x ZMM + 64B ZMM + masked 1..63B tail.
;------------------------------------------------------------------------------

INIT_ZMM avx512
cglobal png_filter_cost, 2, 3, 6, buf, len, t0
    movsxd            lenq, lend
    vpxord              m0, m0, m0
    vpxord              m1, m1, m1
    vpxord              m2, m2, m2
    cmp               lenq, 256
    jl .check64
.loop256:
    vpabsb              m3, [bufq      ]
    vpabsb              m4, [bufq +  64]
    vpabsb              m5, [bufq + 128]
    vpsadbw             m3, m3, m0
    vpsadbw             m4, m4, m0
    vpsadbw             m5, m5, m0
    vpaddq              m1, m1, m3
    vpaddq              m2, m2, m4
    vpaddq              m1, m1, m5
    vpabsb              m3, [bufq + 192]
    vpsadbw             m3, m3, m0
    vpaddq              m2, m2, m3
    add               bufq, 256
    sub               lenq, 256
    cmp               lenq, 256
    jge .loop256
.check64:
    cmp               lenq, 64
    jl .tail
.loop64:
    vpabsb              m3, [bufq]
    vpsadbw             m3, m3, m0
    vpaddq              m1, m1, m3
    add               bufq, 64
    sub               lenq, 64
    cmp               lenq, 64
    jge .loop64
.tail:
    test              lenq, lenq
    jle .reduce
    lea                t0q, [pq_png_tail_mask]
    kmovq               k1, [t0q + lenq*8]
    vmovdqu8      m3{k1}{z}, [bufq]
    vpabsb              m3, m3
    vpsadbw             m3, m3, m0
    vpaddq              m1, m1, m3
.reduce:
    vpaddq              m1, m1, m2
    vextracti64x4      ym2, m1, 1
    vpaddq             ym1, ym1, ym2
    vextracti128       xm2, ym1, 1
    vpaddq             xm1, xm1, xm2
    vpsrldq            xm2, xm1, 8
    vpaddq             xm1, xm1, xm2
    vmovd              eax, xm1
    RET

;------------------------------------------------------------------------------
; void ff_png_eval_mixed_costs_avx512(const uint8_t *src, const uint8_t *top,
;                                     int w, int bpp, int costs[5]);
; Single-pass 64B/iter ZMM fused evaluator + zero-scalar masked tail!
;------------------------------------------------------------------------------

%macro EVAL_MIXED_CORE_AVX512 0
    ; m0=s, m1=a, m2=b, m3=c, m14=pb_1, m15=zero, m9..m13=acc0..acc4
    vpabsb              m4, m0
    vpsadbw             m4, m4, m15
    vpaddq              m9, m9, m4              ; NONE
    vpsubb              m4, m0, m1
    vpabsb              m4, m4
    vpsadbw             m4, m4, m15
    vpaddq             m10, m10, m4             ; SUB
    vpsubb              m4, m0, m2
    vpabsb              m4, m4
    vpsadbw             m4, m4, m15
    vpaddq             m11, m11, m4             ; UP
    vpxord              m4, m1, m2
    vpavgb              m5, m1, m2
    vpandd              m4, m4, m14
    vpsubb              m5, m5, m4
    vpsubb              m4, m0, m5
    vpabsb              m4, m4
    vpsadbw             m4, m4, m15
    vpaddq             m12, m12, m4             ; AVG
    ; PAETH
    vpmaxub             m4, m2, m3
    vpminub             m6, m2, m3
    vpsubb              m4, m4, m6              ; pa
    vpmaxub             m5, m1, m3
    vpminub             m6, m1, m3
    vpsubb              m5, m5, m6              ; pb
    vpunpcklbw          m6, m1, m15
    vpunpcklbw          m7, m2, m15
    vpaddw              m6, m6, m7
    vpunpcklbw          m7, m3, m15
    vpaddw              m7, m7, m7
    vpsubw              m6, m6, m7
    vpabsw              m6, m6                  ; pc_lo
    vpunpckhbw          m7, m1, m15
    vpunpckhbw          m8, m2, m15
    vpaddw              m7, m7, m8
    vpunpckhbw          m8, m3, m15
    vpaddw              m8, m8, m8
    vpsubw              m7, m7, m8
    vpabsw              m7, m7                  ; pc_hi
    vpackuswb           m6, m6, m7              ; sat8(pc)
    vpcmpub             k1, m4, m5, 2           ; pa <= pb
    vpminub             m7, m4, m5              ; min(pa, pb)
    vpblendmb       m1{k1}, m2, m1              ; ab
    vpcmpub             k2, m7, m6, 2           ; min <= pc
    vpblendmb       m3{k2}, m3, m1              ; p
    vpsubb              m0, m0, m3
    vpabsb              m0, m0
    vpsadbw             m0, m0, m15
    vpaddq             m13, m13, m0             ; PAETH
%endmacro

INIT_ZMM avx512
cglobal png_eval_mixed_costs, 5, 11, 16, src, top, w, bpp, costs, nbpp, t0, t1, t2, t3, t4
    EVAL_MIXED_PROLOGUE_X86
    vpxord             m15, m15, m15
    vpbroadcastb       m14, [pb_1]
    vpxord              m9,  m9,  m9
    vpxord             m10, m10, m10
    vpxord             m11, m11, m11
    vpxord             m12, m12, m12
    vpxord             m13, m13, m13
    cmp                 wq, 64
    jl .tail
.loop64:
    vmovdqu8            m0, [srcq        ]
    vmovdqu8            m1, [srcq + nbppq]
    vmovdqu8            m2, [topq        ]
    vmovdqu8            m3, [topq + nbppq]
    EVAL_MIXED_CORE_AVX512
    add               srcq, 64
    add               topq, 64
    sub                 wq, 64
    cmp                 wq, 64
    jge .loop64
.tail:
    test                wq, wq
    jle .reduce
    lea                t0q, [pq_png_tail_mask]
    kmovq               k3, [t0q + wq*8]
    vmovdqu8      m0{k3}{z}, [srcq        ]
    vmovdqu8      m1{k3}{z}, [srcq + nbppq]
    vmovdqu8      m2{k3}{z}, [topq        ]
    vmovdqu8      m3{k3}{z}, [topq + nbppq]
    EVAL_MIXED_CORE_AVX512
.reduce:
    vextracti64x4      ym0,  m9, 1
    vextracti64x4      ym1, m10, 1
    vextracti64x4      ym2, m11, 1
    vextracti64x4      ym3, m12, 1
    vextracti64x4      ym4, m13, 1
    vpaddq             ym9,  ym9, ym0
    vpaddq            ym10, ym10, ym1
    vpaddq            ym11, ym11, ym2
    vpaddq            ym12, ym12, ym3
    vpaddq            ym13, ym13, ym4
    vextracti128       xm0,  ym9, 1
    vextracti128       xm1, ym10, 1
    vextracti128       xm2, ym11, 1
    vextracti128       xm3, ym12, 1
    vextracti128       xm4, ym13, 1
    vpaddq             xm9,  xm9, xm0
    vpaddq            xm10, xm10, xm1
    vpaddq            xm11, xm11, xm2
    vpaddq            xm12, xm12, xm3
    vpaddq            xm13, xm13, xm4
    vpsrldq            xm0,  xm9, 8
    vpsrldq            xm1, xm10, 8
    vpsrldq            xm2, xm11, 8
    vpsrldq            xm3, xm12, 8
    vpsrldq            xm4, xm13, 8
    vpaddq             xm9,  xm9, xm0
    vpaddq            xm10, xm10, xm1
    vpaddq            xm11, xm11, xm2
    vpaddq            xm12, xm12, xm3
    vpaddq            xm13, xm13, xm4
    vmovd              t0d,  xm9
    vmovd              t1d, xm10
    vmovd              t2d, xm11
    vmovd              t3d, xm12
    vmovd              t4d, xm13
    add     [costsq +  0], t0d
    add     [costsq +  4], t1d
    add     [costsq +  8], t2d
    add     [costsq + 12], t3d
    add     [costsq + 16], t4d
.done:
    RET
%endif

%endif
