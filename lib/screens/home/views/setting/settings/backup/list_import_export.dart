import 'package:flutter/widgets.dart';

import '../../../../../../components/common/choose_path/index.dart';
import '../../../../../../config/constant.dart';
import '../../../../../../lang/i18n.dart';
import 'actions.dart';
import '../../../../../../utils/frame.dart';

/// 全部列表导入 / 导出时的路径选择器：导入选文件，导出选目录。
class ListImportExport extends StatefulWidget {
  const ListImportExport({super.key});
  @override
  State<ListImportExport> createState() => ListImportExportState();
}

  // 路径选择器懒挂载：首次使用时才创建 [MuseloChoosePath]。
class ListImportExportState extends State<ListImportExport> {
  bool _visible = false;
  bool _renderedVisible = false;
  final _choosePathKey = GlobalKey<MuseloChoosePathState>();

  /// 当前操作：'import' 或 'export'。
  String _action = 'import';

  void Function() get import => _actionHandle('import');
  void Function() get export => _actionHandle('export');

  void Function() _actionHandle(String action) {
    final visible = _renderedVisible;
    return () {
      _action = action;
      if (visible) {
        _showChooser(action);
      } else {
        if (mounted && !_visible) setState(() => _visible = true);
        requestAnimationFrame(() => _showWhenMounted(() => _showChooser(action)));
      }
    };
  }

  void _showWhenMounted(void Function() show) {
    if (_choosePathKey.currentState != null || !mounted) return show();
    requestLayoutFrame(show);
  }

  void _showChooser(String action) {
    _choosePathKey.currentState?.show(
      ReadOptions(
        title: i18n.t(
          action == 'import'
              ? 'list_import_part_desc'
              : 'list_export_part_desc',
        ),
        dirOnly: action == 'export',
        filter: museloFileExtRxp,
      ),
    );
  }

  void _onConfirmPath(String path) {
    switch (_action) {
      case 'import':
        handleImportList(path);
        break;
      case 'export':
        handleExportList(path);
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    _renderedVisible = _visible;
    return _visible
        ? MuseloChoosePath(key: _choosePathKey, onConfirm: _onConfirmPath)
        : const SizedBox.shrink();
  }
}
