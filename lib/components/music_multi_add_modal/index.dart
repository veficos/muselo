import 'package:flutter/widgets.dart';

import 'music_multi_add_modal.dart';
import '../../utils/frame.dart';

export 'music_multi_add_modal.dart' show MusicMultiAddSelectInfo;

class MusicMultiAddModal extends StatefulWidget {
  final VoidCallback? onAdded;
  const MusicMultiAddModal({super.key, this.onAdded});
  @override
  State<MusicMultiAddModal> createState() => MusicMultiAddModalState();
}

class MusicMultiAddModalState extends State<MusicMultiAddModal> {
  final _modalKey = GlobalKey<MusicMultiAddModalViewState>();
  bool _visible = false;

  void show(MusicMultiAddSelectInfo info) {
    if (_visible) {
      _modalKey.currentState?.show(info);
    } else {
      setState(() => _visible = true);
      requestAnimationFrameWhenMounted(_modalKey, () => _modalKey.currentState?.show(info));
    }
  }

  @override
  Widget build(BuildContext context) => _visible ? MusicMultiAddModalView(key: _modalKey, onAdded: widget.onAdded) : const SizedBox.shrink();
}
