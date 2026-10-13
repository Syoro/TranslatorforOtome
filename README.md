# TranslatorforOtome

独立的 macOS 预翻译对白查看器。已有投屏画面 → 框选对白 → Apple Vision 本地日文 OCR → 预翻译文件匹配 → 置顶译文窗。无需在线翻译服务，不捆绑任何游戏文本，启动不加载文件。

## 构建与运行

需要 macOS 14 或以上，以及 Xcode Command Line Tools（`xcode-select --install`）。无需第三方依赖。

```sh
cd TranslatorforOtome
./scripts/build-app.sh
open dist/TranslatorforOtome.app
```

1. 点击“打开预翻译文件”，选择自己的 SQLite 或 JSON。可再次点击替换文件；替换失败时旧文件仍可用。
2. 点击“框选对白区域”，拖动选中单个显示器上的横排对白，避开姓名和菜单。Esc 取消。
3. 点击“识别一次”验证识别效果，再点击“开始自动识别”。
4. 首次截图需要屏幕录制权限。若系统提示或识别失败，请在“系统设置 → 隐私与安全性 → 屏幕录制”（部分版本名为“屏幕与系统音频录制”）中允许本应用，再退出并重新打开。

应用窗口置顶，截图排除自身窗口。它不实现投屏；请先用自己的投屏方式显示游戏。

## 文件格式

SQLite：LunaTranslator 的 `artificialtrans(id, source, machineTrans, ...)` 表。`machineTrans` 可以是旧版纯文本，也可以是 `{"rengong":"译文"}` 等引擎键值对象。

JSON：顶层为原文到译文的对象，译文可以是字符串或包含 `userTrans` / `machineTrans` 的对象。优先人工译文；多个机器引擎时优先 `rengong`，其余按键名排序选第一个非空字符串。

文件只读加载；本版本不自动监测文件修改。如文件更新，请重新打开。软件不把截图、文字或文件发送给云端。

## 匹配与限制

先处理空白、换行、Unicode 全半角，再精确查询。至少 8 个字符的文本才允许模糊匹配，阈值 90%，近似候选过于接近则显示“未找到可靠译文”。模糊匹配仍可能出错，请查看原文与匹配提示。数据库有遗漏时无法生成缺失译文。

自动模式要求连续两次 OCR 结果一致，可减少逐字对白干扰，但停顿中的半句仍可能触发查询。首版主要支持日文横排、单个固定选区；不处理跨显示器选区、竖排、HOOK 或内嵌翻译。字体、压缩、注音、背景和系统 OCR 版本都会影响识别。真实投屏与权限流程需要用户实测。

本机构建使用临时签名，尚未进行 Developer ID 签名或公证。重编译后系统可能要求重新授予屏幕录制权限。

## 验证

```sh
swift run --disable-sandbox TranslationCoreChecks
swift run --disable-sandbox TranslatorforOtome --check-file "/绝对路径/预翻译.sqlite" "要查询的原文"
```

设计见 `docs/design.md`。从 LunaTranslator 衍生的预翻译格式处理逻辑遵循原项目 GPL-3.0；许可证见 LICENSE。
