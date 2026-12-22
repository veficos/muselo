import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../components/common/button.dart';
import '../../components/common/text.dart';
import '../../components/glass/glass.dart';
import '../../components/ios/ios_nav_bar.dart';
import '../../components/ios/ios_states.dart';
import '../../components/ios/ios_theme.dart';
import '../../components/ios/ios_swipe_actions.dart';
import '../../components/page_content.dart';
import '../../config/constant.dart' show ListIds;
import '../../core/cloud/downloads.dart';
import '../../core/list.dart' show setTempList;
import '../../core/player/player.dart' show playList;
import '../../lang/i18n.dart';
import '../../navigation/navigation.dart' as navigations;
import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/common.dart' show sizeFormate;
import '../../utils/pixel_ratio.dart';
import '../cloud_drive/actions.dart' show cloudErrorText;
import '../home/components/bottom_chrome.dart' show FloatingMiniPlayerOverlay, floatingMiniPlayerInset;

/// 下载列表（收藏页右上角进入）：网盘、网络存储与在线歌曲的下载进度、取消、重试。
/// 液态玻璃风格：顶部是总进度玻璃卡片，每首歌一张玻璃卡片，进度用圆环与胶囊进度条表示。
/// 轻点已下载完成的歌曲即播放（已下载的歌曲作为临时播放列表，播放时自动使用本地文件），底部叠浮动迷你播放器。
class DownloadsScreen extends StatelessWidget {
  final String componentId;
  const DownloadsScreen({super.key, required this.componentId});

  static Future<void> _play(List<DownloadTask> tasks, DownloadTask task) async {
    final done = [for (final t in tasks) if (t.status == DownloadStatus.done) t];
    final index = done.indexOf(task);
    if (index < 0) return;
    await setTempList('downloads', [for (final t in done) t.musicInfo]);
    await playList(ListIds.temp, index);
  }

  @override
  Widget build(BuildContext context) {
    final downloads = CloudDownloads.instance;
    return PageContent(
      bottomSafeArea: false,
      child: FloatingMiniPlayerOverlay(child: ValueListenableBuilder<List<DownloadTask>>(
        valueListenable: downloads.tasks,
        builder: (context, tasks, _) => ListenableBuilder(
          // 任务状态变化（完成、失败）时刷新顶部摘要与「清除」按钮
          listenable: Listenable.merge([downloads.activeCount, ...tasks]),
          builder: (context, _) {
            final finished = tasks.where((t) => t.finished).length;
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              IosNavBar(
                title: context.t('downloads_title'),
                onBack: () => navigations.pop(componentId),
                trailing: finished == 0 ? null : IosBarTextButton(context.t('downloads_clear'), onPress: downloads.clearFinished),
              ),
              Expanded(
                child: tasks.isEmpty
                    ? IosEmptyState(
                        icon: CupertinoIcons.arrow_down_circle,
                        title: context.t('downloads_empty'),
                        message: context.t('downloads_empty_tip'),
                      )
                    : ListView.builder(
                        padding: EdgeInsetsDirectional.fromSTEB(IosMetrics.groupInset, scaleSizeH(8), IosMetrics.groupInset, scaleSizeH(40) + floatingMiniPlayerInset(context)),
                        itemCount: tasks.length + 1,
                        // 卡片按任务保持身份：新任务插到最前时，已有卡片（及其原生文字）跟着任务移动而不是被复用
                        findChildIndexCallback: (key) {
                          final k = (key as ValueKey<String>).value;
                          final i = tasks.indexWhere((t) => t.key == k);
                          return i < 0 ? null : i + 1;
                        },
                        itemBuilder: (context, i) => i == 0
                            ? Padding(
                                key: const ValueKey('\u0000summary'),
                                padding: EdgeInsets.only(bottom: MuseloSpace.lg),
                                child: _Summary(tasks: tasks),
                              )
                            : Padding(
                                key: ValueKey(tasks[i - 1].key),
                                padding: EdgeInsets.only(bottom: MuseloSpace.sm + 2),
                                child: _TaskCard(task: tasks[i - 1], onPlay: () => _play(tasks, tasks[i - 1])),
                              ),
                      ),
              ),
            ]);
          },
        ),
      )),
    );
  }
}

// ---------------------------------------------------------------- 顶部摘要

class _Summary extends StatelessWidget {
  final List<DownloadTask> tasks;
  const _Summary({required this.tasks});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final active = tasks.where((t) => t.active).length;
    final done = tasks.where((t) => t.status == DownloadStatus.done).length;
    final failed = tasks.where((t) => t.status == DownloadStatus.failed).length;
    final title = active > 0 ? context.t('downloads_active', {'count': '$active'}) : context.t('downloads_all_done');
    final parts = [
      if (done > 0) context.t('downloads_done_count', {'count': '$done'}),
      if (failed > 0) context.t('downloads_failed_count', {'count': '$failed'}),
    ];
    final radius = MuseloRadius.scaled(MuseloRadius.ptPanel);
    return GlassSurface(
      radius: radius,
      blur: false,
      shadows: MuseloGlass.cardShadows(theme),
      child: Padding(
        padding: EdgeInsets.all(MuseloSpace.lg),
        child: Row(children: [
          ValueListenableBuilder<double?>(
            valueListenable: CloudDownloads.instance.overallProgress,
            builder: (context, p, _) => _Ring(
              size: scaleSizeW(52),
              stroke: scaleSizeW(5),
              progress: active > 0 ? p : 1,
              spinning: active > 0 && p == null,
              color: failed > 0 && active == 0 ? IosColors.destructive(theme) : IosColors.tint(theme),
              child: Icon(
                active > 0 ? CupertinoIcons.arrow_down : (failed > 0 ? CupertinoIcons.exclamationmark : CupertinoIcons.checkmark_alt),
                size: scaleSizeW(20),
                color: failed > 0 && active == 0 ? IosColors.destructive(theme) : IosColors.tint(theme),
              ),
            ),
          ),
          SizedBox(width: MuseloSpace.lg),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              MuseloText(key: ValueKey(title), title, size: IosType.ptTitle3, fontWeight: IosType.semibold, color: IosColors.label(theme), numberOfLines: 1),
              if (parts.isNotEmpty) ...[
                SizedBox(height: scaleSizeH(3)),
                MuseloText(parts.join(' · '), size: IosType.ptSubhead, color: IosColors.secondaryLabel(theme), numberOfLines: 1),
              ],
            ]),
          ),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- 单首歌

class _TaskCard extends StatelessWidget {
  final DownloadTask task;

  /// 已下载完成时轻点卡片播放
  final VoidCallback onPlay;
  const _TaskCard({required this.task, required this.onPlay});

  String _detail(BuildContext context) {
    switch (task.status) {
      case DownloadStatus.waiting:
        return context.t('downloads_waiting');
      case DownloadStatus.downloading:
        final p = task.progress;
        if (task.total <= 0) return sizeFormate(task.received);
        return '${sizeFormate(task.received)} / ${sizeFormate(task.total)} · ${((p ?? 0) * 100).floor()}%';
      case DownloadStatus.done:
        return task.total > 0 ? '${context.t('downloads_done')} · ${sizeFormate(task.total)}' : context.t('downloads_done');
      case DownloadStatus.failed:
        return task.error == null ? context.t('downloads_failed') : cloudErrorText(task.error!);
      case DownloadStatus.canceled:
        return context.t('downloads_canceled');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final downloads = CloudDownloads.instance;
    return ListenableBuilder(
      listenable: task,
      builder: (context, _) {
        final status = task.status;
        final failed = status == DownloadStatus.failed;
        final color = failed ? IosColors.destructive(theme) : IosColors.tint(theme);
        final IconData icon = switch (status) {
          DownloadStatus.waiting => CupertinoIcons.clock,
          DownloadStatus.downloading => CupertinoIcons.music_note,
          DownloadStatus.done => CupertinoIcons.checkmark_alt,
          DownloadStatus.failed => CupertinoIcons.exclamationmark,
          DownloadStatus.canceled => CupertinoIcons.xmark,
        };
        final singer = task.singer;
        final Widget action = switch (status) {
          DownloadStatus.waiting || DownloadStatus.downloading => _CardButton(
              icon: CupertinoIcons.xmark,
              label: context.t('downloads_cancel'),
              onPress: () => downloads.cancel(task),
            ),
          DownloadStatus.failed || DownloadStatus.canceled => _CardButton(
              icon: CupertinoIcons.arrow_clockwise,
              label: context.t('downloads_retry'),
              color: IosColors.tint(theme),
              onPress: () => downloads.retry(task),
            ),
          DownloadStatus.done => _CardButton(
              icon: CupertinoIcons.minus,
              label: context.t('downloads_remove'),
              onPress: () => downloads.remove(task),
            ),
        };
        final radius = MuseloRadius.scaled(MuseloRadius.ptGroup + 4);
        final card = GlassSurface(
          radius: radius,
          blur: false,
          shadows: MuseloGlass.cardShadows(theme),
          child: Padding(
            padding: EdgeInsetsDirectional.fromSTEB(MuseloSpace.md, MuseloSpace.md, MuseloSpace.sm, MuseloSpace.md),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                _Ring(
                  size: scaleSizeW(40),
                  stroke: scaleSizeW(3.5),
                  progress: switch (status) {
                    DownloadStatus.downloading => task.progress,
                    DownloadStatus.done => 1,
                    _ => 0,
                  },
                  spinning: status == DownloadStatus.downloading && task.progress == null,
                  color: color,
                  child: Icon(icon, size: scaleSizeW(16), color: status == DownloadStatus.canceled ? IosColors.secondaryLabel(theme) : color),
                ),
                SizedBox(width: MuseloSpace.md),
                Expanded(
                  child: ExcludeSemantics(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      MuseloText(
                        singer.isEmpty ? task.name : '${task.name} - $singer',
                        size: IosType.ptBody,
                        color: IosColors.label(theme),
                        numberOfLines: 1,
                      ),
                      SizedBox(height: scaleSizeH(2)),
                      MuseloText(
                        _detail(context),
                        size: IosType.ptFootnote,
                        color: failed ? IosColors.destructiveText(theme) : IosColors.secondaryLabel(theme),
                        numberOfLines: 1,
                      ),
                    ]),
                  ),
                ),
                action,
              ]),
              if (status == DownloadStatus.downloading) ...[
                SizedBox(height: MuseloSpace.sm),
                Padding(
                  padding: EdgeInsetsDirectional.only(end: MuseloSpace.xs),
                  child: _Bar(progress: task.progress, color: color),
                ),
              ],
            ]),
          ),
        );
        final done = status == DownloadStatus.done;
        final active = status == DownloadStatus.waiting || status == DownloadStatus.downloading;
        // 行尾左滑：进行中的任务取消，其余从下载列表移除（与卡片右侧按钮一致）
        return IosSwipeActions(
          action: active
              ? IosSwipeAction(label: context.t('downloads_cancel'), onPress: () => downloads.cancel(task))
              : IosSwipeAction(label: context.t('downloads_remove'), onPress: () => downloads.remove(task)),
          child: Semantics(
            label: '${task.name}, ${_detail(context)}',
            button: done,
            child: done ? MuseloTouchableOpacity(activeOpacity: 0.7, onPress: onPlay, child: card) : card,
          ),
        );
      },
    );
  }
}

/// 卡片右侧的小玻璃圆钮（卡片里不采样背景）
class _CardButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color? color;
  final VoidCallback onPress;
  const _CardButton({required this.icon, required this.label, required this.onPress, this.color});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final d = scaleSizeW(30);
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: GlassPressable(
        onPress: onPress,
        builder: (context, pressed) => SizedBox.square(
          dimension: scaleSizeW(MuseloSize.ptTouchTarget),
          child: Center(
            child: GlassSurface(
              shape: const CircleBorder(),
              blur: false,
              shadow: false,
              tint: theme.tokens.fill,
              child: SizedBox.square(
                dimension: d,
                child: GlassPressContent(
                  pressed: pressed,
                  shape: const CircleBorder(),
                  child: Center(child: Icon(icon, size: scaleSizeW(14), color: color ?? IosColors.secondaryLabel(theme))),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- 进度

/// 圆形进度环；[progress] 为 null 或 [spinning] 时显示转动的弧。进度变化带动画。
class _Ring extends StatefulWidget {
  final double size;
  final double stroke;
  final double? progress;
  final bool spinning;
  final Color color;
  final Widget child;
  const _Ring({required this.size, required this.stroke, required this.progress, required this.color, required this.child, this.spinning = false});

  @override
  State<_Ring> createState() => _RingState();
}

class _RingState extends State<_Ring> with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(_Ring oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final spin = widget.spinning || widget.progress == null;
    if (spin && !_spin.isAnimating) {
      _spin.repeat();
    } else if (!spin && _spin.isAnimating) {
      _spin.stop();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final track = theme.tokens.fill;
    final spin = widget.spinning || widget.progress == null;
    return SizedBox.square(
      dimension: widget.size,
      child: spin
          ? AnimatedBuilder(
              animation: _spin,
              builder: (context, child) => CustomPaint(
                painter: _RingPainter(stroke: widget.stroke, track: track, color: widget.color, value: 0.28, start: _spin.value),
                child: child,
              ),
              child: Center(child: widget.child),
            )
          : TweenAnimationBuilder<double>(
              tween: Tween(end: widget.progress!.clamp(0.0, 1.0)),
              duration: MuseloMotion.of(context, const Duration(milliseconds: 260)),
              curve: Curves.easeOut,
              builder: (context, v, child) => CustomPaint(
                painter: _RingPainter(stroke: widget.stroke, track: track, color: widget.color, value: v, start: 0),
                child: child,
              ),
              child: Center(child: widget.child),
            ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double stroke;
  final Color track;
  final Color color;

  /// 弧长占比 0–1
  final double value;

  /// 起点（圈数，0 为正上方）
  final double start;
  const _RingPainter({required this.stroke, required this.track, required this.color, required this.value, required this.start});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final r = rect.deflate(stroke / 2);
    canvas.drawArc(r, 0, math.pi * 2, false, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = track);
    if (value <= 0) return;
    canvas.drawArc(
      r,
      -math.pi / 2 + start * math.pi * 2,
      math.pi * 2 * value,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.value != value || old.start != start || old.color != color || old.track != track || old.stroke != stroke;
}

/// 胶囊进度条；进度未知时只画底槽
class _Bar extends StatelessWidget {
  final double? progress;
  final Color color;
  const _Bar({required this.progress, required this.color});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final h = scaleSizeH(4);
    return ClipRRect(
      borderRadius: BorderRadius.circular(h),
      child: SizedBox(
        height: h,
        child: Stack(fit: StackFit.expand, children: [
          ColoredBox(color: theme.tokens.fill),
          if (progress != null)
            TweenAnimationBuilder<double>(
              tween: Tween(end: progress!),
              duration: MuseloMotion.of(context, const Duration(milliseconds: 260)),
              curve: Curves.easeOut,
              builder: (context, v, _) => FractionallySizedBox(
                alignment: AlignmentDirectional.centerStart,
                widthFactor: v,
                child: ColoredBox(color: color),
              ),
            ),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- 收藏页按钮的角标

/// 顶栏下载按钮右上角的角标：有进行中的下载时显示数量。
class DownloadsBadge extends StatelessWidget {
  const DownloadsBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return ValueListenableBuilder<int>(
      valueListenable: CloudDownloads.instance.activeCount,
      builder: (context, n, _) => AnimatedScale(
        scale: n > 0 ? 1 : 0,
        duration: MuseloMotion.of(context, MuseloMotion.fast),
        curve: n > 0 ? Curves.easeOutBack : Curves.easeIn,
        child: Container(
          constraints: BoxConstraints(minWidth: scaleSizeW(16)),
          height: scaleSizeW(16),
          padding: EdgeInsets.symmetric(horizontal: scaleSizeW(4)),
          decoration: ShapeDecoration(color: theme.tokens.accentSolid, shape: const StadiumBorder()),
          alignment: Alignment.center,
          child: MuseloText(n > 99 ? '99+' : '$n', size: MuseloType.ptCaption2, fontWeight: IosType.semibold, color: theme.tokens.onAccent),
        ),
      ),
    );
  }
}
