/// Path of a `file://` string as android.net.Uri.parse(url).getPath() reads it
/// (the original image loader): the path ends at the first '?' or '#', and
/// percent escapes are decoded. Unlike Uri.toFilePath, a fragment never throws;
/// e.g. a cover extracted for "a&#b.mp3" resolves to the missing file "a&".
String androidFileUriPath(String url) {
  var path = url.substring('file://'.length);
  final end = path.indexOf(RegExp(r'[?#]'));
  if (end >= 0) path = path.substring(0, end);
  try {
    return Uri.decodeFull(path);
  } catch (_) {
    return path;
  }
}
