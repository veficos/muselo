import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/widgets.dart';

import '../../../components/common/button.dart';
import '../../../components/common/icon.dart';
import '../../../components/common/image.dart';
import '../../../components/common/logo.dart';
import '../../../components/common/text.dart';
import '../../../components/glass/chrome_inset.dart';
import '../../../components/glass/glass.dart';
import '../../../components/ios/ios_theme.dart';
import '../../../components/player/player_bar/components/event_arg_builder.dart';
import '../../../components/player/player_bar/components/pic.dart' show playDetailPicHeroTag;
import '../../../config/constant.dart';
import '../../../config/legacy_values.dart' show legacyTruthy;
import '../../../core/common.dart';
import '../../../core/player/play_info.dart';
import '../../../core/player/player.dart';
import '../../../event/app_event.dart';
import '../../../event/state_event.dart';
import '../../../lang/i18n.dart';
import '../../../navigation/navigation.dart';
import '../../play_detail/components/jump_to_list.dart' show showPlayingInList;
import '../../play_detail/index.dart' show requestPlayDetailLyricPage;
import '../../../utils/platform_features.dart' show isDesktopPlatform;
import '../../../store/common/hook.dart';
import '../../../store/common/state.dart';
import '../../../store/player/state.dart';
import '../../../store/setting/hook.dart' show SettingValueBuilder;
import '../../../theme/theme.dart';
import '../../../utils/hooks/use_keyboard.dart';
import '../../../utils/common.dart' show formatPlayTime2;
import '../../../utils/legacy_undefined.dart' show legacyProperty;
import '../../../utils/pixel_ratio.dart';
import '../../../utils/tools.dart';
import '../../../theme/tokens/tokens.dart';

/// 首页底部浮动玻璃区（迷你播放器胶囊、导航胶囊）的尺寸，均已按框架缩放比例换算。
class HomeChromeMetrics {
  HomeChromeMetrics._();
  static double get player => scaleChromeH(64);
  static double get nav => scaleChromeH(60);
  static double get gap => scaleChromeH(8);
  static double get margin => scaleChromeW(12);
  static double get bottom => scaleChromeH(10);

  /// 胶囊下沿到屏幕底边的实际距离。
  ///
  /// iOS 全面屏底部有约 34pt 的 home indicator 区，整段让开再加 [bottom] 会在胶囊下留出一大块空白，
  /// 所以与系统浮动标签栏一样只让出约六成，胶囊下沿贴近指示条。Android 的三键导航栏会遮挡内容，仍完整避让。
  static double bottomOf(BuildContext context) {
    final system = MediaQuery.paddingOf(context).bottom;
    if (defaultTargetPlatform == TargetPlatform.iOS && system > 0) return math.max(system * 0.6, bottom);
    return bottom + system;
  }

  /// 竖屏时两层胶囊的总遮挡高度（不含系统底部区域）。
  static double get vertical => player + gap + nav + bottom;

  /// 竖屏且没有歌曲时只剩导航胶囊的遮挡高度。
  static double get verticalNavOnly => nav + bottom;

  /// 横屏时胶囊并排为一行的遮挡高度。
  static double get horizontal => nav + bottom;
}

// 是否已有歌曲；迷你播放器只在有歌曲时显示。
bool _hasMusic(dynamic info) => info is Map && legacyTruthy(info['id']);

// 监听当前歌曲并把 hasMusic 交给 builder。它始终留在组件树中，有无歌曲切换时只改变传入的值。
class _HasMusicBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, bool hasMusic) builder;
  const _HasMusicBuilder({required this.builder});
  @override
  Widget build(BuildContext context) => EventArgBuilder<dynamic>(
        event: stateEvent,
        eventName: 'playerMusicInfoChanged',
        initialValue: () => playerState.musicInfo,
        builder: (context, info) => builder(context, _hasMusic(info)),
      );
}

/// 通过 [ChromeInset] 告诉内容区底部被浮动胶囊遮挡的高度。
///
/// 首页路由是 edge-to-edge 的（不套底部 SafeArea），遮挡高度为胶囊加上到屏幕底边的距离；竖屏没有歌曲时只算导航胶囊。
/// 键盘弹出时胶囊隐藏，遮挡为 0，改为按 SafeArea 的行为留出系统底部 padding。
class HomeChromeInset extends StatelessWidget {
  final Widget child;
  final bool horizontal;
  const HomeChromeInset({super.key, required this.child, this.horizontal = false});

  @override
  Widget build(BuildContext context) => _HasMusicBuilder(
        builder: (context, hasMusic) => KeyboardBuilder(builder: (context, keyboard) {
          final system = MediaQuery.paddingOf(context).bottom;
          final shown = keyboard.keyboardShown;
          final chrome = horizontal
              ? HomeChromeMetrics.horizontal
              : (hasMusic ? HomeChromeMetrics.vertical : HomeChromeMetrics.verticalNavOnly);
          final inset = shown ? 0.0 : chrome - HomeChromeMetrics.bottom + HomeChromeMetrics.bottomOf(context) + scaleChromeH(8);
          return ChromeInset(
            bottom: inset,
            child: Padding(
              padding: EdgeInsets.only(bottom: shown ? system : 0),
              child: MediaQuery.removePadding(context: context, removeBottom: true, child: child),
            ),
          );
        }),
      );
}

/// 临时替换首页底部玻璃区（迷你播放器和标签栏）的工具栏，例如收藏列表多选时的操作栏；设为 null 恢复。
///
/// 与 iOS 编辑模式一致：标签栏让位给工具栏，操作放在拇指够得到的底部。
final homeBottomToolbar = ValueNotifier<Widget?>(null);

/// 首页底部浮动玻璃区。竖屏时迷你播放器叠在导航胶囊上方，横屏时两者并排。
///
/// 没有歌曲时不显示迷你播放器，只保留导航胶囊；[homeBottomToolbar] 有值时整块换成该工具栏；键盘弹出时隐藏。
class HomeBottomChrome extends StatelessWidget {
  final bool horizontal;
  const HomeBottomChrome({super.key, this.horizontal = false});

  @override
  Widget build(BuildContext context) {
    return KeyboardBuilder(builder: (context, keyboard) {
      if (keyboard.keyboardShown) return const SizedBox.shrink();
      return ValueListenableBuilder<Widget?>(
        valueListenable: homeBottomToolbar,
        builder: (context, toolbar, _) => AnimatedSwitcher(
          duration: MuseloMotion.of(context, MuseloMotion.standard),
          switchInCurve: MuseloMotion.standardCurve,
          switchOutCurve: MuseloMotion.standardCurve,
          layoutBuilder: (current, previous) => Stack(alignment: Alignment.bottomCenter, children: [...previous, ?current]),
          child: toolbar != null
              ? KeyedSubtree(
                  key: const ValueKey('toolbar'),
                  child: Padding(
                    padding: EdgeInsetsDirectional.fromSTEB(HomeChromeMetrics.margin, 0, HomeChromeMetrics.margin, HomeChromeMetrics.bottomOf(context)),
                    child: GlassLayer(tintAmount: 0.62, child: toolbar),
                  ),
                )
              : KeyedSubtree(
                  key: const ValueKey('chrome'),
                  child: _HasMusicBuilder(builder: (context, hasMusic) => _build(context, hasMusic)),
                ),
        ),
      );
    });
  }

  Widget _build(BuildContext context, bool hasMusic) {
    final m = HomeChromeMetrics.margin;
    final duration = MuseloMotion.of(context, MuseloMotion.standard);
    final content = horizontal
        ? (hasMusic
            ? Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                const Expanded(flex: 5, child: GlassMiniPlayer(height: null)),
                SizedBox(width: HomeChromeMetrics.gap),
                const Expanded(flex: 6, child: GlassNavCapsule()),
              ])
            : const Align(
                alignment: Alignment.bottomCenter,
                heightFactor: 1,
                child: FractionallySizedBox(widthFactor: 6 / 11, child: GlassNavCapsule()),
              ))
        : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AnimatedSwitcher(
              duration: duration,
              switchInCurve: MuseloMotion.standardCurve,
              switchOutCurve: MuseloMotion.standardCurve,
              layoutBuilder: (current, previous) => Stack(
                alignment: Alignment.bottomCenter,
                clipBehavior: Clip.none,
                children: [...previous, ?current],
              ),
              transitionBuilder: (child, a) => FadeTransition(
                opacity: a,
                child: AnimatedBuilder(
                  animation: a,
                  builder: (context, child) => Align(alignment: Alignment.bottomCenter, heightFactor: a.value, child: child),
                  child: child,
                ),
              ),
              child: hasMusic
                  ? Column(key: const ValueKey(true), mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      const GlassMiniPlayer(),
                      SizedBox(height: HomeChromeMetrics.gap),
                    ])
                  : const SizedBox(key: ValueKey(false), width: double.infinity),
            ),
            const GlassNavCapsule(),
          ]);
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(m, 0, m, HomeChromeMetrics.bottomOf(context)),
      child: GlassLayer(tintAmount: 0.62, child: content),
    );
  }
}

/// 首页之外的页面（如歌单详情）底部的浮动迷你播放器，与首页是同一个玻璃胶囊。
///
/// 有歌曲时才显示，底部避让系统导航栏；键盘弹出时和桌面端不显示。
class FloatingMiniPlayer extends StatelessWidget {
  final String visibleName;
  const FloatingMiniPlayer({super.key, required this.visibleName});

  @override
  Widget build(BuildContext context) => KeyboardBuilder(builder: (context, keyboard) {
        // 桌面版的播放控制常驻在窗口底部的播放条（desktop/shell/player_bar.dart），页面里不再叠迷你播放器。
        if (keyboard.keyboardShown || isDesktopPlatform) return const SizedBox.shrink();
        return _HasMusicBuilder(builder: (context, hasMusic) {
          if (!hasMusic) return const SizedBox.shrink();
          final m = HomeChromeMetrics.margin;
          return Padding(
            padding: EdgeInsetsDirectional.fromSTEB(m, 0, m, HomeChromeMetrics.bottomOf(context)),
            child: GlassLayer(tintAmount: 0.62, child: GlassMiniPlayer(visibleName: visibleName)),
          );
        });
      });
}

/// 用于首页之外、不登记 componentId 的二级页面（网盘浏览、本地音乐、下载）：内容铺满整屏，底部叠一个
/// [FloatingMiniPlayer]。
///
/// 这些页面不登记 componentId，页面栈中可见的仍是首页，所以沿用首页的可见性名，进入播放详情时同样会暂停进度刷新。
/// 外层 PageContent 需设 `bottomSafeArea: false`，滚动内容底部用 [floatingMiniPlayerInset] 为胶囊留出空间。
class FloatingMiniPlayerOverlay extends StatelessWidget {
  final Widget child;
  const FloatingMiniPlayerOverlay({super.key, required this.child});

  @override
  Widget build(BuildContext context) => Stack(children: [
        Positioned.fill(child: MediaQuery.removePadding(context: context, removeBottom: true, child: child)),
        const Positioned(left: 0, right: 0, bottom: 0, child: FloatingMiniPlayer(visibleName: ComponentIds.home)),
      ]);
}

/// 叠了 [FloatingMiniPlayerOverlay] 的页面中，滚动内容底部需要额外留出的高度（胶囊加到屏幕底边的距离）。
/// 桌面端不显示胶囊，只留 16。
double floatingMiniPlayerInset(BuildContext context) => isDesktopPlatform
    ? 16
    : HomeChromeMetrics.player + HomeChromeMetrics.bottomOf(context) + scaleChromeH(8);

/// 迷你播放器胶囊：封面、歌名/歌手、细进度条、播放/暂停和下一首。
///
/// 轻点封面或文字进入播放详情（歌词页），长按在列表中定位正在播放的歌曲；
/// 允许时左右拖动胶囊可预览并调整播放进度，松手才跳转。
class GlassMiniPlayer extends StatefulWidget {
  /// 为 null 时使用导航胶囊的高度（横屏并排时）；其他值时使用播放器胶囊高度。
  final double? height;

  /// 所在页面的 componentId 名，页面不可见时暂停进度刷新。首页之外的页面（如歌单详情）传自己的名字。
  final String visibleName;
  const GlassMiniPlayer({super.key, this.height = -1, this.visibleName = ComponentIds.home});
  @override
  State<GlassMiniPlayer> createState() => _GlassMiniPlayerState();
}

class _GlassMiniPlayerState extends State<GlassMiniPlayer> with PageVisibleListener {
  bool _autoUpdate = true;

  // 横向拖动时的预览进度（0~1），null 表示未在拖动；松手时才真正跳转。
  double? _dragProgress;
  double _trackWidth = 1;

  double get _maxPlayTime {
    final v = legacyProperty(playerState.progress, 'maxPlayTime');
    return v is num ? v.toDouble() : 0;
  }

  void _onDragStart(DragStartDetails _) {
    if (_maxPlayTime <= 0) return;
    final p = legacyProperty(playerState.progress, 'progress');
    IosHaptics.selection();
    setState(() => _dragProgress = (p is num ? p.toDouble() : 0.0).clamp(0.0, 1.0));
  }

  void _onDragUpdate(DragUpdateDetails d) {
    final p = _dragProgress;
    if (p == null) return;
    setState(() => _dragProgress = (p + d.delta.dx / _trackWidth).clamp(0.0, 1.0));
  }

  void _onDragEnd([DragEndDetails? _]) {
    final p = _dragProgress;
    if (p == null) return;
    final max = _maxPlayTime;
    setState(() => _dragProgress = null);
    if (max > 0) {
      appEvent.setProgress(p * max);
    }
  }

  @override
  void initState() {
    super.initState();
    listenPageVisible([widget.visibleName], (visible) {
      if (mounted) setState(() => _autoUpdate = visible);
    });
  }

  void _openDetail(Map info) {
    if (!legacyTruthy(info['id'])) return;
    requestPlayDetailLyricPage();
    pushPlayDetailScreen(commonState.componentIds['home']);
  }

  // 长按：在列表中查看（播放详情页的歌名、播放队列面板里也有同样的入口）。
  void _jumpToList() => showPlayingInList();

  // ChromeTextScaling：系统文字大小与用户字号叠加后封顶到 kChromeScaleCap。
  @override
  Widget build(BuildContext context) => ChromeTextScaling(
        // 对应设置 › 基本 ›「允许通过底栏进度条调整播放进度」；关掉后左右拖动不再调进度，防止误触。
        child: SettingValueBuilder<dynamic>(
          settingKey: 'common.allowProgressBarSeek',
          builder: (context, seek) => _build(context, seek != false),
        ),
      );

  Widget _build(BuildContext context, bool seekable) {
    final theme = context.theme;
    final h = widget.height == null ? HomeChromeMetrics.nav : HomeChromeMetrics.player;
    final pic = h - scaleChromeH(16);
    return EventArgBuilder<dynamic>(
        event: stateEvent,
        eventName: 'playerMusicInfoChanged',
        initialValue: () => playerState.musicInfo,
        builder: (context, musicInfo) {
          final info = musicInfo as Map;
          final hasMusic = legacyTruthy(info['id']);
          final name = info['name']?.toString() ?? '';
          final singer = info['singer']?.toString() ?? '';
          final drag = hasMusic ? _dragProgress : null;
          final subtitle = drag != null
              ? '${formatPlayTime2(drag * _maxPlayTime)} / ${formatPlayTime2(_maxPlayTime)}'
              : hasMusic ? (singer.isNotEmpty ? singer : '-') : context.t('player__idle');
          final drags = hasMusic && seekable;
          return GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragStart: drags ? _onDragStart : null,
            onHorizontalDragUpdate: drags ? _onDragUpdate : null,
            onHorizontalDragEnd: drags ? _onDragEnd : null,
            onHorizontalDragCancel: drags ? _onDragEnd : null,
            child: GlassSurface(
              grouped: true,
              radius: h / 2,
              child: SizedBox(
                height: h,
                child: Stack(children: [
                  Padding(
                    padding: EdgeInsetsDirectional.only(start: (MuseloSpace.sm * chromeFactor), end: (MuseloSpace.xs * chromeFactor)),
                    child: Row(children: [
                      MuseloTouchableOpacity(
                        activeOpacity: 0.7,
                        onPress: () => _openDetail(info),
                        onLongPress: _jumpToList,
                        child: hasMusic
                            ? MuseloImage(
                                url: info['pic'] as String?,
                                width: pic,
                                height: pic,
                                borderRadius: BorderRadius.circular(pic / 2),
                                heroTag: playDetailPicHeroTag,
                                onError: (url) {
                                  setLoadErrorPicUrl(url);
                                  setMusicInfo({'pic': null});
                                },
                              )
                            : MuseloLogo.artwork(size: pic),
                      ),
                      Expanded(
                        child: MuseloTouchableOpacity(
                          activeOpacity: 0.7,
                          onPress: () => _openDetail(info),
                          onLongPress: _jumpToList,
                          child: Padding(
                            padding: EdgeInsets.symmetric(horizontal: (MuseloSpace.md * chromeFactor)),
                            child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                              MuseloText(
                                hasMusic ? name : 'Muselo',
                                size: MuseloType.ptText * chromeFactor,
                                fontWeight: MuseloType.semibold,
                                color: MuseloGlass.foreground(theme),
                                numberOfLines: 1,
                              ),
                              SizedBox(height: (MuseloSpace.hair * chromeFactor) / 2),
                              // 缓冲时副标题换成状态文字（强调色），结束后恢复为歌手名；拖动进度时优先显示时间。
                              _StatusBuilder(
                                builder: (context, status) {
                                  final busy = drag == null && hasMusic && status != null;
                                  return MuseloText(
                                    busy ? status : subtitle,
                                    size: MuseloType.ptCaption * chromeFactor,
                                    color: drag != null || busy ? MuseloGlass.accent(theme) : MuseloGlass.foregroundMuted(theme),
                                    numberOfLines: 1,
                                  );
                                },
                              ),
                            ]),
                          ),
                        ),
                      ),
                      EventArgBuilder<dynamic>(
                        event: stateEvent,
                        eventName: 'playStateChanged',
                        initialValue: () => playerState.isPlay,
                        builder: (context, isPlay) => _CtrlBtn(
                          label: i18n.t(isPlay == true ? 'pause' : 'play'),
                          disabled: !hasMusic,
                          onPress: () {
                            togglePlay();
                          },
                          // 缓冲时播放键换成转圈，仍可点按暂停或继续。
                          child: _StatusBuilder(
                            builder: (context, status) {
                              final busy = hasMusic && status != null;
                              return AnimatedSwitcher(
                                duration: MuseloMotion.of(context, MuseloMotion.fast),
                                transitionBuilder: (c, a) => ScaleTransition(scale: a, child: FadeTransition(opacity: a, child: c)),
                                child: busy
                                    ? CupertinoActivityIndicator(
                                        key: const ValueKey('busy'),
                                        radius: scaleChromeW(MuseloIconSize.lg - 2) * 0.42,
                                        color: MuseloGlass.accent(theme),
                                      )
                                    : MuseloIcon(
                                        isPlay == true ? 'pause' : 'play',
                                        key: ValueKey(isPlay == true),
                                        size: (MuseloIconSize.lg - 2) * chromeFactor,
                                        color: MuseloGlass.accent(theme),
                                      ),
                              );
                            },
                          ),
                        ),
                      ),
                      _CtrlBtn(
                        label: i18n.t('play_next'),
                        disabled: !hasMusic,
                        onPress: () {
                          playNext();
                        },
                        child: MuseloIcon('nextMusic', size: (MuseloIconSize.lg - 2) * chromeFactor, color: MuseloGlass.accent(theme)),
                      ),
                    ]),
                  ),
                  if (hasMusic)
                    Positioned(
                      left: h / 2,
                      right: h / 2,
                      bottom: scaleChromeH(drag != null ? 3 : 5),
                      height: drag != null ? 4 : 2.5,
                      child: LayoutBuilder(builder: (context, c) {
                        _trackWidth = math.max(c.maxWidth, 1);
                        return _MiniProgress(autoUpdate: _autoUpdate, dragProgress: drag);
                      }),
                    ),
                ]),
              ),
            ),
          );
        },
    );
  }
}

// 播放状态文字为「缓冲中」时把它传给 builder（迷你播放器据此转圈）；其他状态文字（空、出错、播完、歌词提示）传 null。
class _StatusBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, String? busyStatus) builder;
  const _StatusBuilder({required this.builder});

  static String? _busy(String text) => text.isNotEmpty && text == i18n.t('player__buffering') ? text : null;

  @override
  Widget build(BuildContext context) => EventArgBuilder<dynamic>(
        event: stateEvent,
        eventName: 'playStateTextChanged',
        initialValue: () => playerState.statusText,
        builder: (context, text) => builder(context, _busy(text?.toString() ?? '')),
      );
}

// 迷你播放器上的控制按钮，点击区域为标准触控尺寸。
class _CtrlBtn extends StatelessWidget {
  final Widget child;
  final String label;
  final VoidCallback onPress;
  final bool disabled;
  const _CtrlBtn({required this.child, required this.label, required this.onPress, this.disabled = false});
  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        enabled: !disabled,
        label: label,
        excludeSemantics: true,
        child: Opacity(
          opacity: disabled ? 0.4 : 1,
          child: MuseloTouchableOpacity(
            activeOpacity: 0.5,
            disabled: disabled,
            onPress: onPress,
            child: SizedBox.square(dimension: scaleChromeH(MuseloSize.ptTouchTarget), child: Center(child: child)),
          ),
        ),
      );
}

// 胶囊底部的细进度条；拖动时显示预览进度，页面不可见时停止刷新。
class _MiniProgress extends StatelessWidget {
  final bool autoUpdate;
  final double? dragProgress;
  const _MiniProgress({required this.autoUpdate, this.dragProgress});
  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return EventArgBuilder<dynamic>(
      event: stateEvent,
      eventName: 'playProgressChanged',
      enabled: autoUpdate,
      shouldUpdate: isActive,
      initialValue: () => playerState.progress,
      builder: (context, progressInfo) {
        final p = progressInfo as Map;
        final maxPlayTime = legacyProperty(p, 'maxPlayTime');
        final progress = dragProgress ??
            (maxPlayTime is num && maxPlayTime > 0 ? ((p['progress'] as num?) ?? 0).toDouble().clamp(0.0, 1.0) : 0.0);
        return ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: Stack(children: [
            Positioned.fill(child: ColoredBox(color: theme.tokens.controlTrack)),
            FractionallySizedBox(widthFactor: progress, heightFactor: 1, child: ColoredBox(color: theme.tokens.accent)),
          ]),
        );
      },
    );
  }
}

/// 手机端的导航胶囊（标签栏）：[navMenus] 中的各标签加一个滑动的选中指示器。
///
/// 搜索不在这里，入口在首页右上角。标签固定不变：没有平台源时首页、排行榜照常显示，页面里是空状态
/// （遵循 HIG 标签栏规范，不隐藏、不禁用标签）。在搜索页时没有标签处于选中状态。
class GlassNavCapsule extends StatelessWidget {
  const GlassNavCapsule({super.key});

  // ChromeTextScaling：系统文字大小与用户字号叠加后封顶到 kChromeScaleCap。
  @override
  Widget build(BuildContext context) => ChromeTextScaling(child: Builder(builder: _build));

  Widget _build(BuildContext context) {
    final theme = context.theme;
    final h = HomeChromeMetrics.nav;
    final pad = scaleChromeW(4);
    return SizedBox(
      height: h,
      child: GlassSurface(
        grouped: true,
        radius: h / 2,
        child: NavActiveIdBuilder(builder: (context, activeId) {
          final index = navMenus.indexWhere((m) => m.id == activeId);
          return Padding(
            padding: EdgeInsets.all(pad),
            child: LayoutBuilder(builder: (context, c) {
              final w = c.maxWidth / navMenus.length;
              return Stack(children: [
                if (index >= 0)
                  AnimatedPositioned(
                    duration: MuseloMotion.of(context, MuseloMotion.indicator),
                    curve: MuseloMotion.indicatorCurve,
                    left: w * index,
                    top: 0,
                    bottom: 0,
                    width: w,
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: MuseloGlass.accentWash(theme), borderRadius: BorderRadius.circular((h - pad * 2) / 2)),
                    ),
                  ),
                Row(children: [
                  for (final m in navMenus)
                    Expanded(child: _NavItem(id: m.id, active: m.id == activeId)),
                ]),
              ]);
            }),
          );
        }),
      ),
    );
  }
}

// 导航图标（SF Symbols 风格），每项为（线框, 实心）。默认未选中用线框、选中用实心，与 iOS 标签栏一致；
// 主题的图标风格可以把它们统一为线框或实心（见 styledIcon）。
const _navIcons = <String, (IconData, IconData)>{
  'nav_songlist': (CupertinoIcons.house, CupertinoIcons.house_fill),
  'nav_top': (CupertinoIcons.chart_bar, CupertinoIcons.chart_bar_fill),
  // 收藏标签代表「列表库」，用叠层图标而不是红心，与其中的「我的收藏」列表区分开（同 PC 侧边栏）。
  'nav_love': (CupertinoIcons.square_stack, CupertinoIcons.square_stack_fill),
  'nav_setting': (CupertinoIcons.gear_alt, CupertinoIcons.gear_alt_fill),
};

class _NavItem extends StatelessWidget {
  final String id;
  final bool active;
  const _NavItem({required this.id, required this.active});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final color = active ? MuseloGlass.accent(theme) : MuseloGlass.foregroundMuted(theme);
    final label = context.t(id);
    final icons = _navIcons[id] ?? (CupertinoIcons.circle, CupertinoIcons.circle_fill);
    final iconSize = scaleChromeW(MuseloIconSize.md + 4);
    return Semantics(
      button: true,
      selected: active,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // 再点已选中的标签：退回该标签的首屏，已在首屏则滚回顶部（iOS 标签栏行为，见 AppEvent.navTabReselected）。
        onTap: () {
          if (active) {
            appEvent.navTabReselected(id);
          } else {
            setNavActiveId(id);
          }
        },
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          SizedBox.square(
            dimension: iconSize,
            child: AnimatedSwitcher(
              duration: MuseloMotion.of(context, MuseloMotion.control),
              switchInCurve: Curves.easeOutBack,
              switchOutCurve: MuseloMotion.standardCurve,
              transitionBuilder: (child, a) => ScaleTransition(scale: Tween(begin: 0.8, end: 1.0).animate(a), child: FadeTransition(opacity: a, child: child)),
              child: Icon(styledIcon(icons, active), key: ValueKey(active), size: iconSize, color: color),
            ),
          ),
          SizedBox(height: (MuseloSpace.hair * chromeFactor)),
          MuseloText(label, size: MuseloType.ptCaption2 * chromeFactor, color: color, numberOfLines: 1, fontWeight: active ? MuseloType.semibold : MuseloType.medium),
        ]),
      ),
    );
  }
}

/// [HomeToolbar] 的一项：图标在上、文字在下，与标签栏同一版式。[onPress] 为空时显示为不可用。
class HomeToolbarAction {
  final IconData icon;
  final String label;
  final VoidCallback? onPress;
  final bool destructive;

  /// 挂在按钮上的 key，供弹出菜单定位。
  final GlobalKey? anchorKey;
  const HomeToolbarAction(this.icon, this.label, this.onPress, {this.destructive = false, this.anchorKey});
}

/// 底部玻璃工具栏：与标签栏同高的胶囊，等分放置各操作，通常经 [homeBottomToolbar] 显示。
class HomeToolbar extends StatelessWidget {
  final List<HomeToolbarAction> actions;
  const HomeToolbar({super.key, required this.actions});

  // ChromeTextScaling：系统文字大小与用户字号叠加后封顶到 kChromeScaleCap。
  @override
  Widget build(BuildContext context) => ChromeTextScaling(child: Builder(builder: _build));

  Widget _build(BuildContext context) {
    final theme = context.theme;
    final h = HomeChromeMetrics.nav;
    final iconSize = scaleChromeW(MuseloIconSize.md + 2);
    return GlassSurface(
      grouped: true,
      radius: h / 2,
      child: SizedBox(
        height: h,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: scaleChromeW(4)),
          child: Row(children: [
            for (final a in actions)
              Expanded(
                child: Builder(builder: (context) {
                  final enabled = a.onPress != null;
                  final color = !enabled
                      ? MuseloGlass.foregroundMuted(theme).withValues(alpha: 0.4)
                      : a.destructive
                          ? IosColors.destructive(theme)
                          : MuseloGlass.accent(theme);
                  return Semantics(
                    button: true,
                    enabled: enabled,
                    label: a.label,
                    excludeSemantics: true,
                    onTap: a.onPress,
                    child: MuseloTouchableOpacity(
                      key: a.anchorKey,
                      activeOpacity: 0.5,
                      onPress: a.onPress,
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Icon(a.icon, size: iconSize, color: color),
                        SizedBox(height: MuseloSpace.hair * chromeFactor),
                        // 工具栏标签去掉省略号（「添加到…」显示为「添加到」），读屏仍读完整文字。
                        MuseloText(a.label.replaceAll('…', '').trim(), size: MuseloType.ptCaption2 * chromeFactor, color: color, numberOfLines: 1, fontWeight: MuseloType.medium),
                      ]),
                    ),
                  );
                }),
              ),
          ]),
        ),
      ),
    );
  }
}
