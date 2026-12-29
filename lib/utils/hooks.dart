import 'package:flutter/widgets.dart';

import '../event/event.dart';

/// 监听 [event] 上的 [eventName]，事件触发时用 [getValue] 重新取值并重建（替代原版 useState + event.on 的 hook）。
/// 事件参数被忽略，值总是从 [getValue] 读取；挂载时取一次初值，卸载时自动取消监听。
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
