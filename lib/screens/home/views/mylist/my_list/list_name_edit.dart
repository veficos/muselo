import 'package:flutter/widgets.dart';

import '../../../../../components/common/user_list_prompt.dart';

/// 列表新建 / 重命名的入口；本身不渲染内容，实际输入框见 user_list_prompt.dart。
class ListNameEdit extends StatefulWidget {
  const ListNameEdit({super.key});
  @override
  State<ListNameEdit> createState() => ListNameEditState();
}

class ListNameEditState extends State<ListNameEdit> {
  /// 弹出新建列表的输入框，新列表放在 [position] 之后。
  void showCreate(int position) {
    if (mounted) promptCreateUserList(context, position);
  }

  /// 弹出重命名列表的输入框。
  void show(Map<String, dynamic> listInfo) {
    if (mounted) promptRenameUserList(context, listInfo);
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
