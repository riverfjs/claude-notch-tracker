#!/usr/bin/env bash
set -euo pipefail

NOTES="${1:?usage: [UNNOTARIZED=1] bash scripts/release.sh "release notes"}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
PLIST="$ROOT/Resources/Info.plist"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")"
FEED="$(/usr/libexec/PlistBuddy -c 'Print :SUFeedURL' "$PLIST")"
REPO="$(sed -E 's#^https://github.com/([^/]+/[^/]+)/releases/latest/download/appcast.xml$#\1#' <<<"$FEED")"
[ "$REPO" != "$FEED" ] || { echo "✗ SUFeedURL is not a GitHub latest-release appcast: $FEED"; exit 1; }
TAG="v$VERSION"
ZIP="$ROOT/dist/ClaudeNotch.zip"
APP="$ROOT/dist/Claude Notch.app"
APPCAST="$ROOT/dist/appcast.xml"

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
  echo "▸ $TAG: build and Developer ID sign…"
  NOTARY_PROFILE="${NOTARY_PROFILE:-}" bash scripts/make-app.sh
  SIGNATURE="$(codesign -dvv "$APP" 2>&1)"
  grep -q "Authority=Developer ID Application" <<<"$SIGNATURE" || { echo "✗ not signed with a Developer ID"; exit 1; }
  if xcrun stapler validate "$APP" >/dev/null 2>&1; then NOTARIZED=1; else NOTARIZED=0; fi
else
  [ -n "${UNNOTARIZED:-}" ] || { echo "✗ no Developer ID identity; set UNNOTARIZED=1 to ship an ad-hoc signed build"; exit 1; }
  echo "▸ $TAG: ad-hoc build, not notarized…"
  ALLOW_ADHOC=1 bash scripts/make-app.sh
  NOTARIZED=0
fi
[ "$(lipo -archs "$APP/Contents/MacOS/ClaudeNotch")" = "x86_64 arm64" ] || { echo "✗ binary is not universal"; exit 1; }

SIGN_UPDATE="$(find .build/artifacts -path '*/Sparkle/bin/sign_update' -type f | head -1)"
[ -x "$SIGN_UPDATE" ] || { echo "✗ sign_update not found (run swift build once)"; exit 1; }
echo "▸ Sparkle signature…"
if [ -n "${SPARKLE_KEY_FILE:-}" ]; then
  SPARKLE="$("$SIGN_UPDATE" --ed-key-file "$SPARKLE_KEY_FILE" "$ZIP")"
else
  SPARKLE="$("$SIGN_UPDATE" "$ZIP")"
fi
grep -q 'sparkle:edSignature=' <<<"$SPARKLE" || { echo "✗ sign_update gave no signature: $SPARKLE"; exit 1; }

INSTALL_NOTE=""
if [ "$NOTARIZED" = 0 ]; then
  INSTALL_NOTE="This build is not notarized. After moving it to Applications, run this once before the first launch:

\`\`\`
xattr -cr \"/Applications/Claude Notch.app\"
\`\`\`"
fi

cat >"$APPCAST" <<XML
<?xml version="1.0" standalone="yes"?>
<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" version="2.0">
    <channel>
        <title>Claude Notch</title>
        <item>
            <title>$VERSION</title>
            <description><![CDATA[<p>$NOTES</p>]]></description>
            <pubDate>$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")</pubDate>
            <sparkle:version>$VERSION</sparkle:version>
            <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
            <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
            <enclosure url="https://github.com/$REPO/releases/download/$TAG/ClaudeNotch.zip" $SPARKLE type="application/octet-stream"/>
        </item>
    </channel>
</rss>
XML
xmllint --noout "$APPCAST"

echo "▸ Uploading ${TAG} to ${REPO}…"
gh release create "$TAG" "$ZIP" "$APPCAST" -R "$REPO" --verify-tag --title "$VERSION" \
  --notes "$NOTES${INSTALL_NOTE:+

$INSTALL_NOTE}"

echo "✓ $TAG is up: https://github.com/$REPO/releases/tag/$TAG"
