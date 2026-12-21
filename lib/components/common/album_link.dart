import 'package:flutter/widgets.dart';

import '../../core/album.dart' show albumOf, canOpenAlbum, openAlbumOf, songOfPlayInfo;
import '../../store/player/hook.dart' show PlayMusicInfoBuilder;
import '../../desktop/shell/controls.dart' show DesktopHoverRegion;
import '../../lang/i18n.dart';
import '../../utils/platform_features.dart' show isDesktopPlatform;
import 'button.dart';

/// 可点的专辑名：点了打开专辑页（与 [SingerLink] 同样的交互）。
/// 歌曲不能打开专辑（没有专辑 id、本地歌曲、平台不支持专辑）时原样显示，不可点。
class AlbumLink extends StatelessWidget {
  final Map musicInfo;

  /// 在「正在播放」里：点了先收起它。
  final bool fromPlayDetail;
  final Widget Function(BuildContext context, bool hover) builder;
  const AlbumLink({super.key, required this.musicInfo, required this.builder, this.fromPlayDetail = false});

  @override
  Widget build(BuildContext context) {
    if (!canOpenAlbum(musicInfo)) return builder(context, false);
    void open() => openAlbumOf(musicInfo, closePlayDetail: fromPlayDetail);
    final label = context.t('album_open');
    if (isDesktopPlatform) {
      return DesktopHoverRegion(onTap: open, semanticLabel: label, cursor: SystemMouseCursors.click, builder: builder);
    }
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: MuseloTouchableOpacity(activeOpacity: 0.5, onPress: open, child: builder(context, false)),
    );
  }
}

/// 「正在播放」里的专辑名：取当前播放的歌曲（带平台与专辑 id），没有专辑名时什么也不显示。
/// [builder] 拿到专辑名与悬停态。
class PlayingAlbumLink extends StatelessWidget {
  final Widget Function(BuildContext context, String album, bool hover) builder;
  const PlayingAlbumLink({super.key, required this.builder});

  @override
  Widget build(BuildContext context) => PlayMusicInfoBuilder(builder: (context, play) {
        final song = songOfPlayInfo(play);
        final album = song == null ? '' : albumOf(song).name;
        if (song == null || album.isEmpty) return const SizedBox.shrink();
        return AlbumLink(musicInfo: song, fromPlayDetail: true, builder: (context, hover) => builder(context, album, hover));
      });
}
