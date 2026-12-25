import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'gbk.dart';

/// 纯 Dart 读取的音频标签：供没有原生元数据通道的平台（iOS）获取本地歌曲的
/// 标题、歌手、专辑、时长、码率、内嵌封面与歌词。
/// 支持 ID3v1 / ID3v2（MP3、WAV）、FLAC、MP4/M4A、OGG Vorbis / Opus 与 WAV；
/// 无法识别的格式得到空标签，由调用方用文件名兜底。多值字段（多位歌手）以「、」连接。
class AudioTags {
  String title = '';
  String artist = '';
  String album = '';
  String lyrics = '';

  /// 时长，单位秒。
  double duration = 0;

  /// 码率，单位 kbps。
  int bitrate = 0;

  /// 编码格式描述，如 'FLAC'、'MPEG-1 Layer 3'、'ALAC'。
  String type = '';
  Uint8List? picture;
  String pictureMime = '';
}

// 单个标签块 / 盒子读入内存的上限，防止损坏的长度字段导致超大分配。
const _maxBlock = 32 * 1024 * 1024;

/// 读取 [path] 的标签，按文件头魔数识别格式。
/// 文件不可读时抛 [FileSystemException]；标签损坏只会得到部分结果。
/// 没有标题和歌手时再尝试 ID3v1；没有码率时按文件大小 / 时长估算。
Future<AudioTags> readAudioTags(String path) async {
  final file = await File(path).open();
  try {
    final length = await file.length();
    final tags = AudioTags();
    try {
      final head = await _readAt(file, 0, 12);
      if (_ascii(head, 0, 4) == 'fLaC') {
        await _readFlac(file, 4, tags);
      } else if (_ascii(head, 0, 3) == 'ID3') {
        final end = await _readId3v2(file, 0, tags);
        final next = await _readAt(file, end, 4);
        if (_ascii(next, 0, 4) == 'fLaC') {
          await _readFlac(file, end + 4, tags);
        } else {
          await _readMpeg(file, end, length, tags);
        }
      } else if (_ascii(head, 4, 4) == 'ftyp') {
        await _readMp4(file, length, tags);
      } else if (_ascii(head, 0, 4) == 'OggS') {
        await _readOgg(file, length, tags);
      } else if (_ascii(head, 0, 4) == 'RIFF' && _ascii(head, 8, 4) == 'WAVE') {
        await _readWav(file, length, tags);
      } else if (head.length >= 2 && head[0] == 0xFF && head[1] & 0xE0 == 0xE0) {
        await _readMpeg(file, 0, length, tags);
      }
    } on FileSystemException {
      rethrow;
    } catch (_) {
      // 标签损坏：保留已解析出的部分。
    }
    if (tags.title.isEmpty && tags.artist.isEmpty && length > 128) {
      await _readId3v1(file, length, tags);
    }
    if (tags.bitrate == 0 && tags.duration > 0) {
      tags.bitrate = (length * 8 / tags.duration / 1000).round();
    }
    return tags;
  } finally {
    await file.close();
  }
}

Future<Uint8List> _readAt(RandomAccessFile file, int offset, int size) async {
  if (size <= 0) return Uint8List(0);
  await file.setPosition(offset);
  return file.read(size);
}

String _ascii(List<int> b, int offset, int len) =>
    b.length < offset + len ? '' : String.fromCharCodes(b.sublist(offset, offset + len));

int _be(List<int> b, int o, int n) {
  var v = 0;
  for (var i = 0; i < n; i++) {
    v = v * 256 + b[o + i];
  }
  return v;
}

int _le(List<int> b, int o, int n) {
  var v = 0;
  for (var i = n - 1; i >= 0; i--) {
    v = v * 256 + b[o + i];
  }
  return v;
}

int _syncsafe(List<int> b, int o) => (b[o] & 0x7f) << 21 | (b[o + 1] & 0x7f) << 14 | (b[o + 2] & 0x7f) << 7 | (b[o + 3] & 0x7f);

String _clean(String s) => s.replaceAll('﻿', '').replaceAll(RegExp(r'\u0000+$'), '').trim();

/// 解码没有编码声明的文本字节：识别 BOM 后，先按严格 UTF-8，再按 GBK（中文 MP3 的 Latin-1 帧与歌词文件常见），
/// 最后退回 Latin-1。
String decodeUnknownText(List<int> bytes) {
  var b = bytes;
  if (b.length >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF) b = b.sublist(3);
  if (b.length >= 2 && (b[0] == 0xFF && b[1] == 0xFE || b[0] == 0xFE && b[1] == 0xFF)) return _utf16(b, null);
  try {
    return utf8.decode(b);
  } on FormatException {
    if (b.any((c) => c >= 0x80)) {
      try {
        return gbkDecode(b);
      } catch (_) {}
    }
    return latin1.decode(b);
  }
}

String _utf16(List<int> b, bool? bigEndian) {
  var start = 0;
  var be = bigEndian ?? true;
  if (b.length >= 2 && b[0] == 0xFF && b[1] == 0xFE) {
    be = false;
    start = 2;
  } else if (b.length >= 2 && b[0] == 0xFE && b[1] == 0xFF) {
    be = true;
    start = 2;
  }
  final units = <int>[];
  for (var i = start; i + 1 < b.length; i += 2) {
    units.add(be ? b[i] << 8 | b[i + 1] : b[i + 1] << 8 | b[i]);
  }
  return String.fromCharCodes(units);
}

String _id3Text(int encoding, List<int> b) => switch (encoding) {
  1 => _utf16(b, null),
  2 => _utf16(b, true),
  3 => utf8.decode(b, allowMalformed: true),
  _ => decodeUnknownText(b),
};

// 返回 ID3 文本编码 [encoding] 下第一个终止符之后的位置；UTF-16 的终止符是两个 0 字节。
int _skipTerminated(List<int> b, int start, int encoding) {
  if (encoding == 1 || encoding == 2) {
    for (var i = start; i + 1 < b.length; i += 2) {
      if (b[i] == 0 && b[i + 1] == 0) return i + 2;
    }
  } else {
    for (var i = start; i < b.length; i++) {
      if (b[i] == 0) return i + 1;
    }
  }
  return b.length;
}

Uint8List _unsync(List<int> b) {
  final out = BytesBuilder(copy: false);
  for (var i = 0; i < b.length; i++) {
    out.addByte(b[i]);
    if (b[i] == 0xFF && i + 1 < b.length && b[i + 1] == 0) i++;
  }
  return out.toBytes();
}

String _joinValues(String text) =>
    text.split('\u0000').map(_clean).where((s) => s.isNotEmpty).join('、');

// 解析 [offset] 处的 ID3v2 标签，返回标签结束位置（含可选的 10 字节 footer）。
Future<int> _readId3v2(RandomAccessFile file, int offset, AudioTags tags) async {
  final header = await _readAt(file, offset, 10);
  if (header.length < 10) return offset;
  final major = header[3];
  final flags = header[5];
  final size = _syncsafe(header, 6);
  final end = offset + 10 + size + (flags & 0x10 != 0 ? 10 : 0);
  if (size <= 0 || size > _maxBlock) return end;
  parseId3v2Body(await _readAt(file, offset + 10, size), major, flags, tags);
  return end;
}

/// 解析 ID3v2 标签体（不含 10 字节头）写入 [tags]；[major] 为版本号（2/3/4），[flags] 为头部标志位。
/// 已有值的字段不覆盖；封面优先保留类型 3（封面正面）的图片。
void parseId3v2Body(Uint8List data, int major, int flags, AudioTags tags) {
  var body = data;
  if (major < 4 && flags & 0x80 != 0) body = _unsync(body);
  var pos = 0;
  if (flags & 0x40 != 0 && body.length >= 4) {
    pos = major >= 4 ? _syncsafe(body, 0) : _be(body, 0, 4) + 4;
  }
  final idLen = major == 2 ? 3 : 4;
  final headLen = major == 2 ? 6 : 10;
  var picType = -1;
  while (pos + headLen <= body.length) {
    final id = _ascii(body, pos, idLen);
    if (!RegExp(r'^[A-Z0-9]+$').hasMatch(id)) break;
    final frameSize = major == 2
        ? _be(body, pos + 3, 3)
        : major >= 4
            ? _syncsafe(body, pos + 4)
            : _be(body, pos + 4, 4);
    final frameFlags = major == 2 ? 0 : body[pos + 9];
    pos += headLen;
    if (frameSize <= 0 || pos + frameSize > body.length) break;
    List<int> f = body.sublist(pos, pos + frameSize);
    pos += frameSize;
    if (major >= 4) {
      if (frameFlags & 0x0C != 0) continue; // 压缩或加密的帧无法解析，跳过。
      if (frameFlags & 0x01 != 0 && f.length >= 4) f = f.sublist(4);
      if (frameFlags & 0x02 != 0) f = _unsync(f);
    } else if (major == 3 && frameFlags & 0xC0 != 0) {
      continue;
    }
    if (f.isEmpty) continue;
    final enc = f[0];
    switch (id) {
      case 'TIT2' || 'TT2':
        if (tags.title.isEmpty) tags.title = _joinValues(_id3Text(enc, f.sublist(1)));
      case 'TPE1' || 'TP1':
        if (tags.artist.isEmpty) tags.artist = _joinValues(_id3Text(enc, f.sublist(1)));
      case 'TALB' || 'TAL':
        if (tags.album.isEmpty) tags.album = _joinValues(_id3Text(enc, f.sublist(1)));
      case 'TLEN' || 'TLE':
        final ms = int.tryParse(_clean(_id3Text(enc, f.sublist(1))));
        if (ms != null && ms > 0 && tags.duration == 0) tags.duration = ms / 1000;
      case 'USLT' || 'ULT':
        if (tags.lyrics.isEmpty && f.length > 4) {
          final textStart = _skipTerminated(f, 4, enc);
          tags.lyrics = _clean(_id3Text(enc, f.sublist(textStart)));
        }
      case 'TXXX' || 'TXX':
        final descEnd = _skipTerminated(f, 1, enc);
        final desc = _clean(_id3Text(enc, f.sublist(1, descEnd))).toUpperCase();
        if (tags.lyrics.isEmpty && (desc == 'LYRICS' || desc == 'UNSYNCEDLYRICS')) {
          tags.lyrics = _clean(_id3Text(enc, f.sublist(descEnd)));
        }
      case 'APIC' || 'PIC':
        String mime;
        int p;
        if (id == 'PIC') {
          final format = _ascii(f, 1, 3).toLowerCase();
          mime = format == 'png' ? 'image/png' : 'image/jpeg';
          p = 4;
        } else {
          final mimeEnd = _skipTerminated(f, 1, 0);
          mime = latin1.decode(f.sublist(1, mimeEnd - 1 < 1 ? 1 : mimeEnd - 1));
          p = mimeEnd;
        }
        if (p >= f.length) continue;
        final type = f[p];
        final dataStart = _skipTerminated(f, p + 1, enc);
        if (dataStart >= f.length) continue;
        if (tags.picture == null || (type == 3 && picType != 3)) {
          tags.picture = Uint8List.fromList(f.sublist(dataStart));
          tags.pictureMime = mime;
          picType = type;
        }
    }
  }
}

Future<void> _readId3v1(RandomAccessFile file, int length, AudioTags tags) async {
  final b = await _readAt(file, length - 128, 128);
  if (_ascii(b, 0, 3) != 'TAG') return;
  String field(int o, int n) {
    var end = o;
    while (end < o + n && b[end] != 0) {
      end++;
    }
    return _clean(decodeUnknownText(b.sublist(o, end)));
  }

  tags.title = field(3, 30);
  tags.artist = field(33, 30);
  if (tags.album.isEmpty) tags.album = field(63, 30);
}

const _mpegBitrates = [
  // 每行依次为 V1 L1、V1 L2、V1 L3、V2 L1、V2 L2/L3，单位 kbps。
  [0, 32, 64, 96, 128, 160, 192, 224, 256, 288, 320, 352, 384, 416, 448],
  [0, 32, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 384],
  [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320],
  [0, 32, 48, 56, 64, 80, 96, 112, 128, 144, 160, 176, 192, 224, 256],
  [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160],
];

// 在前 64KB 内找第一个有效帧头，并要求下一帧也对得上，避免把数据里的随机 0xFFE 误认成帧同步。
Future<void> _readMpeg(RandomAccessFile file, int start, int length, AudioTags tags) async {
  tags.type = 'MPEG';
  final buf = await _readAt(file, start, 64 * 1024);
  for (var i = 0; i + 4 <= buf.length; i++) {
    if (buf[i] != 0xFF || buf[i + 1] & 0xE0 != 0xE0) continue;
    final info = parseMpegFrame(buf, i, length - start - i);
    if (info == null) continue;
    final next = i + info.$4;
    if (next + 1 < buf.length && (buf[next] != 0xFF || buf[next + 1] & 0xE0 != 0xE0)) continue;
    tags.type = info.$1;
    if (tags.duration == 0) tags.duration = info.$2;
    tags.bitrate = info.$3;
    return;
  }
}

/// 解析 [o] 处的 MPEG 音频帧头，返回 (类型, 时长秒, 码率 kbps, 帧长字节)；不是合法帧头时返回 null。
/// 有 Xing/Info 或 VBRI 头时按其帧数计算 VBR 时长，否则用 [audioBytes]（该帧到文件末尾的字节数）按 CBR 估算。
(String, double, int, int)? parseMpegFrame(List<int> b, int o, int audioBytes) {
  final h = _be(b, o, 4);
  final versionBits = h >> 19 & 3;
  final layerBits = h >> 17 & 3;
  final bitrateIdx = h >> 12 & 0xF;
  final rateIdx = h >> 10 & 3;
  if (versionBits == 1 || layerBits == 0 || bitrateIdx == 0 || bitrateIdx == 15 || rateIdx == 3) return null;
  final v1 = versionBits == 3;
  final layer = 4 - layerBits;
  final sampleRate = [44100, 48000, 32000][rateIdx] ~/ (v1 ? 1 : versionBits == 2 ? 2 : 4);
  final table = v1 ? layer - 1 : (layer == 1 ? 3 : 4);
  final bitrate = _mpegBitrates[table][bitrateIdx];
  final samples = layer == 1 ? 384 : (layer == 3 && !v1 ? 576 : 1152);
  final mono = (h >> 6 & 3) == 3;
  final type = 'MPEG-${v1 ? 1 : versionBits == 2 ? 2 : 2.5} Layer $layer';
  final padding = h >> 9 & 1;
  final frameLen = layer == 1
      ? (12 * bitrate * 1000 ~/ sampleRate + padding) * 4
      : (samples ~/ 8) * bitrate * 1000 ~/ sampleRate + padding;
  // Xing/Info 头位于帧头之后的 side info 之后，偏移取决于版本和声道。
  final xing = o + 4 + (v1 ? (mono ? 17 : 32) : (mono ? 9 : 17));
  final tag = _ascii(b, xing, 4);
  if ((tag == 'Xing' || tag == 'Info') && b.length >= xing + 12) {
    final flags = _be(b, xing + 4, 4);
    if (flags & 1 != 0) {
      final frames = _be(b, xing + 8, 4);
      final duration = frames * samples / sampleRate;
      final bytes = flags & 2 != 0 && b.length >= xing + 16 ? _be(b, xing + 12, 4) : audioBytes;
      return (type, duration, duration > 0 ? (bytes * 8 / duration / 1000).round() : bitrate, frameLen);
    }
  }
  if (_ascii(b, o + 36, 4) == 'VBRI' && b.length >= o + 36 + 18) {
    final bytes = _be(b, o + 36 + 10, 4);
    final frames = _be(b, o + 36 + 14, 4);
    final duration = frames * samples / sampleRate;
    return (type, duration, duration > 0 ? (bytes * 8 / duration / 1000).round() : bitrate, frameLen);
  }
  return (type, audioBytes * 8 / (bitrate * 1000), bitrate, frameLen);
}

Future<void> _readFlac(RandomAccessFile file, int offset, AudioTags tags) async {
  tags.type = 'FLAC';
  var pos = offset;
  for (var guard = 0; guard < 128; guard++) {
    final h = await _readAt(file, pos, 4);
    if (h.length < 4) return;
    final last = h[0] & 0x80 != 0;
    final type = h[0] & 0x7F;
    final size = _be(h, 1, 3);
    pos += 4;
    if (type == 0 || type == 4 || type == 6) {
      if (size > _maxBlock) return;
      final data = await _readAt(file, pos, size);
      if (type == 0 && data.length >= 18) {
        final sampleRate = _be(data, 10, 3) >> 4;
        final totalSamples = (data[13] & 0x0F) * 0x100000000 + _be(data, 14, 4);
        if (sampleRate > 0) tags.duration = totalSamples / sampleRate;
      } else if (type == 4) {
        parseVorbisComment(data, 0, tags);
      } else if (type == 6 && tags.picture == null) {
        _parseFlacPicture(data, tags);
      }
    }
    pos += size;
    if (last) return;
  }
}

void _parseFlacPicture(List<int> d, AudioTags tags) {
  if (d.length < 32) return;
  var p = 4;
  final mimeLen = _be(d, p, 4);
  p += 4;
  if (p + mimeLen > d.length) return;
  final mime = latin1.decode(d.sublist(p, p + mimeLen));
  p += mimeLen;
  final descLen = _be(d, p, 4);
  p += 4 + descLen + 16;
  if (p + 4 > d.length) return;
  final len = _be(d, p, 4);
  p += 4;
  if (p + len > d.length) return;
  tags.picture = Uint8List.fromList(d.sublist(p, p + len));
  tags.pictureMime = mime;
}

/// 解析从 [offset] 开始的 Vorbis Comment（FLAC 与 OGG 共用，长度字段为小端）写入 [tags]。
/// 多个 ARTIST 以「、」合并；METADATA_BLOCK_PICTURE 按 FLAC 图片块解析。
void parseVorbisComment(List<int> d, int offset, AudioTags tags) {
  var p = offset;
  if (p + 8 > d.length) return;
  p += 4 + _le(d, p, 4);
  if (p + 4 > d.length) return;
  final count = _le(d, p, 4);
  p += 4;
  final artists = <String>[];
  for (var i = 0; i < count && p + 4 <= d.length; i++) {
    final len = _le(d, p, 4);
    p += 4;
    if (p + len > d.length) break;
    final s = utf8.decode(d.sublist(p, p + len), allowMalformed: true);
    p += len;
    final eq = s.indexOf('=');
    if (eq <= 0) continue;
    final key = s.substring(0, eq).toUpperCase();
    final value = _clean(s.substring(eq + 1));
    switch (key) {
      case 'TITLE':
        if (tags.title.isEmpty) tags.title = value;
      case 'ARTIST':
        if (value.isNotEmpty) artists.add(value);
      case 'ALBUM':
        if (tags.album.isEmpty) tags.album = value;
      case 'LYRICS' || 'UNSYNCEDLYRICS':
        if (tags.lyrics.isEmpty) tags.lyrics = value;
      case 'METADATA_BLOCK_PICTURE':
        if (tags.picture == null) {
          try {
            _parseFlacPicture(base64.decode(s.substring(eq + 1).trim()), tags);
          } on FormatException {
            // 封面数据损坏，忽略。
          }
        }
    }
  }
  if (artists.isNotEmpty && tags.artist.isEmpty) tags.artist = artists.join('、');
}

Future<void> _readOgg(RandomAccessFile file, int length, AudioTags tags) async {
  // 按分段表拼接各页数据，取前两个包：标识头与注释头。长度 <255 的分段表示包结束。
  // 时长取文件末尾最后一页的 granule position。
  var pos = 0;
  final packets = <Uint8List>[];
  final current = BytesBuilder(copy: false);
  var total = 0;
  while (packets.length < 2 && pos < length && total < _maxBlock) {
    final header = await _readAt(file, pos, 27);
    if (_ascii(header, 0, 4) != 'OggS' || header.length < 27) break;
    final segCount = header[26];
    final segs = await _readAt(file, pos + 27, segCount);
    final dataPos = pos + 27 + segCount;
    final bodySize = segs.fold<int>(0, (a, b) => a + b);
    final body = await _readAt(file, dataPos, bodySize);
    total += bodySize;
    var bp = 0;
    for (final s in segs) {
      if (bp + s > body.length) break;
      current.add(body.sublist(bp, bp + s));
      bp += s;
      if (s < 255) {
        packets.add(current.takeBytes());
        if (packets.length >= 2) break;
      }
    }
    pos = dataPos + bodySize;
  }
  if (packets.isEmpty) return;
  final ident = packets[0];
  var rate = 0;
  var preSkip = 0;
  if (_ascii(ident, 1, 6) == 'vorbis' && ident.length >= 16) {
    tags.type = 'Ogg Vorbis';
    rate = _le(ident, 12, 4);
  } else if (_ascii(ident, 0, 8) == 'OpusHead' && ident.length >= 12) {
    tags.type = 'Opus';
    rate = 48000;
    preSkip = _le(ident, 10, 2);
  }
  if (packets.length > 1) {
    final c = packets[1];
    if (_ascii(c, 1, 6) == 'vorbis') {
      parseVorbisComment(c, 7, tags);
    } else if (_ascii(c, 0, 8) == 'OpusTags') {
      parseVorbisComment(c, 8, tags);
    }
  }
  if (rate <= 0) return;
  final tailSize = length < 65536 ? length : 65536;
  final tail = await _readAt(file, length - tailSize, tailSize);
  for (var i = tail.length - 27; i >= 0; i--) {
    if (tail[i] == 0x4F && _ascii(tail, i, 4) == 'OggS') {
      final granule = _le(tail, i + 6, 8);
      if (granule > preSkip) tags.duration = (granule - preSkip) / rate;
      break;
    }
  }
}

Future<void> _readWav(RandomAccessFile file, int length, AudioTags tags) async {
  tags.type = 'WAV';
  var pos = 12;
  var byteRate = 0;
  for (var guard = 0; guard < 64 && pos + 8 <= length; guard++) {
    final h = await _readAt(file, pos, 8);
    final id = _ascii(h, 0, 4);
    final size = _le(h, 4, 4);
    final dataPos = pos + 8;
    if (id == 'fmt ') {
      final f = await _readAt(file, dataPos, 16);
      if (f.length >= 12) byteRate = _le(f, 8, 4);
    } else if (id == 'data') {
      final bytes = size == 0 || dataPos + size > length ? length - dataPos : size;
      if (byteRate > 0) tags.duration = bytes / byteRate;
    } else if ((id == 'id3 ' || id == 'ID3 ') && size >= 10) {
      await _readId3v2(file, dataPos, tags);
    } else if (id == 'LIST' && size <= 1024 * 1024) {
      final d = await _readAt(file, dataPos, size);
      if (_ascii(d, 0, 4) == 'INFO') _parseRiffInfo(d, tags);
    }
    pos = dataPos + size + (size & 1);
  }
}

void _parseRiffInfo(List<int> d, AudioTags tags) {
  var p = 4;
  while (p + 8 <= d.length) {
    final id = _ascii(d, p, 4);
    final size = _le(d, p + 4, 4);
    p += 8;
    if (p + size > d.length) break;
    final value = _clean(decodeUnknownText(d.sublist(p, p + size)));
    switch (id) {
      case 'INAM':
        if (tags.title.isEmpty) tags.title = value;
      case 'IART':
        if (tags.artist.isEmpty) tags.artist = value;
      case 'IPRD':
        if (tags.album.isEmpty) tags.album = value;
    }
    p += size + (size & 1);
  }
}

Future<void> _readMp4(RandomAccessFile file, int length, AudioTags tags) async {
  tags.type = 'AAC';
  var pos = 0;
  for (var guard = 0; guard < 256 && pos + 8 <= length; guard++) {
    final h = await _readAt(file, pos, 16);
    var size = _be(h, 0, 4);
    final type = _ascii(h, 4, 4);
    var headerLen = 8;
    if (size == 1 && h.length >= 16) {
      size = _be(h, 8, 8);
      headerLen = 16;
    } else if (size == 0) {
      size = length - pos;
    }
    if (size < headerLen) return;
    if (type == 'moov') {
      if (size > _maxBlock * 2) return;
      parseMp4Moov(await _readAt(file, pos + headerLen, size - headerLen), tags);
      return;
    }
    pos += size;
  }
}

/// 解析 moov 盒子内容（不含盒子头）：mvhd 时长、trak 里是否为 ALAC、udta/meta/ilst 中的 iTunes 标签。
void parseMp4Moov(Uint8List d, AudioTags tags) {
  for (final (type, start, end) in _boxes(d, 0, d.length)) {
    if (type == 'mvhd' && end - start >= 20) {
      final v1 = d[start] == 1;
      final timescale = _be(d, start + (v1 ? 20 : 12), 4);
      final duration = v1 ? _be(d, start + 24, 8) : _be(d, start + 16, 4);
      if (timescale > 0) tags.duration = duration / timescale;
    } else if (type == 'trak' && tags.type == 'AAC') {
      final s = String.fromCharCodes(d.sublist(start, end > start + 4096 ? start + 4096 : end));
      if (s.contains('alac')) tags.type = 'ALAC';
    } else if (type == 'udta') {
      for (final (t2, s2, e2) in _boxes(d, start, end)) {
        if (t2 == 'meta' && e2 - s2 > 4) _parseMp4Meta(d, s2 + 4, e2, tags);
      }
    } else if (type == 'meta' && end - start > 4) {
      _parseMp4Meta(d, start + 4, end, tags);
    }
  }
}

Iterable<(String, int, int)> _boxes(Uint8List d, int start, int end) sync* {
  var p = start;
  while (p + 8 <= end) {
    var size = _be(d, p, 4);
    final type = String.fromCharCodes(d.sublist(p + 4, p + 8));
    var header = 8;
    if (size == 1 && p + 16 <= end) {
      size = _be(d, p + 8, 8);
      header = 16;
    } else if (size == 0) {
      size = end - p;
    }
    if (size < header || p + size > end) return;
    yield (type, p + header, p + size);
    p += size;
  }
}

void _parseMp4Meta(Uint8List d, int start, int end, AudioTags tags) {
  for (final (type, s, e) in _boxes(d, start, end)) {
    if (type != 'ilst') continue;
    for (final (item, ist, ie) in _boxes(d, s, e)) {
      for (final (dt, ds, de) in _boxes(d, ist, ie)) {
        if (dt != 'data' || de - ds < 8) continue;
        final kind = _be(d, ds, 4) & 0xFFFFFF;
        final payload = d.sublist(ds + 8, de);
        String text() => _clean(utf8.decode(payload, allowMalformed: true));
        switch (item) {
          case '©nam':
            if (tags.title.isEmpty) tags.title = text();
          case '©ART':
            if (tags.artist.isEmpty) tags.artist = text();
          case 'aART':
            if (tags.artist.isEmpty) tags.artist = text();
          case '©alb':
            if (tags.album.isEmpty) tags.album = text();
          case '©lyr':
            if (tags.lyrics.isEmpty) tags.lyrics = text();
          case 'covr':
            if (tags.picture == null && payload.isNotEmpty) {
              tags.picture = Uint8List.fromList(payload);
              tags.pictureMime = kind == 14 ? 'image/png' : 'image/jpeg';
            }
        }
        break;
      }
    }
  }
}
