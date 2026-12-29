import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'gbk.dart';

import 'audio_tags.dart' show decodeUnknownText;

/// 纯 Dart 写入音频标签，与 audio_tags.dart 的读取配套。
///
/// 只修改传入的非 null 字段，其余帧 / 字段与音频数据原样保留；传空字符串表示删除该字段。
/// [picture] 替换封面（ID3 / FLAC / Ogg 中类型 3 的「正面封面」，MP4 的 covr），[pictureMime] 缺省时按文件头嗅探；
/// [removePicture] 删除全部内嵌图片（与旧原生实现 deleteArtworkField 行为一致）。
///
/// 支持 MP3（统一写成 ID3v2.3，并同步更新已存在的 ID3v1）、FLAC、MP4/M4A、Ogg Vorbis/Opus；
/// 其他格式抛 [UnsupportedError]。新内容放得进原有填充区时原地覆盖，否则写到同目录临时文件再重命名替换，
/// 不会留下写了一半的文件。
Future<void> writeAudioTags(
  String path, {
  String? title,
  String? artist,
  String? album,
  String? lyrics,
  Uint8List? picture,
  String? pictureMime,
  bool removePicture = false,
}) async {
  final edit = _Edit(title, artist, album, lyrics, picture,
      picture == null ? '' : (pictureMime?.isNotEmpty == true ? pictureMime! : _sniffMime(picture)), removePicture);
  if (!edit.any) return;
  final raf = await File(path).open();
  late final _Kind kind;
  var offset = 0;
  try {
    final head = await _readAt(raf, 0, 12);
    if (_ascii(head, 0, 4) == 'fLaC') {
      kind = _Kind.flac;
    } else if (_ascii(head, 0, 3) == 'ID3' && head.length >= 10) {
      final end = 10 + _syncsafe(head, 6) + (head[3] >= 4 && head[5] & 0x10 != 0 ? 10 : 0);
      if (_ascii(await _readAt(raf, end, 4), 0, 4) == 'fLaC') {
        kind = _Kind.flac;
        offset = end;
      } else {
        kind = _Kind.mp3;
      }
    } else if (_ascii(head, 4, 4) == 'ftyp') {
      kind = _Kind.mp4;
    } else if (_ascii(head, 0, 4) == 'OggS') {
      kind = _Kind.ogg;
    } else if (head.length >= 2 && head[0] == 0xFF && head[1] & 0xE0 == 0xE0) {
      kind = _Kind.mp3;
    } else {
      throw UnsupportedError('Writing tags is not supported for ${_describe(head, path)}');
    }
  } finally {
    await raf.close();
  }
  switch (kind) {
    case _Kind.mp3:
      await _writeMp3(path, edit);
    case _Kind.flac:
      await _writeFlac(path, offset, edit);
    case _Kind.mp4:
      await _writeMp4(path, edit);
    case _Kind.ogg:
      await _writeOgg(path, edit);
  }
}

enum _Kind { mp3, flac, mp4, ogg }

// 一次写入请求：null 字段不改，空字符串表示删除。
class _Edit {
  _Edit(this.title, this.artist, this.album, this.lyrics, this.picture, this.pictureMime, this.removePicture);
  final String? title, artist, album, lyrics;
  final Uint8List? picture;
  final String pictureMime;
  final bool removePicture;

  bool get any => title != null || artist != null || album != null || lyrics != null || picture != null || removePicture;
  bool get touchesText => title != null || artist != null || album != null || lyrics != null;
}

// 不支持格式的错误描述。
String _describe(List<int> head, String path) {
  if (_ascii(head, 0, 4) == 'RIFF') return 'WAV/RIFF files';
  if (_ascii(head, 0, 4) == 'MAC ') return 'APE files';
  if (head.length >= 4 && head[0] == 0x30 && head[1] == 0x26 && head[2] == 0xB2 && head[3] == 0x75) {
    return 'WMA/ASF files';
  }
  final dot = path.lastIndexOf('.');
  return dot >= 0 ? '"${path.substring(dot)}" files' : 'this file format';
}

String _sniffMime(Uint8List b) =>
    b.length >= 4 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47 ? 'image/png' : 'image/jpeg';

// ---------------------------------------------------------------------------
// 通用工具

Future<Uint8List> _readAt(RandomAccessFile file, int offset, int size) async {
  if (size <= 0) return Uint8List(0);
  await file.setPosition(offset);
  return file.read(size);
}

Future<Uint8List> _readExact(RandomAccessFile file, int offset, int size) async {
  final b = await _readAt(file, offset, size);
  if (b.length != size) throw const FormatException('Unexpected end of file');
  return b;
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

int _syncsafe(List<int> b, int o) =>
    (b[o] & 0x7f) << 21 | (b[o + 1] & 0x7f) << 14 | (b[o + 2] & 0x7f) << 7 | (b[o + 3] & 0x7f);

List<int> _be32(int v) => [v >> 24 & 0xFF, v >> 16 & 0xFF, v >> 8 & 0xFF, v & 0xFF];
List<int> _be24(int v) => [v >> 16 & 0xFF, v >> 8 & 0xFF, v & 0xFF];
List<int> _le32(int v) => [v & 0xFF, v >> 8 & 0xFF, v >> 16 & 0xFF, v >> 24 & 0xFF];
List<int> _be64(int v) => [..._be32(v ~/ 0x100000000), ..._be32(v & 0xFFFFFFFF)];
List<int> _syncsafeBytes(int v) => [v >> 21 & 0x7F, v >> 14 & 0x7F, v >> 7 & 0x7F, v & 0x7F];

Future<void> _copyRange(RandomAccessFile src, int start, int end, RandomAccessFile dst) async {
  var p = start;
  while (p < end) {
    final n = math.min(1 << 20, end - p);
    await dst.writeFrom(await _readExact(src, p, n));
    p += n;
  }
}

// 把新内容写到同目录临时文件，成功后重命名覆盖原文件；失败时删除临时文件，原文件不受影响。
Future<void> _rewrite(String path, Future<void> Function(RandomAccessFile src, RandomAccessFile dst) body) async {
  final original = File(path);
  final sep = math.max(path.lastIndexOf('/'), path.lastIndexOf(r'\'));
  final tmp = File('${path.substring(0, sep + 1)}.${path.substring(sep + 1)}.${DateTime.now().microsecondsSinceEpoch}.tagtmp');
  final src = await original.open();
  RandomAccessFile? dst;
  var srcOpen = true;
  try {
    dst = await tmp.open(mode: FileMode.write);
    await body(src, dst);
    await dst.flush();
    await dst.close();
    dst = null;
    await src.close();
    srcOpen = false;
    await tmp.rename(path);
  } catch (_) {
    try {
      await dst?.close();
    } catch (_) {}
    if (srcOpen) {
      try {
        await src.close();
      } catch (_) {}
    }
    try {
      if (await tmp.exists()) await tmp.delete();
    } catch (_) {}
    rethrow;
  }
}

// 原地覆盖 [offset] 处的字节；只用于长度不变、不触及音频数据的场合。
Future<void> _patch(String path, int offset, List<int> bytes) async {
  final raf = await File(path).open(mode: FileMode.append);
  try {
    await raf.setPosition(offset);
    await raf.writeFrom(bytes);
    await raf.flush();
  } finally {
    await raf.close();
  }
}

// 删除所有匹配项，再把 [value]（非 null 时）放到第一个匹配项原来的位置；没有匹配项则放在开头。
void _replace<T>(List<T> list, bool Function(T) match, T? value) {
  final idx = list.indexWhere(match);
  list.removeWhere(match);
  if (value != null) list.insert(idx < 0 ? 0 : idx, value);
}

// 构造 FLAC PICTURE 块内容（类型 3 正面封面），FLAC 与 Ogg 的 METADATA_BLOCK_PICTURE 共用。
Uint8List _flacPicture(Uint8List pic, String mime) {
  final (w, h) = _imageSize(pic);
  final m = latin1.encode(mime);
  return Uint8List.fromList([
    ..._be32(3),
    ..._be32(m.length),
    ...m,
    ..._be32(0),
    ..._be32(w),
    ..._be32(h),
    ..._be32(mime == 'image/jpeg' ? 24 : 32),
    ..._be32(0),
    ..._be32(pic.length),
    ...pic,
  ]);
}

(int, int) _imageSize(Uint8List b) {
  if (b.length >= 24 && b[0] == 0x89 && _ascii(b, 12, 4) == 'IHDR') return (_be(b, 16, 4), _be(b, 20, 4));
  if (b.length >= 4 && b[0] == 0xFF && b[1] == 0xD8) {
    var p = 2;
    while (p + 9 < b.length) {
      if (b[p] != 0xFF) return (0, 0);
      final marker = b[p + 1];
      if (marker == 0xFF) {
        p++;
        continue;
      }
      final len = _be(b, p + 2, 2);
      if (marker >= 0xC0 && marker <= 0xCF && marker != 0xC4 && marker != 0xC8 && marker != 0xCC) {
        return (_be(b, p + 7, 2), _be(b, p + 5, 2));
      }
      p += 2 + len;
    }
  }
  return (0, 0);
}

int _flacPictureType(List<int> d) => d.length >= 4 ? _be(d, 0, 4) : -1;

// ---------------------------------------------------------------------------
// Vorbis Comment（FLAC / Ogg）

class _VorbisComment {
  _VorbisComment(this.vendor, this.comments, this.trailing);

  Uint8List vendor;
  final List<Uint8List> comments;

  // 注释表之后的字节（Vorbis 的 framing bit、Opus 的扩展数据），须原样保留。
  Uint8List trailing;

  static _VorbisComment parse(Uint8List d, int offset) {
    var p = offset;
    if (p + 4 > d.length) throw const FormatException('Bad vorbis comment');
    final vendorLen = _le(d, p, 4);
    p += 4;
    if (p + vendorLen + 4 > d.length) throw const FormatException('Bad vorbis comment');
    final vendor = Uint8List.fromList(d.sublist(p, p + vendorLen));
    p += vendorLen;
    final count = _le(d, p, 4);
    p += 4;
    final comments = <Uint8List>[];
    for (var i = 0; i < count; i++) {
      if (p + 4 > d.length) throw const FormatException('Bad vorbis comment');
      final len = _le(d, p, 4);
      p += 4;
      if (p + len > d.length) throw const FormatException('Bad vorbis comment');
      comments.add(Uint8List.fromList(d.sublist(p, p + len)));
      p += len;
    }
    return _VorbisComment(vendor, comments, Uint8List.fromList(d.sublist(p)));
  }

  Uint8List serialize() {
    final out = BytesBuilder(copy: false)
      ..add(_le32(vendor.length))
      ..add(vendor)
      ..add(_le32(comments.length));
    for (final c in comments) {
      out
        ..add(_le32(c.length))
        ..add(c);
    }
    out.add(trailing);
    return out.toBytes();
  }

  static String _key(Uint8List c) {
    final eq = c.indexOf(0x3D);
    return eq <= 0 ? '' : String.fromCharCodes(c.sublist(0, eq)).toUpperCase();
  }

  void _set(Set<String> keys, String? value) {
    if (value == null) return;
    final entry = value.isEmpty ? null : Uint8List.fromList(utf8.encode('${keys.first}=$value'));
    _replace(comments, (c) => keys.contains(_key(c)), entry);
  }

  static bool _isFrontCover(Uint8List c) {
    try {
      final value = latin1.decode(c.sublist(c.indexOf(0x3D) + 1)).trim();
      return _flacPictureType(base64.decode(value.substring(0, math.min(8, value.length)))) == 3;
    } catch (_) {
      return false;
    }
  }

  // [pictureAsComment] 为 true（Ogg）时封面以 METADATA_BLOCK_PICTURE 注释写入；
  // 为 false（FLAC）时只清掉旧的正面封面注释，封面改由 PICTURE 块承载。
  void apply(_Edit e, {required bool pictureAsComment}) {
    _set(const {'TITLE'}, e.title);
    _set(const {'ARTIST'}, e.artist);
    _set(const {'ALBUM'}, e.album);
    _set(const {'LYRICS', 'UNSYNCEDLYRICS'}, e.lyrics);
    if (e.removePicture) {
      comments.removeWhere((c) => const {'METADATA_BLOCK_PICTURE', 'COVERART', 'COVERARTMIME'}.contains(_key(c)));
    }
    if (e.picture != null) {
      final entry = pictureAsComment
          ? Uint8List.fromList(
              latin1.encode('METADATA_BLOCK_PICTURE=${base64.encode(_flacPicture(e.picture!, e.pictureMime))}'))
          : null;
      _replace(comments, (c) => _key(c) == 'METADATA_BLOCK_PICTURE' && _isFrontCover(c), entry);
    }
  }
}

// ---------------------------------------------------------------------------
// MP3 / ID3v2

class _Frame {
  _Frame(this.id, this.data, [List<int> flags = const [0, 0]]) : flags = Uint8List.fromList(flags);
  final String id;
  final Uint8List data;
  final Uint8List flags;
}

// ID3v2.2 三字符帧 id 到 v2.3 的映射；没有对应项的 v2.2 帧在转换时丢弃。
const _v22to23 = {
  'TT1': 'TIT1', 'TT2': 'TIT2', 'TT3': 'TIT3', 'TP1': 'TPE1', 'TP2': 'TPE2', 'TP3': 'TPE3', 'TP4': 'TPE4', //
  'TCM': 'TCOM', 'TXT': 'TEXT', 'TLA': 'TLAN', 'TCO': 'TCON', 'TAL': 'TALB', 'TPA': 'TPOS', 'TRK': 'TRCK',
  'TRC': 'TSRC', 'TYE': 'TYER', 'TDA': 'TDAT', 'TIM': 'TIME', 'TRD': 'TRDA', 'TMT': 'TMED', 'TFT': 'TFLT',
  'TBP': 'TBPM', 'TCR': 'TCOP', 'TPB': 'TPUB', 'TEN': 'TENC', 'TSS': 'TSSE', 'TOF': 'TOFN', 'TLE': 'TLEN',
  'TSI': 'TSIZ', 'TDY': 'TDLY', 'TKE': 'TKEY', 'TOT': 'TOAL', 'TOA': 'TOPE', 'TOL': 'TOLY', 'TOR': 'TORY',
  'TXX': 'TXXX', 'WAF': 'WOAF', 'WAR': 'WOAR', 'WAS': 'WOAS', 'WCM': 'WCOM', 'WCP': 'WCOP', 'WPB': 'WPUB',
  'WXX': 'WXXX', 'COM': 'COMM', 'ULT': 'USLT', 'PIC': 'APIC', 'UFI': 'UFID', 'CNT': 'PCNT', 'POP': 'POPM',
  'GEO': 'GEOB', 'SLT': 'SYLT', 'ETC': 'ETCO', 'IPL': 'IPLS', 'MCI': 'MCDI',
};

Uint8List _unsync(List<int> b) {
  final out = BytesBuilder(copy: false);
  for (var i = 0; i < b.length; i++) {
    out.addByte(b[i]);
    if (b[i] == 0xFF && i + 1 < b.length && b[i + 1] == 0) i++;
  }
  return out.toBytes();
}

// 选择 ID3 文本编码：全为 ASCII 时用 0（ISO-8859-1），否则用 1（带 BOM 的 UTF-16）。
int _pickEncoding(Iterable<String> values) => values.every((s) => s.codeUnits.every((c) => c < 0x80)) ? 0 : 1;

List<int> _encodeId3(String s, int enc, {bool terminate = false}) {
  if (enc == 0) return [...latin1.encode(s), if (terminate) 0];
  final out = <int>[0xFF, 0xFE];
  for (final u in s.codeUnits) {
    out
      ..add(u & 0xFF)
      ..add(u >> 8);
  }
  if (terminate) out.addAll([0, 0]);
  return out;
}

String _decodeId3(int enc, List<int> b) {
  switch (enc) {
    case 1 || 2:
      var be = enc == 2;
      var start = 0;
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
    case 3:
      return utf8.decode(b, allowMalformed: true);
    default:
      return decodeUnknownText(b);
  }
}

// 返回编码 [encoding] 下第一个终止符之后的位置；UTF-16 的终止符为两个 0 字节。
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

String _stripNul(String s) => s.replaceAll(RegExp(r'\u0000+$'), '');

Uint8List _textFrameData(String value) {
  final enc = _pickEncoding([value]);
  return Uint8List.fromList([enc, ..._encodeId3(value, enc)]);
}

// v2.3 没有 UTF-8（encoding 3），把 v2.4 帧里的 UTF-8 文本转成 UTF-16；返回 null 表示无需改动。
Uint8List? _reencodeUtf8(String id, Uint8List d) {
  if (d.isEmpty || d[0] != 3) return null;
  if (id == 'TXXX') {
    final end = _skipTerminated(d, 1, 3);
    return Uint8List.fromList([
      1,
      ..._encodeId3(_stripNul(_decodeId3(3, d.sublist(1, end))), 1, terminate: true),
      ..._encodeId3(_stripNul(_decodeId3(3, d.sublist(end))), 1),
    ]);
  }
  if (id.startsWith('T')) return Uint8List.fromList([1, ..._encodeId3(_stripNul(_decodeId3(3, d.sublist(1))), 1)]);
  if ((id == 'USLT' || id == 'COMM') && d.length >= 4) {
    final end = _skipTerminated(d, 4, 3);
    return Uint8List.fromList([
      1,
      ...d.sublist(1, 4),
      ..._encodeId3(_stripNul(_decodeId3(3, d.sublist(4, end))), 1, terminate: true),
      ..._encodeId3(_stripNul(_decodeId3(3, d.sublist(end))), 1),
    ]);
  }
  if (id == 'APIC') {
    final mimeEnd = _skipTerminated(d, 1, 0);
    if (mimeEnd >= d.length) return null;
    final descEnd = _skipTerminated(d, mimeEnd + 1, 3);
    return Uint8List.fromList([
      1,
      ...d.sublist(1, mimeEnd + 1),
      ..._encodeId3(_stripNul(_decodeId3(3, d.sublist(mimeEnd + 1, descEnd))), 1, terminate: true),
      ...d.sublist(descEnd),
    ]);
  }
  return null;
}

// 解析 ID3v2.2/2.3/2.4 帧并统一转成 v2.3 形式：v2.2 帧 id 映射为四字符，v2.4 的帧标志、
// 去同步与 data length 字段被还原，TDRC/TDOR 降为 TYER/TORY（只保留年份）。
List<_Frame> _parseId3Frames(Uint8List data, int major, int tagFlags) {
  var b = data;
  if (major < 4 && tagFlags & 0x80 != 0) b = _unsync(b);
  var pos = 0;
  if (tagFlags & 0x40 != 0 && b.length >= 4) pos = major >= 4 ? _syncsafe(b, 0) : _be(b, 0, 4) + 4;
  final idLen = major == 2 ? 3 : 4;
  final headLen = major == 2 ? 6 : 10;
  final idPattern = RegExp(major == 2 ? r'^[A-Z0-9]{3}$' : r'^[A-Z0-9]{4}$');
  final frames = <_Frame>[];
  while (pos + headLen <= b.length) {
    final id = _ascii(b, pos, idLen);
    if (!idPattern.hasMatch(id)) break;
    final size = major == 2
        ? _be(b, pos + 3, 3)
        : major >= 4
            ? _syncsafe(b, pos + 4)
            : _be(b, pos + 4, 4);
    final f0 = major == 2 ? 0 : b[pos + 8];
    final f1 = major == 2 ? 0 : b[pos + 9];
    pos += headLen;
    if (pos + size > b.length) break;
    var d = Uint8List.fromList(b.sublist(pos, pos + size));
    pos += size;
    switch (major) {
      case 2:
        final newId = _v22to23[id];
        if (newId == null) continue;
        if (newId == 'APIC') {
          if (d.length < 5) continue;
          final mime = _ascii(d, 1, 3).toUpperCase() == 'PNG' ? 'image/png' : 'image/jpeg';
          d = Uint8List.fromList([d[0], ...latin1.encode(mime), 0, ...d.sublist(4)]);
        }
        frames.add(_Frame(newId, d));
      case 3:
        frames.add(_Frame(id, d, [f0, f1]));
      default:
        if (f1 & 0x4C != 0) continue; // 分组、压缩或加密的帧无法可靠转换，丢弃。
        if (f1 & 0x01 != 0) {
          if (d.length < 4) continue;
          d = Uint8List.fromList(d.sublist(4));
        }
        if (f1 & 0x02 != 0 || tagFlags & 0x80 != 0) d = _unsync(d);
        final status = (f0 & 0x40 != 0 ? 0x80 : 0) | (f0 & 0x20 != 0 ? 0x40 : 0) | (f0 & 0x10 != 0 ? 0x20 : 0);
        var newId = id;
        if (id == 'TDRC' || id == 'TDOR') {
          if (d.isEmpty) continue;
          final year = _stripNul(_decodeId3(d[0], d.sublist(1))).trim();
          if (year.length < 4 || int.tryParse(year.substring(0, 4)) == null) continue;
          newId = id == 'TDRC' ? 'TYER' : 'TORY';
          d = Uint8List.fromList([0, ...latin1.encode(year.substring(0, 4))]);
        }
        frames.add(_Frame(newId, _reencodeUtf8(newId, d) ?? d, [status, 0]));
    }
  }
  return frames;
}

String _txxxDesc(_Frame f) {
  if (f.data.isEmpty) return '';
  final end = _skipTerminated(f.data, 1, f.data[0]);
  return _stripNul(_decodeId3(f.data[0], f.data.sublist(1, end))).trim().toUpperCase();
}

int _apicType(_Frame f) {
  final mimeEnd = _skipTerminated(f.data, 1, 0);
  return mimeEnd < f.data.length ? f.data[mimeEnd] : -1;
}

// 歌词写成 USLT，并同时清除旧的 USLT 和描述为 LYRICS / UNSYNCEDLYRICS 的 TXXX。
void _applyId3(List<_Frame> frames, _Edit e) {
  void text(String id, String? v) {
    if (v != null) _replace(frames, (f) => f.id == id, v.isEmpty ? null : _Frame(id, _textFrameData(v)));
  }

  text('TIT2', e.title);
  text('TPE1', e.artist);
  text('TALB', e.album);
  if (e.lyrics != null) {
    final enc = _pickEncoding([e.lyrics!]);
    _replace(
      frames,
      (f) => f.id == 'USLT' || f.id == 'TXXX' && const {'LYRICS', 'UNSYNCEDLYRICS'}.contains(_txxxDesc(f)),
      e.lyrics!.isEmpty
          ? null
          : _Frame('USLT', Uint8List.fromList([enc, ...latin1.encode('eng'), ..._encodeId3('', enc, terminate: true), ..._encodeId3(e.lyrics!, enc)])),
    );
  }
  if (e.removePicture) frames.removeWhere((f) => f.id == 'APIC');
  if (e.picture != null) {
    _replace(
      frames,
      (f) => f.id == 'APIC' && _apicType(f) == 3,
      _Frame('APIC', Uint8List.fromList([0, ...latin1.encode(e.pictureMime), 0, 3, 0, ...e.picture!])),
    );
  }
}

// 新标签放得进旧标签区时原地覆盖（剩余部分作为填充）；否则整体重写并预留 1024 字节填充。
Future<void> _writeMp3(String path, _Edit e) async {
  var oldEnd = 0;
  var length = 0;
  var frames = <_Frame>[];
  final raf = await File(path).open();
  try {
    length = await raf.length();
    final h = await _readAt(raf, 0, 10);
    if (h.length == 10 && _ascii(h, 0, 3) == 'ID3') {
      final major = h[3];
      if (major < 2 || major > 4) throw UnsupportedError('ID3v2.$major tags are not supported');
      final size = _syncsafe(h, 6);
      oldEnd = 10 + size + (major >= 4 && h[5] & 0x10 != 0 ? 10 : 0);
      if (oldEnd > length) throw const FormatException('Truncated ID3v2 tag');
      frames = _parseId3Frames(await _readExact(raf, 10, size), major, h[5]);
    }
  } finally {
    await raf.close();
  }
  _applyId3(frames, e);
  final body = BytesBuilder(copy: false);
  for (final f in frames) {
    body
      ..add(latin1.encode(f.id))
      ..add(_be32(f.data.length))
      ..add(f.flags)
      ..add(f.data);
  }
  final frameBytes = body.toBytes();
  if (oldEnd > 0 && frameBytes.length + 10 <= oldEnd) {
    final tag = Uint8List(oldEnd)
      ..setRange(0, 10, [0x49, 0x44, 0x33, 3, 0, 0, ..._syncsafeBytes(oldEnd - 10)])
      ..setRange(10, 10 + frameBytes.length, frameBytes);
    await _patch(path, 0, tag);
  } else {
    final tagSize = frameBytes.length + 1024;
    if (tagSize >= 1 << 28) throw ArgumentError('ID3v2 tag too large');
    await _rewrite(path, (src, dst) async {
      await dst.writeFrom([0x49, 0x44, 0x33, 3, 0, 0, ..._syncsafeBytes(tagSize)]);
      await dst.writeFrom(frameBytes);
      await dst.writeFrom(Uint8List(1024));
      await _copyRange(src, oldEnd, length, dst);
    });
  }
  await _patchId3v1(path, e);
}

List<int> _id3v1Bytes(String value) {
  var s = value;
  while (true) {
    List<int> b;
    if (s.codeUnits.every((c) => c < 0x80)) {
      b = latin1.encode(s);
    } else {
      try {
        b = gbkEncode(s);
      } catch (_) {
        b = utf8.encode(s);
      }
    }
    if (b.length <= 30) return b;
    s = s.substring(0, s.length - 1);
  }
}

// 只更新已存在的 ID3v1 标签中的标题 / 歌手 / 专辑，不新建 ID3v1。
Future<void> _patchId3v1(String path, _Edit e) async {
  if (e.title == null && e.artist == null && e.album == null) return;
  final raf = await File(path).open(mode: FileMode.append);
  try {
    final length = await raf.length();
    if (length < 128) return;
    final b = await _readExact(raf, length - 128, 128);
    if (_ascii(b, 0, 3) != 'TAG') return;
    void put(int o, String? v) {
      if (v == null) return;
      b.fillRange(o, o + 30, 0);
      final bytes = _id3v1Bytes(v);
      b.setRange(o, o + bytes.length, bytes);
    }

    put(3, e.title);
    put(33, e.artist);
    put(63, e.album);
    await raf.setPosition(length - 128);
    await raf.writeFrom(b);
    await raf.flush();
  } finally {
    await raf.close();
  }
}

// ---------------------------------------------------------------------------
// FLAC

// 旧的 PADDING 块被丢弃后重新计算：新元数据放得进原区域时原地覆盖，剩余空间填 PADDING；
// 否则重写文件并预留 4096 字节填充。
Future<void> _writeFlac(String path, int start, _Edit e) async {
  final blocks = <(int, Uint8List)>[];
  var length = 0;
  var pos = start + 4;
  final raf = await File(path).open();
  try {
    length = await raf.length();
    for (var guard = 0;; guard++) {
      if (guard > 1024) throw const FormatException('Too many FLAC metadata blocks');
      final h = await _readExact(raf, pos, 4);
      final type = h[0] & 0x7F;
      final size = _be(h, 1, 3);
      if (type == 127) throw const FormatException('Invalid FLAC metadata block');
      if (type != 1) blocks.add((type, await _readExact(raf, pos + 4, size)));
      pos += 4 + size;
      if (pos > length) throw const FormatException('Truncated FLAC metadata');
      if (h[0] & 0x80 != 0) break;
    }
  } finally {
    await raf.close();
  }
  if (blocks.isEmpty || blocks.first.$1 != 0) throw const FormatException('Missing FLAC STREAMINFO');
  final audioStart = pos;
  final oldRegion = audioStart - (start + 4);

  var vcIdx = blocks.indexWhere((b) => b.$1 == 4);
  if (e.touchesText || (vcIdx >= 0 && (e.picture != null || e.removePicture))) {
    final vc = vcIdx >= 0
        ? _VorbisComment.parse(blocks[vcIdx].$2, 0)
        : _VorbisComment(Uint8List.fromList(utf8.encode('Muselo')), [], Uint8List(0));
    vc.apply(e, pictureAsComment: false);
    if (vcIdx >= 0) {
      blocks[vcIdx] = (4, vc.serialize());
    } else if (vc.comments.isNotEmpty) {
      blocks.insert(1, (4, vc.serialize()));
      vcIdx = 1;
    }
  }
  if (e.removePicture) blocks.removeWhere((b) => b.$1 == 6);
  if (e.picture != null) {
    blocks.removeWhere((b) => b.$1 == 6 && _flacPictureType(b.$2) == 3);
    vcIdx = blocks.indexWhere((b) => b.$1 == 4);
    blocks.insert(vcIdx >= 0 ? vcIdx + 1 : 1, (6, _flacPicture(e.picture!, e.pictureMime)));
  }
  for (final b in blocks) {
    if (b.$2.length > 0xFFFFFF) throw ArgumentError('FLAC metadata block too large (max 16 MiB)');
  }

  Uint8List build(int padding) {
    final out = BytesBuilder(copy: false);
    final pads = <int>[];
    for (var rest = padding; rest > 0;) {
      var n = math.min(rest - 4, 0xFFFFFF);
      if (rest - n - 4 > 0 && rest - n - 4 < 4) n -= 4;
      pads.add(n);
      rest -= n + 4;
    }
    final total = blocks.length + pads.length;
    var i = 0;
    for (final (type, data) in blocks) {
      out
        ..addByte(type | (++i == total ? 0x80 : 0))
        ..add(_be24(data.length))
        ..add(data);
    }
    for (final n in pads) {
      out
        ..addByte(1 | (++i == total ? 0x80 : 0))
        ..add(_be24(n))
        ..add(Uint8List(n));
    }
    return out.toBytes();
  }

  final needed = blocks.fold<int>(0, (a, b) => a + 4 + b.$2.length);
  if (needed == oldRegion || needed + 4 <= oldRegion) {
    final meta = build(oldRegion - needed);
    await _patch(path, start + 4, meta);
  } else {
    final meta = build(4096);
    await _rewrite(path, (src, dst) async {
      await _copyRange(src, 0, start + 4, dst);
      await dst.writeFrom(meta);
      await _copyRange(src, audioStart, length, dst);
    });
  }
}

// ---------------------------------------------------------------------------
// MP4

class _Atom {
  _Atom(this.type, {this.data, this.children, Uint8List? prefix, Uint8List? trailing})
      : prefix = prefix ?? Uint8List(0),
        trailing = trailing ?? Uint8List(0);

  final String type;
  Uint8List? data;
  List<_Atom>? children;

  // full box（meta）的 version / flags 前缀。
  Uint8List prefix;

  // 子盒子之后无法解析的尾部字节（例如 QuickTime udta 末尾的 4 字节 0），原样写回。
  Uint8List trailing;

  static const containers = {'moov', 'trak', 'mdia', 'minf', 'stbl', 'udta', 'meta', 'ilst', 'edts', 'dinf'};

  static _Atom parse(String type, Uint8List content) {
    if (!containers.contains(type)) return _Atom(type, data: content);
    var start = 0;
    if (type == 'meta' && !(content.length >= 8 && _ascii(content, 4, 4) == 'hdlr')) start = 4;
    if (content.length < start) return _Atom(type, data: content);
    final kids = <_Atom>[];
    var p = start;
    while (p + 8 <= content.length) {
      var size = _be(content, p, 4);
      final t = String.fromCharCodes(content.sublist(p + 4, p + 8));
      var header = 8;
      if (size == 1 && p + 16 <= content.length) {
        size = _be(content, p + 8, 8);
        header = 16;
      } else if (size == 0) {
        size = content.length - p;
      }
      if (size < header || p + size > content.length) break;
      // ilst 的条目（©nam 等）当作不透明数据，不再向下解析。
      kids.add(type == 'ilst'
          ? _Atom(t, data: Uint8List.fromList(content.sublist(p + header, p + size)))
          : parse(t, Uint8List.fromList(content.sublist(p + header, p + size))));
      p += size;
    }
    return _Atom(type,
        children: kids,
        prefix: Uint8List.fromList(content.sublist(0, start)),
        trailing: Uint8List.fromList(content.sublist(p)));
  }

  _Atom? child(String t) {
    for (final c in children ?? const <_Atom>[]) {
      if (c.type == t) return c;
    }
    return null;
  }

  void _content(BytesBuilder out) {
    if (children == null) {
      out.add(data!);
      return;
    }
    out.add(prefix);
    for (final c in children!) {
      c.write(out);
    }
    out.add(trailing);
  }

  void write(BytesBuilder out) {
    final content = BytesBuilder(copy: false);
    _content(content);
    final n = content.length;
    if (n + 8 <= 0xFFFFFFFF) {
      out.add(_be32(n + 8));
      out.add(latin1.encode(type));
    } else {
      out.add(_be32(1));
      out.add(latin1.encode(type));
      out.add(_be64(n + 16));
    }
    out.add(content.takeBytes());
  }

  Uint8List bytes() {
    final out = BytesBuilder(copy: false);
    write(out);
    return out.toBytes();
  }

  // moov 变长后，把 stco/co64 中位于 [threshold] 之后的块偏移加上 [delta]；stco 溢出 32 位时报错。
  void shiftChunkOffsets(int threshold, int delta) {
    for (final c in children ?? const <_Atom>[]) {
      if (c.children != null) {
        c.shiftChunkOffsets(threshold, delta);
      } else if ((c.type == 'stco' || c.type == 'co64') && c.data!.length >= 8) {
        final d = Uint8List.fromList(c.data!);
        final wide = c.type == 'co64';
        final count = _be(d, 4, 4);
        final w = wide ? 8 : 4;
        for (var i = 0; i < count && 8 + (i + 1) * w <= d.length; i++) {
          final o = 8 + i * w;
          final v = _be(d, o, w);
          if (v < threshold) continue;
          final nv = v + delta;
          if (!wide && nv > 0xFFFFFFFF) throw UnsupportedError('Chunk offset overflow (stco)');
          d.setRange(o, o + w, wide ? _be64(nv) : _be32(nv));
        }
        c.data = d;
      }
    }
  }
}

_Atom _mp4Item(String type, int kind, List<int> payload) =>
    _Atom(type, data: _Atom('data', data: Uint8List.fromList([..._be32(kind), 0, 0, 0, 0, ...payload])).bytes());

// 写入顺序：能在 moov 内用 free 填充吸收长度变化就原地覆盖；moov 后紧跟 free/skip 时借用它的空间；
// 否则重写文件、预留 1024 字节填充，并修正 moov 之后的块偏移。
Future<void> _writeMp4(String path, _Edit e) async {
  var length = 0;
  var moovPos = -1, moovSize = 0, moovHeader = 8;
  var nextType = '';
  var nextSize = 0;
  late Uint8List moovContent;
  final raf = await File(path).open();
  try {
    length = await raf.length();
    var pos = 0;
    for (var guard = 0; guard < 4096 && pos + 8 <= length; guard++) {
      final h = await _readAt(raf, pos, 16);
      var size = _be(h, 0, 4);
      final type = _ascii(h, 4, 4);
      var header = 8;
      if (size == 1 && h.length >= 16) {
        size = _be(h, 8, 8);
        header = 16;
      } else if (size == 0) {
        size = length - pos;
      }
      if (size < header || pos + size > length) break;
      if (moovPos >= 0) {
        nextType = type;
        nextSize = size;
        break;
      }
      if (type == 'moov') {
        moovPos = pos;
        moovSize = size;
        moovHeader = header;
      }
      pos += size;
    }
    if (moovPos < 0) throw const FormatException('MP4 moov box not found');
    if (moovSize > 256 * 1024 * 1024) throw const FormatException('MP4 moov box too large');
    moovContent = await _readExact(raf, moovPos + moovHeader, moovSize - moovHeader);
  } finally {
    await raf.close();
  }

  final moov = _Atom.parse('moov', moovContent);
  var udta = moov.child('udta');
  final meta0 = udta?.child('meta');
  final adds = e.picture != null || [e.title, e.artist, e.album, e.lyrics].any((v) => v?.isNotEmpty == true);
  if (meta0?.child('ilst') == null && !adds) {
    return; // 只有删除操作且本来就没有 ilst，无需改动。
  }
  if (udta == null) {
    udta = _Atom('udta', children: []);
    moov.children!.add(udta);
  }
  var meta = meta0;
  if (meta == null) {
    meta = _Atom('meta', prefix: Uint8List(4), children: [
      _Atom('hdlr', data: Uint8List.fromList([0, 0, 0, 0, 0, 0, 0, 0, ...latin1.encode('mdirappl'), ...Uint8List(9)])),
    ]);
    udta.children!.insert(0, meta);
  }
  var ilst = meta.child('ilst');
  if (ilst == null) {
    ilst = _Atom('ilst', children: []);
    final hdlr = meta.children!.indexWhere((c) => c.type == 'hdlr');
    meta.children!.insert(hdlr + 1, ilst);
  }
  final items = ilst.children!;
  void text(String type, String? v) {
    if (v != null) _replace(items, (a) => a.type == type, v.isEmpty ? null : _mp4Item(type, 1, utf8.encode(v)));
  }

  text('©nam', e.title);
  text('©ART', e.artist);
  text('©alb', e.album);
  text('©lyr', e.lyrics);
  if (e.removePicture) items.removeWhere((a) => a.type == 'covr');
  if (e.picture != null) {
    _replace(items, (a) => a.type == 'covr', _mp4Item('covr', e.pictureMime == 'image/png' ? 14 : 13, e.picture!));
  }

  // meta 里的 free 盒子充当可伸缩填充，先全部移除再按需重新插入。
  meta.children!.removeWhere((c) => c.type == 'free');
  void pad(int size) {
    if (size >= 8) meta!.children!.insert(meta.children!.indexOf(ilst!) + 1, _Atom('free', data: Uint8List(size - 8)));
  }

  var newMoov = moov.bytes();
  final diff = moovSize - newMoov.length;
  final moovEnd = moovPos + moovSize;
  final freeNext = nextType == 'free' || nextType == 'skip';
  if (diff == 0 || diff >= 8) {
    pad(diff);
    newMoov = moov.bytes();
    if (newMoov.length == moovSize) {
      await _patch(path, moovPos, newMoov);
      return;
    }
    meta.children!.removeWhere((c) => c.type == 'free');
    newMoov = moov.bytes();
  }
  if (freeNext && moovSize + nextSize - newMoov.length >= 8 || freeNext && moovSize + nextSize == newMoov.length) {
    final rest = moovSize + nextSize - newMoov.length;
    await _patch(path, moovPos, [...newMoov, if (rest > 0) ...[..._be32(rest), ...latin1.encode('free'), ...Uint8List(rest - 8)]]);
    return;
  }
  pad(1024);
  newMoov = moov.bytes();
  final delta = newMoov.length - moovSize;
  moov.shiftChunkOffsets(moovEnd, delta);
  newMoov = moov.bytes();
  await _rewrite(path, (src, dst) async {
    await _copyRange(src, 0, moovPos, dst);
    await dst.writeFrom(newMoov);
    await _copyRange(src, moovEnd, length, dst);
  });
}

// ---------------------------------------------------------------------------
// Ogg

final _crcTable = () {
  final t = Uint32List(256);
  for (var i = 0; i < 256; i++) {
    var r = i << 24;
    for (var j = 0; j < 8; j++) {
      r = r & 0x80000000 != 0 ? (r << 1) ^ 0x04C11DB7 : r << 1;
      r &= 0xFFFFFFFF;
    }
    t[i] = r;
  }
  return t;
}();

int _oggCrc(List<int> d) {
  var crc = 0;
  for (final b in d) {
    crc = ((crc << 8) & 0xFFFFFFFF) ^ _crcTable[((crc >> 24) & 0xFF) ^ b];
  }
  return crc;
}

void _setCrc(Uint8List page) {
  page.fillRange(22, 26, 0);
  page.setRange(22, 26, _le32(_oggCrc(page)));
}

class _OggPage {
  _OggPage(this.bytes);
  final Uint8List bytes;
  int get headerType => bytes[5];
  int get serial => _le(bytes, 14, 4);
  int get seq => _le(bytes, 18, 4);
  int get segCount => bytes[26];
  List<int> get lacing => bytes.sublist(27, 27 + segCount);
  int get bodyStart => 27 + segCount;
}

// 返回 b[off..] 处完整页面的长度；数据不足返回 0，不是页面返回 -1。
int _oggPageLength(List<int> b, int off) {
  if (off + 27 > b.length) return 0;
  if (b[off] != 0x4F || b[off + 1] != 0x67 || b[off + 2] != 0x67 || b[off + 3] != 0x53) return -1;
  final n = b[off + 26];
  if (off + 27 + n > b.length) return 0;
  var body = 0;
  for (var i = 0; i < n; i++) {
    body += b[off + 27 + i];
  }
  return off + 27 + n + body > b.length ? 0 : 27 + n + body;
}

Future<_OggPage> _readOggPage(RandomAccessFile raf, int pos) async {
  final h = await _readExact(raf, pos, 27);
  if (_ascii(h, 0, 4) != 'OggS') throw const FormatException('Bad Ogg page');
  final lacing = await _readExact(raf, pos + 27, h[26]);
  final body = await _readExact(raf, pos + 27 + h[26], lacing.fold<int>(0, (a, b) => a + b));
  return _OggPage(Uint8List.fromList([...h, ...lacing, ...body]));
}

// 把头部包重新分页：每页最多 255 个分段，未结束包的页 granule 为 -1（全 0xFF）。
List<Uint8List> _paginate(List<Uint8List> packets, int serial, int firstSeq) {
  final segs = <(int, bool)>[];
  for (final p in packets) {
    for (var i = 0; i < p.length ~/ 255; i++) {
      segs.add((255, false));
    }
    segs.add((p.length % 255, true));
  }
  final data = Uint8List.fromList(packets.expand((p) => p).toList());
  final pages = <Uint8List>[];
  var dataPos = 0;
  var continued = false;
  for (var s = 0; s < segs.length; s += 255) {
    final chunk = segs.sublist(s, math.min(s + 255, segs.length));
    final bodyLen = chunk.fold<int>(0, (a, c) => a + c.$1);
    final hasEnd = chunk.any((c) => c.$2);
    final page = Uint8List.fromList([
      ...latin1.encode('OggS'),
      0,
      continued ? 1 : 0,
      ...List.filled(8, hasEnd ? 0 : 0xFF),
      ..._le32(serial),
      ..._le32(firstSeq + pages.length),
      0, 0, 0, 0, //
      chunk.length,
      ...chunk.map((c) => c.$1),
      ...data.sublist(dataPos, dataPos + bodyLen),
    ]);
    _setCrc(page);
    pages.add(page);
    dataPos += bodyLen;
    continued = !chunk.last.$2;
  }
  return pages;
}

// 只重建注释头所在的头部页（Opus 2 个头、Vorbis 3 个头）。页数变化时，同一逻辑流后续所有页的序号
// 都要平移并重算 CRC，所以 Ogg 总是整体重写。
Future<void> _writeOgg(String path, _Edit e) async {
  var length = 0;
  late _OggPage first;
  final headers = <Uint8List>[];
  var oldPages = 0;
  var audioStart = 0;
  var commentOffset = 0;
  final raf = await File(path).open();
  try {
    length = await raf.length();
    first = await _readOggPage(raf, 0);
    final ident = first.bytes.sublist(first.bodyStart);
    final lacing = first.lacing;
    if (first.headerType & 0x02 == 0 || lacing.isEmpty || lacing.last == 255 || lacing.sublist(0, lacing.length - 1).any((l) => l < 255)) {
      throw const FormatException('Unexpected first Ogg page');
    }
    int headerCount;
    if (ident.length >= 7 && ident[0] == 1 && _ascii(ident, 1, 6) == 'vorbis') {
      headerCount = 3;
      commentOffset = 7;
    } else if (_ascii(ident, 0, 8) == 'OpusHead') {
      headerCount = 2;
      commentOffset = 8;
    } else {
      throw UnsupportedError('Writing tags is only supported for Ogg Vorbis and Opus');
    }
    var pos = first.bytes.length;
    final current = BytesBuilder(copy: false);
    while (headers.length < headerCount - 1) {
      final page = await _readOggPage(raf, pos);
      if (page.serial != first.serial) throw UnsupportedError('Multiplexed Ogg streams are not supported');
      var bp = page.bodyStart;
      final segs = page.lacing;
      for (var i = 0; i < segs.length; i++) {
        if (headers.length == headerCount - 1) throw const FormatException('Ogg header does not end on a page');
        current.add(page.bytes.sublist(bp, bp + segs[i]));
        bp += segs[i];
        if (segs[i] < 255) headers.add(current.takeBytes());
      }
      oldPages++;
      pos += page.bytes.length;
    }
    audioStart = pos;
  } finally {
    await raf.close();
  }

  final comment = headers[0];
  final valid = commentOffset == 7
      ? comment.length >= 7 && comment[0] == 3 && _ascii(comment, 1, 6) == 'vorbis'
      : _ascii(comment, 0, 8) == 'OpusTags';
  if (!valid) throw const FormatException('Bad Ogg comment header');
  final vc = _VorbisComment.parse(comment, commentOffset)..apply(e, pictureAsComment: true);
  final packets = [
    Uint8List.fromList([...comment.sublist(0, commentOffset), ...vc.serialize()]),
    ...headers.skip(1),
  ];
  final pages = _paginate(packets, first.serial, first.seq + 1);
  final seqDelta = pages.length - oldPages;
  await _rewrite(path, (src, dst) async {
    await dst.writeFrom(first.bytes);
    for (final p in pages) {
      await dst.writeFrom(p);
    }
    if (seqDelta == 0) {
      await _copyRange(src, audioStart, length, dst);
      return;
    }
    var pos = audioStart;
    while (pos < length) {
      final win = await _readExact(src, pos, math.min(1 << 20, length - pos));
      final out = BytesBuilder(copy: false);
      var off = 0;
      while (true) {
        final n = _oggPageLength(win, off);
        if (n <= 0) break;
        final page = Uint8List.fromList(win.sublist(off, off + n));
        final pg = _OggPage(page);
        if (pg.serial == first.serial) {
          page.setRange(18, 22, _le32((pg.seq + seqDelta) & 0xFFFFFFFF));
          _setCrc(page);
        }
        out.add(page);
        off += n;
      }
      await dst.writeFrom(out.takeBytes());
      if (off == 0) {
        // 末尾不是完整页面（截断或附加数据），原样保留。
        await _copyRange(src, pos, length, dst);
        break;
      }
      pos += off;
    }
  });
}
