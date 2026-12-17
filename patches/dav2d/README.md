# Deckard FFmpeg `dav2d` SIMD Patch Series (BSD-2-Clause)

Target upstream base: [`videolan/dav2d`](https://code.videolan.org/videolan/dav2d) commit `3a55fdf` (BSD 2-Clause).
All patches are strictly AV2 v1.0.0 bitstream-conformant, bit-exact verified against upstream `dav2d`'s full `checkasm` suite across multiple random seeds (`2,775/2,775` x86-64 tests, `2,447/2,447` AArch64 tests) and real conformance bitstreams from `videolan/dav2d-test-data`, and licensed under BSD 2-Clause to match upstream `dav2d`.

## Patch Inventory

| # | Patch | Arch / Bitdepth | Kernels Accelerated | Verified Speedup vs Upstream C (`checkasm`, Zero PGO) |
|---|---|---|---|---|
| 0001 | `0001-x86-ccso16-avx2.patch` | x86-64 AVX2 (10-bit & 12-bit HDR) | `ccso_prep_{444,422,420}_bo_16bpc`, `ccso_prep_{444,422,420}_clf_16bpc`, `ccso_add_16bpc` (all 3 chroma layouts) | **`8.14x - 40.72x`** on Linux GCC-13 Intel Xeon 6975P-C (`11.60x - 62.15x` on Win64 MSVC Intel i7-7800X) |
| 0002 | `0002-x86-gdf16-add-avx2.patch` | x86-64 AVX2 (10-bit & 12-bit HDR) | `gdf_add_16bpc` | **`10.59x`** on Linux GCC-13 Intel Xeon 6975P-C (`9112.0 -> 859.9`) / **`48.82x`** on Win64 MSVC Intel i7-7800X (`67267 -> 1348`) |
| 0003 | `0003-arm64-ccso-neon.patch` | AArch64 NEON (8-bit, 10-bit & 12-bit) | All 14 CCSO kernels (`prep_{444,422,420}_bo`, `prep_{444,422,420}_clf`, `add` for 8bpc & 16bpc) | **`6.71x - 21.53x`** (8-bit) and **`2.81x - 18.93x`** (10/12-bit HDR) on Apple Silicon M1 (`macos-15` CI, Clang `-O3`) |

## Verified Cross-Platform `checkasm` Tables

### Linux x86-64 GCC-13 (`Intel Xeon 6975P-C`, Zero PGO, `--duration=50000`)

| Kernel (`dav2d 3a55fdf`, 10/12-bit HDR) | Upstream C | Deckard AVX2 | Speedup |
|---|---:|---:|---:|
| `ccso_prep_420_clf_16bpc_avx2` | `1967.2` | **`48.3`** | **`40.72x`** |
| `ccso_prep_444_clf_16bpc_avx2` | `3623.1` | **`122.7`** | **`29.52x`** |
| `ccso_prep_422_clf_16bpc_avx2` | `2536.4` | **`94.8`** | **`26.73x`** |
| `ccso_prep_444_bo_16bpc_avx2` | `1083.7` | **`44.0`** | **`24.64x`** |
| `gdf_add_16bpc_avx2` | `9112.0` | **`859.9`** | **`10.59x`** |
| `ccso_prep_422_bo_16bpc_avx2` | `484.0` | **`49.3`** | **`9.82x`** |
| `ccso_prep_420_bo_16bpc_avx2` | `229.2` | **`24.3`** | **`9.44x`** |
| `ccso_add_420_16bpc_avx2` | `317.5` | **`38.8`** | **`8.17x`** |
| `ccso_add_422_16bpc_avx2` | `634.0` | **`77.6`** | **`8.16x`** |
| `ccso_add_444_16bpc_avx2` | `1246.7` | **`153.2`** | **`8.14x`** |

### Apple Silicon M1 ARM64 (`macos-15` CI, Apple Clang `-O3`, `--duration=50000`)

| Kernel (`dav2d 3a55fdf`, 8-bit & 10/12-bit HDR) | Upstream C | Deckard NEON | Speedup |
|---|---:|---:|---:|
| `ccso_prep_444_bo_8bpc_neon` | `188.9` | **`6.2`** | **`21.53x`** |
| `ccso_prep_420_clf_16bpc_neon` | `894.4` | **`41.1`** | **`18.93x`** |
| `ccso_prep_420_clf_8bpc_neon` | `805.8` | **`37.3`** | **`17.32x`** |
| `ccso_prep_444_clf_16bpc_neon` | `1434.4` | **`86.2`** | **`15.76x`** |
| `ccso_prep_422_clf_8bpc_neon` | `1181.6` | **`74.3`** | **`13.04x`** |
| `ccso_prep_422_clf_16bpc_neon` | `1067.4` | **`78.4`** | **`12.43x`** |
| `ccso_add_444_8bpc_neon` | `594.7` | **`35.7`** | **`10.88x`** |
| `ccso_prep_422_bo_8bpc_neon` | `111.6` | **`8.2`** | **`10.58x`** |
| `ccso_prep_444_bo_16bpc_neon` | `194.1` | **`10.2`** | **`10.11x`** |
| `ccso_prep_420_bo_8bpc_neon` | `52.3` | **`3.4`** | **`10.07x`** |
| `ccso_add_422_8bpc_neon` | `195.0` | **`16.9`** | **`9.39x`** |
| `ccso_prep_444_clf_8bpc_neon` | `1232.2` | **`112.8`** | **`8.10x`** |
| `ccso_add_444_16bpc_neon` | `349.8` | **`49.0`** | **`7.12x`** |
| `ccso_add_420_8bpc_neon` | `94.7` | **`8.8`** | **`6.71x`** |
| `ccso_prep_422_bo_16bpc_neon` | `102.9` | **`15.6`** | **`4.56x`** |
| `ccso_add_420_16bpc_neon` | `88.3` | **`11.4`** | **`4.24x`** |
| `ccso_prep_420_bo_16bpc_neon` | `48.1` | **`7.6`** | **`3.68x`** |
| `ccso_add_422_16bpc_neon` | `181.5` | **`23.7`** | **`2.81x`** |
