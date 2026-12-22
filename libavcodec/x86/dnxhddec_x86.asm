;******************************************************************************
;* x86-64 AVX2/BMI2 whole-row DNxHD/DNxHR 10-bit entropy + fast-DC decoder
;*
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

%if ARCH_X86_64 && HAVE_AVX2_EXTERNAL

SECTION_RODATA 32

align 32
pd_4_y:    times 8 dd 4
pw_1023_y: times 16 dw 1023

SECTION .text

; Offsets into DNXRowRunState
%define ST_P         0
%define ST_ENDSAFE   8
%define ST_ACLUT    16
%define ST_ROW      24
%define ST_IDCT2    32
%define ST_DESTY    40
%define ST_DESTU    48
%define ST_DESTV    56
%define ST_LSY      64
%define ST_LSC      72
%define ST_BITPOS   80
%define ST_EXPHDR   84
%define ST_XREM     88
%define ST_ERRBLK   92
%define ST_ERRIDX   96

; Offsets into local stack frame (rsp+0..39 reserved for Win64 call shadow + arg5)
%define S_DCBUF     48  ; 24 bytes (16-byte aligned), int16_t dc[12]
%define S_ST        72
%define S_ENDSAFE   80
%define S_IDCT2     88
%define S_DESTY     96
%define S_DESTU    104
%define S_DESTV    112
%define S_LSY      120
%define S_LSC      128
%define S_EXPHDR   136
%define S_XREM     140
%define S_ERRBLK   144
%define S_ERRIDX   148

; Offsets relative to lutq = &ctx->luts.ac_lut[0]
%define OFF_SCANTABLE  -2368
%define OFF_DCLUT      -2304
%define OFF_RUNLUT     -2048
%define OFF_ACSUBLUT    4096

; Offsets relative to rowq = RowContext *
%define OFF_LUMA_Q     0x600
%define OFF_CHROMA_Q   0x800
%define OFF_LAST_DC    0xA00

; Unconditional branchless 64-bit refill: ensures bitpos in 0..7 (>= 57 valid bits)
%macro DNX_REFILL 0
    mov     t0d, bitposd
    shr     t0d, 3
    add     pq, t0q
    and     bitposd, 7
    mov     bbq, [pq]
    bswap   bbq
    shlx    bbq, bbq, bitposq
%endmacro

; Decode 1 block DC + 4-bit EOB fast path (decoupled bbq shift + zero-STLF vpinsrw)
; %1=blk_idx (0..11), %2=dc_reg_num (6/7/8), %3=do_refill_after (0/1), %4=xmm_dst (0 or 4), %5=lane (0..7)
%macro DNX_DECODE_BLK 5
    mov     t0q, bbq
    shr     t0q, 57
    movzx   t0d, word [lutq + t0q*2 + OFF_DCLUT] ; bits[3:0] | len[7:4] | (bits+len)[12:8]
    mov     t1d, t0d
    and     t1d, 0xF
    jz      .err_vlc
    mov     t2d, t0d
    shr     t2d, 8                               ; total = bits + len
    shlx    t3q, bbq, t1q                        ; shifted by bits (for diff extraction)
    shlx    bbq, bbq, t2q                        ; advance bbq immediately (decoupled!)
    add     bitposd, t2d
    movzx   t0d, t0b
    shr     t0d, 4                               ; len (0..13)
    jz      %%dc_done
    mov     t1d, 64
    sub     t1d, t0d
    test    t3q, t3q
    shrx    t2q, t3q, t1q
    mov     t1d, -1
    shlx    t1d, t1d, t0d
    lea     t1d, [t2q + t1q + 1]
    cmovns  t2d, t1d
    add     r%2d, t2d
%%dc_done:
    vpinsrw xm%4, xm%4, r%2d, %5
    mov     t0q, bbq
    shr     t0q, 60
    cmp     t0d, 0xB
    jne     .ac_blk_%1
    shl     bbq, 4
    add     bitposd, 4
%if %3
    DNX_REFILL
%endif
.after_blk_%1:
%endmacro

; Store 8 rows of 32-byte horizontal pair (ymm1) using dst in t0q, ls in t1q, 3*ls in t2q
%macro SPLAT_HORIZ_8ROWS 1 ; ymm_reg
    vmovdqu [t0q          ], %1
    vmovdqu [t0q + t1q    ], %1
    vmovdqu [t0q + t1q*2  ], %1
    vmovdqu [t0q + t2q    ], %1
    lea     t3q, [t0q + t1q*4]
    vmovdqu [t3q          ], %1
    vmovdqu [t3q + t1q    ], %1
    vmovdqu [t3q + t1q*2  ], %1
    vmovdqu [t3q + t2q    ], %1
%endmacro

; Store 8 rows of 16-byte single block (xm1) using dst in t0q, ls in t1q, 3*ls in t2q
%macro SPLAT_VERT1_8ROWS 1 ; xmm_reg
    vmovdqu [t0q          ], %1
    vmovdqu [t0q + t1q    ], %1
    vmovdqu [t0q + t1q*2  ], %1
    vmovdqu [t0q + t2q    ], %1
    lea     t3q, [t0q + t1q*4]
    vmovdqu [t3q          ], %1
    vmovdqu [t3q + t1q    ], %1
    vmovdqu [t3q + t1q*2  ], %1
    vmovdqu [t3q + t2q    ], %1
%endmacro

; Compute 10-bit clamped pixel from int16 DC in %1d -> clamped [0..1023] in %1d
; Uses %2d as scratch (0..1023 clamp branchless)
%macro CLAMP_DC10 2
    add     %1d, 4
    sar     %1d, 3
    xor     %2d, %2d
    cmp     %1d, %2d
    cmovl   %1d, %2d
    mov     %2d, 1023
    cmp     %1d, %2d
    cmovg   %1d, %2d
%endmacro

; Output one horizontal pair (a, b) in mixed-AC MB
; %1=dst_base_mem, %2=add_8rows (0/1), %3=ls_mem, %4=blk_a, %5=blk_b
%macro MIXED_PAIR_HORIZ 5
    mov     t0q, %1
    mov     t1q, %3
%if %2
    lea     t0q, [t0q + t1q*8]
%endif
    test    acmaskd, (1 << %4) | (1 << %5)
    jnz     %%do_idct
    movsx   t2d, word [rsp + S_DCBUF + (%4)*2]
    movsx   t3d, word [rsp + S_DCBUF + (%5)*2]
    CLAMP_DC10 t2, t4
    CLAMP_DC10 t3, t4
    vmovd   xm1, t2d
    vpbroadcastw xm1, xm1
    vmovd   xm2, t3d
    vpbroadcastw xm2, xm2
    vinserti128 ymm1, ymm1, xm2, 1
    lea     t2q, [t1q + t1q*2]
    SPLAT_HORIZ_8ROWS ymm1
    jmp     %%done
%%do_idct:
    movzx   t2d, word [rsp + S_DCBUF + (%4)*2]
    movzx   t3d, word [rsp + S_DCBUF + (%5)*2]
    mov     word [rowq + (%4)*128], t2w
    mov     word [rowq + (%5)*128], t3w
    ; Set up call args: r0=dst0, r1=dst1, r2=ls, r3=blk0, r4/[rsp+32]=blk1
    ; t0q is r0, t1q is r1 -> move ls to r2 FIRST, then r1 = r0 + 16!
    mov     r2, t1q
    lea     r1, [r0 + 16]
    lea     r3, [rowq + (%4)*128]
    lea     r4, [rowq + (%5)*128]
%if WIN64
    mov     [rsp + 32], r4
%endif
    call    [rsp + S_IDCT2]
%%done:
%endmacro

; Output one vertical chroma pair (a, b) in mixed-AC 4:2:2 MB
; %1=dst_base_mem, %2=ls_mem, %3=blk_a, %4=blk_b
%macro MIXED_PAIR_VERT 4
    mov     t0q, %1
    mov     t1q, %2
    test    acmaskd, (1 << %3) | (1 << %4)
    jnz     %%do_idct
    movsx   t2d, word [rsp + S_DCBUF + (%3)*2]
    movsx   t3d, word [rsp + S_DCBUF + (%4)*2]
    CLAMP_DC10 t2, t4
    CLAMP_DC10 t3, t4
    vmovd   xm1, t2d
    vpbroadcastw xm1, xm1
    vmovd   xm2, t3d
    vpbroadcastw xm2, xm2
    lea     t2q, [t1q + t1q*2]
    SPLAT_VERT1_8ROWS xm1
    lea     t0q, [t3q + t1q*4]
    SPLAT_VERT1_8ROWS xm2
    jmp     %%done
%%do_idct:
    movzx   t2d, word [rsp + S_DCBUF + (%3)*2]
    movzx   t3d, word [rsp + S_DCBUF + (%4)*2]
    mov     word [rowq + (%3)*128], t2w
    mov     word [rowq + (%4)*128], t3w
    mov     r2, t1q
    lea     r1, [r0 + r2*8]
    lea     r3, [rowq + (%3)*128]
    lea     r4, [rowq + (%4)*128]
%if WIN64
    mov     [rsp + 32], r4
%endif
    call    [rsp + S_IDCT2]
%%done:
%endmacro

;-----------------------------------------------------------------------------
; int ff_dnxhd_decode_run_10_<suffix>_avx2_bmi2(DNXRowRunState *st)
; %1=suffix, %2=is_444 (0/1), %3=level_shift (6 or 4)
; Returns 0 on normal completion / yield, -1 on bitstream error.
;-----------------------------------------------------------------------------
%macro DNXHD_DECODE_RUN_10 3
INIT_XMM avx2, bmi2
cglobal dnxhd_decode_run_10_%1, 1, 15, 6, 160, t0, t1, t2, t3, t4, t5, dc0, dc1, dc2, p, lut, row, bb, bitpos, acmask
    mov     [rsp + S_ST], t0q
    mov     pq,      [t0q + ST_P]
    mov     t1q,     [t0q + ST_ENDSAFE]
    mov     [rsp + S_ENDSAFE], t1q
    mov     lutq,    [t0q + ST_ACLUT]
    mov     rowq,    [t0q + ST_ROW]
    mov     t1q,     [t0q + ST_IDCT2]
    mov     [rsp + S_IDCT2], t1q
    mov     t1q,     [t0q + ST_DESTY]
    mov     [rsp + S_DESTY], t1q
    mov     t1q,     [t0q + ST_DESTU]
    mov     [rsp + S_DESTU], t1q
    mov     t1q,     [t0q + ST_DESTV]
    mov     [rsp + S_DESTV], t1q
    mov     t1q,     [t0q + ST_LSY]
    mov     [rsp + S_LSY], t1q
    mov     t1q,     [t0q + ST_LSC]
    mov     [rsp + S_LSC], t1q
    mov     bitposd, [t0q + ST_BITPOS]
    mov     t1d,     [t0q + ST_EXPHDR]
    mov     [rsp + S_EXPHDR], t1d
    mov     t1d,     [t0q + ST_XREM]
    mov     [rsp + S_XREM], t1d

    mov     dc0d,    [rowq + OFF_LAST_DC + 0]
    mov     dc1d,    [rowq + OFF_LAST_DC + 4]
    mov     dc2d,    [rowq + OFF_LAST_DC + 8]

    ; Initial 64-bit load (bitposd is 0..7)
    mov     bbq, [pq]
    bswap   bbq
    shlx    bbq, bbq, bitposq

.mb_loop:
    cmp     dword [rsp + S_XREM], 0
    je      .done
    cmp     pq, [rsp + S_ENDSAFE]
    jae     .done

    ; Check 12-bit MB header: (qscale << 1) | act == expected_hdr12
    mov     t0q, bbq
    shr     t0q, 52
    cmp     t0d, [rsp + S_EXPHDR]
    jne     .done

    shl     bbq, 12
    add     bitposd, 12
    xor     acmaskd, acmaskd
    vpxor   xm0, xm0, xm0
%if %2 == 1
    vpxor   xm4, xm4, xm4
%endif

%if %2 == 0
    ; 4:2:2: 8 blocks (Y,Y, U,V, Y,Y, U,V) -> DCs packed in xm0 (zero STLF!)
    DNX_DECODE_BLK 0, 6, 1, 0, 0
    DNX_DECODE_BLK 1, 6, 0, 0, 1
    DNX_DECODE_BLK 2, 7, 1, 0, 2
    DNX_DECODE_BLK 3, 8, 0, 0, 3
    DNX_DECODE_BLK 4, 6, 1, 0, 4
    DNX_DECODE_BLK 5, 6, 0, 0, 5
    DNX_DECODE_BLK 6, 7, 1, 0, 6
    DNX_DECODE_BLK 7, 8, 1, 0, 7

    test    acmaskd, acmaskd
    jnz     .output_mixed

    ; === ALL-DC 4:2:2 FAST PATH (zero calls, zero memory reads, zero STLF!) ===
    vpmovsxwd   ymm0, xm0
    vpaddd      ymm0, ymm0, [rel pd_4_y]
    vpsrad      ymm0, ymm0, 3
    vpackssdw   ymm0, ymm0, ymm0
    vpxor       ymm1, ymm1, ymm1
    vpmaxsw     ymm0, ymm0, ymm1
    vpminsw     ymm0, ymm0, [rel pw_1023_y]
    vextracti128 xm3, ymm0, 1

    ; Luma top (0, 1) + bot (4, 5) — 16 x 32-byte AVX2 stores
    mov         t0q, [rsp + S_DESTY]
    mov         t1q, [rsp + S_LSY]
    lea         t2q, [t1q + t1q*2]
    vpbroadcastw xm1, xm0
    vpsrldq     xm2, xm0, 2
    vpbroadcastw xm2, xm2
    vinserti128 ymm1, ymm1, xm2, 1
    SPLAT_HORIZ_8ROWS ymm1
    lea         t0q, [t3q + t1q*4]
    vpbroadcastw xm1, xm3
    vpsrldq     xm2, xm3, 2
    vpbroadcastw xm2, xm2
    vinserti128 ymm1, ymm1, xm2, 1
    SPLAT_HORIZ_8ROWS ymm1
    add         qword [rsp + S_DESTY], 32

    ; Chroma U (2, 6) — sequential 8-row SSE2 stores (<=8 LFBs)
    mov         t1q, [rsp + S_LSC]
    lea         t2q, [t1q + t1q*2]
    mov         t0q, [rsp + S_DESTU]
    vpsrldq     xm1, xm0, 4
    vpbroadcastw xm1, xm1
    SPLAT_VERT1_8ROWS xm1
    lea         t0q, [t3q + t1q*4]
    vpsrldq     xm1, xm3, 4
    vpbroadcastw xm1, xm1
    SPLAT_VERT1_8ROWS xm1
    add         qword [rsp + S_DESTU], 16

    ; Chroma V (3, 7)
    mov         t0q, [rsp + S_DESTV]
    vpsrldq     xm1, xm0, 6
    vpbroadcastw xm1, xm1
    SPLAT_VERT1_8ROWS xm1
    lea         t0q, [t3q + t1q*4]
    vpsrldq     xm1, xm3, 6
    vpbroadcastw xm1, xm1
    SPLAT_VERT1_8ROWS xm1
    add         qword [rsp + S_DESTV], 16

    dec         dword [rsp + S_XREM]
    jmp         .mb_loop

.output_mixed:
    vmovdqa     [rsp + S_DCBUF], xm0
    mov         [rowq + OFF_LAST_DC + 0], dc0d
    mov         [rowq + OFF_LAST_DC + 4], dc1d
    mov         [rowq + OFF_LAST_DC + 8], dc2d

    MIXED_PAIR_HORIZ [rsp + S_DESTY], 0, [rsp + S_LSY], 0, 1
    MIXED_PAIR_HORIZ [rsp + S_DESTY], 1, [rsp + S_LSY], 4, 5
    MIXED_PAIR_VERT  [rsp + S_DESTU],    [rsp + S_LSC], 2, 6
    MIXED_PAIR_VERT  [rsp + S_DESTV],    [rsp + S_LSC], 3, 7

    add         qword [rsp + S_DESTY], 32
    add         qword [rsp + S_DESTU], 16
    add         qword [rsp + S_DESTV], 16
    mov         dc0d, [rowq + OFF_LAST_DC + 0]
    mov         dc1d, [rowq + OFF_LAST_DC + 4]
    mov         dc2d, [rowq + OFF_LAST_DC + 8]
    dec         dword [rsp + S_XREM]
    jmp         .mb_loop

%else
    ; 4:4:4: 12 blocks (Y,Y, U,U, V,V, Y,Y, U,U, V,V) -> DCs packed in xm0 + xm4
    DNX_DECODE_BLK  0, 6, 1, 0, 0
    DNX_DECODE_BLK  1, 6, 0, 0, 1
    DNX_DECODE_BLK  2, 7, 1, 0, 2
    DNX_DECODE_BLK  3, 7, 0, 0, 3
    DNX_DECODE_BLK  4, 8, 1, 0, 4
    DNX_DECODE_BLK  5, 8, 0, 0, 5
    DNX_DECODE_BLK  6, 6, 1, 0, 6
    DNX_DECODE_BLK  7, 6, 0, 0, 7
    DNX_DECODE_BLK  8, 7, 1, 4, 0
    DNX_DECODE_BLK  9, 7, 0, 4, 1
    DNX_DECODE_BLK 10, 8, 1, 4, 2
    DNX_DECODE_BLK 11, 8, 1, 4, 3

    test    acmaskd, acmaskd
    jnz     .output_mixed

    ; === ALL-DC 4:4:4 FAST PATH (ALL 6 pairs horizontal 32-byte AVX2, zero STLF!) ===
    vpmovsxwd   ymm0, xm0
    vpaddd      ymm0, ymm0, [rel pd_4_y]
    vpsrad      ymm0, ymm0, 3
    vpackssdw   ymm0, ymm0, ymm0
    vpxor       ymm5, ymm5, ymm5
    vpmaxsw     ymm0, ymm0, ymm5
    vpminsw     ymm0, ymm0, [rel pw_1023_y]
    vextracti128 xm3, ymm0, 1              ; xm0=[v0,v1,v2,v3], xm3=[v4,v5,v6,v7]

    vpmovsxwd   xm4, xm4                   ; [dc8,dc9,dc10,dc11]
    vpaddd      xm4, xm4, [rel pd_4_y]
    vpsrad      xm4, xm4, 3
    vpackssdw   xm4, xm4, xm4
    vpmaxsw     xm4, xm4, xm5
    vpminsw     xm4, xm4, [rel pw_1023_y]  ; xm4=[v8,v9,v10,v11,...]

    ; Y top (0, 1) + bot (6, 7)
    mov         t0q, [rsp + S_DESTY]
    mov         t1q, [rsp + S_LSY]
    lea         t2q, [t1q + t1q*2]
    vpbroadcastw xm1, xm0
    vpsrldq     xm2, xm0, 2
    vpbroadcastw xm2, xm2
    vinserti128 ymm1, ymm1, xm2, 1
    SPLAT_HORIZ_8ROWS ymm1
    lea         t0q, [t3q + t1q*4]
    vpsrldq     xm1, xm3, 4
    vpbroadcastw xm1, xm1
    vpsrldq     xm2, xm3, 6
    vpbroadcastw xm2, xm2
    vinserti128 ymm1, ymm1, xm2, 1
    SPLAT_HORIZ_8ROWS ymm1
    add         qword [rsp + S_DESTY], 32

    ; U top (2, 3) + bot (8, 9)
    mov         t1q, [rsp + S_LSC]
    lea         t2q, [t1q + t1q*2]
    mov         t0q, [rsp + S_DESTU]
    vpsrldq     xm1, xm0, 4
    vpbroadcastw xm1, xm1
    vpsrldq     xm2, xm0, 6
    vpbroadcastw xm2, xm2
    vinserti128 ymm1, ymm1, xm2, 1
    SPLAT_HORIZ_8ROWS ymm1
    lea         t0q, [t3q + t1q*4]
    vpbroadcastw xm1, xm4
    vpsrldq     xm2, xm4, 2
    vpbroadcastw xm2, xm2
    vinserti128 ymm1, ymm1, xm2, 1
    SPLAT_HORIZ_8ROWS ymm1
    add         qword [rsp + S_DESTU], 32

    ; V top (4, 5) + bot (10, 11)
    mov         t0q, [rsp + S_DESTV]
    vpbroadcastw xm1, xm3
    vpsrldq     xm2, xm3, 2
    vpbroadcastw xm2, xm2
    vinserti128 ymm1, ymm1, xm2, 1
    SPLAT_HORIZ_8ROWS ymm1
    lea         t0q, [t3q + t1q*4]
    vpsrldq     xm1, xm4, 4
    vpbroadcastw xm1, xm1
    vpsrldq     xm2, xm4, 6
    vpbroadcastw xm2, xm2
    vinserti128 ymm1, ymm1, xm2, 1
    SPLAT_HORIZ_8ROWS ymm1
    add         qword [rsp + S_DESTV], 32

    dec         dword [rsp + S_XREM]
    jmp         .mb_loop

.output_mixed:
    vmovdqa     [rsp + S_DCBUF], xm0
    vmovq       [rsp + S_DCBUF + 16], xm4
    mov         [rowq + OFF_LAST_DC + 0], dc0d
    mov         [rowq + OFF_LAST_DC + 4], dc1d
    mov         [rowq + OFF_LAST_DC + 8], dc2d

    MIXED_PAIR_HORIZ [rsp + S_DESTY], 0, [rsp + S_LSY],  0,  1
    MIXED_PAIR_HORIZ [rsp + S_DESTY], 1, [rsp + S_LSY],  6,  7
    MIXED_PAIR_HORIZ [rsp + S_DESTU], 0, [rsp + S_LSC],  2,  3
    MIXED_PAIR_HORIZ [rsp + S_DESTU], 1, [rsp + S_LSC],  8,  9
    MIXED_PAIR_HORIZ [rsp + S_DESTV], 0, [rsp + S_LSC],  4,  5
    MIXED_PAIR_HORIZ [rsp + S_DESTV], 1, [rsp + S_LSC], 10, 11

    add         qword [rsp + S_DESTY], 32
    add         qword [rsp + S_DESTU], 32
    add         qword [rsp + S_DESTV], 32
    mov         dc0d, [rowq + OFF_LAST_DC + 0]
    mov         dc1d, [rowq + OFF_LAST_DC + 4]
    mov         dc2d, [rowq + OFF_LAST_DC + 8]
    dec         dword [rsp + S_XREM]
    jmp         .mb_loop
%endif

; === Cold AC dispatch stubs (keeps DC fast path 100% straight-line!) ===
%if %2 == 0
.ac_blk_0:
    mov     t4d, 0
    mov     t5d, OFF_LUMA_Q
    call    .decode_ac
    jmp     .after_blk_0
.ac_blk_1:
    mov     t4d, 1
    mov     t5d, OFF_LUMA_Q
    call    .decode_ac
    jmp     .after_blk_1
.ac_blk_2:
    mov     t4d, 2
    mov     t5d, OFF_CHROMA_Q
    call    .decode_ac
    jmp     .after_blk_2
.ac_blk_3:
    mov     t4d, 3
    mov     t5d, OFF_CHROMA_Q
    call    .decode_ac
    jmp     .after_blk_3
.ac_blk_4:
    mov     t4d, 4
    mov     t5d, OFF_LUMA_Q
    call    .decode_ac
    jmp     .after_blk_4
.ac_blk_5:
    mov     t4d, 5
    mov     t5d, OFF_LUMA_Q
    call    .decode_ac
    jmp     .after_blk_5
.ac_blk_6:
    mov     t4d, 6
    mov     t5d, OFF_CHROMA_Q
    call    .decode_ac
    jmp     .after_blk_6
.ac_blk_7:
    mov     t4d, 7
    mov     t5d, OFF_CHROMA_Q
    call    .decode_ac
    jmp     .after_blk_7
%else
.ac_blk_0:
    mov     t4d, 0
    mov     t5d, OFF_LUMA_Q
    call    .decode_ac
    jmp     .after_blk_0
.ac_blk_1:
    mov     t4d, 1
    mov     t5d, OFF_LUMA_Q
    call    .decode_ac
    jmp     .after_blk_1
.ac_blk_2:
    mov     t4d, 2
    mov     t5d, OFF_CHROMA_Q
    call    .decode_ac
    jmp     .after_blk_2
.ac_blk_3:
    mov     t4d, 3
    mov     t5d, OFF_CHROMA_Q
    call    .decode_ac
    jmp     .after_blk_3
.ac_blk_4:
    mov     t4d, 4
    mov     t5d, OFF_CHROMA_Q
    call    .decode_ac
    jmp     .after_blk_4
.ac_blk_5:
    mov     t4d, 5
    mov     t5d, OFF_CHROMA_Q
    call    .decode_ac
    jmp     .after_blk_5
.ac_blk_6:
    mov     t4d, 6
    mov     t5d, OFF_LUMA_Q
    call    .decode_ac
    jmp     .after_blk_6
.ac_blk_7:
    mov     t4d, 7
    mov     t5d, OFF_LUMA_Q
    call    .decode_ac
    jmp     .after_blk_7
.ac_blk_8:
    mov     t4d, 8
    mov     t5d, OFF_CHROMA_Q
    call    .decode_ac
    jmp     .after_blk_8
.ac_blk_9:
    mov     t4d, 9
    mov     t5d, OFF_CHROMA_Q
    call    .decode_ac
    jmp     .after_blk_9
.ac_blk_10:
    mov     t4d, 10
    mov     t5d, OFF_CHROMA_Q
    call    .decode_ac
    jmp     .after_blk_10
.ac_blk_11:
    mov     t4d, 11
    mov     t5d, OFF_CHROMA_Q
    call    .decode_ac
    jmp     .after_blk_11
%endif

; === Shared zero-spill AC decoder subroutine ===
; In: t4d = blk_idx (0..11), t5d = q_off (OFF_LUMA_Q or OFF_CHROMA_Q)
; Out: returns with bitposd in 0..7 (>=57 valid bits)
align 16
.decode_ac:
    bts     acmaskd, t4d
    shl     t4d, 7
    add     t4q, rowq                      ; blkq = &row->blocks[n][0]
    add     t5q, rowq                      ; qq   = &row->luma_q or chroma_q
    xor     t3d, t3d                       ; i = 0
    DNX_REFILL
.ac_loop:
    mov     t0q, bbq
    shr     t0q, 53
    movzx   t0d, word [lutq + t0q*2]       ; ac_lut[bb >> 53]
    mov     t1d, t0d
    and     t1d, 0xF
    jz      .ac_sub
.ac_have:
    shlx    bbq, bbq, t1q
    add     bitposd, t1d
    mov     t2q, bbq
    sar     t2q, 63                        ; sign = -1 or 0
    add     bbq, bbq                       ; bb <<= 1
    inc     bitposd
    mov     t1d, t0d
    shr     t1d, 8                         ; level
    test    t0b, 0x10                      ; flags & 1 (index_bits == 6)
    jnz     .ac_ext
    test    t0b, 0x20                      ; flags & 2 (run)
    jnz     .ac_run
.ac_after_run:
    inc     t3d
    cmp     t3d, 63
    ja      .ac_err_tex
    imul    t1d, dword [t5q + t3q*8]
    add     t1d, dword [t5q + t3q*8 + 4]
    sar     t1d, %3
    xor     t1d, t2d
    sub     t1d, t2d
    movzx   t0d, byte [lutq + t3q + OFF_SCANTABLE]
    mov     word [t4q + t0q*2], t1w
    ; Fast 4-bit EOB check BEFORE refilling (>= 5 valid bits guaranteed)
    mov     t0q, bbq
    shr     t0q, 60
    cmp     t0d, 0xB
    je      .ac_done
    cmp     bitposd, 27
    jb      .ac_loop
    DNX_REFILL
    jmp     .ac_loop

.ac_done:
    shl     bbq, 4
    add     bitposd, 4
    DNX_REFILL
    ret

.ac_sub:
    test    t0b, 0x80
    jnz     .ac_err_vlc
    shl     bbq, 11
    add     bitposd, 11
    shr     t0d, 3                         ; sub_idx << 5
    mov     t1q, bbq
    shr     t1q, 59                        ; top 5 bits
    add     t0d, t1d
    movzx   t0d, word [lutq + t0q*2 + OFF_ACSUBLUT]
    mov     t1d, t0d
    and     t1d, 0xF
    jz      .ac_err_vlc
    jmp     .ac_have

.ac_ext:
    test    t0b, 0x20
    jnz     .ac_ext_run
    mov     t0q, bbq
    shr     t0q, 58
    shl     bbq, 6
    add     bitposd, 6
    shl     t0d, 7
    add     t1d, t0d
    jmp     .ac_after_run

.ac_ext_run:
    mov     t0q, bbq
    shr     t0q, 58
    shl     bbq, 6
    add     bitposd, 6
    shl     t0d, 7
    add     t1d, t0d
    ; fall through to .ac_run

.ac_run:
    mov     t0q, bbq
    shr     t0q, 54
    movzx   t0d, word [lutq + t0q*2 + OFF_RUNLUT] ; (run << 8) | rbits
    test    t0b, t0b
    jz      .ac_err_vlc
    shlx    bbq, bbq, t0q                  ; bits [5:0] == rbits (1..10)
    add     bitposd, t0d                   ; low byte = bitposd + rbits (< 64)
    shr     t0d, 8                         ; run (1..62)
    and     bitposd, 0xFF
    add     t3d, t0d
    jmp     .ac_after_run

.ac_err_tex:
    add     rsp, 8                         ; discard local call return addr
    sub     t4q, rowq
    shr     t4d, 7                         ; recover blk_idx
    mov     [rsp + S_ERRBLK], t4d
    mov     [rsp + S_ERRIDX], t3d
    jmp     .err_exit

.ac_err_vlc:
    add     rsp, 8                         ; discard local call return addr
.err_vlc:
    mov     dword [rsp + S_ERRBLK], 0
    mov     dword [rsp + S_ERRIDX], 0
.err_exit:
    ; Normalize pq/bitposd cleanly on error
    mov     t0d, bitposd
    shr     t0d, 3
    add     pq, t0q
    and     bitposd, 7
    mov     t0q, [rsp + S_ST]
    mov     [t0q + ST_P], pq
    mov     [t0q + ST_BITPOS], bitposd
    mov     t1d, [rsp + S_XREM]
    mov     [t0q + ST_XREM], t1d
    mov     t1d, [rsp + S_ERRBLK]
    mov     [t0q + ST_ERRBLK], t1d
    mov     t1d, [rsp + S_ERRIDX]
    mov     [t0q + ST_ERRIDX], t1d
    mov     [rowq + OFF_LAST_DC + 0], dc0d
    mov     [rowq + OFF_LAST_DC + 4], dc1d
    mov     [rowq + OFF_LAST_DC + 8], dc2d
    vzeroupper
    mov     eax, -1
    RET

.done:
    mov     t0q, [rsp + S_ST]
    mov     [t0q + ST_P], pq
    mov     [t0q + ST_BITPOS], bitposd
    mov     t1d, [rsp + S_XREM]
    mov     [t0q + ST_XREM], t1d
    mov     t1q, [rsp + S_DESTY]
    mov     [t0q + ST_DESTY], t1q
    mov     t1q, [rsp + S_DESTU]
    mov     [t0q + ST_DESTU], t1q
    mov     t1q, [rsp + S_DESTV]
    mov     [t0q + ST_DESTV], t1q
    mov     [rowq + OFF_LAST_DC + 0], dc0d
    mov     [rowq + OFF_LAST_DC + 4], dc1d
    mov     [rowq + OFF_LAST_DC + 8], dc2d
    vzeroupper
    xor     eax, eax
    RET
%endmacro

DNXHD_DECODE_RUN_10 hqx, 0, 6
DNXHD_DECODE_RUN_10 444, 1, 6
DNXHD_DECODE_RUN_10 std, 0, 4

%endif ; ARCH_X86_64 && HAVE_AVX2_EXTERNAL
