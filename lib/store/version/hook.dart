import 'package:flutter/widgets.dart';

import '../../event/state_event.dart';
import '../../utils/hooks.dart';
import 'state.dart';

/// useVersionInfo
class VersionInfoBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, VersionInfoState info) builder;
  const VersionInfoBuilder({super.key, required this.builder});
  @override
  Widget build(BuildContext context) =>
      EventValueBuilder<VersionInfoState>(event: stateEvent, eventName: 'versionInfoUpdated', getValue: () => versionState.versionInfo.copy(), builder: builder);
}

/// useVersionDownloadProgressUpdated
class VersionDownloadProgressBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, ProgressInfo progress) builder;
  const VersionDownloadProgressBuilder({super.key, required this.builder});
  @override
  Widget build(BuildContext context) => EventValueBuilder<ProgressInfo>(
      event: stateEvent, eventName: 'versionDownloadProgressUpdated', getValue: () => versionState.progress.copy(), builder: builder);
}

/// useVersionInfoIgnoreVersionUpdated
class VersionIgnoreBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, String? version) builder;
  const VersionIgnoreBuilder({super.key, required this.builder});
  @override
  Widget build(BuildContext context) =>
      EventValueBuilder<String?>(event: stateEvent, eventName: 'versionInfoIgnoreVersionUpdated', getValue: () => versionState.ignoreVersion, builder: builder);
}
