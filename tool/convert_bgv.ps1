# Converts background videos a phone cannot play (DVD-style .vob and .mpg/.mpeg: MPEG-2 video, which almost no
# phone can decode) into H.264 .mp4 files, keeping the folders. The originals are not touched.
#
#   powershell -File tool\convert_bgv.ps1 -From "E:\_torrent\LaSing\BGV PLATINUM" -To "E:\temp\bgv_mp4"
#
# Then copy the result into RemoteTunes/BGV on the phone. Needs ffmpeg on the PATH.
param(
  [Parameter(Mandatory = $true)][string]$From,
  [Parameter(Mandatory = $true)][string]$To
)
$ErrorActionPreference = 'Stop'
$from = (Resolve-Path $From).Path.TrimEnd('\')
$files = Get-ChildItem -LiteralPath $from -Recurse -File | Where-Object { $_.Extension -in '.vob', '.mpg', '.mpeg' }
$n = 0
foreach ($f in $files) {
  $n++
  $rel = $f.FullName.Substring($from.Length).TrimStart('\')
  $out = Join-Path $To ([IO.Path]::ChangeExtension($rel, '.mp4'))
  New-Item -ItemType Directory -Force -Path (Split-Path $out) | Out-Null
  if (Test-Path -LiteralPath $out) { Write-Host "[$n/$($files.Count)] already there: $rel"; continue }
  Write-Host "[$n/$($files.Count)] $rel"
  # No sound (a background has none), square pixels, a size and rate every phone handles, quick start.
  ffmpeg -v error -y -i $f.FullName -an -vf 'yadif=deint=interlaced,scale=-2:480' -c:v libx264 -preset medium -crf 24 -pix_fmt yuv420p -movflags +faststart $out
  if ($LASTEXITCODE -ne 0) { Write-Warning "failed: $rel"; Remove-Item -LiteralPath $out -ErrorAction SilentlyContinue }
}
Write-Host "Done. Copy the folders in $To to RemoteTunes/BGV on the phone."
