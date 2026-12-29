// ignore_for_file: non_constant_identifier_names
import '../../config/global_data.dart';
import '../../utils/log.dart' as l;

/// 同步模块的日志：r_ 开头的方法总是记录，info/error 仅在开启同步日志时记录。
class SyncLog {
  void r_warn([
    Object? a = l.omittedLogArgument,
    Object? b = l.omittedLogArgument,
    Object? c = l.omittedLogArgument,
    Object? d = l.omittedLogArgument,
  ]) => l.log.warn(a, b, c, d);
  void r_error([
    Object? a = l.omittedLogArgument,
    Object? b = l.omittedLogArgument,
    Object? c = l.omittedLogArgument,
    Object? d = l.omittedLogArgument,
  ]) => l.log.error(a, b, c, d);
  void info([
    Object? a = l.omittedLogArgument,
    Object? b = l.omittedLogArgument,
    Object? c = l.omittedLogArgument,
    Object? d = l.omittedLogArgument,
  ]) {
    if (muselo.isEnableSyncLog) l.log.info(a, b, c, d);
  }

  void error([
    Object? a = l.omittedLogArgument,
    Object? b = l.omittedLogArgument,
    Object? c = l.omittedLogArgument,
    Object? d = l.omittedLogArgument,
  ]) {
    if (muselo.isEnableSyncLog) l.log.error(a, b, c, d);
  }
}

final log = SyncLog();
