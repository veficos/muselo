import 'package:flutter/widgets.dart';

import '../backup/part.dart';
import 'meta_cache.dart';
import 'resource_cache.dart';

/// 设置 › 存储空间：歌曲与图片缓存（含缓存上限）、其他缓存、列表备份。
/// 「不喜欢的歌曲」规则在「搜索与列表」，错误日志在「关于」。
class Other extends StatelessWidget {
  const Other({super.key});

  @override
  Widget build(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [ResourceCache(), MetaCache(), Part()],
    );
  }
}
