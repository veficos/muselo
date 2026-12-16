import '../../event/state_event.dart';
import 'state.dart';

void setVersionInfo({
  String? version,
  Object? newVersion = _unset,
  bool? isUnknown,
  bool? isLatest,
  String? status,
}) {
  final s = versionState.versionInfo;
  if (version != null) s.version = version;
  if (newVersion != _unset) s.newVersion = newVersion as VersionInfo?;
  if (isUnknown != null) s.isUnknown = isUnknown;
  if (isLatest != null) s.isLatest = isLatest;
  if (status != null) s.status = status;
  stateEvent.versionInfoUpdated(s.copy());
}

const _unset = Object();

void setIgnoreVersion(String? version) {
  versionState.ignoreVersion = version;
  stateEvent.versionInfoIgnoreVersionUpdated(version);
}

void setProgress(int total, int current) {
  if (versionState.progress.total != total) versionState.progress.total = total;
  versionState.progress.current = current;
  stateEvent.versionDownloadProgressUpdated(versionState.progress.copy());
}

void setVisibleModal(bool visible) {
  if (versionState.showModal == visible) return;
  versionState.showModal = visible;
}
