import 'dart:convert';

import '../../legacy_json.dart';
import '../../legacy_string.dart' show legacyDecodeURIComponent;

import '../../crypto_utils.dart' show aesEncryptSync, aesDecryptSync, AesMode;
import '../utils.dart' show toMD5;
import 'js_compat.dart';

export 'decode_lyric.dart' show decodeLyric;

final _objStr2JSONRxp = RegExp(
  r"""('(?=(,\s*')))|('(?=:))|((?<=([:,]\s*))')|((?<={)')|('(?=}))""",
);

dynamic objStr2JSON(String str) {
  return legacyJsonDecode(str.replaceAll(_objStr2JSONRxp, '"'));
}

String formatSinger(String rawData) => rawData.replaceAll('&', '、');

/// N_MINFO 里一条音质信息：level、bitrate、format、size。
final kwMInfoRxp = RegExp(
  r'level:(\w+),bitrate:(\d+),format:(\w+),size:([\w.]+)',
);

const _kwBitrateTypes = {'4000': 'flac24bit', '2000': 'flac', '320': '320k', '128': '128k'};

/// 按码率登记一种音质：[types] 追加 {type, size}，[types0] 记 type → {size}。未知码率忽略。
void kwAddQualityType(
  List<Map<String, dynamic>> types,
  Map<String, dynamic> types0,
  String? bitrate,
  dynamic size,
  dynamic mapSize,
) {
  final type = _kwBitrateTypes[bitrate];
  if (type == null) return;
  types.add({'type': type, 'size': size});
  types0[type] = {'size': mapSize};
}

class _WordInfo {
  int startTime;
  int endTime;
  String timeStr;
  String? newTimeStr;
  _WordInfo(this.startTime, this.endTime, this.timeStr);
}

/// 对应 lrcTools（JS 中通过 Object.create(this) 为每次 parse 创建独立状态）
class LrcTools {
  static final rxps = (
    wordLine: RegExp(r'^(\[\d{1,2}:.*\d{1,4}\])\s*(\S+(?:\s+\S+)*)?\s*'),
    tagLine: RegExp(
      r'\[(ver|ti|ar|al|offset|by|kuwo):\s*(\S+(?:\s+\S+)*)\s*\]',
    ),
    wordTimeAll: RegExp(r'<(-?\d+),(-?\d+)(?:,-?\d+)?>'),
    wordTime: RegExp(r'<(-?\d+),(-?\d+)(?:,-?\d+)?>'),
  );

  /// null 表示 NaN
  int? offset = 1;
  int? offset2 = 1;
  bool isOK = false;
  List<String> lines = [];
  List<String> tags = [];

  _WordInfo getWordInfo(String str, String str2, _WordInfo? prevWord) {
    final offset = int.parse(str);
    final offset2 = int.parse(str2);
    final startTime = ((offset + offset2) / (this.offset! * 2))
        .abs()
        .truncate();
    final endTime =
        ((offset - offset2) / (this.offset2! * 2)).abs().truncate() + startTime;
    if (prevWord != null) {
      if (startTime < prevWord.endTime) {
        prevWord.endTime = startTime;
        if (prevWord.startTime > prevWord.endTime) {
          prevWord.startTime = prevWord.endTime;
        }

        prevWord.newTimeStr =
            '<${prevWord.startTime},${prevWord.endTime - prevWord.startTime}>';
      }
    }
    return _WordInfo(startTime, endTime, '<$startTime,${endTime - startTime}>');
  }

  void parseLine(String line) {
    if (line.length < 6) return;
    var result = rxps.wordLine.firstMatch(line);
    if (result != null) {
      final time = result.group(1)!;
      var words = result.group(2) ?? '';
      final wordTimes = rxps.wordTimeAll
          .allMatches(words)
          .map((m) => m.group(0)!)
          .toList();
      if (wordTimes.isEmpty) return;
      _WordInfo? preTimeInfo;
      for (final timeStr in wordTimes) {
        final result = rxps.wordTime.firstMatch(timeStr)!;
        final wordInfo = getWordInfo(
          result.group(1)!,
          result.group(2)!,
          preTimeInfo,
        );
        words = words.replaceFirst(timeStr, wordInfo.timeStr);
        if (preTimeInfo?.newTimeStr != null &&
            preTimeInfo!.newTimeStr!.isNotEmpty) {
          words = words.replaceFirst(
            preTimeInfo.timeStr,
            preTimeInfo.newTimeStr!,
          );
        }
        preTimeInfo = wordInfo;
      }
      lines.add(time + words);
      return;
    }
    result = rxps.tagLine.firstMatch(line);
    if (result == null) return;
    if (result.group(1) == 'kuwo') {
      var content = result.group(2);
      if (content != null && content.contains('][')) {
        content = content.substring(0, content.indexOf(']['));
      }
      final valueOf = jsParseInt(content, 8);
      offset = valueOf == null ? null : valueOf ~/ 10;
      offset2 = valueOf == null ? null : (valueOf % 10).truncate();
      if (offset == 0 || offset == null || offset2 == 0 || offset2 == null) {
        isOK = false;
      }
    } else {
      tags.add(line);
    }
  }

  static String parse(String lrc) {
    final lines = lrc.split(RegExp(r'\r\n|\r|\n'));
    final tools = LrcTools();
    tools.isOK = true;
    tools.offset = 1;
    tools.offset2 = 1;
    tools.lines = [];
    tools.tags = [];

    for (final line in lines) {
      if (!tools.isOK) throw Exception('failed');
      tools.parseLine(line);
    }
    if (tools.lines.isEmpty) return '';
    var lrcs = tools.lines.join('\n');
    if (tools.tags.isNotEmpty) lrcs = '${tools.tags.join('\n')}\n$lrcs';
    return lrcs;
  }
}

class _WbdCrypto {
  final aesKey = 'cFcnPcf6Kb85RC1y3V6M5A==';
  final aesIv = '';
  final appId = 'y67sprxhhpws';

  dynamic decodeData(String base64Result) {
    final data = legacyDecodeURIComponent(base64Result);
    return legacyJsonDecode(
      aesDecryptSync(data, aesKey, aesIv, AesMode.ecb128NoPadding),
    );
  }

  String createSign(String data, int time) {
    final str = '$appId$data$time';
    return toMD5(str).toUpperCase();
  }

  String buildParam(Map<String, dynamic> jsonData) {
    final data = base64.encode(utf8.encode(legacyJsonEncode(jsonData)));
    final time = DateTime.now().millisecondsSinceEpoch;

    final encodeData = aesEncryptSync(
      data,
      aesKey,
      aesIv,
      AesMode.ecb128NoPadding,
    );
    final sign = createSign(encodeData, time);

    return 'data=${Uri.encodeComponent(encodeData)}&time=$time&appId=$appId&sign=$sign';
  }
}

final wbdCrypto = _WbdCrypto();
