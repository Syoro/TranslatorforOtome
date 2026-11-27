#!/bin/zsh
# 生成给普通用户下载的安装包：通用二进制（Apple 芯片 + Intel）→ 签名 .app → DMG。
# 与 build-app.sh 分开：不替换 dist/ 中的开发版应用，不退出进程，不重置任何权限。
#
# 用法：
#   SIGNING_IDENTITY="你的自签名证书名称" ./scripts/release.sh
# 证书生成步骤见 docs/release.md。仅用于自测时可设置 ALLOW_ADHOC=1 使用临时签名
# （临时签名每次构建身份都会变，用户更新后需要重新授予录屏权限，不要用于正式发布）。
set -eu
umask 022
cd "${0:A:h}/.."

app_name="预制菜装盘大师"
executable="TranslatorforOtome"
bundle_id="local.TranslatorforOtome"
min_macos="14.0"

# 版本号只在 build-app.sh 中维护一处，这里读取，避免两边不一致。
version=$(sed -n 's#.*<key>CFBundleShortVersionString</key><string>\([^<]*\)</string>.*#\1#p' scripts/build-app.sh | head -1)
build_number=$(sed -n 's#.*<key>CFBundleVersion</key><string>\([^<]*\)</string>.*#\1#p' scripts/build-app.sh | head -1)
if [[ -z "$version" || -z "$build_number" ]]; then
    print -u2 "无法从 scripts/build-app.sh 读取版本号。"
    exit 1
fi

signing_identity="${SIGNING_IDENTITY:-}"
if [[ -z "$signing_identity" ]]; then
    if [[ "${ALLOW_ADHOC:-0}" == 1 ]]; then
        signing_identity="-"
        print -u2 "警告：使用临时签名，仅供自测，不要发布给用户。"
    else
        print -u2 "请设置 SIGNING_IDENTITY 为你的代码签名证书名称（步骤见 docs/release.md）。"
        print -u2 "可用证书："
        security find-identity -p codesigning >&2 || true
        exit 1
    fi
fi

log_dir="$HOME/Library/Logs/TranslatorforOtome"
mkdir -p "$log_dir"
release_log="$log_dir/release-$(date -u +%Y%m%dT%H%M%SZ)-$$.log"
exec > >(tee -a "$release_log") 2>&1
print "[release] version=$version build=$build_number started=$(date -u +%Y-%m-%dT%H:%M:%SZ)"

out_dir="$PWD/dist/release"
mkdir -p "$out_dir"
work=$(mktemp -d "$PWD/dist/.release.XXXXXX")
trap 'rm -rf "$work"' EXIT

# 1. 分别编译两种架构，再合并成一个通用二进制。
binaries=()
for arch in arm64 x86_64; do
    triple="$arch-apple-macosx$min_macos"
    scratch="$PWD/.build/release-$arch"
    print "[release] building $triple"
    swift build -c release --product "$executable" --disable-sandbox --triple "$triple" --scratch-path "$scratch"
    binaries+=("$(swift build -c release --triple "$triple" --scratch-path "$scratch" --show-bin-path)/$executable")
done
app="$work/$app_name.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
lipo -create "${binaries[@]}" -output "$app/Contents/MacOS/$executable"
lipo -info "$app/Contents/MacOS/$executable"

# 2. 图标。
xcrun swiftc -O -module-cache-path "$PWD/.build/update-modules" scripts/build-icon.swift -o "$work/build-icon"
"$work/build-icon" "$work/icon"
/usr/bin/iconutil -c icns "$work/icon/AppIcon.iconset" -o "$app/Contents/Resources/AppIcon.icns"

# 3. Info.plist（键与 build-app.sh 保持一致）。
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$bundle_id</string>
<key>CFBundleName</key><string>$app_name</string>
<key>CFBundleDisplayName</key><string>$app_name</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleExecutable</key><string>$executable</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$build_number</string>
<key>LSMinimumSystemVersion</key><string>$min_macos</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"

# 4. 签名并校验。签名身份固定时，用户更新后录屏权限可以保留。
codesign --force --timestamp=none --sign "$signing_identity" "$app"
codesign --verify --strict --verbose=2 "$app"
print "[release] designated requirement: $(codesign -d -r- "$app" 2>&1 | sed -n 's/^.*designated => //p')"

# 5. 生成 DMG：应用 + 指向 /Applications 的快捷方式，用户拖过去即可安装。
dmg_root="$work/dmg"
mkdir -p "$dmg_root"
ditto "$app" "$dmg_root/$app_name.app"
ln -s /Applications "$dmg_root/Applications"
dmg="$out_dir/$app_name-$version.dmg"
rm -f "$dmg"
hdiutil create -volname "$app_name" -srcfolder "$dmg_root" -fs HFS+ -format UDZO -ov "$dmg"
codesign --force --timestamp=none --sign "$signing_identity" "$dmg"
codesign --verify --verbose=2 "$dmg"
hdiutil verify "$dmg"

(cd "$out_dir" && shasum -a 256 "${dmg:t}" > "${dmg:t}.sha256")
print "[release] 完成：$dmg"
print "[release] 校验值：$(cat "$dmg.sha256")"
print "[release] 日志：$release_log"
print "上传前请先在本机双击 DMG 安装一次，确认可以正常打开和识别。"
