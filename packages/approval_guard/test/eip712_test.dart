import 'dart:convert';
import 'dart:math';

import 'package:approval_guard/approval_guard.dart';
import 'package:approval_guard/src/bytes.dart';
import 'package:approval_guard/src/eip712.dart';
import 'package:approval_guard/src/strict_json.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

void main() {
  group('the EIP-712 digest', () {
    for (final MapEntry(key: name, value: fixture) in typedFixtures.entries) {
      test('matches viem for $name', () {
        expect(toHex(TypedData.read(fixture.json).digest), fixture.digest);
      });
    }

    test('is the same for the request already decoded into maps', () {
      for (final fixture in typedFixtures.values) {
        expect(
          toHex(TypedData.read(jsonDecode(fixture.json) as Object).digest),
          fixture.digest,
        );
      }
    });

    test('does not depend on whitespace or key order in the JSON text', () {
      final fixture = typedFixtures['permit']!;
      final tree = jsonDecode(fixture.json) as Map<String, Object?>;
      final reordered = {
        for (final key in tree.keys.toList().reversed) key: tree[key],
      };
      final spaced = const JsonEncoder.withIndent('   ').convert(reordered);
      expect(toHex(TypedData.read(spaced).digest), fixture.digest);
    });

    test('names every struct the primary type uses, sorted after it', () {
      final data = TypedData.read(typedFixtures['mail']!.json);
      expect(
        data.encodeType('Mail'),
        'Mail(Person from,Person to,string contents)Person(string name,address wallet)',
      );
    });
  });

  group('typed data is refused', () {
    Map<String, Object?> permit() =>
        jsonDecode(typedFixtures['permit']!.json) as Map<String, Object?>;
    Map<String, Object?> message(Map<String, Object?> data) =>
        data['message']! as Map<String, Object?>;
    void refused(Object input, Matcher problem) => expect(
      () => TypedData.read(input),
      throwsA(
        isA<TypedDataException>().having((e) => e.problem, 'problem', problem),
      ),
    );

    test('when a key is given twice, as readers keep different ones', () {
      final text = typedFixtures['permit']!.json.replaceFirst(
        '"value":',
        '"value":"1","value":',
      );
      refused(text, contains('given twice'));
      // Already decoded into a map that compares keys by identity, which can hold one text as two
      // keys: copied into an ordinary map, the second would replace the first.
      final data = permit();
      final identity = Map<String, Object?>.identity()..addAll(message(data));
      identity[String.fromCharCodes('spender'.codeUnits)] =
          '0x4444444444444444444444444444444444444444';
      expect(identity, hasLength(message(data).length + 1));
      data['message'] = identity;
      refused(data, contains('given twice'));
    });

    test('when a number is large enough for JavaScript to round', () {
      final data = permit();
      final text = jsonEncode(
        data,
      ).replaceFirst('"nonce":0', '"nonce":9007199254740993');
      refused(text, contains('round'));
      // Already decoded, as a double would be: the same refusal.
      message(data)['nonce'] = 9007199254740993.0;
      refused(data, contains('round'));
      // A whole number below 2^53 is read the same everywhere.
      message(data)['nonce'] = 9007199254740991;
      expect(() => TypedData.read(data), returnsNormally);
    });

    test('when a number has a fraction or an exponent', () {
      for (final written in ['1.5', '1e3', '1.0']) {
        final text = jsonEncode(
          permit(),
        ).replaceFirst('"nonce":0', '"nonce":$written');
        refused(text, contains('nonce'));
      }
    });

    test('when a value does not fit its type', () {
      final data = permit();
      message(data)['value'] = (BigInt.one << 256).toString();
      refused(data, contains('does not fit'));
      message(data)['value'] = '-1';
      refused(data, contains('value'));
    });

    test('when a field is missing', () {
      final data = permit();
      message(data).remove('deadline');
      refused(data, contains('Permit.deadline is missing'));
    });

    test(
      'when an address, a boolean or fixed bytes are not what their type says',
      () {
        final data = permit();
        message(data)['spender'] = '0x1234';
        refused(data, contains('not an address'));

        final dai =
            jsonDecode(typedFixtures['daiPermit']!.json)
                as Map<String, Object?>;
        message(dai)['allowed'] = 'true';
        refused(dai, contains('not true or false'));

        final authorization =
            jsonDecode(typedFixtures['transferAuthorization']!.json)
                as Map<String, Object?>;
        message(authorization)['nonce'] = '0x${'ab' * 31}';
        refused(authorization, contains('not 32 hex bytes'));
      },
    );

    test('when a type is not defined, or its name could be read two ways', () {
      final data = permit();
      final types = data['types']! as Map<String, Object?>;
      (types['Permit']! as List<Object?>).add({
        'name': 'extra',
        'type': 'Missing',
      });
      refused(data, contains('Missing'));

      final named = permit();
      ((named['types']! as Map<String, Object?>)['Permit']!
          as List<Object?>)[0] = {
        'name': 'owner,address spender',
        'type': 'address',
      };
      refused(named, contains('usable, unique name'));

      final atomic = permit();
      (atomic['types']! as Map<String, Object?>)['uint256'] = <Object?>[];
      refused(atomic, contains('not a usable type name'));
    });

    test('when a string holds a lone surrogate', () {
      final text = typedFixtures['mail']!.json.replaceFirst(
        'Hello, Bob!',
        r'\ud800',
      );
      refused(text, contains('lone surrogate'));
    });

    test('when it is not typed data at all', () {
      refused('[]', contains('not a JSON object'));
      refused('{"types":{}}', contains('primaryType'));
      refused('not json', contains('not strict JSON'));
      refused('x' * (TypedData.maxTextLength + 1), contains('1,048,576'));
    });
  });

  group('strict JSON', () {
    test('reads what jsonDecode reads, numbers kept as written', () {
      final random = Random(11);
      for (var round = 0; round < 300; round++) {
        final tree = _randomTree(random, 4);
        final text = jsonEncode(tree);
        expect(_plain(parseStrictJson(text)), jsonDecode(text), reason: text);
      }
    });

    test('reads a \\u escape as jsonDecode does, digit by digit', () {
      final random = Random(17);
      const alphabet = '0123456789abcdefABCDEF+- gx.';
      for (var round = 0; round < 3000; round++) {
        final digits = String.fromCharCodes([
          for (var i = 0; i < 4; i++)
            alphabet.codeUnitAt(random.nextInt(alphabet.length)),
        ]);
        final text = '"\\u$digits"';
        Object? expected;
        try {
          expected = jsonDecode(text);
        } on FormatException {
          expect(
            () => parseStrictJson(text),
            throwsA(
              isA<FormatException>()
                  .having((error) => error.message, 'message', contains('hex'))
                  .having((error) => error.offset, 'offset', 3),
            ),
            reason: text,
          );
          continue;
        }
        final unit = (expected! as String).codeUnitAt(0);
        if (unit >= 0xd800 && unit <= 0xdfff) {
          // A lone surrogate, which jsonDecode keeps and this reader refuses on purpose.
          expect(
            () => parseStrictJson(text),
            throwsFormatException,
            reason: text,
          );
          continue;
        }
        expect(parseStrictJson(text), expected, reason: text);
      }
    });

    test('keeps every digit of a 256-bit number', () {
      final max = '${maxUnsigned(256)}';
      expect(parseStrictJson('[$max]'), [JsonNumber(max)]);
    });

    test('refuses what RFC 8259 refuses', () {
      for (final text in [
        '',
        '{',
        '[1,]',
        '{"a":1,}',
        '01',
        '+1',
        '.5',
        '1.',
        "'a'",
        '"\t"',
        r'"\x41"',
        r'"\u12"',
        r'"\u+fff"',
        r'"\u-0a1"',
        r'"\u 123"',
        'nul',
        '[1] 2',
        '{a:1}',
      ]) {
        expect(
          () => parseStrictJson(text),
          throwsFormatException,
          reason: text,
        );
      }
    });

    test('refuses nesting deeper than the limit', () {
      expect(
        () => parseStrictJson('${'[' * 65}${']' * 65}'),
        throwsFormatException,
      );
      expect(parseStrictJson('${'[' * 64}${']' * 64}'), isA<List<Object?>>());
    });

    test(
      'never fails with anything but a FormatException on altered requests',
      () {
        final random = Random(5);
        final source = typedFixtures['coverage']!.json;
        const alphabet = '{}[]",:0123456789abcdefx-.\\ eE';
        for (var round = 0; round < 3000; round++) {
          final chars = source.split('');
          for (var edit = 0; edit < 1 + random.nextInt(3); edit++) {
            chars[random.nextInt(chars.length)] =
                alphabet[random.nextInt(alphabet.length)];
          }
          final text = chars.join();
          // Any outcome is fine except an error of another kind.
          final result = findGrantsInTypedData(text);
          expect(result, isA<GrantCheck>(), reason: text);
        }
      },
    );
  });
}

/// A random JSON tree of [depth] levels at most, with numbers JavaScript reads exactly.
Object? _randomTree(Random random, int depth) {
  final kind = random.nextInt(depth == 0 ? 4 : 6);
  return switch (kind) {
    0 => random.nextBool(),
    1 => null,
    2 => random.nextInt(1 << 31) - (1 << 30),
    3 => String.fromCharCodes([
      for (var i = 0; i < random.nextInt(6); i++)
        [0x41, 0x22, 0x5c, 0x0a, 0xe9, 0x4e2d][random.nextInt(6)],
    ]),
    4 => [
      for (var i = 0; i < random.nextInt(4); i++)
        _randomTree(random, depth - 1),
    ],
    _ => {
      for (var i = 0; i < random.nextInt(4); i++)
        'k$i': _randomTree(random, depth - 1),
    },
  };
}

/// [value] with [JsonNumber]s read as the int jsonDecode gives.
Object? _plain(Object? value) => switch (value) {
  JsonNumber(:final text) => int.parse(text),
  List<Object?>() => [for (final item in value) _plain(item)],
  Map<String, Object?>() => {
    for (final MapEntry(:key, :value) in value.entries) key: _plain(value),
  },
  _ => value,
};
