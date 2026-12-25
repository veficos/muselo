import 'package:flutter/widgets.dart';

import '../../../../../../core/common.dart';
import '../../../../../../core/desktop_lyric.dart';
import '../../../../../../core/player/play_info.dart';
import '../../../../../../lang/i18n.dart';
import '../../../../../../plugins/player/utils.dart';
import '../../../../../../store/player/state.dart';
import '../../../../../../store/setting/hook.dart';
import '../../../../../../utils/pixel_ratio.dart';
import '../../../../../../utils/tools.dart';
import '../../components/check_box_item.dart';

/// 「蓝牙歌词」开关：开关向系统 / 外部设备发送歌词文本。首次开启前先弹一次说明；
/// 关闭时恢复正在播放信息中正常的歌名 / 歌手 / 专辑。
class IsShowBluetoothLyric extends StatelessWidget {
  const IsShowBluetoothLyric({super.key});

  Future<void> _setShowBluetoothLyric(bool isShowBluetoothLyric) async {
    if (isShowBluetoothLyric) {
      await remoteLyricTip();
    }
    updateSetting({'player.isShowBluetoothLyric': isShowBluetoothLyric});
    showRemoteLyric(isShowBluetoothLyric);
    if (!isShowBluetoothLyric) {
      setLastLyric();
      updateNowPlayingTitles({
        'title': playerState.musicInfo['name'],
        'artist': playerState.musicInfo['singer'] ?? '',
        'album': playerState.musicInfo['album'] ?? '',
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SettingValueBuilder<bool>(
      settingKey: 'player.isShowBluetoothLyric',
      builder: (context, value) => Padding(
        padding: EdgeInsets.only(top: scaleSizeH(5)),
        child: CheckBoxItem(check: value, onChange: _setShowBluetoothLyric, label: context.t('setting_play_show_bluetooth_lyric')),
      ),
    );
  }
}
