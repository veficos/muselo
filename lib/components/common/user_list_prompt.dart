import 'package:flutter/widgets.dart';

import '../../config/legacy_values.dart';
import '../../core/list.dart';
import '../../lang/i18n.dart';
import '../../store/list/state.dart';
import '../../utils/tools.dart';
import '../ios/ios_text_prompt.dart';

// 列表名最大长度；_open 防止重复弹出输入框。
const _maxNameLength = 100;
bool _open = false;

// 去掉首尾空白，空名视为取消，超长截断。
String? _normalize(String? text) {
  if (text == null) return null;
  final name = legacyTrim(text);
  if (name.isEmpty) return null;
  return name.length > _maxNameLength ? name.substring(0, _maxNameLength) : name;
}

Future<String?> _ask(BuildContext context, String title, String initialText, String confirmLabel) async {
  if (_open) return null;
  _open = true;
  try {
    return _normalize(await showIosTextPrompt(
      context: context,
      title: title,
      initialText: initialText,
      placeholder: i18n.t('list_create_input_placeholder'),
      maxLength: _maxNameLength,
      confirmLabel: confirmLabel,
    ));
  } finally {
    _open = false;
  }
}

/// 在自建列表的 [position] 处新建列表，返回新列表 id；取消时返回 null。重名时先确认。
/// [stampLocation]：在列表管理里新建（默认 true）会记录 locationUpdateTime；在「添加到列表」弹窗里新建（传 false）不记录。
Future<String?> promptCreateUserList(BuildContext context, int position, {bool stampLocation = true}) async {
  final name = await _ask(context, i18n.t('list_create'), '', i18n.t('list_create_button'));
  if (name == null) return null;
  if (listState.userList.any((l) => l['name'] == name) && !await confirmDialog(message: i18n.t('list_duplicate_tip'))) return null;
  final now = DateTime.now().millisecondsSinceEpoch;
  final id = 'userlist_$now';
  await createUserList(position, [
    {'id': id, 'name': name, 'locationUpdateTime': stampLocation ? now : null},
  ]);
  return id;
}

/// 弹出输入框重命名自建列表 [listInfo]；取消或输入为空时不做改动。
Future<void> promptRenameUserList(BuildContext context, Map<String, dynamic> listInfo) async {
  final name = await _ask(context, i18n.t('list_rename_title'), listInfo['name']?.toString() ?? '', i18n.t('list_rename_button'));
  if (name == null) return;
  await updateUserList([
    {...listInfo, 'name': name},
  ]);
}
