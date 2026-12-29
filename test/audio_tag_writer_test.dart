import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/utils/audio_tag_writer.dart';
import 'package:muselo/utils/audio_tags.dart';

// audio_tag_writer 测试：用 ffmpeg 生成真实的 MP3/FLAC/M4A/Ogg 文件，改写标签后校验
// 标签读回正确、音频数据逐字节不变、解码结果不变，以及容器结构（填充复用、CRC、偏移修正）。
// 没有 ffmpeg 的环境跳过这些用例。

final _hasFfmpeg = Process.runSync('sh', ['-c', 'command -v ffmpeg']).exitCode == 0;

late Directory _dir;
late Uint8List _png;
late Uint8List _jpg;
var _n = 0;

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

Future<String> _ffmpeg(String ext, List<String> args) async {
  final out = '${_dir.path}/f${_n++}.$ext';
  final r = await Process.run('ffmpeg', [
    '-v', 'error', '-f', 'lavfi', '-i', 'sine=frequency=440:duration=1', //
    ...args, '-y', out,
  ]);
  expect(r.exitCode, 0, reason: r.stderr.toString());
  return out;
}

/// 返回解码后 PCM 的 md5，解码报错时让测试失败。
Future<String> _decodedMd5(String path) async {
  final r = await Process.run('ffmpeg', ['-v', 'error', '-i', path, '-map', '0:a', '-f', 'md5', '-']);
  expect(r.exitCode, 0, reason: r.stderr.toString());
  // 测试用的随机“封面”不是合法图片，图片解码器的报错要忽略，只关心音频是否出错。
  final errors = const LineSplitter()
      .convert(r.stderr.toString())
      .where((l) => l.trim().isNotEmpty && !RegExp(r'^\[(png|mjpeg) @').hasMatch(l));
  expect(errors, isEmpty, reason: 'decoder errors for $path');
  return r.stdout.toString().trim();
}

Uint8List _bytes(String path) => File(path).readAsBytesSync();

Uint8List _randomImage(int size, {bool png = false}) {
  final rnd = Random(size);
  final b = Uint8List.fromList(List.generate(size, (_) => rnd.nextInt(256)));
  if (png) {
    b.setRange(0, 8, [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
  } else {
    b.setRange(0, 3, [0xFF, 0xD8, 0xFF]);
  }
  return b;
}

/// 取出 MP3 中 ID3v2 标签之后的音频字节。
Uint8List _mp3Audio(Uint8List b) {
  final start = b.length >= 10 && ascii.decode(b.sublist(0, 3)) == 'ID3'
      ? 10 + (b[6] << 21 | b[7] << 14 | b[8] << 7 | b[9])
      : 0;
  return b.sublist(start);
}

/// 取出 FLAC 中元数据块之后的音频帧。
Uint8List _flacAudio(Uint8List b) {
  var p = 4;
  while (true) {
    final last = b[p] & 0x80 != 0;
    p += 4 + _be(b, p + 1, 3);
    if (last) return b.sublist(p);
  }
}

List<(String, int, int)> _topBoxes(Uint8List b) {
  final out = <(String, int, int)>[];
  var p = 0;
  while (p + 8 <= b.length) {
    var size = _be(b, p, 4);
    if (size == 0) size = b.length - p;
    out.add((ascii.decode(b.sublist(p + 4, p + 8)), p, size));
    p += size;
  }
  return out;
}

Uint8List _mdat(Uint8List b) {
  final (_, p, size) = _topBoxes(b).firstWhere((x) => x.$1 == 'mdat');
  return b.sublist(p + 8, p + size);
}

int _oggCrc(List<int> d) {
  var crc = 0;
  for (final byte in d) {
    crc ^= byte << 24;
    for (var i = 0; i < 8; i++) {
      crc = crc & 0x80000000 != 0 ? ((crc << 1) ^ 0x04C11DB7) & 0xFFFFFFFF : (crc << 1) & 0xFFFFFFFF;
    }
  }
  return crc;
}

/// 校验 Ogg 每一页的 CRC 和页序号连续，返回 (页数, 跳过前 [skipPackets] 个包后其余数据包拼接的字节)。
(int, List<int>) _checkOgg(Uint8List b, {int skipPackets = 0}) {
  var p = 0;
  var expectSeq = -1;
  var pages = 0;
  var packets = 0;
  final audio = <int>[];
  while (p < b.length) {
    expect(ascii.decode(b.sublist(p, p + 4)), 'OggS');
    final n = b[p + 26];
    final lacing = b.sublist(p + 27, p + 27 + n);
    final bodyLen = lacing.fold<int>(0, (a, c) => a + c);
    final total = 27 + n + bodyLen;
    final page = Uint8List.fromList(b.sublist(p, p + total));
    final crc = _le(page, 22, 4);
    page.fillRange(22, 26, 0);
    expect(_oggCrc(page), crc, reason: 'CRC of page $pages');
    final seq = _le(b, p + 18, 4);
    if (expectSeq >= 0) expect(seq, expectSeq, reason: 'sequence of page $pages');
    expectSeq = seq + 1;
    var bp = p + 27 + n;
    for (final l in lacing) {
      if (packets >= skipPackets) audio.addAll(b.sublist(bp, bp + l));
      bp += l;
      if (l < 255) packets++;
    }
    pages++;
    p += total;
  }
  return (pages, audio);
}

void main() {
  setUpAll(() async {
    if (!_hasFfmpeg) return;
    _dir = await Directory.systemTemp.createTemp('tagwriter');
    final png = '${_dir.path}/c.png';
    final jpg = '${_dir.path}/c.jpg';
    await Process.run('ffmpeg', ['-v', 'error', '-f', 'lavfi', '-i', 'color=red:s=16x12', '-frames:v', '1', '-y', png]);
    await Process.run('ffmpeg', ['-v', 'error', '-f', 'lavfi', '-i', 'color=blue:s=8x8', '-frames:v', '1', '-y', jpg]);
    _png = _bytes(png);
    _jpg = _bytes(jpg);
  });
  tearDownAll(() async {
    if (_hasFfmpeg) await _dir.delete(recursive: true);
  });

  const lyric = '[00:01.00]第一行歌词\n[00:02.00]Second line';

  group('MP3', skip: _hasFfmpeg ? false : 'ffmpeg not available', () {
    test('adds tags to an untagged file', () async {
      final path = await _ffmpeg('mp3', ['-c:a', 'libmp3lame', '-b:a', '64k', '-id3v2_version', '0']);
      final before = _bytes(path);
      final md5 = await _decodedMd5(path);
      await writeAudioTags(path, title: '标题', artist: 'Artist', album: 'Album', lyrics: lyric, picture: _png);
      final t = await readAudioTags(path);
      expect([t.title, t.artist, t.album, t.lyrics], ['标题', 'Artist', 'Album', lyric]);
      expect(t.picture, _png);
      expect(t.pictureMime, 'image/png');
      final after = _bytes(path);
      expect(after[3], 3, reason: 'ID3v2.3');
      expect(_mp3Audio(after), before);
      expect(await _decodedMd5(path), md5);
      expect(Directory(_dir.path).listSync().where((f) => f.path.endsWith('.tagtmp')), isEmpty);
    });

    test('converts ffmpeg ID3v2.4, changes one field, keeps others, reuses padding, grows', () async {
      final path = await _ffmpeg('mp3', [
        '-c:a', 'libmp3lame', '-b:a', '64k', '-id3v2_version', '4', //
        '-metadata', 'title=Old Title', '-metadata', 'artist=Old Artist', '-metadata', 'album=Old Album',
      ]);
      final audio = _mp3Audio(_bytes(path));
      final md5 = await _decodedMd5(path);
      await writeAudioTags(path, artist: '新歌手');
      var t = await readAudioTags(path);
      expect([t.title, t.artist, t.album], ['Old Title', '新歌手', 'Old Album']);
      var b = _bytes(path);
      expect(b[3], 3);
      expect(latin1.decode(b.sublist(0, 200)), contains('TSSE'), reason: 'unknown frames preserved');
      expect(_mp3Audio(b), audio);

      // 改动能放进原有填充区时原地写入，文件大小不变。
      final size = b.length;
      await writeAudioTags(path, title: 'T', lyrics: 'short');
      expect(File(path).lengthSync(), size);
      t = await readAudioTags(path);
      expect([t.title, t.artist, t.album, t.lyrics], ['T', '新歌手', 'Old Album', 'short']);

      // 超出填充区时整体重写文件。
      final big = List.filled(3000, '歌').join();
      await writeAudioTags(path, lyrics: big);
      expect(File(path).lengthSync(), greaterThan(size));
      t = await readAudioTags(path);
      expect([t.title, t.artist, t.lyrics], ['T', '新歌手', big]);
      expect(_mp3Audio(_bytes(path)), audio);
      expect(await _decodedMd5(path), md5);

      // 传空字符串表示删除该字段。
      await writeAudioTags(path, album: '', lyrics: '');
      t = await readAudioTags(path);
      expect([t.title, t.album, t.lyrics], ['T', '', '']);
    });

    test('picture replace and remove', () async {
      final path = await _ffmpeg('mp3', ['-c:a', 'libmp3lame', '-b:a', '64k']);
      final audio = _mp3Audio(_bytes(path));
      await writeAudioTags(path, picture: _png, title: 'x');
      await writeAudioTags(path, picture: _jpg);
      var t = await readAudioTags(path);
      expect(t.picture, _jpg);
      expect(t.pictureMime, 'image/jpeg');
      expect(t.title, 'x');
      await writeAudioTags(path, removePicture: true);
      t = await readAudioTags(path);
      expect(t.picture, isNull);
      expect(t.title, 'x');
      expect(_mp3Audio(_bytes(path)), audio);
    });

    test('updates an existing ID3v1 tag', () async {
      final path = await _ffmpeg('mp3', ['-c:a', 'libmp3lame', '-b:a', '64k', '-id3v2_version', '0']);
      final v1 = Uint8List(128)..setRange(0, 3, ascii.encode('TAG'));
      v1.setRange(3, 6, ascii.encode('old'));
      v1.setRange(93, 97, ascii.encode('2001'));
      File(path).writeAsBytesSync(v1, mode: FileMode.append);
      await writeAudioTags(path, title: 'A very long title that exceeds thirty bytes', artist: 'Me');
      final b = _bytes(path);
      final tail = b.sublist(b.length - 128);
      expect(ascii.decode(tail.sublist(3, 33)), 'A very long title that exceeds');
      expect(ascii.decode(tail.sublist(33, 35)), 'Me');
      expect(tail[35], 0);
      expect(ascii.decode(tail.sublist(93, 97)), '2001');
      expect((await readAudioTags(path)).title, 'A very long title that exceeds thirty bytes');
    });
  });

  group('FLAC', skip: _hasFfmpeg ? false : 'ffmpeg not available', () {
    test('edits vorbis comments and pictures, keeps audio frames', () async {
      final path = await _ffmpeg('flac', ['-c:a', 'flac', '-metadata', 'title=Old', '-metadata', 'artist=Singer']);
      final audio = _flacAudio(_bytes(path));
      final md5 = await _decodedMd5(path);
      final size = File(path).lengthSync();
      await writeAudioTags(path, title: '新标题', lyrics: lyric);
      var t = await readAudioTags(path);
      expect([t.title, t.artist, t.lyrics], ['新标题', 'Singer', lyric]);
      expect(File(path).lengthSync(), size, reason: 'fits into PADDING');

      await writeAudioTags(path, picture: _png);
      t = await readAudioTags(path);
      expect(t.picture, _png);
      expect(t.pictureMime, 'image/png');

      final big = _randomImage(64 * 1024);
      await writeAudioTags(path, picture: big, pictureMime: 'image/jpeg', album: 'Album');
      t = await readAudioTags(path);
      expect(t.picture, big);
      expect([t.title, t.artist, t.album], ['新标题', 'Singer', 'Album']);
      expect(File(path).lengthSync(), greaterThan(size));

      await writeAudioTags(path, removePicture: true, artist: '');
      t = await readAudioTags(path);
      expect(t.picture, isNull);
      expect(t.artist, '');
      expect(t.title, '新标题');
      expect(_flacAudio(_bytes(path)), audio);
      expect(await _decodedMd5(path), md5);
    });
  });

  group('MP4', skip: _hasFfmpeg ? false : 'ffmpeg not available', () {
    for (final faststart in [true, false]) {
      test('ilst edit with ${faststart ? 'moov before mdat (stco fix)' : 'moov at end'}', () async {
        final path = await _ffmpeg('m4a', [
          '-c:a', 'aac', '-b:a', '64k', '-metadata', 'title=Old', '-metadata', 'artist=Singer', //
          if (faststart) ...['-movflags', '+faststart'],
        ]);
        final before = _bytes(path);
        final boxes = _topBoxes(before).map((b) => b.$1).toList();
        expect(boxes.indexOf('moov') < boxes.indexOf('mdat'), faststart);
        final mdat = _mdat(before);
        final md5 = await _decodedMd5(path);

        final big = _randomImage(40 * 1024, png: true);
        await writeAudioTags(path, title: '标题', album: 'Album', lyrics: lyric, picture: big);
        var t = await readAudioTags(path);
        expect([t.title, t.artist, t.album, t.lyrics], ['标题', 'Singer', 'Album', lyric]);
        expect(t.picture, big);
        expect(t.pictureMime, 'image/png');
        expect(_mdat(_bytes(path)), mdat);
        expect(await _decodedMd5(path), md5);

        // 标签变小时，空出的部分并入 free 填充，文件大小不变。
        final size = File(path).lengthSync();
        await writeAudioTags(path, picture: _jpg);
        expect(File(path).lengthSync(), size);
        t = await readAudioTags(path);
        expect(t.picture, _jpg);
        expect(t.pictureMime, 'image/jpeg');
        expect(await _decodedMd5(path), md5);

        await writeAudioTags(path, removePicture: true, lyrics: '', artist: '新歌手');
        t = await readAudioTags(path);
        expect([t.title, t.artist, t.lyrics], ['标题', '新歌手', '']);
        expect(t.picture, isNull);
        expect(_mdat(_bytes(path)), mdat);
        expect(await _decodedMd5(path), md5);
      });
    }

    test('adds ilst to a file without metadata', () async {
      final path = await _ffmpeg('m4a', ['-c:a', 'aac', '-map_metadata', '-1', '-fflags', '+bitexact', '-movflags', '+faststart']);
      final md5 = await _decodedMd5(path);
      await writeAudioTags(path, title: 'T', artist: 'A');
      final t = await readAudioTags(path);
      expect([t.title, t.artist], ['T', 'A']);
      expect(await _decodedMd5(path), md5);
    });
  });

  group('Ogg', skip: _hasFfmpeg ? false : 'ffmpeg not available', () {
    for (final (name, codec, headers) in [('Vorbis', 'libvorbis', 3), ('Opus', 'libopus', 2)]) {
      test(name, () async {
        final path = await _ffmpeg(name == 'Opus' ? 'opus' : 'ogg', ['-c:a', codec, '-metadata', 'title=Old', '-metadata', 'album=Alb']);
        final (pages0, audio) = _checkOgg(_bytes(path), skipPackets: headers);
        final md5 = await _decodedMd5(path);

        await writeAudioTags(path, artist: '歌手', lyrics: lyric);
        var t = await readAudioTags(path);
        expect([t.title, t.artist, t.album, t.lyrics], ['Old', '歌手', 'Alb', lyric]);
        expect(_checkOgg(_bytes(path), skipPackets: headers).$2, audio);

        // 大封面让注释头跨越多页，其后所有页的序号要整体后移。
        final big = _randomImage(150 * 1024);
        await writeAudioTags(path, picture: big, title: '新');
        t = await readAudioTags(path);
        expect(t.picture, big);
        expect([t.title, t.artist], ['新', '歌手']);
        final (pages1, audio1) = _checkOgg(_bytes(path), skipPackets: headers);
        expect(pages1, greaterThan(pages0));
        expect(audio1, audio);
        expect(await _decodedMd5(path), md5);

        await writeAudioTags(path, picture: _png);
        expect((await readAudioTags(path)).picture, _png);
        await writeAudioTags(path, removePicture: true);
        t = await readAudioTags(path);
        expect(t.picture, isNull);
        expect(t.title, '新');
        final (pages2, audio2) = _checkOgg(_bytes(path), skipPackets: headers);
        expect(pages2, pages0);
        expect(audio2, audio);
        expect(await _decodedMd5(path), md5);
      });
    }
  });

  test('unsupported formats throw UnsupportedError', skip: _hasFfmpeg ? false : 'ffmpeg not available', () async {
    final path = await _ffmpeg('wav', []);
    expect(() => writeAudioTags(path, title: 'x'), throwsUnsupportedError);
  });
}
