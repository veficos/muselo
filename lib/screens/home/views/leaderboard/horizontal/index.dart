import 'package:flutter/widgets.dart';
import '../../../../../components/ios/ios_tab_header.dart';
import '../../../../../components/source_selector.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../utils/platform_features.dart' show isDesktopPlatform;

import '../../../../../utils/data.dart';
import '../../../../../core/leaderboard.dart' show resolveLeaderboardSetting;
import '../music_list.dart';
import 'left_bar.dart';

/// 横屏和桌面端的排行榜布局：左侧榜单栏，右侧歌曲列表。
///
/// 打开时恢复上次的平台与榜单；切换榜单后保存为新的设置。
class LeaderboardHorizontal extends StatefulWidget {
  const LeaderboardHorizontal({super.key});
  @override
  State<LeaderboardHorizontal> createState() => _LeaderboardHorizontalState();
}

class _LeaderboardHorizontalState extends State<LeaderboardHorizontal> {
  final _leftBarKey = GlobalKey<LeftBarState>();
  final _musicListKey = GlobalKey<LeaderboardMusicListState>();

  void _handleChangeBound(String source, String id) {
    _musicListKey.currentState?.loadList(source, id);
    saveLeaderboardSetting({'source': source, 'boardId': id});
  }

  @override
  void initState() {
    super.initState();
    resolveLeaderboardSetting().then((s) {
      if (!mounted || s == null) return;
      final (:source, :boardId) = s;
      _leftBarKey.currentState?.setBound(source, boardId);
      _musicListKey.currentState?.loadList(source, boardId);
    });
  }

  final _sourceKey = GlobalKey<SourceSelectorState>();

  @override
  Widget build(BuildContext context) {
    final body = LayoutBuilder(
      builder: (context, constraints) => Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        LeftBar(
          key: _leftBarKey,
          onChangeList: _handleChangeBound,
          parentWidth: constraints.maxWidth,
          sourceKey: isDesktopPlatform ? _sourceKey : null,
        ),
        Expanded(child: LeaderboardMusicList(key: _musicListKey)),
      ]),
    );
    if (!isDesktopPlatform) return body;
    // 桌面端：与其他页面一致的大标题栏，平台选择放在右侧；下面是榜单栏和歌曲表格。
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      IosTabHeader(
        title: context.t('nav_top'),
        semanticLabel: context.t('nav_top'),
        trailing: SourceSelector(key: _sourceKey, onSourceChange: (s) => _leftBarKey.currentState?.changeSource(s)),
      ),
      Expanded(child: body),
    ]);
  }
}
