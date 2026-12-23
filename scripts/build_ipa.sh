#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/build"
APP_NAME="LiquidMusic"
APP_BUNDLE="$BUILD_DIR/Payload/${APP_NAME}.app"
VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT_DIR/Resources/Info.plist")
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 1
IPA_PATH="$BUILD_DIR/LiquidMusic-$VERSION-unsigned.ipa"

SDK_PATH="$(xcrun --sdk iphoneos --show-sdk-path)"
SDK_VER="$(xcrun --sdk iphoneos --show-sdk-version)"
echo "Building $APP_NAME with iOS SDK $SDK_VER ($SDK_PATH)"
SDK_MAJOR="${SDK_VER%%.*}"
if [[ ! "$SDK_MAJOR" =~ ^[0-9]+$ ]] || (( SDK_MAJOR < 26 )); then
  echo "::error::LiquidMusic requires the iOS 26 SDK or later (found $SDK_VER). Select Xcode 26+ first."
  exit 1
fi

# Version consistency: README download links and release notes must match.
if ! grep -q "releases/download/v$VERSION/LiquidMusic-$VERSION-unsigned.ipa" "$ROOT_DIR/README.md"; then
  echo "::error::README download link does not match version $VERSION"
  exit 1
fi
if [[ ! -f "$ROOT_DIR/Releases/v$VERSION.md" ]]; then
  echo "::error::Missing Releases/v$VERSION.md"
  exit 1
fi

# Generate icons only when missing; never overwrite committed artwork.
if [[ ! -f "$ROOT_DIR/Resources/AppIcon60x60@2x.png" || ! -f "$ROOT_DIR/Resources/AppIcon60x60@3x.png" ]]; then
  python3 "$ROOT_DIR/scripts/generate_icon.py"
fi

rm -rf "$BUILD_DIR/Payload" "$IPA_PATH"
mkdir -p "$APP_BUNDLE"

xcrun --sdk macosx swiftc "$ROOT_DIR/Sources/PlaybackRules.swift" "$ROOT_DIR/Tests/main.swift" -o "$BUILD_DIR/checks"
"$BUILD_DIR/checks"

# Compile all SwiftUI sources natively against iOS 26 SDK (real Liquid Glass APIs)
if ! xcrun --sdk iphoneos swiftc \
  -target arm64-apple-ios26.0 \
  -sdk "$SDK_PATH" \
  -swift-version 5 \
  -j 3 -O \
  -parse-as-library \
  -module-name "$APP_NAME" \
  -framework SwiftUI \
  -framework WebKit \
  -framework UIKit \
  -framework Foundation \
  -framework AVKit \
  -framework AVFoundation \
  -framework MediaPlayer \
  -framework UniformTypeIdentifiers \
  "$ROOT_DIR"/Sources/*.swift \
  -o "$APP_BUNDLE/$APP_NAME" 2>&1 | tee "$BUILD_DIR/compile.log"; then
  grep 'error:' "$BUILD_DIR/compile.log" | head -12 | while IFS= read -r line; do
    echo "::error::$line"
  done
  exit 1
fi

# Strip linker ad-hoc signature & ensure clean 0755 permissions for 全能签 / 轻松签 / TrollStore / zsign
codesign --remove-signature "$APP_BUNDLE/$APP_NAME" 2>/dev/null || true
chmod 755 "$APP_BUNDLE/$APP_NAME"
rm -rf "$APP_BUNDLE/_CodeSignature" "$APP_BUNDLE/embedded.mobileprovision"

# Prepare clean Info.plist (omit unreleased SDK DT* version keys to maximize iOS 26.x signer compatibility)
cp "$ROOT_DIR/Resources/Info.plist" "$APP_BUNDLE/Info.plist"
plutil -convert binary1 "$APP_BUNDLE/Info.plist"

# Copy icons
cp "$ROOT_DIR/Resources/AppIcon60x60@2x.png" "$APP_BUNDLE/AppIcon60x60@2x.png"
cp "$ROOT_DIR/Resources/AppIcon60x60@3x.png" "$APP_BUNDLE/AppIcon60x60@3x.png"

# Verify Mach-O architecture and plist validity
file "$APP_BUNDLE/$APP_NAME"
ARCHS="$(lipo -archs "$APP_BUNDLE/$APP_NAME")"
if [[ "$ARCHS" != "arm64" ]]; then
  echo "::error::Expected exactly arm64, found: $ARCHS"
  exit 1
fi
plutil -lint "$APP_BUNDLE/Info.plist"

# Package clean unsigned IPA without __MACOSX or .DS_Store
find "$BUILD_DIR/Payload" -name ".DS_Store" -delete
(cd "$BUILD_DIR" && COPYFILE_DISABLE=1 zip -qry "$(basename "$IPA_PATH")" Payload)
ls -lh "$IPA_PATH"
unzip -tq "$IPA_PATH"
cd "$BUILD_DIR"
NAME=$(basename "$IPA_PATH")
rm -f "$NAME.zip"
zip -q "$NAME.zip" "$NAME"
shasum -a 256 "$NAME" "$NAME.zip" | tee SHA256SUMS.txt
