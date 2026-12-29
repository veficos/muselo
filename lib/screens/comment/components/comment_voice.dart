import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../../components/common/button.dart';
import '../../../components/common/text.dart';
import '../../../core/comment_voice.dart';
import '../../../lang/i18n.dart';
import '../../../theme/theme.dart';
import '../../../theme/tokens/tokens.dart';
import '../../../utils/pixel_ratio.dart';

/// 取出评论中的语音 `{url, duration}`，duration 单位秒，无效时为 null。没有语音或地址不是 http(s) 时返回 null。
({String url, double? duration})? commentVoiceOf(Map<String, dynamic> comment) {
  final voice = comment['voice'];
  if (voice is! Map) return null;
  final url = voice['url']?.toString() ?? '';
  if (!url.startsWith('http://') && !url.startsWith('https://')) return null;
  final raw = voice['duration'];
  final duration = raw is num ? raw.toDouble() : double.tryParse(raw?.toString() ?? '');
  return (url: url, duration: duration != null && duration > 0 ? duration : null);
}

String _clock(Duration d) {
  final s = d.inSeconds;
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// 语音评论条，样式类似信息 App 的语音消息：胶囊里是播放/暂停键、声波图标和时长，宽度随时长变长。
///
/// 播放时胶囊从左往右填充进度，时长改为倒计时。全局同一时间只播一条，由 [CommentVoicePlayer] 管理。
/// 加载失败时显示感叹号和「无法播放」，再点一次即重试。
class CommentVoice extends StatelessWidget {
  final String url;

  /// 评论数据给出的时长（秒）；开始播放后以播放器取得的实际时长为准。
  final double? duration;
  final bool compact;
  const CommentVoice({super.key, required this.url, this.duration, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final tint = theme.tokens.accent;
    final player = CommentVoicePlayer.instance;
    return ValueListenableBuilder<CommentVoiceStatus>(
      valueListenable: player.status,
      builder: (context, status, _) {
        final mine = status.url == url;
        final loading = mine && status.loading;
        final playing = mine && status.playing;
        final failed = mine && status.failed;
        final hinted = duration == null ? null : Duration(milliseconds: (duration! * 1000).round());
        final total = (mine ? status.duration : null) ?? hinted;
        final position = mine && (playing || loading) ? status.position : Duration.zero;
        final progress = total == null || total <= Duration.zero || !(playing || loading)
            ? 0.0
            : (position.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
        final remaining = total == null ? null : total - position;
        final label = failed
            ? context.t('comment_voice_failed')
            : remaining == null
                ? (playing ? _clock(position) : '')
                : _clock(remaining.isNegative ? Duration.zero : remaining);

        // 宽度随时长线性变化：5 秒以内最短，60 秒及以上最长。
        final seconds = (total?.inMilliseconds ?? 0) / 1000;
        final minWidth = scaleSizeW(compact ? 92 : 104);
        final maxWidth = scaleSizeW(compact ? 180 : 220);
        final width = minWidth + (maxWidth - minWidth) * ((seconds - 5) / 55).clamp(0.0, 1.0);
        final height = scaleSizeW(compact ? 32 : 36);
        final iconSize = scaleSizeW(compact ? 13 : 15);
        final radius = BorderRadius.circular(height / 2);

        final Widget lead = loading
            ? SizedBox(width: iconSize, height: iconSize, child: CupertinoActivityIndicator(radius: iconSize / 2.2, color: tint))
            : Icon(
                failed
                    ? CupertinoIcons.exclamationmark_circle_fill
                    : playing
                        ? CupertinoIcons.pause_fill
                        : CupertinoIcons.play_fill,
                size: iconSize,
                color: failed ? theme.tokens.labelSecondary : tint,
              );

        final secondsLabel = total == null ? '' : context.t('comment_voice_seconds', {'seconds': '${total.inSeconds}'});
        return Semantics(
          button: true,
          label: [context.t('comment_voice'), if (secondsLabel.isNotEmpty) secondsLabel, if (failed) context.t('comment_voice_failed')].join(', '),
          value: playing ? _clock(position) : null,
          hint: context.t(playing || loading ? 'comment_voice_pause' : 'comment_voice_play'),
          excludeSemantics: true,
          child: Padding(
            padding: EdgeInsets.only(top: scaleSizeH(compact ? 6 : 8)),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: MuseloTouchableOpacity(
                activeOpacity: 0.6,
                onPress: () => player.toggle(url),
                // 胶囊不足 44pt 高，上下各补最多 8pt 的透明点击区域。
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: ((44 - height) / 2).clamp(0.0, 8.0)),
                  child: ClipRRect(
                    borderRadius: radius,
                    child: SizedBox(
                      width: width,
                      height: height,
                      child: Stack(children: [
                        Positioned.fill(child: ColoredBox(color: tint.withValues(alpha: 0.12))),
                        PositionedDirectional(
                          start: 0,
                          top: 0,
                          bottom: 0,
                          width: width * progress,
                          child: ColoredBox(color: tint.withValues(alpha: 0.16)),
                        ),
                        Positioned.fill(
                          child: Padding(
                          padding: EdgeInsetsDirectional.symmetric(horizontal: scaleSizeW(compact ? 10 : 12)),
                          child: Row(children: [
                            lead,
                            SizedBox(width: scaleSizeW(8)),
                            Icon(CupertinoIcons.waveform, size: iconSize + scaleSizeW(2), color: failed ? theme.tokens.labelTertiary : tint),
                            const Spacer(),
                            MuseloText(
                              label,
                              size: compact ? MuseloType.ptCaption : MuseloType.ptLabel,
                              fontWeight: MuseloType.semibold,
                              color: failed ? theme.tokens.labelSecondary : tint,
                              numberOfLines: 1,
                              style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
                            ),
                          ]),
                          ),
                        ),
                      ]),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
