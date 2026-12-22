import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../../desktop/shell/controls.dart';
import '../../../desktop/shell/copy_menu.dart';
import '../../../desktop/shell/desktop_navigation.dart' show unawaitedBack;
import '../../../desktop/shell/queue_panel.dart' show desktopQueueVisible, toggleDesktopQueue;
import '../../../desktop/shell/sidebar.dart' show DesktopDragArea;
import '../../../desktop/shell/window_buttons.dart';
import '../../../lang/i18n.dart';

import '../../../components/common/text.dart';
import '../../../store/player/hook.dart';
import '../../../theme/theme.dart';
import '../../../theme/tokens/tokens.dart';
import '../../../utils/platform_features.dart';
import '../../../components/common/icon.dart';
import '../../../desktop/shell/glyphs.dart';
import '../components/btn_actions.dart' as actions;
import '../components/icon_btn.dart' show playDetailIconLabel;
import '../components/pic_state.dart';
import '../components/setting_popup/index.dart';
import 'lyric.dart';
import '../../../components/common/album_link.dart';
import '../../../components/common/singer_link.dart';

/// 桌面版「歌曲详情」（正在播放）：铺满播放条以上的整个窗口（侧边栏与顶栏让开，见 DesktopShell），
/// 顶部一条可拖动窗口，左上角「收起」；左边大封面、歌名与歌手、一行功能按钮，右边歌词。
///
/// 上一首 / 播放 / 下一首、进度条都在底部播放条里，这里不再重复一套
/// （一个窗口里同一操作只出现一次，toolbars.md），把空间留给封面和歌词。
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
                      // 歌名与歌手名右键可复制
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
                      // 专辑名：可点时打开专辑页（先收起本页），悬停强调色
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

/// 「正在播放」顶部一条：左上角收起（Esc 也可以），空白处拖动窗口；Windows / Linux 右侧画窗口按钮。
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

/// 封面下方的一排功能按钮，按用途分三组：
/// 「定时停止 · 收藏到歌单 · 播放顺序」｜「播放队列 · 评论」｜「桌面歌词 · 播放设置」。
///
/// 用桌面按钮（40px 点按区、21px 图标、悬停浅底、提示文字带快捷键），开启状态（定时已设、
/// 队列抽屉已开、桌面歌词已开）用强调色图标加淡底。窄窗口时自动折行。
class _ActionRow extends StatelessWidget {
  final GlobalKey<SettingPopupState> popupKey;
  const _ActionRow({required this.popupKey});

  static const double _size = 40;
  static const double _icon = 21;

  @override
  Widget build(BuildContext context) {
    final tokens = context.theme.tokens;

    Widget glyph(String icon, Color color) => switch (icon) {
          'lyric-on' || 'lyric-off' => DesktopLyricGlyph(size: _icon, color: color),
          _ => MuseloIcon(icon, rawSize: _icon, color: color),
        };

    /// 把 [actions] 里的通用按钮接到桌面按钮上；[active] 由图标名或外部状态决定。
    actions.PlayDetailBtnBuilder builder({String? label, String? shortcut, bool active = false}) =>
        ({required String icon, Color? color, required VoidCallback onPress, VoidCallback? onLongPress}) {
          final on = active || icon == 'lyric-on' || (color != null && color == tokens.accent);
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
        actions.PlayModeBtn(btn: builder()),
        divider(),
        // 播放队列用窗口右侧的抽屉，与底部播放条的队列按钮相同。
        ValueListenableBuilder<bool>(
          valueListenable: desktopQueueVisible,
          builder: (context, open, _) => builder(shortcut: shortcutLabel('P', shift: true), active: open)(
            icon: 'play-queue',
            onPress: toggleDesktopQueue,
          ),
        ),
        actions.CommentBtn(btn: builder()),
        divider(),
        // 开启均衡器后才出现：切换均衡器与预设（右键打开均衡器页）
        if (equalizer) actions.EqualizerBtn(btn: builder()),
        if (supportsDesktopLyric) actions.DesktopLyricBtn(btn: builder(shortcut: shortcutLabel('L', shift: true))),
        Stack(clipBehavior: Clip.none, children: [
          builder()(icon: 'slider', onPress: () => popupKey.currentState?.show()),
          SettingPopup(key: popupKey, position: 'top', direction: 'horizontal'),
        ]),
      ],
    ));
  }
}
