import 'package:flutter/widgets.dart';

import '../../event/state_event.dart';
import '../../utils/hooks.dart';
import '../../utils/tools.dart';
import 'state.dart';

typedef JsonBuilder = Widget Function(BuildContext context, Map<String, dynamic> value);

class PlayerMusicInfoBuilder extends StatelessWidget {
  final JsonBuilder builder;
  const PlayerMusicInfoBuilder({super.key, required this.builder});
  @override
  Widget build(BuildContext context) => EventValueBuilder<Map<String, dynamic>>(
      event: stateEvent, eventName: 'playerMusicInfoChanged', getValue: () => {...playerState.musicInfo}, builder: builder);
}

class PlayMusicInfoBuilder extends StatelessWidget {
  final JsonBuilder builder;
  const PlayMusicInfoBuilder({super.key, required this.builder});
  @override
  Widget build(BuildContext context) =>
      EventValueBuilder<Map<String, dynamic>>(event: stateEvent, eventName: 'playMusicInfoChanged', getValue: () => playerState.playMusicInfo, builder: builder);
}

class StatusTextBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, String text) builder;
  const StatusTextBuilder({super.key, required this.builder});
  @override
  Widget build(BuildContext context) =>
      EventValueBuilder<String>(event: stateEvent, eventName: 'playStateTextChanged', getValue: () => playerState.statusText, builder: builder);
}

class IsPlayBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, bool isPlay) builder;
  const IsPlayBuilder({super.key, required this.builder});
  @override
  Widget build(BuildContext context) =>
      EventValueBuilder<bool>(event: stateEvent, eventName: 'playStateChanged', getValue: () => playerState.isPlay, builder: builder);
}

class TempPlayListBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, List<Map<String, dynamic>> list) builder;
  const TempPlayListBuilder({super.key, required this.builder});
  @override
  Widget build(BuildContext context) => EventValueBuilder<List<Map<String, dynamic>>>(
      event: stateEvent, eventName: 'playTempPlayListChanged', getValue: () => [...playerState.tempPlayList], builder: builder);
}

/// useProgress(autoUpdate)
class ProgressBuilder extends StatefulWidget {
  final bool autoUpdate;
  final JsonBuilder builder;
  const ProgressBuilder({super.key, this.autoUpdate = true, required this.builder});
  @override
  State<ProgressBuilder> createState() => _ProgressBuilderState();
}

class _ProgressBuilderState extends State<ProgressBuilder> {
  Map<String, dynamic> value = {...playerState.progress};
  bool _listening = false;

  void _handleUpdate(dynamic progress) {
    if (!mounted || !isActive()) return;
    setState(() => value = Map<String, dynamic>.from(progress as Map));
  }

  void _sync() {
    if (widget.autoUpdate && !_listening) {
      _listening = true;
      value = {...playerState.progress};
      stateEvent.on('playProgressChanged', _handleUpdate);
    } else if (!widget.autoUpdate && _listening) {
      _listening = false;
      stateEvent.off('playProgressChanged', _handleUpdate);
    }
  }

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant ProgressBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    if (_listening) stateEvent.off('playProgressChanged', _handleUpdate);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, value);
}
