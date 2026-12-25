/*
 * Ut Video encoder
 * Copyright (c) 2012 Jan Ekström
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

/**
 * @file
 * Ut Video encoder
 */

#include "libavutil/avassert.h"
#include "libavutil/imgutils.h"
#include "libavutil/intreadwrite.h"
#include "libavutil/mem.h"
#include "libavutil/opt.h"

#include "avcodec.h"
#include "codec_internal.h"
#include "encode.h"
#include "bswapdsp.h"
#include "bytestream.h"
#include "lossless_videoencdsp.h"
#include "put_bits.h"
#include "utvideo.h"
#include "huffman.h"

typedef struct UtvideoContext {
    const AVClass *class;
    BswapDSPContext bdsp;
    LLVidEncDSPContext llvidencdsp;

    uint32_t frame_info_size, flags;
    int      planes;
    int      slices;
    int      compression;
    int      frame_pred;

    ptrdiff_t slice_stride;
    uint8_t  *slice_bits, *slice_buffer[4];
    int       slice_bits_size;
} UtvideoContext;

typedef struct HuffEntry {
    uint16_t sym;
    uint8_t  len;
    uint32_t code;
} HuffEntry;

/* Compare huffman tree nodes */
static int ut_huff_cmp_len(const void *a, const void *b)
{
    const HuffEntry *aa = a, *bb = b;
    return (aa->len - bb->len)*256 + aa->sym - bb->sym;
}

/* Compare huffentry symbols */
static int huff_cmp_sym(const void *a, const void *b)
{
    const HuffEntry *aa = a, *bb = b;
    return aa->sym - bb->sym;
}

static av_cold int utvideo_encode_close(AVCodecContext *avctx)
{
    UtvideoContext *c = avctx->priv_data;
    int i;

    av_freep(&c->slice_bits);
    for (i = 0; i < 4; i++)
        av_freep(&c->slice_buffer[i]);

    return 0;
}

static av_cold int utvideo_encode_init(AVCodecContext *avctx)
{
    UtvideoContext *c = avctx->priv_data;
    int i, subsampled_height;
    uint32_t original_format;

    c->frame_info_size = 4;
    c->slice_stride    = FFALIGN(avctx->width, 32);

    switch (avctx->pix_fmt) {
    case AV_PIX_FMT_GBRP:
        c->planes        = 3;
        avctx->codec_tag = MKTAG('U', 'L', 'R', 'G');
        original_format  = UTVIDEO_RGB;
        break;
    case AV_PIX_FMT_GBRAP:
        c->planes        = 4;
        avctx->codec_tag = MKTAG('U', 'L', 'R', 'A');
        original_format  = UTVIDEO_RGBA;
        avctx->bits_per_coded_sample = 32;
        break;
    case AV_PIX_FMT_YUV420P:
        if (avctx->width & 1 || avctx->height & 1) {
            av_log(avctx, AV_LOG_ERROR,
                   "4:2:0 video requires even width and height.\n");
            return AVERROR_INVALIDDATA;
        }
        c->planes        = 3;
        if (avctx->colorspace == AVCOL_SPC_BT709)
            avctx->codec_tag = MKTAG('U', 'L', 'H', '0');
        else
            avctx->codec_tag = MKTAG('U', 'L', 'Y', '0');
        original_format  = UTVIDEO_420;
        break;
    case AV_PIX_FMT_YUV422P:
        if (avctx->width & 1) {
            av_log(avctx, AV_LOG_ERROR,
                   "4:2:2 video requires even width.\n");
            return AVERROR_INVALIDDATA;
        }
        c->planes        = 3;
        if (avctx->colorspace == AVCOL_SPC_BT709)
            avctx->codec_tag = MKTAG('U', 'L', 'H', '2');
        else
            avctx->codec_tag = MKTAG('U', 'L', 'Y', '2');
        original_format  = UTVIDEO_422;
        break;
    case AV_PIX_FMT_YUV444P:
        c->planes        = 3;
        if (avctx->colorspace == AVCOL_SPC_BT709)
            avctx->codec_tag = MKTAG('U', 'L', 'H', '4');
        else
            avctx->codec_tag = MKTAG('U', 'L', 'Y', '4');
        original_format  = UTVIDEO_444;
        break;
    default:
        av_unreachable("Already checked via CODEC_PIXFMTS");
    }

    ff_bswapdsp_init(&c->bdsp);
    ff_llvidencdsp_init(&c->llvidencdsp);

    if (c->frame_pred == PRED_GRADIENT) {
        av_log(avctx, AV_LOG_ERROR, "Gradient prediction is not supported.\n");
        return AVERROR_PATCHWELCOME;
    }

    /*
     * Check the asked slice count for obviously invalid
     * values (> 256 or negative).
     */
    if (avctx->slices > 256 || avctx->slices < 0) {
        av_log(avctx, AV_LOG_ERROR,
               "Slice count %d is not supported in Ut Video (theoretical range is 0-256).\n",
               avctx->slices);
        return AVERROR(EINVAL);
    }

    /* Check that the slice count is not larger than the subsampled height */
    subsampled_height = avctx->height >> av_pix_fmt_desc_get(avctx->pix_fmt)->log2_chroma_h;
    if (avctx->slices > subsampled_height) {
        av_log(avctx, AV_LOG_ERROR,
               "Slice count %d is larger than the subsampling-applied height %d.\n",
               avctx->slices, subsampled_height);
        return AVERROR(EINVAL);
    }

    /* extradata size is 4 * 32 bits */
    avctx->extradata_size = 16;

    avctx->extradata = av_mallocz(avctx->extradata_size +
                                  AV_INPUT_BUFFER_PADDING_SIZE);

    if (!avctx->extradata) {
        av_log(avctx, AV_LOG_ERROR, "Could not allocate extradata.\n");
        return AVERROR(ENOMEM);
    }

    for (i = 0; i < c->planes; i++) {
        size_t extra = (i == 0) ? 256 * 64 : 0;
        c->slice_buffer[i] = av_malloc((size_t)c->slice_stride * (avctx->height + 2) +
                                       extra + AV_INPUT_BUFFER_PADDING_SIZE);
        if (!c->slice_buffer[i]) {
            av_log(avctx, AV_LOG_ERROR, "Cannot allocate temporary buffer 1.\n");
            return AVERROR(ENOMEM);
        }
    }

    /*
     * Set the version of the encoder.
     * Last byte is "implementation ID", which is
     * obtained from the creator of the format.
     * Libavcodec has been assigned with the ID 0xF0.
     */
    AV_WB32(avctx->extradata, MKTAG(1, 0, 0, 0xF0));

    /*
     * Set the "original format"
     * Not used for anything during decoding.
     */
    AV_WL32(avctx->extradata + 4, original_format);

    /* Write 4 as the 'frame info size' */
    AV_WL32(avctx->extradata + 8, c->frame_info_size);

    /*
     * Set how many slices are going to be used.
     * By default uses multiple slices depending on the subsampled height.
     * This enables multithreading in the official decoder.
     */
    if (!avctx->slices) {
        c->slices = subsampled_height / 120;

        if (!c->slices)
            c->slices = 1;
        else if (c->slices > 256)
            c->slices = 256;
    } else {
        c->slices = avctx->slices;
    }

    /* Set compression mode */
    c->compression = COMP_HUFF;

    /*
     * Set the encoding flags:
     * - Slice count minus 1
     * - Interlaced encoding mode flag, set to zero for now.
     * - Compression mode (none/huff)
     * And write the flags.
     */
    c->flags  = (c->slices - 1U) << 24;
    c->flags |= 0 << 11; // bit field to signal interlaced encoding mode
    c->flags |= c->compression;

    AV_WL32(avctx->extradata + 12, c->flags);

    return 0;
}

static void mangle_rgb_planes(uint8_t *dst[4], ptrdiff_t dst_stride,
                              uint8_t *const src[4], int planes, const int stride[4],
                              int width, int height)
{
    ptrdiff_t off = 0;
    const uint8_t *sg = src[0];
    const uint8_t *sb = src[1];
    const uint8_t *sr = src[2];

    (void)planes;
    for (int j = 0; j < height; j++) {
        uint8_t *restrict d1 = dst[1] + off;
        uint8_t *restrict d2 = dst[2] + off;
        const uint8_t *restrict g_row = sg;
        const uint8_t *restrict b_row = sb;
        const uint8_t *restrict r_row = sr;

        for (int i = 0; i < width; i++) {
            uint8_t g80 = g_row[i] ^ 0x80;
            d1[i] = b_row[i] - g80;
            d2[i] = r_row[i] - g80;
        }
        off += dst_stride;
        sg += stride[0];
        sb += stride[1];
        sr += stride[2];
    }
}

#undef A
#undef B

/* Write data to a plane with median prediction */
static void median_predict(UtvideoContext *c, const uint8_t *src, uint8_t *dst,
                           ptrdiff_t stride, int width, int height)
{
    int i, j;
    int A, B;
    uint8_t prev;

    /* First line uses left neighbour prediction */
    prev = 0x80; /* Set the initial value */
    for (i = 0; i < width; i++) {
        *dst++ = src[i] - prev;
        prev   = src[i];
    }

    if (height == 1)
        return;

    src += stride;

    /*
     * Second line uses top prediction for the first sample,
     * and median for the rest.
     */
    A = B = 0;

    /* Rest of the coded part uses median prediction */
    for (j = 1; j < height; j++) {
        c->llvidencdsp.sub_median_pred(dst, src - stride, src, width, &A, &B);
        dst += width;
        src += stride;
    }
}

typedef struct UtHuffLut {
    uint32_t code;
    uint32_t len;
} UtHuffLut;

typedef struct UtSliceJob {
    const uint8_t *src;
    uint8_t *dst;
    ptrdiff_t stride;
    int width;
    int sstart[256];
    int send[256];
    size_t dst_offset[256];
    uint32_t (*slice_counts)[256];
    uint8_t *plane_out;
    uint32_t slice_offset[256];
    uint32_t slice_bytes[256];
    UtHuffLut lut[256];
    int max_len;
} UtSliceJob;

/* 4-way split histogram to eliminate store-to-load forwarding stalls */
static void count_usage_slice(const uint8_t *src, size_t n, uint32_t counts[256])
{
    uint32_t c0[256] = { 0 }, c1[256] = { 0 };
    uint32_t c2[256] = { 0 }, c3[256] = { 0 };
    size_t i = 0;

    for (; i + 4 <= n; i += 4) {
        uint32_t v = AV_RN32(src + i);
        c0[v & 0xFF]++;
        c1[(v >> 8) & 0xFF]++;
        c2[(v >> 16) & 0xFF]++;
        c3[v >> 24]++;
    }
    for (; i < n; i++)
        c0[src[i]]++;

    for (int s = 0; s < 256; s++)
        counts[s] = c0[s] + c1[s] + c2[s] + c3[s];
}

/* Calculate the actual huffman codes from the code lengths */
static void calculate_codes(HuffEntry *he)
{
    int last, i;
    uint32_t code;

    qsort(he, 256, sizeof(*he), ut_huff_cmp_len);

    last = 255;
    while (he[last].len == 255 && last)
        last--;

    code = 0;
    for (i = last; i >= 0; i--) {
        he[i].code  = code >> (32 - he[i].len);
        code       += 0x80000000u >> (he[i].len - 1);
    }

    qsort(he, 256, sizeof(*he), huff_cmp_sym);
}

/* Write huffman bit codes directly as little-endian 32-bit words (64-bit flush, zero bswap!) */
static size_t write_huff_codes_le32(const uint8_t *src, uint8_t *dst,
                                    size_t n, const UtHuffLut lut[256],
                                    int max_len)
{
    uint8_t *out = dst;
    uint64_t bit_buf = 0;
    int bit_left = 64;
    size_t i = 0;

    if (max_len <= 16) {
        /* Pair two symbols in parallel off the bit_buf critical path (l0 + l1 <= 32) */
        for (; i + 1 < n; i += 2) {
            uint32_t c0  = lut[src[i]].code;
            int      l0  = (int)lut[src[i]].len;
            uint32_t c1  = lut[src[i + 1]].code;
            int      l1  = (int)lut[src[i + 1]].len;
            uint32_t c01 = (c0 << l1) | c1;
            int      l01 = l0 + l1;
            if (l01 < bit_left) {
                bit_buf   = (bit_buf << l01) | c01;
                bit_left -= l01;
            } else {
                uint64_t full = (bit_buf << bit_left) | (c01 >> (l01 - bit_left));
                AV_WL32(out,     (uint32_t)(full >> 32));
                AV_WL32(out + 4, (uint32_t)full);
                out      += 8;
                bit_left += 64 - l01;
                bit_buf   = c01;
            }
        }
    }
    for (; i < n; i++) {
        uint32_t code = lut[src[i]].code;
        int len       = (int)lut[src[i]].len;
        if (len < bit_left) {
            bit_buf   = (bit_buf << len) | code;
            bit_left -= len;
        } else {
            uint64_t full = (bit_buf << bit_left) | (code >> (len - bit_left));
            AV_WL32(out,     (uint32_t)(full >> 32));
            AV_WL32(out + 4, (uint32_t)full);
            out      += 8;
            bit_left += 64 - len;
            bit_buf   = code;
        }
    }
    if (bit_left < 64) {
        int valid = 64 - bit_left;
        if (valid > 32) {
            AV_WL32(out,     (uint32_t)(bit_buf >> (valid - 32)));
            AV_WL32(out + 4, (uint32_t)(bit_buf << bit_left));
            out += 8;
        } else {
            AV_WL32(out, (uint32_t)(bit_buf << (32 - valid)));
            out += 4;
        }
    }
    return (size_t)(out - dst);
}

static int utvideo_pred_count_slice(AVCodecContext *avctx, void *arg,
                                    int jobnr, int threadnr)
{
    UtvideoContext *c = avctx->priv_data;
    UtSliceJob *job = arg;
    const int sstart = job->sstart[jobnr];
    const int send   = job->send[jobnr];
    const int sh     = send - sstart;
    const int width  = job->width;
    const uint8_t *src = job->src + (ptrdiff_t)sstart * job->stride;
    uint8_t *dst       = job->dst + job->dst_offset[jobnr];

    switch (c->frame_pred) {
    case PRED_NONE:
        av_image_copy_plane(dst, width, src, job->stride, width, sh);
        break;
    case PRED_LEFT:
        c->llvidencdsp.sub_left_predict(dst, src, job->stride, width, sh);
        break;
    case PRED_MEDIAN:
        median_predict(c, src, dst, job->stride, width, sh);
        break;
    default:
        return AVERROR_OPTION_NOT_FOUND;
    }

    count_usage_slice(dst, (size_t)width * sh, job->slice_counts[jobnr]);
    return 0;
}

static int utvideo_huff_slice(AVCodecContext *avctx, void *arg,
                              int jobnr, int threadnr)
{
    const UtSliceJob *job = arg;
    const int sstart = job->sstart[jobnr];
    const int send   = job->send[jobnr];
    const size_t n   = (size_t)job->width * (send - sstart);
    size_t written;

    written = write_huff_codes_le32(job->dst + job->dst_offset[jobnr],
                                    job->plane_out + job->slice_offset[jobnr],
                                    n, job->lut, job->max_len);
    av_assert2(written == job->slice_bytes[jobnr]);
    (void)written;
    return 0;
}

static int encode_plane(AVCodecContext *avctx, const uint8_t *src,
                        uint8_t *dst, ptrdiff_t stride, int plane_no,
                        int width, int height, PutByteContext *pb)
{
    UtvideoContext *c        = avctx->priv_data;
    uint8_t  lengths[256];
    uint64_t counts[256]     = { 0 };
    uint32_t (*slice_counts)[256] = NULL;
    HuffEntry he[256];
    UtSliceJob job;

    uint32_t offset = 0;
    const int cmask = ~(!plane_no && avctx->pix_fmt == AV_PIX_FMT_YUV420P);
    const int use_mt = (avctx->active_thread_type & FF_THREAD_SLICE) &&
                       avctx->thread_count > 1 && c->slices > 1;
    int      i, send = 0;
    int      symbol;
    int      ret;

    if (c->frame_pred != PRED_NONE && c->frame_pred != PRED_LEFT &&
        c->frame_pred != PRED_MEDIAN) {
        av_log(avctx, AV_LOG_ERROR, "Unknown prediction mode: %d\n",
               c->frame_pred);
        return AVERROR_OPTION_NOT_FOUND;
    }

    slice_counts = av_malloc_array(c->slices, sizeof(*slice_counts));
    if (!slice_counts)
        return AVERROR(ENOMEM);

    job.src          = src;
    job.dst          = dst;
    job.stride       = stride;
    job.width        = width;
    job.slice_counts = slice_counts;
    size_t dst_off = 0;
    for (i = 0; i < c->slices; i++) {
        job.sstart[i]     = send;
        send              = height * (i + 1) / c->slices & cmask;
        job.send[i]       = send;
        job.dst_offset[i] = dst_off;
        dst_off          += FFALIGN((size_t)(send - job.sstart[i]) * width + 32, 32);
    }

    /* Stage 1: Prediction + L2-hot per-slice histogram (parallel when slice-MT) */
    if (use_mt) {
        avctx->execute2(avctx, utvideo_pred_count_slice, &job, NULL, c->slices);
    } else {
        for (i = 0; i < c->slices; i++)
            utvideo_pred_count_slice(avctx, &job, i, 0);
    }

    for (i = 0; i < c->slices; i++) {
        for (int s = 0; s < 256; s++)
            counts[s] += slice_counts[i][s];
    }

    /* Check for a special case where only one symbol was used */
    for (symbol = 0; symbol < 256; symbol++) {
        if (counts[symbol]) {
            if (counts[symbol] == width * (int64_t)height) {
                for (i = 0; i < 256; i++)
                    bytestream2_put_byte(pb, i == symbol ? 0 : 0xFF);
                for (i = 0; i < c->slices; i++)
                    bytestream2_put_le32(pb, 0);
                av_free(slice_counts);
                return 0;
            }
            break;
        }
    }

    /* Calculate huffman lengths */
    if ((ret = ff_huff_gen_len_table(lengths, counts, 256, 1)) < 0) {
        av_free(slice_counts);
        return ret;
    }

    /* Write huffman code lengths (256 bytes) */
    for (i = 0; i < 256; i++) {
        bytestream2_put_byte(pb, lengths[i]);
        he[i].len = lengths[i];
        he[i].sym = i;
    }

    /* Calculate the huffman codes themselves + compact LUT */
    calculate_codes(he);
    job.max_len = 0;
    for (i = 0; i < 256; i++) {
        job.lut[i].code = he[i].code;
        job.lut[i].len  = he[i].len;
        if (he[i].len != 255 && he[i].len > job.max_len)
            job.max_len = he[i].len;
    }

    /* Precompute exact per-slice byte offsets from slice histograms & code lengths */
    for (i = 0; i < c->slices; i++) {
        uint64_t sbits = 0;
        for (int s = 0; s < 256; s++) {
            if (slice_counts[i][s])
                sbits += (uint64_t)slice_counts[i][s] * lengths[s];
        }
        job.slice_offset[i] = offset;
        job.slice_bytes[i]  = (uint32_t)(((sbits + 31) >> 5) * 4);
        offset             += job.slice_bytes[i];
        bytestream2_put_le32(pb, offset);
    }
    av_free(slice_counts);

    if (bytestream2_get_bytes_left_p(pb) < offset)
        return AVERROR_BUFFER_TOO_SMALL;

    /* Stage 2: Write LE32 Huffman codes directly into packet buffer (zero bswap/copy!) */
    job.plane_out = pb->buffer;
    if (use_mt) {
        avctx->execute2(avctx, utvideo_huff_slice, &job, NULL, c->slices);
    } else {
        for (i = 0; i < c->slices; i++)
            utvideo_huff_slice(avctx, &job, i, 0);
    }
    bytestream2_skip_p(pb, offset);

    return 0;
}

static int utvideo_encode_frame(AVCodecContext *avctx, AVPacket *pkt,
                                const AVFrame *pic, int *got_packet)
{
    UtvideoContext *c = avctx->priv_data;
    PutByteContext pb;

    uint32_t frame_info;

    uint8_t *dst;

    int width = avctx->width, height = avctx->height;
    int i, ret = 0;

    /* Allocate a new packet if needed, and set it to the pointer dst */
    ret = ff_alloc_packet(avctx, pkt, (256 + 8 * c->slices + (int64_t)width * height)
                                      * c->planes + 4);

    if (ret < 0)
        return ret;

    dst = pkt->data;

    bytestream2_init_writer(&pb, dst, pkt->size);

    /* In case of RGB, mangle the planes to Ut Video's format */
    if (avctx->pix_fmt == AV_PIX_FMT_GBRAP || avctx->pix_fmt == AV_PIX_FMT_GBRP)
        mangle_rgb_planes(c->slice_buffer, c->slice_stride, pic->data,
                          c->planes, pic->linesize, width, height);

    /* Deal with the planes */
    switch (avctx->pix_fmt) {
    case AV_PIX_FMT_GBRP:
    case AV_PIX_FMT_GBRAP:
        for (i = 0; i < c->planes; i++) {
            const uint8_t *psrc = (i == 1 || i == 2) ? c->slice_buffer[i] : pic->data[i];
            ptrdiff_t pstride   = (i == 1 || i == 2) ? c->slice_stride    : pic->linesize[i];
            ret = encode_plane(avctx, psrc, c->slice_buffer[0], pstride, i,
                               width, height, &pb);

            if (ret) {
                av_log(avctx, AV_LOG_ERROR, "Error encoding plane %d.\n", i);
                return ret;
            }
        }
        break;
    case AV_PIX_FMT_YUV444P:
        for (i = 0; i < c->planes; i++) {
            ret = encode_plane(avctx, pic->data[i], c->slice_buffer[0],
                               pic->linesize[i], i, width, height, &pb);

            if (ret) {
                av_log(avctx, AV_LOG_ERROR, "Error encoding plane %d.\n", i);
                return ret;
            }
        }
        break;
    case AV_PIX_FMT_YUV422P:
        for (i = 0; i < c->planes; i++) {
            ret = encode_plane(avctx, pic->data[i], c->slice_buffer[0],
                               pic->linesize[i], i, width >> !!i, height, &pb);

            if (ret) {
                av_log(avctx, AV_LOG_ERROR, "Error encoding plane %d.\n", i);
                return ret;
            }
        }
        break;
    case AV_PIX_FMT_YUV420P:
        for (i = 0; i < c->planes; i++) {
            ret = encode_plane(avctx, pic->data[i], c->slice_buffer[0],
                               pic->linesize[i], i, width >> !!i, height >> !!i,
                               &pb);

            if (ret) {
                av_log(avctx, AV_LOG_ERROR, "Error encoding plane %d.\n", i);
                return ret;
            }
        }
        break;
    default:
        av_log(avctx, AV_LOG_ERROR, "Unknown pixel format: %d\n",
               avctx->pix_fmt);
        return AVERROR_INVALIDDATA;
    }

    /*
     * Write frame information (LE 32-bit unsigned)
     * into the output packet.
     * Contains the prediction method.
     */
    frame_info = c->frame_pred << 8;
    bytestream2_put_le32(&pb, frame_info);

    pkt->size   = bytestream2_tell_p(&pb);

    /* Packet should be done */
    *got_packet = 1;

    return 0;
}

#define OFFSET(x) offsetof(UtvideoContext, x)
#define VE AV_OPT_FLAG_VIDEO_PARAM | AV_OPT_FLAG_ENCODING_PARAM
static const AVOption options[] = {
{ "pred", "Prediction method", OFFSET(frame_pred), AV_OPT_TYPE_INT, { .i64 = PRED_LEFT }, PRED_NONE, PRED_MEDIAN, VE, .unit = "pred" },
    { "none",     NULL, 0, AV_OPT_TYPE_CONST, { .i64 = PRED_NONE }, INT_MIN, INT_MAX, VE, .unit = "pred" },
    { "left",     NULL, 0, AV_OPT_TYPE_CONST, { .i64 = PRED_LEFT }, INT_MIN, INT_MAX, VE, .unit = "pred" },
    { "median",   NULL, 0, AV_OPT_TYPE_CONST, { .i64 = PRED_MEDIAN }, INT_MIN, INT_MAX, VE, .unit = "pred" },

    { NULL},
};

static const AVClass utvideo_class = {
    .class_name = "utvideo",
    .item_name  = av_default_item_name,
    .option     = options,
    .version    = LIBAVUTIL_VERSION_INT,
};

const FFCodec ff_utvideo_encoder = {
    .p.name         = "utvideo",
    CODEC_LONG_NAME("Ut Video"),
    .p.type         = AVMEDIA_TYPE_VIDEO,
    .p.id           = AV_CODEC_ID_UTVIDEO,
    .p.capabilities = AV_CODEC_CAP_DR1 | AV_CODEC_CAP_FRAME_THREADS |
                      AV_CODEC_CAP_SLICE_THREADS |
                      AV_CODEC_CAP_ENCODER_REORDERED_OPAQUE,
    .priv_data_size = sizeof(UtvideoContext),
    .p.priv_class   = &utvideo_class,
    .init           = utvideo_encode_init,
    FF_CODEC_ENCODE_CB(utvideo_encode_frame),
    .close          = utvideo_encode_close,
    CODEC_PIXFMTS(AV_PIX_FMT_GBRP, AV_PIX_FMT_GBRAP,
                  AV_PIX_FMT_YUV422P, AV_PIX_FMT_YUV420P, AV_PIX_FMT_YUV444P),
    .color_ranges   = AVCOL_RANGE_MPEG,
    .caps_internal  = FF_CODEC_CAP_INIT_CLEANUP,
};
