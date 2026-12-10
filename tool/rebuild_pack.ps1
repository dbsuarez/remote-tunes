<#
  Rebuilds the song pack from a folder of numbered songs ("000145 - Title - Artist.mid") and checks it.

    .\rebuild_pack.ps1                                   the main pack:  E:\temp\songbook_src -> E:\temp\songpack_new\songs.rtidx + songs.rtpack
    .\rebuild_pack.ps1 -Push                             ... and copies it to the phone (RemoteTunes/DATA)
    .\rebuild_pack.ps1 -Source D:\party -Name party -Push   a small pack of your own: party.rtidx + party.rtpack -> RemoteTunes/MyPacks

  The numbers come from the file names, so give a small pack numbers that the main pack does not use (the main pack goes up to 111871).
  Needs Dart (it is with Flutter) and, for -Push, the phone plugged in with USB debugging on.
#>
param(
  [string]$Source = 'E:\temp\songbook_src',
  [string]$Out = 'E:\temp\songpack_new',
  [string]$Name = 'songs',
  [string]$Repo = '',
  [switch]$Push
)
$ErrorActionPreference = 'Stop'
if (-not $Repo) {
  $here = Split-Path -Parent $MyInvocation.MyCommand.Path
  if (Test-Path (Join-Path (Split-Path -Parent $here) 'pubspec.yaml')) { $Repo = Split-Path -Parent $here } else { $Repo = 'D:\Development\remote_tunes' }
}
if (-not (Test-Path $Source)) { throw "The songs folder is not there: $Source" }
if (-not (Test-Path (Join-Path $Repo 'pubspec.yaml'))) { throw "The RemoteTunes project is not at $Repo (use -Repo)" }
Push-Location $Repo
try {
  Write-Host "Building $Name from $Source ..." -ForegroundColor Cyan
  if ($Name -eq 'songs') { dart run tool/build_song_pack.dart $Source $Out } else { dart run tool/build_song_pack.dart $Source $Out $Name }
  if ($LASTEXITCODE -ne 0) { throw 'The build failed.' }
  Write-Host 'Checking it ...' -ForegroundColor Cyan
  dart run tool/verify_song_pack.dart $Out $Name
  if ($LASTEXITCODE -ne 0) { throw 'The check failed.' }
} finally { Pop-Location }
if ($Push) {
  $adb = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
  $dir = if ($Name -eq 'songs') { '/storage/emulated/0/RemoteTunes/DATA' } else { '/storage/emulated/0/RemoteTunes/MyPacks' }
  $env:MSYS_NO_PATHCONV = '1'
  Write-Host "Copying to the phone ($dir) ..." -ForegroundColor Cyan
  & $adb shell "mkdir -p $dir"
  & $adb push (Join-Path $Out "$Name.rtpack") "$dir/$Name.rtpack.new"
  & $adb push (Join-Path $Out "$Name.rtidx") "$dir/$Name.rtidx.new"
  & $adb shell "cd $dir && mv -f $Name.rtpack.new $Name.rtpack && mv -f $Name.rtidx.new $Name.rtidx"
  if ($LASTEXITCODE -ne 0) { throw 'Copying to the phone failed.' }
}
Write-Host "Done: $Out\$Name.rtidx and $Name.rtpack" -ForegroundColor Green
