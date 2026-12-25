import '../../config/global_data.dart';

/// 下载进度（字节数）。
class ProgressInfo {
  int total;
  int current;
  ProgressInfo({this.total = 0, this.current = 0});
  ProgressInfo copy() => ProgressInfo(total: total, current: current);
}

/// 版本描述：{version, desc, history?: [{version, desc}]}。
typedef VersionInfo = Map<String, dynamic>;

/// 当前版本与更新检查结果。
class VersionInfoState {
  String version;
  VersionInfo? newVersion;
  bool isUnknown;
  bool isLatest;

  /// 更新状态：'unchecked' | 'downloaded' | 'downloading' | 'error' | 'checking' | 'idle'。
  /// 'unchecked' 表示本次运行尚未检查过更新（例如关闭了自动检查）。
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

/// 版本更新模块的全局状态。
class VersionState {
  bool showModal = false;
  final VersionInfoState versionInfo = VersionInfoState();
  String? ignoreVersion;
  final ProgressInfo progress = ProgressInfo();
}

final versionState = VersionState();
