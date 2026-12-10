# Builds the tester zips: Windows and Linux (and macOS with -Mac).
# Needs Godot 4.7.2 and its export templates. The zips hold the remake's
# program, its HD cars and textures and TESTING.md, never the original
# game's own files.
#
#   pwsh tools/package.ps1            # Windows + Linux
#   pwsh tools/package.ps1 -Mac       # also macOS (untested)
param([switch]$Mac, [string]$Godot = "")

$ErrorActionPreference = "Stop"
$root = Split-Path $PSScriptRoot -Parent
# The console build: the plain one returns at once and exports in the background.
if ($Godot -eq "") {
    $Godot = Get-ChildItem "$env:LOCALAPPDATA\Microsoft\WinGet\Packages" -Recurse -Filter "Godot_v4.7*_win64_console.exe" -ErrorAction SilentlyContinue |
        Select-Object -First 1 -ExpandProperty FullName
    if (-not $Godot) {
        $cmd = Get-Command godot -ErrorAction SilentlyContinue
        if ($cmd) { $Godot = $cmd.Source }
    }
}
if (-not $Godot) { throw "Godot not found: pass -Godot <path to Godot_v4.7.2-stable_win64_console.exe>" }

$version = (Select-String -Path "$root\project.godot" -Pattern 'config/version="([^"]+)"').Matches[0].Groups[1].Value
$dist = Join-Path $root "dist"
New-Item -ItemType Directory -Force $dist | Out-Null

$targets = @(
    @{ Preset = "Windows Desktop"; Dir = "build\windows"; File = "PowerslideRemake.exe"; Zip = "PowerslideRemake-$version-windows.zip" },
    @{ Preset = "Linux"; Dir = "build\linux"; File = "PowerslideRemake.x86_64"; Zip = "PowerslideRemake-$version-linux.zip" }
)
if ($Mac) {
    $targets += @{ Preset = "macOS"; Dir = "build\macos"; File = "PowerslideRemake.zip"; Zip = "PowerslideRemake-$version-macos.zip" }
}

& $Godot --headless --path $root --import | Out-Null
foreach ($t in $targets) {
    $out = Join-Path $root $t.Dir
    if (Test-Path $out) { Remove-Item -Recurse -Force $out }
    New-Item -ItemType Directory -Force $out | Out-Null
    Write-Host "Exporting $($t.Preset)..."
    & $Godot --headless --path $root --export-release $t.Preset (Join-Path $out $t.File) 2>&1 |
        Where-Object { $_ -match "ERROR|WARNING" } | ForEach-Object { Write-Host "  $_" }
    if (-not (Test-Path (Join-Path $out $t.File))) { throw "Export failed: $($t.Preset)" }
    Copy-Item (Join-Path $root "TESTING.md") $out
    foreach ($hd in "hd_cars", "hd_textures") { Copy-Item -Recurse (Join-Path $root $hd) $out }
    $zip = Join-Path $dist $t.Zip
    if (Test-Path $zip) { Remove-Item -Force $zip }
    Compress-Archive -Path (Join-Path $out "*") -DestinationPath $zip
    Write-Host "  $zip"
}
