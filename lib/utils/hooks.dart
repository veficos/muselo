import 'package:flutter/widgets.dart';

import '../event/event.dart';

/// 监听 event 中的某个事件，并用 [getValue] 取值重建（对应 useXxx hooks：useState + event.on）
/// 例：EventValueBuilder(event: stateEvent, eventName: 'playerMusicInfoChanged', getValue: () => playerState.musicInfo, builder: ...)
class EventValueBuilder<T> extends StatefulWidget {
  final Event event;
  final String eventName;
  final T Function() getValue;
  final Widget Function(BuildContext context, T value) builder;
  const EventValueBuilder({super.key, required this.event, required this.eventName, required this.getValue, required this.builder});

  @override
  State<EventValueBuilder<T>> createState() => _EventValueBuilderState<T>();
}

class _EventValueBuilderState<T> extends State<EventValueBuilder<T>> {
  late T value;
  late final Function _listener = _makeListener();

  Function _makeListener() => ([dynamic a, dynamic b, dynamic c, dynamic d]) {
        if (!mounted) return;
        setState(() => value = widget.getValue());
      };

  @override
  void initState() {
    super.initState();
    value = widget.getValue();
    widget.event.on(widget.eventName, _listener);
  }

  @override
  void dispose() {
    widget.event.off(widget.eventName, _listener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, value);
}
