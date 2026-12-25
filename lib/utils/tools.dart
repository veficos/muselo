import '../components/ios/ios_alert.dart';
import 'platform_features.dart' show isDesktopPlatform;
import '../components/ios/ios_toast.dart';
import 'native_modules/background_timer.dart';
import 'native_text.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/constant.dart';
import '../config/global_data.dart';
import '../config/legacy_values.dart' show legacyNumberString;
import '../lang/i18n.dart';
import '../models/types.dart';
import '../navigation/navigator_key.dart';
import '../navigation/navigation.dart' show invokeDefaultBackPressHandler;
import '../plugins/storage.dart';
import 'crypto_utils.dart' as crypto;
import 'fs.dart';
import 'frame.dart';
import 'index.dart';
import 'legacy_json.dart';
import 'legacy_replacement.dart';
import 'legacy_undefined.dart';
import 'music_sdk/index.dart' as music_sdk;
import 'native_modules/utils.dart' as native_utils;
import 'native_modules/app_state.dart';
import 'native_modules/toast.dart';
import 'native_modules/linking.dart';
import 'window_size_tools.dart';

// 应用层通用工具：提示与对话框、权限引导、外链、分享、导入导出文件、布局判断等。

/// 系统语言设置（原生返回）。
Future<String?> getDeviceLanguage() => native_utils.getSystemLocales();

/// 应用是否在前台：Android 以 Activity 状态为准，其他平台用 Flutter 生命周期。
bool isActive() => defaultTargetPlatform == TargetPlatform.android
    ? nativeAppState.currentState == 'active'
    : WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

String get tempFilePath => '$temporaryDirectoryPath/tempFile';

/// 显示简短提示：各平台统一为 iOS 风格的 HUD 胶囊（见 showIosToast）。
/// Android 上应用不在前台（或界面尚未就绪）时改用系统 Toast，保证后台操作的提示仍能看到。
///
/// iOS 没有 toast，这个 HUD 只用于「用户刚完成的操作」的简短确认（已添加、已复制），
/// 以及不由用户直接触发的后台结果（后台下载 / 上传完成或失败）。不要用它报告：
/// - 表单校验错误：在输入框下方用红色脚注说明，并禁用确认按钮；
/// - 用户操作的失败：用 [showFailureAlert] 说明原因（可重试时带「重试」）；
/// - 界面上本来就能看到的状态（计时剩余时间、开关状态）：直接显示在原处。
void toast(String message, [String duration = 'short', String position = 'bottom']) {
  final text = nativeText(message);
  final foreground = defaultTargetPlatform != TargetPlatform.android || isActive();
  if (foreground && showIosToast(text, long: duration == 'long', position: position)) return;
  if (defaultTargetPlatform == TargetPlatform.android) {
    NativeToast.showWithGravityAndOffset(
      message,
      duration == 'long' ? NativeToast.long : NativeToast.short,
      position == 'top' ? NativeToast.top : position == 'center' ? NativeToast.center : NativeToast.bottom,
      0,
      position == 'center' ? 0 : 120,
    );
  }
}

/// 操作失败的警告框。iOS 没有 toast：直接响应用户操作的失败不能只闪一下提示，
/// 要用警告框说清楚「什么没做成」（[title]）以及「为什么 / 接下来怎么办」（[message]）。
/// 原始异常文本（e.toString()、平台或 HTTP 错误信息）用户看不懂，应由调用方写进日志，不要放在这里。
/// [onRetry] 非 null 时多一个「重试」按钮，只在重试代价很低（不必重新填写或选择）时提供。
/// 没有可用界面（启动早期等）时退回普通提示，至少让用户知道失败了。
Future<void> showFailureAlert(String title, {String message = '', FutureOr<void> Function()? onRetry, BuildContext? context}) async {
  final ctx = context ?? rootContext;
  if (ctx == null) {
    toast(message.isEmpty ? title : '$title\n$message', 'long');
    return;
  }
  final r = await showIosAlert(
    context: ctx,
    title: title,
    message: message,
    actions: [
      IosAlertAction(i18n.t('ok'), cancel: true),
      if (onRetry != null) IosAlertAction(i18n.t('retry'), preferred: true),
    ],
  );
  if (r == 1 && onRetry != null) await onRetry();
}

/// 带一个操作按钮（如「撤销」）的提示。没有可用的界面层时退回普通提示，此时没有按钮。
void toastWithAction(String message, String actionLabel, VoidCallback onAction) {
  final text = nativeText(message);
  if (showIosToast(text, actionLabel: nativeText(actionLabel), onAction: onAction)) return;
  toast(message);
}

/// 用外部应用打开链接；Android 走原版 Linking 通道。
Future<void> openUrl(String url) {
  if (defaultTargetPlatform == TargetPlatform.android) return NativeLinking.openUrl(url);
  return launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication).then((_) {});
}

/// 当前音乐源或音频源脚本是否支持 [source] 平台（以是否声明了该平台的音质列表为准；本地、网盘歌曲总是可用）。
bool assertApiSupport(String source) => source == 'local' || source == 'cloud' || !legacyNullish(legacyProperty(muselo.qualityList, source));

/// 退出应用：交给系统默认的返回处理（Android 上即退到后台 / 结束 Activity）。
void exitApp() {
  unawaited(invokeDefaultBackPressHandler());
}

/// 把数据按 JS JSON 规则序列化后 gzip 写入 [path]（导出备份）。
Future<void> handleSaveFile(String path, dynamic data) async {
  final bytes = gzip.encode(utf8.encode(legacyJsonEncode(data)));
  await writeBytes(path, bytes);
}

/// 读取导出文件：.json 直接按文本读取，其他按 gzip 解压。
/// 解析结果是字符串等基本类型时（被双重编码的旧文件），再尝试解析一次。
Future<dynamic> handleReadFile(String path) async {
  final isJSON = path.endsWith('.json');
  String data;
  if (isJSON) {
    data = await readFile(path);
  } else {
    data = utf8.decode(gzip.decode(await readBytes(path)));
  }
  dynamic d = legacyJsonDecode(data);
  if (d != null && d is! Map && d is! List) {
    try {
      d = legacyJsonDecode(d is num ? legacyNumberString(d) : d.toString());
    } catch (_) {
      return d;
    }
  }
  return d;
}

// 显示 iOS 风格警告框，返回被点按钮的下标；被关闭时为 null。[destructive] 只作用于多按钮时的最后一个按钮。
Future<int?> _alert({required String title, required String message, required List<String> buttons, bool cancelable = true, bool destructive = false}) async {
  final ctx = rootContext;
  if (ctx == null) return null;
  final last = buttons.length - 1;
  return showIosAlert(
    context: ctx,
    title: title,
    message: message,
    // 可取消时沿用 Alert 默认（点遮罩不关，返回键 / Esc 可关）；不可取消时只能点按钮。
    barrierDismissible: cancelable ? null : false,
    actions: [
      for (var i = 0; i < buttons.length; i++)
        IosAlertAction(
          buttons[i],
          cancel: buttons.length == 1 || i == 0,
          preferred: buttons.length > 1 && i == last && !destructive,
          destructive: buttons.length > 1 && i == last && destructive,
        ),
    ],
  );
}

/// 确认对话框；用户点了确认按钮时返回 true。
Future<bool> confirmDialog({
  String title = '',
  String message = '',
  String? cancelButtonText,
  String? confirmButtonText,
  bool bgClose = true,

  /// 用于删除、清空等不可撤销的操作：确认按钮显示为红色（iOS destructive），按钮文字应写明具体动作。
  bool destructive = false,
}) async {
  final r = await _alert(
    title: title,
    message: message,
    buttons: [cancelButtonText ?? i18n.t('cancel'), confirmButtonText ?? i18n.t('dialog_confirm')],
    cancelable: bgClose,
    destructive: destructive,
  );
  return r == 1;
}

/// 单按钮提示对话框。[resolveOnDismiss] 为 false 时，对话框被关闭（而非点按钮）后返回的 Future 永不完成。
Future<void> tipDialog({
  String title = '',
  String message = '',
  String? btnText,
  bool bgClose = true,
  bool resolveOnDismiss = true,
}) async {
  final selection = await _alert(title: title, message: message, buttons: [btnText ?? i18n.t('dialog_confirm')], cancelable: bgClose);
  if (selection == null && !resolveOnDismiss) await Completer<void>().future;
}

/// 写入剪贴板。
void clipboardWriteText(String str) => Clipboard.setData(ClipboardData(text: str));

/// 通知权限未开启且用户没有选过「不再提示」时，弹窗引导开启。
Future<void> checkNotificationPermission() async {
  final isHide = await getData<dynamic>(StorageDataPrefix.notificationTipEnable);
  if (isHide != null) return;
  final enabled = await native_utils.isNotificationsEnabled();
  if (enabled) return;
  return _permissionPrompt(
    title: i18n.t('notifications_check_title'),
    message: i18n.t('notifications_check_tip'),
    positiveText: i18n.t('agree_go'),
    hideKey: StorageDataPrefix.notificationTipEnable,
    request: native_utils.requestNotificationPermission,
  );
}

/// 应用未在电池优化白名单且用户没有选过「不再提示」时，弹窗引导加入。
Future<void> checkIgnoringBatteryOptimization() async {
  final isHide = await getData<dynamic>(StorageDataPrefix.ignoringBatteryOptimizationTipEnable);
  if (isHide != null) return;
  final enabled = await native_utils.isIgnoringBatteryOptimization();
  if (enabled) return;
  return _permissionPrompt(
    title: i18n.t('ignoring_battery_optimization_check_title'),
    message: i18n.t('ignoring_battery_optimization_check_tip'),
    positiveText: i18n.t('agree_to'),
    hideKey: StorageDataPrefix.ignoringBatteryOptimizationTipEnable,
    request: native_utils.requestIgnoreBatteryOptimization,
  );
}

// 三按钮的权限引导：不再提示（记住选择）/ 不同意 / 前往授权。
Future<void> _permissionPrompt({
  required String title,
  required String message,
  required String positiveText,
  required String hideKey,
  required Future<bool> Function() request,
}) {
  final completion = Completer<void>();
  unawaited(_alert(
    title: title,
    message: message,
    buttons: [i18n.t('never_show'), i18n.t('disagree'), positiveText],
    cancelable: false,
  ).then((selection) {
    // 不再提示、不同意、或在系统权限页拒绝，都是用户自己的选择，不再额外提示「已取消」。
    if (selection == 0) {
      unawaited(saveData(hideKey, '1'));
      completion.complete();
    } else if (selection == 1) {
      completion.complete();
    } else if (selection == 2) {
      requestAnimationFrame(() {
        unawaited(request().then((_) => completion.complete()));
      });
    }
  }, onError: completion.completeError));
  return completion.future;
}

/// 清除「不再提示」的记录，下次检查时重新引导。
Future<void> resetNotificationPermissionCheck() => removeData(StorageDataPrefix.notificationTipEnable);
Future<void> resetIgnoringBatteryOptimizationCheck() => removeData(StorageDataPrefix.ignoringBatteryOptimizationTipEnable);

/// 按文件名模板生成名称：模板中的「歌手」「歌名」分别替换为 [singer]、[name]（JS replace 语义，只替换第一个）。
String formatMusicName(String format, String name, String singer) => replaceWithJsTokens(
    replaceWithJsTokens(format, '歌手', singer), '歌名', name);

/// 分享歌曲名称与详情页链接：[shareType] 为 'system' 时调起系统分享，'clipboard' 时复制到剪贴板。
void shareMusic(Object? shareType, String downloadFileName, MusicInfo musicInfo) {
  final name = musicInfo.name;
  final singer = musicInfo.singer;
  final detailUrl = musicInfo.source == 'local' || musicInfo.source == 'cloud' ? '' : (music_sdk.getMusicDetailPageUrl(musicInfo.source, toOldMusicInfo(musicInfo)) ?? '');
  final musicTitle = formatMusicName(downloadFileName, name, singer);
  switch (shareType) {
    case 'system':
      native_utils.shareText(i18n.t('share_card_title_music', {'name': name}), i18n.t('share_title_music'),
          '${musicTitle.replaceAll(RegExp(r'\s'), '')}${detailUrl.isNotEmpty ? '\n$detailUrl' : ''}');
      break;
    case 'clipboard':
      clipboardWriteText('$musicTitle${detailUrl.isNotEmpty ? '\n$detailUrl' : ''}');
      toast(i18n.t('copy_name_tip'));
      break;
  }
}

/// 系统当前的深浅色：'dark' 或 'light'。
String getAppearance() {
  final b = WidgetsBinding.instance.platformDispatcher.platformBrightness;
  return b == Brightness.dark ? 'dark' : 'light';
}

bool getIsSupportedAutoTheme() => true;

/// 导入失败时，按文件实际类型提示用户应该在哪里导入。
void showImportTip(dynamic type) {
  String message;
  switch (type) {
    case 'defautlList':
    case 'playList':
    case 'playList_v2':
      message = i18n.t('list_import_tip__playlist');
      break;
    case 'setting':
    case 'setting_v2':
      message = i18n.t('list_import_tip__setting');
      break;
    case 'allData':
    case 'allData_v2':
      message = i18n.t('list_import_tip__alldata');
      break;
    case 'playListPart':
    case 'playListPart_v2':
      message = i18n.t('list_import_tip__playlist_part');
      break;
    default:
      message = i18n.t('list_import_tip__unknown');
      break;
  }
  tipDialog(title: i18n.t('list_import_tip__failed'), message: message, btnText: i18n.t('ok'));
}

/// 基于后台计时器的节流：[delay] 毫秒内最多执行一次，执行时使用最新一次调用的参数；应用在后台时照常触发。
void Function([List<dynamic>? args]) throttleBackgroundTimer(FutureOr<void> Function(List<dynamic>? args) fn, [int delay = 100]) {
  Timer? timer;
  List<dynamic>? latest;
  return ([args]) {
    latest = args;
    if (timer != null) return;
    timer = backgroundTimeout(Duration(milliseconds: delay), () {
      timer = null;
      fn(latest);
    });
  };
}

/// 基于后台计时器的防抖：最后一次调用后静默 [delay] 毫秒才执行；应用在后台时照常触发。
void Function([List<dynamic>? args]) debounceBackgroundTimer(FutureOr<void> Function(List<dynamic>? args) fn, [int delay = 100]) {
  Timer? timer;
  List<dynamic>? latest;
  return ([args]) {
    latest = args;
    timer?.cancel();
    timer = backgroundTimeout(Duration(milliseconds: delay), () {
      timer = null;
      fn(latest);
    });
  };
}

/// 是否使用横屏布局。桌面版按可用宽度判断（窗口常接近方形），手机按宽高比。
/// 桌面版的页面都在侧边栏右侧的内容区里，内容区即使较窄（最小窗口约 690）也按横屏排版。
bool isHorizontalMode(double width, double height) => isDesktopPlatform ? width >= 560 : width / height > 1.2;

/// 列表的分栏信息。
class RowInfo {
  /// 列数；null 表示单列。
  final int? rowNum;
  /// 每列占的宽度比例，0–1。
  final double rowWidth;
  const RowInfo(this.rowNum, this.rowWidth);
}

/// 按窗口尺寸决定歌曲列表分栏：横屏时两列；[type] 为 'medium' 时要求宽高比至少 1.8 才分两列。
RowInfo getRowInfo([String type = 'full']) {
  // 桌面歌曲列表是多列表格，始终单栏（见 lib/desktop/song_table.dart）。
  if (isDesktopPlatform) return RowInfo(null, 1);
  final win = windowSizeTools.getSize();
  var isMultiRow = isHorizontalMode(win.width, win.height);
  if (type == 'medium' && win.width / win.height < 1.8) isMultiRow = false;
  return RowInfo(isMultiRow ? 2 : null, isMultiRow ? 0.5 : 1);
}

String toMD5(String str) => crypto.toMD5(str);

/// 首次使用时提示一次的说明（cheat_tip），读过后不再显示。
Future<void> cheatTip() async {
  final isRead = await getData<bool>(StorageDataPrefix.cheatTip);
  if (isRead == true) return;
  await tipDialog(
    title: i18n.t('cheat_tip_title'),
    message: i18n.t('cheat_tip_message'),
    btnText: i18n.t('understand'),
    bgClose: true,
  );
  saveData(StorageDataPrefix.cheatTip, true);
}

/// 首次使用远程歌词相关功能时提示一次。
Future<void> remoteLyricTip() async {
  final isRead = await getData<bool>(StorageDataPrefix.remoteLyricTip);
  if (isRead == true) return;
  await tipDialog(
    title: i18n.t('remote_lyric_tip_title'),
    message: i18n.t('remote_lyric_tip_message'),
    btnText: i18n.t('understand'),
    bgClose: true,
  );
  saveData(StorageDataPrefix.remoteLyricTip, true);
}
