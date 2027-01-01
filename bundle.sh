#!/bin/sh
# Builds dist/MachineHealth.app. Set BLOOD to point at the compiler (default: blood).
set -eu
cd "$(dirname "$0")"
BLOOD="${BLOOD:-blood}"
APP="dist/MachineHealth.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
"$BLOOD" build --release -o "$APP/Contents/MacOS/MachineHealth"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
xattr -cr "$APP" 2>/dev/null || true
codesign --force --deep --sign - "$APP" >/dev/null
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$PWD/$APP" >/dev/null 2>&1 || true
echo "Built $APP"
