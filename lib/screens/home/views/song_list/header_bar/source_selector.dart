import 'package:flutter/widgets.dart';

import '../../../../../components/source_selector.dart' as common;
import '../../../../../store/songlist/state.dart';

class SonglistSourceSelector extends StatefulWidget {
  final void Function(String source) onSourceChange;
  const SonglistSourceSelector({super.key, required this.onSourceChange});
  @override
  State<SonglistSourceSelector> createState() => SonglistSourceSelectorState();
}

class SonglistSourceSelectorState extends State<SonglistSourceSelector> {
  final _key = GlobalKey<common.SourceSelectorState>();
  void setSource(String source) => _key.currentState?.setSourceList(songlistState.sources, source);
  @override
  Widget build(BuildContext context) => common.SourceSelector(key: _key, onSourceChange: widget.onSourceChange, title: true);
}
