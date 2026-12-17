#!/usr/bin/env bash
# One-time macOS setup for PaisaPilot. Runs on a Mac (uses PlistBuddy).
# Run AFTER: flutter create . --org com.yourname --project-name paisapilot --platforms macos
#            flutter pub get
# - lets the sandboxed app use the internet (exchange rates, AI advisor, updates)
#   and receive the OpenRouter sign-in callback on 127.0.0.1
# - lets it open files you pick (bank CSV import, restore from backup file)
# - names the app "PaisaPilot" and generates its icon
set -euo pipefail
cd "$(dirname "$0")/.."
[[ -d macos/Runner ]] || { echo "macos/ not found. Run flutter create first (see the top of this script)."; exit 1; }

PB=/usr/libexec/PlistBuddy
for f in macos/Runner/DebugProfile.entitlements macos/Runner/Release.entitlements; do
  # network.server: only for the one-time OpenRouter sign-in callback, which
  # listens on 127.0.0.1 (this Mac only) for a few seconds.
  for key in com.apple.security.network.client com.apple.security.network.server com.apple.security.files.user-selected.read-only; do
    "$PB" -c "Delete :$key" "$f" >/dev/null 2>&1 || true
    "$PB" -c "Add :$key bool true" "$f"
  done
done

sed -i '' -E 's/^PRODUCT_NAME = .*/PRODUCT_NAME = PaisaPilot/' macos/Runner/Configs/AppInfo.xcconfig

dart run flutter_launcher_icons -f tool/icons_macos.yaml
echo "macOS project ready. Build with: flutter build macos --release"
