import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:audio_session/audio_session.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:mpv_audio_kit/mpv_audio_kit.dart' hide Track;

import 'audio_cache_proxy.dart';
import 'track_player.dart' show TPState, Track, defaultUrl, playLog;

/// 基于 mpv_audio_kit（libmpv + FFmpeg）的播放引擎，Android 与 iOS 共用。
///
/// * 队列只在 Dart 里记账，mpv 每次只装一首（单曲 open，不用 mpv 的播放列表），与原 RN TrackPlayer 的
///   队列语义一致：曲目切换载荷 `{track, nextTrack, position}`，状态映射到 [TPState]，错误载荷 `{code, message}`；
/// * 网络歌曲直接交给 mpv 边下边播（FLAC、OGG/Opus、APE 等 FFmpeg 支持的格式都能播），请求头（User-Agent）随
///   [Media.httpHeaders] 发送；开了播放缓存时经 [AudioCacheProxy] 转发并在读完后落盘；
/// * 一首自然播完时前进到队列下一项（通常是静音占位轨）并继续播放；
/// * 系统媒体控制仍由 audio_service 负责，不开 mpv 自己的媒体会话（[Player.setMediaSession]）。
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

  /// 与 TrackPlayerImpl 共用的队列（getDuration、通知栏读取它）。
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

  /// 本地缓存代理连不上、但 mpv 直连能播的主机（如证书链不完整的解析服务）：本次运行内直接直连，不再经过代理。
  final Set<String> _directHosts = {};

  /// 其中证书校验不通过、关闭校验后才能播的主机。
  final Set<String> _insecureHosts = {};

  /// 装载中代理取流失败，正改为直连重试：这次的出错不上报。
  bool _retryDirect = false;
  final List<StreamSubscription<dynamic>> _subs = [];

  int? current;

  /// 当前装载的曲目（按对象身份判断是否真的换了曲目）。
  Track? _currentTrack;

  /// 当前曲目是否为本地文件（缓冲进度直接等于时长）。
  bool _localSource = true;

  /// 每次装载新曲目加一；旧的装载结果、结束事件发现代数变了就作废。
  int _generation = 0;

  /// 已装载完成（file-loaded）的代数。
  int _loadedGeneration = -1;
  Completer<bool>? _loadWaiter;
  bool _sawOpening = false;

  /// 已处理过播完的代数（completed 与 end-file 可能先后各来一次）。
  int _endedGeneration = -1;
  bool _stopped = false;
  bool _disposed = false;
  TPState _lastState = TPState.none;
  String? _lastErrorKey;
  double _linearVolume = 1;

  Future<void> init() async {
    player = Player(
      configuration: const PlayerConfiguration(
        autoPlay: false,
        // 不用 mpv 的续播记录，进度由上层按 restorePlayInfo 恢复。
        resumePlayback: false,
        logLevel: LogLevel.warn,
      ),
    );
    await player.setNetworkTimeout(const Duration(seconds: 15));
    // 无损文件动辄几十 MB，限制向前/向后缓冲占用的内存。
    await player.setDemuxer(const DemuxerSettings(
      maxBytes: 64 * 1024 * 1024,
      maxBackBytes: 16 * 1024 * 1024,
    ));
    _subs.add(player.stream.playbackState.listen((_) => _publishState()));
    _subs.add(player.stream.pausedForCache.listen((_) => _publishState()));
    _subs.add(player.stream.buffering.listen(_handleBuffering));
    _subs.add(player.stream.endFile.listen(_handleEndFile));
    // mpv_audio_kit 打开 keep-open：单曲播到结尾时停在末尾（completed=true），不一定发 end-file。
    _subs.add(player.stream.completed.listen((done) {
      if (done) _handleEnded(player.state.playback.position, player.state.playback.duration);
    }));
    _subs.add(player.stream.error.listen(_handleError));
  }

  // ---------------------------------------------------------------- 状态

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

  Duration get bufferedPosition {
    final d = duration ?? Duration.zero;
    if (_localSource) return d;
    final b = player.state.network.buffer;
    return b > d && d > Duration.zero ? d : b;
  }

  double get speed => player.state.settings.rate;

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
      // 解码器的错误行（例如 FLAC 文件尾的垃圾数据）不影响播放，只记录取流失败与致命错误。
      if (error is LogError && (error.prefix == 'stream' || error.level == LogLevel.fatal)) playLog('mpv ${error.message}');
      return;
    }
    final waiter = _loadWaiter;
    final session = _session;
    // 经本地缓存代理装载失败：先不报错，由 skip 改为 mpv 直连同一地址再试一次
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
    // 网络中断也会以 eof 结束：离结尾还远就按播放出错处理，由上层刷新链接重试，而不是当作播完。
    if (!_localSource && pos != null && dur != null && dur > Duration.zero &&
        dur - pos > const Duration(seconds: 5)) {
      final status = _session?.lastHttpStatus;
      _reportError(status != null ? 'http_$status' : 'network', 'stream ended early at ${pos.inSeconds}s/${dur.inSeconds}s');
      return;
    }
    unawaited(_handleCompleted(generation, dur ?? pos));
  }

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

  /// 删除指定位置（跳过当前曲），保持 [current] 指向同一首。
  void remove(List<int> indexes) {
    final sorted = [...indexes]..sort((a, b) => b.compareTo(a));
    for (final i in sorted) {
      if (i < 0 || i >= queue.length || i == current) continue;
      queue.removeAt(i);
      final c = current;
      if (c != null && i < c) current = c - 1;
    }
  }

  /// 选中队列中的 [index] 并装载（不自动播放）。文件打开成功返回 true。
  ///
  /// 换到另一首时先发出曲目切换 `{track: 上一首位置, nextTrack, position}`：上层据此更新当前曲目 id，
  /// 否则会把之后的状态事件当成静音占位轨的而全部忽略。[endedPosition] 为自然播完时的位置。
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
        // 本地缓存代理取不到流（日志：mpv「Failed to open http://127.0.0.1:…」）：改由 mpv 直连原地址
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
        // 连不上代理的是这台主机本身（不是链接过期）：之后同一主机的歌直接直连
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
    // 队列已到末尾：与 ExoPlayer 的 STATE_ENDED 一样只报告停止状态。
    if (c == null || c + 1 >= queue.length) {
      _publishState();
      return;
    }
    // 自动前进并继续播放下一项（通常是静音占位轨，上层据此切下一首）。
    if (await skip(c + 1, endedPosition: endedPosition) && generation + 1 == _generation) await play();
  }

  // ---------------------------------------------------------------- 音源

  /// mpv 直连网络地址。User-Agent 不能放在单曲请求头里（mpv 的请求头列表以逗号分隔，浏览器 UA 里的
  /// 「KHTML, like Gecko」会被拒绝，以前不开缓存时直接装载失败），改设 mpv 的 user-agent 属性；
  /// 其余请求头里含逗号的同理跳过。[insecure] 为真时这一首不校验证书。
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

  /// 代理连上游失败的原因是 TLS 握手或证书（自建解析服务常见的证书链不完整、自签名证书）。
  static bool _isTlsFailure(String? error) =>
      error != null && RegExp(r'Handshake|CERTIFICATE|certificate|TLS|SSL', caseSensitive: false).hasMatch(error);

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

  /// [linear] 为线性音量 0~1（与原 ExoPlayer/AVPlayer 一致）；mpv 的音量是立方刻度，100 为原始音量。
  Future<void> setVolume(double linear) async {
    _linearVolume = linear.clamp(0.0, 1.0);
    await player.setVolume(100 * math.pow(_linearVolume, 1 / 3).toDouble());
  }

  Future<void> setRate(double rate) => player.setRate(rate);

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

  /// 缓存文件名：URL 的 md5 + 原扩展名（便于排查；mpv 按内容识别格式，不依赖扩展名）。
  static String cacheName(String url) {
    final key = crypto.md5.convert(utf8.encode(url)).toString();
    final path = (Uri.tryParse(url)?.path ?? '').toLowerCase();
    final dot = path.lastIndexOf('.');
    final ext = dot < 0 || dot < path.lastIndexOf('/') ? '' : path.substring(dot);
    return RegExp(r'^\.[a-z0-9]{1,5}$').hasMatch(ext) ? '$key$ext' : key;
  }
}
