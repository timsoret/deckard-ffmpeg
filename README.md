# Deckard FFmpeg (`deckard-ffmpeg`)

[![CI — Cross-Platform Build, checkasm & Releases](https://github.com/timsoret/deckard-ffmpeg/actions/workflows/ci.yml/badge.svg?branch=deckard/9.1)](https://github.com/timsoret/deckard-ffmpeg/actions/workflows/ci.yml)

**A performance-engineered, strictly LGPL-2.1+, drop-in ABI-compatible fork of upstream FFmpeg `release/9.1`** — built for [Deckard Player](https://deckardplayer.com/ffmpeg/) and published openly for the community. Original Deckard contributions are additionally available under the permissive BSD-2-Clause license ([`LICENSE.DECKARD`](LICENSE.DECKARD)); combined builds remain strictly LGPL-2.1+ ([`COPYING.LGPLv2.1`](COPYING.LGPLv2.1)).

- **Website & Interactive Benchmarks:** https://deckardplayer.com/ffmpeg/ (Daily Progress Log: https://deckardplayer.com/ffmpeg/?tab=progress)
- **Latest Verified CI Proof (`6/6` SOLID GREEN, Wave 9 DCP/CFHD/HAP/DPX/LJPEG/AAC/Opus + Waves 1–8):** **Run [`#130`](https://github.com/timsoret/deckard-ffmpeg/actions/runs/51876652227)** (`deckard/9.1` commit `f34978ac67` — **`796 / 796`** high-water gated kernels across x86-64 & Apple Silicon with **`0` hard regressions** and **`67` new all-time records**; **`3,122 / 3,122`** upstream FATE tests; **full-stream SHA-256** on 240/240 H.264 + 180/180 HEVC 10b/8b; **`5,007 / 5,007`** local Apple M4 ARM64 `checkasm`; **`0`** TSan/ASan/LSan/UBSan issues across all 7 Wave 9 codecs; **`22` `libdav1d` patches** + **`16` `dav2d` AV2 patches**). Latest tagged Win64 prebuilt release (MSVC LTO + `clang-cl 23.1.7` ThinLTO+PGO): [`deckard-9.1-p10`](https://github.com/timsoret/deckard-ffmpeg/releases/tag/deckard-9.1-p10).
- **Full Technical Reference & Patch Stack (Waves 1–9):** [`DECKARD.md`](DECKARD.md)
- **License:** Combined build [`COPYING.LGPLv2.1`](COPYING.LGPLv2.1) (strictly `--disable-gpl`) · Original Deckard contributions [`LICENSE.DECKARD`](LICENSE.DECKARD) (`BSD-2-Clause`)
- **Complete Research Catalog (28 Findings, 9 Rejected/Fixed Experiments & Roadmap):** [`RESEARCH.md`](RESEARCH.md)
- **Standalone Upstream-Ready Patch Series (`36` exported FFmpeg Wave 1–3 patches + Waves 4–9 on `deckard/9.1` + `22` `libdav1d` + `16` `dav2d`):** [`patches/upstream/WAVE1_SUBMISSION_KIT.md`](patches/upstream/WAVE1_SUBMISSION_KIT.md) · [`patches/upstream/UPSTREAMING.md`](patches/upstream/UPSTREAMING.md) · [`patches/dav1d/README.md`](patches/dav1d/README.md) · [`patches/dav2d/README.md`](patches/dav2d/README.md) · [`patches/dav2d/UPSTREAMING.md`](patches/dav2d/UPSTREAMING.md)
- **Independent Multi-CPU Replication:** [Submit Your Intel / AMD / Apple Silicon Benchmark](https://github.com/timsoret/deckard-ffmpeg/issues/new?template=benchmark-replication.yml)
- **Real-Footage Public Repro Suite (zero synthetic files, zero private media):** [`bench/run_public_bench.ps1`](bench/run_public_bench.ps1) (Win64) · [`bench/run_public_bench.sh`](bench/run_public_bench.sh) (Linux/macOS) · [`bench/README.md`](bench/README.md)
- **Full Diff vs Upstream FFmpeg 9.1:** [`compare/release/9.1...deckard/9.1`](https://github.com/timsoret/deckard-ffmpeg/compare/release/9.1...deckard/9.1)

> **Verification & Audit Discipline:** Every change on `deckard/9.1` is gated by **6-job cross-platform CI** (latest **`6/6` GREEN Run [`#130`](https://github.com/timsoret/deckard-ffmpeg/actions/runs/51876652227)** at `f34978ac67`): `Linux x86_64` GCC + high-water perf ratchet (**`409` FFmpeg + `66` `dav1d` = `475` x86-64 kernels gated**, `0` hard regressions, full-stream 240/240 H.264 & 180/180 HEVC SHA-256), **Same-Compiler Linux GCC Zero-PGO Real-Footage A/B** across 28 public video/audio workloads + 7-GIF 3-way SOTA benchmark vs Stock FFmpeg 9.1 & Google Wuffs v0.4, **Upstream FFmpeg FATE (`3,122/3,122` self-contained tests, 0 failures)** + literal 0-ULP `vf_gblur` `memcmp` proof, `Linux` TSan + ASan/LSan/UBSan Regression Fortress (**11 permanent regression tests** + FLAC/ALAC + DNxHR Slice-MT + 4-thread MT-GIF TSan proof + all 7 Wave 9 codec roundtrips), `macOS` Apple M1 VM Clang (**`246` FFmpeg + `75` `dav1d` = `321` ARM64 kernels gated** + AV2 E2E + TrueHD/AC-3/HE-AAC SBR/NV12 NEON gates), and `Windows x64` MSVC LTO + 40-case `swscale` parity. Total high-water coverage: **`796` gated kernels (`0` hard regressions, `67` new records)**. External code review caught 20 fork-specific edge cases and optimization ideas (`#1`–`#7`, `#9`–`#21`), all verified, fixed, and locked under permanent CI tests. *(Note: those closed GitHub issues were bugs in our fork's new code, not upstream FFmpeg; our **5 genuine upstream bug fixes** are: (1) `libswscale` `yuv2nv{12,21}cX_avx2` chroma dither-order + non-mod-16 tail OOB (`0001`), (2) `libavcodec/mfenc.c` double-`MFShutdown()`/`CoUninitialize()` refcount underflow (`0029`), (3) OpenEXR `rle_compress` 2-byte-tail + 1B OOB fix, (4) VideoLAN `dav2d` `tests/checkasm/looprestoration.c` 16bpc `top` OOB fix, and (5) `libavcodec/opus/rc.c:166` shift-by-32 UB (`av_zero_extend(val, 32)` -> `1U << 32`) when `ff_opus_rc_enc_end` flushes an empty rawbits cache.)*

> **Playback Wins vs. Broader Ecosystem SIMD Research:** This repository serves two distinct goals that we keep clearly labeled below:
> - **Deckard Player playback, scrubbing & export wins (used directly during playback):** 4K HEVC (`+10.20%` 8-bit / `+8.05%–+9.25%` 10-bit HDR10 1T Pure AVX2 Zero-PGO; `+7.96%` Apple M4 / `+8.11%` M1), 1080p60 VP9 (`+6.57%–+8.68%` 1T Zero-PGO), 4K60 H.264 (`+1.40%–+2.45%` 1T Zero-PGO), 4K/8K ProRes (`+38.1%`–`1.52x` 1T Zero-PGO Linux/M1; `+57–62%` Win64 PGO 8K), 4K DNxHR (`+46.0%` Linux / `1.89x` Apple M1 1T), 4K/8K AV1 (`+5.77%` 6T HDR10 Zero-PGO + `1.79x–2.39x` exact seek), `libswscale` (`8.84x` 4K10 Lanczos EPYC / `8.46x` 3T M1 / `4.71x–12.14x` 4K NV12->RGB), Deckard GIF (`2.47x–3.53x` vs Wuffs), FLAC/ALAC (`1.51x–1.86x`), Cue-less MKV seek (`70.63x`), and WebP/JPEG2000/OpenEXR/PNG.
> - **General FFmpeg / `dav1d` / `dav2d` ecosystem SIMD research (standalone upstreamable optimizations, not all executed in typical player playback):** `vf_gblur`, `vf_blend`, `vf_nlmeans`, `vf_yadif`, `v210enc`, `bitpacked`, Samsung `APV`, `VC-1`, `VVC` (H.266 full x86-64 AVX2/AVX-512 + complete ARM64 NEON ALF/SAO/DMVR/BDOF/SAD/MC/Intra), `dav1d` `resize` (super-res/ref-scaling), and bleeding-edge `AV2` (`dav2d` **`3.50x`** x86-64 / **`2.33x`** Apple M1 1T E2E).

> **Platform scope:** All demux (`mov`, `matroska`, `file`, `demux`, `avio`), HEVC/H.264 CABAC & threading (`hevc/cabac`, `threadprogress`, `pthread_frame`), `libdav1d` dynamic `skip_frame` + lazy `dav1d_apply_grain()`, VP9 Vulkan-only CBS gate + `show_existing_frame` discard, and `libavutil` (`slicethread`, FIFO `buffer`) optimizations are portable C and CI-verified on **Linux x86_64**, **macOS Apple Silicon (ARM64)**, and **Windows x64**. Across Waves 1–7, `deckard-ffmpeg` ships full cross-arch x86-64 (`AVX2`/`AVX-512`/`BMI2`/`FMA3`) and Apple Silicon ARM64 (`NEON`/`DOTPROD`/`I8MM`) coverage across FFmpeg 9.1, **`22` standalone BSD-2-Clause `libdav1d 1.5.5` patches** ([`patches/dav1d/README.md`](patches/dav1d/README.md)), and **`16` standalone BSD-2-Clause `dav2d` AV2 patches** ([`patches/dav2d/README.md`](patches/dav2d/README.md)).

---

## What `deckard-ffmpeg` Does Compared to Upstream FFmpeg

Upstream FFmpeg is designed to cover every codec and container ever created, but real-time high-bitrate playback, scrubbing, and instant file switching expose measurable bottlenecks in container indexing, hardware seek pipelines, 8K ProRes decoding, long-GOP AV1 seeking, and 10/12-bit color conversion.

`deckard-ffmpeg` targets those exact hot paths while staying **100% drop-in ABI-compatible**, **bit-exact**, **strictly LGPL-2.1+** (`--disable-gpl`), and **safe on pre-AVX2 CPUs** (all new AVX2/BMI2 kernels use runtime CPUID dispatch with zero global `/arch:AVX2`):

1. **Instant Metadata Probing, Large-Container Demux & Lock-Free Local I/O (`libavformat`)**
   - Eliminates redundant decode during `avformat_find_stream_info` metadata probing (`FF_CODEC_CAP_SKIP_FRAME_FILL_PARAM` for `h264dec` when `avcC` signals VUI `bitstream_restriction_flag`, `libdav1d` via AV1 spec 5.9.2 intra `frame_size()`/`render_size()` parsing, `vp9`, and `dnxhd` — `9.3x` faster DNxHR MOV probing, **`26.9x` vs BtbN / `33.0x` vs Stock MSVC** on `C0115.MP4` post-`#11`; H.264 streams without `bitstream_restriction_flag` fall back to upstream's 7-frame DPB reorder detection; skips `first_dts` wait on pre-indexed exact-BPS PCM tracks).
   - Bulk-buffers MP4 index boxes (`stco`/`co64`/`stsc`/`stts`/`ctts`), preserves compact RLE `tts_data` (avoiding 4+ MB flat expansion), uses O(1)/O(log N) `mov_seek_stream` (`stsc_first_sample[]` + `open_key_samples` binary search, `5x` faster `av_seek_frame` on 25+ GB MP4s), byteswaps 32-bit `stsz` directly, eliminates per-sample `realloc`s/double-buffering/trace storms in `mov.c`, and uses O(1) sorted append in `ff_add_index_entry`.
   - Matroska overhaul (`matroskadec.c`): bounded direct EBML `Cues` scanner, inline 1-byte EBML track-number fast path (skipping 240B stack `FFIOContext` `memset`), direct single-frame packet delivery bypassing `matroska->queue` `malloc`/`free`, header-peek `SimpleBlock` fast-skip for discarded/pre-seek frames, and **O(log N) Cluster-synced binary search (`0x1F43B675` + `0xE7`)** for Cue-less, partial-Cue, and tail-end MKV/WebM seeks (`8.34x` E2E / `>40x` pure seek on Cue-less 140 MB 4K60 HEVC MKV).
   - Local file I/O (`file.c`): 0-syscall logical `SEEK_SET`/`SEEK_CUR`, live `GetFileSizeEx()`/`fstat()` for `AVSEEK_SIZE`/`SEEK_END` (following growing files identically to upstream), and 1-syscall lock-free Win32 `ReadFile(OVERLAPPED)` / POSIX `pread()` on read-only regular local files, plus lazily armed pooled large heap-backed packet buffers (`avio.c`, `utils.c`).
2. **Faster 4K/8K AV1 Decoding & Seeking (`libavcodec` + `patches/dav1d`)**
   - Honors dynamic per-seek `AVCodecContext.skip_frame` (`AVDISCARD_NONREF..ALL`) in `libdav1d` via sequence-header tracking and OBU uncompressed-header filtering (`refresh_frame_flags`), dropping decoded frames per ~6.8 s long-GOP 4K AV1 exact seek from **`164` to `6`** while keeping every reference slot 100% bit-exact, and avoids accidental `dav1d` drain on skipped packets.
   - Applies display-only AV1 film-grain synthesis lazily via public `dav1d_apply_grain()` only on non-discarded frames (portable across Windows/Linux/macOS with zero `dav1d` ABI changes).
   - Ships two clean BSD-2-Clause `dav1d` patches (`patches/dav1d/0001-packed-2d-scan-descriptors.patch` and `0002-inline-msac-bool-equi.patch` inlining 10-op scalar `dav1d_msac_decode_bool_equi_inline` + register-cached `bools`), pushing single-threaded 4K60 AV1 SW (`35.88` vs `34.53 fps`) and multi-threaded 8K60 AV1 SW (`100.3` vs `88.5 fps`, `+13.3%`, `1.72x` exact seek) past BtbN GCC 16.2.0.
3. **4K/8K 10-bit HEVC SW & Concurrency Overhaul (`libavcodec` + `libavutil`)**
   - Exact 0-error 1 KB `hevc_cabac_inv_range[256]` reciprocal LUT replacing 64-bit `DIV` (`x / r`, `x % r`) in `hevc/cabac.c`, O(1) NALFF non-ref skip (`H2645_FLAG_SKIP_NONREF`) in `h2645_parse.c`, deferred per-frame `memset`s past `ff_thread_finish_setup()`, and full SW array / `tab_mvf_pool` bypass under active `hwaccel` (`-130 to -800 MB` RAM on 4K/8K HW HEVC).
   - **256-bit YMM AVX2 16x16 & 32x32 8/10-bit HEVC IDCT honoring `col_limit`** (`libavcodec/x86/hevc/idct.asm`, `dsp_init.c`): processes 8 columns per iteration in-lane with 8x8 YMM tile transposes and skips zero trailing strips in pass 1 — **`1.70x` faster than upstream AVX (`16.21x` vs C)** on `hevc_idct_16x16_10` and **`1.65x` faster than upstream AVX (`20.55x` vs C)** on `hevc_idct_32x32_10` in `checkasm --bench`, adding another `+3.3%` pure per-core speedup on real 4K60 HEVC HDR10.
   - Waiter-aware Dekker-fenced `ThreadProgress` (`min_awaited`) & `pthread_frame` (`progress_waiters`) eliminating zero-waiter lock/broadcast storms, plus 64B cache-line padded **Guided Self-Scheduling (GSS) + per-worker targeted wake + adaptive `25 µs` time-bounded spin** in `libavutil/slicethread.c` — beating official BtbN GCC 16.2.0 on **both 4K60 and 8K60 HEVC 10-bit SW** while matching upstream idle CPU at 60–240 Hz.
4. **8K ProRes (x86_64 AVX2/BMI2 + Apple Silicon ARM64 NEON) & 4K DNxHR 10/12-bit SIMD (`libavcodec`)**
   - **x86_64 ProRes:** Runtime-dispatched AVX2 dual-block horizontal IDCT (`ff_prores_idct_put2h_{10,12}_avx2`) with 2 contiguous 8-row strips and **in-place consume-and-zero** over persistent 8 KB/thread L1D-hot scratch (eliminating `12.2 MB/frame` of `memset` on 8K 4444), paired with fused AC Rice/Exp-Golomb LUTs and a runtime-dispatched **BMI2 dual-stream AC decoder** — delivering **`+62.1%`** on 8K ProRes 422 HQ and **`+57.4%`** on 8K ProRes 4444 12-bit vs BtbN GCC 16.2.0.
   - **Apple Silicon ARM64 NEON ProRes (`libavcodec/aarch64/proresdsp_neon.S`):** Upstream FFmpeg 9.1 ships zero AArch64 NEON assembly for ProRes. `deckard-ffmpeg` adds full 8x8 transpose + parallel 8-row/8-col NEON IDCT for both 10-bit (`ff_prores_idct_put_10_neon`: **`3.67x` vs C**, `104.9 -> 28.1 ns` on Apple M1 CI) and 12-bit (`ff_prores_idct_put_12_neon`: **`2.78x` vs C**, `88.0 -> 31.7 ns`, bit-exact branchless DC shortcut), plus 16-px/iter `LD2` NEON **`P010LE`/`P012LE`/`P016LE`** `swscale` inputs (`libswscale/aarch64/input.S`) accelerating VideoToolbox HDR frames on macOS.
   - **4K DNxHR / DNxHD 10-bit & 12-bit (`libavcodec/dnxhddec.c`, `x86/simple_idct10.asm`):** 11-bit primary AC/run VLC tables, branchless precomputed per-qscale dequant addends, and runtime-dispatched 256-bit dual-block AVX2 `ff_simple_idct{10,12}_put2_avx2` (halving even-butterfly multiplies and fusing block zeroing) — **`+12.6%` 1T / `+55.7%` MT** (`265.9 fps`) on 4K DNxHR HQX 10-bit and **`+19.4%` 1T / `+35.6%` MT** (`176.3 fps`) on 4K DNxHR 4:4:4 10-bit vs BtbN GCC 16.2.0.
   - **VP9 Decode & Seek Overhaul (`libavcodec/vp9.c`, `vp9block.c`, `vp9recon.c`):** Gates Vulkan-only `ff_cbs_read_packet` / `ff_cbs_init` away from SW/D3D11VA/DXVA2/VAAPI/VideoToolbox, fast-skips `show_existing_frame` await/output under `AVDISCARD_NONREF`, hoists `cache[1024]`, and prevents MSVC PGO indirect-call devirtualization stack-frame bloat (`-294 KB` smaller `avcodec-63.dll`!) — **`+7.3%` 1T / `+14.5%` MT** on 1080p60 VP9 SW and **`2.49x`–`3.11x`** faster WebM open vs BtbN.
5. **Up to `5.45x` Faster 4K 10/12-bit `libswscale` (9/9 Sweep vs BtbN GCC 16.2.0) + Upstream NV12 Bug Fix (`libswscale/x86`)**
   - New runtime-dispatched AVX2 kernels for 10/12-bit `yuv2rgb` (full-chroma and fused 16-px/iter pure-AVX2 half-chroma `ff_yuv2{bgrx,rgbx,xbgr,xrgb}32_half_X_avx2`), planar-to-`P010LE` conversion, **`P010LE`/`P012LE`/`P016LE` AVX2 input readers** (`2.12x` E2E on 4K `P010LE -> 1080p BGRA`), streaming 1:1 identity (`32 px/iter`), 2:1 bicubic/Lanczos (`8`/`12`-tap), 1:2 period-2 chroma upsample, and general arbitrary-tap `X4` AVX2 `hscale` (killing SSSE3 fallback — **`4K 10b -> 1080p BGRA Lanczos` hits `5.91 ms` / `169.3 fps` = `5.45x` vs BtbN!**), 16-wide full-YMM `ff_yuv2planeX_8_avx2`, and **multi-threaded full-frame `sws_scale()` dispatch**.
   - **Fixes an upstream FFmpeg 8.1/9.1 bug** in `ff_yuv2nv{12,21}cX_avx2` (wrong interleaved UV dither ordering causing `±1` diffs vs FFmpeg's C reference on up to `290,059` UV bytes in non-`SWS_ACCURATE_RND` mode and under `SWS_BITEXACT`, plus up to `14`-byte row overruns when chroma width is not a multiple of 8, i.e., `width % 16 != 0`) and upgrades it to a **16-wide full-YMM AVX2 kernel** (`1.85x` faster end-to-end on 4K 10-bit -> 1080p NV12 with `0` differing bytes vs C and `0` OOB writes: **`40/40` parity PASS vs `29/40` on BtbN**).
6. **Low-Latency Hardware Scrubbing (`libavutil` + `d3d11va`)**
   - Switches hardware frame pools (`av_buffer_pool`) to **FIFO rotation**, preventing LIFO GPU fence stalls when reusing freshly submitted D3D11VA textures.
   - Replaces the default D3D11VA kernel `CreateMutex`/`WaitForSingleObjectEx`/`ReleaseMutex` device lock with a user-mode recursive `CRITICAL_SECTION` (spin count `4000`) and caches `staging_texture`'s `D3D11_TEXTURE2D_DESC` (`libavutil/hwcontext_d3d11va.c`).
   - Preserves `h264dec` context/tables/pools across `avcodec_flush_buffers` when geometry is unchanged and skips unused software MB/ER/refstruct setup under active hwaccel.
   - Replaces coarse Win32 `av_usleep(2000)` (~15.6 ms timer quantum) on D3D11VA `DecoderBeginFrame` `E_PENDING` with an adaptive `SwitchToThread()` -> `150 us` -> `500 us` high-resolution waitable timer, and fixes an unlock leak on staging allocation failure.
7. **Bleeding-Edge Open-Standard AV2 Decoding via VideoLAN's `dav2d` (`libavcodec` + `libavformat` + `patches/dav2d`)**
   - Strictly LGPL-2.1+, 100% ABI-safe `AV_CODEC_ID_AV2` (appended after `AV_CODEC_ID_IMM6` before `0x10000`) with zero-copy `AVBufferPool` `libdav2d` wrapper (`libavcodec/libdav2d.c`), lazy `dav2d_apply_grain()`, full HDR10/colorimetry/SAR/frame-reordering support, native Section-5 OBU demuxer (`libavformat/av2dec.c`, `.av2`/`.obu`), and container wiring for **IVF** (`AV02`), **Matroska** (`V_AV2`), and **ISOBMFF/MP4** (`av02`/`av2C`).
   - Ships **16 standalone BSD-2-Clause `dav2d` (`3a55fdf`) patches** ([`patches/dav2d/README.md`](patches/dav2d/README.md) · [`patches/dav2d/UPSTREAMING.md`](patches/dav2d/UPSTREAMING.md)) accelerating x86-64 AVX2 10/12-bit HDR and Apple Silicon ARM64 NEON across CCSO, GDF, Wiener, STX, MSAC, Deblock16, 32x32/64x64 ITX, Angular `Z1/Z2/Z3`, `CFL`/`MHCCP`/`DIP`, `ext_warp4x4`, and all `10/10` `refmvs` kernels (plus a 16bpc `checkasm` OOB bugfix). In **CI Run `#119`** (zero PGO, 1T, 100% SHA-256 bit-exact + IVF/MKV roundtrip), end-to-end AV2 decoding jumps **`3.50x`** (`104.5 -> 29.8 ms`, 10b 4:2:2) and **`2.52x`** (`39.2 -> 15.6 ms`, 10b 4:4:4) on Linux AMD EPYC 9V74, and **`2.33x`** (`95.3 -> 40.9 ms`, 8b) / **`2.30x`** (`83.0 -> 36.1 ms`, 10b 4:2:2) on Apple Silicon M1.
8. **Deckard Lossless Audio (FLAC & ALAC x86-64 AVX2/AVX-512 + Apple Silicon ARM64 NEON) & Mezzanine Slice-MT Overhaul (`patches/upstream/0032`–`0036`)**
   - **ALAC (`0034`):** First branchless zero-STLF register-sliding-window prefix-sum adaptive LPC with 32-bit in-register coefficients and 5-cycle `vpmuldq` dot product (AVX2 `orders 4..8`) + zero-`mul` NEON `ext` sliding window (ARM64 `orders 7..8`), AVX2 `decorrelate_stereo` (`15.28x` vs C / `1.79x` vs SSE4 on Skylake-X; `3.27x` vs C / `2.13x` vs SSE4 on Xeon) and `append_extra_bits_{mono,stereo}` (`14.20x–14.99x` vs C / `1.72x–1.83x` vs SSE2), plus a 64-bit cached Rice decoder: **`1.71x`** 16-bit & **`1.68x`** 24-bit on Linux GCC Zero-PGO (`AMD EPYC 7763`), **`1.21x`** 16-bit & **`1.34x`** 24-bit on Apple Silicon M1, and **`2.29x`** 16-bit (`287.45 -> 125.29 ms`) / **`2.15x`** 24-bit (`301.01 -> 140.01 ms`) on Win64 `clang-cl` (Zero-PGO, bit-exact FNV-64).
   - **FLAC (`0033`):** Zero-STLF dual-accumulator GPR-pipelined `lpc16`/`lpc32` (`orders 1..12` x86-64, `1..8` ARM64) + store-aligned `vpalignr`/`ext` Block-8 AVX2 (`lpc16`), Block-4 AVX2 / Block-8 AVX-512 (`lpc32`), and `smlal`/`ext` Block-4 ARM64 NEON, 2x-unrolled store-port AVX2 stereo decorrelation (`6.12x–13.80x` vs C / `1.30x–2.08x` vs SSE2/SSSE3) and `wasted_{32,33}` (`2.00x–2.06x`), ARM64 NEON `indep2_{16,32}` (`6.08x`/`6.88x`), and a 64-bit cached Rice decoder: **`+47.2%`** 16-bit L5 & **`+17.2%`** 24-bit L8 on Linux GCC Zero-PGO (`AMD EPYC 7763`), **`1.97x`** 16-bit L5 & **`1.43x`** 24-bit L8 on Apple Silicon M1, and **`+30.8%`** 16-bit L5 (`71.56 MS/s`) / **`+33.0%`** 24-bit L8 (`67.66 MS/s`) on Win64 `clang-cl` (Zero-PGO, bit-exact FNV-64).
   - **Core-Pinned `slicethread` + Mezzanine Slice-MT (`0032`, `0035`, `0036`):** Static core-pinned worker IDs with 1-cache-line `dispatch_word` + `sleeping_mask` wake and burst-aware spinning (`0.0 us/call` idle overhead at 60 Hz), 2-row strip ProRes dispatch with cached `qmat` and 100% read-only `ctx->slices[]`, and 64B-aligned `RowContext` + flat 10.3 KiB L1 VLC LUTs + live 64-bit bitreader + exact DC-only splat in `dnxhddec.c`: Linux GCC Zero-PGO 4K DNxHR HQX **`+38.4%` 1T** (`38.94 fps`) & **`+11.3%` 4T Slice-MT** (`51.88 fps`), 4K ProRes 422 HQ **`+20.4%` 1T** & **`+12.1%` 4T Slice-MT**; Apple M1 4K DNxHR HQX **`1.65x` 1T** (`33.14 fps`) & **`1.41x` 3T Slice-MT** (`40.16 fps`); Win64 `clang-cl` 4K DNxHR HQX **`+36.4%` 1T** (`71.17 fps`) & **`+24.2%` 12T Slice-MT** (`349.31 fps`), 4K ProRes 422 HQ **`399.26 fps`** (`+22.3%`), 8K ProRes 422 HQ **`93.63 fps`** (`+30.8%`), and 8K ProRes 4444 12-bit **`59.19 fps`** (`+63.5%` vs prior 12T Frame-MT with zero frame-queue latency).
9. **Deckard GIF: New State-of-the-Art GIF Decoder (`libavcodec/gifdec.c`, `gifdsp`, `gif_parser.c`, `libavformat/gifdec.c`, patch `0028`)**
   - Decoupled from `libavcodec/lzw.c` (zero TIFF risk) with a **32 KB L1D-resident single-array `LzwEntry8` dictionary** (`uint64_t dict[4097]`, branchless 7-byte inline emission + non-overlapping forward copies), decoupled batch SIMD LZW code unpacking (`AVX2` `11.37x`, `ARM64 NEON` `5.96x`), 4-tier SIMD palette expansion & transparent compositing (**`AVX2`** `10.87x` pal16 / `8.70x` pal32 / `4.76x` pal16-trans, **`AVX-512 ICL` `vpermi2b`** `3.64x` pal256 / `3.90x` inplace trans / `2.45x` oop trans, **`ARM64 NEON`** 6/6 wins `1.50x–5.96x` on Apple M1), **two-stage `FF_THREAD_FRAME` parallel LZW + 128-row pipelined `ProgressFrame` compositing** (TSan 0-race verified), O(1) sub-block jumping in `gif_parser.c`, and single-pass indexed O(log N) seeking in `libavformat/gifdec.c`.
   - **Beats both Upstream FFmpeg 9.1 and Google Wuffs v0.4 (Chrome's decoder)** across every tested GIF with **Zero PGO** and **100% bit-exact FNV-64 pixel-hash parity**: **`1.50x–3.32x`** vs Wuffs on 1 thread on AMD Zen 5 (`harvesters.gif`: **`0.954 ms` = `1.05 GP/s` single-core**, **`3.25x`** vs Wuffs / **`5.17x`** vs FFmpeg 9.1), **`1.56x–2.97x`** vs Wuffs on 1 thread on AMD Zen 4, up to **`4.19x`** vs Wuffs / **`8.24x`** vs FFmpeg 9.1 on 4 Linux cores, and up to **`7.81x`** vs Wuffs / **`13.28x`** vs FFmpeg 9.1 (**`1.38–1.57 GP/s`** on 1080p cinema GIFs) on 6-core Win64 `clang-cl`.
10. **Wave 8 — Open-Source LGPL-2.1+ Pro & Studio Encoders (`prores_ks`, `prores_aw`, `dnxhd`, `v210enc`, `exr`, `png`, `utvideo`, `ffv1`, `flac`, `alac` — x86-64 AVX2/AVX-512/F16C + Apple Silicon ARM64 NEON, Zero GPL)**
   - **ProRes (`prores_ks` / `prores_aw` + Shared 10b/8b FDCT + ARM64 64-bit `put_bits.h`):** Fused AVX2/NEON `quant_enc_acs` (`21.14x`), `alpha_scan_run` (`14.29x` AVX2 / `10.69x` NEON), `transpose_scan` (`10.29x` AVX2 / `12.78x` NEON), `fdct_10` (`4.21x` AVX2) — real 4K `prores_ks` 422 HQ **`11.84x`** 1T / **`11.39x`** 12T Win64 & **`4.75x`** 1T / **`8.31x`** 10T (`148.3 fps`) Apple M4; 4K 4444 **`12.34x`** 1T Win64 & **`8.48x`** 10T (`106.5 fps`) M4; `prores_aw` **`3.69x–3.87x`** Win64 / **`2.17x–2.20x`** (`177.8 fps` 10T) M4 (**24/24 bit-exact SHA-256 across all 4 binaries**).
   - **Avid DNxHR/DNxHD + `v210enc` ARM64 NEON:** Composes with shared SIMD `fdct_10`, eliminates `3.45 GB` redundant `mb_rc` `memset`s — 4K `dnxhr_hqx` 10b **`2.85x`** 1T / **`4.50x`** MT Win64 & **`2.27x`** 1T / **`4.38x`** (`280.9 fps`) M4; 4K `dnxhr_hq` 8b **`5.71x`** MT Win64 / **`5.07x`** (`400.7 fps`) M4; `v210enc` NEON **`3.51x`** (8b) / **`1.98x`** (10b) -> **`2.29x`** (`641.1 fps`) 4K E2E on M4 (**100% bit-exact**).
   - **OpenEXR Slice-MT + `AV_CPU_FLAG_F16C`:** `float_to_half` **`25.45x`** F16C / **`74.55x`** AVX-512, `reorder_and_predict` **`12.37x`** AVX2 / **`19.57x`** AVX-512, `rle_compress` **`3.89x–7.02x`** AVX2 / **`4.27x–4.84x`** NEON (plus fixes upstream 2-byte-tail + 1B OOB bug -> **`-19.0%` smaller** lossless EXR RLE) — 4K `gbrpf32le` ZIP1/ZIP16 Slice-MT **`5.56x–6.06x`** Win64 / **`5.73x–6.34x`** M4, deterministic 1T==MT SHA-256.
   - **PNG Slice-MT + `llvidencdsp` + `bswapdsp` NEON + UtVideo:** Fused `eval_mixed_costs_3` (`8.68x` AVX2 / `28.94x` AVX-512 / `3.45x` NEON), Same-ISA `sub_paeth_prediction_3` (`2.15x` AVX2 / `2.82x` AVX-512 / `3.49x` NEON), `sub_left_predict` (`34.8x` AVX2 / `15.66x` NEON) — 4K Slice-MT PNG **`4.05x`** Win64 / **`4.79x`** M4 (100% lossless & `AV_CODEC_FLAG_BITEXACT`), 4K UtVideo **`3.24x–3.82x`** MT Win64 / **`8.32x–9.38x`** MT M4 (bit-identical).
   - **FFV1 Archival Lossless (`v0`/`v1`/`v3`/`v4`) + Branchless RangeCoder:** `row_pred_ctx_16` **`13.85x–24.62x`** AVX2 / **`21.59x–30.93x`** AVX-512, `encode_line_ac` **`1.40x–1.56x`** x86 / **`2.13x–2.32x`** ARM64, `rgb_rct` up to **`7.90x`** — 4K FFV1 **`1.47x–2.05x`** 1T / **`1.35x–1.93x`** MT Win64 & **`1.40x–1.83x`** 1T M4 (**49/49 bit-exact SHA-256**).
   - **Clean-Room LGPL-2.1+ FLAC, ALAC & Shared LPC (Zero GPL!):** Replaces `#if CONFIG_GPL` `flac_dsp_gpl.asm` with clean-room LGPL-2.1+ AVX2/FMA3/AVX-512 & ARM64 NEON/SWAR across `lpc` (`16.4x` AVX-512 / `11.1x` FMA3 / `8.73x` NEON), `flacencdsp` (`10.4x` AVX-512 / `6.3x` AVX2 / `5.61x` NEON), and `alacencdsp` — real 48 kHz **16/16 bit-identical SHA-256**: FLAC 16b L5/L8/L12 **`2.08x / 2.96x / 4.90x`** Win64 & **`1.81x / 2.28x / 2.96x`** M4; FLAC 24b L8 **`2.67x`** (`3.04x` MT) Win64 & **`2.12x`** M4; ALAC 16b/24b **`2.06x / 2.68x`** Win64 & **`2.25x / 2.12x`** M4.
11. **Wave 9 — Cinema DCP, VFX Plates, Live Stage & Native LGPL Audio Exports (`j2kenc`, `cfhd`/`cfhdenc`, `hap`/`hap_q`, `dpx`, `ljpeg`/`mjpeg`, `aac`, `opus` — x86-64 AVX2/AVX-512 + Apple Silicon ARM64 NEON, Zero GPL)**
   - **JPEG 2000 Cinema DCP Encoder (`j2kenc`, `45de997dba`):** Shared `CONFIG_JPEG2000DSP` + AVX2/AVX-512/NEON forward DWT & quantization SIMD + dual-granularity Slice-MT — 4K 12-bit DCP encode **`10.62x–11.78x`** on Apple M4 and **`9.98x–11.62x`** on Win64.
   - **GoPro CineForm (`cfhd` / `cfhdenc`, `ab529e0787`):** Frame-MT race fix + Slice-MT + 12-bit VLC LUTs + row-major AVX2/AVX-512/NEON wavelet SIMD — **`6.56x–8.59x`** 1T decode and **`12.83x–18.14x`** MT encode on Apple M4 (**`3.09x–7.48x`** Win64).
   - **HAP / HAP Q Live Stage (`hapdec`, `hapenc`, `texturedsp`, `401aa0ed36`):** Clean-room native LGPL-2.1+ Snappy compressor (removing external `libsnappy`/`-lstdc++`) + MT chunks + Frame-MT — `dec_dxt5ys_row` **`37.02x`** AVX-512 / **`12.82x`** AVX2 / **`5.38x`** NEON; 4K `hap_q` decode **`12.02x`** Win64 / **`5.91x`** M4; 4K `hap_q` snappy16 encode **`10.03x`** Win64 / **`10.70x`** M4.
   - **DPX & CinemaDNG / LJPEG / MJPEG (`845c4de4fe`):** `dpxdsp` + `x86/bswap16_buf` (`31.30x` AVX-512) + `mjpegdsp` + DRI Slice-MT — 4K DPX **`3.24x–3.70x`** Win64 / **`2.67x–2.69x`** M4; 4K LJPEG encode **`5.06x–6.85x`** M4 / **`4.15x–5.53x`** Win64.
   - **Native LGPL Audio Encoders (`aac` `5de38748e1`, `opus` `9e1610f4fe`):** `nmr_trellis` (`16.10x` AVX-512 / `7.27x` AVX2 / `6.96x` NEON), `psy_hp_filter`, `quant_bands` + `size%8==4` tail fix (`2.23x–2.64x` Win64 / `1.48x–1.71x` M4; enabled in Linux/CI for open-source verification while commercial Windows/macOS builds use OS-native `aac_mf`/`aac_at`); `celt_pvq` (`16.46x` AVX-512 / `9.97x` AVX2 / `8.27x` NEON) + `PsyBandCache` + shared `libavutil/tx` `mdct_fwd` (`6.35x` AVX2+FMA3 / `3.68x` NEON -> **`4.18x–4.28x`** Win64 / **`4.12x–4.25x`** M4 Opus encode) + upstream `libavcodec/opus/rc.c:166` shift-by-32 UB fix (`0d152a70c7`).
12. **Hardened, Reproducible Windows x64 LGPL Builds (`clang-cl 23.1.7` ThinLTO+PGO & `MSVC LTO`, `scripts/build_win64_msvc.ps1`)**
   - **Shipping `clang-cl 23.1.7 + lld-link` ThinLTO + IR-PGO Win64 SDK (`deckard-9.1-p10`):** Full Wave 1–9 codec matrix with **`HAVE_INLINE_ASM=1`**, **`16.45 MiB`** total 6-DLL footprint, `1,104/1,104` exact ABI exports, OS-native `aac_mf` (software `aac` encoder omitted on commercial Win64/macOS builds), `/Brepro`, `/DYNAMICBASE`, `/HIGHENTROPYVA`, `/NXCOMPAT`, and **zero local filesystem path or `.pdb` leaks**.
   - **Standalone `MSVC --enable-lto` (`/GL` + `/LTCG`) build (`scripts/build_win64_msvc.ps1`):** Also published on every release tag with `dav1d` (`+22` patches), `dav2d` (`+16` patches), `zlib-ng 2.3.3`, and optional LGPL NVENC/CUVID/CUDA-LLVM filters.

---

## 1. Controlled Same-Compiler Linux GCC Zero-PGO Real-Footage A/B (Wave 7 · CI Run `#119`, `HAVE_INLINE_ASM=1`, Zero PGO, Zero LTO)

To remove every compiler, inline-assembly, and PGO confounder, CI builds **Upstream FFmpeg 9.1 (`0cad0744d7`) + Stock `libdav1d 1.5.5`** and **Deckard FFmpeg 9.1 (`0f6055c1dd`) + Deckard `libdav1d 1.5.5` (`22` patches)** with the **exact same Ubuntu 24.04 `gcc 13.3.0` compiler, identical flags, `HAVE_INLINE_ASM=1` verified on both sides, zero PGO, and zero LTO**, then runs `bench/bench_linux_e2e.c` in **5-round interleaved A/B** across 100% public real footage (`repo.jellyfin.org/test-videos/`, Wikimedia Commons, `fate-suite.ffmpeg.org`, **`6/6` GREEN CI Run [`#119`](https://github.com/timsoret/deckard-ffmpeg/actions/runs/51771400412)** on `Intel Xeon 6975P-C` + `AMD EPYC 9V74`):

| Public Real Workload (`GCC 13.3.0` · `HAVE_INLINE_ASM=1` · Zero PGO / Zero LTO · Run `#119`) | Upstream FFmpeg 9.1 | Deckard FFmpeg 9.1 (`0f6055c1dd`) | Pure Code Speedup | Parity |
|---|---:|---:|---:|---|
| Cue-less 4K60 HEVC MKV: `av_seek_frame(20s)` (Xeon 6975P-C) | `11.94 ms` | **`0.17 ms`** | **`70.63x`** (`64.45x` EPYC 9V74) | EXACT (`pts=20000`) |
| 1080p DNxHR 12b MOV (`fate-suite`): Metadata Probe (`OPEN+FSI`, Xeon 6975P-C) | `5.64 ms` | **`0.50 ms`** | **`11.33x`** (`9.52x` EPYC 9V74) | EXACT |
| `swscale` 4K10 -> 1080p BGRA (Lanczos full-chroma, 1T, EPYC 9V74 / Xeon) | `38.48` / `18.40 ms` | **`4.35`** / **`3.75 ms`** | **`8.84x`** / **`4.91x`** | `0` diffs vs C |
| `swscale` 4K10 -> 1080p BGRA (bicubic full-chroma, 1T, EPYC 9V74 / Xeon) | `26.33` / `14.37 ms` | **`3.69`** / **`3.23 ms`** | **`7.14x`** / **`4.45x`** | `0` diffs vs C |
| `swscale` 4K10 -> 1080p P010LE (bicubic, 1T, EPYC 9V74 / Xeon) | `22.57` / `12.10 ms` | **`3.39`** / **`2.73 ms`** | **`6.65x`** / **`4.43x`** | `0` diffs vs C |
| **Next-Gen AV2 (`dav2d`) 10b 4:2:2 / 4:4:4 HDR (1T, EPYC 9V74)** | `104.5` / `39.2 ms` | **`29.8`** / **`15.6 ms`** | **`3.50x`** / **`2.52x`** | SHA-256 EXACT |
| 1080p60 VP9 WebM (*Big Buck Bunny*): Metadata Probe (Xeon 6975P-C) | `2.19 ms` | **`0.91 ms`** | **`2.42x`** (`2.54x` EPYC 9V74) | EXACT |
| `swscale` 4K10 -> 1080p NV12 (bilinear, 1T, EPYC 9V74 / Xeon) | `5.04` / `2.89 ms` *(±1 diffs)* | **`2.14`** / **`1.40 ms`** | **`2.35x`** / **`2.06x`** | **`0` diffs vs C** |
| 4K60 AV1 10b HDR10: Exact Seek (`13.7s`, 4T, `libdav1d`, Xeon 6975P-C) | `1,669.84 ms` | **`933.31 ms`** | **`1.79x`** (`1.79x` EPYC 9V74) | EXACT |
| 4K ProRes 4444 12b (real 4K HDR10 src): Decode 1T / MT Slice (Xeon) | `18.87` / `29.37 fps` | **`28.59`** / **`34.55 fps`** | **`1.52x`** / **`+17.64%`** | EXACT FNV-64 |
| 4K DNxHR HQX 10b (real 4K HDR10 src): Decode 1T / MT Slice (Xeon) | `33.60` / `54.92 fps` | **`49.05`** / **`63.59 fps`** | **`+45.98%`** / **`+15.79%`** | EXACT FNV-64 |
| 4K ProRes 422 HQ 10b (real 4K HDR10 src): Decode 1T / MT Slice (Xeon) | `35.60` / `54.93 fps` | **`49.15`** / **`64.97 fps`** | **`+38.06%`** / **`+18.28%`** | EXACT FNV-64 |
| FLAC 16b 44.1 kHz L5 / 24b 96 kHz L8 (`fate-suite`, 1T, EPYC / Xeon) | `8.77` / `40.03 ms` | **`5.13`** / **`30.66 ms`** | **`1.71x`** / **`+30.55%`** | EXACT FNV-64 |
| ALAC 16b CoreAudio / 24b 96 kHz (`fate-suite`, 1T, EPYC / Xeon) | `31.28` / `151.14 ms` | **`18.89`** / **`88.81 ms`** | **`1.66x`** / **`1.70x`** | EXACT FNV-64 |
| **4K60 HEVC 8b SDR: Decode 1T (Pure AVX2 `-avx512`, EPYC 9V74 / Xeon)** | `46.48` / `44.38 fps` | **`51.22`** / **`47.92 fps`** | **`+10.20%`** / **`+7.98%`** | SHA-256 EXACT |
| **4K60 HEVC 10b HDR10: Decode 1T (Pure AVX2, EPYC 9V74 / Xeon)** | `44.12` / `44.28 fps` | **`47.67`** / **`47.59 fps`** | **`+8.05%`** / **`+7.48%`** | FULL SHA-256 EXACT |
| **1080p60 VP9 WebM (*BBB*): Decode 1T (EPYC 9V74 / Xeon 6975P-C)** | `625.48` / `677.99 fps` | **`679.78`** / **`722.53 fps`** | **`+8.68%`** / **`+6.57%`** | EXACT FNV-64 |
| **4K60 H.264 MP4: Decode 1T (EPYC 9V74 / Xeon 6975P-C)** | `53.09` / `69.17 fps` | **`54.39`** / **`70.14 fps`** | **`+2.45%`** / **`+1.40%`** | EXACT FNV-64 |
| 1080p60 / 4K60 H.264 MP4 (no VUI `bitstream_restriction_flag`): Probe | `7.42` / `22.96 ms` | `7.20` / `22.03 ms` | `+3.15%` / `+4.22%` | *(post-`#11` 7-frame fallback)* |
| 4K60 AV1 10b HDR10 (no film-grain, `libdav1d`): Decode 1T / 4T | `45.31` / `96.51 fps` | `44.64` / `95.98 fps` | `-1.48%` / `-0.55%` | EXACT *(grain/resize clips `+3–6%`)* |

### 1b. Deckard GIF: Same-Compiler Linux GCC Zero-PGO 3-Way SOTA vs Upstream FFmpeg 9.1 & Google Wuffs v0.4 (Chrome)

Measured in public CI with **identical Ubuntu 24.04 `gcc 13.3.0`, Zero PGO, Zero LTO, 5 interleaved rounds, in-memory 4 B/px BGRA canvas** across Google Wuffs' own official benchmark corpus (`harvesters.gif`, `hibiscus.regular.gif`, `hibiscus.primitive.gif`, `gifplayer-muybridge.gif`, `bricks-dither.gif`) plus real 1080p/720p cinema GIFs (`7/7` **100% bit-exact FNV-64 pixel-hash match** across Stock FFmpeg 9.1, Google Wuffs v0.4, Deckard 1T, and Deckard 4T; standalone LGPL-2.1+ patch `0028` cleanly decoupled from `lzw.c`, `3,111/3,111` FATE + TSan 0-race + ASan/LSan/UBSan 0-leak):

| Real GIF Workload (`AMD EPYC 9V45` Zen 5 · `GCC 13.3.0` · Zero PGO · AVX-512 VBMI) | Stock FFmpeg 9.1 | Google Wuffs v0.4 (Chrome) | Deckard GIF (1T) | 1T vs Wuffs / vs FF9.1 | Deckard GIF (4T) | Bit-Exact FNV-64 |
|---|---:|---:|---:|---:|---:|---|
| **`harvesters.gif`** (Wuffs flagship `1000k` bench) | `4.931 ms` | `3.096 ms` | **`0.954 ms`** (`1.05 GP/s`!) | **`3.25x`** / **`5.17x`** | - | EXACT (`d1f9c9bb`) |
| **`hibiscus.regular.gif`** (Wuffs `100k_realistic`) | `0.696 ms` | `0.408 ms` | **`0.123 ms`** | **`3.32x`** / **`5.66x`** | - | EXACT (`18a140eb`) |
| **`hibiscus.primitive.gif`** (Wuffs `100k_artificial`) | `0.484 ms` | `0.137 ms` | **`0.061 ms`** | **`2.25x`** / **`7.93x`** | - | EXACT (`4e766d58`) |
| **`gifplayer-muybridge.gif`** (380-frame animation) | `12.749 ms` | `3.716 ms` | **`1.872 ms`** | **`1.99x`** / **`6.81x`** | - | EXACT (`af109f41`) |
| **`bricks-dither.gif`** (Wuffs dither bench) | `0.053 ms` | `0.030 ms` | **`0.020 ms`** | **`1.50x`** / **`2.65x`** | - | EXACT (`ec80f27d`) |
| **`real_1080p_dither256.gif`** (1080p 256-color cinema) | `166.216 ms` | `78.881 ms` | **`32.609 ms`** | **`2.42x`** / **`5.10x`** | **`25.17 ms`** (**`3.13x`** W / **`6.60x`** FF) | EXACT (`4a5e1078`) |
| **`real_720p_delta_trans.gif`** (720p delta transparent) | `78.585 ms` | `39.979 ms` | **`15.280 ms`** | **`2.62x`** / **`5.14x`** | **`9.54 ms`** (**`4.19x`** W / **`8.24x`** FF) | EXACT (`a5ec6805`) |

- **Additional Verified CPUs & Battle-Test Hardening (Zero PGO, Bit-Exact FNV-64):**
  - **AMD EPYC 9V74 (Zen 4, Linux GCC 13.3.0 CI):** **`1.56x–2.99x`** vs Wuffs 1T (`harvesters.gif`: `3.683 -> 1.233 ms` = **`2.99x`**; `hibiscus.regular.gif`: **`2.94x`**), up to **`3.92x`** vs Wuffs / **`7.99x`** vs FFmpeg 9.1 on 4T.
  - **Intel Xeon 6975P-C (Granite Rapids, Linux GCC 13.3.0 CI):** **`1.66x–2.79x`** vs Wuffs 1T (`harvesters.gif`: `3.675 -> 1.412 ms` = **`2.60x`**; `hibiscus.regular.gif`: **`2.79x`**), up to **`3.43x`** vs Wuffs / **`7.21x`** vs FFmpeg 9.1 on 4T.
  - **Intel Core i7-7800X (Skylake-X, Win64 `clang-cl 23.1.7 -O3`, AVX2-only):** **`1.47x–3.15x`** vs Wuffs 1T (`10/10` bit-exact FNV-64 across Wuffs corpus + Wikimedia `Newtons_cradle` + 1080p cinema GIFs), up to **`7.81x`** vs Wuffs / **`13.28x`** vs Stock FFmpeg 9.1 on 6T (`cinema_1080p_dither256.gif`: `598.6 -> 352.3 Wuffs -> 128.4 1T -> 45.1 ms 6T`, **`1.38 GP/s`**; `cinema_1080p_pal16.gif`: **`1.57 GP/s`** E2E 6T).
  - **Battle-Tested Hardening:** Verified across **125 real-world/Wuffs/FATE/Skia/libgd/image-rs & spec-torture GIFs** (`125/125` 1T SIMD == C, `125/125` 1T == 6T MT including `4200x4200` 17.64 MPix fallback, `125/125` held-ref OOP, `125/125` 17-byte non-seekable pipe, `125/125` custom `trans_color`, monotonic `-ignore_loop 0` looping), **1,000/1,000** random seeks (1T & 6T), **6,000/6,000** mutated fuzz decodes (`0` crashes, `0` hangs), and permanent ASan/LSan/UBSan Test `#22` (`11/11` regression fortress).
  - **Apple Silicon M1 (`macos-15` CI, Apple Clang Zero-PGO, 7/7 exact FNV-64):** Beats both Upstream FFmpeg 9.1 and Google Wuffs v0.4 on every single GIF: **`1.25x–1.97x`** vs Wuffs 1T (`harvesters.gif`: `2.11 ms` = **`1.79x`** W / **`3.16x`** FF; `hibiscus.regular.gif`: `0.24 ms` = **`1.97x`** W / **`3.88x`** FF; `gifplayer-muybridge.gif`: `3.60 ms` = **`1.32x`** W / **`4.07x`** FF), **`2.54x`** vs Wuffs / **`5.32x`** vs FF9.1 on 3T (`real_1080p_dither256.gif`: `249.06 -> 46.79 ms`), with **8/8 ARM64 NEON `checkasm` wins (`1.06x–11.32x`, zero regressions)**.
  - **x86-64 `checkasm --test=gifdsp --bench` (Linux GCC CI):** `unpack_lzw_codes_avx2` **`11.37x`**, `expand_pal16_avx2` **`10.87x`**, `expand_pal32_avx2` **`8.70x`**, `composite_trans_pal16_inplace_avx2` **`4.76x`**, `read_palette_avx2` **`4.18x`**, `composite_trans_inplace_avx512icl` **`3.90x`** (`1.48x` AVX2), `expand_pal256_avx512icl` **`3.64x`** (`1.32x` AVX2), `composite_trans_oop_avx512icl` **`2.45x`** (`1.64x` AVX2), `fill_u32_avx2` **`1.98x`**.

### 1c. Apple Silicon ARM64 Same-Compiler Clang Zero-PGO Real-Footage A/B (`macos-15` Apple M1 VM, 5-Run CI Medians)

Shared cloud macOS VMs exhibit occasional per-run host contention spikes. To keep every headline figure audit-safe, all Apple M1 CI ratios below report **conservative 5-run medians across consecutive passing CI Runs `#125`–`#129`** (identical Apple Clang, Zero PGO, 5 interleaved rounds per run, 100% public real footage, bit-exact `c_diffs=0` / FNV-64 / SHA-256 parity against clean Upstream FFmpeg 9.1 `0cad0744d7` and Stock `dav2d 3a55fdf`):

| Public Real Workload (`Apple M1 (Virtual)` 3C · Apple Clang · Zero PGO · 5-Run Median R#125–R#129) | Representative Run Timing (`Up -> Deckard`) | 5-Run Median Speedup | Parity |
|---|---:|---:|---|
| `swscale` 4K10 -> 1080p BGRA (Lanczos3 full-chroma, 1T / 3T) | `38.00 -> 6.39 ms` / `33.80 -> 4.00 ms` | **`5.06x`** (1T) / **`9.83x`** (3T) | **`c_diffs=0`** |
| `swscale` 4K10 -> 1080p BGRA (bicubic full / half, 1T) | `21.70 -> 4.23 ms` / `19.58 -> 6.09 ms` | **`5.13x`** / **`3.22x`** | **`c_diffs=0`** |
| `swscale` 4K10 -> 1080p P010LE (bicubic, 1T / 3T) | `16.57 -> 4.15 ms` / `16.68 -> 3.19 ms` | **`4.17x`** (1T) / **`9.80x`** (3T) | **`c_diffs=0`** |
| **Next-Gen AV2 (`dav2d`) 8b-bus / 10b-422-tools (1T)** | `86.5 -> 35.4 ms` / `82.6 -> 35.4 ms` | **`2.45x`** / **`2.31x`** | SHA-256 EXACT |
| 4K DNxHR HQX 10-bit: Decode 1T / 3T Slice-MT | `20.13 -> 38.08 fps` / `30.71 -> 45.95 fps` | **`2.01x`** (1T) / **`1.50x`** (3T) | EXACT FNV-64 |
| 1080p DNxHR 12-bit: Decode 1T | `55.41 -> 74.64 fps` | **`1.35x`** | EXACT FNV-64 |
| 4K ProRes 422 HQ 10-bit: Decode 1T / 3T Slice-MT | `20.76 -> 31.25 fps` / `36.71 -> 45.79 fps` | **`1.47x`** (1T) / **`1.25x`** (3T) | EXACT FNV-64 |
| 4K ProRes 4444 12-bit: Decode 1T | `14.09 -> 19.32 fps` | **`1.38x`** | EXACT FNV-64 |
| FLAC 16-bit 44.1 kHz L5 / 24-bit 96 kHz L8 (`fate-suite`, 1T) | `9.98 -> 5.36 ms` / `45.90 -> 30.20 ms` | **`1.86x`** / **`1.52x`** | EXACT FNV-64 |
| ALAC 16-bit CoreAudio / 24-bit 96 kHz (`fate-suite`, 1T) | `23.80 -> 18.62 ms` / `132.02 -> 99.50 ms` | **`1.28x`** / **`1.33x`** | EXACT FNV-64 |
| Real GIFs (7-GIF 3-Way SOTA vs Google Wuffs v0.4, 1T / 3T) | `harvesters`: **`1.84x` W** · `hibiscus`: **`1.99x` W** · `1080p 3T`: **`2.29x–2.54x` W** | **`1.18x–1.99x`** 1T vs Wuffs | **7/7 EXACT** |
| Local Bare-Metal Apple M4 (10-Core): 4K HEVC / VVC / J2K / Wave 8–9 / Audio NEON | baseline -> Deckard | **`+7.96%`** 4K HEVC · **`+10.12%`/`+6.82%`** VVC · **`2.65x`/`2.13x`** J2K dec · **`10.6x–11.8x`** J2K enc · **`6.6x–8.6x`** CFHD dec · **`2.19x`** TrueHD · **`+15.4%`** AC-3 · **`+12.3%`** HE-AAC | SHA-256 EXACT |

---

## 2. Win64 Real-Footage Cinema Benchmarks vs Official BtbN GCC 16.2.0 (`Zero PGO` & `Shipping PGO`)

> **Baseline policy:** All headline Windows tables below lead with **Official BtbN GCC 16.2.0 (`9.1`, `0cad0744d7`)** (the real-world Windows build linked from `ffmpeg.org` with full GNU inline assembly enabled). `Stock MSVC -O2` is retired from headline tables and kept only in the PGO/compiler attribution table further below.

Measured via 5-run uncontended benchmarks (`bench_ffmpeg` with display-ready D3D11VA target-frame GPU sync & pre-flush ghost-frame guard) on **Windows 10 x64** (Intel Core i7-7800X 6C/12T @ 3.5 GHz, NVIDIA GTX 1070 D3D11VA), comparing **Official BtbN GCC 16.2.0 (`9.1`)**, **Deckard Win64 LTO (Zero PGO)** (`ee8146c89c`), and **Deckard Win64 LTO + PGO** (`staging-p9.3`, `eecf667961`) with **100% identical FNV-64 decoded pixel hashes across all 9 real files**:

| Real Cinema Workload (Windows 10 x64, 100% Real Footage) | Metric | Official BtbN GCC 16.2 (`9.1`) | Deckard Win64 LTO **(Zero PGO)** | Deckard Win64 LTO **+ PGO** | Speedup vs BtbN (Zero PGO / PGO) |
|---|---|---:|---:|---:|---:|
| 4K H.264 MP4 `C0115.MP4` (199 MB, `avcC` w/ `bitstream_restriction_flag`) | Metadata Probe (`OPEN+FSI`) | `98.95 ms` | **`4.38 ms`** | **`3.10 ms`** | **`22.6x`** / **`31.9x`** |
| 4K H.264 MP4 `C0115.MP4` (199 MB, D3D11VA) | Keyframe / Exact Seek | `17.64` / `45.14 ms` | **`14.76`** / **`41.77 ms`** | **`14.67`** / **`41.33 ms`** | **`+19.5%`** / **`+20.2%`** KF |
| 10.3 GB 4K H.264 Long-GOP MKV (D3D11VA) | Cold Open / KF / Exact | `8.91` / `8.12` / `493.5 ms` | **`1.19`** / **`4.79`** / **`434.2 ms`** | **`0.91`** / **`4.79`** / **`434.1 ms`** | **`7.49x`** / **`9.79x`** Open (`1.70x` KF) |
| 13.9 GB 1080p H.264 MKV (D3D11VA) | Cold Open / KF / Back | `17.73` / `3.89` / `16.48 ms` | **`2.63`** / **`2.43`** / **`14.09 ms`** | **`2.73`** / **`2.49`** / **`13.94 ms`** | **`6.74x`** / **`6.49x`** Open (`1.60x` KF) |
| 26.4 GB 2K H.264 MP4 (181k index entries, D3D11VA) | Cold Open / KF / Back | `60.25` / `4.11` / `24.42 ms` | **`21.34`** / **`3.01`** / **`21.63 ms`** | **`21.08`** / **`2.92`** / **`19.54 ms`** | **`2.82x`** / **`2.86x`** Open (`+40.8%` KF) |
| 60.8 GB 4K HEVC 10-bit HDR MKV (D3D11VA) | Cold Open / KF / Exact | `8.40` / `13.82` / `64.78 ms` | **`6.81`** / **`13.13`** / **`63.59 ms`** | **`6.01`** / **`13.72`** / **`62.57 ms`** | **`+23.3%`** / **`+39.8%`** Open |
| 15.5 GB 4K 10-bit AV1 HDR MKV (~6.8 s GOP, SW) | Exact Seek / Back Scrub | `1,467.4` / `949.5 ms` | **`614.1`** / **`627.8 ms`** | **`681.7`** / **`505.3 ms`** | **`2.39x`** / **`2.15x`** Exact (`1.88x` Back) |
| 4.1 GB 1080p ProRes 422 HQ 10-bit MOV (SW) | Sequential / KF Seek | `1,034.3 fps` / `2.61 ms` | **`1,677.4 fps`** / **`1.51 ms`** | **`1,552.3 fps`** / **`1.29 ms`** | **`+62.2%`** / **`+50.1%`** (`2.02x` KF) |
| 4K60 HEVC 10-bit HDR10 MP4 (140 MB, SW) | Sequential Decode | `112.32 fps` | **`126.33 fps`** | `100.45 fps`* | **`+12.5%`** (Zero PGO) |

*\*Toolchain finding: standard non-aggressive MSVC `/USEPROFILE` (`staging-p9.3`) size-optimizes unprofiled functions in `avcodec-63.dll`, which traded away SW HEVC/AV1 throughput vs pure LTO Zero-PGO; selective `,AGGRESSIVE` PGO on `avcodec`+`swscale` (or pure LTO Zero-PGO) preserves full SW throughput.*

### Win64 Native-ABI Compiler Study: `clang-cl 23.1.7` (`HAVE_INLINE_ASM=1` + ThinLTO) vs `MSVC LTO` vs `BtbN GCC 16.2.0` *(Zero PGO)*

Because MSVC disables FFmpeg's GNU inline assembly (`HAVE_INLINE_ASM=0`), we also built a 100% drop-in MSVC-ABI Win64 SDK with **LLVM `clang-cl 23.1.7` + `lld-link` (`-O3`, `-flto=thin`, `HAVE_INLINE_ASM=1` verified, `40/40 vsC=0` & `0` OOB, `12.88 MiB` total 6 DLLs)** and measured all three zero-PGO builds head-to-head on real footage (Intel Core i7-7800X, 100% bit-exact FNV-64 hashes):

| Real Workload (Windows 10 x64, **Zero PGO** across all 3 builds) | Official BtbN GCC 16.2 | Deckard MSVC LTO (Zero PGO) | Deckard `clang-cl 23.1.7` (Zero PGO) | `clang-cl` vs BtbN / vs MSVC |
|---|---:|---:|---:|---|
| **4K H.264 `C0115.MP4` (SW CPU):** Sequential FPS | `78.09 fps` | `67.95 fps` *(no inline CABAC)* | **`84.27 fps`** | **`+7.9%`** vs BtbN / **`+24.0%`** vs MSVC |
| **4K H.264 `C0115.MP4` (SW CPU):** KF / Exact / Back Seek | `118.4` / `300.9` / `320.5 ms` | `133.5` / `317.0` / `320.0 ms` | **`106.8`** / **`263.7`** / **`264.3 ms`** | **`+10.9%`–`+21.2%`** vs BtbN / **`+20.2%`–`+25.0%`** vs MSVC |
| **4K60 HEVC 10-bit HDR10 (SW CPU):** Sequential FPS / Back Scrub | `111.68 fps` / `181.8 ms` | `119.18 fps` / `194.2 ms` | **`127.16 fps`** / **`172.4 ms`** | **`+13.9%`** vs BtbN / **`+6.7%`** vs MSVC |
| **4K60 HEVC 8-bit SDR (SW CPU):** Sequential FPS | `132.92 fps` | **`140.86 fps`** (`+6.0%` vs BtbN) | `124.11 fps` | MSVC LTO wins (`+13.5%` vs `clang-cl`) |
| **15.5 GB 4K AV1 10b HDR (SW CPU):** Sequential FPS / Back Scrub | `77.85 fps` / `866.8 ms` | **`83.19 fps`** (`+6.9%` vs BtbN) / `521.3 ms` | `77.59 fps` / **`479.7 ms`** (`1.81x`) | MSVC wins FPS; `clang-cl` wins Back Scrub |
| **4.1 GB 1080p ProRes 422 HQ (SW CPU):** Sequential FPS / Exact Seek | `1,447.6 fps` / `4.75 ms` | **`1,969.5 fps`** (`+36.1%` vs BtbN) / `2.48 ms` | `1,769.7 fps` (`+22.3%`) / **`2.28 ms`** (`2.08x`) | MSVC wins FPS (`+11.3%`) & `-1.62 MiB` smaller DLLs |

**Takeaway:** `clang-cl 23.1.7` (`HAVE_INLINE_ASM=1`) completely eliminates MSVC's inline-CABAC penalty on CPU H.264 (`+24.0%` over MSVC, `+7.9%` over BtbN) and pushes 4K10 HEVC SW to `+13.9%` over BtbN with zero PGO, while **Deckard MSVC LTO (Zero PGO)** remains faster on 4K AV1 (`+6.9%` vs BtbN), 1080p ProRes (`+36.1%` vs BtbN), and 4K8 HEVC (`+6.0%` vs BtbN) at `-1.62 MiB` smaller DLL footprint.

### 3. 4K 10/12-bit `libswscale` (Single-Threaded, 9/9 Sweep vs Official BtbN GCC 16.2.0, Stock MSVC 9.1 & FFmpeg 8.1)

| Conversion Path | FFmpeg 8.1 | FFmpeg 9.1 (MSVC) | BtbN GCC 16.2.0 (`9.1`) | `deckard-9.1-p3` | Speedup (vs BtbN / vs MSVC 9.1) |
|---|---:|---:|---:|---:|---:|
| `4K YUV420P10LE -> 1080p BGRA` (full-chroma Lanczos) | `32.44 ms` | `33.70 ms` | `32.19 ms` | **`5.91 ms`** (**`169.3 fps`**) | **`5.45x`** / **`5.70x`** |
| `4K YUV420P10LE -> 1080p BGRA` (full-chroma bicubic) | `26.39 ms` | `27.11 ms` | `25.99 ms` | **`5.43 ms`** (**`184.3 fps`**) | **`4.79x`** / **`4.99x`** |
| `4K YUV444P12LE -> 1080p BGRA` (full-chroma bicubic) | `39.63 ms` | `39.57 ms` | `37.32 ms` | **`9.15 ms`** (**`109.3 fps`**) | **`4.08x`** / **`4.32x`** |
| `4K YUV422P10LE -> 1080p P010LE` (bicubic) | `26.86 ms` | `26.88 ms` | `24.77 ms` | **`6.28 ms`** (**`159.2 fps`**) | **`3.94x`** / **`4.28x`** |
| `1080p YUV420P10LE -> 4K BGRA` (full-chroma bilinear) | `54.25 ms` | `51.92 ms` | `34.88 ms` | **`10.32 ms`** (**`96.9 fps`**) | **`3.38x`** / **`5.03x`** |
| `4K YUV420P10LE -> 4K BGRA` (full-chroma bilinear) | `54.29 ms` | `55.04 ms` | `35.03 ms` | **`11.31 ms`** (**`88.4 fps`**) | **`3.10x`** / **`4.87x`** |
| `4K YUV420P10LE -> 1080p NV12` (bilinear, full AVX2) | `5.05 ms` *(±1 UV dither bug)* | `5.10 ms` *(290k ±1 diffs)* | `5.71 ms` *(290k ±1 diffs)* | **`3.08 ms`** (**`324.8 fps`, `0` diffs, `0` OOB**) | **`1.85x`** / **`1.66x`** + bug fixed |
| `4K YUV420P10LE -> 1080p BGRA` (half-chroma bicubic) | `15.52 ms` | `15.46 ms` | `7.67 ms` | **`5.37 ms`** (**`186.1 fps`**) | **`1.43x`** / **`2.88x`** |
| `4K YUV420P10LE -> 4K P010LE` (unscaled) | `7.78 ms` | `7.86 ms` | `4.38 ms` | **`3.40 ms`** (**`294.3 fps`**) | **`1.29x`** / **`2.31x`** |
| Real-Frame `4K P010LE -> 1080p BGRA` (bicubic E2E) | — | — | `30.70 ms` | **`14.46 ms`** (`0` diffs) | **`2.12x`** vs BtbN |

### Attribution: Patches vs Compiler/PGO (Head-to-Head vs Official BtbN GCC 16.2.0 FFmpeg 9.1)

To separate our C/AVX2/BMI2 code optimizations from MSVC LTO+PGO — and to benchmark directly against the official **BtbN GCC 16.2.0** FFmpeg 9.1 (`0cad0744d7`) Win64 LGPL build that most Windows users actually run — we measured all four builds interleaved on the same machine (`6/6` 4-way bit-exact pixel hashes):

| Workload | Metric | BtbN GCC 16.2.0 (`9.1`) | Stock MSVC `-O2` (`9.1`) | Deckard Patches + LTO **(No PGO)** | Deckard Patches + LTO **+ PGO** |
|---|---|---:|---:|---:|---:|
| 4K H.264 MP4 (199 MB) | Cold Open (`OPEN+FSI`) | `88.59 ms` | `119.06 ms` | **`3.14 ms`** (`28.2x` vs BtbN) | **`3.80 ms`** (`23.3x`) |
| 26.4 GB 2K MP4 (181k entries) | Cold Open (`OPEN+FSI`) | `60.28 ms` | `67.73 ms` | **`22.33 ms`** (`2.70x`) | **`20.63 ms`** (`2.92x`) |
| 15.5 GB 4K AV1 HDR (~6.8 s GOP) | Exact Seek / Back Scrub | `1374.8` / `1233.5 ms` | `1442.8` / `1110.0 ms` | **`583.7`** / **`432.5 ms`** (`2.36x` / `2.85x`) | **`664.9`** / **`536.6 ms`** (`2.07x` / `2.30x`) |
| 4K ProRes 422 HQ (CPU) | Sequential / KF Seek | `222.4 fps` / `7.15 ms` | `226.5 fps` / `4.67 ms` | **`313.7 fps`** (`+41.1%`) / **`3.17 ms`** | **`278.8 fps`** / **`3.19 ms`** |
| 8K ProRes 422 HQ (CPU) | Sequential | `72.4 fps` | `59.9 fps` | **`91.0 fps`** (`+25.7%` vs BtbN) | **`97.2 fps`** (`+34.3%`) |
| 8K ProRes 4444 12-bit (CPU) | Sequential | `32.2 fps` | `30.3 fps` | **`51.0 fps`** (`+58.4%` vs BtbN) | **`57.1 fps`** (`+77.2%`) |
| `4K 10-bit -> 1080p BGRA` (full bicub) | Single-threaded `swscale` | `28.63 ms` | `29.04 ms` | **`8.02 ms`** (`3.57x`) | **`7.72 ms`** (`3.71x`) |
| `4K 10-bit -> 1080p BGRA` (half bicub) | Single-threaded `swscale` | `7.61 ms` | `15.46 ms` | **Pure AVX2** (no inline MMX) | **`6.36 ms`** (`1.20x` vs BtbN / `2.43x` vs MSVC) |
| `4K 10-bit -> 1080p P010LE` (bicub) | Single-threaded `swscale` | `27.68 ms` | `30.79 ms` | **`9.44 ms`** (`2.93x`) | **`8.63 ms`** (`3.21x`) |
| `4K 10-bit -> 1080p NV12` (bilin) | Single-threaded `swscale` | `6.91 ms` *(290k ±1 UV diffs)* | `6.27 ms` *(290k ±1 UV diffs)* | **`3.67 ms`** (`1.88x`, `0` diffs) | **`3.46 ms`** (`2.00x`, `0` diffs) |

**Result:** **9 / 9 `libswscale` sweep** and **100% win rate across all demux, AV1 seek, ProRes, and 10/12-bit scaling benchmarks** against official BtbN GCC 16.2.0 FFmpeg 9.1, Stock MSVC 9.1, and FFmpeg 8.1 — with zero regressions and zero asterisks.

### 100% Publicly Reproducible Multi-Codec Real-Footage Corpus (`deckard-9.1-p3`, Win64 Shipping MSVC LTO + PGO, Zero Synthetic Files)

Anyone can reproduce these exact numbers on the exact same legally public, SHA-256-verified footage from **`repo.jellyfin.org/test-videos/`** (1080p/4K/8K 60 fps SDR & HDR10), **Wikimedia Commons** (*Big Buck Bunny* 1080p60 VP9 WebM), and **`fate-suite.ffmpeg.org`** (DNxHR 12-bit) via `bench/run_public_bench.ps1 -DownloadBtbN -Include8K` (all **14/14** clips verified **bit-exact FNV-64 pixel hash match** against official BtbN GCC 16.2.0 `9.1`):

| Public Real Clip (`7` Codecs · `1080p` / `4K` / `8K` · `MP4`/`MKV`/`WebM`/`MOV`) | Metric | BtbN GCC 16.2.0 (`9.1`) | `deckard-9.1-p3` | Speedup vs BtbN |
|---|---|---:|---:|---:|
| `1080p60 H.264` MP4 (10M, `sha=8046bfa7`) | Cold Open / Seq | `9.1 ms` / `800.8 fps` | **`1.3 ms`** / **`803.4 fps`** | **`7.00x`** Open |
| `4K60 H.264` MP4 (40M, `sha=24751129`) | Cold Open / Exact / Seq | `24.2` / `48.0 ms` / `215.1 fps` | **`1.3`** / **`46.5 ms`** / **`215.9 fps`** | **`18.6x`** Open |
| `1080p60 AV1 10-bit` MP4 (10M, SW, `sha=f4acf3be`) | Exact Seek / Seq | `438.7 ms` / `443.0 fps` | **`330.9 ms`** / **`476.2 fps`** | **`1.33x`** Exact / **`+7.5%`** Seq |
| `4K60 AV1 10-bit HDR10` MP4 (40M, SW, `sha=b103cb6d`) | Exact Seek / 1T SW / MT | `1030.0 ms` / `34.53` / `198.5 fps` | **`736.5 ms`** / **`35.88`** / **`200.0 fps`** | **`1.40x`** Exact / **`+3.9%`** 1T |
| `4K60 AV1 10-bit HDR10` MKV (40M, SW remux) | Cold Open / Exact / Seq | `0.6` / `1041.0 ms` / `205.1 fps` | **`0.3`** / **`745.2 ms`** / **`217.6 fps`** | **`2.00x`** Open / **`1.40x`** Exact / **`+6.1%`** Seq |
| `8K60 AV1 10-bit HDR10` MP4 (100M, SW, `sha=ae3cc22f`) | Exact Seek / Seq | `2396.9 ms` / `88.5 fps` | **`1393.5 ms`** / **`100.3 fps`** | **`1.72x`** Exact / **`+13.3%`** Seq |
| `4K60 HEVC 10-bit HDR10` MP4 (40M, CPU SW, `sha=da108da4`) | Exact Seek `p95` / Seq | `189.5 ms` / `143.8 fps` | **`156.5 ms`** / **`156.4 fps`** | **`+8.8%`** Seq / **`-17.4%`** `p95` |
| `8K60 HEVC 10-bit HDR10` MP4 (150M, CPU SW, `sha=b2c33a72`) | Exact Seek / Seq | `571.8 ms` / `38.0 fps` (`33.5` MSVC) | **`526.0 ms`** / **`38.5 fps`** | **`1.09x`** Exact / **`+14.8%`** vs MSVC |
| `4K ProRes 422 HQ 10-bit` MOV (real 4K HDR10 src) | Sequential / Exact Seek | `252.6 fps` / `3.4 ms` | **`365.9 fps`** / **`2.2 ms`** | **`+44.9%`** Seq / **`1.55x`** Seek |
| `8K ProRes 422 HQ 10-bit` MOV (real 8K HDR10 src) | Sequential / Exact Seek | `73.6 fps` / `13.0 ms` | **`119.3 fps`** / **`8.4 ms`** | **`+62.1%`** Seq / **`1.55x`** Seek |
| `8K ProRes 4444 12-bit` MOV (real 8K HDR10 src) | Sequential / Exact Seek | `55.1 fps` / `18.4 ms` | **`86.7 fps`** / **`11.9 ms`** | **`+57.4%`** Seq / **`1.55x`** Seek |
| `1080p60 VP9` WebM (*BBB* 10m34s, `sha=0f128af1`) | Cold Open / Seq | `3.7 ms` / `938.2 fps` | **`1.3 ms`** / **`947.4 fps`** | **`2.85x`** Open / exact hash |
| `1080p DNxHR HQX 12-bit` MOV (`fate-suite`, `sha=8126766c`) | Cold Open / Seq | `5.6 ms` / `1110.6 fps` | **`0.6 ms`** / **`1377.0 fps`** | **`9.33x`** Open / **`+24.0%`** Seq |
| `Cue-less 4K60 HEVC` MKV (140.6 MB, `-ss 25 -c copy`) | O(log N) Cluster Seek | `120.9 ms` | **`14.5 ms`** | **`8.34x`** E2E (**`>40x`** pure seek) |

*Real cinema large-container verification (external HDD / local SSD, anonymous sizes): **4K H.264 MP4 (199 MB)** Cold Open `97.70 -> 3.22 ms` (**`30.3x`**), KF `18.14 -> 14.68 ms` (`-19.1%`); **25.8 GB MP4 (181k entries)** Cold Open `49.96 -> 15.25 ms` (**`3.28x`**), KF `3.92 -> 2.74 ms` (`av_seek_frame 0.25 -> 0.05 ms` = **`5.0x`**); **59.4 GB 4K HEVC MKV** Cold Open `6.61 -> 4.89 ms` (**`1.35x`**), KF/Exact `seek=0.00 ms`. On high-entropy film-grain 8K ProRes masters (`5.8–6.9 Gbps`), Deckard's AC entropy + horizontal dual-block consume-and-zero IDCT lead scales even further (`2.3x–2.6x` vs BtbN GCC 16.2.0).*

**Real-Frame 4K HDR10 `ffmpeg` CLI `libswscale` E2E (Win64 MSVC LTO + PGO, 30 real frames from `jf_4k_hevc_hdr10_40m.mp4` `-ss 10`, zero synthetic pixels):**
- `4K10 -> 1080p NV12 (bilinear)`: BtbN `682.0 ms` *(194,637 ±1 UV byte diffs vs C due to upstream dither-order bug; non-mod-16 widths also overrun row tails)* -> Deckard **`440.9 ms`** (**`0` diffs vs C, `0` OOB, `1.55x` E2E**)
- `4K10 -> 1080p BGRA (full bicubic)`: BtbN `762.1 ms` -> Deckard **`489.2 ms`** (**`0` diffs, `1.56x` E2E**)
- `4K10 -> 1080p BGRA (half bicubic)`: BtbN `707.7 ms` *(MMXEXT differs from C by `4.16M` bytes)* -> Deckard **`479.8 ms`** (**`0` diffs vs C, `1.47x` E2E**)
- `4K10 -> 1080p P010LE (bicubic)` / `4K BGRA (full bilinear)`: **`1.55x`** / **`1.57x`** E2E with **`0` diffs**

### Phase 9 + Final Bosses — Beating VideoLAN `libdav1d 1.5.5` (x86-64 AVX2 & ARM64 NEON) AND Apple Silicon FFmpeg 9.1 ARM64 NEON (`deckard-9.1-p9`, Zero PGO)

Critics fairly asked two final-boss questions: ***(1) Can you beat VideoLAN `libdav1d` — widely considered the single most hand-tuned assembly codec on Earth?*** and ***(2) Can you beat existing hand-written ARM64 NEON assembly on real Apple Silicon under the exact same baseline NEON ISA?***

**`deckard-9.1-p9`** answers both directly on live CI hardware (**ZERO PGO**, unmodified upstream `checkasm --bench`, strictly separating Same-ISA from ISA upgrades):

#### Final Boss #1 — VideoLAN `libdav1d 1.5.5` x86-64 (Linux GCC Intel Xeon 6975P-C Granite Rapids CI + Win64 Skylake-X, Zero PGO, `7,836/7,836` tests × 3 seeds PASS, ZERO regressions across all 49 benchmarked kernels)

| `libdav1d 1.5.5` Kernel (`patches/dav1d/`) | Comparison Class | Intel Xeon 6975P-C (Linux GCC, Zero PGO) | Intel i7-7800X (Win64, Zero PGO) | Algorithmic / Microarchitectural Upgrade |
|---|---|---:|---:|---|
| **`mc_8bpc`** `resize_8bpc_avx2` | **Same-ISA AVX2-vs-AVX2** | **`4.83x`** (`70,542 -> 14,594` cyc) | **`3.05x–3.75x`** | 32-row strip-tiled traversal hoisting filter weights + 1-load `vbroadcasti128` + `pshufb` |
| **`lfmask`** `mask_edges_inter_outer_w{1..32}_avx2` | **Same-ISA AVX2-vs-AVX2 (6/6)** | **`4.17x`** (`w32`), **`3.10x`** (`w16`), **`2.30x`** (`w8`), **`2.13x`** (`w4`), **`1.45x`** (`w2`), **`1.10x`** (`w1`) | **`1.18x–1.94x`** | Gather-free GPR tree packing + full AVX2 `pminub`/`pmovmskb` vectorization |
| **`mc_16bpc`** `resize_16bpc_avx2` | **Same-ISA AVX2-vs-AVX2** | **`2.84x`** (`81,564 -> 28,728` cyc) | **`1.86x–2.00x`** | Strip-tiled hoisted 16-bit filter & edge masks + zero-`phaddd` unpack/add tree |
| **`filmgrain_8bpc`** `gen_grain_{y,uv}_ar{0..3}` | **Same-ISA AVX2-vs-AVX2 (16/16)** | **`2.21x`** (`y_ar2`), **`2.15x`** (`uv_ar2_422`), **`2.12x`** (`y_ar3`), **`1.52x–1.68x`** (AR0), **`1.27x–1.29x`** (AR1) | **`1.12x–1.94x`** | 4/8-step parallel GPR LFSR + pre-folded `noise << shift` + scalar GPR AR recurrence |
| **`filmgrain_16bpc`** `gen_grain_{y,uv}_ar{0..3}` | **Same-ISA AVX2-vs-AVX2 (16/16)** | **`1.96x`** (`uv_ar2_422`), **`1.93x`** (`uv_ar2_420`), **`1.90x`** (`y_ar2`), **`1.80x–1.89x`** (AR3), **`1.46x–1.67x`** (AR0) | **`1.12x–1.90x`** | Same parallel GPR LFSR + pre-folded 10/12-bit AR recurrence |
| **`cdef_16bpc`** `cdef_filter_8x8_{01,10,11}_16bpc` | **Same-ISA AVX2-vs-AVX2 (3/3)** | **`1.12x`** (`01`), **`1.11x`** (`11`), **`1.09x`** (`10`) | **`1.09x–1.21x`** | Direction-specialized jump-table kernels + `pmulhuw` reciprocal shift |
| **`refmvs`** `load_tmvs_avx2` | *New AVX2 vs Upstream SSE4.1* | **`1.27x–1.34x`** vs SSE4.1 (**`1.92x–2.06x`** vs C) | **`2.39x–2.67x`** vs SSE4.1 (**`3.57x`** vs C) | 8-block aligned superblock AVX2 temporal MV projection + uniform-chunk fast path |

**Real-Footage 4K 10-bit HDR10 AV1 Cinema Decode (`dav1d.exe`, 438 real Blu-ray HDR10 frames, pure AVX2, zero PGO, 5-run interleaved median, bit-exact MD5 `75695337369173f788a23e264c4682ed`):**
- **1-Thread:** `19.634s (22.31 fps)` -> **`19.071s (22.97 fps)` (`+2.95%`)**
- **6-Thread:** `7.391s (59.26 fps)` -> **`6.988s (62.68 fps)` (`+5.77%`, crossing 60 fps real-time 4K 10-bit HDR AV1 pure-SW decode on 6 cores)**

#### Final Boss #2 — Apple Silicon M1 ARM64 Same-ISA NEON-vs-NEON (`macos-15` GitHub Actions VM CI, Zero PGO, 3/3 Consecutive Green Runs)

| Subsystem & Kernel (Exact Same Baseline ARMv8.0 NEON ISA) | Codebase | Apple Silicon M1 (Zero PGO, `checkasm`) | Microarchitectural Upgrade |
|---|---|---|---|
| **`vvc_alf`** `vvc_alf_filter_chroma_{4x4..128x128}_{8,10,12}_neon` | FFmpeg 9.1 (`0027`) | **18/18 wins: `1.34x–2.60x`** (`64x64_10`: `7260 -> 2871 ns`, `128x128_10`: `28856 -> 12144 ns`) | Full-block NEON traversal + packed `(h<<32)\|w` Darwin ABI eliminating per-4×4 call overhead |
| **`vvc_alf`** `vvc_alf_filter_luma_{8x8..128x128}_{8,10,12}_neon` | FFmpeg 9.1 (`0027`) | **15/15 wins: `1.21x–1.82x`** (`128x128_10`: `44898 -> 24641 ns`) | Full-block Luma ALF with transposed filter application & zero stack spill |
| **`vf_nlmeans`** `ssd_integral_image_neon` / `compute_weights_line_neon` | FFmpeg 9.1 (`0025`) | **2/2 wins: `1.99x–2.24x`** / **`1.10x–1.17x`** | Telescoping 2D integral image recurrence eliminating redundant row passes |
| **`hevc_sao` & `vvc_sao`** `sao_band` & `sao_edge` NEON | FFmpeg 9.1 (`0026`) | 8-bit band **`1.15x–1.97x`** (`hevc_sao_band_8_8`: **`1.73x–1.97x`**, `vvc_sao_band_128_8`: **`1.71x–1.77x`**); 8-bit edge **`1.12x–1.67x`** | Zero-stack 1-reg pos/neg `tbl` + zero-widening 8-bit + dual-row `zip1` eliminating `ld1` false deps |
| **`looprestoration_16bpc`** `wiener_{5,7}tap_{10,12}bpc_neon` | **`libdav1d 1.5.5`** (`0009`) | **4/4 wins across 3 runs: `1.12x–1.35x`** (`7tap_10`: `1.12x–1.35x`, `5tap_12`: `1.11x–1.23x`, `7tap_12`: `1.13x–1.22x`) | Symmetric tap pairing + reduced widening/narrowing in 10/12-bit Wiener filter |
| **`ipred_{8,16}bpc`** `intra_pred_paeth_w*_neon` | **`libdav1d 1.5.5`** (`0008`) | **`w64_8bpc` `1.37x`**, **`w32_16bpc` `1.28x–1.41x`**, **`w64_16bpc` `1.12x–1.37x`**, **`w16_16bpc` `1.05x–1.27x`** | Zero-widening algebraic 8-bit Paeth + hoisted `A`/`ldiff` & dedicated `w16` `stp` loop on 16-bit |

#### Phase 9 — 4 Additional 2024–2026 FFmpeg 9.1 x86-64 Same-ISA AVX2-vs-AVX2 Kernels (`0021`–`0024`, Zero PGO, 5 x86-64 CPUs)

| Same-ISA Kernel (`patches/upstream/0021`–`0024`) | Intel Granite Rapids | Intel Emerald Rapids | Intel Skylake-X | AMD Zen 4/5 | Microarchitectural Upgrade |
|---|---:|---:|---:|---:|---|
| **`sw_ops`** `u16_read_planar_fh_*_sinc_*` (Niklas Haas, 2025–2026) | **`1.43x–1.46x`** | **`1.52x`** | **`2.14x–2.33x`** | **`1.71x–1.76x`** | 256-bit YMM lane-paired 8-pixel horizontal filter (`[px0..3 \| px4..7]`) |
| **`v210enc`** `v210_planar_pack_10_avx2` (Kieran Kunhya) | **`1.22x–1.23x`** | **`1.11x`** | **`1.37x`** | **`1.44x–1.58x`** | Full 256-bit YMM 10-bit packing (within 2% of AVX-512 on Skylake-X!) |
| **`vvc_mc`** `dmvr_{h,v,hv}_{8,10,12}_avx2` (Nuo Mi, 2024) | **`1.23x–1.56x`** | **`1.10x–1.40x`** | **`1.09x–1.57x`** | **`1.06x–1.33x`** | Algebraic single-mul 10-bit `pmulhrsw` + zero-`pmovzxbw` 8-bit `pmaddubsw` + packed `.w4` |
| **`vvc_mc`** `apply_bdof_{8,10,12}_avx2` (Nuo Mi, 2024) | **9/9 `1.25x–1.37x`** | **9/9 `1.28x–1.36x`** | **9/9 `1.21x–1.55x`** | **9/9 `1.15x–1.32x`** | Vertical-first transposed gradient & motion-offset pipeline |

### Phase 8 — "Hall of Fame" Same-ISA Proof: Beating 2024–2026 Hand-Written FFmpeg AVX2 Assembly (`deckard-9.1-p8`, Zero PGO)

Built as a statement of **AI × Human collaborative systems engineering** standing on the shoulders of FFmpeg's legendary assembly authors, **`deckard-9.1-p8`** takes **12 additional modern, active `INIT_YMM avx2` kernels** — including code written in **2024, 2025, and 2026** for FFmpeg 8/9 — and beats them under the **exact same ISA, identical Linux GCC compiler, ZERO PGO, ZERO LTO, pinned to core 0 (`--affinity=0`)** using **unmodified upstream `tests/checkasm/checkasm --bench`** (**9,727/9,727** `checkasm` tests PASS; all packaged as standalone upstreamable patches `0006`–`0020` in [`patches/upstream/UPSTREAMING.md`](patches/upstream/UPSTREAMING.md)):

| Same-ISA Kernel (Exact Same ISA, Zero PGO) | Upstream Author / Era | AMD EPYC 9V45 (Zen 5) | AMD EPYC 9V74 (Zen 4) | Intel i7-7800X (Skylake-X) | Microarchitectural Upgrade |
|---|---|---:|---:|---:|---|
| **`vf_gblur`** `verti_slice_avx2` | Intel / Wu Jianhua | **`16.07x`** (`159611->9932`) | **`9.61x`** (`158831->16521`) | **`5.40x`** (`136118->25230`) | 8-strip column interleaving hides 8-cycle `mulps+addps` recurrence (**0-ULP IEEE-754 exact `memcmp == 0` across our 8-strip loop, covering 100% of pixels on all mod-64 video widths (`256`-`7680`), proven in CI via `bench/test_gblur_0ulp.c`**; upstream's `<64`-col remainder tail uses FMA `FMULADD_PS`; AVX2 beats upstream AVX-512 by **`6.00x`** on Zen 5!) |
| **`vf_gblur`** `verti_slice_avx512` / `horiz_slice_avx2` | Intel / Wu Jianhua | **`6.09x`** / **`1.93x`** | — / **`1.78x`** | **`2.85x`** / **`1.25x`** | 0-ULP 8-strip AVX-512 main loop (`memcmp == 0` on all mod-128 widths in CI; upstream `<128`-col tail uses FMA) + 24-shuffle zero-spill prefix-scan `horiz_slice_avx2` (within upstream `0.01f` tolerance; exact ULP reported in CI) |
| **VP9 IDCT** `vp9_inv_dct_dct_32x32_sub2_add_8_avx2` | Henrik Gramner / Bultje | **`3.68x`** (`336.6->91.5`) | **`3.96x`** (`513.4->129.5`) | **`3.97x`** (`738.2->185.8`) | Rank-1 separable 32×32 IDCT computing `odd_x`/`odd_y` in 1 YMM + 8-bit `paddusb`/`psubusb` |
| **VP9 IDCT/Intra** `8x8_sub2/4` / `32x32_sub1` / `tm_32x32` | Henrik Gramner (Sep 2025) | **`1.58x`** / **`1.38x`** / **`1.13x`** | **`1.42x`** / — / **`1.22x`** | **`1.23x`** / **`1.73x`** / **`1.38x`** | Pure-`pmulhrsw` sparse 4×4->8×8, 2-byte `vpbroadcastw [cq]` zero-STLF DC, branchless 8-bit TM |
| **`vf_blend`** `grainextract` / `extremity` / `negation` / `difference` | Mahol / Gramner / Jokyo | **`2.95x`** / **`2.92x`** / **`2.15x`** / **`1.71x`** | **`1.47x`** / **`1.72x`** / **`1.80x`** / **`1.71x`** | **`1.84x`** / **`1.86x`** / **`1.87x`** / **`2.10x`** | Native-width 0-shuffle algebra (`psubs(a^MID,b^MID)^MID`, `psubus|psubus`), 2-op `hardmix` (`1.45x`), `multiply`/`screen` (`1.33x`/`1.43x`) |
| **2024 VVC SAD** `sad_16x16` / `sad_16x8` / `sad_8x16` | Stone Chen (2024) | **`2.31x`** / **`1.93x`** / **`1.27x`** | **`2.17x`** / **`2.01x`** / **`1.37x`** | **`1.92x`** / **`1.65x`** / **`1.19x`** | Unrolled 16-bit `psubw`/`pabsw`/`paddw` tree with zero Win64 callee saves |
| **2026 Bitpacked** `bitpacked_unpack_yuv422p10_avx2` | Devin Heitmueller (2026) | **`1.67x`** (`1040->622`) | **`1.87x`** (`1772->947`) | **`2.60x`** (`3604->1385`) | 2 overlapping 32B loads (0 over-read) + `por` merge cutting port-5 shuffles `16 -> 5` |
| **2025–2026 VVC Intra** `vvc_pred_planar_64x64` / `32x32` / `16x16` | FFmpeg 8/9 VVC | **`1.35x`** / **`1.57x`** / **`1.44x`** | **`1.69x`** / **`1.63x`** / **`1.48x`** | **`1.89x`** / **`1.71x`** / **`1.39x`** | Hoisted shifts, folded `B_const`, `pmulhrsw` rounding, 2-row unroll + `h==1` ISP guard |
| **HEVC Bi-Pred V** `epel_bi_v32_8` / `qpel_bi_v64_8` / `qpel_bi_v64_10` | Lepere / Almer | **`1.55x`** / **`1.37x`** / **`1.28x`** | **`1.54x`** / **`1.51x`** / **`1.40x`** | **`1.59x`** / **`1.69x`** / **`1.39x`** | 2-row sliding-pair vertical pipeline (1 load + 2 unpacks/row vs 4–8× reloads), all 16 kernels faster |
| **2024 VVC ALF Classify** `128x128_8` / `64x64_8` / `128x128_10` | Nuo Mi & Wu Jianhua (2024) | **`1.39x`** / **`1.32x`** / **`1.02x`** | **`1.41x`** / **`1.36x`** / **`1.07x`** | **`1.67x`** / **`1.49x`** / **`1.07x`** | 32×2 raw-byte `pand`/`psrlw` gradient (`58 -> 13` port-5 shuffles) + `pmaddwd` replacing `phaddw` |
| **H.264/VP8 Intra** `pred16x16_tm_vp8_avx2` | FFmpeg H.264/VP8 | **`1.27x`** (`11.6->9.1`) | **`1.29x`** (`18.3->14.2`) | **`2.19x`** (`43.5->19.9`) | Branchless 8-bit `paddusb`/`psubusb` in 128-bit AVX2 XMM (zero `vzeroupper`, zero saves) |
| **2025–2026 Samsung APV** `decode_transquant_10_avx2` | Samsung APV (2025–2026) | **`1.24x`** (`60.1->48.4`) | **`1.30x`** (`88.9->68.6`) | **`1.32x`** (`149.2->113.0`) | 2-row dequant with 1-uop `vpsravd`/`vpsllvd` + in-lane transpose butterfly killing 24× `vphaddd` |
| **2025–2026 `libswscale` Ops** `u8_scale_xyz_x86_avx2` | Niklas Haas (2025–2026) | **`1.12x`** (`171.1->153.2`) | **`1.31x`** (`281.4->214.1`) | **`1.19x`** (`405.5->340.3`) | Direct packed 16-bit `pmullw` eliminating unpack/pack (`38` insns -> `4` `pmullw`, 0 shuffles) |
| **Sep 2026 VC-1 IDCT** `vc1_inv_trans_8x8_avx2` | Marcos Ashton Iglesias (2026) | **`1.16x`** (`58.2->50.0`) | **`1.19x`** (`87.8->74.0`) | **`1.22x`** (`93.1->76.6`) | Eliminated stack STLF stalls & middle `vpermq` cross-lane shuffles |

**Zero-PGO, Identical-Compiler Real-Footage 4K60 HEVC Decode (`deckard-9.1-p8` vs Clean Upstream `0cad0744d7`, Linux GCC, `-threads 1`, 5-run interleaved median):**
- **AMD EPYC 9V74 (Zen 4):** **4K60 HEVC 10-bit HDR10** `36.39 -> 38.86 fps` (**`+6.81%`**) · **4K60 HEVC 8-bit (`-cpuflags -avx512`)** `38.38 -> 38.87 fps` (**`+1.28%`**)
- **AMD EPYC 9V45 (Zen 5):** **4K60 HEVC 8-bit (`-cpuflags -avx512`)** `54.54 -> 56.75 fps` (**`+4.04%`**) · **4K60 HEVC 10-bit HDR10** `56.75 -> 58.10 fps` (**`+2.37%`**)
- **100% bit-exact SHA-256 parity** (`5e6107d268bf0265` HDR10, `57590ae6f3f6b6a9` 8-bit) on every run.

### Phase 7 — Same-ISA Proof: Beating Human-Written `INIT_YMM avx2` with Better `INIT_YMM avx2` (`deckard-9.1-p7`, Zero PGO)

Upgrading 2001 SSE2 or 2006 SSSE3 to 256-bit AVX2 widens register throughput — a valid optimization, but not a same-constraints test. **`deckard-9.1-p7` answers the strictest possible test:** taking modern, active, already hand-tuned **`INIT_YMM avx2`** assembly in upstream FFmpeg 9.1 — including **2023–2024 FFmpeg 8/9 H.266/VVC kernels** and **Ronald S. Bultje's VP9 AVX2** — and beating it **under the exact same AVX2 ISA, identical Linux GCC compiler, ZERO PGO, ZERO LTO, pinned to the exact same physical CPU core (`--affinity=0`) on Intel Xeon 6975P-C (Granite Rapids CI)** using **unmodified upstream `tests/checkasm/checkasm --bench`** (`9,628/9,628` local tests PASS; 1 slower `hevc_add_residual_32_8_avx2` experiment caught at `0.94x` and reverted — see [`RESEARCH.md`](RESEARCH.md)):

| Same-ISA Kernel (Exact Same `INIT_YMM avx2` ISA) | Upstream `0cad0744d7` AVX2 | `deckard-9.1-p7` AVX2 | Same-ISA Speedup | Upstream AVX2 Authorship & Algorithmic Upgrade |
|---|---:|---:|---:|---|
| **VVC 8-bit** `vvc_sao_band_128_8_avx2` | `3,675.7` | **`981.9`** | **`3.74x`** | Lepere / Almer / Nuo Mi — byte modular-wrap + dual `vpshufb` pos/neg LUT (`29->10` ops) |
| **HEVC 8-bit** `hevc_sao_band_16_8_avx2` / `64_8_avx2` | `123.8` / `915.6` | **`33.7`** / **`262.6`** | **`3.67x`** / **`3.49x`** | Zero 16-bit unpack/pack, 8 YMMs total (zero x86-32 spills, 35/35 SAO kernels faster) |
| **HEVC 10/12-bit** `hevc_sao_edge_64_10_avx2` / `64_12_avx2` | `1,834.8` / `1,825.2` | **`708.6`** / **`706.3`** | **`2.59x`** / **`2.58x`** | Port-balanced `vpshufb` byte-dup + single-`vpshufb` full `int16_t` LUT (`31->15` ops) |
| **VVC 10-bit** `vvc_sao_edge_128_10_avx2` | `7,050.2` | **`2,750.7`** | **`2.56x`** | Register-resident `pw_mask`, zero in-loop memory constant loads |
| **HEVC 12/10-bit** `hevc_sao_band_32_12_avx2` / `64_10_avx2` | `258.1` / `967.7` | **`142.8`** / **`557.4`** | **`1.81x`** / **`1.74x`** | Full 16-bit `int16_t` range-safe modular-wrap `vpshufb` LUT (`17->11` ops) |
| **HEVC 8-bit** `put_hevc_qpel_bi_h32_8_avx2` / `qpel_h32_8_avx2` | `315.4` / `250.3` | **`212.9`** / **`169.5`** | **`1.48x`** / **`1.48x`** | Zero-`SBUTTERFLY` even/odd H (`8->1` `vpshufb`) + zero pre-mul `vperm2i128` (`1.57x` Skylake-X) |
| **HEVC 10-bit** `put_hevc_qpel_bi_hv16_10_avx2` | `336.8` | **`233.5`** | **`1.44x`** | Full 7-row vertical sliding window kept in even/odd order + folded `[src+off]` `vpmaddwd` |
| **HEVC 8/10-bit** `put_hevc_epel_bi_h32_8` / `epel_bi_h16_10` | `187.8` / `84.7` | **`133.3`** / **`60.9`** | **`1.41x`** / **`1.39x`** | Even/odd zero-`SBUTTERFLY` 4-tap + dead `vpermq` removed in `BI_COMPUTE` |
| **2024 VVC ALF** `vvc_alf_filter_chroma_16x16_12` / `32x32_10` | `438.1` / `1,797.9` | **`321.5`** / **`1,321.3`** | **`1.36x`** / **`1.36x`** | Nuo Mi / Wu Jianhua (2024) — distributive tap-pairing halves `pmaddwd` (`1.20x–1.66x` Skylake-X) |
| **2024 VVC ALF** `vvc_alf_filter_luma_32x32_10` / `128x128_12` | `3,490.0` / `55,053.8` | **`2,662.8`** / **`42,887.6`** | **`1.31x`** / **`1.28x`** | **24/24 VVC ALF kernels faster** (`16x16..128x128`, 8/10/12-bit luma & chroma, `60->24` shuffles) |
| **HEVC 10/8-bit** `put_hevc_qpel_bi_h16_10` / `qpel_bi_v32_8` | `128.9` / `312.8` | **`96.8`** / **`236.2`** | **`1.33x`** / **`1.32x`** | Folded `[src+off]` `vpmaddwd` (`1.50x` Skylake-X) + direct lane-matched `vinserti128` `src2` |
| **VP9 8-bit** `vp9_avg_8tap_smooth_32h_8bpp` / `64h_8bpp` | `237.9` / `954.8` | **`183.8`** / **`747.2`** | **`1.29x`** / **`1.28x`** | Ronald S. Bultje's VP9 AVX2 — zero-`SBUTTERFLY` even/odd 8-tap H (`8->1` `vpshufb`) |
| **VP9 8-bit** `vp9_put_8tap_smooth_32v_8bpp` / `32hv_8bpp` | `223.3` / `478.2` | **`173.8`** / **`381.9`** | **`1.28x`** / **`1.25x`** | 2-row sliding-pair V solving Ronald's `; FIXME maybe reuse loads` (8× fewer L1D reads) |
| **VP9 10/12-bit** `vp9_put_8tap_smooth_32v_10bpp` / `32v_12bpp` | `490.3` / `486.5` | **`415.8`** / **`414.4`** | **`1.18x`** / **`1.17x`** | 2-row interleaved 16bpp sliding window in 16 YMMs (`1.11x–1.18x` across all 10/12b V) |

**Zero-PGO, Identical-Compiler End-to-End Real 4K60 HEVC Decode on Linux GCC (`ubuntu-24.04` CI, Upstream `0cad0744d7` vs `deckard-9.1-p7`, `-threads 1`, 5-run interleaved median):**
- **AMD EPYC 7763 (Zen 3, Linux GCC, zero PGO):**
  - **4K60 HEVC 10-bit HDR10 (40 Mbps, pure AVX2):** Upstream `4.479s (40.19 fps)` -> Deckard **`4.347s (41.41 fps)` = `+3.02%`**, bit-exact SHA-256 (`5e6107d268bf0265`).
  - **4K60 HEVC 8-bit (40 Mbps, pure AVX2 `-cpuflags -avx512`):** Upstream `4.489s (40.10 fps)` -> Deckard **`4.382s (41.08 fps)` = `+2.45%`**, bit-exact SHA-256 (`57590ae6f3f6b6a9`).
  - **Same-ISA AVX2-vs-AVX2 peaks on AMD Zen 3:** `vvc_sao_band_64_8` **`3.47x`**, `hevc_sao_band_64_8` **`3.46x`**, `put_hevc_qpel_bi_h32_8` **`1.76x`**, `epel_bi_h32_8` **`1.73x`**, `epel_bi_v32_8` **`1.67x`**, `epel_bi_h16_10` **`1.48x`**, `vvc_alf` 24/24 kernels **`1.24x–1.31x`**, `vp9dsp` **`1.12x–1.17x`**.
- **Intel Xeon 6975P-C (Granite Rapids, Linux GCC, zero PGO):**
  - **4K60 HEVC 10-bit HDR10 (40 Mbps, pure AVX2):** Upstream `3.403s (52.89 fps)` -> Deckard **`3.339s (53.91 fps)` = `+1.93%`**, bit-exact SHA-256 (`5e6107d268bf0265`).
  - **4K60 HEVC 8-bit (40 Mbps, pure AVX2 `-cpuflags -avx512`):** Upstream `3.509s (51.30 fps)` -> Deckard **`3.464s (51.96 fps)` = `+1.29%`**, bit-exact SHA-256 (`57590ae6f3f6b6a9`).
- *(On Linux GCC, upstream already uses x86 GNU inline CABAC assembly, so all four real-footage wins across both AMD Zen 3 and Intel Granite Rapids come purely from Deckard's AVX2 SIMD + algorithmic improvements with zero PGO and zero LTO.)*

### Phase 5 — Zero-PGO, Identical-Compiler Hot-Codec Assembly Proof (`deckard-9.1-p5`, H.264 & HEVC)

To separate **pure algorithmic & hand-written SIMD gains** from compiler/PGO tuning, every kernel below is measured with **ZERO PGO** on **identical Linux x86_64 GCC (`ubuntu-24.04` CI, Intel Xeon 6975P-C Granite Rapids)** using **upstream FFmpeg's own unmodified `tests/checkasm/checkasm --bench`** — directly beating FFmpeg 9.1's hand-written x264/FFmpeg SSSE3, SSE2, AVX, and MMXEXT assembly (all **67 shipped H.264 AVX2 functions** strictly faster; 3 slower/flat experiments were empirically caught and pruned — see [`RESEARCH.md`](RESEARCH.md)):

| Unmodified Upstream `checkasm --bench` Kernel | Upstream Hand-Tuned ASM | `deckard-9.1-p5` AVX2 | Speedup vs Upstream ASM | vs C |
|---|---:|---:|---:|---:|
| **H.264 10-bit** `put_h264_qpel_16_mc20_10` (H) | `144.3` (SSSE3) | **`59.3`** | **`2.43x`** | `7.42x` |
| **H.264 10-bit** `put_h264_qpel_16_mc10_10` (H+L2) | `154.6` (SSSE3) | **`65.6`** | **`2.36x`** | `7.21x` |
| **H.264 10-bit** `put_h264_qpel_16_mc02_10` (V) | `109.2` (SSE2) | **`48.3`** | **`2.26x`** | `13.11x` |
| **H.264 10-bit** `put_h264_qpel_16_mc11_10` / `mc22_10` | `245.1` / `314.7` (SSE2) | **`112.9`** / **`149.5`** | **`2.17x`** / **`2.11x`** | `9.79x` / `5.15x` |
| **H.264 8-bit** `idct8_dc_add_8bpp` (8×8 DC, kills 1997 MMX) | `10.2` (MMXEXT) | **`5.0`** | **`2.04x`** | `11.25x` |
| **H.264 8-bit** `put_h264_qpel_16_mc22_8` (2D HV) | `241.6` (SSSE3) / `189.7` (SSE2) | **`121.3`** | **`1.99x`** vs SSSE3 (**`1.56x`** vs SSE2) | `9.19x` |
| **H.264 8-bit** `put_h264_qpel_16_mc01_8` / `mc02_8` (V) | `93.7` / `84.7` (SSE2) | **`49.7`** / **`45.3`** | **`1.89x`** / **`1.87x`** | `13.01x` / `13.60x` |
| **H.264 8-bit** `put_h264_qpel_16_mc21_8` / `mc12_8` | `384.4` / `260.8` (SSSE3) | **`208.1`** / **`141.8`** | **`1.85x`** / **`1.84x`** | `8.22x` / `12.23x` |
| **H.264 8-bit** `put_h264_qpel_16_mc11_8` / `mc20_8` / `mc10_8` | `229.7` / `143.1` / `142.9` (SSSE3) | **`130.5`** / **`82.3`** / **`82.7`** | **`1.76x`** / **`1.74x`** / **`1.73x`** | `9.38x` / `7.03x` / `7.47x` |
| **H.264 10-bit** `v_loop_filter_luma_10bpp` (Deblock V) | `34.2` (AVX) | **`24.2`** | **`1.41x`** | `4.82x` |
| **H.264 8-bit** `put_h264_qpel_8_mc01_8` (fused XMM V+L2) | `26.0` (SSE2) | **`22.7`** | **`1.15x`** | `7.31x` |
| **H.264 10-bit** `idct8_add_10bpp` (8×8 IDCT) | `67.2` (AVX) | **`63.1`** | **`1.07x`** | `2.84x` |
| **HEVC 10-bit** `hevc_idct_16x16_10` / `32x32_10` (`col_limit`) | `443.3` / `2245.9` (AVX) | **`223.2`** / **`1196.5`** | **`1.99x`** / **`1.88x`** | `13.62x` / `17.67x` |

**Zero-PGO, Identical-Binary End-to-End Real 4K H.264 8-bit (`-threads 1`, `-cpuflags -avx2` vs AVX2):**
- **Linux x86_64 GCC (Intel Xeon 6975P-C, zero PGO):** Public Jellyfin 4K60 H.264 (`jf_4k_avc_40m.mp4`, SHA-256 `247511299989ae9d`): `3.017s` -> **`2.954s` (`+2.1%`)**, bit-exact SHA-256 (`7c7751874c9befad`).
- **Windows x64 MSVC (Intel Core i7-7800X, zero PGO):** Real 4K 100 Mbps H.264 camera master: `24.000s` (`12.50 cpu-fps`) -> **`22.422s` (`13.38 cpu-fps`, `+7.0%`)**, bit-exact SHA-256 (`EC8E0BEC81A53A8B == BtbN == Stock == Deckard`).

### Multi-Architecture Verification Matrix (Community Replications Welcome!)

| CPU / Microarchitecture | OS & Compiler (Build Mode) | Verified Highlights (Bit-Exact Parity) |
|---|---|---|
| **AMD EPYC 9V45** (Zen 5, full AVX-512) | Ubuntu 24.04, GCC (zero PGO, CI) | **Same-ISA:** `vf_gblur` **`16.07x`** AVX2 / **`6.09x`** AVX-512, VP9 `32x32_sub2` **`3.68x`**, HEVC/VVC SAO **`3.54x–3.62x`**, `vf_blend` **`2.95x`**, VVC SAD **`2.31x`**, `sw_ops` FH **`1.76x`**, `bitpacked` **`1.67x`**, `v210enc` **`1.58x`**, VVC BDOF **`1.32x`**, 4K HEVC 8b/HDR10 1T **`+4.04%`/`+2.37%`** |
| **AMD EPYC 9V74** (Zen 4) | Ubuntu 24.04, GCC (zero PGO, CI) | **Same-ISA:** `vf_gblur` **`9.67x`**, VP9 `32x32_sub2` **`4.00x`**, HEVC/VVC SAO **`3.58x–3.61x`**, VVC SAD **`2.17x`**, `bitpacked` **`1.92x`**, `sw_ops` FH **`1.71x`**, `v210enc` **`1.44x`**, VVC DMVR **`1.33x`**, VVC BDOF **`1.32x`**, 4K HEVC HDR10/8b 1T **`+6.81%`/`+1.28%`** |
| **Intel Xeon 6975P-C** (Granite Rapids) | Ubuntu 24.04, GCC (zero PGO, CI) | **`libdav1d 1.5.5` (`7,836/7,836` PASS):** `resize_8bpc` **`4.83x`**, `lf_mask` **`4.17x`**, `resize_16bpc` **`2.84x`**, `filmgrain` 32/32 **`1.27x–2.21x`**, `cdef16` **`1.12x`**, `load_tmvs` **`1.34x`** vs SSE4; **FFmpeg Same-ISA:** SAO **`3.75x`**, VVC DMVR **`1.56x`**, `sw_ops` FH **`1.46x`**, VVC BDOF **`1.37x`**, `v210enc` **`1.23x`**, 4K HEVC HDR10/8b 1T **`+1.92%`/`+1.32%`** |
| **Intel Xeon Platinum 8573C** (Emerald Rapids) | Ubuntu 24.04, GCC (zero PGO, CI) | **Same-ISA:** `vf_gblur` **`4.35x`**, SAO **`3.81x`**, VP9 `32x32_sub2` **`3.36x`**, VVC SAD **`2.33x`**, `vf_blend` **`2.20x`**, VVC Planar **`2.19x`**, `sw_ops` FH **`1.52x`**, VVC DMVR **`1.40x`**, VVC BDOF **`1.36x`**, 4K HEVC HDR10/8b 1T **`+2.69%`/`+0.92%`** |
| **AMD EPYC 7763** (Zen 3) | Ubuntu 24.04, GCC (zero PGO, CI) | **Same-ISA:** HEVC/VVC SAO **`3.46x–3.47x`**, 2024 VVC ALF **`1.24x–1.31x`**, HEVC MC **`1.48x–1.76x`**, VP9 MC **`1.12x–1.17x`**, 4K HEVC HDR10/8b 1T **`+3.02%`/`+2.45%`**; plus H.264 10b QPel16 **`2.53x–3.28x`**, 4K H.264 1T **`+1.09%`** |
| **Intel Core i7-7800X** (Skylake-X) | Windows 10 x64, MSVC (zero PGO & PGO) | **`libdav1d 1.5.5` (zero PGO):** `resize_8bpc` **`3.75x`**, `load_tmvs` **`2.67x`** vs SSE4, 4K 10-bit HDR AV1 6T **`+5.77%`** (`62.68 fps`); **FFmpeg Same-ISA (zero PGO):** `vf_gblur` **`5.40x`**, VP9 **`3.97x`**, SAO **`3.78x`**, `bitpacked` **`2.60x`**, `sw_ops` FH **`2.33x`**, VVC DMVR **`1.57x`**, VVC BDOF **`1.55x`**, `v210enc` **`1.37x`**; **Win64 PGO:** 4K H.264 `avcC` probe **`26.9x`** vs BtbN (`3.58 ms`), 4K10 Lanczos **`5.45x`**, 8K ProRes **`+62.1%`** |
| **Apple M1 (Virtual) & Apple M4 (10-Core)** (ARM64) | macOS 15 CI (5-Run Medians R#125–R#129) + Bare-Metal M4, Apple Clang (zero PGO) | **`321` ARM64 kernels gated (`0` regressions):** Conservative 5-run M1 CI medians — Same-ISA NEON `vvc_alf_chroma_64x64_10` **`2.48x`** (`128x128_8` **`2.32x`**), `hevc_sao_edge_48_8` **`1.90x`**, `hevc_sao_band_8_8` **`1.76x`** (`64_8` **`1.67x`**), `vf_nlmeans` `ssd_integral_image` **`1.85x`** (`compute_weights_line` **`1.01x`**), `put_hevc_epel_h32` **`1.61x`** (`uni_h16` **`1.49x`**), `libdav1d` `load_tmvs` **`1.42x`** / `paeth_w64` **`1.40x`** / `gen_grain_y_ar2` **`1.35x`** / `wiener_7tap_10bpc` **`1.14x`**; AV2 `dav2d` E2E **`2.45x` / `2.31x`**; `swscale` 4K10 Lanczos **`5.06x` 1T / `9.83x` 3T**; M4 bare-metal: 4K HEVC **`+7.96%`**, JPEG2000 dec **`2.65x`** / enc **`10.6x–11.8x`**, CFHD dec **`6.6x–8.6x`**, `dav1d resize` **`24.1x`** I8MM |
| **Intel Raptor/Arrow Lake · Apple M2/M3** | *Open for independent verification!* | [Submit your 1-command replication via GitHub Issue ->](https://github.com/timsoret/deckard-ffmpeg/issues/new?template=benchmark-replication.yml) |

### Independent Benchmarks & Community Adoptions

Third-party replications and downstream integrations testing `deckard-ffmpeg` on independent hardware and toolchains (both wins and honest scaling limits):

- **Conao3 (Dec 15, 2026 — Linux Zero-PGO GCC 13.3, 4-Core Xeon VM, `deckard-9.1-p4` vs upstream FFmpeg 9.1):** [English](https://s.conao3.com/blog/2026/7d0ba1) · [Japanese](https://s.conao3.com/blog/2026/9bfffd) — independently verified **`8.0x`** faster H.264 MP4 probe (`12.1 -> 1.5 ms`), **`9.5x`** faster DNxHR MOV probe (`10.7 -> 1.1 ms`), **`2.3x–2.7x`** 4K 10-bit `swscale`, **`1.6x`** DNxHR decode, `8,673/8,673` `checkasm` PASS, SHA-256 bit-exact decode parity, and independently reproduced upstream's AVX2 NV12 chroma OOB bug and confirmed our fix.
- **Photon (`chairfull/fast-file-browser`, commit `34d29191`):** Integrated an optional `deckard-ffmpeg` helper after measuring **`-49%` median runtime** vs system FFmpeg on a 2012 pre-AVX2 **AMD FX-6300** (confirming both pre-AVX2 safety and portable C demux/pipeline speedups).
- **`nervosys/IronAV` (PR `#95`):** Independent 24-thread scaling test that honestly exposed upstream FFmpeg's hardcoded `MAX_AUTO_THREADS = 16` ceiling and 16–24T HEVC `pthread_frame` lock contention (actively tracked on our roadmap for a 32-thread lazy-spin unlock).
- **Ran your own independent benchmark?** [Open an issue or PR](https://github.com/timsoret/deckard-ffmpeg/issues/new?template=benchmark-replication.yml) with your CPU, compiler, and SHA-256 parity output to be added here.

### Phase 4 Cross-Platform & Codec Highlights (`deckard-9.1-p4`, Verified Real Footage & CI `checkasm`)

All Phase 4 commits (`674eccb29f` -> `cc960e6463`) are verified **3/3 GREEN in CI** across Windows x64, Linux x86_64, and real Apple Silicon (`macos-15` M1) with **bit-exact FNV-64 / SHA-256 parity**:

| Platform / Real-Footage Target | Metric | Baseline | `deckard-9.1-p4` | Proved Gain |
|---|---|---:|---:|---:|
| **Apple Silicon (`macos-15` M1)** `prores_idct_put_10_neon` | `checkasm --bench` | `104.9 ns` (C) | **`28.1 ns`** (NEON) | **`3.67x`** |
| **Apple Silicon (`macos-15` M1)** `prores_idct_put_12_neon` | `checkasm --bench` | `88.0 ns` (C) | **`31.7 ns`** (`29.9 ns` run 2) | **`2.78x`** |
| **Apple Silicon (`macos-15` M1)** `P010LE`/`P012LE`/`P016LE` | `swscale` NEON `LD2` | Pure C | **3/3 SHA-256 exact** | 16 px/iter NEON |
| **x86_64 AVX2** `hevc_idct_16x16_10` (`col_limit`) | `checkasm --bench` | `373.2` AVX (`3576.6` C) | **`219.9`** (AVX2) | **`1.70x`** vs AVX (**`16.21x`** vs C) |
| **x86_64 AVX2** `hevc_idct_32x32_10` (`col_limit`) | `checkasm --bench` | `2052.4` AVX (`25595.6` C) | **`1241.2`** (AVX2) | **`1.65x`** vs AVX (**`20.55x`** vs C) |
| **4K DNxHR HQX 10-bit** (`real_4k_dnxhr_hqx10.mov`) | MT / 1T CPU-fps | `170.7` / `19.1` (BtbN) | **`265.9`** / **`21.5`** | **`+55.7%`** MT / **`+12.6%`** 1T |
| **4K DNxHR 4:4:4 10-bit** (`real_4k_dnxhr_444_10.mov`) | MT / 1T CPU-fps | `130.0` / `11.9` (BtbN) | **`176.3`** / **`14.2`** | **`+35.6%`** MT / **`+19.4%`** 1T |
| **1080p60 VP9 WebM** (*Big Buck Bunny* 10m34s) | 1T CPU-fps / MT SW / Open | `186.4` / `1548.5` / `3.21 ms` | **`200.0`** / **`1773.5`** / **`1.29 ms`** | **`+7.3%`** 1T / **`+14.5%`** MT / **`2.49x`** Open |
| **4K60 / 8K60 HEVC 10-bit HDR10 SW** | 1T CPU-fps vs `p3` | `14.6` / `3.9 cpu-fps` | **`15.1`** / **`4.0 cpu-fps`** | **`+3.3%`** / **`+1.7%`** over `p3` |
| **MSVC PGO VP9 Stack-Overflow Fix (`cc960e6463`)** | `inter_pred_8bpp` stack / size | `1.01 MB` stack overflow | **`0` crash, `-294 KB`** | Total 6-DLLs **`10.11 MiB`** (`-12.5%`) |

### Official FFmpeg `checkasm`, Binary Footprint & Security Hygiene

| Gate | Official BtbN / Stock 9.1 | `deckard-9.1-p4` |
|---|---|---|
| Cross-Platform CI (`Linux GCC checkasm`, `Linux GCC Zero-PGO Real-Footage A/B`, `Upstream FATE + 0-ULP`, `TSan+ASan/LSan/UBSan`, `macOS M1 VM`, `Windows MSVC LTO`) | Baseline | **6 / 6 GREEN** (`3,122/3,122` Upstream FATE + 28-workload Zero-PGO E2E + `796/796` gated kernels + 11/11 regressions + Wave 9 7-codec ASan/UBSan + 40-case `swscale` parity) |
| Upstream FFmpeg `checkasm` (x86_64 AVX2 + ARM64 NEON) | Baseline | **`100%` PASS** (`hevc_idct_32x32_10_avx2` **`20.55x`** vs C; `prores_idct_put_10_neon` **`3.67x`** vs C on M1 VM) |
| `checkasm --bench` (`yuv2yuvX_8_4_0_512_accurate` / `yuv2nv12cX_4_512`) | `559.7 cyc` AVX / `±1` UV dither bug | **`329.7 cyc`** (**`18.02x`** vs C) / **`1,028.1 cyc`** (**`15.49x`** vs C, `0` diffs) |
| Total 6-DLL Footprint (`avcodec`/`avformat`/`avutil`/`swscale`/`swresample`/`avfilter`) | `11.55 MiB` (`12,102,144 B` MSVC) | **`10.11 MiB`** (`10,599,424 B`, **`-12.5%`** vs Stock MSVC; `~8.8x` smaller than BtbN) |
| Decoded Pixel Parity (FNV-64 across all public + cinema clips) | Baseline | **`100%` EXACT match** (`BtbN == Stock == Deckard`) |
| End-to-End 4K `ffmpeg` Scale SHA-256 (`-cpuflags 0` pure C vs full AVX2/NEON) | x86 NV12 **FAIL** | **x86 `5/5` + ARM64 `3/3` exact match** |
| `libswscale` 40-Case Parity + Canary Row-Overrun Suite (incl. 4K -> 1080p NV12) | `29 / 40` (**`11` FAIL**, `290,059` UV diffs, `151` OOB) | **`40 / 40` PASS** (`0` diffs, `0` OOB) |
| Local Path & `.pdb` String Leaks / Deterministic PE (`/Brepro`) | `228` leaks / `False` | **`0` leaks** / **`True`** (`10/10` binaries, zero `pgort` dep) |

---

## Reproduce on Your Own Machine with the Exact Same Public Real Footage (No Synthetic Files)

**Windows x64:** Download the prebuilt Win64 LGPL `.zip` (`clang-cl 23.1.7` ThinLTO+PGO or MSVC LTO) from [Releases](https://github.com/timsoret/deckard-ffmpeg/releases/tag/deckard-9.1-p10) (or build from source below) and run:

```powershell
# Auto-downloads official BtbN FFmpeg 9.1 (GCC) + SHA-256-verified real 1080p/4K public corpus
# (repo.jellyfin.org/test-videos + fate-suite.ffmpeg.org), runs 40-case swscale parity/canary +
# 9 4K swscale benchmarks + real-footage open/seek/scrub/decode & 3-way FNV-64 hash parity:
powershell -NoProfile -ExecutionPolicy Bypass -File bench\run_public_bench.ps1 -DeckardBin .\bin -DownloadBtbN

# Full multi-resolution corpus including native 8K60 AV1 HDR10, 8K60 HEVC HDR10,
# real-source 8K ProRes 422 HQ & 4444 12-bit, and 1080p60 VP9 WebM (Big Buck Bunny):
powershell -NoProfile -ExecutionPolicy Bypass -File bench\run_public_bench.ps1 -DeckardBin .\bin -DownloadBtbN -Include8K
```

**Linux / macOS:** Build with standard `./configure && make -j$(nproc) ffmpeg tests/checkasm/checkasm` and run:

```bash
# Default real 1080p/4K corpus + real-frame 4K HDR10 swscale parity & timing (set INCLUDE_8K=1 for 8K):
bash bench/run_public_bench.sh ./build
```

---

## Evaluating `deckard-ffmpeg` in Professional Applications

`deckard-ffmpeg` is **strictly LGPL-2.1+** (`--disable-gpl`), preserves **100% drop-in ABI compatibility** with upstream FFmpeg `9.1` (`avcodec-63`, `avformat-63`, `avutil-61`, `swscale-10`, `swresample-7`, `avfilter-12`), and uses **runtime CPUID dispatch only** (zero `/arch:AVX2` or `-mavx2` build flags).

Media players, NLEs, broadcast pipelines, and transcoders (**mpv**, **VLC**, **OBS Studio**, **Jellyfin**, **Blender VSE**, **Kdenlive**, **Shotcut**, **HandBrake**) can evaluate `deckard-ffmpeg` directly:
- **Linux / macOS:** Build `deckard/9.1` with your standard upstream `./configure` flags — all portable C demux/threading/VP9/HEVC improvements and x86_64 AVX2 / ARM64 NEON SIMD activate automatically via runtime CPUID.
- **Windows x64:** Drop the 6 LGPL DLLs from [Releases](https://github.com/timsoret/deckard-ffmpeg/releases/tag/deckard-9.1-p10) beside any FFmpeg 9.1-linked binary (standalone Win64 releases include native LGPL `h264_nvenc`/`hevc_nvenc`/`av1_nvenc`, NVDEC/CUVID, and all 11 open-source `*_cuda` filters compiled via `--enable-cuda-llvm`, alongside our shipping `clang-cl 23.1.7` ThinLTO+PGO SDK with `HAVE_INLINE_ASM=1`), or build with your own codec matrix via `scripts/build_win64_msvc.ps1`.
- **Upstreaming:** Prefer cherry-picking individual fixes into upstream FFmpeg? See [`patches/upstream/UPSTREAMING.md`](patches/upstream/UPSTREAMING.md) for our standalone `checkasm`-verified FFmpeg patch series, [`patches/dav1d/README.md`](patches/dav1d/README.md) for our **22 standalone BSD-2-Clause `libdav1d` patches**, and [`patches/dav2d/README.md`](patches/dav2d/README.md) for our **16 standalone BSD-2-Clause `dav2d` AV2 patches**.

## Building & Staying Synced with Upstream

```powershell
# Reproducible minimal LGPL-2.1+ Windows x64 LTO build (fetches pinned dav1d + applies patches/dav1d + zlib-ng)
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build_win64_msvc.ps1 -Jobs 6

# Standalone CLI LGPL-2.1+ build with native NVENC + CUVID + CUDA-LLVM filters (requires MSYS2 Clang with NVPTX target)
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build_win64_msvc.ps1 -EnableNvidiaCuda -Jobs 6

# Optional 2-step PGO build (defaults to /USEPROFILE:PGD=...,AGGRESSIVE on PgoUse)
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build_win64_msvc.ps1 -PgoMode PgoGen -OutSubdir pgo-gen -Jobs 6
# ... train with bench_ffmpeg / ffmpeg / ffprobe & merge *.pgc via pgomgr ...
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\build_win64_msvc.ps1 -PgoMode PgoUse -Jobs 6
```

Every upstream FFmpeg release branch gets a matching `deckard/<version>` branch (`deckard/9.1`, `deckard/9.2`, `deckard/10.0`, ...) merged cleanly from `upstream/release/<version>`. See [`DECKARD.md`](DECKARD.md) for the complete patch breakdown, LGPL-2.1+ relinking details, and third-party notices, and [`bench/README.md`](bench/README.md) to reproduce every number above.

*FFmpeg is a trademark of Fabrice Bellard, originator of the FFmpeg project. `deckard-ffmpeg` is an independent, unofficial open-source fork and is not affiliated with or endorsed by the FFmpeg project.*

---

# FFmpeg README

FFmpeg is a collection of libraries and tools to process multimedia content
such as audio, video, subtitles and related metadata.

## Libraries

* `libavcodec` provides implementation of a wider range of codecs.
* `libavformat` implements streaming protocols, container formats and basic I/O access.
* `libavutil` includes hashers, decompressors and miscellaneous utility functions.
* `libavfilter` provides means to alter decoded audio and video through a directed graph of connected filters.
* `libavdevice` provides an abstraction to access capture and playback devices.
* `libswresample` implements audio mixing and resampling routines.
* `libswscale` implements color conversion and scaling routines.

## Tools

* [ffmpeg](https://ffmpeg.org/ffmpeg.html) is a command line toolbox to
  manipulate, convert and stream multimedia content.
* [ffplay](https://ffmpeg.org/ffplay.html) is a minimalistic multimedia player.
* [ffprobe](https://ffmpeg.org/ffprobe.html) is a simple analysis tool to inspect
  multimedia content.
* Additional small tools such as `aviocat`, `ismindex` and `qt-faststart`.

## Documentation

The offline documentation is available in the **doc/** directory.

The online documentation is available in the main [website](https://ffmpeg.org)
and in the [wiki](https://trac.ffmpeg.org).

### Examples

Coding examples are available in the **doc/examples** directory.

## License

FFmpeg codebase is mainly LGPL-licensed with optional components licensed under
GPL. Please refer to the LICENSE file for detailed information.

## Contributing

Patches should be submitted to [Forgejo](https://code.ffmpeg.org/FFmpeg/FFmpeg/pulls) or the [ffmpeg-devel mailing list](https://lists.ffmpeg.org/mailman3/lists/ffmpeg-devel.ffmpeg.org/) using `git format-patch` or `git send-email`. Github pull requests should be avoided because they are not part of our review process and **will be ignored**.

See [https://ffmpeg.org/developer.html](https://ffmpeg.org/developer.html) for more information.
