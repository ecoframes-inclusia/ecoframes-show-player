# SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
# SPDX-License-Identifier: MIT

<#
.SYNOPSIS
  Build the patched mpv 0.40.0 that opens 16 channels in WASAPI exclusive mode (P11r, ADR-0020;
  app-player/tools/mpv16/README.md).
.DESCRIPTION
  Downloads (curl.exe, each checked against its SHA256 below) the MSYS2 base, FFmpeg 7.1.1's release
  tarball, mpv 0.40.0's tag tarball and libopus 1.5.2's release tarball into <Work>\dl; unpacks MSYS2 into <Work>\..\msys64 and
  installs the UCRT64 build packages from the MSYS2 mirror; then, holding a build token
  (tools\lock.ps1), runs build.sh in MSYS2: FFmpeg (shared, dav1d), mpv with the patches of this
  folder (16 channels, the PCM tap), libopus for the encoder service, and the finished folder <Out>
  with every DLL, PROVENANCE.txt and SHA256SUMS.txt.
  Nothing is installed outside <Work>, <Work>\..\msys64 and <Out>.
    .\app-player\tools\mpv16\build.ps1
    .\app-player\tools\mpv16\build.ps1 -Work C:\tools\cache\mpv16 -Out C:\tools\player\mpv-0.40.0-p16
#>
param(
    [string]$Work = 'C:\tools\cache\mpv16',
    [string]$Out = '',
    [int]$Jobs = 6
)
$ErrorActionPreference = 'Stop'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
. (Join-Path $repo 'tools\lock.ps1')
if (-not $Out) {
    $root = if ($env:AURACAST_BUILD_ROOT) { $env:AURACAST_BUILD_ROOT } else { Join-Path $Work 'out' }
    $Out = Join-Path $root 'mpv-0.40.0-p16'
}

$msysDate = '20260927'
$downloads = @(
    @{ File = "msys2-base-x86_64-$msysDate.sfx.exe"; Url = "https://repo.msys2.org/distrib/x86_64/msys2-base-x86_64-$msysDate.sfx.exe"; Sha = 'AD336CCCFDA47758B5E15CDA993FBBA421115CB0B126697DAEF1EE4DFE37209F' },
    @{ File = 'ffmpeg-7.1.1.tar.xz'; Url = 'https://ffmpeg.org/releases/ffmpeg-7.1.1.tar.xz'; Sha = '733984395E0DBBE5C046ABDA2DC49A5544E7E0E1E2366BBA849222AE9E3A03B1' },
    @{ File = 'mpv-0.40.0.tar.gz'; Url = 'https://github.com/mpv-player/mpv/archive/refs/tags/v0.40.0.tar.gz'; Sha = '10A0F4654F62140A6DD4D380DCF0BBDBDCF6E697556863DC499C296182F081A3' },
    # P11v: libopus for the laptop encoder service (ADR-0023), shipped in the same folder.
    @{ File = 'opus-1.5.2.tar.gz'; Url = 'https://downloads.xiph.org/releases/opus/opus-1.5.2.tar.gz'; Sha = '65C1D2F78B9F2FB20082C38CBE47C951AD5839345876E46941612EE87F9A7CE1' }
)
$packages = @(
    'make', 'diffutils', 'patch', 'tar', 'xz',
    'mingw-w64-ucrt-x86_64-gcc', 'mingw-w64-ucrt-x86_64-pkgconf', 'mingw-w64-ucrt-x86_64-meson',
    'mingw-w64-ucrt-x86_64-ninja', 'mingw-w64-ucrt-x86_64-nasm', 'mingw-w64-ucrt-x86_64-dav1d',
    'mingw-w64-ucrt-x86_64-zlib', 'mingw-w64-ucrt-x86_64-bzip2', 'mingw-w64-ucrt-x86_64-ffnvcodec-headers',
    'mingw-w64-ucrt-x86_64-vulkan-headers', 'mingw-w64-ucrt-x86_64-vulkan-loader',
    'mingw-w64-ucrt-x86_64-libplacebo', 'mingw-w64-ucrt-x86_64-shaderc', 'mingw-w64-ucrt-x86_64-spirv-cross',
    'mingw-w64-ucrt-x86_64-libass', 'mingw-w64-ucrt-x86_64-luajit', 'mingw-w64-ucrt-x86_64-mujs',
    'mingw-w64-ucrt-x86_64-lcms2', 'mingw-w64-ucrt-x86_64-libjpeg-turbo', 'mingw-w64-ucrt-x86_64-uchardet',
    'mingw-w64-ucrt-x86_64-zimg', 'mingw-w64-ucrt-x86_64-rubberband', 'mingw-w64-ucrt-x86_64-libarchive'
)

function ConvertTo-MsysPath([string]$p) {
    $f = [IO.Path]::GetFullPath($p)
    return '/' + $f.Substring(0, 1).ToLower() + ($f.Substring(2) -replace '\\', '/')
}

$dl = Join-Path $Work 'dl'
New-Item -ItemType Directory -Force $dl | Out-Null
foreach ($d in $downloads) {
    $f = Join-Path $dl $d.File
    if (-not (Test-Path $f)) {
        Write-Host "download $($d.Url)"
        & curl.exe -s -S -L -o $f $d.Url
        if ($LASTEXITCODE) { throw "download failed: $($d.Url)" }
    }
    $h = (Get-FileHash $f -Algorithm SHA256).Hash
    if ($h -ne $d.Sha) { throw "$($d.File): SHA256 $h, expected $($d.Sha)" }
}

$msysRoot = Join-Path (Split-Path -Parent $Work) 'msys64'
$bash = Join-Path $msysRoot 'usr\bin\bash.exe'
if (-not (Test-Path $bash)) {
    Write-Host "unpack MSYS2 into $msysRoot"
    & (Join-Path $dl "msys2-base-x86_64-$msysDate.sfx.exe") -y "-o$(Split-Path -Parent $msysRoot)" | Out-Null
}
$env:MSYSTEM = 'UCRT64'
$env:CHERE_INVOKING = '1'
$env:MSYS2_PATH_TYPE = 'minimal'
$log = ConvertTo-MsysPath (Join-Path $Work 'pacman.log')
# First start (keyring), the system update twice (pacman updates itself first), the build packages.
& $bash -lc "true; pacman -Syuu --noconfirm --noprogressbar > $log 2>&1; pacman -Syuu --noconfirm --noprogressbar >> $log 2>&1; pacman -S --needed --noconfirm --noprogressbar $($packages -join ' ') >> $log 2>&1; echo pacman rc=`$?"

$token = Enter-AuracastBuildToken -Command 'app-player/tools/mpv16/build.ps1' -Worktree $repo
try {
    $env:WORK = ConvertTo-MsysPath $Work
    $env:OUT = ConvertTo-MsysPath $Out
    $env:JOBS = "$Jobs"
    $script = ConvertTo-MsysPath (Join-Path $PSScriptRoot 'build.sh')
    $buildLog = ConvertTo-MsysPath (Join-Path $Work 'build.log')
    $result = & $bash -lc "bash '$script' > '$buildLog' 2>&1; echo build rc=`$?; tail -3 '$buildLog'"
    $result | Out-Host
} finally {
    Exit-AuracastBuildToken $token
}
# A failed build leaves the previous folder in place: its SHA256SUMS.txt proves nothing (P11v).
if (-not ($result -match '^build rc=0$') -or -not (Test-Path (Join-Path $Out 'SHA256SUMS.txt'))) { Write-Host "FAILED: see $Work\build.log"; exit 1 }
Write-Host "patched mpv: $Out"
exit 0
