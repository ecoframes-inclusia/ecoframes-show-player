# SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
# SPDX-License-Identifier: MIT

<#
.SYNOPSIS
  Windows OneCore text-to-speech for spoken_subs.py (media part, ADR-0026 point 3): one WAV per line of text.

.DESCRIPTION
  Uses the Windows 10/11 OneCore voices through WinRT (Windows.Media.SpeechSynthesis), offline. These are the
  voices of Settings > Time & Language > Speech (Greek: "Microsoft Stefanos", el-GR); System.Speech (SAPI 5)
  only sees the old desktop voices. A job file (UTF-8 JSON) names the voice and the lines:
    {"voice": "Microsoft Stefanos", "language": "el-GR",
     "items": [{"id": "0001", "text": "...", "rate": 1.0, "out": "C:\\...\\0001.wav"}]}
  "voice" is a display name or voice id (else the first voice of "language"); "rate" is the speaking rate
  (1.0 = normal, 0.5..6). Prints "OK <id>" per line written, "ERROR ..." and exit 3 when no voice fits.
  -List prints every OneCore voice: name, language, gender.

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\media\tts_onecore.ps1 -List
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\media\tts_onecore.ps1 -Job a local folder
#>
param(
    [string]$Job,
    [switch]$List
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Runtime.WindowsRuntime
$null = [Windows.Media.SpeechSynthesis.SpeechSynthesizer, Windows.Media.SpeechSynthesis, ContentType = WindowsRuntime]
$null = [Windows.Storage.Streams.DataReader, Windows.Storage.Streams, ContentType = WindowsRuntime]
$asTask = ([System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
        $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1' })[0]
function Wait-Op($Op, [Type]$T) {
    $task = $asTask.MakeGenericMethod($T).Invoke($null, @($Op))
    $null = $task.Wait(-1)
    return $task.Result
}
$all = @([Windows.Media.SpeechSynthesis.SpeechSynthesizer]::AllVoices)
if ($List) {
    foreach ($v in $all) { Write-Output ("{0}`t{1}`t{2}`t{3}" -f $v.DisplayName, $v.Language, $v.Gender, $v.Id) }
    exit 0
}
if (-not $Job) { throw 'give -Job <file> or -List' }
$j = [IO.File]::ReadAllText($Job, [Text.Encoding]::UTF8) | ConvertFrom-Json
$voice = $all | Where-Object { $_.DisplayName -eq $j.voice -or $_.Id -eq $j.voice } | Select-Object -First 1
if (-not $voice -and $j.language) { $voice = $all | Where-Object { $_.Language -eq $j.language } | Select-Object -First 1 }
if (-not $voice) { Write-Output ("ERROR no OneCore voice '{0}' / {1} (installed: {2})" -f $j.voice, $j.language, (($all | ForEach-Object { $_.DisplayName + ' ' + $_.Language }) -join ', ')); exit 3 }
$syn = New-Object Windows.Media.SpeechSynthesis.SpeechSynthesizer
$syn.Voice = $voice
Write-Output ("VOICE {0}`t{1}" -f $voice.DisplayName, $voice.Language)
foreach ($it in $j.items) {
    $rate = 1.0
    if ($it.rate) { $rate = [double]$it.rate }
    $syn.Options.SpeakingRate = $rate
    $stream = Wait-Op ($syn.SynthesizeTextToStreamAsync([string]$it.text)) ([Windows.Media.SpeechSynthesis.SpeechSynthesisStream])
    $size = [uint32]$stream.Size
    $reader = New-Object Windows.Storage.Streams.DataReader($stream.GetInputStreamAt(0))
    $n = Wait-Op ($reader.LoadAsync($size)) ([uint32])
    $bytes = New-Object byte[] $n
    $reader.ReadBytes($bytes)
    [IO.File]::WriteAllBytes([string]$it.out, $bytes)
    $reader.Dispose()
    $stream.Dispose()
    Write-Output ("OK {0}" -f $it.id)
}
exit 0
