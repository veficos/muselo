import 'dart:math';

import 'package:flutter/widgets.dart';

import '../store/common/hook.dart';
import '../theme/theme.dart';
import '../utils/pixel_ratio.dart';
import 'common/image_background.dart';
import 'common/status_bar.dart';
import 'size_view.dart';

class PageContent extends StatelessWidget {
  final Widget child;

  /// Muselo：路由根不再套底部 SafeArea，背景铺到导航栏下方；内容默认在这里避让导航栏。
  /// 首页传 false，由 HomeChromeInset 处理。
  final bool bottomSafeArea;
  const PageContent({super.key, required this.child, this.bottomSafeArea = true});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final windowSize = MediaQuery.sizeOf(context);
    final blurRadius = max(scaleSizeAbsHR(18), 10).toDouble();
    final child = bottomSafeArea ? SafeArea(top: false, left: false, right: false, child: this.child) : this.child;
    return MuseloStatusBar(
      child: Stack(children: [
        const Positioned.fill(child: SizeView()),
        BgPicBuilder(builder: (context, pic) {
          if (pic != null && pic.isNotEmpty) {
            return ClipRect(
              child: Stack(children: [
                Positioned(
                  left: 0,
                  top: 0,
                  width: windowSize.width,
                  height: windowSize.height,
                  child: MuseloImageBackground(
                    source: pic,
                    backgroundColor: theme.color('c-content-background'),
                    blurRadius: blurRadius,
                    child: Opacity(opacity: 0.76, child: ColoredBox(color: theme.color('c-content-background'))),
                  ),
                ),
                Positioned.fill(child: child),
              ]),
            );
          }
          return ClipRect(
            child: Stack(children: [
              Positioned(
                left: 0,
                top: 0,
                width: windowSize.width,
                height: windowSize.height,
                child: MuseloImageBackground(source: theme.bgImage, backgroundColor: theme.color('c-content-background')),
              ),
              Positioned.fill(child: ColoredBox(color: theme.color('c-main-background'), child: child)),
            ]),
          );
        }),
      ]),
    );
  }
}
