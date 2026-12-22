import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../../../../../components/ios/ios_pull_down_menu.dart' show iosMenuAnchorOf;
import '../../../../../../components/ios/ios_tab_header.dart';
import '../../../../../../components/ios/ios_theme.dart';
import '../../../../../../lang/i18n.dart';
import '../../../../../../theme/theme.dart';
import '../../../../../../theme/tokens/tokens.dart';
import '../../../../../../utils/pixel_ratio.dart';

/// 排行榜图标块（与「我的列表」图标块同一套尺寸与圆角）。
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

class ActiveListName extends StatefulWidget {
  final VoidCallback onShowBound;
  final VoidCallback onPlay;
  /// 「⋯」：参数是顶栏尾部「⋯」所在处的屏幕矩形，下拉菜单从它下方展开。
  final void Function(Rect? anchor) onMore;
  const ActiveListName({super.key, required this.onShowBound, required this.onPlay, required this.onMore});
  @override
  State<ActiveListName> createState() => ActiveListNameState();
}

/// 排行榜顶栏：榜单名作大标题（轻点打开全部榜单），右侧播放全部与更多。
class ActiveListNameState extends State<ActiveListName> {
  final _headerKey = GlobalKey();
  String _name = '';

  Rect? _menuAnchor() {
    final ctx = _headerKey.currentContext;
    final r = ctx == null ? null : iosMenuAnchorOf(ctx);
    if (r == null) return null;
    return Rect.fromLTRB(r.right - IosMetrics.touchTarget - MuseloSpace.sm, r.top, r.right - MuseloSpace.sm, r.bottom);
  }
  void setBound(String id, String name) {
    if (mounted) setState(() => _name = name);
  }

  @override
  Widget build(BuildContext context) => IosTabHeader(
        key: _headerKey,
        // 榜单列表还没取到时先显示「排行榜」
        title: _name.isEmpty ? context.t('nav_top') : _name,
        semanticLabel: '${context.t('leaderboard_all_boards')}: ${_name.isEmpty ? context.t('nav_top') : _name}',
        onTitlePress: widget.onShowBound,
        tile: const ChartIconTile(),
        actions: [
          IosHeaderAction(CupertinoIcons.play_fill, context.t('play_all'), widget.onPlay),
          IosHeaderAction(CupertinoIcons.ellipsis, context.t('list_more'), () => widget.onMore(_menuAnchor())),
        ],
      );
}
