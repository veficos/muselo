import 'package:flutter/widgets.dart';

import '../../core/album.dart' show albumOf, canOpenAlbum, openAlbumOf, songOfPlayInfo;
import '../../store/player/hook.dart' show PlayMusicInfoBuilder;
import '../../desktop/shell/controls.dart' show DesktopHoverRegion;
import '../../lang/i18n.dart';
import '../../utils/platform_features.dart' show isDesktopPlatform;
import 'button.dart';

/// 可点击的专辑名，点击后打开专辑页，交互与 [SingerLink] 一致。
/// 歌曲无法打开专辑（没有专辑 id、本地歌曲、平台不支持专辑）时只显示、不可点。
///
/// [builder] 的 `hover` 只在桌面端有意义，移动端恒为 false。
class AlbumLink extends StatelessWidget {
  final Map musicInfo;

  /// 位于「正在播放」页内时为 true：点击前先收起播放详情。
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

/// 「正在播放」里的专辑名：取当前播放歌曲（带平台与专辑 id），没有专辑名时不显示任何内容。
/// [builder] 收到专辑名与悬停态。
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
