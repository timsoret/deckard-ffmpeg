;******************************************************************************
;* x86-64 optimized functions for FFV1 encoder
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

pb_80:          times 64 db 0x80
pb_1:           times 64 db 1
pw_00ff:        times 32 dw 0x00ff
pd_00ff:        times 16 dd 0x00ff
pw_121:         times 32 dw 121
pw_81:          times 32 dw 81

; AVX2 signed-shifted thresholds (thresh - 129) for (|d| ^ 0x80) > (thresh - 129)
pb_q11_t0:      times 32 db (1  - 129)
pb_q11_t1:      times 32 db (2  - 129)
pb_q11_t2:      times 32 db (5  - 129)
pb_q11_t3:      times 32 db (12 - 129)
pb_q11_t4:      times 32 db (35 - 129)

pb_q5_t0:       times 32 db (1  - 129)
pb_q5_t1:       times 32 db (4  - 129)

pb_q9_10_t0:    times 32 db (5  - 129)
pb_q9_10_t1:    times 32 db (13 - 129)
pb_q9_10_t2:    times 32 db (27 - 129)
pb_q9_10_t3:    times 32 db (56 - 129)

pb_q5_10_t0:    times 32 db (11 - 129)
pb_q5_10_t1:    times 32 db (50 - 129)

; AVX-512BW unsigned thresholds for vpcmpub k, |d|, thresh, 5 (>=)
pb_u_1:         times 32 db 1
pb_u_2:         times 32 db 2
pb_u_4:         times 32 db 4
pb_u_5:         times 32 db 5
pb_u_11:        times 32 db 11
pb_u_12:        times 32 db 12
pb_u_13:        times 32 db 13
pb_u_27:        times 32 db 27
pb_u_35:        times 32 db 35
pb_u_50:        times 32 db 50
pb_u_56:        times 32 db 56

; Deinterleave shuffle tables
pb_bgr0_shuf:   times 2 db 0,4,8,12, 1,5,9,13, 2,6,10,14, 3,7,11,15
pd_deint_4x2:   dd 0, 4, 1, 5, 2, 6, 3, 7
pb_rgba64_shuf: times 2 db 0,1,8,9, 2,3,10,11, 4,5,12,13, 6,7,14,15

pb_rgb48_r0:    db  0, 1,-1,-1,  6, 7,-1,-1, 12,13,-1,-1, -1,-1,-1,-1
pb_rgb48_r1:    db -1,-1,-1,-1, -1,-1,-1,-1, -1,-1,-1,-1,  2, 3,-1,-1
pb_rgb48_g0:    db  2, 3,-1,-1,  8, 9,-1,-1, 14,15,-1,-1, -1,-1,-1,-1
pb_rgb48_g1:    db -1,-1,-1,-1, -1,-1,-1,-1, -1,-1,-1,-1,  4, 5,-1,-1
pb_rgb48_b0:    db  4, 5,-1,-1, 10,11,-1,-1, -1,-1,-1,-1, -1,-1,-1,-1
pb_rgb48_b1:    db -1,-1,-1,-1, -1,-1,-1,-1,  0, 1,-1,-1,  6, 7,-1,-1

; Compact 256-byte LUTs for scalar tail (0..15 pixels)
tab_q11:
    db  0,  1,  2,  2,  2,  3,  3,  3,  3,  3,  3,  3,  4,  4,  4,  4
    db  4,  4,  4,  4,  4,  4,  4,  4,  4,  4,  4,  4,  4,  4,  4,  4
    db  4,  4,  4,  5,  5,  5,  5,  5,  5,  5,  5,  5,  5,  5,  5,  5
    times 80 db 5
    times 94 db -5
    times 23 db -4
    times 7  db -3
    db -2, -2, -2, -1

tab_q5:
    db  0,  1,  1,  1
    times 124 db 2
    times 125 db -2
    db -1, -1, -1

tab_q9_10:
    db  0,  0,  0,  0,  0
    times 8  db 1
    times 14 db 2
    times 29 db 3
    times 72 db 4
    times 73 db -4
    times 29 db -3
    times 14 db -2
    times 8  db -1
    db  0,  0,  0,  0

tab_q5_10:
    times 11 db 0
    times 39 db 1
    times 78 db 2
    times 79 db -2
    times 39 db -1
    times 10 db 0

SECTION .text

;==============================================================================
; Range Coder: ff_ffv1_encode_line_ac_{16,32}_sse2
; void (RangeCoder *c, uint8_t (*states)[32], const int16_t *ctx_buf,
;       const int16_t/int32_t *diff_buf, int w)
;
; Register map (zero spills in hot loop):
;   r0  = c (RangeCoder *; zero_state=[r0+16], one_state=[r0+272])
;   r1  = states
;   r2  = ctx_buf
;   r3  = diff_buf
;   r4  = w
;   r5  = low
;   r6  = range
;   r7  = t0 (scratch)
;   r8  = t1 (scratch)
;   r9  = t2 (scratch / bit mask 0 or -1)
;   r10 = state ptr (states + ctx*32)
;   r11 = aval = abs(v)
;   r12 = sign (-1 if v < 0 else 0)
;   r13 = loop index i
;   r14 = e = av_log2(aval)
;==============================================================================

%macro PUT_RAC_CONST0 1
    movzx   r7d, byte [%1]
    mov     r8d, r6d
    imul    r8d, r7d
    shr     r8d, 8
    sub     r6d, r8d
    movzx   r7d, byte [r0 + r7 + 16]
    mov     byte [%1], r7b
    cmp     r6d, 0x100
    jae     %%no_renorm
    call    .renorm
%%no_renorm:
%endmacro

%macro PUT_RAC_CONST1 1
    movzx   r7d, byte [%1]
    mov     r8d, r6d
    imul    r8d, r7d
    shr     r8d, 8
    sub     r6d, r8d
    add     r5d, r6d
    mov     r6d, r8d
    movzx   r7d, byte [r0 + r7 + 272]
    mov     byte [%1], r7b
    cmp     r6d, 0x100
    jae     %%no_renorm
    call    .renorm
%%no_renorm:
%endmacro

; Branchless put_rac with 6-cycle range critical path: bit = (%2 >> %3) & 1
%macro PUT_RAC_BIT 3
    movzx   r7d, byte [%1]
    mov     r8d, r6d
    imul    r8d, r7d
    shr     r8d, 8
    sub     r6d, r8d
    lea     r9d, [r5d + r6d]
    bt      %2,  %3
    cmovc   r5d, r9d
    cmovc   r6d, r8d
    lea     r8,  [r7 + 256]
    cmovc   r7,  r8
    movzx   r7d, byte [r0 + r7 + 16]
    mov     byte [%1], r7b
    cmp     r6d, 0x100
    jae     %%no_renorm
    call    .renorm
%%no_renorm:
%endmacro

%macro ENCODE_LINE_AC_FN 2
INIT_XMM sse2
cglobal ffv1_encode_line_ac_%1, 5, 15, 0
    test    r4d, r4d
    jle     .exit
    mov     r5d, [r0 + 0]           ; low
    mov     r6d, [r0 + 4]           ; range

.pixel_loop:
    movsx   r10, word [r2]          ; ctx
    add     r2,  2
    shl     r10, 5
    add     r10, r1                 ; st = states[ctx]
%if %2 == 2
    movsx   r12d, word [r3]         ; v (bit 31 = sign)
    add     r3,  2
%else
    mov     r12d, dword [r3]        ; v (bit 31 = sign)
    add     r3,  4
%endif
    ; Hoist state[0] split before v == 0 branch to hide imul latency
    movzx   r7d, byte [r10]
    mov     r8d, r6d
    imul    r8d, r7d
    shr     r8d, 8
    sub     r6d, r8d
    test    r12d, r12d
    jnz     .nonzero

    ; Fast path: v == 0 -> bit 0 = 1
    add     r5d, r6d
    mov     r6d, r8d
    movzx   r7d, byte [r0 + r7 + 272]
    mov     byte [r10], r7b
    cmp     r6d, 0x100
    jae     .zero_nr
    call    .renorm
.zero_nr:
    dec     r4d
    jnz     .pixel_loop
    jmp     .store_exit

.nonzero:
    ; Finish bit 0 = 0 (r6d already == range0)
    movzx   r7d, byte [r0 + r7 + 16]
    mov     byte [r10], r7b
    mov     r11d, r12d
    neg     r11d
    cmovs   r11d, r12d              ; aval = abs(v)
    cmp     r6d, 0x100
    jae     .nz_nr
    call    .renorm
.nz_nr:
    cmp     r11d, 1
    jne     .gt1

    ; Straight-line e == 0 (|v| == 1)
    PUT_RAC_CONST0 r10 + 1
    PUT_RAC_BIT    r10 + 11, r12d, 31
    dec     r4d
    jnz     .pixel_loop
    jmp     .store_exit

.gt1:
    bsr     r14d, r11d              ; e = av_log2(aval) >= 1
    cmp     r14d, 1
    jne     .gt_e1

    ; Straight-line e == 1 (|v| in 2..3)
    PUT_RAC_CONST1 r10 + 1
    PUT_RAC_CONST0 r10 + 2
    PUT_RAC_BIT    r10 + 22, r11d, 0
    PUT_RAC_BIT    r10 + 12, r12d, 31
    dec     r4d
    jnz     .pixel_loop
    jmp     .store_exit

.gt_e1:
    cmp     r14d, 2
    jne     .gt_e2

    ; Straight-line e == 2 (|v| in 4..7)
    PUT_RAC_CONST1 r10 + 1
    PUT_RAC_CONST1 r10 + 2
    PUT_RAC_CONST0 r10 + 3
    PUT_RAC_BIT    r10 + 23, r11d, 1
    PUT_RAC_BIT    r10 + 22, r11d, 0
    PUT_RAC_BIT    r10 + 13, r12d, 31
    dec     r4d
    jnz     .pixel_loop
    jmp     .store_exit

.gt_e2:
    cmp     r14d, 3
    jne     .gt_e3

    ; Straight-line e == 3 (|v| in 8..15)
    PUT_RAC_CONST1 r10 + 1
    PUT_RAC_CONST1 r10 + 2
    PUT_RAC_CONST1 r10 + 3
    PUT_RAC_CONST0 r10 + 4
    PUT_RAC_BIT    r10 + 24, r11d, 2
    PUT_RAC_BIT    r10 + 23, r11d, 1
    PUT_RAC_BIT    r10 + 22, r11d, 0
    PUT_RAC_BIT    r10 + 14, r12d, 31
    dec     r4d
    jnz     .pixel_loop
    jmp     .store_exit

.gt_e3:
    cmp     r14d, 9
    ja      .large_e

    ; Common path: 4 <= e <= 9 — fully unrolled unary-1 + reverse fall-through mantissa!
    PUT_RAC_CONST1 r10 + 1
    PUT_RAC_CONST1 r10 + 2
    PUT_RAC_CONST1 r10 + 3
    PUT_RAC_CONST1 r10 + 4
    cmp     r14d, 4
    je      .u4_done
    PUT_RAC_CONST1 r10 + 5
    cmp     r14d, 5
    je      .u5_done
    PUT_RAC_CONST1 r10 + 6
    cmp     r14d, 6
    je      .u6_done
    PUT_RAC_CONST1 r10 + 7
    cmp     r14d, 7
    je      .u7_done
    PUT_RAC_CONST1 r10 + 8
    cmp     r14d, 8
    je      .u8_done
    PUT_RAC_CONST1 r10 + 9
    PUT_RAC_CONST0 r10 + 10
    PUT_RAC_BIT    r10 + 30, r11d, 8
    jmp     .m_7
.u8_done:
    PUT_RAC_CONST0 r10 + 9
.m_7:
    PUT_RAC_BIT    r10 + 29, r11d, 7
    jmp     .m_6
.u7_done:
    PUT_RAC_CONST0 r10 + 8
.m_6:
    PUT_RAC_BIT    r10 + 28, r11d, 6
    jmp     .m_5
.u6_done:
    PUT_RAC_CONST0 r10 + 7
.m_5:
    PUT_RAC_BIT    r10 + 27, r11d, 5
    jmp     .m_4
.u5_done:
    PUT_RAC_CONST0 r10 + 6
.m_4:
    PUT_RAC_BIT    r10 + 26, r11d, 4
    jmp     .m_3
.u4_done:
    PUT_RAC_CONST0 r10 + 5
.m_3:
    PUT_RAC_BIT    r10 + 25, r11d, 3
    PUT_RAC_BIT    r10 + 24, r11d, 2
    PUT_RAC_BIT    r10 + 23, r11d, 1
    PUT_RAC_BIT    r10 + 22, r11d, 0

    PUT_RAC_BIT r10 + r14 + 11, r12d, 31
    dec     r4d
    jnz     .pixel_loop
    jmp     .store_exit

.large_e:
    ; Rare path: e > 9 (|v| >= 1024), zero stack push/pop!
    xor     r13d, r13d
.unary1_large:
    mov     r9d, 9
    cmp     r13d, 9
    cmovb   r9d, r13d
    PUT_RAC_CONST1 r10 + r9 + 1
    inc     r13d
    cmp     r13d, r14d
    jb      .unary1_large
    PUT_RAC_CONST0 r10 + 10

    lea     r13d, [r14d - 1]
.mant_large:
    ; r14 is dead after unary1_large -> use r14 for state ptr (zero push/pop!)
    mov     r14d, 9
    cmp     r13d, 9
    cmovb   r14d, r13d
    lea     r14,  [r10 + r14 + 22]
    PUT_RAC_BIT r14, r11d, r13d
    dec     r13d
    jns     .mant_large

    PUT_RAC_BIT r10 + 21, r12d, 31
    dec     r4d
    jnz     .pixel_loop

.store_exit:
    mov     [r0 + 0], r5d           ; low
    mov     [r0 + 4], r6d           ; range
.exit:
    RET

; Cold out-of-line renorm_encoder (clobbers only r7, r8, r9)
.renorm:
    lea     r7d, [r5d - 0xFF01]
    cmp     r7d, 0xFF
    jb      .renorm_inc
    sar     r7d, 31                 ; mask = (low - 0xFF01) >> 31
    mov     r8d, [r0 + 12]          ; outstanding_byte
    mov     r9,  [r0 + 536]         ; bytestream
    lea     r8d, [r8d + r7d + 1]
    mov     byte [r9], r8b
    cmp     dword [r0 + 12], 0
    setge   r8b
    movzx   r8d, r8b
    add     r9,  r8
    mov     r8d, [r0 + 8]           ; outstanding_count
    test    r8d, r8d
    jz      .renorm_done_fill
.renorm_fill:
    mov     byte [r9], r7b
    inc     r9
    dec     r8d
    jnz     .renorm_fill
    mov     dword [r0 + 8], 0
.renorm_done_fill:
    mov     [r0 + 536], r9
    mov     r7d, r5d
    sar     r7d, 8
    mov     [r0 + 12], r7d          ; outstanding_byte = low >> 8
    and     r5d, 0xFF
    shl     r5d, 8
    shl     r6d, 8
    ret
.renorm_inc:
    inc     dword [r0 + 8]
    and     r5d, 0xFF
    shl     r5d, 8
    shl     r6d, 8
    ret
%endmacro

ENCODE_LINE_AC_FN 16, 2
ENCODE_LINE_AC_FN 32, 4

;==============================================================================
; AVX2 Zero-Gather Quantization & Row Precompute Helpers
;==============================================================================
%if HAVE_AVX2_EXTERNAL

; Quantize signed int8_t vector %1 in-place using zero-gather thresholds.
; %1 = dst/src (ym or xm), %2 = zero reg, %3..%5 = scratch regs
%macro QUANT_AVX2 6
; %1=reg, %2=zero, %3=t0, %4=t1, %5=t2, %6=table_id (11, 5, 910, 510)
    vpabsb      %3, %1
    vpxor       %3, %3, [pb_80]
%if %6 == 11
    vpcmpgtb    %4, %3, [pb_q11_t0]
    vpcmpgtb    %5, %3, [pb_q11_t1]
    vpaddb      %4, %4, %5
    vpcmpgtb    %5, %3, [pb_q11_t2]
    vpaddb      %4, %4, %5
    vpcmpgtb    %5, %3, [pb_q11_t3]
    vpaddb      %4, %4, %5
    vpcmpgtb    %5, %3, [pb_q11_t4]
    vpaddb      %4, %4, %5
%elif %6 == 5
    vpcmpgtb    %4, %3, [pb_q5_t0]
    vpcmpgtb    %5, %3, [pb_q5_t1]
    vpaddb      %4, %4, %5
%elif %6 == 910
    vpcmpgtb    %4, %3, [pb_q9_10_t0]
    vpcmpgtb    %5, %3, [pb_q9_10_t1]
    vpaddb      %4, %4, %5
    vpcmpgtb    %5, %3, [pb_q9_10_t2]
    vpaddb      %4, %4, %5
    vpcmpgtb    %5, %3, [pb_q9_10_t3]
    vpaddb      %4, %4, %5
%else ; 510
    vpcmpgtb    %4, %3, [pb_q5_10_t0]
    vpcmpgtb    %5, %3, [pb_q5_10_t1]
    vpaddb      %4, %4, %5
%endif
    vpsubb      %4, %2, %4          ; q_pos = -q_neg (0..5)
    vpsignb     %1, %4, %1          ; restore sign (exact for d = -128!)
%endmacro

; Combine q0 (%1) + M*q1 (%2) into %1 (int8_t, zero overflow!).
; %3 = scratch, %4 = M (11, 9, or 5)
%macro COMBINE_S01_B 4
    vpaddb      %3, %2, %2          ; 2*q1
%if %4 == 11
    vpaddb      %1, %1, %2          ; q0 + q1
    vpaddb      %1, %1, %3          ; q0 + 3*q1
    vpaddb      %3, %3, %3          ; 4*q1
    vpaddb      %3, %3, %3          ; 8*q1
    vpaddb      %1, %1, %3          ; q0 + 11*q1
%elif %4 == 9
    vpaddb      %1, %1, %2          ; q0 + q1
    vpaddb      %3, %3, %3          ; 4*q1
    vpaddb      %3, %3, %3          ; 8*q1
    vpaddb      %1, %1, %3          ; q0 + 9*q1
%else ; 5
    vpaddb      %1, %1, %2          ; q0 + q1
    vpaddb      %3, %3, %3          ; 4*q1
    vpaddb      %1, %1, %3          ; q0 + 5*q1
%endif
%endmacro

; Combine s234 = q2 (%1) + 5*(q3 (%2) + 5*q4 (%3)) into %1 (int8_t, max 62!).
; %4 = scratch
%macro COMBINE_S234_B 4
    vpaddb      %4, %3, %3          ; 2*q4
    vpaddb      %4, %4, %4          ; 4*q4
    vpaddb      %4, %4, %3          ; 5*q4
    vpaddb      %2, %2, %4          ; t = q3 + 5*q4
    vpaddb      %4, %2, %2          ; 2*t
    vpaddb      %4, %4, %4          ; 4*t
    vpaddb      %4, %4, %2          ; 5*t
    vpaddb      %1, %1, %4          ; q2 + 5*q3 + 25*q4
%endmacro

; Scalar tail macro for row_pred_ctx (handles 0..31 remaining pixels with zero overread!)
; %1=sample_size (2 or 4), %2=diff_size (2 or 4), %3=mode (0..5), %4=sh_xmm (xm14)
%macro ROW_PRED_CTX_SCALAR_TAIL 4
.scalar_check:
    test        r5d, r5d
    jle         .done
%if %3 == 0 || %3 == 1
    lea         r7, [tab_q11]
%elif %3 == 2 || %3 == 3
    lea         r7, [tab_q9_10]
%elif %3 == 4
    lea         r7, [tab_q5]
%else
    lea         r7, [tab_q5_10]
%endif
%if %3 == 1
    lea         r8, [tab_q5]
%elif %3 == 3
    lea         r8, [tab_q5_10]
%endif
.scalar_loop:
%if %1 == 2
    movsx       r9d,  word [r2 - 2]     ; L
    movsx       r10d, word [r3 - 2]     ; LT
    movsx       r11d, word [r3]         ; T
%else
    mov         r9d,  dword [r2 - 4]    ; L
    mov         r10d, dword [r3 - 4]    ; LT
    mov         r11d, dword [r3]        ; T
%endif
    ; median3(L, L + T - LT, T)
    lea         r12d, [r9d + r11d]
    sub         r12d, r10d              ; L + T - LT
    mov         r13d, r9d
    cmp         r9d,  r11d
    cmovg       r13d, r11d              ; min(L, T)
    mov         r14d, r9d
    cmovl       r14d, r11d              ; max(L, T)
    cmp         r13d, r12d
    cmovl       r13d, r12d              ; max(min, L+T-LT)
    cmp         r13d, r14d
    cmovg       r13d, r14d              ; pred
%if %1 == 2
    movsx       r12d, word [r2]         ; cur
%else
    mov         r12d, dword [r2]        ; cur
%endif
    sub         r12d, r13d              ; diff = cur - pred

    ; d0 = (L - LT) & 0xFF
    mov         r13d, r9d
    sub         r13d, r10d
    movzx       r13d, r13b
    movsx       r14d, byte [r7 + r13]   ; ctx = q0

    ; d1 = (LT - T) & 0xFF
    mov         r13d, r10d
    sub         r13d, r11d
    movzx       r13d, r13b
    movsx       r13d, byte [r7 + r13]   ; q1
%if %3 == 0 || %3 == 1
    imul        r13d, 11
%elif %3 == 2 || %3 == 3
    imul        r13d, 9
%else
    imul        r13d, 5
%endif
    add         r14d, r13d              ; ctx += M*q1

%if %3 == 0 || %3 == 1 || %3 == 2 || %3 == 3
    ; d2 = (T - RT) & 0xFF
%if %1 == 2
    movsx       r13d, word [r3 + 2]     ; RT
%else
    mov         r13d, dword [r3 + 4]    ; RT
%endif
    sub         r13d, r11d
    neg         r13d                    ; T - RT
    movzx       r13d, r13b
%if %3 == 0
    movsx       r13d, byte [r7 + r13]
    imul        r13d, 121
    add         r14d, r13d
%elif %3 == 2
    movsx       r13d, byte [r7 + r13]
    imul        r13d, 81
    add         r14d, r13d
%else ; mode 1 or 3 (5 inputs)
    movsx       r10d, byte [r8 + r13]   ; q2 (r10d = LT no longer needed)
    ; d3 = (LL - L) & 0xFF
%if %1 == 2
    movsx       r13d, word [r2 - 4]     ; LL
%else
    mov         r13d, dword [r2 - 8]    ; LL
%endif
    sub         r13d, r9d               ; LL - L
    movzx       r13d, r13b
    movsx       r13d, byte [r8 + r13]   ; q3
    imul        r13d, 5
    add         r10d, r13d              ; q2 + 5*q3
    ; d4 = (TT - T) & 0xFF
%if %1 == 2
    movsx       r13d, word [r4]         ; TT
%else
    mov         r13d, dword [r4]        ; TT
%endif
    sub         r13d, r11d              ; TT - T
    movzx       r13d, r13b
    movsx       r13d, byte [r8 + r13]   ; q4
    imul        r13d, 25
    add         r10d, r13d              ; q2 + 5*q3 + 25*q4
%if %3 == 1
    imul        r10d, 121
%else
    imul        r10d, 81
%endif
    add         r14d, r10d
%endif
%endif

    ; Sign canonicalize: if (ctx < 0) { ctx = -ctx; diff = -diff; }
    mov         r13d, r14d
    sar         r13d, 31
    xor         r14d, r13d
    sub         r14d, r13d
    xor         r12d, r13d
    sub         r12d, r13d

    ; Fold using XMM shift %4 (zero rcx dependency!)
    vmovd       xm0, r12d
%if %2 == 2
    vpsllw      xm0, xm0, %4
    vpsraw      xm0, xm0, %4
    vmovd       r12d, xm0
    mov         word [r0], r14w
    mov         word [r1], r12w
    add         r1, 2
%else
    vpslld      xm0, xm0, %4
    vpsrad      xm0, xm0, %4
    vmovd       r12d, xm0
    mov         word [r0], r14w
    mov         dword [r1], r12d
    add         r1, 4
%endif
    add         r0, 2
    add         r2, %1
    add         r3, %1
%if %3 == 1 || %3 == 3
    add         r4, %1
%endif
    dec         r5d
    jnz         .scalar_loop
.done:
%endmacro

;==============================================================================
; row_pred_ctx_16_{0..5}_avx2 (bits <= 14, 32px/iter + 16px tail + scalar tail)
; Args: r0=ctx, r1=diff, r2=src, r3=last, r4=last2, r5d=w, r6d=bits
;==============================================================================
%macro ROW_PRED_CTX_16_AVX2 5
; %1=mode, %2=qt_main (11/910/5/510), %3=qt_sec (5/510), %4=M (11/9/5), %5=M2 (121/81/0)
INIT_YMM avx2
cglobal ffv1_row_pred_ctx_16_%1, 7, 15, 16
    mov         r7d, 16
    sub         r7d, r6d                ; sh = 16 - bits
    vmovd       xm14, r7d               ; xm14 = sh
    vpxor       m15, m15, m15           ; m15 = 0

    cmp         r5d, 32
    jl          .tail16
.loop32:
    vmovdqu     m0, [r2 - 2]            ; L_a
    vmovdqu     m1, [r2 + 30]           ; L_b
    vmovdqu     m2, [r3 - 2]            ; LT_a
    vmovdqu     m3, [r3 + 30]           ; LT_b
    vmovdqu     m4, [r3]                ; T_a
    vmovdqu     m5, [r3 + 32]           ; T_b

    ; d0 = (L - LT) & 0xFF packed into m8 (32B)
    vpsubw      m6, m0, m2
    vpsubw      m7, m1, m3
    vpand       m6, m6, [pw_00ff]
    vpand       m7, m7, [pw_00ff]
    vpackuswb   m8, m6, m7

    ; d1 = (LT - T) & 0xFF packed into m9 (32B)
    vpsubw      m6, m2, m4
    vpsubw      m7, m3, m5
    vpand       m6, m6, [pw_00ff]
    vpand       m7, m7, [pw_00ff]
    vpackuswb   m9, m6, m7

    ; pred_a, pred_b = median3(L, L + T - LT, T), diff = cur - pred -> m10, m11
    vpaddw      m6, m0, m4
    vpaddw      m7, m1, m5
    vpsubw      m6, m6, m2
    vpsubw      m7, m7, m3
    vpminsw     m2, m0, m4
    vpmaxsw     m0, m0, m4
    vpminsw     m3, m1, m5
    vpmaxsw     m1, m1, m5
    vpmaxsw     m2, m2, m6
    vpmaxsw     m3, m3, m7
    vpminsw     m2, m2, m0              ; pred_a
    vpminsw     m3, m3, m1              ; pred_b
    vmovdqu     m0, [r2]
    vmovdqu     m1, [r2 + 32]
    vpsubw      m10, m0, m2             ; diff_a
    vpsubw      m11, m1, m3             ; diff_b

    ; Quantize d0 -> q0 (m8), d1 -> q1 (m9), combine s01 -> m8
    QUANT_AVX2  m8, m15, m0, m1, m2, %2
    QUANT_AVX2  m9, m15, m0, m1, m2, %2
    COMBINE_S01_B m8, m9, m0, %4

%if %5 != 0
    ; d2 = (T - RT) & 0xFF -> m9
    vmovdqu     m0, [r3 + 2]            ; RT_a
    vmovdqu     m1, [r3 + 34]           ; RT_b
    vpsubw      m6, m4, m0
    vpsubw      m7, m5, m1
    vpand       m6, m6, [pw_00ff]
    vpand       m7, m7, [pw_00ff]
    vpackuswb   m9, m6, m7
%if %1 == 1 || %1 == 3
    QUANT_AVX2  m9, m15, m0, m1, m2, %3

    ; d4 = (TT - T) & 0xFF -> m12
    vmovdqu     m0, [r4]
    vmovdqu     m1, [r4 + 32]
    vpsubw      m6, m0, m4
    vpsubw      m7, m1, m5
    vpand       m6, m6, [pw_00ff]
    vpand       m7, m7, [pw_00ff]
    vpackuswb   m12, m6, m7
    QUANT_AVX2  m12, m15, m0, m1, m2, %3

    ; d3 = (LL - L) & 0xFF -> m13
    vmovdqu     m0, [r2 - 4]
    vmovdqu     m1, [r2 + 28]
    vmovdqu     m2, [r2 - 2]
    vmovdqu     m3, [r2 + 30]
    vpsubw      m6, m0, m2
    vpsubw      m7, m1, m3
    vpand       m6, m6, [pw_00ff]
    vpand       m7, m7, [pw_00ff]
    vpackuswb   m13, m6, m7
    QUANT_AVX2  m13, m15, m0, m1, m2, %3

    COMBINE_S234_B m9, m13, m12, m0
%else
    QUANT_AVX2  m9, m15, m0, m1, m2, %2
%endif
%endif

    ; Unpack 32B packed [0..7,16..23 | 8..15,24..31] -> linear 16w a [0..15] & b [16..31]
    vpunpcklbw  m0, m8, m8
    vpunpckhbw  m1, m8, m8
    vpsraw      m0, m0, 8               ; s01_a
    vpsraw      m1, m1, 8               ; s01_b
%if %5 != 0
    vpunpcklbw  m2, m9, m9
    vpunpckhbw  m3, m9, m9
    vpsraw      m2, m2, 8               ; s234_a
    vpsraw      m3, m3, 8               ; s234_b
%if %5 == 121
    vpmullw     m2, m2, [pw_121]
    vpmullw     m3, m3, [pw_121]
%else
    vpmullw     m2, m2, [pw_81]
    vpmullw     m3, m3, [pw_81]
%endif
    vpaddw      m0, m0, m2              ; ctx_a
    vpaddw      m1, m1, m3              ; ctx_b
%endif

    ; Sign canonicalize + fold + store
    vpsraw      m2, m0, 15
    vpsraw      m3, m1, 15
    vpabsw      m0, m0
    vpabsw      m1, m1
    vpxor       m10, m10, m2
    vpxor       m11, m11, m3
    vpsubw      m10, m10, m2
    vpsubw      m11, m11, m3
    vpsllw      m10, m10, xm14
    vpsllw      m11, m11, xm14
    vpsraw      m10, m10, xm14
    vpsraw      m11, m11, xm14

    vmovdqu     [r0],      m0
    vmovdqu     [r0 + 32], m1
    vmovdqu     [r1],      m10
    vmovdqu     [r1 + 32], m11

    add         r0, 64
    add         r1, 64
    add         r2, 64
    add         r3, 64
%if %1 == 1 || %1 == 3
    add         r4, 64
%endif
    sub         r5d, 32
    cmp         r5d, 32
    jge         .loop32

.tail16:
    cmp         r5d, 16
    jl          .scalar_check

    vmovdqu     m0, [r2 - 2]            ; L
    vmovdqu     m2, [r3 - 2]            ; LT
    vmovdqu     m4, [r3]                ; T

    vpsubw      m6, m0, m2
    vpand       m6, m6, [pw_00ff]
    vpackuswb   m8, m6, m6              ; d0 [0..7,0..7 | 8..15,8..15]

    vpsubw      m6, m2, m4
    vpand       m6, m6, [pw_00ff]
    vpackuswb   m9, m6, m6              ; d1

    vpaddw      m6, m0, m4
    vpsubw      m6, m6, m2
    vpminsw     m2, m0, m4
    vpmaxsw     m0, m0, m4
    vpmaxsw     m2, m2, m6
    vpminsw     m2, m2, m0
    vmovdqu     m0, [r2]
    vpsubw      m10, m0, m2             ; diff

    QUANT_AVX2  m8, m15, m0, m1, m2, %2
    QUANT_AVX2  m9, m15, m0, m1, m2, %2
    COMBINE_S01_B m8, m9, m0, %4

%if %5 != 0
    vmovdqu     m0, [r3 + 2]            ; RT
    vpsubw      m6, m4, m0
    vpand       m6, m6, [pw_00ff]
    vpackuswb   m9, m6, m6
%if %1 == 1 || %1 == 3
    QUANT_AVX2  m9, m15, m0, m1, m2, %3
    vmovdqu     m0, [r4]
    vpsubw      m6, m0, m4
    vpand       m6, m6, [pw_00ff]
    vpackuswb   m12, m6, m6
    QUANT_AVX2  m12, m15, m0, m1, m2, %3
    vmovdqu     m0, [r2 - 4]
    vmovdqu     m2, [r2 - 2]
    vpsubw      m6, m0, m2
    vpand       m6, m6, [pw_00ff]
    vpackuswb   m13, m6, m6
    QUANT_AVX2  m13, m15, m0, m1, m2, %3
    COMBINE_S234_B m9, m13, m12, m0
%else
    QUANT_AVX2  m9, m15, m0, m1, m2, %2
%endif
%endif

    vpunpcklbw  m0, m8, m8
    vpsraw      m0, m0, 8
%if %5 != 0
    vpunpcklbw  m2, m9, m9
    vpsraw      m2, m2, 8
%if %5 == 121
    vpmullw     m2, m2, [pw_121]
%else
    vpmullw     m2, m2, [pw_81]
%endif
    vpaddw      m0, m0, m2
%endif

    vpsraw      m2, m0, 15
    vpabsw      m0, m0
    vpxor       m10, m10, m2
    vpsubw      m10, m10, m2
    vpsllw      m10, m10, xm14
    vpsraw      m10, m10, xm14

    vmovdqu     [r0], m0
    vmovdqu     [r1], m10

    add         r0, 32
    add         r1, 32
    add         r2, 32
    add         r3, 32
%if %1 == 1 || %1 == 3
    add         r4, 32
%endif
    sub         r5d, 16

    ROW_PRED_CTX_SCALAR_TAIL 2, 2, %1, xm14
    RET
%endmacro

ROW_PRED_CTX_16_AVX2 0, 11,  5,   11, 121
ROW_PRED_CTX_16_AVX2 1, 11,  5,   11, 121
ROW_PRED_CTX_16_AVX2 2, 910, 510,  9,  81
ROW_PRED_CTX_16_AVX2 3, 910, 510,  9,  81
ROW_PRED_CTX_16_AVX2 4, 5,   5,    5,   0
ROW_PRED_CTX_16_AVX2 5, 510, 510,  5,   0

;==============================================================================
; row_pred_ctx_16_wide_{0..5}_avx2 (bits == 15/16, widened int32_t mid_pred)
; 16px/iter + scalar tail
;==============================================================================
%macro ROW_PRED_CTX_16_WIDE_AVX2 5
INIT_YMM avx2
cglobal ffv1_row_pred_ctx_16_wide_%1, 7, 15, 16
    mov         r7d, 32
    sub         r7d, r6d                ; sh32 = 32 - bits (for 32-bit fold)
    vmovd       xm13, r7d
    mov         r7d, 16
    sub         r7d, r6d                ; sh16 = 16 - bits (for scalar tail)
    vmovd       xm14, r7d
    vpxor       m15, m15, m15

    cmp         r5d, 16
    jl          .scalar_check
.loop16:
    ; Context gradients from 16-bit loads (exact mod 256!)
    vmovdqu     m0, [r2 - 2]            ; L
    vmovdqu     m2, [r3 - 2]            ; LT
    vmovdqu     m4, [r3]                ; T
    vpsubw      m6, m0, m2
    vpand       m6, m6, [pw_00ff]
    vpackuswb   m8, m6, m6              ; d0
    vpsubw      m6, m2, m4
    vpand       m6, m6, [pw_00ff]
    vpackuswb   m9, m6, m6              ; d1

    QUANT_AVX2  m8, m15, m0, m1, m2, %2
    QUANT_AVX2  m9, m15, m0, m1, m2, %2
    COMBINE_S01_B m8, m9, m0, %4

%if %5 != 0
    vmovdqu     m0, [r3 + 2]
    vpsubw      m6, m4, m0
    vpand       m6, m6, [pw_00ff]
    vpackuswb   m9, m6, m6
%if %1 == 1 || %1 == 3
    QUANT_AVX2  m9, m15, m0, m1, m2, %3
    vmovdqu     m0, [r4]
    vpsubw      m6, m0, m4
    vpand       m6, m6, [pw_00ff]
    vpackuswb   m11, m6, m6
    QUANT_AVX2  m11, m15, m0, m1, m2, %3
    vmovdqu     m0, [r2 - 4]
    vmovdqu     m2, [r2 - 2]
    vpsubw      m6, m0, m2
    vpand       m6, m6, [pw_00ff]
    vpackuswb   m12, m6, m6
    QUANT_AVX2  m12, m15, m0, m1, m2, %3
    COMBINE_S234_B m9, m12, m11, m0
%else
    QUANT_AVX2  m9, m15, m0, m1, m2, %2
%endif
%endif

    vpunpcklbw  m8, m8, m8
    vpsraw      m8, m8, 8               ; s01
%if %5 != 0
    vpunpcklbw  m9, m9, m9
    vpsraw      m9, m9, 8               ; s234
%if %5 == 121
    vpmullw     m9, m9, [pw_121]
%else
    vpmullw     m9, m9, [pw_81]
%endif
    vpaddw      m8, m8, m9              ; m8 = ctx (16x int16_t)
%endif

    ; Widened int32_t mid_pred + diff for px 0..7 -> m10
    vpmovsxwd   m0, [r2 - 2]            ; L_lo
    vpmovsxwd   m1, [r3 - 2]            ; LT_lo
    vpmovsxwd   m2, [r3]                ; T_lo
    vpaddd      m3, m0, m2
    vpsubd      m3, m3, m1
    vpminsd     m4, m0, m2
    vpmaxsd     m0, m0, m2
    vpmaxsd     m4, m4, m3
    vpminsd     m4, m4, m0
    vpmovsxwd   m5, [r2]                ; cur_lo
    vpsubd      m10, m5, m4             ; diff_lo

    ; Widened int32_t mid_pred + diff for px 8..15 -> m11
    vpmovsxwd   m0, [r2 + 14]           ; L_hi
    vpmovsxwd   m1, [r3 + 14]           ; LT_hi
    vpmovsxwd   m2, [r3 + 16]           ; T_hi
    vpaddd      m3, m0, m2
    vpsubd      m3, m3, m1
    vpminsd     m4, m0, m2
    vpmaxsd     m0, m0, m2
    vpmaxsd     m4, m4, m3
    vpminsd     m4, m4, m0
    vpmovsxwd   m5, [r2 + 16]           ; cur_hi
    vpsubd      m11, m5, m4             ; diff_hi

    ; Sign masks (int32_t) from m8 (ctx)
    vpmovsxwd   m0, xm8
    vextracti128 xm1, m8, 1
    vpmovsxwd   m1, xm1
    vpsrad      m0, m0, 31              ; mask_lo
    vpsrad      m1, m1, 31              ; mask_hi
    vpabsw      m8, m8
    vmovdqu     [r0], m8                ; store ctx_buf[0..15]

    vpxor       m10, m10, m0
    vpxor       m11, m11, m1
    vpsubd      m10, m10, m0
    vpsubd      m11, m11, m1
    vpslld      m10, m10, xm13
    vpslld      m11, m11, xm13
    vpsrad      m10, m10, xm13
    vpsrad      m11, m11, xm13

    vpackssdw   m10, m10, m11
    vpermq      m10, m10, 0xD8
    vmovdqu     [r1], m10

    add         r0, 32
    add         r1, 32
    add         r2, 32
    add         r3, 32
%if %1 == 1 || %1 == 3
    add         r4, 32
%endif
    sub         r5d, 16
    cmp         r5d, 16
    jge         .loop16

    ROW_PRED_CTX_SCALAR_TAIL 2, 2, %1, xm14
    RET
%endmacro

ROW_PRED_CTX_16_WIDE_AVX2 0, 11,  5,   11, 121
ROW_PRED_CTX_16_WIDE_AVX2 1, 11,  5,   11, 121
ROW_PRED_CTX_16_WIDE_AVX2 2, 910, 510,  9,  81
ROW_PRED_CTX_16_WIDE_AVX2 3, 910, 510,  9,  81
ROW_PRED_CTX_16_WIDE_AVX2 4, 5,   5,    5,   0
ROW_PRED_CTX_16_WIDE_AVX2 5, 510, 510,  5,   0

;==============================================================================
; row_pred_ctx_32_{0..5}_avx2 (int32_t samples -> int16_t ctx, int32_t diff)
; 8px/iter + scalar tail
;==============================================================================
; Pack low 8 bits of 8x int32_t in %1 into low 8 bytes of xmm %2 (dup in high 8B)
%macro PACK_D32_TO_B8_AVX2 2
    vpand       %1, %1, [pd_00ff]
    vpackusdw   %1, %1, %1
    vpermq      %1, %1, 0xD8
    vpackuswb   %2, %2, %2
%endmacro

%macro ROW_PRED_CTX_32_AVX2 5
INIT_YMM avx2
cglobal ffv1_row_pred_ctx_32_%1, 7, 15, 16
    mov         r7d, 32
    sub         r7d, r6d                ; sh = 32 - bits
    vmovd       xm14, r7d
    vpxor       m15, m15, m15

    cmp         r5d, 8
    jl          .scalar_check
.loop8:
    vmovdqu     m0, [r2 - 4]            ; L
    vmovdqu     m1, [r3 - 4]            ; LT
    vmovdqu     m2, [r3]                ; T

    vpsubd      m8, m0, m1
    PACK_D32_TO_B8_AVX2 m8, xm8         ; xm8 = d0 (8 bytes)
    vpsubd      m9, m1, m2
    PACK_D32_TO_B8_AVX2 m9, xm9         ; xm9 = d1 (8 bytes)

    ; mid_pred + diff -> m10
    vpaddd      m3, m0, m2
    vpsubd      m3, m3, m1
    vpminsd     m4, m0, m2
    vpmaxsd     m0, m0, m2
    vpmaxsd     m4, m4, m3
    vpminsd     m4, m4, m0
    vmovdqu     m5, [r2]                ; cur
    vpsubd      m10, m5, m4             ; diff

    QUANT_AVX2  xm8, xm15, xm0, xm1, xm3, %2
    QUANT_AVX2  xm9, xm15, xm0, xm1, xm3, %2
    COMBINE_S01_B xm8, xm9, xm0, %4

%if %5 != 0
    vmovdqu     m0, [r3 + 4]            ; RT
    vpsubd      m9, m2, m0
    PACK_D32_TO_B8_AVX2 m9, xm9         ; xm9 = d2
%if %1 == 1 || %1 == 3
    QUANT_AVX2  xm9, xm15, xm0, xm1, xm3, %3
    vmovdqu     m0, [r4]                ; TT
    vpsubd      m11, m0, m2
    PACK_D32_TO_B8_AVX2 m11, xm11       ; xm11 = d4
    QUANT_AVX2  xm11, xm15, xm0, xm1, xm3, %3
    vmovdqu     m0, [r2 - 8]            ; LL
    vmovdqu     m1, [r2 - 4]            ; L
    vpsubd      m12, m0, m1
    PACK_D32_TO_B8_AVX2 m12, xm12       ; xm12 = d3
    QUANT_AVX2  xm12, xm15, xm0, xm1, xm3, %3
    COMBINE_S234_B xm9, xm12, xm11, xm0
%else
    QUANT_AVX2  xm9, xm15, xm0, xm1, xm3, %2
%endif
%endif

    vpmovsxbw   xm8, xm8                ; s01 (8x int16_t)
%if %5 != 0
    vpmovsxbw   xm9, xm9                ; s234 (8x int16_t)
%if %5 == 121
    vpmullw     xm9, xm9, [pw_121]
%else
    vpmullw     xm9, xm9, [pw_81]
%endif
    vpaddw      xm8, xm8, xm9           ; ctx (8x int16_t)
%endif

    vpmovsxwd   m0, xm8
    vpsrad      m0, m0, 31              ; mask (8x int32_t)
    vpabsw      xm8, xm8
    vmovdqu     [r0], xm8

    vpxor       m10, m10, m0
    vpsubd      m10, m10, m0
    vpslld      m10, m10, xm14
    vpsrad      m10, m10, xm14
    vmovdqu     [r1], m10

    add         r0, 16
    add         r1, 32
    add         r2, 32
    add         r3, 32
%if %1 == 1 || %1 == 3
    add         r4, 32
%endif
    sub         r5d, 8
    cmp         r5d, 8
    jge         .loop8

    ROW_PRED_CTX_SCALAR_TAIL 4, 4, %1, xm14
    RET
%endmacro

ROW_PRED_CTX_32_AVX2 0, 11,  5,   11, 121
ROW_PRED_CTX_32_AVX2 1, 11,  5,   11, 121
ROW_PRED_CTX_32_AVX2 2, 910, 510,  9,  81
ROW_PRED_CTX_32_AVX2 3, 910, 510,  9,  81
ROW_PRED_CTX_32_AVX2 4, 5,   5,    5,   0
ROW_PRED_CTX_32_AVX2 5, 510, 510,  5,   0

;==============================================================================
; load_line_8_avx2 / load_line_16_shift_avx2
;==============================================================================
INIT_YMM avx2
cglobal ffv1_load_line_8, 3, 4, 2
    cmp         r2d, 32
    jl          .t16
.l32:
    vpmovzxbw   m0, [r1]
    vpmovzxbw   m1, [r1 + 16]
    vmovdqu     [r0],      m0
    vmovdqu     [r0 + 32], m1
    add         r1, 32
    add         r0, 64
    sub         r2d, 32
    cmp         r2d, 32
    jge         .l32
.t16:
    cmp         r2d, 16
    jl          .t1
    vpmovzxbw   m0, [r1]
    vmovdqu     [r0], m0
    add         r1, 16
    add         r0, 32
    sub         r2d, 16
.t1:
    test        r2d, r2d
    jle         .done
.s1:
    movzx       r3d, byte [r1]
    mov         word [r0], r3w
    inc         r1
    add         r0, 2
    dec         r2d
    jnz         .s1
.done:
    RET

INIT_YMM avx2
cglobal ffv1_load_line_16_shift, 4, 5, 3
    vmovd       xm2, r3d
    cmp         r2d, 32
    jl          .t16
.l32:
    vmovdqu     m0, [r1]
    vmovdqu     m1, [r1 + 32]
    vpsrlw      m0, m0, xm2
    vpsrlw      m1, m1, xm2
    vmovdqu     [r0],      m0
    vmovdqu     [r0 + 32], m1
    add         r1, 64
    add         r0, 64
    sub         r2d, 32
    cmp         r2d, 32
    jge         .l32
.t16:
    cmp         r2d, 16
    jl          .t1
    vmovdqu     m0, [r1]
    vpsrlw      m0, m0, xm2
    vmovdqu     [r0], m0
    add         r1, 32
    add         r0, 32
    sub         r2d, 16
.t1:
    test        r2d, r2d
    jle         .done
.s1:
    movzx       r4d, word [r1]
    vmovd       xm0, r4d
    vpsrlw      xm0, xm0, xm2
    vmovd       r4d, xm0
    mov         word [r0], r4w
    add         r1, 2
    add         r0, 2
    dec         r2d
    jnz         .s1
.done:
    RET

;==============================================================================
; Forward RCT: rgb_rct_bgr0_16_avx2
; void (int16_t *dg, int16_t *db, int16_t *dr, int16_t *da,
;       const uint8_t *src, int w, int by, int ry, int offset)
;==============================================================================
INIT_YMM avx2
cglobal ffv1_rgb_rct_bgr0_16, 9, 13, 12, dg, db, dr, da, src, w, by, ry, off
    vmovd       xm11, offd
    vpbroadcastw m11, xm11              ; m11 = offset
    vmovdqa     m9,  [pb_bgr0_shuf]
    vmovdqa     m10, [pd_deint_4x2]

    cmp         byd, 1
    jne         .gen_setup
    cmp         ryd, 1
    jne         .gen_setup

    ; Fast path: by == 1 && ry == 1
    cmp         wd, 16
    jl          .scalar_check
.fast16:
    vmovdqu     m0, [srcq]
    vmovdqu     m1, [srcq + 32]
    vpshufb     m0, m0, m9
    vpshufb     m1, m1, m9
    vpermd      m0, m10, m0             ; [B0..7, G0..7 | R0..7, A0..7]
    vpermd      m1, m10, m1             ; [B8..15,G8..15| R8..15,A8..15]
    vpunpcklqdq m2, m0, m1              ; [B0..15 | R0..15]
    vpunpckhqdq m3, m0, m1              ; [G0..15 | A0..15]
    vpmovzxbw   m4, xm2                 ; B[0..15]
    vpmovzxbw   m5, xm3                 ; G[0..15]
    vextracti128 xm6, m2, 1
    vpmovzxbw   m6, xm6                 ; R[0..15]
    test        daq, daq
    jz          .fast16_no_a
    vextracti128 xm7, m3, 1
    vpmovzxbw   m7, xm7                 ; A[0..15]
    vmovdqu     [daq], m7
    add         daq, 32
.fast16_no_a:
    vpsubw      m4, m4, m5              ; b -= g
    vpsubw      m6, m6, m5              ; r -= g
    vpaddw      m0, m4, m6
    vpsraw      m0, m0, 2
    vpaddw      m5, m5, m0              ; g += (b + r) >> 2
    vpaddw      m4, m4, m11             ; b += offset
    vpaddw      m6, m6, m11             ; r += offset
    vmovdqu     [dgq], m5
    vmovdqu     [dbq], m4
    vmovdqu     [drq], m6
    add         srcq, 64
    add         dgq,  32
    add         dbq,  32
    add         drq,  32
    sub         wd,   16
    cmp         wd,   16
    jge         .fast16
    jmp         .scalar_check

.gen_setup:
    vmovd       xm8, byd
    vpbroadcastw m8, xm8                ; m8 = by
    vmovd       xm7, ryd
    vpbroadcastw m7, xm7                ; m7 = ry
    cmp         wd, 16
    jl          .scalar_check
.gen16:
    vmovdqu     m0, [srcq]
    vmovdqu     m1, [srcq + 32]
    vpshufb     m0, m0, m9
    vpshufb     m1, m1, m9
    vpermd      m0, m10, m0
    vpermd      m1, m10, m1
    vpunpcklqdq m2, m0, m1
    vpunpckhqdq m3, m0, m1
    vpmovzxbw   m4, xm2                 ; B
    vpmovzxbw   m5, xm3                 ; G
    vextracti128 xm6, m2, 1
    vpmovzxbw   m6, xm6                 ; R
    test        daq, daq
    jz          .gen16_no_a
    vextracti128 xm0, m3, 1
    vpmovzxbw   m0, xm0
    vmovdqu     [daq], m0
    add         daq, 32
.gen16_no_a:
    vpsubw      m4, m4, m5
    vpsubw      m6, m6, m5
    vpmullw     m0, m4, m8
    vpmullw     m1, m6, m7
    vpaddw      m0, m0, m1
    vpsraw      m0, m0, 2
    vpaddw      m5, m5, m0
    vpaddw      m4, m4, m11
    vpaddw      m6, m6, m11
    vmovdqu     [dgq], m5
    vmovdqu     [dbq], m4
    vmovdqu     [drq], m6
    add         srcq, 64
    add         dgq,  32
    add         dbq,  32
    add         drq,  32
    sub         wd,   16
    cmp         wd,   16
    jge         .gen16

.scalar_check:
    test        wd, wd
    jle         .done
.scalar:
    movzx       r9d,  byte [srcq]       ; b
    movzx       r10d, byte [srcq + 1]   ; g
    movzx       r11d, byte [srcq + 2]   ; r
    test        daq,  daq
    jz          .s_no_a
    movzx       r12d, byte [srcq + 3]   ; a
    mov         word [daq], r12w
    add         daq, 2
.s_no_a:
    sub         r9d,  r10d              ; b -= g
    sub         r11d, r10d              ; r -= g
    mov         r12d, r9d
    imul        r12d, byd
    push        r9
    mov         r9d,  r11d
    imul        r9d,  ryd
    add         r12d, r9d
    pop         r9
    sar         r12d, 2
    add         r10d, r12d              ; g += ...
    add         r9d,  offd              ; b += off
    add         r11d, offd              ; r += off
    mov         word [dgq], r10w
    mov         word [dbq], r9w
    mov         word [drq], r11w
    add         srcq, 4
    add         dgq,  2
    add         dbq,  2
    add         drq,  2
    dec         wd
    jnz         .scalar
.done:
    RET

;==============================================================================
; Forward RCT: rgb_rct_planar_16_avx2
; void (int16_t *dg, int16_t *db, int16_t *dr,
;       const uint16_t *sg, const uint16_t *sb, const uint16_t *sr,
;       int w, int by, int ry, int offset)
;==============================================================================
INIT_YMM avx2
cglobal ffv1_rgb_rct_planar_16, 10, 14, 8, dg, db, dr, sg, sb, sr, w, by, ry, off
    cmp         byd, 1
    jne         .gen_setup
    cmp         ryd, 1
    jne         .gen_setup

    ; Fast path (by == 1 && ry == 1): 16px/iter in int16_t (safe up to 14-bit)
    vmovd       xm7, offd
    vpbroadcastw m7, xm7
    cmp         wd, 16
    jl          .scalar_check
.fast16:
    vmovdqu     m0, [sgq]               ; g
    vmovdqu     m1, [sbq]               ; b
    vmovdqu     m2, [srq]               ; r
    vpsubw      m1, m1, m0              ; b -= g
    vpsubw      m2, m2, m0              ; r -= g
    vpaddw      m3, m1, m2
    vpsraw      m3, m3, 2
    vpaddw      m0, m0, m3              ; g += (b + r) >> 2
    vpaddw      m1, m1, m7              ; b += offset
    vpaddw      m2, m2, m7              ; r += offset
    vmovdqu     [dgq], m0
    vmovdqu     [dbq], m1
    vmovdqu     [drq], m2
    add         sgq, 32
    add         sbq, 32
    add         srq, 32
    add         dgq, 32
    add         dbq, 32
    add         drq, 32
    sub         wd,  16
    cmp         wd,  16
    jge         .fast16
    jmp         .scalar_check

.gen_setup:
    ; General path: 8px/iter widened to int32_t (zero overflow even for 14-bit by=4)
    vmovd       xm5, byd
    vpbroadcastd m5, xm5
    vmovd       xm6, ryd
    vpbroadcastd m6, xm6
    vmovd       xm7, offd
    vpbroadcastd m7, xm7
    cmp         wd, 8
    jl          .scalar_check
.gen8:
    vpmovzxwd   m0, [sgq]               ; g (8x int32_t)
    vpmovzxwd   m1, [sbq]               ; b
    vpmovzxwd   m2, [srq]               ; r
    vpsubd      m1, m1, m0
    vpsubd      m2, m2, m0
    vpmulld     m3, m1, m5
    vpmulld     m4, m2, m6
    vpaddd      m3, m3, m4
    vpsrad      m3, m3, 2
    vpaddd      m0, m0, m3
    vpaddd      m1, m1, m7
    vpaddd      m2, m2, m7
    vpackssdw   m0, m0, m0
    vpackssdw   m1, m1, m1
    vpackssdw   m2, m2, m2
    vpermq      m0, m0, 0xD8
    vpermq      m1, m1, 0xD8
    vpermq      m2, m2, 0xD8
    vmovdqu     [dgq], xm0
    vmovdqu     [dbq], xm1
    vmovdqu     [drq], xm2
    add         sgq, 16
    add         sbq, 16
    add         srq, 16
    add         dgq, 16
    add         dbq, 16
    add         drq, 16
    sub         wd,  8
    cmp         wd,  8
    jge         .gen8

.scalar_check:
    test        wd, wd
    jle         .done
.scalar:
    movzx       r10d, word [sgq]        ; g
    movzx       r11d, word [sbq]        ; b
    movzx       r12d, word [srq]        ; r
    sub         r11d, r10d
    sub         r12d, r10d
    mov         r13d, r11d
    imul        r13d, byd
    push        r11
    mov         r11d, r12d
    imul        r11d, ryd
    add         r13d, r11d
    pop         r11
    sar         r13d, 2
    add         r10d, r13d
    add         r11d, offd
    add         r12d, offd
    mov         word [dgq], r10w
    mov         word [dbq], r11w
    mov         word [drq], r12w
    add         sgq, 2
    add         sbq, 2
    add         srq, 2
    add         dgq, 2
    add         dbq, 2
    add         drq, 2
    dec         wd
    jnz         .scalar
.done:
    RET

;==============================================================================
; Forward RCT: rgb_rct_planar_32_avx2
;==============================================================================
INIT_YMM avx2
cglobal ffv1_rgb_rct_planar_32, 10, 14, 8, dg, db, dr, sg, sb, sr, w, by, ry, off
    vmovd       xm7, offd
    vpbroadcastd m7, xm7
    cmp         byd, 1
    jne         .gen_setup
    cmp         ryd, 1
    jne         .gen_setup

    cmp         wd, 8
    jl          .scalar_check
.fast8:
    vpmovzxwd   m0, [sgq]
    vpmovzxwd   m1, [sbq]
    vpmovzxwd   m2, [srq]
    vpsubd      m1, m1, m0
    vpsubd      m2, m2, m0
    vpaddd      m3, m1, m2
    vpsrad      m3, m3, 2
    vpaddd      m0, m0, m3
    vpaddd      m1, m1, m7
    vpaddd      m2, m2, m7
    vmovdqu     [dgq], m0
    vmovdqu     [dbq], m1
    vmovdqu     [drq], m2
    add         sgq, 16
    add         sbq, 16
    add         srq, 16
    add         dgq, 32
    add         dbq, 32
    add         drq, 32
    sub         wd,  8
    cmp         wd,  8
    jge         .fast8
    jmp         .scalar_check

.gen_setup:
    vmovd       xm5, byd
    vpbroadcastd m5, xm5
    vmovd       xm6, ryd
    vpbroadcastd m6, xm6
    cmp         wd, 8
    jl          .scalar_check
.gen8:
    vpmovzxwd   m0, [sgq]
    vpmovzxwd   m1, [sbq]
    vpmovzxwd   m2, [srq]
    vpsubd      m1, m1, m0
    vpsubd      m2, m2, m0
    vpmulld     m3, m1, m5
    vpmulld     m4, m2, m6
    vpaddd      m3, m3, m4
    vpsrad      m3, m3, 2
    vpaddd      m0, m0, m3
    vpaddd      m1, m1, m7
    vpaddd      m2, m2, m7
    vmovdqu     [dgq], m0
    vmovdqu     [dbq], m1
    vmovdqu     [drq], m2
    add         sgq, 16
    add         sbq, 16
    add         srq, 16
    add         dgq, 32
    add         dbq, 32
    add         drq, 32
    sub         wd,  8
    cmp         wd,  8
    jge         .gen8

.scalar_check:
    test        wd, wd
    jle         .done
.scalar:
    movzx       r10d, word [sgq]
    movzx       r11d, word [sbq]
    movzx       r12d, word [srq]
    sub         r11d, r10d
    sub         r12d, r10d
    mov         r13d, r11d
    imul        r13d, byd
    push        r11
    mov         r11d, r12d
    imul        r11d, ryd
    add         r13d, r11d
    pop         r11
    sar         r13d, 2
    add         r10d, r13d
    add         r11d, offd
    add         r12d, offd
    mov         dword [dgq], r10d
    mov         dword [dbq], r11d
    mov         dword [drq], r12d
    add         sgq, 2
    add         sbq, 2
    add         srq, 2
    add         dgq, 4
    add         dbq, 4
    add         drq, 4
    dec         wd
    jnz         .scalar
.done:
    RET

;==============================================================================
; Forward RCT: rgb_rct_rgb48_32_avx2
; void (int32_t *dg, int32_t *db, int32_t *dr, const uint16_t *src, int w,
;       int by, int ry, int offset)
; 4px/iter (exact 24B read, zero overread!)
;==============================================================================
INIT_XMM avx2
cglobal ffv1_rgb_rct_rgb48_32, 8, 12, 14, dg, db, dr, src, w, by, ry, off
    vmovd       m7,  offd
    vpbroadcastd m7, m7
    vmovdqa     m8,  [pb_rgb48_r0]
    vmovdqa     m9,  [pb_rgb48_r1]
    vmovdqa     m10, [pb_rgb48_g0]
    vmovdqa     m11, [pb_rgb48_g1]
    vmovdqa     m12, [pb_rgb48_b0]
    vmovdqa     m13, [pb_rgb48_b1]

    cmp         byd, 1
    jne         .gen_setup
    cmp         ryd, 1
    jne         .gen_setup

    cmp         wd, 4
    jl          .scalar_check
.fast4:
    vmovdqu     m0, [srcq]              ; 16B
    vmovq       m1, [srcq + 16]         ; 8B (exact 24B)
    vpshufb     m2, m0, m8
    vpshufb     m3, m1, m9
    vpor        m2, m2, m3              ; R[0..3] (int32_t)
    vpshufb     m4, m0, m10
    vpshufb     m3, m1, m11
    vpor        m4, m4, m3              ; G[0..3]
    vpshufb     m5, m0, m12
    vpshufb     m3, m1, m13
    vpor        m5, m5, m3              ; B[0..3]
    vpsubd      m5, m5, m4              ; b -= g
    vpsubd      m2, m2, m4              ; r -= g
    vpaddd      m0, m5, m2
    vpsrad      m0, m0, 2
    vpaddd      m4, m4, m0              ; g += (b + r) >> 2
    vpaddd      m5, m5, m7              ; b += offset
    vpaddd      m2, m2, m7              ; r += offset
    vmovdqu     [dgq], m4
    vmovdqu     [dbq], m5
    vmovdqu     [drq], m2
    add         srcq, 24
    add         dgq,  16
    add         dbq,  16
    add         drq,  16
    sub         wd,   4
    cmp         wd,   4
    jge         .fast4
    jmp         .scalar_check

.gen_setup:
    vmovd       m6, byd
    vpbroadcastd m6, m6
    cmp         wd, 4
    jl          .scalar_check
.gen4:
    vmovdqu     m0, [srcq]
    vmovq       m1, [srcq + 16]
    vpshufb     m2, m0, m8
    vpshufb     m3, m1, m9
    vpor        m2, m2, m3              ; R
    vpshufb     m4, m0, m10
    vpshufb     m3, m1, m11
    vpor        m4, m4, m3              ; G
    vpshufb     m5, m0, m12
    vpshufb     m3, m1, m13
    vpor        m5, m5, m3              ; B
    vpsubd      m5, m5, m4
    vpsubd      m2, m2, m4
    vpmulld     m0, m5, m6              ; b * by
    vmovd       m1, ryd
    vpbroadcastd m1, m1
    vpmulld     m1, m2, m1              ; r * ry
    vpaddd      m0, m0, m1
    vpsrad      m0, m0, 2
    vpaddd      m4, m4, m0
    vpaddd      m5, m5, m7
    vpaddd      m2, m2, m7
    vmovdqu     [dgq], m4
    vmovdqu     [dbq], m5
    vmovdqu     [drq], m2
    add         srcq, 24
    add         dgq,  16
    add         dbq,  16
    add         drq,  16
    sub         wd,   4
    cmp         wd,   4
    jge         .gen4

.scalar_check:
    test        wd, wd
    jle         .done
.scalar:
    movzx       r8d,  word [srcq]       ; r
    movzx       r9d,  word [srcq + 2]   ; g
    movzx       r10d, word [srcq + 4]   ; b
    sub         r10d, r9d               ; b -= g
    sub         r8d,  r9d               ; r -= g
    mov         r11d, r10d
    imul        r11d, byd
    push        r10
    mov         r10d, r8d
    imul        r10d, ryd
    add         r11d, r10d
    pop         r10
    sar         r11d, 2
    add         r9d,  r11d
    add         r10d, offd
    add         r8d,  offd
    mov         dword [dgq], r9d
    mov         dword [dbq], r10d
    mov         dword [drq], r8d
    add         srcq, 6
    add         dgq,  4
    add         dbq,  4
    add         drq,  4
    dec         wd
    jnz         .scalar
.done:
    RET

;==============================================================================
; Forward RCT: rgb_rct_rgba64_32_avx2
; void (int32_t *dg, int32_t *db, int32_t *dr, int32_t *da,
;       const uint16_t *src, int w, int by, int ry, int offset)
; 8px/iter (exact 64B read)
;==============================================================================
INIT_YMM avx2
cglobal ffv1_rgb_rct_rgba64_32, 9, 13, 12, dg, db, dr, da, src, w, by, ry, off
    vmovd       xm11, offd
    vpbroadcastd m11, xm11
    vmovdqa     m9,  [pb_rgba64_shuf]
    vmovdqa     m10, [pd_deint_4x2]

    cmp         byd, 1
    jne         .gen_setup
    cmp         ryd, 1
    jne         .gen_setup

    cmp         wd, 8
    jl          .scalar_check
.fast8:
    vmovdqu     m0, [srcq]
    vmovdqu     m1, [srcq + 32]
    vpshufb     m0, m0, m9
    vpshufb     m1, m1, m9
    vpermd      m0, m10, m0             ; [R0..3, G0..3 | B0..3, A0..3]
    vpermd      m1, m10, m1             ; [R4..7, G4..7 | B4..7, A4..7]
    vpunpcklqdq m2, m0, m1              ; [R0..7 | B0..7]
    vpunpckhqdq m3, m0, m1              ; [G0..7 | A0..7]
    vpmovzxwd   m4, xm2                 ; R[0..7]
    vpmovzxwd   m5, xm3                 ; G[0..7]
    vextracti128 xm6, m2, 1
    vpmovzxwd   m6, xm6                 ; B[0..7]
    test        daq, daq
    jz          .fast8_no_a
    vextracti128 xm7, m3, 1
    vpmovzxwd   m7, xm7                 ; A[0..7]
    vmovdqu     [daq], m7
    add         daq, 32
.fast8_no_a:
    vpsubd      m6, m6, m5              ; b -= g
    vpsubd      m4, m4, m5              ; r -= g
    vpaddd      m0, m6, m4
    vpsrad      m0, m0, 2
    vpaddd      m5, m5, m0              ; g += (b + r) >> 2
    vpaddd      m6, m6, m11
    vpaddd      m4, m4, m11
    vmovdqu     [dgq], m5
    vmovdqu     [dbq], m6
    vmovdqu     [drq], m4
    add         srcq, 64
    add         dgq,  32
    add         dbq,  32
    add         drq,  32
    sub         wd,   8
    cmp         wd,   8
    jge         .fast8
    jmp         .scalar_check

.gen_setup:
    vmovd       xm8, byd
    vpbroadcastd m8, xm8
    vmovd       xm7, ryd
    vpbroadcastd m7, xm7
    cmp         wd, 8
    jl          .scalar_check
.gen8:
    vmovdqu     m0, [srcq]
    vmovdqu     m1, [srcq + 32]
    vpshufb     m0, m0, m9
    vpshufb     m1, m1, m9
    vpermd      m0, m10, m0
    vpermd      m1, m10, m1
    vpunpcklqdq m2, m0, m1
    vpunpckhqdq m3, m0, m1
    vpmovzxwd   m4, xm2                 ; R
    vpmovzxwd   m5, xm3                 ; G
    vextracti128 xm6, m2, 1
    vpmovzxwd   m6, xm6                 ; B
    test        daq, daq
    jz          .gen8_no_a
    vextracti128 xm0, m3, 1
    vpmovzxwd   m0, xm0
    vmovdqu     [daq], m0
    add         daq, 32
.gen8_no_a:
    vpsubd      m6, m6, m5
    vpsubd      m4, m4, m5
    vpmulld     m0, m6, m8
    vpmulld     m1, m4, m7
    vpaddd      m0, m0, m1
    vpsrad      m0, m0, 2
    vpaddd      m5, m5, m0
    vpaddd      m6, m6, m11
    vpaddd      m4, m4, m11
    vmovdqu     [dgq], m5
    vmovdqu     [dbq], m6
    vmovdqu     [drq], m4
    add         srcq, 64
    add         dgq,  32
    add         dbq,  32
    add         drq,  32
    sub         wd,   8
    cmp         wd,   8
    jge         .gen8

.scalar_check:
    test        wd, wd
    jle         .done
.scalar:
    movzx       r9d,  word [srcq]       ; r
    movzx       r10d, word [srcq + 2]   ; g
    movzx       r11d, word [srcq + 4]   ; b
    test        daq,  daq
    jz          .s_no_a
    movzx       r12d, word [srcq + 6]   ; a
    mov         dword [daq], r12d
    add         daq, 4
.s_no_a:
    sub         r11d, r10d              ; b -= g
    sub         r9d,  r10d              ; r -= g
    mov         r12d, r11d
    imul        r12d, byd
    push        r11
    mov         r11d, r9d
    imul        r11d, ryd
    add         r12d, r11d
    pop         r11
    sar         r12d, 2
    add         r10d, r12d
    add         r11d, offd
    add         r9d,  offd
    mov         dword [dgq], r10d
    mov         dword [dbq], r11d
    mov         dword [drq], r9d
    add         srcq, 8
    add         dgq,  4
    add         dbq,  4
    add         drq,  4
    dec         wd
    jnz         .scalar
.done:
    RET

;==============================================================================
; FFV1 v4 RCT 15-candidate search: rct_search_line_avx2
; void (int32_t stat[15], const int32_t *bg, const int32_t *bb,
;       const int32_t *br, int w)
; 8px/iter, zero multiplies (pure shift/add/abs/acc)!
;==============================================================================
%macro ACC_CAND_AVX2 2
    vpabsd      %1, %1
    vpaddd      %1, %1, [rsp + (%2)*32]
    vmovdqa     [rsp + (%2)*32], %1
%endmacro

INIT_YMM avx2
cglobal ffv1_rct_search_line, 5, 10, 12, -15*32, stat, bg, bb, br, w
    cmp         wd, 8
    jl          .scalar_check

    vpxor       m0, m0, m0
%assign _k 0
%rep 15
    vmovdqa     [rsp + _k*32], m0
%assign _k _k + 1
%endrep

.loop8:
    vmovdqu     m0, [bgq]               ; bg
    vmovdqu     m1, [bbq]               ; bb
    vmovdqu     m2, [brq]               ; br

    vpaddd      m3, m1, m1              ; b2 = 2*bb
    vpaddd      m4, m3, m1              ; b3 = 3*bb
    vpaddd      m5, m2, m2              ; r2 = 2*br
    vpaddd      m6, m5, m2              ; r3 = 3*br
    vpaddd      m7, m1, m2              ; rb = br + bb

    ; 0: {0,0} -> |bg|
    vpabsd      m8, m0
    vpaddd      m8, m8, [rsp + 0*32]
    vmovdqa     [rsp + 0*32], m8

    ; 1: {1,1} -> |bg + ((br + bb) >> 2)|
    vpsrad      m8, m7, 2
    vpaddd      m8, m8, m0
    ACC_CAND_AVX2 m8, 1

    ; 2: {2,2} -> |bg + ((2*br + 2*bb) >> 2)| == |bg + ((br + bb) >> 1)|
    vpsrad      m8, m7, 1
    vpaddd      m8, m8, m0
    ACC_CAND_AVX2 m8, 2

    ; 3: {0,2} -> |bg + (bb >> 1)|
    vpsrad      m8, m1, 1
    vpaddd      m8, m8, m0
    ACC_CAND_AVX2 m8, 3

    ; 4: {2,0} -> |bg + (br >> 1)|
    vpsrad      m8, m2, 1
    vpaddd      m8, m8, m0
    ACC_CAND_AVX2 m8, 4

    ; 5: {4,0} -> |bg + br|
    vpaddd      m8, m0, m2
    ACC_CAND_AVX2 m8, 5

    ; 6: {0,4} -> |bg + bb|
    vpaddd      m8, m0, m1
    ACC_CAND_AVX2 m8, 6

    ; 7: {0,3} -> |bg + ((3*bb) >> 2)|
    vpsrad      m8, m4, 2
    vpaddd      m8, m8, m0
    ACC_CAND_AVX2 m8, 7

    ; 8: {3,0} -> |bg + ((3*br) >> 2)|
    vpsrad      m8, m6, 2
    vpaddd      m8, m8, m0
    ACC_CAND_AVX2 m8, 8

    ; 9: {3,1} -> |bg + ((3*br + bb) >> 2)|
    vpaddd      m8, m6, m1
    vpsrad      m8, m8, 2
    vpaddd      m8, m8, m0
    ACC_CAND_AVX2 m8, 9

    ; 10: {1,3} -> |bg + ((br + 3*bb) >> 2)|
    vpaddd      m8, m2, m4
    vpsrad      m8, m8, 2
    vpaddd      m8, m8, m0
    ACC_CAND_AVX2 m8, 10

    ; 11: {1,2} -> |bg + ((br + 2*bb) >> 2)|
    vpaddd      m8, m2, m3
    vpsrad      m8, m8, 2
    vpaddd      m8, m8, m0
    ACC_CAND_AVX2 m8, 11

    ; 12: {2,1} -> |bg + ((2*br + bb) >> 2)|
    vpaddd      m8, m5, m1
    vpsrad      m8, m8, 2
    vpaddd      m8, m8, m0
    ACC_CAND_AVX2 m8, 12

    ; 13: {0,1} -> |bg + (bb >> 2)|
    vpsrad      m8, m1, 2
    vpaddd      m8, m8, m0
    ACC_CAND_AVX2 m8, 13

    ; 14: {1,0} -> |bg + (br >> 2)|
    vpsrad      m8, m2, 2
    vpaddd      m8, m8, m0
    ACC_CAND_AVX2 m8, 14

    add         bgq, 32
    add         bbq, 32
    add         brq, 32
    sub         wd,  8
    cmp         wd,  8
    jge         .loop8

    ; Horizontal sum all 15 accumulators into stat[0..14]
%assign _k 0
%rep 15
    vmovdqa     m0, [rsp + _k*32]
    vextracti128 xm1, m0, 1
    vpaddd      xm0, xm0, xm1
    vpshufd     xm1, xm0, 0x4E
    vpaddd      xm0, xm0, xm1
    vpshufd     xm1, xm0, 0xB1
    vpaddd      xm0, xm0, xm1
    vmovd       r5d, xm0
    add         dword [statq + _k*4], r5d
%assign _k _k + 1
%endrep

.scalar_check:
    test        wd, wd
    jle         .done
%macro SCALAR_CAND 2
    mov         r9d, %1
    sar         r9d, 2
    add         r9d, r5d
    mov         r8d, r9d
    sar         r8d, 31
    xor         r9d, r8d
    sub         r9d, r8d
    add         dword [statq + (%2)*4], r9d
%endmacro
.scalar:
    mov         r5d, [bgq]              ; g
    mov         r6d, [bbq]              ; b
    mov         r7d, [brq]              ; r
    ; 0: |g|
    mov         r9d, r5d
    mov         r8d, r9d
    sar         r8d, 31
    xor         r9d, r8d
    sub         r9d, r8d
    add         dword [statq + 0], r9d
    ; 1: {1,1}
    lea         r9d, [r7d + r6d]
    SCALAR_CAND r9d, 1
    ; 2: {2,2}
    lea         r9d, [r7d + r6d]
    add         r9d, r9d
    SCALAR_CAND r9d, 2
    ; 3: {0,2}
    lea         r9d, [r6d + r6d]
    SCALAR_CAND r9d, 3
    ; 4: {2,0}
    lea         r9d, [r7d + r7d]
    SCALAR_CAND r9d, 4
    ; 5: {4,0}
    lea         r9d, [r5d + r7d]
    mov         r8d, r9d
    sar         r8d, 31
    xor         r9d, r8d
    sub         r9d, r8d
    add         dword [statq + 20], r9d
    ; 6: {0,4}
    lea         r9d, [r5d + r6d]
    mov         r8d, r9d
    sar         r8d, 31
    xor         r9d, r8d
    sub         r9d, r8d
    add         dword [statq + 24], r9d
    ; 7: {0,3}
    lea         r9d, [r6d + r6d*2]
    SCALAR_CAND r9d, 7
    ; 8: {3,0}
    lea         r9d, [r7d + r7d*2]
    SCALAR_CAND r9d, 8
    ; 9: {3,1}
    lea         r9d, [r7d + r7d*2]
    add         r9d, r6d
    SCALAR_CAND r9d, 9
    ; 10: {1,3}
    lea         r9d, [r6d + r6d*2]
    add         r9d, r7d
    SCALAR_CAND r9d, 10
    ; 11: {1,2}
    lea         r9d, [r7d + r6d*2]
    SCALAR_CAND r9d, 11
    ; 12: {2,1}
    lea         r9d, [r6d + r7d*2]
    SCALAR_CAND r9d, 12
    ; 13: {0,1}
    SCALAR_CAND r6d, 13
    ; 14: {1,0}
    SCALAR_CAND r7d, 14

    add         bgq, 4
    add         bbq, 4
    add         brq, 4
    dec         wd
    jnz         .scalar
.done:
    RET

%endif ; HAVE_AVX2_EXTERNAL

;==============================================================================
; AVX-512BW/VL Kernels (Skylake-X / Ice Lake / Zen 4+)
;==============================================================================
%if HAVE_AVX512_EXTERNAL

; Quantize signed int8_t vector %1 (ym or xm) in-place with AVX-512BW/VL!
; %1=dst/src, %2=zero, %3=one, %4=tmp_abs, %5=table_id (11, 5, 910, 510)
%macro QUANT_AVX512 5
    vpabsb      %4, %1
    vpmovb2m    k2, %1                  ; sign bit (1 iff d < 0, exact at -128!)
%if %5 == 11
    vpcmpub     k1, %4, [pb_u_1],  5
    vmovdqu8    %1{k1}{z}, %3
    vpcmpub     k1, %4, [pb_u_2],  5
    vpaddb      %1{k1}, %1, %3
    vpcmpub     k1, %4, [pb_u_5],  5
    vpaddb      %1{k1}, %1, %3
    vpcmpub     k1, %4, [pb_u_12], 5
    vpaddb      %1{k1}, %1, %3
    vpcmpub     k1, %4, [pb_u_35], 5
    vpaddb      %1{k1}, %1, %3
%elif %5 == 5
    vpcmpub     k1, %4, [pb_u_1],  5
    vmovdqu8    %1{k1}{z}, %3
    vpcmpub     k1, %4, [pb_u_4],  5
    vpaddb      %1{k1}, %1, %3
%elif %5 == 910
    vpcmpub     k1, %4, [pb_u_5],  5
    vmovdqu8    %1{k1}{z}, %3
    vpcmpub     k1, %4, [pb_u_13], 5
    vpaddb      %1{k1}, %1, %3
    vpcmpub     k1, %4, [pb_u_27], 5
    vpaddb      %1{k1}, %1, %3
    vpcmpub     k1, %4, [pb_u_56], 5
    vpaddb      %1{k1}, %1, %3
%else ; 510
    vpcmpub     k1, %4, [pb_u_11], 5
    vmovdqu8    %1{k1}{z}, %3
    vpcmpub     k1, %4, [pb_u_50], 5
    vpaddb      %1{k1}, %1, %3
%endif
    vpsubb      %1{k2}, %2, %1          ; negate where d < 0
%endmacro

; row_pred_ctx_16_{0..5}_avx512 (32px/iter with ZMM + vpmovwb/vpmovsxbw!)
%macro ROW_PRED_CTX_16_AVX512 5
INIT_ZMM avx512
cglobal ffv1_row_pred_ctx_16_%1, 7, 15, 16
    mov         r7d, 16
    sub         r7d, r6d
    vmovd       xm14, r7d               ; sh = 16 - bits
    vpxord      m15, m15, m15           ; m15 = 0
    vmovdqu8    ym13, [pb_1]            ; ym13 = 1

    cmp         r5d, 32
    jl          .tail16
.loop32:
    vmovdqu16   m0, [r2 - 2]            ; L  (32x int16_t)
    vmovdqu16   m1, [r3 - 2]            ; LT
    vmovdqu16   m2, [r3]                ; T

    vpsubw      m3, m0, m1
    vpmovwb     ym8, m3                 ; d0 (32 linear int8_t!)
    vpsubw      m3, m1, m2
    vpmovwb     ym9, m3                 ; d1 (32 linear int8_t!)

    ; median3(L, L + T - LT, T) & diff -> m10
    vpaddw      m3, m0, m2
    vpsubw      m3, m3, m1
    vpminsw     m4, m0, m2
    vpmaxsw     m0, m0, m2
    vpmaxsw     m4, m4, m3
    vpminsw     m4, m4, m0
    vmovdqu16   m5, [r2]                ; cur
    vpsubw      m10, m5, m4             ; diff

    QUANT_AVX512 ym8, ym15, ym13, ym0, %2
    QUANT_AVX512 ym9, ym15, ym13, ym0, %2
    COMBINE_S01_B ym8, ym9, ym0, %4

%if %5 != 0
    vmovdqu16   m0, [r3 + 2]            ; RT
    vpsubw      m3, m2, m0
    vpmovwb     ym9, m3                 ; d2
%if %1 == 1 || %1 == 3
    QUANT_AVX512 ym9, ym15, ym13, ym0, %3
    vmovdqu16   m0, [r4]                ; TT
    vpsubw      m3, m0, m2
    vpmovwb     ym11, m3                ; d4
    QUANT_AVX512 ym11, ym15, ym13, ym0, %3
    vmovdqu16   m0, [r2 - 4]            ; LL
    vmovdqu16   m1, [r2 - 2]            ; L
    vpsubw      m3, m0, m1
    vpmovwb     ym12, m3                ; d3
    QUANT_AVX512 ym12, ym15, ym13, ym0, %3
    COMBINE_S234_B ym9, ym12, ym11, ym0
%else
    QUANT_AVX512 ym9, ym15, ym13, ym0, %2
%endif
%endif

    vpmovsxbw   m0, ym8                 ; s01 (32x int16_t)
%if %5 != 0
    vpmovsxbw   m1, ym9                 ; s234 (32x int16_t)
%if %5 == 121
    vpmullw     m1, m1, [pw_121]
%else
    vpmullw     m1, m1, [pw_81]
%endif
    vpaddw      m0, m0, m1              ; ctx (32x int16_t)
%endif

    vpmovw2m    k1, m0                  ; 1 iff ctx < 0
    vpsubw      m0{k1},  m15, m0        ; |ctx|
    vpsubw      m10{k1}, m15, m10       ; diff = ctx < 0 ? -diff : diff
    vpsllw      m10, m10, xm14
    vpsraw      m10, m10, xm14

    vmovdqu16   [r0], m0
    vmovdqu16   [r1], m10

    add         r0, 64
    add         r1, 64
    add         r2, 64
    add         r3, 64
%if %1 == 1 || %1 == 3
    add         r4, 64
%endif
    sub         r5d, 32
    cmp         r5d, 32
    jge         .loop32

.tail16:
    cmp         r5d, 16
    jl          .scalar_check
    vmovdqu16   ym0, [r2 - 2]
    vmovdqu16   ym1, [r3 - 2]
    vmovdqu16   ym2, [r3]

    vpsubw      ym3, ym0, ym1
    vpmovwb     xm8, ym3
    vpsubw      ym3, ym1, ym2
    vpmovwb     xm9, ym3

    vpaddw      ym3, ym0, ym2
    vpsubw      ym3, ym3, ym1
    vpminsw     ym4, ym0, ym2
    vpmaxsw     ym0, ym0, ym2
    vpmaxsw     ym4, ym4, ym3
    vpminsw     ym4, ym4, ym0
    vmovdqu16   ym5, [r2]
    vpsubw      ym10, ym5, ym4

    QUANT_AVX512 xm8, xm15, xm13, xm0, %2
    QUANT_AVX512 xm9, xm15, xm13, xm0, %2
    COMBINE_S01_B xm8, xm9, xm0, %4

%if %5 != 0
    vmovdqu16   ym0, [r3 + 2]
    vpsubw      ym3, ym2, ym0
    vpmovwb     xm9, ym3
%if %1 == 1 || %1 == 3
    QUANT_AVX512 xm9, xm15, xm13, xm0, %3
    vmovdqu16   ym0, [r4]
    vpsubw      ym3, ym0, ym2
    vpmovwb     xm11, ym3
    QUANT_AVX512 xm11, xm15, xm13, xm0, %3
    vmovdqu16   ym0, [r2 - 4]
    vmovdqu16   ym1, [r2 - 2]
    vpsubw      ym3, ym0, ym1
    vpmovwb     xm12, ym3
    QUANT_AVX512 xm12, xm15, xm13, xm0, %3
    COMBINE_S234_B xm9, xm12, xm11, xm0
%else
    QUANT_AVX512 xm9, xm15, xm13, xm0, %2
%endif
%endif

    vpmovsxbw   ym0, xm8
%if %5 != 0
    vpmovsxbw   ym1, xm9
%if %5 == 121
    vpmullw     ym1, ym1, [pw_121]
%else
    vpmullw     ym1, ym1, [pw_81]
%endif
    vpaddw      ym0, ym0, ym1
%endif

    vpmovw2m    k1, ym0
    vpsubw      ym0{k1},  ym15, ym0
    vpsubw      ym10{k1}, ym15, ym10
    vpsllw      ym10, ym10, xm14
    vpsraw      ym10, ym10, xm14

    vmovdqu16   [r0], ym0
    vmovdqu16   [r1], ym10

    add         r0, 32
    add         r1, 32
    add         r2, 32
    add         r3, 32
%if %1 == 1 || %1 == 3
    add         r4, 32
%endif
    sub         r5d, 16

    ROW_PRED_CTX_SCALAR_TAIL 2, 2, %1, xm14
    RET
%endmacro

ROW_PRED_CTX_16_AVX512 0, 11,  5,   11, 121
ROW_PRED_CTX_16_AVX512 1, 11,  5,   11, 121
ROW_PRED_CTX_16_AVX512 2, 910, 510,  9,  81
ROW_PRED_CTX_16_AVX512 3, 910, 510,  9,  81
ROW_PRED_CTX_16_AVX512 4, 5,   5,    5,   0
ROW_PRED_CTX_16_AVX512 5, 510, 510,  5,   0

; row_pred_ctx_16_wide_{0..5}_avx512 (16px/iter with ZMM 32-bit mid_pred!)
%macro ROW_PRED_CTX_16_WIDE_AVX512 5
INIT_ZMM avx512
cglobal ffv1_row_pred_ctx_16_wide_%1, 7, 15, 16
    mov         r7d, 32
    sub         r7d, r6d
    vmovd       xm12, r7d               ; sh32 = 32 - bits
    mov         r7d, 16
    sub         r7d, r6d
    vmovd       xm14, r7d               ; sh16 = 16 - bits (for scalar tail)
    vpxord      m15, m15, m15
    vmovdqu8    xm13, [pb_1]

    cmp         r5d, 16
    jl          .scalar_check
.loop16:
    vmovdqu16   ym0, [r2 - 2]
    vmovdqu16   ym1, [r3 - 2]
    vmovdqu16   ym2, [r3]

    vpsubw      ym3, ym0, ym1
    vpmovwb     xm8, ym3
    vpsubw      ym3, ym1, ym2
    vpmovwb     xm9, ym3

    QUANT_AVX512 xm8, xm15, xm13, xm0, %2
    QUANT_AVX512 xm9, xm15, xm13, xm0, %2
    COMBINE_S01_B xm8, xm9, xm0, %4

%if %5 != 0
    vmovdqu16   ym0, [r3 + 2]
    vpsubw      ym3, ym2, ym0
    vpmovwb     xm9, ym3
%if %1 == 1 || %1 == 3
    QUANT_AVX512 xm9, xm15, xm13, xm0, %3
    vmovdqu16   ym0, [r4]
    vpsubw      ym3, ym0, ym2
    vpmovwb     xm10, ym3
    QUANT_AVX512 xm10, xm15, xm13, xm0, %3
    vmovdqu16   ym0, [r2 - 4]
    vmovdqu16   ym1, [r2 - 2]
    vpsubw      ym3, ym0, ym1
    vpmovwb     xm11, ym3
    QUANT_AVX512 xm11, xm15, xm13, xm0, %3
    COMBINE_S234_B xm9, xm11, xm10, xm0
%else
    QUANT_AVX512 xm9, xm15, xm13, xm0, %2
%endif
%endif

    vpmovsxbw   ym8, xm8
%if %5 != 0
    vpmovsxbw   ym9, xm9
%if %5 == 121
    vpmullw     ym9, ym9, [pw_121]
%else
    vpmullw     ym9, ym9, [pw_81]
%endif
    vpaddw      ym8, ym8, ym9           ; ctx (16x int16_t)
%endif

    ; 16x int32_t mid_pred + diff in ONE ZMM
    vpmovsxwd   m0, [r2 - 2]            ; L
    vpmovsxwd   m1, [r3 - 2]            ; LT
    vpmovsxwd   m2, [r3]                ; T
    vpaddd      m3, m0, m2
    vpsubd      m3, m3, m1
    vpminsd     m4, m0, m2
    vpmaxsd     m0, m0, m2
    vpmaxsd     m4, m4, m3
    vpminsd     m4, m4, m0
    vpmovsxwd   m5, [r2]                ; cur
    vpsubd      m10, m5, m4             ; diff (16x int32_t)

    vpmovw2m    k1, ym8
    vpsubw      ym8{k1}, ym15, ym8
    vpsubd      m10{k1}, m15,  m10
    vpslld      m10, m10, xm12
    vpsrad      m10, m10, xm12

    vmovdqu16   [r0], ym8
    vpmovdw     [r1], m10

    add         r0, 32
    add         r1, 32
    add         r2, 32
    add         r3, 32
%if %1 == 1 || %1 == 3
    add         r4, 32
%endif
    sub         r5d, 16
    cmp         r5d, 16
    jge         .loop16

    ROW_PRED_CTX_SCALAR_TAIL 2, 2, %1, xm14
    RET
%endmacro

ROW_PRED_CTX_16_WIDE_AVX512 0, 11,  5,   11, 121
ROW_PRED_CTX_16_WIDE_AVX512 1, 11,  5,   11, 121
ROW_PRED_CTX_16_WIDE_AVX512 2, 910, 510,  9,  81
ROW_PRED_CTX_16_WIDE_AVX512 3, 910, 510,  9,  81
ROW_PRED_CTX_16_WIDE_AVX512 4, 5,   5,    5,   0
ROW_PRED_CTX_16_WIDE_AVX512 5, 510, 510,  5,   0

; row_pred_ctx_32_{0..5}_avx512 (16px/iter with ZMM + vpmovdb!)
%macro ROW_PRED_CTX_32_AVX512 5
INIT_ZMM avx512
cglobal ffv1_row_pred_ctx_32_%1, 7, 15, 16
    mov         r7d, 32
    sub         r7d, r6d
    vmovd       xm14, r7d               ; sh = 32 - bits
    vpxord      m15, m15, m15
    vmovdqu8    xm13, [pb_1]

    cmp         r5d, 16
    jl          .scalar_check
.loop16:
    vmovdqu32   m0, [r2 - 4]            ; L  (16x int32_t)
    vmovdqu32   m1, [r3 - 4]            ; LT
    vmovdqu32   m2, [r3]                ; T

    vpsubd      m3, m0, m1
    vpmovdb     xm8, m3                 ; d0 (16 linear int8_t!)
    vpsubd      m3, m1, m2
    vpmovdb     xm9, m3                 ; d1

    vpaddd      m3, m0, m2
    vpsubd      m3, m3, m1
    vpminsd     m4, m0, m2
    vpmaxsd     m0, m0, m2
    vpmaxsd     m4, m4, m3
    vpminsd     m4, m4, m0
    vmovdqu32   m5, [r2]                ; cur
    vpsubd      m10, m5, m4             ; diff

    QUANT_AVX512 xm8, xm15, xm13, xm0, %2
    QUANT_AVX512 xm9, xm15, xm13, xm0, %2
    COMBINE_S01_B xm8, xm9, xm0, %4

%if %5 != 0
    vmovdqu32   m0, [r3 + 4]            ; RT
    vpsubd      m3, m2, m0
    vpmovdb     xm9, m3                 ; d2
%if %1 == 1 || %1 == 3
    QUANT_AVX512 xm9, xm15, xm13, xm0, %3
    vmovdqu32   m0, [r4]                ; TT
    vpsubd      m3, m0, m2
    vpmovdb     xm11, m3                ; d4
    QUANT_AVX512 xm11, xm15, xm13, xm0, %3
    vmovdqu32   m0, [r2 - 8]            ; LL
    vmovdqu32   m1, [r2 - 4]            ; L
    vpsubd      m3, m0, m1
    vpmovdb     xm12, m3                ; d3
    QUANT_AVX512 xm12, xm15, xm13, xm0, %3
    COMBINE_S234_B xm9, xm12, xm11, xm0
%else
    QUANT_AVX512 xm9, xm15, xm13, xm0, %2
%endif
%endif

    vpmovsxbw   ym8, xm8
%if %5 != 0
    vpmovsxbw   ym9, xm9
%if %5 == 121
    vpmullw     ym9, ym9, [pw_121]
%else
    vpmullw     ym9, ym9, [pw_81]
%endif
    vpaddw      ym8, ym8, ym9
%endif

    vpmovw2m    k1, ym8
    vpsubw      ym8{k1}, ym15, ym8
    vpsubd      m10{k1}, m15,  m10
    vpslld      m10, m10, xm14
    vpsrad      m10, m10, xm14

    vmovdqu16   [r0], ym8
    vmovdqu32   [r1], m10

    add         r0, 32
    add         r1, 64
    add         r2, 64
    add         r3, 64
%if %1 == 1 || %1 == 3
    add         r4, 64
%endif
    sub         r5d, 16
    cmp         r5d, 16
    jge         .loop16

    ROW_PRED_CTX_SCALAR_TAIL 4, 4, %1, xm14
    RET
%endmacro

ROW_PRED_CTX_32_AVX512 0, 11,  5,   11, 121
ROW_PRED_CTX_32_AVX512 1, 11,  5,   11, 121
ROW_PRED_CTX_32_AVX512 2, 910, 510,  9,  81
ROW_PRED_CTX_32_AVX512 3, 910, 510,  9,  81
ROW_PRED_CTX_32_AVX512 4, 5,   5,    5,   0
ROW_PRED_CTX_32_AVX512 5, 510, 510,  5,   0

; load_line_8_avx512 / load_line_16_shift_avx512
INIT_ZMM avx512
cglobal ffv1_load_line_8, 3, 4, 2
    cmp         r2d, 64
    jl          .t32
.l64:
    vpmovzxbw   m0, [r1]
    vpmovzxbw   m1, [r1 + 32]
    vmovdqu16   [r0],      m0
    vmovdqu16   [r0 + 64], m1
    add         r1, 64
    add         r0, 128
    sub         r2d, 64
    cmp         r2d, 64
    jge         .l64
.t32:
    cmp         r2d, 32
    jl          .t16
    vpmovzxbw   m0, [r1]
    vmovdqu16   [r0], m0
    add         r1, 32
    add         r0, 64
    sub         r2d, 32
.t16:
    cmp         r2d, 16
    jl          .t1
    vpmovzxbw   ym0, [r1]
    vmovdqu16   [r0], ym0
    add         r1, 16
    add         r0, 32
    sub         r2d, 16
.t1:
    test        r2d, r2d
    jle         .done
.s1:
    movzx       r3d, byte [r1]
    mov         word [r0], r3w
    inc         r1
    add         r0, 2
    dec         r2d
    jnz         .s1
.done:
    RET

INIT_ZMM avx512
cglobal ffv1_load_line_16_shift, 4, 5, 3
    vmovd       xm2, r3d
    cmp         r2d, 64
    jl          .t32
.l64:
    vmovdqu16   m0, [r1]
    vmovdqu16   m1, [r1 + 64]
    vpsrlw      m0, m0, xm2
    vpsrlw      m1, m1, xm2
    vmovdqu16   [r0],      m0
    vmovdqu16   [r0 + 64], m1
    add         r1, 128
    add         r0, 128
    sub         r2d, 64
    cmp         r2d, 64
    jge         .l64
.t32:
    cmp         r2d, 32
    jl          .t16
    vmovdqu16   m0, [r1]
    vpsrlw      m0, m0, xm2
    vmovdqu16   [r0], m0
    add         r1, 64
    add         r0, 64
    sub         r2d, 32
.t16:
    cmp         r2d, 16
    jl          .t1
    vmovdqu16   ym0, [r1]
    vpsrlw      ym0, ym0, xm2
    vmovdqu16   [r0], ym0
    add         r1, 32
    add         r0, 32
    sub         r2d, 16
.t1:
    test        r2d, r2d
    jle         .done
.s1:
    movzx       r4d, word [r1]
    vmovd       xm0, r4d
    vpsrlw      xm0, xm0, xm2
    vmovd       r4d, xm0
    mov         word [r0], r4w
    add         r1, 2
    add         r0, 2
    dec         r2d
    jnz         .s1
.done:
    RET

%endif ; HAVE_AVX512_EXTERNAL
%endif ; ARCH_X86_64
