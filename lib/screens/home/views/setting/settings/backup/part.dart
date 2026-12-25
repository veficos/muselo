import 'package:flutter/widgets.dart';

import '../../../../../../lang/i18n.dart';
import '../../components/button.dart' as setting;
import '../../components/section.dart';
import '../../components/sub_title.dart';
import 'list_import_export.dart';

/// 「备份」分组：导入 / 导出全部列表。
class Part extends StatefulWidget with SettingSubSection {
  const Part({super.key});
  @override
  State<Part> createState() => _PartState();
}

class _PartState extends State<Part> {
  final _listImportExportKey = GlobalKey<ListImportExportState>();

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      SubTitle(
        title: context.t('setting_backup'),
        footer: context.t('setting_backup_part_tip'),
        children: [
          setting.Button(
            context.t('setting_backup_part_import_list'),
            onPress: () => _listImportExportKey.currentState?.import(),
          ),
          setting.Button(
            context.t('setting_backup_part_export_list'),
            onPress: () => _listImportExportKey.currentState?.export(),
          ),
        ],
      ),
      ListImportExport(key: _listImportExportKey),
    ]);
  }
}
