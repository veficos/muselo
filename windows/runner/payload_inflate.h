#ifndef RUNNER_PAYLOAD_INFLATE_H_
#define RUNNER_PAYLOAD_INFLATE_H_

#include <cstddef>
#include <cstdint>

// 单文件版附带数据的解压：原始 DEFLATE（RFC 1951，无 zlib/gzip 头，即 Python 的
// zlib.compressobj(wbits=-15)）的流式解码器，只依赖 C++ 标准库，便于在 Linux 上单独测试。
//
// 输入按需从 [read] 拉取（每次最多 [cap] 字节，返回 0 表示没有更多数据，返回 SIZE_MAX 表示读取失败），
// 输出按块交给 [write]（返回 false 中止）。内存占用固定（约 1 MiB 输入缓冲 + 1 MiB 输出缓冲 + 32 KiB 窗口），
// 与数据大小无关。
//
// 成功的条件：解出恰好 [expected_size] 字节、遇到最后一个块，且输入恰好用完（最后一个字节里的填充位除外）。
struct InflateIo {
  void* ctx = nullptr;
  size_t (*read)(void* ctx, uint8_t* buf, size_t cap) = nullptr;
  bool (*write)(void* ctx, const uint8_t* data, size_t size) = nullptr;
};

// 返回 nullptr 表示成功，否则为英文错误描述（静态字符串）。
const char* InflateRaw(const InflateIo& io, uint64_t expected_size);

// 标准 CRC-32（与 zlib.crc32 相同）；[crc] 传入上一段的结果，首段传 0。
uint32_t Crc32(uint32_t crc, const uint8_t* data, size_t size);

#endif  // RUNNER_PAYLOAD_INFLATE_H_
