import 'package:flutter/widgets.dart';

import '../../core/list.dart';
import '../../lang/i18n.dart';
import '../../store/setting/state.dart';
import '../../utils/tools.dart';
import '../common/popup.dart';
import '../../utils/pixel_ratio.dart';
import '../music_add_modal/title.dart';
import '../music_add_modal/list.dart';
import '../../utils/frame.dart';

class MusicMultiAddSelectInfo {
  final List<Map<String, dynamic>> selectedList;
  final dynamic listId;
  final bool isMove;
  const MusicMultiAddSelectInfo({required this.selectedList, this.listId = '', this.isMove = false});
}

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

  void _handleHide() {
    requestAnimationFrame(() {
      if (mounted) setState(() => _selectInfo = MusicMultiAddSelectInfo(selectedList: const [], listId: _selectInfo.listId, isMove: _selectInfo.isMove));
    });
  }

  void _handleSelect(Map<String, dynamic> listInfo) {
    _dialogKey.currentState?.setVisible(false);
    final type = settingState.setting['list.addMusicLocationType'];
    final list = [..._selectInfo.selectedList];
    if (_selectInfo.isMove) {
      moveListMusics(_selectInfo.listId, listInfo['id'], list, type).then<void>((_) {
        widget.onAdded?.call();
        toast(i18n.t('list_edit_action_tip_move_success'));
      }).catchError((_) => toast(i18n.t('list_edit_action_tip_move_failed')));
    } else {
      addListMusics(listInfo['id'], list, type).then<void>((_) {
        widget.onAdded?.call();
        toast(i18n.t('list_edit_action_tip_add_success'));
      }).catchError((_) => toast(i18n.t('list_edit_action_tip_add_failed')));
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
