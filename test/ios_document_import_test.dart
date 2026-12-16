import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/core/ios_document_import.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.muselo.app/documentImport');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Future<void> sendProgress(int done, int total) => messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall('importProgress', [done, total])),
        (_) {},
      );

  test('picks songs, forwards copy progress and parses the summary', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      await sendProgress(1, 2);
      await sendProgress(2, 2);
      return {
        'files': ['/docs/Imported Music/a.mp3', '/docs/Imported Music/b.flac'],
        'copied': 1,
        'existing': 1,
        'failed': 1,
        'cancelled': false,
        'folderName': null,
      };
    });
    final progress = <(int, int)>[];
    final r = await pickIosAudio(folder: false, onProgress: (d, t) => progress.add((d, t)));
    expect(calls.single.method, 'pickAudio');
    final args = calls.single.arguments as List;
    expect(args[0], 'files');
    expect(args[1], endsWith('/$iosImportDirName'));
    expect(progress, [(1, 2), (2, 2)]);
    expect((r!.files.length, r.copied, r.existing, r.failed, r.cancelled, r.folderName), (2, 1, 1, 1, false, null));
  });

  test('closing the picker returns null', () async {
    messenger.setMockMethodCallHandler(channel, (call) async => null);
    expect(await pickIosAudio(folder: true), isNull);
  });

  test('folder imports report the folder name and cancellation', () {
    final r = IosAudioImportResult.fromMap({
      'files': ['/docs/Imported Music/Album/1.mp3'],
      'copied': 1,
      'cancelled': true,
      'folderName': 'Album',
    });
    expect((r.files.single, r.cancelled, r.folderName, r.failed), ('/docs/Imported Music/Album/1.mp3', true, 'Album', 0));
  });
}
