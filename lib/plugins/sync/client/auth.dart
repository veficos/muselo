import 'dart:convert';
import 'dart:typed_data';

import '../../../config/legacy_values.dart' show legacyTruthy;
import '../../../utils/legacy_json.dart' show legacyJsonDecode;
import '../../../utils/legacy_string.dart' show legacyString;
import '../../../utils/crypto_utils.dart' show toMD5, b64Decode;
import '../../../utils/native_modules/utils.dart' show getDeviceName;
import '../constants.dart';
import '../data.dart';
import '../log.dart';
import '../message2call.dart' show errorMessage;
import '../utils.dart' show aesDecrypt, aesEncrypt, rsaDecrypt;
import 'utils.dart';

// 同步服务的认证流程（与 PC 端同步服务的协议对应）。

// 校验服务是否为同步服务且协议版本一致；版本不一致时抛出高/低版本错误码，其余失败返回 false。
Future<bool> _hello(UrlInfo urlInfo) async {
  try {
    final r = await request('${urlInfo.httpProtocol}//${urlInfo.hostPath}/hello');
    final text = r.text;
    if (text == SyncCode.helloMsg) return true;
    if (text.startsWith('Hello~::^-^::')) {
      final verRxp = RegExp(r'v(\d+)');
      final result = verRxp.firstMatch(text)?.group(1);
      if (result != null) {
        final servVer = int.parse(result);
        final localVer = int.parse(verRxp.firstMatch(SyncCode.helloMsg)!.group(1)!);
        if (servVer > localVer) {
          throw Exception(SyncCode.highServiceVersion);
        } else if (servVer < localVer) {
          throw Exception(SyncCode.lowServiceVersion);
        }
      }
    }
    return false;
  } catch (err) {
    log.error('[auth] hello', errorMessage(err));
    return false;
  }
}

Future<String> _getServerId(UrlInfo urlInfo) async {
  try {
    final r = await request('${urlInfo.httpProtocol}//${urlInfo.hostPath}/id');
    if (!r.text.startsWith(SyncCode.idPrefix)) return '';
    return r.text.replaceFirst(SyncCode.idPrefix, '');
  } catch (err) {
    log.error('[auth] getServerId', errorMessage(err));
    rethrow;
  }
}

/// 生成连接码认证请求头 `m` 的内容及加密所用密钥。
///
/// 密钥取连接码 md5 的前 16 位再 base64；消息含认证标识、去掉 PEM 头尾的公钥和设备名，以 AES 加密。
({String key, String msg}) buildCodeAuthMsg(String authCode, String publicKeyPem, String deviceName) {
  var key = toMD5(authCode).substring(0, 16);
  key = base64.encode(utf8.encode(key));
  final publicKey = publicKeyPem.replaceAll('\n', '').replaceFirst('-----BEGIN PUBLIC KEY-----', '').replaceFirst('-----END PUBLIC KEY-----', '');
  final msg = aesEncrypt('${SyncCode.authMsg}\n$publicKey\n$deviceName\nmuselo_mobile', key);
  return (key: key, msg: msg);
}

/// 用 [privateKey] 解密连接码认证的响应（base64 编码的 RSA-OAEP 密文）并解析 JSON；失败抛出 authFailed。
dynamic decodeCodeAuthResponse(String text, String privateKey) {
  String msg;
  try {
    msg = rsaDecrypt(Uint8List.fromList(b64Decode(text)), privateKey);
  } catch (err) {
    log.error('[auth] codeAuth decryptMsg error', errorMessage(err));
    throw Exception(SyncCode.authFailed);
  }
  if (msg.isEmpty) throw Exception(SyncCode.authFailed);
  return legacyJsonDecode(msg);
}

// 首次连接：用连接码换取客户端 id 与通信密钥，成功后按服务 id 保存。
Future<KeyInfo> _codeAuth(UrlInfo urlInfo, String serverId, String authCode) async {
  final keys = await generateRsaKey();
  final m = buildCodeAuthMsg(authCode, keys.publicKey, await getDeviceName());
  final r = await request('${urlInfo.httpProtocol}//${urlInfo.hostPath}/ah', headers: {'m': m.msg});
  switch (r.text) {
    case SyncCode.msgBlockedIp:
      throw Exception(SyncCode.msgBlockedIp);
    case SyncCode.authFailed:
      throw Exception(SyncCode.authFailed);
    default:
      if (r.code != 200) throw Exception(SyncCode.authFailed);
  }
  final info = decodeCodeAuthResponse(r.text, keys.privateKey);
  setSyncAuthKey(serverId, info);
  return KeyInfo.fromJson(info);
}

// 用已保存的密钥认证：服务端须以同一密钥加密回 hello 消息。
Future<void> _keyAuth(UrlInfo urlInfo, KeyInfo keyInfo) async {
  final msg = aesEncrypt(SyncCode.authMsg + await getDeviceName(), keyInfo.key);
  final r = await request('${urlInfo.httpProtocol}//${urlInfo.hostPath}/ah', headers: {'i': legacyString(keyInfo.clientId), 'm': msg});
  if (r.code != 200) throw Exception(SyncCode.authFailed);

  String text;
  try {
    text = aesDecrypt(r.text, keyInfo.key);
  } catch (err) {
    log.error('[auth] keyAuth decryptMsg error', errorMessage(err));
    throw Exception(SyncCode.authFailed);
  }
  if (text != SyncCode.helloMsg) throw Exception(SyncCode.authFailed);
}

Future<KeyInfo> _auth(UrlInfo urlInfo, String serverId, [String? authCode]) async {
  if (authCode != null && authCode.isNotEmpty) return _codeAuth(urlInfo, serverId, authCode);
  final keyInfo = await getSyncAuthKey(serverId);
  if (!legacyTruthy(keyInfo)) throw Exception(SyncCode.missingAuthCode);
  final info = KeyInfo.fromJson(keyInfo);
  await _keyAuth(urlInfo, info);
  return info;
}

/// 认证入口：hello 校验服务版本，取服务 id，有连接码时走连接码认证，否则用已保存的密钥认证。
/// 失败时抛出以 SyncCode 错误码为消息的异常。
Future<KeyInfo> handleAuth(UrlInfo urlInfo, [String? authCode]) async {
  if (!await _hello(urlInfo)) throw Exception(SyncCode.connectServiceFailed);
  final serverId = await _getServerId(urlInfo);
  if (serverId.isEmpty) throw Exception(SyncCode.getServiceIdFailed);
  return _auth(urlInfo, serverId, authCode);
}
