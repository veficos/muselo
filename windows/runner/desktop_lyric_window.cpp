#include "desktop_lyric_window.h"

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <windows.h>
#include <windowsx.h>

#include <algorithm>
#include <cstring>
#include <memory>
#include <string>
#include <vector>

namespace desktop_lyric {
namespace {

using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;

constexpr wchar_t kClassName[] = L"MUSELO_DESKTOP_LYRIC";
constexpr UINT_PTR kHoverTimer = 1;
constexpr UINT_PTR kMovedTimer = 2;

struct Button {
  std::string id;
  double x0, y0, x1, y1;  // 单位是位图像素（与窗口物理像素一一对应）
};

struct State {
  std::unique_ptr<flutter::MethodChannel<EncodableValue>> channel;
  HWND hwnd = nullptr;
  // Dart 传来的是预乘 alpha 的 RGBA，这里转存为分层窗口需要的预乘 BGRA。
  // base 为未播放配色的整幅位图，played 为已播放配色，按 progress 裁剪到 clip 区域叠加。
  std::vector<uint8_t> base;
  std::vector<uint8_t> played;
  int width = 0;
  int height = 0;
  double clip[4] = {0, 0, 0, 0};
  double progress = 0;
  std::vector<Button> buttons;
  bool locked = false;
  bool hovered = false;
  bool visible = false;
  double scale = 1;
  POINT position = {0, 0};  // 窗口左上角屏幕坐标，物理像素
  int down_button = -1;
};

State* g = nullptr;

const EncodableValue* Find(const EncodableMap& map, const char* key) {
  auto it = map.find(EncodableValue(std::string(key)));
  return it == map.end() ? nullptr : &it->second;
}

double Number(const EncodableValue* v, double fallback) {
  if (v == nullptr) return fallback;
  if (auto d = std::get_if<double>(v)) return *d;
  if (auto i = std::get_if<int32_t>(v)) return static_cast<double>(*i);
  if (auto l = std::get_if<int64_t>(v)) return static_cast<double>(*l);
  return fallback;
}

double Number(const EncodableMap& map, const char* key, double fallback) { return Number(Find(map, key), fallback); }

void ToBgra(const std::vector<uint8_t>& rgba, std::vector<uint8_t>& out) {
  out.resize(rgba.size());
  for (size_t i = 0; i + 3 < rgba.size(); i += 4) {
    out[i] = rgba[i + 2];
    out[i + 1] = rgba[i + 1];
    out[i + 2] = rgba[i];
    out[i + 3] = rgba[i + 3];
  }
}

void Invoke(const char* method, EncodableMap args) {
  if (g == nullptr || !g->channel) return;
  g->channel->InvokeMethod(method, std::make_unique<EncodableValue>(std::move(args)));
}

// 合成当前帧：拷贝整幅 base，再把 played 按进度裁剪后以预乘 alpha 的 source-over 叠上去，
// 最后用 UpdateLayeredWindow 一次性提交到屏幕。
void Present() {
  if (g == nullptr || g->hwnd == nullptr || g->width <= 0 || g->height <= 0 ||
      g->base.size() < static_cast<size_t>(g->width) * g->height * 4) {
    return;
  }
  BITMAPINFO bmi = {};
  bmi.bmiHeader.biSize = sizeof(BITMAPINFOHEADER);
  bmi.bmiHeader.biWidth = g->width;
  bmi.bmiHeader.biHeight = -g->height;  // 负高度表示自上而下的行序，与 Dart 位图一致
  bmi.bmiHeader.biPlanes = 1;
  bmi.bmiHeader.biBitCount = 32;
  bmi.bmiHeader.biCompression = BI_RGB;
  HDC screen = GetDC(nullptr);
  HDC mem = CreateCompatibleDC(screen);
  void* bits = nullptr;
  HBITMAP bitmap = CreateDIBSection(screen, &bmi, DIB_RGB_COLORS, &bits, nullptr, 0);
  if (bitmap == nullptr || bits == nullptr) {
    DeleteDC(mem);
    ReleaseDC(nullptr, screen);
    return;
  }
  uint8_t* dst = static_cast<uint8_t*>(bits);
  std::memcpy(dst, g->base.data(), static_cast<size_t>(g->width) * g->height * 4);
  if (!g->played.empty() && g->progress > 0) {
    const int x0 = std::max(0, static_cast<int>(g->clip[0]));
    const int y0 = std::max(0, static_cast<int>(g->clip[1]));
    const int x1 = std::min(g->width, static_cast<int>(g->clip[0] + (g->clip[2] - g->clip[0]) * g->progress));
    const int y1 = std::min(g->height, static_cast<int>(g->clip[3]));
    for (int y = y0; y < y1; y++) {
      for (int x = x0; x < x1; x++) {
        const size_t i = (static_cast<size_t>(y) * g->width + x) * 4;
        const uint8_t* p = &g->played[i];
        const uint32_t inv = 255 - p[3];
        for (int c = 0; c < 4; c++) dst[i + c] = static_cast<uint8_t>(p[c] + (dst[i + c] * inv + 127) / 255);
      }
    }
  }
  HGDIOBJ old = SelectObject(mem, bitmap);
  SIZE size = {g->width, g->height};
  POINT source = {0, 0};
  BLENDFUNCTION blend = {AC_SRC_OVER, 0, 255, AC_SRC_ALPHA};
  UpdateLayeredWindow(g->hwnd, screen, &g->position, &size, mem, &source, 0, &blend, ULW_ALPHA);
  SelectObject(mem, old);
  DeleteObject(bitmap);
  DeleteDC(mem);
  ReleaseDC(nullptr, screen);
}

int HitButton(POINT client) {
  for (size_t i = 0; i < g->buttons.size(); i++) {
    const auto& b = g->buttons[i];
    if (client.x >= b.x0 && client.x < b.x1 && client.y >= b.y0 && client.y < b.y1) return static_cast<int>(i);
  }
  return -1;
}

// 按锁定与悬停状态切换 WS_EX_TRANSPARENT。
void ApplyLocked() {
  if (g->hwnd == nullptr) return;
  LONG_PTR ex = GetWindowLongPtr(g->hwnd, GWL_EXSTYLE);
  // 锁定时整窗鼠标穿透；只有光标停在按钮（解锁按钮）上时暂时取消穿透，让按钮可点。悬停状态来自定时轮询。
  bool transparent = g->locked;
  if (g->locked && g->hovered) {
    POINT cursor;
    GetCursorPos(&cursor);
    POINT client = {cursor.x - g->position.x, cursor.y - g->position.y};
    if (HitButton(client) >= 0) transparent = false;
  }
  const LONG_PTR next = transparent ? (ex | WS_EX_TRANSPARENT) : (ex & ~static_cast<LONG_PTR>(WS_EX_TRANSPARENT));
  if (next != ex) SetWindowLongPtr(g->hwnd, GWL_EXSTYLE, next);
}

void SetHover(bool hovered) {
  if (g->hovered == hovered) return;
  g->hovered = hovered;
  Invoke("hover", EncodableMap{{EncodableValue("value"), EncodableValue(hovered)}});
}

// 拖动结束时上报位置，换算成 Dart 使用的逻辑像素。
void ReportMoved() {
  RECT r;
  GetWindowRect(g->hwnd, &r);
  g->position = {r.left, r.top};
  Invoke("moved", EncodableMap{{EncodableValue("x"), EncodableValue(r.left / g->scale)},
                               {EncodableValue("y"), EncodableValue(r.top / g->scale)}});
}

LRESULT CALLBACK WndProc(HWND hwnd, UINT message, WPARAM wparam, LPARAM lparam) {
  switch (message) {
    case WM_NCHITTEST: {
      if (g->locked) {
        POINT client = {GET_X_LPARAM(lparam) - g->position.x, GET_Y_LPARAM(lparam) - g->position.y};
        return HitButton(client) >= 0 ? HTCLIENT : HTTRANSPARENT;
      }
      // 按钮以外的区域返回 HTCAPTION，按住即可由系统负责拖动窗口。
      POINT client = {GET_X_LPARAM(lparam) - g->position.x, GET_Y_LPARAM(lparam) - g->position.y};
      return HitButton(client) >= 0 ? HTCLIENT : HTCAPTION;
    }
    case WM_MOUSEACTIVATE:
      return MA_NOACTIVATE;
    case WM_LBUTTONDOWN: {
      POINT client = {GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
      g->down_button = HitButton(client);
      SetCapture(hwnd);
      return 0;
    }
    case WM_LBUTTONUP: {
      ReleaseCapture();
      POINT client = {GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)};
      const int hit = HitButton(client);
      if (hit >= 0 && hit == g->down_button) {
        Invoke("action", EncodableMap{{EncodableValue("id"), EncodableValue(g->buttons[hit].id)}});
      }
      g->down_button = -1;
      return 0;
    }
    case WM_NCRBUTTONUP:
    case WM_NCLBUTTONDBLCLK:
      return 0;  // 拦掉右键系统菜单和双击最大化（HTCAPTION 区域默认会有这些行为）
    case WM_MOVING:
    case WM_MOVE: {
      RECT r;
      GetWindowRect(hwnd, &r);
      g->position = {r.left, r.top};
      break;
    }
    case WM_EXITSIZEMOVE:
      ReportMoved();
      return 0;
    case WM_TIMER:
      if (wparam == kHoverTimer) {
        // 轮询光标是否在窗内：锁定后收不到鼠标消息，但仍要据此显示解锁按钮。
        POINT cursor;
        GetCursorPos(&cursor);
        RECT r;
        GetWindowRect(hwnd, &r);
        SetHover(PtInRect(&r, cursor) != FALSE);
        ApplyLocked();
        return 0;
      }
      break;
    case WM_CLOSE:
      return 0;  // 忽略 Alt+F4 等关闭请求，浮窗只由应用控制显隐
  }
  return DefWindowProc(hwnd, message, wparam, lparam);
}

void EnsureWindow() {
  if (g->hwnd != nullptr) return;
  HINSTANCE instance = GetModuleHandle(nullptr);
  WNDCLASSEXW wc = {};
  wc.cbSize = sizeof(wc);
  wc.lpfnWndProc = WndProc;
  wc.hInstance = instance;
  wc.hCursor = LoadCursor(nullptr, IDC_ARROW);
  wc.lpszClassName = kClassName;
  RegisterClassExW(&wc);
  g->hwnd = CreateWindowExW(WS_EX_LAYERED | WS_EX_TOOLWINDOW | WS_EX_TOPMOST | WS_EX_NOACTIVATE, kClassName,
                            L"Muselo Lyrics", WS_POPUP, 0, 0, 1, 1, nullptr, nullptr, instance, nullptr);
}

// show：x / y 为逻辑像素，按 scale（显示器缩放比）换算成物理像素后定位窗口；同时启动 120ms 的悬停轮询。
void HandleShow(const EncodableMap& args) {
  EnsureWindow();
  if (g->hwnd == nullptr) return;
  g->scale = std::max(1.0, Number(args, "scale", 1));
  g->position = {static_cast<LONG>(Number(args, "x", 0) * g->scale), static_cast<LONG>(Number(args, "y", 0) * g->scale)};
  SetWindowPos(g->hwnd, HWND_TOPMOST, g->position.x, g->position.y, 0, 0,
               SWP_NOSIZE | SWP_NOACTIVATE | SWP_SHOWWINDOW);
  g->visible = true;
  SetTimer(g->hwnd, kHoverTimer, 120, nullptr);
  ApplyLocked();
  Present();
}

// images：更新整幅位图、裁剪区、按钮表与进度。base 尺寸不符时整条消息忽略；played 尺寸不符时只清掉 played。
void HandleImages(const EncodableMap& args) {
  const int width = static_cast<int>(Number(args, "width", 0));
  const int height = static_cast<int>(Number(args, "height", 0));
  auto base = Find(args, "base");
  auto played = Find(args, "played");
  auto base_bytes = base ? std::get_if<std::vector<uint8_t>>(base) : nullptr;
  if (base_bytes == nullptr || width <= 0 || height <= 0 ||
      base_bytes->size() < static_cast<size_t>(width) * height * 4) {
    return;
  }
  g->width = width;
  g->height = height;
  ToBgra(*base_bytes, g->base);
  auto played_bytes = played ? std::get_if<std::vector<uint8_t>>(played) : nullptr;
  if (played_bytes != nullptr && played_bytes->size() == base_bytes->size()) {
    ToBgra(*played_bytes, g->played);
  } else {
    g->played.clear();
  }
  if (auto clip = Find(args, "clip")) {
    if (auto list = std::get_if<EncodableList>(clip); list && list->size() == 4) {
      for (size_t i = 0; i < 4; i++) g->clip[i] = Number(&(*list)[i], 0);
    }
  }
  g->buttons.clear();
  if (auto buttons = Find(args, "buttons")) {
    if (auto list = std::get_if<EncodableList>(buttons)) {
      for (const auto& item : *list) {
        auto b = std::get_if<EncodableList>(&item);
        if (b == nullptr || b->size() != 5) continue;
        auto id = std::get_if<std::string>(&(*b)[0]);
        if (id == nullptr) continue;
        g->buttons.push_back({*id, Number(&(*b)[1], 0), Number(&(*b)[2], 0), Number(&(*b)[3], 0), Number(&(*b)[4], 0)});
      }
    }
  }
  g->progress = Number(args, "progress", g->progress);
  ApplyLocked();
  Present();
}

void HandleCall(const flutter::MethodCall<EncodableValue>& call,
                std::unique_ptr<flutter::MethodResult<EncodableValue>> result) {
  static const EncodableMap kEmpty;
  const auto* map = call.arguments() ? std::get_if<EncodableMap>(call.arguments()) : nullptr;
  const EncodableMap& args = map ? *map : kEmpty;
  const std::string& method = call.method_name();
  if (method == "show") {
    HandleShow(args);
  } else if (method == "hide") {
    if (g->hwnd != nullptr) {
      KillTimer(g->hwnd, kHoverTimer);
      ShowWindow(g->hwnd, SW_HIDE);
    }
    g->visible = false;
    g->hovered = false;
  } else if (method == "images") {
    HandleImages(args);
  } else if (method == "progress") {
    g->progress = Number(args, "value", 0);
    Present();
  } else if (method == "locked") {
    auto v = Find(args, "value");
    auto b = v ? std::get_if<bool>(v) : nullptr;
    g->locked = b != nullptr && *b;
    ApplyLocked();
  } else {
    result->NotImplemented();
    return;
  }
  result->Success();
}

}  // namespace

void Register(flutter::FlutterEngine* engine) {
  if (g != nullptr) return;
  g = new State();
  g->channel = std::make_unique<flutter::MethodChannel<EncodableValue>>(
      engine->messenger(), "muselo/desktop_lyric_window", &flutter::StandardMethodCodec::GetInstance());
  g->channel->SetMethodCallHandler(HandleCall);
}

void Destroy() {
  if (g == nullptr) return;
  if (g->hwnd != nullptr) DestroyWindow(g->hwnd);
  g->hwnd = nullptr;
  g->channel = nullptr;
}

}  // namespace desktop_lyric
