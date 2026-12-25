;*****************************************************************************
;* x86-optimized functions for nlmeans filter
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

%if HAVE_AVX2_EXTERNAL && ARCH_X86_64

SECTION_RODATA 64

%if HAVE_AVX512_EXTERNAL
z_idx_s02:  dd 0, 0, 0, 0,  3,  3,  3,  3,  0, 0, 0, 0, 11, 11, 11, 11
z_idx_7:    times 16 dd 7
z_idx_15:   times 16 dd 15
z_perm_lo:  dd  0, 16,  1, 17,  2, 18,  3, 19,  4, 20,  5, 21,  6, 22,  7, 23
z_perm_hi:  dd  8, 24,  9, 25, 10, 26, 11, 27, 12, 28, 13, 29, 14, 30, 15, 31
tail_masks: dw 0x0000, 0x0001, 0x0003, 0x0007, 0x000f, 0x001f, 0x003f, 0x007f
            dw 0x00ff, 0x01ff, 0x03ff, 0x07ff, 0x0fff, 0x1fff, 0x3fff, 0x7fff
%endif

pd_3:       times 8 dd 3
pd_7:       times 8 dd 7

; Overlapping mask table: tail_mask_avx2 + (8 - rem)*4 yields `rem` x -1 then (8-rem) x 0
tail_mask_avx2: times 8 dd -1
                times 8 dd 0

SECTION .text

; void ff_compute_safe_ssd_integral_image(uint32_t *dst, ptrdiff_t dst_linesize_32,
;                                         const uint8_t *s1, ptrdiff_t linesize1,
;                                         const uint8_t *s2, ptrdiff_t linesize2,
;                                         int w, int h);
;
; Exact telescoping recurrence (mod 2^32):
;   R(x)   = R(-1) + sum_{i=0..x} (s1[i] - s2[i])^2,  R(-1) = dst[-1] - dst_top[-1]
;   dst[x] = dst_top[x] + R(x)
; Even/odd pair-sum decomposition via vpmaddwd cuts prefix-sum width in half.

%macro SSD_II_16PX_AVX2 1 ; byte_off (0 or 16)
    vpmovzxbw   m0, [s1q + %1]
    vpmovzxbw   m1, [s2q + %1]
    vpsubw      m0, m0, m1
    vpmaddwd    m1, m0, m0             ; 8 x (d[2k]^2 + d[2k+1]^2)
    vpmullw     m0, m0, m0             ; 16 x d[i]^2 (uint16 <= 65025)
    vpsrld      m0, m0, 16             ; 8 x d[2k+1]^2

    vpslldq     m2, m1, 4
    vpaddd      m1, m1, m2
    vpslldq     m2, m1, 8
    vpaddd      m1, m1, m2
    vpermd      m2, m6, m1
    vpblendd    m2, m5, m2, 0xf0
    vpaddd      m1, m1, m2

    vpermd      m3, m7, m1             ; 16-pixel chunk total
    vpaddd      m1, m1, m4             ; O_pref = R + odd prefix sums
    vpaddd      m4, m4, m3             ; R_next = R + PF
    vpsubd      m0, m1, m0             ; E_pref = O_pref - d[2k+1]^2

    vpunpckldq  m2, m0, m1
    vpunpckhdq  m0, m0, m1
    vperm2i128  m1, m2, m0, 0x20       ; [P0..P7]
    vperm2i128  m0, m2, m0, 0x31       ; [P8..PF]

    vpaddd      m1, m1, [dst_topq + (%1)*4]
    vpaddd      m0, m0, [dst_topq + (%1)*4 + 32]
    movu   [dstq + (%1)*4],      m1
    movu   [dstq + (%1)*4 + 32], m0
%endmacro

INIT_YMM avx2
cglobal compute_safe_ssd_integral_image, 6, 12, 8, 0, dst, dstride, s1, ls1, s2, ls2, w, h, dst_top, x, w32, tmp
    mov         wd, r6m
    mov         hd, r7m
    shl   dstrideq, 2
    mov   dst_topq, dstq
    sub   dst_topq, dstrideq
    sub       ls1q, wq
    sub       ls2q, wq
    lea       tmpq, [wq*4]
    sub   dstrideq, tmpq
    mov       w32d, wd
    and       w32d, ~31

    pxor        m5, m5
    mova        m6, [pd_3]
    mova        m7, [pd_7]

.loop_y:
    mov       tmpd, [dstq - 4]
    sub       tmpd, [dst_topq - 4]
    vmovd      xm4, tmpd
    vpbroadcastd m4, xm4
    mov         xd, w32d
    test        xd, xd
    jz .tail16

align 16
.loop_x32:
    SSD_II_16PX_AVX2 0
    SSD_II_16PX_AVX2 16
    add        s1q, 32
    add        s2q, 32
    add   dst_topq, 128
    add       dstq, 128
    sub         xd, 32
    jg .loop_x32

.tail16:
    test        wd, 16
    jz .next_y
    SSD_II_16PX_AVX2 0
    add        s1q, 16
    add        s2q, 16
    add   dst_topq, 64
    add       dstq, 64

.next_y:
    add        s1q, ls1q
    add        s2q, ls2q
    add       dstq, dstrideq
    add   dst_topq, dstrideq
    dec         hd
    jg .loop_y
    RET

%if HAVE_AVX512_EXTERNAL
INIT_ZMM avx512
cglobal compute_safe_ssd_integral_image, 6, 12, 10, 0, dst, dstride, s1, ls1, s2, ls2, w, h, dst_top, x, w32, tmp
    mov         wd, r6m
    mov         hd, r7m
    shl   dstrideq, 2
    mov   dst_topq, dstq
    sub   dst_topq, dstrideq
    sub       ls1q, wq
    sub       ls2q, wq
    lea       tmpq, [wq*4]
    sub   dstrideq, tmpq

    mov       tmpd, 0xf0f0
    kmovw       k1, tmpd
    mov       tmpd, 0xff00
    kmovw       k2, tmpd
    mova        m5, [z_idx_s02]
    mova        m6, [z_idx_7]
    mova        m7, [z_idx_15]
    mova        m8, [z_perm_lo]
    mova        m9, [z_perm_hi]

    mov       w32d, wd
    and       w32d, ~31

.loop_y:
    mov       tmpd, [dstq - 4]
    sub       tmpd, [dst_topq - 4]
    vpbroadcastd m4, tmpd
    mov         xd, w32d
    test        xd, xd
    jz .tail16

align 16
.loop_x32:
    vpmovzxbw   m0, [s1q]              ; 32 x uint16
    vpmovzxbw   m1, [s2q]              ; 32 x uint16
    vpsubw      m0, m0, m1             ; 32 x d in [-255..255]
    vpmaddwd    m1, m0, m0             ; 16 x (d[2k]^2 + d[2k+1]^2)
    vpmullw     m0, m0, m0             ; 32 x d[i]^2 (uint16)
    vpsrld      m0, m0, 16             ; 16 x d[2k+1]^2

    ; 16-element prefix sum on pair sums m1 (32 pixels)
    vpslldq     m2, m1, 4
    vpaddd      m1, m1, m2
    vpslldq     m2, m1, 8
    vpaddd      m1, m1, m2
    vpermd  m2{k1}{z}, m5, m1
    vpaddd      m1, m1, m2
    vpermd  m2{k2}{z}, m6, m1
    vpaddd      m1, m1, m2

    vpermd      m3, m7, m1             ; 32-pixel total
    vpaddd      m1, m1, m4             ; O_pref
    vpaddd      m4, m4, m3             ; R_next
    vpsubd      m0, m1, m0             ; E_pref

    mova        m2, m0
    mova        m3, m0
    vpermt2d    m2, m8, m1             ; [P0..P15]
    vpermt2d    m3, m9, m1             ; [P16..P31]

    vpaddd      m2, m2, [dst_topq]
    vpaddd      m3, m3, [dst_topq + 64]
    vmovdqu32 [dstq],      m2
    vmovdqu32 [dstq + 64], m3

    add        s1q, 32
    add        s2q, 32
    add   dst_topq, 128
    add       dstq, 128
    sub         xd, 32
    jg .loop_x32

.tail16:
    test        wd, 16
    jz .next_y
    vpmovzxbw  ym0, [s1q]
    vpmovzxbw  ym1, [s2q]
    vpsubw     ym0, ym0, ym1
    vpmullw    ym0, ym0, ym0
    vpmovzxwd   m0, ym0

    vpslldq     m1, m0, 4
    vpaddd      m0, m0, m1
    vpslldq     m1, m0, 8
    vpaddd      m0, m0, m1
    vpermd  m1{k1}{z}, m5, m0
    vpaddd      m0, m0, m1
    vpermd  m1{k2}{z}, m6, m0
    vpaddd      m0, m0, m1

    vpaddd      m0, m0, m4
    vpaddd      m0, m0, [dst_topq]
    vmovdqu32 [dstq], m0
    add        s1q, 16
    add        s2q, 16
    add   dst_topq, 64
    add       dstq, 64

.next_y:
    add        s1q, ls1q
    add        s2q, ls2q
    add       dstq, dstrideq
    add   dst_topq, dstrideq
    dec         hd
    jg .loop_y
    RET
%endif

; void ff_compute_weights_line(const uint32_t *const iia,
;                              const uint32_t *const iib,
;                              const uint32_t *const iid,
;                              const uint32_t *const iie,
;                              const uint8_t *const src,
;                              float *total,
;                              float *sum,
;                              const float *const lut,
;                              ptrdiff_t max,
;                              ptrdiff_t startx, ptrdiff_t endx);

%macro COMPUTE_WEIGHTS_LINE_AVX2 0
; Uses only 6 YMM regs (m0..m5) -> ZERO Win64 callee-saved XMM saves/restores!
cglobal compute_weights_line, 8, 13, 6, 0, iia, iib, iid, iie, src, total, sum, lut, x, endx, t0, t1, maxd_r
    mov         xq, r9m
    mov      endxq, r10m
    cmp         xq, endxq
    jge .done

    vpbroadcastd m4, r8m
    sub      endxq, 8
    cmp         xq, endxq
    jg .tail_scalar_enter

    vpcmpeqd    m5, m5, m5

align 16
.loop8:
    movu        m0, [iieq + xq*4]
    psubd       m0, [iidq + xq*4]
    psubd       m0, [iibq + xq*4]
    paddd       m0, [iiaq + xq*4]
    pminud      m0, m4
    mova        m3, m5
    vgatherdps  m1, [lutq + m0*4], m3

    pmovzxbd    m0, [srcq + xq]
    cvtdq2ps    m0, m0
%if cpuflag(fma3)
    vfmadd213ps m0, m1, [sumq + xq*4]
%else
    mulps       m0, m1
    addps       m0, [sumq + xq*4]
%endif
    addps       m1, [totalq + xq*4]
    movups [totalq + xq*4], m1
    movups [sumq   + xq*4], m0

    add         xq, 8
    cmp         xq, endxq
    jle .loop8

    ; 1..7 remaining pixels (we ran >= 1 full 8px iter so [srcq + endx - 8] is 100% in-bounds!)
    add      endxq, 8
    mov        t0q, endxq
    sub        t0q, xq                 ; rem in 0..7
    jz .done

    neg        t0q
    lea        t1q, [tail_mask_avx2 + 32]
    movu        m5, [t1q + t0q*4]      ; rem x -1, (8-rem) x 0

    vpmaskmovd  m0, m5, [iieq + xq*4]
    vpmaskmovd  m1, m5, [iidq + xq*4]
    psubd       m0, m1
    vpmaskmovd  m1, m5, [iibq + xq*4]
    psubd       m0, m1
    vpmaskmovd  m1, m5, [iiaq + xq*4]
    paddd       m0, m1
    pminud      m0, m4
    mova        m3, m5
    vxorps      m1, m1, m1
    vgatherdps  m1, [lutq + m0*4], m3

    ; Load rem bytes safely from [srcq + endx - 8] and shift down by (8 - rem) bytes
    ; t0q = -rem -> (8 + t0q) = 8 - rem in 1..7
    mov        t1q, [srcq + endxq - 8]
    add        t0d, 8                  ; 8 - rem
    shl        t0d, 3                  ; (8 - rem) * 8 bits
    ; Shift right without clobbering rcx (iia): use ror/shrx? No BMI2 needed: use XMM psrlq!
    vmovq      xm0, t1q
    vmovd      xm2, t0d
    vpsrlq     xm0, xm0, xm2
    pmovzxbd    m0, xm0
    cvtdq2ps    m0, m0

    vmaskmovps  m2, m5, [sumq + xq*4]
%if cpuflag(fma3)
    vfmadd231ps m2, m0, m1
%else
    mulps       m0, m1
    addps       m2, m0
%endif
    vmaskmovps  m3, m5, [totalq + xq*4]
    addps       m1, m3
    vmaskmovps [totalq + xq*4], m5, m1
    vmaskmovps [sumq   + xq*4], m5, m2
    RET

.tail_scalar_enter:
    add      endxq, 8
    vmovd  maxd_rd, xm4
    vpxor      xm3, xm3, xm3

.tail_scalar:
    mov        t0d, [iieq + xq*4]
    sub        t0d, [iidq + xq*4]
    sub        t0d, [iibq + xq*4]
    add        t0d, [iiaq + xq*4]
    cmp        t0d, maxd_rd
    cmova      t0d, maxd_rd
    vmovss     xm1, [lutq + t0q*4]
    movzx      t1d, byte [srcq + xq]
    vcvtsi2ss  xm0, xm3, t1d
%if cpuflag(fma3)
    vfmadd213ss xm0, xm1, [sumq + xq*4]
%else
    vmulss     xm0, xm0, xm1
    vaddss     xm0, xm0, [sumq + xq*4]
%endif
    vaddss     xm1, xm1, [totalq + xq*4]
    vmovss [totalq + xq*4], xm1
    vmovss [sumq   + xq*4], xm0
    inc         xq
    cmp         xq, endxq
    jl .tail_scalar

.done:
    RET
%endmacro

INIT_YMM avx2
COMPUTE_WEIGHTS_LINE_AVX2

%if HAVE_FMA3_EXTERNAL
INIT_YMM avx2, fma3
COMPUTE_WEIGHTS_LINE_AVX2
%endif

%if HAVE_AVX512_EXTERNAL
; Uses only 5 ZMM regs (m0..m4) -> ZERO Win64 callee-saved XMM saves/restores!
INIT_ZMM avx512
cglobal compute_weights_line, 8, 12, 5, 0, iia, iib, iid, iie, src, total, sum, lut, x, endx, rem, tmp
    mov         xq, r9m
    mov      endxq, r10m
    cmp         xq, endxq
    jge .done

    vpbroadcastd m4, r8m
    sub      endxq, 16
    cmp         xq, endxq
    jg .tail_enter

align 16
.loop16:
    vmovdqu32   m0, [iieq + xq*4]
    vpsubd      m0, m0, [iidq + xq*4]
    vpsubd      m0, m0, [iibq + xq*4]
    vpaddd      m0, m0, [iiaq + xq*4]
    vpminud     m0, m0, m4
    kxnorw      k1, k1, k1
    vgatherdps  m1{k1}, [lutq + m0*4]

    vpmovzxbd   m0, [srcq + xq]
    vcvtdq2ps   m0, m0
    vfmadd213ps m0, m1, [sumq + xq*4]
    vaddps      m1, m1, [totalq + xq*4]
    vmovups [totalq + xq*4], m1
    vmovups [sumq   + xq*4], m0

    add         xq, 16
    cmp         xq, endxq
    jle .loop16

.tail_enter:
    add      endxq, 16
    mov       remq, endxq
    sub       remq, xq
    jle .done
    lea       tmpq, [tail_masks]
    kmovw       k1, [tmpq + remq*2]
    kmovw       k2, k1

    vmovdqu32 m0{k1}{z}, [iieq + xq*4]
    vpsubd    m0{k1}, m0, [iidq + xq*4]
    vpsubd    m0{k1}, m0, [iibq + xq*4]
    vpaddd    m0{k1}, m0, [iiaq + xq*4]
    vpminud   m0{k1}, m0, m4
    vgatherdps m1{k2}, [lutq + m0*4]

    vpmovzxbd m0{k1}{z}, [srcq + xq]
    vcvtdq2ps   m0, m0
    vfmadd213ps m0{k1}, m1, [sumq + xq*4]
    vaddps      m1{k1}, m1, [totalq + xq*4]
    vmovups [totalq + xq*4]{k1}, m1
    vmovups [sumq   + xq*4]{k1}, m0

.done:
    RET
%endif

%endif
