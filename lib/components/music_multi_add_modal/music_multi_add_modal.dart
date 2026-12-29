import 'package:flutter/widgets.dart';

import '../../core/list.dart';
import '../../lang/i18n.dart';
import '../../store/setting/state.dart';
import '../../utils/log.dart';
import '../../utils/tools.dart';
import '../common/popup.dart';
import '../../utils/pixel_ratio.dart';
import '../music_add_modal/title.dart';
import '../music_add_modal/list.dart';
import '../../utils/frame.dart';

/// 批量添加 / 移动的请求参数。[listId] 为来源列表：移动时作为来源，同时在目标列表中被排除。
class MusicMultiAddSelectInfo {
  final List<Map<String, dynamic>> selectedList;
  final dynamic listId;
  final bool isMove;
  const MusicMultiAddSelectInfo({required this.selectedList, this.listId = '', this.isMove = false});
}

/// 批量「添加到列表 / 移动到列表」弹层，选中目标列表后立即关闭并在后台执行。
class MusicMultiAddModalView extends StatefulWidget {
  final VoidCallback? onAdded;
  const MusicMultiAddModalView({super.key, this.onAdded});
  @override
  State<MusicMultiAddModalView> createState() => MusicMultiAddModalViewState();
}

class MusicMultiAddModalViewState extends State<MusicMultiAddModalView> {
  final _dialogKey = GlobalKey<MuseloPopupState>();
  MusicMultiAddSelectInfo _selectInfo = const MusicMultiAddSelectInfo(selectedList: []);

  void show(MusicMultiAddSelectInfo info) {
    setState(() => _selectInfo = info);
    requestAnimationFrameWhenMounted(_dialogKey, () => _dialogKey.currentState?.setVisible(true));
  }

  /// 关闭动画开始后的下一帧清空所选歌曲，保留来源列表与模式。
  void _handleHide() {
    requestAnimationFrame(() {
      if (mounted) setState(() => _selectInfo = MusicMultiAddSelectInfo(selectedList: const [], listId: _selectInfo.listId, isMove: _selectInfo.isMove));
    });
  }

  /// 添加 / 移动失败：原始错误写日志，界面用可重试的警告框说明，而不是一闪而过的 toast。
  void _failed(String titleKey, Object err, VoidCallback retry) {
    log.error('$titleKey: $err');
    showFailureAlert(i18n.t(titleKey), onRetry: retry);
  }

  void _handleSelect(Map<String, dynamic> listInfo) {
    _dialogKey.currentState?.setVisible(false);
    _apply(_selectInfo, listInfo);
  }

  /// 执行添加或移动。关闭 sheet 后 [_selectInfo] 会被清空，所以重试必须使用这里捕获的 [info]。
  void _apply(MusicMultiAddSelectInfo info, Map<String, dynamic> listInfo) {
    final type = settingState.setting['list.addMusicLocationType'];
    final list = [...info.selectedList];
    if (info.isMove) {
      moveListMusics(info.listId, listInfo['id'], list, type).then<void>((_) {
        widget.onAdded?.call();
        toast(i18n.t('list_edit_action_tip_move_success'));
      }).catchError((Object err) => _failed('list_edit_action_tip_move_failed', err, () => _apply(info, listInfo)));
    } else {
      addListMusics(listInfo['id'], list, type).then<void>((_) {
        widget.onAdded?.call();
        toast(i18n.t('list_edit_action_tip_add_success'));
      }).catchError((Object err) => _failed('list_edit_action_tip_add_failed', err, () => _apply(info, listInfo)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _selectInfo.selectedList;
    return MuseloPopup(
      key: _dialogKey,
      onHide: _handleHide,
      title: context.t(_selectInfo.isMove ? 'list_move_sheet_title' : 'list_add_sheet_title'),
      maxWidth: scaleSizeW(560),
      tintAmount: 0.95,
      child: list.isEmpty
          ? const SizedBox.shrink()
          : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              MusicAddTitle(text: context.t('list_add_selected_count', {'num': list.length})),
              Flexible(child: MusicAddList(excludeListId: _selectInfo.listId, onPress: _handleSelect)),
            ]),
    );
  }
}
