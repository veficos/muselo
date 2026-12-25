import 'dart:math' as math;

import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../components/common/button.dart';
import '../../components/common/logo.dart';
import '../../components/common/text.dart';
import '../../components/ios/ios_list.dart';
import '../../components/ios/ios_theme.dart';
import '../../components/page_content.dart';
import '../../config/legacy_values.dart' show legacyTruthy;
import '../../core/source_repo.dart';
import '../../core/user_api.dart' show syncScriptSources;
import '../../lang/i18n.dart';
import '../../navigation/navigation.dart' as navigations;
import '../../store/setting/state.dart' show settingState;
import '../../store/user_api/index.dart' as user_api;
import '../../theme/theme.dart';
import '../../theme/tokens/tokens.dart';
import '../../theme/typography.dart';
import '../../utils/log.dart' as logger;
import '../../utils/music_sdk/api_source.dart' show userApiKindOf;
import '../../utils/pixel_ratio.dart';
import '../../components/ios/ios_prominent_button.dart';
import '../source_manage/adapters.dart' show SourceKind;

/// 引导的页面状态；downloading、failed、choose 同属第二步「源仓库」。
enum _Step { welcome, downloading, failed, choose, done }

/// 单个音乐源的试用状态。
enum _Probe { idle, testing, ok, failed }

/// 源仓库引导，共三步：欢迎 → 源仓库（下载官方源仓库、查看导入结果、挑选可用的音乐源）→ 完成。
///
/// 官方源仓库一次带来平台源、音乐源、音频源、主题与均衡器。平台源与音频源全部自动运行，
/// 音乐源同一时间只能用一个，所以只有音乐源需要挑选。
///
/// 首次启动时仅在还没有任何源和仓库时自动出现（见 [shouldShowSourceRepoGuide]）；无论完成、跳过还是返回离开，
/// 之后都不再自动出现，可在「设置 › 源管理」中重新运行。重新运行时若官方仓库已下载，则跳过下载直接进入挑选。
class SourceRepoGuide extends StatefulWidget {
  final String componentId;
  const SourceRepoGuide({super.key, required this.componentId});
  @override
  State<SourceRepoGuide> createState() => _SourceRepoGuideState();
}

class _SourceRepoGuideState extends State<SourceRepoGuide> {
  _Step _step = _Step.welcome;
  SourceRepoProgress _progress = const SourceRepoProgress(SourceRepoStage.connect);
  String _error = '';

  /// 本次下载（或之前已下载）的官方仓库 id。
  String? _repoId;

  /// 该仓库导入的音乐源。
  List<Map<String, dynamic>> _sources = const [];
  final Map<String, _Probe> _probe = {};
  final Map<String, String> _probeError = {};
  String? _activeId;

  /// 正在试用或自动挑选时为 true，期间禁止其他操作。
  bool _busy = false;

  /// 是否处于「自动挑选」过程中（主按钮显示进行中）。
  bool _auto = false;

  late final RepoRef _ref = parseRepoUrl(officialSourceRepoUrl)!;

  /// 是否已通过完成或跳过记录过引导结束；以返回键等方式离开时由 dispose 补记。
  bool _finished = false;

  /// 已订阅的官方仓库记录（重新运行引导时存在），没有则为 null。
  Map<String, dynamic>? get _existingRepo => sourceRepoList.value.where((r) => refOf(r).url == _ref.url).firstOrNull;

  @override
  void dispose() {
    if (!_finished) markSourceRepoGuideDone();
    super.dispose();
  }

  /// 进入挑选页：列出仓库导入的音乐源，当前正在使用且已初始化成功的源直接标为选中。
  /// 同时调用 [syncScriptSources] 启动尚未运行的平台源与音频源（它们无需挑选）。
  void _openChoose(String repoId) {
    final active = settingState.setting['common.apiSource']?.toString();
    syncScriptSources();
    final list = [for (final a in user_api.state.list) if (a['repo'] == repoId && userApiKindOf(a) == 'music') a];
    final ready = active != null && list.any((a) => a['id'] == active) && legacyTruthy(user_api.state.status.status);
    setState(() {
      _repoId = repoId;
      _sources = list;
      _error = '';
      if (ready) {
        _activeId = active;
        _probe[active] = _Probe.ok;
      }
      _step = _Step.choose;
    });
  }

  String _nameOf(String id) => _sources.where((a) => a['id'] == id).firstOrNull?['name']?.toString() ?? '';

  /// 下载官方仓库（不自动启用音乐源，留给用户挑选）；已下载过则直接进入挑选。
  Future<void> _download() async {
    final existing = _existingRepo;
    if (existing != null) {
      _openChoose(existing['id'] as String);
      return;
    }
    setState(() {
      _step = _Step.downloading;
      _progress = const SourceRepoProgress(SourceRepoStage.connect);
    });
    try {
      final result = await addSourceRepo(
        officialSourceRepoUrl,
        autoActivate: false,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      if (!mounted) return;
      _openChoose(result.repoId);
    } catch (e, stack) {
      logger.log.error('source repo guide: $e\n$stack');
      if (!mounted) return;
      // 仓库其实已经添加过（例如上次引导中途退出）时，直接进入挑选而不报错。
      final repo = _existingRepo;
      if (repo != null) {
        _openChoose(repo['id'] as String);
        return;
      }
      setState(() {
        _error = e is SourceRepoException ? e.message : e.toString().replaceFirst(RegExp(r'^\w*Exception: '), '');
        _step = _Step.failed;
      });
    }
  }

  /// 试用（初始化并启用）单个音乐源，成功则设为选中，失败记录原因。
  Future<void> _try(String id) async {
    if (_busy) return;
    IosHaptics.selection();
    setState(() {
      _busy = true;
      _probe[id] = _Probe.testing;
      _probeError.remove(id);
    });
    final r = await tryActivateUserApi(id);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _probe[id] = r.ok ? _Probe.ok : _Probe.failed;
      if (r.ok) {
        _activeId = id;
      } else {
        _probeError[id] = r.message.isEmpty ? i18n.t('source_repo_guide_init_failed') : r.message;
        if (_activeId == id) _activeId = null;
      }
    });
    if (r.ok) IosHaptics.medium();
  }

  /// 在尚未试用失败的源中依次尝试，停在第一个成功的源上；全部失败时在页脚提示。
  Future<void> _autoPick() async {
    if (_busy) return;
    final ids = [for (final a in _sources) if (_probe[a['id']] != _Probe.failed) a['id'] as String];
    setState(() {
      _busy = true;
      _auto = true;
    });
    String? current;
    final found = await autoActivateUserApi(ids, onTry: (id) {
      if (!mounted) return;
      setState(() {
        if (current != null && _probe[current] == _Probe.testing) _probe[current!] = _Probe.failed;
        current = id;
        _probe[id] = _Probe.testing;
      });
    });
    if (!mounted) return;
    setState(() {
      _busy = false;
      _auto = false;
      if (found != null) {
        _probe[found] = _Probe.ok;
        _activeId = found;
      } else if (current != null) {
        _probe[current!] = _Probe.failed;
      }
    });
    if (found != null) {
      IosHaptics.medium();
    } else {
      _showNoneWorked();
    }
  }

  void _showNoneWorked() => setState(() => _error = i18n.t('source_repo_guide_none_worked'));

  /// 记录引导已完成并关闭页面。
  void _finish() {
    _finished = true;
    markSourceRepoGuideDone();
    navigations.pop(widget.componentId);
  }

  void _toDone() {
    setState(() => _step = _Step.done);
  }


  // ───────────────────────── 布局 ─────────────────────────
  //
  // 遵循 iOS 引导页惯例：内容区居中限宽，大标题、说明和功能列表；
  // 底部固定步骤圆点、圆角主按钮和纯文字的次要操作；步骤切换像导航推入一样横向滑动。
  // 下载、失败与挑选同属第二步「源仓库」，圆点位置不变。

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return PageContent(
      child: Padding(
        padding: EdgeInsets.only(top: top),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ClipRect(
                child: AnimatedSwitcher(
                  duration: MuseloMotion.of(context, IosMotion.page),
                  switchInCurve: IosMotion.pageCurve,
                  switchOutCurve: IosMotion.pageCurve,
                  layoutBuilder: (current, previous) => Stack(
                    fit: StackFit.expand,
                    children: [...previous, ?current],
                  ),
                  transitionBuilder: (child, animation) {
                    // 新页从右侧推入、旧页向左退出，同时交叉淡入淡出。
                    final incoming = child.key == ValueKey(_step);
                    final slide = Tween(begin: Offset(incoming ? 0.28 : -0.28, 0), end: Offset.zero).animate(animation);
                    return FadeTransition(opacity: animation, child: SlideTransition(position: slide, child: child));
                  },
                  child: KeyedSubtree(
                    key: ValueKey(_step),
                    child: switch (_step) {
                      _Step.welcome => _buildWelcome(context),
                      _Step.downloading => _buildDownloading(context),
                      _Step.failed => _buildFailed(context),
                      _Step.choose => _buildChoose(context),
                      _Step.done => _buildDone(context),
                    },
                  ),
                ),
              ),
            ),
            _buildActions(context),
          ],
        ),
      ),
    );
  }

  /// 可滚动的页面主体；[center] 为 true 时内容不足一屏则垂直居中。
  Widget _page(List<Widget> children, {bool center = false}) => LayoutBuilder(
        builder: (context, c) {
          final v = MuseloSpace.lg;
          final fade = scaleSizeH(24);
          // 底部渐隐，内容滚到按钮区上沿时不会被生硬截断。
          return ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (rect) => LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: const [Color(0xFFFFFFFF), Color(0xFFFFFFFF), Color(0x00FFFFFF)],
              stops: [0, 1 - fade / math.max(rect.height, 1), 1],
            ).createShader(rect),
            child: SingleChildScrollView(
              padding: EdgeInsets.only(top: v, bottom: v + fade),
              child: _Readable(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: math.max(0, c.maxHeight - v * 2 - fade)),
                  child: Column(
                    mainAxisAlignment: center ? MainAxisAlignment.center : MainAxisAlignment.start,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: children,
                  ),
                ),
              ),
            ),
          );
        },
      );

  Widget _buildWelcome(BuildContext context) {
    return _page([
      SizedBox(height: scaleSizeH(24)),
      const Center(child: _AppIcon()),
      SizedBox(height: MuseloSpace.xl),
      _Title(context.t('source_repo_guide_welcome_title'), large: true),
      SizedBox(height: MuseloSpace.md),
      _Body(context.t('source_repo_guide_welcome_body')),
      SizedBox(height: scaleSizeH(36)),
      _Feature(
        icon: CupertinoIcons.tray_arrow_down_fill,
        title: context.t('source_repo_guide_feature_import_title'),
        body: context.t('source_repo_guide_feature_import'),
      ),
      _Feature(
        icon: CupertinoIcons.arrow_2_circlepath,
        title: context.t('source_repo_guide_feature_update_title'),
        body: context.t('source_repo_guide_feature_update'),
      ),
      _Feature(
        icon: CupertinoIcons.arrow_right_arrow_left,
        title: context.t('source_repo_guide_feature_manage_title'),
        body: context.t('source_repo_guide_feature_manage'),
      ),
    ]);
  }

  Widget _buildDownloading(BuildContext context) {
    final importing = _progress.stage == SourceRepoStage.import && _progress.total > 0;
    return _page(center: true, [
      Center(child: _ProgressRing(value: importing ? _progress.done / _progress.total : null)),
      SizedBox(height: MuseloSpace.xl),
      _Title(context.t('source_repo_guide_downloading_title')),
      SizedBox(height: MuseloSpace.sm),
      _Body(context.t('source_repo_guide_downloading_body', {'name': _ref.fullName})),
      SizedBox(height: MuseloSpace.xl),
      _Stages(progress: _progress, failed: false),
    ]);
  }

  Widget _buildFailed(BuildContext context) {
    final theme = context.theme;
    return _page(center: true, [
      Center(
        child: _PopIn(child: Icon(CupertinoIcons.exclamationmark_triangle_fill, size: scaleSizeW(72), color: theme.tokens.warning)),
      ),
      SizedBox(height: MuseloSpace.xl),
      _Title(context.t('source_repo_guide_failed_title')),
      SizedBox(height: MuseloSpace.sm),
      _Body(_error),
      SizedBox(height: MuseloSpace.xl),
      _Stages(progress: _progress, failed: true),
    ]);
  }

  /// 仓库导入结果：每类源一行显示数量，平台源和音频源额外显示正在运行的个数。
  Widget _buildImported(BuildContext context) {
    final repoId = _repoId!;
    final counts = repoKindCounts(repoId);
    String valueOf(SourceKind kind, int count) {
      if (kind != SourceKind.platform && kind != SourceKind.audio) return '$count';
      final running = user_api.state.list
          .where((a) => a['repo'] == repoId && userApiKindOf(a) == kind.id && legacyTruthy(user_api.state.statusOf(kind.id, a['id'] as String?).status))
          .length;
      return context.t('source_repo_guide_running', {'running': '$running', 'count': '$count'});
    }

    return IosSection(
      header: context.t('source_repo_guide_imported', {'name': _ref.fullName}),
      margin: EdgeInsets.zero,
      children: [
        for (final kind in SourceKind.values)
          if ((counts[kind.id] ?? 0) > 0)
            IosRow(
              title: kind.name(context),
              leading: IosIconTile(kind.icon, color: kind.color),
              value: valueOf(kind, counts[kind.id]!),
            ),
      ],
    );
  }

  Widget _buildChoose(BuildContext context) {
    final theme = context.theme;
    final total = repoScriptTotal(_repoId!);
    if (_sources.isEmpty) {
      return _page([
        SizedBox(height: scaleSizeH(12)),
        _Title(context.t('source_repo_guide_imported_title')),
        SizedBox(height: MuseloSpace.sm),
        _Body(context.t('source_repo_guide_imported_body', {'count': '$total'})),
        SizedBox(height: MuseloSpace.xl),
        _buildImported(context),
      ]);
    }
    final footer = _error.isNotEmpty
        ? _error
        : context.t(_activeId == null ? 'source_repo_guide_choose_hint' : 'source_repo_guide_choose_footer');
    return _page([
      SizedBox(height: scaleSizeH(12)),
      _Title(context.t('source_repo_guide_choose_title')),
      SizedBox(height: MuseloSpace.sm),
      _Body(context.t('source_repo_guide_choose_body', {'count': '$total'})),
      SizedBox(height: MuseloSpace.xl),
      _buildImported(context),
      SizedBox(height: MuseloSpace.xl),
      IosSection(
        header: context.t('source_name_music'),
        margin: EdgeInsets.zero,
        children: [
          for (final api in _sources)
            _SourceRow(
              api: api,
              probe: _probe[api['id']] ?? _Probe.idle,
              error: _probeError[api['id']],
              selected: _activeId == api['id'],
              onTap: _busy ? null : () => _try(api['id'] as String),
            ),
        ],
      ),
      Padding(
        padding: EdgeInsetsDirectional.fromSTEB(
          IosMetrics.groupInset + IosMetrics.rowInset,
          scaleSizeH(7),
          IosMetrics.groupInset + IosMetrics.rowInset,
          0,
        ),
        // 提示随状态变化，用 Flutter 文本（[_Label]），避免原生文本视图异步测量造成错位。
        child: _Label(footer, pt: IosType.ptFootnote, color: _error.isNotEmpty ? theme.tokens.destructive : IosColors.secondaryLabel(theme)),
      ),
    ]);
  }

  Widget _buildDone(BuildContext context) {
    final theme = context.theme;
    final name = _activeId == null ? null : _nameOf(_activeId!);
    // 仓库里没有音乐源时不存在「稍后再选」，直接显示就绪。
    if (name == null && _sources.isEmpty) {
      return _page(center: true, [
        Center(child: _PopIn(child: Icon(CupertinoIcons.checkmark_circle_fill, size: scaleSizeW(88), color: theme.tokens.success))),
        SizedBox(height: MuseloSpace.xl),
        _Title(context.t('source_repo_guide_done_title'), large: true),
        SizedBox(height: MuseloSpace.md),
        _Body(context.t('source_repo_guide_done_no_music_body')),
      ]);
    }
    return _page(center: true, [
      Center(
        child: _PopIn(
          child: Icon(
            name == null ? CupertinoIcons.music_albums_fill : CupertinoIcons.checkmark_circle_fill,
            size: scaleSizeW(88),
            color: name == null ? IosColors.tint(theme) : theme.tokens.success,
          ),
        ),
      ),
      SizedBox(height: MuseloSpace.xl),
      _Title(context.t(name == null ? 'source_repo_guide_done_later_title' : 'source_repo_guide_done_title'), large: true),
      SizedBox(height: MuseloSpace.md),
      _Body(name == null ? context.t('source_repo_guide_done_later_body') : context.t('source_repo_guide_done_body', {'name': name})),
    ]);
  }

  /// 底部操作区：（欢迎页的安全提示）、步骤圆点、主按钮与次要按钮，内容随步骤变化。
  Widget _buildActions(BuildContext context) {
    final bottom = MediaQuery.paddingOf(context).bottom;
    final (String label, VoidCallback? onPress, bool loading) = switch (_step) {
      _Step.welcome => (context.t(_existingRepo == null ? 'source_repo_guide_download' : 'source_repo_guide_continue'), _download, false),
      // 进度已由上方进度环表示，按钮只显示当前阶段文字，不再叠加加载指示。
      _Step.downloading => (_stageText(context), null, false),
      _Step.failed => (context.t('source_repo_guide_retry'), _download, false),
      _Step.choose => _sources.isEmpty
          ? (context.t('source_repo_guide_continue'), _toDone, false)
          : _activeId != null && !_busy
          ? (context.t('source_repo_guide_use', {'name': _nameOf(_activeId!)}), _toDone, false)
          : _auto
              ? (context.t('source_repo_guide_auto_trying'), null, true)
              : (context.t('source_repo_guide_auto'), _busy ? null : _autoPick, false),
      _Step.done => (context.t('source_repo_guide_start'), _finish, false),
    };
    final (String? secondary, VoidCallback? onSecondary) = switch (_step) {
      _Step.welcome || _Step.failed => (context.t('source_repo_guide_setup_later'), _finish),
      _Step.choose when _sources.isNotEmpty => (context.t('source_repo_guide_later'), _busy ? null : _toDone),
      _ => (null, null),
    };
    return _Readable(
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(_buttonInset, MuseloSpace.sm, _buttonInset, MuseloSpace.sm + (bottom > 0 ? 0 : MuseloSpace.sm)),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_step == _Step.welcome) ...[
            _SafetyNote(context.t('source_repo_guide_safety', {'repo': '${_ref.host}/${_ref.fullName}'})),
            SizedBox(height: MuseloSpace.lg),
          ],
          // 圆点紧贴固定在底部的主按钮上方，因此每一步的位置都相同。
          _StepDots(
            current: switch (_step) {
              _Step.welcome => 0,
              _Step.done => 2,
              _ => 1,
            },
            count: 3,
          ),
          SizedBox(height: MuseloSpace.md),
          IosProminentButton(label, loading: loading, onPress: onPress),
          SizedBox(height: scaleSizeH(4)),
          // 没有次要操作时也占位，主按钮不会随步骤上下跳动。
          _SecondaryButton(label: secondary, onPress: onSecondary),
        ]),
      ),
    );
  }

  String _stageText(BuildContext context) => switch (_progress.stage) {
        SourceRepoStage.connect => context.t('source_repo_stage_connect'),
        SourceRepoStage.download => context.t('source_repo_stage_download'),
        SourceRepoStage.import => context.t('source_repo_stage_import', {'done': '${_progress.done}', 'total': '${_progress.total}'}),
        SourceRepoStage.init => context.t('source_repo_stage_init', {'name': _progress.name}),
      };
}

// ───────────────────────── 组件 ─────────────────────────

/// 正文左右留白，比分组列表更宽，使居中的长段落行长更舒适。
double get _textInset => scaleSizeW(32);
double get _buttonInset => scaleSizeW(24);

/// 在平板或横屏上限制内容最大宽度，避免单行过长。
class _Readable extends StatelessWidget {
  final Widget child;
  const _Readable({required this.child});
  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(constraints: BoxConstraints(maxWidth: scaleSizeW(560)), child: child),
      );
}

/// 直接用 Flutter [Text] 渲染的文字，用于随状态变化的文案：原生文本视图异步测量宽度，内容变化时会错位或截断。
class _Label extends StatelessWidget {
  final String text;
  final double pt;
  final Color color;
  final int? maxLines;
  const _Label(this.text, {required this.pt, required this.color, this.maxLines});
  @override
  Widget build(BuildContext context) => Text(
        text,
        maxLines: maxLines,
        overflow: maxLines == null ? null : TextOverflow.ellipsis,
        style: TextStyle(
          fontFamily: museloTypography.family,
          fontSize: setSpText(pt),
          color: color,
        ),
      );
}

/// 居中的页面大标题。
class _Title extends StatelessWidget {
  final String text;
  final bool large;
  const _Title(this.text, {this.large = false});
  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.symmetric(horizontal: _textInset),
        child: Semantics(
          header: true,
          child: MuseloText(
            text,
            size: large ? IosType.ptLargeTitle : IosType.ptTitle1,
            fontWeight: IosType.bold,
            color: IosColors.label(context.theme),
            textAlign: TextAlign.center,
          ),
        ),
      );
}

/// 居中的说明正文。
class _Body extends StatelessWidget {
  final String text;
  const _Body(this.text);
  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.symmetric(horizontal: _textInset),
        child: MuseloText(
          text,
          size: IosType.ptBody,
          color: IosColors.secondaryLabel(context.theme),
          textAlign: TextAlign.center,
          style: const TextStyle(height: 1.45),
        ),
      );
}

/// 欢迎页顶部的应用图标，使用真实的 Muselo 图标（品牌只在此处出现一次）。
/// 图标底色很浅，所以加细描边和柔和阴影，在浅色背景上也能看清轮廓。
class _AppIcon extends StatelessWidget {
  const _AppIcon();
  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final size = scaleSizeW(88);
    final shape = RoundedSuperellipseBorder(
      borderRadius: BorderRadius.circular(size * 0.225),
      side: BorderSide(color: theme.tokens.separator, width: 0.5),
    );
    return ExcludeSemantics(
      child: DecoratedBox(
        decoration: ShapeDecoration(
          shape: shape,
          shadows: [BoxShadow(color: const Color(0xFF000000).withValues(alpha: theme.isDark ? 0.4 : 0.12), blurRadius: scaleSizeW(18), offset: Offset(0, scaleSizeH(6)))],
        ),
        child: ClipPath(
          clipper: ShapeBorderClipper(shape: shape),
          child: const MuseloLogo(size: 88),
        ),
      ),
    );
  }
}

/// 步骤圆点，表示引导当前所处的步骤。只表示进度、不可点按，颜色用系统标签色而非强调色。
class _StepDots extends StatelessWidget {
  final int current;
  final int count;
  const _StepDots({required this.current, required this.count});
  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final d = scaleSizeW(7);
    return Semantics(
      label: context.t('source_repo_guide_step', {'step': '${current + 1}', 'total': '$count'}),
      excludeSemantics: true,
      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (var i = 0; i < count; i++)
          AnimatedContainer(
            duration: MuseloMotion.of(context, MuseloMotion.control),
            curve: MuseloMotion.standardCurve,
            margin: EdgeInsets.symmetric(horizontal: scaleSizeW(4)),
            width: d,
            height: d,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: i == current ? IosColors.label(theme) : IosColors.tertiaryLabel(theme),
            ),
          ),
      ]),
    );
  }
}

/// 欢迎页的功能条目：左侧着色图标，右侧粗体标题与说明。
class _Feature extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;
  const _Feature({required this.icon, required this.title, required this.body});
  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(_textInset, 0, _textInset, MuseloSpace.xl),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: scaleSizeW(44),
          child: Padding(
            padding: EdgeInsets.only(top: scaleSizeH(2)),
            child: Icon(icon, size: scaleSizeW(30), color: IosColors.tint(theme)),
          ),
        ),
        SizedBox(width: MuseloSpace.md),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            MuseloText(title, size: IosType.ptSubhead, fontWeight: IosType.semibold, color: IosColors.label(theme)),
            SizedBox(height: scaleSizeH(2)),
            MuseloText(body, size: IosType.ptSubhead, color: IosColors.secondaryLabel(theme), style: const TextStyle(height: 1.4)),
          ]),
        ),
      ]),
    );
  }
}

/// 安全提示，仿 iOS 隐私说明样式：小图标在上，文字居中在下。
class _SafetyNote extends StatelessWidget {
  final String text;
  const _SafetyNote(this.text);
  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Icon(CupertinoIcons.lock_shield_fill, size: scaleSizeW(20), color: IosColors.tint(theme)),
      SizedBox(height: MuseloSpace.xs + 2),
      MuseloText(text, size: IosType.ptCaption1, color: IosColors.secondaryLabel(theme), textAlign: TextAlign.center),
    ]);
  }
}

/// 下载进度环：[value] 为 null 时（连接、下载阶段）显示旋转的弧，导入阶段显示确定进度。
class _ProgressRing extends StatefulWidget {
  final double? value;
  const _ProgressRing({required this.value});
  @override
  State<_ProgressRing> createState() => _ProgressRingState();
}

class _ProgressRingState extends State<_ProgressRing> with SingleTickerProviderStateMixin {
  late final _spin = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat();

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final size = scaleSizeW(88);
    final value = widget.value;
    return SizedBox.square(
      dimension: size,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: value ?? 0),
        duration: MuseloMotion.of(context, MuseloMotion.control),
        curve: MuseloMotion.standardCurve,
        builder: (context, v, _) => AnimatedBuilder(
          animation: _spin,
          builder: (context, _) => CustomPaint(
            painter: _RingPainter(
              track: theme.tokens.controlTrack,
              color: IosColors.tint(theme),
              value: value == null ? null : v,
              rotation: _spin.value,
              stroke: scaleSizeW(5),
            ),
            child: Center(
              child: Icon(CupertinoIcons.arrow_down, size: size * 0.36, color: IosColors.tint(theme)),
            ),
          ),
        ),
      ),
    );
  }
}

/// 画进度环：底轨加进度弧；[value] 为 null 时画一段随 [rotation] 旋转的弧。
class _RingPainter extends CustomPainter {
  final Color track;
  final Color color;
  final double? value;
  final double rotation;
  final double stroke;
  _RingPainter({required this.track, required this.color, required this.value, required this.rotation, required this.stroke});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, 0, math.pi * 2, false, paint..color = track);
    paint.color = color;
    if (value == null) {
      canvas.drawArc(rect, rotation * math.pi * 2 - math.pi / 2, math.pi * 0.55, false, paint);
    } else if (value! > 0) {
      canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * value!.clamp(0.0, 1.0), false, paint);
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.value != value || old.rotation != rotation || old.color != color || old.track != track || old.stroke != stroke;
}

/// 结果图标的弹出缩放动画（0.6 → 1，略带回弹）。
class _PopIn extends StatelessWidget {
  final Widget child;
  const _PopIn({required this.child});
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.6, end: 1),
        duration: MuseloMotion.of(context, MuseloMotion.emphasized),
        curve: Curves.easeOutBack,
        builder: (context, s, child) => Transform.scale(scale: s, child: child),
        child: child,
      );
}

enum _StageState { pending, active, done, failed }

/// 下载步骤清单：连接、下载、导入，每步显示一个状态图标；导入阶段附带 done/total。
class _Stages extends StatelessWidget {
  final SourceRepoProgress progress;
  final bool failed;
  const _Stages({required this.progress, required this.failed});

  @override
  Widget build(BuildContext context) {
    final stage = progress.stage;
    _StageState stateOf(SourceRepoStage s) {
      // 导入完成后就进入挑选页，所以这里不会遇到 init 阶段。
      if (failed && s == stage) return _StageState.failed;
      if (s.index < stage.index) return _StageState.done;
      if (s == stage) return _StageState.active;
      return _StageState.pending;
    }

    final importDetail = stage == SourceRepoStage.import && progress.total > 0 ? '${progress.done}/${progress.total}' : null;
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: scaleSizeW(260)),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          _StageRow(label: context.t('source_repo_guide_stage_connect'), state: stateOf(SourceRepoStage.connect)),
          _StageRow(label: context.t('source_repo_guide_stage_download'), state: stateOf(SourceRepoStage.download)),
          _StageRow(label: context.t('source_repo_guide_stage_import'), state: stateOf(SourceRepoStage.import), detail: importDetail),
        ]),
      ),
    );
  }
}

/// 步骤清单中的一行。
class _StageRow extends StatelessWidget {
  final String label;
  final _StageState state;
  final String? detail;
  const _StageRow({required this.label, required this.state, this.detail});
  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final size = scaleSizeW(18);
    final Widget lead = switch (state) {
      _StageState.done => Icon(CupertinoIcons.checkmark_circle_fill, size: size, color: theme.tokens.success),
      _StageState.active => SizedBox.square(dimension: size, child: CupertinoActivityIndicator(radius: size * 0.42, color: IosColors.secondaryLabel(theme))),
      _StageState.failed => Icon(CupertinoIcons.xmark_circle_fill, size: size, color: theme.tokens.destructive),
      _StageState.pending => Icon(CupertinoIcons.circle, size: size, color: IosColors.tertiaryLabel(theme)),
    };
    return Padding(
      padding: EdgeInsets.symmetric(vertical: scaleSizeH(6)),
      child: Row(children: [
        lead,
        SizedBox(width: MuseloSpace.md),
        Expanded(
          child: _Label(
            label,
            pt: IosType.ptSubhead,
            color: state == _StageState.pending ? IosColors.tertiaryLabel(theme) : IosColors.label(theme),
            maxLines: 1,
          ),
        ),
        if (detail != null) _Label(detail!, pt: IosType.ptSubhead, color: IosColors.secondaryLabel(theme)),
      ]),
    );
  }
}

/// 音乐源行，类似 iOS 选择列表：点按即试用，选中项右侧打勾，失败项显示原因。
class _SourceRow extends StatelessWidget {
  final Map<String, dynamic> api;
  final _Probe probe;
  final String? error;
  final bool selected;
  final VoidCallback? onTap;
  const _SourceRow({required this.api, required this.probe, required this.error, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final version = api['version']?.toString() ?? '';
    final author = api['author']?.toString() ?? '';
    final description = api['description']?.toString() ?? '';
    final meta = [if (version.isNotEmpty) (version.startsWith('v') ? version : 'v$version'), if (author.isNotEmpty) author, if (description.isNotEmpty) description]
        .join(' · ');
    final (String sub, Color subColor) = switch (probe) {
      _Probe.testing => (context.t('source_repo_guide_testing'), IosColors.secondaryLabel(theme)),
      _Probe.ok => (context.t('source_repo_guide_ok'), theme.tokens.success),
      _Probe.failed => (error ?? '', theme.tokens.destructive),
      _Probe.idle => (meta, IosColors.secondaryLabel(theme)),
    };
    final Widget? trailing = switch (probe) {
      _Probe.testing => CupertinoActivityIndicator(radius: scaleSizeW(9), color: IosColors.secondaryLabel(theme)),
      _Probe.ok when selected => Icon(CupertinoIcons.checkmark_alt, size: scaleSizeW(22), color: IosColors.tint(theme)),
      _Probe.failed => Icon(CupertinoIcons.exclamationmark_circle_fill, size: scaleSizeW(20), color: theme.tokens.destructive),
      _ => null,
    };
    return Semantics(
      button: true,
      selected: selected,
      child: MuseloTouchableHighlight(
        onPress: onTap,
        underlayColor: theme.tokens.highlight,
        child: IosRowShell(
          minHeight: IosMetrics.rowWithSubtitle,
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                _Label(api['name']?.toString() ?? '', pt: IosType.ptBody, color: IosColors.label(theme), maxLines: 1),
                if (sub.isNotEmpty) ...[
                  SizedBox(height: scaleSizeH(2)),
                  _Label(sub, pt: IosType.ptFootnote, color: subColor, maxLines: 2),
                ],
              ]),
            ),
            SizedBox(width: MuseloSpace.sm),
            SizedBox(width: scaleSizeW(24), child: Center(child: trailing)),
          ]),
        ),
      ),
    );
  }
}

/// 主按钮下方的纯文字次要操作；[label] 为 null 时只占位。
class _SecondaryButton extends StatelessWidget {
  final String? label;
  final VoidCallback? onPress;
  const _SecondaryButton({required this.label, required this.onPress});
  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    // 有无次要操作都保持同一高度（最小点按区域），主按钮才不会随步骤跳动。
    final height = IosMetrics.touchTarget;
    if (label == null) return SizedBox(height: height);
    final enabled = onPress != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      child: MuseloTouchableOpacity(
        activeOpacity: 0.5,
        disabled: !enabled,
        onPress: onPress ?? () {},
        child: SizedBox(
          height: height,
          child: Center(
            child: _Label(label!, pt: IosType.ptBody, color: enabled ? IosColors.tint(theme) : IosColors.tertiaryLabel(theme), maxLines: 1),
          ),
        ),
      ),
    );
  }
}
