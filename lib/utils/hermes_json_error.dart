/// Returns the Hermes message ("JSON Parse error: ...") for [source], or null
/// when Hermes would accept it.
String? hermesJsonParseError(String source) {
  try {
    _HermesJsonCheck(source).parse();
    return null;
  } on _JsonError catch (e) {
    return 'JSON Parse error: ${e.message}';
  }
}

class _JsonError implements Exception {
  final String message;
  _JsonError(this.message);
}

enum _Tok { lBrace, rBrace, lSquare, rSquare, comma, colon, string, number, trueTok, falseTok, nullTok, eof }

class _HermesJsonCheck {
  final String s;
  int i = 0;
  _Tok tok = _Tok.eof;
  String firstChar = '';
  _HermesJsonCheck(this.s);

  bool get _has => i < s.length;
  String get _c => s[i];
  Never _err(String m) => throw _JsonError(m);
  Never _errChar(String m, String ch) => _err('$m$ch');
  Never _unexpected() => tok == _Tok.eof ? _err('Unexpected end of input') : _errChar('Unexpected character: ', firstChar);

  void advance() {
    while (_has && (_c == '\t' || _c == '\r' || _c == '\n' || _c == ' ')) {
      i++;
    }
    if (!_has) {
      tok = _Tok.eof;
      return;
    }
    firstChar = _c;
    switch (_c) {
      case '{': tok = _Tok.lBrace; i++; return;
      case '}': tok = _Tok.rBrace; i++; return;
      case '[': tok = _Tok.lSquare; i++; return;
      case ']': tok = _Tok.rSquare; i++; return;
      case ',': tok = _Tok.comma; i++; return;
      case ':': tok = _Tok.colon; i++; return;
      case 't': _word('true', _Tok.trueTok); return;
      case 'f': _word('false', _Tok.falseTok); return;
      case 'n': _word('null', _Tok.nullTok); return;
      case '"': _string(); return;
    }
    final u = _c.codeUnitAt(0);
    if (_c == '-' || (u >= 0x30 && u <= 0x39)) {
      _number();
      return;
    }
    _errChar('Unexpected character: ', _c);
  }

  void _word(String w, _Tok kind) {
    var k = 0;
    while (k < w.length && _has) {
      if (_c != w[k]) _errChar('Unexpected character: ', _c);
      i++;
      k++;
    }
    if (k < w.length) _err('Unexpected end of input');
    tok = kind;
  }

  static final _strtodPrefix = RegExp(r'^[+-]?(?:[0-9]+\.?[0-9]*|\.[0-9]+)(?:[eE][+-]?[0-9]+)?');

  void _number() {
    final start = i;
    while (_has) {
      final ch = _c;
      final u = ch.codeUnitAt(0);
      if (!(ch == '-' || ch == '+' || ch == '.' || (u | 32) == 0x65 || (u >= 0x30 && u <= 0x39))) break;
      i++;
    }
    final str = s.substring(start, i);
    if (str[0] == '0' && str.length > 1 && str.codeUnitAt(1) >= 0x30 && str.codeUnitAt(1) <= 0x39) {
      _errChar('Unexpected character in number: ', str[1]);
    }
    final m = _strtodPrefix.firstMatch(str);
    final end = m == null ? 0 : m.end;
    if (end != str.length) _errChar('Unexpected character in number: ', str[end]);
    tok = _Tok.number;
  }

  void _string() {
    i++;
    while (_has) {
      final ch = _c;
      if (ch == '"') {
        i++;
        tok = _Tok.string;
        return;
      }
      if (ch.codeUnitAt(0) <= 0x1f) _err('U+0000 thru U+001F is not allowed in string');
      if (ch == '\\') {
        i++;
        if (!_has) _err('Unexpected end of input');
        switch (_c) {
          case '"': case '/': case '\\': case 'b': case 'f': case 'n': case 'r': case 't':
            i++;
            break;
          case 'u':
            i++;
            for (var k = 0; k < 4; k++) {
              if (!_has) _err('Unexpected end of input');
              final c = _c.codeUnitAt(0) | 32;
              if (!((c >= 0x30 && c <= 0x39) || (c >= 0x61 && c <= 0x66))) {
                _errChar('Invalid unicode point character: ', _c);
              }
              i++;
            }
            break;
          default:
            _errChar('Invalid escape sequence: ', _c);
        }
      } else {
        i++;
      }
    }
    _err('Unexpected end of input');
  }

  void parse() {
    advance();
    _value();
    if (tok != _Tok.eof) _unexpected();
  }

  void _value() {
    switch (tok) {
      case _Tok.string:
      case _Tok.number:
      case _Tok.trueTok:
      case _Tok.falseTok:
      case _Tok.nullTok:
        break;
      case _Tok.lBrace:
        _object();
        break;
      case _Tok.lSquare:
        _array();
        break;
      default:
        _unexpected();
    }
    advance();
  }

  void _array() {
    advance();
    if (tok == _Tok.rSquare) return;
    for (;;) {
      _value();
      if (tok == _Tok.comma) {
        advance();
        continue;
      } else if (tok == _Tok.rSquare) {
        break;
      } else {
        _unexpected();
      }
    }
  }

  void _object() {
    advance();
    if (tok == _Tok.rBrace) return;
    for (;;) {
      if (tok != _Tok.string) _err('Expect a string key in JSON object');
      advance();
      if (tok != _Tok.colon) _err("Expect ':' after the key in JSON object");
      advance();
      _value();
      if (tok == _Tok.comma) {
        advance();
        continue;
      } else if (tok == _Tok.rBrace) {
        break;
      } else {
        _unexpected();
      }
    }
  }
}
