#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/build"
APP_NAME="LiquidMusic"
APP_BUNDLE="$BUILD_DIR/Payload/${APP_NAME}.app"
IPA_PATH="$BUILD_DIR/LiquidMusic-1.0.0-unsigned.ipa"

SDK_PATH="$(xcrun --sdk iphoneos --show-sdk-path)"
SDK_VER="$(xcrun --sdk iphoneos --show-sdk-version)"
echo "Building $APP_NAME with iOS SDK $SDK_VER ($SDK_PATH)"

# Generate icons if not already generated
python3 "$ROOT_DIR/scripts/generate_icon.py"

rm -rf "$BUILD_DIR/Payload" "$IPA_PATH"
mkdir -p "$APP_BUNDLE"

# Compile all SwiftUI sources natively against iOS 26 SDK (real Liquid Glass APIs)
xcrun --sdk iphoneos swiftc \
  -target arm64-apple-ios26.0 \
  -sdk "$SDK_PATH" \
  -swift-version 5 \
  -O \
  -parse-as-library \
  -module-name "$APP_NAME" \
  -framework SwiftUI \
  -framework UIKit \
  -framework Foundation \
  -framework AVFoundation \
  -framework MediaPlayer \
  -framework UniformTypeIdentifiers \
  "$ROOT_DIR"/Sources/*.swift \
  -o "$APP_BUNDLE/$APP_NAME"

# Strip linker ad-hoc signature & ensure clean 0755 permissions for 全能签 / 轻松签 / TrollStore / zsign
codesign --remove-signature "$APP_BUNDLE/$APP_NAME" 2>/dev/null || true
chmod 755 "$APP_BUNDLE/$APP_NAME"
rm -rf "$APP_BUNDLE/_CodeSignature" "$APP_BUNDLE/embedded.mobileprovision"

# Prepare Info.plist with SDK metadata and convert to binary1
cp "$ROOT_DIR/Resources/Info.plist" "$APP_BUNDLE/Info.plist"
/usr/libexec/PlistBuddy -c "Add :DTSDKName string iphoneos${SDK_VER}" "$APP_BUNDLE/Info.plist" 2>/dev/null || \
  /usr/libexec/PlistBuddy -c "Set :DTSDKName iphoneos${SDK_VER}" "$APP_BUNDLE/Info.plist"
/usr/libexec/PlistBuddy -c "Add :DTPlatformVersion string ${SDK_VER}" "$APP_BUNDLE/Info.plist" 2>/dev/null || \
  /usr/libexec/PlistBuddy -c "Set :DTPlatformVersion ${SDK_VER}" "$APP_BUNDLE/Info.plist"
plutil -convert binary1 "$APP_BUNDLE/Info.plist"

# Copy icons
cp "$ROOT_DIR/Resources/AppIcon60x60@2x.png" "$APP_BUNDLE/AppIcon60x60@2x.png"
cp "$ROOT_DIR/Resources/AppIcon60x60@3x.png" "$APP_BUNDLE/AppIcon60x60@3x.png"

# Verify Mach-O architecture and plist validity
file "$APP_BUNDLE/$APP_NAME"
lipo -info "$APP_BUNDLE/$APP_NAME"
plutil -lint "$APP_BUNDLE/Info.plist"

# Package clean unsigned IPA without __MACOSX or .DS_Store
find "$BUILD_DIR/Payload" -name ".DS_Store" -delete
(cd "$BUILD_DIR" && COPYFILE_DISABLE=1 zip -qry "$(basename "$IPA_PATH")" Payload)
ls -lh "$IPA_PATH"
shasum -a 256 "$IPA_PATH"
