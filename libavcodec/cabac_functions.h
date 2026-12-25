/*
 * H.26L/H.264/AVC/JVT/14496-10/... encoder/decoder
 * Copyright (c) 2003 Michael Niedermayer <michaelni@gmx.at>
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
 * Context Adaptive Binary Arithmetic Coder inline functions
 */

#ifndef AVCODEC_CABAC_FUNCTIONS_H
#define AVCODEC_CABAC_FUNCTIONS_H

#include <stddef.h>
#include <stdint.h>

#include "libavutil/attributes.h"
#include "libavutil/intmath.h"
#include "cabac.h"
#include "config.h"

#ifndef UNCHECKED_BITSTREAM_READER
#define UNCHECKED_BITSTREAM_READER !CONFIG_SAFE_BITSTREAM_READER
#endif

#if ARCH_AARCH64
#   include "aarch64/cabac.h"
#endif
#if ARCH_ARM
#   include "arm/cabac.h"
#endif
#if ARCH_X86
#   include "x86/cabac.h"
#endif
#if ARCH_MIPS
#   include "mips/cabac.h"
#endif
#if ARCH_LOONGARCH64
#   include "loongarch/cabac.h"
#endif

static const uint8_t * const ff_h264_norm_shift = ff_h264_cabac_tables + H264_NORM_SHIFT_OFFSET;
static const uint8_t * const ff_h264_lps_range = ff_h264_cabac_tables + H264_LPS_RANGE_OFFSET;
static const uint8_t * const ff_h264_mlps_state = ff_h264_cabac_tables + H264_MLPS_STATE_OFFSET;
static const uint8_t * const ff_h264_last_coeff_flag_offset_8x8 = ff_h264_cabac_tables + H264_LAST_COEFF_FLAG_OFFSET_8x8_OFFSET;

#if !defined(get_cabac_bypass) || !defined(get_cabac_terminate)
static av_noinline void refill(CABACContext *c){
#if CABAC_BITS == 16
        c->low+= (c->bytestream[0]<<9) + (c->bytestream[1]<<1);
#else
        c->low+= c->bytestream[0]<<1;
#endif
    c->low -= CABAC_MASK;
#if !UNCHECKED_BITSTREAM_READER
    if (c->bytestream < c->bytestream_end)
#endif
        c->bytestream += CABAC_BITS / 8;
}
#endif

#ifndef get_cabac_terminate
static inline void renorm_cabac_decoder_once(CABACContext *c){
    int shift= (uint32_t)(c->range - 0x100)>>31;
    c->range<<= shift;
    c->low  <<= shift;
    if(!(c->low & CABAC_MASK))
        refill(c);
}
#endif

#ifndef get_cabac_inline
static av_noinline void refill2(CABACContext *c){
    int i;
    unsigned x;
#if !HAVE_FAST_CLZ
    x= c->low ^ (c->low-1);
    i= 7 - ff_h264_norm_shift[x>>(CABAC_BITS-1)];
#else
    i = ff_ctz(c->low) - CABAC_BITS;
#endif

    x= -CABAC_MASK;

#if CABAC_BITS == 16
        x+= (c->bytestream[0]<<9) + (c->bytestream[1]<<1);
#else
        x+= c->bytestream[0]<<1;
#endif

    c->low += x<<i;
#if !UNCHECKED_BITSTREAM_READER
    if (c->bytestream < c->bytestream_end)
#endif
        c->bytestream += CABAC_BITS/8;
}
#endif

#ifndef get_cabac_inline
#define get_cabac_inline_reg get_cabac_inline_c_reg
static av_always_inline int get_cabac_inline_c_reg(CABACContext *c, uint8_t * const state,
                                                   int *low_p, int *range_p){
    int s = *state;
    int range = *range_p;
    int low = *low_p;
    int RangeLPS = ff_h264_lps_range[2*(range&0xC0) + s];
    int bit, lps_mask, shift;

    range -= RangeLPS;
    lps_mask = ((range << (CABAC_BITS + 1)) - low) >> 31;

    low   -= (range << (CABAC_BITS + 1)) & lps_mask;
    range += (RangeLPS - range) & lps_mask;

    s ^= lps_mask;
    *state = (ff_h264_mlps_state + 128)[s];
    bit = s & 1;

    shift = ff_h264_norm_shift[range];
    range <<= shift;
    low   <<= shift;
    if (!(low & CABAC_MASK)) {
        c->low = low;
        refill2(c);
        low = c->low;
    }
    *range_p = range;
    *low_p   = low;
    return bit;
}

static av_always_inline int get_cabac_inline(CABACContext *c, uint8_t * const state){
    int low   = c->low;
    int range = c->range;
    int bit   = get_cabac_inline_c_reg(c, state, &low, &range);
    c->low    = low;
    c->range  = range;
    return bit;
}
#endif

av_unused av_noinline static int get_cabac_noinline(CABACContext *c, uint8_t * const state){
    return get_cabac_inline(c,state);
}

av_unused static int get_cabac(CABACContext *c, uint8_t * const state){
    return get_cabac_inline(c,state);
}

#ifndef get_cabac_bypass
#define get_cabac_bypass_reg get_cabac_bypass_c_reg
static av_always_inline int get_cabac_bypass_c_reg(CABACContext *c, int *low_p, int range){
    int low = *low_p;
    int r = range << (CABAC_BITS + 1);
    int mask;

    low += low;
    low -= r;
    mask = low >> 31;
    low += r & mask;
    if (!(low & CABAC_MASK)) {
        c->low = low;
        refill(c);
        low = c->low;
    }
    *low_p = low;
    return mask + 1;
}

av_unused static av_always_inline int get_cabac_bypass(CABACContext *c){
    int low = c->low;
    int res = get_cabac_bypass_c_reg(c, &low, c->range);
    c->low = low;
    return res;
}
#endif

#ifndef get_cabac_bypass_sign
#define get_cabac_bypass_sign_reg get_cabac_bypass_sign_c_reg
static av_always_inline int get_cabac_bypass_sign_c_reg(CABACContext *c, int *low_p, int range, int val){
    int low = *low_p;
    int r = range << (CABAC_BITS + 1);
    int mask;

    low += low;
    low -= r;
    mask = low >> 31;
    low += r & mask;
    if (!(low & CABAC_MASK)) {
        c->low = low;
        refill(c);
        low = c->low;
    }
    *low_p = low;
    return (val ^ mask) - mask;
}

static av_always_inline int get_cabac_bypass_sign(CABACContext *c, int val){
    int low = c->low;
    val = get_cabac_bypass_sign_c_reg(c, &low, c->range, val);
    c->low = low;
    return val;
}
#endif

/**
 * @return the number of bytes read or 0 if no end
 */
#ifndef get_cabac_terminate
av_unused static int get_cabac_terminate(CABACContext *c){
    c->range -= 2;
    if(c->low < c->range<<(CABAC_BITS+1)){
        renorm_cabac_decoder_once(c);
        return 0;
    }else{
        return c->bytestream - c->bytestream_start;
    }
}
#endif

/**
 * Skip @p n bytes and reset the decoder.
 * @return the address of the first skipped byte or NULL if there's less than @p n bytes left
 */
#ifndef skip_bytes
av_unused static const uint8_t* skip_bytes(CABACContext *c, int n) {
    const uint8_t *ptr = c->bytestream;

    if (c->low & 0x1)
        ptr--;
#if CABAC_BITS == 16
    if (c->low & 0x1FF)
        ptr--;
#endif
    if ((int) (c->bytestream_end - ptr) < n)
        return NULL;
    if (ff_init_cabac_decoder(c, ptr + n, c->bytestream_end - ptr - n) < 0)
        return NULL;

    return ptr;
}
#endif

#endif /* AVCODEC_CABAC_FUNCTIONS_H */
