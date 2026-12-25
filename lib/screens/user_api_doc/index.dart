import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../components/doc/doc_view.dart';
import '../../lang/i18n.dart';
import '../../navigation/navigation.dart' as navigations;
import 'content.dart';

/// 自定义源脚本编写说明页（设置 › 源管理 › 源编写说明），以 [DocPage] 展示 content.dart 中的正文，页脚链接到原文。
class UserApiDoc extends StatelessWidget {
  final String componentId;
  const UserApiDoc({super.key, required this.componentId});

  @override
  Widget build(BuildContext context) => DocPage(
        onBack: () => navigations.pop(componentId),
        content: DocContent(
          title: context.t('user_api_doc_title'),
          subtitle: context.t('user_api_doc_intro'),
          icon: CupertinoIcons.chevron_left_slash_chevron_right,
          chips: const ['JavaScript', 'ES6+', 'UTF-8', 'env: mobile'],
          intro: docIntro,
          introLead: 2,
          sections: docSections,
          dimPrefix: 'globalThis.muselo.',
          footer: context.t('user_api_doc_source'),
          footerLinkLabel: context.t('user_api_doc_open_original'),
          footerUrl: docSourceUrl,
        ),
      );
}
