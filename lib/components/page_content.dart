import 'dart:math';

import 'package:flutter/widgets.dart';

import '../desktop/shell/content_frame.dart';
import '../store/common/hook.dart';
import '../theme/theme.dart';
import '../utils/pixel_ratio.dart';
import 'common/image_background.dart';
import 'common/status_bar.dart';
import 'size_view.dart';

/// 普通页面的根容器：铺设页面背景（自定义背景图模糊 + 半透明遮罩，或主题背景图 + 主背景色），再放入页面内容。
///
/// 在桌面外壳中按窗口坐标铺背景（见 [DesktopContentFrame]），使其与侧边栏、标题栏下方的背景无缝衔接。
class PageContent extends StatelessWidget {
  final Widget child;

  /// 是否在内容底部避让系统导航栏。路由根不再套底部 SafeArea（背景要铺到导航栏下方），
  /// 因此默认由这里避让；首页传 false，改由 HomeChromeInset 处理。
  final bool bottomSafeArea;
  const PageContent({super.key, required this.child, this.bottomSafeArea = true});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    // 背景按整个窗口大小绘制，并按内容区在窗口中的位置反向偏移，再裁剪到内容区。
    final frame = DesktopContentFrame.maybeOf(context);
    final windowSize = frame?.windowSize ?? MediaQuery.sizeOf(context);
    final left = -(frame?.origin.dx ?? 0);
    final top = -(frame?.origin.dy ?? 0);
    final blurRadius = max(scaleSizeAbsHR(18), 10).toDouble();
    final child = bottomSafeArea ? SafeArea(top: false, left: false, right: false, child: this.child) : this.child;
    return MuseloStatusBar(
      child: Stack(children: [
        if (frame == null) const Positioned.fill(child: SizeView()),
        BgPicBuilder(builder: (context, pic) {
          if (pic != null && pic.isNotEmpty) {
            return ClipRect(
              child: Stack(children: [
                Positioned(
                  left: left,
                  top: top,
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
                left: left,
                top: top,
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
