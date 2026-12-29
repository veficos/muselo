import 'package:flutter/widgets.dart';

import '../../../../../components/source_selector.dart' as common;
import '../../../../../store/songlist/state.dart';

/// 歌单顶栏的平台选择器（作为大标题显示），可选平台跟随 songlistState 更新。
class SonglistSourceSelector extends StatefulWidget {
  final void Function(String source) onSourceChange;
  const SonglistSourceSelector({super.key, required this.onSourceChange});
  @override
  State<SonglistSourceSelector> createState() => SonglistSourceSelectorState();
}

class SonglistSourceSelectorState extends State<SonglistSourceSelector> {
  final _key = GlobalKey<common.SourceSelectorState>();
  String? _source;

  void setSource(String source) {
    _source = source;
    _apply();
  }

  /// 可选平台随平台源变化；尚未设置当前平台时不更新。
  void _apply() {
    if (_source != null) _key.currentState?.setSourceList([...songlistState.sources], _source);
  }

  @override
  void initState() {
    super.initState();
    songlistState.addListener(_apply);
  }

  @override
  void dispose() {
    songlistState.removeListener(_apply);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => common.SourceSelector(key: _key, onSourceChange: widget.onSourceChange, title: true);
}
