<p align="center">
  <img src="./assets/images/muselo-logo.png" width="144" alt="Muselo">
</p>

<h1 align="center">Muselo</h1>

<p align="center">用 Flutter 开发的跨平台音乐播放器，在手机和电脑上听本地、网盘和在线音乐。</p>

<p align="center">
  <a href="https://github.com/veficos/muselo/releases/latest"><img src="https://img.shields.io/github/v/release/veficos/muselo?include_prereleases&amp;sort=date" alt="最新版本"></a>
  <a href="https://github.com/veficos/muselo/actions/workflows/build.yml"><img src="https://github.com/veficos/muselo/actions/workflows/build.yml/badge.svg" alt="全平台构建"></a>
</p>

<p align="center">
  简体中文 | <a href="./README.en.md">English</a>
</p>

<p align="center">
  <a href="https://github.com/veficos/muselo/releases/latest">下载最新版</a> ·
  <a href="https://github.com/veficos/muselo/releases">更新日志</a> ·
  <a href="./docs/source-runtime.md">源开发</a> ·
  <a href="./docs/theme-plugin.md">主题开发</a> ·
  <a href="https://github.com/veficos/muselo/issues">问题反馈</a>
</p>

> [!WARNING]
> 本项目仅供学习参考，请在下载后 24 小时内删除。

## 截图

<table>
  <tr>
    <td align="center" width="72%"><img src="./docs/desktop.png" alt="Muselo 桌面版首页"></td>
    <td align="center" width="28%"><img src="./docs/mobile.png" alt="Muselo 手机版首页"></td>
  </tr>
  <tr>
    <td align="center">桌面版</td>
    <td align="center">手机版</td>
  </tr>
</table>

## 下载与安装

打开 [GitHub Releases](https://github.com/veficos/muselo/releases/latest)，根据设备选择安装包。

| 平台 | 选择与安装 |
| --- | --- |
| Android | 大多数手机选 `arm64-v8a.apk`，旧款 32 位 ARM 设备选 `armeabi-v7a.apk`，x86_64 模拟器选 `x86_64.apk`。 |
| iOS | 下载 `ios-unsigned.ipa`，使用 AltStore、Sideloadly 等工具签名并安装。 |
| macOS | Apple 芯片选 `macos-arm64.zip`，Intel 芯片选 `macos-x64.zip`。解压后将 Muselo 拖入「应用程序」。 |
| Windows | 下载 `windows-x64.exe`，放到有写入权限的文件夹中，双击运行。 |
| Linux | 下载 `linux-x64.tar.gz`，解压后在所在目录执行 `./muselo`。 |

## 开始听歌

### 本地音乐

Muselo 会读取歌曲标签、专辑封面和歌词。桌面端打开侧边栏的「本地音乐」，点击「管理文件夹」添加歌曲目录。双击歌曲即可播放，右键可将歌曲加入列表。

在 iPhone 上，打开「文件」App，把歌曲放到「我的 iPhone › Muselo」下。扫描后，每个含有歌曲的文件夹都会生成一个同名歌单，直接放在根目录的歌曲归入「本地音乐」。

### 网盘与媒体服务器

在「添加网盘」中登录网盘账号，或连接自己的网络存储。Muselo 支持通过 WebDAV、SMB、FTP 浏览和播放远程文件，也可以连接 Plex、Emby 和 Jellyfin 音乐库。

### 在线音乐

Muselo 本身不提供音乐内容。在线搜索和播放分别由两类脚本负责，可以在「设置 › 源管理」中从文件或链接导入 `.js` 脚本，也可以添加源仓库。

- **平台源**提供歌曲搜索、歌单、排行榜、评论和歌词。
- **音乐源**负责获取歌曲的播放链接。导入后，在「设置 › 源管理 › 音乐」中选择要使用的音乐源。

源管理兼容[洛雪音乐](https://github.com/lyswhut/lx-music-desktop)的自定义源：洛雪音乐的音乐源脚本可以直接导入，无需修改，Muselo 会自动把它归为音乐源。

如果能搜到歌曲却无法播放，先检查当前音乐源是否支持该平台，再尝试更新或切换音乐源。

想自己编写源脚本，可以参考[源脚本运行环境](./docs/source-runtime.md)，以及[音乐源](./docs/music-source.md)、[音频源](./docs/audio-source.md)、[平台源](./docs/platform-source.md)的编写说明。

## 桌面操作

窗口标题栏兼作播放工具栏。侧边栏可以收起，重新打开应用时会恢复上次的窗口位置。播放时可使用键盘快捷键或媒体键，macOS 还支持从菜单栏控制播放。

Windows 版默认将数据保存在可执行文件旁。要迁移设置和歌单，请一并复制 `UserData` 文件夹。若程序目录不可写，Muselo 会使用系统用户目录。

| 目录 | 内容 |
| --- | --- |
| `UserData` | 设置、歌单、封面、主题和源脚本 |
| `Downloads` | 默认下载的歌曲 |
| `Cache` | 歌曲和图片缓存、临时文件及日志 |

## 自定义主题

每个主题都是一个 JavaScript 脚本。Muselo 使用 QuickJS 运行脚本，根据用户选项、深浅色模式和平台计算主题数据，再由 Flutter 绘制界面。

可以从[内置主题](./assets/themes/)中挑一个作为模板，按[主题插件文档](./docs/theme-plugin.md)修改配色和可配置选项。

## 从源码运行

项目使用 Flutter 3.47.9。配置好目标平台的开发环境后，在仓库根目录执行：

```sh
flutter pub get
flutter run
```

### 构建发布版

按目标平台选择对应的命令：

```sh
# Android，需在 android/key.properties 中配置正式签名
flutter build apk --release --split-per-abi

# iOS 和 macOS，需在安装了 Xcode 的 Mac 上构建
flutter build ios --release --no-codesign
flutter build macos --release

# Windows，需安装 Visual Studio 的「使用 C++ 的桌面开发」工作负载
flutter build windows --release

# Linux，需安装 libgtk-3-dev、libayatana-appindicator3-dev、libmpv-dev
flutter build linux --release
```


各平台的依赖安装、签名和打包步骤见[构建工作流](./.github/workflows/build.yml)。

## 反馈与贡献

遇到问题时，请在 [Issues](https://github.com/veficos/muselo/issues) 中提供 Muselo 版本、操作系统、复现步骤和实际表现。提交修复时，请在 Pull Request 中说明修复前后的行为及验证方法。

## 致谢

为了兼容洛雪音乐的自定义源，本项目参考了[洛雪音乐](https://github.com/lyswhut/lx-music-desktop)源管理部分的代码。感谢洛雪音乐！

## 免责声明

本项目仅供学习参考，请在下载后 24 小时内删除。完整条款见 [LICENSE](./LICENSE)。
