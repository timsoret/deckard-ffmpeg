/*
 * Copyright (c) 2016 Google Inc.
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

#include <stdint.h>

#include "libavutil/attributes.h"
#include "libavutil/internal.h"
#include "libavutil/mem_internal.h"
#include "libavutil/aarch64/cpu.h"
#include "libavcodec/vp9dsp.h"
#include "vp9dsp_init.h"

#define declare_fpel(type, sz)                                          \
void ff_vp9_##type##sz##_neon(uint8_t *dst, ptrdiff_t dst_stride,       \
                              const uint8_t *src, ptrdiff_t src_stride, \
                              int h, int mx, int my)

#define declare_copy_avg(sz) \
    declare_fpel(copy, sz);  \
    declare_fpel(avg , sz)

#define decl_mc_func(op, filter, dir, sz, ext)                                                 \
void ff_vp9_##op##_##filter##sz##_##dir##_##ext(uint8_t *dst, ptrdiff_t dst_stride,            \
                                                const uint8_t *src, ptrdiff_t src_stride,      \
                                                int h, int mx, int my)

#define decl_filter_funcs(op, dir, sz, ext)  \
    decl_mc_func(op, regular, dir, sz, ext); \
    decl_mc_func(op, sharp,   dir, sz, ext); \
    decl_mc_func(op, smooth,  dir, sz, ext)

#define decl_mc_funcs(sz)                 \
    decl_filter_funcs(put, h,  sz, neon); \
    decl_filter_funcs(avg, h,  sz, neon); \
    decl_filter_funcs(put, v,  sz, neon); \
    decl_filter_funcs(avg, v,  sz, neon); \
    decl_filter_funcs(put, hv, sz, neon); \
    decl_filter_funcs(avg, hv, sz, neon)

#if HAVE_I8MM
#define decl_mc_i8mm_funcs(sz)            \
    decl_filter_funcs(put, h,  sz, i8mm); \
    decl_filter_funcs(avg, h,  sz, i8mm); \
    decl_filter_funcs(put, hv, sz, i8mm); \
    decl_filter_funcs(avg, hv, sz, i8mm)
#endif

#define ff_vp9_copy32_neon ff_vp9_copy32_aarch64
#define ff_vp9_copy64_neon ff_vp9_copy64_aarch64

declare_copy_avg(64);
declare_copy_avg(32);
declare_copy_avg(16);
declare_copy_avg(8);
declare_copy_avg(4);

decl_mc_funcs(64);
decl_mc_funcs(32);
decl_mc_funcs(16);
decl_mc_funcs(8);
decl_mc_funcs(4);

#if HAVE_I8MM
decl_mc_i8mm_funcs(64);
decl_mc_i8mm_funcs(32);
decl_mc_i8mm_funcs(16);
decl_mc_i8mm_funcs(8);
decl_mc_i8mm_funcs(4);
#endif

static av_cold void vp9dsp_mc_init_aarch64(VP9DSPContext *dsp)
{
    int cpu_flags = av_get_cpu_flags();

#define init_fpel(idx1, idx2, sz, type, suffix)      \
    dsp->mc[idx1][FILTER_8TAP_SMOOTH ][idx2][0][0] = \
    dsp->mc[idx1][FILTER_8TAP_REGULAR][idx2][0][0] = \
    dsp->mc[idx1][FILTER_8TAP_SHARP  ][idx2][0][0] = \
    dsp->mc[idx1][FILTER_BILINEAR    ][idx2][0][0] = ff_vp9_##type##sz##suffix

#define init_copy(idx, sz, suffix) \
    init_fpel(idx, 0, sz, copy, suffix)

#define init_avg(idx, sz, suffix) \
    init_fpel(idx, 1, sz, avg,  suffix)

#define init_copy_avg(idx, sz) \
    init_copy(idx, sz, _neon); \
    init_avg (idx, sz, _neon)

    if (have_armv8(cpu_flags)) {
        init_copy(0, 64, _aarch64);
        init_copy(1, 32, _aarch64);
    }

    if (have_neon(cpu_flags)) {
#define init_mc_func(idx1, idx2, op, filter, fname, dir, mx, my, sz, pfx) \
    dsp->mc[idx1][filter][idx2][mx][my] = pfx##op##_##fname##sz##_##dir##_neon

#define init_mc_funcs(idx, dir, mx, my, sz, pfx)                                   \
    init_mc_func(idx, 0, put, FILTER_8TAP_REGULAR, regular, dir, mx, my, sz, pfx); \
    init_mc_func(idx, 0, put, FILTER_8TAP_SHARP,   sharp,   dir, mx, my, sz, pfx); \
    init_mc_func(idx, 0, put, FILTER_8TAP_SMOOTH,  smooth,  dir, mx, my, sz, pfx); \
    init_mc_func(idx, 1, avg, FILTER_8TAP_REGULAR, regular, dir, mx, my, sz, pfx); \
    init_mc_func(idx, 1, avg, FILTER_8TAP_SHARP,   sharp,   dir, mx, my, sz, pfx); \
    init_mc_func(idx, 1, avg, FILTER_8TAP_SMOOTH,  smooth,  dir, mx, my, sz, pfx)

#define init_mc_funcs_dirs(idx, sz)            \
    init_mc_funcs(idx, h,  1, 0, sz, ff_vp9_); \
    init_mc_funcs(idx, v,  0, 1, sz, ff_vp9_); \
    init_mc_funcs(idx, hv, 1, 1, sz, ff_vp9_)

        init_avg(0, 64, _neon);
        init_avg(1, 32, _neon);
        init_copy_avg(2, 16);
        init_copy_avg(3, 8);
        init_copy_avg(4, 4);

        init_mc_funcs_dirs(0, 64);
        init_mc_funcs_dirs(1, 32);
        init_mc_funcs_dirs(2, 16);
        init_mc_funcs_dirs(3, 8);
        init_mc_funcs_dirs(4, 4);

#if HAVE_I8MM
        if (have_i8mm(cpu_flags)) {
#define init_mc_i8mm_func(idx1, idx2, op, filter, fname, dir, mx, my, sz) \
    dsp->mc[idx1][filter][idx2][mx][my] = ff_vp9_##op##_##fname##sz##_##dir##_i8mm

#define init_mc_i8mm_funcs(idx, dir, mx, my, sz)                                   \
    init_mc_i8mm_func(idx, 0, put, FILTER_8TAP_REGULAR, regular, dir, mx, my, sz); \
    init_mc_i8mm_func(idx, 0, put, FILTER_8TAP_SHARP,   sharp,   dir, mx, my, sz); \
    init_mc_i8mm_func(idx, 0, put, FILTER_8TAP_SMOOTH,  smooth,  dir, mx, my, sz); \
    init_mc_i8mm_func(idx, 1, avg, FILTER_8TAP_REGULAR, regular, dir, mx, my, sz); \
    init_mc_i8mm_func(idx, 1, avg, FILTER_8TAP_SHARP,   sharp,   dir, mx, my, sz); \
    init_mc_i8mm_func(idx, 1, avg, FILTER_8TAP_SMOOTH,  smooth,  dir, mx, my, sz)

#define init_mc_i8mm_dirs(idx, sz)       \
    init_mc_i8mm_funcs(idx, h,  1, 0, sz); \
    init_mc_i8mm_funcs(idx, hv, 1, 1, sz)

            init_mc_i8mm_dirs(0, 64);
            init_mc_i8mm_dirs(1, 32);
            init_mc_i8mm_dirs(2, 16);
            init_mc_i8mm_dirs(3, 8);
            init_mc_i8mm_dirs(4, 4);
        }
#endif
    }
}

#define define_itxfm(type_a, type_b, sz)                                   \
void ff_vp9_##type_a##_##type_b##_##sz##x##sz##_add_neon(uint8_t *_dst,    \
                                                         ptrdiff_t stride, \
                                                         int16_t *_block, int eob)

#define define_itxfm_funcs(sz)      \
    define_itxfm(idct,  idct,  sz); \
    define_itxfm(iadst, idct,  sz); \
    define_itxfm(idct,  iadst, sz); \
    define_itxfm(iadst, iadst, sz)

define_itxfm_funcs(4);
define_itxfm_funcs(8);
define_itxfm_funcs(16);
define_itxfm(idct, idct, 32);
define_itxfm(iwht, iwht, 4);


static av_cold void vp9dsp_itxfm_init_aarch64(VP9DSPContext *dsp)
{
    int cpu_flags = av_get_cpu_flags();

    if (have_neon(cpu_flags)) {
#define init_itxfm(tx, sz)                                             \
    dsp->itxfm_add[tx][DCT_DCT]   = ff_vp9_idct_idct_##sz##_add_neon;  \
    dsp->itxfm_add[tx][DCT_ADST]  = ff_vp9_iadst_idct_##sz##_add_neon; \
    dsp->itxfm_add[tx][ADST_DCT]  = ff_vp9_idct_iadst_##sz##_add_neon; \
    dsp->itxfm_add[tx][ADST_ADST] = ff_vp9_iadst_iadst_##sz##_add_neon

#define init_idct(tx, nm)           \
    dsp->itxfm_add[tx][DCT_DCT]   = \
    dsp->itxfm_add[tx][ADST_DCT]  = \
    dsp->itxfm_add[tx][DCT_ADST]  = \
    dsp->itxfm_add[tx][ADST_ADST] = ff_vp9_##nm##_add_neon

        init_itxfm(TX_4X4, 4x4);
        init_itxfm(TX_8X8, 8x8);
        init_itxfm(TX_16X16, 16x16);
        init_idct(TX_32X32, idct_idct_32x32);
        init_idct(4, iwht_iwht_4x4);
    }
}

#define define_loop_filter(dir, wd, len) \
void ff_vp9_loop_filter_##dir##_##wd##_##len##_neon(uint8_t *dst, ptrdiff_t stride, int E, int I, int H)

#define define_loop_filters(wd, len) \
    define_loop_filter(h, wd, len);  \
    define_loop_filter(v, wd, len)

define_loop_filters(4, 8);
define_loop_filters(8, 8);
define_loop_filters(16, 8);

define_loop_filters(16, 16);

define_loop_filters(44, 16);
define_loop_filters(48, 16);
define_loop_filters(84, 16);
define_loop_filters(88, 16);

static av_cold void vp9dsp_loopfilter_init_aarch64(VP9DSPContext *dsp)
{
    int cpu_flags = av_get_cpu_flags();

    if (have_neon(cpu_flags)) {
        dsp->loop_filter_8[0][1] = ff_vp9_loop_filter_v_4_8_neon;
        dsp->loop_filter_8[0][0] = ff_vp9_loop_filter_h_4_8_neon;
        dsp->loop_filter_8[1][1] = ff_vp9_loop_filter_v_8_8_neon;
        dsp->loop_filter_8[1][0] = ff_vp9_loop_filter_h_8_8_neon;
        dsp->loop_filter_8[2][1] = ff_vp9_loop_filter_v_16_8_neon;
        dsp->loop_filter_8[2][0] = ff_vp9_loop_filter_h_16_8_neon;

        dsp->loop_filter_16[0] = ff_vp9_loop_filter_h_16_16_neon;
        dsp->loop_filter_16[1] = ff_vp9_loop_filter_v_16_16_neon;

        dsp->loop_filter_mix2[0][0][0] = ff_vp9_loop_filter_h_44_16_neon;
        dsp->loop_filter_mix2[0][0][1] = ff_vp9_loop_filter_v_44_16_neon;
        dsp->loop_filter_mix2[0][1][0] = ff_vp9_loop_filter_h_48_16_neon;
        dsp->loop_filter_mix2[0][1][1] = ff_vp9_loop_filter_v_48_16_neon;
        dsp->loop_filter_mix2[1][0][0] = ff_vp9_loop_filter_h_84_16_neon;
        dsp->loop_filter_mix2[1][0][1] = ff_vp9_loop_filter_v_84_16_neon;
        dsp->loop_filter_mix2[1][1][0] = ff_vp9_loop_filter_h_88_16_neon;
        dsp->loop_filter_mix2[1][1][1] = ff_vp9_loop_filter_v_88_16_neon;
    }
}

#define decl_ipred_fn(type, sz) \
void ff_vp9_ipred_##type##_##sz##_neon(uint8_t *dst, ptrdiff_t stride, \
                                       const uint8_t *left, const uint8_t *top)

#define decl_ipred_fns(sz) \
    decl_ipred_fn(vert,           sz); \
    decl_ipred_fn(hor,            sz); \
    decl_ipred_fn(dc,             sz); \
    decl_ipred_fn(dc_left,        sz); \
    decl_ipred_fn(dc_top,         sz); \
    decl_ipred_fn(dc_128,         sz); \
    decl_ipred_fn(dc_127,         sz); \
    decl_ipred_fn(dc_129,         sz); \
    decl_ipred_fn(tm,             sz); \
    decl_ipred_fn(diag_downleft,  sz); \
    decl_ipred_fn(diag_downright, sz); \
    decl_ipred_fn(vert_right,     sz); \
    decl_ipred_fn(hor_down,       sz); \
    decl_ipred_fn(vert_left,      sz); \
    decl_ipred_fn(hor_up,         sz)

decl_ipred_fns(4x4);
decl_ipred_fns(8x8);
decl_ipred_fns(16x16);
decl_ipred_fns(32x32);

static av_cold void vp9dsp_intrapred_init_aarch64(VP9DSPContext *dsp)
{
    int cpu_flags = av_get_cpu_flags();

    if (have_neon(cpu_flags)) {
#define init_ipred(tx, sz)                                                       \
    dsp->intra_pred[tx][VERT_PRED]            = ff_vp9_ipred_vert_##sz##_neon;           \
    dsp->intra_pred[tx][HOR_PRED]             = ff_vp9_ipred_hor_##sz##_neon;            \
    dsp->intra_pred[tx][DC_PRED]              = ff_vp9_ipred_dc_##sz##_neon;             \
    dsp->intra_pred[tx][DIAG_DOWN_LEFT_PRED]  = ff_vp9_ipred_diag_downleft_##sz##_neon;  \
    dsp->intra_pred[tx][DIAG_DOWN_RIGHT_PRED] = ff_vp9_ipred_diag_downright_##sz##_neon; \
    dsp->intra_pred[tx][VERT_RIGHT_PRED]      = ff_vp9_ipred_vert_right_##sz##_neon;     \
    dsp->intra_pred[tx][HOR_DOWN_PRED]        = ff_vp9_ipred_hor_down_##sz##_neon;       \
    dsp->intra_pred[tx][VERT_LEFT_PRED]       = ff_vp9_ipred_vert_left_##sz##_neon;      \
    dsp->intra_pred[tx][HOR_UP_PRED]          = ff_vp9_ipred_hor_up_##sz##_neon;         \
    dsp->intra_pred[tx][TM_VP8_PRED]          = ff_vp9_ipred_tm_##sz##_neon;             \
    dsp->intra_pred[tx][LEFT_DC_PRED]         = ff_vp9_ipred_dc_left_##sz##_neon;        \
    dsp->intra_pred[tx][TOP_DC_PRED]          = ff_vp9_ipred_dc_top_##sz##_neon;         \
    dsp->intra_pred[tx][DC_128_PRED]          = ff_vp9_ipred_dc_128_##sz##_neon;         \
    dsp->intra_pred[tx][DC_127_PRED]          = ff_vp9_ipred_dc_127_##sz##_neon;         \
    dsp->intra_pred[tx][DC_129_PRED]          = ff_vp9_ipred_dc_129_##sz##_neon

        init_ipred(TX_4X4,   4x4);
        init_ipred(TX_8X8,   8x8);
        init_ipred(TX_16X16, 16x16);
        init_ipred(TX_32X32, 32x32);
#undef init_ipred
    }
}

av_cold void ff_vp9dsp_init_aarch64(VP9DSPContext *dsp, int bpp)
{
    if (bpp == 10) {
        ff_vp9dsp_init_10bpp_aarch64(dsp);
        return;
    } else if (bpp == 12) {
        ff_vp9dsp_init_12bpp_aarch64(dsp);
        return;
    } else if (bpp != 8)
        return;

    vp9dsp_intrapred_init_aarch64(dsp);
    vp9dsp_mc_init_aarch64(dsp);
    vp9dsp_loopfilter_init_aarch64(dsp);
    vp9dsp_itxfm_init_aarch64(dsp);
}
