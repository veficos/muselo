import 'package:flutter/foundation.dart';

// 平台判断与按平台开关的功能。

bool get isIosPlatform => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

bool get isAndroidPlatform => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// 是否为桌面版：Windows、Linux 与 macOS（共用 lib/desktop 的窗口外壳）。
/// 刻意用 defaultTargetPlatform 而不是 dart:io 的 Platform：宿主测试默认按 Android 运行，不会误入桌面分支。
bool get isDesktopPlatform =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.linux ||
        defaultTargetPlatform == TargetPlatform.macOS);

bool get isLinuxPlatform => !kIsWeb && defaultTargetPlatform == TargetPlatform.linux;

bool get isMacOSPlatform => !kIsWeb && defaultTargetPlatform == TargetPlatform.macOS;

bool get isWindowsPlatform => !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

/// 是否支持桌面歌词：Android 为悬浮窗，桌面版为置顶透明歌词窗（lib/desktop/lyric）。
bool get supportsDesktopLyric => isAndroidPlatform || isDesktopPlatform;

/// 是否支持应用内下载并安装新版本（Android APK）；iOS 与桌面只检查版本并打开发布页。
bool get supportsInAppUpdate => isAndroidPlatform;

/// 是否开放写入本地音频文件的标签、封面、歌词；目前只对 Android 开放。
bool get supportsTagWrite => isAndroidPlatform;

/// 播放详情是否显示 AirPlay / 音频输出选择按钮（iOS 原生 AVRoutePickerView）。
bool get supportsRoutePicker => isIosPlatform;

/// 是否显示只对 Android 有意义的设置项（返回桌面按钮、状态栏高度、系统文件选择器、音频焦点、音频卸载）；
/// iOS 与桌面没有这些系统概念，不显示。
bool get showsAndroidOnlySettings => isAndroidPlatform;

/// 是否显示手机触屏布局专属的设置（键盘弹出时隐藏播放栏、竖屏首页横滑、拖动迷你播放器调进度）。
bool get showsTouchLayoutSettings => !isDesktopPlatform;

/// 是否支持应用内网页（网盘网页登录等）。Linux 版不带 WebView（上游实现依赖 WPE WebKit），相关入口隐藏。
bool get supportsInAppWebView => !isLinuxPlatform;
