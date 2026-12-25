/*
 * AArch64 NEON byte-swap DSP functions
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

#include "libavutil/aarch64/asm.S"

/* void ff_bswap32_buf_neon(uint32_t *dst, const uint32_t *src, int w);
 * x0: dst, x1: src, w2: w (count of uint32_t elements)
 */
function ff_bswap32_buf_neon, export=1
        cmp             w2, #16
        b.lt            2f
1:
        ldp             q0, q1, [x1]
        ldp             q2, q3, [x1, #32]
        add             x1, x1, #64
        rev32           v0.16b, v0.16b
        rev32           v1.16b, v1.16b
        rev32           v2.16b, v2.16b
        rev32           v3.16b, v3.16b
        stp             q0, q1, [x0]
        stp             q2, q3, [x0, #32]
        add             x0, x0, #64
        sub             w2, w2, #16
        cmp             w2, #16
        b.ge            1b
2:
        cmp             w2, #4
        b.lt            4f
3:
        ldr             q0, [x1], #16
        rev32           v0.16b, v0.16b
        str             q0, [x0], #16
        sub             w2, w2, #4
        cmp             w2, #4
        b.ge            3b
4:
        cmp             w2, #0
        b.le            6f
5:
        ldr             w3, [x1], #4
        rev             w3, w3
        str             w3, [x0], #4
        subs            w2, w2, #1
        b.ne            5b
6:
        ret
endfunc

/* void ff_bswap16_buf_neon(uint16_t *dst, const uint16_t *src, int len);
 * x0: dst, x1: src, w2: len (count of uint16_t elements)
 */
function ff_bswap16_buf_neon, export=1
        cmp             w2, #32
        b.lt            2f
1:
        ldp             q0, q1, [x1]
        ldp             q2, q3, [x1, #32]
        add             x1, x1, #64
        rev16           v0.16b, v0.16b
        rev16           v1.16b, v1.16b
        rev16           v2.16b, v2.16b
        rev16           v3.16b, v3.16b
        stp             q0, q1, [x0]
        stp             q2, q3, [x0, #32]
        add             x0, x0, #64
        sub             w2, w2, #32
        cmp             w2, #32
        b.ge            1b
2:
        cmp             w2, #8
        b.lt            4f
3:
        ldr             q0, [x1], #16
        rev16           v0.16b, v0.16b
        str             q0, [x0], #16
        sub             w2, w2, #8
        cmp             w2, #8
        b.ge            3b
4:
        cmp             w2, #0
        b.le            6f
5:
        ldrh            w3, [x1], #2
        rev16           w3, w3
        strh            w3, [x0], #2
        subs            w2, w2, #1
        b.ne            5b
6:
        ret
endfunc
