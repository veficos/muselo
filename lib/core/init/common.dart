import '../../components/common/image_background.dart';
import '../../config/legacy_values.dart' show legacyTruthy;
import '../../event/state_event.dart';
import '../../store/player/state.dart';
import '../common.dart';

// 启动时初始化与播放相关的公共状态：开启「动态背景」时，用当前歌曲封面作为应用背景图。

String? _formatUri(String? url) => url;

/// 根据当前歌曲封面与 `theme.dynamicBg` 设置背景图，并监听歌曲切换与设置变化持续更新。
Future<void> initCommonState(Map<String, dynamic> setting) async {
  String? pic = playerState.musicInfo['pic'] as String?;
  var isDynamicBg = legacyTruthy(setting['theme.dynamicBg']);

  void handleUpdatePic(String pic) {
    if (pic.isEmpty) return;
    final picUrl = _formatUri(pic)!;
    // 先预加载图片，加载完成后若歌曲没换且仍开启动态背景才切换，避免闪烁和错图
    prefetch(picUrl).then((_) {
      if (pic != playerState.musicInfo['pic'] || !isDynamicBg) return;
      setBgPic(picUrl);
    }).catchError((_) {});
  }

  void handlePicUpdate([dynamic _]) {
    final p = playerState.musicInfo['pic'] as String?;
    if (p != null && p.isNotEmpty && p != playerState.loadErrorPicUrl) {
      pic = p;
      if (!isDynamicBg) return;
      handleUpdatePic(p);
    }
  }

  void handleConfigUpdate(List<String> keys, Map<String, dynamic> setting) {
    if (!keys.contains('theme.dynamicBg')) return;
    isDynamicBg = legacyTruthy(setting['theme.dynamicBg']);
    if (isDynamicBg) {
      if (pic != null) handleUpdatePic(pic!);
    } else {
      setBgPic(null);
    }
  }

  handlePicUpdate();
  stateEvent.on('playerMusicInfoChanged', handlePicUpdate);
  stateEvent.on('configUpdated', handleConfigUpdate);
}
