cmake_minimum_required(VERSION 3.13)
project(runner LANGUAGES CXX)

# 应用可执行文件。改名请改顶层 CMakeLists.txt 的 BINARY_NAME，改这里会导致 `flutter run` 失效。
# 新增的 runner 源文件需要加到这个列表里。
add_executable(${BINARY_NAME}
  "main.cc"
  "my_application.cc"
  "desktop_lyric_window.cc"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
)

# 套用顶层定义的标准编译设置。
apply_standard_settings(${BINARY_NAME})

# 把应用 ID 作为预处理宏传给 my_application.cc。
add_definitions(-DAPPLICATION_ID="${APPLICATION_ID}")

# 链接依赖；应用自己的额外依赖也加在这里。
target_link_libraries(${BINARY_NAME} PRIVATE flutter)
target_link_libraries(${BINARY_NAME} PRIVATE PkgConfig::GTK)

target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")
