import 'bytes.dart';

/// A JSON number as it was written, so that no digit of a 256-bit value is lost.
final class JsonNumber {
  const JsonNumber(this.text);

  /// The number exactly as written, such as `42`, `-7` or `1e18`.
  final String text;

  @override
  bool operator ==(Object other) => other is JsonNumber && other.text == text;

  @override
  int get hashCode => text.hashCode;

  @override
  String toString() => text;
}

/// Reads [text] as JSON (RFC 8259), refusing what two wallets could read in two ways: a key given
/// twice in one object (JavaScript keeps the last, other readers the first), and a lone UTF-16
/// surrogate (UTF-8 has no form for it, so each reader replaces it in its own way). Numbers are
/// kept as written, as [JsonNumber]. Objects deeper than [maxDepth] are refused, so a hostile
/// request cannot exhaust the stack, and so are objects with more than [maxKeys] keys: Dart's
/// string hash takes no random seed, so keys chosen to share one hash make each lookup compare
/// every earlier key, and a megabyte of such keys takes many seconds to read. Throws
/// [FormatException].
Object? parseStrictJson(String text, {int maxDepth = 64, int maxKeys = 256}) =>
    _Reader(text, maxDepth, maxKeys).document();

/// [value], an object tree from `jsonDecode` or built by hand, in the form [parseStrictJson]
/// returns: numbers as [JsonNumber], maps with string keys. A number that is not a whole number
/// below 2^53 keeps a form that no field accepts, as JavaScript would already have rounded it.
/// Throws [FormatException] for anything JSON cannot hold, for nesting deeper than [maxDepth], for
/// more than [maxValues] values, for more than [maxCharacters] characters of keys and strings, for
/// a map with more than [maxKeys] keys, as [parseStrictJson] refuses, and for a key given twice,
/// which a map built with `Map.identity` can hold.
/// The tree is copied once for every place a list or map appears in it, so a list shared at each of
/// a few dozen levels (as `dartify` keeps a page's shared objects) would otherwise take minutes;
/// 2^20 values is more than the longest JSON text read can hold. A string is counted at every place
/// it appears too, as JSON text would repeat it: one long type name shared by thousands of fields
/// would otherwise cost seconds to check.
Object? fromDecoded(
  Object? value, {
  int maxDepth = 64,
  int maxValues = 1 << 20,
  int maxCharacters = 1 << 20,
  int maxKeys = 256,
}) => _Copier(maxDepth, maxValues, maxCharacters, maxKeys).copy(value, 0);

final class _Copier {
  _Copier(this.maxDepth, this.maxValues, this.maxCharacters, this.maxKeys);

  final int maxDepth;
  final int maxValues;
  final int maxCharacters;
  final int maxKeys;
  int _values = 0;
  int _characters = 0;

  void _count(String text) {
    _characters += text.length;
    if (_characters > maxCharacters) {
      throw FormatException('more than $maxCharacters characters');
    }
  }

  Object? copy(Object? value, int depth) {
    if (depth > maxDepth) {
      throw const FormatException('nested too deeply');
    }
    if (++_values > maxValues) {
      throw FormatException('more than $maxValues values');
    }
    switch (value) {
      case String():
        _count(value);
        return value;
      case null || bool():
        return value;
      case int():
        return JsonNumber('$value');
      case double():
        final whole = value.isFinite && value == value.truncateToDouble();
        return JsonNumber(
          whole && value.abs() < _twoTo53 ? '${value.toInt()}' : '$value',
        );
      case JsonNumber():
        return value;
      case List<Object?>():
        return [for (final item in value) copy(item, depth + 1)];
      case Map<Object?, Object?>():
        if (value.length > maxKeys) {
          throw FormatException('more than $maxKeys keys in one map');
        }
        final map = <String, Object?>{};
        for (final MapEntry(:key, value: item) in value.entries) {
          if (key is! String) {
            throw const FormatException('a key that is not a string');
          }
          _count(key);
          // A map built with Map.identity, or another equality, can hold one text as two keys.
          if (map.containsKey(key)) {
            throw FormatException('the key "$key" is given twice');
          }
          map[key] = copy(item, depth + 1);
        }
        return map;
      default:
        throw FormatException('a ${value.runtimeType}, which JSON cannot hold');
    }
  }
}

const double _twoTo53 = 9007199254740992;

final class _Reader {
  _Reader(this.text, this.maxDepth, this.maxKeys);

  final String text;
  final int maxDepth;
  final int maxKeys;
  int index = 0;
  int depth = 0;

  Object? document() {
    _space();
    final value = _value();
    _space();
    if (index != text.length) _fail('text after the end of the value');
    return value;
  }

  Never _fail(String problem) => throw FormatException(problem, text, index);

  void _space() {
    while (index < text.length) {
      final unit = text.codeUnitAt(index);
      if (unit != 0x20 && unit != 0x09 && unit != 0x0a && unit != 0x0d) {
        return;
      }
      index++;
    }
  }

  Object? _value() {
    if (index >= text.length) _fail('a value is missing');
    final unit = text.codeUnitAt(index);
    switch (unit) {
      case 0x7b: // {
        return _object();
      case 0x5b: // [
        return _array();
      case 0x22: // "
        return _string();
      case 0x74: // t
        _literal('true');
        return true;
      case 0x66: // f
        _literal('false');
        return false;
      case 0x6e: // n
        _literal('null');
        return null;
      default:
        if (unit == 0x2d || (unit >= 0x30 && unit <= 0x39)) return _number();
        _fail('an unexpected character');
    }
  }

  void _literal(String word) {
    if (!text.startsWith(word, index)) _fail('an unexpected word');
    index += word.length;
  }

  void _enter() {
    if (++depth > maxDepth) _fail('nested too deeply');
  }

  Map<String, Object?> _object() {
    _enter();
    index++; // {
    final map = <String, Object?>{};
    _space();
    if (_take(0x7d)) {
      depth--;
      return map;
    }
    while (true) {
      _space();
      if (index >= text.length || text.codeUnitAt(index) != 0x22) {
        _fail('a key must be a string');
      }
      if (map.length == maxKeys) _fail('more than $maxKeys keys in one object');
      final key = _string();
      if (map.containsKey(key)) _fail('the key "$key" is given twice');
      _space();
      if (!_take(0x3a)) _fail('a colon is missing');
      _space();
      map[key] = _value();
      _space();
      if (_take(0x7d)) break;
      if (!_take(0x2c)) _fail('a comma or a closing brace is missing');
    }
    depth--;
    return map;
  }

  List<Object?> _array() {
    _enter();
    index++; // [
    final list = <Object?>[];
    _space();
    if (_take(0x5d)) {
      depth--;
      return list;
    }
    while (true) {
      _space();
      list.add(_value());
      _space();
      if (_take(0x5d)) break;
      if (!_take(0x2c)) _fail('a comma or a closing bracket is missing');
    }
    depth--;
    return list;
  }

  bool _take(int unit) {
    if (index < text.length && text.codeUnitAt(index) == unit) {
      index++;
      return true;
    }
    return false;
  }

  String _string() {
    index++; // "
    final buffer = StringBuffer();
    while (true) {
      if (index >= text.length) _fail('a string is not closed');
      final unit = text.codeUnitAt(index);
      if (unit == 0x22) {
        index++;
        break;
      }
      if (unit < 0x20) _fail('a control character inside a string');
      if (unit == 0x5c) {
        buffer.writeCharCode(_escape());
        continue;
      }
      buffer.writeCharCode(unit);
      index++;
    }
    final value = buffer.toString();
    if (!_wellFormed(value)) _fail('a lone surrogate inside a string');
    return value;
  }

  int _escape() {
    index++; // backslash
    if (index >= text.length) _fail('an escape is cut off');
    final unit = text.codeUnitAt(index++);
    switch (unit) {
      case 0x22 || 0x5c || 0x2f:
        return unit;
      case 0x62:
        return 0x08;
      case 0x66:
        return 0x0c;
      case 0x6e:
        return 0x0a;
      case 0x72:
        return 0x0d;
      case 0x74:
        return 0x09;
      case 0x75: // u
        if (index + 4 > text.length) _fail('an escape is cut off');
        // Digit by digit: int.tryParse would also take a sign or spaces, as in \u+fff or \u 123.
        var value = 0;
        for (var at = index; at < index + 4; at++) {
          final digit = hexDigitValue(text.codeUnitAt(at));
          if (digit < 0) _fail('an escape with a digit that is not hex');
          value = value << 4 | digit;
        }
        index += 4;
        return value;
      default:
        _fail('an unknown escape');
    }
  }

  JsonNumber _number() {
    final match = _numberPattern.matchAsPrefix(text, index);
    if (match == null) _fail('a number is not written as JSON writes one');
    index = match.end;
    return JsonNumber(match[0]!);
  }
}

final RegExp _numberPattern = RegExp(
  r'-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?',
);

/// Whether every surrogate in [value] is half of a pair.
bool _wellFormed(String value) {
  for (var index = 0; index < value.length; index++) {
    final unit = value.codeUnitAt(index);
    if (unit >= 0xd800 && unit <= 0xdbff) {
      if (index + 1 >= value.length) return false;
      final next = value.codeUnitAt(index + 1);
      if (next < 0xdc00 || next > 0xdfff) return false;
      index++;
    } else if (unit >= 0xdc00 && unit <= 0xdfff) {
      return false;
    }
  }
  return true;
}

/// Whether every surrogate in [value] is half of a pair; a string built in Dart can hold a lone one.
bool isWellFormedText(String value) => _wellFormed(value);
