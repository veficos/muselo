import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/services.dart' show TextInputAction;
import 'package:flutter/widgets.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../components/common/text.dart';
import '../../components/ios/ios_list.dart';
import '../../components/ios/ios_nav_bar.dart';
import '../../components/ios/ios_states.dart';
import '../../components/ios/ios_theme.dart';
import '../../core/cloud/accounts.dart';
import '../../core/cloud/drive.dart';
import '../../core/cloud/http.dart';
import '../../core/cloud/models.dart';
import '../../core/cloud/providers.dart';
import '../../lang/i18n.dart';
import '../../navigation/navigation.dart' as navigations;
import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/log.dart';
import '../../utils/pixel_ratio.dart';
import '../../utils/tools.dart';
import '../../utils/platform_features.dart' show isDesktopPlatform, supportsInAppWebView;
import 'actions.dart';

/// 网盘登录页，按 [CloudProviderInfo.login] 的类型选择登录方式。
///
/// * OAuth 与网页登录在应用内网页中完成；标记为 systemBrowser 的 OAuth（如 Google）改用系统浏览器。
/// * 扫码登录显示二维码并轮询状态；PikPak 用账号密码；网络存储与媒体服务器填写服务器连接表单。
/// * 本次构建没有开发者应用参数的网盘、以及不带 WebView 的平台上需要网页的登录方式，只显示说明。
///
/// 登录成功后添加账号、提示并返回上一页。
class CloudLogin extends StatefulWidget {
  final String componentId;
  final String providerId;
  const CloudLogin({super.key, required this.componentId, required this.providerId});
  @override
  State<CloudLogin> createState() => _CloudLoginState();
}

class _CloudLoginState extends State<CloudLogin> {
  CloudProviderInfo? _provider;
  bool _busy = false;
  bool _done = false;
  String _error = '';

  // 账号密码登录的输入。登录按钮在导航栏上，需要在页面这一层判断是否可点。
  String _user = '';
  String _password = '';

  // 服务器连接表单的输入，按字段 key 存放。
  final Map<String, String> _server = {};

  @override
  void initState() {
    super.initState();
    _provider = cloudProviderById(widget.providerId);
  }

  // 执行登录并保存账号；进行中或已成功时忽略重复调用，失败时在页面顶部显示原因。
  Future<void> _finish(Future<CloudLoginResult> Function() login) async {
    if (_done || _busy) return;
    setState(() {
      _busy = true;
      _error = '';
    });
    try {
      final result = await login();
      final account = await addCloudAccount(widget.providerId, result);
      _done = true;
      toast(i18n.t('cloud_login_success', {'name': account.name}));
      if (mounted) navigations.pop(widget.componentId);
    } catch (error) {
      log.warn('[网盘] 登录失败：$error');
      if (mounted) setState(() => _error = cloudErrorText(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // 连接服务器，并把认证失败和表单校验错误换成本地化文案。
  Future<CloudLoginResult> _serverLogin(ServerLogin spec) async {
    try {
      return await spec.login({for (final e in _server.entries) e.key: e.value});
    } on CloudAuthExpired {
      throw CloudException(i18n.t('network_auth_failed'));
    } on CloudException catch (e) {
      final key = const {
        'invalid address': 'network_error_address',
        'invalid path': 'network_error_path',
        'invalid port': 'network_error_port',
        'share name required': 'network_error_share',
        'export path required': 'network_error_export',
      }[e.message];
      if (key != null) throw CloudException(i18n.t(key));
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _provider;
    final title = p == null
        ? ''
        : i18n.t(p.login is ServerLogin ? 'network_connect_title' : 'cloud_login_title', {'name': cloudProviderName(p.id)});
    final config = p?.config ?? const <String, String>{};
    final Widget body = switch (p?.login) {
      null => const SizedBox.shrink(),
      _ when !p!.available => Padding(
          padding: EdgeInsets.symmetric(horizontal: scaleSizeW(32), vertical: scaleSizeH(24)),
          child: MuseloText(i18n.t('cloud_not_available_tip', {'name': cloudProviderName(p.id)}),
              size: IosType.ptBody, textAlign: TextAlign.center, color: IosColors.secondaryLabel(context.theme)),
        ),
      // 不带 WebView 的平台（如 Linux）：网页登录和应用内 OAuth 只显示说明。
      OAuthLogin(systemBrowser: false) || WebLogin() when !supportsInAppWebView => Padding(
          padding: EdgeInsets.symmetric(horizontal: scaleSizeW(32), vertical: scaleSizeH(24)),
          child: MuseloText(i18n.t('cloud_web_login_unsupported', {'name': cloudProviderName(p.id)}),
              size: IosType.ptBody, textAlign: TextAlign.center, color: IosColors.secondaryLabel(context.theme)),
        ),
      final OAuthLogin spec when spec.systemBrowser => _BrowserOAuthView(spec: spec, config: config, onCode: _finish),
      final OAuthLogin spec => _OAuthView(spec: spec, config: config, onCode: _finish),
      PasswordLogin() => _PasswordView(
          onUser: (v) => setState(() => _user = v.trim()),
          onPassword: (v) => setState(() => _password = v),
          onSubmit: () {
            final login = p.login;
            if (login is PasswordLogin && _user.isNotEmpty && _password.isNotEmpty) {
              _finish(() => login.login(config, _user, _password));
            }
          },
        ),
      final WebLogin spec => _WebLoginView(spec: spec, onLogin: _finish),
      final QrLogin spec => _QrView(providerId: widget.providerId, spec: spec, onResult: (r) => _finish(() async => r)),
      final ServerLogin spec => _ServerView(providerId: widget.providerId, spec: spec, values: _server, onChanged: (k, v) => setState(() => _server[k] = v)),
    };
    final login = p?.login;
    final Widget? trailing = switch (login) {
      PasswordLogin() when p!.available => IosBarTextButton(
          i18n.t('cloud_login'),
          primary: true,
          onPress: _user.isEmpty || _password.isEmpty ? null : () => _finish(() => login.login(config, _user, _password)),
        ),
      ServerLogin() => IosBarTextButton(
          i18n.t('network_connect'),
          primary: true,
          onPress: login.fields.any((f) => f.required && (_server[f.key] ?? '').trim().isEmpty)
              ? null
              : () => _finish(() => _serverLogin(login)),
        ),
      _ => null,
    };
    return CloudPage(
      componentId: widget.componentId,
      title: title,
      busy: _busy,
      trailing: trailing,
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_error.isNotEmpty)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: scaleSizeW(16), vertical: scaleSizeH(6)),
            child: MuseloText(i18n.t('cloud_login_failed', {'message': _error}), size: IosType.ptFootnote, color: IosColors.destructiveText(context.theme)),
          ),
        Expanded(child: body),
      ]),
    );
  }
}

// ---------------------------------------------------------------- 网页

// 登录用的网页。每次打开前清空 Cookie 和网页存储（localStorage 等），避免自动登录上一个账号。
// [intercept] 返回 true 的地址不会被加载。
class _LoginWebView extends StatefulWidget {
  final String url;
  final String? userAgent;
  final String? userScript;
  final bool Function(Uri url)? intercept;
  final void Function(InAppWebViewController controller)? onCreated;
  final void Function(String url)? onLoaded;
  const _LoginWebView({required this.url, this.userAgent, this.userScript, this.intercept, this.onCreated, this.onLoaded});

  @override
  State<_LoginWebView> createState() => _LoginWebViewState();
}

class _LoginWebViewState extends State<_LoginWebView> {
  bool _ready = false;
  double _progress = 0;

  @override
  void initState() {
    super.initState();
    _clear().whenComplete(() {
      if (mounted) setState(() => _ready = true);
    });
  }

  static Future<void> _clear() async {
    await CookieManager.instance().deleteAllCookies().catchError((Object _) => false);
    try {
      if (Platform.isAndroid) {
        await WebStorageManager.instance().deleteAllData();
      } else if (Platform.isIOS || Platform.isMacOS) {
        await WebStorageManager.instance()
            .removeDataModifiedSince(dataTypes: WebsiteDataType.ALL, date: DateTime.fromMillisecondsSinceEpoch(0));
      }
    } catch (error) {
      log.warn('[网盘] 清空网页存储失败：$error');
    }
  }

  bool _intercepted(WebUri? url) {
    if (url == null || widget.intercept == null) return false;
    return widget.intercept!(Uri.parse(url.toString()));
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) return const IosLoadingView();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_progress < 1)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FractionallySizedBox(
            widthFactor: _progress.clamp(0.05, 1),
            child: Container(height: 2, color: context.theme.tokens.accent),
          ),
        ),
      Expanded(
        child: InAppWebView(
          initialUrlRequest: URLRequest(url: WebUri(widget.url)),
          initialSettings: InAppWebViewSettings(
            userAgent: widget.userAgent,
            javaScriptEnabled: true,
            useShouldOverrideUrlLoading: widget.intercept != null,
            thirdPartyCookiesEnabled: true,
            sharedCookiesEnabled: true,
          ),
          initialUserScripts: widget.userScript == null
              ? null
              : UnmodifiableListView([
                  UserScript(source: widget.userScript!, injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START, forMainFrameOnly: false),
                ]),
          onWebViewCreated: (c) => widget.onCreated?.call(c),
          shouldOverrideUrlLoading: (c, action) async =>
              _intercepted(action.request.url) ? NavigationActionPolicy.CANCEL : NavigationActionPolicy.ALLOW,
          onLoadStart: (c, url) {
            if (_intercepted(url)) c.stopLoading();
          },
          onProgressChanged: (c, p) {
            if (mounted) setState(() => _progress = p / 100);
          },
          onLoadStop: (c, url) {
            if (url != null) widget.onLoaded?.call(url.toString());
          },
        ),
      ),
    ]);
  }
}

class _OAuthView extends StatefulWidget {
  final OAuthLogin spec;
  final Map<String, String> config;
  final Future<void> Function(Future<CloudLoginResult> Function() login) onCode;
  const _OAuthView({required this.spec, required this.config, required this.onCode});
  @override
  State<_OAuthView> createState() => _OAuthViewState();
}

class _OAuthViewState extends State<_OAuthView> {
  final _state = randomHex(8);
  final _pkce = Pkce.create();
  bool _handled = false;

  // 跳转到回调地址时取出 code 并换取令牌，该地址本身不加载。state 不符或授权出错时报登录失败。
  bool _intercept(Uri url) {
    final redirect = Uri.tryParse(widget.config[redirectUriField] ?? '');
    if (redirect == null || url.scheme != redirect.scheme || url.host != redirect.host) return false;
    if (redirect.path.isNotEmpty && redirect.path != '/' && url.path != redirect.path) return false;
    if (!url.queryParameters.containsKey('code') && !url.queryParameters.containsKey('error')) return false;
    if (_handled) return true;
    _handled = true;
    final q = url.queryParameters;
    final code = q['code'];
    if (code == null || q['state'] != _state) {
      unawaited(widget.onCode(() async => throw CloudException(q['error_description'] ?? q['error'] ?? 'state mismatch')));
      _handled = false;
      return true;
    }
    unawaited(widget.onCode(() => widget.spec.exchange(widget.config, code, _pkce)).whenComplete(() => _handled = false));
    return true;
  }

  @override
  Widget build(BuildContext context) => _LoginWebView(
    url: widget.spec.authorizeUrl(widget.config, _state, _pkce).toString(),
    intercept: _intercept,
  );
}

// 系统浏览器 OAuth：在本机 127.0.0.1 的随机端口监听回调，用应用内的系统浏览器页打开授权页
// （Android 自定义标签页、iOS SFSafariViewController；桌面端用外部浏览器）。
// 移动端应用始终在前台，回调能及时收到。
class _BrowserOAuthView extends StatefulWidget {
  final OAuthLogin spec;
  final Map<String, String> config;
  final Future<void> Function(Future<CloudLoginResult> Function() login) onCode;
  const _BrowserOAuthView({required this.spec, required this.config, required this.onCode});
  @override
  State<_BrowserOAuthView> createState() => _BrowserOAuthViewState();
}

class _BrowserOAuthViewState extends State<_BrowserOAuthView> {
  final _state = randomHex(8);
  final _pkce = Pkce.create();
  HttpServer? _server;
  Uri? _authorize;
  bool _handled = false;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  @override
  void dispose() {
    unawaited(_server?.close(force: true));
    super.dispose();
  }

  Future<void> _start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    if (!mounted) {
      unawaited(server.close(force: true));
      return;
    }
    _server = server;
    final config = {...widget.config, redirectUriField: 'http://127.0.0.1:${server.port}/'};
    setState(() => _authorize = widget.spec.authorizeUrl(config, _state, _pkce));
    server.listen((request) => _onRequest(request, config));
    _open();
  }

  void _open() {
    final url = _authorize;
    if (url != null) unawaited(launchUrl(url, mode: isDesktopPlatform ? LaunchMode.externalApplication : LaunchMode.inAppBrowserView));
  }

  Future<void> _onRequest(HttpRequest request, Map<String, String> config) async {
    final q = request.uri.queryParameters;
    final isCallback = q.containsKey('code') || q.containsKey('error');
    final code = q['code'];
    final ok = code != null && q['state'] == _state;
    final text = ok ? i18n.t('cloud_browser_login_done') : i18n.t('cloud_browser_login_failed');
    request.response
      ..statusCode = isCallback ? 200 : 404
      ..headers.contentType = ContentType.html
      ..write(isCallback ? '<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width">'
          '<p style="font:17px -apple-system,sans-serif;text-align:center;margin-top:40vh">$text</p>' : '');
    await request.response.close();
    if (!isCallback || _handled || !mounted) return;
    if (!ok) {
      unawaited(widget.onCode(() async => throw CloudException(q['error_description'] ?? q['error'] ?? 'state mismatch')));
      return;
    }
    _handled = true;
    unawaited(closeInAppWebView().catchError((Object _) {}));
    unawaited(widget.onCode(() => widget.spec.exchange(config, code, _pkce)).whenComplete(() => _handled = false));
  }

  @override
  Widget build(BuildContext context) {
    return ListView(padding: EdgeInsets.only(top: scaleSizeH(16), bottom: scaleSizeH(40)), children: [
      IosSection(footer: i18n.t('cloud_browser_login_tip'), children: [
        IosRow(title: i18n.t('cloud_browser_login_open'), centerTitle: true, tinted: true, onTap: _authorize == null ? null : _open),
      ]),
    ]);
  }
}

class _WebLoginView extends StatefulWidget {
  final WebLogin spec;
  final Future<void> Function(Future<CloudLoginResult> Function() login) onLogin;
  const _WebLoginView({required this.spec, required this.onLogin});
  @override
  State<_WebLoginView> createState() => _WebLoginViewState();
}

class _WebLoginViewState extends State<_WebLoginView> {
  final _messages = <dynamic>[];
  final _nonce = randomHex(8);
  Timer? _timer;
  bool _checking = false;
  bool _finished = false;

  // 拦截到的登录正在换取令牌，期间再拦截到的跳转直接取消。
  bool _intercepting = false;

  @override
  void initState() {
    super.initState();
    // 部分网站登录后只通过请求设置 Cookie、不跳转页面，所以每 3 秒检查一次登录状态。
    if (widget.spec.check != null) _timer = Timer.periodic(const Duration(seconds: 3), (_) => _check());
  }

  bool _intercept(Uri url) {
    final login = widget.spec.intercept?.call(url, _nonce);
    if (login == null) return false;
    if (_intercepting || _finished) return true;
    _intercepting = true;
    unawaited(widget.onLogin(() => login).whenComplete(() => _intercepting = false));
    return true;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  // 读取相关网址的 Cookie 和页面脚本发来的消息，交给 spec.check 判断是否已登录。
  Future<void> _check() async {
    final check = widget.spec.check;
    if (check == null || _checking || _finished) return;
    _checking = true;
    try {
      final cookies = <String, Map<String, String>>{};
      for (final u in widget.spec.cookieUrls) {
        final list = await CookieManager.instance().getCookies(url: WebUri(u));
        cookies[u] = {for (final c in list) c.name: '${c.value}'};
      }
      final result = await check(WebLoginState(cookies, List.of(_messages)));
      if (result != null && !_finished && mounted) {
        _finished = true;
        _timer?.cancel();
        unawaited(widget.onLogin(() async => result));
      }
    } catch (error) {
      log.warn('[网盘] 检查网页登录状态失败：$error');
    } finally {
      _checking = false;
    }
  }

  @override
  Widget build(BuildContext context) => _LoginWebView(
    url: widget.spec.startUrlFor?.call(_nonce) ?? widget.spec.startUrl,
    userAgent: widget.spec.userAgent,
    userScript: widget.spec.userScript,
    intercept: widget.spec.intercept == null ? null : _intercept,
    // 注入脚本通过名为 muselo 的 JS handler 回传消息，只保留最近 20 条。
    onCreated: (c) => c.addJavaScriptHandler(
      handlerName: 'muselo',
      callback: (List<dynamic> args) {
        if (args.isNotEmpty) _messages.add(args.first);
        if (_messages.length > 20) _messages.removeAt(0);
        unawaited(_check());
        return null;
      },
    ),
    onLoaded: (_) {
      unawaited(_check());
    },
  );
}

// ---------------------------------------------------------------- 扫码

class _QrView extends StatefulWidget {
  final String providerId;
  final QrLogin spec;
  final void Function(CloudLoginResult result) onResult;
  const _QrView({required this.providerId, required this.spec, required this.onResult});
  @override
  State<_QrView> createState() => _QrViewState();
}

// 生成二维码后每 2 秒轮询扫码状态，过期或完成时停止。
class _QrViewState extends State<_QrView> {
  QrSession? _session;
  QrState _state = QrState.waiting;
  String _error = '';
  Timer? _timer;
  bool _polling = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _start() async {
    _timer?.cancel();
    setState(() {
      _session = null;
      _state = QrState.waiting;
      _error = '';
    });
    try {
      final s = await widget.spec.start();
      if (!mounted) return;
      setState(() => _session = s);
      _timer = Timer.periodic(const Duration(seconds: 2), (_) => _poll());
    } catch (error) {
      if (mounted) setState(() => _error = cloudErrorText(error));
    }
  }

  Future<void> _poll() async {
    final s = _session;
    if (s == null || _polling) return;
    _polling = true;
    try {
      final (state, result) = await s.poll();
      if (!mounted || !identical(s, _session)) return;
      setState(() => _state = state);
      if (state == QrState.expired) _timer?.cancel();
      if (state == QrState.done && result != null) {
        _timer?.cancel();
        widget.onResult(result);
      }
    } catch (error) {
      log.warn('[网盘] 扫码状态查询失败：$error');
    } finally {
      _polling = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final s = _session;
    // 网盘专用的文案（如 Plex 的授权页）以「<键>_<网盘 id>」覆盖通用文案。
    String text(String key) {
      final own = i18n.t('${key}_${widget.providerId}');
      return own.isEmpty ? i18n.t(key) : own;
    }

    final status = switch (_state) {
      QrState.waiting => text('cloud_qr_waiting'),
      QrState.scanned => text('cloud_qr_scanned'),
      QrState.expired => text('cloud_qr_expired'),
      QrState.done => text('cloud_qr_done'),
    };
    return ListView(padding: EdgeInsets.only(top: scaleSizeH(16), bottom: scaleSizeH(40)), children: [
      Center(
        child: Container(
          width: scaleSizeW(240),
          height: scaleSizeW(240),
          padding: EdgeInsets.all(scaleSizeW(12)),
          decoration: BoxDecoration(color: const Color(0xFFFFFFFF), borderRadius: BorderRadius.circular(scaleSizeW(12))),
          child: s == null
              ? Center(child: _error.isEmpty ? CupertinoActivityIndicator(radius: scaleSizeW(10)) : const SizedBox.shrink())
              : QrImageView(data: s.content, padding: EdgeInsets.zero, backgroundColor: const Color(0xFFFFFFFF)),
        ),
      ),
      SizedBox(height: scaleSizeH(12)),
      Center(
        child: MuseloText(_error.isNotEmpty ? _error : status,
            size: IosType.ptSubhead, color: _error.isNotEmpty ? IosColors.destructive(theme) : IosColors.secondaryLabel(theme)),
      ),
      SizedBox(height: scaleSizeH(12)),
      IosSection(footer: text('cloud_qr_tip'), children: [
        IosRowDivided(children: [
          IosRow(title: text('cloud_qr_refresh'), centerTitle: true, tinted: true, onTap: _start),
          if (s != null && (s.appLink ?? s.content).startsWith('http'))
            IosRow(title: text('cloud_qr_open'), centerTitle: true, tinted: true, onTap: () => openUrl(s.appLink ?? s.content)),
        ]),
      ]),
    ]);
  }
}

// ---------------------------------------------------------------- 账号密码

class _PasswordView extends StatefulWidget {
  final ValueChanged<String> onUser;
  final ValueChanged<String> onPassword;
  final VoidCallback onSubmit;
  const _PasswordView({required this.onUser, required this.onPassword, required this.onSubmit});
  @override
  State<_PasswordView> createState() => _PasswordViewState();
}

class _PasswordViewState extends State<_PasswordView> {
  String _user = '';
  String _password = '';

  @override
  Widget build(BuildContext context) {
    // 「登录」在导航栏右上角，两项都填写后才可点按；回车在用户名框跳到密码框，在密码框直接提交。
    // 包进 AutofillGroup，让系统或密码管理器能识别并保存这组账号密码。
    return AutofillGroup(
      child: ListView(padding: EdgeInsets.only(top: scaleSizeH(8), bottom: scaleSizeH(40)), children: [
        IosSection(footer: i18n.t('cloud_password_tip'), children: [
          CloudField(
            label: i18n.t('cloud_username'),
            value: _user,
            autofocus: true,
            autofillHints: const [AutofillHints.username],
            textInputAction: TextInputAction.next,
            onSubmitted: (_) => FocusScope.of(context).nextFocus(),
            onChanged: (v) {
              _user = v;
              widget.onUser(v);
            },
          ),
          CloudField(
            label: i18n.t('cloud_password'),
            value: _password,
            secure: true,
            autofillHints: const [AutofillHints.password],
            textInputAction: TextInputAction.go,
            onSubmitted: (_) => widget.onSubmit(),
            onChanged: (v) {
              _password = v;
              widget.onPassword(v);
            },
          ),
        ]),
      ]),
    );
  }
}

// ---------------------------------------------------------------- 服务器连接

class _ServerView extends StatelessWidget {
  final String providerId;
  final ServerLogin spec;
  final Map<String, String> values;
  final void Function(String key, String value) onChanged;
  const _ServerView({required this.providerId, required this.spec, required this.values, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    // 「连接」按钮在导航栏右上角，必填项都填好才可点按；连接时会实际列出一次目录来验证。
    // 首个字段自动聚焦，回车依次跳到下一个字段，最后一个字段的回车键为「完成」。
    final fields = spec.fields;
    return ListView(padding: EdgeInsets.only(top: scaleSizeH(8), bottom: scaleSizeH(40)), children: [
      IosSection(footer: i18n.t('network_tip_$providerId'), children: [
        for (final (i, f) in fields.indexed)
          CloudField(
            label: f.required ? i18n.t(f.label) : '${i18n.t(f.label)}${i18n.t('network_optional')}',
            value: values[f.key] ?? '',
            placeholder: f.hint.isEmpty ? null : i18n.t(f.hint),
            secure: f.secure,
            keyboardType: f.number ? TextInputType.number : (f.key == 'host' || f.key == 'url' ? TextInputType.url : null),
            autofocus: i == 0,
            textInputAction: i == fields.length - 1 ? TextInputAction.done : TextInputAction.next,
            onSubmitted: i == fields.length - 1 ? null : (_) => FocusScope.of(context).nextFocus(),
            onChanged: (v) => onChanged(f.key, v),
          ),
      ]),
    ]);
  }
}
