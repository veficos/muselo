#ifndef RUNNER_WIN32_WINDOW_H_
#define RUNNER_WIN32_WINDOW_H_

#include <windows.h>

#include <functional>
#include <memory>
#include <string>

// 支持高 DPI 的 Win32 顶层窗口基类（来自 Flutter 模板），子类通过重写 MessageHandler / OnCreate / OnDestroy
// 定制渲染与输入处理。
class Win32Window {
 public:
  struct Point {
    unsigned int x;
    unsigned int y;
    Point(unsigned int x, unsigned int y) : x(x), y(y) {}
  };

  struct Size {
    unsigned int width;
    unsigned int height;
    Size(unsigned int width, unsigned int height)
        : width(width), height(height) {}
  };

  Win32Window();
  virtual ~Win32Window();

  // 创建标题为 title 的窗口。origin 与 size 是逻辑像素，按 origin 所在显示器的 DPI 换算成物理像素。
  // 窗口创建后不可见，直到调用 Show。返回是否创建成功（包括子类 OnCreate 的结果）。
  bool Create(const std::wstring& title, const Point& origin, const Size& size);

  // 显示窗口；返回 ShowWindow 的结果。
  bool Show();

  // 销毁窗口并释放系统资源；最后一个窗口销毁时注销窗口类。
  void Destroy();

  // 把 content 设为子窗口，铺满客户区并获取焦点。
  void SetChildContent(HWND content);

  // 返回底层窗口句柄，供外部设置图标等属性；窗口已销毁时返回 nullptr。
  HWND GetHandle();

  // 为 true 时关闭本窗口会退出消息循环（即退出应用）。
  void SetQuitOnClose(bool quit_on_close);

  // 当前客户区矩形。
  RECT GetClientArea();

 protected:
  // 处理尺寸、DPI、激活、主题等窗口消息；子类可重写并在未处理时回落到这里。
  virtual LRESULT MessageHandler(HWND window,
                                 UINT const message,
                                 WPARAM const wparam,
                                 LPARAM const lparam) noexcept;

  // Create 成功创建窗口后调用，供子类初始化；返回 false 表示失败。
  virtual bool OnCreate();

  // Destroy 时调用，供子类释放资源。
  virtual void OnDestroy();

 private:
  friend class WindowClassRegistrar;

  // 系统窗口过程。在 WM_NCCREATE 时把 this 绑定到窗口并开启非客户区 DPI 自动缩放，
  // 其余消息转给 MessageHandler。
  static LRESULT CALLBACK WndProc(HWND const window,
                                  UINT const message,
                                  WPARAM const wparam,
                                  LPARAM const lparam) noexcept;

  // 从窗口的 GWLP_USERDATA 取回对应的 Win32Window 实例。
  static Win32Window* GetThisFromHandle(HWND const window) noexcept;

  // 让窗口边框的深浅色跟随系统「应用模式」设置。
  static void UpdateTheme(HWND const window);

  bool quit_on_close_ = false;

  // 顶层窗口句柄。
  HWND window_handle_ = nullptr;

  // 承载内容（Flutter 视图）的子窗口句柄。
  HWND child_content_ = nullptr;
};

#endif  // RUNNER_WIN32_WINDOW_H_
