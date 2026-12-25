import 'package:flutter/widgets.dart';

import '../../../../../../core/common.dart';
import '../../../../../../lang/i18n.dart';
import '../../../../../../plugins/player/utils.dart';
import '../../../../../../store/player/state.dart';
import '../../../../../../store/setting/hook.dart';
import '../../../../../../utils/pixel_ratio.dart';
import '../../../../../../utils/tools.dart';
import '../../components/check_box_item.dart';

/// 「蓝牙歌词显示完整歌词」开关：首次开启前先弹一次说明；开启时若当前歌曲有歌词，立即推送到正在播放信息。
class IsShowBluetoothFullLyric extends StatelessWidget {
  const IsShowBluetoothFullLyric({super.key});

  Future<void> _setShowBluetoothFullLyric(bool isShowBluetoothFullLyric) async {
    if (isShowBluetoothFullLyric) await remoteLyricTip();
    updateSetting({'player.isShowBluetoothFullLyric': isShowBluetoothFullLyric});
    final lrc = playerState.musicInfo['lrc'];
    if (isShowBluetoothFullLyric && lrc != null && lrc.toString().isNotEmpty) {
      updateNowPlayingTitles({'lyric': lrc});
    }
  }

  @override
  Widget build(BuildContext context) {
    return SettingValueBuilder<bool>(
      settingKey: 'player.isShowBluetoothFullLyric',
      builder: (context, value) => Padding(
        padding: EdgeInsets.only(top: scaleSizeH(5)),
        child: CheckBoxItem(check: value, onChange: _setShowBluetoothFullLyric, label: context.t('setting_play_show_bluetooth_full_lyric')),
      ),
    );
  }
}
