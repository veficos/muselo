import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../../../../components/common/badge.dart';

import '../../../../../components/common/button.dart';
import '../../../../../components/common/dialog.dart';
import '../../../../../components/common/text.dart';
import '../../../../../components/ios/ios_states.dart';
import '../../../../../components/ios/ios_theme.dart';
import '../../../../../core/list.dart';
import '../../../../../core/player/play_queue.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../theme/theme.dart';
import '../../../../../utils/pixel_ratio.dart';
import '../../../../../utils/legacy_string.dart' show legacyJsonEqual;
import '../music_list/list_action.dart' as music_action;
import 'utils.dart';
import '../../../../../utils/frame.dart';
import '../../../../../theme/tokens/tokens.dart';

/// 从按组排列的重复项 [list] 中移除 [index] 处的条目并返回被移除的条目（原地修改 [list]）。
///
/// 若移除后该组只剩一首，就不再算重复，连同剩下的那一首一起移除。
List<DuplicateMusicItem> _handleRemoveList(
  List<DuplicateMusicItem> list,
  int index,
) {
  final prev = index > 0 ? list[index - 1] : null;
  final cur = list[index];
  final next = index + 1 < list.length ? list[index + 1] : null;
  var count = 1;
  if (prev?.group != cur.group) {
    if (next?.group == cur.group &&
        (index + 2 < list.length ? list[index + 2].group : null) != cur.group)
      count = 2;
  } else if (next?.group != cur.group) {
    if (prev?.group == cur.group &&
        (index - 2 >= 0 ? list[index - 2].group : null) != cur.group) {
      index -= 1;
      count = 2;
    }
  }
  final removed = list.sublist(index, index + count);
  list.removeRange(index, index + count);
  return removed;
}

class _DuplicateList extends StatefulWidget {
  final String listId;
  const _DuplicateList({required this.listId});
  @override
  State<_DuplicateList> createState() => _DuplicateListState();
}

// 某个列表的重复歌曲清单。行组件按 id 缓存，只有数据、位置或选中状态变化时才重建。
class _DuplicateListState extends State<_DuplicateList> {
  List<DuplicateMusicItem> _list = [], _selectedList = [], _selectedRef = [];
  final _selectionUpdates = <DuplicateMusicItem>[];
  bool _ownUpdatePending = false, _eagerSelection = true;
  final _rows =
      <
        String,
        ({DuplicateMusicItem info, int index, bool selected, Widget widget})
      >{};

  @override
  void initState() {
    super.initState();
    _handleFilterList(widget.listId);
  }

  @override
  void didUpdateWidget(covariant _DuplicateList oldWidget) {
    super.didUpdateWidget(oldWidget);
    _eagerSelection = !_ownUpdatePending;
    if (oldWidget.listId != widget.listId) _handleFilterList(widget.listId);
  }

  void _handleFilterList(String listId) {
    getListMusics(listId).then((list) {
      if (!mounted) return;
      filterDuplicateMusic(list).then((items) {
        if (!mounted) return;
        setState(() {
          _list = items;
          _setSelected([]);
        });
      });
    });
  }

  void _handlePlay(String listId, DuplicateMusicItem info) {
    final music = info.musicInfo;
    getListMusics(listId).then((list) {
      final index = list.indexWhere(
        (m) => legacyJsonEqual(m['id'], music['id']),
      );
      if (index >= 0) playMyList(listId, index);
    });
  }

  void _setSelected(List<DuplicateMusicItem> selected) {
    _ownUpdatePending = true;
    _eagerSelection = false;
    _selectionUpdates.clear();
    _selectedList = _selectedRef = selected;
  }

  /// 移除：有多选时走批量确认并在完成后从展示列表剔除；否则立即从展示列表移除这一行（必要时连带落单项），
  /// 并在下一帧删除列表中的这首歌。
  void _handleRemovePress(String listId, int index) {
    final list = _list, selected = _selectedRef;
    if (selected.isNotEmpty) {
      music_action.handleRemove(
        listId,
        list[index].musicInfo,
        selected.map((m) => m.musicInfo).toList(),
        () {
          final next = [...list];
          for (final item in selected) {
            final index = next.indexOf(item);
            if (index >= 0) _handleRemoveList(next, index);
          }
          _list = next;
          _setSelected([]);
          if (mounted) setState(() {});
        },
      );
      return;
    }
    final next = [...list], current = list[index];
    final removed = _handleRemoveList(next, index);
    _setSelected([...selected]..removeWhere(removed.contains));
    requestAnimationFrame(
      () => removeListMusics(listId, [current.musicInfo['id']]),
    );
    _list = next;
    if (mounted) setState(() {});
  }

  // 选中切换：没有待处理的自身更新时立即生效；否则先入队，在下一次 build 中按顺序回放，避免连续点击丢失。
  void _handleSelect(DuplicateMusicItem info) {
    if (!mounted) return;
    if (_eagerSelection) {
      final next = [..._selectedList];
      if (!next.remove(info)) next.add(info);
      _selectedList = _selectedRef = next;
    } else {
      _selectionUpdates.add(info);
    }
    _eagerSelection = false;
    _ownUpdatePending = true;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    for (final item in _selectionUpdates) {
      final next = [..._selectedList];
      if (!next.remove(item)) next.add(item);
      _selectedList = _selectedRef = next;
    }
    _selectionUpdates.clear();
    _ownUpdatePending = false;
    final ids = _list.map((m) => m.id).toSet();
    _rows.removeWhere((id, _) => !ids.contains(id));
    if (_list.isEmpty) {
      return IosEmptyState(
        icon: CupertinoIcons.music_note_list,
        title: context.t('no_item'),
        inline: true,
      );
    }
    final listId = widget.listId;
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.6,
      ),
      child: ListView.builder(
        shrinkWrap: true,
        itemCount: _list.length,
        itemExtent: scaleSizeH(56),
        itemBuilder: (context, index) {
          final info = _list[index],
              selected = _selectedList.contains(_list[index]);
          final cached = _rows[info.id];
          if (cached != null &&
              identical(cached.info, info) &&
              cached.index == index &&
              cached.selected == selected)
            return cached.widget;
          final row = _DuplicateRow(
            key: ValueKey(info.id),
            info: info,
            isSelected: selected,
            onSelect: () => _handleSelect(info),
            onPlay: () => _handlePlay(listId, info),
            onRemove: () => _handleRemovePress(listId, index),
          );
          _rows[info.id] = (
            info: info,
            index: index,
            selected: selected,
            widget: row,
          );
          return row;
        },
      ),
    );
  }
}

// 重复歌曲的一行：歌名、歌手 · 专辑、来源徽标与时长，以及播放 / 移除按钮。
class _DuplicateRow extends StatelessWidget {
  final DuplicateMusicItem info;
  final bool isSelected;
  final VoidCallback onSelect, onPlay, onRemove;
  const _DuplicateRow({
    super.key,
    required this.info,
    required this.isSelected,
    required this.onSelect,
    required this.onPlay,
    required this.onRemove,
  });

  Widget _iconButton(IconData icon, Color color, String label, VoidCallback onPress) => Semantics(
        label: label,
        child: MuseloTouchableOpacity(
          onPress: onPress,
          child: SizedBox(
            width: IosMetrics.touchTarget,
            height: IosMetrics.touchTarget,
            child: Icon(icon, size: scaleSizeW(22), color: color),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final theme = context.theme, m = info.musicInfo;
    final album = m['meta']?['albumName']?.toString() ?? '';
    // iOS 列表行：点按整行切换选中并以底色标记；右侧为播放 / 移除两个 44pt 图标按钮
    return Container(
      color: isSelected
          ? theme.tokens.selectedBackground
          : MuseloColors.transparent,
      child: Row(
        children: [
          Expanded(
            child: MuseloButton(
              onPress: () => onSelect(),
              child: Padding(
                padding: EdgeInsetsDirectional.only(
                  start: IosMetrics.rowInset,
                  end: MuseloSpace.xs,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          MuseloText('${m['name']}', size: IosType.ptBody, color: theme.tokens.label, numberOfLines: 1),
                          Padding(
                            padding: EdgeInsets.only(top: scaleSizeH(2)),
                            child: MuseloText(
                              '${m['singer']}${album.isNotEmpty ? ' · $album' : ''}',
                              size: IosType.ptFootnote,
                              color: theme.tokens.labelSecondary,
                              numberOfLines: 1,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        // 与歌曲列表行一致的来源徽标
                        MuseloSourceBadge('${m['source']}'),
                        MuseloText(
                          '${m['interval'] ?? ''}',
                          size: MuseloType.ptCaption,
                          color: theme.tokens.labelTertiary,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          _iconButton(CupertinoIcons.play_circle, theme.tokens.accent, context.t('play'), onPlay),
          Padding(
            padding: EdgeInsetsDirectional.only(end: MuseloSpace.xs),
            child: _iconButton(CupertinoIcons.minus_circle, theme.tokens.destructive, context.t('delete'), onRemove),
          ),
        ],
      ),
    );
  }
}

// 重复歌曲弹窗；关闭后清空列表名以卸载内容。
class _DuplicateModal extends StatefulWidget {
  const _DuplicateModal({super.key});
  @override
  State<_DuplicateModal> createState() => _DuplicateModalState();
}

class _DuplicateModalState extends State<_DuplicateModal> {
  final _dialogKey = GlobalKey<MuseloDialogState>();
  Map<String, dynamic> _info = {};
  void show(Map<String, dynamic> info) {
    if (mounted && !identical(_info, info)) setState(() => _info = info);
    requestAnimationFrameWhenMounted(_dialogKey, () => _dialogKey.currentState?.setVisible(true));
  }

  @override
  Widget build(BuildContext context) {
    final info = _info, name = _info['name']?.toString() ?? '';
    // 不传 width：内容铺满 sheet 并贴顶排列；传了 width 时 MuseloDialog 会把内容整体垂直居中，上方留出大片空白
    return MuseloDialog(
      key: _dialogKey,
      title: context.t('list_duplicate_title'),
      onHide: () => requestAnimationFrame(() {
        if (mounted) setState(() => _info = {...info, 'name': ''});
      }),
      child: name.isEmpty
          ? const SizedBox.shrink()
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                // 弹窗标题为「重复歌曲」，列表名作副标题
                Padding(
                  padding: EdgeInsets.only(bottom: scaleSizeH(10)),
                  child: MuseloText(name, size: IosType.ptFootnote, color: context.theme.tokens.labelSecondary, textAlign: TextAlign.center, numberOfLines: 1),
                ),
                _DuplicateList(listId: info['id'].toString()),
              ],
            ),
    );
  }
}

/// 「重复歌曲」入口组件：通过 State 的 show(listInfo) 打开指定列表的重复歌曲弹窗。
class DuplicateMusic extends StatefulWidget {
  const DuplicateMusic({super.key});
  @override
  State<DuplicateMusic> createState() => DuplicateMusicState();
}

  // 懒挂载弹窗：首次 show 时才创建 [_DuplicateModal]。
class DuplicateMusicState extends State<DuplicateMusic> {
  final _modalKey = GlobalKey<_DuplicateModalState>();
  bool _visible = false, _renderedVisible = false;
  void Function(Map<String, dynamic>) get show {
    final visible = _renderedVisible;
    return (info) {
      if (visible) {
        _modalKey.currentState?.show(info);
      } else {
        if (mounted && !_visible) setState(() => _visible = true);
        requestAnimationFrameWhenMounted(_modalKey, () => _modalKey.currentState?.show(info));
      }
    };
  }

  @override
  Widget build(BuildContext context) {
    _renderedVisible = _visible;
    return _visible ? _DuplicateModal(key: _modalKey) : const SizedBox.shrink();
  }
}
