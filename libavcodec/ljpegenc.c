/*
 * lossless JPEG encoder
 * Copyright (c) 2000, 2001 Fabrice Bellard
 * Copyright (c) 2003 Alex Beregszaszi
 * Copyright (c) 2003-2004 Michael Niedermayer
 *
 * Support for external huffman table, various fixes (AVID workaround),
 * aspecting, new decode_frame mechanism and apple mjpeg-b support
 *                                  by Alex Beregszaszi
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
 * lossless JPEG encoder.
 */

#include "libavutil/frame.h"
#include "libavutil/mem.h"
#include "libavutil/opt.h"

#include "avcodec.h"
#include "codec_internal.h"
#include "encode.h"
#include "jpegtables.h"
#include "mjpegdsp.h"
#include "mjpegenc_common.h"
#include "mjpeg.h"

typedef struct LJpegEncContext {
    AVClass *class;

    int vsample[4];
    int hsample[4];

    uint16_t huff_code_dc_luminance[12];
    uint16_t huff_code_dc_chrominance[12];
    uint8_t  huff_size_dc_luminance[12];
    uint8_t  huff_size_dc_chrominance[12];

    uint32_t vlc_lut_lum[512];
    uint32_t vlc_lut_chr[512];

    uint16_t (*scratch)[4];
    uint16_t (*scratch2)[4];
    uint16_t *diff_buf;
    int pred;

    MJpegDSPContext dsp;
} LJpegEncContext;

static void build_ljpeg_vlc_lut(uint32_t lut[512],
                                const uint8_t huff_size[12],
                                const uint16_t huff_code[12])
{
    for (int diff = -256; diff <= 255; diff++) {
        int val = diff;
        if (val == 0) {
            lut[diff + 256] = ((uint32_t)huff_code[0] << 8) | huff_size[0];
        } else {
            int mant = val;
            if (val < 0) {
                val = -val;
                mant--;
            }
            int nbits = av_log2_16bit(val) + 1;
            uint32_t bits = ((uint32_t)huff_code[nbits] << nbits) |
                            av_zero_extend(mant, nbits);
            uint32_t len  = huff_size[nbits] + nbits;
            lut[diff + 256] = (bits << 8) | len;
        }
    }
}

#if BUF_BITS == 64
#define LJPEG_WB_BITBUF(p, v) AV_WB64((p), (v))
#else
#define LJPEG_WB_BITBUF(p, v) AV_WB32((p), (v))
#endif

#define LJPEG_PUT_VLC(bit_buf, bit_left, buf_ptr, entry) do {               \
    int      _nb  = (entry) & 0xFF;                                         \
    BitBuf   _val = (entry) >> 8;                                           \
    if (_nb < (bit_left)) {                                                 \
        (bit_buf)   = ((bit_buf) << _nb) | _val;                            \
        (bit_left) -= _nb;                                                  \
    } else {                                                                \
        (bit_buf)   = ((bit_buf) << (bit_left)) | (_val >> (_nb - (bit_left))); \
        LJPEG_WB_BITBUF((buf_ptr), (bit_buf));                              \
        (buf_ptr)  += sizeof(BitBuf);                                       \
        (bit_left) += BUF_BITS - _nb;                                       \
        (bit_buf)   = _val;                                                 \
    }                                                                       \
} while (0)

static int ljpeg_encode_bgr(AVCodecContext *avctx, PutBitContext *pb,
                            const AVFrame *frame)
{
    LJpegEncContext *s      = avctx->priv_data;
    const int width         = frame->width;
    const int height        = frame->height;
    const int linesize      = frame->linesize[0];
    const uint32_t *lut_lum = s->vlc_lut_lum;
    const uint32_t *lut_chr = s->vlc_lut_chr;
    uint16_t (*prev)[4]     = s->scratch;
    uint16_t (*cur)[4]      = s->scratch2;
    uint16_t *diff_buf      = s->diff_buf;
    const int has_alpha     = (avctx->pix_fmt == AV_PIX_FMT_BGRA);
    void (*pred_fn)(uint16_t *, uint16_t (*)[4], const uint16_t (*)[4],
                    const uint8_t *, int, int);

    if (avctx->pix_fmt == AV_PIX_FMT_BGR24)
        pred_fn = s->dsp.ljpeg_pred_bgr24;
    else if (has_alpha)
        pred_fn = s->dsp.ljpeg_pred_bgra;
    else
        pred_fn = s->dsp.ljpeg_pred_bgr0;

    for (int i = 0; i < 4; i++)
        prev[0][i] = 1 << (9 - 1);

    for (int y = 0; y < height; y++) {
        const int modified_predictor = y ? s->pred : 1;
        const uint8_t *ptr = frame->data[0] + (ptrdiff_t)linesize * y;

        if (put_bytes_left(pb, 0) < width * 4 * 4) {
            av_log(avctx, AV_LOG_ERROR, "encoded frame too large\n");
            return -1;
        }

        pred_fn(diff_buf, cur, prev, ptr, width, modified_predictor);

        {
            BitBuf   bit_buf  = pb->bit_buf;
            int      bit_left = pb->bit_left;
            uint8_t *buf_ptr  = pb->buf_ptr;
            const uint16_t *dp = diff_buf;

            if (has_alpha) {
                for (int x = 0; x < width; x++, dp += 4) {
                    uint32_t e0 = lut_lum[dp[0]];
                    uint32_t e1 = lut_chr[dp[1]];
                    uint32_t e2 = lut_chr[dp[2]];
                    uint32_t e3 = lut_lum[dp[3]];
                    LJPEG_PUT_VLC(bit_buf, bit_left, buf_ptr, e0);
                    LJPEG_PUT_VLC(bit_buf, bit_left, buf_ptr, e1);
                    LJPEG_PUT_VLC(bit_buf, bit_left, buf_ptr, e2);
                    LJPEG_PUT_VLC(bit_buf, bit_left, buf_ptr, e3);
                }
            } else {
                for (int x = 0; x < width; x++, dp += 3) {
                    uint32_t e0 = lut_lum[dp[0]];
                    uint32_t e1 = lut_chr[dp[1]];
                    uint32_t e2 = lut_chr[dp[2]];
                    LJPEG_PUT_VLC(bit_buf, bit_left, buf_ptr, e0);
                    LJPEG_PUT_VLC(bit_buf, bit_left, buf_ptr, e1);
                    LJPEG_PUT_VLC(bit_buf, bit_left, buf_ptr, e2);
                }
            }
            pb->bit_buf  = bit_buf;
            pb->bit_left = bit_left;
            pb->buf_ptr  = buf_ptr;
        }

        {
            uint16_t (*tmp)[4] = prev;
            prev = cur;
            cur  = tmp;
        }
    }

    return 0;
}

static int ljpeg_encode_yuv(AVCodecContext *avctx, PutBitContext *pb,
                            const AVFrame *frame)
{
    LJpegEncContext *s      = avctx->priv_data;
    const int mb_width      = (avctx->width  + s->hsample[0] - 1) / s->hsample[0];
    const int mb_height     = (avctx->height + s->vsample[0] - 1) / s->vsample[0];
    const uint32_t *lut_lum = s->vlc_lut_lum;
    const uint32_t *lut_chr = s->vlc_lut_chr;
    const int h0 = s->hsample[0], v0 = s->vsample[0];
    const int h1 = s->hsample[1], v1 = s->vsample[1];
    const int h2 = s->hsample[2], v2 = s->vsample[2];
    const int w0 = mb_width * h0;
    const int w1 = mb_width * h1;
    const int w2 = mb_width * h2;
    uint16_t *dy0 = s->diff_buf;
    uint16_t *dy1 = dy0 + w0;
    uint16_t *du0 = dy1 + w0;
    uint16_t *du1 = du0 + w1;
    uint16_t *dv0 = du1 + w1;
    uint16_t *dv1 = dv0 + w2;

    for (int mb_y = 0; mb_y < mb_height; mb_y++) {
        if (put_bytes_left(pb, 0) <
            mb_width * 4 * 3 * h0 * v0) {
            av_log(avctx, AV_LOG_ERROR, "encoded frame too large\n");
            return -1;
        }

        const ptrdiff_t ls0 = frame->linesize[0];
        const ptrdiff_t ls1 = frame->linesize[1];
        const ptrdiff_t ls2 = frame->linesize[2];
        const uint8_t *y0p = frame->data[0] + ls0 * (v0 * mb_y);
        const uint8_t *u0p = frame->data[1] + ls1 * (v1 * mb_y);
        const uint8_t *v0p = frame->data[2] + ls2 * (v2 * mb_y);

        s->dsp.ljpeg_pred_yuv(dy0, y0p, mb_y ? y0p - ls0 : NULL, w0, s->pred);
        if (v0 == 2)
            s->dsp.ljpeg_pred_yuv(dy1, y0p + ls0, y0p, w0, s->pred);

        s->dsp.ljpeg_pred_yuv(du0, u0p, mb_y ? u0p - ls1 : NULL, w1, s->pred);
        if (v1 == 2)
            s->dsp.ljpeg_pred_yuv(du1, u0p + ls1, u0p, w1, s->pred);

        s->dsp.ljpeg_pred_yuv(dv0, v0p, mb_y ? v0p - ls2 : NULL, w2, s->pred);
        if (v2 == 2)
            s->dsp.ljpeg_pred_yuv(dv1, v0p + ls2, v0p, w2, s->pred);

        BitBuf   bit_buf  = pb->bit_buf;
        int      bit_left = pb->bit_left;
        uint8_t *buf_ptr  = pb->buf_ptr;

        if (h0 == 2 && v0 == 2 && h1 == 1 && v1 == 1 && h2 == 1 && v2 == 1) {
            for (int mb_x = 0; mb_x < mb_width; mb_x++) {
                uint32_t e0 = lut_lum[dy0[2 * mb_x + 0]];
                uint32_t e1 = lut_lum[dy0[2 * mb_x + 1]];
                uint32_t e2 = lut_lum[dy1[2 * mb_x + 0]];
                uint32_t e3 = lut_lum[dy1[2 * mb_x + 1]];
                uint32_t e4 = lut_chr[du0[mb_x]];
                uint32_t e5 = lut_chr[dv0[mb_x]];
                LJPEG_PUT_VLC(bit_buf, bit_left, buf_ptr, e0);
                LJPEG_PUT_VLC(bit_buf, bit_left, buf_ptr, e1);
                LJPEG_PUT_VLC(bit_buf, bit_left, buf_ptr, e2);
                LJPEG_PUT_VLC(bit_buf, bit_left, buf_ptr, e3);
                LJPEG_PUT_VLC(bit_buf, bit_left, buf_ptr, e4);
                LJPEG_PUT_VLC(bit_buf, bit_left, buf_ptr, e5);
            }
        } else if (h0 == 2 && v0 == 2 && h1 == 1 && v1 == 2 && h2 == 1 && v2 == 2) {
            for (int mb_x = 0; mb_x < mb_width; mb_x++) {
                uint32_t e0 = lut_lum[dy0[2 * mb_x + 0]];
                uint32_t e1 = lut_lum[dy0[2 * mb_x + 1]];
                uint32_t e2 = lut_lum[dy1[2 * mb_x + 0]];
                uint32_t e3 = lut_lum[dy1[2 * mb_x + 1]];
                uint32_t e4 = lut_chr[du0[mb_x]];
                uint32_t e5 = lut_chr[du1[mb_x]];
                uint32_t e6 = lut_chr[dv0[mb_x]];
                uint32_t e7 = lut_chr[dv1[mb_x]];
                LJPEG_PUT_VLC(bit_buf, bit_left, buf_ptr, e0);
                LJPEG_PUT_VLC(bit_buf, bit_left, buf_ptr, e1);
                LJPEG_PUT_VLC(bit_buf, bit_left, buf_ptr, e2);
                LJPEG_PUT_VLC(bit_buf, bit_left, buf_ptr, e3);
                LJPEG_PUT_VLC(bit_buf, bit_left, buf_ptr, e4);
                LJPEG_PUT_VLC(bit_buf, bit_left, buf_ptr, e5);
                LJPEG_PUT_VLC(bit_buf, bit_left, buf_ptr, e6);
                LJPEG_PUT_VLC(bit_buf, bit_left, buf_ptr, e7);
            }
        } else if (h0 == 1 && v0 == 2 && h1 == 1 && v1 == 2 && h2 == 1 && v2 == 2) {
            for (int mb_x = 0; mb_x < mb_width; mb_x++) {
                uint32_t e0 = lut_lum[dy0[mb_x]];
                uint32_t e1 = lut_lum[dy1[mb_x]];
                uint32_t e2 = lut_chr[du0[mb_x]];
                uint32_t e3 = lut_chr[du1[mb_x]];
                uint32_t e4 = lut_chr[dv0[mb_x]];
                uint32_t e5 = lut_chr[dv1[mb_x]];
                LJPEG_PUT_VLC(bit_buf, bit_left, buf_ptr, e0);
                LJPEG_PUT_VLC(bit_buf, bit_left, buf_ptr, e1);
                LJPEG_PUT_VLC(bit_buf, bit_left, buf_ptr, e2);
                LJPEG_PUT_VLC(bit_buf, bit_left, buf_ptr, e3);
                LJPEG_PUT_VLC(bit_buf, bit_left, buf_ptr, e4);
                LJPEG_PUT_VLC(bit_buf, bit_left, buf_ptr, e5);
            }
        } else {
            uint16_t *rows[3][2] = { { dy0, dy1 }, { du0, du1 }, { dv0, dv1 } };
            for (int mb_x = 0; mb_x < mb_width; mb_x++) {
                for (int i = 0; i < 3; i++) {
                    const uint32_t *lut = i ? lut_chr : lut_lum;
                    int h = s->hsample[i], v = s->vsample[i];
                    for (int y = 0; y < v; y++) {
                        for (int x = 0; x < h; x++) {
                            uint32_t e = lut[rows[i][y][h * mb_x + x]];
                            LJPEG_PUT_VLC(bit_buf, bit_left, buf_ptr, e);
                        }
                    }
                }
            }
        }

        pb->bit_buf  = bit_buf;
        pb->bit_left = bit_left;
        pb->buf_ptr  = buf_ptr;
    }

    return 0;
}

static int ljpeg_encode_frame(AVCodecContext *avctx, AVPacket *pkt,
                              const AVFrame *pict, int *got_packet)
{
    LJpegEncContext *s = avctx->priv_data;
    PutBitContext pb;
    const int width  = avctx->width;
    const int height = avctx->height;
    const int mb_width  = (width  + s->hsample[0] - 1) / s->hsample[0];
    const int mb_height = (height + s->vsample[0] - 1) / s->vsample[0];
    size_t max_pkt_size = FF_INPUT_BUFFER_MIN_SIZE;
    int ret, header_bits;

    if(    avctx->pix_fmt == AV_PIX_FMT_BGR0
        || avctx->pix_fmt == AV_PIX_FMT_BGR24)
        max_pkt_size += width * height * 3 * 4;
    else if(avctx->pix_fmt == AV_PIX_FMT_BGRA)
        max_pkt_size += width * height * 4 * 4;
    else {
        max_pkt_size += mb_width * mb_height * 3 * 4
                        * s->hsample[0] * s->vsample[0];
    }

    if ((ret = ff_mjpeg_add_icc_profile_size(avctx, pict, &max_pkt_size)) < 0)
        return ret;
    if ((ret = ff_alloc_packet(avctx, pkt, max_pkt_size)) < 0)
        return ret;

    init_put_bits(&pb, pkt->data, pkt->size);

    ff_mjpeg_encode_picture_header(avctx, &pb, pict, NULL, NULL,
                                   s->pred, NULL, NULL, 0);

    header_bits = put_bits_count(&pb);

    if(    avctx->pix_fmt == AV_PIX_FMT_BGR0
        || avctx->pix_fmt == AV_PIX_FMT_BGRA
        || avctx->pix_fmt == AV_PIX_FMT_BGR24)
        ret = ljpeg_encode_bgr(avctx, &pb, pict);
    else
        ret = ljpeg_encode_yuv(avctx, &pb, pict);
    if (ret < 0)
        return ret;

    ff_mjpeg_escape_FF(&pb, header_bits >> 3);
    ff_mjpeg_encode_picture_trailer(&pb, header_bits);

    flush_put_bits(&pb);
    pkt->size   = put_bytes_output(&pb);
    *got_packet = 1;

    return 0;
}

static av_cold int ljpeg_encode_close(AVCodecContext *avctx)
{
    LJpegEncContext *s = avctx->priv_data;

    av_freep(&s->scratch);
    av_freep(&s->scratch2);
    av_freep(&s->diff_buf);

    return 0;
}

static av_cold int ljpeg_encode_init(AVCodecContext *avctx)
{
    int ret = ff_mjpeg_encode_check_pix_fmt(avctx);
    LJpegEncContext *s = avctx->priv_data;
    int mb_width;
    size_t diff_elems;

    if (ret < 0)
        return ret;

    ff_mjpeg_init_hvsample(avctx, s->hsample, s->vsample);
    ff_mjpegdsp_init(&s->dsp);

    s->scratch  = av_malloc_array(avctx->width + 1, sizeof(*s->scratch));
    s->scratch2 = av_malloc_array(avctx->width + 1, sizeof(*s->scratch2));
    mb_width    = (avctx->width + s->hsample[0] - 1) / s->hsample[0];
    diff_elems  = FFMAX((size_t)avctx->width * 4,
                        (size_t)mb_width * (s->hsample[0] + s->hsample[1] + s->hsample[2]) * 2);
    s->diff_buf = av_malloc_array(diff_elems + 16, sizeof(*s->diff_buf));
    if (!s->scratch || !s->scratch2 || !s->diff_buf) {
        ljpeg_encode_close(avctx);
        return AVERROR(ENOMEM);
    }

    ff_mjpeg_build_huffman_codes(s->huff_size_dc_luminance,
                                 s->huff_code_dc_luminance,
                                 ff_mjpeg_bits_dc_luminance,
                                 ff_mjpeg_val_dc);
    ff_mjpeg_build_huffman_codes(s->huff_size_dc_chrominance,
                                 s->huff_code_dc_chrominance,
                                 ff_mjpeg_bits_dc_chrominance,
                                 ff_mjpeg_val_dc);
    build_ljpeg_vlc_lut(s->vlc_lut_lum, s->huff_size_dc_luminance, s->huff_code_dc_luminance);
    build_ljpeg_vlc_lut(s->vlc_lut_chr, s->huff_size_dc_chrominance, s->huff_code_dc_chrominance);

    return 0;
}

#define OFFSET(x) offsetof(LJpegEncContext, x)
#define VE AV_OPT_FLAG_VIDEO_PARAM | AV_OPT_FLAG_ENCODING_PARAM
static const AVOption options[] = {
{ "pred", "Prediction method", OFFSET(pred), AV_OPT_TYPE_INT, { .i64 = 1 }, 1, 3, VE, .unit = "pred" },
    { "left",   NULL, 0, AV_OPT_TYPE_CONST, { .i64 = 1 }, INT_MIN, INT_MAX, VE, .unit = "pred" },
    { "plane",  NULL, 0, AV_OPT_TYPE_CONST, { .i64 = 2 }, INT_MIN, INT_MAX, VE, .unit = "pred" },
    { "median", NULL, 0, AV_OPT_TYPE_CONST, { .i64 = 3 }, INT_MIN, INT_MAX, VE, .unit = "pred" },

    { NULL},
};

static const AVClass ljpeg_class = {
    .class_name = "ljpeg",
    .item_name  = av_default_item_name,
    .option     = options,
    .version    = LIBAVUTIL_VERSION_INT,
};

const FFCodec ff_ljpeg_encoder = {
    .p.name         = "ljpeg",
    CODEC_LONG_NAME("Lossless JPEG"),
    .p.type         = AVMEDIA_TYPE_VIDEO,
    .p.id           = AV_CODEC_ID_LJPEG,
    .p.capabilities = AV_CODEC_CAP_DR1 | AV_CODEC_CAP_FRAME_THREADS |
                      AV_CODEC_CAP_ENCODER_REORDERED_OPAQUE,
    .priv_data_size = sizeof(LJpegEncContext),
    .p.priv_class   = &ljpeg_class,
    .init           = ljpeg_encode_init,
    FF_CODEC_ENCODE_CB(ljpeg_encode_frame),
    .close          = ljpeg_encode_close,
    CODEC_PIXFMTS(AV_PIX_FMT_BGR24,    AV_PIX_FMT_BGRA,     AV_PIX_FMT_BGR0,
                  AV_PIX_FMT_YUVJ420P, AV_PIX_FMT_YUVJ444P, AV_PIX_FMT_YUVJ422P,
                  AV_PIX_FMT_YUV420P,  AV_PIX_FMT_YUV444P,  AV_PIX_FMT_YUV422P),
    .color_ranges   = AVCOL_RANGE_MPEG | AVCOL_RANGE_JPEG,
};
