cmake_minimum_required(VERSION 3.14)
project(runner LANGUAGES CXX)

# 应用可执行文件。改名请改顶层 CMakeLists.txt 的 BINARY_NAME，改这里会导致 `flutter run` 失效。
# 新增的 runner 源文件需要加到这个列表里。
add_executable(${BINARY_NAME} WIN32
  "desktop_lyric_window.cpp"
  "flutter_window.cpp"
  "main.cpp"
  "payload_inflate.cpp"
  "single_file.cpp"
  "utils.cpp"
  "win32_window.cpp"
  "window_chrome.cpp"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
  "Runner.rc"
  "runner.exe.manifest"
)

# 套用顶层定义的标准编译设置。
apply_standard_settings(${BINARY_NAME})

# 把 Flutter 版本号作为预处理宏传入（Runner.rc 的版本信息会用到）。
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION=\"${FLUTTER_VERSION}\"")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MAJOR=${FLUTTER_VERSION_MAJOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MINOR=${FLUTTER_VERSION_MINOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_PATCH=${FLUTTER_VERSION_PATCH}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_BUILD=${FLUTTER_VERSION_BUILD}")

# 禁用与 std::min / std::max 冲突的 Windows min/max 宏。
target_compile_definitions(${BINARY_NAME} PRIVATE "NOMINMAX")

# 依赖库与头文件目录；应用自己的额外依赖也加在这里。
target_link_libraries(${BINARY_NAME} PRIVATE flutter flutter_wrapper_app)
target_link_libraries(${BINARY_NAME} PRIVATE "dwmapi.lib")
target_link_libraries(${BINARY_NAME} PRIVATE "comctl32.lib")
target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")

# 触发 Flutter 工具链的资源组装，不能删除。
add_dependencies(${BINARY_NAME} flutter_assemble)
