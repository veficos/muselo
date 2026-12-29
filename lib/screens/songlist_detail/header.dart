import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';
import '../../utils/platform_features.dart' show isDesktopPlatform;

import '../../components/ios/ios_theme.dart';

import '../../components/common/image.dart';
import '../../components/ios/ios_nav_bar.dart';
import '../../lang/i18n.dart';
import '../../store/common/state.dart';
import '../../components/common/text.dart';
import '../../navigation/navigation.dart' as navigations;
import '../../theme/theme.dart';
import '../../utils/pixel_ratio.dart';
import '../../utils/legacy_undefined.dart' show legacyNullish;
import '../../core/album.dart' show isAlbumListId;
import '../../core/singer.dart' show isSingerListId;
import 'action_bar.dart';
import 'state.dart';
import '../../theme/tokens/tokens.dart';

/// 详情页头展示的歌单信息，详情加载完成后通过 [SonglistDetailHeaderState.setInfo] 更新。
class DetailInfo {
  final String name;
  final String desc;
  final String playCount;
  final String? imgUrl;
  const DetailInfo({
    this.name = '',
    this.desc = '',
    this.playCount = '',
    this.imgUrl,
  });
}

/// 封面右下角的播放次数角标，出现时淡入并上移。数值只取首次构建时的值。
class _CountText extends StatefulWidget {
  final String count;
  const _CountText(this.count);
  @override
  State<_CountText> createState() => _CountTextState();
}

class _CountTextState extends State<_CountText> {
  late final String _count = widget.count;
  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeInOut,
      builder: (context, v, child) => Opacity(
        opacity: v,
        child: Transform.translate(
          offset: Offset(0, 10 * (1 - v)),
          child: child,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(MuseloRadius.scaled(scaleSizeW(10))),
        child: Container(
          padding: EdgeInsets.symmetric(horizontal: scaleSizeW(7), vertical: scaleSizeH(2)),
          color: theme.tokens.artworkScrim,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(CupertinoIcons.play_fill, size: scaleSizeW(9), color: theme.tokens.onArtwork),
            SizedBox(width: scaleSizeW(3)),
            MuseloText(_count, size: MuseloType.ptCaption2, fontWeight: MuseloType.semibold, color: theme.tokens.onArtwork, numberOfLines: 1),
          ]),
        ),
      ),
    );
  }
}

/// 歌单封面，与列表页封面共享 Hero 动画。
/// 页面入场转场完成前不更新图片、不显示播放次数，避免 Hero 飞行中图片突变。
class _Pic extends StatefulWidget {
  final String componentId;
  final String playCount;
  final String? imgUrl;
  const _Pic({required this.componentId, required this.playCount, this.imgUrl});
  @override
  State<_Pic> createState() => _PicState();
}

class _PicState extends State<_Pic> {
  late String? _pic = widget.imgUrl;
  bool _animated = false;
  void Function()? _cancel;

  void _onAppeared() {
    if (mounted && !_animated) setState(() => _animated = true);
  }

  @override
  void initState() {
    super.initState();
    _cancel = navigations.onNavigationComponentDidAppear(
      widget.componentId,
      _onAppeared,
    );
  }

  @override
  void didUpdateWidget(covariant _Pic oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.componentId != widget.componentId) {
      _cancel?.call();
      _cancel = navigations.onNavigationComponentDidAppear(
        widget.componentId,
        _onAppeared,
      );
    }
    if (_animated) _pic = widget.imgUrl;
  }

  @override
  void dispose() {
    _cancel?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_animated) _pic = widget.imgUrl;
    final info = useListInfo(context);
    final w = isDesktopPlatform ? 184.0 : (MediaQuery.sizeOf(context).width * 0.56).clamp(scaleSizeW(160), scaleSizeW(240)).toDouble();
    final radius = BorderRadius.circular(MuseloRadius.scaled(w * 0.06));
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [BoxShadow(color: context.colors.artworkShadow, offset: const Offset(0, 12), blurRadius: 30)],
      ),
      child: SizedBox(
        width: w,
        height: w,
        child: Stack(
          children: [
            MuseloImage(
              url: _pic,
              width: w,
              height: w,
              borderRadius: radius,
              heroTag: 'songlistDetail_pic_from_${info['id']}',
            ),
            if (widget.playCount.isNotEmpty && _animated)
              Positioned(
                right: scaleSizeW(8),
                bottom: scaleSizeW(8),
                child: _CountText(widget.playCount),
              ),
          ],
        ),
      ),
    );
  }
}

/// 歌单详情页头：类别标题、封面、歌单名、可展开的简介以及 [ActionBar]。
/// 手机端为居中竖排并带导航栏；PC 端封面在左、文字和按钮在右，返回由窗口标题栏提供。
class SonglistDetailHeader extends StatefulWidget {
  final String componentId;

  /// 导航栏右侧「选择」按钮的回调，进入多选（与排行榜「⋯ › 选择」、歌曲菜单「选择」一致）；为 null 时不显示。
  final VoidCallback? onSelect;
  const SonglistDetailHeader({super.key, required this.componentId, this.onSelect});
  @override
  State<SonglistDetailHeader> createState() => SonglistDetailHeaderState();
}

class SonglistDetailHeaderState extends State<SonglistDetailHeader> {
  DetailInfo? _detailInfo;

  /// 详情加载完成后更新页头信息。
  void setInfo(DetailInfo info) {
    if (mounted) setState(() => _detailInfo = info);
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final info = useListInfo(context);
    final d = _detailInfo ??= DetailInfo(
      imgUrl: legacyNullish(info['img']) ? null : info['img'].toString(),
    );
    final gutter = MuseloSpace.gutter;
    if (isDesktopPlatform) {
      // PC 版式：不画页内导航栏，返回按钮在窗口标题栏。
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          _Pic(componentId: widget.componentId, playCount: d.playCount, imgUrl: d.imgUrl),
          const SizedBox(width: 24),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              MuseloText(context.t(_kindTitleKey(useListInfo(context)['id']?.toString() ?? '')), size: 12, fontWeight: MuseloType.semibold, color: theme.tokens.labelSecondary),
              const SizedBox(height: 4),
              Semantics(
                header: true,
                child: MuseloText(d.name, size: MuseloType.ptDisplay, fontWeight: MuseloType.bold, color: theme.tokens.label, numberOfLines: 2),
              ),
              if (d.desc.trim().isNotEmpty) ...[const SizedBox(height: 6), _Desc(d.desc.trim())],
              const SizedBox(height: 14),
              const ActionBar(),
            ]),
          ),
        ]),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        IosNavBar(
          title: context.t(_kindTitleKey(useListInfo(context)['id']?.toString() ?? '')),
          onBack: () => navigations.pop(commonState.componentIds['songlistDetail']),
          trailing: widget.onSelect == null ? null : IosBarTextButton(context.t('list_select'), onPress: widget.onSelect),
        ),
        SizedBox(height: MuseloSpace.md),
        Center(
          child: _Pic(
            componentId: widget.componentId,
            playCount: d.playCount,
            imgUrl: d.imgUrl,
          ),
        ),
        Padding(
          padding: EdgeInsetsDirectional.fromSTEB(gutter, MuseloSpace.lg, gutter, 0),
          child: Semantics(
            header: true,
            child: MuseloText(
              d.name,
              size: MuseloType.ptTitle3,
              fontWeight: MuseloType.bold,
              color: theme.tokens.label,
              numberOfLines: 2,
              textAlign: TextAlign.center,
            ),
          ),
        ),
        if (d.desc.trim().isNotEmpty)
          Padding(
            padding: EdgeInsetsDirectional.fromSTEB(gutter, MuseloSpace.xs, gutter, 0),
            child: _Desc(d.desc.trim()),
          ),
        SizedBox(height: MuseloSpace.sm),
        const ActionBar(),
        Padding(
          padding: EdgeInsetsDirectional.only(start: gutter),
          child: SizedBox(height: IosMetrics.hairline(context), child: ColoredBox(color: theme.tokens.separator)),
        ),
      ],
    );
  }
}

/// 歌单简介：默认显示三行，点按展开 / 收起（类似 iOS 音乐的「更多」）。
class _Desc extends StatefulWidget {
  final String text;
  const _Desc(this.text);
  @override
  State<_Desc> createState() => _DescState();
}

class _DescState extends State<_Desc> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => setState(() => _expanded = !_expanded),
      child: AnimatedSize(
        duration: MuseloMotion.of(context, MuseloMotion.standard),
        curve: MuseloMotion.standardCurve,
        alignment: Alignment.topCenter,
        child: MuseloText(
          widget.text,
          size: MuseloType.ptLabel,
          color: theme.tokens.labelSecondary,
          numberOfLines: _expanded ? null : 3,
          textAlign: isDesktopPlatform ? TextAlign.start : TextAlign.center,
        ),
      ),
    );
  }
}

/// 根据列表 id 选择类别标题的 i18n 键：歌手、专辑或普通歌单。
String _kindTitleKey(String id) => isSingerListId(id)
    ? 'singer_title'
    : isAlbumListId(id)
        ? 'album_title'
        : 'search_type_songlist';
