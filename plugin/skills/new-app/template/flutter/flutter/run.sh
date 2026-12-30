#!/bin/sh
# Runs the app with hot reload. Arguments go to `flutter run`, such as: -d "iPhone 17"
# Start the server first: npm run dev
# Set SERVER=https://…/ to use another server.
set -e
cd "$(dirname "$0")"

server=${SERVER:-http://localhost:__PORT__/}

# The server listens on your computer only. This makes localhost:__PORT__ on each connected
# Android device reach it. Simulators need nothing.
# Where Android Studio puts the SDK on a Mac and on Linux, and where Homebrew does.
for folder in /usr/local/share/android-commandlinetools /opt/homebrew/share/android-commandlinetools "$HOME/Android/Sdk" "$HOME/Library/Android/sdk" "$ANDROID_HOME"; do
    if [ -n "$folder" ]; then PATH="$folder/platform-tools:$PATH"; fi
done
if command -v adb >/dev/null; then
    for device in $(adb devices | awk '$2 == "device" { print $1 }'); do
        adb -s "$device" reverse tcp:__PORT__ tcp:__PORT__ >/dev/null
    done
fi

# FVM uses the version in .fvmrc.
if command -v fvm >/dev/null; then
    exec fvm flutter run --dart-define=SERVER="$server" "$@"
fi
exec flutter run --dart-define=SERVER="$server" "$@"
