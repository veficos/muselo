import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../models.dart';
import 'share_client.dart';

/// FTP 客户端（RFC 959，以及 RFC 3659 的 MLSD/SIZE/REST、RFC 2428 的 EPSV）：读取、改名移动（RNFR/RNTO）、删除（DELE）与目录增删（MKD/RMD）。
///
/// 被动模式、二进制传输，文件名按 UTF-8 处理；路径相对于登录后的初始目录。
/// 每个 [FtpClient] 只有一条控制连接，命令串行执行；播放流单独建立客户端，读完或取消时直接断开。
class FtpClient implements ShareClient {
  FtpClient._(this._host, this._socket, this._timeout) {
    _lines = StreamIterator(_socket.cast<List<int>>().transform(const Utf8Decoder(allowMalformed: true)).transform(const LineSplitter()));
  }

  final String _host;
  final Socket _socket;
  final Duration _timeout;
  late final StreamIterator<String> _lines;
  Future<void> _queue = Future.value();
  bool _closed = false;
  /// 服务器是否支持 MLSD/MLST（由 FEAT 应答判断）；不支持时退回 LIST 并解析其文本。
  bool? _mlsd;

  /// 连接并登录。用户名为空时以 anonymous 匿名登录；密码错误抛 [CloudAuthExpired]，其他失败抛 [CloudException]。
  static Future<FtpClient> connect({
    required String host,
    int port = 21,
    String username = '',
    String password = '',
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final Socket socket;
    try {
      socket = await Socket.connect(host, port, timeout: timeout);
    } on SocketException catch (e) {
      throw CloudException('FTP: ${e.osError?.message ?? e.message}');
    }
    final c = FtpClient._(host, socket, timeout);
    try {
      final hello = await c._reply();
      if (hello.code != 220) throw CloudException('FTP: ${hello.text}');
      final user = username.isEmpty ? 'anonymous' : username;
      var r = await c._cmd('USER $user');
      if (r.code == 331 || r.code == 332) r = await c._cmd('PASS ${username.isEmpty && password.isEmpty ? 'anonymous@' : password}');
      if (r.code == 530) throw const CloudAuthExpired('FTP: login incorrect');
      if (r.code != 230 && r.code != 202) throw CloudException('FTP: ${r.text}');
      final feat = await c._cmd('FEAT');
      c._mlsd = feat.code == 211 && feat.lines.any((l) => l.trim().toUpperCase().startsWith('MLST'));
      if (feat.code == 211 && feat.lines.any((l) => l.trim().toUpperCase() == 'UTF8')) await c._cmd('OPTS UTF8 ON');
      final t = await c._cmd('TYPE I');
      if (t.code != 200) throw CloudException('FTP: ${t.text}');
      return c;
    } catch (_) {
      await c.close();
      rethrow;
    }
  }

  /// 读取一条应答（可能是 `123-` … `123 ` 形式的多行应答）；超时或连接关闭时抛 [CloudException]。
  Future<_Reply> _reply() async {
    final lines = <String>[];
    String? code;
    while (true) {
      if (!await _lines.moveNext().timeout(_timeout, onTimeout: () => throw const CloudException('FTP: timeout'))) {
        throw const CloudException('FTP: connection closed');
      }
      final line = _lines.current;
      lines.add(line);
      if (code == null) {
        if (line.length < 3 || int.tryParse(line.substring(0, 3)) == null) continue;
        code = line.substring(0, 3);
        if (line.length == 3 || line[3] != '-') break;
      } else if (line.startsWith('$code ') || line == code) {
        break;
      }
    }
    final last = lines.last;
    return _Reply(int.parse(code), last.length > 4 ? last.substring(4) : '', lines);
  }

  /// 让命令序列串行执行；前一个失败不影响后续排队的操作。
  Future<T> _locked<T>(Future<T> Function() action) {
    if (_closed) return Future.error(const CloudException('FTP: closed'));
    final next = _queue.then((_) => action());
    _queue = next.then((_) {}, onError: (Object _) {});
    return next;
  }

  Future<_Reply> _cmd(String command) {
    _socket.write('$command\r\n');
    return _reply();
  }

  /// 打开被动数据连接：优先 EPSV，不支持时退回 PASV。
  Future<Socket> _data() async {
    var r = await _cmd('EPSV');
    int? port;
    if (r.code == 229) {
      final m = RegExp(r'\(([^\d\s])\1\1(\d+)\1\)').firstMatch(r.text);
      if (m != null) port = int.parse(m.group(2)!);
    }
    if (port == null) {
      r = await _cmd('PASV');
      final m = RegExp(r'(\d+),(\d+),(\d+),(\d+),(\d+),(\d+)').firstMatch(r.text);
      if (r.code != 227 || m == null) throw CloudException('FTP: ${r.text}');
      // 不使用应答中的地址（服务器在 NAT 后时常是内网地址），只取端口，连到原主机。
      port = int.parse(m.group(5)!) * 256 + int.parse(m.group(6)!);
    }
    try {
      return await Socket.connect(_host, port, timeout: _timeout);
    } on SocketException catch (e) {
      throw CloudException('FTP: ${e.osError?.message ?? e.message}');
    }
  }

  Future<List<int>> _readAll(Socket data) async {
    final out = BytesBuilder(copy: false);
    await data.forEach(out.add).timeout(const Duration(minutes: 2));
    return out.takeBytes();
  }

  /// 空路径表示当前目录。
  static String _arg(String path) => path.isEmpty ? '.' : path;

  @override
  Future<List<ShareEntry>> list(String path) => _locked(() => _list(path));

  /// [list] 的实际实现；调用方负责串行化。
  Future<List<ShareEntry>> _list(String path) async {
    final mlsd = _mlsd ?? false;
    final data = await _data();
    final r = await _cmd(mlsd ? 'MLSD ${_arg(path)}' : (path.isEmpty ? 'LIST -a' : 'LIST -a $path'));
    if (r.code != 150 && r.code != 125) {
      data.destroy();
      if (r.code == 550) throw CloudException('FTP: ${r.text}');
      throw CloudException('FTP: ${r.text}');
    }
    final bytes = await _readAll(data);
    final done = await _reply();
    if (done.code != 226 && done.code != 250) throw CloudException('FTP: ${done.text}');
    final text = utf8.decode(bytes, allowMalformed: true);
    final out = <ShareEntry>[];
    for (final line in const LineSplitter().convert(text)) {
      final e = mlsd ? parseMlsdLine(line) : parseListLine(line);
      if (e == null || e.name == '.' || e.name == '..') continue;
      out.add(e);
    }
    return out;
  }

  @override
  Future<int> size(String path) => _locked(() async {
    final r = await _cmd('SIZE $path');
    if (r.code == 213) {
      final n = int.tryParse(r.text.trim());
      if (n != null) return n;
    }
    if (_mlsd ?? false) {
      final m = await _cmd('MLST $path');
      if (m.code == 250) {
        for (final l in m.lines.skip(1)) {
          final e = parseMlsdLine(l.trimLeft());
          if (e != null && !e.isDir) return e.size;
        }
      }
    }
    throw CloudException('FTP: ${r.text}');
  });

  /// [path] 是否已存在：支持 MLST 时以其 250 应答为准；否则 SIZE 成功即存在，失败再列出父目录查找同名项（SIZE 查不出目录）。
  Future<bool> _exists(String path) async {
    if (_mlsd ?? false) return (await _cmd('MLST $path')).code == 250;
    if ((await _cmd('SIZE $path')).code == 213) return true;
    final i = path.lastIndexOf('/');
    final name = path.substring(i + 1);
    try {
      return (await _list(i < 0 ? '' : path.substring(0, i))).any((e) => e.name == name);
    } on CloudException {
      return false; // 父目录不存在：随后的命令会报出真正的错误
    }
  }

  // RNTO 在多数服务器上会直接覆盖已有文件，所以先检查目标是否存在。文件与目录走同一组命令。
  @override
  Future<void> rename(String from, String to, {bool dir = false}) => _locked(() async {
    if (await _exists(to)) throw const CloudException('file already exists');
    final r1 = await _cmd('RNFR $from');
    if (r1.code != 350) throw CloudException('FTP: ${r1.text}');
    final r2 = await _cmd('RNTO $to');
    if (r2.code ~/ 100 != 2) throw CloudException('FTP: ${r2.text}');
  });

  @override
  Future<void> delete(String path) => _locked(() async {
    final r = await _cmd('DELE $path');
    if (r.code ~/ 100 != 2) throw CloudException('FTP: ${r.text}');
  });

  @override
  Future<void> mkdir(String path) => _locked(() async {
    if (await _exists(path)) throw const CloudException('folder already exists');
    final r = await _cmd('MKD $path');
    if (r.code ~/ 100 != 2) throw CloudException('FTP: ${r.text}');
  });

  @override
  Future<void> rmdir(String path) => _locked(() async {
    final r = await _cmd('RMD $path');
    if (r.code ~/ 100 != 2) throw CloudException('FTP: ${r.text}');
  });

  /// 读取 [start, end) 区间。FTP 数据连接只能从 REST 偏移顺序读到结束，读够后直接断开整个会话，
  /// 所以每个客户端只能读一次，读完或取消后客户端即被关闭。
  @override
  Stream<List<int>> read(String path, int start, int end) {
    late StreamController<List<int>> controller;
    Socket? data;
    StreamSubscription<List<int>>? sub;
    controller = StreamController<List<int>>(
      onListen: () async {
        try {
          await _locked(() async {
            data = await _data();
            if (start > 0) {
              final rest = await _cmd('REST $start');
              if (rest.code != 350) throw CloudException('FTP: ${rest.text}');
            }
            final r = await _cmd('RETR $path');
            if (r.code != 150 && r.code != 125) throw CloudException('FTP: ${r.text}');
          });
          var remaining = end - start;
          final done = Completer<void>();
          sub = data!.listen(
            (chunk) {
              if (remaining <= 0) return;
              final part = chunk.length > remaining ? chunk.sublist(0, remaining) : chunk;
              remaining -= part.length;
              controller.add(part);
              if (remaining <= 0 && !done.isCompleted) done.complete();
            },
            onError: (Object e) {
              if (!done.isCompleted) done.completeError(CloudException('FTP: $e'));
            },
            onDone: () {
              if (done.isCompleted) return;
              remaining <= 0 ? done.complete() : done.completeError(const CloudException('FTP: unexpected end of file'));
            },
          );
          await done.future;
        } catch (e) {
          if (!controller.isClosed) controller.addError(e);
        }
        await sub?.cancel();
        data?.destroy();
        await close();
        if (!controller.isClosed) await controller.close();
      },
      onPause: () => sub?.pause(),
      onResume: () => sub?.resume(),
      onCancel: () async {
        await sub?.cancel();
        data?.destroy();
        await close();
      },
    );
    return controller.stream;
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    try {
      _socket.write('QUIT\r\n');
      await _socket.flush().timeout(const Duration(seconds: 1));
    } catch (_) {}
    _socket.destroy();
    await _lines.cancel().catchError((Object _) {});
  }
}

/// FTP 应答：状态码、最后一行的文本与全部原始行。
class _Reply {
  final int code;
  final String text;
  final List<String> lines;
  const _Reply(this.code, this.text, this.lines);
}

/// 解析一行 MLSD/MLST 输出（`type=file;size=123;modify=...; name`）；当前 / 上级目录及不支持的类型返回 null。
ShareEntry? parseMlsdLine(String line) {
  final sp = line.indexOf(' ');
  if (sp <= 0) return null;
  final facts = <String, String>{};
  for (final f in line.substring(0, sp).split(';')) {
    final eq = f.indexOf('=');
    if (eq > 0) facts[f.substring(0, eq).toLowerCase()] = f.substring(eq + 1);
  }
  final name = line.substring(sp + 1);
  final type = (facts['type'] ?? '').toLowerCase();
  if (type == 'cdir' || type == 'pdir') return null;
  final isDir = type == 'dir';
  // 符号链接无法得知指向文件还是目录，按文件处理。
  if (!isDir && type != 'file' && !type.startsWith('os.unix=symlink') && !type.startsWith('os.unix=slink')) return null;
  return ShareEntry(name, isDir: isDir, size: int.tryParse(facts['size'] ?? '') ?? 0);
}

/// Unix `ls -l` 风格与 IIS DOS 风格的 LIST 行。
final _unixList = RegExp(r'^([\-dlbcps])[\w\-+@.]{9,10}\s+\d+\s+\S+\s+\S+\s+(\d+)\s+\w{3}\s+\d{1,2}\s+(?:\d{1,2}:\d{2}|\d{4})\s(.+)$');
final _dosList = RegExp(r'^\d{2}-\d{2}-\d{2,4}\s+\d{1,2}:\d{2}(?:[AP]M)?\s+(<DIR>|\d+)\s+(.+)$', caseSensitive: false);

/// 解析一行 LIST 输出（Unix `ls -l` 或 IIS 的 DOS 格式）；只保留普通文件、目录与符号链接（去掉 `-> 目标`）。
ShareEntry? parseListLine(String line) {
  final u = _unixList.firstMatch(line);
  if (u != null) {
    final kind = u.group(1)!;
    var name = u.group(3)!;
    if (kind == 'l') {
      final arrow = name.indexOf(' -> ');
      if (arrow > 0) name = name.substring(0, arrow);
    }
    if (kind != '-' && kind != 'd' && kind != 'l') return null;
    return ShareEntry(name, isDir: kind == 'd', size: int.tryParse(u.group(2)!) ?? 0);
  }
  final d = _dosList.firstMatch(line.trim());
  if (d != null) {
    final dir = d.group(1)!.toUpperCase() == '<DIR>';
    return ShareEntry(d.group(2)!, isDir: dir, size: dir ? 0 : int.tryParse(d.group(1)!) ?? 0);
  }
  return null;
}
