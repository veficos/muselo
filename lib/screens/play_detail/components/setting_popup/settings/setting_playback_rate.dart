import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../../../../components/common/button.dart';
import '../../../../../components/common/text.dart';
import '../../../../../components/ios/ios_theme.dart';
import '../../../../../config/legacy_values.dart' show legacyNumber, legacyPrimitiveEqual;
import '../../../../../core/common.dart';
import '../../../../../core/lyric.dart' as lyric show setPlaybackRate;
import '../../../../../lang/i18n.dart';
import '../../../../../plugins/player/index.dart' show setPlaybackRate, updateMetaData;
import '../../../../../store/player/state.dart';
import '../../../../../store/setting/state.dart';
import '../../../../../theme/theme.dart';
import '../../../../../utils/pixel_ratio.dart';
import 'setting_slider.dart';

// 滑块以百分比表示倍速：60–200 对应 0.60x–2.00x，设置中存储的是倍数本身。
const _minValue = 60.0;
const _maxValue = 200.0;

/// 播放速率滑块。拖动中实时改变播放速率，松手后再同步歌词速率、媒体元数据并写入设置。
class SettingPlaybackRate extends StatefulWidget {
  const SettingPlaybackRate({super.key});
  @override
  State<SettingPlaybackRate> createState() => _SettingPlaybackRateState();
}

class _SettingPlaybackRateState extends State<SettingPlaybackRate> {
  final _sliderKey = GlobalKey<SettingSliderRowState>();

  void _handleReset() {
    if (legacyPrimitiveEqual(settingState.setting['player.playbackRate'], 1)) return;
    _sliderKey.currentState?.setSliderValue(100);
    setPlaybackRate(1).then((_) {
      updateMetaData(playerState.musicInfo, playerState.isPlay, true);
      lyric.setPlaybackRate(1);
    });
    updateSetting({'player.playbackRate': 1});
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return SettingSliderRow(
      key: _sliderKey,
      settingKey: 'player.playbackRate',
      title: context.t('play_detail_setting_playback_rate'),
      toSliderValue: (v) => (legacyNumber(v) * 100).truncateToDouble(),
      formatLabel: (v) => '${(v / 100).toStringAsFixed(2)}x',
      min: _minValue,
      max: _maxValue,
      step: 1,
      minIcon: const Icon(CupertinoIcons.tortoise_fill),
      maxIcon: const Icon(CupertinoIcons.hare_fill),
      // 只有不是 1.00x 时才显示「重置」。
      accessory: (v) => v.round() == 100
          ? const SizedBox.shrink()
          : MuseloTouchableOpacity(
              activeOpacity: 0.5,
              onPress: _handleReset,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: scaleSizeW(8), vertical: scaleSizeH(2)),
                child: MuseloText(
                  context.t('play_detail_setting_playback_rate_reset'),
                  size: IosType.ptSubhead,
                  color: IosColors.tint(theme),
                ),
              ),
            ),
      onValueChange: (value) {
        setPlaybackRate(double.parse((value.truncate() / 100).toStringAsFixed(2)));
      },
      onSlidingComplete: (value, playbackRate) {
        final v = value.truncate();
        final rate = v / 100;
        lyric.setPlaybackRate(rate);
        updateMetaData(playerState.musicInfo, playerState.isPlay, true);
        if (playbackRate == v) return;
        updateSetting({'player.playbackRate': rate});
      },
    );
  }
}
