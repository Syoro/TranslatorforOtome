# 发布安装包（给开发者）

> 面向开发者。普通用户的安装说明见 [README](../README.md)。

本项目不使用付费的 Apple Developer 账号，用**自签名证书**签名后发布 DMG。

- 自签名**不能**消除用户首次打开时的系统拦截，用户仍需按 README 第二步点「仍要打开」一次。
- 自签名**能**固定签名身份：只要一直用同一张证书，用户更新新版后录屏权限会保留。临时签名（`-`）每次构建身份都会变，用户每次更新都要重新授权。

## 一、生成自签名证书（只做一次）

在你的 Mac 上：

1. 打开「钥匙串访问」（启动台 → 其他，或用 Spotlight 搜索 “Keychain Access”）。
2. 菜单栏选 **钥匙串访问 → 证书助理 → 创建证书…**。
3. 填写：
   - 名称：例如 `Syoro Code Signing`（后面要用，记住它）
   - 身份类型：**自签名根证书**
   - 证书类型：**代码签名**
4. 点「创建」→「继续」→「完成」。证书会出现在「登录」钥匙串的「我的证书」里。
5. 双击这张证书，展开「信任」，把 **代码签名** 设为 **始终信任**，关闭窗口并输入密码确认。
6. 在终端确认证书可用：

   ```sh
   security find-identity -v -p codesigning
   ```

   输出里应能看到 `"Syoro Code Signing"`。

### 备份证书（非常重要）

在「我的证书」里右键这张证书 → **导出…** → 选 `.p12` 格式并设置密码，把文件保存到安全的地方（不要放进本仓库）。

**证书丢了就无法再生成“同一个”签名身份**，所有用户下次更新都要重新授予录屏权限。换电脑时，双击 `.p12` 导入，再重复第 5 步设置信任。

## 二、生成安装包

```sh
cd TranslatorforOtome
SIGNING_IDENTITY="Syoro Code Signing" ./scripts/release.sh
```

脚本会：

1. 分别编译 Apple 芯片（arm64）和 Intel（x86_64）版本，用 `lipo` 合成通用二进制；
2. 生成图标和 `Info.plist`，版本号从 `scripts/build-app.sh` 读取（版本只在那里维护）；
3. 用指定证书签名并校验 `.app`；
4. 生成带「Applications」快捷方式的 DMG，签名并校验；
5. 输出到 `dist/release/预制菜装盘大师-<版本>.dmg`，同时生成 `.sha256` 校验文件。

第一次签名时系统可能弹窗询问 “codesign 想要使用钥匙串中的密钥”，点 **始终允许**。

构建日志保存在 `~/Library/Logs/TranslatorforOtome/release-*.log`。

本脚本不会替换 `dist/预制菜装盘大师.app`（开发版），不退出任何进程，也不重置录屏权限。

### 开发版也用同一张证书

`build-app.sh` 在签名身份变化时会执行 `tccutil reset ScreenCapture local.TranslatorforOtome`。开发版和发布版共用同一个 Bundle ID，所以这会把你本机「应用程序」里那份发布版的录屏权限也一起清掉。建议开发版也固定用同一张证书：

```sh
SIGNING_IDENTITY="Syoro Code Signing" ./scripts/run-app.sh
```

## 三、发布前自测

1. 双击生成的 DMG，把应用拖到「应用程序」，打开一次。
2. 确认首次打开、录屏授权、加载文件、框选、自动识别都正常。
3. 用旧版本覆盖安装新版本，确认**不需要**重新授予录屏权限。

## 四、上传到 GitHub Releases

仓库目前为私有，其他人无法看到 Releases。正式发给用户前，需要把仓库设为公开，或另建一个公开仓库专门放安装包。GPL-3.0 要求向拿到程序的人提供源代码，公开源码仓库可以满足这一点。

网页方式：仓库页面 → Releases → Draft a new release → 填写标签（如 `v0.8.2`）和更新说明 → 上传 DMG 与 `.sha256` → Publish。

命令行方式（需要已登录 `gh`）：

```sh
gh release create v0.8.2 "dist/release/预制菜装盘大师-0.8.2.dmg" "dist/release/预制菜装盘大师-0.8.2.dmg.sha256" \
  --title "预制菜装盘大师 0.8.2" --notes "更新内容见 CHANGELOG.md"
```

## 发布新版本的流程

1. 在 `scripts/build-app.sh` 的 `Info.plist` 中更新 `CFBundleShortVersionString`（如 `0.8.3`），并把 `CFBundleVersion` 加 1。
2. 把 `CHANGELOG.md` 中「未发布」的内容整理为新版本章节。
3. 提交并推送代码。
4. 按第二、三、四步构建、自测、上传。**始终使用同一张证书。**
