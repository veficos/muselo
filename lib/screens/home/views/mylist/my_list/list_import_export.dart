import 'dart:io' show Platform;

import 'package:flutter/widgets.dart';

import '../../../../../components/common/choose_path/index.dart';
import '../../../../../config/constant.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../utils/frame.dart';
import 'ios_local_import.dart';
import 'list_action.dart';

/// 列表导入 / 导出 / 添加本地歌曲时的路径选择器：选好路径后交给 list_action.dart 中对应的处理函数。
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
  String _action = '';
  Map<String, dynamic> _listInfo = {};
  int _index = 0;

  /// 导入列表文件，导入的列表插入到位置 [index]。
  /// 下方 export / selectFile 同样返回一个以 (listInfo, index) 调用的处理函数。
  void Function(Map<String, dynamic>, int) get import => _actionHandle('import');
  void Function(Map<String, dynamic>, int) get export => _actionHandle('export');
  /// 为列表添加本地歌曲。iOS 不浏览目录，改用系统文件选择器与「Muselo」文件夹（见 ios_local_import.dart）。
  void Function(Map<String, dynamic>, int) get selectFile =>
      Platform.isIOS ? (listInfo, _) => showIosLocalImport(context, listInfo) : _actionHandle('selectFile');

  void Function(Map<String, dynamic>, int) _actionHandle(String action) {
    final visible = _renderedVisible;
    return (listInfo, index) {
      _action = action;
      _listInfo = listInfo;
      _index = index;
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
    _choosePathKey.currentState?.show(switch (action) {
      'import' => ReadOptions(title: i18n.t('list_import_part_desc'), dirOnly: false, filter: museloFileExtRxp),
      'export' => ReadOptions(title: i18n.t('list_export_part_desc'), dirOnly: true, filter: museloFileExtRxp),
      _ => ReadOptions(title: i18n.t('list_select_local_file_desc'), dirOnly: true),
    });
  }

  void _onConfirmPath(String path) {
    switch (_action) {
      case 'import':
        handleImport(path, _index);
        break;
      case 'export':
        handleExport(_listInfo, path);
        break;
      case 'selectFile':
        handleImportMediaFile(_listInfo, path);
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
