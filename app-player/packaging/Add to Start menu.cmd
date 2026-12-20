@echo off
rem Adds the Start-menu shortcuts EcoFrames Show Player, EcoFrames Laptop Check and EcoFrames Training for this user
rem (no administrator).
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
  "$d = Join-Path ([Environment]::GetFolderPath('Programs')) 'EcoFrames'; New-Item -ItemType Directory -Force $d | Out-Null;" ^
  "$w = New-Object -ComObject WScript.Shell; $exe = '%~dp0app\ecoframes_show_player.exe';" ^
  "$s = $w.CreateShortcut((Join-Path $d 'EcoFrames Show Player.lnk')); $s.TargetPath = $exe; $s.WorkingDirectory = '%~dp0app'; $s.Save();" ^
  "$s = $w.CreateShortcut((Join-Path $d 'EcoFrames Laptop Check.lnk')); $s.TargetPath = $exe; $s.Arguments = '--laptop-check'; $s.WorkingDirectory = '%~dp0app'; $s.Save();" ^
  "$s = $w.CreateShortcut((Join-Path $d 'EcoFrames Training.lnk')); $s.TargetPath = $exe; $s.Arguments = '--training'; $s.WorkingDirectory = '%~dp0app'; $s.Save();" ^
  "Write-Host 'Added to the Start menu: EcoFrames Show Player, EcoFrames Laptop Check, EcoFrames Training'"
pause
