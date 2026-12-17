# Deckard FFmpeg `dav2d` SIMD Patch Series (BSD-2-Clause)

Target upstream base: [`videolan/dav2d`](https://code.videolan.org/videolan/dav2d) commit `3a55fdf` (BSD 2-Clause).
All patches are strictly AV2 v1.0.0 bitstream-conformant, bit-exact verified against upstream `dav2d`'s full `checkasm` suite across multiple random seeds and real conformance bitstreams from `videolan/dav2d-test-data`, and licensed under BSD 2-Clause to match upstream `dav2d`.

## Patch Inventory

| # | Patch | Arch / Bitdepth | Kernels Accelerated | Measured Speedup vs Upstream C (`checkasm`) |
|---|---|---|---|---|
| 0001 | `0001-x86-ccso16-avx2.patch` | x86-64 AVX2 (10-bit & 12-bit HDR) | `ccso_prep_{444,422,420}_bo_16bpc`, `ccso_prep_{444,422,420}_clf_16bpc`, `ccso_add_16bpc` (all 3 chroma layouts) | **11.60x - 62.15x** on Intel i7-7800X (Skylake-X) |
| 0002 | `0002-x86-gdf16-add-avx2.patch` | x86-64 AVX2 (10-bit & 12-bit HDR) | `gdf_add_16bpc` | **48.82x** on Intel i7-7800X (67,267 -> 1,348 cycles) |
| 0003 | `0003-arm64-ccso-neon.patch` | AArch64 NEON (8-bit, 10-bit & 12-bit) | All 14 CCSO kernels (`prep_{444,422,420}_bo`, `prep_{444,422,420}_clf`, `add` for 8bpc & 16bpc) | Verified in Apple Silicon CI (`macos-15`) |
