import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter/widgets.dart';

import '../../../../../components/common/text.dart';
import '../../../../../components/ios/ios_alert.dart';
import '../../../../../components/ios/ios_theme.dart';
import '../../../../../core/ios_document_import.dart';
import '../../../../../core/local_folder_lists.dart' show LocalFolder, scanLocalFolders;
import '../../../../../core/local_music.dart' show LocalMusicLibrary;
import '../../../../../lang/i18n.dart';
import '../../../../../theme/theme.dart';
import '../../../../../utils/fs.dart' show externalStorageDirectoryPath;
import '../../../../../utils/log.dart';
import '../../../../../utils/pixel_ratio.dart';
import '../../../../../utils/tools.dart' show showFailureAlert;
import 'list_action.dart' show handleImportLocalPaths;

/// iOS 的「添加本地歌曲」。
///
/// iOS 没有可随意浏览的共享存储，也没有存储权限可申请：应用只能读取自己的「Muselo」文件夹，
/// 以及用户在系统文件选择器中亲手选中的文件。因此不使用 Android 那样的目录浏览器，而是提供三个入口：
/// - 从「文件」选择歌曲或文件夹：系统选择器只授予临时访问，原生侧趁授权期间复制到「Muselo › Imported Music」；
/// - 「Muselo」文件夹里的歌曲：已在沙盒内，原地加入，不占额外空间。
Future<void> showIosLocalImport(BuildContext context, Map<String, dynamic> listInfo) async {
  final r = await showIosActionSheet(
    context: context,
    title: i18n.t('list_select_local_file'),
    message: i18n.t('list_ios_import_tip', {'folder': iosImportDirName}),
    actions: [
      IosAlertAction(i18n.t('list_ios_import_files')),
      IosAlertAction(i18n.t('list_ios_import_folder')),
      IosAlertAction(i18n.t('list_ios_import_app_folder')),
      IosAlertAction(i18n.t('cancel'), cancel: true),
    ],
  );
  if (!context.mounted) return;
  switch (r) {
    case 0:
      await _pickFromFiles(context, listInfo, folder: false);
    case 1:
      await _pickFromFiles(context, listInfo, folder: true);
    case 2:
      await _pickAppFolder(context, listInfo);
  }
}

/// 通过系统文件选择器选择歌曲（[folder] 为 true 时选文件夹），复制完成后导入列表。
///
/// 进度框可取消复制；有失败项时先提示失败数量。
Future<void> _pickFromFiles(BuildContext context, Map<String, dynamic> listInfo, {required bool folder}) async {
  final progress = ValueNotifier<(int, int)>((0, 0));
  final finished = ValueNotifier(false);
  var dialogShown = false;
  IosAudioImportResult? result;
  try {
    result = await pickIosAudio(
      folder: folder,
      onProgress: (done, total) {
        progress.value = (done, total);
        // 选择器关闭、开始复制时才弹出进度框；原地使用的文件不需要复制，也就不弹
        if (dialogShown || finished.value || total == 0 || !context.mounted) return;
        dialogShown = true;
        showIosAlert(
          context: context,
          title: i18n.t('list_ios_import_copying'),
          barrierDismissible: false,
          content: _CopyProgress(progress: progress, finished: finished),
          actions: [IosAlertAction(i18n.t('cancel'), cancel: true)],
        ).then((_) {
          if (!finished.value) cancelIosAudioImport();
        });
      },
    );
  } on Exception catch (error) {
    log.warn('[iOS 导入] 打开文件选择器失败：${error is PlatformException ? error.message : error}');
    if (context.mounted) await showFailureAlert(i18n.t('list_ios_import_open_failed'), context: context);
    return;
  } finally {
    finished.value = true;
  }
  if (result == null || !context.mounted) return;
  if (result.failed > 0) {
    await showIosAlert(
      context: context,
      title: i18n.t('list_ios_import_failed_title', {'count': result.failed}),
      message: i18n.t('list_ios_import_failed_message'),
    );
  }
  if (result.files.isEmpty) {
    if (result.failed == 0 && !result.cancelled && context.mounted) await showFailureAlert(i18n.t('list_select_local_file_empty_tip'), context: context);
    return;
  }
  await handleImportLocalPaths(listInfo, result.files);
  _refreshLocalMusic();
}

/// 列出「Muselo」文件夹中的歌曲（按子文件夹分组）供选择，原地加入列表；文件夹为空时引导改从「文件」选择。
Future<void> _pickAppFolder(BuildContext context, Map<String, dynamic> listInfo) async {
  List<LocalFolder> folders;
  try {
    folders = await scanLocalFolders(externalStorageDirectoryPath);
  } catch (error) {
    log.warn('[iOS 导入] 扫描 Muselo 文件夹失败：$error');
    folders = const [];
  }
  if (!context.mounted) return;
  if (folders.isEmpty) {
    final r = await showIosAlert(
      context: context,
      title: i18n.t('list_ios_import_app_folder_empty'),
      message: i18n.t('list_ios_import_app_folder_empty_tip'),
      actions: [
        IosAlertAction(i18n.t('list_ios_import_files'), preferred: true),
        IosAlertAction(i18n.t('cancel'), cancel: true),
      ],
    );
    if (r == 0 && context.mounted) await _pickFromFiles(context, listInfo, folder: false);
    return;
  }
  final total = folders.fold(0, (n, f) => n + f.files.length);
  final r = await showIosActionSheet(
    context: context,
    title: i18n.t('list_ios_import_app_folder'),
    message: i18n.t('list_ios_import_app_folder_tip'),
    actions: [
      if (folders.length > 1) IosAlertAction(i18n.t('list_ios_import_all', {'count': total})),
      for (final f in folders)
        IosAlertAction(i18n.t('list_ios_import_folder_item', {
          'name': f.relPath.isEmpty ? 'Muselo' : f.relPath.split('/').join(' / '),
          'count': f.files.length,
        })),
      IosAlertAction(i18n.t('cancel'), cancel: true),
    ],
  );
  if (r == null || r < 0) return;
  final offset = folders.length > 1 ? 1 : 0;
  final List<String> files;
  if (offset == 1 && r == 0) {
    files = [for (final f in folders) ...f.files];
  } else if (r - offset < folders.length) {
    files = folders[r - offset].files;
  } else {
    return; // 点了「取消」
  }
  await handleImportLocalPaths(listInfo, files);
}

/// 本地音乐库已经扫描过时重新扫描，使刚导入的歌曲出现在库中。
void _refreshLocalMusic() {
  final library = LocalMusicLibrary.instance;
  if (library.loaded) library.scan();
}

/// 复制进度：「12 / 120」与进度条；复制结束后自动关闭所在的警告框。
class _CopyProgress extends StatefulWidget {
  final ValueNotifier<(int, int)> progress;
  final ValueNotifier<bool> finished;
  const _CopyProgress({required this.progress, required this.finished});
  @override
  State<_CopyProgress> createState() => _CopyProgressState();
}

class _CopyProgressState extends State<_CopyProgress> {
  @override
  void initState() {
    super.initState();
    widget.finished.addListener(_onFinished);
    if (widget.finished.value) WidgetsBinding.instance.addPostFrameCallback((_) => _onFinished());
  }

  @override
  void dispose() {
    widget.finished.removeListener(_onFinished);
    super.dispose();
  }

  void _onFinished() {
    if (mounted && widget.finished.value) dismissIosOverlay(context, -1);
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    return ValueListenableBuilder<(int, int)>(
      valueListenable: widget.progress,
      builder: (context, value, _) {
        final (done, total) = value;
        final ratio = total == 0 ? 0.0 : (done / total).clamp(0.0, 1.0);
        return Padding(
          padding: EdgeInsets.only(top: scaleSizeH(8)),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            MuseloText('$done / $total', size: IosType.ptFootnote, color: IosColors.secondaryLabel(theme)),
            SizedBox(height: scaleSizeH(8)),
            ClipRRect(
              borderRadius: BorderRadius.circular(scaleSizeH(2)),
              child: SizedBox(
                height: scaleSizeH(4),
                child: Stack(fit: StackFit.expand, children: [
                  ColoredBox(color: IosColors.separator(theme)),
                  FractionallySizedBox(alignment: Alignment.centerLeft, widthFactor: ratio, child: ColoredBox(color: IosColors.tint(theme))),
                ]),
              ),
            ),
            SizedBox(height: scaleSizeH(8)),
            MuseloText(context.t('list_ios_import_copying_tip'), size: IosType.ptFootnote, color: IosColors.secondaryLabel(theme), textAlign: TextAlign.center),
          ]),
        );
      },
    );
  }
}
