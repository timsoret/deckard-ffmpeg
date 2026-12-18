# Wave-1 Upstream Submission Launch Kit (FFmpeg, VideoLAN `dav1d`, VideoLAN `dav2d`)

All 14 patches in Wave 1 have been verified to apply **100% cleanly** on live upstream `master`/`main` trees (tested `2026-12-18`), pass unmodified upstream `checkasm` + FATE (`3,110/3,110`) + ASan/LSan/UBSan (`0` leaks), and are stripped of any marketing language so upstream maintainers can review them purely on technical merit.

| Upstream Repo | Verified Upstream HEAD | Target Forge | Ready Patches |
|---|---|---|---|
| **FFmpeg** (`git.ffmpeg.org/ffmpeg.git`) | `origin/master` (`3f04372a0b`) | `https://code.ffmpeg.org/FFmpeg/FFmpeg` (Forgejo PRs) or `ffmpeg-devel` | 4 standalone PRs (`0001`, `0019`, `0006`, `0005` without `checkasm` edit) |
| **VideoLAN `dav1d`** (`code.videolan.org/videolan/dav1d.git`) | `origin/master` (`cb287e947e`) | `https://code.videolan.org/videolan/dav1d/-/merge_requests` | 3 standalone MRs (`0003`, `0004`, `0009`) |
| **VideoLAN `dav2d`** (`code.videolan.org/videolan/dav2d.git`) | `origin/main` (`7fa18b20a6`) | `https://code.videolan.org/videolan/dav2d/-/merge_requests` | 5 MRs / 7 patches (`0005`, `0001`, `0003`, `0007`, `0002`+`0004`+`0006`) |

See [`UPSTREAMING.md`](UPSTREAMING.md), [`patches/dav1d/README.md`](../dav1d/README.md), and [`patches/dav2d/UPSTREAMING.md`](../dav2d/UPSTREAMING.md) for the complete 43-patch catalog.

## Wave-1 Priority Queue

1. **FFmpeg PR #1 — `swscale/x86/output: fix AVX2 yuv2nv{12,21}cX dither/overrun and widen to 16-wide YMM`** (`0001-swscale-x86-fix-yuv2nv12cX-avx2-dither-and-overrun.patch`): Fixes genuine upstream `±1` UV dither-order bug + non-mod-16 tail OOB write AND widens to 16-wide YMM (`3.14x–4.10x` checkasm, `1.85x` E2E, `0` diffs vs C, `0` OOB).
2. **FFmpeg PR #2 — `avfilter/x86/vf_gblur: interleave 8 vertical strips in AVX2/AVX-512 and optimize AVX2 horiz_slice`** (`0019-x86-vf-gblur-avx2-avx512-8strip-verti-horiz.patch`): `4.70x–16.07x` AVX2 / `2.73x–6.09x` AVX-512; literal `0-ULP` (`memcmp == 0`) proven across the 8-strip main loop via `bench/test_gblur_0ulp.c`; `horiz_slice_avx2` `max_ulp=4` (`9.155e-05` vs `1e-2` tolerance).
3. **FFmpeg PR #3 — `avcodec/x86/h2656_sao: optimize 8/10/12-bit AVX2 SAO band and edge filters`** (`0006-x86-h2656_sao-optimize-avx2-8-10-12bit-sao-vpshufb.patch`): `1.4x–3.81x` AVX2 across HEVC & VVC SAO band/edge (`+1.3%–6.8%` real 4K60 HEVC 1T Zero-PGO decode, `0` regressions).
4. **FFmpeg PR #4 — `avcodec/aarch64: add 10/12-bit ProRes NEON IDCT and swscale P010LE input`** (`0005-aarch64-neon-prores-10-12bit-idct-and-p010-input.patch`, omitting `tests/checkasm/proresdsp.c` hunk for upstream `master`): `3.10x–3.67x` (10-bit) and `2.40x–2.78x` (12-bit) vs C on Apple Silicon where upstream has zero NEON assembly.
5. **VideoLAN `dav1d` MR #1 & MR #2 — Same-ISA AVX2-vs-AVX2 `resize` (`3.96x–4.83x`) & `lf_mask` (`1.10x–4.17x`)** (`patches/dav1d/0003`, `0004`, plus ARM64 `0009` `wiener16`).
6. **VideoLAN `dav2d` MR #1–#5 — 16bpc `checkasm` OOB Bugfix + Missing 10/12-bit HDR AVX2 (`ccso16`, `gdf16`, `wiener16`) & ARM64 NEON (`ccso`, `stx`)** (`patches/dav2d/0001`..`0007`, delivering `3.03x–3.38x` real 10-bit HDR AV2 decode).
