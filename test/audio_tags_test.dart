import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:muselo/utils/gbk.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/core/local_folder_lists.dart';
import 'package:muselo/utils/audio_tags.dart';
import 'package:muselo/utils/fs.dart';

// audio_tags 读取器测试：在内存里手工拼出各格式的最小文件，检查标签、时长与封面解析。

List<int> _be32(int v) => [v >> 24 & 0xFF, v >> 16 & 0xFF, v >> 8 & 0xFF, v & 0xFF];
List<int> _le32(int v) => [v & 0xFF, v >> 8 & 0xFF, v >> 16 & 0xFF, v >> 24 & 0xFF];
List<int> _syncsafe(int v) => [v >> 21 & 0x7F, v >> 14 & 0x7F, v >> 7 & 0x7F, v & 0x7F];

List<int> _id3Frame(String id, List<int> data) => [...ascii.encode(id), ..._be32(data.length), 0, 0, ...data];

List<int> _id3v23(List<List<int>> frames) {
  final body = frames.expand((f) => f).toList();
  return [...ascii.encode('ID3'), 3, 0, 0, ..._syncsafe(body.length), ...body];
}

/// 生成 [count] 个 MPEG-1 Layer 3（128kbps、44.1kHz、立体声）空帧；给出 [xingFrames] 时首帧写入 Xing 头，
/// 声明总帧数。
List<int> _mp3Frames({int? xingFrames, int count = 3}) {
  const header = [0xFF, 0xFB, 0x90, 0x00];
  const frameLen = 417; // 帧长 = 144 * 码率 / 采样率 = 144 * 128000 / 44100，向下取整
  final out = <int>[];
  for (var i = 0; i < count; i++) {
    final frame = List<int>.filled(frameLen, 0);
    frame.setRange(0, 4, header);
    if (i == 0 && xingFrames != null) {
      frame.setRange(4 + 32, 4 + 32 + 12, [...ascii.encode('Xing'), ..._be32(1), ..._be32(xingFrames)]);
    }
    out.addAll(frame);
  }
  return out;
}

List<int> _vorbisComment(Map<String, List<String>> fields) {
  final vendor = utf8.encode('test');
  final entries = [
    for (final e in fields.entries)
      for (final v in e.value) utf8.encode('${e.key}=$v'),
  ];
  return [
    ..._le32(vendor.length), ...vendor, ..._le32(entries.length),
    for (final e in entries) ...[..._le32(e.length), ...e],
  ];
}

List<int> _flacPicture(List<int> data, String mime) => [
  ..._be32(3), ..._be32(mime.length), ...ascii.encode(mime), ..._be32(0),
  ..._be32(1), ..._be32(1), ..._be32(24), ..._be32(0), ..._be32(data.length), ...data,
];

List<int> _box(String type, List<int> body) => [..._be32(body.length + 8), ...latin1.encode(type), ...body];

List<int> _oggPage(int granule, int seq, List<int> packet, {int flags = 0}) {
  final segs = <int>[];
  var left = packet.length;
  while (left >= 255) {
    segs.add(255);
    left -= 255;
  }
  segs.add(left);
  return [
    ...ascii.encode('OggS'), 0, flags,
    ..._le32(granule & 0xFFFFFFFF), ..._le32(granule >> 32),
    ..._le32(1), ..._le32(seq), 0, 0, 0, 0,
    segs.length, ...segs, ...packet,
  ];
}

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('audio_tags_test'));
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<AudioTags> read(String name, List<int> bytes) async {
    final f = File('${tmp.path}/$name')..writeAsBytesSync(bytes);
    return readAudioTags(f.path);
  }

  test('ID3v2.3 MP3: 文本帧、多歌手、歌词、封面与 Xing 时长', () async {
    final tags = await read('a.mp3', [
      ..._id3v23([
        _id3Frame('TIT2', [3, ...utf8.encode('晴天')]),
        _id3Frame('TPE1', [1, 0xFF, 0xFE, 0x68, 0x54, 0x70, 0x67, 0, 0, 0x4E, 0x00]), // 带 BOM 的 UTF-16LE "周杰\0N"，\0 是多歌手分隔符
        _id3Frame('TALB', [0, ...gbkEncode('叶惠美')]),
        _id3Frame('USLT', [3, ...ascii.encode('chi'), 0, ...utf8.encode('[00:01.00]歌词')]),
        _id3Frame('APIC', [0, ...ascii.encode('image/png'), 0, 3, 0, 1, 2, 3]),
      ]),
      ..._mp3Frames(xingFrames: 3828),
    ]);
    expect(tags.title, '晴天');
    expect(tags.artist, '周杰、N');
    expect(tags.album, '叶惠美');
    expect(tags.lyrics, '[00:01.00]歌词');
    expect(tags.picture, [1, 2, 3]);
    expect(tags.pictureMime, 'image/png');
    expect(tags.duration, closeTo(3828 * 1152 / 44100, 0.01));
    expect(tags.type, 'MPEG-1 Layer 3');
  });

  test('TXXX:LYRICS 作为歌词', () async {
    final tags = await read('t.mp3', [
      ..._id3v23([_id3Frame('TXXX', [3, ...utf8.encode('lyrics'), 0, ...utf8.encode('[00:02.00]x')])]),
      ..._mp3Frames(),
    ]);
    expect(tags.lyrics, '[00:02.00]x');
  });

  test('无标签 CBR MP3 按码率估算时长，并读取 ID3v1', () async {
    final frames = _mp3Frames(count: 10);
    final v1 = List<int>.filled(128, 0)
      ..setRange(0, 3, ascii.encode('TAG'))
      ..setRange(3, 8, ascii.encode('Title'))
      ..setRange(33, 39, ascii.encode('Artist'));
    final tags = await read('b.mp3', [...frames, ...v1]);
    expect(tags.title, 'Title');
    expect(tags.artist, 'Artist');
    expect(tags.bitrate, 128);
    expect(tags.duration, closeTo((frames.length + 128) * 8 / 128000, 0.01));
  });

  test('FLAC: STREAMINFO 时长、Vorbis Comment 与 PICTURE', () async {
    final streamInfo = List<int>.filled(34, 0);
    // 采样率 44100Hz、总采样数 441000，对应时长 10 秒
    streamInfo[10] = 0x0A;
    streamInfo[11] = 0xC4;
    streamInfo[12] = 0x42;
    streamInfo.setRange(14, 18, _be32(441000));
    final comment = _vorbisComment({'TITLE': ['Song'], 'ARTIST': ['A', 'B'], 'ALBUM': ['Alb'], 'LYRICS': ['lrc']});
    final pic = _flacPicture([9, 9], 'image/jpeg');
    final tags = await read('c.flac', [
      ...ascii.encode('fLaC'),
      0, ..._be32(34).sublist(1), ...streamInfo,
      4, ..._be32(comment.length).sublist(1), ...comment,
      0x86, ..._be32(pic.length).sublist(1), ...pic,
    ]);
    expect(tags.duration, closeTo(10, 0.001));
    expect(tags.title, 'Song');
    expect(tags.artist, 'A、B');
    expect(tags.album, 'Alb');
    expect(tags.lyrics, 'lrc');
    expect(tags.picture, [9, 9]);
    expect(tags.type, 'FLAC');
  });

  test('M4A: mvhd 时长与 ilst 标签', () async {
    List<int> item(String name, int kind, List<int> value) =>
        _box(name, _box('data', [..._be32(kind), 0, 0, 0, 0, ...value]));
    final ilst = _box('ilst', [
      ...item('©nam', 1, utf8.encode('标题')),
      ...item('©ART', 1, utf8.encode('歌手')),
      ...item('©alb', 1, utf8.encode('专辑')),
      ...item('covr', 14, [5, 6]),
    ]);
    final mvhd = _box('mvhd', [0, 0, 0, 0, ..._be32(0), ..._be32(0), ..._be32(1000), ..._be32(185500), ...List.filled(80, 0)]);
    final moov = _box('moov', [...mvhd, ..._box('udta', _box('meta', [0, 0, 0, 0, ...ilst]))]);
    final tags = await read('d.m4a', [
      ..._box('ftyp', ascii.encode('M4A \x00\x00\x00\x00')),
      ..._box('mdat', List.filled(64, 0)),
      ...moov,
    ]);
    expect(tags.title, '标题');
    expect(tags.artist, '歌手');
    expect(tags.album, '专辑');
    expect(tags.picture, [5, 6]);
    expect(tags.pictureMime, 'image/png');
    expect(tags.duration, closeTo(185.5, 0.001));
  });

  test('Opus: OpusTags 与末页 granule 时长', () async {
    final head = [...ascii.encode('OpusHead'), 1, 2, ..._le32(312).sublist(0, 2), ..._le32(48000), 0, 0, 0];
    final comment = [...ascii.encode('OpusTags'), ..._vorbisComment({'title': ['O'], 'artist': ['P']})];
    final tags = await read('e.opus', [
      ..._oggPage(0, 0, head, flags: 2),
      ..._oggPage(0, 1, comment),
      ..._oggPage(48000 * 3 + 312, 2, List.filled(10, 0), flags: 4),
    ]);
    expect(tags.title, 'O');
    expect(tags.artist, 'P');
    expect(tags.type, 'Opus');
    expect(tags.duration, closeTo(3, 0.001));
  });

  test('WAV: data 长度与 byteRate 计算时长', () async {
    final fmt = [1, 0, 2, 0, ..._le32(44100), ..._le32(176400), 4, 0, 16, 0];
    final data = List<int>.filled(176400 * 2, 0);
    final body = [...ascii.encode('WAVE'), ...ascii.encode('fmt '), ..._le32(16), ...fmt, ...ascii.encode('data'), ..._le32(data.length), ...data];
    final tags = await read('f.wav', [...ascii.encode('RIFF'), ..._le32(body.length), ...body]);
    expect(tags.duration, closeTo(2, 0.001));
  });

  test('损坏或未知格式不抛异常', () async {
    final tags = await read('g.ape', Uint8List.fromList([...ascii.encode('ID3'), 3, 0, 0, 0x7F, 0x7F, 0x7F, 0x7F, 1, 2]));
    expect(tags.title, '');
  });

  test('decodeUnknownText: UTF-8、GBK 与 BOM', () {
    expect(decodeUnknownText(utf8.encode('歌词')), '歌词');
    expect(decodeUnknownText(gbkEncode('歌词')), '歌词');
    expect(decodeUnknownText([0xEF, 0xBB, 0xBF, ...utf8.encode('x')]), 'x');
  });

  test('scanLocalFolders: 递归、跳过内部与隐藏目录', () async {
    void touch(String rel) => File('${tmp.path}/$rel')
      ..createSync(recursive: true)
      ..writeAsBytesSync([0]);
    touch('root.mp3');
    touch('A/b.flac');
    touch('A/a.MP3');
    touch('A/cover.jpg');
    touch('A/Sub/c.m4a');
    touch('B/Sub/d.ogg');
    touch('Empty/readme.txt');
    touch('TrackPlayerCache/x.flac');
    touch('theme_images/y.mp3');
    touch('.hidden/z.mp3');
    touch('A/._a.mp3');
    final folders = await scanLocalFolders(tmp.path);
    expect(folders.map((f) => f.relPath), ['', 'A', 'A/Sub', 'B/Sub']);
    expect(folders[1].files.map((f) => f.split('/').last), ['a.MP3', 'b.flac']);
    final names = localFolderListNames(folders.map((f) => f.relPath), '本地音乐');
    expect(names, {'': '本地音乐', 'A': 'A', 'A/Sub': 'A / Sub', 'B/Sub': 'B / Sub'});
  });

  test('iOS 容器路径变化后的映射', () {
    const oldPath = '/var/mobile/Containers/Data/Application/OLD-UUID/Documents/A/a.mp3';
    const docs = '/var/mobile/Containers/Data/Application/NEW-UUID/Documents';
    expect(rebaseIosDocumentsPath(oldPath, docs), '$docs/A/a.mp3');
    expect(rebaseIosDocumentsPath('$docs/A/a.mp3', docs), '$docs/A/a.mp3');
    expect(rebaseIosDocumentsPath('/storage/emulated/0/a.mp3', docs), '/storage/emulated/0/a.mp3');
    expect(localRelativePath(oldPath, docs), 'A/a.mp3');
    expect(localRelativePath('/other/a.mp3', docs), isNull);
  });
}
