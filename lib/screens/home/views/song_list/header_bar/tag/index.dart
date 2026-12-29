import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/widgets.dart';

import '../../../../../../components/common/button.dart';
import '../../../../../../components/ios/ios_chip.dart';
import '../../../../../../components/ios/ios_theme.dart';
import '../../../../../../core/songlist.dart';
import '../../../../../../event/app_event.dart';
import '../../../../../../lang/i18n.dart';
import '../../../../../../models/types.dart';
import '../../../../../../store/songlist/pinned_tags.dart';
import '../../../../../../store/songlist/state.dart' show songlistMultiSelectGroups, songlistState;
import '../../../../../../utils/music_sdk/songlist_filter.dart';
import '../../../../../../theme/theme.dart';
import '../../../../../../theme/tokens/tokens.dart';
import '../../../../../../utils/pixel_ratio.dart';

/// 歌单顶栏的分类行：横滑的分类胶囊 + 行尾「浏览分类」入口。
class Tag extends StatefulWidget {
  final void Function(String name, String id) onTagChange;
  const Tag({super.key, required this.onTagChange});
  @override
  State<Tag> createState() => TagState();
}

class TagState extends State<Tag> {
  final _scroll = ScrollController();
  String _source = '';
  String _activeId = '';
  String _activeName = '';

  /// 当前选中的分类 id（「全部」为空串），供顶栏「编辑首页分类」定位。
  String get activeId => _activeId;
  List<({String id, String name})> _hot = [];

  final _chipKeys = <String, GlobalKey>{};
  GlobalKey _keyOf(String id) => _chipKeys.putIfAbsent(id, GlobalKey.new);

  void _handleChange(String name, String id) {
    widget.onTagChange(name, id);
    setState(() {
      _activeId = id;
      _activeName = name;
    });
    _revealActive();
    if (_hot.isEmpty && _source.isNotEmpty) _loadHot(_source);
  }

  /// 把选中的分类滚到横滑栏中间。只滚这一条横滑列表自身：Scrollable.ensureVisible 会连带滚动所有祖先
  /// 滚动容器（包括首页的横向 PageView），整页会先被拖偏再弹回，看起来就像「颤抖」。
  void _revealActive() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final ro = _chipKeys[_activeId]?.currentContext?.findRenderObject();
      if (!mounted || ro == null || !ro.attached || !_scroll.hasClients) return;
      final viewport = RenderAbstractViewport.maybeOf(ro);
      if (viewport == null) return;
      final position = _scroll.position;
      final target = viewport.getOffsetToReveal(ro, 0.5).offset.clamp(position.minScrollExtent, position.maxScrollExtent);
      if ((target - position.pixels).abs() < 1) return;
      if (MuseloMotion.reduceMotion(context)) {
        position.jumpTo(target);
      } else {
        position.animateTo(target, duration: MuseloMotion.of(context, MuseloMotion.control), curve: MuseloMotion.standardCurve);
      }
    });
  }

  /// 多条件筛选的平台返回可多选的组，否则为 null（见 songlist_filter.dart）。
  Set<String>? get _multiGroups => songlistMultiSelectGroups(_source);

  // 多条件筛选时，单个筛选值按组合是否包含它判断选中；含 '|' 的组合 id 与「全部」按整体比较。
  bool _isActive(String id) {
    if (id.isEmpty || _multiGroups == null || id.contains('|')) return id == _activeId;
    return filterTagActive(_activeId, id);
  }

  // 选择分类：多条件筛选的平台上普通筛选标签可组合切换；其余为单选。
  void _select(String name, String id) {
    final multi = _multiGroups;
    if (multi != null && id.isNotEmpty && !id.contains('|')) {
      // 筛选标签：轻点切换选中，并与已选的其他条件组合
      final next = toggleFilterTag(_activeId, id, multi);
      IosHaptics.selection();
      _handleChange(filterTagName(songlistState.tags[_source], next, name), next);
      return;
    }
    if (id == _activeId) return;
    IosHaptics.selection();
    _handleChange(name, id);
  }

  /// 由顶栏同步平台与当前分类；平台变化时清空热门标签、滚回开头并重新加载。
  void setSelectedTagInfo(String source, String name, String activeId) {
    final changed = source != _source;
    setState(() {
      _activeId = activeId;
      _activeName = name;
      _source = source;
      if (changed) {
        _hot = [];
        _chipKeys.clear();
      }
    });
    if (!changed) {
      _revealActive();
      return;
    }
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _loadHot(source);
  }

  /// 加载热门标签；首次加载失败（如网络不通）时，下次选择分类会再重试。
  void _loadHot(String source) {
    getTags(source).then((info) {
      if (!mounted || _source != source) return;
      setState(() {
        _hot = [
          for (final t in asMapList(info['hotTag']))
            if ((t['id']?.toString() ?? '').isNotEmpty) (id: t['id'].toString(), name: t['name']?.toString() ?? ''),
        ];
      });
    }).catchError((_) {});
  }

  void _onPinnedChanged() {
    if (mounted) setState(() {});
  }

  /// 首页分类：用户自定义过就用自定义的，否则用热门标签。
  List<PinnedTag> get _homeTags {
    final tags = customTagsOf(_source) ?? _hot;
    // 多条件筛选的平台只保留新格式（`组:值`）的标签：旧版本固定到首页的分类 id 已失效
    return _multiGroups == null ? tags : [for (final t in tags) if (filterGroupOf(t.id).isNotEmpty) t];
  }

  @override
  void initState() {
    super.initState();
    appEvent.on('songlistTagInfoChange', _handleChange);
    pinnedTagsRevision.addListener(_onPinnedChanged);
    ensurePinnedTagsLoaded();
  }

  @override
  void dispose() {
    appEvent.off('songlistTagInfoChange', _handleChange);
    pinnedTagsRevision.removeListener(_onPinnedChanged);
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final home = _homeTags;
    // 分类行：「全部」+（不在首页分类中的）当前选中分类 + 首页分类。
    final chips = <({String id, String name})>[
      (id: '', name: context.t('songlist_tag_default')),
      if (_activeId.isNotEmpty && !home.any((t) => t.id == _activeId)) (id: _activeId, name: _activeName),
      ...home,
    ];
    // 胶囊外观 32pt、整行 44pt：胶囊上下各留 6pt 可点区域（iOS 推荐 44×44pt 点按区域）
    return SizedBox(
      height: IosMetrics.touchTarget,
      child: Row(children: [
        Expanded(
          // 右端渐隐，提示还能继续横滑
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (rect) => LinearGradient(
              colors: const [Color(0xFFFFFFFF), Color(0xFFFFFFFF), Color(0x00FFFFFF)],
              stops: [0, 1 - MuseloSpace.xl / rect.width.clamp(1, double.infinity), 1],
            ).createShader(rect),
            child: ListView(
              controller: _scroll,
              scrollDirection: Axis.horizontal,
              padding: EdgeInsetsDirectional.only(start: IosMetrics.groupInset, end: MuseloSpace.xl),
              children: [
                for (final c in chips)
                  Padding(
                    key: _keyOf(c.id),
                    padding: EdgeInsetsDirectional.only(end: MuseloSpace.sm),
                    // 胶囊上下的空白也算点中该胶囊；语义由 IosChip 自己提供
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      excludeFromSemantics: true,
                      onTap: () => _select(c.name, c.id),
                      child: Center(
                        child: IosChip(
                          label: c.name,
                          active: _isActive(c.id),
                          onPress: () => _select(c.name, c.id),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        Padding(
          padding: EdgeInsetsDirectional.only(end: IosMetrics.groupInset),
          child: _AllButton(onPress: () {
            appEvent.showSonglistTagList(_source, _activeId);
          }),
        ),
      ]),
    );
  }
}

/// 行尾固定的「浏览分类」入口：次要色网格图标，点按区域 44pt；主题色只留给选中的分类。
class _AllButton extends StatelessWidget {
  final VoidCallback onPress;
  const _AllButton({required this.onPress});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final size = IosMetrics.touchTarget;
    return Semantics(
      button: true,
      label: context.t('songlist_tag_browse'),
      excludeSemantics: true,
      child: MuseloTouchableOpacity(
        activeOpacity: 0.6,
        onPress: onPress,
        child: SizedBox(
          width: size,
          height: size,
          child: Center(child: Icon(CupertinoIcons.square_grid_2x2, size: scaleSizeW(18), color: theme.tokens.labelSecondary)),
        ),
      ),
    );
  }
}
