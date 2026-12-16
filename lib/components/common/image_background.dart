import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';

import '../../navigation/navigator_key.dart';
import 'image.dart';

class MuseloImageBackground extends StatelessWidget {
  /// 图片来源 url（同 MuseloImage），null 不显示图片
  final String? source;
  final BoxFit fit;
  final double? width;
  final double? height;
  final Color? backgroundColor;

  /// 模糊半径（对应 blurRadius）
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

/// 预加载图片（对应 prefetch）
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
