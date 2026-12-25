import 'dart:async';

import 'package:flutter/widgets.dart';

import 'track_player.dart';

/// 把播放器的缓冲进度（0~1）交给 [builder] 渲染。
///
/// 进入 buffering 状态时开始每秒轮询一次缓冲位置，缓冲到曲目末尾后停止；播放器回到 none 时进度归零。
/// [player] 为空时使用全局 [trackPlayer]。
class BufferProgressBuilder extends StatefulWidget {
  final Widget Function(BuildContext context, double buffered) builder;
  final TrackPlayerImpl? player;
  const BufferProgressBuilder({super.key, required this.builder, this.player});
  @override
  State<BufferProgressBuilder> createState() => _BufferProgressBuilderState();
}

class _BufferProgressBuilderState extends State<BufferProgressBuilder> {
  TrackPlayerImpl get _player => widget.player ?? trackPlayer;
  double progress = 0;
  double _previousBuffered = 0;
  // 为 0 表示时长未知，下次轮询时与缓冲位置一起重新获取。
  double _duration = 0;
  Timer? _poll;
  void Function()? _remove;

  void _clearPoll() {
    _poll?.cancel();
    _poll = null;
  }

  void _startPoll() {
    _clearPoll();
    _poll = Timer.periodic(const Duration(seconds: 1), (_) => _updateBuffer());
  }

  Future<void> _updateBuffer() async {
    final double buffered;
    if (_duration != 0) {
      buffered = await _player.getBufferedPosition();
    } else {
      final values = await Future.wait([
        _player.getBufferedPosition(),
        _player.getDuration(),
      ]);
      _duration = values[1];
      buffered = values[0];
    }
    if (buffered > 0 && buffered == _duration) _clearPoll();
    if (buffered == _previousBuffered || !mounted) return;
    _previousBuffered = buffered;
    setState(() => progress = _duration != 0 ? buffered / _duration : 0);
  }

  @override
  void initState() {
    super.initState();
    _remove = _player.addEventListener(TPEvent.playbackState, (data) {
      if (!mounted) return;
      switch (data['state'] as TPState) {
        case TPState.none:
          setState(() => progress = 0);
        case TPState.buffering:
          _duration = 0;
          _startPoll();
          unawaited(_updateBuffer());
        default:
          break;
      }
    });
    unawaited(_updateBuffer());
    unawaited(_player.getState().then((state) {
      if (mounted && state == TPState.buffering) _startPoll();
    }));
  }

  @override
  void dispose() {
    _remove?.call();
    _clearPoll();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, progress);
}
