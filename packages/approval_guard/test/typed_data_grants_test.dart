import 'dart:convert';
import 'dart:isolate';

import 'package:approval_guard/approval_guard.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

const owner = '0x1111111111111111111111111111111111111111';
const spender = '0x2222222222222222222222222222222222222222';
const usdc = '0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48';
const dai = '0x6b175474e89094c44da98b954eedeac495271d0f';

// The token fields of the Permit2 fixtures, synthetic (see fixtures.dart).
const tokenA = '0x7777777777777777777777777777777777777777';
const tokenB = '0x8888888888888888888888888888888888888888';

final maxUint256 = (BigInt.one << 256) - BigInt.one;
final maxUint160 = (BigInt.one << 160) - BigInt.one;

DateTime utc(int seconds) =>
    DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);

GrantCheck read(String name) =>
    findGrantsInTypedData(typedFixtures[name]!.json);

/// The fixture [name] decoded, changed by [change], and read.
GrantCheck readChanged(
  String name,
  void Function(Map<String, Object?> data) change,
) {
  final data = jsonDecode(typedFixtures[name]!.json) as Map<String, Object?>;
  change(data);
  return findGrantsInTypedData(jsonEncode(data));
}

Map<String, Object?> messageOf(Map<String, Object?> data) =>
    data['message']! as Map<String, Object?>;

List<TokenGrant> grantsOf(GrantCheck check) => (check as GrantsFound).grants;

void main() {
  test(
    'an EIP-2612 permit for the largest amount is an unlimited allowance',
    () {
      final check = read('permit');
      expect(check.digest, typedFixtures['permit']!.digest);
      expect(grantsOf(check), [
        TokenGrant(
          kind: GrantKind.permit,
          grantee: spender,
          owner: owner,
          token: usdc,
          amount: maxUint256,
          unlimited: true,
          term: GrantTerm.untilRevoked,
          usableUntil: utc(1798761600),
          chainId: 1,
        ),
      ]);
    },
  );

  test(
    'a permit is unlimited from half the largest value, and of zero is a revoke',
    () {
      final half = readChanged('permit', (data) {
        messageOf(data)['value'] = '${BigInt.one << 255}';
      });
      expect(grantsOf(half).single.unlimited, isTrue);
      final below = readChanged('permit', (data) {
        messageOf(data)['value'] = '${(BigInt.one << 255) - BigInt.one}';
      });
      expect(grantsOf(below).single.unlimited, isFalse);
      final zero = readChanged('permit', (data) {
        messageOf(data)['value'] = '0';
      });
      expect((zero as NoGrantInKnownShape).shapes, [KnownShape.revoke]);
      expect(zero.digest, isNotNull);
      expect(zero.chainId, 1, reason: 'the network the revoke is signed for');
    },
  );

  test('a deadline after the year 9999 counts as no time limit', () {
    final check = readChanged('permit', (data) {
      messageOf(data)['deadline'] = '$maxUint256';
    });
    expect(grantsOf(check).single.usableUntil, isNull);
  });

  test(
    "DAI's permit is unlimited, with no time limit for an expiry of zero",
    () {
      expect(grantsOf(read('daiPermit')), [
        TokenGrant(
          kind: GrantKind.daiPermit,
          grantee: spender,
          owner: owner,
          token: dai,
          amount: maxUint256,
          unlimited: true,
          term: GrantTerm.untilRevoked,
          chainId: 1,
        ),
      ]);
      final revoke = readChanged('daiPermit', (data) {
        messageOf(data)['allowed'] = false;
      });
      expect((revoke as NoGrantInKnownShape).shapes, [KnownShape.revoke]);
      expect(revoke.chainId, 1);
    },
  );

  test(
    'a Permit2 PermitSingle is an allowance held by Permit2, until its expiration',
    () {
      expect(grantsOf(read('permitSingle')), [
        TokenGrant(
          kind: GrantKind.permit2Allowance,
          grantee: spender,
          token: tokenA,
          amount: maxUint160,
          unlimited: true,
          term: GrantTerm.untilExpiry,
          expires: utc(1767225600),
          usableUntil: utc(1765584000),
          chainId: 56,
          via: permit2Address,
        ),
      ]);
    },
  );

  test(
    'a PermitBatch lists each token, amounts of zero included, and reads expiration zero',
    () {
      final grants = grantsOf(read('permitBatch'));
      expect(grants.map((grant) => grant.token), [tokenA, tokenB]);
      expect(grants.first.amount, BigInt.from(1000000));
      expect(grants.first.unlimited, isFalse);
      expect(grants.first.term, GrantTerm.oneBlock);
      expect(grants.first.expires, isNull);
      // Zero is not a revoke: through Permit2 it covers token id 0 of an ERC-721 collection.
      expect(grants.last.amount, BigInt.zero);
      expect(grants.last.term, GrantTerm.untilExpiry);
      expect(grants.last.expires, utc(1767225600));

      final empty = readChanged('permitBatch', (data) {
        messageOf(data)['details'] = <Object?>[];
      });
      expect((empty as Unrecognised).unread, ['PermitBatch']);
      expect(empty.digest, isNotNull);
    },
  );

  test('Permit2 signature transfers move up to the amount once', () {
    expect(grantsOf(read('permitTransfer')), [
      TokenGrant(
        kind: GrantKind.permit2Transfer,
        grantee: spender,
        token: tokenA,
        amount: BigInt.from(2500000),
        term: GrantTerm.singleUse,
        usableUntil: utc(1765584000),
        chainId: 56,
        via: permit2Address,
      ),
    ]);
    final batch = grantsOf(read('permitBatchTransfer'));
    expect(batch.map((grant) => grant.token), [tokenA, tokenB]);
    expect(batch.map((grant) => grant.unlimited), [false, true]);
    final witnessCheck = read('permitWitness') as GrantsFound;
    expect(witnessCheck.unread, [
      'MockWitness',
    ], reason: 'the witness is not read');
    final witness = witnessCheck.grants.single;
    expect(witness.kind, GrantKind.permit2Transfer);
    expect(witness.amount, BigInt.from(5000000));
    // Permit2 takes the witness as 32 bytes and its type as text from the spender, and checks
    // neither, so a witness that is not a struct still lets the tokens be moved.
    final boolWitness = read('permitWitnessBool') as GrantsFound;
    expect(boolWitness.unread, ['bool']);
    expect(boolWitness.grants.single.kind, GrantKind.permit2Transfer);
    expect(boolWitness.grants.single.token, tokenA);
    expect(boolWitness.digest, typedFixtures['permitWitnessBool']!.digest);
  });

  test('an EIP-3009 transfer authorization is a payment to its recipient', () {
    expect(grantsOf(read('transferAuthorization')), [
      TokenGrant(
        kind: GrantKind.transferAuthorization,
        grantee: spender,
        owner: owner,
        token: usdc,
        amount: BigInt.from(1000000),
        term: GrantTerm.singleUse,
        usableUntil: utc(1765584000),
        chainId: 1,
      ),
    ]);
    final receive = readChanged('transferAuthorization', (data) {
      final types = data['types']! as Map<String, Object?>;
      types['ReceiveWithAuthorization'] = types.remove(
        'TransferWithAuthorization',
      );
      data['primaryType'] = 'ReceiveWithAuthorization';
      messageOf(data)['validAfter'] = 1765000000;
    });
    expect(grantsOf(receive).single.usableFrom, utc(1765000000));
  });

  test('an EIP-3009 window that no time falls in is Malformed', () {
    // EIP-3009 takes it only when validAfter < now < validBefore, in whole seconds.
    GrantCheck window(int after, int before) =>
        readChanged('transferAuthorization', (data) {
          messageOf(data)
            ..['validAfter'] = after
            ..['validBefore'] = before;
        });
    for (final (after, before) in [
      (1800000000, 1790000000),
      (1765000000, 1765000000),
      (1765000000, 1765000001),
      (0, 1),
    ]) {
      final check = window(after, before);
      expect(
        (check as Malformed).problem,
        contains('can never be used'),
        reason: '$after to $before',
      );
    }
    expect(
      grantsOf(window(1765000000, 1765000002)).single.usableFrom,
      utc(1765000000),
    );
    expect(grantsOf(window(0, 2)).single.usableUntil, utc(2));
  });

  test(
    'the EIP-3009 and Permit2 batch witness fixtures read as their shapes',
    () {
      expect(grantsOf(read('receiveAuthorization')), [
        TokenGrant(
          kind: GrantKind.transferAuthorization,
          grantee: spender,
          owner: owner,
          token: usdc,
          amount: BigInt.from(2500000),
          term: GrantTerm.singleUse,
          usableFrom: utc(1765000000),
          usableUntil: utc(1765584000),
          chainId: 1,
        ),
      ]);
      final cancel = read('cancelAuthorization') as NoGrantInKnownShape;
      expect(cancel.shapes, [KnownShape.cancelAuthorization]);
      expect(cancel.chainId, 1);
      final batch = read('permitBatchWitness') as GrantsFound;
      expect(batch.grants.map((grant) => (grant.token, grant.amount)), [
        (tokenA, BigInt.from(3000000)),
        (tokenB, BigInt.from(4000000)),
      ]);
      expect(batch.unread, ['MockWitness']);
      for (final name in [
        'receiveAuthorization',
        'cancelAuthorization',
        'permitBatchWitness',
      ]) {
        expect(read(name).digest, typedFixtures[name]!.digest, reason: name);
      }
    },
  );

  test('a cancellation of an EIP-3009 authorization grants nothing', () {
    final check = findGrantsInTypedData(
      jsonEncode({
        'types': {
          'EIP712Domain': [
            {'name': 'name', 'type': 'string'},
            {'name': 'verifyingContract', 'type': 'address'},
          ],
          'CancelAuthorization': [
            {'name': 'authorizer', 'type': 'address'},
            {'name': 'nonce', 'type': 'bytes32'},
          ],
        },
        'primaryType': 'CancelAuthorization',
        'domain': {'name': 'USD Coin', 'verifyingContract': usdc},
        'message': {'authorizer': owner, 'nonce': '0x${'00' * 32}'},
      }),
    );
    expect((check as NoGrantInKnownShape).shapes, [
      KnownShape.cancelAuthorization,
    ]);
    expect(check.chainId, isNull, reason: 'the domain names no chain');
    expect(check.digest, isNotNull);
  });

  test('a validAfter after the year 9999 is Malformed, not a missing start', () {
    // Read as no start, it would say the opposite of a start after the year 9999.
    final late = readChanged('transferAuthorization', (data) {
      messageOf(data)['validAfter'] = '253402300800';
      messageOf(data)['validBefore'] = '$maxUint256';
    });
    expect((late as Malformed).problem, contains('validAfter'));
    final last = readChanged('transferAuthorization', (data) {
      messageOf(data)['validAfter'] = '253402300799';
      messageOf(data)['validBefore'] = '$maxUint256';
    });
    expect(
      grantsOf(last).single.usableFrom,
      DateTime.utc(9999, 12, 31, 23, 59, 59),
    );
  });

  group('a look-alike of a known shape is not read as it', () {
    test(
      'a struct named Permit with one field more is Unrecognised, with its digest',
      () {
        final check = readChanged('permit', (data) {
          final types = data['types']! as Map<String, Object?>;
          (types['Permit']! as List<Object?>).add({
            'name': 'memo',
            'type': 'string',
          });
          messageOf(data)['memo'] = 'claim your reward';
        });
        expect((check as Unrecognised).unread, ['Permit']);
        expect(check.digest, startsWith('0x'));
      },
    );

    test(
      'a witness transfer whose TokenPermissions differs is Unrecognised',
      () {
        final check = readChanged('permitWitness', (data) {
          final types = data['types']! as Map<String, Object?>;
          (types['TokenPermissions']! as List<Object?>).add({
            'name': 'extra',
            'type': 'bool',
          });
          (messageOf(data)['permitted']! as Map<String, Object?>)['extra'] =
              true;
        });
        expect(check, isA<Unrecognised>());
      },
    );

    test('a field renamed but in the same place is Unrecognised', () {
      final check = readChanged('permit', (data) {
        final fields =
            (data['types']! as Map<String, Object?>)['Permit']!
                as List<Object?>;
        fields[1] = {'name': 'operator', 'type': 'address'};
        final message = messageOf(data);
        message['operator'] = message.remove('spender');
      });
      expect(check, isA<Unrecognised>());
    });
  });

  test('typed data of another shape is Unrecognised, never cleared', () {
    for (final name in ['mail', 'coverage', 'domainOnly']) {
      final check = read(name);
      expect(check, isA<Unrecognised>(), reason: name);
      expect(check.digest, typedFixtures[name]!.digest, reason: name);
    }
  });

  test('an unrecognised signature keeps the chain its domain names', () {
    for (final (name, chainId) in [
      ('mail', 1),
      ('coverage', 97),
      ('domainOnly', null),
    ]) {
      expect((read(name) as Unrecognised).chainId, chainId, reason: name);
    }
  });

  test('a domain without a contract or a chain leaves them null', () {
    final check = readChanged('permit', (data) {
      data['types'] = {
        'EIP712Domain': [
          {'name': 'name', 'type': 'string'},
        ],
        'Permit': (data['types']! as Map<String, Object?>)['Permit'],
      };
      data['domain'] = {'name': 'USD Coin'};
    });
    final grant = grantsOf(check).single;
    expect(grant.token, isNull);
    expect(grant.chainId, isNull);
  });

  test(
    'types without EIP712Domain are Malformed: wallets fill it in differently',
    () {
      // viem leaves out a chainId written as a string and an empty version; ethers keeps both.
      for (final domain in [
        {'name': 'USD Coin', 'chainId': '1'},
        {'name': 'USD Coin', 'version': '', 'chainId': 1},
        {'name': 'USD Coin', 'chainId': 1},
      ]) {
        final check = readChanged('permit', (data) {
          (data['types']! as Map<String, Object?>).remove('EIP712Domain');
          data['domain'] = domain;
        });
        expect(check, isA<Malformed>(), reason: '$domain');
      }
    },
  );

  test(
    'a type name with \$ is Malformed: viem reads its references differently',
    () {
      final inner = readChanged('permitSingle', (data) {
        final types = data['types']! as Map<String, Object?>;
        types[r'PermitDetails$'] = types.remove('PermitDetails');
        final fields = types['PermitSingle']! as List<Object?>;
        fields[0] = {'name': 'details', 'type': r'PermitDetails$'};
      });
      expect(inner, isA<Malformed>());
      final primary = readChanged('permit', (data) {
        final types = data['types']! as Map<String, Object?>;
        types[r'Permit$'] = types['Permit'];
        data['primaryType'] = r'Permit$';
      });
      expect(primary, isA<Malformed>());
    },
  );

  test(
    'a domain chainId that is not an unsigned integer below 2^53 is Malformed',
    () {
      Map<String, Object?> withChain(Object? type, Object? value) => {
        'types': {
          'EIP712Domain': [
            {'name': 'name', 'type': 'string'},
            {'name': 'chainId', 'type': type},
          ],
          'uint7': [
            {'name': 'a', 'type': 'uint256'},
          ],
          'M': [
            {'name': 'a', 'type': 'uint256'},
          ],
        },
        'primaryType': 'M',
        'domain': {'name': 'X', 'chainId': value},
        'message': {'a': '1'},
      };
      for (final (type, value) in [
        ('uint256[]', ['1']),
        ('uint7', {'a': '1'}),
        ('int256', '56'),
        ('uint256', '9007199254740992'),
      ]) {
        final check = findGrantsInTypedData(jsonEncode(withChain(type, value)));
        expect(check, isA<Malformed>(), reason: type);
      }
      final largest = findGrantsInTypedData(
        jsonEncode(withChain('uint64', '9007199254740991')),
      );
      expect(largest, isA<Unrecognised>());
    },
  );

  test(
    'a domain chainId of 0 or a verifyingContract that is not an address is Malformed',
    () {
      final zero = readChanged('permit', (data) {
        (data['domain']! as Map<String, Object?>)['chainId'] = 0;
      });
      expect(zero, isA<Malformed>());
      final contract = readChanged('permit', (data) {
        final domainType =
            (data['types']! as Map<String, Object?>)['EIP712Domain']!
                as List<Object?>;
        domainType[3] = {'name': 'verifyingContract', 'type': 'string'};
      });
      expect(contract, isA<Malformed>());
    },
  );

  test(
    'a Permit2 transfer batch with no tokens is Unrecognised, witness or not',
    () {
      final empty = readChanged('permitBatchTransfer', (data) {
        messageOf(data)['permitted'] = <Object?>[];
      });
      expect((empty as Unrecognised).unread, ['PermitBatchTransferFrom']);
      final emptyWitness = findGrantsInTypedData(
        jsonEncode({
          'types': {
            'EIP712Domain': [
              {'name': 'name', 'type': 'string'},
            ],
            'TokenPermissions': [
              {'name': 'token', 'type': 'address'},
              {'name': 'amount', 'type': 'uint256'},
            ],
            'Order': [
              {'name': 'data', 'type': 'bytes'},
            ],
            'PermitBatchWitnessTransferFrom': [
              {'name': 'permitted', 'type': 'TokenPermissions[]'},
              {'name': 'spender', 'type': 'address'},
              {'name': 'nonce', 'type': 'uint256'},
              {'name': 'deadline', 'type': 'uint256'},
              {'name': 'witness', 'type': 'Order'},
            ],
          },
          'primaryType': 'PermitBatchWitnessTransferFrom',
          'domain': {'name': 'Permit2'},
          'message': {
            'permitted': <Object?>[],
            'spender': spender,
            'nonce': '1',
            'deadline': '1765584000',
            'witness': {'data': '0x1234'},
          },
        }),
      );
      expect((emptyWitness as Unrecognised).unread, [
        'PermitBatchWitnessTransferFrom',
        'Order',
      ]);
    },
  );

  Map<String, Object?> typeChain(int length) => {
    'types': {
      'EIP712Domain': <Object?>[],
      for (var i = 0; i < length; i++)
        'T$i': [
          {'name': 'a', 'type': i + 1 < length ? 'T${i + 1}' : 'uint8'},
        ],
    },
    'primaryType': 'T0',
    'domain': <String, Object?>{},
    'message': <String, Object?>{},
  };

  test(
    'a long chain of types is refused without overflowing the stack',
    () async {
      // In a background isolate, as an app would run it, the stack is smaller.
      final text = jsonEncode(typeChain(10000));
      final inIsolate = await Isolate.run(() => findGrantsInTypedData(text));
      expect(inIsolate, isA<Malformed>());
      // A decoded map has no size limit.
      expect(findGrantsInTypedData(typeChain(60000)), isA<Malformed>());
      // Results cross isolates, as the README suggests.
      final permit = typedFixtures['permit']!.json;
      final fromIsolate = await Isolate.run(
        () => findGrantsInTypedData(permit),
      );
      expect(
        (fromIsolate as GrantsFound).grants,
        (findGrantsInTypedData(permit) as GrantsFound).grants,
      );
    },
  );

  test('a request too large to hash is refused quickly', () {
    final text = jsonEncode({
      'types': {
        'EIP712Domain': <Object?>[],
        'P': [
          {'name': 'f', 'type': 'uint8[][]'},
        ],
      },
      'primaryType': 'P',
      'domain': <String, Object?>{},
      'message': {'f': List.filled(300000, <Object?>[])},
    });
    expect(text.length, lessThan(1 << 20));
    final watch = Stopwatch()..start();
    final check = findGrantsInTypedData(text);
    expect((check as Malformed).problem, 'the request is too large to hash');
    expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
  });

  Map<String, Object?> oneField(String type, Object? value) => {
    'types': {
      'EIP712Domain': <Object?>[],
      'P': [
        {'name': 'f', 'type': type},
      ],
    },
    'primaryType': 'P',
    'domain': <String, Object?>{},
    'message': {'f': value},
  };

  test('a decoded request has the text cap of JSON, and the same work limit', () {
    final watch = Stopwatch()..start();
    // A string counts as it would in JSON text: one of 3,000,000 characters is refused.
    final big = findGrantsInTypedData(oneField('string', '\u4e2d' * 3000000));
    expect((big as Malformed).problem, contains('characters'));
    final bytes = findGrantsInTypedData(
      oneField('bytes', '0x${'ab' * 5000000}'),
    );
    expect(bytes, isA<Malformed>());
    // Within the cap, too much to hash meets the work limit, as in JSON text.
    final many = findGrantsInTypedData(
      oneField('string[]', List.filled(40000, 'x')),
    );
    expect((many as Malformed).problem, 'the request is too large to hash');
    expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
    // Half a million brackets: a regular expression once overflowed its stack on such types.
    final brackets = findGrantsInTypedData(
      oneField('uint8${'[]' * 500000}', <Object?>[]),
    );
    expect(brackets, isA<Malformed>());
  });

  test(
    'a decoded request that shares lists is read, and refused once copying would explode',
    () {
      // Sharing is fine in itself: one field list for two types, an empty list used twice.
      const fields = [
        {'name': 'a', 'type': 'uint8'},
      ];
      final shared = findGrantsInTypedData({
        'types': {
          'EIP712Domain': const <Object?>[],
          'A': fields,
          'B': fields,
          'P': [
            {'name': 'x', 'type': 'A'},
            {'name': 'y', 'type': 'B'},
            {'name': 'z', 'type': 'uint8[]'},
          ],
        },
        'primaryType': 'P',
        'domain': const <String, Object?>{},
        'message': {
          'x': {'a': 1},
          'y': {'a': 2},
          'z': const <Object?>[],
        },
      });
      expect(shared, isA<Unrecognised>());

      // A list shared at each of 25 levels is 2^25 values once copied.
      Object node = 0;
      for (var i = 0; i < 25; i++) {
        node = [node, node];
      }
      final watch = Stopwatch()..start();
      final check = findGrantsInTypedData(
        oneField('uint8', 1)..['message'] = {'f': 1, 'extra': node},
      );
      expect((check as Malformed).problem, contains('values'));
      expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
    },
  );

  test('a decoded request that shares one long string is refused at once', () {
    // One type name of 100,000 characters for 10,000 fields: a billion characters as text.
    final name = 'S' * 100000;
    final watch = Stopwatch()..start();
    final check = findGrantsInTypedData({
      'types': {
        'EIP712Domain': const <Object?>[],
        name: const <Object?>[],
        'P': [
          for (var i = 0; i < 10000; i++) {'name': 'f$i', 'type': name},
        ],
      },
      'primaryType': 'P',
      'domain': const <String, Object?>{},
      'message': {
        for (var i = 0; i < 10000; i++) 'f$i': const <String, Object?>{},
      },
    });
    expect((check as Malformed).problem, contains('characters'));
    expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
  });

  test('a long field name does not slow down every item of its array', () {
    // An error names the item, as P.name[39999]. Built for every item, that text copied the
    // name once per item: 10 billion characters for a name of 260,000, just under the type limit.
    Duration readWith(String name) {
      final text = jsonEncode({
        'types': {
          'EIP712Domain': <Object?>[],
          'P': [
            {'name': name, 'type': 'uint8[]'},
          ],
        },
        'primaryType': 'P',
        'domain': <String, Object?>{},
        'message': {name: List.filled(40000, 0)},
      });
      expect(text.length, lessThan(1 << 20));
      final watch = Stopwatch()..start();
      expect(findGrantsInTypedData(text), isA<Unrecognised>());
      return watch.elapsed;
    }

    final short = readWith('f');
    final long = readWith('f' * 260000);
    expect(long, lessThan(short * 1.5 + const Duration(milliseconds: 300)));
  });

  test('an error names the item it is about', () {
    final check = findGrantsInTypedData(
      oneField('uint8[][]', [
        [1],
        [2, 300],
      ]),
    );
    expect((check as Malformed).problem, 'P.f[1][1] does not fit in uint8');
  });

  test('the bare uint and int, which EIP-712 does not define, are Malformed', () {
    // Taken as 256 bits, the type text would still say uint, and the digest would be one no
    // uint256 request has.
    for (final type in ['uint', 'int', 'uint[]', 'int[2]']) {
      final check = findGrantsInTypedData(
        oneField(type, type.endsWith(']') ? ['1', '1'] : '1'),
      );
      expect((check as Malformed).problem, 'P.f: $type', reason: type);
    }
    final domain = readChanged('permit', (data) {
      final types = data['types']! as Map<String, Object?>;
      types['EIP712Domain'] = [
        for (final field in types['EIP712Domain']! as List<Object?>)
          if ((field! as Map<String, Object?>)['name'] == 'chainId')
            {'name': 'chainId', 'type': 'uint'}
          else
            field,
      ];
    });
    expect((domain as Malformed).problem, 'EIP712Domain.chainId: uint');
    expect(
      findGrantsInTypedData(oneField('uint256', '1')),
      isA<Unrecognised>(),
    );
    // Nor can a struct take their names: a field typed uint would then hash as that struct.
    for (final name in ['uint', 'int']) {
      final data = oneField(name, <String, Object?>{});
      (data['types']! as Map<String, Object?>)[name] = <Object?>[];
      final check = findGrantsInTypedData(data);
      expect(
        (check as Malformed).problem,
        '$name is not a usable type name',
        reason: name,
      );
    }
  });

  test('an object holds at most 256 keys, and a struct 256 fields', () {
    // Dart's string hash has no seed: keys built to share one hash make every lookup compare all
    // the earlier keys, and a megabyte of them took seconds to read.
    Map<String, Object?> withKeys(int extra) => {
      ...oneField('uint8', 1),
      for (var i = 0; i < extra; i++) 'k$i': 0,
    };
    // The request's four keys and 252 more make 256.
    expect(
      findGrantsInTypedData(jsonEncode(withKeys(252))),
      isA<Unrecognised>(),
    );
    final text = findGrantsInTypedData(jsonEncode(withKeys(253)));
    expect((text as Malformed).problem, contains('more than 256 keys'));
    final decoded = findGrantsInTypedData(withKeys(253));
    expect((decoded as Malformed).problem, contains('more than 256 keys'));

    // Field names are not keys of an object, so they have their own cap. Q is not hashed, but
    // every type is read.
    Map<String, Object?> withFields(int count) => {
      ...oneField('uint8', 1),
      'types': {
        'EIP712Domain': <Object?>[],
        'P': [
          {'name': 'f', 'type': 'uint8'},
        ],
        'Q': [
          for (var i = 0; i < count; i++) {'name': 'f$i', 'type': 'uint8'},
        ],
      },
    };
    expect(findGrantsInTypedData(withFields(256)), isA<Unrecognised>());
    final fields = findGrantsInTypedData(withFields(257));
    expect((fields as Malformed).problem, 'Q has more than 256 fields');
  });

  test('nested arrays of a long-named struct take its name apart once', () {
    // Each inner array took its type apart again, copying the struct's name: billions of
    // characters for tens of thousands of inner arrays.
    Duration readWith(String name) {
      final text = jsonEncode({
        'types': {
          'EIP712Domain': <Object?>[],
          name: <Object?>[],
          'P': [
            {'name': 'f', 'type': '$name[][]'},
          ],
        },
        'primaryType': 'P',
        'domain': <String, Object?>{},
        'message': {'f': List.filled(30000, <Object?>[])},
      });
      expect(text.length, lessThan(1 << 20));
      final watch = Stopwatch()..start();
      final check = findGrantsInTypedData(text);
      expect((check as Malformed).problem, 'the request is too large to hash');
      return watch.elapsed;
    }

    final short = readWith('S');
    final long = readWith('S' * 130000);
    expect(long, lessThan(short * 1.2 + const Duration(milliseconds: 300)));
  });

  test('an array type of many dimensions is taken apart once per level', () {
    // 120,000 levels: each empty inner array once copied the 240,000 characters of its type.
    Duration readWith(int levels) {
      final text = jsonEncode(
        oneField('uint8${'[]' * levels}', List.filled(18000, <Object?>[])),
      );
      expect(text.length, lessThan(1 << 20));
      final watch = Stopwatch()..start();
      expect(findGrantsInTypedData(text), isA<GrantCheck>());
      return watch.elapsed;
    }

    final short = readWith(2);
    final long = readWith(120001);
    expect(long, lessThan(short * 1.2 + const Duration(milliseconds: 300)));
  });

  test('a request built to be slow within the text cap ends quickly', () {
    // Many empty strings, each one hash, and a long string of 3-byte characters.
    final text = jsonEncode(
      oneField('string[]', [...List.filled(32766, ''), '\u4e2d' * 800000]),
    );
    expect(text.length, lessThan(1 << 20));
    final watch = Stopwatch()..start();
    expect(findGrantsInTypedData(text), isA<Malformed>());
    expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
  });

  test('types too large to hash are refused at once', () {
    // Each of many types refers to the same chain of long-named types, so their type texts would
    // add up to tens of megabytes. 252 types in all: an object holds at most 256 keys.
    const fields = 200;
    const chain = 50;
    String link(int i) => 'C${'$i'.padLeft(1000, '0')}';
    final types = <String, Object?>{
      'EIP712Domain': <Object?>[],
      'P': [
        for (var i = 0; i < fields; i++) {'name': 'f$i', 'type': 'T$i'},
      ],
      for (var i = 0; i < fields; i++)
        'T$i': [
          {'name': 'c', 'type': '${link(0)}[]'},
        ],
      for (var i = 0; i < chain; i++)
        link(i): [
          {'name': 'c', 'type': i + 1 < chain ? '${link(i + 1)}[]' : 'uint8'},
        ],
    };
    final text = jsonEncode({
      'types': types,
      'primaryType': 'P',
      'domain': <String, Object?>{},
      'message': {
        for (var i = 0; i < fields; i++) 'f$i': {'c': <Object?>[]},
      },
    });
    final watch = Stopwatch()..start();
    final check = findGrantsInTypedData(text);
    expect(check, isA<Malformed>());
    expect((check as Malformed).problem, 'the types are too large to hash');
    expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
  });

  test('a malformed request is Malformed, without a digest', () {
    final check = findGrantsInTypedData('{"types":');
    expect(check, isA<Malformed>());
    expect(check.digest, isNull);
  });
}
