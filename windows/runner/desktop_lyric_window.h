#ifndef RUNNER_DESKTOP_LYRIC_WINDOW_H_
#define RUNNER_DESKTOP_LYRIC_WINDOW_H_

#include <flutter/flutter_engine.h>

// 桌面歌词浮窗的 Win32 实现，对应 Dart 端 lib/desktop/lyric/desktop_lyric_overlay.dart。
// 浮窗是置顶、逐像素透明、不进任务栏、不抢焦点的分层窗口，只显示 Dart 渲染好的歌词位图，
// 并处理拖动、悬停、按钮点击和锁定后的鼠标穿透。通道名 muselo/desktop_lyric_window，协议以 Dart 端为准。
namespace desktop_lyric {

// 在 engine 上注册通道；重复调用无效。浮窗在第一次 show 时才创建。
void Register(flutter::FlutterEngine* engine);
// 销毁浮窗并释放通道；须在引擎关闭前调用。
void Destroy();

}  // namespace desktop_lyric

#endif  // RUNNER_DESKTOP_LYRIC_WINDOW_H_
