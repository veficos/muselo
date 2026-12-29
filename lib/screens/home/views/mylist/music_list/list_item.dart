import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../../../../components/common/badge.dart';
import '../../../../../components/common/button.dart';
import '../../../../../components/common/icon.dart';
import '../../../../../components/ios/ios_pull_down_menu.dart' show iosMenuAnchorOf;
import '../../../../../desktop/song_row.dart';
import '../../../../../desktop/song_table.dart' show desktopTrackFileName, desktopTrackRowHeight, showFileNameSettingKey;
import '../../../../../store/setting/hook.dart' show SettingValueBuilder;
import '../../../../../utils/platform_features.dart' show isDesktopPlatform;
import '../../../../../components/common/song_artwork.dart';
import '../../../../../components/common/text.dart';
import '../../../../../components/ios/ios_theme.dart';
import '../../../../../config/constant.dart';
import '../../../../../lang/i18n.dart';
import '../../../../../models/types.dart';
import '../../../../../store/common/hook.dart';
import '../../../../../theme/theme.dart';
import '../../../../../utils/pixel_ratio.dart';
import '../../../../../theme/tokens/tokens.dart';

/// 歌曲行高：桌面用表格行高，移动端按屏幕缩放。
double get musicItemHeight => isDesktopPlatform ? desktopTrackRowHeight : scaleSizeH(listItemHeight);

/// 「我的列表」中的一行歌曲（移动端）：封面、歌名/歌手、可选时长与「⋯」按钮。
///
/// [active] 表示正在播放；来源不受支持时整行半透明。
class MusicListItem extends StatefulWidget {
  final MusicInfo item;
  final int index;
  final bool active;
  final bool isSelected;
  final double width;
  final bool isShowAlbumName;
  final bool isShowInterval;

  /// 多选模式：行首显示勾选圆圈，隐藏行尾「⋯」，轻点切换选中。
  final bool selectMode;

  /// 是否显示来源徽标（仅当列表混有多个来源时）。
  final bool showSource;
  final void Function(MusicInfo item, int index) onPress;

  /// 长按；参数为整行的屏幕矩形，用作上下文菜单的预览位置。
  final void Function(MusicInfo item, int index, Rect? rowRect) onLongPress;

  /// 点击行尾「⋯」；参数为按钮的屏幕矩形。
  final void Function(MusicInfo item, int index, Rect? anchor) onShowMenu;

  /// 是否由本行自己处理长按弹菜单。可拖拽排序的行由 [DragReorderItem] 处理长按（没拖动就松手时弹菜单），需关掉。
  final bool longPressMenu;
  const MusicListItem({
    super.key,
    required this.item,
    required this.index,
    required this.active,
    required this.isSelected,
    required this.width,
    required this.isShowAlbumName,
    required this.isShowInterval,
    required this.onPress,
    required this.onLongPress,
    required this.onShowMenu,
    this.selectMode = false,
    this.showSource = true,
    this.longPressMenu = true,
  });
  @override
  State<MusicListItem> createState() => _MusicListItemState();
}

class _MusicListItemState extends State<MusicListItem> {
  final _moreKey = GlobalKey();
  final _rowKey = GlobalKey();
  late MusicListItem _rendered;
  Widget? _child;

  @override
  void initState() {
    super.initState();
    _rendered = widget;
  }

  @override
  void didUpdateWidget(covariant MusicListItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(_rendered.item, widget.item) ||
        _rendered.index != widget.index ||
        _rendered.isShowAlbumName != widget.isShowAlbumName ||
        _rendered.isShowInterval != widget.isShowInterval ||
        _rendered.active ||
        widget.active ||
        _rendered.isSelected != widget.isSelected ||
        _rendered.selectMode != widget.selectMode ||
        _rendered.showSource != widget.showSource ||
        _rendered.longPressMenu != widget.longPressMenu) {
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
  // 缓存构建结果：只有影响外观的属性变化（或行处于/曾处于播放中）时才重建，长列表滚动更省。
  Widget build(BuildContext context) => _child ??= _build(context, _rendered);

  /// 包装行的交互。手机：点按播放、长按弹出带预览的菜单；
  /// 桌面：单击选中、双击播放、右键在指针处弹出菜单（见 [DesktopSongRow]）。
  Widget _pressable(MusicListItem props, MusicInfo item, Widget child) {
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
      onLongPress: props.selectMode || !props.longPressMenu
          ? null
          : () => props.onLongPress(item, props.index, _rowKey.currentContext == null ? null : iosMenuAnchorOf(_rowKey.currentContext!)),
      child: child,
    );
  }

  Widget _build(BuildContext context, MusicListItem props) {
    final theme = context.theme;
    final item = props.item;
    final active = props.active;
    final selectMode = props.selectMode;
    return AssertApiSupportBuilder(
      source: item.source,
      builder: (context, isSupported) => Opacity(
        opacity: isSupported ? 1 : 0.5,
        child: Container(
          key: _rowKey,
          width: props.width,
          height: musicItemHeight,
          padding: EdgeInsetsDirectional.only(end: scaleSizeW(2)),
          color: props.isSelected
              ? theme.tokens.selectedBackground
              : MuseloColors.transparent,
          child: Row(
            children: [
              Expanded(
                // 按下时整行底色高亮（iOS 列表行风格），而不是整行变淡。
                // 多选时选中状态同时用勾选圆圈和语义 selected 表达，不只依赖底色。
                child: Semantics(
                  selected: selectMode ? props.isSelected : null,
                  child: _pressable(
                    props,
                    item,
                    Row(
                      children: [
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
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: MuseloSpace.md),
                          child: SongArtwork(musicInfo: item, size: 40, active: active),
                        ),
                        Expanded(child: MusicListItemText(item: item, active: active, isShowAlbumName: props.isShowAlbumName, showSource: props.showSource)),
                        if (props.isShowInterval)
                          Padding(
                            padding: EdgeInsetsDirectional.only(end: selectMode ? MuseloSpace.lg : 0),
                            child: MuseloText(
                              item.interval ?? '',
                              size: MuseloType.ptCaption,
                              numberOfLines: 1,
                              color: active
                                  ? theme.tokens.accent.withValues(alpha: 0.6)
                                  : theme.tokens.labelTertiary,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              if (!selectMode)
                Semantics(
                  button: true,
                  label: i18n.t('list_more'),
                  child: MuseloTouchableOpacity(
                    key: _moreKey,
                    onPress: () {
                      final ctx = _moreKey.currentContext;
                      props.onShowMenu(item, props.index, ctx == null ? null : iosMenuAnchorOf(ctx));
                    },
                    child: Container(
                      height: musicItemHeight,
                      constraints: BoxConstraints(minWidth: IosMetrics.touchTarget),
                      padding: EdgeInsets.symmetric(horizontal: MuseloSpace.md),
                      alignment: Alignment.center,
                      child: MuseloIcon(
                        'dots-vertical',
                        color: theme.tokens.labelSecondary,
                        size: 17,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 列表行的两行文字：歌名；来源徽标 + 「歌手 · 专辑」。
class MusicListItemText extends StatelessWidget {
  final MusicInfo item;
  final bool active;
  final bool isShowAlbumName;
  final bool showSource;
  const MusicListItemText({super.key, required this.item, required this.active, required this.isShowAlbumName, required this.showSource});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final album = item.meta['albumName']?.toString() ?? '';
    final singer = '${item.singer}${isShowAlbumName && album.isNotEmpty ? ' · $album' : ''}';
    return Padding(
      padding: EdgeInsetsDirectional.only(end: scaleSizeW(2)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          MuseloTitleWithOrigin(
            source: item.source,
            title: MuseloText(
              item.name,
              numberOfLines: 1,
              color: active ? theme.tokens.accent : theme.tokens.label,
            ),
          ),
          Padding(
            padding: EdgeInsets.only(top: scaleSizeH(3)),
            child: Row(
              children: [
                if (showSource) MuseloSourceBadge(item.source),
                Flexible(
                  // 开启「显示文件名」时，本地/网盘歌曲在歌手名后追加文件名（无文件名时不追加）。
                  child: SettingValueBuilder<bool>(
                    settingKey: showFileNameSettingKey,
                    builder: (context, showFileName) {
                      final file = showFileName ? desktopTrackFileName({'meta': item.meta}) : '';
                      return MuseloText(
                        file.isEmpty ? singer : '$singer · $file',
                        size: MuseloType.ptCaption,
                        numberOfLines: 1,
                        color: active ? theme.tokens.accent.withValues(alpha: 0.8) : theme.tokens.labelSecondary,
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 上下文菜单中的歌曲预览：与列表行相同的封面和文字，不含「⋯」按钮。
class MusicListItemPreview extends StatelessWidget {
  final MusicInfo item;
  final bool isShowAlbumName;
  const MusicListItemPreview({super.key, required this.item, required this.isShowAlbumName});

  @override
  Widget build(BuildContext context) => SizedBox(
        height: musicItemHeight,
        child: Row(children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: MuseloSpace.md),
            child: SongArtwork(musicInfo: item, size: 40),
          ),
          Expanded(child: MusicListItemText(item: item, active: false, isShowAlbumName: isShowAlbumName, showSource: true)),
          SizedBox(width: MuseloSpace.md),
        ]),
      );
}
