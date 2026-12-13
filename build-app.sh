#!/bin/bash
# Wraps the binary in a .app bundle. macOS ties the Accessibility grant to a
# signed bundle identity, so without this you must re-grant it after every
# rebuild.
set -e
cd "$(dirname "$0")"
swift build -c release
APP="build/stripbar.app"
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/stripbar "$APP/Contents/MacOS/stripbar"
cp -R Resources/logos "$APP/Contents/Resources/"
# The play/pause button's state comes from this, run inside /usr/bin/perl.
mkdir -p "$APP/Contents/Frameworks"
clang -dynamiclib -O2 -fobjc-arc -framework Foundation Helper/MediaState.m -o "$APP/Contents/Frameworks/MediaState.dylib"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>stripbar</string>
  <key>CFBundleIdentifier</key><string>local.stripbar</string>
  <key>CFBundleName</key><string>stripbar</string>
  <key>CFBundleVersion</key><string>1.0</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>LSUIElement</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>stripbar asks Ghostty which terminal an agent runs in, and brings that terminal forward when you tap its logo.</string>
</dict></plist>
PLIST
# Ad-hoc signing pins the Accessibility grant to the binary's hash, so every
# rebuild would lose it. The self-signed "wisprlite-local" cert in the login
# keychain (made for wisprlite, see its README "Signing") keeps it stable.
if security find-certificate -c wisprlite-local >/dev/null 2>&1; then
  codesign --force --sign wisprlite-local "$APP/Contents/Frameworks/MediaState.dylib"
  codesign --force --sign wisprlite-local --identifier local.stripbar "$APP"
else
  echo "warning: no wisprlite-local cert - ad-hoc signing; Accessibility must be re-granted" >&2
  codesign --force --sign - "$APP/Contents/Frameworks/MediaState.dylib"
  codesign --force --sign - --identifier local.stripbar "$APP"
fi
echo "built $APP"
