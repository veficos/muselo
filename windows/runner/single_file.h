#ifndef RUNNER_SINGLE_FILE_H_
#define RUNNER_SINGLE_FILE_H_

#include <string>

// 单文件版：muselo.exe 末尾附带了整个程序目录（flutter_windows.dll、插件 DLL、data\）。
// 启动时把它们解到 <程序目录>\Cache\Runtime\<版本哈希>（程序目录不可写时用
// %LOCALAPPDATA%\Muselo\Runtime\<版本哈希>），同一版本只解一次。
//
// 附带数据的格式（第 2 版，由 tool/pack_single_file.py 写入，小端序）：
//   记录 × N：u32 路径字节数、UTF-8 相对路径（/ 分隔）、u8 存储方式（0 = 原样，1 = 原始 DEFLATE）、
//             u64 原始字节数、u64 存储字节数、u32 原始内容的 CRC-32、存储的内容
//   结尾 40 字节：char[8] "MUSELOP2"、u64 数据起始偏移、u64 数据字节数、char[16] 版本哈希
// 第 1 版（"MUSELOPK"，不压缩、记录里没有存储方式/CRC）已不再支持；换魔数保证新旧格式不会被互相误读。
struct PackedRuntime {
  // exe 末尾带有程序数据（单文件版）。为 false 时按普通目录版运行，dir 为空。
  bool packed = false;
  // 解出的程序目录（含 flutter_windows.dll 与 data\）。
  std::wstring dir;
  // 非空表示解包失败，应提示后退出。
  std::wstring error;
};

// 检查 [exe_path]（为空时取当前进程的 exe）是否为单文件版，是则确保程序目录已解出。
// [base_override] 非空时用它作为 Runtime 根目录（测试用）。
PackedRuntime PrepareRuntime(const std::wstring& exe_path = L"",
                             const std::wstring& base_override = L"");

// 让之后按名字加载的 DLL（延迟加载的引擎与插件、Dart FFI 打开的 sqlite3.dll 等）在 [dir] 里找到。
void UseRuntimeDllDirectory(const std::wstring& dir);

// 绿色版（程序目录可写）：把本进程的 TMP / TEMP 指到 <程序目录>\Cache\Temp，引擎、插件（mpv 的资源副本等）
// 与 Dart 的 Directory.systemTemp 都不再往 %TEMP% 写文件；顺带删掉旧版本留在 %TEMP% 里的 mpv 资源副本。
// 程序目录不可写时什么也不做。须在加载引擎和插件之前调用。
void UsePortableTempDir();

#endif  // RUNNER_SINGLE_FILE_H_
