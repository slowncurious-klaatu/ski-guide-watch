#!/bin/bash
# Build Ski Watch.app from the Swift sources in this folder.
#
#   macapp/build.sh            build into macapp/build/
#   macapp/build.sh --install  also copy it to /Applications and open it
#
# Needs only Apple's Command Line Tools (xcode-select --install), not Xcode.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
APP="$HERE/build/Ski Watch.app"
VERSION="1.0"

swift build -c release --package-path "$HERE" 2>&1 | grep -v "search path" || true
BIN="$HERE/.build/release/SkiWatch"
[ -x "$BIN" ] || { echo "Build failed."; exit 1; }

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/SkiWatch"

# App icon: render the SVG once, then make every size macOS asks for.
SET="$HERE/.build/AppIcon.iconset"
rm -rf "$SET" && mkdir -p "$SET"
sips -s format png -z 1024 1024 "$HERE/icon-mac.svg" --out "$SET/base.png" >/dev/null
for size in 16 32 128 256 512; do
  sips -z $size $size "$SET/base.png" --out "$SET/icon_${size}x${size}.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) "$SET/base.png" --out "$SET/icon_${size}x${size}@2x.png" >/dev/null
done
rm "$SET/base.png"
iconutil -c icns "$SET" -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Ski Watch</string>
  <key>CFBundleDisplayName</key><string>Ski Watch</string>
  <key>CFBundleIdentifier</key><string>com.skiwatch.app</string>
  <key>CFBundleExecutable</key><string>SkiWatch</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

# Signed for this Mac only, which is all an app you built yourself needs.
codesign --force --sign - "$APP" >/dev/null 2>&1
echo "Built: $APP"

if [ "${1:-}" = "--install" ]; then
  # Close a running copy and wait until it is gone before replacing it.
  pkill -x SkiWatch 2>/dev/null || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x SkiWatch >/dev/null || break; sleep 0.3; done
  rm -rf "/Applications/Ski Watch.app"
  cp -R "$APP" "/Applications/Ski Watch.app"
  open "/Applications/Ski Watch.app" || { sleep 1; open "/Applications/Ski Watch.app"; }
  echo "Installed: /Applications/Ski Watch.app"
fi
