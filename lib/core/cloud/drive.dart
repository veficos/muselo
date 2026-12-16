import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'accounts.dart';
import 'http.dart';
import 'models.dart';
import 'relay.dart';

// ---------------------------------------------------------------- 登录方式

sealed class CloudLoginSpec {
  const CloudLoginSpec();
}

/// 开发者应用参数的键。值只来自编译时 `--dart-define`（见各网盘文件），应用内不提供填写入口。
const clientIdField = 'clientId';
const clientSecretField = 'clientSecret';
const redirectUriField = 'redirectUri';

/// OAuth 授权码：在应用内网页打开授权页，拦截跳转到回调地址的请求取得 code。
///
/// [systemBrowser] 为 true 时改用系统浏览器（Android 自定义标签页、iOS SFSafariViewController）
/// 打开授权页，并在本机 127.0.0.1 的随机端口监听回调；此时回调地址由登录页生成，
/// 以 [redirectUriField] 写入传给 [authorizeUrl] 与 [exchange] 的配置。用于禁止内嵌网页登录的网盘（Google）。
class OAuthLogin extends CloudLoginSpec {
  final Uri Function(Map<String, String> config, String state, Pkce pkce) authorizeUrl;
  final Future<CloudLoginResult> Function(Map<String, String> config, String code, Pkce pkce) exchange;
  final bool systemBrowser;
  const OAuthLogin({required this.authorizeUrl, required this.exchange, this.systemBrowser = false});
}

/// 账号密码登录。
class PasswordLogin extends CloudLoginSpec {
  final Future<CloudLoginResult> Function(Map<String, String> config, String username, String password) login;
  const PasswordLogin(this.login);
}

class Pkce {
  final String verifier;
  final String challenge;
  Pkce._(this.verifier, this.challenge);
  factory Pkce.create() {
    final verifier = randomHex(32);
    final challenge = base64Url.encode(sha256.convert(ascii.encode(verifier)).bytes).replaceAll('=', '');
    return Pkce._(verifier, challenge);
  }
}

/// 网页登录：打开网盘官网让用户自行登录，登录后读取 Cookie 或页面脚本上报的数据，
/// 或拦截官网登录回调地址取得授权码。
class WebLogin extends CloudLoginSpec {
  final String startUrl;

  /// 按本次登录的随机串生成起始地址（用于把随机串放进 state，回调时校验）；给出时忽略 [startUrl]。
  final String Function(String nonce)? startUrlFor;
  final String? userAgent;

  /// 页面开始加载时注入的脚本（可通过 window.flutter_inappwebview.callHandler('muselo', data) 上报）
  final String? userScript;

  /// 需要读取 Cookie 的地址
  final List<String> cookieUrls;

  /// 每次页面加载完成、Cookie 变化或脚本上报后调用；已登录时返回结果，否则返回 null。
  final Future<CloudLoginResult?> Function(WebLoginState state)? check;

  /// 页面跳转前调用；返回非 null 时取消这次跳转，并以返回的 Future 完成登录
  /// （例如跳到官网登录回调地址时，用其中的授权码换取令牌）。
  final Future<CloudLoginResult>? Function(Uri url, String nonce)? intercept;
  const WebLogin({
    this.startUrl = '',
    this.startUrlFor,
    this.userAgent,
    this.userScript,
    this.cookieUrls = const [],
    this.check,
    this.intercept,
  });
}

class WebLoginState {
  /// 地址 → 该地址可见的全部 Cookie（含 HttpOnly）
  final Map<String, Map<String, String>> cookies;

  /// 页面脚本上报的消息
  final List<dynamic> messages;
  const WebLoginState(this.cookies, this.messages);

  String cookieHeader(String url) => (cookies[url] ?? const {}).entries.map((e) => '${e.key}=${e.value}').join('; ');
}

/// 扫码登录：显示二维码并轮询状态。
class QrLogin extends CloudLoginSpec {
  final Future<QrSession> Function() start;
  const QrLogin(this.start);
}

enum QrState { waiting, scanned, expired, done }

abstract class QrSession {
  /// 二维码内容
  String get content;

  /// 用户在本机打开网盘 App 授权的链接（没有时为 null）
  String? get appLink => null;
  Future<(QrState, CloudLoginResult?)> poll();
}

/// 服务器连接表单中的一项（网络存储：SMB、NFS、FTP、WebDAV、AList）。
class ServerField {
  final String key;

  /// i18n 键
  final String label;

  /// 占位提示的 i18n 键
  final String hint;
  final bool required;
  final bool secure;
  final bool number;
  const ServerField(this.key, this.label, {this.hint = '', this.required = false, this.secure = false, this.number = false});
}

/// 服务器连接：填写地址与账号，[login] 实际连接并列出根目录以验证，成功后返回凭据（含填写的各项）。
class ServerLogin extends CloudLoginSpec {
  final List<ServerField> fields;
  final Future<CloudLoginResult> Function(Map<String, String> values) login;
  const ServerLogin({required this.fields, required this.login});
}

// ---------------------------------------------------------------- 网盘

class CloudProviderInfo {
  final String id;
  final CloudLoginSpec login;
  final CloudDrive Function(CloudAccount account) create;

  /// 是否支持把歌单备份到网盘（需要上传）
  final bool supportsBackup;

  /// 网络存储（SMB、NFS、FTP、WebDAV、AList）：在设置 › 网络存储中管理，不出现在网盘列表里
  final bool network;

  /// 媒体服务器（Plex、Emby、Jellyfin）：在设置 › 媒体服务器中管理，歌曲带歌名、歌手、专辑、时长与封面
  final bool media;

  /// 开放平台网盘的开发者应用参数（编译时 `--dart-define` 注入），传给登录方法
  final Map<String, String> config;

  /// [config] 中必须非空的键；缺任何一项时该网盘不可登录
  final List<String> requiredConfig;
  const CloudProviderInfo({
    required this.id,
    required this.login,
    required this.create,
    this.supportsBackup = false,
    this.network = false,
    this.media = false,
    this.config = const {},
    this.requiredConfig = const [],
  });

  /// 本次构建是否带齐了开发者应用参数
  bool get available => requiredConfig.every((k) => (config[k] ?? '').isNotEmpty);
}

/// 一个已登录账号的网盘操作。子类实现 *Raw 方法：令牌失效时抛 [CloudAuthExpired]，
/// 这里负责刷新令牌（同一账号串行）、保存新凭据并重试一次。
abstract class CloudDrive {
  CloudDrive(this.account, [this.config = const {}]);
  final CloudAccount account;

  /// 开发者应用参数（仅开放平台网盘使用）
  final Map<String, String> config;

  String get rootId;

  Future<List<CloudFile>> listRaw(String folderId);
  Future<CloudLink> linkRaw(String fileId);
  Future<String> createFolderRaw(String parentId, String name) => throw const CloudUnsupported();

  /// 上传小文件；[existing] 是同名的已有文件（需要覆盖）。
  Future<void> uploadRaw(String parentId, String name, List<int> bytes, CloudFile? existing) => throw const CloudUnsupported();

  /// 刷新凭据并写回 [account.auth]；无法刷新时抛 [CloudAuthExpired]。
  Future<void> refreshRaw() => throw const CloudAuthExpired();

  /// 凭据即将过期时主动刷新
  bool get needsRefresh {
    final exp = account.auth['expiresAt'];
    return exp is int && exp > 0 && DateTime.now().millisecondsSinceEpoch > exp - 60000;
  }

  /// 保存凭据变化（例如服务端轮换的 Cookie）。
  Future<void> saveAuth() => saveCloudAccount(account);

  static final Map<String, Future<void>> _refreshing = {};

  Future<void> _refresh() {
    return _refreshing[account.id] ??= () async {
      try {
        await refreshRaw();
        await saveCloudAccount(account);
      } on CloudAuthExpired {
        account.expired = true;
        await saveCloudAccount(account);
        rethrow;
      }
    }().whenComplete(() {
      // 不能返回被移除的 Future：whenComplete 会等待自身而永远不完成
      _refreshing.remove(account.id);
    });
  }

  Future<T> run<T>(Future<T> Function() action) async {
    if (account.expired) throw const CloudAuthExpired();
    if (needsRefresh) await _refresh();
    try {
      return await action();
    } on CloudAuthExpired {
      await _refresh();
      return action();
    }
  }

  Future<List<CloudFile>> list(String folderId) => run(() => listRaw(folderId));
  Future<CloudLink> link(String fileId) => run(() => linkRaw(fileId));

  /// 找到或创建子文件夹，返回其 id。
  Future<String> ensureFolder(String parentId, String name) => run(() async {
    for (final f in await listRaw(parentId)) {
      if (f.isDir && f.name == name) return f.id;
    }
    return createFolderRaw(parentId, name);
  });

  /// 上传（覆盖同名文件）。
  Future<void> upload(String parentId, String name, List<int> bytes) => run(() async {
    CloudFile? existing;
    for (final f in await listRaw(parentId)) {
      if (!f.isDir && f.name == name) existing = f;
    }
    await uploadRaw(parentId, name, bytes, existing);
  });

  /// 下载整个文件到内存（用于备份文件、歌词等小文件）。
  Future<List<int>> readSmall(String fileId) async {
    final l = await link(fileId);
    final r = await cloudRequest('GET', l.url, headers: l.headers);
    if (!r.ok) throw CloudException('HTTP ${r.status}');
    return r.body;
  }
}

/// 按字节区间读取的已打开文件（网络共享）。用完必须 [close]。
class CloudStream {
  final int size;
  final Stream<List<int>> Function(int start, int end) read;
  final Future<void> Function() close;
  const CloudStream(this.size, this.read, this.close);
}

/// 没有 HTTP 下载地址、只能按字节读取的网盘（SMB、NFS、FTP）。下载地址是本机中转地址，
/// 中转服务按 Range 调用 [open] 读取，所以播放、下载与读取小文件都与 HTTP 网盘走同一条路径。
mixin CloudStreamDrive on CloudDrive {
  /// 打开文件，取得大小；文件不存在时抛 [CloudException]。
  Future<CloudStream> openRaw(String fileId);

  Future<CloudStream> open(String fileId) => run(() => openRaw(fileId));

  @override
  Future<CloudLink> linkRaw(String fileId) async {
    // 先确认文件存在，避免播放器卡在中转请求上
    await (await openRaw(fileId)).close();
    final name = fileId.split('/').last;
    final url = await CloudRelay.instance.urlFor(account.id, fileId, name.isEmpty ? 'file' : name);
    return CloudLink(url, expires: DateTime.now().add(const Duration(days: 1)));
  }
}

/// 令牌响应里的有效期 → 过期时间戳（毫秒）。
int expiresAtFrom(dynamic expiresIn, {int fallbackSeconds = 3600}) {
  final secs = intOf(expiresIn);
  return DateTime.now().millisecondsSinceEpoch + (secs > 0 ? secs : fallbackSeconds) * 1000;
}

DateTime? parseTime(dynamic v) {
  if (v == null) return null;
  if (v is num) {
    final n = v.toInt();
    if (n <= 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(n > 100000000000 ? n : n * 1000);
  }
  final s = '$v'.trim();
  if (s.isEmpty) return null;
  final n = int.tryParse(s);
  if (n != null) return parseTime(n);
  return DateTime.tryParse(s.contains('T') || !s.contains(' ') ? s : s.replaceFirst(' ', 'T'));
}
