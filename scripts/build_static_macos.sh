#!/usr/bin/env bash
# ============================================================================
# Deckard FFmpeg — Self-Contained Static-Libs macOS LGPL-2.1+ Builder
#
# Builds standalone arm64 or x86_64 binaries (ffmpeg, ffprobe) with ALL FFmpeg
# libraries (libav*) and third-party dependencies (zlib-ng, Deckard-patched
# libdav1d, Deckard-patched libdav2d) statically linked — zero Homebrew, zero
# @rpath/libav*.dylib, zero /Users/ path leaks.
#
# Note: Apple prohibits statically linking libSystem.B.dylib and macOS system
# frameworks; binaries link strictly against built-in /usr/lib/libSystem.B.dylib
# and Apple /System/Library/Frameworks/* (VideoToolbox, AudioToolbox, Security).
#
# Usage:
#   ./scripts/build_static_macos.sh --arch arm64|x86_64 [--out-dir <dir>]
# ============================================================================
set -euo pipefail

ARCH="arm64"
MACOS_MIN_VERSION="13.0"
OUT_DIR=""
WORK_DIR=""
EXTRA_VERSION="deckard-static"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --arch)          ARCH="${2:?missing arch (arm64|x86_64)}"; shift 2 ;;
        --min-macos)     MACOS_MIN_VERSION="${2:?missing version}"; shift 2 ;;
        --out-dir)       OUT_DIR="${2:?missing out dir}"; shift 2 ;;
        --work-dir)      WORK_DIR="${2:?missing work dir}"; shift 2 ;;
        --extra-version) EXTRA_VERSION="${2:?missing extra version}"; shift 2 ;;
        *)
            echo "Unknown argument: $1" >&2
            exit 2
            ;;
    esac
done

case "${ARCH}" in
    arm64)  CPU_FAMILY="aarch64"; CPU_NAME="arm64";  ARCH_TUNE="-mcpu=apple-m1" ;;
    x86_64) CPU_FAMILY="x86_64";  CPU_NAME="x86_64"; ARCH_TUNE="-march=haswell" ;;
    *)
        echo "Invalid --arch '${ARCH}'. Expected arm64 or x86_64." >&2
        exit 2
        ;;
esac

if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "This script must run on macOS (Darwin)." >&2
    exit 1
fi

for tool in clang xcrun otool strip cmake meson ninja pkg-config git; do
    if ! command -v "${tool}" >/dev/null 2>&1; then
        echo "Missing required tool '${tool}'." >&2
        exit 1
    fi
done
if [[ "${ARCH}" == "x86_64" ]] && ! command -v nasm >/dev/null 2>&1; then
    echo "Missing 'nasm' (required for x86_64 assembly)." >&2
    exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FFMPEG_SRC="$(cd "${SCRIPT_DIR}/.." && pwd)"
HOST_ARCH="$(uname -m)"
SDKROOT="$(xcrun --sdk macosx --show-sdk-path)"
JOBS="$(sysctl -n hw.ncpu)"
[[ "${JOBS}" -lt 4 ]] && JOBS=4

# Route build through neutral /tmp path so FFMPEG_CONFIGURATION and binaries contain zero /Users/ paths (SEC-072)
WORK_DIR="${WORK_DIR:-/tmp/deckard-static-macos-${ARCH}}"
OUT_DIR="${OUT_DIR:-/tmp/deckard-static-out-macos-${ARCH}}"
mkdir -p "${WORK_DIR}/deps" "${OUT_DIR}/bin"

NEUTRAL_SRC="${WORK_DIR}/src-deckard"
ln -sfn "${FFMPEG_SRC}" "${NEUTRAL_SRC}"
# Never pass $FFMPEG_SRC (which may live under /Users/...) inside --extra-cflags because configure embeds
# --extra-cflags verbatim in FFMPEG_CONFIGURATION; routing through $NEUTRAL_SRC under $WORK_DIR keeps it 100% leak-free!
PATHMAP_FLAGS="-ffile-prefix-map=${WORK_DIR}=/deckard"

echo "=== Deckard FFmpeg Static-Libs macOS (${ARCH}, host=${HOST_ARCH}) ==="
echo "  SDK:  ${SDKROOT}"
echo "  Work: ${WORK_DIR}"
echo "  Out:  ${OUT_DIR}"

# 1. Fetch pinned dependencies
ZLIB_SRC="${WORK_DIR}/deps/zlib-ng"
if [[ ! -f "${ZLIB_SRC}/CMakeLists.txt" ]]; then
    git clone --depth 1 --branch 2.3.3 https://github.com/zlib-ng/zlib-ng.git "${ZLIB_SRC}"
fi

DAV1D_SRC="${WORK_DIR}/deps/dav1d"
if [[ ! -f "${DAV1D_SRC}/meson.build" ]]; then
    git clone https://code.videolan.org/videolan/dav1d.git "${DAV1D_SRC}" \
        || git clone https://github.com/videolan/dav1d.git "${DAV1D_SRC}"
    git -C "${DAV1D_SRC}" checkout 12da134
fi
if [[ -d "${FFMPEG_SRC}/patches/dav1d" ]]; then
    git -C "${DAV1D_SRC}" checkout -- .
    git -C "${DAV1D_SRC}" clean -fd
    for pf in "${FFMPEG_SRC}"/patches/dav1d/*.patch; do
        [[ -f "${pf}" ]] || continue
        echo "Applying dav1d patch $(basename "${pf}")..."
        git -C "${DAV1D_SRC}" apply "${pf}"
    done
fi

DAV2D_SRC="${WORK_DIR}/deps/dav2d"
if [[ ! -f "${DAV2D_SRC}/meson.build" ]]; then
    git clone https://code.videolan.org/videolan/dav2d.git "${DAV2D_SRC}"
    git -C "${DAV2D_SRC}" checkout 3a55fdf
fi
if [[ -d "${FFMPEG_SRC}/patches/dav2d" ]]; then
    git -C "${DAV2D_SRC}" checkout -- .
    git -C "${DAV2D_SRC}" clean -fd
    for pf in "${FFMPEG_SRC}"/patches/dav2d/*.patch; do
        [[ -f "${pf}" ]] || continue
        echo "Applying dav2d patch $(basename "${pf}")..."
        git -C "${DAV2D_SRC}" apply "${pf}"
    done
fi

# 2. Build static zlib-ng (compat mode + runtime CPU detection)
ZLIB_PREFIX="${WORK_DIR}/prefix-zlib"
if [[ ! -f "${ZLIB_PREFIX}/lib/libz.a" ]]; then
    rm -rf "${WORK_DIR}/obj-zlib"
    cmake -S "${ZLIB_SRC}" -B "${WORK_DIR}/obj-zlib" -G Ninja \
        -DCMAKE_SYSTEM_NAME=Darwin \
        -DCMAKE_SYSTEM_PROCESSOR="${CPU_NAME}" \
        -DCMAKE_OSX_ARCHITECTURES="${ARCH}" \
        -DCMAKE_OSX_DEPLOYMENT_TARGET="${MACOS_MIN_VERSION}" \
        -DCMAKE_OSX_SYSROOT="${SDKROOT}" \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX="${ZLIB_PREFIX}" \
        -DCMAKE_INSTALL_LIBDIR=lib \
        -DCMAKE_C_FLAGS="-O3 ${ARCH_TUNE} ${PATHMAP_FLAGS}" \
        -DBUILD_SHARED_LIBS=OFF \
        -DBUILD_TESTING=OFF \
        -DZLIB_COMPAT=ON \
        -DWITH_OPTIM=ON \
        -DWITH_RUNTIME_CPU_DETECTION=ON \
        -DWITH_GZFILEOP=OFF \
        -DINSTALL_UTILS=OFF
    cmake --build "${WORK_DIR}/obj-zlib" -j "${JOBS}"
    cmake --install "${WORK_DIR}/obj-zlib"
fi

# 3. Meson cross file for clean arm64/x86_64 builds
AR_BIN="$(xcrun --find ar)"
CROSS_FILE="${WORK_DIR}/meson-cross-${ARCH}.ini"
cat > "${CROSS_FILE}" <<EOF
[binaries]
c = ['xcrun', 'clang', '-arch', '${ARCH}', '-isysroot', '${SDKROOT}']
ar = '${AR_BIN}'
strip = 'strip'
nasm = 'nasm'

[built-in options]
c_args = ['-arch', '${ARCH}', '-mmacosx-version-min=${MACOS_MIN_VERSION}', '-isysroot', '${SDKROOT}', '-O3', '${ARCH_TUNE}', '-ffile-prefix-map=${WORK_DIR}=/deckard']
c_link_args = ['-arch', '${ARCH}', '-mmacosx-version-min=${MACOS_MIN_VERSION}', '-isysroot', '${SDKROOT}']

[host_machine]
system = 'darwin'
cpu_family = '${CPU_FAMILY}'
cpu = '${CPU_NAME}'
endian = 'little'
EOF

# 4. Build static Deckard-patched libdav1d & libdav2d
DAV1D_PREFIX="${WORK_DIR}/prefix-dav1d"
if [[ ! -f "${DAV1D_PREFIX}/lib/libdav1d.a" ]]; then
    rm -rf "${WORK_DIR}/obj-dav1d"
    meson setup "${WORK_DIR}/obj-dav1d" "${DAV1D_SRC}" \
        --cross-file="${CROSS_FILE}" \
        --prefix="${DAV1D_PREFIX}" --libdir=lib --buildtype=release \
        -Ddefault_library=static \
        -Dlogging=false -Denable_tools=false -Denable_tests=false \
        -Denable_examples=false -Denable_docs=false
    ninja -C "${WORK_DIR}/obj-dav1d" -j "${JOBS}"
    meson install -C "${WORK_DIR}/obj-dav1d"
fi

DAV2D_PREFIX="${WORK_DIR}/prefix-dav2d"
if [[ ! -f "${DAV2D_PREFIX}/lib/libdav2d.a" ]]; then
    rm -rf "${WORK_DIR}/obj-dav2d"
    meson setup "${WORK_DIR}/obj-dav2d" "${DAV2D_SRC}" \
        --cross-file="${CROSS_FILE}" \
        --prefix="${DAV2D_PREFIX}" --libdir=lib --buildtype=release \
        -Ddefault_library=static \
        -Dlogging=false -Denable_tools=false -Denable_tests=false \
        -Denable_examples=false -Denable_docs=false
    ninja -C "${WORK_DIR}/obj-dav2d" -j "${JOBS}"
    meson install -C "${WORK_DIR}/obj-dav2d"
fi

# 5. Configure & build self-contained static-libs Deckard FFmpeg
FF_OBJ="${WORK_DIR}/obj-ffmpeg"
rm -rf "${FF_OBJ}"
mkdir -p "${FF_OBJ}"

CROSS_ARGS=()
if [[ "${ARCH}" != "${HOST_ARCH}" ]]; then
    CROSS_ARGS+=(--enable-cross-compile)
fi

EXTRA_CFLAGS="-arch ${ARCH} -mmacosx-version-min=${MACOS_MIN_VERSION} -isysroot ${SDKROOT} -O3 ${ARCH_TUNE} -I${ZLIB_PREFIX}/include ${PATHMAP_FLAGS}"
EXTRA_LDFLAGS="-arch ${ARCH} -mmacosx-version-min=${MACOS_MIN_VERSION} -isysroot ${SDKROOT} -L${ZLIB_PREFIX}/lib -Wl,-dead_strip"

export PKG_CONFIG_PATH="${ZLIB_PREFIX}/lib/pkgconfig:${DAV1D_PREFIX}/lib/pkgconfig:${DAV2D_PREFIX}/lib/pkgconfig"

(
    cd "${FF_OBJ}"
    "${NEUTRAL_SRC}/configure" \
        --prefix="${OUT_DIR}" \
        --arch="${ARCH}" \
        --target-os=darwin \
        ${CROSS_ARGS[@]+"${CROSS_ARGS[@]}"} \
        --cc="xcrun clang" \
        --cxx="xcrun clang++" \
        --extra-version="${EXTRA_VERSION}" \
        --pkg-config-flags="--static" \
        --enable-static \
        --disable-shared \
        --disable-gpl \
        --disable-nonfree \
        --disable-version3 \
        --disable-debug \
        --disable-doc \
        --disable-indevs \
        --disable-outdevs \
        --enable-indev=lavfi \
        --disable-ffplay \
        --disable-autodetect \
        --enable-ffmpeg \
        --enable-ffprobe \
        --enable-pthreads \
        --enable-zlib \
        --enable-libdav1d \
        --enable-libdav2d \
        --enable-videotoolbox \
        --enable-audiotoolbox \
        --enable-securetransport \
        --enable-lto \
        --disable-encoder=aac \
        --extra-cflags="${EXTRA_CFLAGS}" \
        --extra-cxxflags="${EXTRA_CFLAGS}" \
        --extra-ldflags="${EXTRA_LDFLAGS}"

    make -j "${JOBS}" ffmpeg ffprobe
    install -m 0755 ffmpeg "${OUT_DIR}/bin/ffmpeg"
    install -m 0755 ffprobe "${OUT_DIR}/bin/ffprobe"
)

# Strip symbols and ad-hoc sign (required on Apple Silicon macOS)
for bin in "${OUT_DIR}/bin/ffmpeg" "${OUT_DIR}/bin/ffprobe"; do
    strip -x "${bin}"
    codesign --force --sign - "${bin}" >/dev/null 2>&1 || true
done

# 6. Verification Gates (otool -L zero-third-party + arch + SEC-072 + LEG-004 + smoke)
echo "=== Verifying macOS static-libs linkage & SEC-072 hygiene ==="
for bin in "${OUT_DIR}/bin/ffmpeg" "${OUT_DIR}/bin/ffprobe"; do
    lipo -archs "${bin}" | grep -qx "${ARCH}"
    echo "  otool -L $(basename "${bin}"):"
    otool -L "${bin}"
    BAD_DEPS="$(otool -L "${bin}" | tail -n +2 | awk '{print $1}' | grep -Ev '^(/usr/lib/libSystem\.B\.dylib|/usr/lib/libobjc\.A\.dylib|/System/Library/Frameworks/)' || true)"
    if [[ -n "${BAD_DEPS}" ]]; then
        echo "ERROR: ${bin} links disallowed non-OS libraries:" >&2
        echo "${BAD_DEPS}" >&2
        exit 1
    fi
    if strings -a "${bin}" | grep -q '/Users/'; then
        echo "ERROR: SEC-072 violation — /Users/ path leak found in ${bin}!" >&2
        exit 1
    fi
    echo "  PASS: $(basename "${bin}") links ONLY Apple libSystem & system frameworks, 0 /Users/ leaks"
done

if [[ "${ARCH}" == "${HOST_ARCH}" ]]; then
    echo "=== Running native macOS functional & LEG-004 smoke checks ==="
    "${OUT_DIR}/bin/ffmpeg" -version
    "${OUT_DIR}/bin/ffprobe" -version
    DECS="$("${OUT_DIR}/bin/ffmpeg" -v error -decoders)"
    ENCS="$("${OUT_DIR}/bin/ffmpeg" -v error -encoders)"
    FLTS="$("${OUT_DIR}/bin/ffmpeg" -v error -filters)"
    BSFS="$("${OUT_DIR}/bin/ffmpeg" -v error -bsfs)"
    grep -q 'libdav1d' <<< "${DECS}"
    grep -q 'libdav2d' <<< "${DECS}"
    grep -q 'aac_at' <<< "${ENCS}"
    grep -q 'gblur' <<< "${FLTS}"
    grep -q 'nlmeans' <<< "${FLTS}"
    grep -q 'dovi_split' <<< "${BSFS}"
    if grep -Eq '^[[:space:]]*A[[:graph:]]{5}[[:space:]]+aac[[:space:]]' <<< "${ENCS}"; then
        echo "ERROR: LEG-004 violation — software 'aac' encoder must be disabled!" >&2
        exit 1
    fi
    "${OUT_DIR}/bin/ffmpeg" -v error -f lavfi -i testsrc2=size=320x180:rate=30:duration=0.5 \
        -vf "gblur=sigma=3,scale=160:90:flags=lanczos" -c:v prores_ks -profile:v 2 -f matroska - \
        | "${OUT_DIR}/bin/ffmpeg" -v error -i - -f null -
    echo "  PASS: Native macOS smoke + LEG-004 checks succeeded"
fi

# 7. Bundle licenses & verbatim THIRD_PARTY_NOTICES.txt (LGPL-2.1+ § 4 + Legal §10.38)
cp -f "${FFMPEG_SRC}/COPYING.LGPLv2.1" "${OUT_DIR}/COPYING.LGPLv2.1"
cp -f "${FFMPEG_SRC}/LICENSE.DECKARD" "${OUT_DIR}/LICENSE.DECKARD"

{
    cat <<'EOF'
================================================================================
DECKARD FFMPEG — THIRD-PARTY LICENSES & TRADEMARK NOTICES
================================================================================

FFmpeg Trademark Non-Affiliation Notice:
FFmpeg is a trademark of Fabrice Bellard, originator of the FFmpeg project.
Deckard FFmpeg is an independent LGPL-2.1+ fork maintained by Tim Soret and is
not affiliated with or endorsed by the FFmpeg project or Fabrice Bellard.

This self-contained macOS distribution statically links all FFmpeg libraries
(LGPL-2.1+) and third-party libraries (BSD-2-Clause, Zlib) and links dynamically
only against Apple's built-in libSystem and macOS system frameworks. Full
matching source code and build scripts are available at
https://github.com/timsoret/deckard-ffmpeg.

--------------------------------------------------------------------------------
1. VideoLAN dav1d (commit 12da134) — BSD-2-Clause License
--------------------------------------------------------------------------------
EOF
    cat "${DAV1D_SRC}/COPYING"
    cat <<'EOF'

--------------------------------------------------------------------------------
2. VideoLAN dav2d (commit 3a55fdf) — BSD-2-Clause License
--------------------------------------------------------------------------------
EOF
    cat "${DAV2D_SRC}/COPYING"
    cat <<'EOF'

--------------------------------------------------------------------------------
3. zlib-ng (v2.3.3) — Zlib License
--------------------------------------------------------------------------------
EOF
    cat "${ZLIB_SRC}/LICENSE.md"
} > "${OUT_DIR}/THIRD_PARTY_NOTICES.txt"

ls -lh "${OUT_DIR}/bin/ffmpeg" "${OUT_DIR}/bin/ffprobe" "${OUT_DIR}/THIRD_PARTY_NOTICES.txt"
