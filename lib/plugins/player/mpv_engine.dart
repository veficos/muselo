import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:audio_session/audio_session.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:mpv_audio_kit/mpv_audio_kit.dart' hide Track;

import 'audio_cache_proxy.dart';
import 'track_player.dart' show TPState, Track, defaultUrl, playLog;

/// Android 与 iOS 共用的播放引擎，基于 mpv_audio_kit（libmpv + FFmpeg）。
///
/// * 队列只在 Dart 侧维护，mpv 每次只 open 一首，不使用 mpv 自带的播放列表。对外语义沿用原 RN TrackPlayer：
///   曲目切换载荷为 `{track, nextTrack, position}`，状态映射为 [TPState]，错误载荷为 `{code, message}`。
/// * 网络歌曲交给 mpv 边下边播，FFmpeg 支持的格式（FLAC、OGG/Opus、APE 等）都能播。开启播放缓存时经
///   [AudioCacheProxy] 转发，读完后落盘；否则直连。
/// * 一首自然播完后前进到队列下一项（通常是静音占位轨）并继续播放，由上层据此切下一首。
/// * 系统媒体控制由 audio_service 负责，因此不开启 mpv 自己的媒体会话（[Player.setMediaSession]）。
class MpvPlaybackEngine {
  MpvPlaybackEngine({
    required this.queue,
    required this.handleAudioFocus,
    required this.defaultUserAgent,
    required this.cacheFile,
    required this.useCache,
    required this.onCached,
    required this.onState,
    required this.onTransition,
    required this.onError,
  });

  /// 与 TrackPlayerImpl 共享的同一个队列对象，getDuration 和通知栏都从这里读曲目信息。
  final List<Track> queue;
  final bool handleAudioFocus;
  final String defaultUserAgent;
  final File Function(String url) cacheFile;
  final bool Function() useCache;
  final void Function() onCached;
  final void Function(TPState state) onState;
  final void Function(Map<String, dynamic> change) onTransition;
  final void Function(Map<String, dynamic> error) onError;

  late final Player player;
  final AudioCacheProxy _proxy = AudioCacheProxy();
  AudioCacheSession? _session;

  /// 经缓存代理连不上、但 mpv 直连能播的主机（例如证书链不完整的解析服务）。本次运行内这些主机一律直连。
  final Set<String> _directHosts = {};

  /// [_directHosts] 中需要关闭证书校验才能播的主机。
  final Set<String> _insecureHosts = {};

  /// 代理取流失败、即将改为直连重试的标记；置位期间的装载错误不上报。
  bool _retryDirect = false;
  final List<StreamSubscription<dynamic>> _subs = [];

  int? current;

  /// 当前装载的曲目；用 identical 判断是否真的换了曲目。
  Track? _currentTrack;

  /// 当前曲目是否为本地文件（含缓存命中），此时缓冲进度直接视为时长。
  bool _localSource = true;

  /// 当前曲目的数据是否已全部在本机（本地文件、命中缓存或边下边播已下完）；直连播放时为 false。
  bool get sourceLoaded => _localSource || (_session?.complete ?? false);

  /// 装载代数，每次 [skip] 加一。异步回来的装载结果或结束事件发现代数已变就丢弃。
  int _generation = 0;

  /// 最近一次装载完成（文件已打开）的代数。
  int _loadedGeneration = -1;
  Completer<bool>? _loadWaiter;
  bool _sawOpening = false;

  /// 已处理过播完的代数。completed 与 end-file 可能先后各来一次，用它去重。
  int _endedGeneration = -1;
  bool _stopped = false;
  bool _disposed = false;
  TPState _lastState = TPState.none;
  String? _lastErrorKey;
  double _linearVolume = 1;

  /// 创建 mpv 播放器并订阅其事件流；必须在其他方法之前调用一次。
  Future<void> init() async {
    player = Player(
      configuration: const PlayerConfiguration(
        autoPlay: false,
        // 不用 mpv 的续播记录，播放进度由上层通过 restorePlayInfo 恢复。
        resumePlayback: false,
        logLevel: LogLevel.warn,
      ),
    );
    await player.setNetworkTimeout(const Duration(seconds: 15));
    // 无损文件动辄几十 MB，限制前向/回看缓冲的内存占用。
    await player.setDemuxer(const DemuxerSettings(
      maxBytes: 64 * 1024 * 1024,
      maxBackBytes: 16 * 1024 * 1024,
    ));
    _subs.add(player.stream.playbackState.listen((_) => _publishState()));
    _subs.add(player.stream.pausedForCache.listen((_) => _publishState()));
    _subs.add(player.stream.buffering.listen(_handleBuffering));
    _subs.add(player.stream.endFile.listen(_handleEndFile));
    // mpv_audio_kit 开启了 keep-open：播到结尾时停在末尾并置 completed=true，不一定会发 end-file，两路都要监听。
    _subs.add(player.stream.completed.listen((done) {
      if (done) _handleEnded(player.state.playback.position, player.state.playback.duration);
    }));
    _subs.add(player.stream.error.listen(_handleError));
  }

  // ---------------------------------------------------------------- 状态

  /// 把 mpv 的状态映射为 [TPState]。新曲目装载完成前按是否要求播放报告 buffering 或 connecting。
  TPState get state {
    if (_stopped) return TPState.stopped;
    final playback = player.state.playback;
    if (_loadedGeneration != _generation && current != null && _loadWaiter != null) {
      return playback.playWhenReady ? TPState.buffering : TPState.connecting;
    }
    if (player.state.network.pausedForCache) return TPState.buffering;
    return switch (player.state.playbackState) {
      MpvPlaybackState.idle => TPState.none,
      MpvPlaybackState.loading => playback.playWhenReady ? TPState.buffering : TPState.connecting,
      MpvPlaybackState.buffering => TPState.buffering,
      MpvPlaybackState.playing => TPState.playing,
      MpvPlaybackState.paused => TPState.ready,
      MpvPlaybackState.completed => TPState.stopped,
    };
  }

  void _publishState() {
    if (_disposed) return;
    final s = state;
    if (s == _lastState) return;
    _lastState = s;
    onState(s);
  }

  Duration get position => player.state.playback.position;
  Duration? get duration {
    final d = player.state.playback.duration;
    return d > Duration.zero ? d : null;
  }

  /// 已缓冲到的位置；本地文件直接返回时长，网络流不超过时长。
  Duration get bufferedPosition {
    final d = duration ?? Duration.zero;
    if (_localSource) return d;
    final b = player.state.network.buffer;
    return b > d && d > Duration.zero ? d : b;
  }

  double get speed => player.state.settings.rate;

  /// 当前播放状态快照；state 使用与原生 TrackPlayer 一致的整数编码，时间单位为毫秒。
  Map<String, dynamic> snapshot() => {
        'current': current,
        'state': switch (state) {
          TPState.stopped => 1, TPState.ready || TPState.paused => 2, TPState.playing => 3,
          TPState.buffering => 6, TPState.connecting => 8, TPState.none => 0,
        },
        'position': position.inMilliseconds,
        'buffered': bufferedPosition.inMilliseconds,
        'duration': duration?.inMilliseconds ?? 0,
      };

  // ---------------------------------------------------------------- 事件

  // 先看到 opening=true 再看到 false，才算这一首装载完成。
  void _handleBuffering(bool opening) {
    final waiter = _loadWaiter;
    if (waiter == null || waiter.isCompleted) return;
    if (opening) {
      _sawOpening = true;
    } else if (_sawOpening) {
      _loadedGeneration = _generation;
      waiter.complete(true);
    }
  }

  void _handleError(PlayerError error) {
    if (error is! EndFileError) {
      // 解码器报错（例如 FLAC 文件尾的垃圾数据）不影响播放，只记录取流失败与致命错误。
      if (error is LogError && (error.prefix == 'stream' || error.level == LogLevel.fatal)) playLog('mpv ${error.message}');
      return;
    }
    final waiter = _loadWaiter;
    final session = _session;
    // 经缓存代理装载失败时先不报错，交给 skip 改用 mpv 直连同一地址重试一次。
    if (waiter != null && !waiter.isCompleted && session != null &&
        (session.upstreamError != null || session.lastHttpStatus != null)) {
      _retryDirect = true;
      waiter.complete(false);
      return;
    }
    if (waiter != null && !waiter.isCompleted) waiter.complete(false);
    final status = _session?.lastHttpStatus;
    _reportError(status != null ? 'http_$status' : 'mpv_${error.code}', error.message);
  }

  void _handleEndFile(MpvFileEndedEvent event) {
    if (_disposed || event.reason != MpvEndFileReason.eof) return;
    _handleEnded(event.position, event.duration);
  }

  void _handleEnded(Duration? pos, Duration? dur) {
    if (_disposed || _loadedGeneration != _generation) return;
    if (_endedGeneration == _generation) return;
    final generation = _endedGeneration = _generation;
    playLog('播完 pos=${pos?.inSeconds} dur=${dur?.inSeconds}');
    // 网络中断也会以 eof 结束。距结尾超过 5 秒就按播放出错上报，让上层刷新链接重试，而不是当作播完。
    if (!_localSource && pos != null && dur != null && dur > Duration.zero &&
        dur - pos > const Duration(seconds: 5)) {
      final status = _session?.lastHttpStatus;
      _reportError(status != null ? 'http_$status' : 'network', 'stream ended early at ${pos.inSeconds}s/${dur.inSeconds}s');
      return;
    }
    unawaited(_handleCompleted(generation, dur ?? pos));
  }

  // 同一曲目的同一错误只上报一次。
  void _reportError(String code, String message) {
    if (_disposed) return;
    final key = '$current|$code|$message';
    if (key == _lastErrorKey) return;
    _lastErrorKey = key;
    playLog('播放错误 $code $message');
    onError({'code': code, 'message': message});
  }

  // ---------------------------------------------------------------- 队列

  void add(List<Track> tracks) => queue.addAll(tracks);

  /// 删除队列中的指定位置；当前曲目不会被删，删除后 [current] 仍指向同一首。
  void remove(List<int> indexes) {
    final sorted = [...indexes]..sort((a, b) => b.compareTo(a));
    for (final i in sorted) {
      if (i < 0 || i >= queue.length || i == current) continue;
      queue.removeAt(i);
      final c = current;
      if (c != null && i < c) current = c - 1;
    }
  }

  /// 选中队列第 [index] 项并装载，不自动播放；文件打开成功返回 true。
  ///
  /// 换到另一首时先通过 onTransition 发出 `{track: 上一首位置, nextTrack, position}`。上层要靠它更新当前曲目 id，
  /// 否则会把之后的状态事件都当成静音占位轨的事件而忽略。[endedPosition] 是自然播完时的位置。
  /// 装载超时为 20 秒；被更新的 skip 取代时返回 false。
  Future<bool> skip(int index, {Duration? endedPosition}) async {
    if (_disposed || index < 0 || index >= queue.length) return false;
    final generation = ++_generation;
    final track = queue[index];
    final last = current;
    final lastTrack = _currentTrack;
    final lastPosition = endedPosition ?? position;
    current = index;
    _currentTrack = track;
    _stopped = false;
    _lastErrorKey = null;
    if (!identical(track, lastTrack)) {
      onTransition({
        if (last != null && lastTrack != null) 'track': last,
        'nextTrack': index,
        'position': lastPosition.inMilliseconds / 1000,
      });
    }
    final previous = _loadWaiter;
    if (previous != null && !previous.isCompleted) previous.complete(false);
    final waiter = _loadWaiter = Completer<bool>();
    _sawOpening = false;
    _retryDirect = false;
    _publishState();
    var activeWaiter = waiter;
    try {
      final media = await _buildMedia(track);
      if (generation != _generation || _disposed) return false;
      await player.open(media, play: false);
      if (generation != _generation || _disposed) return false;
      var loaded = await waiter.future.timeout(const Duration(seconds: 20), onTimeout: () {
        if (generation == _generation) _reportError('load_timeout', 'load timeout');
        return false;
      });
      if (generation != _generation || _disposed) return false;
      if (!loaded && _retryDirect) {
        // 缓存代理取不到流（mpv 日志为「Failed to open http://127.0.0.1:…」），改由 mpv 直连原地址。
        _retryDirect = false;
        final failed = _session;
        final reason = failed?.upstreamError ?? 'HTTP ${failed?.lastHttpStatus}';
        playLog('缓存代理取流失败（$reason），改为直连');
        final retry = activeWaiter = _loadWaiter = Completer<bool>();
        _sawOpening = false;
        _lastErrorKey = null;
        final insecure = _isTlsFailure(failed?.upstreamError);
        final direct = await _buildMedia(track, direct: true, insecure: insecure);
        if (generation != _generation || _disposed) return false;
        await player.open(direct, play: false);
        if (generation != _generation || _disposed) return false;
        loaded = await retry.future.timeout(const Duration(seconds: 20), onTimeout: () {
          if (generation == _generation) _reportError('load_timeout', 'load timeout');
          return false;
        });
        if (generation != _generation || _disposed) return false;
        // 代理连不上的是上游主机本身（而非链接过期），之后同一主机的歌直接直连。
        final host = Uri.tryParse(track['url']?.toString() ?? '')?.host;
        if (loaded && failed?.upstreamError != null && host != null && host.isNotEmpty) {
          _directHosts.add(host);
          if (insecure) _insecureHosts.add(host);
        }
      }
      if (loaded) playLog('装载完成 时长=${duration?.inSeconds}s');
      _publishState();
      return loaded;
    } catch (e) {
      if (generation == _generation) _reportError('load', e.toString());
      return false;
    } finally {
      if (identical(_loadWaiter, waiter) || identical(_loadWaiter, activeWaiter)) _loadWaiter = null;
    }
  }

  /// 切到队列下一项，原先在播放则继续播放；已是最后一项时抛出 [StateError]。
  Future<void> skipToNext() async {
    final c = current;
    final next = c == null ? 0 : c + 1;
    if (next >= queue.length) throw StateError('There is no tracks left to play');
    final wasPlaying = player.state.playback.playWhenReady;
    if (await skip(next) && wasPlaying) await play();
  }

  Future<void> _handleCompleted(int generation, Duration? endedPosition) async {
    if (_disposed || generation != _generation) return;
    final c = current;
    // 队列已到末尾：与 ExoPlayer 的 STATE_ENDED 一样，只报告停止状态。
    if (c == null || c + 1 >= queue.length) {
      _publishState();
      return;
    }
    // 自动前进并播放下一项（通常是静音占位轨，上层据此切下一首）。
    if (await skip(c + 1, endedPosition: endedPosition) && generation + 1 == _generation) await play();
  }

  // ---------------------------------------------------------------- 音源

  /// 构造 mpv 直连网络地址的 [Media]。
  ///
  /// User-Agent 不能放进单曲请求头：mpv 的请求头列表以逗号分隔，浏览器 UA 中的「KHTML, like Gecko」会被拒绝，
  /// 曾导致不开缓存时装载失败。因此改设 mpv 的 user-agent 属性，其余含逗号或换行的请求头也一并跳过。
  /// [insecure] 为 true 时这一首不校验证书。
  Future<Media> _directMedia(String url, Map<String, String> headers, {bool insecure = false}) async {
    final ua = headers['User-Agent'] ?? defaultUserAgent;
    try {
      await player.setRawProperty('user-agent', ua);
    } catch (_) {}
    final rest = <String, String>{
      for (final e in headers.entries)
        if (e.key.toLowerCase() != 'user-agent' && !RegExp(r'[\r\n,\x00]').hasMatch(e.value)) e.key: e.value,
    };
    return Media(
      url,
      httpHeaders: rest.isEmpty ? null : rest,
      streamLavfOptions: insecure ? const {'tls_verify': '0'} : null,
    );
  }

  /// 代理连上游失败是否由 TLS 握手或证书引起（自建解析服务常见证书链不完整或自签名）。
  static bool _isTlsFailure(String? error) =>
      error != null && RegExp(r'Handshake|CERTIFICATE|certificate|TLS|SSL', caseSensitive: false).hasMatch(error);

  /// 为曲目选择音源：静音占位轨、本地文件、缓存文件、缓存代理或直连。
  /// [direct] 为 true 时跳过代理（仍优先用已有缓存）。会关闭上一个代理会话。
  Future<Media> _buildMedia(Track track, {bool direct = false, bool insecure = false}) async {
    await _session?.close();
    _session = null;
    final url = track['url']?.toString() ?? defaultUrl;
    _localSource = true;
    if (url == defaultUrl) return const Media('asset:///assets/medias/Silence02s.mp3');
    if (url.startsWith('/')) return Media(Uri.file(url).toString());
    final uri = Uri.parse(url);
    if (uri.scheme != 'http' && uri.scheme != 'https') return Media(url);
    final ua = track['userAgent']?.toString() ?? defaultUserAgent;
    final extra = track['headers'];
    final headers = <String, String>{
      'User-Agent': ua,
      if (extra is Map)
        for (final e in extra.entries) e.key.toString(): e.value.toString(),
    };

    if (useCache()) {
      final target = cacheFile(url);
      if (direct || _directHosts.contains(uri.host)) {
        if (target.existsSync()) return Media(Uri.file(target.path).toString());
        _localSource = false;
        playLog('直连播放（不经缓存${insecure ? '，不校验证书' : ''}） ${uri.host}${uri.path}');
        return _directMedia(url, headers, insecure: insecure || _insecureHosts.contains(uri.host));
      }
      if (target.existsSync()) {
        try {
          target.setLastModifiedSync(DateTime.now());
        } catch (_) {}
        playLog('命中缓存 ${target.uri.pathSegments.last}');
        return Media(Uri.file(target.path).toString());
      }
      _localSource = false;
      final session = _session = await _proxy.open(uri, headers: headers, target: target, onCached: (_) => onCached());
      playLog('边下边播（缓存） ${uri.host}${uri.path}');
      return Media(session.uri.toString());
    }
    _localSource = false;
    playLog('边下边播 ${uri.host}${uri.path}');
    return _directMedia(url, headers, insecure: _insecureHosts.contains(uri.host));
  }

  // ---------------------------------------------------------------- 控制

  /// 开始播放。开启音频焦点管理时先激活音频会话；mpv 处于空闲或已播完时会重新装载当前曲目。
  Future<void> play() async {
    if (_disposed) return;
    _stopped = false;
    if (handleAudioFocus) {
      final session = await AudioSession.instance;
      if (!await session.setActive(true)) playLog('音频会话激活失败，仍尝试播放');
    }
    final ps = player.state.playbackState;
    if (ps == MpvPlaybackState.idle || ps == MpvPlaybackState.completed) {
      final c = current;
      if (c == null) return;
      if (!await skip(c)) return;
    }
    await player.play();
    _publishState();
  }

  Future<void> pause() async {
    await player.pause();
    _publishState();
  }

  /// 暂停并回到开头，状态报告为 stopped，并释放音频会话（若由本引擎管理焦点）。
  Future<void> stop() async {
    await player.pause();
    if (player.state.playbackState != MpvPlaybackState.idle) {
      try {
        await player.seek(Duration.zero);
      } catch (_) {}
    }
    _stopped = true;
    _publishState();
    if (handleAudioFocus) {
      final session = await AudioSession.instance;
      await session.setActive(false);
    }
  }

  Future<void> seek(Duration position) async {
    if (player.state.playbackState == MpvPlaybackState.idle) return;
    try {
      await player.seek(position);
    } on MpvCommandException catch (e) {
      playLog('跳转失败 $e');
    }
  }

  /// 设置音量。[linear] 是 0~1 的线性音量（与原 ExoPlayer/AVPlayer 一致）；mpv 音量为立方刻度，100 为原始音量，
  /// 所以这里取立方根换算。
  Future<void> setVolume(double linear) async {
    _linearVolume = linear.clamp(0.0, 1.0);
    await player.setVolume(100 * math.pow(_linearVolume, 1 / 3).toDouble());
  }

  Future<void> setRate(double rate) => player.setRate(rate);

  /// 释放播放器、代理和所有订阅；进行中的装载会以 false 结束。
  Future<void> dispose() async {
    _disposed = true;
    _generation++;
    final waiter = _loadWaiter;
    if (waiter != null && !waiter.isCompleted) waiter.complete(false);
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    await _session?.close();
    _session = null;
    await _proxy.close();
    await player.dispose();
  }

  /// 缓存文件名：URL 的 md5 加原扩展名。扩展名只为便于排查，mpv 按内容识别格式，不依赖它。
  static String cacheName(String url) {
    final key = crypto.md5.convert(utf8.encode(url)).toString();
    final path = (Uri.tryParse(url)?.path ?? '').toLowerCase();
    final dot = path.lastIndexOf('.');
    final ext = dot < 0 || dot < path.lastIndexOf('/') ? '' : path.substring(dot);
    return RegExp(r'^\.[a-z0-9]{1,5}$').hasMatch(ext) ? '$key$ext' : key;
  }
}
