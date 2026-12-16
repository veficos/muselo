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

void showModal() {
  if (!isUpdateConfigured) return;
  if (versionState.showModal) return;
  version_actions.setVisibleModal(true);
  navigation.showVersionModal();
}

/// [componentId] 未使用，弹窗由 navigation.dismissVersionModal 关闭
void hideModal([String? componentId]) {
  if (!versionState.showModal) return;
  version_actions.setVisibleModal(false);
  navigation.dismissVersionModal();
}

/// 是否在启动时自动检查更新并提示（设置 › Muselo › 自动检查更新，默认关闭）。
bool get autoCheckUpdateEnabled => settingState.setting['common.checkUpdate'] == true;

bool _checking = false;

/// 检查更新。自动检查（[manual] 为 false）只在打开了「自动检查更新」时进行，发现新版本时弹窗
/// （已忽略的版本不弹），获取失败时每 7 天最多提示一次。手动检查（设置里的「立即检查更新」）
/// 总是进行，并直接告知结果：有新版本就打开更新窗口，否则用轻提示说明。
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
  // 每次检查都重新判定（手动检查可能在上一次结果之后再次进行）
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

void setIgnoreVersion(String? version) {
  version_actions.setIgnoreVersion(version);
  saveIgnoreVersion(version);
}
