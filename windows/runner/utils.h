#ifndef RUNNER_UTILS_H_
#define RUNNER_UTILS_H_

#include <string>
#include <vector>

// 为进程新建控制台，并把 runner 与 Flutter 引擎的 stdout / stderr 重定向过去。
void CreateAndAttachConsole();

// 把以 NUL 结尾的 UTF-16 字符串转成 UTF-8；失败时返回空串。
std::string Utf8FromUtf16(const wchar_t* utf16_string);

// 取命令行参数（不含程序名），转成 UTF-8；失败时返回空列表。
std::vector<std::string> GetCommandLineArguments();

#endif  // RUNNER_UTILS_H_
