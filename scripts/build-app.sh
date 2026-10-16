#!/bin/zsh
set -eu
umask 077
log_dir="$HOME/Library/Logs/TranslatorforOtome"
mkdir -p "$log_dir"
build_log="$log_dir/build-$(date -u +%Y%m%dT%H%M%SZ)-$$.log"
exec > >(tee -a "$build_log") 2>&1
print "[build] started=$(date -u +%Y-%m-%dT%H:%M:%SZ) log=$build_log"
cd "${0:A:h}/.."
swift build -c release --product TranslatorforOtome --disable-sandbox
binary_dir=$(swift build -c release --show-bin-path)
mkdir -p dist
installed="$PWD/dist/TranslatorforOtome.app"
stage_dir=$(mktemp -d "$PWD/dist/.otome-update.XXXXXX")
cleanup_update() {
    local update_status=$?
    print "[update] exit_status=$update_status finished=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    if [[ ! -e "$installed" && -d "$stage_dir/previous.app" ]]; then
        mv "$stage_dir/previous.app" "$installed" || true
    fi
    rm -rf "$stage_dir"
    return "$update_status"
}
trap cleanup_update EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
app="$stage_dir/TranslatorforOtome.app"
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
<key>CFBundleShortVersionString</key><string>0.6.2</string>
<key>CFBundleVersion</key><string>11</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
signing_identity="${SIGNING_IDENTITY:--}"
codesign --force --sign "$signing_identity" "$app"
codesign --verify --strict "$app"
previous_requirement=""
if [[ -e "$installed" ]]; then
    if [[ -L "$installed" || ! -d "$installed" ]]; then
        print -u2 "安装路径不是普通应用目录，停止替换：$installed"
        exit 1
    fi
    old_identifier=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$installed/Contents/Info.plist")
    if [[ "$old_identifier" != "local.TranslatorforOtome" ]]; then
        print -u2 "安装路径中的应用标识不符，停止替换。"
        exit 1
    fi
    previous_requirement=$(codesign -d -r- "$installed" 2>&1 | sed -n 's/^.*designated => //p')
fi
next_requirement=$(codesign -d -r- "$app" 2>&1 | sed -n 's/^.*designated => //p')
print "[update] previous_requirement=$previous_requirement"
print "[update] next_requirement=$next_requirement"
xcrun swiftc -O -module-cache-path "$PWD/.build/update-modules" scripts/app-lifecycle.swift -o "$stage_dir/app-lifecycle"
"$stage_dir/app-lifecycle" local.TranslatorforOtome "$installed"
print "[update] old process cleanup completed; replacing package"
if [[ -d "$installed" ]]; then
    mv "$installed" "$stage_dir/previous.app"
fi
if ! mv "$app" "$installed"; then
    if [[ -d "$stage_dir/previous.app" ]]; then mv "$stage_dir/previous.app" "$installed"; fi
    exit 1
fi
if ! codesign --verify --strict "$installed"; then
    mv "$installed" "$stage_dir/failed.app"
    if [[ -d "$stage_dir/previous.app" ]]; then mv "$stage_dir/previous.app" "$installed"; fi
    print -u2 "新版安装校验失败，已恢复旧应用。"
    exit 1
fi
# Reset only after a successful replacement whose signing requirement changed.
# This revokes this app's stale approval; it cannot grant the new version access.
if [[ -n "$previous_requirement" && "$previous_requirement" != "$next_requirement" ]]; then
    print "[update] signing requirement changed; resetting only local.TranslatorforOtome ScreenCapture approval"
    if /usr/bin/tccutil reset ScreenCapture local.TranslatorforOtome; then
        print "已清理本应用旧签名对应的录屏授权；首次识别时请为当前版本重新授权。"
    else
        print -u2 "应用已更新，但旧授权清理失败；请在系统设置移除旧项后重新添加当前应用。"
    fi
fi
if [[ "$signing_identity" == "-" ]]; then
    print "当前为临时签名；代码更新后可能需要重新授予录屏权限。固定证书可减少更新后的重新授权。"
fi
print "安装完成，管理路径只保留当前版本：$installed"
print "构建与更新日志：$build_log"
