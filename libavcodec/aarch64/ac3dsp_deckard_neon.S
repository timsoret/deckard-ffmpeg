/*
 * AArch64 NEON AC-3 / E-AC-3 DSP optimizations
 *
 * This file is part of FFmpeg.
 *
 * FFmpeg is free software; you can redistribute it and/or
 * modify it under the terms of the GNU Lesser General Public
 * License as published by the Free Software Foundation; either
 * version 2.1 of the License, or (at your option) any later version.
 *
 * FFmpeg is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
 * Lesser General Public License for more details.
 *
 * You should have received a copy of the GNU Lesser General Public
 * License along with FFmpeg; if not, write to the Free Software
 * Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA
 */

#include "libavutil/aarch64/asm.S"

const ac3_bap_band3_idx, align=4
        .byte  0, 1, 2, 3,  0, 1, 2, 3,  0, 1, 2, 3,  4, 5, 6, 7
        .byte  4, 5, 6, 7,  4, 5, 6, 7,  8, 9,10,11,  8, 9,10,11
        .byte  8, 9,10,11, 12,13,14,15, 12,13,14,15, 12,13,14,15
        .byte 16,17,18,19, 16,17,18,19, 16,17,18,19, 20,21,22,23
endconst

const ac3_mant_size_mul, align=4
        .hword 0, 10923, 10923, 0, 16384, 0, 0, 0
        .hword 0,     5,     7, 0,     7, 0, 0, 0
endconst

/*
 * void ff_ac3_bit_alloc_calc_bap_neon(int16_t *mask, int16_t *psd,
 *                                     int start, int end,
 *                                     int snr_offset, int floor,
 *                                     const uint8_t *bap_tab, uint8_t *bap)
 *
 * x0 = mask, x1 = psd, w2 = start, w3 = end,
 * w4 = snr_offset, w5 = floor, x6 = bap_tab, x7 = bap
 */
function ff_ac3_bit_alloc_calc_bap_neon, export=1
        cmn             w4, #960
        b.eq            90f                     // snr_offset == -960 -> zero 256 bytes
        cmp             w2, w3
        b.ge            99f                     // start >= end -> done

        sxtw            x2, w2
        sxtw            x3, w3

        // Load 64-byte bap_tab into v28..v31 for 1-instruction tbl lookup
        ldp             q28, q29, [x6]
        ldp             q30, q31, [x6, #32]

        add             w8, w4, w5              // sf = snr_offset + floor
        dup             v24.4s, w8
        mov             w9, #0x1fe0
        dup             v25.4s, w9
        dup             v26.4s, w5              // floor
        movi            v27.4s, #0
        movi            v23.16b, #63
        mov             w16, #63

        // Stage 1: bins [start .. min(end, 28))
        mov             x9, #28
        cmp             x9, x3
        csel            x9, x3, x9, gt          // bend = min(end, 28)
        cmp             x2, x9
        b.ge            20f

        sub             x12, x9, x2             // cnt = bend - bin
        cmp             x12, #16
        b.lt            11f

        // Stage 1: 16 bins
        add             x15, x0, x2, lsl #1
        ldp             q0, q1, [x15]
        add             x15, x1, x2, lsl #1
        ldp             q4, q5, [x15]
        sxtl            v2.4s, v0.4h
        sxtl2           v3.4s, v0.8h
        sxtl            v6.4s, v1.4h
        sxtl2           v7.4s, v1.8h
        sub             v2.4s, v2.4s, v24.4s
        sub             v3.4s, v3.4s, v24.4s
        sub             v6.4s, v6.4s, v24.4s
        sub             v7.4s, v7.4s, v24.4s
        smax            v2.4s, v2.4s, v27.4s
        smax            v3.4s, v3.4s, v27.4s
        smax            v6.4s, v6.4s, v27.4s
        smax            v7.4s, v7.4s, v27.4s
        and             v2.16b, v2.16b, v25.16b
        and             v3.16b, v3.16b, v25.16b
        and             v6.16b, v6.16b, v25.16b
        and             v7.16b, v7.16b, v25.16b
        add             v2.4s, v2.4s, v26.4s
        add             v3.4s, v3.4s, v26.4s
        add             v6.4s, v6.4s, v26.4s
        add             v7.4s, v7.4s, v26.4s
        sxtl            v16.4s, v4.4h
        sxtl2           v17.4s, v4.8h
        sxtl            v18.4s, v5.4h
        sxtl2           v19.4s, v5.8h
        sub             v16.4s, v16.4s, v2.4s
        sub             v17.4s, v17.4s, v3.4s
        sub             v18.4s, v18.4s, v6.4s
        sub             v19.4s, v19.4s, v7.4s
        sqshrun         v16.4h, v16.4s, #5
        sqshrun2        v16.8h, v17.4s, #5
        sqshrun         v18.4h, v18.4s, #5
        sqshrun2        v18.8h, v19.4s, #5
        uqxtn           v16.8b, v16.8h
        uqxtn2          v16.16b, v18.8h
        umin            v16.16b, v16.16b, v23.16b
        tbl             v16.16b, {v28.16b-v31.16b}, v16.16b
        str             q16, [x7, x2]
        add             x2, x2, #16
        sub             x12, x12, #16

11:     cmp             x12, #8
        b.lt            12f

        // Stage 1: 8 bins
        add             x15, x0, x2, lsl #1
        ldr             q0, [x15]
        add             x15, x1, x2, lsl #1
        ldr             q4, [x15]
        sxtl            v2.4s, v0.4h
        sxtl2           v3.4s, v0.8h
        sub             v2.4s, v2.4s, v24.4s
        sub             v3.4s, v3.4s, v24.4s
        smax            v2.4s, v2.4s, v27.4s
        smax            v3.4s, v3.4s, v27.4s
        and             v2.16b, v2.16b, v25.16b
        and             v3.16b, v3.16b, v25.16b
        add             v2.4s, v2.4s, v26.4s
        add             v3.4s, v3.4s, v26.4s
        sxtl            v16.4s, v4.4h
        sxtl2           v17.4s, v4.8h
        sub             v16.4s, v16.4s, v2.4s
        sub             v17.4s, v17.4s, v3.4s
        sqshrun         v16.4h, v16.4s, #5
        sqshrun2        v16.8h, v17.4s, #5
        uqxtn           v16.8b, v16.8h
        umin            v16.8b, v16.8b, v23.8b
        tbl             v16.8b, {v28.16b-v31.16b}, v16.8b
        str             d16, [x7, x2]
        add             x2, x2, #8
        sub             x12, x12, #8

12:     cmp             x12, #4
        b.lt            13f

        // Stage 1: 4 bins
        add             x15, x0, x2, lsl #1
        ldr             d0, [x15]
        add             x15, x1, x2, lsl #1
        ldr             d4, [x15]
        sxtl            v2.4s, v0.4h
        sub             v2.4s, v2.4s, v24.4s
        smax            v2.4s, v2.4s, v27.4s
        and             v2.16b, v2.16b, v25.16b
        add             v2.4s, v2.4s, v26.4s
        sxtl            v16.4s, v4.4h
        sub             v16.4s, v16.4s, v2.4s
        sqshrun         v16.4h, v16.4s, #5
        uqxtn           v16.8b, v16.8h
        umin            v16.8b, v16.8b, v23.8b
        tbl             v16.8b, {v28.16b-v31.16b}, v16.8b
        str             s16, [x7, x2]
        add             x2, x2, #4

13:     cmp             x2, x9
        b.ge            19f
14:     ldrsh           w11, [x0, x2, lsl #1]
        sub             w11, w11, w8
        bic             w11, w11, w11, asr #31
        and             w11, w11, #0x1fe0
        add             w11, w11, w5
        ldrsh           w15, [x1, x2, lsl #1]
        sub             w15, w15, w11
        asr             w15, w15, #5
        bic             w15, w15, w15, asr #31
        cmp             w15, #63
        csel            w15, w15, w16, le
        ldrb            w15, [x6, w15, uxtw]
        strb            w15, [x7, x2]
        add             x2, x2, #1
        cmp             x2, x9
        b.lt            14b

19:     cmp             x2, x3
        b.ge            99f

        // Stage 2: critical bands (bin >= 28)
20:     movrel          x14, X(ff_ac3_band_start_tab)
        cmp             x2, #28
        b.ne            25f
        cmp             x3, #49
        b.lt            25f

        // Fast path for bands 28..34 (7 bands x 3 bins = bins 28..48)
        ldur            q0, [x0, #56]           // mask[28..35]
        sxtl            v1.4s, v0.4h
        sxtl2           v2.4s, v0.8h
        sub             v1.4s, v1.4s, v24.4s
        sub             v2.4s, v2.4s, v24.4s
        smax            v1.4s, v1.4s, v27.4s
        smax            v2.4s, v2.4s, v27.4s
        and             v1.16b, v1.16b, v25.16b
        and             v2.16b, v2.16b, v25.16b
        add             v1.4s, v1.4s, v26.4s    // m[28..31]
        add             v2.4s, v2.4s, v26.4s    // m[32..35]

        movrel          x15, ac3_bap_band3_idx
        ldp             q4, q5, [x15]
        ldp             q6, q7, [x15, #32]
        tbl             v16.16b, {v1.16b-v2.16b}, v4.16b
        tbl             v17.16b, {v1.16b-v2.16b}, v5.16b
        tbl             v18.16b, {v1.16b-v2.16b}, v6.16b
        tbl             v19.16b, {v1.16b-v2.16b}, v7.16b

        // Bins 28..43 (16 bins)
        add             x15, x1, #56
        ldp             q4, q5, [x15]
        sxtl            v6.4s, v4.4h
        sxtl2           v7.4s, v4.8h
        sxtl            v20.4s, v5.4h
        sxtl2           v21.4s, v5.8h
        sub             v6.4s, v6.4s, v16.4s
        sub             v7.4s, v7.4s, v17.4s
        sub             v20.4s, v20.4s, v18.4s
        sub             v21.4s, v21.4s, v19.4s
        sqshrun         v6.4h, v6.4s, #5
        sqshrun2        v6.8h, v7.4s, #5
        sqshrun         v20.4h, v20.4s, #5
        sqshrun2        v20.8h, v21.4s, #5
        uqxtn           v6.8b, v6.8h
        uqxtn2          v6.16b, v20.8h
        umin            v6.16b, v6.16b, v23.16b
        tbl             v6.16b, {v28.16b-v31.16b}, v6.16b
        stur            q6, [x7, #28]

        // Bins 44..47: {m33, m33, m34, m34}
        ext             v20.16b, v2.16b, v2.16b, #4
        zip1            v16.4s, v20.4s, v20.4s
        ldr             d4, [x1, #88]
        sxtl            v4.4s, v4.4h
        sub             v4.4s, v4.4s, v16.4s
        sqshrun         v4.4h, v4.4s, #5
        uqxtn           v4.8b, v4.8h
        umin            v4.8b, v4.8b, v23.8b
        tbl             v4.8b, {v28.16b-v31.16b}, v4.8b
        str             s4, [x7, #44]

        // Bin 48: m34 = v2.s[2]
        umov            w11, v2.s[2]
        ldrsh           w15, [x1, #96]
        sub             w15, w15, w11
        asr             w15, w15, #5
        bic             w15, w15, w15, asr #31
        cmp             w15, #63
        csel            w15, w15, w16, le
        ldrb            w15, [x6, w15, uxtw]
        strb            w15, [x7, #48]

        mov             x2, #49
        cmp             x2, x3
        b.ge            99f
        mov             x10, #35
        b               30f

25:     movrel          x13, X(ff_ac3_bin_to_band_tab)
        ldrb            w10, [x13, x2]          // band

        .p2align 4
30:     ldrsh           w11, [x0, x10, lsl #1]  // mask[band]
        sub             w11, w11, w8
        bic             w11, w11, w11, asr #31
        and             w11, w11, #0x1fe0
        add             w11, w11, w5            // m

        add             x10, x10, #1
        ldrb            w9, [x14, x10]          // ff_ac3_band_start_tab[band]
        cmp             x9, x3
        csel            x9, x3, x9, gt          // bend = min(band_end, end)
        sub             x12, x9, x2             // cnt = bend - bin

        cmp             x12, #24
        b.eq            40f
        cmp             x12, #12
        b.eq            41f
        cmp             x12, #6
        b.eq            42f

        // General band count
        cmp             x12, #4
        b.lt            55f
        dup             v16.4s, w11

        cmp             x12, #16
        b.lt            51f
        add             x15, x1, x2, lsl #1
        ldp             q0, q1, [x15]
        sxtl            v2.4s, v0.4h
        sxtl2           v3.4s, v0.8h
        sxtl            v4.4s, v1.4h
        sxtl2           v5.4s, v1.8h
        sub             v2.4s, v2.4s, v16.4s
        sub             v3.4s, v3.4s, v16.4s
        sub             v4.4s, v4.4s, v16.4s
        sub             v5.4s, v5.4s, v16.4s
        sqshrun         v2.4h, v2.4s, #5
        sqshrun2        v2.8h, v3.4s, #5
        sqshrun         v4.4h, v4.4s, #5
        sqshrun2        v4.8h, v5.4s, #5
        uqxtn           v2.8b, v2.8h
        uqxtn2          v2.16b, v4.8h
        umin            v2.16b, v2.16b, v23.16b
        tbl             v2.16b, {v28.16b-v31.16b}, v2.16b
        str             q2, [x7, x2]
        add             x2, x2, #16
        sub             x12, x12, #16

51:     cmp             x12, #8
        b.lt            52f
        add             x15, x1, x2, lsl #1
        ldr             q0, [x15]
        sxtl            v2.4s, v0.4h
        sxtl2           v3.4s, v0.8h
        sub             v2.4s, v2.4s, v16.4s
        sub             v3.4s, v3.4s, v16.4s
        sqshrun         v2.4h, v2.4s, #5
        sqshrun2        v2.8h, v3.4s, #5
        uqxtn           v2.8b, v2.8h
        umin            v2.8b, v2.8b, v23.8b
        tbl             v2.8b, {v28.16b-v31.16b}, v2.8b
        str             d2, [x7, x2]
        add             x2, x2, #8
        sub             x12, x12, #8

52:     cmp             x12, #4
        b.lt            54f
        add             x15, x1, x2, lsl #1
        ldr             d0, [x15]
        sxtl            v2.4s, v0.4h
        sub             v2.4s, v2.4s, v16.4s
        sqshrun         v2.4h, v2.4s, #5
        uqxtn           v2.8b, v2.8h
        umin            v2.8b, v2.8b, v23.8b
        tbl             v2.8b, {v28.16b-v31.16b}, v2.8b
        str             s2, [x7, x2]
        add             x2, x2, #4
        sub             x12, x12, #4

54:     cbz             x12, 60f
55:     ldrsh           w15, [x1, x2, lsl #1]
        sub             w15, w15, w11
        asr             w15, w15, #5
        bic             w15, w15, w15, asr #31
        cmp             w15, #63
        csel            w15, w15, w16, le
        ldrb            w15, [x6, w15, uxtw]
        strb            w15, [x7, x2]
        add             x2, x2, #1
        cmp             x2, x9
        b.lt            55b
        b               60f

        // Specialized 24-bin band (bands 45..49)
        .p2align 4
40:     dup             v16.4s, w11
        add             x15, x1, x2, lsl #1
        ldp             q0, q1, [x15]
        ldr             q6, [x15, #32]
        sxtl            v2.4s, v0.4h
        sxtl2           v3.4s, v0.8h
        sxtl            v4.4s, v1.4h
        sxtl2           v5.4s, v1.8h
        sxtl            v17.4s, v6.4h
        sxtl2           v18.4s, v6.8h
        sub             v2.4s, v2.4s, v16.4s
        sub             v3.4s, v3.4s, v16.4s
        sub             v4.4s, v4.4s, v16.4s
        sub             v5.4s, v5.4s, v16.4s
        sub             v17.4s, v17.4s, v16.4s
        sub             v18.4s, v18.4s, v16.4s
        sqshrun         v2.4h, v2.4s, #5
        sqshrun2        v2.8h, v3.4s, #5
        sqshrun         v4.4h, v4.4s, #5
        sqshrun2        v4.8h, v5.4s, #5
        sqshrun         v17.4h, v17.4s, #5
        sqshrun2        v17.8h, v18.4s, #5
        uqxtn           v2.8b, v2.8h
        uqxtn2          v2.16b, v4.8h
        uqxtn           v17.8b, v17.8h
        umin            v2.16b, v2.16b, v23.16b
        umin            v17.8b, v17.8b, v23.8b
        tbl             v2.16b, {v28.16b-v31.16b}, v2.16b
        tbl             v17.8b, {v28.16b-v31.16b}, v17.8b
        add             x15, x7, x2
        str             q2, [x15]
        str             d17, [x15, #16]
        add             x2, x2, #24
        b               60f

        // Specialized 12-bin band (bands 41..44)
        .p2align 4
41:     dup             v16.4s, w11
        add             x15, x1, x2, lsl #1
        ldr             q0, [x15]
        ldr             d1, [x15, #16]
        sxtl            v2.4s, v0.4h
        sxtl2           v3.4s, v0.8h
        sxtl            v4.4s, v1.4h
        sub             v2.4s, v2.4s, v16.4s
        sub             v3.4s, v3.4s, v16.4s
        sub             v4.4s, v4.4s, v16.4s
        sqshrun         v2.4h, v2.4s, #5
        sqshrun2        v2.8h, v3.4s, #5
        sqshrun         v4.4h, v4.4s, #5
        uqxtn           v2.8b, v2.8h
        uqxtn2          v2.16b, v4.8h
        umin            v2.16b, v2.16b, v23.16b
        tbl             v2.16b, {v28.16b-v31.16b}, v2.16b
        add             x15, x7, x2
        str             d2, [x15], #8
        st1             {v2.s}[2], [x15]
        add             x2, x2, #12
        b               60f

        // Specialized 6-bin band (bands 35..40)
        .p2align 4
42:     dup             v16.4s, w11
        add             x15, x1, x2, lsl #1
        ldr             d0, [x15]
        ldr             s1, [x15, #8]
        sxtl            v2.4s, v0.4h
        sxtl            v3.4s, v1.4h
        sub             v2.4s, v2.4s, v16.4s
        sub             v3.4s, v3.4s, v16.4s
        sqshrun         v2.4h, v2.4s, #5
        sqshrun2        v2.8h, v3.4s, #5
        uqxtn           v2.8b, v2.8h
        umin            v2.8b, v2.8b, v23.8b
        tbl             v2.8b, {v28.16b-v31.16b}, v2.8b
        add             x15, x7, x2
        str             s2, [x15], #4
        st1             {v2.h}[2], [x15]
        add             x2, x2, #6

60:     cmp             x3, x9
        b.gt            30b
99:     ret

        // Special case: snr_offset == -960 -> memset(bap, 0, 256)
90:     movi            v0.16b, #0
        stp             q0, q0, [x7,   #0]
        stp             q0, q0, [x7,  #32]
        stp             q0, q0, [x7,  #64]
        stp             q0, q0, [x7,  #96]
        stp             q0, q0, [x7, #128]
        stp             q0, q0, [x7, #160]
        stp             q0, q0, [x7, #192]
        stp             q0, q0, [x7, #224]
        ret
endfunc

/*
 * int ff_ac3_decode_mantissas_float_aarch64(float *coeffs, const uint8_t *baps,
 *                                           const int8_t *exps, int start_freq,
 *                                           int end_freq, AC3MantDecodeState *st)
 *
 * AC3MantDecodeState offsets:
 *   +0  : const AC3MantFloatTables *tabs
 *   +8  : const uint8_t *buf
 *   +16 : uint32_t *dith_state
 *   +24 : int *dith_index
 *   +32 : float b1_mant[0]
 *   +36 : float b1_mant[1]
 *   +40 : float b2_mant[0]
 *   +44 : float b2_mant[1]
 *   +48 : float b4_mant
 *   +52 : int b1
 *   +56 : int b2
 *   +60 : int b4
 *   +64 : unsigned int bitpos
 *   +68 : unsigned int safe_limit
 *   +72 : int dither
 *
 * AC3MantFloatTables offsets:
 *   +0    : float scale_factors[25]
 *   +128  : float bap1[32][4]
 *   +640  : float bap2[128][4]
 *   +2688 : float bap3[8]
 *   +2720 : float bap4[128][2]
 *   +3744 : float bap5[16]
 *   +3808 : uint8_t qbits[16]
 *   +3824 : uint32_t qmask[16]
 */
function ff_ac3_decode_mantissas_float_aarch64, export=1
        cmp             w3, w4
        b.lt            1f
        mov             w0, w3
        ret

1:      stp             x19, x20, [sp, #-64]!
        stp             x21, x22, [sp, #16]
        stp             x23, x24, [sp, #32]
        stp             x25, x26, [sp, #48]

        sxtw            x3, w3                  // freq
        sxtw            x4, w4                  // end_freq

        ldp             x6, x7, [x5]            // x6 = tabs, x7 = buf
        ldp             x19, x16, [x5, #16]     // x19 = dith_state, x16 = &dith_index
        ldr             w20, [x16]              // w20 = *dith_index

        // Table bases (all offsets < 4096 -> 1 insn each)
        add             x9,  x6, #128           // bap1[32][4]
        add             x10, x6, #640           // bap2[128][4]
        add             x12, x6, #2720          // bap4[128][2] (bap3 is x12 - 32)
        add             x21, x6, #3808          // qbits[16]    (bap5 is x21 - 64)
        add             x22, x6, #3824          // qmask[16]

        // Load grouped mantissa shift registers (s0..s6 are caller-saved)
        ldp             s2, s1, [x5, #32]       // s2 = b1_mant[0], s1 = b1_mant[1]
        ldp             s4, s3, [x5, #40]       // s4 = b2_mant[0], s3 = b2_mant[1]
        ldr             s5, [x5, #48]           // s5 = b4_mant
        ldp             w13, w14, [x5, #52]     // w13 = b1, w14 = b2
        ldp             w15, w8, [x5, #60]      // w15 = b4, w8 = bitpos
        ldp             w11, w23, [x5, #68]     // w11 = safe_limit, w23 = dither

        cmp             w13, #2
        fcsel           s1, s1, s2, eq          // b1_next = (b1 == 2) ? b1_mant[1] : b1_mant[0]
        cmp             w14, #2
        fcsel           s3, s3, s4, eq          // b2_next = (b2 == 2) ? b2_mant[1] : b2_mant[0]

        // NEON constants for 4-wide bap==0 dither and grouped bap 1/2/4 runs
        mov             w24, #181
        dup             v28.4s, w24             // 181
        movz            w16, #0x8000
        movk            w16, #0x5a, lsl #16     // 0x5a8000 = 5931008
        dup             v29.4s, w16             // 5931008
        movi            v30.4s, #127            // IEEE-754 exponent bias
        movi            v27.16b, #0             // zero vector for nodith runs

        .p2align 4
10:     cmp             w8, w11                 // bitpos >= safe_limit?
        b.hs            80f
        ldrb            w16, [x1, x3]           // bap = baps[freq]
11:     cbz             w16, 20f                // bap == 0 (17%..47%)
        cmp             w16, #5
        b.hi            26f                     // bap 6..15 (12%..64%)
        cmp             w16, #1
        b.eq            21f                     // bap == 1 (15%..26%)
        cmp             w16, #3
        b.eq            23f                     // bap == 3 (8%..21%)
        b.lt            22f                     // bap == 2 (6%..11%)
        cmp             w16, #4
        b.eq            24f                     // bap == 4 (5%..11%)

        // case 5: 15-level (4 bits -> 1 mantissa)
25:     lsr             x16, x8, #3
        ldr             w16, [x7, x16]
        and             w17, w8, #7
        add             w8, w8, #4
        rev             w16, w16
        lsl             w16, w16, w17
        lsr             w16, w16, #28
        add             x16, x21, x16, lsl #2
        ldur            s0, [x16, #-64]
        ldrb            w16, [x2, x3]
        ldr             s6, [x6, x16, lsl #2]
        fmul            s0, s0, s6
        str             s0, [x0, x3, lsl #2]
        add             x3, x3, #1
        cmp             x3, x4
        b.lt            10b
        b               80f

        // case 1: 3-level grouped (5 bits -> 3 mantissas) + 3-wide NEON fast path
        .p2align 4
21:     cbz             w13, 41f
        sub             w13, w13, #1
        fmov            s0, s1
        fmov            s1, s2
        ldrb            w16, [x2, x3]
        ldr             s6, [x6, x16, lsl #2]
        fmul            s0, s0, s6
        str             s0, [x0, x3, lsl #2]
        add             x3, x3, #1
        cmp             x3, x4
        b.lt            10b
        b               80f
41:     add             x16, x3, #3
        cmp             x16, x4
        b.gt            31f
        add             x16, x1, x3
        ldrh            w17, [x16, #1]
        cmp             w17, #0x0101            // baps[freq+1]==1 && baps[freq+2]==1?
        b.ne            31f
        // 3-wide NEON bap==1 (w13 stays 0!)
        lsr             x16, x8, #3
        ldr             w16, [x7, x16]
        and             w17, w8, #7
        add             w8, w8, #5
        rev             w16, w16
        lsl             w16, w16, w17
        lsr             w16, w16, #27
        add             x16, x9, x16, lsl #4
        ldr             q16, [x16]              // {m0, m1, m2, 0}
        add             x16, x2, x3
        ldrh            w17, [x16]
        ldrb            w16, [x16, #2]
        orr             w17, w17, w16, lsl #16
        fmov            s17, w17
        uxtl            v17.8h, v17.8b
        uxtl            v17.4s, v17.4h
        sub             v17.4s, v30.4s, v17.4s
        shl             v17.4s, v17.4s, #23
        fmul            v16.4s, v16.4s, v17.4s
        add             x16, x0, x3, lsl #2
        str             d16, [x16], #8
        st1             {v16.s}[2], [x16]
        add             x3, x3, #3
        cmp             x3, x4
        b.ge            80f
        cmp             w8, w11
        b.hs            80f
        ldrb            w16, [x1, x3]
        cmp             w16, #1
        b.eq            41b                     // stay in 3-wide bap==1 loop!
        b               11b
31:     lsr             x16, x8, #3
        ldr             w16, [x7, x16]
        and             w17, w8, #7
        add             w8, w8, #5
        rev             w16, w16
        lsl             w16, w16, w17
        lsr             w16, w16, #27
        add             x16, x9, x16, lsl #4
        ldp             s0, s1, [x16]
        ldr             s2, [x16, #8]
        mov             w13, #2
        b               70f

        // case 3: 7-level (3 bits -> 1 mantissa)
        .p2align 4
23:     lsr             x16, x8, #3
        ldr             w16, [x7, x16]
        and             w17, w8, #7
        add             w8, w8, #3
        rev             w16, w16
        lsl             w16, w16, w17
        lsr             w16, w16, #29
        add             x16, x12, x16, lsl #2
        ldur            s0, [x16, #-32]
        ldrb            w16, [x2, x3]
        ldr             s6, [x6, x16, lsl #2]
        fmul            s0, s0, s6
        str             s0, [x0, x3, lsl #2]
        add             x3, x3, #1
        cmp             x3, x4
        b.lt            10b
        b               80f

        // case 2: 5-level grouped (7 bits -> 3 mantissas) + 3-wide NEON fast path
        .p2align 4
22:     cbz             w14, 42f
        sub             w14, w14, #1
        fmov            s0, s3
        fmov            s3, s4
        ldrb            w16, [x2, x3]
        ldr             s6, [x6, x16, lsl #2]
        fmul            s0, s0, s6
        str             s0, [x0, x3, lsl #2]
        add             x3, x3, #1
        cmp             x3, x4
        b.lt            10b
        b               80f
42:     add             x16, x3, #3
        cmp             x16, x4
        b.gt            32f
        add             x16, x1, x3
        ldrh            w17, [x16, #1]
        cmp             w17, #0x0202            // baps[freq+1]==2 && baps[freq+2]==2?
        b.ne            32f
        // 3-wide NEON bap==2 (w14 stays 0!)
        lsr             x16, x8, #3
        ldr             w16, [x7, x16]
        and             w17, w8, #7
        add             w8, w8, #7
        rev             w16, w16
        lsl             w16, w16, w17
        lsr             w16, w16, #25
        add             x16, x10, x16, lsl #4
        ldr             q16, [x16]              // {m0, m1, m2, 0}
        add             x16, x2, x3
        ldrh            w17, [x16]
        ldrb            w16, [x16, #2]
        orr             w17, w17, w16, lsl #16
        fmov            s17, w17
        uxtl            v17.8h, v17.8b
        uxtl            v17.4s, v17.4h
        sub             v17.4s, v30.4s, v17.4s
        shl             v17.4s, v17.4s, #23
        fmul            v16.4s, v16.4s, v17.4s
        add             x16, x0, x3, lsl #2
        str             d16, [x16], #8
        st1             {v16.s}[2], [x16]
        add             x3, x3, #3
        cmp             x3, x4
        b.ge            80f
        cmp             w8, w11
        b.hs            80f
        ldrb            w16, [x1, x3]
        cmp             w16, #2
        b.eq            42b                     // stay in 3-wide bap==2 loop!
        b               11b
32:     lsr             x16, x8, #3
        ldr             w16, [x7, x16]
        and             w17, w8, #7
        add             w8, w8, #7
        rev             w16, w16
        lsl             w16, w16, w17
        lsr             w16, w16, #25
        add             x16, x10, x16, lsl #4
        ldp             s0, s3, [x16]
        ldr             s4, [x16, #8]
        mov             w14, #2
        b               70f

        // case 4: 11-level grouped (7 bits -> 2 mantissas) + 2-wide NEON fast path
        .p2align 4
24:     cbz             w15, 44f
        mov             w15, #0
        fmov            s0, s5
        ldrb            w16, [x2, x3]
        ldr             s6, [x6, x16, lsl #2]
        fmul            s0, s0, s6
        str             s0, [x0, x3, lsl #2]
        add             x3, x3, #1
        cmp             x3, x4
        b.lt            10b
        b               80f
44:     add             x16, x3, #2
        cmp             x16, x4
        b.gt            34f
        add             x16, x1, x3
        ldrb            w17, [x16, #1]
        cmp             w17, #4                 // baps[freq+1]==4?
        b.ne            34f
        // 2-wide NEON bap==4 (w15 stays 0!)
        lsr             x16, x8, #3
        ldr             w16, [x7, x16]
        and             w17, w8, #7
        add             w8, w8, #7
        rev             w16, w16
        lsl             w16, w16, w17
        lsr             w16, w16, #25
        add             x16, x12, x16, lsl #3
        ldr             d16, [x16]              // {m0, m1}
        ldrh            w17, [x2, x3]
        fmov            s17, w17
        uxtl            v17.8h, v17.8b
        uxtl            v17.4s, v17.4h
        sub             v17.4s, v30.4s, v17.4s
        shl             v17.4s, v17.4s, #23
        fmul            v16.2s, v16.2s, v17.2s
        add             x16, x0, x3, lsl #2
        str             d16, [x16]
        add             x3, x3, #2
        cmp             x3, x4
        b.ge            80f
        cmp             w8, w11
        b.hs            80f
        ldrb            w16, [x1, x3]
        cmp             w16, #4
        b.eq            44b                     // stay in 2-wide bap==4 loop!
        b               11b
34:     lsr             x16, x8, #3
        ldr             w16, [x7, x16]
        and             w17, w8, #7
        add             w8, w8, #7
        rev             w16, w16
        lsl             w16, w16, w17
        lsr             w16, w16, #25
        add             x16, x12, x16, lsl #3
        ldp             s0, s5, [x16]
        mov             w15, #1
        b               70f

        // case 0: 8-wide / 4-wide NEON fast path for consecutive bap==0 runs
        .p2align 4
20:     cbz             w23, 28f                // nodith fast path
        // dither == 1: try 8-wide NEON first!
27:     add             x16, x3, #8
        cmp             x16, x4
        b.gt            47f                     // < 8 bins left -> try 4-wide
        ldr             x16, [x1, x3]           // check 8 consecutive baps
        cbnz            x16, 47f                // not 8 zeros -> try 4-wide
        and             w25, w20, #63           // p0
        sub             w17, w20, #24
        and             w17, w17, #63           // p24
        sub             w16, w20, #55
        and             w16, w16, #63           // p55
        cmp             w25, #56
        b.hi            47f
        cmp             w17, #56
        b.hi            47f
        cmp             w16, #56
        b.hi            47f
        // 8-wide NEON ALFG + exact IEEE-754 2^(-exp) scaling!
        add             x17, x19, x17, lsl #2
        ldp             q16, q18, [x17]         // state[p24..p24+7]
        add             x16, x19, x16, lsl #2
        ldp             q17, q19, [x16]         // state[p55..p55+7]
        add             w20, w20, #8
        add             v16.4s, v16.4s, v17.4s
        add             v18.4s, v18.4s, v19.4s
        add             x16, x19, x25, lsl #2
        stp             q16, q18, [x16]         // state[p0..p0+7]
        ldr             d17, [x2, x3]           // 8 x uint8 exps[freq..freq+7]
        ushr            v16.4s, v16.4s, #8
        ushr            v18.4s, v18.4s, #8
        mul             v16.4s, v16.4s, v28.4s
        mul             v18.4s, v18.4s, v28.4s
        uxtl            v17.8h, v17.8b
        ushr            v16.4s, v16.4s, #8
        ushr            v18.4s, v18.4s, #8
        uxtl            v19.4s, v17.4h          // exp[0..3]
        uxtl2           v17.4s, v17.8h          // exp[4..7]
        sub             v16.4s, v16.4s, v29.4s
        sub             v18.4s, v18.4s, v29.4s
        sub             v19.4s, v30.4s, v19.4s  // 127 - exp[0..3]
        sub             v17.4s, v30.4s, v17.4s  // 127 - exp[4..7]
        scvtf           v16.4s, v16.4s
        scvtf           v18.4s, v18.4s
        shl             v19.4s, v19.4s, #23
        shl             v17.4s, v17.4s, #23
        fmul            v16.4s, v16.4s, v19.4s
        fmul            v18.4s, v18.4s, v17.4s
        add             x16, x0, x3, lsl #2
        stp             q16, q18, [x16]
        add             x3, x3, #8
        cmp             x3, x4
        b.ge            80f
        ldrb            w16, [x1, x3]
        cbz             w16, 27b                // stay in 8-wide bap==0 loop!
        b               11b

        // 4-wide NEON bap==0 dither
47:     add             x16, x3, #4
        cmp             x16, x4
        b.gt            29f                     // < 4 bins left -> scalar 29:
        ldr             w16, [x1, x3]           // check 4 consecutive baps
        cbnz            w16, 29f                // < 4 zeros -> scalar 29:
        and             w25, w20, #63           // p0
        sub             w17, w20, #24
        and             w17, w17, #63           // p24
        sub             w16, w20, #55
        and             w16, w16, #63           // p55
        cmp             w25, #60
        b.hi            39f                     // ring wrap -> 1 scalar step then return to 27:
        cmp             w17, #60
        b.hi            39f
        cmp             w16, #60
        b.hi            39f
        add             x17, x19, x17, lsl #2
        ldr             q16, [x17]              // state[p24..p24+3]
        add             x16, x19, x16, lsl #2
        ldr             q17, [x16]              // state[p55..p55+3]
        add             w20, w20, #4
        add             v16.4s, v16.4s, v17.4s
        add             x16, x19, x25, lsl #2
        str             q16, [x16]              // state[p0..p0+3]
        ldr             s17, [x2, x3]           // 4 x uint8 exps[freq..freq+3]
        ushr            v16.4s, v16.4s, #8
        mul             v16.4s, v16.4s, v28.4s
        uxtl            v17.8h, v17.8b
        ushr            v16.4s, v16.4s, #8
        uxtl            v17.4s, v17.4h
        sub             v16.4s, v16.4s, v29.4s
        sub             v17.4s, v30.4s, v17.4s  // 127 - exp
        scvtf           v16.4s, v16.4s
        shl             v17.4s, v17.4s, #23     // 2^(-exp)
        fmul            v16.4s, v16.4s, v17.4s
        add             x16, x0, x3, lsl #2
        str             q16, [x16]
        add             x3, x3, #4
        cmp             x3, x4
        b.ge            80f
        ldrb            w16, [x1, x3]
        cbz             w16, 27b                // re-enter 8-wide check!
        b               11b

        // Ring wrap single scalar step -> returns to 4-wide 27:
        .p2align 4
39:     sub             w16, w20, #24
        sub             w17, w20, #55
        and             w16, w16, #63
        and             w17, w17, #63
        ldr             w16, [x19, x16, lsl #2]
        ldr             w17, [x19, x17, lsl #2]
        add             w16, w16, w17
        and             w17, w20, #63
        add             w20, w20, #1
        str             w16, [x19, x17, lsl #2]
        lsr             w16, w16, #8
        mul             w16, w16, w24
        lsr             w16, w16, #8
        sub             w16, w16, #0x5a8, lsl #12
        scvtf           s0, w16
        ldrb            w16, [x2, x3]
        ldr             s6, [x6, x16, lsl #2]
        fmul            s0, s0, s6
        str             s0, [x0, x3, lsl #2]
        add             x3, x3, #1
        cmp             x3, x4
        b.ge            80f
        ldrb            w16, [x1, x3]
        cbz             w16, 27b
        b               11b

        // Short-run (< 4 zeros) scalar dither loop -> stays in 29b (no repeated bap4 mispredicts!)
        .p2align 4
29:     sub             w16, w20, #24
        sub             w17, w20, #55
        and             w16, w16, #63
        and             w17, w17, #63
        ldr             w16, [x19, x16, lsl #2]
        ldr             w17, [x19, x17, lsl #2]
        add             w16, w16, w17
        and             w17, w20, #63
        add             w20, w20, #1
        str             w16, [x19, x17, lsl #2]
        lsr             w16, w16, #8
        mul             w16, w16, w24
        lsr             w16, w16, #8
        sub             w16, w16, #0x5a8, lsl #12
        scvtf           s0, w16
        ldrb            w16, [x2, x3]
        ldr             s6, [x6, x16, lsl #2]
        fmul            s0, s0, s6
        str             s0, [x0, x3, lsl #2]
        add             x3, x3, #1
        cmp             x3, x4
        b.ge            80f
        ldrb            w16, [x1, x3]
        cbz             w16, 29b
        b               11b

        // bap == 0, nodith fast path
        .p2align 4
28:     add             x16, x3, #4
        cmp             x16, x4
        b.gt            38f
        ldr             w16, [x1, x3]
        cbnz            w16, 38f
        add             x16, x0, x3, lsl #2
        str             q27, [x16]
        add             x3, x3, #4
        cmp             x3, x4
        b.ge            80f
        ldrb            w16, [x1, x3]
        cbz             w16, 28b
        b               11b
38:     str             wzr, [x0, x3, lsl #2]
        add             x3, x3, #1
        cmp             x3, x4
        b.ge            80f
        ldrb            w16, [x1, x3]
        cbz             w16, 38b
        b               11b

        // case 6..15: tight self-looping direct L1d read (1-cycle bitpos critical path!)
        .p2align 4
26:     cmp             w16, #15
        b.hi            80f                     // invalid bap > 15 -> C tail
        lsr             x17, x8, #3             // byte_pos = bitpos >> 3
        ldr             w17, [x7, x17]          // unaligned 32-bit L1d load
        ldrb            w25, [x21, x16]         // qbits
        ldr             w16, [x22, x16, lsl #2] // qmask
        rev             w17, w17
        and             w26, w8, #7             // bit_off = bitpos & 7
        add             w8, w8, w25             // bitpos += qbits (1-cycle critical path!)
        lsl             w17, w17, w26
        asr             w17, w17, #8            // top 24 bits sign-extended
        and             w16, w16, w17
        scvtf           s0, w16
        ldrb            w16, [x2, x3]
        ldr             s6, [x6, x16, lsl #2]
        fmul            s0, s0, s6
        str             s0, [x0, x3, lsl #2]
        add             x3, x3, #1
        cmp             x3, x4
        b.ge            80f
        cmp             w8, w11
        b.hs            80f
        ldrb            w16, [x1, x3]
        cmp             w16, #5
        b.hi            26b                     // stay directly in bap 6..15 loop!
        b               11b

        // Scale by 2^-exp and store (shared for scalar bap 1..5)
        .p2align 4
70:     ldrb            w16, [x2, x3]
        ldr             s6, [x6, x16, lsl #2]
        fmul            s0, s0, s6
        str             s0, [x0, x3, lsl #2]
        add             x3, x3, #1
        cmp             x3, x4
        b.lt            10b

80:     ldr             x16, [x5, #24]          // &dith_index
        str             w20, [x16]              // write back dith_index
        stp             s2, s1, [x5, #32]       // b1_mant[0] = b1_last, b1_mant[1] = b1_next
        stp             s4, s3, [x5, #40]       // b2_mant[0] = b2_last, b2_mant[1] = b2_next
        str             s5, [x5, #48]           // b4_mant = b4_next
        stp             w13, w14, [x5, #52]     // b1, b2
        stp             w15, w8, [x5, #60]      // b4, bitpos

        mov             w0, w3                  // return freq

        ldp             x25, x26, [sp, #48]
        ldp             x23, x24, [sp, #32]
        ldp             x21, x22, [sp, #16]
        ldp             x19, x20, [sp], #64
        ret
endfunc


/*
 * void ff_ac3_extract_exponents_deckard_neon(uint8_t *exp, const int32_t *coef, int nb_coefs)
 * 8x unrolled (32 elements/iter) with single vector sub and stp q0, q4.
 */
function ff_ac3_extract_exponents_deckard_neon, export=1
        movi            v16.16b, #8
        cmp             w2, #32
        b.lt            10f

        .p2align 4
1:      ldp             q0, q1, [x1], #32
        ldp             q2, q3, [x1], #32
        ldp             q4, q5, [x1], #32
        ldp             q6, q7, [x1], #32
        abs             v0.4s, v0.4s
        abs             v1.4s, v1.4s
        abs             v2.4s, v2.4s
        abs             v3.4s, v3.4s
        abs             v4.4s, v4.4s
        abs             v5.4s, v5.4s
        abs             v6.4s, v6.4s
        abs             v7.4s, v7.4s
        clz             v0.4s, v0.4s
        clz             v1.4s, v1.4s
        clz             v2.4s, v2.4s
        clz             v3.4s, v3.4s
        clz             v4.4s, v4.4s
        clz             v5.4s, v5.4s
        clz             v6.4s, v6.4s
        clz             v7.4s, v7.4s
        uzp1            v0.8h, v0.8h, v1.8h
        uzp1            v2.8h, v2.8h, v3.8h
        uzp1            v4.8h, v4.8h, v5.8h
        uzp1            v6.8h, v6.8h, v7.8h
        uzp1            v0.16b, v0.16b, v2.16b
        uzp1            v4.16b, v4.16b, v6.16b
        sub             v0.16b, v0.16b, v16.16b
        sub             v4.16b, v4.16b, v16.16b
        stp             q0, q4, [x0], #32
        sub             w2, w2, #32
        cmp             w2, #32
        b.ge            1b

10:     cmp             w2, #16
        b.lt            2f
        ldp             q0, q1, [x1], #32
        ldp             q2, q3, [x1], #32
        abs             v0.4s, v0.4s
        abs             v1.4s, v1.4s
        abs             v2.4s, v2.4s
        abs             v3.4s, v3.4s
        clz             v0.4s, v0.4s
        clz             v1.4s, v1.4s
        clz             v2.4s, v2.4s
        clz             v3.4s, v3.4s
        uzp1            v0.8h, v0.8h, v1.8h
        uzp1            v2.8h, v2.8h, v3.8h
        uzp1            v0.16b, v0.16b, v2.16b
        sub             v0.16b, v0.16b, v16.16b
        str             q0, [x0], #16
        sub             w2, w2, #16

2:      cmp             w2, #4
        b.lt            4f
3:      ldr             q0, [x1], #16
        abs             v0.4s, v0.4s
        clz             v0.4s, v0.4s
        uzp1            v0.8h, v0.8h, v0.8h
        uzp1            v0.8b, v0.8b, v0.8b
        sub             v0.8b, v0.8b, v16.8b
        str             s0, [x0], #4
        sub             w2, w2, #4
        cmp             w2, #4
        b.ge            3b

4:      cmp             w2, #0
        b.le            6f
5:      ldr             w3, [x1], #4
        cmp             w3, #0
        cneg            w3, w3, mi
        clz             w3, w3
        sub             w3, w3, #8
        strb            w3, [x0], #1
        subs            w2, w2, #1
        b.gt            5b
6:      ret
endfunc

/*
 * void ff_ac3_sum_square_butterfly_int32_deckard_neon(int64_t sum[4],
 *                                                     const int32_t *coef0,
 *                                                     const int32_t *coef1,
 *                                                     int len)
 * 8 elements/iter with 4 independent accumulator chains (breaks smlal latency).
 */
function ff_ac3_sum_square_butterfly_int32_deckard_neon, export=1
        movi            v0.2d,  #0              // a^2 acc0
        movi            v1.2d,  #0              // b^2 acc0
        movi            v2.2d,  #0              // a*b acc0
        movi            v3.2d,  #0              // a^2 acc1
        movi            v4.2d,  #0              // b^2 acc1
        movi            v5.2d,  #0              // a*b acc1
        movi            v6.2d,  #0              // a^2 acc2
        movi            v7.2d,  #0              // b^2 acc2
        movi            v20.2d, #0              // a*b acc2
        movi            v21.2d, #0              // a^2 acc3
        movi            v22.2d, #0              // b^2 acc3
        movi            v23.2d, #0              // a*b acc3

        cmp             w3, #8
        b.lt            2f

        .p2align 4
1:      ldp             q16, q17, [x1], #32
        ldp             q18, q19, [x2], #32
        smlal           v0.2d,  v16.2s, v16.2s
        smlal           v1.2d,  v18.2s, v18.2s
        smlal           v2.2d,  v16.2s, v18.2s
        smlal2          v3.2d,  v16.4s, v16.4s
        smlal2          v4.2d,  v18.4s, v18.4s
        smlal2          v5.2d,  v16.4s, v18.4s
        smlal           v6.2d,  v17.2s, v17.2s
        smlal           v7.2d,  v19.2s, v19.2s
        smlal           v20.2d, v17.2s, v19.2s
        smlal2          v21.2d, v17.4s, v17.4s
        smlal2          v22.2d, v19.4s, v19.4s
        smlal2          v23.2d, v17.4s, v19.4s
        sub             w3, w3, #8
        cmp             w3, #8
        b.ge            1b

        add             v0.2d, v0.2d, v3.2d
        add             v1.2d, v1.2d, v4.2d
        add             v2.2d, v2.2d, v5.2d
        add             v6.2d, v6.2d, v21.2d
        add             v7.2d, v7.2d, v22.2d
        add             v20.2d, v20.2d, v23.2d
        add             v0.2d, v0.2d, v6.2d
        add             v1.2d, v1.2d, v7.2d
        add             v2.2d, v2.2d, v20.2d

2:      cmp             w3, #2
        b.lt            4f
3:      ldr             d16, [x1], #8
        ldr             d18, [x2], #8
        smlal           v0.2d, v16.2s, v16.2s
        smlal           v1.2d, v18.2s, v18.2s
        smlal           v2.2d, v16.2s, v18.2s
        sub             w3, w3, #2
        cmp             w3, #2
        b.ge            3b

4:      addp            d0, v0.2d
        addp            d1, v1.2d
        addp            d2, v2.2d

        cmp             w3, #0
        b.le            5f
        ldrsw           x4, [x1]
        ldrsw           x5, [x2]
        fmov            x6, d0
        fmov            x7, d1
        fmov            x8, d2
        madd            x6, x4, x4, x6
        madd            x7, x5, x5, x7
        madd            x8, x4, x5, x8
        fmov            d0, x6
        fmov            d1, x7
        fmov            d2, x8

5:      add             d4, d0, d1              // a^2 + b^2
        shl             d2, d2, #1              // 2ab
        add             d3, d4, d2              // sum[2] = (a+b)^2
        sub             d4, d4, d2              // sum[3] = (a-b)^2
        stp             d0, d1, [x0]
        stp             d3, d4, [x0, #16]
        ret
endfunc

/*
 * void ff_ac3_sum_square_butterfly_float_deckard_neon(float sum[4],
 *                                                     const float *coef0,
 *                                                     const float *coef1,
 *                                                     int len)
 * 16 floats/iter with 2 independent accumulator sets (breaks fmla latency).
 */
function ff_ac3_sum_square_butterfly_float_deckard_neon, export=1
        movi            v0.4s, #0
        movi            v1.4s, #0
        movi            v2.4s, #0
        movi            v3.4s, #0
        movi            v4.4s, #0
        movi            v5.4s, #0
        movi            v6.4s, #0
        movi            v7.4s, #0

        cmp             w3, #16
        b.lt            2f

        .p2align 4
1:      ldp             q16, q17, [x1], #32
        ldp             q18, q19, [x2], #32
        fadd            v20.4s, v16.4s, v18.4s
        fsub            v21.4s, v16.4s, v18.4s
        fadd            v22.4s, v17.4s, v19.4s
        fsub            v23.4s, v17.4s, v19.4s
        fmla            v0.4s, v16.4s, v16.4s
        fmla            v1.4s, v18.4s, v18.4s
        fmla            v2.4s, v20.4s, v20.4s
        fmla            v3.4s, v21.4s, v21.4s
        fmla            v4.4s, v17.4s, v17.4s
        fmla            v5.4s, v19.4s, v19.4s
        fmla            v6.4s, v22.4s, v22.4s
        fmla            v7.4s, v23.4s, v23.4s

        ldp             q24, q25, [x1], #32
        ldp             q26, q27, [x2], #32
        fadd            v28.4s, v24.4s, v26.4s
        fsub            v29.4s, v24.4s, v26.4s
        fadd            v30.4s, v25.4s, v27.4s
        fsub            v31.4s, v25.4s, v27.4s
        fmla            v0.4s, v24.4s, v24.4s
        fmla            v1.4s, v26.4s, v26.4s
        fmla            v2.4s, v28.4s, v28.4s
        fmla            v3.4s, v29.4s, v29.4s
        fmla            v4.4s, v25.4s, v25.4s
        fmla            v5.4s, v27.4s, v27.4s
        fmla            v6.4s, v30.4s, v30.4s
        fmla            v7.4s, v31.4s, v31.4s

        sub             w3, w3, #16
        cmp             w3, #16
        b.ge            1b

        fadd            v0.4s, v0.4s, v4.4s
        fadd            v1.4s, v1.4s, v5.4s
        fadd            v2.4s, v2.4s, v6.4s
        fadd            v3.4s, v3.4s, v7.4s

2:      cmp             w3, #4
        b.lt            4f
3:      ldr             q16, [x1], #16
        ldr             q18, [x2], #16
        fadd            v20.4s, v16.4s, v18.4s
        fsub            v21.4s, v16.4s, v18.4s
        fmla            v0.4s, v16.4s, v16.4s
        fmla            v1.4s, v18.4s, v18.4s
        fmla            v2.4s, v20.4s, v20.4s
        fmla            v3.4s, v21.4s, v21.4s
        sub             w3, w3, #4
        cmp             w3, #4
        b.ge            3b

4:      faddp           v0.4s, v0.4s, v1.4s
        faddp           v2.4s, v2.4s, v3.4s
        faddp           v0.4s, v0.4s, v2.4s
        str             q0, [x0]
        ret
endfunc

/*
 * void ff_ac3_exponent_min_deckard_neon(uint8_t *exp, int num_reuse_blocks, int nb_coefs)
 * 32 bytes/iter unrolled reduction trees for num_reuse_blocks 1..5 + generic fallback.
 */
function ff_ac3_exponent_min_deckard_neon, export=1
        cbz             w1, 99f
        cmp             w2, #0
        b.le            99f

        cmp             w1, #5
        b.hi            80f
        cmp             w1, #1
        b.eq            10f
        cmp             w1, #2
        b.eq            20f
        cmp             w1, #3
        b.eq            30f
        cmp             w1, #4
        b.eq            40f

        // num_reuse_blocks == 5
        add             x3, x0, #256
        add             x4, x0, #512
        add             x5, x0, #768
        add             x6, x0, #1024
        add             x7, x0, #1280
        cmp             w2, #32
        b.lt            52f
        .p2align 4
51:     ldp             q0,  q1,  [x0]
        ldp             q2,  q3,  [x3], #32
        ldp             q4,  q5,  [x4], #32
        ldp             q6,  q7,  [x5], #32
        ldp             q16, q17, [x6], #32
        ldp             q18, q19, [x7], #32
        umin            v0.16b,  v0.16b,  v2.16b
        umin            v1.16b,  v1.16b,  v3.16b
        umin            v4.16b,  v4.16b,  v6.16b
        umin            v5.16b,  v5.16b,  v7.16b
        umin            v16.16b, v16.16b, v18.16b
        umin            v17.16b, v17.16b, v19.16b
        umin            v0.16b,  v0.16b,  v4.16b
        umin            v1.16b,  v1.16b,  v5.16b
        umin            v0.16b,  v0.16b,  v16.16b
        umin            v1.16b,  v1.16b,  v17.16b
        stp             q0,  q1,  [x0], #32
        sub             w2, w2, #32
        cmp             w2, #32
        b.ge            51b
52:     cmp             w2, #0
        b.le            99f
        ldr             q0,  [x0]
        ldr             q2,  [x3]
        ldr             q4,  [x4]
        ldr             q6,  [x5]
        ldr             q16, [x6]
        ldr             q18, [x7]
        umin            v0.16b,  v0.16b,  v2.16b
        umin            v4.16b,  v4.16b,  v6.16b
        umin            v16.16b, v16.16b, v18.16b
        umin            v0.16b,  v0.16b,  v4.16b
        umin            v0.16b,  v0.16b,  v16.16b
        str             q0,  [x0]
        ret

        // num_reuse_blocks == 1
        .p2align 4
10:     add             x3, x0, #256
        cmp             w2, #64
        b.lt            12f
11:     ldp             q0, q1, [x0]
        ldp             q2, q3, [x0, #32]
        ldp             q4, q5, [x3], #32
        ldp             q6, q7, [x3], #32
        umin            v0.16b, v0.16b, v4.16b
        umin            v1.16b, v1.16b, v5.16b
        umin            v2.16b, v2.16b, v6.16b
        umin            v3.16b, v3.16b, v7.16b
        stp             q0, q1, [x0], #32
        stp             q2, q3, [x0], #32
        sub             w2, w2, #64
        cmp             w2, #64
        b.ge            11b
12:     cmp             w2, #0
        b.le            99f
13:     ldr             q0, [x0]
        ldr             q4, [x3], #16
        umin            v0.16b, v0.16b, v4.16b
        str             q0, [x0], #16
        subs            w2, w2, #16
        b.gt            13b
        ret

        // num_reuse_blocks == 2
        .p2align 4
20:     add             x3, x0, #256
        add             x4, x0, #512
        cmp             w2, #32
        b.lt            22f
21:     ldp             q0, q1, [x0]
        ldp             q2, q3, [x3], #32
        ldp             q4, q5, [x4], #32
        umin            v0.16b, v0.16b, v2.16b
        umin            v1.16b, v1.16b, v3.16b
        umin            v0.16b, v0.16b, v4.16b
        umin            v1.16b, v1.16b, v5.16b
        stp             q0, q1, [x0], #32
        sub             w2, w2, #32
        cmp             w2, #32
        b.ge            21b
22:     cmp             w2, #0
        b.le            99f
        ldr             q0, [x0]
        ldr             q2, [x3]
        ldr             q4, [x4]
        umin            v0.16b, v0.16b, v2.16b
        umin            v0.16b, v0.16b, v4.16b
        str             q0, [x0]
        ret

        // num_reuse_blocks == 3
        .p2align 4
30:     add             x3, x0, #256
        add             x4, x0, #512
        add             x5, x0, #768
        cmp             w2, #32
        b.lt            32f
31:     ldp             q0, q1, [x0]
        ldp             q2, q3, [x3], #32
        ldp             q4, q5, [x4], #32
        ldp             q6, q7, [x5], #32
        umin            v0.16b, v0.16b, v2.16b
        umin            v1.16b, v1.16b, v3.16b
        umin            v4.16b, v4.16b, v6.16b
        umin            v5.16b, v5.16b, v7.16b
        umin            v0.16b, v0.16b, v4.16b
        umin            v1.16b, v1.16b, v5.16b
        stp             q0, q1, [x0], #32
        sub             w2, w2, #32
        cmp             w2, #32
        b.ge            31b
32:     cmp             w2, #0
        b.le            99f
        ldr             q0, [x0]
        ldr             q2, [x3]
        ldr             q4, [x4]
        ldr             q6, [x5]
        umin            v0.16b, v0.16b, v2.16b
        umin            v4.16b, v4.16b, v6.16b
        umin            v0.16b, v0.16b, v4.16b
        str             q0, [x0]
        ret

        // num_reuse_blocks == 4
        .p2align 4
40:     add             x3, x0, #256
        add             x4, x0, #512
        add             x5, x0, #768
        add             x6, x0, #1024
        cmp             w2, #32
        b.lt            42f
41:     ldp             q0,  q1,  [x0]
        ldp             q2,  q3,  [x3], #32
        ldp             q4,  q5,  [x4], #32
        ldp             q6,  q7,  [x5], #32
        ldp             q16, q17, [x6], #32
        umin            v0.16b, v0.16b, v2.16b
        umin            v1.16b, v1.16b, v3.16b
        umin            v4.16b, v4.16b, v6.16b
        umin            v5.16b, v5.16b, v7.16b
        umin            v0.16b, v0.16b, v4.16b
        umin            v1.16b, v1.16b, v5.16b
        umin            v0.16b, v0.16b, v16.16b
        umin            v1.16b, v1.16b, v17.16b
        stp             q0,  q1,  [x0], #32
        sub             w2, w2, #32
        cmp             w2, #32
        b.ge            41b
42:     cmp             w2, #0
        b.le            99f
        ldr             q0,  [x0]
        ldr             q2,  [x3]
        ldr             q4,  [x4]
        ldr             q6,  [x5]
        ldr             q16, [x6]
        umin            v0.16b, v0.16b, v2.16b
        umin            v4.16b, v4.16b, v6.16b
        umin            v0.16b, v0.16b, v4.16b
        umin            v0.16b, v0.16b, v16.16b
        str             q0,  [x0]
        ret

        // Generic fallback for num_reuse_blocks > 5
80:     ldr             q0, [x0]
        mov             w3, w1
        add             x4, x0, #256
81:     ldr             q1, [x4]
        add             x4, x4, #256
        umin            v0.16b, v0.16b, v1.16b
        subs            w3, w3, #1
        b.gt            81b
        str             q0, [x0], #16
        subs            w2, w2, #16
        b.gt            80b
99:     ret
endfunc

/*
 * int ff_ac3_compute_mantissa_size_deckard_neon(const uint16_t mant_cnt[6][16])
 * Branchless NEON sum across all 6 blocks using sqdmulh reciprocal division.
 */
function ff_ac3_compute_mantissa_size_deckard_neon, export=1
        movrel          x1, ac3_mant_size_mul
        movrel          x2, X(ff_ac3_bap_bits)
        ldp             q26, q27, [x1]          // v26 = mul1, v27 = mul2
        ldp             q28, q29, [x2]          // ff_ac3_bap_bits[0..15]

        ldp             q0,  q1,  [x0,   #0]    // block 0
        ldp             q2,  q3,  [x0,  #32]    // block 1
        ldp             q4,  q5,  [x0,  #64]    // block 2
        ldp             q6,  q7,  [x0,  #96]    // block 3
        ldp             q16, q17, [x0, #128]    // block 4
        ldp             q18, q19, [x0, #160]    // block 5

        // Linear bap sums across all 6 blocks (for bap 3, 5..15)
        add             v20.8h, v0.8h,  v2.8h
        add             v21.8h, v1.8h,  v3.8h
        add             v22.8h, v4.8h,  v6.8h
        add             v23.8h, v5.8h,  v7.8h
        add             v24.8h, v16.8h, v18.8h
        add             v25.8h, v17.8h, v19.8h
        add             v20.8h, v20.8h, v22.8h
        add             v21.8h, v21.8h, v23.8h
        add             v20.8h, v20.8h, v24.8h
        add             v21.8h, v21.8h, v25.8h

        // Grouped bap floor division per block: bap1/3, bap2/3, bap4>>1
        sqdmulh         v0.8h,  v0.8h,  v26.8h
        sqdmulh         v2.8h,  v2.8h,  v26.8h
        sqdmulh         v4.8h,  v4.8h,  v26.8h
        sqdmulh         v6.8h,  v6.8h,  v26.8h
        sqdmulh         v16.8h, v16.8h, v26.8h
        sqdmulh         v18.8h, v18.8h, v26.8h

        add             v0.8h,  v0.8h,  v2.8h
        add             v4.8h,  v4.8h,  v6.8h
        add             v16.8h, v16.8h, v18.8h
        add             v0.8h,  v0.8h,  v4.8h
        add             v0.8h,  v0.8h,  v16.8h

        umull           v30.4s, v20.4h, v28.4h
        umlal2          v30.4s, v20.8h, v28.8h
        umlal           v30.4s, v21.4h, v29.4h
        umlal2          v30.4s, v21.8h, v29.8h
        umlal           v30.4s, v0.4h,  v27.4h
        umlal2          v30.4s, v0.8h,  v27.8h

        addv            s30, v30.4s
        fmov            w0, s30
        ret
endfunc
