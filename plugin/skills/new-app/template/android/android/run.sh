#!/bin/sh
# Builds the app, installs it on a running emulator or connected phone, and opens it.
# Start the server first: npm run dev
# Set SERVER=https://…/ to use another server.
set -e
cd "$(dirname "$0")"

server=${SERVER:-http://localhost:__PORT__/}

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

# The server listens on your computer only. This makes localhost:__PORT__ on the device reach it.
adb reverse tcp:__PORT__ tcp:__PORT__
./gradlew :app:installDebug -Pserver="$server"
# The same intent as the app's icon. With another, tapping the icon later opens a second copy.
adb shell am start -a android.intent.action.MAIN -c android.intent.category.LAUNCHER -n __ID__/.MainActivity
