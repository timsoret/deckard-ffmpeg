/*
 * VC3/DNxHD decoder.
 * Copyright (c) 2007 SmartJog S.A., Baptiste Coudurier <baptiste dot coudurier at smartjog dot com>
 * Copyright (c) 2011 MirriAd Ltd
 * Copyright (c) 2015 Christophe Gisquet
 *
 * 10 bit support added by MirriAd Ltd, Joseph Artsimovich <joseph@mirriad.com>
 * Slice multithreading and MB interlaced support added by Christophe Gisquet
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

#include <stddef.h>
#include "config.h"
#include "libavutil/avassert.h"
#include "libavutil/cpu.h"
#include "libavutil/intreadwrite.h"
#include "libavutil/mem.h"
#include "libavutil/mem_internal.h"
#include "libavutil/pixdesc.h"
#if ARCH_X86_64 && HAVE_AVX2_EXTERNAL
#include "libavutil/x86/cpu.h"
#include "x86/simple_idct.h"
#elif ARCH_AARCH64 && HAVE_NEON
#include "libavutil/aarch64/cpu.h"
#include "aarch64/idct.h"
#endif

#include "avcodec.h"
#include "blockdsp.h"
#include "codec_internal.h"
#include "decode.h"
#include "dnxhddata.h"
#include "idctdsp.h"
#include "mathops.h"
#include "profiles.h"
#include "thread.h"

#if defined(__GNUC__) || defined(__clang__)
#define DNX_LIKELY(x)   __builtin_expect(!!(x), 1)
#define DNX_UNLIKELY(x) __builtin_expect(!!(x), 0)
#else
#define DNX_LIKELY(x)   (x)
#define DNX_UNLIKELY(x) (x)
#endif

typedef struct DNXQuantPair {
    int32_t scale;
    int32_t add;
} DNXQuantPair;

/* Strictly 64-byte aligned and 64-byte multiple (2624 B = 41 cache lines) to
 * eliminate cross-core false sharing across slice-thread workers. */
typedef struct RowContext {
    DECLARE_ALIGNED(64, int16_t, blocks)[12][64];
    DNXQuantPair luma_q[64];
    DNXQuantPair chroma_q[64];
    int last_dc[3];
    int last_qscale;
    int errors;
    /** -1:not set yet  0:off=RGB  1:on=YUV  2:variable */
    int format;
    uint8_t pad[40];
} RowContext;

typedef struct DNXBitReader {
    uint64_t bb;
    int valid;
    const uint8_t *p;
    const uint8_t *end;
} DNXBitReader;

typedef struct DNXLutBlock {
    uint8_t  permutated_scantable[64];  /* -2368 from ac_lut */
    uint16_t dc_lut[128];               /* -2304 from ac_lut: bits[3:0] | len[7:4] | (bits+len)[12:8] */
    uint16_t run_lut[1024];             /* -2048 from ac_lut: (run << 8) | bits */
    uint16_t ac_lut[2048];              /*     0 from ac_lut */
    uint16_t ac_sub_lut[64 * 32];       /* +4096 from ac_lut */
} DNXLutBlock;

typedef struct DNXRowRunState {
    const uint8_t  *p;
    const uint8_t  *end_safe;
    const uint16_t *ac_lut;
    RowContext     *row;
    void (*idct_put2)(uint8_t *dst0, uint8_t *dst1, ptrdiff_t line_size,
                      int16_t *blk0, int16_t *blk1);
    uint8_t        *dest_y;
    uint8_t        *dest_u;
    uint8_t        *dest_v;
    ptrdiff_t       ls_y;
    ptrdiff_t       ls_c;
    uint32_t        bitpos;
    uint32_t        expected_hdr12;
    uint32_t        x_rem;
    int32_t         err_blk;
    int32_t         err_idx;
} DNXRowRunState;

#if ARCH_X86_64 && HAVE_AVX2_EXTERNAL
int ff_dnxhd_decode_run_10_hqx_avx2_bmi2(DNXRowRunState *st);
int ff_dnxhd_decode_run_10_444_avx2_bmi2(DNXRowRunState *st);
int ff_dnxhd_decode_run_10_std_avx2_bmi2(DNXRowRunState *st);

_Static_assert(offsetof(RowContext, luma_q)   == 0x600, "RowContext.luma_q offset");
_Static_assert(offsetof(RowContext, chroma_q) == 0x800, "RowContext.chroma_q offset");
_Static_assert(offsetof(RowContext, last_dc)  == 0xA00, "RowContext.last_dc offset");
_Static_assert(offsetof(DNXLutBlock, ac_lut) - offsetof(DNXLutBlock, permutated_scantable) == 2368, "scantable offset");
_Static_assert(offsetof(DNXLutBlock, ac_lut) - offsetof(DNXLutBlock, dc_lut)  == 2304, "dc_lut offset");
_Static_assert(offsetof(DNXLutBlock, ac_lut) - offsetof(DNXLutBlock, run_lut) == 2048, "run_lut offset");
_Static_assert(offsetof(DNXLutBlock, ac_sub_lut) - offsetof(DNXLutBlock, ac_lut) == 4096, "ac_sub_lut offset");
_Static_assert(offsetof(DNXRowRunState, bitpos)  == 80, "DNXRowRunState.bitpos offset");
_Static_assert(offsetof(DNXRowRunState, err_idx) == 96, "DNXRowRunState.err_idx offset");
#endif

typedef struct DNXHDContext {
    AVCodecContext *avctx;
    void *rows_alloc;
    RowContext *rows;
    BlockDSPContext bdsp;
    const uint8_t* buf;
    int buf_size;
    int64_t cid;                        ///< compression id
    unsigned int width, height;
    enum AVPixelFormat pix_fmt;
    unsigned int mb_width, mb_height;
    uint32_t mb_scan_index[512];
    int data_offset;                    // End of mb_scan_index, where macroblocks start
    int cur_field;                      ///< current interlaced field
    /* Flat L1-resident contiguous LUT block (~10.3 KiB): reached via one base ptr. */
    DECLARE_ALIGNED(64, DNXLutBlock, luts);
    IDCTDSPContext idsp;
    void (*idct_put2)(uint8_t *dst0, uint8_t *dst1, ptrdiff_t line_size,
                      int16_t *blk0, int16_t *blk1);
    int (*decode_row_run)(DNXRowRunState *st);
    const CIDEntry *cid_table;
    int bit_depth; // 8, 10, 12 or 0 if not initialized at all.
    int level_bias;
    int is_444;
    int alpha;
    int lla;
    int mbaff;
    int act;
    int eob_is_4b_0xb;
    int (*decode_mb_blocks)(const struct DNXHDContext *ctx, RowContext *row,
                            DNXBitReader *br, unsigned *ac_mask_out);
} DNXHDContext;

static int dnxhd_decode_mb_blocks_8(const DNXHDContext *ctx, RowContext *row,
                                    DNXBitReader *br, unsigned *ac_mask_out);
static int dnxhd_decode_mb_blocks_10(const DNXHDContext *ctx, RowContext *row,
                                     DNXBitReader *br, unsigned *ac_mask_out);
static int dnxhd_decode_mb_blocks_10_hqx(const DNXHDContext *ctx, RowContext *row,
                                         DNXBitReader *br, unsigned *ac_mask_out);
static int dnxhd_decode_mb_blocks_10_444(const DNXHDContext *ctx, RowContext *row,
                                         DNXBitReader *br, unsigned *ac_mask_out);
static int dnxhd_decode_mb_blocks_12(const DNXHDContext *ctx, RowContext *row,
                                     DNXBitReader *br, unsigned *ac_mask_out);
static int dnxhd_decode_mb_blocks_12_444(const DNXHDContext *ctx, RowContext *row,
                                         DNXBitReader *br, unsigned *ac_mask_out);

static av_cold int dnxhd_decode_init(AVCodecContext *avctx)
{
    DNXHDContext *ctx = avctx->priv_data;

    ctx->avctx = avctx;
    ctx->cid = -1;
    if (avctx->colorspace == AVCOL_SPC_UNSPECIFIED) {
        avctx->colorspace = AVCOL_SPC_BT709;
    }

    avctx->coded_width  = FFALIGN(avctx->width,  16);
    avctx->coded_height = FFALIGN(avctx->height, 16);

    ctx->rows_alloc = av_calloc((size_t)avctx->thread_count * sizeof(*ctx->rows) + 64, 1);
    if (!ctx->rows_alloc)
        return AVERROR(ENOMEM);
    ctx->rows = (RowContext *)FFALIGN((uintptr_t)ctx->rows_alloc, 64);

    return 0;
}

static int dnxhd_init_vlc(DNXHDContext *ctx, uint32_t cid, int bitdepth)
{
    if (cid != ctx->cid) {
        const CIDEntry *cid_table = ff_dnxhd_get_cid_table(cid);
        int dc_count, k, sub_count = 0;

        if (!cid_table) {
            av_log(ctx->avctx, AV_LOG_ERROR, "unsupported cid %"PRIu32"\n", cid);
            return AVERROR(ENOSYS);
        }
        if (cid_table->bit_depth != bitdepth &&
            cid_table->bit_depth != DNXHD_VARIABLE) {
            av_log(ctx->avctx, AV_LOG_ERROR, "bit depth mismatches %d %d\n",
                   cid_table->bit_depth, bitdepth);
            return AVERROR_INVALIDDATA;
        }
        ctx->cid_table = cid_table;
        av_log(ctx->avctx, AV_LOG_VERBOSE, "Profile cid %"PRIu32".\n", cid);

        /* 1. Flat 7-bit DC LUT (256 bytes): bits[3:0] | len[7:4] | (bits+len)[12:8] */
        memset(ctx->luts.dc_lut, 0, sizeof(ctx->luts.dc_lut));
        dc_count = bitdepth > 8 ? 14 : 12;
        for (k = 0; k < dc_count; k++) {
            unsigned bits = cid_table->dc_bits[k];
            unsigned code = cid_table->dc_codes[k];
            unsigned shift = 7u - bits;
            unsigned start = code << shift;
            unsigned end   = (code + 1u) << shift;
            uint16_t val   = (uint16_t)(((bits + (unsigned)k) << 8) | ((unsigned)k << 4) | bits);
            av_assert0(bits >= 1 && bits <= 7 && end <= 128u);
            for (unsigned idx = start; idx < end; idx++)
                ctx->luts.dc_lut[idx] = val;
        }

        /* 2. Flat 10-bit Run LUT (2 KiB): (run << 8) | bits */
        memset(ctx->luts.run_lut, 0, sizeof(ctx->luts.run_lut));
        for (k = 0; k < 62; k++) {
            unsigned bits = cid_table->run_bits[k];
            unsigned code = cid_table->run_codes[k];
            unsigned shift = 10u - bits;
            unsigned start = code << shift;
            unsigned end   = (code + 1u) << shift;
            uint16_t val   = (uint16_t)(((unsigned)cid_table->run[k] << 8) | bits);
            av_assert0(bits >= 1 && bits <= 10 && end <= 1024u);
            for (unsigned idx = start; idx < end; idx++)
                ctx->luts.run_lut[idx] = val;
        }

        /* 3. Fused 11-bit + 5-bit AC LUTs (4 KiB + 4 KiB) embedding (level, flags, eob, bits) */
        for (k = 0; k < 2048; k++)
            ctx->luts.ac_lut[k] = 0x0080u;
        memset(ctx->luts.ac_sub_lut, 0, sizeof(ctx->luts.ac_sub_lut));

        ctx->eob_is_4b_0xb = (cid_table->ac_bits[cid_table->eob_index] == 4 &&
                              cid_table->ac_codes[cid_table->eob_index] == 0xBu);

        for (k = 0; k < 257; k++) {
            unsigned bits  = cid_table->ac_bits[k];
            unsigned code  = cid_table->ac_codes[k];
            unsigned level = cid_table->ac_info[2 * k + 0];
            unsigned flags = cid_table->ac_info[2 * k + 1];
            unsigned is_eob = (k == cid_table->eob_index) ? 0x40u : 0u;
            if (bits <= 11u) {
                unsigned shift = 11u - bits;
                unsigned start = code << shift;
                unsigned end   = (code + 1u) << shift;
                uint16_t val   = (uint16_t)((level << 8) | is_eob | (flags << 4) | bits);
                av_assert0(bits >= 1 && end <= 2048u);
                for (unsigned idx = start; idx < end; idx++)
                    ctx->luts.ac_lut[idx] = val;
            } else {
                unsigned sbits  = bits - 11u;
                unsigned prefix = code >> sbits;
                unsigned suffix = code & ((1u << sbits) - 1u);
                unsigned sub_idx;
                av_assert0(bits <= 16u && prefix < 2048u);
                if (ctx->luts.ac_lut[prefix] == 0x0080u) {
                    av_assert0(sub_count < 64);
                    sub_idx = (unsigned)sub_count++;
                    ctx->luts.ac_lut[prefix] = (uint16_t)(sub_idx << 8);
                } else {
                    sub_idx = ctx->luts.ac_lut[prefix] >> 8;
                }
                {
                    unsigned shift = 5u - sbits;
                    unsigned start = suffix << shift;
                    unsigned end   = (suffix + 1u) << shift;
                    uint16_t val   = (uint16_t)((level << 8) | is_eob | (flags << 4) | sbits);
                    uint16_t *sub  = ctx->luts.ac_sub_lut + sub_idx * 32u;
                    for (unsigned idx = start; idx < end; idx++)
                        sub[idx] = val;
                }
            }
        }

        ctx->cid = cid;
    }
    return 0;
}

static int dnxhd_get_profile(int cid)
{
    switch(cid) {
    case 1270:
        return AV_PROFILE_DNXHR_444;
    case 1271:
        return AV_PROFILE_DNXHR_HQX;
    case 1272:
        return AV_PROFILE_DNXHR_HQ;
    case 1273:
        return AV_PROFILE_DNXHR_SQ;
    case 1274:
        return AV_PROFILE_DNXHR_LB;
    }
    return AV_PROFILE_DNXHD;
}

static int dnxhd_decode_header(DNXHDContext *ctx, AVFrame *frame,
                               const uint8_t *buf, int buf_size,
                               int first_field)
{
    int i, cid, ret;
    int old_bit_depth = ctx->bit_depth, bitdepth;
    int old_level_bias = ctx->level_bias;
    int64_t old_cid = ctx->cid;
    uint64_t header_prefix;
    if (buf_size < 0x280) {
        av_log(ctx->avctx, AV_LOG_ERROR,
               "buffer too small (%d < 640).\n", buf_size);
        return AVERROR_INVALIDDATA;
    }

    header_prefix = ff_dnxhd_parse_header_prefix(buf);
    if (header_prefix == 0) {
        av_log(ctx->avctx, AV_LOG_ERROR,
               "unknown header 0x%02X 0x%02X 0x%02X 0x%02X 0x%02X\n",
               buf[0], buf[1], buf[2], buf[3], buf[4]);
        return AVERROR_INVALIDDATA;
    }
    if (buf[5] & 2) { /* interlaced */
        ctx->cur_field = first_field ? buf[5] & 1 : !ctx->cur_field;
        frame->flags |= AV_FRAME_FLAG_INTERLACED;
        if (first_field ^ ctx->cur_field)
            frame->flags |= AV_FRAME_FLAG_TOP_FIELD_FIRST;
        av_log(ctx->avctx, AV_LOG_DEBUG,
               "interlaced %d, cur field %d\n", buf[5] & 3, ctx->cur_field);
    } else {
        ctx->cur_field = 0;
    }
    ctx->mbaff = (buf[0x6] >> 5) & 1;
    ctx->alpha = buf[0x7] & 1;
    ctx->lla   = (buf[0x7] >> 1) & 1;
    if (ctx->alpha) {
        if (ctx->lla) {
            avpriv_request_sample(ctx->avctx, "RLE block alpha decoding");
        } else {
            avpriv_request_sample(ctx->avctx, "DCT block alpha decoding");
        }
    }

    ctx->height = AV_RB16(buf + 0x18);
    ctx->width  = AV_RB16(buf + 0x1a);

    switch(buf[0x21] >> 5) {
    case 1: bitdepth = 8; break;
    case 2: bitdepth = 10; break;
    case 3: bitdepth = 12; break;
    default:
        av_log(ctx->avctx, AV_LOG_ERROR,
               "Unknown bitdepth indicator (%d)\n", buf[0x21] >> 5);
        return AVERROR_INVALIDDATA;
    }

    cid = AV_RB32(buf + 0x28);

    ctx->avctx->profile = dnxhd_get_profile(cid);

    if ((ret = dnxhd_init_vlc(ctx, cid, bitdepth)) < 0)
        return ret;
    if (ctx->mbaff && ctx->cid_table->cid != 1260)
        av_log(ctx->avctx, AV_LOG_WARNING,
               "Adaptive MB interlace flag in an unsupported profile.\n");

    switch ((buf[0x2C] >> 1) & 3) {
    case 0: frame->colorspace = AVCOL_SPC_BT709;       break;
    case 1: frame->colorspace = AVCOL_SPC_BT2020_NCL;  break;
    case 2: frame->colorspace = AVCOL_SPC_BT2020_CL;   break;
    case 3: frame->colorspace = AVCOL_SPC_UNSPECIFIED; break;
    }

    ctx->act = buf[0x2C] & 1;
    if (ctx->act && ctx->cid_table->cid != 1256 && ctx->cid_table->cid != 1270)
        av_log(ctx->avctx, AV_LOG_WARNING,
               "Adaptive color transform in an unsupported profile.\n");

    ctx->is_444 = (buf[0x2C] >> 6) & 1;
    if (ctx->is_444) {
        if (bitdepth == 8) {
            avpriv_request_sample(ctx->avctx, "4:4:4 8 bits");
            return AVERROR_INVALIDDATA;
        } else if (bitdepth == 10) {
            ctx->decode_mb_blocks = dnxhd_decode_mb_blocks_10_444;
            ctx->level_bias = 32;
            ctx->pix_fmt = ctx->act ? AV_PIX_FMT_YUV444P10
                                    : AV_PIX_FMT_GBRP10;
        } else {
            ctx->decode_mb_blocks = dnxhd_decode_mb_blocks_12_444;
            ctx->level_bias = 32;
            ctx->pix_fmt = ctx->act ? AV_PIX_FMT_YUV444P12
                                    : AV_PIX_FMT_GBRP12;
        }
    } else if (bitdepth == 12) {
        ctx->decode_mb_blocks = dnxhd_decode_mb_blocks_12;
        ctx->level_bias = 8;
        ctx->pix_fmt = AV_PIX_FMT_YUV422P12;
    } else if (bitdepth == 10) {
        if (ctx->avctx->profile == AV_PROFILE_DNXHR_HQX) {
            ctx->decode_mb_blocks = dnxhd_decode_mb_blocks_10_hqx;
            ctx->level_bias = 32;
        } else {
            ctx->decode_mb_blocks = dnxhd_decode_mb_blocks_10;
            ctx->level_bias = 8;
        }
        ctx->pix_fmt = AV_PIX_FMT_YUV422P10;
    } else {
        ctx->decode_mb_blocks = dnxhd_decode_mb_blocks_8;
        ctx->level_bias = 32;
        ctx->pix_fmt = AV_PIX_FMT_YUV422P;
    }

    if (ctx->level_bias != old_level_bias || ctx->cid != old_cid) {
        for (i = 0; i < ctx->avctx->thread_count; i++)
            ctx->rows[i].last_qscale = 0;
    }

    ctx->avctx->bits_per_raw_sample = ctx->bit_depth = bitdepth;
    if (ctx->bit_depth != old_bit_depth) {
        ff_blockdsp_init(&ctx->bdsp);
        ff_idctdsp_init(&ctx->idsp, ctx->avctx);
        ff_permute_scantable(ctx->luts.permutated_scantable, ff_zigzag_direct,
                             ctx->idsp.idct_permutation);
        ctx->idct_put2 = NULL;
#if ARCH_X86_64 && HAVE_AVX2_EXTERNAL
        if (ctx->idsp.perm_type == FF_IDCT_PERM_TRANSPOSE &&
            EXTERNAL_AVX2_FAST(av_get_cpu_flags())) {
            if (ctx->bit_depth == 10 &&
                (ctx->idsp.idct_put == ff_simple_idct10_put_avx ||
                 ctx->idsp.idct_put == ff_simple_idct10_put_sse2))
                ctx->idct_put2 = ff_simple_idct10_put2_avx2;
            else if (ctx->bit_depth == 12 &&
                     (ctx->idsp.idct_put == ff_simple_idct12_put_avx ||
                      ctx->idsp.idct_put == ff_simple_idct12_put_sse2))
                ctx->idct_put2 = ff_simple_idct12_put2_avx2;
        }
#elif ARCH_AARCH64 && HAVE_NEON
        if (ctx->idsp.perm_type == FF_IDCT_PERM_TRANSPOSE &&
            have_neon(av_get_cpu_flags())) {
            if (ctx->bit_depth == 10 &&
                ctx->idsp.idct_put == ff_simple_idct10_put_neon)
                ctx->idct_put2 = ff_simple_idct10_put2_neon;
            else if (ctx->bit_depth == 12 &&
                     ctx->idsp.idct_put == ff_simple_idct12_put_neon)
                ctx->idct_put2 = ff_simple_idct12_put2_neon;
        }
#endif
        for (i = 0; i < ctx->avctx->thread_count; i++)
            memset(ctx->rows[i].blocks, 0, sizeof(ctx->rows[i].blocks));
    }

    ctx->decode_row_run = NULL;
#if ARCH_X86_64 && HAVE_AVX2_EXTERNAL
    if (ctx->bit_depth == 10 && ctx->idct_put2 && !ctx->mbaff &&
        ctx->eob_is_4b_0xb && ctx->cid_table->index_bits == 6) {
        int cpu_flags = av_get_cpu_flags();
        if (EXTERNAL_AVX2_FAST(cpu_flags) && (cpu_flags & AV_CPU_FLAG_BMI2)) {
            if (ctx->is_444)
                ctx->decode_row_run = ff_dnxhd_decode_run_10_444_avx2_bmi2;
            else if (ctx->avctx->profile == AV_PROFILE_DNXHR_HQX)
                ctx->decode_row_run = ff_dnxhd_decode_run_10_hqx_avx2_bmi2;
            else
                ctx->decode_row_run = ff_dnxhd_decode_run_10_std_avx2_bmi2;
        }
    }
#endif

    // make sure profile size constraints are respected
    // DNx100 allows 1920->1440 and 1280->960 subsampling
    if (ctx->width != ctx->cid_table->width &&
        ctx->cid_table->width != DNXHD_VARIABLE) {
        av_reduce(&ctx->avctx->sample_aspect_ratio.num,
                  &ctx->avctx->sample_aspect_ratio.den,
                  ctx->width, ctx->cid_table->width, 255);
        ctx->width = ctx->cid_table->width;
    }

    if (buf_size < ctx->cid_table->coding_unit_size) {
        av_log(ctx->avctx, AV_LOG_ERROR, "incorrect frame size (%d < %u).\n",
               buf_size, ctx->cid_table->coding_unit_size);
        return AVERROR_INVALIDDATA;
    }

    ctx->mb_width  = (ctx->width + 15)>> 4;
    ctx->mb_height = AV_RB16(buf + 0x16c);

    if ((ctx->height + 15) >> 4 == ctx->mb_height && (frame->flags & AV_FRAME_FLAG_INTERLACED))
        ctx->height <<= 1;

    av_log(ctx->avctx, AV_LOG_VERBOSE, "%dx%d, 4:%s %d bits, MBAFF=%d ACT=%d\n",
           ctx->width, ctx->height, ctx->is_444 ? "4:4" : "2:2",
           ctx->bit_depth, ctx->mbaff, ctx->act);

    // Newer format supports variable mb_scan_index sizes
    if (ctx->mb_height > 68 && ff_dnxhd_check_header_prefix_hr(header_prefix)) {
        ctx->data_offset = 0x170 + (ctx->mb_height << 2);
    } else {
        if (ctx->mb_height > 68) {
            av_log(ctx->avctx, AV_LOG_ERROR,
                   "mb height too big: %d\n", ctx->mb_height);
            return AVERROR_INVALIDDATA;
        }
        ctx->data_offset = 0x280;
    }
    if ((ctx->mb_height << !!(frame->flags & AV_FRAME_FLAG_INTERLACED)) > (ctx->height + 15) >> 4) {
        av_log(ctx->avctx, AV_LOG_ERROR,
                "mb height too big: %d\n", ctx->mb_height);
        return AVERROR_INVALIDDATA;
    }

    if (buf_size < ctx->data_offset) {
        av_log(ctx->avctx, AV_LOG_ERROR,
               "buffer too small (%d < %d).\n", buf_size, ctx->data_offset);
        return AVERROR_INVALIDDATA;
    }

    if (ctx->mb_height > FF_ARRAY_ELEMS(ctx->mb_scan_index)) {
        av_log(ctx->avctx, AV_LOG_ERROR,
               "mb_height too big (%d > %zu).\n", ctx->mb_height, FF_ARRAY_ELEMS(ctx->mb_scan_index));
        return AVERROR_INVALIDDATA;
    }

    for (i = 0; i < ctx->mb_height; i++) {
        ctx->mb_scan_index[i] = AV_RB32(buf + 0x170 + (i << 2));
        ff_dlog(ctx->avctx, "mb scan index %d, pos %d: %"PRIu32"\n",
                i, 0x170 + (i << 2), ctx->mb_scan_index[i]);
        if (buf_size - ctx->data_offset < ctx->mb_scan_index[i]) {
            av_log(ctx->avctx, AV_LOG_ERROR,
                   "invalid mb scan index (%"PRIu32" vs %u).\n",
                   ctx->mb_scan_index[i], buf_size - ctx->data_offset);
            return AVERROR_INVALIDDATA;
        }
    }

    return 0;
}

static av_always_inline void dnx_refill(uint64_t *pbb, int *pvalid,
                                        const uint8_t **pp, const uint8_t *end)
{
    if (*pvalid <= 32) {
        const uint8_t *p = *pp;
        if (DNX_LIKELY(p + 4 <= end)) {
            *pbb |= (uint64_t)AV_RB32(p) << (32 - *pvalid);
            *pp = p + 4;
            *pvalid += 32;
        } else if (p < end) {
            while (p < end && *pvalid <= 56) {
                *pbb |= (uint64_t)(*p++) << (56 - *pvalid);
                *pvalid += 8;
            }
            *pp = p;
        }
    }
}

static av_always_inline void dnx_splat_8x8_u16(uint8_t *dst, ptrdiff_t line_size, uint16_t val)
{
    uint64_t v4 = (uint64_t)val * 0x0001000100010001ULL;
    for (int y = 0; y < 8; y++) {
        AV_WN64(dst, v4);
        AV_WN64(dst + 8, v4);
        dst += line_size;
    }
}

static av_always_inline void dnx_idct_put2_or_dc(const DNXHDContext *ctx,
                                                 uint8_t *dst0, uint8_t *dst1,
                                                 ptrdiff_t line_size,
                                                 int16_t *blk0, int16_t *blk1,
                                                 unsigned ac_pair_mask)
{
    if (!ac_pair_mask) {
        int dc0 = blk0[0], dc1 = blk1[0];
        uint16_t v0, v1;
        blk0[0] = 0;
        blk1[0] = 0;
        if (ctx->bit_depth == 10) {
#if ARCH_AARCH64
            /* Match exact wrapping shrn #12 in ff_simple_idct10_put_neon / C simple_idct */
            v0 = (uint16_t)av_clip_uintp2(((int16_t)(dc0 * 4) + 16) >> 5, 10);
            v1 = (uint16_t)av_clip_uintp2(((int16_t)(dc1 * 4) + 16) >> 5, 10);
#else
            v0 = (uint16_t)av_clip_uintp2((av_clip_int16(dc0 * 4) + 16) >> 5, 10);
            v1 = (uint16_t)av_clip_uintp2((av_clip_int16(dc1 * 4) + 16) >> 5, 10);
#endif
        } else {
#if ARCH_AARCH64
            /* Match exact W4=32767 in ff_simple_idct12_put_neon / C simple_idct (0/65536 diff) */
            v0 = (uint16_t)av_clip_uintp2((32767 * (((dc0 + 1) >> 1) + 2)) >> 17, 12);
            v1 = (uint16_t)av_clip_uintp2((32767 * (((dc1 + 1) >> 1) + 2)) >> 17, 12);
#else
            v0 = (uint16_t)av_clip_uintp2(((int16_t)(av_clip_int16((dc0 + 1) >> 1) + 2)) >> 2, 12);
            v1 = (uint16_t)av_clip_uintp2(((int16_t)(av_clip_int16((dc1 + 1) >> 1) + 2)) >> 2, 12);
#endif
        }
        dnx_splat_8x8_u16(dst0, line_size, v0);
        dnx_splat_8x8_u16(dst1, line_size, v1);
        return;
    }
    ctx->idct_put2(dst0, dst1, line_size, blk0, blk1);
}

static av_always_inline int dnxhd_decode_mb_blocks_tmpl(const DNXHDContext *ctx,
                                                        RowContext *row,
                                                        DNXBitReader *br,
                                                        unsigned *ac_mask_out,
                                                        int index_bits,
                                                        int level_shift,
                                                        int dc_shift,
                                                        int is_444)
{
    const uint16_t *restrict dc_lut     = ctx->luts.dc_lut;
    const uint16_t *restrict ac_lut     = ctx->luts.ac_lut;
    const uint16_t *restrict ac_sub_lut = ctx->luts.ac_sub_lut;
    const uint16_t *restrict run_lut    = ctx->luts.run_lut;
    const uint8_t  *restrict scantable  = ctx->luts.permutated_scantable;
    const int need_clear = !ctx->idct_put2 || (ctx->avctx->flags & AV_CODEC_FLAG_GRAY);
    const int nblocks    = is_444 ? 12 : 8;
    uint64_t bb          = br->bb;
    int valid            = br->valid;
    const uint8_t *p     = br->p;
    const uint8_t *end   = br->end;
    unsigned ac_mask     = 0;

    for (int n = 0; n < nblocks; n++) {
        int16_t *restrict block = row->blocks[n];
        int component = is_444 ? ((n >> 1) % 3) : ((n & 2) ? (1 + (n & 1)) : 0);
        const DNXQuantPair *restrict q = component ? row->chroma_q : row->luma_q;
        uint32_t dc_ent, len, bits;
        int i = 0;

        if (need_clear)
            ctx->bdsp.clear_block(block);

        /* Decode DC coefficient (max 7 + 13 = 20 bits) */
        dnx_refill(&bb, &valid, &p, end);
        dc_ent = dc_lut[bb >> 57];
        bits   = dc_ent & 0xFu;
        if (DNX_UNLIKELY(!bits)) {
            br->bb = bb; br->valid = valid; br->p = p;
            return -1;
        }
        len = (dc_ent >> 4) & 0xFu;
        bb <<= bits;
        valid -= (int)bits;
        if (len) {
            int32_t top  = (int32_t)(bb >> 32);
            int32_t sign = ~top >> 31;
            int32_t diff = ((int32_t)(((uint32_t)(sign ^ top)) >> (32u - len)) ^ sign) - sign;
            bb <<= len;
            valid -= (int)len;
            row->last_dc[component] += diff * (1 << dc_shift);
        }
        block[0] = (int16_t)row->last_dc[component];

        /* Decode AC coefficients (max 16 + 1 + 6 + 10 = 33 bits per coeff) */
        for (;;) {
            uint32_t entry;
            int level, flags, sign;

            dnx_refill(&bb, &valid, &p, end);
            entry = ac_lut[bb >> 53];
            bits  = entry & 0xFu;
            if (DNX_UNLIKELY(!bits)) {
                if (DNX_UNLIKELY(entry & 0x80u)) {
                    br->bb = bb; br->valid = valid; br->p = p;
                    return -1;
                }
                bb <<= 11;
                valid -= 11;
                entry = ac_sub_lut[(entry >> 3) + (bb >> 59)];
                bits  = entry & 0xFu;
                if (DNX_UNLIKELY(!bits)) {
                    br->bb = bb; br->valid = valid; br->p = p;
                    return -1;
                }
            }
            bb <<= bits;
            valid -= (int)bits;
            if (entry & 0x40u)
                break;

            level = (int)(entry >> 8);
            flags = (int)((entry >> 4) & 3u);

            sign = (int)((int64_t)bb >> 63);
            bb <<= 1;
            valid -= 1;

            if (flags & 1) {
                level += (int)(bb >> (64 - index_bits)) << 7;
                bb <<= index_bits;
                valid -= index_bits;
            }

            if (flags & 2) {
                uint32_t re    = run_lut[bb >> 54];
                unsigned rbits = re & 0xFFu;
                if (DNX_UNLIKELY(!rbits)) {
                    br->bb = bb; br->valid = valid; br->p = p;
                    return -1;
                }
                bb <<= rbits;
                valid -= (int)rbits;
                i += (int)(re >> 8);
            }

            if (DNX_UNLIKELY(++i > 63)) {
                av_log(ctx->avctx, AV_LOG_ERROR, "ac tex damaged %d, %d\n", n, i);
                br->bb = bb; br->valid = valid; br->p = p;
                return -1;
            }

            level = (level * q[i].scale + q[i].add) >> level_shift;
            block[scantable[i]] = (int16_t)((level ^ sign) - sign);
            ac_mask |= 1u << n;
        }
    }

    br->bb = bb;
    br->valid = valid;
    br->p = p;
    *ac_mask_out = ac_mask;
    return 0;
}

static int dnxhd_decode_mb_blocks_8(const DNXHDContext *ctx, RowContext *row,
                                    DNXBitReader *br, unsigned *ac_mask_out)
{
    return dnxhd_decode_mb_blocks_tmpl(ctx, row, br, ac_mask_out, 4, 6, 0, 0);
}

static int dnxhd_decode_mb_blocks_10(const DNXHDContext *ctx, RowContext *row,
                                     DNXBitReader *br, unsigned *ac_mask_out)
{
    return dnxhd_decode_mb_blocks_tmpl(ctx, row, br, ac_mask_out, 6, 4, 0, 0);
}

static int dnxhd_decode_mb_blocks_10_hqx(const DNXHDContext *ctx, RowContext *row,
                                         DNXBitReader *br, unsigned *ac_mask_out)
{
    return dnxhd_decode_mb_blocks_tmpl(ctx, row, br, ac_mask_out, 6, 6, 0, 0);
}

static int dnxhd_decode_mb_blocks_10_444(const DNXHDContext *ctx, RowContext *row,
                                         DNXBitReader *br, unsigned *ac_mask_out)
{
    return dnxhd_decode_mb_blocks_tmpl(ctx, row, br, ac_mask_out, 6, 6, 0, 1);
}

static int dnxhd_decode_mb_blocks_12(const DNXHDContext *ctx, RowContext *row,
                                     DNXBitReader *br, unsigned *ac_mask_out)
{
    return dnxhd_decode_mb_blocks_tmpl(ctx, row, br, ac_mask_out, 6, 4, 2, 0);
}

static int dnxhd_decode_mb_blocks_12_444(const DNXHDContext *ctx, RowContext *row,
                                         DNXBitReader *br, unsigned *ac_mask_out)
{
    return dnxhd_decode_mb_blocks_tmpl(ctx, row, br, ac_mask_out, 6, 4, 2, 1);
}

static int dnxhd_decode_row(AVCodecContext *avctx, void *data,
                            int rownb, int threadnb)
{
    const DNXHDContext *ctx = avctx->priv_data;
    AVFrame *frame = data;
    uint32_t offset = ctx->mb_scan_index[rownb];
    RowContext *row = ctx->rows + threadnb;
    const int shift1 = ctx->bit_depth >= 10;
    const int is_interlaced = !!(frame->flags & AV_FRAME_FLAG_INTERLACED);
    const int is_gray = !!(ctx->avctx->flags & AV_CODEC_FLAG_GRAY);
    const int use_idct2 = ctx->idct_put2 && !is_gray;
    const ptrdiff_t base_ls_luma   = is_interlaced ? (ptrdiff_t)frame->linesize[0] << 1 : frame->linesize[0];
    const ptrdiff_t base_ls_chroma = is_interlaced ? (ptrdiff_t)frame->linesize[1] << 1 : frame->linesize[1];
    const int dct_x_offset = 8 << shift1;
    const int y_step = 16 << shift1;
    const int c_step = 8 << (shift1 + ctx->is_444);
    uint8_t *row_y = frame->data[0] + ((ptrdiff_t)rownb * base_ls_luma   << 4);
    uint8_t *row_u = frame->data[1] + ((ptrdiff_t)rownb * base_ls_chroma << 4);
    uint8_t *row_v = frame->data[2] + ((ptrdiff_t)rownb * base_ls_chroma << 4);
    DNXBitReader br;

    if (is_interlaced && ctx->cur_field) {
        row_y += frame->linesize[0];
        row_u += frame->linesize[1];
        row_v += frame->linesize[2];
    }

    if ((int64_t)ctx->buf_size - offset < 0) {
        row->errors++;
        return AVERROR_INVALIDDATA;
    }

    const uint8_t *row_start = ctx->buf + offset;
    const int use_row_asm = use_idct2 && ctx->decode_row_run != NULL;

    br.p   = row_start;
    br.end = ctx->buf + ctx->buf_size;
    if (br.p + 8 <= br.end) {
        br.bb    = AV_RB64(br.p);
        br.p    += 8;
        br.valid = 64;
    } else {
        br.bb    = 0;
        br.valid = 0;
        dnx_refill(&br.bb, &br.valid, &br.p, br.end);
        dnx_refill(&br.bb, &br.valid, &br.p, br.end);
    }

    row->last_dc[0] =
    row->last_dc[1] =
    row->last_dc[2] = 1 << (ctx->bit_depth + 2); // for levels +2^(bitdepth-1)

    for (unsigned x = 0; x < ctx->mb_width; x++) {
        int qscale, act, interlaced_mb = 0;
        unsigned ac_mask = 0;
        ptrdiff_t dct_linesize_luma   = base_ls_luma;
        ptrdiff_t dct_linesize_chroma = base_ls_chroma;
        ptrdiff_t dct_y_offset;
        uint8_t *dest_y;
        uint8_t *dest_u;
        uint8_t *dest_v;

        if (use_row_asm && row->last_qscale > 0) {
            int64_t bit_off = ((int64_t)(br.p - row_start) << 3) - br.valid;
            if (bit_off >= 0 && row_start + (bit_off >> 3) + 3200 < br.end) {
                DNXRowRunState st;
                int run_ret;
                st.p              = row_start + (bit_off >> 3);
                st.end_safe       = br.end - 3200;
                st.ac_lut         = ctx->luts.ac_lut;
                st.row            = row;
                st.idct_put2      = ctx->idct_put2;
                st.dest_y         = row_y + (size_t)x * (size_t)y_step;
                st.dest_u         = row_u + (size_t)x * (size_t)c_step;
                st.dest_v         = row_v + (size_t)x * (size_t)c_step;
                st.ls_y           = base_ls_luma;
                st.ls_c           = base_ls_chroma;
                st.bitpos         = (uint32_t)(bit_off & 7);
                st.expected_hdr12 = ((uint32_t)row->last_qscale << 1) |
                                    (uint32_t)(ctx->act && row->format == 1 ? 1u : 0u);
                st.x_rem          = ctx->mb_width - x;
                st.err_blk        = -1;
                st.err_idx        = 0;

                run_ret = ctx->decode_row_run(&st);
                if (DNX_UNLIKELY(run_ret < 0)) {
                    if (st.err_idx > 63)
                        av_log(ctx->avctx, AV_LOG_ERROR, "ac tex damaged %d, %d\n",
                               st.err_blk, st.err_idx);
                    memset(row->blocks, 0, sizeof(row->blocks));
                    row->errors++;
                    return AVERROR_INVALIDDATA;
                }
                x = ctx->mb_width - st.x_rem;
                br.p     = st.p + 8;
                br.bb    = AV_RB64(st.p) << st.bitpos;
                br.valid = 64 - (int)st.bitpos;
                if (x >= ctx->mb_width)
                    break;
            }
        }

        dest_y = row_y + (size_t)x * (size_t)y_step;
        dest_u = row_u + (size_t)x * (size_t)c_step;
        dest_v = row_v + (size_t)x * (size_t)c_step;

        dnx_refill(&br.bb, &br.valid, &br.p, br.end);
        if (ctx->mbaff) {
            interlaced_mb = (int)(br.bb >> 63);
            qscale = (int)((br.bb >> 53) & 0x3FFu);
            act    = (int)((br.bb >> 52) & 1u);
        } else {
            qscale = (int)(br.bb >> 53);
            act    = (int)((br.bb >> 52) & 1u);
        }
        br.bb <<= 12;
        br.valid -= 12;

        if (DNX_UNLIKELY(act)) {
            if (!ctx->act) {
                static int act_warned;
                if (!act_warned) {
                    act_warned = 1;
                    av_log(ctx->avctx, AV_LOG_ERROR,
                           "ACT flag set, in violation of frame header.\n");
                }
            } else if (row->format == -1) {
                row->format = act;
            } else if (row->format != act) {
                row->format = 2; // Variable
            }
        }

        if (qscale != row->last_qscale) {
            const int bias = ctx->level_bias;
            const uint8_t *restrict lw = ctx->cid_table->luma_weight;
            const uint8_t *restrict cw = ctx->cid_table->chroma_weight;
            for (int i = 0; i < 64; i++) {
                int ls = qscale * lw[i];
                int cs = qscale * cw[i];
                row->luma_q[i].scale   = ls;
                row->luma_q[i].add     = (ls >> 1) + ((bias < 32 || lw[i] != bias) ? bias : 0);
                row->chroma_q[i].scale = cs;
                row->chroma_q[i].add   = (cs >> 1) + ((bias < 32 || cw[i] != bias) ? bias : 0);
            }
            row->last_qscale = qscale;
        }

        if (DNX_UNLIKELY(ctx->decode_mb_blocks(ctx, row, &br, &ac_mask) < 0)) {
            if (use_idct2)
                memset(row->blocks, 0, sizeof(row->blocks));
            row->errors++;
            return AVERROR_INVALIDDATA;
        }

        if (interlaced_mb) {
            dct_linesize_luma   <<= 1;
            dct_linesize_chroma <<= 1;
        }

        dct_y_offset = interlaced_mb ? frame->linesize[0] : (dct_linesize_luma << 3);
        if (use_idct2) {
            if (!ctx->is_444) {
                dnx_idct_put2_or_dc(ctx, dest_y,                dest_y + dct_x_offset,
                                    dct_linesize_luma,   row->blocks[0], row->blocks[1], ac_mask & ((1u << 0) | (1u << 1)));
                dnx_idct_put2_or_dc(ctx, dest_y + dct_y_offset, dest_y + dct_y_offset + dct_x_offset,
                                    dct_linesize_luma,   row->blocks[4], row->blocks[5], ac_mask & ((1u << 4) | (1u << 5)));
                dct_y_offset = interlaced_mb ? frame->linesize[1] : (dct_linesize_chroma << 3);
                dnx_idct_put2_or_dc(ctx, dest_u,                dest_u + dct_y_offset,
                                    dct_linesize_chroma, row->blocks[2], row->blocks[6], ac_mask & ((1u << 2) | (1u << 6)));
                dnx_idct_put2_or_dc(ctx, dest_v,                dest_v + dct_y_offset,
                                    dct_linesize_chroma, row->blocks[3], row->blocks[7], ac_mask & ((1u << 3) | (1u << 7)));
            } else {
                dnx_idct_put2_or_dc(ctx, dest_y,                dest_y + dct_x_offset,
                                    dct_linesize_luma,   row->blocks[0], row->blocks[1], ac_mask & ((1u << 0) | (1u << 1)));
                dnx_idct_put2_or_dc(ctx, dest_y + dct_y_offset, dest_y + dct_y_offset + dct_x_offset,
                                    dct_linesize_luma,   row->blocks[6], row->blocks[7], ac_mask & ((1u << 6) | (1u << 7)));
                dct_y_offset = interlaced_mb ? frame->linesize[1] : (dct_linesize_chroma << 3);
                dnx_idct_put2_or_dc(ctx, dest_u,                dest_u + dct_x_offset,
                                    dct_linesize_chroma, row->blocks[2], row->blocks[3], ac_mask & ((1u << 2) | (1u << 3)));
                dnx_idct_put2_or_dc(ctx, dest_u + dct_y_offset, dest_u + dct_y_offset + dct_x_offset,
                                    dct_linesize_chroma, row->blocks[8], row->blocks[9], ac_mask & ((1u << 8) | (1u << 9)));
                dnx_idct_put2_or_dc(ctx, dest_v,                dest_v + dct_x_offset,
                                    dct_linesize_chroma, row->blocks[4], row->blocks[5], ac_mask & ((1u << 4) | (1u << 5)));
                dnx_idct_put2_or_dc(ctx, dest_v + dct_y_offset, dest_v + dct_y_offset + dct_x_offset,
                                    dct_linesize_chroma, row->blocks[10], row->blocks[11], ac_mask & ((1u << 10) | (1u << 11)));
            }
        } else if (!ctx->is_444) {
            ctx->idsp.idct_put(dest_y,                               dct_linesize_luma, row->blocks[0]);
            ctx->idsp.idct_put(dest_y + dct_x_offset,                dct_linesize_luma, row->blocks[1]);
            ctx->idsp.idct_put(dest_y + dct_y_offset,                dct_linesize_luma, row->blocks[4]);
            ctx->idsp.idct_put(dest_y + dct_y_offset + dct_x_offset, dct_linesize_luma, row->blocks[5]);

            if (!is_gray) {
                dct_y_offset = interlaced_mb ? frame->linesize[1] : (dct_linesize_chroma << 3);
                ctx->idsp.idct_put(dest_u,                dct_linesize_chroma, row->blocks[2]);
                ctx->idsp.idct_put(dest_v,                dct_linesize_chroma, row->blocks[3]);
                ctx->idsp.idct_put(dest_u + dct_y_offset, dct_linesize_chroma, row->blocks[6]);
                ctx->idsp.idct_put(dest_v + dct_y_offset, dct_linesize_chroma, row->blocks[7]);
            }
        } else {
            ctx->idsp.idct_put(dest_y,                               dct_linesize_luma, row->blocks[0]);
            ctx->idsp.idct_put(dest_y + dct_x_offset,                dct_linesize_luma, row->blocks[1]);
            ctx->idsp.idct_put(dest_y + dct_y_offset,                dct_linesize_luma, row->blocks[6]);
            ctx->idsp.idct_put(dest_y + dct_y_offset + dct_x_offset, dct_linesize_luma, row->blocks[7]);

            if (!is_gray) {
                dct_y_offset = interlaced_mb ? frame->linesize[1] : (dct_linesize_chroma << 3);
                ctx->idsp.idct_put(dest_u,                               dct_linesize_chroma, row->blocks[2]);
                ctx->idsp.idct_put(dest_u + dct_x_offset,                dct_linesize_chroma, row->blocks[3]);
                ctx->idsp.idct_put(dest_u + dct_y_offset,                dct_linesize_chroma, row->blocks[8]);
                ctx->idsp.idct_put(dest_u + dct_y_offset + dct_x_offset, dct_linesize_chroma, row->blocks[9]);
                ctx->idsp.idct_put(dest_v,                               dct_linesize_chroma, row->blocks[4]);
                ctx->idsp.idct_put(dest_v + dct_x_offset,                dct_linesize_chroma, row->blocks[5]);
                ctx->idsp.idct_put(dest_v + dct_y_offset,                dct_linesize_chroma, row->blocks[10]);
                ctx->idsp.idct_put(dest_v + dct_y_offset + dct_x_offset, dct_linesize_chroma, row->blocks[11]);
            }
        }
    }

    return 0;
}

static int dnxhd_decode_frame(AVCodecContext *avctx, AVFrame *picture,
                              int *got_frame, AVPacket *avpkt)
{
    const uint8_t *buf = avpkt->data;
    int buf_size = avpkt->size;
    DNXHDContext *ctx = avctx->priv_data;
    int first_field = 1;
    int ret, i;

    ff_dlog(avctx, "frame size %d\n", buf_size);

    for (i = 0; i < avctx->thread_count; i++)
        ctx->rows[i].format = -1;

decode_coding_unit:
    if ((ret = dnxhd_decode_header(ctx, picture, buf, buf_size, first_field)) < 0)
        return ret;

    if ((avctx->width || avctx->height) &&
        (ctx->width != avctx->width || ctx->height != avctx->height)) {
        av_log(avctx, AV_LOG_WARNING, "frame size changed: %dx%d -> %ux%u\n",
               avctx->width, avctx->height, ctx->width, ctx->height);
        first_field = 1;
    }
    if (avctx->pix_fmt != AV_PIX_FMT_NONE && avctx->pix_fmt != ctx->pix_fmt) {
        av_log(avctx, AV_LOG_WARNING, "pix_fmt changed: %s -> %s\n",
               av_get_pix_fmt_name(avctx->pix_fmt), av_get_pix_fmt_name(ctx->pix_fmt));
        first_field = 1;
    }

    avctx->pix_fmt = ctx->pix_fmt;
    ret = ff_set_dimensions(avctx, ctx->width, ctx->height);
    if (ret < 0)
        return ret;

    if (avctx->skip_frame >= AVDISCARD_ALL && !ctx->act) {
        ff_thread_finish_setup(avctx);
        return avpkt->size;
    }

    if (first_field) {
        if ((ret = ff_thread_get_buffer(avctx, picture, 0)) < 0)
            return ret;
    }

    ctx->buf_size = buf_size - ctx->data_offset;
    ctx->buf = buf + ctx->data_offset;
    avctx->execute2(avctx, dnxhd_decode_row, picture, NULL, ctx->mb_height);

    if (first_field && (picture->flags & AV_FRAME_FLAG_INTERLACED)) {
        buf      += ctx->cid_table->coding_unit_size;
        buf_size -= ctx->cid_table->coding_unit_size;
        first_field = 0;
        goto decode_coding_unit;
    }

    ret = 0;
    for (i = 0; i < avctx->thread_count; i++) {
        ret += ctx->rows[i].errors;
        ctx->rows[i].errors = 0;
    }

    if (ctx->act) {
        static int act_warned;
        int format = ctx->rows[0].format;
        for (i = 1; i < avctx->thread_count; i++) {
            if (ctx->rows[i].format != format &&
                ctx->rows[i].format != -1 /* not run */) {
                if (format == -1) {
                    format = ctx->rows[i].format;
                } else {
                    format = 2;
                    break;
                }
            }
        }
        switch (format) {
        case -1:
        case 2:
            if (!act_warned) {
                act_warned = 1;
                av_log(ctx->avctx, AV_LOG_ERROR,
                       "Unsupported: variable ACT flag.\n");
            }
            break;
        case 0:
            ctx->pix_fmt = ctx->bit_depth==10
                         ? AV_PIX_FMT_GBRP10 : AV_PIX_FMT_GBRP12;
            break;
        case 1:
            ctx->pix_fmt = ctx->bit_depth==10
                         ? AV_PIX_FMT_YUV444P10 : AV_PIX_FMT_YUV444P12;
            break;
        }
    }
    avctx->pix_fmt = ctx->pix_fmt;
    if (ret) {
        av_log(ctx->avctx, AV_LOG_ERROR, "%d lines with errors\n", ret);
        return AVERROR_INVALIDDATA;
    }

    *got_frame = 1;
    return avpkt->size;
}

static av_cold int dnxhd_decode_close(AVCodecContext *avctx)
{
    DNXHDContext *ctx = avctx->priv_data;

    av_freep(&ctx->rows_alloc);
    ctx->rows = NULL;

    return 0;
}

const FFCodec ff_dnxhd_decoder = {
    .p.name         = "dnxhd",
    CODEC_LONG_NAME("VC3/DNxHD"),
    .p.type         = AVMEDIA_TYPE_VIDEO,
    .p.id           = AV_CODEC_ID_DNXHD,
    .priv_data_size = sizeof(DNXHDContext),
    .init           = dnxhd_decode_init,
    .close          = dnxhd_decode_close,
    FF_CODEC_DECODE_CB(dnxhd_decode_frame),
    .p.capabilities = AV_CODEC_CAP_DR1 | AV_CODEC_CAP_FRAME_THREADS |
                      AV_CODEC_CAP_SLICE_THREADS,
    .caps_internal  = FF_CODEC_CAP_SKIP_FRAME_FILL_PARAM,
    .p.profiles     = NULL_IF_CONFIG_SMALL(ff_dnxhd_profiles),
};
