import 'dart:async';

import 'package:flutter/widgets.dart';

import 'track_player.dart';

/// 缓冲进度（0~1）：进入缓冲时每秒轮询 getBufferedPosition，缓冲到时长末尾后停止轮询。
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
