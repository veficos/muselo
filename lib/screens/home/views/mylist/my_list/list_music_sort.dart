import 'dart:async';
import 'package:flutter/widgets.dart';
import '../../../../../utils/interaction_manager.dart';
import '../../../../../utils/legacy_type_error.dart';

import '../../../../../components/common/confirm_alert.dart';
import '../../../../../components/common/text.dart';
import '../../../../../components/ios/ios_list.dart';
import '../../../../../core/list.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../utils/pixel_ratio.dart';
import 'utils.dart';
import '../../../../../utils/frame.dart';
import '../../../../../theme/tokens/tokens.dart';

const _fieldNames = ['name', 'singer', 'album', 'time', 'source'];
const _fieldTypes = ['up', 'down', 'random'];

class _SortForm extends StatefulWidget {
  const _SortForm({super.key});
  @override
  State<_SortForm> createState() => _SortFormState();
}

class _SortFormState extends State<_SortForm> {
  // 预先选好「歌曲名、升序」：打开就能直接排序，不必先点两下才能确认
  String? _name = 'name', _type = 'up', _renderedName, _renderedType;
  (String?, String?) getForm() => (_renderedName, _renderedType);

  Widget _section(
    BuildContext context,
    String title,
    List<String> ids,
    String? active,
    void Function(String) change, {
    bool Function(String)? disabled,
  }) {
    // iOS 单选组：每项一行，选中项右侧打勾
    return IosSection(
      header: title,
      inset: 0,
      margin: EdgeInsets.only(bottom: scaleSizeH(15)),
      children: [
        for (final id in ids)
          IosRow(
            key: ValueKey(id),
            title: context.t('list_sort_modal_by_$id'),
            checked: active == id,
            disabled: disabled?.call(id) ?? false,
            onTap: () {
              if (active == id) return;
              setState(() => change(id));
            },
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    _renderedName = _name;
    _renderedType = _type;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        _section(
          context,
          context.t('list_sort_modal_by_field'),
          _fieldNames,
          _name,
          (v) => _name = v,
          disabled: (_) => _type == 'random',
        ),
        _section(
          context,
          context.t('list_sort_modal_by_type'),
          _fieldTypes,
          _type,
          (v) => _type = v,
        ),
      ],
    );
  }
}

class ListMusicSort extends StatefulWidget {
  const ListMusicSort({super.key});
  @override
  State<ListMusicSort> createState() => ListMusicSortState();
}

class ListMusicSortState extends State<ListMusicSort> {
  final _alertKey = GlobalKey<MuseloConfirmAlertState>();
  String _title = '';
  Map<String, dynamic> _selectedListInfo = {};
  final _formKey = GlobalKey<_SortFormState>();
  bool _visible = false;
  bool _renderedVisible = false;

  void Function(Map<String, dynamic>) get show {
    final visible = _renderedVisible;
    return (listInfo) {
      if (mounted) setState(() => _title = listInfo['name']?.toString() ?? '');
      _selectedListInfo = listInfo;
      if (visible) {
        _alertKey.currentState?.setVisible(true);
      } else {
        if (mounted && !_visible) setState(() => _visible = true);
        requestAnimationFrameWhenMounted(_alertKey, () => _alertKey.currentState?.setVisible(true));
      }
    };
  }

  Future<void> _handleSort() async {
    final form = _formKey.currentState;
    if (form == null)
      throw LegacyTypeError("Cannot read property 'getForm' of null");
    final (name, type) = form.getForm();
    if (type == null || (name == null && type != 'random')) return;
    final id = _selectedListInfo['id'].toString();
    final list = [...await getListMusics(id)];
    setFetchingListStatus(id, true);
    requestAnimationFrame(() {
      runAfterInteractions(() {
        void finish(List<Map<String, dynamic>> sorted) {
          unawaited(
            updateListMusicPosition(
              id,
              0,
              sorted.map((m) => m['id']).toList(),
            ),
          );
          setFetchingListStatus(id, false);
        }

        final sorted = sortListMusicInfo(list, type, name, i18n.locale);
        if (sorted is Future<List<Map<String, dynamic>>>)
          return sorted.then(finish);
        finish(sorted);
      });
    });
    _alertKey.currentState?.setVisible(false);
  }

  @override
  Widget build(BuildContext context) {
    _renderedVisible = _visible;
    if (!_visible) return const SizedBox.shrink();
    return MuseloConfirmAlert(
      key: _alertKey,
      onConfirm: _handleSort,
      confirmText: context.t('list_sort_confirm'),
      width: MediaQuery.sizeOf(context).width * 0.9,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: EdgeInsets.only(bottom: scaleSizeH(25)),
            child: MuseloText(_title, size: MuseloType.ptCallout, textAlign: TextAlign.center),
          ),
          _SortForm(key: _formKey),
        ],
      ),
    );
  }
}
