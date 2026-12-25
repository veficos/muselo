import '../lang/i18n.dart';
import '../store/setting/state.dart';
import '../utils/platform_features.dart';
import '../navigation/navigation.dart' as navigation;
import '../store/version/action.dart' as version_actions;
import '../store/version/state.dart';
import '../utils/data.dart';
import '../utils/index.dart';
import '../utils/tools.dart';
import '../utils/version.dart';

/// 打开版本更新弹窗；未配置更新地址或已打开时忽略。
void showModal() {
  if (!isUpdateConfigured) return;
  if (versionState.showModal) return;
  version_actions.setVisibleModal(true);
  navigation.showVersionModal();
}

/// 关闭版本更新弹窗。[componentId] 不再使用，仅为兼容旧调用保留；弹窗由 navigation.dismissVersionModal 关闭。
void hideModal([String? componentId]) {
  if (!versionState.showModal) return;
  version_actions.setVisibleModal(false);
  navigation.dismissVersionModal();
}

/// 是否在启动时自动检查更新并提示（设置 › Muselo › 自动检查更新，默认关闭）。
bool get autoCheckUpdateEnabled => settingState.setting['common.checkUpdate'] == true;

bool _checking = false;

/// 检查更新；同一时刻只进行一次，正在下载或已下载新版本时跳过。
///
/// 自动检查（[manual] 为 false）只在开启「自动检查更新」时进行：发现新版本就弹窗（用户忽略过的版本不弹），
/// 获取失败时每 7 天最多提示一次。手动检查（设置里的「立即检查更新」）总会进行并直接告知结果：
/// 有新版本打开更新窗口，否则用 toast 说明已是最新或检查失败。
Future<void> checkUpdate({bool manual = false}) async {
  if (!isUpdateConfigured || _checking) return;
  if (!manual && !autoCheckUpdateEnabled) return;
  final status = versionState.versionInfo.status;
  if (status == 'downloading' || status == 'downloaded') return;
  _checking = true;
  try {
    await _checkUpdate(manual);
  } finally {
    _checking = false;
  }
}

Future<void> _checkUpdate(bool manual) async {
  version_actions.setVersionInfo(status: 'checking');
  final versionInfo = versionState.versionInfo.copy();
  try {
    final info = await getVersionInfo();
    versionInfo.newVersion = {'version': info['version'], 'desc': info['desc'] ?? '', 'history': info['history'] ?? []};
  } catch (_) {
    versionInfo.newVersion = {'version': '0.0.0', 'desc': '', 'history': []};
  }
  // 每次都重新判定各标志：手动检查可能紧跟在上一次结果之后，不能沿用旧状态。
  // 取版本信息失败时以 0.0.0 作为未知标记。
  if (versionInfo.newVersion!['version'] == '0.0.0') {
    versionInfo.isUnknown = true;
    versionInfo.isLatest = false;
    versionInfo.status = 'error';
  } else {
    versionInfo.status = 'idle';
    versionInfo.isUnknown = false;
    versionInfo.isLatest = compareVer(versionInfo.version, versionInfo.newVersion!['version'].toString()) != -1;
  }

  version_actions.setVersionInfo(
    version: versionInfo.version,
    newVersion: versionInfo.newVersion,
    isUnknown: versionInfo.isUnknown,
    isLatest: versionInfo.isLatest,
    status: versionInfo.status,
  );

  if (manual) {
    if (versionInfo.isLatest) {
      toast(i18n.t('version_tip_latest'));
    } else if (versionInfo.isUnknown) {
      toast(i18n.t('version_tip_unknown'));
    } else {
      showModal();
    }
    return;
  }

  if (!versionInfo.isLatest) {
    if (versionInfo.isUnknown) {
      final time = await getIgnoreVersionFailTipTime() ?? 0;
      if (DateTime.now().millisecondsSinceEpoch - time < 7 * 86400000) return;
      saveIgnoreVersionFailTipTime(DateTime.now().millisecondsSinceEpoch);
      toast(i18n.t('version_tip_unknown'));
    } else if (versionInfo.newVersion!['version'] != await getIgnoreVersion()) {
      showModal();
    }
  }
}

/// 后台下载新版本并更新进度和状态（downloading → downloaded / error）；仅支持应用内更新的平台有效。
void downloadUpdate() {
  if (!isUpdateConfigured || !supportsInAppUpdate) return;
  version_actions.setVersionInfo(status: 'downloading');
  version_actions.setProgress(0, 0);
  downloadNewVersion(versionState.versionInfo.newVersion!['version'].toString(), (total, current) {
    version_actions.setProgress(total, current);
  }).then((_) {
    version_actions.setVersionInfo(status: 'downloaded');
  }).catchError((_) {
    version_actions.setVersionInfo(status: 'error');
  });
}

/// 设置（或用 null 清除）忽略提醒的版本，并持久化。
void setIgnoreVersion(String? version) {
  version_actions.setIgnoreVersion(version);
  saveIgnoreVersion(version);
}
