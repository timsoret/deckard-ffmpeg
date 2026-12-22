/*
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

#ifndef AVCODEC_AARCH64_IDCT_H
#define AVCODEC_AARCH64_IDCT_H

#include <stddef.h>
#include <stdint.h>

void ff_simple_idct_neon(int16_t *data);
void ff_simple_idct_put_neon(uint8_t *dest, ptrdiff_t line_size, int16_t *data);
void ff_simple_idct_add_neon(uint8_t *dest, ptrdiff_t line_size, int16_t *data);
void ff_simple_idct10_neon(int16_t *data);
void ff_simple_idct10_put_neon(uint8_t *dest, ptrdiff_t line_size, int16_t *data);
void ff_simple_idct10_put2_neon(uint8_t *dest0, uint8_t *dest1, ptrdiff_t line_size,
                                int16_t *blk0, int16_t *blk1);
void ff_simple_idct12_neon(int16_t *data);
void ff_simple_idct12_put_neon(uint8_t *dest, ptrdiff_t line_size, int16_t *data);
void ff_simple_idct12_put2_neon(uint8_t *dest0, uint8_t *dest1, ptrdiff_t line_size,
                                int16_t *blk0, int16_t *blk1);

#endif /* AVCODEC_AARCH64_IDCT_H */
