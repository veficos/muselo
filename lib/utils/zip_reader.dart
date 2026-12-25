import 'dart:convert';
import 'dart:io' show ZLibDecoder;
import 'dart:typed_data';

/// zip 里的一个文件条目；[read] 时才解压。
class ZipEntry {
  final String name;
  final int size;
  final Uint8List _zip;
  final int _localOffset, _method, _compressedSize;
  ZipEntry._(this.name, this.size, this._zip, this._localOffset, this._method, this._compressedSize);

  bool get isFile => !name.endsWith('/');

  /// 解压内容；不支持的压缩方式或数据损坏时返回 null。
  Uint8List? read() {
    final b = ByteData.sublistView(_zip);
    if (_localOffset + 30 > _zip.length || b.getUint32(_localOffset, Endian.little) != 0x04034b50) return null;
    final start = _localOffset + 30 + b.getUint16(_localOffset + 26, Endian.little) + b.getUint16(_localOffset + 28, Endian.little);
    if (start + _compressedSize > _zip.length) return null;
    final data = Uint8List.sublistView(_zip, start, start + _compressedSize);
    try {
      return switch (_method) {
        0 => Uint8List.fromList(data),
        8 => Uint8List.fromList(ZLibDecoder(raw: true).convert(data)),
        _ => null,
      };
    } on FormatException {
      return null;
    }
  }
}

/// 只读取 zip 中央目录（不支持 zip64 与加密）：源仓库压缩包里只需要取少量小文本文件。
/// 不引入 archive 包（约 200 KB）。格式不对时抛 [FormatException]。
List<ZipEntry> readZipEntries(Uint8List zip) {
  final b = ByteData.sublistView(zip);
  var eocd = -1;
  for (var i = zip.length - 22; i >= 0 && i >= zip.length - 22 - 0xffff; i--) {
    if (b.getUint32(i, Endian.little) == 0x06054b50) {
      eocd = i;
      break;
    }
  }
  if (eocd < 0) throw const FormatException('zip: end of central directory not found');
  final count = b.getUint16(eocd + 10, Endian.little);
  var p = b.getUint32(eocd + 16, Endian.little);
  final out = <ZipEntry>[];
  for (var i = 0; i < count; i++) {
    if (p + 46 > zip.length || b.getUint32(p, Endian.little) != 0x02014b50) {
      throw const FormatException('zip: bad central directory');
    }
    final method = b.getUint16(p + 10, Endian.little);
    final compressed = b.getUint32(p + 20, Endian.little);
    final size = b.getUint32(p + 24, Endian.little);
    final nameLen = b.getUint16(p + 28, Endian.little);
    final extraLen = b.getUint16(p + 30, Endian.little);
    final commentLen = b.getUint16(p + 32, Endian.little);
    final local = b.getUint32(p + 42, Endian.little);
    if (p + 46 + nameLen > zip.length) throw const FormatException('zip: bad central directory');
    final name = utf8.decode(Uint8List.sublistView(zip, p + 46, p + 46 + nameLen), allowMalformed: true);
    out.add(ZipEntry._(name, size, zip, local, method, compressed));
    p += 46 + nameLen + extraLen + commentLen;
  }
  return out;
}
