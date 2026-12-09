#!/bin/zsh
set -euo pipefail

OUT="${1:-${0:A:h}/build}"
OUT="${OUT:A}"
cd "${0:A:h}"
APP="$OUT/TouchProbe.app"

mkdir -p "$APP/Contents/MacOS"
swiftc -O TouchProbe.swift -o "$APP/Contents/MacOS/TouchProbe"
swiftc -O TouchFeatures.swift -o "$APP/Contents/MacOS/TouchFeatures"
swiftc -O Displays.swift -o "$OUT/displays"

cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>io.github.rwojcik.touchprobe</string>
<key>CFBundleName</key><string>TouchProbe</string>
<key>CFBundleExecutable</key><string>TouchProbe</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
</dict></plist>
EOF

IDENTITY="${GLASSTAP_SIGN_IDENTITY:-Apple Development}"
if ! security find-identity -v -p codesigning | grep -q "$IDENTITY"; then
    IDENTITY=-
fi
codesign --force --sign "$IDENTITY" "$APP"
echo "Built $APP and $OUT/displays"
