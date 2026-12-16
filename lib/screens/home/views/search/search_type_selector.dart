import 'package:flutter/widgets.dart';

import '../../../../components/glass/glass_segmented.dart';
import '../../../../event/app_event.dart';
import '../../../../lang/i18n.dart';
import '../../../../utils/data.dart';
import '../../../../utils/legacy_string.dart' show legacyJsonEqual;
import '../../../../utils/legacy_undefined.dart' show legacyProperty;

const searchTypeList = ['music', 'songlist'];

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
    return GlassSegmented<String>(
      values: searchTypeList,
      selected: searchTypeList.firstWhere((id) => legacyJsonEqual(_type, id), orElse: () => ''),
      labelOf: (id) => context.t('search_type_$id'),
      onChanged: _handleTypeChange,
      expand: true,
    );
  }
}
