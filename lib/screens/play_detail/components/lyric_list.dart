import '../../../utils/native_text.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../../components/common/text_shadow.dart';
import '../../../config/legacy_values.dart';
import '../../../event/app_event.dart';
import '../../../event/state_event.dart';
import '../../../components/common/text.dart';
import '../../../lang/i18n.dart';
import '../../../plugins/lyric.dart';
import '../../../store/player/state.dart';
import '../../../store/setting/hook.dart';
import '../../../store/setting/state.dart';
import '../../../theme/theme.dart';
import '../../../utils/pixel_ratio.dart';
import '../../../utils/scroll.dart';
import 'play_line.dart';
import '../../../utils/frame.dart';
import '../../../theme/tokens/tokens.dart';

// 播放详情页的滚动歌词：所有行一次性排版并记录每行实际高度，据此把当前行滚到视口约 42% 的位置。
// 用户拖动后暂停自动滚动并显示 PlayLine（可点按跳转进度），松手 3 秒后恢复。

/// 行切换为当前行 / 非当前行时颜色与透明度的过渡时长。
const _animDuration = Duration(milliseconds: 800);

TextAlign _toTextAlign(String? align) => switch (align) {
  'center' => TextAlign.center,
  'right' => TextAlign.right,
  _ => TextAlign.left,
};

/// 每次布局完成后通过 [onLayout] 回报自身尺寸，用于收集歌词行高。
class _SizeReporter extends SingleChildRenderObjectWidget {
  final void Function(Size size) onLayout;
  const _SizeReporter({required this.onLayout, required super.child});
  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSizeReporter(onLayout);
  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSizeReporter renderObject,
  ) => renderObject.onLayout = onLayout;
}

class _RenderSizeReporter extends RenderProxyBox {
  void Function(Size size) onLayout;
  _RenderSizeReporter(this.onLayout);
  @override
  void performLayout() {
    super.performLayout();
    onLayout(size);
  }
}

class _LrcText extends StatelessWidget {
  final String text;
  final Color color;
  final double opacity;
  final double size;
  final double lineHeight;
  final TextAlign textAlign;
  const _LrcText({
    required this.text,
    required this.color,
    required this.opacity,
    required this.size,
    required this.lineHeight,
    required this.textAlign,
  });

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: color),
      duration: _animDuration,
      curve: Curves.easeInOut,
      builder: (context, c, _) => TweenAnimationBuilder<double>(
        tween: Tween(end: opacity),
        duration: _animDuration,
        curve: Curves.easeInOut,
        builder: (context, o, _) {
          final cc = c ?? color;
          return ValueListenableBuilder<bool>(
            valueListenable: textShadowNotifier,
            builder: (context, shadow, _) => SizedBox(
              width: double.infinity,
              child: Text(
                nativeText(text),
                textAlign: textAlign,
                style: TextStyle(
                  fontSize: setSpText(size),
                  height: setSpText(size) == 0
                      ? 1.3
                      : lineHeight / setSpText(size),
                  color: cc.withValues(alpha: cc.a * o),
                  shadows: shadow
                      ? [
                          Shadow(
                            color: theme.tokens.shadow,
                            offset: const Offset(0.2, 0.2),
                            blurRadius: 2,
                          ),
                        ]
                      : null,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// 一行歌词：原文加若干扩展歌词（翻译、罗马音等，字号缩小到 0.8 倍），布局后回报整行高度。
class _LrcLine extends StatelessWidget {
  final LyricLine line;
  final bool active;
  final double size;
  final TextAlign textAlign;
  final void Function(Size size) onLayout;
  const _LrcLine({
    super.key,
    required this.line,
    required this.active,
    required this.size,
    required this.textAlign,
    required this.onLayout,
  });

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final lineHeight = setSpText(size) * 1.3;
    final Color c0;
    final Color c1;
    final double opacity;
    // 颜色与非当前行的透明度都来自主题：tokens.lyricActive / lyricInactive 与 controls.lyricDim。
    final t = theme.tokens;
    if (active) {
      c0 = t.lyricActive;
      c1 = t.lyricActive.withValues(alpha: t.lyricActive.a * 0.8);
      opacity = 1;
    } else {
      c0 = t.lyricInactive;
      c1 = t.lyricInactive.withValues(alpha: t.lyricInactive.a * 0.85);
      opacity = theme.controls.lyricDim;
    }
    return _SizeReporter(
      onLayout: onLayout,
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: scaleSizeH(10)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            _LrcText(
              text: line.text,
              color: c0,
              opacity: opacity,
              size: size,
              lineHeight: lineHeight,
              textAlign: textAlign,
            ),
            for (final lrc in line.extendedLyrics)
              Padding(
                padding: EdgeInsets.only(top: scaleSizeH(5)),
                child: _LrcText(
                  text: lrc,
                  color: c1,
                  opacity: opacity,
                  size: size * 0.8,
                  lineHeight: lineHeight * 0.8,
                  textAlign: textAlign,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// 播放详情页的滚动歌词列表，横屏与竖屏共用，跟随 [lrcTools] 的歌词与当前行变化。
class LyricList extends StatefulWidget {
  /// 字号设置键：'playDetail.vertical.style.lrcFontSize' 或 'playDetail.horizontal.style.lrcFontSize'。
  final String fontSizeSettingKey;
  const LyricList({super.key, required this.fontSizeSettingKey});
  @override
  State<LyricList> createState() => _LyricListState();
}

class _LyricListState extends State<LyricList> {
  final _scrollController = ScrollController();

  final _playLineKey = GlobalKey<PlayLineState>();
  Lines _lyricLines = lrcTools.currentLines;
  int _line = lrcTools.currentLineData.line;

  /// 每次换歌词时递增并写入行 key，强制重建全部行以重新测量行高。
  int _lyricId = 0;
  bool _isPauseScroll = true;
  Timer? _scrollTimout;
  Timer? _delayScrollTimeout;
  int _lineRefLine = 0;
  int _lineRefPrevLine = 0;
  int? _pendingLineEffect;
  bool _isFirstSetLrc = true;
  LyricScrollInfo? _scrollInfo;
  final LyricListLayoutInfo _listLayoutInfo = LyricListLayoutInfo();
  void Function()? _scrollCancel;
  bool _isShowLyricProgressSetting = legacyTruthy(
    settingState.setting['playDetail.isShowLyricProgressSetting'],
  );
  bool _isUserDragging = false;
  bool _layoutUpdateScheduled = false;
  bool _disposed = false;

  /// 第 [index] 行顶部在滚动内容中的偏移（含顶部留白）；尚未测量的行按 0 计。
  double _lineOffset(int index) {
    var offset = _listLayoutInfo.spaceHeight;
    for (var i = 0; i < index && i < _listLayoutInfo.lineHeights.length; i++) {
      offset += _listLayoutInfo.lineHeights[i] ?? 0;
    }
    return offset;
  }

  double? _lineHeight(int index) =>
      index >= 0 && index < _listLayoutInfo.lineHeights.length
      ? _listLayoutInfo.lineHeights[index]
      : null;

  /// 把第 [index] 行（默认当前行）滚到视口约 42% 处。
  /// 顺序前进一行时用较慢的 [scrollTo] 平滑滚动；跳行（拖动进度、切歌）时用短动画直接到位。
  void _handleScrollToActive([int? index]) {
    index ??= _lineRefLine;
    if (index < 0 || _disposed) return;
    if (!_scrollController.hasClients) return;
    if (index >= _lyricLines.length) return;
    final itemHeight = _lineHeight(index);
    if (itemHeight == null ||
        _listLayoutInfo.lineHeights
            .take(index + 1)
            .any((height) => height == null)) {
      // 目标行之前还有行没测量完，偏移算不准：稍后重试。
      final i = index;
      Timer(const Duration(milliseconds: 100), () {
        scheduleMicrotask(() => _handleScrollToActive(i));
      });
      return;
    }
    final scrollInfo = _scrollInfo;
    if (scrollInfo != null && _lineRefLine - _lineRefPrevLine == 1) {
      var offset = _lineOffset(index);
      offset += (_lineHeight(_line) ?? 0) / 2;
      _scrollCancel = scrollTo(
        _scrollController,
        offset - _scrollController.position.viewportDimension * 0.42,
        duration: 600,
        fn: () {
          _scrollCancel = null;
        },
      );
    } else {
      _scrollCancel?.call();
      _scrollCancel = null;
      final viewport = _scrollController.position.viewportDimension;
      final target = (_lineOffset(index) - (viewport - itemHeight) * 0.42)
          .clamp(0.0, double.infinity)
          .toDouble();
      _scrollController.animateTo(
        math.min(target, _scrollController.position.maxScrollExtent),
        duration: const Duration(milliseconds: 250),
        curve: Curves.decelerate,
      );
    }
  }

  void _handleScroll(ScrollMetrics metrics) {
    _scrollInfo = LyricScrollInfo(metrics.pixels, metrics.viewportDimension);
    if (_isPauseScroll)
      _playLineKey.currentState?.updateScrollInfo(_scrollInfo);
  }

  void _handleScrollBeginDrag() {
    _isPauseScroll = true;
    _playLineKey.currentState?.setVisible(true);
    _delayScrollTimeout?.cancel();
    _delayScrollTimeout = null;
    _scrollTimout?.cancel();
    _scrollTimout = null;
    _scrollCancel?.call();
    _scrollCancel = null;
  }

  // 拖动结束 3 秒后隐藏 PlayLine 并恢复自动滚动；暂停播放时不立即滚回。
  void _onScrollEndDrag() {
    if (!_isPauseScroll) return;
    _scrollTimout?.cancel();
    _scrollTimout = Timer(const Duration(milliseconds: 3000), () {
      _playLineKey.currentState?.setVisible(false);
      _scrollTimout = null;
      _isPauseScroll = false;
      if (!playerState.isPlay) return;
      _handleScrollToActive();
    });
  }

  void _handlePointerRelease(PointerEvent event) {
    if (!_isUserDragging) return;
    _isUserDragging = false;
    _onScrollEndDrag();
  }

  // 只处理带 dragDetails 的滚动（用户手势），程序触发的滚动不会暂停自动滚动。
  // 松手也由 Listener 的指针事件兜底，防止某些情况下收不到 ScrollEnd。
  bool _handleScrollNotification(ScrollNotification n) {
    if (n.depth != 0) return false;
    if (n is ScrollStartNotification && n.dragDetails != null) {
      _isUserDragging = true;
      _handleScrollBeginDrag();
    } else if (n is ScrollUpdateNotification &&
        n.dragDetails != null &&
        !_isUserDragging) {
      _isUserDragging = true;
      _handleScrollBeginDrag();
    }
    if (n is ScrollUpdateNotification || n is ScrollStartNotification)
      _handleScroll(n.metrics);
    if (n is ScrollEndNotification) {
      _handleScroll(n.metrics);
      if (_isUserDragging) {
        _isUserDragging = false;
        _onScrollEndDrag();
      }
    }
    return false;
  }

  void _handleSetLyric(Lines lines) {
    if (!mounted) return;
    _flushLineEffect();
    setState(() {
      _lyricLines = lines;
      _lyricId++;
    });
    _listLayoutInfo.lineHeights = List<double?>.filled(
      lines.length,
      null,
      growable: true,
    );
    _lineRefPrevLine = 0;
    _lineRefLine = 0;
    requestLayoutFrame(() {
      if (!mounted) return;
      _commitLyricLines(lines);
      WidgetsBinding.instance.scheduleFrame();
    });
    _handlePlay(0, '');
  }

  void _commitLyricLines(Lines lines) {
    if (!_scrollController.hasClients) return;
    _scrollController.jumpTo(0);
    if (lines.isEmpty) return;
    _playLineKey.currentState?.updateLyricLines(lines);
    requestAnimationFrame(() {
      if (_isFirstSetLrc) {
        _isFirstSetLrc = false;
        Timer(const Duration(milliseconds: 100), () {
          _isPauseScroll = false;
          _handleScrollToActive();
        });
      } else {
        _delayScrollTimeout?.cancel();
        _delayScrollTimeout = Timer(const Duration(milliseconds: 100), () {
          _handleScrollToActive(0);
        });
      }
    });
  }

  void _handlePlay(int line, String text) {
    if (!mounted) return;
    if (line == _line) return;
    _flushLineEffect();
    setState(() => _line = line);
    _pendingLineEffect = line;
    scheduleMicrotask(_flushLineEffect);
  }

  /// 执行当前行变化后的滚动副作用。放在 microtask 里，让 setState 的重建先完成；
  /// 新事件或 dispose 前会先同步冲刷，保证不丢失也不在释放后执行。
  /// 顺序前进一行时延迟 600ms 再滚动，跳行则立即滚动。
  void _flushLineEffect() {
    final line = _pendingLineEffect;
    _pendingLineEffect = null;
    if (line == null || _disposed || !mounted || line < 0) return;
    _lineRefPrevLine = _lineRefLine;
    _lineRefLine = line;
    if (!_scrollController.hasClients || _isPauseScroll) return;
    if (line - _lineRefPrevLine != 1) {
      _handleScrollToActive();
      return;
    }
    _delayScrollTimeout = Timer(const Duration(milliseconds: 600), () {
      _delayScrollTimeout = null;
      _handleScrollToActive();
    });
  }

  void _handleConfigUpdate(List<String> keys, Map<String, dynamic> setting) {
    if (!keys.contains('playDetail.isShowLyricProgressSetting') || !mounted)
      return;
    _flushLineEffect();
    setState(
      () => _isShowLyricProgressSetting = legacyTruthy(
        setting['playDetail.isShowLyricProgressSetting'],
      ),
    );
    _scheduleProgressSettingUpdate(_lyricLines);
  }

  void _scheduleProgressSettingUpdate(Lines lines) {
    requestAnimationFrame(() {
      _playLineKey.currentState?.updateLayoutInfo(_listLayoutInfo);
      _playLineKey.currentState?.updateLyricLines(lines);
    });
  }

  void _scheduleLayoutUpdate() {
    if (_layoutUpdateScheduled) return;
    _layoutUpdateScheduled = true;
    requestLayoutFrame(() {
      _layoutUpdateScheduled = false;
      if (!mounted) return;
      _playLineKey.currentState?.updateLayoutInfo(_listLayoutInfo);
    });
  }

  void _handleLineLayout(int lineNum, Size size) {
    final heights = _listLayoutInfo.lineHeights;
    while (heights.length <= lineNum) {
      heights.add(null);
    }
    if (heights[lineNum] == size.height) return;
    heights[lineNum] = size.height;
    _scheduleLayoutUpdate();
  }

  void _handlePlayLine(double time) {
    _playLineKey.currentState?.setVisible(false);
    appEvent.setProgress(time);
  }

  @override
  void initState() {
    super.initState();
    _listLayoutInfo.lineHeights = List<double?>.filled(
      _lyricLines.length,
      null,
      growable: true,
    );
    _handleSetLyricInit(_lyricLines, _line);
    lrcTools.setLyricHooks.add(_handleSetLyric);
    lrcTools.playHooks.add(_handlePlay);
    stateEvent.on('configUpdated', _handleConfigUpdate);
  }

  void _handleSetLyricInit(Lines lines, int line) {
    if (line >= 0) {
      _lineRefPrevLine = 0;
      _lineRefLine = line;
    }
    requestLayoutFrame(() {
      if (!mounted) return;
      _commitLyricLines(lines);
      _scheduleProgressSettingUpdate(lines);
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _pendingLineEffect = null;
    lrcTools.removeSetLyricHook(_handleSetLyric);
    lrcTools.removePlayHook(_handlePlay);
    stateEvent.off('configUpdated', _handleConfigUpdate);
    _delayScrollTimeout?.cancel();
    _scrollTimout?.cancel();
    _scrollCancel?.call();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final padH = scaleSizeW(20);
    return SettingValueBuilder<num>(
      settingKey: widget.fontSizeSettingKey,
      builder: (context, lrcFontSize) => SettingValueBuilder<String>(
        settingKey: 'playDetail.style.align',
        builder: (context, align) {
          final size = lrcFontSize / 10;
          final textAlign = _toTextAlign(align);
          return Stack(
            children: [
              Positioned.fill(
                child: LayoutBuilder(
                  builder: (context, c) {
                    // 首尾留白取内容宽度，使首行和末行也能滚到视口中部。
                    final spaceHeight = c.maxWidth - padH * 2;
                    // 歌词行数有限，直接全部排版而不用懒加载列表：滚动定位需要每一行的实际高度。
                    final committedChild = Padding(
                      padding: EdgeInsets.symmetric(horizontal: padH),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          SizedBox(height: spaceHeight),
                          for (var i = 0; i < _lyricLines.length; i++)
                            _LrcLine(
                              key: ValueKey('$_lyricId-$i${_lyricLines[i].text}'),
                              line: _lyricLines[i],
                              active: _line == i,
                              size: size,
                              textAlign: textAlign,
                              onLayout: (value) => _handleLineLayout(i, value),
                            ),
                          SizedBox(height: spaceHeight),
                        ],
                      ),
                    );
                    _listLayoutInfo.spaceHeight = spaceHeight;
                    return ClipRect(
                      child: OverflowBox(
                        alignment: Alignment.topLeft,
                        minWidth: spaceHeight + padH * 2,
                        maxWidth: spaceHeight + padH * 2,
                        child: ShaderMask(
                          // 上下边缘各约 100px 渐隐（最多各占一半高度）。
                          shaderCallback: (rect) {
                            final f = rect.height > 0
                                ? (100 / rect.height)
                                      .clamp(0.0, 0.5)
                                      .toDouble()
                                : 0.0;
                            return LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: const [
                                Color(0x00000000),
                                Color(0xFF000000),
                                Color(0xFF000000),
                                Color(0x00000000),
                              ],
                              stops: [0, f, 1 - f, 1],
                            ).createShader(rect);
                          },
                          blendMode: BlendMode.dstIn,
                          child: NotificationListener<ScrollNotification>(
                            onNotification: _handleScrollNotification,
                            child: ScrollConfiguration(
                              behavior: ScrollConfiguration.of(
                                context,
                              ).copyWith(
                                scrollbars: false,
                                overscroll: false,
                              ),
                              child: Listener(
                                onPointerUp: _handlePointerRelease,
                                onPointerCancel: _handlePointerRelease,
                                child: SingleChildScrollView(
                                  controller: _scrollController,
                                  child: committedChild,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              if (_isShowLyricProgressSetting)
                PlayLine(key: _playLineKey, onPlayLine: _handlePlayLine),
              // 获取失败或歌曲本身无歌词时，在歌词区中央显示提示，而不是留一片空白。
              if (_lyricLines.isEmpty)
                Positioned.fill(
                  child: IgnorePointer(
                    child: ValueListenableBuilder<bool>(
                      valueListenable: lyricUnavailable,
                      builder: (context, unavailable, _) {
                        if (!unavailable) return const SizedBox.shrink();
                        final text = context.t('lyric__load_error');
                        return Center(
                          child: Padding(
                            padding: EdgeInsets.symmetric(horizontal: padH),
                            child: MuseloText(
                              text,
                              size: size * 0.9,
                              color: context.theme.tokens.lyricInactive,
                              textAlign: TextAlign.center,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
