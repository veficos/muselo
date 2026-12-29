import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/utils/zip_reader.dart';

// 用 Python zipfile 制作的样例（base64）：一个目录、一个 deflate 条目、一个 stored 条目，末尾带 zip 注释。
const _zip =
    'UEsDBBQAAAAAAKc8mV0AAAAAAAAAAAAAAAAJAAAAcmVwby1hYmMvUEsDBBQAAAAIAAAAIQDZETAJHQAAAKQBAAAUAAAAcmVwby1hYmMvYS9sYXRlc3QuanNLzs8rzs9J1cvJT9dQerJ3wdOle5U0k0cFB5MgAFBLAwQUAAAAAAAAACEAC/lDVgYAAAAGAAAADgAAAHJlcG8tYWJjL2IudHh0c3RvcmVkUEsBAhQDFAAAAAAApzyZXQAAAAAAAAAAAAAAAAkAAAAAAAAAAAAQAP1BAAAAAHJlcG8tYWJjL1BLAQIUAxQAAAAIAAAAIQDZETAJHQAAAKQBAAAUAAAAAAAAAAAAAACAAScAAAByZXBvLWFiYy9hL2xhdGVzdC5qc1BLAQIUAxQAAAAAAAAAIQAL+UNWBgAAAAYAAAAOAAAAAAAAAAAAAACAAXYAAAByZXBvLWFiYy9iLnR4dFBLBQYAAAAAAwADALUAAACoAAAAAQBj';

void main() {
  test('reads stored and deflated entries', () {
    final entries = readZipEntries(base64Decode(_zip));
    expect(entries.map((e) => e.name), ['repo-abc/', 'repo-abc/a/latest.js', 'repo-abc/b.txt']);
    expect(entries[0].isFile, isFalse);
    expect(utf8.decode(entries[1].read()!), 'console.log("你好")' * 20);
    expect(utf8.decode(entries[2].read()!), 'stored');
  });

  test('rejects non-zip data', () {
    expect(() => readZipEntries(utf8.encode('not a zip at all, definitely not')), throwsFormatException);
  });
}
