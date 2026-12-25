# Deckard FFmpeg `dav2d` AV2 SIMD Patch Series (16 Patches, BSD-2-Clause)

Target upstream base: [`videolan/dav2d`](https://code.videolan.org/videolan/dav2d) commit `3a55fdf` (BSD 2-Clause).
All **16 patches** are strictly AV2 v1.0.0 bitstream-conformant, licensed under BSD 2-Clause to match upstream `dav2d`, ready for upstream VideoLAN Merge Requests ([`UPSTREAMING.md`](UPSTREAMING.md)), and verified across all 6 CI jobs in **`6/6` GREEN CI Run `#119`** ([`51771400412`](https://github.com/timsoret/deckard-ffmpeg/actions/runs/51771400412), commit `0f6055c1dd`) — including **`3,291 / 3,291`** Win64 x86-64 `checkasm`, **`3,525 / 3,525`** Apple M4 ARM64 `checkasm`, Linux ASan/LSan/UBSan (`0` leaks), and **100% SHA-256 bit-exact parity** on real conformance bitstreams from `videolan/dav2d-test-data` (+ IVF & Matroska container roundtrip).

## End-to-End Real AV2 Decode Speedup (Stock `dav2d 3a55fdf` vs Deckard `0001`–`0016`, Run `#119`)

Controlled A/B (`dav2d --muxer null --threads 1`, identical compiler & build flags, zero PGO, **100% SHA-256 bit-exact**):

| Conformance Bitstream (`videolan/dav2d-test-data`) | Platform (CI Run `#119` / Local) | Stock `dav2d 3a55fdf` | Deckard (`0001`–`0016`) | End-to-End Speedup |
|---|---|---:|---:|---:|
| `avm.flower.352x288.l10.422.10bit.tools.obu` (10-bit 4:2:2 HDR, all tools) | Linux GCC-13 (`AMD EPYC 9V74`, Run `#119`) | `104.5 ms` | **`29.8 ms`** | **`3.50x`** |
| `avm.flower.352x288.l3.444.10bit.tools.obu` (10-bit 4:4:4 HDR, all tools) | Linux GCC-13 (`AMD EPYC 9V74`, Run `#119`) | `39.2 ms` | **`15.6 ms`** | **`2.52x`** |
| `avm.bus.352x288.l10.420.8bit.obu` (8-bit 4:2:0) | macOS Apple Clang (`Apple M1` CI, Run `#119`) | `95.3 ms` | **`40.9 ms`** | **`2.33x`** (`2.44x` Run `#117`) |
| `avm.flower.352x288.l10.422.10bit.tools.obu` (10-bit 4:2:2 HDR, all tools) | macOS Apple Clang (`Apple M1` CI, Run `#119`) | `83.0 ms` | **`36.1 ms`** | **`2.30x`** (`2.32x` Run `#117`) |
| `avm.flower.352x288.l10.422.10bit.tools.obu` (10-bit 4:2:2 HDR, all tools) | Win64 MSVC (`Intel Core i7-7800X`) | `166.4 ms` | **`49.2 ms`** | **`3.38x`** *(Wave 2 baseline; Wave 6–7 adds ITX64/Deblock/Intra/Warp)* |

## Complete 16-Patch Inventory (`0001`–`0016`)

| # | Patch | Arch / Bitdepth | Kernels Accelerated | Verified Speedup vs Upstream C (`checkasm`, Zero PGO, Run `#119`) |
|---|---|---|---|---|
| `0001` | `0001-x86-ccso16-avx2.patch` | x86-64 AVX2 (10/12-bit HDR) | All 10 16bpc CCSO kernels (`prep_{444,422,420}_{bo,clf}`, `add_{444,422,420}`) | **`14.71x–40.54x`** EPYC 9V74 (`11.60x–62.15x` Skylake-X) |
| `0002` | `0002-x86-gdf16-add-avx2.patch` | x86-64 AVX2 (10/12-bit HDR) | `gdf_add_16bpc` | **`14.05x`** EPYC 9V74 (`37.90x–48.82x` Skylake-X) |
| `0003` | `0003-arm64-ccso-neon.patch` | AArch64 NEON (8/10/12-bit) | All 18 CCSO kernels (`prep` BO/CLF & `add`, 8bpc & 16bpc) | **`4.03x–34.22x`** (8bpc) & **`5.09x–16.21x`** (16bpc) Apple M1 CI |
| `0004` | `0004-x86-gdf16-prep-avx2.patch` | x86-64 AVX2 (10/12-bit HDR) | `gdf_prep_16bpc` | **`19.32x`** EPYC 9V74 (`26.27x–31.45x` Skylake-X) |
| `0005` | `0005-checkasm-fix-looprestoration-16bpc-top-init.patch` | All arches (`checkasm`) | **Upstream bugfix:** fixes 16bpc `top` stride/init & 4-vs-6-row buffer in `tests/checkasm/looprestoration.c` | Eliminates uninitialized `LR_HAVE_TOP` reads & 16bpc stack OOB write |
| `0006` | `0006-x86-wiener16-avx2.patch` | x86-64 AVX2 (10/12-bit HDR) | All 7 16bpc Wiener kernels (`ns_wiener_{single,multi}`, `pc_wiener`, `wiener_uv_*`) | **`6.45x–9.91x`** EPYC 9V74 (`6.98x–21.91x` Skylake-X) |
| `0007` | `0007-arm64-stx-neon.patch` | AArch64 NEON (8/10/12-bit) | All 4 secondary transforms (`stx4`, `stx8` for 8bpc & 16bpc; 16 configs) | **`2.45x–5.43x`** (8bpc) & **`2.22x–8.26x`** (16bpc) Apple M1 CI |
| `0008` | `0008-arm64-msac-adapt-neon.patch` | AArch64 NEON | Adaptive MSAC symbol decoding (`adapt4`/`adapt8`/`adapt16`/`hi_tok`) | Bit-exact ARM64 entropy coding acceleration |
| `0009` | `0009-arm64-looprestoration-neon.patch` | AArch64 NEON (8/10/12-bit) | GDF (`gdf_prep`/`gdf_add`) + all Wiener kernels (`single`, `multi`, `uv_chroma`, `uv_luma`) | **`3.65x–9.63x`** (8bpc) & **`4.00x–8.29x`** (16bpc) Apple M1 CI |
| `0010` | `0010-x86-deblock16-avx2.patch` | x86-64 AVX2 (10/12-bit HDR) | 16bpc AV2 deblocking loop filter (`h`/`v`, luma + chroma) | Full 256-bit YMM 10/12-bit HDR loop filtering |
| `0011` | `0011-arm64-deblock16-neon.patch` | AArch64 NEON (10/12-bit HDR) | 16bpc AV2 deblocking loop filter (`h`/`v`, luma + chroma) | Full 128-bit NEON 10/12-bit HDR loop filtering |
| `0012` | `0012-x86-itx16-32-64-avx2.patch` | x86-64 AVX2 (10/12-bit HDR) | 16bpc large inverse transforms (`32x32` & `64x64` DCT/ADST/FLIPADST/IDTX) | `inv_txfm_add_64x64_dct_dct`: **`11.74x–23.41x`** on EPYC 9V74 (Run `#119`) |
| `0013` | `0013-x86-ipred-z123-cfl16-dip16-extwarp16-avx2.patch` | x86-64 AVX2 (10/12-bit HDR) | Angular `Z1/Z2/Z3`, `CFL16`, `DIP16`, and `ext_warp4x4{,t}` | `ext_warp4x4` **`14.20x–17.69x`**, `DIP16` **`9.39x`** (up to `12.89x`), `Z1/Z2/Z3` **`2.14x–19.77x`**, `CFL16` **`2.76x–8.19x`** |
| `0014` | `0014-arm64-ipred-z123-basic16-neon.patch` | AArch64 NEON (8/10/12-bit) | Angular `Z1/Z2/Z3` + 16bpc basic intra prediction (`dc`, `h`, `v`, `smooth`, `paeth`) | **`1.12x–13.28x`** on Apple M4 |
| `0015` | `0015-arm64-cfl-mhccp-dip-neon.patch` | AArch64 NEON (8/10/12-bit) | 38-kernel `CFL` / `MHCCP` / `DIP` intra suite | `cfl_mh_pred_c_w16_16bpc` **`10.40x`** & `dip_w16_16bpc` **`4.57x`** Apple M1 CI (**`1.03x–12.38x`** M4) |
| `0016` | `0016-arm64-refmvs-neon.patch` | AArch64 NEON | All `10/10` `refmvs` motion-vector projection & `tip_fill_holes` kernels | `tip_fill_holes_ss1` **`4.89x`**, `ss2` **`3.49x`** Apple M1 CI (**`1.11x–11.04x`** M4) |

## Verified Run `#119` Cross-Platform `checkasm` Snapshots (Zero PGO)

### x86-64 AVX2 10/12-bit HDR (`AMD EPYC 9V74`, Linux GCC-13 CI Run `#119`)

| Kernel (`16bpc`) | Deckard AVX2 | Speedup vs Upstream C |
|---|---:|---:|
| `ccso_prep_444_bo_16bpc_avx2` | **`19.5`** | **`40.54x`** |
| `ccso_prep_444_clf_16bpc_avx2` | **`103.1`** | **`38.46x`** |
| `ccso_prep_420_clf_16bpc_avx2` | **`49.4`** | **`37.59x`** |
| `ccso_prep_422_clf_16bpc_avx2` | **`93.3`** | **`26.70x`** |
| `inv_txfm_add_64x64_dct_dct_1_16bpc_avx2` | **`960.0`** | **`23.41x`** |
| `gdf_prep_16bpc_avx2` | **`25,328.0`** | **`19.32x`** |
| `ext_warp4x4_0_16bpc_avx2` | **`2.4`** | **`17.69x`** |
| `ext_warp4x4_h_16bpc_avx2` / `hv` / `v` | **`9.9`** / **`31.1`** / **`12.2`** | **`15.94x`** / **`15.93x`** / **`14.20x`** |
| `gdf_add_16bpc_avx2` | **`688.1`** | **`14.05x`** |
| `wiener_single_16bpc_avx2` / `wiener_uv_luma_444` | **`8,763.3`** / **`4,252.7`** | **`9.91x`** / **`9.90x`** |
| `intra_pred_dip_w16_16bpc_avx2` / `z1_w16` | **`134.0`** / **`203.2`** | **`9.39x`** / **`6.61x`** |

### Apple Silicon M1 ARM64 NEON (`macos-15` CI Run `#119`, Apple Clang `-O3`)

| Kernel (`8bpc` & `16bpc`) | Deckard NEON | Speedup vs Upstream C |
|---|---:|---:|
| `ccso_prep_444_bo_8bpc_neon` | **`5.9`** | **`34.22x`** |
| `ccso_prep_420_clf_16bpc_neon` / `444_clf_16bpc` | **`45.9`** / **`87.8`** | **`16.21x`** / **`15.00x`** |
| `ccso_prep_422_bo_8bpc_neon` / `420_bo_8bpc` | **`7.4`** / **`3.6`** | **`15.09x`** / **`14.04x`** |
| `cfl_mh_pred_c_w16_16bpc_neon` | **`99.1`** | **`10.40x`** |
| `wiener_single_8bpc_neon` / `wiener_single_16bpc_neon` | **`6,811.8`** / **`4,415.1`** | **`9.63x`** / **`7.20x`** |
| `gdf_prep_16bpc_neon` / `gdf_prep_8bpc_neon` | **`22,078.5`** / **`26,860.7`** | **`8.29x`** / **`5.40x`** |
| `stx4_tp1_pck0_16bpc_neon` / `stx8_tp1_pck0_16bpc` | **`10.0`** / **`75.6`** | **`8.26x`** / **`5.62x`** |
| `tip_fill_holes_ss1_neon` / `ss2_neon` | **`3,070.1`** / **`1,038.9`** | **`4.89x`** / **`3.49x`** |
| `intra_pred_dip_w16_16bpc_neon` | **`58.4`** | **`4.57x`** |
