;******************************************************************************
;* SIMD-optimized MLP DSP functions
;* Copyright (c) 2014 James Almer <jamrial@gmail.com>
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

pd_8:        times 8 dd 8
pd_0xffffff: times 8 dd 0x00ffffff
pd_mask_6ch: dd -1, -1, -1, -1, -1, -1, 0, 0
pd_mask_2ch: dd -1, -1,  0,  0,  0,  0, 0, 0
pb_pack_s16: db 1, 2, 5, 6, 9, 10, 13, 14, -1, -1, -1, -1, -1, -1, -1, -1
             db 1, 2, 5, 6, 9, 10, 13, 14, -1, -1, -1, -1, -1, -1, -1, -1

SECTION .text

%if ARCH_X86_64

%macro SHLX 2
%if cpuflag(bmi2)
   shlx %1, %1, %2q
%else
   shl  %1, %2b
%endif
%endmacro

%macro REMATRIX 0
    movdqa        m0, [samplesq]
    movdqa        m1, [coeffsq ]
    pshufd        m2, m0, q2301
    pshufd        m3, m1, q2301
    pmuldq        m0, m1
    pmuldq        m3, m2
    paddq         m0, m3
%if notcpuflag(avx2)
    movdqa        m1, [samplesq + 16]
    movdqa        m2, [coeffsq  + 16]
    pshufd        m3, m1, q2301
    pshufd        m4, m2, q2301
    pmuldq        m1, m2
    pmuldq        m4, m3
    paddq         m0, m1
    paddq         m0, m4
%else
    vextracti128 xm1, m0, 1
    paddq        xm0, xm1
%endif
%endmacro

%macro LOOP_END 0
    pshufd       xm1, xm0, q0032
    paddq        xm0, xm1
    movq      accumq, xm0
    movzx     blsbsd, byte [blsbs_ptrq]             ; load *bypassed_lsbs
    sar       accumq, 14                            ; accum >>= 14
    and       accumd, maskd                         ; accum &= mask
    add       accumd, blsbsd                        ; accum += *bypassed_lsbs
    mov   [samplesq + dest_chq], accumd             ; samples[dest_ch] = accum
    add   blsbs_ptrq, 8                             ; bypassed_lsbs += MAX_CHANNELS;
    add     samplesq, 32                            ; samples += MAX_CHANNELS;
    cmp   blsbs_ptrq, cntq
%endmacro

%macro LOOP_SHIFT_END 0
    pshufd       xm1, xm0, q0032
    paddq        xm0, xm1
    movq      accumq, xm0
    and       indexd, auspd                         ; index &= access_unit_size_pow2;
    movsx     noiseq, byte [noise_bufferq + indexq] ; load noise_buffer[index]
    add       indexd, index2d                       ; index += index2
    SHLX      noiseq, mns                           ; noise_buffer[index] <<= matrix_noise_shift
    add       accumq, noiseq                        ; accum += noise_buffer[index]
    movzx     noised, byte [blsbs_ptrq]             ; load *bypassed_lsbs (reuse tmp noise register)
    sar       accumq, 14                            ; accum >>= 14
    and       accumd, maskd                         ; accum &= mask
    add       accumd, noised                        ; accum += *bypassed_lsbs
    mov   [samplesq + dest_chq], accumd             ; samples[dest_ch] = accum
    add   blsbs_ptrq, 8                             ; bypassed_lsbs += MAX_CHANNELS;
    add     samplesq, 32                            ; samples += MAX_CHANNELS;
    cmp   blsbs_ptrq, cntq
%endmacro

;void ff_mlp_rematrix_channel(int32_t *samples, const int32_t *coeffs,
;                             const uint8_t *bypassed_lsbs, const int8_t *noise_buffer,
;                             int index, unsigned int dest_ch, uint16_t blockpos,
;                             unsigned int maxchan, int matrix_noise_shift,
;                             int access_unit_size_pow2, int32_t mask)
%macro MLP_REMATRIX_CHANNEL 0
cglobal mlp_rematrix_channel, 0, 13, 5, samples, coeffs, blsbs_ptr, blsbs, \
                                        index, dest_ch, blockpos, maxchan, mns, \
                                        accum, mask, cnt
    mov         mnsd, mnsm                          ; load matrix_noise_shift
    movzx  blockposq, word blockposm                ; load and zero extend blockpos (16bit)
    mov     maxchand, maxchanm                      ; load maxchan
    mov        maskd, maskm                         ; load mask
%if WIN64
    mov     dest_chd, dest_chm                      ; load dest_chd (not needed on UNIX64)
%endif
    shl     dest_chd, 2
    lea         cntq, [blsbs_ptrq + blockposq*8]
    test        mnsd, mnsd                          ; is matrix_noise_shift != 0?
    jne .shift                                      ; jump if true
    cmp     maxchand, 4                             ; is maxchan < 4?
    jl .loop4                                       ; jump if true

align 16
.loop8:
    ; Process 5 or more channels
    REMATRIX
    LOOP_END
    jne .loop8
    RET

align 16
.loop4:
    ; Process up to 4 channels
    movdqa       xm0, [samplesq]
    movdqa       xm1, [coeffsq ]
    pshufd       xm2, xm0, q2301
    pshufd       xm3, xm1, q2301
    pmuldq       xm0, xm1
    pmuldq       xm3, xm2
    paddq        xm0, xm3
    LOOP_END
    jne .loop4
    RET

.shift:
%if WIN64
    mov       indexd, indexm         ; load index (not needed on UNIX64)
%endif
    mov          r9d, r9m            ; load access_unit_size_pow2
%if cpuflag(bmi2)
    ; bmi2 has shift functions that accept any gpr, not just cl, so keep things in place.
    DEFINE_ARGS samples, coeffs, blsbs_ptr, noise_buffer, \
                index, dest_ch, accum, index2, mns, \
                ausp, mask, cnt, noise
    add         mnsd, 7              ; matrix_noise_shift += 7
%else ; sse4
    mov           r6, rcx            ; move rcx elsewhere so we can use cl for matrix_noise_shift
%if WIN64
    ; r0 = rcx
    DEFINE_ARGS mns, coeffs, blsbs_ptr, noise_buffer, index, dest_ch, samples, \
                index2, accum, ausp, mask, cnt, noise
%else ; UNIX64
    ; r3 = rcx
    DEFINE_ARGS samples, coeffs, blsbs_ptr, mns, index, dest_ch, noise_buffer, \
                index2, accum, ausp, mask, cnt, noise
%endif
    lea         mnsd, [r8 + 7]       ; rcx = matrix_noise_shift + 7
%endif ; cpuflag
    sub        auspd, 1              ; access_unit_size_pow2 -= 1
    cmp          r7d, 4              ; is maxchan < 4?
    lea      index2q, [indexq*2 + 1] ; index2 = 2 * index + 1;
    jl .loop4_shift                  ; jump if maxchan < 4

align 16
.loop8_shift:
    ; Process 5 or more channels
    REMATRIX
    LOOP_SHIFT_END
    jne .loop8_shift
    RET

align 16
.loop4_shift:
    ; Process up to 4 channels
    movdqa       xm0, [samplesq]
    movdqa       xm1, [coeffsq ]
    pshufd       xm2, xm0, q2301
    pshufd       xm3, xm1, q2301
    pmuldq       xm0, xm1
    pmuldq       xm3, xm2
    paddq        xm0, xm3
    LOOP_SHIFT_END
    jne .loop4_shift
    RET
%endmacro

INIT_XMM sse4
MLP_REMATRIX_CHANNEL

%if HAVE_AVX2_EXTERNAL

; 4-sample parallel AVX2 + BMI2 rematrix with hoisted coefficients
INIT_YMM avx2, bmi2
cglobal mlp_rematrix_channel, 0, 13, 11, samples, coeffs, blsbs_ptr, blsbs, \
                                         index, dest_ch, blockpos, maxchan, mns, \
                                         accum, mask, cnt
    movzx  blockposq, word blockposm
    test   blockposd, blockposd
    jz .done
    mov         mnsd, mnsm
    mov     maxchand, maxchanm
    mov        maskd, maskm
%if WIN64
    mov     dest_chd, dest_chm
%endif
    shl     dest_chd, 2
    lea         cntq, [blsbs_ptrq + blockposq*8]
    test        mnsd, mnsd
    jne .shift
    cmp     maxchand, 4
    jl .loop4_init

    ; Hoist 8 coefficients (even/odd) and mask
    vmovdqa       m8, [coeffsq]
    vpshufd       m9, m8, q2301
    vmovd       xm10, maskd
    vpbroadcastq m10, xm10
    lea        r12, [cntq - 24]     ; cnt - 3*8: valid while blsbs_ptrq < r12 (at least 4 left)
    cmp   blsbs_ptrq, r12
    jae .loop8_tail

align 16
.loop8_x4:
    vmovdqa       m0, [samplesq +  0]
    vpshufd       m4, m0, q2301
    vpmuldq       m0, m0, m8
    vpmuldq       m4, m4, m9
    vpaddq        m0, m0, m4

    vmovdqa       m1, [samplesq + 32]
    vpshufd       m5, m1, q2301
    vpmuldq       m1, m1, m8
    vpmuldq       m5, m5, m9
    vpaddq        m1, m1, m5

    vmovdqa       m2, [samplesq + 64]
    vpshufd       m6, m2, q2301
    vpmuldq       m2, m2, m8
    vpmuldq       m6, m6, m9
    vpaddq        m2, m2, m6

    vmovdqa       m3, [samplesq + 96]
    vpshufd       m7, m3, q2301
    vpmuldq       m3, m3, m8
    vpmuldq       m7, m7, m9
    vpaddq        m3, m3, m7

    ; Horizontal reduction of 4 samples in parallel -> m0 = [acc0, acc1, acc2, acc3]
    vpunpcklqdq   m4, m0, m1
    vpunpckhqdq   m0, m0, m1
    vpaddq        m0, m0, m4
    vpunpcklqdq   m5, m2, m3
    vpunpckhqdq   m2, m2, m3
    vpaddq        m2, m2, m5
    vperm2i128    m4, m0, m2, 0x20
    vperm2i128    m0, m0, m2, 0x31
    vpaddq        m0, m0, m4

    vpsrlq        m0, m0, 14
    vpand         m0, m0, m10

    vmovd     accumd, xm0
    movzx     blsbsd, byte [blsbs_ptrq]
    add       accumd, blsbsd
    mov [samplesq + dest_chq], accumd

    vpextrd   accumd, xm0, 2
    movzx     blsbsd, byte [blsbs_ptrq + 8]
    add       accumd, blsbsd
    mov [samplesq + dest_chq + 32], accumd

    vextracti128 xm0, m0, 1
    vmovd     accumd, xm0
    movzx     blsbsd, byte [blsbs_ptrq + 16]
    add       accumd, blsbsd
    mov [samplesq + dest_chq + 64], accumd

    vpextrd   accumd, xm0, 2
    movzx     blsbsd, byte [blsbs_ptrq + 24]
    add       accumd, blsbsd
    mov [samplesq + dest_chq + 96], accumd

    add   blsbs_ptrq, 32
    add     samplesq, 128
    cmp   blsbs_ptrq, r12
    jb .loop8_x4
    cmp   blsbs_ptrq, cntq
    je .done

align 16
.loop8_tail:
    vmovdqa       m0, [samplesq]
    vpshufd       m2, m0, q2301
    vpmuldq       m0, m0, m8
    vpmuldq       m2, m2, m9
    vpaddq        m0, m0, m2
    vextracti128 xm1, m0, 1
    vpaddq       xm0, xm0, xm1
    LOOP_END
    jne .loop8_tail
.done:
    RET

.loop4_init:
    vmovdqa      xm8, [coeffsq]
    vpshufd      xm9, xm8, q2301
    vmovd       xm10, maskd
    vpbroadcastq xm10, xm10
    lea          r12, [cntq - 8]    ; at least 2 samples left
    cmp   blsbs_ptrq, r12
    jae .loop4_tail

align 16
.loop4_x2:
    vmovdqa      xm0, [samplesq]
    vpshufd      xm2, xm0, q2301
    vpmuldq      xm0, xm0, xm8
    vpmuldq      xm2, xm2, xm9
    vpaddq       xm0, xm0, xm2

    vmovdqa      xm1, [samplesq + 32]
    vpshufd      xm3, xm1, q2301
    vpmuldq      xm1, xm1, xm8
    vpmuldq      xm3, xm3, xm9
    vpaddq       xm1, xm1, xm3

    vpunpcklqdq  xm4, xm0, xm1
    vpunpckhqdq  xm0, xm0, xm1
    vpaddq       xm0, xm0, xm4
    vpsrlq       xm0, xm0, 14
    vpand        xm0, xm0, xm10

    vmovd     accumd, xm0
    movzx     blsbsd, byte [blsbs_ptrq]
    add       accumd, blsbsd
    mov [samplesq + dest_chq], accumd

    vpextrd   accumd, xm0, 2
    movzx     blsbsd, byte [blsbs_ptrq + 8]
    add       accumd, blsbsd
    mov [samplesq + dest_chq + 32], accumd

    add   blsbs_ptrq, 16
    add     samplesq, 64
    cmp   blsbs_ptrq, r12
    jb .loop4_x2
    cmp   blsbs_ptrq, cntq
    je .done

align 16
.loop4_tail:
    vmovdqa      xm0, [samplesq]
    vpshufd      xm2, xm0, q2301
    vpmuldq      xm0, xm0, xm8
    vpmuldq      xm2, xm2, xm9
    vpaddq       xm0, xm0, xm2
    LOOP_END
    jne .loop4_tail
    RET

.shift:
%if WIN64
    mov       indexd, indexm
%endif
    mov          r9d, r9m
    DEFINE_ARGS samples, coeffs, blsbs_ptr, noise_buffer, \
                index, dest_ch, accum, index2, mns, \
                ausp, mask, cnt, noise
    add         mnsd, 7
    sub        auspd, 1
    cmp          r7d, 4
    lea      index2q, [indexq*2 + 1]
    jl .loop4_shift_init

    vmovdqa       m8, [coeffsq]
    vpshufd       m9, m8, q2301
    sub         cntq, 24
    cmp   blsbs_ptrq, cntq
    jae .loop8_shift_tail_prep

align 16
.loop8_shift_x4:
    vmovdqa       m0, [samplesq +  0]
    vpshufd       m4, m0, q2301
    vpmuldq       m0, m0, m8
    vpmuldq       m4, m4, m9
    vpaddq        m0, m0, m4

    vmovdqa       m1, [samplesq + 32]
    vpshufd       m5, m1, q2301
    vpmuldq       m1, m1, m8
    vpmuldq       m5, m5, m9
    vpaddq        m1, m1, m5

    vmovdqa       m2, [samplesq + 64]
    vpshufd       m6, m2, q2301
    vpmuldq       m2, m2, m8
    vpmuldq       m6, m6, m9
    vpaddq        m2, m2, m6

    vmovdqa       m3, [samplesq + 96]
    vpshufd       m7, m3, q2301
    vpmuldq       m3, m3, m8
    vpmuldq       m7, m7, m9
    vpaddq        m3, m3, m7

    vpunpcklqdq   m4, m0, m1
    vpunpckhqdq   m0, m0, m1
    vpaddq        m0, m0, m4
    vpunpcklqdq   m5, m2, m3
    vpunpckhqdq   m2, m2, m3
    vpaddq        m2, m2, m5
    vperm2i128    m4, m0, m2, 0x20
    vperm2i128    m0, m0, m2, 0x31
    vpaddq        m0, m0, m4

    ; Sample 0
    vmovq     accumq, xm0
    and       indexd, auspd
    movsx     noiseq, byte [noise_bufferq + indexq]
    add       indexd, index2d
    shlx      noiseq, noiseq, mnsq
    add       accumq, noiseq
    movzx     noised, byte [blsbs_ptrq]
    sar       accumq, 14
    and       accumd, maskd
    add       accumd, noised
    mov [samplesq + dest_chq], accumd

    ; Sample 1
    vpextrq   accumq, xm0, 1
    and       indexd, auspd
    movsx     noiseq, byte [noise_bufferq + indexq]
    add       indexd, index2d
    shlx      noiseq, noiseq, mnsq
    add       accumq, noiseq
    movzx     noised, byte [blsbs_ptrq + 8]
    sar       accumq, 14
    and       accumd, maskd
    add       accumd, noised
    mov [samplesq + dest_chq + 32], accumd

    ; Sample 2
    vextracti128 xm0, m0, 1
    vmovq     accumq, xm0
    and       indexd, auspd
    movsx     noiseq, byte [noise_bufferq + indexq]
    add       indexd, index2d
    shlx      noiseq, noiseq, mnsq
    add       accumq, noiseq
    movzx     noised, byte [blsbs_ptrq + 16]
    sar       accumq, 14
    and       accumd, maskd
    add       accumd, noised
    mov [samplesq + dest_chq + 64], accumd

    ; Sample 3
    vpextrq   accumq, xm0, 1
    and       indexd, auspd
    movsx     noiseq, byte [noise_bufferq + indexq]
    add       indexd, index2d
    shlx      noiseq, noiseq, mnsq
    add       accumq, noiseq
    movzx     noised, byte [blsbs_ptrq + 24]
    sar       accumq, 14
    and       accumd, maskd
    add       accumd, noised
    mov [samplesq + dest_chq + 96], accumd

    add   blsbs_ptrq, 32
    add     samplesq, 128
    cmp   blsbs_ptrq, cntq
    jb .loop8_shift_x4

.loop8_shift_tail_prep:
    add         cntq, 24
    cmp   blsbs_ptrq, cntq
    je .done

align 16
.loop8_shift_tail:
    vmovdqa       m0, [samplesq]
    vpshufd       m2, m0, q2301
    vpmuldq       m0, m0, m8
    vpmuldq       m2, m2, m9
    vpaddq        m0, m0, m2
    vextracti128 xm1, m0, 1
    vpaddq       xm0, xm0, xm1
    LOOP_SHIFT_END
    jne .loop8_shift_tail
    RET

.loop4_shift_init:
    vmovdqa      xm8, [coeffsq]
    vpshufd      xm9, xm8, q2301

align 16
.loop4_shift:
    vmovdqa      xm0, [samplesq]
    vpshufd      xm2, xm0, q2301
    vpmuldq      xm0, xm0, xm8
    vpmuldq      xm2, xm2, xm9
    vpaddq       xm0, xm0, xm2
    LOOP_SHIFT_END
    jne .loop4_shift
    RET

;------------------------------------------------------------------------------
; AVX2 mlp_pack_output (8ch/6ch/2ch, s32 & s16, arbitrary ch_assign & shift)
; int32_t ff_mlp_pack_output_<ch>ch_<fmt>_avx2(
;     int32_t lossless_check_data, uint16_t blockpos,
;     int32_t (*sample_buffer)[8], void *data,
;     uint8_t *ch_assign, int8_t *output_shift,
;     uint8_t max_matrix_channel, int is32)
;------------------------------------------------------------------------------
INIT_YMM avx2

%macro MLP_PACK_OUTPUT_AVX2 2 ; %1 = channels (8, 6, 2), %2 = is32 (1, 0)
%if %2
cglobal mlp_pack_output_%1ch_s32, 6, 6, 6, check, blockpos, src, dst, ch_assign, out_shift
%else
cglobal mlp_pack_output_%1ch_s16, 6, 6, 6, check, blockpos, src, dst, ch_assign, out_shift
%endif
    movzx  blockposq, blockposw
    test   blockposd, blockposd
    jz .ret_check
    vpmovzxbd     m2, [ch_assignq]
    vpmovsxbd     m3, [out_shiftq]
    vpermd        m3, m2, m3            ; m3[out_ch] = output_shift[ch_assign[out_ch]]
%if %2
    vpaddd        m3, m3, [pd_8]        ; +8 for s32 (sample * 256U)
%else
    vmovdqa       m5, [pb_pack_s16]
%endif
    vpxor         m4, m4, m4            ; v_check = 0

    cmp    blockposd, 2
    jl .tail

align 16
.loop2:
%if %1 == 8
    vmovdqa       m0, [srcq]
    vmovdqa       m1, [srcq + 32]
    vpermd        m0, m2, m0
    vpermd        m1, m2, m1
    vpsllvd       m0, m0, m3
    vpsllvd       m1, m1, m3
    vpxor         m4, m4, m0
    vpxor         m4, m4, m1
  %if %2
    vmovdqu   [dstq], m0
    vmovdqu   [dstq + 32], m1
    add         dstq, 64
  %else
    vpshufb       m0, m0, m5
    vpshufb       m1, m1, m5
    vpermq        m0, m0, q3120
    vpermq        m1, m1, q3120
    vmovdqu   [dstq], xm0
    vmovdqu   [dstq + 16], xm1
    add         dstq, 32
  %endif
%elif %1 == 6
    vmovdqa       m0, [srcq]
    vmovdqa       m1, [srcq + 32]
    vpermd        m0, m2, m0
    vpermd        m1, m2, m1
    vpsllvd       m0, m0, m3
    vpsllvd       m1, m1, m3
    vpxor         m4, m4, m0
    vpxor         m4, m4, m1
  %if %2
    vmovdqu   [dstq], xm0
    vextracti128 xm0, m0, 1
    vmovq     [dstq + 16], xm0
    vmovdqu   [dstq + 24], xm1
    vextracti128 xm1, m1, 1
    vmovq     [dstq + 40], xm1
    add         dstq, 48
  %else
    vpshufb       m0, m0, m5
    vpshufb       m1, m1, m5
    vpermq        m0, m0, q3120
    vpermq        m1, m1, q3120
    vmovq     [dstq], xm0
    vpextrd   [dstq + 8], xm0, 2
    vmovq     [dstq + 12], xm1
    vpextrd   [dstq + 20], xm1, 2
    add         dstq, 24
  %endif
%else ; %1 == 2
    vmovdqa       m0, [srcq]
    vmovdqa       m1, [srcq + 32]
    vpermd        m0, m2, m0
    vpermd        m1, m2, m1
    vpsllvd       m0, m0, m3
    vpsllvd       m1, m1, m3
    vpxor         m4, m4, m0
    vpxor         m4, m4, m1
  %if %2
    vmovq     [dstq], xm0
    vmovq     [dstq + 8], xm1
    add         dstq, 16
  %else
    vpshufb      xm0, xm0, xm5
    vpshufb      xm1, xm1, xm5
    vmovd     [dstq], xm0
    vmovd     [dstq + 4], xm1
    add         dstq, 8
  %endif
%endif
    add         srcq, 64
    sub    blockposd, 2
    cmp    blockposd, 2
    jge .loop2
    test   blockposd, blockposd
    jz .epilogue

.tail:
    vmovdqa       m0, [srcq]
    vpermd        m0, m2, m0
    vpsllvd       m0, m0, m3
    vpxor         m4, m4, m0
%if %1 == 8
  %if %2
    vmovdqu   [dstq], m0
  %else
    vpshufb       m0, m0, m5
    vextracti128 xm1, m0, 1
    vpunpcklqdq  xm0, xm0, xm1
    vmovdqu   [dstq], xm0
  %endif
%elif %1 == 6
  %if %2
    vmovdqu   [dstq], xm0
    vextracti128 xm1, m0, 1
    vmovq     [dstq + 16], xm1
  %else
    vpshufb       m0, m0, m5
    vextracti128 xm1, m0, 1
    vpunpcklqdq  xm0, xm0, xm1
    vmovq     [dstq], xm0
    vpextrd   [dstq + 8], xm0, 2
  %endif
%else ; %1 == 2
  %if %2
    vmovq     [dstq], xm0
  %else
    vpshufb      xm0, xm0, xm5
    vmovd     [dstq], xm0
  %endif
%endif

.epilogue:
%if %2
    vpsrld        m4, m4, 8             ; undo *256U and mask & 0xffffff
%else
    vpand         m4, m4, [pd_0xffffff]
%endif
%if %1 == 6
    vpand         m4, m4, [pd_mask_6ch]
%elif %1 == 2
    vpand         m4, m4, [pd_mask_2ch]
%endif
    vpsllvd       m4, m4, m2            ; << mat_ch
    vextracti128 xm0, m4, 1
    vpxor        xm4, xm4, xm0
    vpshufd      xm0, xm4, q0032
    vpxor        xm4, xm4, xm0
    vpshufd      xm0, xm4, q0001
    vpxor        xm4, xm4, xm0
    vmovd        eax, xm4
    xor          eax, checkd
    RET

.ret_check:
    mov          eax, checkd
    RET
%endmacro

MLP_PACK_OUTPUT_AVX2 8, 1
MLP_PACK_OUTPUT_AVX2 6, 1
MLP_PACK_OUTPUT_AVX2 2, 1
MLP_PACK_OUTPUT_AVX2 8, 0
MLP_PACK_OUTPUT_AVX2 6, 0
MLP_PACK_OUTPUT_AVX2 2, 0

;------------------------------------------------------------------------------
; AVX2 8-channel parallel FIR + IIR prediction filter
; void ff_mlp_filter_channels_avx2(int32_t (*fir_buf)[8],
;                                  int32_t (*iir_buf)[8],
;                                  const MLPFilterChannelsParams *params,
;                                  int max_fir, int max_iir,
;                                  int blocksize,
;                                  int32_t (*sample_buffer)[8])
;
; params offsets:
;   fir_ce  :   0 (8 * 32 = 256)
;   fir_co  : 256 (8 * 32 = 256)
;   iir_ce  : 512 (4 * 32 = 128)
;   iir_co  : 640 (4 * 32 = 128)
;   shift_e : 768 (32)
;   shift_o : 800 (32)
;   mask    : 832 (32)
;------------------------------------------------------------------------------
%macro MLP_FILTER_CH8_LOOP 2 ; %1 = fir_taps (1..8), %2 = iir_taps (0..4)
align 16
.loop_f%1_i%2:
%assign %%first 1
%assign %%k 1
%rep (%1 - 1)
    vmovdqa  m2, [fir_ptrq + %%k*32]
    vpshufd  m3, m2, q2301
  %if %%first
    vpmuldq  m0, m2, [paramsq + %%k*32]
    vpmuldq  m1, m3, [paramsq + 256 + %%k*32]
    %assign %%first 0
  %else
    vpmuldq  m4, m2, [paramsq + %%k*32]
    vpmuldq  m5, m3, [paramsq + 256 + %%k*32]
    vpaddq   m0, m0, m4
    vpaddq   m1, m1, m5
  %endif
%assign %%k %%k + 1
%endrep

%if %2 >= 2
%assign %%k 1
%rep (%2 - 1)
    vmovdqa  m2, [iir_ptrq + %%k*32]
    vpshufd  m3, m2, q2301
  %if %%first
    vpmuldq  m0, m2, [paramsq + 512 + %%k*32]
    vpmuldq  m1, m3, [paramsq + 640 + %%k*32]
    %assign %%first 0
  %else
    vpmuldq  m4, m2, [paramsq + 512 + %%k*32]
    vpmuldq  m5, m3, [paramsq + 640 + %%k*32]
    vpaddq   m0, m0, m4
    vpaddq   m1, m1, m5
  %endif
%assign %%k %%k + 1
%endrep
%endif

    ; Tap 0 FIR (from register m13, coeffs in m8/m9)
    vpshufd  m3, m13, q2301
%if %%first
    vpmuldq  m0, m13, m8
    vpmuldq  m1, m3,  m9
%else
    vpmuldq  m4, m13, m8
    vpmuldq  m5, m3,  m9
    vpaddq   m0, m0, m4
    vpaddq   m1, m1, m5
%endif

%if %2 >= 1
    ; Tap 0 IIR (from register m14, coeffs in m15 / [params+640])
    vpshufd  m3, m14, q2301
    vpmuldq  m4, m14, m15
    vpmuldq  m5, m3,  [paramsq + 640]
    vpaddq   m0, m0, m4
    vpaddq   m1, m1, m5
%endif

    vpsrlvq  m0, m0, m10
    vpsrlvq  m1, m1, m11
    vpsllq   m1, m1, 32
    vpblendd m0, m0, m1, 0xAA
    vmovdqa  m2, [samplesq]
    vpaddd   m13, m0, m2
    vpand    m13, m13, m12
    vpsubd   m14, m13, m0
    sub      fir_ptrq, 32
    sub      iir_ptrq, 32
    vmovdqa  [fir_ptrq], m13
    vmovdqa  [iir_ptrq], m14
    vmovdqa  [samplesq], m13
    add      samplesq, 32
    dec      blocksized
    jg       .loop_f%1_i%2
    RET
%endmacro

INIT_YMM avx2
cglobal mlp_filter_channels, 7, 7, 16, fir_ptr, iir_ptr, params, max_fir, max_iir, blocksize, samples
    test     blocksized, blocksized
    jle      .done
    vmovdqa  m12, [paramsq + 832]       ; mask
    test     max_iird, max_iird
    jnz      .has_iir
    test     max_fird, max_fird
    jz       .loop_f0_i0

    vmovdqa  m8,  [paramsq + 0]         ; fir_ce[0]
    vmovdqa  m9,  [paramsq + 256]       ; fir_co[0]
    vmovdqa  m10, [paramsq + 768]       ; shift_e
    vmovdqa  m11, [paramsq + 800]       ; shift_o
    vmovdqa  m13, [fir_ptrq]            ; cur_fir = fir_buf[0]

    cmp      max_fird, 4
    jg       .fir_5_8
    je       .loop_f4_i0
    cmp      max_fird, 2
    jg       .loop_f3_i0
    je       .loop_f2_i0
    jmp      .loop_f1_i0

.fir_5_8:
    cmp      max_fird, 6
    jg       .fir_7_8
    je       .loop_f6_i0
    jmp      .loop_f5_i0
.fir_7_8:
    cmp      max_fird, 7
    je       .loop_f7_i0
    jmp      .loop_f8_i0

align 16
.loop_f0_i0:
    vmovdqa  m0, [samplesq]
    vpand    m0, m0, m12
    sub      fir_ptrq, 32
    sub      iir_ptrq, 32
    vmovdqa  [fir_ptrq], m0
    vmovdqa  [iir_ptrq], m0
    vmovdqa  [samplesq], m0
    add      samplesq, 32
    dec      blocksized
    jg       .loop_f0_i0
.done:
    RET

MLP_FILTER_CH8_LOOP 1, 0
MLP_FILTER_CH8_LOOP 2, 0
MLP_FILTER_CH8_LOOP 3, 0
MLP_FILTER_CH8_LOOP 4, 0
MLP_FILTER_CH8_LOOP 5, 0
MLP_FILTER_CH8_LOOP 6, 0
MLP_FILTER_CH8_LOOP 7, 0
MLP_FILTER_CH8_LOOP 8, 0

.has_iir:
    vmovdqa  m8,  [paramsq + 0]         ; fir_ce[0]
    vmovdqa  m9,  [paramsq + 256]       ; fir_co[0]
    vmovdqa  m10, [paramsq + 768]       ; shift_e
    vmovdqa  m11, [paramsq + 800]       ; shift_o
    vmovdqa  m13, [fir_ptrq]            ; cur_fir
    vmovdqa  m14, [iir_ptrq]            ; cur_iir
    vmovdqa  m15, [paramsq + 512]       ; iir_ce[0]

    cmp      max_fird, 4
    jg       .iir_f8
    cmp      max_iird, 2
    jg       .iir_f4_34
    je       .loop_f4_i2
    jmp      .loop_f4_i1
.iir_f4_34:
    cmp      max_iird, 3
    je       .loop_f4_i3
    jmp      .loop_f4_i4

.iir_f8:
    cmp      max_iird, 2
    jg       .iir_f8_34
    je       .loop_f8_i2
    jmp      .loop_f8_i1
.iir_f8_34:
    cmp      max_iird, 3
    je       .loop_f8_i3
    jmp      .loop_f8_i4

MLP_FILTER_CH8_LOOP 4, 1
MLP_FILTER_CH8_LOOP 4, 2
MLP_FILTER_CH8_LOOP 4, 3
MLP_FILTER_CH8_LOOP 4, 4
MLP_FILTER_CH8_LOOP 8, 1
MLP_FILTER_CH8_LOOP 8, 2
MLP_FILTER_CH8_LOOP 8, 3
MLP_FILTER_CH8_LOOP 8, 4

;------------------------------------------------------------------------------
; BMI2 x86-64 single-channel FIR + IIR filter (replaces slow C fallback on MSVC
; and eliminates indirect jumps on Unix64)
; void ff_mlp_filter_channel_bmi2(int32_t *state, const int32_t *coeff,
;                                 int firorder, int iirorder,
;                                 unsigned int filter_shift, int32_t mask,
;                                 int blocksize, int32_t *sample_buffer)
;------------------------------------------------------------------------------
%macro MLP_FILTER_CH1_FIR 1 ; %1 = firorder (1..8)
align 16
.f%1:
    movsxd   c0q, dword [coeffq]
    movsxd   s0q, dword [stateq]
align 16
.f%1_loop:
%if %1 == 1
    mov      accq, s0q
    imul     accq, c0q
%else
  %assign %%k 1
  %rep (%1 - 1)
    movsxd   tmp1q, dword [stateq + %%k*4]
    movsxd   tmp2q, dword [coeffq + %%k*4]
    imul     tmp1q, tmp2q
    %if %%k == 1
    mov      accq, tmp1q
    %else
    add      accq, tmp1q
    %endif
  %assign %%k %%k + 1
  %endrep
    imul     s0q, c0q
    add      accq, s0q
%endif
    shrx     accq, accq, shiftq
    mov      resd, accd
    add      accd, [samplesq]
    and      accd, maskd
    movsxd   s0q, accd
    sub      stateq, 4
    mov      [stateq], accd
    mov      [samplesq], accd
    sub      accd, resd
    mov      [stateq + 672], accd
    add      samplesq, 32
    dec      blocksized
    jg       .f%1_loop
    RET
%endmacro

INIT_CPUFLAGS bmi2
cglobal mlp_filter_channel, 7, 14, 0, state, coeff, firorder, iirorder, shift, mask, blocksize, \
                                      samples, acc, tmp1, tmp2, s0, c0, res
    test     blocksized, blocksized
    jle      .done
    mov      samplesq, samplesm
    test     iirorderd, iirorderd
    jnz      .has_iir
    test     firorderd, firorderd
    jz       .f0_loop

    cmp      firorderd, 4
    jg       .f5_8
    je       .f4
    cmp      firorderd, 2
    jg       .f3
    je       .f2
    jmp      .f1
.f5_8:
    cmp      firorderd, 6
    jg       .f7_8
    je       .f6
    jmp      .f5
.f7_8:
    cmp      firorderd, 7
    je       .f7
    jmp      .f8

align 16
.f0_loop:
    mov      accd, [samplesq]
    and      accd, maskd
    sub      stateq, 4
    mov      [stateq], accd
    mov      [stateq + 672], accd
    mov      [samplesq], accd
    add      samplesq, 32
    dec      blocksized
    jg       .f0_loop
.done:
    RET

MLP_FILTER_CH1_FIR 1
MLP_FILTER_CH1_FIR 2
MLP_FILTER_CH1_FIR 3
MLP_FILTER_CH1_FIR 4
MLP_FILTER_CH1_FIR 5
MLP_FILTER_CH1_FIR 6
MLP_FILTER_CH1_FIR 7
MLP_FILTER_CH1_FIR 8

align 16
.has_iir:
    shl      firorderd, 2
    shl      iirorderd, 2
align 16
.iir_loop:
    xor      accq, accq
    xor      c0q, c0q
    test     firorderd, firorderd
    jz       .iir_part
.iir_fir_tap:
    movsxd   tmp1q, dword [stateq + c0q]
    movsxd   tmp2q, dword [coeffq + c0q]
    imul     tmp1q, tmp2q
    add      accq, tmp1q
    add      c0q, 4
    cmp      c0d, firorderd
    jl       .iir_fir_tap
.iir_part:
    xor      c0q, c0q
.iir_iir_tap:
    movsxd   tmp1q, dword [stateq + c0q + 672]
    movsxd   tmp2q, dword [coeffq + c0q + 32]
    imul     tmp1q, tmp2q
    add      accq, tmp1q
    add      c0q, 4
    cmp      c0d, iirorderd
    jl       .iir_iir_tap

    shrx     accq, accq, shiftq
    mov      resd, accd
    add      accd, [samplesq]
    and      accd, maskd
    sub      stateq, 4
    mov      [stateq], accd
    mov      [samplesq], accd
    sub      accd, resd
    mov      [stateq + 672], accd
    add      samplesq, 32
    dec      blocksized
    jg       .iir_loop
    RET

;------------------------------------------------------------------------------
; BMI2 64-bit cached Huffman + LSB block decoder (zero-bypass fast path)
; int ff_mlp_read_huff_channels_bmi2(const uint8_t *buf,
;                                    int *bitpos_ptr,
;                                    int safe_bit_limit,
;                                    const MLPHuffChParam *ch_params,
;                                    int nch,
;                                    int blocksize,
;                                    int32_t *dst_row)
;
; MLPHuffChParam (16 bytes):
;   +0  : const uint8_t *vlc_tab (NULL if codebook == 0; pairs of {uint8_t len, int8_t sym})
;   +8  : int32_t sign_huff_offset
;   +12 : uint8_t lsb_bits (0..31)
;   +13 : uint8_t rshift   (63 - lsb_bits)
;   +14 : uint8_t qstep    (0..15)
;------------------------------------------------------------------------------
INIT_CPUFLAGS bmi2
cglobal mlp_read_huff_channels, 7, 14, 0, 16, buf, bitpos, sym, ch_params, ch_end, \
                                              rem, dst_row, bitbuf, bits_left, chp, dst_ptr, \
                                              tmp1, tmp2, tmp3
    mov      [rsp], bitposq             ; save bitpos_ptr
    mov      [rsp + 8], remd            ; save orig blocksize
    mov      [rsp + 12], symd           ; save safe_bit_limit (arg 2)
    test     remd, remd
    jle      .ret_zero
    test     ch_endd, ch_endd
    jle      .ret_all
    mov      bitposd, [bitposq]         ; load *bitpos_ptr (zero-extended to 64-bit)
    shl      ch_endd, 4                 ; nch * 16
    add      ch_endq, ch_paramsq        ; ch_end = ch_params + nch
    xor      bits_leftd, bits_leftd     ; bits_left = 0

align 16
.sample_loop:
    cmp      bitposd, [rsp + 12]        ; bitpos >= safe_bit_limit?
    jge      .done
    mov      chpq, ch_paramsq
    mov      dst_ptrq, dst_rowq

align 16
.ch_loop:
    cmp      bits_leftq, 33
    jae      .have_bits
    mov      tmp1q, bitposq
    shr      tmp1q, 3
    mov      bitbufq, [bufq + tmp1q]
    bswap    bitbufq
    mov      tmp2d, bitposd
    and      tmp2d, 7
    shlx     bitbufq, bitbufq, tmp2q
    mov      bits_leftd, 64
    sub      bits_leftq, tmp2q

.have_bits:
    mov      tmp1q, [chpq]              ; vlc_tab
    movzx    tmp3d, byte [chpq + 12]    ; lsb_bits (0..31)
    test     tmp1q, tmp1q
    jz       .no_vlc

    mov      tmp2q, bitbufq
    shr      tmp2q, 55                  ; top 9 bits
    movsx    symd,  byte [tmp1q + tmp2q*2 + 1] ; sym (0..17 or -1)
    test     symd,  symd
    js       .invalid
    movzx    tmp1d, byte [tmp1q + tmp2q*2]     ; len (1..9)

    shlx     tmp2q, bitbufq, tmp1q      ; shift past VLC -> LSBs at MSB
    lea      tmp1q, [tmp1q + tmp3q]     ; total_bits = len + lsb_bits
    shlx     bitbufq, bitbufq, tmp1q    ; advance bitbuf
    add      bitposq, tmp1q             ; advance bitpos
    sub      bits_leftq, tmp1q          ; advance bits_left

    shr      tmp2q, 1
    movzx    tmp1d, byte [chpq + 13]    ; rshift = 63 - lsb_bits
    shrx     tmp2q, tmp2q, tmp1q        ; lsb
    shlx     symd,  symd, tmp3d         ; sym << lsb_bits
    add      symd,  tmp2d               ; + lsb
    add      symd,  [chpq + 8]          ; + sign_huff_offset
    movzx    tmp1d, byte [chpq + 14]    ; qstep
    shlx     symd,  symd, tmp1d         ; << qstep
    mov      [dst_ptrq], symd

    add      chpq, 16
    add      dst_ptrq, 4
    cmp      chpq, ch_endq
    jb       .ch_loop

    add      dst_rowq, 32
    dec      remd
    jg       .sample_loop
    jmp      .done

.no_vlc:
    mov      tmp2q, bitbufq
    shlx     bitbufq, bitbufq, tmp3q
    add      bitposq, tmp3q
    sub      bits_leftq, tmp3q

    shr      tmp2q, 1
    movzx    tmp1d, byte [chpq + 13]    ; rshift = 63 - lsb_bits
    shrx     tmp2q, tmp2q, tmp1q        ; lsb
    add      tmp2d, [chpq + 8]          ; + sign_huff_offset
    movzx    tmp1d, byte [chpq + 14]    ; qstep
    shlx     tmp2d, tmp2d, tmp1d        ; << qstep
    mov      [dst_ptrq], tmp2d

    add      chpq, 16
    add      dst_ptrq, 4
    cmp      chpq, ch_endq
    jb       .ch_loop

    add      dst_rowq, 32
    dec      remd
    jg       .sample_loop

.done:
    mov      tmp1q, [rsp]               ; bitpos_ptr
    mov      [tmp1q], bitposd           ; *bitpos_ptr = bitpos
    mov      eax, [rsp + 8]             ; orig blocksize
    sub      eax, remd                  ; return samples decoded
    RET

.ret_all:
    mov      eax, remd
    RET

.ret_zero:
    xor      eax, eax
    RET

.invalid:
    mov      eax, -1
    RET

%endif ; HAVE_AVX2_EXTERNAL

%endif ; ARCH_X86_64
