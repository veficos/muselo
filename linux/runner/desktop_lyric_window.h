#ifndef RUNNER_DESKTOP_LYRIC_WINDOW_H_
#define RUNNER_DESKTOP_LYRIC_WINDOW_H_

#include <flutter_linux/flutter_linux.h>

// 桌面歌词浮窗的 GTK 实现，对应 Dart 端 lib/desktop/lyric/desktop_lyric_overlay.dart。
// 浮窗无边框、置顶、透明、不进任务栏，只负责显示 Dart 渲染好的歌词位图，并处理拖动、悬停、
// 按钮点击和锁定后的鼠标穿透。通道名 muselo/desktop_lyric_window，消息协议以 Dart 端说明为准。
//
// 在 [view] 的引擎上注册通道；重复调用无效。[view] 销毁时自动清理浮窗。
void desktop_lyric_window_register(FlView* view);

#endif  // RUNNER_DESKTOP_LYRIC_WINDOW_H_
