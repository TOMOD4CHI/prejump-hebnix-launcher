# Copies the plugin into Hebnix. Safe to run again to update.
param([string]$HebnixDir = "$env:APPDATA\Hebnix")
$ErrorActionPreference = 'Stop'

$plugins = Join-Path $HebnixDir 'plugins'
if (-not (Test-Path $plugins)) { throw "No Hebnix plugins folder at $plugins. Start Hebnix once, or pass -HebnixDir." }

$target = Join-Path $plugins 'prejump'
New-Item -ItemType Directory -Force $target | Out-Null
Copy-Item (Join-Path $PSScriptRoot 'hebnix-plugin\prejump\*') $target -Recurse -Force

Write-Output "Plugin installed to $target"
Write-Output "Next: in Hebnix, open Plugins, reload, and turn on Prejump Launcher."
