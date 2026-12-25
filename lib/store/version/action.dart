import '../../event/state_event.dart';
import 'state.dart';

/// 局部更新版本信息并广播 `versionInfoUpdated`；未传的参数保持不变。
/// [newVersion] 用哨兵默认值区分「未传」与「显式传 null（清空）」。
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

/// 设置用户选择忽略的版本并广播。
void setIgnoreVersion(String? version) {
  versionState.ignoreVersion = version;
  stateEvent.versionInfoIgnoreVersionUpdated(version);
}

/// 更新新版本下载进度并广播。
void setProgress(int total, int current) {
  if (versionState.progress.total != total) versionState.progress.total = total;
  versionState.progress.current = current;
  stateEvent.versionDownloadProgressUpdated(versionState.progress.copy());
}

void setVisibleModal(bool visible) {
  if (versionState.showModal == visible) return;
  versionState.showModal = visible;
}
