import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../config/constant.dart';
import '../../lang/i18n.dart';
import '../../theme/theme.dart';
import '../../utils/pixel_ratio.dart';
import '../common/badge.dart';
import '../common/button.dart';
import '../common/icon.dart';
import '../common/song_artwork.dart';
import '../common/text.dart';
import '../ios/ios_pull_down_menu.dart' show iosMenuAnchorOf;
import '../ios/ios_theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../desktop/song_row.dart';
import '../../desktop/song_table.dart' show desktopTrackFileName, desktopTrackRowHeight, showFileNameSettingKey;
import '../../store/setting/hook.dart' show SettingValueBuilder;
import '../../utils/platform_features.dart' show isDesktopPlatform;

/// 在线列表行高：桌面与表格行高一致，手机按 [listItemHeight] 缩放。
double get onlineListItemHeight => isDesktopPlatform ? desktopTrackRowHeight : scaleSizeH(listItemHeight);

/// 计算音质标签（对应旧版 useQualityTag），返回 (徽标类型, 文案)；类型为 null 表示不显示。
///
/// 按 24bit 无损 > 无损（flac / ape）> 320k 高品质的顺序取第一个可用音质。
(String?, String) qualityTag(BuildContext context, Map<String, dynamic> musicInfo) {
  final meta = musicInfo['meta'];
  final q = meta is Map ? meta['_qualitys'] : null;
  if (q is! Map) return (null, '');
  if (q['flac24bit'] != null && q['flac24bit'] != false) return ('secondary', context.t('quality_lossless_24bit'));
  if ((q['flac'] ?? q['ape']) != null && (q['flac'] ?? q['ape']) != false) return ('secondary', context.t('quality_lossless'));
  if (q['320k'] != null && q['320k'] != false) return ('tertiary', context.t('quality_high_quality'));
  return (null, '');
}

/// 手机端在线列表的一行：可选勾选圈 / 名次、封面、两行文字、时长与行尾「⋯」。
///
/// 构建结果会缓存，只有影响显示的属性变化（或依赖变化）时才重建，以减轻长列表滚动的开销；
/// 回调类属性的变化不会触发重建。
class OnlineListItem extends StatefulWidget {
  final Map<String, dynamic> item;
  final int index;
  final bool showSource;

  /// 排行榜：行首显示名次（index + 1），前三名加粗。
  final bool showRank;
  final void Function(Map<String, dynamic> item, int index) onPress;

  /// 长按回调，参数为整行的屏幕矩形（上下文菜单的预览位置）。
  final void Function(Map<String, dynamic> item, int index, Rect? rowRect) onLongPress;

  /// 行尾「⋯」回调，参数为按钮的屏幕矩形。
  final void Function(Map<String, dynamic> item, int index, Rect? anchor) onShowMenu;
  final bool isSelected;

  /// 多选模式：行首显示勾选圆圈、隐藏行尾「⋯」，轻点切换选中，长按不响应。
  final bool selectMode;
  final bool isShowAlbumName;
  final bool isShowInterval;
  const OnlineListItem({
    super.key,
    required this.item,
    required this.index,
    this.showSource = false,
    this.showRank = false,
    required this.onPress,
    required this.onLongPress,
    required this.onShowMenu,
    required this.isSelected,
    this.selectMode = false,
    required this.isShowAlbumName,
    required this.isShowInterval,
  });

  @override
  State<OnlineListItem> createState() => _OnlineListItemState();
}

class _OnlineListItemState extends State<OnlineListItem> {
  final _moreKey = GlobalKey();
  final _rowKey = GlobalKey();
  late OnlineListItem _rendered;
  Widget? _child;

  @override
  void initState() {
    super.initState();
    _rendered = widget;
  }

  @override
  void didUpdateWidget(covariant OnlineListItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(_rendered.item, widget.item) ||
        _rendered.index != widget.index ||
        _rendered.showRank != widget.showRank ||
        _rendered.showSource != widget.showSource ||
        _rendered.isShowAlbumName != widget.isShowAlbumName ||
        _rendered.isShowInterval != widget.isShowInterval ||
        _rendered.isSelected != widget.isSelected ||
        _rendered.selectMode != widget.selectMode) {
      _rendered = widget;
      _child = null;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _child = null;
  }

  @override
  Widget build(BuildContext context) => _child ??= _build(context, _rendered);

  /// 包上交互层。手机：点按播放、长按弹出带预览的菜单。桌面：单击选中、双击播放、右键在指针处弹出菜单（见 [DesktopSongRow]）。
  Widget _pressable(OnlineListItem props, Map<String, dynamic> item, Widget child) {
    if (isDesktopPlatform) {
      return DesktopSongRow(
        item: item,
        selectMode: props.selectMode,
        onActivate: () => props.onPress(item, props.index),
        onContextMenu: (anchor) => props.onShowMenu(item, props.index, anchor),
        child: child,
      );
    }
    return MuseloButton(
      onPress: () => props.onPress(item, props.index),
      onLongPress: props.selectMode
          ? null
          : () {
              final ctx = _rowKey.currentContext;
              props.onLongPress(item, props.index, ctx == null ? null : iosMenuAnchorOf(ctx));
            },
      child: child,
    );
  }

  Widget _build(BuildContext context, OnlineListItem props) {
    final theme = context.theme;
    final item = props.item;
    final selectMode = props.selectMode;
    return Container(
      key: _rowKey,
      height: onlineListItemHeight,
      padding: EdgeInsetsDirectional.only(end: scaleSizeW(2)),
      color: props.isSelected ? theme.tokens.selectedBackground : null,
      child: Row(children: [
        Expanded(
          // iOS 列表行：按下时整行底色高亮，而不是整行变淡。
          // 选中状态同时由行首勾选圆圈与语义 selected 表达，不只依赖底色。
          child: Semantics(
            selected: selectMode ? props.isSelected : null,
            child: _pressable(
              props,
              item,
              Row(children: [
                AnimatedSize(
                  duration: MuseloMotion.of(context, MuseloMotion.fast),
                  curve: MuseloMotion.standardCurve,
                  child: selectMode
                      ? Padding(
                          padding: EdgeInsetsDirectional.only(start: MuseloSpace.md),
                          child: Icon(
                            props.isSelected ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle,
                            size: scaleSizeW(22),
                            color: props.isSelected ? IosColors.tint(theme) : theme.tokens.labelTertiary,
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
                if (props.showRank) OnlineListRank(index: props.index),
                Padding(
                  padding: EdgeInsetsDirectional.only(start: props.showRank ? 0 : MuseloSpace.md, end: MuseloSpace.md),
                  child: SongArtwork(musicInfo: item, size: 40),
                ),
                Expanded(child: OnlineListItemText(item: item, isShowAlbumName: props.isShowAlbumName, showSource: props.showSource)),
                if (props.isShowInterval)
                  Padding(
                    padding: EdgeInsetsDirectional.only(end: selectMode ? MuseloSpace.lg : 0),
                    child: MuseloText(item['interval']?.toString() ?? '', size: MuseloType.ptCaption, color: theme.tokens.labelTertiary, numberOfLines: 1),
                  ),
              ]),
            ),
          ),
        ),
        if (!selectMode)
          Semantics(
            button: true,
            label: '${context.t('list_more')} ${item['name'] ?? ''}',
            excludeSemantics: true,
            child: MuseloTouchableOpacity(
              key: _moreKey,
              onPress: () {
                final ctx = _moreKey.currentContext;
                props.onShowMenu(item, props.index, ctx == null ? null : iosMenuAnchorOf(ctx));
              },
              child: Container(
                height: onlineListItemHeight,
                constraints: BoxConstraints(minWidth: IosMetrics.touchTarget),
                padding: EdgeInsets.symmetric(horizontal: MuseloSpace.md),
                alignment: Alignment.center,
                child: MuseloIcon('dots-vertical', color: theme.tokens.labelSecondary, size: 17),
              ),
            ),
          ),
      ]),
    );
  }
}

/// 排行榜名次，位于行首（名次 → 封面 → 歌名，与 Apple Music 排行榜一致）；等宽数字保证各行对齐，前三名加粗。
class OnlineListRank extends StatelessWidget {
  final int index;
  const OnlineListRank({super.key, required this.index});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final top = index < 3;
    return SizedBox(
      width: scaleSizeW(44),
      child: MuseloText(
        '${index + 1}',
        textAlign: TextAlign.center,
        numberOfLines: 1,
        size: MuseloType.ptText,
        fontWeight: top ? MuseloType.bold : MuseloType.medium,
        color: top ? theme.tokens.label : theme.tokens.labelSecondary,
        style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
      ),
    );
  }
}

/// 歌曲文字两行：歌名；音质 / 来源徽标 + 「歌手 · 专辑」（专辑受 [isShowAlbumName] 控制）。
class OnlineListItemText extends StatelessWidget {
  final Map<String, dynamic> item;
  final bool isShowAlbumName;
  final bool showSource;
  const OnlineListItemText({super.key, required this.item, required this.isShowAlbumName, required this.showSource});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final (tagType, tagText) = qualityTag(context, item);
    final meta = item['meta'] is Map ? item['meta'] as Map : const {};
    final albumName = meta['albumName']?.toString() ?? '';
    final singer = '${item['singer'] ?? ''}${isShowAlbumName && albumName.isNotEmpty ? ' · $albumName' : ''}';
    return Padding(
      padding: EdgeInsetsDirectional.only(end: scaleSizeW(2)),
      child: Column(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
        MuseloTitleWithOrigin(
          source: item['source']?.toString(),
          title: MuseloText(item['name']?.toString() ?? '', numberOfLines: 1, color: theme.tokens.label),
        ),
        Padding(
          padding: EdgeInsets.only(top: scaleSizeH(2)),
          child: Row(children: [
            if (tagType != null) MuseloBadge(tagText, type: tagType),
            if (showSource) MuseloSourceBadge(item['source']?.toString(), type: 'tertiary'),
            Flexible(
              // 「显示文件名」打开时，本地与网盘歌曲在歌手名后接上文件名。
              child: SettingValueBuilder<bool>(
                settingKey: showFileNameSettingKey,
                builder: (context, showFileName) {
                  final file = showFileName ? desktopTrackFileName(item) : '';
                  return MuseloText(file.isEmpty ? singer : '$singer · $file', size: MuseloType.ptCaption, color: theme.tokens.labelSecondary, numberOfLines: 1);
                },
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}

/// 上下文菜单中的歌曲预览：与列表行相同的名次、封面与文字，不带「⋯」。
class OnlineListItemPreview extends StatelessWidget {
  final Map<String, dynamic> item;
  final int index;
  final bool showRank;
  final bool showSource;
  final bool isShowAlbumName;
  const OnlineListItemPreview({
    super.key,
    required this.item,
    required this.index,
    required this.showRank,
    required this.showSource,
    required this.isShowAlbumName,
  });

  @override
  Widget build(BuildContext context) => SizedBox(
        height: onlineListItemHeight,
        child: Row(children: [
          if (showRank) OnlineListRank(index: index),
          Padding(
            padding: EdgeInsetsDirectional.only(start: showRank ? 0 : MuseloSpace.md, end: MuseloSpace.md),
            child: SongArtwork(musicInfo: item, size: 40),
          ),
          Expanded(child: OnlineListItemText(item: item, isShowAlbumName: isShowAlbumName, showSource: showSource)),
          SizedBox(width: MuseloSpace.md),
        ]),
      );
}
