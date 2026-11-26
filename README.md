# Trackpad Edges

[简体中文](README.zh-CN.md) · [Latest release](https://github.com/Jiao77/trackpad-edges/releases/latest)

Trackpad Edges is a macOS menu bar app for Apple trackpads. Slide along an edge to adjust brightness or volume, select a running app, or preview a video's timeline. Bind finger and corner gestures to shortcuts or system actions.

![Trackpad Edges demo showing edge gestures for brightness, volume, app switching, and video preview](docs/trackpad-edges-demo.gif)

## Controls

| Gesture | Default action |
| --- | --- |
| Left edge slide | Display brightness |
| Right edge slide | System volume |
| Top edge slide | Select an app and lift to switch |
| Bottom edge slide | Preview the current video |
| Three-finger tap / double tap | Send ⌘W / ⌘Q |
| Bottom-left corner double tap | Capture a selected area |

On the menu bar, select the hand icon and **设置…** (Settings). Use **滑动** (Slides) to assign edge actions, change haptic feedback, or set the distance per step. Use **点按** (Taps) to record shortcuts for single taps, double taps, and three-, four-, or five-finger holds. A tap binding can be limited to one app.

## Install

Use an Apple silicon Mac with macOS 14 or later and a built-in Apple trackpad or Magic Trackpad. Edge brightness and volume depend on the display and audio controls exposed by macOS. Haptic feedback requires a trackpad that can produce it.

Open the DMG from the release and drag **Trackpad Edges.app** to Applications. If you download the macOS app ZIP, extract it first and move the app to Applications. The release build is ad-hoc signed and unnotarized. You can also build a local copy from source. Grant the app **Accessibility** in System Settings so it can send shortcuts and control the pointer. To temporarily disable it, turn off **启用手势** (Enable gestures) in its menu.

### Video preview

The video extension works alongside the native app. Nook can load the ZIP under **Settings → Extensions → Add Extensions → From a File**. In Ardia or Chrome, extract the ZIP and load the folder containing `manifest.json` as an unpacked extension. Refresh your video page after installation, and keep the bottom edge set to **实时视频预览** (Live video preview).

The extension requests access to HTTP and HTTPS pages to identify a visible, seekable HTML5 video, including embedded players. It processes gesture input and playback state locally. Preview frames depend on buffering and decoding. Private windows require the browser's own extension permission for private browsing. A standalone Safari extension package is not part of this release.

## Build and test

Install Xcode's Command Line Tools and run the following from the repository root.

```sh
sh build.sh
```

The build runs the Swift gesture tests and places the app at `build/Trackpad Edges.app`. To keep a consistent local signature across builds, set `CODE_SIGN_IDENTITY` to your own signing identity.

```sh
sh test-browser.sh
sh package.sh
```

The browser test requires Node.js, npm, and FFmpeg with libvpx. It uses a separate Chromium session and a generated video. The packaging command creates the DMG, both ZIP files, and `SHA256SUMS` in `build/dist/`.

Touch input and strong haptics use macOS's private MultitouchSupport framework. Changes to that framework can affect compatibility.

## Community

[LINUX DO](https://linux.do/)

## License

[MIT](LICENSE)
