import 'dart:convert';
import 'dart:typed_data';

import 'bytes.dart';
import 'strict_json.dart';

/// Why typed data was refused: what makes it unreadable, or readable in more than one way.
final class TypedDataException implements Exception {
  const TypedDataException(this.problem);

  /// In English, for logs.
  final String problem;

  @override
  String toString() => 'TypedDataException: $problem';
}

/// One field of an EIP-712 struct type.
final class TypedField {
  const TypedField(this.name, this.type);

  final String name;

  /// As written, such as `uint256`, `PermitDetails[]` or `bytes4[2]`.
  final String type;
}

/// EIP-712 typed data (`eth_signTypedData_v4`), read strictly, with the digest a signature is
/// made over.
final class TypedData {
  TypedData._(this.types, this.primaryType, this.domain, this.message) {
    _validate();
    final separator = hashStruct('EIP712Domain', domain);
    digest = _hash([
      0x19,
      0x01,
      ...separator,
      if (primaryType != 'EIP712Domain') ...hashStruct(primaryType, message),
    ]);
  }

  /// Reads [input]: the JSON text of the request, or the request already decoded into maps and
  /// lists. Throws [TypedDataException].
  factory TypedData.read(Object input) {
    final Object? tree;
    try {
      if (input is String) {
        if (input.length > maxTextLength) {
          throw const TypedDataException('longer than 1,048,576 characters');
        }
        tree = parseStrictJson(input, maxKeys: maxKeys);
      } else {
        tree = fromDecoded(input, maxKeys: maxKeys);
      }
    } on FormatException catch (error) {
      throw TypedDataException('not strict JSON: ${error.message}');
    }
    if (tree is! Map<String, Object?>) {
      throw const TypedDataException('not a JSON object');
    }
    final types = tree['types'];
    final primaryType = tree['primaryType'];
    final domain = tree['domain'];
    final message = tree['message'] ?? <String, Object?>{};
    if (types is! Map<String, Object?>) {
      throw const TypedDataException('types is not an object');
    }
    if (primaryType is! String) {
      throw const TypedDataException('primaryType is not a string');
    }
    if (domain is! Map<String, Object?>) {
      throw const TypedDataException('domain is not an object');
    }
    if (message is! Map<String, Object?>) {
      throw const TypedDataException('message is not an object');
    }
    if (!types.containsKey('EIP712Domain')) {
      // viem, ethers and others derive a missing domain type in different ways, so two wallets
      // would sign two different digests.
      throw const TypedDataException('types has no EIP712Domain');
    }
    final structs = <String, List<TypedField>>{};
    for (final MapEntry(key: name, value: fields) in types.entries) {
      structs[name] = _fieldsOf(name, fields);
    }
    return TypedData._(Map.unmodifiable(structs), primaryType, domain, message);
  }

  /// The longest JSON text read, 1,048,576 characters (UTF-16 code units, as `String.length`
  /// counts them); real requests are a few thousand.
  static const int maxTextLength = 1 << 20;

  /// The most text [encodeType] produces over all the types one request hashes, 262,144
  /// characters; real requests produce a few thousand. Above it the request is refused, because the work grows
  /// with the number of types times the size of what each refers to.
  static const int maxTypeText = 1 << 18;

  /// The most work one request may take, 65,536 units: one for every value encoded (struct, array
  /// or atomic value, domain included) and two for every 136-byte block hashed, at most about 20
  /// microseconds of a laptop's time each. A Seaport bulk listing of 512 orders takes about 29,000.
  /// Above it the request is refused, so a call ends within about 1.5 seconds on a laptop. JSON
  /// text is also capped at [maxTextLength]; a request already decoded is first copied, up to
  /// 2^20 values and 2^20 characters of keys and strings, then capped by this.
  static const int maxWork = 1 << 16;

  /// The most keys in one JSON object, and fields in one struct type, 256; real requests have a
  /// few dozen at most. Dart's string hash takes no random seed, so a request can hold keys or
  /// field names chosen to share one hash, and each lookup then compares every earlier one: a
  /// megabyte of them takes many seconds to read. Below this cap it stays within [maxWork]'s time.
  static const int maxKeys = 256;

  /// Every struct type, `EIP712Domain` included.
  final Map<String, List<TypedField>> types;
  final String primaryType;
  final Map<String, Object?> domain;
  final Map<String, Object?> message;

  /// `keccak256(0x19 0x01 || domainSeparator || hashStruct(message))`: the 32 bytes the
  /// signature is made over.
  late final Uint8List digest;

  final Map<String, Uint8List> _typeHashes = {};
  final Map<String, String> _encodedTypes = {};

  /// The item type and size of each array type, by identity: taking them apart copies the type's
  /// text, which can be a long struct name, and nested arrays would copy it for every inner array.
  final Map<String, (String, String)> _arrayParts = Map.identity();
  int _typeText = 0;
  int _work = 0;

  /// `Name(type name,...)` followed by every struct it refers to, sorted by name.
  String encodeType(String name) =>
      _encodedTypes[name] ??= _encodeTypeWithinBudget(name);

  String _encodeTypeWithinBudget(String name) {
    // A loop, not recursion: a chain of thousands of types must not overflow the stack.
    final found = <String>{name};
    final pending = [name];
    while (pending.isNotEmpty) {
      for (final field in types[pending.removeLast()]!) {
        final base = _baseOf(field.type);
        if (types.containsKey(base) && found.add(base)) pending.add(base);
      }
    }
    found.remove(name);
    final names = [name, ...found.toList()..sort()];
    // Measured before anything is built: fields that share one long type name would otherwise
    // make text of billions of characters before the limit could refuse it.
    for (final each in names) {
      _typeText += _definitionLength(each);
      if (_typeText > maxTypeText) {
        throw const TypedDataException('the types are too large to hash');
      }
    }
    return names.map(definitionOf).join();
  }

  /// The length of [definitionOf] for [name], without building it.
  int _definitionLength(String name) {
    final fields = types[name]!;
    var length = name.length + 2 + (fields.isEmpty ? 0 : fields.length - 1);
    for (final field in fields) {
      length += field.type.length + 1 + field.name.length;
    }
    return length;
  }

  /// `Name(type name,...)` for one struct, without the structs it refers to.
  String definitionOf(String name) =>
      '$name(${types[name]!.map((field) => '${field.type} ${field.name}').join(',')})';

  /// `keccak256(typeHash || encodeData(value))`.
  Uint8List hashStruct(String type, Map<String, Object?> value) {
    final fields = types[type]!;
    final typeHash = _typeHashes[type] ??= _hash(utf8.encode(encodeType(type)));
    final encoded = BytesBuilder(copy: false)..add(typeHash);
    for (final field in fields) {
      if (!value.containsKey(field.name)) {
        throw TypedDataException('$type.${field.name} is missing');
      }
      encoded.add(
        _encode(field.type, value[field.name], _Path(type, field.name)),
      );
    }
    return _hash(encoded.takeBytes());
  }

  Uint8List _encode(String type, Object? value, _Path path) {
    _charge(1);
    if (type.endsWith(']')) {
      final (inner, size) = _arrayParts[type] ??= (
        type.substring(0, type.lastIndexOf('[')),
        type.substring(type.lastIndexOf('[') + 1, type.length - 1),
      );
      if (value is! List<Object?>) {
        throw TypedDataException('$path is not a list');
      }
      if (size.isNotEmpty && value.length != int.parse(size)) {
        throw TypedDataException('$path does not hold $size items');
      }
      final items = BytesBuilder(copy: false);
      for (var index = 0; index < value.length; index++) {
        items.add(_encode(inner, value[index], path.item(index)));
      }
      return _hash(items.takeBytes());
    }
    if (types.containsKey(type)) {
      if (value is! Map<String, Object?>) {
        throw TypedDataException('$path is not an object');
      }
      return hashStruct(type, value);
    }
    switch (type) {
      case 'string':
        if (value is! String || !isWellFormedText(value)) {
          throw TypedDataException('$path is not a string');
        }
        return _hash(utf8.encode(value));
      case 'bytes':
        final bytes = value is String ? hexBytes(value) : null;
        if (bytes == null) throw TypedDataException('$path is not hex bytes');
        return _hash(bytes);
      case 'bool':
        if (value is! bool) {
          throw TypedDataException('$path is not true or false');
        }
        return word(value ? BigInt.one : BigInt.zero);
      case 'address':
        if (value is! String || !isAddressText(value)) {
          throw TypedDataException('$path is not an address');
        }
        return word(unsignedOf(hexBytes(value)!));
    }
    if (type.startsWith('bytes')) {
      final size = int.parse(type.substring(5));
      final bytes = value is String ? hexBytes(value) : null;
      if (bytes == null || bytes.length != size) {
        throw TypedDataException('$path is not $size hex bytes');
      }
      return Uint8List(32)..setRange(0, size, bytes);
    }
    final signed = type.startsWith('int');
    final bits = _integerBits(type)!;
    final number = integerOf(value, path, signed: signed);
    final limit = BigInt.one << (signed ? bits - 1 : bits);
    if (number >= limit || number < (signed ? -limit : BigInt.zero)) {
      throw TypedDataException('$path does not fit in $type');
    }
    return word(number);
  }

  void _charge(int units) {
    _work += units;
    if (_work > maxWork) {
      throw const TypedDataException('the request is too large to hash');
    }
  }

  /// Keccak-256 of [bytes], charged to [maxWork] before it runs.
  Uint8List _hash(List<int> bytes) {
    _charge(2 * (1 + bytes.length ~/ 136));
    return keccak256(bytes);
  }

  /// Checks every type the domain and the primary type use, before anything is encoded.
  void _validate() {
    if (!types.containsKey(primaryType)) {
      throw TypedDataException('primaryType $primaryType is not defined');
    }
    // A loop, not recursion, as in encodeType.
    final seen = {'EIP712Domain', primaryType};
    final pending = [...seen];
    while (pending.isNotEmpty) {
      final name = pending.removeLast();
      for (final field in types[name]!) {
        final base = _baseOf(field.type);
        if (!_isArraySuffix(field.type.substring(base.length))) {
          throw TypedDataException('$name.${field.name}: ${field.type}');
        }
        if (types.containsKey(base)) {
          if (seen.add(base)) pending.add(base);
        } else if (!_isAtomic(base)) {
          throw TypedDataException('$name.${field.name}: ${field.type}');
        }
      }
    }
  }
}

/// A whole number from a JSON value: a number written without a fraction or an exponent and below
/// 2^53 (larger ones are rounded by JavaScript readers, so two wallets would sign two values), or
/// a string of decimal digits or of `0x` and hex digits. Throws [TypedDataException], naming
/// [path], where the value sits.
BigInt integerOf(Object? value, Object path, {bool signed = false}) {
  if (value is JsonNumber) {
    final number = _safeInteger.hasMatch(value.text)
        ? BigInt.parse(value.text)
        : null;
    if (number == null || number.abs() >= _twoTo53) {
      throw TypedDataException(
        '$path is a number JSON readers may round; send it as a string',
      );
    }
    return number;
  }
  if (value is String) {
    if (_decimal.hasMatch(value) && (signed || !value.startsWith('-'))) {
      return BigInt.parse(value);
    }
    if (_hexNumber.hasMatch(value)) {
      return BigInt.parse(value.substring(2), radix: 16);
    }
  }
  throw TypedDataException('$path is not a whole number');
}

/// Where a value sits, such as `Mail.to[2]`, put into words only for an error message: building
/// the text for every value would copy a long type or field name once for every array item.
final class _Path {
  const _Path(this._type, this._field) : _parent = null, _index = 0;

  const _Path._item(_Path this._parent, this._index) : _type = '', _field = '';

  final _Path? _parent;
  final int _index;
  final String _type;
  final String _field;

  /// The item at [index] of the array here.
  _Path item(int index) => _Path._item(this, index);

  @override
  String toString() {
    // A loop, not recursion: arrays can be nested thousands deep.
    final indices = <int>[];
    var at = this;
    while (at._parent != null) {
      indices.add(at._index);
      at = at._parent;
    }
    final text = StringBuffer('${at._type}.${at._field}');
    for (final index in indices.reversed) {
      text.write('[$index]');
    }
    return text.toString();
  }
}

final BigInt _twoTo53 = BigInt.two.pow(53);
final RegExp _safeInteger = RegExp(r'^-?[0-9]{1,16}$');
final RegExp _decimal = RegExp(r'^-?[0-9]{1,78}$');
final RegExp _hexNumber = RegExp(r'^0x[0-9a-fA-F]{1,64}$');
final RegExp _identifier = RegExp(r'^[A-Za-z_$][A-Za-z0-9_$]*$');

/// Without `$`: viem finds the structs a type refers to with `^\w*`, which stops at `$`.
final RegExp _typeName = RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$');

List<TypedField> _fieldsOf(String name, Object? fields) {
  // The bare uint and int are not types (see _integerBits), but no struct may take their names
  // either: viem refuses them, and a field typed uint would then hash as that struct.
  if (!_typeName.hasMatch(name) ||
      _isAtomic(name) ||
      name == 'uint' ||
      name == 'int') {
    throw TypedDataException('$name is not a usable type name');
  }
  if (fields is! List<Object?>) {
    throw TypedDataException('the fields of $name are not a list');
  }
  if (fields.length > TypedData.maxKeys) {
    throw TypedDataException('$name has more than ${TypedData.maxKeys} fields');
  }
  final names = <String>{};
  return [
    for (final field in fields)
      if (field case {
        'name': final String fieldName,
        'type': final String type,
      } when _identifier.hasMatch(fieldName) && names.add(fieldName))
        TypedField(fieldName, type)
      else
        throw TypedDataException(
          '$name has a field without a usable, unique name and a type',
        ),
  ];
}

/// Whether [suffix] is array brackets only: `[]` or `[n]` with n from 1 to 999999, repeated. A
/// loop, not a regular expression, which would overflow the stack on millions of brackets.
bool _isArraySuffix(String suffix) {
  var index = 0;
  while (index < suffix.length) {
    if (suffix.codeUnitAt(index) != 0x5b) return false; // [
    final close = suffix.indexOf(']', index);
    if (close < 0) return false;
    final size = suffix.substring(index + 1, close);
    if (size.isNotEmpty && !_arraySize.hasMatch(size)) return false;
    index = close + 1;
  }
  return true;
}

final RegExp _arraySize = RegExp(r'^[1-9][0-9]{0,5}$');

String _baseOf(String type) {
  final open = type.indexOf('[');
  return open < 0 ? type : type.substring(0, open);
}

bool _isAtomic(String type) {
  if (const {'string', 'bytes', 'bool', 'address'}.contains(type)) return true;
  if (type.startsWith('bytes')) {
    final size = int.tryParse(type.substring(5));
    return size != null && size >= 1 && size <= 32 && type == 'bytes$size';
  }
  return _integerBits(type) != null;
}

/// Whether [type] is `uintN`.
bool isUnsignedIntegerType(String type) =>
    type.startsWith('uint') && _integerBits(type) != null;

/// The bits of `uintN` or `intN`, or null for another type. Null for a bare `uint` or `int` too:
/// EIP-712 has no such aliases, viem refuses them, and a reader that took them as 256 bits would
/// hash the type text `uint` and sign a digest no `uint256` request has.
int? _integerBits(String type) {
  final rest = type.startsWith('uint')
      ? type.substring(4)
      : type.startsWith('int')
      ? type.substring(3)
      : null;
  if (rest == null || rest.isEmpty) return null;
  final bits = int.tryParse(rest);
  if (bits == null || bits < 8 || bits > 256 || bits % 8 != 0) return null;
  return '$bits' == rest ? bits : null;
}
