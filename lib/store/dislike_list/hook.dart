import 'package:flutter/widgets.dart';

import '../../utils/hooks.dart';
import 'event.dart';
import 'state.dart';

int getRuleNum() => state.dislikeInfo.musicNames.length + state.dislikeInfo.singerNames.length + state.dislikeInfo.names.length;

/// 对应 useRuleNum：规则数量变化时重建
class RuleNumBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, int num) builder;
  const RuleNumBuilder({super.key, required this.builder});

  @override
  Widget build(BuildContext context) => EventValueBuilder<int>(event: event, eventName: 'dislike_changed', getValue: getRuleNum, builder: builder);
}
