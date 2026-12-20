import 'package:flutter/widgets.dart';

import '../../utils/hooks.dart';
import 'event.dart';
import 'state.dart';

/// useStatus：音乐源脚本的初始化状态。
class UserApiStatusBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, UserApiStatus status) builder;
  const UserApiStatusBuilder({super.key, required this.builder});
  @override
  Widget build(BuildContext context) =>
      EventValueBuilder<UserApiStatus>(event: event, eventName: 'status_changed', getValue: () => state.status.copy(), builder: builder);
}

/// 全部音频源脚本的初始化状态：脚本 id → 状态。
class UserApiAudioStatusBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, Map<String, UserApiStatus> statuses) builder;
  const UserApiAudioStatusBuilder({super.key, required this.builder});
  @override
  Widget build(BuildContext context) => EventValueBuilder<Map<String, UserApiStatus>>(
      event: event,
      eventName: userApiStatusEventName('audio'),
      getValue: () => {for (final e in state.audioStatuses.entries) e.key: e.value.copy()},
      builder: builder);
}

/// useUserApiList
class UserApiListBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, List<Map<String, dynamic>> list) builder;
  const UserApiListBuilder({super.key, required this.builder});
  @override
  Widget build(BuildContext context) => EventValueBuilder<List<Map<String, dynamic>>>(
      event: event, eventName: 'list_changed', getValue: () => [...state.list], builder: builder);
}
