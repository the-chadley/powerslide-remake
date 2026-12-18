<#
.SYNOPSIS
  Records a remake clip with the AI driving your car, using Godot's Movie
  Maker. Every frame is rendered, so the clip is a smooth 60 fps with the
  game's sound, however fast the PC is. Nobody has to drive.

.EXAMPLE
  .\tools\video\record_remake.ps1 -Track desert -Out desert-remake.mp4
  .\tools\video\record_remake.ps1 -Track "speedway night track" -Car "pickup" -Out night.mp4
  .\tools\video\record_remake.ps1 -Track alpine -Camera bumper -Out alpine-cockpit.mp4

.NOTES
  -Track takes a track folder (desert, alpine, dam, mineshaft, mf,
  citytrack, nutopia, speedway, ...) or a track's full name. The lights go
  green exactly -Lead seconds into the clip, so two recordings line up.
  -Look classic turns every new visual off (original cars, ground,
  lighting, no dust), for a like-for-like shot of the same race.
  Rendering takes several times longer than the clip.
#>
param(
    [Parameter(Mandatory)] [string] $Track,
    [string] $Car = "",
    [string] $Skin = "",
    [ValidateSet("chase", "low", "close", "bumper")] [string] $Camera = "chase",
    [ValidateSet("modern", "dash", "off")] [string] $Hud = "modern",
    [ValidateSet("easy", "medium", "hard", "insane")] [string] $Difficulty = "hard",
    [ValidateSet("new", "classic")] [string] $Look = "new",
    # Clip length after the green light, and how much of the countdown to keep before it.
    # A race logged from the 1998 game (tools/video/ps98/run98.py writes
    # <clip>.replay.json): every car follows it instead of racing.
    [string] $Replay = "",
    [double] $Seconds = 30,
    [double] $Lead = 3,
    [Parameter(Mandatory)] [string] $Out
)

$ErrorActionPreference = "Stop"
$root = Resolve-Path (Join-Path $PSScriptRoot "..\..")
$godot = (Get-Command godot_console -ErrorAction SilentlyContinue).Source
if (-not $godot) { $godot = (Get-Command godot -ErrorAction Stop).Source }

$tmp = Join-Path ([IO.Path]::GetTempPath()) ("ps-movie-" + [guid]::NewGuid().ToString("N") + ".avi")
# Loading takes a few seconds of frames too; the clip is trimmed afterwards.
$frames = [int](($Seconds + $Lead + 20) * 60)
$gameArgs = @("--track=$Track", ($(if ($Replay) { "--replay=$((Resolve-Path $Replay).Path)" } else { "--autopilot" })), "--camera=$Camera", "--hud=$Hud", "--difficulty=$Difficulty", "--look=$Look")
if ($Car) { $gameArgs += "--car=$Car" }
if ($Skin) { $gameArgs += "--skin=$Skin" }

$log = & $godot --path $root --write-movie $tmp --fixed-fps 60 `
    --quit-after $frames res://scenes/track_viewer.tscn -- @gameArgs 2>$null
$m = [regex]::Match(($log -join "`n"), "MOVIE_GO_FRAME=(\d+)")
if (-not (Test-Path $tmp)) { throw "Godot did not write a movie" }

if (-not $m.Success) { Remove-Item $tmp; throw "The race never started" }
$start = [math]::Max(0, [int]$m.Groups[1].Value / 60.0 - $Lead)

ffmpeg -hide_banner -loglevel error -y -ss $start -t ($Seconds + $Lead) -i $tmp `
    -c:v libx264 -preset slow -crf 16 -pix_fmt yuv420p `
    -c:a aac -b:a 192k -movflags +faststart $Out
$ok = $LASTEXITCODE -eq 0
Remove-Item $tmp
if (-not $ok) { throw "ffmpeg failed" }
Write-Host "Wrote $Out"
