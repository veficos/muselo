import 'dart:async';
import 'dart:ffi' show Abi;
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import 'lyric/desktop_lyric_overlay.dart';

/// 桌面版（Windows / Linux）的「原生层」：在 Dart 中实现与 Android / iOS 原生插件同名的 `com.muselo.app/*` 通道，
/// 业务代码无需区分平台。接管范围与 iOS 插件（muselo_native_ios）对齐：
/// utils、appState、intent、locale、exceptionHandler、lyricDesktop 及对应的事件通道。
/// 其他通道在 Dart 侧已按 Platform.isAndroid 走纯 Dart 路径，这里不接管，调用仍会得到 MissingPluginException。
///
/// 做法是替换 binding 的 [BinaryMessenger]：发往受管通道的消息在进程内解码处理，其余原样转发给引擎。
class DesktopFlutterBinding extends WidgetsFlutterBinding {
  DesktopFlutterBinding._();

  /// 在 runApp 之前调用，代替 [WidgetsFlutterBinding.ensureInitialized]；重复调用无效。
  static void ensureInitialized() {
    if (_created) return;
    _created = true;
    DesktopFlutterBinding._();
  }

  static bool _created = false;

  @override
  BinaryMessenger createBinaryMessenger() => _DesktopMessenger(super.createBinaryMessenger());
}

const _prefix = 'com.muselo.app/';
const _codec = StandardMethodCodec();

/// 拦截受管通道的 messenger；同时记下 Dart 侧注册的消息处理器，以便模拟原生端向 Dart 推送事件和调用方法。
class _DesktopMessenger extends BinaryMessenger {
  _DesktopMessenger(this._inner) {
    _host = _DesktopHost(this);
  }

  final BinaryMessenger _inner;
  late final _DesktopHost _host;
  final _handlers = <String, MessageHandler>{};

  @override
  Future<void> handlePlatformMessage(String channel, ByteData? data, ui.PlatformMessageResponseCallback? callback) =>
      // ignore: deprecated_member_use
      _inner.handlePlatformMessage(channel, data, callback);

  @override
  Future<ByteData?>? send(String channel, ByteData? message) {
    if (!channel.startsWith(_prefix) || !_host.handles(channel.substring(_prefix.length))) {
      return _inner.send(channel, message);
    }
    final call = _codec.decodeMethodCall(message);
    return _host.handle(channel.substring(_prefix.length), call).then<ByteData?>(
      (value) => identical(value, _notImplemented) ? null : _codec.encodeSuccessEnvelope(value),
      onError: (Object error) => error is PlatformException
          ? _codec.encodeErrorEnvelope(code: error.code, message: error.message, details: error.details)
          : _codec.encodeErrorEnvelope(code: 'error', message: '$error'),
    );
  }

  @override
  void setMessageHandler(String channel, MessageHandler? handler) {
    if (handler == null) {
      _handlers.remove(channel);
    } else {
      _handlers[channel] = handler;
    }
    _inner.setMessageHandler(channel, handler);
  }

  /// 向 Dart 侧事件通道 [name] 推送一个事件，相当于原生 EventSink.success。
  void emit(String name, Object? event) {
    final handler = _handlers['$_prefix$name'];
    if (handler != null) unawaited(handler(_codec.encodeSuccessEnvelope(event)));
  }

  /// 调用 Dart 侧通过 setMethodCallHandler 注册的方法，相当于原生 channel.invokeMethod。
  void invoke(String name, String method, Object? arguments) {
    final handler = _handlers['$_prefix$name'];
    if (handler != null) unawaited(handler(_codec.encodeMethodCall(MethodCall(method, arguments))));
  }
}

/// 方法未实现的标记：回复空消息，调用方因此得到 MissingPluginException，与原生端未实现的方法表现一致。
const _notImplemented = Object();

/// 受管通道的具体实现；监听应用生命周期与窗口尺寸，转成 appState、utils_event 上报。
class _DesktopHost with WidgetsBindingObserver {
  _DesktopHost(this._messenger);

  final _DesktopMessenger _messenger;
  final _listening = <String>{};
  String _appState = 'active';
  bool _observing = false;
  Size _lastWindowSize = Size.zero;

  static const _methodChannels = {'utils', 'appState', 'intent', 'locale', 'exceptionHandler', 'lyricDesktop'};
  static const _eventChannels = {'utils_event', 'intent_event', 'lyricDesktop_event'};

  bool handles(String name) => _methodChannels.contains(name) || _eventChannels.contains(name);

  ui.FlutterView? get _view {
    final dispatcher = ui.PlatformDispatcher.instance;
    return dispatcher.implicitView ?? (dispatcher.views.isEmpty ? null : dispatcher.views.first);
  }

  Size get _physicalSize => _view?.physicalSize ?? Size.zero;

  void _observe() {
    if (_observing) return;
    _observing = true;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final next = switch (state) {
      AppLifecycleState.resumed => 'active',
      AppLifecycleState.inactive => 'inactive',
      _ => 'background',
    };
    if (next == _appState) return;
    _appState = next;
    _messenger.invoke('appState', 'appStateDidChange', {'app_state': next});
  }

  @override
  void didChangeMetrics() {
    if (!_listening.contains('utils_event')) return;
    final size = _physicalSize;
    if (size == _lastWindowSize || size.isEmpty) return;
    _lastWindowSize = size;
    _messenger.emit('utils_event', {'name': 'screen-size-changed', 'width': size.width.round(), 'height': size.height.round()});
  }

  Future<Object?> handle(String name, MethodCall call) async {
    if (_eventChannels.contains(name)) {
      if (call.method == 'listen') _listening.add(name);
      if (call.method == 'cancel') _listening.remove(name);
      return null;
    }
    _observe();
    final args = call.arguments is List ? call.arguments as List : const [];
    // lyricDesktop：桌面歌词窗（lib/desktop/lyric），方法与 Android 悬浮窗一致。
    if (name == 'lyricDesktop') {
      final overlay = DesktopLyricOverlay.instance;
      overlay.emit ??= (event) => _messenger.emit('lyricDesktop_event', event);
      return overlay.handle(call.method, args);
    }
    Object? arg(int i) => i < args.length ? args[i] : null;
    switch (call.method) {
      // —— utils
      case 'exitApp':
        Timer.run(() => exit(0));
        return null;
      case 'formatLogTime':
        return _formatLogTime(DateTime.fromMillisecondsSinceEpoch(((arg(0) as num?) ?? 0).toInt()));
      case 'getSdkInt':
        return 0;
      case 'getSupportedAbis':
        return [Abi.current().toString()];
      case 'screenkeepAwake' || 'screenUnkeepAwake' || 'listenWindowSizeChanged':
        _lastWindowSize = _physicalSize;
        return null;
      case 'getWIFIIPV4Address':
        return _ipv4Address();
      case 'getDeviceName':
        return Platform.localHostname;
      case 'isNotificationsEnabled' || 'openNotificationPermissionActivity':
        return true;
      case 'isIgnoringBatteryOptimization' || 'requestIgnoreBatteryOptimization':
        return true;
      case 'shareText':
        // 桌面没有系统分享面板，改为复制到剪贴板。
        await Clipboard.setData(ClipboardData(text: '${arg(2) ?? ''}'));
        return null;
      case 'shareFiles':
        // 桌面不做文件分享，改为在文件管理器中显示文件所在的文件夹。
        final paths = ((arg(2) as List?) ?? const []).cast<String>().where((p) => File(p).existsSync());
        if (paths.isNotEmpty) await _revealFile(paths.first);
        return null;
      case 'getSystemLocales':
        return _systemLocale();
      case 'getWindowLayoutSnapshot':
        final size = _physicalSize;
        return {
          'width': size.width.round(),
          'height': size.height.round(),
          'density': _view?.devicePixelRatio ?? 1.0,
          'fontScale': ui.PlatformDispatcher.instance.textScaleFactor,
          'frameWidth': size.width.round(),
          'frameHeight': size.height.round(),
        };
      case 'getStatusBarHeight':
        return 0.0;
      case 'getWindowSize' || 'getStartupWindowSize':
        final size = _physicalSize;
        return {'width': size.width.round(), 'height': size.height.round()};
      case 'installApk':
        throw PlatformException(code: 'unsupported', message: 'Installing APK is not supported on desktop');

      // —— locale
      case 'lowercase':
        final values = ((call.arguments as Map?)?['values'] as List?) ?? const [];
        return [
          for (final units in values) String.fromCharCodes((units as List).cast<int>()).toLowerCase().codeUnits,
        ];
      case 'casingData':
        return {'undefined': <int>[], 'lowercase': <String, String>{}};
      case 'sort':
        return _sortOrder((call.arguments as Map?) ?? const {});

      // —— appState
      case 'getConstants':
        return {'initialAppState': _appState, 'initialReadyActivityGeneration': _appState == 'active' ? 1 : 0};
      case 'getCurrentAppState':
        return {'app_state': _appState};

      // —— intent
      case 'getInitialURL':
        return null;
      case 'canOpenURL':
        final uri = Uri.tryParse('${arg(0) ?? ''}');
        return uri != null && uri.hasScheme;
      case 'openURL':
        final text = '${arg(0) ?? ''}';
        final uri = Uri.tryParse(text);
        if (uri == null || !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
          throw PlatformException(code: 'EUNSPECIFIED', message: 'Unable to open URL: $text');
        }
        return true;

      // —— exceptionHandler
      case 'install':
        return null;

      default:
        return _notImplemented;
    }
  }

  static String _two(int v) => v.toString().padLeft(2, '0');

  static String _formatLogTime(DateTime t) =>
      '${t.year}/${t.month}/${t.day} ${_two(t.hour)}:${_two(t.minute)}:${_two(t.second)}';

  /// 系统语言，格式与 Android UtilsModule.getSystemLocales 相同，如 "zh_cn"、"en_us"；无地区的中文按书写系统补 tw / cn。
  static String _systemLocale() {
    final locale = ui.PlatformDispatcher.instance.locale;
    final language = locale.languageCode.toLowerCase();
    var country = (locale.countryCode ?? '').toLowerCase();
    if (language == 'zh' && country.isEmpty) country = locale.scriptCode == 'Hant' ? 'tw' : 'cn';
    return country.isEmpty ? language : '${language}_$country';
  }

  /// 第一个非回环、非链路本地的 IPv4 地址；取不到时返回空串。
  static Future<String> _ipv4Address() async {
    try {
      final interfaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
      for (final interface in interfaces) {
        for (final address in interface.addresses) {
          if (!address.isLoopback && !address.isLinkLocal) return address.address;
        }
      }
    } catch (_) {}
    return '';
  }

  /// Windows 用 explorer 选中文件；其他平台打开文件所在文件夹。
  static Future<void> _revealFile(String path) async {
    if (Platform.isWindows) {
      await Process.start('explorer.exe', ['/select,', path], mode: ProcessStartMode.detached);
      return;
    }
    await launchUrl(Uri.file(File(path).parent.path));
  }

  /// 不依赖 ICU 的近似本地化排序，返回排序后的下标：先忽略大小写比较，再按原文比较，仍相同则保持原顺序（稳定）。
  static List<int> _sortOrder(Map args) {
    final List<String?> values;
    final units = args['codeUnits'] as List?;
    if (units != null) {
      values = [for (final item in units) item == null ? null : String.fromCharCodes((item as List).cast<int>())];
    } else {
      values = [for (final item in (args['values'] as List?) ?? const []) item as String?];
    }
    final descending = args['descending'] == true;
    final order = List<int>.generate(values.length, (i) => i);
    int compare(String? a, String? b) {
      if (a == null || b == null) return a == b ? 0 : (a == null ? -1 : 1);
      final r = a.toLowerCase().compareTo(b.toLowerCase());
      return r != 0 ? r : a.compareTo(b);
    }
    order.sort((x, y) {
      var r = compare(values[x], values[y]);
      if (descending) r = -r;
      return r != 0 ? r : x - y;
    });
    return order;
  }
}
