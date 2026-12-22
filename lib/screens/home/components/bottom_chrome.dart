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
import '../../play_detail/index.dart' show requestPlayDetailLyricPage;
import '../../../utils/platform_features.dart' show isDesktopPlatform;
import '../../../store/common/hook.dart';
import '../../../store/common/state.dart';
import '../../../store/player/state.dart';
import '../../../theme/theme.dart';
import '../../../utils/hooks/use_keyboard.dart';
import '../../../utils/common.dart' show formatPlayTime2;
import '../../../utils/legacy_undefined.dart' show legacyProperty;
import '../../../utils/pixel_ratio.dart';
import '../../../utils/tools.dart';
import '../../../theme/tokens/tokens.dart';

class HomeChromeMetrics {
  HomeChromeMetrics._();
  static double get player => scaleChromeH(64);
  static double get nav => scaleChromeH(60);
  static double get gap => scaleChromeH(8);
  static double get margin => scaleChromeW(12);
  static double get bottom => scaleChromeH(10);

  /// 胶囊到屏幕底边的实际距离。iOS 全面屏底部 34pt 的 home indicator 区不需要整段让开再加
  /// [bottom]（会在胶囊下留出一大块空白）：与系统浮动标签栏一样只让出约六成，胶囊下沿贴近指示条。
  /// Android 的三键导航栏会被遮挡，仍完整避让。
  static double bottomOf(BuildContext context) {
    final system = MediaQuery.paddingOf(context).bottom;
    if (defaultTargetPlatform == TargetPlatform.iOS && system > 0) return math.max(system * 0.6, bottom);
    return bottom + system;
  }

  /// 竖屏：两层胶囊的总遮挡高度。
  static double get vertical => player + gap + nav + bottom;

  /// 竖屏且没有歌曲时：只剩导航胶囊。
  static double get verticalNavOnly => nav + bottom;

  /// 横屏：胶囊并排为一行。
  static double get horizontal => nav + bottom;
}

/// 是否已有歌曲（迷你播放器只在有歌曲时显示）。
bool _hasMusic(dynamic info) => info is Map && legacyTruthy(info['id']);

/// 监听当前歌曲信息并给出 hasMusic。始终存在于组件树中，切换时只改数值。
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

/// 给内容区注入底部遮挡高度。首页路由是 edge-to-edge 的（不套底部 SafeArea），
/// 遮挡高度 = 胶囊 + 系统导航栏；没有歌曲时竖屏只算导航胶囊；键盘弹出时胶囊隐藏，
/// 按原 SafeArea 行为留出底部 padding，遮挡为 0。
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

/// 临时替换首页底部玻璃区（迷你播放器 + 标签栏）的工具栏，例如收藏列表多选时的操作栏。
/// 设为 null 恢复。iOS 编辑模式下标签栏让位给工具栏，操作放在拇指够得到的底部。
final homeBottomToolbar = ValueNotifier<Widget?>(null);

/// 首页底部浮动玻璃区。没有歌曲时不显示迷你播放器，只保留导航胶囊；
/// [homeBottomToolbar] 有值时整块换成该工具栏。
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

/// 首页之外的页面（歌单详情）底部的浮动迷你播放器：与首页同一个玻璃胶囊，
/// 有歌曲时才显示，底部避让系统导航栏。
class FloatingMiniPlayer extends StatelessWidget {
  final String visibleName;
  const FloatingMiniPlayer({super.key, required this.visibleName});

  @override
  Widget build(BuildContext context) => KeyboardBuilder(builder: (context, keyboard) {
        // 桌面版的播放控制常驻在窗口底部播放条（desktop/shell/player_bar.dart），页面里不再叠迷你播放器。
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

/// 首页之外、不登记 componentId 的二级页面（网盘浏览、本地音乐、下载）：内容铺满整屏，底部叠一个
/// [FloatingMiniPlayer]。页面栈键集合此时仍只有首页，所以沿用首页的可见性名，进入播放详情时暂停进度刷新。
/// 外层 PageContent 需设 `bottomSafeArea: false`；滚动内容底部用 [floatingMiniPlayerInset] 为胶囊让出空间。
class FloatingMiniPlayerOverlay extends StatelessWidget {
  final Widget child;
  const FloatingMiniPlayerOverlay({super.key, required this.child});

  @override
  Widget build(BuildContext context) => Stack(children: [
        Positioned.fill(child: MediaQuery.removePadding(context: context, removeBottom: true, child: child)),
        const Positioned(left: 0, right: 0, bottom: 0, child: FloatingMiniPlayer(visibleName: ComponentIds.home)),
      ]);
}

/// 叠了 [FloatingMiniPlayerOverlay] 的页面，滚动内容底部需要额外留出的高度（胶囊 + 到屏幕底边的距离）
double floatingMiniPlayerInset(BuildContext context) => isDesktopPlatform
    ? 16
    : HomeChromeMetrics.player + HomeChromeMetrics.bottomOf(context) + scaleChromeH(8);

/// 迷你播放器胶囊：封面、歌名/歌手、细进度条、播放/下一首。
class GlassMiniPlayer extends StatefulWidget {
  /// null 时使用导航胶囊的高度（横屏并排）。
  final double? height;

  /// 所在页面的 componentId 名：页面不可见时暂停进度刷新。首页之外的页面（歌单详情）传自己的。
  final String visibleName;
  const GlassMiniPlayer({super.key, this.height = -1, this.visibleName = ComponentIds.home});
  @override
  State<GlassMiniPlayer> createState() => _GlassMiniPlayerState();
}

class _GlassMiniPlayerState extends State<GlassMiniPlayer> with PageVisibleListener {
  bool _autoUpdate = true;

  /// 横向拖动迷你播放器时的预览进度（0~1）；null 表示未在拖动。松手时才真正跳转。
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

  void _jumpToList() {
    final listId = (playerState.playMusicInfo as Map)['listId'];
    if (listId == null || listId == ListIds.download) return;
    appEvent.jumpListPosition();
  }

  /// 框架文字：系统文字大小与用户字号叠加后封顶 kChromeScaleCap（见 ChromeTextScaling）。
  @override
  Widget build(BuildContext context) => ChromeTextScaling(child: Builder(builder: _build));

  Widget _build(BuildContext context) {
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
          return GestureDetector(
            behavior: HitTestBehavior.translucent,
            onHorizontalDragStart: hasMusic ? _onDragStart : null,
            onHorizontalDragUpdate: hasMusic ? _onDragUpdate : null,
            onHorizontalDragEnd: hasMusic ? _onDragEnd : null,
            onHorizontalDragCancel: hasMusic ? _onDragEnd : null,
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
                              // 取链 / 加载 / 缓冲时副标题换成状态文字（强调色），结束后回到歌手名。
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
                          // 取链 / 加载 / 缓冲时播放键换成转圈（仍可点按暂停或继续）。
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

/// 播放状态文字里属于「进行中」的那几种（取链、换源重试、加载、缓冲、刷新链接）；
/// 其余（空、出错、播完）传 null。
class _StatusBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, String? busyStatus) builder;
  const _StatusBuilder({required this.builder});

  static const _busyKeys = ['player__getting_url', 'player__loading', 'player__buffering', 'player__refresh_url', 'toggle_source_try'];

  static String? _busy(String text) {
    if (text.isEmpty) return null;
    for (final k in _busyKeys) {
      if (text == i18n.t(k)) return text;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => EventArgBuilder<dynamic>(
        event: stateEvent,
        eventName: 'playStateTextChanged',
        initialValue: () => playerState.statusText,
        builder: (context, text) => builder(context, _busy(text?.toString() ?? '')),
      );
}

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

/// 导航区（手机标签栏）：左边单独一个圆形搜索胶囊，右边是其余标签（首页、排行榜、收藏、设置）的胶囊 + 滑动的选中指示器。
/// 标签固定不变：没有平台源时首页、排行榜、搜索也照常显示，页面里是空状态（HIG tab-bars：不隐藏、不禁用标签）。
/// 搜索胶囊的选中样式（强调色底 + 强调色图标）与读屏语义（按钮 + 选中）与其它标签一致。
class GlassNavCapsule extends StatelessWidget {
  const GlassNavCapsule({super.key});

  /// 框架文字：系统文字大小与用户字号叠加后封顶 kChromeScaleCap（见 ChromeTextScaling）。
  @override
  Widget build(BuildContext context) => ChromeTextScaling(child: Builder(builder: _build));

  Widget _build(BuildContext context) {
    final h = HomeChromeMetrics.nav;
    return SizedBox(
      height: h,
      child: NavActiveIdBuilder(builder: (context, activeId) => Row(children: [
            _SearchCapsule(active: activeId == _searchId),
            SizedBox(width: HomeChromeMetrics.gap),
            Expanded(child: _tabs(context, activeId)),
          ])),
    );
  }

  Widget _tabs(BuildContext context, String activeId) {
    final theme = context.theme;
    final h = HomeChromeMetrics.nav;
    final pad = scaleChromeW(4);
    return GlassSurface(
        grouped: true,
        radius: h / 2,
        child: SizedBox(
          height: h,
          child: Builder(builder: (context) {
            final navMenus = [for (final m in tabBarMenus) if (m.id != _searchId) m];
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

const _searchId = 'nav_search';

/// 标签栏左边单独的圆形搜索胶囊：与标签栏同高的正圆，只有图标；选中时铺强调色底。
class _SearchCapsule extends StatelessWidget {
  final bool active;
  const _SearchCapsule({required this.active});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final h = HomeChromeMetrics.nav;
    final pad = scaleChromeW(4);
    final color = active ? MuseloGlass.accent(theme) : MuseloGlass.foreground(theme);
    return Semantics(
      button: true,
      selected: active,
      label: context.t(_searchId),
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => active ? appEvent.navTabReselected(_searchId) : setNavActiveId(_searchId),
        child: GlassSurface(
          grouped: true,
          radius: h / 2,
          child: SizedBox.square(
            dimension: h,
            child: Padding(
              padding: EdgeInsets.all(pad),
              child: AnimatedContainer(
                duration: MuseloMotion.of(context, MuseloMotion.indicator),
                curve: MuseloMotion.indicatorCurve,
                decoration: BoxDecoration(
                  color: active ? MuseloGlass.accentWash(theme) : MuseloGlass.accentWash(theme).withValues(alpha: 0),
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: Icon(CupertinoIcons.search, size: scaleChromeW(MuseloIconSize.md + 6), color: color),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 导航图标（SF Symbols 风格）：默认未选中为线框、选中为实心，与 iOS 标签栏一致；主题图标风格可统一为线框或实心。
const _navIcons = <String, (IconData, IconData)>{
  'nav_songlist': (CupertinoIcons.house, CupertinoIcons.house_fill),
  'nav_top': (CupertinoIcons.chart_bar, CupertinoIcons.chart_bar_fill),
  'nav_love': (CupertinoIcons.heart, CupertinoIcons.heart_fill),
  'nav_setting': (CupertinoIcons.gear_alt, CupertinoIcons.gear_alt_fill),
  // SF Symbols 的 magnifyingglass 没有实心变体，选中时靠颜色与字重区分
  'nav_search': (CupertinoIcons.search, CupertinoIcons.search),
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
        // 点已选中的标签：退回该标签的首屏，已在首屏则滚回顶部（iOS 标签栏行为，见 AppEvent.navTabReselected）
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

/// 底部工具栏的一项：图标在上、文字在下，与标签栏同一版式。
class HomeToolbarAction {
  final IconData icon;
  final String label;
  final VoidCallback? onPress;
  final bool destructive;

  /// 给了 [anchorKey] 时挂在按钮上，供弹出菜单定位。
  final GlobalKey? anchorKey;
  const HomeToolbarAction(this.icon, this.label, this.onPress, {this.destructive = false, this.anchorKey});
}

/// 底部玻璃工具栏：与标签栏同高的胶囊，等分放几个操作；[HomeToolbarAction.onPress] 为空的项显示为不可用。
class HomeToolbar extends StatelessWidget {
  final List<HomeToolbarAction> actions;
  const HomeToolbar({super.key, required this.actions});

  /// 框架文字：系统文字大小与用户字号叠加后封顶 kChromeScaleCap（见 ChromeTextScaling）。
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
                        // 工具栏标签不带省略号（「添加到…」显示为「添加到」），读屏仍读完整文字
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
