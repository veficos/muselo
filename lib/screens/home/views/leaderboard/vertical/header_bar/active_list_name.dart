import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../../../../../components/ios/ios_pull_down_menu.dart' show iosMenuAnchorOf;
import '../../../../../../components/ios/ios_tab_header.dart';
import '../../../../../../components/ios/ios_theme.dart';
import '../../../../../../lang/i18n.dart';
import '../../../../../../store/list/hook.dart';
import '../../../../../../theme/theme.dart';
import '../../../../../../theme/tokens/tokens.dart';
import '../../../../../../utils/pixel_ratio.dart';
import '../../list_action.dart' show findCollectedBoard;

/// 排行榜图标块，尺寸与圆角规则同「我的列表」图标块；[size] 为缩放前的边长。
class ChartIconTile extends StatelessWidget {
  final double size;
  const ChartIconTile({super.key, this.size = 32});
  @override
  Widget build(BuildContext context) {
    final tile = scaleSizeW(size);
    return Container(
      width: tile,
      height: tile,
      decoration: ShapeDecoration(
        color: context.theme.tokens.chart,
        shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(MuseloRadius.scaled(tile * 0.24))),
      ),
      child: Icon(CupertinoIcons.chart_bar_alt_fill, size: tile * 0.56, color: context.theme.tokens.onArtwork),
    );
  }
}

/// 排行榜顶栏：榜单名作大标题（轻点打开全部榜单），右侧为播放全部、收藏和更多。
class ActiveListName extends StatefulWidget {
  final VoidCallback onShowBound;
  final VoidCallback onPlay;

  /// 点「⋯」时调用，参数是顶栏尾部「⋯」所在位置的屏幕矩形，下拉菜单从它下方展开。
  final void Function(Rect? anchor) onMore;

  /// 收藏为列表（与歌单详情的 ♡ 一致）；已收藏时显示实心红心，再点为同步。
  final VoidCallback onCollect;
  const ActiveListName({super.key, required this.onShowBound, required this.onPlay, required this.onMore, required this.onCollect});
  @override
  State<ActiveListName> createState() => ActiveListNameState();
}

/// [ActiveListName] 的状态，父组件通过 [setBound] 更新当前榜单。
class ActiveListNameState extends State<ActiveListName> {
  final _headerKey = GlobalKey();
  String _name = '';
  String _id = '';

  // 顶栏行尾「⋯」按钮所在的矩形（按顶栏右端减去按钮尺寸推算）。
  Rect? _menuAnchor() {
    final ctx = _headerKey.currentContext;
    final r = ctx == null ? null : iosMenuAnchorOf(ctx);
    if (r == null) return null;
    return Rect.fromLTRB(r.right - IosMetrics.touchTarget - MuseloSpace.sm, r.top, r.right - MuseloSpace.sm, r.bottom);
  }
  void setBound(String id, String name) {
    if (mounted) {
      setState(() {
        _id = id;
        _name = name;
      });
    }
  }

  @override
  Widget build(BuildContext context) => MyListsBuilder(builder: (context, allList) => _header(context, allList));

  Widget _header(BuildContext context, List<Map<String, dynamic>> allList) {
    final collected = _id.isNotEmpty && findCollectedBoard(_id, allList) != null;
    return IosTabHeader(
        key: _headerKey,
        // 榜单列表还没取到时先显示「排行榜」。
        title: _name.isEmpty ? context.t('nav_top') : _name,
        semanticLabel: '${context.t('leaderboard_all_boards')}: ${_name.isEmpty ? context.t('nav_top') : _name}',
        onTitlePress: widget.onShowBound,
        tile: const ChartIconTile(),
        actions: [
          IosHeaderAction(CupertinoIcons.play_fill, context.t('play_all'), widget.onPlay),
          if (_id.isNotEmpty)
            IosHeaderAction(
              collected ? CupertinoIcons.heart_fill : CupertinoIcons.heart,
              context.t(collected ? 'collect_songlist_collected' : 'leaderboard_save_as_list'),
              widget.onCollect,
              color: collected ? context.theme.tokens.favorite : null,
            ),
          IosHeaderAction(CupertinoIcons.ellipsis, context.t('list_more'), () => widget.onMore(_menuAnchor())),
        ],
      );
  }
}
