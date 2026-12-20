import 'package:flutter/widgets.dart';

import '../../../../../../lang/i18n.dart';
import '../../../../../../utils/platform_features.dart';
import '../../components/section.dart';
import '../theme/index.dart';
import 'close_action.dart';
import 'font_size.dart';
import 'is_allow_progress_bar_seek.dart';
import 'is_always_keep_statusbar_height.dart';
import 'is_auto_hide_play_bar.dart';
import 'is_haptics.dart';
import 'is_home_page_scroll.dart';
import 'is_show_back_btn.dart';
import 'is_startup_auto_play.dart';
import 'is_startup_push_play_detail_screen.dart';
import 'is_use_system_file_selector.dart';
import 'language.dart';
import 'share_type.dart';
import 'source.dart';

class Basic extends StatelessWidget {
  const Basic({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Section(title: context.t('setting_basic_group_startup'), children: const [IsStartupAutoPlay(), IsStartupPushPlayDetailScreen()]),
      // 键盘弹出隐藏播放栏、竖屏首页横滑、拖动迷你播放器调进度：都是手机触屏布局的选项，桌面版没有
      if (showsTouchLayoutSettings)
        Section(title: context.t('setting_basic_group_home'), children: const [IsAutoHidePlayBar(), IsHomePageScroll(), IsAllowProgressBarSeek()]),
      // 返回桌面、系统文件选择器、状态栏高度只在 Android 上有意义
      if (showsAndroidOnlySettings)
        Section(title: context.t('setting_basic_group_system'), children: const [IsShowBackBtn(), IsUseSystemFileSelector(), IsAlwaysKeepStatusbarHeight()]),
      Section(title: '', children: const [Language()]),
      Section(title: '', children: const [ShareType()]),
      // 触感反馈开关：桌面没有触感，不显示
      if (!isDesktopPlatform) Section(title: '', children: const [IsHaptics()]),
      if (isDesktopPlatform) Section(title: '', children: const [CloseAction()]),
    ]);
  }
}

class Appearance extends StatelessWidget {
  const Appearance({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      const Theme(),
      const FontSize(),
    ]);
  }
}

class SourceSettings extends StatelessWidget {
  /// `music` 为音乐源页，`audio` 为音频源页（Bilibili、听友FM 等）。
  final String kind;
  const SourceSettings({super.key, this.kind = 'music'});

  @override
  Widget build(BuildContext context) => Source(key: ValueKey(kind), kind: kind);
}
