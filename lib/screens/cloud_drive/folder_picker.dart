import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator, CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../components/common/text.dart';
import '../../components/ios/ios_alert.dart';
import '../../components/ios/ios_text_prompt.dart';
import '../../components/ios/ios_theme.dart';
import '../../core/cloud/accounts.dart' show cloudDriveFor;
import '../../core/cloud/drive.dart';
import '../../core/cloud/library.dart';
import '../../core/cloud/models.dart';
import '../../lang/i18n.dart';
import '../../theme/theme.dart';
import '../../utils/pixel_ratio.dart';
import 'actions.dart' show cloudErrorText;

typedef _PathItem = ({String id, String name});

/// 弹框选择网盘里的一个文件夹（默认用于上传，[title] / [confirmLabel] 可改成别的用途，如移动歌曲）。
///
/// 从上次上传选的文件夹开始；没有记录或已失效时沿「Muselo/Music」走到能到达的最深一层。可进入子文件夹、
/// 点路径返回上级、新建文件夹。确认后返回所选文件夹，[remember] 时记作下次上传的默认位置；
/// 取消或仍在加载时返回 null。[excludeId] 是正在移动的文件夹：不列出它，也就进不了它的子文件夹。
Future<CloudUploadTarget?> showCloudFolderPicker(
  BuildContext context,
  CloudAccount account, {
  String? title,
  String? confirmLabel,
  bool remember = true,
  String? excludeId,
}) async {
  final drive = cloudDriveFor(account);
  if (drive == null) return null;
  final state = _PickerState(drive, excludeId);
  unawaited(state.start(account));
  final r = await showIosAlert(
    context: context,
    title: title ?? i18n.t('cloud_upload_pick_folder'),
    message: account.name,
    content: _FolderPicker(state: state),
    actions: [
      IosAlertAction(i18n.t('cancel'), cancel: true),
      IosAlertAction(confirmLabel ?? i18n.t('cloud_upload_here'), preferred: true),
    ],
  );
  final target = r == 1 && !state.loading && !state.insideExcluded ? state.target : null;
  state.dispose();
  if (target != null && remember) unawaited(saveCloudUploadTarget(account, target));
  return target;
}

// 选择器的导航状态。_gen 标识最新一次加载，过期的加载结果直接丢弃。
class _PickerState extends ChangeNotifier {
  _PickerState(this.drive, this.excludeId);
  final CloudDrive drive;
  final String? excludeId;

  List<_PathItem> path = [];
  List<CloudFile> folders = const [];
  bool loading = true;
  Object? error;
  bool _disposed = false;
  int _gen = 0;

  String get currentId => path.isEmpty ? drive.rootId : path.last.id;
  CloudUploadTarget get target => CloudUploadTarget(currentId, List.of(path));

  /// 当前路径是否在被排除的文件夹里（只可能来自上次记住的位置）。
  bool get insideExcluded => excludeId != null && path.any((p) => p.id == excludeId);

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  // 打开时定位：优先上次的文件夹，否则沿「Muselo/Music」能走多深走多深。
  Future<void> start(CloudAccount account) async {
    final saved = await lastCloudUploadTarget(account, drive.rootId);
    if (saved != null) {
      path = List.of(saved.path);
      if (insideExcluded) path = [];
      if (await _load()) return;
      path = [];
    }
    if (!await _load()) return;
    for (final name in [cloudBackupFolder, cloudUploadFolder]) {
      final hit = folders.where((f) => f.name == name).firstOrNull;
      if (hit == null) break;
      path = [...path, (id: hit.id, name: hit.name)];
      if (!await _load()) return;
    }
  }

  // 列出当前文件夹的子文件夹；失败时记下错误并返回 false，被更新的加载取代时也返回 false。
  Future<bool> _load() async {
    final gen = ++_gen;
    loading = true;
    error = null;
    _notify();
    try {
      final list = await drive.list(currentId);
      if (gen != _gen) return false;
      folders = [for (final f in list) if (f.isDir && f.id != excludeId) f]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      loading = false;
      _notify();
      return true;
    } catch (e) {
      if (gen != _gen) return false;
      folders = const [];
      error = e;
      loading = false;
      _notify();
      return false;
    }
  }

  void enter(CloudFile folder) {
    path = [...path, (id: folder.id, name: folder.name)];
    unawaited(_load());
  }

  // 回到路径的第 [depth] 层，0 为根目录。
  void jump(int depth) {
    path = path.sublist(0, depth);
    unawaited(_load());
  }

  // 新建子文件夹并进入；名称不能含文件系统非法字符。
  Future<void> create(BuildContext context) async {
    final name = (await showIosTextPrompt(
      context: context,
      title: i18n.t('cloud_upload_new_folder'),
      placeholder: i18n.t('cloud_upload_new_folder_name'),
      validator: (t) => t.trim().isNotEmpty && !t.contains(RegExp(r'[\\/:*?"<>|]')),
    ))?.trim();
    if (name == null || name.isEmpty || _disposed) return;
    loading = true;
    _notify();
    try {
      final id = await drive.ensureFolder(currentId, name);
      if (_disposed) return;
      path = [...path, (id: id, name: name)];
      await _load();
    } catch (e) {
      error = e;
      loading = false;
      _notify();
    }
  }
}

class _FolderPicker extends StatelessWidget {
  final _PickerState state;
  const _FolderPicker({required this.state});

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final secondary = IosColors.secondaryLabel(theme);
    final accent = IosColors.tint(theme);
    return ListenableBuilder(
      listenable: state,
      builder: (context, _) {
        final crumbs = <Widget>[
          _Crumb(label: i18n.t('cloud_upload_root'), onTap: state.path.isEmpty ? null : () => state.jump(0), color: state.path.isEmpty ? IosColors.label(theme) : accent),
          for (var i = 0; i < state.path.length; i++) ...[
            MuseloText(' / ', size: 12, color: secondary),
            _Crumb(
              label: state.path[i].name,
              onTap: i == state.path.length - 1 ? null : () => state.jump(i + 1),
              color: i == state.path.length - 1 ? IosColors.label(theme) : accent,
            ),
          ],
        ];
        Widget list;
        if (state.loading) {
          list = const Center(child: CupertinoActivityIndicator());
        } else if (state.error != null) {
          list = Center(child: MuseloText(cloudErrorText(state.error!), size: 12, color: secondary, textAlign: TextAlign.center));
        } else if (state.folders.isEmpty) {
          list = Center(child: MuseloText(i18n.t('cloud_upload_no_subfolders'), size: 12, color: secondary));
        } else {
          list = ListView.builder(
            itemCount: state.folders.length,
            itemBuilder: (context, i) {
              final f = state.folders[i];
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => state.enter(f),
                child: Container(
                  height: scaleSizeH(38),
                  decoration: BoxDecoration(border: Border(bottom: BorderSide(color: IosColors.separator(theme), width: 0.5))),
                  child: Row(children: [
                    Icon(CupertinoIcons.folder_fill, size: 17, color: accent),
                    const SizedBox(width: 8),
                    Expanded(child: MuseloText(f.name, size: 13, color: IosColors.label(theme), numberOfLines: 1)),
                    Icon(CupertinoIcons.chevron_right, size: 13, color: secondary),
                  ]),
                ),
              );
            },
          );
        }
        return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // 路径短时靠左；过长时可横向滚动，并默认显示末尾的当前文件夹（reverse + minWidth 实现）。
          LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              reverse: true,
              child: ConstrainedBox(constraints: BoxConstraints(minWidth: constraints.maxWidth), child: Row(children: crumbs)),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(height: scaleSizeH(220), child: list),
          const SizedBox(height: 8),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: state.loading ? null : () => state.create(context),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(CupertinoIcons.folder_badge_plus, size: 16, color: accent),
              const SizedBox(width: 6),
              MuseloText(i18n.t('cloud_upload_new_folder'), size: 13, color: accent),
            ]),
          ),
        ]);
      },
    );
  }
}

class _Crumb extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final Color color;
  const _Crumb({required this.label, required this.onTap, required this.color});

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: MuseloText(label, size: 12, color: color, numberOfLines: 1),
  );
}
