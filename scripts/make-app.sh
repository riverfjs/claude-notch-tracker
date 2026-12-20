#!/usr/bin/env bash
set -euo pipefail

if [ -z "${DEVELOPER_DIR:-}" ]; then
  DEVELOPER_DIR="$(xcode-select -p 2>/dev/null || true)"
  case "$DEVELOPER_DIR" in
    *CommandLineTools*|"")
      for x in /Applications/Xcode.app /Applications/Xcode-beta.app; do
        if [ -d "$x/Contents/Developer" ]; then DEVELOPER_DIR="$x/Contents/Developer"; break; fi
      done ;;
  esac
fi
export DEVELOPER_DIR
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Claude Notch"
DIST="$ROOT/dist"
ARCHS="${ARCHS:-arm64 x86_64}"
FEED="$(/usr/libexec/PlistBuddy -c 'Print :SUFeedURL' "$ROOT/Resources/Info.plist")"
[[ "$FEED" == */appcast.xml ]] || { echo "✗ SUFeedURL must end in /appcast.xml: $FEED"; exit 1; }

if [ -z "${SIGN_ID:-}" ]; then
  SIGN_ID="$(security find-identity -v -p codesigning \
    | awk -F'"' '/Developer ID Application/{print $2; exit}')"
  if [ -z "$SIGN_ID" ]; then
    if [ -n "${ALLOW_ADHOC:-}" ]; then
      echo "⚠︎ No Developer ID identity — ad-hoc signing: not notarized, and macOS asks for Keychain access again after every update"
      SIGN_ID="-"
    else
      echo "✗ No 'Developer ID Application' identity found in the keychain."
      echo "  Releases must be signed with a stable identity, or users get repeated Keychain"
      echo "  prompts after every update. Set SIGN_ID=… or re-run with ALLOW_ADHOC=1."
      exit 1
    fi
  fi
fi
NOTARY_PROFILE="${NOTARY_PROFILE:-}"

sign() {
  if [ "$SIGN_ID" = "-" ]; then
    codesign --force --sign - "$@"
  else
    codesign --force --options runtime --timestamp --sign "$SIGN_ID" "$@"
  fi
}

SPARKLE_FW="$(find "$ROOT/.build/artifacts" -path "*macos-arm64_x86_64/Sparkle.framework" -type d 2>/dev/null | head -1)"
[ -d "$SPARKLE_FW" ] || { echo "✗ Sparkle.framework not found — run 'swift build' first"; exit 1; }

rm -rf "$DIST"
mkdir -p "$DIST"

for ARCH in $ARCHS; do
  case "$ARCH" in
    arm64|x86_64) ;;
    *) echo "✗ unknown architecture: $ARCH"; exit 1 ;;
  esac
  APPDIR="$DIST/$ARCH/$APP_NAME.app"
  ZIP="$DIST/ClaudeNotch-$ARCH.zip"
  FW="$APPDIR/Contents/Frameworks/Sparkle.framework"

  echo "▸ $ARCH: release build…"
  swift build -c release --arch "$ARCH" --package-path "$ROOT"
  BIN_DIR="$(swift build -c release --arch "$ARCH" --package-path "$ROOT" --show-bin-path)"
  BIN="$BIN_DIR/ClaudeNotch"
  [ -x "$BIN" ] || { echo "✗ binary not found at $BIN"; exit 1; }
  [ "$(lipo -archs "$BIN")" = "$ARCH" ] || { echo "✗ $BIN is not $ARCH only"; exit 1; }

  echo "▸ $ARCH: assembling $APP_NAME.app…"
  mkdir -p "$APPDIR/Contents/MacOS" "$APPDIR/Contents/Resources" "$APPDIR/Contents/Frameworks"
  cp "$BIN" "$APPDIR/Contents/MacOS/ClaudeNotch"
  cp "$ROOT/Resources/Info.plist" "$APPDIR/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :SUFeedURL ${FEED%appcast.xml}appcast-$ARCH.xml" "$APPDIR/Contents/Info.plist"
  cp "$ROOT/Resources/AppIcon.icns" "$APPDIR/Contents/Resources/AppIcon.icns"
  RESOURCE_BUNDLE="$BIN_DIR/ClaudeNotch_ClaudeNotch.bundle"
  [ -d "$RESOURCE_BUNDLE" ] || { echo "✗ ClaudeNotch resource bundle not found at $RESOURCE_BUNDLE"; exit 1; }
  ditto "$RESOURCE_BUNDLE" "$APPDIR/Contents/Resources/ClaudeNotch_ClaudeNotch.bundle"
  ditto --arch "$ARCH" "$SPARKLE_FW" "$FW"
  if ! otool -l "$APPDIR/Contents/MacOS/ClaudeNotch" | grep -q "@executable_path/../Frameworks"; then
    install_name_tool -add_rpath "@executable_path/../Frameworks" "$APPDIR/Contents/MacOS/ClaudeNotch"
  fi

  echo "▸ $ARCH: signing as ${SIGN_ID}…"
  sign "$FW/Versions/B/XPCServices/Installer.xpc"
  sign --preserve-metadata=entitlements "$FW/Versions/B/XPCServices/Downloader.xpc"
  sign "$FW/Versions/B/Autoupdate"
  sign "$FW/Versions/B/Updater.app"
  sign "$FW"
  sign "$APPDIR"
  codesign --verify --deep --strict "$APPDIR"

  if [ -n "$NOTARY_PROFILE" ] && [ "$SIGN_ID" != "-" ]; then
    echo "▸ $ARCH: notarizing (this uploads to Apple and waits)…"
    ditto -c -k --sequesterRsrc --keepParent "$APPDIR" "$DIST/notary-$ARCH.zip"
    xcrun notarytool submit "$DIST/notary-$ARCH.zip" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$APPDIR"
    rm -f "$DIST/notary-$ARCH.zip"
    xcrun stapler validate "$APPDIR"
  fi

  ditto -c -k --sequesterRsrc --keepParent "$APPDIR" "$ZIP"
  echo "✓ $ARCH: $APPDIR"
  echo "  zip: $ZIP"
done
[ -n "$NOTARY_PROFILE" ] && echo "(signed + notarized)" || echo "(signed: $SIGN_ID)"
