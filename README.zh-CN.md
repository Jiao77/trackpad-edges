# Trackpad Edges

[English](README.md) · [下载发行版](https://github.com/Jiao77/trackpad-edges/releases/latest)

Trackpad Edges 是一款 macOS 菜单栏工具。你可以沿触控板边缘滑动来调整亮度和音量、选择应用或预览视频进度，也可以为多指和角落手势绑定快捷键。

![Trackpad Edges 手势演示：调节亮度和音量、切换应用、双向预览视频](docs/trackpad-edges-demo.gif)

## 默认手势

| 手势 | 动作 |
| --- | --- |
| 左边缘上下滑 | 调节显示亮度 |
| 右边缘上下滑 | 调节系统音量 |
| 上边缘左右滑 | 选择应用，抬手后切换 |
| 下边缘左右滑 | 双向预览视频画面 |
| 三指轻点或双击 | 分别发送 ⌘W 和 ⌘Q |
| 左下角双击 | 截取选区 |

点击菜单栏的手掌图标，打开“设置…”。“滑动”页可以选择每条边的动作、触觉反馈和每步滑动距离。“点按”页支持录入快捷键，配置三至五指的轻点、双击和长按，也可以设置四个角落的轻点和双击。每条点按绑定都可以限定到一个应用。

## 安装

需要 Apple 芯片 Mac、macOS 14 或更新版本，以及内建触控板或 Magic Trackpad。显示器和音频输出设备需要支持 macOS 的亮度或音量调节。震动需要触控板硬件支持。

从发行页下载并打开 DMG，把 **Trackpad Edges.app** 拖到“应用程序”。如果下载的是 macOS 应用 ZIP，先解压，再把应用移到“应用程序”。发行版采用临时签名，未经 Apple 公证。你也可以在本机从源码构建。

在“系统设置 → 隐私与安全性 → 辅助功能”中允许 Trackpad Edges。应用用这项权限发送快捷键和控制指针。要暂停应用，可在菜单栏取消勾选“启用手势”。

## 视频预览

视频预览需要同时安装浏览器扩展。Nook 可从“Settings → Extensions → Add Extensions → From a File”选择发行版的扩展 ZIP。Ardia 或 Chrome 可以解压 ZIP，再加载含有 `manifest.json` 的文件夹作为本地扩展。装好后刷新正在看的视频页，并将下边缘动作设为“实时视频预览”。

扩展申请 HTTP 和 HTTPS 网站权限，在本机识别可跳转的 HTML5 视频并调整播放位置，也支持嵌入网页的视频。预览效果取决于播放器缓冲和视频解码速度。隐私窗口需要另外开启浏览器的扩展权限。当前发行版没有独立的 Safari 扩展安装包。

## 从源码构建

安装 Xcode Command Line Tools，然后在仓库根目录运行以下命令。

```sh
sh build.sh
```

构建过程会运行 Swift 手势自测，应用输出到 `build/Trackpad Edges.app`。如果要让本机多次构建使用同一个签名，可把 `CODE_SIGN_IDENTITY` 设为自己的签名身份。

安装 Node.js、npm 和带 libvpx 的 FFmpeg 后，可用 `sh test-browser.sh` 在独立的 Chromium 会话里验证视频预览。运行 `sh package.sh` 可生成 DMG、应用 ZIP、扩展 ZIP 和校验文件，输出位于 `build/dist/`。

应用用 macOS 的私有 MultitouchSupport 框架接收触点和发送强触觉反馈。系统更新后，这些接口的行为可能变化。

## 社区友链

[LINUX DO](https://linux.do/)

## 许可证

[MIT](LICENSE)
