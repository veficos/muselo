import '../../config/legacy_values.dart';

import '../common.dart' show updateSetting;

/// 设置中已不再提供「数据同步」入口：为避免同步在无法关闭的情况下于后台运行，
/// 启动时若发现以前开启过同步，直接关闭而不再连接服务器（同步代码保留，恢复入口时改回即可）。
Future<void> initSync(Map<String, dynamic> setting) async {
  if (!legacyTruthy(setting['sync.enable'])) return;
  updateSetting({'sync.enable': false});
}
