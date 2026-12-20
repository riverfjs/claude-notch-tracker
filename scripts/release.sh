#!/usr/bin/env bash
set -euo pipefail

NOTES="${1:?usage: [UNNOTARIZED=1] bash scripts/release.sh "release notes"}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
PLIST="$ROOT/Resources/Info.plist"
DIST="$ROOT/dist"
ARCHS="arm64 x86_64"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")"
FEED="$(/usr/libexec/PlistBuddy -c 'Print :SUFeedURL' "$PLIST")"
REPO="$(sed -E 's#^https://github.com/([^/]+/[^/]+)/releases/latest/download/appcast.xml$#\1#' <<<"$FEED")"
[ "$REPO" != "$FEED" ] || { echo "✗ SUFeedURL is not a GitHub latest-release appcast: $FEED"; exit 1; }
TAG="v$VERSION"

[ "$(git rev-parse --abbrev-ref HEAD)" = main ] || { echo "✗ not on main"; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "✗ uncommitted changes"; exit 1; }
REMOTE="$(git config branch.main.remote)"
git fetch -q "$REMOTE" main --tags
[ "$(git rev-parse HEAD)" = "$(git rev-parse "$REMOTE/main")" ] || { echo "✗ main differs from $REMOTE/main — pull or push first"; exit 1; }
[ "$(git rev-parse "$TAG^{commit}" 2>/dev/null)" = "$(git rev-parse HEAD)" ] \
  || { echo "✗ tag $TAG must point at HEAD (git tag $TAG && git push $REMOTE $TAG)"; exit 1; }
git ls-remote --exit-code --tags "$REMOTE" "refs/tags/$TAG" >/dev/null || { echo "✗ tag $TAG is not on $REMOTE"; exit 1; }
grep -q "static let version = \"$VERSION\"" Sources/ClaudeNotch/UI/AvatarStyle.swift \
  || { echo "✗ AppInfo.version doesn't match Info.plist ($VERSION)"; exit 1; }
command -v gh >/dev/null || { echo "✗ gh not found"; exit 1; }
gh auth status >/dev/null 2>&1 || { echo "✗ gh isn't logged in (gh auth login)"; exit 1; }
if gh release view "$TAG" -R "$REPO" >/dev/null 2>&1; then echo "✗ release $TAG already exists"; exit 1; fi

if security find-identity -v -p codesigning | grep -q "Developer ID Application"; then
  echo "▸ ${TAG}: build and Developer ID sign…"
  ARCHS="$ARCHS" NOTARY_PROFILE="${NOTARY_PROFILE:-}" bash scripts/make-app.sh
  NOTARIZED=1
  for ARCH in $ARCHS; do
    APP="$DIST/$ARCH/Claude Notch.app"
    SIGNATURE="$(codesign -dvv "$APP" 2>&1)"
    grep -q "Authority=Developer ID Application" <<<"$SIGNATURE" || { echo "✗ $ARCH is not signed with a Developer ID"; exit 1; }
    xcrun stapler validate "$APP" >/dev/null 2>&1 || NOTARIZED=0
  done
else
  [ -n "${UNNOTARIZED:-}" ] || { echo "✗ no Developer ID identity; set UNNOTARIZED=1 to ship ad-hoc signed builds"; exit 1; }
  echo "▸ ${TAG}: ad-hoc builds, not notarized…"
  ARCHS="$ARCHS" ALLOW_ADHOC=1 bash scripts/make-app.sh
  NOTARIZED=0
fi

SIGN_UPDATE="$(find .build/artifacts -path '*/Sparkle/bin/sign_update' -type f | head -1)"
[ -x "$SIGN_UPDATE" ] || { echo "✗ sign_update not found (run swift build once)"; exit 1; }
PUB_DATE="$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")"

for ARCH in $ARCHS; do
  APP="$DIST/$ARCH/Claude Notch.app"
  [ "$(lipo -archs "$APP/Contents/MacOS/ClaudeNotch")" = "$ARCH" ] || { echo "✗ $ARCH binary has the wrong architecture"; exit 1; }
  [ "$(/usr/libexec/PlistBuddy -c 'Print :SUFeedURL' "$APP/Contents/Info.plist")" = "${FEED%appcast.xml}appcast-$ARCH.xml" ] \
    || { echo "✗ $ARCH build does not read its own feed"; exit 1; }
  echo "▸ $ARCH: Sparkle signature…"
  if [ -n "${SPARKLE_KEY_FILE:-}" ]; then
    "$SIGN_UPDATE" --ed-key-file "$SPARKLE_KEY_FILE" "$DIST/ClaudeNotch-$ARCH.zip" >"$DIST/sparkle-$ARCH.txt"
  else
    "$SIGN_UPDATE" "$DIST/ClaudeNotch-$ARCH.zip" >"$DIST/sparkle-$ARCH.txt"
  fi
  grep -q 'sparkle:edSignature=' "$DIST/sparkle-$ARCH.txt" || { echo "✗ sign_update gave no signature for $ARCH"; exit 1; }
done

item() {
  local arch="$1" requirement="${2:-}"
  cat <<XML
        <item>
            <title>$VERSION</title>
            <description><![CDATA[<p>$NOTES</p>]]></description>
            <pubDate>$PUB_DATE</pubDate>
            <sparkle:version>$VERSION</sparkle:version>
            <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
            <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
XML
  [ -z "$requirement" ] || echo "            <sparkle:hardwareRequirements>$requirement</sparkle:hardwareRequirements>"
  echo "            <enclosure url=\"https://github.com/$REPO/releases/download/$TAG/ClaudeNotch-$arch.zip\" $(cat "$DIST/sparkle-$arch.txt") type=\"application/octet-stream\"/>"
  echo "        </item>"
}

appcast() {
  local file="$1"
  shift
  {
    echo '<?xml version="1.0" standalone="yes"?>'
    echo '<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" version="2.0">'
    echo '    <channel>'
    echo '        <title>Claude Notch</title>'
    "$@"
    echo '    </channel>'
    echo '</rss>'
  } >"$file"
  xmllint --noout "$file"
}

legacy_items() {
  item arm64 arm64
  item x86_64
}

appcast "$DIST/appcast-arm64.xml" item arm64
appcast "$DIST/appcast-x86_64.xml" item x86_64
appcast "$DIST/appcast.xml" legacy_items

INSTALL_NOTE="Download ClaudeNotch-arm64.zip on Apple Silicon or ClaudeNotch-x86_64.zip on Intel."
if [ "$NOTARIZED" = 0 ]; then
  INSTALL_NOTE="$INSTALL_NOTE This build is not notarized. After moving it to Applications, run this once before the first launch:

\`\`\`
xattr -cr \"/Applications/Claude Notch.app\"
\`\`\`"
fi

echo "▸ Uploading ${TAG} to ${REPO}…"
gh release create "$TAG" -R "$REPO" --verify-tag --title "$VERSION" --notes "$NOTES

$INSTALL_NOTE" \
  "$DIST/ClaudeNotch-arm64.zip" "$DIST/ClaudeNotch-x86_64.zip" \
  "$DIST/appcast-arm64.xml" "$DIST/appcast-x86_64.xml" "$DIST/appcast.xml"

echo "✓ ${TAG} is up: https://github.com/$REPO/releases/tag/$TAG"
