# SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
# SPDX-License-Identifier: MIT

<#
.SYNOPSIS
  P22: tries the Show Player's setup.exe on this PC, for this user only, and takes it away again.
.DESCRIPTION
  1. A silent per-user install into <Root>\install (/VERYSILENT /CURRENTUSER /DIR=...): exit 0, Apps & features' key
     (HKCU ...\Uninstall\{AppId}_is1) with this version and folder, the four Start-menu shortcuts, the folder against
     its own SHA256SUMS, the Visual C++ runtime in app\ and every program's and library's PE imports (each in its own
     folder, a Windows API set or a DLL of Windows: the proof that it runs where no Visual C++ runtime is installed).
  2. The installed app with --smoke (the mpv next to it, mpv v0.40.0; a 16-channel show: app\mpv16), then EcoFrames
     Laptop Check (--laptop-check: its window must come up and stay; it is closed with the app's own --quit).
     The app's state folder is <Root>\state (LOCALAPPDATA for these runs): the operator's is never read or written.
  3. A silent uninstall: the folder, the key and the shortcuts gone, the state folder (the user's settings) kept, the
     operator's %LOCALAPPDATA%\EcoFramesShowPlayer as it was.
  Shortcuts of the same names that were there before (Add to Start menu.cmd's) are copied aside first and put back.
  It refuses to run while a Show Player runs or while the Show Player is installed for this user (it would upgrade and
  then remove that install). Writes <Root>\result.txt; exit 0 when every check passed.
.EXAMPLE
  .\app-player\tools\test_setup.ps1 -Setup C:\tools\builds\player-app-windows-0.53.1-abc1234\EcoFrames-Show-Player-0.53.1-setup.exe -Root a local folder
#>
param(
    [Parameter(Mandatory = $true)][string]$Setup,
    [string]$Root = (Join-Path $env:TEMP ("show-player-setup-test-" + (Get-Date -Format 'yyyyMMdd-HHmmss')))
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'pe_imports.ps1')
$appId = '{49E6E4A9-E823-4F4C-B0BC-A21725DE4246}'   # show-player.iss' AppId
$key = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\${appId}_is1"
$exeName = 'ecoframes_show_player.exe'
$utf8 = New-Object System.Text.UTF8Encoding $false
$results = New-Object System.Collections.Generic.List[string]
$failed = 0
function Say([string]$Line) { Write-Host "test_setup: $Line"; $results.Add($Line) }
function Check([bool]$Ok, [string]$What) {
    if ($Ok) { Say "PASS  $What" } else { Say "FAIL  $What"; $script:failed++ }
}
function Invoke-Native([scriptblock]$Body) { $ErrorActionPreference = 'Continue'; & $Body }

$Setup = (Resolve-Path $Setup).Path
if ((Split-Path -Leaf $Setup) -notmatch '^EcoFrames-Show-Player-(\d+\.\d+\.\d+)-setup\.exe$') { throw "not a Show Player setup: $Setup" }
$version = $Matches[1]
if (Test-Path $key) { throw "the Show Player is installed for this user ($key): this test would upgrade and then remove it" }
$running = @(Get-Process -Name ([IO.Path]::GetFileNameWithoutExtension($exeName)) -ErrorAction SilentlyContinue)
if ($running.Count) { throw "a Show Player runs (pid $($running.Id -join ', ')): quit it first (the Laptop Check would hand over to it)" }
if (Test-Path $Root) { throw "$Root exists; give a new -Root" }
New-Item -ItemType Directory -Force $Root | Out-Null
$inst = Join-Path $Root 'install'
$state = Join-Path $Root 'state'
New-Item -ItemType Directory -Force $state | Out-Null
Say "setup $Setup ($([math]::Round((Get-Item $Setup).Length / 1MB, 1)) MB), version $version, folder $inst"

# The Start-menu shortcuts the setup makes (folder EcoFrames, English: /LANG=english) and the desktop icon (not ticked)
$group = Join-Path ([Environment]::GetFolderPath('Programs')) 'EcoFrames'
$links = @('EcoFrames Show Player.lnk', 'EcoFrames Laptop Check.lnk', 'EcoFrames Training.lnk', 'EcoFrames Show Player operator guide.lnk')
$desktopLink = Join-Path ([Environment]::GetFolderPath('DesktopDirectory')) 'EcoFrames Show Player.lnk'
$groupBefore = Test-Path $group
$desktopBefore = Test-Path $desktopLink
$aside = Join-Path $Root 'startmenu-before'
$kept = @()
foreach ($l in $links) {
    $p = Join-Path $group $l
    if (Test-Path $p) {
        New-Item -ItemType Directory -Force $aside | Out-Null
        Copy-Item $p (Join-Path $aside $l)
        $kept += $l
    }
}
if ($kept.Count) { Say "copied aside the shortcuts that were there: $($kept -join ', ')" }
# The operator's own state folder: compared after the uninstall (never read beyond its file list)
$opState = Join-Path $env:LOCALAPPDATA 'EcoFramesShowPlayer'
function Get-Shape([string]$Dir) {
    if (-not (Test-Path $Dir)) { return 'none' }
    $f = @(Get-ChildItem -Recurse -File -Force $Dir -ErrorAction SilentlyContinue)
    "$($f.Count) files, $(($f | Measure-Object Length -Sum).Sum) bytes"
}
$opBefore = Get-Shape $opState

try {
    # ---- 1. the silent per-user install ------------------------------------------------------------------------
    $p = Start-Process -FilePath $Setup -PassThru -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CURRENTUSER',
        '/LANG=english', "/DIR=`"$inst`"", "/LOG=`"$(Join-Path $Root 'install.log')`""
    if (-not $p.WaitForExit(900000)) { throw 'the setup did not end within 15 min' }
    Check ($p.ExitCode -eq 0) "silent per-user install: exit $($p.ExitCode)"
    $k = Get-ItemProperty $key -ErrorAction SilentlyContinue
    Check ($null -ne $k -and $k.DisplayVersion -eq $version -and "$($k.InstallLocation)".TrimEnd('\') -eq $inst) `
        "Apps & features (HKCU): '$($k.DisplayName)' $($k.DisplayVersion) in $($k.InstallLocation)"
    Check ($null -ne $k -and "$($k.UninstallString)" -like "*$inst\unins000.exe*") "its uninstaller: $($k.UninstallString)"
    $sc = New-Object -ComObject WScript.Shell
    foreach ($l in $links) {
        $lp = Join-Path $group $l
        $ok = Test-Path $lp
        $t = if ($ok) { $s = $sc.CreateShortcut($lp); "$($s.TargetPath) $($s.Arguments)".Trim() } else { 'missing' }
        $want = if ($l -like '*guide*') { Join-Path $inst 'operator-guide.pdf' } else { Join-Path $inst "app\$exeName" }
        Check ($ok -and $t.StartsWith($want)) "Start menu: $l -> $t"
    }
    Check ((Test-Path $desktopLink) -eq $desktopBefore) 'no desktop icon (not ticked)'
    # the folder against its SHA256SUMS (the uninstaller's unins000.* are the setup's own, not the package's)
    $want = @{}
    foreach ($line in [IO.File]::ReadAllLines((Join-Path $inst 'SHA256SUMS'))) { if ($line -match '^([0-9a-f]{64})  (.+)$') { $want[$Matches[2]] = $Matches[1] } }
    $instFull = (Resolve-Path $inst).Path.TrimEnd('\') + '\'
    $have = @(Get-ChildItem -Recurse -File $inst | Where-Object { $_.Name -ne 'SHA256SUMS' -and -not ($_.DirectoryName -eq $inst -and $_.Name -like 'unins*') })
    $bad = @($have | Where-Object { $want[$_.FullName.Substring($instFull.Length).Replace('\', '/')] -ne (Get-FileHash -Algorithm SHA256 $_.FullName).Hash.ToLowerInvariant() })
    Check ($have.Count -eq $want.Count -and -not $bad.Count) "installed folder = SHA256SUMS ($($have.Count) files, $($want.Count) listed, $($bad.Count) differ)"
    foreach ($d in 'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll') {
        $f = Join-Path $inst "app\$d"
        $v = if (Test-Path $f) { (Get-Item $f).VersionInfo.FileVersion } else { 'missing' }
        Check (Test-Path $f) "Visual C++ runtime app-local: app\$d $v"
    }
    $rows = @(Test-PeTree (Join-Path $inst 'app'))
    $text = @(Format-PeTree $rows)
    $badRows = @($rows | Where-Object { $_.Class -in 'vc', 'unknown' })
    Check (-not $badRows.Count) "PE imports of the installed app\: $($text[0])"
    $text | Select-Object -Skip 1 | ForEach-Object { Say "      $($_.Trim())" }

    # ---- 2. the installed app: --smoke, then the Laptop Check -----------------------------------------------------
    $oldLocal = $env:LOCALAPPDATA
    $exe = Join-Path $inst "app\$exeName"
    try {
        $env:LOCALAPPDATA = $state
        Remove-Item Env:\AURACAST_MPV -ErrorAction SilentlyContinue
        $out = Join-Path $Root 'smoke.json'
        $sp = Start-Process -FilePath $exe -ArgumentList '--smoke', '--smoke-out', "`"$out`"" -PassThru
        if (-not $sp.WaitForExit(90000)) { Stop-Process -Id $sp.Id -Force; throw '--smoke did not end within 90 s' }
        $sm = if (Test-Path $out) { [IO.File]::ReadAllText($out, $utf8) | ConvertFrom-Json } else { $null }
        Check ($sp.ExitCode -eq 0 -and $sm -and $sm.app -eq $version -and $sm.mpv.path -eq (Join-Path $inst 'app\mpv\mpv.exe') -and "$($sm.mpv.version)".StartsWith('mpv v0.40.0 ')) `
            "installed app --smoke: exit $($sp.ExitCode), app $($sm.app), mpv $($sm.mpv.path) ($($sm.mpv.source)) $($sm.mpv.version)"
        $show16 = Join-Path $Root 'card16.show.json'
        [IO.File]::WriteAllText($show16, '{"format": "ecoframes-show", "version": 1, "title": "setup test: 16 channels", "audio": {"output": "hub", "channels": 16}, "items": []}', $utf8)
        $out16 = Join-Path $Root 'smoke16.json'
        $sp = Start-Process -FilePath $exe -ArgumentList '--smoke', '--smoke-out', "`"$out16`"", '--show', "`"$show16`"" -PassThru
        if (-not $sp.WaitForExit(90000)) { Stop-Process -Id $sp.Id -Force; throw '--smoke (16 channels) did not end within 90 s' }
        $sm = if (Test-Path $out16) { [IO.File]::ReadAllText($out16, $utf8) | ConvertFrom-Json } else { $null }
        Check ($sp.ExitCode -eq 0 -and $sm -and $sm.mpv.path -eq (Join-Path $inst 'app\mpv16\mpv.exe') -and "$($sm.mpv.version)".StartsWith('mpv v0.40.0 ')) `
            "installed app --smoke with a 16-channel show: exit $($sp.ExitCode), mpv $($sm.mpv.path) $($sm.mpv.version)"
        # EcoFrames Laptop Check, as its Start-menu shortcut starts it
        $lc = Start-Process -FilePath $exe -ArgumentList '--laptop-check' -WorkingDirectory (Join-Path $inst 'app') -PassThru
        $title = ''
        for ($i = 0; $i -lt 60 -and -not $lc.HasExited; $i++) {
            Start-Sleep -Seconds 1
            $lc.Refresh()
            if ($lc.MainWindowHandle -ne [IntPtr]::Zero) { $title = $lc.MainWindowTitle; break }
        }
        Start-Sleep -Seconds 8
        $lc.Refresh()
        $alive = -not $lc.HasExited
        Check ($alive -and $title -and $lc.Responding) "Laptop Check: window '$title' up, still running 8 s later, responding $($lc.Responding)"
        if ($alive) {
            $q = Start-Process -FilePath $exe -ArgumentList '--quit' -PassThru -Wait
            $ended = $lc.WaitForExit(20000)
            if (-not $ended) { Stop-Process -Id $lc.Id -Force }
            Check ($q.ExitCode -eq 0 -and $ended) "Laptop Check closed with the app's --quit: exit $($q.ExitCode), ended $ended"
        }
    } finally {
        $env:LOCALAPPDATA = $oldLocal
    }
    $left = @(Get-CimInstance Win32_Process | Where-Object { $_.ExecutablePath -and $_.ExecutablePath.StartsWith($instFull, [StringComparison]::OrdinalIgnoreCase) })
    Check (-not $left.Count) "nothing of the install folder runs before the uninstall ($($left.Name -join ', '))"
} finally {
    # ---- 3. the silent uninstall (also after a failed step, so the PC is left as it was) ----------------------------
    $unins = Join-Path $inst 'unins000.exe'
    if (Test-Path $unins) {
        $u = Start-Process -FilePath $unins -PassThru -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', "/LOG=`"$(Join-Path $Root 'uninstall.log')`""
        [void]$u.WaitForExit(300000)
        # the uninstaller goes on from a copy of itself in TEMP: wait for its key and folder to go
        for ($i = 0; $i -lt 180 -and ((Test-Path $key) -or (Test-Path $unins)); $i++) { Start-Sleep -Seconds 1 }
        Check ($u.ExitCode -eq 0) "silent uninstall: exit $($u.ExitCode)"
    } else {
        Check $false "no uninstaller at $unins"
    }
    Check (-not (Test-Path $key)) "the per-user uninstall key is gone ($key)"
    $rest = if (Test-Path $inst) { @(Get-ChildItem -Recurse -Force $inst) } else { @() }
    Check (-not (Test-Path $inst)) "the install folder is gone$(if ($rest.Count) { " ($($rest.Count) left: $(($rest | Select-Object -First 5 | ForEach-Object { $_.FullName.Substring($inst.Length) }) -join ', '))" })"
    $linksLeft = @($links | Where-Object { Test-Path (Join-Path $group $_) })
    Check (-not $linksLeft.Count) "its Start-menu shortcuts are gone ($($linksLeft -join ', '))"
    Check ((Test-Path $group) -eq $groupBefore -or ($kept.Count -and -not (Test-Path $group))) "the Start-menu folder EcoFrames as before (there before: $groupBefore)"
    Check ((Test-Path $desktopLink) -eq $desktopBefore) 'the desktop as before'
    Check ((Test-Path $state) -and @(Get-ChildItem -Recurse -File $state).Count -gt 0) "the user's settings kept: $state ($(Get-Shape $state))"
    $opAfter = Get-Shape $opState
    Check ($opAfter -eq $opBefore) "the operator's $opState untouched ($opAfter)"
    if ($kept.Count) {
        New-Item -ItemType Directory -Force $group | Out-Null
        foreach ($l in $kept) { Copy-Item (Join-Path $aside $l) (Join-Path $group $l) }
        $same = @($kept | Where-Object { (Get-FileHash (Join-Path $aside $_)).Hash -eq (Get-FileHash (Join-Path $group $_)).Hash })
        Check ($same.Count -eq $kept.Count) "the shortcuts that were there are back: $($kept -join ', ')"
    }
    $verdict = if ($failed) { "FAILED: $failed check(s)" } else { 'every check passed' }
    Say $verdict
    [IO.File]::WriteAllText((Join-Path $Root 'result.txt'), ($results -join "`r`n") + "`r`n", $utf8)
}
if ($failed) { exit 1 }
exit 0
