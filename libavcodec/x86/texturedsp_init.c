/*
 * x86 SIMD initialization for texture block decompression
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
#include "libavcodec/texturedsp.h"

#if ARCH_X86_64 && HAVE_AVX2_EXTERNAL
int  ff_dxt1_block_avx2(uint8_t *dst, ptrdiff_t stride, const uint8_t *block);
int  ff_dxt5_block_avx2(uint8_t *dst, ptrdiff_t stride, const uint8_t *block);
int  ff_dxt5ys_block_avx2(uint8_t *dst, ptrdiff_t stride, const uint8_t *block);
int  ff_rgtc1u_gray_block_avx2(uint8_t *dst, ptrdiff_t stride, const uint8_t *block);
int  ff_rgtc1u_alpha_block_avx2(uint8_t *dst, ptrdiff_t stride, const uint8_t *block);

void ff_dxt1_row_avx2(uint8_t *dst, ptrdiff_t stride, const uint8_t *block, int w_blocks);
void ff_dxt5_row_avx2(uint8_t *dst, ptrdiff_t stride, const uint8_t *block, int w_blocks);
void ff_dxt5ys_row_avx2(uint8_t *dst, ptrdiff_t stride, const uint8_t *block, int w_blocks);
void ff_rgtc1u_gray_row_avx2(uint8_t *dst, ptrdiff_t stride, const uint8_t *block, int w_blocks);
void ff_rgtc1u_alpha_row_avx2(uint8_t *dst, ptrdiff_t stride, const uint8_t *block, int w_blocks);
#endif

#if ARCH_X86_64 && HAVE_AVX512_EXTERNAL
void ff_dxt1_row_avx512(uint8_t *dst, ptrdiff_t stride, const uint8_t *block, int w_blocks);
void ff_dxt5_row_avx512(uint8_t *dst, ptrdiff_t stride, const uint8_t *block, int w_blocks);
void ff_dxt5ys_row_avx512(uint8_t *dst, ptrdiff_t stride, const uint8_t *block, int w_blocks);
void ff_rgtc1u_gray_row_avx512(uint8_t *dst, ptrdiff_t stride, const uint8_t *block, int w_blocks);
void ff_rgtc1u_alpha_row_avx512(uint8_t *dst, ptrdiff_t stride, const uint8_t *block, int w_blocks);
#endif

av_cold void ff_texturedsp_init_x86(TextureDSPContext *c)
{
    int cpu_flags = av_get_cpu_flags();

#if ARCH_X86_64 && HAVE_AVX2_EXTERNAL
    if (EXTERNAL_AVX2_FAST(cpu_flags)) {
        c->dxt1_block         = ff_dxt1_block_avx2;
        c->dxt5_block         = ff_dxt5_block_avx2;
        c->dxt5ys_block       = ff_dxt5ys_block_avx2;
        c->rgtc1u_gray_block  = ff_rgtc1u_gray_block_avx2;
        c->rgtc1u_alpha_block = ff_rgtc1u_alpha_block_avx2;

        c->dxt1_row           = ff_dxt1_row_avx2;
        c->dxt5_row           = ff_dxt5_row_avx2;
        c->dxt5ys_row         = ff_dxt5ys_row_avx2;
        c->rgtc1u_gray_row    = ff_rgtc1u_gray_row_avx2;
        c->rgtc1u_alpha_row   = ff_rgtc1u_alpha_row_avx2;
    }
#endif

#if ARCH_X86_64 && HAVE_AVX512_EXTERNAL
    if (EXTERNAL_AVX512(cpu_flags)) {
        c->dxt1_row           = ff_dxt1_row_avx512;
        c->dxt5_row           = ff_dxt5_row_avx512;
        c->dxt5ys_row         = ff_dxt5ys_row_avx512;
        c->rgtc1u_gray_row    = ff_rgtc1u_gray_row_avx512;
        c->rgtc1u_alpha_row   = ff_rgtc1u_alpha_row_avx512;
    }
#endif
}
