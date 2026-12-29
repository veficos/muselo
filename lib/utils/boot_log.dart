import 'dart:convert';

final List<String> _logs = [];

// 启动阶段的内存日志，供启动失败时展示或上报。

/// 追加一条启动日志；非字符串参数以 JSON 记录，null 参数忽略。
void bootLog(Object? msg1, [Object? msg2, Object? msg3]) {
  _logs.add([msg1, msg2, msg3].where((m) => m != null).map((m) => m is String ? m : jsonEncode(m)).join(' '));
}

/// 全部启动日志，按行拼接。
String getBootLog() => _logs.join('\n');
