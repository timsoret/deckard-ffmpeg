;******************************************************************************
;* Clean-room LGPL-2.1+ x86 AVX2 ALAC encoder DSP functions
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

pq_alac_enc_idx_even: dq 1, 3, 5, 7
pq_alac_enc_idx_odd:  dq 2, 4, 6, 8

pd_alac_enc_mask5: dd -1, -1, -1, -1, -1,  0,  0,  0
pd_alac_enc_mask6: dd -1, -1, -1, -1, -1, -1,  0,  0
pd_alac_enc_mask7: dd -1, -1, -1, -1, -1, -1, -1,  0

pd_alac_enc_rev5:  dd 4, 3, 2, 1, 0, 7, 7, 7
pd_alac_enc_rev6:  dd 5, 4, 3, 2, 1, 0, 7, 7
pd_alac_enc_rev7:  dd 6, 5, 4, 3, 2, 1, 0, 7
pd_alac_enc_rev8:  dd 7, 6, 5, 4, 3, 2, 1, 0

pd_ff: times 8 dd 0xFF

SECTION .text

%if ARCH_X86_64 && HAVE_AVX2_EXTERNAL

INIT_YMM avx2

; =============================================================================
; Branchless AVX2 ALAC encoder adaptive LPC prediction — Order 4 (4-lane XMM)
;
; void ff_alac_enc_lpc_prediction_4_avx2(const int32_t *samples,
;                                        int32_t *residual, int nb_samples,
;                                        int bps, const int32_t *lpc_coefs,
;                                        int lpc_quant)
; =============================================================================
cglobal alac_enc_lpc_prediction_4, 6, 14, 12, 0, smp, res, nb, bps, coefs, quant, sp, rp, sshift, round, dval, val, cur, tmp
    test    nbd, nbd
    jle     .ret
    mov     curd, [smpq]
    mov     [resq], curd
    cmp     nbd, 1
    jle     .ret

    mov     spq, smpq
    mov     rpq, resq
    mov     sshiftd, 32
    sub     sshiftd, bpsd

    ; Warm-up samples: residual[i] = sign_extend(samples[i] - samples[i-1], bps)
    mov     ecx, sshiftd
    mov     dvald, 1
    mov     vald, curd              ; prev = samples[0]
.warmup:
    cmp     dvald, nbd
    jge     .ret
    mov     curd, [spq + dvalq*4]
    mov     tmpd, curd
    sub     tmpd, vald
    shl     tmpd, cl
    sar     tmpd, cl
    mov     [rpq + dvalq*4], tmpd
    mov     vald, curd
    inc     dvald
    cmp     dvald, 5
    jl      .warmup

    cmp     nbd, 5
    jle     .ret

    ; round = 1 << (quant - 1)
    mov     ecx, quantd
    dec     ecx
    mov     roundd, 1
    shl     roundd, cl

    vmovd   xm11, quantd
    vpxor   xm10, xm10, xm10
    ; Load & reverse lpc_coefs[0..3] -> xm0 = [c3, c2, c1, c0]
    vmovdqu xm0, [coefsq]
    vpshufd xm0, xm0, 0x1B          ; reverse [3, 2, 1, 0]

    ; Load read-only sliding window: dvald = samples[0], xm8 = samples[1..4]
    mov     dvald, [spq]
    vmovdqu xm8, [spq + 4]
    add     spq, 20
    add     rpq, 20
    sub     nbd, 5

ALIGN 16
.loop:
    mov     curd, [spq]             ; independent read-only samples[i]
    add     spq, 4
    vmovd   xm2, dvald
    vpbroadcastd xm2, xm2
    vpsubd  xm1, xm8, xm2           ; v_diff = pred[0..3] - d

    ; 5-cycle vpmuldq dot product
    vpmuldq xm3, xm1, xm0           ; lanes 0, 2
    vpsrldq xm4, xm1, 4
    vpsrldq xm7, xm0, 4
    vpmuldq xm4, xm4, xm7           ; lanes 1, 3
    vpaddd  xm3, xm3, xm4
    vpshufd xm4, xm3, 0xAA
    vpaddd  xm3, xm3, xm4
    vmovd   vald, xm3
    add     vald, roundd            ; 32-bit int sum matching alacenc.c
    mov     ecx, quantd
    sar     vald, cl
    add     vald, dvald             ; predicted sample

    mov     tmpd, curd
    sub     tmpd, vald              ; residual = samples[i] - pred
    mov     ecx, sshiftd
    shl     tmpd, cl
    sar     tmpd, cl                ; sign_extend(residual, bps)
    mov     [rpq], tmpd
    add     rpq, 4

    ; Advance sliding window using read-only curd (zero dependency on residual!)
    vmovd   dvald, xm8
    vpsrldq xm8, xm8, 4
    vpinsrd xm8, xm8, curd, 3

    test    tmpd, tmpd
    jz      .next

    ; Branchless 4-lane coefficient adaptation (32-bit int coefs, no 16-bit wrap!)
    mov     vald, tmpd
    sar     vald, 31
    or      vald, 1                 ; esign = +1 or -1
    vmovd   xm5, tmpd
    vpbroadcastd xm5, xm5           ; v_e
    vmovd   xm6, vald
    vpbroadcastd xm6, xm6           ; v_esign

    vpabsd  xm2, xm1
    vpsignd xm2, xm2, xm6           ; +/-|diff|
    vpsrad  xm2, xm2, xm11          ; s = (+/-|diff|) >> quant
    vpslld  xm3, xm2, 1             ; 2*s
    vpaddd  xm4, xm2, xm3           ; 3*s
    vpslld  xm7, xm2, 2             ; 4*s
    vpblendd xm2, xm2, xm3, 0x02
    vpblendd xm4, xm4, xm7, 0x08
    vpblendd xm2, xm2, xm4, 0x0C    ; v_step = [s0, 2*s1, 3*s2, 4*s3]

    ; 4-lane exclusive prefix sum
    vpslldq xm3, xm2, 4
    vpslldq xm4, xm3, 4
    vpaddd  xm3, xm3, xm4
    vpslldq xm4, xm3, 8
    vpaddd  xm3, xm3, xm4           ; v_psum

    vpsubd  xm3, xm5, xm3           ; e - psum
    vpsignd xm3, xm3, xm6           ; (e - psum) * esign
    vpcmpgtd xm3, xm3, xm10         ; active lane mask

    vpsubd  xm4, xm10, xm6          ; -esign
    vpsignd xm4, xm4, xm1           ; sign_only(diff) * (-esign)
    vpand   xm4, xm4, xm3
    vpsubd  xm0, xm0, xm4           ; coefs -= sign

.next:
    dec     nbd
    jg      .loop
.ret:
    RET

; =============================================================================
; Branchless AVX2 ALAC encoder adaptive LPC prediction — Orders 5, 6, 7, 8
; =============================================================================
%macro ALAC_ENC_LPC_YMM 1
cglobal alac_enc_lpc_prediction_%1, 6, 15, 13, 0, smp, res, nb, bps, coefs, quant, sp, rp, sshift, round, dval, val, cur, tmp, nextd
    test    nbd, nbd
    jle     .ret
    mov     curd, [smpq]
    mov     [resq], curd
    cmp     nbd, 1
    jle     .ret

    mov     spq, smpq
    mov     rpq, resq
    mov     sshiftd, 32
    sub     sshiftd, bpsd

    mov     ecx, sshiftd
    mov     dvald, 1
    mov     vald, curd
.warmup:
    cmp     dvald, nbd
    jge     .ret
    mov     curd, [spq + dvalq*4]
    mov     tmpd, curd
    sub     tmpd, vald
    shl     tmpd, cl
    sar     tmpd, cl
    mov     [rpq + dvalq*4], tmpd
    mov     vald, curd
    inc     dvald
    cmp     dvald, %1 + 1
    jl      .warmup

    cmp     nbd, %1 + 1
    jle     .ret

    mov     ecx, quantd
    dec     ecx
    mov     roundd, 1
    shl     roundd, cl

    vmovd   xm11, quantd
    vpxor   m10, m10, m10

    ; Load & reverse lpc_coefs[0..order-1], zeroing unused lanes >= order
    mov     dvald, [spq]
%if %1 == 5
    vmovdqu xm0, [coefsq]
    vmovd   xm2, [coefsq + 16]
    vinserti128 m0, m0, xm2, 1
    vmovdqu m12, [pd_alac_enc_mask5]
    vmovdqu m2,  [pd_alac_enc_rev5]
    vpermd  m0, m2, m0
    vpand   m0, m0, m12
    vmovdqu xm8, [spq + 4]
    vmovd   xm2, [spq + 20]
    vinserti128 m8, m8, xm2, 1
%elif %1 == 6
    vmovdqu xm0, [coefsq]
    vmovq   xm2, [coefsq + 16]
    vinserti128 m0, m0, xm2, 1
    vmovdqu m12, [pd_alac_enc_mask6]
    vmovdqu m2,  [pd_alac_enc_rev6]
    vpermd  m0, m2, m0
    vpand   m0, m0, m12
    vmovdqu xm8, [spq + 4]
    vmovq   xm2, [spq + 20]
    vinserti128 m8, m8, xm2, 1
%elif %1 == 7
    vmovdqu xm0, [coefsq]
    vmovq   xm2, [coefsq + 16]
    vpinsrd xm2, xm2, [coefsq + 24], 2
    vinserti128 m0, m0, xm2, 1
    vmovdqu m12, [pd_alac_enc_mask7]
    vmovdqu m2,  [pd_alac_enc_rev7]
    vpermd  m0, m2, m0
    vpand   m0, m0, m12
    vmovdqu xm8, [spq + 4]
    vmovq   xm2, [spq + 20]
    vpinsrd xm2, xm2, [spq + 28], 2
    vinserti128 m8, m8, xm2, 1
%else
    vmovdqu m0, [coefsq]
    vmovdqu m2, [pd_alac_enc_rev8]
    vpermd  m0, m2, m0
    vmovdqu m8, [spq + 4]
%endif

    add     spq, (%1 + 1) * 4
    add     rpq, (%1 + 1) * 4
    sub     nbd, %1 + 1

ALIGN 16
.loop:
    mov     curd, [spq]             ; independent read-only samples[i]
    add     spq, 4
    vmovd   xm2, dvald
    vpbroadcastd m2, xm2
    vpsubd  m1, m8, m2              ; v_diff = pred[0..order-1] - d

    ; Advance sliding window immediately (100% independent of dot/residual!)
    vmovd   nextdd, xm8
    vextracti128 xm9, m8, 1
    vpalignr xm8, xm9, xm8, 4
%if %1 == 5
    vmovd   xm9, curd
%else
    vpsrldq xm9, xm9, 4
    vpinsrd xm9, xm9, curd, (%1 - 5)
%endif
    vinserti128 m8, m8, xm9, 1

    ; 5-cycle vpmuldq dot product
    vpmuldq m3, m1, m0
    vpsrldq m4, m1, 4
    vpsrldq m7, m0, 4
    vpmuldq m4, m4, m7
    vpaddd  m3, m3, m4
    vextracti128 xm4, m3, 1
    vpaddd  xm3, xm3, xm4
    vpshufd xm4, xm3, 0xAA
    vpaddd  xm3, xm3, xm4
    vmovd   vald, xm3
    add     vald, roundd
    mov     ecx, quantd
    sar     vald, cl
    add     vald, dvald             ; pred
    mov     dvald, nextdd           ; advance d

    mov     tmpd, curd
    sub     tmpd, vald
    mov     ecx, sshiftd
    shl     tmpd, cl
    sar     tmpd, cl                ; res_val = sign_extend(cur - pred, bps)
    mov     [rpq], tmpd
    add     rpq, 4

    test    tmpd, tmpd
    jz      .next

    mov     vald, tmpd
    sar     vald, 31
    or      vald, 1
    vmovd   xm5, tmpd
    vpbroadcastd m5, xm5
    vmovd   xm6, vald
    vpbroadcastd m6, xm6

    vpabsd  m2, m1
    vpsignd m2, m2, m6
    vpsrad  m2, m2, xm11
    vpmuldq m3, m2, [pq_alac_enc_idx_even]
    vpsrldq m4, m2, 4
    vpmuldq m4, m4, [pq_alac_enc_idx_odd]
    vpslldq m4, m4, 4
    vpblendd m2, m3, m4, 0xAA       ; v_step

    ; 8-lane exclusive prefix sum
    vpslldq m3, m2, 4
    vpaddd  m4, m2, m3
    vpslldq m3, m4, 8
    vpaddd  m4, m4, m3
    vpshufd xm3, xm4, 0xFF
    vinserti128 m3, m10, xm3, 1
    vpaddd  m4, m4, m3
    vpsubd  m3, m4, m2              ; v_psum

    vpsubd  m3, m5, m3
    vpsignd m3, m3, m6
    vpcmpgtd m3, m3, m10
%if %1 < 8
    vpand   m3, m3, m12
%endif

    vpsubd  m4, m10, m6
    vpsignd m4, m4, m1
    vpand   m4, m4, m3
    vpsubd  m0, m0, m4              ; 32-bit int coefs, zero wrap needed!

.next:
    dec     nbd
    jg      .loop
.ret:
    RET
%endmacro

ALAC_ENC_LPC_YMM 5
ALAC_ENC_LPC_YMM 6
ALAC_ENC_LPC_YMM 7
ALAC_ENC_LPC_YMM 8

; =============================================================================
; ALAC stereo mode 2nd-order residual abs-sum estimator — AVX2
; =============================================================================
cglobal alac_enc_estimate_stereo_sums, 4, 9, 12, left, right, n, sum, i, lt, rt, tmp, val
    movsxd  nq, nd
    xor     valq, valq
    mov     [sumq +  0], valq
    mov     [sumq +  8], valq
    mov     [sumq + 16], valq
    mov     [sumq + 24], valq
    sub     nq, 2
    jle     .ret

    vpxor   m0, m0, m0
    vpxor   m1, m1, m1
    vpxor   m2, m2, m2
    vpxor   m3, m3, m3
    vpxor   m11, m11, m11
    xor     iq, iq

    cmp     nq, 8
    jl      .scalar
.loop8:
    vmovdqu m4, [leftq + iq*4 + 8]
    vmovdqu m5, [leftq + iq*4 + 4]
    vpaddd  m4, m4, [leftq + iq*4]
    vpslld  m5, m5, 1
    vpsubd  m4, m4, m5

    vmovdqu m6, [rightq + iq*4 + 8]
    vmovdqu m7, [rightq + iq*4 + 4]
    vpaddd  m6, m6, [rightq + iq*4]
    vpslld  m7, m7, 1
    vpsubd  m6, m6, m7

    vpaddd  m8, m4, m6
    vpsrad  m8, m8, 1
    vpsubd  m9, m4, m6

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
    sub     ltd, tmpd

    mov     rtd, [rightq + iq*4 + 8]
    mov     tmpd, [rightq + iq*4 + 4]
    add     rtd, [rightq + iq*4]
    add     tmpd, tmpd
    sub     rtd, tmpd

    mov     vald, ltd
    mov     tmpd, vald
    sar     tmpd, 31
    xor     vald, tmpd
    sub     vald, tmpd
    add     [sumq + 0], valq

    mov     vald, rtd
    mov     tmpd, vald
    sar     tmpd, 31
    xor     vald, tmpd
    sub     vald, tmpd
    add     [sumq + 8], valq

    lea     vald, [ltd + rtd]
    sar     vald, 1
    mov     tmpd, vald
    sar     tmpd, 31
    xor     vald, tmpd
    sub     vald, tmpd
    add     [sumq + 16], valq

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
; ALAC stereo decorrelation (LEFT_SIDE=1, RIGHT_SIDE=2, MID_SIDE=3) — AVX2
; =============================================================================
cglobal alac_enc_stereo_decorrelate, 4, 6, 6, left, right, n, mode, i, tmp
    movsxd  nq, nd
    test    nq, nq
    jle     .ret
    xor     iq, iq
    cmp     moded, 3
    je      .mid_side
    cmp     moded, 2
    je      .right_side
    cmp     moded, 1
    jne     .ret

    ; LEFT_SIDE (1): right[i] = left[i] - right[i]
.ls_v:
    lea     tmpq, [iq + 16]
    cmp     tmpq, nq
    jg      .ls_s
    vmovdqu m0, [leftq + iq*4]
    vmovdqu m1, [leftq + iq*4 + 32]
    vpsubd  m0, m0, [rightq + iq*4]
    vpsubd  m1, m1, [rightq + iq*4 + 32]
    vmovdqu [rightq + iq*4], m0
    vmovdqu [rightq + iq*4 + 32], m1
    add     iq, 16
    jmp     .ls_v
.ls_s:
    cmp     iq, nq
    jge     .ret
    mov     tmpd, [leftq + iq*4]
    sub     tmpd, [rightq + iq*4]
    mov     [rightq + iq*4], tmpd
    inc     iq
    jmp     .ls_s

    ; RIGHT_SIDE (2): tmp = right; right = left - right; left = tmp + (right >> 31)
.right_side:
.rs_v:
    lea     tmpq, [iq + 16]
    cmp     tmpq, nq
    jg      .rs_s
    vmovdqu m0, [leftq + iq*4]
    vmovdqu m1, [rightq + iq*4]
    vmovdqu m2, [leftq + iq*4 + 32]
    vmovdqu m3, [rightq + iq*4 + 32]
    vpsubd  m0, m0, m1              ; new right 0
    vpsubd  m2, m2, m3              ; new right 1
    vpsrad  m4, m0, 31
    vpsrad  m5, m2, 31
    vpaddd  m1, m1, m4              ; new left 0
    vpaddd  m3, m3, m5              ; new left 1
    vmovdqu [rightq + iq*4], m0
    vmovdqu [rightq + iq*4 + 32], m2
    vmovdqu [leftq + iq*4], m1
    vmovdqu [leftq + iq*4 + 32], m3
    add     iq, 16
    jmp     .rs_v
.rs_s:
    cmp     iq, nq
    jge     .ret
    mov     tmpd, [rightq + iq*4]
    mov     eax, [leftq + iq*4]
    sub     eax, tmpd
    mov     [rightq + iq*4], eax
    sar     eax, 31
    add     tmpd, eax
    mov     [leftq + iq*4], tmpd
    inc     iq
    jmp     .rs_s

    ; MID_SIDE (3): tmp = left; left = (tmp + right) >> 1; right = tmp - right
.mid_side:
.ms_v:
    lea     tmpq, [iq + 16]
    cmp     tmpq, nq
    jg      .ms_s
    vmovdqu m0, [leftq + iq*4]
    vmovdqu m1, [rightq + iq*4]
    vmovdqu m2, [leftq + iq*4 + 32]
    vmovdqu m3, [rightq + iq*4 + 32]
    vpaddd  m4, m0, m1
    vpsrad  m4, m4, 1
    vpaddd  m5, m2, m3
    vpsrad  m5, m5, 1
    vpsubd  m0, m0, m1
    vpsubd  m2, m2, m3
    vmovdqu [leftq + iq*4], m4
    vmovdqu [leftq + iq*4 + 32], m5
    vmovdqu [rightq + iq*4], m0
    vmovdqu [rightq + iq*4 + 32], m2
    add     iq, 16
    jmp     .ms_v
.ms_s:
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
    jmp     .ms_s
.ret:
    RET

; =============================================================================
; Fused 24-bit S32P -> sample (>>16) + extra_bits ((>>8)&0xFF) — AVX2
;
; void ff_alac_enc_extract_s32_extra_bits_avx2(int32_t *smp, int32_t *extra,
;                                              const int32_t *src, int n)
; =============================================================================
cglobal alac_enc_extract_s32_extra_bits, 4, 6, 5, smp, extra, src, n, i, tmp
    movsxd  nq, nd
    test    nq, nq
    jle     .ret
    xor     iq, iq
    vmovdqa m4, [pd_ff]

.loop16:
    lea     tmpq, [iq + 16]
    cmp     tmpq, nq
    jg      .scalar
    vmovdqu m0, [srcq + iq*4]
    vmovdqu m1, [srcq + iq*4 + 32]
    vpsrad  m2, m0, 8
    vpsrad  m3, m1, 8
    vpsrad  m0, m0, 16
    vpsrad  m1, m1, 16
    vpand   m2, m2, m4
    vpand   m3, m3, m4
    vmovdqu [smpq + iq*4], m0
    vmovdqu [smpq + iq*4 + 32], m1
    vmovdqu [extraq + iq*4], m2
    vmovdqu [extraq + iq*4 + 32], m3
    add     iq, 16
    jmp     .loop16

.scalar:
    cmp     iq, nq
    jge     .ret
    mov     tmpd, [srcq + iq*4]
    sar     tmpd, 8
    mov     eax, tmpd
    and     eax, 0xFF
    sar     tmpd, 8
    mov     [extraq + iq*4], eax
    mov     [smpq + iq*4], tmpd
    inc     iq
    jmp     .scalar
.ret:
    RET

%endif ; ARCH_X86_64 && HAVE_AVX2_EXTERNAL
