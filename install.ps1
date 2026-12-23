# Copies the plugin into Hebnix and creates the folder the browser extension
# writes launch requests to. Safe to run again to update.
# -DownloadsDir: only needed if your browser saves somewhere other than Downloads.
param([string]$HebnixDir = "$env:APPDATA\Hebnix", [string]$DownloadsDir)
$ErrorActionPreference = 'Stop'

$plugins = Join-Path $HebnixDir 'plugins'
if (-not (Test-Path $plugins)) { throw "No Hebnix plugins folder at $plugins. Start Hebnix once, or pass -HebnixDir." }

# The Downloads folder can be moved, so ask Windows where it is.
if ($DownloadsDir) { $downloads = $DownloadsDir } else {
    $key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders'
    $downloads = (Get-ItemProperty $key).'{374DE290-123F-4565-9164-39C4925E467B}'
    if (-not $downloads) { $downloads = "$env:USERPROFILE\Downloads" }
    $downloads = [Environment]::ExpandEnvironmentVariables($downloads)
}
$inbox = Join-Path $downloads 'HebnixPrejump'
New-Item -ItemType Directory -Force $inbox | Out-Null

$target = Join-Path $plugins 'prejump'
New-Item -ItemType Directory -Force $target | Out-Null
Copy-Item (Join-Path $PSScriptRoot 'hebnix-plugin\prejump\*') $target -Recurse -Force

if ($downloads.TrimEnd('\') -ne "$env:USERPROFILE\Downloads") {
    $path = $inbox.Replace('\', '/')
    $utf8 = New-Object System.Text.UTF8Encoding $false
    $toml = [IO.File]::ReadAllText("$target\plugin.toml").Replace('%USERPROFILE%/Downloads/HebnixPrejump', $path)
    [IO.File]::WriteAllText("$target\plugin.toml", $toml, $utf8)
    [IO.File]::WriteAllText("$target\inbox.lua", "return [==[$path/launch.json]==]`n", $utf8)
}

Write-Output "Plugin installed to $target"
Write-Output "Browser requests are read from $inbox"
Write-Output "Next: in Hebnix, open Plugins, reload, and turn on Prejump Launcher."
