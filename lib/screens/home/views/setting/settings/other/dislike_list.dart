import 'package:flutter/widgets.dart';

import '../../../../../../components/ios/ios_list.dart';
import '../../../../../../core/dislike_list.dart';
import '../../../../../../lang/i18n.dart';
import '../../../../../../store/dislike_list/index.dart';
import '../../../../../../utils/tools.dart';
import '../../../../../../utils/dislike_manage.dart' show trimDislikeRules;
import '_rows.dart';
import 'dislike_edit_modal.dart';

/// 「不喜欢的歌曲」分组：规则条数与编辑入口。
class DislikeList extends StatefulWidget {
  const DislikeList({super.key});
  @override
  State<DislikeList> createState() => _DislikeListState();
}

class _DislikeListState extends State<DislikeList> {
  final _modalKey = GlobalKey<DislikeEditModalState>();

  void _handleShow() {
    _modalKey.currentState?.show(state.dislikeInfo.rules);
  }

  // 规则整理后没有变化时不写入。
  Future<void> _handleSave(String rules) async {
    if (trimDislikeRules(state.dislikeInfo.rules) == trimDislikeRules(rules)) {
      return;
    }
    await overwirteDislikeInfo(rules);
    toast(i18n.t('setting__other_dislike_list_saved_tip'));
  }

  @override
  Widget build(BuildContext context) {
    final title = settingLabel(
      context.t('setting__other_dislike_list_label', {'num': ''}),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        IosSection(
          header: context.t('setting__other_dislike_list'),
          children: [
            RuleNumBuilder(
              builder: (context, ruleNum) =>
                  SettingInfoRow(title: title, value: '$ruleNum'),
            ),
            IosRow(
              title: context.t('setting_other_dislike_list_show_btn'),
              chevron: true,
              onTap: _handleShow,
            ),
          ],
        ),
        DislikeEditModal(key: _modalKey, onSave: _handleSave),
      ],
    );
  }
}
