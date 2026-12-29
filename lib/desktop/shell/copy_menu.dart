import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../components/ios/ios_pull_down_menu.dart';
import '../../lang/i18n.dart';
import '../../utils/tools.dart' show clipboardWriteText, toast;

/// 右键弹出「复制歌名 / 复制歌手 / 复制『歌名 - 歌手』」菜单的区域，用于 PC 底部播放条和歌曲详情页的歌名、歌手名。
/// 左键行为由 [child] 自己处理；歌名和歌手都为空时不包裹。
class DesktopSongCopyRegion extends StatelessWidget {
  final String name;
  final String singer;
  final Widget child;
  const DesktopSongCopyRegion({super.key, required this.name, required this.singer, required this.child});

  @override
  Widget build(BuildContext context) {
    if (name.isEmpty && singer.isEmpty) return child;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onSecondaryTapUp: (d) => showDesktopSongCopyMenu(
        context,
        name: name,
        singer: singer,
        anchor: Rect.fromLTWH(d.globalPosition.dx, d.globalPosition.dy, 1, 1),
      ),
      child: child,
    );
  }
}

/// 弹出复制菜单，把所选文字写入剪贴板并提示；为空的字段不出现对应菜单项。[anchor] 缺省时锚定到 [context] 所在组件。
Future<void> showDesktopSongCopyMenu(BuildContext context, {required String name, required String singer, Rect? anchor}) async {
  final items = <IosMenuItem<String>>[
    if (name.isNotEmpty) IosMenuItem('name', i18n.t('desktop_copy_name'), icon: CupertinoIcons.doc_on_doc),
    if (singer.isNotEmpty) IosMenuItem('singer', i18n.t('desktop_copy_singer'), icon: CupertinoIcons.person),
    if (name.isNotEmpty && singer.isNotEmpty) IosMenuItem('both', i18n.t('desktop_copy_name_singer'), icon: CupertinoIcons.music_note),
  ];
  if (items.isEmpty) return;
  final id = await showIosPullDownMenu<String>(
    context: context,
    anchor: anchor ?? iosMenuAnchorOf(context),
    sections: [IosMenuSection(items)],
  );
  final text = desktopSongCopyText(id, name: name, singer: singer);
  if (text == null) return;
  clipboardWriteText(text);
  toast(i18n.t('copy_name_tip'));
}

/// 菜单项 [id] 对应要复制的文字；未选择或内容为空时返回 null。
String? desktopSongCopyText(String? id, {required String name, required String singer}) {
  final value = switch (id) {
    'name' => name,
    'singer' => singer,
    'both' => '$name - $singer',
    _ => '',
  };
  return value.isEmpty ? null : value;
}
