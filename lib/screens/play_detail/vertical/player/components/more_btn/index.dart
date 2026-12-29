import 'package:flutter/widgets.dart';

import '../../../../../../components/player/route_picker.dart';
import '../../../../../../theme/theme.dart';
import '../../../../../../theme/tokens/tokens.dart';

import '../../../../../../utils/platform_features.dart';

import '../../../../components/btn_actions.dart' as actions;
import 'btn.dart';

/// 竖屏底部功能按钮行：桌面歌词 / 音频输出（按平台）、均衡器（开启时）、添加到歌单、播放模式、评论、播放队列。
class MoreBtn extends StatelessWidget {
  const MoreBtn({super.key});
  @override
  Widget build(BuildContext context) => actions.EqualizerVisibility(
        builder: (context, equalizer) => SizedBox(
          width: double.infinity,
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, crossAxisAlignment: CrossAxisAlignment.center, children: [
            if (supportsDesktopLyric) const actions.DesktopLyricBtn(btn: Btn.build_),
            // iOS 的音频输出（AirPlay）选择器占用桌面歌词按钮的位置，两者按平台二选一。
            if (supportsRoutePicker) RoutePickerButton(color: context.theme.tokens.labelSecondary, activeColor: context.theme.tokens.accent),
            // 均衡器开启后才显示，用于切换脚本与预设。
            if (equalizer) const actions.EqualizerBtn(btn: Btn.build_),
            const actions.MusicAddBtn(btn: Btn.build_),
            const actions.PlayModeBtn(btn: Btn.build_),
            const actions.CommentBtn(btn: Btn.build_),
            const actions.PlayQueueBtn(btn: Btn.build_),
          ]),
        ),
      );
}
