;******************************************************************************
;* Clean-room LGPL-2.1+ x86 SIMD FLAC encoder DSP functions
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

pq_min32:  times 8 dq -2147483648
pq_max32:  times 8 dq  2147483647
pq_sign64: times 4 dq 0x8000000000000000

pb_s32_to_s24: db 1, 2, 3, 5, 6, 7, 9, 10, 11, 13, 14, 15, -1, -1, -1, -1
               db 1, 2, 3, 5, 6, 7, 9, 10, 11, 13, 14, 15, -1, -1, -1, -1

SECTION .text

%if ARCH_X86_64

; =============================================================================
; Clean-room LGPL-2.1+ FLAC LPC 16-bit datapath (32-bit int32 FIR)
;
; void ff_flac_enc_lpc_16_sse4(int32_t *res, const int32_t *smp, int len,
;                              int order, const int32_t *coefs, int shift)
; =============================================================================
INIT_XMM sse4
cglobal flac_enc_lpc_16, 6, 11, 8, res, smp, len, order, coefs, shift, i, tap, sptr, cval, acc
    movsxd  lenq, lend
    movsxd  orderq, orderd
    test    lenq, lenq
    jle     .ret

    ; Copy warm-up samples: res[0 .. min(order, len) - 1] = smp[0 .. min - 1]
    mov     iq, orderq
    cmp     iq, lenq
    cmovg   iq, lenq
    xor     tapq, tapq
.warmup:
    cmp     tapq, iq
    jge     .warmup_done
    mov     cvald, [smpq + tapq*4]
    mov     [resq + tapq*4], cvald
    inc     tapq
    jmp     .warmup
.warmup_done:
    sub     lenq, orderq
    jle     .ret

    ; Advance resq & smpq to &res[order], &smp[order]
    lea     resq, [resq + orderq*4]
    lea     smpq, [smpq + orderq*4]
    movd    m7, shiftd

    ; Main 8-sample loop (2x XMM)
.loop8:
    cmp     lenq, 8
    jl      .tail4
    pxor    m0, m0
    pxor    m1, m1
    xor     tapq, tapq
    lea     sptrq, [smpq - 4]
.tap8:
    movd    m2, [coefsq + tapq*4]
    pshufd  m2, m2, 0
    movdqu  m3, [sptrq]
    movdqu  m4, [sptrq + 16]
    pmulld  m3, m2
    pmulld  m4, m2
    paddd   m0, m3
    paddd   m1, m4
    sub     sptrq, 4
    inc     tapq
    cmp     tapq, orderq
    jl      .tap8

    psrad   m0, m7
    psrad   m1, m7
    movdqu  m3, [smpq]
    movdqu  m4, [smpq + 16]
    psubd   m3, m0
    psubd   m4, m1
    movdqu  [resq], m3
    movdqu  [resq + 16], m4
    add     smpq, 32
    add     resq, 32
    sub     lenq, 8
    jmp     .loop8

.tail4:
    cmp     lenq, 4
    jl      .scalar
    pxor    m0, m0
    xor     tapq, tapq
    lea     sptrq, [smpq - 4]
.tap4:
    movd    m2, [coefsq + tapq*4]
    pshufd  m2, m2, 0
    movdqu  m3, [sptrq]
    pmulld  m3, m2
    paddd   m0, m3
    sub     sptrq, 4
    inc     tapq
    cmp     tapq, orderq
    jl      .tap4

    psrad   m0, m7
    movdqu  m3, [smpq]
    psubd   m3, m0
    movdqu  [resq], m3
    add     smpq, 16
    add     resq, 16
    sub     lenq, 4

.scalar:
    test    lenq, lenq
    jle     .ret
.sloop:
    xor     accd, accd
    xor     tapq, tapq
    lea     sptrq, [smpq - 4]
.stap:
    mov     cvald, [coefsq + tapq*4]
    imul    cvald, [sptrq]
    add     accd, cvald
    sub     sptrq, 4
    inc     tapq
    cmp     tapq, orderq
    jl      .stap
    movd    m0, accd
    psrad   m0, m7
    movd    accd, m0
    mov     cvald, [smpq]
    sub     cvald, accd
    mov     [resq], cvald
    add     smpq, 4
    add     resq, 4
    dec     lenq
    jg      .sloop
.ret:
    RET

; =============================================================================
; Clean-room LGPL-2.1+ FLAC LPC 16-bit datapath — AVX2 (16 samples/iter)
; =============================================================================
%if HAVE_AVX2_EXTERNAL
INIT_YMM avx2
cglobal flac_enc_lpc_16, 6, 11, 8, res, smp, len, order, coefs, shift, i, tap, sptr, cval, acc
    movsxd  lenq, lend
    movsxd  orderq, orderd
    test    lenq, lenq
    jle     .ret

    mov     iq, orderq
    cmp     iq, lenq
    cmovg   iq, lenq
    xor     tapq, tapq
.warmup:
    cmp     tapq, iq
    jge     .warmup_done
    mov     cvald, [smpq + tapq*4]
    mov     [resq + tapq*4], cvald
    inc     tapq
    jmp     .warmup
.warmup_done:
    sub     lenq, orderq
    jle     .ret

    lea     resq, [resq + orderq*4]
    lea     smpq, [smpq + orderq*4]
    vmovd   xm7, shiftd

.loop16:
    cmp     lenq, 16
    jl      .tail8
    vpxor   m0, m0, m0
    vpxor   m1, m1, m1
    xor     tapq, tapq
    lea     sptrq, [smpq - 4]
.tap16:
    vpbroadcastd m2, [coefsq + tapq*4]
    vpmulld m3, m2, [sptrq]
    vpmulld m4, m2, [sptrq + 32]
    vpaddd  m0, m0, m3
    vpaddd  m1, m1, m4
    sub     sptrq, 4
    inc     tapq
    cmp     tapq, orderq
    jl      .tap16

    vpsrad  m0, m0, xm7
    vpsrad  m1, m1, xm7
    vmovdqu m3, [smpq]
    vmovdqu m4, [smpq + 32]
    vpsubd  m3, m3, m0
    vpsubd  m4, m4, m1
    vmovdqu [resq], m3
    vmovdqu [resq + 32], m4
    add     smpq, 64
    add     resq, 64
    sub     lenq, 16
    jmp     .loop16

.tail8:
    cmp     lenq, 8
    jl      .scalar
    vpxor   m0, m0, m0
    xor     tapq, tapq
    lea     sptrq, [smpq - 4]
.tap8:
    vpbroadcastd m2, [coefsq + tapq*4]
    vpmulld m3, m2, [sptrq]
    vpaddd  m0, m0, m3
    sub     sptrq, 4
    inc     tapq
    cmp     tapq, orderq
    jl      .tap8

    vpsrad  m0, m0, xm7
    vmovdqu m3, [smpq]
    vpsubd  m3, m3, m0
    vmovdqu [resq], m3
    add     smpq, 32
    add     resq, 32
    sub     lenq, 8

.scalar:
    test    lenq, lenq
    jle     .ret
.sloop:
    xor     accd, accd
    xor     tapq, tapq
    lea     sptrq, [smpq - 4]
.stap:
    mov     cvald, [coefsq + tapq*4]
    imul    cvald, [sptrq]
    add     accd, cvald
    sub     sptrq, 4
    inc     tapq
    cmp     tapq, orderq
    jl      .stap
    vmovd   xm0, accd
    vpsrad  xm0, xm0, xm7
    vmovd   accd, xm0
    mov     cvald, [smpq]
    sub     cvald, accd
    mov     [resq], cvald
    add     smpq, 4
    add     resq, 4
    dec     lenq
    jg      .sloop
.ret:
    RET

; =============================================================================
; Clean-room LGPL-2.1+ FLAC LPC 32-bit datapath (64-bit exact FIR + clip) — AVX2
;
; void ff_flac_enc_lpc_32_avx2(int32_t *res, const int32_t *smp, int len,
;                              int order, const int32_t *coefs, int shift)
; =============================================================================
cglobal flac_enc_lpc_32, 6, 12, 13, res, smp, len, order, coefs, shift, i, tap, sptr, cval, acc, tmp
    movsxd  lenq, lend
    movsxd  orderq, orderd
    test    lenq, lenq
    jle     .ret

    mov     iq, orderq
    cmp     iq, lenq
    cmovg   iq, lenq
    xor     tapq, tapq
.warmup:
    cmp     tapq, iq
    jge     .warmup_done
    mov     cvald, [smpq + tapq*4]
    mov     [resq + tapq*4], cvald
    inc     tapq
    jmp     .warmup
.warmup_done:
    sub     lenq, orderq
    jle     .ret

    lea     resq, [resq + orderq*4]
    lea     smpq, [smpq + orderq*4]

    ; Constants for exact 64-bit arithmetic right shift + av_clipl_int32
    vmovdqa m8,  [pq_sign64]        ; 0x8000000000000000 x 4
    vmovd   xm12, shiftd            ; shift count (0..63)
    vpsrlq  m9,  m8,  xm12          ; (sign64 >> shift) x 4
    vmovdqa m10, [pq_min32]         ; INT32_MIN x 4
    vmovdqa m11, [pq_max32]         ; INT32_MAX x 4

.loop16:
    cmp     lenq, 16
    jl      .tail8
    vpxor   m0, m0, m0              ; even 0,2,4,6
    vpxor   m1, m1, m1              ; odd  1,3,5,7
    vpxor   m2, m2, m2              ; even 8,10,12,14
    vpxor   m3, m3, m3              ; odd  9,11,13,15
    xor     tapq, tapq
    lea     sptrq, [smpq - 4]
.tap16:
    vpbroadcastd m4, [coefsq + tapq*4]
    vmovdqu m5, [sptrq]
    vmovdqu m6, [sptrq + 32]
    vpmuldq m7, m5, m4
    vpaddq  m0, m0, m7
    vpsrlq  m5, m5, 32
    vpmuldq m5, m5, m4
    vpaddq  m1, m1, m5
    vpmuldq m7, m6, m4
    vpaddq  m2, m2, m7
    vpsrlq  m6, m6, 32
    vpmuldq m6, m6, m4
    vpaddq  m3, m3, m6
    sub     sptrq, 4
    inc     tapq
    cmp     tapq, orderq
    jl      .tap16

    ; Exact 64-bit arithmetic right shift + clamp to [INT32_MIN, INT32_MAX] + re-interleave
    ; Samples 0..7
    vpxor     m0, m0, m8
    vpxor     m1, m1, m8
    vpsrlq    m0, m0, xm12
    vpsrlq    m1, m1, xm12
    vpsubq    m0, m0, m9
    vpsubq    m1, m1, m9
    vpcmpgtq  m5, m0, m11
    vblendvpd m0, m0, m11, m5
    vpcmpgtq  m5, m10, m0
    vblendvpd m0, m0, m10, m5
    vpcmpgtq  m6, m1, m11
    vblendvpd m1, m1, m11, m6
    vpcmpgtq  m6, m10, m1
    vblendvpd m1, m1, m10, m6
    vpsllq    m1, m1, 32
    vpblendd  m0, m0, m1, 0xAA
    vmovdqu   m5, [smpq]
    vpsubd    m5, m5, m0
    vmovdqu   [resq], m5

    ; Samples 8..15
    vpxor     m2, m2, m8
    vpxor     m3, m3, m8
    vpsrlq    m2, m2, xm12
    vpsrlq    m3, m3, xm12
    vpsubq    m2, m2, m9
    vpsubq    m3, m3, m9
    vpcmpgtq  m5, m2, m11
    vblendvpd m2, m2, m11, m5
    vpcmpgtq  m5, m10, m2
    vblendvpd m2, m2, m10, m5
    vpcmpgtq  m6, m3, m11
    vblendvpd m3, m3, m11, m6
    vpcmpgtq  m6, m10, m3
    vblendvpd m3, m3, m10, m6
    vpsllq    m3, m3, 32
    vpblendd  m2, m2, m3, 0xAA
    vmovdqu   m6, [smpq + 32]
    vpsubd    m6, m6, m2
    vmovdqu   [resq + 32], m6

    add     smpq, 64
    add     resq, 64
    sub     lenq, 16
    jmp     .loop16

.tail8:
    cmp     lenq, 8
    jl      .scalar
    vpxor   m0, m0, m0
    vpxor   m1, m1, m1
    xor     tapq, tapq
    lea     sptrq, [smpq - 4]
.tap8:
    vpbroadcastd m4, [coefsq + tapq*4]
    vmovdqu m5, [sptrq]
    vpmuldq m7, m5, m4
    vpaddq  m0, m0, m7
    vpsrlq  m5, m5, 32
    vpmuldq m5, m5, m4
    vpaddq  m1, m1, m5
    sub     sptrq, 4
    inc     tapq
    cmp     tapq, orderq
    jl      .tap8

    vpxor     m0, m0, m8
    vpxor     m1, m1, m8
    vpsrlq    m0, m0, xm12
    vpsrlq    m1, m1, xm12
    vpsubq    m0, m0, m9
    vpsubq    m1, m1, m9
    vpcmpgtq  m5, m0, m11
    vblendvpd m0, m0, m11, m5
    vpcmpgtq  m5, m10, m0
    vblendvpd m0, m0, m10, m5
    vpcmpgtq  m6, m1, m11
    vblendvpd m1, m1, m11, m6
    vpcmpgtq  m6, m10, m1
    vblendvpd m1, m1, m10, m6
    vpsllq    m1, m1, 32
    vpblendd  m0, m0, m1, 0xAA
    vmovdqu   m5, [smpq]
    vpsubd    m5, m5, m0
    vmovdqu   [resq], m5

    add     smpq, 32
    add     resq, 32
    sub     lenq, 8

.scalar:
    test    lenq, lenq
    jle     .ret
.sloop:
    xor     accq, accq
    xor     tapq, tapq
    lea     sptrq, [smpq - 4]
.stap:
    movsxd  cvalq, dword [coefsq + tapq*4]
    movsxd  tmpq, dword [sptrq]
    imul    cvalq, tmpq
    add     accq, cvalq
    sub     sptrq, 4
    inc     tapq
    cmp     tapq, orderq
    jl      .stap
    ; Exact 64-bit arithmetic right shift + clamp via XMM (avoids touching rcx!)
    vmovq     xm0, accq
    vpxor     xm0, xm0, xm8
    vpsrlq    xm0, xm0, xm12
    vpsubq    xm0, xm0, xm9
    vpcmpgtq  xm5, xm0, xm11
    vblendvpd xm0, xm0, xm11, xm5
    vpcmpgtq  xm5, xm10, xm0
    vblendvpd xm0, xm0, xm10, xm5
    vmovd     accd, xm0
    mov       cvald, [smpq]
    sub       cvald, accd
    mov       [resq], cvald
    add       smpq, 4
    add       resq, 4
    dec       lenq
    jg        .sloop
.ret:
    RET

; =============================================================================
; Fused FLAC Rice top-level partition zigzag fold + 64-bit sum — AVX2
;
; void ff_flac_rice_sum_top_avx2(uint64_t *sums, const int32_t *res, int n,
;                                int pred_order, int pmax)
; =============================================================================
cglobal flac_rice_sum_top, 5, 11, 7, sums, res, n, pred, pmax, parts, psize, cnt, p, acc, tmp
    ; parts = 1 << pmax, psize = n >> pmax (avoid touching rcx until saved!)
    mov     tmpq, r0                ; save sums (r0 = rcx on Win64)
    mov     pq, r3                  ; save pred (r3 = rcx on Unix64)
    mov     ecx, pmaxd
    mov     partsd, 1
    shl     partsd, cl              ; parts = 1 << pmax
    mov     psized, nd
    shr     psized, cl              ; psize = n >> pmax
    mov     sumsq, tmpq
    mov     predq, pq

    movsxd  predq, predd
    movsxd  psizeq, psized
    movsxd  partsq, partsd
    lea     resq, [resq + predq*4]  ; res starts at &data[pred_order]
    mov     cntq, psizeq
    sub     cntq, predq             ; first partition count = psize - pred_order

    vpxor   m6, m6, m6              ; permanent zero

.part_loop:
    xor     accq, accq
    cmp     cntq, 16
    jl      .chk8

    vpxor   m0, m0, m0
    vpxor   m1, m1, m1
.loop16:
    vmovdqu m2, [resq]
    vmovdqu m3, [resq + 32]
    vpslld  m4, m2, 1
    vpsrad  m2, m2, 31
    vpxor   m2, m4, m2
    vpslld  m5, m3, 1
    vpsrad  m3, m3, 31
    vpxor   m3, m5, m3
    vpunpckldq m4, m2, m6
    vpunpckhdq m2, m2, m6
    vpaddq  m0, m0, m4
    vpaddq  m0, m0, m2
    vpunpckldq m5, m3, m6
    vpunpckhdq m3, m3, m6
    vpaddq  m1, m1, m5
    vpaddq  m1, m1, m3
    add     resq, 64
    sub     cntq, 16
    cmp     cntq, 16
    jge     .loop16

    vpaddq  m0, m0, m1
    vextracti128 xm1, m0, 1
    vpaddq  xm0, xm0, xm1
    vpsrldq xm1, xm0, 8
    vpaddq  xm0, xm0, xm1
    vmovq   accq, xm0

.chk8:
    cmp     cntq, 8
    jl      .chk4
    vmovdqu m2, [resq]
    vpslld  m4, m2, 1
    vpsrad  m2, m2, 31
    vpxor   m2, m4, m2
    vpunpckldq m4, m2, m6
    vpunpckhdq m2, m2, m6
    vpaddq  m2, m2, m4
    vextracti128 xm4, m2, 1
    vpaddq  xm2, xm2, xm4
    vpsrldq xm4, xm2, 8
    vpaddq  xm2, xm2, xm4
    vmovq   tmpq, xm2
    add     accq, tmpq
    add     resq, 32
    sub     cntq, 8

.chk4:
    cmp     cntq, 4
    jl      .scalar
    vmovdqu xm2, [resq]
    vpslld  xm4, xm2, 1
    vpsrad  xm2, xm2, 31
    vpxor   xm2, xm4, xm2
    vpunpckldq xm4, xm2, xm6
    vpunpckhdq xm2, xm2, xm6
    vpaddq  xm2, xm2, xm4
    vpsrldq xm4, xm2, 8
    vpaddq  xm2, xm2, xm4
    vmovq   tmpq, xm2
    add     accq, tmpq
    add     resq, 16
    sub     cntq, 4

.scalar:
    test    cntq, cntq
    jle     .store
.sloop:
    mov     tmpd, [resq]
    mov     pd, tmpd
    add     tmpd, tmpd
    sar     pd, 31
    xor     tmpd, pd                ; zero-extends 32-bit uint32 -> 64-bit tmpq!
    add     accq, tmpq
    add     resq, 4
    dec     cntq
    jg      .sloop

.store:
    mov     [sumsq], accq
    add     sumsq, 8
    mov     cntq, psizeq
    dec     partsq
    jg      .part_loop
    RET

; =============================================================================
; FLAC exact Rice bit count — AVX2
;
; uint64_t ff_flac_rice_count_exact_avx2(const int32_t *res, int n, int k)
; =============================================================================
cglobal flac_rice_count_exact, 3, 7, 8, res, n, k, unused_c, acc, tmp, rem
    movsxd  nq, nd
    test    nq, nq
    jle     .ret_zero

    ; Initial base = n * (1 + k)
    lea     accd, [kd + 1]
    movsxd  accq, accd
    imul    accq, nq

    vmovd   xm7, kd
    vpxor   m6, m6, m6
    mov     remq, nq

    cmp     remq, 16
    jl      .chk8
    vpxor   m0, m0, m0
    vpxor   m1, m1, m1
.loop16:
    vmovdqu m2, [resq]
    vmovdqu m3, [resq + 32]
    vpslld  m4, m2, 1
    vpsrad  m2, m2, 31
    vpxor   m2, m4, m2
    vpsrld  m2, m2, xm7
    vpslld  m5, m3, 1
    vpsrad  m3, m3, 31
    vpxor   m3, m5, m3
    vpsrld  m3, m3, xm7
    vpunpckldq m4, m2, m6
    vpunpckhdq m2, m2, m6
    vpaddq  m0, m0, m4
    vpaddq  m0, m0, m2
    vpunpckldq m5, m3, m6
    vpunpckhdq m3, m3, m6
    vpaddq  m1, m1, m5
    vpaddq  m1, m1, m3
    add     resq, 64
    sub     remq, 16
    cmp     remq, 16
    jge     .loop16

    vpaddq  m0, m0, m1
    vextracti128 xm1, m0, 1
    vpaddq  xm0, xm0, xm1
    vpsrldq xm1, xm0, 8
    vpaddq  xm0, xm0, xm1
    vmovq   tmpq, xm0
    add     accq, tmpq

.chk8:
    cmp     remq, 8
    jl      .scalar
    vmovdqu m2, [resq]
    vpslld  m4, m2, 1
    vpsrad  m2, m2, 31
    vpxor   m2, m4, m2
    vpsrld  m2, m2, xm7
    vpunpckldq m4, m2, m6
    vpunpckhdq m2, m2, m6
    vpaddq  m2, m2, m4
    vextracti128 xm4, m2, 1
    vpaddq  xm2, xm2, xm4
    vpsrldq xm4, xm2, 8
    vpaddq  xm2, xm2, xm4
    vmovq   tmpq, xm2
    add     accq, tmpq
    add     resq, 32
    sub     remq, 8

.scalar:
    test    remq, remq
    jle     .done
    ; Avoid clobbering live regs on BOTH Win64 (rcx=r0) and Unix64 (rcx=r3):
    ; r1 (n) and r2 (k) are never rcx; r4 (acc), r5 (tmp), r6 (rem) are never rcx.
    mov     nd, kd
    mov     kq, resq
    mov     ecx, nd
.sloop:
    mov     tmpd, [kq]
    mov     nd, tmpd
    add     tmpd, tmpd
    sar     nd, 31
    xor     tmpd, nd
    shr     tmpd, cl
    add     accq, tmpq
    add     kq, 4
    dec     remq
    jg      .sloop

.done:
    mov     rax, accq
    RET
.ret_zero:
    xor     eax, eax
    RET

; =============================================================================
; Stereo mode 2nd-order residual abs-sum estimator (bps < 30) — AVX2
;
; void ff_flac_estimate_stereo_sums_avx2(const int32_t *left, const int32_t *right,
;                                        int n, uint64_t sum[4])
; =============================================================================
cglobal flac_estimate_stereo_sums, 4, 9, 12, left, right, n, sum, i, lt, rt, tmp, val
    movsxd  nq, nd
    xor     valq, valq
    mov     [sumq +  0], valq
    mov     [sumq +  8], valq
    mov     [sumq + 16], valq
    mov     [sumq + 24], valq
    sub     nq, 2
    jle     .ret

    vpxor   m0, m0, m0              ; sum[0] (|lt|)
    vpxor   m1, m1, m1              ; sum[1] (|rt|)
    vpxor   m2, m2, m2              ; sum[2] (|(lt+rt)>>1|)
    vpxor   m3, m3, m3              ; sum[3] (|lt-rt|)
    vpxor   m11, m11, m11           ; zero
    xor     iq, iq

    cmp     nq, 8
    jl      .scalar
.loop8:
    ; lt = left[i+2] - 2*left[i+1] + left[i]
    vmovdqu m4, [leftq + iq*4 + 8]
    vmovdqu m5, [leftq + iq*4 + 4]
    vpaddd  m4, m4, [leftq + iq*4]
    vpslld  m5, m5, 1
    vpsubd  m4, m4, m5              ; lt

    ; rt = right[i+2] - 2*right[i+1] + right[i]
    vmovdqu m6, [rightq + iq*4 + 8]
    vmovdqu m7, [rightq + iq*4 + 4]
    vpaddd  m6, m6, [rightq + iq*4]
    vpslld  m7, m7, 1
    vpsubd  m6, m6, m7              ; rt

    vpaddd  m8, m4, m6
    vpsrad  m8, m8, 1               ; (lt + rt) >> 1
    vpsubd  m9, m4, m6              ; lt - rt

    vpabsd  m4, m4
    vpabsd  m6, m6
    vpabsd  m8, m8
    vpabsd  m9, m9

    vpunpckldq m10, m4, m11
    vpunpckhdq m4,  m4, m11
    vpaddq  m0, m0, m10
    vpaddq  m0, m0, m4

    vpunpckldq m10, m6, m11
    vpunpckhdq m6,  m6, m11
    vpaddq  m1, m1, m10
    vpaddq  m1, m1, m6

    vpunpckldq m10, m8, m11
    vpunpckhdq m8,  m8, m11
    vpaddq  m2, m2, m10
    vpaddq  m2, m2, m8

    vpunpckldq m10, m9, m11
    vpunpckhdq m9,  m9, m11
    vpaddq  m3, m3, m10
    vpaddq  m3, m3, m9

    add     iq, 8
    lea     tmpq, [iq + 8]
    cmp     tmpq, nq
    jle     .loop8

    ; Reduce m0..m3 into sum[0..3]
%assign k 0
%rep 4
    vextracti128 xm4, m %+ k, 1
    vpaddq  xm %+ k, xm %+ k, xm4
    vpsrldq xm4, xm %+ k, 8
    vpaddq  xm %+ k, xm %+ k, xm4
    vmovq   [sumq + k*8], xm %+ k
%assign k k+1
%endrep

.scalar:
    cmp     iq, nq
    jge     .ret
.sloop:
    mov     ltd, [leftq + iq*4 + 8]
    mov     tmpd, [leftq + iq*4 + 4]
    add     ltd, [leftq + iq*4]
    add     tmpd, tmpd
    sub     ltd, tmpd               ; lt

    mov     rtd, [rightq + iq*4 + 8]
    mov     tmpd, [rightq + iq*4 + 4]
    add     rtd, [rightq + iq*4]
    add     tmpd, tmpd
    sub     rtd, tmpd               ; rt

    ; sum[0] += |lt|
    mov     vald, ltd
    mov     tmpd, vald
    sar     tmpd, 31
    xor     vald, tmpd
    sub     vald, tmpd
    add     [sumq + 0], valq

    ; sum[1] += |rt|
    mov     vald, rtd
    mov     tmpd, vald
    sar     tmpd, 31
    xor     vald, tmpd
    sub     vald, tmpd
    add     [sumq + 8], valq

    ; sum[2] += |(lt+rt)>>1|
    lea     vald, [ltd + rtd]
    sar     vald, 1
    mov     tmpd, vald
    sar     tmpd, 31
    xor     vald, tmpd
    sub     vald, tmpd
    add     [sumq + 16], valq

    ; sum[3] += |lt-rt|
    mov     vald, ltd
    sub     vald, rtd
    mov     tmpd, vald
    sar     tmpd, 31
    xor     vald, tmpd
    sub     vald, tmpd
    add     [sumq + 24], valq

    inc     iq
    cmp     iq, nq
    jl      .sloop
.ret:
    RET

; =============================================================================
; FLAC stereo decorrelation (LEFT_SIDE=1, RIGHT_SIDE=2, MID_SIDE=3) — AVX2
;
; void ff_flac_decorrelate_stereo_avx2(int32_t *left, int32_t *right,
;                                      int n, int ch_mode)
; =============================================================================
cglobal flac_decorrelate_stereo, 4, 6, 4, left, right, n, mode, i, tmp
    movsxd  nq, nd
    test    nq, nq
    jle     .ret
    xor     iq, iq
    cmp     moded, 3
    je      .mid_side
    cmp     moded, 2
    je      .right_side

    ; LEFT_SIDE (1): right[i] = left[i] - right[i]
.ls_loop16:
    lea     tmpq, [iq + 16]
    cmp     tmpq, nq
    jg      .ls_scalar
    vmovdqu m0, [leftq + iq*4]
    vmovdqu m1, [leftq + iq*4 + 32]
    vpsubd  m0, m0, [rightq + iq*4]
    vpsubd  m1, m1, [rightq + iq*4 + 32]
    vmovdqu [rightq + iq*4], m0
    vmovdqu [rightq + iq*4 + 32], m1
    add     iq, 16
    jmp     .ls_loop16
.ls_scalar:
    cmp     iq, nq
    jge     .ret
    mov     tmpd, [leftq + iq*4]
    sub     tmpd, [rightq + iq*4]
    mov     [rightq + iq*4], tmpd
    inc     iq
    jmp     .ls_scalar

    ; RIGHT_SIDE (2): left[i] = left[i] - right[i]
.right_side:
.rs_loop16:
    lea     tmpq, [iq + 16]
    cmp     tmpq, nq
    jg      .rs_scalar
    vmovdqu m0, [leftq + iq*4]
    vmovdqu m1, [leftq + iq*4 + 32]
    vpsubd  m0, m0, [rightq + iq*4]
    vpsubd  m1, m1, [rightq + iq*4 + 32]
    vmovdqu [leftq + iq*4], m0
    vmovdqu [leftq + iq*4 + 32], m1
    add     iq, 16
    jmp     .rs_loop16
.rs_scalar:
    cmp     iq, nq
    jge     .ret
    mov     tmpd, [leftq + iq*4]
    sub     tmpd, [rightq + iq*4]
    mov     [leftq + iq*4], tmpd
    inc     iq
    jmp     .rs_scalar

    ; MID_SIDE (3): tmp = left[i]; left[i] = (tmp + right[i]) >> 1; right[i] = tmp - right[i]
.mid_side:
.ms_loop16:
    lea     tmpq, [iq + 16]
    cmp     tmpq, nq
    jg      .ms_scalar
    vmovdqu m0, [leftq + iq*4]
    vmovdqu m1, [rightq + iq*4]
    vmovdqu m2, [leftq + iq*4 + 32]
    vmovdqu m3, [rightq + iq*4 + 32]
    vpaddd  m0, m0, m1
    vpsrad  m0, m0, 1
    vpaddd  m2, m2, m3
    vpsrad  m2, m2, 1
    vmovdqu m1, [leftq + iq*4]
    vmovdqu m3, [leftq + iq*4 + 32]
    vpsubd  m1, m1, [rightq + iq*4]
    vpsubd  m3, m3, [rightq + iq*4 + 32]
    vmovdqu [leftq + iq*4], m0
    vmovdqu [leftq + iq*4 + 32], m2
    vmovdqu [rightq + iq*4], m1
    vmovdqu [rightq + iq*4 + 32], m3
    add     iq, 16
    jmp     .ms_loop16
.ms_scalar:
    cmp     iq, nq
    jge     .ret
    mov     tmpd, [leftq + iq*4]
    mov     moded, [rightq + iq*4]
    lea     eax, [tmpd + moded]
    sar     eax, 1
    sub     tmpd, moded
    mov     [leftq + iq*4], eax
    mov     [rightq + iq*4], tmpd
    inc     iq
    jmp     .ms_scalar
.ret:
    RET

; =============================================================================
; FLAC fixed predictor residual encoder (orders 0..4) — AVX2
;
; void ff_flac_encode_residual_fixed_avx2(int32_t *res, const int32_t *smp,
;                                         int n, int order)
; =============================================================================
cglobal flac_encode_residual_fixed, 4, 7, 6, res, smp, n, order, i, tmp, t2
    movsxd  nq, nd
    movsxd  orderq, orderd
    test    nq, nq
    jle     .ret

    ; Copy warm-up samples
    mov     tmpq, orderq
    cmp     tmpq, nq
    cmovg   tmpq, nq
    xor     iq, iq
.warmup:
    cmp     iq, tmpq
    jge     .warmup_done
    mov     t2d, [smpq + iq*4]
    mov     [resq + iq*4], t2d
    inc     iq
    jmp     .warmup
.warmup_done:
    cmp     iq, nq
    jge     .ret

    cmp     orderd, 1
    je      .ord1
    cmp     orderd, 2
    je      .ord2
    cmp     orderd, 3
    je      .ord3
    cmp     orderd, 4
    je      .ord4

    ; order == 0: copy
.ord0_v:
    lea     tmpq, [iq + 16]
    cmp     tmpq, nq
    jg      .ord0_s
    vmovdqu m0, [smpq + iq*4]
    vmovdqu m1, [smpq + iq*4 + 32]
    vmovdqu [resq + iq*4], m0
    vmovdqu [resq + iq*4 + 32], m1
    add     iq, 16
    jmp     .ord0_v
.ord0_s:
    cmp     iq, nq
    jge     .ret
    mov     t2d, [smpq + iq*4]
    mov     [resq + iq*4], t2d
    inc     iq
    jmp     .ord0_s

    ; order == 1: res[i] = smp[i] - smp[i-1]
.ord1:
.ord1_v:
    lea     tmpq, [iq + 16]
    cmp     tmpq, nq
    jg      .ord1_s
    vmovdqu m0, [smpq + iq*4]
    vmovdqu m1, [smpq + iq*4 + 32]
    vpsubd  m0, m0, [smpq + iq*4 - 4]
    vpsubd  m1, m1, [smpq + iq*4 + 28]
    vmovdqu [resq + iq*4], m0
    vmovdqu [resq + iq*4 + 32], m1
    add     iq, 16
    jmp     .ord1_v
.ord1_s:
    cmp     iq, nq
    jge     .ret
    mov     t2d, [smpq + iq*4]
    sub     t2d, [smpq + iq*4 - 4]
    mov     [resq + iq*4], t2d
    inc     iq
    jmp     .ord1_s

    ; order == 2: res[i] = smp[i] - 2*smp[i-1] + smp[i-2]
.ord2:
.ord2_v:
    lea     tmpq, [iq + 8]
    cmp     tmpq, nq
    jg      .ord2_s
    vmovdqu m0, [smpq + iq*4]
    vmovdqu m1, [smpq + iq*4 - 4]
    vpaddd  m0, m0, [smpq + iq*4 - 8]
    vpslld  m1, m1, 1
    vpsubd  m0, m0, m1
    vmovdqu [resq + iq*4], m0
    add     iq, 8
    jmp     .ord2_v
.ord2_s:
    cmp     iq, nq
    jge     .ret
    mov     t2d, [smpq + iq*4]
    add     t2d, [smpq + iq*4 - 8]
    mov     orderd, [smpq + iq*4 - 4]
    add     orderd, orderd
    sub     t2d, orderd
    mov     [resq + iq*4], t2d
    inc     iq
    jmp     .ord2_s

    ; order == 3: res[i] = (smp[i] - smp[i-3]) + 3*(smp[i-2] - smp[i-1])
.ord3:
.ord3_v:
    lea     tmpq, [iq + 8]
    cmp     tmpq, nq
    jg      .ord3_s
    vmovdqu m0, [smpq + iq*4]
    vpsubd  m0, m0, [smpq + iq*4 - 12]
    vmovdqu m1, [smpq + iq*4 - 8]
    vpsubd  m1, m1, [smpq + iq*4 - 4]
    vpslld  m2, m1, 1
    vpaddd  m1, m1, m2              ; 3*(smp[i-2] - smp[i-1])
    vpaddd  m0, m0, m1
    vmovdqu [resq + iq*4], m0
    add     iq, 8
    jmp     .ord3_v
.ord3_s:
    cmp     iq, nq
    jge     .ret
    mov     t2d, [smpq + iq*4]
    sub     t2d, [smpq + iq*4 - 12]
    mov     orderd, [smpq + iq*4 - 8]
    sub     orderd, [smpq + iq*4 - 4]
    lea     orderd, [orderd + orderd*2]
    add     t2d, orderd
    mov     [resq + iq*4], t2d
    inc     iq
    jmp     .ord3_s

    ; order == 4: (smp[i] + smp[i-4]) - 4*(smp[i-1] + smp[i-3]) + 6*smp[i-2]
.ord4:
.ord4_v:
    lea     tmpq, [iq + 8]
    cmp     tmpq, nq
    jg      .ord4_s
    vmovdqu m0, [smpq + iq*4]
    vpaddd  m0, m0, [smpq + iq*4 - 16]
    vmovdqu m1, [smpq + iq*4 - 4]
    vpaddd  m1, m1, [smpq + iq*4 - 12]
    vpslld  m1, m1, 2
    vpsubd  m0, m0, m1
    vmovdqu m2, [smpq + iq*4 - 8]
    vpslld  m3, m2, 1               ; 2*x
    vpslld  m2, m2, 2               ; 4*x
    vpaddd  m2, m2, m3              ; 6*x
    vpaddd  m0, m0, m2
    vmovdqu [resq + iq*4], m0
    add     iq, 8
    jmp     .ord4_v
.ord4_s:
    cmp     iq, nq
    jge     .ret
    mov     t2d, [smpq + iq*4]
    add     t2d, [smpq + iq*4 - 16]
    mov     orderd, [smpq + iq*4 - 4]
    add     orderd, [smpq + iq*4 - 12]
    shl     orderd, 2
    sub     t2d, orderd
    mov     orderd, [smpq + iq*4 - 8]
    imul    orderd, 6
    add     t2d, orderd
    mov     [resq + iq*4], t2d
    inc     iq
    jmp     .ord4_s
.ret:
    RET

; =============================================================================
; Pack S32 (top 24 bits) to packed S24LE — AVX2 (16 samples -> 48 bytes/iter)
;
; void ff_flac_pack_s32_to_s24le_avx2(uint8_t *dst, const int32_t *src, int n)
; =============================================================================
cglobal flac_pack_s32_to_s24le, 3, 5, 6, dst, src, n, rem, tmp
    movsxd  remq, nd
    test    remq, remq
    jle     .ret
    vmovdqa m5, [pb_s32_to_s24]

.loop16:
    cmp     remq, 16
    jl      .tail4
    vmovdqu m0, [srcq]
    vmovdqu m1, [srcq + 32]
    vpshufb m0, m0, m5              ; lane0: 12B+4Z | lane1: 12B+4Z
    vpshufb m1, m1, m5              ; lane2: 12B+4Z | lane3: 12B+4Z
    vextracti128 xm2, m0, 1         ; L1 (12B)
    vextracti128 xm3, m1, 1         ; L3 (12B)
    ; Pack 4x12B -> 3x16B exact stores (zero overwrite past 48 bytes!)
    ; out0 = L0[0..11] | L1[0..3]
    vpslldq xm4, xm2, 12
    vpor    xm0, xm0, xm4
    vmovdqu [dstq], xm0
    ; out1 = L1[4..11] | L2[0..7]
    vpsrldq xm2, xm2, 4             ; L1[4..11] in low 8B
    vpslldq xm4, xm1, 8             ; L2[0..7] in high 8B
    vpor    xm2, xm2, xm4
    vmovdqu [dstq + 16], xm2
    ; out2 = L2[8..11] | L3[0..11]
    vpsrldq xm1, xm1, 8             ; L2[8..11] in low 4B
    vpslldq xm3, xm3, 4             ; L3[0..11] in bytes 4..15
    vpor    xm1, xm1, xm3
    vmovdqu [dstq + 32], xm1

    add     srcq, 64
    add     dstq, 48
    sub     remq, 16
    jmp     .loop16

.tail4:
    cmp     remq, 4
    jl      .scalar
    vmovdqu xm0, [srcq]
    vpshufb xm0, xm0, xm5
    vmovq   [dstq], xm0
    vpextrd [dstq + 8], xm0, 2
    add     srcq, 16
    add     dstq, 12
    sub     remq, 4
    jmp     .tail4

.scalar:
    test    remq, remq
    jle     .ret
.sloop:
    mov     tmpd, [srcq]
    shr     tmpd, 8
    mov     [dstq], tmpw
    shr     tmpd, 16
    mov     [dstq + 2], tmpb
    add     srcq, 4
    add     dstq, 3
    dec     remq
    jg      .sloop
.ret:
    RET
%endif ; HAVE_AVX2_EXTERNAL

; =============================================================================
; Clean-room LGPL-2.1+ FLAC LPC 16 & 32 — AVX-512F (32 samples/iter!)
; =============================================================================
%if HAVE_AVX512_EXTERNAL
INIT_ZMM avx512
cglobal flac_enc_lpc_16, 6, 11, 8, res, smp, len, order, coefs, shift, i, tap, sptr, cval, acc
    movsxd  lenq, lend
    movsxd  orderq, orderd
    test    lenq, lenq
    jle     .ret

    mov     iq, orderq
    cmp     iq, lenq
    cmovg   iq, lenq
    xor     tapq, tapq
.warmup:
    cmp     tapq, iq
    jge     .warmup_done
    mov     cvald, [smpq + tapq*4]
    mov     [resq + tapq*4], cvald
    inc     tapq
    jmp     .warmup
.warmup_done:
    sub     lenq, orderq
    jle     .ret

    lea     resq, [resq + orderq*4]
    lea     smpq, [smpq + orderq*4]
    vmovd   xm7, shiftd

.loop32:
    cmp     lenq, 32
    jl      .tail16
    vpxord  m0, m0, m0
    vpxord  m1, m1, m1
    xor     tapq, tapq
    lea     sptrq, [smpq - 4]
.tap32:
    vpbroadcastd m2, [coefsq + tapq*4]
    vpmulld m3, m2, [sptrq]
    vpmulld m4, m2, [sptrq + 64]
    vpaddd  m0, m0, m3
    vpaddd  m1, m1, m4
    sub     sptrq, 4
    inc     tapq
    cmp     tapq, orderq
    jl      .tap32

    vpsrad    m0, m0, xm7
    vpsrad    m1, m1, xm7
    vmovdqu32 m3, [smpq]
    vmovdqu32 m4, [smpq + 64]
    vpsubd    m3, m3, m0
    vpsubd    m4, m4, m1
    vmovdqu32 [resq], m3
    vmovdqu32 [resq + 64], m4
    add     smpq, 128
    add     resq, 128
    sub     lenq, 32
    jmp     .loop32

.tail16:
    cmp     lenq, 16
    jl      .scalar
    vpxord  m0, m0, m0
    xor     tapq, tapq
    lea     sptrq, [smpq - 4]
.tap16:
    vpbroadcastd m2, [coefsq + tapq*4]
    vpmulld m3, m2, [sptrq]
    vpaddd  m0, m0, m3
    sub     sptrq, 4
    inc     tapq
    cmp     tapq, orderq
    jl      .tap16

    vpsrad    m0, m0, xm7
    vmovdqu32 m3, [smpq]
    vpsubd    m3, m3, m0
    vmovdqu32 [resq], m3
    add     smpq, 64
    add     resq, 64
    sub     lenq, 16

.scalar:
    test    lenq, lenq
    jle     .ret
.sloop:
    xor     accd, accd
    xor     tapq, tapq
    lea     sptrq, [smpq - 4]
.stap:
    mov     cvald, [coefsq + tapq*4]
    imul    cvald, [sptrq]
    add     accd, cvald
    sub     sptrq, 4
    inc     tapq
    cmp     tapq, orderq
    jl      .stap
    vmovd   xm0, accd
    vpsrad  xm0, xm0, xm7
    vmovd   accd, xm0
    mov     cvald, [smpq]
    sub     cvald, accd
    mov     [resq], cvald
    add     smpq, 4
    add     resq, 4
    dec     lenq
    jg      .sloop
.ret:
    RET

; Clean-room LGPL-2.1+ FLAC LPC 32-bit datapath — AVX-512F (32 samples/iter!)
cglobal flac_enc_lpc_32, 6, 12, 11, res, smp, len, order, coefs, shift, i, tap, sptr, cval, acc, tmp
    movsxd  lenq, lend
    movsxd  orderq, orderd
    test    lenq, lenq
    jle     .ret

    mov     iq, orderq
    cmp     iq, lenq
    cmovg   iq, lenq
    xor     tapq, tapq
.warmup:
    cmp     tapq, iq
    jge     .warmup_done
    mov     cvald, [smpq + tapq*4]
    mov     [resq + tapq*4], cvald
    inc     tapq
    jmp     .warmup
.warmup_done:
    sub     lenq, orderq
    jle     .ret

    lea     resq, [resq + orderq*4]
    lea     smpq, [smpq + orderq*4]

    vmovdqa64 m8, [pq_min32]
    vmovdqa64 m9, [pq_max32]
    vmovd     xm10, shiftd
    mov       eax, 0xAAAA
    kmovw     k1, eax               ; odd int32 lane mask for merge

.loop32:
    cmp     lenq, 32
    jl      .tail16
    vpxorq  m0, m0, m0              ; samples 0..15 even
    vpxorq  m1, m1, m1              ; samples 0..15 odd
    vpxorq  m2, m2, m2              ; samples 16..31 even
    vpxorq  m3, m3, m3              ; samples 16..31 odd
    xor     tapq, tapq
    lea     sptrq, [smpq - 4]
.tap32:
    vpbroadcastd m4, [coefsq + tapq*4]
    vmovdqu32 m5, [sptrq]
    vmovdqu32 m6, [sptrq + 64]
    vpmuldq m7, m5, m4
    vpaddq  m0, m0, m7
    vpsrlq  m5, m5, 32
    vpmuldq m5, m5, m4
    vpaddq  m1, m1, m5
    vpmuldq m7, m6, m4
    vpaddq  m2, m2, m7
    vpsrlq  m6, m6, 32
    vpmuldq m6, m6, m4
    vpaddq  m3, m3, m6
    sub     sptrq, 4
    inc     tapq
    cmp     tapq, orderq
    jl      .tap32

    ; Native 64-bit arithmetic right shift + exact clamp + 1-op masked merge!
    vpsraq    m0, m0, xm10
    vpsraq    m1, m1, xm10
    vpminsq   m0, m0, m9
    vpmaxsq   m0, m0, m8
    vpminsq   m1, m1, m9
    vpmaxsq   m1, m1, m8
    vpsllq    m1, m1, 32
    vmovdqa32 m0{k1}, m1
    vmovdqu32 m5, [smpq]
    vpsubd    m5, m5, m0
    vmovdqu32 [resq], m5

    vpsraq    m2, m2, xm10
    vpsraq    m3, m3, xm10
    vpminsq   m2, m2, m9
    vpmaxsq   m2, m2, m8
    vpminsq   m3, m3, m9
    vpmaxsq   m3, m3, m8
    vpsllq    m3, m3, 32
    vmovdqa32 m2{k1}, m3
    vmovdqu32 m6, [smpq + 64]
    vpsubd    m6, m6, m2
    vmovdqu32 [resq + 64], m6

    add     smpq, 128
    add     resq, 128
    sub     lenq, 32
    jmp     .loop32

.tail16:
    cmp     lenq, 16
    jl      .scalar
    vpxorq  m0, m0, m0
    vpxorq  m1, m1, m1
    xor     tapq, tapq
    lea     sptrq, [smpq - 4]
.tap16:
    vpbroadcastd m4, [coefsq + tapq*4]
    vmovdqu32 m5, [sptrq]
    vpmuldq m7, m5, m4
    vpaddq  m0, m0, m7
    vpsrlq  m5, m5, 32
    vpmuldq m5, m5, m4
    vpaddq  m1, m1, m5
    sub     sptrq, 4
    inc     tapq
    cmp     tapq, orderq
    jl      .tap16

    vpsraq    m0, m0, xm10
    vpsraq    m1, m1, xm10
    vpminsq   m0, m0, m9
    vpmaxsq   m0, m0, m8
    vpminsq   m1, m1, m9
    vpmaxsq   m1, m1, m8
    vpsllq    m1, m1, 32
    vmovdqa32 m0{k1}, m1
    vmovdqu32 m5, [smpq]
    vpsubd    m5, m5, m0
    vmovdqu32 [resq], m5

    add     smpq, 64
    add     resq, 64
    sub     lenq, 16

.scalar:
    test    lenq, lenq
    jle     .ret
.sloop:
    xor     accq, accq
    xor     tapq, tapq
    lea     sptrq, [smpq - 4]
.stap:
    movsxd  cvalq, dword [coefsq + tapq*4]
    movsxd  tmpq, dword [sptrq]
    imul    cvalq, tmpq
    add     accq, cvalq
    sub     sptrq, 4
    inc     tapq
    cmp     tapq, orderq
    jl      .stap
    vmovq   xm0, accq
    vpsraq  m0, m0, xm10
    vpminsq m0, m0, m9
    vpmaxsq m0, m0, m8
    vmovd   accd, xm0
    mov     cvald, [smpq]
    sub     cvald, accd
    mov     [resq], cvald
    add     smpq, 4
    add     resq, 4
    dec     lenq
    jg      .sloop
.ret:
    RET
%endif ; HAVE_AVX512_EXTERNAL

%endif ; ARCH_X86_64
