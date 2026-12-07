# Builds the web player and packs it into the app, so "Play on a computer" has a page to serve.
$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..')
fvm flutter build web -t lib/main_web.dart --release --no-web-resources-cdn
if ($LASTEXITCODE -ne 0) { throw 'The web build failed.' }
fvm dart run tool/pack_web_player.dart
if ($LASTEXITCODE -ne 0) { throw 'Packing the web player failed.' }
