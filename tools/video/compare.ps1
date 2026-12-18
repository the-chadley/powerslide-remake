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
    [string] $LeftLabel = "1998",
    [string] $RightLabel = "Remake",
    # crop: 4:3 panels (the 1998 game is 4:3). wide: two 16:9 panels, nothing cut off.
    # split: one full frame, left half from the first clip and right half from the
    # second, for two recordings of the same race (record_remake.ps1 -Look classic).
    # native: each at its own shape (4:3 next to 16:9), same height, nothing cut off.
    [ValidateSet("crop", "wide", "split", "native")] [string] $Layout = "crop",
    [ValidateSet("remake", "original", "mix")] [string] $Audio = "remake",
    [Parameter(Mandatory)] [string] $Out
)

$ErrorActionPreference = "Stop"
$font = "C\:/Windows/Fonts/arialbd.ttf"
function Clean([string] $t) { ($t -replace "'", "") -replace ":", "\:" }
$l1 = Clean $LeftLabel
$l2 = Clean $RightLabel
$safe = Clean $Title
$fade = [math]::Max(0, $Duration - 0.6)

if ($Layout -eq "split") {
    $full = "scale=1920:1080:force_original_aspect_ratio=increase,crop=1920:1080,setsar=1,fps=60"
    $box = "box=1:boxcolor=black@0.5"
    $lab = "fontfile='$font':fontcolor=white:fontsize=46:y=28:$($box):boxborderw=14"
    $v = "[0:v]$full,crop=960:1080:0:0[a];[1:v]$full,crop=960:1080:960:0[b];" +
         "[a][b]hstack=inputs=2,drawbox=x=958:y=0:w=4:h=ih:color=white@0.9:t=fill," +
         "drawtext=$($lab):text='$l1':x=480-tw/2,drawtext=$($lab):text='$l2':x=1440-tw/2"
    if ($Title) {
        $v += ",drawtext=fontfile='$font':fontcolor=white:fontsize=40:x=(w-tw)/2:y=h-150:$($box):boxborderw=12:text='$safe'"
    }
} elseif ($Layout -eq "native") {
    # 1440 + 1920 wide at 1080 high, scaled to fit 1920 across.
    $h = 616; $w1 = 820; $w2 = 1096; $gap = 4
    $top = [int]((1080 - $h) / 2)
    $lab = "fontfile='$font':fontcolor=white:fontsize=50:y=$($top - 72)"
    $v = "[0:v]scale=$($w1):$($h):force_original_aspect_ratio=increase,crop=$($w1):$($h),setsar=1,fps=60[a];" +
         "[1:v]scale=$($w2):$($h):force_original_aspect_ratio=increase,crop=$($w2):$($h),setsar=1,fps=60[b];" +
         "[a]pad=$($w1 + $gap):$($h):0:0:black[a2];[a2][b]hstack=inputs=2,pad=1920:1080:0:$($top):black," +
         "drawtext=$($lab):text='$l1':x=$([int]($w1 / 2))-tw/2," +
         "drawtext=$($lab):text='$l2':x=$([int]($w1 + $gap + $w2 / 2))-tw/2"
    if ($Title) {
        $v += ",drawtext=fontfile='$font':fontcolor=white@0.85:fontsize=44:x=(w-tw)/2:y=$($top + $h + 40):text='$safe'"
    }
} else {
    $ph = if ($Layout -eq "crop") { 720 } else { 540 }
    $top = (1080 - $ph) / 2
    $lab = "fontfile='$font':fontcolor=white:fontsize=54:y=$($top - 75)"
    $panel = "scale=960:$($ph):force_original_aspect_ratio=increase,crop=960:$($ph),setsar=1,fps=60"
    $v = "[0:v]$panel[a];[1:v]$panel[b];" +
         "[a][b]hstack=inputs=2,pad=1920:1080:0:$($top):black," +
         "drawtext=$($lab):text='$l1':x=480-tw/2,drawtext=$($lab):text='$l2':x=1440-tw/2"
    if ($Title) {
        $v += ",drawtext=fontfile='$font':fontcolor=white@0.85:fontsize=44:x=(w-tw)/2:y=$($top + $ph + 45):text='$safe'"
    }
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
