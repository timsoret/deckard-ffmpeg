param(
    [switch]$Clean,
    [string]$BuildRoot = "C:\b\ff",
    [int]$Jobs = 6,
    [string]$OutDir = "",
    [string]$WorkDir = "",
    [string]$ExtraVersion = "deckard-static"
)

$ErrorActionPreference = "Stop"

# ============================================================================
# Deckard FFmpeg — Zero-External-DLL Static Windows x64 LGPL-2.1+ Builder
#
# Produces standalone static ffmpeg.exe and ffprobe.exe (/MT static CRT +
# static libav* + static zlib-ng + static Deckard-patched libdav1d & libdav2d).
# Links ONLY built-in Windows OS DLLs (zero avcodec-*.dll, zero vcruntime140.dll,
# zero third-party DLLs), with /DELAYLOAD:mfplat.dll so headless Windows Server
# Core / Windows N systems run cleanly even without Media Feature Pack.
#
# Pinned LGPL-2.1+ compatible static dependencies:
#   - zlib-ng  tag    2.3.3   (Zlib License)   https://github.com/zlib-ng/zlib-ng.git
#   - dav1d    commit 12da134 (BSD-2-Clause)   https://code.videolan.org/videolan/dav1d.git
#   - dav2d    commit 3a55fdf (BSD-2-Clause)   https://code.videolan.org/videolan/dav2d.git
# ============================================================================

$ffSrc = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
if (-not $WorkDir) { $WorkDir = Join-Path $ffSrc "build-win64-static" }
if (-not $OutDir)  { $OutDir  = Join-Path $WorkDir "out" }
$depsDir = Join-Path $WorkDir "deps"

if ($Clean -and (Test-Path $WorkDir)) {
    Remove-Item -LiteralPath $WorkDir -Recurse -Force
}
New-Item -ItemType Directory -Force -Path $WorkDir, $depsDir, (Join-Path $OutDir "bin"), $BuildRoot | Out-Null

# Locate MSVC x64 toolchain
$vswhere = Join-Path ${env:ProgramFiles(x86)} "Microsoft Visual Studio\Installer\vswhere.exe"
if (-not (Test-Path $vswhere)) { throw "Visual Studio Installer (vswhere.exe) not found." }
$vsInstall = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
$vcvars = Join-Path $vsInstall "VC\Auxiliary\Build\vcvars64.bat"
if (-not (Test-Path $vcvars)) { throw "vcvars64.bat not found under $vsInstall" }

$vsCmake = Join-Path $vsInstall "Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe"
$vsNinja = Join-Path $vsInstall "Common7\IDE\CommonExtensions\Microsoft\CMake\Ninja\ninja.exe"
if (-not (Test-Path $vsCmake)) { $vsCmake = (Get-Command cmake -ErrorAction Stop).Source }
if (-not (Test-Path $vsNinja)) { $vsNinja = (Get-Command ninja -ErrorAction Stop).Source }

$msvcBin = Get-ChildItem (Join-Path $vsInstall "VC\Tools\MSVC") -Directory | Sort-Object Name -Descending | Select-Object -First 1 -ExpandProperty FullName
$msvcHostBin = Join-Path $msvcBin "bin\Hostx64\x64"
$dumpbin = Join-Path $msvcHostBin "dumpbin.exe"

$gitBash = "C:\Program Files\Git\bin\bash.exe"
if (-not (Test-Path $gitBash)) { $gitBash = (Get-Command bash.exe -ErrorAction Stop).Source }

foreach ($tool in @("git", "nasm", "make", "meson", "python")) {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
        throw "Required build tool '$tool' not found on PATH."
    }
}

# 1. Fetch pinned dependencies
$zlibSrc = Join-Path $depsDir "zlib-ng"
if (-not (Test-Path (Join-Path $zlibSrc "CMakeLists.txt"))) {
    & git clone --depth 1 --branch 2.3.3 https://github.com/zlib-ng/zlib-ng.git $zlibSrc
    if ($LASTEXITCODE -ne 0) { throw "Failed to clone zlib-ng 2.3.3" }
}
$dav1dSrc = Join-Path $depsDir "dav1d"
if (-not (Test-Path (Join-Path $dav1dSrc "meson.build"))) {
    & git clone https://code.videolan.org/videolan/dav1d.git $dav1dSrc
    if ($LASTEXITCODE -ne 0) {
        if (Test-Path $dav1dSrc) { Remove-Item -LiteralPath $dav1dSrc -Recurse -Force }
        & git clone https://github.com/videolan/dav1d.git $dav1dSrc
        if ($LASTEXITCODE -ne 0) { throw "Failed to clone dav1d" }
    }
    & git -C $dav1dSrc checkout 12da134
    if ($LASTEXITCODE -ne 0) { throw "Failed to checkout pinned dav1d 12da134" }
}
$dav2dSrc = Join-Path $depsDir "dav2d"
if (-not (Test-Path (Join-Path $dav2dSrc "meson.build"))) {
    & git clone https://code.videolan.org/videolan/dav2d.git $dav2dSrc
    if ($LASTEXITCODE -ne 0) { throw "Failed to clone dav2d" }
    & git -C $dav2dSrc checkout 3a55fdf
    if ($LASTEXITCODE -ne 0) { throw "Failed to checkout pinned dav2d 3a55fdf" }
}

function To-Unix([string]$p) {
    $p = $p -replace '\\', '/'
    if ($p -match '^([A-Za-z]):/(.*)$') { return "/$($matches[1].ToLower())/$($matches[2])" }
    return $p
}

$jSrc = Join-Path $BuildRoot "ss"
$jBld = Join-Path $BuildRoot "sb"
$jOut = Join-Path $BuildRoot "so"

try {
    foreach ($pair in @(@($jSrc, $ffSrc), @($jBld, $WorkDir), @($jOut, $OutDir))) {
        if (Test-Path -LiteralPath $pair[0]) { cmd /c rmdir "`"$($pair[0])`"" | Out-Null }
        cmd /c mklink /J "`"$($pair[0])`"" "`"$($pair[1])`"" | Out-Null
    }

    $clPathMap = "/experimental:deterministic /pathmap:`"$($env:USERPROFILE)=$BuildRoot\u`" /pathmap:`"$ffSrc=$BuildRoot\w`""

    # 2. Static zlib-ng 2.3.3 (/MT static CRT + runtime CPU detection)
    $zlibPrefix = Join-Path $jBld "prefix-zlib"
    $zlibLib    = Join-Path $zlibPrefix "lib\zlib.lib"
    if (-not (Test-Path $zlibLib)) {
        $zlibObj = Join-Path $jBld "obj-zlib"
        New-Item -ItemType Directory -Force -Path $zlibObj, $zlibPrefix | Out-Null
        $zlibBat = Join-Path $jBld "build_zlib.cmd"
        Set-Content -LiteralPath $zlibBat -Encoding ASCII -Value @"
@echo off
call "$vcvars" >nul
if errorlevel 1 exit /b 1
set "CL=$clPathMap"
"$vsCmake" -S "$jBld\deps\zlib-ng" -B "$zlibObj" -G Ninja -DCMAKE_MAKE_PROGRAM="$vsNinja" -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$zlibPrefix" -DCMAKE_MSVC_RUNTIME_LIBRARY=MultiThreaded -DCMAKE_C_FLAGS_RELEASE="/MT /O2 /Ob2 /GL /Gy /Gw /Oi /DNDEBUG" -DCMAKE_STATIC_LINKER_FLAGS="/Brepro" -DBUILD_SHARED_LIBS=OFF -DBUILD_TESTING=OFF -DZLIB_COMPAT=ON -DWITH_RUNTIME_CPU_DETECTION=ON -DWITH_OPTIM=ON -DWITH_GZFILEOP=OFF -DWITH_CRC32_CHORBA=OFF -DWITH_AVX512=OFF -DWITH_AVX512VNNI=OFF -DWITH_VPCLMULQDQ=OFF -DINSTALL_UTILS=OFF
if errorlevel 1 exit /b 1
"$vsCmake" --build "$zlibObj" -j $Jobs
if errorlevel 1 exit /b 1
"$vsCmake" --install "$zlibObj"
if errorlevel 1 exit /b 1
"@
        cmd /c "`"$zlibBat`""
        if ($LASTEXITCODE -ne 0) { throw "zlib-ng static build failed" }
        $zlibStatic = Join-Path $zlibPrefix "lib\zlibstatic.lib"
        if (Test-Path $zlibStatic) { Copy-Item -LiteralPath $zlibStatic -Destination $zlibLib -Force }
        $zconf = Join-Path $zlibPrefix "include\zconf.h"
        if (Test-Path $zconf) {
            $zc = Get-Content -LiteralPath $zconf -Raw
            if ($zc -match '#if 1\s*/\* HAVE_UNISTD_H') {
                $zc = $zc -replace '#if 1\s*/\* HAVE_UNISTD_H', '#if 0 /* HAVE_UNISTD_H'
                Set-Content -LiteralPath $zconf -Value $zc -Encoding ASCII
            } elseif ($zc -match '#ifdef HAVE_UNISTD_H') {
                $zc = $zc -replace '#ifdef HAVE_UNISTD_H', '#if defined(HAVE_UNISTD_H) && HAVE_UNISTD_H && !defined(_MSC_VER)'
                Set-Content -LiteralPath $zconf -Value $zc -Encoding ASCII
            }
        }
    }

    # 3. Static Deckard-patched dav1d (/MT + LTO)
    $dav1dPrefix = Join-Path $jBld "prefix-dav1d"
    $dav1dLib    = Join-Path $dav1dPrefix "lib\dav1d.lib"
    $dav1dPc     = Join-Path $dav1dPrefix "lib\pkgconfig\dav1d.pc"
    if (-not (Test-Path $dav1dLib) -or -not (Test-Path $dav1dPc)) {
        $dav1dPatchDir = Join-Path $jSrc "patches\dav1d"
        if (Test-Path $dav1dPatchDir) {
            $dav1dSrcTree = Join-Path $jBld "deps\dav1d"
            cmd /c "git -C `"$dav1dSrcTree`" checkout -- . && git -C `"$dav1dSrcTree`" clean -fd" | Out-Null
            foreach ($pf in (Get-ChildItem -LiteralPath $dav1dPatchDir -Filter "*.patch" | Sort-Object Name)) {
                Write-Host "Applying dav1d patch $($pf.Name)..."
                cmd /c "git -C `"$dav1dSrcTree`" apply `"$($pf.FullName)`""
                if ($LASTEXITCODE -ne 0) { throw "Failed to apply dav1d patch $($pf.Name)" }
            }
        }
        $dav1dObj = Join-Path $jBld "obj-dav1d"
        if (Test-Path $dav1dObj) { Remove-Item -LiteralPath $dav1dObj -Recurse -Force }
        $dav1dPrefixW = $dav1dPrefix -replace '\\', '/'
        $dav1dBat = Join-Path $jBld "build_dav1d.cmd"
        $ninjaDir = Split-Path -Parent $vsNinja
        Set-Content -LiteralPath $dav1dBat -Encoding ASCII -Value @"
@echo off
call "$vcvars" >nul
if errorlevel 1 exit /b 1
set "PATH=$ninjaDir;%PATH%"
set "CL=$clPathMap"
meson setup "$dav1dObj" "$jBld\deps\dav1d" --prefix="$dav1dPrefixW" --buildtype=release -Ddefault_library=static -Db_vscrt=mt -Db_lto=true -Dc_args="-Ob2 -Gy -Gw -Oi" -Dlogging=false -Denable_tools=false -Denable_tests=false -Denable_examples=false -Denable_docs=false
if errorlevel 1 exit /b 1
meson compile -C "$dav1dObj" -j $Jobs
if errorlevel 1 exit /b 1
meson install -C "$dav1dObj"
if errorlevel 1 exit /b 1
"@
        cmd /c "`"$dav1dBat`""
        if ($LASTEXITCODE -ne 0) { throw "dav1d static build failed" }
        $dav1dA = Join-Path $dav1dPrefix "lib\libdav1d.a"
        if ((Test-Path $dav1dA) -and -not (Test-Path $dav1dLib)) {
            Copy-Item -LiteralPath $dav1dA -Destination $dav1dLib -Force
        }
    }

    # 4. Static Deckard-patched dav2d (/MT + LTO)
    $dav2dPrefix = Join-Path $jBld "prefix-dav2d"
    $dav2dLib    = Join-Path $dav2dPrefix "lib\dav2d.lib"
    $dav2dPc     = Join-Path $dav2dPrefix "lib\pkgconfig\dav2d.pc"
    if (-not (Test-Path $dav2dLib) -or -not (Test-Path $dav2dPc)) {
        $dav2dPatchDir = Join-Path $jSrc "patches\dav2d"
        if (Test-Path $dav2dPatchDir) {
            $dav2dSrcTree = Join-Path $jBld "deps\dav2d"
            cmd /c "git -C `"$dav2dSrcTree`" checkout -- . && git -C `"$dav2dSrcTree`" clean -fd" | Out-Null
            foreach ($pf in (Get-ChildItem -LiteralPath $dav2dPatchDir -Filter "*.patch" | Sort-Object Name)) {
                Write-Host "Applying dav2d patch $($pf.Name)..."
                cmd /c "git -C `"$dav2dSrcTree`" apply `"$($pf.FullName)`""
                if ($LASTEXITCODE -ne 0) { throw "Failed to apply dav2d patch $($pf.Name)" }
            }
        }
        $dav2dObj = Join-Path $jBld "obj-dav2d"
        if (Test-Path $dav2dObj) { Remove-Item -LiteralPath $dav2dObj -Recurse -Force }
        $dav2dPrefixW = $dav2dPrefix -replace '\\', '/'
        $dav2dBat = Join-Path $jBld "build_dav2d.cmd"
        $ninjaDir = Split-Path -Parent $vsNinja
        Set-Content -LiteralPath $dav2dBat -Encoding ASCII -Value @"
@echo off
call "$vcvars" >nul
if errorlevel 1 exit /b 1
set "PATH=$ninjaDir;%PATH%"
set "CL=$clPathMap"
meson setup "$dav2dObj" "$jBld\deps\dav2d" --prefix="$dav2dPrefixW" --buildtype=release -Ddefault_library=static -Db_vscrt=mt -Db_lto=true -Dc_args="-Ob2 -Gy -Gw -Oi" -Dlogging=false -Denable_tools=false -Denable_tests=false -Denable_examples=false -Denable_docs=false
if errorlevel 1 exit /b 1
meson compile -C "$dav2dObj" -j $Jobs
if errorlevel 1 exit /b 1
meson install -C "$dav2dObj"
if errorlevel 1 exit /b 1
"@
        cmd /c "`"$dav2dBat`""
        if ($LASTEXITCODE -ne 0) { throw "dav2d static build failed" }
        $dav2dA = Join-Path $dav2dPrefix "lib\libdav2d.a"
        if ((Test-Path $dav2dA) -and -not (Test-Path $dav2dLib)) {
            Copy-Item -LiteralPath $dav2dA -Destination $dav2dLib -Force
        }
    }

    # Combined neutral-path pkgconfig dir
    $pcDir = Join-Path $jBld "pkgconfig"
    New-Item -ItemType Directory -Force -Path $pcDir | Out-Null
    Copy-Item -LiteralPath $dav1dPc -Destination (Join-Path $pcDir "dav1d.pc") -Force
    Copy-Item -LiteralPath $dav2dPc -Destination (Join-Path $pcDir "dav2d.pc") -Force

    # 5. Configure & build static LGPL-2.1+ Deckard FFmpeg (/MT + LTO + delayload mfplat.dll)
    $ffObj    = Join-Path $jBld "obj-ffmpeg"
    $uObj     = To-Unix $ffObj
    $uSrc     = To-Unix $jSrc
    $wSrc     = $jSrc -replace '\\', '/'
    $wOut     = $jOut -replace '\\', '/'
    $wZlibInc = (Join-Path $zlibPrefix "include") -replace '\\', '/'
    $wZlibLib = (Join-Path $zlibPrefix "lib") -replace '\\', '/'
    $wPcDir   = $pcDir -replace '\\', '/'
    $uMsvcHost = To-Unix $msvcHostBin

    $extraCFlags   = "-I$wZlibInc -MT -O2 -Ob2 -Gy -Gw -Oi"
    $extraCxxFlags = "-I$wZlibInc -MT -O2 -Ob2 -Gy -Gw -Oi"
    # Note: leading '/' with ':' (/OPT:REF, /DELAYLOAD:...) bypasses BOTH FFmpeg's -O*/-D* filter AND Git Bash MSYS2 path conversion;
    # '-Brepro' uses leading '-' so MSYS2 never rewrites it to C:\Program Files\Git\Brepro.
    $extraLdFlags  = "-LIBPATH:$wZlibLib /OPT:REF /OPT:ICF -Brepro /PDBALTPATH:none /DELAYLOAD:mfplat.dll"

    $cfgArgs = @(
        "--toolchain=msvc",
        "--arch=x86_64",
        "--target-os=win64",
        "--prefix=$wOut",
        "--extra-version=$ExtraVersion",
        "--pkg-config-flags=--static",
        "--enable-static",
        "--disable-shared",
        "--disable-gpl",
        "--disable-nonfree",
        "--disable-version3",
        "--disable-debug",
        "--disable-doc",
        "--disable-indevs",
        "--disable-outdevs",
        "--enable-indev=lavfi",
        "--disable-ffplay",
        "--disable-autodetect",
        "--enable-ffmpeg",
        "--enable-ffprobe",
        "--enable-w32threads",
        "--enable-zlib",
        "--enable-libdav1d",
        "--enable-libdav2d",
        "--enable-d3d11va",
        "--enable-d3d12va",
        "--enable-dxva2",
        "--enable-mediafoundation",
        "--enable-schannel",
        "--enable-lto",
        "--disable-encoder=aac",
        "--extra-cflags=`"$extraCFlags`"",
        "--extra-cxxflags=`"$extraCxxFlags`"",
        "--extra-ldflags=`"$extraLdFlags`"",
        "--extra-libs=delayimp.lib"
    )
    $cfgJoin = $cfgArgs -join " \`n    "

    $shPath = Join-Path $jBld "run_static_build.sh"
    $shText = @"
#!/usr/bin/env bash
set -euo pipefail
export PATH="${uMsvcHost}:`$PATH"
export PKG_CONFIG_PATH="${wPcDir}"
rm -rf "${uObj}"
mkdir -p "${uObj}"
cd "${uObj}"
"${uSrc}/configure" \
    ${cfgJoin} || { tail -n 60 ffbuild/config.log 2>/dev/null || true; exit 1; }
sed -i "s|${uSrc}|${wSrc}|g" Makefile ffbuild/config.mak
make -j ${Jobs} CCDEP= CXXDEP= ASDEP= HOSTCCDEP= ffmpeg.exe ffprobe.exe
mkdir -p "${wOut}/bin"
cp -f ffmpeg.exe "${wOut}/bin/ffmpeg.exe"
cp -f ffprobe.exe "${wOut}/bin/ffprobe.exe"
"@
    [IO.File]::WriteAllText($shPath, ($shText -replace "`r`n", "`n"), (New-Object System.Text.UTF8Encoding($false)))

    $wrapBat = Join-Path $jBld "run_static_build.cmd"
    $uShPath = To-Unix $shPath
    Set-Content -LiteralPath $wrapBat -Encoding ASCII -Value @"
@echo off
call "$vcvars" >nul
if errorlevel 1 exit /b 1
set "CL=$clPathMap"
"$gitBash" --login -c "bash '$uShPath'"
if errorlevel 1 exit /b 1
"@
    cmd /c "`"$wrapBat`""
    if ($LASTEXITCODE -ne 0) { throw "deckard-ffmpeg static Win64 build failed" }

    # 6. Verification Gates: dumpbin /dependents OS-DLL-only + LEG-004 + SEC-072 + smoke
    $allowedOsDlls = @(
        "KERNEL32.DLL", "USER32.DLL", "ADVAPI32.DLL", "WS2_32.DLL", "BCRYPT.DLL",
        "CRYPT32.DLL", "SECUR32.DLL", "NCRYPT.DLL", "OLE32.DLL", "OLEAUT32.DLL",
        "SHELL32.DLL", "SHLWAPI.DLL", "GDI32.DLL", "WINMM.DLL", "AVICAP32.DLL",
        "PSAPI.DLL", "IPHLPAPI.DLL", "RPCRT4.DLL", "COMBASE.DLL", "STG.DLL",
        "MFPLAT.DLL", "MFUUID.DLL", "MFREADWRITE.DLL", "PROPSYS.DLL", "DXVA2.DLL",
        "D3D11.DLL", "D3D12.DLL", "DXGI.DLL", "CFGMR32.DLL", "CFGMGR32.DLL",
        "SETUPAPI.DLL", "VERSION.DLL", "WINHTTP.DLL", "DNSAPI.DLL"
    )
    Write-Host "=== Verifying Win64 zero-external-DLL static linkage ==="
    foreach ($exeName in @("ffmpeg.exe", "ffprobe.exe")) {
        $exePath = Join-Path $OutDir "bin\$exeName"
        if (-not (Test-Path $exePath)) { throw "Missing built binary: $exePath" }
        $depOut = & $dumpbin /nologo /dependents $exePath
        $inImports = $false
        $inDelay = $false
        $imports = @()
        $delayImports = @()
        foreach ($line in $depOut) {
            if ($line -match 'Image has the following dependencies:') { $inImports = $true; $inDelay = $false; continue }
            if ($line -match 'Image has the following delay load dependencies:') { $inDelay = $true; $inImports = $false; continue }
            if ($line -match 'Summary') { $inImports = $false; $inDelay = $false; continue }
            if (($inImports -or $inDelay) -and ($line -match '^\s+([A-Za-z0-9._-]+\.dll)\s*$')) {
                $dll = $matches[1].ToUpperInvariant()
                if ($inImports) { $imports += $dll } else { $delayImports += $dll }
            }
        }
        Write-Host "  $exeName imports: $($imports -join ', ')"
        if ($delayImports.Count -gt 0) { Write-Host "  $exeName delay-loads: $($delayImports -join ', ')" }
        foreach ($dll in ($imports + $delayImports)) {
            $isApiSet = $dll -like "API-MS-WIN-*" -or $dll -like "EXT-MS-WIN-*"
            if (-not $isApiSet -and ($allowedOsDlls -notcontains $dll)) {
                throw "Disallowed non-OS DLL dependency in ${exeName}: $dll"
            }
            if ($dll -match 'VCRUNTIME|MSVCP|UCRTBASE|AVCODEC|AVFORMAT|AVUTIL|SWSCALE|SWRESAMPLE|AVFILTER|DAV1D|DAV2D|ZLIB') {
                throw "Forbidden runtime/third-party DLL dependency in ${exeName}: $dll"
            }
        }
        if ($imports -contains "MFPLAT.DLL") {
            throw "MFPLAT.DLL must be delay-loaded, not a hard import, in $exeName"
        }

        # SEC-072 zero C:\Users\ path leak check
        $bytes = [IO.File]::ReadAllBytes($exePath)
        $ascii = [Text.Encoding]::ASCII.GetString($bytes)
        if ($ascii -match '(?i)[A-Z]:\\Users\\') {
            throw "SEC-072 violation: C:\Users\ path leak detected in $exeName!"
        }
        Write-Host "  PASS: $exeName has ZERO external/CRT DLLs, 0 C:\Users\ leaks"
    }

    $ffExe = Join-Path $OutDir "bin\ffmpeg.exe"
    $fpExe = Join-Path $OutDir "bin\ffprobe.exe"
    & $ffExe -version
    & $fpExe -version
    $decs = (& $ffExe -v error -decoders) -join "`n"
    $encs = (& $ffExe -v error -encoders) -join "`n"
    $flts = (& $ffExe -v error -filters) -join "`n"
    $bsfs = (& $ffExe -v error -bsfs) -join "`n"
    if ($decs -notmatch 'libdav1d' -or $decs -notmatch 'libdav2d') { throw "Missing libdav1d or libdav2d decoder" }
    if ($encs -notmatch 'aac_mf') { throw "Missing MediaFoundation aac_mf encoder" }
    if ($encs -match '(?m)^\s*A\S{5}\s+aac\s') { throw "LEG-004 violation: software 'aac' encoder must be disabled!" }
    if ($flts -notmatch 'gblur' -or $flts -notmatch 'nlmeans') { throw "Missing gblur or nlmeans filter" }
    if ($bsfs -notmatch 'dovi_split') { throw "Missing dovi_split BSF" }

    # Real encode + filter + decode functional smoke test
    $tmpMov = Join-Path $WorkDir "smoke.mov"
    & $ffExe -y -v error -f lavfi -i "testsrc2=size=320x180:rate=30:duration=0.5" -vf "gblur=sigma=3,scale=160:90:flags=lanczos" -c:v prores_ks -profile:v 2 $tmpMov
    if ($LASTEXITCODE -ne 0) { throw "ProRes + gblur smoke encode failed" }
    & $ffExe -v error -i $tmpMov -f null -
    if ($LASTEXITCODE -ne 0) { throw "ProRes smoke decode failed" }
    Remove-Item -Force -ErrorAction SilentlyContinue $tmpMov
    Write-Host "  PASS: Functional smoke + LEG-004 checks succeeded"

    # 7. Bundle licenses & verbatim THIRD_PARTY_NOTICES.txt (LGPL-2.1+ § 4 + Legal §10.38)
    Copy-Item -LiteralPath (Join-Path $ffSrc "COPYING.LGPLv2.1") -Destination (Join-Path $OutDir "COPYING.LGPLv2.1") -Force
    Copy-Item -LiteralPath (Join-Path $ffSrc "LICENSE.DECKARD")  -Destination (Join-Path $OutDir "LICENSE.DECKARD")  -Force

    $dav1dNotice = Get-Content -LiteralPath (Join-Path $dav1dSrc "COPYING") -Raw
    $dav2dNotice = Get-Content -LiteralPath (Join-Path $dav2dSrc "COPYING") -Raw
    $zlibNotice  = Get-Content -LiteralPath (Join-Path $zlibSrc "LICENSE.md") -Raw
    $notices = @"
================================================================================
DECKARD FFMPEG — THIRD-PARTY LICENSES & TRADEMARK NOTICES
================================================================================

FFmpeg Trademark Non-Affiliation Notice:
FFmpeg is a trademark of Fabrice Bellard, originator of the FFmpeg project.
Deckard FFmpeg is an independent LGPL-2.1+ fork maintained by Tim Soret and is
not affiliated with or endorsed by the FFmpeg project or Fabrice Bellard.

This static Windows x64 binary distribution statically links all FFmpeg
libraries (LGPL-2.1+), third-party libraries (BSD-2-Clause, Zlib), and the
Windows C runtime (/MT), depending only on built-in Windows OS DLLs. Full
matching source code and build scripts are available at
https://github.com/timsoret/deckard-ffmpeg.

--------------------------------------------------------------------------------
1. VideoLAN dav1d (commit 12da134) — BSD-2-Clause License
--------------------------------------------------------------------------------
$dav1dNotice
--------------------------------------------------------------------------------
2. VideoLAN dav2d (commit 3a55fdf) — BSD-2-Clause License
--------------------------------------------------------------------------------
$dav2dNotice
--------------------------------------------------------------------------------
3. zlib-ng (v2.3.3) — Zlib License
--------------------------------------------------------------------------------
$zlibNotice
"@
    [IO.File]::WriteAllText((Join-Path $OutDir "THIRD_PARTY_NOTICES.txt"), ($notices -replace "`r`n", "`n"), (New-Object System.Text.UTF8Encoding($false)))

    Get-Item (Join-Path $OutDir "bin\ffmpeg.exe"), (Join-Path $OutDir "bin\ffprobe.exe"), (Join-Path $OutDir "THIRD_PARTY_NOTICES.txt") |
        Select-Object Name, @{N='SizeMB';E={[math]::Round($_.Length/1MB,2)}} | Format-Table -AutoSize
} finally {
    foreach ($j in @($jSrc, $jBld, $jOut)) {
        if (Test-Path -LiteralPath $j) { cmd /c rmdir "`"$j`"" | Out-Null }
    }
}
