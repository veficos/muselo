import 'package:flutter/widgets.dart';

import '../../../../../components/common/text.dart';
import '../../../../../store/player/hook.dart';
import '../../../../../theme/tokens/tokens.dart';

/// 居中单行显示播放器的状态文字。
class Status extends StatelessWidget {
  const Status({super.key});
  @override
  Widget build(BuildContext context) =>
      StatusTextBuilder(builder: (context, statusText) => MuseloText(statusText, numberOfLines: 1, size: MuseloType.ptLabel, textAlign: TextAlign.center));
}
