#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
APP="$PWD/dist/MediaBar.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/MediaBar" "$APP/Contents/MacOS/"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>MediaBar</string>
<key>CFBundleIdentifier</key><string>io.github.boikomary.MediaBar</string>
<key>CFBundleName</key><string>MediaBar</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSUIElement</key><true/>
<key>NSAppleEventsUsageDescription</key><string>MediaBar opens the browser tab playing your music.</string>
</dict></plist>
PLIST
if [[ "${BUNDLE_MEDIA_CONTROL:-0}" == 1 ]]; then
  PREFIX="$(cd "$(brew --prefix media-control)" && pwd -P)"
  DEST="$APP/Contents/Resources/media-control"
  mkdir -p "$DEST/bin" "$DEST/lib" "$DEST/licenses"
  ditto "$PREFIX/bin/media-control" "$DEST/bin/media-control"
  ditto "$PREFIX/lib/media-control" "$DEST/lib/media-control"
  ditto "$PREFIX/Frameworks" "$DEST/Frameworks"
  find "$PREFIX/" -maxdepth 2 -type f \( -iname 'license*' -o -iname 'copying*' -o -iname 'notice*' \) -exec cp {} "$DEST/licenses/" \;
  if [[ -z "$(ls -A "$DEST/licenses")" ]]; then
    echo "Missing dependency license notices; refusing to distribute" >&2
    exit 1
  fi
  test -x "$DEST/bin/media-control"
  test -d "$DEST/Frameworks/MediaRemoteAdapter.framework"
fi
codesign --force --sign - "$APP"
codesign --verify --verbose "$APP"
echo "$APP"
