import 'package:flutter/widgets.dart';

import '../../lang/i18n.dart';
import '../../theme/theme.dart';
import 'loading.dart';
import '../../theme/tokens/tokens.dart';

/// 铺满父级 Stack 的加载遮罩（背景色 + 「加载中」指示），显示 200ms 淡入、隐藏 300ms 淡出。
/// 可通过 [visible] 声明式控制，也可调用 [MuseloLoadingMaskState.setVisible]；[visible] 为 null 时只受后者控制。
class MuseloLoadingMask extends StatefulWidget {
  final bool? visible;
  const MuseloLoadingMask({super.key, this.visible});
  @override
  State<MuseloLoadingMask> createState() => MuseloLoadingMaskState();
}

class MuseloLoadingMaskState extends State<MuseloLoadingMask> with SingleTickerProviderStateMixin {
  late final AnimationController _fade;
  bool _maskVisible = false;
  bool _target = false;

  void setVisible(bool visible) {
    if (_target == visible) return;
    _target = visible;
    if (visible) {
      setState(() => _maskVisible = true);
      _fade.forward();
    } else {
      _fade.reverse().then((_) {
        if (mounted && !_target) setState(() => _maskVisible = false);
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _fade = AnimationController(vsync: this, duration: const Duration(milliseconds: 200), reverseDuration: const Duration(milliseconds: 300));
    if (widget.visible == true) {
      _target = true;
      _maskVisible = true;
      _fade.value = 1;
    }
  }

  @override
  void didUpdateWidget(covariant MuseloLoadingMask oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible != null && widget.visible != oldWidget.visible) setVisible(widget.visible!);
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_maskVisible) return const SizedBox.shrink();
    return Positioned.fill(
      child: FadeTransition(
        opacity: _fade,
        child: ColoredBox(
          color: context.theme.tokens.background,
          child: Center(child: MuseloLoading(size: 25, label: context.t('list_loading'))),
        ),
      ),
    );
  }
}
