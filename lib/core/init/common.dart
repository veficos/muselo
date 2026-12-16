import '../../components/common/image_background.dart';
import '../../config/legacy_values.dart' show legacyTruthy;
import '../../event/state_event.dart';
import '../../store/player/state.dart';
import '../common.dart';

String? _formatUri(String? url) => url;

Future<void> initCommonState(Map<String, dynamic> setting) async {
  String? pic = playerState.musicInfo['pic'] as String?;
  var isDynamicBg = legacyTruthy(setting['theme.dynamicBg']);

  void handleUpdatePic(String pic) {
    if (pic.isEmpty) return;
    final picUrl = _formatUri(pic)!;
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
