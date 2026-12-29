import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'accounts.dart';
import 'http.dart';
import 'models.dart';
import 'relay.dart';

// 网盘抽象层：各网盘声明的登录方式（[CloudLoginSpec] 的子类）、网盘描述 [CloudProviderInfo]，
// 以及已登录账号的操作基类 [CloudDrive]（统一处理令牌刷新与重试）。

// ---------------------------------------------------------------- 登录方式

/// 网盘的登录方式，登录页按具体子类渲染对应的流程。
sealed class CloudLoginSpec {
  const CloudLoginSpec();
}

/// 开发者应用参数的键。值只来自编译时 `--dart-define`（见各网盘文件），应用内刻意不提供填写入口。
const clientIdField = 'clientId';
const clientSecretField = 'clientSecret';
const redirectUriField = 'redirectUri';

/// OAuth 授权码登录：在应用内网页打开授权页，拦截跳转到回调地址的请求以取得 code。
///
/// [systemBrowser] 为 true 时改用系统浏览器（Android 自定义标签页、iOS SFSafariViewController）打开授权页，
/// 并在本机 127.0.0.1 的随机端口监听回调；此时回调地址由登录页生成，以 [redirectUriField] 写入传给
/// [authorizeUrl] 与 [exchange] 的配置。用于禁止内嵌网页登录的网盘（Google）。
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

/// OAuth PKCE 参数：随机 verifier 及其 S256 challenge（无填充的 base64url）。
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
/// 或拦截官网的登录回调地址取得授权码。
class WebLogin extends CloudLoginSpec {
  final String startUrl;

  /// 按本次登录的随机串生成起始地址（用于把随机串放进 state，回调时校验）；提供时忽略 [startUrl]。
  final String Function(String nonce)? startUrlFor;
  final String? userAgent;

  /// 页面开始加载时注入的脚本，可通过 `window.flutter_inappwebview.callHandler('muselo', data)` 上报数据。
  final String? userScript;

  /// 需要读取 Cookie 的地址。
  final List<String> cookieUrls;

  /// 每次页面加载完成、Cookie 变化或脚本上报后调用；已登录时返回结果，否则返回 null。
  final Future<CloudLoginResult?> Function(WebLoginState state)? check;

  /// 页面跳转前调用；返回非 null 时取消这次跳转，并以返回的 Future 完成登录
  /// （例如跳转到官网登录回调地址时，用其中的授权码换取令牌）。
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

/// 网页登录过程中收集到的数据，交给 [WebLogin.check] 判断是否已登录。
class WebLoginState {
  /// 地址 → 该地址可见的全部 Cookie（含 HttpOnly）。
  final Map<String, Map<String, String>> cookies;

  /// 页面脚本上报的消息。
  final List<dynamic> messages;
  const WebLoginState(this.cookies, this.messages);

  /// 拼出 [url] 对应的 `Cookie` 请求头。
  String cookieHeader(String url) => (cookies[url] ?? const {}).entries.map((e) => '${e.key}=${e.value}').join('; ');
}

/// 扫码登录：显示二维码并轮询扫码状态。
class QrLogin extends CloudLoginSpec {
  final Future<QrSession> Function() start;
  const QrLogin(this.start);
}

/// 扫码登录的轮询状态。
enum QrState { waiting, scanned, expired, done }

/// 一次扫码登录会话。
abstract class QrSession {
  /// 二维码内容。
  String get content;

  /// 在本机直接打开网盘 App 授权的链接；没有时为 null。
  String? get appLink => null;
  /// 查询一次状态；状态为 done 时同时返回登录结果。
  Future<(QrState, CloudLoginResult?)> poll();
}

/// 服务器连接表单中的一项（网络存储：SMB、NFS、FTP、WebDAV、AList）。[key] 为写入凭据的字段名。
class ServerField {
  final String key;

  /// 标签的 i18n 键。
  final String label;

  /// 占位提示的 i18n 键。
  final String hint;
  final bool required;
  /// [secure] 为密码类输入；[number] 为数字输入（如端口）。
  final bool secure;
  final bool number;
  const ServerField(this.key, this.label, {this.hint = '', this.required = false, this.secure = false, this.number = false});
}

/// 服务器连接登录：填写地址与账号后由 [login] 实际连接并列出根目录以验证，成功后返回凭据（含填写的各项）。
class ServerLogin extends CloudLoginSpec {
  final List<ServerField> fields;
  final Future<CloudLoginResult> Function(Map<String, String> values) login;
  const ServerLogin({required this.fields, required this.login});
}

// ---------------------------------------------------------------- 网盘描述

/// 一种网盘（或网络存储、媒体服务器）的描述：登录方式、实例工厂与能力。
class CloudProviderInfo {
  final String id;
  final CloudLoginSpec login;
  final CloudDrive Function(CloudAccount account) create;

  /// 是否支持把歌单备份到网盘（需要上传能力）。
  final bool supportsBackup;

  /// 网络存储（SMB、NFS、FTP、WebDAV、AList）：在「设置 › 网络存储」中管理，不出现在网盘列表里。
  final bool network;

  /// 媒体服务器（Plex、Emby、Jellyfin）：在「设置 › 媒体服务器」中管理，歌曲自带歌名、歌手、专辑、时长与封面。
  final bool media;

  /// 开放平台网盘的开发者应用参数（编译时 `--dart-define` 注入），会传给登录方法。
  final Map<String, String> config;

  /// [config] 中必须非空的键；缺任何一项时该网盘不可登录。
  final List<String> requiredConfig;

  /// 文件 id 是否属于该账号（文件 id 里带有账号信息的网盘才提供）。同一网盘登录了多个账号时，
  /// 用它为来自其他设备的歌曲找到所属账号。
  final bool Function(CloudAccount account, String fileId)? ownsFile;
  const CloudProviderInfo({
    required this.id,
    required this.login,
    required this.create,
    this.supportsBackup = false,
    this.network = false,
    this.media = false,
    this.config = const {},
    this.requiredConfig = const [],
    this.ownsFile,
  });

  /// 本次构建是否带齐了开发者应用参数。
  bool get available => requiredConfig.every((k) => (config[k] ?? '').isNotEmpty);
}

/// 一个已登录账号的网盘操作基类。
///
/// 子类实现各 `*Raw` 方法，令牌失效时抛 [CloudAuthExpired]；公开方法通过 [run] 调用它们，
/// 负责提前或失效后刷新令牌（同一账号的刷新串行进行）、保存新凭据并重试一次。刷新失败时账号被标记为过期。
abstract class CloudDrive {
  CloudDrive(this.account, [this.config = const {}]);
  final CloudAccount account;

  /// 开发者应用参数（仅开放平台网盘使用）。
  final Map<String, String> config;

  /// 根目录的文件夹 id。
  String get rootId;

  Future<List<CloudFile>> listRaw(String folderId);
  Future<CloudLink> linkRaw(String fileId);
  Future<String> createFolderRaw(String parentId, String name) => throw const CloudUnsupported();

  /// 上传小文件；[existing] 是需要覆盖的同名已有文件。默认不支持。
  Future<void> uploadRaw(String parentId, String name, List<int> bytes, CloudFile? existing) => throw const CloudUnsupported();

  // ---- 文件管理（歌曲菜单里的「重命名文件」「移动到网盘文件夹」「从网盘删除」）。
  // 默认都不支持；支持的网盘覆写对应的 *Raw，并把能力开关改为 true，界面据此决定是否显示菜单项。

  /// 是否支持 [renameRaw]。
  bool get canRename => false;

  /// 是否支持 [deleteRaw]。
  bool get canDelete => false;

  /// 是否支持 [moveRaw]。
  bool get canMove => false;

  /// 把文件改名为 [newName]（完整文件名，含扩展名），返回改名后的文件 id。
  /// 按路径标识文件的网盘（WebDAV、网络共享等）改名后 id 会变，其余网盘通常返回原 id。
  /// 目标文件夹里已有同名文件时应抛 [CloudException]，不要覆盖。
  Future<String> renameRaw(String fileId, String newName) => throw const CloudUnsupported();

  /// 删除文件；网盘有回收站时放进回收站。
  Future<void> deleteRaw(String fileId) => throw const CloudUnsupported();

  /// 把文件移到文件夹 [folderId]（文件名不变），返回移动后的文件 id。已在该文件夹中时直接返回原 id。
  Future<String> moveRaw(String fileId, String folderId) => throw const CloudUnsupported();

  /// 是否支持 [createFolderRaw]（文件浏览页的「新建文件夹」）。
  bool get canCreateFolder => false;

  // ---- 文件夹管理（文件浏览页的文件夹菜单）。默认与文件共用同一套接口；
  // 文件夹需要不同接口或递归处理的网盘覆写对应的 *FolderRaw。

  /// 是否支持 [renameFolderRaw]。
  bool get canRenameFolder => canRename;

  /// 是否支持 [deleteFolderRaw]。
  bool get canDeleteFolder => canDelete;

  /// 是否支持 [moveFolderRaw]。
  bool get canMoveFolder => canMove;

  /// 把文件夹改名为 [newName]，返回改名后的文件夹 id；约定同 [renameRaw]。
  Future<String> renameFolderRaw(String folderId, String newName) => renameRaw(folderId, newName);

  /// 删除文件夹及其中全部内容；网盘有回收站时放进回收站。
  Future<void> deleteFolderRaw(String folderId) => deleteRaw(folderId);

  /// 把文件夹移到 [parentId] 下，返回移动后的文件夹 id；约定同 [moveRaw]。
  Future<String> moveFolderRaw(String folderId, String parentId) => moveRaw(folderId, parentId);

  /// 刷新凭据并写回 account.auth；无法刷新时抛 [CloudAuthExpired]（默认实现即如此）。
  Future<void> refreshRaw() => throw const CloudAuthExpired();

  /// 凭据是否即将过期（auth.expiresAt 前 60 秒内），是则在请求前主动刷新。
  bool get needsRefresh {
    final exp = account.auth['expiresAt'];
    return exp is int && exp > 0 && DateTime.now().millisecondsSinceEpoch > exp - 60000;
  }

  /// 保存凭据变化（例如服务端轮换的 Cookie）。
  Future<void> saveAuth() => saveCloudAccount(account);

  /// 账号 id → 正在进行的刷新；同一账号的并发请求共用同一次刷新。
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
      // 这里不能返回被移除的 Future：whenComplete 会等待它，而它又在等 whenComplete，永远不会完成。
      _refreshing.remove(account.id);
    });
  }

  /// 执行网盘操作：账号已过期直接抛 [CloudAuthExpired]；需要时先刷新；操作报令牌失效则刷新后重试一次。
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

  /// 找到或创建名为 [name] 的子文件夹，返回其 id。
  Future<String> ensureFolder(String parentId, String name) => run(() async {
    for (final f in await listRaw(parentId)) {
      if (f.isDir && f.name == name) return f.id;
    }
    return createFolderRaw(parentId, name);
  });

  /// 上传文件，覆盖同名文件。
  Future<void> upload(String parentId, String name, List<int> bytes) => run(() async {
    CloudFile? existing;
    for (final f in await listRaw(parentId)) {
      if (!f.isDir && f.name == name) existing = f;
    }
    await uploadRaw(parentId, name, bytes, existing);
  });

  /// 重命名文件，见 [renameRaw]。
  Future<String> rename(String fileId, String newName) => run(() => renameRaw(fileId, newName));

  /// 删除文件，见 [deleteRaw]。
  Future<void> delete(String fileId) => run(() => deleteRaw(fileId));

  /// 移动文件，见 [moveRaw]。
  Future<String> move(String fileId, String folderId) => run(() => moveRaw(fileId, folderId));

  /// 新建子文件夹 [name]，返回其 id。调用方应先确认没有同名项（部分网盘把已存在视为成功）。
  Future<String> createFolder(String parentId, String name) => run(() => createFolderRaw(parentId, name));

  /// 重命名文件夹，见 [renameFolderRaw]。
  Future<String> renameFolder(String folderId, String newName) => run(() => renameFolderRaw(folderId, newName));

  /// 删除文件夹，见 [deleteFolderRaw]。
  Future<void> deleteFolder(String folderId) => run(() => deleteFolderRaw(folderId));

  /// 移动文件夹，见 [moveFolderRaw]。
  Future<String> moveFolder(String folderId, String parentId) => run(() => moveFolderRaw(folderId, parentId));

  /// 把整个文件下载到内存（用于备份文件、歌词等小文件）。
  Future<List<int>> readSmall(String fileId) async {
    final l = await link(fileId);
    final r = await cloudRequest('GET', l.url, headers: l.headers);
    if (!r.ok) throw CloudException('HTTP ${r.status}');
    return r.body;
  }
}

/// 可按字节区间读取的已打开文件（网络共享）。[read] 的区间为 [start, end)；用完必须调用 [close]。
class CloudStream {
  final int size;
  final Stream<List<int>> Function(int start, int end) read;
  final Future<void> Function() close;
  const CloudStream(this.size, this.read, this.close);
}

/// 没有 HTTP 下载地址、只能按字节读取的网盘（SMB、NFS、FTP）。
///
/// 下载地址是本机中转服务（[CloudRelay]）的地址，中转服务收到 Range 请求时调用 [open] 读取，
/// 因此播放、下载与读取小文件都与 HTTP 网盘走同一条路径。
mixin CloudStreamDrive on CloudDrive {
  /// 打开文件并取得大小；文件不存在时抛 [CloudException]。
  Future<CloudStream> openRaw(String fileId);

  Future<CloudStream> open(String fileId) => run(() => openRaw(fileId));

  @override
  Future<CloudLink> linkRaw(String fileId) async {
    // 先确认文件存在，避免播放器卡在中转请求上。
    await (await openRaw(fileId)).close();
    final name = fileId.split('/').last;
    final url = await CloudRelay.instance.urlFor(account.id, fileId, name.isEmpty ? 'file' : name);
    return CloudLink(url, expires: DateTime.now().add(const Duration(days: 1)));
  }
}

/// 把令牌响应里的有效期（秒）换算成过期时间戳（毫秒）；无效时按 [fallbackSeconds] 计算。
int expiresAtFrom(dynamic expiresIn, {int fallbackSeconds = 3600}) {
  final secs = intOf(expiresIn);
  return DateTime.now().millisecondsSinceEpoch + (secs > 0 ? secs : fallbackSeconds) * 1000;
}

/// 宽松解析各网盘返回的时间：数字按秒或毫秒（大于 1e11 视为毫秒），数字字符串同理，
/// 其余按 ISO 8601 解析（允许用空格代替 `T`）。无法解析或非正数返回 null。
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
