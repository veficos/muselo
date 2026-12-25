import '../../utils/dislike_manage.dart';

/// 「不喜欢」规则的内存状态（单例 state），通过 action.dart 修改。
class DislikeListState {
  final DislikeInfo dislikeInfo = DislikeInfo();
}

final state = DislikeListState();
