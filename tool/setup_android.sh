#!/usr/bin/env bash
# One-time Android setup for PaisaPilot (macOS/Linux). See setup_android.ps1 for details.
# Run AFTER: flutter create . --org com.yourname --project-name paisapilot --platforms android
set -euo pipefail
cd "$(dirname "$0")/.."
GRADLE=android/app/build.gradle.kts
MANIFEST=android/app/src/main/AndroidManifest.xml
[[ -f "$GRADLE" ]] || { echo "$GRADLE not found. Run flutter create first (Flutter 3.29+)."; exit 1; }

KEYSTORE="$HOME/paisapilot-upload.jks"
PROPS=android/key.properties
if [[ ! -f "$PROPS" ]]; then
  if [[ ! -f "$KEYSTORE" ]]; then
    KEYTOOL=$(command -v keytool || true)
    [[ -z "$KEYTOOL" && -x "/Applications/Android Studio.app/Contents/jbr/Contents/Home/bin/keytool" ]] && \
      KEYTOOL="/Applications/Android Studio.app/Contents/jbr/Contents/Home/bin/keytool"
    [[ -n "$KEYTOOL" ]] || { echo "keytool not found. Install Android Studio, then re-run."; exit 1; }
    echo "Creating your upload key at $KEYSTORE. Choose a password (6+ chars) and WRITE IT DOWN."
    read -rsp "Key password: " PW; echo
    read -rsp "Repeat password: " PW2; echo
    [[ "$PW" == "$PW2" ]] || { echo "Passwords did not match."; exit 1; }
    [[ ${#PW} -ge 6 ]] || { echo "Password must be at least 6 characters."; exit 1; }
    "$KEYTOOL" -genkeypair -v -keystore "$KEYSTORE" -storetype JKS -keyalg RSA -keysize 2048 \
      -validity 10000 -alias upload -storepass "$PW" -keypass "$PW" -dname "CN=PaisaPilot, O=Personal, C=AU"
  else
    echo "Found existing key at $KEYSTORE"
    read -rsp "Enter that key's password: " PW; echo
  fi
  printf 'storePassword=%s\nkeyPassword=%s\nkeyAlias=upload\nstoreFile=%s\n' "$PW" "$PW" "$KEYSTORE" > "$PROPS"
  echo "Wrote $PROPS (never commit this file)."
fi

python3 - "$GRADLE" "$MANIFEST" <<'PY'
import re, sys
gradle, manifest = sys.argv[1], sys.argv[2]
t = open(gradle).read()
if 'keystoreProperties' not in t:
    t = "import java.io.FileInputStream\nimport java.util.Properties\n\n" + t
    m = re.search(r'plugins\s*\{.*?\n\}', t, re.S)
    t = t[:m.end()] + '''

val keystoreProperties = Properties()
val keystorePropertiesFile = rootProject.file("key.properties")
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}
''' + t[m.end():]
    t = t.replace("    buildTypes {", '''    signingConfigs {
        create("release") {
            keyAlias = keystoreProperties["keyAlias"] as String?
            keyPassword = keystoreProperties["keyPassword"] as String?
            storeFile = keystoreProperties["storeFile"]?.let { file(it) }
            storePassword = keystoreProperties["storePassword"] as String?
        }
    }

    buildTypes {''', 1)
    t = t.replace('signingConfig = signingConfigs.getByName("debug")',
                  'signingConfig = if (keystorePropertiesFile.exists()) signingConfigs.getByName("release") else signingConfigs.getByName("debug")')
t = t.replace("targetSdk = flutter.targetSdkVersion", "targetSdk = maxOf(flutter.targetSdkVersion, 36)")
# Payday reminders (flutter_local_notifications) need API 37 and Java library desugaring.
t = t.replace("compileSdk = flutter.compileSdkVersion", "compileSdk = maxOf(flutter.compileSdkVersion, 37)")
t = t.replace("compileSdk = maxOf(flutter.compileSdkVersion, 36)", "compileSdk = maxOf(flutter.compileSdkVersion, 37)")
if 'isCoreLibraryDesugaringEnabled' not in t:
    if 'compileOptions {' not in t:
        sys.exit("Could not find 'compileOptions {' in " + gradle)
    t = t.replace('compileOptions {', 'compileOptions {\n        isCoreLibraryDesugaringEnabled = true', 1)
if 'desugar_jdk_libs' not in t:
    t = t.rstrip() + '\n\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n}\n'
open(gradle, 'w').write(t)
x = open(manifest).read()
if 'android.permission.INTERNET' not in x:
    i = x.index('<application')
    x = x[:i] + '''<uses-permission android:name="android.permission.INTERNET"/>
    <queries>
        <intent>
            <action android:name="android.intent.action.VIEW" />
            <data android:scheme="https" />
        </intent>
    </queries>
    ''' + x[i:]
# Payday reminders: re-scheduled after a reboot or an app update.
if 'RECEIVE_BOOT_COMPLETED' not in x:
    i = x.index('<application')
    x = x[:i] + '<uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>\n    ' + x[i:]
if 'ScheduledNotificationReceiver' not in x:
    i = x.rindex('</application>')
    x = x[:i] + '''    <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver" />
        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED"/>
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
                <action android:name="android.intent.action.QUICKBOOT_POWERON" />
                <action android:name="com.htc.intent.action.QUICKBOOT_POWERON"/>
            </intent-filter>
        </receiver>
    ''' + x[i:]
x = x.replace('android:label="paisapilot"', 'android:label="PaisaPilot"')
# Security: the data file is encrypted with a key in the Android Keystore,
# which cloud backup can't restore, so keep app data out of cloud backup.
if 'android:allowBackup' not in x:
    x = x.replace('<application', '<application\n        android:allowBackup="false"\n        android:fullBackupContent="false"', 1)
open(manifest, 'w').write(x)
# App lock (local_auth) needs a FragmentActivity.
import glob
for f in glob.glob('android/app/src/main/kotlin/**/MainActivity.kt', recursive=True):
    k = open(f).read()
    k = k.replace('import io.flutter.embedding.android.FlutterActivity',
                  'import io.flutter.embedding.android.FlutterFragmentActivity')
    k = k.replace(': FlutterActivity()', ': FlutterFragmentActivity()')
    open(f, 'w').write(k)
print("Gradle signing, SDK levels, desugaring and manifest updated.")
PY
# Reminder icon (and the rule that keeps it in release builds).
cp -R tool/android/res/. android/app/src/main/res/
echo
echo "Next: dart run flutter_launcher_icons && flutter test && flutter run"
echo "BACK UP $KEYSTORE and its password. Without them you can never update the app."
