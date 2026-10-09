# 译选 · Selection Translator

在 macOS 上选中英文，自动在附近显示简体中文翻译。项目同时提供浏览器扩展，适合阅读网页、PPT、PDF、Word、TXT 和其他支持文字选择的内容。

## 功能

- **macOS 原生助手**：读取当前应用中用户主动选中的文字，自动显示翻译卡片。
- **图片 OCR**：在 Preview、Finder、Photos、PowerPoint 等支持截图的应用中拖动框选图片区域，识别英文后翻译。
- **浏览器扩展**：Chrome/Edge 网页中选中文字后自动显示翻译卡片。
- **不占用快捷键**：不注册全局键盘快捷键，不模拟 `⌘C`、`⌘V` 或其他键盘事件。
- **长译文可读**：翻译卡片支持自动换行和纵向滚动，点击卡片外部即可关闭。

当前默认方向是英文 → 简体中文，不需要 ChatGPT 账号或 OpenAI API Key，但需要联网访问翻译服务。

## macOS 使用

### 从源码构建

要求 macOS 13 或更高版本，并安装 Xcode Command Line Tools（提供 Swift）。在项目目录双击 `run.command`，脚本会自动构建并打开 `SelectionTranslator.app`。也可以在终端执行：

```bash
./macos/build.command
open macos/SelectionTranslator.app
```

首次启动需要在 **系统设置 → 隐私与安全性 → 辅助功能** 中允许 `SelectionTranslator` 控制电脑，以便读取当前焦点控件的选中文字。权限只用于用户选中的内容；关闭权限或退出程序即可停止读取。

### 使用方式

1. 启动程序，确认菜单栏出现“译”。
2. 在 Word、PowerPoint、PDF、TXT 或网页中选中英文。
3. 等待翻译卡片出现；点击卡片外部关闭。

## 浏览器扩展

在 Chrome 或 Edge 的扩展管理页打开“开发者模式”，选择“加载已解压的扩展”，指向 `extension/` 文件夹。扩展只在用户选中文字后发送选区文本，不读取网页中未选中的内容。

## 翻译服务与隐私

当前原生助手和扩展使用 `translate.googleapis.com/translate_a/single` 获取译文。它是开发原型使用的在线接口，可能受服务方限制，不应被视为稳定的商业 API。选中的文字会离开本机发送到该服务，请不要翻译密码、身份证号、未公开论文、客户资料或其他敏感内容。详见 [隐私说明](docs/PRIVACY.md)。

正式发布前，建议替换为具有明确商业许可、配额和隐私条款的翻译供应商，并完成 Apple Developer ID 签名与公证。

## 目录

- `macos/`：Swift 原生助手和构建脚本
- `extension/`：Chrome/Edge Manifest V3 扩展
- `server/`：可选的本地翻译服务示例
- `core/`：本地服务接口契约
- `docs/`：用户说明和隐私说明

## 许可证

本项目使用 [MIT License](LICENSE)。其中的图标和第三方服务仍受各自许可证与服务条款约束。
