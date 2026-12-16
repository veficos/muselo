import '../../config/global_data.dart';

class ProgressInfo {
  int total;
  int current;
  ProgressInfo({this.total = 0, this.current = 0});
  ProgressInfo copy() => ProgressInfo(total: total, current: current);
}

/// VersionInfo: {version, desc, history?: [{version, desc}]}
typedef VersionInfo = Map<String, dynamic>;

class VersionInfoState {
  String version;
  VersionInfo? newVersion;
  bool isUnknown;
  bool isLatest;

  /// Muselo.UpdateStatus: 'unchecked' | 'downloaded' | 'downloading' | 'error' | 'checking' | 'idle'
  /// （'unchecked'：本次运行还没有检查过更新，例如自动检查更新已关闭）
  String status;
  VersionInfoState({
    this.version = appVersionName,
    this.newVersion,
    this.isUnknown = false,
    this.isLatest = false,
    this.status = 'unchecked',
  });
  VersionInfoState copy() => VersionInfoState(
      version: version, newVersion: newVersion, isUnknown: isUnknown, isLatest: isLatest, status: status);
}

class VersionState {
  bool showModal = false;
  final VersionInfoState versionInfo = VersionInfoState();
  String? ignoreVersion;
  final ProgressInfo progress = ProgressInfo();
}

final versionState = VersionState();
