<p align="center">
  <img src="./assets/images/muselo-logo.png" width="144" alt="Muselo">
</p>

<h1 align="center">Muselo</h1>

<p align="center">A cross-platform music player built with Flutter. Listen to local, cloud-drive and online music on your phone and computer.</p>

<p align="center">
  <a href="https://github.com/veficos/muselo/releases/latest"><img src="https://img.shields.io/github/v/release/veficos/muselo?include_prereleases&amp;sort=date" alt="Latest release"></a>
  <a href="https://github.com/veficos/muselo/actions/workflows/build.yml"><img src="https://github.com/veficos/muselo/actions/workflows/build.yml/badge.svg" alt="Build"></a>
</p>

<p align="center">
  <a href="./README.md">简体中文</a> | English
</p>

<p align="center">
  <a href="https://github.com/veficos/muselo/releases/latest">Download</a> ·
  <a href="https://github.com/veficos/muselo/releases">Changelog</a> ·
  <a href="./docs/en/source-runtime.md">Source scripts</a> ·
  <a href="./docs/en/theme-plugin.md">Themes</a> ·
  <a href="https://github.com/veficos/muselo/issues">Issues</a>
</p>

> [!WARNING]
> This project is for study and reference only. Please delete it within 24 hours of downloading.

## Screenshots

<table>
  <tr>
    <td align="center" width="72%"><img src="./docs/desktop.png" alt="Muselo desktop home page"></td>
    <td align="center" width="28%"><img src="./docs/mobile.png" alt="Muselo mobile home page"></td>
  </tr>
  <tr>
    <td align="center">Desktop</td>
    <td align="center">Mobile</td>
  </tr>
</table>

## Download and install

Open [GitHub Releases](https://github.com/veficos/muselo/releases/latest) and pick the package for your device.

| Platform | Which file and how to install |
| --- | --- |
| Android | Most phones: `arm64-v8a.apk`. Older 32-bit ARM devices: `armeabi-v7a.apk`. x86_64 emulators: `x86_64.apk`. |
| iOS | Download `ios-unsigned.ipa`, then sign and install it with a tool such as AltStore or Sideloadly. |
| macOS | Apple silicon: `macos-arm64.zip`. Intel: `macos-x64.zip`. Unzip it and drag Muselo into Applications. |
| Windows | Download `windows-x64.exe`, put it in a folder you can write to, and double-click it. |
| Linux | Download `linux-x64.tar.gz`, extract it, and run `./muselo` in that folder. |

The app's interface is available in Simplified Chinese, Traditional Chinese and English.

## Start listening

### Local music

Muselo reads song tags, album art and lyrics. On desktop, open **Local Music** in the sidebar and click **Manage Folders** to add your music folders. Double-click a song to play it, or right-click to add it to a list.

On iPhone, open the Files app and put your songs under **On My iPhone › Muselo**. After a scan, every folder that contains songs becomes a playlist with the same name. Songs placed directly in the root folder go into **Local Music**.

### Cloud drives and media servers

Sign in to a cloud drive in **Add Cloud Drive**, or connect your own network storage. Muselo can browse and play remote files over WebDAV, SMB and FTP, and can connect to Plex, Emby and Jellyfin music libraries.

### Online music

Muselo does not provide any music content itself. Online search and playback come from scripts. In **Settings › Sources** you can import `.js` scripts from a file or link, or add a source repository.

- **Platform sources** provide song search, playlists, charts, comments and lyrics.
- **Music sources** fetch playback links. After importing one, pick it in **Settings › Sources › Music**.

The source manager is compatible with [LX Music](https://github.com/lyswhut/lx-music-desktop) custom sources. LX Music source scripts can be imported as they are, and Muselo files them under music sources automatically.

If you can find a song but it won't play, first check that your current music source supports that platform, then try updating or switching music sources.

To write your own scripts, see [the source script runtime](./docs/en/source-runtime.md) and the guides for [music sources](./docs/en/music-source.md), [audio sources](./docs/en/audio-source.md) and [platform sources](./docs/en/platform-source.md).

## On the desktop

The window title bar doubles as the playback toolbar. The sidebar can be collapsed, and the window reopens where you left it. Use keyboard shortcuts or media keys during playback; on macOS you can also control playback from the menu bar.

On Windows, Muselo keeps its data next to the executable by default. To move your settings and lists, copy the `UserData` folder along with it. If the program folder isn't writable, Muselo uses your user profile folder instead.

| Folder | Contents |
| --- | --- |
| `UserData` | Settings, lists, artwork, themes and source scripts |
| `Downloads` | Downloaded songs (default location) |
| `Cache` | Song and image cache, temporary files and logs |

## Custom themes

Each theme is a JavaScript script. Muselo runs it with QuickJS, works out the theme data from the user's options, light or dark mode and platform, and Flutter draws the interface.

Pick one of the [built-in themes](./assets/themes/) as a template and change its colors and options by following the [theme plugin guide](./docs/en/theme-plugin.md).

## Run from source

The project uses Flutter 3.47.9. Once the toolchain for your target platform is set up, run this in the repository root:

```sh
flutter pub get
flutter run
```

### Release builds

Use the command for your target platform:

```sh
# Android; configure your release signing in android/key.properties
flutter build apk --release --split-per-abi

# iOS and macOS; build on a Mac with Xcode installed
flutter build ios --release --no-codesign
flutter build macos --release

# Windows; needs Visual Studio with the "Desktop development with C++" workload
flutter build windows --release

# Linux; needs libgtk-3-dev, libayatana-appindicator3-dev and libmpv-dev
flutter build linux --release
```

For dependencies, signing and packaging on each platform, see the [build workflow](./.github/workflows/build.yml).

## Feedback and contributing

When you hit a problem, open an [issue](https://github.com/veficos/muselo/issues) with your Muselo version, operating system, steps to reproduce and what actually happened. When you send a fix, describe the behavior before and after, and how you verified it, in the pull request.

## Acknowledgements

To stay compatible with LX Music custom sources, this project referred to the source-management code of [LX Music](https://github.com/lyswhut/lx-music-desktop). Thanks to LX Music!

## Disclaimer

This project is for study and reference only. Please delete it within 24 hours of downloading. See [LICENSE](./LICENSE) for the full terms.
