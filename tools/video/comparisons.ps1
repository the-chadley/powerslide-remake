<#
.SYNOPSIS
  Records the 1998 game (bot driving, AI on Advanced) and then the remake
  replaying that same race car for car, on the same track, car and camera,
  and puts each pair side by side.

.DESCRIPTION
  Leave the PC alone while it runs: the 1998 game needs the screen, keyboard
  and mouse. Clips and comparisons go to -OutDir. Needs Python with numpy and
  soundcard, ffmpeg, Godot, and the racing lines from
  tools/video/ps98/export_lines.gd.
#>
param(
    [string] $OutDir = (Join-Path $PSScriptRoot "..\..\videos"),
    [double] $Seconds = 25,
    [string[]] $Only = @(),
    # Keep the 1998 clips already in -OutDir and redo only the remake side.
    [switch] $RemakeOnly,
    # Keep the remake clips already in -OutDir and redo only the 1998 side.
    [switch] $OriginalOnly
)

$ErrorActionPreference = "Stop"
$here = $PSScriptRoot
# track folder, 1998 name, car folder, car name, view
$set = @(
    @("desert",    "Sandblaster",   "feral max", "Warthog",    "chase"),
    @("speedway",  "Speedway",      "exotic",    "Sabre",      "chase"),
    @("dam",       "The Dam",       "mustang",   "Big Heaver", "bumper"),
    @("mf",        "Devil's Elbow", "orc",       "Orc",        "chase"),
    @("mineshaft", "Mineshafted",   "skeeto",    "Skeeto",     "close"),
    @("alpine",    "The Freezer",   "pickup",    "Pickup",     "chase"),
    @("citytrack", "Urban Brawl",   "supercar",  "Supercar",   "chase"),
    @("nutopia",   "Nutopia",       "exotic",    "Sabre",      "bumper")
)
New-Item -ItemType Directory -Force $OutDir | Out-Null
foreach ($s in $set) {
    $track, $name, $car, $carName, $view = $s
    if ($Only.Count -and $Only -notcontains $track) { continue }
    $base = Join-Path $OutDir "$track-$($car -replace ' ', '')-$view"
    try {
        if (-not $RemakeOnly) {
            python "$here\ps98\run98.py" --track $track --car $car --view $view --seconds $Seconds --out "$base-1998.mp4"
            if ($LASTEXITCODE -ne 0) { throw "1998 recording failed" }
        }
        if (-not $OriginalOnly) {
            # The 1998 game fullscreen on the same screen makes Godot's movie
            # zoomed in and soft, so close it first.
            Get-Process powerslide -ErrorAction SilentlyContinue | Stop-Process
            Start-Sleep 2
            # Every car follows the logged 1998 race; Advanced is the remake's medium.
            $replay = "$base-1998.replay.json"
            $extra = if (Test-Path $replay) { @{ Replay = $replay } } else { @{} }
            & "$here\record_remake.ps1" -Track $track -Car $car -Camera $view -Difficulty medium -Seconds $Seconds `
                -Out "$base-remake.mp4" @extra
        }
        $viewName = @{ chase = "chase camera"; bumper = "in the car"; close = "close camera"; low = "low camera" }[$view]
        & "$here\compare.ps1" -Original "$base-1998.mp4" -Remake "$base-remake.mp4" -Duration ($Seconds + 3) `
            -Layout native -Audio mix -Title "$name  -  $carName  -  $viewName" -Out "$base-compare.mp4" *> $null
        Write-Host "DONE $base-compare.mp4"
    } catch {
        Write-Host "FAIL $track $car $($view): $_"
    }
}
