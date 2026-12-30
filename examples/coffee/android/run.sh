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

# Where Android Studio puts the SDK on a Mac and on Linux, and where Homebrew does.
android_folders="$HOME/Library/Android/sdk:$HOME/Android/Sdk:/opt/homebrew/share/android-commandlinetools:/usr/local/share/android-commandlinetools"
if [ -z "$ANDROID_HOME" ]; then
    IFS=:
    for folder in $android_folders; do
        if [ -d "$folder" ]; then ANDROID_HOME=$folder; break; fi
    done
    unset IFS
fi
if [ -z "$ANDROID_HOME" ]; then
    echo "No Android SDK found. Install it with Android Studio, or set ANDROID_HOME to its folder. Looked in:" >&2
    echo "$android_folders" | tr : '\n' >&2
    exit 1
fi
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
