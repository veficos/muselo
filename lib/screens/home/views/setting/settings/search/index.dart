import 'package:flutter/widgets.dart';

import '../../../../../../lang/i18n.dart';
import '../../components/section.dart';
import 'is_show_history_search.dart';
import 'is_show_hot_search.dart';

class Search extends StatelessWidget {
  const Search({super.key});

  @override
  Widget build(BuildContext context) {
    return Section(title: context.t('setting_search'), children: const [
      IsShowHotSearch(),
      IsShowHistorySearch(),
    ]);
  }
}
