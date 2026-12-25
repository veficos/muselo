import 'package:flutter/widgets.dart';

import '../../lang/i18n.dart';
import '../../store/user_api/index.dart' as user_api_store;
import '../../utils/data.dart' show getUserApiScript;
import '../theme_script_view/script_source_page.dart';

/// 自定义源脚本（user_api，平台源 / 音乐源 / 音频源）的只读源码查看页；具体展示交给 [ScriptSourcePage]。
class UserApiScriptView extends StatelessWidget {
  final String componentId;
  final String apiId;
  const UserApiScriptView({super.key, required this.componentId, required this.apiId});

  @override
  Widget build(BuildContext context) {
    return ScriptSourcePage(
      componentId: componentId,
      notFoundText: context.t('setting_source_not_found'),
      load: () async {
        final info = user_api_store.state.list.where((a) => a['id'] == apiId).firstOrNull;
        if (info == null) return null;
        final script = await getUserApiScript(apiId);
        if (script is! String || script.isEmpty) return null;
        final version = info['version']?.toString() ?? '';
        return ScriptSource(name: info['name']?.toString() ?? '', script: script, tags: [
          if (version.isNotEmpty) RegExp(r'^\d').hasMatch(version) ? 'v$version' : version,
          info['author']?.toString() ?? '',
        ]);
      },
    );
  }
}
