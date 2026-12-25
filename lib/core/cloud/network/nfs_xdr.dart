import 'dart:convert';
import 'dart:typed_data';

/// XDR（RFC 4506）数据不完整或格式不符。
class XdrException implements Exception {
  final String message;
  const XdrException(this.message);
  @override
  String toString() => 'XDR: $message';
}

/// XDR 编码器：所有数据项按 4 字节对齐，大端序。
class XdrWriter {
  final BytesBuilder _out = BytesBuilder(copy: false);
  final ByteData _word = ByteData(8);

  int get length => _out.length;

  void uint32(int v) {
    _word.setUint32(0, v & 0xffffffff);
    _out.add(Uint8List.fromList(_word.buffer.asUint8List(0, 4)));
  }

  void int32(int v) => uint32(v);

  /// 64 位 hyper，拆成高低两个 32 位字写出，以免依赖 [ByteData.setUint64]（并非所有平台都支持）。
  void uint64(int v) {
    uint32((v >> 32) & 0xffffffff);
    uint32(v & 0xffffffff);
  }

  void boolean(bool v) => uint32(v ? 1 : 0);

  /// 定长 opaque：写入字节并补零到 4 字节边界。
  void fixedOpaque(List<int> bytes) {
    _out.add(Uint8List.fromList(bytes));
    final pad = (4 - bytes.length % 4) % 4;
    if (pad > 0) _out.add(Uint8List(pad));
  }

  /// 变长 opaque：长度字 + 数据 + 补零。
  void opaque(List<int> bytes) {
    uint32(bytes.length);
    fixedOpaque(bytes);
  }

  /// XDR string：UTF-8 编码后按变长 opaque 写出。
  void string(String s) => opaque(utf8.encode(s));

  /// 直接追加已编码好的 XDR 片段；调用方需保证其长度是 4 的倍数。
  void raw(List<int> bytes) => _out.add(Uint8List.fromList(bytes));

  Uint8List takeBytes() => _out.takeBytes();
}

/// XDR 解码器，从 [offset] 开始顺序读取；越界读取抛 [XdrException]。
class XdrReader {
  final Uint8List _buf;
  final ByteData _data;
  int _pos;

  XdrReader(Uint8List buf, [int offset = 0])
      : _buf = buf,
        _data = ByteData.sublistView(buf),
        _pos = offset;

  int get offset => _pos;
  int get remaining => _buf.length - _pos;

  void _need(int n) {
    if (n < 0 || _pos + n > _buf.length) throw const XdrException('truncated data');
  }

  int uint32() {
    _need(4);
    final v = _data.getUint32(_pos);
    _pos += 4;
    return v;
  }

  int int32() {
    _need(4);
    final v = _data.getInt32(_pos);
    _pos += 4;
    return v;
  }

  int uint64() {
    final hi = uint32();
    final lo = uint32();
    return (hi << 32) | lo;
  }

  bool boolean() {
    final v = uint32();
    if (v > 1) throw XdrException('bad bool $v');
    return v == 1;
  }

  /// 定长 opaque，同时跳过补齐字节。返回的是原缓冲区的视图，不复制数据。
  Uint8List fixedOpaque(int n) {
    final padded = n + (4 - n % 4) % 4;
    _need(padded);
    final v = Uint8List.sublistView(_buf, _pos, _pos + n);
    _pos += padded;
    return v;
  }

  /// 变长 opaque；[max] 为协议规定的长度上限，超出视为格式错误。
  Uint8List opaque([int? max]) {
    final n = uint32();
    if (max != null && n > max) throw XdrException('opaque too long ($n > $max)');
    return fixedOpaque(n);
  }

  String string([int? max]) => utf8.decode(opaque(max), allowMalformed: true);

  void skip(int n) {
    _need(n);
    _pos += n;
  }
}
