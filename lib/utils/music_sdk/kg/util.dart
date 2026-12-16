import 'dart:async';
import 'dart:convert';
import 'dart:io' show ZLibCodec;
import 'dart:typed_data';

import '../../crypto_utils.dart' show b64Decode;
import '../../request.dart';
import '../../legacy_string.dart' show legacyJsonEqual;
import '../../../config/legacy_values.dart' show legacyTruthy;
import '../utils.dart' show toMD5;

const _encKey = [
  0x40,
  0x47,
  0x61,
  0x77,
  0x5e,
  0x32,
  0x74,
  0x47,
  0x51,
  0x36,
  0x31,
  0x2d,
  0xce,
  0xd2,
  0x6e,
  0x69,
];

/// 解密 krc 歌词
Future<String> decodeLyric(String str) async {
  if (str.isEmpty) return Completer<String>().future;
  final bufStr = Uint8List.fromList(b64Decode(str).sublist(4));
  for (var i = 0; i < bufStr.length; i++) {
    bufStr[i] = bufStr[i] ^ _encKey[i % 16];
  }
  return utf8.decode(ZLibCodec().decode(bufStr), allowMalformed: true);
}

/// 签名
String signatureParams(
  String params, [
  String platform = 'android',
  String body = '',
]) {
  var keyparam = 'OIlwieks28dk2k092lksi2UIkp';
  if (platform == 'web') keyparam = 'NVPh5oo715z5DIWAeQlhMDsWXXQV4hwt';
  final paramList = params.split('&')..sort();
  return toMD5('$keyparam${paramList.join('')}$body$keyparam');
}

dynamic _errCode(dynamic body) {
  if (body == null) throw const FormatException('Invalid response body');
  if (body is! Map) return null;
  return body['error_code'] ?? body['errcode'] ?? body['err_code'];
}

/// 创建一个适用于KG的Http请求
Future<dynamic> createHttpFetch(
  String url, [
  RequestOptions? options,
  int retryNum = 0,
]) async {
  if (retryNum > 2) throw Exception('try max num');
  options ??= RequestOptions();
  options.cache = 'default';
  HttpResponse result;
  try {
    result = await httpFetch(url, options).promise;
  } catch (err) {
    return createHttpFetch(url, options, retryNum + 1);
  }
  if (result.statusCode != 200 || !legacyJsonEqual(_errCode(result.body), 0))
    return createHttpFetch(url, options, retryNum + 1);
  final body = result.body as Map;
  if (legacyTruthy(body['data'])) return body['data'];
  if (body['info'] is List) return body;
  return body['info'];
}
