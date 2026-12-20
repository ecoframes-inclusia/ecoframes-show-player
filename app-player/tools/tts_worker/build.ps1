# SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
# SPDX-License-Identifier: MIT
# Builds inclusia_tts.exe (the Show Player's offline voice, 0.56.0) with w64devkit's GCC against sherpa-onnx's
# C API, and copies the two DLLs it needs next to it. Output: <Out>\inclusia_tts.exe, sherpa-onnx-c-api.dll,
# onnxruntime.dll (the package step copies that folder to data\tts with the Supertonic model).
#
#   .\app-player\tools\tts_worker\build.ps1 [-Sherpa <sherpa_onnx package folder>] [-Out <folder>]
#
# -Sherpa: a sherpa-onnx 2.0.1 Python wheel's sherpa_onnx folder (its include\ and lib\), by default the TTS research
# venv's on G:. Apache-2.0 (sherpa-onnx, onnxruntime: MIT).
param(
    [string]$Sherpa = 'C:\tools\tts\sherpa_onnx',
    [string]$Out = ''
)
$ErrorActionPreference = 'Stop'
if (-not $Out) {
    $root = if ($env:AURACAST_BUILD_ROOT) { $env:AURACAST_BUILD_ROOT } else { 'C:\tools\player' }
    $Out = Join-Path $root 'tts_worker'
}
$gcc = 'C:\tools\w64devkit\bin\gcc.exe'
foreach ($p in @($gcc, "$Sherpa\include\sherpa-onnx\c-api\c-api.h", "$Sherpa\lib\sherpa-onnx-c-api.dll", "$Sherpa\lib\onnxruntime.dll")) {
    if (-not (Test-Path $p)) { throw "missing: $p" }
}
New-Item -ItemType Directory -Force $Out | Out-Null
$src = Join-Path $PSScriptRoot 'inclusia_tts.c'
$exe = Join-Path $Out 'inclusia_tts.exe'
& $gcc -O2 -Wall -o $exe $src "-I$Sherpa\include" "$Sherpa\lib\sherpa-onnx-c-api.dll"
if ($LASTEXITCODE -ne 0) { throw "gcc failed ($LASTEXITCODE)" }
Copy-Item "$Sherpa\lib\sherpa-onnx-c-api.dll", "$Sherpa\lib\onnxruntime.dll" $Out -Force
Write-Output "built $exe"
