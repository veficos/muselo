import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../../../components/common/confirm_alert.dart';
import '../../../../../components/common/input.dart';
import '../../../../../components/common/text.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../config/legacy_values.dart';
import '../../../../../theme/theme.dart';
import '../../../../../utils/pixel_ratio.dart';
import 'list_menu.dart';
import '../../../../../utils/frame.dart';
import '../../../../../theme/tokens/tokens.dart';

class MusicPositionModal extends StatefulWidget {
  final void Function(MusicSelectInfo info, num position) onUpdatePosition;
  const MusicPositionModal({super.key, required this.onUpdatePosition});
  @override
  State<MusicPositionModal> createState() => MusicPositionModalState();
}

class MusicPositionModalState extends State<MusicPositionModal> {
  final _alertKey = GlobalKey<MuseloConfirmAlertState>();
  final _inputKey = GlobalKey<MuseloInputState>();
  final _controller = TextEditingController();
  MusicSelectInfo? _selectedInfo;
  String _title = '';

  void show(MusicSelectInfo info) {
    _selectedInfo = info;
    _alertKey.currentState?.setVisible(true);
    requestAnimationFrame(() {
      setState(() {
        _title = info.selectedList.isNotEmpty
            ? i18n.t('change_position_music_multi_title', {
                'num': info.selectedList.length,
              })
            : i18n.t('change_position_music_title', {
                'name': info.musicInfo['name'],
              });
      });
      Timer(
        const Duration(milliseconds: 300),
        () => _inputKey.currentState?.focus(),
      );
    });
  }

  num? _verify() {
    final m = RegExp(r'^[1-9]\d*').firstMatch(legacyTrim(_controller.text));
    final num = m == null ? null : legacyHermesDecimalDigits(m.group(0)!);
    _controller.text = num == null ? '' : legacyNumberString(num);
    return num;
  }

  void _handleSetMusicPosition() {
    final num = _verify();
    if (num == null || _selectedInfo == null) return;
    _alertKey.currentState?.setVisible(false);
    widget.onUpdatePosition(_selectedInfo!, num - 1);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return MuseloConfirmAlert(
      key: _alertKey,
      onConfirm: _handleSetMusicPosition,
      onHide: () => _controller.text = '',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: EdgeInsets.only(bottom: 5),
            child: SizedBox(width: scaleSizeW(260), child: MuseloText(_title)),
          ),
          SizedBox(
            width: scaleSizeW(260),
            child: MuseloInput(
              key: _inputKey,
              controller: _controller,
              placeholder: context.t('change_position_tip'),
              backgroundColor: theme.tokens.inputFill,
              borderRadius: BorderRadius.circular(MuseloRadius.scaled(4)),
            ),
          ),
        ],
      ),
    );
  }
}
