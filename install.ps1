# Copies the plugin into Hebnix. Safe to run again to update.
# -Patch also copies the direct launch patch. It changes nothing in the
# game until you press Apply in Hebnix.
param([string]$HebnixDir = "$env:APPDATA\Hebnix", [switch]$Patch)
$ErrorActionPreference = 'Stop'

$plugins = Join-Path $HebnixDir 'plugins'
if (-not (Test-Path $plugins)) { throw "No Hebnix plugins folder at $plugins. Start Hebnix once, or pass -HebnixDir." }

$target = Join-Path $plugins 'training-pack-launcher'
New-Item -ItemType Directory -Force $target | Out-Null
Copy-Item (Join-Path $PSScriptRoot 'hebnix-plugin\training-pack-launcher\*') $target -Recurse -Force

Write-Output "Plugin installed to $target"
$old = Join-Path $plugins 'prejump'
if (Test-Path $old) { Write-Warning "The old Prejump Launcher is still in $old. Turn it off and delete that folder, or both will answer the same keys." }
if ($Patch) {
    $patches = Join-Path $HebnixDir 'patches'
    New-Item -ItemType Directory -Force $patches | Out-Null
    Copy-Item (Join-Path $PSScriptRoot 'hebnix-patch\load-training-pack.lua') $patches -Force
    # Hebnix shows its Dev patches window at startup while this empty file exists
    New-Item -ItemType File -Force (Join-Path $patches '.dev-patches-shown') | Out-Null
    Write-Output "Patch copied to $patches. It is NOT applied yet:"
    Write-Output "  close Rocket League, restart Hebnix, press Apply next to load-training-pack in the Dev patches window."
}
Write-Output "Next: in Hebnix, open Plugins, reload, and turn on Training Pack Launcher."
