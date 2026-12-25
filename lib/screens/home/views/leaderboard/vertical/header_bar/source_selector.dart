import 'package:flutter/widgets.dart';

import '../../../../../../components/ios/ios_chip.dart';
import '../../../../../../components/ios/ios_theme.dart';
import '../../../../../../components/source_selector.dart' show SourceNameTypeBuilder;
import '../../../../../../lang/i18n.dart';
import '../../../../../../store/leaderboard/state.dart';
import '../../../../../../theme/tokens/tokens.dart';
import '../../../../../../utils/pixel_ratio.dart';

/// 竖屏排行榜的平台选择条：横向滚动的平台胶囊，点选其他平台时回调 [onSourceChange]。
class LeaderboardSourceSelector extends StatefulWidget {
  final void Function(String source) onSourceChange;
  const LeaderboardSourceSelector({super.key, required this.onSourceChange});
  @override
  State<LeaderboardSourceSelector> createState() => LeaderboardSourceSelectorState();
}

class LeaderboardSourceSelectorState extends State<LeaderboardSourceSelector> {
  List<String> _list = [];
  String _source = '';

  /// 设置选中的平台，同时刷新可选平台列表。
  void setSource(String source) {
    if (mounted) {
      setState(() {
        _list = [...leaderboardState.sources];
        _source = source;
      });
    }
  }

  void _select(String s) {
    if (s == _source) return;
    IosHaptics.selection();
    setState(() => _source = s);
    widget.onSourceChange(s);
  }

  @override
  Widget build(BuildContext context) {
    final h = scaleSizeH(32);
    return SourceNameTypeBuilder(
      builder: (context, nameType) => SizedBox(
        height: h + MuseloSpace.sm * 2,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.symmetric(horizontal: IosMetrics.groupInset, vertical: MuseloSpace.sm),
          itemCount: _list.length,
          separatorBuilder: (_, _) => SizedBox(width: MuseloSpace.sm),
          itemBuilder: (context, i) {
            final s = _list[i];
            final active = s == _source;
            return IosChip(label: context.t('source_${nameType}_$s'), active: active, onPress: () => _select(s));
          },
        ),
      ),
    );
  }
}
