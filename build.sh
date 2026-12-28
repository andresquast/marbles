#!/bin/bash
# Builds Marbles.app, installs it in /Applications, pins it to the Dock and opens it. Output is kept in build.log.
cd "$(dirname "$0")" || exit 1
exec > >(tee build.log) 2>&1
set -e
trap 'echo "BUILD FAILED (see build.log)"' ERR
sw_vers -productVersion
swift --version
swift build -c release
BIN="$(swift build -c release --show-bin-path)"
APP="/Applications/Marbles.app"
# Ask a running copy to quit (it confirms first if you're recording), then wait for it.
running() { pgrep -x Marbles >/dev/null || pgrep -x MeetScribe >/dev/null; }
if running; then
    osascript -e 'tell application id "local.andres.meetscribe" to quit' || true
    for _ in $(seq 1 30); do running || break; sleep 1; done
    if running; then echo "The app is still open. Quit it, then run this again."; exit 1; fi
fi
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/MeetScribe" "$APP/Contents/MacOS/Marbles"
cp Info.plist "$APP/Contents/"
cp Marbles.icns "$APP/Contents/Resources/"
find "$BIN" -maxdepth 1 -name '*.bundle' -exec cp -R {} "$APP/Contents/Resources/" \;
# A real signing identity lets macOS remember your permissions across rebuilds.
ID="$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')"
codesign --force --sign "${ID:--}" "$APP"
echo "BUILD OK: $APP"
if ! defaults read com.apple.dock persistent-apps | grep -q "Marbles.app"; then
    defaults write com.apple.dock persistent-apps -array-add "<dict><key>tile-data</key><dict><key>file-data</key><dict><key>_CFURLString</key><string>$APP</string><key>_CFURLStringType</key><integer>0</integer></dict></dict></dict>"
    killall Dock
    echo "Pinned to the Dock."
fi
open "$APP"
if swift test; then echo "TESTS OK"; else echo "TESTS FAILED"; fi
