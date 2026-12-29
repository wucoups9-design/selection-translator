#!/bin/zsh
set -euo pipefail

BASE="$(cd "$(dirname "$0")" && pwd)"
cd "$BASE"

swift build -c release
APP="$BASE/SelectionTranslator.app"
if [[ "${1:-}" == "--local" ]]; then
  APP="$BASE/译选.app"
fi
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/SelectionTranslator "$APP/Contents/MacOS/SelectionTranslator"
cp Info.plist "$APP/Contents/Info.plist"
if [[ "${1:-}" == "--local" ]]; then
  plutil -insert UseLocalTranslation -bool true "$APP/Contents/Info.plist"
fi
chmod +x "$APP/Contents/MacOS/SelectionTranslator"
# Ad-hoc signing lets the app launch locally. Distribution builds should use
# an Apple Developer ID certificate and notarization instead.
codesign --deep --force --sign - "$APP" >/dev/null
echo "已构建：$APP"
