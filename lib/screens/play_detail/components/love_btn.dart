import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../../components/common/button.dart';
import '../../../components/ios/ios_theme.dart';
import '../../../config/constant.dart' show ListIds;
import '../../../core/player/player.dart' show collectMusic, uncollectMusic;
import '../../../event/app_event.dart';
import '../../../lang/i18n.dart';
import '../../../store/player/hook.dart';
import '../../../theme/theme.dart';
import '../../../utils/list_manage.dart' show getListMusicSync;
import '../../../theme/tokens/tokens.dart';
import '../../../utils/pixel_ratio.dart';

/// 播放详情页歌名旁的心形按钮：一键把正在播放的歌曲加入或移出「我的收藏」，已收藏时为实心。
/// 行为与 PC 底部播放条的心形一致，不经过「添加到…」选列表。
class PlayingLoveButton extends StatelessWidget {
  const PlayingLoveButton({super.key});

  @override
  Widget build(BuildContext context) => PlayerMusicInfoBuilder(
        builder: (context, musicInfo) => _Love(musicId: musicInfo['id']),
      );
}

class _Love extends StatefulWidget {
  final dynamic musicId;
  const _Love({required this.musicId});
  @override
  State<_Love> createState() => _LoveState();
}

class _LoveState extends State<_Love> {
  bool _loved = false;

  bool _compute() => widget.musicId != null && getListMusicSync(ListIds.love).any((m) => m['id'] == widget.musicId);

  void _onListUpdate(dynamic _) {
    final v = _compute();
    if (v != _loved && mounted) setState(() => _loved = v);
  }

  @override
  void initState() {
    super.initState();
    _loved = _compute();
    appEvent.on('myListMusicUpdate', _onListUpdate);
  }

  @override
  void didUpdateWidget(covariant _Love oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.musicId != widget.musicId) _loved = _compute();
  }

  @override
  void dispose() {
    appEvent.off('myListMusicUpdate', _onListUpdate);
    super.dispose();
  }

  // 先乐观更新图标；收藏列表变化事件到达后由 _onListUpdate 再校正。
  void _toggle() {
    if (widget.musicId == null) return;
    IosHaptics.selection();
    _loved ? uncollectMusic() : collectMusic();
    setState(() => _loved = !_loved);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.theme.tokens;
    return Semantics(
      button: true,
      toggled: _loved,
      label: context.t(_loved ? 'player_unlove' : 'player_love'),
      excludeSemantics: true,
      child: MuseloTouchableOpacity(
        activeOpacity: 0.5,
        onPress: _toggle,
        child: SizedBox.square(
          dimension: MuseloSize.touchTarget,
          child: Icon(
            _loved ? CupertinoIcons.heart_fill : CupertinoIcons.heart,
            size: scaleSizeW(22),
            color: _loved ? tokens.favorite : tokens.labelSecondary,
          ),
        ),
      ),
    );
  }
}
