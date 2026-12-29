#include "single_file.h"

#include "payload_inflate.h"

#include <windows.h>

#include <cstdint>
#include <cwchar>
#include <cstring>
#include <memory>
#include <string>
#include <vector>

namespace {

constexpr char kMagic[8] = {'M', 'U', 'S', 'E', 'L', 'O', 'P', '2'};
constexpr uint8_t kMethodStored = 0;
constexpr uint8_t kMethodDeflate = 1;
constexpr size_t kTrailerSize = 8 + 8 + 8 + 16;
constexpr wchar_t kCompleteMarker[] = L".complete";

struct Handle {
  HANDLE h = INVALID_HANDLE_VALUE;
  explicit Handle(HANDLE v) : h(v) {}
  ~Handle() {
    if (h != INVALID_HANDLE_VALUE) ::CloseHandle(h);
  }
  Handle(const Handle&) = delete;
  Handle& operator=(const Handle&) = delete;
  bool ok() const { return h != INVALID_HANDLE_VALUE; }
};

std::wstring ModulePath() {
  std::vector<wchar_t> buf(MAX_PATH);
  for (;;) {
    DWORD n = ::GetModuleFileNameW(nullptr, buf.data(), static_cast<DWORD>(buf.size()));
    if (n == 0) return L"";
    if (n < buf.size()) return std::wstring(buf.data(), n);
    buf.resize(buf.size() * 2);
  }
}

std::wstring DirName(const std::wstring& path) {
  size_t i = path.find_last_of(L"\\/");
  return i == std::wstring::npos ? L"." : path.substr(0, i);
}

bool Exists(const std::wstring& path) {
  return ::GetFileAttributesW(path.c_str()) != INVALID_FILE_ATTRIBUTES;
}

bool IsDir(const std::wstring& path) {
  DWORD a = ::GetFileAttributesW(path.c_str());
  return a != INVALID_FILE_ATTRIBUTES && (a & FILE_ATTRIBUTE_DIRECTORY);
}

// 逐级创建目录，已存在也算成功。
bool MakeDirs(const std::wstring& path) {
  if (path.empty() || IsDir(path)) return true;
  std::wstring parent = DirName(path);
  if (parent != path && !parent.empty() && parent.back() != L':' && !MakeDirs(parent)) return false;
  return ::CreateDirectoryW(path.c_str(), nullptr) || ::GetLastError() == ERROR_ALREADY_EXISTS;
}

// 尽力递归删除整个目录，返回是否全部删除。
bool RemoveTree(const std::wstring& dir) {
  if (!IsDir(dir)) return true;
  WIN32_FIND_DATAW fd;
  HANDLE find = ::FindFirstFileW((dir + L"\\*").c_str(), &fd);
  bool ok = true;
  if (find != INVALID_HANDLE_VALUE) {
    do {
      if (!wcscmp(fd.cFileName, L".") || !wcscmp(fd.cFileName, L"..")) continue;
      std::wstring child = dir + L"\\" + fd.cFileName;
      if (fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) {
        ok = RemoveTree(child) && ok;
      } else {
        if (fd.dwFileAttributes & FILE_ATTRIBUTE_READONLY) ::SetFileAttributesW(child.c_str(), FILE_ATTRIBUTE_NORMAL);
        ok = ::DeleteFileW(child.c_str()) && ok;
      }
    } while (::FindNextFileW(find, &fd));
    ::FindClose(find);
  }
  return ::RemoveDirectoryW(dir.c_str()) && ok;
}

bool Writable(const std::wstring& dir) {
  if (!MakeDirs(dir)) return false;
  std::wstring probe = dir + L"\\.muselo_probe";
  Handle h(::CreateFileW(probe.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS,
                         FILE_ATTRIBUTE_TEMPORARY | FILE_FLAG_DELETE_ON_CLOSE, nullptr));
  return h.ok();
}

std::wstring FromUtf8(const std::string& s) {
  if (s.empty()) return L"";
  int n = ::MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s.data(), static_cast<int>(s.size()), nullptr, 0);
  if (n <= 0) return L"";
  std::wstring out(static_cast<size_t>(n), L'\0');
  ::MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, s.data(), static_cast<int>(s.size()), out.data(), n);
  return out;
}

bool ReadAt(HANDLE h, uint64_t offset, void* buf, DWORD size) {
  LARGE_INTEGER pos;
  pos.QuadPart = static_cast<LONGLONG>(offset);
  if (!::SetFilePointerEx(h, pos, nullptr, FILE_BEGIN)) return false;
  DWORD got = 0;
  return ::ReadFile(h, buf, size, &got, nullptr) && got == size;
}

bool ReadExact(HANDLE h, void* buf, DWORD size) {
  DWORD got = 0;
  return ::ReadFile(h, buf, size, &got, nullptr) && got == size;
}

uint64_t LoadU64(const unsigned char* p) {
  uint64_t v = 0;
  for (int i = 7; i >= 0; --i) v = (v << 8) | p[i];
  return v;
}

// 防止路径穿越：记录里的相对路径只能是普通子路径，不能是绝对路径，也不能含 .. 或盘符。
bool SafeRelativePath(const std::wstring& rel) {
  if (rel.empty() || rel[0] == L'/' || rel[0] == L'\\' || rel.find(L':') != std::wstring::npos) return false;
  size_t start = 0;
  while (start <= rel.size()) {
    size_t end = rel.find_first_of(L"/\\", start);
    if (end == std::wstring::npos) end = rel.size();
    std::wstring part = rel.substr(start, end - start);
    if (part.empty() || part == L"." || part == L"..") return false;
    start = end + 1;
  }
  return true;
}

uint32_t LoadU32(const unsigned char* p) {
  return static_cast<uint32_t>(p[0]) | (static_cast<uint32_t>(p[1]) << 8) | (static_cast<uint32_t>(p[2]) << 16) |
         (static_cast<uint32_t>(p[3]) << 24);
}

// 作为 InflateIo 的回调上下文：从 exe 顺序读取一条记录的存储内容（最多 remaining 字节），
// 把解出的内容写入目标文件并累计 CRC。
struct RecordIo {
  HANDLE in = INVALID_HANDLE_VALUE;
  HANDLE out = INVALID_HANDLE_VALUE;
  uint64_t remaining = 0;
  uint32_t crc = 0;

  static size_t Read(void* ctx, uint8_t* buf, size_t cap) {
    auto* self = static_cast<RecordIo*>(ctx);
    const uint64_t want64 = self->remaining < cap ? self->remaining : cap;
    if (want64 == 0) return 0;
    const DWORD want = static_cast<DWORD>(want64 < (1u << 30) ? want64 : (1u << 30));
    if (!ReadExact(self->in, buf, want)) return SIZE_MAX;
    self->remaining -= want;
    return want;
  }

  static bool Write(void* ctx, const uint8_t* data, size_t size) {
    auto* self = static_cast<RecordIo*>(ctx);
    self->crc = Crc32(self->crc, data, size);
    while (size > 0) {
      const DWORD chunk = static_cast<DWORD>(size < (1u << 30) ? size : (1u << 30));
      DWORD written = 0;
      if (!::WriteFile(self->out, data, chunk, &written, nullptr) || written != chunk) return false;
      data += chunk;
      size -= chunk;
    }
    return true;
  }
};

// 把 file 中 [offset, offset+size) 范围内的全部记录解到 dir；成功返回空串，否则返回错误描述。
std::wstring ExtractTo(HANDLE file, uint64_t offset, uint64_t size, const std::wstring& dir) {
  LARGE_INTEGER pos;
  pos.QuadPart = static_cast<LONGLONG>(offset);
  if (!::SetFilePointerEx(file, pos, nullptr, FILE_BEGIN)) return L"seek failed";
  const uint64_t end = offset + size;
  uint64_t at = offset;
  constexpr uint32_t kFieldsSize = 1 + 8 + 8 + 4;
  std::vector<uint8_t> buf(1 << 20);
  while (at < end) {
    unsigned char head[4];
    if (end - at < 4 || !ReadExact(file, head, 4)) return L"truncated record";
    const uint32_t len = LoadU32(head);
    at += 4;
    if (len == 0 || len > 4096 || end - at < len + static_cast<uint64_t>(kFieldsSize)) return L"bad record header";
    std::string rel8(len, '\0');
    if (!ReadExact(file, rel8.data(), len)) return L"truncated path";
    unsigned char fields[kFieldsSize];
    if (!ReadExact(file, fields, kFieldsSize)) return L"truncated record header";
    at += len + kFieldsSize;
    const uint8_t method = fields[0];
    const uint64_t raw_size = LoadU64(fields + 1);
    const uint64_t stored_size = LoadU64(fields + 9);
    const uint32_t crc = LoadU32(fields + 17);
    if (stored_size > end - at) return L"bad record size";
    if (method != kMethodStored && method != kMethodDeflate) return L"unknown compression method";
    if (method == kMethodStored && stored_size != raw_size) return L"bad record size";
    std::wstring rel = FromUtf8(rel8);
    if (!SafeRelativePath(rel)) return L"unsafe path in package";
    for (auto& c : rel) {
      if (c == L'/') c = L'\\';
    }
    std::wstring target = dir + L"\\" + rel;
    if (!MakeDirs(DirName(target))) return L"cannot create " + DirName(target);
    Handle out(::CreateFileW(target.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr));
    if (!out.ok()) return L"cannot write " + target;
    RecordIo io;
    io.in = file;
    io.out = out.h;
    io.remaining = stored_size;
    if (method == kMethodStored) {
      while (io.remaining > 0) {
        const size_t got = RecordIo::Read(&io, buf.data(), buf.size());
        if (got == SIZE_MAX || got == 0) return L"truncated file data";
        if (!RecordIo::Write(&io, buf.data(), got)) return L"write failed: " + target;
      }
    } else {
      InflateIo callbacks;
      callbacks.ctx = &io;
      callbacks.read = &RecordIo::Read;
      callbacks.write = &RecordIo::Write;
      if (const char* err = InflateRaw(callbacks, raw_size)) {
        std::wstring message = L"cannot unpack " + target + L": ";
        for (const char* p = err; *p; ++p) message.push_back(static_cast<wchar_t>(*p));
        return message;
      }
    }
    if (io.crc != crc) return L"checksum mismatch: " + target;
    at += stored_size;
  }
  Handle marker(::CreateFileW((dir + L"\\" + kCompleteMarker).c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS,
                              FILE_ATTRIBUTE_NORMAL, nullptr));
  return marker.ok() ? L"" : L"cannot write marker";
}

// 删除其他版本留下的程序目录。仍在运行的旧版本会锁住自己的 flutter_windows.dll，所以先试删这个文件，
// 删不掉就说明还在用，跳过整个目录。
void CleanOtherVersions(const std::wstring& base, const std::wstring& keep) {
  WIN32_FIND_DATAW fd;
  HANDLE find = ::FindFirstFileW((base + L"\\*").c_str(), &fd);
  if (find == INVALID_HANDLE_VALUE) return;
  std::vector<std::wstring> stale;
  do {
    if (!(fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY)) continue;
    std::wstring name = fd.cFileName;
    if (name == L"." || name == L".." || name == keep) continue;
    // 其他进程正在解包的临时目录不能动。
    if (name.find(L".tmp") != std::wstring::npos) continue;
    stale.push_back(base + L"\\" + name);
  } while (::FindNextFileW(find, &fd));
  ::FindClose(find);
  for (const auto& dir : stale) {
    std::wstring engine = dir + L"\\flutter_windows.dll";
    if (Exists(engine) && !::DeleteFileW(engine.c_str())) continue;
    RemoveTree(dir);
  }
}

}  // namespace

PackedRuntime PrepareRuntime(const std::wstring& exe_path, const std::wstring& base_override) {
  PackedRuntime result;
  const std::wstring exe = exe_path.empty() ? ModulePath() : exe_path;
  if (exe.empty()) return result;
  Handle file(::CreateFileW(exe.c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_DELETE, nullptr, OPEN_EXISTING,
                            FILE_ATTRIBUTE_NORMAL | FILE_FLAG_SEQUENTIAL_SCAN, nullptr));
  if (!file.ok()) return result;
  LARGE_INTEGER file_size;
  if (!::GetFileSizeEx(file.h, &file_size) || file_size.QuadPart < static_cast<LONGLONG>(kTrailerSize)) return result;
  unsigned char trailer[kTrailerSize];
  if (!ReadAt(file.h, static_cast<uint64_t>(file_size.QuadPart) - kTrailerSize, trailer, static_cast<DWORD>(kTrailerSize))) return result;
  if (memcmp(trailer, kMagic, sizeof(kMagic)) != 0) return result;

  result.packed = true;
  const uint64_t offset = LoadU64(trailer + 8);
  const uint64_t size = LoadU64(trailer + 16);
  const uint64_t limit = static_cast<uint64_t>(file_size.QuadPart) - kTrailerSize;
  std::wstring hash;
  for (int i = 0; i < 16; ++i) {
    char c = static_cast<char>(trailer[24 + i]);
    if (!((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f'))) {
      result.error = L"bad package version";
      return result;
    }
    hash.push_back(static_cast<wchar_t>(c));
  }
  if (offset > limit || size > limit - offset) {
    result.error = L"bad package layout";
    return result;
  }

  std::wstring base = base_override;
  if (base.empty()) {
    // 优先与绿色版数据放在一起（<程序目录>\Cache）；程序目录不可写（如装在 Program Files）时退回本机应用数据目录。
    base = DirName(exe) + L"\\Cache\\Runtime";
    if (!Writable(base)) {
      wchar_t local[MAX_PATH];
      DWORD n = ::GetEnvironmentVariableW(L"LOCALAPPDATA", local, MAX_PATH);
      if (n == 0 || n >= MAX_PATH) {
        result.error = L"no writable folder to unpack the program";
        return result;
      }
      base = std::wstring(local) + L"\\Muselo\\Runtime";
    }
  }
  if (!MakeDirs(base)) {
    result.error = L"cannot create " + base;
    return result;
  }

  const std::wstring dir = base + L"\\" + hash;
  result.dir = dir;
  if (Exists(dir + L"\\" + kCompleteMarker)) return result;
  // 没有完成标记说明上次解到一半（如进程被杀），清掉重来。
  if (IsDir(dir)) RemoveTree(dir);
  // 先解到临时目录、写好完成标记后再整体改名，避免别的进程看到不完整的目录。

  const std::wstring tmp = dir + L".tmp" + std::to_wstring(::GetCurrentProcessId());
  RemoveTree(tmp);
  if (!MakeDirs(tmp)) {
    result.error = L"cannot create " + tmp;
    return result;
  }
  std::wstring err = ExtractTo(file.h, offset, size, tmp);
  if (!err.empty()) {
    RemoveTree(tmp);
    result.error = err;
    return result;
  }
  if (!::MoveFileExW(tmp.c_str(), dir.c_str(), 0)) {
    // 同时启动的另一个进程已抢先解好，直接用它的结果。
    RemoveTree(tmp);
    if (!Exists(dir + L"\\" + kCompleteMarker)) {
      result.error = L"cannot move " + tmp;
      return result;
    }
  }
  CleanOtherVersions(base, hash);
  return result;
}

void UseRuntimeDllDirectory(const std::wstring& dir) {
  ::SetDllDirectoryW(dir.c_str());
  // 照顾使用 LoadLibraryEx(LOAD_LIBRARY_SEARCH_USER_DIRS) 的加载方；旧系统可能没有 AddDllDirectory，动态获取。
  using AddDllDirectoryFn = void*(WINAPI*)(PCWSTR);
  if (auto add = reinterpret_cast<AddDllDirectoryFn>(
          reinterpret_cast<void*>(::GetProcAddress(::GetModuleHandleW(L"kernel32.dll"), "AddDllDirectory")))) {
    add(dir.c_str());
  }
  // 同时加进 PATH：覆盖不经过 SetDllDirectory 的加载方式，子进程也能找到。
  std::vector<wchar_t> path(32768);
  DWORD n = ::GetEnvironmentVariableW(L"PATH", path.data(), static_cast<DWORD>(path.size()));
  std::wstring value = dir;
  if (n > 0 && n < path.size()) value += L";" + std::wstring(path.data(), n);
  ::SetEnvironmentVariableW(L"PATH", value.c_str());
  // Dart 端据此定位 data\flutter_assets 下的文件（托盘图标这类按 exe 目录拼路径的插件需要）。
  ::SetEnvironmentVariableW(L"MUSELO_RUNTIME_DIR", dir.c_str());
}

namespace {

// 32 位 FNV-1a，按 UTF-16 码元计算，必须与 mpv_audio_kit（lib/src/internals/uri_resolver_io.dart 的 _fnv1a）一致。
std::wstring Fnv1aHex(const std::wstring& text) {
  uint32_t hash = 0x811c9dc5u;
  for (wchar_t unit : text) hash = (hash ^ static_cast<uint32_t>(unit)) * 0x01000193u;
  wchar_t buf[9];
  swprintf(buf, 9, L"%08x", hash);
  return buf;
}

std::wstring EnvVar(const wchar_t* name) {
  std::vector<wchar_t> buf(32768);
  DWORD n = ::GetEnvironmentVariableW(name, buf.data(), static_cast<DWORD>(buf.size()));
  return n > 0 && n < buf.size() ? std::wstring(buf.data(), n) : L"";
}

}  // namespace

void UsePortableTempDir() {
  const std::wstring exe = ModulePath();
  if (exe.empty()) return;
  const std::wstring root = DirName(exe);
  // 启用条件必须与 lib/utils/portable_storage.dart 一致：程序目录下的 UserData 可写。
  if (!Writable(root + L"\\UserData")) return;
  const std::wstring temp = root + L"\\Cache\\Temp";
  if (!Writable(temp)) return;

  // 旧版本在系统临时目录里留下的 mpv 资源副本（静音占位音频等），按插件的命名规则
  // （mpv_audio_kit_assets_ + FNV-1a("用户名 exe路径")）定位后删除。
  wchar_t old_temp[MAX_PATH + 1];
  DWORD n = ::GetTempPathW(MAX_PATH + 1, old_temp);
  if (n > 0 && n <= MAX_PATH) {
    std::wstring owner = EnvVar(L"USER");
    if (owner.empty()) owner = EnvVar(L"USERNAME");
    owner += L" " + exe;
    RemoveTree(std::wstring(old_temp) + L"mpv_audio_kit_assets_" + Fnv1aHex(owner));
  }

  // GetTempPath 先读 TMP 再读 TEMP，两个都设置；子进程也会继承。
  ::SetEnvironmentVariableW(L"TMP", temp.c_str());
  ::SetEnvironmentVariableW(L"TEMP", temp.c_str());
}
