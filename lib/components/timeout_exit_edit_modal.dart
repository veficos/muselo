import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart' show TextInputAction;
import 'package:flutter/widgets.dart';

import '../config/legacy_values.dart';
import '../core/common.dart';
import '../core/player/timeout_exit.dart';
import '../lang/i18n.dart';
import '../store/setting/hook.dart';
import '../store/setting/state.dart';
import '../theme/theme.dart';
import '../utils/pixel_ratio.dart';
import 'common/button.dart';
import 'common/input.dart';
import 'common/popup.dart';
import 'common/text.dart';
import 'ios/ios_list.dart';
import 'ios/ios_theme.dart';
import '../utils/frame.dart';
import '../theme/tokens/tokens.dart';

/// 自定义时长上限（分钟），即 24 小时。
const _maxMin = 1440;
/// 从输入中提取第一个正整数（不以 0 开头）作为分钟数。
final _rxp = RegExp(r'([1-9]\d*)');

/// 把秒数格式化为 `m:ss` 风格的倒计时文本，不足一小时时省略小时段（如 `05:09`、`1:02:03`）。
String formatTime(int time) {
  final h = time ~/ 3600;
  final hStr = h > 0 ? '$h:' : '';
  time = time % 3600;
  final m = (time ~/ 60).toString().padLeft(2, '0');
  final s = (time % 60).toString().padLeft(2, '0');
  return '$hStr$m:$s';
}

/// 定时停止的按钮文案与状态（对应旧版 useTimeInfo 的返回值）。
///
/// [active] 表示正在倒计时；[isPlayedStop] 表示倒计时已结束、正在等当前歌曲播完再停止。
class TimeInfo {
  final String cancelText;
  final String confirmText;
  final bool isPlayedStop;
  final bool active;
  const TimeInfo({
    this.cancelText = '',
    this.confirmText = '',
    this.isPlayedStop = false,
    this.active = false,
  });
}

/// 订阅定时停止的倒计时，把状态整理成 [TimeInfo] 交给 [builder]（对应旧版 useTimeInfo）。
///
/// 只在「计时中 / 未计时」切换时重建，而不是每秒重建；切换语言时重新订阅以刷新文案。
class TimeInfoBuilder extends StatefulWidget {
  final Widget Function(BuildContext context, TimeInfo info) builder;
  const TimeInfoBuilder({super.key, required this.builder});
  @override
  State<TimeInfoBuilder> createState() => _TimeInfoBuilderState();
}

class _TimeInfoBuilderState extends State<TimeInfoBuilder> {
  TimeInfo _info = const TimeInfo();
  bool? _active;
  void Function()? _remove;
  late String _locale;

  @override
  void initState() {
    super.initState();
    _locale = i18n.locale;
    _bindTimer();
    i18n.addListener(_handleLanguage);
  }

  void _handleLanguage() {
    if (_locale == i18n.locale) return;
    _locale = i18n.locale;
    _remove?.call();
    _bindTimer();
  }

  void _bindTimer() {
    _active = null;
    // time < 0 表示当前没有倒计时。
    _remove = onTimeUpdate((int time, bool isPlayedStop) {
      if (!mounted) return;
      if (time < 0) {
        if (_active == true) {
          setState(
            () => _info = TimeInfo(
              cancelText: isPlayedStop
                  ? i18n.t('timeout_exit_btn_wait_cancel')
                  : '',
              isPlayedStop: isPlayedStop,
            ),
          );
          _active = false;
        }
      } else if (_active != true) {
        setState(
          () => _info = TimeInfo(
            cancelText: i18n.t('timeout_exit_btn_cancel'),
            confirmText: i18n.t('timeout_exit_btn_update'),
            isPlayedStop: isPlayedStop,
            active: true,
          ),
        );
        _active = true;
      }
    });
  }

  @override
  void dispose() {
    i18n.removeListener(_handleLanguage);
    _remove?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _info);
}

/// 顶部状态卡：月亮图标、剩余时间大字（等宽数字）与说明；倒计时结束、等待歌曲播完时显示「正在等待」。
class _TimeoutExitStatus extends StatefulWidget {
  const _TimeoutExitStatus();
  @override
  State<_TimeoutExitStatus> createState() => _TimeoutExitStatusState();
}

class _TimeoutExitStatusState extends State<_TimeoutExitStatus> {
  int _time = -1;
  bool _isPlayedStop = false;
  void Function()? _remove;

  @override
  void initState() {
    super.initState();
    _remove = onTimeUpdate((int time, bool isPlayedStop) {
      if (!mounted) return;
      setState(() {
        _time = time;
        _isPlayedStop = isPlayedStop;
      });
    });
  }

  @override
  void dispose() {
    _remove?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = context.theme;
    final active = _time >= 0;
    final String big;
    final String caption;
    if (active) {
      big = formatTime(_time);
      caption = context.t('timeout_exit_status_caption');
    } else if (_isPlayedStop) {
      big = context.t('timeout_exit_status_waiting');
      caption = context.t('timeout_exit_btn_wait_tip');
    } else {
      big = context.t('timeout_exit_status_off');
      caption = context.t('timeout_exit_tip_off');
    }
    final on = active || _isPlayedStop;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: _inset),
      child: IosCard(
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: scaleSizeH(18), horizontal: IosMetrics.rowInset),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(
              on ? CupertinoIcons.moon_zzz_fill : CupertinoIcons.moon_zzz,
              size: scaleSizeW(30),
              color: on ? IosColors.tint(theme) : IosColors.tertiaryLabel(theme),
            ),
            SizedBox(height: scaleSizeH(8)),
            // 每秒变化的文字使用 Flutter 文本：原生文本视图异步测量宽度，内容变化时会被截断。
            Text(
              big,
              maxLines: 1,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: active ? setSpText(40) : setSpText(IosType.ptTitle3),
                fontWeight: active ? IosType.semibold : IosType.medium,
                color: on ? IosColors.label(theme) : IosColors.secondaryLabel(theme),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            SizedBox(height: scaleSizeH(4)),
            Text(
              caption,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: setSpText(IosType.ptFootnote), color: IosColors.secondaryLabel(theme)),
            ),
          ]),
        ),
      ),
    );
  }
}

/// 面板内容的左右内缩。
double get _inset => scaleSizeW(12);

/// 常用时长预设（分钟）。
const _presets = [15, 30, 45, 60, 90];

/// 定时停止播放的 iOS 底部面板：状态卡、常用时长（点一下立即开始）、自定义分钟数、「等歌曲播完再停止」开关；
/// 计时中或等待停止时底部显示红色的取消按钮。通过 [TimeoutExitEditModalState.show] 打开。
class TimeoutExitEditModal extends StatefulWidget {
  final TimeInfo timeInfo;
  const TimeoutExitEditModal({super.key, required this.timeInfo});
  @override
  State<TimeoutExitEditModal> createState() => TimeoutExitEditModalState();
}

class TimeoutExitEditModalState extends State<TimeoutExitEditModal> {
  final _popupKey = GlobalKey<MuseloPopupState>();
  bool _visible = false;
  final _textController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _textController.addListener(_onTextChanged);
  }

  @override
  void dispose() {
    _textController.removeListener(_onTextChanged);
    _textController.dispose();
    super.dispose();
  }

  /// 自定义分钟数的校验结果：null 表示可以开始；空字符串表示尚未输入（不显示错误，只禁用按钮）；
  /// 其他值为显示在输入框下方的错误说明。
  String? _customError = '';

  String? _validate(String text) {
    final timeStr = legacyTrim(text);
    if (timeStr.isEmpty) return '';
    final m = _rxp.firstMatch(timeStr);
    if (m == null) return i18n.t('input_error');
    final minutes = int.tryParse(m[1]!);
    if (minutes == null || minutes > _maxMin) return i18n.t('timeout_exit_tip_max', {'num': _maxMin});
    return null;
  }

  void _onTextChanged() {
    final error = _validate(_textController.text);
    if (error != _customError && mounted) setState(() => _customError = error);
  }

  /// 显示面板，并把输入框预填为上次设置的分钟数。
  void _handleShow() {
    _popupKey.currentState?.setVisible(true);
    final v = settingState.setting['player.timeoutExit'];
    _textController.text = legacyTruthy(v) ? '$v' : '';
  }

  /// 打开面板；首次调用时才挂载弹层，下一帧再显示。
  void show() {
    if (_visible) {
      _handleShow();
    } else {
      setState(() => _visible = true);
      requestAnimationFrameWhenMounted(_popupKey, () => _handleShow());
    }
  }

  /// 取消按钮：等待播完状态下取消等待；计时中则停止计时。
  void _handleCancel() {
    if (widget.timeInfo.isPlayedStop) {
      cancelTimeoutExit();
      return;
    }
    if (!widget.timeInfo.active) return;
    // 停止后顶部状态卡就地变为「未开启」，不再另弹提示。
    stopTimeoutExit();
  }

  /// 开始（或重新开始）计时并记住所选分钟数。面板保持打开：剩余时间直接显示在顶部状态卡、所选预设高亮，
  /// 状态在原处呈现而不弹 toast。
  void _start(int minutes) {
    if (minutes <= 0 || minutes > _maxMin) return;
    cancelTimeoutExit();
    startTimeoutExit(minutes * 60);
    updateSetting({'player.timeoutExit': '$minutes'});
    _textController.text = '$minutes';
    FocusManager.instance.primaryFocus?.unfocus();
  }

  void _handleCustom() {
    // 输入不合法时，输入框下方已有红色说明且「开始」不可点；这里只拦截键盘回车提交。
    if (_validate(_textController.text) != null) return;
    _start(int.parse(_rxp.firstMatch(legacyTrim(_textController.text))![1]!));
  }

  Widget _presetButton(BuildContext context, int minutes, bool selected) {
    final theme = context.theme;
    return Expanded(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: scaleSizeW(3)),
        child: Semantics(
          button: true,
          selected: selected,
          label: '$minutes ${context.t('timeout_exit_min')}',
          excludeSemantics: true,
          child: MuseloTouchableOpacity(
            activeOpacity: 0.6,
            onPress: () => _start(minutes),
            child: IosCard(
              radius: scaleSizeW(12),
              child: Container(
                height: scaleSizeH(58),
                alignment: Alignment.center,
                decoration: selected
                    ? BoxDecoration(
                        color: IosColors.tint(theme).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(MuseloRadius.scaled(scaleSizeW(12))),
                      )
                    : null,
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  MuseloText(
                    '$minutes',
                    size: IosType.ptTitle3,
                    fontWeight: IosType.semibold,
                    color: selected ? IosColors.tint(theme) : IosColors.label(theme),
                    style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()]),
                  ),
                  MuseloText(
                    context.t('timeout_exit_min'),
                    size: IosType.ptCaption1,
                    color: selected ? IosColors.tint(theme) : IosColors.secondaryLabel(theme),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();
    final theme = context.theme;
    final info = widget.timeInfo;
    final current = int.tryParse('${settingState.setting['player.timeoutExit'] ?? ''}');
    final showCancel = info.active || info.isPlayedStop;
    final sectionMargin = EdgeInsets.only(bottom: scaleSizeH(16));
    return MuseloPopup(
      key: _popupKey,
      title: context.t('timeout_exit_title'),
      child: SingleChildScrollView(
        padding: EdgeInsets.only(top: scaleSizeH(4)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const _TimeoutExitStatus(),
            SizedBox(height: scaleSizeH(18)),
            Padding(
              padding: EdgeInsetsDirectional.fromSTEB(_inset + IosMetrics.rowInset, 0, _inset, scaleSizeH(7)),
              child: MuseloText(context.t('timeout_exit_presets'), size: IosType.ptFootnote, color: IosColors.secondaryLabel(theme)),
            ),
            Padding(
              padding: EdgeInsetsDirectional.fromSTEB(_inset - scaleSizeW(3), 0, _inset - scaleSizeW(3), scaleSizeH(16)),
              child: Row(children: [
                for (final m in _presets) _presetButton(context, m, info.active && current == m),
              ]),
            ),
            IosSection(
              header: context.t('timeout_exit_custom'),
              inset: _inset,
              margin: sectionMargin,
              children: [
                IosRowShell(
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Expanded(
                      child: MuseloInput(
                        placeholder: context.t('timeout_exit_input_tip'),
                        controller: _textController,
                        keyboardType: TextInputType.number,
                        returnKeyType: TextInputAction.done,
                        onSubmitEditing: (_) => _handleCustom(),
                        backgroundColor: theme.tokens.inputFill,
                        maxLength: 4,
                      ),
                    ),
                    SizedBox(width: scaleSizeW(8)),
                    MuseloText(context.t('timeout_exit_min'), color: IosColors.secondaryLabel(theme)),
                    SizedBox(width: scaleSizeW(12)),
                    MuseloTouchableOpacity(
                      activeOpacity: 0.5,
                      disabled: _customError != null,
                      onPress: _handleCustom,
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: scaleSizeH(6)),
                        // 文案随计时状态在「开始 / 更新定时」之间切换，用 Flutter 文本避免被截断。
                        child: Text(
                          info.active ? info.confirmText : context.t('timeout_exit_start'),
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: setSpText(IosType.ptBody),
                            fontWeight: IosType.semibold,
                            color: _customError != null ? theme.tokens.labelDisabled : IosColors.tint(theme),
                          ),
                        ),
                      ),
                    ),
                  ]),
                  // 输入不合法：在输入行下方用红色脚注说明（iOS 表单写法），不弹提示。
                  if (_customError != null && _customError!.isNotEmpty)
                    Padding(
                      padding: EdgeInsets.only(top: scaleSizeH(4)),
                      child: MuseloText(_customError!, size: IosType.ptFootnote, color: IosColors.destructiveText(theme)),
                    ),
                  ]),
                ),
                SettingValueBuilder<bool>(
                  settingKey: 'player.timeoutExitPlayed',
                  builder: (context, v) => IosSwitchRow(
                    title: context.t('timeout_exit_label_isPlayed'),
                    value: v,
                    onChanged: (c) => updateSetting({'player.timeoutExitPlayed': c}),
                  ),
                ),
              ],
            ),
            if (showCancel)
              IosSection(
                inset: _inset,
                margin: EdgeInsets.only(bottom: scaleSizeH(6)),
                children: [
                  IosRow(title: info.cancelText, destructive: true, centerTitle: true, onTap: _handleCancel),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
