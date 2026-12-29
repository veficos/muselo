import 'package:flutter/widgets.dart';

import '../../../components/common/image.dart';
import '../../../utils/pixel_ratio.dart';
import '../../../theme/tokens/tokens.dart';

double? _maxImageHeight;

/// 首次使用时计算评论图片的最大高度（依赖屏幕缩放比例，所以延迟到运行时）。
void initializeCommentImageMetrics() {
  _maxImageHeight ??= scaleSizeH(260);
}

/// 评论中的图片。先取得原图尺寸，再按 [maxWidth]（0 表示不限）和最大高度等比缩小；尺寸取到前不占位。
class CommentImage extends StatefulWidget {
  final String url;
  final double maxWidth;
  const CommentImage({super.key, required this.url, required this.maxWidth});
  @override
  State<CommentImage> createState() => _CommentImageState();
}

class _CommentImageState extends State<CommentImage> {
  Size _wh = Size.zero;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant CommentImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url || oldWidget.maxWidth != widget.maxWidth) _load();
  }

  void _load() {
    initializeCommentImageMetrics();
    final maxImageHeight = _maxImageHeight!;
    final maxWidth = widget.maxWidth;
    final url = widget.url;
    getSize(url)
        .then((size) {
          final realWidth = size.width;
          final realHeight = size.height;
          double w = 0, h = 0;
          if (maxWidth > 0 && realWidth > maxWidth) {
            w = maxWidth;
            h = realHeight * (w / realWidth);
            if (h > maxImageHeight) {
              w = realWidth * (maxImageHeight / realHeight);
              h = maxImageHeight;
            }
          } else if (realHeight > maxImageHeight) {
            w = realWidth * (maxImageHeight / realHeight);
            h = maxImageHeight;
          }
          if (mounted) setState(() => _wh = Size(w == 0 ? realWidth : w, h == 0 ? realHeight : h));
        })
        .catchError((_) {
          // ignore: avoid_print
          print('Failed to get size for image: $url');
        });
  }

  @override
  Widget build(BuildContext context) {
    if (_wh.width == 0) return const SizedBox.shrink();
    // 评论图片直接显示，不再需要先点「显示图片」。
    return MuseloImage(
      url: widget.url,
      width: _wh.width,
      height: _wh.height,
      borderRadius: BorderRadius.circular(MuseloRadius.scaled(scaleSizeW(10))),
    );
  }
}
