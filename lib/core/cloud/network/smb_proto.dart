import 'dart:typed_data';

// SMB2/3 线上格式的常量与小工具（MS-SMB2 2.2），供 [SmbClient] 使用。

/// SMB2 头部固定长度（字节）。
const smb2HeaderSize = 64;

// 用到的命令码。
const smb2Negotiate = 0x0000;
const smb2SessionSetup = 0x0001;
const smb2Logoff = 0x0002;
const smb2TreeConnect = 0x0003;
const smb2TreeDisconnect = 0x0004;
const smb2Create = 0x0005;
const smb2Close = 0x0006;
const smb2Read = 0x0008;
const smb2QueryDirectory = 0x000e;
const smb2SetInfo = 0x0011;

// 头部标志。
const smb2FlagAsyncCommand = 0x00000002;
const smb2FlagSigned = 0x00000008;

// 支持的方言。刻意不提供 3.1.1，以免实现预认证完整性与加密协商上下文。
const smbDialect202 = 0x0202;
const smbDialect210 = 0x0210;
const smbDialect300 = 0x0300;
const smbDialect302 = 0x0302;
const smbDialects = [smbDialect202, smbDialect210, smbDialect300, smbDialect302];

// SecurityMode、全局能力、会话标志与共享标志。
const smb2SigningEnabled = 0x0001;
const smb2SigningRequired = 0x0002;
const smb2GlobalCapLargeMtu = 0x00000004;
const smb2SessionFlagIsGuest = 0x0001;
const smb2SessionFlagIsNull = 0x0002;
const smb2SessionFlagEncryptData = 0x0004;
const smb2ShareFlagEncryptData = 0x00000008;

// 需要识别的 NT 状态码。
const statusSuccess = 0x00000000;
const statusPending = 0x00000103;
const statusBufferOverflow = 0x80000005;
const statusNoMoreFiles = 0x80000006;
const statusMoreProcessingRequired = 0xC0000016;
const statusEndOfFile = 0xC0000011;
const statusAccessDenied = 0xC0000022;
const statusObjectNameCollision = 0xC0000035;
const statusLogonFailure = 0xC000006D;

/// 常见 NT 状态码 → 名称，用于错误信息。
const _statusNames = <int, String>{
  0x00000103: 'STATUS_PENDING',
  0x80000005: 'STATUS_BUFFER_OVERFLOW',
  0x80000006: 'STATUS_NO_MORE_FILES',
  0x8000002D: 'STATUS_STOPPED_ON_SYMLINK',
  0xC0000001: 'STATUS_UNSUCCESSFUL',
  0xC0000002: 'STATUS_NOT_IMPLEMENTED',
  0xC0000003: 'STATUS_INVALID_INFO_CLASS',
  0xC0000008: 'STATUS_INVALID_HANDLE',
  0xC000000D: 'STATUS_INVALID_PARAMETER',
  0xC000000F: 'STATUS_NO_SUCH_FILE',
  0xC0000010: 'STATUS_INVALID_DEVICE_REQUEST',
  0xC0000011: 'STATUS_END_OF_FILE',
  0xC0000016: 'STATUS_MORE_PROCESSING_REQUIRED',
  0xC0000022: 'STATUS_ACCESS_DENIED',
  0xC0000033: 'STATUS_OBJECT_NAME_INVALID',
  0xC0000034: 'STATUS_OBJECT_NAME_NOT_FOUND',
  0xC0000035: 'STATUS_OBJECT_NAME_COLLISION',
  0xC000003A: 'STATUS_OBJECT_PATH_NOT_FOUND',
  0xC0000043: 'STATUS_SHARING_VIOLATION',
  0xC0000056: 'STATUS_DELETE_PENDING',
  0xC0000064: 'STATUS_NO_SUCH_USER',
  0xC000006A: 'STATUS_WRONG_PASSWORD',
  0xC000006D: 'STATUS_LOGON_FAILURE',
  0xC000006E: 'STATUS_ACCOUNT_RESTRICTION',
  0xC000006F: 'STATUS_INVALID_LOGON_HOURS',
  0xC0000070: 'STATUS_INVALID_WORKSTATION',
  0xC0000071: 'STATUS_PASSWORD_EXPIRED',
  0xC0000072: 'STATUS_ACCOUNT_DISABLED',
  0xC000009A: 'STATUS_INSUFFICIENT_RESOURCES',
  0xC00000BA: 'STATUS_FILE_IS_A_DIRECTORY',
  0xC00000BB: 'STATUS_NOT_SUPPORTED',
  0xC00000BE: 'STATUS_BAD_NETWORK_PATH',
  0xC00000C3: 'STATUS_INVALID_NETWORK_RESPONSE',
  0xC00000C9: 'STATUS_NETWORK_NAME_DELETED',
  0xC00000CA: 'STATUS_NETWORK_ACCESS_DENIED',
  0xC00000CC: 'STATUS_BAD_NETWORK_NAME',
  0xC00000D0: 'STATUS_REQUEST_NOT_ACCEPTED',
  0xC0000101: 'STATUS_DIRECTORY_NOT_EMPTY',
  0xC0000103: 'STATUS_NOT_A_DIRECTORY',
  0xC0000120: 'STATUS_CANCELLED',
  0xC0000128: 'STATUS_FILE_CLOSED',
  0xC0000193: 'STATUS_ACCOUNT_EXPIRED',
  0xC0000203: 'STATUS_USER_SESSION_DELETED',
  0xC0000224: 'STATUS_PASSWORD_MUST_CHANGE',
  0xC0000225: 'STATUS_NOT_FOUND',
  0xC0000234: 'STATUS_ACCOUNT_LOCKED_OUT',
  0xC000035C: 'STATUS_NETWORK_SESSION_EXPIRED',
};

/// NT 状态码的可读名称；未收录的显示为十六进制。
String ntStatusName(int status) => _statusNames[status] ?? 'NTSTATUS 0x${status.toRadixString(16).padLeft(8, '0').toUpperCase()}';

/// 会话建立阶段表示用户名或密码不对（或账号不可用）的状态码；据此把账号标记为需要重新登录。
bool isLogonFailureStatus(int status) => const {
  0xC000006D, // LOGON_FAILURE
  0xC0000022, // ACCESS_DENIED
  0xC0000064, // NO_SUCH_USER
  0xC000006A, // WRONG_PASSWORD
  0xC000006E, // ACCOUNT_RESTRICTION
  0xC0000071, // PASSWORD_EXPIRED
  0xC0000072, // ACCOUNT_DISABLED
  0xC0000193, // ACCOUNT_EXPIRED
  0xC0000224, // PASSWORD_MUST_CHANGE
  0xC0000234, // ACCOUNT_LOCKED_OUT
}.contains(status);

/// 解析后的 SMB2 响应。[body] 从头部之后开始；协议里的缓冲区偏移相对头部起点，用 [buffer] 读取。
class Smb2Response {
  final Uint8List raw;
  final int command;
  final int status;
  final int flags;
  final int creditResponse;
  final int messageId;
  final int treeId;
  final int sessionId;
  Smb2Response(this.raw, this.command, this.status, this.flags, this.creditResponse, this.messageId, this.treeId, this.sessionId);

  ByteData get body => ByteData.sublistView(raw, smb2HeaderSize);

  bool get isAsync => flags & smb2FlagAsyncCommand != 0;

  /// 按相对头部起点的偏移取一段缓冲区（越界时截断）。
  Uint8List buffer(int offset, int length) {
    final start = offset.clamp(0, raw.length), end = (offset + length).clamp(start, raw.length);
    return Uint8List.sublistView(raw, start, end);
  }

  /// 解析一条 SMB2 消息；不是 SMB2 消息时返回 null。异步响应没有 treeId，记为 0。
  static Smb2Response? parse(Uint8List msg) {
    if (msg.length < smb2HeaderSize || msg[0] != 0xfe || msg[1] != 0x53 || msg[2] != 0x4d || msg[3] != 0x42) return null;
    final b = ByteData.sublistView(msg);
    final flags = b.getUint32(16, Endian.little);
    final async = flags & smb2FlagAsyncCommand != 0;
    return Smb2Response(
      msg,
      b.getUint16(12, Endian.little),
      b.getUint32(8, Endian.little),
      flags,
      b.getUint16(14, Endian.little),
      b.getUint64(24, Endian.little),
      async ? 0 : b.getUint32(36, Endian.little),
      b.getUint64(40, Endian.little),
    );
  }
}

/// 生成 SMB2 同步请求头（签名字段留空，由调用方在签名时填入）。
Uint8List smb2Header({
  required int command,
  required int messageId,
  int creditCharge = 0,
  int creditRequest = 1,
  int flags = 0,
  int treeId = 0,
  int sessionId = 0,
}) {
  final h = Uint8List(smb2HeaderSize);
  final b = ByteData.sublistView(h);
  h.setRange(0, 4, const [0xfe, 0x53, 0x4d, 0x42]);
  b.setUint16(4, smb2HeaderSize, Endian.little);
  b.setUint16(6, creditCharge, Endian.little);
  b.setUint16(12, command, Endian.little);
  b.setUint16(14, creditRequest, Endian.little);
  b.setUint32(16, flags, Endian.little);
  b.setUint64(24, messageId, Endian.little);
  b.setUint32(36, treeId, Endian.little);
  b.setUint64(40, sessionId, Endian.little);
  return h;
}

/// 小端写入器，用于拼接请求体。
class LeWriter {
  final BytesBuilder _b = BytesBuilder();
  int get length => _b.length;
  void u8(int v) => _b.addByte(v & 0xff);
  void u16(int v) => _b.add((ByteData(2)..setUint16(0, v, Endian.little)).buffer.asUint8List());
  void u32(int v) => _b.add((ByteData(4)..setUint32(0, v, Endian.little)).buffer.asUint8List());
  void u64(int v) => _b.add((ByteData(8)..setUint64(0, v, Endian.little)).buffer.asUint8List());
  void bytes(List<int> v) => _b.add(v);
  void zeros(int n) => _b.add(Uint8List(n));
  Uint8List take() => _b.takeBytes();
}

/// QUERY_DIRECTORY 返回的 FileDirectoryInformation（信息类 1）中的一项；[isDir] 取自 FILE_ATTRIBUTE_DIRECTORY。
class SmbDirEntry {
  final String name;
  final int size;
  final int attributes;
  const SmbDirEntry(this.name, this.size, this.attributes);
  bool get isDir => attributes & 0x10 != 0;
}

/// 解析 FileDirectoryInformation 链表（以 NextEntryOffset 串联，为 0 表示最后一项）。
List<SmbDirEntry> parseFileDirectoryInformation(Uint8List buf) {
  final out = <SmbDirEntry>[];
  final b = ByteData.sublistView(buf);
  var p = 0;
  while (p + 64 <= buf.length) {
    final next = b.getUint32(p, Endian.little);
    final size = b.getUint64(p + 40, Endian.little);
    final attrs = b.getUint32(p + 56, Endian.little);
    final nameLen = b.getUint32(p + 60, Endian.little);
    if (p + 64 + nameLen > buf.length) break;
    final units = Uint16List(nameLen ~/ 2);
    for (var i = 0; i < units.length; i++) {
      units[i] = b.getUint16(p + 64 + i * 2, Endian.little);
    }
    out.add(SmbDirEntry(String.fromCharCodes(units), size, attrs));
    if (next == 0) break;
    p += next;
  }
  return out;
}
