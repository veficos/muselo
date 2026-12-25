import '../config/constant.dart';
import 'data.dart';

/// 「不喜欢」规则的解析结果。规则文本每行一条：`歌名<分隔符>歌手`、只有歌名、或 `<分隔符>歌手`。
class DislikeInfo {
  /// 「歌名+歌手」组合规则（已规范化，以分隔符连接）。
  Set<String> names;

  /// 只按歌名屏蔽。
  Set<String> musicNames;

  /// 只按歌手屏蔽。
  Set<String> singerNames;

  /// 规范化、去重后的规则文本。
  String rules;
  DislikeInfo({
    Set<String>? names,
    Set<String>? musicNames,
    Set<String>? singerNames,
    this.rules = '',
  }) : names = names ?? <String>{},
       musicNames = musicNames ?? <String>{},
       singerNames = singerNames ?? <String>{};
}

final DislikeInfo _dislikeInfo = DislikeInfo();

/// 从存储读取规则并重新解析，返回共享的 [DislikeInfo] 实例。
Future<DislikeInfo> getDislikeInfo() async {
  _updateDislikeInfo(await getDislikeListRules());
  return _dislikeInfo;
}

// 与 JS String.prototype.trim 相同的空白字符集。
final _ruleWhitespace = RegExp(
  r'^[\u0009-\u000D\u0020\u00A0\u1680\u2000-\u200A\u2028\u2029\u202F\u205F\u3000\uFEFF]+|[\u0009-\u000D\u0020\u00A0\u1680\u2000-\u200A\u2028\u2029\u202F\u205F\u3000\uFEFF]+$',
);
String trimDislikeRules(String text) => text.replaceAll(_ruleWhitespace, '');

/// 规范化名称用于匹配：把名称里的分隔符换成别名字符、转小写并去首尾空白。
String normalizeDislikeName(String text) => trimDislikeRules(
  text.replaceAll(SplitChar.dislikeName, SplitChar.dislikeNameAlias).toLowerCase(),
);

void _updateDislikeInfo(String rules) {
  _dislikeInfo.names.clear();
  _dislikeInfo.musicNames.clear();
  _dislikeInfo.singerNames.clear();
  final list = <String>[];
  for (final item in rules.split('\n')) {
    if (item.isEmpty) continue;
    final parts = item.split(SplitChar.dislikeName);
    var name = parts[0];
    var singer = parts.length > 1 ? parts[1] : '';
    if (name.isNotEmpty) {
      name = normalizeDislikeName(name);
      if (singer.isNotEmpty) {
        singer = normalizeDislikeName(singer);
        final rule = '$name${SplitChar.dislikeName}$singer';
        _dislikeInfo.names.add(rule);
        list.add(rule);
      } else {
        _dislikeInfo.musicNames.add(name);
        list.add(name);
      }
    } else if (singer.isNotEmpty) {
      singer = normalizeDislikeName(singer);
      _dislikeInfo.singerNames.add(singer);
      list.add('${SplitChar.dislikeName}$singer');
    }
  }
  _dislikeInfo.rules = list.toSet().join('\n');
}

/// 追加歌曲规则；[infos] 每项为 {name, singer}。只改内存，持久化由调用方负责。
Future<DislikeInfo> addDislikeInfo(List<Map<String, dynamic>> infos) async {
  _updateDislikeInfo(
    '${_dislikeInfo.rules}\n${infos.map((info) => '${info['name'] ?? ''}${SplitChar.dislikeName}${info['singer'] ?? ''}').join('\n')}',
  );
  return _dislikeInfo;
}

/// 用 [rules] 整体替换规则。
Future<DislikeInfo> overwirteDislikeInfo(String rules) async {
  _updateDislikeInfo(rules);
  return _dislikeInfo;
}

Future<DislikeInfo> clearDislikeInfo() async {
  _updateDislikeInfo('');
  return _dislikeInfo;
}
