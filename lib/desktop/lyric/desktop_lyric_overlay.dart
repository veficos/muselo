import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'dart:ui' show Canvas, Paint, PaintingStyle, RRect, Radius, Shadow, TextHeightBehavior, TextLeadingDistribution;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/widgets.dart' show IconData;
import 'package:screen_retriever/screen_retriever.dart';

import '../../core/common.dart' show updateSetting;
import '../../core/player/player.dart' show playNext, playPrev, togglePlay;
import '../../plugins/lyric.dart' show lrcTools, LyricLine;
import '../../store/player/state.dart';
import '../../theme/color_parser.dart';
import '../../theme/typography.dart' show platformDefaultFamily;
import '../../utils/legacy_undefined.dart' show legacyProperty;
import '../shell/glyphs.dart' show paintPlayTriangle;

/// 桌面版的「桌面歌词」：置顶、透明、不进任务栏的独立小窗，浮在所有窗口之上（类似网易云音乐的桌面歌词）。
///
/// 业务层与 Android 共用 `com.muselo.app/lyricDesktop` 通道（core/desktop_lyric.dart、设置页、开关按钮无需区分平台），
/// 桌面的 Dart 宿主（native_host.dart）把这条通道转发到这里。分工如下：
/// - 本类：从应用内歌词播放器（plugins/lyric.dart 的 lrcTools）取当前行和播放时间，用 [platformDefaultFamily] 字体
///   把歌词画成两张位图：一张未播放色（含悬停时的底板与按钮），一张只含当前行的已播放色。由 Dart 绘制，三个平台字形与排版完全一致；
/// - 原生窗口（linux/runner、windows/runner、macos/Runner 中的 desktop lyric window）：只负责显示位图，
///   按进度把已播放色位图裁到当前行已唱部分叠加上去，并处理拖动、悬停、按钮点击以及锁定后的鼠标穿透。
///
/// 原生通道 `muselo/desktop_lyric_window` 协议：
/// - Dart → 原生：`show {x,y,width,height,scale}`（逻辑像素，左上角为原点）、`hide`、
///   `images {width,height,base,played,clip:[x0,y0,x1,y1],buttons:[[id,x0,y0,x1,y1]…],progress}`（位图像素，RGBA 预乘）、
///   `progress {value}`、`locked {value}`；
/// - 原生 → Dart：`hover {value}`（原生端轮询光标是否在窗内，锁定时也上报）、`action {id}`、`moved {x,y}`。
///   锁定时原生端只让 buttons 区域（解锁按钮）接收点击，其余区域鼠标穿透。
class DesktopLyricOverlay {
  DesktopLyricOverlay._();
  static final DesktopLyricOverlay instance = DesktopLyricOverlay._();

  static const _window = MethodChannel('muselo/desktop_lyric_window');

  /// 向 `lyricDesktop_event` 事件通道发送事件，由 native_host 注入。
  void Function(Object? event)? emit;

  bool _attached = false;
  bool _visible = false;
  bool _locked = false;
  bool _singleLine = false;
  bool _hover = false;
  double _alpha = 1;
  double _textSize = 18;
  num _widthPercent = 100;
  String _textX = 'CENTER';
  Color _unplay = const Color(0xFFFFFFFF);
  Color _played = const Color(0xFF7C6CF2);
  Color _shadow = const Color(0x99000000);

  // 播放时间（ms）：play(time) 时记下锚点并开始计时，暂停时冻结。
  // 不能直接读应用内歌词播放器的时间：它在暂停后仍会继续走。
  num _anchor = 0;
  bool _playing = false;
  double _rate = 1;
  final Stopwatch _clock = Stopwatch();

  /// 窗口位置与大小（逻辑像素），以及显示器缩放比。
  Rect _frame = Rect.zero;
  double _scale = 1;
  Timer? _ticker;
  Timer? _renderTimer;
  /// 上次绘制时的行号；-2 表示强制重画（歌词或布局变了），-1 表示尚未唱到第一行。
  int _line = -1;
  double _progress = -1;
  bool _rendering = false;
  bool _renderAgain = false;
  _Layout? _layout;

  /// 顶部按钮栏高度与歌词区内边距（逻辑像素）。
  static const _toolbarHeight = 34.0;
  static const _padX = 22.0;
  static const _padY = 8.0;

  // —— lyricDesktop 通道 ——

  /// 处理业务层经 `lyricDesktop` 通道发来的调用，方法名与参数和 Android 端一致。

  Future<Object?> handle(String method, List args) async {
    Object? arg(int i) => i < args.length ? args[i] : null;
    switch (method) {
      case 'checkOverlayPermission' || 'openOverlayPermissionActivity' || 'setSendLyricTextEvent':
        return null;
      case 'showDesktopLyric':
        final o = (arg(0) as Map?) ?? const {};
        _locked = o['isLock'] == true;
        _singleLine = o['isSingleLine'] == true;
        _setColors(o['unplayColor'], o['playedColor'], o['shadowColor']);
        _alpha = _num(o['alpha'], 1).clamp(0.1, 1).toDouble();
        _textSize = _num(o['textSize'], 18).toDouble();
        _widthPercent = _num(o['width'], 100);
        _textX = '${o['textX'] ?? 'CENTER'}';
        await _show(_num(o['lyricViewX'], 0).toDouble(), _num(o['lyricViewY'], 0).toDouble());
        return null;
      case 'hideDesktopLyric':
        await _hide();
        return null;
      case 'play':
        _anchor = _num(arg(0), 0);
        _playing = true;
        _clock
          ..reset()
          ..start();
        _startTicker();
        _scheduleRender();
        return null;
      case 'pause':
        _anchor = _position;
        _playing = false;
        _clock.stop();
        _stopTicker();
        _scheduleRender();
        return null;
      case 'setPlaybackRate':
        _anchor = _position;
        _clock
          ..reset()
          ..start();
        _rate = _num(arg(0), 1).toDouble().clamp(0.1, 4).toDouble();
        return null;
      case 'setLyric':
        // 换歌或歌词更新：时间回到开头，位置由随后的 play(time) 给出。
        _anchor = 0;
        _playing = false;
        _clock.stop();
        _line = -2;
        _scheduleRender();
        return null;
      case 'toggleTranslation' || 'toggleRoma':
        // 歌词行取自 lrcTools，它此时已加上或去掉翻译与罗马音，这里只需重画。
        _line = -2;
        _scheduleRender();
        return null;
      case 'toggleLock':
        _locked = arg(0) == true;
        if (_visible) await _invoke('locked', {'value': _locked});
        _scheduleRender();
        return null;
      case 'setColor':
        _setColors(arg(0), arg(1), arg(2));
        _scheduleRender();
        return null;
      case 'setAlpha':
        _alpha = _num(arg(0), 1).clamp(0.1, 1).toDouble();
        _scheduleRender();
        return null;
      case 'setTextSize':
        _textSize = _num(arg(0), 18).toDouble();
        await _relayout();
        return null;
      case 'setSingleLine':
        _singleLine = arg(0) == true;
        await _relayout();
        return null;
      case 'setWidth':
        _widthPercent = _num(arg(0), 100);
        await _relayout();
        return null;
      case 'setLyricTextPosition':
        _textX = '${arg(0) ?? 'CENTER'}';
        _scheduleRender();
        return null;
      default:
        // setShowToggleAnima、setMaxLineNum 是 Android 悬浮窗的选项，桌面版不支持（设置页已隐藏）。
        return null;
    }
  }

  @visibleForTesting
  int get debugLine => _currentIndex();

  @visibleForTesting
  double get debugProgress => _lineProgress(_currentIndex());

  static num _num(Object? v, num fallback) => v is num ? v : num.tryParse('$v') ?? fallback;

  void _setColors(Object? unplay, Object? played, Object? shadow) {
    Color? parse(Object? v) => v == null || '$v'.isEmpty ? null : parseColor('$v');
    _unplay = parse(unplay) ?? _unplay;
    _played = parse(played) ?? _played;
    _shadow = parse(shadow) ?? _shadow;
  }

  // —— 窗口 ——

  /// 首次显示时挂上原生回调与 lrcTools 的换行、换歌词钩子。

  void _attach() {
    if (_attached) return;
    _attached = true;
    _window.setMethodCallHandler(_onNative);
    lrcTools.playHooks.add(_onLine);
    lrcTools.setLyricHooks.add(_onLines);
  }

  Future<Object?> _onNative(MethodCall call) async {
    final args = (call.arguments as Map?) ?? const {};
    switch (call.method) {
      case 'hover':
        final hover = args['value'] == true;
        if (hover != _hover) {
          _hover = hover;
          _scheduleRender(immediate: true);
        }
      case 'action':
        _onAction('${args['id']}');
      case 'moved':
        final x = _num(args['x'], _frame.left).toDouble(), y = _num(args['y'], _frame.top).toDouble();
        if ((x - _frame.left).abs() < 0.5 && (y - _frame.top).abs() < 0.5) return null;
        _frame = Rect.fromLTWH(x, y, _frame.width, _frame.height);
        emit?.call({'name': 'set-position', 'payload': {'x': x.round(), 'y': y.round()}});
    }
    return null;
  }

  void _onAction(String id) {
    switch (id) {
      case 'prev':
        unawaited(playPrev());
      case 'toggle':
        togglePlay();
      case 'next':
        unawaited(playNext());
      case 'lock' || 'unlock':
        // 与正在播放页的锁定按钮一致，经由设置更新，设置页与开关随之同步。
        _locked = id == 'lock';
        unawaited(_invoke('locked', {'value': _locked}));
        updateSetting({'desktopLyric.isLock': _locked});
        _scheduleRender(immediate: true);
      case 'close':
        unawaited(_hide());
        updateSetting({'desktopLyric.enable': false});
    }
  }

  void _onLine(int line, String text) {
    if (!_visible) return;
    _scheduleRender();
  }

  void _onLines(List<LyricLine> lines) {
    if (!_visible) return;
    _line = -2;
    _scheduleRender();
  }

  Future<void> _show(double x, double y) async {
    _attach();
    _visible = true;
    await _relayout(position: Offset(x, y));
    await _invoke('locked', {'value': _locked});
    if (_playing) _startTicker();
  }

  Future<void> _hide() async {
    _visible = false;
    _hover = false;
    _stopTicker();
    await _invoke('hide', null);
  }

  /// 按字号、单 / 双行与宽度设置计算窗口大小。位置用设置中记下的（拖动后保存）；
  /// 没有记录或已不在任何显示器上时，放到主显示器可见区域底部居中。
  Future<void> _relayout({Offset? position}) async {
    if (!_visible) return;
    Display? primary;
    List<Display> displays = const [];
    try {
      primary = await screenRetriever.getPrimaryDisplay();
      displays = await screenRetriever.getAllDisplays();
    } catch (_) {}
    final origin = primary?.visiblePosition ?? Offset.zero;
    final area = primary?.visibleSize ?? primary?.size ?? const Size(1440, 900);
    _scale = (primary?.scaleFactor ?? 1).toDouble().clamp(1, 4).toDouble();
    final width = (area.width * _widthPercent / 100 * 0.62).clamp(420.0, area.width).roundToDouble();
    final layout = _Layout.of(this);
    final height = layout.height;
    var pos = position ?? _frame.topLeft;
    final placed = pos != Offset.zero &&
        displays.any((d) => ((d.visiblePosition ?? Offset.zero) & (d.visibleSize ?? d.size)).contains(pos + Offset(width / 2, height / 2)));
    if (!placed) {
      pos = Offset(origin.dx + (area.width - width) / 2, origin.dy + area.height - height - 72);
    }
    _frame = Rect.fromLTWH(pos.dx.roundToDouble(), pos.dy.roundToDouble(), width, height);
    _layout = null;
    _line = -2;
    await _invoke('show', {'x': _frame.left, 'y': _frame.top, 'width': _frame.width, 'height': _frame.height, 'scale': _scale});
    await _render();
  }

  // —— 计时：播放中以约 30fps 推送已唱进度，换行时整帧重画 ——

  void _startTicker() {
    if (!_visible || _ticker != null) return;
    _ticker = Timer.periodic(const Duration(milliseconds: 33), (_) => _tick());
  }

  void _stopTicker() {
    _ticker?.cancel();
    _ticker = null;
  }

  void _tick() {
    final lrc = lrcTools.lrc;
    if (!_visible || lrc == null) return;
    final index = _currentIndex();
    if (index != _line) {
      _scheduleRender(immediate: true);
      return;
    }
    final p = _lineProgress(index);
    if ((p - _progress).abs() >= 0.001) {
      _progress = p;
      unawaited(_invoke('progress', {'value': p}));
    }
    if (!_playing) _stopTicker();
  }

  List<LyricLine> get _lines => lrcTools.currentLines;

  /// 当前播放时间（ms）：锚点加上按播放速率折算的已过时间。
  num get _position => (_playing ? _anchor + _clock.elapsedMilliseconds * _rate : _anchor);

  /// 用于匹配歌词行的时间：播放时间加上歌词 offset 标签与全局偏移。
  num get _lyricTime => _position + (lrcTools.lrc?.getOffsetTime() ?? 0);

  /// 当前行下标（二分查找）；没有歌词或还没唱到第一行时为 -1。
  int _currentIndex() {
    final lines = _lines;
    final lrc = lrcTools.lrc;
    if (lines.isEmpty || lrc == null) return -1;
    final t = _lyricTime;
    if (t < lines.first.time) return -1;
    var lo = 0, hi = lines.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (lines[mid].time <= t) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }

  /// 第 [index] 行的已唱比例 0..1。
  double _lineProgress(int index) {
    final lines = _lines;
    final lrc = lrcTools.lrc;
    if (index < 0 || index >= lines.length || lrc == null) return 0;
    final start = lines[index].time;
    // 最后一行没有下一行时间可参照，按 5 秒唱完计算。
    final end = index + 1 < lines.length ? lines[index + 1].time : start + 5000;
    if (end <= start) return 1;
    return ((_lyricTime - start) / (end - start)).clamp(0, 1).toDouble();
  }

  // —— 绘制 ——

  /// 安排一次重画；默认合并到约 16ms 后，[immediate] 时立即画。

  void _scheduleRender({bool immediate = false}) {
    if (!_visible) return;
    _renderTimer?.cancel();
    if (immediate) {
      unawaited(_render());
    } else {
      _renderTimer = Timer(const Duration(milliseconds: 16), () => unawaited(_render()));
    }
  }

  /// 画出两张位图并发给原生窗口；绘制中又有请求时，结束后再补画一次。
  Future<void> _render() async {
    if (!_visible) return;
    if (_rendering) {
      _renderAgain = true;
      return;
    }
    _rendering = true;
    try {
      final layout = _layout ??= _Layout.of(this);
      final index = _currentIndex();
      _line = index;
      final frame = _Frame.build(this, layout, index);
      final w = (_frame.width * _scale).round(), h = (_frame.height * _scale).round();
      final base = await _rasterize(frame.paintBase, w, h);
      final played = await _rasterize(frame.paintPlayed, w, h);
      if (!_visible) return;
      _progress = _lineProgress(index);
      await _invoke('images', {
        'width': w,
        'height': h,
        'base': base,
        'played': played,
        'clip': [for (final v in [frame.clip.left, frame.clip.top, frame.clip.right, frame.clip.bottom]) v * _scale],
        'buttons': [
          for (final b in frame.buttons) [b.$1, b.$2.left * _scale, b.$2.top * _scale, b.$2.right * _scale, b.$2.bottom * _scale],
        ],
        'progress': _progress,
      });
    } catch (err) {
      // 绘制失败不影响播放，下次换行再试。
      // ignore: avoid_print
      print('desktop lyric render failed: $err');
    } finally {
      _rendering = false;
      if (_renderAgain) {
        _renderAgain = false;
        _scheduleRender();
      }
    }
  }

  /// 按显示器缩放把 [paint] 画成 [w]×[h] 的 RGBA 位图。
  Future<Uint8List> _rasterize(void Function(Canvas canvas) paint, int w, int h) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.scale(_scale);
    paint(canvas);
    final picture = recorder.endRecording();
    final image = await picture.toImage(w, h);
    picture.dispose();
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      return data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } finally {
      image.dispose();
    }
  }

  Future<void> _invoke(String method, Object? args) async {
    try {
      await _window.invokeMethod(method, args);
    } on MissingPluginException {
      // 原生窗口不可用（如测试环境）时静默忽略。
    } catch (err) {
      // ignore: avoid_print
      print('desktop lyric window $method failed: $err');
    }
  }
}

/// 与字号相关的布局尺寸（逻辑像素）。
class _Layout {
  final double fontSize;
  final double subSize;
  final double mainLine;
  final double subLine;
  final bool twoRows;
  const _Layout(this.fontSize, this.subSize, this.mainLine, this.subLine, this.twoRows);

  /// 字号设置沿用 Android 的 sp 值（默认 18），乘 1.7 换算成桌面逻辑像素（默认约 31），限制在 16–72。
  factory _Layout.of(DesktopLyricOverlay o) {
    final font = (o._textSize * 1.7).clamp(16.0, 72.0);
    final sub = (font * 0.72).roundToDouble();
    return _Layout(font, sub, (font * 1.32).ceilToDouble(), (sub * 1.4).ceilToDouble(), !o._singleLine);
  }

  double get height =>
      DesktopLyricOverlay._toolbarHeight + DesktopLyricOverlay._padY * 2 + mainLine + (twoRows ? subLine : 0);
}

/// 一帧的内容：两张位图的绘制函数、已唱部分的裁剪框、可点击的按钮区域。
class _Frame {
  final void Function(Canvas) paintBase;
  final void Function(Canvas) paintPlayed;
  final Rect clip;
  final List<(String, Rect)> buttons;
  _Frame(this.paintBase, this.paintPlayed, this.clip, this.buttons);

  factory _Frame.build(DesktopLyricOverlay o, _Layout layout, int index) {
    final size = o._frame.size;
    final lines = o._lines;
    final String main;
    String sub = '';
    if (index >= 0 && index < lines.length) {
      main = lines[index].text;
      final extended = lines[index].extendedLyrics.where((t) => t.trim().isNotEmpty);
      if (extended.isNotEmpty) {
        sub = extended.first;
      } else if (index + 1 < lines.length) {
        sub = lines[index + 1].text;
      }
    } else {
      // 没有歌词或还没唱到第一行：显示「歌名 - 歌手」，下一行显示第一句歌词。
      final info = playerState.musicInfo;
      final name = '${legacyProperty(info, 'name') ?? ''}'.replaceAll('undefined', '');
      final singer = '${legacyProperty(info, 'singer') ?? ''}'.replaceAll('undefined', '');
      main = name.isEmpty ? 'Muselo' : (singer.isEmpty ? name : '$name - $singer');
      if (lines.isNotEmpty) sub = lines.first.text;
    }
    final alpha = o._alpha;
    Color a(Color c, [double k = 1]) => c.withValues(alpha: c.a * alpha * k);
    final family = platformDefaultFamily;
    final contentWidth = size.width - DesktopLyricOverlay._padX * 2;
    final align = switch (o._textX) {
      'LEFT' => TextAlign.left,
      'RIGHT' => TextAlign.right,
      _ => TextAlign.center,
    };

    ui.Paragraph paragraph(String text, double fontSize, Color color, {bool fit = false}) {
      var s = fontSize;
      ui.Paragraph build(double fs) {
        final b = ui.ParagraphBuilder(ui.ParagraphStyle(
          textAlign: align,
          maxLines: 1,
          ellipsis: '…',
          fontFamily: family,
          fontSize: fs,
          fontWeight: FontWeight.w600,
          textHeightBehavior: const TextHeightBehavior(leadingDistribution: TextLeadingDistribution.even),
        ))
          ..pushStyle(ui.TextStyle(
            color: color,
            fontFamily: family,
            fontSize: fs,
            fontWeight: FontWeight.w600,
            shadows: [Shadow(color: a(o._shadow), blurRadius: math.max(2, fs / 10), offset: const Offset(0, 1))],
          ))
          ..addText(text);
        return b.build()..layout(ui.ParagraphConstraints(width: contentWidth));
      }

      var p = build(s);
      // 长句先缩小字号（最多缩到 70%），仍放不下再用省略号。
      if (fit && p.maxIntrinsicWidth > contentWidth) {
        s = math.max(fontSize * 0.7, fontSize * contentWidth / p.maxIntrinsicWidth).floorToDouble();
        p = build(s);
      }
      return p;
    }

    final top = DesktopLyricOverlay._toolbarHeight + DesktopLyricOverlay._padY;
    final mainBase = paragraph(main, layout.fontSize, a(o._unplay), fit: true);
    final mainPlayed = paragraph(main, layout.fontSize, a(o._played), fit: true);
    final mainOffset = Offset(DesktopLyricOverlay._padX, top + (layout.mainLine - mainBase.height) / 2);
    final subPara = layout.twoRows && sub.isNotEmpty ? paragraph(sub, layout.subSize, a(o._unplay, 0.78), fit: true) : null;
    final subOffset = Offset(DesktopLyricOverlay._padX, top + layout.mainLine + (layout.subLine - (subPara?.height ?? 0)) / 2);

    // 已唱裁剪框：当前行文字实际占据的横向范围。
    final ink = mainBase.getBoxesForRange(0, main.length);
    var left = contentWidth, right = 0.0;
    for (final box in ink) {
      left = math.min(left, box.left);
      right = math.max(right, box.right);
    }
    if (right <= left) {
      left = 0;
      right = 0;
    }
    final singing = index >= 0;
    final clip = singing
        ? Rect.fromLTRB(mainOffset.dx + left - 2, top, mainOffset.dx + right + 2, top + layout.mainLine)
        : Rect.zero;

    // 悬停时：未锁定显示半透明底板和顶部按钮（上一首、播放 / 暂停、下一首、锁定、关闭）；
    // 锁定后整窗鼠标穿透，只在顶部中间露出解锁按钮（原生端只让这个按钮接收点击）。
    final hover = o._hover && !o._locked;
    final unlockOnly = o._hover && o._locked;
    final buttons = <(String, Rect)>[];
    final icons = <(String, IconData)>[
      if (unlockOnly)
        ('unlock', CupertinoIcons.lock_open_fill)
      else ...[
        ('prev', CupertinoIcons.backward_fill),
        ('toggle', playerState.isPlay ? CupertinoIcons.pause_fill : CupertinoIcons.play_fill),
        ('next', CupertinoIcons.forward_fill),
        ('lock', CupertinoIcons.lock_fill),
        ('close', CupertinoIcons.xmark),
      ],
    ];
    const btn = 28.0, gap = 6.0;
    final total = icons.length * btn + (icons.length - 1) * gap;
    var bx = (size.width - total) / 2;
    const by = (DesktopLyricOverlay._toolbarHeight - btn) / 2 + 2;
    for (final (id, _) in icons) {
      buttons.add((id, Rect.fromLTWH(bx, by, btn, btn)));
      bx += btn + gap;
    }

    void paintBase(Canvas canvas) {
      if (hover || unlockOnly) {
        if (hover) {
          final panel = RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(14));
          canvas.drawRRect(panel, Paint()..color = const Color(0x8C101018));
          canvas.drawRRect(panel.deflate(0.5), Paint()
            ..color = const Color(0x33FFFFFF)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1);
        }
        for (var i = 0; i < icons.length; i++) {
          final (id, icon) = icons[i];
          final rect = buttons[i].$2;
          if (id == 'toggle') canvas.drawCircle(rect.center, btn / 2, Paint()..color = const Color(0x33FFFFFF));
          if (id == 'unlock') canvas.drawCircle(rect.center, btn / 2, Paint()..color = const Color(0x8C101018));
          if (icon == CupertinoIcons.play_fill) {
            // 播放三角按重心自绘居中；用字形按包围盒居中会显得偏左。
            paintPlayTriangle(canvas, rect.center, 12, const Color(0xEEFFFFFF));
            continue;
          }
          final b = ui.ParagraphBuilder(ui.ParagraphStyle(fontFamily: _iconFamily(icon), fontSize: 15, textAlign: TextAlign.center))
            ..pushStyle(ui.TextStyle(color: const Color(0xEEFFFFFF), fontFamily: _iconFamily(icon), fontSize: 15))
            ..addText(String.fromCharCode(icon.codePoint));
          final p = b.build()..layout(const ui.ParagraphConstraints(width: btn));
          canvas.drawParagraph(p, Offset(rect.left, rect.center.dy - p.height / 2));
        }
      } else if (!o._locked) {
        // 未锁定时铺一层几乎不可见的底色：Windows / macOS 按像素透明度做命中判定，
        // 全透明处点不到，铺上后整个窗口都能悬停和拖动。
        canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0x02000000));
      }
      canvas.drawParagraph(mainBase, mainOffset);
      if (subPara != null) canvas.drawParagraph(subPara, subOffset);
    }

    void paintPlayed(Canvas canvas) {
      if (!singing) return;
      canvas.drawParagraph(mainPlayed, mainOffset);
    }

    return _Frame(paintBase, paintPlayed, clip, hover || unlockOnly ? buttons : const []);
  }

  static String _iconFamily(IconData icon) =>
      icon.fontPackage == null ? icon.fontFamily! : 'packages/${icon.fontPackage}/${icon.fontFamily}';
}
