#!/bin/zsh
set -euo pipefail

cd "${0:A:h}/.."
IDENTITY="${GLASSTAP_SIGN_IDENTITY:-Apple Development}"
APP=build/GlassTap.app

if ! security find-identity -v -p codesigning | grep -q "$IDENTITY"; then
    echo "No “$IDENTITY” certificate in the keychain (see docs/06-language-choice.md)" >&2
    exit 1
fi

swift build -c release --product GlassTap
BIN="$(swift build -c release --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/GlassTap" "$APP/Contents/MacOS/GlassTap"
cp Resources/GlassTap.icns "$APP/Contents/Resources/GlassTap.icns"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>io.github.rwojcik.glasstap</string>
<key>CFBundleName</key><string>GlassTap</string>
<key>CFBundleDisplayName</key><string>GlassTap</string>
<key>CFBundleExecutable</key><string>GlassTap</string>
<key>CFBundleIconFile</key><string>GlassTap</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force --options runtime --sign "$IDENTITY" "$APP"
codesign --verify --strict "$APP"
echo "Built $PWD/$APP"
