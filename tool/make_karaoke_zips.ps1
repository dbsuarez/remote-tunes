<#
  Makes the karaoke zips to give to friends (in the app: Karaoke > menu > Add karaoke files). The source folder is only read.

    .\make_karaoke_zips.ps1                all of them: E:\temp\RemoteTunes -> E:\temp\RemoteTunes zips
    .\make_karaoke_zips.ps1 -Dlc dlc_02    only one small pack of MyPacks, as karaoke_dlc_02.zip

  karaoke_basic.zip       what everyone needs: the songs, all of MyPacks, one soundfont, pictures, fonts, numbers and score sounds
  karaoke_videos.zip      the background videos
  karaoke_soundfonts.zip  the other soundfonts

  A zip must stay under 4 GB (the app cannot read a larger one).
#>
param(
  [string]$Source = 'E:\temp\RemoteTunes',
  [string]$Out = 'E:\temp\RemoteTunes zips',
  [string]$Soundfont = 'SAM2634 (Encore Karaoke).sf3',
  [string]$Dlc = ''
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
if (-not (Test-Path -LiteralPath $Source)) { throw "The folder is not there: $Source" }
$Source = (Resolve-Path -LiteralPath $Source).Path.TrimEnd('\')
New-Item -ItemType Directory -Force -Path $Out | Out-Null
$Out = (Resolve-Path -LiteralPath $Out).Path

# The files of one folder of the source.
function Get-Part([string]$Folder) {
  $dir = Join-Path $Source $Folder
  if (Test-Path -LiteralPath $dir) { Get-ChildItem -LiteralPath $dir -Recurse -File | Where-Object { $_.Name -notin 'Thumbs.db', 'desktop.ini' } }
}

function New-KaraokeZip([string]$Name, $Files) {
  $Files = @($Files | Where-Object { $_ })
  if ($Files.Count -eq 0) { Write-Host "${Name}: nothing to put in it, left out." -ForegroundColor Yellow; return }
  $total = ($Files | Measure-Object Length -Sum).Sum
  if ($total -ge 4000MB) { throw "$Name would be over 4 GB. Take something out." }
  Write-Host ("{0}: {1} files, {2:N0} MB ..." -f $Name, $Files.Count, ($total / 1MB)) -ForegroundColor Cyan
  $to = Join-Path $Out $Name
  $part = "$to.part"
  if (Test-Path -LiteralPath $part) { Remove-Item -LiteralPath $part }
  $zip = [IO.Compression.ZipFile]::Open($part, 'Create')
  try {
    foreach ($f in $Files) {
      $inside = $f.FullName.Substring($Source.Length + 1).Replace('\', '/')
      # Songs, videos, music and .sf3 are squeezed already; only .sf2 and fonts get smaller.
      $level = if ($f.Extension -in '.sf2', '.ttf', '.otf') { 'Optimal' } else { 'NoCompression' }
      [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $f.FullName, $inside, [IO.Compression.CompressionLevel]$level) | Out-Null
    }
  } finally { $zip.Dispose() }
  Move-Item -LiteralPath $part -Destination $to -Force
  Write-Host ("   {0} ({1:N0} MB)" -f $to, ((Get-Item -LiteralPath $to).Length / 1MB)) -ForegroundColor Green
}

if ($Dlc) {
  $files = @(Get-Part 'MyPacks' | Where-Object { $_.BaseName -eq $Dlc -and $_.Extension -in '.rtidx', '.rtpack' })
  if ($files.Count -ne 2) { throw "MyPacks needs both $Dlc.rtidx and $Dlc.rtpack" }
  New-KaraokeZip "karaoke_$Dlc.zip" $files
  return
}
$fonts = @(Get-Part 'SF')
$first = @($fonts | Where-Object { $_.Name -eq $Soundfont })
if ($first.Count -eq 0) { throw "The soundfont for the basic zip is not in SF: $Soundfont" }
$basic = @('DATA', 'MyPacks', 'BGP', 'Fonts', 'Score', 'Applause', 'Vocal Numbers' | ForEach-Object { Get-Part $_ }) + $first
New-KaraokeZip 'karaoke_basic.zip' $basic
New-KaraokeZip 'karaoke_videos.zip' (Get-Part 'BGV')
New-KaraokeZip 'karaoke_soundfonts.zip' ($fonts | Where-Object { $_.Name -ne $Soundfont })
