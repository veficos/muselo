import 'package:flutter/widgets.dart';

import '../../../../../../components/ios/ios_list.dart';
import '../../../../../../lang/i18n.dart';
import '../../../../../../utils/data.dart'
    show clearLyric, clearOtherSource, getMetaCache;
import '../../../../../../utils/tools.dart';
import '../../components/button.dart' as setting;
import '_rows.dart';

/// 「其他缓存」分组：清理换源缓存与歌词原始数据缓存。
class MetaCache extends StatefulWidget {
  const MetaCache({super.key});
  @override
  State<MetaCache> createState() => _MetaCacheState();
}

class _MetaCacheState extends State<MetaCache> {
  bool _otherSourceCleaning = false;
  bool _lyricCleaning = false;
  List<String>? _otherSourceKeys;
  List<String>? _lyricKeys;

  /// 清理前确认：标题与确认按钮都写明具体动作，按钮为红色。
  Future<bool> _confirm(String action) => confirmDialog(
        title: action,
        message: i18n.t('confirm_tip'),
        confirmButtonText: action,
        destructive: true,
      );

  void _handleGetMetaCache() {
    getMetaCache().then((info) {
      if (!mounted) return;
      setState(() {
        _otherSourceKeys = info.otherSourceKeys;
        _lyricKeys = info.lyricKeys;
      });
    });
  }

  Future<void> _handleCleanOtherSourceCache() async {
    if (_otherSourceKeys?.isNotEmpty != true) return;
    if (!await _confirm(i18n.t('setting__other_other_source_clear_btn')) || !mounted) return;
    setState(() => _otherSourceCleaning = true);
    clearOtherSource(_otherSourceKeys)
        .then((_) {
          toast(i18n.t('setting_other_cache_clear_success_tip'));
        })
        .whenComplete(() {
          if (!mounted) return;
          _handleGetMetaCache();
          setState(() => _otherSourceCleaning = false);
        });
  }

  Future<void> _handleCleanLyricKeysCache() async {
    if (_lyricKeys?.isNotEmpty != true) return;
    if (!await _confirm(i18n.t('setting__other_lyric_raw_clear_btn')) || !mounted) return;
    setState(() => _lyricCleaning = true);
    clearLyric(_lyricKeys)
        .then((_) {
          toast(i18n.t('setting_other_cache_clear_success_tip'));
        })
        .whenComplete(() {
          if (!mounted) return;
          _handleGetMetaCache();
          setState(() => _lyricCleaning = false);
        });
  }

  @override
  void initState() {
    super.initState();
    _handleGetMetaCache();
  }

  @override
  Widget build(BuildContext context) {
    final getting = settingLabel(context.t('setting_other_cache_getting'));
    // 每种缓存一行：红色的清理操作，行尾是可清理的条目数（读取中显示「获取中」）
    return IosSection(
      header: context.t('setting__other_meta_cache'),
      children: [
        setting.Button(
          context.t('setting__other_other_source_clear_btn'),
          value: _otherSourceKeys == null ? getting : '${_otherSourceKeys!.length}',
          destructive: true,
          disabled: _otherSourceCleaning || _otherSourceKeys?.isNotEmpty != true,
          onPress: _handleCleanOtherSourceCache,
        ),
        setting.Button(
          context.t('setting__other_lyric_raw_clear_btn'),
          value: _lyricKeys == null ? getting : '${_lyricKeys!.length}',
          destructive: true,
          disabled: _lyricCleaning || _lyricKeys?.isNotEmpty != true,
          onPress: _handleCleanLyricKeysCache,
        ),
      ],
    );
  }
}
