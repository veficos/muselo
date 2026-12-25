import 'package:muselo/components/common/rich_text.dart';
import 'package:flutter/material.dart';

import '../../components/glass/glass.dart';
import '../../components/common/check_box/index.dart';
import '../../components/common/text.dart';
import '../../core/sync.dart' show setSyncModeComponentId;
import '../../event/app_event.dart';
import '../../lang/i18n.dart';
import '../../store/sync/state.dart';
import '../../theme/theme.dart';
import '../../utils/pixel_ratio.dart';
import 'modal_content.dart';
import '../../theme/tokens/tokens.dart';

/// 同步模式选择内容；选择结果经 appEvent 的 `selectSyncMode` 事件交给 core/sync.dart 的 selectSyncMode。
class _ModeView extends StatefulWidget {
  /// 同步的数据类型：`'list'` 或 `'dislike'`。
  final String type;
  const _ModeView({required this.type});
  @override
  State<_ModeView> createState() => _ModeViewState();
}

class _ModeViewState extends State<_ModeView> {
  bool _isOverwrite = false;

  void _handleSelectMode(String mode) {
    // 列表同步勾选了「完全覆盖」时，覆盖类模式加 `_full` 后缀。
    if (widget.type == 'list' && mode.startsWith('overwrite') && _isOverwrite) mode += '_full';
    appEvent.emit('selectSyncMode', [
      {'type': widget.type, 'mode': mode}
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final isList = widget.type == 'list';
    Widget btn(String label, String mode) => Padding(
          padding: EdgeInsetsDirectional.only(end: MuseloSpace.sm),
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: scaleSizeW(100)),
            child: GlassPillButton(
              context.t(label),
              height: MuseloSize.ptCompactButton + 6,
              padding: EdgeInsets.symmetric(horizontal: MuseloSpace.md),
              onPress: () => _handleSelectMode(mode),
            ),
          ),
        );
    Widget btns(List<Widget> children) => Padding(
          padding: EdgeInsets.symmetric(vertical: scaleSizeH(5)),
          child: Wrap(runSpacing: scaleSizeH(5), children: children),
        );
    Widget group(String label, List<Widget> children, {bool first = false}) => Padding(
          padding: EdgeInsets.only(top: first ? 0 : scaleSizeH(10)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [MuseloText(context.t(label), size: MuseloType.ptText), ...children]),
        );
    Widget tip(String title, String desc) => Padding(
          padding: EdgeInsets.only(bottom: scaleSizeH(5)),
          child: MuseloRichText(
            TextSpan(children: [
              TextSpan(text: context.t(title), style: TextStyle(fontWeight: FontWeight.bold, color: theme.tokens.label)),
              TextSpan(text: context.t(desc)),
            ]),
            style: TextStyle(fontSize: setSpText(12), color: theme.tokens.labelSecondary),
          ),
        );
    final prefix = isList ? 'sync__list_mode' : 'sync__dislike_mode';
    return Flexible(
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Flexible(
          child: Padding(
            padding: EdgeInsetsDirectional.only(top: scaleSizeH(15), start: scaleSizeW(15), bottom: scaleSizeH(15)),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: EdgeInsetsDirectional.only(bottom: scaleSizeH(10), end: scaleSizeW(15)),
                child: MuseloText(context.t('${prefix}_title', {'name': syncState.serverName}), size: MuseloType.ptCallout, textAlign: TextAlign.center),
              ),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    group('sync__mode_merge_tip', [
                      btns([btn('sync__mode_merge_btn_local_remote', 'merge_local_remote'), btn('sync__mode_merge_btn_remote_local', 'merge_remote_local')]),
                    ], first: true),
                    group('sync__mode_overwrite_label', [
                      btns([btn('sync__mode_overwrite_btn_local_remote', 'overwrite_local_remote'), btn('sync__mode_overwrite_btn_remote_local', 'overwrite_remote_local')]),
                      if (isList) MuseloCheckBox(check: _isOverwrite, onChange: (v) => setState(() => _isOverwrite = v), label: context.t('sync__mode_overwrite')),
                    ]),
                    group('sync__mode_other_label', [
                      btns([btn('sync__mode_overwrite_btn_cancel', 'cancel')]),
                    ]),
                  ]),
                ),
              ),
            ]),
          ),
        ),
        Padding(
          padding: EdgeInsetsDirectional.only(start: scaleSizeW(15), end: scaleSizeW(15), bottom: scaleSizeH(10)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            tip('sync__mode_merge_tip', '${prefix}_merge_tip_desc'),
            tip('sync__mode_overwrite_tip', '${prefix}_overwrite_tip_desc'),
            tip('sync__mode_other_tip', '${prefix}_other_tip_desc'),
          ]),
        ),
      ]),
    );
  }
}

/// 局域网同步的模式选择弹窗；挂载时向 sync store 登记自己的 componentId，以便同步流程关闭它。
class SyncModeModal extends StatefulWidget {
  final String componentId;
  const SyncModeModal({super.key, required this.componentId});

  @override
  State<SyncModeModal> createState() => _SyncModeModalState();
}

class _SyncModeModalState extends State<SyncModeModal> {
  @override
  void initState() {
    super.initState();
    setSyncModeComponentId(widget.componentId);
  }

  @override
  Widget build(BuildContext context) {
    final type = syncState.type;
    return ModalContent(children: [
      if (type == 'list' || type == 'dislike') _ModeView(type: type),
    ]);
  }
}
