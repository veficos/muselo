#include "window_chrome.h"

#include <commctrl.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <windowsx.h>

#include <cmath>
#include <memory>
#include <string>

namespace window_chrome {
namespace {

using flutter::EncodableMap;
using flutter::EncodableValue;

constexpr UINT_PTR kViewSubclassId = 0x4D43;  // 任意的子类化 ID，取 ASCII 'MC'

struct State {
  std::unique_ptr<flutter::MethodChannel<EncodableValue>> channel;
  HWND top_level = nullptr;
  HWND view = nullptr;
  // 最大化按钮在 Flutter 子窗口客户区中的矩形（物理像素）；空矩形表示当前没有该按钮（全屏、macOS 式布局等）。
  RECT maximize = {0, 0, 0, 0};
  bool hover = false;
  bool pressed = false;
  bool tracking = false;
};

State* g = nullptr;

double Number(const EncodableMap& map, const char* key, double fallback) {
  auto it = map.find(EncodableValue(std::string(key)));
  if (it == map.end()) return fallback;
  if (auto d = std::get_if<double>(&it->second)) return *d;
  if (auto i = std::get_if<int32_t>(&it->second)) return static_cast<double>(*i);
  if (auto l = std::get_if<int64_t>(&it->second)) return static_cast<double>(*l);
  return fallback;
}

// lparam 为 WM_NCHITTEST 携带的屏幕坐标。
bool InMaximizeButton(LPARAM lparam) {
  if (g == nullptr || g->view == nullptr || IsRectEmpty(&g->maximize)) return false;
  POINT point = {GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
  if (!ScreenToClient(g->view, &point)) return false;
  return PtInRect(&g->maximize, point) != FALSE;
}

// 悬停或按下状态变化时通知 Dart。HTMAXBUTTON 区域内 Flutter 收不到鼠标消息，按钮的视觉反馈全靠这里回传。
void SetButtonState(bool hover, bool pressed) {
  if (g == nullptr || (g->hover == hover && g->pressed == pressed)) return;
  g->hover = hover;
  g->pressed = pressed;
  if (!g->channel) return;
  g->channel->InvokeMethod(
      "maximizeButtonState",
      std::make_unique<EncodableValue>(EncodableMap{{EncodableValue("hover"), EncodableValue(hover)},
                                                    {EncodableValue("pressed"), EncodableValue(pressed)}}));
}

// Flutter 子窗口铺满客户区，系统先对它做命中测试。在最大化按钮上返回 HTTRANSPARENT，系统就会转问下层的
// 顶层窗口（同一线程才有效），由顶层窗口返回 HTMAXBUTTON。
LRESULT CALLBACK ViewSubclassProc(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam, UINT_PTR id,
                                  DWORD_PTR /*ref_data*/) {
  if (message == WM_NCHITTEST && InMaximizeButton(lparam)) {
    return HTTRANSPARENT;
  }
  if (message == WM_NCDESTROY) {
    RemoveWindowSubclass(hwnd, ViewSubclassProc, id);
  }
  return DefSubclassProc(hwnd, message, wparam, lparam);
}

// setMaximizeButtonRect：参数为逻辑像素矩形与 scale；宽高非正表示清除按钮。换算时向外取整，避免边缘漏判。
void HandleCall(const flutter::MethodCall<EncodableValue>& call,
                std::unique_ptr<flutter::MethodResult<EncodableValue>> result) {
  static const EncodableMap kEmpty;
  const auto* map = call.arguments() ? std::get_if<EncodableMap>(call.arguments()) : nullptr;
  const EncodableMap& args = map ? *map : kEmpty;
  if (call.method_name() == "setMaximizeButtonRect") {
    const double scale = Number(args, "scale", 1);
    const double left = Number(args, "left", 0);
    const double top = Number(args, "top", 0);
    const double width = Number(args, "width", 0);
    const double height = Number(args, "height", 0);
    if (width <= 0 || height <= 0 || scale <= 0) {
      SetRectEmpty(&g->maximize);
      SetButtonState(false, false);
    } else {
      g->maximize = {static_cast<LONG>(std::floor(left * scale)), static_cast<LONG>(std::floor(top * scale)),
                     static_cast<LONG>(std::ceil((left + width) * scale)),
                     static_cast<LONG>(std::ceil((top + height) * scale))};
    }
    result->Success();
    return;
  }
  result->NotImplemented();
}

}  // namespace

void Register(flutter::FlutterEngine* engine, HWND top_level, HWND flutter_view) {
  if (g != nullptr) return;
  g = new State();
  g->top_level = top_level;
  g->view = flutter_view;
  if (flutter_view != nullptr) {
    SetWindowSubclass(flutter_view, ViewSubclassProc, kViewSubclassId, 0);
  }
  g->channel = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      engine->messenger(), "com.muselo.app/windowChrome", &flutter::StandardMethodCodec::GetInstance());
  g->channel->SetMethodCallHandler(HandleCall);
}

void Destroy() {
  if (g == nullptr) return;
  if (g->view != nullptr && IsWindow(g->view)) {
    RemoveWindowSubclass(g->view, ViewSubclassProc, kViewSubclassId);
  }
  g->channel = nullptr;
  delete g;
  g = nullptr;
}

std::optional<LRESULT> HandleTopLevelMessage(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam) {
  if (g == nullptr || hwnd != g->top_level) return std::nullopt;
  switch (message) {
    case WM_NCHITTEST:
      if (InMaximizeButton(lparam)) return HTMAXBUTTON;
      break;
    case WM_NCMOUSEMOVE:
      if (wparam == HTMAXBUTTON) {
        if (!g->tracking) {
          // 订阅 WM_NCMOUSELEAVE，光标移回 Flutter 区域或移出窗口时才能清掉悬停状态。
          TRACKMOUSEEVENT track = {};
          track.cbSize = sizeof(track);
          track.dwFlags = TME_LEAVE | TME_NONCLIENT;
          track.hwndTrack = hwnd;
          g->tracking = TrackMouseEvent(&track) != FALSE;
        }
        SetButtonState(true, g->pressed);
        // 不能交给 DefWindowProc：标题栏虽已隐藏，系统仍会在非客户区画出旧式按钮。贴靠布局由命中测试触发，不受影响。
        return 0;
      }
      SetButtonState(false, false);
      break;
    case WM_NCMOUSELEAVE:
      g->tracking = false;
      SetButtonState(false, false);
      break;
    case WM_NCLBUTTONDOWN:
    case WM_NCLBUTTONDBLCLK:
      if (wparam == HTMAXBUTTON) {
        SetButtonState(true, true);
        return 0;
      }
      break;
    case WM_NCLBUTTONUP:
      if (wparam == HTMAXBUTTON) {
        // 只有在按钮上按下、又在按钮上松开才算一次点击。
        const bool click = g->pressed;
        SetButtonState(true, false);
        if (click) {
          PostMessage(hwnd, WM_SYSCOMMAND, IsZoomed(hwnd) ? SC_RESTORE : SC_MAXIMIZE, 0);
        }
        return 0;
      }
      SetButtonState(g->hover, false);
      break;
  }
  return std::nullopt;
}

}  // namespace window_chrome
