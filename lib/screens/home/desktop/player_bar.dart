import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../../components/common/icon.dart';
import '../../../components/common/image.dart';
import '../../../components/common/text.dart';
import '../../../components/glass/glass.dart';
import '../../../components/player/player_bar/components/event_arg_builder.dart';
import '../../../config/legacy_values.dart' show legacyNumber, legacyTruthy;
import '../../../core/common.dart' show updateSetting;
import '../../../core/player/play_info.dart' show setLoadErrorPicUrl, setMusicInfo;
import '../../../core/player/player.dart';
import '../../../event/app_event.dart';
import '../../../event/state_event.dart';
import '../../../lang/i18n.dart';
import '../../../navigation/navigation.dart';
import '../../../plugins/player/index.dart' show setVolume;
import '../../../store/common/state.dart';
import '../../../store/player/state.dart';
import '../../../store/setting/hook.dart';
import '../../../theme/theme.dart';
import '../../../theme/tokens/tokens.dart';
import '../../../utils/common.dart' show formatPlayTime2;
import '../../../utils/legacy_undefined.dart' show legacyProperty;
import '../../../utils/platform_features.dart' show isDesktopPlatform;
import '../../play_detail/components/btn_actions.dart' show PlayModeBtn;
import '../../play_detail/index.dart' show requestPlayDetailLyricPage;

/// 桌面版且窗口够宽（与首页侧边栏布局同一条件）时，用桌面播放栏代替手机迷你播放器。
bool useDesktopChrome(BuildContext context) => isDesktopPlatform && MediaQuery.sizeOf(context).width >= 720;

/// 桌面版底部播放栏的高度（逻辑像素，不含外边距）。
const double kDesktopPlayerBarHeight = 76;

void _openDetail() {
  if (!legacyTruthy(playerState.musicInfo['id'])) return;
  requestPlayDetailLyricPage();
  pushPlayDetailScreen(commonState.componentIds['home']);
}

/// 桌面版常驻底部播放栏：左侧当前歌曲（点按进入播放详情），中间上一首 / 播放 / 下一首与可点按、可拖动的进度条，
/// 右侧播放模式、音量与歌词入口。没有歌曲时控件置灰，显示应用图标。
class DesktopPlayerBar extends StatelessWidget {
  const DesktopPlayerBar({super.key});

  @override
  Widget build(BuildContext context) => GlassSurface(
        grouped: true,
        radius: MuseloRadius.scaled(18),
        child: SizedBox(
          height: kDesktopPlayerBarHeight,
          child: EventArgBuilder<dynamic>(
            event: stateEvent,
            eventName: 'playerMusicInfoChanged',
            initialValue: () => playerState.musicInfo,
            builder: (context, musicInfo) {
              final info = musicInfo as Map;
              final hasMusic = legacyTruthy(info['id']);
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(children: [
                  Expanded(flex: 4, child: _NowPlaying(info: info, hasMusic: hasMusic)),
                  const SizedBox(width: 16),
                  Expanded(flex: 5, child: _Transport(hasMusic: hasMusic)),
                  const SizedBox(width: 16),
                  Expanded(flex: 4, child: _Extras(hasMusic: hasMusic)),
                ]),
              );
            },
          ),
        ),
      );
}

class _NowPlaying extends StatelessWidget {
  final Map info;
  final bool hasMusic;
  const _NowPlaying({required this.info, required this.hasMusic});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final name = info['name']?.toString() ?? '';
    final singer = info['singer']?.toString() ?? '';
    const pic = 52.0;
    final radius = BorderRadius.circular(MuseloRadius.scaled(8));
    return _Hoverable(
      onTap: hasMusic ? _openDetail : null,
      semanticLabel: hasMusic ? '$name $singer' : 'Muselo',
      builder: (context, hover) => Row(children: [
        hasMusic
            ? MuseloImage(
                url: info['pic'] as String?,
                width: pic,
                height: pic,
                borderRadius: radius,
                onError: (url) {
                  setLoadErrorPicUrl(url);
                  setMusicInfo({'pic': null});
                },
              )
            : ClipRRect(borderRadius: radius, child: Image.asset('assets/images/muselo-logo.png', width: pic, height: pic, fit: BoxFit.cover)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            MuseloText(
              hasMusic ? name : 'Muselo',
              size: 14,
              fontWeight: MuseloType.semibold,
              color: hover && hasMusic ? MuseloGlass.accent(theme) : theme.tokens.label,
              numberOfLines: 1,
            ),
            const SizedBox(height: 3),
            EventArgBuilder<dynamic>(
              event: stateEvent,
              eventName: 'playStateTextChanged',
              initialValue: () => playerState.statusText,
              builder: (context, status) {
                final text = status?.toString() ?? '';
                final busy = hasMusic && text.isNotEmpty;
                return MuseloText(
                  busy ? text : hasMusic ? (singer.isNotEmpty ? singer : '-') : context.t('player__idle'),
                  size: 12,
                  color: busy ? MuseloGlass.accent(theme) : theme.tokens.labelSecondary,
                  numberOfLines: 1,
                );
              },
            ),
          ]),
        ),
      ]),
    );
  }
}

class _Transport extends StatelessWidget {
  final bool hasMusic;
  const _Transport({required this.hasMusic});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final accent = MuseloGlass.accent(theme);
    return Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        _IconBtn(
          label: context.t('play_prev'),
          disabled: !hasMusic,
          onTap: () => playPrev(),
          child: MuseloIcon('prevMusic', rawSize: 18, color: theme.tokens.label),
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
              final loading = hasMusic && isPlay == true && (status?.toString() ?? '').isNotEmpty;
              return _IconBtn(
                label: context.t(isPlay == true ? 'pause' : 'play'),
                disabled: !hasMusic,
                size: 40,
                background: accent,
                onTap: togglePlay,
                child: loading
                    ? CupertinoActivityIndicator(radius: 8, color: theme.tokens.onAccent)
                    : MuseloIcon(isPlay == true ? 'pause' : 'play', rawSize: 16, color: theme.tokens.onAccent),
              );
            },
          ),
        ),
        const SizedBox(width: 14),
        _IconBtn(
          label: context.t('play_next'),
          disabled: !hasMusic,
          onTap: () => playNext(),
          child: MuseloIcon('nextMusic', rawSize: 18, color: theme.tokens.label),
        ),
      ]),
      const SizedBox(height: 4),
      _Progress(enabled: hasMusic),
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
    return EventArgBuilder<dynamic>(
      event: stateEvent,
      eventName: 'playProgressChanged',
      initialValue: () => playerState.progress,
      builder: (context, progressInfo) {
        final p = progressInfo as Map;
        final max = _max;
        final value = _drag ?? (max > 0 ? ((p['progress'] as num?) ?? 0).toDouble().clamp(0.0, 1.0) : 0.0);
        final now = _drag != null ? _drag! * max : legacyProperty(p, 'nowPlayTime');
        final timeStyle = theme.tokens.labelSecondary;
        return Row(children: [
          SizedBox(width: 44, child: MuseloText(formatPlayTime2(now is num ? now : 0), size: 11, color: timeStyle, textAlign: TextAlign.right)),
          const SizedBox(width: 8),
          Expanded(
            child: DesktopSlider(
              value: value,
              enabled: widget.enabled && max > 0,
              semanticLabel: context.t('desktop_progress'),
              onChanged: (v) => setState(() => _drag = v),
              onChangeEnd: (v) {
                setState(() => _drag = null);
                if (_max > 0) appEvent.setProgress(v * _max);
              },
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(width: 44, child: MuseloText(formatPlayTime2(max), size: 11, color: timeStyle)),
        ]);
      },
    );
  }
}

class _Extras extends StatelessWidget {
  final bool hasMusic;
  const _Extras({required this.hasMusic});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final color = theme.tokens.labelSecondary;
    return Row(mainAxisAlignment: MainAxisAlignment.end, children: [
      PlayModeBtn(
        btn: ({required String icon, Color? color, required VoidCallback onPress, VoidCallback? onLongPress}) => _IconBtn(
          label: context.t('desktop_play_mode'),
          onTap: onPress,
          child: MuseloIcon(icon, rawSize: 17, color: theme.tokens.labelSecondary),
        ),
      ),
      const SizedBox(width: 6),
      _IconBtn(
        label: context.t('play_detail_tab_lyric'),
        disabled: !hasMusic,
        onTap: _openDetail,
        child: Icon(CupertinoIcons.quote_bubble, size: 18, color: color),
      ),
      const SizedBox(width: 10),
      Icon(CupertinoIcons.speaker_2_fill, size: 16, color: color),
      const SizedBox(width: 8),
      const SizedBox(width: 110, child: _Volume()),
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
          onChanged: (v) {
            setState(() => _drag = v);
            setVolume(v);
          },
          onChangeEnd: (v) {
            setState(() => _drag = null);
            updateSetting({'player.volume': (v * 100).truncate() / 100});
          },
        ),
      );
}

/// 指针用的细滑条：悬停时加粗并显示圆钮，点按直接跳到该位置，拖动时连续回调，松开时 [onChangeEnd]。
/// 也可用键盘左右方向键调整（每次 5%）。
class DesktopSlider extends StatefulWidget {
  final double value;
  final bool enabled;
  final String semanticLabel;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;
  const DesktopSlider({
    super.key,
    required this.value,
    required this.onChanged,
    required this.onChangeEnd,
    required this.semanticLabel,
    this.enabled = true,
  });
  @override
  State<DesktopSlider> createState() => _DesktopSliderState();
}

class _DesktopSliderState extends State<DesktopSlider> {
  bool _hover = false;
  bool _dragging = false;
  double _width = 1;

  double _at(Offset local) => (local.dx / _width).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final active = widget.enabled && (_hover || _dragging);
    final v = widget.value.clamp(0.0, 1.0);
    return Semantics(
      slider: true,
      label: widget.semanticLabel,
      value: '${(v * 100).round()}%',
      enabled: widget.enabled,
      child: MouseRegion(
        cursor: widget.enabled ? SystemMouseCursors.click : MouseCursor.defer,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: widget.enabled ? (d) => widget.onChangeEnd(_at(d.localPosition)) : null,
          onHorizontalDragStart: widget.enabled
              ? (d) {
                  setState(() => _dragging = true);
                  widget.onChanged(_at(d.localPosition));
                }
              : null,
          onHorizontalDragUpdate: widget.enabled ? (d) => widget.onChanged(_at(d.localPosition)) : null,
          onHorizontalDragEnd: widget.enabled
              ? (_) {
                  setState(() => _dragging = false);
                  widget.onChangeEnd(widget.value);
                }
              : null,
          child: SizedBox(
            height: 18,
            child: LayoutBuilder(builder: (context, c) {
              _width = c.maxWidth <= 0 ? 1 : c.maxWidth;
              final track = active ? 5.0 : 3.0;
              const knob = 12.0;
              return Stack(alignment: Alignment.centerLeft, clipBehavior: Clip.none, children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  height: track,
                  decoration: BoxDecoration(color: theme.tokens.controlTrack, borderRadius: BorderRadius.circular(track)),
                ),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  height: track,
                  width: _width * v,
                  decoration: BoxDecoration(
                    color: widget.enabled ? theme.tokens.accent : theme.tokens.labelDisabled,
                    borderRadius: BorderRadius.circular(track),
                  ),
                ),
                if (active)
                  Positioned(
                    left: _width * v - knob / 2,
                    child: Container(
                      width: knob,
                      height: knob,
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFFFF),
                        shape: BoxShape.circle,
                        boxShadow: [BoxShadow(color: theme.tokens.shadow, blurRadius: 4, offset: const Offset(0, 1))],
                      ),
                    ),
                  ),
              ]);
            }),
          ),
        ),
      ),
    );
  }
}

/// 鼠标悬停时变色的点按区域。
class _Hoverable extends StatefulWidget {
  final VoidCallback? onTap;
  final String semanticLabel;
  final Widget Function(BuildContext context, bool hover) builder;
  const _Hoverable({required this.onTap, required this.semanticLabel, required this.builder});
  @override
  State<_Hoverable> createState() => _HoverableState();
}

class _HoverableState extends State<_Hoverable> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) => Semantics(
        button: widget.onTap != null,
        label: widget.semanticLabel,
        child: MouseRegion(
          cursor: widget.onTap != null ? SystemMouseCursors.click : MouseCursor.defer,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: widget.onTap, child: widget.builder(context, _hover)),
        ),
      );
}

/// 圆形图标按钮：悬停浅色底，禁用时半透明。
class _IconBtn extends StatefulWidget {
  final String label;
  final VoidCallback onTap;
  final Widget child;
  final bool disabled;
  final double size;
  final Color? background;
  const _IconBtn({required this.label, required this.onTap, required this.child, this.disabled = false, this.size = 32, this.background});
  @override
  State<_IconBtn> createState() => _IconBtnState();
}

class _IconBtnState extends State<_IconBtn> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final bg = widget.background;
    final fill = bg != null
        ? (_hover && !widget.disabled ? Color.lerp(bg, const Color(0xFFFFFFFF), 0.12)! : bg)
        : (_hover && !widget.disabled ? theme.tokens.highlight : const Color(0x00000000));
    return Semantics(
      button: true,
      enabled: !widget.disabled,
      label: widget.label,
      excludeSemantics: true,
      child: MouseRegion(
        cursor: widget.disabled ? MouseCursor.defer : SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.disabled ? null : widget.onTap,
          child: Opacity(
            opacity: widget.disabled ? 0.4 : 1,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              width: widget.size,
              height: widget.size,
              decoration: BoxDecoration(color: fill, shape: BoxShape.circle),
              alignment: Alignment.center,
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}
