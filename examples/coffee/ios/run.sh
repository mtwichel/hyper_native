#!/bin/sh
# Builds the coffee app and opens it in the simulator named by the first argument
# ("iPhone 17" by default), or on this Mac with --mac. Start the server first: npm run coffee
# Or put --railway first to use the server in ../railway-url instead.
set -e
cd "$(dirname "$0")"

server=http://localhost:4100/
if [ "$1" = --railway ]; then
  server=$(cat ../railway-url)
  shift
fi

if [ "$1" = --mac ]; then
  build() {
    xcodebuild -project Coffee.xcodeproj -scheme Coffee -destination "platform=macOS,arch=$(uname -m)" SERVER_URL="$server" "$@"
  }
  build -quiet build
  products=$(build -showBuildSettings 2>/dev/null | sed -n 's/^ *BUILT_PRODUCTS_DIR = //p' | head -1)
  pkill -f "$products/Coffee.app/Contents/MacOS/" || true
  open -n "$products/Coffee.app"
  exit
fi

name=${1:-iPhone 17}
devices=$(xcrun simctl list devices available | grep -F "    $name (") || {
  echo "No simulator named $name" >&2
  exit 1
}
# Prefers a simulator that is already on.
device=$( (echo "$devices" | grep Booted || echo "$devices") | tail -1 | grep -oE '[0-9A-F]{8}-[0-9A-F-]{27}')
xcrun simctl bootstatus "$device" -b >/dev/null
# Xcode 27 shows simulators in Device Hub instead of Simulator.
open -a DeviceHub 2>/dev/null || open -a Simulator

build() {
  xcodebuild -project Coffee.xcodeproj -scheme Coffee -destination "platform=iOS Simulator,id=$device" SERVER_URL="$server" "$@"
}
build -quiet build
products=$(build -showBuildSettings 2>/dev/null | awk '$1 == "BUILT_PRODUCTS_DIR" { print $3; exit }')
xcrun simctl install "$device" "$products/Coffee.app"
xcrun simctl launch --terminate-running-process "$device" example.hyper-coffee
