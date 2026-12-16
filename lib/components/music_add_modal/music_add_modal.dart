import 'package:flutter/widgets.dart';

import '../../core/list.dart';
import '../../lang/i18n.dart';
import '../../store/setting/state.dart';
import '../../utils/tools.dart';
import '../common/popup.dart';
import '../../utils/pixel_ratio.dart';
import 'list.dart';
import 'title.dart';
import '../../utils/frame.dart';

/// 对应 SelectInfo
class MusicAddSelectInfo {
  final Map<String, dynamic>? musicInfo;
  final dynamic listId;
  final bool isMove;
  const MusicAddSelectInfo({required this.musicInfo, this.listId = '', this.isMove = false});
}

class MusicAddModalView extends StatefulWidget {
  final VoidCallback? onAdded;
  const MusicAddModalView({super.key, this.onAdded});
  @override
  State<MusicAddModalView> createState() => MusicAddModalViewState();
}

class MusicAddModalViewState extends State<MusicAddModalView> {
  final _dialogKey = GlobalKey<MuseloPopupState>();
  MusicAddSelectInfo _selectInfo = const MusicAddSelectInfo(musicInfo: null);

  void show(MusicAddSelectInfo info) {
    setState(() => _selectInfo = info);
    requestAnimationFrameWhenMounted(_dialogKey, () => _dialogKey.currentState?.setVisible(true));
  }

  void _handleHide() {
    requestAnimationFrame(() {
      if (mounted) setState(() => _selectInfo = MusicAddSelectInfo(musicInfo: null, listId: _selectInfo.listId, isMove: _selectInfo.isMove));
    });
  }

  void _handleSelect(Map<String, dynamic> listInfo) {
    _dialogKey.currentState?.setVisible(false);
    final type = settingState.setting['list.addMusicLocationType'];
    final musicInfo = _selectInfo.musicInfo!;
    if (_selectInfo.isMove) {
      moveListMusics(_selectInfo.listId, listInfo['id'], [musicInfo], type).then<void>((_) {
        widget.onAdded?.call();
        toast(i18n.t('list_edit_action_tip_move_success'));
      }).catchError((_) => toast(i18n.t('list_edit_action_tip_move_failed')));
    } else {
      addListMusics(listInfo['id'], [musicInfo], type).then<void>((_) {
        widget.onAdded?.call();
        toast(i18n.t('list_edit_action_tip_add_success'));
      }).catchError((_) => toast(i18n.t('list_edit_action_tip_add_failed')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final mi = _selectInfo.musicInfo;
    final singer = mi?['singer']?.toString() ?? '';
    return MuseloPopup(
      key: _dialogKey,
      onHide: _handleHide,
      title: context.t(_selectInfo.isMove ? 'list_move_sheet_title' : 'list_add_sheet_title'),
      maxWidth: scaleSizeW(560),
      tintAmount: 0.95,
      child: mi == null
          ? const SizedBox.shrink()
          : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              MusicAddTitle(text: singer.isEmpty ? '${mi['name'] ?? ''}' : '${mi['name'] ?? ''} · $singer'),
              Flexible(child: MusicAddList(musicInfo: mi, onPress: _handleSelect)),
            ]),
    );
  }
}
