<p align="center"><img src="assets/logo.png" width="116" alt="展开的书页与金色声波"></p>

# 有声书制作

用本机 Qwen3-TTS 把 PDF、TXT 或 Markdown 读成 **M4B 有声书**。成品可快进、跳到指定章节，也能导入 Apple「图书」。可以单独运行，也可以作为 Codex 技能使用。

## Mac 桌面应用

桌面版在应用包内带上 Qwen3-TTS 运行环境和音频工具。使用 Apple 芯片 Mac（macOS 26.2 或更新版本）打开应用，选择书稿和保存位置即可。首次打开自动下载约 2 GB 模型，后续可以离线。扫描文件可用系统 OCR。当前发布资产见 [GitHub Releases](https://github.com/wang-h/audiobook-maker/releases)。

## 命令行版

1. [下载最新版 ZIP](https://github.com/wang-h/audiobook-maker/releases/latest/download/audiobook-maker.zip)，解压。
2. 在 Apple 芯片 Mac 上打开终端。如果已经安装 Homebrew，首次运行前安装依赖：

   ```bash
   brew install uv ffmpeg poppler
   ```

3. 双击 **制作有声书.command**，选择文件。成品会写到原文件旁。如果 macOS 拦截双击启动，也可以在终端进入解压后的项目目录运行：

   ```bash
   ./audiobook create "/路径/书稿.pdf" -o "/路径/书名.m4b"
   ```

首版支持 Apple 芯片 Mac（macOS 26.7.3 实测）。首次运行需要联网安装 Python 依赖和下载约 2 GB 的模型权重，模型下载后可离线合成。书稿和音频在本机处理，无需 API Key。如果连不上模型站，可下载同款 [MLX CustomVoice 8-bit 模型](https://huggingface.co/mlx-community/Qwen3-TTS-12Hz-0.6B-CustomVoice-8bit)，再传入 `--model-path "/路径/模型目录"`。

## 试听和分章

发布包带了一段原创试读。第一次可以先确认音色和章节播放：

```bash
./audiobook create examples/demo.md -o 试听.m4b
./audiobook verify 试听.m4b
```

- PDF 有书签时，按同一页内第一个顶层书签分章。无书签时默认整本一章。Markdown 或纯文本可用 `# 章名`、`## 节名` 分章。
- 双击启动时会尝试识别缺少文字层的页面。命令行可加 `--ocr missing` 启用同样的处理。数字、日期是图片时加 `--ocr all`，建议先校对导出的章节。此选项用 macOS 图像识别，需要命令行开发工具（可用 `xcode-select --install` 安装）。
- `--voice` 可选 `Vivian`、`Serena` 或 `Uncle_Fu` 等模型预置音色，`--language` 可切换朗读语种。
- 合成中断后用同一条命令继续。输出旁的 `.work` 目录保存分段音频，成品确认后可以自行删除。

```bash
./audiobook prepare "扫描书.pdf" --ocr all -o 章节.json
# 用文本编辑器校对章节.json，然后制作
./audiobook create 章节.json -o 书名.m4b --title "书名" --author "作者" --voice Uncle_Fu
```

在 Mac 的「图书」选择 **文件 → 导入**，打开生成的 M4B。播放时用底部按钮向前跳，或从目录换章。

## 安装为 Codex 技能

把解压后的完整 `audiobook-maker` 目录复制到 `~/.codex/skills/`。打开新的 Codex 聊天，就可以说：

> 用 `$audiobook-maker` 把这份 PDF 做成中文有声书。

## 上游项目

本项目使用 [Qwen3-TTS](https://github.com/QwenLM/Qwen3-TTS) 和 [MLX Audio](https://github.com/Blaizzy/mlx-audio)。项目代码采用 [MIT 许可证](LICENSE)，模型由上游提供，使用其原有许可证。
