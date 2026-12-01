# Publishes a new PaisaPilot version.
#   GitHub APK (sideloaded phones):  .\tool\release.ps1 -Version 1.2.0 -Notes "What changed"
#   Google Play bundle:              .\tool\release.ps1 -Version 1.2.0 -Play
# Needs: Flutter, git (repo pushed to GitHub), GitHub CLI (gh auth login) for
# GitHub releases, and android/key.properties from tool\setup_android.ps1.
param(
  [Parameter(Mandatory = $true)][string]$Version,
  [string]$Notes = "Improvements and fixes.",
  [switch]$Play
)
$ErrorActionPreference = "Stop"
Set-Location (Join-Path $PSScriptRoot "..")

# UTF-8 (no BOM) file helpers that work the same in Windows PowerShell 5 and PowerShell 7
function Read-Text($p) { [IO.File]::ReadAllText((Resolve-Path $p).Path) }
function Write-Text($p, $t) { [IO.File]::WriteAllText((Join-Path (Get-Location) $p), $t) }

if ($Version -notmatch '^\d+\.\d+\.\d+$') { throw "Version must look like 1.2.0" }
if (!(Test-Path android/key.properties)) {
  throw "android/key.properties missing. Run .\tool\setup_android.ps1 first so releases are signed with your upload key."
}

# 1. Bump pubspec version (+ build number) and the in-app version
$pub = Read-Text pubspec.yaml
if ($pub -notmatch 'version:\s*([\d\.]+)\+(\d+)') { throw "No version line in pubspec.yaml" }
$build = [int]$Matches[2] + 1
$pub = $pub -replace 'version:\s*[\d\.]+\+\d+', "version: $Version+$build"
Write-Text pubspec.yaml $pub
$cfg = Read-Text lib/config.dart
$cfg = $cfg -replace "kAppVersion = '[^']*'", "kAppVersion = '$Version'"
Write-Text lib/config.dart $cfg

# 2. Bundle the current tax rules into the app as its offline default
$rules = (Read-Text rules/tax_rules.json).TrimEnd()
$rd = Read-Text lib/rules.dart
$i = $rd.IndexOf("r'''")
$j = $rd.LastIndexOf("''';")
$rd = $rd.Substring(0, $i + 4) + "`n" + $rules + "`n" + $rd.Substring($j)
Write-Text lib/rules.dart $rd

# 3. Test and build
flutter test
if ($LASTEXITCODE -ne 0) { throw "Tests failed - nothing released." }
if ($Play) {
  flutter build appbundle --release --dart-define=CHANNEL=play
  if ($LASTEXITCODE -ne 0) { throw "Build failed." }
  New-Item -ItemType Directory -Force dist | Out-Null
  $aab = "dist/paisapilot-$Version.aab"
  Copy-Item build/app/outputs/bundle/release/app-release.aab $aab -Force
  git add -A
  git commit -m "Play release v$Version"
  git push
  Write-Host ""
  Write-Host "Built $aab"
  Write-Host "Upload it in Play Console > Test and release > Internal testing > Create new release."
  exit 0
}

flutter build apk --release
if ($LASTEXITCODE -ne 0) { throw "Build failed - nothing released." }

# 4. Commit, push and publish the release with the APK attached
$apk = "paisapilot-$Version.apk"
Copy-Item build/app/outputs/flutter-apk/app-release.apk $apk -Force
git add -A
git commit -m "Release v$Version"
git push
gh release create "v$Version" $apk --title "PaisaPilot $Version" --notes $Notes
if ($LASTEXITCODE -ne 0) { throw "gh release failed" }
Remove-Item $apk
Write-Host "Released v$Version. Phones see it on next launch, or via Settings > Check for app update."
