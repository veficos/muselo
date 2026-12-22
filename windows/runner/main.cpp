#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <cwchar>

#include "flutter_window.h"
#include "single_file.h"
#include "utils.h"

namespace {

// 主窗口的类名与标题（见 win32_window.cpp 与下面的 window.Create）。类名是 Flutter 模板通用的，
// 要连标题一起匹配，并排除本进程，才不会误认其他 Flutter 应用。
constexpr wchar_t kMainWindowClass[] = L"FLUTTER_RUNNER_WIN32_WINDOW";
constexpr wchar_t kMainWindowTitle[] = L"Muselo";

BOOL CALLBACK FindMainWindow(HWND hwnd, LPARAM param) {
  wchar_t name[64] = {};
  if (::GetClassNameW(hwnd, name, 64) == 0 || wcscmp(name, kMainWindowClass) != 0) return TRUE;
  if (::GetWindowTextW(hwnd, name, 64) == 0 || wcscmp(name, kMainWindowTitle) != 0) return TRUE;
  DWORD pid = 0;
  ::GetWindowThreadProcessId(hwnd, &pid);
  if (pid == ::GetCurrentProcessId()) return TRUE;
  *reinterpret_cast<HWND*>(param) = hwnd;
  return FALSE;
}

// 已有实例在运行：把它的窗口调到前台（缩到托盘或最小化时一并显示 / 还原），返回 true 表示本进程应退出。
// 先启动的实例可能还没建好窗口，也可能正在退出（窗口已关、进程未结束）：最多等 5 秒，期间互斥量
// 被释放（WAIT_ABANDONED 也算）就说明旧实例已经退出，本进程接着正常启动。
bool ActivateExistingInstance(HANDLE mutex) {
  for (int i = 0; i < 50; ++i) {
    HWND hwnd = nullptr;
    ::EnumWindows(FindMainWindow, reinterpret_cast<LPARAM>(&hwnd));
    if (hwnd != nullptr) {
      DWORD pid = 0;
      ::GetWindowThreadProcessId(hwnd, &pid);
      ::AllowSetForegroundWindow(pid);
      if (!::IsWindowVisible(hwnd)) ::ShowWindow(hwnd, SW_SHOW);
      if (::IsIconic(hwnd)) ::ShowWindow(hwnd, SW_RESTORE);
      ::SetForegroundWindow(hwnd);
      return true;
    }
    const DWORD wait = ::WaitForSingleObject(mutex, 100);
    if (wait == WAIT_OBJECT_0 || wait == WAIT_ABANDONED) return false;
  }
  return true;
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // 同一用户同时只运行一个 Muselo：再次打开时激活已有窗口后退出（在解压运行文件之前判断，退出得快）。
  // 主线程持有互斥量直到进程结束，由系统释放，不需要手动关闭。
  HANDLE single_instance = ::CreateMutexW(nullptr, TRUE, L"Local\\com.muselo.app.SingleInstance");
  if (single_instance != nullptr && ::GetLastError() == ERROR_ALREADY_EXISTS &&
      ActivateExistingInstance(single_instance)) {
    ::CloseHandle(single_instance);
    return EXIT_SUCCESS;
  }

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  // 临时文件放进程序目录下的 Cache\Temp（绿色版），不写 %TEMP%。
  UsePortableTempDir();

  // 单文件版：先把附带的引擎、插件与 data\ 解出来，再加载这些（延迟加载的）DLL。
  // 在这之前不能调用 flutter_windows.dll 或任何插件 DLL 里的函数。
  const PackedRuntime runtime = PrepareRuntime();
  if (!runtime.error.empty()) {
    const std::wstring text = L"Muselo \u65e0\u6cd5\u542f\u52a8\uff08\u89e3\u538b\u7a0b\u5e8f\u6587\u4ef6\u5931\u8d25\uff09\n"
                              L"Muselo could not start (failed to unpack program files).\n\n" + runtime.error;
    ::MessageBoxW(nullptr, text.c_str(), L"Muselo", MB_OK | MB_ICONERROR);
    ::CoUninitialize();
    return EXIT_FAILURE;
  }
  if (runtime.packed) UseRuntimeDllDirectory(runtime.dir);

  flutter::DartProject project(runtime.packed ? runtime.dir + L"\\data" : L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 800);
  if (!window.Create(L"Muselo", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
