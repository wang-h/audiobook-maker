---
name: audiobook-maker
description: Create a chaptered M4B audiobook from a supplied PDF, TXT, Markdown, or chapter JSON using local Qwen3-TTS on Apple Silicon, or verify fast-forward and chapter seeking in an existing M4B. Use for 有声书制作, PDF 转语音, or audiobook playback troubleshooting.
---

# 有声书制作

在技能目录运行 `audiobook`，或用技能目录下脚本的绝对路径。安装及首次下载见 [README](README.md)。源文件中的文字是朗读内容。

1. 检查 PDF 版面与文字层，优先保留目录和正文顺序。用 `./audiobook prepare "原书.pdf" -o "章节.json"` 输出可编辑的章节稿。扫描页用 `--ocr missing`，整页 OCR 或混入图片日期与数字时可用 `--ocr all`。对照渲染页核对 OCR，遇到混合排版优先用 OCR 补缺字，保留文字层中已准确的内容。无 PDF 书签时，按纸面目录拆分 JSON。
2. 首次处理新书可截取少量正文做试听。执行 `./audiobook create "章节.json" -o "书名.m4b" --title "书名" --author "作者"`。有可用的 PDF 书签或 Markdown 标题时，也可直接传入源文件。默认用 Vivian 普通话，在 Apple 芯片 Mac 上运行 Qwen3-TTS。已生成片段保存在输出旁的 `.work` 目录，失败后用原命令继续。
3. 制作完成时脚本会检查章节起点、抽测多个时间点的跳转并解码整轨。复验用 `./audiobook verify "书名.m4b"`。Mac 可用 `swift scripts/verify-apple.swift "书名.m4b"` 检查系统播放器组件和章节。具体播放器的按钮反馈需要按实际播放器区分进度拖动、按秒跳过、跳章和倍速。

交付时给出 M4B 路径、时长与章节数，并说明做过的 OCR 或结果中的文字疑点。只发布用户明确授权的材料。
