# SPDX-FileCopyrightText: 2026 EcoFrames non-profit organisation and contributors
# SPDX-License-Identifier: MIT

# Build tokens. On our build PC several builds share a few build slots; package.ps1 and mpv16\build.ps1 take one.
# In this repository the two functions do nothing, so the scripts run as they are.
function Enter-AuracastBuildToken([string]$Command, [string]$Worktree) { return $null }
function Exit-AuracastBuildToken([string]$Token) { }
