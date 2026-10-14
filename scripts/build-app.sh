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
<key>CFBundleShortVersionString</key><string>0.3.1</string>
<key>CFBundleVersion</key><string>5</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
# Keep using the same certificate across updates when one is available.
# No identifier-only requirements: those would weaken application identity checks.
signing_identity="${SIGNING_IDENTITY:--}"
codesign --force --sign "$signing_identity" "$app"
codesign --verify --strict "$app"
if [[ "$signing_identity" == "-" ]]; then
    print "提示：当前为临时签名，更新后二进制身份会变化，可能需要重新授予屏幕录制权限。"
    print "若已有签名证书，可使用 SIGNING_IDENTITY=证书名称 ./scripts/build-app.sh。"
fi
print "已生成：${PWD}/$app"
