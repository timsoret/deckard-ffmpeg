# Upstreaming Standalone Patches to VideoLAN `dav2d`

All **7 standalone patches** in `patches/dav2d/` are licensed under **BSD 2-Clause** (matching upstream [`videolan/dav2d`](https://code.videolan.org/videolan/dav2d)), target clean upstream commit `3a55fdf`, apply cleanly in order (`7/7` `git apply --check`), pass `dav2d`'s full unmodified `checkasm` suite across multiple random seeds (both Linux x86-64 GCC-13 and macOS Apple Silicon M1 Clang), pass full AddressSanitizer + LeakSanitizer + UBSan (`0` errors, `0` leaks), and decode real AV2 v1.0.0 conformance bitstreams from `videolan/dav2d-test-data` with **100% SHA-256 bit-exact parity** against stock `dav2d 3a55fdf`.

## Verified End-to-End Real AV2 Bitstream Impact (Stock `dav2d 3a55fdf` vs Patch Series)

Controlled A/B (`dav2d --muxer null --threads 1`, identical compiler & build flags, zero PGO, 9-run Linux / 11-run Windows medians, SHA-256 bit-exact):

| Conformance Bitstream (`videolan/dav2d-test-data`) | Platform / Compiler | Stock `dav2d 3a55fdf` | With Patches `0001`–`0007` | End-to-End Speedup |
|---|---|---:|---:|---:|
| `avm.flower.352x288.l10.422.10bit.tools.obu` (10-bit HDR 4:2:2, 10f) | Linux GCC-13 (`Intel Xeon 6975P-C`) | `86.5 ms` | **`28.5 ms`** | **`3.03x`** |
| `avm.flower.352x288.l10.422.10bit.tools.obu` (10-bit HDR 4:2:2, 10f) | Win64 MSVC (`Intel Core i7-7800X`) | `166.4 ms` | **`49.2 ms`** | **`3.38x`** |
| `avm.flower.352x288.l3.444.10bit.tools.obu` (10-bit HDR 4:4:4, 3f) | Linux GCC-13 (`Intel Xeon 6975P-C`) | `33.2 ms` | **`15.1 ms`** | **`2.21x`** |
| `avm.flower.352x288.l3.444.10bit.tools.obu` (10-bit HDR 4:4:4, 3f) | Win64 MSVC (`Intel Core i7-7800X`) | `66.4 ms` | **`32.2 ms`** | **`2.06x`** |

All 4 conformance bitstreams (`8-bit 4:2:0`, `10-bit 4:2:2`, `10-bit 4:4:4`, `12-bit + film grain`) verified SHA-256 bit-exact against unmodified `dav2d 3a55fdf` in GitHub Actions CI Run [`#73`](https://github.com/timsoret/deckard-ffmpeg/actions/runs/50188790302) (4/4 jobs green: Linux x86-64 GCC, Linux TSan + ASan/LSan/UBSan, macOS Apple Silicon M1, Windows x64 MSVC).

## Recommended VideoLAN GitLab Merge Request Split (6 Focused MRs)

Submitting small, self-contained, single-topic Merge Requests makes review fast for VideoLAN maintainers. Submit in this order:

| MR | Branch Name | Patch(es) | Summary | Verified `checkasm --bench` Speedup vs C |
|---|---|---|---|---|
| **MR 1** | `fix/checkasm-lr-16bpc-top` | `0005-checkasm-fix-looprestoration-16bpc-top-init.patch` | Bugfix: fixes 16bpc byte-vs-pixel `top_stride` offset, uninitialized `LR_HAVE_TOP` rows (0..1 / all rows for 422 & 444), and 4-vs-6-row `top` buffer size in `tests/checkasm/looprestoration.c` | Unblocks clean 16bpc Wiener `checkasm` & fixes 16bpc stack OOB write |
| **MR 2** | `x86/ccso16-avx2` | `0001-x86-ccso16-avx2.patch` | x86-64 AVX2 for all 10 10/12-bit CCSO kernels (`prep_{444,422,420}_{bo,clf}` + `add_{444,422,420}`) | **`8.08x - 40.88x`** Linux GCC-13 Xeon 6975P-C (`11.60x - 62.15x` Win64 Skylake-X) |
| **MR 3** | `x86/gdf16-avx2` | `0002-x86-gdf16-add-avx2.patch` + `0004-x86-gdf16-prep-avx2.patch` | x86-64 AVX2 for 10/12-bit `gdf_add_16bpc` and `gdf_prep_16bpc` (reuses 10-bit normalized GDF core with runtime right-shift) | **`11.06x`** `gdf_add`, **`14.13x`** `gdf_prep` Xeon (`37.9x - 48.8x` / `26.3x - 31.5x` Skylake-X) |
| **MR 4** | `x86/wiener16-avx2` | `0006-x86-wiener16-avx2.patch` *(depends on MR 1)* | x86-64 AVX2 for all 7 10/12-bit Wiener loop-restoration functions (`ns_wiener_single`, `ns_wiener_multi`, `pc_wiener`, `wiener_uv_chroma`, `wiener_uv_luma_{420,422,444}`) + AVX2 2x2 features & 2:1 luma downsampling | **`5.48x - 9.58x`** Xeon 6975P-C (`6.98x - 21.91x` Win64 Skylake-X) |
| **MR 5** | `arm64/ccso-neon` | `0003-arm64-ccso-neon.patch` | AArch64 NEON for all 18 8-bit & 10/12-bit CCSO kernels | **`4.81x - 21.99x`** (8-bit) & **`4.47x - 18.75x`** (10/12-bit) Apple Silicon M1 |
| **MR 6** | `arm64/stx-neon` | `0007-arm64-stx-neon.patch` | AArch64 NEON for all 4 secondary transforms (`stx4`, `stx8` for 8-bit & 10/12-bit, all 16 transpose/packing configs) | **`2.48x - 3.97x`** (8-bit) & **`1.80x - 5.42x`** (10/12-bit) Apple Silicon M1 |

## Step-by-Step Submission Commands (`code.videolan.org`)

1. Fork [`https://code.videolan.org/videolan/dav2d`](https://code.videolan.org/videolan/dav2d) under your VideoLAN GitLab account (e.g. `https://code.videolan.org/<your-handle>/dav2d.git`).
2. Clone upstream and check out a clean branch per MR:

```bash
git clone https://code.videolan.org/videolan/dav2d.git dav2d-upstream
cd dav2d-upstream
git remote add fork git@code.videolan.org:<your-handle>/dav2d.git

# Example — MR 1 (checkasm 16bpc bugfix, tiny 13-line diff, fast merge):
git checkout -b fix/checkasm-lr-16bpc-top origin/master
git am -s /path/to/deckard-ffmpeg/patches/dav2d/0005-checkasm-fix-looprestoration-16bpc-top-init.patch
meson setup build --buildtype=release -Dtrim_dsp=false -Denable_tests=true
ninja -C build tests/checkasm && ./build/tests/checkasm --test=looprestoration_16bpc 1
git push -u fork fix/checkasm-lr-16bpc-top

# Example — MR 2 (x86-64 AVX2 10/12-bit CCSO):
git checkout -b x86/ccso16-avx2 origin/master
git am -s /path/to/deckard-ffmpeg/patches/dav2d/0001-x86-ccso16-avx2.patch
ninja -C build tests/checkasm && ./build/tests/checkasm --test=ccso_16bpc --bench --duration=50000 1
git push -u fork x86/ccso16-avx2

# Example — MR 3 (x86-64 AVX2 10/12-bit GDF prep + add):
git checkout -b x86/gdf16-avx2 origin/master
git am -s /path/to/deckard-ffmpeg/patches/dav2d/0002-x86-gdf16-add-avx2.patch
git am -s /path/to/deckard-ffmpeg/patches/dav2d/0004-x86-gdf16-prep-avx2.patch
ninja -C build tests/checkasm && ./build/tests/checkasm --test=looprestoration_16bpc --function="gdf_*" --bench --duration=50000 1
git push -u fork x86/gdf16-avx2

# Example — MR 4 (x86-64 AVX2 10/12-bit Wiener, stacked on MR 1):
git checkout -b x86/wiener16-avx2 fix/checkasm-lr-16bpc-top
git am -s /path/to/deckard-ffmpeg/patches/dav2d/0006-x86-wiener16-avx2.patch
ninja -C build tests/checkasm && ./build/tests/checkasm --test=looprestoration_16bpc --bench --duration=50000 1
git push -u fork x86/wiener16-avx2

# Example — MR 5 (ARM64 NEON 8/10/12-bit CCSO):
git checkout -b arm64/ccso-neon origin/master
git am -s /path/to/deckard-ffmpeg/patches/dav2d/0003-arm64-ccso-neon.patch
git push -u fork arm64/ccso-neon

# Example — MR 6 (ARM64 NEON 8/10/12-bit STX):
git checkout -b arm64/stx-neon origin/master
git am -s /path/to/deckard-ffmpeg/patches/dav2d/0007-arm64-stx-neon.patch
git push -u fork arm64/stx-neon
```

> Note: Check if upstream `master` has moved past `3a55fdf` before pushing; if `src/meson.build` has a trivial context conflict, run `git rebase origin/master` and re-run `checkasm` across seeds `1..10` before opening the MR.

## Ready-to-Paste GitLab MR Descriptions

### MR 1 Title: `checkasm/looprestoration: fix 16bpc top buffer initialization and size`
```markdown
When testing 16bpc Wiener loop-restoration SIMD implementations, `checkasm` failed on `LR_HAVE_TOP` edge combinations due to two buffer bugs in `tests/checkasm/looprestoration.c`:

1. `check_wiener_uv_luma`, `check_wiener_single`, and `check_wiener_multi` offset `top` by byte stride (`top_stride`) instead of pixel stride (`PXSTRIDE(top_stride)`) and skipped rows `0..1` (or initialized `2 * ss_ver == 0` rows for 4:2:2 / 4:4:4). On 16bpc this both leaves `LR_HAVE_TOP` rows uninitialized (containing out-of-range garbage > `bitdepth_max`) and writes 2 rows past the end of the 6-row `top` buffer.
2. `check_wiener_pretrained` declared `PIXEL_RECT(top, 64, 4)` even though `LR_HAVE_TOP_INTEGRATED` reads rows `2..5` (6 rows total).

Initializing all 6 rows from `top - 4` (matching `check_gdf_prep`) fixes both issues cleanly for 8bpc and 16bpc.

Verified with full `checkasm` across seeds 1..20 on Linux x86-64 GCC-13, macOS Apple Silicon M1, and Windows x64 MSVC, plus ASan/LSan/UBSan.
```

### MR 2–4 Template (x86-64 AVX2 10/12-bit HDR CCSO / GDF / Wiener)
```markdown
Adds x86-64 AVX2 implementations for 10/12-bit HDR AV2 DSP kernels that currently fall back to scalar C in `dav2d`.

- License: BSD 2-Clause
- Verification:
  - Full `checkasm` passes across multiple random seeds on Linux x86-64 GCC-13 (`Intel Xeon 6975P-C`) and Windows x64 MSVC (`Intel Core i7-7800X`).
  - Zero ASan / LSan / UBSan errors across 8-bit, 10-bit 4:2:2, 10-bit 4:4:4, and 12-bit film-grain conformance bitstreams from `videolan/dav2d-test-data`.
  - 100% SHA-256 bit-exact decoded YUV output vs unmodified `dav2d`.
- Benchmarks (`checkasm --bench --duration=50000 1`, zero PGO): see full cycle tables in commit message and `patches/dav2d/README.md`.
- Combined end-to-end 10-bit HDR decode speedup (`dav2d --muxer null --threads 1`):
  - `avm.flower.352x288.l10.422.10bit.tools.obu`: `86.5 ms -> 28.5 ms` (**3.03x** on Linux GCC-13 Xeon 6975P-C; `166.4 ms -> 49.2 ms`, **3.38x** on Win64 MSVC Skylake-X)
  - `avm.flower.352x288.l3.444.10bit.tools.obu`: `33.2 ms -> 15.1 ms` (**2.21x** on Linux GCC-13 Xeon 6975P-C; `66.4 ms -> 32.2 ms`, **2.06x** on Win64 MSVC Skylake-X)
```

### MR 5–6 Template (AArch64 NEON CCSO / STX)
```markdown
Adds AArch64 NEON implementations for AV2 CCSO (all 18 8-bit and 10/12-bit kernels) / Secondary Transforms (`stx4` and `stx8` for both 8-bit and 10/12-bit, all 16 transpose/packing configs), replacing the scalar C fallbacks on ARM64 / Apple Silicon.

- License: BSD 2-Clause
- ABI / Darwin compliance: zero callee-saved register clobbers (`v8..v15`, `x19..x28`), `x18` untouched, strictly consecutive `ld1`/`ld2` register lists, 16-byte aligned SP.
- Verification on Apple Silicon M1 (`macos-15`, Apple Clang `-O3`):
  - Full `checkasm` passes across seeds 1..3.
  - 100% SHA-256 bit-exact decode on 8-bit and 10-bit 4:2:2 `dav2d-test-data` conformance bitstreams vs unmodified `dav2d`.
  - CCSO NEON: `4.81x - 21.99x` (8-bit) and `4.47x - 18.75x` (10/12-bit).
  - STX NEON: `2.48x - 3.97x` (8-bit) and `1.80x - 5.42x` (10/12-bit).
```
