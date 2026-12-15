#!/bin/bash
# Builds NotSystemSettings.app (Apple silicon) with free local signing.
#   ./scripts/build-app.sh            → build/NotSystemSettings.app
#   ./scripts/build-app.sh --install  → also copies it to /Applications (asks first)
#   SIGN_IDENTITY="Apple Development: you@…" ./scripts/build-app.sh   → sign with your free Apple ID team
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build

APP_NAME=NotSystemSettings
APP="build/$APP_NAME.app"
IDENTITY="${SIGN_IDENTITY:--}"   # "-" = ad-hoc (free, no account needed)

echo "▸ Running tests"
if ! swift test 2>&1 | tee build/test.log | grep -E "error:|Executed [0-9]+ tests" ; then :; fi
if [[ ${PIPESTATUS[0]} -ne 0 ]]; then
  echo "✗ Tests/build failed. Errors:"; grep -E "error:" build/test.log | sort -u | head -60
  echo "(full log: build/test.log)"; exit 1
fi

echo "▸ Building release (arm64)"
if ! swift build -c release --arch arm64 > build/build.log 2>&1; then
  echo "✗ Build failed. Errors:"; grep -E "error:" build/build.log | sort -u | head -60
  echo "(full log: build/build.log)"; exit 1
fi
BIN="$(swift build -c release --arch arm64 --show-bin-path)/$APP_NAME"

echo "▸ Assembling $APP"
rm -rf "$APP" build/AppIcon.iconset
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$APP_NAME"
cp Resources/Info.plist "$APP/Contents/Info.plist"

echo "▸ Rendering icon (System Settings icon, transformed per Theme.appIconTransform)"
if "$APP/Contents/MacOS/$APP_NAME" --export-icon build/AppIcon.iconset && iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"; then
  echo "  icon ok"
else
  echo "  (icon export failed — the app still sets its icon at runtime)"
fi

echo "▸ Signing with identity: $IDENTITY"
codesign --force --sign "$IDENTITY" --timestamp=none "$APP"
codesign --verify --verbose=1 "$APP"

echo "✓ Built $APP"

if [[ "${1:-}" == "--install" ]]; then
  read -r -p "Copy to /Applications/$APP_NAME.app (replacing any existing copy, old one goes to the Trash)? [y/N] " ok
  if [[ "$ok" == "y" || "$ok" == "Y" ]]; then
    if [[ -d "/Applications/$APP_NAME.app" ]]; then
      osascript -e "tell application \"Finder\" to delete POSIX file \"/Applications/$APP_NAME.app\"" >/dev/null
    fi
    cp -R "$APP" /Applications/
    echo "✓ Installed. Open it with: open /Applications/$APP_NAME.app"
  fi
fi
