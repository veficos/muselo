import 'package:flutter/widgets.dart';

import '../../core/equalizer/index.dart';
import '../../lang/i18n.dart';
import 'script_source_page.dart';

/// 均衡器脚本源码查看页，适用于内置与导入（含仓库）的均衡器；具体展示交给 [ScriptSourcePage]。
class EqualizerScriptView extends StatelessWidget {
  final String componentId;
  final String equalizerId;
  const EqualizerScriptView({super.key, required this.componentId, required this.equalizerId});

  @override
  Widget build(BuildContext context) {
    return ScriptSourcePage(
      componentId: componentId,
      notFoundText: context.t('equalizer_not_found'),
      load: () async {
        await initEqualizerRegistry();
        final s = findEqualizerScript(equalizerId);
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
