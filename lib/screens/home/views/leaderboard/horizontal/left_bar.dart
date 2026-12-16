import 'dart:math' as math;

import '../../../../../components/common/view_border.dart';
import 'package:flutter/widgets.dart';

import '../../../../../components/source_selector.dart';
import '../../../../../core/leaderboard.dart';
import '../../../../../theme/theme.dart';
import '../../../../../utils/pixel_ratio.dart';
import '../boards_list/index.dart';
import '../list_action.dart';
import '../../../../../utils/frame.dart';
import '../../../../../theme/tokens/tokens.dart';

class LeftBar extends StatefulWidget {
  final void Function(String source, String id) onChangeList;
  /// Width of the parent row; the bar takes 26% of it, clamped to 110–180.
  final double? parentWidth;
  const LeftBar({super.key, required this.onChangeList, this.parentWidth});
  @override
  State<LeftBar> createState() => LeftBarState();
}

class LeftBarState extends State<LeftBar> {
  final _sourceKey = GlobalKey<SourceSelectorState>();
  final _boardsKey = GlobalKey<BoardsListState>();
  String _source = 'kw';

  void setBound(String source, String listId) {
    _source = source;
    _sourceKey.currentState?.setSourceList(leaderboardState.sources, source);
    getBoardsList(source).then((list) => _boardsKey.currentState?.setList(list, listId));
  }

  void _onSourceChange(String source, void Function(String, String) onChangeList) {
    _source = source;
    getBoardsList(source).then((list) {
      final id = list[0]['id'].toString();
      requestAnimationFrame(() {
        _boardsKey.currentState?.setList(list, id);
        requestAnimationFrame(() => onChangeList(source, id));
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final parent = widget.parentWidth;
    final w = (parent != null && parent.isFinite ? parent : MediaQuery.of(context).size.width) * 0.26;
    final width = math.max(scaleSizeW(110), math.min(w, 180.0));
    final onChangeList = widget.onChangeList;
    return Container(
      width: width,
      decoration: BoxDecoration(border: MuseloViewBorder(density: View.of(context).devicePixelRatio, right: BorderSide(color: context.theme.tokens.separator, width: 0.4))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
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
