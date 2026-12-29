import 'dart:async';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderProxyBox;
import 'package:flutter/gestures.dart' show Drag;


import '../../components/common/song_artwork.dart';
import '../../components/glass/glass.dart';
import '../../desktop/shell/controls.dart' show DesktopIconButton;
import '../../utils/music_sdk/index.dart' show musicSdk;
import '../../utils/platform_features.dart' show isDesktopPlatform;
import '../../components/ios/ios_states.dart';
import '../../components/common/text.dart';
import '../../components/page_content.dart';
import '../../config/constant.dart';
import '../../core/comment_voice.dart';
import '../../core/common.dart';
import '../../lang/i18n.dart';
import '../../models/types.dart';
import '../../config/legacy_values.dart' show legacyTruthy;
import '../../utils/legacy_string.dart' show legacyString, legacyJsonEqual;
import '../../utils/legacy_undefined.dart' show legacyProperty;
import '../../utils/frame.dart';
import '../../store/player/state.dart';
import '../../theme/theme.dart';
import '../../utils/pixel_ratio.dart';
import '../../utils/tools.dart';
import 'comment_list_page.dart';
import 'components/header.dart';
import '../../components/glass/glass_segmented.dart';
import '../../theme/tokens/tokens.dart';

// 分段顺序：最新在前、热门在后，默认打开「最新」。
const _tabs = ['new', 'hot'];

// 下载任务（带 progress）的歌曲信息在 metadata.musicInfo 里，普通歌曲直接返回。
MusicInfo? _getMusicInfo(Map<String, dynamic>? musicInfo) {
  if (musicInfo == null) return null;
  if (musicInfo.containsKey('progress'))
    return asMap(asMap(musicInfo['metadata'])['musicInfo']);
  return musicInfo;
}

/// 歌曲评论页：歌曲卡片、最新/热门分段和两个评论列表。
///
/// 本地和网盘歌曲不支持评论，平台没有评论接口时直接显示空状态。
class Comment extends StatefulWidget {
  final String componentId;

  /// 从歌单菜单「歌曲评论」进入时携带的目标歌曲；为空时取正在播放的歌曲。
  final Map<String, dynamic>? musicInfo;
  const Comment({super.key, required this.componentId, this.musicInfo});
  @override
  State<Comment> createState() => _CommentState();
}

class _CommentState extends State<Comment> {
  final _pageController = PageController();
  final _controllers = [for (final _ in _tabs) ScrollController()];

  // 页头已上移的距离：从 0（完全展开）到歌曲卡片高度（卡片移出、分段控件吸顶）。
  final _collapse = ValueNotifier<double>(0);
  double _cardHeight = 0;
  double _tabsHeight = 0;
  Drag? _headerDrag;
  String _activeId = 'new';
  late MusicInfo? _musicInfo = widget.musicInfo != null
      ? _getMusicInfo(asMap(widget.musicInfo))
      : _getMusicInfo(playerState.playMusicInfoMusicInfo);
  dynamic _hotTotal = 0;
  dynamic _newTotal = 0;

  @override
  void initState() {
    super.initState();
    final componentId = widget.componentId;
    for (final c in _controllers) {
      c.addListener(_handleScroll);
    }
    requestLayoutFrame(
      () => scheduleMicrotask(() {
        if (mounted) setComponentId(ComponentIds.comment, componentId);
      }),
    );
  }

  @override
  void dispose() {
    _headerDrag?.cancel();
    _pageController.dispose();
    for (final c in _controllers) {
      c.dispose();
    }
    _collapse.dispose();
    // 离开评论页时停掉正在播放的语音评论；因语音而暂停的歌曲会恢复播放。
    CommentVoicePlayer.instance.stop();
    super.dispose();
  }

  ScrollController get _activeController => _controllers[_tabs.indexOf(_activeId)];

  void _handleScroll() {
    final c = _activeController;
    if (!c.hasClients || _cardHeight == 0) return;
    final collapse = c.offset.clamp(0.0, _cardHeight);
    _collapse.value = collapse;
    // 另一个标签页仍停在页头范围内时让它跟着对齐，这样切换标签时页头不会跳动。
    for (final other in _controllers) {
      if (identical(other, c) || !other.hasClients) continue;
      final p = other.position;
      if (p.pixels < _cardHeight && (p.pixels - collapse).abs() > 0.5) {
        other.jumpTo(collapse.clamp(p.minScrollExtent, p.maxScrollExtent));
      }
    }
  }

  void _handlePageChanged(int i) {
    setState(() => _activeId = _tabs[i]);
    _handleScroll();
  }

  void _setHeaderSize({double? card, double? tabs}) {
    if ((card == null || card == _cardHeight) && (tabs == null || tabs == _tabsHeight)) return;
    setState(() {
      if (card != null) _cardHeight = card;
      if (tabs != null) _tabsHeight = tabs;
    });
    _handleScroll();
  }

  // 把页头上的拖动转交给当前列表的滚动位置。
  void _handleHeaderDragStart(DragStartDetails details) {
    final c = _activeController;
    if (!c.hasClients) return;
    _headerDrag?.cancel();
    _headerDrag = c.position.drag(details, () => _headerDrag = null);
  }

  void _toggleTab(String id) {
    setState(() => _activeId = id);
    _handleScroll();
    final page = _tabs.indexOf(id);
    if (MuseloMotion.reduceMotion(context)) {
      _pageController.jumpToPage(page);
      return;
    }
    _pageController.animateToPage(
      page,
      duration: MuseloMotion.standard,
      curve: MuseloMotion.standardCurve,
    );
  }

  // 切换到正在播放的歌曲；已经是同一首时只提示。
  void _refreshComment() {
    final playerMusicInfo = _getMusicInfo(playerState.playMusicInfoMusicInfo);
    if (playerMusicInfo == null) return;
    if (_musicInfo != null &&
        legacyJsonEqual(
          legacyProperty(_musicInfo, 'id'),
          legacyProperty(playerMusicInfo, 'id'),
        )) {
      toast(i18n.t('comment_refresh', {'name': _musicInfo!.name}));
      return;
    }
    setState(() => _musicInfo = playerMusicInfo);
  }

  @override
  Widget build(BuildContext context) {
    final musicInfo = _musicInfo;
    if (musicInfo == null) {
      // 没有可查看评论的歌曲时仍保留导航栏以便返回，正文给出说明。
      return PageContent(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const CommentHeader(),
          Expanded(
            child: IosEmptyState(icon: CupertinoIcons.chat_bubble_2, title: context.t('comment_not support')),
          ),
        ]),
      );
    }
    final gutter = MuseloSpace.gutter;
    Widget body;
    if (musicInfo.source == 'local' || musicInfo.source == 'cloud') {
      body = Expanded(
        child: IosEmptyState(icon: CupertinoIcons.chat_bubble_2, title: context.t('comment_not support')),
      );
    } else if (musicSdk[musicInfo.source]?.comment == null) {
      // 平台没有评论接口（例如听友FM），直接显示没有评论，不发请求。
      body = Expanded(
        child: IosEmptyState(icon: CupertinoIcons.chat_bubble_2, title: context.t('comment_empty')),
      );
    } else {
      final labels = {
        'hot': context.t('comment_tab_hot', {
          'total': legacyTruthy(_hotTotal) ? '(${legacyString(_hotTotal)})' : '',
        }),
        'new': context.t('comment_tab_new', {
          'total': legacyTruthy(_newTotal) ? '(${legacyString(_newTotal)})' : '',
        }),
      };
      Widget page(int i) {
        final isHot = _tabs[i] == 'hot';
        return CommentListPage(
          key: ValueKey(_tabs[i]),
          isHot: isHot,
          musicInfo: musicInfo,
          controller: _controllers[i],
          topPadding: _cardHeight + _tabsHeight,
          onUpdateTotal: (t) {
            if (!mounted) return;
            setState(() => isHot ? _hotTotal = t : _newTotal = t);
          },
        );
      }

      final tabs = Padding(
        padding: EdgeInsetsDirectional.fromSTEB(gutter, MuseloSpace.sm, gutter, MuseloSpace.xs),
        child: GlassSegmented<String>(
          values: _tabs,
          selected: _activeId,
          labelOf: (id) => labels[id]!,
          onChanged: _toggleTab,
          expand: true,
          height: 32,
        ),
      );
      // 整页滚动：歌曲卡片和分段控件叠在列表上方，随当前标签页的滚动距离一起上移，
      // 卡片完全移出后分段控件吸附在导航栏下方。列表从页头底边开始裁剪，滚到分段控件后面的评论被裁掉，
      // 因此页头不需要铺底色，在壁纸主题下也不突兀。
      body = Expanded(
        child: ValueListenableBuilder<double>(
          valueListenable: _collapse,
          builder: (context, collapse, _) {
            final headerBottom = _cardHeight + _tabsHeight - collapse;
            return Stack(children: [
              Positioned.fill(
                child: ClipRect(
                  clipper: _TopClipper(headerBottom),
                  child: PageView(
                    controller: _pageController,
                    allowImplicitScrolling: true,
                    onPageChanged: _handlePageChanged,
                    // allowImplicitScrolling 让两个标签页在进入时都加载，标签上直接显示各自的评论数。
                    children: [for (var i = 0; i < _tabs.length; i++) page(i)],
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: -collapse,
                // 在页头上竖向拖动也会滚动当前标签页的列表，整屏任意位置都能滑动。
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onVerticalDragStart: _handleHeaderDragStart,
                  onVerticalDragUpdate: (d) => _headerDrag?.update(d),
                  onVerticalDragEnd: (d) {
                    _headerDrag?.end(d);
                    _headerDrag = null;
                  },
                  onVerticalDragCancel: () {
                    _headerDrag?.cancel();
                    _headerDrag = null;
                  },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _SizeReporter(
                        onSize: (s) => _setHeaderSize(card: s.height),
                        child: _SongCard(musicInfo: musicInfo, onRefresh: _refreshComment),
                      ),
                      _SizeReporter(onSize: (s) => _setHeaderSize(tabs: s.height), child: tabs),
                    ],
                  ),
                ),
              ),
            ]);
          },
        ),
      );
    }
    return PageContent(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CommentHeader(musicInfo: musicInfo),
          if (musicInfo.source == 'local') _SongCard(musicInfo: musicInfo, onRefresh: _refreshComment),
          body,
        ],
      ),
    );
  }
}

// 评论页顶部的歌曲卡片：封面、歌名和歌手，以及切换到正在播放歌曲的刷新按钮。
class _SongCard extends StatelessWidget {
  final MusicInfo musicInfo;
  final VoidCallback onRefresh;
  const _SongCard({required this.musicInfo, required this.onRefresh});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final gutter = MuseloSpace.gutter;
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(gutter, MuseloSpace.xs, gutter, MuseloSpace.xs),
      child: Row(children: [
        SongArtwork(musicInfo: musicInfo, size: 52),
        SizedBox(width: MuseloSpace.md),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            MuseloText(musicInfo.name, size: MuseloType.ptBody, fontWeight: MuseloType.semibold, color: theme.tokens.label, numberOfLines: 1),
            if (musicInfo.singer.isNotEmpty) ...[
              SizedBox(height: scaleSizeH(2)),
              MuseloText(musicInfo.singer, size: MuseloType.ptText, color: theme.tokens.labelSecondary, numberOfLines: 1),
            ],
          ]),
        ),
        SizedBox(width: MuseloSpace.sm),
        if (isDesktopPlatform)
          DesktopIconButton(
            label: context.t('comment_refresh_playing'),
            onTap: onRefresh,
            child: Icon(CupertinoIcons.arrow_clockwise, size: 16, color: theme.tokens.labelSecondary),
          )
        else
          GlassIconButton(
            'available_updates',
            size: 36,
            iconSize: 17,
            shadow: false,
            semanticLabel: context.t('comment_refresh_playing'),
            onPress: onRefresh,
          ),
      ]),
    );
  }
}

// 只保留 [top] 以下的部分，滚到吸顶分段控件后面的评论不再显示。
class _TopClipper extends CustomClipper<Rect> {
  final double top;
  const _TopClipper(this.top);
  @override
  Rect getClip(Size size) => Rect.fromLTRB(0, top.clamp(0.0, size.height), size.width, size.height);
  @override
  bool shouldReclip(_TopClipper oldClipper) => oldClipper.top != top;
}

// 尺寸变化后在下一帧回报子组件尺寸；页头高度决定列表顶部留白和可收起距离。
class _SizeReporter extends SingleChildRenderObjectWidget {
  final ValueChanged<Size> onSize;
  const _SizeReporter({required this.onSize, required super.child});
  @override
  RenderObject createRenderObject(BuildContext context) => _RenderSizeReporter(onSize);
  @override
  void updateRenderObject(BuildContext context, _RenderSizeReporter renderObject) => renderObject.onSize = onSize;
}

class _RenderSizeReporter extends RenderProxyBox {
  _RenderSizeReporter(this.onSize);
  ValueChanged<Size> onSize;
  Size? _reported;
  @override
  void performLayout() {
    super.performLayout();
    if (size == _reported) return;
    _reported = size;
    final s = size;
    WidgetsBinding.instance.addPostFrameCallback((_) => onSize(s));
  }
}
