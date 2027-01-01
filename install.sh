#!/bin/bash
# Builds GoalDeck with Xcode and puts it in /Applications.
# Usage: bash install.sh [TEAM_ID]
set -euo pipefail
cd "$(dirname "$0")"
fail() { echo; echo "Stopped: $1" >&2; exit 1; }

[ "$(uname)" = Darwin ] || fail "run this on your Mac."
[ "$(sw_vers -productVersion | cut -d. -f1)" -ge 14 ] || fail "GoalDeck needs macOS 14 or later."
if ! xcodebuild -version >/dev/null 2>&1; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
  xcodebuild -version >/dev/null 2>&1 || fail "install Xcode from the App Store and open it once, then run this again."
fi

TEAM="${1:-}"
if [ -z "$TEAM" ]; then
  # Your free signing certificate holds the team ID.
  NAME=$(security find-identity -v -p codesigning | sed -n 's/.*"\(Apple Development: .*\)"/\1/p' | head -1)
  [ -n "$NAME" ] || fail "no signing certificate found. In Xcode: Settings > Accounts, add your Apple ID, then Manage Certificates > + > Apple Development."
  TEAM=$(security find-certificate -c "$NAME" -p | openssl x509 -noout -subject | sed -n 's/.*OU *= *\([A-Z0-9]\{10\}\).*/\1/p')
fi
[ -n "$TEAM" ] || fail "could not find your team ID. Run: bash install.sh YOUR_TEAM_ID"

BUILD=$(mktemp -d)
trap 'rm -rf "$BUILD"' EXIT
LOG="$PWD/build.log"
echo "Building GoalDeck. This can take a few minutes..."
xcodebuild -project GoalDeck.xcodeproj -scheme GoalDeck -configuration Release \
  -derivedDataPath "$BUILD" -allowProvisioningUpdates DEVELOPMENT_TEAM="$TEAM" build >"$LOG" 2>&1 || {
  grep -E "error:" "$LOG" | sort -u | head -20 || true
  fail "the build failed. Send Claude the lines above, or the file $LOG"
}

osascript -e 'quit app id "com.goaldeck.app"' >/dev/null 2>&1 || true
DEST=/Applications/GoalDeck.app
if [ -e "$DEST" ]; then
  [ "$(defaults read "$DEST/Contents/Info" CFBundleIdentifier 2>/dev/null)" = com.goaldeck.app ] || fail "$DEST is a different app."
  rm -rf "$DEST"
fi
ditto "$BUILD/Build/Products/Release/GoalDeck.app" "$DEST"
open "$DEST"
command -v claude >/dev/null || echo "Note: Claude Code was not found. GoalDeck needs it to make plans."
echo "Done. GoalDeck is open. To add the widget, right-click the desktop, choose Edit Widgets and search for GoalDeck."
