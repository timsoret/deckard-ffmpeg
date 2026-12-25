/*
 * Snappy compression and decompression algorithm
 * Copyright (c) 2015 Luca Barbato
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

#include <limits.h>
#include <string.h>

#include "libavutil/attributes.h"
#include "libavutil/intmath.h"
#include "libavutil/intreadwrite.h"

#include "bytestream.h"
#include "snappy.h"

enum {
    SNAPPY_LITERAL,
    SNAPPY_COPY_1,
    SNAPPY_COPY_2,
    SNAPPY_COPY_4,
};

#define SNAPPY_BLOCK_LOG   16
#define SNAPPY_BLOCK_SIZE  (1 << SNAPPY_BLOCK_LOG)
#define SNAPPY_HASH_MAX    14

static int64_t bytestream2_get_levarint(GetByteContext *gb)
{
    uint64_t val = 0;
    int shift = 0;
    int tmp;

    do {
        tmp = bytestream2_get_byte(gb);
        if (shift > 31 || ((tmp & 127LL) << shift) > INT_MAX)
            return AVERROR_INVALIDDATA;
        val |= (tmp & 127) << shift;
        shift += 7;
    } while (tmp & 128);

    return val;
}

static av_always_inline int snappy_copy_fast(uint8_t *start, uint8_t *p,
                                             size_t rem_out,
                                             unsigned int off, size_t len)
{
    uint8_t *q;

    if (!off || off > (size_t)(p - start) || rem_out < len)
        return AVERROR_INVALIDDATA;

    q = p - off;

    if (off >= 16) {
        if (len <= 16 && rem_out >= 16) {
            AV_COPY128U(p, q);
            return (int)len;
        }
        size_t rem = len;
        uint8_t *d = p;
        const uint8_t *s = q;
        while (rem >= 16) {
            AV_COPY128U(d, s);
            d += 16;
            s += 16;
            rem -= 16;
        }
        if (rem >= 8) {
            AV_COPY64U(d, s);
            d += 8;
            s += 8;
            rem -= 8;
        }
        if (rem >= 4) {
            AV_COPY32U(d, s);
            d += 4;
            s += 4;
            rem -= 4;
        }
        while (rem--)
            *d++ = *s++;
        return (int)len;
    }

    if (off >= 8) {
        if (len <= 16 && rem_out >= 16) {
            AV_COPY64U(p, q);
            if (len > 8)
                AV_COPY64U(p + 8, q + 8);
            return (int)len;
        }
        size_t rem = len;
        uint8_t *d = p;
        const uint8_t *s = q;
        while (rem >= 8) {
            AV_COPY64U(d, s);
            d += 8;
            s += 8;
            rem -= 8;
        }
        while (rem--)
            *d++ = *s++;
        return (int)len;
    }

    if (off == 1) {
        memset(p, q[0], len);
        return (int)len;
    }

    if (off == 4 && len >= 8) {
        uint64_t v = AV_RN32(q);
        v |= v << 32;
        size_t rem = len;
        uint8_t *d = p;
        while (rem >= 8) {
            AV_WN64(d, v);
            d += 8;
            rem -= 8;
        }
        for (size_t i = 0; i < rem; i++)
            d[i] = q[i & 3];
        return (int)len;
    }

    if (off == 2 && len >= 8) {
        uint64_t v = AV_RN16(q);
        v |= v << 16;
        v |= v << 32;
        size_t rem = len;
        uint8_t *d = p;
        while (rem >= 8) {
            AV_WN64(d, v);
            d += 8;
            rem -= 8;
        }
        for (size_t i = 0; i < rem; i++)
            d[i] = q[i & 1];
        return (int)len;
    }

    for (size_t i = 0; i < len; i++)
        p[i] = q[i];

    return (int)len;
}

static int64_t decode_len(GetByteContext *gb)
{
    int64_t len = bytestream2_get_levarint(gb);

    if (len < 0 || len > UINT_MAX)
        return AVERROR_INVALIDDATA;

    return len;
}

int64_t ff_snappy_peek_uncompressed_length(GetByteContext *gb)
{
    int pos = bytestream2_get_bytes_left(gb);
    int64_t len = decode_len(gb);

    bytestream2_seek(gb, -pos, SEEK_END);

    return len;
}

int ff_snappy_uncompress(GetByteContext *gb, uint8_t *buf, int64_t *size)
{
    int64_t len = decode_len(gb);
    const uint8_t *ip, *ip_end;
    uint8_t *op, *op_end;

    if (len < 0)
        return (int)len;

    if (len > *size)
        return AVERROR_BUFFER_TOO_SMALL;

    *size  = len;
    ip     = gb->buffer;
    ip_end = gb->buffer_end;
    op     = buf;
    op_end = buf + len;

    while (ip < ip_end) {
        uint8_t s = *ip++;
        unsigned int val = s >> 2;
        unsigned int tag = s & 0x03;

        if (tag == SNAPPY_LITERAL) {
            size_t lit_len;
            size_t avail;

            if (val < 60) {
                lit_len = val + 1;
            } else {
                unsigned int extra = val - 59;
                if ((size_t)(ip_end - ip) < extra) {
                    /* Match legacy bytestream2 behavior on truncated header */
                    uint32_t acc = 0;
                    size_t n = (size_t)(ip_end - ip);
                    for (size_t k = 0; k < n; k++)
                        acc |= (uint32_t)ip[k] << (8 * k);
                    ip = ip_end;
                    lit_len = (size_t)acc + 1;
                } else {
                    switch (extra) {
                    case 1:
                        lit_len = (size_t)ip[0] + 1;
                        ip += 1;
                        break;
                    case 2:
                        lit_len = (size_t)AV_RL16(ip) + 1;
                        ip += 2;
                        break;
                    case 3:
                        lit_len = (size_t)AV_RL24(ip) + 1;
                        ip += 3;
                        break;
                    default:
                        lit_len = (size_t)AV_RL32(ip) + 1;
                        ip += 4;
                        break;
                    }
                }
            }

            if ((size_t)(op_end - op) < lit_len) {
                gb->buffer = ip;
                return AVERROR_INVALIDDATA;
            }

            avail = (size_t)(ip_end - ip);
            if (lit_len <= 16 && avail >= 16 && (size_t)(op_end - op) >= 16) {
                AV_COPY128U(op, ip);
                ip += lit_len;
                op += lit_len;
            } else if (avail >= lit_len) {
                memcpy(op, ip, lit_len);
                ip += lit_len;
                op += lit_len;
            } else {
                if (avail)
                    memcpy(op, ip, avail);
                memset(op + avail, 0, lit_len - avail);
                ip  = ip_end;
                op += lit_len;
            }
        } else if (tag == SNAPPY_COPY_1) {
            size_t clen = 4 + (val & 0x7);
            unsigned int off;
            int ret;

            if (ip < ip_end)
                off = *ip++ | ((val & 0x38) << 5);
            else
                off = (val & 0x38) << 5;

            ret = snappy_copy_fast(buf, op, (size_t)(op_end - op), off, clen);
            if (ret < 0) {
                gb->buffer = ip;
                return ret;
            }
            op += ret;
        } else if (tag == SNAPPY_COPY_2) {
            size_t clen = 1 + val;
            unsigned int off;
            int ret;

            if ((size_t)(ip_end - ip) >= 2) {
                off = AV_RL16(ip);
                ip += 2;
            } else {
                off = (ip < ip_end) ? *ip++ : 0;
            }

            ret = snappy_copy_fast(buf, op, (size_t)(op_end - op), off, clen);
            if (ret < 0) {
                gb->buffer = ip;
                return ret;
            }
            op += ret;
        } else {
            size_t clen = 1 + val;
            unsigned int off;
            int ret;

            if ((size_t)(ip_end - ip) >= 4) {
                off = AV_RL32(ip);
                ip += 4;
            } else {
                off = 0;
                for (unsigned int shift = 0; ip < ip_end; shift += 8)
                    off |= (unsigned int)(*ip++) << shift;
            }

            ret = snappy_copy_fast(buf, op, (size_t)(op_end - op), off, clen);
            if (ret < 0) {
                gb->buffer = ip;
                return ret;
            }
            op += ret;
        }
    }

    /* Zero any unwritten tail on short/truncated input streams */
    if (op < op_end)
        memset(op, 0, (size_t)(op_end - op));

    gb->buffer = ip;
    return 0;
}

size_t ff_snappy_max_compressed_length(size_t source_length)
{
    return 32 + source_length + source_length / 6;
}

static av_always_inline uint32_t snappy_hash4(uint32_t v, int shift)
{
    return (v * 0x1E35A7BDU) >> shift;
}

static av_always_inline uint8_t *snappy_emit_literal(uint8_t *op,
                                                     const uint8_t *lit,
                                                     size_t len)
{
    size_t n = len - 1;

    if (n < 60) {
        *op++ = (uint8_t)(n << 2);
        if (len <= 16) {
            /* Safe: dst has >= 32 bytes slack from max_compressed_length,
             * and callers only invoke fast copy when lit has enough room or exact copy. */
            memcpy(op, lit, len);
            return op + len;
        }
    } else if (n < 256) {
        *op++ = (uint8_t)(60 << 2);
        *op++ = (uint8_t)n;
    } else if (n < 65536) {
        *op++ = (uint8_t)(61 << 2);
        AV_WL16(op, (uint16_t)n);
        op += 2;
    } else if (n < (1u << 24)) {
        *op++ = (uint8_t)(62 << 2);
        AV_WL24(op, (uint32_t)n);
        op += 3;
    } else {
        *op++ = (uint8_t)(63 << 2);
        AV_WL32(op, (uint32_t)n);
        op += 4;
    }

    memcpy(op, lit, len);
    return op + len;
}

static av_always_inline uint8_t *snappy_emit_copy_short(uint8_t *op,
                                                        size_t off,
                                                        size_t len)
{
    if (len <= 11 && off < 2048) {
        *op++ = (uint8_t)(((off >> 8) << 5) | ((len - 4) << 2) | SNAPPY_COPY_1);
        *op++ = (uint8_t)(off & 0xFF);
    } else {
        *op++ = (uint8_t)(((len - 1) << 2) | SNAPPY_COPY_2);
        AV_WL16(op, (uint16_t)off);
        op += 2;
    }
    return op;
}

static av_always_inline uint8_t *snappy_emit_copy(uint8_t *op,
                                                  size_t off,
                                                  size_t len)
{
    while (len >= 68) {
        *op++ = (uint8_t)((63 << 2) | SNAPPY_COPY_2);
        AV_WL16(op, (uint16_t)off);
        op += 2;
        len -= 64;
    }
    if (len > 64) {
        *op++ = (uint8_t)((59 << 2) | SNAPPY_COPY_2);
        AV_WL16(op, (uint16_t)off);
        op += 2;
        len -= 60;
    }
    return snappy_emit_copy_short(op, off, len);
}

static av_always_inline size_t snappy_match_length(const uint8_t *s1,
                                                   const uint8_t *s2,
                                                   const uint8_t *s2_limit)
{
    const uint8_t *start = s2;

    while (s2 + 8 <= s2_limit) {
        uint64_t x = AV_RL64(s1) ^ AV_RL64(s2);
        if (x) {
            s2 += (size_t)(ff_ctzll(x) >> 3);
            return (size_t)(s2 - start);
        }
        s1 += 8;
        s2 += 8;
    }

    while (s2 < s2_limit && *s1 == *s2) {
        s1++;
        s2++;
    }

    return (size_t)(s2 - start);
}

static uint8_t *snappy_compress_block(const uint8_t *src, size_t block_size,
                                      uint8_t *op, uint16_t *table)
{
    int hash_bits = 8;
    int shift;
    const uint8_t *base = src;
    const uint8_t *ip = src;
    const uint8_t *ip_end = src + block_size;
    const uint8_t *next_emit = src;

    if (block_size <= 15)
        return block_size ? snappy_emit_literal(op, src, block_size) : op;

    while (hash_bits < SNAPPY_HASH_MAX && ((size_t)1 << hash_bits) < block_size)
        hash_bits++;

    shift = 32 - hash_bits;
    memset(table, 0, ((size_t)1 << hash_bits) * sizeof(uint16_t));

    {
        const uint8_t *ip_limit = ip_end - 15;
        uint32_t next_hash = snappy_hash4(AV_RN32(++ip), shift);

        for (;;) {
            uint32_t skip = 32;
            const uint8_t *next_ip = ip;
            const uint8_t *candidate;

            do {
                uint32_t hash = next_hash;
                size_t bytes_between = skip >> 5;
                skip++;
                ip = next_ip;
                next_ip = ip + bytes_between;
                if (next_ip > ip_limit)
                    goto emit_remainder;

                next_hash = snappy_hash4(AV_RN32(next_ip), shift);
                candidate = base + table[hash];
                table[hash] = (uint16_t)(ip - base);
            } while (AV_RN32(ip) != AV_RN32(candidate));

            op = snappy_emit_literal(op, next_emit, (size_t)(ip - next_emit));

            for (;;) {
                size_t matched = 4 + snappy_match_length(candidate + 4, ip + 4, ip_end);
                size_t off = (size_t)(ip - candidate);

                ip += matched;
                op = snappy_emit_copy(op, off, matched);
                next_emit = ip;
                if (ip >= ip_limit)
                    goto emit_remainder;

                table[snappy_hash4(AV_RN32(ip - 1), shift)] = (uint16_t)(ip - 1 - base);

                {
                    uint32_t cur_val = AV_RN32(ip);
                    uint32_t cur_hash = snappy_hash4(cur_val, shift);
                    candidate = base + table[cur_hash];
                    table[cur_hash] = (uint16_t)(ip - base);
                    if (cur_val != AV_RN32(candidate))
                        break;
                }
            }

            next_hash = snappy_hash4(AV_RN32(++ip), shift);
        }
    }

emit_remainder:
    if (next_emit < ip_end)
        op = snappy_emit_literal(op, next_emit, (size_t)(ip_end - next_emit));

    return op;
}

int ff_snappy_compress(const uint8_t *src, size_t src_len,
                       uint8_t *dst, size_t *dst_len)
{
    uint16_t hash_table[1 << SNAPPY_HASH_MAX];
    uint8_t *op = dst;
    size_t v = src_len;
    size_t rem = src_len;

    if (!dst || !dst_len || (src_len && !src))
        return AVERROR(EINVAL);

    if (src_len > INT_MAX)
        return AVERROR(EINVAL);

    if (*dst_len < ff_snappy_max_compressed_length(src_len))
        return AVERROR_BUFFER_TOO_SMALL;

    /* Encode uncompressed length as little-endian base-128 varint */
    while (v >= 0x80) {
        *op++ = (uint8_t)(v | 0x80);
        v >>= 7;
    }
    *op++ = (uint8_t)v;

    while (rem > 0) {
        size_t block = rem > SNAPPY_BLOCK_SIZE ? SNAPPY_BLOCK_SIZE : rem;
        op = snappy_compress_block(src, block, op, hash_table);
        src += block;
        rem -= block;
    }

    *dst_len = (size_t)(op - dst);
    return 0;
}
