import 'dart:async';
import '../event/microtasks.dart';
import 'package:flutter/scheduler.dart';

int _depth = 0;
bool _flushing = false;
bool _afterRenderScheduled = false;
bool _retryScheduled = false;
final _pending = <VoidCallback>{};

void requestSonglistWidgetCommit(VoidCallback commit) {
  _pending.add(commit);
  _flushSonglistWidgetCommits();
}

void cancelSonglistWidgetCommit(VoidCallback commit) => _pending.remove(commit);

void _flushSonglistWidgetCommits() {
  if (_depth != 0 || _flushing || _pending.isEmpty) return;
  if (SchedulerBinding.instance.schedulerPhase ==
      SchedulerPhase.persistentCallbacks) {
    if (!_afterRenderScheduled) {
      _afterRenderScheduled = true;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        _afterRenderScheduled = false;
        _flushSonglistWidgetCommits();
      });
    }
    return;
  }
  _flushing = true;
  try {
    while (_pending.isNotEmpty) {
      final commit = _pending.first;
      _pending.remove(commit);
      commit();
    }
  } catch (_) {
    if (!_retryScheduled) {
      _retryScheduled = true;
      scheduleMicrotask(() {
        _retryScheduled = false;
        try {
          _flushSonglistWidgetCommits();
        } catch (error, stack) {
          reportEventError(error, stack);
        }
      });
    }
    rethrow;
  } finally {
    _flushing = false;
  }
}

T runSonglistNativeEventBatch<T>(T Function() action) {
  _depth++;
  try {
    return action();
  } finally {
    _depth--;
    _flushSonglistWidgetCommits();
  }
}
