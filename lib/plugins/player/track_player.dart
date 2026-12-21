import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:mpv_audio_kit/mpv_audio_kit.dart' show AudioEffect;

import '../../utils/android_file_uri.dart';
import '../../utils/fs.dart';
import '../../utils/log.dart' show log;
import '../../config/legacy_values.dart' show legacyTruthy;
import '../../utils/native_bridge_text.dart';
import '../../utils/native_modules/player_arguments.dart' as native_arguments;
import 'mpv_engine.dart';
import 'seek_position.dart';
import '../../utils/portable_storage.dart' show portableLayout;

/// 对应 RN TrackPlayer 的 State
enum TPState { none, ready, playing, paused, stopped, buffering, connecting }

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

enum Capability { play, pause, stop, seekTo, skipToNext, skipToPrevious }

/// 静音占位音频：每首歌之后追加一条（id 以 `//default` 结尾），切到它即表示上一首已播完。
const defaultUrl = 'asset:///assets/medias/Silence02s.mp3';

/// Muselo.Player.Track：{id, url, title, artist, album?, artwork?, userAgent?, musicId, lyric?, duration?}
typedef Track = Map<String, dynamic>;

const _fullLyricMetadataKey = 'android.media.metadata.LYRICS';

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

/// RN TrackPlayer 接口的 Flutter 实现。播放由 [MpvPlaybackEngine]（mpv_audio_kit）完成，两端共用；
/// 系统媒体控制（通知栏、锁屏、耳机按键）由 audio_service 负责，音频焦点与打断由 audio_session 负责。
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
  int? _androidNotificationMode;
  int _notificationRevision = 0;
  bool _resumeAfterInterruption = false;
  bool _isDucking = false;
  double _volume = 1;

  /// 当前的音效滤波器链（均衡器）；播放器重建后重新写入。
  List<AudioEffect> _audioEffects = const [];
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

  /// 当前缓冲进度 0~1，随 mpv 的 duration / buffer 流更新。
  double bufferProgress = 0;

  /// 默认的歌曲缓存目录（应用私有目录下；Windows 绿色版为程序目录下的 Cache\Songs）。
  String get defaultCacheDir => portableLayout?.songCache ?? '$privateStorageDirectoryPath/TrackPlayerCache';

  /// 自定义缓存位置（设置 player.cacheDir）；为 null 时用默认目录。
  String? _cacheRoot;

  /// 当前歌曲缓存目录：自定义位置下的 [customCacheFolder] 子文件夹（清理缓存只动这个子文件夹，
  /// 不会删到用户选的文件夹里原有的文件），未设置时为 [defaultCacheDir]。
  String get cacheDir => cacheDirFor(_cacheRoot);

  static const customCacheFolder = 'MuseloCache';

  String cacheDirFor(String? root) {
    final r = root?.trim() ?? '';
    if (r.isEmpty) return defaultCacheDir;
    final sep = Platform.pathSeparator;
    return r.endsWith(sep) || r.endsWith('/') ? '$r$customCacheFolder' : '$r$sep$customCacheFolder';
  }

  /// 启动时按设置恢复缓存位置（不搬移文件）。
  void setCacheRoot(String? root) {
    final r = root?.trim() ?? '';
    _cacheRoot = r.isEmpty ? null : r;
  }

  /// 更改缓存位置：建好新目录，把已缓存的歌曲搬过去（下载中的 .part 不搬），再切换。
  /// 新目录无法写入时抛 [FileSystemException]，位置不变。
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
        // 跨磁盘不能 rename：复制后删除；失败的文件留在原处，不影响播放（只是不再算作缓存）。
        try {
          await f.copy(target);
          await f.delete();
        } catch (_) {}
      }
    }
  }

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

  /// [audioOffload] 为 ExoPlayer 的音频卸载开关；mpv 引擎没有对应能力，参数保留以兼容设置项。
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
    // 通知栏进度：位置按秒刷新即可（audio_service 会按速度自行推算）。
    _subs.add(player.stream.position.map((p) => p.inSeconds).distinct().listen((_) => _updateNotificationState()));
    _subs.add(player.stream.rate.listen((_) => _updateNotificationState()));
    _subs.add(player.stream.duration.listen((_) => _updateBuffer()));
    _subs.add(player.stream.buffer.listen((_) => _updateBuffer()));
    if (handleAudioFocus) {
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
    // 拔出耳机、断开蓝牙：按远程暂停处理。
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

  /// 返回当前 track 在队列中的位置（RN: getCurrentTrack()）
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

  /// 选中并装载队列中的 [index]；文件打开成功返回 true。可选参数不影响行为。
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

  /// [seconds] 单位秒
  Future<void> seekTo(dynamic seconds) async {
    if (!_setupRequested) return;
    if (seconds is! num) {
      if (defaultTargetPlatform == TargetPlatform.android) {
        await native_arguments.dispatchInvalidSeek(seconds);
        return;
      }
      throw ArgumentError.value(seconds, 'seconds', 'Expected a number');
    }
    final e = await _ready();
    if (e == null) return;
    await e.seek(Duration(milliseconds: originalSeekMilliseconds(seconds)));
  }

  /// 设置音效滤波器链（空列表为关闭）。播放器尚未创建时先记下，创建后写入。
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

  Future<void> setVolume(dynamic volume) async {
    if (!_setupRequested) return;
    if (volume is! num) {
      if (defaultTargetPlatform == TargetPlatform.android) {
        await native_arguments.dispatchInvalidVolume(volume);
        return;
      }
      throw ArgumentError.value(volume, 'volume', 'Expected a number');
    }
    final e = await _ready();
    _volume = volume.toDouble();
    await e?.setVolume(_volume * (_isDucking ? 0.2 : 1));
  }

  Future<void> setRate(dynamic rate) async {
    if (!_setupRequested) return;
    if (rate is! num) {
      if (defaultTargetPlatform == TargetPlatform.android) {
        await native_arguments.dispatchInvalidRate(rate);
        return;
      }
      throw ArgumentError.value(rate, 'rate', 'Expected a number');
    }
    final e = await _ready();
    await e?.setRate(rate.toDouble());
  }

  static TPState _stateOf(Object? code) => switch (code) {
        1 => TPState.stopped, 2 => TPState.ready, 3 => TPState.playing,
        6 => TPState.buffering, 8 => TPState.connecting, _ => TPState.none,
      };

  Future<TPState> getState() async => _stateOf((await _ready())?.snapshot()['state']);

  Future<double> getPosition() async => (((await _ready())?.snapshot()['position'] as num?) ?? 0) / 1000;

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
      value is String ? nativeBridgeText(value) : null;

  String? _metadataArtwork(dynamic value) {
    if (!legacyTruthy(value)) return null;
    if (value is String) {
      if (value.replaceAll(RegExp(r'^[\x00-\x20]+|[\x00-\x20]+$'), '').isEmpty) {
        throw ArgumentError('The URL cannot be empty');
      }
      return nativeBridgeText(value);
    }
    if (value is Map) {
      final uri = value['uri'];
      if (uri is! String) throw ArgumentError('Invalid artwork URI');
      return nativeBridgeText(uri);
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

  /// metadata: {title, artist, album, artwork, duration, lyric}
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

  /// titles: {title?, artist?, album?, lyric?}（只更新传入的字段）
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

  Future<bool> isCached(String url) async {
    await _ready();
    return _cacheFile(url).existsSync();
  }

  Future<List<File>> _cacheFiles() async {
    final dir = Directory(cacheDir);
    if (!await dir.exists()) return [];
    return dir.listSync().whereType<File>().toList();
  }

  /// 返回缓存大小（字节）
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

  Future<void> clearCache() async {
    await _ready();
    for (final f in await _cacheFiles()) {
      if (f.path.endsWith('.part')) continue;
      try {
        f.deleteSync();
      } catch (_) {}
    }
  }

  Future<void> _trimCache() async {
    if (_maxCacheSize <= 0) return;
    final files = (await _cacheFiles()).where((f) => !f.path.endsWith('.part')).toList();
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

/// 播放链路的关键步骤写入日志（iOS 上无法连调试器，靠它定位卡在哪一步）。
void playLog(String msg) {
  // ignore: avoid_print
  print('[播放] $msg');
  log.warn('[播放] $msg');
}

const _defaultUserAgent =
    'Mozilla/5.0 (Linux; Android 10; Pixel 3) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/79.0.3945.79 Mobile Safari/537.36';


TrackPlayerImpl _trackPlayer = TrackPlayerImpl();
TrackPlayerImpl get trackPlayer => _trackPlayer;
