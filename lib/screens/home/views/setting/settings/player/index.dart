import 'package:flutter/widgets.dart';

import '../../../../../../lang/i18n.dart';
import '../../../../../../utils/platform_features.dart';
import '../../components/section.dart';
import 'equalizer.dart';
import 'is_auto_clean_played_list.dart';
import 'is_enable_audio_offload.dart';
import 'is_handle_audio_focus.dart';
import 'is_s2_t.dart';
import 'is_save_play_time.dart';
import 'is_show_bluetooth_full_lyric.dart';
import 'is_show_bluetooth_lyric.dart';
import 'is_show_lyric_roma.dart';
import 'is_show_lyric_translation.dart';
import 'is_show_notification_image.dart';
import 'play_high_quality.dart';

/// 设置 › 播放：音质、均衡器、播放行为、（Android）音频、正在播放信息、歌词。缓存上限在「存储空间」。
class Player extends StatelessWidget {
  const Player({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      const PlayHighQuality(),
      Section(title: '', children: const [EqualizerRow()]),
      Section(title: '', children: const [IsSavePlayTime(), IsAutoCleanPlayedList()]),
      if (showsAndroidOnlySettings)
        Section(title: context.t('setting_play_group_audio'), children: const [IsHandleAudioFocus(), IsEnableAudioOffload()]),
      Section(title: context.t('setting_play_group_now_playing'), children: [
        IsShowNotificationImage(),
        const IsShowBluetoothLyric(),
        const IsShowBluetoothFullLyric(),
      ]),
      Section(title: context.t('setting_play_group_lyric'), children: const [IsShowLyricTranslation(), IsShowLyricRoma(), IsS2T()]),
    ]);
  }
}
