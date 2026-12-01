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
t = t.replace("compileSdk = flutter.compileSdkVersion", "compileSdk = maxOf(flutter.compileSdkVersion, 36)")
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
x = x.replace('android:label="paisapilot"', 'android:label="PaisaPilot"')
open(manifest, 'w').write(x)
print("Gradle signing, target SDK and manifest updated.")
PY
echo
echo "Next: dart run flutter_launcher_icons && flutter test && flutter run"
echo "BACK UP $KEYSTORE and its password. Without them you can never update the app."
