# One-time Android setup for PaisaPilot (Windows PowerShell).
# Run AFTER:  flutter create . --org com.yourname --project-name paisapilot --platforms android
#
# It:
#   1. creates your release (upload) signing key outside the project folder
#   2. writes android/key.properties (git-ignored) pointing at it
#   3. makes release builds use that key and target Android 16 (API 36)
#   4. adds internet access + browser-link permission and the app name
#   5. sets up payday reminders (API 37, desugaring, boot receiver, icon)
# Safe to re-run: steps already done are skipped.
$ErrorActionPreference = "Stop"
Set-Location (Join-Path $PSScriptRoot "..")

# UTF-8 (no BOM) file helpers that work the same in Windows PowerShell 5 and PowerShell 7
function Read-Text($p) { [IO.File]::ReadAllText((Resolve-Path $p).Path) }
function Write-Text($p, $t) { [IO.File]::WriteAllText((Join-Path (Get-Location) $p), $t) }

$gradle = "android/app/build.gradle.kts"
$manifest = "android/app/src/main/AndroidManifest.xml"
if (!(Test-Path $gradle)) {
  throw "$gradle not found. Run 'flutter create . --org com.yourname --project-name paisapilot --platforms android' first (Flutter 3.29 or newer)."
}

# ---------------------------------------------------------------- 1. signing key
$keystore = Join-Path $HOME "paisapilot-upload.jks"
$props = "android/key.properties"
if (!(Test-Path $props)) {
  if (Test-Path $keystore) {
    Write-Host "Found existing key at $keystore"
    $sec = Read-Host "Enter that key's password" -AsSecureString
  } else {
    $keytool = (Get-Command keytool -ErrorAction SilentlyContinue).Source
    if (!$keytool) {
      foreach ($p in @(
          "$env:ProgramFiles\Android\Android Studio\jbr\bin\keytool.exe",
          "$env:LOCALAPPDATA\Programs\Android Studio\jbr\bin\keytool.exe",
          "$env:ProgramFiles\Android\Android Studio\jre\bin\keytool.exe")) {
        if (Test-Path $p) { $keytool = $p; break }
      }
    }
    if (!$keytool) { throw "keytool not found. Install Android Studio (it includes Java), then re-run." }
    Write-Host "Creating your upload key at $keystore"
    Write-Host "Choose a password (at least 6 characters). WRITE IT DOWN - you need it for every release."
    $sec = Read-Host "Key password" -AsSecureString
    $sec2 = Read-Host "Repeat password" -AsSecureString
    $a = [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec))
    $b = [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec2))
    if ($a -ne $b) { throw "Passwords did not match." }
    if ($a.Length -lt 6) { throw "Password must be at least 6 characters." }
    & $keytool -genkeypair -v -keystore $keystore -storetype JKS -keyalg RSA -keysize 2048 `
      -validity 10000 -alias upload -storepass $a -keypass $a -dname "CN=PaisaPilot, O=Personal, C=AU"
    if ($LASTEXITCODE -ne 0) { throw "keytool failed." }
  }
  $pw = [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec))
  $ksPath = $keystore -replace '\\', '/'
  @"
storePassword=$pw
keyPassword=$pw
keyAlias=upload
storeFile=$ksPath
"@ | Set-Content $props -Encoding ASCII
  Write-Host "Wrote $props (never commit this file)."
} else {
  Write-Host "$props already exists - keeping it."
}

# ------------------------------------------------------------ 2. gradle signing
$t = Read-Text $gradle
if ($t -notmatch 'keystoreProperties') {
  $t = "import java.io.FileInputStream`nimport java.util.Properties`n`n" + $t
  $m = [regex]::Match($t, '(?s)plugins\s*\{.*?\n\}')
  if (!$m.Success) { throw "Could not find the plugins block in $gradle" }
  $loader = @'


val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}
'@
  $t = $t.Insert($m.Index + $m.Length, $loader)

  $signing = @'
    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties["keyAlias"] as String?
            keyPassword = keystoreProperties["keyPassword"] as String?
            storeFile = keystoreProperties["storeFile"]?.let { file(it) }
            storePassword = keystoreProperties["storePassword"] as String?
        }
    }

    buildTypes {
'@
  $i = $t.IndexOf("    buildTypes {")
  if ($i -lt 0) { throw "Could not find 'buildTypes {' in $gradle" }
  $t = $t.Remove($i, "    buildTypes {".Length).Insert($i, $signing)

  $old = 'signingConfig = signingConfigs.getByName("debug")'
  $new = 'signingConfig = if (keystorePropertiesFile.exists()) signingConfigs.getByName("release") else signingConfigs.getByName("debug")'
  if ($t.Contains($old)) { $t = $t.Replace($old, $new) } else { Write-Warning "Release signingConfig line not found; check $gradle by hand." }
  Write-Host "Release builds now use your upload key."
}
# Google Play requires targeting Android 16 (API 36) from 31 Aug 2026.
$t = $t.Replace("targetSdk = flutter.targetSdkVersion", "targetSdk = maxOf(flutter.targetSdkVersion, 36)")
# Payday reminders (flutter_local_notifications) need API 37 and Java library desugaring.
$t = $t.Replace("compileSdk = flutter.compileSdkVersion", "compileSdk = maxOf(flutter.compileSdkVersion, 37)")
$t = $t.Replace("compileSdk = maxOf(flutter.compileSdkVersion, 36)", "compileSdk = maxOf(flutter.compileSdkVersion, 37)")
if (-not $t.Contains("isCoreLibraryDesugaringEnabled")) {
  $i = $t.IndexOf("compileOptions {")
  if ($i -lt 0) { throw "Could not find 'compileOptions {' in $gradle" }
  $t = $t.Insert($i + "compileOptions {".Length, "`n        isCoreLibraryDesugaringEnabled = true")
}
if (-not $t.Contains("desugar_jdk_libs")) {
  $deps = @'
dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
'@
  $t = $t.TrimEnd() + "`n`n" + $deps.Trim() + "`n"
}
Write-Text $gradle $t

# ------------------------------------------------------------------ 3. manifest
$x = Read-Text $manifest
if ($x -notmatch 'android.permission.INTERNET') {
  $add = @'
    <uses-permission android:name="android.permission.INTERNET"/>
    <queries>
        <intent>
            <action android:name="android.intent.action.VIEW" />
            <data android:scheme="https" />
        </intent>
    </queries>
'@
  $i = $x.IndexOf("<application")
  $x = $x.Insert($i, $add.TrimStart() + "`n    ")
  Write-Host "Added internet permission and browser-link query."
}
# Payday reminders: re-scheduled after a reboot or an app update.
if (-not $x.Contains("RECEIVE_BOOT_COMPLETED")) {
  $i = $x.IndexOf("<application")
  $x = $x.Insert($i, '<uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>' + "`n    ")
}
if (-not $x.Contains("ScheduledNotificationReceiver")) {
  $receivers = @'
<receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver" />
        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED"/>
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
                <action android:name="android.intent.action.QUICKBOOT_POWERON" />
                <action android:name="com.htc.intent.action.QUICKBOOT_POWERON"/>
            </intent-filter>
        </receiver>
'@
  $i = $x.LastIndexOf("</application>")
  $x = $x.Insert($i, "    " + $receivers.Trim() + "`n    ")
  Write-Host "Added payday reminder receivers."
}
$x = $x.Replace('android:label="paisapilot"', 'android:label="PaisaPilot"')
# Security: the data file is encrypted with a key in the Android Keystore,
# which cloud backup can't restore, so keep app data out of cloud backup.
if (-not $x.Contains("android:allowBackup")) {
  $i = $x.IndexOf("<application") + "<application".Length
  $x = $x.Insert($i, "`n        android:allowBackup=`"false`"`n        android:fullBackupContent=`"false`"")
}
Write-Text $manifest $x

# App lock (local_auth) needs a FragmentActivity.
foreach ($f in Get-ChildItem "android/app/src/main/kotlin" -Recurse -Filter MainActivity.kt) {
  $k = [IO.File]::ReadAllText($f.FullName)
  $k = $k.Replace("import io.flutter.embedding.android.FlutterActivity", "import io.flutter.embedding.android.FlutterFragmentActivity")
  $k = $k.Replace(": FlutterActivity()", ": FlutterFragmentActivity()")
  [IO.File]::WriteAllText($f.FullName, $k)
}

# ------------------------------------------------- 4. reminder icon (+ keep rule)
$src = (Resolve-Path "tool/android/res").Path
foreach ($f in Get-ChildItem $src -Recurse -File) {
  $dest = Join-Path "android/app/src/main/res" $f.FullName.Substring($src.Length + 1)
  New-Item -ItemType Directory -Force -Path (Split-Path $dest) | Out-Null
  Copy-Item $f.FullName $dest -Force
}

Write-Host ""
Write-Host "Done. Next:"
Write-Host "  dart run flutter_launcher_icons     (app icon)"
Write-Host "  flutter test"
Write-Host "  flutter run                          (phone connected)"
Write-Host ""
Write-Host "BACK UP $keystore and its password (e.g. in a password manager)."
Write-Host "Without them you can never update the app on phones or Google Play."
