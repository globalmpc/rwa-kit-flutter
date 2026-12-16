import 'dart:convert';
import 'dart:math';

import 'package:approval_guard/approval_guard.dart';
import 'package:approval_guard/src/bytes.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

const token = '0x3333333333333333333333333333333333333333';
const spender = '0x2222222222222222222222222222222222222222';

String word(BigInt value) => value.toRadixString(16).padLeft(64, '0');
String addressWord(String address) => address.substring(2).padLeft(64, '0');
String calldata(String signature, List<String> words) =>
    '${selectorFixtures[signature]!}${words.join()}';

final maxUint256 = (BigInt.one << 256) - BigInt.one;

List<TokenGrant> grantsOf(GrantCheck check) => (check as GrantsFound).grants;

void main() {
  test('the selectors match the function signatures', () {
    for (final MapEntry(key: signature, value: selector)
        in selectorFixtures.entries) {
      expect(toHex(keccak256(ascii.encode(signature)).sublist(0, 4)), selector);
    }
  });

  test('an unlimited approve is reported on the contract called', () {
    final check = findGrantsInCall(
      to: token.toUpperCase().replaceFirst('0X', '0x'),
      input: calldata('approve(address,uint256)', [
        addressWord(spender),
        word(maxUint256),
      ]),
    );
    expect(check.digest, isNull);
    expect(grantsOf(check), [
      TokenGrant(
        kind: GrantKind.approve,
        grantee: spender,
        token: token,
        amount: maxUint256,
        unlimited: true,
        term: GrantTerm.untilRevoked,
      ),
    ]);
    expect(grantsOf(check).single.isSignature, isFalse);
  });

  test('allowance increases are grants; decreases are revokes', () {
    for (final signature in [
      'increaseAllowance(address,uint256)',
      'increaseApproval(address,uint256)',
    ]) {
      GrantCheck increase(int by) => findGrantsInCall(
        to: token,
        input: calldata(signature, [
          addressWord(spender),
          word(BigInt.from(by)),
        ]),
      );
      expect(
        grantsOf(increase(5)).single.kind,
        GrantKind.increaseAllowance,
        reason: signature,
      );
      // By zero, nothing is added: the card must not say the request gives new access.
      expect((increase(0) as NoGrantInKnownShape).shapes, [
        KnownShape.unchanged,
      ], reason: signature);
    }
    GrantCheck decrease(int by) => findGrantsInCall(
      to: token,
      input: calldata('decreaseAllowance(address,uint256)', [
        addressWord(spender),
        word(BigInt.from(by)),
      ]),
    );
    expect((decrease(5) as NoGrantInKnownShape).shapes, [KnownShape.revoke]);
    // By zero, the allowance stays as it is: the card must not say it was lowered.
    expect((decrease(0) as NoGrantInKnownShape).shapes, [KnownShape.unchanged]);
  });

  test(
    'an approve of zero is a grant: on an ERC-721 contract it approves token id 0',
    () {
      final input = calldata('approve(address,uint256)', [
        addressWord(spender),
        word(BigInt.zero),
      ]);
      final grant = grantsOf(findGrantsInCall(to: token, input: input)).single;
      expect(grant.kind, GrantKind.approve);
      expect(grant.grantee, spender);
      expect(grant.amount, BigInt.zero);
      expect(grant.unlimited, isFalse);
      expect(
        findGrantsInCalls([EvmCall(to: token, input: input)]),
        isA<GrantsFound>(),
      );
    },
  );

  test('setApprovalForAll and authorizeOperator cover every token', () {
    final all = findGrantsInCall(
      to: token,
      input: calldata('setApprovalForAll(address,bool)', [
        addressWord(spender),
        word(BigInt.one),
      ]),
    );
    expect(grantsOf(all).single.kind, GrantKind.approvalForAll);
    expect(grantsOf(all).single.amount, isNull);
    expect(grantsOf(all).single.unlimited, isTrue);

    final off = findGrantsInCall(
      to: token,
      input: calldata('setApprovalForAll(address,bool)', [
        addressWord(spender),
        word(BigInt.zero),
      ]),
    );
    expect((off as NoGrantInKnownShape).shapes, [KnownShape.revoke]);

    final operator = findGrantsInCall(
      to: token,
      input: calldata('authorizeOperator(address)', [addressWord(spender)]),
    );
    expect(grantsOf(operator).single.kind, GrantKind.operator);
    final revoke = findGrantsInCall(
      to: token,
      input: calldata('revokeOperator(address)', [addressWord(spender)]),
    );
    expect((revoke as NoGrantInKnownShape).shapes, [KnownShape.revoke]);
  });

  test("Permit2's approve is an allowance on Permit2 until its expiration", () {
    final check = findGrantsInCall(
      to: permit2Address,
      input: calldata('approve(address,address,uint160,uint48)', [
        addressWord(token),
        addressWord(spender),
        word((BigInt.one << 160) - BigInt.one),
        word(BigInt.from(1767225600)),
      ]),
    );
    expect(grantsOf(check), [
      TokenGrant(
        kind: GrantKind.permit2Approve,
        grantee: spender,
        token: token,
        amount: (BigInt.one << 160) - BigInt.one,
        unlimited: true,
        term: GrantTerm.untilExpiry,
        expires: DateTime.fromMillisecondsSinceEpoch(
          1767225600000,
          isUtc: true,
        ),
        via: permit2Address,
      ),
    ]);
  });

  test(
    "Permit2's approve of zero is a grant, and expiration zero lasts one block",
    () {
      final check = findGrantsInCall(
        to: permit2Address,
        input: calldata('approve(address,address,uint160,uint48)', [
          addressWord(token),
          addressWord(spender),
          word(BigInt.zero),
          word(BigInt.zero),
        ]),
      );
      final grant = grantsOf(check).single;
      expect(grant.kind, GrantKind.permit2Approve);
      expect(grant.amount, BigInt.zero);
      expect(grant.term, GrantTerm.oneBlock);
      expect(grant.expires, isNull);
    },
  );

  test('transfers and coin payments grant nothing', () {
    expect((findGrantsInCall(to: token) as NoGrantInKnownShape).shapes, [
      KnownShape.coinTransfer,
    ]);
    expect(
      (findGrantsInCall(to: token, input: '') as NoGrantInKnownShape).shapes,
      [KnownShape.coinTransfer],
    );
    final transfer = findGrantsInCall(
      to: token,
      input: calldata('transfer(address,uint256)', [
        addressWord(spender),
        word(BigInt.from(7)),
      ]),
    );
    expect((transfer as NoGrantInKnownShape).shapes, [
      KnownShape.tokenTransfer,
    ]);
  });

  group('call data no compiler writes is Malformed', () {
    test('an address word with bits above 20 bytes', () {
      final check = findGrantsInCall(
        to: token,
        input: calldata('approve(address,uint256)', [
          'ff${addressWord(spender).substring(2)}',
          word(BigInt.one),
        ]),
      );
      expect((check as Malformed).problem, contains('bits above an address'));
    });

    test('an operator word with bits above 20 bytes, even in a revoke', () {
      final check = findGrantsInCall(
        to: token,
        input: calldata('setApprovalForAll(address,bool)', [
          'ff${addressWord(spender).substring(2)}',
          word(BigInt.zero),
        ]),
      );
      expect((check as Malformed).problem, contains('bits above an address'));
    });

    test('a boolean other than 0 or 1', () {
      final check = findGrantsInCall(
        to: token,
        input: calldata('setApprovalForAll(address,bool)', [
          addressWord(spender),
          word(BigInt.two),
        ]),
      );
      expect(check, isA<Malformed>());
    });

    test('a Permit2 amount above 160 bits', () {
      final check = findGrantsInCall(
        to: permit2Address,
        input: calldata('approve(address,address,uint160,uint48)', [
          addressWord(token),
          addressWord(spender),
          word(BigInt.one << 160),
          word(BigInt.one),
        ]),
      );
      expect(check, isA<Malformed>());
    });

    test('call data shorter than its arguments, or not hex', () {
      final short = calldata('approve(address,uint256)', [
        addressWord(spender),
        '00',
      ]);
      expect(findGrantsInCall(to: token, input: short), isA<Malformed>());
      expect(findGrantsInCall(to: token, input: '0x095ea7b'), isA<Malformed>());
      expect(findGrantsInCall(to: token, input: '095ea7b3'), isA<Malformed>());
      expect(findGrantsInCall(to: '0x1234', input: '0x'), isA<Malformed>());
      expect(findGrantsInCall(to: token, input: '0x0g'), isA<Malformed>());
    });
  });

  test('megabytes of call data are read without overflowing the stack', () {
    // A regular expression with a repeated group overflowed from about 2.8 million characters.
    final input =
        calldata('approve(address,uint256)', [
          addressWord(spender),
          word(BigInt.one),
        ]) +
        'ab' * 1500000;
    expect(grantsOf(findGrantsInCall(to: token, input: input)), hasLength(1));
    expect(findGrantsInCall(to: null, input: input), isA<Unrecognised>());
    expect(findGrantsInCall(to: token, input: '${input}g'), isA<Malformed>());
  });

  test('bytes after the arguments are ignored, as contracts ignore them', () {
    final check = findGrantsInCall(
      to: token,
      input: calldata('approve(address,uint256)', [
        addressWord(spender),
        word(BigInt.from(9)),
        'deadbeef8021',
      ]),
    );
    expect(grantsOf(check).single.amount, BigInt.from(9));
  });

  test('another call or a contract creation is Unrecognised', () {
    expect(
      (findGrantsInCall(to: token, input: '0xac9650d8${word(BigInt.zero)}')
              as Unrecognised)
          .unread,
      ['0xac9650d8'],
    );
    expect(
      (findGrantsInCall(to: token, input: '0x01') as Unrecognised).unread,
      ['0x01'],
    );
    expect(
      (findGrantsInCall(to: null, input: '0x6080') as Unrecognised).unread,
      ['contract creation'],
    );
  });

  group('a batch', () {
    final approve = EvmCall(
      to: token,
      input: calldata('approve(address,uint256)', [
        addressWord(spender),
        word(maxUint256),
      ]),
    );
    final swap = EvmCall(to: spender, input: '0x12345678${word(BigInt.one)}');
    const payment = EvmCall(to: spender);

    test('lists every grant and the calls it could not read', () {
      final check = findGrantsInCalls([approve, swap, payment]);
      expect(grantsOf(check), hasLength(1));
      expect((check as GrantsFound).unread, ['0x12345678']);
    });

    test('with no grant but a call it could not read is Unrecognised', () {
      expect(findGrantsInCalls([payment, swap]), isA<Unrecognised>());
    });

    test('keeps what its other calls do, next to its grants', () {
      final transfer = EvmCall(
        to: token,
        input: calldata('transfer(address,uint256)', [
          addressWord(spender),
          word(BigInt.one),
        ]),
      );
      final found = findGrantsInCalls([approve, transfer, payment]);
      expect(grantsOf(found), hasLength(1));
      expect((found as GrantsFound).shapes, [
        KnownShape.tokenTransfer,
        KnownShape.coinTransfer,
      ]);
      expect(found.unread, isEmpty);
      final unread = findGrantsInCalls([swap, transfer]);
      expect((unread as Unrecognised).unread, ['0x12345678']);
      expect(unread.shapes, [KnownShape.tokenTransfer]);
      // A single call has no other calls.
      expect((findGrantsInCalls([approve]) as GrantsFound).shapes, isEmpty);
    });

    test('is cleared of grants only when every call was read', () {
      final check = findGrantsInCalls([payment, payment]);
      expect((check as NoGrantInKnownShape).shapes, [
        KnownShape.coinTransfer,
        KnownShape.coinTransfer,
      ]);
    });

    test('is Malformed when any call is, or when it is empty', () {
      final check = findGrantsInCalls([
        approve,
        const EvmCall(to: token, input: '0xzz'),
      ]);
      expect((check as Malformed).problem, startsWith('call 1:'));
      expect(findGrantsInCalls(const []), isA<Malformed>());
    });
  });

  group('an EIP-7702 authorization', () {
    for (final MapEntry(key: name, value: fixture)
        in authorizationFixtures.entries) {
      test('is hashed as viem hashes it: $name', () {
        final check = findGrantsInAuthorization(
          chainId: fixture.chainId,
          address: fixture.address,
          nonce: fixture.nonce,
        );
        expect(check.digest, fixture.hash);
      });
    }

    test(
      'to a contract hands it the whole account, on every chain for chain id zero',
      () {
        final fixture = authorizationFixtures['everyChain']!;
        final grant = grantsOf(
          findGrantsInAuthorization(
            chainId: fixture.chainId,
            address: fixture.address,
            nonce: fixture.nonce,
          ),
        ).single;
        expect(grant.kind, GrantKind.delegation);
        expect(grant.grantee, fixture.address.toLowerCase());
        expect(grant.chainId, 0);
        expect(grant.amount, isNull);
        expect(grant.unlimited, isTrue);
        expect(grant.token, isNull);
        expect(grant.isSignature, isTrue);
      },
    );

    test('to the zero address clears the delegation', () {
      final check = findGrantsInAuthorization(
        chainId: 1,
        address: '0x${'0' * 40}',
        nonce: BigInt.zero,
      );
      expect((check as NoGrantInKnownShape).shapes, [
        KnownShape.clearDelegation,
      ]);
      expect(check.chainId, 1);
      // Cleared on every chain is not cleared on one: the chain id is kept for the card.
      final everywhere = findGrantsInAuthorization(
        chainId: 0,
        address: '0x${'0' * 40}',
        nonce: BigInt.zero,
      );
      expect((everywhere as NoGrantInKnownShape).chainId, 0);
      expect(everywhere.digest, isNot(check.digest));
    });

    test('outside its ranges is Malformed', () {
      const address = '0x5555555555555555555555555555555555555555';
      expect(
        findGrantsInAuthorization(
          chainId: -1,
          address: address,
          nonce: BigInt.zero,
        ),
        isA<Malformed>(),
      );
      expect(
        findGrantsInAuthorization(
          chainId: 1,
          address: address,
          nonce: BigInt.one << 64,
        ),
        isA<Malformed>(),
      );
      // EIP-7702 skips an authorization with a nonce of 2^64 - 1, so signing it would do nothing.
      final skipped = findGrantsInAuthorization(
        chainId: 1,
        address: address,
        nonce: (BigInt.one << 64) - BigInt.one,
      );
      expect((skipped as Malformed).problem, contains('2^64 - 2'));
      expect(
        findGrantsInAuthorization(
          chainId: 1,
          address: '0x63c0',
          nonce: BigInt.zero,
        ),
        isA<Malformed>(),
      );
    });

    test('with a chain id of 2^53 or more is Malformed, as typed data is', () {
      // A web app holds an int as a JavaScript number: 2^53 + 1 would already be 2^53.
      GrantCheck read(int chainId) => findGrantsInAuthorization(
        chainId: chainId,
        address: '0x5555555555555555555555555555555555555555',
        nonce: BigInt.zero,
      );
      expect((read(9007199254740992) as Malformed).problem, contains('2^53'));
      expect(read(9007199254740993), isA<Malformed>());
      expect(grantsOf(read(9007199254740991)).single.chainId, 9007199254740991);
    });
  });

  test('random call data never fails with an error', () {
    final random = Random(3);
    final selectors = selectorFixtures.values.toList();
    for (var round = 0; round < 3000; round++) {
      final body = StringBuffer(selectors[random.nextInt(selectors.length)]);
      for (var i = 0; i < random.nextInt(140); i++) {
        body.write(random.nextInt(16).toRadixString(16));
      }
      final text = body.length.isOdd ? '${body}0' : '$body';
      expect(
        findGrantsInCall(to: token, input: text),
        isA<GrantCheck>(),
        reason: text,
      );
    }
  });
}
