# SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
# SPDX-License-Identifier: MIT

<#
.SYNOPSIS
  Rebuild the Show Player's voice clips (0.21.0, P11j; the design notes of the player "Version 0.21.0 (P11j)")
  from the recordings into app-player\assets\voice: each clip levelled to -23 LUFS (the films' level,
  true peak under -2 dBTP), 16-bit FLAC made by the pinned mpv, checked bit for bit, voice.json.
.DESCRIPTION
  The recordings (read only): C:\tools\voice\el\el_01.wav .. el_46.wav, en\en_01.wav .. en_46.wav when
  they arrive, ids.json, script_el.txt, script_en.txt. A language without recordings is left out (the
  app falls back for it). Old clips the recordings no longer give are removed from assets\voice.
    .\app-player\tools\voice_assets.ps1                 # from C:\tools\voice
    .\app-player\tools\voice_assets.ps1 -Src D:\voice   # from another folder
  Then commit app-player\assets\voice (one commit of the clips and voice.json) and build the package.
#>
param([string]$Src = 'C:\tools\voice', [string]$Mpv = '')
$ErrorActionPreference = 'Stop'

$app = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$flutter = if ($env:FLUTTER) { $env:FLUTTER } else { 'C:\tools\flutter\bin\flutter.bat' }
$dart = Join-Path (Split-Path -Parent $flutter) 'dart.bat'
if (-not (Test-Path $dart)) { Write-Host "dart not found at $dart"; exit 2 }
if (-not $Mpv) {
    $base = if ($env:AURACAST_MPV) { $env:AURACAST_MPV } else { 'C:\tools\mpv-0.40.0' }
    $Mpv = Join-Path $base 'mpv.com'
    if (-not (Test-Path $Mpv)) { $Mpv = Join-Path $base 'mpv.exe' }
}
if (-not (Test-Path $Mpv)) { Write-Host "mpv not found at $Mpv"; exit 2 }
if (-not (Test-Path $Src)) { Write-Host "recordings not found at $Src"; exit 2 }
$id = if ($env:AURACAST_ROLE) { $env:AURACAST_ROLE } else { 'player' }
if (-not $env:PUB_CACHE -and (Test-Path 'C:\tools\cache')) { $env:PUB_CACHE = Join-Path (Join-Path 'C:\tools\cache' $id) 'pub' }
$env:FLUTTER_SUPPRESS_ANALYTICS = 'true'

$out = Join-Path $app 'assets\voice'
Push-Location (Join-Path $app 'packages\player_core')
try {
    & $dart run bin/voice_assets.dart --src $Src --out $out --mpv $Mpv
    $code = $LASTEXITCODE
} finally {
    Pop-Location
}
if ($code) { Write-Host "voice_assets: FAILED ($code)"; exit $code }
Write-Host "voice_assets: done -> $out"
exit 0
