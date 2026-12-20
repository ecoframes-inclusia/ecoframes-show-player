# SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
# SPDX-License-Identifier: MIT

<#
.SYNOPSIS
  P22 (the installer): the DLLs a Windows program loads, read from its PE import tables (no dumpbin needed), and the
  check that a package or an installed folder runs on a fresh Windows 10/11 without the Visual C++ runtime installed.
.DESCRIPTION
  Dot-source it: . .\app-player\tools\pe_imports.ps1
    Get-PeInfo <file>          Static (the import table: Windows refuses to start the program without them), Delay
                               (loaded only when a feature needs them), Linker ('14.42').
    Test-PeTree <folder>       every .exe and .dll below the folder, each static import classed:
                                 local    in the importing file's own folder (Windows looks there first)
                                 apiset   api-ms-win-* / ext-ms-win-*: Windows' API sets (the Universal CRT among them)
                                 windows  a DLL of Windows itself (the list below; it must be in System32 here too)
                                 driver   vulkan-1.dll: the Vulkan loader the graphics driver installs (not Windows)
                                 vc       a Visual C++ runtime DLL that is NOT next to the file: on a fresh Windows it
                                          is missing, so the program does not start
                                 unknown  in none of the above: someone must look (a new library, or a Windows DLL to
                                          add to the list)
                               Delay imports are listed apart (class 'delay'); they are not needed to start.
  Used by package.ps1 (the package folder) and test_setup.ps1 (the installed folder).
#>

# Windows' own DLLs the Show Player, mpv, the 16-channel mpv and their libraries import (2026-11-05, read from
# 0.53.1), and a few more of the same kind. A name not here and not local fails the check on purpose.
$script:PeWindowsDlls = @(
    'advapi32', 'avicap32', 'avrt', 'bcrypt', 'bcryptprimitives', 'cfgmgr32', 'comctl32', 'comdlg32', 'crypt32', 'd2d1',
    'd3d9', 'd3d11', 'd3d12', 'd3dcompiler_47', 'dbghelp', 'dcomp', 'dnsapi', 'dwmapi', 'dwrite', 'dxgi', 'gdi32',
    'gdiplus', 'hid', 'imm32', 'iphlpapi', 'kernel32', 'ksuser', 'mf', 'mfplat', 'mfreadwrite', 'mmdevapi', 'msvcrt',
    'ncrypt', 'netapi32', 'normaliz', 'ntdll', 'ole32', 'oleacc', 'oleaut32', 'opengl32', 'powrprof', 'propsys', 'psapi',
    'rpcrt4', 'secur32', 'setupapi', 'shcore', 'shell32', 'shlwapi', 'ucrtbase', 'uiautomationcore', 'user32', 'userenv',
    'usp10', 'uxtheme', 'version', 'winhttp', 'wininet', 'winmm', 'winusb', 'wldap32', 'ws2_32', 'wtsapi32'
)
# The Visual C++ 2015-2026 runtime (x64): Microsoft.VC14x.CRT in Visual Studio's VC\Redist\MSVC\<version>\x64.
$script:PeVcDlls = @(
    'concrt140', 'msvcp140', 'msvcp140_1', 'msvcp140_2', 'msvcp140_atomic_wait', 'msvcp140_codecvt_ids', 'vccorlib140',
    'vcruntime140', 'vcruntime140_1', 'vcruntime140_threads'
)
$script:PeDriverDlls = @('vulkan-1')

function Get-PeInfo([string]$Path) {
    $b = [IO.File]::ReadAllBytes($Path)
    if ($b.Length -lt 64 -or $b[0] -ne 0x4D -or $b[1] -ne 0x5A) { throw "$Path is not a PE file" }
    $pe = [BitConverter]::ToInt32($b, 0x3C)
    if ([BitConverter]::ToUInt32($b, $pe) -ne 0x4550) { throw "$Path has no PE header" }
    $sections = [BitConverter]::ToUInt16($b, $pe + 6)
    $optSize = [BitConverter]::ToUInt16($b, $pe + 20)
    $opt = $pe + 24
    $magic = [BitConverter]::ToUInt16($b, $opt)
    $dirs = if ($magic -eq 0x20B) { $opt + 112 } else { $opt + 96 }
    $secTable = $opt + $optSize
    $toOff = {
        param([uint32]$Rva)
        for ($i = 0; $i -lt $sections; $i++) {
            $s = $secTable + 40 * $i
            $va = [BitConverter]::ToUInt32($b, $s + 12)
            $size = [Math]::Max([BitConverter]::ToUInt32($b, $s + 8), [BitConverter]::ToUInt32($b, $s + 16))
            if ($Rva -ge $va -and $Rva -lt $va + $size) { return [int]($Rva - $va + [BitConverter]::ToUInt32($b, $s + 20)) }
        }
        return -1
    }
    $str = {
        param([int]$Off)
        $e = $Off
        while ($e -lt $b.Length -and $b[$e] -ne 0) { $e++ }
        return [Text.Encoding]::ASCII.GetString($b, $Off, $e - $Off)
    }
    $static = New-Object System.Collections.Generic.List[string]
    $impRva = [BitConverter]::ToUInt32($b, $dirs + 8)
    if ($impRva) {
        $d = & $toOff $impRva
        while ($d -ge 0 -and $d + 20 -le $b.Length) {
            $nameRva = [BitConverter]::ToUInt32($b, $d + 12)
            if (-not $nameRva) { break }
            $static.Add((& $str (& $toOff $nameRva)))
            $d += 20
        }
    }
    $delay = New-Object System.Collections.Generic.List[string]
    $dlyRva = [BitConverter]::ToUInt32($b, $dirs + 13 * 8)
    if ($dlyRva) {
        $d = & $toOff $dlyRva
        while ($d -ge 0 -and $d + 32 -le $b.Length) {
            $nameRva = [BitConverter]::ToUInt32($b, $d + 4)
            if (-not $nameRva) { break }
            $o = & $toOff $nameRva
            if ($o -ge 0) { $delay.Add((& $str $o)) }
            $d += 32
        }
    }
    [pscustomobject]@{ Static = @($static); Delay = @($delay); Linker = "$($b[$opt + 2]).$($b[$opt + 3])" }
}

function Get-PeClass([string]$Dll, [string]$Folder) {
    $base = [IO.Path]::GetFileNameWithoutExtension($Dll).ToLowerInvariant()
    if (Test-Path -LiteralPath (Join-Path $Folder $Dll)) { return 'local' }
    if ($base -match '^(api|ext)-ms-win-') { return 'apiset' }
    if ($script:PeVcDlls -contains $base) { return 'vc' }
    if ($script:PeDriverDlls -contains $base) { return 'driver' }
    if ($script:PeWindowsDlls -contains $base -and (Test-Path -LiteralPath (Join-Path $env:WINDIR "System32\$Dll"))) { return 'windows' }
    return 'unknown'
}

# One row per (file, import): File (relative to Root), Dll, Class.
function Test-PeTree([string]$Root) {
    $rootFull = (Resolve-Path -LiteralPath $Root).Path.TrimEnd('\') + '\'
    Get-ChildItem -LiteralPath $Root -Recurse -File | Where-Object { $_.Extension -in '.exe', '.dll' } | ForEach-Object {
        $f = $_
        $rel = $f.FullName.Substring($rootFull.Length)
        $info = Get-PeInfo $f.FullName
        foreach ($d in $info.Static) { [pscustomobject]@{ File = $rel; Dll = $d; Class = (Get-PeClass $d $f.DirectoryName) } }
        foreach ($d in $info.Delay) { [pscustomobject]@{ File = $rel; Dll = $d; Class = 'delay' } }
    }
}

# A short text of Test-PeTree's rows: the counts, then every import that is not local, by class.
function Format-PeTree($Rows) {
    $files = @($Rows | Select-Object -ExpandProperty File -Unique).Count
    $lines = @("$files programs and libraries; static imports: " + (($Rows | Where-Object Class -ne 'delay' | Group-Object Class |
        Sort-Object Name | ForEach-Object { "$($_.Count) $($_.Name)" }) -join ', '))
    foreach ($c in 'vc', 'unknown', 'driver', 'windows', 'delay') {
        $names = @($Rows | Where-Object Class -eq $c | ForEach-Object { $_.Dll.ToLowerInvariant() } | Sort-Object -Unique)
        if (-not $names.Count) { continue }
        $who = if ($c -in 'vc', 'unknown', 'driver', 'delay') {
            ' (' + ((@($Rows | Where-Object Class -eq $c | ForEach-Object { "$($_.Dll.ToLowerInvariant()) <- $($_.File)" } | Sort-Object -Unique)) -join '; ') + ')'
        } else { '' }
        $lines += "  ${c}: $($names -join ', ')$who"
    }
    return $lines
}
