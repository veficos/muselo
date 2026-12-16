import 'package:flutter/widgets.dart';

import '../../../../../components/common/user_list_prompt.dart';

class ListNameEdit extends StatefulWidget {
  const ListNameEdit({super.key});
  @override
  State<ListNameEdit> createState() => ListNameEditState();
}

class ListNameEditState extends State<ListNameEdit> {
  /// 在 [position] 之后新建列表。
  void showCreate(int position) {
    if (mounted) promptCreateUserList(context, position);
  }

  /// 重命名列表。
  void show(Map<String, dynamic> listInfo) {
    if (mounted) promptRenameUserList(context, listInfo);
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
