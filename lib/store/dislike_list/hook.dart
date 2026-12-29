import 'package:flutter/widgets.dart';

import '../../utils/hooks.dart';
import 'event.dart';
import 'state.dart';

/// 当前「不喜欢」规则总数（歌名、歌手、歌名+歌手三类之和）。
int getRuleNum() => state.dislikeInfo.musicNames.length + state.dislikeInfo.singerNames.length + state.dislikeInfo.names.length;

/// 规则变化时以最新的规则数重建。
class RuleNumBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, int num) builder;
  const RuleNumBuilder({super.key, required this.builder});

  @override
  Widget build(BuildContext context) => EventValueBuilder<int>(event: event, eventName: 'dislike_changed', getValue: getRuleNum, builder: builder);
}
