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

double get musicItemHeight => isDesktopPlatform ? desktopTrackRowHeight : scaleSizeH(listItemHeight);

class MusicListItem extends StatefulWidget {
  final MusicInfo item;
  final int index;
  final bool active;
  final bool isSelected;
  final double width;
  final bool isShowAlbumName;
  final bool isShowInterval;

  /// 多选模式：行首显示勾选圆圈、隐藏行尾「⋯」，轻点切换选中。
  final bool selectMode;

  /// 是否显示来源徽标（列表里混有多个来源时才显示）。
  final bool showSource;
  final void Function(MusicInfo item, int index) onPress;

  /// 长按：参数是整行的屏幕矩形（上下文菜单的预览位置）。
  final void Function(MusicInfo item, int index, Rect? rowRect) onLongPress;

  /// 行尾「⋯」：参数是按钮的屏幕矩形。
  final void Function(MusicInfo item, int index, Rect? anchor) onShowMenu;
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
        _rendered.showSource != widget.showSource) {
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

  /// 手机：点按播放、长按弹出带预览的菜单。桌面：单击选中、双击播放、右键在指针处弹出菜单（见 [DesktopSongRow]）。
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
      onLongPress: props.selectMode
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
                // iOS 列表行：按下时整行底色高亮，而不是整行变淡。
                // 选中状态同时用行首的勾选圆圈和语义 selected 表达，不只靠底色。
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

/// 歌名与「来源徽标 + 歌手 · 专辑」两行文字。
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
          MuseloText(
            item.name,
            numberOfLines: 1,
            color: active ? theme.tokens.accent : theme.tokens.label,
          ),
          Padding(
            padding: EdgeInsets.only(top: scaleSizeH(3)),
            child: Row(
              children: [
                if (showSource) MuseloSourceBadge(item.source),
                Flexible(
                  // 「显示文件名」打开时，本地与网盘歌曲在歌手名后面接文件名。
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

/// 上下文菜单里的歌曲预览：和列表行同样的封面与文字，不带「⋯」。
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
