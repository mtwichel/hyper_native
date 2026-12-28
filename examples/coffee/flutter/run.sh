#!/bin/sh
# Runs the app with hot reload. Arguments go to `flutter run`, such as: -d "iPhone 17"
# Start the server first: npm run coffee
# Or put --railway first to use the server in ../railway-url instead.
set -e
cd "$(dirname "$0")"

if [ "$1" = --railway ]; then
    shift
    set -- --dart-define=SERVER="$(cat ../railway-url)" "$@"
fi

# The server listens on your computer only. This makes localhost:4100 on each connected
# Android device reach it. Simulators need nothing.
PATH="${ANDROID_HOME:-/opt/homebrew/share/android-commandlinetools}/platform-tools:$PATH"
if command -v adb >/dev/null; then
    for device in $(adb devices | awk '$2 == "device" { print $1 }'); do
        adb -s "$device" reverse tcp:4100 tcp:4100 >/dev/null
    done
fi

# FVM uses the version in .fvmrc.
if command -v fvm >/dev/null; then
    exec fvm flutter run "$@"
fi
exec flutter run "$@"
