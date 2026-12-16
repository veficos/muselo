import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'http.dart';
import 'models.dart';

/// 阿里云 OSS 临时凭据（STS）。115 与 PikPak 上传时由网盘接口下发。
class OssCredential {
  final String endpoint;
  final String accessKeyId;
  final String accessKeySecret;
  final String securityToken;
  const OssCredential({required this.endpoint, required this.accessKeyId, required this.accessKeySecret, this.securityToken = ''});
}

/// 用 OSS V1 签名（HMAC-SHA1）PutObject 上传整个文件。
/// [callback] 与 [callbackVar] 是网盘下发的 base64 回调参数，原样放进 x-oss-callback 头；
/// 带回调时 OSS 会先调用网盘服务器，回调成功才返回 200。
Future<CloudResponse> ossPutObject(
  OssCredential cred,
  String bucket,
  String object,
  List<int> bytes, {
  String callback = '',
  String callbackVar = '',
}) async {
  final endpoint = Uri.parse(cred.endpoint.contains('://') ? cred.endpoint : 'https://${cred.endpoint}');
  final host = endpoint.host.startsWith('$bucket.') ? endpoint.host : '$bucket.${endpoint.host}';
  const contentType = 'application/octet-stream';
  final date = HttpDate.format(DateTime.now().toUtc());
  final ossHeaders = <String, String>{
    if (cred.securityToken.isNotEmpty) 'x-oss-security-token': cred.securityToken,
    if (callback.isNotEmpty) 'x-oss-callback': callback,
    if (callbackVar.isNotEmpty) 'x-oss-callback-var': callbackVar,
  };
  final canonical = (ossHeaders.keys.toList()..sort()).map((k) => '$k:${ossHeaders[k]}\n').join();
  final toSign = 'PUT\n\n$contentType\n$date\n$canonical/$bucket/$object';
  final signature = base64.encode(Hmac(sha1, utf8.encode(cred.accessKeySecret)).convert(utf8.encode(toSign)).bytes);
  final path = object.split('/').map(Uri.encodeComponent).join('/');
  final r = await cloudRequest(
    'PUT',
    '${endpoint.scheme}://$host/$path',
    headers: {
      'Date': date,
      'Authorization': 'OSS ${cred.accessKeyId}:$signature',
      ...ossHeaders,
    },
    bytes: bytes,
    contentType: contentType,
    timeout: const Duration(minutes: 10),
  );
  if (!r.ok) {
    final code = RegExp(r'<Code>(.*?)</Code>').firstMatch(r.text)?.group(1);
    throw CloudException('OSS ${code ?? 'HTTP ${r.status}'}');
  }
  return r;
}
