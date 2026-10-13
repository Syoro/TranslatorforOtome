#!/bin/zsh
set -eu
cd "${0:A:h}/.."
swift build -c release --product TranslatorforOtome --disable-sandbox
binary_dir=$(swift build -c release --show-bin-path)
app="dist/TranslatorforOtome.app"
mkdir -p "$app/Contents/MacOS"
cp "$binary_dir/TranslatorforOtome" "$app/Contents/MacOS/TranslatorforOtome"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.TranslatorforOtome</string>
<key>CFBundleName</key><string>TranslatorforOtome</string>
<key>CFBundleDisplayName</key><string>TranslatorforOtome</string>
<key>CFBundleExecutable</key><string>TranslatorforOtome</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
codesign --force --sign - "$app"
print "已生成：${PWD}/$app"
