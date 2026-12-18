# Deckard FFmpeg `dav2d` SIMD Patch Series (BSD-2-Clause)

Target upstream base: [`videolan/dav2d`](https://code.videolan.org/videolan/dav2d) commit `3a55fdf` (BSD 2-Clause).
All **7 patches** are strictly AV2 v1.0.0 bitstream-conformant, licensed under BSD 2-Clause to match upstream `dav2d`, ready for upstream VideoLAN Merge Requests ([`UPSTREAMING.md`](UPSTREAMING.md)), and verified across 4 CI platforms (Run [`#73`](https://github.com/timsoret/deckard-ffmpeg/actions/runs/50188790302): Linux x86-64 GCC-13, Linux TSan + ASan/LSan/UBSan, macOS Apple Silicon M1, Windows x64 MSVC) with full `checkasm` across multiple seeds and **100% SHA-256 bit-exact parity** on real conformance bitstreams from `videolan/dav2d-test-data`.

## End-to-End Real 10-bit HDR AV2 Decode Speedup (Stock `dav2d 3a55fdf` vs Deckard Wave 2)

Controlled A/B (`dav2d --muxer null --threads 1`, identical compiler & build flags, zero PGO, SHA-256 bit-exact):

| Conformance Bitstream (`videolan/dav2d-test-data`) | Platform | Stock `dav2d 3a55fdf` | Deckard (`0001`–`0007`) | End-to-End Speedup |
|---|---|---:|---:|---:|
| `avm.flower.352x288.l10.422.10bit.tools.obu` (10-bit 4:2:2, all tools) | Linux GCC-13 (`Intel Xeon 6975P-C`) | `86.5 ms` | **`28.5 ms`** | **`3.03x`** |
| `avm.flower.352x288.l10.422.10bit.tools.obu` (10-bit 4:2:2, all tools) | Win64 MSVC (`Intel Core i7-7800X`) | `166.4 ms` | **`49.2 ms`** | **`3.38x`** |
| `avm.flower.352x288.l3.444.10bit.tools.obu` (10-bit 4:4:4, all tools) | Linux GCC-13 (`Intel Xeon 6975P-C`) | `33.2 ms` | **`15.1 ms`** | **`2.21x`** |
| `avm.flower.352x288.l3.444.10bit.tools.obu` (10-bit 4:4:4, all tools) | Win64 MSVC (`Intel Core i7-7800X`) | `66.4 ms` | **`32.2 ms`** | **`2.06x`** |

## Patch Inventory (7 Patches — 53 Accelerated Kernels + 1 Upstream `checkasm` Bugfix)

| # | Patch | Arch / Bitdepth | Kernels Accelerated | Verified Speedup vs Upstream C (`checkasm`, Zero PGO) |
|---|---|---|---|---|
| 0001 | `0001-x86-ccso16-avx2.patch` | x86-64 AVX2 (10/12-bit HDR) | All 10 16bpc CCSO kernels (`prep_{444,422,420}_{bo,clf}`, `add_{444,422,420}`) | **`8.08x - 40.88x`** Linux Xeon 6975P-C (`11.60x - 62.15x` Win64 Skylake-X) |
| 0002 | `0002-x86-gdf16-add-avx2.patch` | x86-64 AVX2 (10/12-bit HDR) | `gdf_add_16bpc` | **`11.06x`** Linux Xeon 6975P-C (`37.90x - 48.82x` Win64 Skylake-X) |
| 0003 | `0003-arm64-ccso-neon.patch` | AArch64 NEON (8/10/12-bit) | All 18 CCSO kernels (`prep` BO/CLF & `add`, 8bpc & 16bpc) | **`4.81x - 21.99x`** (8-bit) & **`4.47x - 18.75x`** (10/12-bit HDR) Apple M1 |
| 0004 | `0004-x86-gdf16-prep-avx2.patch` | x86-64 AVX2 (10/12-bit HDR) | `gdf_prep_16bpc` | **`14.13x`** Linux Xeon 6975P-C (`26.27x - 31.45x` Win64 Skylake-X) |
| 0005 | `0005-checkasm-fix-looprestoration-16bpc-top-init.patch` | All arches (`checkasm`) | Upstream bugfix: fixes 16bpc `top` stride/init & 4-vs-6-row buffer in `tests/checkasm/looprestoration.c` | Fixes uninitialized `LR_HAVE_TOP` reads & 16bpc stack OOB write |
| 0006 | `0006-x86-wiener16-avx2.patch` | x86-64 AVX2 (10/12-bit HDR) | All 7 16bpc Wiener kernels (`ns_wiener_single`, `ns_wiener_multi`, `pc_wiener`, `wiener_uv_chroma`, `wiener_uv_luma_{420,422,444}`) | **`5.48x - 9.58x`** Linux Xeon 6975P-C (`6.98x - 21.91x` Win64 Skylake-X) |
| 0007 | `0007-arm64-stx-neon.patch` | AArch64 NEON (8/10/12-bit) | All 4 secondary transforms (`stx4`, `stx8` for 8bpc & 16bpc; 16 transpose/packing configs) | **`2.48x - 3.97x`** (8-bit) & **`1.80x - 5.42x`** (10/12-bit HDR) Apple M1 |

## Verified Cross-Platform `checkasm` Tables (CI Run `#73` + Local Skylake-X)

### x86-64 AVX2 10/12-bit HDR (`dav2d 3a55fdf`, `--duration=50000`, Zero PGO)

| Kernel (`16bpc`) | Linux GCC-13 (`Intel Xeon 6975P-C`) | Win64 MSVC (`Intel Core i7-7800X`) |
|---|---:|---:|
| `ccso_prep_420_clf_16bpc_avx2` | **`40.88x`** (`48.2`) | **`62.15x`** |
| `ccso_prep_444_clf_16bpc_avx2` | **`28.89x`** (`122.6`) | **`35.63x`** |
| `ccso_prep_422_clf_16bpc_avx2` | **`26.02x`** (`95.9`) | **`35.01x`** |
| `ccso_prep_444_bo_16bpc_avx2` | **`24.64x`** (`44.1`) | **`28.50x`** |
| `gdf_prep_16bpc_avx2` | **`14.13x`** (`30563.3`) | **`26.27x - 31.45x`** (`50158.1`) |
| `gdf_add_16bpc_avx2` | **`11.06x`** (`862.2`) | **`37.90x - 48.82x`** (`1340.4`) |
| `ccso_prep_422_bo_16bpc_avx2` | **`9.98x`** (`49.3`) | **`16.10x`** |
| `wiener_uv_luma_444_16bpc_avx2` | **`9.58x`** (`4506.8`) | **`9.41x - 9.52x`** (`9439.1`) |
| `ccso_prep_420_bo_16bpc_avx2` | **`9.45x`** (`24.4`) | **`15.42x`** |
| `wiener_uv_luma_422_16bpc_avx2` | **`9.21x`** (`2335.2`) | **`7.76x`** (`6121.2`) |
| `wiener_single_16bpc_avx2` | **`8.34x`** (`8579.4`) | **`21.55x - 21.91x`** (`15884.7`) |
| `ccso_add_420_16bpc_avx2` | **`8.14x`** (`39.0`) | **`11.60x`** |
| `wiener_uv_luma_420_16bpc_avx2` | **`8.13x`** (`1355.3`) | **`7.37x`** (`3754.5`) |
| `ccso_add_422_16bpc_avx2` | **`8.11x`** (`78.0`) | **`11.67x`** |
| `ccso_add_444_16bpc_avx2` | **`8.08x`** (`154.2`) | **`11.71x`** |
| `wiener_multi_user_16bpc_avx2` | **`6.49x`** (`15529.2`) | **`14.49x - 16.62x`** (`30273.1`) |
| `wiener_multi_pretrained_16bpc_avx2` | **`6.42x`** (`13443.5`) | **`6.98x - 9.04x`** (`28880.5`) |
| `wiener_uv_chroma_16bpc_avx2` | **`5.48x`** (`1574.7`) | **`7.37x - 8.89x`** (`3496.6`) |

### Apple Silicon M1 ARM64 NEON (`macos-15` CI Run `#73`, Apple Clang `-O3`, `--duration=50000`)

#### Secondary Transforms (`stx4` & `stx8`, 8-bit & 10/12-bit HDR — 16/16 Faster)

| Kernel (`stx`) | Deckard NEON | Speedup vs C |
|---|---:|---:|
| `stx4_tp1_pck0_16bpc_neon` | **`9.1`** | **`5.42x`** |
| `stx4_tp0_pck0_16bpc_neon` | **`9.8`** | **`4.41x`** |
| `stx8_tp0_pck0_16bpc_neon` | **`68.1`** | **`4.29x`** |
| `stx8_tp0_pck1_8bpc_neon` | **`39.9`** | **`3.97x`** |
| `stx8_tp1_pck1_8bpc_neon` | **`37.8`** | **`3.57x`** |
| `stx4_tp1_pck1_8bpc_neon` | **`4.8`** | **`3.49x`** |
| `stx8_tp1_pck0_16bpc_neon` | **`69.4`** | **`3.30x`** |
| `stx4_tp0_pck0_8bpc_neon` | **`8.7`** | **`3.11x`** |
| `stx8_tp1_pck0_8bpc_neon` | **`36.4`** | **`2.85x`** |
| `stx4_tp1_pck1_16bpc_neon` | **`8.2`** | **`2.81x`** |
| `stx4_tp0_pck1_8bpc_neon` | **`6.1`** | **`2.62x`** |
| `stx8_tp0_pck0_8bpc_neon` | **`36.3`** | **`2.56x`** |
| `stx8_tp0_pck1_16bpc_neon` | **`44.7`** | **`2.54x`** |
| `stx4_tp1_pck0_8bpc_neon` | **`7.8`** | **`2.48x`** |
| `stx4_tp0_pck1_16bpc_neon` | **`9.4`** | **`2.33x`** |
| `stx8_tp1_pck1_16bpc_neon` | **`43.3`** | **`1.80x`** |

#### CCSO (8-bit & 10/12-bit HDR — 18/18 Faster)

| Kernel (`ccso`) | Deckard NEON | Speedup vs C |
|---|---:|---:|
| `ccso_prep_444_bo_8bpc_neon` | **`6.3`** | **`21.99x`** |
| `ccso_prep_420_clf_8bpc_neon` | **`35.6`** | **`19.60x`** |
| `ccso_prep_420_clf_16bpc_neon` | **`41.4`** | **`18.75x`** |
| `ccso_prep_420_bo_8bpc_neon` | **`3.7`** | **`13.14x`** |
| `ccso_prep_444_bo_16bpc_neon` | **`9.1`** | **`12.70x`** |
| `ccso_prep_444_clf_16bpc_neon` | **`97.8`** | **`11.42x`** |
| `ccso_prep_422_clf_8bpc_neon` | **`69.5`** | **`11.21x`** |
| `ccso_prep_422_bo_8bpc_neon` | **`8.0`** | **`10.61x`** |
| `ccso_prep_422_clf_16bpc_neon` | **`87.6`** | **`9.27x`** |
| `ccso_prep_444_clf_8bpc_neon` | **`122.9`** | **`8.54x`** |
| `ccso_add_444_8bpc_neon` | **`37.3`** | **`8.19x`** |
| `ccso_add_420_8bpc_neon` | **`8.8`** | **`7.35x`** |
| `ccso_prep_420_bo_16bpc_neon` | **`6.8`** | **`5.78x`** |
| `ccso_prep_422_bo_16bpc_neon` | **`13.3`** | **`5.75x`** |
| `ccso_add_422_8bpc_neon` | **`17.3`** | **`4.81x`** |
| `ccso_add_444_16bpc_neon` | **`47.7`** | **`4.69x`** |
| `ccso_add_422_16bpc_neon` | **`24.8`** | **`4.53x`** |
| `ccso_add_420_16bpc_neon` | **`12.4`** | **`4.47x`** |
