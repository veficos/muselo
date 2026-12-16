import 'package:flutter/widgets.dart';

import '../../../../utils/hooks/index.dart';
import 'horizontal/index.dart';
import 'vertical/index.dart';

class Leaderboard extends StatelessWidget {
  const Leaderboard({super.key});
  @override
  Widget build(BuildContext context) =>
      HorizontalModeBuilder(builder: (context, h) => h ? const LeaderboardHorizontal() : const LeaderboardVertical());
}
