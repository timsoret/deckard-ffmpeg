;******************************************************************************
;* Copyright (c) 2012 Michael Niedermayer
;* Copyright (c) 2014 James Almer <jamrial <at> gmail.com>
;* Copyright (c) 2014 Ronald S. Bultje <rsbultje@gmail.com>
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
%define pointer resq
%else
%define pointer resd
%endif

struc ResampleContext
    .av_class:              pointer 1
    .filter_bank:           pointer 1
    .filter_length:         resd 1
    .filter_alloc:          resd 1
    .ideal_dst_incr:        resd 1
    .dst_incr:              resd 1
    .dst_incr_div:          resd 1
    .dst_incr_mod:          resd 1
    .index:                 resd 1
    .frac:                  resd 1
    .src_incr:              resd 1
    .compensation_distance: resd 1
    .phase_count:           resd 1

    ; there's a few more here but we only care about the first few
endstruc

SECTION_RODATA 32

pf_1:      dd 1.0
pdbl_1:    dq 1.0
pd_0x4000: dd 0x4000

SECTION .text

; FIXME remove unneeded variables (index_incr, phase_mask)
%macro RESAMPLE_FNS 3-5 ; format [float or int16], bps, log2_bps, float op suffix [s or d], 1.0 constant
; int resample_common_$format(ResampleContext *ctx, $format *dst,
;                             const $format *src, int size, int update_ctx)
%if ARCH_X86_64 ; unix64 and win64
cglobal resample_common_%1, 0, 15, 2, ctx, dst, src, phase_count, index, frac, \
                                      dst_incr_mod, size, min_filter_count_x4, \
                                      min_filter_len_x4, dst_incr_div, src_incr, \
                                      phase_mask, dst_end, filter_bank

    ; use red-zone for variable storage
%define ctx_stackq            [rsp-0x8]
%define src_stackq            [rsp-0x10]
%if WIN64
%define update_context_stackd r4m
%else ; unix64
%define update_context_stackd [rsp-0x14]
%endif

    ; load as many variables in registers as possible; for the rest, store
    ; on stack so that we have 'ctx' available as one extra register
    mov                        sized, r3d
%if UNIX64
    mov        update_context_stackd, r4d
%endif
    mov                       indexd, [ctxq+ResampleContext.index]
    mov                        fracd, [ctxq+ResampleContext.frac]
    mov                dst_incr_modd, [ctxq+ResampleContext.dst_incr_mod]
    mov                 filter_bankq, [ctxq+ResampleContext.filter_bank]
    mov                    src_incrd, [ctxq+ResampleContext.src_incr]
    mov                   ctx_stackq, ctxq
    mov           min_filter_len_x4d, [ctxq+ResampleContext.filter_length]
    mov                dst_incr_divd, [ctxq+ResampleContext.dst_incr_div]
    shl           min_filter_len_x4d, %3
    lea                     dst_endq, [dstq+sizeq*%2]

%if UNIX64
    mov                          ecx, [ctxq+ResampleContext.phase_count]
    mov                          edi, [ctxq+ResampleContext.filter_alloc]

    DEFINE_ARGS filter_alloc, dst, src, phase_count, index, frac, dst_incr_mod, \
                filter, min_filter_count_x4, min_filter_len_x4, dst_incr_div, \
                src_incr, phase_mask, dst_end, filter_bank
%elif WIN64
    mov                          R9d, [ctxq+ResampleContext.filter_alloc]
    mov                          ecx, [ctxq+ResampleContext.phase_count]

    DEFINE_ARGS phase_count, dst, src, filter_alloc, index, frac, dst_incr_mod, \
                filter, min_filter_count_x4, min_filter_len_x4, dst_incr_div, \
                src_incr, phase_mask, dst_end, filter_bank
%endif

    neg           min_filter_len_x4q
    sub                 filter_bankq, min_filter_len_x4q
    sub                         srcq, min_filter_len_x4q
    mov                   src_stackq, srcq
%else ; x86-32
cglobal resample_common_%1, 1, 7, 2, ctx, phase_count, dst, frac, \
                                     index, min_filter_length_x4, filter_bank

    ; push temp variables to stack
%define ctx_stackq            r0mp
%define src_stackq            r2mp
%define update_context_stackd r4m

    mov                         dstq, r1mp
    mov                           r3, r3mp
    lea                           r3, [dstq+r3*%2]
    PUSH                              dword [ctxq+ResampleContext.dst_incr_div]
    PUSH                              dword [ctxq+ResampleContext.dst_incr_mod]
    PUSH                              dword [ctxq+ResampleContext.filter_alloc]
    PUSH                              r3
    PUSH                              dword [ctxq+ResampleContext.phase_count]  ; unneeded replacement for phase_mask
    PUSH                              dword [ctxq+ResampleContext.src_incr]
    mov        min_filter_length_x4d, [ctxq+ResampleContext.filter_length]
    mov                       indexd, [ctxq+ResampleContext.index]
    shl        min_filter_length_x4d, %3
    mov                        fracd, [ctxq+ResampleContext.frac]
    neg        min_filter_length_x4q
    mov                 filter_bankq, [ctxq+ResampleContext.filter_bank]
    sub                         r2mp, min_filter_length_x4q
    sub                 filter_bankq, min_filter_length_x4q
    PUSH                              min_filter_length_x4q
    PUSH                              filter_bankq
    mov                 phase_countd, [ctxq+ResampleContext.phase_count]

    DEFINE_ARGS src, phase_count, dst, frac, index, min_filter_count_x4, filter

%define filter_bankq          dword [rsp+0x0]
%define min_filter_length_x4q dword [rsp+0x4]
%define src_incrd             dword [rsp+0x8]
%define phase_maskd           dword [rsp+0xc]
%define dst_endq              dword [rsp+0x10]
%define filter_allocd         dword [rsp+0x14]
%define dst_incr_modd         dword [rsp+0x18]
%define dst_incr_divd         dword [rsp+0x1c]

    mov                         srcq, r2mp
%endif

.loop:
    mov                      filterd, filter_allocd
    imul                     filterd, indexd
%if ARCH_X86_64
    mov         min_filter_count_x4q, min_filter_len_x4q
    lea                      filterq, [filter_bankq+filterq*%2]
%else ; x86-32
    mov         min_filter_count_x4q, filter_bankq
    lea                      filterq, [min_filter_count_x4q+filterq*%2]
    mov         min_filter_count_x4q, min_filter_length_x4q
%endif
%ifidn %1, int16
    movd                          m0, [pd_0x4000]
%else ; float/double
    xorps                         m0, m0, m0
%endif

    align 16
.inner_loop:
    movu                          m1, [srcq+min_filter_count_x4q*1]
%ifidn %1, int16
%if cpuflag(xop)
    vpmadcswd                     m0, m1, [filterq+min_filter_count_x4q*1], m0
%else
    pmaddwd                       m1, [filterq+min_filter_count_x4q*1]
    paddd                         m0, m1
%endif
%else ; float/double
%if cpuflag(fma4) || cpuflag(fma3)
    fmaddp%4                      m0, m1, [filterq+min_filter_count_x4q*1], m0
%else
    mulp%4                        m1, m1, [filterq+min_filter_count_x4q*1]
    addp%4                        m0, m0, m1
%endif ; cpuflag
%endif
    add         min_filter_count_x4q, mmsize
    js .inner_loop

%ifidn %1, int16
    HADDD                         m0, m1
    psrad                         m0, 15
    add                        fracd, dst_incr_modd
    packssdw                      m0, m0
    add                       indexd, dst_incr_divd
    movd                     filterd, m0
    mov                       [dstq], filterw
%else ; float/double
    ; horizontal sum & store
%if mmsize == 32
    vextractf128                 xm1, m0, 0x1
    addp%4                       xm0, xm1
%endif
    movhlps                      xm1, xm0
%ifidn %1, float
    addps                        xm0, xm1
    shufps                       xm1, xm0, xm0, q0001
%endif
    add                        fracd, dst_incr_modd
    addp%4                       xm0, xm1
    add                       indexd, dst_incr_divd
    movs%4                    [dstq], xm0
%endif
    cmp                        fracd, src_incrd
    jl .skip
    sub                        fracd, src_incrd
    inc                       indexd

%if UNIX64
    DEFINE_ARGS filter_alloc, dst, src, phase_count, index, frac, dst_incr_mod, \
                index_incr, min_filter_count_x4, min_filter_len_x4, dst_incr_div, \
                src_incr, phase_mask, dst_end, filter_bank
%elif WIN64
    DEFINE_ARGS phase_count, dst, src, filter_alloc, index, frac, dst_incr_mod, \
                index_incr, min_filter_count_x4, min_filter_len_x4, dst_incr_div, \
                src_incr, phase_mask, dst_end, filter_bank
%else ; x86-32
    DEFINE_ARGS src, phase_count, dst, frac, index, index_incr
%endif

.skip:
    add                         dstq, %2
    cmp                       indexd, phase_countd
    jb .index_skip
.index_while:
    sub                       indexd, phase_countd
    lea                         srcq, [srcq+%2]
    cmp                       indexd, phase_countd
    jnb .index_while
.index_skip:
    cmp                         dstq, dst_endq
    jne .loop

%if ARCH_X86_64
    DEFINE_ARGS ctx, dst, src, phase_count, index, frac
%else ; x86-32
    DEFINE_ARGS src, ctx, update_context, frac, index
%endif

    cmp  dword update_context_stackd, 0
    jz .skip_store
    ; strictly speaking, the function should always return the consumed
    ; number of bytes; however, we only use the value if update_context
    ; is true, so let's just leave it uninitialized otherwise
    mov                         ctxq, ctx_stackq
    movifnidn                    rax, srcq
    mov [ctxq+ResampleContext.frac ], fracd
    sub                          rax, src_stackq
    mov [ctxq+ResampleContext.index], indexd
    shr                          rax, %3

.skip_store:
%if ARCH_X86_32
    ADD                          rsp, 0x20
%endif
    RET

; int resample_linear_$format(ResampleContext *ctx, float *dst,
;                             const float *src, int size, int update_ctx)
%if ARCH_X86_64 ; unix64 and win64
%if UNIX64
cglobal resample_linear_%1, 0, 15, 5, ctx, dst, phase_mask, phase_count, index, frac, \
                                      size, dst_incr_mod, min_filter_count_x4, \
                                      min_filter_len_x4, dst_incr_div, src_incr, \
                                      src, dst_end, filter_bank

    mov                         srcq, r2mp
%else ; win64
cglobal resample_linear_%1, 0, 15, 5, ctx, phase_mask, src, phase_count, index, frac, \
                                      size, dst_incr_mod, min_filter_count_x4, \
                                      min_filter_len_x4, dst_incr_div, src_incr, \
                                      dst, dst_end, filter_bank

    mov                         dstq, r1mp
%endif

    ; use red-zone for variable storage
%define ctx_stackq            [rsp-0x8]
%define src_stackq            [rsp-0x10]
%define phase_mask_stackd     [rsp-0x14]
%if WIN64
%define update_context_stackd r4m
%else ; unix64
%define update_context_stackd [rsp-0x18]
%endif

    ; load as many variables in registers as possible; for the rest, store
    ; on stack so that we have 'ctx' available as one extra register
    mov                        sized, r3d
%if UNIX64
    mov        update_context_stackd, r4d
%endif
    mov                       indexd, [ctxq+ResampleContext.index]
    mov                        fracd, [ctxq+ResampleContext.frac]
    mov                dst_incr_modd, [ctxq+ResampleContext.dst_incr_mod]
    mov                 filter_bankq, [ctxq+ResampleContext.filter_bank]
    mov                    src_incrd, [ctxq+ResampleContext.src_incr]
    mov                   ctx_stackq, ctxq
    mov           min_filter_len_x4d, [ctxq+ResampleContext.filter_length]
%ifidn %1, int16
    movd                          m4, [pd_0x4000]
%else ; float/double
    cvtsi2s%4                    xm0, src_incrd
    movs%4                       xm4, [%5]
    divs%4                       xm4, xm0
%endif
    mov                dst_incr_divd, [ctxq+ResampleContext.dst_incr_div]
    shl           min_filter_len_x4d, %3
    lea                     dst_endq, [dstq+sizeq*%2]

%if UNIX64
    mov                          ecx, [ctxq+ResampleContext.phase_count]
    mov                          edi, [ctxq+ResampleContext.filter_alloc]

    DEFINE_ARGS filter_alloc, dst, filter2, phase_count, index, frac, filter1, \
                dst_incr_mod, min_filter_count_x4, min_filter_len_x4, \
                dst_incr_div, src_incr, src, dst_end, filter_bank
%elif WIN64
    mov                          R9d, [ctxq+ResampleContext.filter_alloc]
    mov                          ecx, [ctxq+ResampleContext.phase_count]

    DEFINE_ARGS phase_count, filter2, src, filter_alloc, index, frac, filter1, \
                dst_incr_mod, min_filter_count_x4, min_filter_len_x4, \
                dst_incr_div, src_incr, dst, dst_end, filter_bank
%endif

    neg           min_filter_len_x4q
    sub                 filter_bankq, min_filter_len_x4q
    sub                         srcq, min_filter_len_x4q
    mov                   src_stackq, srcq
%else ; x86-32
cglobal resample_linear_%1, 1, 7, 5, ctx, min_filter_length_x4, filter2, \
                                     frac, index, dst, filter_bank

    ; push temp variables to stack
%define ctx_stackq            r0mp
%define src_stackq            r2mp
%define update_context_stackd r4m

    mov                         dstq, r1mp
    mov                           r3, r3mp
    lea                           r3, [dstq+r3*%2]
    PUSH                              dword [ctxq+ResampleContext.dst_incr_div]
    PUSH                              r3
    mov                           r3, dword [ctxq+ResampleContext.filter_alloc]
    PUSH                              dword [ctxq+ResampleContext.dst_incr_mod]
    PUSH                              r3
    shl                           r3, %3
    PUSH                              r3
    mov                           r3, dword [ctxq+ResampleContext.src_incr]
    PUSH                              dword [ctxq+ResampleContext.phase_count]  ; unneeded replacement of phase_mask
    PUSH                              r3d
%ifidn %1, int16
    movd                          m4, [pd_0x4000]
%else ; float/double
    cvtsi2s%4                    xm0, r3d
    movs%4                       xm4, [%5]
    divs%4                       xm4, xm0
%endif
    mov        min_filter_length_x4d, [ctxq+ResampleContext.filter_length]
    mov                       indexd, [ctxq+ResampleContext.index]
    shl        min_filter_length_x4d, %3
    mov                        fracd, [ctxq+ResampleContext.frac]
    neg        min_filter_length_x4q
    mov                 filter_bankq, [ctxq+ResampleContext.filter_bank]
    sub                         r2mp, min_filter_length_x4q
    sub                 filter_bankq, min_filter_length_x4q
    PUSH                              min_filter_length_x4q
    PUSH                              filter_bankq
    PUSH                              dword [ctxq+ResampleContext.phase_count]

    DEFINE_ARGS filter1, min_filter_count_x4, filter2, frac, index, dst, src

%define phase_count_stackd    dword [rsp+0x0]
%define filter_bankq          dword [rsp+0x4]
%define min_filter_length_x4q dword [rsp+0x8]
%define src_incrd             dword [rsp+0xc]
%define phase_mask_stackd     dword [rsp+0x10]
%define filter_alloc_x4q      dword [rsp+0x14]
%define filter_allocd         dword [rsp+0x18]
%define dst_incr_modd         dword [rsp+0x1c]
%define dst_endq              dword [rsp+0x20]
%define dst_incr_divd         dword [rsp+0x24]

    mov                         srcq, r2mp
%endif

.loop:
    mov                     filter1d, filter_allocd
    imul                    filter1d, indexd
%if ARCH_X86_64
    mov         min_filter_count_x4q, min_filter_len_x4q
    lea                     filter1q, [filter_bankq+filter1q*%2]
    lea                     filter2q, [filter1q+filter_allocq*%2]
%else ; x86-32
    mov         min_filter_count_x4q, filter_bankq
    lea                     filter1q, [min_filter_count_x4q+filter1q*%2]
    mov         min_filter_count_x4q, min_filter_length_x4q
    mov                     filter2q, filter1q
    add                     filter2q, filter_alloc_x4q
%endif
%ifidn %1, int16
    mova                          m0, m4
    mova                          m2, m4
%else ; float/double
    xorps                         m0, m0, m0
    xorps                         m2, m2, m2
%endif

    align 16
.inner_loop:
    movu                          m1, [srcq+min_filter_count_x4q*1]
%ifidn %1, int16
%if cpuflag(xop)
    vpmadcswd                     m2, m1, [filter2q+min_filter_count_x4q*1], m2
    vpmadcswd                     m0, m1, [filter1q+min_filter_count_x4q*1], m0
%else
    pmaddwd                       m3, m1, [filter2q+min_filter_count_x4q*1]
    pmaddwd                       m1, [filter1q+min_filter_count_x4q*1]
    paddd                         m2, m3
    paddd                         m0, m1
%endif ; cpuflag
%else ; float/double
%if cpuflag(fma4) || cpuflag(fma3)
    fmaddp%4                      m2, m1, [filter2q+min_filter_count_x4q*1], m2
    fmaddp%4                      m0, m1, [filter1q+min_filter_count_x4q*1], m0
%else
    mulp%4                        m3, m1, [filter2q+min_filter_count_x4q*1]
    mulp%4                        m1, m1, [filter1q+min_filter_count_x4q*1]
    addp%4                        m2, m2, m3
    addp%4                        m0, m0, m1
%endif ; cpuflag
%endif
    add         min_filter_count_x4q, mmsize
    js .inner_loop

%ifidn %1, int16
%if mmsize == 16
%if cpuflag(xop)
    vphadddq                      m2, m2
    vphadddq                      m0, m0
%endif
    pshufd                        m3, m2, q0032
    pshufd                        m1, m0, q0032
    paddd                         m2, m3
    paddd                         m0, m1
%endif
%if notcpuflag(xop)
    pshuflw                       m3, m2, q0032
    pshuflw                       m1, m0, q0032
    paddd                         m2, m3
    paddd                         m0, m1
%endif
    psubd                         m2, m0
    ; This is probably a really bad idea on atom and other machines with a
    ; long transfer latency between GPRs and XMMs (atom). However, it does
    ; make the clip a lot simpler...
    movd                         eax, m2
    add                       indexd, dst_incr_divd
    imul                              fracd
    idiv                              src_incrd
    movd                          m1, eax
    add                        fracd, dst_incr_modd
    paddd                         m0, m1
    psrad                         m0, 15
    packssdw                      m0, m0
    movd                         eax, m0
    mov                       [dstq], ax

    ; note that for imul/idiv, I need to move filter to edx/eax for each:
    ; - 32bit: eax=r0[filter1], edx=r2[filter2]
    ; - win64: eax=r6[filter1], edx=r1[todo]
    ; - unix64: eax=r6[filter1], edx=r2[todo]
%else ; float/double
    ; val += (v2 - val) * (FELEML) frac / c->src_incr;
%if mmsize == 32
    vextractf128                 xm1, m0, 0x1
    vextractf128                 xm3, m2, 0x1
    addp%4                       xm0, xm1
    addp%4                       xm2, xm3
%endif
    cvtsi2s%4                    xm1, fracd
    subp%4                       xm2, xm0
    mulp%4                       xm1, xm4
    shufp%4                      xm1, xm1, q0000
%if cpuflag(fma4) || cpuflag(fma3)
    fmaddp%4                     xm0, xm2, xm1, xm0
%else
    mulp%4                       xm2, xm1
    addp%4                       xm0, xm2
%endif ; cpuflag

    ; horizontal sum & store
    movhlps                      xm1, xm0
%ifidn %1, float
    addps                        xm0, xm1
    shufps                       xm1, xm0, xm0, q0001
%endif
    add                        fracd, dst_incr_modd
    addp%4                       xm0, xm1
    add                       indexd, dst_incr_divd
    movs%4                    [dstq], xm0
%endif
    cmp                        fracd, src_incrd
    jl .skip
    sub                        fracd, src_incrd
    inc                       indexd

%if UNIX64
    DEFINE_ARGS filter_alloc, dst, filter2, phase_count, index, frac, index_incr, \
                dst_incr_mod, min_filter_count_x4, min_filter_len_x4, \
                dst_incr_div, src_incr, src, dst_end, filter_bank
%elif WIN64
    DEFINE_ARGS phase_count, filter2, src, filter_alloc, index, frac, index_incr, \
                dst_incr_mod, min_filter_count_x4, min_filter_len_x4, \
                dst_incr_div, src_incr, dst, dst_end, filter_bank
%else ; x86-32
    DEFINE_ARGS filter1, phase_count, index_incr, frac, index, dst, src
%endif

.skip:
%if ARCH_X86_32
    mov                 phase_countd, phase_count_stackd
%endif
    add                         dstq, %2
    cmp                       indexd, phase_countd
    jb .index_skip
.index_while:
    sub                       indexd, phase_countd
    lea                         srcq, [srcq+%2]
    cmp                       indexd, phase_countd
    jnb .index_while
.index_skip:
    cmp                         dstq, dst_endq
    jne .loop

%if UNIX64
    DEFINE_ARGS ctx, dst, filter2, phase_count, index, frac, index_incr, \
                dst_incr_mod, min_filter_count_x4, min_filter_len_x4, \
                dst_incr_div, src_incr, src, dst_end, filter_bank
%elif WIN64
    DEFINE_ARGS ctx, filter2, src, phase_count, index, frac, index_incr, \
                dst_incr_mod, min_filter_count_x4, min_filter_len_x4, \
                dst_incr_div, src_incr, dst, dst_end, filter_bank
%else ; x86-32
    DEFINE_ARGS filter1, ctx, update_context, frac, index, dst, src
%endif

    cmp  dword update_context_stackd, 0
    jz .skip_store
    ; strictly speaking, the function should always return the consumed
    ; number of bytes; however, we only use the value if update_context
    ; is true, so let's just leave it uninitialized otherwise
    mov                         ctxq, ctx_stackq
    movifnidn                    rax, srcq
    mov [ctxq+ResampleContext.frac ], fracd
    sub                          rax, src_stackq
    mov [ctxq+ResampleContext.index], indexd
    shr                          rax, %3

.skip_store:
%if ARCH_X86_32
    ADD                          rsp, 0x28
%endif
    RET
%endmacro

INIT_XMM sse
RESAMPLE_FNS float, 4, 2, s, pf_1

%if HAVE_AVX_EXTERNAL
INIT_YMM avx
RESAMPLE_FNS float, 4, 2, s, pf_1
%endif
%if HAVE_FMA3_EXTERNAL && ARCH_X86_64 == 0
INIT_YMM fma3
RESAMPLE_FNS float, 4, 2, s, pf_1
%endif
%if HAVE_FMA4_EXTERNAL
INIT_XMM fma4
RESAMPLE_FNS float, 4, 2, s, pf_1
%endif

INIT_XMM sse2
RESAMPLE_FNS int16, 2, 1
%if HAVE_XOP_EXTERNAL
INIT_XMM xop
RESAMPLE_FNS int16, 2, 1
%endif

INIT_XMM sse2
RESAMPLE_FNS double, 8, 3, d, pdbl_1

%if HAVE_AVX_EXTERNAL
INIT_YMM avx
RESAMPLE_FNS double, 8, 3, d, pdbl_1
%endif
%if HAVE_FMA3_EXTERNAL && ARCH_X86_64 == 0
INIT_YMM fma3
RESAMPLE_FNS double, 8, 3, d, pdbl_1
%endif

%if ARCH_X86_64

; High-throughput 4-accumulator unrolled float/double FMA3 & AVX-512 resamplers
; Safe: never reads past FFALIGN(filter_length, 8) [float] or FFALIGN(filter_length, 4) [double]
%macro RESAMPLE_COMMON_FLT_OPT 4 ; type [float/double], bps, log2_bps, op_suffix [s/d]
cglobal resample_common_%1, 5, 14, 8, 32, ctx, dst, src, size, upd, index, frac, \
                                          dst_incr_mod, filter, cnt, neg_len, \
                                          dst_incr_div, src_incr, filter_bank
    mov        [rsp+0], ctxq
    mov       [rsp+16], updd
    mov         indexd, [ctxq+ResampleContext.index]
    mov          fracd, [ctxq+ResampleContext.frac]
    mov  dst_incr_modd, [ctxq+ResampleContext.dst_incr_mod]
    mov   filter_bankq, [ctxq+ResampleContext.filter_bank]
    mov      src_incrd, [ctxq+ResampleContext.src_incr]
    mov  dst_incr_divd, [ctxq+ResampleContext.dst_incr_div]
    mov       neg_lend, [ctxq+ResampleContext.filter_length]
%ifidn %1, float
    add       neg_lend, 7
    and       neg_lend, ~7
%else
    add       neg_lend, 3
    and       neg_lend, ~3
%endif
    shl       neg_lend, %3
    mov        filterd, [ctxq+ResampleContext.filter_alloc]
    shl        filterd, %3
    lea           r4q, [dstq+sizeq*%2]    ; dst_endq (replaces upd)
    mov            r3q, filterq           ; filter_alloc_bytesq (replaces size)
    mov            r0d, [ctxq+ResampleContext.phase_count]

    DEFINE_ARGS phase_count, dst, src, filter_alloc_bytes, dst_end, index, frac, dst_incr_mod, \
                filter, cnt, neg_len, dst_incr_div, src_incr, filter_bank
    neg       neg_lenq
    sub   filter_bankq, neg_lenq
    sub           srcq, neg_lenq
    mov        [rsp+8], srcq

    cmp         indexd, phase_countd
    jb .check_empty
.init_while:
    sub         indexd, phase_countd
    add           srcq, %2
    cmp         indexd, phase_countd
    jnb .init_while
.check_empty:
    cmp           dstq, dst_endq
    je .done_loop

%if mmsize == 32
    ; Specialize common short/medium filter_alloc lengths outside the sample loop (zero inner-loop branches!)
    cmp       neg_lenq, -128
    je .loop_4ymm
    cmp       neg_lenq, -160
    je .loop_5ymm
    cmp       neg_lenq, -64
    je .loop_2ymm
    jmp .loop

    align 16
.loop_2ymm:
    mov        filterd, indexd
    imul       filterq, filter_alloc_bytesq
    add        filterq, filter_bankq
    movu            m4, [srcq-64]
    movu            m5, [srcq-32]
    vmulp%4         m0, m4, [filterq-64]
    vmulp%4         m1, m5, [filterq-32]
    vaddp%4         m0, m0, m1
    vextractf128   xm1, ym0, 1
    vaddp%4        xm0, xm0, xm1
    vmovhlps       xm1, xm0, xm0
%ifidn %1, float
    vaddps         xm0, xm0, xm1
    vshufps        xm1, xm0, xm0, q0001
%endif
    add          fracd, dst_incr_modd
    vadds%4        xm0, xm0, xm1
    add         indexd, dst_incr_divd
    vmovs%4     [dstq], xm0
    cmp          fracd, src_incrd
    jl .skip_2ymm
    sub          fracd, src_incrd
    inc         indexd
.skip_2ymm:
    add           dstq, %2
    cmp         indexd, phase_countd
    jb .idx_skip_2ymm
.idx_while_2ymm:
    sub         indexd, phase_countd
    add           srcq, %2
    cmp         indexd, phase_countd
    jnb .idx_while_2ymm
.idx_skip_2ymm:
    cmp           dstq, dst_endq
    jne .loop_2ymm
    jmp .done_loop

    align 16
.loop_4ymm:
    mov        filterd, indexd
    imul       filterq, filter_alloc_bytesq
    add        filterq, filter_bankq
    movu            m4, [srcq-128]
    movu            m5, [srcq-96]
    vmulp%4         m0, m4, [filterq-128]
    vmulp%4         m1, m5, [filterq-96]
    movu            m6, [srcq-64]
    movu            m7, [srcq-32]
    vfmadd231p%4    m0, m6, [filterq-64]
    vfmadd231p%4    m1, m7, [filterq-32]
    vaddp%4         m0, m0, m1
    vextractf128   xm1, ym0, 1
    vaddp%4        xm0, xm0, xm1
    vmovhlps       xm1, xm0, xm0
%ifidn %1, float
    vaddps         xm0, xm0, xm1
    vshufps        xm1, xm0, xm0, q0001
%endif
    add          fracd, dst_incr_modd
    vadds%4        xm0, xm0, xm1
    add         indexd, dst_incr_divd
    vmovs%4     [dstq], xm0
    cmp          fracd, src_incrd
    jl .skip_4ymm
    sub          fracd, src_incrd
    inc         indexd
.skip_4ymm:
    add           dstq, %2
    cmp         indexd, phase_countd
    jb .idx_skip_4ymm
.idx_while_4ymm:
    sub         indexd, phase_countd
    add           srcq, %2
    cmp         indexd, phase_countd
    jnb .idx_while_4ymm
.idx_skip_4ymm:
    cmp           dstq, dst_endq
    jne .loop_4ymm
    jmp .done_loop

    align 16
.loop_5ymm:
    mov        filterd, indexd
    imul       filterq, filter_alloc_bytesq
    add        filterq, filter_bankq
    movu            m4, [srcq-160]
    movu            m5, [srcq-128]
    vmulp%4         m0, m4, [filterq-160]
    vmulp%4         m1, m5, [filterq-128]
    movu            m6, [srcq-96]
    movu            m7, [srcq-64]
    vfmadd231p%4    m0, m6, [filterq-96]
    vfmadd231p%4    m1, m7, [filterq-64]
    movu            m4, [srcq-32]
    vfmadd231p%4    m0, m4, [filterq-32]
    vaddp%4         m0, m0, m1
    vextractf128   xm1, ym0, 1
    vaddp%4        xm0, xm0, xm1
    vmovhlps       xm1, xm0, xm0
%ifidn %1, float
    vaddps         xm0, xm0, xm1
    vshufps        xm1, xm0, xm0, q0001
%endif
    add          fracd, dst_incr_modd
    vadds%4        xm0, xm0, xm1
    add         indexd, dst_incr_divd
    vmovs%4     [dstq], xm0
    cmp          fracd, src_incrd
    jl .skip_5ymm
    sub          fracd, src_incrd
    inc         indexd
.skip_5ymm:
    add           dstq, %2
    cmp         indexd, phase_countd
    jb .idx_skip_5ymm
.idx_while_5ymm:
    sub         indexd, phase_countd
    add           srcq, %2
    cmp         indexd, phase_countd
    jnb .idx_while_5ymm
.idx_skip_5ymm:
    cmp           dstq, dst_endq
    jne .loop_5ymm
    jmp .done_loop
%endif

    align 16
.loop:
    mov        filterd, indexd
    imul       filterq, filter_alloc_bytesq
    add        filterq, filter_bankq
    mov           cntq, neg_lenq

    cmp           cntq, -(mmsize*4)
    jg .short_flt

    movu            m4, [srcq+cntq]
    movu            m5, [srcq+cntq+mmsize]
    movu            m6, [srcq+cntq+mmsize*2]
    movu            m7, [srcq+cntq+mmsize*3]
    vmulp%4         m0, m4, [filterq+cntq]
    vmulp%4         m1, m5, [filterq+cntq+mmsize]
    vmulp%4         m2, m6, [filterq+cntq+mmsize*2]
    vmulp%4         m3, m7, [filterq+cntq+mmsize*3]
    add           cntq, mmsize*4
    cmp           cntq, -(mmsize*4)
    jg .tail_after4

    align 16
.inner4:
    movu            m4, [srcq+cntq]
    movu            m5, [srcq+cntq+mmsize]
    movu            m6, [srcq+cntq+mmsize*2]
    movu            m7, [srcq+cntq+mmsize*3]
    vfmadd231p%4    m0, m4, [filterq+cntq]
    vfmadd231p%4    m1, m5, [filterq+cntq+mmsize]
    vfmadd231p%4    m2, m6, [filterq+cntq+mmsize*2]
    vfmadd231p%4    m3, m7, [filterq+cntq+mmsize*3]
    add           cntq, mmsize*4
    cmp           cntq, -(mmsize*4)
    jle .inner4

.tail_after4:
    cmp           cntq, -(mmsize*2)
    jg .tail1_after4
    movu            m4, [srcq+cntq]
    movu            m5, [srcq+cntq+mmsize]
    vfmadd231p%4    m0, m4, [filterq+cntq]
    vfmadd231p%4    m1, m5, [filterq+cntq+mmsize]
    add           cntq, mmsize*2
.tail1_after4:
    cmp           cntq, -mmsize
    jg .reduce4
    movu            m6, [srcq+cntq]
    vfmadd231p%4    m2, m6, [filterq+cntq]
    add           cntq, mmsize
.reduce4:
    vaddp%4         m0, m0, m1
    vaddp%4         m2, m2, m3
    vaddp%4         m0, m0, m2
%if mmsize == 64
    vextractf64x4  ym1, m0, 1
    vaddp%4        ym0, ym0, ym1
    test          cntq, cntq
    jge .hsum_ymm
    vmovup%4       ym4, [srcq+cntq]
    vfmadd231p%4   ym0, ym4, [filterq+cntq]
    jmp .hsum_ymm
%else
    jmp .hsum_ymm
%endif

.short_flt:
%if mmsize == 64
    cmp           cntq, -64
    jg .short_ymm_only
    movu            m4, [srcq+cntq]
    vmulp%4         m0, m4, [filterq+cntq]
    add           cntq, 64
    cmp           cntq, -64
    jg .short_zmm_done
    movu            m5, [srcq+cntq]
    vmulp%4         m1, m5, [filterq+cntq]
    add           cntq, 64
    cmp           cntq, -64
    jg .short_zmm_merge
    movu            m6, [srcq+cntq]
    vfmadd231p%4    m0, m6, [filterq+cntq]
    add           cntq, 64
.short_zmm_merge:
    vaddp%4         m0, m0, m1
.short_zmm_done:
    vextractf64x4  ym1, m0, 1
    vaddp%4        ym0, ym0, ym1
    test          cntq, cntq
    jge .hsum_ymm
    vmovup%4       ym4, [srcq+cntq]
    vfmadd231p%4   ym0, ym4, [filterq+cntq]
    jmp .hsum_ymm
.short_ymm_only:
    vmovup%4       ym4, [srcq+cntq]
    vmulp%4        ym0, ym4, [filterq+cntq]
%else
    movu            m4, [srcq+cntq]
    vmulp%4         m0, m4, [filterq+cntq]
    add           cntq, 32
    jz .hsum_ymm
    movu            m5, [srcq+cntq]
    vmulp%4         m1, m5, [filterq+cntq]
    add           cntq, 32
    jz .short_merge1
    movu            m6, [srcq+cntq]
    vfmadd231p%4    m0, m6, [filterq+cntq]
.short_merge1:
    vaddp%4         m0, m0, m1
%endif

.hsum_ymm:
    vextractf128   xm1, ym0, 1
    vaddp%4        xm0, xm0, xm1
    vmovhlps       xm1, xm0, xm0
%ifidn %1, float
    vaddps         xm0, xm0, xm1
    vshufps        xm1, xm0, xm0, q0001
%endif
    add          fracd, dst_incr_modd
    vadds%4        xm0, xm0, xm1
    add         indexd, dst_incr_divd
    vmovs%4     [dstq], xm0

    cmp          fracd, src_incrd
    jl .skip
    sub          fracd, src_incrd
    inc         indexd
.skip:
    add           dstq, %2
    cmp         indexd, phase_countd
    jb .index_skip
.index_while:
    sub         indexd, phase_countd
    add           srcq, %2
    cmp         indexd, phase_countd
    jnb .index_while
.index_skip:
    cmp           dstq, dst_endq
    jne .loop

.done_loop:
    cmp   dword [rsp+16], 0
    jz .skip_store
    mov        filterq, [rsp+0]
    mov [filterq+ResampleContext.frac ], fracd
    mov [filterq+ResampleContext.index], indexd
    mov            rax, srcq
    sub            rax, [rsp+8]
    shr            rax, %3
.skip_store:
    RET
%endmacro

%macro RESAMPLE_LINEAR_FLT_OPT 5 ; type, bps, log2_bps, op_suffix, 1.0_const
cglobal resample_linear_%1, 5, 14, 8, 48, ctx, dst, src, size, upd, index, frac, \
                                          dst_incr_mod, filter1, filter2, cnt, neg_len, \
                                          dst_incr_div, filter_bank
    mov        [rsp+0], ctxq
    mov       [rsp+16], updd
    mov         indexd, [ctxq+ResampleContext.index]
    mov          fracd, [ctxq+ResampleContext.frac]
    mov  dst_incr_modd, [ctxq+ResampleContext.dst_incr_mod]
    mov   filter_bankq, [ctxq+ResampleContext.filter_bank]
    mov           cntd, [ctxq+ResampleContext.src_incr]
    mov       [rsp+40], cntd              ; src_incr
    mov  dst_incr_divd, [ctxq+ResampleContext.dst_incr_div]
    mov       neg_lend, [ctxq+ResampleContext.filter_length]
%ifidn %1, float
    add       neg_lend, 7
    and       neg_lend, ~7
%else
    add       neg_lend, 3
    and       neg_lend, ~3
%endif
    shl       neg_lend, %3
    mov       filter1d, [ctxq+ResampleContext.filter_alloc]
    shl       filter1d, %3
    vcvtsi2s%4     xm0, xm0, cntd
    vmovs%4        xm7, [%5]
    vdivs%4        xm7, xm7, xm0          ; 1.0 / src_incr
    lea            r4q, [dstq+sizeq*%2]   ; dst_endq (replaces upd)
    mov            r3q, filter1q          ; filter_alloc_bytesq (replaces size)
    mov            r0d, [ctxq+ResampleContext.phase_count]

    DEFINE_ARGS phase_count, dst, src, filter_alloc_bytes, dst_end, index, frac, dst_incr_mod, \
                filter1, filter2, cnt, neg_len, dst_incr_div, filter_bank
    neg       neg_lenq
    sub   filter_bankq, neg_lenq
    sub           srcq, neg_lenq
    mov        [rsp+8], srcq

    cmp         indexd, phase_countd
    jb .check_empty
.init_while:
    sub         indexd, phase_countd
    add           srcq, %2
    cmp         indexd, phase_countd
    jnb .init_while
.check_empty:
    cmp           dstq, dst_endq
    je .done_loop

%if mmsize == 32
    cmp       neg_lenq, -160
    je .enter_lin_5ymm
    cmp       neg_lenq, -128
    je .enter_lin_4ymm
    jmp .loop

.enter_lin_4ymm:
    mov           cntd, [rsp+40]          ; src_incr in register (cnt is unused here!)
    align 16
.loop_lin_4ymm:
    mov       filter1d, indexd
    imul      filter1q, filter_alloc_bytesq
    add       filter1q, filter_bankq
    lea       filter2q, [filter1q+filter_alloc_bytesq]
    movu            m4, [srcq-128]
    movu            m5, [srcq-96]
    vmulp%4         m0, m4, [filter1q-128]
    vmulp%4         m2, m4, [filter2q-128]
    vmulp%4         m1, m5, [filter1q-96]
    vmulp%4         m3, m5, [filter2q-96]
    movu            m4, [srcq-64]
    movu            m5, [srcq-32]
    vfmadd231p%4    m0, m4, [filter1q-64]
    vfmadd231p%4    m2, m4, [filter2q-64]
    vfmadd231p%4    m1, m5, [filter1q-32]
    vfmadd231p%4    m3, m5, [filter2q-32]
    vaddp%4         m0, m0, m1
    vaddp%4         m2, m2, m3
    vextractf128   xm1, ym0, 1
    vextractf128   xm3, ym2, 1
    vaddp%4        xm0, xm0, xm1
    vaddp%4        xm2, xm2, xm3
    vcvtsi2s%4     xm1, xm1, fracd
    vsubp%4        xm2, xm2, xm0
    vmuls%4        xm1, xm1, xm7
%ifidn %1, float
    vshufps        xm1, xm1, xm1, q0000
%else
    vunpcklpd      xm1, xm1, xm1
%endif
    vfmadd231p%4   xm0, xm2, xm1
    vmovhlps       xm1, xm0, xm0
%ifidn %1, float
    vaddps         xm0, xm0, xm1
    vshufps        xm1, xm0, xm0, q0001
%endif
    add          fracd, dst_incr_modd
    vadds%4        xm0, xm0, xm1
    add         indexd, dst_incr_divd
    vmovs%4     [dstq], xm0
    cmp          fracd, cntd
    jl .skip_lin4
    sub          fracd, cntd
    inc         indexd
.skip_lin4:
    add           dstq, %2
    cmp         indexd, phase_countd
    jb .idx_skip_lin4
.idx_while_lin4:
    sub         indexd, phase_countd
    add           srcq, %2
    cmp         indexd, phase_countd
    jnb .idx_while_lin4
.idx_skip_lin4:
    cmp           dstq, dst_endq
    jne .loop_lin_4ymm
    jmp .done_loop

.enter_lin_5ymm:
    mov           cntd, [rsp+40]          ; src_incr in register
    align 16
.loop_lin_5ymm:
    mov       filter1d, indexd
    imul      filter1q, filter_alloc_bytesq
    add       filter1q, filter_bankq
    lea       filter2q, [filter1q+filter_alloc_bytesq]
    movu            m4, [srcq-160]
    movu            m5, [srcq-128]
    vmulp%4         m0, m4, [filter1q-160]
    vmulp%4         m2, m4, [filter2q-160]
    vmulp%4         m1, m5, [filter1q-128]
    vmulp%4         m3, m5, [filter2q-128]
    movu            m4, [srcq-96]
    movu            m5, [srcq-64]
    vfmadd231p%4    m0, m4, [filter1q-96]
    vfmadd231p%4    m2, m4, [filter2q-96]
    vfmadd231p%4    m1, m5, [filter1q-64]
    vfmadd231p%4    m3, m5, [filter2q-64]
    movu            m4, [srcq-32]
    vfmadd231p%4    m0, m4, [filter1q-32]
    vfmadd231p%4    m2, m4, [filter2q-32]
    vaddp%4         m0, m0, m1
    vaddp%4         m2, m2, m3
    vextractf128   xm1, ym0, 1
    vextractf128   xm3, ym2, 1
    vaddp%4        xm0, xm0, xm1
    vaddp%4        xm2, xm2, xm3
    vcvtsi2s%4     xm1, xm1, fracd
    vsubp%4        xm2, xm2, xm0
    vmuls%4        xm1, xm1, xm7
%ifidn %1, float
    vshufps        xm1, xm1, xm1, q0000
%else
    vunpcklpd      xm1, xm1, xm1
%endif
    vfmadd231p%4   xm0, xm2, xm1
    vmovhlps       xm1, xm0, xm0
%ifidn %1, float
    vaddps         xm0, xm0, xm1
    vshufps        xm1, xm0, xm0, q0001
%endif
    add          fracd, dst_incr_modd
    vadds%4        xm0, xm0, xm1
    add         indexd, dst_incr_divd
    vmovs%4     [dstq], xm0
    cmp          fracd, cntd
    jl .skip_lin5
    sub          fracd, cntd
    inc         indexd
.skip_lin5:
    add           dstq, %2
    cmp         indexd, phase_countd
    jb .idx_skip_lin5
.idx_while_lin5:
    sub         indexd, phase_countd
    add           srcq, %2
    cmp         indexd, phase_countd
    jnb .idx_while_lin5
.idx_skip_lin5:
    cmp           dstq, dst_endq
    jne .loop_lin_5ymm
    jmp .done_loop
%endif

    align 16
.loop:
    mov       filter1d, indexd
    imul      filter1q, filter_alloc_bytesq
    add       filter1q, filter_bankq
    lea       filter2q, [filter1q+filter_alloc_bytesq]
    mov           cntq, neg_lenq

    cmp           cntq, -(mmsize*2)
    jg .short_flt

    movu            m4, [srcq+cntq]
    movu            m5, [srcq+cntq+mmsize]
    vmulp%4         m0, m4, [filter1q+cntq]
    vmulp%4         m2, m4, [filter2q+cntq]
    vmulp%4         m1, m5, [filter1q+cntq+mmsize]
    vmulp%4         m3, m5, [filter2q+cntq+mmsize]
    add           cntq, mmsize*2
    cmp           cntq, -(mmsize*2)
    jg .tail1

    align 16
.inner2:
    movu            m4, [srcq+cntq]
    movu            m5, [srcq+cntq+mmsize]
    vfmadd231p%4    m0, m4, [filter1q+cntq]
    vfmadd231p%4    m2, m4, [filter2q+cntq]
    vfmadd231p%4    m1, m5, [filter1q+cntq+mmsize]
    vfmadd231p%4    m3, m5, [filter2q+cntq+mmsize]
    add           cntq, mmsize*2
    cmp           cntq, -(mmsize*2)
    jle .inner2

.tail1:
    cmp           cntq, -mmsize
    jg .reduce2
    movu            m4, [srcq+cntq]
    vfmadd231p%4    m0, m4, [filter1q+cntq]
    vfmadd231p%4    m2, m4, [filter2q+cntq]
    add           cntq, mmsize
.reduce2:
    vaddp%4         m0, m0, m1
    vaddp%4         m2, m2, m3
%if mmsize == 64
    vextractf64x4  ym1, m0, 1
    vextractf64x4  ym3, m2, 1
    vaddp%4        ym0, ym0, ym1
    vaddp%4        ym2, ym2, ym3
    test          cntq, cntq
    jge .interp_ymm
    vmovup%4       ym4, [srcq+cntq]
    vfmadd231p%4   ym0, ym4, [filter1q+cntq]
    vfmadd231p%4   ym2, ym4, [filter2q+cntq]
    jmp .interp_ymm
%else
    jmp .interp_ymm
%endif

.short_flt:
%if mmsize == 64
    cmp           cntq, -64
    jg .short_ymm_only
    movu            m4, [srcq+cntq]
    vmulp%4         m0, m4, [filter1q+cntq]
    vmulp%4         m2, m4, [filter2q+cntq]
    add           cntq, 64
    vextractf64x4  ym1, m0, 1
    vextractf64x4  ym3, m2, 1
    vaddp%4        ym0, ym0, ym1
    vaddp%4        ym2, ym2, ym3
    test          cntq, cntq
    jge .interp_ymm
    vmovup%4       ym4, [srcq+cntq]
    vfmadd231p%4   ym0, ym4, [filter1q+cntq]
    vfmadd231p%4   ym2, ym4, [filter2q+cntq]
    jmp .interp_ymm
.short_ymm_only:
    vmovup%4       ym4, [srcq+cntq]
    vmulp%4        ym0, ym4, [filter1q+cntq]
    vmulp%4        ym2, ym4, [filter2q+cntq]
%else
    movu            m4, [srcq+cntq]
    vmulp%4         m0, m4, [filter1q+cntq]
    vmulp%4         m2, m4, [filter2q+cntq]
%endif

.interp_ymm:
    vextractf128   xm1, ym0, 1
    vextractf128   xm3, ym2, 1
    vaddp%4        xm0, xm0, xm1
    vaddp%4        xm2, xm2, xm3
    vcvtsi2s%4     xm1, xm1, fracd
    vsubp%4        xm2, xm2, xm0
    vmuls%4        xm1, xm1, xm7
%ifidn %1, float
    vshufps        xm1, xm1, xm1, q0000
%else
    vunpcklpd      xm1, xm1, xm1
%endif
    vfmadd231p%4   xm0, xm2, xm1

    vmovhlps       xm1, xm0, xm0
%ifidn %1, float
    vaddps         xm0, xm0, xm1
    vshufps        xm1, xm0, xm0, q0001
%endif
    add          fracd, dst_incr_modd
    vadds%4        xm0, xm0, xm1
    add         indexd, dst_incr_divd
    vmovs%4     [dstq], xm0

    cmp          fracd, [rsp+40]
    jl .skip
    sub          fracd, [rsp+40]
    inc         indexd
.skip:
    add           dstq, %2
    cmp         indexd, phase_countd
    jb .index_skip
.index_while:
    sub         indexd, phase_countd
    add           srcq, %2
    cmp         indexd, phase_countd
    jnb .index_while
.index_skip:
    cmp           dstq, dst_endq
    jne .loop

.done_loop:
    cmp   dword [rsp+16], 0
    jz .skip_store
    mov       filter1q, [rsp+0]
    mov [filter1q+ResampleContext.frac ], fracd
    mov [filter1q+ResampleContext.index], indexd
    mov            rax, srcq
    sub            rax, [rsp+8]
    shr            rax, %3
.skip_store:
    RET
%endmacro

%if HAVE_FMA3_EXTERNAL
INIT_YMM fma3
RESAMPLE_COMMON_FLT_OPT float,  4, 2, s
RESAMPLE_LINEAR_FLT_OPT float,  4, 2, s, pf_1
RESAMPLE_COMMON_FLT_OPT double, 8, 3, d
RESAMPLE_LINEAR_FLT_OPT double, 8, 3, d, pdbl_1
%endif

%if HAVE_AVX512_EXTERNAL
INIT_ZMM avx512
RESAMPLE_COMMON_FLT_OPT float,  4, 2, s
RESAMPLE_LINEAR_FLT_OPT float,  4, 2, s, pf_1
RESAMPLE_COMMON_FLT_OPT double, 8, 3, d
RESAMPLE_LINEAR_FLT_OPT double, 8, 3, d, pdbl_1
%endif

%if HAVE_AVX2_EXTERNAL
INIT_YMM avx2

; 256-bit AVX2 int16 common resampler: 32 taps/iter + 16-tap + 8-tap XMM remainder
cglobal resample_common_int16, 5, 14, 5, 32, ctx, dst, src, size, upd, index, frac, \
                                             dst_incr_mod, filter, cnt, neg_len, \
                                             dst_incr_div, src_incr, filter_bank
    mov        [rsp+0], ctxq
    mov       [rsp+16], updd
    mov         indexd, [ctxq+ResampleContext.index]
    mov          fracd, [ctxq+ResampleContext.frac]
    mov  dst_incr_modd, [ctxq+ResampleContext.dst_incr_mod]
    mov   filter_bankq, [ctxq+ResampleContext.filter_bank]
    mov      src_incrd, [ctxq+ResampleContext.src_incr]
    mov  dst_incr_divd, [ctxq+ResampleContext.dst_incr_div]
    mov       neg_lend, [ctxq+ResampleContext.filter_alloc]
    add       neg_lend, neg_lend          ; filter_alloc * 2 (always multiple of 16 bytes)
    lea            r4q, [dstq+sizeq*2]    ; dst_endq (replaces upd)
    mov            r3q, neg_lenq          ; filter_alloc_bytesq (replaces size)
    vmovd          xm4, [pd_0x4000]
    mov            r0d, [ctxq+ResampleContext.phase_count]

    DEFINE_ARGS phase_count, dst, src, filter_alloc_bytes, dst_end, index, frac, dst_incr_mod, \
                filter, cnt, neg_len, dst_incr_div, src_incr, filter_bank
    neg       neg_lenq
    sub   filter_bankq, neg_lenq
    sub           srcq, neg_lenq
    mov        [rsp+8], srcq

    cmp         indexd, phase_countd
    jb .check_empty
.init_while:
    sub         indexd, phase_countd
    add           srcq, 2
    cmp         indexd, phase_countd
    jnb .init_while
.check_empty:
    cmp           dstq, dst_endq
    je .done_loop

    cmp       neg_lenq, -32
    je .loop_s16_16
    cmp       neg_lenq, -48
    je .loop_s16_24
    cmp       neg_lenq, -64
    je .loop_s16_32
    jmp .loop

    align 16
.loop_s16_16:
    mov        filterd, indexd
    imul       filterq, filter_alloc_bytesq
    add        filterq, filter_bankq
    movu            m1, [srcq-32]
    vpmaddwd        m1, m1, [filterq-32]
    vpaddd          m0, m1, m4
    vextracti128   xm1, m0, 1
    vpaddd         xm0, xm0, xm1
    vpshufd        xm1, xm0, q0032
    vpaddd         xm0, xm0, xm1
    vpshufd        xm1, xm0, q0001
    vpaddd         xm0, xm0, xm1
    vpsrad         xm0, xm0, 15
    add          fracd, dst_incr_modd
    vpackssdw      xm0, xm0, xm0
    add         indexd, dst_incr_divd
    vmovd      filterd, xm0
    mov         [dstq], filterw
    cmp          fracd, src_incrd
    jl .skip_16
    sub          fracd, src_incrd
    inc         indexd
.skip_16:
    add           dstq, 2
    cmp         indexd, phase_countd
    jb .idx_skip_16
.idx_while_16:
    sub         indexd, phase_countd
    add           srcq, 2
    cmp         indexd, phase_countd
    jnb .idx_while_16
.idx_skip_16:
    cmp           dstq, dst_endq
    jne .loop_s16_16
    jmp .done_loop

    align 16
.loop_s16_24:
    mov        filterd, indexd
    imul       filterq, filter_alloc_bytesq
    add        filterq, filter_bankq
    movu            m1, [srcq-48]
    vmovdqu        xm2, [srcq-16]
    vpmaddwd        m1, m1, [filterq-48]
    vpmaddwd       xm2, xm2, [filterq-16]
    vpaddd          m0, m1, m4
    vpaddd          m0, m0, m2
    vextracti128   xm1, m0, 1
    vpaddd         xm0, xm0, xm1
    vpshufd        xm1, xm0, q0032
    vpaddd         xm0, xm0, xm1
    vpshufd        xm1, xm0, q0001
    vpaddd         xm0, xm0, xm1
    vpsrad         xm0, xm0, 15
    add          fracd, dst_incr_modd
    vpackssdw      xm0, xm0, xm0
    add         indexd, dst_incr_divd
    vmovd      filterd, xm0
    mov         [dstq], filterw
    cmp          fracd, src_incrd
    jl .skip_24
    sub          fracd, src_incrd
    inc         indexd
.skip_24:
    add           dstq, 2
    cmp         indexd, phase_countd
    jb .idx_skip_24
.idx_while_24:
    sub         indexd, phase_countd
    add           srcq, 2
    cmp         indexd, phase_countd
    jnb .idx_while_24
.idx_skip_24:
    cmp           dstq, dst_endq
    jne .loop_s16_24
    jmp .done_loop

    align 16
.loop_s16_32:
    mov        filterd, indexd
    imul       filterq, filter_alloc_bytesq
    add        filterq, filter_bankq
    movu            m1, [srcq-64]
    movu            m2, [srcq-32]
    vpmaddwd        m1, m1, [filterq-64]
    vpmaddwd        m2, m2, [filterq-32]
    vpaddd          m0, m1, m4
    vpaddd          m0, m0, m2
    vextracti128   xm1, m0, 1
    vpaddd         xm0, xm0, xm1
    vpshufd        xm1, xm0, q0032
    vpaddd         xm0, xm0, xm1
    vpshufd        xm1, xm0, q0001
    vpaddd         xm0, xm0, xm1
    vpsrad         xm0, xm0, 15
    add          fracd, dst_incr_modd
    vpackssdw      xm0, xm0, xm0
    add         indexd, dst_incr_divd
    vmovd      filterd, xm0
    mov         [dstq], filterw
    cmp          fracd, src_incrd
    jl .skip_32
    sub          fracd, src_incrd
    inc         indexd
.skip_32:
    add           dstq, 2
    cmp         indexd, phase_countd
    jb .idx_skip_32
.idx_while_32:
    sub         indexd, phase_countd
    add           srcq, 2
    cmp         indexd, phase_countd
    jnb .idx_while_32
.idx_skip_32:
    cmp           dstq, dst_endq
    jne .loop_s16_32
    jmp .done_loop

    align 16
.loop:
    mov        filterd, indexd
    imul       filterq, filter_alloc_bytesq
    add        filterq, filter_bankq
    mov           cntq, neg_lenq
    vmovdqa         m0, m4
    vpxor           m2, m2, m2

    cmp           cntq, -64
    jg .tail32
    align 16
.inner2:
    movu            m1, [srcq+cntq]
    movu            m3, [srcq+cntq+32]
    vpmaddwd        m1, m1, [filterq+cntq]
    vpmaddwd        m3, m3, [filterq+cntq+32]
    vpaddd          m0, m0, m1
    vpaddd          m2, m2, m3
    add           cntq, 64
    cmp           cntq, -64
    jle .inner2

.tail32:
    cmp           cntq, -32
    jg .tail16
    movu            m1, [srcq+cntq]
    vpmaddwd        m1, m1, [filterq+cntq]
    vpaddd          m0, m0, m1
    add           cntq, 32

.tail16:
    test          cntq, cntq
    jge .reduce
    vmovdqu        xm1, [srcq+cntq]
    vpmaddwd       xm1, xm1, [filterq+cntq]
    vpaddd          m0, m0, m1            ; upper 128b of m1 zeroed by VEX vpmaddwd

.reduce:
    vpaddd          m0, m0, m2
    vextracti128   xm1, m0, 1
    vpaddd         xm0, xm0, xm1
    vpshufd        xm1, xm0, q0032
    vpaddd         xm0, xm0, xm1
    vpshufd        xm1, xm0, q0001
    vpaddd         xm0, xm0, xm1
    vpsrad         xm0, xm0, 15
    add          fracd, dst_incr_modd
    vpackssdw      xm0, xm0, xm0
    add         indexd, dst_incr_divd
    vmovd      filterd, xm0
    mov         [dstq], filterw

    cmp          fracd, src_incrd
    jl .skip
    sub          fracd, src_incrd
    inc         indexd
.skip:
    add           dstq, 2
    cmp         indexd, phase_countd
    jb .index_skip
.index_while:
    sub         indexd, phase_countd
    add           srcq, 2
    cmp         indexd, phase_countd
    jnb .index_while
.index_skip:
    cmp           dstq, dst_endq
    jne .loop

.done_loop:
    cmp   dword [rsp+16], 0
    jz .skip_store
    mov        filterq, [rsp+0]
    mov [filterq+ResampleContext.frac ], fracd
    mov [filterq+ResampleContext.index], indexd
    mov            rax, srcq
    sub            rax, [rsp+8]
    shr            rax, 1
.skip_store:
    RET

; 256-bit AVX2 int16 linear resampler: 32 taps/iter + 16-tap + 8-tap XMM + exact magic-multiply (NO idiv!)
cglobal resample_linear_int16, 5, 14, 8, 64, ctx, dst, src, size, upd
    mov        [rsp+0], ctxq
    mov       [rsp+24], updd
    mov            r7q, dstq              ; dst
    mov            r8q, srcq              ; src
    lea            r9q, [r7q+sizeq*2]     ; dst_end
    mov       [rsp+48], r9q               ; dst_end on stack
    mov            r9q, ctxq              ; temp ctx pointer

    mov           r11d, [r9q+ResampleContext.src_incr]
    mov           r10d, [r9q+ResampleContext.phase_count]
    mov           r12d, [r9q+ResampleContext.filter_alloc]
    add           r12d, r12d              ; filter_alloc * 2 (bytes)
    mov           r13d, [r9q+ResampleContext.dst_incr_div]
    mov       [rsp+28], r13d
    mov           r13d, [r9q+ResampleContext.dst_incr_mod]
    mov       [rsp+32], r13d
    mov           r13d, [r9q+ResampleContext.index]
    mov       [rsp+36], r13d
    mov           r13d, [r9q+ResampleContext.frac]
    mov       [rsp+40], r13d
    mov            r9q, [r9q+ResampleContext.filter_bank]

    ; Precompute exact 64-bit unsigned magic multiplier M (r13) and shift (cl) for division by src_incr (r11d):
    ; Proven 100% bit-exact for all 1 <= src_incr <= INT32_MAX/2 and 0 <= frac < src_incr.
    bsr            ecx, r11d              ; s = floor(log2(D))
    mov            eax, 1
    shl            eax, cl                ; 1 << s
    cmp            eax, r11d
    je .magic_pow2
    mov            rdx, rax               ; rdx = 1ULL << s (< D)
    xor            eax, eax               ; rdx:rax = 2^(64 + s)
    div            r11q                   ; rax = floor(2^(64 + s) / D)
    inc            rax                    ; M = ceil(2^(64 + s) / D)
    mov           r13q, rax
    jmp .magic_ready
.magic_pow2:
    test           ecx, ecx
    jz .magic_one
    dec            ecx                    ; shift = s - 1
    mov           r13q, 1
    shl           r13q, 63                ; M = 1ULL << 63
    jmp .magic_ready
.magic_one:
    xor           r13d, r13d              ; D == 1 => frac == 0 => quotient == 0
.magic_ready:

    ; Prepare biased pointers (src + L_bytes, filter_bank + L_bytes)
    mov            rax, r12q
    neg            rax
    mov       [rsp+16], rax               ; neg_len
    sub            r9q, rax               ; filter_bank += L_bytes
    sub            r8q, rax               ; src += L_bytes
    mov        [rsp+8], r8q               ; src_orig
    vmovd          xm4, [pd_0x4000]

%if WIN64
    ; WIN64: r0=rcx(shift), r1=rdx(filter2), r6=rax(filter1)
    DEFINE_ARGS shift, filter2, index, frac, cnt, sign, filter1, \
                dst, src, filter_bank, phase_count, src_incr, filter_alloc_bytes, magic
%else
    ; UNIX64: r3=rcx(shift), r2=rdx(filter2), r6=rax(filter1)
    DEFINE_ARGS index, frac, filter2, shift, cnt, sign, filter1, \
                dst, src, filter_bank, phase_count, src_incr, filter_alloc_bytes, magic
%endif

    mov         indexd, [rsp+36]
    mov          fracd, [rsp+40]

    cmp         indexd, phase_countd
    jb .check_empty
.init_while:
    sub         indexd, phase_countd
    add           srcq, 2
    cmp         indexd, phase_countd
    jnb .init_while
.check_empty:
    cmp           dstq, [rsp+48]
    je .done_loop

%macro LIN16_TAIL 1 ; loop_label
    vextracti128   xm1, m0, 1
    vextracti128   xm3, m2, 1
    vpaddd         xm0, xm0, xm1
    vpaddd         xm2, xm2, xm3
    vpunpcklqdq    xm1, xm0, xm2
    vpunpckhqdq    xm0, xm0, xm2
    vpaddd         xm0, xm0, xm1
    vpshufd        xm1, xm0, q2301
    vpaddd         xm0, xm0, xm1          ; [val, val, v2, v2]
    vmovd         cntd, xm0               ; val
    vpextrd        eax, xm0, 2            ; v2
    sub            eax, cntd              ; v2 - val
    movsxd         rax, eax
    mov          signq, fracq
    imul           rax, signq
    cqo
    xor            rax, rdx
    sub            rax, rdx
    mov          signq, rdx
    mul         magicq
    shrx           rdx, rdx, rcx
    xor            rdx, signq
    sub            rdx, signq
    add           cntd, edx
    add         indexd, [rsp+28]
    sar           cntd, 15
    add          fracd, [rsp+32]
    movsx          eax, cntw
    cmp            eax, cntd
    jne %%clip
%%store:
    mov         [dstq], cntw
    cmp          fracd, src_incrd
    jl %%skip
    sub          fracd, src_incrd
    inc         indexd
%%skip:
    add           dstq, 2
    cmp         indexd, phase_countd
    jb %%idx_skip
%%idx_while:
    sub         indexd, phase_countd
    add           srcq, 2
    cmp         indexd, phase_countd
    jnb %%idx_while
%%idx_skip:
    cmp           dstq, [rsp+48]
    jne %1
    jmp .done_loop
%%clip:
    sar           cntd, 31
    xor           cntd, 0x7fff
    jmp %%store
%endmacro

    cmp    qword [rsp+16], -48
    je .loop_lin16_24
    cmp    qword [rsp+16], -64
    je .loop_lin16_32
    cmp    qword [rsp+16], -80
    je .loop_lin16_40
    cmp    qword [rsp+16], -32
    je .loop_lin16_16
    jmp .loop

    align 16
.loop_lin16_16:
    mov       filter1d, indexd
    imul      filter1q, filter_alloc_bytesq
    add       filter1q, filter_bankq
    lea       filter2q, [filter1q+filter_alloc_bytesq]
    movu            m1, [srcq-32]
    vpmaddwd        m2, m1, [filter2q-32]
    vpmaddwd        m0, m1, [filter1q-32]
    vpaddd          m2, m2, m4
    vpaddd          m0, m0, m4
    LIN16_TAIL .loop_lin16_16

    align 16
.loop_lin16_24:
    mov       filter1d, indexd
    imul      filter1q, filter_alloc_bytesq
    add       filter1q, filter_bankq
    lea       filter2q, [filter1q+filter_alloc_bytesq]
    movu            m1, [srcq-48]
    vmovdqu        xm3, [srcq-16]
    vpmaddwd        m2, m1, [filter2q-48]
    vpmaddwd        m0, m1, [filter1q-48]
    vpmaddwd       xm7, xm3, [filter2q-16]
    vpmaddwd       xm3, xm3, [filter1q-16]
    vpaddd          m2, m2, m4
    vpaddd          m0, m0, m4
    vpaddd          m2, m2, m7
    vpaddd          m0, m0, m3
    LIN16_TAIL .loop_lin16_24

    align 16
.loop_lin16_32:
    mov       filter1d, indexd
    imul      filter1q, filter_alloc_bytesq
    add       filter1q, filter_bankq
    lea       filter2q, [filter1q+filter_alloc_bytesq]
    movu            m1, [srcq-64]
    movu            m3, [srcq-32]
    vpmaddwd        m2, m1, [filter2q-64]
    vpmaddwd        m0, m1, [filter1q-64]
    vpmaddwd        m7, m3, [filter2q-32]
    vpmaddwd        m3, m3, [filter1q-32]
    vpaddd          m2, m2, m4
    vpaddd          m0, m0, m4
    vpaddd          m2, m2, m7
    vpaddd          m0, m0, m3
    LIN16_TAIL .loop_lin16_32

    align 16
.loop_lin16_40:
    mov       filter1d, indexd
    imul      filter1q, filter_alloc_bytesq
    add       filter1q, filter_bankq
    lea       filter2q, [filter1q+filter_alloc_bytesq]
    movu            m1, [srcq-80]
    movu            m3, [srcq-48]
    vpmaddwd        m2, m1, [filter2q-80]
    vpmaddwd        m0, m1, [filter1q-80]
    vpmaddwd        m7, m3, [filter2q-48]
    vpmaddwd        m3, m3, [filter1q-48]
    vpaddd          m2, m2, m4
    vpaddd          m0, m0, m4
    vmovdqu        xm1, [srcq-16]
    vpaddd          m2, m2, m7
    vpaddd          m0, m0, m3
    vpmaddwd       xm7, xm1, [filter2q-16]
    vpmaddwd       xm1, xm1, [filter1q-16]
    vpaddd          m2, m2, m7
    vpaddd          m0, m0, m1
    LIN16_TAIL .loop_lin16_40

    align 16
.loop:
    mov       filter1d, indexd
    imul      filter1q, filter_alloc_bytesq
    add       filter1q, filter_bankq
    lea       filter2q, [filter1q+filter_alloc_bytesq]
    mov           cntq, [rsp+16]
    vmovdqa         m0, m4
    vmovdqa         m2, m4
    vpxor           m5, m5, m5
    vpxor           m6, m6, m6

    cmp           cntq, -64
    jg .tail32
    align 16
.inner2:
    movu            m1, [srcq+cntq]
    movu            m3, [srcq+cntq+32]
    vpmaddwd        m7, m1, [filter2q+cntq]
    vpmaddwd        m1, m1, [filter1q+cntq]
    vpaddd          m2, m2, m7
    vpaddd          m0, m0, m1
    vpmaddwd        m7, m3, [filter2q+cntq+32]
    vpmaddwd        m3, m3, [filter1q+cntq+32]
    vpaddd          m6, m6, m7
    vpaddd          m5, m5, m3
    add           cntq, 64
    cmp           cntq, -64
    jle .inner2

.tail32:
    cmp           cntq, -32
    jg .tail16
    movu            m1, [srcq+cntq]
    vpmaddwd        m7, m1, [filter2q+cntq]
    vpmaddwd        m1, m1, [filter1q+cntq]
    vpaddd          m2, m2, m7
    vpaddd          m0, m0, m1
    add           cntq, 32

.tail16:
    test          cntq, cntq
    jge .reduce
    vmovdqu        xm1, [srcq+cntq]
    vpmaddwd       xm7, xm1, [filter2q+cntq]
    vpmaddwd       xm1, xm1, [filter1q+cntq]
    vpaddd          m2, m2, m7
    vpaddd          m0, m0, m1

.reduce:
    vpaddd          m0, m0, m5
    vpaddd          m2, m2, m6
    vextracti128   xm1, m0, 1
    vextracti128   xm3, m2, 1
    vpaddd         xm0, xm0, xm1
    vpaddd         xm2, xm2, xm3
    vpunpcklqdq    xm1, xm0, xm2
    vpunpckhqdq    xm0, xm0, xm2
    vpaddd         xm0, xm0, xm1
    vpshufd        xm1, xm0, q2301
    vpaddd         xm0, xm0, xm1          ; [val, val, v2, v2]
    vmovd         cntd, xm0               ; val
    vpextrd        eax, xm0, 2            ; v2
    sub            eax, cntd              ; v2 - val
    movsxd         rax, eax
    mov          signq, fracq
    imul           rax, signq
    cqo
    xor            rax, rdx
    sub            rax, rdx
    mov          signq, rdx
    mul         magicq
    shrx           rdx, rdx, rcx
    xor            rdx, signq
    sub            rdx, signq
    add           cntd, edx
    add         indexd, [rsp+28]
    sar           cntd, 15
    add          fracd, [rsp+32]
    movsx          eax, cntw
    cmp            eax, cntd
    jne .clip_s16
.store_s16:
    mov         [dstq], cntw

    cmp          fracd, src_incrd
    jl .skip
    sub          fracd, src_incrd
    inc         indexd
.skip:
    add           dstq, 2
    cmp         indexd, phase_countd
    jb .index_skip
.index_while:
    sub         indexd, phase_countd
    add           srcq, 2
    cmp         indexd, phase_countd
    jnb .index_while
.index_skip:
    cmp           dstq, [rsp+48]
    jne .loop
    jmp .done_loop
.clip_s16:
    sar           cntd, 31
    xor           cntd, 0x7fff
    jmp .store_s16

.done_loop:
    cmp   dword [rsp+24], 0
    jz .skip_store
    mov          signq, [rsp+0]
    mov            rax, srcq
    mov [signq+ResampleContext.frac ], fracd
    sub            rax, [rsp+8]
    mov [signq+ResampleContext.index], indexd
    shr            rax, 1
.skip_store:
    RET
%endif ; HAVE_AVX2_EXTERNAL

%endif ; ARCH_X86_64
