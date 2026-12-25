/*
 * Copyright (c) 2026 Deckard Player contributors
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

#include "checkasm.h"

#include "libavcodec/proresdata.h"
#include "libavcodec/proresencdsp.h"

#include "libavutil/common.h"
#include "libavutil/internal.h"
#include "libavutil/mem_internal.h"

static void check_fdct_get2(ProresEncDSPContext *dsp)
{
    LOCAL_ALIGNED_32(uint16_t, src_buf, [16 * 32]);
    LOCAL_ALIGNED_32(int16_t, blk0_ref, [64]);
    LOCAL_ALIGNED_32(int16_t, blk1_ref, [64]);
    LOCAL_ALIGNED_32(int16_t, blk0_new, [64]);
    LOCAL_ALIGNED_32(int16_t, blk1_new, [64]);

    if (check_func(dsp->fdct_get2, "prores_fdct_get2")) {
        declare_func(void, const uint16_t *src0, const uint16_t *src1,
                     ptrdiff_t linesize, int16_t *blk0, int16_t *blk1);

        for (int mode = 0; mode < 4; mode++) {
            for (int iter = 0; iter < 16; iter++) {
                for (int i = 0; i < 16 * 32; i++) {
                    if (mode == 0)
                        src_buf[i] = (uint16_t)(rnd() & 1023);
                    else if (mode == 1)
                        src_buf[i] = 1023;
                    else if (mode == 2)
                        src_buf[i] = 0;
                    else
                        src_buf[i] = (rnd() & 1) ? 1023 : 0;
                }
                ptrdiff_t linesize = (16 + (iter & 3) * 4) * sizeof(uint16_t);
                int off1 = (iter & 1) ? 8 : (int)(8 * (linesize / sizeof(uint16_t)));

                call_ref(src_buf, src_buf + off1, linesize, blk0_ref, blk1_ref);
                call_new(src_buf, src_buf + off1, linesize, blk0_new, blk1_new);

                if (memcmp(blk0_ref, blk0_new, sizeof(int16_t) * 64) ||
                    memcmp(blk1_ref, blk1_new, sizeof(int16_t) * 64))
                    fail();
            }
        }
        bench_new(src_buf, src_buf + 8, 32 * sizeof(uint16_t), blk0_new, blk1_new);
    }
    report("prores_fdct_get2");
}

static void check_transpose_scan_blocks(ProresEncDSPContext *dsp)
{
    static const int bps_list[] = { 2, 4, 8, 16, 32 };
    LOCAL_ALIGNED_32(int16_t, src, [32 * 64]);
    LOCAL_ALIGNED_32(int16_t, dst_ref, [32 * 64]);
    LOCAL_ALIGNED_32(int16_t, dst_new, [32 * 64]);

    for (int bi = 0; bi < FF_ARRAY_ELEMS(bps_list); bi++) {
        int bps = bps_list[bi];
        if (check_func(dsp->transpose_scan_blocks, "prores_transpose_scan_b%d", bps)) {
            declare_func(void, int16_t *dst, const int16_t *src,
                         const uint8_t *inv_scan, int blocks_per_slice);

            for (int interlaced = 0; interlaced < 2; interlaced++) {
                const uint8_t *inv = interlaced ? ff_prores_interlaced_inv_scan
                                                : ff_prores_progressive_inv_scan;
                for (int iter = 0; iter < 8; iter++) {
                    for (int i = 0; i < bps * 64; i++)
                        src[i] = (int16_t)rnd();
                    memset(dst_ref, 0x5A, sizeof(int16_t) * 32 * 64);
                    memset(dst_new, 0x5A, sizeof(int16_t) * 32 * 64);

                    call_ref(dst_ref, src, inv, bps);
                    call_new(dst_new, src, inv, bps);

                    if (memcmp(dst_ref, dst_new, sizeof(int16_t) * 32 * 64))
                        fail();
                }
            }
            if (bps == 16 || bps == 32)
                bench_new(dst_new, src, ff_prores_progressive_inv_scan, bps);
        }
    }
    report("prores_transpose_scan_blocks");
}

static void check_quant_acs(ProresEncDSPContext *dsp)
{
    static const int bps_list[] = { 2, 4, 8, 16, 32 };
    LOCAL_ALIGNED_32(int16_t,  scan_blocks, [64 * 32]);
    LOCAL_ALIGNED_32(uint16_t, abs_ref,     [64 * 32]);
    LOCAL_ALIGNED_32(uint16_t, abs_new,     [64 * 32]);
    LOCAL_ALIGNED_32(int16_t,  ql_ref,      [64 * 32]);
    LOCAL_ALIGNED_32(int16_t,  ql_new,      [64 * 32]);
    LOCAL_ALIGNED_32(uint32_t, nz_ref,      [64]);
    LOCAL_ALIGNED_32(uint32_t, nz_new,      [64]);
    ProresQuantParam qp;
    uint8_t base_qmat[64];

    for (int bi = 0; bi < FF_ARRAY_ELEMS(bps_list); bi++) {
        int bps = bps_list[bi];

        if (check_func(dsp->quant_est_acs, "prores_quant_est_acs_b%d", bps)) {
            declare_func(int, const int16_t *scan_blocks, uint16_t *abs_levels,
                         uint32_t *nz_masks, uint64_t *nz_rows_mask,
                         const ProresQuantParam *qp, int blocks_per_slice);

            for (int iter = 0; iter < 16; iter++) {
                int scale = (iter == 0) ? 1 : (iter == 1) ? 128 : (1 + (rnd() % 64));
                for (int i = 0; i < 64; i++)
                    base_qmat[i] = (uint8_t)(2 + (rnd() % 62));
                ff_prores_init_quant_param(&qp, base_qmat, scale, ff_prores_progressive_scan);

                for (int i = 0; i < 63 * bps; i++) {
                    if (iter == 2)
                        scan_blocks[i] = 0;
                    else if (iter == 3)
                        scan_blocks[i] = (i & 1) ? -32768 : 32767;
                    else if (iter < 8)
                        scan_blocks[i] = (int16_t)((rnd() % 2001) - 1000);
                    else
                        scan_blocks[i] = (int16_t)rnd();
                }

                memset(abs_ref, 0xA5, sizeof(uint16_t) * 64 * 32);
                memset(abs_new, 0xA5, sizeof(uint16_t) * 64 * 32);
                memset(nz_ref,  0x5A, sizeof(uint32_t) * 64);
                memset(nz_new,  0x5A, sizeof(uint32_t) * 64);

                uint64_t rm_ref = 0, rm_new = 0;
                int err_ref = call_ref(scan_blocks, abs_ref, nz_ref, &rm_ref, &qp, bps);
                int err_new = call_new(scan_blocks, abs_new, nz_new, &rm_new, &qp, bps);

                if (err_ref != err_new || rm_ref != rm_new ||
                    memcmp(nz_ref, nz_new, sizeof(uint32_t) * 63) ||
                    memcmp(abs_ref, abs_new, sizeof(uint16_t) * 64 * 32))
                    fail();

                /* Also verify exactness against scalar division */
                int exact_err = 0;
                for (int r = 0; r < 63; r++) {
                    int d = qp.qmat[r + 1];
                    for (int b = 0; b < bps; b++) {
                        int v = scan_blocks[r * bps + b];
                        int a = v < 0 ? -v : v;
                        if (abs_new[r * bps + b] != (uint16_t)(a / d))
                            fail();
                        exact_err += a % d;
                    }
                }
                if (exact_err != err_new)
                    fail();
            }
            if (bps == 16 || bps == 32) {
                uint64_t rm_bench = 0;
                bench_new(scan_blocks, abs_new, nz_new, &rm_bench, &qp, bps);
            }
        }

        if (check_func(dsp->quant_enc_acs, "prores_quant_enc_acs_b%d", bps)) {
            declare_func(uint64_t, const int16_t *scan_blocks, int16_t *q_levels,
                         uint32_t *nz_masks, const ProresQuantParam *qp,
                         int blocks_per_slice);

            for (int iter = 0; iter < 16; iter++) {
                int scale = (iter == 0) ? 1 : (iter == 1) ? 128 : (1 + (rnd() % 64));
                for (int i = 0; i < 64; i++)
                    base_qmat[i] = (uint8_t)(2 + (rnd() % 62));
                ff_prores_init_quant_param(&qp, base_qmat, scale, ff_prores_progressive_scan);

                for (int i = 0; i < 63 * bps; i++) {
                    if (iter == 2)
                        scan_blocks[i] = 0;
                    else if (iter == 3)
                        scan_blocks[i] = (i & 1) ? -32768 : 32767;
                    else if (iter < 8)
                        scan_blocks[i] = (int16_t)((rnd() % 2001) - 1000);
                    else
                        scan_blocks[i] = (int16_t)rnd();
                }

                memset(ql_ref, 0xA5, sizeof(int16_t) * 64 * 32);
                memset(ql_new, 0xA5, sizeof(int16_t) * 64 * 32);
                memset(nz_ref, 0x5A, sizeof(uint32_t) * 64);
                memset(nz_new, 0x5A, sizeof(uint32_t) * 64);

                uint64_t rm_ref = call_ref(scan_blocks, ql_ref, nz_ref, &qp, bps);
                uint64_t rm_new = call_new(scan_blocks, ql_new, nz_new, &qp, bps);

                if (rm_ref != rm_new ||
                    memcmp(nz_ref, nz_new, sizeof(uint32_t) * 63) ||
                    memcmp(ql_ref, ql_new, sizeof(int16_t) * 64 * 32))
                    fail();

                for (int r = 0; r < 63; r++) {
                    int d = qp.qmat[r + 1];
                    for (int b = 0; b < bps; b++) {
                        int v = scan_blocks[r * bps + b];
                        if (ql_new[r * bps + b] != (int16_t)(v / d))
                            fail();
                    }
                }
            }
            if (bps == 16 || bps == 32)
                bench_new(scan_blocks, ql_new, nz_new, &qp, bps);
        }
    }
    report("prores_quant_acs");
}

static void check_alpha(ProresEncDSPContext *dsp)
{
    LOCAL_ALIGNED_32(uint16_t, src, [2048]);
    LOCAL_ALIGNED_32(uint16_t, dst_ref, [256]);
    LOCAL_ALIGNED_32(uint16_t, dst_new, [256]);
    static const int widths[] = { 1, 7, 8, 15, 16, 31, 32, 127, 128 };

    for (int i = 0; i < 256; i++)
        src[i] = (uint16_t)(rnd() & 1023);

    if (check_func(dsp->get_alpha_data_8, "prores_get_alpha_data_8")) {
        declare_func(void, uint16_t *dst, const uint16_t *src, int w);
        for (int wi = 0; wi < FF_ARRAY_ELEMS(widths); wi++) {
            int w = widths[wi];
            memset(dst_ref, 0x5A, sizeof(uint16_t) * 256);
            memset(dst_new, 0x5A, sizeof(uint16_t) * 256);
            call_ref(dst_ref, src, w);
            call_new(dst_new, src, w);
            if (memcmp(dst_ref, dst_new, sizeof(uint16_t) * 256))
                fail();
        }
        bench_new(dst_new, src, 128);
    }

    if (check_func(dsp->get_alpha_data_16, "prores_get_alpha_data_16")) {
        declare_func(void, uint16_t *dst, const uint16_t *src, int w);
        for (int wi = 0; wi < FF_ARRAY_ELEMS(widths); wi++) {
            int w = widths[wi];
            memset(dst_ref, 0x5A, sizeof(uint16_t) * 256);
            memset(dst_new, 0x5A, sizeof(uint16_t) * 256);
            call_ref(dst_ref, src, w);
            call_new(dst_new, src, w);
            if (memcmp(dst_ref, dst_new, sizeof(uint16_t) * 256))
                fail();
        }
        bench_new(dst_new, src, 128);
    }

    if (check_func(dsp->get_alpha_data_aw, "prores_get_alpha_data_aw")) {
        declare_func(void, uint16_t *dst, const uint16_t *src, int w);
        for (int wi = 0; wi < FF_ARRAY_ELEMS(widths); wi++) {
            int w = widths[wi];
            memset(dst_ref, 0x5A, sizeof(uint16_t) * 256);
            memset(dst_new, 0x5A, sizeof(uint16_t) * 256);
            call_ref(dst_ref, src, w);
            call_new(dst_new, src, w);
            if (memcmp(dst_ref, dst_new, sizeof(uint16_t) * 256))
                fail();
        }
        bench_new(dst_new, src, 128);
    }

    if (check_func(dsp->alpha_scan_run, "prores_alpha_scan_run")) {
        declare_func(int, const uint16_t *blocks, int idx, int num_coeffs, uint16_t prev);
        for (int iter = 0; iter < 64; iter++) {
            uint16_t prev = (iter & 1) ? 0xFFFF : (uint16_t)rnd();
            int num = 256 + (iter % 7) * 256;
            for (int i = 0; i < num; i++)
                src[i] = prev;
            int idx = (iter * 13) % (num - 1);
            if (iter > 4) {
                int pos = idx + (rnd() % (num - idx));
                src[pos] = (uint16_t)(prev ^ (1 + (rnd() & 0xFFFE)));
            }
            int r_ref = call_ref(src, idx, num, prev);
            int r_new = call_new(src, idx, num, prev);
            if (r_ref != r_new)
                fail();
        }
        for (int i = 0; i < 2048; i++)
            src[i] = 0xFFFF;
        bench_new(src, 1, 2048, 0xFFFF);
    }

    report("prores_alpha");
}

void checkasm_check_proresencdsp(void)
{
    ProresEncDSPContext dsp;
    ff_proresencdsp_init(&dsp);

    check_fdct_get2(&dsp);
    check_transpose_scan_blocks(&dsp);
    check_quant_acs(&dsp);
    check_alpha(&dsp);
}
