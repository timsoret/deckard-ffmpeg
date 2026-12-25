;******************************************************************************
;* x86-64 AVX2 / AVX-512 texture block decompression (DXT1, DXT5, DXT5YS, RGTC1)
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

; Exact RGB565 -> RGB888 expansion:
;   c5: ((c5 * 526 + 32) >> 6) == (((c5*255+16)/32 + (c5*255+16))/32)
;   c6: ((c6 * 259 + 32) >> 6) == (((c6*255+32)/64 + (c6*255+32))/64)
; Left-align bits to bit 15, pmulhuw by [526, 518, 526, 0], then pavgw.
align 64
pw_565_shl:    times 8 dw 1, 32, 2048, 0
pw_565_mask:   times 8 dw 0xF800, 0xFC00, 0xF800, 0x0000
pw_565_mul:    times 8 dw 526, 518, 526, 0
pw_565_a255:   times 8 dw 0, 0, 0, 510
pw_0_0_0_255:  times 8 dw 0, 0, 0, 255
pw_8000:       times 32 dw 0x8000
pw_aaab:       times 32 dw 0xAAAB
pw_924a:       times 32 dw 0x924A
pw_cccd:       times 32 dw 0xCCCD
pw_128:        times 32 dw 128

; Alpha/RGTC1 8-entry palette weights (exact /7 and /5 via pmulhuw >> 2)
pw_a7_w0:      times 4 dw 7, 0, 6, 5, 4, 3, 2, 1
pw_a7_w1:      times 4 dw 0, 7, 1, 2, 3, 4, 5, 6
pw_a5_w0:      times 4 dw 5, 0, 4, 3, 2, 1, 0, 0
pw_a5_w1:      times 4 dw 0, 5, 1, 2, 3, 4, 0, 0
pw_a5_ff:      times 4 dw 0, 0, 0, 0, 0, 0, 0, 255

; Alpha/RGTC1 48-bit (16 x 3-bit) index unpack
pb_aidx_lo:    times 4 db 2,3, 2,3, 2,3, 2,3, 2,3, 3,4, 3,4, 3,4
pb_aidx_hi:    times 4 db 5,6, 5,6, 5,6, 5,6, 5,6, 6,7, 6,7, 6,7
pw_aidx_shl:   times 4 dw 0x2000, 0x0400, 0x0080, 0x0010, 0x0002, 0x0040, 0x0008, 0x0001

; 2-bit index shift per pixel column (0, 2, 4, 6)
pd_sh0:        times 4 dd 0, 2, 4, 6

; DXT1 / RGTC1 block extraction (1 block in lane 0, or 2 blocks in YMM from broadcast128)
pb_dxt1_1c0c1: times 4 db 0,1,0,1,0,1,0,1, 2,3,2,3,2,3,2,3
pb_dxt1_2c0c1: db 0,1,0,1,0,1,0,1, 2,3,2,3,2,3,2,3
               db 8,9,8,9,8,9,8,9, 10,11,10,11,10,11,10,11
pb_dxt1_1code: times 4 db 4,5,6,7, 4,5,6,7, 4,5,6,7, 4,5,6,7
pb_dxt1_2code: db 4,5,6,7, 4,5,6,7, 4,5,6,7, 4,5,6,7
               db 12,13,14,15, 12,13,14,15, 12,13,14,15, 12,13,14,15

; DXT5 block extraction (16 bytes per block, 1 block per 128-bit lane)
pb_dxt5_c0c1:  times 4 db 8,9,8,9,8,9,8,9, 10,11,10,11,10,11,10,11
pb_dxt5_code:  times 4 db 12,13,14,15, 12,13,14,15, 12,13,14,15, 12,13,14,15
pb_a0_w:       times 4 db 0,-1, 0,-1, 0,-1, 0,-1, 0,-1, 0,-1, 0,-1, 0,-1
pb_a1_w:       times 4 db 1,-1, 1,-1, 1,-1, 1,-1, 1,-1, 1,-1, 1,-1, 1,-1

; RGTC1 2-block extraction from vbroadcasti128 (block 0 at 0..7, block 1 at 8..15)
pb_rgtc2_a0:   db 0,-1, 0,-1, 0,-1, 0,-1, 0,-1, 0,-1, 0,-1, 0,-1
               db 8,-1, 8,-1, 8,-1, 8,-1, 8,-1, 8,-1, 8,-1, 8,-1
pb_rgtc2_a1:   db 1,-1, 1,-1, 1,-1, 1,-1, 1,-1, 1,-1, 1,-1, 1,-1
               db 9,-1, 9,-1, 9,-1, 9,-1, 9,-1, 9,-1, 9,-1, 9,-1
pb_rgtc2_lo:   db 2,3, 2,3, 2,3, 2,3, 2,3, 3,4, 3,4, 3,4
               db 10,11, 10,11, 10,11, 10,11, 10,11, 11,12, 11,12, 11,12
pb_rgtc2_hi:   db 5,6, 5,6, 5,6, 5,6, 5,6, 6,7, 6,7, 6,7
               db 13,14, 13,14, 13,14, 13,14, 13,14, 14,15, 14,15, 14,15

; Alpha row broadcast into byte 3 of each RGBA pixel
pb_alpha_r0:   times 4 db -1,-1,-1,0,  -1,-1,-1,1,  -1,-1,-1,2,  -1,-1,-1,3
pb_alpha_r1:   times 4 db -1,-1,-1,4,  -1,-1,-1,5,  -1,-1,-1,6,  -1,-1,-1,7
pb_alpha_r2:   times 4 db -1,-1,-1,8,  -1,-1,-1,9,  -1,-1,-1,10, -1,-1,-1,11
pb_alpha_r3:   times 4 db -1,-1,-1,12, -1,-1,-1,13, -1,-1,-1,14, -1,-1,-1,15

; YCoCg luma row broadcast to uint16 pairs [y0,y0, y1,y1, y2,y2, y3,y3]
pb_y_r0:       times 4 db 0,-1,0,-1,   1,-1,1,-1,   2,-1,2,-1,   3,-1,3,-1
pb_y_r1:       times 4 db 4,-1,4,-1,   5,-1,5,-1,   6,-1,6,-1,   7,-1,7,-1
pb_y_r2:       times 4 db 8,-1,8,-1,   9,-1,9,-1,   10,-1,10,-1, 11,-1,11,-1
pb_y_r3:       times 4 db 12,-1,12,-1, 13,-1,13,-1, 14,-1,14,-1, 15,-1,15,-1

; Interleave packed [R0,G0,R1,G1,R2,G2,R3,G3, B0,A0,B1,A1,B2,A2,B3,A3] -> RGBAx4
pb_rgba_int:   times 4 db 0,1,8,9, 2,3,10,11, 4,5,12,13, 6,7,14,15

; YCoCg scale reciprocal LUT: ceil(32768 / s) for s = 1..32
; Exact for x in [-128..127]: ((|x| << 1) * inv15[s-1]) >> 16 == |x| / s
pw_inv15:      dw 32768, 16384, 10923,  8192,  6554,  5462,  4682,  4096
               dw  3641,  3277,  2979,  2731,  2521,  2341,  2185,  2048
               dw  1928,  1821,  1725,  1639,  1561,  1490,  1425,  1366
               dw  1311,  1261,  1214,  1171,  1130,  1093,  1058,  1024

; Split byte LUTs for AVX2 pshufb lookup of inv15[0..31]
align 32
pb_inv15_lo0:  times 2 db 0x00,0x00,0xAB,0x00,0x9A,0x56,0x4A,0x00,0x39,0xCD,0xA3,0xAB,0xD9,0x25,0x89,0x00
pb_inv15_lo1:  times 2 db 0x88,0x1D,0xBD,0x67,0x19,0xD2,0x91,0x56,0x1F,0xED,0xBE,0x93,0x6A,0x45,0x22,0x00
pb_inv15_hi0:  times 2 db 0x80,0x40,0x2A,0x20,0x19,0x15,0x12,0x10,0x0E,0x0C,0x0B,0x0A,0x09,0x09,0x08,0x08
pb_inv15_hi1:  times 2 db 0x07,0x07,0x06,0x06,0x06,0x05,0x05,0x05,0x05,0x04,0x04,0x04,0x04,0x04,0x04,0x04

; Extract s0,s0,s1,s1,s2,s2,s3,s3 from dword-packed [s0,0, s1,0, s2,0, s3,0] into low 8 bytes (AVX2)
align 32
pb_s_dup8:     times 2 db 0,0,4,4,8,8,12,12, -1,-1,-1,-1,-1,-1,-1,-1
; Duplicate s0..s3 uint16s to [s0,s0, s1,s1, s2,s2, s3,s3] (AVX-512 vpermw)
align 64
pb_s_dupw:     times 4 db 0,1,0,1, 4,5,4,5, 8,9,8,9, 12,13,12,13
align 32
pb_10:         times 32 db 0x10
pb_80:         times 32 db 0x80

align 64
pd_0000ffff:   times 16 dd 0x0000FFFF
pd_00ff0000:   times 16 dd 0x00FF0000
pd_00ffffff:   times 16 dd 0x00FFFFFF

; ZMM qword broadcast [0,0, 1,1, 2,2, 3,3] for expanding 4 x 8-byte blocks into 4 x 128-bit lanes
align 64
pq_00112233:   dq 0, 0, 1, 1, 2, 2, 3, 3
; ZMM dword transpose for 4x4 gray blocks: row r gets dwords [r, r+4, r+8, r+12]
pd_gray_tr:    dd 0, 4, 8, 12,  1, 5, 9, 13,  2, 6, 10, 14,  3, 7, 11, 15

SECTION .text

;==============================================================================
; Helper macros for AVX2 (YMM = 2 blocks, XMM = 1 block)
;==============================================================================

; Compute DXT1 RGBA palette in %1 (m_pal) from m_c0c1 (%1 = [c0x4, c1x4] uint16).
; Clobbers %2, %3, %4.
; %5 = reg width suffix (xm or ym)
%macro DXT1_MAKE_PAL_AVX2 5
    ; Unsigned c0 > c1 mask -> %4
    vpxor       %2, %1, [pw_8000]
    vpshufd     %3, %2, 0xEE            ; [c1^8000]
    vpshufd     %4, %2, 0x44            ; [c0^8000]
    vpcmpgtw    %4, %4, %3              ; 0xFFFF where c0 > c1

    ; 4-instruction exact RGB565 -> RGB888 (with A = 255)
    vpmullw     %1, %1, [pw_565_shl]
    vpand       %1, %1, [pw_565_mask]
    vpmulhuw    %1, %1, [pw_565_mul]
    vpavgw      %1, %1, [pw_565_a255]   ; %1 = [r0,g0,b0,255, r1,g1,b1,255]

    vpshufd     %2, %1, 0x4E            ; %2 = [r1,g1,b1,255, r0,g0,b0,255]
    ; 4-color mode: c2 = (2*c0 + c1)/3, c3 = (2*c1 + c0)/3
    vpaddw      %3, %1, %1
    vpaddw      %3, %3, %2
    vpmulhuw    %3, %3, [pw_aaab]
    vpsrlw      %3, %3, 1               ; %3 = [c2_gt, c3_gt]

    ; 3-color mode: c2 = (c0 + c1)>>1, c3 = (0,0,0,255)
    vpaddw      %2, %1, %2
    vpsrlw      %2, %2, 1
    vpblendw    %2, %2, [pw_0_0_0_255], 0xF0

    vpblendvb   %3, %2, %3, %4          ; %3 = [c2, c3]
    vpackuswb   %1, %1, %3              ; %1 = [RGBA0, RGBA1, RGBA2, RGBA3]
%endmacro

; Compute DXT5 RGB0 palette (always 4-color mode, A=0) in %1 (%1_c01, %2_c23 in uint16).
; Input: %1 = [c0x4, c1x4] uint16.
; Output: %1 = [r0,g0,b0,0, r1,g1,b1,0] uint16, %2 = [r2,g2,b2,0, r3,g3,b3,0] uint16.
; Clobbers %3.
%macro DXT5_MAKE_PAL16_AVX2 3
    vpmullw     %1, %1, [pw_565_shl]
    vpand       %1, %1, [pw_565_mask]
    vpmulhuw    %1, %1, [pw_565_mul]
    vpxor       %3, %3, %3
    vpavgw      %1, %1, %3              ; %1 = [r0,g0,b0,0, r1,g1,b1,0]
    vpshufd     %3, %1, 0x4E            ; %3 = [c1, c0]
    vpaddw      %2, %1, %1
    vpaddw      %2, %2, %3
    vpmulhuw    %2, %2, [pw_aaab]
    vpsrlw      %2, %2, 1               ; %2 = [c2, c3]
%endmacro

; Compute 8-byte alpha/RGTC1 palette in %1 from a0(%1 uint16x8), a1(%2 uint16x8).
; Clobbers %2, %3, %4, %5.
%macro ALPHA_MAKE_PAL_AVX2 5
    vpcmpgtw    %5, %1, %2              ; a0 > a1 (both in 0..255 -> exact unsigned)
    ; 7-interp mode
    vpmullw     %3, %1, [pw_a7_w0]
    vpmullw     %4, %2, [pw_a7_w1]
    vpaddw      %3, %3, %4
    vpmulhuw    %3, %3, [pw_924a]
    vpsrlw      %3, %3, 2               ; apal_gt (8 x uint16)
    ; 5-interp mode
    vpmullw     %1, %1, [pw_a5_w0]
    vpmullw     %2, %2, [pw_a5_w1]
    vpaddw      %1, %1, %2
    vpmulhuw    %1, %1, [pw_cccd]
    vpsrlw      %1, %1, 2
    vpor        %1, %1, [pw_a5_ff]      ; lane 7 = 255
    ; blend & pack
    vpblendvb   %1, %1, %3, %5
    vpackuswb   %1, %1, %1              ; low 8 bytes of each 128-bit lane = apal[0..7]
%endmacro

; Unpack 16 alpha bytes in %1 using apal(%1), lo_words(%2), hi_words(%3).
; Clobbers %2, %3.
%macro ALPHA_DECODE_AVX2 3
    vpmullw     %2, %2, [pw_aidx_shl]
    vpmullw     %3, %3, [pw_aidx_shl]
    vpsrlw      %2, %2, 13
    vpsrlw      %3, %3, 13
    vpackuswb   %2, %2, %3              ; 16 indices (0..7)
    vpshufb     %1, %1, %2              ; 16 decoded alpha bytes!
%endmacro

; Convert DXT5 uint16 palette %1(c01), %2(c23) into YCoCg-scaled delta palettes:
; Output: %1 = pal_dRG [dR0,dG0, dR1,dG1, dR2,dG2, dR3,dG3] int16
;         %2 = pal_dBA [dB0,255, dB1,255, dB2,255, dB3,255] int16
; Clobbers %3, %4, %5, %6, %7.
%macro DXT5YS_PAL_DELTA_AVX2 7
    vshufps     %3, %1, %2, 0x88        ; [r0,g0, r1,g1, r2,g2, r3,g3]
    vshufps     %4, %1, %2, 0xDD        ; [b0,0, b1,0, b2,0, b3,0]
    vpsrlw      %4, %4, 3               ; s_idx = b >> 3 (0..31) in dwords 0..3
    vpshufb     %4, %4, [pb_s_dup8]     ; low 8 bytes = [s0,s0,s1,s1,s2,s2,s3,s3]

    ; Look up inv15[s] (0..31) via split 16-byte pshufb tables
    vpand       %5, %4, [pb_10]
    vpsllw      %5, %5, 3               ; 0x00 if s<16, 0x80 if s>=16
    vpor        %6, %4, %5              ; i0: 0..15 valid, 16..31 have bit7=1
    vpxor       %7, %4, %5
    vpxor       %7, %7, [pb_80]         ; i1: 0..15 have bit7=1, 16..31 valid

    vmovdqa     %1, [pb_inv15_lo0]
    vpshufb     %1, %1, %6
    vmovdqa     %2, [pb_inv15_lo1]
    vpshufb     %2, %2, %7
    vpor        %1, %1, %2              ; inv_lo bytes

    vmovdqa     %2, [pb_inv15_hi0]
    vpshufb     %2, %2, %6
    vmovdqa     %4, [pb_inv15_hi1]
    vpshufb     %4, %4, %7
    vpor        %2, %2, %4              ; inv_hi bytes
    vpunpcklbw  %1, %1, %2              ; %1 = [inv(s0),inv(s0), inv(s1),inv(s1), ...]

    ; co = (r - 128) / s, cg = (g - 128) / s (truncating toward zero)
    vpsubw      %3, %3, [pw_128]        ; signed (r-128, g-128) in [-128..127]
    vpabsw      %4, %3
    vpaddw      %4, %4, %4              ; |x| << 1
    vpmulhuw    %4, %4, %1              ; |x| / s
    vpsraw      %5, %3, 15
    vpxor       %4, %4, %5
    vpsubw      %3, %4, %5              ; %3 = [co0,cg0, co1,cg1, co2,cg2, co3,cg3]

    ; dR = co - cg, dG = cg -> pal_dRG = m_cocg - (m_cocg >> 16)
    vpsrld      %4, %3, 16              ; [cg0, 0, cg1, 0, cg2, 0, cg3, 0]
    vpsubw      %1, %3, %4              ; %1 = [dR0, dG0, dR1, dG1, dR2, dG2, dR3, dG3]!

    ; dB = -(co + cg), dA = 255
    vpaddw      %2, %3, %4              ; even words = co + cg
    vpxor       %5, %5, %5
    vpsubw      %2, %5, %2              ; even words = -(co + cg)
    vpand       %2, %2, [pd_0000ffff]
    vpor        %2, %2, [pd_00ff0000]   ; %2 = [dB0, 255, dB1, 255, dB2, 255, dB3, 255]!
%endmacro

;==============================================================================
; AVX2 Functions
;==============================================================================

%if HAVE_AVX2_EXTERNAL

INIT_YMM avx2

; int ff_dxt1_block_avx2(uint8_t *dst, ptrdiff_t stride, const uint8_t *block)
cglobal dxt1_block, 3,4,6, dst, stride, block, stride3
    lea         stride3q, [strideq + strideq*2]
    vmovq       xm0, [blockq]
    vpshufb     xm1, xm0, [pb_dxt1_1c0c1]
    vpshufb     xm5, xm0, [pb_dxt1_1code]
    DXT1_MAKE_PAL_AVX2 xm1, xm2, xm3, xm4, xm

    vpsrlvd     xm0, xm5, [pd_sh0]
    vpermilps   xm2, xm1, xm0
    vmovdqu     [dstq], xm2
    vpsrld      xm0, xm0, 8
    vpermilps   xm2, xm1, xm0
    vmovdqu     [dstq + strideq], xm2
    vpsrld      xm0, xm0, 8
    vpermilps   xm2, xm1, xm0
    vmovdqu     [dstq + strideq*2], xm2
    vpsrld      xm0, xm0, 8
    vpermilps   xm2, xm1, xm0
    vmovdqu     [dstq + stride3q], xm2
    mov         eax, 8
    RET

; void ff_dxt1_row_avx2(uint8_t *dst, ptrdiff_t stride, const uint8_t *block, int w_blocks)
cglobal dxt1_row, 4,5,8, dst, stride, block, w, stride3
    lea         stride3q, [strideq + strideq*2]
    vmovdqa     m6, [pb_dxt1_2c0c1]
    vmovdqa     m7, [pd_sh0]
    cmp         wd, 2
    jl .tail1
.loop2:
    vbroadcasti128 m0, [blockq]
    vpshufb     m1, m0, m6
    vpshufb     m5, m0, [pb_dxt1_2code]
    DXT1_MAKE_PAL_AVX2 m1, m2, m3, m4, ym

    vpsrlvd     m0, m5, m7
    vpermilps   m2, m1, m0
    vmovdqu     [dstq], m2
    vpsrld      m0, m0, 8
    vpermilps   m2, m1, m0
    vmovdqu     [dstq + strideq], m2
    vpsrld      m0, m0, 8
    vpermilps   m2, m1, m0
    vmovdqu     [dstq + strideq*2], m2
    vpsrld      m0, m0, 8
    vpermilps   m2, m1, m0
    vmovdqu     [dstq + stride3q], m2

    add         blockq, 16
    add         dstq, 32
    sub         wd, 2
    cmp         wd, 2
    jge .loop2
.tail1:
    test        wd, wd
    jle .done
    vmovq       xm0, [blockq]
    vpshufb     xm1, xm0, xm6
    vpshufb     xm5, xm0, [pb_dxt1_1code]
    DXT1_MAKE_PAL_AVX2 xm1, xm2, xm3, xm4, xm

    vpsrlvd     xm0, xm5, xm7
    vpermilps   xm2, xm1, xm0
    vmovdqu     [dstq], xm2
    vpsrld      xm0, xm0, 8
    vpermilps   xm2, xm1, xm0
    vmovdqu     [dstq + strideq], xm2
    vpsrld      xm0, xm0, 8
    vpermilps   xm2, xm1, xm0
    vmovdqu     [dstq + strideq*2], xm2
    vpsrld      xm0, xm0, 8
    vpermilps   xm2, xm1, xm0
    vmovdqu     [dstq + stride3q], xm2
.done:
    RET

; int ff_dxt5_block_avx2(uint8_t *dst, ptrdiff_t stride, const uint8_t *block)
cglobal dxt5_block, 3,4,8, dst, stride, block, stride3
    lea         stride3q, [strideq + strideq*2]
    vmovdqu     xm0, [blockq]
    ; Alpha palette + 16 alpha bytes -> xm6
    vpshufb     xm6, xm0, [pb_a0_w]
    vpshufb     xm2, xm0, [pb_a1_w]
    ALPHA_MAKE_PAL_AVX2 xm6, xm2, xm3, xm4, xm5
    vpshufb     xm2, xm0, [pb_aidx_lo]
    vpshufb     xm3, xm0, [pb_aidx_hi]
    ALPHA_DECODE_AVX2 xm6, xm2, xm3

    ; Color palette -> xm1
    vpshufb     xm1, xm0, [pb_dxt5_c0c1]
    DXT5_MAKE_PAL16_AVX2 xm1, xm2, xm3
    vpackuswb   xm1, xm1, xm2

    ; Row outputs
    vpshufb     xm5, xm0, [pb_dxt5_code]
    vpsrlvd     xm5, xm5, [pd_sh0]

    vpermilps   xm2, xm1, xm5
    vpshufb     xm3, xm6, [pb_alpha_r0]
    vpor        xm2, xm2, xm3
    vmovdqu     [dstq], xm2

    vpsrld      xm5, xm5, 8
    vpermilps   xm2, xm1, xm5
    vpshufb     xm3, xm6, [pb_alpha_r1]
    vpor        xm2, xm2, xm3
    vmovdqu     [dstq + strideq], xm2

    vpsrld      xm5, xm5, 8
    vpermilps   xm2, xm1, xm5
    vpshufb     xm3, xm6, [pb_alpha_r2]
    vpor        xm2, xm2, xm3
    vmovdqu     [dstq + strideq*2], xm2

    vpsrld      xm5, xm5, 8
    vpermilps   xm2, xm1, xm5
    vpshufb     xm3, xm6, [pb_alpha_r3]
    vpor        xm2, xm2, xm3
    vmovdqu     [dstq + stride3q], xm2

    mov         eax, 16
    RET

; void ff_dxt5_row_avx2(uint8_t *dst, ptrdiff_t stride, const uint8_t *block, int w_blocks)
cglobal dxt5_row, 4,5,9, dst, stride, block, w, stride3
    lea         stride3q, [strideq + strideq*2]
    vmovdqa     m7, [pb_dxt5_c0c1]
    vmovdqa     m8, [pd_sh0]
    cmp         wd, 2
    jl .tail1
.loop2:
    vmovdqu     m0, [blockq]
    vpshufb     m6, m0, [pb_a0_w]
    vpshufb     m2, m0, [pb_a1_w]
    ALPHA_MAKE_PAL_AVX2 m6, m2, m3, m4, m5
    vpshufb     m2, m0, [pb_aidx_lo]
    vpshufb     m3, m0, [pb_aidx_hi]
    ALPHA_DECODE_AVX2 m6, m2, m3

    vpshufb     m1, m0, m7
    DXT5_MAKE_PAL16_AVX2 m1, m2, m3
    vpackuswb   m1, m1, m2

    vpshufb     m5, m0, [pb_dxt5_code]
    vpsrlvd     m5, m5, m8

    vpermilps   m2, m1, m5
    vpshufb     m3, m6, [pb_alpha_r0]
    vpor        m2, m2, m3
    vmovdqu     [dstq], m2

    vpsrld      m5, m5, 8
    vpermilps   m2, m1, m5
    vpshufb     m3, m6, [pb_alpha_r1]
    vpor        m2, m2, m3
    vmovdqu     [dstq + strideq], m2

    vpsrld      m5, m5, 8
    vpermilps   m2, m1, m5
    vpshufb     m3, m6, [pb_alpha_r2]
    vpor        m2, m2, m3
    vmovdqu     [dstq + strideq*2], m2

    vpsrld      m5, m5, 8
    vpermilps   m2, m1, m5
    vpshufb     m3, m6, [pb_alpha_r3]
    vpor        m2, m2, m3
    vmovdqu     [dstq + stride3q], m2

    add         blockq, 32
    add         dstq, 32
    sub         wd, 2
    cmp         wd, 2
    jge .loop2
.tail1:
    test        wd, wd
    jle .done
    vmovdqu     xm0, [blockq]
    vpshufb     xm6, xm0, [pb_a0_w]
    vpshufb     xm2, xm0, [pb_a1_w]
    ALPHA_MAKE_PAL_AVX2 xm6, xm2, xm3, xm4, xm5
    vpshufb     xm2, xm0, [pb_aidx_lo]
    vpshufb     xm3, xm0, [pb_aidx_hi]
    ALPHA_DECODE_AVX2 xm6, xm2, xm3

    vpshufb     xm1, xm0, xm7
    DXT5_MAKE_PAL16_AVX2 xm1, xm2, xm3
    vpackuswb   xm1, xm1, xm2

    vpshufb     xm5, xm0, [pb_dxt5_code]
    vpsrlvd     xm5, xm5, xm8

    vpermilps   xm2, xm1, xm5
    vpshufb     xm3, xm6, [pb_alpha_r0]
    vpor        xm2, xm2, xm3
    vmovdqu     [dstq], xm2

    vpsrld      xm5, xm5, 8
    vpermilps   xm2, xm1, xm5
    vpshufb     xm3, xm6, [pb_alpha_r1]
    vpor        xm2, xm2, xm3
    vmovdqu     [dstq + strideq], xm2

    vpsrld      xm5, xm5, 8
    vpermilps   xm2, xm1, xm5
    vpshufb     xm3, xm6, [pb_alpha_r2]
    vpor        xm2, xm2, xm3
    vmovdqu     [dstq + strideq*2], xm2

    vpsrld      xm5, xm5, 8
    vpermilps   xm2, xm1, xm5
    vpshufb     xm3, xm6, [pb_alpha_r3]
    vpor        xm2, xm2, xm3
    vmovdqu     [dstq + stride3q], xm2
.done:
    RET

; int ff_dxt5ys_block_avx2(uint8_t *dst, ptrdiff_t stride, const uint8_t *block)
cglobal dxt5ys_block, 3,4,10, dst, stride, block, stride3
    lea         stride3q, [strideq + strideq*2]
    vmovdqu     xm0, [blockq]

    ; Y (luma) in alpha channel -> xm8
    vpshufb     xm8, xm0, [pb_a0_w]
    vpshufb     xm2, xm0, [pb_a1_w]
    ALPHA_MAKE_PAL_AVX2 xm8, xm2, xm3, xm4, xm5
    vpshufb     xm2, xm0, [pb_aidx_lo]
    vpshufb     xm3, xm0, [pb_aidx_hi]
    ALPHA_DECODE_AVX2 xm8, xm2, xm3

    ; Color palette -> fused delta palettes xm1 (dRG), xm2 (dBA)
    vpshufb     xm1, xm0, [pb_dxt5_c0c1]
    DXT5_MAKE_PAL16_AVX2 xm1, xm2, xm3
    DXT5YS_PAL_DELTA_AVX2 xm1, xm2, xm3, xm4, xm5, xm6, xm7

    vpshufb     xm9, xm0, [pb_dxt5_code]
    vpsrlvd     xm9, xm9, [pd_sh0]
    vmovdqa     xm7, [pb_rgba_int]

    ; Row 0
    vpermilps   xm3, xm1, xm9
    vpermilps   xm4, xm2, xm9
    vpshufb     xm5, xm8, [pb_y_r0]
    vpaddw      xm3, xm3, xm5
    vpaddw      xm4, xm4, xm5
    vpackuswb   xm3, xm3, xm4
    vpshufb     xm3, xm3, xm7
    vmovdqu     [dstq], xm3

    ; Row 1
    vpsrld      xm9, xm9, 8
    vpermilps   xm3, xm1, xm9
    vpermilps   xm4, xm2, xm9
    vpshufb     xm5, xm8, [pb_y_r1]
    vpaddw      xm3, xm3, xm5
    vpaddw      xm4, xm4, xm5
    vpackuswb   xm3, xm3, xm4
    vpshufb     xm3, xm3, xm7
    vmovdqu     [dstq + strideq], xm3

    ; Row 2
    vpsrld      xm9, xm9, 8
    vpermilps   xm3, xm1, xm9
    vpermilps   xm4, xm2, xm9
    vpshufb     xm5, xm8, [pb_y_r2]
    vpaddw      xm3, xm3, xm5
    vpaddw      xm4, xm4, xm5
    vpackuswb   xm3, xm3, xm4
    vpshufb     xm3, xm3, xm7
    vmovdqu     [dstq + strideq*2], xm3

    ; Row 3
    vpsrld      xm9, xm9, 8
    vpermilps   xm3, xm1, xm9
    vpermilps   xm4, xm2, xm9
    vpshufb     xm5, xm8, [pb_y_r3]
    vpaddw      xm3, xm3, xm5
    vpaddw      xm4, xm4, xm5
    vpackuswb   xm3, xm3, xm4
    vpshufb     xm3, xm3, xm7
    vmovdqu     [dstq + stride3q], xm3

    mov         eax, 16
    RET

; void ff_dxt5ys_row_avx2(uint8_t *dst, ptrdiff_t stride, const uint8_t *block, int w_blocks)
cglobal dxt5ys_row, 4,5,11, dst, stride, block, w, stride3
    lea         stride3q, [strideq + strideq*2]
    vmovdqa     m10, [pb_rgba_int]
    cmp         wd, 2
    jl .tail1
.loop2:
    vmovdqu     m0, [blockq]

    vpshufb     m8, m0, [pb_a0_w]
    vpshufb     m2, m0, [pb_a1_w]
    ALPHA_MAKE_PAL_AVX2 m8, m2, m3, m4, m5
    vpshufb     m2, m0, [pb_aidx_lo]
    vpshufb     m3, m0, [pb_aidx_hi]
    ALPHA_DECODE_AVX2 m8, m2, m3

    vpshufb     m1, m0, [pb_dxt5_c0c1]
    DXT5_MAKE_PAL16_AVX2 m1, m2, m3
    DXT5YS_PAL_DELTA_AVX2 m1, m2, m3, m4, m5, m6, m7

    vpshufb     m9, m0, [pb_dxt5_code]
    vpsrlvd     m9, m9, [pd_sh0]

    vpermilps   m3, m1, m9
    vpermilps   m4, m2, m9
    vpshufb     m5, m8, [pb_y_r0]
    vpaddw      m3, m3, m5
    vpaddw      m4, m4, m5
    vpackuswb   m3, m3, m4
    vpshufb     m3, m3, m10
    vmovdqu     [dstq], m3

    vpsrld      m9, m9, 8
    vpermilps   m3, m1, m9
    vpermilps   m4, m2, m9
    vpshufb     m5, m8, [pb_y_r1]
    vpaddw      m3, m3, m5
    vpaddw      m4, m4, m5
    vpackuswb   m3, m3, m4
    vpshufb     m3, m3, m10
    vmovdqu     [dstq + strideq], m3

    vpsrld      m9, m9, 8
    vpermilps   m3, m1, m9
    vpermilps   m4, m2, m9
    vpshufb     m5, m8, [pb_y_r2]
    vpaddw      m3, m3, m5
    vpaddw      m4, m4, m5
    vpackuswb   m3, m3, m4
    vpshufb     m3, m3, m10
    vmovdqu     [dstq + strideq*2], m3

    vpsrld      m9, m9, 8
    vpermilps   m3, m1, m9
    vpermilps   m4, m2, m9
    vpshufb     m5, m8, [pb_y_r3]
    vpaddw      m3, m3, m5
    vpaddw      m4, m4, m5
    vpackuswb   m3, m3, m4
    vpshufb     m3, m3, m10
    vmovdqu     [dstq + stride3q], m3

    add         blockq, 32
    add         dstq, 32
    sub         wd, 2
    cmp         wd, 2
    jge .loop2
.tail1:
    test        wd, wd
    jle .done
    vmovdqu     xm0, [blockq]

    vpshufb     xm8, xm0, [pb_a0_w]
    vpshufb     xm2, xm0, [pb_a1_w]
    ALPHA_MAKE_PAL_AVX2 xm8, xm2, xm3, xm4, xm5
    vpshufb     xm2, xm0, [pb_aidx_lo]
    vpshufb     xm3, xm0, [pb_aidx_hi]
    ALPHA_DECODE_AVX2 xm8, xm2, xm3

    vpshufb     xm1, xm0, [pb_dxt5_c0c1]
    DXT5_MAKE_PAL16_AVX2 xm1, xm2, xm3
    DXT5YS_PAL_DELTA_AVX2 xm1, xm2, xm3, xm4, xm5, xm6, xm7

    vpshufb     xm9, xm0, [pb_dxt5_code]
    vpsrlvd     xm9, xm9, [pd_sh0]

    vpermilps   xm3, xm1, xm9
    vpermilps   xm4, xm2, xm9
    vpshufb     xm5, xm8, [pb_y_r0]
    vpaddw      xm3, xm3, xm5
    vpaddw      xm4, xm4, xm5
    vpackuswb   xm3, xm3, xm4
    vpshufb     xm3, xm3, xm10
    vmovdqu     [dstq], xm3

    vpsrld      xm9, xm9, 8
    vpermilps   xm3, xm1, xm9
    vpermilps   xm4, xm2, xm9
    vpshufb     xm5, xm8, [pb_y_r1]
    vpaddw      xm3, xm3, xm5
    vpaddw      xm4, xm4, xm5
    vpackuswb   xm3, xm3, xm4
    vpshufb     xm3, xm3, xm10
    vmovdqu     [dstq + strideq], xm3

    vpsrld      xm9, xm9, 8
    vpermilps   xm3, xm1, xm9
    vpermilps   xm4, xm2, xm9
    vpshufb     xm5, xm8, [pb_y_r2]
    vpaddw      xm3, xm3, xm5
    vpaddw      xm4, xm4, xm5
    vpackuswb   xm3, xm3, xm4
    vpshufb     xm3, xm3, xm10
    vmovdqu     [dstq + strideq*2], xm3

    vpsrld      xm9, xm9, 8
    vpermilps   xm3, xm1, xm9
    vpermilps   xm4, xm2, xm9
    vpshufb     xm5, xm8, [pb_y_r3]
    vpaddw      xm3, xm3, xm5
    vpaddw      xm4, xm4, xm5
    vpackuswb   xm3, xm3, xm4
    vpshufb     xm3, xm3, xm10
    vmovdqu     [dstq + stride3q], xm3
.done:
    RET

; int ff_rgtc1u_gray_block_avx2(uint8_t *dst, ptrdiff_t stride, const uint8_t *block)
cglobal rgtc1u_gray_block, 3,4,6, dst, stride, block, stride3
    lea         stride3q, [strideq + strideq*2]
    vmovq       xm0, [blockq]
    vpshufb     xm1, xm0, [pb_a0_w]
    vpshufb     xm2, xm0, [pb_a1_w]
    ALPHA_MAKE_PAL_AVX2 xm1, xm2, xm3, xm4, xm5
    vpshufb     xm2, xm0, [pb_aidx_lo]
    vpshufb     xm3, xm0, [pb_aidx_hi]
    ALPHA_DECODE_AVX2 xm1, xm2, xm3

    vmovd       [dstq], xm1
    vpextrd     [dstq + strideq], xm1, 1
    vpextrd     [dstq + strideq*2], xm1, 2
    vpextrd     [dstq + stride3q], xm1, 3
    mov         eax, 8
    RET

; void ff_rgtc1u_gray_row_avx2(uint8_t *dst, ptrdiff_t stride, const uint8_t *block, int w_blocks)
cglobal rgtc1u_gray_row, 4,5,6, dst, stride, block, w, stride3
    lea         stride3q, [strideq + strideq*2]
    cmp         wd, 2
    jl .tail1
.loop2:
    vbroadcasti128 m0, [blockq]
    vpshufb     m1, m0, [pb_rgtc2_a0]
    vpshufb     m2, m0, [pb_rgtc2_a1]
    ALPHA_MAKE_PAL_AVX2 m1, m2, m3, m4, m5
    vpshufb     m2, m0, [pb_rgtc2_lo]
    vpshufb     m3, m0, [pb_rgtc2_hi]
    ALPHA_DECODE_AVX2 m1, m2, m3

    ; Lane 0 = [r0_b0, r1_b0, r2_b0, r3_b0], Lane 1 = [r0_b1, r1_b1, r2_b1, r3_b1]
    vextracti128 xm2, m1, 1
    vpunpckldq  xm3, xm1, xm2           ; [r0_b0, r0_b1, r1_b0, r1_b1]
    vpunpckhdq  xm4, xm1, xm2           ; [r2_b0, r2_b1, r3_b0, r3_b1]
    vmovq       [dstq], xm3
    vmovhps     [dstq + strideq], xm3
    vmovq       [dstq + strideq*2], xm4
    vmovhps     [dstq + stride3q], xm4

    add         blockq, 16
    add         dstq, 8
    sub         wd, 2
    cmp         wd, 2
    jge .loop2
.tail1:
    test        wd, wd
    jle .done
    vmovq       xm0, [blockq]
    vpshufb     xm1, xm0, [pb_a0_w]
    vpshufb     xm2, xm0, [pb_a1_w]
    ALPHA_MAKE_PAL_AVX2 xm1, xm2, xm3, xm4, xm5
    vpshufb     xm2, xm0, [pb_aidx_lo]
    vpshufb     xm3, xm0, [pb_aidx_hi]
    ALPHA_DECODE_AVX2 xm1, xm2, xm3

    vmovd       [dstq], xm1
    vpextrd     [dstq + strideq], xm1, 1
    vpextrd     [dstq + strideq*2], xm1, 2
    vpextrd     [dstq + stride3q], xm1, 3
.done:
    RET

; int ff_rgtc1u_alpha_block_avx2(uint8_t *dst, ptrdiff_t stride, const uint8_t *block)
cglobal rgtc1u_alpha_block, 3,4,7, dst, stride, block, stride3
    lea         stride3q, [strideq + strideq*2]
    vmovq       xm0, [blockq]
    vpshufb     xm1, xm0, [pb_a0_w]
    vpshufb     xm2, xm0, [pb_a1_w]
    ALPHA_MAKE_PAL_AVX2 xm1, xm2, xm3, xm4, xm5
    vpshufb     xm2, xm0, [pb_aidx_lo]
    vpshufb     xm3, xm0, [pb_aidx_hi]
    ALPHA_DECODE_AVX2 xm1, xm2, xm3

    vmovdqa     xm6, [pd_00ffffff]

    vpand       xm2, xm6, [dstq]
    vpshufb     xm3, xm1, [pb_alpha_r0]
    vpor        xm2, xm2, xm3
    vmovdqu     [dstq], xm2

    vpand       xm2, xm6, [dstq + strideq]
    vpshufb     xm3, xm1, [pb_alpha_r1]
    vpor        xm2, xm2, xm3
    vmovdqu     [dstq + strideq], xm2

    vpand       xm2, xm6, [dstq + strideq*2]
    vpshufb     xm3, xm1, [pb_alpha_r2]
    vpor        xm2, xm2, xm3
    vmovdqu     [dstq + strideq*2], xm2

    vpand       xm2, xm6, [dstq + stride3q]
    vpshufb     xm3, xm1, [pb_alpha_r3]
    vpor        xm2, xm2, xm3
    vmovdqu     [dstq + stride3q], xm2

    mov         eax, 8
    RET

; void ff_rgtc1u_alpha_row_avx2(uint8_t *dst, ptrdiff_t stride, const uint8_t *block, int w_blocks)
cglobal rgtc1u_alpha_row, 4,5,7, dst, stride, block, w, stride3
    lea         stride3q, [strideq + strideq*2]
    vmovdqa     m6, [pd_00ffffff]
    cmp         wd, 2
    jl .tail1
.loop2:
    vbroadcasti128 m0, [blockq]
    vpshufb     m1, m0, [pb_rgtc2_a0]
    vpshufb     m2, m0, [pb_rgtc2_a1]
    ALPHA_MAKE_PAL_AVX2 m1, m2, m3, m4, m5
    vpshufb     m2, m0, [pb_rgtc2_lo]
    vpshufb     m3, m0, [pb_rgtc2_hi]
    ALPHA_DECODE_AVX2 m1, m2, m3

    vpand       m2, m6, [dstq]
    vpshufb     m3, m1, [pb_alpha_r0]
    vpor        m2, m2, m3
    vmovdqu     [dstq], m2

    vpand       m2, m6, [dstq + strideq]
    vpshufb     m3, m1, [pb_alpha_r1]
    vpor        m2, m2, m3
    vmovdqu     [dstq + strideq], m2

    vpand       m2, m6, [dstq + strideq*2]
    vpshufb     m3, m1, [pb_alpha_r2]
    vpor        m2, m2, m3
    vmovdqu     [dstq + strideq*2], m2

    vpand       m2, m6, [dstq + stride3q]
    vpshufb     m3, m1, [pb_alpha_r3]
    vpor        m2, m2, m3
    vmovdqu     [dstq + stride3q], m2

    add         blockq, 16
    add         dstq, 32
    sub         wd, 2
    cmp         wd, 2
    jge .loop2
.tail1:
    test        wd, wd
    jle .done
    vmovq       xm0, [blockq]
    vpshufb     xm1, xm0, [pb_a0_w]
    vpshufb     xm2, xm0, [pb_a1_w]
    ALPHA_MAKE_PAL_AVX2 xm1, xm2, xm3, xm4, xm5
    vpshufb     xm2, xm0, [pb_aidx_lo]
    vpshufb     xm3, xm0, [pb_aidx_hi]
    ALPHA_DECODE_AVX2 xm1, xm2, xm3

    vpand       xm2, xm6, [dstq]
    vpshufb     xm3, xm1, [pb_alpha_r0]
    vpor        xm2, xm2, xm3
    vmovdqu     [dstq], xm2

    vpand       xm2, xm6, [dstq + strideq]
    vpshufb     xm3, xm1, [pb_alpha_r1]
    vpor        xm2, xm2, xm3
    vmovdqu     [dstq + strideq], xm2

    vpand       xm2, xm6, [dstq + strideq*2]
    vpshufb     xm3, xm1, [pb_alpha_r2]
    vpor        xm2, xm2, xm3
    vmovdqu     [dstq + strideq*2], xm2

    vpand       xm2, xm6, [dstq + stride3q]
    vpshufb     xm3, xm1, [pb_alpha_r3]
    vpor        xm2, xm2, xm3
    vmovdqu     [dstq + stride3q], xm2
.done:
    RET

%endif ; HAVE_AVX2_EXTERNAL

;==============================================================================
; AVX-512 Functions (4 blocks / 64 bytes per scanline per iteration!)
;==============================================================================

%if HAVE_AVX512_EXTERNAL

; AVX-512 4-block DXT5 palette (c01 in %1, c23 in %2; clobbers %3)
%macro DXT5_MAKE_PAL16_ZMM 3
    vpmullw     %1, %1, [pw_565_shl]
    vpandd      %1, %1, [pw_565_mask]
    vpmulhuw    %1, %1, [pw_565_mul]
    vpxord      %3, %3, %3
    vpavgw      %1, %1, %3
    vpshufd     %3, %1, 0x4E
    vpaddw      %2, %1, %1
    vpaddw      %2, %2, %3
    vpmulhuw    %2, %2, [pw_aaab]
    vpsrlw      %2, %2, 1
%endmacro

; AVX-512 4-block Alpha palette in %1 from a0(%1), a1(%2); clobbers %2, %3, %4, k1.
%macro ALPHA_MAKE_PAL_ZMM 4
    vpcmpgtw    k1, %1, %2
    vpmullw     %3, %1, [pw_a7_w0]
    vpmullw     %4, %2, [pw_a7_w1]
    vpaddw      %3, %3, %4
    vpmulhuw    %3, %3, [pw_924a]
    vpsrlw      %3, %3, 2

    vpmullw     %1, %1, [pw_a5_w0]
    vpmullw     %2, %2, [pw_a5_w1]
    vpaddw      %1, %1, %2
    vpmulhuw    %1, %1, [pw_cccd]
    vpsrlw      %1, %1, 2
    vpord       %1, %1, [pw_a5_ff]

    vpblendmw   %1{k1}, %1, %3
    vpackuswb   %1, %1, %1
%endmacro

; AVX-512 4-block Alpha index decode: pal(%1), lo(%2), hi(%3) -> 64 alpha bytes in %1
%macro ALPHA_DECODE_ZMM 3
    vpmullw     %2, %2, [pw_aidx_shl]
    vpmullw     %3, %3, [pw_aidx_shl]
    vpsrlw      %2, %2, 13
    vpsrlw      %3, %3, 13
    vpackuswb   %2, %2, %3
    vpshufb     %1, %1, %2
%endmacro


%macro DXT1_MAKE_PAL_VL 4
    vpshufd     %2, %1, 0x44
    vpshufd     %3, %1, 0xEE
    vpcmpuw     k1, %2, %3, 6
    vpmullw     %1, %1, [pw_565_shl]
    vpand       %1, %1, [pw_565_mask]
    vpmulhuw    %1, %1, [pw_565_mul]
    vpavgw      %1, %1, [pw_565_a255]
    vpshufd     %2, %1, 0x4E
    vpaddw      %3, %1, %1
    vpaddw      %3, %3, %2
    vpmulhuw    %3, %3, [pw_aaab]
    vpsrlw      %3, %3, 1
    vpaddw      %2, %1, %2
    vpsrlw      %2, %2, 1
    vpblendmw   %2{k2}, %2, [pw_0_0_0_255]
    vpblendmw   %3{k1}, %2, %3
    vpackuswb   %1, %1, %3
%endmacro

%macro ALPHA_MAKE_PAL_VL 4
    vpcmpgtw    k1, %1, %2
    vpmullw     %3, %1, [pw_a7_w0]
    vpmullw     %4, %2, [pw_a7_w1]
    vpaddw      %3, %3, %4
    vpmulhuw    %3, %3, [pw_924a]
    vpsrlw      %3, %3, 2
    vpmullw     %1, %1, [pw_a5_w0]
    vpmullw     %2, %2, [pw_a5_w1]
    vpaddw      %1, %1, %2
    vpmulhuw    %1, %1, [pw_cccd]
    vpsrlw      %1, %1, 2
    vpor        %1, %1, [pw_a5_ff]
    vpblendmw   %1{k1}, %1, %3
    vpackuswb   %1, %1, %1
%endmacro

INIT_ZMM avx512

; void ff_dxt1_row_avx512(uint8_t *dst, ptrdiff_t stride, const uint8_t *block, int w_blocks)
cglobal dxt1_row, 4,5,9, dst, stride, block, w, stride3
    lea         stride3q, [strideq + strideq*2]
    vmovdqa64   m6, [pq_00112233]
    vmovdqa64   m7, [pb_dxt1_1c0c1]
    vmovdqa64   m8, [pd_sh0]
    mov         eax, 0xF0F0F0F0
    kmovd       k2, eax                 ; high 4 words of each 128-bit lane
    cmp         wd, 4
    jl .tail2
.loop4:
    vmovdqu     ym0, [blockq]           ; 4 blocks = 32 bytes (no over-read)
    vpermq      m0, m6, m0              ; lane k = [blk_k, blk_k]
    vpshufb     m1, m0, m7              ; [c0x4, c1x4] per lane
    vpshufb     m5, m0, [pb_dxt1_1code]

    ; Unsigned c0 > c1 -> k1 (exact 16-bit unsigned compare!)
    vpshufd     m2, m1, 0x44            ; c0
    vpshufd     m3, m1, 0xEE            ; c1
    vpcmpuw     k1, m2, m3, 6           ; NLE (unsigned >)

    vpmullw     m1, m1, [pw_565_shl]
    vpandd      m1, m1, [pw_565_mask]
    vpmulhuw    m1, m1, [pw_565_mul]
    vpavgw      m1, m1, [pw_565_a255]

    vpshufd     m2, m1, 0x4E
    vpaddw      m3, m1, m1
    vpaddw      m3, m3, m2
    vpmulhuw    m3, m3, [pw_aaab]
    vpsrlw      m3, m3, 1               ; [c2_gt, c3_gt]

    vpaddw      m2, m1, m2
    vpsrlw      m2, m2, 1
    vpblendmw   m2{k2}, m2, [pw_0_0_0_255]

    vpblendmw   m3{k1}, m2, m3
    vpackuswb   m1, m1, m3

    vpsrlvd     m5, m5, m8
    vpermilps   m2, m1, m5
    vmovdqu64   [dstq], m2
    vpsrld      m5, m5, 8
    vpermilps   m2, m1, m5
    vmovdqu64   [dstq + strideq], m2
    vpsrld      m5, m5, 8
    vpermilps   m2, m1, m5
    vmovdqu64   [dstq + strideq*2], m2
    vpsrld      m5, m5, 8
    vpermilps   m2, m1, m5
    vmovdqu64   [dstq + stride3q], m2

    add         blockq, 32
    add         dstq, 64
    sub         wd, 4
    cmp         wd, 4
    jge .loop4
.tail2:
    cmp         wd, 2
    jl .tail1
    vbroadcasti128 ym0, [blockq]
    vpshufb     ym1, ym0, [pb_dxt1_2c0c1]
    vpshufb     ym5, ym0, [pb_dxt1_2code]
    DXT1_MAKE_PAL_VL ym1, ym2, ym3, ym4
    vpsrlvd     ym5, ym5, ym8
    vpermilps   ym2, ym1, ym5
    vmovdqu     [dstq], ym2
    vpsrld      ym5, ym5, 8
    vpermilps   ym2, ym1, ym5
    vmovdqu     [dstq + strideq], ym2
    vpsrld      ym5, ym5, 8
    vpermilps   ym2, ym1, ym5
    vmovdqu     [dstq + strideq*2], ym2
    vpsrld      ym5, ym5, 8
    vpermilps   ym2, ym1, ym5
    vmovdqu     [dstq + stride3q], ym2
    add         blockq, 16
    add         dstq, 32
    sub         wd, 2
.tail1:
    test        wd, wd
    jle .done
    vmovq       xm0, [blockq]
    vpshufb     xm1, xm0, xm7
    vpshufb     xm5, xm0, [pb_dxt1_1code]
    DXT1_MAKE_PAL_VL xm1, xm2, xm3, xm4
    vpsrlvd     xm5, xm5, xm8
    vpermilps   xm2, xm1, xm5
    vmovdqu     [dstq], xm2
    vpsrld      xm5, xm5, 8
    vpermilps   xm2, xm1, xm5
    vmovdqu     [dstq + strideq], xm2
    vpsrld      xm5, xm5, 8
    vpermilps   xm2, xm1, xm5
    vmovdqu     [dstq + strideq*2], xm2
    vpsrld      xm5, xm5, 8
    vpermilps   xm2, xm1, xm5
    vmovdqu     [dstq + stride3q], xm2
.done:
    RET

; void ff_dxt5_row_avx512(uint8_t *dst, ptrdiff_t stride, const uint8_t *block, int w_blocks)
cglobal dxt5_row, 4,5,9, dst, stride, block, w, stride3
    lea         stride3q, [strideq + strideq*2]
    vmovdqa64   m7, [pb_dxt5_c0c1]
    vmovdqa64   m8, [pd_sh0]
    cmp         wd, 4
    jl .tail2
.loop4:
    vmovdqu64   m0, [blockq]            ; 4 full 16-byte DXT5 blocks!
    vpshufb     m6, m0, [pb_a0_w]
    vpshufb     m2, m0, [pb_a1_w]
    ALPHA_MAKE_PAL_ZMM m6, m2, m3, m4
    vpshufb     m2, m0, [pb_aidx_lo]
    vpshufb     m3, m0, [pb_aidx_hi]
    ALPHA_DECODE_ZMM m6, m2, m3

    vpshufb     m1, m0, m7
    DXT5_MAKE_PAL16_ZMM m1, m2, m3
    vpackuswb   m1, m1, m2

    vpshufb     m5, m0, [pb_dxt5_code]
    vpsrlvd     m5, m5, m8

    vpermilps   m2, m1, m5
    vpshufb     m3, m6, [pb_alpha_r0]
    vpord       m2, m2, m3
    vmovdqu64   [dstq], m2

    vpsrld      m5, m5, 8
    vpermilps   m2, m1, m5
    vpshufb     m3, m6, [pb_alpha_r1]
    vpord       m2, m2, m3
    vmovdqu64   [dstq + strideq], m2

    vpsrld      m5, m5, 8
    vpermilps   m2, m1, m5
    vpshufb     m3, m6, [pb_alpha_r2]
    vpord       m2, m2, m3
    vmovdqu64   [dstq + strideq*2], m2

    vpsrld      m5, m5, 8
    vpermilps   m2, m1, m5
    vpshufb     m3, m6, [pb_alpha_r3]
    vpord       m2, m2, m3
    vmovdqu64   [dstq + stride3q], m2

    add         blockq, 64
    add         dstq, 64
    sub         wd, 4
    cmp         wd, 4
    jge .loop4
.tail2:
    cmp         wd, 2
    jl .tail1
    vmovdqu     ym0, [blockq]
    vpshufb     ym6, ym0, [pb_a0_w]
    vpshufb     ym2, ym0, [pb_a1_w]
    ALPHA_MAKE_PAL_VL ym6, ym2, ym3, ym4
    vpshufb     ym2, ym0, [pb_aidx_lo]
    vpshufb     ym3, ym0, [pb_aidx_hi]
    ALPHA_DECODE_AVX2 ym6, ym2, ym3
    vpshufb     ym1, ym0, ym7
    DXT5_MAKE_PAL16_AVX2 ym1, ym2, ym3
    vpackuswb   ym1, ym1, ym2
    vpshufb     ym5, ym0, [pb_dxt5_code]
    vpsrlvd     ym5, ym5, ym8
    vpermilps   ym2, ym1, ym5
    vpshufb     ym3, ym6, [pb_alpha_r0]
    vpor        ym2, ym2, ym3
    vmovdqu     [dstq], ym2
    vpsrld      ym5, ym5, 8
    vpermilps   ym2, ym1, ym5
    vpshufb     ym3, ym6, [pb_alpha_r1]
    vpor        ym2, ym2, ym3
    vmovdqu     [dstq + strideq], ym2
    vpsrld      ym5, ym5, 8
    vpermilps   ym2, ym1, ym5
    vpshufb     ym3, ym6, [pb_alpha_r2]
    vpor        ym2, ym2, ym3
    vmovdqu     [dstq + strideq*2], ym2
    vpsrld      ym5, ym5, 8
    vpermilps   ym2, ym1, ym5
    vpshufb     ym3, ym6, [pb_alpha_r3]
    vpor        ym2, ym2, ym3
    vmovdqu     [dstq + stride3q], ym2
    add         blockq, 32
    add         dstq, 32
    sub         wd, 2
.tail1:
    test        wd, wd
    jle .done
    vmovdqu     xm0, [blockq]
    vpshufb     xm6, xm0, [pb_a0_w]
    vpshufb     xm2, xm0, [pb_a1_w]
    ALPHA_MAKE_PAL_VL xm6, xm2, xm3, xm4
    vpshufb     xm2, xm0, [pb_aidx_lo]
    vpshufb     xm3, xm0, [pb_aidx_hi]
    ALPHA_DECODE_AVX2 xm6, xm2, xm3
    vpshufb     xm1, xm0, xm7
    DXT5_MAKE_PAL16_AVX2 xm1, xm2, xm3
    vpackuswb   xm1, xm1, xm2
    vpshufb     xm5, xm0, [pb_dxt5_code]
    vpsrlvd     xm5, xm5, xm8
    vpermilps   xm2, xm1, xm5
    vpshufb     xm3, xm6, [pb_alpha_r0]
    vpor        xm2, xm2, xm3
    vmovdqu     [dstq], xm2
    vpsrld      xm5, xm5, 8
    vpermilps   xm2, xm1, xm5
    vpshufb     xm3, xm6, [pb_alpha_r1]
    vpor        xm2, xm2, xm3
    vmovdqu     [dstq + strideq], xm2
    vpsrld      xm5, xm5, 8
    vpermilps   xm2, xm1, xm5
    vpshufb     xm3, xm6, [pb_alpha_r2]
    vpor        xm2, xm2, xm3
    vmovdqu     [dstq + strideq*2], xm2
    vpsrld      xm5, xm5, 8
    vpermilps   xm2, xm1, xm5
    vpshufb     xm3, xm6, [pb_alpha_r3]
    vpor        xm2, xm2, xm3
    vmovdqu     [dstq + stride3q], xm2
.done:
    RET

; void ff_dxt5ys_row_avx512(uint8_t *dst, ptrdiff_t stride, const uint8_t *block, int w_blocks)
cglobal dxt5ys_row, 4,5,12, dst, stride, block, w, stride3
    lea         stride3q, [strideq + strideq*2]
    vmovdqa64   m10, [pb_rgba_int]
    vmovdqa64   m11, [pw_inv15]
    cmp         wd, 4
    jl .tail2
.loop4:
    vmovdqu64   m0, [blockq]

    ; Y (luma) -> m8
    vpshufb     m8, m0, [pb_a0_w]
    vpshufb     m2, m0, [pb_a1_w]
    ALPHA_MAKE_PAL_ZMM m8, m2, m3, m4
    vpshufb     m2, m0, [pb_aidx_lo]
    vpshufb     m3, m0, [pb_aidx_hi]
    ALPHA_DECODE_ZMM m8, m2, m3

    ; Color palette -> 16-bit (c01 in m1, c23 in m2)
    vpshufb     m1, m0, [pb_dxt5_c0c1]
    DXT5_MAKE_PAL16_ZMM m1, m2, m3

    ; Fused YCoCg delta palette via 1-instruction vpermw LUT!
    vshufps     m3, m1, m2, 0x88        ; [r0,g0, r1,g1, r2,g2, r3,g3] x4
    vshufps     m4, m1, m2, 0xDD        ; [b0,0, b1,0, b2,0, b3,0] x4
    vpsrlw      m4, m4, 3               ; s_idx = b >> 3 (0..31)
    vpshufb     m4, m4, [pb_s_dupw]     ; [s0,s0, s1,s1, s2,s2, s3,s3] uint16 x4
    vpermw      m5, m4, m11             ; 1-instruction 32-entry uint16 LUT lookup!

    vpsubw      m3, m3, [pw_128]        ; signed (r-128, g-128)
    vpabsw      m4, m3
    vpaddw      m4, m4, m4              ; |x| << 1
    vpmulhuw    m4, m4, m5              ; |x| / s
    vpsraw      m5, m3, 15              ; sign mask (0 or -1)
    vpxord      m4, m4, m5
    vpsubw      m3, m4, m5              ; [co0,cg0, co1,cg1, co2,cg2, co3,cg3]

    vpsrld      m4, m3, 16              ; [cg0, 0, cg1, 0, ...]
    vpsubw      m1, m3, m4              ; pal_dRG = [dR, dG] x4
    vpaddw      m2, m3, m4              ; even words = co + cg
    vpxord      m5, m5, m5
    vpsubw      m2, m5, m2              ; even words = dB = -(co + cg)
    vpandd      m2, m2, [pd_0000ffff]
    vpord       m2, m2, [pd_00ff0000]   ; pal_dBA = [dB, 255] x4

    vpshufb     m9, m0, [pb_dxt5_code]
    vpsrlvd     m9, m9, [pd_sh0]

    vpermilps   m3, m1, m9
    vpermilps   m4, m2, m9
    vpshufb     m5, m8, [pb_y_r0]
    vpaddw      m3, m3, m5
    vpaddw      m4, m4, m5
    vpackuswb   m3, m3, m4
    vpshufb     m3, m3, m10
    vmovdqu64   [dstq], m3

    vpsrld      m9, m9, 8
    vpermilps   m3, m1, m9
    vpermilps   m4, m2, m9
    vpshufb     m5, m8, [pb_y_r1]
    vpaddw      m3, m3, m5
    vpaddw      m4, m4, m5
    vpackuswb   m3, m3, m4
    vpshufb     m3, m3, m10
    vmovdqu64   [dstq + strideq], m3

    vpsrld      m9, m9, 8
    vpermilps   m3, m1, m9
    vpermilps   m4, m2, m9
    vpshufb     m5, m8, [pb_y_r2]
    vpaddw      m3, m3, m5
    vpaddw      m4, m4, m5
    vpackuswb   m3, m3, m4
    vpshufb     m3, m3, m10
    vmovdqu64   [dstq + strideq*2], m3

    vpsrld      m9, m9, 8
    vpermilps   m3, m1, m9
    vpermilps   m4, m2, m9
    vpshufb     m5, m8, [pb_y_r3]
    vpaddw      m3, m3, m5
    vpaddw      m4, m4, m5
    vpackuswb   m3, m3, m4
    vpshufb     m3, m3, m10
    vmovdqu64   [dstq + stride3q], m3

    add         blockq, 64
    add         dstq, 64
    sub         wd, 4
    cmp         wd, 4
    jge .loop4
.tail2:
    cmp         wd, 2
    jl .tail1
    vmovdqu     ym0, [blockq]
    vpshufb     ym8, ym0, [pb_a0_w]
    vpshufb     ym2, ym0, [pb_a1_w]
    ALPHA_MAKE_PAL_VL ym8, ym2, ym3, ym4
    vpshufb     ym2, ym0, [pb_aidx_lo]
    vpshufb     ym3, ym0, [pb_aidx_hi]
    ALPHA_DECODE_AVX2 ym8, ym2, ym3
    vpshufb     ym1, ym0, [pb_dxt5_c0c1]
    DXT5_MAKE_PAL16_AVX2 ym1, ym2, ym3
    DXT5YS_PAL_DELTA_AVX2 ym1, ym2, ym3, ym4, ym5, ym6, ym7
    vpshufb     ym9, ym0, [pb_dxt5_code]
    vpsrlvd     ym9, ym9, [pd_sh0]
    vpermilps   ym3, ym1, ym9
    vpermilps   ym4, ym2, ym9
    vpshufb     ym5, ym8, [pb_y_r0]
    vpaddw      ym3, ym3, ym5
    vpaddw      ym4, ym4, ym5
    vpackuswb   ym3, ym3, ym4
    vpshufb     ym3, ym3, ym10
    vmovdqu     [dstq], ym3
    vpsrld      ym9, ym9, 8
    vpermilps   ym3, ym1, ym9
    vpermilps   ym4, ym2, ym9
    vpshufb     ym5, ym8, [pb_y_r1]
    vpaddw      ym3, ym3, ym5
    vpaddw      ym4, ym4, ym5
    vpackuswb   ym3, ym3, ym4
    vpshufb     ym3, ym3, ym10
    vmovdqu     [dstq + strideq], ym3
    vpsrld      ym9, ym9, 8
    vpermilps   ym3, ym1, ym9
    vpermilps   ym4, ym2, ym9
    vpshufb     ym5, ym8, [pb_y_r2]
    vpaddw      ym3, ym3, ym5
    vpaddw      ym4, ym4, ym5
    vpackuswb   ym3, ym3, ym4
    vpshufb     ym3, ym3, ym10
    vmovdqu     [dstq + strideq*2], ym3
    vpsrld      ym9, ym9, 8
    vpermilps   ym3, ym1, ym9
    vpermilps   ym4, ym2, ym9
    vpshufb     ym5, ym8, [pb_y_r3]
    vpaddw      ym3, ym3, ym5
    vpaddw      ym4, ym4, ym5
    vpackuswb   ym3, ym3, ym4
    vpshufb     ym3, ym3, ym10
    vmovdqu     [dstq + stride3q], ym3
    add         blockq, 32
    add         dstq, 32
    sub         wd, 2
.tail1:
    test        wd, wd
    jle .done
    vmovdqu     xm0, [blockq]
    vpshufb     xm8, xm0, [pb_a0_w]
    vpshufb     xm2, xm0, [pb_a1_w]
    ALPHA_MAKE_PAL_VL xm8, xm2, xm3, xm4
    vpshufb     xm2, xm0, [pb_aidx_lo]
    vpshufb     xm3, xm0, [pb_aidx_hi]
    ALPHA_DECODE_AVX2 xm8, xm2, xm3
    vpshufb     xm1, xm0, [pb_dxt5_c0c1]
    DXT5_MAKE_PAL16_AVX2 xm1, xm2, xm3
    DXT5YS_PAL_DELTA_AVX2 xm1, xm2, xm3, xm4, xm5, xm6, xm7
    vpshufb     xm9, xm0, [pb_dxt5_code]
    vpsrlvd     xm9, xm9, [pd_sh0]
    vpermilps   xm3, xm1, xm9
    vpermilps   xm4, xm2, xm9
    vpshufb     xm5, xm8, [pb_y_r0]
    vpaddw      xm3, xm3, xm5
    vpaddw      xm4, xm4, xm5
    vpackuswb   xm3, xm3, xm4
    vpshufb     xm3, xm3, xm10
    vmovdqu     [dstq], xm3
    vpsrld      xm9, xm9, 8
    vpermilps   xm3, xm1, xm9
    vpermilps   xm4, xm2, xm9
    vpshufb     xm5, xm8, [pb_y_r1]
    vpaddw      xm3, xm3, xm5
    vpaddw      xm4, xm4, xm5
    vpackuswb   xm3, xm3, xm4
    vpshufb     xm3, xm3, xm10
    vmovdqu     [dstq + strideq], xm3
    vpsrld      xm9, xm9, 8
    vpermilps   xm3, xm1, xm9
    vpermilps   xm4, xm2, xm9
    vpshufb     xm5, xm8, [pb_y_r2]
    vpaddw      xm3, xm3, xm5
    vpaddw      xm4, xm4, xm5
    vpackuswb   xm3, xm3, xm4
    vpshufb     xm3, xm3, xm10
    vmovdqu     [dstq + strideq*2], xm3
    vpsrld      xm9, xm9, 8
    vpermilps   xm3, xm1, xm9
    vpermilps   xm4, xm2, xm9
    vpshufb     xm5, xm8, [pb_y_r3]
    vpaddw      xm3, xm3, xm5
    vpaddw      xm4, xm4, xm5
    vpackuswb   xm3, xm3, xm4
    vpshufb     xm3, xm3, xm10
    vmovdqu     [dstq + stride3q], xm3
.done:
    RET

; void ff_rgtc1u_gray_row_avx512(uint8_t *dst, ptrdiff_t stride, const uint8_t *block, int w_blocks)
cglobal rgtc1u_gray_row, 4,5,8, dst, stride, block, w, stride3
    lea         stride3q, [strideq + strideq*2]
    vmovdqa64   m6, [pq_00112233]
    vmovdqa64   m7, [pd_gray_tr]
    cmp         wd, 4
    jl .tail2
.loop4:
    vmovdqu     ym0, [blockq]
    vpermq      m0, m6, m0
    vpshufb     m1, m0, [pb_a0_w]
    vpshufb     m2, m0, [pb_a1_w]
    ALPHA_MAKE_PAL_ZMM m1, m2, m3, m4
    vpshufb     m2, m0, [pb_aidx_lo]
    vpshufb     m3, m0, [pb_aidx_hi]
    ALPHA_DECODE_ZMM m1, m2, m3

    ; Transpose 4x4 dwords -> lane r holds 16 gray bytes for row r!
    vpermd      m1, m7, m1
    vmovdqu     [dstq], xm1
    vextracti32x4 [dstq + strideq], m1, 1
    vextracti32x4 [dstq + strideq*2], m1, 2
    vextracti32x4 [dstq + stride3q], m1, 3

    add         blockq, 32
    add         dstq, 16
    sub         wd, 4
    cmp         wd, 4
    jge .loop4
.tail2:
    cmp         wd, 2
    jl .tail1
    vbroadcasti128 ym0, [blockq]
    vpshufb     ym1, ym0, [pb_rgtc2_a0]
    vpshufb     ym2, ym0, [pb_rgtc2_a1]
    ALPHA_MAKE_PAL_VL ym1, ym2, ym3, ym4
    vpshufb     ym2, ym0, [pb_rgtc2_lo]
    vpshufb     ym3, ym0, [pb_rgtc2_hi]
    ALPHA_DECODE_AVX2 ym1, ym2, ym3
    vextracti128 xm2, ym1, 1
    vpunpckldq  xm3, xm1, xm2
    vpunpckhdq  xm4, xm1, xm2
    vmovq       [dstq], xm3
    vmovhps     [dstq + strideq], xm3
    vmovq       [dstq + strideq*2], xm4
    vmovhps     [dstq + stride3q], xm4
    add         blockq, 16
    add         dstq, 8
    sub         wd, 2
.tail1:
    test        wd, wd
    jle .done
    vmovq       xm0, [blockq]
    vpshufb     xm1, xm0, [pb_a0_w]
    vpshufb     xm2, xm0, [pb_a1_w]
    ALPHA_MAKE_PAL_VL xm1, xm2, xm3, xm4
    vpshufb     xm2, xm0, [pb_aidx_lo]
    vpshufb     xm3, xm0, [pb_aidx_hi]
    ALPHA_DECODE_AVX2 xm1, xm2, xm3
    vmovd       [dstq], xm1
    vpextrd     [dstq + strideq], xm1, 1
    vpextrd     [dstq + strideq*2], xm1, 2
    vpextrd     [dstq + stride3q], xm1, 3
.done:
    RET

; void ff_rgtc1u_alpha_row_avx512(uint8_t *dst, ptrdiff_t stride, const uint8_t *block, int w_blocks)
cglobal rgtc1u_alpha_row, 4,5,8, dst, stride, block, w, stride3
    lea         stride3q, [strideq + strideq*2]
    vmovdqa64   m6, [pq_00112233]
    vmovdqa64   m7, [pd_00ffffff]
    cmp         wd, 4
    jl .tail2
.loop4:
    vmovdqu     ym0, [blockq]
    vpermq      m0, m6, m0
    vpshufb     m1, m0, [pb_a0_w]
    vpshufb     m2, m0, [pb_a1_w]
    ALPHA_MAKE_PAL_ZMM m1, m2, m3, m4
    vpshufb     m2, m0, [pb_aidx_lo]
    vpshufb     m3, m0, [pb_aidx_hi]
    ALPHA_DECODE_ZMM m1, m2, m3

    vpandd      m2, m7, [dstq]
    vpshufb     m3, m1, [pb_alpha_r0]
    vpord       m2, m2, m3
    vmovdqu64   [dstq], m2

    vpandd      m2, m7, [dstq + strideq]
    vpshufb     m3, m1, [pb_alpha_r1]
    vpord       m2, m2, m3
    vmovdqu64   [dstq + strideq], m2

    vpandd      m2, m7, [dstq + strideq*2]
    vpshufb     m3, m1, [pb_alpha_r2]
    vpord       m2, m2, m3
    vmovdqu64   [dstq + strideq*2], m2

    vpandd      m2, m7, [dstq + stride3q]
    vpshufb     m3, m1, [pb_alpha_r3]
    vpord       m2, m2, m3
    vmovdqu64   [dstq + stride3q], m2

    add         blockq, 32
    add         dstq, 64
    sub         wd, 4
    cmp         wd, 4
    jge .loop4
.tail2:
    cmp         wd, 2
    jl .tail1
    vbroadcasti128 ym0, [blockq]
    vpshufb     ym1, ym0, [pb_rgtc2_a0]
    vpshufb     ym2, ym0, [pb_rgtc2_a1]
    ALPHA_MAKE_PAL_VL ym1, ym2, ym3, ym4
    vpshufb     ym2, ym0, [pb_rgtc2_lo]
    vpshufb     ym3, ym0, [pb_rgtc2_hi]
    ALPHA_DECODE_AVX2 ym1, ym2, ym3
    vpand       ym2, ym7, [dstq]
    vpshufb     ym3, ym1, [pb_alpha_r0]
    vpor        ym2, ym2, ym3
    vmovdqu     [dstq], ym2
    vpand       ym2, ym7, [dstq + strideq]
    vpshufb     ym3, ym1, [pb_alpha_r1]
    vpor        ym2, ym2, ym3
    vmovdqu     [dstq + strideq], ym2
    vpand       ym2, ym7, [dstq + strideq*2]
    vpshufb     ym3, ym1, [pb_alpha_r2]
    vpor        ym2, ym2, ym3
    vmovdqu     [dstq + strideq*2], ym2
    vpand       ym2, ym7, [dstq + stride3q]
    vpshufb     ym3, ym1, [pb_alpha_r3]
    vpor        ym2, ym2, ym3
    vmovdqu     [dstq + stride3q], ym2
    add         blockq, 16
    add         dstq, 32
    sub         wd, 2
.tail1:
    test        wd, wd
    jle .done
    vmovq       xm0, [blockq]
    vpshufb     xm1, xm0, [pb_a0_w]
    vpshufb     xm2, xm0, [pb_a1_w]
    ALPHA_MAKE_PAL_VL xm1, xm2, xm3, xm4
    vpshufb     xm2, xm0, [pb_aidx_lo]
    vpshufb     xm3, xm0, [pb_aidx_hi]
    ALPHA_DECODE_AVX2 xm1, xm2, xm3
    vpand       xm2, xm7, [dstq]
    vpshufb     xm3, xm1, [pb_alpha_r0]
    vpor        xm2, xm2, xm3
    vmovdqu     [dstq], xm2
    vpand       xm2, xm7, [dstq + strideq]
    vpshufb     xm3, xm1, [pb_alpha_r1]
    vpor        xm2, xm2, xm3
    vmovdqu     [dstq + strideq], xm2
    vpand       xm2, xm7, [dstq + strideq*2]
    vpshufb     xm3, xm1, [pb_alpha_r2]
    vpor        xm2, xm2, xm3
    vmovdqu     [dstq + strideq*2], xm2
    vpand       xm2, xm7, [dstq + stride3q]
    vpshufb     xm3, xm1, [pb_alpha_r3]
    vpor        xm2, xm2, xm3
    vmovdqu     [dstq + stride3q], xm2
.done:
    RET

%endif ; HAVE_AVX512_EXTERNAL
%endif ; ARCH_X86_64
