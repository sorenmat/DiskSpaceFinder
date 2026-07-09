#!/usr/bin/env bash
set -euo pipefail

APP_NAME="DiskSpaceFinder"
BUNDLE_ID="${BUNDLE_ID:-com.local.DiskSpaceFinder}"
VERSION="${VERSION:-0.1.0}"
BUILD_NUMBER="${BUILD_NUMBER:-$(date +%Y%m%d%H%M)}"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
DMG_STAGING_DIR="$DIST_DIR/dmg-staging"
DMG_PATH="$DIST_DIR/$APP_NAME-$VERSION.dmg"
ICON_WORK_DIR="$DIST_DIR/icon-work"
ICON_PNG="$ICON_WORK_DIR/AppIcon-1024.png"
ICONSET_DIR="$ICON_WORK_DIR/AppIcon.iconset"
ICNS_PATH="$RESOURCES_DIR/AppIcon.icns"

cd "$ROOT_DIR"

rm -rf "$APP_BUNDLE" "$DMG_STAGING_DIR" "$DMG_PATH" "$ICON_WORK_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR" "$DMG_STAGING_DIR" "$ICON_WORK_DIR"

echo "Building release binary..."
swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"
install -m 755 "$BIN_DIR/$APP_NAME" "$MACOS_DIR/$APP_NAME"

echo "Writing app metadata..."
cat > "$CONTENTS_DIR/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>$APP_NAME</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>$BUNDLE_ID</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>$APP_NAME</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>$VERSION</string>
  <key>CFBundleVersion</key>
  <string>$BUILD_NUMBER</string>
  <key>LSApplicationCategoryType</key>
  <string>public.app-category.utilities</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSHumanReadableCopyright</key>
  <string>Copyright (c) $(date +%Y)</string>
</dict>
</plist>
PLIST

echo "Generating app icon..."
cat > "$ICON_WORK_DIR/generate_icon.swift" <<'SWIFT'
import AppKit

enum IconError: Error {
    case renderFailed
}

let outputURL = URL(fileURLWithPath: CommandLine.arguments[1])
let size = NSSize(width: 1024, height: 1024)
let image = NSImage(size: size)

image.lockFocus()

let canvas = NSRect(origin: .zero, size: size)
NSColor(calibratedRed: 0.05, green: 0.42, blue: 0.92, alpha: 1).setFill()
NSBezierPath(roundedRect: canvas.insetBy(dx: 72, dy: 72), xRadius: 190, yRadius: 190).fill()

NSColor(calibratedWhite: 1, alpha: 0.95).setStroke()
let strokeWidth: CGFloat = 54

let drive = NSBezierPath(roundedRect: NSRect(x: 246, y: 276, width: 532, height: 472), xRadius: 52, yRadius: 52)
drive.lineWidth = strokeWidth
drive.stroke()

let divider = NSBezierPath()
divider.move(to: NSPoint(x: 438, y: 298))
divider.line(to: NSPoint(x: 438, y: 726))
divider.lineWidth = strokeWidth
divider.stroke()

for y in [614, 512, 410] {
    let indicator = NSBezierPath(ovalIn: NSRect(x: 318, y: y, width: 54, height: 54))
    indicator.fill()
}

image.unlockFocus()

guard
    let tiff = image.tiffRepresentation,
    let bitmap = NSBitmapImageRep(data: tiff),
    let png = bitmap.representation(using: .png, properties: [:])
else {
    throw IconError.renderFailed
}

try png.write(to: outputURL)
SWIFT

swift "$ICON_WORK_DIR/generate_icon.swift" "$ICON_PNG"
mkdir -p "$ICONSET_DIR"
sips -z 16 16 "$ICON_PNG" --out "$ICONSET_DIR/icon_16x16.png" >/dev/null
sips -z 32 32 "$ICON_PNG" --out "$ICONSET_DIR/icon_16x16@2x.png" >/dev/null
sips -z 32 32 "$ICON_PNG" --out "$ICONSET_DIR/icon_32x32.png" >/dev/null
sips -z 64 64 "$ICON_PNG" --out "$ICONSET_DIR/icon_32x32@2x.png" >/dev/null
sips -z 128 128 "$ICON_PNG" --out "$ICONSET_DIR/icon_128x128.png" >/dev/null
sips -z 256 256 "$ICON_PNG" --out "$ICONSET_DIR/icon_128x128@2x.png" >/dev/null
sips -z 256 256 "$ICON_PNG" --out "$ICONSET_DIR/icon_256x256.png" >/dev/null
sips -z 512 512 "$ICON_PNG" --out "$ICONSET_DIR/icon_256x256@2x.png" >/dev/null
sips -z 512 512 "$ICON_PNG" --out "$ICONSET_DIR/icon_512x512.png" >/dev/null
cp "$ICON_PNG" "$ICONSET_DIR/icon_512x512@2x.png"
iconutil -c icns "$ICONSET_DIR" -o "$ICNS_PATH"

echo "Signing app..."
if [[ "$SIGN_IDENTITY" == "skip" || "$SIGN_IDENTITY" == "none" ]]; then
  echo "Skipping code signing."
elif [[ "$SIGN_IDENTITY" == "-" ]]; then
  codesign --force --sign - "$APP_BUNDLE"
else
  codesign --force --timestamp --options runtime --sign "$SIGN_IDENTITY" "$APP_BUNDLE"
fi

if [[ "$SIGN_IDENTITY" != "skip" && "$SIGN_IDENTITY" != "none" ]]; then
  codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"
fi

echo "Creating DMG..."
cp -R "$APP_BUNDLE" "$DMG_STAGING_DIR/"
ln -s /Applications "$DMG_STAGING_DIR/Applications"
hdiutil create \
  -volname "$APP_NAME" \
  -srcfolder "$DMG_STAGING_DIR" \
  -ov \
  -format UDZO \
  "$DMG_PATH"

rm -rf "$DMG_STAGING_DIR" "$ICON_WORK_DIR"

echo
echo "Built:"
echo "  $APP_BUNDLE"
echo "  $DMG_PATH"
echo
echo "Signing mode: $SIGN_IDENTITY"
echo "Use SIGN_IDENTITY=\"Developer ID Application: Name (TEAMID)\" for Developer ID signing."
