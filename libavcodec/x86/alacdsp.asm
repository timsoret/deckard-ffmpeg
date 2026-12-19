;******************************************************************************
;* ALAC DSP SIMD optimizations
;*
;* Copyright (C) 2015 James Almer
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

SECTION .text

INIT_XMM sse4
%if ARCH_X86_64
cglobal alac_decorrelate_stereo, 2, 5, 8, buf0, len, shift, weight, buf1
%else
cglobal alac_decorrelate_stereo, 2, 3, 8, buf0, len, shift, weight
%define  buf1q  r2q
%endif
    movd    m6, shiftm
    movd    m7, weightm
    SPLATD  m7
    shl   lend, 2
    mov  buf1q, [buf0q + gprsize]
    mov  buf0q, [buf0q]
    add  buf1q, lenq
    add  buf0q, lenq
    neg  lenq

align 16
.loop:
    mova    m0, [buf0q + lenq]
    mova    m1, [buf0q + lenq + mmsize]
    mova    m2, [buf1q + lenq]
    mova    m3, [buf1q + lenq + mmsize]
    pmulld  m4, m2, m7
    pmulld  m5, m3, m7
    psrad   m4, m6
    psrad   m5, m6
    psubd   m0, m4
    psubd   m1, m5
    paddd   m2, m0
    paddd   m3, m1
    mova [buf1q + lenq], m0
    mova [buf1q + lenq + mmsize], m1
    mova [buf0q + lenq], m2
    mova [buf0q + lenq + mmsize], m3

    add   lenq, mmsize*2
    jl .loop
    RET

INIT_XMM sse2
cglobal alac_append_extra_bits_stereo, 2, 5, 5, buf0, exbuf0, buf1, exbuf1, len
    movifnidn lend, lenm
    movd      m4, r2m ; exbits
    shl     lend, 2
    mov    buf1q, [buf0q + gprsize]
    mov    buf0q, [buf0q]
    mov  exbuf1q, [exbuf0q + gprsize]
    mov  exbuf0q, [exbuf0q]
    add    buf1q, lenq
    add    buf0q, lenq
    add  exbuf1q, lenq
    add  exbuf0q, lenq
    neg lenq

align 16
.loop:
    mova      m0, [buf0q + lenq]
    mova      m1, [buf0q + lenq + mmsize]
    pslld     m0, m4
    pslld     m1, m4
    mova      m2, [buf1q + lenq]
    mova      m3, [buf1q + lenq + mmsize]
    pslld     m2, m4
    pslld     m3, m4
    por       m0, [exbuf0q + lenq]
    por       m1, [exbuf0q + lenq + mmsize]
    por       m2, [exbuf1q + lenq]
    por       m3, [exbuf1q + lenq + mmsize]
    mova [buf0q + lenq         ], m0
    mova [buf0q + lenq + mmsize], m1
    mova [buf1q + lenq         ], m2
    mova [buf1q + lenq + mmsize], m3

    add     lenq, mmsize*2
    jl .loop
    RET


%if ARCH_X86_64
cglobal alac_append_extra_bits_mono, 2, 5, 3, buf, exbuf, exbits, ch, len
%else
cglobal alac_append_extra_bits_mono, 2, 3, 3, buf, exbuf, len
%define exbitsm r2m
%endif
    movifnidn lend, r4m
    movd     m2, exbitsm
    shl    lend, 2
    mov    bufq, [bufq]
    mov  exbufq, [exbufq]
    add    bufq, lenq
    add  exbufq, lenq
    neg lenq

align 16
.loop:
    mova      m0, [bufq + lenq]
    mova      m1, [bufq + lenq + mmsize]
    pslld     m0, m2
    pslld     m1, m2
    por       m0, [exbufq + lenq]
    por       m1, [exbufq + lenq + mmsize]
    mova [bufq + lenq], m0
    mova [bufq + lenq + mmsize], m1

    add     lenq, mmsize*2
    jl .loop
    RET

%if HAVE_AVX2_EXTERNAL

SECTION_RODATA 32

align 32
pq_alac_idx_even: dq 1, 3, 5, 7
pq_alac_idx_odd:  dq 2, 4, 6, 8
pd_alac_mask5:    dd -1, -1, -1, -1, -1,  0,  0,  0
pd_alac_mask6:    dd -1, -1, -1, -1, -1, -1,  0,  0
pd_alac_mask7:    dd -1, -1, -1, -1, -1, -1, -1,  0

SECTION .text

INIT_YMM avx2

%if ARCH_X86_64

cglobal alac_decorrelate_stereo, 2, 9, 8, buf0, len, shift, weight, buf1, cnt, a, b, t
    movifnidn shiftd, shiftm
    movifnidn weightd, weightm
    vmovd        xm6, shiftd
    vmovd        xm7, weightd
    vpbroadcastd  m7, xm7
    mov        buf1q, [buf0q + gprsize]
    mov        buf0q, [buf0q]
    cmp         lend, 16
    jl .loop8_chk
ALIGN 16
.loop16:
    vmovdqu       m0, [buf0q]
    vmovdqu       m1, [buf0q + 32]
    vmovdqu       m2, [buf1q]
    vmovdqu       m3, [buf1q + 32]
    vpmulld       m4, m2, m7
    vpmulld       m5, m3, m7
    vpsrad        m4, m4, xm6
    vpsrad        m5, m5, xm6
    vpsubd        m0, m0, m4
    vpsubd        m1, m1, m5
    vpaddd        m2, m2, m0
    vpaddd        m3, m3, m1
    vmovdqu  [buf1q],      m0
    vmovdqu  [buf1q + 32], m1
    vmovdqu  [buf0q],      m2
    vmovdqu  [buf0q + 32], m3
    add        buf0q, 64
    add        buf1q, 64
    sub         lend, 16
    cmp         lend, 16
    jge .loop16
.loop8_chk:
    cmp         lend, 8
    jl .tail
.loop8:
    vmovdqu       m0, [buf0q]
    vmovdqu       m2, [buf1q]
    vpmulld       m4, m2, m7
    vpsrad        m4, m4, xm6
    vpsubd        m0, m0, m4
    vpaddd        m2, m2, m0
    vmovdqu  [buf1q], m0
    vmovdqu  [buf0q], m2
    add        buf0q, 32
    add        buf1q, 32
    sub         lend, 8
.tail:
    test        lend, lend
    jle .done
    ; Save buf0 (r0=rcx on win64) and weight (r3=rcx on unix64) before setting ecx=shift
    mov         cntd, lend
    mov           aq, buf0q
    mov           bd, weightd
    mov          ecx, shiftd
.tail_loop:
    mov        lend, [aq]
    mov      shiftd, [buf1q]
    mov          td, shiftd
    imul         td, bd
    sar          td, cl
    sub        lend, td
    add      shiftd, lend
    mov     [buf1q], lend
    mov        [aq], shiftd
    add          aq, 4
    add       buf1q, 4
    dec        cntd
    jg .tail_loop
.done:
    RET

cglobal alac_append_extra_bits_stereo, 2, 8, 5, buf0, exbuf0, buf1, exbuf1, len, exbits, ptr0, cnt
    movifnidn   lend, lenm
    mov      exbitsd, r2m
    vmovd        xm4, exbitsd
    mov        buf1q, [buf0q + gprsize]
    mov        buf0q, [buf0q]
    mov      exbuf1q, [exbuf0q + gprsize]
    mov      exbuf0q, [exbuf0q]
    cmp         lend, 16
    jl .loop8_chk
ALIGN 16
.loop16:
    vmovdqu       m0, [buf0q]
    vmovdqu       m1, [buf0q + 32]
    vpslld        m0, m0, xm4
    vpslld        m1, m1, xm4
    vmovdqu       m2, [buf1q]
    vmovdqu       m3, [buf1q + 32]
    vpslld        m2, m2, xm4
    vpslld        m3, m3, xm4
    vpor          m0, m0, [exbuf0q]
    vpor          m1, m1, [exbuf0q + 32]
    vpor          m2, m2, [exbuf1q]
    vpor          m3, m3, [exbuf1q + 32]
    vmovdqu  [buf0q],      m0
    vmovdqu  [buf0q + 32], m1
    vmovdqu  [buf1q],      m2
    vmovdqu  [buf1q + 32], m3
    add        buf0q, 64
    add        buf1q, 64
    add      exbuf0q, 64
    add      exbuf1q, 64
    sub         lend, 16
    cmp         lend, 16
    jge .loop16
.loop8_chk:
    cmp         lend, 8
    jl .tail
.loop8:
    vmovdqu       m0, [buf0q]
    vmovdqu       m2, [buf1q]
    vpslld        m0, m0, xm4
    vpslld        m2, m2, xm4
    vpor          m0, m0, [exbuf0q]
    vpor          m2, m2, [exbuf1q]
    vmovdqu  [buf0q], m0
    vmovdqu  [buf1q], m2
    add        buf0q, 32
    add        buf1q, 32
    add      exbuf0q, 32
    add      exbuf1q, 32
    sub         lend, 8
.tail:
    test        lend, lend
    jle .done
    ; Save buf0 (r0=rcx on win64) and exbuf1 (r3=rcx on unix64)
    mov        ptr0q, buf0q
    mov         cntd, lend
    mov         lenq, exbuf1q
    mov          ecx, exbitsd
.tail_loop:
    mov      exbitsd, [ptr0q]
    shl      exbitsd, cl
    or       exbitsd, [exbuf0q]
    mov      [ptr0q], exbitsd
    mov      exbitsd, [buf1q]
    shl      exbitsd, cl
    or       exbitsd, [lenq]
    mov      [buf1q], exbitsd
    add        ptr0q, 4
    add        buf1q, 4
    add      exbuf0q, 4
    add         lenq, 4
    dec         cntd
    jg .tail_loop
.done:
    RET

cglobal alac_append_extra_bits_mono, 2, 7, 3, buf, exbuf, exbits, unused3, len, ptr, cnt
    movifnidn   lend, r4m
    movifnidn exbitsd, r2m
    vmovd        xm2, exbitsd
    mov         bufq, [bufq]
    mov       exbufq, [exbufq]
    cmp         lend, 16
    jl .loop8_chk
ALIGN 16
.loop16:
    vmovdqu       m0, [bufq]
    vmovdqu       m1, [bufq + 32]
    vpslld        m0, m0, xm2
    vpslld        m1, m1, xm2
    vpor          m0, m0, [exbufq]
    vpor          m1, m1, [exbufq + 32]
    vmovdqu   [bufq],      m0
    vmovdqu   [bufq + 32], m1
    add         bufq, 64
    add       exbufq, 64
    sub         lend, 16
    cmp         lend, 16
    jge .loop16
.loop8_chk:
    cmp         lend, 8
    jl .tail
.loop8:
    vmovdqu       m0, [bufq]
    vpslld        m0, m0, xm2
    vpor          m0, m0, [exbufq]
    vmovdqu   [bufq], m0
    add         bufq, 32
    add       exbufq, 32
    sub         lend, 8
.tail:
    test        lend, lend
    jle .done
    mov         ptrq, bufq
    mov         cntd, lend
    mov          ecx, exbitsd
.tail_loop:
    mov         lend, [ptrq]
    shl         lend, cl
    or          lend, [exbufq]
    mov       [ptrq], lend
    add         ptrq, 4
    add       exbufq, 4
    dec         cntd
    jg .tail_loop
.done:
    RET

; =============================================================================
; Branchless AVX2 ALAC adaptive LPC prediction for orders 4, 5, 6, 7, 8
;
; void ff_alac_lpc_prediction_<N>_avx2(int32_t *error_buffer, uint32_t *buffer_out,
;                                      int nb_samples, int bps, int16_t *lpc_coefs,
;                                      int lpc_quant)
;
; Guarantees: 1 <= lpc_quant <= 15, bps <= 25.
; Zero branch mispredictions on adaptation via SIMD prefix-sum mask, exact 32-bit
; diff & product, exact negative arithmetic shift via vpsignd(vpabsd(diff), esign),
; and exact 16-bit wrapping coefficient update in-register across the whole frame.
; =============================================================================

; Order 4 (4-lane XMM, zero-STLF register sliding window, zero vpmulld)
cglobal alac_lpc_prediction_4, 6, 13, 12, 0, err, out, nb, bps, coefs, quant, ep, op, sshift, round, dval, val, tmp
    ; First sample always copies
    mov     tmpd, [errq]
    mov   [outq], tmpd
    cmp      nbd, 1
    jle .ret

    ; Save r0 (err=rcx on win64) and r3 (bps=rcx on unix64) so rcx is free for shifts
    mov      epq, errq
    mov      opq, outq
    mov  sshiftd, 32
    sub  sshiftd, bpsd             ; sshift = 32 - bps

    ; Warm-up samples: i = 1 .. min(4, nb - 1)
    mov      ecx, sshiftd
    mov    dvald, 1                ; i = 1
    mov     vald, tmpd             ; buffer_out[0]
.warmup:
    cmp    dvald, nbd
    jge .ret
    add     vald, [epq + dvalq*4]
    shl     vald, cl
    sar     vald, cl
    mov [opq + dvalq*4], vald
    inc    dvald
    cmp    dvald, 5
    jl .warmup

    cmp      nbd, 5
    jle .ret

    ; Compute round = 1LL << (quant - 1)
    mov      ecx, quantd
    dec      ecx
    mov   roundq, 1
    shl   roundq, cl

    vmovd    xm11, quantd          ; shift count for vpsrad
    vpmovsxwd xm0, [coefsq]        ; xm0 = sign_extend16(lpc_coefs[0..3]) in int32 (zero per-sample unpack!)
    vpxor    xm10, xm10, xm10      ; permanent zero

    ; Load sliding window ONCE: dvald = out[0], xm8 = out[1..4]; opq -> &out[5]
    mov    dvald, [opq]
    vmovdqu  xm8, [opq + 4]
    add      opq, 20
    add      epq, 20
    sub      nbd, 5                ; remaining samples >= 1

ALIGN 16
.loop:
    mov     tmpd, [epq]            ; error_val (independent load)
    add      epq, 4
    vmovd    xm2, dvald
    vpbroadcastd xm2, xm2          ; v_d
    vpsubd   xm1, xm8, xm2         ; v_diff = pred[j] - d (zero memory reads!)
    ; 5-cycle vpmuldq dot product (half latency of 10-cycle vpmulld, zero vpmovsxwd!)
    vpmuldq  xm3, xm1, xm0         ; lanes 0, 2
    vpsrldq  xm4, xm1, 4
    vpsrldq  xm7, xm0, 4
    vpmuldq  xm4, xm4, xm7         ; lanes 1, 3
    vpaddd   xm3, xm3, xm4         ; lane 0 = p0+p1, lane 2 = p2+p3
    vpshufd  xm4, xm3, 0xAA        ; lane 0 = p2+p3
    vpaddd   xm3, xm3, xm4         ; lane 0 = sum(0..3)
    vmovd   vald, xm3
    movsxd  valq, vald
    add     valq, roundq
    mov      ecx, quantd
    sar     valq, cl               ; (val + round) >> lpc_quant

    add     vald, dvald
    add     vald, tmpd
    mov      ecx, sshiftd
    shl     vald, cl
    sar     vald, cl               ; sign_extend(val, bps)
    mov    [opq], vald             ; write-only store (zero STLF!)
    add      opq, 4

    ; Advance in-register sliding window in 3 cycles
    vmovd  dvald, xm8              ; next d = old pred[0]
    vpsrldq  xm8, xm8, 4           ; shift pred[1..3] -> [0..2]
    vpinsrd  xm8, xm8, vald, 3     ; insert new_y at pred[3]

    test    tmpd, tmpd
    jz .next

    ; Branchless 4-lane coefficient adaptation (zero vpmulld!)
    mov     vald, tmpd
    sar     vald, 31
    or      vald, 1                ; error_sign = +1 or -1
    vmovd    xm5, tmpd
    vpbroadcastd xm5, xm5          ; v_e = error_val
    vmovd    xm6, vald
    vpbroadcastd xm6, xm6          ; v_esign = error_sign

    vpabsd   xm2, xm1              ; |diff|
    vpsignd  xm2, xm2, xm6         ; +|diff| if err>0 else -|diff|
    vpsrad   xm2, xm2, xm11        ; s = floor((+/-|diff|) / 2^q)
    ; Multiply by [1, 2, 3, 4] in 3 cycles with zero vpmulld!
    vpslld   xm3, xm2, 1           ; 2*s
    vpaddd   xm4, xm2, xm3         ; 3*s
    vpslld   xm7, xm2, 2           ; 4*s
    vpblendd xm2, xm2, xm3, 0x02   ; [s0, 2*s1, s2, s3]
    vpblendd xm4, xm4, xm7, 0x08   ; [3*s0, 3*s1, 3*s2, 4*s3]
    vpblendd xm2, xm2, xm4, 0x0C   ; v_step = [s0, 2*s1, 3*s2, 4*s3]

    ; 4-lane exclusive prefix sum: [0, s0, s0+s1, s0+s1+s2]
    vpslldq  xm3, xm2, 4
    vpslldq  xm4, xm3, 4
    vpaddd   xm3, xm3, xm4
    vpslldq  xm4, xm3, 8
    vpaddd   xm3, xm3, xm4         ; v_psum

    vpsubd   xm3, xm5, xm3         ; e - psum[j]
    vpsignd  xm3, xm3, xm6         ; (e - psum[j]) * error_sign
    vpcmpgtd xm3, xm3, xm10        ; active lane mask (0xFFFFFFFF if > 0)

    vpsubd   xm4, xm10, xm6        ; -error_sign
    vpsignd  xm4, xm4, xm1         ; sign_only(diff) * (-error_sign)
    vpand    xm4, xm4, xm3         ; mask inactive lanes
    vpsubd   xm0, xm0, xm4         ; lpc_coefs[j] -= sign
    vpslld   xm0, xm0, 16
    vpsrad   xm0, xm0, 16          ; exact 16-bit wrap in 2 cycles!

.next:
    dec      nbd
    jg .loop

    vpackssdw xm0, xm0, xm0
    vmovq [coefsq], xm0
.ret:
    RET

; Orders 5, 6, 7, 8 (8-lane YMM, zero-STLF register sliding window, 32-bit in-reg coefs)
%macro ALAC_LPC_YMM 1
cglobal alac_lpc_prediction_%1, 6, 14, 13, 0, err, out, nb, bps, coefs, quant, ep, op, sshift, round, dval, val, tmp, nextd
    mov     tmpd, [errq]
    mov   [outq], tmpd
    cmp      nbd, 1
    jle .ret

    mov      epq, errq
    mov      opq, outq
    mov  sshiftd, 32
    sub  sshiftd, bpsd

    mov      ecx, sshiftd
    mov    dvald, 1
    mov     vald, tmpd
.warmup:
    cmp    dvald, nbd
    jge .ret
    add     vald, [epq + dvalq*4]
    shl     vald, cl
    sar     vald, cl
    mov [opq + dvalq*4], vald
    inc    dvald
    cmp    dvald, %1 + 1
    jl .warmup

    cmp      nbd, %1 + 1
    jle .ret

    mov      ecx, quantd
    dec      ecx
    mov   roundq, 1
    shl   roundq, cl

    vmovd    xm11, quantd
    vpxor    m10, m10, m10         ; permanent zero
    ; Load sliding window ONCE: dvald = out[0], m8 = out[1..order]
    ; Keep m0 ALREADY sign-extended in 8x32-bit (eliminates vpmovsxwd + vextracti128 + vpackssdw!)
    mov    dvald, [opq]
%if %1 == 5
    vmovq    xm0, [coefsq]
    vpinsrw  xm0, xm0, [coefsq + 8], 4
    vpmovsxwd m0, xm0
    vmovdqu  m12, [pd_alac_mask5]
    vmovdqu  xm8, [opq + 4]
    vmovd    xm2, [opq + 20]
    vinserti128 m8, m8, xm2, 1
%elif %1 == 6
    vmovq    xm0, [coefsq]
    vpinsrd  xm0, xm0, [coefsq + 8], 2
    vpmovsxwd m0, xm0
    vmovdqu  m12, [pd_alac_mask6]
    vmovdqu  xm8, [opq + 4]
    vmovq    xm2, [opq + 20]
    vinserti128 m8, m8, xm2, 1
%elif %1 == 7
    vmovq    xm0, [coefsq]
    vpinsrd  xm0, xm0, [coefsq + 8], 2
    vpinsrw  xm0, xm0, [coefsq + 12], 6
    vpmovsxwd m0, xm0
    vmovdqu  m12, [pd_alac_mask7]
    vmovdqu  xm8, [opq + 4]
    vmovq    xm2, [opq + 20]
    vpinsrd  xm2, xm2, [opq + 28], 2
    vinserti128 m8, m8, xm2, 1
%else
    vpmovsxwd m0, [coefsq]
    vmovdqu   m8, [opq + 4]
%endif

    add      opq, (%1 + 1) * 4
    add      epq, (%1 + 1) * 4
    sub      nbd, %1 + 1

ALIGN 16
.loop:
    mov     tmpd, [epq]            ; error_val (independent load)
    add      epq, 4
    vmovd    xm2, dvald
    vpbroadcastd m2, xm2           ; v_d
    vpsubd    m1, m8, m2           ; v_diff = pred[j] - d (zero memory reads!)

    ; Hoist m8 shift off the vald critical path!
    vmovd nextdd, xm8              ; next d = old pred[0]
    vextracti128 xm9, m8, 1        ; hi128 = [p4, p5, p6, p7]
    vpalignr xm8, xm9, xm8, 4      ; lo128 = [p1, p2, p3, p4]
%if %1 > 5
    vpsrldq  xm9, xm9, 4           ; hi128 = [p5, p6, p7, 0]
%endif

    ; 5-cycle vpmuldq even/odd dot product (zero vpmovsxwd!)
    vpmuldq   m3, m1, m0           ; lanes 0, 2 | 4, 6
    vpsrldq   m4, m1, 4
    vpsrldq   m7, m0, 4
    vpmuldq   m4, m4, m7           ; lanes 1, 3 | 5, 7
    vpaddd    m3, m3, m4           ; lane 0=p0+p1, lane 2=p2+p3 | lane 4=p4+p5, lane 6=p6+p7
    vextracti128 xm4, m3, 1
    vpaddd   xm3, xm3, xm4         ; lane 0=p0145, lane 2=p2367
    vpshufd  xm4, xm3, 0xAA
    vpaddd   xm3, xm3, xm4
    vmovd   vald, xm3
    movsxd  valq, vald
    add     valq, roundq
    mov      ecx, quantd
    sar     valq, cl

    add     vald, dvald
    add     vald, tmpd
    mov      ecx, sshiftd
    shl     vald, cl
    sar     vald, cl
    mov    [opq], vald             ; write-only store (zero STLF!)
    add      opq, 4
    mov    dvald, nextdd           ; 0-cycle move elimination

    ; Finish sliding window insert (only 1-2 ops on vald critical path!)
%if %1 == 5
    vmovd    xm9, vald             ; lane 0 = new_y (1 cycle!)
%else
    vpinsrd  xm9, xm9, vald, (%1 - 5)
%endif
    vinserti128 m8, m8, xm9, 1

    test    tmpd, tmpd
    jz .next

    mov     vald, tmpd
    sar     vald, 31
    or      vald, 1                ; error_sign
    vmovd    xm5, tmpd
    vpbroadcastd m5, xm5           ; v_e
    vmovd    xm6, vald
    vpbroadcastd m6, xm6           ; v_esign

    vpabsd    m2, m1
    vpsignd   m2, m2, m6
    vpsrad    m2, m2, xm11
    ; 5-cycle vpmuldq step * [1..8] (zero 10-cycle vpmulld!)
    vpmuldq   m3, m2, [pq_alac_idx_even]
    vpsrldq   m4, m2, 4
    vpmuldq   m4, m4, [pq_alac_idx_odd]
    vpslldq   m4, m4, 4
    vpblendd  m2, m3, m4, 0xAA     ; v_step

    ; 8-lane exclusive prefix sum = inclusive_prefix_sum - v_step
    vpslldq   m3, m2, 4
    vpaddd    m4, m2, m3           ; [s0, s01, s12, s23 | s4, s45, s56, s67]
    vpslldq   m3, m4, 8
    vpaddd    m4, m4, m3           ; [s0, s01, s012, s0123 | s4, s45, s456, s4567]
    vpshufd  xm3, xm4, 0xFF        ; [s0123, s0123, s0123, s0123]
    vinserti128 m3, m10, xm3, 1    ; [0, 0, 0, 0 | s0123, s0123, s0123, s0123]
    vpaddd    m4, m4, m3           ; full 8-lane inclusive prefix sum
    vpsubd    m3, m4, m2           ; exclusive prefix sum v_psum

    vpsubd    m3, m5, m3           ; e - psum[j]
    vpsignd   m3, m3, m6           ; (e - psum[j]) * error_sign
    vpcmpgtd  m3, m3, m10          ; active lane mask
%if %1 < 8
    vpand     m3, m3, m12          ; zero unused lanes >= order
%endif

    vpsubd    m4, m10, m6          ; -error_sign
    vpsignd   m4, m4, m1           ; sign_only(diff) * (-error_sign)
    vpand     m4, m4, m3
    vpsubd    m0, m0, m4           ; lpc_coefs -= sign (in-lane!)
    vpslld    m0, m0, 16
    vpsrad    m0, m0, 16           ; exact 16-bit wrap (2 cycles, zero cross-lane!)

.next:
    dec      nbd
    jg .loop

    vextracti128 xm3, m0, 1
    vpackssdw xm0, xm0, xm3
%if %1 == 5
    vmovq    [coefsq], xm0
    vpextrw  [coefsq + 8], xm0, 4
%elif %1 == 6
    vmovq    [coefsq], xm0
    vpextrd  [coefsq + 8], xm0, 2
%elif %1 == 7
    vmovq    [coefsq], xm0
    vpextrd  [coefsq + 8], xm0, 2
    vpextrw  [coefsq + 12], xm0, 6
%else
    vmovdqu  [coefsq], xm0
%endif
.ret:
    RET
%endmacro

ALAC_LPC_YMM 5
ALAC_LPC_YMM 6
ALAC_LPC_YMM 7
ALAC_LPC_YMM 8

%endif ; ARCH_X86_64
%endif ; HAVE_AVX2_EXTERNAL
