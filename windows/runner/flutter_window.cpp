#include "flutter_window.h"

#include <optional>

#include "flutter/generated_plugin_registrant.h"
#include "desktop_lyric_window.h"
#include "window_chrome.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // 初始尺寸必须与窗口客户区一致，否则启动时会多一次渲染表面的创建与销毁。
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // 引擎或视图创建失败时放弃创建窗口。
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  desktop_lyric::Register(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());
  window_chrome::Register(flutter_controller_->engine(), GetHandle(),
                          flutter_controller_->view()->GetNativeWindow());

  // 等 Flutter 渲染出第一帧再显示窗口，避免闪白。
  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // 第一帧可能在上面的回调注册之前就已完成；强制再请求一帧，保证窗口最终会显示。
  // 若第一帧尚未完成，这个调用不产生影响。
  flutter_controller_->ForceRedraw();

  return true;
}

// 先销毁依赖引擎 messenger 的原生通道，再释放 flutter_controller_（引擎随之关闭）。
void FlutterWindow::OnDestroy() {
  desktop_lyric::Destroy();
  window_chrome::Destroy();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // 自绘最大化按钮需要的命中测试与非客户区鼠标消息（用于 Windows 11 贴靠布局菜单）。这里只认领落在最大化按钮
  // 矩形内的消息，并且先于 window_manager 的委托处理；window_manager 只在窗口不可调整大小时对 WM_NCHITTEST
  // 返回 HTNOWHERE，二者不冲突。
  if (std::optional<LRESULT> chrome =
          window_chrome::HandleTopLevelMessage(hwnd, message, wparam, lparam)) {
    return *chrome;
  }

  // 让 Flutter（包括插件）优先处理窗口消息。
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
