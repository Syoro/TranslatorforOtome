# 失焦仅显示译文

用户要求主窗口非 focus 时隐藏应用名称的外框、关闭/最小化/最大化按钮和所有操作图标，只保留翻译结果。沿用仅编译构建、用户手动测试规则。

## 呈现方式

监听主窗口 become/resign key 与应用 become/resign active，主窗口 isKeyWindow 且应用 isActive 时显示正常界面。失焦切换 borderless，隐藏 toolbarStack、标题和标准按钮，将背景暂时设为 clear，关闭阴影与滚动条。聚焦恢复 titled/closable/miniaturizable/resizable 及用户背景和图标配置，不修改已保存偏好。

SubtitleWindow 覆盖 canBecomeKey/canBecomeMain，使无边框模式仍可通过点击译文获得焦点。Dock reopen 主动 makeKeyAndOrderFront，保留菜单 Command+, 入口。失焦时不启用忽略鼠标事件，用户可恢复操作；关闭背景拖动，避免点击字幕时意外拖动。

## 几何与布局

切换前保存当前 contentRect 的屏幕坐标，用新 styleMask 的 frameRect 包住同一内容矩形，避免因标题栏高度变化而移动文字。对应切换有/无标题栏的最小 frame size。工具栏放入固定 208×26 透明占位视图，隐藏其内部 stack 不移除占位，避免正文重新分配空间。同步文本容器宽度并完整重绘透明表面。

使用 CATransaction 禁用隐式动画，并通过 updatingWindowPresentation 守卫避免样式变化递归处理焦点回调。初始化阶段布局未就绪时不处理；最小化窗口不切样式，恢复时强制更新；原生全屏时不覆盖 fullScreen styleMask，只调整控件可见性及背景，退出全屏后强制同步。

## 范围与日志

仅改变主窗口呈现，不停止 OCR，不清空正文，不影响预翻译文件或原有匹配逻辑。打开偏好/颜色窗口会使主窗口非 key，此时主窗口仅保留译文，设置窗口正常工作。失焦不显示滚动条；需要操作时点击文字或 Dock 恢复。

记录 window_presentation_changed 的 focused、controls_visible、subtitle_only、content_width、content_height，不记录正文。焦点恢复、文字是否跳动、缩放/最小化/全屏、透明窗口边框与绘图残影均未实测，由用户手动确认。
