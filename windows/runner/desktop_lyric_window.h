#ifndef RUNNER_DESKTOP_LYRIC_WINDOW_H_
#define RUNNER_DESKTOP_LYRIC_WINDOW_H_

#include <flutter/flutter_engine.h>

// 桌面歌词窗（lib/desktop/lyric/desktop_lyric_overlay.dart 的原生端）：置顶、逐像素透明、
// 不进任务栏、不抢焦点的分层窗口，显示 Dart 画好的歌词位图，处理拖动、悬停、按钮点击与锁定后的
// 鼠标穿透。通道 muselo/desktop_lyric_window，协议见 Dart 端注释。
namespace desktop_lyric {

void Register(flutter::FlutterEngine* engine);
void Destroy();

}  // namespace desktop_lyric

#endif  // RUNNER_DESKTOP_LYRIC_WINDOW_H_
