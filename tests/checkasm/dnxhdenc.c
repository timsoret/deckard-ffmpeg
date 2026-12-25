/*
 * Checkasm tests for VC3/DNxHD encoder & 8-bit DCT quantization DSP
 *
 * Copyright (c) 2026 Deckard FFmpeg contributors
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

#include <string.h>

#include "libavutil/common.h"
#include "libavutil/intreadwrite.h"
#include "libavutil/mem_internal.h"
#include "libavcodec/avcodec.h"
#include "libavcodec/dnxhdenc.h"
#include "libavcodec/idctdsp.h"
#include "libavcodec/mathops.h"
#include "libavcodec/mpegvideoenc.h"

#include "checkasm.h"

static void fill_dct_block(int16_t *blk, int range, int sparse)
{
    for (int i = 0; i < 64; i++) {
        if (sparse && (rnd() & 3)) {
            blk[i] = 0;
        } else {
            blk[i] = (int16_t)((int)(rnd() % (2 * range + 1)) - range);
        }
    }
    blk[0] = (int16_t)(rnd() % 16384);
}

static void fill_qmat16(uint16_t *qmat, int qscale)
{
    qmat[0] = 0;
    for (int i = 1; i < 64; i++) {
        int weight = 31 + (rnd() % 104); /* [31, 134] matching dnxhddata.c */
        qmat[i] = (uint16_t)((1 << 19) / (qscale * weight));
    }
}

static void fill_qmat32(int *qmat, int qscale)
{
    for (int i = 0; i < 64; i++) {
        int weight = (i == 0) ? 1 : (16 + (rnd() % 119));
        qmat[i] = (int)(((UINT64_C(2) << 21) / (2 * qscale * weight)));
    }
}

static void check_get_pixels_8x4_sym(void)
{
    DNXHDEncContext ctx = { 0 };
    LOCAL_ALIGNED_16(uint8_t, src, [16 * 8]);
    LOCAL_ALIGNED_32(int16_t, dst0, [64]);
    LOCAL_ALIGNED_32(int16_t, dst1, [64]);

    ctx.bit_depth = 8;
    ff_dnxhdenc_init(&ctx);

    declare_func(void, int16_t *restrict block, const uint8_t *pixels,
                 ptrdiff_t line_size);

    for (int i = 0; i < 16 * 8; i++)
        src[i] = rnd();

    for (int neg = 0; neg < 2; neg++) {
        if (check_func(ctx.get_pixels_8x4_sym, "get_pixels_8x4_sym%s",
                       neg ? "_negstride" : "")) {
            const uint8_t *pix = src + (neg ? 3 * 16 : 0);
            ptrdiff_t stride = neg ? -16 : 16;
            memset(dst0, 0xAA, 64 * sizeof(int16_t));
            memset(dst1, 0xAA, 64 * sizeof(int16_t));
            call_ref(dst0, pix, stride);
            call_new(dst1, pix, stride);
            if (memcmp(dst0, dst1, 64 * sizeof(int16_t)))
                fail();
            bench_new(dst1, pix, stride);
        }
    }
}

static void check_quantize_10bit_444_zz(void)
{
    DNXHDEncContext ctx = { 0 };
    LOCAL_ALIGNED_32(int16_t, src,  [64]);
    LOCAL_ALIGNED_32(int16_t, dst0, [64]);
    LOCAL_ALIGNED_32(int16_t, dst1, [64]);
    LOCAL_ALIGNED_32(uint16_t, qmat, [64]);

    ctx.bit_depth = 10;
    ff_dnxhdenc_init(&ctx);

    declare_func(uint64_t, int16_t *dst_zz, const int16_t *src_dct,
                 const uint16_t *qmat16, int bias, int max_qcoeff,
                 int *overflow);

    static const int biases[] = { 0, 96 * 256, -96 * 256, 255 * 256 };
    static const char *const bias_names[] = { "bias0", "bias_pos", "bias_neg", "bias_max" };

    for (int b = 0; b < FF_ARRAY_ELEMS(biases); b++) {
        if (check_func(ctx.quantize_10bit_444_zz, "quantize_10bit_444_zz_%s",
                       bias_names[b])) {
            for (int iter = 0; iter < 16; iter++) {
                int qscale = 1 + (iter % 12);
                int max_qcoeff = (iter & 1) ? 2047 : 10;
                int ovf0 = -1, ovf1 = -1;
                uint64_t m0, m1;

                fill_dct_block(src, iter == 0 ? 32767 : 8192, iter & 2);
                if (iter == 1)
                    src[7] = -32768; /* extreme int16_t boundary */
                fill_qmat16(qmat, qscale);

                m0 = call_ref(dst0, src, qmat, biases[b], max_qcoeff, &ovf0);
                m1 = call_new(dst1, src, qmat, biases[b], max_qcoeff, &ovf1);
                if (m0 != m1 || ovf0 != ovf1 ||
                    memcmp(dst0, dst1, 64 * sizeof(int16_t)))
                    fail();

                /* Also verify in-place safety (dst_zz == src_dct) */
                memcpy(dst0, src, 64 * sizeof(int16_t));
                memcpy(dst1, src, 64 * sizeof(int16_t));
                m0 = call_ref(dst0, dst0, qmat, biases[b], max_qcoeff, &ovf0);
                m1 = call_new(dst1, dst1, qmat, biases[b], max_qcoeff, &ovf1);
                if (m0 != m1 || ovf0 != ovf1 ||
                    memcmp(dst0, dst1, 64 * sizeof(int16_t)))
                    fail();
            }
            {
                int ovf = 0;
                fill_dct_block(src, 4096, 1);
                fill_qmat16(qmat, 2);
                bench_new(dst1, src, qmat, biases[b], 2047, &ovf);
            }
        }
    }
}

static void check_quantize_10bit_zz(void)
{
    DNXHDEncContext ctx = { 0 };
    LOCAL_ALIGNED_32(int16_t, src,  [64]);
    LOCAL_ALIGNED_32(int16_t, dst0, [64]);
    LOCAL_ALIGNED_32(int16_t, dst1, [64]);
    LOCAL_ALIGNED_32(uint16_t, qmat, [64]);

    ctx.bit_depth = 10;
    ff_dnxhdenc_init(&ctx);

    declare_func(uint64_t, int16_t *dst_zz, const int16_t *src_dct,
                 const uint16_t *qmat16);

    if (check_func(ctx.quantize_10bit_zz, "quantize_10bit_zz")) {
        for (int iter = 0; iter < 16; iter++) {
            uint64_t m0, m1;
            fill_dct_block(src, iter == 0 ? 32767 : 8192, iter & 1);
            if (iter == 1)
                src[13] = -32768;
            fill_qmat16(qmat, 1 + (iter % 12));

            m0 = call_ref(dst0, src, qmat);
            m1 = call_new(dst1, src, qmat);
            if (m0 != m1 || memcmp(dst0, dst1, 64 * sizeof(int16_t)))
                fail();
        }
        fill_dct_block(src, 4096, 1);
        fill_qmat16(qmat, 2);
        bench_new(dst1, src, qmat);
    }
}

static void check_quantize_8bit_zz(void)
{
    DNXHDEncContext ctx = { 0 };
    LOCAL_ALIGNED_32(int16_t, src,  [64]);
    LOCAL_ALIGNED_32(int16_t, dst0, [64]);
    LOCAL_ALIGNED_32(int16_t, dst1, [64]);
    LOCAL_ALIGNED_32(int, qmat, [64]);

    ctx.bit_depth = 8;
    ff_dnxhdenc_init(&ctx);

    declare_func(uint64_t, int16_t *dst_zz, const int16_t *src_dct,
                 const int *qmat, int bias);

    static const int biases[] = { 0, 96 * (1 << 13), -96 * (1 << 13) };
    static const char *const bias_names[] = { "bias0", "bias_pos", "bias_neg" };

    for (int b = 0; b < FF_ARRAY_ELEMS(biases); b++) {
        if (check_func(ctx.quantize_8bit_zz, "quantize_8bit_zz_%s", bias_names[b])) {
            for (int iter = 0; iter < 16; iter++) {
                uint64_t m0, m1;
                fill_dct_block(src, iter == 0 ? 16383 : 4096, iter & 1);
                if (iter == 2)
                    src[0] = -123; /* test negative DC truncation towards zero */
                fill_qmat32(qmat, 1 + (iter % 16));

                m0 = call_ref(dst0, src, qmat, biases[b]);
                m1 = call_new(dst1, src, qmat, biases[b]);
                if (m0 != m1 || memcmp(dst0, dst1, 64 * sizeof(int16_t)))
                    fail();
            }
            fill_dct_block(src, 4096, 1);
            fill_qmat32(qmat, 2);
            bench_new(dst1, src, qmat, biases[b]);
        }
    }
}

static void check_quantize_10bit_perm(void)
{
    DNXHDEncContext ctx = { 0 };
    LOCAL_ALIGNED_32(int16_t, src,  [64]);
    LOCAL_ALIGNED_32(int16_t, blk0, [64]);
    LOCAL_ALIGNED_32(int16_t, blk1, [64]);
    LOCAL_ALIGNED_32(uint16_t, qmat, [64]);

    ctx.bit_depth = 10;
    ff_dnxhdenc_init(&ctx);

    {
        declare_func(int, int16_t *block, const uint16_t *qmat16, int bias,
                     int max_qcoeff, int *overflow, int perm_type);
        static const int perms[] = { FF_IDCT_PERM_NONE, FF_IDCT_PERM_TRANSPOSE };
        static const char *const pnames[] = { "none", "transpose" };
        static const int biases[] = { 0, 96 * 256, -96 * 256 };

        for (int p = 0; p < 2; p++) {
            for (int b = 0; b < 3; b++) {
                if (check_func(ctx.quantize_10bit_444_perm,
                               "quantize_10bit_444_perm_%s_b%d", pnames[p], b)) {
                    for (int iter = 0; iter < 12; iter++) {
                        int ovf0 = -1, ovf1 = -1, l0, l1;
                        fill_dct_block(src, iter == 0 ? 0 : 8192, iter & 1);
                        fill_qmat16(qmat, 1 + (iter % 10));
                        memcpy(blk0, src, 64 * sizeof(int16_t));
                        memcpy(blk1, src, 64 * sizeof(int16_t));

                        l0 = call_ref(blk0, qmat, biases[b], 2047, &ovf0, perms[p]);
                        l1 = call_new(blk1, qmat, biases[b], 2047, &ovf1, perms[p]);
                        if (l0 != l1 || ovf0 != ovf1 ||
                            memcmp(blk0, blk1, 64 * sizeof(int16_t)))
                            fail();
                    }
                    {
                        int ovf = 0;
                        fill_dct_block(blk1, 4096, 1);
                        fill_qmat16(qmat, 2);
                        bench_new(blk1, qmat, biases[b], 2047, &ovf, perms[p]);
                    }
                }
            }
        }
    }

    {
        declare_func(int, int16_t *block, const uint16_t *qmat16, int perm_type);
        static const int perms[] = { FF_IDCT_PERM_NONE, FF_IDCT_PERM_TRANSPOSE };
        static const char *const pnames[] = { "none", "transpose" };

        for (int p = 0; p < 2; p++) {
            if (check_func(ctx.quantize_10bit_perm, "quantize_10bit_perm_%s", pnames[p])) {
                for (int iter = 0; iter < 12; iter++) {
                    int l0, l1;
                    fill_dct_block(src, iter == 0 ? 0 : 8192, iter & 1);
                    fill_qmat16(qmat, 1 + (iter % 10));
                    memcpy(blk0, src, 64 * sizeof(int16_t));
                    memcpy(blk1, src, 64 * sizeof(int16_t));

                    l0 = call_ref(blk0, qmat, perms[p]);
                    l1 = call_new(blk1, qmat, perms[p]);
                    if (l0 != l1 || memcmp(blk0, blk1, 64 * sizeof(int16_t)))
                        fail();
                }
                fill_dct_block(blk1, 4096, 1);
                fill_qmat16(qmat, 2);
                bench_new(blk1, qmat, perms[p]);
            }
        }
    }
}

static void check_mb_var_10(void)
{
    DNXHDEncContext ctx = { 0 };
    LOCAL_ALIGNED_32(uint16_t, src, [16 * 32]);

    ctx.bit_depth = 10;
    ff_dnxhdenc_init(&ctx);

    declare_func(int, const uint16_t *pix, ptrdiff_t linesize);

    for (int i = 0; i < 16 * 32; i++)
        src[i] = (uint16_t)(rnd() & 0xFFFF);

    for (int neg = 0; neg < 2; neg++) {
        if (check_func(ctx.mb_var_10, "mb_var_10%s", neg ? "_negstride" : "")) {
            const uint16_t *pix = src + (neg ? 15 * 32 : 0);
            ptrdiff_t stride = (neg ? -32 : 32) * (ptrdiff_t)sizeof(uint16_t);
            int v0 = call_ref(pix, stride);
            int v1 = call_new(pix, stride);
            if (v0 != v1)
                fail();
            bench_new(pix, stride);
        }
    }
}

static void check_ssd_block(void)
{
    DNXHDEncContext ctx = { 0 };
    LOCAL_ALIGNED_32(int16_t, qblk, [64]);
    LOCAL_ALIGNED_32(int16_t, blk,  [64]);

    ctx.bit_depth = 10;
    ff_dnxhdenc_init(&ctx);

    declare_func(int, const int16_t *qblock, const int16_t *block);

    if (check_func(ctx.ssd_block, "ssd_block")) {
        for (int i = 0; i < 64; i++) {
            qblk[i] = (int16_t)((int)(rnd() % 2048) - 512);
            blk[i]  = (int16_t)(rnd() % 1024);
        }
        int s0 = call_ref(qblk, blk);
        int s1 = call_new(qblk, blk);
        if (s0 != s1)
            fail();
        bench_new(qblk, blk);
    }
}

static void noop_fdct(int16_t *block)
{
    (void)block;
}

static void check_dct_quantize_8bit(void)
{
    AVCodecContext avctx = { 0 };
    MPVEncContext s = { 0 };
    DECLARE_ALIGNED(32, int, qmat_intra)[4][64];
    DECLARE_ALIGNED(32, int, qmat_chroma)[4][64];
    DECLARE_ALIGNED(32, int, qmat_inter)[4][64];
    LOCAL_ALIGNED_32(int16_t, src,  [64]);
    LOCAL_ALIGNED_32(int16_t, blk0, [64]);
    LOCAL_ALIGNED_32(int16_t, blk1, [64]);

    avctx.bits_per_raw_sample = 8;
    avctx.dct_algo = FF_DCT_INT;
    s.c.avctx = &avctx;
    s.fdsp.fdct = noop_fdct;
    s.c.y_dc_scale = 8;
    s.c.c_dc_scale = 8;
    s.max_qcoeff = 2047;
    s.q_intra_matrix        = qmat_intra;
    s.q_chroma_intra_matrix = qmat_chroma;
    s.q_inter_matrix        = qmat_inter;

    for (int q = 1; q < 4; q++) {
        fill_qmat32(qmat_intra[q],  q);
        fill_qmat32(qmat_chroma[q], q);
        fill_qmat32(qmat_inter[q],  q);
    }

    ff_dct_encode_init(&s);

    declare_func(int, MPVEncContext *const s, int16_t *block, int n,
                 int qscale, int *overflow);

    static const enum idct_permutation_type perms[] = {
        FF_IDCT_PERM_NONE, FF_IDCT_PERM_TRANSPOSE, FF_IDCT_PERM_PARTTRANS
    };
    static const char *const pnames[] = { "none", "transpose", "parttrans" };
    static const int biases[] = { 0, 96, -96 };

    for (int intra = 0; intra < 2; intra++) {
        for (int p = 0; p < FF_ARRAY_ELEMS(perms); p++) {
            s.c.mb_intra = intra;
            s.c.h263_aic = intra;
            s.c.idsp.perm_type = perms[p];
            ff_init_scantable_permutation(s.c.idsp.idct_permutation, perms[p]);
            ff_init_scantable(s.c.idsp.idct_permutation, &s.c.intra_scantable, ff_zigzag_direct);
            ff_init_scantable(s.c.idsp.idct_permutation, &s.c.inter_scantable, ff_zigzag_direct);

            if (check_func(s.dct_quantize, "dct_quantize_8bit_%s_%s",
                           intra ? "intra" : "inter", pnames[p])) {
                for (int b = 0; b < 3; b++) {
                    s.intra_quant_bias = biases[b];
                    s.inter_quant_bias = biases[b];
                    for (int iter = 0; iter < 6; iter++) {
                        int ovf0 = -1, ovf1 = -1, l0, l1;
                        int q = 1 + (iter % 3);
                        int n = (iter & 1) ? 4 : 0;
                        fill_dct_block(src, iter == 0 ? 0 : 4096, iter & 1);
                        memcpy(blk0, src, 64 * sizeof(int16_t));
                        memcpy(blk1, src, 64 * sizeof(int16_t));

                        l0 = call_ref(&s, blk0, n, q, &ovf0);
                        l1 = call_new(&s, blk1, n, q, &ovf1);
                        if (l0 != l1 || ovf0 != ovf1 ||
                            memcmp(blk0, blk1, 64 * sizeof(int16_t)))
                            fail();
                    }
                }
                {
                    int ovf = 0;
                    s.intra_quant_bias = 0;
                    s.inter_quant_bias = 0;
                    /* Use identity qmat (1<<21) so blk1 stays realistically non-zero across bench iters */
                    for (int k = 0; k < 64; k++)
                        qmat_intra[0][k] = qmat_chroma[0][k] = qmat_inter[0][k] = 1 << 21;
                    fill_dct_block(blk1, 4096, 1);
                    bench_new(&s, blk1, 0, 0, &ovf);
                }
            }
        }
    }
}

void checkasm_check_dnxhdenc(void)
{
    check_get_pixels_8x4_sym();
    report("get_pixels_8x4_sym");

    check_quantize_10bit_444_zz();
    report("quantize_10bit_444_zz");

    check_quantize_10bit_zz();
    report("quantize_10bit_zz");

    check_quantize_8bit_zz();
    report("quantize_8bit_zz");

    check_quantize_10bit_perm();
    report("quantize_10bit_perm");

    check_mb_var_10();
    report("mb_var_10");

    check_ssd_block();
    report("ssd_block");

    check_dct_quantize_8bit();
    report("dct_quantize_8bit");
}
