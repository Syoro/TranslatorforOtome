# 新句替换时的透明绘图残影修复

用户反馈新句出现后旧句仍残留在原位置并重叠。现有显示层是同一个 NSTextView，用 setAttributedString 整体替换，未追加多个句子；本次针对透明背景、描边和尺寸变化下的绘图残影处理。没有自动复现或宣称唯一根因已实测确认。

## 保留语义

继续仅在下一条匹配成功并通过候选确认后替换正文；等待画面、空文本、未匹配或异常不清空。没有改变 OCR、画面检测、匹配阈值和两次候选规则。不是把等待期间的旧译文提前清除，也不引入空字符串过渡帧。

## 绘制方案

SubtitleTextView 和 SubtitleClipView 明确非不透明，设置独立透明 backing layer；draw 在继承绘制前通过 CGContext.clear(dirtyRect) 擦除自身表面的旧 alpha/颜色。父窗口底色和透明度继续按现有设置显示，不用不透明色块遮挡游戏。

正文更新时，在 CATransaction 中禁用隐式动画，同时替换属性文本、调整宽度/高度和滚动位置，并完整标记文本视图、剪裁视口、滚动视图及根内容需要重绘，避免只刷新新字形边界而遗漏旧描边或旧行。文本和视口都清屏，覆盖长句变短句、滚动位置复位与字体变化的情况。

当前 macOS 已不响应旧 copiesOnScroll 开关，因此不使用该属性；在 clip 的 setBoundsOrigin 后显式调用 document.setNeedsDisplay(document.visibleRect)，使滚动后可见内容重新绘制。

## 诊断

每次 setTranslation 增加 display_revision，同时写入 translation_updated、subtitle_draw 与首次 subtitle_surface_cleared 回调日志；包括前后字符数、旧高度和脏区尺寸，不含正文。日志只能证明调用绘制流程，不能证明视觉效果无残影。

## 交付

生产编译打包，用户手动测试。需用户关注长句变短句、换句位置重叠、不同描边粗细、透明/有底色、滚动、窗口缩放和字号变化。本轮未启动应用、运行检查脚本或 UI/性能测试；图层内存和实际视觉效果未测量。
