import 'package:flutter/widgets.dart';

import '../../../../../components/common/popup.dart';
import '../../../../../event/app_event.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../store/list/state.dart';
import '../../../../../utils/frame.dart';
import '../../../../../utils/legacy_string.dart';
import '../../../../../utils/pixel_ratio.dart';

import 'duplicate_music.dart';
import 'list.dart';
import 'list_action.dart';
import 'list_import_export.dart';
import 'list_menu.dart';
import 'list_music_sort.dart';
import 'list_name_edit.dart';

/// 「我的列表」的容器：可选的列表弹出层（懒挂载），以及列表菜单、重命名、排序、重复歌曲、导入导出等弹窗。
///
/// 对外通过 State 的 showMenu / showActiveMenu / showCreate 触发。
class MyList extends StatefulWidget {
  /// 为 false 时只提供列表菜单及其弹窗（PC 侧边栏右键用），不监听「我的列表」弹出层的显示事件。
  final bool popup;
  const MyList({super.key, this.popup = true});
  @override
  State<MyList> createState() => MyListState();
}

class MyListState extends State<MyList> {
  /// 收藏网格上的列表菜单：轻点卡片「⋯」从按钮下方展开；长按卡片时传入 [preview]，以上下文菜单展示。
  void showMenu(Map<String, dynamic> listInfo, int index, {Rect? anchor, Widget? preview}) =>
      _listMenuKey.currentState?.show(MyListSelectInfo(listInfo, index), anchor: anchor, preview: preview);

  /// 歌曲列表页右上角「⋯」：弹出当前打开列表的菜单，顶部多一项「选择」（[onSelectSongs]）。
  void showActiveMenu(Rect? anchor, VoidCallback? onSelectSongs) {
    final index = listState.allList.indexWhere((l) => legacyJsonEqual(l['id'], listState.activeListId));
    if (index < 0) return;
    _listMenuKey.currentState?.show(MyListSelectInfo(listState.allList[index], index), anchor: anchor, onSelectSongs: onSelectSongs);
  }

  /// 弹出「新建列表」输入框，新列表插入到 [index] 位置。
  void showCreate(int index) => _listNameEditKey.currentState?.showCreate(index);

  final _popupKey = GlobalKey<MuseloPopupState>();
  bool _sheetMounted = false;

  void _changeVisible(bool visible) {
    if (!visible) {
      _popupKey.currentState?.setVisible(false);
      return;
    }
    if (_sheetMounted) {
      _popupKey.currentState?.setVisible(true);
    } else {
      setState(() => _sheetMounted = true);
      requestAnimationFrameWhenMounted(_popupKey, () => _popupKey.currentState?.setVisible(true));
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.popup) appEvent.on('changeLoveListVisible', _changeVisible);
  }

  @override
  void dispose() {
    if (widget.popup) appEvent.off('changeLoveListVisible', _changeVisible);
    super.dispose();
  }

  final _listMenuKey = GlobalKey<MyListMenuState>();
  final _listNameEditKey = GlobalKey<ListNameEditState>();
  final _listMusicSortKey = GlobalKey<ListMusicSortState>();
  final _duplicateMusicKey = GlobalKey<DuplicateMusicState>();
  final _listImportExportKey = GlobalKey<ListImportExportState>();

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        if (_sheetMounted)
          MuseloPopup(
            key: _popupKey,
            title: context.t('mylist_title'),
            maxWidth: scaleSizeW(560),
            tintAmount: 0.95,
            child: MyListList(
              onShowMenu: (info, index, anchor) => _listMenuKey.currentState?.show(MyListSelectInfo(info, index), anchor: anchor),
              onCreate: (index) => _listNameEditKey.currentState?.showCreate(index),
            ),
          ),
        ListNameEdit(key: _listNameEditKey),
        ListMusicSort(key: _listMusicSortKey),
        DuplicateMusic(key: _duplicateMusicKey),
        ListImportExport(key: _listImportExportKey),
        MyListMenu(
          key: _listMenuKey,
          onRename: (info) => _listNameEditKey.currentState?.show(info),
          onSort: (info) => _listMusicSortKey.currentState?.show(info),
          onDuplicateMusic: (info) => _duplicateMusicKey.currentState?.show(info),
          onImport: (info, position) => _listImportExportKey.currentState?.import(info, position),
          onExport: (info, position) => _listImportExportKey.currentState?.export(info, position),
          onRemove: handleRemove,
          onSync: handleSync,
          onScanLocalFolders: handleScanLocalFolderLists,
          onChangeCover: handleChangeListCover,
          onResetCover: handleResetListCover,
          onSelectLocalFile: (info, position) => _listImportExportKey.currentState?.selectFile(info, position),
        ),
      ],
    );
  }
}
