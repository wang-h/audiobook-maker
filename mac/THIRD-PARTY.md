# 第三方组件

桌面应用通过独立进程调用 FFmpeg 和 FFprobe 8.0.1。使用 LGPL 2.1 或更高版本构建，未启用 GPL、nonfree 或外部编解码库。构建参数见同目录的 `ffmpeg-build.sh`。上游对应源代码为 [FFmpeg 8.0.1](https://ffmpeg.org/releases/ffmpeg-8.0.1.tar.xz)，也随 [GitHub 发布页](https://github.com/wang-h/audiobook-maker/releases) 提供。

Python 运行时使用 [Python Build Standalone](https://github.com/astral-sh/python-build-standalone)，Python 及捆绑组件的许可文本位于运行时目录。其余依赖的原始许可与元数据随 Python 包附带，具体版本见项目 `uv.lock`。

Qwen3-TTS 模型是上游发布的 [0.6B CustomVoice MLX 8-bit 权重](https://huggingface.co/mlx-community/Qwen3-TTS-12Hz-0.6B-CustomVoice-8bit)，适用 Apache 2.0 许可证。
