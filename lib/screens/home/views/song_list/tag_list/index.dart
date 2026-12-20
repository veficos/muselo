import 'package:flutter/widgets.dart';

import '../../../../../components/common/popup.dart';
import '../../../../../components/ios/ios_theme.dart';
import '../../../../../event/app_event.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../utils/frame.dart';
import '../../../../../utils/pixel_ratio.dart';
import 'list.dart';

class TagList extends StatefulWidget {
  const TagList({super.key});
  @override
  State<TagList> createState() => _TagListState();
}

class _TagListState extends State<TagList> {
  final _popupKey = GlobalKey<MuseloPopupState>();
  final _listKey = GlobalKey<TagListViewState>();
  bool _mounted = false;

  void _handleShow(String source, String id, [bool edit = false]) {
    void open() {
      _popupKey.currentState?.setVisible(true);
      final list = _listKey.currentState;
      if (list != null) {
        list.loadTag(source, id, edit);
      } else {
        requestAnimationFrameWhenMounted(_listKey, () => _listKey.currentState?.loadTag(source, id, edit));
      }
    }

    if (_mounted) {
      open();
    } else {
      setState(() => _mounted = true);
      requestAnimationFrameWhenMounted(_popupKey, open);
    }
  }

  void _handleHide() => _popupKey.currentState?.setVisible(false);

  @override
  void initState() {
    super.initState();
    appEvent.on('showSonglistTagList', _handleShow);
    appEvent.on('hideSonglistTagList', _handleHide);
  }

  @override
  void dispose() {
    appEvent.off('showSonglistTagList', _handleShow);
    appEvent.off('hideSonglistTagList', _handleHide);
    super.dispose();
  }

  void _handleTagChange(String name, String id) {
    IosHaptics.selection();
    appEvent.hideSonglistTagList();
    requestAnimationFrame(() => appEvent.songlistTagInfoChange(name, id));
  }

  @override
  Widget build(BuildContext context) {
    if (!_mounted) return const SizedBox.shrink();
    return MuseloPopup(
      key: _popupKey,
      title: context.t('songlist_tag_all'),
      maxWidth: scaleSizeW(560),
      tintAmount: 0.95,
      child: TagListView(
        key: _listKey,
        onTagChange: _handleTagChange,
        onFilterChange: (name, id) => appEvent.songlistTagInfoChange(name, id),
      ),
    );
  }
}
