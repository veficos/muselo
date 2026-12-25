import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/widgets.dart';

import '../../components/common/icon.dart';
import '../../components/common/image.dart';
import '../../components/common/logo.dart';
import '../../components/player/player_bar/components/event_arg_builder.dart';
import '../../config/constant.dart' show ListIds;
import '../../config/legacy_values.dart' show legacyNumber, legacyTruthy;
import '../../core/common.dart' show updateSetting;
import '../../core/desktop_lyric.dart' show hideDesktopLyric, showDesktopLyric;
import '../../core/player/play_info.dart' show setLoadErrorPicUrl, setMusicInfo;
import '../../core/player/player.dart';
import '../../event/app_event.dart';
import '../../event/state_event.dart';
import '../../lang/i18n.dart';
import '../../navigation/navigation.dart';
import '../../plugins/player/index.dart' show setVolume;
import '../../screens/play_detail/components/btn_actions.dart' show PlayModeBtn;
import '../../store/common/state.dart';
import '../../store/player/state.dart';
import '../../store/setting/hook.dart';
import '../../store/setting/state.dart';
import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/common.dart' show formatPlayTime2;
import '../../utils/legacy_undefined.dart' show legacyProperty;
import '../../utils/list_manage.dart' show getListMusicSync;
import '../../utils/pixel_ratio.dart' show setDesktopSpText;
import 'copy_menu.dart';
import 'controls.dart';
import 'desktop_navigation.dart' show desktopNowPlayingOpen, unawaitedBack;
import 'glyphs.dart';
import 'queue_panel.dart';
import '../../components/common/singer_link.dart';

bool get _hasMusic => legacyTruthy(playerState.musicInfo['id']);

/// 打开歌曲详情页（「正在播放」：封面、歌名、功能按钮与歌词同屏）；已经打开时收起。
/// 播放条封面与歌名、详情按钮、⌘L / Ctrl+L、菜单共用。
void openDesktopNowPlaying() {
  if (desktopNowPlayingOpen.value) {
    unawaitedBack();
    return;
  }
  if (!_hasMusic) return;
  pushPlayDetailScreen(commonState.componentIds['home']);
}

/// 打开 / 关闭桌面歌词窗（播放条桌面歌词按钮、⇧⌘L / Ctrl+Shift+L、菜单共用）。
Future<void> toggleDesktopFloatingLyric() async {
  final enable = !legacyTruthy(settingState.setting['desktopLyric.enable']);
  try {
    if (enable) {
      await showDesktopLyric();
    } else {
      await hideDesktopLyric();
    }
  } catch (_) {
    return;
  }
  updateSetting({'desktopLyric.enable': enable});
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

/// 桌面底部通栏播放条，按 PC 音乐播放器（网易云音乐、Spotify）的习惯分三段：
///
/// ```
/// ┌───────────────────────┬──────────────────────────────┬──────────────────────┐
/// │ [封面] 歌名  ♡         │      ⟳   ⏮   ( ▶ )   ⏭   ♫     │   🔊 ━━━━━  🖵  ☰      │
/// │        歌手            │  01:20 ━━━━━━━●━━━━━━━ 04:40   │                      │
/// └───────────────────────┴──────────────────────────────┴──────────────────────┘
/// ```
///
/// 左右两段等宽，播放控制始终在窗口正中。点封面、歌名或 ♫（歌曲详情）打开「正在播放」；
/// 🖵 是桌面歌词开关。
/// HIG 提醒窗口底边可能被移出屏幕（windows.md › macOS window anatomy）；播放控制另有空格、
/// ⌘← / ⌘→、媒体键与菜单栏「控制」菜单，底栏被遮住时也能操作。
class DesktopPlayerBar extends StatelessWidget {
  const DesktopPlayerBar({super.key});

  @override
  Widget build(BuildContext context) {
    final tokens = context.theme.tokens;
    return Container(
      height: DesktopMetrics.playerBar,
      decoration: BoxDecoration(
        color: Color.alphaBlend(tokens.surface, tokens.background.withValues(alpha: 0.9)),
        border: Border(top: BorderSide(color: tokens.separator, width: 0.5)),
      ),
      child: LayoutBuilder(builder: (context, c) {
        final side = (c.maxWidth * 0.28).clamp(190.0, 340.0);
        return Row(children: [
          SizedBox(width: side, child: const _TrackInfo()),
          const Expanded(child: _Center()),
          SizedBox(width: side, child: _Extras(showSlider: c.maxWidth >= 860)),
        ]);
      }),
    );
  }
}

Widget _musicInfoBuilder(Widget Function(BuildContext context, Map info, bool hasMusic) builder) => EventArgBuilder<dynamic>(
      event: stateEvent,
      eventName: 'playerMusicInfoChanged',
      initialValue: () => playerState.musicInfo,
      builder: (context, info) => builder(context, info as Map, legacyTruthy(info['id'])),
    );

class _TrackInfo extends StatelessWidget {
  const _TrackInfo();

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return _musicInfoBuilder((context, info, hasMusic) {
      final name = info['name']?.toString() ?? '';
      final singer = info['singer']?.toString() ?? '';
      return Padding(
        padding: const EdgeInsetsDirectional.only(start: 16, end: 8),
        child: Row(children: [
          _Cover(info: info, hasMusic: hasMusic),
          const SizedBox(width: 12),
          Expanded(
            child: hasMusic
                ? Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Flexible(
                        child: DesktopSongCopyRegion(
                          name: name,
                          singer: singer,
                          child: DesktopHoverRegion(
                            onTap: openDesktopNowPlaying,
                            builder: (context, hover) => DesktopText(
                              name,
                              size: 14,
                              fontWeight: MuseloType.medium,
                              color: hover ? theme.tokens.accent : theme.tokens.label,
                              numberOfLines: 1,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      _LoveButton(musicId: info['id']),
                    ]),
                    const SizedBox(height: 3),
                    _StatusLine(info: info, singer: singer),
                  ])
                : DesktopText(context.t('player__idle'), size: 12, color: theme.tokens.labelTertiary, numberOfLines: 1),
          ),
        ]),
      );
    });
  }
}

/// 封面：悬停时盖一层并显示展开 / 收起箭头，点按打开或收起「正在播放」。
class _Cover extends StatelessWidget {
  final Map info;
  final bool hasMusic;
  const _Cover({required this.info, required this.hasMusic});

  @override
  Widget build(BuildContext context) {
    const size = 54.0;
    return ValueListenableBuilder<bool>(
      valueListenable: desktopNowPlayingOpen,
      builder: (context, open, _) => DesktopHoverRegion(
        onTap: hasMusic ? openDesktopNowPlaying : null,
        semanticLabel: hasMusic ? context.t('desktop_open_now_playing') : null,
        builder: (context, hover) => ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox.square(
            dimension: size,
            child: Stack(fit: StackFit.expand, children: [
              hasMusic
                  ? MuseloImage(
                      url: info['pic'] as String?,
                      width: size,
                      height: size,
                      onError: (url) {
                        setLoadErrorPicUrl(url);
                        setMusicInfo({'pic': null});
                      },
                    )
                  : const MuseloLogo.artwork(size: size),
              if (hasMusic && hover)
                ColoredBox(
                  color: const Color(0x66000000),
                  child: Icon(open ? CupertinoIcons.chevron_down : CupertinoIcons.chevron_up, size: 20, color: const Color(0xFFFFFFFF)),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// 歌名下面一行：加载状态（强调色）或歌手。
class _StatusLine extends StatelessWidget {
  final Map info;
  final String singer;
  const _StatusLine({required this.info, required this.singer});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return EventArgBuilder<dynamic>(
      event: stateEvent,
      eventName: 'playStateTextChanged',
      initialValue: () => playerState.statusText,
      builder: (context, status) {
        final text = status?.toString() ?? '';
        if (text.isNotEmpty) return DesktopText(text, size: 12, color: theme.tokens.accent, numberOfLines: 1);
        return DesktopSongCopyRegion(
          name: info['name']?.toString() ?? '',
          singer: singer,
          child: SingerLink(
            musicInfo: info,
            builder: (context, hover) => DesktopText(singer, size: 12, color: hover ? theme.tokens.accent : theme.tokens.labelSecondary, numberOfLines: 1),
          ),
        );
      },
    );
  }
}

/// 「我的收藏」心形：当前歌曲在收藏列表里时为实心。
class _LoveButton extends StatefulWidget {
  final dynamic musicId;
  const _LoveButton({required this.musicId});
  @override
  State<_LoveButton> createState() => _LoveButtonState();
}

class _LoveButtonState extends State<_LoveButton> {
  bool _loved = false;

  bool _compute() => getListMusicSync(ListIds.love).any((m) => m['id'] == widget.musicId);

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
  void didUpdateWidget(covariant _LoveButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.musicId != widget.musicId) _loved = _compute();
  }

  @override
  void dispose() {
    appEvent.off('myListMusicUpdate', _onListUpdate);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.theme.tokens;
    return DesktopIconButton(
      label: context.t(_loved ? 'desktop_unlove' : 'desktop_love'),
      size: 24,
      onTap: () {
        _loved ? uncollectMusic() : collectMusic();
        setState(() => _loved = !_loved);
      },
      child: Icon(
        _loved ? CupertinoIcons.heart_fill : CupertinoIcons.heart,
        size: 15,
        color: _loved ? tokens.favorite : tokens.labelSecondary,
      ),
    );
  }
}

class _Center extends StatelessWidget {
  const _Center();

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: _musicInfoBuilder(
          (context, info, hasMusic) => Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            _Transport(hasMusic: hasMusic),
            const SizedBox(height: 4),
            _Progress(enabled: hasMusic),
          ]),
        ),
      );
}

class _Transport extends StatelessWidget {
  final bool hasMusic;
  const _Transport({required this.hasMusic});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final secondary = theme.tokens.labelSecondary;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      PlayModeBtn(
        btn: ({required String icon, Color? color, required VoidCallback onPress, VoidCallback? onLongPress}) => DesktopIconButton(
          label: context.t('desktop_play_mode'),
          size: 32,
          onTap: onPress,
          child: MuseloIcon(icon, rawSize: 17, color: secondary),
        ),
      ),
      const SizedBox(width: 18),
      DesktopIconButton(
        label: context.t('play_prev'),
        shortcut: shortcutLabel('←'),
        size: 36,
        circle: true,
        onTap: hasMusic ? () => unawaited(playPrev()) : null,
        child: MuseloIcon('prevMusic', rawSize: 20, color: theme.tokens.label),
      ),
      const SizedBox(width: 14),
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
            // 只有「缓冲中」才转圈；歌词加载失败等其他提示不算。
            final loading = hasMusic && playing && status?.toString() == i18n.t('player__buffering');
            return DesktopIconButton(
              label: context.t(playing ? 'pause' : 'play'),
              shortcut: context.t('desktop_key_space'),
              size: 44,
              circle: true,
              // 实底用主题原色（accentSolid），前景 onAccent 按它选；accent 是为文字加深过的，填充会发灰。
              background: theme.tokens.accentSolid,
              onTap: hasMusic ? togglePlay : null,
              child: loading
                  ? CupertinoActivityIndicator(radius: 9, color: theme.tokens.onAccent)
                  // 播放三角形自绘、按重心居中：字形按包围盒居中会偏左，手调偏移在不同 DPI 下又对不准。
                  : playing
                      ? MuseloIcon('pause', rawSize: 18, color: theme.tokens.onAccent)
                      : PlayTriangleGlyph(size: 16, color: theme.tokens.onAccent),
            );
          },
        ),
      ),
      const SizedBox(width: 14),
      DesktopIconButton(
        label: context.t('play_next'),
        shortcut: shortcutLabel('→'),
        size: 36,
        circle: true,
        onTap: hasMusic ? () => unawaited(playNext()) : null,
        child: MuseloIcon('nextMusic', rawSize: 20, color: theme.tokens.label),
      ),
      const SizedBox(width: 18),
      ValueListenableBuilder<bool>(
        valueListenable: desktopNowPlayingOpen,
        builder: (context, open, _) => DesktopIconButton(
          label: context.t(open ? 'desktop_now_playing_close' : 'desktop_open_now_playing'),
          shortcut: shortcutLabel('L'),
          active: open,
          size: 32,
          onTap: hasMusic || open ? openDesktopNowPlaying : null,
          child: SongDetailGlyph(size: 20, color: open ? theme.tokens.accent : secondary),
        ),
      ),
    ]);
  }
}

class _Progress extends StatefulWidget {
  final bool enabled;
  const _Progress({required this.enabled});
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
  Widget build(BuildContext context) {
    final theme = context.theme;
    final timeStyle = TextStyle(fontSize: setDesktopSpText(11), color: theme.tokens.labelTertiary, fontFeatures: const [FontFeature.tabularFigures()]);
    return EventArgBuilder<dynamic>(
      event: stateEvent,
      eventName: 'playProgressChanged',
      initialValue: () => playerState.progress,
      builder: (context, progressInfo) {
        final p = progressInfo as Map;
        final max = _max;
        final value = _drag ?? (max > 0 ? ((p['progress'] as num?) ?? 0).toDouble().clamp(0.0, 1.0) : 0.0);
        final now = _drag != null ? _drag! * max : legacyProperty(p, 'nowPlayTime');
        return Row(children: [
          SizedBox(width: 44, child: Text(formatPlayTime2(now is num ? now : 0), textAlign: TextAlign.end, style: timeStyle)),
          const SizedBox(width: 10),
          Expanded(
            child: DesktopSlider(
              value: value,
              height: 14,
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
          const SizedBox(width: 10),
          SizedBox(width: 44, child: Text(formatPlayTime2(max), style: timeStyle)),
        ]);
      },
    );
  }
}

class _Extras extends StatelessWidget {
  final bool showSlider;
  const _Extras({required this.showSlider});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final color = theme.tokens.labelSecondary;
    return Row(mainAxisAlignment: MainAxisAlignment.end, children: [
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
              size: 32,
              onTap: toggleDesktopMute,
              child: Icon(icon, size: 18, color: color),
            ),
          );
        },
      ),
      if (showSlider) ...[
        const SizedBox(width: 4),
        const SizedBox(width: 104, child: _Volume()),
      ],
      const SizedBox(width: 12),
      SettingValueBuilder<dynamic>(
        settingKey: 'desktopLyric.enable',
        builder: (context, enabled) {
          final on = legacyTruthy(enabled);
          return DesktopIconButton(
            label: context.t(on ? 'desktop_floating_lyric_close' : 'desktop_floating_lyric_open'),
            shortcut: shortcutLabel('L', shift: true),
            active: on,
            size: 32,
            onTap: () => unawaited(toggleDesktopFloatingLyric()),
            child: DesktopLyricGlyph(size: 20, color: on ? theme.tokens.accent : color),
          );
        },
      ),
      const SizedBox(width: 4),
      ValueListenableBuilder<bool>(
        valueListenable: desktopQueueVisible,
        builder: (context, open, _) => DesktopIconButton(
          label: context.t('player_queue'),
          shortcut: shortcutLabel('P', shift: true),
          active: open,
          size: 32,
          onTap: toggleDesktopQueue,
          child: MuseloIcon('play-queue', rawSize: 19, color: open ? theme.tokens.accent : color),
        ),
      ),
      const SizedBox(width: 16),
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
