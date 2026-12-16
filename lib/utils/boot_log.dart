import 'dart:convert';

final List<String> _logs = [];

void bootLog(Object? msg1, [Object? msg2, Object? msg3]) {
  _logs.add([msg1, msg2, msg3].where((m) => m != null).map((m) => m is String ? m : jsonEncode(m)).join(' '));
}

String getBootLog() => _logs.join('\n');
