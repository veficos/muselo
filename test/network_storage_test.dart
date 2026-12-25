import 'package:flutter_test/flutter_test.dart';
import 'package:muselo/core/cloud/models.dart';
import 'package:muselo/core/cloud/network/ftp.dart';
import 'package:muselo/core/cloud/network/share_client.dart';
import 'package:muselo/core/cloud/providers/alist.dart';
import 'package:muselo/core/cloud/providers/network_share.dart';
import 'package:muselo/core/cloud/providers/webdav.dart';
import 'package:muselo/core/cloud/relay.dart';

// 网络存储的纯解析逻辑测试：服务器地址、共享路径、FTP 列表、WebDAV、AList 地址与中转 Range。

void main() {
  group('parseServerAddress', () {
    test('host only uses default port', () {
      expect(parseServerAddress('192.168.1.10', 445), ('192.168.1.10', 445, ''));
    });
    test('scheme, port and path', () {
      expect(parseServerAddress('smb://nas.local:1445/Music/华语/', 445), ('nas.local', 1445, 'Music/华语'));
    });
    test('windows style', () {
      expect(parseServerAddress(r'\\nas\share', 445), ('nas', 445, 'share'));
    });
    test('ipv6', () {
      expect(parseServerAddress('[fe80::1]:2049/export', 2049), ('fe80::1', 2049, 'export'));
      expect(parseServerAddress('fe80::1', 21), ('fe80::1', 21, ''));
    });
    test('rejects bad input', () {
      for (final s in ['', 'user@host', 'host:0', 'host:70000', 'host:abc', 'a b', 'host/../x']) {
        expect(() => parseServerAddress(s, 21), throwsA(isA<CloudException>()), reason: s);
      }
    });
  });

  test('normalizeSharePath', () {
    expect(normalizeSharePath(r'/a\b//c/'), 'a/b/c');
    expect(() => normalizeSharePath('a/./b'), throwsA(isA<CloudException>()));
    expect(joinSharePath('', 'x'), 'x');
    expect(joinSharePath('a', 'x'), 'a/x');
  });

  group('ftp listing', () {
    test('MLSD', () {
      final f = parseMlsdLine('type=file;size=1234;modify=20240101000000; 歌 曲.mp3')!;
      expect((f.name, f.isDir, f.size), ('歌 曲.mp3', false, 1234));
      expect(parseMlsdLine('type=dir;modify=20240101000000; Albums')!.isDir, true);
      expect(parseMlsdLine('type=cdir; .'), isNull);
      expect(parseMlsdLine('type=pdir; ..'), isNull);
    });
    test('unix LIST', () {
      final f = parseListLine('-rw-r--r--    1 ftp      ftp       5242880 Mar 03 12:01 my song.flac')!;
      expect((f.name, f.isDir, f.size), ('my song.flac', false, 5242880));
      final d = parseListLine('drwxr-xr-x    2 ftp      ftp          4096 Jan 15  2023 Music')!;
      expect((d.name, d.isDir), ('Music', true));
      final l = parseListLine('lrwxrwxrwx    1 ftp      ftp            10 Jan 15  2023 link -> target.mp3')!;
      expect(l.name, 'link');
    });
    test('dos LIST', () {
      final f = parseListLine('03-03-24  12:01PM              1048576 a.mp3')!;
      expect((f.name, f.isDir, f.size), ('a.mp3', false, 1048576));
      final d = parseListLine('03-03-24  12:01PM       <DIR>          Music')!;
      expect((d.name, d.isDir), ('Music', true));
    });
  });

  group('webdav', () {
    test('base url', () {
      expect(parseWebdavBase('dav.example.com/remote.php/dav').toString(), 'http://dav.example.com/remote.php/dav/');
      expect(() => parseWebdavBase('ftp://x'), throwsA(isA<CloudException>()));
      expect(() => parseWebdavBase('http://u:p@x'), throwsA(isA<CloudException>()));
    });
    test('url encodes segments', () {
      final base = parseWebdavBase('https://h/dav/');
      expect(webdavUrl(base, 'a b/歌.mp3').toString(), 'https://h/dav/a%20b/%E6%AD%8C.mp3');
      expect(webdavUrl(base, 'dir', dir: true).toString(), 'https://h/dav/dir/');
    });
    test('PROPFIND multistatus', () {
      final base = parseWebdavBase('https://h/dav/');
      const xml = '''<?xml version="1.0"?>
<d:multistatus xmlns:d="DAV:">
  <d:response><d:href>/dav/Music/</d:href><d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>
  <d:response><d:href>/dav/Music/%E6%AD%8C%20%E6%9B%B2.mp3</d:href><d:propstat><d:prop><d:resourcetype/><d:getcontentlength>4096</d:getcontentlength></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>
  <d:response><d:href>https://h/dav/Music/Sub/</d:href><d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>
  <d:response><d:href>/dav/Music/Sub/deep.mp3</d:href><d:propstat><d:prop><d:resourcetype/></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>
</d:multistatus>''';
      final files = parsePropfind(xml, base, 'Music');
      expect(files.map((f) => (f.id, f.name, f.isDir, f.size)).toList(), [
        ('Music/歌 曲.mp3', '歌 曲.mp3', false, 4096),
        ('Music/Sub', 'Sub', true, 0),
      ]);
    });
  });

  test('alist base', () {
    expect(parseAlistBase('192.168.1.10:5244/').toString(), 'http://192.168.1.10:5244');
  });

  test('relay range', () {
    expect(CloudRelay.parseRange(null, 100), (0, 100));
    expect(CloudRelay.parseRange('bytes=0-', 100), (0, 100));
    expect(CloudRelay.parseRange('bytes=10-19', 100), (10, 20));
    expect(CloudRelay.parseRange('bytes=90-200', 100), (90, 100));
    expect(CloudRelay.parseRange('bytes=-30', 100), (70, 100));
    expect(CloudRelay.parseRange('bytes=-300', 100), (0, 100));
    expect(CloudRelay.parseRange('bytes=100-', 100), isNull);
    expect(CloudRelay.parseRange('bytes=-0', 100), isNull);
    expect(CloudRelay.parseRange('bytes=20-10', 100), (0, 100));
    expect(CloudRelay.parseRange('bytes=0-1,5-6', 100), (0, 100));
  });

}
