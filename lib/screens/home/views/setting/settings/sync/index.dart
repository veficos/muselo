import 'package:flutter/widgets.dart';

import '../../../../../../lang/i18n.dart';
import '../../components/section.dart';
import 'history.dart';
import 'is_enable.dart';

class Sync extends StatefulWidget {
  const Sync({super.key});
  @override
  State<Sync> createState() => _SyncState();
}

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
