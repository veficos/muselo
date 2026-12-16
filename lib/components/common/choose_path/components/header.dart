import 'package:flutter/material.dart';

import '../../../../store/common/hook.dart';
import '../../../../theme/theme.dart';
import '../../../../utils/fs.dart';
import '../../../../utils/pixel_ratio.dart';
import '../../button.dart';
import '../../icon.dart';
import '../../modal.dart';
import '../../text.dart';
import 'list_item.dart';
import 'new_folder_modal.dart';
import 'open_storage_modal.dart';
import '../../../../theme/tokens/tokens.dart';
import '../../../glass/glass.dart';

class ChoosePathHeader extends StatefulWidget {
  final String title;
  final String path;
  final Future<List<PathItem>> Function(String dir) onRefreshDir;
  final Future<List<PathItem>> Function(String dir) onOpenDir;
  const ChoosePathHeader({
    super.key,
    required this.title,
    required this.path,
    required this.onRefreshDir,
    required this.onOpenDir,
  });
  @override
  State<ChoosePathHeader> createState() => _ChoosePathHeaderState();
}

class _ChoosePathHeaderState extends State<ChoosePathHeader> {
  final _newFolderKey = GlobalKey<NewFolderModalState>();
  final _openStorageKey = GlobalKey<OpenStorageModalState>();
  List<String> _storagePaths = [];

  @override
  void initState() {
    super.initState();
    _checkExternalStoragePath();
  }

  void _checkExternalStoragePath() {
    _storagePaths = [];
    getExternalStoragePaths().then((paths) async {
      for (final p in paths) {
        try {
          if (!(await stat(p)).canRead) continue;
        } catch (_) {
          continue;
        }
        _storagePaths.add(p);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final path = widget.path;
    final onRefreshDir = widget.onRefreshDir;
    final onOpenDir = widget.onOpenDir;
    void refresh() {
      onRefreshDir(path);
      _checkExternalStoragePath();
    }

    Widget action(String icon, VoidCallback onPress) => MuseloTouchableOpacity(
      onPress: onPress,
      child: Padding(
        padding: EdgeInsetsDirectional.only(start: scaleSizeW(10)),
        child: Padding(
          padding: EdgeInsets.symmetric(
            vertical: scaleSizeH(8),
            horizontal: scaleSizeW(6),
          ),
          child: MuseloIcon(icon, color: theme.tokens.accent, size: 22),
        ),
      ),
    );
    return StatusbarHeightBuilder(
      builder: (context, statusBarHeight) {
        return Stack(
          children: [
            MuseloStopTap(
              child: Container(
                height: scaleSizeH(50) + statusBarHeight,
                padding: EdgeInsetsDirectional.only(
                  top: statusBarHeight,
                  start: scaleSizeW(15),
                  end: scaleSizeW(15),
                ),
                decoration: BoxDecoration(
                  color: theme.tokens.background,
                  boxShadow: MuseloGlass.cardShadows(theme),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          MuseloText(
                            widget.title,
                            color: theme.tokens.accent,
                            numberOfLines: 1,
                          ),
                          Padding(
                            padding: EdgeInsets.only(top: scaleSizeH(1)),
                            child: MuseloText(
                              widget.path,
                              color: theme.tokens.accent,
                              size: MuseloType.ptLabel,
                              numberOfLines: 1,
                            ),
                          ),
                        ],
                      ),
                    ),
                    action(
                      'sd-card',
                      () => _openStorageKey.currentState?.show(_storagePaths),
                    ),
                    action(
                      'add_folder',
                      () => _newFolderKey.currentState?.show(path),
                    ),
                    action('available_updates', refresh),
                  ],
                ),
              ),
            ),
            OpenStorageModal(key: _openStorageKey, onOpenDir: onOpenDir),
            NewFolderModal(key: _newFolderKey, onRefreshDir: onRefreshDir),
          ],
        );
      },
    );
  }
}
