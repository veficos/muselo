#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>

#include <memory>

#include "win32_window.h"

// 承载 Flutter 视图的主窗口，同时挂接桌面歌词浮窗与自绘窗口边框的原生通道。
class FlutterWindow : public Win32Window {
 public:
  // 创建运行 project 的 Flutter 视图窗口；视图在 OnCreate 中才真正建立。
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window 回调
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  flutter::DartProject project_;

  // 窗口承载的 Flutter 实例；OnDestroy 时释放，引擎随之关闭。
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
