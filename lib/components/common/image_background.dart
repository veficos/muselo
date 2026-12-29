import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';

import '../../navigation/navigator_key.dart';
import 'image.dart';

/// 以图片为背景的容器：图片铺满并可高斯模糊，[child] 叠在上面。图片加载失败时只显示 [backgroundColor]。
class MuseloImageBackground extends StatelessWidget {
  /// 图片来源 url，规则同 [imageProviderOf]；为 null 时不显示图片。
  final String? source;
  final BoxFit fit;
  final double? width;
  final double? height;
  final Color? backgroundColor;

  /// 模糊半径（对应原 blurRadius），换算为 sigma = 半径 / 2。
  final double blurRadius;
  final Widget? child;
  const MuseloImageBackground({super.key, this.source, this.fit = BoxFit.cover, this.width, this.height, this.backgroundColor, this.blurRadius = 0, this.child});

  @override
  Widget build(BuildContext context) {
    final provider = imageProviderOf(source);
    Widget? img;
    if (provider != null) {
      img = Image(image: provider, fit: fit, width: width, height: height, gaplessPlayback: true, errorBuilder: (c, e, s) => const SizedBox.shrink());
      if (blurRadius > 0) {
        img = ImageFiltered(imageFilter: ImageFilter.blur(sigmaX: blurRadius / 2, sigmaY: blurRadius / 2, tileMode: TileMode.decal), child: img);
      }
    }
    return Container(
      width: width,
      height: height,
      color: backgroundColor,
      child: Stack(fit: StackFit.expand, children: [
        if (img != null) Positioned.fill(child: img),
        ?child,
      ]),
    );
  }
}

/// 预加载图片到图片缓存（对应原 prefetch）。成功返回 true；url 不可识别或没有根 context 时返回 false；加载失败时抛错。
Future<bool> prefetch(String url) async {
  final provider = imageProviderOf(url);
  final ctx = rootContext;
  if (provider == null || ctx == null) return false;
  final completer = Completer<bool>();
  await precacheImage(provider, ctx, onError: (e, s) {
    if (!completer.isCompleted) completer.completeError(e, s);
  });
  if (!completer.isCompleted) completer.complete(true);
  return completer.future;
}
