import 'package:flutter/widgets.dart';

import '../../../../components/glass/glass_segmented.dart';
import '../../../../event/app_event.dart';
import '../../../../lang/i18n.dart';
import '../../../../utils/data.dart';
import '../../../../utils/legacy_string.dart' show legacyJsonEqual;
import '../../../../utils/legacy_undefined.dart' show legacyProperty;
import '../../../../desktop/shell/controls.dart' show DesktopSegmented;
import '../../../../utils/platform_features.dart' show isDesktopPlatform;

/// 可选的搜索内容类型。
const searchTypeList = ['music', 'songlist'];

/// 搜索内容类型分段（歌曲 / 歌单）：读取并显示上次保存的类型，切换时广播 searchTypeChanged 事件。
class SearchTypeSelector extends StatefulWidget {
  const SearchTypeSelector({super.key});
  @override
  State<SearchTypeSelector> createState() => _SearchTypeSelectorState();
}

class _SearchTypeSelectorState extends State<SearchTypeSelector> {
  dynamic _type = 'music';

  @override
  void initState() {
    super.initState();
    getSearchSetting().then((info) {
      if (mounted) setState(() => _type = legacyProperty(info, 'type'));
    });
  }

  void _handleTypeChange(String type) {
    setState(() => _type = type);
    appEvent.searchTypeChanged(type);
  }

  @override
  Widget build(BuildContext context) {
    if (isDesktopPlatform) {
      return DesktopSegmented<String>(
        values: searchTypeList,
        selected: searchTypeList.firstWhere((id) => legacyJsonEqual(_type, id), orElse: () => 'music'),
        labelOf: (id) => context.t('search_type_$id'),
        onChanged: _handleTypeChange,
      );
    }
    return GlassSegmented<String>(
      values: searchTypeList,
      selected: searchTypeList.firstWhere((id) => legacyJsonEqual(_type, id), orElse: () => ''),
      labelOf: (id) => context.t('search_type_$id'),
      onChanged: _handleTypeChange,
      expand: true,
    );
  }
}
