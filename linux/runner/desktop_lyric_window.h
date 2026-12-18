#ifndef RUNNER_DESKTOP_LYRIC_WINDOW_H_
#define RUNNER_DESKTOP_LYRIC_WINDOW_H_

#include <flutter_linux/flutter_linux.h>

// 桌面歌词窗（lib/desktop/lyric/desktop_lyric_overlay.dart 的原生端）：置顶、透明、不进任务栏的
// 无边框小窗，显示 Dart 画好的歌词位图，处理拖动、悬停、按钮点击与锁定后的鼠标穿透。
// 通道 muselo/desktop_lyric_window，协议见 Dart 端注释。
void desktop_lyric_window_register(FlView* view);

#endif  // RUNNER_DESKTOP_LYRIC_WINDOW_H_
