import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/screens/comment/components/comment_voice.dart';

void main() {
  test('commentVoiceOf reads url and duration in seconds', () {
    final v = commentVoiceOf({
      'voice': {'url': 'https://example.com/a.mp3', 'duration': 22.4},
    });
    expect(v?.url, 'https://example.com/a.mp3');
    expect(v?.duration, 22.4);
  });

  test('commentVoiceOf accepts string or missing duration', () {
    expect(commentVoiceOf({'voice': {'url': 'http://x/a.m4a', 'duration': '3'}})?.duration, 3);
    expect(commentVoiceOf({'voice': {'url': 'http://x/a.m4a', 'duration': null}})?.duration, isNull);
    expect(commentVoiceOf({'voice': {'url': 'http://x/a.m4a', 'duration': 0}})?.duration, isNull);
  });

  test('commentVoiceOf ignores comments without a playable voice', () {
    expect(commentVoiceOf({'text': 'hi'}), isNull);
    expect(commentVoiceOf({'voice': null}), isNull);
    expect(commentVoiceOf({'voice': {'url': ''}}), isNull);
    expect(commentVoiceOf({'voice': {'url': 'file:///etc/passwd'}}), isNull);
    expect(commentVoiceOf({'voice': 'https://example.com/a.mp3'}), isNull);
  });
}
