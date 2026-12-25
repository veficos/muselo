import 'package:flutter/widgets.dart';

import '../../utils/hooks.dart';
import 'event.dart';
import 'state.dart';

/// 监听音乐源脚本的初始化状态。
class UserApiStatusBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, UserApiStatus status) builder;
  const UserApiStatusBuilder({super.key, required this.builder});
  @override
  Widget build(BuildContext context) =>
      EventValueBuilder<UserApiStatus>(event: event, eventName: 'status_changed', getValue: () => state.status.copy(), builder: builder);
}

/// 监听 [kind]（`audio` 或 `platform`）类全部脚本的初始化状态，以「脚本 id → 状态」副本交给 [builder]。
class UserApiScriptStatusBuilder extends StatelessWidget {
  final String kind;
  final Widget Function(BuildContext context, Map<String, UserApiStatus> statuses) builder;
  const UserApiScriptStatusBuilder({super.key, required this.kind, required this.builder});
  @override
  Widget build(BuildContext context) => EventValueBuilder<Map<String, UserApiStatus>>(
      key: ValueKey(kind),
      event: event,
      eventName: userApiStatusEventName(kind),
      getValue: () => {for (final e in (state.scriptStatuses[kind] ?? const <String, UserApiStatus>{}).entries) e.key: e.value.copy()},
      builder: builder);
}

/// 监听自定义源列表。
class UserApiListBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, List<Map<String, dynamic>> list) builder;
  const UserApiListBuilder({super.key, required this.builder});
  @override
  Widget build(BuildContext context) => EventValueBuilder<List<Map<String, dynamic>>>(
      event: event, eventName: 'list_changed', getValue: () => [...state.list], builder: builder);
}
