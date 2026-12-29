import 'package:flutter/widgets.dart';

import 'choose_path/index.dart';
import '../../utils/frame.dart';

export 'choose_path/index.dart' show ReadOptions;

/// 文件 / 目录选择的宿主组件：首次调用 [MuseloFileSelectState.show] 时才挂载 [MuseloChoosePath]。
class MuseloFileSelect extends StatefulWidget {
  const MuseloFileSelect({super.key});
  @override
  State<MuseloFileSelect> createState() => MuseloFileSelectState();
}

class MuseloFileSelectState extends State<MuseloFileSelect> {
  bool _visible = false;
  bool _renderedVisible = false;
  final _choosePathKey = GlobalKey<MuseloChoosePathState>();
  static void _ignoreSelection(String path) {}
  void Function(String path) _onSelect = _ignoreSelection;

  /// 返回一个发起选择的函数，选定后回调 onSelect。
  /// 若选择器尚未挂载，先挂载，等下一帧挂载完成后再发起；挂载状态在 getter 被读取时就已确定。
  void Function(ReadOptions options, void Function(String path)? onSelect)
  get show {
    final visible = _renderedVisible;
    return (options, onSelect) {
      _onSelect = onSelect ?? _ignoreSelection;
      if (visible) {
        _choosePathKey.currentState?.show(options);
      } else {
        if (mounted && !_visible) setState(() => _visible = true);
        requestAnimationFrameWhenMounted(_choosePathKey, () => _choosePathKey.currentState?.show(options));
      }
    };
  }

  @override
  Widget build(BuildContext context) {
    _renderedVisible = _visible;
    return _visible
        ? MuseloChoosePath(key: _choosePathKey, onConfirm: _onSelect)
        : const SizedBox.shrink();
  }
}
