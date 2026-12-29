import 'package:flutter/widgets.dart';

import '../../components/ios/ios_pull_down_menu.dart' show pickIosMenuItemByLabel;
import '../../lang/i18n.dart';
import '../song_row.dart' show DesktopSongRow, desktopSongSelection;

// macOS 菜单栏「歌曲」菜单：对歌曲列表中的选中项（[desktopSongSelection]）执行操作。
//
// 各页面（我的列表、在线列表、本地音乐、下载、网盘）的右键菜单内容和处理函数各不相同，「添加到」还依赖页面自己的弹窗。
// 为了与右键菜单行为完全一致，这里不重新实现，而是找到选中歌曲对应的 [DesktopSongRow]（多选时取最近点选的那一行）：
// 「播放」调用它的双击 / 回车动作；其余项让它照常弹出右键菜单（多行选中时是整组菜单，与右键一致），
// 再由 [pickIosMenuItemByLabel] 直接选中同名菜单项（菜单不会显示出来）。页面菜单里没有的项什么也不做。

/// 菜单栏各项对应的右键菜单项文字键（各页面的右键菜单都使用这些键）。
const desktopSongMenuPlayLater = 'play_later';
const desktopSongMenuAddTo = 'add_to';
const desktopSongMenuDownload = 'cloud_download_song';
const desktopSongMenuShare = 'copy_name';
const desktopSongMenuShowInFolder = 'desktop_show_in_folder';

/// 菜单作用的那首歌：最近点选的行（键盘焦点所在）；它不在选中集合里时取选中的第一首。
Object? get _target {
  final sel = desktopSongSelection;
  if (sel.isEmpty) return null;
  final lead = sel.lead;
  return lead != null && sel.contains(lead) ? lead : sel.itemsInOrder().first;
}

/// 是否有选中的歌曲，菜单项据此启用 / 禁用。
bool get desktopHasSelectedSong => !desktopSongSelection.isEmpty;

/// 选中的歌曲是磁盘上的文件（本地音乐、已下载），可以「在文件夹中显示」。
bool get desktopSelectedSongIsFile {
  final item = _target;
  if (item is! Map) return false;
  final meta = item['meta'];
  return meta is Map && (meta['filePath']?.toString().isNotEmpty ?? false);
}

/// 选中的歌曲来自在线平台或网盘，可以下载（本地文件不提供「下载」）。
bool get desktopSelectedSongDownloadable {
  final item = _target;
  return item is Map && item['source'] != 'local';
}

/// 在当前界面中找到显示选中歌曲的那一行及其屏幕矩形（作为右键菜单的锚点）。
/// 只在从菜单栏点选时遍历一次元素树；该行已不在界面上（切走了页面）时返回 null。
(DesktopSongRow, Rect)? _selectedRow() {
  final item = _target;
  final root = WidgetsBinding.instance.rootElement;
  if (item == null || root == null) return null;
  (DesktopSongRow, Rect)? found;
  void visit(Element e) {
    if (found != null) return;
    final w = e.widget;
    if (w is DesktopSongRow && !w.selectMode && identical(w.item, item)) {
      final box = e.renderObject;
      if (box is RenderBox && box.attached && box.hasSize) {
        found = (w, box.localToGlobal(Offset.zero) & box.size);
        return;
      }
    }
    e.visitChildren(visit);
  }

  root.visitChildren(visit);
  return found;
}

/// 「播放」：与双击该行相同。
void desktopPlaySelectedSong() => _selectedRow()?.$1.onActivate();

/// 执行选中行右键菜单中文字为 `t(labelKey)` 的那一项。
void desktopSelectedSongAction(String labelKey) {
  final row = _selectedRow();
  if (row == null) return;
  final (widget, anchor) = row;
  final sel = desktopSongSelection;
  final multi = widget.onSelectionContextMenu;
  // 与右键一致：这一行属于多行选中时弹出整组的菜单。
  pickIosMenuItemByLabel(i18n.t(labelKey), () {
    if (multi != null && sel.length > 1 && sel.contains(widget.item)) {
      multi(sel.itemsInOrder(widget.rows), anchor);
    } else {
      widget.onContextMenu(anchor);
    }
  });
}
