import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../components/common/my_list_icon.dart' show myListName;
import '../../core/common.dart' show setNavActiveId;
import '../../core/player/play_info.dart' show getList;
import '../../core/player/player.dart' show playList;
import '../../lang/i18n.dart';
import '../../navigation/navigation.dart' show popToHomeScreen;
import '../../screens/home/views/mylist/index.dart' show requestOpenMyList;
import '../../store/list/state.dart';
import '../../store/player/hook.dart';
import '../../store/player/state.dart';
import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import 'controls.dart';

/// 播放队列抽屉是否打开。
final ValueNotifier<bool> desktopQueueVisible = ValueNotifier(false);

/// 打开或关闭播放队列抽屉。
void toggleDesktopQueue() => desktopQueueVisible.value = !desktopQueueVisible.value;

/// 队列行高；初始滚动位置的计算依赖它，也依赖分组标题高 32。
const double _rowHeight = 40;

/// 桌面播放队列：从窗口右侧滑出的抽屉（类似网易云音乐的「播放列表」面板），夹在顶栏与底部播放条之间，不遮挡播放控制。
/// 上方是「稍后播放」，下方是正在播放的列表，当前歌曲用强调色标出；双击播放。
/// 点抽屉外、再点队列按钮、Esc 或 ⇧⌘P / Ctrl+Shift+P 关闭。[top]/[bottom] 为抽屉上下边距。
class DesktopQueuePanel extends StatelessWidget {
  final double top;
  final double bottom;
  const DesktopQueuePanel({super.key, required this.top, required this.bottom});

  @override
  Widget build(BuildContext context) {
    final duration = MuseloMotion.of(context, MuseloMotion.standard);
    return ValueListenableBuilder<bool>(
      valueListenable: desktopQueueVisible,
      builder: (context, open, _) => Stack(children: [
        if (open)
          Positioned.fill(
            top: top,
            bottom: bottom,
            child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => desktopQueueVisible.value = false),
          ),
        Positioned(
          top: top,
          bottom: bottom,
          right: 0,
          width: DesktopMetrics.queuePanel,
          child: IgnorePointer(
            ignoring: !open,
            child: AnimatedSlide(
              offset: open ? Offset.zero : const Offset(1.05, 0),
              duration: duration,
              curve: MuseloMotion.standardCurve,
              child: AnimatedOpacity(
                opacity: open ? 1 : 0,
                duration: duration,
                child: open ? const _Panel() : const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

class _Panel extends StatefulWidget {
  const _Panel();
  @override
  State<_Panel> createState() => _PanelState();
}

class _PanelState extends State<_Panel> {
  late final ScrollController _scroll;

  @override
  void initState() {
    super.initState();
    // 打开时把当前歌曲滚到可见位置，上方留两行作为上下文。偏移按固定行高和分组标题高计算。
    final list = getList(playerState.playerListId);
    final id = playerState.playMusicInfoMusicInfo?['id'];
    final index = id == null ? -1 : list.indexWhere((m) => m['id'] == id);
    final temp = playerState.tempPlayList.length;
    final before = temp > 0 ? 32.0 + temp * _rowHeight : 0.0;
    _scroll = ScrollController(initialScrollOffset: index > 2 ? before + 32 + (index - 2) * _rowHeight : 0);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _showList(dynamic listId) {
    desktopQueueVisible.value = false;
    unawaited(popToHomeScreen());
    setNavActiveId('nav_love');
    requestOpenMyList(listId, skipGrid: true);
  }

  String _listName(BuildContext context, dynamic id) {
    for (final l in [...listState.allList, ...listState.userList, listState.tempList]) {
      if (l['id'] == id) return myListName(context, l);
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.theme.tokens;
    return Container(
      decoration: BoxDecoration(
        color: Color.alphaBlend(tokens.surface, tokens.background.withValues(alpha: 1)),
        border: Border(left: BorderSide(color: tokens.separator, width: 0.5)),
        boxShadow: [BoxShadow(color: tokens.shadow, blurRadius: 24, offset: const Offset(-6, 0))],
      ),
      child: TempPlayListBuilder(
        builder: (context, temp) => PlayMusicInfoBuilder(
          builder: (context, playMusicInfo) {
            final listId = playerState.playerListId;
            final list = getList(listId);
            final current = (playMusicInfo['musicInfo'] as Map?)?['id'];
            final total = list.length + temp.length;
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: EdgeInsets.fromLTRB(desktopCloseLeading ? 10 : 18, 16, desktopCloseLeading ? 18 : 10, 10),
                // 关闭按钮与窗口关闭按钮同侧（见 controls.dart 的 desktopCloseLeading）。
                child: Row(children: [
                  if (desktopCloseLeading) ...[DesktopCloseButton(onTap: () => desktopQueueVisible.value = false), const SizedBox(width: 6)],
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: DesktopText(context.t('player_queue'), size: 15, fontWeight: MuseloType.bold, color: tokens.label, numberOfLines: 1),
                    ),
                  ),
                  // 正在播放的是收藏中的列表（通常就是「播放列表」）时提供「在列表中显示」：
                  // 抽屉只用于快速查看，排序、多选和批量操作都在列表页里做。
                  if (listState.allList.any((l) => l['id'] == listId)) ...[
                    DesktopIconButton(
                      label: context.t('player_show_in_list'),
                      onTap: () => _showList(listId),
                      child: Icon(CupertinoIcons.arrow_up_right_square, size: 16, color: tokens.labelSecondary),
                    ),
                    const SizedBox(width: 4),
                  ],
                  if (!desktopCloseLeading) DesktopCloseButton(onTap: () => desktopQueueVisible.value = false),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                child: DesktopText(context.t('player_queue_count', {'num': total}), size: 11, color: tokens.labelTertiary),
              ),
              Container(height: 0.5, color: tokens.separator),
              Expanded(
                child: total == 0
                    ? Center(child: DesktopText(context.t('player__idle'), size: 13, color: tokens.labelSecondary))
                    : CustomScrollView(controller: _scroll, slivers: [
                        if (temp.isNotEmpty) ...[
                          SliverToBoxAdapter(child: _Section(title: context.t('play_later'))),
                          SliverFixedExtentList.builder(
                            itemExtent: _rowHeight,
                            itemCount: temp.length,
                            itemBuilder: (context, i) => _Row(
                              info: (temp[i]['musicInfo'] as Map?)?.cast<String, dynamic>() ?? const {},
                              current: false,
                            ),
                          ),
                        ],
                        if (list.isNotEmpty) ...[
                          SliverToBoxAdapter(child: _Section(title: context.t('player_queue_from', {'name': _listName(context, listId)}))),
                          SliverFixedExtentList.builder(
                            itemExtent: _rowHeight,
                            itemCount: list.length,
                            itemBuilder: (context, i) => _Row(
                              info: list[i],
                              current: list[i]['id'] == current,
                              onActivate: () {
                                if (list[i]['id'] != current) playList(listId, i);
                              },
                            ),
                          ),
                        ],
                        const SliverToBoxAdapter(child: SizedBox(height: 12)),
                      ]),
              ),
            ]);
          },
        ),
      ),
    );
  }
}

/// 分组标题（稍后播放 / 来自某列表）。
class _Section extends StatelessWidget {
  final String title;
  const _Section({required this.title});

  @override
  Widget build(BuildContext context) => Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 18),
        alignment: AlignmentDirectional.bottomStart,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: DesktopText(title, size: 11, fontWeight: MuseloType.semibold, color: context.theme.tokens.labelTertiary, numberOfLines: 1),
        ),
      );
}

/// 队列中的一首歌；[onActivate] 为双击时的动作，稍后播放里的歌不可双击。
class _Row extends StatefulWidget {
  final Map<String, dynamic> info;
  final bool current;
  final VoidCallback? onActivate;
  const _Row({required this.info, required this.current, this.onActivate});
  @override
  State<_Row> createState() => _RowState();
}

class _RowState extends State<_Row> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final tokens = context.theme.tokens;
    final info = widget.info;
    final current = widget.current;
    final nameColor = current ? tokens.accent : tokens.label;
    return Semantics(
      button: widget.onActivate != null,
      selected: current,
      label: '${info['name'] ?? ''} ${info['singer'] ?? ''}',
      excludeSemantics: true,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onDoubleTap: widget.onActivate,
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 8),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: _hover ? tokens.highlight : null,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(children: [
              SizedBox(
                width: 18,
                child: current ? Icon(CupertinoIcons.speaker_2_fill, size: 12, color: tokens.accent) : null,
              ),
              const SizedBox(width: 6),
              Expanded(
                flex: 3,
                child: DesktopText(info['name']?.toString() ?? '', size: 13, color: nameColor, numberOfLines: 1),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: DesktopText(info['singer']?.toString() ?? '', size: 12, color: current ? tokens.accent : tokens.labelSecondary, numberOfLines: 1),
              ),
              const SizedBox(width: 10),
              DesktopText(
                info['interval']?.toString() ?? '',
                size: 11,
                color: tokens.labelTertiary,
                style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
