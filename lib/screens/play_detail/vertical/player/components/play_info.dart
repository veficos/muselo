import 'package:flutter/widgets.dart';
import '../../../../../utils/legacy_undefined.dart' show legacyProperty;

import '../../../../../components/common/text.dart';
import '../../../../../components/player/progress_bar.dart';
import '../../../../../plugins/player/hook.dart';
import '../../../../../store/player/hook.dart';
import '../../../../../theme/theme.dart';
import '../../../../../theme/tokens/tokens.dart';
import '../../../../../utils/pixel_ratio.dart';
import 'status.dart';

/// 播放时间用等宽数字，走动时不左右跳动。
const _tabular = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);

class PlayInfo extends StatelessWidget {
  const PlayInfo({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return ProgressBuilder(
      builder: (context, p) {
        final progress = ((p['progress'] as num?) ?? 0).toDouble();
        final maxPlayTime = legacyProperty(p, 'maxPlayTime');
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          BufferProgressBuilder(
            builder: (context, buffered) => MuseloProgressBar(progress: progress, duration: maxPlayTime, buffered: buffered),
          ),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            // 两侧时间已由进度条的滑块语义值（「1:23 / 4:05」）播报，这里排除掉免得读两遍
            ExcludeSemantics(child: MuseloText(p['nowPlayTimeStr']?.toString() ?? '00:00', color: theme.tokens.labelSecondary, style: _tabular)),
            Expanded(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: scaleSizeW(10)),
                child: const Status(),
              ),
            ),
            ExcludeSemantics(child: MuseloText(p['maxPlayTimeStr']?.toString() ?? '00:00', color: theme.tokens.labelSecondary, style: _tabular)),
          ]),
        ]);
      },
    );
  }
}
