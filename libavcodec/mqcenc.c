/*
 * MQ-coder encoder
 * Copyright (c) 2007 Kamil Nowosad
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
 * MQ-coder encoder
 * @file
 * @author Kamil Nowosad
 */

#include <string.h>

#include "libavutil/avassert.h"
#include "libavutil/intmath.h"
#include "mqc.h"

static av_always_inline void byteout_reg(unsigned int *pc, unsigned int *pct, uint8_t **pbp)
{
    unsigned int c = *pc;
    uint8_t *bp = *pbp;
retry:
    if (*bp == 0xff) {
        bp++;
        *bp = c >> 20;
        c &= 0xfffff;
        *pct = 7;
    } else if (c & 0x8000000) {
        (*bp)++;
        c &= 0x7ffffff;
        goto retry;
    } else {
        bp++;
        *bp = c >> 19;
        c &= 0x7ffff;
        *pct = 8;
    }
    *pc = c;
    *pbp = bp;
}

static av_always_inline void renorme(MqcState *mqc)
{
    unsigned int a  = mqc->a;
    unsigned int n  = 15 - av_log2(a);
    unsigned int c  = mqc->c;
    unsigned int ct = mqc->ct;
    mqc->a = a << n;
    if (n < ct) {
        mqc->c  = c << n;
        mqc->ct = ct - n;
    } else {
        uint8_t *bp = mqc->bp;
        do {
            c <<= ct;
            n -= ct;
            byteout_reg(&c, &ct, &bp);
        } while (n >= ct);
        mqc->c  = c << n;
        mqc->ct = ct - n;
        mqc->bp = bp;
    }
}

void ff_mqc_initenc(MqcState *mqc, uint8_t *bp)
{
    ff_mqc_init_contexts(mqc);
    mqc->a = 0x8000;
    mqc->c = 0;
    mqc->bp = bp-1;
    mqc->bpstart = bp;
    mqc->ct = 12 + (*mqc->bp == 0xff);
}

void ff_mqc_encode(MqcState *mqc, uint8_t *cxstate, int d)
{
    unsigned int st = *cxstate;
    unsigned int qe = ff_mqc_qe[st];
    unsigned int a  = mqc->a - qe;

    mqc->a = a;
    if ((st & 1) == (unsigned int)d) {
        if (!(a & 0x8000)) {
            if (a < qe)
                mqc->a = qe;
            else
                mqc->c += qe;
            *cxstate = ff_mqc_nmps[st];
            renorme(mqc);
        } else
            mqc->c += qe;
    } else {
        if (a < qe)
            mqc->c += qe;
        else
            mqc->a = qe;
        *cxstate = ff_mqc_nlps[st];
        renorme(mqc);
    }
}

int ff_mqc_flush_to(MqcState *mqc, uint8_t *dst, int *dst_len)
{
    unsigned int a   = mqc->a;
    unsigned int c   = mqc->c;
    unsigned int ct  = mqc->ct;
    unsigned int tmp = c + a;
    uint8_t *bp      = dst;

    *bp = *mqc->bp;
    c |= 0xffff;
    if (c >= tmp)
        c -= 0x8000;
    c <<= ct;
    byteout_reg(&c, &ct, &bp);
    c <<= ct;
    byteout_reg(&c, &ct, &bp);
    if (*bp != 0xff)
        bp++;
    *dst_len = (int)(bp - dst);
    if (mqc->bp < mqc->bpstart) {
        av_assert1(mqc->bpstart - mqc->bp == 1);
        av_assert1(*dst_len > 0);
        av_assert1(mqc->bp[0] == 0 && dst[0] == 0);
        (*dst_len)--;
        memmove(dst, dst + 1, *dst_len);
        return (int)(mqc->bp - mqc->bpstart) + 1 + *dst_len;
    }
    return (int)(mqc->bp - mqc->bpstart) + *dst_len;
}
