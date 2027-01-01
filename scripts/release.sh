#!/bin/sh
# Releases every package and the plugin under one version.
#   scripts/release.sh 0.2.0             builds and tests everything, and changes nothing online
#   scripts/release.sh 0.2.0 --publish   also commits, tags and pushes it
#
# Swift and Flutter apps install from the tag, servers and web apps from the .tgz files on the GitHub release, and
# Android apps from the `maven` branch.
set -e
cd "$(dirname "$0")/.."

version=$1
echo "$version" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+$' || { echo "Usage: scripts/release.sh 0.2.0 [--publish]" >&2; exit 1; }
[ "$(git branch --show-current)" = main ] || { echo "Switch to main first." >&2; exit 1; }
[ -z "$(git status --porcelain)" ] || { echo "Commit or stash your changes first." >&2; exit 1; }
if ! grep -qFx "## $version" CHANGELOG.md; then
    echo "CHANGELOG.md has no \"## $version\". Say what is new and what may break, under that heading and not \"Unreleased\"." >&2
    exit 1
fi
if git rev-parse -q --verify "refs/tags/v$version" >/dev/null; then
    echo "v$version exists already. Apps may depend on it, so pick a new version." >&2
    exit 1
fi
flutter=flutter
if command -v fvm >/dev/null; then flutter="fvm flutter"; fi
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

# One version everywhere, so the plugin knows which library to install.
node scripts/set-version.mjs "$version"

npm ci
npm test
swift test
(cd flutter && $flutter test)
(cd map/flutter && $flutter test)

# Starts from the versions that are out already, so they stay available.
rm -rf dist
mkdir dist
if git ls-remote --exit-code --heads origin maven >/dev/null; then
    git clone -q --branch maven --single-branch "$(git remote get-url origin)" dist/maven
else
    git init -q -b maven dist/maven
fi
(cd android && ./gradlew :hyper:testDebugUnitTest :map:testDebugUnitTest \
    :hyper:publishReleasePublicationToDistRepository :map:publishReleasePublicationToDistRepository)
node scripts/pack-npm.mjs
# Stops the release if an app created by this version of the plugin doesn't install or pass its tests.
node scripts/check-new-app.mjs

if [ "$2" != --publish ]; then
    echo "Built $version in dist/. The version files changed. Nothing was published."
    exit 0
fi

# Fails if someone else has pushed to main.
git push -q --dry-run origin main
git commit -qam "Release $version" --allow-empty
git tag "v$version"
(cd dist/maven && git add -A && git commit -qm "hyper-native $version" && git push -q "$(git -C ../.. remote get-url origin)" maven)
git push -q origin "v$version"
gh release create "v$version" dist/*.tgz --verify-tag --title "$version" --generate-notes
if ! node scripts/check-new-app.mjs --published; then
    echo "v$version is out, but a new app does not work with it. main was not pushed, so the plugin still installs the release before it." >&2
    exit 1
fi
# Last, since this is what makes the plugin install the new version.
git push -q origin main
