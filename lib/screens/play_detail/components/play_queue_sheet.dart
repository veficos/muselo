import 'package:flutter/widgets.dart';

import '../../../components/common/badge.dart';
import '../../../components/common/button.dart';
import '../../../components/common/my_list_icon.dart' show myListName;
import '../../../components/common/popup.dart';
import '../../../components/common/song_artwork.dart';
import '../../../components/common/text.dart';
import '../../../components/ios/ios_list.dart';
import '../../../components/ios/ios_theme.dart';
import '../../../components/online_list/list_item.dart' show qualityTag;
import '../../../core/player/play_info.dart' show getList;
import '../../../core/player/player.dart' show playList;
import '../../../lang/i18n.dart';
import '../../../store/list/state.dart';
import '../../../store/player/hook.dart';
import '../../../store/player/state.dart';
import '../../../theme/theme.dart';
import '../../../theme/tokens/tokens.dart';
import '../../../utils/pixel_ratio.dart';

/// 播放队列面板：上面是「稍后播放」，下面是正在播放的列表，当前歌曲高亮；轻点列表里的歌直接播放。
/// 每行显示封面（当前歌曲叠播放标记）、歌名、音质与来源徽标、歌手和时长。
/// 打开时把当前歌曲滚到可见位置。
class PlayQueueSheet extends StatefulWidget {
  const PlayQueueSheet({super.key});
  @override
  State<PlayQueueSheet> createState() => PlayQueueSheetState();
}

class PlayQueueSheetState extends State<PlayQueueSheet> {
  final _popupKey = GlobalKey<MuseloPopupState>();
  ScrollController? _scroll;
  bool _open = false;

  double get _rowHeight => scaleSizeH(64);

  void show() {
    final list = getList(playerState.playerListId);
    final id = playerState.playMusicInfoMusicInfo?['id'];
    final index = id == null ? -1 : list.indexWhere((m) => m['id'] == id);
    _scroll?.dispose();
    // 当前歌曲上方留两行，看得到上下文。
    _scroll = ScrollController(initialScrollOffset: index > 2 ? (index - 2) * _rowHeight : 0);
    setState(() => _open = true);
    _popupKey.currentState?.setVisible(true);
  }

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  String _listName(BuildContext context, dynamic id) {
    for (final l in [...listState.allList, ...listState.userList, listState.tempList]) {
      if (l['id'] == id) return myListName(context, l);
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height * 0.62;
    return MuseloPopup(
      key: _popupKey,
      title: context.t('player_queue'),
      maxWidth: scaleSizeW(600),
      tintAmount: IosCard.tintAmount,
      onHide: () => setState(() => _open = false),
      child: !_open
          ? const SizedBox.shrink()
          : SizedBox(
              height: height,
              child: TempPlayListBuilder(
                builder: (context, temp) => PlayMusicInfoBuilder(
                  builder: (context, playMusicInfo) {
                    final listId = playerState.playerListId;
                    final list = getList(listId);
                    final current = (playMusicInfo['musicInfo'] as Map?)?['id'];
                    if (list.isEmpty && temp.isEmpty) {
                      return Center(
                        child: MuseloText(context.t('player__idle'), color: context.theme.tokens.labelSecondary),
                      );
                    }
                    return CustomScrollView(controller: _scroll, slivers: [
                      if (temp.isNotEmpty) ...[
                        _Header(title: context.t('play_later'), detail: context.t('player_queue_count', {'num': temp.length})),
                        SliverList.builder(
                          itemCount: temp.length,
                          itemBuilder: (context, i) => _Row(
                            height: _rowHeight,
                            info: (temp[i]['musicInfo'] as Map?)?.cast<String, dynamic>() ?? const {},
                            current: false,
                          ),
                        ),
                      ],
                      if (list.isNotEmpty) ...[
                        _Header(
                          title: context.t('player_queue_from', {'name': _listName(context, listId)}),
                          detail: context.t('player_queue_count', {'num': list.length}),
                        ),
                        SliverFixedExtentList.builder(
                          itemExtent: _rowHeight,
                          itemCount: list.length,
                          itemBuilder: (context, i) => _Row(
                            height: _rowHeight,
                            info: list[i],
                            current: list[i]['id'] == current,
                            onTap: () {
                              if (list[i]['id'] == current) return;
                              IosHaptics.selection();
                              playList(listId, i);
                            },
                          ),
                        ),
                      ],
                    ]);
                  },
                ),
              ),
            ),
    );
  }
}

class _Header extends StatelessWidget {
  final String title;
  final String detail;
  const _Header({required this.title, required this.detail});
  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return SliverToBoxAdapter(
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(scaleSizeW(18), MuseloSpace.sm, scaleSizeW(18), MuseloSpace.xs),
        child: Row(children: [
          Expanded(
            child: MuseloText(title, size: IosType.ptSubhead, fontWeight: MuseloType.semibold, color: theme.tokens.label, numberOfLines: 1),
          ),
          MuseloText(detail, size: IosType.ptFootnote, color: theme.tokens.labelSecondary),
        ]),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  final double height;
  final Map<String, dynamic> info;
  final bool current;
  final VoidCallback? onTap;
  const _Row({required this.height, required this.info, required this.current, this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final name = info['name']?.toString() ?? '';
    final singer = info['singer']?.toString() ?? '';
    final interval = info['interval']?.toString() ?? '';
    final source = (info['source']?.toString() ?? '').toUpperCase();
    final (tagType, tagText) = qualityTag(context, info);
    final fg = current ? theme.tokens.accent : theme.tokens.label;
    return Semantics(
      button: onTap != null,
      selected: current,
      child: MuseloTouchableOpacity(
        activeOpacity: 0.6,
        onPress: onTap,
        child: Container(
          height: height - scaleSizeH(4),
          margin: EdgeInsets.symmetric(horizontal: scaleSizeW(8), vertical: scaleSizeH(2)),
          padding: EdgeInsets.symmetric(horizontal: scaleSizeW(10)),
          decoration: current
              ? ShapeDecoration(color: theme.tokens.accentWash, shape: RoundedSuperellipseBorder(borderRadius: BorderRadius.circular(MuseloRadius.scaled(scaleSizeW(12)))))
              : null,
          child: Row(children: [
            if (info.isNotEmpty) SongArtwork(key: ValueKey(info['id']), musicInfo: info, size: 44, active: current),
            SizedBox(width: MuseloSpace.md),
            Expanded(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                MuseloText(name, size: IosType.ptBody, fontWeight: current ? MuseloType.semibold : MuseloType.regular, color: fg, numberOfLines: 1),
                SizedBox(height: scaleSizeH(3)),
                Row(children: [
                  if (tagType != null) MuseloBadge(tagText, type: tagType),
                  if (source.isNotEmpty) MuseloBadge(source, type: 'tertiary'),
                  Flexible(
                    child: MuseloText(singer, size: IosType.ptFootnote, color: theme.tokens.labelSecondary, numberOfLines: 1),
                  ),
                ]),
              ]),
            ),
            if (interval.isNotEmpty) ...[
              SizedBox(width: MuseloSpace.sm),
              MuseloText(interval, size: IosType.ptFootnote, color: current ? theme.tokens.accent : theme.tokens.labelTertiary, numberOfLines: 1),
            ],
          ]),
        ),
      ),
    );
  }
}
