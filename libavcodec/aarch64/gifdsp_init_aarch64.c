/*
 * GIF decoder AArch64 NEON initialization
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
#include "libavutil/aarch64/cpu.h"
#include "libavcodec/gifdsp.h"

int  ff_gif_unpack_lzw_codes_neon(const uint8_t *src, int bitpos, int code_bits,
                                  uint16_t *dst, int count, int clear_code);
void ff_gif_expand_pal256_neon(uint32_t *dst, const uint8_t *idx,
                               const uint32_t *pal, const uint8_t *pal_planar,
                               int width, int all_opaque_alpha);
void ff_gif_expand_pal64_neon(uint32_t *dst, const uint8_t *idx,
                              const uint8_t *pal_planar, int width);
void ff_gif_composite_trans_inplace_neon(uint32_t *dst, const uint8_t *idx,
                                         const uint32_t *pal, const uint8_t *pal_planar,
                                         int width, int trans_idx);
void ff_gif_composite_trans_pal16_inplace_neon(uint32_t *dst, const uint8_t *idx,
                                               const uint8_t *pal_planar, int width,
                                               int trans_idx);
void ff_gif_composite_trans_oop_neon(uint32_t *dst, const uint32_t *src_prev,
                                     const uint8_t *idx, const uint32_t *pal,
                                     const uint8_t *pal_planar, int width,
                                     int trans_idx);
void ff_gif_fill_u32_neon(uint32_t *dst, uint32_t color, int count);
void ff_gif_read_palette_neon(uint32_t *pal, uint8_t *pal_planar,
                              const uint8_t *src, int count);

av_cold void ff_gifdsp_init_aarch64(GifDSPContext *dsp)
{
    int cpu_flags = av_get_cpu_flags();

    if (!HAVE_BIGENDIAN && have_neon(cpu_flags)) {
        dsp->unpack_lzw_codes              = ff_gif_unpack_lzw_codes_neon;
        dsp->expand_pal256                 = ff_gif_expand_pal256_neon;
        dsp->expand_pal16                  = ff_gif_expand_pal64_neon;
        dsp->expand_pal32                  = ff_gif_expand_pal64_neon;
        dsp->expand_pal64                  = ff_gif_expand_pal64_neon;
        dsp->composite_trans_inplace       = ff_gif_composite_trans_inplace_neon;
        dsp->composite_trans_pal16_inplace = ff_gif_composite_trans_pal16_inplace_neon;
        dsp->composite_trans_oop           = ff_gif_composite_trans_oop_neon;
        dsp->fill_u32                      = ff_gif_fill_u32_neon;
        dsp->read_palette                  = ff_gif_read_palette_neon;
    }
}
