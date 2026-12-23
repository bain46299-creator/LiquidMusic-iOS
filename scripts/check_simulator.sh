#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
SDK=$(xcrun --sdk iphonesimulator --show-sdk-path)
ARCH=$(uname -m)
DEVICE=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
choices = [(key, device["udid"]) for key, devices in json.load(sys.stdin)["devices"].items()
           if "iOS-" in key and int(key.split("iOS-")[-1].split("-")[0]) >= 26
           for device in devices if device["name"].startswith("iPhone") and device["state"] == "Shutdown"]
if not choices: sys.exit("No available iOS 26 or later iPhone")
print(sorted(choices, reverse=True)[0][1])')
trap 'xcrun simctl shutdown "$DEVICE" || true' EXIT
xcrun simctl boot "$DEVICE"
APP="$PWD/build/Simulator/LiquidMusic.app"
mkdir -p "$APP"
cp Resources/Info.plist "$APP/"
/usr/libexec/PlistBuddy -c 'Set :CFBundleSupportedPlatforms:0 iPhoneSimulator' "$APP/Info.plist"
/usr/libexec/PlistBuddy -c 'Set :DTPlatformName iphonesimulator' "$APP/Info.plist"
if ! xcrun --sdk iphonesimulator swiftc -target "$ARCH-apple-ios26.0-simulator" -sdk "$SDK" \
     -parse-as-library -swift-version 5 -j 3 -D LIQUID_SIMULATOR_CHECKS \
     -module-name LiquidMusic Sources/*.swift Tests/SimulatorChecks.swift \
     -o "$APP/LiquidMusic" 2>&1 | tee build/simulator.log; then
   grep 'error:' build/simulator.log | head -10 | while IFS= read -r line; do echo "::error::$line"; done
   exit 1
fi
codesign --force --sign - "$APP"
xcrun simctl bootstatus "$DEVICE" -b
xcrun simctl install "$DEVICE" "$APP"
ID=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist")
STATUS="$(xcrun simctl get_app_container "$DEVICE" "$ID" data)/Documents/test-status"
for pass in 1 2; do
  rm -f "$STATUS"
  xcrun simctl launch --terminate-running-process "$DEVICE" "$ID"
  for _ in $(seq 1 60); do
    if grep -qx PASS "$STATUS" 2>/dev/null; then break; fi
    sleep 1
  done
  if ! grep -qx PASS "$STATUS" 2>/dev/null; then
    echo "::error::Simulator pass $pass stopped at $(cat "$STATUS" 2>/dev/null || echo startup)"
    xcrun simctl spawn "$DEVICE" log show --last 100s --style compact --predicate 'process == "LiquidMusic" AND (messageType == fault OR messageType == error)' | tail -25 || true
    exit 1
  fi
  echo "Simulator pass $pass OK"
done
