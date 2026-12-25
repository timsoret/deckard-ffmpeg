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

#ifndef AVCODEC_AARCH64_CABAC_H
#define AVCODEC_AARCH64_CABAC_H

#include "config.h"
#if HAVE_INLINE_ASM

#include "libavutil/attributes.h"
#include "libavutil/internal.h"
#include "libavcodec/cabac.h"

#define get_cabac_inline_reg get_cabac_inline_aarch64_reg
static av_always_inline int get_cabac_inline_aarch64_reg(CABACContext *c,
                                                         uint8_t *const state,
                                                         int *low_p,
                                                         int *range_p)
{
    int bit;
    int low = *low_p;
    int range = *range_p;
    void *reg_a, *reg_c, *tmp;

    __asm__ volatile(
        "ldrb       %w[bit]       , [%[state]]                      \n\t"
        "and        %w[r_c]       , %w[range]   , #0xC0             \n\t"
        "add        %w[r_c]       , %w[bit]     , %w[r_c], lsl #1   \n\t"
        "ldrb       %w[r_a]       , [%[tables], %w[r_c], uxtw]      \n\t"
        "sub        %w[r_c]       , %w[range]   , %w[r_a]           \n\t"
        "subs       %w[tmp]       , %w[low]     , %w[r_c], lsl #17  \n\t"
        "csel       %w[low]       , %w[tmp]     , %w[low], gt       \n\t"
        "csel       %w[range]     , %w[r_a]     , %w[r_c], gt       \n\t"
        "cinv       %w[bit]       , %w[bit]     , gt                \n\t"
        "clz        %w[tmp]       , %w[range]                       \n\t"
        "add        %[r_a]        , %[tables]   , %[mlps_off]       \n\t"
        "sub        %w[tmp]       , %w[tmp]     , #23               \n\t"
        "ldrb       %w[r_a]       , [%[r_a], %w[bit], sxtw]         \n\t"
        "lsl        %w[low]       , %w[low]     , %w[tmp]           \n\t"
        "lsl        %w[range]     , %w[range]   , %w[tmp]           \n\t"
        "strb       %w[r_a]       , [%[state]]                      \n\t"
        "tst        %w[low]       , #0xFFFF                         \n\t"
        "b.ne       2f                                              \n\t"
        "ldr        %[r_c]        , [%[c], %[byte]]                 \n\t"
        "ldr        %[r_a]        , [%[c], %[end]]                  \n\t"
        "ldrh       %w[tmp]       , [%[r_c]]                        \n\t"
        "cmp        %[r_c]        , %[r_a]                          \n\t"
        "b.ge       1f                                              \n\t"
        "add        %[r_a]        , %[r_c]      , #2                \n\t"
        "str        %[r_a]        , [%[c], %[byte]]                 \n\t"
        "1:                                                         \n\t"
        "rbit       %w[r_c]       , %w[low]                         \n\t"
        "rev        %w[tmp]       , %w[tmp]                         \n\t"
        "clz        %w[r_c]       , %w[r_c]                         \n\t"
        "lsr        %w[tmp]       , %w[tmp]     , #15               \n\t"
        "mov        %w[r_a]       , #0xFFFF                         \n\t"
        "sub        %w[r_c]       , %w[r_c]     , #16               \n\t"
        "sub        %w[tmp]       , %w[tmp]     , %w[r_a]           \n\t"
        "lsl        %w[tmp]       , %w[tmp]     , %w[r_c]           \n\t"
        "add        %w[low]       , %w[low]     , %w[tmp]           \n\t"
        "2:                                                         \n\t"
        :    [bit]"=&r"(bit),
             [low]"+&r"(low),
           [range]"+&r"(range),
             [r_a]"=&r"(reg_a),
             [r_c]"=&r"(reg_c),
             [tmp]"=&r"(tmp)
        :        [c]"r"(c),
             [state]"r"(state),
            [tables]"r"(ff_h264_cabac_tables + H264_LPS_RANGE_OFFSET),
              [byte]"i"(offsetof(CABACContext, bytestream)),
               [end]"i"(offsetof(CABACContext, bytestream_end)),
          [mlps_off]"I"(H264_MLPS_STATE_OFFSET + 128 - H264_LPS_RANGE_OFFSET)
        : "memory", "cc"
        );

    *low_p = low;
    *range_p = range;
    return bit & 1;
}

#define get_cabac_inline get_cabac_inline_aarch64
static av_always_inline int get_cabac_inline_aarch64(CABACContext *c,
                                                     uint8_t *const state)
{
    int low = c->low;
    int range = c->range;
    int bit = get_cabac_inline_aarch64_reg(c, state, &low, &range);
    c->low = low;
    c->range = range;
    return bit;
}

#define get_cabac_bypass_reg get_cabac_bypass_aarch64_reg
static av_always_inline int get_cabac_bypass_aarch64_reg(CABACContext *c,
                                                         int *low_p,
                                                         int range)
{
    int res;
    int low = *low_p;
    void *reg_a, *reg_b, *tmp;

    __asm__ volatile(
        "lsl        %w[low]       , %w[low]     , #1                \n\t"
        "subs       %w[tmp]       , %w[low]     , %w[range], lsl #17 \n\t"
        "csel       %w[low]       , %w[tmp]     , %w[low], ge       \n\t"
        "cset       %w[res]       , ge                              \n\t"
        "tst        %w[low]       , #0xFFFF                         \n\t"
        "b.ne       2f                                              \n\t"
        "ldr        %[r_a]        , [%[c], %[byte]]                 \n\t"
        "ldr        %[r_b]        , [%[c], %[end]]                  \n\t"
        "ldrh       %w[tmp]       , [%[r_a]]                        \n\t"
        "cmp        %[r_a]        , %[r_b]                          \n\t"
        "b.ge       1f                                              \n\t"
        "add        %[r_b]        , %[r_a]      , #2                \n\t"
        "str        %[r_b]        , [%[c], %[byte]]                 \n\t"
        "1:                                                         \n\t"
        "rev        %w[tmp]       , %w[tmp]                         \n\t"
        "mov        %w[r_a]       , #0xFFFF                         \n\t"
        "lsr        %w[tmp]       , %w[tmp]     , #15               \n\t"
        "sub        %w[tmp]       , %w[tmp]     , %w[r_a]           \n\t"
        "add        %w[low]       , %w[low]     , %w[tmp]           \n\t"
        "2:                                                         \n\t"
        :    [res]"=&r"(res),
             [low]"+&r"(low),
             [r_a]"=&r"(reg_a),
             [r_b]"=&r"(reg_b),
             [tmp]"=&r"(tmp)
        :      [c]"r"(c),
           [range]"r"(range),
            [byte]"i"(offsetof(CABACContext, bytestream)),
             [end]"i"(offsetof(CABACContext, bytestream_end))
        : "memory", "cc"
        );

    *low_p = low;
    return res;
}

#define get_cabac_bypass get_cabac_bypass_aarch64
static av_always_inline int get_cabac_bypass_aarch64(CABACContext *c)
{
    int low = c->low;
    int res = get_cabac_bypass_aarch64_reg(c, &low, c->range);
    c->low = low;
    return res;
}

#define get_cabac_bypass_sign_reg get_cabac_bypass_sign_aarch64_reg
static av_always_inline int get_cabac_bypass_sign_aarch64_reg(CABACContext *c,
                                                              int *low_p,
                                                              int range,
                                                              int val)
{
    int low = *low_p;
    void *reg_a, *reg_b, *tmp;

    __asm__ volatile(
        "lsl        %w[low]       , %w[low]     , #1                \n\t"
        "subs       %w[tmp]       , %w[low]     , %w[range], lsl #17 \n\t"
        "csel       %w[low]       , %w[tmp]     , %w[low], ge       \n\t"
        "cneg       %w[val]       , %w[val]     , lt                \n\t"
        "tst        %w[low]       , #0xFFFF                         \n\t"
        "b.ne       2f                                              \n\t"
        "ldr        %[r_a]        , [%[c], %[byte]]                 \n\t"
        "ldr        %[r_b]        , [%[c], %[end]]                  \n\t"
        "ldrh       %w[tmp]       , [%[r_a]]                        \n\t"
        "cmp        %[r_a]        , %[r_b]                          \n\t"
        "b.ge       1f                                              \n\t"
        "add        %[r_b]        , %[r_a]      , #2                \n\t"
        "str        %[r_b]        , [%[c], %[byte]]                 \n\t"
        "1:                                                         \n\t"
        "rev        %w[tmp]       , %w[tmp]                         \n\t"
        "mov        %w[r_a]       , #0xFFFF                         \n\t"
        "lsr        %w[tmp]       , %w[tmp]     , #15               \n\t"
        "sub        %w[tmp]       , %w[tmp]     , %w[r_a]           \n\t"
        "add        %w[low]       , %w[low]     , %w[tmp]           \n\t"
        "2:                                                         \n\t"
        :    [val]"+&r"(val),
             [low]"+&r"(low),
             [r_a]"=&r"(reg_a),
             [r_b]"=&r"(reg_b),
             [tmp]"=&r"(tmp)
        :      [c]"r"(c),
           [range]"r"(range),
            [byte]"i"(offsetof(CABACContext, bytestream)),
             [end]"i"(offsetof(CABACContext, bytestream_end))
        : "memory", "cc"
        );

    *low_p = low;
    return val;
}

#define get_cabac_bypass_sign get_cabac_bypass_sign_aarch64
static av_always_inline int get_cabac_bypass_sign_aarch64(CABACContext *c, int val)
{
    int low = c->low;
    val = get_cabac_bypass_sign_aarch64_reg(c, &low, c->range, val);
    c->low = low;
    return val;
}

#endif /* HAVE_INLINE_ASM */

#endif /* AVCODEC_AARCH64_CABAC_H */
