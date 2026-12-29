import 'package:flutter/widgets.dart';

import '../../../../../../components/ios/ios_list.dart';

/// 去掉文案末尾的冒号与空白（「当前已用缓存大小：」→「当前已用缓存大小」）。
String settingLabel(String text) =>
    text.trim().replaceAll(RegExp(r'[:：]\s*$'), '').trim();

/// 信息行：左侧标题（可换行，自动去掉末尾冒号），右侧次级文字的数值，数值不挤占标题宽度。
class SettingInfoRow extends StatelessWidget {
  final String title;
  final String value;
  const SettingInfoRow({super.key, required this.title, required this.value});

  @override
  Widget build(BuildContext context) => IosRow(title: settingLabel(title), value: value);
}
