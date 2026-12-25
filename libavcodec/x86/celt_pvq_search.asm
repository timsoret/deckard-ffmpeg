;******************************************************************************
;* SIMD optimized Opus encoder DSP function
;*
;* Copyright (C) 2017 Ivan Kalvachev <ikalvachev@gmail.com>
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

%ifdef __NASM_VER__
%use "smartalign"
ALIGNMODE p6
%endif

SECTION_RODATA 64

const_float_abs_mask:   times 8 dd 0x7fffffff
const_align_abs_edge:   times 8 dd 0

const_float_0_5:        times 8 dd 0.5
const_float_1:          times 8 dd 1.0
const_float_sign_mask:  times 8 dd 0x80000000

const_int32_offsets:
                        %rep 8
                                dd $-const_int32_offsets
                        %endrep

const_float_abs_mask_16:  times 16 dd 0x7fffffff
const_float_0_5_16:       times 16 dd 0.5
const_float_1_16:         times 16 dd 1.0
const_float_sign_mask_16: times 16 dd 0x80000000
const_load_mask_16:       times 16 dd 0xffffffff
                          times 16 dd 0x00000000
const_idx_0_15:           dd 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15
const_byte_offsets_16:    dd 0, 4, 8, 12, 16, 20, 24, 28, 32, 36, 40, 44, 48, 52, 56, 60
const_k16_mask:           dw 0x0000, 0x0001, 0x0003, 0x0007, 0x000f, 0x001f, 0x003f, 0x007f
                          dw 0x00ff, 0x01ff, 0x03ff, 0x07ff, 0x0fff, 0x1fff, 0x3fff, 0x7fff, 0xffff
SECTION .text

;
;   Setup High Register to be used
;   for holding memory constants
;
; %1 - the register to be used, assmues it is >= mm8
; %2 - name of the constant.
;
; Subsequent opcodes are going to use the constant in the form
; "addps m0, mm_const_name" and it would be turned into:
; "addps m0, [const_name]" on 32 bit arch or
; "addps m0, m8" on 64 bit arch
%macro SET_HI_REG_MM_CONSTANT 3 ; movop, reg, const_name
%if num_mmregs > 8
    %define  mm_%3   %2
    %{1}        %2, [%3]    ; movaps m8, [const_name]
%else
    %define  mm_%3  [%3]
%endif
%endmacro

;
;   Set Position Independent Code
;       Base address of a constant
; %1 - the register to be used, if PIC is set
; %2 - name of the constant.
;
; Subsequent opcode are going to use the base address in the form
; "movaps m0, [pic_base_constant_name+r4]" and it would be turned into
; "movaps m0, [r5 + r4]" if PIC is enabled
; "movaps m0, [constant_name + r4]" if texrel are used
%macro SET_PIC_BASE 3; reg, const_label
%if PIC
    %{1}     %2, [%3]      ; lea r5, [rip+const]
    %define  pic_base_%3 %2
%else
    %define  pic_base_%3 %3
%endif
%endmacro

%macro PULSES_SEARCH 1
; m6 Syy_norm
; m7 Sxy_norm
    addps          m6, mm_const_float_0_5   ; Syy_norm += 1.0/2
    pxor           m1, m1                   ; max_idx
    xorps          m3, m3                   ; p_max
    xor           r4d, r4d
align 16
%%distortion_search:
    movd          xm2, dword r4d    ; movd zero extends
%ifidn %1,add
    movaps         m4, [tmpY + r4]  ; y[i]
    movaps         m5, [tmpX + r4]  ; X[i]

  %if USE_APPROXIMATION == 1
    xorps          m0, m0
    cmpps          m0, m0, m5, 4    ; m0 = (X[i] != 0.0)
  %endif

    addps          m4, m6           ; m4 = Syy_new = y[i] + Syy_norm
    addps          m5, m7           ; m5 = Sxy_new = X[i] + Sxy_norm

  %if USE_APPROXIMATION == 1
    andps          m5, m0           ; if(X[i] == 0) Sxy_new = 0; Prevent approximation error from setting pulses in array padding.
  %endif

%else
    movaps         m5, [tmpY + r4]      ; m5 = y[i]

    xorps          m0, m0               ; m0 = 0;
    cmpps          m0, m0, m5, 1        ; m0 = (0<y)

    subps          m4, m6, m5           ; m4 = Syy_new = Syy_norm - y[i]
    subps          m5, m7, [tmpX + r4]  ; m5 = Sxy_new = Sxy_norm - X[i]
    andps          m5, m0               ; (0<y)?m5:0
%endif

%if USE_APPROXIMATION == 1
    rsqrtps        m4, m4
    mulps          m5, m4           ; m5 = p = Sxy_new*approx(1/sqrt(Syy) )
%else
    mulps          m5, m5
    divps          m5, m4           ; m5 = p = Sxy_new*Sxy_new/Syy
%endif
    VPBROADCASTD   m2, xm2          ; m2=i (all lanes get same values, we add the offset-per-lane, later)

    cmpps          m0, m3, m5, 1    ; m0 = (m3 < m5) ; (p_max < p) ; (p > p_max)
    maxps          m3, m5           ; m3=max(p_max,p)
                                    ; maxps here is faster than blendvps, despite blend having lower latency.

    pand           m2, m0           ; This version seems faster than sse41 pblendvb
    pmaxsw         m1, m2           ; SSE2 signed word, so it would work for N < 32768/4

    add           r4d, mmsize
    cmp           r4d, Nd
    jb   %%distortion_search

    por            m1, mm_const_int32_offsets  ; max_idx offsets per individual lane (skipped in the inner loop)
    movdqa         m4, m1                      ; needed for the aligned y[max_idx]+=1; processing

%if mmsize >= 32
; Merge parallel maximums round 8 (4 vs 4)

    vextractf128  xm5, ym3, 1       ; xmm5 = ymm3[1x128] = ymm3[255..128b]
    cmpps         xm0, xm3, xm5, 1  ; m0 = (m3 < m5) = ( p[0x128] < p[1x128] )

    vextracti128  xm2, ym1, 1       ; xmm2 = ymm1[1x128] = ymm1[255..128b]
    BLENDVPS      xm3, xm5, xm0     ; max_idx = m0 ? max_idx[1x128] : max_idx[0x128]
    PBLENDVB      xm1, xm2, xm0     ; p       = m0 ? p[1x128]       : p[0x128]
%endif

; Merge parallel maximums round 4 (2 vs 2)
                                    ; m3=p[3210]
    movhlps       xm5, xm3          ; m5=p[xx32]
    cmpps         xm0, xm3, xm5, 1  ; m0 = (m3 < m5) = ( p[1,0] < p[3,2] )

    pshufd        xm2, xm1, q3232
    BLENDVPS      xm3, xm5, xm0     ; max_idx = m0 ? max_idx[3,2] : max_idx[1,0]
    PBLENDVB      xm1, xm2, xm0     ; p       = m0 ? p[3,2]       : p[1,0]

; Merge parallel maximums final round (1 vs 1)
    shufps        xm0, xm3, xm3, q1111  ; m0 = m3[1] = p[1]
    cmpss         xm0, xm3, 5           ; m0 = !(m0 >= m3) = !( p[1] >= p[0] )

    pshufd        xm2, xm1, q1111
    PBLENDVB      xm1, xm2, xm0

    movd    dword r4d, xm1          ; zero extends to the rest of r4q

    VBROADCASTSS   m3, [tmpX + r4]
    %{1}ps         m7, m3           ; Sxy += X[max_idx]

    VBROADCASTSS   m5, [tmpY + r4]
    %{1}ps         m6, m5           ; Syy += Y[max_idx]

    ; We have to update a single element in Y[i]
    ; However writing 4 bytes and then doing 16 byte load in the inner loop
    ; could cause a stall due to breaking write forwarding.
    VPBROADCASTD   m1, xm1
    pcmpeqd        m1, m1, m4           ; exactly 1 element matches max_idx and this finds it

    and           r4d, ~(mmsize-1)      ; align address down, so the value pointed by max_idx is inside a mmsize load
    movaps         m5, [tmpY + r4]      ; m5 = Y[y3...ym...y0]
    andps          m1, mm_const_float_1 ; m1 =  [ 0...1.0...0]
    %{1}ps         m5, m1               ; m5 = Y[y3...ym...y0] +/- [0...1.0...0]
    movaps [tmpY + r4], m5              ; Y[max_idx] +-= 1.0;
%endmacro

;
; We need one more register for
; PIC relative addressing. Use this
; to count it in cglobal
;
%if PIC
  %define num_pic_regs 1
%else
  %define num_pic_regs 0
%endif

;
; Pyramid Vector Quantization Search implementation
;
; float * inX   - Unaligned (SIMD) access, it will be overread,
;                 but extra data is masked away.
; int32 * outY  - Should be aligned and padded buffer.
;                 It is used as temp buffer.
; uint32 K      - Number of pulses to have after quantizations.
; uint32 N      - Number of vector elements. Must be 0 < N < 256
;
%macro PVQ_FAST_SEARCH 1
cglobal pvq_search%1, 4, 5+num_pic_regs, 11, 256*4, inX, outY, K, N
%define tmpX rsp
%define tmpY outYq

    movaps     m0, [const_float_abs_mask]
    shl        Nd, 2    ; N *= sizeof(float); also 32 bit operation zeroes the high 32 bits in 64 bit mode.
    mov       r4d, Nd

    neg       r4d
    and       r4d, mmsize-1

    SET_PIC_BASE lea, r5, const_align_abs_edge  ; rip+const
    movups     m2, [pic_base_const_align_abs_edge + r4 - mmsize]

    add        Nd, r4d              ; N = align(N, mmsize)

    lea       r4d, [Nd - mmsize]    ; N is rounded up (aligned up) to mmsize, so r4 can't become negative here, unless N=0.
    movups     m1, [inXq + r4]
    andps      m1, m2
    movaps  [tmpX + r4], m1         ; Sx = abs( X[N-1] )

align 16
%%loop_abs_sum:
    sub       r4d, mmsize
    jc   %%end_loop_abs_sum

    movups     m2, [inXq + r4]
    andps      m2, m0

    movaps  [tmpX + r4], m2 ; tmpX[i]=abs(X[i])
    addps      m1, m2       ; Sx += abs(X[i])
    jmp  %%loop_abs_sum

align 16
%%end_loop_abs_sum:

    HSUMPS     m1, m2       ; m1  = Sx

    xorps      m0, m0
    comiss    xm0, xm1      ;
    jz   %%zero_input       ; if (Sx==0) goto zero_input

    cvtsi2ss  xm0, dword Kd ; m0 = K
%if USE_APPROXIMATION == 1
    rcpss     xm1, xm1      ; m1 = approx(1/Sx)
    mulss     xm0, xm1      ; m0 = K*(1/Sx)
%else
    divss     xm0, xm1      ; b = K/Sx
                            ; b = K/max_x
%endif

    VBROADCASTSS  m0, xm0

    lea       r4d, [Nd - mmsize]
    pxor       m5, m5             ; Sy    ( Sum of abs( y[i]) )
    xorps      m6, m6             ; Syy   ( Sum of y[i]*y[i]  )
    xorps      m7, m7             ; Sxy   ( Sum of X[i]*y[i]  )
align 16
%%loop_guess:
    movaps     m1, [tmpX + r4]    ; m1   = X[i]
    mulps      m2, m0, m1         ; m2   = res*X[i]
    cvtps2dq   m2, m2             ; yt   = (int)lrintf( res*X[i] )
    paddd      m5, m2             ; Sy  += yt
    cvtdq2ps   m2, m2             ; yt   = (float)yt
    mulps      m1, m2             ; m1   = X[i]*yt
    movaps  [tmpY + r4], m2       ; y[i] = m2
    addps      m7, m1             ; Sxy += m1;
    mulps      m2, m2             ; m2   = yt*yt
    addps      m6, m2             ; Syy += m2

    sub       r4d, mmsize
    jnc  %%loop_guess

    HSUMPS     m6, m1       ; Syy_norm
    HADDD      m5, m4       ; pulses

    movd  dword r4d, xm5    ; zero extends to the rest of r4q

    sub        Kd, r4d      ; K -= pulses , also 32 bit operation zeroes high 32 bit in 64 bit mode.
    jz   %%finish           ; K - pulses == 0

    SET_HI_REG_MM_CONSTANT movaps,  m8, const_float_0_5
    SET_HI_REG_MM_CONSTANT movaps,  m9, const_float_1
    SET_HI_REG_MM_CONSTANT movdqa, m10, const_int32_offsets
    ; Use Syy/2 in distortion parameter calculations.
    ; Saves pre and post-caclulation to correct Y[] values.
    ; Same precision, since float mantisa is normalized.
    ; The SQRT approximation does differ.
    HSUMPS     m7, m0         ; Sxy_norm
    mulps      m6, mm_const_float_0_5

    jc   %%remove_pulses_loop   ; K - pulses < 0

align 16                        ; K - pulses > 0
%%add_pulses_loop:

    PULSES_SEARCH add   ; m6 Syy_norm ; m7 Sxy_norm

    sub        Kd, 1
    jnz  %%add_pulses_loop

    addps      m6, m6 ; Syy*=2

    jmp  %%finish

align 16
%%remove_pulses_loop:

    PULSES_SEARCH sub   ; m6 Syy_norm ; m7 Sxy_norm

    add        Kd, 1
    jnz  %%remove_pulses_loop

    addps      m6, m6 ; Syy*=2

align 16
%%finish:
    lea       r4d, [Nd - mmsize]
    movaps     m2, [const_float_sign_mask]

align 16
%%restore_sign_loop:
    movaps     m0, [tmpY + r4]    ; m0 = Y[i]
    movups     m1, [inXq + r4]    ; m1 = X[i]
    andps      m1, m2             ; m1 = sign(X[i])
    orps       m0, m1             ; m0 = Y[i]*sign
    cvtps2dq   m3, m0             ; m3 = (int)m0
    movaps  [outYq + r4], m3

    sub       r4d, mmsize
    jnc  %%restore_sign_loop
%%return:

%if ARCH_X86_64 == 0    ; sbrdsp
    movss     r0m, xm6  ; return (float)Syy_norm
    fld dword r0m
%else
    movaps     m0, m6   ; return (float)Syy_norm
%endif

    RET

align 16
%%zero_input:
    lea       r4d, [Nd - mmsize]
    xorps      m0, m0
%%zero_loop:
    movaps  [outYq + r4], m0
    sub       r4d, mmsize
    jnc  %%zero_loop

    movaps     m6, [const_float_1]
    jmp  %%return
%endmacro

; if 1, use a float op that give half precision but execute for around 3 cycles.
; On Skylake & Ryzen the division is much faster (around 11c/3),
; that makes the full precision code about 2% slower.
; Opus also does use rsqrt approximation in their intrinsics code.
%define USE_APPROXIMATION   1

INIT_XMM sse2
PVQ_FAST_SEARCH _approx

INIT_XMM sse4
PVQ_FAST_SEARCH _approx

%define USE_APPROXIMATION   0

INIT_XMM avx
PVQ_FAST_SEARCH _exact

; =============================================================================
; x86-64 AVX2+FMA3 PVQ search:
;   - N <= 4: register-resident XMM fast path (zero memory access in search)
;   - 4 < N <= 8: register-resident YMM fast path (8/21 CELT bands, zero spills)
;   - N > 8: 256-bit 8f/iter with vfmadd231ps, vmaskmovps tail (zero overread)
; =============================================================================
%if ARCH_X86_64

; Horizontal sum of YMM float register into all lanes of dst (broadcast).
%macro HSUMPS_YMM_BCAST 2 ; dst, tmp
    vextractf128 xm%2, m%1, 1
    vaddps       xm%1, xm%1, xm%2
    vmovhlps     xm%2, xm%1, xm%1
    vaddps       xm%1, xm%1, xm%2
    vshufps      xm%2, xm%1, xm%1, 1
    vaddss       xm%1, xm%1, xm%2
    vbroadcastss m%1,  xm%1
%endmacro

%macro HSUMPS_XMM_BCAST 2 ; dst, tmp
    vmovhlps     xm%2, xm%1, xm%1
    vaddps       xm%1, xm%1, xm%2
    vshufps      xm%2, xm%1, xm%1, 1
    vaddss       xm%1, xm%1, xm%2
    vbroadcastss xm%1, xm%1
%endmacro

%macro HADDD_YMM 2 ; dst, tmp
    vextracti128 xm%2, m%1, 1
    vpaddd       xm%1, xm%1, xm%2
    vpshufd      xm%2, xm%1, q1032
    vpaddd       xm%1, xm%1, xm%2
    vpshufd      xm%2, xm%1, q0101
    vpaddd       xm%1, xm%1, xm%2
%endmacro

%macro HADDD_XMM 2 ; dst, tmp
    vpshufd      xm%2, xm%1, q1032
    vpaddd       xm%1, xm%1, xm%2
    vpshufd      xm%2, xm%1, q0101
    vpaddd       xm%1, xm%1, xm%2
%endmacro

%macro AVX2_GEN_PULSES_SEARCH 1 ; add or sub
    vaddps       m6, m6, m8             ; Syy_half += 0.5
    vpxor        m1, m1, m1             ; max_idx (byte offset)
    vxorps       m3, m3, m3             ; p_max
    xor          r4d, r4d
align 16
%%dist_loop:
    vmovd        xm2, r4d
    vpbroadcastd m2, xm2
%ifidn %1, add
    vmovups      m4, [outYq + r4]       ; Y[i]
    vmovaps      m5, [rsp + r4]         ; tmpX[i]
    vaddps       m4, m4, m6
    vaddps       m5, m5, m7
%else
    vmovups      m5, [outYq + r4]       ; Y[i]
    vxorps       m0, m0, m0
    vcmpps       m0, m0, m5, 1          ; 0 < Y
    vsubps       m4, m6, m5
    vsubps       m5, m7, [rsp + r4]
    vandps       m5, m5, m0
%endif
    vmulps       m5, m5, m5
    vdivps       m5, m5, m4
    vcmpps       m0, m3, m5, 1          ; p_max < p
    vmaxps       m3, m3, m5
    vpand        m2, m2, m0
    vpmaxsd      m1, m1, m2

    add          r4d, 32
    cmp          r4d, r5d               ; r5d = Nd - 32 (tail chunk offset)
    jb           %%dist_loop

    ; Peeled tail chunk at r4d == Nd - 32
    vmovd        xm2, r4d
    vpbroadcastd m2, xm2
%ifidn %1, add
    vmovups      m4, [outYq + r4]
    vmovaps      m5, [rsp + r4]
    vaddps       m4, m4, m6
    vaddps       m5, m5, m7
    vmulps       m5, m5, m5
    vdivps       m5, m5, m4
    vandps       m5, m5, m11            ; zero padding lanes
%else
    vmovups      m5, [outYq + r4]
    vxorps       m0, m0, m0
    vcmpps       m0, m0, m5, 1
    vsubps       m4, m6, m5
    vsubps       m5, m7, [rsp + r4]
    vandps       m5, m5, m0
    vmulps       m5, m5, m5
    vdivps       m5, m5, m4
%endif
    vcmpps       m0, m3, m5, 1
    vmaxps       m3, m3, m5
    vpand        m2, m2, m0
    vpmaxsd      m1, m1, m2

    vpor         m1, m1, m10            ; add per-lane byte offsets 0..28
    vmovdqa      m4, m1

    ; 8 -> 4
    vextractf128 xm5, m3, 1
    vextracti128 xm2, m1, 1
    vcmpltps     xm0, xm3, xm5
    vblendvps    xm3, xm3, xm5, xm0
    vblendvps    xm1, xm1, xm2, xm0
    ; 4 -> 2
    vmovhlps     xm5, xm3, xm3
    vpshufd      xm2, xm1, q3232
    vcmpltps     xm0, xm3, xm5
    vblendvps    xm3, xm3, xm5, xm0
    vblendvps    xm1, xm1, xm2, xm0
    ; 2 -> 1
    vshufps      xm0, xm3, xm3, q1111
    vpshufd      xm2, xm1, q1111
    vcmpltss     xm5, xm3, xm0
    vblendvps    xm1, xm1, xm2, xm5

    vmovd        r4d, xm1               ; winning byte offset (zero-extended)
    vbroadcastss m3, [rsp + r4]
    v%{1}ps      m7, m7, m3             ; Sxy +/-= tmpX[max_idx]
    vbroadcastss m5, [outYq + r4]
    v%{1}ps      m6, m6, m5             ; Syy_half +/-= tmpY[max_idx]

    vpbroadcastd m1, xm1
    vpcmpeqd     m1, m1, m4             ; 1-hot matching lane
    and          r4d, ~31
    vmovups      m5, [outYq + r4]
    vandps       m1, m1, m9             ; 1.0 in winning lane
    v%{1}ps      m5, m5, m1
    vmovups      [outYq + r4], m5
%endmacro

INIT_YMM avx2
cglobal pvq_search_exact, 4, 7, 13, -256*4, inX, outY, K, N
    cmp          Nd, 8
    jg           .general
    cmp          Nd, 4
    jle          .n4

; --- Register-resident 5 <= N <= 8 (single YMM, zero mem traffic in search) ---
.n8:
    mov          r4d, Nd
    shl          r4d, 2
    lea          r5, [const_load_mask_16 + 64]
    sub          r5, r4
    vmovdqu      m10, [r5]              ; active lane mask (kept in m10 until search, then m11=absX, m12=Y)
    vmaskmovps   m1, m10, [inXq]        ; origX (lanes >= N zeroed)
    vandps       m11, m1, [const_float_abs_mask_16] ; absX

    vextractf128 xm0, m11, 1
    vaddps       xm1, xm11, xm0
    vmovhlps     xm0, xm1, xm1
    vaddps       xm1, xm1, xm0
    vshufps      xm0, xm1, xm1, 1
    vaddss       xm1, xm1, xm0          ; Sx
    vxorps       xm0, xm0, xm0
    vcomiss      xm0, xm1
    jz           .zero_n8

    vcvtsi2ss    xm0, xm0, Kd
    vdivss       xm0, xm0, xm1
    vbroadcastss m0, xm0                ; res

    vmulps       m12, m0, m11
    vcvtps2dq    m5, m12                ; int y
    vcvtdq2ps    m12, m5                ; float Y
    vmulps       m6, m12, m12           ; Y*Y
    HSUMPS_YMM_BCAST 6, 1               ; Syy
    HADDD_YMM    5, 4                   ; Sy
    vmovd        r4d, xm5
    sub          Kd, r4d
    jz           .n8_finish

    vmulps       m7, m11, m12           ; absX*Y
    HSUMPS_YMM_BCAST 7, 0               ; Sxy
    vmovaps      m8, [const_float_0_5_16]
    vmovaps      m9, [const_float_1_16]
    vmovaps      [rsp], m10             ; stash active mask only if loop runs
    vmovdqa      m10, [const_idx_0_15]
    vmulps       m6, m6, m8             ; Syy_half
    jc           .n8_sub_loop

align 16
.n8_add_loop:
    vaddps       m6, m6, m8
    vaddps       m4, m6, m12
    vaddps       m5, m7, m11
    vmulps       m5, m5, m5
    vdivps       m5, m5, m4
    vandps       m5, m5, [rsp]

    vextractf128 xm0, m5, 1
    vextracti128 xm2, m10, 1
    vcmpltps     xm1, xm5, xm0
    vblendvps    xm3, xm5, xm0, xm1
    vblendvps    xm2, xm10, xm2, xm1

    vmovhlps     xm0, xm3, xm3
    vpshufd      xm4, xm2, q3232
    vcmpltps     xm1, xm3, xm0
    vblendvps    xm3, xm3, xm0, xm1
    vblendvps    xm2, xm2, xm4, xm1

    vshufps      xm0, xm3, xm3, q1111
    vpshufd      xm4, xm2, q1111
    vcmpltss     xm1, xm3, xm0
    vblendvps    xm2, xm2, xm4, xm1

    vpbroadcastd m2, xm2
    vpermps      m3, m2, m11
    vpermps      m4, m2, m12
    vaddps       m7, m7, m3
    vaddps       m6, m6, m4
    vpcmpeqd     m1, m2, m10
    vandps       m1, m1, m9
    vaddps       m12, m12, m1

    sub          Kd, 1
    jnz          .n8_add_loop
    vaddps       m6, m6, m6
    vmovaps      m10, [rsp]
    jmp          .n8_finish

align 16
.n8_sub_loop:
    vaddps       m6, m6, m8
    vsubps       m4, m6, m12
    vsubps       m5, m7, m11
    vxorps       m0, m0, m0
    vcmpltps     m0, m0, m12
    vandps       m5, m5, m0
    vmulps       m5, m5, m5
    vdivps       m5, m5, m4

    vextractf128 xm0, m5, 1
    vextracti128 xm2, m10, 1
    vcmpltps     xm1, xm5, xm0
    vblendvps    xm3, xm5, xm0, xm1
    vblendvps    xm2, xm10, xm2, xm1

    vmovhlps     xm0, xm3, xm3
    vpshufd      xm4, xm2, q3232
    vcmpltps     xm1, xm3, xm0
    vblendvps    xm3, xm3, xm0, xm1
    vblendvps    xm2, xm2, xm4, xm1

    vshufps      xm0, xm3, xm3, q1111
    vpshufd      xm4, xm2, q1111
    vcmpltss     xm1, xm3, xm0
    vblendvps    xm2, xm2, xm4, xm1

    vpbroadcastd m2, xm2
    vpermps      m3, m2, m11
    vpermps      m4, m2, m12
    vsubps       m7, m7, m3
    vsubps       m6, m6, m4
    vpcmpeqd     m1, m2, m10
    vandps       m1, m1, m9
    vsubps       m12, m12, m1

    add          Kd, 1
    jnz          .n8_sub_loop
    vaddps       m6, m6, m6
    vmovaps      m10, [rsp]

.n8_finish:
    vmaskmovps   m1, m10, [inXq]
    vandps       m1, m1, [const_float_sign_mask_16]
    vorps        m12, m12, m1
    vcvtps2dq    m12, m12
    vmovups      [outYq], m12
    vmovaps      xm0, xm6
    RET

.zero_n8:
    vxorps       m0, m0, m0
    vmovups      [outYq], m0
    vmovss       xm0, [const_float_1_16]
    RET

; --- Register-resident 1 <= N <= 4 (single XMM, zero mem traffic in search) ---
align 16
.n4:
    mov          r4d, Nd
    shl          r4d, 2
    lea          r5, [const_load_mask_16 + 64]
    sub          r5, r4
    vmovdqu      xm10, [r5]
    vmaskmovps   xm1, xm10, [inXq]
    vandps       xm11, xm1, [const_float_abs_mask_16]

    vmovhlps     xm0, xm11, xm11
    vaddps       xm1, xm11, xm0
    vshufps      xm0, xm1, xm1, 1
    vaddss       xm1, xm1, xm0
    vxorps       xm0, xm0, xm0
    vcomiss      xm0, xm1
    jz           .zero_n4

    vcvtsi2ss    xm0, xm0, Kd
    vdivss       xm0, xm0, xm1
    vbroadcastss xm0, xm0

    vmulps       xm12, xm0, xm11
    vcvtps2dq    xm5, xm12
    vcvtdq2ps    xm12, xm5
    vmulps       xm6, xm12, xm12
    HSUMPS_XMM_BCAST 6, 1
    HADDD_XMM    5, 4
    vmovd        r4d, xm5
    sub          Kd, r4d
    jz           .n4_finish

    vmulps       xm7, xm11, xm12
    HSUMPS_XMM_BCAST 7, 0
    vmovaps      xm8, [const_float_0_5_16]
    vmovaps      xm9, [const_float_1_16]
    vmovaps      [rsp], xm10
    vmovdqa      xm10, [const_idx_0_15]
    vmulps       xm6, xm6, xm8
    jc           .n4_sub_loop

align 16
.n4_add_loop:
    vaddps       xm6, xm6, xm8
    vaddps       xm4, xm6, xm12
    vaddps       xm5, xm7, xm11
    vmulps       xm5, xm5, xm5
    vdivps       xm5, xm5, xm4
    vandps       xm5, xm5, [rsp]

    vmovhlps     xm0, xm5, xm5
    vpshufd      xm2, xm10, q3232
    vcmpltps     xm1, xm5, xm0
    vblendvps    xm3, xm5, xm0, xm1
    vblendvps    xm2, xm10, xm2, xm1

    vshufps      xm0, xm3, xm3, q1111
    vpshufd      xm4, xm2, q1111
    vcmpltss     xm1, xm3, xm0
    vblendvps    xm2, xm2, xm4, xm1

    vpbroadcastd xm2, xm2
    vpermilps    xm3, xm11, xm2
    vpermilps    xm4, xm12, xm2
    vaddps       xm7, xm7, xm3
    vaddps       xm6, xm6, xm4
    vpcmpeqd     xm1, xm2, xm10
    vandps       xm1, xm1, xm9
    vaddps       xm12, xm12, xm1

    sub          Kd, 1
    jnz          .n4_add_loop
    vaddps       xm6, xm6, xm6
    vmovaps      xm10, [rsp]
    jmp          .n4_finish

align 16
.n4_sub_loop:
    vaddps       xm6, xm6, xm8
    vsubps       xm4, xm6, xm12
    vsubps       xm5, xm7, xm11
    vxorps       xm0, xm0, xm0
    vcmpltps     xm0, xm0, xm12
    vandps       xm5, xm5, xm0
    vmulps       xm5, xm5, xm5
    vdivps       xm5, xm5, xm4

    vmovhlps     xm0, xm5, xm5
    vpshufd      xm2, xm10, q3232
    vcmpltps     xm1, xm5, xm0
    vblendvps    xm3, xm5, xm0, xm1
    vblendvps    xm2, xm10, xm2, xm1

    vshufps      xm0, xm3, xm3, q1111
    vpshufd      xm4, xm2, q1111
    vcmpltss     xm1, xm3, xm0
    vblendvps    xm2, xm2, xm4, xm1

    vpbroadcastd xm2, xm2
    vpermilps    xm3, xm11, xm2
    vpermilps    xm4, xm12, xm2
    vsubps       xm7, xm7, xm3
    vsubps       xm6, xm6, xm4
    vpcmpeqd     xm1, xm2, xm10
    vandps       xm1, xm1, xm9
    vsubps       xm12, xm12, xm1

    add          Kd, 1
    jnz          .n4_sub_loop
    vaddps       xm6, xm6, xm6
    vmovaps      xm10, [rsp]

.n4_finish:
    vmaskmovps   xm1, xm10, [inXq]
    vandps       xm1, xm1, [const_float_sign_mask_16]
    vorps        xm12, xm12, xm1
    vcvtps2dq    xm12, xm12
    vmovups      [outYq], xm12
    vmovaps      xm0, xm6
    RET

.zero_n4:
    vxorps       xm0, xm0, xm0
    vmovups      [outYq], xm0
    vmovss       xm0, [const_float_1_16]
    RET

; --- General path: N > 8 (8f/iter, FMA3, zero overread) ---
align 16
.general:
    ; Compute tail count in 1..8 -> m11 tail mask
    lea          r4d, [Nd - 1]
    and          r4d, 7
    add          r4d, 1                 ; tail_count in 1..8
    shl          r4d, 2                 ; tail_bytes in 4..32
    lea          r5, [const_load_mask_16 + 64]
    sub          r5, r4
    vmovdqu      m11, [r5]

    add          Nd, 7
    and          Nd, ~7
    shl          Nd, 2                  ; Nd = aligned byte length (>= 64)
    lea          r5d, [Nd - 32]         ; tail chunk byte offset (>= 32)

    vmovaps      m0, [const_float_abs_mask_16]
    mov          r4d, r5d
    vmaskmovps   m1, m11, [inXq + r4]
    vandps       m1, m1, m0
    vmovaps      [rsp + r4], m1
align 16
.gen_abs_loop:
    sub          r4d, 32
    jc           .gen_abs_done
    vmovups      m2, [inXq + r4]
    vandps       m2, m2, m0
    vmovaps      [rsp + r4], m2
    vaddps       m1, m1, m2
    jmp          .gen_abs_loop

.gen_abs_done:
    vextractf128 xm0, m1, 1
    vaddps       xm1, xm1, xm0
    vmovhlps     xm0, xm1, xm1
    vaddps       xm1, xm1, xm0
    vshufps      xm0, xm1, xm1, 1
    vaddss       xm1, xm1, xm0
    vxorps       xm0, xm0, xm0
    vcomiss      xm0, xm1
    jz           .gen_zero

    vcvtsi2ss    xm0, xm0, Kd
    vdivss       xm0, xm0, xm1
    vbroadcastss m0, xm0

    mov          r4d, r5d
    vpxor        m5, m5, m5             ; Sy
    vxorps       m6, m6, m6             ; Syy
    vxorps       m7, m7, m7             ; Sxy
align 16
.gen_guess_loop:
    vmovaps      m1, [rsp + r4]
    vmulps       m2, m0, m1
    vcvtps2dq    m2, m2
    vpaddd       m5, m5, m2
    vcvtdq2ps    m2, m2
    vmovups      [outYq + r4], m2
    vfmadd231ps  m7, m1, m2             ; Sxy += absX * Y
    vfmadd231ps  m6, m2, m2             ; Syy += Y * Y
    sub          r4d, 32
    jnc          .gen_guess_loop

    HSUMPS_YMM_BCAST 6, 1
    HADDD_YMM    5, 4
    vmovd        r4d, xm5
    sub          Kd, r4d
    jz           .gen_finish

    vmovaps      m8, [const_float_0_5_16]
    vmovaps      m9, [const_float_1_16]
    vmovdqa      m10, [const_byte_offsets_16]
    HSUMPS_YMM_BCAST 7, 0
    vmulps       m6, m6, m8
    jc           .gen_sub_loop

align 16
.gen_add_loop:
    AVX2_GEN_PULSES_SEARCH add
    sub          Kd, 1
    jnz          .gen_add_loop
    vaddps       m6, m6, m6
    jmp          .gen_finish

align 16
.gen_sub_loop:
    AVX2_GEN_PULSES_SEARCH sub
    add          Kd, 1
    jnz          .gen_sub_loop
    vaddps       m6, m6, m6

.gen_finish:
    vmovaps      m2, [const_float_sign_mask_16]
    mov          r4d, r5d
    vmovups      m0, [outYq + r4]
    vmaskmovps   m1, m11, [inXq + r4]
    vandps       m1, m1, m2
    vorps        m0, m0, m1
    vcvtps2dq    m3, m0
    vmovups      [outYq + r4], m3
align 16
.gen_sign_loop:
    sub          r4d, 32
    jc           .gen_ret
    vmovups      m0, [outYq + r4]
    vmovups      m1, [inXq + r4]
    vandps       m1, m1, m2
    vorps        m0, m0, m1
    vcvtps2dq    m3, m0
    vmovups      [outYq + r4], m3
    jmp          .gen_sign_loop

.gen_ret:
    vmovaps      xm0, xm6
    RET

.gen_zero:
    vxorps       m0, m0, m0
    mov          r4d, r5d
.gen_zero_loop:
    vmovups      [outYq + r4], m0
    sub          r4d, 32
    jnc          .gen_zero_loop
    vmovss       xm0, [const_float_1_16]
    RET

; =============================================================================
; x86-64 AVX-512 PVQ search (F+CD+BW+DQ+VL):
;   - Uses zmm16..zmm30 via INIT_ZMM avx512 -> ZERO Win64 XMM6..15 spills!
;   - k-masked loads/stores -> ZERO overread / ZERO overwrite past N!
;   - N <= 4:  register-resident XMM + k1 mask
;   - N <= 8:  register-resident YMM + k1 mask
;   - N <= 16: register-resident ZMM + k1 mask (12/21 CELT bands!)
;   - N > 16:  16f/iter ZMM loop, vmovups/vmovdqu32 for 32B-aligned qcoeff[256]
; =============================================================================
%if HAVE_AVX512_EXTERNAL

%macro HSUMPS_ZMM_BCAST 2 ; dst, tmp
    vextractf32x8 ym%2, m%1, 1
    vaddps        ym%1, ym%1, ym%2
    vextractf32x4 xm%2, ym%1, 1
    vaddps        xm%1, xm%1, xm%2
    vmovhlps      xm%2, xm%1, xm%1
    vaddps        xm%1, xm%1, xm%2
    vshufps       xm%2, xm%1, xm%1, 1
    vaddss        xm%1, xm%1, xm%2
    vbroadcastss  m%1,  xm%1
%endmacro

%macro HADDD_ZMM 2 ; dst, tmp
    vextracti32x8 ym%2, m%1, 1
    vpaddd        ym%1, ym%1, ym%2
    vextracti32x4 xm%2, ym%1, 1
    vpaddd        xm%1, xm%1, xm%2
    vpshufd       xm%2, xm%1, q1032
    vpaddd        xm%1, xm%1, xm%2
    vpshufd       xm%2, xm%1, q0101
    vpaddd        xm%1, xm%1, xm%2
%endmacro

%macro AVX512_GEN_PULSES_SEARCH 1 ; add or sub
    vaddps        m6, m6, m8            ; Syy_half += 0.5
    vpxord        m1, m1, m1            ; max_idx (byte offset)
    vpxord        m3, m3, m3            ; p_max
    xor           r4d, r4d
align 16
%%dist_loop:
    vpbroadcastd  m2, r4d
%ifidn %1, add
    vmovups       m4, [outYq + r4]
    vmovaps       m5, [rsp + r4]
    vaddps        m4, m4, m6
    vaddps        m5, m5, m7
    vmulps        m5, m5, m5
    vdivps        m5, m5, m4
%else
    vmovups       m5, [outYq + r4]
    vcmpps        k2, m14, m5, 1        ; 0 < Y (m14 == 0)
    vsubps        m4, m6, m5
    vsubps        m5, m7, [rsp + r4]
    vmulps        m5, m5, m5
    vdivps        m5{k2}{z}, m5, m4
%endif
    vcmpps        k2, m3, m5, 1         ; p_max < p
    vmovaps       m3{k2}, m5
    vmovdqa32     m1{k2}, m2

    add           r4d, 64
    cmp           r4d, r5d
    jb            %%dist_loop

    ; Peeled tail chunk at r4d == Nd - 64 with k1 mask
    vpbroadcastd  m2, r4d
%ifidn %1, add
    vmovups       m4, [outYq + r4]
    vmovaps       m5, [rsp + r4]
    vaddps        m4, m4, m6
    vaddps        m5, m5, m7
    vmulps        m5, m5, m5
    vdivps        m5{k1}{z}, m5, m4     ; zero padding lanes
%else
    vmovups       m5, [outYq + r4]
    vcmpps        k2{k1}, m14, m5, 1
    vsubps        m4, m6, m5
    vsubps        m5, m7, [rsp + r4]
    vmulps        m5, m5, m5
    vdivps        m5{k2}{z}, m5, m4
%endif
    vcmpps        k2, m3, m5, 1
    vmovaps       m3{k2}, m5
    vmovdqa32     m1{k2}, m2

    vpord         m1, m1, m10           ; add per-lane byte offsets 0..60
    vmovdqa32     m4, m1

    ; 16 -> 8
    vextractf32x8 ym5, m3, 1
    vextracti32x8 ym2, m1, 1
    vcmpps        k2, ym3, ym5, 1
    vblendmps     ym3{k2}, ym3, ym5
    vpblendmd     ym1{k2}, ym1, ym2
    ; 8 -> 4
    vextractf32x4 xm5, ym3, 1
    vextracti32x4 xm2, ym1, 1
    vcmpps        k2, xm3, xm5, 1
    vblendmps     xm3{k2}, xm3, xm5
    vpblendmd     xm1{k2}, xm1, xm2
    ; 4 -> 2
    vmovhlps      xm5, xm3, xm3
    vpshufd       xm2, xm1, q3232
    vcmpps        k2, xm3, xm5, 1
    vblendmps     xm3{k2}, xm3, xm5
    vpblendmd     xm1{k2}, xm1, xm2
    ; 2 -> 1
    vshufps       xm0, xm3, xm3, q1111
    vpshufd       xm2, xm1, q1111
    vcmpss        k2, xm3, xm0, 1
    vpblendmd     xm1{k2}, xm1, xm2

    vmovd         r4d, xm1              ; winning byte offset
    vbroadcastss  m3, [rsp + r4]
    v%{1}ps       m7, m7, m3
    vbroadcastss  m5, [outYq + r4]
    v%{1}ps       m6, m6, m5

    vpbroadcastd  m1, xm1
    vpcmpeqd      k2, m1, m4            ; single bit set for winning lane
    and           r4d, ~63
    vmovups       m5, [outYq + r4]
    v%{1}ps       m5{k2}, m5, m9        ; merge-masked Y[max_idx] +/-= 1.0
    vmovups       [outYq + r4], m5
%endmacro

INIT_ZMM avx512
cglobal pvq_search_exact, 4, 7, 15, -256*4, inX, outY, K, N
    cmp           Nd, 16
    jg            .general
    mov           Nd, Nd                ; zero-extend N to 64-bit
    lea           r5, [const_k16_mask]
    kmovw         k1, [r5 + Nq*2]       ; exact active-lane mask for 1..16
    cmp           Nd, 8
    jle           .n8_or_n4

; --- Register-resident 9 <= N <= 16 (single ZMM, 12/21 CELT bands!) ---
.n16:
    vmovups       m13{k1}{z}, [inXq]    ; origX (zero overread, padded with 0)
    vpandd        m11, m13, [const_float_abs_mask_16]{1to16} ; absX

    vextractf32x8 ym0, m11, 1
    vaddps        ym1, ym11, ym0
    vextractf32x4 xm0, ym1, 1
    vaddps        xm1, xm1, xm0
    vmovhlps      xm0, xm1, xm1
    vaddps        xm1, xm1, xm0
    vshufps       xm0, xm1, xm1, 1
    vaddss        xm1, xm1, xm0         ; Sx
    vpxord        xm0, xm0, xm0
    vcomiss       xm0, xm1
    jz            .zero_n16

    vcvtsi2ss     xm0, xm0, Kd
    vdivss        xm0, xm0, xm1
    vbroadcastss  m0, xm0

    vmulps        m12, m0, m11
    vcvtps2dq     m5, m12
    vcvtdq2ps     m12, m5               ; float Y
    vmulps        m6, m12, m12
    HSUMPS_ZMM_BCAST 6, 1
    HADDD_ZMM     5, 4
    vmovd         r4d, xm5
    sub           Kd, r4d
    jz            .n16_finish

    vmulps        m7, m11, m12
    HSUMPS_ZMM_BCAST 7, 0
    vmovaps       m8, [const_float_0_5_16]
    vmovaps       m9, [const_float_1_16]
    vmovdqa32     m10, [const_idx_0_15]
    vpxord        m14, m14, m14
    vmulps        m6, m6, m8
    jc            .n16_sub_loop

align 16
.n16_add_loop:
    vaddps        m6, m6, m8
    vaddps        m4, m6, m12
    vaddps        m5, m7, m11
    vmulps        m5, m5, m5
    vdivps        m5{k1}{z}, m5, m4     ; zero-masked divide!

    vextractf32x8 ym0, m5, 1
    vextracti32x8 ym1, m10, 1
    vcmpps        k2, ym5, ym0, 1
    vblendmps     ym3{k2}, ym5, ym0
    vpblendmd     ym2{k2}, ym10, ym1

    vextractf32x4 xm0, ym3, 1
    vextracti32x4 xm1, ym2, 1
    vcmpps        k2, xm3, xm0, 1
    vblendmps     xm3{k2}, xm3, xm0
    vpblendmd     xm2{k2}, xm2, xm1

    vmovhlps      xm0, xm3, xm3
    vpshufd       xm1, xm2, q3232
    vcmpps        k2, xm3, xm0, 1
    vblendmps     xm3{k2}, xm3, xm0
    vpblendmd     xm2{k2}, xm2, xm1

    vshufps       xm0, xm3, xm3, q1111
    vpshufd       xm1, xm2, q1111
    vcmpss        k2, xm3, xm0, 1
    vpblendmd     xm2{k2}, xm2, xm1

    vpbroadcastd  m2, xm2
    vpermps       m3, m2, m11
    vpermps       m4, m2, m12
    vaddps        m7, m7, m3
    vaddps        m6, m6, m4
    vpcmpeqd      k2, m2, m10
    vaddps        m12{k2}, m12, m9

    sub           Kd, 1
    jnz           .n16_add_loop
    vaddps        m6, m6, m6
    jmp           .n16_finish

align 16
.n16_sub_loop:
    vaddps        m6, m6, m8
    vsubps        m4, m6, m12
    vsubps        m5, m7, m11
    vcmpps        k2{k1}, m14, m12, 1   ; 0 < Y && lane < N
    vmulps        m5, m5, m5
    vdivps        m5{k2}{z}, m5, m4

    vextractf32x8 ym0, m5, 1
    vextracti32x8 ym1, m10, 1
    vcmpps        k2, ym5, ym0, 1
    vblendmps     ym3{k2}, ym5, ym0
    vpblendmd     ym2{k2}, ym10, ym1

    vextractf32x4 xm0, ym3, 1
    vextracti32x4 xm1, ym2, 1
    vcmpps        k2, xm3, xm0, 1
    vblendmps     xm3{k2}, xm3, xm0
    vpblendmd     xm2{k2}, xm2, xm1

    vmovhlps      xm0, xm3, xm3
    vpshufd       xm1, xm2, q3232
    vcmpps        k2, xm3, xm0, 1
    vblendmps     xm3{k2}, xm3, xm0
    vpblendmd     xm2{k2}, xm2, xm1

    vshufps       xm0, xm3, xm3, q1111
    vpshufd       xm1, xm2, q1111
    vcmpss        k2, xm3, xm0, 1
    vpblendmd     xm2{k2}, xm2, xm1

    vpbroadcastd  m2, xm2
    vpermps       m3, m2, m11
    vpermps       m4, m2, m12
    vsubps        m7, m7, m3
    vsubps        m6, m6, m4
    vpcmpeqd      k2, m2, m10
    vsubps        m12{k2}, m12, m9

    add           Kd, 1
    jnz           .n16_sub_loop
    vaddps        m6, m6, m6

.n16_finish:
    vpandd        m1, m13, [const_float_sign_mask_16]{1to16}
    vpord         m12, m12, m1
    vcvtps2dq     m12, m12
    vmovdqu32     [outYq]{k1}, m12
    vmovaps       xmm0, xm6             ; MUST return in xmm0 (xm0 is xmm16!)
    RET

.zero_n16:
    vpxord        m0, m0, m0
    vmovdqu32     [outYq]{k1}, m0
    vmovss        xmm0, [const_float_1_16]
    RET

; --- Register-resident N <= 8 (YMM) and N <= 4 (XMM) with AVX-512VL k1 mask ---
.n8_or_n4:
    cmp           Nd, 4
    jle           .n4

.n8:
    vmovups       ym13{k1}{z}, [inXq]
    vpandd        ym11, ym13, [const_float_abs_mask_16]{1to8}

    vextractf32x4 xm0, ym11, 1
    vaddps        xm1, xm11, xm0
    vmovhlps      xm0, xm1, xm1
    vaddps        xm1, xm1, xm0
    vshufps       xm0, xm1, xm1, 1
    vaddss        xm1, xm1, xm0
    vpxord        xm0, xm0, xm0
    vcomiss       xm0, xm1
    jz            .zero_n8

    vcvtsi2ss     xm0, xm0, Kd
    vdivss        xm0, xm0, xm1
    vbroadcastss  ym0, xm0

    vmulps        ym12, ym0, ym11
    vcvtps2dq     ym5, ym12
    vcvtdq2ps     ym12, ym5
    vmulps        ym6, ym12, ym12
    vextractf32x4 xm1, ym6, 1
    vaddps        xm6, xm6, xm1
    vmovhlps      xm1, xm6, xm6
    vaddps        xm6, xm6, xm1
    vshufps       xm1, xm6, xm6, 1
    vaddss        xm6, xm6, xm1
    vbroadcastss  ym6, xm6

    vextracti32x4 xm4, ym5, 1
    vpaddd        xm5, xm5, xm4
    vpshufd       xm4, xm5, q1032
    vpaddd        xm5, xm5, xm4
    vpshufd       xm4, xm5, q0101
    vpaddd        xm5, xm5, xm4
    vmovd         r4d, xm5
    sub           Kd, r4d
    jz            .n8_finish

    vmulps        ym7, ym11, ym12
    vextractf32x4 xm0, ym7, 1
    vaddps        xm7, xm7, xm0
    vmovhlps      xm0, xm7, xm7
    vaddps        xm7, xm7, xm0
    vshufps       xm0, xm7, xm7, 1
    vaddss        xm7, xm7, xm0
    vbroadcastss  ym7, xm7

    vmovaps       ym8, [const_float_0_5_16]
    vmovaps       ym9, [const_float_1_16]
    vmovdqa32     ym10, [const_idx_0_15]
    vpxord        ym14, ym14, ym14
    vmulps        ym6, ym6, ym8
    jc            .n8_sub_loop

align 16
.n8_add_loop:
    vaddps        ym6, ym6, ym8
    vaddps        ym4, ym6, ym12
    vaddps        ym5, ym7, ym11
    vmulps        ym5, ym5, ym5
    vdivps        ym5{k1}{z}, ym5, ym4

    vextractf32x4 xm0, ym5, 1
    vextracti32x4 xm1, ym10, 1
    vcmpps        k2, xm5, xm0, 1
    vblendmps     xm3{k2}, xm5, xm0
    vpblendmd     xm2{k2}, xm10, xm1

    vmovhlps      xm0, xm3, xm3
    vpshufd       xm1, xm2, q3232
    vcmpps        k2, xm3, xm0, 1
    vblendmps     xm3{k2}, xm3, xm0
    vpblendmd     xm2{k2}, xm2, xm1

    vshufps       xm0, xm3, xm3, q1111
    vpshufd       xm1, xm2, q1111
    vcmpss        k2, xm3, xm0, 1
    vpblendmd     xm2{k2}, xm2, xm1

    vpbroadcastd  ym2, xm2
    vpermps       ym3, ym2, ym11
    vpermps       ym4, ym2, ym12
    vaddps        ym7, ym7, ym3
    vaddps        ym6, ym6, ym4
    vpcmpeqd      k2, ym2, ym10
    vaddps        ym12{k2}, ym12, ym9

    sub           Kd, 1
    jnz           .n8_add_loop
    vaddps        ym6, ym6, ym6
    jmp           .n8_finish

align 16
.n8_sub_loop:
    vaddps        ym6, ym6, ym8
    vsubps        ym4, ym6, ym12
    vsubps        ym5, ym7, ym11
    vcmpps        k2{k1}, ym14, ym12, 1
    vmulps        ym5, ym5, ym5
    vdivps        ym5{k2}{z}, ym5, ym4

    vextractf32x4 xm0, ym5, 1
    vextracti32x4 xm1, ym10, 1
    vcmpps        k2, xm5, xm0, 1
    vblendmps     xm3{k2}, xm5, xm0
    vpblendmd     xm2{k2}, xm10, xm1

    vmovhlps      xm0, xm3, xm3
    vpshufd       xm1, xm2, q3232
    vcmpps        k2, xm3, xm0, 1
    vblendmps     xm3{k2}, xm3, xm0
    vpblendmd     xm2{k2}, xm2, xm1

    vshufps       xm0, xm3, xm3, q1111
    vpshufd       xm1, xm2, q1111
    vcmpss        k2, xm3, xm0, 1
    vpblendmd     xm2{k2}, xm2, xm1

    vpbroadcastd  ym2, xm2
    vpermps       ym3, ym2, ym11
    vpermps       ym4, ym2, ym12
    vsubps        ym7, ym7, ym3
    vsubps        ym6, ym6, ym4
    vpcmpeqd      k2, ym2, ym10
    vsubps        ym12{k2}, ym12, ym9

    add           Kd, 1
    jnz           .n8_sub_loop
    vaddps        ym6, ym6, ym6

.n8_finish:
    vpandd        ym1, ym13, [const_float_sign_mask_16]{1to8}
    vpord         ym12, ym12, ym1
    vcvtps2dq     ym12, ym12
    vmovdqu32     [outYq]{k1}, ym12
    vmovaps       xmm0, xm6
    RET

.zero_n8:
    vpxord        ym0, ym0, ym0
    vmovdqu32     [outYq]{k1}, ym0
    vmovss        xmm0, [const_float_1_16]
    RET

align 16
.n4:
    vmovups       xm13{k1}{z}, [inXq]
    vpandd        xm11, xm13, [const_float_abs_mask_16]{1to4}

    vmovhlps      xm0, xm11, xm11
    vaddps        xm1, xm11, xm0
    vshufps       xm0, xm1, xm1, 1
    vaddss        xm1, xm1, xm0
    vpxord        xm0, xm0, xm0
    vcomiss       xm0, xm1
    jz            .zero_n4

    vcvtsi2ss     xm0, xm0, Kd
    vdivss        xm0, xm0, xm1
    vbroadcastss  xm0, xm0

    vmulps        xm12, xm0, xm11
    vcvtps2dq     xm5, xm12
    vcvtdq2ps     xm12, xm5
    vmulps        xm6, xm12, xm12
    HSUMPS_XMM_BCAST 6, 1
    HADDD_XMM     5, 4
    vmovd         r4d, xm5
    sub           Kd, r4d
    jz            .n4_finish

    vmulps        xm7, xm11, xm12
    HSUMPS_XMM_BCAST 7, 0
    vmovaps       xm8, [const_float_0_5_16]
    vmovaps       xm9, [const_float_1_16]
    vmovdqa32     xm10, [const_idx_0_15]
    vpxord        xm14, xm14, xm14
    vmulps        xm6, xm6, xm8
    jc            .n4_sub_loop

align 16
.n4_add_loop:
    vaddps        xm6, xm6, xm8
    vaddps        xm4, xm6, xm12
    vaddps        xm5, xm7, xm11
    vmulps        xm5, xm5, xm5
    vdivps        xm5{k1}{z}, xm5, xm4

    vmovhlps      xm0, xm5, xm5
    vpshufd       xm1, xm10, q3232
    vcmpps        k2, xm5, xm0, 1
    vblendmps     xm3{k2}, xm5, xm0
    vpblendmd     xm2{k2}, xm10, xm1

    vshufps       xm0, xm3, xm3, q1111
    vpshufd       xm1, xm2, q1111
    vcmpss        k2, xm3, xm0, 1
    vpblendmd     xm2{k2}, xm2, xm1

    vpbroadcastd  xm2, xm2
    vpermilps     xm3, xm11, xm2
    vpermilps     xm4, xm12, xm2
    vaddps        xm7, xm7, xm3
    vaddps        xm6, xm6, xm4
    vpcmpeqd      k2, xm2, xm10
    vaddps        xm12{k2}, xm12, xm9

    sub           Kd, 1
    jnz           .n4_add_loop
    vaddps        xm6, xm6, xm6
    jmp           .n4_finish

align 16
.n4_sub_loop:
    vaddps        xm6, xm6, xm8
    vsubps        xm4, xm6, xm12
    vsubps        xm5, xm7, xm11
    vcmpps        k2{k1}, xm14, xm12, 1
    vmulps        xm5, xm5, xm5
    vdivps        xm5{k2}{z}, xm5, xm4

    vmovhlps      xm0, xm5, xm5
    vpshufd       xm1, xm10, q3232
    vcmpps        k2, xm5, xm0, 1
    vblendmps     xm3{k2}, xm5, xm0
    vpblendmd     xm2{k2}, xm10, xm1

    vshufps       xm0, xm3, xm3, q1111
    vpshufd       xm1, xm2, q1111
    vcmpss        k2, xm3, xm0, 1
    vpblendmd     xm2{k2}, xm2, xm1

    vpbroadcastd  xm2, xm2
    vpermilps     xm3, xm11, xm2
    vpermilps     xm4, xm12, xm2
    vsubps        xm7, xm7, xm3
    vsubps        xm6, xm6, xm4
    vpcmpeqd      k2, xm2, xm10
    vsubps        xm12{k2}, xm12, xm9

    add           Kd, 1
    jnz           .n4_sub_loop
    vaddps        xm6, xm6, xm6

.n4_finish:
    vpandd        xm1, xm13, [const_float_sign_mask_16]{1to4}
    vpord         xm12, xm12, xm1
    vcvtps2dq     xm12, xm12
    vmovdqu32     [outYq]{k1}, xm12
    vmovaps       xmm0, xm6
    RET

.zero_n4:
    vpxord        xm0, xm0, xm0
    vmovdqu32     [outYq]{k1}, xm0
    vmovss        xmm0, [const_float_1_16]
    RET

; --- General path: N > 16 (16f/iter ZMM, k1 tail mask, vmovups for outY) ---
align 16
.general:
    lea           r4d, [Nd - 1]
    and           r4d, 15
    add           r4d, 1                ; tail_count in 1..16
    lea           r5, [const_k16_mask]
    kmovw         k1, [r5 + r4*2]

    add           Nd, 15
    and           Nd, ~15
    shl           Nd, 2                 ; aligned byte length (>= 128)
    lea           r5d, [Nd - 64]        ; tail chunk byte offset (>= 64)

    vmovaps       m0, [const_float_abs_mask_16]
    mov           r4d, r5d
    vmovups       m1{k1}{z}, [inXq + r4]
    vpandd        m1, m1, m0
    vmovaps       [rsp + r4], m1
align 16
.gen_abs_loop:
    sub           r4d, 64
    jc            .gen_abs_done
    vmovups       m2, [inXq + r4]
    vpandd        m2, m2, m0
    vmovaps       [rsp + r4], m2
    vaddps        m1, m1, m2
    jmp           .gen_abs_loop

.gen_abs_done:
    vextractf32x8 ym0, m1, 1
    vaddps        ym1, ym1, ym0
    vextractf32x4 xm0, ym1, 1
    vaddps        xm1, xm1, xm0
    vmovhlps      xm0, xm1, xm1
    vaddps        xm1, xm1, xm0
    vshufps       xm0, xm1, xm1, 1
    vaddss        xm1, xm1, xm0
    vpxord        xm0, xm0, xm0
    vcomiss       xm0, xm1
    jz            .gen_zero

    vcvtsi2ss     xm0, xm0, Kd
    vdivss        xm0, xm0, xm1
    vbroadcastss  m0, xm0

    mov           r4d, r5d
    vpxord        m5, m5, m5
    vpxord        m6, m6, m6
    vpxord        m7, m7, m7
align 16
.gen_guess_loop:
    vmovaps       m1, [rsp + r4]
    vmulps        m2, m0, m1
    vcvtps2dq     m2, m2
    vpaddd        m5, m5, m2
    vcvtdq2ps     m2, m2
    vmovups       [outYq + r4], m2
    vfmadd231ps   m7, m1, m2
    vfmadd231ps   m6, m2, m2
    sub           r4d, 64
    jnc           .gen_guess_loop

    HSUMPS_ZMM_BCAST 6, 1
    HADDD_ZMM     5, 4
    vmovd         r4d, xm5
    sub           Kd, r4d
    jz            .gen_finish

    vmovaps       m8, [const_float_0_5_16]
    vmovaps       m9, [const_float_1_16]
    vmovdqa32     m10, [const_byte_offsets_16]
    vpxord        m14, m14, m14
    HSUMPS_ZMM_BCAST 7, 0
    vmulps        m6, m6, m8
    jc            .gen_sub_loop

align 16
.gen_add_loop:
    AVX512_GEN_PULSES_SEARCH add
    sub           Kd, 1
    jnz           .gen_add_loop
    vaddps        m6, m6, m6
    jmp           .gen_finish

align 16
.gen_sub_loop:
    AVX512_GEN_PULSES_SEARCH sub
    add           Kd, 1
    jnz           .gen_sub_loop
    vaddps        m6, m6, m6

.gen_finish:
    vmovaps       m2, [const_float_sign_mask_16]
    mov           r4d, r5d
    vmovups       m0, [outYq + r4]
    vmovups       m1{k1}{z}, [inXq + r4]
    vpandd        m1, m1, m2
    vpord         m0, m0, m1
    vcvtps2dq     m3, m0
    vmovdqu32     [outYq + r4]{k1}, m3
align 16
.gen_sign_loop:
    sub           r4d, 64
    jc            .gen_ret
    vmovups       m0, [outYq + r4]
    vmovups       m1, [inXq + r4]
    vpandd        m1, m1, m2
    vpord         m0, m0, m1
    vcvtps2dq     m3, m0
    vmovdqu32     [outYq + r4], m3
    jmp           .gen_sign_loop

.gen_ret:
    vmovaps       xmm0, xm6
    RET

.gen_zero:
    vpxord        m0, m0, m0
    mov           r4d, r5d
    vmovdqu32     [outYq + r4]{k1}, m0
.gen_zero_loop:
    sub           r4d, 64
    jc            .gen_zero_ret
    vmovdqu32     [outYq + r4], m0
    jmp           .gen_zero_loop
.gen_zero_ret:
    vmovss        xmm0, [const_float_1_16]
    RET

%endif ; HAVE_AVX512_EXTERNAL
%endif ; ARCH_X86_64
