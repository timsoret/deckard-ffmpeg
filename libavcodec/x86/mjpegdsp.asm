;******************************************************************************
;* x86 AVX2 / AVX-512 SIMD optimizations for MJPEG / Lossless JPEG DSP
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

; 64-byte aligned tables
ALIGN 64
pq_nz_mask:
    dq 0x0000000000000000, 0x0000000000000002, 0x0000000000000006, 0x000000000000000e
    dq 0x000000000000001e, 0x000000000000003e, 0x000000000000007e, 0x00000000000000fe
    dq 0x00000000000001fe, 0x00000000000003fe, 0x00000000000007fe, 0x0000000000000ffe
    dq 0x0000000000001ffe, 0x0000000000003ffe, 0x0000000000007ffe, 0x000000000000fffe
    dq 0x000000000001fffe, 0x000000000003fffe, 0x000000000007fffe, 0x00000000000ffffe
    dq 0x00000000001ffffe, 0x00000000003ffffe, 0x00000000007ffffe, 0x0000000000fffffe
    dq 0x0000000001fffffe, 0x0000000003fffffe, 0x0000000007fffffe, 0x000000000ffffffe
    dq 0x000000001ffffffe, 0x000000003ffffffe, 0x000000007ffffffe, 0x00000000fffffffe
    dq 0x00000001fffffffe, 0x00000003fffffffe, 0x00000007fffffffe, 0x0000000ffffffffe
    dq 0x0000001ffffffffe, 0x0000003ffffffffe, 0x0000007ffffffffe, 0x000000fffffffffe
    dq 0x000001fffffffffe, 0x000003fffffffffe, 0x000007fffffffffe, 0x00000ffffffffffe
    dq 0x00001ffffffffffe, 0x00003ffffffffffe, 0x00007ffffffffffe, 0x0000fffffffffffe
    dq 0x0001fffffffffffe, 0x0003fffffffffffe, 0x0007fffffffffffe, 0x000ffffffffffffe
    dq 0x001ffffffffffffe, 0x003ffffffffffffe, 0x007ffffffffffffe, 0x00fffffffffffffe
    dq 0x01fffffffffffffe, 0x03fffffffffffffe, 0x07fffffffffffffe, 0x0ffffffffffffffe
    dq 0x1ffffffffffffffe, 0x3ffffffffffffffe, 0x7ffffffffffffffe, 0xfffffffffffffffe

%if HAVE_AVX512_EXTERNAL
pd_mask32:
    dd 0x00000000, 0x00000001, 0x00000003, 0x00000007
    dd 0x0000000f, 0x0000001f, 0x0000003f, 0x0000007f
    dd 0x000000ff, 0x000001ff, 0x000003ff, 0x000007ff
    dd 0x00000fff, 0x00001fff, 0x00003fff, 0x00007fff
    dd 0x0000ffff, 0x0001ffff, 0x0003ffff, 0x0007ffff
    dd 0x000fffff, 0x001fffff, 0x003fffff, 0x007fffff
    dd 0x00ffffff, 0x01ffffff, 0x03ffffff, 0x07ffffff
    dd 0x0fffffff, 0x1fffffff, 0x3fffffff, 0x7fffffff

; AVX-512BW vpermi2w index tables
pw_rct16_ycb:
    dw  0, 4, 8,12,16,20,24,28, 32,36,40,44,48,52,56,60
    dw  1, 5, 9,13,17,21,25,29, 33,37,41,45,49,53,57,61
pw_rct16_cra:
    dw  2, 6,10,14,18,22,26,30, 34,38,42,46,50,54,58,62
    dw  3, 7,11,15,19,23,27,31, 35,39,43,47,51,55,59,63

pw_int4_0:
    dw  0,16,32,48,  1,17,33,49,  2,18,34,50,  3,19,35,51
    dw  4,20,36,52,  5,21,37,53,  6,22,38,54,  7,23,39,55
pw_int4_1:
    dw  8,24,40,56,  9,25,41,57, 10,26,42,58, 11,27,43,59
    dw 12,28,44,60, 13,29,45,61, 14,30,46,62, 15,31,47,63

pw_drop4th_0:
    dw  0, 1, 2,  4, 5, 6,  8, 9,10, 12,13,14, 16,17,18, 20,21,22
    dw 24,25,26, 28,29,30, 32,33,34, 36,37,38, 40,41
pw_drop4th_1:
    dw 42, 44,45,46, 48,49,50, 52,53,54, 56,57,58, 60,61,62
    times 16 dw 0
%endif

; 32-byte aligned tables
ALIGN 32
pw_256:  times 16 dw 256
pw_512:  times 16 dw 512
pw_1ff:  times 16 dw 0x01ff

shuf_ubgra_b:
    db 0,-1, 4,-1,  8,-1, 12,-1, -1,-1,-1,-1,-1,-1,-1,-1
    db -1,-1,-1,-1,-1,-1,-1,-1,  0,-1, 4,-1,  8,-1, 12,-1
shuf_ubgra_g:
    db 1,-1, 5,-1,  9,-1, 13,-1, -1,-1,-1,-1,-1,-1,-1,-1
    db -1,-1,-1,-1,-1,-1,-1,-1,  1,-1, 5,-1,  9,-1, 13,-1
shuf_ubgra_r:
    db 2,-1, 6,-1, 10,-1, 14,-1, -1,-1,-1,-1,-1,-1,-1,-1
    db -1,-1,-1,-1,-1,-1,-1,-1,  2,-1, 6,-1, 10,-1, 14,-1
shuf_ubgra_a:
    db 3,-1, 7,-1, 11,-1, 15,-1, -1,-1,-1,-1,-1,-1,-1,-1
    db -1,-1,-1,-1,-1,-1,-1,-1,  3,-1, 7,-1, 11,-1, 15,-1

shuf_drop4th:
    db 0,1, 2,3, 4,5, 8,9, 10,11, 12,13, -1,-1,-1,-1
    db 0,1, 2,3, 4,5, 8,9, 10,11, 12,13, -1,-1,-1,-1

; 16-byte aligned tables
ALIGN 16
shuf_04152637_u8: db 0,4,8,12, 2,6,10,14, -1,-1,-1,-1, -1,-1,-1,-1

shuf_bgr24_bg0: db  0, 1,-1,  2, 3,-1,  4, 5,-1,  6, 7,-1,  8, 9,-1, 10
shuf_bgr24_r0:  db -1,-1, 0, -1,-1, 1, -1,-1, 2, -1,-1, 3, -1,-1, 4, -1
shuf_bgr24_bg1: db 11,-1, 12,13,-1, 14,15,-1, -1,-1,-1,-1,-1,-1,-1,-1
shuf_bgr24_r1:  db -1, 5, -1,-1, 6, -1,-1, 7, -1,-1,-1,-1,-1,-1,-1,-1

shuf_ubgr24_b0: db  0,-1,  3,-1,  6,-1,  9,-1, 12,-1, 15,-1, -1,-1, -1,-1
shuf_ubgr24_b1: db -1,-1, -1,-1, -1,-1, -1,-1, -1,-1, -1,-1,  2,-1,  5,-1
shuf_ubgr24_g0: db  1,-1,  4,-1,  7,-1, 10,-1, 13,-1, -1,-1, -1,-1, -1,-1
shuf_ubgr24_g1: db -1,-1, -1,-1, -1,-1, -1,-1, -1,-1,  0,-1,  3,-1,  6,-1
shuf_ubgr24_r0: db  2,-1,  5,-1,  8,-1, 11,-1, 14,-1, -1,-1, -1,-1, -1,-1
shuf_ubgr24_r1: db -1,-1, -1,-1, -1,-1, -1,-1, -1,-1,  1,-1,  4,-1,  7,-1

; 4-byte scalar constants (last!)
%if HAVE_AVX512_EXTERNAL
ALIGN 4
pd_256_pair: dd 0x01000100
pd_512_pair: dd 0x02000200
pd_1ff_pair: dd 0x01ff01ff
%endif

SECTION .text

%if HAVE_AVX2_EXTERNAL

;==============================================================================
; AVX2: escape_ff
; int ff_mjpeg_escape_ff_avx2(uint8_t *buf, int size);
;==============================================================================
INIT_YMM avx2
cglobal mjpeg_escape_ff, 2, 9, 6, buf, sz, ptr, ff, origff, src, dst, t0, t1
    test            szd, szd
    jle             .ret0
    movsxd          szq, szd
    mov             ptrq, bufq
    mov             t0q, szq                ; remaining bytes for Pass 1
    xor             ffd, ffd
    vpcmpeqb        m4, m4, m4              ; all 0xFF
    vpxor           m3, m3, m3              ; qword sum
    vpxor           m5, m5, m5              ; zero

    ; Pass 1: 128 bytes/iter batched up to 60 iterations (no uint8 overflow)
    cmp             t0q, 128
    jl              .p1_check32
.p1_outer:
    vpxor           m2, m2, m2
    mov             t1d, 60
.p1_inner128:
    vpcmpeqb        m0, m4, [ptrq]
    vpcmpeqb        m1, m4, [ptrq + 32]
    vpsubb          m2, m2, m0
    vpsubb          m2, m2, m1
    vpcmpeqb        m0, m4, [ptrq + 64]
    vpcmpeqb        m1, m4, [ptrq + 96]
    vpsubb          m2, m2, m0
    vpsubb          m2, m2, m1
    add             ptrq, 128
    sub             t0q, 128
    dec             t1d
    jz              .p1_flush
    cmp             t0q, 128
    jge             .p1_inner128
.p1_flush:
    vpsadbw         m2, m2, m5
    vpaddq          m3, m3, m2
    cmp             t0q, 128
    jge             .p1_outer

.p1_check32:
    vpxor           m2, m2, m2
    cmp             t0q, 32
    jl              .p1_hsum
.p1_loop32:
    vpcmpeqb        m0, m4, [ptrq]
    vpsubb          m2, m2, m0
    add             ptrq, 32
    sub             t0q, 32
    cmp             t0q, 32
    jge             .p1_loop32
    vpsadbw         m2, m2, m5
    vpaddq          m3, m3, m2

.p1_hsum:
    vextracti128    xm0, m3, 1
    vpaddq          xm3, xm3, xm0
    vpsrldq         xm0, xm3, 8
    vpaddq          xm3, xm3, xm0
    vmovq           ffq, xm3

    test            t0q, t0q
    jz              .p1_done
.p1_scalar:
    xor             t1d, t1d
    cmp             byte [ptrq], 0xff
    sete            t1b
    add             ffq, t1q
    inc             ptrq
    dec             t0q
    jnz             .p1_scalar

.p1_done:
    test            ffq, ffq
    jz              .ret0

    ; Pass 2: backwards SIMD copy + 0x00 insertion
    mov             origffd, ffd
    lea             srcq, [bufq + szq]
    lea             dstq, [srcq + ffq]
    lea             ptrq, [bufq + 32]       ; buf_plus_32

    cmp             ffq, 32
    jl              .med_check
    cmp             srcq, ptrq
    jb              .scalar_tail

.fast_loop:
    vmovdqu         m0, [srcq - 32]
    vpcmpeqb        m1, m0, m4
    vpmovmskb       t0d, m1
    vmovdqu         [dstq - 32], m0         ; safe: ff_count >= 32 => dst-32 >= src
    test            t0d, t0d
    jnz             .fast_hit
    sub             srcq, 32
    sub             dstq, 32
    cmp             srcq, ptrq
    jae             .fast_loop
    jmp             .scalar_tail

.fast_hit:
    bsr             t1d, t0d
    mov             t0d, 31
    sub             t0d, t1d                ; n = 31 - pos (zero-extended into t0q)
    sub             dstq, t0q
    sub             srcq, t0q
    dec             srcq
    mov             word [dstq - 2], 0x00ff
    sub             dstq, 2
    dec             ffq
    cmp             ffq, 32
    jl              .med_check
    cmp             srcq, ptrq
    jae             .fast_loop
    jmp             .scalar_tail

.med_check:
    test            ffq, ffq
    jz              .done
    cmp             srcq, ptrq
    jb              .scalar_tail
.med_loop:
    vmovdqu         m0, [srcq - 32]
    vpcmpeqb        m1, m0, m4
    vpmovmskb       t0d, m1
    test            t0d, t0d
    jnz             .med_hit
    vmovdqu         [dstq - 32], m0         ; safe: m0 in reg, dst-32 > src-32
    sub             srcq, 32
    sub             dstq, 32
    cmp             srcq, ptrq
    jae             .med_loop
    jmp             .scalar_tail

.med_hit:
    bsr             t1d, t0d
    mov             t0d, 31
    sub             t0d, t1d                ; n clean bytes after highest 0xFF
    test            t0d, t0d
    jz              .med_esc
.med_cp:
    dec             srcq
    dec             dstq
    mov             t1b, [srcq]
    mov             [dstq], t1b
    dec             t0d
    jnz             .med_cp
.med_esc:
    dec             srcq
    mov             word [dstq - 2], 0x00ff
    sub             dstq, 2
    dec             ffq
    jmp             .med_check

.scalar_tail:
    test            ffq, ffq
    jz              .done
.sc_loop:
    dec             srcq
    movzx           t0d, byte [srcq]
    cmp             t0b, 0xff
    jne             .sc_notff
    dec             dstq
    mov             byte [dstq], 0
    dec             ffq
.sc_notff:
    dec             dstq
    mov             [dstq], t0b
    test            ffq, ffq
    jnz             .sc_loop

.done:
    mov             eax, origffd
    RET
.ret0:
    xor             eax, eax
    RET

;==============================================================================
; AVX2: add_pred2_u16
; void (uint16_t *dst, const uint16_t *top, const int16_t *diff,
;       int width, uint16_t mask)
;==============================================================================
INIT_YMM avx2
cglobal mjpeg_add_pred2_u16, 5, 6, 3, dst, top, diff, w, mask, t0
    test            wd, wd
    jle             .end
    movzx           maskd, maskw
    vmovd           xm2, maskd
    vpbroadcastw    m2, xm2
    cmp             wd, 16
    jl              .tail
.loop16:
    vmovdqu         m0, [topq]
    vpaddw          m0, m0, [diffq]
    vpand           m0, m0, m2
    vmovdqu         [dstq], m0
    add             topq, 32
    add             diffq, 32
    add             dstq, 32
    sub             wd, 16
    cmp             wd, 16
    jge             .loop16
.tail:
    test            wd, wd
    jz              .end
.scalar:
    movzx           t0d, word [topq]
    add             t0w, [diffq]
    and             t0d, maskd
    mov             [dstq], t0w
    add             topq, 2
    add             diffq, 2
    add             dstq, 2
    dec             wd
    jnz             .scalar
.end:
    RET

;==============================================================================
; AVX2: rct_to_bgr24 & rct_to_abgr
; void (uint8_t *dst, const uint16_t (*src)[4], int width)
;==============================================================================
%macro RCT_TO_OUT_AVX2 2 ; %1 = bgr24/abgr, %2 = is_abgr (1/0)
INIT_YMM avx2
cglobal mjpeg_rct_to_%1, 3, 7, 10, dst, src, w, yv, cbv, crv, gv
    test            wd, wd
    jle             .end
    cmp             wd, 8
    jl              .tail
    vmovdqa         xm8, [pw_512]
    vmovdqa         xm9, [shuf_04152637_u8]
.loop8:
    vmovdqu         m0, [srcq]
    vmovdqu         m1, [srcq + 32]
    vpunpcklwd      m2, m0, m1
    vpunpckhwd      m3, m0, m1
    vpunpckldq      m4, m2, m3              ; Y, Cb
    vpunpckhdq      m5, m2, m3              ; Cr, A
    vpermq          m4, m4, 0xd8            ; lo=Y, hi=Cb
    vpermq          m5, m5, 0xd8            ; lo=Cr, hi=A
    vextracti128    xm6, m4, 1              ; Cb
    vextracti128    xm7, m5, 1              ; A

    vpaddw          xm0, xm6, xm5           ; cb + cr
    vpsubw          xm0, xm0, xm8           ; cb + cr - 512
    vpsraw          xm0, xm0, 2             ; >> 2
    vpsubw          xm4, xm4, xm0           ; G = y - t
    vpaddw          xm6, xm6, xm4           ; B = cb + G
    vpaddw          xm5, xm5, xm4           ; R = cr + G

    vpshufb         xm4, xm4, xm9           ; G[0..7] u8
    vpshufb         xm6, xm6, xm9           ; B[0..7] u8
    vpshufb         xm5, xm5, xm9           ; R[0..7] u8
%if %2
    vpshufb         xm7, xm7, xm9           ; A[0..7] u8
    vpunpcklbw      xm0, xm7, xm6           ; A0,B0 .. A7,B7
    vpunpcklbw      xm1, xm4, xm5           ; G0,R0 .. G7,R7
    vpunpcklwd      xm2, xm0, xm1           ; ABGR px0..3
    vpunpckhwd      xm3, xm0, xm1           ; ABGR px4..7
    vmovdqu         [dstq], xm2
    vmovdqu         [dstq + 16], xm3
    add             dstq, 32
%else
    vpunpcklbw      xm0, xm6, xm4           ; B0,G0 .. B7,G7
    vpshufb         xm2, xm0, [shuf_bgr24_bg0]
    vpshufb         xm3, xm5, [shuf_bgr24_r0]
    vpor            xm2, xm2, xm3
    vmovdqu         [dstq], xm2
    vpshufb         xm2, xm0, [shuf_bgr24_bg1]
    vpshufb         xm3, xm5, [shuf_bgr24_r1]
    vpor            xm2, xm2, xm3
    vmovq           [dstq + 16], xm2
    add             dstq, 24
%endif
    add             srcq, 64
    sub             wd, 8
    cmp             wd, 8
    jge             .loop8
.tail:
    test            wd, wd
    jz              .end
.scalar:
    movzx           yvd, word [srcq]
    movzx           cbvd, word [srcq + 2]
    movzx           crvd, word [srcq + 4]
    lea             gvd, [cbvq + crvq - 0x200]
    sar             gvd, 2
    sub             yvd, gvd                ; G
    add             cbvd, yvd               ; B
    add             crvd, yvd               ; R
%if %2
    movzx           gvd, word [srcq + 6]
    mov             [dstq], gvb
    mov             [dstq + 1], cbvb
    mov             [dstq + 2], yvb
    mov             [dstq + 3], crvb
    add             dstq, 4
%else
    mov             [dstq], cbvb
    mov             [dstq + 1], yvb
    mov             [dstq + 2], crvb
    add             dstq, 3
%endif
    add             srcq, 8
    dec             wd
    jnz             .scalar
.end:
    RET
%endmacro

RCT_TO_OUT_AVX2 bgr24, 0
RCT_TO_OUT_AVX2 abgr,  1

;==============================================================================
; AVX2: ljpeg_pred_bgr24 / bgra / bgr0
; void (uint16_t *diff_idx, uint16_t (*cur)[4], const uint16_t (*prev)[4],
;       const uint8_t *src, int width, int pred)
;==============================================================================
%macro LJPEG_PRED_BGR_AVX2 3 ; %1=name, %2=stride(3/4), %3=has_alpha(0/1)
INIT_YMM avx2
cglobal mjpeg_ljpeg_pred_%1, 6, 10, 13, diff, cur, prev, src, w, pred, t0, t1, t2, t3
    test            wd, wd
    jle             .end

    ; Pixel 0 (always predicted from prev[0])
    movzx           t0d, byte [srcq]        ; B
    movzx           t1d, byte [srcq + 1]    ; G
    movzx           t2d, byte [srcq + 2]    ; R
    lea             t3d, [t0q + t1q*2]
    add             t3d, t2d                ; B + 2G + R
    shr             t3d, 2                  ; Y
    mov             [curq], t3w
    sub             t3w, [prevq]
    add             t3d, 0x100
    and             t3d, 0x1ff
    mov             [diffq], t3w

    sub             t0d, t1d                ; B - G
    add             t0d, 0x100              ; Cb
    mov             [curq + 2], t0w
    sub             t0w, [prevq + 2]
    add             t0d, 0x100
    and             t0d, 0x1ff
    mov             [diffq + 2], t0w

    sub             t2d, t1d                ; R - G
    add             t2d, 0x100              ; Cr
    mov             [curq + 4], t2w
    sub             t2w, [prevq + 4]
    add             t2d, 0x100
    and             t2d, 0x1ff
    mov             [diffq + 4], t2w

%if %3
    movzx           t0d, byte [srcq + 3]
    mov             [curq + 6], t0w
    sub             t0w, [prevq + 6]
    add             t0d, 0x100
    and             t0d, 0x1ff
    mov             [diffq + 6], t0w
    add             diffq, 8
%else
    mov             word [curq + 6], 0
    add             diffq, 6
%endif
    vmovq           xm12, [curq]            ; last_cur = cur[0] (in low qword)
    add             curq, 8
    add             prevq, 8
    add             srcq, %2
    dec             wd
    jz              .end

    cmp             wd, 8
    jl              .tail_scalar

    vmovdqa         m10, [pw_256]
    vmovdqa         m11, [pw_1ff]
%if %3 == 0
    vmovdqa         m9, [shuf_drop4th]
%endif

.loop8:
%if %2 == 3
    vmovdqu         xm0, [srcq]
    vmovq           xm1, [srcq + 16]
    vpshufb         xm2, xm0, [shuf_ubgr24_b0]
    vpshufb         xm3, xm1, [shuf_ubgr24_b1]
    vpor            xm2, xm2, xm3           ; B[0..7] u16
    vpshufb         xm3, xm0, [shuf_ubgr24_g0]
    vpshufb         xm4, xm1, [shuf_ubgr24_g1]
    vpor            xm3, xm3, xm4           ; G[0..7] u16
    vpshufb         xm4, xm0, [shuf_ubgr24_r0]
    vpshufb         xm5, xm1, [shuf_ubgr24_r1]
    vpor            xm4, xm4, xm5           ; R[0..7] u16
    vpxor           xm5, xm5, xm5           ; A = 0
%else
    vmovdqu         m0, [srcq]
    vpshufb         m2, m0, [shuf_ubgra_b]
    vextracti128    xm1, m2, 1
    vpor            xm2, xm2, xm1           ; B[0..7] u16
    vpshufb         m3, m0, [shuf_ubgra_g]
    vextracti128    xm1, m3, 1
    vpor            xm3, xm3, xm1           ; G[0..7] u16
    vpshufb         m4, m0, [shuf_ubgra_r]
    vextracti128    xm1, m4, 1
    vpor            xm4, xm4, xm1           ; R[0..7] u16
%if %3
    vpshufb         m5, m0, [shuf_ubgra_a]
    vextracti128    xm1, m5, 1
    vpor            xm5, xm5, xm1           ; A[0..7] u16
%else
    vpxor           xm5, xm5, xm5
%endif
%endif

    ; Compute RCT: Y=(B+2G+R)>>2, Cb=B-G+256, Cr=R-G+256
    vpaddw          xm0, xm2, xm4           ; B + R
    vpaddw          xm1, xm3, xm3           ; 2G
    vpaddw          xm0, xm0, xm1
    vpsrlw          xm0, xm0, 2             ; Y[0..7]
    vpsubw          xm2, xm2, xm3
    vpaddw          xm2, xm2, xm10          ; Cb[0..7]
    vpsubw          xm4, xm4, xm3
    vpaddw          xm4, xm4, xm10          ; Cr[0..7]

    ; Interleave (Y, Cb, Cr, A) -> m6 (px 0..3), m7 (px 4..7)
    vpunpcklwd      xm1, xm0, xm2           ; [Y0,Cb0 .. Y3,Cb3]
    vpunpckhwd      xm3, xm0, xm2           ; [Y4,Cb4 .. Y7,Cb7]
    vpunpcklwd      xm6, xm4, xm5           ; [Cr0,A0 .. Cr3,A3]
    vpunpckhwd      xm7, xm4, xm5           ; [Cr4,A4 .. Cr7,A7]

    vpunpckldq      xm0, xm1, xm6           ; px 0,1
    vpunpckhdq      xm1, xm1, xm6           ; px 2,3
    vinserti128     m6, m0, xm1, 1          ; cur px 0..3

    vpunpckldq      xm0, xm3, xm7           ; px 4,5
    vpunpckhdq      xm3, xm3, xm7           ; px 6,7
    vinserti128     m7, m0, xm3, 1          ; cur px 4..7

    vmovdqu         [curq], m6
    vmovdqu         [curq + 32], m7

    ; Select predictor vectors m0 (for px 0..3), m1 (for px 4..7)
    cmp             predd, 1
    je              .p_left
    cmp             predd, 2
    je              .p_top
    ; pred == 3 (topleft = prev[x-1])
    vmovdqu         m0, [prevq - 8]
    vmovdqu         m1, [prevq + 24]
    jmp             .p_done
.p_top:
    vmovdqu         m0, [prevq]
    vmovdqu         m1, [prevq + 32]
    jmp             .p_done
.p_left:
    ; Build [last_cur, px0 | px1, px2] in m0 and [px3, px4 | px5, px6] in m1
    vpunpcklqdq     xm0, xm12, xm6          ; [last_cur | px0]
    vextracti128    xm2, m6, 1              ; [px2 | px3]
    vpalignr        xm3, xm2, xm6, 8        ; [px1 | px2]
    vinserti128     m0, m0, xm3, 1          ; [last_cur, px0 | px1, px2]

    vpalignr        xm1, xm7, xm2, 8        ; [px3 | px4]
    vextracti128    xm4, m7, 1              ; [px6 | px7]
    vpalignr        xm5, xm4, xm7, 8        ; [px5 | px6]
    vinserti128     m1, m1, xm5, 1          ; [px3, px4 | px5, px6]
    vpsrldq         xm12, xm4, 8            ; next last_cur = px7 (in low qword)

.p_done:
    vpsubw          m6, m6, m0
    vpsubw          m7, m7, m1
    vpaddw          m6, m6, m10
    vpaddw          m7, m7, m10
    vpand           m6, m6, m11
    vpand           m7, m7, m11

%if %3
    vmovdqu         [diffq], m6
    vmovdqu         [diffq + 32], m7
    add             diffq, 64
%else
    vpshufb         m6, m6, m9
    vpshufb         m7, m7, m9
    vextracti128    xm0, m6, 1
    vextracti128    xm1, m7, 1
    vmovdqu         [diffq], xm6
    vmovdqu         [diffq + 12], xm0
    vmovdqu         [diffq + 24], xm7
    vmovq           [diffq + 36], xm1
    vpextrd         [diffq + 44], xm1, 2
    add             diffq, 48
%endif
    add             curq, 64
    add             prevq, 64
    add             srcq, %2 * 8
    sub             wd, 8
    cmp             wd, 8
    jge             .loop8

.tail_scalar:
    test            wd, wd
    jz              .end
    ; Set up predictor base pointer in xm12? No, use prevq / curq directly in scalar!
    cmp             predd, 1
    je              .sc_p1
    cmp             predd, 2
    je              .sc_p2
    sub             prevq, 8                ; pred 3: prev[x-1]
    jmp             .sc_loop
.sc_p1:
    lea             prevq, [curq - 8]       ; pred 1: cur[x-1]
.sc_p2:
.sc_loop:
    movzx           t0d, byte [srcq]        ; B
    movzx           t1d, byte [srcq + 1]    ; G
    movzx           t2d, byte [srcq + 2]    ; R
    lea             t3d, [t0q + t1q*2]
    add             t3d, t2d
    shr             t3d, 2
    mov             [curq], t3w
    sub             t3w, [prevq]
    add             t3d, 0x100
    and             t3d, 0x1ff
    mov             [diffq], t3w

    sub             t0d, t1d
    add             t0d, 0x100
    mov             [curq + 2], t0w
    sub             t0w, [prevq + 2]
    add             t0d, 0x100
    and             t0d, 0x1ff
    mov             [diffq + 2], t0w

    sub             t2d, t1d
    add             t2d, 0x100
    mov             [curq + 4], t2w
    sub             t2w, [prevq + 4]
    add             t2d, 0x100
    and             t2d, 0x1ff
    mov             [diffq + 4], t2w

%if %3
    movzx           t0d, byte [srcq + 3]
    mov             [curq + 6], t0w
    sub             t0w, [prevq + 6]
    add             t0d, 0x100
    and             t0d, 0x1ff
    mov             [diffq + 6], t0w
    add             diffq, 8
%else
    mov             word [curq + 6], 0
    add             diffq, 6
%endif
    add             curq, 8
    add             prevq, 8
    add             srcq, %2
    dec             wd
    jnz             .sc_loop
.end:
    RET
%endmacro

LJPEG_PRED_BGR_AVX2 bgr24, 3, 0
LJPEG_PRED_BGR_AVX2 bgra,  4, 1
LJPEG_PRED_BGR_AVX2 bgr0,  4, 0

;==============================================================================
; AVX2: ljpeg_pred_yuv
; void (uint16_t *diff_idx, const uint8_t *cur, const uint8_t *prev,
;       int width, int pred)
;==============================================================================
INIT_YMM avx2
cglobal mjpeg_ljpeg_pred_yuv, 5, 7, 5, dst, cur, prev, w, pred, t0, t1
    test            wd, wd
    jle             .end
    movzx           t0d, byte [curq]
    test            prevq, prevq
    jz              .top_row
    movzx           t1d, byte [prevq]
    sub             t0d, t1d
    add             t0d, 256
    mov             [dstq], t0w
    cmp             predd, 1
    je              .use_left
    cmp             predd, 2
    je              .use_top
    dec             prevq                   ; pred 3: prev - 1
    jmp             .start_vec
.use_left:
    lea             prevq, [curq - 1]
.use_top:
    jmp             .start_vec
.top_row:
    add             t0d, 128                ; cur[0] - 128 + 256
    mov             [dstq], t0w
    lea             prevq, [curq - 1]
.start_vec:
    add             dstq, 2
    inc             curq
    inc             prevq
    dec             wd
    jz              .end
    vmovdqa         m2, [pw_256]
    cmp             wd, 32
    jl              .check16
.loop32:
    vpmovzxbw       m0, [curq]
    vpmovzxbw       m1, [prevq]
    vpmovzxbw       m3, [curq + 16]
    vpmovzxbw       m4, [prevq + 16]
    vpsubw          m0, m0, m1
    vpsubw          m3, m3, m4
    vpaddw          m0, m0, m2
    vpaddw          m3, m3, m2
    vmovdqu         [dstq], m0
    vmovdqu         [dstq + 32], m3
    add             curq, 32
    add             prevq, 32
    add             dstq, 64
    sub             wd, 32
    cmp             wd, 32
    jge             .loop32
.check16:
    cmp             wd, 16
    jl              .tail
    vpmovzxbw       m0, [curq]
    vpmovzxbw       m1, [prevq]
    vpsubw          m0, m0, m1
    vpaddw          m0, m0, m2
    vmovdqu         [dstq], m0
    add             curq, 16
    add             prevq, 16
    add             dstq, 32
    sub             wd, 16
.tail:
    test            wd, wd
    jz              .end
.scalar:
    movzx           t0d, byte [curq]
    movzx           t1d, byte [prevq]
    sub             t0d, t1d
    add             t0d, 256
    mov             [dstq], t0w
    inc             curq
    inc             prevq
    add             dstq, 2
    dec             wd
    jnz             .scalar
.end:
    RET

;==============================================================================
; AVX2: zigzag_nz_mask
; uint64_t (int16_t zz[64], const int16_t block[64], const uint8_t perm[64],
;           int last_index)
;==============================================================================
%macro GATHER16_NZ_AVX2 1
    movzx           t0d, byte [permq + (%1) + 0]
    movzx           t1d, byte [permq + (%1) + 1]
    movzx           t0d, word [blkq + t0q*2]
    vmovd           xm0, t0d
    vpinsrw         xm0, xm0, [blkq + t1q*2], 1
    movzx           t0d, byte [permq + (%1) + 2]
    movzx           t1d, byte [permq + (%1) + 3]
    vpinsrw         xm0, xm0, [blkq + t0q*2], 2
    vpinsrw         xm0, xm0, [blkq + t1q*2], 3
    movzx           t0d, byte [permq + (%1) + 4]
    movzx           t1d, byte [permq + (%1) + 5]
    vpinsrw         xm0, xm0, [blkq + t0q*2], 4
    vpinsrw         xm0, xm0, [blkq + t1q*2], 5
    movzx           t0d, byte [permq + (%1) + 6]
    movzx           t1d, byte [permq + (%1) + 7]
    vpinsrw         xm0, xm0, [blkq + t0q*2], 6
    vpinsrw         xm0, xm0, [blkq + t1q*2], 7
    vmovdqu         [zzq + (%1)*2], xm0

    movzx           t0d, byte [permq + (%1) + 8]
    movzx           t1d, byte [permq + (%1) + 9]
    movzx           t0d, word [blkq + t0q*2]
    vmovd           xm1, t0d
    vpinsrw         xm1, xm1, [blkq + t1q*2], 1
    movzx           t0d, byte [permq + (%1) + 10]
    movzx           t1d, byte [permq + (%1) + 11]
    vpinsrw         xm1, xm1, [blkq + t0q*2], 2
    vpinsrw         xm1, xm1, [blkq + t1q*2], 3
    movzx           t0d, byte [permq + (%1) + 12]
    movzx           t1d, byte [permq + (%1) + 13]
    vpinsrw         xm1, xm1, [blkq + t0q*2], 4
    vpinsrw         xm1, xm1, [blkq + t1q*2], 5
    movzx           t0d, byte [permq + (%1) + 14]
    movzx           t1d, byte [permq + (%1) + 15]
    vpinsrw         xm1, xm1, [blkq + t0q*2], 6
    vpinsrw         xm1, xm1, [blkq + t1q*2], 7
    vmovdqu         [zzq + (%1)*2 + 16], xm1

    vpcmpeqw        xm0, xm0, xm2
    vpcmpeqw        xm1, xm1, xm2
    vpacksswb       xm0, xm0, xm1
    vpmovmskb       t0d, xm0
    not             t0d
    and             t0d, 0xffff
%endmacro

INIT_YMM avx2
cglobal mjpeg_zigzag_nz_mask, 4, 7, 3, zz, blk, perm, last, acc, t0, t1
    test            lastd, lastd
    jle             .ret0
    cmp             lastd, 63
    jle             .last_ok
    mov             lastd, 63
.last_ok:
    vpxor           xm2, xm2, xm2
    GATHER16_NZ_AVX2 0
    mov             accd, t0d
    cmp             lastd, 16
    jl              .apply_mask
    GATHER16_NZ_AVX2 16
    shl             t0q, 16
    or              accq, t0q
    cmp             lastd, 32
    jl              .apply_mask
    GATHER16_NZ_AVX2 32
    shl             t0q, 32
    or              accq, t0q
    cmp             lastd, 48
    jl              .apply_mask
    GATHER16_NZ_AVX2 48
    shl             t0q, 48
    or              accq, t0q
.apply_mask:
    lea             t0q, [pq_nz_mask]
    movsxd          lastq, lastd
    mov             rax, accq
    and             rax, [t0q + lastq*8]
    RET
.ret0:
    xor             eax, eax
    RET

%endif ; HAVE_AVX2_EXTERNAL

;==============================================================================
; AVX-512 (Skylake-X: AVX-512F + BW + DQ + VL)
;==============================================================================
%if HAVE_AVX512_EXTERNAL

;------------------------------------------------------------------------------
; AVX-512: escape_ff
;------------------------------------------------------------------------------
INIT_ZMM avx512
cglobal mjpeg_escape_ff, 2, 9, 2, buf, sz, ptr, ff, origff, src, dst, t0, t1
    test            szd, szd
    jle             .ret0
    movsxd          szq, szd
    mov             ptrq, bufq
    mov             t0q, szq
    xor             ffq, ffq
    vpternlogd      m1, m1, m1, 0xff        ; all 0xFF

    cmp             t0q, 256
    jl              .p1_check64
.p1_loop256:
    vpcmpeqb        k1, m1, [ptrq]
    vpcmpeqb        k2, m1, [ptrq + 64]
    vpcmpeqb        k3, m1, [ptrq + 128]
    vpcmpeqb        k4, m1, [ptrq + 192]
    kmovq           t1q, k1
    popcnt          t1q, t1q
    add             ffq, t1q
    kmovq           t1q, k2
    popcnt          t1q, t1q
    add             ffq, t1q
    kmovq           t1q, k3
    popcnt          t1q, t1q
    add             ffq, t1q
    kmovq           t1q, k4
    popcnt          t1q, t1q
    add             ffq, t1q
    add             ptrq, 256
    sub             t0q, 256
    cmp             t0q, 256
    jge             .p1_loop256

.p1_check64:
    cmp             t0q, 64
    jl              .p1_tail
.p1_loop64:
    vpcmpeqb        k1, m1, [ptrq]
    kmovq           t1q, k1
    popcnt          t1q, t1q
    add             ffq, t1q
    add             ptrq, 64
    sub             t0q, 64
    cmp             t0q, 64
    jge             .p1_loop64

.p1_tail:
    test            t0q, t0q
    jz              .p1_done
.p1_scalar:
    xor             t1d, t1d
    cmp             byte [ptrq], 0xff
    sete            t1b
    add             ffq, t1q
    inc             ptrq
    dec             t0q
    jnz             .p1_scalar

.p1_done:
    test            ffq, ffq
    jz              .ret0

    mov             origffd, ffd
    lea             srcq, [bufq + szq]
    lea             dstq, [srcq + ffq]
    lea             ptrq, [bufq + 64]       ; buf_plus_64

    cmp             ffq, 64
    jl              .med_check
    cmp             srcq, ptrq
    jb              .scalar_tail

.fast_loop:
    vmovdqu8        m0, [srcq - 64]
    vpcmpeqb        k1, m0, m1
    kmovq           t0q, k1
    vmovdqu8        [dstq - 64], m0
    test            t0q, t0q
    jnz             .fast_hit
    sub             srcq, 64
    sub             dstq, 64
    cmp             srcq, ptrq
    jae             .fast_loop
    jmp             .scalar_tail

.fast_hit:
    bsr             t1q, t0q
    mov             t0d, 63
    sub             t0d, t1d
    sub             dstq, t0q
    sub             srcq, t0q
    dec             srcq
    mov             word [dstq - 2], 0x00ff
    sub             dstq, 2
    dec             ffq
    cmp             ffq, 64
    jl              .med_check
    cmp             srcq, ptrq
    jae             .fast_loop
    jmp             .scalar_tail

.med_check:
    test            ffq, ffq
    jz              .done
    cmp             srcq, ptrq
    jb              .scalar_tail
.med_loop:
    vmovdqu8        m0, [srcq - 64]
    vpcmpeqb        k1, m0, m1
    kmovq           t0q, k1
    test            t0q, t0q
    jnz             .med_hit
    vmovdqu8        [dstq - 64], m0
    sub             srcq, 64
    sub             dstq, 64
    cmp             srcq, ptrq
    jae             .med_loop
    jmp             .scalar_tail

.med_hit:
    bsr             t1q, t0q
    mov             t0d, 63
    sub             t0d, t1d
    test            t0d, t0d
    jz              .med_esc
.med_cp:
    dec             srcq
    dec             dstq
    mov             t1b, [srcq]
    mov             [dstq], t1b
    dec             t0d
    jnz             .med_cp
.med_esc:
    dec             srcq
    mov             word [dstq - 2], 0x00ff
    sub             dstq, 2
    dec             ffq
    jmp             .med_check

.scalar_tail:
    test            ffq, ffq
    jz              .done
.sc_loop:
    dec             srcq
    movzx           t0d, byte [srcq]
    cmp             t0b, 0xff
    jne             .sc_notff
    dec             dstq
    mov             byte [dstq], 0
    dec             ffq
.sc_notff:
    dec             dstq
    mov             [dstq], t0b
    test            ffq, ffq
    jnz             .sc_loop

.done:
    mov             eax, origffd
    RET
.ret0:
    xor             eax, eax
    RET

;------------------------------------------------------------------------------
; AVX-512: add_pred2_u16
;------------------------------------------------------------------------------
INIT_ZMM avx512
cglobal mjpeg_add_pred2_u16, 5, 6, 3, dst, top, diff, w, mask, t0
    test            wd, wd
    jle             .end
    vpbroadcastw    m2, maskd
    cmp             wd, 32
    jl              .tail
.loop32:
    vmovdqu16       m0, [topq]
    vpaddw          m0, m0, [diffq]
    vpandd          m0, m0, m2
    vmovdqu16       [dstq], m0
    add             topq, 64
    add             diffq, 64
    add             dstq, 64
    sub             wd, 32
    cmp             wd, 32
    jge             .loop32
.tail:
    test            wd, wd
    jz              .end
    lea             t0q, [pd_mask32]
    mov             wd, wd
    kmovd           k1, [t0q + wq*4]
    vmovdqu16       m0{k1}{z}, [topq]
    vmovdqu16       m1{k1}{z}, [diffq]
    vpaddw          m0, m0, m1
    vpandd          m0, m0, m2
    vmovdqu16       [dstq]{k1}, m0
.end:
    RET

;------------------------------------------------------------------------------
; AVX-512: rct_to_bgr24 & rct_to_abgr
;------------------------------------------------------------------------------
%macro RCT_TO_OUT_AVX512 2
INIT_ZMM avx512
cglobal mjpeg_rct_to_%1, 3, 7, 9, dst, src, w, yv, cbv, crv, gv
    test            wd, wd
    jle             .end
    cmp             wd, 16
    jl              .tail
    vmovdqa64       m6, [pw_rct16_ycb]
    vmovdqa64       m7, [pw_rct16_cra]
    vpbroadcastd    ym8, [pd_512_pair]
.loop16:
    vmovdqu16       m0, [srcq]
    vmovdqu16       m1, [srcq + 64]
    vmovdqa64       m2, m6
    vmovdqa64       m3, m7
    vpermi2w        m2, m0, m1              ; ym2=Y[0..15], hi=Cb[0..15]
    vpermi2w        m3, m0, m1              ; ym3=Cr[0..15], hi=A[0..15]
    vextracti64x4   ym4, m2, 1              ; Cb[0..15]
    vextracti64x4   ym5, m3, 1              ; A[0..15]

    vpaddw          ym0, ym4, ym3           ; cb + cr
    vpsubw          ym0, ym0, ym8           ; cb + cr - 512
    vpsraw          ym0, ym0, 2             ; >> 2
    vpsubw          ym2, ym2, ym0           ; G[0..15]
    vpaddw          ym4, ym4, ym2           ; B[0..15]
    vpaddw          ym3, ym3, ym2           ; R[0..15]

    vpmovwb         xm2, ym2                ; G[0..15] u8
    vpmovwb         xm4, ym4                ; B[0..15] u8
    vpmovwb         xm3, ym3                ; R[0..15] u8
%if %2
    vpmovwb         xm5, ym5                ; A[0..15] u8
    vpunpcklbw      xm0, xm5, xm4           ; A0,B0 .. A7,B7
    vpunpckhbw      xm1, xm5, xm4           ; A8,B8 .. A15,B15
    vinserti128     ym0, ym0, xm1, 1
    vpunpcklbw      xm1, xm2, xm3           ; G0,R0 .. G7,R7
    vpunpckhbw      xm5, xm2, xm3           ; G8,R8 .. G15,R15
    vinserti128     ym1, ym1, xm5, 1
    vpunpcklwd      ym2, ym0, ym1           ; px0..3 | px8..11
    vpunpckhwd      ym3, ym0, ym1           ; px4..7 | px12..15
    vmovdqu         [dstq], xm2
    vmovdqu         [dstq + 16], xm3
    vextracti128    [dstq + 32], ym2, 1
    vextracti128    [dstq + 48], ym3, 1
    add             dstq, 64
%else
    ; Store 16 pixels BGR24 (48B = 24B + 24B)
    vpunpcklbw      xm0, xm4, xm2           ; B0,G0 .. B7,G7
    vpshufb         xm1, xm0, [shuf_bgr24_bg0]
    vpshufb         xm5, xm3, [shuf_bgr24_r0]
    vpor            xm1, xm1, xm5
    vmovdqu         [dstq], xm1
    vpshufb         xm1, xm0, [shuf_bgr24_bg1]
    vpshufb         xm5, xm3, [shuf_bgr24_r1]
    vpor            xm1, xm1, xm5
    vmovq           [dstq + 16], xm1

    vpunpckhbw      xm0, xm4, xm2           ; B8,G8 .. B15,G15
    vpsrldq         xm3, xm3, 8             ; R8..R15
    vpshufb         xm1, xm0, [shuf_bgr24_bg0]
    vpshufb         xm5, xm3, [shuf_bgr24_r0]
    vpor            xm1, xm1, xm5
    vmovdqu         [dstq + 24], xm1
    vpshufb         xm1, xm0, [shuf_bgr24_bg1]
    vpshufb         xm5, xm3, [shuf_bgr24_r1]
    vpor            xm1, xm1, xm5
    vmovq           [dstq + 40], xm1
    add             dstq, 48
%endif
    add             srcq, 128
    sub             wd, 16
    cmp             wd, 16
    jge             .loop16
.tail:
    test            wd, wd
    jz              .end
.scalar:
    movzx           yvd, word [srcq]
    movzx           cbvd, word [srcq + 2]
    movzx           crvd, word [srcq + 4]
    lea             gvd, [cbvq + crvq - 0x200]
    sar             gvd, 2
    sub             yvd, gvd
    add             cbvd, yvd
    add             crvd, yvd
%if %2
    movzx           gvd, word [srcq + 6]
    mov             [dstq], gvb
    mov             [dstq + 1], cbvb
    mov             [dstq + 2], yvb
    mov             [dstq + 3], crvb
    add             dstq, 4
%else
    mov             [dstq], cbvb
    mov             [dstq + 1], yvb
    mov             [dstq + 2], crvb
    add             dstq, 3
%endif
    add             srcq, 8
    dec             wd
    jnz             .scalar
.end:
    RET
%endmacro

RCT_TO_OUT_AVX512 bgr24, 0
RCT_TO_OUT_AVX512 abgr,  1

;------------------------------------------------------------------------------
; AVX-512: ljpeg_pred_bgr24 / bgra / bgr0 (16 pixels/iter!)
;------------------------------------------------------------------------------
%macro LJPEG_PRED_BGR_AVX512 3 ; %1=name, %2=stride(3/4), %3=has_alpha(0/1)
INIT_ZMM avx512
cglobal mjpeg_ljpeg_pred_%1, 6, 10, 13, diff, cur, prev, src, w, pred, t0, t1, t2, t3
    test            wd, wd
    jle             .end

    ; Pixel 0 (always predicted from prev[0])
    movzx           t0d, byte [srcq]
    movzx           t1d, byte [srcq + 1]
    movzx           t2d, byte [srcq + 2]
    lea             t3d, [t0q + t1q*2]
    add             t3d, t2d
    shr             t3d, 2
    mov             [curq], t3w
    sub             t3w, [prevq]
    add             t3d, 0x100
    and             t3d, 0x1ff
    mov             [diffq], t3w

    sub             t0d, t1d
    add             t0d, 0x100
    mov             [curq + 2], t0w
    sub             t0w, [prevq + 2]
    add             t0d, 0x100
    and             t0d, 0x1ff
    mov             [diffq + 2], t0w

    sub             t2d, t1d
    add             t2d, 0x100
    mov             [curq + 4], t2w
    sub             t2w, [prevq + 4]
    add             t2d, 0x100
    and             t2d, 0x1ff
    mov             [diffq + 4], t2w

%if %3
    movzx           t0d, byte [srcq + 3]
    mov             [curq + 6], t0w
    sub             t0w, [prevq + 6]
    add             t0d, 0x100
    and             t0d, 0x1ff
    mov             [diffq + 6], t0w
    add             diffq, 8
%else
    mov             word [curq + 6], 0
    add             diffq, 6
%endif
    vpbroadcastq    m12, [curq]             ; last_cur in qword 7 (and all lanes)
    add             curq, 8
    add             prevq, 8
    add             srcq, %2
    dec             wd
    jz              .end

    cmp             wd, 16
    jl              .tail_scalar

    vpbroadcastd    m8, [pd_256_pair]
    vpbroadcastd    m9, [pd_1ff_pair]
    vmovdqa64       m10, [pw_int4_0]
    vmovdqa64       m11, [pw_int4_1]

.loop16:
%if %2 == 3
    ; Unpack 16 pixels BGR24 (48B = 24B + 24B) -> ym2=B, ym3=G, ym4=R (16x u16)
    vmovdqu         xm0, [srcq]
    vmovq           xm1, [srcq + 16]
    vpshufb         xm2, xm0, [shuf_ubgr24_b0]
    vpshufb         xm3, xm1, [shuf_ubgr24_b1]
    vpor            xm2, xm2, xm3
    vpshufb         xm3, xm0, [shuf_ubgr24_g0]
    vpshufb         xm4, xm1, [shuf_ubgr24_g1]
    vpor            xm3, xm3, xm4
    vpshufb         xm4, xm0, [shuf_ubgr24_r0]
    vpshufb         xm5, xm1, [shuf_ubgr24_r1]
    vpor            xm4, xm4, xm5

    vmovdqu         xm0, [srcq + 24]
    vmovq           xm1, [srcq + 40]
    vpshufb         xm5, xm0, [shuf_ubgr24_b0]
    vpshufb         xm6, xm1, [shuf_ubgr24_b1]
    vpor            xm5, xm5, xm6
    vinserti128     ym2, ym2, xm5, 1        ; B[0..15]
    vpshufb         xm5, xm0, [shuf_ubgr24_g0]
    vpshufb         xm6, xm1, [shuf_ubgr24_g1]
    vpor            xm5, xm5, xm6
    vinserti128     ym3, ym3, xm5, 1        ; G[0..15]
    vpshufb         xm5, xm0, [shuf_ubgr24_r0]
    vpshufb         xm6, xm1, [shuf_ubgr24_r1]
    vpor            xm5, xm5, xm6
    vinserti128     ym4, ym4, xm5, 1        ; R[0..15]
    vpxord          ym5, ym5, ym5           ; A = 0
%else
    ; Unpack 16 pixels BGRA (64B = 2x YMM)
    vmovdqu         ym0, [srcq]
    vmovdqu         ym1, [srcq + 32]
    vpshufb         ym2, ym0, [shuf_ubgra_b]
    vextracti128    xm6, ym2, 1
    vpor            xm2, xm2, xm6
    vpshufb         ym5, ym1, [shuf_ubgra_b]
    vextracti128    xm6, ym5, 1
    vpor            xm5, xm5, xm6
    vinserti128     ym2, ym2, xm5, 1        ; B[0..15]

    vpshufb         ym3, ym0, [shuf_ubgra_g]
    vextracti128    xm6, ym3, 1
    vpor            xm3, xm3, xm6
    vpshufb         ym5, ym1, [shuf_ubgra_g]
    vextracti128    xm6, ym5, 1
    vpor            xm5, xm5, xm6
    vinserti128     ym3, ym3, xm5, 1        ; G[0..15]

    vpshufb         ym4, ym0, [shuf_ubgra_r]
    vextracti128    xm6, ym4, 1
    vpor            xm4, xm4, xm6
    vpshufb         ym5, ym1, [shuf_ubgra_r]
    vextracti128    xm6, ym5, 1
    vpor            xm5, xm5, xm6
    vinserti128     ym4, ym4, xm5, 1        ; R[0..15]

%if %3
    vpshufb         ym5, ym0, [shuf_ubgra_a]
    vextracti128    xm6, ym5, 1
    vpor            xm5, xm5, xm6
    vpshufb         ym0, ym1, [shuf_ubgra_a]
    vextracti128    xm6, ym0, 1
    vpor            xm0, xm0, xm6
    vinserti128     ym5, ym5, xm0, 1        ; A[0..15]
%else
    vpxord          ym5, ym5, ym5
%endif
%endif

    ; Compute RCT: Y=(B+2G+R)>>2, Cb=B-G+256, Cr=R-G+256
    vpaddw          ym0, ym2, ym4
    vpaddw          ym1, ym3, ym3
    vpaddw          ym0, ym0, ym1
    vpsrlw          ym0, ym0, 2             ; Y[0..15]
    vpsubw          ym2, ym2, ym3
    vpaddw          ym2, ym2, ym8           ; Cb[0..15]
    vpsubw          ym4, ym4, ym3
    vpaddw          ym4, ym4, ym8           ; Cr[0..15]

    vinserti64x4    m0, m0, ym2, 1          ; [Y0..15 | Cb0..15]
    vinserti64x4    m4, m4, ym5, 1          ; [Cr0..15 | A0..15]

    vmovdqa64       m6, m10
    vmovdqa64       m7, m11
    vpermi2w        m6, m0, m4              ; cur px 0..7 (64B)
    vpermi2w        m7, m0, m4              ; cur px 8..15 (64B)

    vmovdqu16       [curq], m6
    vmovdqu16       [curq + 64], m7

    cmp             predd, 1
    je              .p_left
    cmp             predd, 2
    je              .p_top
    vmovdqu16       m0, [prevq - 8]
    vmovdqu16       m1, [prevq + 56]
    jmp             .p_done
.p_top:
    vmovdqu16       m0, [prevq]
    vmovdqu16       m1, [prevq + 64]
    jmp             .p_done
.p_left:
    valignq         m0, m6, m12, 7          ; [last_cur, cur0..6]
    valignq         m1, m7, m6,  7          ; [cur7, cur8..14]
    vmovdqa64       m12, m7                 ; qword 7 of m12 = cur15!

.p_done:
    vpsubw          m6, m6, m0
    vpsubw          m7, m7, m1
    vpaddw          m6, m6, m8
    vpaddw          m7, m7, m8
    vpandd          m6, m6, m9
    vpandd          m7, m7, m9

%if %3
    vmovdqu16       [diffq], m6
    vmovdqu16       [diffq + 64], m7
    add             diffq, 128
%else
    vmovdqa64       m0, [pw_drop4th_0]
    vmovdqa64       m1, [pw_drop4th_1]
    vpermi2w        m0, m6, m7
    vpermi2w        m1, m6, m7
    vmovdqu16       [diffq], m0
    vmovdqu16       [diffq + 64], ym1
    add             diffq, 96
%endif
    add             curq, 128
    add             prevq, 128
    add             srcq, %2 * 16
    sub             wd, 16
    cmp             wd, 16
    jge             .loop16

.tail_scalar:
    test            wd, wd
    jz              .end
    cmp             predd, 1
    je              .sc_p1
    cmp             predd, 2
    je              .sc_p2
    sub             prevq, 8
    jmp             .sc_loop
.sc_p1:
    lea             prevq, [curq - 8]
.sc_p2:
.sc_loop:
    movzx           t0d, byte [srcq]
    movzx           t1d, byte [srcq + 1]
    movzx           t2d, byte [srcq + 2]
    lea             t3d, [t0q + t1q*2]
    add             t3d, t2d
    shr             t3d, 2
    mov             [curq], t3w
    sub             t3w, [prevq]
    add             t3d, 0x100
    and             t3d, 0x1ff
    mov             [diffq], t3w

    sub             t0d, t1d
    add             t0d, 0x100
    mov             [curq + 2], t0w
    sub             t0w, [prevq + 2]
    add             t0d, 0x100
    and             t0d, 0x1ff
    mov             [diffq + 2], t0w

    sub             t2d, t1d
    add             t2d, 0x100
    mov             [curq + 4], t2w
    sub             t2w, [prevq + 4]
    add             t2d, 0x100
    and             t2d, 0x1ff
    mov             [diffq + 4], t2w

%if %3
    movzx           t0d, byte [srcq + 3]
    mov             [curq + 6], t0w
    sub             t0w, [prevq + 6]
    add             t0d, 0x100
    and             t0d, 0x1ff
    mov             [diffq + 6], t0w
    add             diffq, 8
%else
    mov             word [curq + 6], 0
    add             diffq, 6
%endif
    add             curq, 8
    add             prevq, 8
    add             srcq, %2
    dec             wd
    jnz             .sc_loop
.end:
    RET
%endmacro

LJPEG_PRED_BGR_AVX512 bgr24, 3, 0
LJPEG_PRED_BGR_AVX512 bgra,  4, 1
LJPEG_PRED_BGR_AVX512 bgr0,  4, 0

;------------------------------------------------------------------------------
; AVX-512: ljpeg_pred_yuv
;------------------------------------------------------------------------------
INIT_ZMM avx512
cglobal mjpeg_ljpeg_pred_yuv, 5, 7, 3, dst, cur, prev, w, pred, t0, t1
    test            wd, wd
    jle             .end
    movzx           t0d, byte [curq]
    test            prevq, prevq
    jz              .top_row
    movzx           t1d, byte [prevq]
    sub             t0d, t1d
    add             t0d, 256
    mov             [dstq], t0w
    cmp             predd, 1
    je              .use_left
    cmp             predd, 2
    je              .use_top
    dec             prevq
    jmp             .start_vec
.use_left:
    lea             prevq, [curq - 1]
.use_top:
    jmp             .start_vec
.top_row:
    add             t0d, 128
    mov             [dstq], t0w
    lea             prevq, [curq - 1]
.start_vec:
    add             dstq, 2
    inc             curq
    inc             prevq
    dec             wd
    jz              .end
    vpbroadcastd    m2, [pd_256_pair]
    cmp             wd, 32
    jl              .tail
.loop32:
    vpmovzxbw       m0, [curq]
    vpmovzxbw       m1, [prevq]
    vpsubw          m0, m0, m1
    vpaddw          m0, m0, m2
    vmovdqu16       [dstq], m0
    add             curq, 32
    add             prevq, 32
    add             dstq, 64
    sub             wd, 32
    cmp             wd, 32
    jge             .loop32
.tail:
    test            wd, wd
    jz              .end
    lea             t0q, [pd_mask32]
    mov             wd, wd
    kmovd           k1, [t0q + wq*4]
    vmovdqu8        ym0{k1}{z}, [curq]
    vmovdqu8        ym1{k1}{z}, [prevq]
    vpmovzxbw       m0, ym0
    vpmovzxbw       m1, ym1
    vpsubw          m0, m0, m1
    vpaddw          m0, m0, m2
    vmovdqu16       [dstq]{k1}, m0
.end:
    RET

;------------------------------------------------------------------------------
; AVX-512: zigzag_nz_mask
;------------------------------------------------------------------------------
INIT_ZMM avx512
cglobal mjpeg_zigzag_nz_mask, 4, 6, 5, zz, blk, perm, last, t0, t1
    test            lastd, lastd
    jle             .ret0
    cmp             lastd, 63
    jle             .last_ok
    mov             lastd, 63
.last_ok:
    vmovdqu16       m0, [blkq]
    vmovdqu16       m1, [blkq + 64]
    vpmovzxbw       m2, [permq]
    vpermi2w        m2, m0, m1
    vmovdqu16       [zzq], m2
    vpxord          m4, m4, m4
    vpcmpneqw       k1, m2, m4
    kmovd           eax, k1
    cmp             lastd, 32
    jl              .apply_mask
    vpmovzxbw       m3, [permq + 32]
    vpermi2w        m3, m0, m1
    vmovdqu16       [zzq + 64], m3
    vpcmpneqw       k2, m3, m4
    kmovd           t0d, k2
    shl             t0q, 32
    or              rax, t0q
.apply_mask:
    lea             t1q, [pq_nz_mask]
    movsxd          lastq, lastd
    and             rax, [t1q + lastq*8]
    RET
.ret0:
    xor             eax, eax
    RET

%endif ; HAVE_AVX512_EXTERNAL
%endif ; ARCH_X86_64
