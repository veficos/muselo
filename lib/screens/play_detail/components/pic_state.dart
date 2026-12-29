import 'package:flutter/widgets.dart';

import '../../../components/common/image.dart';
import '../../../components/player/player_bar/components/pic.dart' show playDetailPicHeroTag;
import '../../../config/legacy_values.dart' show legacyTruthy;
import '../../../event/state_event.dart';
import '../../../navigation/navigation.dart' as navigations;
import '../../../store/player/state.dart';
import '../../../store/common/state.dart';
import '../../../theme/tokens/tokens.dart';

/// 播放详情页封面，与迷你播放器封面共享 Hero 动画。
///
/// 页面入场转场完成前不加阴影，也不跟随切歌更新图片，避免 Hero 飞行过程中图片或装饰突变；
/// 页面出现（[navigations.onNavigationComponentDidAppear]）后再同步为当前歌曲封面。
class PlayDetailPic extends StatefulWidget {
  final String componentId;
  final double imgWidth;
  const PlayDetailPic({super.key, required this.componentId, required this.imgWidth});
  @override
  State<PlayDetailPic> createState() => _PlayDetailPicState();
}

class _PlayDetailPicState extends State<PlayDetailPic> {
  // 播放详情页已登记过组件 id 说明页面早已显示（例如重建），无需再等入场。
  late bool _animated = legacyTruthy(commonState.componentIds['playDetail']);
  late String? _pic = playerState.musicInfo['pic'] as String?;
  void Function()? _cancel;

  void _setAnimated() {
    if (!mounted || _animated) return;
    setState(() {
      _animated = true;
      _pic = playerState.musicInfo['pic'] as String?;
    });
  }

  @override
  void didUpdateWidget(covariant PlayDetailPic oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.componentId != widget.componentId) {
      _cancel?.call();
      _cancel = navigations.onNavigationComponentDidAppear(widget.componentId, _setAnimated);
    }
  }

  void _handleMusicInfoChanged([dynamic _]) {
    if (!mounted || !_animated) return;
    final pic = playerState.musicInfo['pic'] as String?;
    if (pic != _pic) setState(() => _pic = pic);
  }

  @override
  void initState() {
    super.initState();
    _cancel = navigations.onNavigationComponentDidAppear(widget.componentId, _setAnimated);
    stateEvent.on('playerMusicInfoChanged', _handleMusicInfoChanged);
  }

  @override
  void dispose() {
    _cancel?.call();
    stateEvent.off('playerMusicInfoChanged', _handleMusicInfoChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(MuseloRadius.scaled(widget.imgWidth * 0.08));
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: _animated
            ? [BoxShadow(color: context.colors.artworkShadow, offset: const Offset(0, 14), blurRadius: 36)]
            : null,
      ),
      child: MuseloImage(
        url: _pic,
        width: widget.imgWidth,
        height: widget.imgWidth,
        borderRadius: radius,
        heroTag: playDetailPicHeroTag,
      ),
    );
  }
}
