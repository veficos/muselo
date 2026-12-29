import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../theme/theme.dart';

class _StatusBarEntry {
  String style = 'default';
}

/// 状态栏样式管理。挂载着的 [MuseloStatusBar] 会让状态栏变为沉浸透明，图标深浅跟随最后挂载那个所在的主题；
/// 全部卸载后恢复默认颜色与 [setBarStyle] 设定的样式。
///
/// Android 上经原生通道 com.muselo.app/windowStatusBar 设置（每帧最多一次，过期的请求被丢弃），
/// 其它平台用 [SystemChrome] / [AnnotatedRegion]。
class MuseloStatusBar extends StatefulWidget {
  final Widget? child;
  const MuseloStatusBar({super.key, this.child});

  static const _native = MethodChannel('com.muselo.app/windowStatusBar');
  static final _entries = <_StatusBarEntry>[];
  static Future<int?>? _defaultColor;
  static String _defaultStyle = 'default';
  static bool? _translucent;
  static bool _initialized = false;
  static bool _pending = false;
  static int _revision = 0;
  static bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static void _schedule() {
    if (!_android) return;
    _revision++;
    if (_pending) return;
    _pending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _pending = false;
      final revision = _revision;
      // 原生窗口的初始状态栏颜色只查询一次；await 期间若又有新请求，本次作废交给下一次。
      final defaultColor = await (_defaultColor ??= _native.invokeMethod<int>('defaults'));
      if (revision != _revision) return;
      final translucent = _entries.isNotEmpty;
      final values = <String, Object>{
        'style': translucent ? _entries.last.style : _defaultStyle,
        'color': translucent ? 0 : defaultColor ?? 0xff000000,
        if (!_initialized) 'hidden': false,
        if (!_initialized || _translucent != translucent || translucent)
          'translucent': translucent,
      };
      _initialized = true;
      _translucent = translucent;
      await _native.invokeMethod<void>('apply', values);
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  /// 透明状态栏与导航栏的系统样式，图标颜色与 [isDark] 相反以保证可见。
  static SystemUiOverlayStyle styleOf(bool isDark) => SystemUiOverlayStyle(
        statusBarColor: const Color(0x00000000),
        statusBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
        statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
        systemNavigationBarColor: const Color(0x00000000),
        systemNavigationBarContrastEnforced: false,
        systemNavigationBarIconBrightness: isDark ? Brightness.light : Brightness.dark,
      );

  /// 设置默认样式：'dark-content'（深色图标）或其它值（浅色图标）。
  static void setBarStyle(String style) {
    _defaultStyle = style;
    if (_android) {
      _native.invokeMethod<void>('setStyle', style);
    } else {
      SystemChrome.setSystemUIOverlayStyle(styleOf(style != 'dark-content'));
    }
  }

  @override
  State<MuseloStatusBar> createState() => _MuseloStatusBarState();
}

class _MuseloStatusBarState extends State<MuseloStatusBar> {
  final _entry = _StatusBarEntry();

  @override
  void initState() {
    super.initState();
    MuseloStatusBar._entries.add(_entry);
  }

  @override
  void dispose() {
    MuseloStatusBar._entries.remove(_entry);
    MuseloStatusBar._schedule();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    _entry.style = theme.isDark ? 'light-content' : 'dark-content';
    MuseloStatusBar._schedule();
    final style = MuseloStatusBar._android
        ? SystemUiOverlayStyle(
            systemNavigationBarColor: const Color(0x00000000),
            systemNavigationBarContrastEnforced: false,
            systemNavigationBarIconBrightness: theme.isDark ? Brightness.light : Brightness.dark,
          )
        : MuseloStatusBar.styleOf(theme.isDark);
    return AnnotatedRegion<SystemUiOverlayStyle>(value: style, child: widget.child ?? const SizedBox.shrink());
  }
}
