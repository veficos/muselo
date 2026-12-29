// 极简 XML 读取，只够解析服务器响应（如 WebDAV PROPFIND）：元素树、文本、实体、CDATA。
// 忽略声明、注释、处理指令、DOCTYPE 与属性，元素按本地名（去掉命名空间前缀）匹配。
// 刻意不引入 xml / petitparser 包（约 140 KB）。结构不完整时抛 [FormatException]。

/// XML 元素节点。
class MiniXmlElement {
  final String localName;
  /// 子节点：[MiniXmlElement] 或文本 String（实体已解码）。
  final List<Object> children = [];
  MiniXmlElement(this.localName);

  /// 全部后代文本按顺序拼接。
  String get innerText {
    final b = StringBuffer();
    void walk(MiniXmlElement e) {
      for (final c in e.children) {
        c is String ? b.write(c) : walk(c as MiniXmlElement);
      }
    }

    walk(this);
    return b.toString();
  }

  /// 全部后代元素（先序遍历）。
  Iterable<MiniXmlElement> get descendants sync* {
    for (final c in children) {
      if (c is MiniXmlElement) {
        yield c;
        yield* c.descendants;
      }
    }
  }

  /// 本地名为 [localName] 的全部后代元素。
  Iterable<MiniXmlElement> named(String localName) => descendants.where((e) => e.localName == localName);
}

final _entity = RegExp(r'&(#x[0-9a-fA-F]+|#[0-9]+|amp|lt|gt|quot|apos);');

String _unescape(String s) => !s.contains('&')
    ? s
    : s.replaceAllMapped(_entity, (m) {
        final v = m[1]!;
        if (v.startsWith('#x')) return String.fromCharCode(int.parse(v.substring(2), radix: 16));
        if (v.startsWith('#')) return String.fromCharCode(int.parse(v.substring(1)));
        return const {'amp': '&', 'lt': '<', 'gt': '>', 'quot': '"', 'apos': "'"}[v]!;
      });

/// 解析文档并返回唯一的根元素。
MiniXmlElement parseMiniXml(String text) {
  final root = MiniXmlElement('');
  final stack = [root];
  var i = 0;
  int find(String s, int from) {
    final j = text.indexOf(s, from);
    if (j < 0) throw const FormatException('xml: unterminated markup');
    return j;
  }

  while (i < text.length) {
    final lt = text.indexOf('<', i);
    final end = lt < 0 ? text.length : lt;
    if (end > i) stack.last.children.add(_unescape(text.substring(i, end)));
    if (lt < 0) break;
    if (text.startsWith('<!--', lt)) {
      i = find('-->', lt + 4) + 3;
    } else if (text.startsWith('<![CDATA[', lt)) {
      final j = find(']]>', lt + 9);
      stack.last.children.add(text.substring(lt + 9, j));
      i = j + 3;
    } else if (text.startsWith('<?', lt)) {
      i = find('?>', lt + 2) + 2;
    } else if (text.startsWith('<!', lt)) {
      i = find('>', lt + 2) + 1;
    } else if (text.startsWith('</', lt)) {
      final j = find('>', lt + 2);
      final name = _local(text.substring(lt + 2, j).trim());
      if (stack.length < 2 || stack.last.localName != name) throw const FormatException('xml: mismatched end tag');
      stack.removeLast();
      i = j + 1;
    } else {
      // 开始标签：跳过属性时要识别引号，因为属性值里可能有 '>'。
      var j = lt + 1;
      String? quote;
      while (j < text.length) {
        final c = text[j];
        if (quote != null) {
          if (c == quote) quote = null;
        } else if (c == '"' || c == "'") {
          quote = c;
        } else if (c == '>') {
          break;
        }
        j++;
      }
      if (j >= text.length) throw const FormatException('xml: unterminated tag');
      final selfClosing = text[j - 1] == '/';
      final body = text.substring(lt + 1, selfClosing ? j - 1 : j);
      final nameEnd = body.indexOf(RegExp(r'\s'));
      final name = _local(nameEnd < 0 ? body : body.substring(0, nameEnd));
      if (name.isEmpty) throw const FormatException('xml: bad tag');
      final el = MiniXmlElement(name);
      stack.last.children.add(el);
      if (!selfClosing) stack.add(el);
      i = j + 1;
    }
  }
  if (stack.length != 1) throw const FormatException('xml: unclosed element');
  final top = root.children.whereType<MiniXmlElement>();
  if (top.length != 1) throw const FormatException('xml: no root element');
  return top.first;
}

String _local(String qname) => qname.substring(qname.indexOf(':') + 1);
