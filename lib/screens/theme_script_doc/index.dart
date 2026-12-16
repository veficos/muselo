import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../components/doc/doc_view.dart';
import '../../lang/i18n.dart';
import '../../navigation/navigation.dart' as navigations;
import 'content.dart';

/// 设置 › 外观 › 管理与导入主题 › 主题脚本编写说明：用 QuickJS 编写主题的阅读页，正文来自 [content.dart]。
class ThemeScriptDoc extends StatelessWidget {
  final String componentId;
  const ThemeScriptDoc({super.key, required this.componentId});

  @override
  Widget build(BuildContext context) => DocPage(
        onBack: () => navigations.pop(componentId),
        content: DocContent(
          title: context.t('theme_doc_title'),
          subtitle: context.t('theme_doc_intro'),
          icon: CupertinoIcons.paintbrush_fill,
          chips: const ['JavaScript', 'QuickJS', 'API v1', '≤ 1 MB'],
          intro: themeDocIntro,
          introLead: 1,
          sections: themeDocSections,
          dimPrefix: 'muselo.',
          footer: context.t('theme_doc_footer'),
        ),
      );
}
