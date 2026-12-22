/*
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

#include <string.h>

#include "checkasm.h"

#include "libavcodec/proresdsp.h"

#include "libavutil/common.h"
#include "libavutil/internal.h"
#include "libavutil/mem_internal.h"

#define IN_IDCT_DEPTH 16
#define PRORES_ONLY

#define BIT_DEPTH 10
#define EXTRA_SHIFT
#include "libavcodec/simple_idct_template.c"
#undef BIT_DEPTH
#undef EXTRA_SHIFT

#define BIT_DEPTH 12
#include "libavcodec/simple_idct_template.c"
#undef BIT_DEPTH
#undef IN_IDCT_DEPTH

#define IN_IDCT_DEPTH 32
#define BIT_DEPTH 16
#include "libavcodec/simple_idct_template.c"
#undef BIT_DEPTH
#undef IN_IDCT_DEPTH

#define CLIP_MIN (1 << 2)
#define CLIP_MAX_10 ((1 << 10) - CLIP_MIN - 1)
#define CLIP_MAX_12 ((1 << 12) - CLIP_MIN - 1)

#define BLOCK_SIZE 64

static void permute_block(int16_t *dst, const int16_t *src, const uint8_t *perm)
{
    for (int i = 0; i < BLOCK_SIZE; i++)
        dst[i] = src[perm[i]];
}

static void ref_idct_put_10(uint16_t *dst, ptrdiff_t linesize,
                            const int16_t *src_block, const int16_t *src_qmat)
{
    int16_t block[BLOCK_SIZE];

    for (int i = 0; i < BLOCK_SIZE; i++)
        block[i] = src_block[i] * src_qmat[i];

    for (int i = 0; i < 8; i++)
        idctRowCondDC_extrashift_10(block + i * 8, 2);

    for (int i = 0; i < 8; i++) {
        block[i] += 8192;
        idctSparseCol_extrashift_10(block + i);
    }

    for (int y = 0; y < 8; y++)
        for (int x = 0; x < 8; x++)
            dst[y * (linesize >> 1) + x] = av_clip(block[y * 8 + x], CLIP_MIN, CLIP_MAX_10);
}

static void ref_idct_put_12(uint16_t *dst, ptrdiff_t linesize,
                            const int16_t *src_block, const int16_t *src_qmat)
{
    int16_t block[BLOCK_SIZE];

    for (int i = 0; i < BLOCK_SIZE; i++)
        block[i] = src_block[i] * src_qmat[i];

    for (int i = 0; i < 8; i++)
        idctRowCondDC_int16_12bit(block + i * 8, 0);

    for (int i = 0; i < 8; i++) {
        block[i] += 8192;
        idctSparseCol_int16_12bit(block + i);
    }

    for (int y = 0; y < 8; y++)
        for (int x = 0; x < 8; x++)
            dst[y * (linesize >> 1) + x] = av_clip(block[y * 8 + x], CLIP_MIN, CLIP_MAX_12);
}

static void ref_idct_put_bayer(uint16_t *dst, ptrdiff_t linesize,
                               const int32_t *src_block, const int16_t *src_qmat,
                               const uint16_t *lin_curve)
{
    int32_t block[BLOCK_SIZE];
    ptrdiff_t stride = linesize << 1;

    for (int i = 0; i < BLOCK_SIZE; i++)
        block[i] = av_clip_int16(src_block[i] * (unsigned)src_qmat[i]);

    for (int i = 0; i < 8; i++)
        idctRowCondDC_int32_16bit(block + i * 8, 0);

    for (int i = 0; i < 8; i++)
        idctSparseCol_int32_16bit(block + i);

    for (int y = 0; y < 8; y++, dst += stride) {
        for (int x = 0; x < 8; x++) {
            uint32_t u    = av_clip_uint16(block[(y << 3) + x] + 32768);
            uint32_t seg  = u >> 13;
            uint32_t frac = u & 0x1FFF;
            uint32_t cp0  = lin_curve[seg];
            uint32_t cp1  = seg < 7 ? lin_curve[seg + 1] : 0;
            uint32_t o    = (cp0 * 8192 + ((cp1 - cp0) & 0xFFFF) * frac + 4096) >> 13;
            dst[x * 2]    = FFMIN(o, 0xFFFF);
        }
    }
}

void checkasm_check_proresdsp(void)
{
    LOCAL_ALIGNED_32(int16_t, block, [BLOCK_SIZE]);
    LOCAL_ALIGNED_32(int16_t, qmat, [BLOCK_SIZE]);
    LOCAL_ALIGNED_16(uint16_t, dst_ref, [BLOCK_SIZE]);
    LOCAL_ALIGNED_16(uint16_t, dst_new, [BLOCK_SIZE]);
    int16_t src_block[BLOCK_SIZE];
    int16_t src_qmat[BLOCK_SIZE];
    ProresDSPContext dsp = { 0 };

    ff_proresdsp_init(&dsp, 10);

    if (check_func(dsp.idct_put, "prores_idct_put_10")) {
        declare_func(void, uint16_t *dst, ptrdiff_t linesize, int16_t *block, const int16_t *qmat);

        for (int mode = 1; mode >= 0; mode--) {
            for (int iter = 0; iter < 4; iter++) {
                for (int i = 0; i < BLOCK_SIZE; i++) {
                    /* Keep dequantized 10-bit coeffs within valid ProRes range
                     * (avoids out-of-range 16-bit wrap in upstream x86 pw_88). */
                    src_qmat[i]  = 1 + (rnd() % 63);
                    src_block[i] = (mode == 0 || (i & 7) == 0) ? ((int)(rnd() % 257) - 128) : 0;
                }

                permute_block(block, src_block, dsp.idct_permutation);
                permute_block(qmat, src_qmat, dsp.idct_permutation);

                ref_idct_put_10(dst_ref, 16, src_block, src_qmat);

                call_new(dst_new, 16, block, qmat);

                if (memcmp(dst_ref, dst_new, BLOCK_SIZE * sizeof(*dst_ref)))
                    fail();
            }
        }

        bench_new(dst_new, 16, block, qmat);
    }

    report("prores_idct_put_10");

    memset(&dsp, 0, sizeof(dsp));
    ff_proresdsp_init(&dsp, 12);

    if (check_func(dsp.idct_put, "prores_idct_put_12")) {
        declare_func(void, uint16_t *dst, ptrdiff_t linesize, int16_t *block, const int16_t *qmat);

        for (int mode = 1; mode >= 0; mode--) {
            for (int i = 0; i < BLOCK_SIZE; i++) {
                src_qmat[i]  = 1 + (rnd() % 255);
                src_block[i] = (mode == 0 || (i & 7) == 0) ? (int16_t)rnd() : 0;
            }

            permute_block(block, src_block, dsp.idct_permutation);
            permute_block(qmat, src_qmat, dsp.idct_permutation);

            ref_idct_put_12(dst_ref, 16, src_block, src_qmat);

            call_new(dst_new, 16, block, qmat);

            if (memcmp(dst_ref, dst_new, BLOCK_SIZE * sizeof(*dst_ref)))
                fail();
        }

        bench_new(dst_new, 16, block, qmat);
    }

    report("prores_idct_put_12");

    if (check_func(dsp.idct_put_bayer, "prores_idct_put_bayer")) {
        LOCAL_ALIGNED_32(int32_t, blk32, [BLOCK_SIZE]);
        LOCAL_ALIGNED_32(uint16_t, bayer_ref, [16 * 16]);
        LOCAL_ALIGNED_32(uint16_t, bayer_new, [16 * 16]);
        int32_t src_blk32[BLOCK_SIZE];
        uint16_t lin_curve[8];

        declare_func(void, uint16_t *dst, ptrdiff_t linesize, int32_t *block,
                     const int16_t *qmat, const uint16_t *lin_curve);

        for (int mode = 0; mode < 4; mode++) {
            for (int iter = 0; iter < 16; iter++) {
                for (int i = 0; i < 8; i++)
                    lin_curve[i] = (uint16_t)rnd();
                for (int i = 0; i < BLOCK_SIZE; i++) {
                    qmat[i] = (mode == 3) ? (int16_t)rnd() : (int16_t)(1 + (rnd() % 512));
                    if (mode == 0)
                        src_blk32[i] = (i == 0) ? ((int32_t)rnd() % 65536 - 32768) : 0;
                    else if (mode == 1)
                        src_blk32[i] = (int32_t)(rnd() % 4096) - 2048;
                    else if (mode == 2)
                        src_blk32[i] = (int32_t)(int16_t)rnd();
                    else
                        src_blk32[i] = (int32_t)rnd();
                }

                memset(bayer_ref, 0xA5, sizeof(uint16_t) * 16 * 16);
                memset(bayer_new, 0xA5, sizeof(uint16_t) * 16 * 16);
                memcpy(blk32, src_blk32, sizeof(src_blk32));

                /* Test both even-col (+0) and odd-col (+1) offsets */
                int off = iter & 1;
                ref_idct_put_bayer(bayer_ref + off, 16, src_blk32, qmat, lin_curve);
                call_new(bayer_new + off, 16, blk32, qmat, lin_curve);

                if (memcmp(bayer_ref, bayer_new, sizeof(uint16_t) * 16 * 16))
                    fail();
            }
        }

        bench_new(bayer_new, 16, blk32, qmat, lin_curve);
    }

    report("prores_idct_put_bayer");

    if (check_func(dsp.idct_put_bayer_pair, "prores_idct_put_bayer_pair")) {
        LOCAL_ALIGNED_32(int32_t, blk0, [BLOCK_SIZE]);
        LOCAL_ALIGNED_32(int32_t, blk1, [BLOCK_SIZE]);
        LOCAL_ALIGNED_32(uint16_t, bayer_ref, [16 * 16]);
        LOCAL_ALIGNED_32(uint16_t, bayer_new, [16 * 16]);
        int32_t src0[BLOCK_SIZE], src1[BLOCK_SIZE], zeros[BLOCK_SIZE] = { 0 };
        uint16_t lin_curve[8];

        declare_func(void, uint16_t *dst, ptrdiff_t linesize, int32_t *blk0,
                     int32_t *blk1, const int16_t *qmat, const uint16_t *lin_curve);

        for (int iter = 0; iter < 32; iter++) {
            for (int i = 0; i < 8; i++)
                lin_curve[i] = (uint16_t)rnd();
            for (int i = 0; i < BLOCK_SIZE; i++) {
                qmat[i] = (iter & 1) ? (int16_t)rnd() : (int16_t)(1 + (rnd() % 512));
                src0[i] = (iter < 8) ? (int32_t)rnd() : ((int32_t)(rnd() % 4096) - 2048);
                src1[i] = (iter < 8) ? (int32_t)rnd() : ((int32_t)(rnd() % 4096) - 2048);
            }

            memset(bayer_ref, 0x5A, sizeof(uint16_t) * 16 * 16);
            memset(bayer_new, 0x5A, sizeof(uint16_t) * 16 * 16);
            memcpy(blk0, src0, sizeof(src0));
            memcpy(blk1, src1, sizeof(src1));

            ref_idct_put_bayer(bayer_ref,     16, src0, qmat, lin_curve);
            ref_idct_put_bayer(bayer_ref + 1, 16, src1, qmat, lin_curve);
            call_new(bayer_new, 16, blk0, blk1, qmat, lin_curve);

            if (memcmp(bayer_ref, bayer_new, sizeof(uint16_t) * 16 * 16) ||
                memcmp(blk0, zeros, sizeof(zeros)) ||
                memcmp(blk1, zeros, sizeof(zeros)))
                fail();
        }

        bench_new(bayer_new, 16, blk0, blk1, qmat, lin_curve);
    }

    report("prores_idct_put_bayer_pair");

    if (check_func(dsp.dc_splat_bayer_pair, "prores_dc_splat_bayer_pair")) {
        LOCAL_ALIGNED_32(int32_t, blk0, [BLOCK_SIZE]);
        LOCAL_ALIGNED_32(int32_t, blk1, [BLOCK_SIZE]);
        LOCAL_ALIGNED_32(uint16_t, bayer_ref, [16 * 16]);
        LOCAL_ALIGNED_32(uint16_t, bayer_new, [16 * 16]);
        int32_t src0[BLOCK_SIZE] = { 0 }, src1[BLOCK_SIZE] = { 0 };
        uint16_t lin_curve[8];

        declare_func(void, uint16_t *dst, ptrdiff_t linesize, int32_t *blk0,
                     int32_t *blk1, const int16_t *qmat, const uint16_t *lin_curve);

        memset(blk0, 0, BLOCK_SIZE * sizeof(*blk0));
        memset(blk1, 0, BLOCK_SIZE * sizeof(*blk1));
        for (int iter = 0; iter < 64; iter++) {
            for (int i = 0; i < 8; i++)
                lin_curve[i] = (uint16_t)rnd();
            qmat[0] = (iter & 1) ? (int16_t)rnd() : (int16_t)(1 + (rnd() % 512));
            src0[0] = (iter < 16) ? (int32_t)rnd() : ((int32_t)(rnd() % 65536) - 32768);
            src1[0] = (iter < 16) ? (int32_t)rnd() : ((int32_t)(rnd() % 65536) - 32768);

            memset(bayer_ref, 0x3C, sizeof(uint16_t) * 16 * 16);
            memset(bayer_new, 0x3C, sizeof(uint16_t) * 16 * 16);
            blk0[0] = src0[0];
            blk1[0] = src1[0];

            ref_idct_put_bayer(bayer_ref,     16, src0, qmat, lin_curve);
            ref_idct_put_bayer(bayer_ref + 1, 16, src1, qmat, lin_curve);
            call_new(bayer_new, 16, blk0, blk1, qmat, lin_curve);

            if (memcmp(bayer_ref, bayer_new, sizeof(uint16_t) * 16 * 16) ||
                blk0[0] != 0 || blk1[0] != 0)
                fail();
        }

        bench_new(bayer_new, 16, blk0, blk1, qmat, lin_curve);
    }

    report("prores_dc_splat_bayer_pair");
}
