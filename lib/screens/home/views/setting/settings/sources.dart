import 'package:flutter/widgets.dart';

import '../../../../../components/glass/glass_segmented.dart';
import '../../../../../components/ios/ios_theme.dart';
import '../../../../../config/constant.dart' show ComponentIds;
import '../../../../../store/common/state.dart';
import '../../../../../theme/tokens/tokens.dart';
import '../../../../source_manage/adapters.dart';
import '../../../../source_manage/body.dart';

/// 设置 › 源管理当前选中的种类。其他入口（如首页「还没有平台源」）可以先改它，再打开该页。
final sourceManageKind = ValueNotifier<SourceKind>(SourceKind.platform);

/// 设置 › 源管理：平台 / 音乐 / 音频 / 主题 / 均衡器五类源在同一页切换，导入、仓库、检查更新、删除等操作一致。
class Sources extends StatelessWidget {
  /// 打开时预选的种类；旧的设置 id 指向本页时使用。
  final SourceKind? initial;
  const Sources({super.key, this.initial});

  @override
  Widget build(BuildContext context) {
    final initial = this.initial;
    if (initial != null && sourceManageKind.value != initial) sourceManageKind.value = initial;
    return ValueListenableBuilder<SourceKind>(
      valueListenable: sourceManageKind,
      builder: (context, kind, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: EdgeInsetsDirectional.fromSTEB(IosMetrics.groupInset, 0, IosMetrics.groupInset, MuseloSpace.md),
            child: GlassSegmented<SourceKind>(
              values: SourceKind.values,
              selected: kind,
              expand: true,
              height: 32,
              labelOf: (k) => k.shortName(context),
              onChanged: (k) => sourceManageKind.value = k,
            ),
          ),
          SourceManageBody(kind: kind, componentId: commonState.componentIds[ComponentIds.home]),
        ],
      ),
    );
  }
}
