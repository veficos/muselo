#ifndef RUNNER_WINDOW_CHROME_H_
#define RUNNER_WINDOW_CHROME_H_

#include <flutter/flutter_engine.h>
#include <windows.h>

#include <optional>

// 主窗口自绘标题栏的原生配合（lib/desktop/window_chrome.dart 的原生端）：Windows 11 的贴靠布局
// （Snap Layouts）只在 WM_NCHITTEST 返回 HTMAXBUTTON 时出现，而最大化按钮是 Flutter 画的。
// Dart 报告最大化按钮的矩形（逻辑像素 + 像素比），这里让 Flutter 子窗口在该矩形内返回 HTTRANSPARENT，
// 顶层窗口返回 HTMAXBUTTON；之后的非客户区悬停 / 按下由原生处理，状态回传 Dart 画按钮效果，
// 松开时经 WM_SYSCOMMAND 最大化 / 还原（window_manager 照常从 WM_SIZE 发出 maximize 事件）。
// 通道 com.muselo.app/windowChrome。
namespace window_chrome {

// |top_level| 是主窗口，|flutter_view| 是铺满客户区的 Flutter 子窗口。
void Register(flutter::FlutterEngine* engine, HWND top_level, HWND flutter_view);
void Destroy();

// 主窗口消息：处理了返回结果，否则交给后续（window_manager、DefWindowProc）。
std::optional<LRESULT> HandleTopLevelMessage(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam);

}  // namespace window_chrome

#endif  // RUNNER_WINDOW_CHROME_H_
