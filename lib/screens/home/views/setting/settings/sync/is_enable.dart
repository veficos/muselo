import 'package:flutter/widgets.dart';
import '../../../../../../config/legacy_values.dart';
import '../../../../../../utils/legacy_string.dart';

import '../../../../../../core/common.dart';
import '../../../../../../core/sync.dart';
import '../../../../../../event/state_event.dart';
import '../../../../../../lang/i18n.dart';
import '../../../../../../plugins/sync/constants.dart';
import '../../../../../../plugins/sync/index.dart';
import '../../../../../../store/setting/hook.dart';
import '../../../../../../store/sync/hook.dart';
import '../../../../../../store/sync/state.dart' as sync_store;
import '../../../../../../utils/data.dart';
import '../../../../../../utils/native_modules/utils.dart';
import '../../components/check_box_item.dart';
import '../../components/input_item.dart';
import '../../../../../../components/ios/ios_list.dart';
import '../../../../../../components/ios/ios_text_prompt.dart';
import '../other/_rows.dart';
import '../../../../../../utils/frame.dart';

final _addressRxp = RegExp(r'^https?://\S+', caseSensitive: false);

// 同步服务器地址输入：只接受 http(s):// 开头的地址，空值视为清除；不合法的已存值显示为空。
class _HostInput extends StatefulWidget {
  final void Function(String host) setHost;
  final dynamic host;
  final bool disabled;
  const _HostInput({
    required this.setHost,
    required this.host,
    this.disabled = false,
  });
  @override
  State<_HostInput> createState() => _HostInputState();
}

class _HostInputState extends State<_HostInput> {
  /// 地址不合法时的说明：保留用户输入且不保存（以前会清空输入并只弹一个 toast）。
  String? _error;

  void _setHostAddress(String value, void Function(String host) callback) {
    final trimmed = legacyTrim(value);
    if (trimmed.isNotEmpty && !_addressRxp.hasMatch(trimmed)) {
      setState(() => _error = i18n.t('setting_sync_host_value_error_tip'));
      return;
    }
    if (_error != null) setState(() => _error = null);
    callback(trimmed);
    if (legacyJsonEqual(widget.host, trimmed)) return;
    widget.setHost(trimmed);
  }

  @override
  Widget build(BuildContext context) {
    final host = widget.host;
    final hostAddress = _addressRxp.hasMatch(legacyString(host)) ? host : '';
    return InputItem(
      editable: !widget.disabled,
      value: hostAddress,
      label: context.t('setting_sync_host_label'),
      onChanged: _setHostAddress,
      keyboardType: TextInputType.url,
      placeholder: context.t('setting_sync_host_value_tip'),
      error: _error,
    );
  }
}

/// 同步开关行组：启用开关（没有服务器地址时禁用）、本机 IP、同步状态、服务器地址输入（启用后不可编辑）。
class IsEnable extends StatefulWidget {
  final dynamic host;
  final void Function(dynamic host) setHost;
  const IsEnable({super.key, required this.host, required this.setHost});
  @override
  State<IsEnable> createState() => _IsEnableState();
}

class _IsEnableState extends State<IsEnable> {
  bool _prompting = false;
  String _address = '';
  String? _lastMessage;

  @override
  void initState() {
    super.initState();
    getSyncHost().then((host) {
      if (!mounted) return;
      widget.setHost(host);
    }).ignore();
    getWIFIIPV4Address().then((address) {
      if (!mounted) return;
      setState(() => _address = address);
    }).ignore();
    stateEvent.on('syncStatusUpdated', _handleSyncStatusUpdated);
    requestAnimationFrame(() => _handleSyncStatusUpdated());
  }

  @override
  void dispose() {
    stateEvent.off('syncStatusUpdated', _handleSyncStatusUpdated);
    super.dispose();
  }

  // 同步状态变化时按消息码处理：需要连接码时弹输入框。同一消息只处理一次。
  void _handleSyncStatusUpdated([dynamic status]) {
    final message =
        (status is SyncStatus ? status : sync_store.state.status).message;
    if (message == _lastMessage) return;
    _lastMessage = message;
    if (!mounted) return;
    switch (message) {
      case SyncCode.authFailed:
        // 连接码错误直接写在重新输入的弹框里，不另弹提示
        _promptCode(i18n.t('setting_sync_code_fail'));
        break;
      case SyncCode.missingAuthCode:
        _promptCode();
        break;
      // IP 被封禁：同步状态行已就地显示原因（见 _getStatus），不再弹提示
      default:
        break;
    }
  }

  void _setIsEnableSync(bool enable) {
    updateSetting({'sync.enable': enable});
  }

  // 开启时记入历史地址并连接，关闭时断开。
  void _handleSetEnableSync(bool enable) {
    _setIsEnableSync(enable);
    if (enable) addSyncHostHistory(widget.host).ignore();
    (enable ? connectServer(widget.host) : disconnectServer()).ignore();
  }

  void _handleUpdateHost(String h) {
    if (legacyJsonEqual(h, widget.host)) return;
    setSyncHost(h).ignore();
    widget.setHost(h);
  }

  // 同步状态行文字：封禁、认证失败用专门文案，其余显示服务端消息或启用 / 未启用。
  String _getStatus(BuildContext context, SyncStatus syncStatus) {
    switch (syncStatus.message) {
      case SyncCode.msgBlockedIp:
        return context.t('setting_sync_code_blocked_ip');
      case SyncCode.authFailed:
        return context.t('setting_sync_code_fail');
      default:
        return syncStatus.message?.isNotEmpty == true
            ? syncStatus.message!
            : syncStatus.status
            ? context.t('setting_sync_status_enabled')
            : context.t('sync_status_disabled');
    }
  }

  /// 用 iOS 文本输入弹框输入连接码：取消则清空同步消息，确认则带码重连。同一时间只弹一个。
  /// [error] 为上一次输入的连接码被拒绝时的说明，显示在弹框正文里。
  Future<void> _promptCode([String error = '']) async {
    if (_prompting) return;
    _prompting = true;
    final code = await showIosTextPrompt(
      context: context,
      title: i18n.t('setting_sync_code_label'),
      message: error,
      placeholder: i18n.t('setting_sync_code_input_tip'),
    );
    _prompting = false;
    if (code == null) {
      setSyncMessage('');
      return;
    }
    if (!mounted) return;
    connectServer(widget.host, code).ignore();
  }

  @override
  Widget build(BuildContext context) {
    return SettingValueBuilder<bool>(
      settingKey: 'sync.enable',
      builder: (context, isEnableSync) => IosRowDivided(children: [
            CheckBoxItem(
              disabled: !legacyTruthy(widget.host),
              check: isEnableSync,
              label: context.t('setting_sync_enable'),
              onChange: _handleSetEnableSync,
            ),
            SettingInfoRow(
              title: context.t('setting_sync_address', {'address': ''}),
              value: _address,
            ),
            SyncStatusBuilder(
              builder: (context, syncStatus) => SettingInfoRow(
                title: context.t('setting_sync_status', {'status': ''}),
                value: _getStatus(context, syncStatus),
              ),
            ),
            _HostInput(
              setHost: _handleUpdateHost,
              host: widget.host,
              disabled: isEnableSync,
            ),
      ]),
    );
  }
}
