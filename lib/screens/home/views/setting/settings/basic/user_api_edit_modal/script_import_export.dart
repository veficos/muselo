import 'package:flutter/widgets.dart';

import '../../../../../../../components/common/choose_path/index.dart';
import '../../../../../../../config/constant.dart';
import '../../../../../../../lang/i18n.dart';
import 'action.dart';
import '../../../../../../../utils/frame.dart';

class ScriptImportExport extends StatefulWidget {
  /// 导入开始（已选好文件）与结束时回调；结束时带上是否成功。
  final VoidCallback? onImportStart;
  final void Function(bool success)? onImportEnd;
  const ScriptImportExport({super.key, this.onImportStart, this.onImportEnd});
  @override
  State<ScriptImportExport> createState() => ScriptImportExportState();
}

class ScriptImportExportState extends State<ScriptImportExport> {
  bool _visible = false;
  bool _renderedVisible = false;
  final _choosePathKey = GlobalKey<MuseloChoosePathState>();

  /// 'import'
  String _action = 'import';

  void Function() get import {
    final visible = _renderedVisible;
    return () {
      _action = 'import';
      if (visible) {
        _showChooser();
      } else {
        if (mounted && !_visible) setState(() => _visible = true);
        requestAnimationFrame(() => _showWhenMounted(_showChooser));
      }
    };
  }

  void _showWhenMounted(void Function() show) {
    if (_choosePathKey.currentState != null || !mounted) return show();
    requestLayoutFrame(show);
  }

  void _showChooser() {
    _choosePathKey.currentState?.show(
      ReadOptions(
        title: i18n.t('user_api_import_desc'),
        dirOnly: false,
        filter: userApiSourceFileExtRxp,
      ),
    );
  }

  void _onConfirmPath(String path) {
    switch (_action) {
      case 'import':
        widget.onImportStart?.call();
        handleImportLocalFile(path).then((ok) => widget.onImportEnd?.call(ok));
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
