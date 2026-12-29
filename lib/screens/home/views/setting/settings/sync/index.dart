import 'package:flutter/widgets.dart';

import '../../../../../../lang/i18n.dart';
import '../../components/section.dart';
import 'history.dart';
import 'is_enable.dart';

/// 设置 › 数据同步：开关、本机地址、同步状态、服务器地址与历史地址。
class Sync extends StatefulWidget {
  const Sync({super.key});
  @override
  State<Sync> createState() => _SyncState();
}

  // 同步地址由本页持有，供开关行与历史地址共享。
class _SyncState extends State<Sync> {
  dynamic _host = '';

  void _setHost(dynamic host) {
    if (!mounted) return;
    setState(() => _host = host);
  }

  @override
  Widget build(BuildContext context) {
    return Section(
      title: context.t('setting_sync'),
      children: [
        IsEnable(host: _host, setHost: _setHost),
        History(setHost: _setHost),
      ],
    );
  }
}
