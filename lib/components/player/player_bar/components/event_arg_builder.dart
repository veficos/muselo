import 'package:flutter/widgets.dart';

import '../../../../event/event.dart';

/// 订阅 [event] 上名为 [eventName] 的事件，用事件的第一个参数作为当前值重建 [builder]。
///
/// 初始值取自 [initialValue]；[enabled] 由 false 变为 true 时也会重新取一次，以补上停用期间错过的更新。
class EventArgBuilder<T> extends StatefulWidget {
  final Event event;
  final String eventName;
  final T Function() initialValue;
  final Widget Function(BuildContext context, T value) builder;

  /// 是否接收更新（对应旧版 useProgress 的 autoUpdate 参数）；为 false 时忽略事件。
  final bool enabled;
  /// 额外的过滤条件；返回 false 时忽略本次事件。
  final bool Function()? shouldUpdate;
  const EventArgBuilder({super.key, required this.event, required this.eventName, required this.initialValue, required this.builder, this.enabled = true, this.shouldUpdate});
  @override
  State<EventArgBuilder<T>> createState() => _EventArgBuilderState<T>();
}

class _EventArgBuilderState<T> extends State<EventArgBuilder<T>> {
  late T value = widget.initialValue();
  late final Function _listener = ([dynamic a, dynamic b, dynamic c, dynamic d]) {
    if (!mounted || !widget.enabled) return;
    if (widget.shouldUpdate != null && !widget.shouldUpdate!()) return;
    setState(() => value = a as T);
  };

  @override
  void initState() {
    super.initState();
    widget.event.on(widget.eventName, _listener);
  }

  @override
  void didUpdateWidget(covariant EventArgBuilder<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.enabled && !oldWidget.enabled) value = widget.initialValue();
  }

  @override
  void dispose() {
    widget.event.off(widget.eventName, _listener);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, value);
}
