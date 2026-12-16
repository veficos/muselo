import 'package:flutter/foundation.dart';

import '../lang/i18n.dart';
import 'log.dart';
import 'native_modules/exception_handler.dart';
import 'tools.dart';

const _excludedErrors = ["Failed to construct 'Response'"];

/// 致命错误可能发生在语言包加载之前，此时退回简体中文原文
String _t(String key, String fallback) {
  final text = i18n.t(key);
  return text.isEmpty ? fallback : text;
}

/// 弹窗里附上调用栈前几帧（跳过 dart: 内部帧），截图即可定位出错位置。
String _stackHead(StackTrace? stack) {
  if (stack == null) return '';
  final frames = stack.toString().split('\n')
      .where((l) => l.trim().isNotEmpty && !l.contains('(dart:'))
      .take(8)
      .map((l) => l.trim().replaceFirst(RegExp(r'^#\d+\s+'), ''))
      .toList();
  return frames.isEmpty ? '' : '\n  ${frames.join('\n  ')}\n';
}

void _errorHandler(Object e, StackTrace? stack, bool isFatal) {
  if (isFatal) {
    final msg = e.toString();
    if (_excludedErrors.any(msg.contains)) {
      toast(_t('error_fatal_toast', '应用发生错误。如可稳定复现，请截图并到 GitHub 提交反馈，说明操作步骤，并附上「设置 › 错误日志」中的内容。'));
    } else {
      tipDialog(
        title: _t('error_fatal_title', '应用发生错误'),
        message: '\n  ${_t('error_fatal_message', '应用运行时发生错误，以下是错误信息。请截图并到 GitHub 提交反馈，说明出错前的操作，并附上「设置 › 错误日志」中的内容。应用当前可能无法正常运行，如出现异常，请强制结束应用后重新启动。')}\n\n  Error:\n  Fatal: $msg\n${_stackHead(stack)}  ',
        btnText: _t('close', '关闭'),
        bgClose: false,
        resolveOnDismiss: false,
      );
    }
  }
  log.error('$e\n${stack ?? ''}');
}

/// 在 main() 中调用：接管原生致命错误、FlutterError 与未捕获异常（Debug 构建不接管）。
void initErrorHandle() {
  if (kDebugMode) return;
  installNativeExceptionHandler((error) {
    log.error(error);
    // ignore: avoid_print
    print('+++++ $error +++++');
  });
  FlutterError.onError = (details) {
    _errorHandler(details.exception, details.stack, false);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    _errorHandler(error, stack, true);
    return true;
  };
}
