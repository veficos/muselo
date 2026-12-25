/// 脚本（JavaScript）的轻量语法着色：把源码按行切成带类别的片段，供代码查看页渲染。
///
/// 只区分注释、字符串（含模板字符串）、数字、关键字、字面量与普通文本，足够阅读；不做完整词法分析
/// （例如正则字面量按普通文本处理）。全部是纯函数，可以在后台 isolate 中运行。
library;

/// 片段类别常量；用 int 而不是 enum，便于跨 isolate 传递。
abstract final class JsTok {
  static const plain = 0;
  static const comment = 1;
  static const string = 2;
  static const number = 3;
  static const keyword = 4;
  static const literal = 5;

  /// 超长行被截断时追加的「… +N」提示片段。
  static const truncated = 6;
}

/// 一行中的一段文字及其 [JsTok] 类别。
typedef JsRun = (String text, int kind);

/// 每行最多渲染的字符数。内嵌 base64 图片之类的单行可能有几百 KB，整行排版会卡死界面。
const maxLineChars = 2000;

const _keywords = {
  'async', 'await', 'break', 'case', 'catch', 'class', 'const', 'continue', 'debugger', 'default',
  'delete', 'do', 'else', 'export', 'extends', 'finally', 'for', 'from', 'function', 'get', 'if',
  'import', 'in', 'instanceof', 'let', 'new', 'of', 'return', 'set', 'static', 'super', 'switch',
  'this', 'throw', 'try', 'typeof', 'var', 'void', 'while', 'with', 'yield',
};

const _literals = {'true', 'false', 'null', 'undefined', 'NaN', 'Infinity'};

bool _isIdentStart(int c) =>
    (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) || c == 0x24 || c == 0x5F || c > 0x7F;

bool _isIdentPart(int c) => _isIdentStart(c) || (c >= 0x30 && c <= 0x39);

bool _isDigit(int c) => c >= 0x30 && c <= 0x39;

/// 把脚本切成按行组织的着色片段；\r\n 与 \r 统一视为 \n。
/// 超过 [maxLineChars] 的部分不输出，改为在行尾追加 [JsTok.truncated] 片段说明被隐藏的字符数。
List<List<JsRun>> highlightJs(String source) {
  final src = source.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  final lines = <List<JsRun>>[[]];
  final lineLen = <int>[0];

  // 输出一个片段：遇到换行就开新行；lineLen 记录每行的真实长度（含被截掉的部分），用于最后生成截断提示。
  void emit(String text, int kind) {
    if (text.isEmpty) return;
    final parts = text.split('\n');
    for (var i = 0; i < parts.length; i++) {
      if (i > 0) {
        lines.add([]);
        lineLen.add(0);
      }
      var part = parts[i];
      if (part.isEmpty) continue;
      final used = lineLen.last;
      if (used >= maxLineChars) {
        lineLen[lineLen.length - 1] = used + part.length;
        continue;
      }
      if (used + part.length > maxLineChars) part = part.substring(0, maxLineChars - used);
      lines.last.add((part, kind));
      lineLen[lineLen.length - 1] = used + parts[i].length;
    }
  }

  final n = src.length;
  var i = 0;
  var plainStart = 0;
  void flushPlain(int end) {
    if (end > plainStart) emit(src.substring(plainStart, end), JsTok.plain);
  }

  while (i < n) {
    final c = src.codeUnitAt(i);
    final next = i + 1 < n ? src.codeUnitAt(i + 1) : -1;
    int? end;
    int? kind;
    if (c == 0x2F && next == 0x2F) {
      // 行注释，到行尾为止。
      var j = src.indexOf('\n', i);
      if (j < 0) j = n;
      end = j;
      kind = JsTok.comment;
    } else if (c == 0x2F && next == 0x2A) {
      // 块注释，未闭合时延续到文件末尾。
      final j = src.indexOf('*/', i + 2);
      end = j < 0 ? n : j + 2;
      kind = JsTok.comment;
    } else if (c == 0x22 || c == 0x27 || c == 0x60) {
      // 字符串与模板字符串；模板中的 ${} 不再细分着色。
      var j = i + 1;
      while (j < n) {
        final d = src.codeUnitAt(j);
        if (d == 0x5C) {
          j += 2;
          continue;
        }
        if (d == c) {
          j++;
          break;
        }
        // 普通引号字符串不能跨行，遇到换行即结束（容错未闭合的引号）。
        if (d == 0x0A && c != 0x60) break;
        j++;
      }
      end = j > n ? n : j;
      kind = JsTok.string;
    } else if (_isDigit(c) || (c == 0x2E && next >= 0 && _isDigit(next))) {
      final prev = i > 0 ? src.codeUnitAt(i - 1) : -1;
      // 紧跟在标识符后的数字（如 a1）属于标识符，不单独着色。
      if (prev < 0 || !_isIdentPart(prev)) {
        var j = i + 1;
        while (j < n) {
          final d = src.codeUnitAt(j);
          if (_isIdentPart(d) || d == 0x2E) {
            j++;
          } else {
            break;
          }
        }
        end = j;
        kind = JsTok.number;
      }
    } else if (_isIdentStart(c)) {
      var j = i + 1;
      while (j < n && _isIdentPart(src.codeUnitAt(j))) {
        j++;
      }
      final word = src.substring(i, j);
      final prev = i > 0 ? src.codeUnitAt(i - 1) : -1;
      // 点号后的属性名（如 obj.default）不当作关键字或字面量。
      if (prev != 0x2E && _keywords.contains(word)) {
        end = j;
        kind = JsTok.keyword;
      } else if (prev != 0x2E && _literals.contains(word)) {
        end = j;
        kind = JsTok.literal;
      } else {
        i = j;
        continue;
      }
    }
    if (end == null || kind == null) {
      i++;
      continue;
    }
    flushPlain(i);
    emit(src.substring(i, end), kind);
    i = end;
    plainStart = end;
  }
  flushPlain(n);

  // 为被截断的行追加「还有多少字符」的提示片段。
  for (var l = 0; l < lines.length; l++) {
    final hidden = lineLen[l] - maxLineChars;
    if (hidden > 0) lines[l].add(('… +$hidden', JsTok.truncated));
  }
  return lines;
}
