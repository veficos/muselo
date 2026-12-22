#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "single_file.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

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
