# Mac App Store 制作与提交

发布配置为 Apple 芯片 Mac、macOS 26.2 或更新版本。商店版在安装包中包含 Qwen3-TTS 模型文件和运行环境，运行时使用沙盒且没有网络权限。桌面版使用同一 Bundle ID，后续 iPhone 版可在同一 App Store Connect 记录下新增平台。

## Xcode 归档

使用项目根目录中的 `mac/ffmpeg-build.sh` 构建 FFmpeg 8.0.1。用现有命令行版的 `./audiobook download` 下载并找到受版本锁定的模型目录。准备构建资源：

```sh
mac/store/prepare-payload.sh /path/to/ffmpeg /path/to/model /path/to/build
```

在本机 Xcode 选择有权限的 Apple Developer 团队，使用 Release 配置归档，或运行：

```sh
xcodebuild -project mac/store/AudiobookMaker.xcodeproj -scheme AudiobookMaker \
  -destination 'generic/platform=macOS' -archivePath /path/to/build/AudiobookMaker.xcarchive \
  -allowProvisioningUpdates DEVELOPMENT_TEAM=YOUR_TEAM_ID \
  AUDIOBOOK_STORE_PAYLOAD=/path/to/build/Payload archive
```

导出时使用 `ExportOptions.plist`。确认主程序使用 Mac App Store 分发签名，主程序启用沙盒且只授予用户选中文件读写，嵌入的 Python、FFmpeg、FFprobe 辅助工具只带沙盒与继承权限。选用与应用同团队的 Mac Installer Distribution 签名。以新安装和断网状态从图形界面制作内置样稿，并测试用户开、存文件，以及成品章节和播放定位。

## 商店文字

- 名称：有声书制作
- 副标题：离线朗读 PDF 与文字稿
- 分类：效率
- 主语言：简体中文
- 定价：免费
- 支持网址：https://github.com/wang-h/audiobook-maker/issues
- 隐私政策：仓库根目录的 `PRIVACY.md`，使用审核版本的公开 HTTPS 链接。
- 简介：选择 PDF、TXT、Markdown 或章节稿，在 Mac 上用内置 Qwen3-TTS 制作有声书。支持多种普通话音色，可识别扫描 PDF。导出的 M4B 保留章节，可跳章和快进。书稿和音频均留在本机。
- 关键词：有声书,朗读,PDF,文字转语音,离线,M4B,普通话,扫描识别
- 审核说明：无需账号。首次打开后点击「试用示例」，再点「制作有声书…」保存 M4B。模型已包含在应用中。应用在沙盒中通过随包签名的运行时合成，不下载模型或可执行代码，也不发起网络请求。
- 发布方式：审核后手动发布。
