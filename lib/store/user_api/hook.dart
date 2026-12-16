import 'package:flutter/widgets.dart';

import '../../utils/hooks.dart';
import 'event.dart';
import 'state.dart';

/// useStatus
class UserApiStatusBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, UserApiStatus status) builder;
  const UserApiStatusBuilder({super.key, required this.builder});
  @override
  Widget build(BuildContext context) =>
      EventValueBuilder<UserApiStatus>(event: event, eventName: 'status_changed', getValue: () => state.status.copy(), builder: builder);
}

/// useUserApiList
class UserApiListBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, List<Map<String, dynamic>> list) builder;
  const UserApiListBuilder({super.key, required this.builder});
  @override
  Widget build(BuildContext context) => EventValueBuilder<List<Map<String, dynamic>>>(
      event: event, eventName: 'list_changed', getValue: () => [...state.list], builder: builder);
}
