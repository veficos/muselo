import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../components/doc/doc_view.dart';
import '../../lang/i18n.dart';
import '../../navigation/navigation.dart' as navigations;
import 'content.dart';

/// 许可协议页（设置 › 关于 › 许可协议），以 [DocPage] 文档样式展示条款，
/// 正文来自 [content.dart]，页脚可打开 Apache License 2.0 原文。
class LicenseScreen extends StatelessWidget {
  final String componentId;
  const LicenseScreen({super.key, required this.componentId});

  @override
  Widget build(BuildContext context) => DocPage(
        onBack: () => navigations.pop(componentId),
        content: DocContent(
          title: context.t('license_title'),
          subtitle: context.t('license_subtitle'),
          icon: CupertinoIcons.doc_text,
          chips: const ['Apache-2.0'],
          intro: licenseIntro,
          introLead: 1,
          sections: licenseSections,
          footer: context.t('license_footer'),
          footerLinkLabel: context.t('license_open_apache'),
          footerUrl: licenseApacheUrl,
        ),
      );
}
