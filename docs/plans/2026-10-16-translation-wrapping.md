# 长译文自动折行

用户反馈长译文不换行，要求修复。保留三行初始窗口、字号、描边、透明度及识别流程。

显式配置 NSTextContainer 与段落为 byCharWrapping，容器高度不随视图限制、行数不限，文本视图只允许纵向增长。NSScrollView 禁止横向滚动。监听其 NSClipView 的 frameDidChangeNotification，在初始化布局、视口变化和正文/字号更新后，将文档视图宽度同步到视口，容器宽度扣除两侧文字内边距，并调用 sizeToFit 计算高度。设置重入保护，避免尺寸通知递归。新正文滚动回开头，样式修改不强制重置阅读位置。

译文更新日志记录 view_width、viewport_width、container_width、wrapping，均不含正文。仅编译打包，不启动应用、执行自动测试或 UI 验证，长句、无空格文本、缩放和滚动效果由用户手动确认。
