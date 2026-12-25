import 'package:flutter/widgets.dart';

import '../../../event/state_event.dart';
import '../../../store/common/state.dart';
import '../views/leaderboard/index.dart';
import '../views/mylist/index.dart';
import '../views/search/index.dart';
import '../views/setting/index.dart';
import '../views/song_list/index.dart';
import '../../../utils/frame.dart';
import '../../../theme/tokens/tokens.dart';

/// 首页的当前分页：随 navActiveIdUpdated 事件切换到首页歌单、排行榜、收藏、设置或搜索，切换时淡入。
///
/// 手机横竖屏与桌面端共用。未知的导航 id 显示搜索页。
class Main extends StatefulWidget {
  const Main({super.key});
  @override
  State<Main> createState() => _MainState();
}

class _MainState extends State<Main> {
  String _id = commonState.navActiveId;

  void _handleUpdate(String id) {
    requestAnimationFrame(() {
      if (mounted) setState(() => _id = id);
    });
  }

  @override
  void initState() {
    super.initState();
    stateEvent.on('navActiveIdUpdated', _handleUpdate);
  }

  @override
  void dispose() {
    stateEvent.off('navActiveIdUpdated', _handleUpdate);
    super.dispose();
  }

  Widget _page() {
    switch (_id) {
      case 'nav_songlist':
        return const SongList(key: ValueKey('nav_songlist'));
      case 'nav_top':
        return const Leaderboard(key: ValueKey('nav_top'));
      case 'nav_love':
        return const Mylist(key: ValueKey('nav_love'));
      case 'nav_setting':
        return const Setting(key: ValueKey('nav_setting'));
      case 'nav_search':
      default:
        return const Search(key: ValueKey('nav_search'));
    }
  }

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        key: ValueKey(_id),
        tween: Tween(begin: 0, end: 1),
        duration: MuseloMotion.of(context, MuseloMotion.fast),
        curve: MuseloMotion.standardCurve,
        builder: (context, v, child) => Opacity(opacity: v, child: child),
        child: _page(),
      );
}
