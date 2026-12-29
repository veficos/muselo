import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../../../../../components/common/rich_text.dart';
import '../../../../../components/common/text_shadow.dart';
import '../../../../../components/ios/ios_list.dart';
import '../../../../../components/ios/ios_theme.dart';
import '../../../../../config/constant.dart' show ComponentIds;
import '../../../../../lang/i18n.dart';
import '../../../../../navigation/navigation.dart' as navigations;
import '../../../../../store/common/state.dart';
import '../../../../../theme/theme.dart';
import '../../../../../theme/tokens/tokens.dart';
import '../../../../../utils/pixel_ratio.dart';
import '../../../../../utils/tools.dart' show openUrl;
import '../../../../../utils/version.dart' show projectHomeUrl, projectIssuesUrl;
import '../components/section.dart';
import 'other/log.dart';

/// 设置 › 关于：一段说明（其中的 GitHub 与「许可协议」可点）、项目主页、许可协议入口、作者，以及「诊断」（日志开关）。
class About extends StatefulWidget {
  const About({super.key});
  @override
  State<About> createState() => _AboutState();
}

class _AboutState extends State<About> {
  late final _licenseTap = TapGestureRecognizer()..onTap = _openLicense;
  late final _issuesTap = TapGestureRecognizer()..onTap = _openIssues;

  void _openLicense() => navigations.pushLicenseScreen(commonState.componentIds[ComponentIds.home]);
  void _openIssues() => openUrl(projectIssuesUrl);

  @override
  void dispose() {
    _licenseTap.dispose();
    _issuesTap.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Section(
      title: context.t('setting_about'),
      children: [
        ValueListenableBuilder<bool>(
          valueListenable: textShadowNotifier,
          builder: (context, shadow, _) {
            final base = TextStyle(
              fontSize: setSpText(15),
              height: 1.5,
              color: theme.tokens.label,
              shadows: shadow
                  ? [Shadow(color: theme.tokens.textShadow, offset: const Offset(0.2, 0.2), blurRadius: 2)]
                  : null,
            );
            return Padding(
              padding: EdgeInsets.symmetric(horizontal: IosMetrics.rowInset, vertical: scaleSizeH(12)),
              child: MuseloRichText(TextSpan(style: base, children: [
                TextSpan(text: context.t('setting_about_desc_bold'), style: const TextStyle(fontWeight: FontWeight.w600)),
                TextSpan(text: context.t('setting_about_desc_issue_before')),
                TextSpan(text: 'GitHub', style: TextStyle(color: theme.tokens.accent), recognizer: _issuesTap),
                TextSpan(text: context.t('setting_about_desc_issue_after')),
                TextSpan(text: context.t('license_title'), style: TextStyle(color: theme.tokens.accent), recognizer: _licenseTap),
                TextSpan(text: context.t('setting_about_desc_end')),
              ])),
            );
          },
        ),
        IosRow(title: context.t('setting_about_project'), value: 'GitHub', chevron: true, onTap: () => openUrl(projectHomeUrl)),
        IosRow(title: context.t('license_title'), chevron: true, onTap: _openLicense),
        IosRow(title: context.t('setting_about_author'), value: '左懒'),
      ],
    ),
      const Log(),
    ]);
  }
}
