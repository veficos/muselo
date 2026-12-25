import 'package:flutter/widgets.dart';

import '../../../../components/common/status_bar.dart';
import '../../../../components/common/text.dart';
import '../../../../components/glass/glass.dart';
import '../../../../utils/pixel_ratio.dart';
import '../../../../config/constant.dart' show ComponentIds;
import '../../../../navigation/navigation.dart' as navigations;
import '../../../../store/common/hook.dart';
import '../../../../store/common/state.dart';
import '../../../../store/player/hook.dart';
import '../../../../theme/theme.dart';
import '../../components/love_btn.dart';
import '../../components/playing_name_link.dart';
import '../../components/setting_popup/index.dart';
import 'btn.dart';
import '../../components/icon_btn.dart' show PlayDetailGlassBtn;
import 'timeout_exit_btn.dart';
import '../../../../theme/tokens/tokens.dart';
import '../../../../components/common/album_link.dart';
import '../../../../components/common/singer_link.dart';

export 'btn.dart' show headerHeight;

class _Title extends StatelessWidget {
  const _Title();
  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return PlayerMusicInfoBuilder(
      builder: (context, musicInfo) => Padding(
        padding: EdgeInsets.symmetric(horizontal: 5),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 歌名：来自收藏里的列表时可点（尾部带 ›），在列表中查看并定位到这首（迷你播放器长按也是它）
            PlayingNameLink(name: musicInfo['name']?.toString() ?? ''),
            // 歌手 · 专辑：两段分别可点（歌手页 / 专辑页），没有专辑时只有歌手。
            Row(children: [
              Flexible(
                child: SingerLink(
                  musicInfo: musicInfo,
                  fromPlayDetail: true,
                  builder: (context, _) => MuseloText(
                    musicInfo['singer']?.toString() ?? '',
                    numberOfLines: 1,
                    size: MuseloType.ptCaption,
                    color: theme.tokens.labelSecondary,
                  ),
                ),
              ),
              Flexible(
                child: PlayingAlbumLink(
                  builder: (context, album, _) => MuseloText(
                    ' · $album',
                    numberOfLines: 1,
                    size: MuseloType.ptCaption,
                    color: theme.tokens.labelSecondary,
                  ),
                ),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}

class Header extends StatefulWidget {
  const Header({super.key});
  @override
  State<Header> createState() => _HeaderState();
}

class _HeaderState extends State<Header> {
  final _popupKey = GlobalKey<SettingPopupState>();

  void _back() {
    navigations.pop(commonState.componentIds[ComponentIds.playDetail]);
  }

  void _showSetting() {
    _popupKey.currentState?.show();
  }

  @override
  Widget build(BuildContext context) {
    return StatusbarHeightBuilder(
      builder: (context, statusBarHeight) => Container(
        height: headerHeight + statusBarHeight,
        padding: EdgeInsetsDirectional.only(
          top: statusBarHeight,
          start: scaleSizeW(6),
          end: scaleSizeW(6),
        ),
        child: MuseloStatusBar(
          child: GlassLayer(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PlayDetailGlassBtn.dismiss(onPress: _back),
                const Expanded(child: _Title()),
                const PlayingLoveButton(),
                const TimeoutExitBtn(),
                Btn(icon: 'slider', onPress: _showSetting),
                SettingPopup(key: _popupKey, direction: 'vertical'),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
