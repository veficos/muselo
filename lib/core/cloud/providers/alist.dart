import '../drive.dart';
import '../http.dart';
import '../models.dart';

// AList（以及 API 兼容的 OpenList）：用户名密码登录取令牌，/api/fs/list 列目录，/api/fs/get 取 raw_url 播放，
// /api/fs/put 与 /api/fs/mkdir 上传歌单备份，/api/fs/rename、/api/fs/move、/api/fs/remove 改名、移动和删除。
// 用户名留空时以游客身份访问。文件 id 为 AList 内的绝对路径。
// 令牌过期（code 401）时用保存的用户名密码重新登录。凭据只保存在本机。

// 凭据（account.auth）中的字段名。
const _url = 'url';
const _user = 'username';
const _pass = 'password';
const _token = 'token';

/// 规范化用户填写的服务器地址：缺协议时补 http，只允许 http / https，去掉末尾的 `/`；禁止地址中带账号信息。
Uri parseAlistBase(String input) {
  var s = input.trim();
  if (!s.contains('://')) s = 'http://$s';
  final u = Uri.tryParse(s);
  if (u == null || (u.scheme != 'http' && u.scheme != 'https') || u.host.isEmpty || u.userInfo.isNotEmpty) {
    throw const CloudException('invalid address');
  }
  final path = u.path.replaceAll(RegExp(r'/+$'), '');
  return Uri(scheme: u.scheme, host: u.host, port: u.hasPort ? u.port : null, path: path);
}

/// 解包 AList 响应 `{code, message, data}` 并返回 data；HTTP 或业务 code 为 401 时视为令牌失效。
dynamic alistData(CloudResponse r) {
  final m = r.map;
  final code = intOf(m['code']);
  if (r.status == 401 || code == 401) throw CloudAuthExpired(str(m['message']));
  if (!r.ok || (code != 200 && code != 0)) {
    final msg = str(m['message']);
    throw CloudException('AList: ${msg.isNotEmpty ? msg : 'HTTP ${r.status}'}');
  }
  return m['data'];
}

/// 登录取得令牌。
Future<String> _signIn(Uri base, String user, String pass) async {
  final r = await cloudRequest('POST', '$base/api/auth/login', json: {'username': user, 'password': pass});
  final data = alistData(r);
  final token = data is Map ? str(data['token']) : '';
  if (token.isEmpty) throw const CloudException('AList: no token');
  return token;
}

String _join(String parent, String name) => parent == '/' ? '/$name' : '$parent/$name';

/// AList 网络存储的描述：服务器连接式登录，支持歌单备份。
final alistProvider = CloudProviderInfo(
  id: 'alist',
  network: true,
  supportsBackup: true,
  login: ServerLogin(
    fields: const [
      ServerField(_url, 'network_field_url', hint: 'network_hint_alist', required: true),
      ServerField(_user, 'network_field_username', hint: 'network_hint_alist_user'),
      ServerField(_pass, 'network_field_password', secure: true),
    ],
    login: (v) async {
      final base = parseAlistBase(v[_url] ?? '');
      final user = (v[_user] ?? '').trim(), pass = v[_pass] ?? '';
      var token = '';
      if (user.isNotEmpty) token = await _signIn(base, user, pass);
      final auth = {_url: base.toString(), _user: user, _pass: pass, _token: token};
      // 验证能否列出根目录（服务器未开放游客访问时会在这里失败）。
      final drive = AlistDrive(CloudAccount(id: '', provider: 'alist', name: '', auth: auth));
      await drive.listRaw('/');
      return CloudLoginResult(auth, userId: '${user.isEmpty ? 'guest' : user}@$base', name: '${base.host}${base.hasPort ? ':${base.port}' : ''}${base.path}');
    },
  ),
  create: AlistDrive.new,
);

/// AList 上的网盘操作。令牌直接放在 Authorization 头（不带 Bearer 前缀）。
class AlistDrive extends CloudDrive {
  AlistDrive(super.account);

  Uri get _base => parseAlistBase('${account.auth[_url]}');

  Map<String, String> get _headers {
    final t = str(account.auth[_token]);
    return t.isEmpty ? const {} : {'Authorization': t};
  }

  @override
  String get rootId => '/';

  Future<dynamic> _post(String api, Map<String, dynamic> body) async =>
      alistData(await cloudRequest('POST', '$_base$api', headers: _headers, json: body));

  @override
  // 游客模式没有用户名，无法重新登录，只能让用户重新连接。
  Future<void> refreshRaw() async {
    final user = str(account.auth[_user]);
    if (user.isEmpty) throw const CloudAuthExpired();
    final token = await _signIn(_base, user, str(account.auth[_pass]));
    account.auth = {...account.auth, _token: token};
  }

  @override
  Future<List<CloudFile>> listRaw(String folderId) async {
    final data = await _post('/api/fs/list', {'path': folderId, 'password': '', 'page': 1, 'per_page': 0, 'refresh': false});
    final content = data is Map ? data['content'] : null;
    return [
      if (content is List)
        for (final e in content)
          if (e is Map && str(e['name']).isNotEmpty)
            CloudFile(id: _join(folderId, str(e['name'])), name: str(e['name']), isDir: e['is_dir'] == true, size: intOf(e['size'])),
    ];
  }

  @override
  Future<CloudLink> linkRaw(String fileId) async {
    final data = await _post('/api/fs/get', {'path': fileId, 'password': ''});
    final raw = data is Map ? str(data['raw_url']) : '';
    if (raw.isEmpty) throw const CloudException('AList: no raw_url');
    // raw_url 可能是相对地址，需以服务器地址为基准解析。
    final url = Uri.parse('$_base/').resolve(raw);
    if (url.scheme != 'http' && url.scheme != 'https') throw const CloudException('AList: invalid raw_url');
    return CloudLink(url.toString(), expires: DateTime.now().add(const Duration(minutes: 10)));
  }

  @override
  Future<String> createFolderRaw(String parentId, String name) async {
    final path = _join(parentId, name);
    await _post('/api/fs/mkdir', {'path': path});
    return path;
  }

  @override
  bool get canCreateFolder => true;

  @override
  bool get canRename => true;

  @override
  bool get canDelete => true;

  @override
  bool get canMove => true;

  String _parent(String id) {
    final i = id.lastIndexOf('/');
    return i <= 0 ? '/' : id.substring(0, i);
  }

  String _name(String id) => id.substring(id.lastIndexOf('/') + 1);

  /// 目标文件夹里已有同名项时抛异常。部分存储驱动改名 / 移动时会直接覆盖，所以先列一次目录检查。
  Future<void> _ensureFree(String folderId, String name) async {
    if ((await listRaw(folderId)).any((f) => f.name == name)) throw const CloudException('file already exists');
  }

  @override
  Future<String> renameRaw(String fileId, String newName) async {
    if (newName.isEmpty || newName.contains('/') || newName == '.' || newName == '..') throw const CloudException('invalid name');
    if (newName == _name(fileId)) return fileId;
    final parent = _parent(fileId);
    await _ensureFree(parent, newName);
    await _post('/api/fs/rename', {'path': fileId, 'name': newName});
    return _join(parent, newName);
  }

  @override
  Future<String> moveRaw(String fileId, String folderId) async {
    final parent = _parent(fileId), name = _name(fileId);
    if (folderId == parent) return fileId;
    await _ensureFree(folderId, name);
    await _post('/api/fs/move', {'src_dir': parent, 'dst_dir': folderId, 'names': [name], 'overwrite': false});
    return _join(folderId, name);
  }

  @override
  Future<void> deleteRaw(String fileId) => _post('/api/fs/remove', {'dir': _parent(fileId), 'names': [_name(fileId)]});

  @override
  Future<void> uploadRaw(String parentId, String name, List<int> bytes, CloudFile? existing) async {
    final r = await cloudRequest(
      'PUT',
      '$_base/api/fs/put',
      headers: {..._headers, 'File-Path': Uri.encodeComponent(_join(parentId, name)), 'As-Task': 'false', 'Overwrite': 'true'},
      bytes: bytes,
      contentType: 'application/octet-stream',
      timeout: const Duration(minutes: 2),
    );
    alistData(r);
  }
}
