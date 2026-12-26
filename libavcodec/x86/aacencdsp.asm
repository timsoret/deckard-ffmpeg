;******************************************************************************
;* SIMD optimized AAC encoder DSP functions
;*
;* Copyright (C) 2016 Rostislav Pehlivanov <atomnuker@gmail.com>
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

float_abs_mask:  times 16 dd 0x7fffffff
float_sign_mask: times 16 dd 0x80000000
float_flt_max:   times 16 dd 0x7f7fffff
float_32768:     times 16 dd 0x47000000
pd_one:          times 16 dd 1
pd_two:          times 16 dd 2
pd_sixteen:      times 16 dd 16
pd_rev16:        dd 15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1, 0
pd_ramp16:       dd 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15
pd_eight:        times 8  dd 8
pd_rev8:         dd 7, 6, 5, 4, 3, 2, 1, 0

SECTION .text

;*******************************************************************
;void ff_abs_pow34(float *out, const float *in, const int size);
;*******************************************************************
INIT_XMM sse
cglobal abs_pow34, 3, 3, 3, out, in, size
    test   sized, sized
    jle   .done
    mova   m2, [float_abs_mask]
    shl    sized, 2
    add    inq, sizeq
    add    outq, sizeq
    neg    sizeq
.loop:
    movu   m0, [inq+sizeq]
    andps  m0, m2
    sqrtps m1, m0
    mulps  m0, m1
    sqrtps m0, m0
    movu   [outq+sizeq], m0
    add    sizeq, mmsize
    jl    .loop
.done:
    RET

INIT_YMM avx
cglobal abs_pow34, 3, 3, 5, out, in, size
    vmovaps  m4, [float_abs_mask]
    sub      sized, 16
    jl      .tail8
    align 16
.loop16:
    vmovups  m0, [inq]
    vmovups  m2, [inq + 32]
    vandps   m0, m0, m4
    vandps   m2, m2, m4
    vsqrtps  m1, m0
    vsqrtps  m3, m2
    vmulps   m0, m0, m1
    vmulps   m2, m2, m3
    vsqrtps  m0, m0
    vsqrtps  m2, m2
    vmovups  [outq], m0
    vmovups  [outq + 32], m2
    add      inq,  64
    add      outq, 64
    sub      sized, 16
    jge     .loop16
.tail8:
    add      sized, 16
    cmp      sized, 8
    jl      .tail4
    vmovups  m0, [inq]
    vandps   m0, m0, m4
    vsqrtps  m1, m0
    vmulps   m0, m0, m1
    vsqrtps  m0, m0
    vmovups  [outq], m0
    add      inq,  32
    add      outq, 32
    sub      sized, 8
.tail4:
    test     sized, sized
    jle     .done
    vmovups  xm0, [inq]
    vandps   xm0, xm0, xm4
    vsqrtps  xm1, xm0
    vmulps   xm0, xm0, xm1
    vsqrtps  xm0, xm0
    vmovups  [outq], xm0
.done:
    RET

%if ARCH_X86_64 && HAVE_AVX512_EXTERNAL
INIT_ZMM avx512
cglobal abs_pow34, 3, 3, 5, out, in, size
    cmp       sized, 16
    jl       .small
    vmovdqa32 m4, [float_abs_mask]
    sub       sized, 32
    jl       .tail16
    align 16
.loop32:
    vmovups  m0, [inq]
    vmovups  m2, [inq + 64]
    vpandd   m0, m0, m4
    vpandd   m2, m2, m4
    vsqrtps  m1, m0
    vsqrtps  m3, m2
    vmulps   m0, m0, m1
    vmulps   m2, m2, m3
    vsqrtps  m0, m0
    vsqrtps  m2, m2
    vmovups  [outq], m0
    vmovups  [outq + 64], m2
    add      inq,  128
    add      outq, 128
    sub      sized, 32
    jge     .loop32
.tail16:
    add      sized, 32
    cmp      sized, 16
    jl      .tail8
    vmovups  m0, [inq]
    vpandd   m0, m0, m4
    vsqrtps  m1, m0
    vmulps   m0, m0, m1
    vsqrtps  m0, m0
    vmovups  [outq], m0
    add      inq,  64
    add      outq, 64
    sub      sized, 16
.tail8:
    test     sized, sized
    jle     .done
.small:
    cmp      sized, 8
    jl      .tail4
    vmovaps  ym4, [float_abs_mask]
    vmovups  ym0, [inq]
    vandps   ym0, ym0, ym4
    vsqrtps  ym1, ym0
    vmulps   ym0, ym0, ym1
    vsqrtps  ym0, ym0
    vmovups  [outq], ym0
    add      inq,  32
    add      outq, 32
    sub      sized, 8
.tail4:
    test     sized, sized
    jle     .done
    vmovaps  xm4, [float_abs_mask]
    vmovups  xm0, [inq]
    vandps   xm0, xm0, xm4
    vsqrtps  xm1, xm0
    vmulps   xm0, xm0, xm1
    vsqrtps  xm0, xm0
    vmovups  [outq], xm0
.done:
    RET
%endif

;*******************************************************************
;void ff_aac_quantize_bands(int *out, const float *in, const float *scaled,
;                           int size, int is_signed, int maxval, const float Q34,
;                           const float rounding)
;*******************************************************************
INIT_XMM sse2
cglobal aac_quantize_bands, 5, 5, 6, out, in, scaled, size, is_signed, maxval, Q34, rounding
    test      sized, sized
    jle      .done
%if UNIX64 == 0
    movss     m0, Q34m
    movss     m1, roundingm
    shufps    m0, m0, 0
    shufps    m1, m1, 0
    cvtsi2ss  m3, dword maxvalm
%else
    shufps    m0, m0, 0
    shufps    m1, m1, 0
    cvtsi2ss  m3, maxvald
%endif
    shufps    m3, m3, 0
    shl       sized, 2
    add       inq, sizeq
    add       outq, sizeq
    add       scaledq, sizeq
    neg       sizeq
    test      is_signedd, is_signedd
    jz       .unsigned
    mova      m4, [float_sign_mask]
    align 16
.signed:
    movu      m2, [scaledq+sizeq]
    mulps     m2, m0
    addps     m2, m1
    minps     m2, m3
    movu      m5, [inq+sizeq]
    andps     m5, m4
    xorps     m2, m5
    cvttps2dq m2, m2
    movu      [outq+sizeq], m2
    add       sizeq, 16
    jl       .signed
    RET
    align 16
.unsigned:
    movu      m2, [scaledq+sizeq]
    mulps     m2, m0
    addps     m2, m1
    minps     m2, m3
    cvttps2dq m2, m2
    movu      [outq+sizeq], m2
    add       sizeq, 16
    jl       .unsigned
.done:
    RET

INIT_YMM avx
cglobal aac_quantize_bands, 5, 5, 6, out, in, scaled, size, is_signed, maxval, Q34, rounding
%if UNIX64 == 0
    vbroadcastss m0, Q34m
    vbroadcastss m1, roundingm
    vxorps       xm3, xm3, xm3
    vcvtsi2ss    xm3, xm3, dword maxvalm
    vshufps      xm3, xm3, xm3, 0
    vinsertf128  m3, m3, xm3, 1
%else
    vshufps      xm0, xm0, xm0, 0
    vshufps      xm1, xm1, xm1, 0
    vxorps       xm3, xm3, xm3
    vcvtsi2ss    xm3, xm3, maxvald
    vshufps      xm3, xm3, xm3, 0
    vinsertf128  m0, m0, xm0, 1
    vinsertf128  m1, m1, xm1, 1
    vinsertf128  m3, m3, xm3, 1
%endif
    test         is_signedd, is_signedd
    jz          .unsigned
    vmovaps      m4, [float_sign_mask]
    sub          sized, 8
    jl          .s_tail4
    align 16
.s_loop8:
    vmovups      m2, [scaledq]
    vmulps       m2, m2, m0
    vaddps       m2, m2, m1
    vminps       m2, m2, m3
    vmovups      m5, [inq]
    vandps       m5, m5, m4
    vxorps       m2, m2, m5
    vcvttps2dq   m2, m2
    vmovups      [outq], m2
    add          scaledq, 32
    add          inq,     32
    add          outq,    32
    sub          sized,   8
    jge         .s_loop8
.s_tail4:
    add          sized, 8
    jle         .done
    vmovups      xm2, [scaledq]
    vmulps       xm2, xm2, xm0
    vaddps       xm2, xm2, xm1
    vminps       xm2, xm2, xm3
    vmovups      xm5, [inq]
    vandps       xm5, xm5, xm4
    vxorps       xm2, xm2, xm5
    vcvttps2dq   xm2, xm2
    vmovups      [outq], xm2
    RET

.unsigned:
    sub          sized, 16
    jl          .u_tail8
    align 16
.u_loop16:
    vmovups      m2, [scaledq]
    vmovups      m4, [scaledq + 32]
    vmulps       m2, m2, m0
    vmulps       m4, m4, m0
    vaddps       m2, m2, m1
    vaddps       m4, m4, m1
    vminps       m2, m2, m3
    vminps       m4, m4, m3
    vcvttps2dq   m2, m2
    vcvttps2dq   m4, m4
    vmovups      [outq], m2
    vmovups      [outq + 32], m4
    add          scaledq, 64
    add          outq,    64
    sub          sized,   16
    jge         .u_loop16
.u_tail8:
    add          sized, 16
    cmp          sized, 8
    jl          .u_tail4
    vmovups      m2, [scaledq]
    vmulps       m2, m2, m0
    vaddps       m2, m2, m1
    vminps       m2, m2, m3
    vcvttps2dq   m2, m2
    vmovups      [outq], m2
    add          scaledq, 32
    add          outq,    32
    sub          sized,   8
.u_tail4:
    test         sized, sized
    jle         .done
    vmovups      xm2, [scaledq]
    vmulps       xm2, xm2, xm0
    vaddps       xm2, xm2, xm1
    vminps       xm2, xm2, xm3
    vcvttps2dq   xm2, xm2
    vmovups      [outq], xm2
.done:
    RET

%if ARCH_X86_64 && HAVE_AVX512_EXTERNAL
INIT_ZMM avx512
cglobal aac_quantize_bands, 5, 5, 8, out, in, scaled, size, is_signed, maxval, Q34, rounding
    cmp          sized, 16
    jl          .small
%if UNIX64 == 0
    vbroadcastss m0, Q34m
    vbroadcastss m1, roundingm
    vxorps       xm3, xm3, xm3
    vcvtsi2ss    xm3, xm3, dword maxvalm
    vbroadcastss m3, xm3
%else
    vbroadcastss m0, xmm0
    vbroadcastss m1, xmm1
    vxorps       xm3, xm3, xm3
    vcvtsi2ss    xm3, xm3, maxvald
    vbroadcastss m3, xm3
%endif
    test         is_signedd, is_signedd
    jz          .unsigned
    vmovdqa32    m4, [float_sign_mask]
    sub          sized, 32
    jl          .s_tail16
    align 16
.s_loop32:
    vmovups      m2, [scaledq]
    vmovups      m6, [scaledq + 64]
    vmulps       m2, m2, m0
    vmulps       m6, m6, m0
    vaddps       m2, m2, m1
    vaddps       m6, m6, m1
    vminps       m2, m2, m3
    vminps       m6, m6, m3
    vmovups      m5, [inq]
    vmovups      m7, [inq + 64]
    vpandd       m5, m5, m4
    vpandd       m7, m7, m4
    vpxord       m2, m2, m5
    vpxord       m6, m6, m7
    vcvttps2dq   m2, m2
    vcvttps2dq   m6, m6
    vmovups      [outq], m2
    vmovups      [outq + 64], m6
    add          scaledq, 128
    add          inq,     128
    add          outq,    128
    sub          sized,   32
    jge         .s_loop32
.s_tail16:
    add          sized, 32
    cmp          sized, 16
    jl          .s_tail8
    vmovups      m2, [scaledq]
    vmulps       m2, m2, m0
    vaddps       m2, m2, m1
    vminps       m2, m2, m3
    vmovups      m5, [inq]
    vpandd       m5, m5, m4
    vpxord       m2, m2, m5
    vcvttps2dq   m2, m2
    vmovups      [outq], m2
    add          scaledq, 64
    add          inq,     64
    add          outq,    64
    sub          sized,   16
.s_tail8:
    test         sized, sized
    jle         .done
    cmp          sized, 8
    jl          .s_tail4
    vmovups      ym2, [scaledq]
    vmulps       ym2, ym2, ym0
    vaddps       ym2, ym2, ym1
    vminps       ym2, ym2, ym3
    vmovups      ym5, [inq]
    vandps       ym5, ym5, ym4
    vxorps       ym2, ym2, ym5
    vcvttps2dq   ym2, ym2
    vmovups      [outq], ym2
    add          scaledq, 32
    add          inq,     32
    add          outq,    32
    sub          sized,   8
.s_tail4:
    test         sized, sized
    jle         .done
    vmovups      xm2, [scaledq]
    vmulps       xm2, xm2, xm0
    vaddps       xm2, xm2, xm1
    vminps       xm2, xm2, xm3
    vmovups      xm5, [inq]
    vandps       xm5, xm5, xm4
    vxorps       xm2, xm2, xm5
    vcvttps2dq   xm2, xm2
    vmovups      [outq], xm2
    RET

.unsigned:
    sub          sized, 32
    jl          .u_tail16
    align 16
.u_loop32:
    vmovups      m2, [scaledq]
    vmovups      m4, [scaledq + 64]
    vmulps       m2, m2, m0
    vmulps       m4, m4, m0
    vaddps       m2, m2, m1
    vaddps       m4, m4, m1
    vminps       m2, m2, m3
    vminps       m4, m4, m3
    vcvttps2dq   m2, m2
    vcvttps2dq   m4, m4
    vmovups      [outq], m2
    vmovups      [outq + 64], m4
    add          scaledq, 128
    add          outq,    128
    sub          sized,   32
    jge         .u_loop32
.u_tail16:
    add          sized, 32
    cmp          sized, 16
    jl          .u_tail8
    vmovups      m2, [scaledq]
    vmulps       m2, m2, m0
    vaddps       m2, m2, m1
    vminps       m2, m2, m3
    vcvttps2dq   m2, m2
    vmovups      [outq], m2
    add          scaledq, 64
    add          outq,    64
    sub          sized,   16
.u_tail8:
    test         sized, sized
    jle         .done
    cmp          sized, 8
    jl          .u_tail4
    vmovups      ym2, [scaledq]
    vmulps       ym2, ym2, ym0
    vaddps       ym2, ym2, ym1
    vminps       ym2, ym2, ym3
    vcvttps2dq   ym2, ym2
    vmovups      [outq], ym2
    add          scaledq, 32
    add          outq,    32
    sub          sized,   8
.u_tail4:
    test         sized, sized
    jle         .done
    vmovups      xm2, [scaledq]
    vmulps       xm2, xm2, xm0
    vaddps       xm2, xm2, xm1
    vminps       xm2, xm2, xm3
    vcvttps2dq   xm2, xm2
    vmovups      [outq], xm2
    RET

.small:
    test         sized, sized
    jle         .done
%if UNIX64 == 0
    vbroadcastss ym0, Q34m
    vbroadcastss ym1, roundingm
    vxorps       xm3, xm3, xm3
    vcvtsi2ss    xm3, xm3, dword maxvalm
    vbroadcastss ym3, xm3
%else
    vbroadcastss ym0, xmm0
    vbroadcastss ym1, xmm1
    vxorps       xm3, xm3, xm3
    vcvtsi2ss    xm3, xm3, maxvald
    vbroadcastss ym3, xm3
%endif
    test         is_signedd, is_signedd
    jz          .u_tail8
    vmovaps      ym4, [float_sign_mask]
    jmp         .s_tail8
.done:
    RET
%endif

;*******************************************************************
;void ff_aac_psy_hp_filter(const float *firbuf, float *hpfsmpl,
;                          const float *psy_fir_coeffs);
;*******************************************************************
%if ARCH_X86_64
INIT_YMM avx
cglobal aac_psy_hp_filter, 3, 4, 16, firbuf, hpfsmpl, coeffs, cnt
%assign k 0
%rep 10
    %assign mr 6 + k
    vbroadcastss m %+ mr, [coeffsq + k*4]
    %assign k k + 1
%endrep
    vmovaps      m5, [float_32768]
    mov          cntd, 1024 / 8
    align 16
.loop:
    vmovups      m0, [firbufq + 40]
    vxorps       m1, m1, m1
%assign j 0
%rep 5
    %assign mr0 6 + j
    %assign mr1 7 + j
    vmovups      m2, [firbufq + j*4]
    vaddps       m2, m2, [firbufq + (21 - j)*4]
    vmulps       m2, m2, m %+ mr0
    vaddps       m0, m0, m2
    vmovups      m3, [firbufq + (j + 1)*4]
    vaddps       m3, m3, [firbufq + (20 - j)*4]
    vmulps       m3, m3, m %+ mr1
    vaddps       m1, m1, m3
    %assign j j + 2
%endrep
    vaddps       m0, m0, m1
    vmulps       m0, m0, m5
    vmovups      [hpfsmplq], m0
    add          firbufq,  32
    add          hpfsmplq, 32
    dec          cntd
    jg          .loop
    RET
%endif

%if ARCH_X86_64 && HAVE_AVX512_EXTERNAL
INIT_ZMM avx512
cglobal aac_psy_hp_filter, 3, 4, 16, firbuf, hpfsmpl, coeffs, cnt
%assign k 0
%rep 10
    %assign mr 6 + k
    vbroadcastss m %+ mr, [coeffsq + k*4]
    %assign k k + 1
%endrep
    vmovaps      m5, [float_32768]
    mov          cntd, 1024 / 16
    align 16
.loop:
    vmovups      m0, [firbufq + 40]
    vxorps       m1, m1, m1
%assign j 0
%rep 5
    %assign mr0 6 + j
    %assign mr1 7 + j
    vmovups      m2, [firbufq + j*4]
    vaddps       m2, m2, [firbufq + (21 - j)*4]
    vmulps       m2, m2, m %+ mr0
    vaddps       m0, m0, m2
    vmovups      m3, [firbufq + (j + 1)*4]
    vaddps       m3, m3, [firbufq + (20 - j)*4]
    vmulps       m3, m3, m %+ mr1
    vaddps       m1, m1, m3
    %assign j j + 2
%endrep
    vaddps       m0, m0, m1
    vmulps       m0, m0, m5
    vmovups      [hpfsmplq], m0
    add          firbufq,  64
    add          hpfsmplq, 64
    dec          cntd
    jg          .loop
    RET
%endif

;*******************************************************************
;void ff_nmr_trellis_step_core(float *dp, uint8_t *bp, const float *dpp,
;                              const float *node, const float *lbuf_zero,
;                              int n_cur, int n_prev, int dlo, int dhi);
;*******************************************************************
%if ARCH_X86_64 && HAVE_AVX2_EXTERNAL
INIT_YMM avx2
cglobal nmr_trellis_step_core, 9, 14, 12, 64, dp, bp, dpp, node, lbuf, n_cur, n_prev, dlo, dhi, o, dpp_p, lptr, cnt, tmp
    vmovdqa      m6, [pd_two]
    vmovaps      m7, [float_flt_max]
    xor          od, od
    align 16
.o_loop:
    mov          cntd, n_curd
    sub          cntd, od
    cmp          cntd, 1
    je          .o_single

    ; tmpd = op_min = max(0, o - dlo)
    mov          tmpd, od
    sub          tmpd, dlod
    xor          cntd, cntd
    cmp          tmpd, 0
    cmovl        tmpd, cntd

    ; cntd = op_max = min(n_prev, min(n_cur, o + 8) + dhi)
    lea          cntd, [oq + 8]
    cmp          cntd, n_curd
    cmovg        cntd, n_curd
    add          cntd, dhid
    cmp          cntd, n_prevd
    cmovg        cntd, n_prevd

    ; init bestc0 = FLT_MAX, best0 = -1
    vmovaps      m0, m7
    vpcmpeqd     m1, m1, m1

    sub          cntd, tmpd
    jle         .store

    vmovaps      m2, m7
    vmovdqa      m3, m1

    ; m4 = broadcast(op_min), m5 = m4 + 1
    vmovd        xm4, tmpd
    vpbroadcastd m4,  xm4
    vpaddd       m5,  m4, [pd_one]

    ; dpp_p = dpp + op_min * 4
    movsxd       dpp_pq, tmpd
    lea          dpp_pq, [dppq + dpp_pq*4]

    ; lptr = lbuf + (o + dhi - op_min) * 4
    mov          lptrd, od
    add          lptrd, dhid
    sub          lptrd, tmpd
    movsxd       lptrq, lptrd
    lea          lptrq, [lbufq + lptrq*4]

    sub          cntd, 2
    jl          .op_tail
    align 16
.op_loop2:
    vbroadcastss m8,  [dpp_pq]
    vbroadcastss m10, [dpp_pq + 4]
    vaddps       m8,  m8,  [lptrq]
    vaddps       m10, m10, [lptrq - 4]
    vcmpps       m9,  m8,  m0, 1
    vcmpps       m11, m10, m2, 1
    vblendvps    m0,  m0,  m8,  m9
    vblendvps    m1,  m1,  m4,  m9
    vblendvps    m2,  m2,  m10, m11
    vblendvps    m3,  m3,  m5,  m11
    vpaddd       m4,  m4,  m6
    vpaddd       m5,  m5,  m6
    add          dpp_pq, 8
    sub          lptrq,  8
    sub          cntd,   2
    jge         .op_loop2

.op_tail:
    add          cntd, 2
    jz          .merge
    vbroadcastss m8, [dpp_pq]
    vaddps       m8, m8, [lptrq]
    vcmpps       m9, m8, m0, 1
    vblendvps    m0, m0, m8, m9
    vblendvps    m1, m1, m4, m9

.merge:
    ; pick stream 1 iff (bestc1 < bestc0) || (bestc1 == bestc0 && best1 < best0)
    vcmpps       m8,  m2, m0, 1
    vcmpps       m9,  m2, m0, 0
    vpcmpgtd     m10, m1, m3
    vpand        m9,  m9, m10
    vpor         m8,  m8, m9
    vblendvps    m0,  m0, m2, m8
    vblendvps    m1,  m1, m3, m8

.store:
    mov          cntd, n_curd
    sub          cntd, od
    cmp          cntd, 8
    jl          .store_tail

    vpxor        m8, m8, m8
    vpcmpgtd     m9, m8, m1          ; best < 0
    vpmaxsd      m1, m1, m8          ; best < 0 ? 0 : best
    vaddps       m0, m0, [nodeq + oq*4]
    vblendvps    m0, m0, m7, m9
    vmovups      [dpq + oq*4], m0
    vpackusdw    m1, m1, m1
    vpermq       m1, m1, 0xD8
    vpackuswb    xm1, xm1, xm1
    vmovq        [bpq + oq], xm1

    add          oq, 8
    cmp          od, n_curd
    jl          .o_loop
    RET

.store_tail:
    vmovups      [rsp],      m0
    vmovdqu      [rsp + 32], m1
    xor          tmpd, tmpd
.tail_copy:
    mov          lptrd, [rsp + 32 + tmpq*4]
    test         lptrd, lptrd
    js          .tail_invalid
    mov          [bpq + oq], lptrb
    vmovss       xm8, [rsp + tmpq*4]
    vaddss       xm8, xm8, [nodeq + oq*4]
    vmovss       [dpq + oq*4], xm8
    jmp         .tail_next
.tail_invalid:
    mov          byte [bpq + oq], 0
    vmovss       [dpq + oq*4], xm7
.tail_next:
    inc          tmpq
    inc          oq
    dec          cntd
    jg          .tail_copy
    RET

.o_single:
    ; Single remaining output lane o = n_cur - 1: vectorize across op (W = 8)
    mov          tmpd, od
    sub          tmpd, dlod
    xor          cntd, cntd
    cmp          tmpd, 0
    cmovl        tmpd, cntd

    lea          cntd, [oq + 1]
    add          cntd, dhid
    cmp          cntd, n_prevd
    cmovg        cntd, n_prevd

    sub          cntd, tmpd
    jle         .single_invalid

    movsxd       dpp_pq, tmpd
    lea          dpp_pq, [dppq + dpp_pq*4]

    mov          lptrd, od
    add          lptrd, dhid
    sub          lptrd, tmpd
    movsxd       lptrq, lptrd
    lea          lptrq, [lbufq + lptrq*4]

    vmovss       xm0, xm7
    mov          n_prevd, -1

    cmp          cntd, 8
    jl          .single_scalar

    vmovaps      m0, m7
    vpcmpeqd     m1, m1, m1
    vmovd        xm4, tmpd
    vpbroadcastd m4, xm4
    vpaddd       m4, m4, [pd_ramp16]
    vmovdqa      m5, [pd_rev8]
    vmovdqa      m6, [pd_eight]
    sub          cntd, 8
    align 16
.single_vloop:
    vmovups      m8, [dpp_pq]
    vmovups      m9, [lptrq - 28]
    vpermps      m9, m5, m9
    vaddps       m8, m8, m9
    vcmpps       m9, m8, m0, 1
    vblendvps    m0, m0, m8, m9
    vblendvps    m1, m1, m4, m9
    vpaddd       m4, m4, m6
    add          dpp_pq, 32
    sub          lptrq,  32
    add          tmpd,   8
    sub          cntd,   8
    jge         .single_vloop
    add          cntd, 8

    ; Horizontal fold 8 -> 4 -> 2 -> 1 with exact tie-breaking
    vextractf128 xm2, m0, 1
    vextracti128 xm3, m1, 1
    vcmpps       xm8, xm2, xm0, 1
    vcmpps       xm9, xm2, xm0, 0
    vpcmpgtd     xm10, xm1, xm3
    vpand        xm9, xm9, xm10
    vpor         xm8, xm8, xm9
    vblendvps    xm0, xm0, xm2, xm8
    vblendvps    xm1, xm1, xm3, xm8

    vpshufd      xm2, xm0, 0x0e
    vpshufd      xm3, xm1, 0x0e
    vcmpps       xm8, xm2, xm0, 1
    vcmpps       xm9, xm2, xm0, 0
    vpcmpgtd     xm10, xm1, xm3
    vpand        xm9, xm9, xm10
    vpor         xm8, xm8, xm9
    vblendvps    xm0, xm0, xm2, xm8
    vblendvps    xm1, xm1, xm3, xm8

    vpshufd      xm2, xm0, 0x01
    vpshufd      xm3, xm1, 0x01
    vcmpps       xm8, xm2, xm0, 1
    vcmpps       xm9, xm2, xm0, 0
    vpcmpgtd     xm10, xm1, xm3
    vpand        xm9, xm9, xm10
    vpor         xm8, xm8, xm9
    vblendvps    xm0, xm0, xm2, xm8
    vblendvps    xm1, xm1, xm3, xm8

    vmovd        n_prevd, xm1
    test         cntd, cntd
    jle         .single_store

.single_scalar:
    vmovss       xm8, [dpp_pq]
    vaddss       xm8, xm8, [lptrq]
    vucomiss     xm0, xm8
    jbe         .single_snext
    vmovss       xm0, xm8
    mov          n_prevd, tmpd
.single_snext:
    add          dpp_pq, 4
    sub          lptrq,  4
    inc          tmpd
    dec          cntd
    jg          .single_scalar

.single_store:
    test         n_prevd, n_prevd
    js          .single_invalid
    mov          [bpq + oq], n_prevb
    vaddss       xm0, xm0, [nodeq + oq*4]
    vmovss       [dpq + oq*4], xm0
    RET
.single_invalid:
    mov          byte [bpq + oq], 0
    vmovss       [dpq + oq*4], xm7
    RET
%endif

%if ARCH_X86_64 && HAVE_AVX512_EXTERNAL
INIT_ZMM avx512
cglobal nmr_trellis_step_core, 9, 14, 10, dp, bp, dpp, node, lbuf, n_cur, n_prev, dlo, dhi, o, dpp_p, lptr, cnt, tmp
    vmovdqa32    m6, [pd_two]
    vmovaps      m7, [float_flt_max]
    xor          od, od
    align 16
.o_loop:
    mov          cntd, n_curd
    sub          cntd, od
    cmp          cntd, 1
    je          .o_single

    ; tmpd = op_min = max(0, o - dlo)
    mov          tmpd, od
    sub          tmpd, dlod
    xor          cntd, cntd
    cmp          tmpd, 0
    cmovl        tmpd, cntd

    ; cntd = op_max = min(n_prev, min(n_cur, o + 16) + dhi)
    lea          cntd, [oq + 16]
    cmp          cntd, n_curd
    cmovg        cntd, n_curd
    add          cntd, dhid
    cmp          cntd, n_prevd
    cmovg        cntd, n_prevd

    ; init bestc0 = FLT_MAX, best0 = -1
    vmovaps      m0, m7
    vpternlogd   m1, m1, m1, 0xff

    sub          cntd, tmpd
    jle         .store

    vmovaps      m2, m7
    vmovdqa32    m3, m1

    vpbroadcastd m4, tmpd
    vpaddd       m5, m4, [pd_one]

    movsxd       dpp_pq, tmpd
    lea          dpp_pq, [dppq + dpp_pq*4]

    mov          lptrd, od
    add          lptrd, dhid
    sub          lptrd, tmpd
    movsxd       lptrq, lptrd
    lea          lptrq, [lbufq + lptrq*4]

    sub          cntd, 2
    jl          .op_tail
    align 16
.op_loop2:
    vmovups      m8, [lptrq]
    vmovups      m9, [lptrq - 4]
    vaddps       m8, m8, [dpp_pq]{1to16}
    vaddps       m9, m9, [dpp_pq + 4]{1to16}
    vcmpps       k1, m8, m0, 1
    vcmpps       k2, m9, m2, 1
    vmovaps      m0{k1}, m8
    vmovdqa32    m1{k1}, m4
    vmovaps      m2{k2}, m9
    vmovdqa32    m3{k2}, m5
    vpaddd       m4, m4, m6
    vpaddd       m5, m5, m6
    add          dpp_pq, 8
    sub          lptrq,  8
    sub          cntd,   2
    jge         .op_loop2

.op_tail:
    add          cntd, 2
    jz          .merge
    vmovups      m8, [lptrq]
    vaddps       m8, m8, [dpp_pq]{1to16}
    vcmpps       k1, m8, m0, 1
    vmovaps      m0{k1}, m8
    vmovdqa32    m1{k1}, m4

.merge:
    vcmpps       k1, m2, m0, 1
    vcmpps       k2, m2, m0, 0
    vpcmpd       k3{k2}, m3, m1, 1
    korw         k1, k1, k3
    vmovaps      m0{k1}, m2
    vmovdqa32    m1{k1}, m3

.store:
    mov          cntd, n_curd
    sub          cntd, od
    vpxord       m9, m9, m9
    vpcmpd       k3, m1, m9, 5       ; best >= 0
    vmovdqa32    m1{k3}{z}, m1       ; best < 0 ? 0 : best
    cmp          cntd, 16
    jl          .store_tail

    vmovups      m8, [nodeq + oq*4]
    vmovaps      m9, m7
    vaddps       m9{k3}, m8, m0
    vmovups      [dpq + oq*4], m9
    vpmovdb      [bpq + oq], m1

    add          oq, 16
    cmp          od, n_curd
    jl          .o_loop
    RET

.store_tail:
    mov          tmpd, 1
    shlx         tmpd, tmpd, cntd
    dec          tmpd
    kmovw        k4, tmpd
    vmovups      m8{k4}{z}, [nodeq + oq*4]
    vmovaps      m9, m7
    vaddps       m9{k3}, m8, m0
    vmovups      [dpq + oq*4]{k4}, m9
    vpmovdb      [bpq + oq]{k4}, m1
    RET

.o_single:
    ; Single remaining output lane o = n_cur - 1: vectorize across op (W = 16)
    mov          tmpd, od
    sub          tmpd, dlod
    xor          cntd, cntd
    cmp          tmpd, 0
    cmovl        tmpd, cntd

    lea          cntd, [oq + 1]
    add          cntd, dhid
    cmp          cntd, n_prevd
    cmovg        cntd, n_prevd

    sub          cntd, tmpd
    jle         .single_invalid

    movsxd       dpp_pq, tmpd
    lea          dpp_pq, [dppq + dpp_pq*4]

    mov          lptrd, od
    add          lptrd, dhid
    sub          lptrd, tmpd
    movsxd       lptrq, lptrd
    lea          lptrq, [lbufq + lptrq*4]

    vmovss       xm0, [float_flt_max]
    mov          n_prevd, -1

    cmp          cntd, 16
    jl          .single_scalar

    vmovaps      m0, m7
    vpternlogd   m1, m1, m1, 0xff
    vpbroadcastd m4, tmpd
    vpaddd       m4, m4, [pd_ramp16]
    vmovdqa32    m5, [pd_rev16]
    vmovdqa32    m6, [pd_sixteen]
    sub          cntd, 16
    align 16
.single_vloop:
    vmovups      m8, [dpp_pq]
    vmovups      m9, [lptrq - 60]
    vpermps      m9, m5, m9
    vaddps       m8, m8, m9
    vcmpps       k1, m8, m0, 1
    vmovaps      m0{k1}, m8
    vmovdqa32    m1{k1}, m4
    vpaddd       m4, m4, m6
    add          dpp_pq, 64
    sub          lptrq,  64
    add          tmpd,   16
    sub          cntd,   16
    jge         .single_vloop
    add          cntd, 16

    ; Horizontal fold 16 -> 8 -> 4 -> 2 -> 1 in pure AVX-512F with exact tie-breaking
    vshuff32x4    m2, m0, m0, 0x0e
    vshufi32x4    m3, m1, m1, 0x0e
    vcmpps        k1, m2, m0, 1
    vcmpps        k2, m2, m0, 0
    vpcmpd        k3{k2}, m3, m1, 1
    korw          k1, k1, k3
    vmovaps       m0{k1}, m2
    vmovdqa32     m1{k1}, m3

    vshuff32x4    m2, m0, m0, 0x01
    vshufi32x4    m3, m1, m1, 0x01
    vcmpps        k1, m2, m0, 1
    vcmpps        k2, m2, m0, 0
    vpcmpd        k3{k2}, m3, m1, 1
    korw          k1, k1, k3
    vmovaps       m0{k1}, m2
    vmovdqa32     m1{k1}, m3

    vpermilps     m2, m0, 0x0e
    vpshufd       m3, m1, 0x0e
    vcmpps        k1, m2, m0, 1
    vcmpps        k2, m2, m0, 0
    vpcmpd        k3{k2}, m3, m1, 1
    korw          k1, k1, k3
    vmovaps       m0{k1}, m2
    vmovdqa32     m1{k1}, m3

    vpermilps     m2, m0, 0x01
    vpshufd       m3, m1, 0x01
    vcmpps        k1, m2, m0, 1
    vcmpps        k2, m2, m0, 0
    vpcmpd        k3{k2}, m3, m1, 1
    korw          k1, k1, k3
    vmovaps       m0{k1}, m2
    vmovdqa32     m1{k1}, m3

    vmovd         n_prevd, xm1
    test          cntd, cntd
    jle          .single_store

.single_scalar:
    vmovss        xm2, [dpp_pq]
    vaddss        xm2, xm2, [lptrq]
    vucomiss      xm0, xm2
    jbe          .single_snext
    vmovss        xm0, xm2
    mov           n_prevd, tmpd
.single_snext:
    add           dpp_pq, 4
    sub           lptrq,  4
    inc           tmpd
    dec           cntd
    jg           .single_scalar

.single_store:
    test          n_prevd, n_prevd
    js           .single_invalid
    mov           [bpq + oq], n_prevb
    vaddss        xm0, xm0, [nodeq + oq*4]
    vmovss        [dpq + oq*4], xm0
    RET
.single_invalid:
    mov           byte [bpq + oq], 0
    vmovss        xm0, [float_flt_max]
    vmovss        [dpq + oq*4], xm0
    RET
%endif
