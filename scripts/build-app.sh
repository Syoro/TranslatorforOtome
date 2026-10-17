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
installed="$PWD/dist/预制菜装盘大师.app"
legacy="$PWD/dist/TranslatorforOtome.app"
previous_target="$installed"
update_completed=0
replacement_started=0
stage_dir=$(mktemp -d "$PWD/dist/.otome-update.XXXXXX")
cleanup_update() {
    local update_status=$?
    local recovery_failed=0
    print "[update] exit_status=$update_status finished=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    if [[ "$update_completed" == 0 ]]; then
        if [[ "$replacement_started" == 1 && -e "$installed" ]]; then
            mv "$installed" "$stage_dir/failed.app" || recovery_failed=1
        fi
        if [[ ! -e "$previous_target" && -d "$stage_dir/previous.app" ]]; then
            mv "$stage_dir/previous.app" "$previous_target" || recovery_failed=1
        fi
        if [[ ! -e "$legacy" && -d "$stage_dir/legacy.app" ]]; then
            mv "$stage_dir/legacy.app" "$legacy" || recovery_failed=1
        fi
    fi
    if [[ "$recovery_failed" == 0 ]]; then
        rm -rf "$stage_dir"
    else
        print -u2 "旧包恢复未完成，已保留备份目录：$stage_dir"
    fi
    return "$update_status"
}
trap cleanup_update EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
app="$stage_dir/预制菜装盘大师.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
xcrun swiftc -O -module-cache-path "$PWD/.build/update-modules" scripts/build-icon.swift -o "$stage_dir/build-icon"
"$stage_dir/build-icon" "$stage_dir/icon"
/usr/bin/iconutil -c icns "$stage_dir/icon/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"
cp "$binary_dir/TranslatorforOtome" "$app/Contents/MacOS/TranslatorforOtome"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.TranslatorforOtome</string>
<key>CFBundleName</key><string>预制菜装盘大师</string>
<key>CFBundleDisplayName</key><string>预制菜装盘大师</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleExecutable</key><string>TranslatorforOtome</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.8.0</string>
<key>CFBundleVersion</key><string>15</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
signing_identity="${SIGNING_IDENTITY:--}"
codesign --force --sign "$signing_identity" "$app"
codesign --verify --strict "$app"
previous_requirement=""
for managed_path in "$installed" "$legacy"; do
    if [[ -e "$managed_path" || -L "$managed_path" ]]; then
        if [[ -L "$managed_path" || ! -d "$managed_path" ]]; then
            print -u2 "安装路径不是普通应用目录，停止替换：$managed_path"
            exit 1
        fi
        old_identifier=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$managed_path/Contents/Info.plist")
        if [[ "$old_identifier" != "local.TranslatorforOtome" ]]; then
            print -u2 "安装路径中的应用标识不符，停止替换。"
            exit 1
        fi
    fi
done
if [[ -d "$installed" ]]; then
    previous_requirement=$(codesign -d -r- "$installed" 2>&1 | sed -n 's/^.*designated => //p')
elif [[ -d "$legacy" ]]; then
    previous_target="$legacy"
    previous_requirement=$(codesign -d -r- "$legacy" 2>&1 | sed -n 's/^.*designated => //p')
fi
next_requirement=$(codesign -d -r- "$app" 2>&1 | sed -n 's/^.*designated => //p')
print "[update] previous_requirement=$previous_requirement"
print "[update] next_requirement=$next_requirement"
xcrun swiftc -O -module-cache-path "$PWD/.build/update-modules" scripts/app-lifecycle.swift -o "$stage_dir/app-lifecycle"
"$stage_dir/app-lifecycle" local.TranslatorforOtome "$installed"
if [[ -d "$legacy" ]]; then
    "$stage_dir/app-lifecycle" local.TranslatorforOtome "$legacy"
fi
print "[update] old process cleanup completed; replacing package"
if [[ -d "$installed" ]]; then
    mv "$installed" "$stage_dir/previous.app"
elif [[ -d "$legacy" ]]; then
    mv "$legacy" "$stage_dir/previous.app"
fi
if [[ -d "$legacy" ]]; then
    mv "$legacy" "$stage_dir/legacy.app"
fi
replacement_started=1
mv "$app" "$installed"
if ! codesign --verify --strict "$installed"; then
    print -u2 "新版安装校验失败，将恢复旧应用。"
    exit 1
fi
update_completed=1
cp "$stage_dir/icon/AppIcon.png" "$PWD/dist/AppIcon.png"
cp "$stage_dir/icon/AppIconPreview.png" "$PWD/dist/AppIconPreview.png"
print "[update] Chinese app name installed; legacy managed package migrated if present"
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
