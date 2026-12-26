#!/usr/bin/env bash
# ============================================================================
# Deckard FFmpeg — Fully Statically Linked Linux LGPL-2.1+ Builder (musl)
#
# Produces true 100% static ELF binaries (ffmpeg, ffprobe) with ZERO runtime
# .so dependencies (`readelf -d` has 0 NEEDED entries — runs on any Linux
# distro and `FROM scratch` containers).
#
# Intended to run inside Alpine Linux (e.g. alpine:3.21 on x86_64 or arm64):
#   docker run --rm -v "$PWD:/src:ro" -v "$PWD/out:/out" alpine:3.21 sh -c \
#     "apk add --no-cache bash git gcc g++ make cmake ninja meson nasm pkgconf perl diffutils file binutils musl-dev linux-headers xz tar coreutils && OUT_DIR=/out bash /src/scripts/build_static_linux.sh"
#
# Pinned LGPL-2.1+ compatible static dependencies:
#   - zlib-ng  tag    2.3.3   (Zlib License)   https://github.com/zlib-ng/zlib-ng.git
#   - dav1d    commit 12da134 (BSD-2-Clause)   https://code.videolan.org/videolan/dav1d.git
#   - dav2d    commit 3a55fdf (BSD-2-Clause)   https://code.videolan.org/videolan/dav2d.git
#   - musl     system libc    (MIT License)
# ============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FFMPEG_SRC="$(cd "${SCRIPT_DIR}/.." && pwd)"
OUT_DIR="${OUT_DIR:-/tmp/deckard-static-out}"
WORK_DIR="${WORK_DIR:-/tmp/deckard-static-work}"
JOBS="${JOBS:-$(nproc)}"
EXTRA_VERSION="${EXTRA_VERSION:-deckard-static}"

UNAME_M="$(uname -m)"
case "${UNAME_M}" in
    x86_64)  ARCH="x86_64";  RELEASE_ARCH="x86_64" ;;
    aarch64|arm64) ARCH="aarch64"; RELEASE_ARCH="arm64" ;;
    *)
        echo "Unsupported Linux architecture: ${UNAME_M}" >&2
        exit 1
        ;;
esac

echo "=== Deckard FFmpeg Static Linux (${RELEASE_ARCH}, musl) ==="
echo "  Source: ${FFMPEG_SRC}"
echo "  Work:   ${WORK_DIR}"
echo "  Out:    ${OUT_DIR}"
echo "  Jobs:   ${JOBS}"

mkdir -p "${WORK_DIR}/deps" "${OUT_DIR}/bin"

# Route source through neutral symlink so binary strings contain zero host/user paths
NEUTRAL_SRC="${WORK_DIR}/src-deckard"
ln -sfn "${FFMPEG_SRC}" "${NEUTRAL_SRC}"
PATHMAP_FLAGS="-ffile-prefix-map=${WORK_DIR}=/deckard"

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
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX="${ZLIB_PREFIX}" \
        -DCMAKE_INSTALL_LIBDIR=lib \
        -DCMAKE_C_FLAGS="-O3 -ffunction-sections -fdata-sections ${PATHMAP_FLAGS}" \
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

# 3. Build static Deckard-patched libdav1d
DAV1D_PREFIX="${WORK_DIR}/prefix-dav1d"
if [[ ! -f "${DAV1D_PREFIX}/lib/libdav1d.a" ]]; then
    rm -rf "${WORK_DIR}/obj-dav1d"
    CFLAGS="-O3 -ffunction-sections -fdata-sections ${PATHMAP_FLAGS}" \
    meson setup "${WORK_DIR}/obj-dav1d" "${DAV1D_SRC}" \
        --prefix="${DAV1D_PREFIX}" --libdir=lib --buildtype=release \
        -Ddefault_library=static \
        -Dlogging=false -Denable_tools=false -Denable_tests=false \
        -Denable_examples=false -Denable_docs=false
    ninja -C "${WORK_DIR}/obj-dav1d" -j "${JOBS}"
    meson install -C "${WORK_DIR}/obj-dav1d"
fi

# 4. Build static Deckard-patched libdav2d
DAV2D_PREFIX="${WORK_DIR}/prefix-dav2d"
if [[ ! -f "${DAV2D_PREFIX}/lib/libdav2d.a" ]]; then
    rm -rf "${WORK_DIR}/obj-dav2d"
    CFLAGS="-O3 -ffunction-sections -fdata-sections ${PATHMAP_FLAGS}" \
    meson setup "${WORK_DIR}/obj-dav2d" "${DAV2D_SRC}" \
        --prefix="${DAV2D_PREFIX}" --libdir=lib --buildtype=release \
        -Ddefault_library=static \
        -Dlogging=false -Denable_tools=false -Denable_tests=false \
        -Denable_examples=false -Denable_docs=false
    ninja -C "${WORK_DIR}/obj-dav2d" -j "${JOBS}"
    meson install -C "${WORK_DIR}/obj-dav2d"
fi

# 5. Configure & build fully static LGPL-2.1+ Deckard FFmpeg
FF_OBJ="${WORK_DIR}/obj-ffmpeg"
rm -rf "${FF_OBJ}"
mkdir -p "${FF_OBJ}"

export PKG_CONFIG_PATH="${ZLIB_PREFIX}/lib/pkgconfig:${DAV1D_PREFIX}/lib/pkgconfig:${DAV2D_PREFIX}/lib/pkgconfig"

(
    cd "${FF_OBJ}"
    "${NEUTRAL_SRC}/configure" \
        --prefix="${OUT_DIR}" \
        --arch="${ARCH}" \
        --target-os=linux \
        --ar=gcc-ar \
        --ranlib=gcc-ranlib \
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
        --enable-lto \
        --disable-encoder=aac \
        --extra-cflags="-O3 -ffunction-sections -fdata-sections -I${ZLIB_PREFIX}/include ${PATHMAP_FLAGS}" \
        --extra-cxxflags="-O3 -ffunction-sections -fdata-sections -I${ZLIB_PREFIX}/include ${PATHMAP_FLAGS}" \
        --extra-ldflags="-static -L${ZLIB_PREFIX}/lib -Wl,--gc-sections" \
        --extra-libs="-lpthread -lm"

    make -j "${JOBS}" ffmpeg ffprobe
    install -m 0755 ffmpeg "${OUT_DIR}/bin/ffmpeg"
    install -m 0755 ffprobe "${OUT_DIR}/bin/ffprobe"
)

strip --strip-all "${OUT_DIR}/bin/ffmpeg" "${OUT_DIR}/bin/ffprobe"

# 6. Verification Gates (True 100% static ELF + LEG-004 + functional smoke)
echo "=== Verifying true static ELF linkage ==="
for bin in "${OUT_DIR}/bin/ffmpeg" "${OUT_DIR}/bin/ffprobe"; do
    file "${bin}"
    if readelf -d "${bin}" 2>/dev/null | grep -q 'NEEDED'; then
        echo "ERROR: ${bin} has dynamic NEEDED entries!" >&2
        readelf -d "${bin}" >&2
        exit 1
    fi
    if ! readelf -l "${bin}" 2>/dev/null | grep -q 'LOAD'; then
        echo "ERROR: ${bin} is not a valid ELF executable!" >&2
        exit 1
    fi
    if readelf -l "${bin}" 2>/dev/null | grep -q 'INTERP'; then
        echo "ERROR: ${bin} has a PT_INTERP dynamic loader segment (not 100% static)!" >&2
        readelf -l "${bin}" >&2
        exit 1
    fi
    echo "  PASS: $(basename "${bin}") is 100% statically linked (0 NEEDED, 0 PT_INTERP)"
done

echo "=== Verifying LGPL-2.1+ / LEG-004 / Deckard decoders & filters ==="
"${OUT_DIR}/bin/ffmpeg" -version
"${OUT_DIR}/bin/ffprobe" -version
DECS="$("${OUT_DIR}/bin/ffmpeg" -v error -decoders)"
ENCS="$("${OUT_DIR}/bin/ffmpeg" -v error -encoders)"
FLTS="$("${OUT_DIR}/bin/ffmpeg" -v error -filters)"
BSFS="$("${OUT_DIR}/bin/ffmpeg" -v error -bsfs)"
grep -q 'libdav1d' <<< "${DECS}"
grep -q 'libdav2d' <<< "${DECS}"
grep -q 'gblur' <<< "${FLTS}"
grep -q 'nlmeans' <<< "${FLTS}"
grep -q 'dovi_split' <<< "${BSFS}"
if grep -Eq '^[[:space:]]*A[[:graph:]]{5}[[:space:]]+aac[[:space:]]' <<< "${ENCS}"; then
    echo "ERROR: LEG-004 violation — software 'aac' encoder must be disabled!" >&2
    exit 1
fi
echo "  PASS: libdav1d, libdav2d, gblur, nlmeans, dovi_split present; SW aac encoder disabled"

# Real encode + filter + decode functional smoke test (avoid EPIPE on early ffprobe EOF under pipefail)
"${OUT_DIR}/bin/ffmpeg" -nostdin -v error -f lavfi -i testsrc2=size=320x180:rate=30:duration=0.5 \
    -vf "gblur=sigma=3,scale=160:90:flags=lanczos" -c:v prores_ks -profile:v 2 -f matroska - \
    | "${OUT_DIR}/bin/ffmpeg" -v error -i - -f null -
"${OUT_DIR}/bin/ffmpeg" -nostdin -y -v error -f lavfi -i sine=frequency=440:duration=0.5 -c:a flac /tmp/smoke_static.flac
"${OUT_DIR}/bin/ffprobe" -v error -show_entries stream=codec_name -of default=nw=1:nk=1 /tmp/smoke_static.flac | grep -qx 'flac'
rm -f /tmp/smoke_static.flac
echo "  PASS: Real filter + ProRes + FLAC + ffprobe smoke tests succeeded"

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

This static binary distribution contains components under LGPL-2.1+, BSD-2-Clause,
Zlib, and MIT licenses. Full matching source code and build scripts are available
at https://github.com/timsoret/deckard-ffmpeg.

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
    cat <<'EOF'

--------------------------------------------------------------------------------
4. musl libc — MIT License (statically linked into Linux binaries)
--------------------------------------------------------------------------------
EOF
    if [[ -f /usr/share/licenses/musl/COPYRIGHT ]]; then
        cat /usr/share/licenses/musl/COPYRIGHT
    else
        cat <<'MUSLEOF'
musl as a whole is licensed under the standard MIT license:
Copyright (c) 2005-2020 Rich Felker, et al.
Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:
The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.
THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
MUSLEOF
    fi
} > "${OUT_DIR}/THIRD_PARTY_NOTICES.txt"

ls -lh "${OUT_DIR}/bin/ffmpeg" "${OUT_DIR}/bin/ffprobe" "${OUT_DIR}/THIRD_PARTY_NOTICES.txt"
