#!/usr/bin/env bash
# Publishes a new PaisaPilot version to GitHub Releases (macOS/Linux).
# Usage: ./tool/release.sh 1.2.0 "What changed"
# Needs: Flutter, git (repo pushed to GitHub), GitHub CLI (gh auth login).
# Always run on the SAME computer so the APK keeps the same signing key.
set -euo pipefail
cd "$(dirname "$0")/.."
# Google Play bundle instead of GitHub APK:  ./tool/release.sh 1.2.0 --play
VERSION="${1:?usage: ./tool/release.sh 1.2.0 \"notes\" | --play}"
NOTES="${2:-Improvements and fixes.}"
PLAY=0; [[ "${2:-}" == "--play" || "${3:-}" == "--play" ]] && PLAY=1
[[ -f android/key.properties ]] || { echo "Run ./tool/setup_android.sh first."; exit 1; }
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "Version must look like 1.2.0"; exit 1; }

BUILD=$(sed -nE 's/^version:[[:space:]]*[0-9.]+\+([0-9]+).*/\1/p' pubspec.yaml)
BUILD=$((BUILD + 1))
sed -i.bak -E "s/^version:[[:space:]]*[0-9.]+\+[0-9]+/version: ${VERSION}+${BUILD}/" pubspec.yaml
sed -i.bak -E "s/kAppVersion = '[^']*'/kAppVersion = '${VERSION}'/" lib/config.dart
rm -f pubspec.yaml.bak lib/config.dart.bak

# Bundle current rules into lib/rules.dart
python3 - <<'PY'
src = open('lib/rules.dart').read()
rules = open('rules/tax_rules.json').read().rstrip()
i = src.index("r'''") + 4
j = src.rindex("''';")
open('lib/rules.dart', 'w').write(src[:i] + "\n" + rules + "\n" + src[j:])
PY

flutter test
if [[ $PLAY -eq 1 ]]; then
  flutter build appbundle --release --dart-define=CHANNEL=play
  mkdir -p dist
  cp build/app/outputs/bundle/release/app-release.aab "dist/paisapilot-${VERSION}.aab"
  git add -A && git commit -m "Play release v${VERSION}" && git push
  echo "Upload dist/paisapilot-${VERSION}.aab in Play Console > Internal testing > Create new release."
  exit 0
fi
flutter build apk --release
APK="paisapilot-${VERSION}.apk"
cp build/app/outputs/flutter-apk/app-release.apk "$APK"
git add -A
git commit -m "Release v${VERSION}"
git push
gh release create "v${VERSION}" "$APK" --title "PaisaPilot ${VERSION}" --notes "$NOTES"
rm -f "$APK"
echo "Released v${VERSION}."
