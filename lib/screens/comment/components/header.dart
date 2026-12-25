import 'package:flutter/widgets.dart';

import '../../../components/ios/ios_nav_bar.dart';
import '../../../lang/i18n.dart';
import '../../../models/types.dart';
import '../../../navigation/navigation.dart' as navigations;
import '../../../store/common/state.dart';

/// 评论页的导航栏，标题包含当前歌曲的歌名和歌手。
class CommentHeader extends StatelessWidget {
  final MusicInfo? musicInfo;
  const CommentHeader({super.key, this.musicInfo});

  @override
  Widget build(BuildContext context) {
    return IosNavBar(
      title: context.t('comment_nav_title', {
        'name': musicInfo?.name ?? '',
        'singer': musicInfo?.singer ?? '',
      }),
      onBack: () => navigations.pop(commonState.componentIds['comment']),
    );
  }
}
