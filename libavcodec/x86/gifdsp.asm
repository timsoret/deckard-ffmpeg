;******************************************************************************
;* GIF decoder x86-64 AVX2 / AVX-512 ICL SIMD optimizations
;* Copyright (c) 2026 Deckard Player / Tim Soret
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

pw_fffe:     times 16 dw 0xfffe
pb_0f:       times 32 db 0x0f
pd_alpha_ff: times 8  dd 0xff000000

; 12-bit byte-aligned fast path (8 codes per 128-bit lane from 12 input bytes)
shuf_12_b0:
    db 0,1, 1,2, 3,4, 4,5, 6,7, 7,8, 9,10, 10,11
    db 0,1, 1,2, 3,4, 4,5, 6,7, 7,8, 9,10, 10,11
mul_12_b0:
    times 8 dw 16, 1

; RGB24 -> BGRA32 shuffle (4 RGB pixels = 12 bytes -> 16 BGRA bytes per 128-bit lane)
shuf_rgb24_bgra:
    db 2,1,0,-1, 5,4,3,-1, 8,7,6,-1, 11,10,9,-1
    db 2,1,0,-1, 5,4,3,-1, 8,7,6,-1, 11,10,9,-1

; RGB24 -> planar B, G, R bytes (4 pixels per lane -> 4B B, 4B G, 4B R, 4B pad)
shuf_rgb24_bgr_planar:
    db 2,5,8,11, 1,4,7,10, 0,3,6,9, -1,-1,-1,-1
    db 2,5,8,11, 1,4,7,10, 0,3,6,9, -1,-1,-1,-1

; Masks for 9, 10, 11, 12-bit codes
unpack_mask_tbl:
    dd 0x1ff, 0x3ff, 0x7ff, 0xfff

ALIGN 64
lzw_byte_shift_mul:
    dq (1 << 0), (1 << 8), (1 << 16), (1 << 24), (1 << 32), (1 << 40), (1 << 48), (1 << 56)

; Universal LZW unpack shuffle table: 4 widths (9..12) x 8 bit_offs (0..7) x 32 bytes
; Each entry maps 8 codes (as 8 x 32-bit dwords) from a 16-byte vbroadcasti128 load.
ALIGN 32
unpack_shuf_tbl:
    db 0, 1, 2, -1, 1, 2, 3, -1, 2, 3, 4, -1, 3, 4, 5, -1
    db 4, 5, 6, -1, 5, 6, 7, -1, 6, 7, 8, -1, 7, 8, 9, -1
    db 0, 1, 2, -1, 1, 2, 3, -1, 2, 3, 4, -1, 3, 4, 5, -1
    db 4, 5, 6, -1, 5, 6, 7, -1, 6, 7, 8, -1, 8, 9, 10, -1
    db 0, 1, 2, -1, 1, 2, 3, -1, 2, 3, 4, -1, 3, 4, 5, -1
    db 4, 5, 6, -1, 5, 6, 7, -1, 7, 8, 9, -1, 8, 9, 10, -1
    db 0, 1, 2, -1, 1, 2, 3, -1, 2, 3, 4, -1, 3, 4, 5, -1
    db 4, 5, 6, -1, 6, 7, 8, -1, 7, 8, 9, -1, 8, 9, 10, -1
    db 0, 1, 2, -1, 1, 2, 3, -1, 2, 3, 4, -1, 3, 4, 5, -1
    db 5, 6, 7, -1, 6, 7, 8, -1, 7, 8, 9, -1, 8, 9, 10, -1
    db 0, 1, 2, -1, 1, 2, 3, -1, 2, 3, 4, -1, 4, 5, 6, -1
    db 5, 6, 7, -1, 6, 7, 8, -1, 7, 8, 9, -1, 8, 9, 10, -1
    db 0, 1, 2, -1, 1, 2, 3, -1, 3, 4, 5, -1, 4, 5, 6, -1
    db 5, 6, 7, -1, 6, 7, 8, -1, 7, 8, 9, -1, 8, 9, 10, -1
    db 0, 1, 2, -1, 2, 3, 4, -1, 3, 4, 5, -1, 4, 5, 6, -1
    db 5, 6, 7, -1, 6, 7, 8, -1, 7, 8, 9, -1, 8, 9, 10, -1
    db 0, 1, 2, -1, 1, 2, 3, -1, 2, 3, 4, -1, 3, 4, 5, -1
    db 5, 6, 7, -1, 6, 7, 8, -1, 7, 8, 9, -1, 8, 9, 10, -1
    db 0, 1, 2, -1, 1, 2, 3, -1, 2, 3, 4, -1, 3, 4, 5, -1
    db 5, 6, 7, -1, 6, 7, 8, -1, 7, 8, 9, -1, 8, 9, 10, -1
    db 0, 1, 2, -1, 1, 2, 3, -1, 2, 3, 4, -1, 4, 5, 6, -1
    db 5, 6, 7, -1, 6, 7, 8, -1, 7, 8, 9, -1, 9, 10, 11, -1
    db 0, 1, 2, -1, 1, 2, 3, -1, 2, 3, 4, -1, 4, 5, 6, -1
    db 5, 6, 7, -1, 6, 7, 8, -1, 7, 8, 9, -1, 9, 10, 11, -1
    db 0, 1, 2, -1, 1, 2, 3, -1, 3, 4, 5, -1, 4, 5, 6, -1
    db 5, 6, 7, -1, 6, 7, 8, -1, 8, 9, 10, -1, 9, 10, 11, -1
    db 0, 1, 2, -1, 1, 2, 3, -1, 3, 4, 5, -1, 4, 5, 6, -1
    db 5, 6, 7, -1, 6, 7, 8, -1, 8, 9, 10, -1, 9, 10, 11, -1
    db 0, 1, 2, -1, 2, 3, 4, -1, 3, 4, 5, -1, 4, 5, 6, -1
    db 5, 6, 7, -1, 7, 8, 9, -1, 8, 9, 10, -1, 9, 10, 11, -1
    db 0, 1, 2, -1, 2, 3, 4, -1, 3, 4, 5, -1, 4, 5, 6, -1
    db 5, 6, 7, -1, 7, 8, 9, -1, 8, 9, 10, -1, 9, 10, 11, -1
    db 0, 1, 2, -1, 1, 2, 3, -1, 2, 3, 4, -1, 4, 5, 6, -1
    db 5, 6, 7, -1, 6, 7, 8, -1, 8, 9, 10, -1, 9, 10, 11, -1
    db 0, 1, 2, -1, 1, 2, 3, -1, 2, 3, 4, -1, 4, 5, 6, -1
    db 5, 6, 7, -1, 7, 8, 9, -1, 8, 9, 10, -1, 9, 10, 11, -1
    db 0, 1, 2, -1, 1, 2, 3, -1, 3, 4, 5, -1, 4, 5, 6, -1
    db 5, 6, 7, -1, 7, 8, 9, -1, 8, 9, 10, -1, 9, 10, 11, -1
    db 0, 1, 2, -1, 1, 2, 3, -1, 3, 4, 5, -1, 4, 5, 6, -1
    db 5, 6, 7, -1, 7, 8, 9, -1, 8, 9, 10, -1, 10, 11, 12, -1
    db 0, 1, 2, -1, 1, 2, 3, -1, 3, 4, 5, -1, 4, 5, 6, -1
    db 6, 7, 8, -1, 7, 8, 9, -1, 8, 9, 10, -1, 10, 11, 12, -1
    db 0, 1, 2, -1, 2, 3, 4, -1, 3, 4, 5, -1, 4, 5, 6, -1
    db 6, 7, 8, -1, 7, 8, 9, -1, 8, 9, 10, -1, 10, 11, 12, -1
    db 0, 1, 2, -1, 2, 3, 4, -1, 3, 4, 5, -1, 4, 5, 6, -1
    db 6, 7, 8, -1, 7, 8, 9, -1, 9, 10, 11, -1, 10, 11, 12, -1
    db 0, 1, 2, -1, 2, 3, 4, -1, 3, 4, 5, -1, 5, 6, 7, -1
    db 6, 7, 8, -1, 7, 8, 9, -1, 9, 10, 11, -1, 10, 11, 12, -1
    db 0, 1, 2, -1, 1, 2, 3, -1, 3, 4, 5, -1, 4, 5, 6, -1
    db 6, 7, 8, -1, 7, 8, 9, -1, 9, 10, 11, -1, 10, 11, 12, -1
    db 0, 1, 2, -1, 1, 2, 3, -1, 3, 4, 5, -1, 4, 5, 6, -1
    db 6, 7, 8, -1, 7, 8, 9, -1, 9, 10, 11, -1, 10, 11, 12, -1
    db 0, 1, 2, -1, 1, 2, 3, -1, 3, 4, 5, -1, 4, 5, 6, -1
    db 6, 7, 8, -1, 7, 8, 9, -1, 9, 10, 11, -1, 10, 11, 12, -1
    db 0, 1, 2, -1, 1, 2, 3, -1, 3, 4, 5, -1, 4, 5, 6, -1
    db 6, 7, 8, -1, 7, 8, 9, -1, 9, 10, 11, -1, 10, 11, 12, -1
    db 0, 1, 2, -1, 2, 3, 4, -1, 3, 4, 5, -1, 5, 6, 7, -1
    db 6, 7, 8, -1, 8, 9, 10, -1, 9, 10, 11, -1, 11, 12, 13, -1
    db 0, 1, 2, -1, 2, 3, 4, -1, 3, 4, 5, -1, 5, 6, 7, -1
    db 6, 7, 8, -1, 8, 9, 10, -1, 9, 10, 11, -1, 11, 12, 13, -1
    db 0, 1, 2, -1, 2, 3, 4, -1, 3, 4, 5, -1, 5, 6, 7, -1
    db 6, 7, 8, -1, 8, 9, 10, -1, 9, 10, 11, -1, 11, 12, 13, -1
    db 0, 1, 2, -1, 2, 3, 4, -1, 3, 4, 5, -1, 5, 6, 7, -1
    db 6, 7, 8, -1, 8, 9, 10, -1, 9, 10, 11, -1, 11, 12, 13, -1

; Universal LZW unpack shift table: 4 widths (9..12) x 8 bit_offs (0..7) x 8 dwords
ALIGN 32
unpack_shift_tbl:
    dd 0, 1, 2, 3, 4, 5, 6, 7
    dd 1, 2, 3, 4, 5, 6, 7, 0
    dd 2, 3, 4, 5, 6, 7, 0, 1
    dd 3, 4, 5, 6, 7, 0, 1, 2
    dd 4, 5, 6, 7, 0, 1, 2, 3
    dd 5, 6, 7, 0, 1, 2, 3, 4
    dd 6, 7, 0, 1, 2, 3, 4, 5
    dd 7, 0, 1, 2, 3, 4, 5, 6
    dd 0, 2, 4, 6, 0, 2, 4, 6
    dd 1, 3, 5, 7, 1, 3, 5, 7
    dd 2, 4, 6, 0, 2, 4, 6, 0
    dd 3, 5, 7, 1, 3, 5, 7, 1
    dd 4, 6, 0, 2, 4, 6, 0, 2
    dd 5, 7, 1, 3, 5, 7, 1, 3
    dd 6, 0, 2, 4, 6, 0, 2, 4
    dd 7, 1, 3, 5, 7, 1, 3, 5
    dd 0, 3, 6, 1, 4, 7, 2, 5
    dd 1, 4, 7, 2, 5, 0, 3, 6
    dd 2, 5, 0, 3, 6, 1, 4, 7
    dd 3, 6, 1, 4, 7, 2, 5, 0
    dd 4, 7, 2, 5, 0, 3, 6, 1
    dd 5, 0, 3, 6, 1, 4, 7, 2
    dd 6, 1, 4, 7, 2, 5, 0, 3
    dd 7, 2, 5, 0, 3, 6, 1, 4
    dd 0, 4, 0, 4, 0, 4, 0, 4
    dd 1, 5, 1, 5, 1, 5, 1, 5
    dd 2, 6, 2, 6, 2, 6, 2, 6
    dd 3, 7, 3, 7, 3, 7, 3, 7
    dd 4, 0, 4, 0, 4, 0, 4, 0
    dd 5, 1, 5, 1, 5, 1, 5, 1
    dd 6, 2, 6, 2, 6, 2, 6, 2
    dd 7, 3, 7, 3, 7, 3, 7, 3

SECTION .text

%if HAVE_AVX2_EXTERNAL

;==============================================================================
; int ff_gif_unpack_lzw_codes_avx2(const uint8_t *src, int bitpos,
;                                  int code_bits, uint16_t *dst,
;                                  int count, int clear_code)
;==============================================================================
INIT_YMM avx2
cglobal gif_unpack_lzw_codes, 6, 10, 9, src, bitpos, bits, dst, cnt, clear, t0, t1, t2, done
    mov            t0d, bitposd
    shr            t0d, 3
    add            srcq, t0q
    and            bitposd, 7
    xor            doned, doned

    cmp            cntd, 16
    jl             .tail_setup

    vmovd          xm4, cleard
    vpbroadcastw   m4, xm4
    mova           m5, [pw_fffe]

    cmp            bitsd, 12
    jne            .univ_setup
    test           bitposd, bitposd
    jnz            .univ_setup

    ; Fast Path A: 12-bit byte-aligned (16 codes / 24 bytes in 3 vector ops)
    mova           m6, [shuf_12_b0]
    mova           m7, [mul_12_b0]
.loop12:
    movu           xm0, [srcq]
    vinserti128    m0, m0, [srcq + 12], 1
    pshufb         m0, m0, m6
    pmullw         m0, m0, m7
    psrlw          m0, m0, 4
    pand           m1, m0, m5
    pcmpeqw        m1, m1, m4
    pmovmskb       t0d, m1
    test           t0d, t0d
    jnz            .found_ctrl_vec
    movu           [dstq], m0
    add            srcq, 24
    add            dstq, 32
    add            doned, 16
    sub            cntd, 16
    cmp            cntd, 16
    jge            .loop12
    jmp            .tail_setup

    ; Fast Path B: Universal arbitrary (bits in 9..12, bit_off in 0..7)
    ; Loop-invariant bit_off because 8 * bits is always an exact integer byte count!
.univ_setup:
    mov            t1d, bitsd
    sub            t1d, 9
    movsxd         t1q, t1d
    lea            t2q, [unpack_mask_tbl]
    vpbroadcastd   m8, [t2q + t1q*4]
    mov            t0d, t1d
    shl            t0d, 3
    or             t0d, bitposd
    shl            t0q, 5
    lea            t2q, [unpack_shuf_tbl]
    mova           m6, [t2q + t0q]
    lea            t2q, [unpack_shift_tbl]
    mova           m7, [t2q + t0q]
    movsxd         bitsq, bitsd

.loop_univ:
    vbroadcasti128 m0, [srcq]
    vbroadcasti128 m1, [srcq + bitsq]
    pshufb         m0, m0, m6
    pshufb         m1, m1, m6
    vpsrlvd        m0, m0, m7
    vpsrlvd        m1, m1, m7
    pand           m0, m0, m8
    pand           m1, m1, m8
    packusdw       m0, m0, m1
    vpermq         m0, m0, q3120
    pand           m2, m0, m5
    pcmpeqw        m2, m2, m4
    pmovmskb       t0d, m2
    test           t0d, t0d
    jnz            .found_ctrl_vec
    movu           [dstq], m0
    lea            srcq, [srcq + 2*bitsq]
    add            dstq, 32
    add            doned, 16
    sub            cntd, 16
    cmp            cntd, 16
    jge            .loop_univ
    jmp            .tail_setup

.found_ctrl_vec:
    ; cntd >= 16 here, so [dstq] has >= 32 bytes allocated; store & return exact lane
    movu           [dstq], m0
    bsf            t0d, t0d
    shr            t0d, 1
    add            doned, t0d
    mov            eax, doned
    RET

.tail_setup:
    test           cntd, cntd
    jle            .done
    mov            t1d, bitsd
    sub            t1d, 9
    movsxd         t1q, t1d
    lea            t2q, [unpack_mask_tbl]
    mov            t1d, [t2q + t1q*4]
.tail_loop:
    mov            t0d, bitposd
    shr            t0d, 3
    movq           xm0, [srcq + t0q]
    mov            t0d, bitposd
    and            t0d, 7
    vmovd          xm1, t0d
    vpsrlq         xm0, xm0, xm1
    vmovd          t0d, xm0
    and            t0d, t1d
    mov            t2d, t0d
    and            t2d, ~1
    cmp            t2d, cleard
    je             .done
    mov            [dstq], t0w
    add            dstq, 2
    add            bitposd, bitsd
    inc            doned
    dec            cntd
    jnz            .tail_loop

.done:
    mov            eax, doned
    RET

; Helper macro: exact non-overlapping forward copy of %3 >= 8 bytes from %2 to %1
; Clobbers %4, %5, m0, m1
%macro GIF_LZW_COPY_GE8 5 ; %1=dst, %2=src, %3=len, %4=tmp1, %5=tmp2
    cmp            %3, 16
    ja             %%gt16
    mov            %4, [%2]
    mov            %5, [%2 + %3 - 8]
    mov            [%1], %4
    mov            [%1 + %3 - 8], %5
    jmp            %%done
%%gt16:
    cmp            %3, 32
    ja             %%gt32
    vmovdqu        xm0, [%2]
    vmovdqu        xm1, [%2 + %3 - 16]
    vmovdqu        [%1], xm0
    vmovdqu        [%1 + %3 - 16], xm1
    jmp            %%done
%%gt32:
    xor            %4, %4
    lea            %5, [%3 - 32]
%%loop32:
    vmovdqu        m0, [%2 + %4]
    vmovdqu        [%1 + %4], m0
    add            %4, 32
    cmp            %4, %5
    jb             %%loop32
    vmovdqu        m0, [%2 + %5]
    vmovdqu        [%1 + %5], m0
%%done:
%endmacro

;==============================================================================
; int ff_gif_lzw_decode_rw_avx2(uint64_t *dict, const uint16_t *codes, int n,
;                               GifLzwRwCtx *ctx)
; Active-dictionary (slot < 4096) batch LZW decoder with zero-spill fast loop,
; live prev_len tracking, and seamless re-entry after long strings / KwKwK.
;==============================================================================
INIT_YMM avx2
cglobal gif_lzw_decode_rw, 4, 15, 2, dict, codes, cend, ctx, dst, slot, prev, fend, plen, one, tbl, code, e, len, codes0
    test           cendd, cendd
    jle            .ret0
    mov            dstq,  [ctxq + 8]
    cmp            dstq,  [ctxq + 16]
    jae            .ret0

    mov            codes0q, codesq
    movsxd         cendq, cendd
    lea            cendq, [codesq + cendq*2]
    movsxd         slotq, dword [ctxq + 40]
    mov            prevq, [ctxq + 32]
    mov            plenq, prevq
    shr            plenq, 56                 ; short len (1..7)
    mov            codeq, prevq
    shr            codeq, 8
    and            codeq, 0xfff              ; long len (8..4095)
    test           prevq, prevq
    cmovs          plenq, codeq
    mov            oneq,  1
    shl            oneq,  56
    lea            tblq,  [lzw_byte_shift_mul]

.recalc_fast:
    cmp            codesq, cendq
    jae            .done
    mov            fendq, [ctxq + 16]        ; dst_lim
    sub            fendq, dstq
    jle            .done
    shr            fendq, 3                  ; max short codes guaranteed within [dst, dst_lim)
    jz             .checked_one
    lea            fendq, [codesq + fendq*2]
    cmp            fendq, cendq
    cmova          fendq, cendq

ALIGN 16
.fast_loop:
    movzx          coded, word [codesq]
    cmp            coded, slotd
    jae            .kwkwk_or_bad
    mov            eq,    [dictq + codeq*8]
    test           eq,    eq
    js             .long_str
    mov            [dstq], eq
    mov            lenq,  eq
    shr            lenq,  56
    cmp            plend, 7
    jae            .insert_long_fast
    movzx          coded, eb
    imul           codeq, [tblq + plenq*8]
    add            prevq, oneq
    or             prevq, codeq
    mov            [dictq + slotq*8], prevq
    inc            slotq
    mov            prevq, eq
    mov            plenq, lenq
    add            dstq,  lenq
.fast_next:
    add            codesq, 2
    cmp            codesq, fendq
    jb             .fast_loop
    jmp            .recalc_fast

.insert_long_fast:
    mov            codeq, dstq
    sub            codeq, [ctxq + 0]         ; cur_off
    sub            codeq, plenq              ; poff = cur_off - plen
    mov            coded, coded              ; zero-extend 32-bit poff
    inc            plenq                     ; plen + 1
    shl            codeq, 20
    shl            plenq, 8
    movzx          prevd, prevb
    or             codeq, plenq
    or             codeq, prevq
    bts            codeq, 63                 ; GIF_LZW_LONG_FLAG
    mov            [dictq + slotq*8], codeq
    inc            slotq
    mov            prevq, eq
    mov            plenq, lenq
    add            dstq,  lenq
    jmp            .fast_next

; Checked single-code decode when 0 < dst_lim - dst < 8
.checked_one:
    movzx          coded, word [codesq]
    cmp            coded, slotd
    jae            .kwkwk_or_bad
    mov            eq,    [dictq + codeq*8]
    test           eq,    eq
    js             .long_str
    mov            lenq,  eq
    shr            lenq,  56
    lea            codeq, [dstq + lenq]
    cmp            codeq, [ctxq + 24]        ; dst + elen > dst_end ?
    ja             .short_trunc
    lea            codeq, [dstq + 8]
    cmp            codeq, [ctxq + 24]        ; dst + 8 <= dst_end ?
    ja             .checked_short_bytes
    mov            [dstq], eq
    jmp            .checked_insert
.checked_short_bytes:
    mov            fendq, eq
    xor            codeq, codeq
.checked_byte_loop:
    mov            [dstq + codeq], fendb
    shr            fendq, 8
    inc            codeq
    cmp            codeq, lenq
    jb             .checked_byte_loop
.checked_insert:
    cmp            plend, 7
    jae            .insert_long_recalc
    movzx          coded, eb
    imul           codeq, [tblq + plenq*8]
    add            prevq, oneq
    or             prevq, codeq
    mov            [dictq + slotq*8], prevq
    inc            slotq
    mov            prevq, eq
    mov            plenq, lenq
    add            dstq,  lenq
    add            codesq, 2
    jmp            .recalc_fast

.insert_long_recalc:
    mov            codeq, dstq
    sub            codeq, [ctxq + 0]
    sub            codeq, plenq
    mov            coded, coded
    inc            plenq
    shl            codeq, 20
    shl            plenq, 8
    movzx          prevd, prevb
    or             codeq, plenq
    or             codeq, prevq
    bts            codeq, 63
    mov            [dictq + slotq*8], codeq
    inc            slotq
    mov            prevq, eq
    mov            plenq, lenq
    add            dstq,  lenq
    add            codesq, 2
    jmp            .recalc_fast

; Long string (len >= 8, bit 63 == 1 in eq)
.long_str:
    mov            lenq,  eq
    shr            lenq,  8
    and            lenq,  0xfff              ; elen (8..4095)
    mov            fendq, eq
    shr            fendq, 20
    mov            fendd, fendd              ; eoff (uint32_t)
    add            fendq, [ctxq + 0]         ; src = idx_buf + eoff
    lea            codeq, [dstq + lenq]
    cmp            codeq, [ctxq + 24]        ; dst + elen > dst_end ?
    ja             .long_str_trunc
    GIF_LZW_COPY_GE8 dstq, fendq, lenq, codeq, tblq
    lea            tblq,  [lzw_byte_shift_mul]
    jmp            .checked_insert

.long_str_trunc:
    mov            lenq,  [ctxq + 24]        ; dst_end
    sub            lenq,  dstq               ; rem = dst_end - dst
    jz             .trunc_finish
    xor            codeq, codeq
.long_trunc_loop:
    movzx          tbld,  byte [fendq + codeq]
    mov            [dstq + codeq], tblb
    inc            codeq
    cmp            codeq, lenq
    jb             .long_trunc_loop
    mov            dstq,  [ctxq + 24]
.trunc_finish:
    add            codesq, 2
    jmp            .done

.short_trunc:
    mov            lenq,  [ctxq + 24]
    sub            lenq,  dstq               ; rem
    jz             .trunc_finish
    mov            fendq, eq
    xor            codeq, codeq
.short_trunc_loop:
    mov            [dstq + codeq], fendb
    shr            fendq, 8
    inc            codeq
    cmp            codeq, lenq
    jb             .short_trunc_loop
    mov            dstq,  [ctxq + 24]
    add            codesq, 2
    jmp            .done

; c >= slot: KwKwK (c == slot) or invalid code (c > slot)
.kwkwk_or_bad:
    cmp            coded, slotd
    ja             .bad_code
    cmp            plend, 7
    jae            .kwkwk_long
    ; Short KwKwK (plen in 1..6 -> nlen in 2..7)
    movzx          coded, prevb
    imul           codeq, [tblq + plenq*8]
    mov            eq,    prevq
    add            eq,    oneq
    or             eq,    codeq
    mov            [dictq + slotq*8], eq
    inc            slotq
    lea            lenq,  [plenq + 1]
    lea            codeq, [dstq + lenq]
    cmp            codeq, [ctxq + 24]        ; dst + elen > dst_end ?
    ja             .short_trunc
    lea            codeq, [dstq + 8]
    cmp            codeq, [ctxq + 24]        ; dst + 8 <= dst_end ?
    ja             .kwkwk_short_bytes
    mov            [dstq], eq
    add            dstq,  lenq
    mov            prevq, eq
    mov            plenq, lenq
    add            codesq, 2
    jmp            .recalc_fast
.kwkwk_short_bytes:
    mov            fendq, eq
    xor            codeq, codeq
.kwkwk_sb_loop:
    mov            [dstq + codeq], fendb
    shr            fendq, 8
    inc            codeq
    cmp            codeq, lenq
    jb             .kwkwk_sb_loop
    add            dstq,  lenq
    mov            prevq, eq
    mov            plenq, lenq
    add            codesq, 2
    jmp            .recalc_fast

.kwkwk_long:
    mov            fendq, dstq
    sub            fendq, plenq              ; src = idx_buf + poff = dst - plen
    lea            codeq, [dstq + plenq + 1] ; dst + nlen
    cmp            codeq, [ctxq + 24]        ; dst + nlen > dst_end ?
    ja             .kwkwk_long_trunc
    cmp            plenq, 7
    jne            .kwkwk_long_ge8
    mov            [dstq], prevq
    mov            [dstq + 7], prevb
    jmp            .kwkwk_long_insert
.kwkwk_long_ge8:
    GIF_LZW_COPY_GE8 dstq, fendq, plenq, codeq, tblq
    lea            tblq,  [lzw_byte_shift_mul]
    mov            [dstq + plenq], prevb
.kwkwk_long_insert:
    mov            codeq, dstq
    sub            codeq, [ctxq + 0]         ; cur_off
    mov            coded, coded
    inc            plenq                     ; nlen = plen + 1
    add            dstq,  plenq
    shl            codeq, 20
    mov            lenq,  plenq
    shl            lenq,  8
    movzx          prevd, prevb
    or             codeq, lenq
    or             codeq, prevq
    bts            codeq, 63                 ; GIF_LZW_LONG_FLAG
    mov            [dictq + slotq*8], codeq
    inc            slotq
    mov            prevq, codeq
    add            codesq, 2
    jmp            .recalc_fast

.kwkwk_long_trunc:
    mov            eq,    [ctxq + 24]
    sub            eq,    dstq               ; rem = dst_end - dst
    jz             .trunc_finish
    mov            lenq,  eq
    cmp            lenq,  plenq
    cmova          lenq,  plenq              ; copy_n = min(rem, plen)
    xor            codeq, codeq
.kwkwk_lt_loop:
    movzx          tbld,  byte [fendq + codeq]
    mov            [dstq + codeq], tblb
    inc            codeq
    cmp            codeq, lenq
    jb             .kwkwk_lt_loop
    cmp            eq,    plenq
    jbe            .kwkwk_lt_end
    mov            [dstq + plenq], prevb
.kwkwk_lt_end:
    mov            dstq,  [ctxq + 24]
    add            codesq, 2
    jmp            .done

.bad_code:
    mov            dword [ctxq + 44], 1
    add            codesq, 2

.done:
    mov            [ctxq + 8],  dstq
    mov            [ctxq + 32], prevq
    mov            [ctxq + 40], slotd
    mov            rax,   codesq
    sub            rax,   codes0q
    shr            rax,   1
    RET

.ret0:
    xor            eax,   eax
    RET

;==============================================================================
; void ff_gif_expand_pal16_avx2(uint32_t *dst, const uint8_t *idx,
;                               const uint8_t *pal_planar, int width)
; Zero-gather 32 px/iter using vpshufb + store-port half-lane writes.
;==============================================================================
INIT_YMM avx2
cglobal gif_expand_pal16, 4, 6, 12, dst, idx, pal, w, t0, t1
    cmp            wd, 32
    jl             .tail_setup

    vbroadcasti128 m8,  [palq]
    vbroadcasti128 m9,  [palq + 256]
    vbroadcasti128 m10, [palq + 512]
    pcmpeqb        m11, m11, m11

.loop32:
    movu           m0, [idxq]
    pshufb         m1, m8,  m0
    pshufb         m2, m9,  m0
    pshufb         m3, m10, m0

    punpcklbw      m4, m1, m2
    punpckhbw      m5, m1, m2
    punpcklbw      m6, m3, m11
    punpckhbw      m7, m3, m11

    punpcklwd      m0, m4, m6
    punpckhwd      m1, m4, m6
    punpcklwd      m2, m5, m7
    punpckhwd      m3, m5, m7

    movu           [dstq +   0], xm0
    movu           [dstq +  16], xm1
    movu           [dstq +  32], xm2
    movu           [dstq +  48], xm3
    vextracti128   [dstq +  64], m0, 1
    vextracti128   [dstq +  80], m1, 1
    vextracti128   [dstq +  96], m2, 1
    vextracti128   [dstq + 112], m3, 1

    add            idxq, 32
    add            dstq, 128
    sub            wd, 32
    cmp            wd, 32
    jge            .loop32

.tail_setup:
    test           wd, wd
    jle            .done
.tail_loop:
    movzx          t0d, byte [idxq]
    movzx          t1d, byte [palq + t0q + 512]
    shl            t1d, 16
    or             t1d, 0xff000000
    movzx          eax, byte [palq + t0q + 256]
    shl            eax, 8
    or             t1d, eax
    movzx          eax, byte [palq + t0q]
    or             t1d, eax
    mov            [dstq], t1d
    inc            idxq
    add            dstq, 4
    dec            wd
    jnz            .tail_loop
.done:
    RET

;==============================================================================
; void ff_gif_expand_pal32_avx2(uint32_t *dst, const uint8_t *idx,
;                               const uint8_t *pal_planar, int width)
; Zero-gather 32 px/iter for <= 32-color palettes.
;==============================================================================
INIT_YMM avx2
cglobal gif_expand_pal32, 4, 6, 16, dst, idx, pal, w, t0, t1
    cmp            wd, 32
    jl             .tail_setup

    vbroadcasti128 m8,  [palq]
    vbroadcasti128 m9,  [palq + 16]
    vbroadcasti128 m10, [palq + 256]
    vbroadcasti128 m11, [palq + 272]
    vbroadcasti128 m12, [palq + 512]
    vbroadcasti128 m13, [palq + 528]
    mova           m14, [pb_0f]
    pcmpeqb        m15, m15, m15

.loop32:
    movu           m0, [idxq]
    psllw          m7, m0, 3
    pand           m0, m0, m14

    pshufb         m1, m8,  m0
    pshufb         m4, m9,  m0
    pblendvb       m1, m1, m4, m7

    pshufb         m2, m10, m0
    pshufb         m4, m11, m0
    pblendvb       m2, m2, m4, m7

    pshufb         m3, m12, m0
    pshufb         m4, m13, m0
    pblendvb       m3, m3, m4, m7

    punpcklbw      m4, m1, m2
    punpckhbw      m5, m1, m2
    punpcklbw      m6, m3, m15
    punpckhbw      m7, m3, m15

    punpcklwd      m0, m4, m6
    punpckhwd      m1, m4, m6
    punpcklwd      m2, m5, m7
    punpckhwd      m3, m5, m7

    movu           [dstq +   0], xm0
    movu           [dstq +  16], xm1
    movu           [dstq +  32], xm2
    movu           [dstq +  48], xm3
    vextracti128   [dstq +  64], m0, 1
    vextracti128   [dstq +  80], m1, 1
    vextracti128   [dstq +  96], m2, 1
    vextracti128   [dstq + 112], m3, 1

    add            idxq, 32
    add            dstq, 128
    sub            wd, 32
    cmp            wd, 32
    jge            .loop32

.tail_setup:
    test           wd, wd
    jle            .done
.tail_loop:
    movzx          t0d, byte [idxq]
    movzx          t1d, byte [palq + t0q + 512]
    shl            t1d, 16
    or             t1d, 0xff000000
    movzx          eax, byte [palq + t0q + 256]
    shl            eax, 8
    or             t1d, eax
    movzx          eax, byte [palq + t0q]
    or             t1d, eax
    mov            [dstq], t1d
    inc            idxq
    add            dstq, 4
    dec            wd
    jnz            .tail_loop
.done:
    RET

; Load 4 palette pixels into 128-bit XMM using 1 dword idx load + vmovd/vpinsrd
; Works with any GPRs (zero high-byte REX restrictions, 4th byte zero-extended by shr!)
%macro LOAD_4_PAL_XMM 5 ; %1=xm_dst, %2=idx_off, %3=ix, %4=t0, %5=t1
    mov            %3d, [idxq + %2]
    movzx          %4d, %3b
    shr            %3d, 8
    movzx          %5d, %3b
    shr            %3d, 8
    vmovd          %1,  [palq + %4q*4]
    vpinsrd        %1,  %1, [palq + %5q*4], 1
    movzx          %4d, %3b
    shr            %3d, 8
    vpinsrd        %1,  %1, [palq + %4q*4], 2
    vpinsrd        %1,  %1, [palq + %3q*4], 3
%endmacro

; Expand 8 opaque pixels from [idxq + %1] into [dstq + %2] using 128-bit XMM stores
%macro EXPAND_8_OPAQUE_XMM 5 ; %1=idx_off, %2=dst_off, %3=ix, %4=t0, %5=t1
    LOAD_4_PAL_XMM xm0, %1 + 0, %3, %4, %5
    LOAD_4_PAL_XMM xm3, %1 + 4, %3, %4, %5
    vmovdqu        [dstq + %2 +  0], xm0
    vmovdqu        [dstq + %2 + 16], xm3
%endmacro

; Branchless 8-pixel AVX2 integer blend: dst[i] = mask[i] ? src_base[i] : pal[idx[i]]
; Uses m0, m2, xm3; %4 holds 8 transparency mask bytes (0xFF=trans, 0x00=opaque)
%macro BLEND_8_YMM 7 ; %1=idx_off, %2=dst_off, %3=src_base, %4=mask_xm, %5=ix, %6=t0, %7=t1
    LOAD_4_PAL_XMM xm0, %1 + 0, %5, %6, %7
    LOAD_4_PAL_XMM xm3, %1 + 4, %5, %6, %7
    vinserti128    m0,  m0, xm3, 1
    vpmovsxbd      m2,  %4
    vpblendvb      m0,  m0, [%3 + %2], m2
    vmovdqu        [dstq + %2], m0
%endmacro

;==============================================================================
; void ff_gif_composite_trans_inplace_avx2(uint32_t *dst, const uint8_t *idx,
;                                          const uint32_t *pal,
;                                          const uint8_t *pal_planar,
;                                          int width, int trans_idx)
; 32-px transparent-skip (~2 cyc/128B) + all-opaque XMM fast path +
; popcnt <= 8 sparse bsf / popcnt > 8 AVX2 vpmovsxbd+vblendvps hybrid!
;==============================================================================
INIT_YMM avx2
cglobal gif_composite_trans_inplace, 6, 10, 6, dst, idx, pal, planar, w, trans, ix, mask, t0, t1
    cmp            wd, 32
    jl             .tail_setup

    vmovd          xm5, transd
    vpbroadcastb   m5, xm5

.loop32:
    movu           m0, [idxq]
    pcmpeqb        m1, m0, m5
    pmovmskb       maskd, m1
    cmp            maskd, -1
    je             .next32
    test           maskd, maskd
    jz             .opaque32

    ; Hybrid mixed dispatch: <= 8 opaque px -> sparse bsf (zero wasted loads!);
    ; > 8 opaque px -> AVX2 vpmovsxbd + vblendvps (zero branch mispredicts!).
    not            maskd
    popcnt         t0d, maskd
    cmp            t0d, 8
    jg             .dense32

.sparse_loop:
    bsf            t0d, maskd
    movzx          t1d, byte [idxq + t0q]
    mov            t1d, [palq + t1q*4]
    mov            [dstq + t0q*4], t1d
    lea            t0d, [maskq - 1]
    and            maskd, t0d
    jnz            .sparse_loop
    jmp            .next32

.dense32:
    BLEND_8_YMM     0,  0, dstq, xm1, ix, t0, t1
    vpunpckhqdq    xm4, xm1, xm1
    BLEND_8_YMM     8, 32, dstq, xm4, ix, t0, t1
    vextracti128   xm1, m1, 1
    BLEND_8_YMM    16, 64, dstq, xm1, ix, t0, t1
    vpunpckhqdq    xm4, xm1, xm1
    BLEND_8_YMM    24, 96, dstq, xm4, ix, t0, t1
    jmp            .next32

.opaque32:
    EXPAND_8_OPAQUE_XMM  0,  0, ix, t0, t1
    EXPAND_8_OPAQUE_XMM  8, 32, ix, t0, t1
    EXPAND_8_OPAQUE_XMM 16, 64, ix, t0, t1
    EXPAND_8_OPAQUE_XMM 24, 96, ix, t0, t1

.next32:
    add            idxq, 32
    add            dstq, 128
    sub            wd, 32
    cmp            wd, 32
    jge            .loop32

.tail_setup:
    test           wd, wd
    jle            .done
.tail_loop:
    movzx          t0d, byte [idxq]
    cmp            t0d, transd
    je             .tail_next
    mov            t1d, [palq + t0q*4]
    mov            [dstq], t1d
.tail_next:
    inc            idxq
    add            dstq, 4
    dec            wd
    jnz            .tail_loop
.done:
    RET

;==============================================================================
; void ff_gif_composite_trans_oop_avx2(uint32_t *dst, const uint32_t *src_prev,
;                                      const uint8_t *idx, const uint32_t *pal,
;                                      const uint8_t *pal_planar,
;                                      int width, int trans_idx)
; Fused 1-pass out-of-place transparent composite with AVX2 vblendvps dense path!
;==============================================================================
INIT_YMM avx2
cglobal gif_composite_trans_oop, 7, 11, 6, dst, prev, idx, pal, planar, w, trans, mask, t0, ix, t1
    cmp            wd, 32
    jl             .tail_setup

    vmovd          xm5, transd
    vpbroadcastb   m5, xm5

.loop32:
    movu           m0, [idxq]
    pcmpeqb        m1, m0, m5
    pmovmskb       maskd, m1
    test           maskd, maskd
    jz             .opaque32
    cmp            maskd, -1
    je             .all_trans32

    not            maskd
    popcnt         t0d, maskd
    cmp            t0d, 8
    jg             .dense32

    ; Sparse mixed (<= 8 opaque px): 4x 32B copy + patch only opaque px!
    movu           m0, [prevq +  0]
    movu           m1, [prevq + 32]
    movu           m2, [prevq + 64]
    movu           m3, [prevq + 96]
    movu           [dstq +  0], m0
    movu           [dstq + 32], m1
    movu           [dstq + 64], m2
    movu           [dstq + 96], m3
.sparse_loop:
    bsf            t0d, maskd
    movzx          t1d, byte [idxq + t0q]
    mov            t1d, [palq + t1q*4]
    mov            [dstq + t0q*4], t1d
    lea            t0d, [maskq - 1]
    and            maskd, t0d
    jnz            .sparse_loop
    jmp            .next32

.dense32:
    BLEND_8_YMM     0,  0, prevq, xm1, ix, t0, t1
    vpunpckhqdq    xm4, xm1, xm1
    BLEND_8_YMM     8, 32, prevq, xm4, ix, t0, t1
    vextracti128   xm1, m1, 1
    BLEND_8_YMM    16, 64, prevq, xm1, ix, t0, t1
    vpunpckhqdq    xm4, xm1, xm1
    BLEND_8_YMM    24, 96, prevq, xm4, ix, t0, t1
    jmp            .next32

.all_trans32:
    movu           m0, [prevq +  0]
    movu           m1, [prevq + 32]
    movu           m2, [prevq + 64]
    movu           m3, [prevq + 96]
    movu           [dstq +  0], m0
    movu           [dstq + 32], m1
    movu           [dstq + 64], m2
    movu           [dstq + 96], m3
    jmp            .next32

.opaque32:
    EXPAND_8_OPAQUE_XMM  0,  0, ix, t0, t1
    EXPAND_8_OPAQUE_XMM  8, 32, ix, t0, t1
    EXPAND_8_OPAQUE_XMM 16, 64, ix, t0, t1
    EXPAND_8_OPAQUE_XMM 24, 96, ix, t0, t1

.next32:
    add            idxq, 32
    add            prevq, 128
    add            dstq, 128
    sub            wd, 32
    cmp            wd, 32
    jge            .loop32

.tail_setup:
    test           wd, wd
    jle            .done
.tail_loop:
    movzx          t0d, byte [idxq]
    mov            t1d, [prevq]
    cmp            t0d, transd
    je             .tail_store
    mov            t1d, [palq + t0q*4]
.tail_store:
    mov            [dstq], t1d
    inc            idxq
    add            prevq, 4
    add            dstq, 4
    dec            wd
    jnz            .tail_loop
.done:
    RET

;==============================================================================
; void ff_gif_expand_pal256_avx2(uint32_t *dst, const uint8_t *idx,
;                                const uint32_t *pal, const uint8_t *pal_planar,
;                                int width, int all_opaque_alpha)
; Downfall-immune 16 px/iter 1-dword-idx-load + vmovd/vpinsrd (zero spills!).
;==============================================================================
INIT_XMM avx2
cglobal gif_expand_pal256, 5, 7, 4, dst, idx, pal, t0, w, t1, ix
    cmp            wd, 16
    jl             .tail8_chk
.loop16:
    LOAD_4_PAL_XMM xm0,  0, ix, t0, t1
    LOAD_4_PAL_XMM xm1,  4, ix, t0, t1
    LOAD_4_PAL_XMM xm2,  8, ix, t0, t1
    LOAD_4_PAL_XMM xm3, 12, ix, t0, t1
    vmovdqu        [dstq +  0], xm0
    vmovdqu        [dstq + 16], xm1
    vmovdqu        [dstq + 32], xm2
    vmovdqu        [dstq + 48], xm3
    add            idxq, 16
    add            dstq, 64
    sub            wd, 16
    cmp            wd, 16
    jge            .loop16
.tail8_chk:
    cmp            wd, 4
    jl             .tail_chk
.loop4:
    LOAD_4_PAL_XMM xm0, 0, ix, t0, t1
    vmovdqu        [dstq], xm0
    add            idxq, 4
    add            dstq, 16
    sub            wd, 4
    cmp            wd, 4
    jge            .loop4
.tail_chk:
    test           wd, wd
    jle            .done
.tail:
    movzx          t0d, byte [idxq]
    mov            t1d, [palq + t0q*4]
    mov            [dstq], t1d
    inc            idxq
    add            dstq, 4
    dec            wd
    jnz            .tail
.done:
    RET

;==============================================================================
; void ff_gif_composite_trans_pal16_inplace_avx2(uint32_t *dst, const uint8_t *idx,
;                                                const uint8_t *pal_planar, int width,
;                                                int trans_idx)
; Zero-gather 32-px vpshufb + transparent-skip + branchless pblendvb mixed path!
;==============================================================================
INIT_YMM avx2
cglobal gif_composite_trans_pal16_inplace, 5, 8, 14, dst, idx, pal, w, trans, mask, t0, t1
    cmp            wd, 32
    jl             .tail_setup

    vbroadcasti128 m8,  [palq]
    vbroadcasti128 m9,  [palq + 256]
    vbroadcasti128 m10, [palq + 512]
    pcmpeqb        m11, m11, m11
    vmovd          xm12, transd
    vpbroadcastb   m12, xm12

.loop32:
    movu           m0, [idxq]
    pcmpeqb        m13, m0, m12
    pmovmskb       maskd, m13
    cmp            maskd, -1
    je             .next32

    pshufb         m1, m8,  m0
    pshufb         m2, m9,  m0
    pshufb         m3, m10, m0

    punpcklbw      m4, m1, m2
    punpckhbw      m5, m1, m2
    punpcklbw      m6, m3, m11
    punpckhbw      m7, m3, m11

    punpcklwd      m0, m4, m6
    punpckhwd      m1, m4, m6
    punpcklwd      m2, m5, m7
    punpckhwd      m3, m5, m7

    test           maskd, maskd
    jnz            .mixed32

    movu           [dstq +   0], xm0
    movu           [dstq +  16], xm1
    movu           [dstq +  32], xm2
    movu           [dstq +  48], xm3
    vextracti128   [dstq +  64], m0, 1
    vextracti128   [dstq +  80], m1, 1
    vextracti128   [dstq +  96], m2, 1
    vextracti128   [dstq + 112], m3, 1
    jmp            .next32

.mixed32:
    ; Low 16 pixels (xm0..xm3) blended into xm5 (preserving upper 128 bits of m0..m3!)
    pmovsxbd       xm4, xm13
    movu           xm5, [dstq + 0]
    pblendvb       xm5, xm0, xm5, xm4
    movu           [dstq + 0], xm5

    psrldq         xm6, xm13, 4
    pmovsxbd       xm4, xm6
    movu           xm5, [dstq + 16]
    pblendvb       xm5, xm1, xm5, xm4
    movu           [dstq + 16], xm5

    psrldq         xm6, xm13, 8
    pmovsxbd       xm4, xm6
    movu           xm5, [dstq + 32]
    pblendvb       xm5, xm2, xm5, xm4
    movu           [dstq + 32], xm5

    psrldq         xm6, xm13, 12
    pmovsxbd       xm4, xm6
    movu           xm5, [dstq + 48]
    pblendvb       xm5, xm3, xm5, xm4
    movu           [dstq + 48], xm5

    ; High 16 pixels (hi-lanes of m0..m3) blended with [dstq+64..112]
    vextracti128   xm7, m13, 1
    vextracti128   xm0, m0, 1
    vextracti128   xm1, m1, 1
    vextracti128   xm2, m2, 1
    vextracti128   xm3, m3, 1

    pmovsxbd       xm4, xm7
    movu           xm5, [dstq + 64]
    pblendvb       xm0, xm0, xm5, xm4
    movu           [dstq + 64], xm0

    psrldq         xm6, xm7, 4
    pmovsxbd       xm4, xm6
    movu           xm5, [dstq + 80]
    pblendvb       xm1, xm1, xm5, xm4
    movu           [dstq + 80], xm1

    psrldq         xm6, xm7, 8
    pmovsxbd       xm4, xm6
    movu           xm5, [dstq + 96]
    pblendvb       xm2, xm2, xm5, xm4
    movu           [dstq + 96], xm2

    psrldq         xm6, xm7, 12
    pmovsxbd       xm4, xm6
    movu           xm5, [dstq + 112]
    pblendvb       xm3, xm3, xm5, xm4
    movu           [dstq + 112], xm3

.next32:
    add            idxq, 32
    add            dstq, 128
    sub            wd, 32
    cmp            wd, 32
    jge            .loop32

.tail_setup:
    test           wd, wd
    jle            .done
.tail_loop:
    movzx          t0d, byte [idxq]
    cmp            t0d, transd
    je             .tail_next
    movzx          t1d, byte [palq + t0q + 512]
    shl            t1d, 16
    or             t1d, 0xff000000
    movzx          maskd, byte [palq + t0q + 256]
    shl            maskd, 8
    or             t1d, maskd
    movzx          maskd, byte [palq + t0q]
    or             t1d, maskd
    mov            [dstq], t1d
.tail_next:
    inc            idxq
    add            dstq, 4
    dec            wd
    jnz            .tail_loop
.done:
    RET

;==============================================================================
; void ff_gif_fill_u32_avx2(uint32_t *dst, uint32_t color, int count)
;==============================================================================
INIT_YMM avx2
cglobal gif_fill_u32, 3, 3, 1, dst, color, cnt
    vmovd          xm0, colord
    vpbroadcastd   m0, xm0
    cmp            cntd, 32
    jl             .loop8_chk
.loop32:
    movu           [dstq +  0], m0
    movu           [dstq + 32], m0
    movu           [dstq + 64], m0
    movu           [dstq + 96], m0
    add            dstq, 128
    sub            cntd, 32
    cmp            cntd, 32
    jge            .loop32
.loop8_chk:
    cmp            cntd, 8
    jl             .tail_chk
.loop8:
    movu           [dstq], m0
    add            dstq, 32
    sub            cntd, 8
    cmp            cntd, 8
    jge            .loop8
.tail_chk:
    test           cntd, cntd
    jle            .done
.tail:
    mov            [dstq], colord
    add            dstq, 4
    dec            cntd
    jnz            .tail
.done:
    RET

;==============================================================================
; void ff_gif_read_palette_avx2(uint32_t *pal, uint8_t *pal_planar,
;                               const uint8_t *src, int count)
; Converts 8 RGB24 entries (24B) per iter into BGRA32 + planar B,G,R.
;==============================================================================
INIT_YMM avx2
cglobal gif_read_palette, 4, 6, 6, pal, planar, src, cnt, t0, t1
    cmp            cntd, 8
    jl             .tail_chk

    mova           m3, [shuf_rgb24_bgra]
    mova           m4, [pd_alpha_ff]
    mova           m5, [shuf_rgb24_bgr_planar]

    ; Process 8 entries at a time as long as >= 12 entries remain OR safe read (need 28B -> cnt >= 10)
    cmp            cntd, 10
    jl             .tail_chk
.loop8:
    movu           xm0, [srcq]
    vinserti128    m0, m0, [srcq + 12], 1
    pshufb         m1, m0, m3
    por            m1, m1, m4
    movu           [palq], m1

    pshufb         m2, m0, m5
    ; m2 low lane:  [B0..3, G0..3, R0..3, 0]
    ; m2 high lane: [B4..7, G4..7, R4..7, 0]
    vmovd          [planarq + 0], xm2
    vpextrd        [planarq + 256], xm2, 1
    vpextrd        [planarq + 512], xm2, 2
    vextracti128   xm1, m2, 1
    vmovd          [planarq + 4], xm1
    vpextrd        [planarq + 260], xm1, 1
    vpextrd        [planarq + 516], xm1, 2

    add            srcq, 24
    add            palq, 32
    add            planarq, 8
    sub            cntd, 8
    cmp            cntd, 10
    jge            .loop8

.tail_chk:
    test           cntd, cntd
    jle            .done
.tail:
    movzx          t0d, byte [srcq + 0]     ; R
    mov            [planarq + 512], t0b
    shl            t0d, 16
    or             t0d, 0xff000000
    movzx          t1d, byte [srcq + 1]     ; G
    mov            [planarq + 256], t1b
    shl            t1d, 8
    or             t0d, t1d
    movzx          t1d, byte [srcq + 2]     ; B
    mov            [planarq + 0], t1b
    or             t0d, t1d
    mov            [palq], t0d
    add            srcq, 3
    add            palq, 4
    inc            planarq
    dec            cntd
    jnz            .tail
.done:
    RET

%endif ; HAVE_AVX2_EXTERNAL

%if HAVE_AVX512ICL_EXTERNAL

;==============================================================================
; void ff_gif_expand_pal256_avx512icl(uint32_t *dst, const uint8_t *idx,
;                                     const uint32_t *pal,
;                                     const uint8_t *pal_planar,
;                                     int width, int all_opaque_alpha)
; Gather-free 256-color expansion (64 px / 256B per iter via vpermi2b,
; 100% immune to Intel Downfall / GDS mitigation!).
;==============================================================================
INIT_ZMM avx512icl
cglobal gif_expand_pal256, 6, 8, 22, dst, idx, pal, planar, w, all_op, t0, t1
    test           all_opd, all_opd
    jz             .tail_setup
    cmp            wd, 64
    jl             .tail_setup

    ; Load full 256-color planar B (m10..m13), G (m14..m17), R (m18..m21)
    movu           m10, [planarq +   0]
    movu           m11, [planarq +  64]
    movu           m12, [planarq + 128]
    movu           m13, [planarq + 192]

    movu           m14, [planarq + 256]
    movu           m15, [planarq + 320]
    movu           m16, [planarq + 384]
    movu           m17, [planarq + 448]

    movu           m18, [planarq + 512]
    movu           m19, [planarq + 576]
    movu           m20, [planarq + 640]
    movu           m21, [planarq + 704]

    vpternlogd     m9, m9, m9, 0xff         ; all 0xFF (alpha)

.loop64:
    vmovdqu8       m0, [idxq]
    vpmovb2m       k1, m0                   ; bit 7 -> 1 iff idx >= 128

    ; B channel (m1)
    vmovdqa64      m1, m0
    vpermi2b       m1, m10, m11
    vmovdqa64      m2, m0
    vpermi2b       m2, m12, m13
    vmovdqu8       m1{k1}, m2

    ; G channel (m2)
    vmovdqa64      m2, m0
    vpermi2b       m2, m14, m15
    vmovdqa64      m3, m0
    vpermi2b       m3, m16, m17
    vmovdqu8       m2{k1}, m3

    ; R channel (m3)
    vmovdqa64      m3, m0
    vpermi2b       m3, m18, m19
    vmovdqa64      m4, m0
    vpermi2b       m4, m20, m21
    vmovdqu8       m3{k1}, m4

    ; Interleave B,G,R,0xFF within each 128-bit lane
    vpunpcklbw     m4, m1, m2               ; BG 0..7 | 16..23 | 32..39 | 48..55
    vpunpckhbw     m5, m1, m2               ; BG 8..15 | 24..31 | 40..47 | 56..63
    vpunpcklbw     m6, m3, m9               ; RA 0..7 | ...
    vpunpckhbw     m7, m3, m9               ; RA 8..15 | ...

    vpunpcklwd     m0, m4, m6               ; px 0..3 | 16..19 | 32..35 | 48..51
    vpunpckhwd     m1, m4, m6               ; px 4..7 | 20..23 | 36..39 | 52..55
    vpunpcklwd     m2, m5, m7               ; px 8..11 | 24..27 | 40..43 | 56..59
    vpunpckhwd     m3, m5, m7               ; px 12..15 | 28..31 | 44..47 | 60..63

    ; 4x4 128-bit lane transpose -> contiguous 64-byte BGRA stores
    vshufi32x4     m4, m0, m1, 0x44
    vshufi32x4     m5, m2, m3, 0x44
    vshufi32x4     m6, m0, m1, 0xEE
    vshufi32x4     m7, m2, m3, 0xEE

    vshufi32x4     m0, m4, m5, 0x88         ; px 0..15
    vshufi32x4     m1, m4, m5, 0xDD         ; px 16..31
    vshufi32x4     m2, m6, m7, 0x88         ; px 32..47
    vshufi32x4     m3, m6, m7, 0xDD         ; px 48..63

    vmovdqu32      [dstq +   0], m0
    vmovdqu32      [dstq +  64], m1
    vmovdqu32      [dstq + 128], m2
    vmovdqu32      [dstq + 192], m3

    add            idxq, 64
    add            dstq, 256
    sub            wd, 64
    cmp            wd, 64
    jge            .loop64

.tail_setup:
    test           wd, wd
    jle            .done
.tail_loop:
    movzx          t0d, byte [idxq]
    mov            t1d, [palq + t0q*4]
    mov            [dstq], t1d
    inc            idxq
    add            dstq, 4
    dec            wd
    jnz            .tail_loop
.done:
    RET

; Helper macro: expand 64 indices in m0 into BGRA in m0..m3 using planar m10..m21 + alpha m9
%macro AVX512_EXPAND64 0
    vpmovb2m       k1, m0
    vmovdqa64      m1, m0
    vpermi2b       m1, m10, m11
    vmovdqa64      m2, m0
    vpermi2b       m2, m12, m13
    vmovdqu8       m1{k1}, m2

    vmovdqa64      m2, m0
    vpermi2b       m2, m14, m15
    vmovdqa64      m3, m0
    vpermi2b       m3, m16, m17
    vmovdqu8       m2{k1}, m3

    vmovdqa64      m3, m0
    vpermi2b       m3, m18, m19
    vmovdqa64      m4, m0
    vpermi2b       m4, m20, m21
    vmovdqu8       m3{k1}, m4

    vpunpcklbw     m4, m1, m2
    vpunpckhbw     m5, m1, m2
    vpunpcklbw     m6, m3, m9
    vpunpckhbw     m7, m3, m9

    vpunpcklwd     m0, m4, m6
    vpunpckhwd     m1, m4, m6
    vpunpcklwd     m2, m5, m7
    vpunpckhwd     m3, m5, m7

    vshufi32x4     m4, m0, m1, 0x44
    vshufi32x4     m5, m2, m3, 0x44
    vshufi32x4     m6, m0, m1, 0xEE
    vshufi32x4     m7, m2, m3, 0xEE

    vshufi32x4     m0, m4, m5, 0x88
    vshufi32x4     m1, m4, m5, 0xDD
    vshufi32x4     m2, m6, m7, 0x88
    vshufi32x4     m3, m6, m7, 0xDD
%endmacro

;==============================================================================
; void ff_gif_composite_trans_inplace_avx512icl(uint32_t *dst, const uint8_t *idx,
;                                               const uint32_t *pal,
;                                               const uint8_t *pal_planar,
;                                               int width, int trans_idx)
; Gather-free 64-px vpermi2b + hardware-masked vmovdqu32 [dst]{k2} (zero RMW!)
;==============================================================================
INIT_ZMM avx512icl
cglobal gif_composite_trans_inplace, 6, 8, 23, dst, idx, pal, planar, w, trans, t0, t1
    test           planarq, planarq
    jz             .tail_setup
    cmp            wd, 64
    jl             .tail_setup

    movu           m10, [planarq +   0]
    movu           m11, [planarq +  64]
    movu           m12, [planarq + 128]
    movu           m13, [planarq + 192]
    movu           m14, [planarq + 256]
    movu           m15, [planarq + 320]
    movu           m16, [planarq + 384]
    movu           m17, [planarq + 448]
    movu           m18, [planarq + 512]
    movu           m19, [planarq + 576]
    movu           m20, [planarq + 640]
    movu           m21, [planarq + 704]
    vpternlogd     m9,  m9, m9, 0xff
    vpbroadcastb   m22, transd

.loop64:
    vmovdqu8       m0, [idxq]
    vpcmpneqb      k2, m0, m22              ; 1 = opaque, 0 = transparent
    ktestq         k2, k2
    jz             .next64                  ; All 64 transparent -> skip 256B!

    AVX512_EXPAND64

    vmovdqu32      [dstq +   0]{k2}, m0
    kshiftrq       k2, k2, 16
    vmovdqu32      [dstq +  64]{k2}, m1
    kshiftrq       k2, k2, 16
    vmovdqu32      [dstq + 128]{k2}, m2
    kshiftrq       k2, k2, 16
    vmovdqu32      [dstq + 192]{k2}, m3

.next64:
    add            idxq, 64
    add            dstq, 256
    sub            wd, 64
    cmp            wd, 64
    jge            .loop64

.tail_setup:
    test           wd, wd
    jle            .done
.tail_loop:
    movzx          t0d, byte [idxq]
    cmp            t0d, transd
    je             .tail_next
    mov            t1d, [palq + t0q*4]
    mov            [dstq], t1d
.tail_next:
    inc            idxq
    add            dstq, 4
    dec            wd
    jnz            .tail_loop
.done:
    RET

;==============================================================================
; void ff_gif_composite_trans_oop_avx512icl(uint32_t *dst, const uint32_t *src_prev,
;                                           const uint8_t *idx, const uint32_t *pal,
;                                           const uint8_t *pal_planar,
;                                           int width, int trans_idx)
; Gather-free 64-px vpermi2b + merge-masked prev load (zero branches!)
;==============================================================================
INIT_ZMM avx512icl
cglobal gif_composite_trans_oop, 7, 9, 23, dst, prev, idx, pal, planar, w, trans, t0, t1
    test           planarq, planarq
    jz             .tail_setup
    cmp            wd, 64
    jl             .tail_setup

    movu           m10, [planarq +   0]
    movu           m11, [planarq +  64]
    movu           m12, [planarq + 128]
    movu           m13, [planarq + 192]
    movu           m14, [planarq + 256]
    movu           m15, [planarq + 320]
    movu           m16, [planarq + 384]
    movu           m17, [planarq + 448]
    movu           m18, [planarq + 512]
    movu           m19, [planarq + 576]
    movu           m20, [planarq + 640]
    movu           m21, [planarq + 704]
    vpternlogd     m9,  m9, m9, 0xff
    vpbroadcastb   m22, transd

.loop64:
    vmovdqu8       m0, [idxq]
    vpcmpeqb       k3, m0, m22              ; 1 = transparent, 0 = opaque
    kortestq       k3, k3
    jc             .all_trans64             ; CF=1 iff all 64 bits == 1!

    AVX512_EXPAND64

    ktestq         k3, k3
    jz             .store64                 ; All 64 opaque -> skip prev reads!

    vmovdqu32      m0{k3}, [prevq +   0]
    kshiftrq       k3, k3, 16
    vmovdqu32      m1{k3}, [prevq +  64]
    kshiftrq       k3, k3, 16
    vmovdqu32      m2{k3}, [prevq + 128]
    kshiftrq       k3, k3, 16
    vmovdqu32      m3{k3}, [prevq + 192]

.store64:
    vmovdqu32      [dstq +   0], m0
    vmovdqu32      [dstq +  64], m1
    vmovdqu32      [dstq + 128], m2
    vmovdqu32      [dstq + 192], m3
    jmp            .next64

.all_trans64:
    vmovdqu32      m0, [prevq +   0]
    vmovdqu32      m1, [prevq +  64]
    vmovdqu32      m2, [prevq + 128]
    vmovdqu32      m3, [prevq + 192]
    vmovdqu32      [dstq +   0], m0
    vmovdqu32      [dstq +  64], m1
    vmovdqu32      [dstq + 128], m2
    vmovdqu32      [dstq + 192], m3

.next64:
    add            idxq, 64
    add            prevq, 256
    add            dstq, 256
    sub            wd, 64
    cmp            wd, 64
    jge            .loop64

.tail_setup:
    test           wd, wd
    jle            .done
.tail_loop:
    movzx          t0d, byte [idxq]
    mov            t1d, [prevq]
    cmp            t0d, transd
    je             .tail_store
    mov            t1d, [palq + t0q*4]
.tail_store:
    mov            [dstq], t1d
    inc            idxq
    add            prevq, 4
    add            dstq, 4
    dec            wd
    jnz            .tail_loop
.done:
    RET

%endif ; HAVE_AVX512ICL_EXTERNAL

%endif ; ARCH_X86_64

