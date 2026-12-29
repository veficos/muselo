# Windows 桌面端顶层构建配置（基于 Flutter 模板）。
cmake_minimum_required(VERSION 3.14)
project(muselo LANGUAGES CXX)

# 可执行文件名，即磁盘上的程序名。
set(BINARY_NAME "muselo")

# 显式启用新版策略，避免较新 CMake 报警告。
cmake_policy(VERSION 3.14...3.25)

# 构建类型：多配置生成器（Visual Studio）提供三种配置，单配置时默认 Debug。
get_property(IS_MULTICONFIG GLOBAL PROPERTY GENERATOR_IS_MULTI_CONFIG)
if(IS_MULTICONFIG)
  set(CMAKE_CONFIGURATION_TYPES "Debug;Profile;Release"
    CACHE STRING "" FORCE)
else()
  if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
    set(CMAKE_BUILD_TYPE "Debug" CACHE
      STRING "Flutter build mode" FORCE)
    set_property(CACHE CMAKE_BUILD_TYPE PROPERTY STRINGS
      "Debug" "Profile" "Release")
  endif()
endif()
# Profile 模式沿用 Release 的编译与链接参数。
set(CMAKE_EXE_LINKER_FLAGS_PROFILE "${CMAKE_EXE_LINKER_FLAGS_RELEASE}")
set(CMAKE_SHARED_LINKER_FLAGS_PROFILE "${CMAKE_SHARED_LINKER_FLAGS_RELEASE}")
set(CMAKE_C_FLAGS_PROFILE "${CMAKE_C_FLAGS_RELEASE}")
set(CMAKE_CXX_FLAGS_PROFILE "${CMAKE_CXX_FLAGS_RELEASE}")

# 所有工程统一使用 Unicode（宽字符）Win32 API。
add_definitions(-DUNICODE -D_UNICODE)
# flutter_inappwebview_windows 仍在用 <experimental/coroutine>（/await），MSVC 14.52 起这个头文件默认报错。
# 用该头文件自己提供的宏维持编译，直到插件迁移到 C++20 的 <coroutine>。
add_definitions(-D_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS)

# 大多数 target 共用的编译设置。插件默认也会调用它，新增选项优先加到具体 target 上，不要改这里。
function(APPLY_STANDARD_SETTINGS TARGET)
  target_compile_features(${TARGET} PUBLIC cxx_std_17)
  target_compile_options(${TARGET} PRIVATE /W4 /WX /wd"4100")
  target_compile_options(${TARGET} PRIVATE /EHsc)
  target_compile_definitions(${TARGET} PRIVATE "_HAS_EXCEPTIONS=0")
  target_compile_definitions(${TARGET} PRIVATE "$<$<CONFIG:Debug>:_DEBUG>")
endfunction()

# Flutter 引擎库与工具链的构建规则。
set(FLUTTER_MANAGED_DIR "${CMAKE_CURRENT_SOURCE_DIR}/flutter")
add_subdirectory(${FLUTTER_MANAGED_DIR})

# 应用本体，见 runner/CMakeLists.txt。
add_subdirectory("runner")


# Generated plugin build rules, which manage building the plugins and adding
# them to the application.
include(flutter/generated_plugins.cmake)

# 单文件版由 tool/pack_single_file.py 把整个程序目录附在 muselo.exe 末尾，启动时先把引擎和插件 DLL
# 解到 Cache\Runtime\<版本>（见 runner/single_file.cpp）。因此这些 DLL 全部改为延迟加载：首次调用其中的函数时
# 才按 SetDllDirectory 设定的目录查找。普通目录版不受影响，照常从 exe 旁边加载。
if(MSVC)
  target_link_options(${BINARY_NAME} PRIVATE "/DELAYLOAD:flutter_windows.dll")
  foreach(plugin ${FLUTTER_PLUGIN_LIST})
    target_link_options(${BINARY_NAME} PRIVATE "/DELAYLOAD:$<TARGET_FILE_NAME:${plugin}_plugin>")
  endforeach(plugin)
  target_link_libraries(${BINARY_NAME} PRIVATE delayimp.lib)
endif()


# === 安装 ===
# 运行所需文件直接拷到 exe 旁边，使其可就地运行；不像 Linux 那样单独生成 bundle，
# 这样在 Visual Studio 里构建后也能直接运行。
set(BUILD_BUNDLE_DIR "$<TARGET_FILE_DIR:${BINARY_NAME}>")
# 运行依赖 install 步骤，因此让它成为默认构建的一部分。
set(CMAKE_VS_INCLUDE_INSTALL_TO_DEFAULT_BUILD 1)
if(CMAKE_INSTALL_PREFIX_INITIALIZED_TO_DEFAULT)
  set(CMAKE_INSTALL_PREFIX "${BUILD_BUNDLE_DIR}" CACHE PATH "..." FORCE)
endif()

set(INSTALL_BUNDLE_DATA_DIR "${CMAKE_INSTALL_PREFIX}/data")
set(INSTALL_BUNDLE_LIB_DIR "${CMAKE_INSTALL_PREFIX}")

install(TARGETS ${BINARY_NAME} RUNTIME DESTINATION "${CMAKE_INSTALL_PREFIX}"
  COMPONENT Runtime)

install(FILES "${FLUTTER_ICU_DATA_FILE}" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  COMPONENT Runtime)

install(FILES "${FLUTTER_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
  COMPONENT Runtime)

if(PLUGIN_BUNDLED_LIBRARIES)
  install(FILES "${PLUGIN_BUNDLED_LIBRARIES}"
    DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
endif()

# 拷贝各依赖包 build.dart 产出的 native assets。
set(NATIVE_ASSETS_DIR "${PROJECT_BUILD_DIR}native_assets/windows/")
install(DIRECTORY "${NATIVE_ASSETS_DIR}"
   DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
   COMPONENT Runtime)

# 每次完整重拷 flutter_assets，避免残留上次安装的旧文件。
set(FLUTTER_ASSET_DIR_NAME "flutter_assets")
install(CODE "
  file(REMOVE_RECURSE \"${INSTALL_BUNDLE_DATA_DIR}/${FLUTTER_ASSET_DIR_NAME}\")
  " COMPONENT Runtime)
install(DIRECTORY "${PROJECT_BUILD_DIR}/${FLUTTER_ASSET_DIR_NAME}"
  DESTINATION "${INSTALL_BUNDLE_DATA_DIR}" COMPONENT Runtime)

# 只有 Profile / Release 构建才有 AOT 库。
install(FILES "${AOT_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  CONFIGURATIONS Profile;Release
  COMPONENT Runtime)
