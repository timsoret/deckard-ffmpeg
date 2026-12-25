# Deckard `libdav1d 1.5.5` Patch Series (22 Patches, BSD-2-Clause)

Twenty-two self-contained, strictly **BSD-2-Clause** patches against upstream VideoLAN **`libdav1d 1.5.5`** (base commit `12da134`), verified **100% bit-exact** in public **`6/6` GREEN CI Run `#119`** ([`51771400412`](https://github.com/timsoret/deckard-ffmpeg/actions/runs/51771400412), commit `0f6055c1dd`):

- **Linux x86-64 GCC** (`ubuntu-24.04` CI, AMD EPYC 9V74 & Intel Xeon 6975P-C, **AVX-512 ICL + AVX2**): **`66 / 66` high-water gated kernels PASS** (`0` hard regressions, `0` watchlist) + full `checkasm` PASS (`-Dtrim_dsp=false`, zero PGO)
- **macOS Apple Silicon M1 & Local Apple M4** (`macos-15` CI + bare-metal 10-core M4, Apple Clang, **ARM64 NEON / DOTPROD / I8MM**): **`75 / 75` high-water gated kernels PASS** (`0` hard regressions, `4` new records in Run `#119`) + full ARM64 `checkasm` PASS (`-Dtrim_dsp=false`, zero PGO)
- **Windows x64 MSVC LTO** (`windows-2022` CI + local Intel Core i7-7800X Skylake-X): Full `checkasm` PASS across multiple seeds + **bit-exact 4K 10-bit HDR10 AV1 real-footage MD5 parity** (`75695337369173f788a23e264c4682ed`)

---

## Complete 22-Patch Inventory (`0001`–`0022`)

| # | Patch | Arch / Class | Target Kernels & Verified Speedup (Zero PGO, Bit-Exact) |
|---|---|---|---|
| `0001` | `0001-packed-2d-scan-descriptors.patch` | Portable C | Pre-packed 16-bit `dav1d_scan_ctx[tx]` tables eliminating per-coeff 2D coordinate extraction in `decode_coefs()` |
| `0002` | `0002-inline-msac-bool-equi.patch` | Portable C / x86 | Inlined 10-op scalar `dav1d_msac_decode_bool_equi_inline` + register-cached `dav1d_msac_decode_bools` |
| `0003` | `0003-x86-resize-avx2.patch` | **Same-ISA AVX2** | `resize_8bpc_avx2` **`4.83x`** Xeon / **`4.48x`** EPYC 9V74 / **`3.75x`** Skylake-X; `resize_16bpc_avx2` **`2.84x`** Xeon / **`2.24x`** EPYC 9V74 (32-row strip-tiled transposed traversal) |
| `0004` | `0004-x86-lf-mask-avx2.patch` | **Same-ISA AVX2** | `mask_edges_inter_outer_w{1..32}_avx2` **6/6 wins**: **`4.17x`** (`w32`) / **`3.10x`** (`w16`) Xeon; **`1.92x`** (`w32`) / **`1.76x`** (`w16`) EPYC 9V74 |
| `0005` | `0005-x86-filmgrain-avx2.patch` | **Same-ISA AVX2** | `gen_grain_{y,uv}_ar{0..3}_{8,16}bpc` **32/32 wins**: up to **`2.21x`** Xeon / **`2.16x`** EPYC 9V74 (8bpc) & **`1.96x`** Xeon / **`1.82x`** EPYC 9V74 (16bpc) |
| `0006` | `0006-x86-cdef16-avx2.patch` | **Same-ISA AVX2** | `cdef_filter_8x8_{01,10,11}_16bpc_avx2` **3/3 wins**: **`1.19x–1.30x`** EPYC 9V74, **`1.09x–1.12x`** Xeon, **`1.09x–1.21x`** Skylake-X |
| `0007` | `0007-x86-refmvs-load-tmvs-avx2.patch` | *ISA Upgrade (AVX2 vs SSE4.1)* | `load_tmvs_avx2`: **`1.21x–1.35x`** vs SSE4.1 (**`2.16x–2.34x`** vs C) EPYC 9V74; **`2.39x–2.67x`** vs SSE4.1 (**`3.57x`** vs C) Skylake-X |
| `0008` | `0008-arm64-ipred-paeth-neon.patch` | **Same-ISA NEON** | `intra_pred_paeth_w*_{8,16}bpc_neon`: **`1.43x`** (`w64_8bpc`), **`1.57x`** (`w16_16bpc`), **`1.37x`** (`w64_16bpc`) on Apple M1 CI |
| `0009` | `0009-arm64-wiener16-neon.patch` | **Same-ISA NEON** | `wiener_{5,7}tap_{10,12}bpc_neon` **4/4 wins**: **`1.14x–1.22x`** on Apple M1 CI (Run `#119`) |
| `0010` | `0010-x86-wiener-avx2.patch` | **Same-ISA AVX2** | `wiener_{5,7}tap_{8,10,12}bpc_avx2`: **`1.10x`** (8bpc) & **`1.02x–1.08x`** (10/12bpc) on EPYC 9V74 (Run `#119`) |
| `0011` | `0011-x86-cdef8-avx2.patch` | **Same-ISA AVX2** | `cdef_filter_{4x4,4x8,8x8}_{01,10,11}_8bpc_avx2` **9/9 wins**: **`1.06x–1.63x`** on EPYC 9V74 (`4x8_01` **`1.63x`**, `4x8_10` **`1.60x`**, `4x8_11` **`1.57x`**, `8x8_11` **`1.38x`**) |
| `0012` | `0012-arm64-lf-mask-neon.patch` | *ARM64 NEON vs C* | `mask_edges_inter_outer_w{8,16,32}_neon`: **`4.79x`** (`w32`), **`4.08x`** (`w16`), **`1.44x–2.62x`** (`w8`) on Apple M1 CI |
| `0013` | `0013-arm64-filmgrain-neon.patch` | **Same-ISA NEON** | `gen_grain_{y,uv}_ar{0..3}_{8,16}bpc_neon`: up to **`1.41x`** (8bpc) & **`1.99x`** (`y_ar1_16bpc`) / **`1.78x`** (`uv_ar2_420_16bpc`) on Apple M1 CI |
| `0014` | `0014-arm64-cdef-neon.patch` | **Same-ISA NEON** | `cdef_filter_*_{8,16}bpc_neon`: up to **`2.22x`** (`4x8_01_8bpc`) / **`2.06x`** (`8x8_01_8bpc`) / **`2.53x`** (`4x8_10_16bpc`) on Apple M1 CI |
| `0015` | `0015-arm64-sgr-neon.patch` | **Same-ISA NEON** | `sgr_{3x3,5x5,mix}_{8,10}bpc_neon` **6/6 wins**: **`1.21x–1.32x`** (8bpc) & **`1.11x–1.18x`** (10bpc) on Apple M1 CI |
| `0016` | `0016-arm64-refmvs-neon.patch` | **Same-ISA NEON** | `load_tmvs_neon`: **`1.46x`** (`14,998.9 -> 10,304.6 ns`) on Apple M1 CI (Run `#119`) |
| `0017` | `0017-x86-filmgrain-apply-nogather-avx2.patch` | **Same-ISA AVX2** | Gather-free 8bpc `fgy_32x32xn` / `fguv_32x32xn` film-grain application eliminating slow `vpgatherdd` microcode on Zen/older Intel |
| `0018` | `0018-x86-msac-nostlf-bmi2.patch` | **Same-ISA SSE2 + AVX2/BMI2** | STLF-free + BMI2 MSAC: `hi_tok` **`1.75x–2.06x`** Same-ISA SSE2 / **`2.16x–2.53x`** AVX2+BMI2, `adapt16` **`1.15x–1.18x`** Same-ISA AVX2 (Skylake-X; `1.04x` EPYC 9V74), `adapt4` **`1.14x–1.21x`** |
| `0019` | `0019-x86-filmgrain16-nogather-avx2-avx512.patch` | **Same-ISA AVX2 + AVX-512** | Dual-path 16bpc HDR10 film-grain apply: **`1.13x–1.24x`** Same-ISA Intel `csfl0`, **`1.21x–1.42x`** gather-free on Zen 1–4 |
| `0020` | `0020-arm64-wiener8-neon-dotprod-i8mm.patch` | **Same-ISA NEON + DOTPROD/I8MM** | 8bpc Wiener loop restoration: **`1.08x`** Baseline NEON / **`1.22x`** M1 DOTPROD / **`1.25x`** M4 I8MM |
| `0021` | `0021-arm64-warp-mc16-neon-dotprod-i8mm.patch` | **Same-ISA NEON + DOTPROD/I8MM** | Warp8x8 + 16bpc MC: **`1.04x–1.10x`** Same-ISA NEON, **`1.17x`** DOTPROD, **`1.24x`** M4 I8MM |
| `0022` | `0022-arm64-resize-neon.patch` | *ARM64 NEON/DOTPROD/I8MM vs C* | First ARM64 `resize` SIMD in `dav1d`: **`18.6x`** Baseline NEON / **`22.5x`** DOTPROD / **`24.1x`** I8MM (8bpc) & **`11.8x`** (16bpc) on Apple M4 |

---

## Real-Footage End-to-End 4K 10-bit HDR10 AV1 Cinema Decode Proof

Measured with identical MSVC Release builds of upstream `dav1d 1.5.5` (`12da134`) vs patched `dav1d 1.5.5`, **ZERO PGO**, **pure AVX2**, 5-run interleaved median on **Intel Core i7-7800X (6C/12T)** decoding **438 real frames** of a **4K 10-bit HDR10 (`yuv420p10le`, BT.2020 PQ) Blu-ray AV1** cinema clip:

- **Bit-exact decoded MD5 parity (all 438 frames):** `75695337369173f788a23e264c4682ed == 75695337369173f788a23e264c4682ed` (**0 byte differences**)
- **1-Thread (pure SW):** `19.634 s (22.31 fps)` -> **`19.071 s (22.97 fps)` = `+2.95%`**
- **6-Thread (pure SW):** `7.391 s (59.26 fps)` -> **`6.988 s (62.68 fps)` = `+5.77%`** *(crosses 60 fps real-time 4K 10-bit HDR10 AV1 pure software decode on a 6-core CPU)*

## Applying & Verifying Standalone

```bash
git clone https://code.videolan.org/videolan/dav1d.git && cd dav1d
git checkout 12da134
for p in /path/to/deckard-ffmpeg/patches/dav1d/*.patch; do git apply "$p"; done
meson setup build --buildtype=release -Dtrim_dsp=false -Denable_tests=true
ninja -C build tests/checkasm
./build/tests/checkasm 1
./build/tests/checkasm --bench --csv --test=mc_8bpc --function="resize*"
```
