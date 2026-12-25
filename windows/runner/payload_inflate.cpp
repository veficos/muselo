#include "payload_inflate.h"

#include <cstring>
#include <memory>
#include <vector>

// 解码方式与 zlib 的 contrib/puff 相同（规范哈夫曼码：按码长计数 + 符号表），另加一张 10 位速查表，
// 绝大多数符号一次查表即可解出，更长的码才逐位走慢路径。
namespace {

constexpr int kMaxBits = 15;
constexpr int kFastBits = 10;
constexpr size_t kWindow = 32768;
constexpr size_t kInputBuffer = 1 << 20;
constexpr size_t kOutputChunk = 1 << 20;

struct Huffman {
  uint16_t count[kMaxBits + 1];
  uint16_t symbol[320];
  // 每项为 (码长 << 9) | 符号；码长为 0 表示该前缀对应的码超过 10 位，需走慢路径。
  uint16_t fast[1 << kFastBits];
};

// 按各符号的码长建表。码长超额（over-subscribed）视为数据损坏；允许不完整的码，真解到不存在的码时再报错。
bool BuildHuffman(Huffman& h, const uint8_t* lengths, int n) {
  std::memset(h.count, 0, sizeof(h.count));
  std::memset(h.fast, 0, sizeof(h.fast));
  for (int i = 0; i < n; ++i) h.count[lengths[i]]++;
  h.count[0] = 0;
  int left = 1;
  for (int len = 1; len <= kMaxBits; ++len) {
    left = (left << 1) - h.count[len];
    if (left < 0) return false;
  }
  uint16_t offs[kMaxBits + 1];
  uint16_t next_code[kMaxBits + 1];
  offs[1] = 0;
  for (int len = 1; len < kMaxBits; ++len) offs[len + 1] = static_cast<uint16_t>(offs[len] + h.count[len]);
  unsigned code = 0;
  for (int len = 1; len <= kMaxBits; ++len) {
    code = (code + h.count[len - 1]) << 1;
    next_code[len] = static_cast<uint16_t>(code);
  }
  for (int sym = 0; sym < n; ++sym) {
    const int len = lengths[sym];
    if (len == 0) continue;
    h.symbol[offs[len]++] = static_cast<uint16_t>(sym);
    const unsigned c = next_code[len]++;
    if (len > kFastBits) continue;
    // 哈夫曼码在 DEFLATE 位流中按高位在前写入（而位流整体是低位在前），速查表按位流顺序索引，所以要把码位反转。
    unsigned rev = 0;
    for (int i = 0; i < len; ++i) rev |= ((c >> i) & 1u) << (len - 1 - i);
    const uint16_t entry = static_cast<uint16_t>((len << 9) | sym);
    for (unsigned i = rev; i < (1u << kFastBits); i += 1u << len) h.fast[i] = entry;
  }
  return true;
}

const uint16_t kLengthBase[29] = {3,  4,  5,  6,  7,  8,  9,  10, 11,  13,  15,  17,  19,  23, 27,
                                  31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258};
const uint8_t kLengthExtra[29] = {0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0};
const uint16_t kDistBase[30] = {1,   2,   3,   4,   5,   7,    9,    13,   17,   25,   33,   49,   65,    97,    129,
                                193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577};
const uint8_t kDistExtra[30] = {0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13};

class Inflater {
 public:
  Inflater(const InflateIo& io, uint64_t expected)
      : io_(io), expected_(expected), in_(kInputBuffer), out_(kWindow + kOutputChunk) {}

  // 逐块解码直到末块，然后校验输入恰好用完、输出长度正确，并冲刷剩余输出。
  const char* Run() {
    bool last = false;
    while (!last && !err_) {
      last = Bits(1) != 0;
      const unsigned type = Bits(2);
      if (err_) break;
      if (type == 0) {
        Stored();
      } else if (type == 1) {
        if (!fixed_built_) BuildFixed();
        Codes(fixed_len_, fixed_dist_);
      } else if (type == 2) {
        Dynamic();
      } else {
        err_ = "invalid block type";
      }
    }
    if (err_) return err_;
    // 末字节里只能剩下填充位；输入耗尽后补的零字节一旦被实际消费就说明数据截断。
    if (bitcnt_ < 8 * phantom_ || bitcnt_ - 8 * phantom_ >= 8) return "compressed data size mismatch";
    if (in_pos_ != in_len_) return "trailing compressed data";
    if (!in_eof_) {
      uint8_t extra;
      const size_t n = io_.read(io_.ctx, &extra, 1);
      if (n == SIZE_MAX) return "read failed";
      if (n != 0) return "trailing compressed data";
    }
    if (total_ != expected_) return "uncompressed size mismatch";
    if (!Flush()) return "write failed";
    return nullptr;
  }

 private:
  // 把位缓冲补到至少 57 位。输入读完后补零字节并记数（phantom_），结束时再检查这些零字节是否被用到。
  void Refill() {
    while (bitcnt_ <= 56) {
      if (in_pos_ == in_len_ && !in_eof_) {
        const size_t n = io_.read(io_.ctx, in_.data(), in_.size());
        if (n == SIZE_MAX && !err_) err_ = "read failed";
        if (n == 0 || n == SIZE_MAX) {
          in_eof_ = true;
        } else {
          in_len_ = n;
          in_pos_ = 0;
        }
      }
      if (in_pos_ < in_len_) {
        bitbuf_ |= static_cast<uint64_t>(in_[in_pos_++]) << bitcnt_;
      } else {
        // 数据被截断：补几个零字节足以解完当前符号，补超过 16 个就判定为损坏。
        if (++phantom_ > 16 && !err_) err_ = "truncated compressed data";
      }
      bitcnt_ += 8;
    }
  }

  unsigned Bits(unsigned n) {
    if (bitcnt_ < n) Refill();
    const unsigned v = static_cast<unsigned>(bitbuf_ & ((1ull << n) - 1));
    bitbuf_ >>= n;
    bitcnt_ -= n;
    return v;
  }

  int Decode(const Huffman& h) {
    if (bitcnt_ < kMaxBits) Refill();
    const uint16_t entry = h.fast[bitbuf_ & ((1u << kFastBits) - 1)];
    if (entry != 0) {
      const unsigned len = entry >> 9;
      bitbuf_ >>= len;
      bitcnt_ -= len;
      return entry & 511;
    }
    int code = 0, first = 0, index = 0;
    for (unsigned len = 1; len <= kMaxBits; ++len) {
      code |= static_cast<int>((bitbuf_ >> (len - 1)) & 1u);
      const int count = h.count[len];
      if (code - count < first) {
        bitbuf_ >>= len;
        bitcnt_ -= len;
        return h.symbol[index + (code - first)];
      }
      index += count;
      first = (first + count) << 1;
      code <<= 1;
    }
    err_ = "invalid huffman code";
    return -1;
  }

  // 把已解出的数据交给 write，缓冲区里只保留最后 32 KiB 作为回溯窗口。
  bool Compact() {
    if (!Flush()) return false;
    const size_t keep = out_pos_ < kWindow ? out_pos_ : kWindow;
    std::memmove(out_.data(), out_.data() + out_pos_ - keep, keep);
    out_pos_ = keep;
    flushed_ = keep;
    return true;
  }

  bool Flush() {
    if (out_pos_ > flushed_ && !io_.write(io_.ctx, out_.data() + flushed_, out_pos_ - flushed_)) return false;
    flushed_ = out_pos_;
    return true;
  }

  bool Room(uint64_t n) {
    if (n > expected_ - total_) {
      err_ = "uncompressed data larger than expected";
      return false;
    }
    return true;
  }

  void Put(uint8_t b) {
    if (out_pos_ == out_.size() && !Compact()) {
      err_ = "write failed";
      return;
    }
    out_[out_pos_++] = b;
    ++total_;
  }

  void Stored() {
    Bits(bitcnt_ & 7u);
    const unsigned len = Bits(16);
    const unsigned nlen = Bits(16);
    if (err_) return;
    if (len != (~nlen & 0xffffu)) {
      err_ = "invalid stored block";
      return;
    }
    if (!Room(len)) return;
    for (unsigned i = 0; i < len && !err_; ++i) Put(static_cast<uint8_t>(Bits(8)));
  }

  void Copy(size_t dist, size_t len) {
    while (len > 0) {
      if (out_pos_ == out_.size() && !Compact()) {
        err_ = "write failed";
        return;
      }
      size_t n = out_.size() - out_pos_;
      if (n > len) n = len;
      uint8_t* dst = out_.data() + out_pos_;
      const uint8_t* src = dst - dist;
      // 距离可能小于长度（重复刚写出的内容，区间重叠），不能用 memcpy，只能逐字节复制。
      for (size_t i = 0; i < n; ++i) dst[i] = src[i];
      out_pos_ += n;
      total_ += n;
      len -= n;
    }
  }

  void Codes(const Huffman& lencode, const Huffman& distcode) {
    while (!err_) {
      const int sym = Decode(lencode);
      if (sym < 0) return;
      if (sym < 256) {
        if (!Room(1)) return;
        Put(static_cast<uint8_t>(sym));
        continue;
      }
      if (sym == 256) return;
      const int li = sym - 257;
      if (li >= 29) {
        err_ = "invalid length symbol";
        return;
      }
      const size_t len = kLengthBase[li] + Bits(kLengthExtra[li]);
      const int ds = Decode(distcode);
      if (ds < 0) return;
      if (ds >= 30) {
        err_ = "invalid distance symbol";
        return;
      }
      const size_t dist = kDistBase[ds] + Bits(kDistExtra[ds]);
      if (err_) return;
      if (dist > total_) {
        err_ = "distance too far back";
        return;
      }
      if (!Room(len)) return;
      Copy(dist, len);
    }
  }

  void Dynamic() {
    static const uint8_t kOrder[19] = {16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15};
    const unsigned nlen = Bits(5) + 257;
    const unsigned ndist = Bits(5) + 1;
    const unsigned ncode = Bits(4) + 4;
    if (nlen > 286 || ndist > 30) {
      err_ = "invalid dynamic block header";
      return;
    }
    uint8_t lengths[320] = {};
    for (unsigned i = 0; i < ncode; ++i) lengths[kOrder[i]] = static_cast<uint8_t>(Bits(3));
    if (err_) return;
    if (!BuildHuffman(lencode_, lengths, 19)) {
      err_ = "invalid code length code";
      return;
    }
    unsigned index = 0;
    while (index < nlen + ndist) {
      const int sym = Decode(lencode_);
      if (sym < 0 || err_) return;
      if (sym < 16) {
        lengths[index++] = static_cast<uint8_t>(sym);
        continue;
      }
      uint8_t value = 0;
      unsigned repeat;
      if (sym == 16) {
        if (index == 0) {
          err_ = "repeat with no previous length";
          return;
        }
        value = lengths[index - 1];
        repeat = 3 + Bits(2);
      } else if (sym == 17) {
        repeat = 3 + Bits(3);
      } else {
        repeat = 11 + Bits(7);
      }
      if (index + repeat > nlen + ndist) {
        err_ = "too many code lengths";
        return;
      }
      while (repeat--) lengths[index++] = value;
    }
    if (lengths[256] == 0) {
      err_ = "missing end-of-block code";
      return;
    }
    if (!BuildHuffman(lencode_, lengths, static_cast<int>(nlen)) ||
        !BuildHuffman(distcode_, lengths + nlen, static_cast<int>(ndist))) {
      err_ = "invalid literal/length or distance code";
      return;
    }
    Codes(lencode_, distcode_);
  }

  void BuildFixed() {
    uint8_t lengths[288];
    int i = 0;
    for (; i < 144; ++i) lengths[i] = 8;
    for (; i < 256; ++i) lengths[i] = 9;
    for (; i < 280; ++i) lengths[i] = 7;
    for (; i < 288; ++i) lengths[i] = 8;
    BuildHuffman(fixed_len_, lengths, 288);
    for (i = 0; i < 30; ++i) lengths[i] = 5;
    BuildHuffman(fixed_dist_, lengths, 30);
    fixed_built_ = true;
  }

  const InflateIo& io_;
  const uint64_t expected_;
  const char* err_ = nullptr;

  std::vector<uint8_t> in_;
  size_t in_pos_ = 0;
  size_t in_len_ = 0;
  bool in_eof_ = false;
  uint64_t bitbuf_ = 0;
  unsigned bitcnt_ = 0;
  unsigned phantom_ = 0;

  std::vector<uint8_t> out_;
  size_t out_pos_ = 0;
  size_t flushed_ = 0;
  uint64_t total_ = 0;

  bool fixed_built_ = false;
  Huffman fixed_len_;
  Huffman fixed_dist_;
  Huffman lencode_;
  Huffman distcode_;
};

struct CrcTable {
  uint32_t t[8][256];
  CrcTable() {
    for (uint32_t i = 0; i < 256; ++i) {
      uint32_t c = i;
      for (int k = 0; k < 8; ++k) c = (c & 1u) ? 0xedb88320u ^ (c >> 1) : c >> 1;
      t[0][i] = c;
    }
    for (uint32_t i = 0; i < 256; ++i) {
      for (int s = 1; s < 8; ++s) t[s][i] = (t[s - 1][i] >> 8) ^ t[0][t[s - 1][i] & 0xffu];
    }
  }
};

}  // namespace

const char* InflateRaw(const InflateIo& io, uint64_t expected_size) {
  // Inflater 内含 4 张哈夫曼表等状态，放到堆上而不是调用方的栈上。
  auto inflater = std::make_unique<Inflater>(io, expected_size);
  return inflater->Run();
}

uint32_t Crc32(uint32_t crc, const uint8_t* data, size_t size) {
  static const CrcTable table;
  const auto& t = table.t;
  crc = ~crc;
  // slicing-by-8：用 8 张表每次处理 8 字节，剩余不足 8 字节的部分逐字节处理。
  while (size >= 8) {
    const uint32_t lo = crc ^ (static_cast<uint32_t>(data[0]) | (static_cast<uint32_t>(data[1]) << 8) |
                               (static_cast<uint32_t>(data[2]) << 16) | (static_cast<uint32_t>(data[3]) << 24));
    const uint32_t hi = static_cast<uint32_t>(data[4]) | (static_cast<uint32_t>(data[5]) << 8) |
                        (static_cast<uint32_t>(data[6]) << 16) | (static_cast<uint32_t>(data[7]) << 24);
    crc = t[7][lo & 0xffu] ^ t[6][(lo >> 8) & 0xffu] ^ t[5][(lo >> 16) & 0xffu] ^ t[4][lo >> 24] ^
          t[3][hi & 0xffu] ^ t[2][(hi >> 8) & 0xffu] ^ t[1][(hi >> 16) & 0xffu] ^ t[0][hi >> 24];
    data += 8;
    size -= 8;
  }
  while (size--) crc = t[0][(crc ^ *data++) & 0xffu] ^ (crc >> 8);
  return ~crc;
}
