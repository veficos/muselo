import 'package:flutter/widgets.dart';

import 'music_add_modal.dart';
import '../../utils/frame.dart';

export 'music_add_modal.dart' show MusicAddSelectInfo;

/// 「添加到列表 / 移动到列表」单曲 sheet 的懒加载外壳：首次调用 [MusicAddModalState.show] 时才挂载真正的视图。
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
