import 'package:flutter/widgets.dart';

import '../../core/theme_engine/registry.dart';
import '../../lang/i18n.dart';
import 'script_source_page.dart';

/// 主题脚本源码查看页，适用于内置与导入的主题；具体展示交给 [ScriptSourcePage]。
class ThemeScriptView extends StatelessWidget {
  final String componentId;
  final String themeId;
  const ThemeScriptView({super.key, required this.componentId, required this.themeId});

  @override
  Widget build(BuildContext context) {
    return ScriptSourcePage(
      componentId: componentId,
      notFoundText: context.t('theme_not_found'),
      load: () async {
        await initThemeRegistry();
        final s = findThemeScript(themeId);
        if (s == null) return null;
        final version = s.meta.version ?? '';
        return ScriptSource(name: s.name, script: s.script, tags: [
          if (version.isNotEmpty) 'v$version',
          i18n.t(s.builtin ? 'theme_script_builtin' : 'theme_script_imported'),
        ]);
      },
    );
  }
}
