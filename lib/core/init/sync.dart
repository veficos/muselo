import '../../config/legacy_values.dart';

import '../common.dart' show updateSetting;

/// 启动时处理数据同步设置。
///
/// 设置里已不再提供「数据同步」入口，为免同步在用户无法关闭的情况下于后台运行，发现以前开启过就直接关掉，
/// 不再连接服务器。同步代码仍保留，恢复入口时改回这里即可。
Future<void> initSync(Map<String, dynamic> setting) async {
  if (!legacyTruthy(setting['sync.enable'])) return;
  updateSetting({'sync.enable': false});
}
