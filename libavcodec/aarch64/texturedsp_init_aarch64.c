/*
 * AArch64 NEON initialization for texture block decompression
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
#include <stdint.h>

#include "libavutil/attributes.h"
#include "libavutil/aarch64/cpu.h"
#include "libavcodec/texturedsp.h"

int  ff_dxt1_block_neon(uint8_t *dst, ptrdiff_t stride, const uint8_t *block);
int  ff_dxt5_block_neon(uint8_t *dst, ptrdiff_t stride, const uint8_t *block);
int  ff_dxt5ys_block_neon(uint8_t *dst, ptrdiff_t stride, const uint8_t *block);
int  ff_rgtc1u_gray_block_neon(uint8_t *dst, ptrdiff_t stride, const uint8_t *block);
int  ff_rgtc1u_alpha_block_neon(uint8_t *dst, ptrdiff_t stride, const uint8_t *block);

void ff_dxt1_row_neon(uint8_t *dst, ptrdiff_t stride, const uint8_t *block, int w_blocks);
void ff_dxt5_row_neon(uint8_t *dst, ptrdiff_t stride, const uint8_t *block, int w_blocks);
void ff_dxt5ys_row_neon(uint8_t *dst, ptrdiff_t stride, const uint8_t *block, int w_blocks);
void ff_rgtc1u_gray_row_neon(uint8_t *dst, ptrdiff_t stride, const uint8_t *block, int w_blocks);
void ff_rgtc1u_alpha_row_neon(uint8_t *dst, ptrdiff_t stride, const uint8_t *block, int w_blocks);

av_cold void ff_texturedsp_init_aarch64(TextureDSPContext *c)
{
    int cpu_flags = av_get_cpu_flags();

    if (have_neon(cpu_flags)) {
        c->dxt1_block         = ff_dxt1_block_neon;
        c->dxt5_block         = ff_dxt5_block_neon;
        c->dxt5ys_block       = ff_dxt5ys_block_neon;
        c->rgtc1u_gray_block  = ff_rgtc1u_gray_block_neon;
        c->rgtc1u_alpha_block = ff_rgtc1u_alpha_block_neon;

        c->dxt1_row           = ff_dxt1_row_neon;
        c->dxt5_row           = ff_dxt5_row_neon;
        c->dxt5ys_row         = ff_dxt5ys_row_neon;
        c->rgtc1u_gray_row    = ff_rgtc1u_gray_row_neon;
        c->rgtc1u_alpha_row   = ff_rgtc1u_alpha_row_neon;
    }
}
