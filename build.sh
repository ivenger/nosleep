#!/bin/sh
# Builds NoSleep.app and installs it into /Applications, owned by root (asks for an admin password).
set -e
cd "$(dirname "$0")"
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
APP="$STAGE/NoSleep.app"
DEST=/Applications/NoSleep.app
mkdir -p "$APP/Contents/MacOS"
swiftc -O main.swift -o "$APP/Contents/MacOS/NoSleep"
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.nosleep</string>
<key>CFBundleName</key><string>NoSleep</string>
<key>CFBundleExecutable</key><string>NoSleep</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
P
codesign --force --sign - "$APP"
osascript -e "do shell script \"rm -rf $DEST && ditto '$APP' $DEST && chown -R root:wheel $DEST && chmod -R go-w $DEST\" with prompt \"Install NoSleep in /Applications\" with administrator privileges"
echo "Installed $DEST"
