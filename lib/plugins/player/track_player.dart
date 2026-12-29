import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart' show AudioEffect;

import '../../utils/android_file_uri.dart';
import '../../utils/fs.dart';
import '../../utils/log.dart' show log;
import '../../config/legacy_values.dart' show legacyTruthy;
import '../../utils/native_text.dart';
import 'mpv_engine.dart';
import 'song_prefetcher.dart';
import '../../utils/portable_storage.dart' show portableLayout;

/// 播放状态，与原 RN TrackPlayer 的 State 一一对应。
enum TPState { none, ready, playing, paused, stopped, buffering, connecting }

/// [TrackPlayerImpl.addEventListener] 可订阅的事件名，沿用 RN TrackPlayer 的命名。
/// remote-* 来自系统媒体控制（通知栏、锁屏、耳机按键）。
class TPEvent {
  static const playbackState = 'playback-state';
  static const playbackTrackChanged = 'playback-track-changed';
  static const playbackError = 'playback-error';
  static const remotePlay = 'remote-play';
  static const remotePause = 'remote-pause';
  static const remoteNext = 'remote-next';
  static const remotePrevious = 'remote-previous';
  static const remoteStop = 'remote-stop';
  static const remoteSeek = 'remote-seek';
}

/// 系统媒体控制中可启用的操作。
enum Capability { play, pause, stop, seekTo, skipToNext, skipToPrevious }

/// 静音占位音频的地址。每首歌后面都会追加一条占位轨（id 以 `//default` 结尾），切到它就表示上一首已播完。
const defaultUrl = 'asset:///assets/medias/Silence02s.mp3';

/// 队列中的一项：{id, url, title, artist, album?, artwork?, userAgent?, headers?, musicId, lyric?, duration?}。
typedef Track = Map<String, dynamic>;

/// 完整歌词写入媒体元数据时使用的 key（供蓝牙/车机显示）。
const _fullLyricMetadataKey = 'android.media.metadata.LYRICS';

// audio_service 的回调全部转成 remote-* 事件，由上层统一处理，不在这里直接操作播放器。
class _MuseloAudioHandler extends BaseAudioHandler {
  final TrackPlayerImpl tp;
  _MuseloAudioHandler(this.tp) {
    playbackState.add(playbackState.value.copyWith(
      androidPlaybackActions: tp._androidPlaybackActions(),
    ));
  }

  @override
  Future<void> play() async => tp._emit(TPEvent.remotePlay, {});
  @override
  Future<void> pause() async => tp._emit(TPEvent.remotePause, {});
  @override
  Future<void> stop() async => tp._emit(TPEvent.remoteStop, {});
  @override
  Future<void> skipToNext() async => tp._emit(TPEvent.remoteNext, {});
  @override
  Future<void> skipToPrevious() async => tp._emit(TPEvent.remotePrevious, {});
  @override
  Future<void> seek(Duration position) async => tp._emit(TPEvent.remoteSeek, {'position': position.inMilliseconds / 1000});
}

/// 原 RN TrackPlayer 接口的 Flutter 实现，全局单例见 [trackPlayer]。
///
/// 播放由 [MpvPlaybackEngine]（mpv_audio_kit）完成，Android 与 iOS 共用；系统媒体控制（通知栏、锁屏、耳机按键）
/// 由 audio_service 负责，音频焦点与打断由 audio_session 负责。还负责播放缓存目录的位置、大小统计与清理。
///
/// 创建/销毁播放器（[setupPlayer]、[destroy]）按顺序排队执行；其他操作会先等待进行中的 setup 完成。
class TrackPlayerImpl {
  MpvPlaybackEngine? _engine;
  bool _setupRequested = false;
  Future<void>? _setupFuture;
  Future<void>? _lifecycleFuture;
  _MuseloAudioHandler? _handler;
  Future<_MuseloAudioHandler>? _handlerInit;
  final List<StreamSubscription<dynamic>> _subs = [];
  final Map<String, List<void Function(Map<String, dynamic>)>> _listeners = {};

  final List<Track> _queue = [];
  int? _currentIndex;
  TPState _state = TPState.none;

  /// 传给本仓库定制版 audio_service 的通知生命周期：0 收起通知和媒体会话，1 重新激活两者，
  /// 2 只激活媒体会话；null 为 audio_service 默认行为。
  int? _androidNotificationMode;

  /// 每次有通知相关的操作就加一；[stop] 据此判断停止期间是否有新操作，有则不收起通知。
  int _notificationRevision = 0;
  bool _resumeAfterInterruption = false;
  bool _isDucking = false;
  double _volume = 1;

  /// 当前的音效滤波器链（均衡器）；播放器重建后会重新写入。
  List<AudioEffect> _audioEffects = const [];

  /// 缓存上限，单位字节；0 表示不缓存。
  int _maxCacheSize = 0;
  List<Capability> _notificationCapabilities = const [
    Capability.play,
    Capability.pause,
    Capability.stop,
    Capability.skipToNext,
    Capability.skipToPrevious,
  ];
  List<Capability> _compactCapabilities = const [Capability.play, Capability.pause, Capability.stop, Capability.skipToNext];
  List<Capability> _capabilities = Capability.values;

  /// 当前缓冲进度 0~1，随 mpv 的 duration、buffer 流更新。
  double bufferProgress = 0;

  /// 默认歌曲缓存目录：应用私有目录下；Windows 绿色版为程序目录下的 Cache\Songs。
  String get defaultCacheDir => portableLayout?.songCache ?? '$privateStorageDirectoryPath/TrackPlayerCache';

  /// 用户自定义的缓存位置（设置项 player.cacheDir）；null 表示用默认目录。
  String? _cacheRoot;

  /// 当前歌曲缓存目录。
  ///
  /// 自定义位置时为其下的 [customCacheFolder] 子文件夹：清理缓存只动这个子文件夹，不会删到用户所选文件夹里原有的文件。
  /// 未自定义时为 [defaultCacheDir]。
  String get cacheDir => cacheDirFor(_cacheRoot);

  /// 自定义缓存位置下实际存放缓存的子文件夹名。
  static const customCacheFolder = 'MuseloCache';

  /// 给定自定义位置 [root] 对应的缓存目录；[root] 为空时返回 [defaultCacheDir]。
  String cacheDirFor(String? root) {
    final r = root?.trim() ?? '';
    if (r.isEmpty) return defaultCacheDir;
    final sep = Platform.pathSeparator;
    return r.endsWith(sep) || r.endsWith('/') ? '$r$customCacheFolder' : '$r$sep$customCacheFolder';
  }

  /// 设置缓存位置但不搬移文件，用于启动时按设置恢复。
  void setCacheRoot(String? root) {
    final r = root?.trim() ?? '';
    _cacheRoot = r.isEmpty ? null : r;
  }

  /// 更改缓存位置：先建好新目录并试写，再把已缓存的歌曲搬过去（下载中的 .part 不搬）。
  /// 新目录无法写入时抛出 [FileSystemException]，缓存位置保持不变。
  Future<void> changeCacheRoot(String? root) async {
    final from = Directory(cacheDir);
    final to = Directory(cacheDirFor(root));
    if (from.absolute.path == to.absolute.path) {
      setCacheRoot(root);
      return;
    }
    await to.create(recursive: true);
    final probe = File('${to.path}${Platform.pathSeparator}.muselo_probe');
    await probe.writeAsBytes(const []);
    await probe.delete();
    final files = await from.exists() ? from.listSync().whereType<File>().where((f) => !f.path.endsWith('.part')).toList() : <File>[];
    setCacheRoot(root);
    for (final f in files) {
      final target = '${to.path}${Platform.pathSeparator}${f.uri.pathSegments.last}';
      try {
        await f.rename(target);
      } on FileSystemException {
        // 跨磁盘无法 rename，改为复制后删除。仍失败的文件留在原处，不影响播放，只是不再算作缓存。
        try {
          await f.copy(target);
          await f.delete();
        } catch (_) {}
      }
    }
  }

  /// 订阅 [TPEvent] 中的事件，返回取消订阅的函数。单个监听器抛错只打印，不影响其他监听器。
  void Function() addEventListener(String event, void Function(Map<String, dynamic> data) listener) {
    (_listeners[event] ??= []).add(listener);
    return () => _listeners[event]?.remove(listener);
  }

  void _emit(String event, Map<String, dynamic> data) {
    final l = _listeners[event];
    if (l == null) return;
    for (final fn in List.of(l)) {
      try {
        fn(data);
      } catch (e, s) {
        // ignore: avoid_print
        print('TrackPlayer event[$event] error: $e\n$s');
      }
    }
  }

  // 有新的播放活动：作废进行中的「停止后收起通知」，并让已收起的通知重新出现。
  void _retainNotification() {
    _notificationRevision++;
    if (_androidNotificationMode != null) _androidNotificationMode = 1;
  }

  void _setState(TPState state) {
    if (state != TPState.none && state != TPState.stopped) _retainNotification();
    if (_state == state) return;
    _state = state;
    _emit(TPEvent.playbackState, {'state': state});
    _updateNotificationState();
  }

  /// 创建（或重建）播放器。会先销毁已有的播放器，失败时清理干净后重新抛出。
  ///
  /// [maxCacheSize] 为缓存上限（字节，0 不缓存）。[audioOffload] 是原 ExoPlayer 的音频卸载开关，
  /// mpv 引擎没有对应能力，只为兼容设置项而保留。
  Future<void> setupPlayer({
    int maxCacheSize = 0,
    bool handleAudioFocus = true,
    bool audioOffload = false,
  }) {
    _setupRequested = true;
    late final Future<void> setup;
    setup = _enqueueLifecycle(() async {
      await _disposePlayer(clearMetadata: false);
      try {
        await _initializePlayer(maxCacheSize: maxCacheSize, handleAudioFocus: handleAudioFocus);
      } catch (_) {
        await _disposePlayer(clearMetadata: false);
        rethrow;
      }
    }).whenComplete(() {
      if (identical(_setupFuture, setup)) _setupFuture = null;
    });
    _setupFuture = setup;
    _lifecycleFuture = setup;
    return setup;
  }

  // 等上一个 setup/destroy 结束（忽略其错误）再执行，保证播放器的创建与销毁不交错。
  Future<void> _enqueueLifecycle(Future<void> Function() action) async {
    final previous = _lifecycleFuture;
    if (previous != null) {
      try { await previous; } catch (_) {  }
    }
    await action();
  }

  Future<void> _initializePlayer({required int maxCacheSize, required bool handleAudioFocus}) async {
    _volume = 1;
    _maxCacheSize = maxCacheSize;

    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration.music());

    final engine = MpvPlaybackEngine(
      queue: _queue,
      handleAudioFocus: handleAudioFocus,
      defaultUserAgent: _defaultUserAgent,
      cacheFile: _cacheFile,
      useCache: () => _maxCacheSize > 0,
      onCached: () => unawaited(_trimCache()),
      onState: _setState,
      onTransition: (change) {
        _currentIndex = _engine?.current;
        _emit(TPEvent.playbackTrackChanged, change);
      },
      onError: (error) {
        _retainNotification();
        _updateNotificationState();
        _emit(TPEvent.playbackError, error);
      },
    );
    await engine.init();
    _engine = engine;
    if (_audioEffects.isNotEmpty) await _writeAudioEffects(engine, _audioEffects);

    // AudioService.init 整个进程只能成功调用一次，重建播放器时复用；失败时清空以便下次重试。
    _handlerInit ??= AudioService.init<_MuseloAudioHandler>(
      builder: () => _MuseloAudioHandler(this),
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.guichaguri.trackplayer',
        androidNotificationChannelName: 'MusicService',
        androidNotificationIcon: 'drawable/muselo_notification_play',
        androidNotificationOngoing: false,
        androidStopForegroundOnPause: false,
      ),
    );
    try {
      _handler = await _handlerInit;
    } catch (_) {
      _handlerInit = null;
      rethrow;
    }

    _setState(TPState.stopped);

    final player = engine.player;
    // 通知栏进度按秒刷新即可，audio_service 会按播放速度自行推算中间位置。
    _subs.add(player.stream.position.map((p) => p.inSeconds).distinct().listen((_) => _updateNotificationState()));
    _subs.add(player.stream.rate.listen((_) => _updateNotificationState()));
    _subs.add(player.stream.duration.listen((_) => _updateBuffer()));
    _subs.add(player.stream.buffer.listen((_) => _updateBuffer()));
    if (handleAudioFocus) {
      // 音频打断：duck 时降到 20% 音量；pause 类打断暂停，若打断前在播放则结束后自动恢复。
      _subs.add(session.interruptionEventStream.listen((event) {
        final e = _engine;
        if (e == null) return;
        if (event.begin) {
          switch (event.type) {
            case AudioInterruptionType.duck:
              _isDucking = true;
              unawaited(e.setVolume(_volume * 0.2));
              break;
            case AudioInterruptionType.pause:
            case AudioInterruptionType.unknown:
              _resumeAfterInterruption = event.type == AudioInterruptionType.pause && e.player.state.playback.playWhenReady;
              if (_isDucking) {
                _isDucking = false;
                unawaited(e.setVolume(_volume));
              }
              unawaited(e.pause());
              break;
          }
        } else {
          if (_isDucking) {
            _isDucking = false;
            unawaited(e.setVolume(_volume));
          }
          final resume = _resumeAfterInterruption && event.type == AudioInterruptionType.pause;
          _resumeAfterInterruption = false;
          if (resume) unawaited(play());
        }
      }));
    }
    // 拔出耳机或断开蓝牙时按远程暂停处理。
    _subs.add(session.becomingNoisyEventStream.listen((_) => _emit(TPEvent.remotePause, {})));
    unawaited(_trimCache());
  }

  void _updateBuffer() {
    final e = _engine;
    if (e == null) return;
    final d = e.duration;
    final p = d == null || d.inMilliseconds == 0 ? 0.0 : (e.bufferedPosition.inMilliseconds / d.inMilliseconds).clamp(0.0, 1.0);
    if (p == bufferProgress) return;
    bufferProgress = p;
  }

  /// 销毁播放器并清空通知栏的媒体信息。
  Future<void> destroy() {
    _setupRequested = false;
    final teardown = _enqueueLifecycle(() => _disposePlayer(clearMetadata: true));
    _lifecycleFuture = teardown;
    return teardown;
  }

  Future<void> _disposePlayer({required bool clearMetadata}) async {
    _retainNotification();
    _androidNotificationMode = null;
    final subscriptions = List.of(_subs);
    _subs.clear();
    final engine = _engine;
    _engine = null;
    _isDucking = false;
    _resumeAfterInterruption = false;
    _queue.clear();
    _currentIndex = null;
    _state = TPState.none;
    bufferProgress = 0;
    for (final s in subscriptions) {
      await s.cancel();
    }
    await engine?.dispose();
    final h = _handler;
    if (h != null) {
      h.playbackState.add(PlaybackState(
        processingState: AudioProcessingState.idle,
        playing: false,
        androidPlaybackActions: clearMetadata ? 0 : _androidPlaybackActions(),
      ));
      if (clearMetadata) h.mediaItem.add(null);
    }
  }

  // 等待进行中的 setup，返回当前引擎；播放器未创建时为 null，调用方据此静默忽略操作。
  Future<MpvPlaybackEngine?> _ready() async {
    final setup = _setupFuture;
    if (setup != null) await setup;
    return _engine;
  }

  Future<void> add(List<Track> tracks) async {
    final e = await _ready();
    e?.add(tracks);
  }

  Future<List<Track>> getQueue() async {
    await _ready();
    return List.of(_queue);
  }

  /// 当前曲目在队列中的下标（对应 RN 的 getCurrentTrack()）；播放器未创建时为 null。
  Future<int?> getCurrentTrack() async {
    final e = await _ready();
    if (e == null) return null;
    return _currentIndex = e.current;
  }

  Future<void> remove(List<int> indexes) async {
    final e = await _ready();
    if (e == null) return;
    e.remove(indexes);
    _currentIndex = e.current;
  }

  Future<void> skipToNext() async {
    final e = await _ready();
    if (e == null) return;
    await e.skipToNext();
    _currentIndex = e.current;
  }

  /// 选中并装载队列第 [index] 项，不自动播放；文件打开成功返回 true。
  /// [automatic]、[waitForPreparation] 只为兼容旧调用方保留，不影响行为。
  Future<bool> skip(int index, {bool automatic = false, bool waitForPreparation = false}) async {
    final e = await _ready();
    if (e == null) return false;
    final loaded = await e.skip(index);
    _currentIndex = e.current;
    _updateNotificationState();
    return loaded;
  }

  Future<void> play() async {
    final e = await _ready();
    if (e == null) return;
    _resumeAfterInterruption = false;
    _retainNotification();
    await e.play();
  }

  Future<void> pause() async {
    final e = await _ready();
    _resumeAfterInterruption = false;
    await e?.pause();
  }

  /// 停止播放。停止前确实在播放、且停止期间没有新的通知操作时，收起 Android 通知。
  Future<void> stop() async {
    final e = await _ready();
    _resumeAfterInterruption = false;
    if (e == null) return;
    final retireNotification = _state != TPState.none && _state != TPState.stopped;
    final revision = ++_notificationRevision;
    await e.stop();
    if (!identical(e, _engine)) return;
    if (revision == _notificationRevision && retireNotification &&
        (_state == TPState.none || _state == TPState.stopped)) {
      _androidNotificationMode = 0;
      _updateNotificationState();
    }
    if (_isDucking) {
      _isDucking = false;
      await e.setVolume(_volume);
    }
  }

  /// 跳转到 [seconds] 秒；非数字参数抛出 [ArgumentError]，非有限值按 0 处理。
  Future<void> seekTo(dynamic seconds) async {
    if (!_setupRequested) return;
    if (seconds is! num) {
      throw ArgumentError.value(seconds, 'seconds', 'Expected a number');
    }
    final e = await _ready();
    if (e == null) return;
    await e.seek(Duration(milliseconds: seconds.isFinite ? (seconds * 1000).truncate() : 0));
  }

  /// 设置音效滤波器链，空列表表示关闭。播放器尚未创建时先记下，创建后写入。
  Future<void> setAudioEffects(List<AudioEffect> effects) async {
    _audioEffects = List.unmodifiable(effects);
    final engine = _engine;
    if (engine != null) await _writeAudioEffects(engine, _audioEffects);
  }

  Future<void> _writeAudioEffects(MpvPlaybackEngine engine, List<AudioEffect> effects) async {
    try {
      await engine.player.setAudioEffects(effects);
    } catch (e) {
      log.warn('set audio effects failed: $e');
    }
  }

  /// 设置线性音量 0~1；处于 duck 状态时实际输出为其 20%。
  Future<void> setVolume(dynamic volume) async {
    if (!_setupRequested) return;
    if (volume is! num) {
      throw ArgumentError.value(volume, 'volume', 'Expected a number');
    }
    final e = await _ready();
    _volume = volume.toDouble();
    await e?.setVolume(_volume * (_isDucking ? 0.2 : 1));
  }

  Future<void> setRate(dynamic rate) async {
    if (!_setupRequested) return;
    if (rate is! num) {
      throw ArgumentError.value(rate, 'rate', 'Expected a number');
    }
    final e = await _ready();
    await e?.setRate(rate.toDouble());
  }

  // 与 MpvPlaybackEngine.snapshot 的整数状态编码对应。
  static TPState _stateOf(Object? code) => switch (code) {
        1 => TPState.stopped, 2 => TPState.ready, 3 => TPState.playing,
        6 => TPState.buffering, 8 => TPState.connecting, _ => TPState.none,
      };

  Future<TPState> getState() async => _stateOf((await _ready())?.snapshot()['state']);

  Future<double> getPosition() async => (((await _ready())?.snapshot()['position'] as num?) ?? 0) / 1000;

  /// 当前曲目时长（秒）。优先用曲目自带的 duration，没有时取播放器解析出的时长。
  Future<double> getDuration() async {
    final native = (await _ready())?.snapshot();
    final index = native?['current'] as int?;
    if (index != null && index >= 0 && index < _queue.length) {
      final duration = _queue[index]['duration'];
      if (duration is num && duration > 0) return duration.toDouble();
    }
    return ((native?['duration'] as num?) ?? 0) / 1000;
  }

  Future<double> getBufferedPosition() async => (((await _ready())?.snapshot()['buffered'] as num?) ?? 0) / 1000;

  /// 更新可用操作：[capabilities] 控制系统可触发的操作，[notificationCapabilities] 控制通知栏按钮，
  /// [compactCapabilities] 控制紧凑视图按钮（最多 3 个）。传 null 的项保持不变。
  Future<void> updateOptions({
    List<Capability>? capabilities,
    List<Capability>? notificationCapabilities,
    List<Capability>? compactCapabilities,
  }) async {
    await _ready();
    if (capabilities != null) _capabilities = capabilities;
    if (notificationCapabilities != null) _notificationCapabilities = notificationCapabilities;
    if (compactCapabilities != null) _compactCapabilities = compactCapabilities;
    _updateNotificationState();
  }

  String? _metadataText(Object? value) =>
      value is String ? nativeText(value) : null;

  String? _metadataArtwork(dynamic value) {
    if (!legacyTruthy(value)) return null;
    if (value is String) {
      if (value.replaceAll(RegExp(r'^[\x00-\x20]+|[\x00-\x20]+$'), '').isEmpty) {
        throw ArgumentError('The URL cannot be empty');
      }
      return nativeText(value);
    }
    if (value is Map) {
      final uri = value['uri'];
      if (uri is! String) throw ArgumentError('Invalid artwork URI');
      return nativeText(uri);
    }
    return null;
  }

  Duration? _metadataDuration(dynamic value) {
    if (value is! num || value <= 0 || !value.isFinite) return null;
    final milliseconds = (value * 1000).truncate();
    return milliseconds > 0 ? Duration(milliseconds: milliseconds) : null;
  }

  Map<String, dynamic> _metadataExtras(Map<String, dynamic> metadata, String? artwork) => {
    'muselo.omitMediaId': true,
    'android.media.metadata.TITLE': _metadataText(metadata['title']),
    'android.media.metadata.ARTIST': _metadataText(metadata['artist']),
    'android.media.metadata.ALBUM': _metadataText(metadata['album']),
    'android.media.metadata.ART_URI': ?artwork,
    if (_metadataText(metadata['lyric']) != null) _fullLyricMetadataKey: _metadataText(metadata['lyric']),
  };

  Uri? _artUri(String? artwork) {
    if (artwork == null || artwork.isEmpty) return null;
    if (artwork.startsWith('/')) return Uri.file(artwork);
    final uri = Uri.tryParse(artwork);
    if (uri != null && uri.isScheme('file') && (uri.hasQuery || uri.hasFragment)) {
      return Uri.file(androidFileUriPath(artwork));
    }
    return uri;
  }

  /// 更新通知栏/锁屏的媒体信息。[metadata] 为 {title, artist, album, artwork, duration（秒）, lyric}。
  /// artwork 可以是 URL 字符串或 `{uri}`，空白 URL 会抛出 [ArgumentError]。
  Future<void> updateNowPlayingMetadata(Map<String, dynamic> metadata, [bool? isPlaying]) async {
    await _ready();
    final h = _handler;
    if (h == null) return;
    final cur = h.mediaItem.value;
    _retainNotification();
    final artwork = _metadataArtwork(metadata['artwork']);
    h.mediaItem.add(MediaItem(
      id: cur?.id ?? (metadata['title']?.toString() ?? ''),
      title: _metadataText(metadata['title']) ?? '',
      artist: _metadataText(metadata['artist']),
      album: _metadataText(metadata['album']),
      artUri: _artUri(artwork),
      duration: _metadataDuration(metadata['duration']),
      extras: _metadataExtras(metadata, artwork),
    ));
    _updateNotificationState();
  }

  /// 只更新媒体信息中的文字字段；[titles] 为 {title?, artist?, album?, lyric?}，只改传入的 key。
  ///
  /// 通知已收起（模式 0）时切到模式 2，只激活媒体会话而不重新显示通知，使歌词等信息仍能送到蓝牙设备。
  Future<void> updateNowPlayingTitles(Map<String, dynamic> titles) async {
    await _ready();
    final h = _handler;
    if (h == null) return;
    final cur = h.mediaItem.value;
    _notificationRevision++;
    if (_androidNotificationMode == 0) _androidNotificationMode = 2;
    if (cur == null) {
      if (_androidNotificationMode == 2) _updateNotificationState();
      return;
    }
    final extras = <String, dynamic>{...?cur.extras};
    for (final field in ['title', 'artist', 'album', 'lyric']) {
      if (!titles.containsKey(field)) continue;
      final key = field == 'lyric' ? _fullLyricMetadataKey : 'android.media.metadata.${field.toUpperCase()}';
      extras[key] = _metadataText(titles[field]);
    }
    h.mediaItem.add(cur.copyWith(
      title: titles.containsKey('title') ? (_metadataText(titles['title']) ?? '') : cur.title,
      artist: titles.containsKey('artist') ? _metadataText(titles['artist']) : cur.artist,
      album: titles.containsKey('album') ? _metadataText(titles['album']) : cur.album,
      extras: extras,
    ));
    if (_androidNotificationMode == 2) _updateNotificationState();
  }

  // 把 [_capabilities] 转成 Android PlaybackState 的 action 位掩码。
  int _androidPlaybackActions() {
    var actions = 0;
    for (final capability in _capabilities) {
      final action = switch (capability) {
        Capability.play => MediaAction.play,
        Capability.pause => MediaAction.pause,
        Capability.stop => MediaAction.stop,
        Capability.seekTo => MediaAction.seek,
        Capability.skipToNext => MediaAction.skipToNext,
        Capability.skipToPrevious => MediaAction.skipToPrevious,
      };
      actions |= 1 << action.index;
    }
    return actions;
  }

  // 把当前状态、进度与按钮推送给 audio_service。nativeState 是 Android PlaybackStateCompat 的状态码。
  void _updateNotificationState() {
    final h = _handler;
    final e = _engine;
    if (h == null || e == null) return;
    final playing = _state == TPState.playing || _state == TPState.buffering;
    final controls = <MediaControl>[];
    final compact = <int>[];
    void addControl(Capability c, MediaControl mc) {
      if (!_notificationCapabilities.contains(c)) return;
      if (_compactCapabilities.contains(c) && compact.length < 3) compact.add(controls.length);
      controls.add(mc);
    }

    addControl(Capability.skipToPrevious, MediaControl.skipToPrevious);
    if (playing) {
      addControl(Capability.pause, MediaControl.pause);
    } else {
      addControl(Capability.play, MediaControl.play);
    }
    addControl(Capability.stop, MediaControl.stop);
    addControl(Capability.skipToNext, MediaControl.skipToNext);

    final processingState = switch (_state) {
      TPState.none => _currentIndex == null ? AudioProcessingState.idle : AudioProcessingState.ready,
      TPState.stopped => AudioProcessingState.completed,
      TPState.connecting => AudioProcessingState.loading,
      TPState.buffering => AudioProcessingState.buffering,
      _ => AudioProcessingState.ready,
    };
    final nativeState = switch (_state) {
      TPState.none => 0, TPState.stopped => 1, TPState.playing => 3,
      TPState.buffering => 6, TPState.connecting => 8, _ => 2,
    };
    h.playbackState.add(PlaybackState(
      controls: controls,
      androidCompactActionIndices: compact,
      systemActions: {
        if (_capabilities.contains(Capability.seekTo)) MediaAction.seek,
        MediaAction.playPause,
      },
      processingState: processingState,
      androidPlaybackState: Platform.isAndroid ? nativeState : null,
      androidNotificationMode: _androidNotificationMode,
      androidPlaybackActions: _androidPlaybackActions(),
      playing: playing,
      updatePosition: e.position,
      bufferedPosition: e.bufferedPosition,
      speed: e.speed,
      queueIndex: _currentIndex,
    ));
  }

  File _cacheFile(String url) => File('$cacheDir/${MpvPlaybackEngine.cacheName(url)}');

  late final SongPrefetcher _prefetcher = SongPrefetcher(
    cacheFile: _cacheFile,
    enabled: () => _maxCacheSize > 0,
    onCached: () => unawaited(_trimCache()),
    log: playLog,
  );

  /// 预缓冲 [items]（按优先顺序，见 [SongPrefetcher]）；传空列表取消。歌曲缓存关闭时不做任何事。
  void prefetchSongs(List<PrefetchItem> items) => _prefetcher.sync(items);

  /// 当前曲目的数据是否已全部在本机；预缓冲等它下完再开始，避免抢带宽。
  bool get currentSourceLoaded => _engine?.sourceLoaded ?? false;

  /// [url] 是否已有完整的缓存文件。
  Future<bool> isCached(String url) async {
    await _ready();
    return _cacheFile(url).existsSync();
  }

  Future<List<File>> _cacheFiles() async {
    final dir = Directory(cacheDir);
    if (!await dir.exists()) return [];
    return dir.listSync().whereType<File>().toList();
  }

  /// 缓存目录的总大小，单位字节（含下载中的 .part 文件）。
  Future<int> getCacheSize() async {
    await _ready();
    var size = 0;
    for (final f in await _cacheFiles()) {
      try {
        size += f.lengthSync();
      } catch (_) {}
    }
    return size;
  }

  /// 删除所有缓存文件；下载中的 .part 文件保留。
  Future<void> clearCache() async {
    await _ready();
    for (final f in await _cacheFiles()) {
      if (f.path.endsWith('.part')) continue;
      try {
        f.deleteSync();
      } catch (_) {}
    }
  }

  // 把缓存控制在 [_maxCacheSize] 以内，按修改时间从旧到新删除（命中缓存时会刷新修改时间，近似 LRU）。
  Future<void> _trimCache() async {
    if (_maxCacheSize <= 0) return;
    final all = await _cacheFiles();
    // 中途退出遗留的下载临时文件，超过一天的直接删掉；正在下载的文件修改时间很新，不受影响。
    final stale = DateTime.now().subtract(const Duration(days: 1));
    for (final f in all.where((f) => f.path.endsWith('.part'))) {
      try {
        if (f.statSync().modified.isBefore(stale)) f.deleteSync();
      } catch (_) {}
    }
    final files = all.where((f) => !f.path.endsWith('.part')).toList();
    final stats = files.map((f) => (f, f.statSync())).toList()..sort((a, b) => a.$2.modified.compareTo(b.$2.modified));
    var total = stats.fold<int>(0, (s, e) => s + e.$2.size);
    for (final (f, st) in stats) {
      if (total <= _maxCacheSize) break;
      try {
        f.deleteSync();
        total -= st.size;
      } catch (_) {}
    }
  }
}

/// 记录播放链路的关键步骤。iOS 上无法连调试器，靠这些日志定位卡在哪一步。
void playLog(String msg) {
  // ignore: avoid_print
  print('[播放] $msg');
  log.warn('[播放] $msg');
}

const _defaultUserAgent =
    'Mozilla/5.0 (Linux; Android 10; Pixel 3) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/79.0.3945.79 Mobile Safari/537.36';


TrackPlayerImpl _trackPlayer = TrackPlayerImpl();

/// 全局播放器单例。
TrackPlayerImpl get trackPlayer => _trackPlayer;
