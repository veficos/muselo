import 'package:flutter/widgets.dart';

import '../../../components/common/text.dart';
import '../../../store/player/hook.dart';
import '../../../theme/theme.dart';
import '../../../theme/tokens/tokens.dart';
import '../../../utils/platform_features.dart';
import '../components/btn_actions.dart' as actions;
import '../components/pic_state.dart';
import '../components/setting_popup/index.dart';
import 'components/btn.dart' as header;
import 'lyric.dart';
import 'more_btn/btn.dart' as more;
import 'more_btn/timeout_exit_btn.dart';

/// 桌面版「正在播放」：左边大封面、歌名与歌手、一行功能按钮，右边歌词。
///
/// 上一首 / 播放 / 下一首、进度条、返回都已经在窗口标题栏里，这里不再重复一套
/// （一个窗口里同一操作只出现一次，HIG Toolbars），把空间留给封面和歌词。
class DesktopNowPlaying extends StatefulWidget {
  final String componentId;
  const DesktopNowPlaying({super.key, required this.componentId});
  @override
  State<DesktopNowPlaying> createState() => _DesktopNowPlayingState();
}

class _DesktopNowPlayingState extends State<DesktopNowPlaying> {
  final _popupKey = GlobalKey<SettingPopupState>();

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        flex: 45,
        child: LayoutBuilder(builder: (context, c) {
          final art = [c.maxWidth * 0.72, c.maxHeight * 0.56, 440.0].reduce((a, b) => a < b ? a : b).clamp(120.0, 440.0);
          return Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                PlayDetailPic(componentId: widget.componentId, imgWidth: art),
                const SizedBox(height: 22),
                SizedBox(
                  width: art + 40,
                  child: PlayerMusicInfoBuilder(
                    builder: (context, info) => Column(children: [
                      MuseloText(
                        info['name']?.toString() ?? '',
                        numberOfLines: 2,
                        textAlign: TextAlign.center,
                        size: 24,
                        fontWeight: MuseloType.bold,
                        color: theme.tokens.label,
                      ),
                      const SizedBox(height: 4),
                      MuseloText(
                        info['singer']?.toString() ?? '',
                        numberOfLines: 1,
                        textAlign: TextAlign.center,
                        size: 17,
                        color: theme.tokens.labelSecondary,
                      ),
                    ]),
                  ),
                ),
                const SizedBox(height: 16),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  const TimeoutExitBtn(),
                  const actions.MusicAddBtn(btn: more.Btn.build_),
                  const actions.PlayModeBtn(btn: more.Btn.build_),
                  const actions.PlayQueueBtn(btn: more.Btn.build_),
                  const actions.CommentBtn(btn: header.Btn.build_),
                  if (supportsDesktopLyric) const actions.DesktopLyricBtn(btn: header.Btn.build_),
                  header.Btn(icon: 'slider', onPress: () => _popupKey.currentState?.show()),
                  SettingPopup(key: _popupKey, position: 'top', direction: 'horizontal'),
                ]),
              ]),
            ),
          );
        }),
      ),
      const Expanded(flex: 55, child: Lyric()),
    ]);
  }
}
