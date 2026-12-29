import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../../../components/source_selector.dart';
import '../../../../../core/leaderboard.dart';
import '../../../../../theme/theme.dart';
import '../../../../../utils/pixel_ratio.dart';
import '../boards_list/index.dart';
import '../list_action.dart';
import '../../../../../utils/frame.dart';
import '../../../../../theme/tokens/tokens.dart';

/// 排行榜左栏：顶部平台选择，下面是该平台的榜单列表。切换平台时自动选中第一个榜单。
class LeftBar extends StatefulWidget {
  final void Function(String source, String id) onChangeList;

  /// 父级行的宽度；左栏取其 26%，下限为缩放后的 110，上限 180。为空或无限时用屏幕宽度计算。
  final double? parentWidth;

  /// 桌面端的平台选择放在页面标题栏里，由外部传入它的 key，左栏只列榜单。
  final GlobalKey<SourceSelectorState>? sourceKey;
  const LeftBar({super.key, required this.onChangeList, this.parentWidth, this.sourceKey});
  @override
  State<LeftBar> createState() => LeftBarState();
}

class LeftBarState extends State<LeftBar> {
  final _ownSourceKey = GlobalKey<SourceSelectorState>();
  GlobalKey<SourceSelectorState> get _sourceKey => widget.sourceKey ?? _ownSourceKey;

  /// 切换平台，由桌面标题栏里的平台选择调用。
  void changeSource(String source) => _onSourceChange(source, widget.onChangeList);
  final _boardsKey = GlobalKey<BoardsListState>();
  String _source = 'kw';

  /// 设置当前平台与选中榜单（用于恢复上次的选择），不触发 onChangeList。
  void setBound(String source, String listId) {
    _source = source;
    _sourceKey.currentState?.setSourceList([...leaderboardState.sources], source);
    getBoardsList(source).then((list) => _boardsKey.currentState?.setList(list, listId), onError: (Object _) {});
  }

  void _onSourceChange(String source, void Function(String, String) onChangeList) {
    _source = source;
    getBoardsList(source).then((list) {
      // 取回时已切到别的平台，或这个平台没有榜单，就不做任何事。
      if (!mounted || _source != source || list.isEmpty) return;
      final id = list[0]['id'].toString();
      requestAnimationFrame(() {
        _boardsKey.currentState?.setList(list, id);
        requestAnimationFrame(() => onChangeList(source, id));
      });
    }).catchError((Object _) {});
  }

  @override
  Widget build(BuildContext context) {
    final parent = widget.parentWidth;
    final w = (parent != null && parent.isFinite ? parent : MediaQuery.of(context).size.width) * 0.26;
    final width = math.max(scaleSizeW(110), math.min(w, 180.0));
    final onChangeList = widget.onChangeList;
    return Container(
      width: width,
      decoration: BoxDecoration(border: Border(right: BorderSide(color: context.theme.tokens.separator, width: 0.4))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (widget.sourceKey == null)
          SizedBox(height: scaleSizeH(52), child: SourceSelector(key: _sourceKey, onSourceChange: (source) => _onSourceChange(source, onChangeList))),
        Expanded(
          child: BoardsList(
            key: _boardsKey,
            onBoundChange: (id) => onChangeList(_source, id),
            onPlay: playBoard,
            onCollect: (id, name) => handleCollect(id, name, _source),
          ),
        ),
      ]),
    );
  }
}
