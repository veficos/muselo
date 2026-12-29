#ifndef RUNNER_WINDOW_CHROME_H_
#define RUNNER_WINDOW_CHROME_H_

#include <flutter/flutter_engine.h>
#include <windows.h>

#include <optional>

// 自绘标题栏的原生配合，对应 Dart 端 lib/desktop/window_chrome.dart，通道 com.muselo.app/windowChrome。
//
// Windows 11 的贴靠布局（Snap Layouts）只在 WM_NCHITTEST 返回 HTMAXBUTTON 时弹出，而最大化按钮是 Flutter 画的。
// 做法：Dart 上报最大化按钮的矩形（逻辑像素 + 像素比）；Flutter 子窗口在该矩形内返回 HTTRANSPARENT，
// 顶层窗口返回 HTMAXBUTTON。此后该区域的非客户区悬停 / 按下由原生处理并把状态回传 Dart 绘制按钮效果，
// 松开时经 WM_SYSCOMMAND 最大化或还原（window_manager 照常从 WM_SIZE 发出 maximize 事件）。
namespace window_chrome {

// 注册通道并给 Flutter 子窗口挂上子类化过程。top_level 是主窗口，flutter_view 是铺满客户区的 Flutter 子窗口。
void Register(flutter::FlutterEngine* engine, HWND top_level, HWND flutter_view);
// 移除子类化并释放通道；须在引擎关闭前调用。
void Destroy();

// 预处理主窗口消息：已处理时返回结果，否则返回 nullopt，交给后续的 window_manager 与 DefWindowProc。
std::optional<LRESULT> HandleTopLevelMessage(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam);

}  // namespace window_chrome

#endif  // RUNNER_WINDOW_CHROME_H_
