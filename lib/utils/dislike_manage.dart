import 'package:flutter/widgets.dart' show WidgetsBinding;
import '../config/constant.dart';
import 'string_case.dart';
import 'data.dart';

/// Muselo.Dislike.DislikeInfo
class DislikeInfo {
  Set<String> names;
  Set<String> musicNames;
  Set<String> singerNames;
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

Future<DislikeInfo> getDislikeInfo() async {
  _updateDislikeInfo(await getDislikeListRules());
  return _dislikeInfo;
}

final _ruleWhitespace = RegExp(
  r'^[\u0009-\u000D\u0020\u00A0\u1680\u2000-\u200A\u2028\u2029\u202F\u205F\u3000\uFEFF]+|[\u0009-\u000D\u0020\u00A0\u1680\u2000-\u200A\u2028\u2029\u202F\u205F\u3000\uFEFF]+$',
);
String trimDislikeRules(String text) => text.replaceAll(_ruleWhitespace, '');

String normalizeDislikeName(String text) => trimDislikeRules(
  localeLowerCase(
    text.replaceAll(SplitChar.dislikeName, SplitChar.dislikeNameAlias),
    WidgetsBinding.instance.platformDispatcher.locale.languageCode,
  ),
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

/// infos: Muselo.Dislike.DislikeMusicInfo[] => [{name, singer}]
Future<DislikeInfo> addDislikeInfo(List<Map<String, dynamic>> infos) async {
  _updateDislikeInfo(
    '${_dislikeInfo.rules}\n${infos.map((info) => '${info['name'] ?? ''}${SplitChar.dislikeName}${info['singer'] ?? ''}').join('\n')}',
  );
  return _dislikeInfo;
}

Future<DislikeInfo> overwirteDislikeInfo(String rules) async {
  _updateDislikeInfo(rules);
  return _dislikeInfo;
}

Future<DislikeInfo> clearDislikeInfo() async {
  _updateDislikeInfo('');
  return _dislikeInfo;
}
