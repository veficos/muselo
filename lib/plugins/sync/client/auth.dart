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

/// 生成 codeAuth 请求头 m（AES 加密后的认证消息）及所用密钥
({String key, String msg}) buildCodeAuthMsg(String authCode, String publicKeyPem, String deviceName) {
  var key = toMD5(authCode).substring(0, 16);
  key = base64.encode(utf8.encode(key));
  final publicKey = publicKeyPem.replaceAll('\n', '').replaceFirst('-----BEGIN PUBLIC KEY-----', '').replaceFirst('-----END PUBLIC KEY-----', '');
  final msg = aesEncrypt('${SyncCode.authMsg}\n$publicKey\n$deviceName\nmuselo_mobile', key);
  return (key: key, msg: msg);
}

/// 解密 codeAuth 响应（base64 的 RSA-OAEP 密文）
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

/// 认证入口：hello 校验服务端版本 → 取服务 id → 有连接码时走连接码认证，否则用已保存的密钥认证
Future<KeyInfo> handleAuth(UrlInfo urlInfo, [String? authCode]) async {
  if (!await _hello(urlInfo)) throw Exception(SyncCode.connectServiceFailed);
  final serverId = await _getServerId(urlInfo);
  if (serverId.isEmpty) throw Exception(SyncCode.getServiceIdFailed);
  return _auth(urlInfo, serverId, authCode);
}
