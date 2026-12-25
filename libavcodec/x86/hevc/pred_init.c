/*
 * SIMD-optimized HEVC intra prediction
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
#include "libavutil/cpu.h"
#include "libavutil/x86/cpu.h"
#include "libavcodec/hevc/pred.h"

#define PRED_PLANAR_FUNC(idx, opt)                                            \
void ff_hevc_pred_planar_ ## idx ## _8_ ## opt(uint8_t *src,                  \
                                               const uint8_t *top,            \
                                               const uint8_t *left,           \
                                               ptrdiff_t stride);

PRED_PLANAR_FUNC(0, ssse3)
PRED_PLANAR_FUNC(1, ssse3)
PRED_PLANAR_FUNC(2, ssse3)
PRED_PLANAR_FUNC(3, ssse3)

#define REF_FILTER_3TAP_FUNC(w, opt)                                          \
void ff_hevc_ref_filter_3tap_ ## w ## x ## w ## _8_ ## opt(                   \
                                               uint8_t *filtered_left,        \
                                               uint8_t *filtered_top,         \
                                               const uint8_t *left,           \
                                               const uint8_t *top, int size);

REF_FILTER_3TAP_FUNC( 8, sse2)
REF_FILTER_3TAP_FUNC(16, sse2)
REF_FILTER_3TAP_FUNC(32, sse2)

#if ARCH_X86_64
void ff_hevc_pred_dc_8_avx2(uint8_t *src, const uint8_t *top,
                            const uint8_t *left, ptrdiff_t stride,
                            int log2_size, int c_idx);
void ff_hevc_pred_dc_10_avx2(uint8_t *src, const uint8_t *top,
                             const uint8_t *left, ptrdiff_t stride,
                             int log2_size, int c_idx);

PRED_PLANAR_FUNC(0, avx2)
PRED_PLANAR_FUNC(1, avx2)
PRED_PLANAR_FUNC(2, avx2)
PRED_PLANAR_FUNC(3, avx2)

#define PRED_PLANAR10_FUNC(idx, opt)                                          \
void ff_hevc_pred_planar_ ## idx ## _10_ ## opt(uint8_t *src,                 \
                                                const uint8_t *top,           \
                                                const uint8_t *left,          \
                                                ptrdiff_t stride);

PRED_PLANAR10_FUNC(0, avx2)
PRED_PLANAR10_FUNC(1, avx2)
PRED_PLANAR10_FUNC(2, avx2)
PRED_PLANAR10_FUNC(3, avx2)

#define PRED_ANGULAR_FUNC(idx, bd, opt)                                       \
void ff_hevc_pred_angular_ ## idx ## _ ## bd ## _ ## opt(uint8_t *src,        \
                                                         const uint8_t *top,  \
                                                         const uint8_t *left, \
                                                         ptrdiff_t stride,    \
                                                         int c_idx, int mode);

PRED_ANGULAR_FUNC(0,  8, avx2)
PRED_ANGULAR_FUNC(1,  8, avx2)
PRED_ANGULAR_FUNC(2,  8, avx2)
PRED_ANGULAR_FUNC(3,  8, avx2)
PRED_ANGULAR_FUNC(0, 10, avx2)
PRED_ANGULAR_FUNC(1, 10, avx2)
PRED_ANGULAR_FUNC(2, 10, avx2)
PRED_ANGULAR_FUNC(3, 10, avx2)

#define REF_FILTER_3TAP10_FUNC(w, opt)                                        \
void ff_hevc_ref_filter_3tap_ ## w ## x ## w ## _10_ ## opt(                  \
                                               uint8_t *filtered_left,        \
                                               uint8_t *filtered_top,         \
                                               const uint8_t *left,           \
                                               const uint8_t *top, int size);

REF_FILTER_3TAP10_FUNC( 8, avx2)
REF_FILTER_3TAP10_FUNC(16, avx2)
REF_FILTER_3TAP10_FUNC(32, avx2)

void ff_hevc_ref_filter_strong_8_avx2(uint8_t *filtered_top, uint8_t *left,
                                      const uint8_t *top);
void ff_hevc_ref_filter_strong_10_avx2(uint8_t *filtered_top, uint8_t *left,
                                       const uint8_t *top);
#endif

av_cold void ff_hevc_pred_init_x86(HEVCPredContext *hpc, int bit_depth)
{
    int cpu_flags = av_get_cpu_flags();

    if (bit_depth == 8) {
        if (EXTERNAL_SSE2(cpu_flags)) {
            hpc->ref_filter_3tap[0] = ff_hevc_ref_filter_3tap_8x8_8_sse2;
            hpc->ref_filter_3tap[1] = ff_hevc_ref_filter_3tap_16x16_8_sse2;
            hpc->ref_filter_3tap[2] = ff_hevc_ref_filter_3tap_32x32_8_sse2;
        }
        if (EXTERNAL_SSSE3(cpu_flags)) {
            hpc->pred_planar[0] = ff_hevc_pred_planar_0_8_ssse3;
            hpc->pred_planar[1] = ff_hevc_pred_planar_1_8_ssse3;
            hpc->pred_planar[2] = ff_hevc_pred_planar_2_8_ssse3;
            hpc->pred_planar[3] = ff_hevc_pred_planar_3_8_ssse3;
        }
#if ARCH_X86_64
        if (EXTERNAL_AVX2_FAST(cpu_flags)) {
            hpc->pred_dc            = ff_hevc_pred_dc_8_avx2;
            hpc->pred_planar[0]     = ff_hevc_pred_planar_0_8_avx2;
            hpc->pred_planar[1]     = ff_hevc_pred_planar_1_8_avx2;
            hpc->pred_planar[2]     = ff_hevc_pred_planar_2_8_avx2;
            hpc->pred_planar[3]     = ff_hevc_pred_planar_3_8_avx2;
            hpc->pred_angular[0]    = ff_hevc_pred_angular_0_8_avx2;
            hpc->pred_angular[1]    = ff_hevc_pred_angular_1_8_avx2;
            hpc->pred_angular[2]    = ff_hevc_pred_angular_2_8_avx2;
            hpc->pred_angular[3]    = ff_hevc_pred_angular_3_8_avx2;
            hpc->ref_filter_strong  = ff_hevc_ref_filter_strong_8_avx2;
        }
#endif
    } else if (bit_depth == 10) {
#if ARCH_X86_64
        if (EXTERNAL_AVX2_FAST(cpu_flags)) {
            hpc->pred_dc            = ff_hevc_pred_dc_10_avx2;
            hpc->pred_planar[0]     = ff_hevc_pred_planar_0_10_avx2;
            hpc->pred_planar[1]     = ff_hevc_pred_planar_1_10_avx2;
            hpc->pred_planar[2]     = ff_hevc_pred_planar_2_10_avx2;
            hpc->pred_planar[3]     = ff_hevc_pred_planar_3_10_avx2;
            hpc->pred_angular[0]    = ff_hevc_pred_angular_0_10_avx2;
            hpc->pred_angular[1]    = ff_hevc_pred_angular_1_10_avx2;
            hpc->pred_angular[2]    = ff_hevc_pred_angular_2_10_avx2;
            hpc->pred_angular[3]    = ff_hevc_pred_angular_3_10_avx2;
            hpc->ref_filter_3tap[0] = ff_hevc_ref_filter_3tap_8x8_10_avx2;
            hpc->ref_filter_3tap[1] = ff_hevc_ref_filter_3tap_16x16_10_avx2;
            hpc->ref_filter_3tap[2] = ff_hevc_ref_filter_3tap_32x32_10_avx2;
            hpc->ref_filter_strong  = ff_hevc_ref_filter_strong_10_avx2;
        }
#endif
    }
}
