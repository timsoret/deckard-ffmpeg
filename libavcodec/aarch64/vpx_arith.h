/*
 * Copyright (C) 2026 Deckard Media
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

#ifndef AVCODEC_AARCH64_VPX_ARITH_H
#define AVCODEC_AARCH64_VPX_ARITH_H

#include "config.h"

#if HAVE_INLINE_ASM
#include "libavutil/attributes.h"

#define vpx_rac_get_prob vpx_rac_get_prob_aarch64
static av_always_inline int vpx_rac_get_prob_aarch64(VPXRangeCoder *c, uint8_t prob)
{
    unsigned int code_word = vpx_rac_renorm(c);
    unsigned int high = c->high;
    unsigned int low, bit, tmp;

    if (__builtin_constant_p(prob) && prob == 128) {
        low = (high + 1) >> 1;
        __asm__ (
            "sub   %w[tmp] , %w[high], %w[low]              \n\t"
            "subs  %w[bit] , %w[cw]  , %w[low], lsl #16     \n\t"
            "csel  %w[high], %w[tmp] , %w[low], hs          \n\t"
            "csel  %w[cw]  , %w[bit] , %w[cw] , hs          \n\t"
            "cset  %w[bit] , hs                             \n\t"
            : [high]"+&r"(high), [cw]"+&r"(code_word),
              [bit]"=&r"(bit), [tmp]"=&r"(tmp)
            : [low]"r"(low)
            : "cc"
        );
    } else {
        unsigned int inv_prob = 256 - prob;
        __asm__ (
            "madd  %w[low] , %w[high], %w[pr] , %w[inv]     \n\t"
            "lsr   %w[low] , %w[low] , #8                   \n\t"
            "sub   %w[tmp] , %w[high], %w[low]              \n\t"
            "subs  %w[bit] , %w[cw]  , %w[low], lsl #16     \n\t"
            "csel  %w[high], %w[tmp] , %w[low], hs          \n\t"
            "csel  %w[cw]  , %w[bit] , %w[cw] , hs          \n\t"
            "cset  %w[bit] , hs                             \n\t"
            : [high]"+&r"(high), [cw]"+&r"(code_word),
              [low]"=&r"(low), [bit]"=&r"(bit), [tmp]"=&r"(tmp)
            : [pr]"r"((unsigned int)prob), [inv]"r"(inv_prob)
            : "cc"
        );
    }

    c->high      = high;
    c->code_word = code_word;
    return bit;
}

#define vpx_rac_get_prob_branchy vpx_rac_get_prob_branchy_aarch64
static av_always_inline int vpx_rac_get_prob_branchy_aarch64(VPXRangeCoder *c, int prob)
{
    unsigned int code_word = vpx_rac_renorm(c);
    unsigned int high = c->high;
    unsigned int low, diff;
    int bit;

    if (__builtin_constant_p(prob) && prob == 128) {
        low = (high + 1) >> 1;
        __asm__ (
            "subs  %w[diff], %w[cw]  , %w[low], lsl #16     \n\t"
            "cset  %w[bit] , hs                             \n\t"
            : [diff]"=&r"(diff), [bit]"=&r"(bit)
            : [cw]"r"(code_word), [low]"r"(low)
            : "cc"
        );
    } else {
        unsigned int inv_prob = 256 - prob;
        __asm__ (
            "madd  %w[low] , %w[high], %w[pr] , %w[inv]     \n\t"
            "lsr   %w[low] , %w[low] , #8                   \n\t"
            "subs  %w[diff], %w[cw]  , %w[low], lsl #16     \n\t"
            "cset  %w[bit] , hs                             \n\t"
            : [low]"=&r"(low), [diff]"=&r"(diff), [bit]"=&r"(bit)
            : [high]"r"(high), [pr]"r"(prob), [inv]"r"(inv_prob), [cw]"r"(code_word)
            : "cc"
        );
    }

    if (bit) {
        c->high      = high - low;
        c->code_word = diff;
        return 1;
    }

    c->high      = low;
    c->code_word = code_word;
    return 0;
}
#endif

#endif /* AVCODEC_AARCH64_VPX_ARITH_H */
