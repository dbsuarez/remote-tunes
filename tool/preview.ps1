# Builds the app and installs it on the phone that is plugged in, to try a change before it is tagged.
#
#   powershell -File tool\preview.ps1                  opens the Party icon after installing
#   powershell -File tool\preview.ps1 -Open app        the RemoteTunes icon (also: ambience, none)
#
# The preview gets the version name and number the phone has now (so Android accepts it over the app that is
# there) and keeps its data. The next GitHub release has a higher number and updates it as usual.
# Signed with this computer's key, the same one the releases are signed with (tool\export_signing_key.ps1).
param([ValidateSet('party', 'app', 'ambience', 'none')][string]$Open = 'party')
$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..')
$adb = Join-Path $env:LOCALAPPDATA 'Android\Sdk\platform-tools\adb.exe'
$package = 'com.remotetunes.remote_tunes'

# Build helpers left running by an earlier build (one that was stopped or cut off keeps them) hold gigabytes; enough of
# them and the next build runs out of memory. Stop them before building and again after, whatever happens, and remove the
# crash logs they leave.
function Stop-BuildHelpers {
  Push-Location android
  try { & .\gradlew.bat --stop --quiet 2>$null | Out-Null } catch {} finally { Pop-Location }
  Get-CimInstance Win32_Process -Filter "Name='java.exe'" | Where-Object { $_.CommandLine -match 'KotlinCompileDaemon|GradleDaemon' } |
    ForEach-Object { try { Stop-Process -Id $_.ProcessId -Force -ErrorAction Stop } catch {} }
  Remove-Item 'android\hs_err_pid*.log' -Force -ErrorAction SilentlyContinue
}

$devices = & $adb devices | Select-String -Pattern "`tdevice$"
if (-not $devices) { throw 'No phone found: plug it in, unlock it and allow USB debugging.' }

# The phone's version code is the build number plus 2000 for the 64-bit ARM APK.
$number = 1
$info = & $adb shell dumpsys package $package | Select-String -Pattern 'versionCode=(\d+)'
if ($info) {
  $code = [int]$info.Matches[0].Groups[1].Value
  if ($code -gt 2000) { $number = $code - 2000 }
}
$name = (& $adb shell dumpsys package $package | Select-String -Pattern 'versionName=(\S+)' | Select-Object -First 1)
# The preview keeps the phone's real version name: the app's own updater compares names, and a name that is
# not a version number (like 'preview') would stop it from ever offering a GitHub release.
$versionName = $name.Matches[0].Groups[1].Value
# An older preview may have left the name 'preview' on the phone: then the latest release's name is used instead.
if ($versionName -notmatch '^\d+\.\d+\.\d+') {
  $tag = (git tag --sort=-v:refname | Select-Object -First 1)
  if ($tag) { $versionName = $tag.TrimStart('v') }
}
Write-Host "Phone has build number $number ($($name.Matches[0].Groups[1].Value)); the preview gets the same number."

# The page the phone serves to a computer.
& (Join-Path $PSScriptRoot 'build_web_player.ps1')

$defines = @()
if (Test-Path 'docs\jamendo.json') { $defines += '--dart-define-from-file=docs\jamendo.json' }
Stop-BuildHelpers
try {
  fvm flutter build apk --release --split-per-abi --target-platform android-arm64 `
    "--build-name=$versionName" "--build-number=$number" @defines
  $built = $LASTEXITCODE
} finally {
  Stop-BuildHelpers
}
if ($built -ne 0) { throw 'The build failed.' }

$apk = 'build\app\outputs\flutter-apk\app-arm64-v8a-release.apk'
& $adb install -r $apk
if ($LASTEXITCODE -ne 0) { throw 'The install failed (a different signing key needs the app removed first, which loses its data).' }
# One icon by name: "monkey" took any of the app's three launcher icons, so a preview opened Ambience as often as not.
$icon = @{ party = '.PartyIcon'; app = '.MainActivity'; ambience = '.AmbienceIcon' }[$Open]
if ($icon) {
  & $adb shell am start -n "$package/$icon" | Out-Null
  Write-Host "Installed and opened on the phone ($Open)."
} else {
  Write-Host 'Installed on the phone.'
}
