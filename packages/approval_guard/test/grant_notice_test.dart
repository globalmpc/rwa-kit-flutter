import 'dart:async';
import 'dart:convert';

import 'package:approval_guard/approval_guard.dart';
import 'package:approval_guard/src/grant_notice.dart' show checksumAddress;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

const strings = ApprovalGuardStrings();
const spender = '0x2222222222222222222222222222222222222222';

/// The largest Permit2 amount, 2^160 - 1: no limit.
final maxUint160 = ((BigInt.one << 160) - BigInt.one).toString();

/// The fixture's Permit2 `PermitBatch`, with one detail per amount, all for [spender].
GrantCheck permitBatch(List<String> amounts) {
  final data =
      jsonDecode(typedFixtures['permitBatch']!.json) as Map<String, Object?>;
  final message = data['message']! as Map<String, Object?>;
  final detail =
      (message['details']! as List<Object?>).first! as Map<String, Object?>;
  message['details'] = [
    for (final amount in amounts) {...detail, 'amount': amount},
  ];
  return findGrantsInTypedData(jsonEncode(data));
}

/// An `approve` of [amount] to [to], as one call of a batch.
EvmCall approveCall(String to, BigInt amount) => EvmCall(
  to: '0x7777777777777777777777777777777777777777',
  input:
      '0x095ea7b3${to.substring(2).padLeft(64, '0')}'
      '${amount.toRadixString(16).padLeft(64, '0')}',
);

/// A distinct ordinary-looking address for each [index].
String grantee(int index) =>
    '0xaa${(index + 1).toRadixString(16).padLeft(38, '0')}';

Widget wrap(Widget child, {TextDirection direction = TextDirection.ltr}) =>
    MaterialApp(
      home: Directionality(
        textDirection: direction,
        child: Scaffold(body: SingleChildScrollView(child: child)),
      ),
    );

void main() {
  testWidgets('an unlimited permit shows who, what, how much and until when', (
    tester,
  ) async {
    final check = findGrantsInTypedData(typedFixtures['permit']!.json);
    await tester.pumpWidget(wrap(GrantNotice(check: check)));

    expect(find.text(strings.titleGrants), findsOneWidget);
    expect(find.text(strings.kindPermit), findsOneWidget);
    expect(find.text(strings.noLimit), findsOneWidget);
    expect(
      find.text(strings.smallestUnits((BigInt.one << 256) - BigInt.one)),
      findsOneWidget,
      reason: 'the exact number too, under No limit',
    );
    expect(find.text(strings.untilRevoked), findsOneWidget);
    expect(find.text(strings.network(1)), findsOneWidget);
    // The full address in EIP-55 form, in groups of four, never shortened.
    expect(
      find.text('0x 2222 2222 2222 2222 2222 2222 2222 2222 2222 2222'),
      findsOneWidget,
    );
    final usdc = checksumAddress('0xa0b86991c6218b36c1d19d4a2e9eb0ce3606eb48');
    expect(usdc, '0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48');
    expect(
      find.text('0x A0b8 6991 c621 8b36 c1d1 9D4a 2e9E b0cE 3606 eB48'),
      findsOneWidget,
    );
    final deadline = DateTime.fromMillisecondsSinceEpoch(
      1798761600000,
      isUtc: true,
    ).toLocal();
    expect(
      find.textContaining('${deadline.year}'),
      findsOneWidget,
      reason: 'the deadline, in local time',
    );
  });

  testWidgets('names come from the app, and amounts in its own units', (
    tester,
  ) async {
    final check = findGrantsInTypedData(typedFixtures['permitBatch']!.json);
    await tester.pumpWidget(
      wrap(
        GrantNotice(
          check: check,
          nameOf: (address) => address == spender ? 'Example Router' : null,
          formatAmount: (token, amount) =>
              '${amount ~/ BigInt.from(1000000)} TKN',
          granteeCodes: const {spender: GranteeCode.account},
        ),
      ),
    );
    // Two grants, the second with an amount of zero.
    expect(find.text('Example Router'), findsNWidgets(2));
    expect(find.text('1 TKN'), findsOneWidget);
    expect(find.text('0 TKN'), findsOneWidget);
    expect(find.text(strings.granteeAccount), findsNWidgets(2));
    // Permit2 is named by the package at its usual address.
    expect(find.text(strings.permit2Name), findsNWidgets(2));
    expect(find.text(strings.oneBlock), findsOneWidget);
  });

  testWidgets('without a way to format, a number that can be a token ID says so', (
    tester,
  ) async {
    // approve takes an amount on a token and a token ID on an NFT contract, with one selector.
    final approve = findGrantsInCall(
      to: '0x3333333333333333333333333333333333333333',
      input:
          '${selectorFixtures['approve(address,uint256)']}'
          '${spender.substring(2).padLeft(64, '0')}${'0'.padLeft(64, '0')}',
    );
    await tester.pumpWidget(wrap(GrantNotice(check: approve)));
    expect(find.text(strings.amountOrTokenId(BigInt.zero)), findsOneWidget);
    expect(find.textContaining('(smallest units)'), findsNothing);

    // Permit2 moves an NFT with transferFrom, so its amount caps the token IDs.
    await tester.pumpWidget(
      wrap(
        GrantNotice(
          check: findGrantsInTypedData(typedFixtures['permitSingle']!.json),
        ),
      ),
    );
    expect(find.textContaining('token IDs up to it'), findsWidgets);
    expect(find.textContaining('(smallest units)'), findsNothing);

    // An app that knows the token formats it, and no default wording shows.
    await tester.pumpWidget(
      wrap(GrantNotice(check: approve, formatAmount: (_, _) => 'Token #0')),
    );
    expect(find.text('Token #0'), findsOneWidget);
    expect(find.text(strings.amountOrTokenId(BigInt.zero)), findsNothing);
  });

  testWidgets('without a way to format, an amount is shown in smallest units', (
    tester,
  ) async {
    final check = findGrantsInTypedData(
      typedFixtures['transferAuthorization']!.json,
    );
    await tester.pumpWidget(wrap(GrantNotice(check: check)));
    expect(
      find.text(strings.smallestUnits(BigInt.from(1000000))),
      findsOneWidget,
    );
    expect(find.text(strings.recipientLabel), findsOneWidget);
    expect(find.text(strings.singleUse), findsOneWidget);
  });

  testWidgets(
    'a signature that names no network says so; a call leaves it to the app',
    (tester) async {
      final permit = findGrantsInTypedData(
        typedFixtures['permit']!.json
            .replaceFirst('{"name":"chainId","type":"uint256"},', '')
            .replaceFirst('"chainId":1,', ''),
      );
      expect((permit as GrantsFound).grants.single.chainId, isNull);
      await tester.pumpWidget(wrap(GrantNotice(check: permit)));
      expect(find.text(strings.networkLabel), findsOneWidget);
      // The token row names the contract, so the only "not named" line is the network's.
      expect(find.text(strings.notNamed), findsOneWidget);

      final approve = findGrantsInCall(
        to: '0x3333333333333333333333333333333333333333',
        input: '0x095ea7b3${spender.substring(2).padLeft(64, '0')}${'0' * 63}5',
      );
      await tester.pumpWidget(wrap(GrantNotice(check: approve)));
      expect(find.text(strings.networkLabel), findsNothing);
    },
  );

  testWidgets('a delegation names the delegate and the whole account', (
    tester,
  ) async {
    final fixture = authorizationFixtures['everyChain']!;
    final check = findGrantsInAuthorization(
      chainId: fixture.chainId,
      address: fixture.address,
      nonce: fixture.nonce,
    );
    await tester.pumpWidget(wrap(GrantNotice(check: check)));
    expect(find.text(strings.kindDelegation), findsOneWidget);
    expect(find.text(strings.delegateLabel), findsOneWidget);
    expect(find.text(strings.wholeAccount), findsOneWidget);
    expect(find.text(strings.network(0)), findsOneWidget);
    expect(find.text(strings.anyTime), findsOneWidget);
    expect(find.text(strings.tokenLabel), findsNothing);

    // The code was looked up on one network; this delegation covers them all, and the code at
    // an address can differ from one network to another, so nothing is said about it.
    await tester.pumpWidget(
      wrap(
        GrantNotice(
          check: check,
          granteeCodes: {fixture.address.toLowerCase(): GranteeCode.account},
        ),
      ),
    );
    expect(find.text(strings.delegateWithoutCode), findsNothing);
    expect(find.text(strings.granteeAccount), findsNothing);

    // Bound to one network: a delegate with no code runs nothing now, and the card says what
    // could run later.
    final bsc = authorizationFixtures['bsc']!;
    final oneNetwork = findGrantsInAuthorization(
      chainId: bsc.chainId,
      address: bsc.address,
      nonce: bsc.nonce,
    );
    await tester.pumpWidget(
      wrap(
        GrantNotice(
          check: oneNetwork,
          granteeCodes: {bsc.address.toLowerCase(): GranteeCode.account},
        ),
      ),
    );
    expect(find.text(strings.delegateWithoutCode), findsOneWidget);
    expect(find.text(strings.granteeAccount), findsNothing);

    await tester.pumpWidget(
      wrap(
        GrantNotice(
          check: oneNetwork,
          granteeCodes: {
            bsc.address.toLowerCase(): GranteeCode.delegatedAccount,
          },
        ),
      ),
    );
    expect(find.text(strings.delegateToDelegated), findsOneWidget);
    expect(find.text(strings.granteeDelegated), findsNothing);
  });

  testWidgets('a number of 2^255 or more is shown under No limit', (
    tester,
  ) async {
    // On an ERC-721 contract approve's number is a token id, and the app may know the collection.
    final tokenId = BigInt.one << 255;
    final approve = findGrantsInCall(
      to: '0x3333333333333333333333333333333333333333',
      input:
          '0x095ea7b3${spender.substring(2).padLeft(64, '0')}'
          '${tokenId.toRadixString(16).padLeft(64, '0')}',
    );
    expect((approve as GrantsFound).grants.single.unlimited, isTrue);
    await tester.pumpWidget(
      wrap(
        GrantNotice(
          check: approve,
          formatAmount: (token, amount) => 'Token $amount',
        ),
      ),
    );
    expect(find.text(strings.noLimit), findsOneWidget);
    expect(find.text('Token $tokenId'), findsOneWidget);
  });

  testWidgets('a signature that grants nothing names its network', (
    tester,
  ) async {
    GrantCheck clear(int chainId) => findGrantsInAuthorization(
      chainId: chainId,
      address: '0x${'0' * 40}',
      nonce: BigInt.zero,
    );
    await tester.pumpWidget(wrap(GrantNotice(check: clear(0))));
    expect(find.text(strings.shapeClearDelegation), findsOneWidget);
    expect(find.text(strings.network(0)), findsOneWidget);
    await tester.pumpWidget(wrap(GrantNotice(check: clear(56))));
    expect(find.text(strings.network(56)), findsOneWidget);
    // A transaction's network is the app's own.
    await tester.pumpWidget(
      wrap(GrantNotice(check: findGrantsInCall(to: spender))),
    );
    expect(find.text(strings.networkLabel), findsNothing);
  });

  testWidgets('an unrecognised signature names its network', (tester) async {
    await tester.pumpWidget(
      wrap(
        GrantNotice(check: findGrantsInTypedData(typedFixtures['mail']!.json)),
      ),
    );
    expect(find.text(strings.titleUnrecognised), findsOneWidget);
    expect(find.text(strings.network(1)), findsOneWidget);
    // A transaction's network is the app's own.
    await tester.pumpWidget(
      wrap(
        GrantNotice(
          check: findGrantsInCall(to: spender, input: '0x12345678'),
        ),
      ),
    );
    expect(find.text(strings.titleUnrecognised), findsOneWidget);
    expect(find.text(strings.networkLabel), findsNothing);
  });

  testWidgets('a signature that names no network says nothing of the code', (
    tester,
  ) async {
    // Usable on any network whose contract accepts it, while the code was looked up on one.
    final data =
        jsonDecode(typedFixtures['permit']!.json) as Map<String, Object?>;
    final types = data['types']! as Map<String, Object?>;
    types['EIP712Domain'] = [
      for (final field in types['EIP712Domain']! as List<Object?>)
        if ((field! as Map<String, Object?>)['name'] != 'chainId') field,
    ];
    (data['domain']! as Map<String, Object?>).remove('chainId');
    final check = findGrantsInTypedData(jsonEncode(data));
    expect((check as GrantsFound).grants.single.chainId, isNull);
    final codes = {spender: GranteeCode.contract};
    await tester.pumpWidget(
      wrap(GrantNotice(check: check, granteeCodes: codes)),
    );
    expect(find.text(strings.notNamed), findsOneWidget);
    expect(find.text(strings.granteeContract), findsNothing);

    // Bound to one network, the code there is said.
    await tester.pumpWidget(
      wrap(
        GrantNotice(
          check: findGrantsInTypedData(typedFixtures['permit']!.json),
          granteeCodes: codes,
        ),
      ),
    );
    expect(find.text(strings.granteeContract), findsOneWidget);
  });

  testWidgets('a card shows 20 grants and says how many more there are', (
    tester,
  ) async {
    GrantCheck batchOf(int count) {
      final data =
          jsonDecode(typedFixtures['permitBatch']!.json)
              as Map<String, Object?>;
      final message = data['message']! as Map<String, Object?>;
      final detail = (message['details']! as List<Object?>).first;
      message['details'] = List.filled(count, detail);
      return findGrantsInTypedData(jsonEncode(data));
    }

    final many = batchOf(25);
    expect((many as GrantsFound).grants, hasLength(25));
    await tester.pumpWidget(wrap(GrantNotice(check: many)));
    expect(find.text(strings.kindPermit2Allowance), findsNWidgets(20));
    expect(find.text(strings.moreGrants(5, 0)), findsOneWidget);

    await tester.pumpWidget(wrap(GrantNotice(check: batchOf(20))));
    expect(find.text(strings.kindPermit2Allowance), findsNWidgets(20));
    expect(find.textContaining('more grant'), findsNothing);

    await tester.pumpWidget(wrap(GrantNotice(check: many, maxGrantsShown: 25)));
    expect(find.text(strings.kindPermit2Allowance), findsNWidgets(25));
    expect(find.textContaining('more grant'), findsNothing);
  });

  testWidgets('grants with no limit come first, and the rest are counted', (
    tester,
  ) async {
    // 20 small grants put before one with no limit cannot push it off the card.
    final padded = permitBatch([...List.filled(20, '1'), maxUint160]);
    expect((padded as GrantsFound).grants.last.unlimited, isTrue);
    await tester.pumpWidget(wrap(GrantNotice(check: padded)));
    expect(find.text(strings.noLimit), findsOneWidget);
    expect(find.text(strings.moreGrants(1, 0)), findsOneWidget);
    // It is the first grant on the card, above the second grant's heading.
    expect(
      tester.getTopLeft(find.text(strings.noLimit)).dy,
      lessThan(
        tester.getTopLeft(find.text(strings.kindPermit2Allowance).at(1)).dy,
      ),
    );

    // More grants with no limit than the card shows: the line says how many of the rest have none.
    await tester.pumpWidget(
      wrap(
        GrantNotice(
          check: permitBatch([
            ...List.filled(3, '1'),
            ...List.filled(22, maxUint160),
          ]),
        ),
      ),
    );
    expect(find.text(strings.noLimit), findsNWidgets(20));
    expect(find.text(strings.moreGrants(5, 2)), findsOneWidget);

    await tester.pumpWidget(
      wrap(GrantNotice(check: permitBatch(List.filled(21, maxUint160)))),
    );
    expect(find.text(strings.moreGrants(1, 1)), findsOneWidget);

    // Nor one just under the limit: the largest amounts come next, the smallest are left out.
    final large = (BigInt.one << 150).toString();
    final check = permitBatch([...List.filled(20, '1'), '7', large, '7']);
    expect(
      (check as GrantsFound).grants.any((grant) => grant.unlimited),
      isFalse,
    );
    await tester.pumpWidget(
      wrap(
        GrantNotice(
          check: check,
          formatAmount: (token, amount) => 'amount $amount',
        ),
      ),
    );
    expect(find.text('amount $large'), findsOneWidget);
    expect(find.text('amount 7'), findsNWidgets(2));
    expect(find.text('amount 1'), findsNWidgets(17));
    expect(find.text(strings.moreGrants(3, 0)), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('amount $large')).dy,
      lessThan(tester.getTopLeft(find.text('amount 7').first).dy),
    );
  });

  test('the line for grants not shown says how many have no limit', () {
    expect(
      strings.moreGrants(1, 0),
      'This request gives 1 more grant, not shown here.',
    );
    expect(
      strings.moreGrants(5, 0),
      'This request gives 5 more grants, not shown here.',
    );
    expect(
      strings.moreGrants(1, 1),
      'This request gives 1 more grant with no limit, not shown here.',
    );
    expect(
      strings.moreGrants(5, 5),
      'This request gives 5 more grants with no limit, not shown here.',
    );
    expect(
      strings.moreGrants(5, 1),
      'This request gives 5 more grants, not shown here: 1 of them has no limit.',
    );
    expect(
      strings.moreGrants(5, 2),
      'This request gives 5 more grants, not shown here: 2 of them have no limit.',
    );
  });

  testWidgets('the other results say what they mean', (tester) async {
    await tester.pumpWidget(
      wrap(GrantNotice(check: findGrantsInCall(to: spender))),
    );
    expect(find.text(strings.titleNoGrant), findsOneWidget);
    expect(find.text(strings.shapeCoinTransfer), findsOneWidget);

    await tester.pumpWidget(
      wrap(
        GrantNotice(check: findGrantsInTypedData(typedFixtures['mail']!.json)),
      ),
    );
    expect(find.text(strings.titleUnrecognised), findsOneWidget);

    await tester.pumpWidget(
      wrap(GrantNotice(check: findGrantsInTypedData('{'))),
    );
    expect(find.text(strings.titleMalformed), findsOneWidget);
  });

  testWidgets('a batch with calls it could not read says so', (tester) async {
    final check = findGrantsInCalls([
      EvmCall(
        to: spender,
        input:
            '${selectorFixtures['setApprovalForAll(address,bool)']}'
            '${spender.substring(2).padLeft(64, '0')}${'1'.padLeft(64, '0')}',
      ),
      const EvmCall(to: spender, input: '0x12345678'),
    ]);
    await tester.pumpWidget(wrap(GrantNotice(check: check)));
    expect(find.text(strings.unreadNote), findsOneWidget);
    expect(find.text(strings.everyToken), findsOneWidget);
  });

  testWidgets('a batch shows what its other calls do', (tester) async {
    String words(String signature, String amount) =>
        '${selectorFixtures[signature]}'
        '${spender.substring(2).padLeft(64, '0')}${amount.padLeft(64, '0')}';
    final approve = EvmCall(
      to: spender,
      input: words('approve(address,uint256)', '5'),
    );
    final transfer = EvmCall(
      to: spender,
      input: words('transfer(address,uint256)', '1'),
    );
    await tester.pumpWidget(
      wrap(
        GrantNotice(check: findGrantsInCalls([approve, transfer, transfer])),
      ),
    );
    expect(find.text(strings.titleGrants), findsOneWidget);
    expect(find.text(strings.alsoInRequest), findsOneWidget);
    // One line for each kind of call, however many there are.
    expect(find.text(strings.shapeTokenTransfer), findsOneWidget);

    final unread = findGrantsInCalls([
      const EvmCall(to: spender, input: '0x12345678'),
      transfer,
    ]);
    await tester.pumpWidget(wrap(GrantNotice(check: unread)));
    expect(find.text(strings.titleUnrecognised), findsOneWidget);
    expect(find.text(strings.shapeTokenTransfer), findsOneWidget);

    await tester.pumpWidget(
      wrap(GrantNotice(check: findGrantsInCalls([approve]))),
    );
    expect(find.text(strings.alsoInRequest), findsNothing);
  });

  testWidgets('the recipient of a payment is paid, not given access', (
    tester,
  ) async {
    final check = findGrantsInTypedData(
      typedFixtures['transferAuthorization']!.json,
    );
    final recipient = (check as GrantsFound).grants.single.grantee;
    await tester.pumpWidget(
      wrap(
        GrantNotice(
          check: check,
          granteeCodes: {recipient: GranteeCode.account},
        ),
      ),
    );
    expect(find.text(strings.recipientAccount), findsOneWidget);
    expect(find.text(strings.granteeAccount), findsNothing);
  });

  testWidgets('a time shows its seconds when it has any', (tester) async {
    // EIP-3009 takes a window of two seconds; in hours and minutes both ends would read the same.
    final data =
        jsonDecode(typedFixtures['transferAuthorization']!.json)
            as Map<String, Object?>;
    (data['message']! as Map<String, Object?>)
      ..['validAfter'] = 1765000030
      ..['validBefore'] = 1765000032;
    final check = findGrantsInTypedData(data);
    String clock(int seconds, {bool twentyFour = false}) {
      final local = DateTime.fromMillisecondsSinceEpoch(
        seconds * 1000,
        isUtc: true,
      ).toLocal();
      String two(int number) => '$number'.padLeft(2, '0');
      final rest = '${two(local.minute)}:${two(local.second)}';
      if (twentyFour) return '${two(local.hour)}:$rest';
      final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
      return '$hour:$rest ${local.hour < 12 ? 'AM' : 'PM'}';
    }

    await tester.pumpWidget(wrap(GrantNotice(check: check)));
    expect(find.textContaining(clock(1765000030)), findsOneWidget);
    expect(find.textContaining(clock(1765000032)), findsOneWidget);

    await tester.pumpWidget(
      wrap(
        Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
            child: GrantNotice(check: check),
          ),
        ),
      ),
    );
    expect(
      find.textContaining(clock(1765000030, twentyFour: true)),
      findsOneWidget,
    );
    expect(
      find.textContaining(clock(1765000032, twentyFour: true)),
      findsOneWidget,
    );

    // A time on the minute reads as it always has, without seconds.
    final permit = findGrantsInTypedData(typedFixtures['permit']!.json);
    await tester.pumpWidget(wrap(GrantNotice(check: permit)));
    final deadline = DateTime.fromMillisecondsSinceEpoch(
      1798761600000,
      isUtc: true,
    ).toLocal();
    expect(
      find.textContaining(
        const DefaultMaterialLocalizations().formatTimeOfDay(
          TimeOfDay.fromDateTime(deadline),
        ),
      ),
      findsOneWidget,
    );
  });

  testWidgets('an address runs left to right in a right-to-left app', (
    tester,
  ) async {
    final check = findGrantsInTypedData(typedFixtures['permit']!.json);
    await tester.pumpWidget(
      wrap(GrantNotice(check: check), direction: TextDirection.rtl),
    );
    final text = find.text(
      '0x 2222 2222 2222 2222 2222 2222 2222 2222 2222 2222',
    );
    final direction = tester.widget<Directionality>(
      find.ancestor(of: text, matching: find.byType(Directionality)).first,
    );
    expect(direction.textDirection, TextDirection.ltr);
  });

  testWidgets('a screen reader hears an address group by group', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final check = findGrantsInTypedData(typedFixtures['permit']!.json);
    await tester.pumpWidget(wrap(GrantNotice(check: check)));
    expect(
      find.bySemanticsLabel(strings.addressSemantics(List.filled(10, '2222'))),
      findsOneWidget,
    );
    handle.dispose();
  });

  test('no default text calls a request safe, secure or verified', () {
    final texts = <String>[
      strings.titleGrants,
      strings.bodyGrants,
      strings.unreadNote,
      strings.titleNoGrant,
      strings.bodyNoGrant,
      strings.titleUnrecognised,
      strings.bodyUnrecognised,
      strings.titleMalformed,
      strings.bodyMalformed,
      for (final kind in GrantKind.values) strings.kindTitle(kind),
      for (final shape in KnownShape.values) strings.shapeLine(shape),
      for (final code in GranteeCode.values)
        for (final kind in GrantKind.values)
          strings.granteeCodeLine(code, kind: kind),
      strings.alsoInRequest,
      for (final (count, unlimited) in [(1, 0), (5, 0), (1, 1), (5, 5), (5, 1)])
        strings.moreGrants(count, unlimited),
    ];
    for (final text in texts) {
      expect(
        text,
        isNot(matches(RegExp('safe|secure|verified', caseSensitive: false))),
      );
    }
  });

  test(
    'granteeCode tells accounts, contracts and delegated accounts apart',
    () async {
      Future<String> Function(String) code(String value) =>
          (address) async => value;
      expect(await granteeCode(spender, code('0x')), GranteeCode.account);
      expect(
        await granteeCode(spender, code('0x6080604052')),
        GranteeCode.contract,
      );
      expect(
        await granteeCode(spender, code('0xef0100${'ab' * 20}')),
        GranteeCode.delegatedAccount,
      );
      // The delegation prefix on code of another length is a contract.
      expect(
        await granteeCode(spender, code('0xef0100ab')),
        GranteeCode.contract,
      );
      expect(granteeCode(spender, code('nope')), throwsFormatException);
    },
  );

  group('granteeCodesFor', () {
    late List<String> calls;
    Future<String> getCode(String address) async {
      calls.add(address);
      return '0x';
    }

    setUp(() => calls = []);

    test('looks up a grantee once, however many grants name it', () async {
      final check = permitBatch(List.filled(5000, '1'));
      expect((check as GrantsFound).grants, hasLength(5000));
      final codes = await granteeCodesFor(check, getCode);
      expect(calls, [spender]);
      expect(codes, {spender: GranteeCode.account});
    });

    test(
      'looks up only the grantees the card shows, as it orders them',
      () async {
        // 25 small approvals to different grantees, then 3 with no limit and 2 larger ones.
        final check = findGrantsInCalls([
          for (var index = 0; index < 30; index++)
            approveCall(grantee(index), switch (index) {
              < 25 => BigInt.one,
              < 28 => (BigInt.one << 256) - BigInt.one,
              _ => BigInt.from(1000),
            }),
        ]);
        expect((check as GrantsFound).grants, hasLength(30));
        final codes = await granteeCodesFor(check, getCode);
        final shown = [
          for (var index = 25; index < 30; index++) grantee(index),
          for (var index = 0; index < 15; index++) grantee(index),
        ];
        expect(calls, shown);
        expect(codes.keys.toSet(), shown.toSet());

        calls = [];
        await granteeCodesFor(check, getCode, maxGrantsShown: 5);
        expect(calls, shown.take(5));
      },
    );

    test('starts every lookup at once', () async {
      final pending = <Completer<String>>[];
      Future<String> held(String address) {
        final lookUp = Completer<String>();
        pending.add(lookUp);
        return lookUp.future;
      }

      final check = findGrantsInCalls([
        for (var index = 0; index < 4; index++)
          approveCall(grantee(index), BigInt.one),
      ]);
      final codes = granteeCodesFor(check, held);
      expect(pending, hasLength(4));
      for (final lookUp in pending) {
        lookUp.complete('0x6080604052');
      }
      expect(await codes, {
        for (var index = 0; index < 4; index++)
          grantee(index): GranteeCode.contract,
      });
    });

    test('skips grants whose code the card does not show', () async {
      // A delegation valid on every network: a lookup on one says nothing of the others.
      final everyChain = findGrantsInAuthorization(
        chainId: 0,
        address: spender,
        nonce: BigInt.zero,
      );
      expect(await granteeCodesFor(everyChain, getCode), isEmpty);
      final oneChain = findGrantsInAuthorization(
        chainId: 56,
        address: spender,
        nonce: BigInt.zero,
      );
      expect(await granteeCodesFor(oneChain, getCode), {
        spender: GranteeCode.account,
      });
      expect(calls, [spender]);

      for (final other in [
        findGrantsInCall(to: spender),
        findGrantsInTypedData(typedFixtures['mail']!.json),
        const Malformed('test'),
      ]) {
        expect(other, isNot(isA<GrantsFound>()));
        expect(await granteeCodesFor(other, getCode), isEmpty);
      }
      expect(calls, [spender]);
    });

    test('passes on what getCode throws', () {
      expect(
        granteeCodesFor(
          findGrantsInCall(
            to: spender,
            input: approveCall(spender, BigInt.one).input,
          ),
          (address) async => throw StateError('offline'),
        ),
        throwsStateError,
      );
    });
  });
}
