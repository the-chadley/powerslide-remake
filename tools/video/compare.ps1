<#
.SYNOPSIS
  Makes a side-by-side "1998 vs remake" clip from two recordings.

.DESCRIPTION
  Each recording is cut from its own start time (use the moment the race
  lights go green in both, so the two line up), scaled to a 4:3 panel and
  put side by side on a 1920x1080 frame with labels. The output is H.264
  at 60 fps, ready to upload.

.EXAMPLE
  .\tools\video\compare.ps1 -Original desert-1998.mkv -OriginalStart 12.4 `
      -Remake desert-remake.mkv -RemakeStart 9.8 -Duration 25 `
      -Title "Desert" -Out desert-compare.mp4
#>
param(
    [Parameter(Mandatory)] [string] $Original,
    [Parameter(Mandatory)] [string] $Remake,
    [double] $OriginalStart = 0,
    [double] $RemakeStart = 0,
    [double] $Duration = 20,
    [string] $Title = "",
    [ValidateSet("remake", "original", "mix")] [string] $Audio = "remake",
    [Parameter(Mandatory)] [string] $Out
)

$ErrorActionPreference = "Stop"
$font = "C\:/Windows/Fonts/arialbd.ttf"
$label = "fontfile='$font':fontcolor=white:fontsize=54:y=105"
$fade = [math]::Max(0, $Duration - 0.6)

$panel = "scale=960:720:force_original_aspect_ratio=increase,crop=960:720,setsar=1,fps=60"
$v = "[0:v]$panel[a];[1:v]$panel[b];" +
     "[a][b]hstack=inputs=2,pad=1920:1080:0:180:black," +
     "drawtext=$label`:text='1998':x=480-tw/2," +
     "drawtext=$label`:text='Remake':x=1440-tw/2"
if ($Title) {
    $safe = $Title -replace "'", "" -replace ":", "\:"
    $v += ",drawtext=fontfile='$font':fontcolor=white@0.85:fontsize=44:x=(w-tw)/2:y=945:text='$safe'"
}
$v += ",fade=t=in:st=0:d=0.5,fade=t=out:st=$($fade):d=0.6[v]"

switch ($Audio) {
    "remake"   { $a = "[1:a]afade=t=in:d=0.5,afade=t=out:st=$($fade):d=0.6[aout]" }
    "original" { $a = "[0:a]afade=t=in:d=0.5,afade=t=out:st=$($fade):d=0.6[aout]" }
    "mix"      { $a = "[0:a][1:a]amix=inputs=2:normalize=1,afade=t=in:d=0.5,afade=t=out:st=$($fade):d=0.6[aout]" }
}

ffmpeg -hide_banner -y `
    -ss $OriginalStart -t $Duration -i $Original `
    -ss $RemakeStart -t $Duration -i $Remake `
    -filter_complex "$v;$a" -map "[v]" -map "[aout]" `
    -c:v libx264 -preset slow -crf 18 -pix_fmt yuv420p -r 60 `
    -c:a aac -b:a 192k -movflags +faststart -t $Duration $Out
if ($LASTEXITCODE -ne 0) { throw "ffmpeg failed" }
Write-Host "Wrote $Out"
