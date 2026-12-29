import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../components/common/text.dart';
import '../../components/glass/glass.dart';
import '../../components/glass/glass_segmented.dart';
import '../../components/ios/ios_list.dart';
import '../../components/ios/ios_nav_bar.dart';
import '../../components/ios/ios_states.dart';
import '../../components/ios/ios_theme.dart';
import '../../components/ios/ios_swipe_actions.dart';
import '../../components/page_content.dart';
import '../../core/cloud/downloads.dart';
import '../../core/cloud/uploads.dart';
import '../../core/local_music.dart' show LocalMusicLibrary;
import '../../lang/i18n.dart';
import '../../navigation/navigation.dart' as navigations;
import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../utils/common.dart' show sizeFormate;
import '../../utils/pixel_ratio.dart';
import '../cloud_drive/actions.dart' show cloudErrorText, cloudFailureReason;
import '../home/components/bottom_chrome.dart' show FloatingMiniPlayerOverlay, floatingMiniPlayerInset;

/// 「下载与上传」页（从收藏页右上角进入），分「下载」「上传」两个分页。
///
/// * 下载：网盘、网络存储与在线歌曲的下载任务，可取消、重试；已完成的歌曲不逐条列出，统一到本地音乐中查看。
/// * 上传：上传到网盘的任务（还没下载的先下载再上传），显示状态，可重试、移除。
///
/// 液态玻璃风格：顶部是总进度卡片，每个任务一张卡片，底部叠浮动迷你播放器。导航栏右侧的「清除」移除已结束的任务。
class DownloadsScreen extends StatefulWidget {
  final String componentId;

  /// 打开时显示的分页，'downloads' 或 'uploads'。为空时回到上次的分页；但有进行中的上传而没有下载时显示上传。
  final String? initialTab;
  const DownloadsScreen({super.key, required this.componentId, this.initialTab});

  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

// 上次查看的分页，只在本次运行期间保留。
String _lastTab = 'downloads';

class _DownloadsScreenState extends State<DownloadsScreen> {
  late String _tab;

  @override
  void initState() {
    super.initState();
    final uploading = CloudUploads.instance.activeCount.value > 0 && CloudDownloads.instance.activeCount.value == 0;
    _tab = widget.initialTab ?? (uploading ? 'uploads' : _lastTab);
  }

  Widget _clearButton() {
    final downloads = CloudDownloads.instance;
    final uploads = CloudUploads.instance;
    final isUpload = _tab == 'uploads';
    return ValueListenableBuilder<List<Listenable>>(
      valueListenable: isUpload ? uploads.tasks : downloads.tasks,
      builder: (context, tasks, _) => ListenableBuilder(
        listenable: Listenable.merge([isUpload ? uploads.activeCount : downloads.activeCount, ...tasks]),
        builder: (context, _) {
          final finished = isUpload ? uploads.tasks.value.where((t) => t.finished).length : downloads.tasks.value.where((t) => t.finished).length;
          if (finished == 0) return const SizedBox.shrink();
          return IosBarTextButton(context.t('downloads_clear'), onPress: isUpload ? uploads.clearFinished : downloads.clearFinished);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PageContent(
      bottomSafeArea: false,
      child: FloatingMiniPlayerOverlay(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          IosNavBar(
            title: context.t('transfers_title'),
            onBack: () => navigations.pop(widget.componentId),
            trailing: _clearButton(),
          ),
          Padding(
            padding: EdgeInsetsDirectional.fromSTEB(IosMetrics.groupInset, scaleSizeH(4), IosMetrics.groupInset, scaleSizeH(6)),
            child: GlassSegmented<String>(
              values: const ['downloads', 'uploads'],
              selected: _tab,
              labelOf: (t) => context.t(t == 'uploads' ? 'uploads_tab' : 'downloads_title'),
              onChanged: (t) => setState(() => _tab = _lastTab = t),
              expand: true,
            ),
          ),
          Expanded(child: _tab == 'uploads' ? const _UploadsBody() : _DownloadsBody(componentId: widget.componentId)),
        ]),
      ),
    );
  }
}

// 下载分页只展示任务：进行中、等待、失败和已取消的任务各一张卡片。已下载完成的歌曲不在这里重复列出，
// 摘要下方用一行「已下载 N 首 · 在本地音乐中查看」引导到本地音乐里播放、加入列表或分享。
class _DownloadsBody extends StatelessWidget {
  final String componentId;
  const _DownloadsBody({required this.componentId});

  // 打开本地音乐；音乐库已加载过时先触发重新扫描，让刚下载的歌曲出现。
  void _openLocal() {
    final library = LocalMusicLibrary.instance;
    if (library.loaded) unawaited(library.scan());
    navigations.pushLocalMusicScreen(componentId);
  }

  @override
  Widget build(BuildContext context) {
    final downloads = CloudDownloads.instance;
    return ValueListenableBuilder<List<DownloadTask>>(
      valueListenable: downloads.tasks,
      builder: (context, tasks, _) => ListenableBuilder(
        // 同时监听各任务本身，任务状态变化（完成、失败）时刷新顶部摘要。
        listenable: Listenable.merge([downloads.activeCount, ...tasks]),
        builder: (context, _) {
          if (tasks.isEmpty) {
            return IosEmptyState(
              icon: CupertinoIcons.arrow_down_circle,
              title: context.t('downloads_empty'),
              message: context.t('downloads_empty_tip'),
            );
          }
          final pending = [for (final t in tasks) if (t.status != DownloadStatus.done) t];
          final done = tasks.length - pending.length;
          return ListView.builder(
            padding: EdgeInsetsDirectional.fromSTEB(IosMetrics.groupInset, scaleSizeH(8), IosMetrics.groupInset, scaleSizeH(40) + floatingMiniPlayerInset(context)),
            itemCount: pending.length + 1,
            // 卡片按任务 key 保持身份：新任务插到最前时，已有卡片（及其文字）随任务移动，而不是被错位复用。
            findChildIndexCallback: (key) {
              final k = (key as ValueKey<String>).value;
              final i = pending.indexWhere((t) => t.key == k);
              return i < 0 ? null : i + 1;
            },
            itemBuilder: (context, i) => i == 0
                ? Padding(
                    key: const ValueKey('\u0000summary'),
                    padding: EdgeInsets.only(bottom: MuseloSpace.lg),
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      _Summary(tasks: tasks),
                      if (done > 0) ...[
                        SizedBox(height: MuseloSpace.sm),
                        IosSection(children: [
                          IosRow(
                            title: context.t('downloads_done_in_local', {'count': '$done'}),
                            leading: const IosIconTile(CupertinoIcons.music_albums_fill),
                            chevron: true,
                            onTap: _openLocal,
                          ),
                        ]),
                      ],
                    ]),
                  )
                : Padding(
                    key: ValueKey(pending[i - 1].key),
                    padding: EdgeInsets.only(bottom: MuseloSpace.sm + 2),
                    child: _TaskCard(task: pending[i - 1]),
                  ),
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------- 上传

class _UploadsBody extends StatelessWidget {
  const _UploadsBody();

  @override
  Widget build(BuildContext context) {
    final uploads = CloudUploads.instance;
    return ValueListenableBuilder<List<UploadTask>>(
      valueListenable: uploads.tasks,
      builder: (context, tasks, _) => ListenableBuilder(
        listenable: Listenable.merge([uploads.activeCount, ...tasks]),
        builder: (context, _) => tasks.isEmpty
            ? IosEmptyState(
                icon: CupertinoIcons.cloud_upload,
                title: context.t('uploads_empty'),
                message: context.t('uploads_empty_tip'),
              )
            : ListView.builder(
                padding: EdgeInsetsDirectional.fromSTEB(IosMetrics.groupInset, scaleSizeH(8), IosMetrics.groupInset, scaleSizeH(40) + floatingMiniPlayerInset(context)),
                itemCount: tasks.length + 1,
                findChildIndexCallback: (key) {
                  final k = (key as ValueKey<String>).value;
                  final i = tasks.indexWhere((t) => t.key == k);
                  return i < 0 ? null : i + 1;
                },
                itemBuilder: (context, i) => i == 0
                    ? Padding(
                        key: const ValueKey('\u0000summary'),
                        padding: EdgeInsets.only(bottom: MuseloSpace.lg),
                        child: _UploadSummary(tasks: tasks),
                      )
                    : Padding(
                        key: ValueKey(tasks[i - 1].key),
                        padding: EdgeInsets.only(bottom: MuseloSpace.sm + 2),
                        child: _UploadCard(task: tasks[i - 1]),
                      ),
              ),
      ),
    );
  }
}

/// 上传任务的状态文字，手机与 PC 共用。
String uploadStatusText(BuildContext context, UploadTask task) {
  switch (task.status) {
    case UploadStatus.downloading:
      final p = task.downloadProgress;
      return p == null ? context.t('uploads_downloading') : '${context.t('uploads_downloading')} · ${(p * 100).floor()}%';
    case UploadStatus.waiting:
      return '${context.t('downloads_waiting')} · ${task.driveLabel}';
    case UploadStatus.uploading:
      return '${context.t('uploads_uploading')} · ${task.driveLabel}';
    case UploadStatus.done:
      return '${context.t('uploads_done')} · ${task.driveLabel}';
    case UploadStatus.exists:
      return '${context.t('uploads_exists')} · ${task.driveLabel}';
    case UploadStatus.failed:
      return '${context.t('uploads_failed')} · ${cloudFailureReason(task.error ?? '')}';
  }
}

class _UploadSummary extends StatelessWidget {
  final List<UploadTask> tasks;
  const _UploadSummary({required this.tasks});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final active = tasks.where((t) => t.active).length;
    final done = tasks.where((t) => t.status == UploadStatus.done || t.status == UploadStatus.exists).length;
    final failed = tasks.where((t) => t.status == UploadStatus.failed).length;
    final title = active > 0 ? context.t('uploads_active', {'count': '$active'}) : context.t('uploads_all_done');
    final parts = [
      if (done > 0) context.t('downloads_done_count', {'count': '$done'}),
      if (failed > 0) context.t('downloads_failed_count', {'count': '$failed'}),
    ];
    final bad = failed > 0 && active == 0;
    final color = bad ? IosColors.destructive(theme) : IosColors.tint(theme);
    return GlassSurface(
      radius: MuseloRadius.scaled(MuseloRadius.ptPanel),
      blur: false,
      shadows: MuseloGlass.cardShadows(theme),
      child: Padding(
        padding: EdgeInsets.all(MuseloSpace.lg),
        child: Row(children: [
          _Ring(
            size: scaleSizeW(52),
            stroke: scaleSizeW(5),
            progress: active > 0 ? null : 1,
            spinning: active > 0,
            color: color,
            child: Icon(
              active > 0 ? CupertinoIcons.arrow_up : (failed > 0 ? CupertinoIcons.exclamationmark : CupertinoIcons.checkmark_alt),
              size: scaleSizeW(20),
              color: color,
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

class _UploadCard extends StatelessWidget {
  final UploadTask task;
  const _UploadCard({required this.task});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final uploads = CloudUploads.instance;
    return ListenableBuilder(
      listenable: task,
      builder: (context, _) {
        final status = task.status;
        final failed = status == UploadStatus.failed;
        final color = failed ? IosColors.destructive(theme) : IosColors.tint(theme);
        final IconData icon = switch (status) {
          UploadStatus.downloading => CupertinoIcons.arrow_down,
          UploadStatus.waiting => CupertinoIcons.clock,
          UploadStatus.uploading => CupertinoIcons.arrow_up,
          UploadStatus.done || UploadStatus.exists => CupertinoIcons.checkmark_alt,
          UploadStatus.failed => CupertinoIcons.exclamationmark,
        };
        final detail = uploadStatusText(context, task);
        final Widget? action = failed
            ? _CardButton(icon: CupertinoIcons.arrow_clockwise, label: context.t('downloads_retry'), color: IosColors.tint(theme), onPress: () => uploads.retry(task))
            : task.finished
                ? _CardButton(icon: CupertinoIcons.minus, label: context.t('downloads_remove'), onPress: () => uploads.remove(task))
                : null;
        final singer = task.singer;
        final card = GlassSurface(
          radius: MuseloRadius.scaled(MuseloRadius.ptGroup + 4),
          blur: false,
          shadows: MuseloGlass.cardShadows(theme),
          child: Padding(
            padding: EdgeInsetsDirectional.fromSTEB(MuseloSpace.md, MuseloSpace.md, MuseloSpace.sm, MuseloSpace.md),
            child: Row(children: [
              _Ring(
                size: scaleSizeW(40),
                stroke: scaleSizeW(3.5),
                progress: switch (status) {
                  UploadStatus.downloading => task.downloadProgress,
                  UploadStatus.done || UploadStatus.exists => 1,
                  _ => 0,
                },
                spinning: status == UploadStatus.uploading || (status == UploadStatus.downloading && task.downloadProgress == null),
                color: color,
                child: Icon(icon, size: scaleSizeW(16), color: color),
              ),
              SizedBox(width: MuseloSpace.md),
              Expanded(
                child: ExcludeSemantics(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    MuseloText(singer.isEmpty ? task.name : '${task.name} - $singer', size: IosType.ptBody, color: IosColors.label(theme), numberOfLines: 1),
                    SizedBox(height: scaleSizeH(2)),
                    MuseloText(detail, size: IosType.ptFootnote, color: failed ? IosColors.destructiveText(theme) : IosColors.secondaryLabel(theme), numberOfLines: 1),
                  ]),
                ),
              ),
              action ?? SizedBox(width: scaleSizeW(MuseloSize.ptTouchTarget)),
            ]),
          ),
        );
        return Semantics(
          label: '${task.name}, $detail',
          child: task.finished
              ? IosSwipeActions(action: IosSwipeAction(label: context.t('downloads_remove'), onPress: () => uploads.remove(task)), child: card)
              : card,
        );
      },
    );
  }
}

// ---------------------------------------------------------------- 顶部摘要

// 下载分页顶部的总进度卡片：进行中数量、已完成与失败数量。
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

  const _TaskCard({required this.task});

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
        final active = status == DownloadStatus.waiting || status == DownloadStatus.downloading;
        // 左滑操作：进行中的任务为取消，其余为从列表移除（与卡片右侧按钮对应）。
        return IosSwipeActions(
          action: active
              ? IosSwipeAction(label: context.t('downloads_cancel'), onPress: () => downloads.cancel(task))
              : IosSwipeAction(label: context.t('downloads_remove'), onPress: () => downloads.remove(task)),
          child: Semantics(
            label: '${task.name}, ${_detail(context)}',
            child: card,
          ),
        );
      },
    );
  }
}

// 卡片右侧的小玻璃圆钮；放在卡片里，不做背景模糊采样。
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

// 圆形进度环：[progress] 为 null 或 [spinning] 时显示转动的弧，否则按进度绘制并带过渡动画。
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

  // 弧长占整圈的比例，0~1。
  final double value;

  // 弧的起点，单位为圈，0 为正上方。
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

// 胶囊进度条；进度未知时只画底槽。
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

/// 收藏页顶栏「下载与上传」按钮右上角的角标：有进行中的下载或上传时弹出显示总数，超过 99 显示 99+。
class DownloadsBadge extends StatelessWidget {
  const DownloadsBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final downloads = CloudDownloads.instance.activeCount;
    final uploads = CloudUploads.instance.activeCount;
    return ListenableBuilder(
      listenable: Listenable.merge([downloads, uploads]),
      builder: (context, _) => _badge(context, theme, downloads.value + uploads.value),
    );
  }

  Widget _badge(BuildContext context, MuseloTheme theme, int n) {
    return Builder(
      builder: (context) => AnimatedScale(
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
