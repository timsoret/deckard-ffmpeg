/*
 * GIF decoder x86 SIMD initialization
 * Copyright (c) 2026 Deckard Player / Tim Soret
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

#include "config.h"
#include "libavutil/attributes.h"
#include "libavutil/x86/cpu.h"
#include "libavcodec/gifdsp.h"

#if ARCH_X86_64
#if HAVE_AVX2_EXTERNAL
int  ff_gif_unpack_lzw_codes_avx2(const uint8_t *src, int bitpos, int code_bits,
                                  uint16_t *dst, int count, int clear_code);
int  ff_gif_lzw_decode_rw_avx2(uint64_t *dict, const uint16_t *codes, int n,
                               GifLzwRwCtx *ctx);
void ff_gif_expand_pal16_avx2(uint32_t *dst, const uint8_t *idx,
                              const uint8_t *pal_planar, int width);
void ff_gif_expand_pal32_avx2(uint32_t *dst, const uint8_t *idx,
                              const uint8_t *pal_planar, int width);
void ff_gif_expand_pal256_avx2(uint32_t *dst, const uint8_t *idx,
                               const uint32_t *pal, const uint8_t *pal_planar,
                               int width, int all_opaque_alpha);
void ff_gif_composite_trans_inplace_avx2(uint32_t *dst, const uint8_t *idx,
                                         const uint32_t *pal, const uint8_t *pal_planar,
                                         int width, int trans_idx);
void ff_gif_composite_trans_pal16_inplace_avx2(uint32_t *dst, const uint8_t *idx,
                                               const uint8_t *pal_planar, int width,
                                               int trans_idx);
void ff_gif_composite_trans_oop_avx2(uint32_t *dst, const uint32_t *src_prev,
                                     const uint8_t *idx, const uint32_t *pal,
                                     const uint8_t *pal_planar, int width,
                                     int trans_idx);
void ff_gif_fill_u32_avx2(uint32_t *dst, uint32_t color, int count);
void ff_gif_read_palette_avx2(uint32_t *pal, uint8_t *pal_planar,
                              const uint8_t *src, int count);
#endif
#if HAVE_AVX512ICL_EXTERNAL
void ff_gif_expand_pal256_avx512icl(uint32_t *dst, const uint8_t *idx,
                                    const uint32_t *pal,
                                    const uint8_t *pal_planar,
                                    int width, int all_opaque_alpha);
void ff_gif_composite_trans_inplace_avx512icl(uint32_t *dst, const uint8_t *idx,
                                              const uint32_t *pal,
                                              const uint8_t *pal_planar,
                                              int width, int trans_idx);
void ff_gif_composite_trans_oop_avx512icl(uint32_t *dst, const uint32_t *src_prev,
                                          const uint8_t *idx, const uint32_t *pal,
                                          const uint8_t *pal_planar, int width,
                                          int trans_idx);
#endif
#endif

av_cold void ff_gifdsp_init_x86(GifDSPContext *dsp)
{
#if ARCH_X86_64
    int cpu_flags = av_get_cpu_flags();

#if HAVE_AVX2_EXTERNAL
    if (EXTERNAL_AVX2_FAST(cpu_flags)) {
        dsp->unpack_lzw_codes        = ff_gif_unpack_lzw_codes_avx2;
        dsp->lzw_decode_rw           = ff_gif_lzw_decode_rw_avx2;
        dsp->expand_pal16            = ff_gif_expand_pal16_avx2;
        dsp->expand_pal32            = ff_gif_expand_pal32_avx2;
        dsp->expand_pal256                 = ff_gif_expand_pal256_avx2;
        dsp->composite_trans_inplace       = ff_gif_composite_trans_inplace_avx2;
        dsp->composite_trans_pal16_inplace = ff_gif_composite_trans_pal16_inplace_avx2;
        dsp->composite_trans_oop     = ff_gif_composite_trans_oop_avx2;
        dsp->fill_u32                = ff_gif_fill_u32_avx2;
        dsp->read_palette            = ff_gif_read_palette_avx2;
    }
#endif

#if HAVE_AVX512ICL_EXTERNAL
    if (EXTERNAL_AVX512ICL(cpu_flags)) {
        dsp->expand_pal256           = ff_gif_expand_pal256_avx512icl;
        dsp->composite_trans_inplace = ff_gif_composite_trans_inplace_avx512icl;
        dsp->composite_trans_oop     = ff_gif_composite_trans_oop_avx512icl;
    }
#endif
#endif
}
