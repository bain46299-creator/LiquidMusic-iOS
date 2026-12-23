#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
SDK=$(xcrun --sdk iphonesimulator --show-sdk-path)
ARCH=$(uname -m)
APP="$PWD/build/Simulator/LiquidMusic.app"
if [[ "${1:-all}" == boot && "${GITHUB_ACTIONS:-}" == true ]]; then
    # Hosted runners are disposable. Reuse a provisioned device while building.
    device=$(xcrun simctl list devices available -j | python3 -c '
import json, sys
choices = [(key, device["udid"]) for key, devices in json.load(sys.stdin)["devices"].items()
           if "iOS-" in key and int(key.split("iOS-")[-1].split("-")[0]) >= 26
           for device in devices if device["name"].startswith("iPhone") and device["state"] in ("Shutdown", "Booted")]
if not choices: sys.exit("No available iOS 26 or later iPhone")
print(sorted(choices, reverse=True)[0][1])')
    xcrun simctl boot "$device" 2>/dev/null || true
    echo "LIQUID_CI_DEVICE=$device" >> "$GITHUB_ENV"
    exit 0
elif [[ "${1:-all}" == compile ]]; then
    rm -rf "$APP"
    mkdir -p "$APP" build
    cp Resources/Info.plist "$APP/"
    /usr/libexec/PlistBuddy -c 'Set :CFBundleSupportedPlatforms:0 iPhoneSimulator' "$APP/Info.plist"
    /usr/libexec/PlistBuddy -c 'Add :DTPlatformName string iphonesimulator' "$APP/Info.plist" 2>/dev/null || \
      /usr/libexec/PlistBuddy -c 'Set :DTPlatformName iphonesimulator' "$APP/Info.plist"
    /usr/libexec/PlistBuddy -c 'Delete :UIRequiredDeviceCapabilities' "$APP/Info.plist"
    if ! xcrun --sdk iphonesimulator swiftc -target "$ARCH-apple-ios26.0-simulator" -sdk "$SDK" \
         -parse-as-library -swift-version 5 -j 2 -D LIQUID_SIMULATOR_CHECKS \
         -module-name LiquidMusic Sources/*.swift Tests/SimulatorChecks.swift \
         -o "$APP/LiquidMusic" 2>&1 | tee build/simulator.log; then
       grep 'error:' build/simulator.log | head -10 | while IFS= read -r line; do echo "::error::$line"; done
       exit 1
    fi
    codesign --force --sign - "$APP"
    exit 0
elif [[ "${1:-all}" == all ]]; then
    "$0" compile
elif [[ "$1" != run ]]; then
    exit 2
fi
if [[ "${GITHUB_ACTIONS:-}" == true && -n "${LIQUID_CI_DEVICE:-}" ]]; then
    DEVICE=$LIQUID_CI_DEVICE
else
RUNTIME=$(xcrun simctl list runtimes -j | python3 -c '
import json, sys
choices = [(tuple(map(int,r["version"].split("."))), r["identifier"])
           for r in json.load(sys.stdin)["runtimes"]
           if r["isAvailable"] and ".iOS-" in r["identifier"] and int(r["version"].split(".")[0]) >= 26]
if not choices: sys.exit("No available iOS 26 or later runtime")
print(max(choices)[1])')
DEVICE=$(xcrun simctl create "LiquidMusic checks $$" com.apple.CoreSimulator.SimDeviceType.iPhone-17 "$RUNTIME")
trap 'xcrun simctl shutdown "$DEVICE" || true; xcrun simctl delete "$DEVICE" || true' EXIT
fi
xcrun simctl bootstatus "$DEVICE" -b
xcrun simctl install "$DEVICE" "$APP"
ID=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist")
STATUS="$(xcrun simctl get_app_container "$DEVICE" "$ID" data)/Documents/test-status"
for pass in 1 2; do
  rm -f "$STATUS"
  xcrun simctl launch --terminate-running-process "$DEVICE" "$ID"
  last=""
  for _ in $(seq 1 320); do
    state=$(cat "$STATUS" 2>/dev/null || true)
    if [[ "$state" != "$last" ]]; then
      echo "Pass $pass: $state"
      last=$state
    fi
    if [[ "$state" == FAIL* ]]; then break; fi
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
