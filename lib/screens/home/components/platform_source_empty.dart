import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../../components/glass/chrome_inset.dart';
import '../../../components/ios/ios_nav_bar.dart' show IosBarTextButton;
import '../../../components/ios/ios_prominent_button.dart';
import '../../../components/ios/ios_states.dart';
import '../../../components/ios/ios_tab_header.dart';
import '../../../config/global_data.dart' show muselo;
import '../../../core/common.dart' show setNavActiveId;
import '../../../core/platform_availability.dart' show needsPlatformSource, platformSourceInstalled;
import '../../../core/source_repo.dart' show officialSourceRepoSubscribed, sourceRepoList;
import '../../../desktop/shell/settings_window.dart' show openDesktopSettings;
import '../../../event/app_event.dart';
import '../../../lang/i18n.dart';
import '../../../navigation/navigation.dart' show currentStackId, pushSourceRepoGuideScreen;
import '../../../theme/tokens/tokens.dart';
import '../../source_manage/adapters.dart' show SourceKind;
import '../views/setting/settings/sources.dart' show sourceManageKind;
import '../../../utils/platform_features.dart' show isDesktopPlatform;

/// 打开「设置 › 源管理」并选中平台源。
///
/// PC 上设置是独立的浮窗；手机上设置是一个标签页，切过去并推入源管理分页。
void openPlatformSourceSetting() {
  sourceManageKind.value = SourceKind.platform;
  if (isDesktopPlatform) {
    openDesktopSettings('sources');
    return;
  }
  // 横屏的设置页（左侧分页列表）在创建时读取 settingActiveId；竖屏的设置页则响应 openSettingScreen 事件。
  muselo.settingActiveId = 'sources';
  appEvent.openSettingScreen('sources');
  setNavActiveId('nav_setting');
  // 横屏时竖屏设置页不会来取这个待处理请求，1 秒后清掉，免得之后旋转到竖屏时莫名推入源管理分页。
  Timer(const Duration(seconds: 1), () => appEvent.pendingSettingScreen = null);
}

/// 依赖平台源的一级页面（首页歌单、排行榜、搜索）的外壳：没有平台源时用「还没有平台源」的空状态代替页面。
///
/// 标签本身保留：按 HIG 标签栏规范，内容不可用时不隐藏标签，而是在页面里说明原因并给出操作。
/// 平台源或源仓库增删（[platformSourceInstalled]、[muselo.platformRevision]、[sourceRepoList]）时立即切换，不用重启。
class PlatformSourceGate extends StatelessWidget {
  /// 导航 id，同时用作空状态顶部大标题的文案 key。
  final String navId;
  final Widget child;
  const PlatformSourceGate({super.key, required this.navId, required this.child});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([platformSourceInstalled, muselo.platformRevision, sourceRepoList]),
        builder: (context, _) => needsPlatformSource(navId) ? _NoPlatformSource(navId: navId) : child,
      );
}

class _NoPlatformSource extends StatelessWidget {
  final String navId;
  const _NoPlatformSource({required this.navId});

  @override
  Widget build(BuildContext context) {
    final title = context.t(navId);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // 与其他一级页面相同的大标题，让用户知道自己在哪个标签里。
      Padding(
        padding: EdgeInsets.only(top: MuseloSpace.xs),
        child: IosTabHeader(title: title, semanticLabel: title),
      ),
      // 内容在浮动底栏（迷你播放器和标签栏，见 ChromeInset）上方的区域里居中；横屏或大字号放不下时可以滚动，
      // 保证按钮不被底栏盖住。
      Expanded(
        child: LayoutBuilder(builder: (context, constraints) {
          final chrome = ChromeInset.bottomOf(context);
          return SingleChildScrollView(
            padding: EdgeInsets.only(bottom: chrome),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: (constraints.maxHeight - chrome).clamp(0.0, double.infinity)),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                IosEmptyState(
                  inline: true,
                  icon: CupertinoIcons.square_grid_2x2,
                  title: context.t('nav_no_platform_title'),
                  message: context.t('nav_no_platform_desc'),
                ),
                // 主要操作用实心的醒目按钮而不是空状态默认的文字按钮，宽度按文字收紧。
                // 还没订阅官方源仓库时，主要操作改为运行引导（一次带来平台源、音乐源等全部源），手动添加退为文字按钮。
                if (officialSourceRepoSubscribed)
                  IosProminentButton(context.t('nav_no_platform_action'), expand: false, onPress: openPlatformSourceSetting)
                else ...[
                  IosProminentButton(
                    context.t('nav_no_platform_official'),
                    expand: false,
                    onPress: () => pushSourceRepoGuideScreen(currentStackId),
                  ),
                  SizedBox(height: MuseloSpace.xs),
                  IosBarTextButton(context.t('nav_no_platform_action'), onPress: openPlatformSourceSetting),
                ],
                // 没有浮动底栏（PC）时底部多留些空间，让内容略往上提，视觉上居中。
                SizedBox(height: chrome > 0 ? MuseloSpace.md : MuseloSpace.xxl * 2),
              ]),
            ),
          );
        }),
      ),
    ]);
  }
}
