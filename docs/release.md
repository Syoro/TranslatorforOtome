# 发布安装包（给开发者）

> 面向开发者。普通用户的安装说明见 [README](../README.md)。
> 本文中的菜单和按钮名称按 **英文系统界面** 书写。

本项目不使用付费的 Apple Developer 账号，用**自签名证书**签名后发布 DMG。

- 自签名**不能**消除用户首次打开时的系统拦截，用户仍需按 README 第二步点「仍要打开」（英文系统为 **Open Anyway**）一次。
- 自签名**能**固定签名身份：只要一直用同一张证书，用户更新新版后录屏权限会保留。临时签名（`-`）每次构建身份都会变，用户每次更新都要重新授权。

## 一、生成自签名证书（只做一次）

在你的 Mac 上：

1. 打开证书助理，下面两种方法任选一种：
   - **方法一**：在 Terminal 运行 `open -a "Keychain Access"`，然后点屏幕左上角 苹果图标  右边加粗的 **Keychain Access** 菜单 → **Certificate Assistant ▸** → **Create a Certificate…**。
   - **方法二**：在 Terminal 运行 `open "/System/Library/CoreServices/Certificate Assistant.app"`，在弹出的窗口里选 **Create a Certificate**。

   > 找不到 **Certificate Assistant** 的常见原因：
   > - 打开的是新的 **Passwords** 应用，不是 **Keychain Access**。在 Spotlight 搜 “Keychain” 时 Passwords 常排在第一位。
   > - 在 **File** 菜单里找。它只在加粗的应用名菜单 **Keychain Access** 里。
   >
   > 两条命令都提示找不到时，运行 `mdfind -name "Certificate Assistant"` 查看它在当前系统中的位置。不同 macOS 版本的位置可能不同。
2. 进入 **Create a Certificate** 窗口后继续下一步。
3. 填写：
   - **Name**：例如 `Syoro Code Signing`（后面要用，记住它）
   - **Identity Type**：**Self-Signed Root**
   - **Certificate Type**：**Code Signing**
4. 点 **Create**，出现自签名证书的提示时点 **Continue**，最后点 **Done**。证书会出现在 **login** 钥匙串的 **My Certificates** 标签页里。
5. 双击这张证书，展开 **Trust**，把 **Code Signing** 设为 **Always Trust**。关闭窗口时输入开机密码确认。
6. 在 Terminal（终端）确认证书可用：

   ```sh
   security find-identity -v -p codesigning
   ```

   输出里应能看到 `"Syoro Code Signing"`，且末尾显示 `1 valid identities found`（或更多）。看不到的话，通常是第 5 步的信任设置没有保存。

### 备份证书（非常重要）

在 **My Certificates** 里右键这张证书 → **Export "Syoro Code Signing"…** → File Format 选 **Personal Information Exchange (.p12)** → **Save**，并设置一个导出密码。把文件保存到安全的地方（网盘或 U 盘，不要放进本仓库）。

**证书丢了就无法再生成“同一个”签名身份**，所有用户下次更新都要重新授予录屏权限。换电脑时，双击 `.p12` 导入到 login 钥匙串，再重复第 5 步设置 **Always Trust**。

## 二、生成安装包

```sh
cd TranslatorforOtome
SIGNING_IDENTITY="Syoro Code Signing" ./scripts/release.sh
```

脚本会：

1. 只编译 Apple 芯片（arm64）版本。没有 Intel Mac 可供测试，暂不发布 Intel 版；
2. 生成图标和 `Info.plist`，版本号从 `scripts/build-app.sh` 读取（版本只在那里维护）；
3. 用指定证书签名并校验 `.app`；
4. 生成带 **Applications** 快捷方式的 DMG，签名并校验；
5. 输出到 `dist/release/TranslatorforOtome-<版本>.dmg`，同时生成 `.sha256` 校验文件。文件名用英文，因为 GitHub 会删除附件文件名中的中文；打开 DMG 后显示的名称和应用名仍是「预制菜装盘大师」。

第一次签名时会弹窗提示 **codesign wants to sign using key "Syoro Code Signing" in your keychain**。输入开机密码后点 **Always Allow**（点 Allow 的话每次构建都会再问）。

构建日志保存在 `~/Library/Logs/TranslatorforOtome/release-*.log`。

本脚本不会替换 `dist/预制菜装盘大师.app`（开发版），不退出任何进程，也不重置录屏权限。

### 开发版也用同一张证书

`build-app.sh` 在签名身份变化时会执行 `tccutil reset ScreenCapture local.TranslatorforOtome`。开发版和发布版共用同一个 Bundle ID，所以这会把你本机 **Applications** 里那份发布版的录屏权限也一起清掉。建议开发版也固定用同一张证书：

```sh
SIGNING_IDENTITY="Syoro Code Signing" ./scripts/run-app.sh
```

## 三、发布前自测

本机生成的 DMG 不带“从网上下载”的标记，系统不会拦截，**直接双击本机文件测不出新用户的真实体验**。请按下面的方式测试：

1. **新建测试用户**：**System Settings → Users & Groups → Add User…**，建一个 Standard 账户。你自己的账户已有录屏权限和偏好设置，不能代表新用户。
2. **上传为草稿**：在 GitHub 仓库页面 → **Releases** → **Draft a new release**，上传 DMG 后点 **Save draft**。草稿只有你能看到。
3. **从网上下载**：切换到测试用户（菜单栏  → **Log Out**，或使用 Fast User Switching），用 Safari 登录 GitHub 打开草稿并下载 DMG。
4. **完全照着 README 操作**，逐项确认：
   - 双击后被拦截，**System Settings → Privacy & Security** 底部出现 **Open Anyway**；
   - **Privacy & Security → Screen & System Audio Recording** 中可以打开本应用的开关，退出重开后可以识别；
   - 加载预翻译文件、框选、识别一次、自动识别都正常。
   记下任何与说明书不一致或让人困惑的地方。
5. **测试升级**：把 `CFBundleVersion` 加 1 重新生成 DMG，在测试用户中拖入 **Applications** 选 **Replace**，确认**不需要**重新授予录屏权限，且上次使用的预翻译文件仍会自动恢复。
6. 测试中顺便截图（DMG 拖拽窗口、Open Anyway 按钮、录屏权限开关），用于替换 README 中的截图占位。注意 README 面向中文用户，如需中文界面截图，可把测试用户的系统语言设为简体中文（**System Settings → General → Language & Region**）。

## 四、上传到 GitHub Releases

仓库目前为私有，其他人无法看到 Releases。正式发给用户前，需要把仓库设为公开（仓库 **Settings** → 页面底部 **Danger Zone** → **Change visibility** → **Make public**），或另建一个公开仓库专门放安装包。GPL-3.0 要求向拿到程序的人提供源代码，公开源码仓库可以满足这一点。

网页方式：仓库页面 → **Releases** → **Draft a new release** → **Choose a tag** 输入新标签（如 `v0.8.2`）→ 填写 **Release title** 和说明 → 把 DMG 与 `.sha256` 拖到附件区 → **Publish release**。如果第三步已有草稿，直接编辑草稿后发布即可。

命令行方式（需要已登录 `gh`）：

```sh
gh release create v0.8.2 "dist/release/TranslatorforOtome-0.8.2.dmg" "dist/release/TranslatorforOtome-0.8.2.dmg.sha256" \
  --title "预制菜装盘大师 0.8.2" --notes "更新内容见 CHANGELOG.md"
```

发布后用 Safari 的私密窗口（**File → New Private Window**）打开 Releases 页面，确认未登录也能看到并下载。

## 发布新版本的流程

1. 在 `scripts/build-app.sh` 的 `Info.plist` 中更新 `CFBundleShortVersionString`（如 `0.8.3`），并把 `CFBundleVersion` 加 1。
2. 把 `CHANGELOG.md` 中「未发布」的内容整理为新版本章节。
3. 提交并推送代码。
4. 按第二、三、四步构建、自测、上传。**始终使用同一张证书。**
