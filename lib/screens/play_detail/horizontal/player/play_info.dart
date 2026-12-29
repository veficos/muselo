import 'package:flutter/widgets.dart';
import '../../../../utils/legacy_undefined.dart' show legacyProperty;

import '../../../../components/common/text.dart';
import '../../../../components/player/progress.dart';
import '../../../../plugins/player/hook.dart';
import '../../../../store/player/hook.dart';
import '../../../../theme/theme.dart';
import '../../../../theme/tokens/tokens.dart';
import '../../../../utils/pixel_ratio.dart';
import 'status.dart';

/// 播放时间使用等宽数字，走秒时文字宽度不变、不会左右跳动。
const _tabular = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);

/// 横屏进度区：播放状态文字、当前 / 总时长，以及叠在上面的可拖动进度条（含缓冲进度）。
class PlayInfo extends StatelessWidget {
  const PlayInfo({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return ProgressBuilder(
      builder: (context, p) {
        final progress = ((p['progress'] as num?) ?? 0).toDouble();
        final maxPlayTime = legacyProperty(p, 'maxPlayTime');
        return Container(
          margin: EdgeInsets.symmetric(vertical: 5),
          height: scaleSizeH(26),
          child: Stack(
            children: [
              Padding(
                padding: EdgeInsets.symmetric(
                  vertical: scaleSizeH(2),
                  horizontal: scaleSizeW(5),
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) => Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Padding(
                          padding: EdgeInsetsDirectional.only(end: scaleSizeW(5)),
                          child: const Status(),
                        ),
                      ),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: constraints.maxWidth,
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              MuseloText(
                                p['nowPlayTimeStr']?.toString() ?? '00:00',
                                color: theme.tokens.labelSecondary,
                                style: _tabular,
                              ),
                              MuseloText(' / ', color: theme.tokens.labelSecondary),
                              MuseloText(
                                p['maxPlayTimeStr']?.toString() ?? '00:00',
                                color: theme.tokens.labelSecondary,
                                style: _tabular,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Positioned.fill(
                child: BufferProgressBuilder(
                  builder: (context, buffered) => MuseloProgress(
                    progress: progress,
                    duration: maxPlayTime,
                    buffered: buffered,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
