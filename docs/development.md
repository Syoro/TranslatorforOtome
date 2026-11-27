# 预制菜装盘大师 · 开发说明

> 面向开发者。普通用户请看项目根目录的 [README](../README.md)。

开发项目名为 `TranslatorforOtome`。独立的 macOS 预翻译对白查看器。已有投屏画面 → 框选对白 → Apple Vision 本地日文 OCR → 预翻译文件匹配 → 置顶译文窗。无需在线翻译服务，不捆绑任何游戏文本。新版代码启动时尝试恢复上次成功加载的预翻译文件，仅显示白色实心、细彩色外轮廓的译文。

> 当前交付：0.8.2 已构建并完成打包，等待用户手动测试。根据用户最新要求，Codex 只修改代码和构建，不自动运行单元测试、基准测试或操作 UI 验证。运行时默认记录本地日志，便于根据手动测试反馈定位问题。

应用显示名、窗口和菜单名为 **预制菜装盘大师**，图标为雾蓝色纯底上的白色 `^_−☆`。生成脚本见 `scripts/build-icon.swift`，构建时导出全部标准 macOS 图标尺寸并打包为 AppIcon.icns。预览生成在 `dist/AppIconPreview.png`。项目目录、内部可执行文件、Bundle ID、偏好域与日志目录继续使用 TranslatorforOtome，保留原有设置和文件恢复记录。

## 项目结构

```text
TranslatorforOtome/
├── .git/                         # 本地 Git 仓库：保存提交、分支和历史
├── .gitignore                    # 不纳入版本管理的生成文件
├── AGENTS.md                     # 构建交付、用户手动测试及日志规则
├── Package.swift                 # Swift Package 配置与模块依赖
├── README.md                     # 面向普通用户的安装与使用说明
├── CHANGELOG.md                  # 按版本整理的更新记录
├── LICENSE                       # GPL-3.0 许可证
├── Sources/
│   ├── CSQLite/
│   │   ├── module.modulemap      # 将系统 SQLite 暴露为 Swift 模块
│   │   └── shim.h                # 导入系统 sqlite3.h
│   ├── TranslationCore/
│   │   └── TranslationStore.swift # 预翻译文件读取和文本匹配
│   └── TranslatorforOtome/
│       ├── main.swift            # 应用入口、界面、文件切换和自动识别
│       ├── ScreenOCR.swift       # 框选、截图与日文 OCR
│       ├── ScreenChangeMonitor.swift # 小图比较、等待稳定、去重与有限出字探测
│       ├── SubtitleTypography.swift # 字体、细外描边与三行窗口尺寸
│       ├── SubtitleSurface.swift    # 透明文本/视口清屏、滚动重绘与残影诊断
│       ├── SubtitleWindow.swift     # 无边框模式仍允许点击恢复窗口焦点
│       ├── DiagnosticLog.swift     # 本地运行日志、错误与耗时、日志轮转
│       └── Preferences.swift     # 外观设置、偏好窗口与自动保存
├── Tests/
│   ├── TranslationCoreTests/
│   │   └── main.swift            # 可独立运行的核心功能检查
│   ├── AppearanceChecks/
│   │   └── main.swift            # 透明默认值、迁移及外观保存检查
│   ├── OCRBenchmark/
│   │   └── main.swift            # 合成图片 OCR 耗时基线（尚未执行）
│   └── ScreenCaptureErrorChecks/
│       └── main.swift            # 权限、截图和 OCR 错误分类检查
├── scripts/
│   ├── build-app.sh              # 编译、生成图标并签名中文名称 .app
│   ├── release.sh                # 生成给用户下载的通用二进制 DMG（不替换开发版）
│   ├── build-icon.swift          # 雾蓝纯色底 + 白色 ^_−☆，导出 PNG / iconset
│   ├── check-capture-errors.sh   # 不截图的错误分类检查
│   ├── check-appearance.sh       # 独立偏好域的外观检查
│   ├── benchmark-ocr.sh          # 现有 OCR 合成图片基线
│   ├── app-lifecycle.swift       # 更新时仅停止管理路径中的旧应用
│   └── run-app.sh                # 构建、清理旧版本并启动当前应用
├── docs/
│   ├── development.md            # 本文件：开发者说明、结构、构建与诊断
│   ├── release.md                # 自签名证书、生成 DMG 与上传 Releases
│   ├── design.md                 # 已确认需求与首版技术设计
│   ├── verification.md           # 验证结果和未验证的场景
│   └── plans/
│       ├── 2026-10-14-preferences-design.md # 外观偏好设计
│       ├── 2026-10-14-resizable-dialogue-design.md # 文本框缩放设计
│       ├── 2026-10-14-compact-window-design.md # 小窗口布局设计
│       ├── 2026-10-15-translation-overlay-design.md # 仅译文窗口与文件恢复设计
│       └── 2026-10-15-subtitle-update-design.md # 细轮廓、三行窗口及更新流程
├── .build/                       # Swift 编译缓存（生成，不提交）
└── dist/
    └── 预制菜装盘大师.app          # 可运行的应用包（生成，不提交）
```

### 主要文件说明

| 文件 | 职责与修改场景 |
| --- | --- |
| [Package.swift](../Package.swift) | 声明 macOS 14 最低版本、应用与检查程序，以及 SQLite、翻译核心之间的依赖。调整构建目标时修改。 |
| [TranslationStore.swift](../Sources/TranslationCore/TranslationStore.swift) | 只读加载 SQLite 或 JSON，生成内存快照；处理 Unicode、空白、精确匹配、编辑距离与歧义过滤，并执行 OCR 友好键比较、起点受限的模糊前缀对齐和候选歧义判断。新增文件格式或调整匹配规则时修改。 |
| [main.swift](../Sources/TranslatorforOtome/main.swift) | 创建 AppKit 置顶窗口；管理文件选择、文件替换、选区、自动识别定时器与旧任务结果；提供 `--check-file` 命令行入口。管理单一译文区、图标操作栏、描边样式和上次文件恢复。调整界面或识别流程时修改。 |
| [ScreenOCR.swift](../Sources/TranslatorforOtome/ScreenOCR.swift) | 管理各显示器上的框选面板；通过 ScreenCaptureKit 截取指定区域并排除自身应用；通过 Vision 识别与排列日文文本。调整选区、截图或 OCR 时修改。 |
| [ScreenChangeMonitor.swift](../Sources/TranslatorforOtome/ScreenChangeMonitor.swift) | 生成小尺寸灰度采样，比较前后画面与已处理画面；等待稳定、跳过重复 OCR，并为持续出字保留有限探测。 |
| [Preferences.swift](../Sources/TranslatorforOtome/Preferences.swift) | 管理底色、不透明度、译文字号、描边颜色及粗细、图标不透明度、逐字对白开关和比例；创建设置窗口，使用 UserDefaults 保存与恢复偏好。调整外观设置时修改。 |
| [SubtitleTypography.swift](../Sources/TranslatorforOtome/SubtitleTypography.swift) | 优先使用本机苹方字体，先画彩色轮廓再画白字，计算当前字号的三行译文初始窗口高度。 |
| [SubtitleWindow.swift](../Sources/TranslatorforOtome/SubtitleWindow.swift) | 无边框字幕窗口仍可成为 key/main window，允许点击译文恢复标题栏和图标。 |
| [SubtitleSurface.swift](../Sources/TranslatorforOtome/SubtitleSurface.swift) | 透明文字和滚动视口先清除旧像素再绘制，滚动后显式重绘可见文档，避免旧描边、旧行残留。 |
| [DiagnosticLog.swift](../Sources/TranslatorforOtome/DiagnosticLog.swift) | 写入按行 JSON 日志，记录会话、阶段耗时和错误域/编号；单文件 2 MiB 轮转并保留 3 个备份，不记录截图及对白正文。 |
| [CSQLite](../Sources/CSQLite/module.modulemap) | 系统 SQLite 的桥接声明和头文件，不包含第三方 SQLite 源码。 |
| [核心检查程序](../Tests/TranslationCoreTests/main.swift) | 检查文本归一化、模糊匹配、冲突过滤、JSON 格式、文件替换、SQLite 只读和非法输入；不依赖 XCTest，可在 Command Line Tools 环境运行。 |
| [build-app.sh](../scripts/build-app.sh) | 构建 release 应用，生成 `Info.plist`，复制可执行文件并使用指定证书或本机临时签名。调整应用版本、标识或打包流程时修改。 |
| [release.sh](../scripts/release.sh) | 分别编译 arm64 与 x86_64 并合并为通用二进制，用固定证书签名 .app 与 DMG，输出到 `dist/release/`；版本号读取自 build-app.sh，不替换开发版、不重置权限。步骤见 [release.md](release.md)。 |
| [app-lifecycle.swift](../scripts/app-lifecycle.swift) | 更新前退出本应用在固定管理路径中的进程，不删除其他路径的应用。 |
| [run-app.sh](../scripts/run-app.sh) | 先执行构建和旧版本替换，再打开固定管理路径中的应用。 |
| [错误分类检查](../scripts/check-capture-errors.sh) | 编译并执行模拟错误检查，区分明确权限拒绝、其他截图错误和 OCR 错误，不捕获用户屏幕。 |
| [design.md](design.md) | 记录需求边界、模块设计、数据流程及验证方案。 |
| [verification.md](verification.md) | 记录实际验证环境、通过的检查与尚需实测的功能。 |
| [CHANGELOG.md](../CHANGELOG.md) | 面向使用者的版本更新摘要；每次功能或文档更新时同步维护。 |
| [.gitignore](../.gitignore) | 排除 `.build/`、`dist/`、`.swiftpm/` 和 `.DS_Store`。个人预翻译文件应放在项目之外。 |

运行流程：`main.swift` 接收选区 → `ScreenOCR.swift` 截图 → `ScreenChangeMonitor.swift` 判断是否执行 OCR → `ScreenOCR.swift` OCR → `TranslationStore.swift` 查询译文 → `main.swift` 显示结果。`TranslationCore` 不依赖 AppKit、Vision 或 ScreenCaptureKit。

## Git 与更新记录

本目录有独立的 `.git` 仓库，与 LunaTranslator 分开管理。Git 保存每次提交的实际文件差异；[CHANGELOG.md](../CHANGELOG.md) 汇总各版本的功能与文档变化。远程仓库为 [Syoro/TranslatorforOtome](https://github.com/Syoro/TranslatorforOtome)。2026-10-25 创建并以 Private（私有）状态上传，保留全部既有提交；在用户明确决定公开前保持私有。未获授权的账号不能查看或下载。远程默认分支为 `main`，当前本地开发分支 `codex/macos-prototype` 跟踪 `origin/main`；后续在本项目目录中使用 `git push origin HEAD:main` 上传已提交的更新。预翻译数据库、截图、日志、`.build/` 和 `dist/` 不在此次上传范围内。

在项目目录中查看历史：

```sh
git status --short                # 查看尚未提交的改动
git log --oneline --decorate      # 查看提交历史
git show <提交编号>               # 查看某次提交的说明和文件差异
```

后续更新时，同步修改相关说明与 `CHANGELOG.md`。根据最新协作规则（见 [AGENTS.md](../AGENTS.md)），Codex 完成代码修改后仅构建交付，由用户手动测试；不默认执行测试脚本、基准或 UI 验证。构建成功不代表功能已经通过测试。提交明确的文件：

```sh
git add <改动文件> CHANGELOG.md
git commit -m "说明这次更新的具体内容"
```

新增功能和修复先记录在 `CHANGELOG.md` 的“未发布”部分；发布时整理成版本章节，并同步更新 `scripts/build-app.sh` 中生成的版本信息。

## 构建与运行

需要 macOS 14 或以上，以及 Xcode Command Line Tools（`xcode-select --install`）。无需第三方依赖。

```sh
cd TranslatorforOtome
./scripts/run-app.sh
```

1. 首次使用点击文件夹图标，选择自己的 SQLite 或 JSON；以后启动会尝试恢复上次成功选择的文件。文件或所在目录不存在、文件损坏或无法读取时，回到“请选择预翻译文件”状态。可再次点击替换文件；替换失败时旧文件仍可用。
2. 点击框选图标，拖动选中单个显示器上的横排对白，避开姓名和菜单。Esc 取消。
3. 点击识别图标识别一次；点击播放图标开始自动识别，暂停图标停止自动识别。悬停图标可查看说明。
4. 首次截图需要屏幕录制权限。若系统提示或识别失败，请在“系统设置 → 隐私与安全性 → 屏幕录制”（部分版本名为“屏幕与系统音频录制”）中允许本应用，再退出并重新打开。

应用窗口置顶，截图排除自身窗口。它不实现投屏；请先用自己的投屏方式显示游戏。

### 更新与旧版本清理（已构建，功能待用户手动测试）

通过 `./scripts/run-app.sh` 更新并启动。首次中文名称更新会检查并迁移本项目 `dist/TranslatorforOtome.app` 旧包，成功后使用 `dist/预制菜装盘大师.app`；不改动其他目录副本。新包通过签名验证后清理旧备份，失败时恢复旧路径，恢复失败时保留备份目录。构建脚本先在临时目录打包、验证签名，再退出 `dist/预制菜装盘大师.app` 的旧进程并替换旧应用包；成功后移除临时旧包，安装失败或中断时尽量恢复旧包。构建或签名失败发生在替换之前，原应用不受影响。

如果新旧签名身份校验条件不同，安装成功后只执行 `tccutil reset ScreenCapture local.TranslatorforOtome`，清理本应用的旧录屏授权；不重置其他应用权限，也不删除用户偏好、预翻译文件或源代码。**这不会自动授予新版录屏权限，你仍需要在系统提示中授权。**

只管理本项目 `dist` 下的正式应用，不扫描卸载 `/Applications` 等其他目录的副本；发现其他路径的同名运行实例会提示。仅替换应用包并不能保证权限沿用，固定签名证书仍是减少更新后反复授权的方案。

## 译文窗口与图标

窗口仅显示译文；OCR 原文只用于匹配，不显示原文区或分隔线。译文使用本机可用的苹方（中等字重）或中文黑体替代字体，先画细彩色轮廓、再用白色实心字覆盖内部，描边色和外沿粗细可自定义；长文本按译文视口宽度自动逐字折行（包含没有空格的长句），窗口缩放和字号变化后重新排版；超过可见高度时纵向滚动，支持选择和复制。下一条成功译文出现时才替换当前正文并回到开头。画面变化、空白、等待确认、未匹配和识别错误只更新状态图标，不清空或覆盖最后一条成功译文；暂停、重新框选和替换预翻译文件也保留正文，直到下一条结果。针对透明背景换句重叠的反馈，0.7.2 为文本和滚动视口设置独立透明绘图表面，绘制前清除旧像素；换句时完整重绘视口，滚动后重绘可见文字，处理长句变短句和旧描边残留。替换过程不插入空字符串帧。实际视觉效果待用户手动确认。拖动窗口边缘可改变译文区大小，字号单独设置。

主窗口从左到右提供六个图标：打开/替换预翻译文件、框选区域、识别一次、开始/停止自动识别、偏好设置、当前状态。图标不显示方形边框或底片，颜色跟随文字描边，默认 100% 不透明；可在偏好设置单独调整 0–100% 不透明度。每个图标都有悬停说明和辅助功能名称。状态图标可查看文件名、选区和详细错误信息。

默认窗口宽度为 **420 点**，高度按当前字号的 **三行译文＋一行图标** 计算；**Command+0** 使用 260 点宽的三行小窗口，**Command+1** 恢复三行默认窗口。窗口最小尺寸仍为 260×140 点，图标操作栏保留，长译文可滚动或手动拉大窗口。

## 非聚焦时仅显示译文

主译文窗口失去焦点（例如回到游戏、切换其他应用或打开偏好窗口）时，自动隐藏应用标题栏、关闭/最小化/缩放三个按钮、六个操作图标、阴影、背景及滚动条，只显示透明底上的译文。窗口仍置顶，自动识别和旧译文保留逻辑继续运行。

点击可见译文文字重新聚焦，或点击 Dock 中的“预制菜装盘大师”，恢复正常窗口与图标。聚焦后恢复你设定的底色、底色不透明度、图标颜色/不透明度；这些偏好不会被自动模式覆盖，Command+, 仍可打开设置。

切换时保留内容区的屏幕位置与尺寸，隐藏图标的布局空间仍保留，以避免文字上下跳动。非聚焦状态关闭背景拖动和窗口边框操作，聚焦后可继续移动、缩放。系统原生全屏状态只隐藏可见控件，不强行修改全屏 styleMask；最小化时不修改窗口样式。实际焦点恢复、切换位置、窗口边缘及全屏/最小化表现等待用户手动确认。

## 截图间隔、存储与内存

自动识别每 0.5 秒观察一次。上一轮截图、分析、OCR 或匹配尚未完成时跳过触发，不排队积压截图。前后小图足够接近、约 450 ms 没有显著变化时才走稳定识别；与已处理的稳定画面相同则跳过 OCR，但待确认的模糊候选会再识别一次。候选已通过首轮匹配时，无论背景是否稳定，下一次观察都优先复核，不再等待 1 秒出字探测窗口；仍需同一候选两次支持，忙时跳过规则不变。首次观察先等待下一帧。

持续出字或动画使画面难以稳定时，每 1 秒最多有限尝试一次 OCR/前缀匹配，保留提前显示能力。短暂停顿中的未匹配先作为等待，画面稳定约 1 秒后才在状态详情报告失败；正文始终保留已有译文。“识别一次”绕过稳定等待，立即识别。稳定只是图像判断，不保证整句已完整，模糊候选仍需两次支持。真实延迟取决于画面、处理耗时和候选确认，尚未测量新流程性能。

截图作为当前任务中的 CGImage 在内存里处理，执行识别时传给 Vision；另长期保留前一帧和上次识别帧的两份灰度采样用于比较，每份最多 192×96 字节（18 KiB），不是全尺寸截图历史。应用没有写出 PNG/JPEG 或将图片/采样内容写入日志的代码。任务结束后应用释放相应引用；系统图形缓冲和 Vision 可能保留缓存，内存占用不一定立即下降。实际峰值及长期稳定性尚未测量。

单张原始图像缓冲可按 bytesPerRow × height 计算；例如 1000×200 像素、每像素 4 字节时约 0.8 MB，此数不包含 OCR 中间数据、系统缓冲及预翻译索引。日志新增 image_buffer_bytes，仅为单张截图原始缓冲估算值，不是应用总内存。0.5 秒轮询提高处理频率，可能增加 CPU 和耗电，不代表截图会持续累积在内存。

## 偏好设置

点击齿轮图标，或从菜单 **预制菜装盘大师 → 偏好设置…** 打开；快捷键为 **Command+,**。

“逐字对白提前显示”本身保留在主设置区。它之后的提前显示比例、匹配相似度和说明文字收进 **更多**，初次打开默认收起；点击右侧箭头/“更多”展开，再点收起，窗口高度随内容调整，顶部位置保持。折叠只改变可见性，不影响设置值或匹配行为。“恢复默认”独立放在主设置区最下面，无论“更多”展开或收起都可见。

| 设置 | 调整方式 | 默认值 |
| --- | --- | --- |
| 窗口底色 | 点击“选择颜色…”打开 macOS 调色面板 | 系统窗口底色 |
| 底色不透明度 | 拖动滑块；0% 全透明、100% 不透明 | **0%，即完全透明** |
| 译文描边颜色 | 点击对应的“选择颜色…” | 蓝色 |
| 译文描边粗细 | 滑块或输入 0–4，按 Return 生效，精度 0.1 pt；0 关闭描边 | 0.7 pt |
| 译文字号 | 输入 8–72 的整数并按 Return，或用上下箭头微调 | 22 pt |
| 图标不透明度 | 拖动滑块；0% 完全隐藏、100% 不透明；隐藏后仍可用 Command+, 打开设置 | 100% |
| 逐字对白提前显示 | 勾选允许匹配原文开头；关闭后只匹配整句 | 开启 |
| 提前显示比例（更多内） | 拖动滑块，50–95%；按对齐前缀长度占比较键整句的比例计算 | 70%，已有设置保留 |
| 匹配相似度（更多内） | 拖动滑块，70–100%；越低越容忍错漏，也越容易误配；整句及前缀共用 | 85% |

文字内里固定白色，仅底色随不透明度变化。细外轮廓不使用空心字体。描边颜色、粗细与字号修改后重新应用于当前译文及后续输出；设置窗口保持不透明。修改实时生效、自动保存，重启恢复；“恢复默认”还原透明底色、白字、0.7 pt 蓝色描边和 22 pt 字号。

升级时保留旧译文字号和底色，并将新版初始不透明度设为 0；随后会记住你在新版设置的透明度。旧原文字号选项已移除。

## 上次预翻译文件恢复

只记忆成功加载的文件路径。启动时尝试异步加载该文件；路径或文件不可用时显示导入提示，不自动选其他文件。手动替换失败时保留原先有效的文件，成功替换后记住新路径。缺失文件的路径暂时保留，后续路径恢复时可再次自动载入。

**旧版本未保存文件路径，所以升级后需要手动选择一次，此后才会记住。** 自动恢复只涉及预翻译文件，不自动恢复选区或启动识别。个人文件及内容不会加入项目 Git 仓库。

## 文件格式

SQLite：LunaTranslator 的 `artificialtrans(id, source, machineTrans, ...)` 表。`machineTrans` 可以是旧版纯文本，也可以是 `{"rengong":"译文"}` 等引擎键值对象。

JSON：顶层为原文到译文的对象，译文可以是字符串或包含 `userTrans` / `machineTrans` 的对象。优先人工译文；多个机器引擎时优先 `rengong`，其余按键名排序选第一个非空字符串。

文件只读加载；本版本不自动监测文件修改。如文件更新，请重新打开。软件不把截图、文字或文件发送给云端。

## 匹配与限制

匹配顺序为原文精确键 → OCR 友好比较键 → 模糊整句或前缀对齐。OCR 友好键兼容全半角和空白、独立缺失的外层引号、重复句点/中点与省略号差异；不改写文件，不任意删除内部引号、假名区别或濁点。相同比较键若对应不同译文会拒绝匹配。

模糊匹配至少需要 8 个有效字母/数字字符（包括日文文字，不含标点）；相似度默认 85%、可调 70–100%。前缀模式允许原文开头有插入、删除和替换错误，尚未出现的尾部不计错，也不从任意句中片段开始对齐。移除了旧版前 8 字完全一致的候选限制。原文精确匹配和唯一的 OCR 友好键整句匹配不受模糊最少字数限制。

默认开启逐字提前显示，已对齐的前缀占整句比较键的比例默认需达到 70%（已有比例设置保留，可调 50–95%）。相似度与覆盖率是两个独立参数：例如 20 字中已出现前 14 字、1 字错误，对应前缀相似度约 93%、覆盖率 70%。这只是规则示例，不是实际游戏测试结果。

第一、第二候选相似度差不足 4 个百分点时继续等待；相同友好键和相同译文的重复记录合并，冲突译文分开比较。更长但覆盖率尚不足的共享前缀候选也参与歧义判断，避免误选短句。分数不是正确概率，降低阈值可能显示错误译文，缺少预翻译记录时无法生成新译文。

自动模式下模糊候选需连续两次指向同一原文，允许两次 OCR 文字不同；原文精确和唯一的友好键整句匹配可立即显示。“识别一次”直接展示达到规则的候选。同句继续增长、仍指向同一候选时保留译文；无候选、空画面、换文件/选区/匹配设置会清理相应确认状态，但不会清空已成功显示的译文。等待新候选确认或发生识别异常时也不覆盖正文。关闭提前显示后，仍可使用整句友好键与模糊匹配。

截图轮询为 0.5 秒，OCR 仍为 Apple Vision，未接入 Manga OCR，也没有宣称 OCR 速度或游戏命中率提高。支持日文横排、单个固定选区；跨显示器选区、竖排、HOOK 或内嵌翻译不在当前范围。新匹配器需根据用户手动使用日志评估延迟和效果。

本机构建默认使用临时签名，尚未进行 Developer ID 签名或公证。临时签名的身份随编译产物改变，系统设置中的旧授权开关即使仍打开，也可能不匹配新版应用。

### 更新后提示未获录屏权限

1. 完全退出 TranslatorforOtome（Command+Q）。
2. 在系统设置的“屏幕录制”或“屏幕与系统音频录制”列表中，关闭再打开 TranslatorforOtome 的开关。
3. 从本项目的 `dist/预制菜装盘大师.app` 重新启动应用并尝试识别。
4. 若仍提示系统拒绝截图，退出应用，从权限列表移除旧条目，再通过“+”添加当前的 `dist/预制菜装盘大师.app`，开启权限后重新启动。留意其他目录中同名应用的副本。

授权开关由用户在系统设置中开启；更新脚本仅在签名校验条件变化时重置本应用旧 ScreenCapture 授权，新版仍需用户重新授权。新版提示会区分“截图权限被系统拒绝”“截图失败”和“OCR 失败”，并显示错误域与编号。只有 ScreenCaptureKit 明确返回权限拒绝时才建议重新授权。

若本机已有有效的代码签名证书，可以让后续版本始终使用同一证书：

```sh
security find-identity -v -p codesigning
SIGNING_IDENTITY="你的代码签名证书名称" ./scripts/build-app.sh
```

从临时签名切换到证书签名后仍可能需要重新授权一次。脚本不创建证书，也不改变信任设置；指定的证书不可用时构建失败，不静默回退临时签名。固定签名身份可减少更新造成的授权失效，但不能绕过系统权限。

## 手动测试与诊断日志

日志保存在当前用户的 **`~/Library/Logs/TranslatorforOtome/`**。可在应用菜单选择 **预制菜装盘大师 → 打开日志文件夹**（**Command+L**）；状态图标的详情也显示日志路径。

| 文件 | 内容 |
| --- | --- |
| `app.log` | 启动后自动记录的运行日志，每行一个 JSON 对象；达到 2 MiB 后轮转为 `app.log.1`，最多保留 3 个备份。 |
| `build-日期T时间Z-进程号.log` | 每次构建与更新的独立日志，包含编译输出、签名变化、旧进程清理、应用替换和本应用授权清理结果。文件名时间为 UTC（Z）。 |

运行日志的时间戳使用 `+08:00`，包含会话 ID、进程号、事件和结构化字段：

- `app_start` / `window_ready`：版本、系统、应用路径、字体和初始尺寸。
- `file_load_*` / `file_restore_*`：文件名、记录数、是否为自动恢复、耗时及错误域/编号；不记录完整预翻译路径或内容。
- `region_selected`：显示器、选区位置和尺寸；不保存截图。
- `automatic_started` / `automatic_stopped`：识别启停和当前轮询间隔。
- `scan_completed`：截图、OCR、逐字前缀匹配、稳定等待、匹配及单次总耗时（毫秒），图像像素尺寸、字符数和匹配状态/分数；`fuzzy_prefix_match` 表示模糊前缀提前显示，`ocr_key_match` 表示友好键整句命中，`prefix_coverage` 为对齐覆盖率；`waiting_for_candidate` 表示等待同一模糊候选再次得到支持；**不记录识别原文或译文正文**。
- 匹配诊断字段：`match_reason`、`candidate_count`（搜索分数下限以上的去重候选数）、`searched_candidates`、`best_score`、`runner_up_score`、`best_coverage`、`matching_similarity`、`minimum_coverage`、`candidate_support`。未命中原因区分 `too_short`、`low_similarity`、`low_coverage`、`ambiguous`、`exact_conflict` / `ocr_key_conflict` 和 `no_candidate_above_search_floor`；搜索下限以下的最高分不计算、不宣称已查明具体错字。
- 画面分析字段：`frame_reason`、`frame_stable`、`frame_quiet_ms`、`frame_mean_difference`、`frame_changed_fraction`、`frame_analysis_ms`；区分 `first_observation`、`waiting_for_frame`、`stable_frame`、`unchanged_frame`、`candidate_confirmation`、`candidate_recheck`（变化画面中的优先复核）、`typing_probe` 和 `analysis_unavailable`。没有执行 OCR 的观察帧仍记录 scan_completed，但不计为 OCR 失败。
- 显示字段：`had_previous_translation`、`translation_replaced`；`rejection_deferred` 表示暂缓未匹配提示，`waiting_for_dialogue` 表示对白仍在显示。仅下一条成功译文可替换已有正文。
- `scan_failed`：失败阶段、系统权限预检结果、错误域及编号和底层错误链。权限预检仅用于诊断，不直接决定是否允许截图。
- `translation_updated` / `subtitle_draw` / `subtitle_surface_cleared`：更新前后字符数及视图尺寸、绘制修订号、TextKit 绘制字形数/字体/描边粗细及清屏回调尺寸；不记录正文。相同 display_revision 用于关联一次更新和重绘，日志出现不代表用户可见效果已验证。
- `preferences_more_toggled`：记录“更多”展开/收起状态，不修改偏好值。
- `window_presentation_changed`：焦点、控件可见性、是否仅字幕及内容区尺寸，便于定位模式切换。
- `appearance_changed` / `app_terminate`：样式修改与正常退出。未捕获的 Objective-C 异常记录名称和调用栈；这不替代 macOS 自身的完整崩溃报告。

请你手动重点查看：白色实心字与细彩色外沿是否符合预期、初始窗口是否约为三行、六个图标和悬停说明是否正常、重启是否恢复文件，以及新版的录屏授权是否可用。出现问题时，告诉我操作和大概时间，我会读取对应 `app.log` 与构建日志定位；如果程序直接崩溃，再结合 `~/Library/Logs/DiagnosticReports/` 下本应用的系统报告。

OCR 的实际耗时会随你的手动使用记录，当前未运行新的 OCR 基准，也没有宣称速度已提升。后续根据真实日志决定优化点。

## 开发检查脚本（不自动执行）

保留以下脚本供开发参考；根据用户最新要求，Codex 不自动执行，界面及功能由用户手动测试：

```sh
swift run --disable-sandbox TranslationCoreChecks
./scripts/check-capture-errors.sh
./scripts/check-appearance.sh
swift run --disable-sandbox TranslatorforOtome --check-file "/绝对路径/预翻译.sqlite" "要查询的原文"
```

设计见 [docs/design.md](design.md)，实际检查结果见 [docs/verification.md](verification.md)。从 LunaTranslator 衍生的预翻译格式处理逻辑遵循原项目 GPL-3.0；许可证见 [LICENSE](../LICENSE)。


## 免费 OCR 与模糊匹配改进调研

已整理 [免费 OCR 候选、来源及模糊匹配方案](plans/2026-10-15-free-ocr-fuzzy-research.md)：优先改善允许错漏的前缀匹配，再增加可选本地 Manga OCR 后端；PaddleOCR、Tesseract 与 OCR.space 为备选。OCR 备选仍为调研方案，尚未安装模型或接入服务；模糊前缀及比较键已在 0.6.0 构建，设计见 [实现说明](plans/2026-10-16-fuzzy-prefix-design.md)，未运行测试。


## 延迟定位与多 OCR 源

2026-10-16 最近一次 0.7.0 手动运行会话（21:18–21:20）中，截图耗时中位数 56.4 ms、OCR 125.27 ms、匹配 6.52 ms；5 条含候选等待计时的记录中位数 1007.34 ms、最大 1516.78 ms。等待计时不是从游戏出字开始测得的总延迟，且不代表所有句子。主要已知优化点是候选优先复核，因此 0.7.1 增加下一观察周期复核路径；新版本改善幅度尚未实测。

多个 OCR 源更适合改善某个引擎经常漏读或错字的情况。串行调用会增加处理步骤，并行调用会增加资源消耗，均不会自动消除已有等待策略。当前优先改善调度，保留原 Apple Vision 及两次候选确认，不新增模型依赖或在线请求。若后续日志显示 OCR 错漏是主要原因，再考虑备用引擎。
