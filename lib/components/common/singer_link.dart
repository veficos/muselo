import 'package:flutter/widgets.dart';

import '../../core/singer.dart' show canOpenSinger, openSingerOf;
import '../../desktop/shell/controls.dart' show DesktopHoverRegion;
import '../../lang/i18n.dart';
import '../../utils/platform_features.dart' show isDesktopPlatform;
import 'button.dart';

/// 可点的歌手名：点了打开歌手页（多位歌手时先选一位）。
/// 桌面端是带手形指针与悬停态的链接，[builder] 的 hover 用来换颜色；移动端是按下变淡的按钮。
/// 歌曲不能查歌手（没有歌手名）时原样显示，不可点。
class SingerLink extends StatelessWidget {
  final Map musicInfo;

  /// 在「正在播放」里：点了先收起它。
  final bool fromPlayDetail;
  final Widget Function(BuildContext context, bool hover) builder;
  const SingerLink({super.key, required this.musicInfo, required this.builder, this.fromPlayDetail = false});

  @override
  Widget build(BuildContext context) {
    if (!canOpenSinger(musicInfo)) return builder(context, false);
    void open() => openSingerOf(context, musicInfo, closePlayDetail: fromPlayDetail);
    final label = '${context.t('singer_open')} ${musicInfo['singer'] ?? ''}';
    // 歌手名是真正的链接：桌面端保留手形指针（其余按钮、行都用箭头，见 DesktopHoverRegion）。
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
