# Muselo

Muselo 是一个用 Flutter 编写的跨平台音乐播放器，支持 Android、iOS、macOS、Windows 与 Linux。

- 通过可导入的音乐源脚本（或音乐仓库）聚合多家在线音乐的搜索、歌单、排行榜、歌词与播放
- 本地音乐导入与标签、封面、歌词解析
- 网盘、网络存储（WebDAV、SMB、FTP 等）与媒体服务器（Plex、Emby、Jellyfin）中的音乐浏览和播放
- 可编程的外观主题（QuickJS 运行的主题脚本，见 [docs/theme-plugin.md](docs/theme-plugin.md)）
- 桌面版自绘标题栏兼播放工具栏、可收起的侧边栏（含我的列表）、右键菜单、双击播放、键盘与媒体键快捷键，记住窗口位置；macOS 带菜单栏

Muselo 本身不提供任何音乐内容。

## 构建

需要 Flutter 3.47.9。

```sh
flutter pub get
flutter build apk --release --split-per-abi   # Android（需要 android/key.properties 正式签名）
flutter build ios --release --no-codesign      # iOS（macOS）
flutter build macos --release                  # macOS
flutter build windows --release                # Windows（需要 Visual Studio C++ 桌面开发组件）
flutter build linux --release                  # Linux（需要 libgtk-3-dev、libmpv-dev）
```

开放平台网盘的开发者参数通过 `--dart-define-from-file=<参数文件>.json` 注入，不在仓库中；缺少时对应网盘显示「未内置」。

全平台构建见 [.github/workflows/build.yml](.github/workflows/build.yml)。
