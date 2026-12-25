import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../../desktop/shell/controls.dart';
import '../../../desktop/shell/copy_menu.dart';
import '../../../desktop/shell/desktop_navigation.dart' show unawaitedBack;
import '../../../desktop/shell/sidebar.dart' show DesktopDragArea;
import '../../../desktop/shell/window_buttons.dart';
import '../../../lang/i18n.dart';

import '../../../components/common/text.dart';
import '../../../store/player/hook.dart';
import '../../../theme/theme.dart';
import '../../../theme/tokens/tokens.dart';
import '../../../utils/platform_features.dart';
import '../../../components/common/icon.dart';
import '../components/btn_actions.dart' as actions;
import '../components/icon_btn.dart' show playDetailIconLabel;
import '../components/pic_state.dart';
import '../components/setting_popup/index.dart';
import 'lyric.dart';
import '../../../components/common/album_link.dart';
import '../../../components/common/singer_link.dart';

/// PC 端「正在播放」页：铺满底部播放条以上的整个窗口（侧边栏与顶栏会让开，由 DesktopShell 处理）。
///
/// 顶部是可拖动窗口的细条与左上角「收起」；左侧是大封面、歌名歌手专辑和一排功能按钮，右侧是歌词。
/// 上一首 / 播放 / 下一首和进度条已在底部播放条中，这里刻意不重复——同一窗口里一个操作只出现一次，
/// 把空间留给封面和歌词。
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
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const _TopStrip(),
      Expanded(child: _body(theme)),
    ]);
  }

  Widget _body(MuseloTheme theme) {
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(
        flex: 45,
        child: LayoutBuilder(builder: (context, c) {
          // 封面边长：取宽 72%、高 56% 和 440 中的最小值，并限制在 120–440 之间。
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
                    builder: (context, info) {
                      final name = info['name']?.toString() ?? '';
                      final singer = info['singer']?.toString() ?? '';
                      return Column(children: [
                      // 歌名和歌手名支持右键复制。
                      DesktopSongCopyRegion(
                        name: name,
                        singer: singer,
                        child: MuseloText(
                          name,
                          numberOfLines: 2,
                          textAlign: TextAlign.center,
                          size: 24,
                          fontWeight: MuseloType.bold,
                          color: theme.tokens.label,
                        ),
                      ),
                      const SizedBox(height: 4),
                      DesktopSongCopyRegion(
                        name: name,
                        singer: singer,
                        child: SingerLink(
                          musicInfo: info,
                          fromPlayDetail: true,
                          builder: (context, hover) => MuseloText(
                            singer,
                            numberOfLines: 1,
                            textAlign: TextAlign.center,
                            size: 17,
                            color: hover ? theme.tokens.accent : theme.tokens.labelSecondary,
                          ),
                        ),
                      ),
                      // 专辑名可点时打开专辑页（先收起本页），悬停显示强调色。
                      PlayingAlbumLink(
                        builder: (context, album, hover) => Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: MuseloText(
                            album,
                            numberOfLines: 1,
                            textAlign: TextAlign.center,
                            size: 14,
                            color: hover ? theme.tokens.accent : theme.tokens.labelTertiary,
                          ),
                        ),
                      ),
                    ]);
                    },
                  ),
                ),
                const SizedBox(height: 20),
                _ActionRow(popupKey: _popupKey),
              ]),
            ),
          );
        }),
      ),
      const Expanded(flex: 55, child: Lyric()),
    ]);
  }
}

/// 「正在播放」页顶部细条：左上角收起按钮（也可按 Esc），空白处可拖动窗口；
/// 非 macOS 平台在右侧自绘窗口按钮，macOS 则给红绿灯留出位置。
class _TopStrip extends StatelessWidget {
  const _TopStrip();

  @override
  Widget build(BuildContext context) {
    final tokens = context.theme.tokens;
    return SizedBox(
      height: DesktopMetrics.titleBar,
      child: Stack(children: [
        const Positioned.fill(child: DesktopDragArea(child: SizedBox.expand())),
        Positioned.fill(
          child: Row(children: [
            SizedBox(width: isMacDesktop ? DesktopMetrics.trafficLights + 8 : 16),
            DesktopIconButton(
              label: context.t('desktop_now_playing_close'),
              shortcut: 'Esc',
              onTap: unawaitedBack,
              child: Icon(CupertinoIcons.chevron_down, size: 17, color: tokens.label),
            ),
            const Spacer(),
            if (!isMacDesktop) ...[
              isWindowsPlatform ? const DesktopWindowButtons() : const DesktopWindowButtons(),
              const SizedBox(width: 12),
            ],
          ]),
        ),
      ]),
    );
  }
}

/// 封面下方的功能按钮，分两组：「定时停止 · 添加到歌单 · 评论」｜「均衡器 · 播放设置」。
/// 播放模式、播放队列与桌面歌词已在常驻的底部播放条中，这里不重复。
///
/// 复用 btn_actions 中的功能按钮，外观换成 [DesktopIconButton]（40px 点按区、21px 图标）；
/// 处于开启状态（例如定时已设置）时用强调色图标加淡底。窗口较窄时自动折行。
class _ActionRow extends StatelessWidget {
  final GlobalKey<SettingPopupState> popupKey;
  const _ActionRow({required this.popupKey});

  static const double _size = 40;
  static const double _icon = 21;

  @override
  Widget build(BuildContext context) {
    final tokens = context.theme.tokens;

    Widget glyph(String icon, Color color) => MuseloIcon(icon, rawSize: _icon, color: color);

    // 生成桌面外观的按钮构造器。按钮传入强调色即视为「开启」，长按行为映射到右键。
    actions.PlayDetailBtnBuilder builder({String? label, String? shortcut, bool active = false}) =>
        ({required String icon, Color? color, required VoidCallback onPress, VoidCallback? onLongPress}) {
          final on = active || (color != null && color == tokens.accent);
          return DesktopIconButton(
            label: label ?? playDetailIconLabel(icon) ?? icon,
            shortcut: shortcut,
            size: _size,
            active: on,
            onTap: onPress,
            onSecondaryTap: onLongPress,
            child: glyph(icon, on ? tokens.accent : tokens.label),
          );
        };

    Widget divider() => Container(
          width: 1,
          height: 18,
          margin: const EdgeInsets.symmetric(horizontal: 8),
          color: tokens.separator,
        );

    return actions.EqualizerVisibility(builder: (context, equalizer) => Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 4,
      runSpacing: 8,
      children: [
        actions.TimeoutExitBtn(
          btn: builder(label: context.t('timeout_exit_title')),
          activeColor: tokens.accent,
          color: tokens.label,
        ),
        actions.MusicAddBtn(btn: builder()),
        actions.CommentBtn(btn: builder()),
        divider(),
        // 均衡器开启后才显示：轻点切换脚本与预设，右键打开均衡器页。
        if (equalizer) actions.EqualizerBtn(btn: builder()),
        Stack(clipBehavior: Clip.none, children: [
          builder()(icon: 'slider', onPress: () => popupKey.currentState?.show()),
          SettingPopup(key: popupKey, position: 'top', direction: 'horizontal'),
        ]),
      ],
    ));
  }
}
