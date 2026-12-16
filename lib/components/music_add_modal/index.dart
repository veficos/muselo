import 'package:flutter/widgets.dart';

import 'music_add_modal.dart';
import '../../utils/frame.dart';

export 'music_add_modal.dart' show MusicAddSelectInfo;

class MusicAddModal extends StatefulWidget {
  final VoidCallback? onAdded;
  const MusicAddModal({super.key, this.onAdded});
  @override
  State<MusicAddModal> createState() => MusicAddModalState();
}

class MusicAddModalState extends State<MusicAddModal> {
  final _modalKey = GlobalKey<MusicAddModalViewState>();
  bool _visible = false;

  void show(MusicAddSelectInfo info) {
    if (_visible) {
      _modalKey.currentState?.show(info);
    } else {
      setState(() => _visible = true);
      requestAnimationFrameWhenMounted(_modalKey, () => _modalKey.currentState?.show(info));
    }
  }

  @override
  Widget build(BuildContext context) => _visible ? MusicAddModalView(key: _modalKey, onAdded: widget.onAdded) : const SizedBox.shrink();
}
