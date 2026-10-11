# 译选原生助手

原生助手支持：

- Word、PowerPoint、Preview、可选中文字的 PDF、TXT 等文本应用：选中文字后自动翻译。
- Preview、Finder、Photos、PowerPoint 等允许截取屏幕的窗口：拖动框选图片文字后自动 OCR，再翻译成简体中文。Preview 中的文字型 PDF 直接拖选文字即可翻译；扫描 PDF 需要拖动框选区域。

程序只读取当前选区或用户拖出的 OCR 区域，不注册快捷键、不发送键盘事件、不模拟复制，因此不会影响 `⌘C`、`⌘V` 或其他快捷键。使用图片 OCR 时，还需要在“系统设置 → 隐私与安全性 → 屏幕与系统音频录制”中允许截取屏幕。

## 构建

在本目录执行 `./build.command`，会生成 `SelectionTranslator.app`。也可以从项目根目录双击 `run.command`，首次使用前请在系统设置中授予辅助功能权限。

当前构建使用临时签名，只适合本机测试。对外分发时需要 Apple Developer ID 证书签名和公证，否则 macOS 可能显示来源无法验证的提示。
