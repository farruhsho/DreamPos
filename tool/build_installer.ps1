# Builds the Windows installer (SA ПР-130) from the release build:
#   flutter build windows --release
#   powershell -File tool/build_installer.ps1
# Output: build/installer/DreamPOS-setup-<version>.exe and its SHA-256 and size
# (the values of an appcast.json entry; lib/modules/m22_data/domain/update_manifest.dart).
# Needs Inno Setup 6 (ISCC.exe). The installer is not code-signed yet (РВ-10).
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot

$line = Select-String -Path (Join-Path $root 'pubspec.yaml') -Pattern '^version:\s*(\d+\.\d+\.\d+)\+(\d+)' | Select-Object -First 1
if (-not $line) { throw 'pubspec.yaml: version: X.Y.Z+B not found' }
$version = $line.Matches[0].Groups[1].Value
$build = $line.Matches[0].Groups[2].Value

$release = Join-Path $root 'build\windows\x64\runner\Release'
if (-not (Test-Path (Join-Path $release 'dreampos.exe'))) { throw "No release build in $release (run flutter build windows --release)" }

$iscc = @(
  "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe",
  "$env:ProgramFiles\Inno Setup 6\ISCC.exe",
  "$env:LOCALAPPDATA\Programs\Inno Setup 6\ISCC.exe"
) | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
if (-not $iscc) { throw 'Inno Setup 6 (ISCC.exe) not found' }

$out = Join-Path $root 'build\installer'
& $iscc /Q "/DAppVersion=$version" "/DAppBuild=$build" "/DSourceDir=$release" "/DOutputDir=$out" (Join-Path $root 'installer\dreampos.iss')
if ($LASTEXITCODE -ne 0) { throw "ISCC failed ($LASTEXITCODE)" }

$exe = Join-Path $out "DreamPOS-setup-$version.exe"
$hash = (Get-FileHash -Algorithm SHA256 $exe).Hash.ToLower()
$size = (Get-Item $exe).Length
Write-Output "installer: $exe"
Write-Output "version:   $version+$build"
Write-Output "sha256:    $hash"
Write-Output "size:      $size"
