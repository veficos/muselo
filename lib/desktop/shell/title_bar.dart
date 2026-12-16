import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/widgets.dart';

import '../../components/common/icon.dart';
import '../../components/common/image.dart';
import '../../components/common/text.dart';
import '../../components/player/player_bar/components/event_arg_builder.dart';
import '../../config/legacy_values.dart' show legacyNumber, legacyTruthy;
import '../../core/common.dart' show updateSetting;
import '../../core/player/play_info.dart' show setLoadErrorPicUrl, setMusicInfo;
import '../../core/player/player.dart';
import '../../event/app_event.dart';
import '../../event/state_event.dart';
import '../../lang/i18n.dart';
import '../../navigation/navigation.dart';
import '../../plugins/lyric.dart' show lrcTools;
import '../../plugins/player/index.dart' show setVolume;
import '../../screens/play_detail/components/btn_actions.dart' show PlayModeBtn;
import '../../screens/play_detail/index.dart' show requestPlayDetailLyricPage;
import '../../store/common/state.dart';
import '../../store/player/state.dart';
import '../../store/setting/hook.dart';
import '../../store/setting/state.dart';
import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/common.dart' show formatPlayTime2;
import '../../utils/legacy_undefined.dart' show legacyProperty;
import '../../utils/platform_features.dart';
import 'controls.dart';
import 'desktop_navigation.dart';
import 'sidebar.dart' show DesktopDragArea;
import 'window_buttons.dart';

bool get _hasMusic => legacyTruthy(playerState.musicInfo['id']);

/// 打开播放详情的歌词页（标题栏歌曲信息、⌘L / Ctrl+L、菜单共用）。
void openDesktopLyrics() {
  if (!_hasMusic) return;
  requestPlayDetailLyricPage();
  pushPlayDetailScreen(commonState.componentIds['home']);
}

double get _volume => legacyNumber(settingState.setting['player.volume']).toDouble().clamp(0.0, 1.0);
double _volumeBeforeMute = 1;

/// 设置音量（0–1），同时保存设置。
void setDesktopVolume(double value) {
  final v = (value.clamp(0.0, 1.0) * 100).round() / 100;
  unawaited(setVolume(v));
  updateSetting({'player.volume': v});
}

void changeDesktopVolume(double delta) => setDesktopVolume(_volume + delta);

void toggleDesktopMute() {
  if (_volume > 0) {
    _volumeBeforeMute = _volume;
    setDesktopVolume(0);
  } else {
    setDesktopVolume(_volumeBeforeMute > 0 ? _volumeBeforeMute : 0.5);
  }
}

/// 桌面标题栏：系统标题栏隐藏后由它兼任窗口标题栏与播放工具栏。
///
/// 播放控件放在窗口顶部而不是底部——HIG（Windows › macOS window anatomy）提醒窗口底边常被移出屏幕，
/// 关键操作不要放在底栏；Apple Music、iTunes 也把播放控制放在工具栏。中间是像 iTunes 液晶屏那样
/// 凹进去的「正在播放」显示：封面、歌名与歌手、当前一句歌词，底边就是可拖动的进度条。
/// 空白处可拖动窗口、双击最大化；Windows / Linux 在最右侧画窗口按钮。
class DesktopTitleBar extends StatelessWidget {
  const DesktopTitleBar({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final showWindowButtons = !isMacDesktop;
    return SizedBox(
      height: DesktopMetrics.titleBar,
      child: Stack(children: [
        const Positioned.fill(child: DesktopDragArea(child: SizedBox.expand())),
        LayoutBuilder(builder: (context, c) {
          final roomy = c.maxWidth >= 860;
          return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SizedBox(width: 10),
            Center(
              child: ValueListenableBuilder<int>(
                valueListenable: DesktopNavigation.instance.revision,
                builder: (context, _, _) => DesktopIconButton(
                  label: context.t('desktop_back'),
                  shortcut: isMacDesktop ? shortcutLabel('[') : shortcutLabel('←', primary: false, alt: true),
                  onTap: DesktopNavigation.instance.canGoBack ? unawaitedBack : null,
                  child: Icon(CupertinoIcons.chevron_left, size: 16, color: theme.tokens.label),
                ),
              ),
            ),
            const SizedBox(width: 12),
            const Center(child: _Transport()),
            const SizedBox(width: 14),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: const _NowPlayingDisplay(),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Center(child: _Extras(showSlider: roomy)),
            SizedBox(width: showWindowButtons ? 12 : 14),
            if (showWindowButtons)
              isWindowsPlatform
                  ? const Align(alignment: Alignment.topRight, child: DesktopWindowButtons())
                  : const Center(child: DesktopWindowButtons()),
          ]);
        }),
      ]),
    );
  }
}

class _Transport extends StatelessWidget {
  const _Transport();

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return EventArgBuilder<dynamic>(
      event: stateEvent,
      eventName: 'playerMusicInfoChanged',
      initialValue: () => playerState.musicInfo,
      builder: (context, info) {
        final hasMusic = legacyTruthy((info as Map)['id']);
        return Row(mainAxisSize: MainAxisSize.min, children: [
          DesktopIconButton(
            label: context.t('play_prev'),
            shortcut: shortcutLabel('←'),
            onTap: hasMusic ? () => unawaited(playPrev()) : null,
            child: MuseloIcon('prevMusic', rawSize: 17, color: theme.tokens.label),
          ),
          const SizedBox(width: 6),
          EventArgBuilder<dynamic>(
            event: stateEvent,
            eventName: 'playStateChanged',
            initialValue: () => playerState.isPlay,
            builder: (context, isPlay) => EventArgBuilder<dynamic>(
              event: stateEvent,
              eventName: 'playStateTextChanged',
              initialValue: () => playerState.statusText,
              builder: (context, status) {
                final playing = isPlay == true;
                final loading = hasMusic && playing && (status?.toString() ?? '').isNotEmpty;
                return DesktopIconButton(
                  label: context.t(playing ? 'pause' : 'play'),
                  shortcut: context.t('desktop_key_space'),
                  size: 34,
                  circle: true,
                  background: theme.tokens.accent,
                  onTap: hasMusic ? togglePlay : null,
                  child: loading
                      ? CupertinoActivityIndicator(radius: 7, color: theme.tokens.onAccent)
                      : MuseloIcon(playing ? 'pause' : 'play', rawSize: 14, color: theme.tokens.onAccent),
                );
              },
            ),
          ),
          const SizedBox(width: 6),
          DesktopIconButton(
            label: context.t('play_next'),
            shortcut: shortcutLabel('→'),
            onTap: hasMusic ? () => unawaited(playNext()) : null,
            child: MuseloIcon('nextMusic', rawSize: 17, color: theme.tokens.label),
          ),
        ]);
      },
    );
  }
}

/// 「正在播放」显示：凹进标题栏的圆角屏，像 iTunes 的液晶屏。
class _NowPlayingDisplay extends StatefulWidget {
  const _NowPlayingDisplay();
  @override
  State<_NowPlayingDisplay> createState() => _NowPlayingDisplayState();
}

class _NowPlayingDisplayState extends State<_NowPlayingDisplay> {
  bool _hover = false;
  String _lyric = '';

  void _onLyric(int line, String text) {
    final t = line < 0 ? '' : text.trim();
    if (t != _lyric && mounted) setState(() => _lyric = t);
  }

  @override
  void initState() {
    super.initState();
    _lyric = lrcTools.currentLineData.text.trim();
    lrcTools.playHooks.add(_onLyric);
  }

  @override
  void dispose() {
    lrcTools.removePlayHook(_onLyric);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    const height = 40.0;
    final radius = BorderRadius.circular(9);
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: EventArgBuilder<dynamic>(
        event: stateEvent,
        eventName: 'playerMusicInfoChanged',
        initialValue: () => playerState.musicInfo,
        builder: (context, musicInfo) {
          final info = musicInfo as Map;
          final hasMusic = legacyTruthy(info['id']);
          final name = info['name']?.toString() ?? '';
          final singer = info['singer']?.toString() ?? '';
          return Container(
            height: height,
            decoration: BoxDecoration(
              color: theme.tokens.searchField,
              borderRadius: radius,
              border: Border.all(color: theme.tokens.separator, width: 0.5),
            ),
            clipBehavior: Clip.antiAlias,
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              DesktopHoverRegion(
                onTap: hasMusic ? openDesktopLyrics : null,
                semanticLabel: hasMusic ? '${context.t('desktop_open_now_playing')} $name' : null,
                builder: (context, hover) => SizedBox(
                  width: height,
                  child: hasMusic
                      ? MuseloImage(
                          url: info['pic'] as String?,
                          width: height,
                          height: height,
                          onError: (url) {
                            setLoadErrorPicUrl(url);
                            setMusicInfo({'pic': null});
                          },
                        )
                      : Image.asset('assets/images/muselo-logo.png', width: height, height: height, fit: BoxFit.cover),
                ),
              ),
              Expanded(
                child: Stack(children: [
                  Positioned.fill(
                    bottom: 4,
                    child: DesktopHoverRegion(
                      onTap: hasMusic ? openDesktopLyrics : null,
                      builder: (context, hover) => Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: hasMusic
                            ? _TrackText(name: name, singer: singer, lyric: _lyric, showTimes: _hover, highlight: hover)
                            : Center(
                                child: MuseloText(context.t('player__idle'), size: 12, color: theme.tokens.labelTertiary, numberOfLines: 1),
                              ),
                      ),
                    ),
                  ),
                  Positioned(left: 0, right: 0, bottom: 0, child: _Progress(enabled: hasMusic, expanded: _hover)),
                ]),
              ),
            ]),
          );
        },
      ),
    );
  }
}

class _TrackText extends StatelessWidget {
  final String name;
  final String singer;
  final String lyric;
  final bool showTimes;
  final bool highlight;
  const _TrackText({required this.name, required this.singer, required this.lyric, required this.showTimes, required this.highlight});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final title = Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      Flexible(
        child: MuseloText(
          name,
          size: 12.5,
          fontWeight: MuseloType.semibold,
          color: highlight ? theme.tokens.accent : theme.tokens.label,
          numberOfLines: 1,
        ),
      ),
      if (singer.isNotEmpty) ...[
        MuseloText('  —  ', size: 12, color: theme.tokens.labelTertiary),
        Flexible(child: MuseloText(singer, size: 12, color: theme.tokens.labelSecondary, numberOfLines: 1)),
      ],
    ]);
    // 第二行：加载状态（强调色）或当前一句歌词；悬停时两端显示已播放 / 总时长。都没有时只留一行歌名，垂直居中。
    return EventArgBuilder<dynamic>(
      event: stateEvent,
      eventName: 'playStateTextChanged',
      initialValue: () => playerState.statusText,
      builder: (context, status) {
        final statusText = status?.toString() ?? '';
        final line = statusText.isNotEmpty ? statusText : lyric;
        if (line.isEmpty && !showTimes) return Center(child: title);
        return Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          title,
          const SizedBox(height: 1),
          EventArgBuilder<dynamic>(
            event: stateEvent,
            eventName: 'playProgressChanged',
            enabled: showTimes,
            initialValue: () => playerState.progress,
            builder: (context, progress) {
              final now = legacyProperty(progress, 'nowPlayTime');
              final max = legacyProperty(progress, 'maxPlayTime');
              final timeStyle = TextStyle(fontSize: 10.5, color: theme.tokens.labelTertiary, fontFeatures: const [FontFeature.tabularFigures()]);
              return Row(children: [
                if (showTimes) Text(formatPlayTime2(now is num ? now : 0), style: timeStyle),
                Expanded(
                  child: MuseloText(
                    line,
                    size: 11,
                    textAlign: TextAlign.center,
                    color: statusText.isNotEmpty ? theme.tokens.accent : theme.tokens.labelSecondary,
                    numberOfLines: 1,
                  ),
                ),
                if (showTimes) Text(formatPlayTime2(max is num ? max : 0), style: timeStyle),
              ]);
            },
          ),
        ]);
      },
    );
  }
}

class _Progress extends StatefulWidget {
  final bool enabled;
  final bool expanded;
  const _Progress({required this.enabled, required this.expanded});
  @override
  State<_Progress> createState() => _ProgressState();
}

class _ProgressState extends State<_Progress> {
  double? _drag;

  double get _max {
    final v = legacyProperty(playerState.progress, 'maxPlayTime');
    return v is num ? v.toDouble() : 0;
  }

  @override
  Widget build(BuildContext context) => EventArgBuilder<dynamic>(
        event: stateEvent,
        eventName: 'playProgressChanged',
        initialValue: () => playerState.progress,
        builder: (context, progressInfo) {
          final p = progressInfo as Map;
          final max = _max;
          final value = _drag ?? (max > 0 ? ((p['progress'] as num?) ?? 0).toDouble().clamp(0.0, 1.0) : 0.0);
          return SizedBox(
            height: widget.expanded ? 10 : 6,
            child: OverflowBox(
              alignment: Alignment.bottomCenter,
              maxHeight: 10,
              child: DesktopSlider(
                value: value,
                height: 10,
                keyStep: max > 0 ? 5 / max : 0.02,
                enabled: widget.enabled && max > 0,
                semanticLabel: context.t('desktop_progress'),
                onChanged: (v) => setState(() => _drag = v),
                onChangeEnd: (v) {
                  setState(() => _drag = null);
                  if (_max > 0) appEvent.setProgress(v * _max);
                },
              ),
            ),
          );
        },
      );
}

class _Extras extends StatelessWidget {
  final bool showSlider;
  const _Extras({required this.showSlider});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final color = theme.tokens.labelSecondary;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      PlayModeBtn(
        btn: ({required String icon, Color? color, required VoidCallback onPress, VoidCallback? onLongPress}) => DesktopIconButton(
          label: context.t('desktop_play_mode'),
          onTap: onPress,
          child: MuseloIcon(icon, rawSize: 16, color: theme.tokens.labelSecondary),
        ),
      ),
      const SizedBox(width: 2),
      EventArgBuilder<dynamic>(
        event: stateEvent,
        eventName: 'playerMusicInfoChanged',
        initialValue: () => playerState.musicInfo,
        builder: (context, info) => DesktopIconButton(
          label: context.t('play_detail_tab_lyric'),
          shortcut: shortcutLabel('L'),
          onTap: legacyTruthy((info as Map)['id']) ? openDesktopLyrics : null,
          child: Icon(CupertinoIcons.quote_bubble, size: 17, color: color),
        ),
      ),
      const SizedBox(width: 2),
      SettingValueBuilder<dynamic>(
        settingKey: 'player.volume',
        builder: (context, volume) {
          final v = legacyNumber(volume).toDouble();
          final icon = v <= 0
              ? CupertinoIcons.speaker_slash_fill
              : v < 0.5
                  ? CupertinoIcons.speaker_1_fill
                  : CupertinoIcons.speaker_3_fill;
          return Listener(
            // 在音量图标上滚动滚轮也能调音量（窄窗口里没有音量条时尤其有用）。
            onPointerSignal: (e) {
              if (e is PointerScrollEvent) changeDesktopVolume(e.scrollDelta.dy > 0 ? -0.05 : 0.05);
            },
            child: DesktopIconButton(
              label: context.t(v <= 0 ? 'desktop_unmute' : 'desktop_mute'),
              shortcut: '${shortcutLabel('↑')} / ${shortcutLabel('↓')}',
              onTap: toggleDesktopMute,
              child: Icon(icon, size: 16, color: color),
            ),
          );
        },
      ),
      if (showSlider) ...[
        const SizedBox(width: 4),
        const SizedBox(width: 92, child: _Volume()),
      ],
    ]);
  }
}

class _Volume extends StatefulWidget {
  const _Volume();
  @override
  State<_Volume> createState() => _VolumeState();
}

class _VolumeState extends State<_Volume> {
  double? _drag;

  @override
  Widget build(BuildContext context) => SettingValueBuilder<dynamic>(
        settingKey: 'player.volume',
        builder: (context, volume) => DesktopSlider(
          value: _drag ?? legacyNumber(volume).toDouble().clamp(0.0, 1.0),
          semanticLabel: context.t('play_detail_setting_volume'),
          wheel: true,
          onChanged: (v) {
            setState(() => _drag = v);
            unawaited(setVolume(v));
          },
          onChangeEnd: (v) {
            setState(() => _drag = null);
            setDesktopVolume(v);
          },
        ),
      );
}
