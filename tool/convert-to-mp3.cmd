<# :
@echo off
rem Drop this file into a folder and double-click it: the m4a, opus, aac and wma files in that folder (and the folders
rem inside it) become mp3. Needs ffmpeg. The originals go to the Recycle Bin once their mp3 is complete.
set "SELF=%~f0"
powershell -NoProfile -ExecutionPolicy Bypass -Command "Invoke-Expression ([IO.File]::ReadAllText($env:SELF, [Text.Encoding]::UTF8))"
echo.
pause
exit /b
#>

if (-not (Get-Command ffmpeg -ErrorAction SilentlyContinue) -or -not (Get-Command ffprobe -ErrorAction SilentlyContinue)) {
    Write-Host 'ffmpeg was not found. Install it, then run this again.' -ForegroundColor Red
    return
}
Add-Type -AssemblyName Microsoft.VisualBasic

$root = Split-Path -Parent $env:SELF
$files = @(Get-ChildItem -LiteralPath $root -Recurse -File | Where-Object { $_.Extension -in '.m4a', '.opus', '.aac', '.wma' })
Write-Host "Folder: $root"
Write-Host "To convert: $($files.Count)"

function Get-Seconds($path) {
    $said = ffprobe -v error -show_entries format=duration -of csv=p=0 $path
    $n = 0.0
    [void][double]::TryParse("$said", [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$n)
    return $n
}

$done = 0
$kept = @()
$i = 0
foreach ($f in $files) {
    $i++
    Write-Host "[$i/$($files.Count)] $($f.Name)"
    $mp3 = [IO.Path]::ChangeExtension($f.FullName, '.mp3')
    if (Test-Path -LiteralPath $mp3) {
        $kept += "$($f.Name)  - an mp3 of that name is already there"
        continue
    }
    # Written under another name first, so a window closed half way leaves no half song that looks finished.
    $tmp = "$mp3.converting.mp3"
    if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force }
    # In an opus file the title and artist belong to the sound itself, so they are taken from there.
    $tags = if ($f.Extension -eq '.opus') { @('-map_metadata', '0:s:a:0') } else { @() }
    ffmpeg -hide_banner -loglevel error -nostdin -i $f.FullName -map 0:a:0 -map '0:v?' $tags -c:a libmp3lame -q:a 0 -c:v copy -id3v2_version 3 $tmp
    $failed = $LASTEXITCODE -ne 0
    $before = Get-Seconds $f.FullName
    $after = if ($failed) { 0 } else { Get-Seconds $tmp }
    if ($failed -or $after -le 0 -or ($before -gt 0 -and [math]::Abs($before - $after) -gt 1)) {
        if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force }
        $kept += "$($f.Name)  - could not be converted completely"
        continue
    }
    Move-Item -LiteralPath $tmp -Destination $mp3
    $done++
    try {
        [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($f.FullName, 'OnlyErrorDialogs', 'SendToRecycleBin')
    } catch {
        $kept += "$($f.Name)  - converted, but another program has it open, so it was not removed"
    }
}

Write-Host ''
Write-Host "Converted: $done" -ForegroundColor Green
if ($kept.Count -gt 0) {
    Write-Host "Originals kept: $($kept.Count)" -ForegroundColor Yellow
    $kept | ForEach-Object { Write-Host "  $_" }
}
$unfinished = @(Get-ChildItem -LiteralPath $root -Recurse -File -Filter *.part)
if ($unfinished.Count -gt 0) {
    Write-Host "Unfinished downloads (left alone): $($unfinished.Count)" -ForegroundColor Yellow
    $unfinished | ForEach-Object { Write-Host "  $($_.Name)" }
}
