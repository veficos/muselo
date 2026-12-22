import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart' show md5;
import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart' show EndFileError, Media, Player, PlayerConfiguration, LogLevel;

import '../event/app_event.dart';
import '../store/player/state.dart' show playerState;
import '../utils/fs.dart' show temporaryDirectoryPath;
import 'player/player.dart' as music;

/// 语音评论的播放状态。[url] 为当前（或刚失败的）语音地址；idle 时为 null。
@immutable
class CommentVoiceStatus {
  final String? url;
  final bool loading;
  final bool playing;
  final bool failed;
  final Duration position;
  final Duration? duration;
  const CommentVoiceStatus({
    this.url,
    this.loading = false,
    this.playing = false,
    this.failed = false,
    this.position = Duration.zero,
    this.duration,
  });

  static const idle = CommentVoiceStatus();

  bool isActive(String url) => this.url == url && (loading || playing);

  CommentVoiceStatus copyWith({bool? loading, bool? playing, Duration? position, Duration? duration}) => CommentVoiceStatus(
        url: url,
        loading: loading ?? this.loading,
        playing: playing ?? this.playing,
        failed: failed,
        position: position ?? this.position,
        duration: duration ?? this.duration,
      );
}

/// 播放评论里的语音：一个独立的 mpv 播放器，同一时间只播一条。
///
/// 与正在播放的歌曲协调（像系统里的语音消息）：开始播语音时暂停歌曲，语音播完或被停下后恢复；
/// 播语音期间用户自己恢复了歌曲播放，则停下语音、不再自动恢复。不接入系统媒体控制。
class CommentVoicePlayer {
  CommentVoicePlayer._();
  static final CommentVoicePlayer instance = CommentVoicePlayer._();

  final ValueNotifier<CommentVoiceStatus> status = ValueNotifier(CommentVoiceStatus.idle);

  Player? _player;
  final List<StreamSubscription<dynamic>> _subs = [];

  /// 开始播语音时歌曲正在播放：语音结束后恢复。
  bool _resumeMusic = false;

  /// 每次开始播放加一；旧的 open 结果、事件发现代数变了就作废。
  int _generation = 0;

  bool _listeningMusic = false;

  void _setStatus(CommentVoiceStatus s) => status.value = s;

  /// 点按语音条：正在播这一条则停下，否则从头播放它。
  Future<void> toggle(String url) {
    if (status.value.isActive(url)) return stop();
    return play(url);
  }

  Future<void> play(String url) async {
    final generation = ++_generation;
    // 换一条语音：先停下上一条，但不恢复歌曲（马上又要播语音）。
    await _stopPlayer();
    if (generation != _generation) return;
    if (playerState.isPlay) {
      _resumeMusic = true;
      await music.pause();
    }
    _listenMusic();
    _setStatus(CommentVoiceStatus(url: url, loading: true));
    try {
      // 先用 Dart 的 HttpClient 把语音下载到临时目录再交给 mpv 播本地文件：手机上的 mpv 自己做 TLS 校验、
      // 也不走系统代理，直接打开网易云的 https 语音地址会失败（歌曲播放同样经 Dart 的本机中转取流）。
      final file = await fetchCommentVoice(url);
      if (generation != _generation) return;
      final player = await _ensurePlayer();
      if (generation != _generation) return;
      await player.open(Media(file.path), play: true);
    } catch (e) {
      // ignore: avoid_print
      print('comment voice open failed: $e');
      if (generation == _generation) _fail(url);
    }
  }

  /// 停下语音；歌曲是因为语音才暂停的就恢复播放。
  Future<void> stop() async {
    _generation++;
    await _stopPlayer();
    _setStatus(CommentVoiceStatus.idle);
    _finish(resume: true);
  }

  void _fail(String url) {
    _generation++;
    unawaited(_stopPlayer());
    _setStatus(CommentVoiceStatus(url: url, failed: true));
    _finish(resume: true);
  }

  void _finish({required bool resume}) {
    _unlistenMusic();
    final shouldResume = resume && _resumeMusic;
    _resumeMusic = false;
    if (shouldResume && !playerState.isPlay) music.play();
  }

  Future<Player> _ensurePlayer() async {
    final existing = _player;
    if (existing != null) return existing;
    final player = Player(
      configuration: const PlayerConfiguration(autoPlay: false, resumePlayback: false, logLevel: LogLevel.warn),
    );
    await player.setNetworkTimeout(const Duration(seconds: 15));
    _subs
      ..add(player.stream.playing.listen((playing) {
        final s = status.value;
        if (s.url == null || s.failed) return;
        _setStatus(s.copyWith(playing: playing, loading: playing ? false : s.loading));
      }))
      ..add(player.stream.position.listen((position) {
        final s = status.value;
        if (s.url == null || s.failed) return;
        _setStatus(s.copyWith(position: position));
      }))
      ..add(player.stream.duration.listen((duration) {
        final s = status.value;
        if (s.url == null || s.failed || duration <= Duration.zero) return;
        _setStatus(s.copyWith(duration: duration));
      }))
      ..add(player.stream.completed.listen((done) {
        if (done && status.value.url != null && !status.value.failed) unawaited(stop());
      }))
      ..add(player.stream.error.listen((error) {
        // ignore: avoid_print
        print('comment voice error: $error');
        // 解码器等的告警日志行不影响播放，只有文件打开/播放失败（EndFileError）才算失败
        if (error is! EndFileError) return;
        final url = status.value.url;
        if (url != null && !status.value.failed) _fail(url);
      }));
    _player = player;
    return player;
  }

  Future<void> _stopPlayer() async {
    final player = _player;
    if (player == null) return;
    try {
      await player.stop();
    } catch (_) {}
  }

  /// 播语音期间用户恢复了歌曲：停下语音，不再自动恢复。
  void _onMusicPlay() {
    final s = status.value;
    if (s.url == null || s.failed) return;
    _resumeMusic = false;
    _generation++;
    unawaited(_stopPlayer());
    _setStatus(CommentVoiceStatus.idle);
    _unlistenMusic();
  }

  void _listenMusic() {
    if (_listeningMusic) return;
    _listeningMusic = true;
    appEvent.on('play', _onMusicPlay);
  }

  void _unlistenMusic() {
    if (!_listeningMusic) return;
    _listeningMusic = false;
    appEvent.off('play', _onMusicPlay);
  }
}

/// 语音下载上限：评论语音一般几百 KB，超过即视为异常地址。
const _maxVoiceBytes = 20 * 1024 * 1024;

/// 把语音地址下载到临时目录 `comment_voice/`（同一地址按 md5 复用），返回本地文件。
@visibleForTesting
Future<File> fetchCommentVoice(String url, {Directory? dir}) async {
  final folder = dir ?? Directory('$temporaryDirectoryPath${Platform.pathSeparator}comment_voice');
  final name = md5.convert(url.codeUnits).toString();
  final ext = RegExp(r'\.(m4a|mp3|aac|ogg|opus|wav|amr)$', caseSensitive: false).firstMatch(Uri.parse(url).path)?.group(0) ?? '.m4a';
  final file = File('${folder.path}${Platform.pathSeparator}$name$ext');
  if (await file.exists() && await file.length() > 0) return file;
  await folder.create(recursive: true);
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  final part = File('${file.path}.part');
  try {
    final req = await client.getUrl(Uri.parse(url)).timeout(const Duration(seconds: 15));
    req.headers.set(HttpHeaders.userAgentHeader,
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36');
    final resp = await req.close().timeout(const Duration(seconds: 15));
    if (resp.statusCode != 200) {
      await resp.drain<void>();
      throw HttpException('comment voice http ${resp.statusCode}');
    }
    final sink = part.openWrite();
    var total = 0;
    try {
      await for (final chunk in resp.timeout(const Duration(seconds: 20))) {
        total += chunk.length;
        if (total > _maxVoiceBytes) throw const HttpException('comment voice too large');
        sink.add(chunk);
      }
    } finally {
      await sink.close();
    }
    if (total == 0) throw const HttpException('comment voice empty');
    final done = await part.rename(file.path);
    unawaited(_pruneVoiceCache(folder, keep: done.path));
    return done;
  } catch (_) {
    try {
      if (await part.exists()) await part.delete();
    } catch (_) {}
    rethrow;
  } finally {
    client.close(force: true);
  }
}

/// 语音地址一般两小时后失效，缓存只留一天，免得临时目录越积越多。
Future<void> _pruneVoiceCache(Directory folder, {required String keep}) async {
  try {
    final cutoff = DateTime.now().subtract(const Duration(days: 1));
    await for (final entity in folder.list()) {
      if (entity is! File || entity.path == keep) continue;
      if ((await entity.lastModified()).isBefore(cutoff)) await entity.delete();
    }
  } catch (_) {}
}
