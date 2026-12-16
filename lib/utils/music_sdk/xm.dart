import '../legacy_error.dart';
import 'base.dart';

final xm = _XmSource();

// ignore: prefer_const_constructors
Future<Map<String, dynamic>> _fail() => Future.error(LegacyError('fail'));

class _XmComments extends CommentApi {
  @override
  Future<Map<String, dynamic>> getComment(
    Map<String, dynamic> musicInfo, [
    int page = 1,
    int limit = 20,
  ]) => _fail();

  @override
  Future<Map<String, dynamic>> getHotComment(
    Map<String, dynamic> musicInfo, [
    int page = 1,
    int limit = 100,
  ]) => _fail();
}

class _XmSource extends MusicSource {
  @override
  String get id => 'xm';
  @override
  final CommentApi comment = _XmComments();

  @override
  CancelableResult<Map<String, dynamic>> getMusicUrl(
    Map<String, dynamic> songInfo,
    String type,
  ) => CancelableResult(_fail());

  @override
  CancelableResult<Map<String, dynamic>> getLyric(
    Map<String, dynamic> songInfo,
  ) => CancelableResult(_fail());

  @override
  Future<dynamic> getPic(Map<String, dynamic> songInfo) => _fail();

  @override
  String getMusicDetailPageUrl(Map<String, dynamic> songInfo) =>
      // ignore: prefer_const_constructors
      throw LegacyError('undefined is not a function', name: 'TypeError');
}
