/// 网盘中的文件或文件夹。[id] 由各网盘自行定义（不透明字符串），只在同一账号内有意义。
class CloudFile {
  final String id;
  final String name;
  final bool isDir;
  final int size;

  /// 媒体服务器（Plex、Emby、Jellyfin）提供的歌曲信息；普通网盘文件为 null（歌名从文件名解析）。
  final CloudTrack? track;
  const CloudFile({required this.id, required this.name, required this.isDir, this.size = 0, this.track});

  /// 小写扩展名（不含点）；没有扩展名或以点开头的文件名返回空串。
  String get ext {
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(dot + 1).toLowerCase() : '';
  }

  /// 去掉扩展名的文件名。
  String get baseName {
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(0, dot) : name;
  }
}

/// 媒体服务器中一首歌的元数据。
class CloudTrack {
  final String title;
  final String artist;
  final String album;

  /// 时长（秒）；未知为 0。
  final int duration;

  /// 封面的文件 id（经本机中转读取，地址中不带令牌）；没有封面为 null。
  final String? coverId;

  /// 歌词的文件 id（[CloudDrive.readSmall] 读出的是 LRC 文本）；没有歌词为 null。
  final String? lyricsId;
  const CloudTrack({required this.title, this.artist = '', this.album = '', this.duration = 0, this.coverId, this.lyricsId});
}

/// 可直接请求的下载地址，以及请求时必须携带的请求头（Referer、User-Agent、Cookie 等）。
class CloudLink {
  final String url;
  final Map<String, String> headers;

  /// 链接失效时间；null 表示未知（播放中转按默认时长缓存）。
  final DateTime? expires;
  const CloudLink(this.url, {this.headers = const {}, this.expires});
}

/// 已登录的账号。[auth] 保存各网盘自己的凭据（令牌、Cookie 等），只保存在本机。
class CloudAccount {
  final String id;
  final String provider;
  String name;

  /// 网盘侧的用户 id，用于重新登录时识别为同一账号。
  String userId;
  Map<String, dynamic> auth;

  /// 登录已失效，需要用户重新登录。
  bool expired;

  CloudAccount({
    required this.id,
    required this.provider,
    required this.name,
    this.userId = '',
    Map<String, dynamic>? auth,
    this.expired = false,
  }) : auth = auth ?? {};

  Map<String, dynamic> toJson() => {
    'id': id,
    'provider': provider,
    'name': name,
    'userId': userId,
    'auth': auth,
    'expired': expired,
  };

  /// 从存储数据还原；缺少 id 或 provider 时返回 null。
  static CloudAccount? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final id = raw['id'], provider = raw['provider'];
    if (id is! String || provider is! String) return null;
    final auth = raw['auth'];
    return CloudAccount(
      id: id,
      provider: provider,
      name: raw['name'] is String ? raw['name'] as String : provider,
      userId: raw['userId'] is String ? raw['userId'] as String : '',
      auth: auth is Map ? Map<String, dynamic>.from(auth) : {},
      expired: raw['expired'] == true,
    );
  }
}

/// 网盘请求失败；[message] 即错误描述。
class CloudException implements Exception {
  final String message;
  const CloudException(this.message);
  @override
  String toString() => message;
}

/// 访问令牌失效；[CloudDrive.run] 捕获后会刷新令牌并重试一次。
class CloudAuthExpired extends CloudException {
  const CloudAuthExpired([super.message = 'auth expired']);
}

/// 该网盘不支持此操作（例如上传）。
class CloudUnsupported extends CloudException {
  const CloudUnsupported([super.message = 'unsupported']);
}

/// 登录得到的结果：凭据与账号信息。
class CloudLoginResult {
  final Map<String, dynamic> auth;
  final String userId;
  final String name;
  const CloudLoginResult(this.auth, {required this.userId, required this.name});
}
