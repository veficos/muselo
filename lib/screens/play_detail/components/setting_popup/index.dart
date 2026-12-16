import 'package:flutter/widgets.dart';

import '../../../../components/common/popup.dart';
import '../../../../components/ios/ios_list.dart';
import '../../../../utils/pixel_ratio.dart';
import '../../../../lang/i18n.dart';
import 'settings/setting_lrc_align.dart';
import 'settings/setting_lrc_font_size.dart';
import 'settings/setting_lyric_progress.dart';
import 'settings/setting_playback_rate.dart';
import 'settings/setting_volume.dart';
import '../../../../utils/frame.dart';

class SettingPopup extends StatefulWidget {
  /// 'vertical' | 'horizontal'
  final String direction;
  final String position;
  final VoidCallback? onHide;
  const SettingPopup({super.key, required this.direction, this.position = 'bottom', this.onHide});
  @override
  State<SettingPopup> createState() => SettingPopupState();
}

double get _inset => scaleSizeW(12);

class SettingPopupState extends State<SettingPopup> {
  bool _visible = false;
  final _popupKey = GlobalKey<MuseloPopupState>();

  void show() {
    if (_visible) {
      _popupKey.currentState?.setVisible(true);
    } else {
      setState(() => _visible = true);
      requestAnimationFrameWhenMounted(_popupKey, () => _popupKey.currentState?.setVisible(true));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();
    return MuseloPopup(
      key: _popupKey,
      title: context.t('play_detail_setting_title'),
      position: widget.position,
      onHide: widget.onHide,
      // iOS 分组列表：播放（音量、速率）与歌词（字号、对齐、拖拽调进度）两组卡片。
      child: SingleChildScrollView(
        padding: EdgeInsets.only(top: scaleSizeH(4)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            IosSection(
              header: context.t('play_detail_setting_group_playback'),
              inset: _inset,
              margin: EdgeInsets.only(bottom: scaleSizeH(18)),
              children: const [SettingVolume(), SettingPlaybackRate()],
            ),
            IosSection(
              header: context.t('play_detail_setting_group_lyric'),
              inset: _inset,
              margin: EdgeInsets.only(bottom: scaleSizeH(6)),
              children: [
                SettingLrcFontSize(direction: widget.direction),
                const SettingLrcAlign(),
                const SettingLyricProgress(),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
