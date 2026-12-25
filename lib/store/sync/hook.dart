import 'package:flutter/widgets.dart';

import '../../event/state_event.dart';
import '../../utils/hooks.dart';
import 'state.dart';

/// 监听 `syncStatusUpdated` 事件，用最新同步状态重建 [builder]。
class SyncStatusBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, SyncStatus status) builder;
  const SyncStatusBuilder({super.key, required this.builder});

  @override
  Widget build(BuildContext context) =>
      EventValueBuilder<SyncStatus>(event: stateEvent, eventName: 'syncStatusUpdated', getValue: () => state.status.copy(), builder: builder);
}
