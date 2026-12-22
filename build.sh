#!/bin/sh
# Builds build/Fandeck.app. With --install, also copies it to /Applications. With --zip, packs it for a release.
# With test, runs the logic tests
set -e
cd "$(dirname "$0")"

if [ "$1" = "test" ]; then
    mkdir -p build
    swiftc -swift-version 5 -parse-as-library -target "$(uname -m)-apple-macos14" \
        $(ls app/*.swift | grep -v FandeckApp.swift) tests/*.swift -o build/tests
    exec build/tests build/test-output
fi

APP=build/Fandeck.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# One binary for Apple silicon and Intel
for ARCH in arm64 x86_64; do
    swiftc -O -wmo -swift-version 5 -parse-as-library -module-name Fandeck -target "$ARCH-apple-macos14" \
        -emit-const-values-path build/Fandeck.swiftconstvalues \
        -Xfrontend -const-gather-protocols-file -Xfrontend tools/intent-protocols.json \
        app/*.swift -o "build/Fandeck-$ARCH"
done
lipo -create build/Fandeck-arm64 build/Fandeck-x86_64 -output "$APP/Contents/MacOS/Fandeck"
rm build/Fandeck-arm64 build/Fandeck-x86_64
cp app/Info.plist "$APP/Contents/"
cp app/AppIcon.icns "$APP/Contents/Resources/"

# Shortcuts reads the actions from a file that Xcode normally makes. The tool for it only comes with Xcode.
if PROCESSOR=$(xcrun --find appintentsmetadataprocessor 2>/dev/null); then
    ls "$PWD"/app/*.swift > build/intent-sources
    echo "$PWD/build/Fandeck.swiftconstvalues" > build/intent-values
    "$PROCESSOR" --output "$APP/Contents/Resources" --module-name Fandeck --force --no-app-shortcuts-localization \
        --toolchain-dir "$(dirname "$PROCESSOR")/../.." --sdk-root "$(xcrun --show-sdk-path)" \
        --xcode-version "$(xcodebuild -version | awk '/Build version/ { print $3 }')" \
        --platform-family macOS --deployment-target 14.0 --target-triple arm64-apple-macos14 \
        --source-file-list build/intent-sources --swift-const-vals-list build/intent-values > build/intents.log 2>&1 \
        || { cat build/intents.log; exit 1; }
    grep -q ShuffleWallpaperIntent "$APP/Contents/Resources/Metadata.appintents/extract.actionsdata"
    rm build/intent-sources build/intent-values
else
    echo "Xcode not found: building without the Shortcuts actions"
fi
rm -f build/Fandeck.swiftconstvalues
codesign --force -s - "$APP"
echo "built: $PWD/$APP"

if [ "$1" = "--zip" ]; then
    VERSION=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' app/Info.plist)
    rm -f "build/Fandeck-$VERSION.zip"
    ditto -c -k --norsrc --keepParent "$APP" "build/Fandeck-$VERSION.zip"
    echo "packed: $PWD/build/Fandeck-$VERSION.zip"
fi

if [ "$1" = "--install" ]; then
    osascript -e 'quit app "Fandeck"' 2>/dev/null || true
    rm -rf /Applications/Fandeck.app
    cp -R "$APP" /Applications/
    echo "installed: /Applications/Fandeck.app"
fi
