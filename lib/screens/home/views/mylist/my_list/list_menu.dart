import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../../../../components/ios/ios_pull_down_menu.dart';
import '../../../../../config/constant.dart';
import '../../../../../core/list_cover.dart';
import '../../../../../core/local_folder_lists.dart';
import '../../../../../core/my_list_layout.dart' show setSystemListHidden;
import '../../../../../lang/i18n.dart';
import '../../../../../store/list/state.dart';
import '../../../../../utils/music_sdk/index.dart';

/// 列表菜单的上下文：列表信息与它在全部列表中的下标。
class MyListSelectInfo {
  final Map<String, dynamic> listInfo;
  final int index;
  const MyListSelectInfo(this.listInfo, this.index);
}

/// 列表的「⋯」菜单（iOS 下拉菜单 / 长按时的上下文菜单）。
///
/// 分组：〔选择〕（仅歌曲列表页）〔编辑：重命名、封面、排序、查找重复〕〔歌曲来源：本地、扫描、同步、导入导出〕〔删除列表〕。
/// 当前列表不适用的操作直接隐藏，不显示为灰色；默认列表与「我喜欢」不能重命名、同步或删除，
/// 最后一组换成〔隐藏〕：从收藏页与 PC 侧边栏隐藏，可在列表末尾恢复显示（core/my_list_layout.dart）。
class MyListMenu extends StatefulWidget {
  final void Function(Map<String, dynamic> listInfo) onRename;
  final void Function(Map<String, dynamic> listInfo) onSort;
  final void Function(Map<String, dynamic> listInfo) onDuplicateMusic;
  final void Function(Map<String, dynamic> listInfo, int index) onImport;
  final void Function(Map<String, dynamic> listInfo, int index) onExport;
  final void Function(Map<String, dynamic> listInfo) onSync;
  final void Function(Map<String, dynamic> listInfo, int index) onSelectLocalFile;
  final void Function(Map<String, dynamic> listInfo) onRemove;
  final void Function() onScanLocalFolders;
  final void Function(Map<String, dynamic> listInfo) onChangeCover;
  final void Function(Map<String, dynamic> listInfo) onResetCover;
  const MyListMenu({
    super.key,
    required this.onRename,
    required this.onSort,
    required this.onDuplicateMusic,
    required this.onImport,
    required this.onExport,
    required this.onSync,
    required this.onSelectLocalFile,
    required this.onRemove,
    required this.onScanLocalFolders,
    required this.onChangeCover,
    required this.onResetCover,
  });
  @override
  State<MyListMenu> createState() => MyListMenuState();
}

class MyListMenuState extends State<MyListMenu> {
  bool _showing = false;

  /// 打开列表菜单；菜单正在显示时忽略。[anchor] 为触发控件的屏幕矩形，同时给了 [preview] 时以上下文菜单（长按）展示。
  /// [onSelectSongs] 非空时顶部多一组「选择」（歌曲列表页进入多选）。
  Future<void> show(MyListSelectInfo selectInfo, {Rect? anchor, Widget? preview, VoidCallback? onSelectSongs}) async {
    if (_showing || !mounted) return;
    _showing = true;
    try {
      final sections = _sections(selectInfo.listInfo, onSelectSongs != null);
      final action = preview != null && anchor != null
          ? await showIosContextMenu<String>(context: context, sections: sections, anchor: anchor, preview: preview)
          : await showIosPullDownMenu<String>(context: context, sections: sections, anchor: anchor);
      if (!mounted || action == null) return;
      if (action == 'select') {
        onSelectSongs?.call();
      } else {
        _handleMenuPress(selectInfo, action);
      }
    } finally {
      _showing = false;
    }
  }

  List<IosMenuSection<String>> _sections(Map<String, dynamic> listInfo, bool withSelect) {
    final id = listInfo['id'];
    final builtIn = id == ListIds.defaultList || id == ListIds.love;
    final source = listInfo['source']?.toString();
    final notFetching = listState.fetchingListStatus[id] != true;
    final canSync = !builtIn && source != null && musicSdk[source]?.songList != null && notFetching;
    return [
      if (withSelect)
        IosMenuSection([IosMenuItem('select', i18n.t('list_select'), icon: CupertinoIcons.checkmark_circle)]),
      IosMenuSection([
        if (!builtIn) IosMenuItem('rename', i18n.t('list_rename'), icon: CupertinoIcons.pencil),
        IosMenuItem('cover', i18n.t('list_cover_change'), icon: CupertinoIcons.photo),
        if (hasListCover(id)) IosMenuItem('cover_reset', i18n.t('list_cover_reset'), icon: CupertinoIcons.arrow_counterclockwise),
        IosMenuItem('sort', i18n.t('list_sort'), icon: CupertinoIcons.arrow_up_arrow_down),
        IosMenuItem('duplicateMusic', i18n.t('lists__duplicate'), icon: CupertinoIcons.doc_on_doc),
      ]),
      IosMenuSection([
        if (notFetching) IosMenuItem('local_file', i18n.t('list_select_local_file'), icon: CupertinoIcons.folder_badge_plus),
        if (localFolderListsSupported) IosMenuItem('local_folder', i18n.t('list_local_folder_scan'), icon: CupertinoIcons.folder),
        if (canSync) IosMenuItem('sync', i18n.t('list_sync'), icon: CupertinoIcons.arrow_clockwise),
        IosMenuItem('import', i18n.t('list_import'), icon: CupertinoIcons.square_arrow_down),
        IosMenuItem('export', i18n.t('list_export'), icon: CupertinoIcons.square_arrow_up),
      ]),
      if (!builtIn)
        IosMenuSection([IosMenuItem('remove', i18n.t('list_delete'), icon: CupertinoIcons.trash, destructive: true)])
      else
        IosMenuSection([IosMenuItem('hide', i18n.t('list_hide'), icon: CupertinoIcons.eye_slash)]),
    ];
  }

  void _handleMenuPress(MyListSelectInfo s, String action) {
    final callbacks = widget;
    switch (action) {
      case 'rename':
        callbacks.onRename(s.listInfo);
      case 'sort':
        callbacks.onSort(s.listInfo);
      case 'duplicateMusic':
        callbacks.onDuplicateMusic(s.listInfo);
      case 'import':
        callbacks.onImport(s.listInfo, s.index);
      case 'export':
        callbacks.onExport(s.listInfo, s.index);
      case 'sync':
        callbacks.onSync(s.listInfo);
      case 'local_file':
        callbacks.onSelectLocalFile(s.listInfo, s.index);
      case 'cover':
        callbacks.onChangeCover(s.listInfo);
      case 'cover_reset':
        callbacks.onResetCover(s.listInfo);
      case 'local_folder':
        callbacks.onScanLocalFolders();
      case 'remove':
        callbacks.onRemove(s.listInfo);
      case 'hide':
        setSystemListHidden(s.listInfo['id'].toString(), true);
    }
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
