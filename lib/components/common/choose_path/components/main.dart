import 'package:flutter/widgets.dart';

import '../../../../lang/i18n.dart';
import '../../../../theme/theme.dart';
import '../../../../utils/tools.dart';
import '../../loading_mask.dart';
import 'list_item.dart';
import '../../../../theme/tokens/tokens.dart';

/// 路径选择器主体：顶部固定一行「..」返回上级，下面是目录内容列表；宽屏时按 [getRowInfo] 分多列。
/// [loading] 时盖一层加载遮罩。
class ChoosePathMain extends StatelessWidget {
  final List<PathItem> list;
  final bool loading;
  final void Function(PathItem item) onSetPath;
  final VoidCallback toParentDir;
  const ChoosePathMain({super.key, required this.list, required this.loading, required this.onSetPath, required this.toParentDir});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final rowInfo = getRowInfo('full');
    final cols = rowInfo.rowNum ?? 1;
    return ClipRect(
      child: Stack(children: [
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ColoredBox(
            color: theme.tokens.fill,
            child: ChoosePathListItem(
              item: PathItem(name: '..', desc: context.t('parent_dir_name'), isDir: true, path: ''),
              onPress: (_) => toParentDir(),
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: EdgeInsets.zero,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.manual,
              itemCount: (list.length / cols).ceil(),
              itemBuilder: (context, row) {
                if (cols == 1) return ChoosePathListItem(key: ValueKey('${list[row].path}/${list[row].name}'), item: list[row], onPress: onSetPath);
                return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (var i = row * cols; i < row * cols + cols; i++)
                    Expanded(child: i < list.length ? ChoosePathListItem(item: list[i], onPress: onSetPath) : const SizedBox.shrink()),
                ]);
              },
            ),
          ),
        ]),
        MuseloLoadingMask(visible: loading),
      ]),
    );
  }
}
