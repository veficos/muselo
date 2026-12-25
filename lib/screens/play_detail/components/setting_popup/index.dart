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

/// 播放详情页的「播放设置」弹窗：播放（音量、速率）与歌词（字号、对齐、拖动调进度）两组。
/// 首次 [SettingPopupState.show] 时才构建内容。
class SettingPopup extends StatefulWidget {
  /// 'vertical' 或 'horizontal'，决定歌词字号调整的是哪套布局的设置。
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

  /// 打开弹窗；首次打开先挂载弹窗组件，等它挂载后的下一帧再执行显示动画。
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
