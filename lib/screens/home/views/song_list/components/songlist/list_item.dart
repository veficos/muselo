import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../../../../../components/common/button.dart';
import '../../../../../../config/legacy_values.dart' show legacyTruthy;
import '../../../../../../components/common/image.dart';
import '../../../../../../components/common/text.dart';
import '../../../../../../theme/theme.dart';
import '../../../../../../utils/pixel_ratio.dart';
import '../../../../../../utils/legacy_undefined.dart' show legacyNullish;
import '../../../../../../theme/tokens/tokens.dart';
import '../../../../../../utils/source_name.dart';

/// 一个歌单卡片：方形封面（播放量叠在底部渐变上，聚合时右上角显示来源）、名称与作者。
/// [item] 没有 source 时渲染为同尺寸的空占位。
class SonglistListItem extends StatelessWidget {
  final Map<String, dynamic> item;
  final int index;
  final bool showSource;
  final double width;
  final void Function(Map<String, dynamic> item, int index) onPress;
  const SonglistListItem({super.key, required this.item, required this.index, required this.showSource, required this.width, required this.onPress});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final itemWidth = width - scaleSizeW(15);
    final source = item['source']?.toString() ?? '';
    final margin = EdgeInsets.symmetric(horizontal: scaleSizeW(10), vertical: scaleSizeH(10));
    if (!legacyTruthy(item['source'])) return Container(width: itemWidth, margin: margin);
    void handlePress() => onPress(item, index);
    final count = item['play_count']?.toString() ?? '';
    final author = item['author']?.toString() ?? '';
    final radius = BorderRadius.circular(MuseloRadius.scaled(scaleSizeW(10)));
    return Container(
      width: itemWidth,
      margin: margin,
      child: Semantics(
        button: true,
        label: item['name']?.toString() ?? '',
        child: MuseloTouchableOpacity(
          activeOpacity: 0.7,
          onPress: handlePress,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            DecoratedBox(
              decoration: ShapeDecoration(
                shape: RoundedSuperellipseBorder(borderRadius: radius),
                // 极淡的投影只把封面从背景上托起一点，保持清爽
                shadows: [BoxShadow(color: theme.tokens.artworkShadow.withValues(alpha: 0.08), blurRadius: scaleSizeW(8), offset: Offset(0, scaleSizeH(2)))],
              ),
              child: ClipRSuperellipse(
                borderRadius: radius,
                child: SizedBox.square(
                  dimension: itemWidth,
                  child: Stack(fit: StackFit.expand, children: [
                    MuseloImage(
                      url: legacyNullish(item['img']) ? null : item['img'].toString(),
                      heroTag: 'songlistDetail_pic_from_${item['id']}',
                      width: itemWidth,
                      height: itemWidth,
                    ),
                    if (count.isNotEmpty)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        height: itemWidth * 0.38,
                        child: Container(
                          alignment: Alignment.bottomLeft,
                          padding: EdgeInsetsDirectional.only(start: MuseloSpace.sm, bottom: MuseloSpace.xs + 1),
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [theme.tokens.artworkScrim.withValues(alpha: 0), theme.tokens.artworkScrim.withValues(alpha: (theme.tokens.artworkScrim.a * 1.22).clamp(0.0, 1.0))],
                            ),
                          ),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            Icon(CupertinoIcons.play_fill, size: scaleSizeW(10), color: theme.tokens.onArtwork),
                            SizedBox(width: MuseloSpace.hair),
                            MuseloText(count, size: MuseloType.ptCaption2, fontWeight: MuseloType.semibold, color: theme.tokens.onArtwork, numberOfLines: 1),
                          ]),
                        ),
                      ),
                    if (showSource)
                      Positioned(
                        top: MuseloSpace.xs,
                        right: MuseloSpace.xs,
                        child: Container(
                          padding: EdgeInsets.symmetric(horizontal: MuseloSpace.xs + 1, vertical: scaleSizeH(1)),
                          decoration: ShapeDecoration(color: theme.tokens.artworkScrim, shape: const StadiumBorder()),
                          child: MuseloText(sourceShortName(source), size: MuseloType.ptCaption2, fontWeight: MuseloType.semibold, color: theme.tokens.onArtwork),
                        ),
                      ),
                  ]),
                ),
              ),
            ),
            SizedBox(height: MuseloSpace.sm),
            MuseloText(item['name']?.toString() ?? '', size: MuseloType.ptLabel, fontWeight: MuseloType.regular, color: theme.tokens.label, numberOfLines: 2),
            if (author.isNotEmpty) ...[
              SizedBox(height: scaleSizeH(2)),
              MuseloText(author, size: MuseloType.ptCaption2, color: theme.tokens.labelSecondary, numberOfLines: 1),
            ],
            SizedBox(height: MuseloSpace.xs),
          ]),
        ),
      ),
    );
  }
}
