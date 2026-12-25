/*
 * Copyright (c) 2026 Zhao Zhili <quinkblack@foxmail.com>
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

#include "libavutil/mem_internal.h"
#include "libavcodec/pngdsp.h"

#include "checkasm.h"

#define BUF_SIZE 4096

#define randomize_buf(buf, size)        \
    do {                                \
        for (int i = 0; i < size; i++)  \
            buf[i] = (uint8_t)rnd();    \
    } while (0)

static void check_add_bytes_l2(const PNGDSPContext *c)
{
    LOCAL_ALIGNED_16(uint8_t, dst0, [BUF_SIZE]);
    LOCAL_ALIGNED_16(uint8_t, dst1, [BUF_SIZE]);
    LOCAL_ALIGNED_16(uint8_t, src, [2], [BUF_SIZE]);

    declare_func(void, uint8_t * dst, const uint8_t *src1,
                       const uint8_t *src2, int w);

    randomize_buf(dst0, BUF_SIZE);
    memcpy(dst1, dst0, BUF_SIZE);
    randomize_buf(src[0], BUF_SIZE);
    randomize_buf(src[1], BUF_SIZE);

    const int size[] = {15, 2043, 4096};
    for (int i = 0; i < FF_ARRAY_ELEMS(size); i++) {
        if (check_func(c->add_bytes_l2, "add_bytes_l2_%d", size[i])) {
            call_ref(dst0, src[0], src[1], size[i]);
            call_new(dst1, src[0], src[1], size[i]);
            checkasm_check(uint8_t, dst0, BUF_SIZE, dst1, BUF_SIZE, BUF_SIZE, 1, "dst");
            if (size[i] == BUF_SIZE)
                bench_new(dst1, src[0], src[1], BUF_SIZE);
        }
    }
}

static void check_add_paeth_prediction(const PNGDSPContext *c)
{
    LOCAL_ALIGNED_16(uint8_t, dst0_buf, [BUF_SIZE]);
    LOCAL_ALIGNED_16(uint8_t, dst1_buf, [BUF_SIZE]);
    LOCAL_ALIGNED_16(uint8_t, src, [BUF_SIZE]);
    LOCAL_ALIGNED_16(uint8_t, top_buf, [BUF_SIZE]);

    randomize_buf(dst0_buf, BUF_SIZE);
    randomize_buf(src, BUF_SIZE);
    randomize_buf(top_buf, BUF_SIZE);

    declare_func(void, uint8_t * dst, const uint8_t *src,
                       const uint8_t *top, int w, int bpp);

    const int bpps[] = {3, 4, 6, 8};
    for (int i = 0; i < FF_ARRAY_ELEMS(bpps); i++) {
        int bpp = bpps[i];
        if (check_func(c->add_paeth_prediction, "add_paeth_prediction_%d", bpp)) {
            // add_paeth_prediction reads start from (dst - bpp) and (top - bpp).
            uint8_t *dst0 = &dst0_buf[bpp];
            uint8_t *dst1 = &dst1_buf[bpp];
            uint8_t *top = &top_buf[bpp];
            int w = (BUF_SIZE - bpp) / bpp * bpp;

            // dst buffer is both read and written, so dst0 and dst1 must remain the same before test
            memcpy(dst1_buf, dst0_buf, BUF_SIZE);

            call_ref(dst0, src, top, w, bpp);
            call_new(dst1, src, top, w, bpp);

            /* This match the use case in ff_png_filter_row, that x86 asm version of
             * add_paeth_prediction doesn't write last two bytes for bpp = 3 and 6.
             * The C function takes care to rewrite the last 3 bytes.
             */
            if (bpp & 3) {
                for (int j = w - 3; j < w; j++)
                    dst1[j] = dst0[j];
            }
            // check dst_buf to ensure there is no overwrite
            checkasm_check(uint8_t, dst0_buf, 0, dst1_buf, 0, BUF_SIZE, 1, "dst");
            bench_new(dst1, src, top, w, bpp);
        }
    }
}

static void check_add_sub_prediction(const PNGDSPContext *c)
{
    LOCAL_ALIGNED_16(uint8_t, dst0, [BUF_SIZE]);
    LOCAL_ALIGNED_16(uint8_t, dst1, [BUF_SIZE]);
    LOCAL_ALIGNED_16(uint8_t, src,  [BUF_SIZE]);

    declare_func(void, uint8_t *dst, const uint8_t *src, int w, int bpp);

    randomize_buf(src, BUF_SIZE);

    const int bpps[] = {1, 2, 3, 4, 6, 8};
    const int widths[] = {1, 3, 7, 15, 27, 28, 29, 31, 32, 33, 2043, BUF_SIZE};
    for (int i = 0; i < FF_ARRAY_ELEMS(bpps); i++) {
        int bpp = bpps[i];
        if (check_func(c->add_sub_prediction, "add_sub_prediction_%d", bpp)) {
            for (int k = 0; k < FF_ARRAY_ELEMS(widths); k++) {
                int w = (widths[k] / bpp) * bpp;
                if (w == 0)
                    w = widths[k];
                randomize_buf(dst0, BUF_SIZE);
                memcpy(dst1, dst0, BUF_SIZE);
                call_ref(dst0, src, w, bpp);
                call_new(dst1, src, w, bpp);
                checkasm_check(uint8_t, dst0, BUF_SIZE, dst1, BUF_SIZE, BUF_SIZE, 1, "dst");
            }
            int bw = (BUF_SIZE / bpp) * bpp;
            bench_new(dst1, src, bw, bpp);
        }
    }
}

static void check_add_avg_prediction(const PNGDSPContext *c)
{
    LOCAL_ALIGNED_16(uint8_t, dst0, [BUF_SIZE]);
    LOCAL_ALIGNED_16(uint8_t, dst1, [BUF_SIZE]);
    LOCAL_ALIGNED_16(uint8_t, src,  [BUF_SIZE]);
    LOCAL_ALIGNED_16(uint8_t, top,  [BUF_SIZE]);

    declare_func(void, uint8_t *dst, const uint8_t *src,
                       const uint8_t *top, int w, int bpp);

    randomize_buf(src, BUF_SIZE);
    randomize_buf(top, BUF_SIZE);

    const int bpps[] = {1, 2, 3, 4, 6, 8};
    const int widths[] = {1, 3, 7, 15, 16, 17, 27, 31, 32, 33, 2043, BUF_SIZE};
    for (int i = 0; i < FF_ARRAY_ELEMS(bpps); i++) {
        int bpp = bpps[i];
        if (check_func(c->add_avg_prediction, "add_avg_prediction_%d", bpp)) {
            for (int k = 0; k < FF_ARRAY_ELEMS(widths); k++) {
                int w = (widths[k] / bpp) * bpp;
                if (w == 0)
                    w = widths[k];
                randomize_buf(dst0, BUF_SIZE);
                memcpy(dst1, dst0, BUF_SIZE);
                call_ref(dst0, src, top, w, bpp);
                call_new(dst1, src, top, w, bpp);
                checkasm_check(uint8_t, dst0, BUF_SIZE, dst1, BUF_SIZE, BUF_SIZE, 1, "dst");
                /* Also verify dst == top aliasing safety! */
                memcpy(dst0, top, BUF_SIZE);
                memcpy(dst1, top, BUF_SIZE);
                call_ref(dst0, src, dst0, w, bpp);
                call_new(dst1, src, dst1, w, bpp);
                checkasm_check(uint8_t, dst0, BUF_SIZE, dst1, BUF_SIZE, BUF_SIZE, 1, "dst_alias");
            }
            int bw = (BUF_SIZE / bpp) * bpp;
            bench_new(dst1, src, top, bw, bpp);
        }
    }
}

static void check_sub_avg_prediction(const PNGDSPContext *c)
{
    LOCAL_ALIGNED_16(uint8_t, dst0, [BUF_SIZE]);
    LOCAL_ALIGNED_16(uint8_t, dst1, [BUF_SIZE]);
    LOCAL_ALIGNED_16(uint8_t, src_buf, [BUF_SIZE]);
    LOCAL_ALIGNED_16(uint8_t, top_buf, [BUF_SIZE]);

    declare_func(void, uint8_t *dst, const uint8_t *src,
                       const uint8_t *top, int w, int bpp);

    randomize_buf(src_buf, BUF_SIZE);
    randomize_buf(top_buf, BUF_SIZE);

    const int bpps[] = {1, 2, 3, 4, 6, 8};
    const int widths[] = {1, 15, 31, 32, 33, 2043, BUF_SIZE - 8};
    for (int i = 0; i < FF_ARRAY_ELEMS(bpps); i++) {
        int bpp = bpps[i];
        if (check_func(c->sub_avg_prediction, "sub_avg_prediction_%d", bpp)) {
            for (int k = 0; k < FF_ARRAY_ELEMS(widths); k++) {
                int w = widths[k];
                randomize_buf(dst0, BUF_SIZE);
                memcpy(dst1, dst0, BUF_SIZE);
                call_ref(dst0, src_buf + bpp, top_buf + bpp, w, bpp);
                call_new(dst1, src_buf + bpp, top_buf + bpp, w, bpp);
                checkasm_check(uint8_t, dst0, BUF_SIZE, dst1, BUF_SIZE, BUF_SIZE, 1, "dst");
            }
            bench_new(dst1, src_buf + bpp, top_buf + bpp, BUF_SIZE - bpp, bpp);
        }
    }
}

static void check_sub_paeth_prediction(const PNGDSPContext *c)
{
    LOCAL_ALIGNED_16(uint8_t, dst0, [BUF_SIZE]);
    LOCAL_ALIGNED_16(uint8_t, dst1, [BUF_SIZE]);
    LOCAL_ALIGNED_16(uint8_t, src_buf, [BUF_SIZE]);
    LOCAL_ALIGNED_16(uint8_t, top_buf, [BUF_SIZE]);

    declare_func(void, uint8_t *dst, const uint8_t *src,
                       const uint8_t *top, int w, int bpp);

    randomize_buf(src_buf, BUF_SIZE);
    randomize_buf(top_buf, BUF_SIZE);

    const int bpps[] = {1, 2, 3, 4, 6, 8};
    const int widths[] = {1, 15, 16, 17, 33, 2043, BUF_SIZE - 8};
    for (int i = 0; i < FF_ARRAY_ELEMS(bpps); i++) {
        int bpp = bpps[i];
        if (check_func(c->sub_paeth_prediction, "sub_paeth_prediction_%d", bpp)) {
            for (int k = 0; k < FF_ARRAY_ELEMS(widths); k++) {
                int w = widths[k];
                randomize_buf(dst0, BUF_SIZE);
                memcpy(dst1, dst0, BUF_SIZE);
                call_ref(dst0, src_buf + bpp, top_buf + bpp, w, bpp);
                call_new(dst1, src_buf + bpp, top_buf + bpp, w, bpp);
                checkasm_check(uint8_t, dst0, BUF_SIZE, dst1, BUF_SIZE, BUF_SIZE, 1, "dst");
            }
            bench_new(dst1, src_buf + bpp, top_buf + bpp, BUF_SIZE - bpp, bpp);
        }
    }
}

static void check_filter_cost(const PNGDSPContext *c)
{
    LOCAL_ALIGNED_16(uint8_t, buf, [BUF_SIZE]);
    declare_func(int, const uint8_t *buf, int len);

    randomize_buf(buf, BUF_SIZE);
    /* Force -128 (0x80) edge values into buffer! */
    buf[0] = 0x80;
    buf[17] = 0x80;
    buf[63] = 0x80;
    buf[BUF_SIZE - 1] = 0x80;

    const int lens[] = {1, 15, 31, 32, 33, 63, 64, 65, 2043, BUF_SIZE};
    if (check_func(c->filter_cost, "filter_cost")) {
        for (int k = 0; k < FF_ARRAY_ELEMS(lens); k++) {
            int r0 = call_ref(buf, lens[k]);
            int r1 = call_new(buf, lens[k]);
            if (r0 != r1)
                fail();
        }
        bench_new(buf, BUF_SIZE);
    }
}

static void check_eval_mixed_costs(const PNGDSPContext *c)
{
    LOCAL_ALIGNED_16(uint8_t, src, [BUF_SIZE]);
    LOCAL_ALIGNED_16(uint8_t, top, [BUF_SIZE]);

    declare_func(void, const uint8_t *src, const uint8_t *top,
                       int w, int bpp, int costs[5]);

    randomize_buf(src, BUF_SIZE);
    randomize_buf(top, BUF_SIZE);
    src[0] = 0x80; top[0] = 0x00;
    src[17] = 0x00; top[17] = 0x80;
    src[63] = 0x80; top[63] = 0x80;
    src[BUF_SIZE - 1] = 0x80; top[BUF_SIZE - 1] = 0x00;

    const int bpps[] = {1, 2, 3, 4, 6, 8};
    const int widths[] = {1, 2, 3, 4, 6, 8, 15, 16, 17, 31, 32, 33, 63, 64, 65, 2043, BUF_SIZE};
    for (int i = 0; i < FF_ARRAY_ELEMS(bpps); i++) {
        int bpp = bpps[i];
        if (check_func(c->eval_mixed_costs, "eval_mixed_costs_%d", bpp)) {
            for (int k = 0; k < FF_ARRAY_ELEMS(widths); k++) {
                int w = widths[k];
                int c0[5] = { -1, -1, -1, -1, -1 };
                int c1[5] = { -2, -2, -2, -2, -2 };
                call_ref(src, top, w, bpp, c0);
                call_new(src, top, w, bpp, c1);
                if (memcmp(c0, c1, sizeof(c0)))
                    fail();
            }
            int cb[5];
            bench_new(src, top, BUF_SIZE, bpp, cb);
        }
    }
}

void checkasm_check_png(void)
{
    PNGDSPContext c;

    ff_pngdsp_init(&c);

    check_add_bytes_l2(&c);
    report("add_bytes_l2");
    check_add_paeth_prediction(&c);
    report("add_paeth_prediction");
    check_add_sub_prediction(&c);
    report("add_sub_prediction");
    check_add_avg_prediction(&c);
    report("add_avg_prediction");
    check_sub_avg_prediction(&c);
    report("sub_avg_prediction");
    check_sub_paeth_prediction(&c);
    report("sub_paeth_prediction");
    check_filter_cost(&c);
    report("filter_cost");
    check_eval_mixed_costs(&c);
    report("eval_mixed_costs");
}
