#!/bin/sh
# Builds the app, installs it on a running emulator or connected phone, and opens it.
# Start the server first: npm run coffee
# Or pass --railway to use the server in ../railway-url instead.
set -e
cd "$(dirname "$0")/../../../android"

server=http://localhost:4100/
if [ "$1" = --railway ]; then
    server=$(cat ../examples/coffee/railway-url)
fi

: "${ANDROID_HOME:=/opt/homebrew/share/android-commandlinetools}"
export ANDROID_HOME
PATH="$ANDROID_HOME/platform-tools:$PATH"

if ! adb get-state >/dev/null 2>&1; then
    echo "Start one emulator, or connect one phone, then run this again." >&2
    exit 1
fi

# The server listens on your computer only. This makes localhost:4100 on the device reach it.
adb reverse tcp:4100 tcp:4100
./gradlew :coffee:installDebug -Pserver="$server"
# The same intent as the app's icon. With another, tapping the icon later opens a second copy.
adb shell am start -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -n example.hypercoffee/.MainActivity
