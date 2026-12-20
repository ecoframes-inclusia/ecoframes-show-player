# SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
# SPDX-License-Identifier: MIT

<#
.SYNOPSIS
  The Show Player's festival build (P7, the design notes of the player "Festival build"): a portable Windows
  package that runs on the show laptop without Flutter, Visual Studio or this repository.
.DESCRIPTION
  Builds the Windows release (flutter build windows, with a build token; -NoBuild uses the build
  that is there), then makes in C:\tools\builds\player-app-windows-<version>-<short sha>\:
    EcoFrames-Show-Player-<version>\            the package folder
      Start Show Player.cmd                     the launcher (a show file dropped on it opens)
      EcoFrames Laptop Check.cmd                Prepare this laptop alone (0.49.0)
      EcoFrames Training.cmd                    training mode on a pretend Inclusia (0.49.0, item 14b; Python 3)
      Add to Start menu.cmd                     the Start-menu shortcuts, for this user (0.49.0)
      README.txt                                Greek and English
      operator-guide.pdf                        app-player\docs\operator-guide.pdf
      app\                                      the release build (the skins are in app\data\flutter_assets\assets\skins)
      app\mpv\                                  a copy of the pinned mpv 0.40.0 (C:\tools\mpv-0.40.0, left as it is)
      app\mpv16\                                0.46.1 (P12r): a copy of the patched 16-channel mpv 0.40.0
                                                (-Mpv16Dir, app-player\tools\mpv16); the app starts it for a show
                                                on a card of more than 8 channels
      app\inclusia_encoder.exe, app\libopus-0.dll
                                                the laptop encoder service (P11v, ADR-0023 plan B: dart
                                                compile exe; libopus from the patched mpv's folder)
      app\msvcp140.dll, app\vcruntime140.dll, app\vcruntime140_1.dll
                                                P22: the Visual C++ runtime the app and its plugins import,
                                                app-local (a fresh Windows 10/11 has none), copied unchanged
                                                from Visual Studio's VC\Redist\MSVC\<version>\x64\
                                                Microsoft.VC14x.CRT (-VcCrtDir; the newest found); exactly the
                                                files the PE imports name (pe_imports.ps1)
      licences\vc-runtime\README.txt            where they came from, their versions and SHA-256
      licences\mpv\                             mpv's LICENSE.GPL, LICENSE.LGPL, Copyright, SOURCE-OFFER.txt
      licences\mpv16\                           GPLv3, mpv's and FFmpeg's licence files, the patches,
                                                PROVENANCE.txt, SOURCE-OFFER.txt, libraries\<MSYS2 package>
                                                (the licence files from -Msys2Dir)
      licences\libopus\COPYING                  libopus' BSD licence
      licences\NotoSans-OFL.txt, licences\flutter-and-packages.txt
      SHA256SUMS                                every file above (sha256sum format)
    EcoFrames-Show-Player-<version>-windows.zip (+ .sha256)   the same folder zipped
    EcoFrames-Show-Player-<version>-setup.exe (+ .sha256)     P22: the installer of the same checked folder
                                                (app-player\packaging\installer\show-player.iss, Inno Setup 6;
                                                not signed). No ISCC.exe on the PC: it says so and makes the
                                                zip only (-NoSetup: never)
    handoff.txt                                 commit, branch, build, mpv, the checks below
  Then it checks the package: the files that must be there, every program's and library's PE imports (each
  one in its own folder, a Windows API set or a DLL of Windows; pe_imports.ps1), SHA256SUMS against the files, and the
  zip unpacked into a temporary folder, its SHA256SUMS again, and its exe started once with --smoke:
  it must exit 0 and report the mpv next to it (app\mpv) as mpv v0.40.0, and once more with a
  16-channel show: app\mpv16, mpv v0.40.0. The folder is written as
  <name>.partial and renamed when every check passed; an existing hand-off is never overwritten.
  Never commit the package (it is about 200 MB).
.EXAMPLE
  .\app-player\tools\package.ps1
  .\app-player\tools\package.ps1 -NoBuild
  .\app-player\tools\package.ps1 -OutRoot C:\temp\pkg -AllowDirty     # a try of the script itself
#>
param(
    # Use the release build as it is (app-player\build\windows\x64\runner\Release).
    [switch]$NoBuild,
    # Allow modified tracked files (the folder name then ends in -dirty; never for the festival).
    [switch]$AllowDirty,
    [string]$OutRoot = $(if ($env:AURACAST_HANDOFF_DIR) { $env:AURACAST_HANDOFF_DIR } else { 'C:\tools\builds' }),
    # The pinned mpv to copy (read only).
    [string]$MpvDir = 'C:\tools\mpv-0.40.0',
    # P11v: the patched mpv's folder (app-player\tools\mpv16\build.ps1): libopus for the encoder service.
    # 0.46.1 (P12r): it is also packaged as app\mpv16.
    [string]$Mpv16Dir = $(if ($env:AURACAST_BUILD_ROOT) { Join-Path $env:AURACAST_BUILD_ROOT 'mpv-0.40.0-p16' } else { '' }),
    # 0.46.1 (P12r): the MSYS2 the patched mpv was built in (its ucrt64\share\licenses: the libraries' licence files).
    [string]$Msys2Dir = $(@('C:\msys64', 'D:\msys64') | Where-Object { Test-Path (Join-Path $_ 'ucrt64\share\licenses') } | Select-Object -First 1),
    # P22: the Visual C++ runtime to ship next to the app: a VC\Redist\MSVC\<version>\x64\Microsoft.VC14x.CRT folder
    # (empty: the newest of the Visual Studios on this PC).
    [string]$VcCrtDir = '',
    # P22: Inno Setup 6's compiler (empty: its usual folders). None found: the zip only, said so.
    [string]$Iscc = '',
    # P22: no setup.exe (the zip only).
    [switch]$NoSetup,
    # 0.56.0: the laptop voice for spoken subtitles (app-player\tools\tts_worker\build.ps1: inclusia_tts.exe with
    # sherpa-onnx-c-api.dll and onnxruntime.dll), the Supertonic 3 int8 model folder, sherpa-onnx's licence (its wheel's)
    # and the weights' licence (Open RAIL-M); packaged as app\data\tts (about 160 MB). -NoTts: without it (Settings then
    # say the laptop voice is not installed).
    [string]$TtsDir = $(if ($env:AURACAST_BUILD_ROOT) { Join-Path $env:AURACAST_BUILD_ROOT 'tts_worker' } else { 'C:\tools\tts_worker' }),
    [string]$TtsModel = 'C:\tools\tts\sherpa-supertonic3-int8',
    [string]$TtsSherpaLicence = 'C:\tools\tts\sherpa_onnx-2.0.1.dist-info\licenses\LICENSE',
    [string]$TtsWeightsLicence = 'C:\tools\tts\LICENSE-supertonic-3-weights.txt',
    [switch]$NoTts
)
$ErrorActionPreference = 'Stop'
$app = Split-Path -Parent $PSScriptRoot
$repo = Split-Path -Parent $app
. (Join-Path $repo 'tools\lock.ps1')
. (Join-Path $PSScriptRoot 'pe_imports.ps1')
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

function Invoke-Native([scriptblock]$Body) {
    # Native tools write progress to stderr; that must not abort this script.
    $ErrorActionPreference = 'Continue'
    & $Body
}
function Fail([string]$Why) {
    Write-Host "package: FAILED: $Why" -ForegroundColor Red
    exit 1
}
$utf8Bom = New-Object System.Text.UTF8Encoding $true
$utf8 = New-Object System.Text.UTF8Encoding $false

# ---- what is packaged: the commit and the version -------------------------------------------------
$dirty = @(Invoke-Native { git -C $repo -c core.safecrlf=false diff --name-only HEAD } | Where-Object { $_ })
if ($dirty.Count -and -not $AllowDirty) {
    Write-Host 'package: tracked files are modified; a package must name one commit. Commit first:' -ForegroundColor Red
    $dirty | ForEach-Object { Write-Host "  $_" -ForegroundColor Red }
    exit 2
}
$sha = (Invoke-Native { git -C $repo rev-parse HEAD }) | Select-Object -First 1
$short = (Invoke-Native { git -C $repo rev-parse --short HEAD }) | Select-Object -First 1
$branch = (Invoke-Native { git -C $repo symbolic-ref --short -q HEAD }) | Select-Object -First 1
$pubspec = Get-Content (Join-Path $app 'pubspec.yaml')
$verLine = $pubspec | Where-Object { $_ -match '^version:\s*(\d+\.\d+\.\d+)' } | Select-Object -First 1
if (-not $verLine) { Fail 'no version in app-player\pubspec.yaml' }
$version = [regex]::Match($verLine, '\d+\.\d+\.\d+').Value
$suffix = if ($dirty.Count) { '-dirty' } else { '' }
$name = "player-app-windows-$version-$short$suffix"
$pkgName = "EcoFrames-Show-Player-$version"
$final = Join-Path $OutRoot $name
$partial = "$final.partial"
if (Test-Path $final) { Fail "$final exists already (a hand-off is never overwritten)" }
Write-Host "package: $name (branch $branch, commit $sha)"

# ---- the pinned mpv ----------------------------------------------------------------------------------
$mpvCom = Join-Path $MpvDir 'mpv.com'
if (-not (Test-Path (Join-Path $MpvDir 'mpv.exe')) -or -not (Test-Path $mpvCom)) { Fail "no mpv in $MpvDir (tools/mpv/README.md)" }
# (mpv prints UTF-8: read it as UTF-8, not in the console's code page)
$oldOut = [Console]::OutputEncoding
try {
    [Console]::OutputEncoding = $utf8
    $mpvVersion = @(Invoke-Native { & $mpvCom --no-config --version } | ForEach-Object { "$_".TrimEnd() } | Where-Object { $_ })
} finally {
    [Console]::OutputEncoding = $oldOut
}
if (-not $mpvVersion.Count -or -not $mpvVersion[0].StartsWith('mpv v0.40.0 ')) {
    Fail "$MpvDir is not mpv 0.40.0 (it says: $($mpvVersion | Select-Object -First 1))"
}

# ---- 0.46.1 (P12r): the patched 16-channel mpv (our kit test of 2026-10-25: the stock one cannot open the card)
if (-not $Mpv16Dir -or -not (Test-Path (Join-Path $Mpv16Dir 'mpv.exe')) -or -not (Test-Path (Join-Path $Mpv16Dir 'mpv.com'))) {
    Fail "no patched mpv in '$Mpv16Dir' (app-player\tools\mpv16\build.ps1; -Mpv16Dir)"
}
$prov = Join-Path $Mpv16Dir 'PROVENANCE.txt'
$provFirst = if (Test-Path $prov) { (Get-Content $prov -TotalCount 1) } else { '' }
if (-not "$provFirst".StartsWith('mpv 0.40.0 patched for 16-channel WASAPI exclusive')) { Fail "$Mpv16Dir has no PROVENANCE.txt of the patched build" }
foreach ($f in 'SHA256SUMS.txt', '0001-ao_wasapi-exclusive-mode-more-than-8-channels.patch', '0002-ao-pcm-tap-shared-memory-copy-of-device-samples.patch') {
    if (-not (Test-Path (Join-Path $Mpv16Dir $f))) { Fail "no $f in $Mpv16Dir" }
}
# its own SHA256SUMS.txt (sha256sum -b format) against its files
foreach ($line in [IO.File]::ReadAllLines((Join-Path $Mpv16Dir 'SHA256SUMS.txt'))) {
    if ($line -notmatch '^([0-9a-fA-F]{64}) \*?(.+)$') { continue }
    $f = Join-Path $Mpv16Dir $Matches[2]
    if (-not (Test-Path $f) -or (Get-FileHash -Algorithm SHA256 $f).Hash -ne $Matches[1].ToUpperInvariant()) { Fail "$Mpv16Dir\$($Matches[2]) does not match its SHA256SUMS.txt" }
}
$oldOut = [Console]::OutputEncoding
try {
    [Console]::OutputEncoding = $utf8
    $mpv16Version = @(Invoke-Native { & (Join-Path $Mpv16Dir 'mpv.com') --no-config --version } | ForEach-Object { "$_".TrimEnd() } | Where-Object { $_ })
} finally {
    [Console]::OutputEncoding = $oldOut
}
if (-not $mpv16Version.Count -or -not $mpv16Version[0].StartsWith('mpv v0.40.0 ')) {
    Fail "$Mpv16Dir is not mpv 0.40.0 (it says: $($mpv16Version | Select-Object -First 1))"
}
$msysLic = if ($Msys2Dir) { Join-Path $Msys2Dir 'ucrt64\share\licenses' } else { '' }
if (-not $msysLic -or -not (Test-Path $msysLic)) { Fail "no MSYS2 licence folder (ucrt64\share\licenses) in '$Msys2Dir' (-Msys2Dir)" }
# The MSYS2 packages whose DLLs are in the patched mpv's folder and that install a licence file (the others are named in
# packaging\mpv16\SOURCE-OFFER.txt).
$msysPkgs = @('brotli', 'bzip2', 'dav1d', 'expat', 'fontconfig', 'freetype', 'fribidi', 'gcc', 'libgcc', 'libstdc++', 'gettext-runtime',
    'glib2', 'graphite2', 'harfbuzz', 'lcms2', 'libarchive', 'libb2', 'libdovi', 'libiconv', 'libjpeg-turbo', 'libplacebo', 'libpng',
    'libsamplerate', 'libunibreak', 'libwinpthread', 'winpthreads', 'mujs', 'pcre2', 'rubberband', 'shaderc', 'spirv-cross', 'uchardet',
    'xz', 'zlib', 'zstd')
$msysGone = @($msysPkgs | Where-Object { -not (Test-Path (Join-Path $msysLic $_)) })
if ($msysGone.Count) { Fail "no licence folder in $msysLic for: $($msysGone -join ', ')" }

# ---- P22: the Visual C++ runtime (app-local) and Inno Setup ----------------------------------------------------
if (-not $VcCrtDir) {
    # Visual Studio's redistributable folders: ...\VC\Redist\MSVC\<version>\x64\Microsoft.VC14x.CRT; the newest version
    $vcFound = @(foreach ($vs in "$env:ProgramFiles\Microsoft Visual Studio", "${env:ProgramFiles(x86)}\Microsoft Visual Studio") {
            Get-Item -Path "$vs\*\*\VC\Redist\MSVC\*\x64\Microsoft.VC14*.CRT" -ErrorAction SilentlyContinue
        })
    $VcCrtDir = $vcFound | Where-Object { $_.Parent.Parent.Name -match '^\d+(\.\d+)+$' } | Sort-Object { [version]$_.Parent.Parent.Name } |
        Select-Object -Last 1 | ForEach-Object { $_.FullName }
}
if (-not $VcCrtDir -or -not (Test-Path (Join-Path $VcCrtDir 'vcruntime140.dll'))) {
    Fail "no Visual C++ runtime folder (VC\Redist\MSVC\<version>\x64\Microsoft.VC14x.CRT of a Visual Studio; -VcCrtDir)"
}
$vcInfo = (Get-Item (Join-Path $VcCrtDir 'vcruntime140.dll')).VersionInfo
$vcVersion = "$($vcInfo.FileMajorPart).$($vcInfo.FileMinorPart).$($vcInfo.FileBuildPart).$($vcInfo.FilePrivatePart)"
if (-not $NoSetup -and -not $Iscc) {
    $Iscc = @("${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe", "$env:ProgramFiles\Inno Setup 6\ISCC.exe",
        "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
}
if (-not $NoSetup -and (-not $Iscc -or -not (Test-Path $Iscc))) {
    Write-Host "package: no Inno Setup 6 (ISCC.exe) on this PC: the zip only, no setup.exe (install Inno Setup 6, or -Iscc <path>)" -ForegroundColor Yellow
    $Iscc = ''
}

# ---- the release build ---------------------------------------------------------------------------------
$flutter = if ($env:FLUTTER) { $env:FLUTTER } else { 'C:\tools\flutter\bin\flutter.bat' }
$release = Join-Path $app 'build\windows\x64\runner\Release'
$flutterVersion = ''
if (Test-Path $flutter) {
    $flutterVersion = (Invoke-Native { & $flutter --version --machine } | Out-String)
    try { $flutterVersion = ($flutterVersion | ConvertFrom-Json).frameworkVersion } catch { $flutterVersion = '' }
}
if (-not $NoBuild) {
    if (-not (Test-Path $flutter)) { Fail "Flutter not found at $flutter" }
    $id = if ($env:AURACAST_ROLE) { $env:AURACAST_ROLE } else { 'player' }
    if (-not $env:PUB_CACHE) { $env:PUB_CACHE = if (Test-Path 'C:\tools\cache') { Join-Path (Join-Path 'C:\tools\cache' $id) 'pub' } else { Join-Path $app 'build\pub' } }
    $env:FLUTTER_SUPPRESS_ANALYTICS = 'true'
    Push-Location $app
    try {
        Invoke-Native { & $flutter pub get } | Out-Host
        if ($LASTEXITCODE) { Fail 'flutter pub get' }
        $token = Enter-AuracastBuildToken -Command 'app-player/tools/package.ps1' -Worktree $repo
        try {
            Invoke-Native { & $flutter build windows --release --no-pub } | Out-Host
            $built = $LASTEXITCODE
        } finally {
            Exit-AuracastBuildToken $token
        }
        if ($built) { Fail 'flutter build windows --release' }
    } finally {
        Pop-Location
    }
}
$exe = Join-Path $release 'ecoframes_show_player.exe'
if (-not (Test-Path $exe)) { Fail "no release build at $release (run without -NoBuild)" }

# ---- P11v: the laptop encoder service and its libopus ------------------------------------------------------
$opusDll = if ($Mpv16Dir) { Join-Path $Mpv16Dir 'libopus-0.dll' } else { '' }
$opusLic = if ($Mpv16Dir) { Join-Path $Mpv16Dir 'libopus-COPYING.txt' } else { '' }
if (-not $opusDll -or -not (Test-Path $opusDll) -or -not (Test-Path $opusLic)) { Fail "no libopus-0.dll and libopus-COPYING.txt in '$Mpv16Dir' (app-player\tools\mpv16\build.ps1)" }
$dart = Join-Path (Split-Path -Parent $flutter) 'dart.bat'
if (-not (Test-Path $dart)) { Fail "no dart at $dart" }
$encoderTmp = Join-Path $OutRoot "$name.encoder"
New-Item -ItemType Directory -Force $encoderTmp | Out-Null
$encoderExe = Join-Path $encoderTmp 'inclusia_encoder.exe'
$laptopExe = Join-Path $encoderTmp 'inclusia_laptop.exe'
Push-Location (Join-Path $app 'packages\player_core')
try {
    if (-not $env:PUB_CACHE) { $env:PUB_CACHE = if (Test-Path 'C:\tools\cache') { 'C:\tools\cache\pub' } else { Join-Path $app 'build\pub' } }
    Invoke-Native { & $dart pub get } | Out-Host
    Invoke-Native { & $dart compile exe 'bin\inclusia_encoder.dart' -o $encoderExe } | Out-Host
    if ($LASTEXITCODE -or -not (Test-Path $encoderExe)) { Fail 'dart compile exe bin\inclusia_encoder.dart' }
    # 0.49.0 (P15, item 30b): Prepare this laptop's administrator helper (run once with runas, then it exits)
    Invoke-Native { & $dart compile exe 'bin\inclusia_laptop.dart' -o $laptopExe } | Out-Host
    if ($LASTEXITCODE -or -not (Test-Path $laptopExe)) { Fail 'dart compile exe bin\inclusia_laptop.dart' }
} finally {
    Pop-Location
}
$buildNote = if ($NoBuild) { "the release build as it was ($((Get-Item $exe).LastWriteTime.ToString('yyyy-MM-dd HH:mm')); may be older than the commit)" } else { 'built from the commit by this script' }

# ---- the package folder -----------------------------------------------------------------------------------
if (Test-Path $partial) { Remove-Item -Recurse -Force $partial }
$pkg = Join-Path $partial $pkgName
New-Item -ItemType Directory -Force $pkg | Out-Null
$pack = Join-Path $app 'packaging'
Copy-Item -Recurse $release (Join-Path $pkg 'app')
Copy-Item -Recurse $MpvDir (Join-Path $pkg 'app\mpv')
# 0.46.1 (P12r): the patched 16-channel mpv beside it (the app's chooseMpv takes app\mpv16 for a show on a wider card)
Copy-Item -Recurse $Mpv16Dir (Join-Path $pkg 'app\mpv16')
# 0.23.0 (P11l): media's track rules (one file for prepare_film, check_film and the player), next to app.so.
Copy-Item (Join-Path $repo 'tools\media\tracks_rules.json') (Join-Path $pkg 'app\data\tracks_rules.json')
# 0.49.0 (P15): rules 1.9's language profiles beside them (the subtitles' language and code page from the text).
Copy-Item (Join-Path $repo 'tools\media\lang_profiles.json') (Join-Path $pkg 'app\data\lang_profiles.json')
# 0.49.0 (P15, item 27): the projector profiles (data files: a new model needs no build) next to the exe; this
# laptop's imports go to the state folder's projectors\ and win over these by id.
Copy-Item -Recurse (Join-Path $app 'projectors') (Join-Path $pkg 'app\projectors')
# 0.36.0 (P12c, ADR-0026 point 3) and 0.37.0 (P12d, ADR-0027 point 4): media's spoken subtitles and DCP tools for
# the Spoken version and Convert DCP windows (they need a Python 3 on the laptop), the ones the repository has.
$mediaFiles = @('spoken_subs.py', 'dcp.py', 'sound.py', 'tracks.py', 'tracks_rules.json', 'lang_profiles.json', 'tts_onecore.ps1', 'tts_chatterbox.py')
if ((Test-Path (Join-Path $repo 'tools\media\spoken_subs.py')) -or (Test-Path (Join-Path $repo 'tools\media\dcp.py'))) {
    New-Item -ItemType Directory -Force (Join-Path $pkg 'app\data\media') | Out-Null
    foreach ($f in $mediaFiles) {
        $src = Join-Path $repo "tools\media\$f"
        if (Test-Path $src) { Copy-Item $src (Join-Path $pkg "app\data\media\$f") }
    }
}
# 0.49.0 (P15, item 14b): training mode's pretend Inclusia (p4-ctl's tools/api_sim as it is on this commit; the app
# runs it with the laptop's Python 3 on 127.0.0.1 only). Its tests and caches stay out.
New-Item -ItemType Directory -Force (Join-Path $pkg 'app\api_sim') | Out-Null
Get-ChildItem (Join-Path $repo 'tools\api_sim') -File | Where-Object { $_.Extension -in '.py', '.json' -and $_.Name -notin 'contract_test.py', 'api_load.py' } |
    ForEach-Object { Copy-Item $_.FullName (Join-Path $pkg "app\api_sim\$($_.Name)") }
# 0.30.0 (P11v): the encoder service next to the app (the app starts it from there), libopus next to it.
Copy-Item $encoderExe (Join-Path $pkg 'app\inclusia_encoder.exe')
Copy-Item $laptopExe (Join-Path $pkg 'app\inclusia_laptop.exe')
Copy-Item $opusDll (Join-Path $pkg 'app\libopus-0.dll')
Remove-Item -Recurse -Force $encoderTmp
# 0.56.0: the laptop voice (spoken subtitles): the worker and its two DLLs in app\data\tts, the model beside them, the
# licences and the credit in licences\supertonic and licences\sherpa-onnx
if (-not $NoTts) {
    $ttsFiles = @('inclusia_tts.exe', 'sherpa-onnx-c-api.dll', 'onnxruntime.dll') | ForEach-Object { Join-Path $TtsDir $_ }
    $modelFiles = @('duration_predictor.int8.onnx', 'text_encoder.int8.onnx', 'vector_estimator.int8.onnx', 'vocoder.int8.onnx', 'tts.json', 'unicode_indexer.bin', 'voice.bin', 'LICENSE') |
        ForEach-Object { Join-Path $TtsModel $_ }
    foreach ($f in @($ttsFiles + $modelFiles + $TtsSherpaLicence + $TtsWeightsLicence)) {
        if (-not (Test-Path $f)) { Fail "no $f (the laptop voice: app-player\tools\tts_worker\build.ps1, -TtsModel; or -NoTts)" }
    }
    $tts = Join-Path $pkg 'app\data\tts'
    New-Item -ItemType Directory -Force (Join-Path $tts 'supertonic3-int8') | Out-Null
    $ttsFiles | ForEach-Object { Copy-Item $_ $tts }
    $modelFiles | ForEach-Object { Copy-Item $_ (Join-Path $tts 'supertonic3-int8') }
    $licT = Join-Path $pkg 'licences\supertonic'
    New-Item -ItemType Directory -Force $licT | Out-Null
    Copy-Item $TtsWeightsLicence (Join-Path $licT 'LICENSE-weights-OpenRAIL-M.txt')
    Copy-Item (Join-Path $TtsModel 'LICENSE') (Join-Path $licT 'LICENSE-code-MIT.txt')
    $notice = @(
        'Supertonic, Copyright (c) 2025 Supertone Inc.',
        'The Supertonic 3 model (int8, as sherpa-onnx packs it) reads the spoken subtitles on this laptop.',
        'Weights: BigScience Open RAIL-M licence (LICENSE-weights-OpenRAIL-M.txt); its use restrictions apply.',
        'The voices are synthetic: the Show Player names the version spoken subtitles, never a person.',
        '',
        'onnxruntime.dll: ONNX Runtime, Copyright (c) Microsoft Corporation, MIT licence.',
        'sherpa-onnx-c-api.dll: sherpa-onnx 2.0.1, Apache License 2.0 (licences\sherpa-onnx\LICENSE).'
    ) -join "`r`n"
    [IO.File]::WriteAllText((Join-Path $licT 'NOTICE.txt'), "$notice`r`n", $utf8)
    $licS = Join-Path $pkg 'licences\sherpa-onnx'
    New-Item -ItemType Directory -Force $licS | Out-Null
    Copy-Item $TtsSherpaLicence (Join-Path $licS 'LICENSE')
}
# P22: the Visual C++ runtime next to what imports it (Windows looks in a program's own folder first), exactly the
# files the PE imports name, again for what the copies import themselves; it must be at least the linker's version.
$linker = (Get-PeInfo $exe).Linker
if ([version]"$($vcInfo.FileMajorPart).$($vcInfo.FileMinorPart)" -lt [version]$linker) {
    Fail "the Visual C++ runtime in $VcCrtDir is $vcVersion, older than the app's linker $linker (-VcCrtDir)"
}
$vcCopied = @()
for ($round = 0; $round -lt 4; $round++) {
    $vcNeed = @(Test-PeTree (Join-Path $pkg 'app') | Where-Object Class -eq 'vc')
    if (-not $vcNeed.Count) { break }
    foreach ($r in $vcNeed) {
        $src = Join-Path $VcCrtDir $r.Dll
        if (-not (Test-Path $src)) { Fail "$($r.File) imports $($r.Dll), which $VcCrtDir does not have" }
        $dst = Join-Path (Split-Path -Parent (Join-Path (Join-Path $pkg 'app') $r.File)) $r.Dll.ToLowerInvariant()
        if (-not (Test-Path $dst)) {
            Copy-Item $src $dst
            $vcCopied += $dst.Substring($pkg.Length + 1)
        }
    }
}
$vcLic = Join-Path $pkg 'licences\vc-runtime'
New-Item -ItemType Directory -Force $vcLic | Out-Null
$vcLines = @(
    'The Microsoft Visual C++ runtime (x64) next to the Show Player',
    '',
    'The Show Player and its Flutter plugins are built with Microsoft Visual C++ and import these DLLs. A fresh',
    'Windows 10 or 11 does not have them, so they are shipped in the program''s own folder ("app-local"), where',
    'Windows looks first. They are copied unchanged from the Visual C++ redistributable folder of the Visual Studio',
    'on the build PC, not from Windows\System32:',
    "  $VcCrtDir",
    "  (version $vcVersion; the app was linked with Visual C++ $linker)",
    '',
    'They are Microsoft''s "Distributable Code" under the Visual Studio licence terms: the Visual C++ runtime files',
    'of the VC\Redist folder may be distributed with an application that uses them.',
    ''
)
foreach ($c in $vcCopied) {
    $vi = (Get-Item (Join-Path $pkg $c)).VersionInfo
    $vcLines += "  $($c.Replace('\', '/'))  $($vi.FileMajorPart).$($vi.FileMinorPart).$($vi.FileBuildPart).$($vi.FilePrivatePart)  sha256 $((Get-FileHash -Algorithm SHA256 (Join-Path $pkg $c)).Hash.ToLowerInvariant())"
}
[IO.File]::WriteAllText((Join-Path $vcLic 'README.txt'), ($vcLines -join "`r`n") + "`r`n", $utf8)
# Every program and library: each static import in its own folder, a Windows API set or a DLL of Windows (vulkan-1
# for the 16-channel mpv comes with the graphics driver; the setup says so on a laptop without it).
$peRows = @(Test-PeTree (Join-Path $pkg 'app'))
$peText = @(Format-PeTree $peRows)
$peBad = @($peRows | Where-Object { $_.Class -in 'vc', 'unknown' })
if ($peBad.Count) {
    $peText | ForEach-Object { Write-Host "  $_" }
    Fail "imports a fresh Windows does not have: $(($peBad | ForEach-Object { "$($_.Dll) <- $($_.File)" }) -join '; ')"
}
Write-Host "package: Visual C++ runtime $vcVersion from $VcCrtDir`: $($vcCopied -join ', ')"
Write-Host "package: imports: $($peText[0])"
New-Item -ItemType Directory -Force (Join-Path $pkg 'licences\libopus') | Out-Null
Copy-Item $opusLic (Join-Path $pkg 'licences\libopus\COPYING')
$lic = Join-Path $pkg 'licences\mpv'
New-Item -ItemType Directory -Force $lic | Out-Null
foreach ($f in 'LICENSE.GPL', 'LICENSE.LGPL', 'Copyright') { Copy-Item (Join-Path $pack "mpv\$f") $lic }
$offer = [IO.File]::ReadAllText((Join-Path $pack 'mpv\SOURCE-OFFER.txt'), $utf8)
$offer = $offer.Replace('{{MPV_VERSION}}', (($mpvVersion | ForEach-Object { "    $_" }) -join "`n"))
[IO.File]::WriteAllText((Join-Path $lic 'SOURCE-OFFER.txt'), $offer.Replace("`r`n", "`n").Replace("`n", "`r`n"), $utf8)
# 0.46.1 (P12r): the patched mpv's licences, patches, provenance and source offer; the MSYS2 libraries' licence files
$lic16 = Join-Path $pkg 'licences\mpv16'
New-Item -ItemType Directory -Force $lic16 | Out-Null
foreach ($f in 'LICENSE.GPL', 'LICENSE.LGPL', 'Copyright') { Copy-Item (Join-Path $pack "mpv\$f") $lic16 }
foreach ($f in 'COPYING.GPLv3', 'FFmpeg-LICENSE.md') { Copy-Item (Join-Path $pack "mpv16\$f") $lic16 }
foreach ($f in 'PROVENANCE.txt', '0001-ao_wasapi-exclusive-mode-more-than-8-channels.patch', '0002-ao-pcm-tap-shared-memory-copy-of-device-samples.patch') {
    Copy-Item (Join-Path $Mpv16Dir $f) $lic16
}
$offer16 = [IO.File]::ReadAllText((Join-Path $pack 'mpv16\SOURCE-OFFER.txt'), $utf8)
$offer16 = $offer16.Replace('{{MPV_VERSION}}', (($mpv16Version | ForEach-Object { "    $_" }) -join "`n"))
[IO.File]::WriteAllText((Join-Path $lic16 'SOURCE-OFFER.txt'), $offer16.Replace("`r`n", "`n").Replace("`n", "`r`n"), $utf8)
New-Item -ItemType Directory -Force (Join-Path $lic16 'libraries') | Out-Null
foreach ($p in $msysPkgs) { Copy-Item -Recurse (Join-Path $msysLic $p) (Join-Path $lic16 "libraries\$p") }
Copy-Item (Join-Path $app 'assets\fonts\OFL.txt') (Join-Path $pkg 'licences\NotoSans-OFL.txt')
# Flutter's and the packages' licences: the app's NOTICES.Z (gzip; zlib in older Flutters) as text.
$noticesZ = Join-Path $pkg 'app\data\flutter_assets\NOTICES.Z'
$notices = Join-Path $pkg 'licences\flutter-and-packages.txt'
try {
    $bytes = [IO.File]::ReadAllBytes($noticesZ)
    $in = New-Object IO.MemoryStream(, $bytes)
    if ($bytes[0] -eq 0x1F -and $bytes[1] -eq 0x8B) {
        $z = New-Object IO.Compression.GZipStream($in, [IO.Compression.CompressionMode]::Decompress)
    } else {
        [void]$in.ReadByte(); [void]$in.ReadByte()   # the zlib header
        $z = New-Object IO.Compression.DeflateStream($in, [IO.Compression.CompressionMode]::Decompress)
    }
    $out = New-Object IO.FileStream($notices, [IO.FileMode]::Create)
    try { $z.CopyTo($out) } finally { $out.Dispose(); $z.Dispose() }
} catch {
    Fail "cannot unpack $noticesZ ($_)"
}
$date = Get-Date -Format 'yyyy-MM-dd'
$readme = [IO.File]::ReadAllText((Join-Path $pack 'README.txt'), $utf8)
$readme = $readme.Replace('{{VERSION}}', $version).Replace('{{COMMIT}}', "$short$suffix").Replace('{{DATE}}', $date)
[IO.File]::WriteAllText((Join-Path $pkg 'README.txt'), $readme.Replace("`r`n", "`n").Replace("`n", "`r`n"), $utf8Bom)
$launcher = [IO.File]::ReadAllText((Join-Path $pack 'Start Show Player.cmd'), $utf8)
[IO.File]::WriteAllText((Join-Path $pkg 'Start Show Player.cmd'), $launcher.Replace("`r`n", "`n").Replace("`n", "`r`n"), $utf8)
# 0.49.0 (P15, item 30): EcoFrames Laptop Check and the Start-menu shortcuts (for this user, no administrator)
# 0.49.0 (P15, item 14b): EcoFrames Training
foreach ($f in 'EcoFrames Laptop Check.cmd', 'EcoFrames Training.cmd', 'Add to Start menu.cmd') {
    $t = [IO.File]::ReadAllText((Join-Path $pack $f), $utf8)
    [IO.File]::WriteAllText((Join-Path $pkg $f), $t.Replace("`r`n", "`n").Replace("`n", "`r`n"), $utf8)
}
$guide = Join-Path $app 'docs\operator-guide.pdf'
if (Test-Path $guide) { Copy-Item $guide (Join-Path $pkg 'operator-guide.pdf') } else { Fail "no $guide (app-player\tools\make_operator_guide.py)" }

# ---- SHA256SUMS ------------------------------------------------------------------------------------------------
function Get-Sums([string]$Root) {
    $rootFull = (Resolve-Path $Root).Path.TrimEnd('\') + '\'
    Get-ChildItem -Recurse -File $Root | Where-Object { $_.Name -ne 'SHA256SUMS' } | ForEach-Object {
        $rel = $_.FullName.Substring($rootFull.Length).Replace('\', '/')
        [pscustomobject]@{ Path = $rel; Hash = (Get-FileHash -Algorithm SHA256 $_.FullName).Hash.ToLowerInvariant() }
    } | Sort-Object -Property @{ Expression = { $_.Path }; Ascending = $true } -CaseSensitive
}
function Test-Sums([string]$Root) {
    $want = @{}
    foreach ($line in [IO.File]::ReadAllLines((Join-Path $Root 'SHA256SUMS'))) {
        if ($line -match '^([0-9a-f]{64})  (.+)$') { $want[$Matches[2]] = $Matches[1] }
    }
    $have = @(Get-Sums $Root)
    $bad = @()
    foreach ($h in $have) { if ($want[$h.Path] -ne $h.Hash) { $bad += $h.Path } }
    if ($have.Count -ne $want.Count) { $bad += "($($have.Count) files, SHA256SUMS lists $($want.Count))" }
    return $bad
}
$sums = @(Get-Sums $pkg)
[IO.File]::WriteAllText((Join-Path $pkg 'SHA256SUMS'), (($sums | ForEach-Object { "$($_.Hash)  $($_.Path)" }) -join "`n") + "`n", $utf8)

# ---- the checks: contents and checksums ------------------------------------------------------------------------
$must = @(
    'Start Show Player.cmd', 'EcoFrames Laptop Check.cmd', 'EcoFrames Training.cmd', 'app/api_sim/api_sim.py', 'Add to Start menu.cmd', 'app/inclusia_laptop.exe', 'README.txt', 'operator-guide.pdf', 'SHA256SUMS',
    'app/ecoframes_show_player.exe', 'app/flutter_windows.dll', 'app/data/app.so', 'app/data/icudtl.dat',
    'app/data/flutter_assets/assets/fonts/NotoSans-Medium.ttf',
    'app/data/flutter_assets/assets/skins/cinema.json', 'app/data/flutter_assets/assets/skins/studio.json',
    'app/data/flutter_assets/assets/skins/high_contrast.json', 'app/data/flutter_assets/assets/skins/daylight.json',
    'app/data/flutter_assets/assets/voice/voice.json', 'app/data/flutter_assets/assets/voice/el_21_pre_welcome.flac',
    'app/mpv/mpv.exe', 'app/mpv/mpv.com', 'app/mpv/d3dcompiler_43.dll', 'app/data/tracks_rules.json', 'app/data/lang_profiles.json',
    'app/projectors/pjlink-generic.json', 'app/projectors/epson-eb-l530u.json',
    'licences/mpv/LICENSE.GPL', 'licences/mpv/LICENSE.LGPL', 'licences/mpv/Copyright', 'licences/mpv/SOURCE-OFFER.txt',
    'licences/NotoSans-OFL.txt', 'licences/flutter-and-packages.txt',
    'app/inclusia_encoder.exe', 'app/libopus-0.dll', 'licences/libopus/COPYING',
    'app/mpv16/mpv.exe', 'app/mpv16/mpv.com', 'app/mpv16/PROVENANCE.txt', 'licences/mpv16/COPYING.GPLv3',
    'licences/mpv16/FFmpeg-LICENSE.md', 'licences/mpv16/LICENSE.GPL', 'licences/mpv16/PROVENANCE.txt', 'licences/mpv16/SOURCE-OFFER.txt',
    'licences/mpv16/0001-ao_wasapi-exclusive-mode-more-than-8-channels.patch', 'licences/mpv16/libraries/rubberband/COPYING',
    'app/msvcp140.dll', 'app/vcruntime140.dll', 'app/vcruntime140_1.dll', 'licences/vc-runtime/README.txt'
)
$missing = @($must | Where-Object { -not (Test-Path (Join-Path $pkg $_)) })
if ($missing.Count) { Fail "missing in the package: $($missing -join ', ')" }
# 0.21.0: every voice clip voice.json names is in the package.
$voiceDir = Join-Path $pkg 'app\data\flutter_assets\assets\voice'
$voiceMan = Get-Content -Raw -Encoding UTF8 (Join-Path $voiceDir 'voice.json') | ConvertFrom-Json
$voiceFiles = @(foreach ($l in $voiceMan.lines) { foreach ($c in $l.clips.PSObject.Properties) { $c.Value.file } })
$voiceGone = @($voiceFiles | Where-Object { -not (Test-Path (Join-Path $voiceDir $_)) })
if ($voiceFiles.Count -lt 46 -or $voiceGone.Count) { Fail "voice clips: $($voiceFiles.Count) listed, missing $($voiceGone -join ', ')" }
Write-Host "package: $($voiceFiles.Count) voice clips"
foreach ($f in 'mpv.exe', 'mpv.com', 'd3dcompiler_43.dll') {
    if ((Get-FileHash (Join-Path $MpvDir $f)).Hash -ne (Get-FileHash (Join-Path $pkg "app\mpv\$f")).Hash) { Fail "app\mpv\$f differs from $MpvDir" }
}
foreach ($f in 'mpv.exe', 'mpv.com', 'PROVENANCE.txt') {
    if ((Get-FileHash (Join-Path $Mpv16Dir $f)).Hash -ne (Get-FileHash (Join-Path $pkg "app\mpv16\$f")).Hash) { Fail "app\mpv16\$f differs from $Mpv16Dir" }
}
if ((Get-Content -Raw (Join-Path $lic 'SOURCE-OFFER.txt')) -notmatch 'mpv v0\.40\.0') { Fail 'SOURCE-OFFER.txt lacks the version' }
if ((Get-Content -Raw (Join-Path $lic16 'SOURCE-OFFER.txt')) -notmatch 'mpv v0\.40\.0') { Fail 'licences\mpv16\SOURCE-OFFER.txt lacks the version' }
if ((Get-Item $notices).Length -lt 10000) { Fail 'flutter-and-packages.txt is too short' }
$bad = @(Test-Sums $pkg)
if ($bad.Count) { Fail "SHA256SUMS does not match: $($bad -join ', ')" }
Write-Host "package: contents and SHA256SUMS ok ($($sums.Count) files)"

# ---- the zip --------------------------------------------------------------------------------------------------
$zip = Join-Path $partial "$pkgName-windows.zip"
[IO.Compression.ZipFile]::CreateFromDirectory($pkg, $zip, [IO.Compression.CompressionLevel]::Optimal, $true)
$zipHash = (Get-FileHash -Algorithm SHA256 $zip).Hash.ToLowerInvariant()
[IO.File]::WriteAllText("$zip.sha256", "$zipHash  $pkgName-windows.zip`n", $utf8)

# ---- the zip unpacked in a temporary folder: checksums again, and one --smoke start ---------------------------
$tmpBase = if ($env:TEMP) { $env:TEMP } else { $OutRoot }
$tmp = Join-Path $tmpBase ("show-player-package-check-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
$smokeLine = ''
try {
    New-Item -ItemType Directory -Force $tmp | Out-Null
    [IO.Compression.ZipFile]::ExtractToDirectory($zip, (Join-Path $tmp 'unzipped'))
    $copy = Join-Path $tmp "unzipped\$pkgName"
    $bad = @(Test-Sums $copy)
    if ($bad.Count) { Fail "the unpacked zip does not match SHA256SUMS: $($bad -join ', ')" }
    # Its own state folder (nothing of the operator's is read or written), no AURACAST_MPV.
    $state = Join-Path $tmp 'state'
    New-Item -ItemType Directory -Force $state | Out-Null
    $smokeOut = Join-Path $tmp 'smoke.json'
    $oldLocal = $env:LOCALAPPDATA
    $oldMpv = $env:AURACAST_MPV
    try {
        $env:LOCALAPPDATA = $state
        Remove-Item Env:\AURACAST_MPV -ErrorAction SilentlyContinue
        $p = Start-Process -FilePath (Join-Path $copy 'app\ecoframes_show_player.exe') -ArgumentList '--smoke', '--smoke-out', "`"$smokeOut`"" -PassThru
        if (-not $p.WaitForExit(90000)) {
            Stop-Process -Id $p.Id -Force
            Fail 'the packaged exe did not exit within 90 s (--smoke)'
        }
        if ($p.ExitCode -ne 0) { Fail "the packaged exe exited $($p.ExitCode) (--smoke)" }
    } finally {
        $env:LOCALAPPDATA = $oldLocal
        if ($oldMpv) { $env:AURACAST_MPV = $oldMpv }
    }
    if (-not (Test-Path $smokeOut)) { Fail 'the packaged exe wrote no --smoke-out file' }
    $smoke = [IO.File]::ReadAllText($smokeOut, $utf8) | ConvertFrom-Json
    $wantMpv = Join-Path $copy 'app\mpv\mpv.exe'
    if ($smoke.mpv.source -ne 'bundled' -or $smoke.mpv.path -ne $wantMpv) { Fail "the packaged exe chose $($smoke.mpv.path) ($($smoke.mpv.source)), not $wantMpv" }
    if (-not "$($smoke.mpv.version)".StartsWith('mpv v0.40.0 ')) { Fail "the mpv next to the packaged exe says '$($smoke.mpv.version)'" }
    if ($smoke.app -ne $version) { Fail "the packaged exe is $($smoke.app), the package $version" }
    $wantRules = Join-Path $copy 'app\data\tracks_rules.json'
    if ($smoke.track_rules.path -ne $wantRules) { Fail "the packaged exe found the track rules at '$($smoke.track_rules.path)', not $wantRules" }
    # P11v: the encoder service of the same version.
    $encVer = @(Invoke-Native { & (Join-Path $copy 'app\inclusia_encoder.exe') --version }) -join ' '
    if ($encVer -notmatch "inclusia_encoder $([regex]::Escape($version))") { Fail "the packaged encoder says '$encVer', the package $version" }
    # 0.46.1 (P12r): once more with a show for Inclusia's 16-channel card: the app must choose app\mpv16
    $show16 = Join-Path $tmp 'card16.show.json'
    [IO.File]::WriteAllText($show16, '{"format": "ecoframes-show", "version": 1, "title": "package check: 16 channels", "audio": {"output": "hub", "channels": 16}, "items": []}', $utf8)
    $smokeOut16 = Join-Path $tmp 'smoke16.json'
    try {
        $env:LOCALAPPDATA = $state
        Remove-Item Env:\AURACAST_MPV -ErrorAction SilentlyContinue
        $p = Start-Process -FilePath (Join-Path $copy 'app\ecoframes_show_player.exe') -ArgumentList '--smoke', '--smoke-out', "`"$smokeOut16`"", '--show', "`"$show16`"" -PassThru
        if (-not $p.WaitForExit(90000)) {
            Stop-Process -Id $p.Id -Force
            Fail 'the packaged exe did not exit within 90 s (--smoke with a 16-channel show)'
        }
        if ($p.ExitCode -ne 0) { Fail "the packaged exe exited $($p.ExitCode) (--smoke with a 16-channel show)" }
    } finally {
        $env:LOCALAPPDATA = $oldLocal
        if ($oldMpv) { $env:AURACAST_MPV = $oldMpv }
    }
    if (-not (Test-Path $smokeOut16)) { Fail 'the packaged exe wrote no --smoke-out file (16-channel show)' }
    $smoke16 = [IO.File]::ReadAllText($smokeOut16, $utf8) | ConvertFrom-Json
    $wantMpv16 = Join-Path $copy 'app\mpv16\mpv.exe'
    if ($smoke16.mpv.source -ne 'bundled' -or $smoke16.mpv.path -ne $wantMpv16) { Fail "with a 16-channel show the packaged exe chose $($smoke16.mpv.path) ($($smoke16.mpv.source)), not $wantMpv16" }
    if (-not "$($smoke16.mpv.version)".StartsWith('mpv v0.40.0 ')) { Fail "the 16-channel mpv next to the packaged exe says '$($smoke16.mpv.version)'" }
    $smokeLine = "app $($smoke.app) started from a temporary copy of the zip, screen up, exit 0; mpv next to it: $($smoke.mpv.version); " +
        "with a 16-channel show: app\mpv16, $($smoke16.mpv.version); $encVer"
    Write-Host "package: --smoke ok: $smokeLine"
} finally {
    if (Test-Path $tmp) { Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue }
}

# ---- P22: the installer, from the same checked folder (app-player\packaging\installer\show-player.iss) -----------
$setupName = "$pkgName-setup.exe"
$setupLine = if ($NoSetup) { 'not made (-NoSetup)' } else { 'not made: no Inno Setup 6 (ISCC.exe) on this PC' }
if ($Iscc) {
    $iss = Join-Path $pack 'installer\show-player.iss'
    $isccLog = Join-Path $tmpBase ("show-player-iscc-" + [guid]::NewGuid().ToString('N').Substring(0, 8) + '.log')
    $isccArgs = @("/DAppVersion=$version", "/DAppCommit=$short$suffix", "/DSourceDir=$pkg", "/DOutDir=$partial",
        "/DOutBase=$pkgName-setup", $iss)
    Write-Host "package: compiling $setupName (Inno Setup: $Iscc)"
    Invoke-Native { & $Iscc @isccArgs } | Out-File -Encoding utf8 $isccLog
    $isccExit = $LASTEXITCODE
    $setup = Join-Path $partial $setupName
    if ($isccExit -or -not (Test-Path $setup)) {
        Get-Content $isccLog -Tail 20 | ForEach-Object { Write-Host "  $_" }
        Fail "ISCC exited $isccExit (log $isccLog)"
    }
    $isccWarn = @(Get-Content $isccLog | Where-Object { $_ -match '^\s*Warning' })
    Remove-Item $isccLog -ErrorAction SilentlyContinue
    if ($isccWarn.Count) { $isccWarn | ForEach-Object { Write-Host "  ISCC: $_" -ForegroundColor Yellow } }
    $setupHash = (Get-FileHash -Algorithm SHA256 $setup).Hash.ToLowerInvariant()
    [IO.File]::WriteAllText("$setup.sha256", "$setupHash  $setupName`n", $utf8)
    $setupMb = [math]::Round((Get-Item $setup).Length / 1MB, 1)
    $setupLine = "$setupName ($setupMb MB) sha256 $setupHash; Inno Setup ($Iscc) from installer\show-player.iss; not signed" +
        $(if ($isccWarn.Count) { "; ISCC warnings: $($isccWarn.Count)" } else { '' })
    Write-Host "package: $setupLine"
}

# ---- handoff.txt and the rename -----------------------------------------------------------------------------------
$mb = [math]::Round((Get-Item $zip).Length / 1MB, 1)
$handoff = @(
    "EcoFrames Show Player festival build (docs/show-player.md `"Festival build`")",
    "version: $version",
    "commit: $sha",
    "dirty: $(if ($dirty.Count) { 'true' } else { 'false' })",
    "branch: $branch",
    "part: $(if ($env:AURACAST_ROLE) { $env:AURACAST_ROLE } else { 'player' })",
    "made: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')",
    "build: $buildNote",
    "flutter: $flutterVersion",
    "mpv: copied from $MpvDir ($($mpvVersion[0]))",
    "mpv16: copied from $Mpv16Dir ($($mpv16Version[0]); $provFirst); licences from $msysLic",
    "encoder: app\inclusia_encoder.exe (dart compile exe of the commit), libopus-0.dll from $Mpv16Dir",
    "vc runtime: $($vcCopied -join ', ') copied unchanged from $VcCrtDir ($vcVersion; app linker $linker)",
    "imports: $($peText -join ' | ')",
    "folder: $pkgName ($($sums.Count) files, SHA256SUMS inside)",
    "zip: $pkgName-windows.zip ($mb MB) sha256 $zipHash",
    "setup: $setupLine",
    "checked: the files, SHA256SUMS, the zip unpacked and checked again, --smoke: $smokeLine"
)
[IO.File]::WriteAllText((Join-Path $partial 'handoff.txt'), ($handoff -join "`r`n") + "`r`n", $utf8)
Rename-Item $partial $name
Write-Host "package: done: $final"
Write-Host "  $pkgName\  (copy this folder to the show laptop, or the zip)"
Write-Host "  $pkgName-windows.zip  $mb MB  sha256 $zipHash"
if ($Iscc) { Write-Host "  $setupName  $setupMb MB  sha256 $setupHash  (app-player\tools\test_setup.ps1 tries it)" }
exit 0
