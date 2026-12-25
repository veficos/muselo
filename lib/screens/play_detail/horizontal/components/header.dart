import 'package:flutter/widgets.dart';

import '../../../../components/player/route_picker.dart';

import '../../../../utils/platform_features.dart';

import '../../../../components/glass/glass.dart';

import '../../../../components/common/text.dart';
import '../../../../config/constant.dart' as constant;
import '../../../../navigation/navigation.dart' as navigations;
import '../../../../store/common/state.dart';
import '../../../../store/player/hook.dart';
import '../../../../theme/theme.dart';
import '../../../../utils/pixel_ratio.dart';
import '../../components/setting_popup/index.dart';
import '../../components/btn_actions.dart' as actions;
import 'btn.dart';
import '../../components/icon_btn.dart';
import '../../../../theme/tokens/tokens.dart';
import '../../../../components/common/album_link.dart';
import '../../components/love_btn.dart';
import '../../components/playing_name_link.dart';
import '../../../../components/common/singer_link.dart';

double get headerHeight => scaleSizeH(constant.headerHeight);

class _Title extends StatelessWidget {
  const _Title();
  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return PlayerMusicInfoBuilder(
      builder: (context, musicInfo) => Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          PlayingNameLink(name: musicInfo['name']?.toString() ?? '', size: MuseloType.ptText, fontWeight: null),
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
    navigations.pop(commonState.componentIds[constant.ComponentIds.playDetail]);
  }

  void _showSetting() {
    _popupKey.currentState?.show();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: headerHeight,
      child: GlassLayer(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            PlayDetailGlassBtn.dismiss(onPress: _back),
            const Expanded(child: _Title()),
            const PlayingLoveButton(),
            if (supportsDesktopLyric) const actions.DesktopLyricBtn(btn: Btn.build_),
            if (supportsRoutePicker) RoutePickerButton(color: context.theme.tokens.labelSecondary, activeColor: context.theme.tokens.accent),
            const actions.CommentBtn(btn: Btn.build_),
            Btn(icon: 'slider', onPress: _showSetting),
            SettingPopup(
              key: _popupKey,
              position: 'left',
              direction: 'horizontal',
            ),
          ],
        ),
      ),
    );
  }
}
