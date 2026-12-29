import 'package:flutter/widgets.dart';

import '../../../../utils/hooks/index.dart';
import '../../components/platform_source_empty.dart' show PlatformSourceGate;
import 'horizontal/index.dart';
import 'vertical/index.dart';

/// 排行榜标签页，按屏幕方向选择横屏或竖屏布局。
///
/// 榜单来自平台源，没有平台源时显示「还没有平台源」的空状态（标签照常保留）。
class Leaderboard extends StatelessWidget {
  const Leaderboard({super.key});
  @override
  Widget build(BuildContext context) => PlatformSourceGate(
        navId: 'nav_top',
        child: HorizontalModeBuilder(builder: (context, h) => h ? const LeaderboardHorizontal() : const LeaderboardVertical()),
      );
}
