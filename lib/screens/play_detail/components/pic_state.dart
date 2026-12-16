import 'package:flutter/widgets.dart';

import '../../../components/common/image.dart';
import '../../../components/player/player_bar/components/pic.dart' show playDetailPicHeroTag;
import '../../../config/legacy_values.dart' show legacyTruthy;
import '../../../event/state_event.dart';
import '../../../navigation/navigation.dart' as navigations;
import '../../../store/player/state.dart';
import '../../../store/common/state.dart';
import '../../../theme/tokens/tokens.dart';

class PlayDetailPic extends StatefulWidget {
  final String componentId;
  final double imgWidth;
  const PlayDetailPic({super.key, required this.componentId, required this.imgWidth});
  @override
  State<PlayDetailPic> createState() => _PlayDetailPicState();
}

class _PlayDetailPicState extends State<PlayDetailPic> {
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
